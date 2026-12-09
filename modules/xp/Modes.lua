local _, ns = ...
local xp = ns.xp

-- Modes: the world's answers to the bar's questions. Aura and bonus
-- reads, ready-to-turn-in quest XP, rested XP, reputation and rank
-- progress, and the combat/instance signals that gate them. Readers
-- never error: a missing API reads as absent data, never a crash.

-- Bonus registry: the effects that change XP gain, one entry per
-- effect. Each entry names the effect, what it grants, and where it
-- comes from, in the player's terms, plus the aura that marks it live.
--
-- Forever: the Cozy Sleeping Bag's Well-Rested buff (+1% per stack,
-- up to +3%, on kill and quest XP) and cooked food's Well Fed (+5%
-- kill XP only, and only foods whose tooltip promises it). The
-- rested pool itself needs no entry -- the bar's reach lines already
-- report it. A short registry that is right beats a long one that is
-- guessed.
xp.REGISTRY = {
  {
    -- No spell ID confirmed on Forever: the name read below is the
    -- only detection (spell names are client-locale, so an in-game
    -- check against the exact buff name is the way to confirm this).
    name = "Well Fed",
    label = "Well Fed",
    grant = "kill XP",
    pct = 5, -- cooked food with the +5% kill-XP line, kills only
    hint = "cooked food with +5% kill XP",
    bagWord = "food", -- any food item grants it; the bag hint looks for food, not one item
  },
  {
    -- The Cozy Sleeping Bag's buff, separate from rested XP.
    -- Stacks read from the aura's applications count; without a
    -- readable count the plain grant line shows instead of a number.
    name = "Well-Rested", -- the bag buff
    label = "Well-Rested",
    grant = "kill and quest XP",
    stacks = true,
    pctPerStack = 1,
    maxStacks = 3,
    hint = "lie in the bag",
  },
}

function xp.playerAura(spellID)
  if spellID == nil then
    return nil
  end
  if type(C_UnitAuras) ~= "table" then
    return nil
  end
  if type(C_UnitAuras.GetPlayerAuraBySpellID) ~= "function" then
    return nil
  end
  return C_UnitAuras.GetPlayerAuraBySpellID(spellID)
end

function xp.hasAura(spellID)
  return xp.playerAura(spellID) ~= nil
end

-- Name-based read: every food grants its own Well Fed spell, so one ID
-- only ever covers one dish. The name query
-- (C_UnitAuras.GetAuraDataBySpellName) finds whichever food's buff is
-- live. Presence-gated and pcall-guarded like every other read here;
-- nil when the API is absent or refuses.
function xp.playerAuraByName(spellName)
  if type(C_UnitAuras) ~= "table" then
    return nil
  end
  if type(C_UnitAuras.GetAuraDataBySpellName) ~= "function" then
    return nil
  end
  local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", spellName)
  if not ok then
    return nil
  end
  return aura
end

-- One entry, every food: the name read finds any live Well Fed.
function xp.entryAura(entry)
  if type(entry) ~= "table" then
    return nil
  end
  if entry.name then
    local named = xp.playerAuraByName(entry.name)
    if named ~= nil then
      return named
    end
  end
  return xp.playerAura(entry.aura)
end

function xp.hasEntryAura(entry)
  return xp.entryAura(entry) ~= nil
end

-- Stack count for a stacking entry, clamped to its max, or nil when
-- the aura is absent, the entry does not stack, or the count is
-- unreadable. The count can arrive secret like the stamp below, so
-- the same guard applies.
function xp.entryStacks(entry)
  if type(entry) ~= "table" or not entry.stacks then
    return nil
  end
  local aura = xp.entryAura(entry)
  if type(aura) ~= "table" then
    return nil
  end
  local app = aura.applications
  if canaccessvalue and not canaccessvalue(app) then
    return nil
  end
  if type(app) ~= "number" or app < 1 then
    return nil
  end
  return math.min(app, entry.maxStacks or app)
end

-- The entry's current percent, or nil when it has none to print: a
-- fixed pct, or per-stack times the live stack count.
local function entryPct(entry)
  if type(entry) ~= "table" then
    return nil
  end
  if type(entry.pct) == "number" then
    return entry.pct
  end
  if entry.stacks and type(entry.pctPerStack) == "number" then
    local stacks = xp.entryStacks(entry)
    if stacks ~= nil then
      return entry.pctPerStack * stacks
    end
  end
  return nil
