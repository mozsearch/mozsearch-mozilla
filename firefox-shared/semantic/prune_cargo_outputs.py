#!/usr/bin/env python3
# Prune prepare.sh's `cargo check` outputs down to what rust-analyzer reads of
# them, when pushes' analyses replay its messages (rust-analyzer-replay.json):
# the proc macros' libraries, without their debug info, and the build scripts'
# OUT_DIRs, rather than all of it: 184 MB rather than 4.5 GB, on firefox at
# config8's 2026-11-06 revision.  A push changing them checks its crates from
# scratch.
#
# By cargo check's own messages, rather than by the layout of cargo's build
# directory, which changed: `deps/` and `build/CRATE-HASH/` before (cargo
# 1.99), `build/CRATE/HASH/{out,fingerprint,run}` after, each unit's outputs in
# its own `out/` (firefox-main's, with Rust 1.100).  Only the profile
# directories the messages name are pruned (the host's `debug/`, with the
# build scripts and proc macros, and the target's `TRIPLE/debug/`).
#
# Usage: prune_cargo_outputs.py HOST_OBJDIR CARGO_CHECK.json
import json
import os
import re
import subprocess
import sys

OBJ = "/builds/worker/workspace/obj-build/"
PROFILE_DIR = re.compile(r"^(.*?/(?:debug|release))/(?:build|deps)/")

host_obj, messages_path = sys.argv[1:3]
host_obj = os.path.normpath(host_obj)


def local(path):
    if not path.startswith(OBJ):
        return None
    return os.path.normpath(os.path.join(host_obj, path[len(OBJ):]))


keep_dirs = set()
keep_libs = set()
profile_dirs = set()
with open(messages_path) as f:
    for line in f:
        if not line.startswith("{"):
            continue
        try:
            message = json.loads(line)
        except ValueError:
            continue
        paths = []
        reason = message.get("reason")
        if reason == "build-script-executed" and message.get("out_dir"):
            path = local(message["out_dir"])
            if path:
                keep_dirs.add(path)
                paths.append(path)
        elif reason == "compiler-artifact":
            proc_macro = "proc-macro" in message.get("target", {}).get("kind", [])
            for filename in message.get("filenames", []):
                path = local(filename)
                if not path:
                    continue
                paths.append(path)
                if proc_macro and path.endswith(".so"):
                    keep_libs.add(path)
        for path in paths:
            m = PROFILE_DIR.match(path)
            if m:
                profile_dirs.add(m.group(1))

kept_bytes = removed_bytes = removed_files = 0
for profile_dir in sorted(profile_dirs):
    for root, dirs, files in os.walk(profile_dir, topdown=True):
        if root in keep_dirs:
            # (A build script's OUT_DIR, whole.)
            dirs[:] = []
            for dirpath, _, kept in os.walk(root):
                kept_bytes += sum(os.lstat(os.path.join(dirpath, k)).st_size for k in kept)
            continue
        for name in files:
            path = os.path.join(root, name)
            if path in keep_libs:
                continue
            removed_bytes += os.lstat(path).st_size
            removed_files += 1
            os.unlink(path)

libs = sorted(p for p in keep_libs if os.path.exists(p))
for i in range(0, len(libs), 100):
    subprocess.run(["strip", "--strip-debug", *libs[i:i + 100]], check=True)
kept_bytes += sum(os.path.getsize(p) for p in libs)

# (And the directories left empty, but OUT_DIRs, which may be.)
for profile_dir in profile_dirs:
    for root, dirs, files in os.walk(profile_dir, topdown=False):
        if root != profile_dir and root not in keep_dirs and not os.listdir(root):
            os.rmdir(root)

print(
    f"cargo check's outputs: kept {len(libs)} proc macros and {len(keep_dirs)} "
    f"build scripts' OUT_DIRs ({kept_bytes / 1e6:.0f} MB), removed {removed_files} "
    f"files ({removed_bytes / 1e6:.0f} MB) in {', '.join(sorted(os.path.relpath(d, host_obj) for d in profile_dirs))}."
)
