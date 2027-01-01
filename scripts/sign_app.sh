#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

notarize_artifact() {
    local target_path="$1"
    if [[ ! -e "${target_path}" ]]; then
        echo "Notarization target not found: ${target_path}" >&2
        exit 1
    fi

    if ! command -v xcrun >/dev/null 2>&1; then
        echo "xcrun is required for notarization." >&2
        exit 1
    fi

    if [[ -n "${APPLE_NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
        echo "Submitting ${target_path} for notarization using keychain profile..."
        xcrun notarytool submit "${target_path}" \
            --keychain-profile "${APPLE_NOTARY_KEYCHAIN_PROFILE}" \
            --wait
    elif [[ -n "${APPLE_NOTARY_KEY_PATH:-}" && -n "${APPLE_NOTARY_KEY_ID:-}" && -n "${APPLE_NOTARY_ISSUER:-}" ]]; then
        if [[ ! -f "${APPLE_NOTARY_KEY_PATH}" ]]; then
            echo "ERROR: App Store Connect API key file not found: ${APPLE_NOTARY_KEY_PATH}" >&2
            exit 1
        fi
        chmod 600 "${APPLE_NOTARY_KEY_PATH}"
        echo "Submitting ${target_path} for notarization using App Store Connect API key..."
        xcrun notarytool submit "${target_path}" \
            --key "${APPLE_NOTARY_KEY_PATH}" \
            --key-id "${APPLE_NOTARY_KEY_ID}" \
            --issuer "${APPLE_NOTARY_ISSUER}" \
            --wait
    elif [[ -n "${APPLE_NOTARY_PASSWORD:-}" ]]; then
        echo "ERROR: APPLE_NOTARY_PASSWORD cannot be passed on the notarytool CLI (exposes credentials in process listings)." >&2
        echo "Configure APPLE_NOTARY_KEYCHAIN_PROFILE or App Store Connect API key credentials (APPLE_NOTARY_KEY_PATH, APPLE_NOTARY_KEY_ID, APPLE_NOTARY_ISSUER) instead." >&2
        exit 1
    else
        echo "Skipping notarization for ${target_path} (no Apple notarization credentials configured)."
        return 0
    fi

    case "${target_path}" in
        *.dmg|*.app|*.pkg)
            echo "Stapling notarization ticket to ${target_path}..."
            xcrun stapler staple "${target_path}"
            xcrun stapler validate "${target_path}"
            ;;
        *)
            echo "Notarization succeeded for ${target_path} (stapling not applicable for archive format)."
            ;;
    esac
}

