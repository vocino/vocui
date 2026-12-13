local _, ns = ...
local xp = {}
ns.xp = xp

-- Xp: rolling XP per hour and time to level on a Blizzard-native bar,
-- plus rested and banked quest XP overlays, active bonus lines, and
-- reputation tracking at max level. The master toggle lives on the
-- Leveling section page; everything else is baked in as opinionated
-- defaults, with free-text adjustments on the slash line.

xp.SECTION = "modules.xp"

-- The live state table: VocUIDB.modules.xp and nowhere else. shown
-- and locked drive the bar; hideDefault, repMode, followLatest, and
-- alwaysShow bake the product; announce, density, display, goal, and
-- repPin adjust on the slash line. repAnnounced and barAnnounced send
-- their one-time lines once each.
xp.defaults = {
  enabled = true,
  shown = true,
  locked = false,
  hideDefault = true,
  repMode = true,
  followLatest = false,
  alwaysShow = false,
  announce = "off",
  density = "standard",
  display = "auto",
  goal = "",
  repPin = 0,
  repAnnounced = false,
  barAnnounced = false,
  point = "BOTTOM",
  x = 0,
  y = 100,
}

local VALID_POINTS = {
  TOPLEFT = true,
  TOP = true,
  TOPRIGHT = true,
  LEFT = true,
  CENTER = true,
  RIGHT = true,
  BOTTOMLEFT = true,
  BOTTOM = true,
  BOTTOMRIGHT = true,
}
-- Announce routing for ding lines: quiet local lines by default, a
-- routed copy to party or guild chat when asked. Anything else (a
-- hand edit, a forward-compat value) reads as off.
xp.ANNOUNCE_CHANNELS = { off = true, party = true, guild = true }
-- Bar text density: minimal is percent only, standard is today's
-- label, full adds exact numbers to the rate line.
xp.DENSITIES = { minimal = true, standard = true, full = true }
-- Bar display: auto switches (XP while leveling, reputation at max
-- level, honor in battlegrounds); pins hold one bar everywhere.
xp.DISPLAYS = { auto = true, xp = true, rep = true, honor = true }

-- The live state table, validated beyond the core's type fill: a
-- hand-edited anchor the client cannot SetPoint to falls back to the
-- default instead of breaking the bar, and unknown option words read
-- as their defaults.
function xp.opts()
  local o = ns.config.Section(xp.SECTION, xp.defaults)
  if not VALID_POINTS[o.point] then
    o.point = xp.defaults.point
  end
  if not xp.ANNOUNCE_CHANNELS[o.announce] then
    o.announce = xp.defaults.announce
  end
  if not xp.DENSITIES[o.density] then
    o.density = xp.defaults.density
  end
  if not xp.DISPLAYS[o.display] then
    o.display = xp.defaults.display
  end
  if type(o.goal) ~= "string" then
    o.goal = xp.defaults.goal
  end
  if type(o.repPin) ~= "number" then
    o.repPin = xp.defaults.repPin
  end
  return o
end

function xp.density()
  local d = xp.opts().density
  if d == "minimal" or d == "standard" or d == "full" then
    return d
  end
  return "standard"
end

function xp.display()
  local d = xp.opts().display
  if d == "auto" or d == "xp" or d == "rep" or d == "honor" then
    return d
  end
  return "auto"
end

-- One-time copy from a standalone VocXP profile, so the bar keeps
-- its position and habits across the move. Runs before the first
-- Section fill of the session; an existing section never migrates.
local MIGRATE_KEYS = {
  "shown",
  "locked",
  "hideDefault",
  "repMode",
  "followLatest",
  "alwaysShow",
  "announce",
  "density",
  "display",
  "goal",
  "repPin",
  "repAnnounced",
  "barAnnounced",
  "point",
  "x",
  "y",
}
local function migrate()
  if type(VocXPDB) ~= "table" then
    return
  end
  local root = ns.db
  if type(root) ~= "table" then
    return
  end
  if type(root.modules) ~= "table" then
    root.modules = {}
  end
  if root.modules.xp ~= nil then
    return
  end
  local copy = {}
  for _, k in ipairs(MIGRATE_KEYS) do
    copy[k] = VocXPDB[k]
  end
  if type(VocXPDB.repFaction) == "number" then
    copy.repFaction = VocXPDB.repFaction
  end
  root.modules.xp = copy
