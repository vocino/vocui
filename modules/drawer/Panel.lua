local _, ns = ...
local drawer = ns.drawer

-- The drawer's options live on the shared Action Bars section page:
-- five rows, no page of its own. Changing one applies at once through
-- the store; RowChanged rebuilds the drawers, never a reload.

drawer.OPTIONS = {
  {
    key = "enabled",
    kind = "checkbox",
    label = "Enable drawers",
    tooltip = "Turn drawer flyouts off without deleting their macros",
  },
  {
    kind = "header",
    label = "Flyout",
  },
  {
    key = "closeAfterClick",
    kind = "checkbox",
    label = "Close after clicks",
    tooltip = "Close the drawer after clicking any button in it, regardless of success",
  },
  {
    key = "singleRow",
    kind = "checkbox",
    label = "Single row",
    tooltip = "Line every button up in one row instead of a grid",
  },
  {
    key = "hideUnusable",
    kind = "checkbox",
    label = "Hide unusable",
    tooltip = "Hide unowned items and unlearned spells. Consumables always show unless frequent updates are on",
  },
  {
    key = "updateFrequently",
    kind = "checkbox",
    label = "Update frequently",
    tooltip = "Refresh button states on bag and spell changes. Slightly more resource use",
  },
}

function drawer.RowChanged(key)
  if key == "enabled" then
    drawer.Scan.setEnabled(drawer.opts().enabled)
  else
    drawer.Scan.applyOptions()
  end
end

function drawer.BuildPanel(page)
  return ns.settings.BuildModulePage(drawer, page)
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
