local _, ns = ...
local drawer = ns.drawer
local scan = {}
drawer.Scan = scan

-- The refresh engine: finds drawer macros, parses them, wires the
-- click handlers, and rewrites the /click line. Everything mutating
-- runs outside combat; in combat the work waits for PLAYER_REGEN_ENABLED.
-- Events mirror the addon's needs: macro roster changes always; bag
-- and spell changes stay off, because frequent updates are baked off.

scan.CONSTANT_EVENTS = {
  "ACTIVE_TALENT_GROUP_CHANGED",
  "NEW_TOY_ADDED",
  "NEW_PET_ADDED",
  "NEW_MOUNT_ADDED",
  "SKILL_LINES_CHANGED",
}
-- Bag and spell changes stay off: frequent updates are baked off,
-- so there are no lazy events to register.

-- Spell IDs whose /cast name collides with another spell: the handler
-- must address them by ID, trading away close-after-click in combat.
local NEEDS_ID = {
  [440977] = true,
  [1223388] = true,
}

function drawer.SpellNeedsID(id)
  return NEEDS_ID[id] == true
end

local function combat()
  return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local function macroCount()
  if type(GetNumMacros) ~= "function" then
    return 0, 0
  end
  local ok, account, character = pcall(GetNumMacros)
  if ok then
    return account or 0, character or 0
  end
  return 0, 0
end

-- Every macro carrying a drawer directive. Pure roster read, safe
-- anywhere; tests stub the macro API.
local frame = nil
local dirty = false
local waitTime = 0
local requestUpdate, hookTooltip

-- Guarded registration: event names only register where the client
-- knows them, so an unknown name never errors at boot. Same shape
-- as consumables Scan: fail open where the validator is absent,
-- respect it where present. Declared after `frame` so the helpers
-- close over the module-local frame, not a global.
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

