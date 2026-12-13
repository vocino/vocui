-- Lint config for VocUI (Forever client, Lua 5.1). read_globals is
-- the allowlist of WoW API verified against the Forever build in
-- `## Interface:`; lint fails on any other global on purpose: add a
-- name here only after confirming it exists, under that namespace, in
-- the Forever build. Never from a wiki.
std = "lua51"
max_line_length = false
self = false
unused_args = false
-- The Blizzard UI source mirror lives here for API verification
-- (wiki/API-Verification.md) and is not this package: CI never sees
-- it, and these patterns keep local runs on the package too.
exclude_files = {
  ".reference/**",
}

-- Globals this package owns: the SavedVariable, slash registration,
-- and the addon compartment entry points named in the .toc.
globals = {
  "VocUIDB",
  "SLASH_VOCUI1", "SLASH_VOCUI2",
  "SlashCmdList",
  "VocUI_CompartmentClick", "VocUI_CompartmentEnter", "VocUI_CompartmentLeave",
}

-- WoW API and UI globals read by the package. Scaffold core first,
-- presence-gated at the call site; a missing API is never an error.
read_globals = {
  "CreateFrame",
  "CreateSettingsButtonInitializer",
  "CreateSettingsListSectionHeaderInitializer",
  "GameTooltip",
  "PlaySound", "SOUNDKIT",
  "Settings", "SettingsPanel",
  "UIParent",
  "hooksecurefunc",
  -- Drawer, Consumables, and XP names follow. Verified against the
  -- Forever build; see wiki/API-Ledger.md. GetProfessionInfo has no
  -- mirror row at all, so the profession line degrades instead of
  -- erroring where the client lacks it.
  "C_ChatInfo",
  "C_Container",
  "C_CurrencyInfo",
  "C_CVar",
  "C_GossipInfo",
  "C_Item",
  "C_MajorFactions",
  "C_MountJournal",
  "C_PetJournal",
  "C_PvP",
  "C_QuestLog",
  "C_Reputation",
  "C_UnitAuras",
  "EventRegistry",
  "EXHAUSTION_TICK_OFFSET_Y",
  "C_Spell",
  "C_SpellBook",
  "C_ToyBox",
  "C_TradeSkillUI",
  "GetAchievementCriteriaInfo",
  "GetAchievementNumCriteria",
  "GetLFGDungeonInfo",
  "ProfessionsRecipeListRecipeMixin",
  "C_AddOns",
  "Syndicator", -- soft guest: presence-gated at every call, verified live in game
  "Auctionator", -- soft guest: documented v1 price API, presence-gated and pcall-guarded at every call
  "C_EventUtils",
  "C_Map",
  "C_MerchantFrame", -- ammo merchant info (namespaced table form, forever Mainline)
  "C_SkillInfo",
  "C_Timer",
  "canaccessvalue",
  "ClearCursor",
  "CreateMacro",
  "DeleteMacro",
  "EditMacro",
  "Enum",
  "GetActionInfo",
  "GetBuildInfo",
  "GetMaxLevelForPlayerExpansion",
  "GetMaxPlayerLevel",
  "GetQuestLogRewardXP",
  "GetTime",
  "GetXPExhaustion",
  "GetCursorInfo",
  "GetCursorPosition",
  "GetInstanceInfo",
  "GetInventoryItemID",
  "GetMacroBody",
  "GetNumSkillLines",
  "GetSkillLineInfo",
  "IsInInstance",
  "GetMacroIndexByName",
  "GetMacroInfo",
  "GetMerchantNumItems",
  "GetMerchantItemInfo",
  "GetMerchantItemID",
  "BuyMerchantItem",
  "GetMoney",
  "MerchantFrame", -- ammo Fill Ammo button parents to the vendor window
  "GetNumMacros",
  "GetProfessionInfo",
  "GetProfessions",
  "GetSpellBookItemInfo",
  "InCombatLockdown",
  "IsControlKeyDown",
  "IsInGroup",
  "IsInGuild",
  "IsMouseButtonDown",
  "IsXPUserDisabled",
  "LE_PARTY_CATEGORY_HOME",
  "LE_PARTY_CATEGORY_INSTANCE",
  "MacroFrame",
  "MacroFrame_LoadUI",
  "MacroFrameText",
  "MAX_REPUTATION_REACTION",
  "MacroSaveButton",
  "MAX_ACCOUNT_MACROS",
  "MAX_CHARACTER_MACROS",
  "NUM_BAG_SLOTS",
  "ShouldRestedXpBarDisplayWhenOverflowing",
  "STATUS_BAR_CONTAINER_WIDTH",
  "STATUS_BAR_NUM_SEGMENTS",
  "STATUS_BAR_SIZE_ADJUSTMENT",
  "StatusTrackingBarManager",
  "TooltipDataProcessor",
  "UIFrameFadeIn",
  "UIFrameFadeOut",
  "UnitAffectingCombat",
  "UnitExists", -- conceal target check (names the target unit)
  "UnitClass",
  "UnitFactionGroup",
  "UnitGUID",
  "UnitLevel",
  "UnitXP",
  "UnitXPMax",
  "WOW_PROJECT_ID",
  "WOW_PROJECT_MAINLINE",
  "VocXPDB", -- guest read only: one-time migration from a standalone VocXP profile
}

-- Tests install stubs onto _G by design.
files["tests/**"] = {
  std = "max",
  globals = { "print", "_G" },
  read_globals = { "os" },
}
