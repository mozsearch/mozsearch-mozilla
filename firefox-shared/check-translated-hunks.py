#!/usr/bin/env python3
"""Warn when the tree's files which the configuration translated by hand have
changed (see translated-hunks.toml).

Usage: check-translated-hunks.py FILES_ROOT HUNKS_TOML

For each hunk whose lines differ from what it expects (or whose file is gone),
prints a diff and then a WARNING line (after the diff, as the indexer's warning
email shows the lines before each warning).  It never fails: what was
translated is best-effort, so the indexing goes on with it as it was."""

import difflib
import os
import re
import sys


def warn(message):
    print(f"WARNING: check-translated-hunks: {message}", flush=True)


def check(files_root, hunks_path):
    import tomllib

    with open(hunks_path, "rb") as f:
        hunks = tomllib.load(f).get("hunks", [])
    unchanged = 0
    for hunk in hunks:
        path = hunk["path"]
        expected = [line.strip() for line in hunk["expected"].splitlines() if line.strip()]
        try:
            with open(os.path.join(files_root, path), encoding="utf-8", errors="replace") as f:
                found = [line.strip() for line in f if re.search(hunk["pattern"], line)]
        except FileNotFoundError:
            warn(f"{path} is gone; check {hunk['used_by']}, then translated-hunks.toml.")
            continue
        if found == expected:
            unchanged += 1
            continue
        for line in difflib.unified_diff(
            expected, found, "expected", path, lineterm="", n=len(expected) + len(found)
        ):
            print(f"  {line}")
        warn(
            f"{path}'s lines matching /{hunk['pattern']}/ changed (the diff above); check "
            f"{hunk['used_by']}, then update translated-hunks.toml's expected lines."
        )
    print(f"check-translated-hunks: {unchanged} of {len(hunks)} hunks unchanged", flush=True)


def main():
    if len(sys.argv) != 3:
        warn(f"usage: {sys.argv[0]} FILES_ROOT HUNKS_TOML")
        return
    try:
        check(sys.argv[1], sys.argv[2])
    except Exception as e:
        warn(f"couldn't check the translated hunks ({type(e).__name__}: {e})")


if __name__ == "__main__":
    main()
