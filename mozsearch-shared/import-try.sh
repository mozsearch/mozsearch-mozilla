#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# The try imports of a tree of mozsearch's own repository (or of another
# GitHub repository like it; see setup.sh) which imports its GitHub
# repository's pull requests (`github_pull_requests`; ex: mozsearch-disco's,
# of master, and phabricator's), for their reviews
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
# commits, its stack as a pull request's.
#
# As firefox-try's try pushes are (see ../firefox-try/import-try), its stack
# is rebased onto the indexed revision (mozsearch's
# scripts/rebase-try-push.sh), for its semantic analysis (see
# analyze-try.sh), its jumps, references and diagrams, unless its changes
# conflict with the indexed revision's (but those of files the build doesn't
# read, ex: JS, which are taken at its version); and the history imports it
# as it is and its rebased stack too (mozsearch's
# scripts/import-try-rebased.sh), or, if it's on a newer revision of its
# branch than the indexed one, only its rebased stack, as the push.  In
# phases, as the web server asks (TRY_IMPORT_PHASE; see mozsearch's
# tools/src/try_import.rs's `Phase`): with "history", up to its history's
# import, after which its review is there, leaving its semantic analysis's
# state, with how many translation units it compiles (TUS: its clang
# plugin's, if it changes the plugin, else none), in SEMANTIC_STATE, for the
# server's semantic queue, which runs that, "semantic"; without it, both.
#
# Usage: import-try.sh github/NUMBER (or git/REV), with try_import's hook
# environment.

NAME=$1
. "$CONFIG_REPO/mozsearch-shared/history-config.sh"

# (One import at a time writes the tree's repository and history; see
# try_import.rs's TRY_IMPORT_LOCK.  Held for those steps only, not for the
# semantic analysis.)
exec 7> "${TRY_IMPORT_LOCK:-$HISTORY_ROOT/try-imports/history.lock}"

PHASE=${TRY_IMPORT_PHASE:-}
SEMANTIC_STATE=$HISTORY_ROOT/try-imports/$NAME.semantic
semantic_phase() {
    echo "Performing try-import::semantic step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    if "$CONFIG_REPO/mozsearch-shared/analyze-try.sh" "$NAME" "$REBASED" 7>&-; then
        if [[ -n "$ALSO_REBASED" ]]; then
            echo "Performing try-import::rebased step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
            flock 7
            "$MOZSEARCH_PATH/scripts/import-try-rebased.sh" \
                "$GIT_ROOT" "$HISTORY_ROOT" "$GIT_BRANCH" "$NAME" "$MAX_REVISIONS" "$HISTORY_CONFIG" 7>&- ||
                echo "WARNING: The push's rebased stack's import failed."
            flock -u 7
        fi
    else
        echo "WARNING: The push's semantic analysis failed."
    fi
}
if [[ $PHASE == semantic ]]; then
    if [[ ! -f "$SEMANTIC_STATE" ]]; then
        echo "ERROR: $NAME has no semantic analysis waiting."
        exit 1
    fi
    . "$SEMANTIC_STATE"
    semantic_phase
    rm -f "$SEMANTIC_STATE"
    exit 0
fi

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

# Its stack rebased onto the indexed revision (see the top), as firefox-try's
# pushes are.
echo "Performing semantic::rebase step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
IMPORT_REV=$HEAD_REV
IMPORT_REVS=$PUSH_REVS
ALSO_REBASED=""
REBASED=""
if [[ -z "${PUSH_REVS// /}" ]]; then
    echo "ERROR: It has no commits of its own, so it has no semantic analysis."
elif REBASED=$(PUSH_REVS="$PUSH_REVS" "$MOZSEARCH_PATH/scripts/rebase-try-push.sh" "$GIT_ROOT" "$NAME" "$HEAD_REV"); then
    # (The revisions the push has which the indexed revision doesn't: more
    # than its stack's, if it's on a newer revision of its branch.)
    if (( $(git -C "$GIT_ROOT" rev-list --count "$HEAD_REV" --not HEAD) > $(wc -w <<< "$PUSH_REVS") )); then
        IMPORT_REV=$REBASED
        IMPORT_REVS=$(git -C "$GIT_ROOT" rev-list --reverse "HEAD..$REBASED" | tr '\n' ' ')
    elif [[ "$REBASED" != "$HEAD_REV" ]]; then
        ALSO_REBASED=1
    fi
else
    echo "ERROR: Its stack's changes conflict with the indexed revision's, so it has no semantic analysis (which would be of its branch's changes since the indexed revision too)."
    REBASED=""
fi

echo "Performing try-import::history step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
PUSH_REVS="$IMPORT_REVS" "$MOZSEARCH_PATH/scripts/import-try-push.sh" \
    "$GIT_ROOT" "$HISTORY_ROOT" "$GIT_BRANCH" "$NAME" "$IMPORT_REV" "$MAX_REVISIONS" \
    "$HISTORY_CONFIG" 7>&-
flock -u 7

if [[ -n "$REBASED" ]]; then
    if [[ $PHASE == history ]]; then
        # (Its predicted cost: its clang plugin's translation units, if it
        # changes the plugin; see analyze-try.sh.)
        TUS=0
        if git -C "$GIT_ROOT" diff --name-only HEAD "$REBASED" | grep -q '^clang-plugin/'; then
            TUS=$(git -C "$GIT_ROOT" ls-tree -r --name-only "$REBASED" clang-plugin | grep -c '\.cpp$' || true)
        fi
        mkdir -p "$(dirname "$SEMANTIC_STATE")"
        printf 'REBASED=%q\nALSO_REBASED=%q\nTUS=%q\n' "$REBASED" "$ALSO_REBASED" "$TUS" > "$SEMANTIC_STATE.tmp"
        mv "$SEMANTIC_STATE.tmp" "$SEMANTIC_STATE"
        echo "Its semantic analysis is left for its semantic phase: $TUS translation units."
    else
        semantic_phase
    fi
fi
