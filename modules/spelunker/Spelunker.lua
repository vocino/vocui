local _, ns = ...
local spelunker = {}
ns.spelunker = spelunker

-- Spelunker: completed Master Spelunker dungeons carry the Legacy
-- Challenges check beside their name in the Looking For Group
-- list, so what to queue for next reads off the list itself. The
-- master toggle lives on the Group Finder section page; everything
-- else is baked in. See wiki/Modules-Spelunker.md.

spelunker.SECTION = "modules.spelunker"

-- The toggle is the whole interface: no state beyond it is kept,
-- because completion is read live from the achievement each time.
spelunker.defaults = {
  enabled = true,
}

-- The live state table: VocUIDB.modules.spelunker and nowhere else.
function spelunker.opts()
  return ns.config.Section(spelunker.SECTION, spelunker.defaults)
end

function spelunker.init()
  spelunker.Scan.init()
end

-- The toggle starts or stops the criteria watch and repaints the
-- list live; nothing else rebuilds, so anything else is a no-op.
function spelunker.RowChanged(key)
  if key == "enabled" then
    spelunker.Scan.setEnabled(spelunker.opts().enabled)
  end
end

local function trim(text)
  return (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

function spelunker.help()
  ns.say("spelunker commands")
  print("  /vui spelunker        how many mapped dungeons remain incomplete")
  print("  /vui spelunker help   this list")
end

-- Slash grammar: the bare subcommand reports what remains, `help`
-- teaches the grammar, and anything unrecognized teaches instead
-- of acting, so a typo can never toggle anything.
function spelunker.Slash(rest)
  local msg = trim(rest or ""):lower()
  if msg == "" then
    spelunker.Scan.report()
  elseif msg == "help" then
    spelunker.help()
  else
    spelunker.help()
  end
end

-- The registry holds this descriptor, so the core reads the
-- toggle's state and change callback straight off it.
spelunker.descriptor = {
  name = "spelunker",
  title = "Spelunker",
  toggle = "Spelunker dungeon marks",
  job = "Marks completed Master Spelunker dungeons in the Looking For Group list",
  off = "Looking For Group rows stay exactly Blizzard's, with no completion marks",
  default = true,
  section = "Group Finder",
  opts = function()
    return spelunker.opts()
  end,
  defaults = spelunker.defaults,
  RowChanged = function(key)
    spelunker.RowChanged(key)
  end,
  init = function()
    spelunker.init()
  end,
  Slash = function(rest)
    spelunker.Slash(rest)
  end,
}

ns.modules.Register(spelunker.descriptor)
