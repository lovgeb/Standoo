#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_DIR="${1:-${DIST_DIR}/Standoo.app}"
DMG_PATH="${DIST_DIR}/Standoo.dmg"
STAGING_DIR="${DIST_DIR}/dmg_staging"

if [[ ! -d "${APP_DIR}" ]]; then
    echo "App bundle not found at ${APP_DIR}. Run scripts/build_app.sh first." >&2
    exit 1
fi

rm -rf "${STAGING_DIR}" "${DMG_PATH}"
mkdir -p "${STAGING_DIR}"
cp -R "${APP_DIR}" "${STAGING_DIR}/Standoo.app"
ln -s /Applications "${STAGING_DIR}/Applications"

echo "Creating DMG at ${DMG_PATH}..."
hdiutil create \
    -volname "Standoo" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"

rm -rf "${STAGING_DIR}"
echo "Created ${DMG_PATH}"
