#!/usr/bin/env python3
"""Generates branded Global Mangrove Watch launcher icons for Android, iOS & Web.

Uses the exact 8-dot mangrove mark geometry from
`lib/features/map/widgets/gmw_logo_mark.dart`, rendered in pure white (#FFFFFF)
on Mangrove Extent teal (#00C5BD, GmwColors.mangroveExtent) at 4x supersampling.
"""

from __future__ import annotations

from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent

# Exact normalized 8-dot geometry from GmwLogoMark (cx, cy, radius).
GMW_DOTS: list[tuple[float, float, float]] = [
    (0.50, 0.93, 0.056),
    (0.50, 0.10, 0.101),
    (0.18, 0.24, 0.090),
    (0.11, 0.50, 0.079),
    (0.30, 0.74, 0.067),
    (0.73, 0.74, 0.067),
    (0.82, 0.24, 0.090),
    (0.89, 0.50, 0.079),
]

TEAL_BG = (0, 197, 189)  # #00C5BD (GmwColors.mangroveExtent)
WHITE_FG = (255, 255, 255)


def render_icon(
    *,
    size: int,
    mark_scale: float,
    transparent_bg: bool,
    supersample: int = 4,
) -> Image.Image:
    hi = size * supersample
    if transparent_bg:
        canvas = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
        fill = (*WHITE_FG, 255)
    else:
        canvas = Image.new("RGB", (hi, hi), TEAL_BG)
        fill = WHITE_FG

    draw = ImageDraw.Draw(canvas)
    mark_size = hi * mark_scale
    offset = (hi - mark_size) / 2.0

    for cx, cy, r in GMW_DOTS:
        px = offset + cx * mark_size
        py = offset + cy * mark_size
        pr = r * mark_size
        draw.ellipse((px - pr, py - pr, px + pr, py + pr), fill=fill)

    return canvas.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    master_full = render_icon(size=1024, mark_scale=0.76, transparent_bg=False)
    master_fg = render_icon(size=1024, mark_scale=0.56, transparent_bg=True)

    # 1. Master icon asset
    master_path = ROOT / "assets" / "icons" / "gmw_app_icon.png"
    master_path.parent.mkdir(parents=True, exist_ok=True)
    master_full.save(master_path, format="PNG", optimize=True)
    print(f"Wrote {master_path.relative_to(ROOT)} (1024x1024 RGB)")

    # 2. Android legacy mipmap launcher icons (opaque RGB)
    android_legacy = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    res_dir = ROOT / "android" / "app" / "src" / "main" / "res"
    for folder, px in android_legacy.items():
        out = res_dir / folder / "ic_launcher.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        master_full.resize((px, px), Image.Resampling.LANCZOS).save(
            out, format="PNG", optimize=True
        )
        print(f"Wrote {out.relative_to(ROOT)} ({px}x{px} RGB)")

    # 3. Android Adaptive Icon foreground layers (transparent RGBA, safe zone)
    android_fg = {
        "mipmap-mdpi": 108,
        "mipmap-hdpi": 162,
        "mipmap-xhdpi": 216,
        "mipmap-xxhdpi": 324,
        "mipmap-xxxhdpi": 432,
    }
    for folder, px in android_fg.items():
        out = res_dir / folder / "ic_launcher_foreground.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        master_fg.resize((px, px), Image.Resampling.LANCZOS).save(
            out, format="PNG", optimize=True
        )
        print(f"Wrote {out.relative_to(ROOT)} ({px}x{px} RGBA)")

    # 4. iOS AppIcon.appiconset (opaque RGB, no alpha channel per App Store rules)
    ios_dir = (
        ROOT / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    )
    ios_icons = {
        "Icon-App-20x20@1x.png": 20,
        "Icon-App-20x20@2x.png": 40,
        "Icon-App-20x20@3x.png": 60,
        "Icon-App-29x29@1x.png": 29,
        "Icon-App-29x29@2x.png": 58,
        "Icon-App-29x29@3x.png": 87,
        "Icon-App-40x40@1x.png": 40,
        "Icon-App-40x40@2x.png": 80,
        "Icon-App-40x40@3x.png": 120,
        "Icon-App-60x60@2x.png": 120,
        "Icon-App-60x60@3x.png": 180,
        "Icon-App-76x76@1x.png": 76,
        "Icon-App-76x76@2x.png": 152,
        "Icon-App-83.5x83.5@2x.png": 167,
        "Icon-App-1024x1024@1x.png": 1024,
    }
    for filename, px in ios_icons.items():
        out = ios_dir / filename
        img = (
            master_full
            if px == 1024
            else master_full.resize((px, px), Image.Resampling.LANCZOS)
        )
        img.save(out, format="PNG", optimize=True)
        print(f"Wrote {out.relative_to(ROOT)} ({px}x{px} RGB)")

    # 5. Web favicon & PWA icons (opaque RGB)
    web_dir = ROOT / "web"
    web_icons = {
        "favicon.png": 64,
        "icons/Icon-192.png": 192,
        "icons/Icon-512.png": 512,
        "icons/Icon-maskable-192.png": 192,
        "icons/Icon-maskable-512.png": 512,
    }
    for rel_path, px in web_icons.items():
        out = web_dir / rel_path
        out.parent.mkdir(parents=True, exist_ok=True)
        master_full.resize((px, px), Image.Resampling.LANCZOS).save(
            out, format="PNG", optimize=True
        )
        print(f"Wrote {out.relative_to(ROOT)} ({px}x{px} RGB)")


if __name__ == "__main__":
    main()
