local _, ns = ...
local drawer = ns.drawer

-- The drawer directive parser: pure macro-text in, action list out.
-- Reads #vui:drawer (and the legacy #plumber:drawer from the addon
-- this replaces), then one action per #/command line. All WoW data
-- comes through the api argument so tests can stub it; the live table
-- below calls the client presence-gated, never assuming.
-- An action the client cannot resolve is still listed when the macro
-- names it (dimmed, like the game lists unknown spells), except
-- professions and mounts with no usable form, which are dropped.

local function match(line, pattern)
  return string.match(line, pattern)
end

-- Blizzard-backed lookups. Every call is presence-gated: a missing
-- API answers nil and the parser treats the action as unusable,
-- never an error.
local live = {}
drawer.live = live

function live.spellFull(id)
  if type(C_Spell) ~= "table" or type(C_Spell.GetSpellName) ~= "function" then
    return nil
  end
  local okName, name = pcall(C_Spell.GetSpellName, id)
  if not okName or type(name) ~= "string" then
    return nil
  end
  local subtext
  if type(C_Spell.GetSpellSubtext) == "function" then
    local okSub, sub = pcall(C_Spell.GetSpellSubtext, id)
    if okSub and type(sub) == "string" and sub ~= "" then
      subtext = sub
    end
  end
  if subtext then
    return name .. "(" .. subtext .. ")", name, subtext
  end
  return name, name, nil
end

function live.spellNamed(name)
  if type(C_Spell) ~= "table" or type(C_Spell.GetSpellInfo) ~= "function" then
    return nil
  end
  local ok, info = pcall(C_Spell.GetSpellInfo, name)
  if ok and type(info) == "table" and info.spellID then
    return info.spellID, info.iconID
  end
  return nil
end

function live.spellIcon(id)
  if type(C_Spell) ~= "table" or type(C_Spell.GetSpellTexture) ~= "function" then
    return nil
  end
  local ok, texture = pcall(C_Spell.GetSpellTexture, id)
  if ok and texture then
    return texture
  end
  return nil
end

function live.itemID(name)
  if type(C_Item) ~= "table" or type(C_Item.GetItemIDForItemInfo) ~= "function" then
    return nil
  end
  local ok, id = pcall(C_Item.GetItemIDForItemInfo, name)
  if ok and id then
    return id
  end
  return nil
end

function live.itemKnown(id)
  if type(C_Item) ~= "table" or type(C_Item.GetItemInfoInstant) ~= "function" then
    return nil
  end
  local ok, known = pcall(C_Item.GetItemInfoInstant, id)
  if ok and known ~= nil then
    return true
  end
  return nil
end

function live.itemName(id)
  if type(C_Item) ~= "table" or type(C_Item.GetItemNameByID) ~= "function" then
    return nil
  end
  local ok, name = pcall(C_Item.GetItemNameByID, id)
  if ok and type(name) == "string" then
    return name
  end
  return nil
end

function live.itemIcon(id)
  if type(C_Item) ~= "table" or type(C_Item.GetItemIconByID) ~= "function" then
    return nil
  end
  local ok, icon = pcall(C_Item.GetItemIconByID, id)
  if ok and icon then
    return icon
  end
  return nil
end

function live.itemTier(id)
  if type(C_TradeSkillUI) ~= "table" then
    return nil
  end
  if type(C_TradeSkillUI.GetItemCraftedQualityByItemInfo) == "function" then
    local ok, tier = pcall(C_TradeSkillUI.GetItemCraftedQualityByItemInfo, id)
    if ok and tier then
      return tier
    end
  end
  if type(C_TradeSkillUI.GetItemReagentQualityByItemInfo) == "function" then
    local ok, tier = pcall(C_TradeSkillUI.GetItemReagentQualityByItemInfo, id)
    if ok and tier then
      return tier
    end
  end
  return nil
end

function live.pet(speciesID)
  if type(C_PetJournal) ~= "table" then
    return nil
  end
  local okName, name = pcall(function()
    if type(C_PetJournal.GetPetInfoBySpeciesID) ~= "function" then
      return nil
    end
    return C_PetJournal.GetPetInfoBySpeciesID(speciesID)
  end)
  if not okName or type(name) ~= "string" then
    return nil
  end
  if type(C_PetJournal.FindPetIDByName) == "function" then
    local okPet, petGUID = pcall(C_PetJournal.FindPetIDByName, name)
    if okPet then
      return name, petGUID ~= nil
    end
  end
  return name, nil
end

function live.mount(id)
  if type(C_MountJournal) ~= "table" or type(C_MountJournal.GetMountInfoByID) ~= "function" then
    return nil
  end
  local ok, name, spellID, icon, _, _, _, _, _, _, _, isCollected, _, shouldHide =
    pcall(C_MountJournal.GetMountInfoByID, id)
  if not ok or name == nil then
    return nil
  end
  local usable = isCollected and not shouldHide
  if spellID then
    local full = live.spellFull(spellID)
    if full then
      name = full
    end
  end
  return name, spellID, icon, usable
