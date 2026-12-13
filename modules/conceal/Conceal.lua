local _, ns = ...
local conceal = {}
ns.conceal = conceal

-- Conceal: default UI fades back while out of combat with no
-- target, and returns at once on combat, on a target, or on the
-- mouse resting over the faded element. Only opacity changes;
-- Edit Mode layouts are never touched. The master toggle lives on
-- the Conceal section page with the per-element rows beneath it:
-- this is the one module whose job is per-element choice, so its
-- rows earn their place through the core settings service (the
-- descriptor rows extension in core/Settings.lua), the same way
-- the master toggle is built. See wiki/Modules-Conceal.md.

conceal.SECTION = "modules.conceal"

-- One row per fadeable element of default UI. key and hcKey name
-- the flat settings keys (the enable checkbox and the
-- hide-in-combat checkbox where the element has one). kind picks
-- the special rules: actionbar elements stay up while a spell
-- flyout is open, castbar ignores the fade rules entirely (its
-- checkbox turns the player cast bar off), and minimap hides
-- at 0% (after fading to 0) because parts of it ignore opacity (a hidden
-- minimap gets no hover, so only combat or a target revives it).
-- globalName
-- is the Forever frame name, verified in Blizzard's own UI source
-- (wiki/API-Ledger.md); Scan reads it by name, presence-gated, so
-- an element whose frame this client lacks never errors. Action
-- bars 1-8 map onto Forever's MainActionBar plus the MultiBar
-- frames in the order Blizzard's MultiBar1-4_IsVisible() checks
-- them in Blizzard_ActionBar/Shared/MultiActionBars.lua
-- (BottomLeft, BottomRight, Right, Left), which is Edit Mode's
-- numbering; bars 6-8 follow on MultiBar5-7. The pet and stance
-- bars count as action bars for the flyout rule. The experience
-- row resolves the status tracking manager's container in Scan.
conceal.ELEMENTS = {
  -- Combat group
  {
    id = "player",
    key = "elPlayer",
    hcKey = "elPlayerHC",
    label = "Player frame",
    group = "Combat",
    kind = "frame",
    globalName = "PlayerFrame",
  },
  {
    id = "pet",
    key = "elPet",
    hcKey = "elPetHC",
    label = "Pet frame",
    group = "Combat",
    kind = "frame",
    globalName = "PetFrame",
  },
  {
    id = "target",
    key = "elTarget",
    hcKey = "elTargetHC",
    label = "Target frame",
    group = "Combat",
    kind = "frame",
    globalName = "TargetFrame",
  },
  {
    id = "buffs",
    key = "elBuffs",
    hcKey = "elBuffsHC",
    label = "Buff list",
    group = "Combat",
    kind = "frame",
    globalName = "BuffFrame",
  },
  {
    id = "debuffs",
    key = "elDebuffs",
    hcKey = "elDebuffsHC",
    label = "Debuff list",
    group = "Combat",
    kind = "frame",
    globalName = "DebuffFrame",
  },
  {
    id = "swingMain",
    key = "elSwingMain",
    hcKey = "elSwingMainHC",
    label = "Main-hand swing timer",
    group = "Combat",
    kind = "frame",
    globalName = "SwingTimerMainHandFrame",
  },
  {
    id = "swingOff",
    key = "elSwingOff",
    hcKey = "elSwingOffHC",
    label = "Off-hand swing timer",
    group = "Combat",
    kind = "frame",
    globalName = "SwingTimerOffhandFrame",
  },
  {
    id = "swingRanged",
    key = "elSwingRanged",
    hcKey = "elSwingRangedHC",
    label = "Ranged swing timer",
    group = "Combat",
    kind = "frame",
    globalName = "SwingTimerRangedFrame",
  },
  {
    id = "castbar",
    key = "elCastBar",
    label = "Player cast bar (turns it off)",
    group = "Combat",
    kind = "castbar",
    globalName = "PlayerCastingBarFrame",
  },
  -- Cooldown Manager group
  {
    id = "essential",
    key = "elEssential",
    hcKey = "elEssentialHC",
    label = "Essential cooldown viewer",
    group = "Cooldown Manager",
    kind = "frame",
    globalName = "EssentialCooldownViewer",
  },
  {
    id = "utility",
    key = "elUtility",
    hcKey = "elUtilityHC",
    label = "Utility cooldown viewer",
    group = "Cooldown Manager",
    kind = "frame",
    globalName = "UtilityCooldownViewer",
  },
  {
    id = "buffIcons",
    key = "elBuffIcons",
    hcKey = "elBuffIconsHC",
    label = "Buff icon cooldown viewer",
    group = "Cooldown Manager",
    kind = "frame",
    globalName = "BuffIconCooldownViewer",
  },
  -- Action Bars group
  {
    id = "bar1",
    key = "elBar1",
    hcKey = "elBar1HC",
    label = "Action bar 1",
    group = "Action Bars",
    kind = "actionbar",
    globalName = "MainActionBar",
  },
  {
    id = "bar2",
    key = "elBar2",
    hcKey = "elBar2HC",
    label = "Action bar 2",
    group = "Action Bars",
    kind = "actionbar",
    globalName = "MultiBarBottomLeft",
  },
  {
    id = "bar3",
    key = "elBar3",
    hcKey = "elBar3HC",
    label = "Action bar 3",
    group = "Action Bars",
    kind = "actionbar",
    globalName = "MultiBarBottomRight",
  },
  {
    id = "bar4",
    key = "elBar4",
    hcKey = "elBar4HC",
    label = "Action bar 4",
    group = "Action Bars",
    kind = "actionbar",
    globalName = "MultiBarRight",
  },
  {
    id = "bar5",
    key = "elBar5",
    hcKey = "elBar5HC",
    label = "Action bar 5",
    group = "Action Bars",
    kind = "actionbar",
    globalName = "MultiBarLeft",
  },
  {
    id = "bar6",
    key = "elBar6",
    hcKey = "elBar6HC",
    label = "Action bar 6",
    group = "Action Bars",
    kind = "actionbar",
    globalName = "MultiBar5",
  },
  {
    id = "bar7",
    key = "elBar7",
    hcKey = "elBar7HC",
    label = "Action bar 7",
    group = "Action Bars",
    kind = "actionbar",
    globalName = "MultiBar6",
  },
  {
    id = "bar8",
    key = "elBar8",
    hcKey = "elBar8HC",
    label = "Action bar 8",
    group = "Action Bars",
    kind = "actionbar",
    globalName = "MultiBar7",
  },
  -- Extra group
  {
    id = "petBar",
    key = "elPetBar",
    hcKey = "elPetBarHC",
    label = "Pet action bar",
    group = "Extra",
    kind = "actionbar",
    globalName = "PetActionBar",
  },
  {
    id = "stance",
    key = "elStance",
    hcKey = "elStanceHC",
    label = "Stance bar",
    group = "Extra",
    kind = "actionbar",
    globalName = "StanceBar",
  },
  {
    id = "micro",
    key = "elMicro",
    hcKey = "elMicroHC",
    label = "Micro menu",
    group = "Extra",
    kind = "frame",
    globalName = "MicroMenu",
  },
  {
    id = "bags",
    key = "elBags",
    hcKey = "elBagsHC",
    label = "Bags bar",
    group = "Extra",
    kind = "frame",
    globalName = "BagsBar",
  },
  {
    id = "expbar",
    key = "elExpBar",
    hcKey = "elExpBarHC",
    label = "Experience and reputation bar",
    group = "Extra",
    kind = "frame",
    globalName = "StatusTrackingBarManager",
  },
  {
    id = "minimap",
    key = "elMinimap",
    hcKey = "elMinimapHC",
    label = "Minimap",
    group = "Extra",
    kind = "minimap",
    globalName = "MinimapCluster",
  },
  {
    id = "objective",
    key = "elObjective",
    hcKey = "elObjectiveHC",
    label = "Objective tracker",
    group = "Extra",
    kind = "frame",
    globalName = "ObjectiveTrackerFrame",
    -- When !KalielsTracker is loaded it replaces the Blizzard
    -- tracker with its own KTF frame, so the Blizzard name resolves
    -- to nothing and this row would silently do nothing. Scan
    -- prefers the guest frame when the guest is present (guests,
    -- not dependencies: absent means the Blizzard frame as before).
    guestName = "KTF",
    guestGlobal = "KalielsTracker",
    guestAddon = "!KalielsTracker",
  },
  {
    id = "social",
    key = "elSocial",
    hcKey = "elSocialHC",
    label = "Social quick-join button",
    group = "Extra",
    kind = "frame",
    globalName = "QuickJoinToastButton",
  },
}

