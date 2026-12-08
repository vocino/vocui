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

-- Settings.lua: one native category; modules add their own sections
do
  local categories, openedID, headers = {}, nil, {}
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
  local builtWith = {}
  ns.modules.Register({
    name = "demo",
    job = "x",
    init = function() end,
    BuildPanel = function(cat)
      builtWith[#builtWith + 1] = cat
    end,
  })
  ns.modules.Register({
    name = "oops",
    job = "x",
    init = function() end,
    BuildPanel = function()
      error("panel boom")
    end,
  })
  local said = {}
  ns.say = function(msg)
    said[#said + 1] = msg
  end
  ns.settings.Init()
  check("one category for the package", #categories == 1 and categories[1].name == "VocUI")
  check("module sections build against the category", #builtWith == 1 and builtWith[1] == categories[1])
  check("a broken panel never breaks the package", #said == 1 and said[1]:find("oops", 1, true) ~= nil)
  check("slash-line note added", headers[1] == "More on the slash line: /vui help")
  ns.settings.Open()
  check("open goes to the category", openedID == 7)
  ns.settings.Init()
  check("init builds the category once", #categories == 1)
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end

-- Settings.lua: no modules yet, so the panel says where sections go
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
    headers[1] == "No modules installed yet: modules add their own sections here"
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

-- Settings.lua Init: an unavailable module gets no page
do
  local builtPages, subcats = {}, {}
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
  }
  local ns = loadCore()
  ns.db = {}
  ns.modules.Register({
    name = "here",
    job = "x",
    init = function() end,
    IsAvailable = function()
      return true
    end,
    BuildPanel = function(page)
      builtPages[#builtPages + 1] = page
    end,
  })
  ns.modules.Register({
    name = "gone",
    job = "x",
    init = function() end,
    IsAvailable = function()
      return false
    end,
    BuildPanel = function(page)
      builtPages[#builtPages + 1] = page
    end,
  })
  ns.settings.Init()
  check(
    "unavailable modules get no page",
    #subcats == 6 and subcats[6].name == "here" and #builtPages == 1 and builtPages[1] == subcats[6]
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
-- Settings.lua: future-area sections frame the native subgroups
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
  }
  local notes = {}
  _G.SettingsPanel = {
    GetLayout = function(_, page)
      return {
        AddInitializer = function(_, init)
          notes[page] = notes[page] or {}
          notes[page][#notes[page] + 1] = init
        end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end
  local ns = loadCore()
  ns.db = {}
  check("section pages read nil before init", ns.settings.SectionPage("Interface") == nil)
  ns.settings.Init()
  check("five future-area sections", #pages == 5)
  local names = {}
  for _, p in ipairs(pages) do
    names[#names + 1] = p.name
  end
  check(
    "sections mirror the native subgroups",
    table.concat(names, "|") == "Interface|Action Bars|Combat|Social|Nameplates"
  )
  local first = ns.settings.SectionPage("Interface")
  check("section pages are retrievable", first ~= nil and notes[first][1] == "Chrome, panels, and readout placement")
  check(
    "blank sections hold the future",
    notes[first][2] == "Nothing here yet: this page holds the area's future options"
  )
  check("unknown sections read nil", ns.settings.SectionPage("Bogus") == nil and ns.settings.SectionPage(nil) == nil)
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end

-- Settings.lua: sections need the subcategory API, silence without it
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
  check("sections skip without the subcategory API", ns.settings.SectionPage("Combat") == nil)
  check(
    "empty note survives the sections",
    headers[1] == "No modules installed yet: modules add their own sections here"
  )
  _G.Settings, _G.SettingsPanel, _G.CreateSettingsListSectionHeaderInitializer = nil, nil, nil
end
-- Drawer module: a macro directive becomes a flyout action list
local DRAWER = {
  "modules/drawer/Drawer.lua",
  "modules/drawer/Parse.lua",
  "modules/drawer/Flyout.lua",
  "modules/drawer/Scan.lua",
  "modules/drawer/Editor.lua",
  "modules/drawer/Panel.lua",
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
  check("drawer defaults on", found ~= nil and found.default == true)
end

-- Drawer settings: VocUI > Action Bars > Drawer, five rows on the module page
do
  local notes = {}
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
    RegisterAddOnSetting = function(page, variable, key, tbl, vtype, label, default)
      local s = { page = page, key = key, vtype = vtype }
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
    GetLayout = function(_, page)
      return {
        AddInitializer = function(_, init)
          notes[page] = notes[page] or {}
          notes[page][#notes[page] + 1] = init
        end,
      }
    end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(text)
    return text
  end
  local ns = loadDrawer()
  ns.db = {}
  local built = 0
  local builtWith = nil
  local fake = {
    descriptor = { name = "fake", section = "Action Bars" },
    opts = function()
      return ns.config.Section("modules.fake", { enabled = true })
    end,
    defaults = { enabled = true },
    OPTIONS = {
      { key = "enabled", kind = "checkbox", label = "On", tooltip = "Toggle" },
    },
  }
  ns.modules.Register({
    name = "fake",
    job = "x",
    descriptor = fake.descriptor,
    init = function() end,
    BuildPanel = function(page)
      builtWith = page
      built = ns.settings.BuildModulePage(fake, page)
    end,
  })
  local flatBuiltWith = nil
  ns.modules.Register({
    name = "drawer",
    title = "Drawer",
    section = "Action Bars",
    init = function() end,
    BuildPanel = function(page)
      flatBuiltWith = page
    end,
  })
  ns.settings.Init()
  local section = ns.settings.SectionPage("Action Bars")
  check("action bars section exists", section ~= nil and section.name == "Action Bars")
  check(
    "section modules nest under the section",
    builtWith ~= section and builtWith.parent == section and builtWith.name == "fake" and built == 1
  )
  check(
    "flat descriptors nest the same way",
    flatBuiltWith ~= section and flatBuiltWith.parent == section and flatBuiltWith.name == "Drawer"
  )
  check("claimed sections drop the empty line", #notes[section] == 1)
  local combatPage = ns.settings.SectionPage("Combat")
  check("childless sections keep the empty line", #notes[combatPage] == 2)
  ns.drawer.panelBuilt = nil
  local drawerPage = _G.Settings.RegisterVerticalLayoutSubcategory(section, "Drawer")
  local rows = ns.drawer.BuildPanel(drawerPage)
  check("drawer builds five rows", rows == 5)
  check(
    "drawer state nests under modules",
    ns.db.modules.drawer.enabled == true and ns.db.modules.drawer.closeAfterClick == true
  )
  ns.config.Set("modules.drawer", "singleRow", true)
  check("drawer options apply live", ns.drawer.opts().singleRow == true)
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

-- Drawer scan: roster reads, combat defers, options gate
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

print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail > 0 and 1 or 0)