end

function live.prof(orderIndex)
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then
    return nil
  end
  local okProf, prof1, prof2 = pcall(GetProfessions)
  if not okProf then
    return nil
  end
  local index = prof1
  if orderIndex == 2 then
    index = prof2
  end
  if not index then
    return nil
  end
  local okInfo, name, texture, _, _, _, spellOffset = pcall(GetProfessionInfo, index)
  if not okInfo or not spellOffset then
    return nil
  end
  local slot = spellOffset + 1
  local getSlot = nil
  if type(C_SpellBook) == "table" and type(C_SpellBook.GetSpellBookItemType) == "function" then
    getSlot = function()
      return C_SpellBook.GetSpellBookItemType(slot, 0)
    end
  elseif type(GetSpellBookItemInfo) == "function" then
    getSlot = function()
      return GetSpellBookItemInfo(slot, "spell")
    end
  end
  if not getSlot then
    return nil
  end
  local okSlot, _, _, spellID = pcall(getSlot)
  if not okSlot or not spellID then
    return nil
  end
  return { spellID = spellID, texture = texture, name = name }
end

function live.perform(actionType, id)
  if actionType == "spell" then
    if type(C_SpellBook) == "table" and type(C_SpellBook.IsSpellKnown) == "function" then
      local ok, known = pcall(C_SpellBook.IsSpellKnown, id)
      if ok and known then
        return true
      end
    end
    return nil
  end
  if actionType == "item" then
    local usable
    if type(C_Item) == "table" and type(C_Item.GetItemCount) == "function" then
      local ok, count = pcall(C_Item.GetItemCount, id, true, true, true, true)
      if ok and type(count) == "number" then
        usable = count > 0
      end
    end
    local consumable
    if type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" then
      local ok, _, _, _, _, _, classID = pcall(C_Item.GetItemInfo, id)
      if ok and classID == 0 then
        consumable = true
      end
    end
    return usable, consumable
  end
  return true
end

-- A toy leaves the bags when learned, so the count reads zero for an
-- owned toy; detection (not ownership) is what the tooltip needs.
function live.isToy(id)
  if type(C_ToyBox) == "table" and type(C_ToyBox.GetToyInfo) == "function" then
    local ok, info = pcall(C_ToyBox.GetToyInfo, id)
    if ok and info ~= nil then
      return true
    end
  end
  return nil
end

-- Macro-text handlers for the lines that are not spells or items:
-- /randompet, /summonpet, /dismiss, /emote, /macro. Each maps to a
-- flyout button action resolved at press time.
local macroHandlers = {
  ["(/randomfavoritepet)"] = "randompet",
  ["(/randompet)"] = "randompet",
  ["/summonpet%s+(.+)"] = "summonpet",
  ["/sp%s+(.+)"] = "summonpet",
  ["(/dismisspet)"] = "dismiss",
  ["/emote%s+(.+)"] = "emote",
  ["/e%s+(.+)"] = "emote",
  ["/macro%s+(.+)"] = "macro",
}

local QUESTION = 134400
local RANDOM_MOUNT_SPELL = 150544

-- A body carries a drawer when one of its lines is the directive, new
-- spelling or the legacy one from the replaced addon.
function drawer.HasDirective(body)
  if type(body) ~= "string" then
    return false
  end
  for line in string.gmatch(body, "[^\n]+") do
    local tag = string.match(line, "^#(%w+):drawer")
    if tag == "vui" or tag == "plumber" then
      return true
    end
  end
  return false
end

