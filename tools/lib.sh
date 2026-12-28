# Shared by tools/install.sh and tools/uninstall.sh: working out which mod is
# being acted on, and where Witchspire is.
#
# Sourced, not run. Both scripts ship in every release kit alongside this file.

# Sets MOD_DIR, HOOKS, MOD_ID, MOD_NAME, MOD_MENU_KEY from the first argument,
# or from the script's own surroundings when it is sitting in a release kit.
# The caller shifts that first argument off afterwards in the repo case, so that
# what is left reads the same way in both.
#
# Two layouts to tell apart:
#   - A release kit, where tools/ holds one mod's hooks.json and the mod is the
#     folder around it, so there is nothing to ask.
#   - This repo, where one copy of these scripts is shared by every mod under
#     mods/, so the mod has to be named.
resolve_mod() {
    if [ -f "$HERE/hooks.json" ]; then
        MOD_DIR="$ROOT"
    else
        if [ $# -lt 1 ]; then
            echo "Usage: $0 <mod-name> [path-to-Witchspire-install]" >&2
            echo "Mods in this repo:" >&2
            for d in "$ROOT"/mods/*/; do echo "  $(basename "$d")" >&2; done
            exit 1
        fi
        MOD_DIR="$ROOT/mods/$1"
        if [ ! -f "$MOD_DIR/tools/hooks.json" ]; then
            echo "No mod at: $MOD_DIR" >&2
            exit 1
        fi
    fi

    HOOKS="$MOD_DIR/tools/hooks.json"
    MOD_ID="$(mod_field id)"
    MOD_NAME="$(mod_field name)"
    MOD_MENU_KEY="$(mod_field menuKey)"
}

# One field out of hooks.json's "mod" block. Python rather than grep because
# Python 3 is already required by the patcher this sits next to.
mod_field() {
    python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["mod"][sys.argv[2]])' "$HOOKS" "$1"
}

# True when a directory is a Witchspire install - the folder containing
# Hercules, not the Steam library above it, which is the easy mistake to make.
is_game_path() {
    [ -d "$1/Hercules/Script" ]
}

# Echoes the Witchspire install path, or nothing.
#
# Steam records every extra library folder in steamapps/libraryfolders.vdf, so a
# game on a second drive is still found. Proton installs live in the ordinary
# common/ folder like a native game, which is why there is nothing here about
# compatdata.
find_game_path() {
    local steam_root library
    for steam_root in \
        "$HOME/.steam/steam" \
        "$HOME/.steam/root" \
        "$HOME/.steam/debian-installation" \
        "$HOME/.local/share/Steam" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
    do
        [ -d "$steam_root/steamapps" ] || continue

        if is_game_path "$steam_root/steamapps/common/Witchspire"; then
            echo "$steam_root/steamapps/common/Witchspire"
            return
        fi

        # Lines look like:    "path"    "/mnt/games/SteamLibrary"
        [ -f "$steam_root/steamapps/libraryfolders.vdf" ] || continue
        while IFS= read -r library; do
            if is_game_path "$library/steamapps/common/Witchspire"; then
                echo "$library/steamapps/common/Witchspire"
                return
            fi
        done < <(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' \
                     "$steam_root/steamapps/libraryfolders.vdf")
    done
}

# Sets GAME_PATH and SCRIPT_ROOT from an explicit path, or by looking for one.
resolve_game_path() {
    GAME_PATH="${1:-}"

    if [ -z "$GAME_PATH" ]; then
        GAME_PATH="$(find_game_path)"
        if [ -n "$GAME_PATH" ]; then
            echo "Found Witchspire at: $GAME_PATH"
        fi
    fi

    if [ -z "$GAME_PATH" ]; then
        echo "Could not find a Witchspire install automatically." >&2
        echo "Pass the folder that contains 'Hercules', for example:" >&2
        echo "  $0 ~/.steam/steam/steamapps/common/Witchspire" >&2
        exit 1
    fi

    if ! is_game_path "$GAME_PATH"; then
        echo "Could not find Hercules/Script under: $GAME_PATH" >&2
        echo "That should be the Witchspire folder itself, not the Steam library folder." >&2
        exit 1
    fi

    SCRIPT_ROOT="$GAME_PATH/Hercules/Script"
}

# The folder names the one-mod v1.0 release installed directly under
# Hercules/Script/Mods. Everything since installs into a folder named after the
# mod instead, so these are unambiguous: nothing else puts them there.
LEGACY_MOD_DIRS="AutoRun CraftingQuantity HotDeposit PassiveSkills PickupRange Settings"

# Clears out a v1.0 install if one is still in the game, because the two cannot
# share a script tree.
#
# The game compiles every .as file under Hercules/Script at launch, and v1.0
# declares the same classes and namespaces this does - UPickupRangeSubsystem,
# namespace PassiveSkills and eleven more. Two definitions of one name is a
# compile error, and an Angelscript compile error stops the game at a dialog on
# startup, with no mod loaded and nothing to say which mod caused it. Installing
# on top of v1.0 without this is simply broken.
#
# Both halves have to go. The folders are the obvious half; the other is the
# hooks v1.0 left in 14 of the game's own script files, which call script
# functions that go away with those folders - a leftover hook is a compile error
# in its own right. --revert-all restores every file the backup directory knows
# about, which is the only record of what v1.0 touched.
clean_legacy_install() {
    local script_root="$1"
    local mods_root="$script_root/Mods"
    local found=""

    for name in $LEGACY_MOD_DIRS; do
        [ -d "$mods_root/$name" ] && found="$found $name"
    done

    [ -n "$found" ] || return 0

    echo "Found an older Witchspire Quality of Life v1.0 install, which cannot be"
    echo "installed alongside this one - both declare the same script classes, and"
    echo "the game refuses to compile either. Clearing it out first:"

    python3 "$HERE/patch_game_scripts.py" "$script_root" --revert-all

    for name in $found; do
        rm -rf "$mods_root/$name"
        echo "  removed: Mods/$name"
    done

    echo "  if you also have Witchspire Passive Skill Effects installed, re-run its"
    echo "  installer afterwards - its hooks were restored along with v1.0's."
}