-- The live defaults: VocUIDB.modules.conceal and nowhere else. Flat
-- scalars only, so the core type fill and the settings rows read
-- them plain. Every element starts enabled except the cast bar,
-- whose checkbox turns the player cast bar off entirely; hiding in
-- combat starts off everywhere, so combat always brings frames
-- back until the player says otherwise for one element.
conceal.defaults = {
  enabled = true,
  opacity = 35,
  fadeIn = 0.5,
  fadeOut = 0.5,
  actionTargetMode = false,
}
for _, def in ipairs(conceal.ELEMENTS) do
  conceal.defaults[def.key] = def.kind ~= "castbar"
  if def.hcKey ~= nil then
    conceal.defaults[def.hcKey] = false
  end
end

-- The live state table, validated beyond the core's type fill: a
-- hand-edited slider value outside its range clamps to the range
-- instead of fading past it (the xp opts shape).
function conceal.opts()
  local o = ns.config.Section(conceal.SECTION, conceal.defaults)
  o.opacity = conceal.Logic.clampOpacity(o.opacity)
  o.fadeIn = conceal.Logic.clampFade(o.fadeIn)
  o.fadeOut = conceal.Logic.clampFade(o.fadeOut)
  if type(o.actionTargetMode) ~= "boolean" then
    o.actionTargetMode = conceal.defaults.actionTargetMode
  end
  return o
