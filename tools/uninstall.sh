#!/usr/bin/env bash
# Removes all mods under Script/Mods and reverts the hooks this repo applies to
# the game's own scripts, restoring a fully vanilla Script folder.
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

echo "Hooks in the game's own scripts:"
python3 "$SCRIPT_DIR/tools/patch_game_scripts.py" "$SCRIPT_ROOT" --revert

if [ -d "$TARGET" ]; then
    rm -rf "$TARGET"
    echo "Removed: $TARGET"
else
    echo "Nothing installed at: $TARGET"
fi
