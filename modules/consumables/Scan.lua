local _, ns = ...
local consumables = ns.consumables
local Data = consumables.Data
local Build = consumables.Build
local Scan = {}
consumables.Scan = Scan

-- The refresh engine: counts bags, resolves usability, rebuilds the
-- five macros, writes only what changed. Bag changes debounce to one
-- rebuild per frame; combat defers everything to PLAYER_REGEN_ENABLED.

local frame = nil
local dirty = false
local waitTime = 0
local deferred = false
local requestUpdate, onEvent
local written = {}
local warnedFull = {}
local waitingForInfo = {}
local firstAidRank = nil
local firstAidKnown = false
local tinkerSlot = nil
local playerLevel = nil
local playerClass = nil
local megaWarned = false

local function combat()
  return type(InCombatLockdown) == "function" and InCombatLockdown()
end

-- Guarded registration: ADDON_LOADED names only fire where the client
-- knows them, so unknown versions never error at boot.
local function validEvent(event)
  if type(C_EventUtils) == "table" and type(C_EventUtils.IsEventValid) == "function" then
    local ok, valid = pcall(C_EventUtils.IsEventValid, event)
    if ok then
      return valid == true
    end
  end
  return true
end

local function reg(event)
  if frame ~= nil and validEvent(event) then
    frame:RegisterEvent(event)
  end
end

local function unreg(event)
  if frame ~= nil and validEvent(event) then
    frame:UnregisterEvent(event)
  end
end

function Scan.version()
  return Data.version()
end

local function detectPlayer()
  if type(UnitClass) == "function" then
    local ok, _, class = pcall(UnitClass, "player")
    if ok and type(class) == "string" then
      playerClass = class
    end
  end
  if type(UnitLevel) == "function" then
    local ok, level = pcall(UnitLevel, "player")
    if ok and type(level) == "number" and level > 0 then
      playerLevel = level
    end
  end
end

local function detectFirstAidRank()
  if type(C_SkillInfo) == "table" and type(C_SkillInfo.GetNumSkillLines) == "function" then
    local okCount, count = pcall(C_SkillInfo.GetNumSkillLines)
    if okCount and count and count > 0 and type(C_SkillInfo.GetSkillLineInfoByID) == "function" then
      local ok, info = pcall(C_SkillInfo.GetSkillLineInfoByID, 2942)
      if ok and type(info) == "table" and type(info.rank) == "number" then
        firstAidRank = info.rank
        firstAidKnown = true
        return
      end
    end
  end
  if type(GetProfessions) == "function" and type(GetSkillLineInfo) == "function" then
    local okProf, prof1, prof2 = pcall(GetProfessions)
    if okProf and (prof1 or prof2) and type(GetNumSkillLines) == "function" then
      local okCount, count = pcall(GetNumSkillLines)
      if okCount and type(count) == "number" then
        for i = 1, count do
          local okLine, name, _, _, rank = pcall(GetSkillLineInfo, i)
          if okLine and type(name) == "string" and rank ~= nil then
            firstAidRank = rank
            firstAidKnown = true
            return
          end
        end
      end
    end
  end
end

local function detectTinker(version)
  tinkerSlot = nil
  if version ~= "retail" then
    return
  end
  if type(GetInventoryItemID) ~= "function" then
    return
  end
  if type(C_Item) ~= "table" or type(C_Item.GetItemSpell) ~= "function" then
    return
  end
  for _, slot in ipairs({ 1, 9, 18 }) do
    local okItem, itemId = pcall(GetInventoryItemID, "player", slot)
    if okItem and itemId then
      local okSpell, spellName, spellId = pcall(C_Item.GetItemSpell, itemId)
      if okSpell and type(spellName) == "string" then
        if string.find(spellName, "Heartseeking", 1, true) or spellId == 452767 then
          tinkerSlot = slot
          return
        end
      end
    end
  end
end

function Scan.isKnown(spellId)
  if
    type(C_SpellBook) == "table"
    and type(C_SpellBook.IsSpellKnown) == "function"
    and type(Enum) == "table"
    and type(Enum.SpellBookSpellBank) == "table"
  then
    local ok, known = pcall(C_SpellBook.IsSpellKnown, spellId, Enum.SpellBookSpellBank.Player)
    if ok then
      return known == true
    end
  end
  return nil
end

