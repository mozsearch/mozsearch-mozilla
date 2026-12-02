#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# No arguments needed to this script. It just needs $CONFIG_REPO
# and $MOZSEARCH_PATH defined in the environment.  A tree can index fewer
# platforms' analyses than all of them with GECKO_PLATFORMS (ex: firefox-try,
# only linux64), which fetch-tc-artifacts.sh also takes.

# Process the downloads for each platform in parallel
echo "Performing build::process-tc-artifacts step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
echo "${GECKO_PLATFORMS:-linux64 linux64-opt macosx64 macosx64-aarch64 macosx64-aarch64-opt win64 win64-opt android-armv7 android-aarch64 ios}" | tr " " "\n" |
parallel --halt now,fail=1 "$CONFIG_REPO/firefox-shared/process-tc-artifacts.sh {}"

# And the platforms whose Java and Kotlin alone a tree indexes (ex:
# firefox-try's android-aarch64; see process-java-artifacts.sh).
for PLATFORM in ${GECKO_JAVA_PLATFORMS:-}; do
    "$CONFIG_REPO/firefox-shared/process-java-artifacts.sh" "$PLATFORM"
done

# Combine the per-platform list files
cat generated-files-*.list > generated-files.list
cat analysis-files-*.list > analysis-files.list
cat analysis-dirs-*.list > analysis-dirs.list

# Special case: xptdata.cpp is a giant file and is different for each platform, but
# the differences are not particularly relevant so let's just keep the Linux one.
echo "Performing build::rm-xptdata step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
for PLATFORM in linux64-opt macosx64 macosx64-aarch64 macosx64-aarch64-opt win64 win64-opt android-armv7 android-aarch64; do
    rm -f generated-${PLATFORM}/xpcom/reflect/xptinfo/xptdata.cpp
    rm -f analysis-${PLATFORM}/__GENERATED__/xpcom/reflect/xptinfo/xptdata.cpp
done

# For each generated file, if all platforms generated the same thing (or didn't
# generate the file at all due to being a platform-specific feature), copy it to
# the merged objdir.
echo "Performing build::collapse-generated-files step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
# (One process for all of them: see collapse-generated-files.py.)
sort generated-files.list | uniq | $CONFIG_REPO/firefox-shared/collapse-generated-files.py

# Finally, merge the analysis files for the non-generated source files. All the files
# are going to be listed in the analysis-files.list, possibly duplicated across
# platforms, so we deduplicate the filenames and merge each filename across platforms.
echo "Performing build::merge-analyses step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
sort analysis-dirs.list | uniq | sed -e 's#^#analysis/#' | xargs -r -d '\n' mkdir -p
# (Each merge-analyses process merges a chunk of the files, each from the
# analysis-* directories which have it, into analysis/: starting one per file,
# ~250k for firefox, was most of the step's time.)
# (With the aliases of the identical generated files' location-hashed symbols,
# ex: their macros', which collapse-generated-files.py found: a symbol per
# platform of one definition, as the clang plugin's hashes of generated files'
# locations include the platform; see its ALIASES.)
ALIASES_ARGS=
if [ -s generated-symbol-aliases.tsv ]; then
    ALIASES_ARGS="--aliases generated-symbol-aliases.tsv"
fi
sort analysis-files.list | uniq | parallel --pipe -N 500 --halt now,fail=1 "RUST_LOG=info merge-analyses $ALIASES_ARGS --batch analysis"

# Delete the generated-* and analysis-* directories, but retain the tarballs
# for ease of investigation.  (The tarballs are still available from taskcluster
# though, and fetch-tc-artifcats.sh knows how to re-fetch them, so if we don't
# want to waste the space, we could just make it easier to re-fetch them so
# there's a one-liner in mozsearch's `docs/aws.md`.)
#
# But a tree whose try pushes' analysis merges each platform's, as the tree's
# is merged (GECKO_KEEP_PLATFORM_ANALYSES, a directory; ex: firefox-try's, see
# semantic/analyze.sh's merge step) keeps each platform's analysis there,
# gzipped (<platform>/<path>.gz): a push's tip of a file is its own analysis
# for the platforms whose deltas compiled it, and the platforms' others.
if [ -n "${GECKO_KEEP_PLATFORM_ANALYSES:-}" ]; then
    echo "Performing build::keep-platform-analyses step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
    rm -rf "$GECKO_KEEP_PLATFORM_ANALYSES"
    mkdir -p "$GECKO_KEEP_PLATFORM_ANALYSES"
    for PLATFORM in ${GECKO_PLATFORMS:-}; do
        if [ -d "analysis-$PLATFORM" ]; then
            mv "analysis-$PLATFORM" "$GECKO_KEEP_PLATFORM_ANALYSES/$PLATFORM"
            find "$GECKO_KEEP_PLATFORM_ANALYSES/$PLATFORM" -type f ! -name '*.gz' -print0 |
                xargs -0 -r -P "$(nproc)" -n 500 gzip
        fi
    done
fi
echo "Performing build::rm-generated-and-analysis step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
rm -rf generated-*/
rm -rf analysis-*/
