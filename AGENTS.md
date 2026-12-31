# AGENTS.md — Standoo Contributor & Coding Agent Guide

Standoo is a native macOS 14+ (Swift 5.10) wellness and break-scheduler app structured into:

- `Sources/StandooCore/` — Core domain models, scheduler engine, persistence, and utilities. **Must stay pure `Foundation`** (no `AppKit`, `SwiftUI`, `Carbon`, `AVFoundation`, or `ScreenCaptureKit` imports).
- `Sources/StandooApp/` — macOS SwiftUI/AppKit application layer, overlays, system monitors, and AppleScript/AppIntents integrations.
- `Tests/StandooCoreTests/` — XCTest suite covering `StandooCore`.
- `scripts/` — Build, DMG packaging, icon generation, and static verification scripts.

## Tool Installation (macOS)

Install the local lint, formatting, and build tools with Homebrew:

```bash
brew install pre-commit swiftlint swift-format shellcheck xcodegen
```

## Pre-Commit Hooks

Install the Git pre-commit hooks once after cloning:

```bash
pre-commit install
```

Run every configured hook across the full repository (YAML, JSON, merge conflicts, whitespace, ShellCheck, `bash -n`, Python syntax, `verify_project.py`, `swiftlint`, and `swift-format`):

```bash
pre-commit run --all-files
```

## Local Verification Commands (Matching CI)

Run these commands locally before pushing a branch or opening a pull request:

```bash
# 1. Static project integrity checks (Swift delimiter balance, pure Foundation guard, SDEF/XML, icons)
python3 scripts/verify_project.py

# 2. Shell script syntax & ShellCheck
bash -n scripts/*.sh
shellcheck -x scripts/*.sh

# 3. Python script syntax
python3 -m py_compile scripts/*.py

# 4. SwiftLint (strict) & swift-format (advisory, macOS)
swiftlint lint --strict
swift-format lint --recursive Sources Tests Package.swift

# 5. Unit tests with code coverage
swift test --enable-code-coverage

# 6. Build Standoo.app (Release)
scripts/build_app.sh
```

## Guardrails

- `swiftlint lint --strict` and `shellcheck` are strictly enforced in CI and must exit `0` without disabling rules or adding `continue-on-error: true`.
- `swift-format lint` currently runs in advisory mode (without `--strict`) until a one-time `swift-format format -i --recursive Sources Tests Package.swift` baseline pass is run on macOS, at which point `--strict` can be enabled.
- Keep `Sources/StandooCore/` pure `Foundation`; `scripts/verify_project.py` enforces this boundary.
- Keep `Resources/Standoo.sdef` `<cocoa class="..."/>` bindings in sync with `@objc(...)` classes in `Sources/StandooApp/Automation/AppleScriptCommands.swift`.
- Third-party GitHub Actions in `.github/workflows/` must be pinned to full commit SHAs with minimal `permissions`.
