#!/usr/bin/env python3
"""Applies a mod's hooks to Witchspire's own Angelscript sources.

Most of a mod can live as new files under Script/Mods, but a few features have
to hook code inside a game class - Angelscript has no way to override or
monkey-patch an existing class, and the members involved are `protected`. The
game recompiles Hercules/Script from source on every launch, so editing those
sources in place is a supported-by-accident but reliable mod mechanism.

The hooks themselves live in the mod's tools/hooks.json, which tools/install.ps1
reads too, so the Linux and Windows installers can never drift apart. Each is a
marked, self-describing hunk that delegates straight into a file under
Script/Mods, so the footprint in game code stays small and obvious. The pristine
original of every file touched is kept under Hercules/WitchspireModBackups, which
is deliberately outside Hercules/Script so the engine doesn't try to compile it;
--revert puts them all back. Re-running is safe: an already-patched file is
rolled back to pristine and re-patched, so hooks are refreshed rather than
stacked.

Two mods sharing the backup directory is fine - a backup is per game file, and
the two mods in this repo hook disjoint sets of files, so neither installer ever
rewrites or reverts a file the other owns.

Verifying a game update hasn't moved the anchors is the point of the exact
string matching below - a changed anchor fails loudly instead of silently
skipping a hook.
"""

import argparse
import collections
import json
import pathlib
import sys

MARKER = "WITCHSPIRE-MOD"
BACKUP_DIR_NAME = "WitchspireModBackups"


def load_hooks(hooks_file):
    """Returns {game file path: [(anchor, replacement), ...]} from hooks.json.

    The file is keyed by feature; this flattens it to by-file, which is the unit
    a patch is applied in. Hooks keep their order within a file, which matters
    when one hunk's anchor sits inside another's replacement.
    """
    doc = json.loads(hooks_file.read_text(encoding="utf-8"))
    by_file = collections.OrderedDict()
    for feature in doc["features"].values():
        for hook in feature["hooks"]:
            by_file.setdefault(hook["file"], []).append(
                (hook["anchor"], hook["replacement"])
            )
    return by_file


def apply_hunks(text, hunks):
    """This version's hooks, applied in declared order."""
    for anchor, replacement in hunks:
        text = text.replace(anchor, replacement, 1)
    return text


def unpatch(text, hunks):
    """Removes this version's hooks from a patched file, or None if it can't.

    The pristine source of a hooked file is recoverable from the file itself:
    every replacement in hooks.json contains its own anchor verbatim plus the
    marked lines around it, so undoing them - last first, since one hook's
    anchor can sit inside another's replacement - leaves exactly the game's own
    code. None means the file carries hooks that are not the ones in this
    hooks.json, which is a different mod version and not ours to interpret.

    This is why the backup is no longer the first choice for recovering the
    pristine file: undoing our own lines can only ever yield the game source as
    it is on disk *now*, whereas a backup is a copy of the game as it was at
    install time, and a game update in between makes restoring it a downgrade.
    """
    for anchor, replacement in reversed(hunks):
        if replacement not in text:
            return None
        text = text.replace(replacement, anchor, 1)

    return None if MARKER in text else text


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
        # Already carries hooks. Strip our own lines back out to get the
        # pristine file, which keeps whatever the game's own code says *now* -
        # the backup is only a fallback, because it may predate a game update.
        pristine = unpatch(original, hunks)

        if pristine is not None:
            original = pristine
        elif backup.exists():
            # Hooks from some other version of this mod - an upgrade, normally,
            # since a version that edits a hook's text can no longer recognise
            # the lines the previous one left behind. The backup is the way
            # back, and what makes it trustworthy is that it carries no marker
            # of its own: this installer only ever writes a backup from a file
            # it has established is the game's own code.
            #
            # It does not have to *reproduce* the file in front of us, which is
            # what this used to demand. That test could only ever pass while a
            # mod's hooks never changed, so it turned every version bump that
            # touched a hook into "verify your game files" - and it was never
            # needed to catch the case it was aimed at. A game update replaces
            # the file with marker-free source, which lands in the branch below
            # instead; a file that still carries markers has by definition not
            # been updated underneath us, so its backup is still current.
            backup_text, backup_newline = read(backup)
            if MARKER in backup_text:
                return False, (
                    f"{rel_path} carries hooks this installer doesn't recognise and its "
                    f"backup under {BACKUP_DIR_NAME}/ is itself patched, so the game's "
                    "own code can't be recovered from either. Verify the game files "
                    "through Steam, then install again."
                )
            original, newline = backup_text, backup_newline
        else:
            return False, (
                f"{rel_path} already carries hooks but its backup under "
                f"{BACKUP_DIR_NAME}/ is gone, so they can't be refreshed. Verify "
                "the game files through Steam to restore it."
            )

        # Whatever the file was patched from, the pristine copy just recovered is
        # the current one; a stale backup from before a game update is replaced.
        write(backup, original, newline)
    elif backup.exists():
        # No hooks in the file but a backup sitting beside it: a game update has
        # replaced this file since the last install, so the backup is a copy of
        # the *previous* version of the game's source. Keeping it would mean the
        # next uninstall quietly downgrading one of the game's own files, and a
        # re-install rolling back to it before patching - which is how a mod ends
        # up reverting a game patch. The file in front of us is the pristine new
        # version, so it becomes the backup.
        write(backup, original, newline)
        print(f"  refreshed backup after a game update: {rel_path}")

    text = original

    for anchor, _ in hunks:
        count = text.count(anchor)
        if count != 1:
            # The pristine text recovered above is written back before giving
            # up. Otherwise a file that still held the *previous* version's
            # hooks keeps them, while the mod's own scripts beside it have
            # already been replaced with this version's - so those hooks can
            # call functions that no longer exist, which fails the game's whole
            # script compile at a startup dialog. Vanilla plus a missing feature
            # is the safe way to fail.
            if MARKER in target.read_bytes().decode("utf-8"):
                write(target, text, newline)

            return False, (
                f"{rel_path}: expected exactly one match for an anchor, found {count}. "
                "The game was probably updated; the hook needs re-checking against "
                "the new source before it can be applied. The file has been left as "
                "the game's own code."
            )

    text = apply_hunks(text, hunks)

    if not backup.exists():
        write(backup, original, newline)
    write(target, text, newline)
    # Hook count included so a hunk going missing shows up in the output.
    return True, f"patched: {rel_path} ({len(hunks)} hook{'s' if len(hunks) != 1 else ''})"


