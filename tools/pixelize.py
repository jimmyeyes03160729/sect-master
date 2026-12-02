#!/usr/bin/env python3
"""把 AI（Gemini 等）生成的「像素風」圖片轉成遊戲可用的真正像素圖。

步驟：
  1. proper-pixel-art 偵測假像素格、還原成真實解析度（每格 = 1 像素）
  2. 去背：跟四個角落顏色相近的連通區域變透明
  3. 套用專案調色盤（tools/palette.hex），所有素材顏色一致
  4. 依種類輸出：
     tile   ：單張地塊，縮放/裁切成 16×16
     sprite ：單一物件，裁掉透明邊，保留原大小（建築、樹）
     sheet  ：角色表，依 --cols/--rows 均分，每格置中貼到 16×16（腳底對齊）

用法：
  pip install proper-pixel-art pillow
  python tools/pixelize.py 原圖.png -o game/assets/art/xxx.png --kind sheet --cols 4 --rows 4
  python tools/pixelize.py 原圖.png -o out.png --kind tile --preview   # 另存 8 倍放大的預覽圖

原圖如果本身已經是乾淨的真像素圖（例如 64×64），加 --no-detect 跳過第 1 步。
"""
import argparse
import subprocess
import sys
import tempfile
from collections import deque
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_PALETTE = ROOT / "tools" / "palette.hex"


def load_palette(path: Path) -> list[tuple[int, int, int]]:
    cols = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip().lstrip("#")
        if len(line) == 6:
            cols.append(tuple(int(line[i:i + 2], 16) for i in (0, 2, 4)))
    if not cols:
        sys.exit(f"調色盤是空的：{path}")
    return cols


def detect_true_pixels(src: Path) -> Image.Image:
    """呼叫 proper-pixel-art 的 ppa 指令還原真實解析度。"""
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "ppa.png"
        cmd = ["ppa", str(src), "-o", str(out), "-t"]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0 or not out.exists():
            sys.exit("proper-pixel-art 失敗（請先 pip install proper-pixel-art）：\n" + res.stderr)
        return Image.open(out).convert("RGBA").copy()


def remove_background(img: Image.Image, tolerance: int = 28) -> Image.Image:
    """從四個角落做 flood fill，把和角落顏色相近的連通區變透明。"""
    img = img.copy()
    w, h = img.size
    px = img.load()

    def close(a, b):
        return all(abs(a[i] - b[i]) <= tolerance for i in range(3))

    seen = set()
    for corner in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]:
        base = px[corner]
        if base[3] == 0:
            continue
        q = deque([corner])
        while q:
            x, y = q.popleft()
            if (x, y) in seen or not (0 <= x < w and 0 <= y < h):
                continue
            c = px[x, y]
            if c[3] == 0 or not close(c, base):
                continue
            seen.add((x, y))
            px[x, y] = (0, 0, 0, 0)
            q.extend([(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)])
    return img


def apply_palette(img: Image.Image, palette) -> Image.Image:
    img = img.copy()
    px = img.load()
    cache = {}
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px[x, y]
            if a < 128:
                px[x, y] = (0, 0, 0, 0)
                continue
            key = (r, g, b)
            if key not in cache:
                # 加權 RGB 距離（人眼對綠色較敏感）
                cache[key] = min(palette, key=lambda p: 2 * (p[0] - r) ** 2 + 4 * (p[1] - g) ** 2 + 3 * (p[2] - b) ** 2)
            px[x, y] = (*cache[key], 255)
    return img


def trim(img: Image.Image) -> Image.Image:
    box = img.getbbox()
    return img.crop(box) if box else img


def fit_cell(img: Image.Image, cell: int) -> Image.Image:
    """裁掉透明邊後，置中、腳底對齊貼到 cell×cell；太大就等比縮小（最近鄰）。"""
    img = trim(img)
    if img.width > cell or img.height > cell:
        s = min(cell / img.width, cell / img.height)
        img = img.resize((max(1, round(img.width * s)), max(1, round(img.height * s))), Image.NEAREST)
    out = Image.new("RGBA", (cell, cell), (0, 0, 0, 0))
    out.paste(img, ((cell - img.width) // 2, cell - img.height), img)
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", type=Path)
    ap.add_argument("-o", "--output", type=Path, required=True)
    ap.add_argument("--kind", choices=["tile", "sprite", "sheet"], default="sprite")
    ap.add_argument("--cell", type=int, default=16)
    ap.add_argument("--cols", type=int, default=4)
    ap.add_argument("--rows", type=int, default=4)
    ap.add_argument("--palette", type=Path, default=DEFAULT_PALETTE)
    ap.add_argument("--no-detect", action="store_true", help="原圖已是真像素圖，不跑格子偵測")
    ap.add_argument("--keep-bg", action="store_true", help="不去背（地塊通常要加）")
    ap.add_argument("--preview", action="store_true", help="另存 8 倍放大預覽圖")
    a = ap.parse_args()

    img = Image.open(a.input).convert("RGBA") if a.no_detect else detect_true_pixels(a.input)
    keep_bg = a.keep_bg or a.kind == "tile"
    if not keep_bg:
        img = remove_background(img)
    if a.palette.exists():
        img = apply_palette(img, load_palette(a.palette))
    else:
        print(f"（沒找到調色盤 {a.palette}，略過套色）")

    if a.kind == "tile":
        img = img.resize((a.cell, a.cell), Image.NEAREST) if img.size != (a.cell, a.cell) else img
    elif a.kind == "sprite":
        img = trim(img)
    else:
        cw, ch = img.width / a.cols, img.height / a.rows
        sheet = Image.new("RGBA", (a.cols * a.cell, a.rows * a.cell), (0, 0, 0, 0))
        for r in range(a.rows):
            for c in range(a.cols):
                part = img.crop((round(c * cw), round(r * ch), round((c + 1) * cw), round((r + 1) * ch)))
                sheet.paste(fit_cell(part, a.cell), (c * a.cell, r * a.cell))
        img = sheet

    a.output.parent.mkdir(parents=True, exist_ok=True)
    img.save(a.output)
    print(f"✔ {a.output}  {img.width}×{img.height}")
    if a.preview:
        prev = a.output.with_name(a.output.stem + "_preview.png")
        img.resize((img.width * 8, img.height * 8), Image.NEAREST).save(prev)
        print(f"  預覽：{prev}")


if __name__ == "__main__":
    main()
