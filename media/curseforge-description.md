I built this for myself. It is only for me. If you find value in it, go for it.

VocUI is where my quality of life modules live: the small things I built to make my own gameplay more enjoyable, in one package for the Forever client. One settings tree, one slash command. Each module is one toggle, tuned to my keybinds and habits. Nothing here is designed for anyone else, and nothing onboards a stranger.

## What's in there

- **Drawer**: a macro carrying `#vui:drawer` pops a secure flyout, one button per `#/command` line: spells, items, mounts, pets, profession spells, plain macros. The legacy `#plumber:drawer` directive works too. I wanted flyouts without another action bar addon.
- **Consumables**: six character-specific macros that always use the best available item or spell in my bags: AutoPotion, AutoManaPotion, AutoFood, AutoDrink, AutoBandage, AutoScroll. I press the key; the module keeps the macro text current. AutoFood prefers Well Fed food; AutoScroll prefers Stamina.
- **Ammo**: buys the best arrows or bullets at each vendor for my quiver or pouch slots, Hunter only. A Fill Ammo button on the vendor window runs the same refill by hand. I kept forgetting to restock.
- **Crafting**: marks profession recipes a vendor trip would unlock. Rows read [+N] with the shopping list on hover. Vendor stock is learned from merchant visits.
- **Experience**: rolling XP per hour and time to level on a Blizzard-native bar, with rested and banked quest XP overlays, active bonus lines, and reputation tracking at max level.
- **Spelunker**: completed Master Spelunker dungeons get the Legacy Challenges check beside their name in the Looking For Group list, so I can see what to queue for next without opening a second window. It reads the achievement live, so a dungeon I just finished is marked next time I open the list.

Modules come and go as my play changes. This list is whatever is in there right now.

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

MIT licensed, fork it freely. There is no support queue and no feature requests. If it fits your play, that is a bonus, not a promise.

---

### The Voc family

Tiny World of Warcraft addons that each do one job, stay out of combat, and look native next to Blizzard's UI.

- **VocUI**: my quality of life modules for Forever, in one package (Forever only)
- **VocWarbank**: warband bank cleanup. Rank every item, keep what matters, clear the rest
- **VocGear**: auto-equip bag upgrades out of combat, with or without Pawn
- **VocXP**: XP bar with XP per hour and XP bonuses; reputation at max level
- **VocVendor**: auto sell junk and auto repair at every vendor

More at wow.vocino.com
