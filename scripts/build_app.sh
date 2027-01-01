#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_DIR="${DIST_DIR}/Standoo.app"
BUNDLE_ID="com.lovgeb.Standoo"

XCODE_CONFIG="Release"
SPM_CONFIG="release"
if [[ "${1:-}" == "--debug" ]]; then
    XCODE_CONFIG="Debug"
    SPM_CONFIG="debug"
    shift
fi

mkdir -p "${DIST_DIR}"
rm -rf "${APP_DIR}"

if [[ -d "${ROOT_DIR}/Standoo.xcodeproj" ]] && command -v xcodebuild >/dev/null 2>&1; then
    echo "Building Standoo with xcodebuild (${XCODE_CONFIG})..."
    xcodebuild \
        -project "${ROOT_DIR}/Standoo.xcodeproj" \
        -scheme Standoo \
        -configuration "${XCODE_CONFIG}" \
        -derivedDataPath "${ROOT_DIR}/build" \
        CODE_SIGNING_ALLOWED=NO \
        build
    BUILT_APP="${ROOT_DIR}/build/Build/Products/${XCODE_CONFIG}/Standoo.app"
    cp -R "${BUILT_APP}" "${APP_DIR}"
else
    echo "Building Standoo with SwiftPM (${SPM_CONFIG})..."
    swift build --package-path "${ROOT_DIR}" -c "${SPM_CONFIG}" --product StandooApp
    BIN_PATH="$(swift build --package-path "${ROOT_DIR}" -c "${SPM_CONFIG}" --show-bin-path)/StandooApp"
    mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
    cp "${BIN_PATH}" "${APP_DIR}/Contents/MacOS/Standoo"
    chmod +x "${APP_DIR}/Contents/MacOS/Standoo"

    # Extract version settings from project.yml and substitute Xcode build variables into Info.plist
    python3 - "${ROOT_DIR}/project.yml" "${ROOT_DIR}/Resources/Info.plist" "${APP_DIR}/Contents/Info.plist" "${BUNDLE_ID}" <<'PY'
import re
import sys
from pathlib import Path

project_yml_path, src_plist_path, dst_plist_path, bundle_id = sys.argv[1:5]
project_text = Path(project_yml_path).read_text(encoding="utf-8")

def extract_setting(name: str) -> str:
    match = re.search(rf"^\s*{re.escape(name)}:\s*[\"']?([^\"'#\n]+?)[\"']?\s*(?:#.*)?$", project_text, re.MULTILINE)
    if not match or not match.group(1).strip():
        print(f"ERROR: Could not extract non-empty {name} from {project_yml_path}", file=sys.stderr)
        sys.exit(1)
    return match.group(1).strip()

marketing_version = extract_setting("MARKETING_VERSION")
current_project_version = extract_setting("CURRENT_PROJECT_VERSION")

plist_text = Path(src_plist_path).read_text(encoding="utf-8")
replacements = {
    "$(EXECUTABLE_NAME)": "Standoo",
    "$(PRODUCT_BUNDLE_IDENTIFIER)": bundle_id,
    "$(MARKETING_VERSION)": marketing_version,
    "$(CURRENT_PROJECT_VERSION)": current_project_version,
}
for placeholder, value in replacements.items():
    plist_text = plist_text.replace(placeholder, value)

Path(dst_plist_path).write_text(plist_text, encoding="utf-8")
PY

    cp "${ROOT_DIR}/Resources/Standoo.sdef" "${APP_DIR}/Contents/Resources/Standoo.sdef"

    if command -v iconutil >/dev/null 2>&1; then
        ICONSET_TMP="${DIST_DIR}/AppIcon.iconset"
        rm -rf "${ICONSET_TMP}"
        mkdir -p "${ICONSET_TMP}"
        SRC_ICONSET="${ROOT_DIR}/Resources/Assets.xcassets/AppIcon.appiconset"
        cp "${SRC_ICONSET}/icon_16x16.png" "${ICONSET_TMP}/icon_16x16.png"
        cp "${SRC_ICONSET}/icon_32x32.png" "${ICONSET_TMP}/icon_16x16@2x.png"
        cp "${SRC_ICONSET}/icon_32x32.png" "${ICONSET_TMP}/icon_32x32.png"
        cp "${SRC_ICONSET}/icon_64x64.png" "${ICONSET_TMP}/icon_32x32@2x.png"
        cp "${SRC_ICONSET}/icon_128x128.png" "${ICONSET_TMP}/icon_128x128.png"
        cp "${SRC_ICONSET}/icon_256x256.png" "${ICONSET_TMP}/icon_128x128@2x.png"
        cp "${SRC_ICONSET}/icon_256x256.png" "${ICONSET_TMP}/icon_256x256.png"
        cp "${SRC_ICONSET}/icon_512x512.png" "${ICONSET_TMP}/icon_256x256@2x.png"
        cp "${SRC_ICONSET}/icon_512x512.png" "${ICONSET_TMP}/icon_512x512.png"
        cp "${SRC_ICONSET}/icon_1024x1024.png" "${ICONSET_TMP}/icon_512x512@2x.png"
        iconutil -c icns "${ICONSET_TMP}" -o "${APP_DIR}/Contents/Resources/AppIcon.icns"
        rm -rf "${ICONSET_TMP}"
    fi
fi

if command -v codesign >/dev/null 2>&1; then
    "${ROOT_DIR}/scripts/sign_app.sh" "${APP_DIR}"
fi

echo "Built ${APP_DIR}"
