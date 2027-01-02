# AGENTS.md — Standoo Contributor, Verification, Testing, and Packaging Guide

Standoo is a native macOS 14+ (Swift 5.10) wellness and break-scheduler app structured into:

- `Sources/StandooCore/` — Core domain models, scheduler engine, persistence, and utilities. **Must stay pure `Foundation`** (no `AppKit`, `SwiftUI`, `Carbon`, `AVFoundation`, or `ScreenCaptureKit` imports).
- `Sources/StandooApp/` — macOS SwiftUI/AppKit application layer, overlays, system monitors, and AppleScript/AppIntents integrations.
- `Tests/StandooCoreTests/` — XCTest suite covering `StandooCore`.
- `scripts/` — Build, Hardened Runtime signing, DMG packaging, icon generation, and static verification scripts.

This repository uses a split CI pipeline (`.github/workflows/build-macos.yml`), a dedicated lint workflow (`.github/workflows/lint.yml`), and a tag release workflow (`.github/workflows/release.yml`). Run the commands below locally to match CI checks before pushing changes.

## Architecture & CI Guardrails

- Keep `Sources/StandooCore/` pure `Foundation` (no `AppKit`, `SwiftUI`, `Carbon`, `AVFoundation`, or `ScreenCaptureKit` imports); `scripts/verify_project.py` enforces this boundary.
- Maintain Swift `5.10` and macOS `14.0` deployment target compatibility in `Package.swift` and `project.yml`.
- Keep `project.yml` (`MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` under `targets.Standoo.settings.base`) as the single source of truth for app version numbers. `Resources/Info.plist` must use `$(MARKETING_VERSION)` and `$(CURRENT_PROJECT_VERSION)` (resolved automatically by Xcode or by `scripts/build_app.sh` during SwiftPM fallback packaging), and `scripts/verify_project.py` enforces this.
- Keep `StandooApp` gated behind `#if os(macOS)` in `Package.swift` so Linux SwiftPM resolves and tests `StandooCore` and `StandooCoreTests` cleanly.
- Keep `Resources/Standoo.sdef` `<cocoa class="..."/>` bindings in sync with `@objc(...)` classes in `Sources/StandooApp/Automation/AppleScriptCommands.swift`.
- Never use deprecated `codesign --deep`; always sign through `scripts/sign_app.sh` with Hardened Runtime (`--options runtime`) and `Resources/Standoo.entitlements`.
- `swiftlint lint --strict`, `swift format lint --strict`, and `shellcheck` are strictly enforced in CI (including `.github/workflows/lint.yml` and `.github/workflows/release.yml`) and must exit `0` without disabling rules or adding `continue-on-error: true`.
- Third-party GitHub Actions in `.github/workflows/` must be pinned to full commit SHAs with minimal `permissions` and `persist-credentials: false`.
- CI workflows cache pinned external tools only (e.g., `~/.local/xcodegen`) and must not cache source-hashed build outputs (`.build` or `build`) while `Package.swift` and `project.yml` declare zero external dependencies.
- All `actions/upload-artifact` steps in `.github/workflows/` must set explicit tiered `retention-days` (`7` for coverage, diagnostics, and release staging bundles; `14` for main build artifacts); `scripts/verify_project.py` enforces this.

## Tool Installation (macOS)

Install the local lint and build tools with Homebrew (`swift format` is bundled with Xcode 16+):

```bash
brew install pre-commit swiftlint shellcheck xcodegen
```

## Pre-Commit Hooks

Install the Git pre-commit hooks once after cloning:

```bash
pre-commit install
```

Run every configured hook across the full repository (YAML, JSON, merge conflicts, whitespace, ShellCheck, `bash -n`, Python syntax, `verify_project.py --require-yaml`, `swiftlint`, and `swift-format`). The `verify-project` hook runs inside a `pre-commit`-managed Python environment with `PyYAML` installed automatically, matching `.github/workflows/lint.yml` and `.github/workflows/release.yml`:

```bash
pre-commit run --all-files
```

## 1. Static Project Verification, Shell, and Python Lint (Linux & macOS)

Strict mode (matches `pre-commit`, `.github/workflows/lint.yml`, `.github/workflows/build-macos.yml`, and `.github/workflows/release.yml`; requires `PyYAML`):

```bash
python3 -m venv /tmp/verify-venv
/tmp/verify-venv/bin/pip install --quiet --require-hashes -r scripts/requirements-verify.txt
/tmp/verify-venv/bin/python scripts/verify_project.py --require-yaml --check-hygiene
```

Basic fallback mode (applies only to manual local runs when `PyYAML` is not installed; prints a warning and skips full YAML parsing):

```bash
python3 scripts/verify_project.py
```

Validate all shell and Python scripts:

```bash
bash -n scripts/*.sh
shellcheck -x scripts/*.sh
python3 -m py_compile scripts/*.py
```

## 2. SwiftLint & `swift format` (macOS)

```bash
swiftlint lint --strict
swift format lint --strict --recursive Sources Tests Package.swift
```

## 3. SwiftPM Unit Tests & Code Coverage (Linux & macOS)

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

## 4. XcodeGen & Xcode Unit Tests (macOS)

```bash
xcodegen generate
mkdir -p dist
rm -rf dist/StandooCoreTests.xcresult
set -o pipefail
xcodebuild test \
  -project Standoo.xcodeproj \
  -scheme Standoo \
  -destination 'platform=macOS' \
  -only-testing:StandooCoreTests \
  -derivedDataPath build \
  -resultBundlePath dist/StandooCoreTests.xcresult \
  CODE_SIGNING_ALLOWED=NO | tee dist/xcodebuild-test.log
```

## 5. Build, Hardened Runtime Signing, and DMG Packaging (macOS)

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
