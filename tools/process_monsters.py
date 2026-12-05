#!/usr/bin/env python3
"""第十三批：任務怪物（ART_SPEC 第十三批）。
輸入 art_src/monsters/<id>_gemini.jpeg（4 欄 × 1 列：站著、移動、攻擊、被打中，面向左下，米白底）
輸出 game/assets/art/hand/battle/monsters/<id>.png（4 格橫排，每格 CELL×CELL、腳底對齊下緣），
並寫 game/data/art.json 的 monsters（畫面 MonsterSprite 有圖就用圖，沒有退回程式畫的替代圖）。
"""
import json
from pathlib import Path
from PIL import Image
import process_art as pa

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "art_src" / "monsters"
CELL = 192
BOSS = {"boar_king", "fox_queen", "bandit_chief", "python_king"}
HEIGHT = {"slime": 70, "snake": 80}   # 其他一般怪 100、頭目 150


def main() -> None:
    out = pa.OUT / "battle" / "monsters"
    out.mkdir(parents=True, exist_ok=True)
    art_path = ROOT / "game" / "data" / "art.json"
    art = json.loads(art_path.read_text(encoding="utf-8"))
    mons = {}
    for f in sorted(SRC.glob("*_gemini.*")):
        mid = f.name.split("_gemini")[0]
        rgba = pa.remove_bg(pa.load(f))
        xs = pa.grid_cuts(rgba[..., 3] >= 120, 4, axis=0)
        frames = [pa.trim(pa.keep_main(rgba[:, xs[c]:xs[c + 1]]), alpha_min=120) for c in range(4)]
        target = 150 if mid in BOSS else HEIGHT.get(mid, 100)
        h0 = max(fr.height for fr in frames)
        w0 = max(fr.width for fr in frames)
        s = min(target / h0, (CELL - 4) / w0)
        top = 0
        sheet = Image.new("RGBA", (CELL * 4, CELL), (0, 0, 0, 0))
        for c, fr in enumerate(frames):
            f2 = fr.resize((max(1, round(fr.width * s)), max(1, round(fr.height * s))), Image.LANCZOS)
            top = max(top, f2.height + 2)
            sheet.alpha_composite(f2, (c * CELL + (CELL - f2.width) // 2, CELL - f2.height - 2))
        sheet.save(out / f"{mid}.png", optimize=True)
        mons[mid] = {"sheet": f"res://assets/art/hand/battle/monsters/{mid}.png", "cell": CELL, "top": top, "frames": ["idle", "move", "attack", "hit"], "faces": "left"}
        print(mid, [fr.size for fr in frames], round(s, 3))
    art["monsters"] = mons
    art_path.write_text(json.dumps(art, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
