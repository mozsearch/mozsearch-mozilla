#!/usr/bin/env bash

set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# ai-dev's TypeScript projects for its scip-typescript index (see
# ../mozsearch-shared/build-scip.sh, and mozsearch's
# scripts/scip-typescript-index.sh), which it prints: Hackbot's UI's
# (services/hackbot-ui, a Next.js app), as it is; and the autowebcompat-etp
# agent's local runner's web UI's, a tsconfig.json of its own in OUT_DIR (not
# in the checkout, ROOT, whose files the tree's are) extending its own without
# its `types` (Vite's and node's, which only `npm install` would fetch).  The
# same for the tree and its pull requests (see
# ../mozsearch-shared/analyze-try.sh).  (bugbug's UI is JS without a project,
# which the indexing's JS analysis has, as every tree's.)
#
# Usage: typescript-projects.sh ROOT OUT_DIR

ROOT=$(realpath "$1")
OUT_DIR=$(realpath "$2")
if [ -f "$ROOT/services/hackbot-ui/tsconfig.json" ]; then
    echo "services/hackbot-ui/tsconfig.json"
fi
RUNNER=agents/autowebcompat-etp/local_runner/web
if [ -f "$ROOT/$RUNNER/tsconfig.json" ]; then
    printf '{"extends": "%s/%s/tsconfig.json", "compilerOptions": {"types": []}}\n' "$ROOT" "$RUNNER" \
        > "$OUT_DIR/etp-runner-tsconfig.json"
    echo "$OUT_DIR/etp-runner-tsconfig.json"
fi
