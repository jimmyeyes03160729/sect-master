#!/usr/bin/env python3
"""第九批 9-A／9-C：比武出招姿勢與跪地求饒。

輸入（art_src/）：
  duel_poses_<身體>_gemini.webp  4 欄（下、上、左、右）× 3 列（施法、揮砍、被打中），米白底
  duel_kneel_gemini.webp         一列 5 格跪姿，順序見 KNEEL_ORDER
輸出：
  game/assets/art/hand/chars/poses_<身體>.png  4 欄 × 4 列、每格 96×96（第 4 列只有第 1 格：跪姿）
  並更新 game/data/art.json 的 duel_poses（含每格頭部相對走路站姿的位移，給換髮型的紙娃娃對位用）
"""
import json
from pathlib import Path

import numpy as np
from PIL import Image

import process_art as pa

ROOT = Path(__file__).resolve().parent.parent
# 跪姿表：(檔名, 由左到右的外觀順序)。第二張還沒交的話自動略過。
KNEEL_SHEETS = [
    ("duel_kneel_gemini.webp", ["disciple_celadon_m", "disciple_apricot_f", "disciple_indigo_m", "disciple_rose_f", "sect_master"]),
    ("duel_kneel2_gemini.webp", ["disciple_bun", "disciple_twinbun", "disciple_amber_m", "disciple_ponytail", "disciple_lavender_f"]),
    # 職司服裝（舊存檔沒有外觀的弟子才會用到）
    ("duel_kneel3_gemini.webp", ["elder_enforcer", "disciple_outer", "disciple_inner", "disciple_inner_f", "alchemist"]),
    ("duel_kneel4_gemini.webp", ["alchemist_f"]),
]
ROWS = {"cast": 0, "slash": 1, "hit": 2, "kneel": 3}
CELL = pa.CHAR_CELL * pa.CHAR_PPU  # 96
STAND_H = pa.CHAR_HEIGHT * pa.CHAR_PPU  # 88
KNEEL_WIDTH = 0.85  # 跪姿寬度約是正面站姿（施法第一格）的幾成：用寬度對齊，頭才會一樣大


def cut_grid(path: Path, cols: int, rows: int) -> list:
    rgba = pa.remove_bg(pa.load(path))
    ys = pa.grid_cuts(rgba[..., 3] >= 120, rows, axis=1)
    xs = pa.grid_cuts(rgba[..., 3] >= 120, cols, axis=0)
    out = []
    for r in range(rows):
        for c in range(cols):
            out.append(pa.trim(pa.keep_main(rgba[ys[r]:ys[r + 1], xs[c]:xs[c + 1]]), alpha_min=120))
    return out


def place(sheet: Image.Image, f: Image.Image, scale: float, col: int, row: int) -> None:
    s = min(scale, CELL / f.width, (CELL - 2) / f.height)
    f2 = f.resize((max(1, round(f.width * s)), max(1, round(f.height * s))), Image.LANCZOS)
    x = col * CELL + (CELL - f2.width) // 2
    y = row * CELL + CELL - f2.height - 2
    sheet.alpha_composite(f2, (x, y))


def head_anchor(cell: Image.Image) -> tuple:
    """頭頂 y 與頭部那一帶的水平中心（只看最上面 30 像素）。"""
    a = np.asarray(cell)[..., 3] >= 120
    ys = np.nonzero(a.any(axis=1))[0]
    if ys.size == 0:
        return 0.0, CELL / 2
    top = int(ys[0])
    band = a[top:top + 30]
    xs = np.nonzero(band.any(axis=0))[0]
    return float(top), float(xs.mean()) if xs.size else CELL / 2


def main() -> None:
    kneels = {}
    for fname, order in KNEEL_SHEETS:
        if (ROOT / "art_src" / fname).exists():
            kneels.update(zip(order, cut_grid(ROOT / "art_src" / fname, len(order), 1)))
    bodies = [b for b in kneels if (ROOT / "art_src" / f"duel_poses_{b}_gemini.webp").exists()]
    art_path = ROOT / "game" / "data" / "art.json"
    art = json.loads(art_path.read_text(encoding="utf-8"))
    poses = {}
    for body in bodies:
        src = ROOT / "art_src" / f"duel_poses_{body}_gemini.webp"
        frames = cut_grid(src, 4, 3)
        scale = STAND_H / max(f.height for f in frames[:4])  # 施法那列身體是直的，當站姿高度
        sheet = Image.new("RGBA", (4 * CELL, 4 * CELL), (0, 0, 0, 0))
        for i, f in enumerate(frames):
            place(sheet, f, scale, i % 4, i // 4)
        k = kneels[body]
        front_w = frames[0].width * min(scale, CELL / frames[0].width)
        place(sheet, k, front_w * KNEEL_WIDTH / k.width, 0, 3)
        rel = f"chars/poses_{body}.png"
        pa.save(sheet, rel, [])
        # 頭部位移：跟走路站姿（角色表第 0 列）同方向那格比
        walk = Image.open(pa.OUT / f"chars/{body}.png").convert("RGBA")
        shift = []
        for r in range(4):
            row = []
            for c in range(4):
                wc = c if r < 3 else 0
                wy, wx = head_anchor(walk.crop((wc * CELL, 0, (wc + 1) * CELL, CELL)))
                py, px = head_anchor(sheet.crop((c * CELL, r * CELL, (c + 1) * CELL, (r + 1) * CELL)))
                row.append([round(px - wx), round(py - wy)])
            shift.append(row)
        poses[body] = {
            "sheet": f"res://assets/art/hand/{rel}", "cell": CELL, "ppu": pa.CHAR_PPU,
            "dirs": {"down": 0, "up": 1, "left": 2, "right": 3}, "rows": ROWS, "head_shift": shift,
        }
    art["duel_poses"] = poses
    art_path.write_text(json.dumps(art, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("art.json duel_poses:", ", ".join(poses))


if __name__ == "__main__":
    main()
