#!/bin/bash
#
# Run Sourcery for a given framework, ensuring BITWARDEN_SDK_PATH is set so that
# the SDK SPM package sources in sourcery.yml can be resolved.
#
# Usage: ./Scripts/generate-mocks.sh [BitwardenShared|AuthenticatorShared|BitwardenKit]
#
# Intended to be run as an Xcode build phase script, where $BUILD_DIR and $TARGET_NAME
# are already set in the environment by Xcode. When no framework argument is given,
# TARGET_NAME is used to determine which framework's config to run.
#
# To run standalone, supply BUILD_DIR manually:
#   BUILD_DIR=$(xcodebuild -showBuildSettings \
#     -workspace Bitwarden.xcworkspace -scheme Bitwarden \
#     -disableAutomaticPackageResolution 2>/dev/null \
#     | awk -F ' = ' '/^ *BUILD_DIR = / { sub(/[[:space:]]+$/, "", $2); print $2; exit }') \
#   ./Scripts/generate-mocks.sh
#
# BUILD_DIR = .../DerivedData/Bitwarden-<hash>/Build/Products (regular)
#           = .../DerivedData/Bitwarden-<hash>/Build/Intermediates.noindex/ArchiveIntermediates/... (archive)
# BITWARDEN_SDK_PATH = .../DerivedData/Bitwarden-<hash>/SourcePackages/checkouts/sdk-swift (remote SDK)
#                    = .../sdk-internal/crates/bitwarden-uniffi/swift (local SDK, when LOCAL_SDK=true bootstrap was run)

set -euo pipefail

if [[ ! "$PATH" =~ "/opt/homebrew/bin" ]]; then
    PATH="/opt/homebrew/bin:$PATH"
fi

FRAMEWORK="${1:-${TARGET_NAME:-BitwardenShared}}"
CONFIG="$FRAMEWORK/Sourcery/sourcery.yml"

if [ ! -f "$CONFIG" ]; then
    echo "Error: config not found at $CONFIG"
    exit 1
fi

if [ -z "${BUILD_DIR:-}" ]; then
    echo "⚠️  BUILD_DIR is not set."
    echo "   Run this script from an Xcode build phase, or supply BUILD_DIR manually."
    echo "   See the script header for instructions."
    exit 1
fi

# BUILD_DIR nests at different depths for regular builds vs xcodebuild archive, so
# walk up the directory tree until we find the DerivedData root (contains SourcePackages/).
# When LOCAL_SDK=true bootstrap was run, BITWARDEN_SDK_PATH is injected as an Xcode build
# setting via local-sdk.yml and is already set — skip the search entirely in that case.
export BITWARDEN_SDK_PATH
if [ -z "${BITWARDEN_SDK_PATH:-}" ]; then
    _search_dir="$BUILD_DIR"
    BITWARDEN_SDK_PATH=""
    while [ "$_search_dir" != "/" ]; do
        if [ -d "$_search_dir/SourcePackages/checkouts/sdk-swift" ]; then
            BITWARDEN_SDK_PATH="$_search_dir/SourcePackages/checkouts/sdk-swift"
            break
        fi
        _search_dir="$(dirname "$_search_dir")"
    done

    if [ -z "$BITWARDEN_SDK_PATH" ]; then
        echo "error: Could not locate sdk-swift. Resolve SPM packages (remote) or run build.sh in sdk-internal (local)."
        echo "Remote SDK: checkout under SourcePackages/ — ensure SPM packages are resolved before running Sourcery."
        echo "Local SDK: expected at ../sdk-internal/crates/bitwarden-uniffi/swift — ensure the SDK is built (run build.sh) before running Sourcery."
        exit 1
    fi
fi

echo "BITWARDEN_SDK_PATH: $BITWARDEN_SDK_PATH"

# Skip the Sourcery run when nothing it reads changed since the last successful run (every build ran it before, a
# no-op build spent most of its script phase time here). The inputs are the `sources:` of the config (files and
# directories, so a deleted source file counts as a change), the template and the config itself. The stamp lives in
# the target's temp dir, so a clean build always runs Sourcery. SOURCERY_FORCE=1 forces a run.
STAMP=""
if [ -n "${TARGET_TEMP_DIR:-}" ] && [ "${SOURCERY_FORCE:-0}" != "1" ]; then
    STAMP="$TARGET_TEMP_DIR/sourcery-$FRAMEWORK.stamp"
fi
GENERATED="$FRAMEWORK/Sourcery/Generated/AutoMockable.generated.swift"
if [ -n "$STAMP" ] && [ -f "$STAMP" ] && [ -f "$GENERATED" ]; then
    SOURCERY_DIR="$(dirname "$CONFIG")"
    INPUTS=("$CONFIG" "$SOURCERY_DIR/../../Sourcery/Templates/AutoMockable.stencil")
    SOURCES="$(awk '/^sources:/ { in_sources = 1; next } /^[^[:space:]-]/ { in_sources = 0 }
        in_sources && /^[[:space:]]*-[[:space:]]/ { sub(/^[[:space:]]*-[[:space:]]*/, ""); print }' "$CONFIG")"
    # A here-document, not process substitution: Xcode runs the script phase in sh's POSIX mode.
    while IFS= read -r entry; do
        entry="${entry//\$\{BITWARDEN_SDK_PATH\}/$BITWARDEN_SDK_PATH}"
        case "$entry" in
            /*) INPUTS+=("$entry") ;; # absolute, e.g. the expanded SDK checkout
            *) INPUTS+=("$SOURCERY_DIR/$entry") ;;
        esac
    done <<HEREDOC
$SOURCES
HEREDOC
    CHANGED="$(find "${INPUTS[@]}" \( -type d -o -name '*.swift' -o -name '*.stencil' -o -name '*.yml' \) \
        -not -path '*/Sourcery/Generated/*' -newer "$STAMP" -print -quit 2>/dev/null || true)"
    if [ -z "$CHANGED" ]; then
        echo "Sourcery inputs unchanged since the last run, skipping ($FRAMEWORK)."
        exit 0
    fi
fi

# The stamp takes the time the run started (an input edited while Sourcery runs is newer and runs again next time) and
# only replaces the old one when Sourcery succeeded (`set -e` exits before the `mv` otherwise).
if [ -n "$STAMP" ]; then
    mkdir -p "$(dirname "$STAMP")"
    touch "$STAMP.new"
fi

sourcery --config "$CONFIG"

if [ -n "$STAMP" ]; then
    mv -f "$STAMP.new" "$STAMP"
fi
