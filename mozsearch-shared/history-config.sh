# (Sourced by setup.sh and import-try.sh.)  HISTORY_CONFIG, the tree's history
# configuration (see mozsearch's tools/src/hyperblame/history_config.rs): its
# config directory's history/, if it has one (ex: phabricator's), else that
# of mozsearch's own tests' tree of mozsearch (tests/searchfox/history, which
# mozsearch's master doesn't have), for mozsearch's own trees.  The same for
# the setup's history and the try imports', whose revisions are its
# descendants.

HISTORY_CONFIG=$CONFIG_REPO/$TREE_NAME/history
if [ ! -d "$HISTORY_CONFIG" ]; then
    HISTORY_CONFIG=$MOZSEARCH_PATH/tests/searchfox/history
fi
