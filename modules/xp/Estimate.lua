local _, ns = ...
local xp = ns.xp

-- Estimate: the rolling math behind the bar. A trailing window over
-- timestamped awards, snapshots that validate before they display,
-- and the format layer that turns numbers into bar words. No frame,
-- no events, no SavedVariables: every function takes what it reads,
-- so stubbed tests can drive it all.

xp.WINDOW = 600 -- trailing rate window, seconds
xp.ETA_WINDOW = 900 -- ETA basis window, seconds
xp.RANK_WINDOW = 3600 -- rank-points rate window, seconds: rank points land
-- in lumps on BG wins, so anything shorter reads empty between wins
xp.GATE = 30 -- observation before estimates display, seconds
xp.IDLE_AFTER = 60 -- quiet span before the rate admits staleness, seconds

function xp.newTracker(t0, window)
  return { t0 = t0, window = window or xp.WINDOW, events = {}, head = 1, sum = 0 }
end

local function cutoff(tr, now)
  return math.max(tr.t0, now - tr.window)
end

-- Drop events at or before the cutoff: awards exactly at t - W have
-- expired, and an award stamped exactly at session start is a
-- zero-elapsed-time boundary event, excluded the same way.
local function prune(tr, now)
  local c = cutoff(tr, now)
  local evs = tr.events
  while tr.head <= #evs and evs[tr.head].time <= c do
    tr.sum = tr.sum - evs[tr.head].amount
    tr.head = tr.head + 1
  end
  if tr.head > 256 then
    xp.compact(tr)
  end
end