function Scan.counts(ids)
  local out = {}
  if type(C_Item) ~= "table" or type(C_Item.GetItemCount) ~= "function" then
    return out
  end
  for _, id in ipairs(ids) do
    local ok, count = pcall(C_Item.GetItemCount, id)
    if ok and type(count) == "number" and count > 0 then
      out[id] = count
    end
  end
  return out
end

function Scan.itemLevels(ids)
  local out = {}
  if type(C_Item) ~= "table" or type(C_Item.GetItemInfo) ~= "function" then
    return out, false
  end
  local missing = false
  for _, id in ipairs(ids) do
    local ok, _, _, _, _, minLevel = pcall(C_Item.GetItemInfo, id)
    if ok and type(minLevel) == "number" then
      out[id] = minLevel
    else
      missing = true
      waitingForInfo[id] = true
    end
  end
  return out, missing
end

local function allItemIds(version)
  local seen = {}
  local ids = {}
  local function add(list)
    if type(list) ~= "table" then
      return
    end
    local function walk(entry)
      if entry.id ~= nil then
        if not seen[entry.id] then
          seen[entry.id] = true
          ids[#ids + 1] = entry.id
        end
      else
        for _, sub in ipairs(entry) do
          walk(sub)
        end
      end
    end
    for _, entry in ipairs(list) do
      walk(entry)
    end
  end
  local lists = Data.lists(version)
  add(lists.pots)
  add(lists.mana)
  add(lists.food)
  add(lists.drink)
  add(lists.bandages)
  add(lists.delight)
  for _, id in ipairs(Data.healthstones[version] or {}) do
    if not seen[id] then
      seen[id] = true
      ids[#ids + 1] = id
    end
  end
  return ids
end

local function spellName(id)
  if type(C_Spell) ~= "table" or type(C_Spell.GetSpellName) ~= "function" then
    return nil
  end
  local ok, name = pcall(C_Spell.GetSpellName, id)
  if ok and type(name) == "string" and name ~= "" then
    return name
  end
  return nil
end

local function spellIcon(id)
  if type(C_Spell) ~= "table" or type(C_Spell.GetSpellTexture) ~= "function" then
    return nil
  end
  local ok, icon = pcall(C_Spell.GetSpellTexture, id)
  if ok and icon ~= nil then
    return icon
  end
  return nil
end

local function itemIcon(id)
  if type(C_Item) ~= "table" or type(C_Item.GetItemIconByID) ~= "function" then
    return nil
  end
  local ok, icon = pcall(C_Item.GetItemIconByID, id)
  if ok and icon ~= nil then
    return icon
  end
  return nil
end

local function itemName(id)
  if type(C_Item) ~= "table" or type(C_Item.GetItemNameByID) ~= "function" then
    return nil
  end
  local ok, name = pcall(C_Item.GetItemNameByID, id)
  if ok and type(name) == "string" and name ~= "" then
    return name
  end
  return nil
end

Scan.spellName = spellName
Scan.spellIcon = spellIcon
Scan.itemName = itemName
Scan.itemIcon = itemIcon

function Scan.context(version, opts)
  local counts = Scan.counts(allItemIds(version))
  local levels = Scan.itemLevels(allItemIds(version))
  local known = {}
  for _, entry in ipairs((Data.spells[version] or {})) do
    local ids = entry.ids or (entry.id and { entry.id } or {})
    for _, id in ipairs(ids) do
      if Scan.isKnown(id) then
        known[id] = true
      end
    end
  end
  local knownTalents = {}
  for talentId in pairs(Data.talents[version] or {}) do
    if Scan.isKnown(talentId) then
      knownTalents[talentId] = true
    end
  end
  local inInstance, instanceType = false, nil
  if type(IsInInstance) == "function" then
    local ok, a, b = pcall(IsInInstance)
    if ok then
      inInstance, instanceType = a == true, b
    end
  end
  local mapID = nil
  if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function" then
    local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and type(id) == "number" then
      mapID = id
    end
  end
  local battleground = nil
  if inInstance and instanceType == "pvp" and mapID ~= nil then
    if mapID == Data.maps.av then
      battleground = "av"
    elseif mapID == Data.maps.wsg then
      battleground = "wsg"
    elseif mapID == Data.maps.ab then
      battleground = "ab"
    else
      battleground = "pvp"
    end
  end
  local ctx = {
    version = version,
    opts = opts,
    counts = counts,
    known = known,
    knownTalents = knownTalents,
    minLevel = levels,
    levelKnown = type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function",
    playerLevel = playerLevel,
    firstAid = firstAidKnown and firstAidRank or nil,
    battleground = battleground,
    mapID = mapID,
    isRetail = version == "retail",
    isWarlock = playerClass == "WARLOCK",
    faction = nil,
    tinker = tinkerSlot,
    rapidRegenKnown = Scan.isKnown(Data.rapidRegen) == true,
    spellName = spellName,
    spellIcon = spellIcon,
    itemName = itemName,
    itemIcon = itemIcon,
    baseCooldown = Scan.baseCooldown,
  }
  if type(UnitFactionGroup) == "function" then
    local ok, faction = pcall(UnitFactionGroup, "player")
    if ok and type(faction) == "string" then
      ctx.faction = faction
    end
  end
  if version == "retail" and inInstance and (instanceType == "pvp" or instanceType == "arena") then
    ctx.instancedPvP = true
  end
  local firstStone = nil
  for _, id in ipairs(Data.healthstones[version] or {}) do
    if (ctx.counts[id] or 0) > 0 and Build.usable({ id = id }, ctx) then
      firstStone = id
      break
    end
  end
  ctx.firstStone = firstStone
  ctx.healthstoneCooldown = function()
    if firstStone == nil then
      return nil
    end
    if type(C_Item) ~= "table" or type(C_Item.GetItemSpell) ~= "function" then
      return nil
    end
    local ok, _, spellId = pcall(C_Item.GetItemSpell, firstStone)
    if not ok or type(spellId) ~= "number" then
      return nil
    end
    if ctx.baseCooldown ~= nil then
      return ctx.baseCooldown(spellId)
    end
    if type(GetSpellBaseCooldown) ~= "function" then
      return nil
    end
    local okCd, ms = pcall(GetSpellBaseCooldown, spellId)
    if okCd and type(ms) == "number" and ms > 0 then
      return ms / 1000
    end
    return nil
  end
  return ctx
end

function Scan.baseCooldown(spellId)
  if type(GetSpellBaseCooldown) ~= "function" then
    return nil
  end
  local ok, ms = pcall(GetSpellBaseCooldown, spellId)
  if ok and type(ms) == "number" and ms > 0 then
    return ms / 1000
  end
  return nil
end

local function say(text)
  if ns.say ~= nil then
    ns.say(text)
  end
end

-- MegaMacro writes through when it is loaded: the matching Global
-- macro by name. Everything is presence-checked; a missing MegaMacro
-- is just the standard path.
local function megaMacro()
  if type(C_AddOns) ~= "table" or type(C_AddOns.IsAddOnLoaded) ~= "function" then
    return nil
  end
  local okLoaded, loaded = pcall(C_AddOns.IsAddOnLoaded, "MegaMacro")
  if not okLoaded or not loaded then
    return nil
  end
  if type(_G.MegaMacro) ~= "table" then
    return nil
  end
  return _G.MegaMacro
end

local function writeMegamacro(mega, name, text)
  if type(mega.Macros) ~= "table" or type(mega.UpdateMacro) ~= "function" then
    return false
  end
  for _, macro in ipairs(mega.Macros) do
    if type(macro) == "table" and macro.DisplayName == name then
      if written[name] ~= text then
        local ok = pcall(mega.UpdateMacro, macro, text)
        if ok then
          written[name] = text
        end
      end
      return true
    end
  end
  return false
end

local function standardMacro(name, text, icon)
  if type(GetMacroIndexByName) ~= "function" then
    return false
  end
  local index = GetMacroIndexByName(name)
  if index and index ~= 0 then
    if written[name] ~= text and type(EditMacro) == "function" then
      local ok = pcall(EditMacro, index, name, icon, text)
      if ok then
        written[name] = text
      end
    end
    return true
  end
  local account = 0
  if type(GetNumMacros) == "function" then
    local ok, a = pcall(GetNumMacros)
    if ok and type(a) == "number" then
      account = a
    end
  end
  local maxAccount = (type(MAX_ACCOUNT_MACROS) == "number") and MAX_ACCOUNT_MACROS or 120
  if account >= maxAccount then
    if not warnedFull[name] then
      warnedFull[name] = true
      say("no room for " .. name)
    end
    return false
  end
  if type(CreateMacro) ~= "function" then
    return false
  end
  local ok, newIndex = pcall(CreateMacro, name, icon or 134400, text)
  if ok and newIndex then
    written[name] = text
    return true
  end
  if not warnedFull[name] then
    warnedFull[name] = true
    say("no room for " .. name)
  end
  return false
end

local function writeMacro(name, text, icon)
  local mega = megaMacro()
  if mega ~= nil then
    if writeMegamacro(mega, name, text) then
      return true
    end
    if not megaWarned then
      megaWarned = true
      say("MegaMacro is loaded but has no Global " .. name .. "; create it, then /reload")
    end
    return false
  end
  return standardMacro(name, text, icon)
end

-- Rebuild every macro from the current bags, spells, and zone. Writes
-- only when the macro text changed; defers the whole pass in combat.
function Scan.refresh()
  local opts = consumables.opts()
  if not opts.enabled then
    return true
  end
  if combat() then
    deferred = true
    return false
  end
  deferred = false
  local version = Scan.version()
  local ctx = Scan.context(version, opts)
  local kinds =
    { potion = "AutoPotion", mana = "AutoManaPotion", food = "AutoFood", drink = "AutoDrink", bandage = "AutoBandage" }
  local icons = { potion = 134400, mana = 134400, food = 134400, drink = 134400, bandage = 134400 }
  for _, kind in ipairs({ "potion", "mana", "food", "drink", "bandage" }) do
    local text = Build.macroText(kind, ctx)
    writeMacro(kinds[kind], text, icons[kind])
  end
  return true
end

function Scan.applyOptions()
  detectTinker(Scan.version())
  requestUpdate(0)
end

-- A live context for read-only callers (show buttons): same inputs as
-- a rebuild, no writes. Returns nil when the module is off.
function Scan.snapshot()
  local opts = consumables.opts()
  if not opts.enabled then
    return nil
  end
  detectPlayer()
  detectTinker(Scan.version())
  return Scan.context(Scan.version(), opts)
end

function Scan.setEnabled(on)
  if frame == nil then
    return
  end
  local events = {
    "PLAYER_ENTERING_WORLD",
    "BAG_UPDATE_DELAYED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_LEVEL_UP",
    "PLAYER_LEVEL_CHANGED",
    "PLAYER_EQUIPMENT_CHANGED",
    "GET_ITEM_INFO_RECEIVED",
    "ZONE_CHANGED_NEW_AREA",
    "TRAIT_CONFIG_UPDATED",
    "LEARNED_SPELL_IN_SKILL_LINE",
    "SKILL_LINES_CHANGED",
    "ADDON_LOADED",
  }
  if on then
    for _, event in ipairs(events) do
      reg(event)
    end
    Scan.refresh()
  else
    for _, event in ipairs(events) do
      unreg(event)
    end
    deferred = false
    dirty = false
  end
end

function Scan.init()
  if frame ~= nil then
    return
  end
  if type(CreateFrame) ~= "function" then
    return
  end
  frame = CreateFrame("Frame")
  Scan.frame = frame
  frame:SetScript("OnEvent", onEvent)
  detectPlayer()
  detectFirstAidRank()
  detectTinker(Scan.version())
  Scan.setEnabled(consumables.opts().enabled)
end

requestUpdate = function(delay)
  if frame == nil then
    return
  end
  dirty = true
  waitTime = -(delay or 0.2)
  frame:SetScript("OnUpdate", function(_, elapsed)
    waitTime = waitTime + (elapsed or 0)
    if waitTime > 0 then
      frame:SetScript("OnUpdate", nil)
      if dirty then
        dirty = false
        if combat() then
          deferred = true
        else
          Scan.refresh()
        end
      end
    end
  end)
end

onEvent = function(_, event, arg1)
  if event == "PLAYER_ENTERING_WORLD" then
    detectPlayer()
    detectTinker(Scan.version())
    requestUpdate(0.5)
  elseif event == "PLAYER_REGEN_ENABLED" then
    if deferred then
      deferred = false
      requestUpdate(0)
    end
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if arg1 ~= nil and waitingForInfo[arg1] then
      waitingForInfo[arg1] = nil
      requestUpdate(0.5)
    end
  elseif event == "PLAYER_LEVEL_UP" or event == "PLAYER_LEVEL_CHANGED" then
    detectPlayer()
    requestUpdate(0)
  elseif event == "SKILL_LINES_CHANGED" then
    requestUpdate(0)
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    detectTinker(Scan.version())
    requestUpdate(0)
  elseif event == "ADDON_LOADED" then
    if arg1 == "MegaMacro" then
      requestUpdate(0)
    end
  else
    requestUpdate(0.2)
  end
end
