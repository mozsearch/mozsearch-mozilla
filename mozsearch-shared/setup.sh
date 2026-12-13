#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# The setup of a tree of mozsearch's own repository, at its branch BRANCH (ex:
# mozsearch-disco's master, mozsearch-hyperblame's hyperblame; see their
# setups), with the token-centric history ("hyperblame", bug 1517978) rather
# than the line blame (config1's mozsearch tree's), so that mozsearch's
# contributors can use the hyperblame branch's searchfox on mozsearch itself
# (and review its pull requests; see import-try.sh), or of another GitHub
# repository like it (its tree's `github_repo`; ex: config8's phabricator and
# the code review tools' trees, moz-phab, lando and reviewer-selector):
# - The repository, cloned from GitHub (with its submodules) if the index
#   doesn't have it, and otherwise updated to its branch's head.
# - The history, downloaded (TREE_NAME-history.tar.lz4, which upload.sh
#   uploads) if the index doesn't have it, else built from scratch (a few
#   minutes for mozsearch's few thousand commits), and updated with the
#   branch's new commits, with the tree's history configuration (see
#   history-config.sh), and the commit index.
#
# Usage: setup.sh BRANCH

BRANCH=$1
REPO=$(jq -r --arg tree "$TREE_NAME" '.trees[$tree].github_repo // "https://github.com/mozsearch/mozsearch"' "$CONFIG_FILE")
. "$CONFIG_REPO/mozsearch-shared/history-config.sh"

echo "Performing setup::clone step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
if [ ! -d "$GIT_ROOT/.git" ]; then
    git clone --branch "$BRANCH" --recurse-submodules "$REPO" "$GIT_ROOT"
else
    git -C "$GIT_ROOT" fetch --no-tags origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH"
    git -C "$GIT_ROOT" checkout -q -B "$BRANCH" "refs/remotes/origin/$BRANCH"
    git -C "$GIT_ROOT" submodule update --init --recursive
fi

echo "Performing setup::download-history step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
if [ ! -d "$HISTORY_ROOT" ]; then
    pushd "$(dirname "$HISTORY_ROOT")"
    if aws s3 cp "s3://searchfox.repositories/$TREE_NAME-history.tar.lz4" . --no-sign-request; then
        lz4 -dc "$TREE_NAME-history.tar.lz4" | tar -x
        rm "$TREE_NAME-history.tar.lz4"
    else
        echo "No $TREE_NAME-history.tar.lz4 is available; building the history from scratch."
        rm -f "$TREE_NAME-history.tar.lz4"
    fi
    popd
fi

echo "Performing setup::build-history step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
mkdir -p "$HISTORY_ROOT/rev-summaries"
for HISTORY_REPO in syntax timeline; do
    if [ ! -d "$HISTORY_ROOT/$HISTORY_REPO/.git" ]; then
        mkdir -p "$HISTORY_ROOT/$HISTORY_REPO"
        # (The tools write to the branch HEAD is, named as the source's; with
        # mozsearch-git, the git the tools write the history with.)
        mozsearch-git init -q -b "$BRANCH" "$HISTORY_ROOT/$HISTORY_REPO"
    fi
done
# (HISTORY_STATUS_COMMAND can name a command to report its progress to, ex: an
# indexer's, which puts it in the instance's status tag; see build-history.py's
# --status-command.)
$MOZSEARCH_PATH/scripts/build-history.py \
    ${HISTORY_STATUS_COMMAND:+--status-command "$HISTORY_STATUS_COMMAND"} \
    "$GIT_ROOT" "$HISTORY_ROOT" "$HISTORY_CONFIG"

# The token journals' records sum to their tokens' instances (see
# check-token-counts), which token-timeline:'s counts need.
check-token-counts "$HISTORY_ROOT" --show 20

echo "Performing setup::build-commit-index step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
# (Of HEAD, its branch's head, since the tree has no `git_branch`.)
build-commit-index "$GIT_ROOT" "$HISTORY_ROOT/commit-index"
