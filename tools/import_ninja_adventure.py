#!/usr/bin/env python3
"""從 Ninja Adventure 素材包（CC0）複製本作用到的圖，並組合出幾張拼好的地塊。

用法：python tools/import_ninja_adventure.py "<素材包資料夾>/Ninja Adventure - Asset Pack"
輸出：game/assets/art/ninja_adventure/
"""
import shutil
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "game" / "assets" / "art" / "ninja_adventure"
TILESETS = ["TilesetFloor", "TilesetNature", "TilesetHouse", "TilesetWater", "TilesetField", "TilesetTowers"]
CHARS = ["Monk", "Monk2", "Boy", "Princess", "Villager5", "Woman", "Villager3", "Hunter", "Child", "Master"]
T = 16


def nine_slice(src: Image.Image, origin, w_cells: int, h_cells: int) -> Image.Image:
    """origin=(col,row) 是 3×3 九宮格左上角；組出 w×h 格的區塊。"""
    ox, oy = origin
    out = Image.new("RGBA", (w_cells * T, h_cells * T), (0, 0, 0, 0))
    for y in range(h_cells):
        sy = 0 if y == 0 else (2 if y == h_cells - 1 else 1)
        for x in range(w_cells):
            sx = 0 if x == 0 else (2 if x == w_cells - 1 else 1)
            tile = src.crop(((ox + sx) * T, (oy + sy) * T, (ox + sx + 1) * T, (oy + sy + 1) * T))
            out.paste(tile, (x * T, y * T))
    return out


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = Path(sys.argv[1])
    (OUT / "chars").mkdir(parents=True, exist_ok=True)
    for name in TILESETS:
        shutil.copy(src / "Backgrounds" / "Tilesets" / f"{name}.png", OUT / f"{name}.png")
    for name in CHARS:
        shutil.copy(src / "Actor" / "Character" / name / "SpriteSheet.png", OUT / "chars" / f"{name}.png")
    shutil.copy(src / "LICENSE.txt", OUT / "LICENSE.txt")

    # 組合：池塘 3×2（綠草邊）、靈田 3×2（翻好的土＋靈草苗）、廣場 3×3（沙地圓塊）
    water = Image.open(OUT / "TilesetWater.png").convert("RGBA")
    field = Image.open(OUT / "TilesetField.png").convert("RGBA")
    floor = Image.open(OUT / "TilesetFloor.png").convert("RGBA")
    nature = Image.open(OUT / "TilesetNature.png").convert("RGBA")
    pond = nine_slice(water, (0, 6), 3, 2)
    bed = nine_slice(field, (0, 0), 3, 2)
    # 在苗圃上種靈草（素材包的小植物）
    detail = Image.open(src / "Backgrounds" / "Tilesets" / "TilesetFloorDetail.png").convert("RGBA")
    sprout = detail.crop((0, 2 * T, T, 3 * T))
    for cx in range(3):
        for cy in range(2):
            bed.alpha_composite(sprout, (cx * T, cy * T))
    plaza = floor.crop((0, 7 * T, 3 * T, 10 * T))  # 草地上的泥土圓場
    composed = Image.new("RGBA", (6 * T, 2 * T), (0, 0, 0, 0))  # 左：池塘，右：靈田
    composed.paste(pond, (0, 0))
    composed.paste(bed, (3 * T, 0))
    composed.save(OUT / "composed.png")
    plaza.save(OUT / "plaza.png")
    print("✔ 匯入完成：", OUT)


if __name__ == "__main__":
    main()
