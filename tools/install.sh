#!/usr/bin/env bash
# Installs all mods under Script/Mods by copying them into the game's live
# Script folder, which Witchspire recompiles from source on every launch
# (even in Shipping builds).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_GAME_PATH="/home/unosami/.steam/debian-installation/steamapps/common/Witchspire"
GAME_PATH="${1:-$DEFAULT_GAME_PATH}"
TARGET="$GAME_PATH/Hercules/Script/Mods"

if [ ! -d "$GAME_PATH/Hercules/Script" ]; then
    echo "Could not find Hercules/Script under: $GAME_PATH" >&2
    echo "Usage: $0 [path-to-Witchspire-install]" >&2
    exit 1
fi

mkdir -p "$TARGET"
cp -r "$SCRIPT_DIR/Script/Mods/." "$TARGET/"

echo "Installed mods to: $TARGET"
echo "Launch the game normally through Steam."
echo "To remove them, run tools/uninstall.sh"