-- Parse one drawer body into the flyout action list. Returns the list,
-- empty when the body carries no directive or no usable line. The opts
-- table mirrors the live refresh ({checkUsability, hideUnusable,
-- alwaysShowConsumables}); without it every named action is listed.
function drawer.Parse(body, api, opts)
  local actions = {}
  if type(body) ~= "string" then
    return actions
  end
  api = api or live
  opts = opts or {}
  if not drawer.HasDirective(body) then
    return actions
  end
  for line in string.gmatch(body, "#(/[^\n]+)") do
    local actionType, id, name, icon, macroText
    local usable, tooltipRightText, craftingQuality
    local temp = match(line, "/use%s+mount:(%d+)") or match(line, "/cast%s+mount:(%d+)")
    if temp then
      actionType = "mount"
      id = tonumber(temp)
    end
    if not actionType then
      temp = match(line, "/sp%s+pet:(%d+)")
      if temp then
        actionType = "summonpet"
        local petName, petUsable = api.pet(tonumber(temp))
        if petName then
          name = petName
          id = petName
          usable = petUsable
          macroText = "/summonpet " .. petName
        else
          name = "Unknown Pet"
          id = name
          usable = false
          macroText = ""
        end
      end
    end
    if not actionType then
      temp = match(line, "/cast%s+spell:(%d+)")
      temp = temp and tonumber(temp)
      if temp then
        actionType = "spell"
        local full, _, sub = api.spellFull(temp)
        if full then
          id = temp
          name = full
          tooltipRightText = sub
        end
      end
    end
    if not actionType then
      temp = match(line, "/cast%s+(.+)")
      if temp then
        actionType = "spell"
        name = temp
      end
    end
    if not actionType then
      temp = match(line, "/use%s+item:(%d+)")
      temp = temp and tonumber(temp)
      if temp then
        actionType = "item"
        id = temp
      end
    end
    if not actionType then
      temp = match(line, "/use%s+(.+)")
      if temp then
        actionType = "item"
        name = temp
      end
    end
    if not actionType then
      temp = match(line, "/prof(%d)")
      if temp then
        local order = tonumber(temp)
        if order == 1 or order == 2 then
          local info = api.prof(order)
          if info then
            actionType = "spell"
            id = info.spellID
            name = info.name
            icon = info.texture
            usable = true
          end
        end
      end
    end
    if not actionType then
      for pattern, handler in pairs(macroHandlers) do
        local arg = match(line, pattern)
        if arg then
          id = arg
          actionType = handler
          icon = 136243
          break
        end
      end
    end
    if actionType then
      if actionType == "spell" then
        if not id and name then
          local spellID, spellIcon = api.spellNamed(name)
          if spellID then
            id = spellID
            icon = icon or spellIcon
            usable = true
          end
        end
        if id and not icon and api.spellIcon then
          icon = api.spellIcon(id) or QUESTION
        end
        if opts.checkUsability and id and usable == nil and api.perform then
          local performed, consumable = api.perform(actionType, id)
          if performed then
            usable = true
          elseif consumable and opts.alwaysShowConsumables then
            usable = true
          end
        end
        if name then
          macroText = "/cast " .. name
        end
      elseif actionType == "item" then
        if not id and name and api.itemID then
          id = api.itemID(name)
        end
        if id and api.itemKnown and api.itemKnown(id) then
          name = api.itemName(id) or name
          icon = (api.itemIcon and api.itemIcon(id)) or icon
          macroText = string.format('/use "item:%d"', id)
          craftingQuality = api.itemTier and api.itemTier(id) or nil
          if name and craftingQuality then
            name = string.format("%s T%s", name, craftingQuality)
          end
        end
      elseif actionType == "mount" then
        if id == 0 then
          name = "Random Favorite Mount"
          icon = (api.spellIcon and api.spellIcon(RANDOM_MOUNT_SPELL)) or QUESTION
          usable = true
          macroText = "/run C_MountJournal.SummonByID(0)"
          id = RANDOM_MOUNT_SPELL
        else
          local mountName, spellID, mountIcon, mountUsable = api.mount(id)
          if mountName then
            name = mountName
            icon = mountIcon
            usable = mountUsable
            macroText = string.format("/run C_MountJournal.SummonByID(%d)", id)
            id = spellID or id
          else
            id = nil
          end
        end
      elseif
        actionType == "summonpet"
        or actionType == "macro"
        or actionType == "emote"
        or actionType == "dismiss"
        or actionType == "randompet"
      then
        name = name or line
        macroText = macroText or line
        if usable == nil then
          usable = true
        end
      end
      if opts.hideUnusable and not usable then
        id = nil
      end
      if id and id ~= 0 then
        actions[#actions + 1] = {
          tooltipLineText = name,
          tooltipRightText = tooltipRightText,
          icon = icon,
          actionType = actionType,
          id = id,
          usable = usable,
          macroText = macroText,
          rawMacroText = line,
        }
      end
    end
  end
  return actions
end

-- The click-handler wiring lives on the macro's last line as
-- /click VUID<n>. RepairBody strips stale wiring so a rebuild writes
-- fresh; both are pure text, headless-testable.
function drawer.RepairBody(body)
  if type(body) ~= "string" then
    return body, false
  end
  local pattern = "/click%s+" .. drawer.HandlerPrefix() .. "%d+"
  if not string.find(body, pattern) then
    return body, false
  end
  local cleaned = string.gsub(body, pattern, "")
  while string.find(cleaned, "\n\n", 1, true) do
    cleaned = string.gsub(cleaned, "\n\n", "\n")
  end
  cleaned = string.gsub(cleaned, "%s+$", "")
  return cleaned, true
end

function drawer.HandlerPrefix()
  return "VUID"
end

-- Append the handler line, overwriting the macro tail when the 255
-- character limit would otherwise break the save.
function drawer.AppendClick(body, handlerName)
  local extraLine = "/click " .. handlerName
  local needed = string.len(extraLine) + 3
  if string.len(body) + needed >= 255 then
    local tail = string.rep(".", needed)
    body = string.gsub(body, tail .. "$", extraLine)
    return body, true
  end
  return body .. "\n\n" .. extraLine, false
end
