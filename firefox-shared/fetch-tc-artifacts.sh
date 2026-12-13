#!/usr/bin/env bash

set -x # Show commands
set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

if [ $# -lt 3 -o $# -gt 4 ]; then
    echo "Usage: $0 <revision-tree> <hg-rev> <pre-existing-hg-rev>"
    echo " e.g.: $0 mozilla-central 588208caeaf863f2207792eeb1bd97e6c8fceed4 ''"
    exit 1
fi

REVISION_TREE=$1
# NOTE: This script doesn't distinguish between git vs hg revisions.
#       The commit hash is used only as a part of URL, and the semantics
#       depends on the automation configuration of each tree.
INDEXED_HG_REV=$2
PREEXISTING_HG_REV=$3

INDEX_NAME="gecko"
if echo $REVISION_TREE | grep enterprise > /dev/null; then
    INDEX_NAME="enterprise"
fi

# Allow caller to override what we use to download, but
# have a sane default:
# -s AKA --silent: No progress or error messages unless...
# -S AKA --show-error: Show an error message despite --silent
# -f AKA --fail: Emit nothing to standard out on server errors (which would
#                usually be a boring HTML page), returning error code 22.
# -L AKA --location: Follow redirects (using the "Location" header)
#
# Want it to be an optional call that doesn't fail the build if the file isn't
# there?  Then try:
# ${CURL} url -o outut-location || true
#
# --retry 5: Retry transient failures (timeouts, and HTTP 408, 429 and 5xx
# responses, but not, ex, 404s, which optional artifacts' downloads expect),
# with exponential backoff: on 2026-12-13, Taskcluster answered one of
# firefox-try's downloads (its android-aarch64 distinclude.map) with a 503,
# which, as a setup's failure does, stopped config8's whole indexer.
CURL=${CURL:-"curl -SsfL --compressed --retry 5"}

warn() { echo "WARNING: $*"; }

# Try suffixes .zst, .gz, and bare; decompress via bsdtar (handles any format).
# Returns 1 if not found, 2 if decompression failed.
download_artifact() {
    local url_base="$1"
    local outfile="$2"
    local tmpfile
    tmpfile=$(mktemp)
    trap "rm -f '${tmpfile}'" RETURN

    if ${CURL} "${url_base}.zst" -o "${tmpfile}"; then
        unzstd < "${tmpfile}" > "${outfile}" || { warn "Failed to decompress ${url_base}"; return 2; }
    elif ${CURL} "${url_base}.gz"  -o "${tmpfile}"; then
        gunzip < "${tmpfile}" > "${outfile}" || { warn "Failed to decompress ${url_base}"; return 2; }
    elif ${CURL} "${url_base}" -o "${tmpfile}"; then
        mv "${tmpfile}" "${outfile}"
    else
        return 1
    fi
}

# Extract allFunctions.txt from the hazardIntermediates bundle.
fetch_all_functions_from_bundle() {
    local haz_url="$1"
    local tmpfile
    tmpfile=$(mktemp)
    trap "rm -f '${tmpfile}'" RETURN

    if ${CURL} "${haz_url}/hazardIntermediates.tar.zst" -o "${tmpfile}" ||
       ${CURL} "${haz_url}/hazardIntermediates.tar.gz"  -o "${tmpfile}"; then
        tar xf "${tmpfile}" --no-anchored allFunctions.txt || \
            warn "Unable to extract allFunctions.txt from hazardIntermediates."
    fi
}

# Rewrite REVISION to be a specific revision in case the "latest" pointer changes while
# we're in the midst of downloading stuff. Using a specific revision id is safer.
REVISION="${REVISION_TREE}.revision.${INDEXED_HG_REV}"

pushd $INDEX_ROOT

if [[ -n $PREEXISTING_HG_REV && $PREEXISTING_HG_REV != $INDEXED_HG_REV ]]; then
    echo "New hg revision $INDEXED_HG_REV doesn't match pre-existing hg revision $PREEXISTING_HG_REV, deleting old artifacts..."
    # (No longer downloaded, but older indexes may have it.)
    rm -f bugzilla-components.json
    rm -f *.mozsearch-index.zip
    rm -f *.mozsearch-rust.zip
    rm -f *.mozsearch-rust-stdlib.zip
    rm -f *.mozsearch-scip-index.zip
    rm -f *.mozsearch-java-index.zip
    rm -f *.generated-files.tar.gz
    rm -f *.distinclude.map
    rm -f *.test-files.map
    rm -f *.packaged.list
    rm -f *.chrome-map.json
    rm -f gcFunctions.txt
    rm -f gcFunctions.txt.gz
    rm -f allFunctions.txt
    rm -f allFunctions.txt.gz
fi

# Download the test information and the artifacts from each platform that
# we're indexing. But do them in parallel by emitting all the curl commands into
# a file and then feeding it to GNU parallel.
echo "Performing setup::fetch-tc-artifacts-create-list step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"

TC_TASK="https://firefox-ci-tc.services.mozilla.com/api/index/v1/task"
TC_REV_PREFIX="${TC_TASK}/${INDEX_NAME}.v2.${REVISION}"
TC_LATEST_PREFIX="${TC_TASK}/${INDEX_NAME}.v2.${REVISION_TREE}.latest"

# (Files' Bugzilla components come from the tree's moz.build files, see
# mozsearch's tools/src/bin/metadata-analyze.rs, not the source-bugzilla-info
# task's components-normalized.json.)
echo "${CURL} ${TC_REV_PREFIX}.source.test-info-all/artifacts/public/test-info-all-tests.json -o test-info-all-tests.json || true" > downloads.lst
# CI results of the xpcshell and mochitest tests over the last 21 days, as shown
# on https://tests.firefox.dev/, summarized by mozsearch's
# scripts/summarize-test-results.py.  These jobs run nightly on mozilla-central
# only, so other trees will not have them.
echo "${CURL} ${TC_LATEST_PREFIX}.source.test-info-xpcshell-timings/artifacts/public/xpcshell-issues.json -o xpcshell-issues.json || true" >> downloads.lst
echo "${CURL} ${TC_LATEST_PREFIX}.source.test-info-mochitest-timings/artifacts/public/mochitest-issues.json -o mochitest-issues.json || true" >> downloads.lst
# Right now the WPT metadata job explicitly only runs when files it is interested
# in have changed.  So if we can't find the specific revision of interest, let's
# just fail over to latest.  Because this is per-tree, there ideally shouldn't
# be insane inconsistencies.
echo "${CURL} ${TC_REV_PREFIX}.source.source-wpt-metadata-summary/artifacts/public/summary.json -o wpt-metadata-summary.json || \
      ${CURL} ${TC_LATEST_PREFIX}.source.source-wpt-metadata-summary/artifacts/public/summary.json -o wpt-metadata-summary.json || true" >> downloads.lst
# WPT MANIFEST.json files generated via
# https://searchfox.org/mozilla-central/source/taskcluster/ci/source-test/wpt-manifest.yml
#
# Similar to the WPT metadata jobs above, these currently only get built on changes,
# but it turns out we just aren't setting dependencies correctly in our taskcluster
# m-c jobs, so we can address this.
#
# Note that these end up in a tarball and we need to extract these, etc.
echo "${CURL} ${TC_REV_PREFIX}.source.manifest-upload/artifacts/public/manifests.tar.gz -o wpt-manifests.tar.gz || \
      ${CURL} ${TC_LATEST_PREFIX}.source.manifest-upload/artifacts/public/manifests.tar.gz -o wpt-manifests.tar.gz || true" >> downloads.lst

# Firefox Source Docs trees.
echo "${CURL} ${TC_LATEST_PREFIX}.source.doc-generate/artifacts/public/trees.json -o doc-trees.json || true" >> downloads.lst

HAZ_URL="${TC_REV_PREFIX}.firefox.browser-haz-debug/artifacts/public/build"

# (A tree can index fewer platforms; see GECKO_PLATFORMS in
# process-gecko-analysis.sh.)
for PLATFORM in ${GECKO_PLATFORMS:-linux64 linux64-opt macosx64 macosx64-aarch64 macosx64-aarch64-opt win64 win64-opt android-armv7 android-aarch64 ios}; do
    case "${PLATFORM}" in
        *-opt)
            TC_PLATFORM=$(echo $PLATFORM | sed -e 's/-opt$//')
            VARIANT=opt
            ;;
        *)
            TC_PLATFORM=${PLATFORM}
            VARIANT=debug
            ;;
    esac

    TC_PREFIX="${TC_REV_PREFIX}.firefox.${TC_PLATFORM}-searchfox-${VARIANT}/artifacts/public/build"
    # First check that the searchfox job exists for the platform and revision we want. Otherwise emit a warning and skip it. This
    # file is small so it's cheap to download as a check that the analysis data for the platform exists.
    #
    # Also check for moz_source_stamp, to handle tasks that exists but failed. We rely on this field for resolve-gecko-revs.sh already.
    if ! (${CURL} "${TC_PREFIX}/target.json" | grep moz_source_stamp); then
        LOG_LEVEL="WARNING"
        if [ ${PLATFORM} = "linux64-opt" -o ${PLATFORM} = "ios" -o ${PLATFORM} = "macosx64-aarch64" -o ${PLATFORM} = "macosx64-aarch64-opt" -o ${PLATFORM} = "win64-opt" -o ${PLATFORM} = "android-armv7" -o ${PLATFORM} = "android-aarch64" ]; then
            LOG_LEVEL="INFO"
        fi
        echo "${LOG_LEVEL}: Unable to find analysis for $PLATFORM for hg rev $INDEXED_HG_REV; skipping analysis merge step for this platform."
        continue
    fi

    if [ -f "${PLATFORM}.mozsearch-index.zip" ]; then
        echo "Found pre-existing ${PLATFORM}.mozsearch-index.zip tarball, skipping re-download of this platform."
        continue
    fi

    # C++ analysis
    echo "${CURL} ${TC_PREFIX}/target.mozsearch-index.zip -o ${PLATFORM}.mozsearch-index.zip" >> downloads.lst
    # Rust save-analysis files
    echo "${CURL} ${TC_PREFIX}/target.mozsearch-rust.zip -o ${PLATFORM}.mozsearch-rust.zip || true" >> downloads.lst
    # Rust stdlib src and analysis data
    echo "${CURL} ${TC_PREFIX}/target.mozsearch-rust-stdlib.zip -o ${PLATFORM}.mozsearch-rust-stdlib.zip || true" >> downloads.lst
    # Rust scip files
    if [[ -n "${SCIP_OPTIONAL:-}" ]]; then
        # ESR 102 doesn't have these files, so let it be optional there.
        echo "${CURL} ${TC_PREFIX}/target.mozsearch-scip-index.zip -o ${PLATFORM}.mozsearch-scip-index.zip || true" >> downloads.lst
    else
        echo "${CURL} ${TC_PREFIX}/target.mozsearch-scip-index.zip -o ${PLATFORM}.mozsearch-scip-index.zip" >> downloads.lst
    fi
    # Java scip files, only android builds will have one, so make it optional
    echo "${CURL} ${TC_PREFIX}/target.mozsearch-java-index.zip -o ${PLATFORM}.mozsearch-java-index.zip || true" >> downloads.lst
    # Generated sources tarballs
    echo "${CURL} ${TC_PREFIX}/target.generated-files.tar.gz -o ${PLATFORM}.generated-files.tar.gz" >> downloads.lst
    # Manifest for dist/include entries
    echo "${CURL} ${TC_PREFIX}/target.mozsearch-distinclude.map -o ${PLATFORM}.distinclude.map" >> downloads.lst
    # Manifest for the tests the build's moz.build files register (their
    # manifests, tests and support files), for files' platforms; builds
    # before they uploaded it don't have one.
    echo "${CURL} ${TC_PREFIX}/target.mozsearch-test-files.map -o ${PLATFORM}.test-files.map || true" >> downloads.lst
    # Mapping from chrome:// and resource:// URLs.
    echo "${CURL} ${TC_PREFIX}/chrome-map.json -o ${PLATFORM}.chrome-map.json || true" >> downloads.lst
