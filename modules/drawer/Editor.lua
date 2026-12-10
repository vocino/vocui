local _, ns = ...
local drawer = ns.drawer
local editor = {}
drawer.Editor = editor

-- The macro-frame companion: a preview strip under the stock macro
-- frame for macros carrying a drawer directive. Drag an item, spell,
-- pet, mount, or macro onto the receptor to append its drawer line;
-- drag preview icons to reorder; control-click one to take its icon
-- for the macro. No Plumber art, no MacroToolkit support, no editor
-- checkboxes: the Drawers toggle lives on the Action Bars page.

editor.ICON_SIZE = 32
editor.ICON_GAP = 4
editor.QUESTION = 134400

local extra = nil
local sourceBox = nil
local previewButtons = {}
local receptor = nil
local receptorLabel = nil
local noteLine = nil
local draggedIndex = nil
local currentMacro = nil
local dirtyTimer = 0

local function combat()
  return type(InCombatLockdown) == "function" and InCombatLockdown()
end
local function apiIsToy(id)
  return drawer.live.isToy(id) == true
end

local function currentIndex()
  if type(MacroFrame) ~= "table" then
    return nil
  end
  if type(MacroFrame.GetSelectedIndex) ~= "function" then
    return nil
  end
  local okSel, selected = pcall(MacroFrame.GetSelectedIndex, MacroFrame)
  if not okSel or not selected then
    return nil
  end
  if type(MacroFrame.GetMacroDataIndex) == "function" then
    local okData, actual = pcall(MacroFrame.GetMacroDataIndex, MacroFrame, selected)
    if okData and actual then
      return actual
    end
  end
  return selected
end

local function macroBody(index)
  if type(GetMacroBody) ~= "function" then
    return nil
  end
  local ok, body = pcall(GetMacroBody, index)
  if ok and type(body) == "string" then
    return body
  end
  return nil
end

local function saveBody(index, body)
  if combat() then
    return false
  end
  if type(EditMacro) ~= "function" then
    return false
  end
  local ok = pcall(EditMacro, index, nil, nil, body)
  return ok == true
end

local function previewTooltip(button)
  local action = button.drawerAction
  if not action then
    return
  end
  local tooltip = GameTooltip
  if type(tooltip) ~= "table" then
    return
  end
  tooltip:SetOwner(button, "ANCHOR_RIGHT")
  local done = false
  if action.actionType == "spell" and type(action.id) == "number" then
    if type(tooltip.SetSpellByID) == "function" then
      local ok = pcall(tooltip.SetSpellByID, tooltip, action.id)
      done = ok == true
    end
  elseif action.actionType == "item" and type(action.id) == "number" then
    local method = tooltip.SetItemByID
    if apiIsToy(action.id) and type(tooltip.SetToyByItemID) == "function" then
      method = tooltip.SetToyByItemID
    end
    if type(method) == "function" then
      local ok = pcall(method, tooltip, action.id)
      done = ok == true
    end
  end
  if not done and action.tooltipLineText then
    tooltip:SetText(action.tooltipLineText, 1, 1, 1, 1, true)
  end
  if combat() then
    tooltip:AddLine("Editing is disabled in combat.", 1, 0.1, 0.1, true)
  else
    tooltip:AddLine("Control-click to take this icon.", 0.1, 1, 0.1, true)
    tooltip:AddLine("Drag to reorder. Drag out to remove.", 0.1, 1, 0.1, true)
  end
  tooltip:Show()
end

local function acquirePreview(index)
  local button = previewButtons[index]
  if button then
    return button
  end
  button = CreateFrame("Button", nil, extra)
  button:SetSize(editor.ICON_SIZE, editor.ICON_SIZE)
  button:RegisterForDrag("LeftButton")
  button.drawerIndex = index
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetSize(editor.ICON_SIZE, editor.ICON_SIZE)
  icon:SetPoint("CENTER", button, "CENTER", 0, 0)
  button.Icon = icon
  button.Count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  button.Count:SetJustifyH("RIGHT")
  button.Count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
  button:SetScript("OnEnter", function(self)
    previewTooltip(self)
  end)
  button:SetScript("OnLeave", function()
    if type(GameTooltip) == "table" then
      GameTooltip:Hide()
    end
  end)
  button:SetScript("OnMouseUp", function(self, mouseButton)
    if mouseButton ~= "LeftButton" or combat() then
      return
    end
    if type(IsControlKeyDown) == "function" and IsControlKeyDown() then
      -- drawerAction is set by the module when the preview button is filled;
      -- the analyzer cannot see it through the Button class.
      ---@diagnostic disable-next-line: undefined-field
      local action = self.drawerAction
      if action and action.icon and currentMacro and type(EditMacro) == "function" then
        pcall(EditMacro, currentMacro, nil, action.icon)
      end
    end
  end)
  button:SetScript("OnDragStart", function(self)
    if combat() then
      return
    end
    draggedIndex = self.drawerIndex
  end)
  button:SetScript("OnReceiveDrag", function(self)
    editor.dropOn(self.drawerIndex)
  end)
  previewButtons[index] = button
  return button
