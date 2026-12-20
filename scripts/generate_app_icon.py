#!/usr/bin/env python3
"""Generate the complete macOS AppIcon.appiconset and master 1024x1024 PNGs."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter


def make_macos_squircle_icon(src: Image.Image, size: int = 1024) -> Image.Image:
    """Apply macOS Big Sur / Sequoia icon grid padding and rounded-rect mask."""
    # Apple HIG grid: 824x824 icon tile centered in 1024x1024 transparent canvas
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    tile_size = round(size * 824 / 1024)
    offset = (size - tile_size) // 2
    radius = round(tile_size * 0.2237)

    # Render supersampled mask for smooth anti-aliased edges
    ss = 4
    mask_hi = Image.new("L", (tile_size * ss, tile_size * ss), 0)
    draw = ImageDraw.Draw(mask_hi)
    draw.rounded_rectangle(
        (0, 0, tile_size * ss - 1, tile_size * ss - 1),
        radius=radius * ss,
        fill=255,
    )
    mask = mask_hi.resize((tile_size, tile_size), Image.Resampling.LANCZOS)

    # Soft macOS drop shadow
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shadow_tile = Image.new("RGBA", (tile_size, tile_size), (0, 0, 0, 120))
    shadow.paste(shadow_tile, (offset, offset + round(size * 10 / 1024)), mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=round(size * 14 / 1024)))
    canvas = Image.alpha_composite(canvas, shadow)

    # Resize source art to fill tile cleanly
    art = src.convert("RGBA").resize((tile_size, tile_size), Image.Resampling.LANCZOS)

    # Subtle 1px inner specular rim highlight
    rim = Image.new("RGBA", (tile_size * ss, tile_size * ss), (0, 0, 0, 0))
    rim_draw = ImageDraw.Draw(rim)
    rim_draw.rounded_rectangle(
        (2, 2, tile_size * ss - 3, tile_size * ss - 3),
        radius=radius * ss,
        outline=(255, 255, 255, 42),
        width=max(2, ss),
    )
    rim_small = rim.resize((tile_size, tile_size), Image.Resampling.LANCZOS)
    art = Image.alpha_composite(art, rim_small)

    # Composite masked tile onto canvas
    canvas.paste(art, (offset, offset), mask)
    return canvas


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: generate_app_icon.py <source_image_path>")
        sys.exit(1)

    src_path = Path(sys.argv[1]).expanduser().resolve()
    repo_root = Path(__file__).resolve().parent.parent
    appicon_dir = repo_root / "App/Resources/Assets.xcassets/AppIcon.appiconset"
    docs_assets = repo_root / "docs/assets"
    site_dir = repo_root / "docs/site"
    appicon_dir.mkdir(parents=True, exist_ok=True)
    docs_assets.mkdir(parents=True, exist_ok=True)
    site_dir.mkdir(parents=True, exist_ok=True)

    src = Image.open(src_path).convert("RGBA")

    # Full-bleed 1024x1024 master artwork
    full_bleed = src.resize((1024, 1024), Image.Resampling.LANCZOS)
    full_bleed.save(docs_assets / "icon_1024x1024_fullbleed.png", format="PNG")

    # macOS squircle-masked 1024x1024 master
    macos_master = make_macos_squircle_icon(src, size=1024)
    macos_master.save(docs_assets / "icon_1024x1024_macos.png", format="PNG")
    macos_master.resize((512, 512), Image.Resampling.LANCZOS).save(
        site_dir / "app-icon.png", format="PNG"
    )
    macos_master.resize((192, 192), Image.Resampling.LANCZOS).save(
        site_dir / "favicon.png", format="PNG"
    )

    specs = [
        ("16x16", "1x", 16),
        ("16x16", "2x", 32),
        ("32x32", "1x", 32),
        ("32x32", "2x", 64),
        ("128x128", "1x", 128),
        ("128x128", "2x", 256),
        ("256x256", "1x", 256),
        ("256x256", "2x", 512),
        ("512x512", "1x", 512),
        ("512x512", "2x", 1024),
    ]

    images_json = []
    for size_label, scale_label, px in specs:
        filename = f"icon_{size_label}@{scale_label}.png"
        resized = macos_master.resize((px, px), Image.Resampling.LANCZOS)
        resized.save(appicon_dir / filename, format="PNG")
        images_json.append(
            {
                "filename": filename,
                "idiom": "mac",
                "scale": scale_label,
                "size": size_label,
            }
        )

    contents = {
        "images": images_json,
        "info": {
            "author": "xcode",
            "version": 1,
        },
    }
    (appicon_dir / "Contents.json").write_text(
        json.dumps(contents, indent=2) + "\n", encoding="utf-8"
    )

    # Also write Assets.xcassets root Contents.json & AccentColor.colorset
    assets_root = repo_root / "App/Resources/Assets.xcassets"
    (assets_root / "Contents.json").write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n",
        encoding="utf-8",
    )
    accent_dir = assets_root / "AccentColor.colorset"
    accent_dir.mkdir(parents=True, exist_ok=True)
    accent_json = {
        "colors": [
            {
                "color": {
                    "color-space": "srgb",
                    "components": {
                        "alpha": "1.000",
                        "blue": "0.965",
                        "green": "0.361",
                        "red": "0.545",
                    },
                },
                "idiom": "universal",
            }
        ],
        "info": {"author": "xcode", "version": 1},
    }
    (accent_dir / "Contents.json").write_text(
        json.dumps(accent_json, indent=2) + "\n", encoding="utf-8"
    )

    print(f"Generated {len(specs)} macOS AppIcon PNGs + Contents.json in {appicon_dir}")


if __name__ == "__main__":
    main()
