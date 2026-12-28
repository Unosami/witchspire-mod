#!/usr/bin/env bash
# Removes one of this repo's mods: deletes its folder under Hercules/Script/Mods
# and reverts the hooks it applied to the game's own scripts, restoring each of
# those files from the backup made during install.
#
# Takes the same two forms as install.sh:
#
#   From a release download:   ./tools/uninstall.sh [path-to-Witchspire-install]
#   From the repo:             ./tools/uninstall.sh WitchspireQoL [path]
#
# Only ever touches this mod's own files, so uninstalling one mod leaves any
# other installed alongside it working.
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

TARGET="$SCRIPT_ROOT/Mods/$MOD_ID"

clean_legacy_install "$SCRIPT_ROOT"

echo "Removing $MOD_NAME"

echo "Hooks in the game's own scripts:"
python3 "$HERE/patch_game_scripts.py" "$SCRIPT_ROOT" --hooks "$HOOKS" --revert

if [ -d "$TARGET" ]; then
    rm -rf "$TARGET"
    echo "Removed: $TARGET"
else
    echo "Nothing installed at: $TARGET"
fi

# Leave no empty Mods folder behind once the last mod is gone.
rmdir "$SCRIPT_ROOT/Mods" 2>/dev/null || true
