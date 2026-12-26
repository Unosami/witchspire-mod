#!/usr/bin/env bash
# Installs all mods under Script/Mods by copying them into the game's live
# Script folder, which Witchspire recompiles from source on every launch
# (even in Shipping builds).
#
# Some features also need small hooks inside the game's own scripts, which
# tools/patch_game_scripts.py applies in place (keeping a backup of each
# original). Re-running this script is safe.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_GAME_PATH="/home/unosami/.steam/debian-installation/steamapps/common/Witchspire"
GAME_PATH="${1:-$DEFAULT_GAME_PATH}"
SCRIPT_ROOT="$GAME_PATH/Hercules/Script"
TARGET="$SCRIPT_ROOT/Mods"

if [ ! -d "$SCRIPT_ROOT" ]; then
    echo "Could not find Hercules/Script under: $GAME_PATH" >&2
    echo "Usage: $0 [path-to-Witchspire-install]" >&2
    exit 1
fi

mkdir -p "$TARGET"
cp -r "$SCRIPT_DIR/Script/Mods/." "$TARGET/"
echo "Installed mods to: $TARGET"

echo "Hooks in the game's own scripts:"
python3 "$SCRIPT_DIR/tools/patch_game_scripts.py" "$SCRIPT_ROOT"

echo "Launch the game normally through Steam."
echo "To remove them, run tools/uninstall.sh"