end

-- The settings rows beneath the master toggle, declared as data
-- for the core page builder: the opacity and fade-time sliders,
-- the action target mode checkbox, then one checkbox per element
-- with its hide-in-combat child where the element has one. The
-- core gates every row after the master toggle on the toggle, so
-- turning Conceal off disables the whole block at once.
function conceal.rows()
  local Logic = conceal.Logic
  local rows = {
    { kind = "header", label = "Fading" },
    {
      key = "opacity",
      kind = "slider",
      min = 0,
      max = 100,
      step = 1,
      label = "Faded opacity",
      tooltip = "How faint faded elements sit, as a percent of full opacity",
    },
    {
      key = "fadeIn",
      kind = "slider",
      min = 0,
      max = 2,
      step = 0.1,
      label = "Fade in time",
      tooltip = "Seconds a faded element takes to come back; 0 is instant",
    },
    {
      key = "fadeOut",
      kind = "slider",
      min = 0,
      max = 2,
      step = 0.1,
      label = "Fade out time",
      tooltip = "Seconds an element takes to fade after combat and target end; 0 is instant",
    },
    {
      key = "actionTargetMode",
      kind = "checkbox",
      label = "Target alone does not show frames",
      tooltip = "On: only combat or the mouse brings faded frames back, a target alone does not",
    },
  }
  local group = nil
  for _, def in ipairs(Logic.ELEMENTS) do
    if def.group ~= group then
      group = def.group
      rows[#rows + 1] = { kind = "header", label = group }
    end
    local tip = "Fade the " .. def.label:lower() .. " out of combat with no target"
    if def.kind == "castbar" then
      tip = "Turn the player cast bar off entirely; it ignores the fade rules"
    end
    rows[#rows + 1] = { key = def.key, kind = "checkbox", label = def.label, tooltip = tip }
    if def.hcKey ~= nil then
      rows[#rows + 1] = {
        key = def.hcKey,
        kind = "checkbox",
        parent = def.key,
        label = "Hide " .. def.label:lower() .. " in combat",
        tooltip = "Stay faded during combat; hover still shows it",
      }
    end
  end
  return rows
end

function conceal.init()
  conceal.Scan.init()
end

-- The master toggle starts or stops the watch; anything else
-- reapplies at once, so a slider drag or a checkbox flip lands
-- live with no reload.
function conceal.RowChanged(key)
  if key == "enabled" then
    conceal.Scan.setEnabled(conceal.opts().enabled)
  elseif key == "opacity" then
    -- The opacity slider lands at once: dragging it should track
    -- the mouse, not trail behind a fade. Every other key fades.
    conceal.Scan.applyOptions(true)
  else
    conceal.Scan.applyOptions()
  end
end

-- The registry holds this descriptor, so the core reads the
-- toggle's state and change callback straight off it.
conceal.descriptor = {
  name = "conceal",
  title = "Conceal",
  toggle = "Fade UI out of combat",
  job = "Fades default UI out of combat with no target; combat, target, or hover brings it back",
  off = "Every faded frame returns and stays",
  default = true,
  section = "Conceal",
  opts = function()
    return conceal.opts()
  end,
  defaults = conceal.defaults,
  rows = function()
    return conceal.rows()
  end,
  RowChanged = function(key)
    conceal.RowChanged(key)
  end,
  init = function()
    conceal.init()
  end,
}

ns.modules.Register(conceal.descriptor)
