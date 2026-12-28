#!/usr/bin/env bash
# Installs one of this repo's mods into the game by copying its .as files into
# the game's live Script folder, which Witchspire recompiles from source on
# every launch (even in Shipping builds).
#
# Some features also need small hooks inside the game's own scripts, which
# tools/patch_game_scripts.py applies in place, keeping a backup of each
# original. Re-running this script is safe.
#
# Two ways to run it, and it works out which from where it is sitting:
#
#   From a release download, where it sits next to the mod it installs:
#       ./tools/install.sh [path-to-Witchspire-install]
#
#   From the repo, where it is shared by every mod under mods/:
#       ./tools/install.sh WitchspireQoL [path-to-Witchspire-install]
#
# The path is only needed if the Steam install can't be found automatically.
# Each mod installs into its own folder under Hercules/Script/Mods and patches
# only the game files listed in its own tools/hooks.json, so installing more
# than one is safe in any order.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"

# In the repo the first argument names the mod and the game path follows it; in
# a release kit there is no mod to name. Dropping the name in the first case
# leaves the game path as $1 in both.
resolve_mod "$@"
[ -f "$HERE/hooks.json" ] || shift
resolve_game_path "${1:-}"

SOURCE="$MOD_DIR/Script/Mods/$MOD_ID"
TARGET="$SCRIPT_ROOT/Mods/$MOD_ID"

if [ ! -d "$SOURCE" ]; then
    echo "Could not find the mod's scripts at: $SOURCE" >&2
    echo "Extract the whole download and run the script from inside it." >&2
    exit 1
fi

clean_legacy_install "$SCRIPT_ROOT"

echo "Installing $MOD_NAME"

# Replaced rather than merged, so a file dropped from a later version of the mod
# doesn't linger in the game install and get compiled.
rm -rf "$TARGET"
mkdir -p "$TARGET"
cp -r "$SOURCE/." "$TARGET/"
echo "Installed scripts to: $TARGET"

echo "Hooks in the game's own scripts:"
python3 "$HERE/patch_game_scripts.py" "$SCRIPT_ROOT" --hooks "$HOOKS"

echo "Launch the game normally through Steam. Press $MOD_MENU_KEY in game for this mod's settings."
echo "To remove it again, run the uninstall script next to this one."
