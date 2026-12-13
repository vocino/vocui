local _, ns = ...
local xp = ns.xp

-- Bar: the frame, the session, and the modes. The Blizzard-native bar
-- art, the refresh paths for XP, reputation, and rank, the event
-- wiring that feeds them, and the slash-facing commands that drive
-- them. Everything here runs from xp.start(), inside the descriptor's
-- protected init; nothing acts at file load.

-- The bar, built the way Blizzard builds its own ExpStatusBarTemplate:
-- a StatusBar wearing the native XP fill atlases, the native
-- background, the prediction fill for rested reach (gold-tinted for
-- banked quest reach), and the rested pip. Sized from the live native
-- geometry every refresh, so the stroke and ticks land at 1:1. The
-- frame is the art zone only; the bar label wears the native
-- TextStatusBar face and shows on hover, like the native text.
local BAR_WIDTH = 571 -- container width, the fallback everywhere
local TROUGH_WIDTH = 565 -- seats the bar at container minus 6
local ART_HEIGHT = 17 -- the native container height; the frame is exactly this
local FILL_HEIGHT = 11 -- the native prediction fill height, bottom-anchored
local MAX_SEGMENTS = 40 -- validation ceiling, twice the widest native bar
local XP_ATLAS = "UI-HUD-ExperienceBar-Fill-Experience"
local RESTED_ATLAS = "UI-HUD-ExperienceBar-Fill-Rested"
local BG_ATLAS = "UI-HUD-ExperienceBar-Background"
local FRAME_ATLAS = "UI-HUD-ExperienceBar-Frame"
local PIP_ATLAS = "UI-HUD-ExperienceBar-Frame-Pip"
local PREDICTION_ATLAS = "UI-HUD-ExperienceBar-Fill-Prediction" -- rested reach
local DIVIDER_ATLAS = "ui-hud-experiencebar-divider" -- segment ticks
local FLARE_XP_ATLAS = "UI-HUD-ExperienceBar-Flare-XP-2x-Flipbook"
local FLARE_RESTED_ATLAS = "UI-HUD-ExperienceBar-Flare-Rested-2x-Flipbook"
local LEVELUP_XP_ATLAS = "UI-HUD-ExperienceBar-Fill-Experience-2x-Flipbook"
local LEVELUP_RESTED_ATLAS = "UI-HUD-ExperienceBar-Fill-Rested-2x-Flipbook"
-- Reputation fills, one row per reaction like the native watch bar:
-- Hated and Hostile burn red, Unfriendly orange, Neutral yellow,
-- everything warmer green; major-faction Paragon takes the blue
-- override instead.
local REP_FILL = {
  "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Red",
  "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Red",
  "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Orange",
  "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Yellow",
  "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Green",
  "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Green",
  "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Green",
  "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Green",
}
local REP_FILL_BLUE = "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Blue"
local REP_FLARE = {
  "UI-HUD-ExperienceBar-Flare-Faction-Orange-2x-Flipbook",
  "UI-HUD-ExperienceBar-Flare-Faction-Orange-2x-Flipbook",
  "UI-HUD-ExperienceBar-Flare-Faction-Orange-2x-Flipbook",
  "UI-HUD-ExperienceBar-Flare-ArtifactPower-2x-Flipbook",
  "UI-HUD-ExperienceBar-Flare-Reputation-2x-Flipbook",
  "UI-HUD-ExperienceBar-Flare-Reputation-2x-Flipbook",
  "UI-HUD-ExperienceBar-Flare-Reputation-2x-Flipbook",
  "UI-HUD-ExperienceBar-Flare-Reputation-2x-Flipbook",
}
local REP_FLARE_BLUE = "UI-HUD-ExperienceBar-Flare-Rested-2x-Flipbook"
local REP_LEVELUP = {
  "UI-HUD-ExperienceBar-Fill-Honor-2x-Flipbook",
  "UI-HUD-ExperienceBar-Fill-Honor-2x-Flipbook",
  "UI-HUD-ExperienceBar-Fill-Honor-2x-Flipbook",
  "UI-HUD-ExperienceBar-Fill-ArtifactPower-2x-Flipbook",
  "UI-HUD-ExperienceBar-Fill-Reputation-2x-Flipbook",
  "UI-HUD-ExperienceBar-Fill-Reputation-2x-Flipbook",
  "UI-HUD-ExperienceBar-Fill-Reputation-2x-Flipbook",
  "UI-HUD-ExperienceBar-Fill-Reputation-2x-Flipbook",
}
local REP_LEVELUP_BLUE = "UI-HUD-ExperienceBar-Fill-Rested-2x-Flipbook"
-- Rank fill: row 1 of the reputation table is the red bar the rank
-- bar wears, with the faction flare and the honor level-up flipbook.

-- Fill art for a tracked faction: the reaction row, blue for Renown
-- and major-faction Paragon, forced green for friendships. A missing
-- or wild reaction reads friendly rather than erroring.
function xp.repAtlas(progress)
  if progress.kind == "renown" or progress.blue then
    return REP_FILL_BLUE, REP_FLARE_BLUE, REP_LEVELUP_BLUE
  end
  local row = progress.kind == "friendship" and 5 or progress.level
  if type(row) ~= "number" or row < 1 or row > 8 then
    row = 5
  end
  row = math.floor(row)
  return REP_FILL[row], REP_FLARE[row], REP_LEVELUP[row]
end

-- Fill art for rank mode: the native Hated red triple. Unreadable
-- progress keeps the same art, never a guess from elsewhere.
function xp.honorArt()
  return REP_FILL[1], REP_FLARE[1], REP_LEVELUP[1]
end

-- Session state. Trackers and baselines live here, never in
-- SavedVariables: monotonic timestamps must not cross a reload.
-- mode is "xp", "rep", "honor", or "dormant"; derived from the capped
-- snapshot, never toggled.
local frame, barText, restFill, questFill, frameTex, pip
local pinPanel, pinTitle, pinCloseLabel
local pinLinePool = {}
local pinOpen = false
local pinPos = nil -- user-dragged panel anchor, session-only like the pin itself
local pinDragging = false
local clickDragged = false
---@type StatusBar&GradualAnimatedStatusBarMixin
local bar
local restOk, questOk, pipOk, hasAnimatedBar = false, false, false, false

---@return StatusBar&GradualAnimatedStatusBarMixin, boolean
local function makeAnimatedBar()
  local ok, animated = pcall(CreateFrame, "StatusBar", nil, frame, "GradualAnimatedStatusBarTemplate")
  if ok and animated ~= nil then
    return animated, true
  end
  local plain = CreateFrame("StatusBar", nil, frame)
  ---@cast plain StatusBar&GradualAnimatedStatusBarMixin
  return plain, false
end
local rateTracker, etaTracker, rankTracker, honorCurrencyTracker
local honorBaseline, honorCurrencyBaseline, baseline = nil, nil, nil
local identity, mode, paused = nil, "xp", false
local levelStartAt, sawLevelStart, unroutedDing = nil, false, nil
local lastTurnInAt = nil
local ticker = nil
local hideGen = 0
local dragging = false
local appliedGeo = nil
local dividers = {}
local nativeHiddenByUs = false
local rivalsWarned = false

local xpEvents = {
  "PLAYER_XP_UPDATE",
  "PLAYER_LEVEL_UP",
  "PLAYER_EQUIPMENT_CHANGED",
  "UPDATE_EXHAUSTION",
  "PLAYER_UPDATE_RESTING",
  "QUEST_LOG_UPDATE",
  "QUEST_TURNED_IN",
  "QUEST_ACCEPTED",
  "QUEST_REMOVED",
  "QUEST_COMPLETE",
  "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED",
}
local repEvents = {
  "UPDATE_FACTION",
  "MAJOR_FACTION_RENOWN_LEVEL_CHANGED",
  "FACTION_STANDING_CHANGED",
  "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED",
}
local honorEvents = {
  "HONOR_XP_UPDATE",
  "HONOR_LEVEL_UPDATE",
  "UPDATE_FACTION",
  "MAJOR_FACTION_RENOWN_LEVEL_CHANGED",
  "CURRENCY_DISPLAY_UPDATE",
  "ZONE_CHANGED",
  "ZONE_CHANGED_NEW_AREA",
  "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED",
}
local baseEvents =
  { "PLAYER_ENTERING_WORLD", "PLAYER_MAX_LEVEL_UPDATE", "PLAYER_REGEN_ENABLED", "ADDON_ACTION_BLOCKED" }

-- Net gain summary (the LootUI pattern, original code: a 0.15s
-- display queue merges deferred balance deltas into one net line).
-- Gains arriving in a burst (dungeon packs, mass turn-ins) or mid-fight
-- share one deferred chat line instead of one line each. Awards still
-- land in the trackers at once: only this line waits, never the data.
local SUMMARY_QUIET = 0.15 -- stillness before a burst reports, seconds
local summaryAcc = { count = 0, xp = 0, honor = 0, rank = 0, rep = {}, repOrder = {}, lastAt = 0, busySeen = false }

function xp.clearSummary()
  summaryAcc = { count = 0, xp = 0, honor = 0, rank = 0, rep = {}, repOrder = {}, lastAt = 0, busySeen = false }
end

