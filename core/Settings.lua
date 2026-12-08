local _, ns = ...
local settings = {}
ns.settings = settings

-- The bridge into the game menu (Settings > AddOns > VocUI): the one
-- native category for the package, holding a single button that opens
-- the standalone options window. All real options live in that window
-- (core/Window.lua); nothing nests here, so the tree can never tangle.
local category

-- A section header is the one plain-text element the vertical layout
-- offers. Guarded: the panel is complete without it.
function settings.AddNote(page, text)
  if type(page) ~= "table" then
    return
  end
  if type(CreateSettingsListSectionHeaderInitializer) ~= "function" then
    return
  end
  if not (SettingsPanel and type(SettingsPanel.GetLayout) == "function") then
    return
  end
  pcall(function()
    -- GetLayout takes the category in Blizzard's own code
    -- (Blizzard_SettingsPanel.lua); the stub signature is short an argument.
    ---@diagnostic disable-next-line: redundant-parameter
    local layout = SettingsPanel:GetLayout(page)
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
  end)
end

local function note(text)
  settings.AddNote(category, text)
end

-- The option areas, framed on the native subgroups: the window's left
-- column walks this list in order, one screen per area.
settings.SECTIONS = {
  { name = "Interface", job = "Chrome, panels, and readout placement" },
  { name = "Action Bars", job = "Bars, buttons, and cooldown views" },
  { name = "Combat", job = "Fighting rules: what acts, what waits, what reports" },
  { name = "Social", job = "Chat, guild, and group manners" },
  { name = "Nameplates", job = "Nameplate readout and clutter" },
}

-- One action button row for what no value row can express: the bridge
-- builds Blizzard's own button control through the native factory, so
-- the control vocabulary still lives here exactly once
-- (Principles #11). The press reports through the callback with the
-- action. Returns the initializer, or nil.
function settings.BuildButton(page, row, onAction)
  if type(page) ~= "table" or type(row) ~= "table" then
    return nil
  end
  if type(row.label) ~= "string" or type(row.action) ~= "string" then
    return nil
  end
  if type(CreateSettingsButtonInitializer) ~= "function" then
    return nil
  end
  if not (SettingsPanel and type(SettingsPanel.GetLayout) == "function") then
    return nil
  end
  local buttonText = row.label
  if type(row.button) == "string" then
    buttonText = row.button
  end
  local ok, initializer = pcall(CreateSettingsButtonInitializer, row.label, buttonText, function()
    if type(onAction) == "function" then
      return onAction(row.action)
    end
    return false
  end, row.tooltip or "", true)
  if not ok or initializer == nil then
    return nil
  end
  pcall(function()
    -- GetLayout takes the category in Blizzard's own code
    -- (Blizzard_SettingsPanel.lua); the stub signature is short an argument.
    ---@diagnostic disable-next-line: redundant-parameter
    local layout = SettingsPanel:GetLayout(page)
    layout:AddInitializer(initializer)
  end)
  return initializer
end

function settings.Init()
  if category ~= nil then
    return
  end
  if type(Settings) ~= "table" then
    return
  end
  if type(Settings.RegisterVerticalLayoutCategory) ~= "function" then
    return
  end
  category = Settings.RegisterVerticalLayoutCategory("VocUI")
  Settings.RegisterAddOnCategory(category)
  note("VocUI options open in their own window")
  settings.BuildButton(category, {
    label = "Open options",
    button = "Open",
    tooltip = "Open the VocUI options window",
    action = "open",
  }, function()
    if ns.window and type(ns.window.Toggle) == "function" then
      return ns.window.Toggle()
    end
    return false
  end)
  note("Or on the slash line: /vui")
end

function settings.Open()
  local ok = category ~= nil and pcall(function()
    Settings.OpenToCategory(category:GetID())
  end)
  if not ok then
    ns.say("open Settings > AddOns > VocUI")
  end
end
