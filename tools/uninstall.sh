#!/usr/bin/env bash
# Removes all mods under Script/Mods, restoring a fully vanilla Script folder.
set -euo pipefail

DEFAULT_GAME_PATH="/home/unosami/.steam/debian-installation/steamapps/common/Witchspire"
GAME_PATH="${1:-$DEFAULT_GAME_PATH}"
TARGET="$GAME_PATH/Hercules/Script/Mods"

if [ ! -d "$TARGET" ]; then
    echo "Nothing installed at: $TARGET"
    exit 0
fi

rm -rf "$TARGET"

echo "Removed: $TARGET"
