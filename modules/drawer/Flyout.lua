local _, ns = ...
local drawer = ns.drawer
local flyout = {}
drawer.Flyout = flyout

-- The secure flyout: the visible drawer. Pure Blizzard chrome, no art
-- of its own. Secure buttons (SecureActionButtonTemplate) carry the
-- clicks; plain visual buttons carry the icons, counts, and cooldowns.
-- The click handlers are named VUID<n> so they never collide with the
-- addon this replaces when both run at once. Everything secure builds
-- lazily on the first drawer macro and only outside combat; a client
-- without the secure handler templates degrades to no drawers, said
-- once, never an error.

flyout.BUTTON_SIZE = 45
flyout.MAX_BUTTONS = 16
flyout.MAX_PER_ROW = 4
flyout.ATLAS_NORMAL = "UI-HUD-ActionBar-IconFrame"
flyout.ATLAS_PUSHED = "UI-HUD-ActionBar-IconFrame-Down"
flyout.ATLAS_HOVER = "UI-HUD-ActionBar-IconFrame-Mouseover"

local root = nil
local container = nil
local secureButtons = {}
local visualButtons = {}
local handlers = {}
local usedHandlers = 0
local emptyHandlerName = nil
local closeHandlerName = nil
local currentActions = nil

local function combat()
  return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local function cursorPosition()
  if type(GetCursorPosition) ~= "function" then
    return 0, 0
  end
  local x, y = GetCursorPosition()
  local scale = 1
  if type(UIParent) == "table" and type(UIParent.GetEffectiveScale) == "function" then
    local ok, s = pcall(UIParent.GetEffectiveScale, UIParent)
    if ok and type(s) == "number" and s ~= 0 then
      scale = s
    end
  end
  return (x or 0) / scale, (y or 0) / scale
end

local function makeVisualButton(parent)
  local button = CreateFrame("Button", nil, parent)
  button:SetSize(flyout.BUTTON_SIZE, flyout.BUTTON_SIZE)
  button:Hide()
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetSize(40, 40)
  icon:SetPoint("CENTER", button, "CENTER", 0, 0)
  button.Icon = icon
  if button.SetNormalAtlas then
    button:SetNormalAtlas(flyout.ATLAS_NORMAL)
  end
  if button.SetPushedAtlas then
    button:SetPushedAtlas(flyout.ATLAS_PUSHED)
  end
  if button.SetHighlightAtlas then
    button:SetHighlightAtlas(flyout.ATLAS_HOVER)
  end
  local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  count:SetJustifyH("RIGHT")
  count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -3, 3)
  button.Count = count
  local subtext = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  subtext:SetJustifyH("RIGHT")
  subtext:SetPoint("TOPRIGHT", button, "TOPRIGHT", -3, -3)
  button.Subtext = subtext
  local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
  cooldown:SetAllPoints(icon)
  cooldown:Hide()
  button.Cooldown = cooldown
  return button
end

local function visual(index)
  if not visualButtons[index] then
    visualButtons[index] = makeVisualButton(UIParent)
  end
  return visualButtons[index]
end

local function setupHandler(handler)
  handler:RegisterForClicks("AnyUp")
  handler:SetFrameRef("MainFrame", root)
  handler:SetFrameRef("UIParent", UIParent)
  handler:SetFrameRef("ActionButtonContainer", container)
  for index, button in ipairs(secureButtons) do
    handler:SetFrameRef("SecureButton" .. index, button)
  end
end

