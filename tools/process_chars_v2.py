#!/usr/bin/env python3
"""第十二批：新風格角色（GDD「第 2 版」視角一段；ART_SPEC 第十一、十二批）。

輸入（art_src/chars_v2/）：
  <外觀>_walk_gemini.jpeg  4 欄（左下、右下、左上、右上）× 3 列（走路 1、站、走路 2）
  <外觀>_act_gemini.jpeg   4 欄 × 2 列，面向左下：摸魚坐、睡覺、打坐、幹活／施法、揮砍、被打中、跪地求饒
輸出：
  game/assets/art/hand/chars_v2/<外觀>_walk.png  4 × 3 格
  game/assets/art/hand/chars_v2/<外觀>_act.png   4 × 2 格
  每格 CELL×CELL 像素，腳底對齊格子下緣；同一外觀走路與動作用同一個比例（施法那格的身高＝站姿身高）。
  並更新 game/data/art.json 的 looks。
"""
import json
from pathlib import Path

from PIL import Image

import process_art as pa

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "art_src" / "chars_v2"
CELL = 128
STAND_H = 112  # 站姿身高（像素）
WALK_DIRS = {"down_left": 0, "down_right": 1, "up_left": 2, "up_right": 3}
WALK_ROWS = {"walk1": 0, "stand": 1, "walk2": 2}
ACTS = {"slack": [0, 0], "sleep": [1, 0], "meditate": [2, 0], "work": [3, 0],
        "cast": [0, 1], "slash": [1, 1], "hit": [2, 1], "kneel": [3, 1]}
# 外觀 id → 種類（visitor：散修／弟子共用的外觀；master：開局三選一的掌門）
LOOKS = {
    "sword": "visitor", "hat": "visitor", "herbgirl": "visitor", "body": "visitor",
    "bun": "visitor", "twinbun": "visitor", "chubby": "visitor", "ponytail": "visitor",
    "lavender": "visitor", "scholar": "visitor", "bob": "visitor", "headband": "visitor",
    "master_old": "master", "master_m": "master", "master_f": "master",
}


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
    s = min(scale, (CELL - 2) / f.width, (CELL - 2) / f.height)
    f2 = f.resize((max(1, round(f.width * s)), max(1, round(f.height * s))), Image.LANCZOS)
    sheet.alpha_composite(f2, (col * CELL + (CELL - f2.width) // 2, row * CELL + CELL - f2.height - 2))


def main() -> None:
    out_dir = pa.OUT / "chars_v2"
    out_dir.mkdir(parents=True, exist_ok=True)
    art_path = ROOT / "game" / "data" / "art.json"
    art = json.loads(art_path.read_text(encoding="utf-8"))
    looks = {}
    for look, kind in LOOKS.items():
        walk = cut_grid(SRC / f"{look}_walk_gemini.jpeg", 4, 3)
        act = cut_grid(SRC / f"{look}_act_gemini.jpeg", 4, 2)
        scale = STAND_H / max(f.height for f in walk[4:8])  # 站那一列
        a_scale = STAND_H / max(act[4].height, act[5].height)  # 施法、揮砍是站著的
        ws = Image.new("RGBA", (4 * CELL, 3 * CELL), (0, 0, 0, 0))
        for i, f in enumerate(walk):
            place(ws, f, scale, i % 4, i // 4)
        acs = Image.new("RGBA", (4 * CELL, 2 * CELL), (0, 0, 0, 0))
        for i, f in enumerate(act):
            place(acs, f, a_scale, i % 4, i // 4)
        ws.save(out_dir / f"{look}_walk.png", optimize=True)
        acs.save(out_dir / f"{look}_act.png", optimize=True)
        looks[look] = {
            "kind": kind, "name_key": "LOOK_" + look.upper(), "cell": CELL,
            "walk": f"res://assets/art/hand/chars_v2/{look}_walk.png",
            "act": f"res://assets/art/hand/chars_v2/{look}_act.png",
            "walk_dirs": WALK_DIRS, "walk_rows": WALK_ROWS, "acts": ACTS,
        }
        print(look, "ok")
    art["looks"] = looks
    art_path.write_text(json.dumps(art, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
