#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# lrv's crate (the copy of its checkout which ../mozsearch-shared/build-scip.sh
# runs rust-analyzer in), without its git (or jj) metadata: lrv's build.rs
# builds its web bundle (`npm install`, `npm run build:web`) when its crate
# has a .git or .jj directory, as a checkout does (a crates.io package ships
# the bundle instead), which an indexer shouldn't run (npm's install scripts,
# and the network), and rust-analyzer doesn't need (the bundle is only
# embedded, by rust-embed).  Its pull requests' analyses' copies are git
# archives, without either (see ../mozsearch-shared/analyze-try.sh).
#
# Usage: rust-prepare.sh CRATE

rm -rf "$1/.git" "$1/.jj"