end

-- Remaining time on a live aura, or nil when the client does not
-- report one. A missing aura, a missing field, a missing clock, or
-- an expired stamp all read no time, never an error. The stamp can
-- arrive secret, and a secret errors on compare and arithmetic in
-- addon code: canaccessvalue gates both, presence-gated like every
-- other read.
local function timeLeft(aura)
  -- The aura arrives resolved by the caller; only its stamp is read here.
  if type(aura) ~= "table" then
    return nil
  end
  local expires = aura.expirationTime
  if canaccessvalue and not canaccessvalue(expires) then
    return nil
  end
  if type(expires) ~= "number" or expires <= 0 then
    return nil
  end
  local now = xp.clock()
  if now <= 0 then
    return nil
  end
  local left = expires - now
  if type(left) ~= "number" or left <= 0 then
    return nil
  end
  return left
end

function xp.entryTimeLeft(entry)
  return timeLeft(xp.entryAura(entry))
end

-- Busy window: combat lockdown, or the player's combat flag while the
-- lockdown transitions. The flag can already read true at event time
-- while the lockdown still reads false, and that gap is where a send
-- dies to a taint block. A missing API never reads as busy.
function xp.inCombat()
  if type(InCombatLockdown) == "function" and InCombatLockdown() then
    return true
  end
  if type(UnitAffectingCombat) == "function" and UnitAffectingCombat("player") then
    return true
  end
  return false
end

-- Aura reads go blind in instances: the API returns nil there for
-- present world-granted buffs, so the registry scan gates on this and
-- says so instead of false absence.
function xp.inInstance()
  if type(IsInInstance) ~= "function" then
    return false
  end
  return IsInInstance() == true
end

-- Battleground detection: an instanced PvP battlefield. C_PvP
-- IsActiveBattlefield is the native honor bar's own signal; the
-- IsInInstance "pvp" type is the instance check Blizzard's own map
-- provider uses. Either true reads as a battleground; every read is
-- presence-gated and pcall-guarded, so a missing API reads as
-- elsewhere, never an error.
function xp.inBattleground()
  if type(C_PvP) == "table" and type(C_PvP.IsActiveBattlefield) == "function" then
    local ok, active = pcall(C_PvP.IsActiveBattlefield)
    if ok and active == true then
      return true
    end
  end
  if type(IsInInstance) == "function" then
    local ok, inInst, instType = pcall(IsInInstance)
    if ok and inInst == true and instType == "pvp" then
      return true
    end
  end
  return false
end

-- Rep buffs, all +10%: the Faire pair, the Wickerman pair, and the
-- Pilgrim's Bounty Spirit of Sharing (rep-only). Reputation bonuses
-- at max level keep the list they already had.
xp.REP_BUFFS = {
  { id = 46668, buff = "+10% WHEE!", pct = 10 },
  { id = 136583, buff = "+10% Darkmoon Top Hat", pct = 10 },
  { id = 24705, buff = "+10% Grim Visage", pct = 10 },
  { id = 95987, buff = "+10% Unburdened", pct = 10 },
  { id = 61849, buff = "+10% Spirit of Sharing", pct = 10 },
}

-- Highest value first; lines without a number trail in insertion
-- order, so the sort is stable. Shared by the active and missing lists.
local function sortByValue(parts)
  table.sort(parts, function(a, b)
    if (a.pct or -1) ~= (b.pct or -1) then
      return (a.pct or -1) > (b.pct or -1)
    end
    return a.seq < b.seq
  end)
end

