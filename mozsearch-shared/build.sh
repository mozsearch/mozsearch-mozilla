#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# The build of a tree of mozsearch's own repository (see setup.sh), as
# config1's mozsearch tree's (../mozsearch/build): its clang plugin, compiled
# with the indexer, for its C++ analysis; its Python, with scip-python; and its
# tools' Rust, with rust-analyzer (into the index, as the tree's
# `scip_subtrees` say).

echo "Performing build::indexer-setup step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"

# The indexer's clang flags.
$MOZSEARCH_PATH/scripts/indexer-setup.py > $INDEX_ROOT/config
. $INDEX_ROOT/config

rm -rf $OBJDIR
mkdir -p $OBJDIR

echo "Performing build::make step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"

mkdir -p $OBJDIR/clang-plugin
cd $OBJDIR/clang-plugin

CLANG_PLUGIN_DIR=$FILES_ROOT/clang-plugin
# (A VPATH finds the sources from the objdir; CC and CXX carry the indexer's
# flags; and the build mustn't overwrite the indexer's own plugin, at
# MOZSEARCH_CLANG_PLUGIN_DIR.)
env -u MOZSEARCH_CLANG_PLUGIN_DIR make -f $CLANG_PLUGIN_DIR/Makefile VPATH=$CLANG_PLUGIN_DIR CC="$CC" CXX="$CXX"

echo "Performing build::scip-python step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"

cd $FILES_ROOT
scip-python index --show-progress-rate-limit 0 --project-name python --output python.scip
mv python.scip $INDEX_ROOT

echo "Performing build::rust-analyzer step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"

cd $FILES_ROOT
rust-analyzer scip tools
mv index.scip $INDEX_ROOT/rust.scip
