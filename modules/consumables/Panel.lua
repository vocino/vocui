local _, ns = ...
local consumables = ns.consumables
local Build = consumables.Build
local Scan = consumables.Scan
local Data = consumables.Data
local Panel = {}
consumables.Panel = Panel

-- Six sub-pages under the module's Action Bars page: an explainer plus one
-- page per macro. Each page holds its toggle rows and a show button
-- that lists what the macro will use, with icons, in chat.

local function sayLines(header, lines)
  ns.say(header)
  for _, line in ipairs(lines) do
    print("  " .. line)
  end
end

local function showIcon(icon, text, count)
  local line = ""
  if type(icon) == "string" and icon ~= "" then
    line = "|T" .. icon .. ":0|t "
  end
  line = line .. tostring(text)
  if type(count) == "number" and count > 1 then
    line = line .. " x" .. tostring(count)
  end
  return line
end

function Panel.show(kind, title)
  local ctx = Scan.snapshot()
  if ctx == nil then
    ns.say("consumables are off")
    return
  end
  local lines = Build.describe(kind, ctx)
  if #lines == 0 then
    ns.say("nothing usable for " .. title)
    return
  end
  local out = {}
  for _, entry in ipairs(lines) do
    out[#out + 1] = showIcon(entry.icon, entry.text, entry.count)
  end
  if kind == "potion" then
    sayLines(title .. " order", out)
  else
    sayLines(title .. " first", out)
  end
end

local function spellRows(version)
  local rows = {}
  local list = (version and Data.spells[version]) or {}
  for _, entry in ipairs(list) do
    local id = entry.id or (entry.ids and entry.ids[1])
    local name = nil
    if id ~= nil and Scan.spellName ~= nil then
      name = Scan.spellName(id)
    end
    name = name or ("Spell " .. tostring(id or "?"))
    rows[#rows + 1] = {
      key = Build.spellKey(entry),
      kind = "checkbox",
      label = name,
      tooltip = "Use " .. name .. " in AutoPotion when known",
    }
  end
  return rows
end

local function buttonRow(label, tooltip, action)
  return { kind = "button", label = label, tooltip = tooltip, action = action }
end

function Panel.buildInto(page, rows, tag)
  local opts = consumables.opts()
  return ns.settings.BuildPage(
    page,
    "VocUI_consumables_" .. tag .. "_",
    opts,
    consumables.defaults,
    rows,
    opts.enabled,
    function(key)
      consumables.RowChanged(key)
    end
  )
end

function Panel.build(page)
  local version = Scan.version()
  if version == nil then
    version = "forever"
  end
  local built = Panel.buildInto(page, {
    {
      key = "enabled",
      kind = "checkbox",
      label = "Enable consumables",
      tooltip = "Keep the five auto macros on the best available item or spell",
    },
  }, "main")
  local sub = ns.settings.AddSubPage
  local info = sub ~= nil and sub(page, "Info") or nil
  local potion = sub ~= nil and sub(page, "AutoPotion") or nil
  local mana = sub ~= nil and sub(page, "AutoManaPotion") or nil
  local food = sub ~= nil and sub(page, "AutoFood") or nil
  local drink = sub ~= nil and sub(page, "AutoDrink") or nil
  local bandage = sub ~= nil and sub(page, "AutoBandage") or nil
  if info == nil or potion == nil or mana == nil or food == nil or drink == nil or bandage == nil then
    if ns.settings.AddNote ~= nil then
      for _, line in ipairs(Panel.infoLines()) do
        ns.settings.AddNote(page, line)
      end
    end
    local sections = {
      { label = "AutoPotion", rows = Panel.potionRows(version), tag = "fallback-potion" },
      { label = "AutoManaPotion", rows = Panel.manaRows(), tag = "fallback-mana" },
      { label = "AutoFood", rows = Panel.foodRows(), tag = "fallback-food" },
      { label = "AutoDrink", rows = Panel.drinkRows(), tag = "fallback-drink" },
      { label = "AutoBandage", rows = Panel.bandageRows(), tag = "fallback-bandage" },
    }
    for _, section in ipairs(sections) do
      local rows = { { kind = "header", label = section.label } }
      for _, row in ipairs(section.rows) do
        rows[#rows + 1] = row
      end
      built = built + Panel.buildInto(page, rows, section.tag)
    end
    return built
  end
  Panel.buildInfo(info)
  Panel.buildPotion(potion, version)
  Panel.buildMana(mana)
  Panel.buildFood(food)
  Panel.buildDrink(drink)
  Panel.buildBandage(bandage)
  return built
end

function Panel.infoLines()
  return {
    "Auto Consumables keeps five General Macros on the best available item or spell in your bags. You press the key; the module rewrites the macro.",
    "Macros update on login, reload, bag changes, talent and equipment changes, and after combat. Leave a macro slot free; with MegaMacro installed, matching Global macros update instead.",
  }
end

function Panel.buildInfo(page)
  if ns.settings.AddNote == nil then
    return 0
  end
  for _, text in ipairs(Panel.infoLines()) do
    ns.settings.AddNote(page, text)
  end
  return #Panel.infoLines()
end

function Panel.potionRows(version)
  local rows = spellRows(version)
  rows[#rows + 1] = {
    key = "includeStopcasting",
    kind = "checkbox",
    label = "Include stopcasting",
    tooltip = "Start the macro with /stopcasting",
  }
  rows[#rows + 1] = {
    key = "goBackToFirstHeal",
    label = "Go back to first heal once its cooldown is over",
    kind = "checkbox",
    tooltip = "Reset the sequence to its first heal when that heal is ready again",
  }
  rows[#rows + 1] = {
    key = "lowPriorityHealthstones",
    kind = "checkbox",
    label = "Low priority Healthstones",
    tooltip = "Use Healthstones after potions instead of before them",
  }
  rows[#rows + 1] = {
    key = "witheringPotions",
    kind = "checkbox",
    label = "Withering potions",
    tooltip = "Include Withering and Withering Dreams potions in the order",
  }
  rows[#rows + 1] = {
    key = "cavedwellerDelight",
    kind = "checkbox",
    label = "Cavedweller's Delight",
    tooltip = "Add a Cavedweller's Delight step after the potions",
  }
  rows[#rows + 1] = {
    key = "heartseekingInjector",
    kind = "checkbox",
    label = "Heartseeking Health Injector",
    tooltip = "Fire the equipped injector before anything else, Retail only",
  }
  rows[#rows + 1] = {
    key = "soulburn",
    kind = "checkbox",
    label = "Soulburn",
    tooltip = "Open with Soulburn on a warlock with a Healthstone ready, Retail only",
  }
  rows[#rows + 1] = buttonRow("Show", "List the potion order in chat with icons", "showPotion")
  return rows
end

function Panel.buildPotion(page, version)
  return Panel.buildInto(page, Panel.potionRows(version), "potion")
end

function Panel.manaRows()
  return {
    {
      key = "includeRejuvenationPotions",
      kind = "checkbox",
      label = "Include rejuvenation potions",
      tooltip = "Count health plus mana potions as mana potions",
    },
    buttonRow("Show", "List the mana potion that will be used", "showMana"),
  }
end

function Panel.buildMana(page)
  return Panel.buildInto(page, Panel.manaRows(), "mana")
end

function Panel.foodRows()
  return {
    {
      key = "includeBuffFood",
      kind = "checkbox",
      label = "Include buff food",
      tooltip = "Count Well Fed and buff food, strongest first",
    },
    buttonRow("Show", "List the food that will be used", "showFood"),
  }
end

function Panel.buildFood(page)
  return Panel.buildInto(page, Panel.foodRows(), "food")
end

function Panel.drinkRows()
  return {
    {
      key = "includeBuffFood",
      kind = "checkbox",
      label = "Include buff food",
      tooltip = "Count buff drinks, strongest first",
    },
    buttonRow("Show", "List the drink that will be used", "showDrink"),
  }
end

function Panel.buildDrink(page)
  return Panel.buildInto(page, Panel.drinkRows(), "drink")
end

function Panel.bandageRows()
  return {
    buttonRow("Show", "List the bandage that will be used", "showBandage"),
  }
end

function Panel.buildBandage(page)
  return Panel.buildInto(page, Panel.bandageRows(), "bandage")
end

function consumables.BuildPanel(page)
  return Panel.build(page)
end

function consumables.RowChanged(key)
  if key == "showPotion" then
    Panel.show("potion", "AutoPotion")
  elseif key == "showMana" then
    Panel.show("mana", "AutoManaPotion")
  elseif key == "showFood" then
    Panel.show("food", "AutoFood")
  elseif key == "showDrink" then
    Panel.show("drink", "AutoDrink")
  elseif key == "showBandage" then
    Panel.show("bandage", "AutoBandage")
  elseif key == "enabled" then
    Scan.setEnabled(consumables.opts().enabled)
  else
    Scan.applyOptions()
  end
end

function consumables.init()
  Scan.init()
end
