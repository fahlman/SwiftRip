#!/bin/zsh
# Xcode build phase that copies and signs the bundled tools into every app build.
# It stays shell because it runs inside xcodebuild: starting a nested SwiftPM
# build there would inherit the app build's SDK, architecture and sandbox
# settings and add a package build to every app build.
set -euo pipefail

# SwiftRip requires macOS 27, which runs only on Apple silicon, so the app and
# its bundled tools are arm64 only.
ARTIFACTS_ARCH="${SWIFTRIP_TOOLS_ARCH:-arm64}"
if [[ "${ARTIFACTS_ARCH}" != "arm64" ]]; then
    echo "ERROR: Unsupported SwiftRip-Tools architecture: ${ARTIFACTS_ARCH}"
    echo "Supported architecture: arm64 (SwiftRip requires macOS 27, which runs only on Apple silicon)."
    exit 64
fi

build_archs=(${=${ARCHS:-${CURRENT_ARCH:-arm64}}})
if [[ "${build_archs[*]}" != "arm64" ]]; then
    echo "ERROR: SwiftRip builds for Apple silicon (arm64) only, but ARCHS is '${build_archs[*]}'."
    exit 64
fi

ARTIFACTS_DIR="${SRCROOT}/SwiftRip-Tools/Artifacts/macos-${ARTIFACTS_ARCH}"
FETCH_TOOLS_SCRIPT="${SRCROOT}/SwiftRip-Tools/Scripts/fetch-swiftrip-tools.zsh"
APP_MACOS_DIR="${TARGET_BUILD_DIR}/${EXECUTABLE_FOLDER_PATH}"
APP_FRAMEWORKS_DIR="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"

HANDBRAKE_SOURCE="${ARTIFACTS_DIR}/HandBrakeCLI"
LIBDVDCSS_SOURCE="${ARTIFACTS_DIR}/libdvdcss.2.dylib"

HANDBRAKE_DESTINATION="${APP_MACOS_DIR}/HandBrakeCLI"
LIBDVDCSS_FRAMEWORKS_DESTINATION="${APP_FRAMEWORKS_DIR}/libdvdcss.2.dylib"
STALE_LIBDVDCSS_MACOS_DESTINATION="${APP_MACOS_DIR}/libdvdcss.2.dylib"

echo "Copying SwiftRip tool artifacts..."
echo "Artifacts:  ${ARTIFACTS_DIR}"
echo "Archs:      ${ARCHS:-${CURRENT_ARCH:-unknown}}"
echo "MacOS dir:  ${APP_MACOS_DIR}"
echo "Frameworks: ${APP_FRAMEWORKS_DIR}"

if [[ "${SWIFTRIP_SKIP_BUNDLED_TOOLS:-0}" == "1" ]]; then
    echo "Skipping bundled tool copy because SWIFTRIP_SKIP_BUNDLED_TOOLS=1."
    # A reused build folder can hold an older version's tools. Without these files,
    # Xcode also runs this phase again once the tools are wanted.
    rm -f "${HANDBRAKE_DESTINATION}" "${LIBDVDCSS_FRAMEWORKS_DESTINATION}"
    exit 0
fi

# Unpacks and checks the package the manifest names each time this runs, so a build
# never keeps an older version's tools. It downloads only a package that isn't here yet.
"${FETCH_TOOLS_SCRIPT}" --arch "${ARTIFACTS_ARCH}"

mkdir -p "${APP_MACOS_DIR}"
mkdir -p "${APP_FRAMEWORKS_DIR}"

cp "${HANDBRAKE_SOURCE}" "${HANDBRAKE_DESTINATION}"
cp "${LIBDVDCSS_SOURCE}" "${LIBDVDCSS_FRAMEWORKS_DESTINATION}"

rm -f "${STALE_LIBDVDCSS_MACOS_DESTINATION}"

chmod 755 "${HANDBRAKE_DESTINATION}"
chmod 755 "${LIBDVDCSS_FRAMEWORKS_DESTINATION}"

if [[ "${CODE_SIGNING_ALLOWED:-NO}" == "YES" ]]; then
    SIGNING_IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:-${CODE_SIGN_IDENTITY:-}}"
    if [[ -z "${SIGNING_IDENTITY}" ]]; then
        echo "ERROR: CODE_SIGNING_ALLOWED=YES but no code signing identity is set."
        exit 1
    fi

    CODE_SIGN_OPTIONS=(--force --sign "${SIGNING_IDENTITY}")
    if [[ "${ENABLE_HARDENED_RUNTIME:-NO}" == "YES" ]]; then
        CODE_SIGN_OPTIONS+=(--options runtime)
    fi

    echo ""
    echo "Signing bundled tool artifacts..."
    /usr/bin/codesign "${CODE_SIGN_OPTIONS[@]}" "${LIBDVDCSS_FRAMEWORKS_DESTINATION}"
    /usr/bin/codesign "${CODE_SIGN_OPTIONS[@]}" "${HANDBRAKE_DESTINATION}"
    /usr/bin/codesign --verify --strict --verbose=2 "${LIBDVDCSS_FRAMEWORKS_DESTINATION}"
    /usr/bin/codesign --verify --strict --verbose=2 "${HANDBRAKE_DESTINATION}"
else
    echo "Skipping bundled tool signing because CODE_SIGNING_ALLOWED is not YES."
fi

echo ""
echo "SwiftRip tool artifacts copied successfully."
