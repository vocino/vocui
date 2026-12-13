local _, ns = ...
local settings = {}
ns.settings = settings

-- The one native Settings category for the whole package (Settings >
-- AddOns > VocUI). Modules gather on themed section pages beneath it
-- (VocUI > Action Bars): one page per descriptor section, one master
-- toggle per module on its page (wiki/Principles.md #24). The core
-- owns the parent category and the section pages; modules own their
-- toggle label, their job line, and their RowChanged. No areas, no
-- nesting: the tree stays two levels deep. Pages hold headers,
-- controls, and read-only status rows on the native row template;
-- the full status list also lives on the slash line (`/vui guests`),
-- and free-text options, if a module ever has them, stay there too.
-- The compartment hover and `/vui help` teach the slash line.
local category

-- A section header is the one plain-text element the vertical layout
-- offers. Guarded: the panel is complete without it. The core calls
-- this on each section page so a page leads with what each module
-- does. The tooltip is optional and renders through the engine.
function settings.AddNote(page, text, tooltip)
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
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text, tooltip))
  end)
end

-- One read-only status row on the given page: VocUI's sized row
-- template (core/StatusRow.xml) with name-only data and no control
-- attached, so status lists read as quiet body text instead of
-- stacked headers. The template inherits Blizzard's own
-- SettingsListElementTemplate unchanged and adds the control-row
-- size only (the bare template carries no <Size>, so its frames get
-- a zero extent and never paint). The engine still owns the font,
-- the size, the hover, and the tooltip; the core passes plain
-- strings. Guarded: without the factory the page stays headers and
-- controls, and the slash line owns the list.
function settings.AddStatus(page, text, tooltip)
  if type(page) ~= "table" then
    return
  end
  if type(text) ~= "string" then
    return
  end
  if type(Settings) ~= "table" or type(Settings.CreateElementInitializer) ~= "function" then
    return
  end
  if not (SettingsPanel and type(SettingsPanel.GetLayout) == "function") then
    return
  end
  pcall(function()
    local initializer = Settings.CreateElementInitializer("VocUIStatusRowTemplate", {
      name = text,
      tooltip = tooltip,
    })
    if initializer ~= nil then
      -- GetLayout takes the category in Blizzard's own code
      -- (Blizzard_SettingsPanel.lua); the stub signature is short an argument.
      ---@diagnostic disable-next-line: redundant-parameter
      local layout = SettingsPanel:GetLayout(page)
      layout:AddInitializer(initializer)
    end
  end)
end

local function note(text)
  settings.AddNote(category, text)
end

-- One subcategory page under the given parent, or nil when the
-- client cannot build one. Never errors; a missing API is never
-- the package breaking.
local function subcategory(parent, title)
  if type(Settings) ~= "table" then
    return nil
  end
  if type(Settings.RegisterVerticalLayoutSubcategory) ~= "function" then
    return nil
  end
  local ok, page = pcall(Settings.RegisterVerticalLayoutSubcategory, parent, title)
  if ok and type(page) == "table" then
    return page
  end
  return nil
end

