#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# The build of a tree of a GitHub repository like mozsearch's (see setup.sh)
# which has nothing to compile (ex: config8's code review trees, phabricator,
# moz-phab, lando and reviewer-selector), for the SCIP subtrees its config has
# (`scip_subtrees`), as mozsearch's own trees' build.sh indexes theirs, and as
# their try pushes' semantic analyses do (see analyze-try.sh):
# - `python`: its Python, with scip-python, with its pyright configuration
#   (a pyrightconfig.json, or its pyproject.toml's [tool.pyright]) or else
#   pyright's defaults, as the "python" project.
# - `typescript`: its TypeScript and JS, with scip-typescript, with the
#   projects which its config directory's typescript-projects.sh lists (ex:
#   lando's, whose own tsconfig extends a package which its checkout doesn't
#   have; see scip-typescript-index.sh).
# Its JS's, pages' and stylesheets' own analyses are the indexing's, as every
# tree's are.

SUBTREES=$(jq -r --arg tree "$TREE_NAME" '.trees[$tree].scip_subtrees // {} | keys[]' "$CONFIG_FILE")

if grep -qx python <<< "$SUBTREES"; then
    echo "Performing build::scip-python step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    cd "$FILES_ROOT"
    scip-python index --show-progress-rate-limit 0 --project-name python --output "$INDEX_ROOT/python.scip"
fi

if grep -qx typescript <<< "$SUBTREES"; then
    echo "Performing build::scip-typescript step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    mkdir -p "$INDEX_ROOT/typescript-config"
    "$CONFIG_REPO/$TREE_NAME/typescript-projects.sh" "$FILES_ROOT" "$INDEX_ROOT/typescript-config" \
        > "$INDEX_ROOT/typescript-projects"
    "$MOZSEARCH_PATH/scripts/scip-typescript-index.sh" "$FILES_ROOT" "$INDEX_ROOT/typescript-projects" \
        "$INDEX_ROOT/typescript.scip"
fi
