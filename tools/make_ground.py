#!/usr/bin/env python3
"""修仙村物語的地面貼圖（程式產生、可無縫重複）：草地 ground_grass.png、石板路 ground_path.png。
等角地塊一格一格拼起來邊框像鱗片，所以地面改成整片連續的貼圖（village.gd 的 _draw_ground 用 UV 重複貼）。"""
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "game" / "assets" / "art" / "hand" / "iso"
rng = np.random.default_rng(20261205)


def periodic_noise(n: int, freqs: int, amp_decay: float = 0.6) -> np.ndarray:
    y, x = np.mgrid[0:n, 0:n] / n
    out = np.zeros((n, n))
    amp = 1.0
    for f in range(1, freqs + 1):
        for _ in range(3):
            fx, fy = rng.integers(-f, f + 1, 2)
            ph = rng.uniform(0, 2 * np.pi)
            out += amp * np.cos(2 * np.pi * (fx * x + fy * y) + ph)
        amp *= amp_decay
    out -= out.min()
    return out / out.max()


def grass(n: int = 256) -> Image.Image:
    base = np.array([162, 192, 114], float)
    light = np.array([180, 206, 128], float)
    dark = np.array([140, 172, 96], float)
    t = periodic_noise(n, 5)
    t2 = periodic_noise(n, 9, 0.5)
    img = base + (light - base) * np.clip((t - 0.55) * 3, 0, 1)[..., None] + (dark - base) * np.clip((0.4 - t) * 3, 0, 1)[..., None]
    img += ((t2 - 0.5) * 10)[..., None]
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).convert("RGBA")
    # 小草叢、小花：畫在 3×3 拼起來的大圖中間，再裁中間那塊，邊緣自然無縫
    big = Image.new("RGBA", (n * 3, n * 3))
    for i in range(3):
        for j in range(3):
            big.paste(im, (i * n, j * n))
    d = ImageDraw.Draw(big)
    marks = []
    for _ in range(46):
        marks.append(("tuft", rng.uniform(0, n), rng.uniform(0, n), rng.uniform(0.8, 1.3)))
    for _ in range(7):
        marks.append(("flower", rng.uniform(0, n), rng.uniform(0, n), rng.choice([0, 1, 2])))
    for kind, x, y, s in marks:
        for ox in (0, n, 2 * n):
            for oy in (0, n, 2 * n):
                cx, cy = x + ox, y + oy
                if kind == "tuft":
                    c = (112, 150, 78, 255)
                    for dx, h in ((-3, 6), (0, 9), (3, 6)):
                        d.line([(cx + dx * s * 0.6, cy), (cx + dx * s, cy - h * s)], fill=c, width=2)
                else:
                    col = [(255, 250, 240, 255), (246, 186, 196, 255), (255, 226, 120, 255)][int(s)]
                    for a in range(5):
                        ang = a * 2 * np.pi / 5
                        px, py = cx + np.cos(ang) * 3, cy + np.sin(ang) * 3
                        d.ellipse([px - 2.2, py - 2.2, px + 2.2, py + 2.2], fill=col, outline=(120, 100, 80, 255))
                    d.ellipse([cx - 1.5, cy - 1.5, cx + 1.5, cy + 1.5], fill=(240, 170, 60, 255))
    return big.crop((n, n, 2 * n, 2 * n))


def path(n: int = 192) -> Image.Image:
    pts = rng.uniform(0, n, (26, 2))
    y, x = np.mgrid[0:n, 0:n].astype(float)
    d1 = np.full((n, n), 1e9)
    d2 = np.full((n, n), 1e9)
    idx = np.zeros((n, n), int)
    for k, (px, py) in enumerate(pts):
        dx = np.abs(x - px); dx = np.minimum(dx, n - dx)
        dy = np.abs(y - py); dy = np.minimum(dy, n - dy)
        dd = np.hypot(dx, dy)
        closer = dd < d1
        d2 = np.where(closer, d1, np.minimum(d2, dd))
        idx = np.where(closer, k, idx)
        d1 = np.minimum(d1, dd)
    shade = rng.uniform(-12, 12, len(pts))[idx]
    stone = np.array([206, 198, 178], float)
    img = stone + shade[..., None] - (d1 / 40)[..., None] * 18
    edge = (d2 - d1) < 3.2
    gap = (d2 - d1) < 1.8
    img[edge] = [150, 138, 116]
    img[gap] = [118, 128, 92]  # 石縫長草
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).convert("RGBA")
    return im.filter(ImageFilter.SMOOTH)


if __name__ == "__main__":
    grass().save(OUT / "ground_grass.png", optimize=True)
    path().save(OUT / "ground_path.png", optimize=True)
    print("ok")
