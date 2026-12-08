local _, ns = ...
local consumables = ns.consumables
local Data = {}
consumables.Data = Data

-- Game versions. Forever is the 16000s interface range; a mainline
-- project id counts as Retail. Anything else gets empty tables: the
-- macros stay valid (#showtooltip only) instead of guessing.
function Data.version()
  if type(GetBuildInfo) == "function" then
    local ok, _, _, _, toc = pcall(GetBuildInfo)
    if ok and type(toc) == "number" and toc >= 16000 and toc < 20000 then
      return "forever"
    end
  end
  if type(WOW_PROJECT_ID) == "number" and type(WOW_PROJECT_MAINLINE) == "number" then
    if WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then
      return "retail"
    end
  end
  return nil
end

function Data.lists(version)
  version = version or Data.version()
  return {
    pots = (Data.pots and Data.pots[version]) or {},
    mana = (Data.mana and Data.mana[version]) or {},
    food = (Data.food and Data.food[version]) or {},
    drink = (Data.drink and Data.drink[version]) or {},
    bandages = (Data.bandages and Data.bandages[version]) or {},
    healthstones = (Data.healthstones and Data.healthstones[version]) or {},
    delight = (Data.delight and Data.delight[version]) or {},
    spells = (Data.spells and Data.spells[version]) or {},
    ranks = (Data.ranks and Data.ranks[version]) or {},
    talents = (Data.talents and Data.talents[version]) or {},
  }
end

-- Withering potion IDs for the single Withering toggle. IDs only;
-- names resolve live so tooltips and macros follow the client locale.
Data.soulburn = 385899
Data.tinkerSpell = 452767
Data.tinkerSlots = { 1, 9, 18 }
Data.rapidRegen = 1260270
Data.withering = { 191369, 191370, 191371, 207039, 207040, 207041 }

-- Battleground and zone-locked map IDs (Forever branches of Blizzard's
-- own map table).
Data.maps = {
  av = 1459,
  wsg = 1460,
  ab = 1461,
  hinterlands = 1425,
  duskwood = 1431,
  ashenvale = 1440,
  feralas = 1444,
  zephras = 2991,
  darkspear = 2997,
}

-- Forever healing spells: Last Stand and Desperate Prayer, the latter
-- with every classic rank. Other versions add their own below.
Data.spells = {
  forever = {
    { id = 12975, class = "WARRIOR" },
    { id = 19236, class = "PRIEST", ranks = { 13908, 19236, 19238, 19240, 19241, 19242, 19243 } },
  },
  retail = {
    { id = 12975, class = "WARRIOR" },
    { id = 19236, class = "PRIEST" },
    { id = 185311, class = "ROGUE" },
    { id = 109304, class = "HUNTER" },
    { id = 322101, class = "MONK" },
    { id = 122781, class = "MONK", double = true },
    { id = 108416, class = "WARLOCK" },
    { id = 55233, class = "DEATHKNIGHT" },
    { id = 48743, class = "DEATHKNIGHT" },
    { id = 312411, class = "VULPERA" },
    {
      key = "spell_naaru",
      ids = { 59545, 59543, 59548, 416250, 121093, 59544, 59547, 370629, 28880 },
      racial = "DRAENEI",
    },
  },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

-- Cooldown talents that shorten a heal: talent id to the spell and the
-- seconds it shaves off, for the go-back timer.
Data.talents = {
  forever = {},
  retail = {
    [238100] = { spell = 19236, seconds = 20 },
    [270581] = { spell = 109304, seconds = 30 },
    [386686] = { spell = 108416, seconds = 15 },
    [1266818] = { spell = 48743, seconds = 30 },
  },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

Data.pots = {
  forever = {
    { id = 13446 }, -- major
    {
      { id = 18839 }, -- combat
      { id = 3928 }, -- superior
      { id = 288896 }, -- superiorForever
      { id = 274935 }, -- tessasTonic
    },
    {
      { id = 1710 }, -- greater
      { id = 287977 }, -- greaterForever
    },
    {
      { id = 268883 }, -- perishableHealingPotion
      { id = 929 }, -- healingPotion
    },
    {
      { id = 268882 }, -- perishableLesserHealingPotion
      { id = 858 }, -- lesser
      { id = 287967 }, -- lesserForever
    },
    {
      { id = 268881 }, -- perishableMinorHealingPotion
      { id = 118 }, -- minor
      { id = 287966 }, -- minorForever
    },
  },
  retail = {
    { id = 271884 }, -- concentratedSilvermoonPotion2
    { id = 271883 }, -- concentratedSilvermoonPotion1
    {
      { id = 245918 }, -- fleetingSilvermoonPotion2
      { id = 241304 }, -- silvermoonPotion2
    },
    {
      { id = 245919 }, -- fleetingSilvermoonPotion1
      { id = 241305 }, -- silvermoonPotion1
    },
    { id = 258138 }, -- potent
    {
      { id = 244849 }, -- fleetingInvigoratingHealingPotionR3
      { id = 244839 }, -- invigoratingHealingPotionR3
    },
    { id = 244838 }, -- invigoratingHealingPotionR2
    { id = 244835 }, -- invigoratingHealingPotionR1
    {
      { id = 212944 }, -- fleetingAlgariHealingPotionR3
      { id = 211880 }, -- algariHealingPotionR3
    },
    {
      { id = 212943 }, -- fleetingAlgariHealingPotionR2
      { id = 211879 }, -- algariHealingPotionR2
    },
    {
      { id = 212942 }, -- fleetingAlgariHealingPotionR1
      { id = 211878 }, -- algariHealingPotionR1
    },
    { id = 138486 }, -- thirdWind
    { id = 224021 }, -- survivalistsHealingPotion
    { id = 207041 }, -- witheringDreamsR3
    { id = 207040 }, -- witheringDreamsR2
    { id = 207039 }, -- witheringDreamsR1
    { id = 207023 }, -- dreamR3
    { id = 207022 }, -- dreamsR2
    { id = 207021 }, -- dreamR1
    { id = 191371 }, -- witheringR3
    { id = 191370 }, -- witheringR2
    { id = 191369 }, -- witheringR1
    { id = 191380 }, -- refreshingR3
    { id = 191379 }, -- refreshingR2
    { id = 191378 }, -- refreshingR1
    { id = 187802 }, -- cosmic
    { id = 171267 }, -- spiritual
    { id = 180317 }, -- soulful
    { id = 115498 }, -- ashran
    { id = 169451 }, -- abyssal
    { id = 152615 }, -- astral
    { id = 152494 }, -- coastal
    { id = 127834 }, -- ancient
    { id = 136569 }, -- aged
    { id = 109223 }, -- tonic
    { id = 76097 }, -- master
    { id = 57191 }, -- mythical
    { id = 33447 }, -- runic
    { id = 39671 }, -- resurgent
    { id = 22829 }, -- super
    { id = 13446 }, -- major
    { id = 858 }, -- lesser
    { id = 3928 }, -- superior
    { id = 118 }, -- minor
    { id = 1710 }, -- greater
    { id = 929 }, -- healingPotion
  },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

Data.mana = {
  forever = {
    { id = 13444 }, -- majorManaPotion
    { id = 18253, tags = { rejuv = 1 } }, -- majorRejuvenationPotion
    {
      { id = 18841 }, -- combatManaPotion
      { id = 13443 }, -- superiorManaPotion
      { id = 288897 }, -- superiorManaPotionForever
    },
    {
      { id = 6149 }, -- greaterManaPotion
      { id = 274935, tags = { rejuv = 1 } }, -- manaTessasTonic
    },
    { id = 3827 }, -- manaPotion
    {
      { id = 3385 }, -- lesserManaPotion
      { id = 287969 }, -- lesserManaPotionForever
    },
    {
      { id = 2455 }, -- minorManaPotion
      { id = 287968 }, -- minorManaPotionForever
    },
    { id = 2456, tags = { rejuv = 1 } }, -- minorRejuvenationPotion
  },
  retail = {
    {
      { id = 245916 }, -- fleetingLightfusedManaPotion2
      { id = 241300 }, -- lightfusedManaPotion2
    },
    {
      { id = 245917 }, -- fleetingLightfusedManaPotion1
      { id = 241301 }, -- lightfusedManaPotion1
    },
    { id = 241306, tags = { rejuv = 1 } }, -- manaRefreshingSerum2
    { id = 241307, tags = { rejuv = 1 } }, -- manaRefreshingSerum1
    {
      { id = 212950, tags = { rejuv = 1 } }, -- manaFleetingCavedwellersDelightR3
      { id = 212244, tags = { rejuv = 1 } }, -- manaCavedwellersDelightR3
    },
    {
      { id = 212949, tags = { rejuv = 1 } }, -- manaFleetingCavedwellersDelightR2
      { id = 212243, tags = { rejuv = 1 } }, -- manaCavedwellersDelightR2
    },
    {
      { id = 212948, tags = { rejuv = 1 } }, -- manaFleetingCavedwellersDelightR1
      { id = 212242, tags = { rejuv = 1 } }, -- manaCavedwellersDelightR1
    },
    {
      { id = 212947 }, -- fleetingAlgariManaPotionR3
      { id = 212241 }, -- algariManaPotionR3
    },
    {
      { id = 212946 }, -- fleetingAlgariManaPotionR2
      { id = 212240 }, -- algariManaPotionR2
    },
    {
      { id = 212945 }, -- fleetingAlgariManaPotionR1
      { id = 212239 }, -- algariManaPotionR1
    },
    { id = 224022 }, -- survivalistsManaPotion
    { id = 191386 }, -- aeratedManaPotionR3
    { id = 191385 }, -- aeratedManaPotionR2
    { id = 191384 }, -- aeratedManaPotionR1
    { id = 171268 }, -- spiritualManaPotion
    { id = 180318 }, -- soulfulManaPotion
    { id = 152495 }, -- coastalManaPotion
    { id = 127835 }, -- ancientManaPotion
    { id = 109222 }, -- draenicManaPotion
    {
      { id = 76098 }, -- masterManaPotion
      { id = 76094, tags = { rejuv = 1 } }, -- alchemistsRejuvenation
    },
    {
      { id = 57192 }, -- mythicalManaPotion
      { id = 57193, tags = { rejuv = 1 } }, -- mightyRejuvenationPotion
    },
    {
      { id = 33448 }, -- runicManaPotion
      { id = 42545 }, -- runicManaInjector
    },
    { id = 40087, tags = { rejuv = 1 } }, -- powerfulRejuvenationPotion
    {
      { id = 43570 }, -- endlessManaPotion
      { id = 40067 }, -- icyManaPotion
      { id = 43530 }, -- argentManaPotion
      { id = 22832 }, -- superManaPotion
      { id = 32948 }, -- auchenaiManaPotion
      { id = 33935 }, -- crystalManaPotion
      { id = 33093 }, -- manaPotionInjector
    },
    { id = 22850, tags = { rejuv = 1 } }, -- superRejuvenationPotion
    {
      { id = 28101 }, -- unstableManaPotion
      { id = 31840 }, -- majorCombatManaPotionAB
      { id = 31841 }, -- majorCombatManaPotionAV
      { id = 31854 }, -- majorCombatManaPotionEotS
      { id = 31855 }, -- majorCombatManaPotionWSG
      { id = 13444 }, -- majorManaPotion
    },
    { id = 18253, tags = { rejuv = 1 } }, -- majorRejuvenationPotion
    {
      { id = 18841 }, -- combatManaPotion
      { id = 13443 }, -- superiorManaPotion
    },
    { id = 6149 }, -- greaterManaPotion
    { id = 3827 }, -- manaPotion
    { id = 3385 }, -- lesserManaPotion
    { id = 2455 }, -- minorManaPotion
    { id = 2456, tags = { rejuv = 1 } }, -- minorRejuvenationPotion
  },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

Data.food = {
  forever = {
    { id = 22895 }, -- conjuredCinnamonRoll
    { id = 8076 }, -- conjuredSweetRoll
    { id = 8075 }, -- conjuredSourdough
    { id = 1487 }, -- conjuredPumpernickel
    { id = 1114 }, -- conjuredRye
    { id = 1113 }, -- conjuredBread
    { id = 5349 }, -- conjuredMuffin
    { id = 282018 }, -- restorativeBread
    { id = 238638, tags = { buff = 1 } }, -- filetOFlank
    { id = 250066, tags = { buff = 1 } }, -- soaringPamplona
    { id = 250067, tags = { buff = 1 } }, -- batHachee
    { id = 250068, tags = { buff = 1 } }, -- savoryTurtleStew
    { id = 250069, tags = { buff = 1 } }, -- flankAuPoivre
    { id = 250070, tags = { buff = 1 } }, -- bearBruscitti
    { id = 250071, tags = { buff = 1 } }, -- steamingStagSteak
    { id = 250072, tags = { buff = 1 } }, -- swiftstrikeSteak
    { id = 250075, tags = { buff = 1 } }, -- prehistoricPulledRaptor
    { id = 267341, tags = { buff = 1 } }, -- sweetpawJam
    { id = 13935, tags = { buff = 1 } }, -- bakedSalmonForever
    { id = 13933, tags = { buff = 1 } }, -- lobsterStewForever
    { id = 13932, tags = { buff = 1 } }, -- poachedSunscaleSalmonForever
    { id = 250065, tags = { buff = 1 } }, -- savoryStagSliders
    { id = 250076, tags = { buff = 1 } }, -- raptorRouladen
    { id = 286152, tags = { buff = 1 } }, -- platedArmorfish
    { id = 8957, tags = { buff = 1 } }, -- spinefinHalibutForever
    { id = 13930, tags = { buff = 1 } }, -- filetOfRedgillForever
    { id = 6887, tags = { buff = 1 } }, -- spottedYellowtailForever
    { id = 250073, tags = { buff = 1 } }, -- ragingRaptorRibs
    { id = 250074, tags = { buff = 1 } }, -- bearBrisket
    { id = 250078, tags = { buff = 1 } }, -- giantScrambledEggs
    { id = 274971, tags = { buff = 1 } }, -- brinySeafoodStew
    { id = 274976, tags = { buff = 1 } }, -- plainOlPaletusk
    { id = 8364, tags = { buff = 1 } }, -- mithrilHeadTroutForever
    { id = 4594, tags = { buff = 1 } }, -- rockscaleCodForever
    { id = 4593, tags = { buff = 1 } }, -- bristleWhiskerCatfishForever
    { id = 2685, tags = { buff = 1 } }, -- succulentPorkRibsForever
    { id = 4592, tags = { buff = 1 } }, -- longjawMudSnapperForever
    { id = 268912, tags = { buff = 1 } }, -- expiringCrabCake
    { id = 268913, tags = { buff = 1 } }, -- expiringCrocoliskSteak
    { id = 250077, tags = { buff = 1 } }, -- twiceSpicedRaptorSlice
    { id = 250080, tags = { buff = 1 } }, -- breakfastOmelette
    { id = 733, tags = { buff = 1 } }, -- westfallStewForever
    { id = 787, tags = { buff = 1 } }, -- slitherskinMackerelForever
    { id = 250079, tags = { buff = 1 } }, -- tastyRaptorBites
    { id = 263509, tags = { buff = 1 } }, -- skywallSouffle
    { id = 263512, tags = { buff = 1 } }, -- pincerBites
    { id = 2682, tags = { buff = 1 } }, -- cookedCrabClawForever
    { id = 6316, tags = { buff = 1 } }, -- lochFrenzyDelightForever
    { id = 5095, tags = { buff = 1 } }, -- rainbowFinAlbacoreForever
    { id = 6890, tags = { buff = 1 } }, -- smokedBearMeatForever
    { id = 6290, tags = { buff = 1 } }, -- brilliantSmallfishForever
    { id = 2681, tags = { buff = 1 } }, -- roastedBoarMeatForever
    { id = 21023, tags = { buff = 1 } }, -- dirgesKickinChimaerokChops
    { id = 20452, tags = { buff = 1 } }, -- smokedDesertDumplings
    { id = 18254, tags = { buff = 1 } }, -- runnTumTuberSurprise
    { id = 13810, tags = { buff = 1 } }, -- blessedSunfruit
    { id = 13934, tags = { buff = 1 } }, -- mightfishSteak
    { id = 18045, tags = { buff = 1 } }, -- tenderWolfSteak
    { id = 287973, tags = { buff = 1 } }, -- tenderWolfSteakForever
    { id = 12216, tags = { buff = 1 } }, -- spicedChiliCrab
    { id = 12218, tags = { buff = 1 } }, -- monsterOmelet
    { id = 16971, tags = { buff = 1 } }, -- clamletteSurprise
    { id = 13928, tags = { buff = 1 } }, -- grilledSquid
    { id = 287974, tags = { buff = 1 } }, -- grilledSquidForever
    { id = 13931, tags = { buff = 1 } }, -- nightfinSoup
    { id = 12215, tags = { buff = 1 } }, -- heavyKodoStew
    { id = 17222, tags = { buff = 1 } }, -- spiderSausage
    { id = 13929, tags = { buff = 1 } }, -- hotSmokedBass
    { id = 13927, tags = { buff = 1 } }, -- cookedGlossyMightfish
    { id = 21217, tags = { buff = 1 } }, -- sagefishDelight
    { id = 12213, tags = { buff = 1 } }, -- carrionSurprise
    { id = 6038, tags = { buff = 1 } }, -- giantClamScorcho
    { id = 13851, tags = { buff = 1 } }, -- hotWolfRibs
    { id = 12212, tags = { buff = 1 } }, -- jungleStew
    { id = 12214, tags = { buff = 1 } }, -- mysteryStew
    { id = 12210, tags = { buff = 1 } }, -- roastRaptor
    { id = 3729, tags = { buff = 1 } }, -- soothingTurtleBisque
    { id = 12211, tags = { buff = 1 } }, -- spicedWolfRibs
    { id = 4457, tags = { buff = 1 } }, -- barbecuedBuzzardWing
    { id = 20074, tags = { buff = 1 } }, -- heavyCrocoliskStew
    { id = 3728, tags = { buff = 1 } }, -- tastyLionSteak
    { id = 3726, tags = { buff = 1 } }, -- bigBearSteak
    { id = 3664, tags = { buff = 1 } }, -- crocoliskGumbo
    { id = 3665, tags = { buff = 1 } }, -- curiouslyTastyOmelet
    { id = 3666, tags = { buff = 1 } }, -- gooeySpiderCake
    { id = 5527, tags = { buff = 1 } }, -- goblinDeviledClams
    { id = 3727, tags = { buff = 1 } }, -- hotLionChops
    { id = 5480, tags = { buff = 1 } }, -- leanVenison
    { id = 12209, tags = { buff = 1 } }, -- leanWolfSteak
    { id = 3663, tags = { buff = 1 } }, -- murlocFinSoup
    { id = 1017, tags = { buff = 1 } }, -- seasonedWolfKabob
    { id = 5479, tags = { buff = 1 } }, -- crispyLizardTail
    { id = 21072, tags = { buff = 1 } }, -- smokedSagefish
    { id = 1082, tags = { buff = 1 } }, -- redridgeGoulash
    { id = 2684, tags = { buff = 1 } }, -- coyoteSteak
    { id = 2683, tags = { buff = 1 } }, -- crabCake
    { id = 2687, tags = { buff = 1 } }, -- dryPorkRibs
    { id = 3220, tags = { buff = 1 } }, -- bloodSausage
    { id = 3662, tags = { buff = 1 } }, -- crocoliskSteak
    { id = 5476, tags = { buff = 1 } }, -- filletOfFrenzy
    { id = 724, tags = { buff = 1 } }, -- goretuskLiverPie
    { id = 5477, tags = { buff = 1 } }, -- striderStew
    { id = 2888, tags = { buff = 1 } }, -- beerBastedBoarRibs
    { id = 12224, tags = { buff = 1 } }, -- crispyBatWing
    { id = 6888, tags = { buff = 1 } }, -- herbBakedEgg
    { id = 5472, tags = { buff = 1 } }, -- kaldoreiSpiderKabob
    { id = 5474, tags = { buff = 1 } }, -- roastedKodoMeat
    { id = 2680, tags = { buff = 1 } }, -- spicedWolfMeat
    { id = 17199, tags = { buff = 1 } }, -- badEggNog
    { id = 17198, tags = { buff = 1 } }, -- eggNog
    { id = 17197, tags = { buff = 1 } }, -- gingerbreadCookie
    { id = 7807, tags = { buff = 1 } }, -- candyBar
    { id = 7808, tags = { buff = 1 } }, -- chocolateSquare
    { id = 7806, tags = { buff = 1 } }, -- lollipop
    { id = 21254, tags = { buff = 1 } }, -- winterVeilCookie
    { id = 11584, tags = { buff = 1 } }, -- cactusAppleSurprise
    { id = 19301 }, -- alteracMannaBiscuit
    { id = 262433 }, -- ketharasHyjalStew
    { id = 20031 }, -- essenceMango
    { id = 13724 }, -- enrichedMannaBiscuit
    { id = 21215 }, -- graccusMinceMeatFruitcake
    { id = 23172 }, -- refreshingRedApple
    { id = 20516 }, -- bobbingApple
    { id = 3448 }, -- sengginRoot
    { id = 1401 }, -- greenTeaLeaf
    { id = 8952 }, -- roastedQuail
    { id = 287963 }, -- roastedQuailForever
    { id = 8932 }, -- alteracSwiss
    { id = 21031 }, -- cabbageKimchi
    { id = 19225 }, -- deepFriedCandybar
    { id = 8953 }, -- deepFriedPlantains
    { id = 8948 }, -- driedKingBolete
    { id = 23160 }, -- friendshipBread
    { id = 11444 }, -- grimGuzzlerBoar
    { id = 8950 }, -- homemadeCherryPie
    { id = 11415 }, -- mixedBerries
    { id = 21033 }, -- radishKimchi
    { id = 16171 }, -- shinsollo
    { id = 12763 }, -- ungoroEtherfruit
    { id = 22324 }, -- winterKimchi
    { id = 250081 }, -- clamLinguine
    { id = 260627 }, -- savoryShendralarSteak
    { id = 260628 }, -- stuffedPumpkin
    { id = 278122 }, -- carrotSalad
    { id = 13893 }, -- largeRawMightfish
    { id = 18255 }, -- runnTumTuber
    { id = 4599 }, -- curedHamSteak
    { id = 18635 }, -- bellarasNutterbar
    { id = 19306 }, -- crunchyFrog
    { id = 21030 }, -- darnassusKimchiPie
    { id = 3927 }, -- fineAgedCheddar
    { id = 9681 }, -- grilledKingCrawlerLegs
    { id = 16168 }, -- heavenPeach
    { id = 4602 }, -- moonHarvestPumpkin
    { id = 4608 }, -- rawBlackTruffle
    { id = 4601 }, -- softBananaBread
    { id = 17408 }, -- spicyBeefstick
    { id = 21552 }, -- stripedYellowtail
    { id = 16766 }, -- undermineClamChowder
    { id = 13546 }, -- bloodbellyFish
    { id = 249796 }, -- hyjalBerries
    { id = 260624 }, -- pristinePeach
    { id = 260625 }, -- garnishedRiceCake
    { id = 13755 }, -- winterSquid
    { id = 3771 }, -- wildHogShank
    { id = 4607 }, -- deliciousCaveMold
    { id = 4539 }, -- goldenbarkApple
    { id = 17407 }, -- graccusHomemadeMeatPie
    { id = 18632 }, -- moonbrookRiotTaffy
    { id = 4544 }, -- mulgoreSpiceBread
    { id = 19224 }, -- redHotWings
    { id = 1707 }, -- stormwindBrie
    { id = 16169 }, -- wildRicecake
    { id = 6807 }, -- frogLegStew
    { id = 260623 }, -- candiedFruitSampler
    { id = 278118 }, -- richBroth
    { id = 278120 }, -- fruitPlatter
    { id = 11951 }, -- whipperRootTuber
    { id = 3770 }, -- muttonChop
    { id = 422 }, -- dwarvenMild
    { id = 4542 }, -- moistCornbread
    { id = 19305 }, -- pickledKodoFoot
    { id = 4538 }, -- snapvineWatermelon
    { id = 4606 }, -- spongyMorel
    { id = 16170 }, -- steamedMandu
    { id = 7228 }, -- tigulesStrawberryIceCream
    { id = 5478 }, -- digRatStew
    { id = 248613 }, -- lightningInABottle
    { id = 278121 }, -- smokedSausage
    { id = 5473 }, -- scorpidSurprise
    { id = 5526 }, -- clamChowder
    { id = 2287 }, -- haunchOfMeat
    { id = 414 }, -- dalaranSharp
    { id = 12238 }, -- darkshoreGrouper
    { id = 17119 }, -- deeprunRatKabob
    { id = 5066 }, -- fissurePlant
    { id = 4541 }, -- freshlyBakedBread
    { id = 17406 }, -- holidayCheesewheel
    { id = 4605 }, -- redSpeckledMushroom
    { id = 19304 }, -- spicedBeefJerky
    { id = 18633 }, -- styleensSourSuckerpop
    { id = 4537 }, -- telabimBanana
    { id = 16167 }, -- versicolorTreat
    { id = 1326 }, -- sauteedSunfish
    { id = 252026 }, -- gustberryPie
    { id = 252029 }, -- hippogryphFlank
    { id = 252030 }, -- pungentSkycheddar
    { id = 252032 }, -- redDeliciousStormapple
    { id = 278117 }, -- hardBoiledEggs
    { id = 117 }, -- toughJerky
    { id = 5525 }, -- boiledClamsForever
    { id = 16166 }, -- beanSoup
    { id = 17344 }, -- candyCane
    { id = 2679 }, -- charredWolfMeat
    { id = 19223 }, -- darkmoonDog
    { id = 2070 }, -- darnassianBleu
    { id = 4604 }, -- forestMushroomCap
    { id = 7097 }, -- legMeat
    { id = 5057 }, -- ripeWatermelon
    { id = 4536 }, -- shinyRedApple
    { id = 4656 }, -- smallPumpkin
    { id = 4540 }, -- toughHunkOfBread
    { id = 961 }, -- healingHerb
    { id = 19995 }, -- harvestBoar
    { id = 19696 }, -- harvestBread
    { id = 19996 }, -- harvestFish
    { id = 19994 }, -- harvestFruit
    { id = 252022 }, -- galestriderJerky
    { id = 252023 }, -- zaalanarrSharp
    { id = 252028 }, -- freshGustberryBread
    { id = 267474 }, -- galesweptForestshroom
    { id = 278119 }, -- breadWithButter
    { id = 278569 }, -- yesterdaysLeftovers
    { id = 6299 }, -- sicklyLookingFish
    { id = 11109 }, -- specialChickenFeed
    { id = 278265 }, -- nutritiousSlimeSludge
    { id = 21235 }, -- winterVeilRoast
  },
  retail = {
    { id = 113509 }, -- conjuredManaBun
    { id = 80618 }, -- conjuredManaBuns
    { id = 80610 }, -- conjuredManaPudding
    { id = 65499 }, -- conjuredManaCake
    { id = 43523 }, -- conjuredManaStrudel
    { id = 43518 }, -- conjuredManaPie
    { id = 65517 }, -- conjuredManaLollipop
    { id = 65516 }, -- conjuredManaCupcake
    { id = 65515 }, -- conjuredManaBrownie
    { id = 65500 }, -- conjuredManaCookie
    { id = 265096 }, -- conjuredSouffle
    { id = 265097 }, -- conjuredCinnamonRoll2
    { id = 265098 }, -- conjuredCroissant2
    { id = 275269, tags = { buff = 1 } }, -- heartyFeastOfKnowledge
    { id = 275266, tags = { buff = 1 } }, -- feastOfKnowledge
    { id = 242747, tags = { buff = 1 } }, -- heartyRoyalRoast
    { id = 242275, tags = { buff = 1 } }, -- royalRoast
    { id = 222728, tags = { buff = 1 } }, -- beledarsBounty
    { id = 235853, tags = { buff = 1 } }, -- heartyAuthenticUndermineClamChowder
    { id = 233062, tags = { buff = 1 } }, -- pocketPizza
    { id = 233118, tags = { buff = 1 } }, -- incontinentalTakeout
    { id = 275264, tags = { buff = 1 } }, -- amaniCornucopia
    { id = 242287, tags = { buff = 1 } }, -- arcanoCutlets
    { id = 242279, tags = { buff = 1 } }, -- bakedLuckyLoa
    { id = 242296, tags = { buff = 1 } }, -- bloodthistleWrappedCutlets
    { id = 242302, tags = { buff = 1 } }, -- bloomSkewers
    { id = 242273, tags = { buff = 1 } }, -- bloomingFeast
    { id = 242276, tags = { buff = 1 } }, -- braisedBloodHunter
    { id = 242280, tags = { buff = 1 } }, -- butteredRootCrab
    { id = 242274, tags = { buff = 1 } }, -- championsBento
    { id = 242277, tags = { buff = 1 } }, -- crimsonCalamari
    { id = 242292, tags = { buff = 1 } }, -- eversongPudding
    { id = 242309, tags = { buff = 1 } }, -- farstriderRations
    { id = 242286, tags = { buff = 1 } }, -- felKissedFilet
    { id = 242294, tags = { buff = 1 } }, -- felberryFigs
    { id = 255848, tags = { buff = 1 } }, -- floraFrenzy
    { id = 242306, tags = { buff = 1 } }, -- foragersMedley
    { id = 242291, tags = { buff = 1 } }, -- friedBloomtail
    { id = 242281, tags = { buff = 1 } }, -- glitterSkewers
    { id = 255846, tags = { buff = 1 } }, -- harandarCelebration
    { id = 242295, tags = { buff = 1 } }, -- hearthflameSupper
    { id = 275267, tags = { buff = 1 } }, -- heartyAmaniCornucopia
    { id = 242759, tags = { buff = 1 } }, -- heartyArcanoCutlets
    { id = 242768, tags = { buff = 1 } }, -- heartyBloodthistleWrappedCutlets
    { id = 242769, tags = { buff = 1 } }, -- heartyBloomSkewers
    { id = 242745, tags = { buff = 1 } }, -- heartyBloomingFeast
    { id = 242748, tags = { buff = 1 } }, -- heartyBraisedBloodHunter
    { id = 242752, tags = { buff = 1 } }, -- heartyButteredRootCrab
    { id = 242746, tags = { buff = 1 } }, -- heartyChampionsBento
    { id = 242749, tags = { buff = 1 } }, -- heartyCrimsonCalamari
    { id = 242764, tags = { buff = 1 } }, -- heartyEversongPudding
    { id = 242776, tags = { buff = 1 } }, -- heartyFarstriderRations
    { id = 242758, tags = { buff = 1 } }, -- heartyFelKissedFilet
    { id = 242766, tags = { buff = 1 } }, -- heartyFelberryFigs
    { id = 267000, tags = { buff = 1 } }, -- heartyFloraFrenzy
    { id = 268680, tags = { buff = 1 } }, -- heartyFloraFrenzy2
    { id = 242773, tags = { buff = 1 } }, -- heartyForagersMedley
    { id = 242763, tags = { buff = 1 } }, -- heartyFriedBloomtail
    { id = 242753, tags = { buff = 1 } }, -- heartyGlitterSkewers
    { id = 266996, tags = { buff = 1 } }, -- heartyHarandarCelebration
    { id = 242767, tags = { buff = 1 } }, -- heartyHearthflameSupper
    { id = 268679, tags = { buff = 1 } }, -- heartyImpossiblyRoyalRoast
    { id = 275268, tags = { buff = 1 } }, -- heartyLoasGathering
    { id = 242770, tags = { buff = 1 } }, -- heartyManaInfusedStew
    { id = 242754, tags = { buff = 1 } }, -- heartyNullAndVoidPlate
    { id = 242775, tags = { buff = 1 } }, -- heartyPortableSnack
    { id = 275262, tags = { buff = 1 } }, -- heartyPufferPlate
    { id = 242744, tags = { buff = 1 } }, -- heartyQueldoreiMedley
    { id = 266986, tags = { buff = 1 } }, -- heartyQueldoreiMedley2
    { id = 242774, tags = { buff = 1 } }, -- heartyQuickSandwich
    { id = 242751, tags = { buff = 1 } }, -- heartyRootlandSurprise
    { id = 266985, tags = { buff = 1 } }, -- heartySilvermoonParade
    { id = 242772, tags = { buff = 1 } }, -- heartySilvermoonStandard
    { id = 242761, tags = { buff = 1 } }, -- heartySpellfireFilet
    { id = 242771, tags = { buff = 1 } }, -- heartySpicedBiscuits
    { id = 242755, tags = { buff = 1 } }, -- heartySunSearedLumifin
    { id = 242765, tags = { buff = 1 } }, -- heartySunwellDelight
    { id = 275263, tags = { buff = 1 } }, -- heartySweetAndSourSkewers
    { id = 242750, tags = { buff = 1 } }, -- heartyTastySmokedTetra
    { id = 242760, tags = { buff = 1 } }, -- heartyTwilightAnglersMedley
    { id = 275259, tags = { buff = 1 } }, -- heartyVenomSpicedCutlets
    { id = 242756, tags = { buff = 1 } }, -- heartyVoidKissedFishRolls
    { id = 242757, tags = { buff = 1 } }, -- heartyWarpedWiseWings
    { id = 242762, tags = { buff = 1 } }, -- heartyWiseTails
    { id = 255847, tags = { buff = 1 } }, -- impossiblyRoyalRoast
    { id = 275265, tags = { buff = 1 } }, -- loasGathering
    { id = 242303, tags = { buff = 1 } }, -- manaInfusedStew
    { id = 242282, tags = { buff = 1 } }, -- nullAndVoidPlate
    { id = 242308, tags = { buff = 1 } }, -- portableSnack
    { id = 275260, tags = { buff = 1 } }, -- pufferPlate
    { id = 242272, tags = { buff = 1 } }, -- queldoreiMedley
    { id = 242307, tags = { buff = 1 } }, -- quickSandwich
    { id = 255845, tags = { buff = 1 } }, -- silvermoonParade
    { id = 242305, tags = { buff = 1 } }, -- silvermoonStandard
    { id = 242289, tags = { buff = 1 } }, -- spellfireFilet
    { id = 242304, tags = { buff = 1 } }, -- spicedBiscuits
    { id = 242283, tags = { buff = 1 } }, -- sunSearedLumifin
    { id = 242293, tags = { buff = 1 } }, -- sunwellDelight
    { id = 275261, tags = { buff = 1 } }, -- sweetAndSourSkewers
    { id = 242278, tags = { buff = 1 } }, -- tastySmokedTetra
    { id = 242288, tags = { buff = 1 } }, -- twilightAnglersMedley
    { id = 275258, tags = { buff = 1 } }, -- venomSpicedCutlets
    { id = 242284, tags = { buff = 1 } }, -- voidKissedFishRolls
    { id = 242285, tags = { buff = 1 } }, -- warpedWiseWings
    { id = 242290, tags = { buff = 1 } }, -- wiseTails
    { id = 260276 }, -- akilstew
    { id = 260288 }, -- alndustInfusedFeast
    { id = 280182 }, -- coiledCurry
    { id = 260262 }, -- fairbreezeFeast
    { id = 280183 }, -- harrierHotcakes
    { id = 260275 }, -- mukleechCurry
    { id = 260264 }, -- queldanasRations
    { id = 260277 }, -- sedgeCrawlerGumbo
    { id = 260286 }, -- shroomsAndNectar
    { id = 260263 }, -- silvermoonSoireeSpread
    { id = 280184 }, -- sweetsawSurprise
    { id = 260287 }, -- worldRootsBanquet
    { id = 260292 }, -- asteroidSoup
    { id = 260298 }, -- astralApplePie
    { id = 260270 }, -- bogLegs
    { id = 260257 }, -- ghostlandsPepper
    { id = 260269 }, -- jerkBoarJerky
    { id = 260256 }, -- luxuriousOmelette
    { id = 264991 }, -- murderRoe
    { id = 260299 }, -- roastedAbyssalEel
    { id = 260280 }, -- sauteedFungalTubers
    { id = 260291 }, -- stargazerPudding
    { id = 260281 }, -- stirFriedSaptorSirloin
    { id = 246383 }, -- sunBastedCeviche
    { id = 265674 }, -- tastyMeat
    { id = 260297 }, -- voidfarersRespite
    { id = 264992 }, -- bloodKnightBurger
    { id = 264993 }, -- delicateDartLegs
    { id = 264995 }, -- goldenboughPreserves
    { id = 264973 }, -- goldenmistGouda
    { id = 260254 }, -- kalethasSunsalad
    { id = 260279 }, -- lightbloominOnion
    { id = 260255 }, -- managiRoll
    { id = 260268 }, -- pangoAndMash
    { id = 264994 }, -- pickledBloomShoots
    { id = 260278 }, -- potatoadSalad
    { id = 260290 }, -- quelthalasCheese
    { id = 260289 }, -- rendoreiRations
    { id = 260267 }, -- steamedHexxalorLobster
    { id = 238896 }, -- machosMagnificentFishTacos
  },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

Data.drink = {
  forever = {
    { id = 8079 }, -- conjuredCrystalWater
    { id = 8078 }, -- conjuredSparklingWater
    { id = 8077 }, -- conjuredMineralWater
    { id = 3772 }, -- conjuredSpringWater
    { id = 2136 }, -- conjuredPurifiedWater
    { id = 2288 }, -- conjuredFreshWater
    { id = 5350 }, -- conjuredWater
    { id = 282018 }, -- restorativeBread
    { id = 249870, tags = { buff = 1 } }, -- sagesTea
    { id = 249876, tags = { buff = 1 } }, -- wickedSmoothie
    { id = 249869, tags = { buff = 1 } }, -- sunnyTea
    { id = 249875, tags = { buff = 1 } }, -- spicySmoothie
    { id = 249868, tags = { buff = 1 } }, -- triageTea
    { id = 249874, tags = { buff = 1 } }, -- calcifiedSmoothie
    { id = 10841, tags = { buff = 1 } }, -- goldthornTeaForever
    { id = 249867, tags = { buff = 1 } }, -- rootTea
    { id = 249873, tags = { buff = 1 } }, -- mrrgglSmrrthle
    { id = 249866, tags = { buff = 1 } }, -- royalTea
    { id = 249872, tags = { buff = 1 } }, -- slimySmoothie
    { id = 249865, tags = { buff = 1 } }, -- peaceTea
    { id = 249871, tags = { buff = 1 } }, -- venomousSmoothie
    { id = 20031 }, -- essenceMango
    { id = 13724 }, -- enrichedMannaBiscuit
    { id = 19301 }, -- alteracMannaBiscuit
    { id = 21215 }, -- graccusMinceMeatFruitcake
    { id = 23172 }, -- refreshingRedApple
    { id = 262433 }, -- ketharasHyjalStew
    { id = 3448 }, -- sengginRoot
    { id = 1401 }, -- greenTeaLeaf
    { id = 231778 }, -- mountainSpringWater
    { id = 19318 }, -- bottledAlteracSpringWater
    { id = 18300 }, -- hyjalNectar
    { id = 8766 }, -- morningGloryDew
    { id = 287964 }, -- morningGloryDewForever
    { id = 1645 }, -- moonberryJuice
    { id = 19300 }, -- bottledWinterspringWater
    { id = 1708 }, -- sweetNectar
    { id = 4791 }, -- enchantedWater
    { id = 1205 }, -- melonJuice
    { id = 9451 }, -- bubblingWater
    { id = 19299 }, -- fizzyFaireDrink
    { id = 1179 }, -- iceColdMilk
    { id = 17404 }, -- blendedBeanBrew
    { id = 252027 }, -- gustberryJuice
    { id = 159 }, -- refreshingSpringWater
    { id = 252031 }, -- crispSpringWater
  },
  retail = {
    { id = 265099 }, -- conjuredTea
    { id = 113509 }, -- conjuredManaBun
    { id = 80618 }, -- conjuredManaBuns
    { id = 80610 }, -- conjuredManaPudding
    { id = 65499 }, -- conjuredManaCake
    { id = 43523 }, -- conjuredManaStrudel
    { id = 43518 }, -- conjuredManaPie
    { id = 65517 }, -- conjuredManaLollipop
    { id = 65516 }, -- conjuredManaCupcake
    { id = 65515 }, -- conjuredManaBrownie
    { id = 65500 }, -- conjuredManaCookie
    { id = 242298, tags = { buff = 1 } }, -- argentleafTea
    { id = 242299, tags = { buff = 1 } }, -- sanguithornTea
    { id = 242301, tags = { buff = 1 } }, -- azerootTea
    { id = 242297 }, -- manaLilyTea
    { id = 242300 }, -- tranquilityBloomTea
    { id = 260260 }, -- springrunnerSparkling
    { id = 260261 }, -- bloomNectar
    { id = 260273 }, -- teaOfMistsAndRain
    { id = 260274 }, -- denshroomDeepRoast
    { id = 260284 }, -- lashroomQuencher
    { id = 260285 }, -- extractOfLightbloom
    { id = 260295 }, -- purifiedStormWater
    { id = 260296 }, -- shadeleafTea
    { id = 260258 }, -- purifiedCordial
    { id = 260259 }, -- everspringWater
    { id = 260271 }, -- rootJuice
    { id = 260272 }, -- crispBluffBock
    { id = 260282 }, -- refreshingAhluaWater
    { id = 260283 }, -- grottoGulp
    { id = 260293 }, -- voidPort
    { id = 260294 }, -- voidwyrmAbsinthe
    { id = 264981 }, -- goldengroveJuice
    { id = 264982 }, -- wineNot
    { id = 264983 }, -- sunwellShot
    { id = 264984 }, -- darkwellDraft
    { id = 264985 }, -- dawnmosa
    { id = 264987 }, -- magistersMead
    { id = 264989 }, -- dragonhawkFlight
    { id = 264990 }, -- fairbreezeFranciacorta
    { id = 265664 }, -- buddingLight
    { id = 265665 }, -- chanterelleShandy
    { id = 265666 }, -- worldRootBeer
    { id = 265667 }, -- brightClaw
  },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

Data.bandages = {
  forever = {
    { id = 232433, tags = { aid = 300 } }, -- denseRuneclothBandage
    { id = 14530, tags = { aid = 225 } }, -- heavyRuneclothBandage
    { id = 14529, tags = { aid = 200 } }, -- runeclothBandage
    { id = 8545, tags = { aid = 175 } }, -- heavyMageweaveBandage
    { id = 8544, tags = { aid = 150 } }, -- mageweaveBandage
    { id = 6451, tags = { aid = 125 } }, -- heavySilkBandage
    { id = 6450, tags = { aid = 100 } }, -- silkBandage
    { id = 3531, tags = { aid = 75 } }, -- heavyWoolBandage
    { id = 3530, tags = { aid = 50 } }, -- woolBandage
    { id = 2581, tags = { aid = 20 } }, -- heavyLinenBandage
    { id = 1251, tags = { aid = 1 } }, -- linenBandage
  },
  retail = {
    { id = 239713 }, -- brightlinenBandageR2
    { id = 239711 }, -- brightlinenBandageR1
    { id = 224442 }, -- weaverclothBandageR3
    { id = 224441 }, -- weaverclothBandageR2
    { id = 224440 }, -- weaverclothBandageR1
    { id = 194050 }, -- wilderclothBandageR3
    { id = 194049 }, -- wilderclothBandageR2
    { id = 194048 }, -- wilderclothBandageR1
    { id = 173191 }, -- heavyShroudedClothBandage
    { id = 173192 }, -- shroudedClothBandage
    { id = 158382 }, -- deepSeaBandage
    { id = 158381 }, -- tidesprayLinenBandage
    { id = 133942 }, -- silkweaveSplint
    { id = 133940 }, -- silkweaveBandage
    { id = 72986, tags = { aid = 550 } }, -- heavyWindwoolBandage
    { id = 72985, tags = { aid = 500 } }, -- windwoolBandage
    { id = 53051, tags = { aid = 500 } }, -- denseEmbersilkBandage
    { id = 53050, tags = { aid = 475 } }, -- heavyEmbersilkBandage
    { id = 53049, tags = { aid = 425 } }, -- embersilkBandage
    { id = 34722, tags = { aid = 400 } }, -- heavyFrostweaveBandage
    { id = 34721, tags = { aid = 350 } }, -- frostweaveBandage
    { id = 21991, tags = { aid = 325 } }, -- heavyNetherweaveBandage
    { id = 21990, tags = { aid = 300 } }, -- netherweaveBandage
    { id = 14530, tags = { aid = 225 } }, -- heavyRuneclothBandage
    { id = 14529, tags = { aid = 200 } }, -- runeclothBandage
    { id = 8545, tags = { aid = 175 } }, -- heavyMageweaveBandage
    { id = 8544, tags = { aid = 150 } }, -- mageweaveBandage
    { id = 6451, tags = { aid = 125 } }, -- heavySilkBandage
    { id = 6450, tags = { aid = 100 } }, -- silkBandage
    { id = 3531, tags = { aid = 75 } }, -- heavyWoolBandage
    { id = 3530, tags = { aid = 50 } }, -- woolBandage
    { id = 2581, tags = { aid = 20 } }, -- heavyLinenBandage
    { id = 1251, tags = { aid = 1 } }, -- linenBandage
  },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

-- Healthstones, strongest first. Forever carries its own ladder;
-- Retail carries the current stone plus the demonic one.
Data.healthstones = {
  forever = {
    19013,
    9421,
    19012,
    19011,
    5510,
    19010,
    11951,
    19009,
    5509,
    23683,
    19008,
    19007,
    5511,
    19006,
    19005,
    19004,
    5512,
  },
  retail = { 5512, 224464 },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

-- Cavedweller's Delight, its own step: refreshing serum first, then the
-- R3, R2, R1 delights with their fleeting versions ahead of each.
Data.delight = {
  forever = {},
  retail = {
    { id = 241306 },
    { id = 241307 },
    { { id = 212950 }, { id = 212244 } },
    { { id = 212949 }, { id = 212243 } },
    { { id = 212948 }, { id = 212242 } },
  },
  classic = {},
  tbc = {},
  wrath = {},
  cata = {},
  mists = {},
}

Data.macros = { "AutoPotion", "AutoManaPotion", "AutoFood", "AutoDrink", "AutoBandage" }
