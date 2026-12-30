#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/Tesselfold.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

UNIVERSAL=false
if [[ "${1:-}" == "--universal" ]]; then
    UNIVERSAL=true
fi

SWIFT_FLAGS=()
if [[ -n "${SWIFT_BUILD_EXTRA_FLAGS:-}" ]]; then
    read -r -a SWIFT_FLAGS <<< "${SWIFT_BUILD_EXTRA_FLAGS}"
fi

cd "${ROOT_DIR}"

if [[ "${UNIVERSAL}" == "true" ]]; then
    echo "Building Tesselfold (Universal arm64 + x86_64)..."
    swift build "${SWIFT_FLAGS[@]}" -c release --arch arm64 --arch x86_64
    BIN_PATH="$(swift build "${SWIFT_FLAGS[@]}" -c release --arch arm64 --arch x86_64 --show-bin-path)/Tesselfold"
else
    echo "Building Tesselfold (Apple silicon arm64)..."
    swift build "${SWIFT_FLAGS[@]}" -c release --arch arm64
    BIN_PATH="$(swift build "${SWIFT_FLAGS[@]}" -c release --arch arm64 --show-bin-path)/Tesselfold"
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/Tesselfold"
chmod +x "${MACOS_DIR}/Tesselfold"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
cp "${ROOT_DIR}/Resources/PrivacyInfo.xcprivacy" "${RESOURCES_DIR}/PrivacyInfo.xcprivacy"
if [ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]; then
    cp "${ROOT_DIR}/Resources/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi

echo "Signing with App Sandbox entitlements & Hardened Runtime..."
codesign --force --options runtime --sign - --entitlements "${ROOT_DIR}/Resources/Tesselfold.entitlements" "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

echo "Verifying binary architecture (lipo -info — fail-closed against Intel-only builds):"
LIPO_OUT="$(lipo -info "${MACOS_DIR}/Tesselfold")"
echo "${LIPO_OUT}"
if ! echo "${LIPO_OUT}" | grep -q "arm64"; then
    echo "ERROR: Binary must contain Apple silicon (arm64) architecture!" >&2
    exit 1
fi

echo "Built bundle: ${APP_BUNDLE}"
