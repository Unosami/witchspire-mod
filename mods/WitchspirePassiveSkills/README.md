# Witchspire Passive Skill Effects

In the base game your player skills are only gates — they unlock Luminaries and
do nothing on their own. This gives all fifteen a passive effect that grows
with the skill's level, stacking with (never replacing) the bonuses you already
have from Luminaries and gear.

Tested against Witchspire Steam build `27477299` (engine `Hercules-CL-33710`).

This used to ship as part of **Witchspire Quality of Life**. It is its own mod
now; the two are independent and can both be installed.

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
removes this mod's files and restores every game file it touched from the
backups it made during install. Another Witchspire mod installed alongside it is
left alone.

If anything ever looks wrong and you just want the game back exactly as Steam
shipped it: **Steam → right-click Witchspire → Properties → Installed Files →
Verify integrity of game files**. That always works, mod or no mod.

---

## The effects

| Skill | Effect |
| --- | --- |
| Wands | +1% wand damage per level |
| Spellblades | +1% spellblade damage per level |
| Staffs | +1% staff damage per level |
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
| Bonding | +0.10 percentage points of spirit lingering chance per level, added on top of any incense rather than multiplied by it |

Hovering a skill in either character menu explains what it currently gives you,
in real numbers. The attribute rows beside them gain a "which skill is feeding
this" tooltip, and an item's tooltip shows when a skill is bolstering it.

Press **F2** in game for the mod's settings: the effects and the tooltips can
each be switched off, there is a read-out of what your own skills are currently
giving you, and the key itself is rebindable.

---

## Things worth knowing

**Settings reset when you quit.** The game gives scripts no way to save them, so
the menu starts from its defaults every launch. Two ways around it: every
setting is also a console variable (`WitchspireSkills.Tooltips 0`), or edit the
defaults in `Script/Mods/WitchspirePassiveSkills/Settings/SkillSettings.as` and
re-run the installer.

**Multiplayer: the host needs the mod.** Skill effects are applied by the
server, so a client-only install does very little. Everyone having it installed
is fine.

**Game updates can break it.** Most of the mod is gameplay effects on attributes
the game already has and needs no hooks at all, but the tooltips and a few
effects with no attribute behind them work by adding a line or two inside the
game's own script files, matched against the exact surrounding text. When a
patch moves that text the installer refuses to apply that hook and says which
file, rather than guessing — so a game update may mean waiting for an update
here. Nothing is damaged in the meantime, and Verify Integrity always gets you
back to vanilla.

**Other mods that edit the same game scripts.** Almost all Witchspire mods are
pure drop-in `.as` files and won't interact with this at all. Witchspire Quality
of Life edits game scripts too, but a different set of files, so the two can be
installed in either order. If you do run some other mod that edits the same files
this one does, whichever installer runs second restores that file to vanilla
before applying its own hooks, dropping the other's. Verify integrity and
reinstall both if something goes missing.

---

## What it actually changes

No DLLs, no injection, no edited `.pak` files, and Witchspire ships with no
anti-cheat. The game recompiles its AngelScript sources from `Hercules/Script`
on every launch, even in the Shipping build, which is the whole mechanism:

- **Added:** this mod's `.as` files, in
  `Hercules/Script/Mods/WitchspirePassiveSkills/`.
- **Edited:** 12 of the game's own script files, each gaining a line or two
  wrapped in `// WITCHSPIRE-MOD BEGIN` / `END` markers that do nothing but call
  into the files above. AngelScript can't override or monkey-patch an existing
  class and the interesting members are `protected`, so the skill tooltips and
  the effects with no attribute behind them have no other way in.
- **Backed up:** the pristine original of every edited file, to
  `Hercules/WitchspireModBackups/`, which is deliberately outside
  `Hercules/Script` so the engine doesn't try to compile it.

## Building on it

The hooks live in [`tools/hooks.json`](tools/hooks.json), each entry carrying the
game file, the exact anchor text, its replacement, and why it exists. Both
installers read that one file — `tools/install.ps1` for Windows and
`tools/patch_game_scripts.py` for Linux — so they can't drift apart. Adding a
hook means editing the JSON and nothing else.

What each skill does, and the numbers behind it, is in
`Script/Mods/WitchspirePassiveSkills/PassiveSkillEffects.as`; the gameplay
effects it applies are in `PassiveSkillGameplayEffects.as`, and the subsystem
that keeps them in step with your levels is in `PassiveSkillsSubsystem.as`.

## Licence

MIT — see [LICENSE](LICENSE). The backups directory holds copies of Witchspire's
own source files, which belong to its developers and are not redistributed here.
