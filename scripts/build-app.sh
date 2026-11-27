#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="KE-HP"
EXEC_NAME="KEHP"
BUNDLE_ID="local.kehp.app"
OUT_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${OUT_DIR}/${APP_NAME}.app"

# Select matching Xcode toolchain & SDK if Xcode.app is installed
if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    SDK_PATH="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    SWIFT_BIN="/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
else
    SDK_PATH="$(xcrun --show-sdk-path)"
    SWIFT_BIN="$(command -v swift)"
fi

SWIFT_MOD_CACHE="${TMPDIR:-/tmp}/kehp-swift-modcache"
CLANG_MOD_CACHE="${TMPDIR:-/tmp}/kehp-clang-modcache"
SWIFTPM_CACHE="${TMPDIR:-/tmp}/kehp-swiftpm-cache"
mkdir -p "${SWIFT_MOD_CACHE}" "${CLANG_MOD_CACHE}" "${SWIFTPM_CACHE}"
export CLANG_MODULE_CACHE_PATH="${CLANG_MOD_CACHE}"
export SWIFTPM_MODULECACHE_OVERRIDE="${SWIFT_MOD_CACHE}"

echo "==> Building ${EXEC_NAME} (release)..."
"${SWIFT_BIN}" build \
    --disable-sandbox \
    --cache-path "${SWIFTPM_CACHE}" \
    --package-path "${ROOT_DIR}" \
    -c release \
    --sdk "${SDK_PATH}" \
    -Xswiftc -module-cache-path -Xswiftc "${SWIFT_MOD_CACHE}" \
    -Xcc "-fmodules-cache-path=${CLANG_MOD_CACHE}"

BIN_PATH="$("${SWIFT_BIN}" build \
    --disable-sandbox \
    --cache-path "${SWIFTPM_CACHE}" \
    --package-path "${ROOT_DIR}" \
    -c release \
    --sdk "${SDK_PATH}" \
    --show-bin-path)/${EXEC_NAME}"

echo "==> Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${EXEC_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${EXEC_NAME}"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>KE-HP controls Apple Music to play tracks in Lossless quality.</string>
</dict>
</plist>
EOF

echo "==> Ad-hoc signing ${APP_BUNDLE} (Sign to Run Locally, \$0)..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "==> Ready: ${APP_BUNDLE}"
