#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# The build of a tree of a GitHub repository like mozsearch's (see setup.sh)
# which has nothing to compile (ex: config8's code review trees, phabricator,
# moz-phab, lando and reviewer-selector), for the SCIP subtrees its config has
# (`scip_subtrees`), as mozsearch's own trees' build.sh indexes theirs, and as
# their try pushes' semantic analyses do (see analyze-try.sh):
# - `python`: its Python, with scip-python, as the "python" project, with the
#   pyright configuration which its config directory's python-configs.sh, if
#   it has one, writes in the checkout (__searchfox_pyright.json, removed
#   after; ex: ai-dev's, a uv workspace's members as execution environments),
#   or else its own (a pyrightconfig.json, or its pyproject.toml's
#   [tool.pyright]), or else pyright's defaults.
# - `typescript`: its TypeScript and JS, with scip-typescript, with the
#   projects which its config directory's typescript-projects.sh lists (ex:
#   lando's, whose own tsconfig extends a package which its checkout doesn't
#   have; see scip-typescript-index.sh).
# - `rust`: its Rust crate at the subtree's root, with rust-analyzer, in a copy
#   of the crate (with cargo's target directory outside of it), which its
#   config directory's rust-prepare.sh, if it has one, prepares (ex:
#   phabricator's, whose crate's grammar dependency its .gitignore leaves out);
#   or, if the tree has no crate there yet (ex: phabricator's, until its pull
#   requests 186 and 187 land), or rust-analyzer fails, an empty index (which
#   scip-indexer reads as no documents), rather than failing the tree.
# Its JS's, pages' and stylesheets' own analyses are the indexing's, as every
# tree's are.

SUBTREES=$(jq -r --arg tree "$TREE_NAME" '.trees[$tree].scip_subtrees // {} | keys[]' "$CONFIG_FILE")

if grep -qx python <<< "$SUBTREES"; then
    echo "Performing build::scip-python step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    cd "$FILES_ROOT"
    PYRIGHT_CONFIG=()
    if [ -x "$CONFIG_REPO/$TREE_NAME/python-configs.sh" ]; then
        "$CONFIG_REPO/$TREE_NAME/python-configs.sh" "$FILES_ROOT"
        PYRIGHT_CONFIG=(--config __searchfox_pyright.json)
    fi
    scip-python index --show-progress-rate-limit 0 --project-name python "${PYRIGHT_CONFIG[@]}" \
        --output "$INDEX_ROOT/python.scip"
    rm -f "$FILES_ROOT/__searchfox_pyright.json"
fi

if grep -qx typescript <<< "$SUBTREES"; then
    echo "Performing build::scip-typescript step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    mkdir -p "$INDEX_ROOT/typescript-config"
    "$CONFIG_REPO/$TREE_NAME/typescript-projects.sh" "$FILES_ROOT" "$INDEX_ROOT/typescript-config" \
        > "$INDEX_ROOT/typescript-projects"
    "$MOZSEARCH_PATH/scripts/scip-typescript-index.sh" "$FILES_ROOT" "$INDEX_ROOT/typescript-projects" \
        "$INDEX_ROOT/typescript.scip"
fi

if grep -qx rust <<< "$SUBTREES"; then
    echo "Performing build::rust-analyzer step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    RUST_ROOT=$(jq -r --arg tree "$TREE_NAME" '.trees[$tree].scip_subtrees.rust.subtree_root // ""' "$CONFIG_FILE")
    RUST_INDEX=$(jq -r --arg tree "$TREE_NAME" '.trees[$tree].scip_subtrees.rust.scip_index_path' "$CONFIG_FILE")
    CRATE=$INDEX_ROOT/rust-crate
    rm -rf "$CRATE" "$RUST_INDEX"
    if [ ! -f "$FILES_ROOT/$RUST_ROOT/Cargo.toml" ]; then
        echo "The tree has no Rust crate at ${RUST_ROOT:-its root} yet, so its Rust index is empty."
    else
        cp -a "$FILES_ROOT/$RUST_ROOT" "$CRATE"
        if [ -x "$CONFIG_REPO/$TREE_NAME/rust-prepare.sh" ]; then
            "$CONFIG_REPO/$TREE_NAME/rust-prepare.sh" "$CRATE" ||
                echo "WARNING: rust-prepare.sh failed for the tree's Rust crate."
        fi
        (cd "$CRATE" && CARGO_TARGET_DIR=$INDEX_ROOT/rust-target rust-analyzer scip . --output "$RUST_INDEX") ||
            { echo "WARNING: rust-analyzer failed for the tree's Rust crate, so its Rust index is empty."; rm -f "$RUST_INDEX"; }
        rm -rf "$CRATE" "$INDEX_ROOT/rust-target"
    fi
    if [ ! -f "$RUST_INDEX" ]; then
        : > "$RUST_INDEX"
    fi
fi
