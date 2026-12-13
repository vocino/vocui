local _, ns = ...
local spelunker = ns.spelunker
local Data = {}
spelunker.Data = Data

-- The name bridge: Looking For Group dungeon name -> the Master
-- Spelunker criteria that dungeon covers. Names on the left are
-- LFGDungeons display names on Forever 1.60.1 (71346); names on the
-- right are achievement 62033 criteria strings, read live in game
-- through GetAchievementCriteriaInfo (the client database, so no
-- string here is trusted until it matches a live criteria string).
-- Only 10 of 17 criteria share their LFG string; the rest differ
-- and are spelled out here, never guessed at run time.
Data.MAP = {
  ["Razorfen Downs"] = { "Razorfen Downs" },
  ["Uldaman"] = { "Uldaman" },
  -- LFG drops one r; the criteria keeps both.
  ["Zul'Farak"] = { "Zul'Farrak" },
  ["Maraudon"] = { "Maraudon" },
  ["Alcaz Prison"] = { "Alcaz Prison" },
  -- The LFG short name is the criteria's full name nowhere else.
  ["Sunken Temple"] = { "The Temple of Atal'Hakkar" },
  ["Blackrock Depths"] = { "Blackrock Depths" },
  ["Blackmaw Hold"] = { "Blackmaw Hold" },
  ["Lower Blackrock Spire"] = { "Lower Blackrock Spire" },
  ["Upper Blackrock Spire"] = { "Upper Blackrock Spire" },
  ["Scholomance"] = { "Scholomance" },
  -- One LFG row covers both wings, so the row is complete only
  -- when both criteria are. The (Main Gate) and (Service Gate)
  -- spellings the guides use exist in neither Forever table.
  ["Stratholme"] = { "Stratholme: Live", "Stratholme: Dead" },
  -- LFG separates with a hyphen; the criteria with a colon.
  ["Dire Maul - East"] = { "Dire Maul: East" },
  ["Dire Maul - North"] = { "Dire Maul: North" },
  ["Dire Maul - West"] = { "Dire Maul: West" },
  ["The Shaper's Terrace"] = { "The Shaper's Terrace" },
}

-- Every criteria name the map can credit, in map order.
Data.CRITERIA = {}
for _, criteria in pairs(Data.MAP) do
  for _, name in ipairs(criteria) do
    Data.CRITERIA[#Data.CRITERIA + 1] = name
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