if [[ "${1:-}" == "--notarize" ]]; then
    if [[ $# -lt 2 ]]; then
        echo "Usage: $0 --notarize <artifact_path>" >&2
        exit 1
    fi
    notarize_artifact "$2"
    exit 0
fi

APP_PATH="${1:-${ROOT_DIR}/dist/Standoo.app}"
ENTITLEMENTS_PATH="${2:-${ROOT_DIR}/Resources/Standoo.entitlements}"

if [[ ! -d "${APP_PATH}" ]]; then
    echo "App bundle not found at ${APP_PATH}." >&2
    exit 1
fi

if [[ ! -f "${ENTITLEMENTS_PATH}" ]]; then
    echo "Entitlements file not found at ${ENTITLEMENTS_PATH}." >&2
    exit 1
fi

if ! command -v codesign >/dev/null 2>&1; then
    echo "codesign tool not found." >&2
    exit 1
fi

SIGNING_IDENTITY="${APPLE_SIGNING_IDENTITY:-${DEVELOPER_ID_APPLICATION:-}}"
BASE_SIGN_ARGS=(--force --options runtime)

if [[ -n "${SIGNING_IDENTITY}" ]]; then
    echo "Signing ${APP_PATH} with Developer ID identity (Hardened Runtime + timestamp)..."
    BASE_SIGN_ARGS+=(--timestamp --sign "${SIGNING_IDENTITY}")
else
    echo "Ad-hoc signing ${APP_PATH} with Hardened Runtime + entitlements..."
    BASE_SIGN_ARGS+=(--sign -)
fi

# Sign nested binaries, frameworks, dylibs, and bundles inside-out (without deprecated --deep).
NESTED_DIRS=(
    "${APP_PATH}/Contents/Frameworks"
    "${APP_PATH}/Contents/PlugIns"
    "${APP_PATH}/Contents/XPCServices"
    "${APP_PATH}/Contents/Library"
)

for dir in "${NESTED_DIRS[@]}"; do
    if [[ -d "${dir}" ]]; then
        # Sign deepest paths first so inner binaries are signed before enclosing bundles.
        while IFS= read -r item; do
            [[ -z "${item}" ]] && continue
            if [[ -d "${item}" ]]; then
                case "${item}" in
                    *.framework|*.appex|*.xpc|*.app|*.bundle)
                        codesign "${BASE_SIGN_ARGS[@]}" "${item}"
                        ;;
                esac
            elif [[ -f "${item}" ]]; then
                if [[ "${item}" == *.dylib || "${item}" == *.so || -x "${item}" ]]; then
                    if grep -q "Mach-O" < <(file -b "${item}"); then
                        codesign "${BASE_SIGN_ARGS[@]}" "${item}"
                    fi
                fi
            fi
        done < <(find "${dir}" -mindepth 1 | awk '{ print length, $0 }' | sort -rn | cut -d' ' -f2-)
    fi
done

# Sign any auxiliary Mach-O executables in Contents/MacOS other than the main bundle executable.
MAIN_EXECUTABLE=""
if [[ -f "${APP_PATH}/Contents/Info.plist" ]] && command -v /usr/libexec/PlistBuddy >/dev/null 2>&1; then
    MAIN_EXECUTABLE="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "${APP_PATH}/Contents/Info.plist" 2>/dev/null || true)"
fi
if [[ -d "${APP_PATH}/Contents/MacOS" ]]; then
    while IFS= read -r bin; do
        [[ -z "${bin}" ]] && continue
        if [[ -n "${MAIN_EXECUTABLE}" && "$(basename "${bin}")" == "${MAIN_EXECUTABLE}" ]]; then
            continue
        fi
        if grep -q "Mach-O" < <(file -b "${bin}"); then
            codesign "${BASE_SIGN_ARGS[@]}" "${bin}"
        fi
    done < <(find "${APP_PATH}/Contents/MacOS" -maxdepth 1 -type f)
fi

# Sign the top-level app bundle with Hardened Runtime and explicit entitlements.
codesign "${BASE_SIGN_ARGS[@]}" --entitlements "${ENTITLEMENTS_PATH}" "${APP_PATH}"

# Strict post-sign verification.
echo "Verifying code signature on ${APP_PATH}..."
codesign --verify --strict --verbose=2 "${APP_PATH}"

SIGNATURE_INFO="$(codesign -dvv "${APP_PATH}" 2>&1)"
if ! grep -q "runtime" <<< "${SIGNATURE_INFO}"; then
    echo "ERROR: Hardened Runtime flag missing from ${APP_PATH} signature!" >&2
    echo "${SIGNATURE_INFO}" >&2
    exit 1
fi
echo "[OK] Hardened Runtime flag verified."

EMBEDDED_ENTITLEMENTS="$(codesign -d --entitlements :- "${APP_PATH}" 2>/dev/null)"
if [[ -z "${EMBEDDED_ENTITLEMENTS}" ]]; then
    echo "ERROR: No embedded entitlements found in ${APP_PATH}!" >&2
    exit 1
fi

python3 - "${ENTITLEMENTS_PATH}" "${EMBEDDED_ENTITLEMENTS}" <<'PY'
import plistlib
import sys

expected_path = sys.argv[1]
embedded_xml = sys.argv[2].encode("utf-8")

with open(expected_path, "rb") as fh:
    expected = plistlib.load(fh)
embedded = plistlib.loads(embedded_xml)

missing_or_mismatched = []
for key, val in expected.items():
    if key not in embedded or embedded[key] != val:
        missing_or_mismatched.append((key, val, embedded.get(key, "<missing>")))

if missing_or_mismatched:
    print("ERROR: Embedded entitlements do not match expected entitlements:", file=sys.stderr)
    for key, exp_val, got_val in missing_or_mismatched:
        print(f"  {key}: expected={exp_val!r}, got={got_val!r}", file=sys.stderr)
    sys.exit(1)

print(f"[OK] Verified {len(expected)} embedded entitlement key(s) match {expected_path}.")
PY
