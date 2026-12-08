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
  check(
    "job note leads, slash-line note closes",
    headers[1] == "demo job" and headers[#headers] == "More on the slash line: /vui help"
  )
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
    version = "forever",
    counts = {},
    known = {},
    minLevel = {},
    playerLevel = 80,
    firstAid = 300,
    battleground = nil,
    mapID = nil,
    isRetail = false,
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
  check("forever pots lead with major", Data.pots.forever[1].id == 13446)
  check("retail pots lead with silvermoon", Data.pots.retail[1].id == 271884)
  check("stub versions stay empty", #Data.pots.classic == 0 and #Data.mana.tbc == 0)
  check("healthstones strongest first", Data.healthstones.forever[1] == 19013)
  check("retail healthstones listed", #Data.healthstones.retail == 2 and Data.healthstones.retail[1] == 5512)
  check("delight is retail only", #Data.delight.forever == 0 and #Data.delight.retail == 5)
  check("delight serum first", Data.delight.retail[1].id == 241306)
  check(
    "talents name the cooldown spells",
    Data.talents.retail[238100].spell == 19236 and Data.talents.retail[238100].seconds == 20
  )
  local hasGroup = false
  for _, entry in ipairs(Data.spells.retail) do
    if entry.key == "spell_naaru" and #entry.ids == 9 then
      hasGroup = true
    end
  end
  check("naaru rides one entry", hasGroup)
  local ranks = 0
  for _, entry in ipairs(Data.spells.forever) do
    if entry.id == 19236 and entry.ranks ~= nil then
      ranks = #entry.ranks
    end
  end
  check("desperate prayer ranks travel", ranks == 7)
end

do
  local ns = loadConsumables()
  _G.GetBuildInfo = function()
    return "Forever", "1.60.1", "16001", 16001
  end
  check("forever detected by toc", ns.consumables.Data.version() == "forever")
  _G.GetBuildInfo = nil
  _G.WOW_PROJECT_ID = nil
  check("unknown client reads nil", ns.consumables.Data.version() == nil)
  _G.GetBuildInfo = function()
    return "Retail", "11.2.7", "64055", 64055
  end
  _G.WOW_PROJECT_ID = 1
  _G.WOW_PROJECT_MAINLINE = 1
  check("retail detected by project", ns.consumables.Data.version() == "retail")
  _G.GetBuildInfo = nil
  _G.WOW_PROJECT_ID = nil
  _G.WOW_PROJECT_MAINLINE = nil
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
  local ctx = stubCtx(ns, { version = "retail", counts = { [191371] = 1, [207041] = 1, [13446] = 1 } })
  local picks = Build.potions(ctx)
  local kept = {}
  for _, e in ipairs(picks) do
    kept[e.id] = true
  end
  check("withering never counts", kept[191371] == nil and kept[207041] == nil and kept[13446] ~= nil)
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
    version = "retail",
    isRetail = true,
    counts = { [5512] = 2, [271884] = 5 },
    minLevel = {},
    known = { [385899] = true },
    spellName = function(id)
      if id == 385899 then
        return "Soulburn"
      end
      return nil
    end,
  })
  local text = Build.macroText("potion", ctx)
  check("no soulburn opener, ever", text:find("/cast %[combat%]", 1) == nil)
  check("stones still lead on retail", text:find("item:5512, item:271884", 1, true) ~= nil)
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
  _G.CreateMacro = function(name, icon, body)
    edited[name] = body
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
  _G.GetNumMacros = function()
    return 120, 0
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
  _G.GetMacroIndexByName, _G.GetNumMacros = nil, nil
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
    version = "retail",
    isRetail = true,
    counts = { [5512] = 2, [271884] = 5 },
    known = {},
    spellName = function(id)
      return nil
    end,
  })
  local text = Build.macroText("potion", base)
  check("healthstones lead with plain reset", text:find("reset=combat item:5512", 1, true) ~= nil)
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

print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail > 0 and 1 or 0)
