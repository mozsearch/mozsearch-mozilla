#!/usr/bin/env bash

set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# Before rust-analyzer loads Phabricator's Rust crate (CRATE, a copy of
# moz-extensions/tools/codenav-analyzer, added by pull requests 186 and 187;
# see ../mozsearch-shared/build-scip.sh and analyze-try.sh): its grammar
# dependency, Mozilla's tree-sitter-mozcpp, a path dependency on
# vendor/rust-code-analysis/tree-sitter-mozcpp, which the crate's
# fetch-grammars.sh fetches (a sparse, shallow fetch of rust-code-analysis at a
# pinned revision) and its .gitignore leaves out, without which cargo can't
# load the crate's workspace.  Fetched the same way, at the revision the
# crate's fetch-grammars.sh pins (read from it as text, rather than running a
# pull request's script), into the copy (not the tree's checkout, whose files
# are the tree's).
#
# Usage: rust-prepare.sh CRATE

CRATE=$1
REPOSITORY=https://github.com/mozilla/rust-code-analysis
REVISION=$(sed -n 's/^REVISION=\([0-9a-f]\{40\}\)$/\1/p' "$CRATE/fetch-grammars.sh" 2>/dev/null | head -1)
if [ -z "$REVISION" ]; then
    echo "WARNING: $CRATE/fetch-grammars.sh pins no rust-code-analysis revision, so the crate's grammar isn't fetched."
    exit 0
fi
TARGET=$CRATE/vendor/rust-code-analysis
rm -rf "$TARGET"
mkdir -p "$TARGET"
git -C "$TARGET" init --quiet
git -C "$TARGET" remote add origin "$REPOSITORY"
git -C "$TARGET" sparse-checkout set --no-cone /tree-sitter-mozcpp/
git -C "$TARGET" fetch --quiet --depth 1 --filter=blob:none origin "$REVISION"
git -C "$TARGET" -c advice.detachedHead=false checkout --quiet FETCH_HEAD
echo "Fetched rust-code-analysis's tree-sitter-mozcpp at $REVISION."
