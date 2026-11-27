#!/usr/bin/env python3
# How many translation units a try push's semantic analysis compiles (as
# select_tus.py selects them): those including the files it changes (stdin's
# lines, ex: `git diff --name-only`), by the base's reverse include map (see
# resolve_deps.py), for the web server's semantic queue, which runs the
# cheapest first (see mozsearch's tools/src/try_import.rs's `Phase`).  Its
# generated files' changes (ex: from a Taskcluster delta) aren't known yet.
#
# Usage: predict_tus.py DEPS.json < CHANGED_FILES
import json
import sys

data = json.load(open(sys.argv[1]))
changed = sys.stdin.read().split()
print(len({t for f in changed for t in data["deps"].get(f, [])}))
