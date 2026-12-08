local _, ns = ...
local consumables = {}
ns.consumables = consumables

-- Auto Consumables: General Macros that always use the best available
-- item or spell in the player's bags. The player presses the key; the
-- module keeps the macro text. Five macros: AutoPotion, AutoManaPotion,
-- AutoFood, AutoDrink, AutoBandage. Options live on the module's own
-- window screen: explainer notes, then one header plus rows per macro.

consumables.SECTION = "modules.consumables"
consumables.MACROS = { "AutoPotion", "AutoManaPotion", "AutoFood", "AutoDrink", "AutoBandage" }

-- Defaults mirror the replaced addon's shelf state: everything the
-- player must opt into stays off, the rejuvenation and Cavedweller
-- steps stay on. Per-spell toggles ("spell_<id>") are added below,
-- one per healing spell the game version offers, all on.
consumables.defaults = {
  enabled = true,
  includeStopcasting = false,
  goBackToFirstHeal = false,
  lowPriorityHealthstones = false,
  witheringPotions = false,
  cavedwellerDelight = true,
  heartseekingInjector = false,
  includeRejuvenationPotions = true,
  includeBuffFood = false,
  soulburn = false,
}

-- Per-spell toggles default on for every offered spell, whatever the
-- version: "spell_<id>", or the group key for the Naaru set.
local spellDefaultsDone = false
local function ensureSpellDefaults()
  if spellDefaultsDone then
    return
  end
  spellDefaultsDone = true
  local Data = ns.consumables.Data
  if Data == nil or type(Data.spells) ~= "table" then
    return
  end
  for _, list in pairs(Data.spells) do
    if type(list) == "table" then
      for _, entry in ipairs(list) do
        if type(entry) == "table" then
          local key = entry.key or (entry.id ~= nil and ("spell_" .. tostring(entry.id)) or nil)
          if key ~= nil and consumables.defaults[key] == nil then
            consumables.defaults[key] = true
          end
        end
      end
    end
  end
end

-- The live state table: VocUIDB.modules.consumables and nowhere else.
function consumables.opts()
  ensureSpellDefaults()
  return ns.config.Section(consumables.SECTION, consumables.defaults)
end

function consumables.init()
  consumables.Scan.init()
end

-- Option flips apply live: the enabled toggle starts or stops the
-- scanner, anything else rebuilds on the next bag-settle tick.
function consumables.RowChanged(key)
  if key == "enabled" then
    consumables.Scan.setEnabled(consumables.opts().enabled)
  else
    consumables.Scan.applyOptions()
  end
end

consumables.descriptor = {
  name = "consumables",
  title = "Auto Consumables",
  job = "Best-item macros for potions, mana, food, drink, and bandages",
  default = true,
  section = "Action Bars",
  init = function()
    consumables.init()
  end,
  State = function()
    return consumables.opts()
  end,
  Defaults = function()
    return consumables.defaults
  end,
  Options = function()
    return consumables.BuildOptions()
  end,
  RowChanged = function(key)
    consumables.RowChanged(key)
  end,
  OnAction = function(action)
    consumables.OnAction(action)
  end,
}

ns.modules.Register(consumables.descriptor)
