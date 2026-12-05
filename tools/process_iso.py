#!/usr/bin/env python3
"""第十一批：等角建築、裝飾（ART_SPEC 第十一批）。地面不用等角地塊（拼起來像鱗片），改用 tools/make_ground.py 產生的整片貼圖。
輸入 art_src/iso/iso_11a_tiles／11b_buildings1／11b_buildings2／11c_decor_gemini.jpeg（米白底）
輸出 game/assets/art/hand/iso/<id>.png，並寫 game/data/art.json 的 iso。
地塊寬一律縮成 TILE_W；建築寬縮成 佔地格數 × TILE_W × 1.04；裝飾寬約 0.9 格（池塘 2 格）。
"""
import json
from pathlib import Path
from PIL import Image
import process_art as pa

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "art_src" / "iso"
TILE_W = 128
SHEETS = [
    ("iso_11b_buildings1_gemini.jpeg", 3, 2, ["hall", "inn", "restaurant", "pill_shop", "weapon_shop", "tea_house"], "building"),
    ("iso_11b_buildings2_gemini.jpeg", 3, 2, ["alchemy", "dorm", "meditation", "library", "training", "field"], "building"),
    ("iso_14a_gemini.jpeg", 3, 2, ["tea_garden", "tavern", "general_store", "talisman_workshop", "talisman_stall", "beast_pen"], "building"),
    ("iso_14b_gemini.jpeg", 3, 2, ["pet_shop", "bathhouse", "storyteller", "arena", "dojo", "clinic"], "building"),
    ("iso_14c_gemini.jpeg", 2, 2, ["spirit_array", "vault", "gate_arch", "stone_lantern"], "building"),
    ("iso_11c_decor_gemini.jpeg", 4, 3, ["lantern", "peach_tree", "pine", "rock", "incense", "bench", "bamboo", "flowerbed", "pond", "signpost", "well", "lantern_pole"], "decor"),
]
FOOT = {"hall": 3}  # 其他建築 2×2
KIND = {"gate_arch": "decor", "stone_lantern": "decor"}  # 14c 一張裡混了建築與裝飾
DECOR_W = {"gate_arch": 2.3, "stone_lantern": 0.9, "pond": 2.0, "peach_tree": 1.1, "pine": 1.1, "bamboo": 1.0}


def main() -> None:
    out = pa.OUT / "iso"
    out.mkdir(parents=True, exist_ok=True)
    art_path = ROOT / "game" / "data" / "art.json"
    art = json.loads(art_path.read_text(encoding="utf-8"))
    iso = {"tile_w": TILE_W, "tile_h": TILE_W // 2, "items": {}}
    for fname, cols, rows, ids, kind in SHEETS:
        rgba = pa.remove_bg(pa.load(SRC / fname))
        ys = pa.grid_cuts(rgba[..., 3] >= 120, rows, axis=1)
        xs = pa.grid_cuts(rgba[..., 3] >= 120, cols, axis=0)
        for i, item in enumerate(ids):
            r, c = divmod(i, cols)
            img = pa.trim(pa.keep_main(rgba[ys[r]:ys[r + 1], xs[c]:xs[c + 1]]), alpha_min=60)
            kind_i = KIND.get(item, kind)
            if kind_i == "tile":
                w = TILE_W
            elif kind_i == "building":
                w = FOOT.get(item, 2) * TILE_W * 1.04
            else:
                w = DECOR_W.get(item, 0.9) * TILE_W
            h = round(img.height * w / img.width)
            img = img.resize((round(w), h), Image.LANCZOS)
            img.save(out / f"{item}.png", optimize=True)
            iso["items"][item] = {"kind": kind_i, "sheet": f"res://assets/art/hand/iso/{item}.png", "w": img.width, "h": img.height}
            print(kind_i, item, img.size)
    art["iso"] = iso
    art_path.write_text(json.dumps(art, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
