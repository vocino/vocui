local _, ns = ...
local consumables = {}
ns.consumables = consumables

-- Consumables: character-specific macros that always use the best
-- available item or spell in the player's bags. The player presses
-- the key; the module keeps the macro text. Six macros: AutoPotion,
-- AutoManaPotion, AutoFood, AutoDrink, AutoBandage, AutoScroll. The
-- master toggle lives on the Action Bars section page; everything
-- else is baked in: Well Fed first for food, every known heal in the
-- potion order, rejuvenation counted, Stamina first for scrolls.

consumables.SECTION = "modules.consumables"
consumables.MACROS = { "AutoPotion", "AutoManaPotion", "AutoFood", "AutoDrink", "AutoBandage", "AutoScroll" }

-- The toggle is the whole interface. Behavior below mirrors the
-- replaced addon's shelf state, with Well Fed prioritized: buff food
-- counts and wins.
consumables.defaults = {
  enabled = true,
}

-- The live state table: VocUIDB.modules.consumables and nowhere else.
function consumables.opts()
  return ns.config.Section(consumables.SECTION, consumables.defaults)
end

function consumables.init()
  consumables.Scan.init()
end

-- The toggle starts or stops the scanner; anything else rebuilds on
-- the next bag-settle tick.
function consumables.RowChanged(key)
  if key == "enabled" then
    consumables.Scan.setEnabled(consumables.opts().enabled)
  else
    consumables.Scan.applyOptions()
  end
end

-- The registry holds this descriptor, so the core reads the
-- toggle's state and change callback straight off it.
consumables.descriptor = {
  name = "consumables",
  title = "Consumables",
  toggle = "Auto Consumables",
  job = "Best-item macros for potions, mana, food, drink, bandages, and scrolls",
  off = "The six macros stop updating and keep their last item",
  default = true,
  section = "Action Bars",
  opts = function()
    return consumables.opts()
  end,
  defaults = consumables.defaults,
  RowChanged = function(key)
    consumables.RowChanged(key)
  end,
  init = function()
    consumables.init()
  end,
}

ns.modules.Register(consumables.descriptor)
