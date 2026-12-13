# VocUI

One addon package for World of Warcraft: Forever. It gives you flyout
drawers from macro directives, five best-item consumable macros, and
a rolling XP/hr bar, and hands-free ammo refills on a Hunter, under one settings tree and one slash command.

Built for one player (a Troll Warlock and a Human Hunter, leveling
first). MIT licensed: fork it freely. There is no support queue and no
feature requests; if it fits your play, that is a bonus, not a promise.

| | |
|---|---|
| Client | Forever only (Interface `16001`); not retail |
| Language | Lua 5.1, no deprecated globals |
| Dependencies | None |
| Saved data | `VocUIDB` |
| Entry points | `/vui`, Settings > AddOns > VocUI |

## Contents

- [Install](#install)
- [Use](#use)
- [Modules](#modules)
- [Compatibility](#compatibility)
- [If you are not me](#if-you-are-not-me)
- [The player](#the-player)
- [Charter](#charter)
- [Develop](#develop)
- [License](#license)

## Install

1. Download the latest `VocUI-vX.Y.Z.zip` from
   [releases](https://github.com/vocino/vocui/releases).
2. Unzip it into your Forever client's `Interface/AddOns` folder so the
   path ends in `Interface/AddOns/VocUI/VocUI.toc`.
3. Log in, make sure VocUI is enabled on the AddOns list, then run:

```text
/vui
```

You see Settings > AddOns > VocUI. Flip a toggle and play; it applies
live.

## Use

Run these in chat. `/vocui` works anywhere `/vui` does. A typo prints
help instead of changing anything.

| Command | What it does |
|---|---|
| `/vui` | Open Settings > AddOns > VocUI |
| `/vui config` | Open Settings > AddOns > VocUI |
| `/vui help` | List commands |
| `/vui drawer refresh` | Rebuild every drawer now |
| `/vui drawer survey` | List drawer macros and their buttons |
| `/vui ammo fill` | Buy the best projectiles for quiver or pouch slots |
| `/vui ammo survey` | List what the open vendor sells for the scan |
| `/vui xp` | Show or hide the XP bar |
| `/vui xp lock` | Lock or unlock the bar position |
| `/vui xp pause` | Pause or resume tracking |
| `/vui xp reset` | Restart the session |
| `/vui xp goal 50` | Set a target level or rank (clear drops it) |
| `/vui xp help` | List every xp subcommand |
| `/vui spelunker` | How many Master Spelunker dungeons remain incomplete |

Find each module's master toggle on its section page
(Settings > AddOns > VocUI > Action Bars, > Gear, > Leveling):

| Toggle | Module | Default |
|---|---|---|
| Drawers | Drawer | On |
| Auto Consumables | Consumables | On |
| Vendor Craft Counts | Crafting | On |
| Auto Ammo | Ammo | On |
| XP Bar | Experience | On |
| Fade UI out of combat | Conceal | On |
| Spelunker dungeon marks | Spelunker | On |

## Modules

| Module | What you get |
|---|---|
| Drawer (`modules/drawer/`) | A macro carrying `#vui:drawer` (legacy `#plumber:drawer` still works) pops a secure flyout, one button per `#/command` line: spells, items, mounts, pets, profession spells, plain macros. |
| Ammo (`modules/ammo/`) | Buys the best arrows or bullets at each vendor for quiver or pouch slots, Hunter only; a Fill Ammo button on the vendor window runs the same refill by hand |
| Consumables (`modules/consumables/`) | Six character-specific macros that always use the best available item or spell in your bags: AutoPotion, AutoManaPotion, AutoFood, AutoDrink, AutoBandage, AutoScroll. You press the key; the module keeps the macro text. AutoFood prefers Well Fed food; AutoScroll prefers Stamina. |
| Crafting (`modules/crafting/`) | Marks profession recipes a vendor trip would unlock: rows read [+N] with the shopping list on hover. Vendor stock is learned from merchant visits. |
| Experience (`modules/xp/`) | Rolling XP per hour and time to level on a Blizzard-native bar, with rested and banked quest XP overlays, active bonus lines, and reputation tracking at max level. Click the bar to pin the readout open in a movable native-tooltip panel (x closes it), updating live. |
| Spelunker (`modules/spelunker/`) | Completed Master Spelunker dungeons carry the Legacy Challenges check beside their name in the Looking For Group list, read live from the achievement so a fresh finish marks on the next open. One `Stratholme` row waits for both wings. `/vui spelunker` reports how many remain |
| Conceal (`modules/conceal/`) | Fades pieces of default UI out of combat with no target: player, pet, and target frames, buff and debuff lists, swing timers, cooldown viewers, action bars 1-8 (numbered as in Edit Mode), pet and stance bars, micro menu, bags, experience bar, minimap, objective tracker, and the social button. Each element has its own checkbox and hide-in-combat choice under the master toggle on the Conceal page, plus faded opacity, fade times, and an action target mode. Combat, a target, or hovering brings an element back; Edit Mode is never touched. |

Each new module lands with its row in this table.

## Compatibility

| Fact | Value |
|---|---|
| Client | World of Warcraft: Forever only |
| Interface | `16001` (see [VocUI.toc](VocUI.toc)) |
| Lua | 5.1; headless tests also pass on 5.4 |
| Dependencies | None |
| Integrations | !KalielsTracker, Auctionator, Baganator, Journalator, Syndicator as soft guests, never requirements; live status on the VocUI settings page |
| SavedVariables | `VocUIDB`, state under `VocUIDB.modules.<id>` only |
| Retail | Not designed for, tested on, or constrained by retail |

## If you are not me

You are welcome here, and the MIT license means you can take, use, and
fork the code. Know what you are adopting: defaults tuned to one
person's keybinds, habits, and taste, maintained for an audience of
one. Nothing here onboards a stranger, localizes, or follows a ballot.

## The player

The design target, so you can judge whether a default fits you:

- Forever is the game right now. Leveling comes first, professions
  trained along the way, quests read, routes followed with a guide
  addon in game and a planning site on the second screen.
- Play is deliberate and unhurried. Power matters; collection, guild,
  and the look of the character matter too.
- Attention is scarce. Anything shown during play must earn its glance
  without a manual.

## Charter

The 25 principles, the module contract, and the layout live in the
wiki: [Principles](https://github.com/vocino/vocui/wiki/Principles)
(local copy `wiki/Principles.md`). Style lives in
[Craft](https://github.com/vocino/vocui/wiki/Craft) and
[Coding](https://github.com/vocino/vocui/wiki/Coding); API discipline in
[API-Verification](https://github.com/vocino/vocui/wiki/API-Verification).
This README keeps the player profile and the module list; for
everything else, the wiki is the single source.

## Develop

You add one module at a time, descriptor first. Read
[AGENTS.md](AGENTS.md) before you touch code, then keep all five gates
green:

```sh
lua tests/run.lua
luacheck .
wowlua_ls check . --severity warning
stylua --check core modules tests
bash checks/run-all.sh .
```

Run `bash tools/check-build.sh` before any code work: it tells you
whether the targeted Forever build is still current.

## License

MIT. See [LICENSE](LICENSE).
