#!/usr/bin/env python3
"""Applies this repo's hooks to Witchspire's own Angelscript sources.

Most of a mod can live as new files under Script/Mods, but a few features have
to hook code inside a game class - Angelscript has no way to override or
monkey-patch an existing class, and the members involved are `protected`. The
game recompiles Hercules/Script from source on every launch, so editing those
sources in place is a supported-by-accident but reliable mod mechanism.

Each hook is a marked, self-describing hunk that delegates straight into a file
under Script/Mods, so the footprint in game code stays small and obvious. The
pristine original is kept alongside as <name>.witchspire-mod.bak; --revert puts
it back. Re-running is safe: an already-patched file is left alone.

Verifying a game update hasn't moved the anchors is the point of the exact
string matching below - a changed anchor fails loudly instead of silently
skipping a hook.
"""

import argparse
import pathlib
import sys

MARKER = "WITCHSPIRE-MOD"
BACKUP_DIR_NAME = "WitchspireModBackups"

# path relative to Hercules/Script -> list of (anchor, replacement) pairs.
# Every anchor must appear exactly once in the pristine file.
# path relative to Hercules/Script -> list of (anchor, replacement) pairs.
# Every anchor must appear exactly once in the pristine file.
PATCHES = {
    "UserInterface/Crafting/Workstations/WorkstationWidget.as": [
        # 1. The widgets this mod adds to the quantity row.
        (
            "    private UWidget PrePopulateFocusedWidget;\n",
            "    private UWidget PrePopulateFocusedWidget;\n"
            "\n"
            "    // WITCHSPIRE-MOD BEGIN (crafting quantity)\n"
            "    // Widgets this mod adds to the quantity row, plus the modifier mode the\n"
            "    // hint is currently showing. See Mods/CraftingQuantity/CraftingQuantity.as.\n"
            "    private UCommonTextBlock ModStepHintDecrease;\n"
            "    private UCommonTextBlock ModStepHintIncrease;\n"
            "    private UCommonButtonBase ModMinButton;\n"
            "    private int ModStepHintMode = -1;\n"
            "    private bool bModQuantityWidgetsSized = false;\n"
            "    // WITCHSPIRE-MOD END\n",
        ),
        # 2. Build them once the quantity buttons are bound.
        (
            '            Button_SingleDecrease.OnButtonBaseClicked.AddUFunction(this, n"OnSingleDecrease");\n'
            "        }\n",
            '            Button_SingleDecrease.OnButtonBaseClicked.AddUFunction(this, n"OnSingleDecrease");\n'
            "        }\n"
            "\n"
            "        // WITCHSPIRE-MOD BEGIN (crafting quantity)\n"
            '        ModStepHintDecrease = CraftingQuantity::CreateStepHint(this, ModStepHintDecrease, Button_SingleDecrease, true, "-10");\n'
            '        ModStepHintIncrease = CraftingQuantity::CreateStepHint(this, ModStepHintIncrease, Button_SingleIncrease, false, "+10");\n'
            "        ModMinButton = CraftingQuantity::CreateMinButton(this, ModMinButton, Button_SetMax);\n"
            "        if (ModMinButton != nullptr)\n"
            "        {\n"
            '            ModMinButton.OnButtonBaseClicked.AddUFunction(this, n"ModOnSetMinCraft");\n'
            "        }\n"
            "        CraftingQuantity::LogQuantityUi(this, Button_SingleIncrease, Button_SetMax, ModStepHintDecrease, ModStepHintIncrease, ModMinButton);\n"
            "        // WITCHSPIRE-MOD END\n"
            "\n",
        ),
        # 3. Keep the hint in sync with the modifier keys - there is no key event
        #    to bind to - and keep the Min button as visible as the Max button.
        (
            "    void Tick(FGeometry MyGeometry, float InDeltaTime)\n"
            "    {\n"
            "        float Progress = CraftingComponent.GetCurrentCraftingRequestProgress();\n",
            "    void Tick(FGeometry MyGeometry, float InDeltaTime)\n"
            "    {\n"
            "        // WITCHSPIRE-MOD BEGIN (crafting quantity)\n"
            "        ModStepHintMode = CraftingQuantity::UpdateStepHint(ModStepHintDecrease, ModStepHintIncrease, ModStepHintMode);\n"
            "        CraftingQuantity::SyncMinButtonVisibility(ModMinButton, Button_SetMax);\n"
            "        bModQuantityWidgetsSized = CraftingQuantity::SizeQuantityWidgets(EditableText_CraftAmount, ModStepHintDecrease, ModStepHintIncrease, Button_SetMax, ModMinButton, bModQuantityWidgetsSized);\n"
            "        // WITCHSPIRE-MOD END\n"
            "\n"
            "        float Progress = CraftingComponent.GetCurrentCraftingRequestProgress();\n",
        ),
        # 4. The actual step change. Covers both the +/- buttons and the
        #    increase/decrease input actions, which share this function.
        (
            "            SelectedCraftAmount += Delta;\n",
            "            // WITCHSPIRE-MOD: Shift steps by 10, Ctrl doubles/halves\n"
            "            SelectedCraftAmount = CraftingQuantity::ApplyDelta(SelectedCraftAmount, Delta);\n",
        ),
        # 5. What the added Min button does.
        (
            "    UFUNCTION()\n"
            "    private void OnSetMaxCraft(UCommonButtonBase Button)\n"
            "    {\n"
            "        ChangeCraftAmount(0, true);\n"
            "    }\n",
            "    UFUNCTION()\n"
            "    private void OnSetMaxCraft(UCommonButtonBase Button)\n"
            "    {\n"
            "        ChangeCraftAmount(0, true);\n"
            "    }\n"
            "\n"
            "    // WITCHSPIRE-MOD BEGIN (crafting quantity)\n"
            "    UFUNCTION()\n"
            "    private void ModOnSetMinCraft(UCommonButtonBase Button)\n"
            "    {\n"
            "        // Writes the field the way SetSelectedCraftAmout does, then lets\n"
            "        // ChangeCraftAmount(0) re-clamp it and refresh the recipe costs.\n"
            '        EditableText_CraftAmount.Text = FText::FromString("1");\n'
            "        ChangeCraftAmount(0);\n"
            "    }\n"
            "    // WITCHSPIRE-MOD END\n",
        ),
    ],
}