done # end PLATFORM loop

# Platforms whose Java and Kotlin index alone is indexed, besides
# GECKO_PLATFORMS' (ex: firefox-try's android-aarch64; see
# process-java-artifacts.sh).
for PLATFORM in ${GECKO_JAVA_PLATFORMS:-}; do
    TC_PREFIX="${TC_REV_PREFIX}.firefox.${PLATFORM}-searchfox-debug/artifacts/public/build"
    if [ -f "${PLATFORM}.mozsearch-java-index.zip" ]; then
        echo "Found pre-existing ${PLATFORM}.mozsearch-java-index.zip, skipping its re-download."
        continue
    fi
    echo "${CURL} ${TC_PREFIX}/target.mozsearch-java-index.zip -o ${PLATFORM}.mozsearch-java-index.zip || true" >> downloads.lst
done

# Do the downloads
echo "Performing setup::fetch-tc-artifacts-download step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
parallel --halt now,fail=1 < downloads.lst

# Clean out any artifacts left over from previous runs
echo "Performing setup::fetch-tc-artifacts-cleanup step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
rm -rf analysis && mkdir -p analysis
rm -rf objdir && mkdir -p objdir

# Extract the WPT MANIFEST.json files and rename them if we have them.
echo "Performing setup::fetch-tc-artifacts-extract step for $TREE_NAME : $(date +"%Y-%m-%dT%H:%M:%S%z")"
if [[ -f wpt-manifests.tar.gz ]]; then
    mkdir manifest-extract
    pushd manifest-extract
    tar xvzf ../wpt-manifests.tar.gz
    mv meta/MANIFEST.json ../wpt-manifest.json || true
    mv mozilla/meta/MANIFEST.json ../wpt-mozilla-manifest.json || true
    popd
    rm -rf manifest-extract
fi

# Download hazard analysis artifacts, handling any compression format.
download_artifact "${HAZ_URL}/gcFunctions.txt" gcFunctions.txt || true
rc=0
download_artifact "${HAZ_URL}/allFunctions.txt" allFunctions.txt || rc=$?
if [ $rc -eq 1 ]; then
    fetch_all_functions_from_bundle "${HAZ_URL}" || true
fi

popd
