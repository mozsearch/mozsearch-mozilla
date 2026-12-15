#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# A pull request's (or git push's) semantic analysis, for a tree of
# mozsearch's own repository, or of another GitHub repository like it (see
# setup.sh; ex: config8's code review trees; see import-try.sh, which runs
# this, and mozsearch's tools/src/try_delta.rs), as firefox-try's of its try
# pushes (see ../firefox-shared/semantic/analyze.sh): its stack rebased onto the
# indexed revision (REBASED; see mozsearch's scripts/rebase-try-push.sh),
# analyzed as build.sh and the indexing analyze the tree, for the files whose
# analysis it can change:
# - Its clang plugin's C++, if it changes any of the plugin's files: all of
#   the plugin's translation units (a few; the tree's build compiles them in
#   37 s), compiled with the indexer's plugin, the web server's (see
#   mozsearch's flake.nix's serverPackages), which is the deployed
#   mozsearch's, as the indexer's is (not the push's).
# - Its tools' Rust, by rust-analyzer: the files it changes and the tree's
#   files using their symbols (see mozsearch's try-rust-files and
#   scripts/try-analyze-rust.sh), as the tree's `rust` SCIP subtree.
# - Its Python, by scip-python: the files it changes, with pyright's defaults,
#   as the tree's (see mozsearch's scripts/try-analyze-python.sh).
# - Its PHP, by php-indexer, if the tree's config directory analyzes it (ex:
#   phabricator's php-analyze.sh): the PHP files it changes.
# - Its TypeScript and JS, by scip-typescript, if the tree's config directory
#   lists its projects (typescript-projects.sh; ex: lando's; see
#   build-scip.sh): the files it changes (see mozsearch's
#   scripts/try-analyze-typescript.sh), before its web analyses, which leave
#   those out.
# - Its web analyses (its JS's, pages' and stylesheets') and the rest of its
#   files', and its analysis' URLs and GC, as the tree's (see mozsearch's
#   scripts/try-analyze-web.sh and try-analyze-rest.sh).
# And its semantic delta, built from that analysis (build-try-delta).  Its
# steps are "semantic::" steps, which the push's page names if one fails
# (see try_import's `semantic_failure`).
#
# In the tree's workspace for them, INDEX_ROOT/try-semantic, one push at a
# time (its lock): its files (the push's, with its submodules', from the
# tree's checkout's), its objdir, and cargo's target directory for
# rust-analyzer, which builds the tools' build scripts and procedural macros
# there: the first push's after each index (with its crates, if cargo doesn't
# have them), and later ones' reused.  With up to 8 of the cores, beside
# firefox-try's analyses (see ../firefox-shared/semantic/analyze.sh's JOBS).
#
# Usage: analyze-try.sh NAME REBASED, with try_import's hook environment.

NAME=$1
REBASED=$2
# (The tree's, before the C++ build's environment replaces it.)
TREE_INDEX_ROOT=$INDEX_ROOT
WS=$TREE_INDEX_ROOT/try-semantic
JOBS=$(nproc)
JOBS=$(( JOBS >= 16 ? 8 : (JOBS > 1 ? JOBS / 2 : 1) ))

mkdir -p "$WS"
# (Without symlinks, as rust-analyzer's root is its working directory's, by
# getcwd, which the paths it's given must be under.)
WS=$(cd "$WS" && pwd -P)
FILES=$WS/files
OBJ=$WS/objdir
WORK=$WS/push
TIP=$WORK/tip
exec 8> "$WS.lock"
flock 8

echo "Performing semantic::checkout step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
rm -rf "$FILES" "$OBJ" "$WORK"
mkdir -p "$FILES" "$OBJ" "$TIP"
git -C "$GIT_ROOT" archive "$REBASED" | tar -x -C "$FILES"
# (Its submodules, which git archive leaves out, at its commits of them, from
# the tree's checkout's, fetched if they don't have them: ex: tools'
# ipdl_parser crate, without which its Cargo workspace doesn't load.)
git -C "$GIT_ROOT" ls-tree -r "$REBASED" | awk '$2 == "commit" { print $3, $4 }' |
    while read -r COMMIT SUBMODULE; do
        if ! git -C "$GIT_ROOT/$SUBMODULE" cat-file -e "$COMMIT^{commit}" 2>/dev/null; then
            git -C "$GIT_ROOT/$SUBMODULE" fetch -q --no-tags origin "$COMMIT" ||
                { echo "WARNING: Its submodule $SUBMODULE's commit $COMMIT isn't there."; continue; }
        fi
        mkdir -p "$FILES/$SUBMODULE"
        git -C "$GIT_ROOT/$SUBMODULE" archive "$COMMIT" | tar -x -C "$FILES/$SUBMODULE"
    done
