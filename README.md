# Witchspire Quality of Life

A pack of quality-of-life and progression mods for **Witchspire**, all controlled
from one in-game settings menu. Every feature can be switched off individually,
so you can install the lot and keep only what you want.

Tested against Witchspire Steam build `26560910` (engine `Hercules-CL-32175`).

---

## Install

**Windows**

1. Download and extract the release zip anywhere (Downloads is fine).
2. Double-click **`Install.bat`**.
3. Launch Witchspire normally through Steam.

That's it. The installer finds your Witchspire folder through Steam by itself,
including libraries on other drives. If it can't, it will tell you how to point
it at the folder yourself.

Want to see what it would do before it does it? Open PowerShell in the extracted
folder and run `.\tools\install.ps1 -DryRun`.

**Linux / Steam Deck (Proton)**

```sh
./tools/install.sh                      # uses the default Steam path
./tools/install.sh /path/to/Witchspire  # or point it somewhere else
```

Needs Python 3, which every mainstream distro and SteamOS already has.

## Uninstall

Double-click **`Uninstall.bat`** (or run `./tools/uninstall.sh` on Linux). That
removes the mod files and restores every game file it touched from the backups
it made during install.

If anything ever looks wrong and you just want the game back exactly as Steam
shipped it: **Steam → right-click Witchspire → Properties → Installed Files →
Verify integrity of game files**. That always works, mod or no mod.

---

## What's in it

Press **F1** in game to open the settings menu. Everything below is toggleable
there, and the three hotkeys are rebindable.

### Pickup range
A slider for how far loose items are collected from, because picking up two
dozen logs one at a time after felling a few trees is tedious. Vanilla collects
from about 2.5 m; the slider adds up to 15 m on top, and defaults to +3 m.
Set it to 0, or untick the box, for vanilla behaviour.

### Hot deposit — `.`
One keypress runs the chest UI's **Store Similar** rule against every chest you
own within range (20 m by default) without opening any of them. A chest only
accepts item types it already holds, so a base whose chests are each sorted by
hand stays sorted. Your hotbar is left alone unless you ask for it to be
included.

### Auto-run — `H`
Toggles auto-move-forward. Press again, or tap `A`/`S`/`D`, to cancel. Hold
Shift while running to sprint, exactly as if you were holding `W` yourself.

### Crafting quantity
Quality-of-life for the amount box at workstations:

- **Shift** + the `+`/`-` buttons steps by 10
- **Ctrl** + the `+`/`-` buttons doubles or halves
- A **Min** button next to Max, which sets the amount to 1
- Hint text appears beside each button while a modifier is held, so you can see
  what it will do

### Passive skill effects
In the base game your player skills are only gates — they unlock Luminaries and
do nothing on their own. This gives all fourteen a passive effect that grows
with the skill's level, stacking with (never replacing) the bonuses you already
have from Luminaries and gear.

| Skill | Effect |
| --- | --- |
| Wands | +1% wand damage per level |
| Spellblades | +1% spellblade damage per level |
| Logging | +1% damage to logging resources per level, and the same to a sickle used as a weapon |
| Mining | +1% damage to mining resources per level, and the same to a pickaxe used as a weapon |
| Farming | A chance of extra produce when harvesting a plant. A new chance every 10 levels, each climbing 5% per level |
| Building | A chance to place a building piece without paying for it, +1% per level |
| Crafting | +1% crafting speed per level |
| Cooking | +1% cooking speed per level |
| Alchemy | +1% alchemy speed per level |
| Witchcraft | +1% crafting speed at the Witchcraft Circle per level |
| Endurance | +1% sprint speed per level |
| Vitality | +1% maximum health per level |
| Broom | +1% broom speed and boost power per level |
| Bonding | Added spirit lingering chance, scaled so that the skill at its cap, every Spirit Charmer unlock and the strongest incense together reach certainty — and nothing short of all three does |

Hovering a skill in either character menu explains what it currently gives you,
in real numbers. The attribute rows beside them gain a "which skill is feeding
this" tooltip, and an item's tooltip shows when a skill is bolstering it.

---

## Things worth knowing

**Settings reset when you quit.** The game gives scripts no way to save them, so
the menu starts from its defaults every launch. Two ways around it: every
setting is also a console variable (`WitchspireMod.PickupRange.BonusMeters 8`),
or edit the defaults in `Script/Mods/Settings/ModSettingsState.as` and re-run the
installer.

**Multiplayer: the host needs the mod.** Skill effects are applied by the
server, and the overlap that collects an item is handled there too, so a
client-only install does very little. Everyone having it installed is fine.

**Game updates can break it.** Some features work by adding a line or two inside
the game's own script files, matched against the exact surrounding text. When a
patch moves that text the installer refuses to apply that hook and says which
file, rather than guessing — so a game update may mean waiting for an update
here. Nothing is damaged in the meantime; the other features still install, and
Verify Integrity always gets you back to vanilla.

**Other mods that edit the same game scripts.** Almost all Witchspire mods are
pure drop-in `.as` files and won't interact with this at all. If you do run
another mod that edits the game's own scripts, whichever installer runs second
restores that file to vanilla before applying its own hooks, dropping the
other's. Verify integrity and reinstall both if something goes missing.

---

## What it actually changes

No DLLs, no injection, no edited `.pak` files, and Witchspire ships with no
anti-cheat. The game recompiles its AngelScript sources from
`Hercules/Script` on every launch, even in the Shipping build, which is the
whole mechanism:

- **Added:** this pack's `.as` files, in `Hercules/Script/Mods/`.
- **Edited:** 14 of the game's own script files, each gaining a line or two
  wrapped in `// WITCHSPIRE-MOD BEGIN` / `END` markers that do nothing but call
  into the files above. AngelScript can't override or monkey-patch an existing
  class and the interesting members are `protected`, so features like the
  crafting UI and the skill tooltips have no other way in.
- **Backed up:** the pristine original of every edited file, to
  `Hercules/WitchspireModBackups/`, which is deliberately outside
  `Hercules/Script` so the engine doesn't try to compile it.

## Building on it

The hooks live in [`tools/hooks.json`](tools/hooks.json), keyed by mod, each
entry carrying the game file, the exact anchor text, its replacement, and why it
exists. Both installers read that one file —
[`tools/install.ps1`](tools/install.ps1) for Windows and
[`tools/patch_game_scripts.py`](tools/patch_game_scripts.py) for Linux — so they
can't drift apart. Adding a hook means editing the JSON and nothing else.

Adding a setting means a `FConsoleVariable` in
`Script/Mods/Settings/ModSettingsState.as` and a control for it in
`ModSettingsWindow.as`. Adding a hotkey means a string variable plus an action
id in `ModKeybinds.as`; the menu then draws a rebind row for it on its own.

## Licence

MIT — see [LICENSE](LICENSE). The backups directory holds copies of Witchspire's
own source files, which belong to its developers and are not redistributed here.
