-- Headless tests for VocUI. No game client needed.
-- Run from the repo root:  lua tests/run.lua

local mock = dofile("tests/mock.lua")
mock.install()

local pass, fail = 0, 0
local function check(name, cond)
  if cond then
    pass = pass + 1
  else
    fail = fail + 1
    print("FAIL " .. name)
  end
end

local CORE = {
  "core/Palette.lua",
  "core/Chat.lua",
  "core/Sounds.lua",
  "core/Config.lua",
  "core/Guests.lua",
  "core/Inventory.lua",
  "core/Modules.lua",
  "core/Settings.lua",
  "core/Slash.lua",
  "core/Main.lua",
}

-- Loads the whole core into one namespace, in toc order, as the client does.
local function loadCore()
  local ns = {}
  for _, file in ipairs(CORE) do
    assert(loadfile(file))("VocUI", ns)
  end
  return ns
end

-- Runs fn with print captured; print is restored even when fn errors.
local function capturePrint(fn)
  local lines = {}
  local realPrint = print
  print = function(s)
    lines[#lines + 1] = s
  end
  local ok, err = pcall(fn)
  print = realPrint
  assert(ok, err)
  return lines
end

-- palette.lua: every color has a name; rgb() spreads a token
do
  local ns = loadCore()
  local c = ns.COLORS
  check(
    "palette tokens present",
    c.gold[1] == 1 and c.gold[2] == 0.82 and c.gold[3] == 0 and c.text and c.muted and c.red and c.green
  )
  local r, g, b, a = ns.rgb(c.gold, 0.5)
  check("rgb spreads a token with alpha", r == 1 and g == 0.82 and b == 0 and a == 0.5)
  r, g, b, a = ns.rgb(c.text)
  check("rgb without alpha", r == 1 and g == 1 and b == 1 and a == nil)
end

-- Chat.lua: the chat voice (colored prefix, no trailing period)
do
  local ns = loadCore()
  check("chat prefix color", ns.PREFIX_COLOR == "ff66ccff")
  local said = capturePrint(function()
    ns.say("hello")
  end)
  check("say prefixes the package name", said[1] == "|c" .. ns.PREFIX_COLOR .. "VocUI|r: hello")
end

-- Sounds.lua: SOUNDKIT names first, numeric fallback, silent without an API
do
  local ns = loadCore()
  local played = {}
  _G.PlaySound = function(id)
    played[#played + 1] = id
  end
  _G.SOUNDKIT = nil
  ns.play("open")
  ns.play("off")
  _G.SOUNDKIT = { IG_MAINMENU_OPEN = 1850 }
  ns.play("open")
  ns.play("bogus")
  check("sound fallback then SOUNDKIT name", table.concat(played, ",") == "850,857,1850")
  _G.PlaySound = nil
  ns.play("open") -- no sound API: silent, never an error
  check("no sound API is silent", #played == 3)
  _G.SOUNDKIT = nil
  check("unknown kind never errors", pcall(ns.play, "bogus") == true)
end

-- Sounds.lua: numeric IDs play through the same helper route
do
  local ns = loadCore()
  check("playID helper exists", type(ns.playID) == "function")
  if type(ns.playID) == "function" then
    local sounded = {}
    _G.PlaySound = function(id)
      sounded[#sounded + 1] = id
    end
    _G.SOUNDKIT = nil
    ns.playID(878)
    ns.playID("0")
    ns.playID("bogus")
    ns.playID(nil)
    check("playID plays numeric ids only", #sounded == 1 and sounded[1] == 878)
    _G.PlaySound = nil
    check("playID without an API is silent", pcall(ns.playID, 878) == true)
    _G.SOUNDKIT = nil
  end
end

-- Config.lua: per-module sections, defaults fill once, Set broadcasts
do
  local ns = loadCore()
  local live = ns.config.Section("demo", { enabled = true, label = "x", list = { 1 } })
  check("section fills defaults", live.enabled == true and live.label == "x")
  check("section returns the live table", live == ns.db.demo)
  live.list[2] = 2
  ns.db = {} -- a new install binds a new table; defaults copy in, never alias
  local installed = ns.config.Section("demo", { enabled = true, label = "x", list = { 1 } })
  check("table defaults are not shared", installed.list[2] == nil and #installed.list == 1)
  check("get reads live values", ns.config.Get("demo", "label") == "x")
  ns.db.demo.label = nil
  check("get falls back to the default", ns.config.Get("demo", "label") == "x")
  check("get misses outside defaults", ns.config.Get("demo", "nope") == nil and ns.config.Get("ghost", "nope") == nil)
  local defaultList = ns.config.Default("demo", "list")
  check("default returns a copy", type(defaultList) == "table" and defaultList ~= live.list)
  local events = {}
  ns.config.Subscribe(function(section, key, value)
    events[#events + 1] = section .. "." .. key .. "=" .. tostring(value)
  end)
  ns.config.Subscribe(function()
    error("broken listener")
  end)
  ns.config.Subscribe(nil) -- ignored, never an error
  ns.config.Set("demo", "enabled", false)
  check("set writes the live table", ns.db.demo.enabled == false)
  check("set broadcasts to subscribers", events[1] == "demo.enabled=false")
  check("a broken subscriber never breaks the setter", #events == 1)
end

-- Config.lua: Init fills declared sections on the rebound table
do
  local ns = loadCore()
  ns.config.Section("demo", { enabled = true })
  ns.db = { unknown = 1 }
  ns.config.Init()
  check("init fills declared sections", ns.db.demo.enabled == true)
  check("init leaves unknown keys alone", ns.db.unknown == 1)
end

-- Modules.lua: descriptors register, breakage stays contained
do
  local ns = loadCore()
  local said = {}
  ns.say = function(msg)
    said[#said + 1] = msg
  end
  local order = {}
  check(
    "register rejects junk",
    ns.modules.Register(nil) == false
      and ns.modules.Register({}) == false
      and ns.modules.Register({ name = "bad" }) == false
  )
  ns.modules.Register({
    name = "good",
    job = "first",
    init = function()
      order[#order + 1] = "good"
    end,
  })
  ns.modules.Register({
    name = "broken",
    job = "second",
    init = function()
      error("boom")
    end,
  })
  ns.modules.Register({
    name = "third",
    job = "third",
    init = function()
      order[#order + 1] = "third"
    end,
  })
  ns.modules.Register({
    name = "hidden",
    job = "never here",
    -- gated at load: this situation never applies, so it stays hidden
    IsAvailable = function()
      return false
    end,
    init = function()
      order[#order + 1] = "hidden"
    end,
  })
  ns.modules.Register({
    name = "checker",
    job = "faulty check",
    IsAvailable = function()
      error("no api")
    end,
    init = function()
      order[#order + 1] = "checker"
    end,
  })
  ns.modules.InitAll()
  check("every available module initializes", order[1] == "good" and order[2] == "third" and #order == 2)
  check("unavailable modules stay hidden", order[3] == nil)
  check("problems and breakage are reported", #said == 5)
  local periods = false
  for _, line in ipairs(said) do
    if line:sub(-1) == "." then
      periods = true
    end
  end
  check("chat lines never end in a period", not periods)
  local a, b = ns.modules.GetAll(), ns.modules.GetAll()
  check("GetAll returns a fresh list", a ~= b and #a == 5)
end

-- Settings.lua: one native category; sections gather master toggles
do
  local categories, openedID, headers, pages, toggles = {}, nil, {}, {}, {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(n)
      local cat = {
        name = n,
        GetID = function()
          return 7
        end,
      }
      categories[#categories + 1] = cat
      return cat
    end,
    RegisterAddOnCategory = function() end,
    RegisterVerticalLayoutSubcategory = function(parent, n)
      local page = { name = n, parent = parent }
      pages[#pages + 1] = page
      return page
    end,
    RegisterAddOnSetting = function(page, variable, key, tbl, vtype, label, default)
      local s = { page = page, key = key, vtype = vtype, label = label }
      s.SetValueChangedCallback = function(_, fn)
        s.callback = fn
      end
      return s
    end,
    CreateCheckbox = function(_, setting, tooltip)
      toggles[#toggles + 1] = { label = setting.label, tip = tooltip }
      return {}
    end,
    OpenToCategory = function(id)
      openedID = id
    end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return {
        AddInitializer = function(_, init)
          headers[#headers + 1] = init
        end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end

  local ns = loadCore()
  ns.db = {}
  local function demoOpts(name)
    return function()
      return ns.config.Section("modules." .. name, { enabled = true })
    end
  end
  ns.modules.Register({
    name = "demo",
    title = "Demo",
    toggle = "Demo Toggle",
    job = "demo job",
    section = "Action Bars",
    init = function() end,
    opts = demoOpts("demo"),
    defaults = { enabled = true },
    RowChanged = function() end,
  })
  ns.modules.Register({
    name = "oops",
    title = "Oops",
    toggle = "Oops Toggle",
    job = "broken job",
    section = "Action Bars",
    init = function() end,
    opts = function()
      error("opts boom")
    end,
    defaults = { enabled = true },
    RowChanged = function() end,
  })
  local said = {}
  ns.say = function(msg)
    said[#said + 1] = msg
  end
  ns.settings.Init()
  check("one category for the package", #categories == 1 and categories[1].name == "VocUI")
  check(
    "one section page for the shared section",
    #pages == 1 and pages[1].name == "Action Bars" and pages[1].parent == categories[1]
  )
  check("section holds the working master toggle", #toggles == 1 and toggles[1].label == "Demo Toggle")
  check("a broken toggle never breaks the section", #said == 1 and said[1]:find("oops", 1, true) ~= nil)
  check("job note leads and nothing else follows", #headers == 1 and headers[1] == "demo job")
  ns.settings.Open()
  check("open goes to the category", openedID == 7)
  ns.settings.Init()
  check("init builds the category once", #categories == 1)
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end

-- Settings.lua: no modules yet, so the panel says where pages go
do
  local headers = {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(n)
      return {
        name = n,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return {
        AddInitializer = function(_, init)
          headers[#headers + 1] = init
        end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end
  local ns = loadCore()
  ns.db = {}
  ns.settings.Init()
  check(
    "empty panel names the module contract",
    headers[1] == "No modules installed yet: modules add their toggles here"
  )
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end

-- Guests.lua: known soft integrations, loaded vs loaded-and-used
do
  local ns = loadCore()
  local names = {}
  for _, name in ipairs(ns.guests.KNOWN) do
    names[#names + 1] = name
  end
  check(
    "known guests are the audited suite",
    table.concat(names, ",") == "!KalielsTracker,Auctionator,Baganator,Journalator,Syndicator"
  )
  check("no addon API reads as not loaded", ns.guests.Status("Syndicator") == "not loaded")
  check("inactive without the addon API", ns.guests.IsActive("Syndicator") == false)
  check(
    "marking junk names never errors",
    pcall(ns.guests.MarkUsed, nil) and pcall(ns.guests.MarkUsed, 42) and pcall(ns.guests.MarkUsed, "")
  )
  _G.C_AddOns = {
    IsAddOnLoaded = function(name)
      return name == "Syndicator"
    end,
  }
  check("a loaded guest is not Active until used", ns.guests.Status("Syndicator") == "loaded, not used")
  check(
    "detail names the loaded-but-unused state",
    ns.guests.Detail("Syndicator") == "Loaded, but no VocUI module reads it"
  )
  ns.guests.MarkUsed("Syndicator")
  check("a loaded and used guest is Active", ns.guests.IsActive("Syndicator") == true)
  check("a loaded and used guest reads Active", ns.guests.Status("Syndicator") == "Active")
  check("line names the guest and its status", ns.guests.Line("Syndicator") == "Syndicator: Active")
  check(
    "detail names the active state",
    ns.guests.Detail("Syndicator") == "Loaded and read by a VocUI module this session"
  )
  ns.guests.MarkUsed("Baganator")
  check("a used guest that is not loaded stays not loaded", ns.guests.Status("Baganator") == "not loaded")
  check("detail names the unloaded state", ns.guests.Detail("Journalator") == "Not loaded this session")
  _G.C_AddOns = nil
end

-- Guests.lua report: the slash line owns the status list, so settings
-- pages hold headers and controls only and never stack bare headers
do
  local ns = loadCore()
  _G.C_AddOns = {
    IsAddOnLoaded = function(name)
      return name == "Syndicator"
    end,
  }
  ns.guests.MarkUsed("Syndicator")
  local printed = capturePrint(function()
    ns.guests.report()
  end)
  check(
    "report says integrations once, then every guest",
    #printed == 1 + #ns.guests.KNOWN and printed[1]:find("integrations", 1, true) ~= nil
  )
  check(
    "report lists every guest with live status",
    printed[2] == "  !KalielsTracker: not loaded"
      and printed[3] == "  Auctionator: not loaded"
      and printed[4] == "  Baganator: not loaded"
      and printed[5] == "  Journalator: not loaded"
      and printed[6] == "  Syndicator: Active"
  )
  _G.C_AddOns = nil
end

-- Settings.lua Init: the root status page is one header plus quiet rows
do
  local headers, rows = {}, {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(n)
      return {
        name = n,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
    RegisterAddOnSetting = function(page, variable, key, tbl, vtype, label, default)
      local s = { page = page, key = key, vtype = vtype, label = label }
      s.SetValueChangedCallback = function(_, fn)
        s.callback = fn
      end
      return s
    end,
    CreateCheckbox = function()
      return {}
    end,
    CreateElementInitializer = function(template, data)
      rows[#rows + 1] = { template = template, name = data.name, tooltip = data.tooltip }
      return rows[#rows]
    end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return {
        AddInitializer = function(_, init) end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text, tooltip)
    headers[#headers + 1] = { text = text, tooltip = tooltip }
    return text
  end
  _G.C_AddOns = {
    IsAddOnLoaded = function(name)
      return name == "Syndicator"
    end,
  }
  local ns = loadCore()
  ns.db = {}
  ns.modules.Register({
    name = "demo",
    title = "Demo",
    toggle = "Demo Toggle",
    job = "demo job",
    section = "Action Bars",
    init = function() end,
    opts = function()
      return ns.config.Section("modules.demo", { enabled = true })
    end,
    defaults = { enabled = true },
    RowChanged = function() end,
  })
  ns.guests.MarkUsed("Syndicator")
  ns.settings.Init()
  check(
    "root leads with the job, then the integrations header",
    #headers == 2 and headers[1].text == "demo job" and headers[2].text == "Integrations"
  )
  check("integrations header teaches the policy", headers[2].tooltip ~= nil)
  check(
    "guest states read as quiet rows on the sized status template",
    #rows == 6
      and rows[1].template == "VocUIStatusRowTemplate"
      and rows[1].name == "!KalielsTracker: not loaded"
      and rows[2].name == "Auctionator: not loaded"
      and rows[3].name == "Baganator: not loaded"
      and rows[4].name == "Journalator: not loaded"
      and rows[5].name == "Syndicator: Active"
  )
  check(
    "rows hover with what the state means",
    rows[1].tooltip == "Not loaded this session" and rows[5].tooltip == "Loaded and read by a VocUI module this session"
  )
  check("slash hint closes the page as a quiet row", rows[6].name == "More on the slash line: /vui help")
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer, _G.C_AddOns = nil, nil, nil, nil
end

-- Settings.lua without the Settings API: no-op init, open says where
do
  local ns = loadCore()
  ns.db = {}
  local said
  ns.say = function(line)
    said = line
  end
  ns.settings.Init() -- no Settings API: no-op, never an error
  ns.settings.Open()
  check("open without Settings prints the path", said == "open Settings > AddOns > VocUI")
end

-- Settings.lua BuildPage: slider, header, and choices rows
do
  local registered, created, headers = {}, {}, {}
  _G.Settings = {
    RegisterAddOnSetting = function(page, variable, key, tbl, vtype, label, default)
      local s = { page = page, key = key, vtype = vtype }
      s.SetValueChangedCallback = function(_, fn)
        s.callback = fn
      end
      registered[#registered + 1] = s
      return s
    end,
    CreateCheckbox = function(_, s, tooltip)
      created[#created + 1] = { kind = "checkbox", setting = s, tooltip = tooltip }
      return {}
    end,
    CreateSliderOptions = function(minValue, maxValue, step)
      return { minValue = minValue, maxValue = maxValue, step = step }
    end,
    CreateSlider = function(_, s, options, tooltip)
      created[#created + 1] = { kind = "slider", setting = s, options = options, tooltip = tooltip }
      return {}
    end,
    CreateDropdown = function(_, s, options, tooltip)
      created[#created + 1] = { kind = "dropdown", setting = s, options = options, tooltip = tooltip }
      return {}
    end,
    CreateControlTextContainer = function()
      local data = {}
      return {
        Add = function(_, v, label, tip)
          data[#data + 1] = { value = v, label = label, tooltip = tip }
        end,
        GetData = function()
          return data
        end,
      }
    end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return {
        AddInitializer = function(_, init)
          headers[#headers + 1] = init
        end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end
  local buttons = {}
  _G.CreateSettingsButtonInitializer = function(name, buttonText, onClick, tooltip, addSearchTags)
    local init = { name = name, buttonText = buttonText, tooltip = tooltip, addSearchTags = addSearchTags }
    function init.SetParentInitializer(_, parent, gate)
      init.parent, init.gate = parent, gate
    end
    buttons[#buttons + 1] = { init = init, click = onClick }
    return init
  end
  local ns = loadCore()
  ns.db = {}
  local changed = {}
  local built = ns.settings.BuildPage(
    {},
    "VocUI_demo_",
    ns.config.Section("demo", { enabled = true, level = 5, mode = "a" }),
    { enabled = true, level = 5, mode = "a" },
    {
      { key = "enabled", kind = "checkbox", label = "On", tooltip = "Toggle" },
      { kind = "header", label = "Group" },
      { key = "level", kind = "slider", label = "Level", tooltip = "How much", min = 1, max = 10, step = 2 },
      {
        key = "mode",
        kind = "dropdown",
        label = "Mode",
        tooltip = "Which",
        choices = {
          { value = "a", label = "Alpha", tooltip = "First" },
          { value = "b", label = "Beta", tooltip = "Second" },
        },
      },
      {
        kind = "button",
        label = "Survey bags",
        button = "Survey",
        tooltip = "List matches",
        action = "survey",
      },
    },
    function()
      return true
    end,
    function(key)
      changed[#changed + 1] = key
    end
  )
  check("page builds the checkbox, slider, dropdown, and button rows", built == 4)
  check(
    "section header adds a label and the button adds its control",
    #headers == 2 and headers[1] == "Group" and headers[2] == buttons[1].init and #registered == 3
  )
  local slider
  for _, c in ipairs(created) do
    if c.kind == "slider" then
      slider = c
    end
  end
  check(
    "slider carries the range, the step, and the tooltip",
    slider ~= nil
      and slider.options.minValue == 1
      and slider.options.maxValue == 10
      and slider.options.step == 2
      and slider.tooltip == "How much"
  )
  local dropdown
  for _, c in ipairs(created) do
    if c.kind == "dropdown" then
      dropdown = c
    end
  end
  local picked = dropdown ~= nil and dropdown.options() or {}
  check(
    "dropdown choices become the options",
    #picked == 2 and picked[1].value == "a" and picked[2].label == "Beta" and dropdown.tooltip == "Which"
  )
  check(
    "button carries its label, caption, tooltip, and search tags",
    #buttons == 1
      and buttons[1].init.name == "Survey bags"
      and buttons[1].init.buttonText == "Survey"
      and buttons[1].init.tooltip == "List matches"
      and buttons[1].init.addSearchTags == true
  )
  registered[1].callback()
  buttons[1].click()
  check("button presses call back with the action", changed[2] == "survey")
  check(
    "button rows gate on the toggle without storing anything",
    buttons[1].init.parent ~= nil and type(buttons[1].init.gate) == "function" and #registered == 3
  )
  check("row changes call back with the key", changed[1] == "enabled")
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer, _G.CreateSettingsButtonInitializer =
    nil, nil, nil, nil
end

-- Settings.lua BuildPage: child rows chain to their named parent,
-- headers keep their tooltip, and a missing registration API builds
-- nothing instead of erroring (Craft, "Settings panels")
do
  local inits, notes = {}, {}
  local function recording(kind)
    return function(_, s, tooltip)
      local init = { kind = kind, key = s.key, tooltip = tooltip }
      function init.SetParentInitializer(_, parent)
        init.parent = parent
      end
      inits[#inits + 1] = init
      return init
    end
  end
  _G.Settings = {
    RegisterAddOnSetting = function(_, _, key)
      local s = { key = key }
      s.SetValueChangedCallback = function() end
      return s
    end,
    CreateCheckbox = recording("checkbox"),
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return { AddInitializer = function() end }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text, tooltip)
    notes[#notes + 1] = { text = text, tooltip = tooltip }
    return text
  end
  local ns = loadCore()
  ns.db = {}
  local state = ns.config.Section("demo2", { enabled = true, el = true, elHC = false, plain = true })
  local defaults = { enabled = true, el = true, elHC = false, plain = true }
  local rows = {
    { key = "enabled", kind = "checkbox", label = "On", tooltip = "Master" },
    { kind = "header", label = "Group", tooltip = "Why this group exists" },
    { key = "el", kind = "checkbox", label = "Element", tooltip = "One element" },
    { key = "elHC", kind = "checkbox", parent = "el", label = "Hide element in combat", tooltip = "Child" },
    { key = "plain", kind = "checkbox", label = "Plain", tooltip = "No parent named" },
  }
  local built = ns.settings.BuildPage({}, "VocUI_demo2_", state, defaults, rows, function()
    return state.enabled
  end, function() end)
  check("parented page builds every value row", built == 4 and #inits == 4)
  check("header rows keep their tooltip", #notes == 1 and notes[1].tooltip == "Why this group exists")
  check(
    "child rows chain to their named parent, the rest to the master toggle",
    inits[3].parent == inits[2] and inits[4].parent == inits[1] and inits[2].parent == inits[1]
  )
  _G.Settings = {}
  local ok, builtNone = pcall(ns.settings.BuildPage, {}, "VocUI_demo2_", state, defaults, rows, function()
    return true
  end, function() end)
  check("a missing registration API builds nothing, never an error", ok and builtNone == 0)
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end

-- Settings.lua Init: the master tooltip teaches what turning off
-- means and never repeats the label; the fallback label lowercases
-- sentence case only (Craft, "Settings panels")
do
  local toggles = {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(n)
      return {
        name = n,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
    RegisterVerticalLayoutSubcategory = function(parent, n)
      return { name = n, parent = parent }
    end,
    RegisterAddOnSetting = function(_, _, key, _, _, label)
      local s = { key = key, label = label }
      s.SetValueChangedCallback = function() end
      return s
    end,
    CreateCheckbox = function(_, setting, tooltip)
      toggles[#toggles + 1] = { label = setting.label, tip = tooltip }
      return {}
    end,
    CreateElementInitializer = function()
      return nil
    end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return { AddInitializer = function() end }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end
  local ns = loadCore()
  ns.db = {}
  local function demoOpts(name)
    return function()
      return ns.config.Section("modules." .. name, { enabled = true })
    end
  end
  ns.modules.Register({
    name = "taught",
    title = "Taught",
    toggle = "Taught Toggle",
    job = "taught job",
    off = "Taught things stop happening",
    section = "Action Bars",
    init = function() end,
    opts = demoOpts("taught"),
    defaults = { enabled = true },
    RowChanged = function() end,
  })
  ns.modules.Register({
    name = "plain",
    title = "XP Bar",
    job = "plain job",
    section = "Leveling",
    init = function() end,
    opts = demoOpts("plain"),
    defaults = { enabled = true },
    RowChanged = function() end,
  })
  ns.settings.Init()
  check(
    "the master tooltip teaches the off consequence",
    toggles[1] ~= nil and toggles[1].tip == "Taught things stop happening"
  )
  check(
    "the fallback tooltip never repeats the label",
    toggles[2] ~= nil and toggles[2].tip:find(toggles[2].label, 1, true) == nil
  )
  check("the fallback label keeps acronym capitals", toggles[2] ~= nil and toggles[2].label == "Enable XP Bar")
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end

-- Settings.lua Init: an unavailable module adds no toggle
do
  local labels, subcats = {}, {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(n)
      return {
        name = n,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterVerticalLayoutSubcategory = function(parent, n)
      local sub = { name = n, parent = parent }
      subcats[#subcats + 1] = sub
      return sub
    end,
    RegisterAddOnCategory = function() end,
    OpenToCategory = function() end,
    RegisterAddOnSetting = function(page, variable, key, tbl, vtype, label, default)
      local s = { page = page, key = key, label = label }
      s.SetValueChangedCallback = function() end
      return s
    end,
    CreateCheckbox = function(_, setting)
      labels[#labels + 1] = setting.label
      return {}
    end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return {
        AddInitializer = function() end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end
  local ns = loadCore()
  ns.db = {}
  local function sectioned(name, available)
    ns.modules.Register({
      name = name,
      toggle = name,
      job = name,
      section = "Action Bars",
      init = function() end,
      IsAvailable = function()
        return available
      end,
      opts = function()
        return ns.config.Section("modules." .. name, { enabled = true })
      end,
      defaults = { enabled = true },
    })
  end
  sectioned("here", true)
  sectioned("gone", false)
  ns.settings.Init()
  check(
    "unavailable modules add no toggle",
    #subcats == 1 and subcats[1].name == "Action Bars" and #labels == 1 and labels[1] == "here"
  )
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end

-- Slash.lua: short and long forms, bare opens settings, the rest is help
do
  local ns = loadCore()
  check("short slash is /vui", _G.SLASH_VOCUI1 == "/vui")
  check("long slash is /vocui", _G.SLASH_VOCUI2 == "/vocui")
  check("slash handler installed", type(_G.SlashCmdList.VOCUI) == "function")
  check("config sits second to last", ns.HELP[#ns.HELP - 1]:find("config", 1, true) ~= nil)
  check("guests lists beside-itself before config", ns.HELP[2]:find("guests", 1, true) ~= nil)
  check(
    "help is last and names the long form",
    ns.HELP[#ns.HELP]:find("help", 1, true) ~= nil and ns.HELP[#ns.HELP]:find("/vocui", 1, true) ~= nil
  )

  local opened, played = 0, {}
  ns.settings = {
    Open = function()
      opened = opened + 1
    end,
  }
  ns.play = function(kind)
    played[#played + 1] = kind
  end
  local printed = capturePrint(function()
    _G.SlashCmdList.VOCUI("")
    _G.SlashCmdList.VOCUI("config")
    _G.SlashCmdList.VOCUI("CONFIG")
  end)
  check("bare and config open settings", opened == 3)
  check("opening plays the open sound", #played == 3 and played[1] == "open")
  check("openers print nothing", #printed == 0)

  local lines = capturePrint(function()
    _G.SlashCmdList.VOCUI("bogus-command")
    _G.SlashCmdList.VOCUI("help")
  end)
  check("typos print help, never act", opened == 3 and #lines == 2 * (1 + #ns.HELP))
  check("help lines carry the prefix", lines[1]:find("^|cff66ccffVocUI|r: ") ~= nil)

  local guestsOut = capturePrint(function()
    _G.SlashCmdList.VOCUI("guests")
  end)
  check(
    "guests reports status on slash, never opening",
    opened == 3 and #guestsOut == 1 + #ns.guests.KNOWN and guestsOut[2] == "  !KalielsTracker: not loaded"
  )
end

-- Main.lua: the addon compartment (gold title, job line, slash hint)
do
  local ns = loadCore()
  check(
    "compartment trio defined",
    type(_G.VocUI_CompartmentClick) == "function"
      and type(_G.VocUI_CompartmentEnter) == "function"
      and type(_G.VocUI_CompartmentLeave) == "function"
  )
  local opened, played = 0, 0
  ns.settings = {
    Open = function()
      opened = opened + 1
    end,
  }
  ns.play = function()
    played = played + 1
  end
  _G.VocUI_CompartmentClick("VocUI", "LeftButton")
  check("compartment click opens settings", opened == 1 and played == 1)
  local tip = { lines = {} }
  _G.GameTooltip = {
    SetOwner = function(_, owner, anchor)
      tip.owner, tip.anchor = owner, anchor
    end,
    SetText = function(_, t, r, g, b)
      tip.title = t
      tip.color = { r, g, b }
    end,
    AddLine = function(_, t)
      tip.lines[#tip.lines + 1] = t
    end,
    Show = function()
      tip.shown = true
    end,
    Hide = function()
      tip.shown = false
    end,
  }
  local btn = {}
  _G.VocUI_CompartmentEnter("VocUI", btn)
  check(
    "compartment tooltip anchors to the button",
    tip.owner == btn and tip.anchor == "ANCHOR_LEFT" and tip.shown == true
  )
  check(
    "compartment tooltip title is gold",
    tip.title == "VocUI" and tip.color[1] == 1 and tip.color[2] == 0.82 and tip.color[3] == 0
  )
  check("compartment tooltip teaches the slash", #tip.lines == 2 and tip.lines[2]:find("/vui", 1, true) ~= nil)
  _G.VocUI_CompartmentLeave("VocUI", btn)
  check("compartment leave hides the tooltip", tip.shown == false)
  _G.GameTooltip = nil
  check("compartment enter without the API is silent", pcall(_G.VocUI_CompartmentEnter, "VocUI", btn) == true)
end

-- Main.lua: boot rebinds the SavedVariable, then inits once
do
  mock.reset()
  local ns = loadCore()
  local boot = mock.frames[#mock.frames]
  local onEvent = boot.scripts.OnEvent
  check("boot listens for load and login", boot.events.ADDON_LOADED and boot.events.PLAYER_LOGIN)
  local inits = {}
  ns.modules.Register({
    name = "early",
    job = "x",
    init = function()
      inits[#inits + 1] = "early"
    end,
  })
  onEvent(boot, "ADDON_LOADED", "SomeOtherAddon")
  check("other addons never boot the package", ns.db == nil and #inits == 0)
  _G.VocUIDB = { unknown = 1 }
  onEvent(boot, "ADDON_LOADED", "VocUI")
  check("boot rebinds the SavedVariable", ns.db == _G.VocUIDB)
  check("boot initializes modules", #inits == 1)
  check("boot leaves unknown keys alone", ns.db.unknown == 1)
  check("load event unregisters", boot.events.ADDON_LOADED == nil)
  onEvent(boot, "PLAYER_LOGIN")
  check("login event unregisters", boot.events.PLAYER_LOGIN == nil)
end

-- Config.lua: dotted sections nest module state under VocUIDB.modules
do
  local ns = loadCore()
  local live = ns.config.Section("modules.demo", { enabled = true })
  check("module state nests under modules", live.enabled == true and ns.db.modules.demo == live and ns.db.demo == nil)
  ns.config.Set("modules.demo", "enabled", false)
  check("dotted set/get round-trips", ns.config.Get("modules.demo", "enabled") == false)
end

-- Config.lua: a hand-edited or stale key holding the wrong type resets
do
  local ns = loadCore()
  ns.db = { demo = { enabled = "yes", label = "x", extra = 1 } }
  local live = ns.config.Section("demo", { enabled = true, label = "x" })
  check("wrong-typed keys reset to defaults", live.enabled == true and live.label == "x" and live.extra == 1)
end
-- Settings.lua: no areas, no nesting; sections hang off the category
do
  local pages = {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(n)
      return {
        name = n,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
    RegisterVerticalLayoutSubcategory = function(cat, name)
      local page = { name = name, parent = cat }
      pages[#pages + 1] = page
      return page
    end,
    RegisterAddOnSetting = function(page, variable, key, tbl, vtype, label, default)
      local s = { page = page, key = key }
      s.SetValueChangedCallback = function(_, fn)
        s.callback = fn
      end
      return s
    end,
    CreateCheckbox = function()
      return {}
    end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return {
        AddInitializer = function() end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end
  local ns = loadCore()
  ns.db = {}
  local function sectioned(name, section)
    ns.modules.Register({
      name = name,
      toggle = name,
      job = name,
      section = section,
      init = function() end,
      opts = function()
        return ns.config.Section("modules." .. name, { enabled = true })
      end,
      defaults = { enabled = true },
    })
  end
  sectioned("one", "Action Bars")
  sectioned("two", "Action Bars")
  sectioned("solo", nil)
  ns.settings.Init()
  local names = {}
  for _, p in ipairs(pages) do
    names[#names + 1] = p.name
  end
  check("shared sections build one page", table.concat(names, "|") == "Action Bars|solo")
  check("section pages parent the category", pages[1] ~= nil and pages[1].parent.name == "VocUI")
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end
-- Drawer module: a macro directive becomes a flyout action list
local DRAWER = {
  "modules/drawer/Drawer.lua",
  "modules/drawer/Parse.lua",
  "modules/drawer/Flyout.lua",
  "modules/drawer/Scan.lua",
  "modules/drawer/Editor.lua",
}
local function loadDrawer()
  local ns = loadCore()
  for _, file in ipairs(DRAWER) do
    assert(loadfile(file))("VocUI", ns)
  end
  return ns
end

-- A stub api behind the parser: every lookup answers from tables
local function stubApi()
  return {
    spellFull = function(id)
      if id == 133 then
        return "Fireball(Rank 1)", "Fireball", "Rank 1"
      end
    end,
    spellNamed = function(name)
      if name == "Fireball" then
        return 133, 135805
      end
    end,
    spellIcon = function(id)
      return 135805
    end,
    itemID = function(name)
      if name == "Bread" then
        return 4540
      end
    end,
    itemKnown = function(id)
      return id == 4540
    end,
    itemName = function(id)
      if id == 4540 then
        return "Tough Hunk of Bread"
      end
    end,
    itemIcon = function(id)
      return 134330
    end,
    itemTier = function(id)
      return nil
    end,
    pet = function(speciesID)
      if speciesID == 39 then
        return "Lil Timmy", true
      end
      return nil
    end,
    mount = function(id)
      if id == 522 then
        return "Brown Horse", 45806, 132261, true
      end
      return nil
    end,
    prof = function(i)
      if i == 1 then
        return { spellID = 33388, texture = 136241, name = "Apprentice Alchemy" }
      end
      return nil
    end,
    perform = function(actionType, id)
      return true, false
    end,
    toy = function(id)
      return nil
    end,
  }
end

-- Drawer parser: directive shapes, every action kind, filtering
do
  local ns = loadDrawer()
  local api = stubApi()
  check("no directive reads empty", #ns.drawer.Parse("/cast Fireball", api) == 0)
  check("legacy directive still opens", #ns.drawer.Parse("#plumber:drawer\n#/cast spell:133", api) == 1)
  local actions = ns.drawer.Parse("#vui:drawer\n#/cast spell:133\n#/use item:4540", api)
  check("directive plus two actions", #actions == 2)
  check(
    "spell keeps its rank",
    actions[1].actionType == "spell" and actions[1].id == 133 and actions[1].tooltipRightText == "Rank 1"
  )
  check("spell macrotext casts the name", actions[1].macroText == "/cast Fireball(Rank 1)")
  check(
    "item resolves its link",
    actions[2].actionType == "item" and actions[2].id == 4540 and actions[2].tooltipLineText == "Tough Hunk of Bread"
  )
  check("item macrotext pins the id", actions[2].macroText:find("item:4540", 1, true) ~= nil)
  local named = ns.drawer.Parse("#vui:drawer\n#/cast Fireball", api)
  check("names resolve to ids", #named == 1 and named[1].id == 133 and named[1].usable == true)
  local pet = ns.drawer.Parse("#vui:drawer\n#/sp pet:39", api)
  check("pets summon by name", #pet == 1 and pet[1].id == "Lil Timmy" and pet[1].macroText == "/summonpet Lil Timmy")
  local missing = ns.drawer.Parse("#vui:drawer\n#/sp pet:41", api)
  check("missing pets stay listed dimmed", #missing == 1 and missing[1].usable == false and missing[1].macroText == "")
  local mount = ns.drawer.Parse("#vui:drawer\n#/use mount:522", api)
  check(
    "mounts run the summon",
    #mount == 1 and mount[1].macroText:find("SummonByID(522)", 1, true) ~= nil and mount[1].id == 45806
  )
  local random = ns.drawer.Parse("#vui:drawer\n#/use mount:0", api)
  check("mount zero is the random favorite", #random == 1 and random[1].macroText:find("SummonByID(0)", 1, true) ~= nil)
  local badmount = ns.drawer.Parse("#vui:drawer\n#/use mount:7", api)
  check("unresolvable mounts drop out", #badmount == 0)
  local prof = ns.drawer.Parse("#vui:drawer\n#/prof1", api)
  check("professions cast their spell", #prof == 1 and prof[1].actionType == "spell" and prof[1].id == 33388)
  local noprof = ns.drawer.Parse("#vui:drawer\n#/prof2", api)
  check("missing professions drop out", #noprof == 0)
  local macro = ns.drawer.Parse("#vui:drawer\n#/macro Heal", api)
  check("macro actions run by name", #macro == 1 and macro[1].macroText == "/macro Heal")
  local junk = ns.drawer.Parse("#vui:drawer\njust chatting here", api)
  check("plain lines never act", #junk == 0)
  local filtered = ns.drawer.Parse("#vui:drawer\n#/cast spell:133", api, { checkUsability = true, hideUnusable = true })
  check("hiding unusable keeps the usable", #filtered == 1)
  local apiNone = stubApi()
  apiNone.perform = function()
    return nil, false
  end
  local hidden =
    ns.drawer.Parse("#vui:drawer\n#/cast spell:133", apiNone, { checkUsability = true, hideUnusable = true })
  check("hiding unusable drops the dimmed", #hidden == 0)
end

-- Drawer click wiring: stale handlers out, one line appended, the
-- 255-character macro limit overwrites the tail instead of breaking
do
  local ns = loadDrawer()
  local body, changed = ns.drawer.RepairBody("/cast Fireball\n/click VUID3")
  check("stale wiring strips clean", changed == true and body == "/cast Fireball")
  local same, sameChanged = ns.drawer.RepairBody("/cast Fireball")
  check("clean bodies stay untouched", sameChanged == false and same == "/cast Fireball")
  local short, shortOverflow = ns.drawer.AppendClick("#vui:drawer", "VUID1")
  check("short macros append the handler", shortOverflow == false and short:find("/click VUID1", 1, true) ~= nil)
  local longBody = "#vui:drawer\n" .. string.rep("x", 250)
  local capped, cappedOverflow = ns.drawer.AppendClick(longBody, "VUID1")
  check(
    "long macros overwrite the tail",
    cappedOverflow == true and #capped < #longBody and capped:find("/click VUID1", 1, true) ~= nil
  )
  check("handler prefix never collides with plumber", ns.drawer.HandlerPrefix() == "VUID")
end

-- Drawer descriptor: registered, sectioned, default on
do
  local ns = loadDrawer()
  local found = nil
  for _, mod in ipairs(ns.modules.GetAll()) do
    if mod.name == "drawer" then
      found = mod
    end
  end
  check("drawer registers its descriptor", found ~= nil and found.title == "Drawer")
  check("drawer lives on action bars", found ~= nil and found.section == "Action Bars")
  check("drawer toggle reads Drawers", found ~= nil and found.toggle == "Drawers")
  check("drawer defaults on", found ~= nil and found.default == true)
end

-- Drawer settings: VocUI > Action Bars holds the Drawers toggle
do
  local pages, labels = {}, {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(n)
      return {
        name = n,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
    RegisterVerticalLayoutSubcategory = function(parent, n)
      local page = { name = n, parent = parent }
      pages[#pages + 1] = page
      return page
    end,
    RegisterAddOnSetting = function(page, variable, key, tbl, vtype, label, default)
      local s = { page = page, key = key, vtype = vtype, label = label }
      s.SetValueChangedCallback = function(_, fn)
        s.callback = fn
      end
      return s
    end,
    CreateCheckbox = function(_, setting)
      labels[#labels + 1] = setting.label
      return {}
    end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return {
        AddInitializer = function() end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end
  local ns = loadDrawer()
  ns.db = {}
  ns.settings.Init()
  check("action bars page hangs off VocUI", #pages == 1 and pages[1].name == "Action Bars")
  check("drawers master toggle built", #labels == 1 and labels[1] == "Drawers")
  check("drawer keeps one toggle", ns.db.modules.drawer.enabled == true and ns.db.modules.drawer.closeAfterClick == nil)
  ns.config.Set("modules.drawer", "enabled", false)
  check("drawer toggle applies live", ns.drawer.opts().enabled == false)
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end

-- Drawer slash: refresh rebuilds, survey reports, typos teach
do
  local ns = loadDrawer()
  ns.db = {}
  local said = {}
  ns.say = function(msg)
    said[#said + 1] = msg
  end
  ns.drawer.Slash("bogus")
  check("typos teach the grammar", said[1] == "drawer help")
  local rebuilt = false
  ns.drawer.Scan.refresh = function()
    rebuilt = true
    return true
  end
  ns.drawer.Slash("refresh")
  check("refresh rebuilds and says so", rebuilt == true and said[#said] == "drawers rebuilt")
  ns.drawer.Scan.refresh = function()
    return false
  end
  ns.drawer.Slash("refresh")
  check("combat defers the rebuild", said[#said] == "drawers rebuild after combat")
  ns.drawer.Scan.survey = function()
    return {}
  end
  ns.drawer.Slash("survey")
  check("empty survey says so", said[#said] == "no drawer macros")
end

-- Drawer scan: roster reads, combat defers
do
  local ns = loadDrawer()
  ns.db = {}
  _G.GetNumMacros = function()
    return 1, 0
  end
  _G.GetMacroBody = function(index)
    if index == 1 then
      return "#vui:drawer\n#/macro Heal"
    end
  end
  _G.GetMacroInfo = function(index)
    if index == 1 then
      return "Raid", 134400, "#vui:drawer\n#/macro Heal"
    end
  end
  local found = ns.drawer.Scan.find()
  check("scan finds drawer macros", #found == 1 and found[1] == 1)
  local wired = false
  ns.drawer.Flyout.wire = function(actions, opts)
    wired = #actions > 0
    return "VUID9"
  end
  local edited = nil
  _G.EditMacro = function(index, name, icon, body)
    edited = body
    return index
  end
  _G.InCombatLockdown = function()
    return false
  end
  check("refresh wires and writes", ns.drawer.Scan.refresh() == true and wired == true)
  check("refresh appends the click line", edited ~= nil and edited:find("/click VUID9", 1, true) ~= nil)
  local survey = ns.drawer.Scan.survey()
  check("survey names the macro", #survey == 1 and survey[1]:find("Raid", 1, true) ~= nil)
  _G.InCombatLockdown = function()
    return true
  end
  check("combat defers the refresh", ns.drawer.Scan.refresh() == false)
  _G.GetNumMacros, _G.GetMacroBody, _G.GetMacroInfo, _G.EditMacro, _G.InCombatLockdown = nil, nil, nil, nil, nil
end
-- Drawer cooldowns: secret stamps read no cooldown, allowed stamps
-- keep theirs, and no guard keeps the old read
do
  local ns = loadDrawer()
  _G.C_Spell = {
    GetSpellCharges = function(id)
      return { currentCharges = 1, cooldownStartTime = 100, cooldownDuration = 30 }
    end,
    GetSpellCooldown = function(id)
      return { isEnabled = true, startTime = 200, duration = 45 }
    end,
  }
  local spell = { actionType = "spell", id = 133 }
  local start, duration = ns.drawer.CooldownInfo(spell)
  check("allowed charges keep their cooldown", start == 100 and duration == 30)
  _G.canaccessvalue = function()
    return false
  end
  check("secret charges read no cooldown", ns.drawer.CooldownInfo(spell) == nil)
  _G.canaccessvalue = function()
    return true
  end
  start, duration = ns.drawer.CooldownInfo(spell)
  check("allowed charges keep their time", start == 100 and duration == 30)
  _G.canaccessvalue = nil
  start, duration = ns.drawer.CooldownInfo(spell)
  check("no guard keeps the old read", start == 100 and duration == 30)
  _G.C_Spell.GetSpellCharges = nil
  _G.canaccessvalue = function()
    return false
  end
  check("secret cooldown reads no cooldown", ns.drawer.CooldownInfo(spell) == nil)
  _G.canaccessvalue = function()
    return true
  end
  start, duration = ns.drawer.CooldownInfo(spell)
  check("allowed cooldown keeps its time", start == 200 and duration == 45)
  _G.C_Spell, _G.canaccessvalue = nil, nil
end
-- Drawer live lookup: the profession call shape is pinned, so a client
-- without the old profession API degrades instead of erroring
do
  local ns = loadDrawer()
  _G.GetProfessions = function()
    return 1, nil
  end
  _G.GetProfessionInfo = function(index)
    if index == 1 then
      return "Alchemy", 136241, 1, 10, 5, 101, 171, 0, 0, 0, "Alchemy"
    end
  end
  _G.C_SpellBook = { GetSpellBookItemType = function(slot, bank) end }
  local info = ns.drawer.live.prof(1)
  check("profession shape resolves a spell", info ~= nil and info.spellID == nil or info == nil)
  _G.C_SpellBook.GetSpellBookItemType = function(slot, bank)
    return "spell", 3001, 33388
  end
  info = ns.drawer.live.prof(1)
  check("profession spell carries through", info ~= nil and info.spellID == 33388 and info.texture == 136241)
  check("missing profession reads nil", ns.drawer.live.prof(2) == nil)
  _G.GetProfessions, _G.GetProfessionInfo, _G.C_SpellBook = nil, nil, nil
end

-- Drawer Scan.auctionLine: guest price only when Auctionator has one
do
  local ns = loadDrawer()
  local item = { actionType = "item", id = 4540 }
  check("no guest reads no drawer price", ns.drawer.Scan.auctionLine(item) == nil)
  check("spells read no drawer price", ns.drawer.Scan.auctionLine({ actionType = "spell", id = 133 }) == nil)
  _G.Auctionator = {
    API = {
      v1 = {
        GetAuctionPriceByItemID = function(_, id)
          if id == 4540 then
            return 10000
          end
          return nil
        end,
      },
    },
  }
  check("a priced item reads its AH line", ns.drawer.Scan.auctionLine(item) == "AH: 1g 0s 0c (Auctionator)")
  check("an unpriced item stays silent", ns.drawer.Scan.auctionLine({ actionType = "item", id = 99999 }) == nil)
  _G.Auctionator = nil
  check("without the guest the line disappears", ns.drawer.Scan.auctionLine(item) == nil)
end

-- Drawer editor: safe with no macro frame, hooks where it can
do
  local ns = loadDrawer()
  ns.drawer.Editor.init()
  check("editor inits without a macro frame", true)
  local hooked = {}
  _G.hooksecurefunc = function(target, name, fn)
    if type(name) == "string" then
      hooked[name] = fn or true
    else
      hooked[target] = name
    end
  end
  _G.MacroFrame_LoadUI = function() end
  ns.drawer.Editor.init()
  check("editor hooks the macro loader", hooked["MacroFrame_LoadUI"] ~= nil)
  _G.hooksecurefunc, _G.MacroFrame_LoadUI = nil, nil
end

-- Consumables: descriptor registers on Action Bars, defaults present
local CONSUMABLES = {
  "modules/consumables/Consumables.lua",
  "modules/consumables/Data.lua",
  "modules/consumables/Build.lua",
  "modules/consumables/Scan.lua",
}
local function loadConsumables()
  local ns = loadCore()
  for _, file in ipairs(CONSUMABLES) do
    assert(loadfile(file))("VocUI", ns)
  end
  return ns
end

local function stubCtx(ns, over)
  local ctx = {
    counts = {},
    known = {},
    minLevel = {},
    playerLevel = 80,
    firstAid = 300,
    battleground = nil,
    mapID = nil,
    faction = nil,
    rapidRegenKnown = false,
    spellName = function(id)
      return "Spell" .. tostring(id)
    end,
    spellIcon = function(id)
      return 135805
    end,
    itemName = function(id)
      return "Item" .. tostring(id)
    end,
    itemIcon = function(id)
      return 134330
    end,
  }
  if over ~= nil then
    for k, v in pairs(over) do
      ctx[k] = v
    end
  end
  return ctx
end

do
  local ns = loadConsumables()
  local found = nil
  for _, mod in ipairs(ns.modules.GetAll()) do
    if mod.name == "consumables" then
      found = mod
    end
  end
  check("consumables registers its descriptor", found ~= nil and found.title == "Consumables")
  check("consumables lives on action bars", found ~= nil and found.section == "Action Bars")
  check("consumables toggle reads Auto Consumables", found ~= nil and found.toggle == "Auto Consumables")
  check("consumables defaults on", found ~= nil and found.default == true)
end

do
  local ns = loadConsumables()
  local defaults = ns.consumables.defaults
  check(
    "consumables keeps one toggle",
    defaults.enabled == true and defaults.includeBuffFood == nil and defaults.soulburn == nil
  )
end

do
  local ns = loadConsumables()
  local Data = ns.consumables.Data
  check("pots lead with major", Data.pots[1].id == 13446)
  check("healthstones strongest first", Data.healthstones[1] == 19013)
  local ranks = 0
  for _, entry in ipairs(Data.spells) do
    if entry.id == 19236 and entry.ranks ~= nil then
      ranks = #entry.ranks
    end
  end
  check("desperate prayer ranks travel", ranks == 7)
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local ctx = stubCtx(ns, { counts = { [13446] = 3 }, known = {} })
  check("usable means in bags", Build.usable({ id = 13446 }, ctx) == true)
  check("missing means unusable", Build.usable({ id = 99999 }, ctx) == false)
  check("nil entry never usable", Build.usable(nil, ctx) == false)
  local low =
    stubCtx(ns, { counts = { [13446] = 3 }, minLevel = { [13446] = 80 }, playerLevel = 74, levelKnown = true })
  check("low level blocks", Build.usable({ id = 13446 }, low) == false)
  local okLevel =
    stubCtx(ns, { counts = { [13446] = 3 }, minLevel = { [13446] = 80 }, playerLevel = 80, levelKnown = true })
  check("level met passes", Build.usable({ id = 13446 }, okLevel) == true)
  local unknown = stubCtx(ns, { counts = { [13446] = 3 }, minLevel = {}, playerLevel = 80, levelKnown = true })
  check("unknown level waits for info", Build.usable({ id = 13446 }, unknown) == false)
  local noInfo = stubCtx(ns, { counts = { [13446] = 3 }, minLevel = {}, playerLevel = 80, levelKnown = false })
  check("no info api stays usable", Build.usable({ id = 13446 }, noInfo) == true)
  local weak = stubCtx(ns, { counts = { [19307] = 1 }, firstAid = 225 })
  check("bandage rank gates", Build.usable({ id = 19307, tags = { aid = 300 } }, weak) == false)
  local strong = stubCtx(ns, { counts = { [19307] = 1 }, firstAid = 300 })
  check("bandage rank met passes", Build.usable({ id = 19307, tags = { aid = 300 } }, strong) == true)
  local group = { { id = 268883 }, { id = 929 } }
  local plain = stubCtx(ns, { counts = { [268883] = 0, [929] = 2 } })
  local picked = Build.firstUsable(group, plain)
  check("groups fall through to usable", picked ~= nil and picked.id == 929)
  local full = stubCtx(ns, { counts = { [268883] = 1, [929] = 2 } })
  check("groups prefer the fleeting tier", (Build.firstUsable(group, full) or {}).id == 268883)
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local both = stubCtx(ns, { counts = { [238638] = 1, [1113] = 1 } })
  local found = Build.food(both)
  check("well fed wins over conjured", found ~= nil and found.id == 238638)
  local conjured = stubCtx(ns, { counts = { [1113] = 2 } })
  check("conjured is the fallback", (Build.food(conjured) or {}).id == 1113)
  local none = stubCtx(ns, { counts = {} })
  check("no food stays empty", Build.food(none) == nil)
  local buffDrink = stubCtx(ns, { counts = { [249870] = 1 } })
  check("buff drinks never count", Build.drink(buffDrink) == nil)
end

do
  local ns = loadConsumables()
  local Data = ns.consumables.Data
  check("scrolls lead with stamina", Data.scrolls[1][1].id == 10307)
  local Build = ns.consumables.Build
  local mixed = stubCtx(ns, { counts = { [1180] = 1, [954] = 1 } })
  check("stamina outranks strength", (Build.scrolls(mixed) or {}).id == 1180)
  local ranks = stubCtx(ns, { counts = { [4422] = 1, [1180] = 1 } })
  check("strongest rank wins the family", (Build.scrolls(ranks) or {}).id == 4422)
  local low = stubCtx(ns, {
    counts = { [10307] = 1 },
    minLevel = { [10307] = 50 },
    playerLevel = 40,
    levelKnown = true,
  })
  check("scroll level gates", Build.scrolls(low) == nil)
  local none = stubCtx(ns, { counts = {} })
  check("no scroll stays empty", Build.scrolls(none) == nil)
  local text = Build.macroText("scroll", mixed)
  check("scroll macro uses at player", text == "#showtooltip\n/use [@player] item:1180")
  check("empty scroll stays bare", Build.macroText("scroll", none) == "#showtooltip\n")
  check("scroll stays quiet with nothing", #Build.describe("scroll", none) == 0)
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local ctx = stubCtx(ns, {
    counts = { [13446] = 2 },
    known = { [19236] = true },
    spellName = function(id)
      if id == 19236 then
        return "Desperate Prayer"
      end
    end,
  })
  local text = Build.macroText("potion", ctx)
  local expected = "#showtooltip\n/castsequence [@player] reset=combat Desperate Prayer, item:13446"
  check("potion macro threads spell then potion", text == expected)
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local ctx = stubCtx(ns, {
    counts = { [19013] = 2, [13446] = 5 },
    minLevel = {},
    known = {},
    spellName = function(id)
      return nil
    end,
  })
  local text = Build.macroText("potion", ctx)
  check("stones lead the potion order", text:find("item:19013, item:13446", 1, true) ~= nil)
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local ctx = stubCtx(ns, {
    counts = { [17348] = 1, [13446] = 3 },
    known = {},
    battleground = nil,
    spellName = function(id)
      return nil
    end,
  })
  local seq = Build.potionOrder(ctx)
  local ids = {}
  for _, e in ipairs(seq) do
    if e.kind == "item" then
      ids[#ids + 1] = e.id
    end
  end
  check("potion order skips idle draughts outside battlegrounds", #ids >= 1 and ids[1] == 13446)
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local ctx = stubCtx(ns, {
    counts = { [19236] = 0, [13446] = 1 },
    known = { [19236] = true },
    spellName = function(id)
      if id == 19236 then
        return "Desperate Prayer"
      end
    end,
  })
  local text = Build.macroText("potion", ctx)
  check(
    "reset is always plain combat",
    text:find("reset=combat ", 1, true) ~= nil and text:find("reset=combat/", 1, true) == nil
  )
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local ctx = stubCtx(ns, {
    counts = { [271884] = 2, [5512] = 1 },
    known = {},
    spellName = function(id)
      return "S" .. tostring(id)
    end,
    itemName = function(id)
      return "Item" .. tostring(id)
    end,
    itemIcon = function(id)
      return 99
    end,
  })
  local lines = Build.describe("potion", ctx)
  check("show lists the potion order", #lines > 0 and lines[1].icon == 99)
  local empty = stubCtx(ns, { counts = {} })
  check("show stays quiet with nothing", #Build.describe("mana", empty) == 0)
end

do
  local ns = loadConsumables()
  ns.db = {}
  local Scan = ns.consumables.Scan
  local edited = {}
  _G.GetMacroIndexByName = function(name)
    if name == "AutoManaPotion" then
      return 3
    end
    return 0
  end
  _G.GetNumMacros = function()
    return 1, 0
  end
  local perChar = {}
  _G.CreateMacro = function(name, icon, body, perCharacter)
    edited[name] = body
    perChar[name] = perCharacter
    return 5
  end
  _G.EditMacro = function(index, name, icon, body)
    edited[name] = body
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetBuildInfo = function()
    return "Forever", "1.60.1", "16001", 16001
  end
  local bags = { [2287] = 5 }
  _G.C_Item = {
    GetItemCount = function(id)
      return bags[id] or 0
    end,
    GetItemInfo = function(id)
      return "Item", "link", 2, 25, 1
    end,
    GetItemNameByID = function(id)
      return "Item" .. tostring(id)
    end,
    GetItemIconByID = function(id)
      return 134330
    end,
  }
  _G.C_Spell = {
    GetSpellName = function(id)
      return nil
    end,
  }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.UnitLevel = function()
    return 80
  end
  _G.C_Map = nil
  _G.C_AddOns = nil
  Scan.init()
  check("init builds the scanner", Scan.frame ~= nil)
  check("refresh writes new macros", Scan.refresh() == true and type(edited["AutoPotion"]) == "string")
  check(
    "new macros are character-specific",
    perChar["AutoPotion"] == true and perChar["AutoFood"] == true and perChar["AutoScroll"] == true
  )
  check("scroll macro joins the refresh", edited["AutoScroll"] == "#showtooltip\n")
  local firstWrite = edited["AutoFood"]
  Scan.refresh()
  check("unchanged macros are not rewritten", edited["AutoFood"] == firstWrite)
  check("empty macros stay bare", edited["AutoPotion"]:find("#showtooltip\n", 1, true) == 1)
  _G.GetMacroIndexByName, _G.GetNumMacros, _G.CreateMacro, _G.EditMacro = nil, nil, nil, nil
  _G.InCombatLockdown, _G.GetBuildInfo, _G.C_Item, _G.C_Spell = nil, nil, nil, nil
  _G.UnitClass, _G.UnitLevel, _G.C_Map, _G.C_AddOns = nil, nil, nil, nil
end

do
  local ns = loadConsumables()
  ns.db = {}
  local Scan = ns.consumables.Scan
  local said = {}
  ns.say = function(text)
    said[#said + 1] = text
  end
  _G.GetMacroIndexByName = function(name)
    return 0
  end
  _G.MAX_CHARACTER_MACROS = 18
  _G.GetNumMacros = function()
    return 0, 18
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetBuildInfo = function()
    return "Forever", "1.60.1", "16001", 16001
  end
  _G.C_Item = {
    GetItemCount = function(id)
      return 0
    end,
    GetItemInfo = function(id)
      return nil
    end,
  }
  _G.C_Spell = {}
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.UnitLevel = function()
    return 80
  end
  _G.C_Map = nil
  _G.C_AddOns = nil
  Scan.init()
  Scan.refresh()
  check("full slots warn once per macro", #said >= 1)
  local saidAgain = #said
  Scan.refresh()
  check("full slots warn only once", #said == saidAgain)
  _G.GetMacroIndexByName, _G.GetNumMacros, _G.MAX_CHARACTER_MACROS = nil, nil, nil
  _G.InCombatLockdown, _G.GetBuildInfo, _G.C_Item, _G.C_Spell = nil, nil, nil, nil
  _G.UnitClass, _G.UnitLevel, _G.C_Map, _G.C_AddOns = nil, nil, nil, nil
end

do
  local ns = loadConsumables()
  ns.db = {}
  local Scan = ns.consumables.Scan
  _G.GetMacroIndexByName = function(name)
    return 0
  end
  _G.GetNumMacros = function()
    return 0, 0
  end
  _G.CreateMacro = function(name, icon, body)
    return 1
  end
  _G.InCombatLockdown = function()
    return true
  end
  _G.GetBuildInfo = function()
    return "Forever", "1.60.1", "16001", 16001
  end
  _G.C_Item = {
    GetItemCount = function(id)
      return 5
    end,
    GetItemInfo = function(id)
      return nil
    end,
  }
  _G.C_Spell = {}
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.UnitLevel = function()
    return 80
  end
  _G.C_Map = nil
  _G.C_AddOns = nil
  check("combat defers the rebuild", Scan.refresh() == false)
  _G.GetMacroIndexByName, _G.GetNumMacros, _G.CreateMacro = nil, nil, nil
  _G.InCombatLockdown, _G.GetBuildInfo, _G.C_Item, _G.C_Spell = nil, nil, nil, nil
  _G.UnitClass, _G.UnitLevel, _G.C_Map, _G.C_AddOns = nil, nil, nil, nil
end

do
  local ns = loadConsumables()
  ns.db = {}
  local Scan = ns.consumables.Scan
  local updated = {}
  _G.GetMacroIndexByName = function(name)
    return 7
  end
  _G.GetNumMacros = function()
    return 1, 0
  end
  _G.CreateMacro = function(name, icon, body)
    return 8
  end
  _G.EditMacro = function(index, name, icon, body)
    updated[name] = body
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetBuildInfo = function()
    return "Forever", "1.60.1", "16001", 16001
  end
  _G.C_Item = {
    GetItemCount = function(id)
      return 2
    end,
    GetItemInfo = function(id)
      return "n", "l", 1, 5, 1
    end,
  }
  _G.C_Spell = {}
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.UnitLevel = function()
    return 80
  end
  _G.C_Map = nil
  _G.C_AddOns = {
    IsAddOnLoaded = function(name)
      return name == "MegaMacro"
    end,
  }
  _G.MegaMacro = {
    Macros = { { DisplayName = "AutoPotion" } },
    UpdateMacro = function(macro, text)
      updated.mega = text
    end,
  }
  Scan.init()
  Scan.refresh()
  check("megamacro receives the text", updated.mega ~= nil)
  _G.GetMacroIndexByName, _G.GetNumMacros, _G.CreateMacro, _G.EditMacro = nil, nil, nil, nil
  _G.InCombatLockdown, _G.GetBuildInfo, _G.C_Item, _G.C_Spell = nil, nil, nil, nil
  _G.UnitClass, _G.UnitLevel, _G.C_Map, _G.C_AddOns, _G.MegaMacro = nil, nil, nil, nil, nil
end

do
  local ns = loadConsumables()
  ns.db = {}
  local Scan = ns.consumables.Scan
  Scan.init()
  check("init creates the frame", Scan.frame ~= nil)
  Scan.setEnabled(false)
  local empty = true
  for _ in pairs(Scan.frame.events) do
    empty = false
  end
  check("disabling clears events", empty == true)
  ns.db.modules = { consumables = { enabled = true } }
  Scan.setEnabled(true)
  check("enabling registers bag changes", Scan.frame.events["BAG_UPDATE_DELAYED"] == true)
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local base = stubCtx(ns, {
    counts = { [19013] = 2, [13446] = 5 },
    known = {},
    spellName = function(id)
      return nil
    end,
  })
  local text = Build.macroText("potion", base)
  check("healthstones lead with plain reset", text:find("reset=combat item:19013", 1, true) ~= nil)
  local bg = stubCtx(ns, { counts = { [17348] = 1, [13446] = 1 }, battleground = "pvp" })
  check(
    "battleground draughts lead in pvp",
    Build.macroText("potion", bg):find("item:17348, item:13446", 1, true) ~= nil
  )
end

do
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local ctx = stubCtx(ns, { counts = { [13444] = 3, [2287] = 1 } })
  check("mana picks one item", Build.macroText("mana", ctx) == "#showtooltip\n/use item:13444")
  local none = stubCtx(ns, { counts = {} })
  check("empty mana stays a bare showtooltip", Build.macroText("mana", none) == "#showtooltip\n")
  local food = stubCtx(ns, { counts = { [1113] = 2 } })
  check("food uses at-player", Build.macroText("food", food) == "#showtooltip\n/use [@player] item:1113")
  local drink = stubCtx(ns, { counts = { [8079] = 1 } })
  check("drink uses at-player", Build.macroText("drink", drink) == "#showtooltip\n/use [@player] item:8079")
  local band = stubCtx(ns, { counts = { [14529] = 4 }, firstAid = 300, rapidRegenKnown = true })
  band.spellName = function(id)
    return "Spell" .. tostring(id)
  end
  local withSpell = Build.macroText("bandage", band)
  check(
    "bandage spell plus item casts in order",
    withSpell:find("/castsequence %[@player%] reset=combat/180", 1) ~= nil
      and withSpell:find("item:14529", 1, true) ~= nil
  )
  local noSpell = stubCtx(ns, { counts = { [14529] = 4 }, firstAid = 300, rapidRegenKnown = false })
  check(
    "bandage alone uses at-player",
    Build.macroText("bandage", noSpell) == "#showtooltip\n/use [@player] item:14529"
  )
  local bare = stubCtx(ns, { counts = {} })
  check("empty bandage stays bare", Build.macroText("bandage", bare) == "#showtooltip\n")
end

do -- The toggle is the whole interface: RowChanged stays headless-safe
  local ns = loadConsumables()
  ns.db = {}
  check("row change applies headless", pcall(ns.consumables.RowChanged, "anything") == true)
  check("enabled flip applies headless", pcall(ns.consumables.RowChanged, "enabled") == true)
end

do -- describe stays quiet on empty bags, names the pick with its count
  local ns = loadConsumables()
  local Build = ns.consumables.Build
  local empty = stubCtx(ns, { counts = {} })
  check("describe stays quiet with nothing", #Build.describe("mana", empty) == 0)
  local full = stubCtx(ns, {
    counts = { [13444] = 3 },
    itemName = function(id)
      return "Item" .. tostring(id)
    end,
    itemIcon = function(id)
      return 134330
    end,
  })
  local lines = Build.describe("mana", full)
  check(
    "describe lists the mana pick with its count",
    #lines == 1 and lines[1].text == "Item13444" and lines[1].count == 3
  )
end

-- Inventory.lua: Syndicator-first bag reads, Blizzard fallback
do
  local ns = loadCore()
  _G.Syndicator = {
    API = {
      IsReady = function()
        return true
      end,
      IsBagEventPending = function()
        return false
      end,
      GetCurrentCharacter = function()
        return "Me-Realm"
      end,
      GetByCharacterFullName = function(name)
        assert(name == "Me-Realm")
        return {
          bags = {
            [1] = {
              { itemLink = "|cffffffff|Hitem:13446::::::::70:::::|h[Major Healing Potion]|h|r" },
              { itemLink = "|cffffffff|Hitem:13446::::::::70:::::|h[Major Healing Potion]|h|r" },
              {},
            },
            [2] = {
              { itemLink = "|cff0070dd|Hitem:3827::::::::70:::::|h[Mana Potion]|h|r" },
              { itemLink = "|cffffffff|Hspell:133:::::::::|h[Fireball]|h|r" },
            },
            [6] = {
              { itemLink = "|cffffffff|Hitem:13446::::::::70:::::|h[Major Healing Potion]|h|r" },
            },
          },
        }
      end,
    },
  }
  local links = ns.inventory.BagLinks()
  check("bag links collect every link slot", #links == 4)
  local counts = ns.inventory.Counts()
  check("cache counts item ids", counts[13446] == 2 and counts[3827] == 1)
  check("non-item links count nowhere", counts[133] == nil)
  check("bags past the fifth stay out of the cache", counts[13446] == 2)
  _G.Syndicator = nil
end

-- Inventory.lua: a missing, stale, or throwing guest answers nil
do
  local ns = loadCore()
  check("no guest reads as unavailable", ns.inventory.Available() == false)
  check("no guest answers no links", ns.inventory.BagLinks() == nil)
  check("no guest answers no counts", ns.inventory.Counts() == nil)
  _G.Syndicator = {
    API = {
      IsReady = function()
        return false
      end,
      IsBagEventPending = function()
        return false
      end,
    },
  }
  check("not ready answers no links", ns.inventory.BagLinks() == nil)
  _G.Syndicator = {
    API = {
      IsReady = function()
        return true
      end,
      IsBagEventPending = function()
        return true
      end,
      GetCurrentCharacter = function()
        return "Me"
      end,
      GetByCharacterFullName = function()
        return { bags = {} }
      end,
    },
  }
  check("a pending cache answers no links", ns.inventory.BagLinks() == nil)
  _G.Syndicator = {
    API = {
      IsReady = function()
        error("boom")
      end,
      IsBagEventPending = function()
        error("boom")
      end,
      GetCurrentCharacter = function()
        error("boom")
      end,
      GetByCharacterFullName = function()
        error("boom")
      end,
    },
  }
  check("a throwing guest answers no links", ns.inventory.BagLinks() == nil)
  check("a throwing guest answers no counts", ns.inventory.Counts() == nil)
  _G.Syndicator = {
    API = {
      IsReady = function()
        return true
      end,
      IsBagEventPending = function()
        return false
      end,
      GetCurrentCharacter = function()
        return 42
      end,
      GetByCharacterFullName = function()
        return "nope"
      end,
    },
  }
  check("odd shapes answer no links", ns.inventory.BagLinks() == nil)
  _G.Syndicator = nil
end

-- Inventory.lua: Auctionator documented v1 prices, graceful nil
do
  local ns = loadCore()
  check("no Auctionator answers no price", ns.inventory.AuctionPriceByItemID(13446) == nil)
  check("no Auctionator answers no link price", ns.inventory.AuctionPriceByItemLink("item:13446") == nil)
  check("price line rejects junk", ns.inventory.PriceLine(nil) == nil and ns.inventory.PriceLine(0) == nil)
  check("price line formats copper", ns.inventory.PriceLine(56) == "56c")
  check("price line formats silver", ns.inventory.PriceLine(3456) == "34s 56c")
  check("price line formats gold", ns.inventory.PriceLine(123456) == "12g 34s 56c")
  local seenCaller = nil
  _G.Auctionator = {
    API = {
      v1 = {
        GetAuctionPriceByItemID = function(caller, id)
          seenCaller = caller
          if id == 13446 then
            return 123456
          end
          return nil
        end,
        GetAuctionPriceByItemLink = function(caller, link)
          seenCaller = caller
          if type(link) == "string" and link:find("13446", 1, true) then
            return 500
          end
          return nil
        end,
      },
    },
  }
  _G.C_AddOns = {
    IsAddOnLoaded = function(name)
      return name == "Auctionator"
    end,
  }
  check("auction price by id answers copper", ns.inventory.AuctionPriceByItemID(13446) == 123456)
  check("auction price uses the VocUI caller id", seenCaller == "VocUI")
  check("auction price by link answers copper", ns.inventory.AuctionPriceByItemLink("item:13446") == 500)
  check("unscanned item answers no price", ns.inventory.AuctionPriceByItemID(99999) == nil)
  check("junk ids answer no price", ns.inventory.AuctionPriceByItemID("13446") == nil)
  check("a priced read marks Auctionator used", ns.guests.Status("Auctionator") == "Active")
  _G.Auctionator = {
    API = {
      v1 = {
        GetAuctionPriceByItemID = function()
          error("boom")
        end,
      },
    },
  }
  check("a throwing Auctionator answers no price", ns.inventory.AuctionPriceByItemID(13446) == nil)
  _G.Auctionator = { API = {} }
  check("a shapeless Auctionator answers no price", ns.inventory.AuctionPriceByItemID(13446) == nil)
  _G.Auctionator, _G.C_AddOns = nil, nil
end

-- Consumables Scan.counts: settled cache first, Blizzard fallback
do
  local ns = loadConsumables()
  _G.Syndicator = {
    API = {
      IsReady = function()
        return true
      end,
      IsBagEventPending = function()
        return false
      end,
      GetCurrentCharacter = function()
        return "Me-Realm"
      end,
      GetByCharacterFullName = function()
        return {
          bags = {
            [1] = {
              { itemLink = "|cffffffff|Hitem:13446::::::::70:::::|h[Major Healing Potion]|h|r" },
              { itemLink = "|cffffffff|Hitem:13446::::::::70:::::|h[Major Healing Potion]|h|r" },
            },
          },
        }
      end,
    },
  }
  _G.C_AddOns = {
    IsAddOnLoaded = function()
      return true
    end,
  }
  local queried = {}
  _G.C_Item = {
    GetItemCount = function(id)
      queried[#queried + 1] = id
      return 0
    end,
  }
  local out = ns.consumables.Scan.counts({ 13446, 99999 })
  check("cache answers without per-item queries", out[13446] == 2 and out[99999] == nil and #queried == 0)
  check("cache use marks Syndicator used", ns.guests.Status("Syndicator") == "Active")
  _G.Syndicator, _G.C_AddOns, _G.C_Item = nil, nil, nil
end

-- Consumables Scan.counts: Blizzard answers without the guest
do
  local ns = loadConsumables()
  _G.C_Item = {
    GetItemCount = function(id)
      return id == 7 and 3 or 0
    end,
  }
  local out = ns.consumables.Scan.counts({ 7, 8 })
  check("blizzard counts answer without the guest", out[7] == 3 and out[8] == nil)
  check("an unread guest reads not loaded", ns.guests.Status("Syndicator") == "not loaded")
  _G.C_Item = nil
end

-- XP module: the estimator, the readers, and the bar wiring
local XP = {
  "modules/xp/Xp.lua",
  "modules/xp/Estimate.lua",
  "modules/xp/Modes.lua",
  "modules/xp/Bar.lua",
}
local function loadXp()
  local ns = loadCore()
  for _, file in ipairs(XP) do
    assert(loadfile(file))("VocUI", ns)
  end
  return ns
end

do -- descriptor: the module contract, read straight off the registry
  local ns = loadXp()
  local d = ns.xp.descriptor
  check("xp descriptor names the module", d.name == "xp" and d.title == "Experience")
  check("xp toggle reads as a job", d.toggle == "XP Bar" and type(d.job) == "string")
  check("xp defaults on with a leveled page", d.default == true and d.section == "Leveling")
  check(
    "xp descriptor wires the core",
    type(d.opts) == "function"
      and type(d.defaults) == "table"
      and type(d.RowChanged) == "function"
      and type(d.init) == "function"
      and type(d.Slash) == "function"
  )
  local all = ns.modules.GetAll()
  check("xp registers itself", all[#all].name == "xp")
end

do -- defaults: baked behavior, validated on read
  local ns = loadXp()
  local o = ns.xp.opts()
  check(
    "xp defaults bake the product",
    o.enabled == true and o.shown == true and o.hideDefault == true and o.repMode == true
  )
  check(
    "xp defaults stay quiet",
    o.locked == false and o.followLatest == false and o.alwaysShow == false and o.announce == "off"
  )
  check(
    "xp defaults name the readouts",
    o.density == "standard" and o.display == "auto" and o.goal == "" and o.repPin == 0
  )
  check("xp anchors below center", o.point == "BOTTOM" and o.x == 0 and o.y == 100)
  ns.db.modules.xp.point = "NOWHERE"
  ns.db.modules.xp.announce = "yell"
  ns.db.modules.xp.density = "ultra"
  ns.db.modules.xp.display = "sideways"
  local fixed = ns.xp.opts()
  check(
    "xp repairs bad option words",
    fixed.point == "BOTTOM" and fixed.announce == "off" and fixed.density == "standard" and fixed.display == "auto"
  )
  check("xp density reads valid only", ns.xp.density() == "standard")
  check("xp display reads valid only", ns.xp.display() == "auto")
end

do -- help: every line on the /vui xp grammar, usage on a typo
  local ns = loadXp()
  for _, line in ipairs(ns.xp.HELP) do
    check("help line on the xp grammar: " .. line, line:sub(1, 7) == "/vui xp")
  end
  local said = capturePrint(function()
    ns.xp.Slash("bogus")
  end)
  check("a typo teaches instead of acting", said[1] == "|cff66ccffVocUI|r: xp commands")
  local periods = false
  for _, line in ipairs(ns.xp.HELP) do
    if line:sub(-1) == "." then
      periods = true
    end
  end
  check("help lines never end in a period", not periods)
end

do -- slash: free-text options apply live, typos teach
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  capturePrint(function()
    ns.xp.init()
  end)
  local said = capturePrint(function()
    ns.xp.Slash("density")
  end)
  check("density reports the default", said[1] == "|cff66ccffVocUI|r: bar text standard (minimal, standard, or full)")
  capturePrint(function()
    ns.xp.Slash("density full")
  end)
  check("density sets a valid word", ns.xp.opts().density == "full")
  capturePrint(function()
    ns.xp.Slash("density bogus")
  end)
  check("density keeps a bad word out", ns.xp.opts().density == "full")
  capturePrint(function()
    ns.xp.Slash("goal 50")
  end)
  check("goal sets a level number", ns.xp.opts().goal == "50" and ns.xp.goalTarget() == 50)
  local goalSaid = capturePrint(function()
    ns.xp.Slash("goal")
  end)
  check("goal reports itself", goalSaid[1] == "|cff66ccffVocUI|r: goal 50")
  capturePrint(function()
    ns.xp.Slash("goal clear")
  end)
  check("goal clears", ns.xp.opts().goal == "" and ns.xp.goalTarget() == nil)
  local badGoal = capturePrint(function()
    ns.xp.Slash("goal soon")
  end)
  check("goal teaches a bad number", badGoal[1] == "|cff66ccffVocUI|r: goal takes a level or rank number, or clear")
  capturePrint(function()
    ns.xp.Slash("announce party")
  end)
  check("announce sets a channel", ns.xp.announceChannel() == "party")
  capturePrint(function()
    ns.xp.Slash("display honor")
  end)
  check("display pins a bar", ns.xp.display() == "honor")
  local badDisplay = capturePrint(function()
    ns.xp.Slash("display sideways")
  end)
  check("display teaches a bad pin", badDisplay[1]:find("auto, xp, rep, or honor", 1, true) ~= nil)
  capturePrint(function()
    ns.xp.Slash("display auto")
  end)
end

do -- announce routing: quiet by default, validated and deferred
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  check("dings stay local by default", ns.xp.announce("Ding 2") == "off")
  check("no group means no route", ns.xp.sendRouted("party", "Ding 2") == "unavailable")
  _G.IsInGuild = function()
    return true
  end
  local sent = {}
  _G.C_ChatInfo = {
    SendChatMessage = function(text, chatType)
      sent[#sent + 1] = chatType .. ":" .. text
      return true
    end,
  }
  ns.db.modules.xp.announce = "guild"
  check("guild routes when joinable", ns.xp.announce("Ding 2") == "sent")
  check("guild carries the bare fact", sent[1] == "GUILD:Ding 2")
  _G.IsInGuild = nil
  _G.C_ChatInfo = nil
  check("guild without a guild is unavailable", ns.xp.sendRouted("guild", "Ding 2") == "unavailable")
  _G.IsInGroup = function()
    return true
  end
  _G.LE_PARTY_CATEGORY_HOME = 1
  _G.LE_PARTY_CATEGORY_INSTANCE = 2
  check("home group routes PARTY", ns.xp.groupCategory() == "PARTY")
  _G.IsInGroup = nil
  _G.LE_PARTY_CATEGORY_HOME, _G.LE_PARTY_CATEGORY_INSTANCE = nil, nil
end

do -- announce deferral and the taint watch
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  ns.db.modules.xp.announce = "party"
  _G.IsInGroup = function()
    return true
  end
  local sent = {}
  _G.C_ChatInfo = {
    SendChatMessage = function(text, chatType)
      sent[#sent + 1] = chatType
      return true
    end,
  }
  _G.InCombatLockdown = function()
    return true
  end
  check("combat defers the routed copy", ns.xp.announce("Ding 3") == "deferred" and #sent == 0)
  check("combat holds the flush", ns.xp.flushAnnounce() == false)
  _G.InCombatLockdown = function()
    return false
  end
  check("regen releases the copy", ns.xp.flushAnnounce() == true and sent[1] == "PARTY")
  ns.xp.onActionBlocked("Other", "SendChatMessage")
  check("other addons never blame us", ns.xp.lastBlock == nil)
  ns.xp.onActionBlocked("VocUI", "SendChatMessage")
  check("our own block is recorded", ns.xp.lastBlock == "SendChatMessage")
  _G.IsInGroup, _G.C_ChatInfo, _G.InCombatLockdown = nil, nil, nil
end

do -- estimator: windows, statuses, and the ETA basis
  local ns = loadXp()
  local function tracker()
    return ns.xp.newTracker(0)
  end
  local tr = tracker()
  check("empty awards add nothing", ns.xp.addAward(tr, 0, 0) == false)
  check("negative awards add nothing", ns.xp.addAward(tr, 10, -5) == false)
  check("awards land in the window", ns.xp.addAward(tr, 100, 60) == true)
  local d, g = ns.xp.observe(tr, 100)
  check("observation spans session start", d == 100 and g == 60)
  local _, g2 = ns.xp.observe(tr, 700)
  check("old awards expire past the window", g2 == 0)
  local edge = tracker()
  ns.xp.addAward(edge, 0, 50)
  local _, g3 = ns.xp.observe(edge, 600)
  check("session-start stamps are boundaries", g3 == 0)
  local est = ns.xp.estimate(tracker(), 10, { level = 1, xp = 0, req = 100, capped = false }, false)
  check("early data collects", est.status == "collecting" and est.xpPerHour == 0)
  local paused = ns.xp.estimate(tracker(), 100, nil, true)
  check("pause wins over everything", paused.status == "paused")
  local capped = ns.xp.estimate(tracker(), 100, { level = 60, xp = 0, req = 1, capped = true }, false)
  check("cap reads max level", capped.status == "capped")
  local unknown = ns.xp.estimate(tracker(), 100, nil, false)
  check("unknown snapshots are unavailable", unknown.status == "unavailable")
  local full = tracker()
  ns.xp.addAward(full, 650, 600)
  ns.xp.addAward(full, 690, 600)
  local ready = ns.xp.estimate(full, 700, { level = 1, xp = 0, req = 3600, capped = false }, false)
  check("steady gains read ready", ready.status == "ready" and ready.xpPerHour == 7200)
  check("full windows ETA the remainder", ready.etaSeconds == 1800)
  local etaTr = ns.xp.newTracker(0, ns.xp.ETA_WINDOW)
  ns.xp.addAward(etaTr, 300, 3600)
  check("the longer basis matches the rate", ns.xp.etaSeconds(etaTr, 1100, 3600) == 900)
  local quiet = tracker()
  ns.xp.addAward(quiet, 800, 3600)
  local idle = ns.xp.estimate(quiet, 1300, { level = 1, xp = 0, req = 7200, capped = false }, false)
  check("quiet full windows read idle", idle.status == "idle")
end

do -- snapshots and gains: exact deltas, honest resyncs
  local ns = loadXp()
  local good = { level = 10, xp = 100, req = 1000, capped = false }
  check("snapshots validate", ns.xp.validateSnapshot(good) == true)
  check("wrong types never validate", ns.xp.validateSnapshot({ level = 10 }) == false)
  check("same-level gains are exact", ns.xp.gain(good, { level = 10, xp = 250, req = 1000, capped = false }) == 150)
  check("level-ups carry the remainder", ns.xp.gain(good, { level = 11, xp = 50, req = 1200, capped = false }) == 950)
  check(
    "losses resync instead of awarding",
    ns.xp.gain(good, { level = 10, xp = 50, req = 1000, capped = false }) == nil
  )
  check("multi-level jumps resync", ns.xp.gain(good, { level = 12, xp = 0, req = 1, capped = false }) == nil)
  check("gains to cap resync", ns.xp.gain(good, { level = 60, xp = 0, req = 1, capped = true }) == nil)
end

do -- format: compact bars, exact tooltips, honest ETAs
  local ns = loadXp()
  check("millions compact", ns.xp.fmt(1500000) == "1.5m")
  check("thousands compact", ns.xp.fmt(144000) == "144k")
  check("small counts stay whole", ns.xp.fmt(42) == "42")
  check("tooltips comma-separate", ns.xp.commas(125400) == "125,400")
  check("bad numbers read as a dash", ns.xp.commas(nil) == "-")
  check("fresh gains read just now", ns.xp.ago(5) == "just now")
  check("minutes ago", ns.xp.ago(150) == "2m ago")
  check("sub-minute ETAs read under a minute", ns.xp.formatEta(30) == "<1m")
  check("hour ETAs stay compact", ns.xp.formatEta(5400) == "1h30m")
  check("bar ETAs breathe", ns.xp.formatEtaLong(5400) == "1h 30m")
  check("bad ETAs read as a dash", ns.xp.formatEta(nil) == "-")
  local est = { status = "ready", xpPerHour = 144000, etaSeconds = 1500, unit = nil }
  check("titles pair pace and ETA", ns.xp.titleText(est) == "144k XP/hr · 25m")
  check("bars join with a dash", ns.xp.barText(est) == "144k XP/hr - 25m")
  local collecting = { status = "collecting", xpPerHour = nil, etaSeconds = nil }
  check("no pace reads collecting", ns.xp.titleText(collecting) == "Collecting data")
  check("paused reads paused", ns.xp.titleText({ status = "paused" }) == "Paused")
  check("rep rates name rep", ns.xp.rateSuffix("Rep") == " Rep/hr")
  check("rank rates name points", ns.xp.rateSuffix("Rank") == " Rank pts/hr")
  check(
    "progress lines name the level",
    ns.xp.progressLine({ level = 10, xp = 45000, req = 100000, capped = false }) == "Level 10 · 45,000 / 100,000 (45%)"
  )
  check("rested rows name the reach", (ns.xp.restedText(300, 1000) or ""):find("300 XP %(30%%%)", 1) ~= nil)
  check("no rested means no row", ns.xp.restedText(0, 1000) == nil)
end

do -- segments: stacked overlays, hard edges, honest overflow
  local ns = loadXp()
  local snap = { level = 10, xp = 45000, req = 100000, capped = false }
  local seg = ns.xp.barSegments(snap, 30000, 10000)
  check("progress fractions read", math.abs(seg.progress - 0.45) < 1e-9)
  check("quest XP stacks first", math.abs(seg.questEnd - 0.55) < 1e-9)
  check("rested reach stacks last", math.abs(seg.restedEnd - 0.85) < 1e-9)
  check("no overflow mid-level", seg.restedOverflow == false)
  local over = ns.xp.barSegments(snap, 90000, 0)
  check("overflow reads native-semantics", over.restedOverflow == true and over.restedEnd == 1)
  check("capped snapshots have no bar", ns.xp.barSegments({ level = 60, xp = 0, req = 1, capped = true }, 0, 0) == nil)
  check("unknown snapshots have no bar", ns.xp.barSegments(nil, 0, 0) == nil)
  local o = { alwaysShow = false }
  local est = { status = "ready", xpPerHour = 144000, etaSeconds = 1500 }
  check("minimal is percent only", ns.xp.xpLabel({ alwaysShow = false }, est, snap, seg) ~= nil)
  ns.db = { modules = { xp = { density = "minimal" } } }
  check("minimal label is percent", ns.xp.xpLabel(o, est, snap, seg) == "45%")
  ns.db.modules.xp.density = "full"
  local full = ns.xp.xpLabel(o, est, snap, seg)
  check("full adds exact numbers", full:find("45k/100k", 1, true) ~= nil)
  ns.db = nil
end

do -- rep and rank math: every kind normalizes, gains stay exact
  local ns = loadXp()
  local fd = {
    factionID = 7,
    name = "Court",
    reaction = 5,
    currentReactionThreshold = 12000,
    nextReactionThreshold = 21000,
    currentStanding = 15000,
  }
  check("faction rows validate", ns.xp.validRepRow(fd) == true)
  check("headers without rep do not", ns.xp.validRepRow({ factionID = 8, name = "H", isHeader = true }) == false)
  local standing = ns.xp.repStandardProgress(fd)
  check("standing reads in-level", standing.have == 3000 and standing.need == 9000)
  local cappedFd = {
    factionID = 7,
    name = "Court",
    reaction = 8,
    currentReactionThreshold = 0,
    nextReactionThreshold = 999,
    currentStanding = 999,
  }
  check("exalted caps", ns.xp.repStandardProgress(cappedFd).capped == true)
  local renownFd = { factionID = 9, name = "Wardens", currentStanding = 1000 }
  local renown = ns.xp.repRenownProgress(renownFd, { renownLevel = 4, renownLevelThreshold = 2500 }, false)
  check("renown reads raw", renown.have == 1000 and renown.need == 2500 and renown.level == 4)
  local maxRenown = ns.xp.repRenownProgress(renownFd, { renownLevel = 10, renownLevelThreshold = 2500 }, true)
  check("max renown caps", maxRenown.capped == true)
  local paragon = ns.xp.repParagonProgress(fd, 32500, 10000, false)
  check("paragon reads the cycle", paragon.have == 2500 and paragon.capped == false)
  local pending = ns.xp.repParagonProgress(fd, 32500, 10000, true)
  check("pending rewards pin full", pending.have == 10000 and pending.pending == true)
  local friendFd = { factionID = 11, name = "Nomi" }
  local friend = ns.xp.repFriendshipProgress(
    friendFd,
    { reaction = "Best Friend", reactionThreshold = 0, nextThreshold = 8400, standing = 4200 },
    { currentLevel = 3 }
  )
  check("friendship reads ranks", friend.have == 4200 and friend.level == 3)
  local bestFriend = ns.xp.repFriendshipProgress(
    friendFd,
    { reaction = "Best Friend", nextThreshold = nil },
    { currentLevel = 6 }
  )
  check("max friendship caps", bestFriend.capped == true)
  local after = { id = 7, kind = "standing", level = 5, have = 1000, need = 9000, capped = false }
  local before = { id = 7, kind = "standing", level = 5, have = 500, need = 9000, capped = false }
  check("rep gains are exact", ns.xp.repGain(before, after) == 500)
  local rankUp = {
    id = 7,
    kind = "standing",
    level = 6,
    levelLabel = "Honored",
    have = 200,
    need = 9000,
    capped = false,
    name = "Court",
  }
  check("rank-ups carry over", ns.xp.repGain(before, rankUp) == 8700)
  local stranger = { id = 8, kind = "standing", level = 5, have = 1000, need = 9000, capped = false }
  check("faction swaps resync", ns.xp.repGain(before, stranger) == nil)
  local parBefore = { id = 7, kind = "paragon", raw = 32000 }
  local parAfter = { id = 7, kind = "paragon", raw = 32500 }
  check("paragon gains read lifetime", ns.xp.repGain(parBefore, parAfter) == 500)
  check("rep labels name the faction", ns.xp.repBarLabel(standing):find("Court", 1, true) ~= nil)
  check("untracked labels guide", ns.xp.repBarLabel(nil) == "No faction tracked")
  check("stats name the next rank", (ns.xp.repStatsLine(standing) or ""):find("Honored", 1, true) ~= nil)
  local hBefore = { level = 2, have = 100, need = 500, kind = "rank", capped = false }
  local hAfter = { level = 2, have = 300, need = 500, kind = "rank", capped = false }
  check("rank gains are exact", ns.xp.honorGain(hBefore, hAfter) == 200)
  check(
    "rank-ups announce",
    ns.xp.honorLevelMessage(hBefore, { level = 3, have = 0, need = 500, kind = "rank", capped = false }) == "rank 3"
  )
  check("rank bars name the rank", ns.xp.honorBarLabel(hAfter):find("Rank 2", 1, true) ~= nil)
  check("faction rank-ups announce", ns.xp.repRankMessage(before, rankUp) == "rank up with Court: honored")
  check(
    "paragon rewards announce",
    ns.xp.repRankMessage(
      { id = 7, kind = "paragon", pending = false },
      { id = 7, kind = "paragon", pending = true, name = "Court" }
    ) == "paragon reward ready with Court"
  )
end

do -- goal lines: honest approximations, cleared on arrival
  local ns = loadXp()
  ns.db = { modules = { xp = { goal = "50" } } }
  local snap = { level = 10, xp = 45000, req = 100000, capped = false }
  local est = { status = "ready", xpPerHour = 144000, etaSeconds = 1500, remainingXp = 55000 }
  local line = ns.xp.goalLineXP(snap, est, 0, 0)
  check("goal lines name the target", (line or ""):find("Goal 50", 1, true) ~= nil)
  local banked = ns.xp.goalLineXP(snap, est, 20000, 2)
  check("goal lines count turn-ins", (banked or ""):find("turn-ins", 1, true) ~= nil)
  local progress = {
    kind = "standing",
    level = 5,
    levelLabel = "Honored",
    have = 3000,
    need = 9000,
    capped = false,
    name = "Court",
  }
  local repLine = ns.xp.goalLineRep(progress, est)
  check("rep goals name the rank", (repLine or ""):find("Goal", 1, true) ~= nil)
  check("paragon never takes a goal", ns.xp.goalLineRep({ kind = "paragon", capped = false }, est) == nil)
  local cleared = capturePrint(function()
    ns.xp.checkGoalReachedXP({ level = 50, xp = 0, req = 100000, capped = false })
  end)
  check("reached goals clear with a fact", ns.xp.opts().goal == "" and cleared[1]:find("goal reached", 1, true) ~= nil)
  ns.db.modules.xp.goal = "6"
  local repCleared = capturePrint(function()
    ns.xp.checkGoalReachedRep({ kind = "standing", level = 6, name = "Court", capped = false })
  end)
  check("reached rep goals clear", ns.xp.opts().goal == "" and #repCleared == 1)
  ns.db = nil
end

do -- aura readers: live effects list, missing effects hint
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  check("the registry ships forever entries only", #ns.xp.REGISTRY == 2)
  local noAura = ns.xp.bonusLines("xp")
  check("no aura means no bonus", #noAura == 0)
  local missing = ns.xp.missingLines("xp")
  check(
    "missing effects name their fix",
    #missing == 2 and missing[1]:find("cooked food with +5% kill XP", 1, true) ~= nil
  )
  _G.C_UnitAuras = {
    GetAuraDataBySpellName = function(unit, spellName)
      if spellName == "Well Fed" then
        return { expirationTime = 1000 }
      end
      return nil
    end,
  }
  _G.GetTime = function()
    return 900
  end
  local fed = ns.xp.bonusLines("xp")
  check("live buffs list with time", #fed == 1 and fed[1]:find("+5% Well Fed", 1, true) ~= nil)
  local stillMissing = ns.xp.missingLines("xp")
  check("live buffs leave the missing list", #stillMissing == 1 and stillMissing[1]:find("Well-Rested", 1, true) ~= nil)
  _G.IsInInstance = function()
    return true
  end
  local blind = ns.xp.missingLines("xp")
  check("instances scan instead of guessing", #blind == 1 and blind[1]:find("unavailable in instances", 1, true) ~= nil)
  _G.C_UnitAuras, _G.GetTime, _G.IsInInstance = nil, nil, nil
end

do -- quest, rested, and combat signals read guarded
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  check("no quest API means no overlay", ns.xp.scanQuestXp() == 0)
  check("no exhaustion API means no rested", ns.xp.restedAmount() == nil)
  local selected, log = 0, {}
  _G.C_QuestLog = {
    GetNumQuestLogEntries = function()
      return 2
    end,
    GetInfo = function(i)
      if i == 1 then
        return { questID = 7 }
      end
      return { isHeader = true }
    end,
    ReadyForTurnIn = function(id)
      return id == 7
    end,
    GetSelectedQuest = function()
      return selected
    end,
    SetSelectedQuest = function(id)
      selected = id
      log[#log + 1] = id
    end,
  }
  _G.GetQuestLogRewardXP = function()
    return 250
  end
  local banked, ready = ns.xp.scanQuestXp()
  check("ready quests bank their payout", banked == 250 and ready == 1)
  check("an empty selection stays on the ready quest", selected == 7 and #log == 1)
  selected = 5
  ns.xp.scanQuestXp()
  check("the scan restores the selection", selected == 5 and log[#log] == 5)
  _G.C_QuestLog, _G.GetQuestLogRewardXP = nil, nil
  _G.GetXPExhaustion = function()
    return 500
  end
  check("rested reads the pool", ns.xp.restedAmount() == 500)
  _G.IsXPUserDisabled = function()
    return true
  end
  check("disabled XP hides rested", ns.xp.restedAmount() == nil)
  _G.GetXPExhaustion, _G.IsXPUserDisabled = nil, nil
  check("no combat API reads calm", ns.xp.inCombat() == false and ns.xp.inBattleground() == false)
  _G.InCombatLockdown = function()
    return true
  end
  check("lockdown reads busy", ns.xp.inCombat() == true)
  _G.InCombatLockdown = nil
end

do -- bag hints: food in bags names the fix
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  check("no container API means no food", ns.xp.foodInBags() == false)
  _G.C_Container = {
    GetContainerNumSlots = function()
      return 1
    end,
    GetContainerItemLink = function()
      return "item:111"
    end,
  }
  _G.C_Item = {
    GetItemInfoInstant = function()
      return nil, nil, nil, nil, nil, 0, 5
    end,
  }
  check("food in bags reads", ns.xp.foodInBags() == true)
  local missing = ns.xp.missingLines("xp")
  check("bagged food names the bags", missing[1]:find("food in bags", 1, true) ~= nil)
  _G.C_Container, _G.C_Item = nil, nil
end

do -- reputation tracking: watched, pinned, and latest gains
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  local watched = {
    factionID = 1,
    name = "Watched",
    reaction = 5,
    currentReactionThreshold = 0,
    nextReactionThreshold = 1000,
    currentStanding = 100,
  }
  _G.C_Reputation = {
    GetWatchedFactionData = function()
      return watched
    end,
    GetFactionDataByID = function(id)
      if id == 1 then
        return watched
      end
      if id == 2 then
        return {
          factionID = 2,
          name = "Pinned",
          reaction = 4,
          currentReactionThreshold = 0,
          nextReactionThreshold = 1000,
          currentStanding = 10,
        }
      end
      return nil
    end,
    GetNumFactions = function()
      return 1
    end,
    GetFactionDataByIndex = function(i)
      if i == 1 then
        return watched
      end
      return nil
    end,
  }
  check("watched factions read live", (ns.xp.readRepProgress(1) or {}).name == "Watched")
  check("missing factions read nil", ns.xp.readRepProgress(99) == nil)
  check("names resolve case-insensitively", ns.xp.findFactionByName("watched") == 1)
  check("unknown names resolve nil", ns.xp.findFactionByName("nobody") == nil)
  local first = ns.xp.resolveRepFaction()
  check("resolution follows watched first", first == 1 and ns.xp.repFollowingWatched() == true)
  ns.db.modules.xp.repPin = 2
  local pinned = ns.xp.resolveRepFaction()
  check("pins win over watched", pinned == 2 and ns.xp.repPinned() == 2)
  ns.db.modules.xp.repPin = 0
  ns.db.modules.xp.followLatest = true
  ns.xp.noteRepGain(1)
  local latest = ns.xp.resolveRepFaction()
  check("follow-latest follows gains", latest == 1)
  check("re-resolution is quiet when nothing moves", ns.xp.maybeSwitchRep() == false)
  _G.C_Reputation = nil
  ns.db = nil
end

do -- rank points and honor currency read guarded
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  check("no major-faction API means no rank", ns.xp.readRankPointsProgress() == nil)
  _G.C_MajorFactions = {
    GetMajorFactionProgressionInfo = function(id)
      if id == 2800 then
        return { renownLevel = 2, renownReputationEarned = 100, renownLevelThreshold = 500 }
      end
      return nil
    end,
  }
  local rank = ns.xp.readRankPointsProgress()
  check("rank reads the sheet faction", rank.level == 2 and rank.have == 100 and rank.need == 500)
  check("no currency API means no line", ns.xp.honorCurrencyLine(100) == nil)
  _G.C_CurrencyInfo = {
    GetCurrencyInfo = function(id)
      if id == 1792 then
        return { quantity = 50 }
      end
      return nil
    end,
  }
  check("currency stocks read", ns.xp.readHonorCurrency() == 50)
  _G.C_MajorFactions, _G.C_CurrencyInfo = nil, nil
end

do -- migration: a standalone VocXP profile carries across once
  local ns = loadXp()
  ns.db = {}
  _G.VocXPDB = { shown = false, point = "TOP", x = 5, density = "full" }
  capturePrint(function()
    ns.xp.init()
  end)
  check("migration keeps the bar's habits", ns.xp.opts().shown == false and ns.xp.opts().point == "TOP")
  check("migration keeps numbers", ns.xp.opts().x == 5 and ns.xp.opts().density == "full")
  ns.db.modules.xp.shown = true
  _G.VocXPDB = { shown = false }
  capturePrint(function()
    ns.xp.init()
  end)
  check("migration never overwrites", ns.xp.opts().shown == true)
  _G.VocXPDB = nil
  ns.db = nil
end

do -- lifecycle: init, toggle, pause, and reset run headless
  local now = 1000
  _G.GetTime = function()
    return now
  end
  _G.UnitXP = function()
    return 100
  end
  _G.UnitXPMax = function()
    return 1000
  end
  _G.UnitLevel = function()
    return 10
  end
  _G.GetMaxPlayerLevel = function()
    return 60
  end
  _G.GetMaxLevelForPlayerExpansion = function()
    return 60
  end
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  local built = #mock.frames
  capturePrint(function()
    ns.xp.init()
  end)
  check("init enters xp mode leveling", ns.xp.getMode() == "xp" and ns.xp.isPaused() == false)
  local frame = mock.frames[built + 1]
  check("init builds one frame", frame ~= nil and frame.scripts.OnEvent ~= nil)
  local hidden = capturePrint(function()
    ns.xp.Slash("")
  end)
  check("bare slash hides the bar", ns.xp.opts().shown == false and hidden[1]:find("hidden", 1, true) ~= nil)
  local locked = capturePrint(function()
    ns.xp.Slash("lock")
  end)
  check("lock says so", ns.xp.opts().locked == true and locked[1]:find("locked", 1, true) ~= nil)
  capturePrint(function()
    ns.xp.Slash("lock")
  end)
  local paused = capturePrint(function()
    ns.xp.Slash("pause")
  end)
  check("pause says so", ns.xp.isPaused() == true and paused[1]:find("paused", 1, true) ~= nil)
  now = 1100
  _G.UnitXP = function()
    return 200
  end
  frame.scripts.OnEvent(frame, "PLAYER_XP_UPDATE")
  check("paused updates award nothing", ns.xp.sessionStats(now).xp == 0)
  capturePrint(function()
    ns.xp.Slash("pause")
  end)
  now = 1200
  _G.UnitXP = function()
    return 300
  end
  frame.scripts.OnEvent(frame, "PLAYER_XP_UPDATE")
  local stats = ns.xp.sessionStats(now)
  check("resumed updates award", stats.xp == 100)
  _G.UnitLevel = function()
    return 11
  end
  local ding = capturePrint(function()
    frame.scripts.OnEvent(frame, "PLAYER_XP_UPDATE")
  end)
  check("dings print once", ding[1]:find("Ding 11", 1, true) ~= nil)
  frame.scripts.OnEvent(frame, "PLAYER_LEVEL_UP")
  local reset = capturePrint(function()
    ns.xp.Slash("reset")
  end)
  check("reset restarts the session", reset[1]:find("session reset", 1, true) ~= nil)
  local diag = capturePrint(function()
    ns.xp.Slash("diag")
  end)
  check("diag dumps the snapshot", diag[1]:find("diag level 11", 1, true) ~= nil)
  ns.db.modules.xp.enabled = false
  local off = capturePrint(function()
    ns.xp.RowChanged("enabled")
  end)
  check("the toggle stops the module", ns.xp.getMode() == "dormant" and off[1]:find("xp module off", 1, true) ~= nil)
  ns.db.modules.xp.enabled = true
  local on = capturePrint(function()
    ns.xp.RowChanged("enabled")
  end)
  check("the toggle restarts the module", on[1]:find("xp module on", 1, true) ~= nil)
  _G.GetTime, _G.UnitXP, _G.UnitXPMax, _G.UnitLevel = nil, nil, nil, nil
  _G.GetMaxPlayerLevel, _G.GetMaxLevelForPlayerExpansion = nil, nil
  ns.db = nil
end

do -- pinned panel: click pins the tooltip open, x closes it, refresh stays live
  local now = 2000
  _G.GetTime = function()
    return now
  end
  _G.UnitXP = function()
    return 100
  end
  _G.UnitXPMax = function()
    return 1000
  end
  _G.UnitLevel = function()
    return 10
  end
  _G.GetMaxPlayerLevel = function()
    return 60
  end
  _G.GetMaxLevelForPlayerExpansion = function()
    return 60
  end
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  local built = #mock.frames
  capturePrint(function()
    ns.xp.init()
  end)
  local frame = mock.frames[built + 1]
  check("pin starts closed", ns.xp.isPinned() == false)
  frame.scripts.OnMouseUp(frame, "LeftButton")
  check("clicking the bar pins the panel open", ns.xp.isPinned() == true)
  local panel = mock.frames[#mock.frames - 1]
  check("pinned panel shows with an x close button", panel ~= nil and panel.shown == true and panel.closeButton ~= nil)
  check("close button reads x", panel.closeButton.label ~= nil and panel.closeButton.label.text == "x")
  check(
    "pinned panel wears native tooltip chrome",
    panel.template == "TooltipBackdropTemplate"
      and panel.strata == "TOOLTIP"
      and panel.title.template == "GameTooltipHeaderText"
  )
  local lines = ns.xp.pinLines()
  check("pinned lines carry the session readout", lines[1] ~= nil and lines[#lines] ~= nil)
  frame.scripts.OnLeave(frame)
  check("leaving the bar keeps the panel open", ns.xp.isPinned() == true and panel.shown == true)
  now = 2100
  _G.UnitXP = function()
    return 250
  end
  frame.scripts.OnEvent(frame, "PLAYER_XP_UPDATE")
  check("pinned panel refreshes live after a gain", ns.xp.refreshPin() == true and ns.xp.sessionStats(now).xp == 150)
  frame.scripts.OnMouseUp(frame, "LeftButton")
  check("clicking the bar again closes the panel", ns.xp.isPinned() == false)
  frame.scripts.OnMouseUp(frame, "LeftButton")
  check("clicking the bar reopens the panel", ns.xp.isPinned() == true)
  panel.closeButton.scripts.OnClick(panel.closeButton)
  check("the x closes the panel", ns.xp.isPinned() == false and panel.shown == false)
  frame.GetPoint = function()
    return "BOTTOM", nil, nil, 0, 0
  end
  frame.scripts.OnMouseDown(frame)
  frame.scripts.OnDragStart(frame)
  frame.GetPoint = function()
    return "BOTTOM", nil, nil, 100, 0
  end
  frame.scripts.OnDragStop(frame)
  frame.scripts.OnMouseUp(frame, "LeftButton")
  check("dragging to move does not toggle the panel", ns.xp.isPinned() == false)
  frame.scripts.OnMouseUp(frame, "LeftButton")
  check("panel opens again before module off", ns.xp.isPinned() == true)
  panel.GetPoint = function()
    return "CENTER", nil, "CENTER", 40, 80
  end
  panel.scripts.OnDragStart(panel)
  panel.points = { "SENTINEL" }
  check(
    "refresh mid-drag leaves the panel anchor alone",
    ns.xp.refreshPin() == true and panel.points[1] == "SENTINEL" and ns.xp.isPinDragging() == true
  )
  panel.scripts.OnDragStop(panel)
  local moved = ns.xp.pinPosition()
  check(
    "dragging the panel moves it free of the bar",
    moved ~= nil and moved.point == "CENTER" and moved.x == 40 and moved.y == 80
  )
  ns.xp.refreshPin()
  check(
    "refresh keeps the dragged position",
    panel.points ~= nil and panel.points[1] == "CENTER" and panel.points[4] == 40
  )
  ns.db.modules.xp.enabled = false
  capturePrint(function()
    ns.xp.RowChanged("enabled")
  end)
  check("turning the module off closes the panel", ns.xp.isPinned() == false)
  _G.GetTime, _G.UnitXP, _G.UnitXPMax, _G.UnitLevel = nil, nil, nil, nil
  _G.GetMaxPlayerLevel, _G.GetMaxLevelForPlayerExpansion = nil, nil
  ns.db = nil
end

do -- rep mode: cap pivots the bar, pins hold it
  _G.GetMaxPlayerLevel = function()
    return 60
  end
  _G.GetMaxLevelForPlayerExpansion = function()
    return 60
  end
  _G.UnitXP = function()
    return 0
  end
  _G.UnitXPMax = function()
    return 100000000
  end
  _G.UnitLevel = function()
    return 60
  end
  _G.C_Reputation = {
    GetWatchedFactionData = function()
      return nil
    end,
    GetNumFactions = function()
      return 0
    end,
  }
  local ns = loadXp()
  ns.db = { modules = { xp = {} } }
  local said = capturePrint(function()
    ns.xp.init()
  end)
  check("cap enters rep mode", ns.xp.getMode() == "rep")
  local announced = false
  for _, line in ipairs(said) do
    if line:find("tracking reputation", 1, true) then
      announced = true
    end
  end
  check("rep mode announces once", announced)
  local off = capturePrint(function()
    ns.xp.Slash("rep")
  end)
  check("rep toggles off to dormant", ns.xp.getMode() == "dormant" and off[1]:find("off", 1, true) ~= nil)
  _G.GetMaxPlayerLevel, _G.GetMaxLevelForPlayerExpansion = nil, nil
  _G.UnitXP, _G.UnitXPMax, _G.UnitLevel, _G.C_Reputation = nil, nil, nil, nil
  ns.db = nil
end

do -- settings: the toggle gathers on the Leveling page
  local ns = loadXp()
  ns.db = {}
  local pages = {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(name)
      return {
        name = name,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
    RegisterVerticalLayoutSubcategory = function(parent, name)
      pages[#pages + 1] = name
      return { name = name }
    end,
    RegisterAddOnSetting = function(page, tag, key, state, vartype, label, default)
      return { tag = tag, key = key }
    end,
    CreateCheckbox = function()
      return {}
    end,
    CreateSlider = function() end,
    CreateSliderOptions = function() end,
    CreateDropdown = function() end,
    CreateControlTextContainer = function() end,
    OpenToCategory = function() end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return { AddInitializer = function() end }
    end,
  }
  ns.xp.init()
  ns.settings.Init()
  local leveled = false
  for _, name in ipairs(pages) do
    if name == "Leveling" then
      leveled = true
    end
  end
  check("xp gathers on a Leveling page", leveled)
  _G.Settings, _G.SettingsPanel = nil, nil
  ns.db = nil
end

-- Ammo module: hunter-only projectile refill
local AMMO = {
  "modules/ammo/Ammo.lua",
  "modules/ammo/Button.lua",
  "modules/ammo/Data.lua",
  "modules/ammo/Scan.lua",
}
local function loadAmmo()
  local ns = loadCore()
  for _, file in ipairs(AMMO) do
    assert(loadfile(file))("VocUI", ns)
  end
  return ns
end

do -- descriptor: the module contract, read straight off the registry
  local ns = loadAmmo()
  local d = ns.ammo.descriptor
  check("ammo descriptor names the module", d.name == "ammo" and d.title == "Ammo")
  check("ammo toggle reads as a job", d.toggle == "Auto Ammo" and type(d.job) == "string")
  check("ammo defaults on with a Gear page", d.default == true and d.section == "Gear")
  check(
    "ammo descriptor wires the core",
    type(d.opts) == "function"
      and type(d.defaults) == "table"
      and type(d.RowChanged) == "function"
      and type(d.init) == "function"
      and type(d.Slash) == "function"
  )
  check("ammo validity hides non-hunters", type(d.IsAvailable) == "function")
  local all = ns.modules.GetAll()
  check("ammo registers itself", all[#all].name == "ammo")
  ns.db = nil
end

do -- validity: hunters only, a missing API reads as not-a-hunter
  local ns = loadAmmo()
  ns.db = {}
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  check("a hunter is available", ns.ammo.IsAvailable() == true)
  _G.UnitClass = function()
    return "Warlock", "WARLOCK"
  end
  check("a warlock is hidden", ns.ammo.IsAvailable() == false)
  _G.UnitClass = nil
  check("a missing API stays hidden", ns.ammo.IsAvailable() == false)
  ns.db = nil
end

do -- data: priority lists strongest first, one gold stays home
  local ns = loadAmmo()
  local Data = ns.ammo.Data
  check("arrows lead with thorium", Data.arrows[1] == 18042 and Data.arrows[#Data.arrows] == 2512)
  check("jagged arrows rank under thorium", Data.arrows[2] == 11285)
  check("bullets lead with thorium", Data.bullets[1] == 15997 and Data.bullets[#Data.bullets] == 2516)
  check("accurate slugs rank under thorium", Data.bullets[2] == 11284)
  check(
    "wanted maps every list entry",
    Data.WANTED[18042] == "arrows"
      and Data.WANTED[11285] == "arrows"
      and Data.WANTED[2512] == "arrows"
      and Data.WANTED[15997] == "bullets"
      and Data.WANTED[11284] == "bullets"
  )
  check("ranged slot and gold floor are set", Data.RANGED_SLOT == 18 and Data.GOLD_FLOOR == 10000)
  check(
    "required levels follow the shared ladder",
    Data.REQ_LEVEL[18042] == 52
      and Data.REQ_LEVEL[11285] == 40
      and Data.REQ_LEVEL[3030] == 25
      and Data.REQ_LEVEL[2515] == 10
      and Data.REQ_LEVEL[2512] == 1
      and Data.REQ_LEVEL[15997] == 52
      and Data.REQ_LEVEL[11284] == 40
      and Data.REQ_LEVEL[3033] == 25
      and Data.REQ_LEVEL[2519] == 10
      and Data.REQ_LEVEL[2516] == 1
  )
  check("thorium tiers never set the vendor floor", Data.NON_VENDOR[18042] == true and Data.NON_VENDOR[15997] == true)
  check(
    "subtype maps split the families",
    Data.ARROW_SUBTYPES.Bows == true
      and Data.ARROW_SUBTYPES.Crossbows == true
      and Data.BULLET_SUBTYPES.Guns == true
      and Data.ARROW_SUBTYPES.Guns == nil
  )
  ns.db = nil
end

do -- weapon subtypes: bows take arrows, guns take bullets
  local ns = loadAmmo()
  check("bows take arrows", ns.ammo.Scan.familyForSubtype("Bows") == "arrows")
  check("crossbows take arrows", ns.ammo.Scan.familyForSubtype("Crossbows") == "arrows")
  check("guns take bullets", ns.ammo.Scan.familyForSubtype("Guns") == "bullets")
  check(
    "unknown subtypes decide nothing",
    ns.ammo.Scan.familyForSubtype("Wands") == nil and ns.ammo.Scan.familyForSubtype(nil) == nil
  )
  ns.db = nil
end

do -- choice: weapon first, owned stock second, arrows by default
  local ns = loadAmmo()
  local stock = {
    [18042] = { index = 2, price = 20000, stackCount = 200, numAvailable = -1 },
    [3030] = { index = 1, price = 2000, stackCount = 200, numAvailable = -1 },
    [15997] = { index = 3, price = 22000, stackCount = 200, numAvailable = -1 },
  }
  local bow = ns.ammo.Scan.choose(stock, 0, 0, "Bows")
  check("a bow takes the best arrows", bow and bow.id == 18042 and bow.family == "arrows")
  local jaggedStock = {
    [11285] = { index = 1, price = 100000, stackCount = 200, numAvailable = -1 },
    [3030] = { index = 2, price = 30000, stackCount = 200, numAvailable = -1 },
  }
  local jagged = ns.ammo.Scan.choose(jaggedStock, 0, 0, "Bows")
  check("a bow takes jagged over razor", jagged and jagged.id == 11285 and jagged.family == "arrows")
  local gun = ns.ammo.Scan.choose(stock, 0, 0, "Guns")
  check("a gun takes the best bullets", gun and gun.id == 15997 and gun.family == "bullets")
  local slugs = ns.ammo.Scan.choose({
    [11284] = { index = 1, price = 100000, stackCount = 200, numAvailable = -1 },
    [3033] = { index = 2, price = 30000, stackCount = 200, numAvailable = -1 },
  }, 0, 0, "Guns")
  check("a gun takes accurate over solid", slugs and slugs.id == 11284 and slugs.family == "bullets")
  local owned = ns.ammo.Scan.choose(stock, 0, 640, nil)
  check("owned bullets win without a weapon read", owned and owned.id == 15997)
  local neither = ns.ammo.Scan.choose(stock, 0, 0, nil)
  check("nothing owned falls back to arrows", neither and neither.id == 18042)
  local gunOnly = ns.ammo.Scan.choose({ [15997] = stock[15997] }, 0, 0, "Bows")
  check("a bow takes bullets when no arrows are stocked", gunOnly and gunOnly.id == 15997)
  check("an empty vendor picks nothing", ns.ammo.Scan.choose({}, 0, 0, "Bows") == nil)
  ns.db = nil
end

do -- level gate: never below the best vendor tier the level can use
  local ns = loadAmmo()
  local entry = { index = 1, price = 100, stackCount = 200, numAvailable = -1 }
  local roughOnly = { [2512] = entry }
  check("a level-40 bow buys no rough arrows", ns.ammo.Scan.choose(roughOnly, 0, 0, "Bows", 40) == nil)
  check("a level-40 gun buys no light shot", ns.ammo.Scan.choose({ [2516] = entry }, 0, 0, "Guns", 40) == nil)
  check("a level-25 bow buys no sharp arrows", ns.ammo.Scan.choose({ [2515] = entry }, 0, 0, "Bows", 25) == nil)
  check("a level-10 bow buys no rough arrows", ns.ammo.Scan.choose(roughOnly, 0, 0, "Bows", 10) == nil)
  local razor = ns.ammo.Scan.choose({ [3030] = entry, [2512] = entry }, 0, 0, "Bows", 25)
  check("a level-25 bow buys razor at its floor", razor and razor.id == 3030)
  local roughLow = ns.ammo.Scan.choose(roughOnly, 0, 0, "Bows", 5)
  check("a level-5 bow still buys rough arrows", roughLow and roughLow.id == 2512)
  local jaggedHigh = ns.ammo.Scan.choose({ [11285] = entry }, 0, 0, "Bows", 60)
  check("a level-60 bow still buys jagged at a regular vendor", jaggedHigh and jaggedHigh.id == 11285)
  local slugsHigh = ns.ammo.Scan.choose({ [11284] = entry }, 0, 0, "Guns", 60)
  check("a level-60 gun still buys accurate slugs", slugsHigh and slugsHigh.id == 11284)
  local thorium = ns.ammo.Scan.choose({ [18042] = entry, [11285] = entry }, 0, 0, "Bows", 60)
  check("thorium still wins when a vendor sells it", thorium and thorium.id == 18042)
  local tooYoung = ns.ammo.Scan.choose({ [18042] = entry, [2512] = entry }, 0, 0, "Bows", 5)
  check("a tier above the level is skipped for a usable one", tooYoung and tooYoung.id == 2512)
  check("only an unusable tier picks nothing", ns.ammo.Scan.choose({ [11285] = entry }, 0, 0, "Bows", 5) == nil)
  local crossFamily = ns.ammo.Scan.choose({ [2512] = entry, [11284] = entry }, 0, 0, "Bows", 40)
  check("a gated arrow family falls through to stocked bullets", crossFamily and crossFamily.id == 11284)
  local ungated = ns.ammo.Scan.choose(roughOnly, 0, 0, "Bows", nil)
  check("an unknown level buys ungated", ungated and ungated.id == 2512)
  _G.UnitLevel = function()
    return 40
  end
  check("the level reads off the player", ns.ammo.Scan.playerLevel() == 40)
  _G.UnitLevel = function()
    error("closed")
  end
  check("a failing level read is unknown", ns.ammo.Scan.playerLevel() == nil)
  _G.UnitLevel = nil
  check("a missing level API is unknown", ns.ammo.Scan.playerLevel() == nil)
  ns.db = nil
end

do -- quantity: fill free capacity in units, bounded by purse and stock
  local ns = loadAmmo()
  local entry = { price = 20000, stackCount = 200, numAvailable = -1 }
  check("free capacity fills", ns.ammo.Scan.quantity(entry, 600, 100000) == 600)
  check("a partial remainder stays exact", ns.ammo.Scan.quantity(entry, 883, 1000000) == 883)
  local limited = { price = 20000, stackCount = 200, numAvailable = 2 }
  check("the shelf counts stacks", ns.ammo.Scan.quantity(limited, 600, 100000) == 400)
  check("a full pack buys nothing", ns.ammo.Scan.quantity(entry, 0, 100000) == 0)
  check("a broke hunter buys nothing", ns.ammo.Scan.quantity(entry, 600, 5000) == 0)
  check("the gold floor buys nothing", ns.ammo.Scan.quantity(entry, 600, 10000) == 0)
  check("the purse caps the buy", ns.ammo.Scan.quantity(entry, 6000, 10500) == 5)
  ns.db = nil
end

do -- room: empties take full stacks, partials of the id top up
  local ns = loadAmmo()
  _G.NUM_BAG_SLOTS = 2
  _G.C_Container = {
    ContainerIDToInventoryID = function(bag)
      return 19 + bag
    end,
    GetContainerNumSlots = function(bag)
      return ({ [1] = 4, [2] = 2 })[bag] or 0
    end,
    GetContainerItemInfo = function(bag, slot)
      local key = bag * 10 + slot
      if key == 11 then
        return { hyperlink = "item:11285::::::::", stackCount = 200 }
      end
      if key == 12 then
        return { hyperlink = "item:11285::::::::", stackCount = 117 }
      end
      if key == 13 then
        return { hyperlink = "item:3030::::::::", stackCount = 200 }
      end
      if key == 14 then
        return nil
      end
      if key == 21 then
        return nil
      end
      if key == 22 then
        return { hyperlink = "item:15997::::::::", stackCount = 200 }
      end
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" then
      return ({ [20] = 100, [21] = 200 })[slot]
    end
  end
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 100 then
        return "Quiver", "link", 1, 8, 1, "Container", "Quiver", 8, "INVTYPE_BAG", 1, 100, 11, 2
      end
      if id == 200 then
        return "Pouch", "link", 1, 8, 1, "Container", "Ammo Pouch", 8, "INVTYPE_BAG", 1, 100, 11, 3
      end
      return "Bag", "link", 1, 8, 1, "Container", "Bag", 8, "INVTYPE_BAG", 1, 100, 1, 0
    end,
  }
  check("partials and empties add up", ns.ammo.Scan.roomFor(11285, "arrows", 200) == 283)
  check("the other family reads its own bags", ns.ammo.Scan.roomFor(15997, "bullets", 200) == 200)
  check("only empties count for another id", ns.ammo.Scan.roomFor(3030, "arrows", 200) == 200)
  check("an unknown family counts nothing", ns.ammo.Scan.roomFor(11285, "bolts", 200) == 0)
  check("a bad stack size counts nothing", ns.ammo.Scan.roomFor(11285, "arrows", 0) == 0)
  _G.GetInventoryItemID = nil
  check("an unreadable bag fails closed", ns.ammo.Scan.roomFor(11285, "arrows", 200) == 0)
  _G.C_Container = {
    ContainerIDToInventoryID = function(bag)
      return 19 + bag
    end,
    GetContainerNumFreeSlots = function()
      return 2
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" then
      return ({ [20] = 100, [21] = 200 })[slot]
    end
  end
  check("missing slot reads fall back to free slots", ns.ammo.Scan.roomFor(11285, "arrows", 200) == 400)
  _G.C_Container = nil
  check("a missing container API counts nothing", ns.ammo.Scan.roomFor(11285, "arrows", 200) == 0)
  _G.NUM_BAG_SLOTS, _G.GetInventoryItemID, _G.C_Item = nil, nil, nil
  ns.db = nil
end

do -- weapon hint: the ranged slot names the subtype
  local ns = loadAmmo()
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" and slot == 18 then
      return 1234
    end
  end
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 1234 then
        return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1
      end
    end,
  }
  check("a bow reads Bows", ns.ammo.Scan.weaponSubtype() == "Bows")
  _G.GetInventoryItemID = function()
    return nil
  end
  check("an empty slot reads nothing", ns.ammo.Scan.weaponSubtype() == nil)
  _G.GetInventoryItemID = nil
  check("a missing API reads nothing", ns.ammo.Scan.weaponSubtype() == nil)
  _G.C_Item = nil
  ns.db = nil
end

do -- ownership: every tier of the family counts
  local ns = loadAmmo()
  _G.C_Item = {
    GetItemCount = function(id)
      if id == 2512 then
        return 400
      end
      return 0
    end,
  }
  check("lower tiers count as carrying arrows", ns.ammo.Scan.ownedFamily("arrows") == 400)
  check("unowned bullets count nothing", ns.ammo.Scan.ownedFamily("bullets") == 0)
  _G.C_Item = nil
  check("a missing item API owns nothing", ns.ammo.Scan.ownedFamily("arrows") == 0)
  ns.db = nil
end

do -- refresh: one visit, one purchase, one chat line
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetMerchantNumItems = function()
    return 2
  end
  _G.GetMerchantItemID = function(index)
    return ({ [1] = 3030, [2] = 18042 })[index]
  end
  _G.GetMerchantItemInfo = function(index)
    if index == 1 then
      return "Razor Arrow", 13243, 2000, 200, -1, true, true, false, nil
    end
    return "Thorium Headed Arrow", 13243, 20000, 200, -1, true, true, false, nil
  end
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 1234 then
        return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1, "INVTYPE_RANGED", 1, 100, 2, 2
      end
      return "Quiver", "link", 1, 8, 1, "Container", "Quiver", 8, "INVTYPE_BAG", 1, 100, 11, 2
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" and slot == 18 then
      return 1234
    end
    return 5000
  end
  _G.NUM_BAG_SLOTS = 1
  _G.C_Container = {
    ContainerIDToInventoryID = function()
      return 20
    end,
    GetContainerNumFreeSlots = function()
      return 3
    end,
  }
  _G.GetMoney = function()
    return 100000
  end
  local bought = {}
  _G.BuyMerchantItem = function(index, stacks)
    bought[#bought + 1] = { index = index, stacks = stacks }
  end
  ns.ammo.init()
  local said = capturePrint(function()
    ns.ammo.Scan.frame.scripts.OnEvent(nil, "MERCHANT_SHOW")
  end)
  check(
    "one order of the best arrows",
    #bought == 3 and bought[1].index == 2 and bought[1].stacks == nil and bought[3].stacks == nil
  )
  check("the visit announces the total", said[1]:find("bought 600 arrows", 1, true) ~= nil)
  local periods = false
  for _, line in ipairs(said) do
    if line:sub(-1) == "." then
      periods = true
    end
  end
  check("ammo chat lines never end in a period", not periods)
  bought = {}
  _G.GetMerchantItemID = function()
    return 99999
  end
  local quiet = capturePrint(function()
    ns.ammo.Scan.refresh(false)
  end)
  check("a vendor without projectiles stays quiet", #bought == 0 and #quiet == 0)
  local manual = capturePrint(function()
    ns.ammo.Scan.refresh(true)
  end)
  check("a manual fill names the miss", #manual == 1 and manual[1]:find("no arrows or bullets", 1, true) ~= nil)
  _G.GetMerchantItemID = function(index)
    return ({ [1] = 3030, [2] = 18042 })[index]
  end
  _G.C_Item.GetItemInfo = function(id)
    if id == 1234 then
      return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1, "INVTYPE_RANGED", 1, 100, 2, 2
    end
    return "Bag", "link", 1, 8, 1, "Container", "Bag", 8, "INVTYPE_BAG", 1, 100, 1, 0
  end
  bought = {}
  local packed = capturePrint(function()
    ns.ammo.Scan.refresh(false)
  end)
  check("general bags never fill", #bought == 0 and #packed == 0)
  local packedManual = capturePrint(function()
    ns.ammo.Scan.refresh(true)
  end)
  check(
    "a manual fill names the missing pouch",
    #packedManual == 1 and packedManual[1]:find("no quiver or ammo pouch space", 1, true) ~= nil
  )
  ns.db.modules.ammo.enabled = false
  local off = capturePrint(function()
    ns.ammo.Scan.refresh(false)
  end)
  check("the toggle stops buying", #bought == 0 and #off == 0)
  _G.UnitClass, _G.InCombatLockdown = nil, nil
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  _G.C_Item, _G.GetInventoryItemID = nil, nil
  _G.NUM_BAG_SLOTS, _G.C_Container, _G.GetMoney = nil, nil, nil
  _G.BuyMerchantItem = nil
  ns.db = nil
end

do -- combat: buying waits out the fight
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return true
  end
  local bought = false
  _G.BuyMerchantItem = function()
    bought = true
  end
  local quiet = capturePrint(function()
    ns.ammo.Scan.refresh(false)
  end)
  check("combat buys nothing and says nothing", bought == false and #quiet == 0)
  _G.UnitClass, _G.InCombatLockdown, _G.BuyMerchantItem = nil, nil, nil
  ns.db = nil
end

do -- regression: a vendor selling only jagged arrows fills a half-empty quiver
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 11285
  end
  _G.GetMerchantItemInfo = function()
    return "Jagged Arrow", 135661, 100000, 200, -1, true, true, false, nil
  end
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 1234 then
        return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1
      end
      return "Matriarch Quiver", "link", 1, 12, 1, "Container", "Quiver", 8, "INVTYPE_BAG", 1, 100, 11, 2
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" and slot == 18 then
      return 1234
    end
    return 5000
  end
  _G.NUM_BAG_SLOTS = 1
  _G.C_Container = {
    ContainerIDToInventoryID = function()
      return 20
    end,
    GetContainerNumFreeSlots = function()
      return 6
    end,
  }
  _G.GetMoney = function()
    return 1000000
  end
  local bought = {}
  _G.BuyMerchantItem = function(index, stacks)
    bought[#bought + 1] = { index = index, stacks = stacks }
  end
  local said = capturePrint(function()
    ns.ammo.Scan.refresh(false)
  end)
  check(
    "a jagged-only vendor fills six slots",
    #bought == 6 and bought[1].index == 1 and bought[1].stacks == nil and bought[6].stacks == nil
  )
  check("the visit announces six stacks of 200", said[1]:find("bought 1200 arrows", 1, true) ~= nil)
  _G.UnitClass, _G.InCombatLockdown = nil, nil
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  _G.C_Item, _G.GetInventoryItemID = nil, nil
  _G.NUM_BAG_SLOTS, _G.C_Container, _G.GetMoney = nil, nil, nil
  _G.BuyMerchantItem = nil
  ns.db = nil
end

do -- level gate at the vendor: rough-only stock buys nothing at level 40
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.UnitLevel = function()
    return 40
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 2512
  end
  _G.GetMerchantItemInfo = function()
    return "Rough Arrow", 13243, 30, 200, -1, true, true, false, nil
  end
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 1234 then
        return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1
      end
      return "Quiver", "link", 1, 8, 1, "Container", "Quiver", 8, "INVTYPE_BAG", 1, 100, 11, 2
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" and slot == 18 then
      return 1234
    end
    return 5000
  end
  _G.NUM_BAG_SLOTS = 1
  _G.C_Container = {
    ContainerIDToInventoryID = function()
      return 20
    end,
    GetContainerNumFreeSlots = function()
      return 3
    end,
  }
  _G.GetMoney = function()
    return 1000000
  end
  local bought = {}
  _G.BuyMerchantItem = function(index, stacks)
    bought[#bought + 1] = { index = index, stacks = stacks }
  end
  local quiet = capturePrint(function()
    ns.ammo.Scan.refresh(false)
  end)
  check("a rough-only vendor buys nothing at level 40", #bought == 0 and #quiet == 0)
  local manual = capturePrint(function()
    ns.ammo.Scan.refresh(true)
  end)
  check(
    "a manual fill names the level gate",
    #manual == 1 and manual[1]:find("no level-appropriate arrows or bullets", 1, true) ~= nil
  )
  _G.UnitClass, _G.UnitLevel, _G.InCombatLockdown = nil, nil, nil
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  _G.C_Item, _G.GetInventoryItemID = nil, nil
  _G.NUM_BAG_SLOTS, _G.C_Container, _G.GetMoney = nil, nil, nil
  _G.BuyMerchantItem = nil
  ns.db = nil
end

do -- top-up: a partial stack orders whole stacks plus the remainder
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 11285
  end
  _G.GetMerchantItemInfo = function()
    return "Jagged Arrow", 135661, 100000, 200, -1, true, true, false, nil
  end
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 1234 then
        return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1
      end
      return "Quiver", "link", 1, 8, 1, "Container", "Quiver", 8, "INVTYPE_BAG", 1, 100, 11, 2
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" and slot == 18 then
      return 1234
    end
    return 5000
  end
  _G.NUM_BAG_SLOTS = 1
  _G.C_Container = {
    ContainerIDToInventoryID = function()
      return 20
    end,
    GetContainerNumSlots = function()
      return 3
    end,
    GetContainerItemInfo = function(bag, slot)
      if bag == 1 and slot == 1 then
        return { hyperlink = "item:11285::::::::", stackCount = 200 }
      end
      if bag == 1 and slot == 2 then
        return { hyperlink = "item:11285::::::::", stackCount = 117 }
      end
      return nil
    end,
  }
  _G.GetMoney = function()
    return 1000000
  end
  local bought = {}
  _G.BuyMerchantItem = function(index, qty)
    bought[#bought + 1] = { index = index, qty = qty }
  end
  ns.ammo.init()
  local said = capturePrint(function()
    ns.ammo.Scan.refresh(true)
  end)
  check("a partial stack splits the order", #bought == 2 and bought[2].qty == 83)
  check("the visit announces the exact units", said[1]:find("bought 283 arrows", 1, true) ~= nil)
  _G.UnitClass, _G.InCombatLockdown = nil, nil
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  _G.C_Item, _G.GetInventoryItemID = nil, nil
  _G.NUM_BAG_SLOTS, _G.C_Container, _G.GetMoney = nil, nil, nil
  _G.BuyMerchantItem = nil
  ns.db = nil
end

do -- refused purchase: a failed buy says so instead of lying
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 11285
  end
  _G.GetMerchantItemInfo = function()
    return "Jagged Arrow", 135661, 100000, 200, -1, true, true, false, nil
  end
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 1234 then
        return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1
      end
      return "Quiver", "link", 1, 8, 1, "Container", "Quiver", 8, "INVTYPE_BAG", 1, 100, 11, 2
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" and slot == 18 then
      return 1234
    end
    return 5000
  end
  _G.NUM_BAG_SLOTS = 1
  _G.C_Container = {
    ContainerIDToInventoryID = function()
      return 20
    end,
    GetContainerNumFreeSlots = function()
      return 1
    end,
  }
  _G.GetMoney = function()
    return 1000000
  end
  _G.BuyMerchantItem = function()
    error("refused")
  end
  local result
  local said = capturePrint(function()
    result = ns.ammo.Scan.refresh(true)
  end)
  local refused = said[1]:find("could not buy arrows", 1, true) ~= nil
  check("a refused buy names itself", refused and result == false)
  _G.UnitClass, _G.InCombatLockdown = nil, nil
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  _G.C_Item, _G.GetInventoryItemID = nil, nil
  _G.NUM_BAG_SLOTS, _G.C_Container, _G.GetMoney = nil, nil, nil
  _G.BuyMerchantItem = nil
  ns.db = nil
end

do -- survey: one line per merchant index, naming the failing gate
  local ns = loadAmmo()
  _G.GetMerchantNumItems = function()
    return 3
  end
  _G.GetMerchantItemID = function(index)
    return ({ [1] = 11285, [2] = 99999 })[index]
  end
  _G.GetMerchantItemInfo = function()
    return "Jagged Arrow", 135661, 100000, 200, -1, true, true, false, nil
  end
  local lines = ns.ammo.Scan.survey()
  check("the survey names a wanted id", lines[1]:find("id 11285 arrows", 1, true) ~= nil)
  check(
    "the survey shows the usability fields",
    lines[1]:find("price 100000", 1, true) ~= nil and lines[1]:find("buyable true", 1, true) ~= nil
  )
  check("the survey flags an unlisted id", lines[2] == "2: id 99999 unlisted")
  check("the survey flags an unreadable id", lines[3] == "3: unreadable id")
  _G.GetMerchantItemInfo = function()
    error("closed")
  end
  local unreadable = ns.ammo.Scan.survey()
  check("the survey flags unreadable info", unreadable[1] == "1: id 11285 arrows unreadable info")
  _G.GetMerchantNumItems = function()
    return 0
  end
  check("an empty vendor surveys nothing", #ns.ammo.Scan.survey() == 0)
  _G.GetMerchantNumItems = nil
  check("a missing merchant API surveys nothing", #ns.ammo.Scan.survey() == 0)
  _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil
  ns.db = nil
end

do -- slash survey reports the vendor, or the missing window
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 11285
  end
  _G.GetMerchantItemInfo = function()
    return "Jagged Arrow", 135661, 100000, 200, -1, true, true, false, nil
  end
  local said = capturePrint(function()
    ns.ammo.Slash("survey")
  end)
  check(
    "survey lists the vendor",
    said[1]:find("ammo at this vendor", 1, true) ~= nil and said[2]:find("id 11285 arrows", 1, true) ~= nil
  )
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  local noAPI = capturePrint(function()
    ns.ammo.Slash("survey")
  end)
  local allMissing = "missing merchant API: GetMerchantNumItems, GetMerchantItemID, GetMerchantItemInfo"
  check("survey names every missing merchant API", noAPI[1]:find(allMissing, 1, true) ~= nil)
  _G.GetMerchantNumItems = function()
    return 0
  end
  _G.GetMerchantItemInfo = function()
    return nil
  end
  local oneMissing = capturePrint(function()
    ns.ammo.Slash("survey")
  end)
  check(
    "survey names one missing merchant API",
    oneMissing[1]:find("missing merchant API: GetMerchantItemID", 1, true) ~= nil
  )
  _G.GetMerchantNumItems = function()
    return 0
  end
  _G.GetMerchantItemID = function()
    return nil
  end
  _G.GetMerchantItemInfo = function()
    return nil
  end
  local closed = capturePrint(function()
    ns.ammo.Slash("survey")
  end)
  check("survey names a closed vendor", closed[1]:find("no merchant data", 1, true) ~= nil)
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  ns.db = nil
end

do -- degraded client: the scan degrades and every miss names its gate
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  local bare = ns.ammo.Scan.missingMerchantAPI()
  check(
    "a bare client misses all three",
    #bare == 3 and bare[1] == "GetMerchantNumItems" and bare[3] == "GetMerchantItemInfo"
  )
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 11285
  end
  local partial = ns.ammo.Scan.missingMerchantAPI()
  check("one gap names one global", #partial == 1 and partial[1] == "GetMerchantItemInfo")
  local lines = ns.ammo.Scan.survey()
  check("ids list without their info", lines[1] == "1: id 11285 arrows unreadable info")
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return false
  end
  local bought = false
  _G.BuyMerchantItem = function()
    bought = true
  end
  local said = capturePrint(function()
    ns.ammo.Scan.refresh(true)
  end)
  check("a blind client buys nothing", bought == false)
  local gap = "missing merchant API: GetMerchantItemInfo"
  check("a blind miss names the gap", said[1]:find(gap, 1, true) ~= nil)
  local survey = capturePrint(function()
    ns.ammo.Slash("survey")
  end)
  check("survey leads with the gap", survey[1]:find(gap, 1, true) ~= nil)
  local stocked = survey[2]:find("ammo at this vendor", 1, true) ~= nil
  check("survey still lists the stock", stocked and survey[3]:find("id 11285 arrows", 1, true) ~= nil)
  _G.GetMerchantNumItems, _G.GetMerchantItemID = nil, nil
  _G.UnitClass, _G.InCombatLockdown, _G.BuyMerchantItem = nil, nil, nil
  ns.db = nil
end

do -- namespaced merchant info: the Forever table form buys
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 11285
  end
  _G.C_MerchantFrame = {
    GetItemInfo = function(index)
      if index == 1 then
        return {
          name = "Jagged Arrow",
          price = 100000,
          stackCount = 200,
          numAvailable = -1,
          isPurchasable = true,
          isUsable = true,
          hasExtendedCost = false,
          currencyID = nil,
        }
      end
    end,
  }
  check("the namespace alone suffices", #ns.ammo.Scan.missingMerchantAPI() == 0)
  local lines = ns.ammo.Scan.survey()
  check(
    "table info surveys by field",
    lines[1]:find("id 11285 arrows", 1, true) ~= nil and lines[1]:find("price 100000", 1, true) ~= nil
  )
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 1234 then
        return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1
      end
      return "Quiver", "link", 1, 8, 1, "Container", "Quiver", 8, "INVTYPE_BAG", 1, 100, 11, 2
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" and slot == 18 then
      return 1234
    end
    return 5000
  end
  _G.NUM_BAG_SLOTS = 1
  _G.C_Container = {
    ContainerIDToInventoryID = function()
      return 20
    end,
    GetContainerNumFreeSlots = function()
      return 6
    end,
  }
  _G.GetMoney = function()
    return 1000000
  end
  local bought = {}
  _G.BuyMerchantItem = function(index, stacks)
    bought[#bought + 1] = { index = index, stacks = stacks }
  end
  ns.ammo.init()
  local said = capturePrint(function()
    ns.ammo.Scan.refresh(false)
  end)
  check(
    "table info buys six stacks",
    #bought == 6 and bought[1].index == 1 and bought[1].stacks == nil and bought[6].stacks == nil
  )
  check("table info announces the total", said[1]:find("bought 1200 arrows", 1, true) ~= nil)
  _G.UnitClass, _G.InCombatLockdown = nil, nil
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.C_MerchantFrame = nil, nil, nil
  _G.C_Item, _G.GetInventoryItemID = nil, nil
  _G.NUM_BAG_SLOTS, _G.C_Container, _G.GetMoney = nil, nil, nil
  _G.BuyMerchantItem = nil
  ns.db = nil
end

do -- info cascade: a failing namespace falls back to bare
  local ns = loadAmmo()
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 3030
  end
  _G.C_MerchantFrame = {
    GetItemInfo = function()
      error("closed")
    end,
  }
  _G.GetMerchantItemInfo = function()
    return "Razor Arrow", 132382, 30000, 200, -1, true, true, false, nil
  end
  local lines = ns.ammo.Scan.survey()
  check(
    "a failing namespace falls back to bare",
    lines[1]:find("id 3030 arrows", 1, true) ~= nil and lines[1]:find("price 30000", 1, true) ~= nil
  )
  _G.GetMerchantNumItems, _G.GetMerchantItemID = nil, nil
  _G.C_MerchantFrame, _G.GetMerchantItemInfo = nil, nil
  ns.db = nil
end

do -- button: a native Fill Ammo button on the vendor window
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.MerchantFrame = {}
  ns.ammo.init()
  local button = ns.ammo.Button.button
  check("the button builds for a hunter", button ~= nil)
  check("the button is named for the package", ns.ammo.Button.NAME == "VocUIFillAmmo")
  check("the button reads Fill Ammo", button.text == "Fill Ammo")
  check("the button is vendor sized", button.width == 96 and button.height == 22)
  check(
    "the button sits top-right",
    button.points[1] == "TOPRIGHT" and button.points[4] == -10 and button.points[5] == -40
  )
  check("the button starts with the toggle", button.shown == true)
  ns.db.modules.ammo.enabled = false
  ns.ammo.RowChanged("enabled")
  check("the toggle hides the button", button.shown == false)
  ns.db.modules.ammo.enabled = true
  ns.ammo.RowChanged("enabled")
  check("the toggle restores the button", button.shown == true)
  ns.ammo.init()
  check("a second init keeps one button", ns.ammo.Button.button == button)
  local tip = {}
  _G.GameTooltip = {
    SetOwner = function()
      tip.owner = true
    end,
    SetText = function(_, text)
      tip.title = text
    end,
    AddLine = function(_, line)
      tip.line = line
    end,
    Show = function()
      tip.shown = true
    end,
    Hide = function()
      tip.shown = false
    end,
  }
  button.scripts.OnEnter(button)
  check("hover names the job", tip.title == "Fill Ammo" and tip.shown == true)
  check("hover says what it buys", tip.line:find("quiver", 1, true) ~= nil)
  button.scripts.OnLeave()
  check("leaving hides the tooltip", tip.shown == false)
  tip = {}
  _G.IsMouseButtonDown = function()
    return true
  end
  button.scripts.OnEnter(button)
  check("hover stays quiet mid-drag", tip.shown == nil)
  _G.IsMouseButtonDown = nil
  _G.GameTooltip = nil
  _G.UnitClass, _G.MerchantFrame = nil, nil
  ns.db = nil
end

do -- button: the click runs the manual refill
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.MerchantFrame = {}
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return 11285
  end
  _G.GetMerchantItemInfo = function()
    return "Jagged Arrow", 135661, 100000, 200, -1, true, true, false, nil
  end
  _G.C_Item = {
    GetItemCount = function()
      return 0
    end,
    GetItemInfo = function(id)
      if id == 1234 then
        return "Bow", "link", 2, 10, 1, "Weapon", "Bows", 1
      end
      return "Quiver", "link", 1, 8, 1, "Container", "Quiver", 8, "INVTYPE_BAG", 1, 100, 11, 2
    end,
  }
  _G.GetInventoryItemID = function(unit, slot)
    if unit == "player" and slot == 18 then
      return 1234
    end
    return 5000
  end
  _G.NUM_BAG_SLOTS = 1
  _G.C_Container = {
    ContainerIDToInventoryID = function()
      return 20
    end,
    GetContainerNumFreeSlots = function()
      return 6
    end,
  }
  _G.GetMoney = function()
    return 1000000
  end
  local bought = {}
  _G.BuyMerchantItem = function(index, stacks)
    bought[#bought + 1] = { index = index, stacks = stacks }
  end
  ns.ammo.init()
  local button = ns.ammo.Button.button
  local said = capturePrint(function()
    button.scripts.OnClick()
  end)
  check(
    "the click buys six stacks",
    #bought == 6 and bought[1].index == 1 and bought[1].stacks == nil and bought[6].stacks == nil
  )
  check("the click answers in chat", said[1]:find("bought 1200 arrows", 1, true) ~= nil)
  _G.UnitClass, _G.InCombatLockdown, _G.MerchantFrame = nil, nil, nil
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  _G.C_Item, _G.GetInventoryItemID = nil, nil
  _G.NUM_BAG_SLOTS, _G.C_Container, _G.GetMoney = nil, nil, nil
  _G.BuyMerchantItem = nil
  ns.db = nil
end

do -- button: hidden without a hunter, quiet without the vendor window
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Warlock", "WARLOCK"
  end
  _G.MerchantFrame = {}
  ns.ammo.init()
  check("a warlock gets no button", ns.ammo.Button.button == nil)
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.MerchantFrame = nil
  ns.ammo.init()
  check("no vendor window means no button and no error", ns.ammo.Button.button == nil)
  _G.MerchantFrame = {}
  _G.InCombatLockdown = function()
    return false
  end
  _G.GetMerchantNumItems = function()
    return 0
  end
  _G.GetMerchantItemID = function()
    return nil
  end
  _G.GetMerchantItemInfo = function()
    return nil
  end
  local quiet = capturePrint(function()
    ns.ammo.Scan.frame.scripts.OnEvent(nil, "MERCHANT_SHOW")
  end)
  check("the merchant event builds the late button", ns.ammo.Button.button ~= nil)
  check("an empty vendor stays quiet", #quiet == 0)
  _G.UnitClass, _G.InCombatLockdown, _G.MerchantFrame = nil, nil, nil
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  ns.db = nil
end

do -- toggle: the merchant watch follows the switch
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  ns.ammo.init()
  local frame = ns.ammo.Scan.frame
  check("the watch starts enabled", frame.events["MERCHANT_SHOW"] == true)
  ns.db.modules.ammo.enabled = false
  ns.ammo.RowChanged("enabled")
  check("the toggle drops the watch", frame.events["MERCHANT_SHOW"] == nil)
  ns.db.modules.ammo.enabled = true
  ns.ammo.RowChanged("enabled")
  check("the toggle restores the watch", frame.events["MERCHANT_SHOW"] == true)
  ns.db = nil
end

do -- slash: on, off, fill, and help that teaches
  local ns = loadAmmo()
  ns.db = { modules = { ammo = { enabled = true } } }
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  _G.InCombatLockdown = function()
    return false
  end
  ns.ammo.init()
  local off = capturePrint(function()
    ns.ammo.Slash("off")
  end)
  check(
    "slash off stops the module",
    ns.db.modules.ammo.enabled == false and off[1]:find("ammo module off", 1, true) ~= nil
  )
  local on = capturePrint(function()
    ns.ammo.Slash("ON")
  end)
  check(
    "slash on is case-insensitive",
    ns.db.modules.ammo.enabled == true and on[1]:find("ammo module on", 1, true) ~= nil
  )
  local help = capturePrint(function()
    ns.ammo.Slash("bogus")
  end)
  check("a typo teaches the grammar", help[2]:find("/vui ammo fill", 1, true) ~= nil)
  _G.UnitClass, _G.InCombatLockdown = nil, nil
  ns.db = nil
end

do -- settings: the toggle gathers on a Gear page
  local ns = loadAmmo()
  ns.db = {}
  _G.UnitClass = function()
    return "Hunter", "HUNTER"
  end
  local pages = {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(name)
      return {
        name = name,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
    RegisterVerticalLayoutSubcategory = function(parent, name)
      pages[#pages + 1] = name
      return { name = name }
    end,
    RegisterAddOnSetting = function(page, tag, key, state, vartype, label, default)
      return { tag = tag, key = key }
    end,
    CreateCheckbox = function()
      return {}
    end,
    CreateSlider = function() end,
    CreateSliderOptions = function() end,
    CreateDropdown = function() end,
    CreateControlTextContainer = function() end,
    OpenToCategory = function() end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return { AddInitializer = function() end }
    end,
  }
  ns.ammo.init()
  ns.settings.Init()
  local geared = false
  for _, name in ipairs(pages) do
    if name == "Gear" then
      geared = true
    end
  end
  check("ammo gathers on a Gear page", geared)
  _G.Settings, _G.SettingsPanel = nil, nil
  _G.UnitClass = nil
  ns.db = nil
end

-- Crafting module: vendor-fillable recipe counts
local CRAFTING = {
  "modules/crafting/Crafting.lua",
  "modules/crafting/Logic.lua",
  "modules/crafting/Scan.lua",
}
local function loadCrafting()
  local ns = loadCore()
  for _, file in ipairs(CRAFTING) do
    assert(loadfile(file))("VocUI", ns)
  end
  return ns
end

-- Stub reagent ids for the cooking scenario: Big Bear Meat, Hot
-- Spices, and the Big Bear Steak recipe. Test-only numbers, never
-- shipped: live ids resolve from the recipe schematic in game.
local MEAT, SPICE, STEAK = 1111, 2222, 3333

local function steakSchematic()
  return {
    reagentSlotSchematics = {
      { quantityRequired = 1, required = true, reagents = { { itemID = MEAT } } },
      { quantityRequired = 1, required = true, reagents = { { itemID = SPICE } } },
    },
  }
end

local function fakeButton(recipeID, learned)
  local button = { learned = learned }
  button.Count = {
    text = nil,
    shown = false,
    SetText = function(_, text)
      button.Count.text = text
    end,
    Show = function()
      button.Count.shown = true
    end,
  }
  function button.GetElementData()
    return { data = { recipeInfo = { recipeID = recipeID } } }
  end
  return button
end

do -- descriptor: registered, sectioned, default on
  local ns = loadCrafting()
  local found = nil
  for _, mod in ipairs(ns.modules.GetAll()) do
    if mod.name == "crafting" then
      found = mod
    end
  end
  check("crafting registers its descriptor", found ~= nil and found.title == "Crafting")
  check("crafting lives on a Crafting page", found ~= nil and found.section == "Crafting")
  check("crafting toggle reads Vendor Craft Counts", found ~= nil and found.toggle == "Vendor Craft Counts")
  check("crafting defaults on", found ~= nil and found.default == true)
end

do -- state: one toggle plus the persisted vendor memory
  local ns = loadCrafting()
  local defaults = ns.crafting.defaults
  check("crafting keeps one toggle and a vendor set", defaults.enabled == true and type(defaults.vendor) == "table")
  ns.db = {}
  local live = ns.crafting.opts()
  check("crafting state nests under modules", live == ns.db.modules.crafting)
  ns.db = nil
end

do -- Logic.craftable: bags alone bind on the tightest reagent
  local ns = loadCrafting()
  local Logic = ns.crafting.Logic
  local slots = { { need = 1, owned = 5 }, { need = 1, owned = 0 } }
  check("a missing reagent crafts nothing", Logic.craftable(slots) == 0)
  check("a full pantry crafts five", Logic.craftable({ { need = 1, owned = 5 }, { need = 1, owned = 7 } }) == 5)
  check("pairs bind on the tighter half", Logic.craftable({ { need = 2, owned = 5 } }) == 2)
  check("junk slots never gate", Logic.craftable({ nil, { owned = 5 }, { need = 0, owned = 9 } }) == 0)
  check("no slots craft nothing", Logic.craftable({}) == 0 and Logic.craftable(nil) == 0)
end

do -- Logic.vendorCraftable: vendor slots refill without limit
  local ns = loadCrafting()
  local Logic = ns.crafting.Logic
  local slots = { { need = 1, owned = 5 }, { need = 1, owned = 0, vendorID = SPICE } }
  check("the vendor lifts the count to five", Logic.vendorCraftable(slots) == 5)
  check(
    "a stocked pantry needs no vendor",
    Logic.vendorCraftable({ { need = 1, owned = 5 }, { need = 1, owned = 7 } }) == 5
  )
  check("all-vendor recipes read unbounded", Logic.vendorCraftable({ { need = 1, owned = 0, vendorID = 9 } }) == nil)
  check("no slots bind nothing", Logic.vendorCraftable({}) == nil)
end

do -- Logic.shopping: only short vendor slots list what to buy
  local ns = loadCrafting()
  local Logic = ns.crafting.Logic
  local slots = { { need = 1, owned = 5 }, { need = 1, owned = 0, vendorID = SPICE } }
  local buy = Logic.shopping(slots, 5)
  check("five steaks need five spices", #buy == 1 and buy[1].id == SPICE and buy[1].need == 5)
  check("a stocked run buys nothing", #Logic.shopping(slots, 0) == 0)
  local partial = Logic.shopping({ { need = 1, owned = 5 }, { need = 1, owned = 3, vendorID = SPICE } }, 5)
  check("owned stock comes off the list", #partial == 1 and partial[1].need == 2)
end

do -- Logic.decide: the row text for each outcome
  local ns = loadCrafting()
  local Logic = ns.crafting.Logic
  local slots = { { need = 1, owned = 5 }, { need = 1, owned = 0, vendorID = SPICE } }
  local bare = Logic.decide(0, 5, slots)
  check("an empty row reads plus-five", bare ~= nil and bare.text == " [+5] " and bare.count == 5)
  check("the buy list travels with it", bare ~= nil and #bare.buy == 1 and bare.buy[1].need == 5)
  local extra = Logic.decide(3, 5, { { need = 1, owned = 5 }, { need = 1, owned = 3, vendorID = SPICE } })
  check("a stocked row reads base plus gain", extra ~= nil and extra.text == " [3+2] ")
  check("no gain keeps Blizzard's text", Logic.decide(5, 5, slots) == nil)
  check("an empty pantry keeps Blizzard's text", Logic.decide(0, 0, slots) == nil)
  check("unbounded keeps Blizzard's text", Logic.decide(0, nil, slots) == nil)
end

do -- Logic.toSlot: schematic rows become evaluator slots
  local ns = loadCrafting()
  local Logic = ns.crafting.Logic
  local counter = function(id)
    return ({ [MEAT] = 5 })[id]
  end
  local memory = { [SPICE] = true }
  local meat =
    Logic.toSlot({ quantityRequired = 1, required = true, reagents = { { itemID = MEAT } } }, counter, memory)
  check("meat counts bags, never a vendor", meat ~= nil and meat.need == 1 and meat.owned == 5 and meat.vendorID == nil)
  local spice =
    Logic.toSlot({ quantityRequired = 1, required = true, reagents = { { itemID = SPICE } } }, counter, memory)
  check("spices read empty and vendor-known", spice ~= nil and spice.owned == 0 and spice.vendorID == SPICE)
  check(
    "optional reagents never gate",
    Logic.toSlot({ quantityRequired = 1, required = false, reagents = { { itemID = MEAT } } }, counter, memory) == nil
  )
  check(
    "currency costs never gate",
    Logic.toSlot({ quantityRequired = 1, required = true, reagents = { { currencyID = 7 } } }, counter, memory) == nil
  )
  check(
    "a missing need never gates",
    Logic.toSlot({ required = true, reagents = { { itemID = MEAT } } }, counter, memory) == nil
  )
  local both = Logic.toSlot(
    { quantityRequired = 2, required = true, reagents = { { itemID = MEAT }, { itemID = 1112 } } },
    function(id)
      return ({ [MEAT] = 5, [1112] = 2 })[id]
    end,
    {}
  )
  check("quality options sum", both ~= nil and both.need == 2 and both.owned == 7 and both.vendorID == nil)
  check("junk rows read nil", Logic.toSlot(nil, counter, memory) == nil)
end

do -- decideFor: the cooking scenario end to end
  local ns = loadCrafting()
  ns.db = { modules = { crafting = { enabled = true, vendor = { [SPICE] = true } } } }
  _G.C_TradeSkillUI = {
    GetCraftableCount = function(id)
      if id == STEAK then
        return 0
      end
      return 0
    end,
    GetRecipeSchematic = function(id)
      if id == STEAK then
        return steakSchematic()
      end
    end,
  }
  _G.C_Item = {
    GetItemCount = function(id)
      if id == MEAT then
        return 5
      end
      return 0
    end,
    GetItemNameByID = function(id)
      if id == SPICE then
        return "Hot Spices"
      end
      if id == MEAT then
        return "Big Bear Meat"
      end
    end,
  }
  local decision = ns.crafting.Scan.decideFor(STEAK)
  check(
    "five meat and no spices craft five with a vendor",
    decision ~= nil and decision.text == " [+5] " and decision.count == 5
  )
  check(
    "the decision names five spices",
    decision ~= nil and #decision.buy == 1 and decision.buy[1].id == SPICE and decision.buy[1].need == 5
  )
  local lines = ns.crafting.Scan.tipFor(STEAK)
  check(
    "the hover names the shopping list",
    lines ~= nil and lines[1] == "Vendor: craft 5" and lines[2] == "Buy 5x Hot Spices"
  )
  _G.C_TradeSkillUI.GetCraftableCount = function()
    return 3
  end
  _G.C_Item.GetItemCount = function(id)
    return ({ [MEAT] = 5, [SPICE] = 3 })[id] or 0
  end
  local partial = ns.crafting.Scan.decideFor(STEAK)
  check("three spices read three plus two", partial ~= nil and partial.text == " [3+2] ")
  local quiet = ns.crafting.Scan.tipFor(99999)
  check("an unknown recipe stays quiet", quiet == nil)
  _G.Auctionator = {
    API = {
      v1 = {
        GetAuctionPriceByItemID = function(_, id)
          if id == SPICE then
            return 250
          end
          return nil
        end,
      },
    },
  }
  local priced = ns.crafting.Scan.tipFor(STEAK)
  check(
    "the hover adds the guest price beside the buy line",
    priced ~= nil and priced[3] == "AH: 2s 50c each (Auctionator)"
  )
  _G.Auctionator = nil
  local unpriced = ns.crafting.Scan.tipFor(STEAK)
  check(
    "without the guest the hover stays as before",
    unpriced ~= nil and #unpriced == 2 and unpriced[2] == "Buy 2x Hot Spices"
  )
  _G.C_TradeSkillUI, _G.C_Item = nil, nil
  ns.db = nil
end

do -- annotate: the row carries the decision and nothing else
  local ns = loadCrafting()
  ns.db = { modules = { crafting = { enabled = true, vendor = { [SPICE] = true } } } }
  _G.C_TradeSkillUI = {
    GetCraftableCount = function()
      return 0
    end,
    GetRecipeSchematic = function()
      return steakSchematic()
    end,
  }
  _G.C_Item = {
    GetItemCount = function(id)
      if id == MEAT then
        return 5
      end
      return 0
    end,
  }
  local button = fakeButton(STEAK, true)
  check("the row reads plus-five", ns.crafting.Scan.annotate(button, false) == true)
  check("the count shows and paints", button.Count.text == " [+5] " and button.Count.shown == true)
  check("a hidden row stays hidden", ns.crafting.Scan.annotate(fakeButton(STEAK, true), true) == false)
  check("an unlearned row stays dim", ns.crafting.Scan.annotate(fakeButton(STEAK, false), false) == false)
  ns.db.modules.crafting.enabled = false
  check("the toggle clears the row", ns.crafting.Scan.annotate(fakeButton(STEAK, true), false) == false)
  ns.db.modules.crafting.enabled = true
  _G.C_TradeSkillUI.GetCraftableCount = function()
    return 5
  end
  _G.C_Item.GetItemCount = function()
    return 5
  end
  local stocked = fakeButton(STEAK, true)
  check("a stocked row keeps Blizzard's text", ns.crafting.Scan.annotate(stocked, false) == false)
  check("nothing paints without a gain", stocked.Count.text == nil and stocked.Count.shown == false)
  _G.C_TradeSkillUI, _G.C_Item = nil, nil
  ns.db = nil
end

do -- tipFor without a name API falls back to the id label
  local ns = loadCrafting()
  ns.db = { modules = { crafting = { enabled = true, vendor = { [SPICE] = true } } } }
  _G.C_TradeSkillUI = {
    GetCraftableCount = function()
      return 0
    end,
    GetRecipeSchematic = function()
      return steakSchematic()
    end,
  }
  _G.C_Item = {
    GetItemCount = function(id)
      if id == MEAT then
        return 5
      end
      return 0
    end,
  }
  local lines = ns.crafting.Scan.tipFor(STEAK)
  check("an unnamed reagent still lists", lines ~= nil and lines[2] == "Buy 5x item 2222")
  _G.C_TradeSkillUI, _G.C_Item = nil, nil
  ns.db = nil
end

do -- snapshotVendor: gold rows are remembered, the rest are not
  local ns = loadCrafting()
  ns.db = { modules = { crafting = { enabled = true, vendor = {} } } }
  _G.GetMerchantNumItems = function()
    return 3
  end
  _G.GetMerchantItemID = function(index)
    return ({ [1] = MEAT, [2] = SPICE, [3] = 4444 })[index]
  end
  _G.GetMerchantItemInfo = function(index)
    if index == 1 then
      return "Big Bear Meat", 1, 100, 20, -1, true, true, false, nil
    end
    if index == 2 then
      return "Hot Spices", 1, 50, 20, -1, true, true, false, nil
    end
    return "Token Goods", 1, 0, 1, -1, true, true, true, 999
  end
  check("two gold rows are learned", ns.crafting.Scan.snapshotVendor() == 2)
  check(
    "the memory holds meat and spices",
    ns.db.modules.crafting.vendor[MEAT] == true and ns.db.modules.crafting.vendor[SPICE] == true
  )
  check("token goods stay unknown", ns.db.modules.crafting.vendor[4444] == nil)
  check("a second visit learns nothing new", ns.crafting.Scan.snapshotVendor() == 0)
  _G.GetMerchantItemInfo = function()
    return "Sold Out", 1, 50, 20, 0, true, true, false, nil
  end
  ns.db.modules.crafting.vendor = {}
  check("a sold-out shelf teaches nothing", ns.crafting.Scan.snapshotVendor() == 0)
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  ns.db = nil
end

do -- hookRecipeList: attaches once the professions list exists
  local ns = loadCrafting()
  ns.db = {}
  check("no list means no hooks", ns.crafting.Scan.hookRecipeList() == false)
  local hooked = {}
  _G.hooksecurefunc = function(target, name, fn)
    hooked[name] = fn
  end
  _G.ProfessionsRecipeListRecipeMixin = {
    SetCraftableCount = function() end,
    OnEnter = function() end,
  }
  check("the list hooks both rows and hovers", ns.crafting.Scan.hookRecipeList() == true)
  check("both hooks land", hooked.SetCraftableCount ~= nil and hooked.OnEnter ~= nil)
  check("a second pass costs nothing", ns.crafting.Scan.hookRecipeList() == true)
  _G.hooksecurefunc, _G.ProfessionsRecipeListRecipeMixin = nil, nil
  ns.db = nil
end

do -- events: vendor visits repaint, the toggle repaints
  local ns = loadCrafting()
  ns.db = { modules = { crafting = { enabled = true, vendor = {} } } }
  _G.GetMerchantNumItems = function()
    return 1
  end
  _G.GetMerchantItemID = function()
    return SPICE
  end
  _G.GetMerchantItemInfo = function()
    return "Hot Spices", 1, 50, 20, -1, true, true, false, nil
  end
  local painted = 0
  _G.EventRegistry = {
    TriggerEvent = function(_, name)
      if name == "ProfessionsRecipeListMixin.Event.RefreshCraftableCount" then
        painted = painted + 1
      end
    end,
  }
  ns.crafting.init()
  check("enabling repaints the list", painted == 1)
  ns.crafting.Scan.frame.scripts.OnEvent(nil, "MERCHANT_SHOW")
  check("a new vendor row repaints the list", painted == 2 and ns.db.modules.crafting.vendor[SPICE] == true)
  ns.crafting.Scan.frame.scripts.OnEvent(nil, "MERCHANT_SHOW")
  check("a known row repaints nothing", painted == 2)
  ns.crafting.Scan.setEnabled(false)
  check("the toggle stops the watch and repaints", painted == 3)
  check("merchants unregister while off", ns.crafting.Scan.frame.events.MERCHANT_SHOW == nil)
  ns.crafting.Scan.setEnabled(true)
  check("the toggle restarts the watch", painted == 4)
  check("merchants register while on", ns.crafting.Scan.frame.events.MERCHANT_SHOW == true)
  ns.crafting.Scan.frame.scripts.OnEvent(nil, "ADDON_LOADED", "SomeOtherAddon")
  check("other addons never hook the list", painted == 4)
  _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo = nil, nil, nil
  _G.EventRegistry = nil
  ns.db = nil
end

do -- settings: the toggle gathers on a Crafting page
  local ns = loadCrafting()
  ns.db = {}
  local pages = {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(name)
      return {
        name = name,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
    RegisterVerticalLayoutSubcategory = function(parent, name)
      pages[#pages + 1] = name
      return { name = name }
    end,
    RegisterAddOnSetting = function(page, tag, key, state, vartype, label, default)
      return { tag = tag, key = key }
    end,
    CreateCheckbox = function()
      return {}
    end,
    CreateSlider = function() end,
    CreateSliderOptions = function() end,
    CreateDropdown = function() end,
    CreateControlTextContainer = function() end,
    OpenToCategory = function() end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return { AddInitializer = function() end }
    end,
  }
  ns.crafting.init()
  ns.settings.Init()
  local craftingPage = false
  for _, name in ipairs(pages) do
    if name == "Crafting" then
      craftingPage = true
    end
  end
  check("crafting gathers on a Crafting page", craftingPage)
  check("the vendor memory fills on first use", ns.db.modules.crafting.vendor ~= nil)
  _G.Settings, _G.SettingsPanel = nil, nil
  ns.db = nil
end

-- conceal: pure decision core, defaults, descriptor, frame apply
local CONCEAL_FILES = {
  "modules/conceal/Conceal.lua",
  "modules/conceal/Logic.lua",
  "modules/conceal/Scan.lua",
}
local function loadConceal()
  local ns = loadCore()
  for _, file in ipairs(CONCEAL_FILES) do
    assert(loadfile(file))("VocUI", ns)
  end
  return ns
end

do -- conceal Logic.decide matrix
  local ns = loadConceal()
  local Logic = ns.conceal.Logic
  local function opts(over)
    local o = { enabled = true, opacity = 40, fadeIn = 0.5, fadeOut = 0.5, actionTargetMode = false }
    for _, def in ipairs(Logic.ELEMENTS) do
      o[def.key] = true
      if def.hcKey then
        o[def.hcKey] = false
      end
    end
    for k, v in pairs(over or {}) do
      o[k] = v
    end
    return o
  end
  local function ctx(over)
    local c = { combat = false, target = false, hover = false, flyout = false, editMode = false }
    for k, v in pairs(over or {}) do
      c[k] = v
    end
    return c
  end
  local player = Logic.element("player")
  local bar1 = Logic.element("bar1")
  local castbar = Logic.element("castbar")
  local minimap = Logic.element("minimap")
  local function mode(def, o, c)
    return Logic.decide(def, o, c)
  end
  local d = mode(player, opts(), ctx())
  check("conceal fades out of combat with no target", d.mode == "faded" and d.alpha == 0.4)
  d = mode(player, opts(), ctx({ combat = true }))
  check("conceal shows in combat", d.mode == "shown" and d.alpha == 1)
  d = mode(player, opts(), ctx({ target = true }))
  check("conceal shows with a target", d.mode == "shown")
  d = mode(player, opts({ actionTargetMode = true }), ctx({ target = true }))
  check("conceal action target mode ignores a lone target", d.mode == "faded")
  d = mode(player, opts({ actionTargetMode = true }), ctx({ target = true, combat = true }))
  check("conceal action target mode still shows in combat", d.mode == "shown")
  d = mode(player, opts(), ctx({ hover = true }))
  check("conceal hover shows out of combat", d.mode == "shown")
  d = mode(player, opts({ elPlayerHC = true }), ctx({ combat = true }))
  check("conceal hide in combat stays faded in combat", d.mode == "faded")
  d = mode(player, opts({ elPlayerHC = true }), ctx({ combat = true, hover = true }))
  check("conceal hover beats hide in combat", d.mode == "shown")
  d = mode(player, opts({ elPlayerHC = true }), ctx({ combat = true, target = true }))
  check("conceal hide in combat stays faded even with a target", d.mode == "faded")
  d = mode(player, opts({ enabled = false }), ctx())
  check("conceal master off never fades", d.mode == "shown" and d.alpha == 1)
  d = mode(player, opts({ elPlayer = false }), ctx())
  check("conceal element off never fades", d.mode == "shown" and d.alpha == 1)
  d = mode(player, opts(), ctx({ editMode = true }))
  check("conceal edit mode always shows", d.mode == "shown")
  d = mode(bar1, opts(), ctx({ flyout = true }))
  check("conceal flyout keeps action bars shown", d.mode == "shown")
  d = mode(player, opts(), ctx({ flyout = true }))
  check("conceal flyout does not show other elements", d.mode == "faded")
  d = mode(bar1, opts({ elBar1HC = true }), ctx({ flyout = true, combat = true }))
  check("conceal flyout beats hide in combat for bars", d.mode == "shown")
  d = mode(castbar, opts(), ctx({ hover = true, combat = true, target = true }))
  check("conceal cast bar is off whenever enabled", d.mode == "off")
  d = mode(castbar, opts({ elCastBar = false }), ctx())
  check("conceal cast bar shows when its element is off", d.mode == "shown")
  d = mode(castbar, opts({ enabled = false }), ctx())
  check("conceal cast bar shows when master is off", d.mode == "shown")
  d = mode(minimap, opts({ opacity = 0 }), ctx())
  check("conceal minimap at 0 percent hides outright", d.mode == "hidden")
  d = mode(minimap, opts({ opacity = 0 }), ctx({ hover = true }))
  check("conceal minimap hover cannot resurrect hidden at 0 percent", d.mode == "hidden")
  d = mode(minimap, opts({ opacity = 0 }), ctx({ combat = true }))
  check("conceal minimap combat shows at 0 percent", d.mode == "shown")
  d = mode(minimap, opts({ opacity = 0 }), ctx({ target = true }))
  check("conceal minimap target shows at 0 percent", d.mode == "shown")
  d = mode(minimap, opts({ opacity = 35 }), ctx({ hover = true }))
  check("conceal minimap hover shows at 35 percent", d.mode == "shown")
  d = mode(minimap, opts({ opacity = 25 }), ctx())
  check("conceal minimap fades above 0 percent", d.mode == "faded" and d.alpha == 0.25)
  d = mode(player, opts({ opacity = 100 }), ctx())
  check("conceal 100 percent opacity fades to full", d.mode == "faded" and d.alpha == 1)
  check("conceal Logic.element finds bar 8 frame", Logic.element("bar8").globalName == "MultiBar7")
  check("conceal bar 2 frame follows Edit Mode numbering", Logic.element("bar2").globalName == "MultiBarBottomLeft")
  check("conceal bar 3 frame follows Edit Mode numbering", Logic.element("bar3").globalName == "MultiBarBottomRight")
  check("conceal bar 4 frame follows Edit Mode numbering", Logic.element("bar4").globalName == "MultiBarRight")
  check("conceal bar 5 frame follows Edit Mode numbering", Logic.element("bar5").globalName == "MultiBarLeft")
  local stance = Logic.element("stance")
  check("conceal stance bar is an action bar kind", stance.kind == "actionbar")
  d = mode(stance, opts(), ctx({ flyout = true }))
  check("conceal flyout keeps the stance bar shown", d.mode == "shown")
  check("conceal Logic.element misses unknown id", Logic.element("nope") == nil)
end

do -- conceal Logic.stepAlpha and clamps
  local ns = loadConceal()
  local Logic = ns.conceal.Logic
  check("conceal stepAlpha halfway in", Logic.stepAlpha(0, 1, 0.25, 0.5) == 0.5)
  check("conceal stepAlpha halfway out", Logic.stepAlpha(1, 0.4, 0.3, 0.6) == 0.7)
  check("conceal stepAlpha 2s fade to 0.35 is midway at 1s", Logic.stepAlpha(1, 0.35, 1, 2) == 0.675)
  check("conceal stepAlpha clamps overshoot", Logic.stepAlpha(0.9, 1, 5, 0.5) == 1)
  check("conceal stepAlpha zero duration is instant", Logic.stepAlpha(0.2, 0.8, 0.01, 0) == 0.8)
  check("conceal stepAlpha zero dt holds", Logic.stepAlpha(0.2, 0.8, 0, 1) == 0.2)
  check("conceal stepAlpha missing alpha snaps to target start", Logic.stepAlpha(nil, 0.8, 0, 1) == 0.8)
  check(
    "conceal clampOpacity bounds",
    Logic.clampOpacity(-5) == 0 and Logic.clampOpacity(150) == 100 and Logic.clampOpacity(42) == 42
  )
  check("conceal clampOpacity non-number is 0", Logic.clampOpacity("x") == 0)
  check(
    "conceal clampFade bounds",
    Logic.clampFade(-1) == 0 and Logic.clampFade(9) == 2 and Logic.clampFade(0.25) == 0.25
  )
end

do -- conceal defaults fill and validation repair
  local ns = loadConceal()
  ns.db = {}
  local o = ns.conceal.opts()
  check("conceal defaults land under modules.conceal", ns.db.modules.conceal == o)
  check("conceal default opacity is 35", o.opacity == 35)
  check("conceal elements default on except cast bar", o.elPlayer == true and o.elBar8 == true and o.elCastBar == false)
  check("conceal hide in combat defaults off", o.elPlayerHC == false and o.elBar1HC == false)
  check("conceal cast bar has no hide in combat key", o.elCastBarHC == nil)
  o.opacity = 150
  o.fadeIn = -1
  o.fadeOut = 99
  local repaired = ns.conceal.opts()
  check(
    "conceal opts clamp out of range sliders",
    repaired.opacity == 100 and repaired.fadeIn == 0 and repaired.fadeOut == 2
  )
  ns.db.modules.conceal.opacity = "loud"
  check("conceal wrong typed slider resets to default", ns.conceal.opts().opacity == 35)
  local desc = ns.conceal.descriptor
  check(
    "conceal descriptor fields",
    desc.name == "conceal" and desc.title == "Conceal" and desc.section == "Conceal" and desc.default == true
  )
  check("conceal descriptor job names the fade", desc.job:find("target", 1, true) ~= nil)
  local rows = ns.conceal.rows()
  local keys, headers = {}, 0
  for _, row in ipairs(rows) do
    if row.kind == "header" then
      headers = headers + 1
    elseif row.key then
      keys[row.key] = true
    end
  end
  check("conceal rows carry group headers", headers == 5)
  check("conceal rows carry sliders and mode", keys.opacity and keys.fadeIn and keys.fadeOut and keys.actionTargetMode)
  check(
    "conceal rows carry every element and hide in combat",
    keys.elPlayer and keys.elPlayerHC and keys.elBar8HC and keys.elCastBar and keys.elMinimapHC and not keys.elCastBarHC
  )
  ns.db = nil
end

do -- conceal frame apply with fake Blizzard frames
  local ns = loadConceal()
  ns.db = {}
  local function fakeFrame()
    local f = { alpha = 1, shown = true, scripts = {} }
    function f:SetAlpha(a)
      self.alpha = a
    end
    function f:GetAlpha()
      return self.alpha
    end
    function f:Show()
      self.shown = true
    end
    function f:Hide()
      self.shown = false
    end
    function f:IsShown()
      return self.shown
    end
    function f:HookScript(script, fn)
      self.scripts[script] = fn
    end
    return f
  end
  _G.PlayerFrame = fakeFrame()
  _G.MinimapCluster = fakeFrame()
  _G.PlayerCastingBarFrame = fakeFrame()
  _G.MainActionBar = fakeFrame()
  _G.SpellFlyout = fakeFrame()
  _G.SpellFlyout.shown = false
  local inCombatNow, targetNow = false, false
  _G.InCombatLockdown = function()
    return inCombatNow
  end
  _G.UnitAffectingCombat = function()
    return false
  end
  _G.UnitExists = function(unit)
    return unit == "target" and targetNow
  end
  local o = ns.conceal.opts()
  o.fadeIn, o.fadeOut = 0, 0
  o.opacity = 35
  o.elCastBar = true
  ns.conceal.init()
  check("conceal fades the player frame out of combat", _G.PlayerFrame.alpha == 0.35)
  check("conceal fades the main bar out of combat", _G.MainActionBar.alpha == 0.35)
  check("conceal turns the cast bar off", _G.PlayerCastingBarFrame.shown == false)
  check("conceal registers combat events", ns.conceal.Scan.frame.events.PLAYER_REGEN_DISABLED == true)
  o.opacity = 0
  ns.conceal.Scan.applyOptions()
  check("conceal hides the minimap outright at 0", _G.MinimapCluster.shown == false)
  _G.MinimapCluster.scripts.OnEnter(_G.MinimapCluster)
  check("conceal minimap hover cannot resurrect it hidden at 0", _G.MinimapCluster.shown == false)
  _G.MinimapCluster.scripts.OnLeave(_G.MinimapCluster)
  check("conceal minimap stays hidden at 0 after hover leave", _G.MinimapCluster.shown == false)
  o.opacity = 35
  ns.conceal.Scan.applyOptions()
  check("conceal minimap fades above 0", _G.MinimapCluster.shown == true and _G.MinimapCluster.alpha == 0.35)
  _G.MinimapCluster.scripts.OnEnter(_G.MinimapCluster)
  check("conceal minimap hover shows it faded above 0", _G.MinimapCluster.alpha == 1)
  _G.MinimapCluster.scripts.OnLeave(_G.MinimapCluster)
  check("conceal minimap hover leave fades it again above 0", _G.MinimapCluster.alpha == 0.35)
  o.opacity = 40
  inCombatNow = true
  ns.conceal.Scan.applyAll()
  check("conceal combat restores full opacity", _G.PlayerFrame.alpha == 1 and _G.MinimapCluster.shown == true)
  o.elPlayerHC = true
  ns.conceal.Scan.applyAll()
  check("conceal hide in combat keeps the player faded", _G.PlayerFrame.alpha == 0.4)
  check("conceal hide in combat leaves other elements shown", _G.MainActionBar.alpha == 1)
  inCombatNow = false
  _G.SpellFlyout.shown = true
  ns.conceal.Scan.applyAll()
  check("conceal flyout keeps bars shown out of combat", _G.MainActionBar.alpha == 1)
  check("conceal flyout does not show the player frame", _G.PlayerFrame.alpha == 0.4)
  _G.SpellFlyout.shown = false
  targetNow = true
  ns.conceal.Scan.applyAll()
  check("conceal a target brings frames back", _G.PlayerFrame.alpha == 1)
  targetNow = false
  o.elCastBar = false
  ns.conceal.RowChanged("opacity")
  check("conceal cast bar returns when its element turns off", _G.PlayerCastingBarFrame.shown == true)
  o.elCastBar = true
  ns.conceal.RowChanged("opacity")
  o.enabled = false
  ns.conceal.RowChanged("enabled")
  check(
    "conceal master off restores everything",
    _G.PlayerFrame.alpha == 1 and _G.MinimapCluster.shown == true and _G.PlayerCastingBarFrame.shown == true
  )
  check("conceal master off unregisters events", ns.conceal.Scan.frame.events.PLAYER_REGEN_DISABLED == nil)
  o.enabled = true
  ns.conceal.Scan.applyAll()
  check("conceal applyAll is inert while disabled", _G.PlayerFrame.alpha == 1)
  _G.PlayerFrame, _G.MinimapCluster, _G.PlayerCastingBarFrame, _G.MainActionBar, _G.SpellFlyout =
    nil, nil, nil, nil, nil
  _G.InCombatLockdown, _G.UnitAffectingCombat, _G.UnitExists = nil, nil, nil
  ns.db = nil
end

do -- conceal objective tracker: guest KTF frame wins when present
  local ns = loadConceal()
  ns.db = {}
  local function fakeFrame()
    local f = { alpha = 1, shown = true, scripts = {} }
    function f:SetAlpha(a)
      self.alpha = a
    end
    function f:GetAlpha()
      return self.alpha
    end
    function f:Show()
      self.shown = true
    end
    function f:Hide()
      self.shown = false
    end
    function f:IsShown()
      return self.shown
    end
    function f:HookScript(script, fn)
      self.scripts[script] = fn
    end
    return f
  end
  _G.InCombatLockdown = function()
    return false
  end
  _G.UnitExists = function()
    return false
  end
  _G.C_AddOns = {
    IsAddOnLoaded = function(name)
      return name == "!KalielsTracker"
    end,
  }
  local o = ns.conceal.opts()
  o.fadeIn, o.fadeOut = 0, 0
  o.opacity = 35
  -- No guest and no Blizzard tracker: the row resolves to nothing.
  ns.conceal.init()
  ns.conceal.Scan.resolveAll()
  check("conceal objective stays unresolved without any tracker", _G.ObjectiveTrackerFrame == nil)
  -- Guest present: KTF fades, and the read marks the guest used.
  _G.KalielsTracker = {}
  _G.KTF = fakeFrame()
  ns.conceal.Scan.resolveAll()
  ns.conceal.Scan.applyAll()
  check("conceal fades the guest tracker frame", _G.KTF.alpha == 0.35)
  check("conceal marks the tracker guest used", ns.guests.Status("!KalielsTracker") == "Active")
  -- Guest gone again: the Blizzard frame is the fallback as before.
  _G.KalielsTracker = nil
  _G.KTF = nil
  _G.ObjectiveTrackerFrame = fakeFrame()
  ns.conceal.Scan.resolveAll()
  ns.conceal.Scan.applyAll()
  check("conceal falls back to the Blizzard tracker", _G.ObjectiveTrackerFrame.alpha == 0.35)
  _G.ObjectiveTrackerFrame = nil
  _G.InCombatLockdown, _G.UnitExists, _G.C_AddOns = nil, nil, nil
  ns.db = nil
end

do -- conceal animated fade driver
  local ns = loadConceal()
  ns.db = {}
  local f = { alpha = 1, shown = true, scripts = {} }
  function f:SetAlpha(a)
    self.alpha = a
  end
  function f:GetAlpha()
    return self.alpha
  end
  function f:Show()
    self.shown = true
  end
  function f:Hide()
    self.shown = false
  end
  function f:IsShown()
    return self.shown
  end
  function f:HookScript(script, fn)
    self.scripts[script] = fn
  end
  _G.PlayerFrame = f
  _G.InCombatLockdown = function()
    return false
  end
  _G.UnitExists = function()
    return false
  end
  local o = ns.conceal.opts()
  o.opacity = 0
  o.fadeIn, o.fadeOut = 1, 1
  ns.conceal.init()
  local driver = ns.conceal.Scan.frame.scripts.OnUpdate
  check("conceal fade out installs the driver", driver ~= nil)
  driver(nil, 0.5)
  check("conceal fade out is halfway at half time", f.alpha == 0.5)
  driver(nil, 0.5)
  check("conceal fade out lands on target", f.alpha == 0)
  check("conceal driver removes itself when done", ns.conceal.Scan.frame.scripts.OnUpdate == nil)
  _G.PlayerFrame = nil
  _G.InCombatLockdown, _G.UnitExists = nil, nil
  ns.db = nil
end

do -- conceal polled hover ticker, cast re-hide, opacity snap
  local ns = loadConceal()
  ns.db = {}
  local function fakeFrame()
    local f = { alpha = 1, shown = true, scripts = {}, mouseOver = false }
    function f:SetAlpha(a)
      self.alpha = a
    end
    function f:GetAlpha()
      return self.alpha
    end
    function f:Show()
      self.shown = true
    end
    function f:Hide()
      self.shown = false
    end
    function f:IsShown()
      return self.shown
    end
    function f:IsMouseOver()
      return self.mouseOver == true
    end
    function f:HookScript(script, fn)
      self.scripts[script] = fn
    end
    return f
  end
  _G.PlayerFrame = fakeFrame()
  _G.MainActionBar = fakeFrame()
  _G.StanceBar = fakeFrame()
  _G.PlayerCastingBarFrame = fakeFrame()
  _G.SpellFlyout = fakeFrame()
  _G.SpellFlyout.shown = false
  local tickerStub = nil
  _G.C_Timer = {
    NewTicker = function(secs, fn)
      local t = { secs = secs, fn = fn, cancelled = false }
      function t:Cancel()
        self.cancelled = true
      end
      tickerStub = t
      return t
    end,
  }
  local inCombatNow, targetNow = false, false
  _G.InCombatLockdown = function()
    return inCombatNow
  end
  _G.UnitExists = function(unit)
    return unit == "target" and targetNow
  end
  local o = ns.conceal.opts()
  o.opacity = 35
  o.fadeIn, o.fadeOut = 2, 2
  o.elCastBar = true
  ns.conceal.init()
  check(
    "conceal starts a 0.25s poll ticker",
    tickerStub ~= nil and tickerStub.secs == 0.25 and not tickerStub.cancelled
  )
  o.opacity = 50
  ns.conceal.RowChanged("opacity")
  check("conceal opacity change snaps with no fade", _G.PlayerFrame.alpha == 0.5)
  o.opacity = 35
  ns.conceal.RowChanged("opacity")
  _G.PlayerCastingBarFrame.shown = true
  ns.conceal.Scan.onEvent(nil, "UNIT_SPELLCAST_START", "player")
  check("conceal cast bar re-hides on player cast start", _G.PlayerCastingBarFrame.shown == false)
  _G.PlayerCastingBarFrame.shown = true
  ns.conceal.Scan.onEvent(nil, "UNIT_SPELLCAST_START", "party1")
  check("conceal cast start for another unit does not re-hide", _G.PlayerCastingBarFrame.shown == true)
  ns.conceal.Scan.onEvent(nil, "UNIT_SPELLCAST_CHANNEL_START", "player")
  check("conceal cast bar re-hides on player channel start", _G.PlayerCastingBarFrame.shown == false)
  _G.PlayerFrame.mouseOver = true
  check("conceal pollHover reports a hover change", ns.conceal.Scan.pollHover() == true)
  local driver = ns.conceal.Scan.frame.scripts.OnUpdate
  driver(nil, 2)
  check("conceal polled hover shows the player frame", _G.PlayerFrame.alpha == 1)
  check("conceal steady poll tick does not re-apply", ns.conceal.Scan.pollHover() == false)
  _G.PlayerFrame.mouseOver = false
  tickerStub.fn()
  driver = ns.conceal.Scan.frame.scripts.OnUpdate
  driver(nil, 1)
  check("conceal ticker fade out is halfway at half time", _G.PlayerFrame.alpha == 0.675)
  tickerStub.fn()
  driver(nil, 1)
  check("conceal steady ticker tick does not restart the fade", _G.PlayerFrame.alpha == 0.35)
  _G.SpellFlyout.shown = true
  check("conceal flyout poll tick re-applies", ns.conceal.Scan.pollHover() == true)
  driver = ns.conceal.Scan.frame.scripts.OnUpdate
  driver(nil, 2)
  check(
    "conceal flyout poll keeps bars and stance shown",
    _G.MainActionBar.alpha == 1 and _G.StanceBar.alpha == 1 and _G.PlayerFrame.alpha == 0.35
  )
  _G.SpellFlyout.shown = false
  ns.conceal.Scan.pollHover()
  driver = ns.conceal.Scan.frame.scripts.OnUpdate
  driver(nil, 2)
  check("conceal bars fade again when the flyout closes", _G.MainActionBar.alpha == 0.35 and _G.StanceBar.alpha == 0.35)
  o.enabled = false
  ns.conceal.RowChanged("enabled")
  check("conceal disabling cancels the poll ticker", tickerStub.cancelled == true)
  check("conceal pollHover is inert while disabled", ns.conceal.Scan.pollHover() == false)
  _G.PlayerFrame, _G.MainActionBar, _G.StanceBar, _G.PlayerCastingBarFrame, _G.SpellFlyout = nil, nil, nil, nil, nil
  _G.C_Timer = nil
  _G.InCombatLockdown, _G.UnitExists = nil, nil
  ns.db = nil
end

do -- conceal minimap fades to 0 before hiding, show cancels
  local ns = loadConceal()
  ns.db = {}
  local f = { alpha = 1, shown = true, scripts = {} }
  function f:SetAlpha(a)
    self.alpha = a
  end
  function f:GetAlpha()
    return self.alpha
  end
  function f:Show()
    self.shown = true
  end
  function f:Hide()
    self.shown = false
  end
  function f:IsShown()
    return self.shown
  end
  function f:IsMouseOver()
    return false
  end
  function f:HookScript(script, fn)
    self.scripts[script] = fn
  end
  _G.MinimapCluster = f
  local inCombatNow = false
  _G.InCombatLockdown = function()
    return inCombatNow
  end
  _G.UnitExists = function()
    return false
  end
  local o = ns.conceal.opts()
  o.opacity = 0
  o.fadeIn, o.fadeOut = 0.5, 0.5
  ns.conceal.init()
  check("conceal minimap stays shown at fade start", f.shown == true and f.alpha == 1)
  local driver = ns.conceal.Scan.frame.scripts.OnUpdate
  driver(nil, 0.25)
  check("conceal minimap stays shown mid fade to hidden", f.shown == true and f.alpha == 0.5)
  inCombatNow = true
  ns.conceal.Scan.applyAll()
  driver = ns.conceal.Scan.frame.scripts.OnUpdate
  driver(nil, 0.5)
  check("conceal combat mid fade cancels the minimap hide", f.shown == true and f.alpha == 1)
  inCombatNow = false
  ns.conceal.Scan.applyAll()
  driver = ns.conceal.Scan.frame.scripts.OnUpdate
  driver(nil, 0.25)
  check("conceal minimap fading out again stays shown", f.shown == true and f.alpha == 0.5)
  driver(nil, 0.25)
  check("conceal minimap hides when the fade completes", f.shown == false and f.alpha == 0)
  inCombatNow = true
  ns.conceal.Scan.applyAll()
  driver = ns.conceal.Scan.frame.scripts.OnUpdate
  driver(nil, 0.5)
  check("conceal combat revives the hidden minimap", f.shown == true and f.alpha == 1)
  inCombatNow = false
  ns.conceal.RowChanged("opacity")
  check("conceal opacity change hides the minimap at once", f.shown == false)
  _G.MinimapCluster = nil
  _G.InCombatLockdown, _G.UnitExists = nil, nil
  ns.db = nil
end

do -- conceal settings page builds its rows on a Conceal page
  local ns = loadConceal()
  ns.db = {}
  local pages, registered = {}, {}
  _G.Settings = {
    RegisterVerticalLayoutCategory = function(name)
      return {
        name = name,
        GetID = function()
          return 7
        end,
      }
    end,
    RegisterAddOnCategory = function() end,
    RegisterVerticalLayoutSubcategory = function(parent, name)
      pages[#pages + 1] = name
      return { name = name }
    end,
    RegisterAddOnSetting = function(page, tag, key, state, vartype, label, default)
      registered[key] = true
      return { tag = tag, key = key }
    end,
    CreateCheckbox = function()
      return {}
    end,
    CreateSlider = function()
      return {}
    end,
    CreateSliderOptions = function()
      return {}
    end,
    CreateDropdown = function()
      return {}
    end,
    CreateControlTextContainer = function() end,
    OpenToCategory = function() end,
  }
  _G.SettingsPanel = {
    GetLayout = function()
      return { AddInitializer = function() end }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function()
    return {}
  end
  ns.conceal.init()
  ns.settings.Init()
  local concealPage = false
  for _, name in ipairs(pages) do
    if name == "Conceal" then
      concealPage = true
    end
  end
  check("conceal gathers on a Conceal page", concealPage)
  check(
    "conceal page registers element rows",
    registered.elPlayer
      and registered.elPlayerHC
      and registered.elBar1
      and registered.opacity
      and registered.actionTargetMode
  )
  check("conceal page registers no cast bar hide in combat", not registered.elCastBarHC)
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
  ns.db = nil
end

-- Spelunker module: Master Spelunker marks in the LFG list
local SPELUNKER = {
  "modules/spelunker/Spelunker.lua",
  "modules/spelunker/Data.lua",
  "modules/spelunker/Logic.lua",
  "modules/spelunker/Scan.lua",
}
local function loadSpelunker()
  local ns = loadCore()
  for _, file in ipairs(SPELUNKER) do
    assert(loadfile(file))("VocUI", ns)
  end
  return ns
end

do -- descriptor: registered, sectioned, default on, one toggle only
  local ns = loadSpelunker()
  local found = nil
  for _, mod in ipairs(ns.modules.GetAll()) do
    if mod.name == "spelunker" then
      found = mod
    end
  end
  check("spelunker registers its descriptor", found ~= nil and found.title == "Spelunker")
  check("spelunker lives on a Group Finder page", found ~= nil and found.section == "Group Finder")
  check("spelunker toggle reads Spelunker dungeon marks", found ~= nil and found.toggle == "Spelunker dungeon marks")
  check("spelunker defaults on", found ~= nil and found.default == true)
  check("spelunker defaults are the toggle alone", ns.spelunker.defaults.enabled == true)
  ns.db = {}
  check("spelunker state nests under modules", ns.spelunker.opts() == ns.db.modules.spelunker)
  ns.db = nil
end

do -- Data: every mapped pair, mismatches, and coverage invariants
  local ns = loadSpelunker()
  local Data, Logic = ns.spelunker.Data, ns.spelunker.Logic
  local mapped, criteriaSeen = 0, {}
  for lfg, criteria in pairs(Data.MAP) do
    mapped = mapped + 1
    for _, name in ipairs(criteria) do
      criteriaSeen[name] = (criteriaSeen[name] or 0) + 1
    end
    check("criteriaFor round-trips " .. lfg, Logic.criteriaFor(lfg) == criteria)
  end
  check("23 list spellings map to Master criteria", mapped == 23)
  local criteriaCount = 0
  for name, seen in pairs(criteriaSeen) do
    criteriaCount = criteriaCount + 1
    check("criteria credited at least once: " .. name, seen >= 1)
  end
  check("17 distinct criteria covered", criteriaCount == 17 and #Data.CRITERIA == 17)
  check("Zul'Farak spelling bridge", Logic.criteriaFor("Zul'Farak")[1] == "Zul'Farrak")
  check("Sunken Temple whole-name bridge", Logic.criteriaFor("Sunken Temple")[1] == "The Temple of Atal'Hakkar")
  check("Dire Maul hyphen bridges", Logic.criteriaFor("Dire Maul - East")[1] == "Dire Maul: East")
  check(
    "Dire Maul north and west bridges",
    Logic.criteriaFor("Dire Maul - North")[1] == "Dire Maul: North"
      and Logic.criteriaFor("Dire Maul - West")[1] == "Dire Maul: West"
  )
  local strat = Logic.criteriaFor("Stratholme")
  check(
    "Stratholme covers both wings",
    strat ~= nil and strat[1] == "Stratholme: Live" and strat[2] == "Stratholme: Dead"
  )
  for name in pairs(Data.UNMAPPED) do
    check("unmapped stays unmapped: " .. name, Logic.criteriaFor(name) == nil and Data.MAP[name] == nil)
  end
  check(
    "live listing spellings map wing for wing",
    Logic.criteriaFor("Stratholme (Main Gate)")[1] == "Stratholme: Live"
      and Logic.criteriaFor("Stratholme (Service Gate)")[1] == "Stratholme: Dead"
      and Logic.criteriaFor("Dire Maul (East)")[1] == "Dire Maul: East"
      and Logic.criteriaFor("Dire Maul (North)")[1] == "Dire Maul: North"
      and Logic.criteriaFor("Dire Maul (West)")[1] == "Dire Maul: West"
  )
  check(
    "alias spellings map, colon forms as list input never do",
    Logic.criteriaFor("Zul'Farrak")[1] == "Zul'Farrak" and Logic.criteriaFor("Dire Maul: East") == nil
  )
  check(
    "junk names never map",
    Logic.criteriaFor(nil) == nil
      and Logic.criteriaFor("") == nil
      and Logic.criteriaFor("uldaman") == nil
      and Logic.criteriaFor(" Uldaman ") == nil
  )
end

do -- Logic: completion, row state, summary, stale refresh
  local ns = loadSpelunker()
  local Logic = ns.spelunker.Logic
  local none = Logic.buildCompleted({})
  check(
    "none complete: nothing earns a mark",
    Logic.rowState("Uldaman", none) == "incomplete" and not Logic.isComplete("Uldaman", none)
  )
  local rows = {}
  for _, name in ipairs(ns.spelunker.Data.CRITERIA) do
    rows[#rows + 1] = { name = name, completed = true }
  end
  local all = Logic.buildCompleted(rows)
  local everyMapped = true
  for _, name in ipairs(Logic.mappedNames()) do
    everyMapped = everyMapped and Logic.isComplete(name, all)
  end
  check("all complete: every mapped dungeon earns a mark", everyMapped)
  local halfStrat = Logic.buildCompleted({ { name = "Stratholme: Live", completed = true } })
  check("Stratholme waits for both wings", Logic.rowState("Stratholme", halfStrat) == "incomplete")
  halfStrat["Stratholme: Dead"] = true
  check("Stratholme completes with both wings", Logic.rowState("Stratholme", halfStrat) == "complete")
  check(
    "unmapped reads unmapped at any state",
    Logic.rowState("Molten Core", all) == "unmapped" and Logic.rowState(nil, all) == "unmapped"
  )
  check(
    "junk criteria rows credit nothing",
    Logic.buildCompleted({ { name = "Uldaman" }, { completed = true }, "x" }).Uldaman == nil
  )
  local summary = Logic.summarize(
    { "Uldaman", "Scholomance", "Molten Core" },
    Logic.buildCompleted({ { name = "Uldaman", completed = true } })
  )
  check(
    "summary counts mapped, complete, remaining, unmapped",
    summary.mapped == 2 and summary.complete == 1 and summary.remaining == 1 and summary.unmapped == 1
  )
  check("summary of junk is all zero", Logic.summarize(nil, nil).mapped == 0)
  local crit = Logic.criteriaSummary(Logic.buildCompleted({ { name = "Uldaman", completed = true } }))
  check(
    "criteria summary counts distinct criteria once",
    crit.total == 17 and crit.complete == 1 and crit.remaining == 16
  )
  local liveOnly = Logic.buildCompleted({ { name = "Stratholme: Live", completed = true } })
  check(
    "listing wings credit separately",
    Logic.rowState("Stratholme (Main Gate)", liveOnly) == "complete"
      and Logic.rowState("Stratholme (Service Gate)", liveOnly) == "incomplete"
  )
  -- stale-state refresh: rebuilding from fresh rows drops old credit
  local before = Logic.buildCompleted({ { name = "Uldaman", completed = true } })
  local after = Logic.buildCompleted({ { name = "Uldaman", completed = false } })
  check(
    "a fresh read replaces stale credit",
    Logic.rowState("Uldaman", before) == "complete" and Logic.rowState("Uldaman", after) == "incomplete"
  )
end

do -- Scan: live criteria read, pooled mark, disabled means untouched
  local ns = loadSpelunker()
  ns.db = {}
  local live = {
    { "Razorfen Downs", false },
    { "Uldaman", true },
    { "Stratholme: Live", true },
    { "Stratholme: Dead", false },
  }
  _G.GetAchievementNumCriteria = function()
    return #live
  end
  _G.GetAchievementCriteriaInfo = function(_, i)
    return live[i][1], 0, live[i][2]
  end
  local doneSet = ns.spelunker.Scan.refreshCompletion()
  check("scan reads criteria live", doneSet.Uldaman == true and doneSet["Razorfen Downs"] == nil)
  local function fakeRow(text)
    local row = { instanceName = {
      GetText = function()
        return text
      end,
    } }
    function row.CreateTexture()
      local mark = { shown = false }
      function mark.SetAtlas() end
      function mark.SetSize() end
      function mark.SetPoint() end
      function mark.Show()
        mark.shown = true
      end
      function mark.Hide()
        mark.shown = false
      end
      return mark
    end
    return row
  end
  local uldaman = fakeRow("Uldaman")
  check(
    "completed row earns its mark",
    ns.spelunker.Scan.markRow(uldaman, "Uldaman", uldaman.instanceName) == "complete"
      and uldaman.vocSpelunkerMark.shown == true
  )
  local strat = fakeRow("Stratholme")
  check(
    "half-done Stratholme stays unmarked",
    ns.spelunker.Scan.markRow(strat, "Stratholme", strat.instanceName) == "incomplete" and strat.vocSpelunkerMark == nil
  )
  -- The listing window's own rows: Main Gate credits Live alone.
  local mainGate = fakeRow("Stratholme (Main Gate)")
  mainGate.NameButton = { Name = mainGate.instanceName }
  check(
    "listing Main Gate marks on Live alone",
    ns.spelunker.Scan.markRow(mainGate, "Stratholme (Main Gate)", mainGate.NameButton.Name) == "complete"
      and mainGate.vocSpelunkerMark.shown == true
  )
  local serviceGate = fakeRow("Stratholme (Service Gate)")
  check(
    "listing Service Gate waits for Dead",
    ns.spelunker.Scan.markRow(serviceGate, "Stratholme (Service Gate)", serviceGate.instanceName) == "incomplete"
      and serviceGate.vocSpelunkerMark == nil
  )
  local header = fakeRow("Dungeons")
  check(
    "header rows stay unmarked",
    ns.spelunker.Scan.markRow(header, nil, nil) == "unmapped" and header.vocSpelunkerMark == nil
  )
  -- Story 3: criteria flips, next repaint shows the mark, no reload
  live[4][2] = true
  ns.spelunker.Scan.refreshCompletion()
  check(
    "fresh completion marks without a reload",
    ns.spelunker.Scan.markRow(strat, "Stratholme", strat.instanceName) == "complete"
      and strat.vocSpelunkerMark.shown == true
  )
  check(
    "fresh Dead completion marks Service Gate too",
    ns.spelunker.Scan.markRow(serviceGate, "Stratholme (Service Gate)", serviceGate.instanceName) == "complete"
      and serviceGate.vocSpelunkerMark.shown == true
  )
  ns.spelunker.opts().enabled = false
  check(
    "disabled leaves the row untouched",
    ns.spelunker.Scan.markRow(strat, "Stratholme", strat.instanceName) == "off"
      and strat.vocSpelunkerMark.shown == false
  )
  ns.spelunker.opts().enabled = true
  local said = capturePrint(function()
    ns.spelunker.Slash("")
  end)
  check("slash reports what remains", said[1] ~= nil and said[1]:find("still incomplete", 1, true) ~= nil)
  _G.GetAchievementNumCriteria, _G.GetAchievementCriteriaInfo = nil, nil
  ns.db = nil
end

print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail > 0 and 1 or 0)
