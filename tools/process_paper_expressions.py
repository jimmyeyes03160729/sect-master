"""Extract Gemini's original 4×2 expression sheet and align face patches to front-idle 96px frames."""
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
APPEARANCES = ROOT / "game/data/appearances.json"
ART = json.loads((ROOT / "game/data/art.json").read_text())
SRC = ROOT / "art_src/disciple_expressions_gemini.jpeg"
OUT = ROOT / "game/assets/art/hand/expressions"
IDS = ("natural", "happy", "smug", "confused", "nervous", "angry", "hurt", "defeated")
# Local face bounds (left, top, right, bottom), measured against the original idle atlas.
PROFILES = {
    "disciple_celadon_m": (33, 29, 61, 44),
    "disciple_apricot_f": (31, 27, 60, 42),
    "disciple_indigo_m": (28, 31, 59, 45),
    "disciple_rose_f": (30, 28, 61, 44),
    "sect_master": (43, 33, 67, 44),
    "disciple_bun": (33, 31, 56, 46),
    "disciple_twinbun": (30, 27, 61, 43),
    "disciple_amber_m": (32, 30, 62, 44),
    "disciple_ponytail": (29, 32, 58, 46),
    "disciple_lavender_f": (32, 27, 60, 44),
}

def keyed(im):
    a = np.asarray(im, dtype=np.float32)
    r, g, b = a.transpose(2, 0, 1)
    other = np.maximum(r, b)
    strength = g - other
    alpha = 1 - np.clip((strength - 9) / 86, 0, 1)
    green = np.minimum(g, other + 9)
    return Image.fromarray(np.stack((r, green, b, alpha * 255), axis=-1).astype(np.uint8))

def tile_faces():
    src = Image.open(SRC).convert("RGB")
    if src.size != (1456, 720):
        raise ValueError(f"Unexpected original atlas size: {src.size}")
    faces = {}
    for i, emotion in enumerate(IDS):
        col, row = i % 4, i // 4
        left, right = col * 364, (col + 1) * 364
        top, bottom = (55, 320) if row == 0 else (405, 668)
        face = keyed(src.crop((left + 12, top, right - 12, bottom)))
        bbox = face.getchannel("A").point(lambda a: 255 if a >= 185 else 0).getbbox()
        if bbox is None:
            raise ValueError(f"Blank tile: {emotion}")
        faces[emotion] = face.crop(bbox)
    return faces

def patch(front, bounds, features, elder=False):
    x, y, x1, y1 = bounds
    w, h = x1 - x, y1 - y
    area = np.asarray(front.crop(bounds), dtype=np.int16)
    red, green, blue, opacity = area.transpose(2, 0, 1)
    skin = (red > 181) & (red - green > 8) & (red - green < 100) & (green - blue > 6) & (opacity > 245)
    samples = area[skin, :3]
    if len(samples) < 10:
        raise ValueError(f"Unable to find skin samples at {bounds}")
    base = np.median(samples, axis=0)
    color = Image.new("RGBA", (w, h))
    for iy in range(h):
        row = area[iy, skin[iy], :3]
        estimate = np.median(row, axis=0) if len(row) >= 4 else base
        tint = tuple(np.clip(0.65 * base + 0.35 * estimate, 0, 255).astype(int))
        ImageDraw.Draw(color).line((0, iy, w, iy), fill=(*tint, 255))
    mask = Image.new("L", (w, h))
    ImageDraw.Draw(mask).rounded_rectangle((1, 1, w-2, h-2), radius=3, fill=255)
    color.putalpha(mask.filter(ImageFilter.GaussianBlur(0.8)))
    if elder:
        # The original beard and moustache remain above the mouth line.
        features = features.crop((0, 0, features.width, round(features.height * 0.66)))
    mark = features.resize((w-4, h-3), Image.Resampling.LANCZOS)
    color.alpha_composite(mark, (2, 1))
    return color

def main():
    faces = tile_faces()
    cfg = json.loads(APPEARANCES.read_text())
    OUT.mkdir(parents=True, exist_ok=True)
    expected = set(cfg["head_labels"]) | set(cfg["disciple_heads"])
    assert set(PROFILES) == expected
    preview = Image.new("RGB", (len(IDS) * 120, len(PROFILES)*120), "#f4e9d8")
    for emotion in IDS[1:]:
        cfg["expression_labels"][emotion] = "LOOK_EXPRESSION_" + emotion.upper()
        cfg["layers"]["expression"][emotion] = {"by_head": {}}
    for row, (k, bounds) in enumerate(PROFILES.items()):
        entry = ART["characters"][k]
        c = entry["cell"]
        assert c == 96
        x, y = entry["dirs"]["down"] * c, entry["idle_row"] * c
        front = Image.open(ROOT / "game" / entry["sheet"][6:]).convert("RGBA").crop((x, y, x+c, y+c))
        atlas = Image.new("RGBA", (len(IDS[1:]) * c, c))
        for col, emotion in enumerate(IDS):
            img = front.copy()
            if col:
                layer = patch(front, bounds, faces[emotion], elder=k=="sect_master")
                ox, oy = bounds[:2]
                img.alpha_composite(layer, (ox, oy))
                ax = (col - 1) * c
                atlas.alpha_composite(layer, (ax+ox, oy))
                cfg["layers"]["expression"][emotion]["by_head"][k] = {
                    "sheet": f"res://assets/art/hand/expressions/{k}.png",
                    "front_rect": [ax, 0, c, c], "ppu": entry.get("ppu", ART["ppu"]),
                }
            img = img.resize((120,120), Image.Resampling.LANCZOS)
            preview.paste(img, (col*120,row*120), img)
        atlas.save(OUT / f"{k}.png", optimize=True)
    APPEARANCES.write_text(json.dumps(cfg, ensure_ascii=False, indent=2) + "\n")
    preview.save("/tmp/sect-expression-proof.png")

if __name__ == "__main__":
    main()
