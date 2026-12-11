#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="KE-HP"
EXEC_NAME="KEHP"
BUNDLE_ID="local.kehp.app"
OUT_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${OUT_DIR}/${APP_NAME}.app"
ARCHS="${ARCHS:-arm64 x86_64}"

if [[ -z "${VERSION:-}" ]]; then
    GIT_TAG="$(git -C "${ROOT_DIR}" describe --tags --match "v[0-9]*" --abbrev=0 2>/dev/null || true)"
    VERSION="${GIT_TAG:-1.0.0}"
fi
VERSION="${VERSION#v}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

# Select matching Xcode toolchain & SDK if Xcode.app is installed
if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    SDK_PATH="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    SWIFT_BIN="/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
else
    SDK_PATH="$(xcrun --show-sdk-path)"
    SWIFT_BIN="$(command -v swift)"
fi

SWIFTPM_CACHE="${TMPDIR:-/tmp}/kehp-swiftpm-cache"
mkdir -p "${SWIFTPM_CACHE}"

BUILT_BINS=()
for ARCH in ${ARCHS}; do
    SWIFT_MOD_CACHE="${TMPDIR:-/tmp}/kehp-swift-modcache-${ARCH}"
    CLANG_MOD_CACHE="${TMPDIR:-/tmp}/kehp-clang-modcache-${ARCH}"
    mkdir -p "${SWIFT_MOD_CACHE}" "${CLANG_MOD_CACHE}"
    export CLANG_MODULE_CACHE_PATH="${CLANG_MOD_CACHE}"
    export SWIFTPM_MODULECACHE_OVERRIDE="${SWIFT_MOD_CACHE}"

    SCRATCH_PATH="${ROOT_DIR}/.build/${ARCH}"

    echo "==> Building ${EXEC_NAME} (release, ${ARCH})..."
    "${SWIFT_BIN}" build \
        --disable-sandbox \
        --cache-path "${SWIFTPM_CACHE}" \
        --package-path "${ROOT_DIR}" \
        --scratch-path "${SCRATCH_PATH}" \
        -c release \
        --arch "${ARCH}" \
        --sdk "${SDK_PATH}" \
        -Xswiftc -module-cache-path -Xswiftc "${SWIFT_MOD_CACHE}" \
        -Xcc "-fmodules-cache-path=${CLANG_MOD_CACHE}"

    ARCH_BIN="$("${SWIFT_BIN}" build \
        --disable-sandbox \
        --cache-path "${SWIFTPM_CACHE}" \
        --package-path "${ROOT_DIR}" \
        --scratch-path "${SCRATCH_PATH}" \
        -c release \
        --arch "${ARCH}" \
        --sdk "${SDK_PATH}" \
        --show-bin-path)/${EXEC_NAME}"
    BUILT_BINS+=("${ARCH_BIN}")
done

echo "==> Packaging ${APP_BUNDLE} (version ${VERSION}, build ${BUILD_NUMBER})..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

if [[ "${#BUILT_BINS[@]}" -gt 1 ]]; then
    lipo -create "${BUILT_BINS[@]}" -output "${APP_BUNDLE}/Contents/MacOS/${EXEC_NAME}"
else
    cp "${BUILT_BINS[0]}" "${APP_BUNDLE}/Contents/MacOS/${EXEC_NAME}"
fi
chmod +x "${APP_BUNDLE}/Contents/MacOS/${EXEC_NAME}"
echo "==> Binary architectures: $(lipo -archs "${APP_BUNDLE}/Contents/MacOS/${EXEC_NAME}")"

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
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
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

echo "==> Ad-hoc signing ${APP_BUNDLE}..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "==> Ready: ${APP_BUNDLE}"
