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
there, and the hotkeys are rebindable.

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

(That "nothing is collected while a screen is open" rule had stopped working:
the game moved the inventory out of its menu layers and into the HUD itself, so
the check that looks for an open menu no longer saw the one menu it is really
about, and an item dragged out of your bag was hoovered straight back up. It now
asks the inventory widget directly, the way the game's own inventory key does.)

Moving the slider re-sizes everything already on the ground, so turning the
feature off really does hand the items back to vanilla rather than just stopping
new ones from growing.

A kill or a felled tree that drops several things at once used to leave one or
two of them lying there. Two causes, both fixed: an item whose art was still
loading had nothing to collect yet and spent its whole window waiting (the
window now starts when the item is actually ready), and one item hitting a
problem inside the game's own code stopped every item behind it in the queue
from being tried at all (the queue now resumes where it left off instead of
starting over). If you want to watch it work, tick *Show pickup counters* in the
settings menu — the gap between "appeared in range" and "collected" is the whole
story, and the last line counts the times the game's own code cut a pass short.

### Equipment comparison
Hovering a piece of equipment shows you what you have on in that slot, so you
can tell an upgrade from a sidegrade without hovering twice and remembering
numbers. It works anywhere an item tooltip appears — your bag, a chest, the
hotbar — and never changes anything the tooltip already said, so unticking the
box gives you the stock tooltip back exactly.

**Side by side** (the default) puts a second tooltip box to the left of the real
one — the inventory opens against the right edge of the screen, so that is where
the room is; it goes to the right instead when there is no room on the left,
as at a workstation. It holds the equipped item in full: its rarity bullets,
item level, damage, the lot. It is the game's own tooltip, filled with the other item, so there is
nothing it can leave out. That matters most for armour — two robes of the same
kind share one item definition and therefore one set of effects, and what
actually separates them is the rarity roll and the passive effects it brings,
which only exist as those bullet lines.

**Rows in the tooltip** is the shorter alternative: damage, item level and
rarity differences appended to the hovered item's own attribute list, with the
downward arrow the game already uses for a negative effect, plus a line per
passive effect the equipped item is giving you. Fewer pixels, but it has much
less to say about robes and hats, which is why it is no longer the default.

Either way, hovering something you are already wearing adds a plain **You have
this equipped** line instead, since nothing else in the tooltip tells you that.
Rings and trinkets are compared against the first of your two slots that is
filled — the game equips them into numbered sub-slots, and there is no way to
know which of the two you mean to replace.

Two pieces of equipment with the same name are told apart properly — the
comparison is against the item you actually have on, not another one that
happens to share its name, and the box carries the equipped item's rarity in its
title to make that obvious.

If no comparison appears and you think one should, tick *Log each hover* and
open the settings menu: the **Last hover** line says exactly which step stopped
it — the item isn't equipment, nothing is in that slot, you are wearing it
already, or the box was built and placed, in which case it gives the size and
position it went to.

### Split stacks — Ctrl+click
Ctrl+click an item to pick up half the stack, instead of right-clicking and
choosing Split. It is the game's own split — same rounding, and a stack of one
just gets picked up whole — and it works in your bag, in chests and at
workstations. Shift (move this stack) and Ctrl+Shift (move every stack) keep
their existing meanings, and right-click's menu is untouched.

### Hot deposit — `.`
One keypress runs the chest UI's **Store Similar** rule against every chest you
own within range without opening any of them. It works with your bag open,
which is usually when you want it; it holds off for anything you might be
typing into, such as the box for renaming a chest, and for the pause menu,
workstations and the map.

(Getting it to work with the bag open took more than lifting the rule. While a
game screen owns input the key never reaches the player controller at all, so
every hotkey here went quiet — nothing to do with this mod's own rules. The mod
now reads the key from the game's widgets instead, and passes it straight on, so
nothing else loses the keypress. Auto-run works in your bag for the same
reason.) A chest only accepts item types it
already holds, so a base whose chests are each sorted by hand stays sorted. Your
hotbar is left alone unless you ask for it to be included.

The range slider runs to 200 m and defaults to 20, which is enough for a whole
base; past that, set `WitchspireQoL.HotDeposit.RangeMeters` at the console.

When a press stores nothing it now says why — the chests in range are full, or
what you are carrying is in your hotbar and the hotbar is being skipped, or
there is genuinely nothing those chests want. A chest holding an item the game
can no longer resolve is skipped and counted rather than taking the whole press
down with it, which is what used to make a press fail silently.

Presses that filled some chests and quietly stopped are fixed too. A press now
works through the chests one per tick — a dozen chests takes a dozen frames, so
you won't notice — which means a chest that trips over something in the game's
own transfer code costs that one chest instead of every chest behind it and the
report at the end. If one does, the message says how many.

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
- **Edited:** five of the game's own script files —
  `Gameplay/Items/ItemPickup.as`, `UserInterface/TooltipAnchor.as`,
  `UserInterface/Crafting/Inventory/InventoryWidget.as`,
  `UserInterface/HUD/HUDWidget.as` and
  `UserInterface/Crafting/Workstations/WorkstationWidget.as` — each gaining a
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
