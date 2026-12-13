local _, ns = ...
local drawer = {}
ns.drawer = drawer

-- Drawer: flyout drawers from macro directives, under the VocUI module
-- contract. A macro carrying #vui:drawer (or the legacy #plumber:drawer
-- from the addon this replaces) pops a secure flyout of buttons, one
-- per #/command line: spells, items, mounts, pets, macros, professions.
-- The drawer's toggle lives on the Action Bars section page; everything
-- else is the product, not an option.

drawer.SECTION = "modules.drawer"

-- The drawer closes itself after a click, grids four across, shows
-- even the unusable (dimmed), and refreshes on the cheap events
-- only. Baked in, not options: the toggle is the whole interface.
drawer.defaults = {
  enabled = true,
}

-- The live state table: VocUIDB.modules.drawer and nowhere else.
function drawer.opts()
  return ns.config.Section(drawer.SECTION, drawer.defaults)
end

-- The registry holds this descriptor, so the core reads the
-- toggle's state and change callback straight off it.
drawer.descriptor = {
  name = "drawer",
  title = "Drawer",
  toggle = "Drawers",
  job = "Flyout drawers from macro directives",
  off = "Drawers stop popping; macros keep their text",
  default = true,
  section = "Action Bars",
  opts = function()
    return drawer.opts()
  end,
  defaults = drawer.defaults,
  RowChanged = function(key)
    drawer.RowChanged(key)
  end,
  init = function()
    drawer.init()
  end,
  Slash = function(rest)
    drawer.Slash(rest)
  end,
}

-- The toggle flips the whole module; anything else applies on the
-- next rebuild. Baked behavior needs no branch here.
function drawer.RowChanged(key)
  if key == "enabled" then
    drawer.Scan.setEnabled(drawer.opts().enabled)
  else
    drawer.Scan.applyOptions()
  end
end

function drawer.init()
  drawer.Scan.setEnabled(drawer.opts().enabled)
  drawer.Editor.init()
end

local function usage()
  ns.say("drawer help")
  print("  /vui drawer refresh   rebuild every drawer now")
  print("  /vui drawer survey    list drawer macros and their actions")
  print("  Macro lines: #vui:drawer starts the drawer, one #/command per button")
end

-- Module subcommands: refresh rebuilds now, survey reports, anything
-- else teaches the grammar instead of acting, so a typo can never
-- touch a macro.
function drawer.Slash(rest)
  local cmd = (rest or ""):match("^(%S*)") or ""
  if cmd == "refresh" then
    if not drawer.opts().enabled then
      ns.say("drawers are off")
      return
    end
    if drawer.Scan.refresh() then
      ns.say("drawers rebuilt")
    else
      ns.say("drawers rebuild after combat")
    end
    return
  end
  if cmd == "survey" then
    local lines = drawer.Scan.survey()
    if #lines == 0 then
      ns.say("no drawer macros")
    else
      ns.say("drawer macros")
      for _, line in ipairs(lines) do
        print("  " .. line)
      end
    end
    return
  end
  usage()
end

-- The core loads modules from descriptors only; registering here puts
-- the drawer in the tree, on the Action Bars section page.
ns.modules.Register(drawer.descriptor)
