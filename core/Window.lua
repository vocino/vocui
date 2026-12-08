local _, ns = ...
local window = {}
ns.window = window

-- The standalone options window, after the Leatrix Plus shape with a
-- VocUI voice: one movable window, areas down the left, module rows
-- on the right. A row is the module's enable checkbox, its title and
-- job, and a chevron where the module has its own screen. A module
-- screen is that module's option rows under headers, with a Back
-- button. No Blizzard Settings pages, no nesting; the game menu keeps
-- one bridge entry that opens this window.
local frame = nil
local content = nil
local current = { area = nil, mod = nil }

window.frame = nil

local WIDTH, HEIGHT = 640, 520
local NAV = 156
local CHECK_UP = "Interface\\Buttons\\UI-CheckBox-Up"
local CHECK_DOWN = "Interface\\Buttons\\UI-CheckBox-Check"
local CHECK_OFF = "Interface\\Buttons\\UI-CheckBox-Check-Disabled"

local function areas()
  if ns.settings and type(ns.settings.SECTIONS) == "table" then
    return ns.settings.SECTIONS
  end
  return {}
end

-- The areas down the left, in tree order.
function window.Areas()
  local out = {}
  for _, area in ipairs(areas()) do
    if type(area) == "table" and type(area.name) == "string" then
      out[#out + 1] = { name = area.name, job = area.job }
    end
  end
  return out
end

local function allModules()
  if ns.modules and type(ns.modules.GetAll) == "function" then
    return ns.modules.GetAll()
  end
  return {}
end

-- A module shows when it has no validity predicate or the predicate
-- passes; a failed check fails open because boot already reported it.
local function available(mod)
  if type(mod) ~= "table" then
    return false
  end
  local check = mod.IsAvailable
  if type(check) ~= "function" then
    return true
  end
  local ok, pass = pcall(check)
  if not ok then
    return true
  end
  return pass and true or false
end

function window.IsAvailable(mod)
  return available(mod)
end

local function stateOf(mod)
  if type(mod.State) == "function" then
    local ok, state = pcall(mod.State)
    if ok and type(state) == "table" then
      return state
    end
  end
  return nil
end

-- Module rows for one area: title, job, live enable state, and
-- whether the module owns an option screen.
function window.ModulesIn(areaName)
  local out = {}
  for _, mod in ipairs(allModules()) do
    if type(mod) == "table" and mod.section == areaName and available(mod) then
      local state = stateOf(mod)
      local rows = window.OptionRows(mod)
      out[#out + 1] = {
        mod = mod,
        title = mod.title or mod.name,
        job = mod.job,
        enabled = state ~= nil and state.enabled ~= false,
        hasOptions = rows ~= nil and #rows > 0,
      }
    end
  end
  return out
end

-- A module's option rows: whatever its Options builder returns, or
-- nil where the module keeps no options.
function window.OptionRows(mod)
  if type(mod) ~= "table" or type(mod.Options) ~= "function" then
    return nil
  end
  local ok, rows = pcall(mod.Options)
  if ok and type(rows) == "table" then
    return rows
  end
  return nil
end

local function changed(mod, key)
  if type(mod.RowChanged) == "function" then
    pcall(mod.RowChanged, key)
  end
end

local function acted(mod, action)
  if type(mod.OnAction) == "function" then
    pcall(mod.OnAction, action)
  end
end

local function gold(text)
  local c = ns.COLORS and ns.COLORS.gold or { 1, 0.82, 0 }
  text:SetVertexColor(c[1], c[2], c[3])
end

local function muted(text)
  local c = ns.COLORS and ns.COLORS.muted or { 0.5, 0.5, 0.5 }
  text:SetVertexColor(c[1], c[2], c[3])
end

local function wipe()
  if content == nil or type(content.rows) ~= "table" then
    return
  end
  for _, row in ipairs(content.rows) do
    if type(row.Hide) == "function" then
      row:Hide()
    end
  end
  content.rows = {}
end

local function track(row)
  content.rows[#content.rows + 1] = row
  return row
end

local function label(parent, text, size, x, y)
  local fs = parent:CreateFontString(nil, "ARTWORK", size or "GameFontNormal")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 0, y or 0)
  fs:SetText(text or "")
  return fs
end

local function tip(row, text)
  if type(GameTooltip) ~= "table" then
    return
  end
  row:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text or "")
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)
end

