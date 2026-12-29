#!/usr/bin/env bash
# Builds the release zip for each mod under mods/.
#
#   ./tools/package.sh                 # every mod
#   ./tools/package.sh WitchspireQoL   # just one
#
# A zip is a self-contained kit: the mod's scripts, its hooks.json, a copy of
# the installer scripts from this folder, and the Install/Uninstall launchers.
# The installers live here in one copy rather than once per mod so the Linux and
# Windows halves - and the two mods - cannot drift apart; this is what puts them
# in a kit, where install.sh finds hooks.json next to itself and needs no mod
# name. Nothing else in the repo ships: design notes and the like stay here.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/dist"

INSTALLER_FILES=(install.sh uninstall.sh lib.sh install.ps1 patch_game_scripts.py)

package_one() {
    local mod_dir="$1"
    local hooks="$mod_dir/tools/hooks.json"

    if [ ! -f "$hooks" ]; then
        echo "No tools/hooks.json in $mod_dir - not a mod kit." >&2
        return 1
    fi

    # One interpreter for all three fields rather than three, read in a fixed
    # order so the tab-separated line can be split positionally.
    local id name version
    IFS="$(printf '\t')" read -r id name version <<EOF
$(python3 -c 'import json,sys
mod = json.load(open(sys.argv[1]))["mod"]
print("\t".join(mod[k] for k in ("id", "name", "version")))' "$hooks")
EOF

    # One folder inside the zip, named like the download, so extracting it
    # anywhere leaves a tidy, self-contained kit.
    local kit stage zip
    kit="$id-v$version"
    stage="$(mktemp -d)"
    zip="$OUT/$kit.zip"

    mkdir -p "$stage/$kit/tools"
    cp -r "$mod_dir/Script" "$stage/$kit/"
    cp "$hooks" "$stage/$kit/tools/"
    for f in "${INSTALLER_FILES[@]}"; do
        cp "$ROOT/tools/$f" "$stage/$kit/tools/$f"
    done
    cp "$mod_dir/Install.bat" "$mod_dir/Uninstall.bat" "$mod_dir/README.md" "$stage/$kit/"
    cp "$ROOT/LICENSE" "$stage/$kit/"

    mkdir -p "$OUT"
    rm -f "$zip"
    ( cd "$stage" && zip -qr "$zip" "$kit" )
    rm -rf "$stage"

    echo "$name v$version -> ${zip#"$ROOT"/}"
}

if [ $# -gt 0 ]; then
    for mod in "$@"; do
        package_one "$ROOT/mods/$mod"
    done
else
    for mod_dir in "$ROOT"/mods/*/; do
        package_one "${mod_dir%/}"
    done
fi
