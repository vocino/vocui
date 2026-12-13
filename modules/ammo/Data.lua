local _, ns = ...
local ammo = ns.ammo
local Data = {}
ammo.Data = Data

-- Curated Forever projectile lists in priority order, strongest
-- first: the buy engine takes the first list entry the open vendor
-- sells. IDs only; the vendor intersection keeps a wrong ID harmless
-- (it never matches). Classic IDs below, confirmed against the
-- client's merchants with /dump before trusting a new tier; Forever
-- additions land here with their dump note.

-- Thorium heads lead; rough arrows anchor the starting zones.
-- Jagged arrows (11285, not the deprecated 2517) sit under thorium.
Data.arrows = {
  18042, -- thoriumHeadedArrow
  11285, -- jaggedArrow
  3030, -- razorArrow
  2515, -- sharpArrow
  2512, -- roughArrow
}

-- Thorium shells lead; light shot anchors the starting zones.
-- Accurate slugs are 11284 and thorium shells 15997 on Forever
-- (3034 and 15977 are their deprecated twins, never vendor-stocked).
Data.bullets = {
  15997, -- thoriumShells
  11284, -- accurateSlugs
  3033, -- solidShot
  2519, -- heavyShot
  2516, -- lightShot
}

-- Required level per id, Forever client data (build 71346): both
-- families share the 1, 10, 25, 40, 52 ladder. The buy engine
-- refuses a vendor tier below the best tier the character's level
-- can use, so a starting-zone vendor never fills a grown hunter's
-- quiver with rough arrows.
Data.REQ_LEVEL = {
  [18042] = 52,
  [11285] = 40,
  [3030] = 25,
  [2515] = 10,
  [2512] = 1,
  [15997] = 52,
  [11284] = 40,
  [3033] = 25,
  [2519] = 10,
  [2516] = 1,
}

-- Thorium tiers are crafted or exchanged, never stocked for gold
-- by a regular vendor (jagged arrows and accurate slugs, level 40,
-- are the regular-vendor top). They still buy when a vendor sells
-- them, but they never set the floor a vendor must meet.
Data.NON_VENDOR = {
  [18042] = true,
  [15997] = true,
}

-- Wanted lookups: id to family, built once from the lists above.
Data.WANTED = {}
for _, id in ipairs(Data.arrows) do
  Data.WANTED[id] = "arrows"
end
for _, id in ipairs(Data.bullets) do
  Data.WANTED[id] = "bullets"
end

-- The ranged slot: bows, guns, and crossbows live here (the retired
-- gear notes name it slot 18). The weapon hint reads it to choose
-- the family; an empty or unreadable slot falls through to owned
-- stock, then to arrows.
Data.RANGED_SLOT = 18

-- Weapon subtypes that take arrows or bullets, as the client names
-- them. Anything else (or nothing at all) is not a decision, so the
-- engine falls through to owned stock instead of guessing.
Data.ARROW_SUBTYPES = { Bows = true, Crossbows = true }
Data.BULLET_SUBTYPES = { Guns = true }

-- Never spend the last gold: one gold stays home no matter how many
-- free slots are waiting. Copper, like every price on the wire.
Data.GOLD_FLOOR = 10000

-- Quiver containers, as the client enumerates them: ItemClass
-- Quiver is 11, its Quiver subclass is 2 (arrows) and its Ammopouch
-- subclass is 3 (bullets) in ItemConstantsDocumentation. A bag only
-- counts when its worn container reads one of these; the backpack
-- and every general bag never do, so general bags never fill with
-- ammo no matter how empty they are.
Data.QUIVER_CLASS = 11
Data.QUIVER_SUBCLASS = 2
Data.AMMOPOUCH_SUBCLASS = 3