-- A dropdown's options function from declarative choices data
-- ({{ value, label, tooltip }}), so modules declare data and the core
-- owns the one container builder (Principles #11).
function settings.DropdownOptions(choices)
  return function()
    if type(Settings) ~= "table" or type(Settings.CreateControlTextContainer) ~= "function" then
      return {}
    end
    local container = Settings.CreateControlTextContainer()
    for _, choice in ipairs(choices or {}) do
      if type(choice) == "table" then
        container:Add(choice.value, choice.label, choice.tooltip or "")
      end
    end
    return container:GetData()
  end
end

-- One row's native control for the value the row wants (wiki/Craft.md,
-- "Settings panels"): a checkbox for a yes-or-no, a slider with
-- min/max/step for a number in a range, a dropdown for one choice
-- among named choices. Dropdown rows carry their options function, or
-- declare choices data the core turns into one. Anything else falls
-- back to a checkbox. A row whose factory is missing builds nothing,
-- never an error. Returns the initializer, or nil.
-- One action button row for what no value row can express: an
-- explicit action (refresh now, survey bags). Modules declare
-- ({ kind = "button", label, button, tooltip, action }) and the core
-- builds Blizzard's own button control through the native factory,
-- so the control vocabulary still lives here exactly once
-- (Principles #11). The press reports through the same change
-- callback with the action; nothing is stored, so buttons hold no
-- setting and register none. Returns the initializer, or nil.
function settings.BuildButton(page, row, onAction, parentInit, isEnabled)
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
      onAction(row.action)
    end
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
  if parentInit and type(initializer.SetParentInitializer) == "function" and type(isEnabled) == "function" then
    -- Disabled, never hidden, while the module is off.
    pcall(initializer.SetParentInitializer, initializer, parentInit, isEnabled)
  end
  return initializer
end

local function buildInitializer(page, setting, row)
  if type(Settings) ~= "table" then
    return nil
  end
  if row.kind == "slider" then
    local step = row.step
    if type(step) ~= "number" then
      step = nil
    end
    if
      type(row.min) == "number"
      and type(row.max) == "number"
      and type(Settings.CreateSlider) == "function"
      and type(Settings.CreateSliderOptions) == "function"
    then
      return Settings.CreateSlider(page, setting, Settings.CreateSliderOptions(row.min, row.max, step), row.tooltip)
    end
    return nil
  end
  if row.kind == "dropdown" then
    local options = row.options
    if type(options) ~= "function" and type(row.choices) == "table" then
      options = settings.DropdownOptions(row.choices)
    end
    if type(options) == "function" and type(Settings.CreateDropdown) == "function" then
      return Settings.CreateDropdown(page, setting, options, row.tooltip)
    end
    return nil
  end
  if type(Settings.CreateCheckbox) == "function" then
    return Settings.CreateCheckbox(page, setting, row.tooltip)
  end
  return nil
end

-- Declarative option rows, rendered through the native Settings
-- controls (Principles #14: settings are data, never hand-built frames
-- per option). The core registers each row, wires the value-changed
-- callback so a change applies at once with no reload, and gates
-- child rows on the enable toggle (disabled, never hidden). A row
-- may name a sibling `parent` key to chain under that row instead
-- (child rows indent under their own control, Craft "Settings
-- panels"); the rest chain to the master toggle. Today
-- the only rows built are master toggles; the row kinds stay ready
-- for a play-time adjustment that earns its place. Header rows
-- ({ kind = "header", label }) are plain section labels and register
-- nothing. Button rows ({ kind = "button", label, button, tooltip,
-- action }) build Blizzard's own button control and report the press
-- through the same change callback with the action. Returns how many
-- control rows were built.
function settings.BuildPage(page, tag, state, defaults, rows, isEnabled, onChange)
  if type(page) ~= "table" then
    return 0
  end
  if type(state) ~= "table" or type(defaults) ~= "table" then
    return 0
  end
  if type(rows) ~= "table" then
    return 0
  end
  local built = 0
  local parentInit = nil
  local byKey = {}
  for _, row in ipairs(rows) do
    if type(row) == "table" and row.kind == "button" then
      local parent = parentInit
      if type(row.parent) == "string" and byKey[row.parent] then
        parent = byKey[row.parent]
      end
      if settings.BuildButton(page, row, onChange, parent, isEnabled) then
        built = built + 1
      end
    elseif type(row) == "table" and row.kind == "header" and type(row.label) == "string" then
      settings.AddNote(page, row.label, row.tooltip)
    elseif type(row) == "table" and type(row.key) == "string" then
      -- Guarded like every other factory in this file: without the
      -- registration API the row builds nothing, never an error.
      if type(Settings) == "table" and type(Settings.RegisterAddOnSetting) == "function" then
        local setting = Settings.RegisterAddOnSetting(
          page,
          tag .. row.key,
          row.key,
          state,
          type(defaults[row.key]),
          row.label,
          defaults[row.key]
        )
        local initializer = buildInitializer(page, setting, row)
        if setting and type(setting.SetValueChangedCallback) == "function" and type(onChange) == "function" then
          local key = row.key
          setting:SetValueChangedCallback(function()
            onChange(key)
          end)
        end
        if initializer then
          byKey[row.key] = initializer
        end
        if row.key == "enabled" then
          parentInit = initializer
        elseif
          initializer
          and type(initializer.SetParentInitializer) == "function"
          and type(isEnabled) == "function"
        then
          -- Disabled, never hidden, while the parent is off. A row
          -- naming a sibling `parent` chains to that row (child rows
          -- indent under it); the rest chain to the master toggle.
          local parent = parentInit
          if type(row.parent) == "string" and byKey[row.parent] then
            parent = byKey[row.parent]
          end
          if parent then
            pcall(initializer.SetParentInitializer, initializer, parent, isEnabled)
          end
        end
        if initializer then
          built = built + 1
        end
      end
    end
  end
  return built
end

-- The display label for a module's master toggle: the registry
-- holds descriptors, so this reads the descriptor's own toggle
-- ("Auto Consumables"), or a plain Enable fallback so a module that
-- forgot its label still reads sensibly.
local function toggleLabel(mod)
  if type(mod) == "table" then
    if type(mod.toggle) == "string" and mod.toggle ~= "" then
      return mod.toggle
    end
    if type(mod.title) == "string" and mod.title ~= "" then
      -- Sentence case only: lower a first letter a lowercase second
      -- letter proves is sentence case, so acronym-led titles
      -- ("XP Bar") keep their capitals.
      local title = mod.title
      if title:sub(2, 2):match("%l") then
        title = title:sub(1, 1):lower() .. title:sub(2)
      end
      return "Enable " .. title
    end
  end
  return "Enable module"
end

-- One module's master toggle on its section page: the job line plus
-- one checkbox, applied live through the core store. The tag derives
-- from the descriptor name so toggles cannot collide. Returns 1 when
-- the toggle was built, else 0.
local function buildModuleToggle(page, mod)
  if type(mod) ~= "table" then
    return 0
  end
  if type(mod.opts) ~= "function" or type(mod.defaults) ~= "table" then
    return 0
  end
  local state = mod.opts()
  if type(state) ~= "table" then
    return 0
  end
  local label = toggleLabel(mod)
  ns.settings.AddNote(page, mod.job or label)
  -- The tooltip teaches what turning off means, in the module's own
  -- words when the descriptor carries an `off` line; it never repeats
  -- the label (Craft, "Settings panels"). The fallback stays
  -- label-free so a descriptor that forgets still reads sensibly.
  local tip = "The module stops; everything stays installed"
  if type(mod.off) == "string" and mod.off ~= "" then
    tip = mod.off
  end
  local rows = {
    {
      key = "enabled",
      kind = "checkbox",
      label = label,
      tooltip = tip,
    },
  }
  -- A descriptor may declare rows() beneath the master toggle for
  -- the rare module whose job is per-element choice (Conceal): the
  -- core still builds every row through BuildPage, and the enabled
  -- row built first gates the rest. A broken rows() builds the
  -- toggle alone, never a broken page.
  if type(mod.rows) == "function" then
    local ok, extra = pcall(mod.rows)
    if ok and type(extra) == "table" then
      for _, row in ipairs(extra) do
        rows[#rows + 1] = row
      end
    end
  end
  return ns.settings.BuildPage(page, "VocUI_" .. tostring(mod.name) .. "_", state, mod.defaults, rows, function()
    return state.enabled
  end, function(key)
    if type(mod.RowChanged) == "function" then
      mod.RowChanged(key)
    end
  end)
end

-- One section page: every wanted module's master toggle, in
-- registration order. One broken module reports and the rest of the
-- page still builds. Returns how many toggles were built.
local function buildSection(page, mods)
  local built = 0
  for _, mod in ipairs(mods or {}) do
    local ok, count = pcall(buildModuleToggle, page, mod)
    if ok then
      built = built + (count or 0)
    else
      ns.say((mod and mod.name or "module") .. " settings failed to load: " .. tostring(count))
    end
  end
  return built
end

-- A module that cannot work here gets no page: unavailable is a
-- designed state, hidden rather than shown broken (Principles #12,
-- Craft #4). Mirrors modules.InitAll, which skips the same modules; a
-- broken check fails open here because InitAll already reported it.
local function panelWanted(mod)
  if type(mod) ~= "table" then
    return false
  end
  local check = mod.IsAvailable
  if type(check) ~= "function" and type(mod.descriptor) == "table" then
    check = mod.descriptor.IsAvailable
  end
  if type(check) ~= "function" then
    return true
  end
  local ok, available = pcall(check)
  if not ok then
    return true
  end
  return available and true or false
end

-- Soft integrations on the root page: one header naming the group,
-- then one read-only status row per known guest, so the tree answers
-- what VocUI sees beside itself with headers and rows instead of
-- stacked bare headers. Active means loaded this session and read by
-- a module; anything else names its state instead of pretending.
-- Without the element factory the block stays off entirely and the
-- slash line (`/vui guests`) owns the list alone.
local function buildIntegrations()
  if type(Settings) ~= "table" or type(Settings.CreateElementInitializer) ~= "function" then
    return
  end
  if type(ns.guests) ~= "table" then
    return
  end
  if type(ns.guests.Status) ~= "function" or type(ns.guests.Line) ~= "function" then
    return
  end
  if type(ns.guests.Detail) ~= "function" then
    return
  end
  if type(ns.guests.KNOWN) ~= "table" then
    return
  end
  settings.AddNote(category, "Integrations", "Other addons VocUI reads when they are loaded; none required")
  for _, name in ipairs(ns.guests.KNOWN) do
    local ok, line = pcall(ns.guests.Line, name)
    local okd, detail = pcall(ns.guests.Detail, name)
    if ok and type(line) == "string" then
      local tip = nil
      if okd and type(detail) == "string" then
        tip = detail
      end
      settings.AddStatus(category, line, tip)
    end
  end
end

local function allModules()
  if ns.modules and type(ns.modules.GetAll) == "function" then
    return ns.modules.GetAll()
  end
  return {}
end

-- Modules in registration order, grouped by section. A module
-- with no section gets its own page named for it, so the tree
-- never drops a module that forgot its section. Unavailable modules
-- are filtered here, so a section with nothing available builds no
-- page at all.
local function sections()
  local groups, order = {}, {}
  for _, mod in ipairs(allModules()) do
    if panelWanted(mod) then
      local name = nil
      if type(mod) == "table" and type(mod.section) == "string" then
        name = mod.section
      end
      if type(name) ~= "string" or name == "" then
        name = mod.title or mod.name
      end
      if groups[name] == nil then
        groups[name] = {}
        order[#order + 1] = name
      end
      groups[name][#groups[name] + 1] = mod
    end
  end
  return order, groups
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
  if type(ns.db) ~= "table" then
    return
  end
  category = Settings.RegisterVerticalLayoutCategory("VocUI")
  Settings.RegisterAddOnCategory(category)
  local order, groups = sections()
  local built = 0
  for _, name in ipairs(order) do
    -- When the subcategory API is missing the section builds on the
    -- parent category instead, so the panel is never broken.
    built = built + buildSection(subcategory(category, name) or category, groups[name])
  end
  if built == 0 then
    note("No modules installed yet: modules add their toggles here")
  end
  buildIntegrations()
  if built ~= 0 then
    settings.AddStatus(category, "More on the slash line: /vui help")
  end
end

function settings.Open()
  local ok = category ~= nil and pcall(function()
    Settings.OpenToCategory(category:GetID())
  end)
  if not ok then
    ns.say("open Settings > AddOns > VocUI")
  end
end
