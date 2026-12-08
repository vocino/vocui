local _, ns = ...
local drawer = {}
ns.drawer = drawer

-- Drawer: flyout drawers from macro directives, under the VocUI module
-- contract. A macro carrying #vui:drawer (or the legacy #plumber:drawer
-- from the addon this replaces) pops a secure flyout of buttons, one
-- per #/command line: spells, items, mounts, pets, macros, professions.
-- Options live on the module's own window screen; the area row carries
-- the enable toggle and a chevron to it.

drawer.SECTION = "modules.drawer"

-- Defaults are the product: the drawer closes itself after a click,
-- grids four across, shows even the unusable (dimmed), and refreshes
-- on the cheap events only.
drawer.defaults = {
  enabled = true,
  closeAfterClick = true,
  singleRow = false,
  hideUnusable = false,
  updateFrequently = false,
}

-- The live state table: VocUIDB.modules.drawer and nowhere else.
function drawer.opts()
  return ns.config.Section(drawer.SECTION, drawer.defaults)
end

drawer.descriptor = {
  name = "drawer",
  title = "Drawer",
  job = "Flyout drawers from macro directives",
  default = true,
  section = "Action Bars",
  init = function()
    drawer.init()
  end,
  State = function()
    return drawer.opts()
  end,
  Defaults = function()
    return drawer.defaults
  end,
  Options = function()
    return drawer.BuildOptions()
  end,
  RowChanged = function(key)
    drawer.RowChanged(key)
  end,
  Slash = function(rest)
    drawer.Slash(rest)
  end,
}

-- The core loads modules from descriptors only; registering here puts
-- the drawer in the tree, on the Action Bars section page.
ns.modules.Register(drawer.descriptor)