-- One gain joins the pending summary. A quiet spell (no new gains for
-- SUMMARY_QUIET outside combat) closes the previous burst first, so a
-- line never spans two separate bursts; combat holds the burst open.
-- "rank" is PvP rank points; "honor" is honor-level XP and the
-- honor currency keeps its own tracker, never the burst line.
function xp.noteSummaryGain(now, kind, id, factionName, amount)
  if not xp.finite(now) or not xp.finite(amount) or amount <= 0 then
    return false
  end
  if kind ~= "xp" and kind ~= "rep" and kind ~= "honor" and kind ~= "rank" then
    return false
  end
  if kind == "rep" then
    if type(id) ~= "number" then
      return false
    end
    if type(factionName) ~= "string" then
      factionName = "reputation"
    end
  end
  if summaryAcc.count > 0 and not xp.inCombat() and (now - summaryAcc.lastAt) >= SUMMARY_QUIET then
    xp.clearSummary()
  end
  summaryAcc.count = summaryAcc.count + 1
  summaryAcc.lastAt = now
  if xp.inCombat() then
    summaryAcc.busySeen = true
  end
  if kind == "xp" then
    summaryAcc.xp = summaryAcc.xp + amount
  elseif kind == "honor" then
    summaryAcc.honor = (summaryAcc.honor or 0) + amount
  elseif kind == "rank" then
    summaryAcc.rank = (summaryAcc.rank or 0) + amount
  else
    local bucket = summaryAcc.rep[id]
    if bucket == nil then
      bucket = { name = factionName, amount = 0 }
      summaryAcc.rep[id] = bucket
      summaryAcc.repOrder[#summaryAcc.repOrder + 1] = id
    end
    bucket.amount = bucket.amount + amount
  end
  return true
end

-- The net line for the pending burst, or nil when nothing reportable
-- waits: single gains stay silent, so slow play gains no new chatter.
function xp.formatSummary()
  if summaryAcc.count < 2 then
    return nil
  end
  local parts = {}
  if summaryAcc.xp > 0 then
    parts[#parts + 1] = "+" .. xp.fmt(summaryAcc.xp) .. " XP"
  end
  if (summaryAcc.honor or 0) > 0 then
    parts[#parts + 1] = "+" .. xp.fmt(summaryAcc.honor) .. " Honor"
  end
  if (summaryAcc.rank or 0) > 0 then
    parts[#parts + 1] = "+" .. xp.fmt(summaryAcc.rank) .. " Rank pts"
  end
  local total, factions = 0, {}
  for _, id in ipairs(summaryAcc.repOrder) do
    local bucket = summaryAcc.rep[id]
    if bucket ~= nil and bucket.amount > 0 then
      total = total + bucket.amount
      factions[#factions + 1] = bucket.name .. " " .. xp.fmt(bucket.amount)
    end
  end
  if total > 0 then
    if #factions == 1 then
      local only = summaryAcc.rep[summaryAcc.repOrder[1]]
      parts[#parts + 1] = "+" .. xp.fmt(total) .. " rep with " .. only.name
    else
      parts[#parts + 1] = "+" .. xp.fmt(total) .. " rep (" .. table.concat(factions, ", ") .. ")"
    end
  end
  if #parts == 0 then
    return nil
  end
  local line = table.concat(parts, ", ")
  if summaryAcc.busySeen then
    line = line .. " in combat"
  end
  return line
end

-- Report the pending burst when it is due: at least two gains, no new
-- gains for SUMMARY_QUIET, and no longer busy. Called from refresh,
-- so no new timer and no new event: the 1s ticker bounds the delay.
function xp.flushSummary(now)
  if summaryAcc.count < 2 then
    return false
  end
  if xp.inCombat() then
    return false
  end
  if not xp.finite(now) or (now - summaryAcc.lastAt) < SUMMARY_QUIET then
    return false
  end
  local line = xp.formatSummary()
  xp.clearSummary()
  if line == nil then
    return false
  end
  ns.say(line)
  return true
end

-- Session totals and gain memory ----------------------------------------
-- Memory-only, like the trackers: monotonic stamps die with the
-- process, so a reload starts a fresh session and the goal target is
-- the only persisted piece. The tooltip is the whole session view:
-- one totals line plus the last five stamped gains.
local HISTORY_MAX = 5
local SESSION_IDLE = 300 -- no gains for 5 minutes: the timer reads paused
local history = {} -- newest first: { kind, amount, label, at }
local session = { xp = 0, rep = 0, honor = 0, rank = 0, startedAt = 0, lastGainAt = nil }

function xp.noteTurnIn(now)
  if xp.finite(now) then
    lastTurnInAt = now
  end
end

function xp.lastTurnInAt()
  return lastTurnInAt
end

-- One stamped award joins the visible memory. kind is "xp", "rep",
-- "honor", or "rank" (PvP rank points); label names the source
-- ("Quest", "Battleground", a faction, or nil).
function xp.noteHistory(now, kind, amount, label)
  if not xp.finite(now) or not xp.finite(amount) or amount <= 0 then
    return false
  end
  if kind ~= "xp" and kind ~= "rep" and kind ~= "honor" and kind ~= "rank" then
    return false
  end
  table.insert(history, 1, {
    kind = kind,
    amount = amount,
    label = type(label) == "string" and label or nil,
    at = now,
  })
  while #history > HISTORY_MAX do
    history[#history] = nil
  end
  return true
end

function xp.clearHistory()
  history = {}
end

-- Render rows, newest first, with relative stamps.
function xp.historyNoun(kind)
  if kind == "rep" then
    return "rep"
  end
  if kind == "honor" then
    return "Honor"
  end
  if kind == "rank" then
    return "Rank pts"
  end
  return "XP"
end

function xp.historyRows(now)
  local out = {}
  for _, h in ipairs(history) do
    local head = "+" .. xp.commas(h.amount) .. " " .. xp.historyNoun(h.kind)
    if h.label ~= nil then
      head = head .. " · " .. h.label
    end
    out[#out + 1] = head .. " · " .. xp.ago(now - h.at)
  end
  return out
end

function xp.sessionResetTime(now)
  session = { xp = 0, rep = 0, honor = 0, rank = 0, startedAt = xp.finite(now) and now or 0, lastGainAt = nil }
  xp.clearHistory()
end

-- Session totals land beside the tracker awards, under the same pause gate.
function xp.sessionNote(now, kind, amount)
  if paused then
    return false
  end
  if not xp.finite(now) or not xp.finite(amount) or amount <= 0 then
    return false
  end
  if kind ~= "xp" and kind ~= "rep" and kind ~= "honor" and kind ~= "rank" then
    return false
  end
  if kind == "xp" then
    session.xp = session.xp + amount
  elseif kind == "honor" then
    session.honor = (session.honor or 0) + amount
  elseif kind == "rank" then
    session.rank = (session.rank or 0) + amount
  else
    session.rep = session.rep + amount
  end
  session.lastGainAt = now
  return true
end

-- Active seconds: wall-to-wall minus the idle tail past 5 minutes with
-- no gains. A paused session reads Paused at the render site, not here.
function xp.sessionStats(now)
  local last = session.lastGainAt
  local stop = xp.finite(now) and now or session.startedAt
  local idle = (last ~= nil) and (stop - last) or (stop - session.startedAt)
  if idle >= SESSION_IDLE then
    stop = (last or session.startedAt) + SESSION_IDLE
  end
  return {
    xp = session.xp,
    rep = session.rep,
    honor = session.honor,
    rank = session.rank,
    activeSecs = math.max(0, stop - session.startedAt),
    idleSecs = (idle >= SESSION_IDLE) and idle or nil,
  }
end

function xp.sessionLine(now, isPaused)
  local st = xp.sessionStats(now)
  local head = "Session: +" .. xp.fmt(st.xp) .. " XP"
  if st.rep > 0 then
    head = head .. " · +" .. xp.fmt(st.rep) .. " rep"
  end
  if (st.honor or 0) > 0 then
    head = head .. " · +" .. xp.fmt(st.honor) .. " Honor"
  end
  if (st.rank or 0) > 0 then
    head = head .. " · +" .. xp.fmt(st.rank) .. " Rank pts"
  end
  if isPaused then
    return head .. " · Paused"
  end
  if st.idleSecs ~= nil then
    return head .. " · " .. xp.formatEtaLong(st.activeSecs) .. " · timer paused (idle)"
  end
  return head .. " · " .. xp.formatEtaLong(st.activeSecs)
end

-- Frame construction ----------------------------------------------------
-- Atlases are Blizzard's own art. A missing atlas hides its layer
-- instead of erroring, so a client without one still shows the bar.
local function setAtlasOrHide(tex, atlas, useSize)
  if pcall(function()
    tex:SetAtlas(atlas, useSize)
  end) then
    return true
  end
  tex:Hide()
  return false
end

-- Unknown font objects error at creation, so the label wears the
-- native TextStatusBar face with a small-face fallback.
local function makeFont(parent, template, fallback)
  local ok, fs = pcall(parent.CreateFontString, parent, nil, "OVERLAY", template)
  if ok and fs ~= nil then
    return fs
  end
  return parent:CreateFontString(nil, "OVERLAY", fallback)
end

-- Snap every region to the pixel grid: Blizzard rounds layout natively,
-- so fractional widths and drag positions render crisp instead of blurred.
local function snapRegion(region)
  if region ~= nil and type(region.SetRoundLayoutToNearestPixel) == "function" then
    pcall(region.SetRoundLayoutToNearestPixel, region, true)
  end
end

-- Show and hide ride the native fade: the container fades over half a
-- second on bar switches. A client without the fader shows and hides
-- at once. The hide is generation-guarded, so a quick re-show never
-- eats a delayed hide.
function xp.barShown(shown)
  if shown then
    hideGen = hideGen + 1
    if not frame:IsShown() then
      frame:SetShown(true)
      if type(UIFrameFadeIn) == "function" then
        pcall(UIFrameFadeIn, frame, 0.5, 0, 1)
      end
    end
    return
  end
  if not frame:IsShown() then
    return
  end
  if type(UIFrameFadeOut) ~= "function" then
    frame:SetShown(false)
    return
  end
  hideGen = hideGen + 1
  local gen = hideGen
  pcall(UIFrameFadeOut, frame, 0.5, 1, 0)
  if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
    pcall(C_Timer.After, 0.5, function()
      if gen == hideGen then
        frame:SetShown(false)
      end
    end)
  else
    frame:SetShown(false)
  end
end

function xp.showBarLabel()
  barText:Show()
end

function xp.hideBarLabel()
  -- The persistent text owns its own visibility: hover-off never
  -- hides it, and the toggle-off handler hides it explicitly.
  if xp.opts().alwaysShow then
    return
  end
  barText:Hide()
end

-- Segment ticks, the divider look. The native template draws them
-- when it exists; otherwise a 3x10 frame wears the divider atlas
-- by hand, and hides when the atlas is missing too.
local function ensureDivider(i)
  if dividers[i] ~= nil then
    return dividers[i]
  end
  local ok, d = pcall(CreateFrame, "Frame", nil, frame, "StatusBarDividerTemplate")
  if ok and d ~= nil then
    snapRegion(d)
    dividers[i] = d
    return d
  end
  local f = CreateFrame("Frame", nil, frame)
  f:SetSize(3, 10)
  local tex = f:CreateTexture(nil, "OVERLAY")
  tex:SetAllPoints(f)
  f.usable = setAtlasOrHide(tex, DIVIDER_ATLAS, false)
  snapRegion(f)
  snapRegion(tex)
  dividers[i] = f
  return f
end

-- Native geometry: the native bar is not one size. Read the live
-- numbers every refresh and wear them, so the stroke, trough, and
-- ticks land at 1:1. Every read validates and falls back to the
-- 571x17 numbers; a missing native bar is never an error.
function xp.nativeGeometry()
  local width, segments, adjust, pipY = nil, nil, nil, nil
  local mgr = StatusTrackingBarManager
  local container = type(mgr) == "table" and mgr.MainStatusTrackingBarContainer or nil
  if type(container) == "table" then
    if type(container.GetWidth) == "function" then
      local ok, w = pcall(container.GetWidth, container)
      if ok and type(w) == "number" and w >= 200 and w <= 3000 then
        width = w
      end
    end
    if type(container.GetExpectedSegments) == "function" then
      local ok, s = pcall(container.GetExpectedSegments, container)
      if ok and type(s) == "number" and s >= 1 and s <= MAX_SEGMENTS then
        segments = math.floor(s)
      end
    end
  end
  if
    width == nil
    and type(STATUS_BAR_CONTAINER_WIDTH) == "number"
    and STATUS_BAR_CONTAINER_WIDTH >= 200
    and STATUS_BAR_CONTAINER_WIDTH <= 3000
  then
    width = STATUS_BAR_CONTAINER_WIDTH
  end
  if
    segments == nil
    and type(STATUS_BAR_NUM_SEGMENTS) == "number"
    and STATUS_BAR_NUM_SEGMENTS >= 1
    and STATUS_BAR_NUM_SEGMENTS <= MAX_SEGMENTS
  then
    segments = math.floor(STATUS_BAR_NUM_SEGMENTS)
  end
  if
    type(STATUS_BAR_SIZE_ADJUSTMENT) == "number"
    and STATUS_BAR_SIZE_ADJUSTMENT >= 0
    and STATUS_BAR_SIZE_ADJUSTMENT <= 16
  then
    adjust = STATUS_BAR_SIZE_ADJUSTMENT
  end
  if
    type(EXHAUSTION_TICK_OFFSET_Y) == "number"
    and EXHAUSTION_TICK_OFFSET_Y >= -8
    and EXHAUSTION_TICK_OFFSET_Y <= 8
  then
    pipY = EXHAUSTION_TICK_OFFSET_Y
  end
  width = width or BAR_WIDTH
  segments = segments or 1
  adjust = adjust or 6
  pipY = pipY or 2
  return { width = width, segments = segments, troughW = width - adjust, troughH = ART_HEIGHT - adjust, pipY = pipY }
end

-- Seat the frame, trough, stroke, and ticks on the live native
-- geometry. Runs every refresh but only moves regions when the numbers
-- change (a gamepad toggle resizes native mid-session).
function xp.applyGeometry()
  local geo = xp.nativeGeometry()
  if
    appliedGeo ~= nil
    and appliedGeo.width == geo.width
    and appliedGeo.segments == geo.segments
    and appliedGeo.troughW == geo.troughW
    and appliedGeo.troughH == geo.troughH
  then
    return geo
  end
  appliedGeo = geo
  frame:SetSize(geo.width, ART_HEIGHT)
  bar:SetSize(geo.troughW, geo.troughH)
  frameTex:SetSize(geo.width, ART_HEIGHT)
  local ticks = geo.segments - 1
  for i = 1, ticks do
    local d = ensureDivider(i)
    d:ClearAllPoints()
    d:SetPoint("LEFT", frame, "TOPLEFT", geo.width / geo.segments * i, -ART_HEIGHT / 2)
    d:SetShown(d.usable ~= false)
  end
  local i = ticks + 1
  while dividers[i] ~= nil do
    dividers[i]:SetShown(false)
    i = i + 1
  end
  return geo
end

-- One texture swap for both modes: the animated template takes atlas
-- names, the plain-bar fallback paints its fill texture instead.
local function applyBarArt(fillAtlas, flareAtlas, levelupAtlas)
  if type(bar.SetBarTexture) == "function" then
    pcall(bar.SetBarTexture, bar, fillAtlas)
  elseif type(bar.GetStatusBarTexture) == "function" then
    local fill = bar:GetStatusBarTexture()
    if fill ~= nil then
      pcall(function()
        fill:SetAtlas(fillAtlas, false)
      end)
    end
  end
  if type(bar.SetAnimationTextures) == "function" then
    pcall(bar.SetAnimationTextures, bar, flareAtlas, levelupAtlas)
  end
end

-- The native cluster hides wholesale while ours shows: Blizzard offers
-- no per-bar switch, so watched reputation and rank hide with the XP
-- bar. Re-applied every refresh because Edit Mode sessions may reshow
-- it; restored the moment we stop hiding, including the shutdown.
local function applyNativeBar()
  if type(StatusTrackingBarManager) ~= "table" then
    return
  end
  local mgr = StatusTrackingBarManager
  if type(mgr.IsShown) ~= "function" or type(mgr.Hide) ~= "function" or type(mgr.Show) ~= "function" then
    return
  end
  local o = xp.opts()
  local wantHidden = o.hideDefault and o.shown and mode ~= "dormant"
  if wantHidden then
    if mgr:IsShown() then
      mgr:Hide()
    end
    nativeHiddenByUs = true
  elseif nativeHiddenByUs then
    mgr:Show()
    nativeHiddenByUs = false
  end
end

-- Edit Mode cooperation: the bar never joins Edit Mode, but an
-- arranging session should include it: while Edit Mode is open the
-- bar drags even when locked. Derived, never persisted: a reload
-- mid-session restores the saved lock on its own. No Edit Mode
-- frame moves: dragging behaves exactly as it always has.
xp.editModeActive = false

function xp.setEditModeActive(active)
  xp.editModeActive = active and true or false
end

local editSubscribed = false
function xp.subscribeEditMode()
  if editSubscribed then
    return
  end
  if type(EventRegistry) ~= "table" then
    return
  end
  if type(EventRegistry.RegisterCallback) ~= "function" then
    return
  end
  local ok = pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Enter", function()
    xp.setEditModeActive(true)
  end)
  local ok2 = pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit", function()
    xp.setEditModeActive(false)
  end)
  if ok and ok2 then
    editSubscribed = true
  end
end

local function draggable()
  return (not xp.opts().locked) or xp.editModeActive
end

-- Rival XP/reputation bars. Other addons are guests: when an addon
-- known to paint its own XP or reputation bar is loaded, say so once
-- and suggest ours hide. Never touch the rival: no disable, no
-- hiding its frames, no fighting it.
xp.RIVALS = { "ElvUI", "Bartender4", "Dominos", "VocXP" }
function xp.checkRivals()
  if rivalsWarned then
    return false
  end
  if not xp.opts().shown or mode == "dormant" then
    return false
  end
  if type(C_AddOns) ~= "table" or type(C_AddOns.IsAddOnLoaded) ~= "function" then
    return false
  end
  local hit = nil
  for _, addon in ipairs(xp.RIVALS) do
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, addon)
    if ok and loaded then
      hit = addon
      break
    end
  end
  if hit == nil then
    return false
  end
  rivalsWarned = true
  ns.say(hit .. " is loaded: two XP bars may show (/vui xp hides ours)")
  return true
end

local function resetTrackers()
  rateTracker = xp.newTracker(xp.clock())
  etaTracker = xp.newTracker(xp.clock(), xp.ETA_WINDOW)
  rankTracker = xp.newTracker(xp.clock(), xp.RANK_WINDOW)
  honorCurrencyTracker = xp.newTracker(xp.clock())
  xp.sessionResetTime(xp.clock()) -- a new session: totals and gain memory restart
  xp.clearSummary() -- observation restarts: the old burst never reports
  xp.clearPending() -- a queued copy belongs to the old session: drop it
  unroutedDing = nil -- a stashed ding belongs to the old session: drop it
  levelStartAt = xp.clock() -- the watched level starts now, ...
  sawLevelStart = false -- ... but unseen: the next ding prints bare
end

function xp.resetSessionState()
  resetTrackers()
  paused = false
end

-- One rep estimate for the bar and the tooltip, so they never
-- disagree. Untracked carries guidance; a capped faction carries its
-- cap label; otherwise a synthetic snapshot flows through the same
-- estimator and longer ETA basis as XP.
local function repEstimate(progress)
  if progress == nil then
    return {
      status = "untracked",
      windowSeconds = rateTracker.window,
      observedSeconds = 0,
      windowXp = 0,
      idleSeconds = nil,
      xpPerHour = nil,
      remainingXp = nil,
      etaSeconds = nil,
      unit = "Rep",
    }
  end
  local now = xp.clock()
  local snap
  if progress.capped then
    snap = { level = 0, xp = 1, req = 1, capped = false }
  else
    snap = { level = progress.level or 0, xp = progress.have, req = progress.need, capped = false }
  end
  local est = xp.estimate(rateTracker, now, snap, paused)
  est.unit = "Rep"
  if progress.capped and not paused then
    est.status = "rep-capped"
    est.capLabel = progress.capLabel
    est.etaSeconds = nil
    return est
  end
  local longEta = xp.etaSeconds(etaTracker, now, est.remainingXp or 0)
  if est.etaSeconds and (est.remainingXp or 0) > 0 then
    est.etaSeconds = longEta or est.etaSeconds
  end
  return est
end

-- One rank estimate for the bar and the tooltip, so they never
-- disagree. Unreadable rank reads as unavailable; otherwise a
-- synthetic snapshot flows through the same estimator as XP, with
-- est.unit set so only the format layer speaks Rank. Rank points
-- land in lumps on BG wins, so rank progress estimates over the
-- long rank window for both rate and ETA: a short window would read
-- empty between wins.
local function honorEstimate(progress)
  if progress == nil then
    return {
      status = "unavailable",
      windowSeconds = rateTracker.window,
      observedSeconds = 0,
      windowXp = 0,
      idleSeconds = nil,
      xpPerHour = nil,
      remainingXp = nil,
      etaSeconds = nil,
      unit = "Rank",
    }
  end
  if progress.capped then
    return {
      status = "honor-capped",
      windowSeconds = rateTracker.window,
      observedSeconds = 0,
      windowXp = 0,
      idleSeconds = nil,
      xpPerHour = nil,
      remainingXp = nil,
      etaSeconds = nil,
      unit = "Rank",
      capLabel = progress.capLabel,
    }
  end
  local now = xp.clock()
  local snap = { level = progress.level or 0, xp = progress.have, req = progress.need, capped = false }
  local est = xp.estimate(rankTracker, now, snap, paused)
  est.unit = "Rank"
  local longEta = xp.etaSeconds(rankTracker, now, est.remainingXp or 0)
  if est.etaSeconds and (est.remainingXp or 0) > 0 then
    est.etaSeconds = longEta or est.etaSeconds
  end
  return est
end

local function refreshRep(o)
  xp.applyGeometry()
  if xp.maybeSwitchRep() then
    resetTrackers()
  end
  local progress = xp.repTracked() and xp.readRepProgress(xp.repTracked()) or nil
  if progress then
    if type(bar.SetAnimatedValues) == "function" then
      bar:SetAnimatedValues(progress.have, 0, progress.need, progress.level)
    else
      bar:SetMinMaxValues(0, progress.need)
      bar:SetValue(progress.have)
    end
    local repEst = repEstimate(progress)
    barText:SetText(xp.repLabel(o, repEst, progress))
    if o.alwaysShow then
      barText:Show()
    end
    applyBarArt(xp.repAtlas(progress))
  else
    if type(bar.SetAnimatedValues) == "function" then
      bar:SetAnimatedValues(0, 0, 1, nil)
    else
      bar:SetMinMaxValues(0, 1)
      bar:SetValue(0)
    end
    barText:SetText(xp.repLabel(o, repEstimate(nil), nil))
    if o.alwaysShow then
      barText:Show()
    end
    applyBarArt(XP_ATLAS, FLARE_XP_ATLAS, LEVELUP_XP_ATLAS)
  end
  -- No overlays in rep mode: rested and quest XP don't exist here.
  restFill:Hide()
  questFill:Hide()
  pip:Hide()
  applyNativeBar()
  xp.barShown(o.shown)
  xp.refreshPin()
end

local function refreshHonor(o)
  xp.applyGeometry()
  local progress = xp.readRankPointsProgress()
  -- Read-only: the baseline moves only on rank events (onHonor),
  -- so a paint never awards or resyncs gains away.
  if progress then
    if type(bar.SetAnimatedValues) == "function" then
      bar:SetAnimatedValues(progress.have, 0, progress.need, progress.level)
    else
      bar:SetMinMaxValues(0, progress.need)
      bar:SetValue(progress.have)
    end
    local hEst = honorEstimate(progress)
    barText:SetText(xp.honorLabel(o, hEst, progress))
    if o.alwaysShow then
      barText:Show()
    end
    applyBarArt(xp.honorArt())
  else
    if type(bar.SetAnimatedValues) == "function" then
      bar:SetAnimatedValues(0, 0, 1, nil)
    else
      bar:SetMinMaxValues(0, 1)
      bar:SetValue(0)
    end
    barText:SetText(xp.honorLabel(o, honorEstimate(nil), nil))
    if o.alwaysShow then
      barText:Show()
    end
    applyBarArt(xp.honorArt())
  end
  -- No overlays in rank mode: rested and quest XP don't exist here.
  restFill:Hide()
  questFill:Hide()
  pip:Hide()
  applyNativeBar()
  xp.barShown(o.shown)
  xp.refreshPin()
end

function xp.refresh()
  local o = xp.opts()
  local now = xp.clock()
  -- Bursts report here: deferred through combat, netted after 0.15s of quiet.
  xp.flushSummary(now)
  -- Battlegrounds pivot the bar to rank whatever the stored mode
  -- is. The 1s ticker re-checks every refresh so zone events that
  -- arrive without us stay covered.
  if xp.checkBattleground() then
    refreshHonor(o)
    return
  end
  if mode == "dormant" then
    xp.barShown(false)
    applyNativeBar()
    xp.hidePin()
    return
  end
  if mode == "rep" then
    refreshRep(o)
    return
  end
  local geo = xp.applyGeometry()
  local est = xp.estimate(rateTracker, now, baseline, paused)
  -- The ETA reads the longer basis (which also prunes it); the rate
  -- window still gates whether any ETA shows at all.
  local longEta = xp.etaSeconds(etaTracker, now, est.remainingXp or 0)
  if est.etaSeconds and (est.remainingXp or 0) > 0 then
    est.etaSeconds = longEta or est.etaSeconds
  end
  local banked = xp.questBank()
  local seg = xp.barSegments(baseline, xp.restedAmount(), banked)
  if seg then
    if type(bar.SetAnimatedValues) == "function" then
      -- Level wraps the ding animation through full and around, the
      -- way the native bar dings; maxLevel stays nil, which the
      -- template reads as never-capped, true whenever we show.
      -- Raw XP, never fractions: the template floors animated values,
      -- and the floor of a fraction is a vanished fill.
      bar:SetAnimatedValues(baseline.xp, 0, baseline.req, baseline.level)
    else
      bar:SetMinMaxValues(0, baseline.req)
      bar:SetValue(baseline.xp)
    end
    barText:SetText(xp.xpLabel(o, est, baseline, seg))
    if o.alwaysShow then
      barText:Show()
    end
    local isRested = seg ~= nil and seg.hasRested
    applyBarArt(
      isRested and RESTED_ATLAS or XP_ATLAS,
      isRested and FLARE_RESTED_ATLAS or FLARE_XP_ATLAS,
      isRested and LEVELUP_RESTED_ATLAS or LEVELUP_XP_ATLAS
    )
    -- Native hides the prediction fill when rested overflows the bar;
    -- a missing API keeps the old behavior and shows it.
    if isRested and restOk and not (seg.restedOverflow and not xp.restedOverflowShown()) then
      restFill:SetWidth(seg.restedEnd * geo.troughW)
      -- Crop, never stretch: the grain maps across the full bar width,
      -- so each span keeps its native shading at any width.
      restFill:SetTexCoord(0, seg.restedEnd, 0, 1)
      restFill:Show()
    else
      restFill:Hide()
    end
    if seg ~= nil and questOk and seg.questEnd > seg.progress then
      questFill:ClearAllPoints()
      questFill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", seg.progress * geo.troughW, 0)
      questFill:SetSize((seg.questEnd - seg.progress) * geo.troughW, FILL_HEIGHT)
      questFill:SetTexCoord(seg.progress, seg.questEnd, 0, 1)
      questFill:Show()
    else
      questFill:Hide()
    end
    -- The rested pip rides the rested reach, hidden at the bar edges
    -- like the native one (hideAtBarEdge), and hidden without rested.
    if pipOk and isRested and seg.restedEnd >= 0.01 and seg.restedEnd <= 0.99 then
      pip:ClearAllPoints()
      pip:SetPoint("CENTER", bar, "LEFT", seg.restedEnd * geo.troughW, geo.pipY)
      pip:Show()
    else
      pip:Hide()
    end
  elseif baseline ~= nil and baseline.capped then
    -- Pinned Experience at the cap has no level progress: an empty bar
    -- reading Max level. Unknown snapshots (no seg, not capped) keep
    -- whatever the last paint left, never a guessed bar.
    if type(bar.SetAnimatedValues) == "function" then
      bar:SetAnimatedValues(0, 0, 1, nil)
    else
      bar:SetMinMaxValues(0, 1)
      bar:SetValue(0)
    end
    barText:SetText(xp.xpLabel(o, xp.estimate(rateTracker, now, baseline, paused), baseline, nil))
    if o.alwaysShow then
      barText:Show()
    end
    applyBarArt(XP_ATLAS, FLARE_XP_ATLAS, LEVELUP_XP_ATLAS)
    restFill:Hide()
    questFill:Hide()
    pip:Hide()
  end
  applyNativeBar()
  xp.barShown(o.shown)
  xp.refreshPin()
end

-- Native hides the prediction fill when rested overflows the bar, but
-- only on the clients that say so. A missing API keeps the old
-- behavior and shows it.
function xp.restedOverflowShown()
  if type(ShouldRestedXpBarDisplayWhenOverflowing) == "function" then
    local ok, show = pcall(ShouldRestedXpBarDisplayWhenOverflowing)
    if ok then
      return show and true or false
    end
  end
  return true
end

-- Tooltips. The tooltip carries the engine the bar replaced: the rate
-- line, the rested and quest reach, the bonus list, and the missing
-- list. It never fires mid-drag: our own drag flag guards it, and a
-- presence-gated IsMouseButtonDown covers drags the flag missed.
local function pressed()
  if dragging then
    return true
  end
  if type(IsMouseButtonDown) == "function" then
    local ok, down = pcall(IsMouseButtonDown)
    if ok and down then
      return true
    end
  end
  return false
end
xp.tooltipSuppressed = pressed

local function tooltipHead(est)
  GameTooltip:SetText(xp.titleText(est), ns.COLORS.gold[1], ns.COLORS.gold[2], ns.COLORS.gold[3])
  GameTooltip:AddLine(xp.subText(est), ns.COLORS.muted[1], ns.COLORS.muted[2], ns.COLORS.muted[3], true)
end

local function tooltipSession()
  GameTooltip:AddLine(xp.sessionLine(xp.clock(), paused), ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
  for _, h in ipairs(xp.historyRows(xp.clock())) do
    GameTooltip:AddLine(h, ns.COLORS.muted[1], ns.COLORS.muted[2], ns.COLORS.muted[3], true)
  end
end

local function tooltipBonuses(which, noneLine)
  GameTooltip:AddLine(" ", ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
  GameTooltip:AddLine("Bonuses", ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
  local bonuses = xp.bonusLines(which)
  if #bonuses == 0 then
    GameTooltip:AddLine(noneLine, ns.COLORS.red[1], ns.COLORS.red[2], ns.COLORS.red[3], true)
  else
    for _, b in ipairs(bonuses) do
      GameTooltip:AddLine(b, ns.COLORS.green[1], ns.COLORS.green[2], ns.COLORS.green[3], true)
    end
  end
  for _, m in ipairs(xp.missingLines(which)) do
    GameTooltip:AddLine(m, ns.COLORS.muted[1], ns.COLORS.muted[2], ns.COLORS.muted[3], true)
  end
end

function xp.showRepTip()
  if pressed() then
    return
  end
  if type(GameTooltip) ~= "table" then
    return
  end
  xp.rememberBonuses("rep")
  local progress = xp.repTracked() and xp.readRepProgress(xp.repTracked()) or nil
  local est = repEstimate(progress)
  GameTooltip:SetOwner(frame, "ANCHOR_TOP")
  GameTooltip:ClearLines()
  tooltipHead(est)
  if progress then
    local stats = xp.repStatsLine(progress)
    if stats then
      GameTooltip:AddLine(progress.name .. ": " .. stats, ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
    else
      GameTooltip:AddLine(
        progress.name .. " — " .. progress.capLabel,
        ns.COLORS.text[1],
        ns.COLORS.text[2],
        ns.COLORS.text[3],
        true
      )
    end
    if progress.pending then
      GameTooltip:AddLine("Paragon reward pending", ns.COLORS.green[1], ns.COLORS.green[2], ns.COLORS.green[3], true)
    end
  end
  local repGoal = xp.goalLineRep(progress, est)
  if repGoal then
    GameTooltip:AddLine(repGoal, ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
  end
  tooltipSession()
  tooltipBonuses("rep", "No rep bonus")
  local pin = xp.repPinned()
  if pin ~= nil then
    local pname = (progress ~= nil and progress.name) or ("faction " .. pin)
    GameTooltip:AddLine("Pinned to " .. pname, ns.COLORS.muted[1], ns.COLORS.muted[2], ns.COLORS.muted[3], true)
  elseif progress then
    GameTooltip:AddLine(
      xp.repFollowingWatched() and "Following watched faction" or "Following latest gains",
      ns.COLORS.muted[1],
      ns.COLORS.muted[2],
      ns.COLORS.muted[3],
      true
    )
  end
  GameTooltip:Show()
end

-- Spendable-honor rate line for the rank tooltip: the trailing-window
-- rate, or collecting-data while the window holds nothing. Nil when
-- the currency API is missing, so the line omits itself instead of
-- guessing.
function xp.honorCurrencyLine(now)
  if xp.readHonorCurrency() == nil then
    return nil
  end
  local d, g = xp.observe(honorCurrencyTracker, now)
  if d > 0 and g > 0 then
    return ("Honor: %s/hr"):format(xp.fmt(g / d * 3600))
  end
  return "Honor: collecting data"
end

function xp.showHonorTip()
  if pressed() then
    return
  end
  if type(GameTooltip) ~= "table" then
    return
  end
  xp.rememberBonuses("honor")
  local progress = xp.readRankPointsProgress()
  local est = honorEstimate(progress)
  GameTooltip:SetOwner(frame, "ANCHOR_TOP")
  GameTooltip:ClearLines()
  tooltipHead(est)
  if progress then
    local stats = xp.honorStatsLine(progress)
    if stats then
      GameTooltip:AddLine(stats, ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
    end
  end
  local currency = xp.honorCurrencyLine(xp.clock())
  if currency then
    GameTooltip:AddLine(currency, ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
  end
  tooltipSession()
  tooltipBonuses("honor", "No rank bonus")
  GameTooltip:Show()
end

function xp.showTip()
  if pressed() then
    return
  end
  if type(GameTooltip) ~= "table" then
    return
  end
  if mode == "rep" then
    xp.showRepTip()
    return
  end
  if mode == "honor" then
    xp.showHonorTip()
    return
  end
  xp.rememberBonuses("xp")
  local est = xp.estimate(rateTracker, xp.clock(), baseline, paused)
  -- The same longer ETA basis refresh() applies, so the tooltip and
  -- the bar never disagree about time-to-level.
  local longEta = xp.etaSeconds(etaTracker, xp.clock(), est.remainingXp or 0)
  if est.etaSeconds and (est.remainingXp or 0) > 0 then
    est.etaSeconds = longEta or est.etaSeconds
  end
  local rested = xp.restedAmount()
  local banked = xp.questBank()
  local seg = xp.barSegments(baseline, rested, banked)
  GameTooltip:SetOwner(frame, "ANCHOR_TOP")
  GameTooltip:ClearLines()
  tooltipHead(est)
  local progress = xp.progressLine(baseline)
  if progress then
    GameTooltip:AddLine(progress, ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
  end
  local bankedXp, ready = xp.questBank()
  local goal = xp.goalLineXP(baseline, est, bankedXp, ready)
  if goal then
    GameTooltip:AddLine(goal, ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3], true)
  end
  if seg then
    local restedRight = xp.restedText(rested, baseline.req)
    if seg.hasRested and seg.restedPct >= 0.5 and restedRight then
      GameTooltip:AddDoubleLine(
        "Rested:",
        restedRight .. " of level",
        ns.COLORS.text[1],
        ns.COLORS.text[2],
        ns.COLORS.text[3],
        ns.COLORS.text[1],
        ns.COLORS.text[2],
        ns.COLORS.text[3]
      )
      -- The rules that change behavior, in the player's terms.
      GameTooltip:AddLine(
        "Kills earn double · 1 rested per 1 base XP",
        ns.COLORS.muted[1],
        ns.COLORS.muted[2],
        ns.COLORS.muted[3],
        true
      )
      GameTooltip:AddLine(
        "Quests are not doubled and cost no rested",
        ns.COLORS.muted[1],
        ns.COLORS.muted[2],
        ns.COLORS.muted[3],
        true
      )
      GameTooltip:AddLine(
        "Cap: " .. xp.commas(1.5 * baseline.req) .. " XP (150% of a level)",
        ns.COLORS.muted[1],
        ns.COLORS.muted[2],
        ns.COLORS.muted[3],
        true
      )
    end
    -- No rested, no rested lines: an empty pool is normal rate, not a gap.
    local questRight = xp.questText(bankedXp, ready, baseline.req)
    if ready > 0 and seg.questEnd > seg.progress and seg.questPct >= 0.5 and questRight then
      local noun = ready == 1 and "quest" or "quests"
      GameTooltip:AddDoubleLine(
        ("%d %s ready:"):format(ready, noun),
        questRight .. " of level",
        ns.COLORS.text[1],
        ns.COLORS.text[2],
        ns.COLORS.text[3],
        ns.COLORS.text[1],
        ns.COLORS.text[2],
        ns.COLORS.text[3]
      )
    end
  end
  tooltipSession()
  tooltipBonuses("xp", "No XP bonus")
  GameTooltip:Show()
end

-- Pinned panel --------------------------------------------------------------
-- Clicking the bar pins the same readout into a VocUI panel that stays
-- open until its x is clicked (or the bar is clicked again). It is
-- session-only: nothing is saved, and stopping the module closes it.
-- The 1-second refresh repaints it, so XP per hour stays live.
local PIN_WIDTH = 340
local PIN_LINE_HEIGHT = 14

function xp.isPinned()
  return pinOpen
end

-- The user-dragged panel anchor ({ point, relPoint, x, y } against
-- UIParent), or nil while the panel still follows the bar.
function xp.isPinDragging()
  return pinDragging
end

function xp.pinPosition()
  if pinPos == nil then
    return nil
  end
  return { point = pinPos.point, relPoint = pinPos.relPoint, x = pinPos.x, y = pinPos.y }
end

local function pinAdd(lines, text, token)
  if text == nil or text == "" then
    return
  end
  lines[#lines + 1] = { text = text, token = token or "text" }
end

-- The pinned lines, in tooltip order for the current mode: title and
-- sub-line, progress, goal, session and history, then bonuses.
function xp.pinLines()
  local lines = {}
  if mode == "rep" then
    local progress = xp.repTracked() and xp.readRepProgress(xp.repTracked()) or nil
    local est = repEstimate(progress)
    pinAdd(lines, xp.titleText(est), "gold")
    pinAdd(lines, xp.subText(est), "muted")
    if progress then
      local stats = xp.repStatsLine(progress)
      if stats then
        pinAdd(lines, progress.name .. ": " .. stats, "text")
      else
        pinAdd(lines, progress.name .. " — " .. progress.capLabel, "text")
      end
      if progress.pending then
        pinAdd(lines, "Paragon reward pending", "green")
      end
    end
    pinAdd(lines, xp.goalLineRep(progress, est), "text")
  elseif mode == "honor" then
    local progress = xp.readRankPointsProgress()
    local est = honorEstimate(progress)
    pinAdd(lines, xp.titleText(est), "gold")
    pinAdd(lines, xp.subText(est), "muted")
    if progress then
      pinAdd(lines, xp.honorStatsLine(progress), "text")
    end
    pinAdd(lines, xp.honorCurrencyLine(xp.clock()), "text")
  else
    local est = xp.estimate(rateTracker, xp.clock(), baseline, paused)
    local longEta = xp.etaSeconds(etaTracker, xp.clock(), est.remainingXp or 0)
    if est.etaSeconds and (est.remainingXp or 0) > 0 then
      est.etaSeconds = longEta or est.etaSeconds
    end
    pinAdd(lines, xp.titleText(est), "gold")
    pinAdd(lines, xp.subText(est), "muted")
    pinAdd(lines, xp.progressLine(baseline), "text")
    local bankedXp, ready = xp.questBank()
    pinAdd(lines, xp.goalLineXP(baseline, est, bankedXp, ready), "text")
    local seg = xp.barSegments(baseline, xp.restedAmount(), bankedXp)
    if seg and baseline then
      local restedRight = xp.restedText(xp.restedAmount(), baseline.req)
      if seg.hasRested and seg.restedPct >= 0.5 and restedRight then
        pinAdd(lines, "Rested: " .. restedRight .. " of level", "text")
      end
      local questRight = xp.questText(bankedXp, ready, baseline.req)
      if ready > 0 and seg.questEnd > seg.progress and seg.questPct >= 0.5 and questRight then
        local noun = ready == 1 and "quest" or "quests"
        pinAdd(lines, ("%d %s ready: "):format(ready, noun) .. questRight .. " of level", "text")
      end
    end
  end
  pinAdd(lines, xp.sessionLine(xp.clock(), paused), "text")
  for _, h in ipairs(xp.historyRows(xp.clock())) do
    pinAdd(lines, h, "muted")
  end
  pinAdd(lines, "Bonuses", "text")
  local which = mode == "rep" and "rep" or (mode == "honor" and "honor" or "xp")
  local bonuses = xp.bonusLines(which)
  if #bonuses == 0 then
    pinAdd(lines, which == "xp" and "No XP bonus" or (which == "rep" and "No rep bonus" or "No rank bonus"), "red")
  else
    for _, b in ipairs(bonuses) do
      pinAdd(lines, b, "green")
    end
  end
  for _, m in ipairs(xp.missingLines(which)) do
    pinAdd(lines, m, "muted")
  end
  return lines
end

local function setLineColor(fs, token)
  local c = ns.COLORS[token] or ns.COLORS.text
  if type(fs.SetTextColor) == "function" then
    pcall(fs.SetTextColor, fs, c[1], c[2], c[3])
  end
end

local function buildPinPanel()
  if pinPanel ~= nil then
    return pinPanel
  end
  local ok, panel = pcall(CreateFrame, "Frame", "VocUIXpPinFrame", UIParent, "TooltipBackdropTemplate")
  if not ok or panel == nil then
    panel = CreateFrame("Frame", "VocUIXpPinFrame", UIParent)
  end
  pinPanel = panel
  -- Native tooltip chrome: the SharedTooltipTemplate strata, the
  -- TooltipBackdropTemplate NineSlice (which loads the default
  -- tooltip background and border colors itself), and below the
  -- GameTooltip font objects Blizzard's own tooltips render with.
  if type(panel.SetFrameStrata) == "function" then
    pcall(panel.SetFrameStrata, panel, "TOOLTIP")
  end
  panel:SetSize(PIN_WIDTH, 80)
  if type(panel.SetClampedToScreen) == "function" then
    panel:SetClampedToScreen(true)
  end
  if type(panel.EnableMouse) == "function" then
    panel:EnableMouse(true)
  end
  if type(panel.SetMovable) == "function" then
    panel:SetMovable(true)
  end
  if type(panel.RegisterForDrag) == "function" then
    panel:RegisterForDrag("LeftButton")
  end
  panel:SetScript("OnDragStart", function()
    pinDragging = true
    panel:StartMoving()
  end)
  panel:SetScript("OnDragStop", function()
    pinDragging = false
    panel:StopMovingOrSizing()
    local point, _, relPoint, x, y = panel:GetPoint(1)
    if point ~= nil then
      pinPos = { point = point, relPoint = relPoint or point, x = x or 0, y = y or 0 }
    end
    xp.refreshPin()
  end)
  panel:Hide()
  pinTitle = panel:CreateFontString(nil, "OVERLAY", "GameTooltipHeaderText")
  pinTitle:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -10)
  pinTitle:SetText("Experience")
  panel.title = pinTitle
  setLineColor(pinTitle, "gold")
  local close = CreateFrame("Button", nil, panel)
  close:SetSize(20, 20)
  close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -4)
  pinCloseLabel = close:CreateFontString(nil, "OVERLAY", "GameTooltipHeaderText")
  pinCloseLabel:SetPoint("CENTER", close, "CENTER", 0, 0)
  pinCloseLabel:SetText("x")
  close.label = pinCloseLabel
  setLineColor(pinCloseLabel, "muted")
  close:SetScript("OnClick", function()
    xp.closePin()
  end)
  close:SetScript("OnEnter", function()
    setLineColor(pinCloseLabel, "gold")
    if type(GameTooltip) == "table" then
      GameTooltip:SetOwner(close, "ANCHOR_RIGHT")
      GameTooltip:SetText("Close", ns.COLORS.text[1], ns.COLORS.text[2], ns.COLORS.text[3])
      GameTooltip:Show()
    end
  end)
  close:SetScript("OnLeave", function()
    setLineColor(pinCloseLabel, "muted")
    if type(GameTooltip) == "table" then
      GameTooltip:Hide()
    end
  end)
  panel.closeButton = close
  return panel
end

-- Repaint the pinned panel from live data. Returns false when it is
-- not pinned, so refresh paths can call it unconditionally.
function xp.refreshPin()
  if not pinOpen or frame == nil then
    return false
  end
  if pinDragging then
    -- Mid-drag the engine owns the panel's anchor: clearing and
    -- re-setting its point here (the 1-second refresh) snapped a
    -- panel being dragged to the screen edge back to its old anchor.
    -- Repaint resumes on drag stop.
    return true
  end
  if mode == "dormant" or not xp.opts().shown then
    xp.hidePin()
    return false
  end
  local panel = buildPinPanel()
  local lines = xp.pinLines()
  if #lines > 0 then
    pinTitle:SetText(lines[1].text)
    table.remove(lines, 1)
  end
  for i, line in ipairs(lines) do
    local fs = pinLinePool[i]
    if fs == nil then
      fs = panel:CreateFontString(nil, "OVERLAY", "GameTooltipText")
      pinLinePool[i] = fs
    end
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -(10 + i * PIN_LINE_HEIGHT))
    if type(fs.SetJustifyH) == "function" then
      pcall(fs.SetJustifyH, fs, "LEFT")
    end
    fs:SetText(line.text)
    setLineColor(fs, line.token)
    fs:Show()
  end
  for i = #lines + 1, #pinLinePool do
    pinLinePool[i]:Hide()
  end
  panel:SetSize(PIN_WIDTH, 28 + (#lines + 1) * PIN_LINE_HEIGHT)
  panel:ClearAllPoints()
  if pinPos ~= nil then
    -- Dragged free of the bar: refresh repaints text, never position.
    panel:SetPoint(pinPos.point, UIParent, pinPos.relPoint, pinPos.x, pinPos.y)
  else
    panel:SetPoint("BOTTOM", frame, "TOP", 0, 6)
  end
  panel:Show()
  return true
end

function xp.hidePin()
  pinOpen = false
  pinDragging = false
  if pinPanel ~= nil then
    pinPanel:Hide()
  end
end

function xp.openPin()
  if mode == "dormant" then
    return false
  end
  pinOpen = true
  if type(GameTooltip) == "table" then
    GameTooltip:Hide()
  end
  ns.play("open")
  xp.refreshPin()
  return true
end

function xp.closePin()
  if not pinOpen then
    return false
  end
  xp.hidePin()
  ns.play("close")
  return true
end

function xp.togglePin()
  if pinOpen then
    xp.closePin()
    return false
  end
  return xp.openPin()
end

-- Snapshots and the cap ---------------------------------------------------
local function readSnapshot()
  -- Data not loaded yet: a missing API anywhere in the chain reads an
  -- unknown snapshot, never an error. The estimator reports it as
  -- unavailable and the bar paints nothing until real data lands.
  if type(UnitXPMax) ~= "function" or type(UnitLevel) ~= "function" or type(UnitXP) ~= "function" then
    return { level = 0, xp = 0, req = 0, capped = false }
  end
  local okMax, max = pcall(UnitXPMax, "player")
  local okLevel, level = pcall(UnitLevel, "player")
  if not okMax or not okLevel then
    return { level = 0, xp = 0, req = 0, capped = false }
  end
  if xp.isLevelCapped(level, max) then
    return { level = level, xp = 0, req = 1, capped = true }
  end
  local okXp, current = pcall(UnitXP, "player")
  if not okXp then
    return { level = 0, xp = 0, req = 0, capped = false }
  end
  return { level = level, xp = current, req = max, capped = false }
end
xp.readSnapshot = readSnapshot

-- Effective max level, after GameRulesUtil.GetEffectiveMaxLevelForPlayer
-- (Blizzard_SharedXML/GameRulesUtil.lua): the player's own
-- expansion max, capped by the per-player max. Missing pieces degrade
-- toward GetMaxPlayerLevel, then toward nothing (nil = unknown).
function xp.effectiveMaxLevel()
  local expansion, perPlayer
  if type(GetMaxLevelForPlayerExpansion) == "function" then
    local ok, v = pcall(GetMaxLevelForPlayerExpansion)
    if ok then
      expansion = v
    end
  end
  if type(GetMaxPlayerLevel) == "function" then
    local ok, v = pcall(GetMaxPlayerLevel)
    if ok then
      perPlayer = v
    end
  end
  if not xp.finite(expansion) or not xp.finite(perPlayer) then
    if xp.finite(perPlayer) then
      return perPlayer
    end
    return nil
  end
  return math.min(expansion, perPlayer)
end

-- Capped test, mirroring GameRulesUtil.IsPlayerAtEffectiveMaxLevel:
-- a level comparison, never UnitXPMax == 0. At cap the client now
-- reports a phantom requirement instead of zeroing, so max == 0
-- survives only as the last-resort fallback when no max-level API
-- exists at all.
function xp.isLevelCapped(level, max)
  if not xp.finite(level) then
    return false
  end
  local cap = xp.effectiveMaxLevel()
  if xp.finite(cap) then
    return level >= cap
  end
  if xp.finite(max) then
    return max == 0
  end
  return false
end

-- Modes ------------------------------------------------------------------
-- Leveling characters track XP; max-level characters track reputation
-- (or go dormant when repMode is off); an instanced battleground
-- pivots any of them to rank points until it ends. Each mode owns its
-- event set; entering-world, cap-change, regen, and aura signals stay
-- registered in every active mode. Entering a mode restarts
-- observation: a rate never spans two different progressions.
local function setEvents(list, on)
  for _, e in ipairs(list) do
    if on then
      frame:RegisterEvent(e)
    else
      frame:UnregisterEvent(e)
    end
  end
end

function xp.getMode()
  return mode
end

function xp.isPaused()
  return paused
end

function xp.honorBaselineRead()
  return honorBaseline
end

function xp.setHonorBaseline(progress)
  honorBaseline = progress
end

local function enterXPMode()
  mode = "xp"
  xp.setRepBaseline(nil)
  xp.setHonorBaseline(nil)
  xp.setHonorCurrencyBaseline(nil)
  setEvents(repEvents, false)
  setEvents(honorEvents, false)
  setEvents(xpEvents, true)
  frame:RegisterEvent("UNIT_AURA")
  if not ticker and type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
    ticker = C_Timer.NewTicker(1, xp.refresh)
  end
end

local function enterRepMode()
  mode = "rep"
  xp.setHonorBaseline(nil)
  xp.setHonorCurrencyBaseline(nil)
  setEvents(xpEvents, false)
  setEvents(honorEvents, false)
  setEvents(repEvents, true)
  frame:RegisterEvent("UNIT_AURA")
  if not ticker and type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
    ticker = C_Timer.NewTicker(1, xp.refresh)
  end
  xp.resetRepCache()
  xp.scanRepGains() -- seed the cache: arriving gains diff, nothing awards
  local id = xp.resolveRepFaction()
  xp.setRepBaseline(id and xp.readRepProgress(id) or nil)
  xp.resetSessionState()
  paused = false
  local o = xp.opts()
  if not o.repAnnounced then
    o.repAnnounced = true
    ns.say("tracking reputation at max level (/vui xp rep to turn it off)")
  end
end

local function enterHonorMode()
  mode = "honor"
  setEvents(xpEvents, false)
  setEvents(repEvents, false)
  setEvents(honorEvents, true)
  frame:RegisterEvent("UNIT_AURA")
  if not ticker and type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
    ticker = C_Timer.NewTicker(1, xp.refresh)
  end
  xp.setHonorBaseline(xp.readRankPointsProgress())
  xp.setHonorCurrencyBaseline(xp.readHonorCurrency())
  xp.resetSessionState()
  paused = false
end

local function enterDormant()
  mode = "dormant"
  xp.barShown(false)
  paused = false
  if ticker then
    ticker:Cancel()
    ticker = nil
  end
  setEvents(xpEvents, false)
  setEvents(repEvents, false)
  setEvents(honorEvents, false)
  frame:UnregisterEvent("UNIT_AURA")
  applyNativeBar()
end

-- Enter the mode a snapshot calls for. A display pin holds one bar
-- everywhere and wins over everything below; auto derives the mode
-- from the snapshot as before. Entering rep mode or waking from
-- dormancy restarts observation; callers already reset when the
-- character itself changed.
local function activateMode(snap)
  local disp = xp.display()
  if disp == "xp" then
    if mode ~= "xp" then
      xp.resetSessionState()
    end
    baseline = snap -- callers pass the current snapshot: resync, add nothing
    enterXPMode()
  elseif disp == "rep" then
    if mode ~= "rep" then
      enterRepMode()
    end
  elseif disp == "honor" then
    if mode ~= "honor" then
      enterHonorMode()
    end
  elseif snap.capped and xp.opts().repMode then
    if mode ~= "rep" then
      enterRepMode()
    end
  elseif snap.capped then
    enterDormant()
  elseif mode ~= "xp" then
    xp.resetSessionState()
    enterXPMode()
  else
    enterXPMode()
  end
end

-- Battleground pivot, called from refresh and the zone/rank events:
-- entering starts fresh observation, leaving restores XP/rep below.
-- Returns true while rank owns the bar.
function xp.checkBattleground()
  -- A display pin holds its bar everywhere: only auto switches.
  if xp.display() ~= "auto" then
    return mode == "honor"
  end
  if xp.inBattleground() then
    if mode ~= "honor" then
      enterHonorMode()
    end
    return true
  end
  if mode == "honor" then
    -- Left the battleground: restore the stored progression's mode.
    -- A fresh snapshot resyncs without awards; history stays.
    baseline = readSnapshot()
    activateMode(baseline)
  end
  return false
end

-- Apply the display pin now, so slash applies immediately: pins enter
-- their mode at once, auto re-derives from the world.
function xp.applyDisplay()
  local disp = xp.display()
  if disp == "auto" then
    if not xp.checkBattleground() then
      activateMode(readSnapshot())
    end
  elseif disp == "xp" then
    if mode ~= "xp" then
      xp.resetSessionState()
    end
    baseline = readSnapshot()
    enterXPMode()
  elseif disp == "rep" then
    if mode ~= "rep" then
      enterRepMode()
    end
  elseif disp == "honor" then
    if mode ~= "honor" then
      enterHonorMode()
    end
  end
  xp.refresh()
end

-- Rank gains arrive as faction updates: re-read progress, then
-- reconstruct at most one award from the baseline delta, exactly like
-- the XP path. A repeat event at the same value only resyncs. Rank
-- points feed the long rank window; session, history, and burst lines
-- carry the rank kind, so rank points never read as Honor.
local function onHonor()
  if mode ~= "honor" then
    -- Only auto switches on a stray rank event; pins hold their bar.
    if xp.display() == "auto" and xp.inBattleground() then
      enterHonorMode()
    end
    if mode ~= "honor" then
      return
    end
  end
  local snap = xp.readRankPointsProgress()
  if snap == nil then
    xp.refresh()
    return
  end
  local old = honorBaseline
  if not paused and old ~= nil then
    local award = xp.honorGain(old, snap)
    if award and award > 0 then
      local stamp = xp.clock()
      xp.addAward(rankTracker, stamp, award)
      xp.sessionNote(stamp, "rank", award)
      xp.noteHistory(stamp, "rank", award, "Battleground")
      xp.noteSummaryGain(stamp, "rank", nil, nil, award)
    end
  end
  local msg = old ~= nil and xp.honorLevelMessage(old, snap) or nil
  if msg then
    ns.say(msg)
  end
  honorBaseline = snap
  xp.refresh()
end

-- Rank-currency gains arrive as CURRENCY_DISPLAY_UPDATE: re-read the
-- wallet, award positive deltas to the currency tracker, and resync
-- the baseline either way (spending moves the stock down and never
-- awards). Filtered to the rank currency; every other currency only
-- resyncs nothing and returns. Tracked only in rank mode: elsewhere
-- the wallet moves for reasons the bar does not report.
local function onHonorCurrency(currencyType)
  if mode ~= "honor" then
    return
  end
  if type(currencyType) == "number" and currencyType ~= xp.HONOR_CURRENCY_ID then
    return
  end
  local amount = xp.readHonorCurrency()
  if amount == nil then
    return
  end
  local old = honorCurrencyBaseline
  honorCurrencyBaseline = amount
  if old == nil or paused then
    xp.refresh()
    return
  end
  if amount > old then
    xp.addAward(honorCurrencyTracker, xp.clock(), amount - old)
  end
  xp.refresh()
end

function xp.setHonorCurrencyBaseline(amount)
  honorCurrencyBaseline = amount
end

function xp.honorCurrencyBaselineRead()
  return honorCurrencyBaseline
end

-- Rep gains arrive as faction updates: rescan for the latest gainer,
-- re-resolve (following it when nothing is watched), then reconstruct
-- at most one award for the tracked faction from its baseline delta,
-- exactly like the XP path.
--
-- FACTION_STANDING_CHANGED carries the gainer faction ID outright,
-- ByID-readable whatever the headers do, so the payload is the primary
-- signal and the index scan stays the fallback for UPDATE_FACTION,
-- which carries none. Lifetime Paragon values and friendship standings
-- live outside FactionData.currentStanding; the payload standing only
-- compares for standard/renown rows, anything else follows when
-- readable.
local function notePayloadGain(factionID, updatedStanding)
  if type(factionID) ~= "number" then
    return
  end
  local special = false
  if
    type(C_Reputation) == "table"
    and type(C_Reputation.IsFactionParagonForCurrentPlayer) == "function"
    and C_Reputation.IsFactionParagonForCurrentPlayer(factionID)
  then
    special = true
  end
  if not special and type(C_GossipInfo) == "table" and type(C_GossipInfo.GetFriendshipReputation) == "function" then
    local repInfo = C_GossipInfo.GetFriendshipReputation(factionID)
    if
      type(repInfo) == "table"
      and type(repInfo.friendshipFactionID) == "number"
      and repInfo.friendshipFactionID > 0
    then
      special = true
    end
  end
  if not special then
    local cached = xp.repCachedStanding(factionID)
    if xp.finite(cached) and xp.finite(updatedStanding) and updatedStanding <= cached then
      -- A loss or a no-op resyncs the cache like the scan: it never
      -- steals tracking.
      xp.resyncRepStanding(factionID, updatedStanding)
      return
    end
  end
  -- First sighting follows: the resolver revalidates readability, so
  -- a dead row never sticks.
  xp.noteRepGain(factionID)
end

local function onRep(gainedID, updatedStanding, renownLevel)
  if renownLevel then
    -- A renown level-up is a gain by definition: the in-level
    -- standing resets low and reads as a loss to standing compares.
    xp.noteRepGain(gainedID)
  else
    notePayloadGain(gainedID, updatedStanding)
  end
  xp.noteRepGain(xp.scanRepGains())
  if xp.maybeSwitchRep() then
    xp.refresh()
    return
  end
  local tracked = xp.repTracked()
  if tracked then
    local snap = xp.readRepProgress(tracked)
    if snap == nil then
      -- Tracked faction went unreadable: resolve again (usually the
      -- untracked state) instead of awarding against stale reads.
      xp.maybeSwitchRep()
    else
      if not paused then
        local award = xp.repGain(xp.repBaselineRead(), snap)
        if award then
          local stamp = xp.clock()
          xp.addAward(rateTracker, stamp, award)
          xp.addAward(etaTracker, stamp, award)
          xp.sessionNote(stamp, "rep", award)
          xp.noteHistory(stamp, "rep", award, snap.name)
          xp.noteSummaryGain(stamp, "rep", tracked, snap.name, award)
        end
      end
      local rankMsg = xp.repRankMessage(xp.repBaselineRead(), snap)
      if rankMsg then
        ns.say(rankMsg)
      end -- ranks stay local: dings alone route
      xp.setRepBaseline(snap)
      xp.checkGoalReachedRep(snap)
    end
  end
  xp.refresh()
end

-- The ding, in two halves. The local line prints from whichever
-- event sees the new level first; the second sees equal levels and
-- stays silent -- either order reports exactly once. The routed copy
-- waits for PLAYER_LEVEL_UP and routes there only. The XP update
-- fires at the killing blow, mid-combat-log, where a send dies to a
-- taint block even outside lockdown; LEVEL_UP is the cooler moment.
-- Stashed outside pause: the line is a fact about the character, not
-- tracked data.
-- The ding line: "Ding 25 (3h 12m)". The parenthetical is the time
-- the finished level took, shown only when this session saw that
-- level begin. Shares the bar's long-ETA shape.
function xp.dingLine(level)
  if sawLevelStart and type(levelStartAt) == "number" and levelStartAt > 0 then
    local spent = xp.clock() - levelStartAt
    if xp.finite(spent) and spent >= 0 then
      return ("Ding %d (%s)"):format(level, xp.formatEtaLong(spent))
    end
  end
  return ("Ding %d"):format(level)
end

local function maybeAnnounceDing(old, snap)
  if old ~= nil and type(old.level) == "number" and type(snap.level) == "number" and snap.level > old.level then
    local line = xp.dingLine(snap.level)
    ns.say(line)
    unroutedDing = line
    levelStartAt = xp.clock() -- the new level starts with its ding
    sawLevelStart = true
  end
end

-- Route the stashed ding, if any. Called on PLAYER_LEVEL_UP only, so
-- the XP update never sends. A missing copy is never an error: the
-- local line above already kept the fact.
local function routeDing()
  if unroutedDing == nil then
    return
  end
  local line = unroutedDing
  unroutedDing = nil
  xp.announce(line)
end

-- The XP bar is the single authoritative award source: each update
-- reconstructs at most one gain from the snapshot delta and stamps it
-- with the receipt time. Actual awarded XP already includes every
-- bonus, so nothing is ever multiplied twice.
local function onXP()
  local snap = readSnapshot()
  if snap.capped then
    maybeAnnounceDing(baseline, snap)
    baseline = snap
    xp.checkGoalReachedXP(snap)
    activateMode(snap)
    return
  end
  if not paused then
    local gained = xp.gain(baseline, snap)
    if gained then
      local stamp = xp.clock()
      xp.addAward(rateTracker, stamp, gained)
      xp.addAward(etaTracker, stamp, gained)
      xp.sessionNote(stamp, "xp", gained)
      local quest = lastTurnInAt ~= nil and (stamp - lastTurnInAt) < 5
      xp.noteHistory(stamp, "xp", gained, quest and "Quest" or nil)
      xp.noteSummaryGain(stamp, "xp", nil, nil, gained)
    end
  end
  maybeAnnounceDing(baseline, snap)
  baseline = snap
  xp.checkGoalReachedXP(snap)
  xp.refresh()
end

-- The ding's routing moment: onXP above already printed a
-- first-seen ding and stashed it, so this usually only routes the
-- stash with no award -- the XP path stays the single authoritative
-- award source, so event order cannot double-count it. When LEVEL_UP
-- runs first it prints and routes here instead. A repeat event at the
-- same level only resyncs. The fanfare itself stays the client's
-- own: no sound for it exists in Blizzard's UI source, so the bar
-- adds no sound of its own.
local function onLevelUp()
  local snap = readSnapshot()
  maybeAnnounceDing(baseline, snap)
  routeDing() -- the sole routing moment: the XP update only stashes
  baseline = snap
  xp.checkGoalReachedXP(snap)
  if snap.capped then
    activateMode(snap)
  end
end

-- Slash-facing commands ---------------------------------------------------
-- The one main action: show or hide the bar.
function xp.toggle()
  local o = xp.opts()
  o.shown = not o.shown
  xp.refresh()
  if mode == "dormant" then
    ns.say("max level (stays hidden)")
  else
    ns.play(o.shown and "open" or "close")
    ns.say(o.shown and "shown" or "hidden")
  end
end

function xp.setLocked(on)
  local o = xp.opts()
  o.locked = on and true or false
  xp.refresh()
  ns.play(o.locked and "on" or "off")
  ns.say(o.locked and "locked" or "unlocked, drag to move")
end

function xp.togglePause()
  paused = not paused
  if not paused then
    -- Resume restarts observation: the paused interval holds no
    -- timestamped awards, so history cannot span it.
    resetTrackers()
    baseline = readSnapshot()
    if mode == "rep" then
      xp.setRepBaseline(xp.repTracked() and xp.readRepProgress(xp.repTracked()) or nil)
    end
    if mode == "honor" then
      xp.setHonorBaseline(xp.readRankPointsProgress())
      xp.setHonorCurrencyBaseline(xp.readHonorCurrency())
    end
  end
  xp.refresh()
  ns.play(paused and "off" or "on")
  ns.say(paused and "paused" or "resumed")
end

function xp.resetSession()
  xp.resetSessionState()
  baseline = readSnapshot()
  if mode == "rep" then
    xp.setRepBaseline(xp.repTracked() and xp.readRepProgress(xp.repTracked()) or nil)
  end
  if mode == "honor" then
    xp.setHonorBaseline(xp.readRankPointsProgress())
    xp.setHonorCurrencyBaseline(xp.readHonorCurrency())
  end
  xp.refresh()
  ns.play("on")
  ns.say("session reset")
end

function xp.toggleRep()
  local o = xp.opts()
  o.repMode = not o.repMode
  if o.repMode then
    -- On at cap wakes rep mode at once; leveling picks it up at the cap.
    activateMode(readSnapshot())
  elseif mode == "rep" then
    enterDormant()
  end
  xp.refresh()
  ns.play(o.repMode and "on" or "off")
  ns.say(o.repMode and "reputation tracking on" or "reputation tracking off")
end

function xp.repAuto()
  xp.opts().repPin = 0
  if mode == "rep" then
    xp.maybeSwitchRep()
  end
  xp.refresh()
  ns.play("on")
  ns.say("following watched or latest gains")
end

function xp.repTrack(arg)
  local id = tonumber(arg) or xp.findFactionByName(arg)
  if type(id) == "number" and xp.readRepProgress(id) then
    xp.opts().repPin = id
    if mode == "rep" then
      xp.maybeSwitchRep()
    end
    xp.refresh()
    ns.play("on")
    local pinned = xp.readRepProgress(id)
    ns.say("pinned to " .. (pinned and pinned.name or ("faction " .. id)))
  else
    ns.say("no readable faction matches " .. arg)
  end
end

function xp.showDensity()
  ns.say("bar text " .. xp.density() .. " (minimal, standard, or full)")
end

function xp.setDensity(d)
  if xp.DENSITIES[d] then
    xp.opts().density = d
    xp.refresh()
    ns.play("on")
    ns.say("bar text " .. d)
  else
    xp.showDensity()
  end
end

function xp.showDisplay()
  ns.say("bar display " .. xp.display() .. " (auto, xp, rep, or honor)")
end

function xp.setDisplay(d)
  if xp.DISPLAYS[d] then
    xp.opts().display = d
    xp.applyDisplay()
    ns.play("on")
    ns.say("bar display " .. d)
  else
    xp.showDisplay()
  end
end

function xp.showGoal()
  local target = xp.goalTarget()
  ns.say(target and ("goal " .. xp.opts().goal) or "no goal (try /vui xp goal 50 or /vui xp goal clear)")
end

function xp.clearGoal()
  xp.opts().goal = ""
  ns.play("off")
  ns.say("goal cleared")
end

function xp.setGoal(s)
  local n = tonumber(s)
  if n ~= nil and n >= 1 and n == math.floor(n) then
    xp.opts().goal = tostring(n)
    ns.play("on")
    ns.say("goal " .. tostring(n))
  else
    ns.say("goal takes a level or rank number, or clear")
  end
end

function xp.showAnnounce()
  ns.say("ding announcements to " .. xp.announceChannel() .. " (off, party, or guild)")
end

function xp.setAnnounce(channel)
  local o = xp.opts()
  o.announce = channel
  xp.refresh()
  ns.play(o.announce ~= "off" and "on" or "off")
  ns.say("ding announcements to " .. o.announce)
end

-- Diagnostics for a live ding test (/vui xp diag): one
-- player-initiated dump of the announcement inputs, so a level-up can
-- be reported with facts instead of memory. Prints only when asked:
-- no new events, no new timers, no spam. Every read is nil-safe and
-- every external call is presence-gated and pcall-guarded, so diag
-- itself never errors.
function xp.diagCapture()
  local grabber, sack = false, false
  if type(C_AddOns) == "table" and type(C_AddOns.IsAddOnLoaded) == "function" then
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "!BugGrabber")
    if ok and loaded then
      grabber = true
    end
    ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "BugSack")
    if ok and loaded then
      sack = true
    end
  end
  return grabber, sack
end

-- One-line summary of the announcement inputs. Nil-safe: an unknown
-- snapshot reads as unknown, never an error, mirroring readSnapshot's
-- unknown shape.
function xp.diagText(snap, modeStr, isPaused, cap, grabber, sack)
  local head = "level unknown"
  if type(snap) == "table" and type(snap.level) == "number" then
    if snap.capped then
      head = ("level %d (capped)"):format(snap.level)
    elseif type(snap.xp) == "number" and type(snap.req) == "number" and snap.req > 0 then
      local pct = math.floor(snap.xp / snap.req * 100 + 0.5)
      head = ("level %d, %d/%d (%d%%)"):format(snap.level, snap.xp, snap.req, pct)
    else
      head = ("level %d (xp unknown)"):format(snap.level)
    end
  end
  if type(modeStr) ~= "string" or modeStr == "" then
    modeStr = "unknown"
  end
  local capText = "unknown"
  if type(cap) == "number" then
    capText = ("%d"):format(cap)
  end
  local capture = "none"
  if grabber and sack then
    capture = "BugGrabber+BugSack"
  elseif grabber then
    capture = "BugGrabber only"
  elseif sack then
    capture = "BugSack only"
  end
  return ("%s, mode=%s, paused=%s, maxLevel=%s, capture=%s"):format(
    head,
    modeStr,
    isPaused and "yes" or "no",
    capText,
    capture
  )
end

function xp.diag()
  local snap = readSnapshot()
  local grabber, sack = xp.diagCapture()
  ns.say("diag " .. xp.diagText(snap, mode, paused, xp.effectiveMaxLevel(), grabber, sack))
  if grabber then
    print("  capture: BugGrabber loaded" .. (sack and ", BugSack loaded" or ", BugSack missing (/bugsack stays shut)"))
  else
    print("  capture: !BugGrabber missing, Lua errors will not persist (install !BugGrabber + BugSack)")
  end
  local channel = xp.announceChannel()
  local route = "lines stay local"
  if channel == "guild" then
    route = xp.inGuildNow() and "guild chat reachable" or "guild chat unreachable, lines stay local"
  elseif channel == "party" then
    route = xp.inGroupNow() and "party chat reachable" or "solo, lines stay local"
  end
  print("  announce: " .. channel .. " (" .. route .. ")")
  if xp.lastBlock ~= nil then
    print("  last block: " .. xp.lastBlock .. " (a routed copy died to taint; see BugSack)")
  end
  print("  after the ding: /reload, then read WTF/Account/<account>/SavedVariables/!BugGrabber.lua")
end

-- Lifecycle ---------------------------------------------------------------
local function onEvent(_, event, arg1, arg2)
  if event == "PLAYER_ENTERING_WORLD" then
    xp.enterWorld()
    return
  elseif event == "PLAYER_MAX_LEVEL_UPDATE" then
    -- Cap raised (or lowered): re-derive the mode from a fresh
    -- snapshot. A raise wakes everything; staying capped is a no-op.
    -- A battleground keeps the rank bar whatever the cap does.
    baseline = readSnapshot()
    if not xp.checkBattleground() then
      activateMode(baseline)
    end
    xp.refresh()
    return
  end
  if event == "UNIT_AURA" then
    if arg1 ~= "player" then
      return
    end
    xp.rememberBonuses(mode) -- eat-then-fight with no hover between still holds
  elseif event == "PLAYER_XP_UPDATE" then
    onXP()
  elseif event == "PLAYER_LEVEL_UP" then
    onLevelUp()
  elseif event == "UPDATE_FACTION" then
    -- Rank points arrive as faction updates; in rank mode they belong
    -- to the rank path, never the rep one.
    if mode == "honor" then
      onHonor()
    else
      onRep()
    end
  elseif event == "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" then
    if mode == "honor" then
      onHonor()
    else
      onRep(arg1, nil, true)
    end
  elseif event == "FACTION_STANDING_CHANGED" then
    onRep(arg1, arg2, false)
  elseif event == "HONOR_XP_UPDATE" or event == "HONOR_LEVEL_UPDATE" then
    onHonor()
  elseif event == "CURRENCY_DISPLAY_UPDATE" then
    if mode == "honor" then
      onHonorCurrency(arg1)
    end
  elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_NEW_AREA" then
    -- Crossing into or out of a battleground pivots the bar; the
    -- ticker re-check covers a missed zone event, so this is cheap.
    xp.checkBattleground()
  elseif event == "PLAYER_REGEN_ENABLED" then
    xp.flushAnnounce() -- combat's end releases one queued copy, if any
  elseif event == "ADDON_ACTION_BLOCKED" then
    xp.onActionBlocked(arg1, arg2) -- our own taint blocks, for diag
  elseif event == "QUEST_TURNED_IN" then
    xp.noteTurnIn(xp.clock()) -- a gain landing now is a quest turn-in
    xp.scanQuestXp()
  elseif
    event == "QUEST_LOG_UPDATE"
    or event == "QUEST_ACCEPTED"
    or event == "QUEST_REMOVED"
    or event == "QUEST_COMPLETE"
  then
    xp.scanQuestXp()
  end
  -- PLAYER_EQUIPMENT_CHANGED, UPDATE_EXHAUSTION, and
  -- PLAYER_UPDATE_RESTING fall through to a bare re-render: a gear
  -- swap or a rest change only re-renders, which refreshes the
  -- rested and quest lines at once. A ding never adds an award:
  -- onLevelUp resyncs with no gain, so event order cannot
  -- double-count it.
  xp.refresh()
end

-- The entering-world pass: position, identity, mode, rivals, and the
-- one-time hide-default line. Zone loads on the same character keep
-- history; travel is tracked time.
function xp.enterWorld()
  local o = xp.opts()
  pcall(frame.ClearAllPoints, frame)
  pcall(frame.SetPoint, frame, o.point, UIParent, o.point, o.x, o.y)
  local snap = readSnapshot()
  local id = nil
  if type(UnitGUID) == "function" then
    local ok, guid = pcall(UnitGUID, "player")
    if ok and type(guid) == "string" then
      id = guid
    end
  end
  -- A missing GUID (data not loaded yet) never counts as a switch:
  -- resetting on nil would wipe history on every zone load.
  local switched = id ~= nil and id ~= identity
  if switched or mode == "dormant" then
    -- New character, first login, or waking from dormancy: fresh
    -- window and a fresh observation gate. Zone loads on the same
    -- character keep history; travel is tracked time.
    if id ~= nil then
      identity = id
    end
    resetTrackers()
    paused = false
  end
  baseline = snap -- zone loads carry no timestamped gains: resync, add nothing
  local disp = xp.display()
  if disp ~= "auto" then
    -- A display pin holds its bar everywhere: cap, zone, and
    -- battleground all resolve through the pin.
    activateMode(snap)
  elseif xp.inBattleground() then
    -- Zoning into a battleground pivots to rank; leaving
    -- re-derives XP/rep below on the way out.
    if mode ~= "honor" or switched then
      enterHonorMode()
    end
  elseif snap.capped and o.repMode then
    if mode == "rep" and not switched then
      -- Zone load inside rep mode: silent resync, history kept.
      xp.scanRepGains()
      xp.maybeSwitchRep()
      local rid = xp.repTracked()
      xp.setRepBaseline(rid and xp.readRepProgress(rid) or nil)
    else
      enterRepMode()
    end
  else
    activateMode(snap)
  end
  if mode == "xp" then
    xp.scanQuestXp()
  end
  xp.checkRivals() -- a loaded rival bar warns once here; never fought
  if mode ~= "dormant" and o.hideDefault and o.shown and not o.barAnnounced then
    o.barAnnounced = true
    ns.say("the default XP bar hides while the bar shows (/vui xp rep to change it)")
  end
  xp.refresh()
end

local frameBuilt = false

local function buildFrame()
  frame = CreateFrame("Frame", "VocUIXpFrame", UIParent)
  frame:SetSize(BAR_WIDTH, ART_HEIGHT)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true) -- hover tooltip always; lock gates dragging, not looking

  -- The animated template is Blizzard's own XP-bar machinery (gain flare,
  -- level-up flash, ding wrap); a client without it gets a plain bar
  -- (its mixin methods stay presence-gated at every use).
  bar, hasAnimatedBar = makeAnimatedBar()
  -- Seats the trough at (1, -1) of the container, resized every
  -- refresh from the live native geometry (see below).
  bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
  bar:SetSize(TROUGH_WIDTH, FILL_HEIGHT + 4)
  if not hasAnimatedBar then
    -- Plain bars have no SetBarTexture: the file texture plus a 0..1
    -- range until the first refresh paints real values.
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
  end

  local bg = bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(bar)
  setAtlasOrHide(bg, BG_ATLAS, false)

  -- Rested reach wears the native prediction fill: the same atlas
  -- Blizzard's ExhaustionLevelFillBar wears, bottom-anchored at the
  -- native height, cropped from the left. No tint; the atlas carries
  -- its own color. A client without the atlas hides the layer.
  restFill = bar:CreateTexture(nil, "ARTWORK", nil, -1)
  restFill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
  restFill:SetSize(0, FILL_HEIGHT)
  restOk = setAtlasOrHide(restFill, PREDICTION_ATLAS, false)
  restFill:Hide()

  -- Banked quest XP has no native counterpart, so it borrows the
  -- prediction grain in the module's quest gold: the same shading
  -- language as rested reach, reading as one overlay family instead
  -- of a foreign slab.
  questFill = bar:CreateTexture(nil, "ARTWORK", nil, 0)
  questFill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
  questFill:SetSize(0, FILL_HEIGHT)
  questOk = setAtlasOrHide(questFill, PREDICTION_ATLAS, false)
  if questOk then
    questFill:SetVertexColor(ns.COLORS.quest[1], ns.COLORS.quest[2], ns.COLORS.quest[3])
  end
  questFill:Hide()

  -- The stroke around the bar and the rested pip: the same two atlas
  -- layers Blizzard's own bar wears; the stroke hangs on the frame.
  frameTex = frame:CreateTexture(nil, "OVERLAY")
  frameTex:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  frameTex:SetSize(BAR_WIDTH, ART_HEIGHT)
  setAtlasOrHide(frameTex, FRAME_ATLAS, false)

  pip = bar:CreateTexture(nil, "OVERLAY", nil, 1)
  pip:SetSize(10, 14)
  pipOk = setAtlasOrHide(pip, PIP_ATLAS, false)
  pip:Hide()

  barText = makeFont(bar, "TextStatusBarText", "GameFontNormalSmall")
  barText:SetPoint("CENTER", bar, "CENTER", 0, 1)
  barText:SetShadowOffset(1, -1)
  -- Hover-only, like the native ShowText/HideText: the bar reads clean
  -- until the player asks it a question.
  barText:Hide()

  snapRegion(frame)
  snapRegion(bar)
  snapRegion(bg)
  snapRegion(restFill)
  snapRegion(questFill)
  snapRegion(frameTex)
  snapRegion(pip)
  snapRegion(barText)

  -- Drag to move; position persists in VocUIDB.modules.xp. Lock gates
  -- the drag, and an open Edit Mode session tempers the lock.
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnMouseDown", function()
    clickDragged = false
  end)
  frame:SetScript("OnMouseUp", function(_, button)
    if button ~= nil and button ~= "LeftButton" then
      return
    end
    if clickDragged then
      clickDragged = false
      return
    end
    if dragging then
      return
    end
    xp.togglePin()
  end)
  frame:SetScript("OnDragStart", function()
    if draggable() then
      dragging = true
      local _, _, _, x, y = frame:GetPoint(1)
      frame.dragStartX, frame.dragStartY = x, y
      frame:StartMoving()
    end
  end)
  frame:SetScript("OnDragStop", function()
    dragging = false
    frame:StopMovingOrSizing()
    local o = xp.opts()
    local point, _, _, x, y = frame:GetPoint(1)
    if
      frame.dragStartX ~= nil
      and (math.abs((x or 0) - frame.dragStartX) > 2 or math.abs((y or 0) - frame.dragStartY) > 2)
    then
      clickDragged = true
    end
    frame.dragStartX, frame.dragStartY = nil, nil
    o.point, o.x, o.y = point, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5)
  end)
  frame:SetScript("OnEnter", function()
    xp.showBarLabel()
    if not pinOpen then
      xp.showTip()
    end
  end)
  frame:SetScript("OnLeave", function()
    xp.hideBarLabel()
    if type(GameTooltip) == "table" then
      GameTooltip:Hide()
    end
  end)
  frame:SetScript("OnEvent", onEvent)
end

-- Start the module: build the frame once, register the base events,
-- and run the entering-world pass. Safe to call twice; the toggle
-- reuses it.
function xp.start()
  if not frameBuilt then
    buildFrame()
    frameBuilt = true
  end
  for _, e in ipairs(baseEvents) do
    frame:RegisterEvent(e)
  end
  xp.subscribeEditMode()
  resetTrackers()
  paused = false
  xp.enterWorld()
end

-- Stop the module: cancel the ticker, unregister everything, hide
-- the bar, and restore the native cluster. The frame and its
-- position survive, so re-enabling resumes where it left off.
function xp.stop()
  if ticker then
    ticker:Cancel()
    ticker = nil
  end
  if frame ~= nil then
    setEvents(xpEvents, false)
    setEvents(repEvents, false)
    setEvents(honorEvents, false)
    for _, e in ipairs(baseEvents) do
      frame:UnregisterEvent(e)
    end
    frame:UnregisterEvent("UNIT_AURA")
    xp.barShown(false)
  end
  xp.hidePin()
  mode = "dormant"
  applyNativeBar()
end

function xp.setEnabled(on)
  local o = xp.opts()
  o.enabled = on and true or false
  if o.enabled then
    ns.play("on")
    xp.start()
  else
    ns.play("off")
    xp.stop()
  end
  ns.say(o.enabled and "xp module on" or "xp module off")
end
