I make these addons for myself. You might find them useful too.

VocUI is one small package for the Forever client: five modules under one settings tree and one slash command, no dependencies. Each module is one toggle; the behavior stays baked in.

## Modules

- **Drawer**: a macro carrying `#vui:drawer` pops a secure flyout, one button per `#/command` line: spells, items, mounts, pets, profession spells, plain macros. The legacy `#plumber:drawer` directive works too.
- **Consumables**: six character-specific macros that always use the best available item or spell in your bags: AutoPotion, AutoManaPotion, AutoFood, AutoDrink, AutoBandage, AutoScroll. You press the key; the module keeps the macro text current. AutoFood prefers Well Fed food; AutoScroll prefers Stamina.
- **Ammo**: buys the best arrows or bullets at each vendor for your quiver or pouch slots, Hunter only. A Fill Ammo button on the vendor window runs the same refill by hand.
- **Crafting**: marks profession recipes a vendor trip would unlock. Rows read [+N] with the shopping list on hover. Vendor stock is learned from merchant visits.
- **Experience**: rolling XP per hour and time to level on a Blizzard-native bar, with rested and banked quest XP overlays, active bonus lines, and reputation tracking at max level.

## Commands

```
/vui                    open Settings > AddOns > VocUI
/vui help               list commands
/vui drawer refresh     rebuild every drawer now
/vui drawer survey      list drawer macros and their buttons
```

`/vocui` works anywhere `/vui` does.

## Compatibility

- World of Warcraft: Forever only. Not retail.
- No dependencies. Baganator, Journalator, and Syndicator are soft guests when present, never requirements.
- Also in the addon compartment on the minimap.

Know what you are adopting: defaults tuned to one person's keybinds, habits, and taste, maintained for an audience of one. MIT licensed, fork it freely. There is no support queue and no feature requests; if it fits your play, that is a bonus, not a promise.

---

### The Voc family

Tiny World of Warcraft addons that each do one job, stay out of combat, and look native next to Blizzard's UI. Install one or all five.

- **VocUI**: five small modules for Forever under one settings tree (Forever only)
- **VocWarbank**: warband bank cleanup. Rank every item, keep what matters, clear the rest
- **VocGear**: auto-equip bag upgrades out of combat, with or without Pawn
- **VocXP**: XP bar with XP per hour and XP bonuses; reputation at max level
- **VocVendor**: auto sell junk and auto repair at every vendor

More at wow.vocino.com
