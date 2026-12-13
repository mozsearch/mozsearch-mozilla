#!/usr/bin/env bash

set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# Lando's TypeScript and JS project for its scip-typescript index (see
# ../mozsearch-shared/build-scip.sh, and mozsearch's
# scripts/scip-typescript-index.sh): a tsconfig.json of its own, in OUT_DIR
# (not in the checkout, ROOT, whose files the tree's are), whose path it
# prints, for scip-typescript-index.sh's PROJECTS, since Lando's own
# tsconfig.app.json extends @vue/tsconfig's, a package which only `npm
# install` would fetch (without which TypeScript leaves out all of its
# files: "File '@vue/tsconfig/tsconfig.dom.json' not found"): its Vue front
# end's TypeScript (frontend/, with its `@/` paths), and its legacy front end's
# JS and its tests (src/lando/static_src/ and static_tests/).  Documents'
# paths are ROOT's, as scip-typescript-index.sh indexes it from ROOT.  (Its
# `.vue` single-file components aren't TypeScript's.)  The same for the tree
# and its pull requests (see ../mozsearch-shared/analyze-try.sh), so that a
# pull request's index of only its files has the documents the tree's has.
#
# Usage: typescript-projects.sh ROOT OUT_DIR

ROOT=$(realpath "$1")
OUT_DIR=$(realpath "$2")
python3 -I - "$ROOT" "$OUT_DIR/tsconfig.json" <<'PY'
import json, sys
root, out = sys.argv[1:]
config = {
    "compilerOptions": {
        "target": "ESNext",
        "module": "ESNext",
        "moduleResolution": "bundler",
        "allowJs": True,
        "checkJs": False,
        "noEmit": True,
        "skipLibCheck": True,
        "baseUrl": root,
        "paths": {"@/*": ["./frontend/src/*"]},
    },
    "include": [
        f"{root}/frontend/**/*.ts",
        f"{root}/src/lando/static_src/**/*.js",
        f"{root}/src/lando/static_tests/**/*.js",
    ],
}
with open(out, "w") as f:
    json.dump(config, f, indent=2)
PY
echo "$OUT_DIR/tsconfig.json"