-- Bonus lines, highest value first. Leveling lines come from the
-- registry only: one line per live effect, with its remaining time
-- when the client reports one. The bar already shows rested reach,
-- so Rested has no line here; effects the client cannot confirm
-- have no entry at all.
local function bonusLive(mode)
  local parts = {}
  local function add(pct, label)
    parts[#parts + 1] = { pct = pct, label = label, seq = #parts + 1 }
  end
  if mode == "rep" then
    local restricted = xp.inInstance()
    for _, buff in ipairs(xp.REP_BUFFS) do
      if not restricted and xp.hasAura(buff.id) then
        add(buff.pct, buff.buff)
      end
    end
    local tracked = xp.repTracked()
    local progress = tracked and xp.readRepProgress(tracked) or nil
    if progress and progress.bonus then
      add(nil, "Bonus rep gain")
    end
    sortByValue(parts)
    local labels = {}
    for _, p in ipairs(parts) do
      labels[#labels + 1] = p.label
    end
    return labels
  end
  -- Rank mode has no bonus registry: battlegrounds pay rank points,
  -- not XP or rep bonuses, and the aura scan is blind in instances
  -- anyway.
  if mode == "honor" then
    sortByValue(parts)
    local labels = {}
    for _, p in ipairs(parts) do
      labels[#labels + 1] = p.label
    end
    return labels
  end
  if not xp.inInstance() then
    for _, entry in ipairs(xp.REGISTRY) do
      if xp.hasEntryAura(entry) then
        local pct = entryPct(entry)
        local left = xp.entryTimeLeft(entry)
        local head = entry.label .. " · " .. entry.grant
        if pct then
          head = "+" .. pct .. "% " .. entry.label
        end
        if left then
          head = head .. " (" .. xp.formatEta(left) .. " left)"
        end
        add(pct, head)
      end
    end
  end
  sortByValue(parts)
  local labels = {}
  for _, p in ipairs(parts) do
    labels[#labels + 1] = p.label
  end
  return labels
end

-- The missing half of the registry: one dimmed reminder per effect
-- that is not live, naming where it comes from, with the in-bags hint
-- when the granting food sits in the player's bags. No rested line
-- here either; the bar already answers that. In instances the aura
-- scan goes blind, so the scan line replaces the list instead of
-- guessing absence.
local function missingLive(mode)
  local parts = {}
  local function add(pct, label)
    parts[#parts + 1] = { pct = pct, label = label, seq = #parts + 1 }
  end
  if mode == "rep" then
    if xp.inInstance() then
      add(nil, "Aura scan unavailable in instances")
    end
    sortByValue(parts)
    local labels = {}
    for _, p in ipairs(parts) do
      labels[#labels + 1] = p.label
    end
    return labels
  end
  if mode == "honor" then
    add(nil, "Aura scan unavailable in instances")
    sortByValue(parts)
    local labels = {}
    for _, p in ipairs(parts) do
      labels[#labels + 1] = p.label
    end
    return labels
  end
  if xp.inInstance() then
    add(nil, "Aura scan unavailable in instances")
    sortByValue(parts)
    local labels = {}
    for _, p in ipairs(parts) do
      labels[#labels + 1] = p.label
    end
    return labels
  end
  local bagged = nil
  for _, entry in ipairs(xp.REGISTRY) do
    if not xp.hasEntryAura(entry) then
      local hint = entry.hint
      if entry.bagWord then
        if bagged == nil then
          bagged = xp.foodInBags()
        end
        if bagged then
          hint = entry.bagWord .. " in bags"
        end
      end
      add(entry.pct, entry.label .. " · " .. entry.grant .. " (" .. hint .. ")")
    end
  end
  sortByValue(parts)
  local labels = {}
  for _, p in ipairs(parts) do
    labels[#labels + 1] = p.label
  end
  return labels
end

-- Combat hold: combat, encounter, challenge-mode, and PvP restrictions
-- turn aura reads secret, and guarded reads demand non-secret auras, so
-- both live lookups return nothing mid-fight. The wrappers below hold the
-- last readable lists and date them, the way the burst summary holds
-- through combat instead of reporting a false quiet. Instances keep
-- their own note: world buffs may genuinely not apply there.
local heldBonuses, heldMissing, heldMode = nil, nil, nil

local function copyLabels(list)
  local out = {}
  for i, v in ipairs(list) do
    out[i] = v
  end
  return out
end

-- Snapshot while readable; a restricted call is a no-op, never a blind
-- overwrite. The tooltip and UNIT_AURA paths call it; everything else
-- reads through the wrappers.
function xp.rememberBonuses(mode)
  if xp.inCombat() or xp.inInstance() then
    return false
  end
  heldBonuses, heldMissing, heldMode = bonusLive(mode), missingLive(mode), mode
  return true
end

local function heldLists(mode)
  if heldMode == mode and heldBonuses ~= nil and heldMissing ~= nil then
    return copyLabels(heldBonuses), copyLabels(heldMissing)
  end
  return nil, nil
end

function xp.bonusLines(mode)
  if xp.inCombat() and not xp.inInstance() then
    local held = heldLists(mode)
    if held ~= nil then
      return held
    end
  end
  return bonusLive(mode)
end

function xp.missingLines(mode)
  if xp.inCombat() and not xp.inInstance() then
    local _, heldM = heldLists(mode)
    if heldM ~= nil then
      heldM[#heldM + 1] = "Bonuses as of combat start"
      return heldM
    end
    return { "Aura scan unavailable in combat" }
  end
  return missingLive(mode)
end

-- Food in the player's bags, read straight from the container API:
-- bag 0 is the backpack, 1..NUM_BAG_SLOTS the worn bags. Without the
-- container or item-info APIs the hint simply stays off.
-- Consumable class 0, Food & Drink subclass 5; GetItemInfoInstant is
-- the ledger-verified read.
xp.FOOD_CLASS = 0
xp.FOOD_SUBCLASS = 5

local function isFoodLink(link)
  if type(link) ~= "string" then
    return false
  end
  if type(C_Item) ~= "table" or type(C_Item.GetItemInfoInstant) ~= "function" then
    return false
  end
  local ok, _, _, _, _, _, classID, subClassID = pcall(C_Item.GetItemInfoInstant, link)
  return ok and classID == xp.FOOD_CLASS and subClassID == xp.FOOD_SUBCLASS
end

function xp.foodInBags()
  if
    type(C_Container) ~= "table"
    or type(C_Container.GetContainerNumSlots) ~= "function"
    or type(C_Container.GetContainerItemLink) ~= "function"
  then
    return false
  end
  local bags = (type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS) or 4
  for bag = 0, bags do
    local okSlots, slots = pcall(C_Container.GetContainerNumSlots, bag)
    if okSlots and type(slots) == "number" then
      for slot = 1, slots do
        local okLink, link = pcall(C_Container.GetContainerItemLink, bag, slot)
        if okLink and isFoodLink(link) then
          return true
        end
      end
    end
  end
  return false
end

-- Ready-to-turn-in quest XP --------------------------------------------
-- The payout waiting at quest givers, as raw XP and a quest count.
-- GetQuestLogRewardXP reads the selected entry, so the scan saves and
-- restores the selection and never re-enters: a quest event fired
-- mid-scan re-renders on the previous total instead of recursing. A
-- missing API anywhere in the chain means no overlay, never an error.
local questXp, questCount, scanning = 0, 0, false

function xp.scanQuestXp()
  if scanning then
    return questXp, questCount
  end
  if type(C_QuestLog) ~= "table" or type(GetQuestLogRewardXP) ~= "function" then
    questXp, questCount = 0, 0
    return questXp, questCount
  end
  local QL = C_QuestLog
  if
    type(QL.GetNumQuestLogEntries) ~= "function"
    or type(QL.GetInfo) ~= "function"
    or type(QL.ReadyForTurnIn) ~= "function"
    or type(QL.GetSelectedQuest) ~= "function"
    or type(QL.SetSelectedQuest) ~= "function"
  then
    questXp, questCount = 0, 0
    return questXp, questCount
  end
  scanning = true
  local ok, total, count = pcall(function()
    local shown = QL.GetNumQuestLogEntries()
    if type(shown) ~= "number" then
      return 0, 0
    end
    local sel = QL.GetSelectedQuest()
    local sum, n = 0, 0
    for i = 1, shown do
      local info = QL.GetInfo(i)
      if
        type(info) == "table"
        and not info.isHeader
        and type(info.questID) == "number"
        and QL.ReadyForTurnIn(info.questID)
      then
        QL.SetSelectedQuest(info.questID)
        local reward = GetQuestLogRewardXP()
        if xp.finite(reward) and reward > 0 then
          sum, n = sum + reward, n + 1
        end
      end
    end
    if type(sel) == "number" and sel ~= 0 then
      QL.SetSelectedQuest(sel)
    end
    return sum, n
  end)
  scanning = false
  if ok then
    questXp, questCount = total, count
  else
    questXp, questCount = 0, 0
  end
  return questXp, questCount
end

-- Banked ready-to-turn-in XP and quest count for the goal estimate.
-- Declared here, beside the scan that owns the numbers.
function xp.questBank()
  return questXp, questCount
end

-- Rested XP as a number, or nil when there is none to draw. Blizzard
-- hides the rested layer while XP gain is disabled, so do we; a
-- missing API there means XP assumed enabled, never a missing bar.
function xp.restedAmount()
  -- A disabled-XP read that errors reads as enabled; exhaustion that is
  -- missing, erroring, refused, or secret reads as no rested, never an error.
  if type(IsXPUserDisabled) == "function" then
    local ok, disabled = pcall(IsXPUserDisabled)
    if ok and disabled then
      return nil
    end
  end
  if type(GetXPExhaustion) ~= "function" then
    return nil
  end
  local ok, v = pcall(GetXPExhaustion)
  if not ok then
    return nil
  end
  if not xp.finite(v) or v <= 0 then
    return nil
  end
  return v
end

-- Tracked-faction state. The ID persists in SavedVariables so a
-- reload restores it; the cache and baseline are session-only.
local repCache = {}
local repFactionID, repWatching, lastGainedID, repBaseline = nil, false, nil, nil

function xp.repBaselineRead()
  return repBaseline
end

function xp.setRepBaseline(progress)
  repBaseline = progress
end

function xp.noteRepGain(factionID)
  if type(factionID) == "number" then
    lastGainedID = factionID
  end
end

function xp.repTracked()
  return repFactionID
end

function xp.repFollowingWatched()
  return repWatching
end

-- Presence-gated readers. Every C_* call below verified ok (see the
-- ledger); a missing namespace still degrades to nil, never an error.
local function watchedFaction()
  if type(C_Reputation) ~= "table" then
    return nil
  end
  if type(C_Reputation.GetWatchedFactionData) ~= "function" then
    return nil
  end
  local fd = C_Reputation.GetWatchedFactionData()
  if not xp.validRepRow(fd) then
    return nil
  end
  return fd
end

-- Full progress for one faction ID, dispatching paragon -> renown ->
-- friendship -> standard like the native watch bar. An unreadable
-- kind reads nil instead of falling through to a wrong one; a
-- missing kind API does the same.
function xp.readRepProgress(factionID)
  if type(C_Reputation) ~= "table" or type(factionID) ~= "number" then
    return nil
  end
  local R = C_Reputation
  -- The watched struct is the live one native itself paints; ByID can
  -- lag it, so the watched faction always reads through
  -- GetWatchedFactionData.
  local fd = nil
  local watched = watchedFaction()
  if watched ~= nil and watched.factionID == factionID then
    fd = watched
  elseif type(R.GetFactionDataByID) == "function" then
    fd = R.GetFactionDataByID(factionID)
  end
  if not xp.validRepRow(fd) then
    return nil
  end
  if type(R.IsFactionParagonForCurrentPlayer) == "function" and R.IsFactionParagonForCurrentPlayer(factionID) then
    if type(R.GetFactionParagonInfo) ~= "function" then
      return nil
    end
    local currentValue, threshold, _, hasRewardPending = R.GetFactionParagonInfo(factionID)
    local paragon = xp.repParagonProgress(fd, currentValue, threshold, hasRewardPending)
    if paragon and type(R.IsMajorFaction) == "function" and R.IsMajorFaction(factionID) then
      paragon.blue = true
    end
    return paragon
  end
  if type(R.IsMajorFaction) == "function" and R.IsMajorFaction(factionID) then
    if
      type(C_MajorFactions) ~= "table"
      or type(C_MajorFactions.GetMajorFactionData) ~= "function"
      or type(C_MajorFactions.HasMaximumRenown) ~= "function"
    then
      return nil
    end
    return xp.repRenownProgress(
      fd,
      C_MajorFactions.GetMajorFactionData(factionID),
      C_MajorFactions.HasMaximumRenown(factionID)
    )
  end
  if
    type(C_GossipInfo) == "table"
    and type(C_GossipInfo.GetFriendshipReputation) == "function"
    and type(C_GossipInfo.GetFriendshipReputationRanks) == "function"
  then
    local repInfo = C_GossipInfo.GetFriendshipReputation(factionID)
    if
      type(repInfo) == "table"
      and type(repInfo.friendshipFactionID) == "number"
      and repInfo.friendshipFactionID > 0
    then
      return xp.repFriendshipProgress(
        fd,
        repInfo,
        C_GossipInfo.GetFriendshipReputationRanks(repInfo.friendshipFactionID)
      )
    end
  end
  return xp.repStandardProgress(fd)
end

-- Gain scan: re-read every visible faction row and diff standings
-- against the cache, returning the ID with the largest increase (or
-- nil). Paragon rows compare lifetime values and friendship rows
-- their own standing, the way Blizzard's ReputationFrame does;
-- Renown rows compare currentStanding like the native watch bar.
-- Decreases only resync the cache: a loss never steals tracking.
-- Collapsed headers hide their children from the index list, so a
-- collapsed faction never surfaces here; the watched and persisted
-- paths use ByID and never depend on the scan.
local function scanStanding(R, id, standing)
  if
    type(R.IsFactionParagonForCurrentPlayer) == "function"
    and type(R.GetFactionParagonInfo) == "function"
    and R.IsFactionParagonForCurrentPlayer(id)
  then
    local currentValue = R.GetFactionParagonInfo(id)
    if xp.finite(currentValue) then
      return currentValue
    end
    return nil
  end
  if type(C_GossipInfo) == "table" and type(C_GossipInfo.GetFriendshipReputation) == "function" then
    local repInfo = C_GossipInfo.GetFriendshipReputation(id)
    if
      type(repInfo) == "table"
      and xp.finite(repInfo.friendshipFactionID)
      and repInfo.friendshipFactionID > 0
      and xp.finite(repInfo.standing)
    then
      return repInfo.standing
    end
  end
  return standing
end

function xp.scanRepGains()
  if type(C_Reputation) ~= "table" then
    return nil
  end
  local R = C_Reputation
  if type(R.GetNumFactions) ~= "function" or type(R.GetFactionDataByIndex) ~= "function" then
    return nil
  end
  local ok, gained = pcall(function()
    local n = R.GetNumFactions()
    if type(n) ~= "number" then
      return nil
    end
    local bestID, bestGain = nil, 0
    for i = 1, n do
      local fd = R.GetFactionDataByIndex(i)
      if xp.validRepRow(fd) then
        local standing = scanStanding(R, fd.factionID, fd.currentStanding)
        if xp.finite(standing) then
          local prev = repCache[fd.factionID]
          repCache[fd.factionID] = standing
          if xp.finite(prev) and standing > prev and standing - prev > bestGain then
            bestID, bestGain = fd.factionID, standing - prev
          end
        end
      end
    end
    return bestID
  end)
  if ok then
    return gained
  end
  return nil
end

function xp.resetRepCache()
  repCache = {}
end

function xp.repCachedStanding(factionID)
  if type(factionID) ~= "number" then
    return nil
  end
  return repCache[factionID]
end

-- A loss or a no-op resyncs the cache like the scan: it never steals
-- tracking.
function xp.resyncRepStanding(factionID, standing)
  if type(factionID) ~= "number" then
    return
  end
  if xp.finite(standing) then
    repCache[factionID] = standing
  end
end

-- Tracked-faction resolution, first readable candidate wins: watched,
-- then the latest gainer, then the persisted ID from the last
-- session, then nothing (the untracked state). followLatest flips the
-- order to latest, persisted, watched: the bar always follows fresh
-- gains and only borrows the watched faction until the first one.
-- The choice persists, so a reload restores it; every candidate
-- revalidates to readable progress on the way in, so tracking never
-- sticks on a dead row.
function xp.resolveRepFaction()
  repWatching = false
  local watched = watchedFaction()
  local watchedID = watched ~= nil and watched.factionID or nil
  -- An explicit pin wins over every automatic source; it revalidates on
  -- the way in, so a dead row never sticks.
  local pin = xp.opts().repPin
  if type(pin) ~= "number" or pin == 0 then
    pin = nil
  end
  local order
  if xp.opts().followLatest then
    order = { pin, lastGainedID, xp.opts().repFaction, watchedID }
  else
    order = { pin, watchedID, lastGainedID, xp.opts().repFaction }
  end
  repFactionID = nil
  for i = 1, 4 do -- fixed bound: the order has holes (ipairs would stop at the first nil)
    local id = order[i]
    if type(id) == "number" and xp.readRepProgress(id) then
      repFactionID = id
      repWatching = (id == watchedID)
      break
    end
  end
  xp.opts().repFaction = repFactionID
  return repFactionID
end

function xp.repPinned()
  local pin = xp.opts().repPin
  if type(pin) == "number" and pin ~= 0 then
    return pin
  end
  return nil
end

-- Faction ID by exact (case-insensitive) name, for "rep track".
-- Nil when the list API is absent or nothing readable matches.
function xp.findFactionByName(want)
  if type(want) ~= "string" or want == "" then
    return nil
  end
  if type(C_Reputation) ~= "table" then
    return nil
  end
  local R = C_Reputation
  if type(R.GetNumFactions) ~= "function" or type(R.GetFactionDataByIndex) ~= "function" then
    return nil
  end
  local needle = want:lower()
  local ok, found = pcall(function()
    local n = R.GetNumFactions()
    if type(n) ~= "number" then
      return nil
    end
    for i = 1, n do
      local fd = R.GetFactionDataByIndex(i)
      if xp.validRepRow(fd) and type(fd.name) == "string" and fd.name:lower() == needle then
        return fd.factionID
      end
    end
    return nil
  end)
  if ok then
    return found
  end
  return nil
end

-- Re-resolve after a scan or a tick, restarting observation only when
-- the tracked faction actually moved. Watched changes carry no
-- event, so refresh calls this every second; the reads are cheap.
-- Returns true when the tracked faction moved.
function xp.maybeSwitchRep()
  local before = repFactionID
  local rid = xp.resolveRepFaction()
  if rid ~= before then
    repBaseline = rid and xp.readRepProgress(rid) or nil
    return true
  end
  return false
end

-- Rank-points progress for battlegrounds: the Forever character sheet
-- paints rank progress from the rank-points faction, and UnitHonor
-- reads zero there. A zero or missing threshold at max rank paints a
-- full bar instead of a guess.
xp.PVP_RANK_POINTS_FACTION_ID = 2800

function xp.readRankPointsProgress()
  if type(C_MajorFactions) ~= "table" then
    return nil
  end
  if type(C_MajorFactions.GetMajorFactionProgressionInfo) ~= "function" then
    return nil
  end
  local ok, info = pcall(C_MajorFactions.GetMajorFactionProgressionInfo, xp.PVP_RANK_POINTS_FACTION_ID)
  if not ok or type(info) ~= "table" then
    return nil
  end
  local level, have, need = info.renownLevel, info.renownReputationEarned, info.renownLevelThreshold
  if xp.anySecret(level, have, need) then
    return nil
  end
  if not xp.finite(level) or not xp.finite(have) or not xp.finite(need) then
    return nil
  end
  if level < 0 or level ~= math.floor(level) or have < 0 then
    return nil
  end
  if need <= 0 then
    return {
      have = 1,
      need = 1,
      level = level,
      kind = "rank",
      levelLabel = ("Rank %d"):format(level),
      capLabel = ("Rank %d"):format(level),
      capped = true,
    }
  end
  if have > need then
    have = need
  end
  return {
    have = have,
    need = need,
    level = level,
    kind = "rank",
    levelLabel = ("Rank %d"):format(level),
    capped = false,
  }
end

-- Honor currency: the spendable Honor battlegrounds pay out. Read
-- through C_CurrencyInfo.GetCurrencyInfo (MayReturnNothing). The
-- wallet stock, or nil when the API is missing or refuses. Spending
-- also moves the stock down, so only positive deltas ever award.
xp.HONOR_CURRENCY_ID = 1792

function xp.readHonorCurrency()
  if type(C_CurrencyInfo) ~= "table" then
    return nil
  end
  if type(C_CurrencyInfo.GetCurrencyInfo) ~= "function" then
    return nil
  end
  local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, xp.HONOR_CURRENCY_ID)
  if not ok or type(info) ~= "table" then
    return nil
  end
  if xp.isSecret(info.quantity) then
    return nil
  end
  if not xp.finite(info.quantity) or info.quantity < 0 then
    return nil
  end
  return info.quantity
end