local function checkbox(parent, checked, x, y)
  local box = CreateFrame("CheckButton", nil, parent)
  box:SetSize(22, 22)
  box:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 0, y or 0)
  box:SetNormalTexture(CHECK_UP)
  box:SetCheckedTexture(CHECK_DOWN)
  box:SetDisabledCheckedTexture(CHECK_OFF)
  box:SetChecked(checked and true or false)
  return box
end

local function textButton(parent, text, x, y, width)
  local button = CreateFrame("Button", nil, parent)
  button:SetSize(width or 90, 22)
  button:SetPoint("TOPLEFT", parent, "TOPLEFT", x or 0, y or 0)
  local fs = button:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  fs:SetAllPoints()
  fs:SetText(text or "")
  gold(fs)
  button.label = fs
  return button
end

-- One option checkbox row: the box, the label, the tooltip. Flipping
-- writes the live state and tells the module, so a change applies at
-- once with no reload.
local function optionCheckbox(parent, mod, state, row, y)
  local box = checkbox(parent, state[row.key], 0, y)
  local name = label(parent, row.label, "GameFontNormal", 28, y - 4)
  if state.enabled == false then
    box:Disable()
    muted(name)
  end
  if type(row.tooltip) == "string" then
    tip(box, row.label .. "\n" .. row.tooltip)
  end
  box:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    state[row.key] = on
    ns.play(on and "on" or "off")
    changed(mod, row.key)
  end)
  return box, name
end

-- One module screen: Back, title and job, then the module's rows.
-- Button rows report their action; note rows are wrapped muted text.
local function showModule(mod)
  wipe()
  current.mod = mod
  local state = stateOf(mod) or {}
  local y = -56
  local back = track(textButton(content, "< Back", 0, y, 70))
  back:SetScript("OnClick", function()
    window.Show(current.area)
  end)
  y = y - 34
  track(label(content, mod.title or mod.name, "GameFontNormalLarge", 0, y))
  y = y - 22
  local job = track(label(content, mod.job or "", "GameFontHighlightSmall", 0, y))
  muted(job)
  y = y - 30
  for _, row in ipairs(window.OptionRows(mod) or {}) do
    if type(row) == "table" and row.kind == "header" and type(row.label) == "string" then
      local header = track(label(content, row.label, "GameFontNormal", 0, y - 4))
      muted(header)
      y = y - 24
    elseif type(row) == "table" and row.kind == "note" and type(row.label) == "string" then
      local note = track(label(content, row.label, "GameFontHighlightSmall", 0, y - 4))
      muted(note)
      note:SetWidth(430)
      y = y - 30
    elseif type(row) == "table" and type(row.key) == "string" then
      local box, name = optionCheckbox(content, mod, state, row, y)
      track(box)
      track(name)
      y = y - 28
    elseif type(row) == "table" and row.kind == "button" and type(row.action) == "string" then
      local button = track(textButton(content, row.label, 0, y - 2, 200))
      if type(row.tooltip) == "string" then
        tip(button, row.tooltip)
      end
      if state.enabled == false then
        button:Disable()
      end
      local action = row.action
      button:SetScript("OnClick", function()
        acted(mod, action)
      end)
      y = y - 30
    end
  end
end

function window.ShowModule(mod)
  if frame == nil or type(mod) ~= "table" then
    return
  end
  showModule(mod)
end

-- The live content rows, for the headless suite. An area screen
-- holds the area title and job, then per module the box, the title,
-- the detail, and the chevron where the module owns a screen. A
-- module screen holds Back, title, and job, then one control per row
-- in row order.
function window.Rows()
  if content == nil or type(content.rows) ~= "table" then
    return {}
  end
  return content.rows
end

