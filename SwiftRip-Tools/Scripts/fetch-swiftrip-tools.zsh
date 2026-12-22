#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
TOOLS_DIR="$ROOT_DIR/SwiftRip-Tools"
DOWNLOAD_DIR="$TOOLS_DIR/Packages"
ARTIFACTS_ROOT="$TOOLS_DIR/Artifacts"
TOOLS_ARCH="${SWIFTRIP_TOOLS_ARCH:-arm64}"
ONLY_IF_NEEDED=0
VERIFY_SCRIPT="$SCRIPT_DIR/verify-swiftrip-tools.zsh"
COMMON_SCRIPT="$SCRIPT_DIR/lib/common.zsh"

# shellcheck source=/dev/null
source "$COMMON_SCRIPT"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --arch)
            TOOLS_ARCH="${2:-}"
            shift 2
            ;;
        --if-needed)
            ONLY_IF_NEEDED=1
            shift
            ;;
        *)
            echo "Usage: $0 [--arch arm64] [--if-needed]"
            exit 64
            ;;
    esac
done

assert_supported_tools_arch "$TOOLS_ARCH"

MANIFEST_FILE="$(manifest_file_for_arch "$TOOLS_DIR" "$TOOLS_ARCH")"
if [[ ! -f "$MANIFEST_FILE" ]]; then
    echo "ERROR: Missing SwiftRip-Tools manifest for $TOOLS_ARCH:"
    echo "$MANIFEST_FILE"
    exit 1
fi

VERSION="$(json_value "$MANIFEST_FILE" version)"
ARTIFACT_NAME="$(json_value "$MANIFEST_FILE" artifactName)"
ARTIFACT_URL="$(json_value "$MANIFEST_FILE" url)"
EXPECTED_SHA256="$(json_value "$MANIFEST_FILE" sha256)"
PACKAGE_PATH="$DOWNLOAD_DIR/$ARTIFACT_NAME"
ARTIFACTS_DIR="$ARTIFACTS_ROOT/macos-$TOOLS_ARCH"

# Which package the unpacked tools came from. It's written last, so tools without
# it, or with another package's checksum, are out of date or incomplete.
UNPACKED_RECORD="$ARTIFACTS_DIR.sha256"

echo "SwiftRip-Tools fetch"
echo "Root:     $ROOT_DIR"
echo "Manifest: $MANIFEST_FILE"
echo "Version:  $VERSION"
echo "Package:  $PACKAGE_PATH"
echo "Arch:     $TOOLS_ARCH"

if (( ONLY_IF_NEEDED )) \
    && [[ -f "$UNPACKED_RECORD" && "$(<"$UNPACKED_RECORD")" == "$EXPECTED_SHA256" ]] \
    && [[ -f "$ARTIFACTS_DIR/HandBrakeCLI" && -f "$ARTIFACTS_DIR/libdvdcss.2.dylib" ]]; then
    echo ""
    echo "The unpacked SwiftRip-Tools already match the manifest."
    exit 0
fi

mkdir -p "$DOWNLOAD_DIR"

if [[ -f "$PACKAGE_PATH" && "$(sha256_file "$PACKAGE_PATH")" == "$EXPECTED_SHA256" ]]; then
    echo ""
    echo "Using existing package: $PACKAGE_PATH"
else
    # Only a complete, verified download gets the package's name, so one that was
    # cut off or damaged is never reused.
    PARTIAL_PATH="$PACKAGE_PATH.partial"

    echo ""
    echo "Downloading SwiftRip-Tools package..."
    curl -fL "$ARTIFACT_URL" -o "$PARTIAL_PATH"

    echo ""
    echo "Verifying package checksum..."
    ACTUAL_SHA256="$(sha256_file "$PARTIAL_PATH")"
    if [[ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]]; then
        echo "ERROR: SwiftRip-Tools package checksum mismatch."
        echo "Expected: $EXPECTED_SHA256"
        echo "Actual:   $ACTUAL_SHA256"
        exit 1
    fi

    mv -f "$PARTIAL_PATH" "$PACKAGE_PATH"
fi

echo ""
echo "Extracting SwiftRip-Tools artifacts..."
rm -f "$UNPACKED_RECORD"
rm -rf "$ARTIFACTS_DIR"
mkdir -p "$ARTIFACTS_ROOT"
tar -xzf "$PACKAGE_PATH" -C "$ARTIFACTS_ROOT"

echo ""
SWIFTRIP_TOOLS_ARCH="$TOOLS_ARCH" "$VERIFY_SCRIPT"
echo "$EXPECTED_SHA256" > "$UNPACKED_RECORD"

echo ""
echo "SwiftRip-Tools fetch complete."
