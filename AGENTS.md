# AGENTS.md — Local Verification, Testing, and Packaging Guide

This repository uses a split CI pipeline (`.github/workflows/build-macos.yml`) and a dedicated tag release workflow (`.github/workflows/release.yml`). Run the commands below locally to match CI checks before pushing changes.

## Architecture Guardrails
- Keep `Sources/StandooCore/` pure `Foundation` (no `AppKit`, `SwiftUI`, `Carbon`, `AVFoundation`, or `ScreenCaptureKit` imports).
- Maintain Swift `5.10` and macOS `14.0` deployment target compatibility in `Package.swift` and `project.yml`.
- Keep `StandooApp` gated behind `#if os(macOS)` in `Package.swift` so Linux SwiftPM resolves and tests `StandooCore` and `StandooCoreTests` cleanly.
- Never use deprecated `codesign --deep`; always sign through `scripts/sign_app.sh` with Hardened Runtime (`--options runtime`) and `Resources/Standoo.entitlements`.

## 1. Static Project Verification (Linux & macOS)

Strict mode (matches CI; requires `PyYAML`):

```bash
python3 -m venv /tmp/verify-venv
/tmp/verify-venv/bin/pip install --quiet PyYAML
/tmp/verify-venv/bin/python scripts/verify_project.py --require-yaml
```

Basic fallback mode (when `PyYAML` is not installed locally; prints a warning and skips full YAML parsing):

```bash
python3 scripts/verify_project.py
```

Validate all shell scripts:

```bash
bash -n scripts/*.sh
```

## 2. SwiftPM Unit Tests & Code Coverage (Linux & macOS)

Run the `StandooCoreTests` suite with coverage enabled:

```bash
swift test --enable-code-coverage
```

Generate a coverage report and export `dist/coverage.lcov`:

```bash
BIN_PATH="$(swift build --show-bin-path)"
PROFDATA="${BIN_PATH}/codecov/default.profdata"
TEST_BIN="${BIN_PATH}/StandooPackageTests.xctest"
if [[ -d "${TEST_BIN}" ]]; then
  TEST_BIN="${TEST_BIN}/Contents/MacOS/StandooPackageTests"
fi
LLVM_COV="$(command -v llvm-cov || xcrun -f llvm-cov)"

"${LLVM_COV}" report "${TEST_BIN}" \
  -instr-profile="${PROFDATA}" \
  -ignore-filename-regex='\.build|Tests'

mkdir -p dist
"${LLVM_COV}" export "${TEST_BIN}" \
  -instr-profile="${PROFDATA}" \
  -ignore-filename-regex='\.build|Tests' \
  -format=lcov > dist/coverage.lcov
```

## 3. XcodeGen & Xcode Unit Tests (macOS)

```bash
xcodegen generate
xcodebuild test \
  -project Standoo.xcodeproj \
  -scheme Standoo \
  -only-testing:StandooCoreTests \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO
```

## 4. Build, Hardened Runtime Signing, and DMG Packaging (macOS)

Build and sign `dist/Standoo.app` (automatically invokes `scripts/sign_app.sh` with Hardened Runtime, `Resources/Standoo.entitlements`, and strict post-sign verification):

```bash
./scripts/build_app.sh
```

Verify signing independently (ad-hoc by default, or Developer ID when `APPLE_SIGNING_IDENTITY` is set):

```bash
./scripts/sign_app.sh dist/Standoo.app
```

Package `dist/Standoo.dmg`, `dist/Standoo-macOS.zip`, and `dist/SHA256SUMS.txt`:

```bash
./scripts/package_dmg.sh dist/Standoo.app
ditto -c -k --sequesterRsrc --keepParent dist/Standoo.app dist/Standoo-macOS.zip
(cd dist && shasum -a 256 Standoo.dmg Standoo-macOS.zip > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
```