git -C "$GIT_ROOT" diff --name-only HEAD "$REBASED" > "$WORK/changed.lst"

# Its clang plugin's C++, if it changes the plugin, as build.sh compiles it,
# in a shell of its own (whose CC and CXX, the indexer's, aren't the rest's;
# ex: rust-analyzer's build scripts compile C).  If it doesn't compile, its
# C++ isn't analyzed (rather than partly, whose missing records would be
# removals).
if grep -q '^clang-plugin/' "$WORK/changed.lst"; then
    echo "Performing semantic::build step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    PLUGIN_DIR=${MOZSEARCH_CLANG_PLUGIN_DIR:-/nix/var/nix/profiles/default/lib}
    if [ ! -f "$PLUGIN_DIR/libclang-index-plugin.so" ]; then
        echo "WARNING: The web server has no indexer plugin ($PLUGIN_DIR/libclang-index-plugin.so), so the push's C++ isn't analyzed."
    # (Its directories first, which its objects don't depend on.)
    elif (
        mkdir -p "$WORK/cpp" "$OBJ/clang-plugin" &&
            INDEX_ROOT=$WORK/cpp FILES_ROOT=$FILES OBJDIR=$OBJ MOZSEARCH_CLANG_PLUGIN_DIR=$PLUGIN_DIR \
                "$MOZSEARCH_PATH/scripts/indexer-setup.py" > "$WORK/cpp/config" &&
            . "$WORK/cpp/config" &&
            cd "$OBJ/clang-plugin" &&
            env -u MOZSEARCH_CLANG_PLUGIN_DIR make -f "$FILES/clang-plugin/Makefile" \
                VPATH="$FILES/clang-plugin" CC="$CC" CXX="$CXX" dirs &&
            env -u MOZSEARCH_CLANG_PLUGIN_DIR make -j "$JOBS" -f "$FILES/clang-plugin/Makefile" \
                VPATH="$FILES/clang-plugin" CC="$CC" CXX="$CXX"
    ); then
        # (Its records' absolute paths, in lambdas' and anonymous types'
        # names, are its checkout's, which the tree's are of its own
        # (FILES_ROOT): as the tree's, so that only what the push changes
        # differs.)
        if [ -d "$WORK/cpp/analysis" ]; then
            find "$WORK/cpp/analysis" -type f -exec sed -i "s#$FILES/#$FILES_ROOT/#g" {} +
            cp -a "$WORK/cpp/analysis/." "$TIP/"
        fi
    else
        echo "WARNING: The push's clang plugin didn't compile, so its C++ isn't analyzed."
    fi
fi

# Its Rust: rust-analyzer's index of the files whose analysis it can change,
# as build.sh's of the tools (its paths absolute, as rust-analyzer's root is
# the tools', whose files the list's paths aren't relative to), with cargo's
# jobs and rust-analyzer's threads limited too.
# (Only for a tree with a `rust` SCIP subtree, whose index has its Rust's
# analysis: not, ex, lando's.)
echo "Performing semantic::rust step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
if [ -n "$(jq -r --arg tree "$TREE_NAME" '.trees[$tree].scip_subtrees.rust // empty' "$CONFIG_FILE")" ]; then
    try-rust-files "$CONFIG_FILE" "$TREE_NAME" "$FILES" "$WORK/changed.lst" > "$WORK/rust-files"
else
    echo "The tree's Rust isn't analyzed."
    : > "$WORK/rust-files"
fi
# (mozsearch's, the first on PATH which isn't rustup's proxy, which
# ~/.cargo/bin has before the nix profile's on the web servers; see
# ../firefox-shared/semantic/analyze.sh.)
RUST_ANALYZER=""
for CANDIDATE in $(type -aP rust-analyzer); do
    if [[ "$(basename "$(realpath "$CANDIDATE")")" != rustup ]]; then
        RUST_ANALYZER=$CANDIDATE
        break
    fi
done
if [ -s "$WORK/rust-files" ] && [ -z "$RUST_ANALYZER" ]; then
    echo "WARNING: There's no rust-analyzer but rustup's proxy, so the push's Rust isn't analyzed."