function scan.find()
  local found = {}
  if type(GetMacroBody) ~= "function" then
    return found
  end
  local account, character = macroCount()
  local ranges = { { 1, account } }
  local charBase = (type(MAX_ACCOUNT_MACROS) == "number") and MAX_ACCOUNT_MACROS or 120
  if character > 0 then
    ranges[#ranges + 1] = { charBase + 1, charBase + character }
  end
  for _, range in ipairs(ranges) do
    for index = range[1], range[2] do
      local ok, body = pcall(GetMacroBody, index)
      if ok and type(body) == "string" and drawer.HasDirective(body) then
        found[#found + 1] = index
      end
    end
  end
  return found
end

function drawer.CooldownInfo(action)
  if type(action) ~= "table" or action.id == nil then
    return nil
  end
  if action.actionType == "spell" and type(action.id) == "number" then
    if type(C_Spell) == "table" then
      if type(C_Spell.GetSpellCharges) == "function" then
        local ok, charges = pcall(C_Spell.GetSpellCharges, action.id)
        if ok and type(charges) == "table" then
          local current = charges.currentCharges
          if canaccessvalue and not canaccessvalue(current) then
            return nil
          end
          local start = charges.cooldownStartTime
          if canaccessvalue and not canaccessvalue(start) then
            return nil
          end
          local duration = charges.cooldownDuration
          if canaccessvalue and not canaccessvalue(duration) then
            return nil
          end
          if (current or 0) > 0 and (start or 0) > 0 and (duration or 0) > 0 then
            return start, duration
          end
        end
      end
      if type(C_Spell.GetSpellCooldown) == "function" then
        local ok, info = pcall(C_Spell.GetSpellCooldown, action.id)
        if ok and type(info) == "table" and info.isEnabled then
          local start = info.startTime
          if canaccessvalue and not canaccessvalue(start) then
            return nil
          end
          local duration = info.duration
          if canaccessvalue and not canaccessvalue(duration) then
            return nil
          end
          if (start or 0) > 0 and (duration or 0) > 0 then
            return start, duration
          end
        end
      end
    end
  elseif action.actionType == "item" and type(action.id) == "number" then
    local getCooldown = nil
    if type(C_Item) == "table" and type(C_Item.GetItemCooldown) == "function" then
      getCooldown = C_Item.GetItemCooldown
    elseif type(C_Container) == "table" and type(C_Container.GetItemCooldown) == "function" then
      getCooldown = C_Container.GetItemCooldown
    end
    if getCooldown then
      local ok, start, duration, enable = pcall(getCooldown, action.id)
      if ok and enable == 1 and start and start > 0 and duration and duration > 0 then
        return start, duration
      end
    end
  end
  return nil
end

-- Guest price line for one item action, or nil when there is no
-- price to show: Auctionator absent, unscanned, or broken adds
-- nothing to the tooltip at all.
function scan.auctionLine(action)
  if type(action) ~= "table" or action.actionType ~= "item" or type(action.id) ~= "number" then
    return nil
  end
  if type(ns.inventory) ~= "table" or type(ns.inventory.AuctionPriceByItemID) ~= "function" then
    return nil
  end
  local okPrice, price = pcall(ns.inventory.AuctionPriceByItemID, action.id)
  if not okPrice then
    return nil
  end
  local text = ns.inventory.PriceLine(price)
  if text == nil then
    return nil
  end
  return "AH: " .. text .. " (Auctionator)"
end

function drawer.ItemCount(action)
  if type(action) ~= "table" or action.actionType ~= "item" or type(action.id) ~= "number" then
    return nil
  end
  if type(C_Item) == "table" and type(C_Item.GetItemCount) == "function" then
    local ok, count = pcall(C_Item.GetItemCount, action.id)
    if ok and type(count) == "number" then
      return count
    end
  end
  return nil
end

-- Baked product behavior, not options: unusable stays visible
-- (dimmed), consumables always show, the drawer closes after a click,
-- and buttons grid four across.
local function parseOpts()
  return {
    checkUsability = true,
    hideUnusable = false,
    alwaysShowConsumables = true,
  }
end

local function wireOpts()
  return {
    closeAfterClick = true,
    singleRow = false,
  }
end

-- Rebuild every drawer macro's click wiring. Returns true when the
-- work ran, false when combat deferred it. Safe to call often: macros
-- whose wiring already matches are left alone.
function scan.refresh()
  if type(GetMacroInfo) ~= "function" or type(EditMacro) ~= "function" then
    return false
  end
  if combat() then
    scan.deferred = true
    return false
  end
  scan.deferred = nil
  drawer.Flyout.release()
  local drawers = scan.find()
  local overflowed = false
  local shifted = false
  for _, index in ipairs(drawers) do
    local okInfo, name, icon, body = pcall(GetMacroInfo, index)
    if okInfo and type(body) == "string" then
      local actions = drawer.Parse(body, nil, parseOpts())
      if #actions > 0 then
        local handlerName = drawer.Flyout.wire(actions, wireOpts())
        if handlerName then
          local cleaned = drawer.RepairBody(body)
          local rewritten, overflow = drawer.AppendClick(cleaned, handlerName)
          if rewritten ~= body or overflow then
            local okEdit, newIndex = pcall(EditMacro, index, name, icon, rewritten)
            if okEdit and newIndex and newIndex ~= index then
              shifted = true
            end
            if overflow then
              overflowed = true
            end
          end
        end
      end
    end
  end
  if shifted or overflowed then
    requestUpdate(0)
  end
  drawer.Flyout.close()
  return true
end

-- Chat lines for /vui drawer survey: one per drawer macro, with its
-- action count and wiring state.
function scan.survey()
  local lines = {}
  if type(GetMacroInfo) ~= "function" then
    return lines
  end
  for _, index in ipairs(scan.find()) do
    local okInfo, name, _, body = pcall(GetMacroInfo, index)
    if okInfo and type(body) == "string" then
      local actions = drawer.Parse(body)
      local wired = string.find(body, "/click%s+" .. drawer.HandlerPrefix() .. "%d+")
      lines[#lines + 1] = string.format(
        "%s: %d action%s%s",
        tostring(name),
        #actions,
        (#actions == 1) and "" or "s",
        wired and "" or " (unwired)"
      )
    end
  end
  return lines
end

requestUpdate = function(delay)
  if not frame then
    return
  end
  dirty = true
  waitTime = -(delay or 0.2)
  frame:SetScript("OnUpdate", function(_, elapsed)
    waitTime = waitTime + elapsed
    if waitTime > 0 then
      frame:SetScript("OnUpdate", nil)
      if dirty then
        dirty = false
        if combat() then
          scan.deferred = true
        else
          scan.refresh()
          drawer.Flyout.close()
        end
      end
    end
  end)
end

local function onEvent(_, event)
  if event == "PLAYER_ENTERING_WORLD" then
    if type(C_Spell) == "table" and type(C_Spell.RequestLoadSpellData) == "function" then
      pcall(C_Spell.RequestLoadSpellData, 150544)
    end
    requestUpdate(0.5)
  elseif event == "PLAYER_REGEN_ENABLED" then
    if scan.deferred then
      scan.deferred = nil
      requestUpdate(0)
    else
      drawer.Flyout.close()
    end
  elseif event == "UPDATE_MACROS" then
    requestUpdate(0.2)
  else
    requestUpdate(0.2)
  end
end

function scan.init()
  if frame ~= nil then
    return
  end
  if type(CreateFrame) ~= "function" then
    return
  end
  frame = CreateFrame("Frame")
  scan.frame = frame
  frame:SetScript("OnEvent", onEvent)
  hookTooltip()
end

-- The enable toggle, live: off unregisters everything and releases
-- the click wiring (macros keep their lines, drawers stop popping);
-- on re-registers and rebuilds.
function scan.setEnabled(on)
  if frame == nil then
    return
  end
  if on then
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("UPDATE_MACROS")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    for _, event in ipairs(scan.CONSTANT_EVENTS) do
      reg(event)
    end
    scan.refresh()
  else
    frame:UnregisterEvent("PLAYER_ENTERING_WORLD")
    frame:UnregisterEvent("UPDATE_MACROS")
    frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
    for _, event in ipairs(scan.CONSTANT_EVENTS) do
      unreg(event)
    end
    scan.deferred = nil
    drawer.Flyout.release()
    drawer.Flyout.close()
  end
end

function scan.applyOptions()
  requestUpdate(0)
end

-- Macro tooltip hook: list the drawer contents under the macro, plus
-- the rebuild state when the last pass could not run.
hookTooltip = function()
  if type(TooltipDataProcessor) ~= "table" or type(TooltipDataProcessor.AddTooltipPostCall) ~= "function" then
    return
  end
  local dataType = nil
  if type(Enum) == "table" and type(Enum.TooltipDataType) == "table" then
    dataType = Enum.TooltipDataType.Macro
  end
  if dataType == nil then
    return
  end
  pcall(TooltipDataProcessor.AddTooltipPostCall, dataType, function(tooltip)
    if type(GetActionInfo) ~= "function" then
      return
    end
    local info = tooltip.infoList and tooltip.infoList[1]
    local data = info and info.tooltipData
    if not data or data.type ~= dataType then
      return
    end
    local getter = info.getterArgs
    local slot = getter and getter[1]
    if not slot then
      return
    end
    local okAction, actionType, id, subType = pcall(GetActionInfo, slot)
    if not okAction or actionType ~= "macro" then
      return
    end
    local macroIndex = nil
    if subType == "" then
      macroIndex = id
    elseif subType == "spell" and type(GetMacroIndexByName) == "function" then
      local lines = data and data.lines
      local macroName = lines and lines[1] and lines[1].leftText
      if macroName then
        local okMacro, resolved = pcall(GetMacroIndexByName, macroName)
        if okMacro then
          macroIndex = resolved
        end
      end
    end
    if not macroIndex or type(GetMacroBody) ~= "function" then
      return
    end
    local okBody, body = pcall(GetMacroBody, macroIndex)
    if not okBody or type(body) ~= "string" then
      return
    end
    if not drawer.HasDirective(body) then
      return
    end
    local actions = drawer.Parse(body)
    if #actions == 0 then
      return
    end
    if scan.deferred then
      tooltip:AddLine("The drawer updates after leaving combat.", 1, 0.1, 0.1, true)
    end
    for _, action in ipairs(actions) do
      if action.tooltipLineText then
        if action.usable then
          tooltip:AddLine(action.tooltipLineText, 1, 0.82, 0)
        else
          tooltip:AddLine(action.tooltipLineText, 0.6, 0.6, 0.6)
        end
      end
      local priceLine = scan.auctionLine(action)
      if priceLine ~= nil then
        tooltip:AddLine(priceLine, 0.5, 0.5, 0.5)
      end
    end
    tooltip:Show()
  end)
end