end

-- Routed copies of the ding line. The local line always prints with
-- the package prefix; the channel carries the bare fact only: party
-- and guild chat already show who sent it. Only dings route; ranks
-- and summaries stay local. Off (the default) sends nothing extra.
local function inGuildNow()
  if type(IsInGuild) ~= "function" then
    return false
  end
  local ok, v = pcall(IsInGuild)
  return ok and v == true
end
xp.inGuildNow = inGuildNow

local function inGroupNow()
  if type(IsInGroup) ~= "function" then
    return false
  end
  local ok, v = pcall(IsInGroup)
  if ok and v == true then
    return true
  end
  return false
end
xp.inGroupNow = inGroupNow

-- Party target mirroring the edit box smart-switch
-- (ChatFrameEditBox.lua): an instance-only group chats in
-- INSTANCE_CHAT, never PARTY. A raw PARTY send there is what the
-- engine blocks. LE_ categories are C-defined globals (used bare
-- across Blizzard's UI); without them the argless call stands in.
function xp.groupCategory()
  if type(IsInGroup) ~= "function" then
    return nil
  end
  if type(LE_PARTY_CATEGORY_HOME) == "number" and type(LE_PARTY_CATEGORY_INSTANCE) == "number" then
    local okHome, home = pcall(IsInGroup, LE_PARTY_CATEGORY_HOME)
    if okHome and home then
      return "PARTY"
    end
    local okInst, inst = pcall(IsInGroup, LE_PARTY_CATEGORY_INSTANCE)
    if okInst and inst then
      return "INSTANCE_CHAT"
    end
    return nil
  end
  local ok, inGroup = pcall(IsInGroup)
  if ok and inGroup then
    return "PARTY"
  end
  return nil
end

function xp.sendChatCopy(text, chatType)
  if type(C_ChatInfo) ~= "table" then
    return false
  end
  if type(C_ChatInfo.SendChatMessage) ~= "function" then
    return false
  end
  local ok = pcall(C_ChatInfo.SendChatMessage, text, chatType)
  return ok == true
end

-- The validated announce channel, read live so slash applies at once.
function xp.announceChannel()
  local channel = xp.opts().announce
  if not xp.ANNOUNCE_CHANNELS[channel] then
    return "off"
  end
  return channel
end

-- A routed copy queued while busy: combat lockdown can turn a send
-- into a taint block, so the copy waits for the fight. Latest wins.
local pendingAnnounce = nil

-- Send one routed copy now. Returns "sent" (the pcall held) or
-- "unavailable" (the channel is selected but not joinable right
-- now). Never errors.
function xp.sendRouted(channel, msg)
  local text = tostring(msg)
  if channel == "guild" then
    if xp.inGuildNow() and xp.sendChatCopy(text, "GUILD") then
      return "sent"
    end
    return "unavailable"
  end
  local target = xp.groupCategory()
  if target == nil then
    return "unavailable"
  end
  if xp.sendChatCopy(text, target) then
    return "sent"
  end
  return "unavailable"
end

-- Send the routed copy of one event line. Returns "off" (nothing
-- extra), "deferred" (queued for combat's end), or whatever
-- sendRouted reports. Never errors.
function xp.announce(msg)
  local channel = xp.announceChannel()
  if channel == "off" then
    return "off"
  end
  if xp.inCombat() then
    pendingAnnounce = tostring(msg)
    return "deferred"
  end
  return xp.sendRouted(channel, msg)
end

-- Flush the queued copy after combat. Called on PLAYER_REGEN_ENABLED.
function xp.flushAnnounce()
  if pendingAnnounce == nil then
    return false
  end
  if xp.inCombat() then
    return false
  end
  local msg = pendingAnnounce
  pendingAnnounce = nil
  xp.announce(msg)
  return true
end

-- A reset drops the queued copy with the session it belonged to.
function xp.clearPending()
  pendingAnnounce = nil
end

-- Self taint watch: a routed send can die to ADDON_ACTION_BLOCKED
-- with no Lua error at all, so pcall success never proves delivery.
-- The engine names the blamed addon, and we only record our own.
xp.lastBlock = nil
function xp.onActionBlocked(addonName, addonFunc)
  if addonName ~= "VocUI" then
    return
  end
  xp.lastBlock = tostring(addonFunc or "?")
end

-- The registry holds this descriptor, so the core reads the
-- toggle's state and change callback straight off it.
xp.descriptor = {
  name = "xp",
  title = "Experience",
  toggle = "XP Bar",
  job = "Rolling XP per hour and time to level on a native bar, reputation at max level",
  off = "The XP bar hides until turned back on",
  default = true,
  section = "Leveling",
  opts = function()
    return xp.opts()
  end,
  defaults = xp.defaults,
  RowChanged = function(key)
    xp.RowChanged(key)
  end,
  init = function()
    xp.init()
  end,
  Slash = function(rest)
    xp.Slash(rest)
  end,
}

-- The toggle flips the whole module; anything else applies live
-- through the bar's own refresh.
function xp.RowChanged(key)
  if key == "enabled" then
    xp.setEnabled(xp.opts().enabled)
  else
    xp.refresh()
  end
end

function xp.init()
  migrate()
  if xp.opts().enabled then
    xp.start()
  end
end

local function trim(s)
  return (tostring(s or ""):gsub("^%s*(.-)%s*$", "%1"))
end

-- Module subcommands, lower-case, case-insensitive input. Anything
-- unrecognized teaches the grammar instead of acting, so a typo can
-- never touch the bar.
function xp.Slash(rest)
  local msg = trim(rest or ""):lower()
  if msg == "" then
    xp.toggle()
  elseif msg == "on" then
    xp.setEnabled(true)
  elseif msg == "off" then
    xp.setEnabled(false)
  elseif msg == "lock" then
    xp.setLocked(not xp.opts().locked)
  elseif msg == "pause" then
    xp.togglePause()
  elseif msg == "reset" then
    xp.resetSession()
  elseif msg == "rep" then
    xp.toggleRep()
  elseif msg == "rep auto" then
    xp.repAuto()
  elseif msg:sub(1, 10) == "rep track " then
    xp.repTrack(trim(msg:sub(11)))
  elseif msg == "density" then
    xp.showDensity()
  elseif msg:sub(1, 8) == "density " then
    xp.setDensity(trim(msg:sub(9)))
  elseif msg == "display" then
    xp.showDisplay()
  elseif msg:sub(1, 8) == "display " then
    xp.setDisplay(trim(msg:sub(9)))
  elseif msg == "goal" then
    xp.showGoal()
  elseif msg == "goal clear" then
    xp.clearGoal()
  elseif msg:sub(1, 5) == "goal " then
    xp.setGoal(trim(msg:sub(6)))
  elseif msg == "announce" then
    xp.showAnnounce()
  elseif msg == "announce off" or msg == "announce party" or msg == "announce guild" then
    xp.setAnnounce(msg:sub(10))
  elseif msg:sub(1, 9) == "announce " then
    xp.showAnnounce()
  elseif msg == "diag" then
    xp.diag()
  elseif msg == "config" then
    ns.play("open")
    ns.settings.Open()
  else
    xp.help()
  end
end

xp.HELP = {
  "/vui xp             show or hide the bar",
  "/vui xp on|off      turn the module on or off",
  "/vui xp lock        lock or unlock the position",
  "/vui xp pause       pause or resume tracking",
  "/vui xp reset       restart the session",
  "/vui xp rep         reputation tracking on or off",
  "/vui xp rep track   pin a faction by name or ID",
  "/vui xp rep auto    follow watched or latest gains again",
  "/vui xp density     bar text: minimal, standard, or full",
  "/vui xp display     bar: auto, xp, rep, or honor",
  "/vui xp goal 50     set a target level or rank (clear drops it)",
  "/vui xp announce    ding lines to party, guild, or off",
  "/vui xp diag        dump snapshot and capture state for a bug report",
  "/vui xp config      open Settings > AddOns > VocUI",
  "/vui xp help        this list",
}

function xp.help()
  ns.say("xp commands")
  for _, line in ipairs(xp.HELP) do
    print("  " .. line)
  end
end

-- The core loads modules from descriptors only; registering here puts
-- the bar in the tree, on the Leveling section page.
ns.modules.Register(xp.descriptor)
