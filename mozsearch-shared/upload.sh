#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# Upload a tree of mozsearch's own repository's history, as setup.sh updated
# it, for the next indexing to update rather than build from scratch.  (Not
# its repository, which the next setup clones again: the history records its
# commits by their ids, which a clone has the same of.)

echo "Performing upload::history step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"

pushd "$(dirname "$HISTORY_ROOT")"
NAME=$TREE_NAME-history.tar.lz4
tar cf - "$(basename "$HISTORY_ROOT")" | lz4 -f - "$NAME"
aws s3 cp "$NAME" "s3://searchfox.repositories/$NAME" --acl public-read
rm "$NAME"
popd
