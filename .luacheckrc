-- Lint config for VocUI (Forever client, Lua 5.1). read_globals is
-- the allowlist of WoW API verified against the Forever build in
-- `## Interface:`; lint fails on any other global on purpose: add a
-- name here only after confirming it exists, under that namespace, in
-- the Forever build. Never from a wiki.
std = "lua51"
max_line_length = false
self = false
unused_args = false

-- Globals this package owns: the SavedVariable, slash registration,
-- and the addon compartment entry points named in the .toc.
globals = {
  "VocUIDB",
  "SLASH_VOCUI1", "SLASH_VOCUI2",
  "SlashCmdList",
  "UISpecialFrames",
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
  -- Drawer and Consumables names follow. Verified against the Forever
  -- build; see wiki/API-Ledger.md. GetProfessionInfo has no mirror row
  -- at all, so the profession line degrades instead of erroring where
  -- the client lacks it. Same for GetSpellBaseCooldown.
  "C_Container",
  "C_CVar",
  "C_Item",
  "C_MountJournal",
  "C_PetJournal",
  "C_Spell",
  "C_SpellBook",
  "C_ToyBox",
  "C_TradeSkillUI",
  "C_AddOns",
  "C_EventUtils",
  "C_Map",
  "C_SkillInfo",
  "C_Timer",
  "ClearCursor",
  "CreateMacro",
  "DeleteMacro",
  "EditMacro",
  "Enum",
  "GetActionInfo",
  "GetBuildInfo",
  "GetCursorInfo",
  "GetCursorPosition",
  "GetInstanceInfo",
  "GetInventoryItemID",
  "GetMacroBody",
  "GetNumSkillLines",
  "GetSkillLineInfo",
  "GetSpellBaseCooldown",
  "IsInInstance",
  "GetMacroIndexByName",
  "GetMacroInfo",
  "GetNumMacros",
  "GetProfessionInfo",
  "GetProfessions",
  "GetSpellBookItemInfo",
  "InCombatLockdown",
  "IsControlKeyDown",
  "MacroFrame",
  "MacroFrame_LoadUI",
  "MacroFrameText",
  "MacroSaveButton",
  "MAX_ACCOUNT_MACROS",
  "TooltipDataProcessor",
  "UnitClass",
  "UnitFactionGroup",
  "UnitLevel",
  "WOW_PROJECT_ID",
  "WOW_PROJECT_MAINLINE",
}

-- Tests install stubs onto _G by design.
files["tests/**"] = {
  std = "max",
  globals = { "print", "_G" },
  read_globals = { "os" },
}