-- One area screen: the area name and job, then one row per module.
-- The row is the enable checkbox, the title and job, and a chevron
-- where the module owns an option screen.
local function show(areaName)
  wipe()
  current.area = areaName
  current.mod = nil
  local area = nil
  for _, entry in ipairs(areas()) do
    if type(entry) == "table" and entry.name == areaName then
      area = entry
    end
  end
  local y = -56
  track(label(content, areaName or "", "GameFontNormalLarge", 0, y))
  y = y - 22
  local job = track(label(content, (area and area.job) or "", "GameFontHighlightSmall", 0, y))
  muted(job)
  y = y - 34
  local found = window.ModulesIn(areaName)
  if #found == 0 then
    local note = track(label(content, "Nothing here yet", "GameFontHighlightSmall", 0, y - 4))
    muted(note)
    return
  end
  for _, entry in ipairs(found) do
    local mod = entry.mod
    local box = checkbox(content, entry.enabled, 0, y)
    track(box)
    local state = stateOf(mod)
    box:SetScript("OnClick", function(self)
      if state == nil then
        return
      end
      local on = self:GetChecked() and true or false
      state.enabled = on
      ns.play(on and "on" or "off")
      changed(mod, "enabled")
      show(current.area)
    end)
    local title = track(label(content, entry.title, "GameFontNormal", 30, y - 4))
    if not entry.enabled then
      muted(title)
    end
    local detail = track(label(content, entry.job or "", "GameFontHighlightSmall", 30, y - 22))
    muted(detail)
    if entry.hasOptions then
      local go = track(textButton(content, ">", 400, y - 4, 30))
      go:SetScript("OnClick", function()
        showModule(mod)
      end)
    end
    y = y - 48
  end
end

function window.Show(areaName)
  if frame == nil then
    return
  end
  local first = areas()[1]
  show(areaName or (type(first) == "table" and first.name) or current.area)
end

local function nav()
  for i, area in ipairs(areas()) do
    if type(area) == "table" and type(area.name) == "string" then
      local name = area.name
      local button = CreateFrame("Button", nil, frame)
      button:SetSize(NAV - 16, 22)
      button:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -64 - (i - 1) * 26)
      local fs = button:CreateFontString(nil, "ARTWORK", "GameFontNormal")
      fs:SetAllPoints()
      fs:SetJustifyH("LEFT")
      fs:SetText(name)
      button.label = fs
      button:SetScript("OnClick", function()
        window.Show(name)
        for _, other in ipairs(frame.nav or {}) do
          if other.label ~= nil then
            muted(other.label)
          end
        end
        gold(fs)
      end)
      frame.nav[#frame.nav + 1] = button
      if i == 1 then
        gold(fs)
      else
        muted(fs)
      end
    end
  end
end

local function build()
  local parent = (type(UIParent) == "table") and UIParent or nil
  frame = CreateFrame("Frame", "VocUIOptions", parent, "TooltipBackdropTemplate")
  frame:SetSize(WIDTH, HEIGHT)
  frame:SetPoint("CENTER")
  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetClampedToScreen(true)
  frame.nav = {}
  content = CreateFrame("Frame", nil, frame)
  content:SetPoint("TOPLEFT", frame, "TOPLEFT", NAV, 0)
  content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 44)
  content.rows = {}
  window.frame = frame
  local title = label(frame, "VocUI", "GameFontNormalLarge", 16, -16)
  gold(title)
  nav()
  local close = textButton(frame, "Close", WIDTH - 106, -(HEIGHT - 32), 90)
  close:ClearAllPoints()
  close:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 12)
  close:SetScript("OnClick", function()
    window.Toggle()
  end)
  if type(UISpecialFrames) == "table" then
    UISpecialFrames[#UISpecialFrames + 1] = "VocUIOptions"
  end
  frame:Hide()
end

-- The window toggle: /vui, the compartment, and the bridge button
-- all come here. Builds once, shows or hides, plays the open or
-- close sound. False with no frame API, never an error.
function window.Toggle()
  if type(CreateFrame) ~= "function" then
    return false
  end
  if frame == nil then
    local ok = pcall(build)
    if not ok or frame == nil then
      return false
    end
  end
  if frame:IsShown() then
    frame:Hide()
    ns.play("close")
    return false
  end
  window.Show(current.area)
  frame:Show()
  ns.play("open")
  return true
end
