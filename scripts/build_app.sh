#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/Tesselfold.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

cd "${ROOT_DIR}"

echo "Building Tesselfold (Apple silicon arm64)..."
swift build --disable-sandbox -c release --arch arm64

BIN_PATH="$(swift build --disable-sandbox -c release --arch arm64 --show-bin-path)/Tesselfold"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/Tesselfold"
chmod +x "${MACOS_DIR}/Tesselfold"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
cp "${ROOT_DIR}/Resources/PrivacyInfo.xcprivacy" "${RESOURCES_DIR}/PrivacyInfo.xcprivacy"
if [ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]; then
    cp "${ROOT_DIR}/Resources/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi

echo "Ad-hoc signing with App Sandbox entitlements for local macOS verification..."
codesign --force --sign - --entitlements "${ROOT_DIR}/Resources/Tesselfold.entitlements" "${APP_BUNDLE}"

echo "Verifying binary architecture (lipo -info):"
lipo -info "${MACOS_DIR}/Tesselfold"

echo "Built bundle: ${APP_BUNDLE}"