-- The click script runs tainted-safe: only frame methods, attributes,
-- and the layout numbers baked in at build time.
local HANDLER_ONCLICK_FORMAT = [=[
  local frame = self:GetFrameRef("MainFrame");
  local handlerID = self:GetID();
  local show = (not frame:IsShown()) or (handlerID ~= frame:GetID());
  if show then
    frame:SetID(handlerID);
    local UIParent = self:GetFrameRef("UIParent");
    local uiWidth = self:GetWidth();
    local uiHeight = self:GetHeight();
    local xRatio, yRatio = self:GetMousePosition();
    if xRatio and yRatio then
      local numActions = self:GetAttribute("numActions");
      local ActionButtonContainer = self:GetFrameRef("ActionButtonContainer");
      local index = numActions + 1;
      local button = self:GetFrameRef("SecureButton"..index);
      while button do
        button:Hide();
        index = index + 1;
        button = self:GetFrameRef("SecureButton"..index);
      end
      local numButtons = 0;
      local buttonSize = %s;
      local useGridLayout = %s;
      local maxButtonPerRow = %s;
      local gap = 2;
      local h = 0;
      local v = 0;
      for i = 1, numActions do
        button = self:GetFrameRef("SecureButton"..i);
        if button then
          numButtons = numButtons + 1;
          local processed = false;
          if self:GetAttribute("shouldUseSpellID"..i) then
            local spellID = self:GetAttribute("actionID"..i);
            if spellID and spellID > 0 then
              processed = true;
              button:SetAttribute("type", "spell");
              button:SetAttribute("spell", spellID);
            end
          end
          local customMacroName = self:GetAttribute("runMacroByName"..i);
          if customMacroName then
            processed = true;
            button:SetAttribute("type", "macro");
            button:SetAttribute("macro", customMacroName);
            button:SetAttribute("macrotext", nil);
          else
            button:SetAttribute("macro", nil);
          end
          if not processed then
            local macroText = self:GetAttribute("customMacroText"..i);
            button:SetAttribute("type", "macro");
            button:SetAttribute("macrotext", macroText);
          end
          button:SetFrameLevel(10);
          button:ClearAllPoints();
          h = h + 1;
          if useGridLayout then
            if h > maxButtonPerRow then
              h = 1;
              v = v + 1;
            end
          end
          button:SetPoint("TOPLEFT", ActionButtonContainer, "TOPLEFT", gap + (h - 1) * (buttonSize + gap), -gap - v * (buttonSize + gap));
          button:Show();
        end
      end
      if v > 0 then
        h = maxButtonPerRow;
      end
      local x = uiWidth * xRatio;
      local y = uiHeight * yRatio;
      if numActions == 0 then
        h = 4;
      end
      ActionButtonContainer:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x - 24.0, y + 26.0);
      ActionButtonContainer:SetWidth(h * (buttonSize + gap) + gap);
      ActionButtonContainer:SetHeight((v + 1) * (buttonSize + gap) + gap);
      frame:Show();
      ActionButtonContainer:Show();
    end
  else
    frame:Hide();
  end
]=]

local function buildSecure()
  if root ~= nil then
    return true
  end
  if type(CreateFrame) ~= "function" or type(UIParent) ~= "table" then
    return false
  end
  local ok = pcall(function()
    root = CreateFrame(
      "Frame",
      "VocUIDrawerContainer",
      UIParent,
      "SecureHandlerMouseUpDownTemplate, SecureHandlerShowHideTemplate",
      "SecureHandlerClickTemplate",
      "InsecureMouseClicksPropagatorTemplate, InsecureMouseMotionPropagatorTemplate"
    )
  end)
  if not ok or type(root) ~= "table" then
    root = nil
    return false
  end
  root:Hide()
  root:SetAllPoints(true)
  root:SetFrameStrata("BACKGROUND")
  root:SetAttribute("_onclick", "self:Hide();")
  container = CreateFrame("Frame", nil, root, "SecureHandlerStateTemplate")
  container:SetFrameStrata("FULLSCREEN_DIALOG")
  container:SetClampedToScreen(true)
  for _ = 1, flyout.MAX_BUTTONS do
    local button = CreateFrame("Button", nil, container, "SecureActionButtonTemplate")
    button:SetSize(flyout.BUTTON_SIZE, flyout.BUTTON_SIZE)
    button:SetScript("PostClick", function()
      -- Baked in: the drawer always closes after a click.
      if not combat() then
        root:Hide()
      end
    end)
    secureButtons[#secureButtons + 1] = button
  end
  flyout.frame = root
  flyout.container = container
  return true
end

local function acquireHandler()
  usedHandlers = usedHandlers + 1
  if not handlers[usedHandlers] then
    local handler = CreateFrame("Button", "VUID" .. usedHandlers, UIParent, "SecureHandlerClickTemplate")
    handler:Hide()
    handler:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    handler:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0)
    handler:SetID(usedHandlers)
    setupHandler(handler)
    handlers[usedHandlers] = handler
  end
  return handlers[usedHandlers]
end

local function onclickScript(singleRow)
  return string.format(HANDLER_ONCLICK_FORMAT, flyout.BUTTON_SIZE, tostring(not singleRow), flyout.MAX_PER_ROW)
end

