#!/usr/bin/env python3
"""Static integrity verifier for the Standoo macOS Swift project."""

import argparse
import json
import plistlib
import re
import struct
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ERRORS = []
WARNINGS = []


def error(msg: str) -> None:
    ERRORS.append(msg)
    print(f"[ERROR] {msg}")


def check_swift_balance(path: Path) -> None:
    text = path.read_text(encoding="utf-8")
    n = len(text)
    i = 0
    stack = []
    line = 1
    opening = {"{": "}", "(": ")", "[": "]"}
    closing = {v: k for k, v in opening.items()}

    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""

        if ch == "\n":
            line += 1
            i += 1
            continue

        # Line comment
        if ch == "/" and nxt == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue

        # Block comment (supports nesting in Swift)
        if ch == "/" and nxt == "*":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if text[i] == "\n":
                    line += 1
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            if depth != 0:
                error(f"{path.relative_to(ROOT)}: unclosed block comment")
            continue

        # Triple-quoted string literal
        if text[i:i + 3] == '"""':
            start_line = line
            i += 3
            found_end = False
            while i < n:
                if text[i] == "\n":
                    line += 1
                if text[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if text[i:i + 3] == '"""':
                    i += 3
                    found_end = True
                    break
                i += 1
            if not found_end:
                error(f"{path.relative_to(ROOT)}:{start_line}: unclosed triple-quoted string")
            continue

        # Single-line string literal (with interpolation tracking ignored safely via balanced parens)
        if ch == '"':
            start_line = line
            i += 1
            found_end = False
            while i < n:
                c = text[i]
                if c == "\\" and i + 1 < n:
                    if text[i + 1] == "(":
                        # Skip nested interpolation expression until matching ')'
                        i += 2
                        pdepth = 1
                        while i < n and pdepth > 0:
                            ic = text[i]
                            if ic == "\n":
                                line += 1
                            elif ic == '"':
                                # Inner string inside interpolation
                                i += 1
                                while i < n:
                                    if text[i] == "\\" and i + 1 < n:
                                        i += 2
                                    elif text[i] == '"':
                                        i += 1
                                        break
                                    else:
                                        i += 1
                                continue
                            elif ic == "(":
                                pdepth += 1
                            elif ic == ")":
                                pdepth -= 1
                            i += 1
                        continue
                    i += 2
                    continue
                if c == "\n":
                    break
                if c == '"':
                    i += 1
                    found_end = True
                    break
                i += 1
            if not found_end:
                error(f"{path.relative_to(ROOT)}:{start_line}: unclosed string literal")
            continue

        if ch in opening:
            stack.append((ch, line))
        elif ch in closing:
            if not stack or stack[-1][0] != closing[ch]:
                error(f"{path.relative_to(ROOT)}:{line}: unmatched '{ch}'")
            else:
                stack.pop()
        i += 1

    for sym, sline in stack:
        error(f"{path.relative_to(ROOT)}:{sline}: unclosed '{sym}'")


def check_forbidden_and_hygiene(path: Path) -> None:
    text = path.read_text(encoding="utf-8")
    rel = path.relative_to(ROOT)

    forbidden = [
        ("CGDisplayCreateImage", "Unavailable in macOS 15 SDK; use ScreenCaptureKit SCScreenshotManager."),
        ("kAudioObjectPropertyElementMaster", "Deprecated; use kAudioObjectPropertyElementMain."),
        ("activate(ignoringOtherApps:", "Deprecated in macOS 14; use NSApp.activate()."),
        ("TODO:", "Unfinished TODO placeholder found."),
        ('fatalError("unimplemented")', "Unimplemented fatalError stub found."),
    ]
    for pattern, reason in forbidden:
        if pattern in text:
            error(f"{rel}: contains forbidden '{pattern}' — {reason}")

    # Pure Foundation guard for StandooCore
    if "Sources/StandooCore/" in str(rel).replace("\\", "/"):
        for ui_import in ("import AppKit", "import SwiftUI", "import Carbon", "import AVFoundation", "import ScreenCaptureKit"):
            if ui_import in text:
                error(f"{rel}: StandooCore must stay pure Foundation, found '{ui_import}'")

    # Ensure AppShortcutsProvider phrases always include \(.applicationName)
    if path.name == "AppIntentsSupport.swift":
        for match in re.finditer(r"phrases:\s*\[(.*?)\]", text, re.DOTALL):
            block = match.group(1)
            for phrase in re.findall(r'"([^"]+)"', block):
                if r"\(.applicationName)" not in phrase:
                    error(f"{rel}: AppShortcut phrase missing \\(.applicationName): '{phrase}'")

    # Static WCAG 2.2 accessibility lint rules and deprecated SwiftUI modifier guardrail for SwiftUI views
    if "Sources/StandooApp/" in str(rel).replace("\\", "/"):
        check_accessibility_lint(path, text, rel)
        check_deprecated_swiftui_modifiers(path, text, rel)


def _strip_swift_comments_and_strings(text: str) -> str:
    """Replace Swift comments and string contents with spaces, preserving newlines and offsets."""
    out = list(text)
    n = len(text)
    i = 0
    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""

        if ch == "/" and nxt == "/":
            while i < n and text[i] != "\n":
                out[i] = " "
                i += 1
            continue

        if ch == "/" and nxt == "*":
            depth = 1
            out[i] = " "
            out[i + 1] = " "
            i += 2
            while i < n and depth > 0:
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    out[i] = " "
                    out[i + 1] = " "
                    i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    out[i] = " "
                    out[i + 1] = " "
                    i += 2
                else:
                    if text[i] != "\n":
                        out[i] = " "
                    i += 1
            continue

        if text[i : i + 3] == '"""':
            out[i] = out[i + 1] = out[i + 2] = " "
            i += 3
            while i < n:
                if text[i] == "\\" and i + 1 < n:
                    if text[i] != "\n":
                        out[i] = " "
                    if text[i + 1] != "\n":
                        out[i + 1] = " "
                    i += 2
                    continue
                if text[i : i + 3] == '"""':
                    out[i] = out[i + 1] = out[i + 2] = " "
                    i += 3
                    break
                if text[i] != "\n":
                    out[i] = " "
                i += 1
            continue

        if ch == '"':
            out[i] = " "
            i += 1
            while i < n:
                c = text[i]
                if c == "\\" and i + 1 < n:
                    if text[i + 1] == "(":
                        out[i] = " "
                        out[i + 1] = " "
                        i += 2
                        pdepth = 1
                        while i < n and pdepth > 0:
                            ic = text[i]
                            if ic == "\n":
                                pass
                            elif ic == '"':
                                out[i] = " "
                                i += 1
                                while i < n:
                                    if text[i] == "\\" and i + 1 < n:
                                        if text[i] != "\n":
                                            out[i] = " "
                                        if text[i + 1] != "\n":
                                            out[i + 1] = " "
                                        i += 2
                                    elif text[i] == '"':
                                        out[i] = " "
                                        i += 1
                                        break
                                    else:
                                        if text[i] != "\n":
                                            out[i] = " "
                                        i += 1
                                continue
                            else:
                                if ic == "(":
                                    pdepth += 1
                                elif ic == ")":
                                    pdepth -= 1
                                out[i] = " "
                            i += 1
                        continue
                    if text[i] != "\n":
                        out[i] = " "
                    if text[i + 1] != "\n":
                        out[i + 1] = " "
                    i += 2
                    continue
                if c == "\n":
                    break
                if c == '"':
                    out[i] = " "
                    i += 1
                    break
                out[i] = " "
                i += 1
            continue

        i += 1

    return "".join(out)


def _find_matching_delimiter(text: str, open_idx: int, open_ch: str = "(", close_ch: str = ")") -> int:
    depth = 0
    for idx in range(open_idx, len(text)):
        ch = text[idx]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return idx
    return -1


def _split_top_level(expr: str, sep: str) -> list[str]:
    parts: list[str] = []
    depth_paren = depth_brace = depth_bracket = 0
    start = 0
    for idx, ch in enumerate(expr):
        if ch == "(":
            depth_paren += 1
        elif ch == ")":
            depth_paren -= 1
        elif ch == "{":
            depth_brace += 1
        elif ch == "}":
            depth_brace -= 1
        elif ch == "[":
            depth_bracket += 1
        elif ch == "]":
            depth_bracket -= 1
        elif ch == sep and depth_paren == 0 and depth_brace == 0 and depth_bracket == 0:
            parts.append(expr[start:idx])
            start = idx + 1
    parts.append(expr[start:])
    return parts


def _split_top_level_ternary(expr: str) -> tuple[str, str] | None:
    """If expr is a top-level ternary `cond ? a : b`, return `(a, b)`."""
    depth_paren = depth_brace = depth_bracket = 0
    q_idx = -1
    nested_q = 0
    for idx, ch in enumerate(expr):
        if ch == "(":
            depth_paren += 1
        elif ch == ")":
            depth_paren -= 1
        elif ch == "{":
            depth_brace += 1
        elif ch == "}":
            depth_brace -= 1
        elif ch == "[":
            depth_bracket += 1
        elif ch == "]":
            depth_bracket -= 1
        elif depth_paren == 0 and depth_brace == 0 and depth_bracket == 0:
            if ch == "?":
                # Ignore optional chaining or nil-coalescing (`?.`, `??`)
                nxt = expr[idx + 1] if idx + 1 < len(expr) else ""
                prev = expr[idx - 1] if idx > 0 else ""
                if nxt in (".", "?") or prev == "?":
                    continue
                if q_idx == -1:
                    q_idx = idx
                else:
                    nested_q += 1
            elif ch == ":" and q_idx != -1:
                if nested_q == 0:
                    return expr[q_idx + 1 : idx].strip(), expr[idx + 1 :].strip()
                nested_q -= 1
    return None


def _strip_wrapping_parens(expr: str) -> str:
    expr = expr.strip()
    while expr.startswith("(") and expr.endswith(")"):
        if _find_matching_delimiter(expr, 0, "(", ")") == len(expr) - 1:
            expr = expr[1:-1].strip()
        else:
            break
    return expr


def _consume_balanced_call_suffix(expr: str, pos: int) -> int:
    """If expr[pos:] starts with `(...)`, return index after matching `)`, else pos."""
    n = len(expr)
    while pos < n and expr[pos].isspace():
        pos += 1
    if pos < n and expr[pos] == "(":
        end = _find_matching_delimiter(expr, pos, "(", ")")
        return end + 1 if end != -1 else -1
    return pos


def _is_pure_shape_style_expr(expr: str) -> bool:
    """Return True if expr is a pure SwiftUI ShapeStyle (Color, Gradient, Material, etc.) with no View modifiers."""
    expr = _strip_wrapping_parens(expr)
    if not expr:
        return False

    ternary = _split_top_level_ternary(expr)
    if ternary is not None:
        true_branch, false_branch = ternary
        return _is_pure_shape_style_expr(true_branch) and _is_pure_shape_style_expr(false_branch)

    # Pure gradient or AnyShapeStyle initializer with no chained View modifiers
    grad_match = re.match(
        r"^(?:LinearGradient|RadialGradient|AngularGradient|EllipticalGradient|MeshGradient|AnyShapeStyle)\s*\(",
        expr,
    )
    if grad_match:
        end = _find_matching_delimiter(expr, grad_match.end() - 1, "(", ")")
        return end != -1 and expr[end + 1 :].strip() == ""

    # Pure Color(...) or Color.<member> or DesignTokens.<color> or leading-dot Color/Material literal,
    # optionally followed only by .opacity(...)
    color_head = re.match(
        r"^(?:"
        r"Color\s*(?=\()|"
        r"Color\.[A-Za-z_]\w*|"
        r"DesignTokens\.[A-Za-z_]\w*|"
        r"\.(?:clear|black|white|red|green|blue|orange|yellow|pink|purple|gray|mint|teal|cyan|indigo|brown|"
        r"primary|secondary|accentColor|ultraThinMaterial|thinMaterial|regularMaterial|thickMaterial|"
        r"ultraThickMaterial|bar)\b"
        r")",
        expr,
    )
    if color_head:
        pos = color_head.end()
        pos = _consume_balanced_call_suffix(expr, pos)
        if pos == -1:
            return False
        rest = expr[pos:].strip()
        while rest:
            op_match = re.match(r"^\.\s*opacity\s*\(", rest)
            if not op_match:
                return False
            end = _find_matching_delimiter(rest, op_match.end() - 1, "(", ")")
            if end == -1:
                return False
            rest = rest[end + 1 :].strip()
        return True

    return False


def check_deprecated_swiftui_modifiers(path: Path, text: str, rel: Path) -> None:
    """Flag deprecated direct-View .background(_:alignment:) and .overlay(_:alignment:) calls."""
    clean = _strip_swift_comments_and_strings(text)
    for match in re.finditer(r"\.(background|overlay)\s*\(", clean):
        modifier = match.group(1)
        open_idx = match.end() - 1
        close_idx = _find_matching_delimiter(clean, open_idx, "(", ")")
        if close_idx == -1:
            continue

        # Trailing-closure overloads such as `.overlay(alignment: .top) { ... }` are modern
        lookahead = close_idx + 1
        while lookahead < len(clean) and clean[lookahead].isspace():
            lookahead += 1
        if lookahead < len(clean) and clean[lookahead] == "{":
            continue

        arg_clean = clean[open_idx + 1 : close_idx].strip()
        if not arg_clean:
            continue

        # Allow ShapeStyle overloads with `in:` or `ignoresSafeAreaEdges:` parameters
        top_args = _split_top_level(arg_clean, ",")
        if len(top_args) >= 2 and any(
            re.match(r"^\s*(?:in|ignoresSafeAreaEdges)\s*:", part) for part in top_args[1:]
        ):
            continue

        if len(top_args) == 1 and _is_pure_shape_style_expr(top_args[0]):
            continue

        line_no = text[: match.start()].count("\n") + 1
        error(
            f"{rel}:{line_no}: deprecated direct-View .{modifier}(...) call; "
            f"use .{modifier} {{ ... }} closure syntax or a ShapeStyle overload"
        )


def check_accessibility_lint(path: Path, text: str, rel: Path) -> None:
    lines = text.splitlines()
    for idx, line in enumerate(lines, start=1):
        stripped = line.lstrip()
        if stripped.startswith("//"):
            continue
        if re.search(r'\bToggle\(\s*""\s*,', line):
            error(f"{rel}:{idx}: empty-label Toggle(\"\", ...) fails VoiceOver accessibility; use HiddenLabelToggle or a descriptive label")
        if re.search(r'\bPicker\(\s*""\s*,', line):
            error(f"{rel}:{idx}: empty-label Picker(\"\", ...) fails VoiceOver accessibility; use HiddenLabelPicker or a descriptive label")

    # Skip shared primitive definitions where AccessibleIconButton / DismissIconButton wrap Button with .accessibilityLabel(label)
    if path.name == "AccessibleControls.swift":
        return

    # Flag icon-only Buttons whose label renders only Image(systemName: ...) without .accessibilityLabel(...)
    button_pattern = re.compile(
        r"\bButton\s*(?:\([^)]*\))?\s*\{[^{}]*\}\s*label:\s*\{([^{}]*)\}|\bButton\s*\(action:[^)]*\)\s*\{([^{}]*)\}",
        re.DOTALL,
    )
    for match in button_pattern.finditer(text):
        label_body = match.group(1) if match.group(1) is not None else match.group(2)
        if not label_body:
            continue
        if "Image(systemName:" in label_body and "Text(" not in label_body and "Label(" not in label_body:
            # Look ahead up to 300 chars after the Button block for .accessibilityLabel(
            lookahead = text[match.end():match.end() + 300]
            if ".accessibilityLabel(" not in label_body and ".accessibilityLabel(" not in lookahead:
                line_no = text[:match.start()].count("\n") + 1
                error(
                    f"{rel}:{line_no}: icon-only Button renders Image(systemName:) without .accessibilityLabel(...); "
                    "use AccessibleIconButton, DismissIconButton, or add .accessibilityLabel(...)"
                )


def check_xml_and_sdef() -> None:
    xml_files = [
        ROOT / "Resources" / "Info.plist",
        ROOT / "Resources" / "Standoo.entitlements",
        ROOT / "Resources" / "Standoo.sdef",
    ]
    for xf in xml_files:
        if not xf.exists():
            error(f"Missing required XML file: {xf.relative_to(ROOT)}")
            continue
        try:
            ET.parse(xf)
        except ET.ParseError as exc:
            error(f"{xf.relative_to(ROOT)}: invalid XML ({exc})")

    sdef_path = ROOT / "Resources" / "Standoo.sdef"
    cmd_swift = ROOT / "Sources" / "StandooApp" / "Automation" / "AppleScriptCommands.swift"
    if sdef_path.exists() and cmd_swift.exists():
        tree = ET.parse(sdef_path)
        sdef_classes = [el.attrib["class"] for el in tree.findall(".//command/cocoa") if "class" in el.attrib]
        swift_text = cmd_swift.read_text(encoding="utf-8")
        objc_classes = set(re.findall(r"@objc\(([^)]+)\)", swift_text))
        for cls in sdef_classes:
            if cls not in objc_classes:
                error(f"Standoo.sdef references class '{cls}' missing @objc({cls}) in AppleScriptCommands.swift")
        if not sdef_classes:
            error("Standoo.sdef defines zero cocoa command classes")
        else:
            print(f"[OK] Verified {len(sdef_classes)} AppleScript command bindings match @objc classes")


def check_workflow_upload_retention(wf_path: Path, data: object) -> None:
    if not isinstance(data, dict):
        return
    jobs = data.get("jobs")
    if not isinstance(jobs, dict):
        return
    rel = wf_path.relative_to(ROOT)
    upload_count = 0
    for job_name, job_cfg in jobs.items():
        if not isinstance(job_cfg, dict):
            continue
        steps = job_cfg.get("steps")
        if not isinstance(steps, list):
            continue
        for idx, step in enumerate(steps, start=1):
            if not isinstance(step, dict):
                continue
            uses = step.get("uses")
            if not isinstance(uses, str) or not uses.startswith("actions/upload-artifact@"):
                continue
            upload_count += 1
            step_label = step.get("name") or f"step #{idx}"
            with_cfg = step.get("with")
            retention = with_cfg.get("retention-days") if isinstance(with_cfg, dict) else None
            if not isinstance(retention, int) or isinstance(retention, bool) or retention <= 0:
                error(
                    f"{rel}: job '{job_name}' step '{step_label}' uses actions/upload-artifact "
                    "without a positive integer 'retention-days'"
                )
    if upload_count > 0:
        print(f"[OK] Verified retention-days on {upload_count} artifact upload(s) in {rel}")


def check_yaml_files(require_yaml: bool = False) -> None:
    workflows_dir = ROOT / ".github" / "workflows"
    workflow_files = []
    if workflows_dir.exists():
        workflow_files = sorted(workflows_dir.glob("*.yml")) + sorted(workflows_dir.glob("*.yaml"))
    if not workflow_files:
        error("No workflow YAML files found in .github/workflows/")

    yaml_files = [
        ROOT / "project.yml",
        ROOT / ".pre-commit-config.yaml",
        ROOT / ".swiftlint.yml",
        *workflow_files,
    ]
    workflow_set = set(workflow_files)

    try:
        import yaml  # type: ignore
    except ImportError:
        yaml = None

    if yaml is None and require_yaml:
        error("PyYAML is required when --require-yaml is set, but the 'yaml' module is not installed.")
        return

    if yaml is None:
        warning_msg = "PyYAML not installed; falling back to basic tab indentation check (full YAML parsing skipped)."
        WARNINGS.append(warning_msg)
        print(f"[WARN] {warning_msg}")

    for yf in yaml_files:
        if not yf.exists():
            error(f"Missing YAML file: {yf.relative_to(ROOT)}")
            continue
        raw = yf.read_text(encoding="utf-8")
        if yaml is not None:
            try:
                parsed = yaml.safe_load(raw)
                print(f"[OK] Valid YAML: {yf.relative_to(ROOT)}")
                if yf in workflow_set:
                    check_workflow_upload_retention(yf, parsed)
            except Exception as exc:
                error(f"{yf.relative_to(ROOT)}: invalid YAML ({exc})")
        else:
            if "\t" in raw:
                error(f"{yf.relative_to(ROOT)}: contains tab indentation")
            else:
                print(f"[OK] Basic YAML check passed (PyYAML not installed): {yf.relative_to(ROOT)}")


def check_json_files() -> None:
    json_files = [ROOT / ".swift-format"]
    for jf in json_files:
        if not jf.exists():
            error(f"Missing JSON file: {jf.relative_to(ROOT)}")
            continue
        try:
            json.loads(jf.read_text(encoding="utf-8"))
            print(f"[OK] Valid JSON: {jf.relative_to(ROOT)}")
        except Exception as exc:
            error(f"{jf.relative_to(ROOT)}: invalid JSON ({exc})")


def check_repo_hygiene() -> None:
    binary_extensions = {
        ".png", ".jpg", ".jpeg", ".gif", ".icns", ".ico", ".pdf",
        ".zip", ".dmg", ".woff", ".woff2", ".ttf", ".otf", ".mp3", ".wav", ".m4a",
    }
    try:
        proc = subprocess.run(
            ["git", "ls-files", "-z"],
            cwd=ROOT,
            capture_output=True,
            check=True,
        )
    except Exception as exc:
        error(f"Failed to enumerate tracked files with 'git ls-files -z': {exc}")
        return

    entries = [p for p in proc.stdout.decode("utf-8", errors="surrogateescape").split("\x00") if p]
    scanned = 0
    for rel_str in entries:
        path = ROOT / rel_str
        if not path.is_file() or path.is_symlink():
            continue
        if path.suffix.lower() in binary_extensions:
            continue
        data = path.read_bytes()
        if b"\x00" in data:
            continue
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            continue

        scanned += 1
        if len(data) > 0 and not data.endswith(b"\n"):
            error(f"{rel_str}: missing final newline at end of file")

        for line_no, raw_line in enumerate(text.splitlines(), start=1):
            stripped_cr = raw_line.rstrip("\r")
            if (
                stripped_cr.startswith("<<<<<<< ")
                or stripped_cr.startswith(">>>>>>> ")
                or stripped_cr.startswith("||||||| ")
                or stripped_cr == "======="
                or stripped_cr.startswith("======= ")
            ):
                error(f"{rel_str}:{line_no}: merge conflict marker found")
            if stripped_cr != stripped_cr.rstrip(" \t"):
                error(f"{rel_str}:{line_no}: trailing whitespace found")

    print(f"[OK] Checked repository text hygiene across {scanned} tracked text files")


def check_icon_pngs() -> None:
    icon_dir = ROOT / "Resources" / "Assets.xcassets" / "AppIcon.appiconset"
    expected_sizes = [16, 32, 64, 128, 256, 512, 1024]
    for sz in expected_sizes:
        p = icon_dir / f"icon_{sz}x{sz}.png"
        if not p.exists():
            error(f"Missing app icon: {p.relative_to(ROOT)}")
            continue
        data = p.read_bytes()
        if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 24:
            error(f"{p.relative_to(ROOT)}: invalid PNG header")
            continue
        w, h = struct.unpack(">II", data[16:24])
        if (w, h) != (sz, sz):
            error(f"{p.relative_to(ROOT)}: expected {sz}x{sz}, got {w}x{h}")
    print(f"[OK] Verified {len(expected_sizes)} PNG app icon assets")


def check_version_single_source() -> None:
    plist_path = ROOT / "Resources" / "Info.plist"
    if plist_path.exists():
        try:
            with plist_path.open("rb") as fh:
                plist_data = plistlib.load(fh)
        except Exception as exc:
            error(f"Resources/Info.plist: failed to parse plist ({exc})")
        else:
            expected_placeholders = {
                "CFBundleShortVersionString": "$(MARKETING_VERSION)",
                "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
            }
            for key, expected in expected_placeholders.items():
                actual = plist_data.get(key)
                if actual != expected:
                    error(
                        f"Resources/Info.plist: {key} must be '{expected}' (single-source from project.yml), "
                        f"got {actual!r}"
                    )
            if all(plist_data.get(k) == v for k, v in expected_placeholders.items()):
                print("[OK] Verified Resources/Info.plist uses $(MARKETING_VERSION) and $(CURRENT_PROJECT_VERSION)")

    project_yml = ROOT / "project.yml"
    if not project_yml.exists():
        return

    raw = project_yml.read_text(encoding="utf-8")
    marketing_version = None
    current_project_version = None
    try:
        import yaml  # type: ignore

        spec = yaml.safe_load(raw)
        base_settings = (
            spec.get("targets", {})
            .get("Standoo", {})
            .get("settings", {})
            .get("base", {})
            if isinstance(spec, dict)
            else {}
        )
        if isinstance(base_settings, dict):
            mv = base_settings.get("MARKETING_VERSION")
            cpv = base_settings.get("CURRENT_PROJECT_VERSION")
            marketing_version = str(mv).strip() if mv is not None else ""
            current_project_version = str(cpv).strip() if cpv is not None else ""
    except ImportError:
        mv_match = re.search(r"^\s*MARKETING_VERSION:\s*[\"']?([^\"'#\n]+?)[\"']?\s*(?:#.*)?$", raw, re.MULTILINE)
        cpv_match = re.search(r"^\s*CURRENT_PROJECT_VERSION:\s*[\"']?([^\"'#\n]+?)[\"']?\s*(?:#.*)?$", raw, re.MULTILINE)
        marketing_version = mv_match.group(1).strip() if mv_match else ""
        current_project_version = cpv_match.group(1).strip() if cpv_match else ""
    except Exception:
        # Invalid YAML is already reported by check_yaml_files
        return

    if not marketing_version:
        error("project.yml: targets.Standoo.settings.base.MARKETING_VERSION must be defined and non-empty")
    if not current_project_version:
        error("project.yml: targets.Standoo.settings.base.CURRENT_PROJECT_VERSION must be defined and non-empty")
    if marketing_version and current_project_version:
        print(
            f"[OK] Verified project.yml version settings "
            f"(MARKETING_VERSION={marketing_version}, CURRENT_PROJECT_VERSION={current_project_version})"
        )


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Static integrity verifier for the Standoo macOS Swift project."
    )
    parser.add_argument(
        "--require-yaml",
        action="store_true",
        help="Fail with non-zero exit status if PyYAML is unavailable instead of falling back to basic checks.",
    )
    parser.add_argument(
        "--check-hygiene",
        action="store_true",
        help="Scan git-tracked text files for merge conflict markers, trailing whitespace, and missing final newlines.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()

    swift_files = sorted(ROOT.glob("Sources/**/*.swift")) + sorted(ROOT.glob("Tests/**/*.swift"))
    swift_files.append(ROOT / "Package.swift")
    swift_files = [p for p in swift_files if p.exists()]

    for sf in swift_files:
        check_swift_balance(sf)
        check_forbidden_and_hygiene(sf)

    print(f"[OK] Scanned {len(swift_files)} Swift files")
    check_xml_and_sdef()
    check_yaml_files(require_yaml=args.require_yaml)
    check_json_files()
    check_version_single_source()
    check_icon_pngs()
    if args.check_hygiene:
        check_repo_hygiene()

    if ERRORS:
        print(f"\nFAILED with {len(ERRORS)} error(s).")
        sys.exit(1)

    print("\nALL CHECKS PASSED (0 errors).")


if __name__ == "__main__":
    main()
