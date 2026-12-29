# Witchspire mods

Two mods for **Witchspire**, built the same way and distributed separately:

| Mod | What it does |
| --- | --- |
| [**Witchspire Quality of Life**](mods/WitchspireQoL/README.md) | Pickup range, equipment comparison on hover, hot deposit to nearby chests, auto-run, and crafting-quantity shortcuts. Settings menu on **F1**. |
| [**Witchspire Passive Skill Effects**](mods/WitchspirePassiveSkills/README.md) | Gives all fifteen player skills a passive effect that grows with the skill's level, plus tooltips explaining what each one is giving you. Settings menu on **F2**. |

They share no files and no names, hook disjoint sets of the game's own scripts,
and install into separate folders, so either can be installed alone and both can
be installed together in any order. Each mod's own README is the one to hand a
player.

Tested against Witchspire Steam build `27477299` (engine `Hercules-CL-33710`).

---

## Layout

```
mods/<Mod>/Script/Mods/<Mod>/   the .as files, laid out as they install
mods/<Mod>/tools/hooks.json     that mod's identity and its hooks into game scripts
mods/<Mod>/README.md            what ships with the download
tools/                          the installers, one copy, shared by both mods
dist/                           built release zips (not in git)
```

The installer scripts live in `tools/` in one copy each rather than once per mod.
That is deliberate: the Linux and Windows installers read the same `hooks.json`
so they cannot disagree about what a mod does, and both mods read the same
installers so they cannot disagree about how a mod installs. `tools/package.sh`
copies them into each release kit, which is how a download ends up with
`tools/install.sh` sitting next to its own `hooks.json`.

## Working on it

Install straight from the checkout, naming the mod:

```sh
./tools/install.sh WitchspireQoL                      # default Steam path
./tools/install.sh WitchspireQoL /path/to/Witchspire
./tools/uninstall.sh WitchspireQoL
```

Build the downloads:

```sh
./tools/package.sh                 # both, into dist/
./tools/package.sh WitchspireQoL   # just one
```

A mod's version lives in its `tools/hooks.json`, under `mod.version`, and names
the zip.

## How it works at all

Witchspire recompiles its AngelScript sources from `Hercules/Script` on every
launch, even in the Shipping build, so a mod is source files dropped into that
tree — no DLLs, no injection, no edited `.pak` files, and the game ships with no
anti-cheat.

Most of a mod can live in new files. The rest needs a line or two inside the
game's own classes, because AngelScript cannot override or monkey-patch an
existing class and the interesting members are `protected`. Those lines are the
hooks in `hooks.json`: each is matched against the exact surrounding text of the
pristine file, which must appear exactly once, so a game update that moves the
anchor fails the install loudly instead of silently dropping a feature. Every
file touched is backed up to `Hercules/WitchspireModBackups/` first, and
uninstalling restores it from there.

## Licence

MIT — see [LICENSE](LICENSE). The backups a mod makes hold copies of
Witchspire's own source files, which belong to its developers and are not
redistributed here.
