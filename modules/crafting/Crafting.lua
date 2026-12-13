local _, ns = ...
local crafting = {}
ns.crafting = crafting

-- Crafting: recipes a vendor trip would unlock. When the professions
-- recipe list shows a learned recipe with no craftable count, the
-- module rechecks its reagents: anything missing that a merchant
-- sells (remembered from vendor visits) lifts the count, and the row
-- reads [+N] with the shopping list on hover. The master toggle
-- lives on the Crafting section page; everything else is baked in.

crafting.SECTION = "modules.crafting"

-- The toggle is the whole interface. vendor remembers every
-- gold-price merchant row seen, so the memory survives the session.
crafting.defaults = {
  enabled = true,
  vendor = {},
}

-- The live state table: VocUIDB.modules.crafting and nowhere else.
function crafting.opts()
  return ns.config.Section(crafting.SECTION, crafting.defaults)
end

function crafting.init()
  crafting.Scan.init()
end

-- The toggle starts or stops the merchant watch and repaints the
-- recipe list; nothing else rebuilds, so anything else is a no-op.
function crafting.RowChanged(key)
  if key == "enabled" then
    crafting.Scan.setEnabled(crafting.opts().enabled)
  end
end

-- The registry holds this descriptor, so the core reads the
-- toggle's state and change callback straight off it.
crafting.descriptor = {
  name = "crafting",
  title = "Crafting",
  toggle = "Vendor Craft Counts",
  job = "Marks recipes a vendor trip would unlock, with the shopping list on hover",
  off = "Recipe rows stop gaining vendor counts",
  default = true,
  section = "Crafting",
  opts = function()
    return crafting.opts()
  end,
  defaults = crafting.defaults,
  RowChanged = function(key)
    crafting.RowChanged(key)
  end,
  init = function()
    crafting.init()
  end,
}

ns.modules.Register(crafting.descriptor)
