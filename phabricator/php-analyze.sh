#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# Phabricator's PHP's semantic analysis, with mozsearch's php-indexer (mago's
# crates; see its tools/src/bin/php-indexer.rs), into ANALYSIS_ROOT/{path}:
# the PHP files of FILES_ROOT (the tree's, for its build, or a pull request's,
# for its semantic analysis; see ../mozsearch-shared/analyze-try.sh), or only
# those ONLY_FILES lists, but with all of its files in the symbol table, and
# arcanist's (libphutil's, whose classes and functions Phabricator's extend
# and call, ex: `Phobject`, `pht()`, `id()`): mozilla-conduit/arcanist's
# `stable` branch, which Phabricator's Dockerfile clones (unpinned), shallow,
# in INDEX_ROOT/php-deps/arcanist, cloned by the tree's build, and by a pull
# request's analysis only if the build didn't (whose analyses use the
# build's, as they're of the indexed revision's descendants).  With
# ./php-patches' stubs, which make libphutil's `id()`, `head()`, `idx()` and
# `newv()` generic, so that `id(new X())->...` chains resolve as `X`'s.
#
# Usage: php-analyze.sh FILES_ROOT ANALYSIS_ROOT [ONLY_FILES]

FILES_ROOT=$1
ANALYSIS_ROOT=$2
ONLY_FILES=${3:-}

DEPS=$INDEX_ROOT/php-deps
ARCANIST=$DEPS/arcanist
if [[ ! -d "$ARCANIST/.git" ]] || [[ -z "$ONLY_FILES" ]]; then
    rm -rf "$ARCANIST"
    mkdir -p "$DEPS"
    git clone --quiet --depth 1 --branch stable https://github.com/mozilla-conduit/arcanist "$ARCANIST" ||
        echo "WARNING: arcanist couldn't be cloned, so its symbols aren't in the PHP analysis's symbol table."
fi

DEPENDENCY=()
if [[ -d "$ARCANIST/src" ]]; then
    echo "arcanist: $(git -C "$ARCANIST" log -1 --format='%H %cs')"
    DEPENDENCY=(--dependency "$ARCANIST/src")
fi
php-indexer "$CONFIG_FILE" "$TREE_NAME" --files-root "$FILES_ROOT" --analysis-root "$ANALYSIS_ROOT" \
    "${DEPENDENCY[@]}" --patches "$CONFIG_REPO/$TREE_NAME/php-patches" \
    ${ONLY_FILES:+--only-files "$ONLY_FILES"}