end

local function hidePreviews(from)
  for i = from or 1, #previewButtons do
    if previewButtons[i] then
      previewButtons[i]:Hide()
      previewButtons[i].drawerAction = nil
    end
  end
end

local function drawerLines(body)
  local lines = {}
  for line in string.gmatch(body, "#(/[^\n]+)") do
    if not string.find(line, "^/click%s") then
      lines[#lines + 1] = line
    end
  end
  return lines
end

local function rebuildBody(body, lines)
  local head = string.gsub(body, "#(/[^\n]+)", "", 1)
  head = string.gsub(head, "#(/[^\n]+)", "")
  head = string.gsub(head, "\n\n\n+", "\n\n")
  head = string.gsub(head, "%s+$", "")
  for _, line in ipairs(lines) do
    head = head .. "\n#" .. line
  end
  return head
end

-- Drop the dragged preview onto another: reorder the drawer lines.
function editor.dropOn(targetIndex)
  if not draggedIndex or not currentMacro or combat() then
    draggedIndex = nil
    return
  end
  local body = macroBody(currentMacro)
  if not body then
    draggedIndex = nil
    return
  end
  local lines = drawerLines(body)
  local from = draggedIndex
  draggedIndex = nil
  if not lines[from] then
    return
  end
  if targetIndex == "remove" then
    table.remove(lines, from)
  else
    if not lines[targetIndex] or targetIndex == from then
      return
    end
    local moving = table.remove(lines, from)
    if targetIndex > from then
      targetIndex = targetIndex - 1
    end
    table.insert(lines, targetIndex, moving)
  end
  if saveBody(currentMacro, rebuildBody(body, lines)) then
    editor.refresh(true)
  end
end

local function cursorAction()
  if type(GetCursorInfo) ~= "function" then
    return nil
  end
  local cursor = { pcall(GetCursorInfo) }
  ---@type boolean, string|nil, any
  local ok, infoType, arg1 = cursor[1], cursor[2], cursor[3]
  if not ok or infoType == nil then
    return nil
  end
  local api = drawer.live
  if infoType == "item" then
    local name = type(arg1) == "number" and api.itemName(arg1) or nil
    if name then
      return string.format("Add [%s]", name), "#/use item:" .. tostring(arg1), true
    end
  elseif infoType == "spell" then
    if type(arg1) == "number" then
      local full = api.spellFull(arg1)
      if full then
        return string.format("Add [%s]", full), "#/cast spell:" .. tostring(arg1), true
      end
    end
  elseif infoType == "mount" then
    if type(arg1) == "number" then
      -- Heuristic, not a contract: journal cursor picks carry the
      -- journal index, while the Random Favorite summon arrives with
      -- an out-of-range arg, so anything above the journal range
      -- reads as the random summon (mount:0).
      if arg1 > 9999 then
        return "Add [Random Favorite Mount]", "#/use mount:0", true
      end
      local name = api.mount(arg1)
      if name then
        return string.format("Add [%s]", name), "#/use mount:" .. tostring(arg1), true
      end
    end
  elseif infoType == "battlepet" then
    if type(C_PetJournal) == "table" and type(C_PetJournal.GetPetInfoByPetID) == "function" then
      local okPet, speciesID, _, _, _, _, _, _, speciesName = pcall(C_PetJournal.GetPetInfoByPetID, arg1)
      if okPet and type(speciesID) == "number" then
        local label = (type(speciesName) == "string" and speciesName) or ("Pet " .. tostring(speciesID))
        return string.format("Add [%s]", label), "#/sp pet:" .. tostring(speciesID), true
      end
    end
    return nil
  elseif infoType == "macro" then
    if type(GetMacroInfo) == "function" then
      local okMacro, name = pcall(GetMacroInfo, arg1)
      if okMacro and name then
        return string.format("Add [%s]", name), "#/macro " .. name, true
      end
    end
  end
  return nil
end

local function refreshReceptor()
  if not receptor then
    return
  end
  local label, command = cursorAction()
  if label and command and not combat() then
    receptorLabel:SetText(label)
    receptor.command = command
    receptor:Show()
  else
    receptor:Hide()
    receptor.command = nil
  end
end

-- Refresh the strip for the selected macro. Force skips the
-- same-body shortcut after an edit this module made itself.
function editor.refresh(force)
  if not extra or not extra:IsShown() then
    return
  end
  local index = currentIndex()
  if not index then
    extra:Hide()
    return
  end
  local body = macroBody(index)
  if not body or not drawer.HasDirective(body) then
    extra:Hide()
    return
  end
  if not force and editor.lastBody == body and currentMacro == index then
    return
  end
  editor.lastBody = body
  currentMacro = index
  extra:Show()
  local actions = drawer.Parse(body)
  hidePreviews(#actions + 1)
  local fromX = 8
  for i, action in ipairs(actions) do
    local button = acquirePreview(i)
    button.drawerAction = action
    button.drawerIndex = i
    button.Icon:SetTexture(action.icon or editor.QUESTION)
    if action.usable == false then
      button.Icon:SetVertexColor(ns.rgb(ns.COLORS.muted))
    else
      button.Icon:SetVertexColor(ns.rgb(ns.COLORS.text))
    end
    button:ClearAllPoints()
    button:SetPoint("LEFT", extra, "LEFT", fromX, 0)
    fromX = fromX + editor.ICON_SIZE + editor.ICON_GAP
    button:Show()
  end
  if #actions == 0 then
    noteLine:SetText("Drag an item, spell, or macro here to add it to the drawer")
  else
    noteLine:SetText("")
  end
  refreshReceptor()
end

local function scheduleRefresh()
  if not extra then
    return
  end
  dirtyTimer = -0.3
  extra:SetScript("OnUpdate", function(_, elapsed)
    dirtyTimer = dirtyTimer + elapsed
    if dirtyTimer > 0 then
      extra:SetScript("OnUpdate", nil)
      editor.refresh(false)
    end
  end)
end

local function buildExtra(parent)
  local frame = CreateFrame("Frame", nil, parent, "TooltipBackdropTemplate")
  frame:Hide()
  frame:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, -4)
  frame:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", 0, -4)
  frame:SetHeight(72)
  frame:EnableMouse(true)
  local note = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  note:SetJustifyH("CENTER")
  note:SetPoint("LEFT", frame, "LEFT", 16, 0)
  note:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
  noteLine = note
  receptor = CreateFrame("Button", nil, frame)
  receptor:SetAllPoints()
  receptor:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  receptorLabel = receptor:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  receptorLabel:SetPoint("CENTER", receptor, "CENTER", 0, 0)
  receptor:SetScript("OnClick", function(self, mouseButton)
    if mouseButton == "RightButton" then
      if type(ClearCursor) == "function" and not combat() then
        ClearCursor()
      end
      return
    end
    if self.command and currentMacro and not combat() then
      local body = macroBody(currentMacro)
      if body then
        if saveBody(currentMacro, body .. "\n" .. self.command) then
          if sourceBox then
            local fresh = macroBody(currentMacro)
            if fresh then
              sourceBox:SetText(fresh)
            end
          end
          if type(ClearCursor) == "function" then
            ClearCursor()
          end
          editor.refresh(true)
        end
      end
    end
  end)
  receptor:SetScript("OnReceiveDrag", function(self)
    self:GetScript("OnClick")(self, "LeftButton")
  end)
  receptor:Hide()
  frame:SetScript("OnEvent", function(_, event)
    if event == "CURSOR_CHANGED" then
      refreshReceptor()
    elseif event == "UPDATE_MACROS" then
      editor.lastBody = nil
      scheduleRefresh()
    end
  end)
  frame:RegisterEvent("CURSOR_CHANGED")
  frame:RegisterEvent("UPDATE_MACROS")
  return frame
end

local function hookMacroFrame()
  if type(MacroFrame) ~= "table" then
    return
  end
  if extra then
    return
  end
  if type(MacroFrameText) == "table" then
    sourceBox = MacroFrameText
  end
  extra = buildExtra(MacroFrame)
  if type(MacroSaveButton) == "table" and type(MacroSaveButton.HookScript) == "function" then
    MacroSaveButton:HookScript("OnClick", function()
      editor.lastBody = nil
      scheduleRefresh()
    end)
  end
  if type(DeleteMacro) == "function" and type(hooksecurefunc) == "function" then
    hooksecurefunc("DeleteMacro", function()
      editor.lastBody = nil
      scheduleRefresh()
    end)
  end
  if type(MacroFrame) == "table" and type(MacroFrame.SelectMacro) == "function" then
    hooksecurefunc(MacroFrame, "SelectMacro", function()
      editor.lastBody = nil
      scheduleRefresh()
    end)
  end
  scheduleRefresh()
end

function editor.init()
  if type(hooksecurefunc) ~= "function" then
    return
  end
  if type(MacroFrame_LoadUI) == "function" then
    hooksecurefunc("MacroFrame_LoadUI", function()
      hookMacroFrame()
    end)
  end
end
