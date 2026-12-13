# History configuration for the reviewer-selector tree

This directory is passed to `build-syntax-token-tree` by
`../../mozsearch-shared/setup.sh` (and by `import-try.sh`, for its pull
requests; see `history-config.sh`).  Each `revs/<rev>.toml` file decorates
the source revision it's named after; its `attributes` (in `.gitattributes`
syntax) apply to that revision and all of its descendants until another note
provides attributes.  An optional `config.toml` can provide settings for the
whole history, like a `start` revision.  See mozsearch's
`tools/src/hyperblame/history_config.rs` for details.  It has none yet: every
file is tokenized as its path says.

Changing a note that applies to already processed revisions (or the start
revision) requires regenerating the history from the earliest affected
revision; `build-syntax-token-tree` refuses to run until then.