def drop_backup(script_root, rel_path):
    backup = backup_path(script_root, rel_path)
    if not backup.exists():
        return
    backup.unlink()
    # Leave no empty scaffolding behind in the game install.
    for parent in backup.parents:
        if parent == script_root.parent or not parent.is_dir() or any(parent.iterdir()):
            break
        parent.rmdir()


def revert_file(script_root, rel_path, hunks=None):
    """Puts one game file back the way the game shipped it.

    Prefers undoing this version's hooks in place over restoring the backup, for
    the reason in unpatch(): the backup can predate a game update, and writing it
    back would quietly revert that update - which has broken a player's install
    once already. The backup remains the fallback for hooks this version doesn't
    recognise, and `hunks` is None when the caller has no hook list to undo with
    (--revert-all, clearing out a v1.0 install).
    """
    target = script_root / rel_path
    backup = backup_path(script_root, rel_path)
    target_text, target_newline = read(target) if target.is_file() else (None, None)

    if target_text is not None and MARKER not in target_text:
        # Already the game's own file: a game update replaced it, or the player
        # verified integrity. Any backup beside it is older than what is there.
        if backup.exists():
            drop_backup(script_root, rel_path)
            return True, f"already vanilla (game-updated since install): {rel_path}"
        return True, f"not patched: {rel_path}"

    if target_text is not None and hunks:
        pristine = unpatch(target_text, hunks)
        if pristine is not None:
            write(target, pristine, target_newline)
            drop_backup(script_root, rel_path)
            return True, f"reverted: {rel_path}"

    if not backup.exists():
        if target_text is not None:
            return False, (
                f"{rel_path} is patched but its backup under {BACKUP_DIR_NAME}/ is "
                "gone. Verify the game files through Steam to restore it."
            )
        return True, f"not patched: {rel_path}"

    text, newline = read(backup)
    write(target, text, newline)
    drop_backup(script_root, rel_path)
    return True, f"reverted from backup: {rel_path}"


def revert_everything(script_root):
    """Restores every file any version of this project has ever backed up.

    Used when clearing out the v1.0 layout, where the hooks that need undoing
    are not the ones in this mod's hooks.json - v1.0 was one mod that hooked all
    14 files, and a hook left behind calls into script files that no longer
    exist, which fails the game's whole compile. The backup directory is the
    record of what was touched, so it is the thing to work from.
    """
    backup_root = script_root.parent / BACKUP_DIR_NAME
    if not backup_root.is_dir():
        return True, f"no {BACKUP_DIR_NAME}/ to restore from"

    ok = True
    restored = 0
    for backup in sorted(backup_root.rglob("*.as")):
        rel_path = backup.relative_to(backup_root)
        succeeded, message = revert_file(script_root, rel_path)
        if succeeded:
            restored += 1
        else:
            ok = False
            print(f"  {message}", file=sys.stderr)

    return ok, f"restored {restored} game file(s) from {BACKUP_DIR_NAME}/"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("script_root", type=pathlib.Path,
                       help="the game's Hercules/Script directory")
    parser.add_argument("--hooks", type=pathlib.Path,
                       help="the mod's tools/hooks.json")
    parser.add_argument("--revert", action="store_true",
                       help="restore the pristine game files from their backups")
    parser.add_argument("--revert-all", action="store_true",
                       help="restore every backed-up game file, whichever mod or "
                            "version put the hooks there")
    args = parser.parse_args()

    if args.revert_all:
        succeeded, message = revert_everything(args.script_root)
        print(f"  {message}", file=sys.stdout if succeeded else sys.stderr)
        return 0 if succeeded else 1

    if args.hooks is None:
        parser.error("--hooks is required unless --revert-all is given")

    ok = True
    for rel_path, hunks in load_hooks(args.hooks).items():
        if args.revert:
            succeeded, message = revert_file(args.script_root, rel_path, hunks)
        else:
            succeeded, message = patch_file(args.script_root, rel_path, hunks)
        print(f"  {message}", file=sys.stdout if succeeded else sys.stderr)
        ok = ok and succeeded

    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
