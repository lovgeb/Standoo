#!/usr/bin/env python3
"""Pure standard-library PNG generator for Standoo macOS AppIcon & AccentColor assets."""

import json
import math
import os
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APPICON_DIR = ROOT / "Resources" / "Assets.xcassets" / "AppIcon.appiconset"
ASSETS_DIR = ROOT / "Resources" / "Assets.xcassets"
ACCENT_DIR = ASSETS_DIR / "AccentColor.colorset"

SIZES = [16, 32, 64, 128, 256, 512, 1024]


def png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def write_png(path: Path, width: int, height: int, rgba_bytes: bytes) -> None:
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)  # Filter type 0 (None)
        raw.extend(rgba_bytes[y * stride:(y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    data = b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", ihdr) + png_chunk(b"IDAT", idat) + png_chunk(b"IEND", b"")
    path.write_bytes(data)


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def mix(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def blend_over(dst_r: float, dst_g: float, dst_b: float, dst_a: float,
               src_r: float, src_g: float, src_b: float, src_a: float):
    out_a = src_a + dst_a * (1.0 - src_a)
    if out_a <= 1e-6:
        return 0.0, 0.0, 0.0, 0.0
    out_r = (src_r * src_a + dst_r * dst_a * (1.0 - src_a)) / out_a
    out_g = (src_g * src_a + dst_g * dst_a * (1.0 - src_a)) / out_a
    out_b = (src_b * src_a + dst_b * dst_a * (1.0 - src_a)) / out_a
    return out_r, out_g, out_b, out_a


def sd_rounded_rect(x: float, y: float, half_w: float, half_h: float, r: float) -> float:
    dx = abs(x) - (half_w - r)
    dy = abs(y) - (half_h - r)
    outside = math.hypot(max(dx, 0.0), max(dy, 0.0))
    inside = min(max(dx, dy), 0.0)
    return outside + inside - r


def sd_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    denom = bax * bax + bay * bay
    h = clamp((pax * bax + pay * bay) / denom) if denom > 1e-9 else 0.0
    return math.hypot(pax - bax * h, pay - bay * h)


def render_icon(size: int) -> bytes:
    # Render into a 2x supersampled canvas for crisp small sizes, or direct for >=256
    render_sz = size if size >= 256 else size * 2
    buf = bytearray(render_sz * render_sz * 4)
    inv = 1.0 / render_sz
    aa = 1.6 * inv

    for py in range(render_sz):
        ny = (py + 0.5) * inv  # 0..1 top to bottom
        cy = ny - 0.5
        row_offset = py * render_sz * 4
        for px in range(render_sz):
            nx = (px + 0.5) * inv
            cx = nx - 0.5

            # macOS Big Sur / Sonoma / Sequoia squircle inset (0.824 box with ~0.185 corner radius)
            d_box = sd_rounded_rect(cx, cy, 0.412, 0.412, 0.095)
            alpha_box = 1.0 - smoothstep(-aa, aa, d_box)

            r = g = b = a = 0.0
            if alpha_box > 0.001:
                # Base serene deep-teal to indigo diagonal gradient
                t_diag = clamp((nx * 0.62 + ny * 0.78) - 0.14)
                bg_r = mix(11.0, 20.0, t_diag)
                bg_g = mix(56.0, 38.0, t_diag)
                bg_b = mix(74.0, 88.0, t_diag)

                # Soft emerald-cyan upper glow
                d_glow = math.hypot((nx - 0.36) * 1.1, (ny - 0.28) * 1.1)
                glow = math.exp(-d_glow * d_glow * 7.0)
                bg_r += glow * 34.0
                bg_g += glow * 112.0
                bg_b += glow * 114.0

                # Subtle warm horizon glow near bottom
                d_warm = math.hypot((nx - 0.68) * 1.0, (ny - 0.76) * 1.3)
                warm = math.exp(-d_warm * d_warm * 8.5)
                bg_r += warm * 24.0
                bg_g += warm * 68.0
                bg_b += warm * 78.0

                # Inner subtle glass rim highlight
                rim = smoothstep(-0.022, -0.004, d_box) * (1.0 - smoothstep(-0.004, aa, d_box))
                rim_light = clamp(1.15 - ny * 1.2) * 0.28 + 0.08
                bg_r = mix(bg_r, 200.0, rim * rim_light)
                bg_g = mix(bg_g, 245.0, rim * rim_light)
                bg_b = mix(bg_b, 242.0, rim * rim_light)

                r, g, b, a = bg_r, bg_g, bg_b, alpha_box

                # Outer halo ring (representing calm breathing & focus cycle)
                d_halo = abs(math.hypot(cx, cy + 0.01) - 0.285) - 0.012
                halo_a = (1.0 - smoothstep(-aa, aa, d_halo)) * 0.22
                r, g, b, a = blend_over(r, g, b, a, 146.0, 240.0, 228.0, halo_a)

                # Calm eye almond shape (two intersecting circular arcs)
                ey = cy - 0.035
                eye_r = 0.265
                d_upper = math.hypot(cx, ey + 0.145) - eye_r
                d_lower = math.hypot(cx, ey - 0.145) - eye_r
                d_eye_fill = max(d_upper, d_lower)
                d_eye_outline = abs(d_eye_fill) - 0.024

                # Soft interior tint
                eye_fill_a = (1.0 - smoothstep(-aa, aa, d_eye_fill)) * 0.14
                r, g, b, a = blend_over(r, g, b, a, 190.0, 250.0, 244.0, eye_fill_a)

                # Crisp white-mint eye contour
                eye_stroke_a = (1.0 - smoothstep(-aa, aa, d_eye_outline)) * 0.96
                r, g, b, a = blend_over(r, g, b, a, 238.0, 252.0, 250.0, eye_stroke_a)

                # Central iris dot with luminous teal-mint gradient
                d_iris = math.hypot(cx, ey) - 0.056
                iris_a = 1.0 - smoothstep(-aa, aa, d_iris)
                iris_t = clamp((ey + 0.056) / 0.112)
                r, g, b, a = blend_over(
                    r, g, b, a,
                    mix(164.0, 62.0, iris_t),
                    mix(252.0, 214.0, iris_t),
                    mix(238.0, 200.0, iris_t),
                    iris_a,
                )

                # Small specular sparkle in iris
                d_spark = math.hypot(cx + 0.017, ey + 0.018) - 0.015
                spark_a = (1.0 - smoothstep(-aa, aa, d_spark)) * 0.9
                r, g, b, a = blend_over(r, g, b, a, 255.0, 255.0, 255.0, spark_a)

                # Upward posture/horizon chevron above eye (Standoo "stand up & rise" motif)
                d_chev_l = sd_segment(cx, cy, -0.095, -0.175, 0.0, -0.245) - 0.020
                d_chev_r = sd_segment(cx, cy, 0.0, -0.245, 0.095, -0.175) - 0.020
                d_chev = min(d_chev_l, d_chev_r)
                chev_a = (1.0 - smoothstep(-aa, aa, d_chev)) * 0.95
                r, g, b, a = blend_over(r, g, b, a, 128.0, 240.0, 204.0, chev_a)

                # Grounding horizon arc below eye
                d_base = sd_segment(cx, cy, -0.11, 0.215, 0.11, 0.215) - 0.014
                base_a = (1.0 - smoothstep(-aa, aa, d_base)) * 0.55
                r, g, b, a = blend_over(r, g, b, a, 168.0, 236.0, 228.0, base_a)

            idx = row_offset + px * 4
            buf[idx] = int(clamp(r, 0.0, 255.0))
            buf[idx + 1] = int(clamp(g, 0.0, 255.0))
            buf[idx + 2] = int(clamp(b, 0.0, 255.0))
            buf[idx + 3] = int(clamp(a * 255.0, 0.0, 255.0))

    if render_sz == size:
        return bytes(buf)

    # 2x2 box downsample
    out = bytearray(size * size * 4)
    for y in range(size):
        for x in range(size):
            sr = sg = sb = sa = 0
            for dy in range(2):
                for dx in range(2):
                    idx = ((y * 2 + dy) * render_sz + (x * 2 + dx)) * 4
                    sr += buf[idx]
                    sg += buf[idx + 1]
                    sb += buf[idx + 2]
                    sa += buf[idx + 3]
            oi = (y * size + x) * 4
            out[oi] = sr >> 2
            out[oi + 1] = sg >> 2
            out[oi + 2] = sb >> 2
            out[oi + 3] = sa >> 2
    return bytes(out)


def write_contents_json() -> None:
    APPICON_DIR.mkdir(parents=True, exist_ok=True)
    ACCENT_DIR.mkdir(parents=True, exist_ok=True)

    (ASSETS_DIR / "Contents.json").write_text(json.dumps({
        "info": {"author": "xcode", "version": 1}
    }, indent=2) + "\n", encoding="utf-8")

    (ACCENT_DIR / "Contents.json").write_text(json.dumps({
        "colors": [
            {
                "color": {
                    "color-space": "srgb",
                    "components": {
                        "alpha": "1.000",
                        "blue": "0.690",
                        "green": "0.659",
                        "red": "0.141"
                    }
                },
                "idiom": "universal"
            },
            {
                "appearances": [
                    {"appearance": "luminosity", "value": "dark"}
                ],
                "color": {
                    "color-space": "srgb",
                    "components": {
                        "alpha": "1.000",
                        "blue": "0.780",
                        "green": "0.820",
                        "red": "0.280"
                    }
                },
                "idiom": "universal"
            }
        ],
        "info": {"author": "xcode", "version": 1}
    }, indent=2) + "\n", encoding="utf-8")

    entries = [
        ("16x16", "1x", "icon_16x16.png"),
        ("16x16", "2x", "icon_32x32.png"),
        ("32x32", "1x", "icon_32x32.png"),
        ("32x32", "2x", "icon_64x64.png"),
        ("128x128", "1x", "icon_128x128.png"),
        ("128x128", "2x", "icon_256x256.png"),
        ("256x256", "1x", "icon_256x256.png"),
        ("256x256", "2x", "icon_512x512.png"),
        ("512x512", "1x", "icon_512x512.png"),
        ("512x512", "2x", "icon_1024x1024.png"),
    ]
    images = [
        {
            "filename": fname,
            "idiom": "mac",
            "scale": scale,
            "size": sz,
        }
        for sz, scale, fname in entries
    ]
    (APPICON_DIR / "Contents.json").write_text(json.dumps({
        "images": images,
        "info": {"author": "xcode", "version": 1}
    }, indent=2) + "\n", encoding="utf-8")


def main() -> None:
    APPICON_DIR.mkdir(parents=True, exist_ok=True)
    for sz in SIZES:
        rgba = render_icon(sz)
        out_path = APPICON_DIR / f"icon_{sz}x{sz}.png"
        write_png(out_path, sz, sz, rgba)
        print(f"Generated {out_path.relative_to(ROOT)} ({sz}x{sz})")
    write_contents_json()
    print("Generated Assets.xcassets Contents.json files")


if __name__ == "__main__":
    main()
