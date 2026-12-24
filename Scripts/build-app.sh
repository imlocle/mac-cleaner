#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_CONFIGURATION="${MACCLEANER_BUILD_CONFIGURATION:-release}"
swift_build() {
    if [[ "${MACCLEANER_DISABLE_SWIFT_SANDBOX:-0}" == "1" ]]; then
        swift build -c "${BUILD_CONFIGURATION}" --disable-sandbox "$@"
    else
        swift build -c "${BUILD_CONFIGURATION}" "$@"
    fi
}

BIN_DIRECTORY="$(swift_build --show-bin-path)"
EXECUTABLE_PATH="${BIN_DIRECTORY}/MacCleaner"
RESOURCE_BUNDLE_PATH="${BIN_DIRECTORY}/MacCleaner_MacCleanerCore.bundle"
APP_PATH="${PROJECT_ROOT}/dist/MacCleaner.app"
BUILD_LOG="$(mktemp "${TMPDIR:-/tmp}/MacCleanerBuild.XXXXXX")"
trap 'rm -f "${BUILD_LOG}"; if [[ -n "${ICON_TEMP:-}" ]]; then rm -rf "${ICON_TEMP}"; fi' EXIT

if ! swift_build 2>&1 | tee "${BUILD_LOG}"; then
    if /usr/bin/grep -q "GenerateDSYMFile" "${BUILD_LOG}" \
        && /usr/bin/grep -q "Operation not permitted" "${BUILD_LOG}" \
        && [[ -x "${EXECUTABLE_PATH}" ]] \
        && [[ -d "${RESOURCE_BUNDLE_PATH}" ]]; then
        echo "Warning: SwiftPM could not write optional dSYM debug symbols in this environment; packaging the compiled app binary."
    else
        exit 1
    fi
fi

if [[ ! -x "${EXECUTABLE_PATH}" ]]; then
    echo "Build executable not found: ${EXECUTABLE_PATH}" >&2
    exit 1
fi
if [[ ! -d "${RESOURCE_BUNDLE_PATH}" ]]; then
    echo "Swift package resources not found: ${RESOURCE_BUNDLE_PATH}" >&2
    exit 1
fi

rm -rf "${APP_PATH}"
mkdir -p "${APP_PATH}/Contents/MacOS" "${APP_PATH}/Contents/Resources"
cp "${EXECUTABLE_PATH}" "${APP_PATH}/Contents/MacOS/MacCleaner"
cp "${PROJECT_ROOT}/Packaging/Info.plist" "${APP_PATH}/Contents/Info.plist"
cp -R "${RESOURCE_BUNDLE_PATH}" "${APP_PATH}/Contents/Resources/"

ICON_TEMP="${TMPDIR:-/tmp}/MacCleanerIcon-${$}"
mkdir -p "${ICON_TEMP}/MacCleaner.iconset"
swift "${PROJECT_ROOT}/Scripts/create-icon.swift" "${ICON_TEMP}/MacCleaner.png"
for size in 16 32 128 256 512; do
    /usr/bin/sips -z "${size}" "${size}" "${ICON_TEMP}/MacCleaner.png" --out "${ICON_TEMP}/MacCleaner.iconset/icon_${size}x${size}.png" >/dev/null
    double_size=$((size * 2))
    /usr/bin/sips -z "${double_size}" "${double_size}" "${ICON_TEMP}/MacCleaner.png" --out "${ICON_TEMP}/MacCleaner.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
swift "${PROJECT_ROOT}/Scripts/create-icns.swift" "${ICON_TEMP}/MacCleaner.iconset" "${APP_PATH}/Contents/Resources/MacCleaner.icns"

if command -v codesign >/dev/null 2>&1; then
    /usr/bin/codesign --force --deep --sign - "${APP_PATH}"
    /usr/bin/codesign --verify --deep --strict "${APP_PATH}"
fi

echo "Created ${APP_PATH}"
echo "Open it with: open \"${APP_PATH}\""
