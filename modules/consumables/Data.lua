local _, ns = ...
local consumables = ns.consumables
local Data = {}
consumables.Data = Data

-- Curated Forever lists in priority order: which items exist, which
-- outranks which, which carry a buff. IDs only; names resolve live so
-- tooltips and macros follow the client locale. One flavor, no
-- version plumbing: the package is Forever-only.

-- Rapid Regeneration, the bandage macro's spell step when known.
Data.rapidRegen = 1260270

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

-- Healing spells: Last Stand and Desperate Prayer, the latter
-- with every classic rank.
Data.spells = {
  { id = 12975, class = "WARRIOR" },
  { id = 19236, class = "PRIEST", ranks = { 13908, 19236, 19238, 19240, 19241, 19242, 19243 } },
}

Data.pots = {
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
}

Data.mana = {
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
}

Data.food = {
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
}

Data.drink = {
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
}

-- Protection scrolls in family order: Stamina first, then
-- Protection, Strength, Agility, Intellect, Spirit. Strongest rank
-- first within each family; ranks read from Forever client data
-- (SenseOS game-file reads, ForeverDB sightings). IDs only; names
-- resolve live so tooltips and macros follow the client locale.
Data.scrolls = {
  {
    { id = 10307 }, -- staminaIv
    { id = 4422 }, -- staminaIii
    { id = 1711 }, -- staminaIi
    { id = 1180 }, -- stamina
  },
  {
    { id = 10305 }, -- protectionIv
    { id = 4421 }, -- protectionIii
    { id = 1478 }, -- protectionIi
    { id = 3013 }, -- protection
  },
  {
    { id = 10310 }, -- strengthIv
    { id = 4426 }, -- strengthIii
    { id = 2289 }, -- strengthIi
    { id = 954 }, -- strength
  },
  {
    { id = 10309 }, -- agilityIv
    { id = 4425 }, -- agilityIii
    { id = 1477 }, -- agilityIi
    { id = 3012 }, -- agility
  },
  {
    { id = 10308 }, -- intellectIv
    { id = 4419 }, -- intellectIii
    { id = 2290 }, -- intellectIi
    { id = 955 }, -- intellect
  },
  {
    { id = 10306 }, -- spiritIv
    { id = 4424 }, -- spiritIii
    { id = 1712 }, -- spiritIi
    { id = 1181 }, -- spirit
  },
}

Data.bandages = {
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
}

-- Healthstones, strongest first.
Data.healthstones = {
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
}