elif [ -s "$WORK/rust-files" ]; then
    RUST_ROOT=$(jq -r --arg tree "$TREE_NAME" '.trees[$tree].scip_subtrees.rust.subtree_root // ""' "$CONFIG_FILE")
    sed "s#^#$FILES/#" "$WORK/rust-files" > "$WORK/rust-files.abs"
    # (As build-scip.sh prepares a crate, ex: phabricator's grammar
    # dependency, in the push's files, which are a copy.)
    if [ -x "$CONFIG_REPO/$TREE_NAME/rust-prepare.sh" ]; then
        "$CONFIG_REPO/$TREE_NAME/rust-prepare.sh" "$FILES/$RUST_ROOT" ||
            echo "WARNING: rust-prepare.sh failed for the push's Rust crate."
    fi
    printf '{ "rust-analyzer.server.extraEnv": { "CARGO_TARGET_DIR": "%s" } }\n' "$WS/cargo-target" \
        > "$WORK/rust-analyzer.json"
    if (cd "$FILES" && CARGO_BUILD_JOBS=$JOBS CARGO_TARGET_DIR=$WS/cargo-target \
            "$RUST_ANALYZER" scip "./$RUST_ROOT" --config-path "$WORK/rust-analyzer.json" \
            --num-threads "$JOBS" --only-files "$WORK/rust-files.abs" --output "$WORK/rust.scip") \
            > "$WORK/rust-analyzer.log" 2>&1; then
        "$MOZSEARCH_PATH/scripts/try-analyze-rust.sh" "$CONFIG_FILE" "$TREE_NAME" "$FILES" \
            "$WORK/rust.scip" "$WORK/rust-files" "$TIP"
    else
        tail -5 "$WORK/rust-analyzer.log"
        echo "WARNING: rust-analyzer failed for the push's Rust, so it isn't analyzed."
    fi
fi

# Its Python, as the tree's (scip-python, with the configuration its config
# directory's python-configs.sh writes for the push's files, if it has one
# (see build-scip.sh), or else pyright's defaults).
echo "Performing semantic::python step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
if [ -x "$CONFIG_REPO/$TREE_NAME/python-configs.sh" ]; then
    "$CONFIG_REPO/$TREE_NAME/python-configs.sh" "$FILES"
    mv "$FILES/__searchfox_pyright.json" "$WORK/pyrightconfig.json"
else
    echo '{}' > "$WORK/pyrightconfig.json"
fi
"$MOZSEARCH_PATH/scripts/try-analyze-python.sh" "$CONFIG_FILE" "$TREE_NAME" "$FILES" \
    "$WORK/changed.lst" "$TIP" "$WORK/pyrightconfig.json" ||
    echo "WARNING: The push's Python analysis failed."

# Its PHP, as the tree's, if its config directory analyzes it (see
# ../phabricator/php-analyze.sh): the PHP files it changes, with all of its
# files in the symbol table.
if [ -x "$CONFIG_REPO/$TREE_NAME/php-analyze.sh" ]; then
    echo "Performing semantic::php step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    { grep -E '\.(php|phtml)$' "$WORK/changed.lst" || true; } | while read -r FILE; do
        if [ -f "$FILES/$FILE" ]; then echo "$FILE"; fi
    done > "$WORK/php-files"
    if [ -s "$WORK/php-files" ]; then
        "$CONFIG_REPO/$TREE_NAME/php-analyze.sh" "$FILES" "$TIP" "$WORK/php-files" ||
            echo "WARNING: The push's PHP analysis failed."
    fi
fi

# Its TypeScript and JS, as the tree's (see build-scip.sh), if it has them.
if [ -x "$CONFIG_REPO/$TREE_NAME/typescript-projects.sh" ]; then
    echo "Performing semantic::typescript step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    mkdir -p "$WORK/typescript-config"
    "$CONFIG_REPO/$TREE_NAME/typescript-projects.sh" "$FILES" "$WORK/typescript-config" \
        > "$WORK/typescript-projects"
    "$MOZSEARCH_PATH/scripts/try-analyze-typescript.sh" "$CONFIG_FILE" "$TREE_NAME" "$FILES" \
        "$WORK/typescript-projects" "$WORK/changed.lst" "$TIP" ||
        echo "WARNING: The push's TypeScript analysis failed."
fi

# Its web analyses, as the tree's: its JS's and pages' markup's, and its
# stylesheets'.
echo "Performing semantic::web step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
JS_ENVIRONMENTS_JOBS=$JOBS "$MOZSEARCH_PATH/scripts/try-analyze-web.sh" "$CONFIG_FILE" "$TREE_NAME" \
    "$TREE_INDEX_ROOT" "$FILES" "$WORK/changed.lst" "$TIP"

# And the rest of its analyses, as the tree's (its IDL's, TOML's, ...), and
# its analysis' URLs and GC.
echo "Performing semantic::rest step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
"$MOZSEARCH_PATH/scripts/try-analyze-rest.sh" "$CONFIG_FILE" "$TREE_NAME" "$TREE_INDEX_ROOT" \
    "$FILES" "$OBJ" "$WORK/changed.lst" "$TIP" ||
    echo "WARNING: The rest of the push's analyses failed."

echo "Performing semantic::delta step for $NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
build-try-delta "$CONFIG_FILE" "$TREE_NAME" "$NAME" "$REBASED" "$TIP" --threads "$JOBS"
rm -rf "$FILES" "$OBJ" "$WORK"
