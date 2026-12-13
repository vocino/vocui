local _, ns = ...
local ammo = {}
ns.ammo = ammo

-- Ammo: the hunter's quiver stays full without a thought. When a
-- vendor window opens, the module buys the highest-priority
-- projectile that vendor sells for gold -- arrows for bows and
-- crossbows, bullets for guns -- but never a tier below the best
-- the hunter's level can use from a regular vendor, and never a
-- tier the hunter cannot use yet -- filling the free quiver or ammo
-- pouch capacity (empty slots take full stacks, partial stacks top
-- up), keeping the last gold untouched. General bags never
-- count, so they never fill with ammo. The master toggle lives on the Gear
-- section page; everything else is baked in: weapon match first,
-- owned stock second, one chat line per visit.

ammo.SECTION = "modules.ammo"

-- The toggle is the whole interface. Behavior stays baked in.
ammo.defaults = {
  enabled = true,
}

-- The live state table: VocUIDB.modules.ammo and nowhere else.
function ammo.opts()
  return ns.config.Section(ammo.SECTION, ammo.defaults)
end

-- The hunter check, shared by the validity predicate and the buy
-- engine. A missing API reads as not-a-hunter, never an error.
function ammo.isHunter()
  if type(UnitClass) ~= "function" then
    return false
  end
  local ok, _, classFile = pcall(UnitClass, "player")
  if not ok then
    return false
  end
  -- The class token can arrive secret, and a secret errors on
  -- compare in addon code: canaccessvalue gates the read,
  -- presence-gated like every other secret read in the family.
  if canaccessvalue and not canaccessvalue(classFile) then
    return false
  end
  return classFile == "HUNTER"
end

-- Hunters only: ammo is their mechanic. Every other class never
-- sees the module: the toggle stays hidden, never shown broken.
function ammo.IsAvailable()
  return ammo.isHunter()
end

function ammo.init()
  ammo.Scan.init()
  ammo.Button.init()
end

-- The toggle starts or stops the merchant watch; nothing else
-- rebuilds, so anything else is a no-op by design.
function ammo.RowChanged(key)
  if key == "enabled" then
    ammo.Scan.setEnabled(ammo.opts().enabled)
  end
end

-- Slash on/off flips the module the way the checkbox does, and says
-- so in the same words. It sounds like the checkbox it is (Craft:
-- slash toggles count).
function ammo.setEnabled(on)
  local opts = ammo.opts()
  if on then
    opts.enabled = true
  else
    opts.enabled = false
  end
  ns.play(opts.enabled and "on" or "off")
  ammo.Scan.setEnabled(opts.enabled)
  if opts.enabled then
    ns.say("ammo module on")
  else
    ns.say("ammo module off")
  end
end

local function trim(s)
  return (tostring(s or ""):gsub("^%s*(.-)%s*$", "%1"))
end

-- Module subcommands, lower-case, case-insensitive input. Anything
-- unrecognized teaches the grammar instead of acting, so a typo can
-- never spend gold.
function ammo.Slash(rest)
  local msg = trim(rest or ""):lower()
  if msg == "on" then
    ammo.setEnabled(true)
  elseif msg == "off" then
    ammo.setEnabled(false)
  elseif msg == "fill" then
    ammo.Scan.refresh(true)
  elseif msg == "survey" then
    local missing = ammo.Scan.missingMerchantAPI()
    if #missing > 0 then
      ns.say("missing merchant API: " .. table.concat(missing, ", "))
    end
    local lines = ammo.Scan.survey()
    if #lines == 0 then
      if #missing == 0 then
        ns.say("no merchant data")
      end
    else
      ns.say("ammo at this vendor")
      for _, line in ipairs(lines) do
        print("  " .. line)
      end
    end
  elseif msg == "config" then
    ns.play("open")
    ns.settings.Open()
  else
    ammo.help()
  end
end

ammo.HELP = {
  "/vui ammo fill    buy the best projectiles for quiver or pouch slots",
  "/vui ammo survey  list what the open vendor sells for the scan",
  "/vui ammo on|off  turn the module on or off",
  "/vui ammo config  open Settings > AddOns > VocUI",
  "/vui ammo help    this list (/vocui works too)",
}

function ammo.help()
  ns.say("ammo commands")
  for _, line in ipairs(ammo.HELP) do
    print("  " .. line)
  end
end

-- The registry holds this descriptor, so the core reads the
-- toggle's state and change callback straight off it.
ammo.descriptor = {
  name = "ammo",
  title = "Ammo",
  toggle = "Auto Ammo",
  job = "Fills free slots with the best projectiles each vendor sells",
  off = "Vendors stop refilling the quiver or pouch",
  default = true,
  section = "Gear",
  IsAvailable = function()
    return ammo.IsAvailable()
  end,
  opts = function()
    return ammo.opts()
  end,
  defaults = ammo.defaults,
  RowChanged = function(key)
    ammo.RowChanged(key)
  end,
  init = function()
    ammo.init()
  end,
  Slash = function(rest)
    ammo.Slash(rest)
  end,
}

ns.modules.Register(ammo.descriptor)
