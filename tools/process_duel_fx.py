#!/usr/bin/env python3
"""Cut the four keyed Gemini duel FX into transparent, game-ready sprites."""
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps
from scipy import ndimage

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "art_src" / "duel_spell_fx_gemini.jpeg"
FULL_LIGHTNING = ROOT / "art_src" / "duel_lightning_full_gemini.jpeg"
# 第九批 9-B：4 欄 × 3 列，洋紅底。順序同 ART_SPEC 的提示詞。
SOURCE2 = ROOT / "art_src" / "duel_fx2_gemini.webp"
SHEET2 = [
    "orb_metal", "orb_wood", "orb_water", "orb_fire",
    "orb_earth", "orb_thunder", "orb_ice", "talisman",
    "explosion", "shield", "drain", "hit_spark",
]
DEST = ROOT / "game" / "assets" / "art" / "hand" / "duel"


def extract(cell: Image.Image, kind: str) -> Image.Image:
    rgb = np.asarray(cell.convert("RGB"), dtype=np.float32)
    key = np.median(np.concatenate((rgb[:12].reshape(-1, 3), rgb[:, :12].reshape(-1, 3))), axis=0)
    distance = np.linalg.norm(rgb - key, axis=2)
    alpha = np.clip((distance - 25.0) / 104.0, 0, 1)
    r, g, b = rgb.transpose(2, 0, 1)
    # Real art does not use bright pink. Retain cool violet lightning and the ice shadows.
    pink = (r > 112) & (b > 112) & (np.minimum(r, b) - g > 36) & (r > b * 0.78) & (b > r * 0.59)
    if kind == "lightning":
        pink &= r > b - 24
    if kind not in ("shield",):
        alpha[pink] = 0
    # Remove JPEG speckles; keep deliberate sparks and shards.
    labels, _ = ndimage.label(alpha > 0.055)
    counts = np.bincount(labels.ravel())
    alpha[(labels == 0) | (counts[labels] < 12)] = 0
    solid = alpha >= 0.96
    if not np.any(solid):
        raise ValueError("No visible artwork in this cell")
    _, (near_y, near_x) = ndimage.distance_transform_edt(~solid, return_indices=True)
    # The solid neighbor's color prevents magenta fringes on transparent edges.
    edge = (alpha > 0) & ~solid
    rgb[edge] = rgb[near_y[edge], near_x[edge]]
    rgba = np.dstack((rgb, alpha * 255)).astype(np.uint8)
    rgba[alpha == 0, :3] = 0
    sprite = Image.fromarray(rgba)
    bbox = sprite.getbbox()
    if bbox is None:
        raise ValueError(f"{kind}: no visible artwork")
    left, top, right, bottom = bbox
    if min(left, top, cell.width - right, cell.height - bottom) < 4:
        raise ValueError(f"{kind}: artwork touches the source edge; use a source with clearance")
    sprite = sprite.crop(bbox)
    pad = max(4, round(max(sprite.size) * 0.035))
    sprite = ImageOps.expand(sprite, border=pad, fill=(0, 0, 0, 0))
    sprite.thumbnail((384, 384), Image.Resampling.LANCZOS)
    return sprite


def main() -> None:
    sheet = Image.open(SOURCE)
    width, height = sheet.size
    DEST.mkdir(parents=True, exist_ok=True)
    for n, kind in enumerate(("fireball", "ice_shard", "lightning", "heal")):
        x, y = n % 2, n // 2
        if kind == "lightning":
            cell = Image.open(FULL_LIGHTNING)
        else:
            cell = sheet.crop((x * width // 2, y * height // 2, (x + 1) * width // 2, (y + 1) * height // 2))
        if kind == "fireball":
            # Ignore the old, adjacent lightning's bleed across the sheet's midpoint.
            cell = cell.crop((0, 0, cell.width, cell.height - 10))
        sprite = extract(cell, kind)
        sprite.save(DEST / f"fx_{kind}.png", optimize=True)
        print(kind, sprite.size)
    if SOURCE2.exists():
        sheet2 = Image.open(SOURCE2).convert("RGB")
        w, h = sheet2.size
        for n, kind in enumerate(SHEET2):
            x, y = n % 4, n // 4
            cell = sheet2.crop((x * w // 4, y * h // 3, (x + 1) * w // 4, (y + 1) * h // 3))
            sprite = extract(cell, kind)
            if kind == "shield":
                sprite = gild(sprite)
            sprite.save(DEST / f"fx_{kind}.png", optimize=True)
            print(kind, sprite.size)


def gild(sprite: Image.Image) -> Image.Image:
    """半透明光罩在洋紅底上畫出來會偏粉：保留明暗，改成金色，中間再淡一點。"""
    a = np.asarray(sprite, dtype=np.float32)
    lum = a[..., :3].mean(axis=2, keepdims=True) / 255.0
    gold = np.array([255.0, 206.0, 92.0])
    rgb = np.clip(gold * (0.55 + 0.6 * lum), 0, 255)
    alpha = a[..., 3:] * (0.35 + 0.65 * lum)
    return Image.fromarray(np.concatenate((rgb, alpha), axis=2).astype(np.uint8))


if __name__ == "__main__":
    main()
