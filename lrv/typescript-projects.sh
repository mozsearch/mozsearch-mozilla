#!/usr/bin/env bash

set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# lrv's TypeScript projects for its scip-typescript index (see
# ../mozsearch-shared/build-scip.sh, and mozsearch's
# scripts/scip-typescript-index.sh), which it prints: its web UI's,
# tsconfig.web.json (web/src), as it is; and its end-to-end tests', a
# tsconfig.json of its own in OUT_DIR (not in the checkout, ROOT, whose files
# the tree's are) extending e2e/tsconfig.json without its `types` (node's and
# Playwright's, which only `npm install` would fetch).  The same for the tree
# and its pull requests (see ../mozsearch-shared/analyze-try.sh).
#
# Usage: typescript-projects.sh ROOT OUT_DIR

ROOT=$(realpath "$1")
OUT_DIR=$(realpath "$2")
echo "tsconfig.web.json"
if [ -f "$ROOT/e2e/tsconfig.json" ]; then
    printf '{"extends": "%s/e2e/tsconfig.json", "compilerOptions": {"types": []}}\n' "$ROOT" \
        > "$OUT_DIR/e2e-tsconfig.json"
    echo "$OUT_DIR/e2e-tsconfig.json"
fi