def read(path):
    """Returns (text, newline) with newlines normalised to \\n for matching."""
    raw = path.read_bytes().decode("utf-8")
    newline = "\r\n" if "\r\n" in raw else "\n"
    return raw.replace("\r\n", "\n"), newline


def write(path, text, newline):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.replace("\n", newline).encode("utf-8"))


def backup_path(script_root, rel_path):
    return script_root.parent / BACKUP_DIR_NAME / rel_path


def patch_file(script_root, rel_path, hunks):
    target = script_root / rel_path
    if not target.is_file():
        return False, f"missing game file: {rel_path}"

    original, newline = read(target)
    backup = backup_path(script_root, rel_path)
    if MARKER in original:
        # Already carries hooks, possibly from an older version of this script.
        # Roll back to the pristine copy and re-apply, so install.sh is both
        # idempotent and self-updating.
        if not backup.exists():
            return False, (
                f"{rel_path} already carries hooks but its backup under "
                f"{BACKUP_DIR_NAME}/ is gone, so they can't be refreshed. Verify "
                "the game files through Steam to restore it."
            )
        original, newline = read(backup)

    text = original

    for anchor, _ in hunks:
        count = text.count(anchor)
        if count != 1:
            return False, (
                f"{rel_path}: expected exactly one match for an anchor, found {count}. "
                "The game was probably updated; the hook needs re-checking against "
                "the new source before it can be applied."
            )

    for anchor, replacement in hunks:
        text = text.replace(anchor, replacement, 1)

    if not backup.exists():
        write(backup, original, newline)
    write(target, text, newline)
    return True, f"patched: {rel_path}"


def revert_file(script_root, rel_path):
    target = script_root / rel_path
    backup = backup_path(script_root, rel_path)
    if not backup.exists():
        if target.is_file() and MARKER in read(target)[0]:
            return False, (
                f"{rel_path} is patched but its backup under {BACKUP_DIR_NAME}/ is "
                "gone. Verify the game files through Steam to restore it."
            )
        return True, f"not patched: {rel_path}"

    text, newline = read(backup)
    write(target, text, newline)
    backup.unlink()
    # Leave no empty scaffolding behind in the game install.
    for parent in backup.parents:
        if parent == script_root.parent or not parent.is_dir() or any(parent.iterdir()):
            break
        parent.rmdir()
    return True, f"reverted: {rel_path}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("script_root", type=pathlib.Path,
                       help="the game's Hercules/Script directory")
    parser.add_argument("--revert", action="store_true",
                       help="restore the pristine game files from their backups")
    args = parser.parse_args()

    ok = True
    for rel_path, hunks in PATCHES.items():
        if args.revert:
            succeeded, message = revert_file(args.script_root, rel_path)
        else:
            succeeded, message = patch_file(args.script_root, rel_path, hunks)
        print(f"  {message}", file=sys.stdout if succeeded else sys.stderr)
        ok = ok and succeeded

    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