-- Wire actions to a click handler and return its /click name, or nil
-- when there is nothing to show. Out of combat only.
function flyout.wire(actions, opts)
  opts = opts or {}
  if combat() then
    return nil
  end
  if not buildSecure() then
    return nil
  end
  local count = (type(actions) == "table") and #actions or 0
  if count == 0 then
    if emptyHandlerName then
      return emptyHandlerName
    end
  end
  local handler = acquireHandler()
  if count == 0 then
    emptyHandlerName = handler:GetName()
  end
  handler:SetAttribute("numActions", count)
  local appended = nil
  if opts.closeAfterClick then
    if not closeHandlerName then
      local closer = acquireHandler()
      closer:SetAttribute("_onclick", 'local frame = self:GetFrameRef("MainFrame"); frame:Hide();')
      closeHandlerName = closer:GetName()
    end
    appended = "\n/click " .. closeHandlerName
  end
  for i, action in ipairs(actions) do
    if action.actionType == "macro" then
      handler:SetAttribute("runMacroByName" .. i, action.id or "")
    else
      handler:SetAttribute("runMacroByName" .. i, nil)
    end
    if appended then
      handler:SetAttribute("customMacroText" .. i, (action.macroText or "") .. appended)
    else
      handler:SetAttribute("customMacroText" .. i, action.macroText)
    end
    if
      action.actionType == "spell"
      and type(action.id) == "number"
      and drawer.SpellNeedsID
      and drawer.SpellNeedsID(action.id)
    then
      handler:SetAttribute("shouldUseSpellID" .. i, true)
    else
      handler:SetAttribute("shouldUseSpellID" .. i, nil)
    end
    handler:SetAttribute("actionID" .. i, action.id)
  end
  handler:SetScript("PreClick", function()
    if not (flyout.frame:IsShown() and currentActions == actions) then
      flyout.show(actions)
    end
    if not combat() then
      flyout.syncClicks()
    end
  end)
  handler:SetAttribute("_onclick", onclickScript(opts.singleRow))
  return handler:GetName()
end

-- Buttons answer on key-down for players who click that way, on key-up
-- for everyone else, matching the client's own action bars.
local useKeyDown = nil
function flyout.syncClicks()
  if type(C_CVar) == "table" and type(C_CVar.GetCVarBool) == "function" then
    local ok, down = pcall(C_CVar.GetCVarBool, "ActionButtonUseKeyDown")
    if ok then
      useKeyDown = down == true
    end
  end
  local first, second = "LeftButtonUp", "RightButtonUp"
  if useKeyDown then
    first, second = "LeftButtonDown", "RightButtonDown"
  end
  for _, button in ipairs(secureButtons) do
    button:RegisterForClicks(first, second)
  end
end
function flyout.release()
  if combat() then
    return
  end
  usedHandlers = 0
  emptyHandlerName = nil
  for _, handler in ipairs(handlers) do
    handler:SetAttribute("_onclick", nil)
  end
end

function flyout.close()
  if not combat() and root ~= nil and root:IsShown() then
    root:Hide()
  end
end

-- The visual layer: plain buttons mirroring the secure set, shown at
-- the cursor when the handler fires its PreClick.
function flyout.show(actions)
  currentActions = actions
  if #actions == 0 or not buildSecure() then
    return
  end
  -- Baked in: buttons grid four across, never one row.
  local singleRow = false
  local gap = 2
  local size = flyout.BUTTON_SIZE
  local h, v = 0, 0
  for i, action in ipairs(actions) do
    if i > flyout.MAX_BUTTONS then
      break
    end
    local button = visual(i)
    button.actionType = action.actionType
    button.actionID = action.id
    button.Icon:SetTexture(action.icon)
    flyout.paintUsable(button, action.usable)
    if action.tooltipRightText then
      local rank = string.match(action.tooltipRightText, "%d+")
      button.Subtext:SetText(rank or "")
    else
      button.Subtext:SetText("")
    end
    flyout.paintCooldown(button, action)
    flyout.paintCount(button, action)
    h = h + 1
    if not singleRow and h > flyout.MAX_PER_ROW then
      h = 1
      v = v + 1
    end
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", container, "TOPLEFT", gap + (h - 1) * (size + gap), -gap - v * (size + gap))
    button:Show()
  end
  for i = #actions + 1, flyout.MAX_BUTTONS do
    if visualButtons[i] then
      visualButtons[i]:Hide()
    end
  end
  if v > 0 then
    h = flyout.MAX_PER_ROW
  end
  local width = h * (size + gap) + gap
  local height = (v + 1) * (size + gap) + gap
  local x, y = cursorPosition()
  container:SetSize(width, height)
  container:ClearAllPoints()
  container:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x - 24.0, y + 26.0)
  container:SetFrameLevel(7)
  container:Show()
end

function flyout.paintUsable(button, usable)
  if usable == false then
    button.Icon:SetVertexColor(ns.rgb(ns.COLORS.muted))
  else
    button.Icon:SetVertexColor(ns.rgb(ns.COLORS.text))
  end
end

function flyout.paintCooldown(button, action)
  local cooldown = button.Cooldown
  if not cooldown then
    return
  end
  if drawer.CooldownInfo then
    local start, duration = drawer.CooldownInfo(action)
    if start and duration and duration > 0 then
      cooldown:SetCooldown(start, duration)
      cooldown:Show()
      return
    end
  end
  cooldown:Hide()
  if cooldown.Clear then
    cooldown:Clear()
  end
end

function flyout.paintCount(button, action)
  if not button.Count then
    return
  end
  if drawer.ItemCount then
    local count = drawer.ItemCount(action)
    if type(count) == "number" and count > 1 then
      button.Count:SetText(count)
    else
      button.Count:SetText("")
    end
  else
    button.Count:SetText("")
  end
end
