# Witchspire Quality of Life

A pack of quality-of-life mods for **Witchspire**, all controlled from one
in-game settings menu. Every feature can be switched off individually, so you
can install the lot and keep only what you want.

Tested against Witchspire Steam build `27477299` (engine `Hercules-CL-33710`).

Looking for the passive skill effects that used to be in here? They are their
own mod now: **Witchspire Passive Skill Effects**. The two are independent — run
either, or both.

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

## What's in it

Press **F1** in game to open the settings menu. Everything below is toggleable
there, and the three hotkeys are rebindable.

### Pickup range
A slider for how far loose items are collected from, because picking up two
dozen logs one at a time after felling a few trees is tedious. Vanilla collects
from about 2.5 m; the slider adds up to 15 m on top, and defaults to +3 m.
Set it to 0, or untick the box, for vanilla behaviour.

Items that appear *already* inside the range — the logs that land at your feet —
are collected where they lie, rather than waiting for you to walk out of range
and back in. (That wait is how the base game behaves: collection happens when
item and player start overlapping, and something that spawns already overlapping
never starts.) Items you drop from your inventory are left where they fall,
because anything the game drops for you comes from a screen that's open at the
time, and nothing is collected while one is. Items the world save puts back when
you reload are left alone too, so a pile you parked on purpose survives. If you
would rather have the plain behaviour back, untick *Collect items that appear
already in range*.

Moving the slider re-sizes everything already on the ground, so turning the
feature off really does hand the items back to vanilla rather than just stopping
new ones from growing.

### Hot deposit — `.`
One keypress runs the chest UI's **Store Similar** rule against every chest you
own within range without opening any of them. A chest only accepts item types it
already holds, so a base whose chests are each sorted by hand stays sorted. Your
hotbar is left alone unless you ask for it to be included.

The range slider runs to 200 m and defaults to 20, which is enough for a whole
base; past that, set `WitchspireQoL.HotDeposit.RangeMeters` at the console.

When a press stores nothing it now says why — the chests in range are full, or
what you are carrying is in your hotbar and the hotbar is being skipped, or
there is genuinely nothing those chests want. A chest holding an item the game
can no longer resolve is skipped and counted rather than taking the whole press
down with it, which is what used to make a press fail silently.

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

---

## Things worth knowing

**Settings reset when you quit.** The game gives scripts no way to save them, so
the menu starts from its defaults every launch. Two ways around it: every
setting is also a console variable (`WitchspireQoL.PickupRange.BonusMeters 8`),
or edit the defaults in
`Script/Mods/WitchspireQoL/Settings/QoLSettings.as` and re-run the installer.

**Multiplayer: the host needs the mod.** The overlap that collects an item is
handled by the server, so a client-only install does very little. Everyone
having it installed is fine.

**Game updates can break it.** Some features work by adding a line or two inside
the game's own script files, matched against the exact surrounding text. When a
patch moves that text the installer refuses to apply that hook and says which
file, rather than guessing — so a game update may mean waiting for an update
here. Nothing is damaged in the meantime; the other features still install, and
Verify Integrity always gets you back to vanilla.

**Other mods that edit the same game scripts.** Almost all Witchspire mods are
pure drop-in `.as` files and won't interact with this at all. Witchspire Passive
Skill Effects edits game scripts too, but a different set of files, so the two
can be installed in either order. If you do run some other mod that edits the
same files this one does, whichever installer runs second restores that file to
vanilla before applying its own hooks, dropping the other's. Verify integrity and
reinstall both if something goes missing.

---

## What it actually changes

No DLLs, no injection, no edited `.pak` files, and Witchspire ships with no
anti-cheat. The game recompiles its AngelScript sources from
`Hercules/Script` on every launch, even in the Shipping build, which is the
whole mechanism:

- **Added:** this mod's `.as` files, in `Hercules/Script/Mods/WitchspireQoL/`.
- **Edited:** two of the game's own script files — `Gameplay/Items/ItemPickup.as`
  and `UserInterface/Crafting/Workstations/WorkstationWidget.as` — each gaining a
  line or two wrapped in `// WITCHSPIRE-MOD BEGIN` / `END` markers that do
  nothing but call into the files above. AngelScript can't override or
  monkey-patch an existing class and the interesting members are `protected`, so
  the crafting UI has no other way in.
- **Backed up:** the pristine original of every edited file, to
  `Hercules/WitchspireModBackups/`, which is deliberately outside
  `Hercules/Script` so the engine doesn't try to compile it.

## Building on it

The hooks live in [`tools/hooks.json`](tools/hooks.json), keyed by feature, each
entry carrying the game file, the exact anchor text, its replacement, and why it
exists. Both installers read that one file — `tools/install.ps1` for Windows and
`tools/patch_game_scripts.py` for Linux — so they can't drift apart. Adding a
hook means editing the JSON and nothing else.

Adding a setting means a `FConsoleVariable` in
`Script/Mods/WitchspireQoL/Settings/QoLSettings.as` and a control for it in
`QoLSettingsWindow.as`. Adding a hotkey means a string variable plus an action
id in `QoLKeys.as`; the menu then draws a rebind row for it on its own.

## Licence

MIT — see [LICENSE](LICENSE). The backups directory holds copies of Witchspire's
own source files, which belong to its developers and are not redistributed here.
