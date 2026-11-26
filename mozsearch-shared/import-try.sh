#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# The try imports of a tree of mozsearch's own repository which imports its
# GitHub repository's pull requests (`github_pull_requests`; ex:
# mozsearch-disco's, of master), for their reviews
# (`/{tree}/review/github/NUMBER`; see mozsearch's tools/src/try_import.rs and
# its web-server's `github_review_page`): pull request NUMBER (`github/NUMBER`),
# its head fetched from the tree's GitHub repository (refs/pull/NUMBER/head),
# with its branch's head upstream, and imported into the tree's history and
# commit index (see mozsearch's scripts/import-try-push.sh), its stack being
# its commits which neither the indexed revision nor its branch upstream
# have.  Imported again when it has newer commits (by the web server).  Or a
# git push (`git/REV`, a commit's whole revision; see mozsearch's
# tools/src/try_import.rs's `is_git_push`), ex: a fork's branch's commit,
# fetched from the tree's GitHub repository, which has its network's
# commits, its stack as a pull request's.  (No semantic analysis yet: its
# review has its changes, with their blame, but not their symbols.)
#
# Usage: import-try.sh github/NUMBER (or git/REV), with try_import's hook
# environment.

NAME=$1
case "$NAME" in
    github/*)
        NUMBER=${NAME#github/}
        if [[ ! "$NUMBER" =~ ^[1-9][0-9]{0,8}$ ]]; then
            echo "ERROR: $NAME isn't one of the tree's GitHub repository's pull requests (github/NUMBER)."
            exit 1
        fi
        PUSH_REF="+refs/pull/$NUMBER/head:refs/pull/$NUMBER/head"
        HEAD_REF="refs/pull/$NUMBER/head"
        ;;
    git/*)
        PUSH_REF=${NAME#git/}
        if [[ ! "$PUSH_REF" =~ ^[0-9a-f]{40}$ ]]; then
            echo "ERROR: $NAME isn't a git push (git/ and its commit's whole revision)."
            exit 1
        fi
        HEAD_REF="$PUSH_REF^{commit}"
        ;;
    *)
        echo "ERROR: $NAME isn't one of the tree's GitHub repository's pull requests (github/NUMBER), nor a git push (git/REV)."
        exit 1
        ;;
esac
REPO=$(jq -r --arg tree "$TREE_NAME" '.trees[$tree].github_repo' "$CONFIG_FILE")
BRANCH=$(git -C "$GIT_ROOT" rev-parse --abbrev-ref HEAD)

# (One import at a time writes the tree's repository and history; see
# try_import.rs's TRY_IMPORT_LOCK.)
exec 7> "${TRY_IMPORT_LOCK:-$HISTORY_ROOT/try-imports/history.lock}"
flock 7

echo "Performing try-import::fetch step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
git -C "$GIT_ROOT" fetch --no-tags "$REPO" "$PUSH_REF" \
    "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH"
HEAD_REV=$(git -C "$GIT_ROOT" rev-parse --verify "$HEAD_REF")

echo "Performing try-import::stack step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
PUSH_REVS=$(git -C "$GIT_ROOT" rev-list --reverse "$HEAD_REV" --not HEAD "refs/remotes/origin/$BRANCH" | tr '\n' ' ')
if [[ -z "${PUSH_REVS// /}" ]]; then
    echo "The push's head, $HEAD_REV, has no commits of its own: its branch has them all."
fi

echo "Performing try-import::history step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
PUSH_REVS="$PUSH_REVS" "$MOZSEARCH_PATH/scripts/import-try-push.sh" \
    "$GIT_ROOT" "$HISTORY_ROOT" "$GIT_BRANCH" "$NAME" "$HEAD_REV" "$MAX_REVISIONS" \
    "$MOZSEARCH_PATH/tests/searchfox/history" 7>&-
