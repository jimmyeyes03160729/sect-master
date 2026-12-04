#!/usr/bin/env python3
"""Key and crop the Gemini 2-by-4 weapon sheet (no generated content)."""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
IDS = (
    "training_sword", "bamboo_staff", "iron_saber", "ash_spear",
    "jade_sword", "copper_staff", "crescent_saber", "moon_spear",
)
SOURCE = ROOT / "art_src/duel_weapons_gemini.jpeg"
OUTPUT = ROOT / "game/assets/art/hand/duel"


def cut_cell(im: Image.Image) -> Image.Image:
    rgb = np.array(im, dtype=np.float32)
    r, g, b = rgb.transpose(2, 0, 1)
    # Background brightness varies by cell and locally. Neutral metal
    # and red tassels are not magenta: both red and blue must exceed green.
    magenta = np.minimum(r, b) - g
    bg_strength = float(np.percentile(magenta, 60))
    high = max(40.0, min(bg_strength * 0.62, 75.0))
    alpha = 1 - np.clip((magenta - 14.0) / (high - 14.0), 0, 1)
    # Despill edge pixels only, leaving silver, jade and cloth interiors intact.
    partial = (alpha > 0) & (alpha < 1)
    for c in (r, b):
        c[partial] -= np.maximum(0, magenta[partial] - 10)
    rgba = np.dstack((rgb, alpha * 255)).clip(0, 255).astype(np.uint8)
    rgba[rgba[:, :, 3] == 0, :3] = 0
    sprite = Image.fromarray(rgba)
    bbox = sprite.getbbox()
    if bbox is None or bbox[0] < 3 or bbox[1] < 3 or bbox[2] > im.width - 3 or bbox[3] > im.height - 3:
        raise ValueError(f"Empty or cropped sprite: {bbox}")
    sprite = sprite.crop(bbox)
    sprite.thumbnail((256, 104), Image.Resampling.LANCZOS)
    # Small transparent margin keeps GPU sampler from pulling opaque edge pixels.
    out = Image.new("RGBA", (sprite.width + 4, sprite.height + 4))
    out.paste(sprite, (2, 2))
    return out


def main() -> None:
    atlas = Image.open(SOURCE).convert("RGB")
    w, h = atlas.width // 4, atlas.height // 2
    if (atlas.width, atlas.height) != (w * 4, h * 2):
        raise ValueError("Weapon atlas is not a regular 4-column × 2-row grid")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for n, key in enumerate(IDS):
        x, y = (n % 4) * w, (n // 4) * h
        # Ignore a sliver of cell boundary where JPEG chroma can bleed.
        sprite = cut_cell(atlas.crop((x + 4, y + 4, x + w - 4, y + h - 4)))
        sprite.save(OUTPUT / f"weapon_{key}.png", optimize=True)
        print(f"{key}: {sprite.width}x{sprite.height}")


if __name__ == "__main__":
    main()
