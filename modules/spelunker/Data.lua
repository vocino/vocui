local _, ns = ...
local spelunker = ns.spelunker
local Data = {}
spelunker.Data = Data

-- The name bridge: Looking For Group dungeon name -> the Master
-- Spelunker criteria that dungeon covers. Names on the left are
-- the names the client actually shows, confirmed on the live
-- Forever client (1.60.1, 71346): the listing window reads
-- activity shortNames, the queue list reads LFG dungeon names,
-- and the two do not always agree, so both spellings are keyed
-- where they differ. Names on the right are achievement 62033
-- criteria strings, read live in game through
-- GetAchievementCriteriaInfo (the client database, so no string
-- here is trusted until it matches a live criteria string).
-- Only 10 of 17 criteria share their list string; the rest
-- differ and are spelled out here, never guessed at run time.
Data.MAP = {
  ["Razorfen Downs"] = { "Razorfen Downs" },
  ["Uldaman"] = { "Uldaman" },
  -- One list drops an r; the criteria keeps both. Both keyed.
  ["Zul'Farak"] = { "Zul'Farrak" },
  ["Zul'Farrak"] = { "Zul'Farrak" },
  ["Maraudon"] = { "Maraudon" },
  ["Alcaz Prison"] = { "Alcaz Prison" },
  -- The short name is the criteria's full name nowhere else.
  ["Sunken Temple"] = { "The Temple of Atal'Hakkar" },
  ["The Temple of Atal'Hakkar"] = { "The Temple of Atal'Hakkar" },
  ["Blackrock Depths"] = { "Blackrock Depths" },
  ["Blackmaw Hold"] = { "Blackmaw Hold" },
  ["Lower Blackrock Spire"] = { "Lower Blackrock Spire" },
  ["Upper Blackrock Spire"] = { "Upper Blackrock Spire" },
  ["Scholomance"] = { "Scholomance" },
  -- The listing window splits the wings into their own rows,
  -- each crediting its own criteria (live client spellings);
  -- the queue list's single row covers both and waits for both.
  ["Stratholme"] = { "Stratholme: Live", "Stratholme: Dead" },
  ["Stratholme (Main Gate)"] = { "Stratholme: Live" },
  ["Stratholme (Service Gate)"] = { "Stratholme: Dead" },
  -- One list separates with a hyphen, the other brackets the
  -- wing; the criteria use a colon. Every form is keyed.
  ["Dire Maul - East"] = { "Dire Maul: East" },
  ["Dire Maul - North"] = { "Dire Maul: North" },
  ["Dire Maul - West"] = { "Dire Maul: West" },
  ["Dire Maul (East)"] = { "Dire Maul: East" },
  ["Dire Maul (North)"] = { "Dire Maul: North" },
  ["Dire Maul (West)"] = { "Dire Maul: West" },
  ["The Shaper's Terrace"] = { "The Shaper's Terrace" },
}

-- Every distinct criteria name the map can credit, sorted.
Data.CRITERIA = {}
local seen = {}
for _, criteria in pairs(Data.MAP) do
  for _, name in ipairs(criteria) do
    if not seen[name] then
      seen[name] = true
      Data.CRITERIA[#Data.CRITERIA + 1] = name
    end
  end
end
table.sort(Data.CRITERIA)

-- LFG dungeons with no Master Spelunker criteria, kept so the
-- suite can prove every 55-60 row is mapped or named here, and so
-- a future criteria addition fails the test instead of silently
-- showing no mark. Raids and lower brackets are not Master work.
Data.UNMAPPED = {
  ["Wailing Caverns"] = "novice bracket, not Master",
  ["Ragefire Chasm"] = "novice bracket, not Master",
  ["Deadmines"] = "novice bracket, not Master",
  ["Shadowfang Keep"] = "novice bracket, not Master",
  ["Blackfathom Deeps"] = "novice bracket, not Master",
  ["Stormwind Stockades"] = "novice bracket, not Master",
  ["Gnomeregan"] = "novice bracket, not Master",
  ["Razorfen Kraul"] = "novice bracket, not Master",
  ["Scarlet Monastery"] = "novice bracket, not Master",
  ["Hall of Thanes"] = "no Master criteria on this build",
  ["Ruins of Lordaeron"] = "no Master criteria on this build",
  ["Excavation Site: Wetlands"] = "no Master criteria on this build",
  ["City of Dalaran"] = "no Master criteria on this build",
  ["The Drowned City"] = "no Master criteria on this build",
  ["Krol'dok Stronghold"] = "no Master criteria on this build",
  ["Zul'Gurub"] = "raid, not a dungeon criteria",
  ["Onyxia"] = "raid, not a dungeon criteria",
  ["Molten Core"] = "raid, not a dungeon criteria",
  ["Blackwing Lair"] = "raid, not a dungeon criteria",
}