-- Drop leading dead slots; timestamps and sums untouched.
function xp.compact(tr)
  if tr.head <= 1 then
    return
  end
  local fresh = {}
  for i = tr.head, #tr.events do
    fresh[#fresh + 1] = tr.events[i]
  end
  tr.events, tr.head = fresh, 1
end

-- Read path: prune even with no new awards, then report the observed
-- duration D and the in-window sum G.
function xp.observe(tr, now)
  prune(tr, now)
  return now - cutoff(tr, now), tr.sum
end

-- Gap since the freshest surviving in-window award, or nil when the
-- window holds nothing. Called after observe() has pruned, so the
-- last element is the most recent award.
local function lastAwardGap(tr, now)
  local evs = tr.events
  if #evs < tr.head then
    return nil
  end
  return now - evs[#evs].time
end

-- Awards are stamped at receipt on a monotonic clock, so receipt order
-- is time order and the queue stays sorted by construction. Zero and
-- non-finite amounts are ignored, never counted.
function xp.addAward(tr, now, amount)
  if not xp.finite(now) or not xp.finite(amount) or amount <= 0 then
    return false
  end
  prune(tr, now)
  tr.events[#tr.events + 1] = { time = now, amount = amount }
  tr.sum = tr.sum + amount
  return true
end

-- Secret values: a numeric read the client refuses errors on compare
-- and arithmetic in addon code. canaccessvalue gates every such read
-- before it is touched; a missing API means no secrets exist there.
function xp.isSecret(v)
  if type(canaccessvalue) == "function" then
    local ok, accessible = pcall(canaccessvalue, v)
    if ok and accessible == false then
      return true
    end
  end
  return false
end

function xp.finite(v)
  if type(v) ~= "number" then
    return false
  end
  if xp.isSecret(v) then
    return false
  end
  return v == v and v ~= math.huge and v ~= -math.huge
end

function xp.fmt(n)
  if n >= 1e6 then
    return ("%.1fm"):format(n / 1e6)
  end
  if n >= 1e3 then
    return ("%.0fk"):format(n / 1e3)
  end
  return ("%.0f"):format(n)
end

-- Exact numbers for the tooltip ("125,400"). Compact fmt stays on the bar.
function xp.commas(n)
  if not xp.finite(n) then
    return "-"
  end
  local neg = n < 0
  local s = tostring(math.floor(math.abs(n) + 0.5))
  local out = ""
  while #s > 3 do
    out = "," .. s:sub(-3) .. out
    s = s:sub(1, -4)
  end
  return (neg and "-" or "") .. s .. out
end

-- Relative stamp for gain history ("12s ago", "2m ago", "1h 5m ago").
function xp.ago(secs)
  if not xp.finite(secs) then
    return "just now"
  end
  if secs < 10 then
    return "just now"
  end
  if secs < 60 then
    return ("%ds ago"):format(math.floor(secs))
  end
  if secs < 3600 then
    return ("%dm ago"):format(math.floor(secs / 60))
  end
  return xp.formatEtaLong(secs) .. " ago"
end

-- Monotonic clock, guarded: a missing GetTime (data not loaded yet)
-- reads 0 instead of erroring; trackers started on 0 resync on the
-- first real stamp.
function xp.clock()
  if type(GetTime) == "function" then
    local ok, t = pcall(GetTime)
    if ok and type(t) == "number" and not xp.isSecret(t) and t == t then
      return t
    end
  end
  return 0
end

-- A progression snapshot is one atomic read of level, XP in level,
-- requirement, and the capped flag. Anything outside that shape is
-- rejected, never displayed as a misleading estimate.
function xp.validateSnapshot(snap)
  if type(snap) ~= "table" then
    return false
  end
  if type(snap.capped) ~= "boolean" then
    return false
  end
  if not xp.finite(snap.level) or not xp.finite(snap.xp) then
    return false
  end
  if snap.capped then
    return true
  end
  if not xp.finite(snap.req) or snap.req <= 0 then
    return false
  end
  return snap.xp >= 0 and snap.xp <= snap.req
end

-- Reconstruct the XP gained between two snapshots. Same-level and
-- single-level gains are exact. A multi-level jump has unknown
-- intervening requirements, and a negative same-level delta is a
-- resync, never a negative award: both return nil and add nothing.
function xp.gain(old, new)
  if not xp.validateSnapshot(old) or not xp.validateSnapshot(new) then
    return nil
  end
  if new.capped then
    return nil
  end
  if new.level == old.level then
    if new.xp >= old.xp then
      return new.xp - old.xp
    end
    return nil
  elseif new.level == old.level + 1 then
    return math.max(0, old.req - old.xp + new.xp)
  end
  return nil
end

-- One estimate from the current window and snapshot. XP/hour is the
-- raw rolling rate whenever any time has been observed; the status
-- gates what the ETA may claim. Unknown ETAs stay null with an
-- explicit status; only a genuinely completed threshold reports zero.
function xp.estimate(tr, now, snap, paused)
  local d, g = xp.observe(tr, now)
  local est = {
    status = nil,
    windowSeconds = tr.window,
    observedSeconds = math.max(d, 0),
    windowXp = g,
    idleSeconds = lastAwardGap(tr, now),
    xpPerHour = nil,
    remainingXp = nil,
    etaSeconds = nil,
  }
  if d > 0 then
    est.xpPerHour = g / d * 3600
  end
  if paused then
    est.status = "paused"
    return est
  end
  if type(snap) == "table" and snap.capped then
    est.status = "capped"
    est.xpPerHour = nil
    return est
  end
  if not xp.validateSnapshot(snap) then
    est.status = "unavailable"
    return est
  end
  est.remainingXp = math.max(0, snap.req - snap.xp)
  if est.remainingXp == 0 then
    est.status = "awaiting-level-update"
    est.etaSeconds = 0
    return est
  end
  if est.observedSeconds < xp.GATE then
    est.status = "collecting"
    return est
  end
  if est.observedSeconds < tr.window then
    -- Warming up owns the partial window whatever it holds: an empty
    -- start still fills, and idleness only reads at full span.
    est.status = "warming-up"
  elseif g == 0 then
    est.status = "no-recent-xp"
    return est
  elseif est.idleSeconds ~= nil and est.idleSeconds >= xp.IDLE_AFTER then
    est.status = "idle"
  else
    est.status = "ready"
  end
  if g > 0 then
    est.etaSeconds = est.remainingXp * d / g
  end
  return est
end

-- ETA basis: the same awards over longer memory, so one-off bursts
-- don't rewrite the forecast. Only used when the rate window holds
-- earnings, so the longer sum is never empty here.
function xp.etaSeconds(etaTr, now, remainingXp)
  local d, g = xp.observe(etaTr, now)
  if d <= 0 or g <= 0 then
    return nil
  end
  return remainingXp * d / g
end

-- Observed span in bar words, capped at the window it belongs to (the
-- rank window reads minutes where the XP window reads seconds).
function xp.formatObserved(d, cap)
  local v = math.min(d, cap or xp.WINDOW)
  if v >= 60 then
    return ("%dm"):format(math.floor(v / 60))
  end
  return ("%ds"):format(math.floor(v))
end

function xp.titleText(est)
  if est.status == "paused" then
    return "Paused"
  end
  if est.status == "capped" then
    return "Max level"
  end
  if est.status == "untracked" then
    return "No reputation tracked"
  end
  if est.status == "rep-capped" then
    return est.capLabel or "Rank complete"
  end
  if est.status == "honor-capped" then
    return est.capLabel or "Rank complete"
  end
  if est.status == "unavailable" then
    return "Unavailable"
  end
  local rate = est.xpPerHour
  -- No pace exists yet on the very first paint (zero elapsed time).
  if rate == nil then
    return "Collecting data"
  end
  local head = xp.fmt(rate) .. xp.rateSuffix(est.unit)
  if est.etaSeconds == nil then
    return head
  end
  return head .. " · " .. xp.formatEta(est.etaSeconds)
end

-- Rate suffix for the title line: XP, Rep, or Rank points per hour.
-- Unknown units read as XP, never an error.
function xp.rateSuffix(unit)
  if unit == "Rep" then
    return " Rep/hr"
  end
  if unit == "Rank" then
    return " Rank pts/hr"
  end
  return " XP/hr"
end

function xp.formatIdle(s)
  return ("%dm"):format(math.max(1, math.floor(s / 60)))
end

-- Exact progress line for the tooltip ("Level 42 · 125,400 / 210,000 (60%)").
-- Nil when the snapshot is not a readable level, never a guess.
function xp.progressLine(snap)
  if not xp.validateSnapshot(snap) or snap.capped then
    return nil
  end
  if snap.req <= 0 then
    return nil
  end
  local pct = math.floor(snap.xp / snap.req * 100 + 0.5)
  return ("Level %d · %s / %s (%d%%)"):format(snap.level, xp.commas(snap.xp), xp.commas(snap.req), pct)
end

-- Hex for a core palette token, for inline color escapes in tooltip
-- text. Built at runtime, so no |cff literal ever sits at a call site.
local function hex(token)
  if type(token) ~= "table" then
    return "FFFFFF"
  end
  return ("%02X%02X%02X"):format(
    math.floor(token[1] * 255 + 0.5),
    math.floor(token[2] * 255 + 0.5),
    math.floor(token[3] * 255 + 0.5)
  )
end

-- Right side of the rested tooltip row ("45,000 XP (21%)"). Nil without rested.
function xp.restedText(restedXp, req)
  if type(restedXp) ~= "number" or restedXp <= 0 then
    return nil
  end
  if not xp.finite(req) or req <= 0 then
    return nil
  end
  local pct = math.floor(restedXp / req * 100 + 0.5)
  return "|cFF" .. hex(ns.COLORS.rest) .. xp.commas(restedXp) .. " XP (" .. pct .. "%)|r"
end

-- Right side of the quest-ready tooltip row. Nil without banked quest XP.
function xp.questText(bankedXp, count, req)
  if type(bankedXp) ~= "number" or bankedXp <= 0 then
    return nil
  end
  if type(count) ~= "number" or count <= 0 then
    return nil
  end
  if not xp.finite(req) or req <= 0 then
    return nil
  end
  local pct = math.floor(bankedXp / req * 100 + 0.5)
  return "|cFF" .. hex(ns.COLORS.quest) .. xp.commas(bankedXp) .. " XP (" .. pct .. "%)|r"
end

function xp.subText(est)
  local s = est.status
  if s == "paused" then
    return "Tracking paused"
  end
  if s == "capped" then
    return "Max level"
  end
  if s == "unavailable" then
    return xp.waitingText(est.unit)
  end
  if s == "untracked" then
    return "Watch a faction to track it"
  end
  if s == "rep-capped" then
    return "Rank complete"
  end
  if s == "honor-capped" then
    return "Rank complete"
  end
  if s == "awaiting-level-update" then
    return xp.awaitingText(est.unit)
  end
  -- A rate on less than 3 minutes of data is an early estimate, never a
  -- forecast: both short-window statuses say so up front.
  if s == "collecting" then
    return "Early estimate · collecting data"
  end
  local span = xp.formatObserved(est.windowSeconds, est.windowSeconds)
  if s == "no-recent-xp" then
    return xp.quietText(est.unit) .. span
  end
  if s == "warming-up" then
    if (est.observedSeconds or 0) < 180 then
      return "Early estimate · last " .. xp.formatObserved(est.observedSeconds, est.windowSeconds) .. " of " .. span
    end
    return "Warming up · last " .. xp.formatObserved(est.observedSeconds, est.windowSeconds) .. " of " .. span
  end
  if s == "idle" then
    return "Idle " .. xp.formatIdle(est.idleSeconds or 0) .. " · last " .. span
  end
  return "Last " .. span
end

function xp.formatEta(sec)
  if not xp.finite(sec) then
    return "-"
  end
  if sec < 60 then
    return "<1m"
  end
  local m = math.ceil(sec / 60)
  local h = math.floor(m / 60)
  local r = m % 60
  if h == 0 then
    return ("%dm"):format(m)
  end
  if r == 0 then
    return ("%dh"):format(h)
  end
  return ("%dh%02dm"):format(h, r)
end

-- Long ETA for the persistent bar text: the same upward rounding as
-- formatEta, but "1h 10m" spacing instead of the tooltip compact form.
function xp.formatEtaLong(sec)
  if not xp.finite(sec) then
    return "-"
  end
  if sec < 60 then
    return "<1m"
  end
  local m = math.ceil(sec / 60)
  local h = math.floor(m / 60)
  local r = m % 60
  if h == 0 then
    return ("%dm"):format(m)
  end
  if r == 0 then
    return ("%dh"):format(h)
  end
  return ("%dh %dm"):format(h, r)
end

-- The persistent bar text: the tooltip headline content in bar shape,
-- rate and long ETA joined with " - ". Special statuses keep their
-- short tooltip words; with no pace yet, the bar reads "Collecting
-- data" exactly when the tooltip would show pace alone.
function xp.barText(est)
  if type(est) ~= "table" then
    return "Collecting data"
  end
  local s = est.status
  if
    s == "paused"
    or s == "capped"
    or s == "untracked"
    or s == "rep-capped"
    or s == "honor-capped"
    or s == "unavailable"
  then
    return xp.titleText(est)
  end
  local rate = est.xpPerHour
  if rate == nil then
    return "Collecting data"
  end
  local head = xp.fmt(rate) .. xp.rateSuffix(est.unit)
  if est.etaSeconds == nil then
    return head
  end
  return head .. " - " .. xp.formatEtaLong(est.etaSeconds)
end

-- Status words per progression: the estimator never learns the kinds,
-- only the format layer speaks Rank points.
function xp.waitingText(unit)
  if unit == "Rep" then
    return "Waiting for rep data"
  end
  if unit == "Rank" then
    return "Waiting for rank data"
  end
  return "Waiting for XP data"
end

function xp.awaitingText(unit)
  if unit == "Rep" then
    return "Rank complete; awaiting update"
  end
  if unit == "Rank" then
    return "Rank complete; awaiting update"
  end
  return "Level complete; awaiting update"
end

function xp.quietText(unit)
  if unit == "Rep" then
    return "No rep in the last "
  end
  if unit == "Rank" then
    return "No rank points in the last "
  end
  return "No XP in the last "
end

-- Bar segments ---------------------------------------------------------
-- Fractions over the current level: where progress ends, how far
-- ready-to-turn-in quests reach, how far rested XP reaches beyond
-- them. The overlays STACK, in the order you would play them: banked
-- quest XP first, then rested grinding. They never overlap, so each
-- boundary is a hard edge. With no quest XP the rested reach is the
-- native projection, (xp + rested) / req. All clamped to [0, 1];
-- overlays never start before progress. An invalid or capped
-- snapshot has no bar: nil, never zeros that would paint a
-- misleading empty bar.
function xp.barSegments(snap, restedXp, questXp)
  if not xp.validateSnapshot(snap) or snap.capped then
    return nil
  end
  local r = (type(restedXp) == "number" and restedXp > 0) and restedXp or 0
  local q = (type(questXp) == "number" and questXp > 0) and questXp or 0
  -- Overflow is native-semantics only: (xp + rested) / req, ignoring
  -- the custom quest overlay the native bar never knew.
  local overflowed = (snap.xp + r) / snap.req > 1
  local progress = math.max(0, math.min(1, snap.xp / snap.req))
  local questEnd = math.max(progress, math.min(1, (snap.xp + q) / snap.req))
  local restedEnd = math.max(questEnd, math.min(1, (snap.xp + q + r) / snap.req))
  return {
    progress = progress,
    restedEnd = restedEnd,
    questEnd = questEnd,
    hasRested = r > 0,
    restedOverflow = overflowed,
    hasQuest = q > 0,
    pct = progress * 100,
    restedPct = r / snap.req * 100,
    questPct = q / snap.req * 100,
  }
end

function xp.barLabel(snap, seg)
  local pct = math.floor(seg.pct + 0.5)
  return ("%d  %s/%s (%d%%)"):format(snap.level, xp.fmt(snap.xp), xp.fmt(snap.req), pct)
end

-- Bar label dispatch: density picks the shape, alwaysShow only picks
-- persistence. Minimal is percent, standard is today's label, full adds
-- exact numbers to the rate line.
function xp.xpLabel(o, est, snap, seg)
  local d = xp.density()
  if seg then
    local pct = math.floor(seg.pct + 0.5)
    if d == "minimal" then
      return ("%d%%"):format(pct)
    end
    if d == "full" then
      return ("%s/%s (%d%%) · %s"):format(xp.fmt(snap.xp), xp.fmt(snap.req), pct, xp.barText(est))
    end
  end
  if o.alwaysShow then
    return xp.barText(est)
  end
  if seg then
    return xp.barLabel(snap, seg)
  end
  return xp.barText(est)
end

function xp.repLabel(o, est, progress)
  local d = xp.density()
  if progress ~= nil and not progress.capped and progress.need > 0 then
    local pct = math.max(0, math.min(100, math.floor(progress.have / progress.need * 100 + 0.5)))
    if d == "minimal" then
      return ("%d%%"):format(pct)
    end
    if d == "full" then
      return ("%s/%s (%d%%) · %s"):format(xp.fmt(progress.have), xp.fmt(progress.need), pct, xp.barText(est))
    end
  end
  if o.alwaysShow then
    return xp.barText(est)
  end
  return xp.repBarLabel(progress)
end

-- Bar label dispatch for rank points: density picks the shape,
-- alwaysShow only picks persistence. A capped rank paints its label
-- alone.
function xp.honorLabel(o, est, progress)
  if progress ~= nil and progress.capped then
    if o.alwaysShow then
      return xp.barText(est)
    end
    return xp.honorBarLabel(progress)
  end
  local d = xp.density()
  if progress ~= nil and progress.need > 0 then
    local pct = math.max(0, math.min(100, math.floor(progress.have / progress.need * 100 + 0.5)))
    if d == "minimal" then
      return ("%d%%"):format(pct)
    end
    if d == "full" then
      return ("%s/%s (%d%%) · %s"):format(xp.fmt(progress.have), xp.fmt(progress.need), pct, xp.barText(est))
    end
  end
  if o.alwaysShow then
    return xp.barText(est)
  end
  return xp.honorBarLabel(progress)
end

-- Reputation progress shapes -------------------------------------------------
-- A faction of any kind -- standard standing, Renown, Paragon,
-- friendship -- normalizes to one progress shape ({ id, name, kind,
-- have, need, level, levelLabel, capLabel, capped, bonus }, Paragon
-- adding raw and pending), following Blizzard's own
-- ReputationStatusBarMixin math. The rolling estimator never learns
-- the kinds: rep paints synthetic XP-shaped snapshots through it.

-- Standing names, Hated to Exalted. English literals like every line
-- the bar prints; the client localizes, we don't.
xp.STANDING_NAMES = {
  "Hated",
  "Hostile",
  "Unfriendly",
  "Neutral",
  "Friendly",
  "Honored",
  "Revered",
  "Exalted",
}

-- The standing ceiling. Blizzard defines MAX_REPUTATION_REACTION in
-- its own (possibly unloaded) ReputationFrame, so a missing global
-- falls back to the eight reactions that have held since 2004.
function xp.maxRepReaction()
  if type(MAX_REPUTATION_REACTION) == "number" and MAX_REPUTATION_REACTION >= 1 then
    return math.floor(MAX_REPUTATION_REACTION)
  end
  return 8
end

function xp.standingName(reaction)
  if type(reaction) == "number" and xp.STANDING_NAMES[reaction] ~= nil then
    return xp.STANDING_NAMES[reaction]
  end
  return ("Rank %s"):format(tostring(reaction))
end

-- A faction-list row is trackable when it names a real faction and
-- carries reputation (headers with rep count; plain headers don't).
function xp.validRepRow(fd)
  if type(fd) ~= "table" then
    return false
  end
  if type(fd.factionID) ~= "number" or fd.factionID == 0 then
    return false
  end
  if fd.isHeader and not fd.isHeaderWithRep then
    return false
  end
  return type(fd.name) == "string" and fd.name ~= ""
end

-- Standard standing: currentStanding between the reaction thresholds.
function xp.repStandardProgress(fd, maxReaction)
  if not xp.validRepRow(fd) then
    return nil
  end
  maxReaction = maxReaction or xp.maxRepReaction()
  local r, lo, hi, cur = fd.reaction, fd.currentReactionThreshold, fd.nextReactionThreshold, fd.currentStanding
  -- A refused (secret) threshold or standing rejects the row, never an error.
  if xp.anySecret(r, lo, hi, cur) then
    return nil
  end
  if type(r) ~= "number" or r < 1 or r ~= math.floor(r) then
    return nil
  end
  if type(lo) ~= "number" or type(hi) ~= "number" or type(cur) ~= "number" then
    return nil
  end
  local label = xp.standingName(math.min(r, maxReaction))
  if r >= maxReaction then
    return {
      id = fd.factionID,
      name = fd.name,
      kind = "standing",
      have = 1,
      need = 1,
      level = r,
      levelLabel = label,
      capLabel = label,
      capped = true,
      bonus = fd.hasBonusRepGain == true,
    }
  end
  if hi <= lo or cur < lo then
    return nil
  end
  return {
    id = fd.factionID,
    name = fd.name,
    kind = "standing",
    have = cur - lo,
    need = hi - lo,
    level = r,
    levelLabel = label,
    capLabel = label,
    capped = false,
    bonus = fd.hasBonusRepGain == true,
  }
end

-- Renown: currentStanding is already in-level progress over the
-- faction's level threshold (the native watch bar reads it raw).
function xp.repRenownProgress(fd, major, hasMax)
  if not xp.validRepRow(fd) then
    return nil
  end
  if type(major) ~= "table" then
    return nil
  end
  local level, threshold = major.renownLevel, major.renownLevelThreshold
  if xp.anySecret(level, threshold, fd.currentStanding) then
    return nil
  end
  if type(level) ~= "number" or type(threshold) ~= "number" or threshold <= 0 then
    return nil
  end
  if type(fd.currentStanding) ~= "number" then
    return nil
  end
  local label = ("Renown %d"):format(math.floor(level))
  if hasMax then
    return {
      id = fd.factionID,
      name = fd.name,
      kind = "renown",
      have = 1,
      need = 1,
      level = level,
      levelLabel = label,
      capLabel = label,
      capped = true,
      bonus = fd.hasBonusRepGain == true,
    }
  end
  local have = math.max(0, math.min(threshold, fd.currentStanding))
  return {
    id = fd.factionID,
    name = fd.name,
    kind = "renown",
    have = have,
    need = threshold,
    level = level,
    levelLabel = label,
    capLabel = label,
    capped = false,
    bonus = fd.hasBonusRepGain == true,
  }
end

-- Paragon: the cycle position is the lifetime value modulo the
-- threshold; a pending reward pins the bar full. Never capped.
function xp.repParagonProgress(fd, currentValue, threshold, hasRewardPending)
  if not xp.validRepRow(fd) then
    return nil
  end
  if xp.anySecret(currentValue, threshold) then
    return nil
  end
  if type(currentValue) ~= "number" or type(threshold) ~= "number" or threshold <= 0 then
    return nil
  end
  local have = currentValue % threshold
  if hasRewardPending then
    have = threshold
  end
  return {
    id = fd.factionID,
    name = fd.name,
    kind = "paragon",
    raw = currentValue,
    have = have,
    need = threshold,
    level = nil,
    levelLabel = "Paragon",
    capLabel = "Paragon",
    capped = false,
    pending = hasRewardPending == true,
    bonus = fd.hasBonusRepGain == true,
  }
end

-- Friendship: standing between the rank thresholds; a nil next
-- threshold is max rank and paints a full bar.
function xp.repFriendshipProgress(fd, repInfo, rankInfo)
  if not xp.validRepRow(fd) then
    return nil
  end
  if type(repInfo) ~= "table" or type(rankInfo) ~= "table" then
    return nil
  end
  local reaction = type(repInfo.reaction) == "string" and repInfo.reaction or "Friend"
  local level = type(rankInfo.currentLevel) == "number" and rankInfo.currentLevel or nil
  -- A refused rank reads as unranked; the delta below stays a resync.
  if level ~= nil and xp.isSecret(level) then
    level = nil
  end
  if repInfo.nextThreshold == nil then
    return {
      id = fd.factionID,
      name = fd.name,
      kind = "friendship",
      have = 1,
      need = 1,
      level = level,
      levelLabel = reaction,
      capLabel = reaction,
      capped = true,
      bonus = fd.hasBonusRepGain == true,
    }
  end
  local lo, hi, cur = repInfo.reactionThreshold, repInfo.nextThreshold, repInfo.standing
  if xp.anySecret(lo, hi, cur) then
    return nil
  end
  if type(lo) ~= "number" or type(hi) ~= "number" or type(cur) ~= "number" then
    return nil
  end
  if hi <= lo or cur < lo then
    return nil
  end
  return {
    id = fd.factionID,
    name = fd.name,
    kind = "friendship",
    have = cur - lo,
    need = hi - lo,
    level = level,
    levelLabel = reaction,
    capLabel = reaction,
    capped = false,
    bonus = fd.hasBonusRepGain == true,
  }
end

-- Rep gain between two progress reads of one faction. Same-kind and
-- same-level deltas are exact; a single rank-up carries the remainder
-- across; anything else (kind swap, faction swap, multi-rank jump, a
-- loss) resyncs with nil, exactly like xp.gain. Paragon has no ranks:
-- the lifetime value's non-negative delta is the gain.
function xp.repGain(old, new)
  if type(old) ~= "table" or type(new) ~= "table" then
    return nil
  end
  if old.id ~= new.id or old.kind ~= new.kind then
    return nil
  end
  if new.capped then
    return nil
  end
  if new.kind == "paragon" then
    if not xp.finite(old.raw) or not xp.finite(new.raw) then
      return nil
    end
    if new.raw >= old.raw then
      return new.raw - old.raw
    end
    return nil
  end
  if not xp.finite(old.level) or not xp.finite(new.level) then
    return nil
  end
  if not xp.finite(old.have) or not xp.finite(new.have) then
    return nil
  end
  if not xp.finite(old.need) or not xp.finite(new.need) then
    return nil
  end
  if new.level == old.level then
    if new.have >= old.have then
      return new.have - old.have
    end
    return nil
  elseif new.level == old.level + 1 then
    return math.max(0, old.need - old.have + new.have)
  end
  return nil
end

-- Bar label: the faction name with in-rank numbers, name alone at the
-- cap like the native bar, guidance when nothing is tracked.
function xp.repBarLabel(progress)
  if progress == nil then
    return "No faction tracked"
  end
  if progress.capped then
    return progress.name
  end
  local pct = math.max(0, math.min(100, math.floor(progress.have / progress.need * 100 + 0.5)))
  return ("%s  %s/%s (%d%%)"):format(progress.name, xp.fmt(progress.have), xp.fmt(progress.need), pct)
end

-- Any-secret test for a group of numeric reads: one refused value
-- rejects the whole row, never an error.
function xp.anySecret(...)
  for i = 1, select("#", ...) do
    if xp.isSecret(select(i, ...)) then
      return true
    end
  end
  return false
end

-- Stats line: the rank context the bar label skips. Nil at the cap
-- (the tooltip carries it) and for unknown kinds.
function xp.repStatsLine(progress)
  if progress == nil or progress.capped then
    return nil
  end
  local pct = math.max(0, math.min(100, math.floor(progress.have / progress.need * 100 + 0.5)))
  if progress.kind == "standing" then
    return ("%s · %d%% to %s"):format(progress.levelLabel, pct, xp.standingName(progress.level + 1))
  elseif progress.kind == "renown" then
    return ("%s · %d%% to %d"):format(progress.levelLabel, pct, progress.level + 1)
  elseif progress.kind == "paragon" then
    return ("Paragon · %d%% to reward"):format(pct)
  elseif progress.kind == "friendship" then
    return ("%s · %d%% to next rank"):format(progress.levelLabel, pct)
  end
  return nil
end

-- Rank-points gain between two progress reads. Same-level deltas are
-- exact; a single level-up carries the remainder across; anything
-- else (a loss, a multi-level jump) resyncs with nil, exactly like
-- xp.gain. Capped reads never award.
function xp.honorGain(old, new)
  if type(old) ~= "table" or type(new) ~= "table" then
    return nil
  end
  if new.capped or old.capped then
    return nil
  end
  if not xp.finite(old.level) or not xp.finite(new.level) then
    return nil
  end
  if not xp.finite(old.have) or not xp.finite(new.have) then
    return nil
  end
  if not xp.finite(old.need) or not xp.finite(new.need) then
    return nil
  end
  if new.level == old.level then
    if new.have >= old.have then
      return new.have - old.have
    end
    return nil
  elseif new.level == old.level + 1 then
    return math.max(0, old.need - old.have + new.have)
  end
  return nil
end

-- Rank-up line for the tracked progression: one chat fact when the
-- new progress sits exactly one rank above the old. Same-rank gains
-- stay silent (the rate owns them); anything else resyncs silently
-- like xp.honorGain.
function xp.honorLevelMessage(old, new)
  if type(old) ~= "table" or type(new) ~= "table" then
    return nil
  end
  if type(old.level) ~= "number" or type(new.level) ~= "number" then
    return nil
  end
  if new.level ~= old.level + 1 then
    return nil
  end
  return ("rank %d"):format(new.level)
end

-- Rank-up line for the tracked faction: one chat fact when the new
-- progress sits exactly one rank above the old, or when a Paragon
-- reward flips to pending. Same-level gains stay silent (the rate
-- owns them); anything else resyncs silently like xp.repGain.
function xp.repRankMessage(old, new)
  if type(old) ~= "table" or type(new) ~= "table" then
    return nil
  end
  if new.capped then
    return nil
  end
  if new.kind == "paragon" then
    if new.pending and not old.pending then
      return "paragon reward ready with " .. new.name
    end
    return nil
  end
  if old.id ~= new.id or old.kind ~= new.kind then
    return nil
  end
  if type(old.level) ~= "number" or type(new.level) ~= "number" then
    return nil
  end
  if new.level ~= old.level + 1 then
    return nil
  end
  local label = new.levelLabel
  if new.kind == "renown" then
    label = ("renown %d"):format(new.level)
  end
  if type(label) ~= "string" or label == "" then
    label = "a new rank"
  end
  return ("rank up with %s: %s"):format(new.name, label:lower())
end

-- Bar label: rank progress with in-level numbers, like the rep label
-- shape. A capped rank paints its label alone like the native bar at
-- max.
function xp.honorBarLabel(progress)
  if progress == nil then
    return "No honor data"
  end
  if progress.capped then
    return progress.capLabel or "Rank complete"
  end
  local pct = math.max(0, math.min(100, math.floor(progress.have / progress.need * 100 + 0.5)))
  return ("Rank %d  %s/%s (%d%%)"):format(progress.level, xp.fmt(progress.have), xp.fmt(progress.need), pct)
end

-- Stats line: the rank context the bar label skips.
function xp.honorStatsLine(progress)
  if progress == nil or progress.capped then
    return nil
  end
  local pct = math.max(0, math.min(100, math.floor(progress.have / progress.need * 100 + 0.5)))
  return ("Rank %d · %d%% to rank %d"):format(progress.level, pct, progress.level + 1)
end

-- Goal mode --------------------------------------------------------------
-- A target level (XP) or rank number (rep), persisted until reached or
-- cleared. Future level sizes are unknown, so XP-to-go more than one
-- level out is an honest "~" at the current level size, never a promise.
function xp.goalTarget()
  local g = xp.opts().goal
  if type(g) ~= "string" or g == "" then
    return nil
  end
  local n = tonumber(g)
  if n == nil or n < 1 or n ~= math.floor(n) then
    return nil
  end
  return n
end

-- Effective hourly rate on the same longer ETA basis the title uses, so
-- the goal countdown never disagrees with the time-to-level above it.
local function goalRate(est)
  if type(est) ~= "table" or est.status == "paused" then
    return nil
  end
  if est.etaSeconds ~= nil and est.remainingXp ~= nil and est.etaSeconds > 0 and est.remainingXp > 0 then
    return est.remainingXp / est.etaSeconds * 3600
  end
  if est.xpPerHour ~= nil and est.xpPerHour > 0 then
    return est.xpPerHour
  end
  return nil
end

function xp.goalLineXP(snap, est, banked, ready)
  local target = xp.goalTarget()
  if target == nil then
    return nil
  end
  if not xp.validateSnapshot(snap) or snap.capped then
    return nil
  end
  if target <= snap.level then
    return nil
  end -- reached: the event path clears it
  local approx = (target - snap.level) * snap.req
  local head = ("Goal %d: ~%s XP"):format(target, xp.fmt(approx))
  local tail = {}
  local rate = goalRate(est)
  if rate ~= nil then
    tail[#tail + 1] = "~" .. xp.formatEtaLong(approx / rate * 3600)
  end
  if (ready or 0) > 0 and (banked or 0) > 0 then
    local avg = banked / ready
    tail[#tail + 1] = ("~%d turn-ins at current average (%s)"):format(math.ceil(approx / avg), xp.fmt(avg))
  end
  if #tail > 0 then
    head = head .. " · " .. table.concat(tail, " · ")
  end
  return head
end

function xp.goalLineRep(progress, est)
  local target = xp.goalTarget()
  if target == nil then
    return nil
  end
  if type(progress) ~= "table" or progress.capped then
    return nil
  end
  if progress.kind == "paragon" then
    return nil
  end -- cycles never end: no target
  if type(progress.level) ~= "number" then
    return nil
  end
  if target <= progress.level then
    return nil
  end -- reached: the event path clears it
  local approx = (target - progress.level) * progress.need
  local rankName = progress.kind == "renown" and ("Renown " .. target)
    or (progress.kind == "friendship" and ("rank " .. target) or xp.standingName(target))
  local head = ("Goal %s: ~%s rep"):format(rankName, xp.fmt(approx))
  local rate = goalRate(est)
  if rate ~= nil then
    head = head .. " · ~" .. xp.formatEtaLong(approx / rate * 3600)
  end
  return head
end

-- Clear a reached goal with one chat fact. Called after the baseline moves.
function xp.checkGoalReachedXP(snap)
  local target = xp.goalTarget()
  if target == nil then
    return false
  end
  if type(snap) ~= "table" or not xp.finite(snap.level) then
    return false
  end
  if snap.capped or snap.level >= target then
    xp.opts().goal = ""
    ns.say(("goal reached (level %d)"):format(snap.capped and snap.level or target))
    return true
  end
  return false
end

function xp.checkGoalReachedRep(progress)
  local target = xp.goalTarget()
  if target == nil then
    return false
  end
  if type(progress) ~= "table" then
    return false
  end
  if
    progress.capped
    or (progress.kind ~= "paragon" and type(progress.level) == "number" and progress.level >= target)
  then
    xp.opts().goal = ""
    ns.say("goal reached (" .. progress.name .. ")")
    return true
  end
  return false
end
