#!/usr/bin/env python3
"""Generate iOS AppIcon PNGs for Quanty from the canonical brand icon-512.png.

Usage:
    python scripts/generate_icons.py [--source <path-to-icon-512.png>]

The AppIcon set requires opaque (no alpha) PNGs. The brand source is RGBA, so
every output is flattened onto the Quanty obsidian (#070812) background before
resizing. Sizes above 512 px are upscaled with Lanczos from the 512 px master.
"""
from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SOURCE = Path(r"C:\New folder (2)\brand\quanty-v2\icon-512.png")
TARGET_DIR = ROOT / "Quanty" / "Resources" / "Assets.xcassets" / "AppIcon.appiconset"
OBSIDIAN = (0x07, 0x08, 0x12, 255)

# (idiom, size in points, scale, filename)
ICON_SPECS = [
    ("iphone", 20, 2, "icon-iphone-20@2x.png"),
    ("iphone", 20, 3, "icon-iphone-20@3x.png"),
    ("iphone", 29, 2, "icon-iphone-29@2x.png"),
    ("iphone", 29, 3, "icon-iphone-29@3x.png"),
    ("iphone", 40, 2, "icon-iphone-40@2x.png"),
    ("iphone", 40, 3, "icon-iphone-40@3x.png"),
    ("iphone", 60, 2, "icon-iphone-60@2x.png"),
    ("iphone", 60, 3, "icon-iphone-60@3x.png"),
    ("ipad", 20, 1, "icon-ipad-20.png"),
    ("ipad", 20, 2, "icon-ipad-20@2x.png"),
    ("ipad", 29, 1, "icon-ipad-29.png"),
    ("ipad", 29, 2, "icon-ipad-29@2x.png"),
    ("ipad", 40, 1, "icon-ipad-40.png"),
    ("ipad", 40, 2, "icon-ipad-40@2x.png"),
    ("ipad", 76, 1, "icon-ipad-76.png"),
    ("ipad", 76, 2, "icon-ipad-76@2x.png"),
    ("ipad", 83.5, 2, "icon-ipad-83.5@2x.png"),
    ("ios-marketing", 1024, 1, "icon-1024.png"),
]


def flatten(source: Image.Image) -> Image.Image:
    if source.mode == "RGBA":
        base = Image.new("RGBA", source.size, OBSIDIAN)
        return Image.alpha_composite(base, source).convert("RGB")
    return source.convert("RGB")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE)
    args = parser.parse_args()

    if not args.source.exists():
        print(f"error: source icon not found: {args.source}")
        return 1

    master = flatten(Image.open(args.source).convert("RGBA"))
    TARGET_DIR.mkdir(parents=True, exist_ok=True)

    for _idiom, points, scale, filename in ICON_SPECS:
        pixels = int(round(points * scale))
        image = master.resize((pixels, pixels), Image.LANCZOS)
        image.save(TARGET_DIR / filename, format="PNG", optimize=True)
        print(f"wrote {filename} ({pixels}x{pixels})")

    contents = {
        "images": [
            {
                "idiom": idiom,
                "size": f"{points:g}x{points:g}",
                "scale": f"{scale}x",
                "filename": filename,
            }
            for idiom, points, scale, filename in ICON_SPECS
        ],
        "info": {"author": "xcode", "version": 1},
    }
    import json

    (TARGET_DIR / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n", encoding="utf-8")
    print(f"wrote Contents.json with {len(ICON_SPECS)} entries")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

