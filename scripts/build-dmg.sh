#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="KE-HP"
OUT_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${OUT_DIR}/${APP_NAME}.app"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    "${ROOT_DIR}/scripts/build-app.sh"
fi

PLIST_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${APP_BUNDLE}/Contents/Info.plist" 2>/dev/null || true)"
VERSION="${VERSION:-${PLIST_VERSION:-1.0.0}}"
VERSION="${VERSION#v}"

DMG_NAME="${APP_NAME}-${VERSION}-universal.dmg"
DMG_PATH="${OUT_DIR}/${DMG_NAME}"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/kehp-dmg-stage.XXXXXX")"
trap 'rm -rf "${STAGE_DIR}"' EXIT

echo "==> Staging ${DMG_NAME}..."
ditto "${APP_BUNDLE}" "${STAGE_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGE_DIR}/Applications"

rm -f "${DMG_PATH}" "${DMG_PATH}.sha256"

echo "==> Creating ${DMG_PATH}..."
ATTEMPT=1
MAX_ATTEMPTS=3
until hdiutil create \
    -volname "${APP_NAME} ${VERSION}" \
    -srcfolder "${STAGE_DIR}" \
    -fs HFS+ \
    -ov \
    -format UDZO \
    "${DMG_PATH}"; do
    if [[ "${ATTEMPT}" -ge "${MAX_ATTEMPTS}" ]]; then
        echo "ERROR: hdiutil failed after ${MAX_ATTEMPTS} attempts" >&2
        exit 1
    fi
    echo "WARN: hdiutil busy (attempt ${ATTEMPT}/${MAX_ATTEMPTS}), retrying in 2s..."
    rm -f "${DMG_PATH}"
    sleep 2
    ATTEMPT=$((ATTEMPT + 1))
done

(cd "${OUT_DIR}" && shasum -a 256 "${DMG_NAME}" > "${DMG_NAME}.sha256")

echo "==> Ready: ${DMG_PATH}"
echo "==> Checksum: $(cat "${DMG_PATH}.sha256")"
