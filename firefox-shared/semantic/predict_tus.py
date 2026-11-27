#!/usr/bin/env python3
# How many translation units a try push's semantic analysis compiles (as
# select_tus.py selects them), predicted before its build, for the web
# server's semantic queue, which runs the cheapest first (see mozsearch's
# tools/src/try_import.rs's `Phase` and `Lane`): those including, by the
# base's reverse include map (see resolve_deps.py), the files it changes, and
# the generated files its build would regenerate from them, which
# select_tus.py, after the build's export tier, has (see analyze.sh), by
# their generators' inputs:
# - IPDL (X.ipdl, X.ipdlh): X.h, XParent.h, XChild.h and their .cpp files,
#   and IPCMessageTypeName.cpp.
# - XPIDL (X.idl): X.h and xptdata.cpp.
# - WebIDL (X.webidl): XBinding.h and XBinding.cpp.
# - Glean (metrics.yaml, pings.yaml, tags.yaml): all of the files its
#   generators write (toolkit/components/glean's), since a metric's id is its
#   place among all of them (on 2026-11-27, a push changing a metrics.yaml
#   changed 100 of them, whose 3,353 translation units were 3,353 of its
#   3,365; its prediction from its files alone was 345).
# - Static prefs (modules/libpref/init/StaticPrefList.yaml): the
#   StaticPrefList_GROUP.h of each group (a pref name's first part) whose
#   prefs it changes, by the diff's lines but comments and blank ones, or all
#   of them if that isn't known (on 2026-11-27, `dom` prefs' header was
#   3,261 translation units').
# - XPCOM components (components.conf): the static components' files
#   (xpcom/components').
# - moz.build: its directory's unified sources (Unified_*.cpp), which its
#   sources' lists group.
# And each source file it adds is a translation unit, which the base's map
# doesn't have.
# (The rest, ex: a WebIDL change's union types, or a moz.build's exports,
# its build finds; see analyze.sh, which revises the prediction then.)
#
# Usage: predict_tus.py DEPS.json --git GIT_ROOT --rev REV
#   (the push's changes, REV's from GIT_ROOT's HEAD, the indexed revision)
#    or predict_tus.py DEPS.json < CHANGED_FILES
#   (the changed files' paths, one per line; static prefs' groups unknown)
#   With --explain, which generated files it added, on stderr.
import json
import os
import re
import subprocess
import sys

PREFS = "modules/libpref/init/StaticPrefList.yaml"
GLEAN_INPUTS = ("metrics.yaml", "pings.yaml", "tags.yaml")


def git(root, *args):
    return subprocess.run(
        ["git", "-C", root, *args], check=True, capture_output=True, text=True
    ).stdout


def pref_groups(root, rev):
    """The groups of the static prefs REV changes, by the names of the
    entries its diff's lines are in (of either side)."""
    diff = git(root, "diff", "-U0", "HEAD", rev, "--", PREFS)
    if not diff:
        return set()
    old_lines, new_lines = [], []
    for match in re.finditer(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", diff, re.M):
        old_start, old_count, new_start, new_count = match.groups()
        old_count = 1 if old_count is None else int(old_count)
        new_count = 1 if new_count is None else int(new_count)
        old_lines += range(int(old_start), int(old_start) + old_count)
        new_lines += range(int(new_start), int(new_start) + new_count)
    groups = set()
    for side, lines in (("HEAD", old_lines), (rev, new_lines)):
        if not lines:
            continue
        try:
            text = git(root, "show", f"{side}:{PREFS}").split("\n")
        except subprocess.CalledProcessError:
            continue
        # (Each line's entry: the last `- name: GROUP.rest` at or before it.)
        names = []
        name = None
        for line in text:
            m = re.match(r"^- +name: +([A-Za-z0-9_]+)\.", line)
            if m:
                name = m.group(1)
            names.append(name)
        for n in lines:
            # (Not comments, nor blank lines, which the headers don't have.)
            if not 0 < n <= len(text) or re.match(r"^\s*(#|$)", text[n - 1]):
                continue
            if names[n - 1]:
                groups.add(names[n - 1])
    return groups


def generated_from(changed, generated, groups):
    """The generated files (keys of the include map, `__GENERATED__/...`)
    which the changed files' generators would write."""
    by_name = {}
    for key in generated:
        by_name.setdefault(os.path.basename(key), []).append(key)

    def named(*names):
        return [key for name in names for key in by_name.get(name, [])]

    found = set()
    for path in changed:
        base, ext = os.path.splitext(os.path.basename(path))
        if ext in (".ipdl", ".ipdlh"):
            found.update(named(*(f"{base}{side}{suffix}" for side in ("", "Parent", "Child")
                                 for suffix in (".h", ".cpp"))))
            found.update(named("IPCMessageTypeName.cpp"))
        elif ext == ".idl":
            found.update(named(f"{base}.h", "xptdata.cpp"))
        elif ext == ".webidl":
            found.update(named(f"{base}Binding.h", f"{base}Binding.cpp"))
        elif os.path.basename(path) in GLEAN_INPUTS:
            found.update(key for key in generated
                         if key.startswith("__GENERATED__/toolkit/components/glean/"))
        elif path == PREFS:
            found.update(key for key in generated
                         if re.match(r"__GENERATED__/modules/libpref/init/StaticPrefList_(.*)\.h$", key)
                         and (groups is None or key[len("__GENERATED__/modules/libpref/init/StaticPrefList_"):-2] in groups))
        elif os.path.basename(path) == "components.conf":
            found.update(key for key in generated
                         if key.startswith("__GENERATED__/xpcom/components/"))
        elif os.path.basename(path) == "moz.build":
            prefix = f"__GENERATED__/{os.path.dirname(path)}/"
            found.update(key for key in generated
                         if key.startswith(prefix) and "/" not in key[len(prefix):]
                         and os.path.basename(key).startswith("Unified_"))
    return found


def main():
    args = sys.argv[1:]
    explain = "--explain" in args
    args = [a for a in args if a != "--explain"]
    deps_path = args[0]
    data = json.load(open(deps_path))
    deps = data["deps"]
    added = []
    if "--git" in args:
        root = args[args.index("--git") + 1]
        rev = args[args.index("--rev") + 1]
        changed = git(root, "diff", "--name-only", "HEAD", rev).split()
        added = [path for path in git(root, "diff", "--name-only", "--diff-filter=A", "HEAD", rev).split()
                 if path.endswith((".cpp", ".cc", ".c", ".mm"))]
        groups = pref_groups(root, rev) if PREFS in changed else set()
    else:
        changed = sys.stdin.read().split()
        groups = None
    generated = generated_from(changed, [k for k in deps if k.startswith("__GENERATED__/")], groups)
    if explain:
        print(f"{len(generated)} generated files from {len(changed)} changed, {len(added)} sources added"
              + (f" (pref groups: {' '.join(sorted(groups))})" if groups else ""), file=sys.stderr)
    print(len({t for f in list(changed) + sorted(generated) for t in deps.get(f, [])}) + len(added))


main()
