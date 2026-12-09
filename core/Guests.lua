local _, ns = ...
local guests = {}
ns.guests = guests

-- Soft integrations: other addons VocUI reads when they are present,
-- so shared work happens once instead of twice (Principles #7). Every
-- read is presence-gated and pcall-guarded at the call site; a guest
-- that is absent or broken is silence, never an error. A name joins
-- KNOWN only with the module that reads it, in the same change.
guests.KNOWN = {
  "Baganator",
  "Journalator",
  "Syndicator",
}

local used = {}

-- True when the guest addon is loaded this session. A missing addon
-- API reads as absent, never an error.
function guests.IsLoaded(name)
  if type(C_AddOns) == "table" and type(C_AddOns.IsAddOnLoaded) == "function" then
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
    if ok then
      return loaded == true
    end
  end
  return false
end

-- Modules call this when they actually read a guest's data, so the
-- root page can tell loaded apart from loaded-and-used.
function guests.MarkUsed(name)
  if type(name) == "string" and name ~= "" then
    used[name] = true
  end
end

-- Active means loaded right now and read by a module this session.
function guests.IsActive(name)
  return used[name] == true and guests.IsLoaded(name)
end

-- One status word per guest for the root page: Active only when the
-- addon is both loaded and used, otherwise the honest state.
function guests.Status(name)
  if guests.IsActive(name) then
    return "Active"
  end
  if guests.IsLoaded(name) then
    return "loaded, not used"
  end
  return "not loaded"
end

-- One root-page line per guest: "Syndicator: Active".
function guests.Line(name)
  return tostring(name) .. ": " .. guests.Status(name)
end
