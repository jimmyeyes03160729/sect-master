#!/usr/bin/env python3
"""把 art_src/ 的 Gemini 手繪原圖處理成遊戲用的透明 PNG（v0.2 軟萌厚線手繪風）。

做的事：
  1. 去掉米白底（從圖片邊緣往內找底色，所以建築裡面的米白牆不會被挖掉）
  2. 地面的米色橢圓影子轉成半透明的黑影，放在草地上才自然
  3. 依種類切圖、裁邊、縮放到遊戲尺寸（遊戲座標 1 單位 = 4 像素，畫起來在手機上夠清楚）
  4. 角色表：4×6 均分、每格對齊腳底、統一縮放；朝右那欄若畫錯可在遊戲裡用朝左鏡像

用法：python tools/process_art.py          # 處理全部
      python tools/process_art.py --only chars   # 只處理某一組（buildings/props/tiles/chars/ui）
輸出：game/assets/art/hand/   以及 build/art_preview.png（總覽，給人檢查）
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "art_src"
OUT = ROOT / "game" / "assets" / "art" / "hand"
PPU = 8  # 地圖景觀與建築 2x HD（每個遊戲座標單位 8 像素，地圖一格 = 128 像素）
CHAR_PPU = 4  # 角色表維持 4 PPU（cell=96）以相容 appearances.json 紙娃娃切線

# 建築：輸出寬度（遊戲單位）
BUILDINGS = {
    "hall": ("buildings/front/main_hall_front.webp", 82),
    "alchemy": ("buildings/front/alchemy_hut_front.webp", 46),
    "dorm": ("buildings/front/dormitory_front.webp", 46),
    "meditation": ("buildings/front/meditation_room_front.webp", 46),
    "gate": ("buildings/front/mountain_gate_front.webp", 60),
}
HOLES = {"gate"}  # 這些建築中間有鏤空，要連內部的底色一起挖
# 單一道具：輸出寬度
PROPS = {
    "pond": ("props/pond.webp", 58),
    "shade_tree": ("props/shade_tree.webp", 44),
    "fishing_spot": ("props/fishing_spot.webp", 22),
}
# 一張圖裡有多個物件：依左到右的順序命名，各自的輸出寬度
SETS = {
    "props/trees_and_rocks.webp": [("pine", 26), ("bamboo", 22), ("cherry", 28), ("rock", 20)],
    "icons/status_icons.webp": [("st_slack", 12), ("st_sleep", 12), ("st_gossip", 12), ("st_self_cultivate", 12), ("st_wander", 12)],
    "icons/dock_icons.jpeg": [("dock_disciples", 16), ("dock_log", 16)],
    "icons/resource_icons.webp": [("res_stone", 12), ("res_herb", 12), ("res_pill", 12), ("res_wood", 12), ("res_token", 12), ("res_incense", 12)],
}
# 地塊卡片：依「上到下、左到右」的順序命名；輸出 (寬, 高) 遊戲單位
CARDS = {
    "tiles/grass_tiles.webp": [("grass_0", (16, 16)), ("grass_1", (16, 16)), ("grass_2", (16, 16)), ("grass_3", (16, 16))],
    "tiles/stone_paths.webp": [("path_h", (16, 16)), ("path_v", (16, 16)), ("path_corner", (16, 16)), ("plaza", (48, 48))],
    "tiles/spirit_field_stages.webp": [("field_0", (48, 32)), ("field_1", (48, 32)), ("field_2", (48, 32))],
}
# 建築四個等級：一張圖左到右 = 1 破爛、2 簡陋、3 像樣、4 豪華。
# 寬度以第 3 級為準（跟舊的單張建築一樣大），四級用同一個縮放比例，所以佔地一致、豪華版可以比較高。
LEVELS = {
    "hall": ("buildings/levels/hall_levels.jpeg", 82),
    "dorm": ("buildings/levels/dorm_levels.jpeg", 46),
    "alchemy": ("buildings/levels/alchemy_levels.jpeg", 46),
    "meditation": ("buildings/levels/meditation_levels.jpeg", 46),
    "gate": ("buildings/levels/gate_levels.jpeg", 60),
    # 第八批：新設施（左邊是遊戲裡的地點 id）
    "library": ("buildings/levels/library_levels.jpeg", 46),
    "temple": ("buildings/levels/shrine_levels.jpeg", 46),
    "forge": ("buildings/levels/forge_levels.jpeg", 46),
    "beast": ("buildings/levels/beast_garden_levels.jpeg", 46),
    "talisman": ("buildings/levels/talisman_levels.jpeg", 46),
    "training": ("buildings/levels/arena_levels.jpeg", 56),
    "array": ("buildings/levels/array_levels.jpeg", 52),
}
# 介面小圖示（一列排開）：香火、氣運、龍脈、四階功法書
ICON_ROW = ("icons/hud_extra_icons.jpeg", [("res_faith", 16), ("res_fortune", 16), ("res_vein", 16),
                                            ("book_1", 12), ("book_2", 12), ("book_3", 12), ("book_4", 12)])
# 靈田四級是正方形地塊，切中間裁成靈田的長寬比（3×2 格）
FIELD_LEVELS = ("tiles/spirit_field_levels.jpeg", (48, 32))
# 空地基、施工鷹架（遊戲裡會依地點大小縮放，所以輸出大一點）
PLOT_SET = ("buildings/levels/plot_construction.jpeg", [("plot", 82), ("construction", 82)])
# 演出小圖示：懸浮用，要去掉底下的影子
FX_SET = ("icons/fx_caught.jpeg", [("fx_alert", 12), ("fx_stamp", 26), ("fx_sweat", 8)])
# 事件卡橫幅插圖：裁成 2:1、縮到 600×300（卡片寬約 290，手機高解析剛好）
EVENT_ART = ["evt_artifact_peddler", "evt_challenger", "evt_furnace_boom", "evt_leaky_hall",
             "evt_midnight_oath", "evt_old_beggar", "evt_sect_envoy", "evt_talking_fish"]
CHARS = {
    "elder_enforcer": "chars/elder_enforcer.jpeg",
    "disciple_amber_m": "chars/disciple_amber_m.jpeg",
    "disciple_apricot_f": "chars/disciple_apricot_f.jpeg",
    "disciple_celadon_m": "chars/disciple_celadon_m.jpeg",
    "disciple_indigo_m": "chars/disciple_indigo_m.jpeg",
    "disciple_lavender_f": "chars/disciple_lavender_f.jpeg",
    "disciple_rose_f": "chars/disciple_rose_f.jpeg",
    "disciple_bun": "chars/disciple_bun.jpeg",
    "disciple_twinbun": "chars/disciple_twinbun.jpeg",
    "disciple_ponytail": "chars/disciple_ponytail.jpeg",
    "alchemist_f": "chars/alchemist_f.jpeg",
    "disciple_inner_f": "chars/disciple_inner_f.jpeg",
    "disciple_outer": "chars/disciple_outer.webp",
    "disciple_inner": "chars/disciple_inner.webp",
    "alchemist": "chars/alchemist.webp",
    "sect_master": "chars/sect_master_v2.jpeg",
}
# 可無縫拼接的石板路：6 張依序是 橫、直、轉角(往右+往下)、T(左右+往下)、十字、盡頭(只往下)。
# 其他方向用旋轉產生，輸出 tiles/path_<方向>.png，方向字母依 n e s w 排列。
PATH_SET = ("tiles/stone_paths_seamless.jpeg", ["ew", "ns", "es", "esw", "nesw", "s"])
CHAR_CELL = 24  # 角色格子大小（遊戲單位）→ 96×96 像素
CHAR_HEIGHT = 22  # 站姿的身高（遊戲單位）


# ───────────────────────── 去背 ─────────────────────────

def load(path: Path) -> np.ndarray:
    return np.array(Image.open(path).convert("RGBA")).astype(np.int16)


def remove_bg(a: np.ndarray, bg_tol: int = 22, shadow_tol: int = 95, holes: bool = False) -> np.ndarray:
    """回傳去背後的 RGBA（uint8）。影子 → 半透明黑。
    holes=True：連被包住的大片底色也挖掉（例如山門兩根柱子中間看得到的背景）。"""
    rgb = a[..., :3]
    border = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
    bg = np.median(border, axis=0)
    dist = np.abs(rgb - bg).max(axis=2)
    lum = rgb.mean(axis=2)

    def touching_border(mask: np.ndarray) -> np.ndarray:
        lab, _ = ndimage.label(mask)
        ids = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
        return np.isin(lab, list(ids))

    bg_mask = touching_border(dist < bg_tol)
    if holes:
        lab, n = ndimage.label(dist < bg_tol)
        areas = ndimage.sum(np.ones_like(dist), lab, range(1, n + 1))
        big = [i + 1 for i, ar in enumerate(areas) if ar > dist.size * 0.004]
        bg_mask |= np.isin(lab, big)
    # 影子：比底色暗、但偏亮、低彩度，而且和外面的底色連在一起（被粗外框擋住的就不會被吃掉）
    sat = rgb.max(axis=2) - rgb.min(axis=2)
    shadow_like = (dist < shadow_tol) & (lum > 110) & (sat < 70)
    reach = touching_border(bg_mask | shadow_like)
    shadow = reach & ~bg_mask

    out = a.copy()
    out[bg_mask, 3] = 0
    darkness = np.clip((bg.mean() - lum) / bg.mean(), 0, 1)
    out[shadow, 0:3] = 30
    out[shadow, 3] = np.clip(darkness[shadow] * 255 * 1.6, 25, 110)
    return np.clip(out, 0, 255).astype(np.uint8)


def keep_main(part: np.ndarray) -> Image.Image:
    """只留格子裡最大的那塊（和它附近的碎片），去掉鄰格滲進來的邊角。"""
    solid = ndimage.binary_dilation(part[..., 3] >= 120, iterations=3)
    lab, n = ndimage.label(solid)
    if n > 1:
        areas = ndimage.sum(solid, lab, range(1, n + 1))
        keep = [i + 1 for i, ar in enumerate(areas) if ar >= areas.max() * 0.08]
        part = part.copy()
        mask = np.isin(lab, keep) | ((part[..., 3] < 120) & ndimage.binary_dilation(np.isin(lab, keep), iterations=12))
        part[~mask, 3] = 0
    return Image.fromarray(part)


def trim(img: Image.Image, alpha_min: int = 1) -> Image.Image:
    a = np.array(img)[..., 3]
    ys, xs = np.where(a >= alpha_min)
    if len(xs) == 0:
        return img
    return img.crop((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1))


def fit_width(img: Image.Image, units: int) -> Image.Image:
    w = units * PPU
    h = max(1, round(img.height * w / img.width))
    return img.resize((w, h), Image.LANCZOS)


# ───────────────────────── 切物件 ─────────────────────────

def split_objects(rgba: np.ndarray, count: int) -> list[Image.Image]:
    """依不透明區塊切出 count 個物件（左到右）；碎片（煙、星星）併到最近的大物件。"""
    solid = rgba[..., 3] > 0
    solid = ndimage.binary_dilation(solid, iterations=4)
    lab, n = ndimage.label(solid)
    areas = ndimage.sum(solid, lab, range(1, n + 1))
    order = np.argsort(areas)[::-1]
    big = [i + 1 for i in order[:count]]
    centers = {i: ndimage.center_of_mass(solid, lab, i) for i in range(1, n + 1)}
    owner = {b: b for b in big}
    for i in range(1, n + 1):
        if i not in owner:
            cy, cx = centers[i]
            owner[i] = min(big, key=lambda b: (centers[b][0] - cy) ** 2 + (centers[b][1] - cx) ** 2)
    pieces = []
    for b in big:
        mask = np.isin(lab, [i for i, o in owner.items() if o == b])
        part = rgba.copy()
        part[~mask, 3] = 0
        ys, xs = np.where(mask)
        pieces.append((xs.min(), trim(Image.fromarray(part))))
    pieces.sort(key=lambda p: p[0])
    return [p[1] for p in pieces]


def split_row(rgba: np.ndarray, count: int) -> list[Image.Image]:
    """左到右排成一列的物件：只看實心部分找出 count 個主體，再從兩兩之間的空隙直切（影子、煙、光暈跟著歸位）。"""
    solid = ndimage.binary_dilation(rgba[..., 3] >= 160, iterations=3)
    lab, n = ndimage.label(solid)
    areas = ndimage.sum(solid, lab, range(1, n + 1))
    big = [int(i) + 1 for i in np.argsort(areas)[::-1][:count]]
    boxes = sorted((sl[1].start, sl[1].stop) for i, sl in enumerate(ndimage.find_objects(lab), start=1) if i in big)
    cuts = [0] + [(boxes[i][1] + boxes[i + 1][0]) // 2 for i in range(count - 1)] + [rgba.shape[1]]
    out = []
    for i in range(count):
        part = rgba[:, cuts[i]:cuts[i + 1]].copy()
        # 去掉鄰居滲過來的小碎點（比主體小很多的獨立小塊）
        lab2, n2 = ndimage.label(ndimage.binary_dilation(part[..., 3] > 0, iterations=2))
        if n2 > 1:
            ar = ndimage.sum(part[..., 3] > 0, lab2, range(1, n2 + 1))
            tiny = [j + 1 for j, v in enumerate(ar) if v < ar.max() * 0.004]
            part[np.isin(lab2, tiny), 3] = 0
        out.append(trim(Image.fromarray(part)))
    return out


def find_cards(rgb: np.ndarray, count: int) -> list[tuple[int, int, int, int]]:
    """找出米白底上的幾張「卡片」（地塊範例），回傳 (x0,y0,x1,y1)，上到下、左到右。"""
    border = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
    bg = np.median(border, axis=0)
    mask = np.abs(rgb - bg).max(axis=2) > 25
    mask = ndimage.binary_opening(mask, iterations=3)
    lab, n = ndimage.label(mask)
    boxes = []
    for sl in ndimage.find_objects(lab):
        y0, y1, x0, x1 = sl[0].start, sl[0].stop, sl[1].start, sl[1].stop
        boxes.append((x0, y0, x1, y1))
    boxes.sort(key=lambda b: (b[2] - b[0]) * (b[3] - b[1]), reverse=True)
    boxes = boxes[:count]
    boxes.sort(key=lambda b: (round(b[1] / 80), b[0]))
    return boxes


def card_inner(img: Image.Image, box, size_units) -> Image.Image:
    """裁掉卡片的圓角外框，只留中間，再縮成目標比例。"""
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    inset = int(min(w, h) * 0.07)
    x0, y0, x1, y1 = x0 + inset, y0 + inset, x1 - inset, y1 - inset
    tw, th = size_units
    # 依目標比例從中間裁
    cw, ch = x1 - x0, y1 - y0
    if cw / ch > tw / th:
        nw = int(ch * tw / th)
        x0 += (cw - nw) // 2
        x1 = x0 + nw
    else:
        nh = int(cw * th / tw)
        y0 += (ch - nh) // 2
        y1 = y0 + nh
    return img.crop((x0, y0, x1, y1)).resize((tw * PPU, th * PPU), Image.LANCZOS)


# ───────────────────────── 各組處理 ─────────────────────────

def do_buildings(out_list):
    for name, (src, units) in BUILDINGS.items():
        img = fit_width(trim(Image.fromarray(remove_bg(load(SRC / src), holes=name in HOLES))), units)
        save(img, f"buildings/{name}.png", out_list)


def do_props(out_list):
    for name, (src, units) in PROPS.items():
        img = fit_width(trim(Image.fromarray(remove_bg(load(SRC / src)))), units)
        save(img, f"props/{name}.png", out_list)
    for src, names in SETS.items():
        rgba = remove_bg(load(SRC / src))
        parts = split_objects(rgba, len(names))
        sub = "icons" if src.startswith("icons") else "props"
        for (name, units), part in zip(names, parts):
            save(fit_width(part, units), f"{sub}/{name}.png", out_list)


def do_tiles(out_list):
    for src, names in CARDS.items():
        img = Image.open(SRC / src).convert("RGBA")
        boxes = find_cards(np.array(img)[..., :3].astype(np.int16), len(names))
        for (name, size), box in zip(names, boxes):
            save(card_inner(img, box, size), f"tiles/{name}.png", out_list)


def _match_grass(tile: Image.Image) -> Image.Image:
    """把石板路圖裡的草地調成跟草地地塊同一個顏色，拼起來才不會一塊一塊。"""
    ref = OUT / "tiles" / "grass_0.png"
    if not ref.exists():
        return tile
    g = np.array(Image.open(ref).convert("RGB")).reshape(-1, 3).astype(float)
    target = np.median(g, axis=0)
    a = np.array(tile).astype(float)
    rgb = a[..., :3]
    green = (rgb[..., 1] > rgb[..., 0] + 12) & (rgb[..., 1] > rgb[..., 2] + 12)
    if green.sum() < 50:
        return tile
    cur = np.median(rgb[green], axis=0)
    rgb[green] += target - cur
    a[..., :3] = rgb
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def _rotate_dirs(dirs: str, quarter_turns_cw: int) -> str:
    order = "nesw"
    out = {order[(order.index(c) + quarter_turns_cw) % 4] for c in dirs}
    return "".join(c for c in order if c in out)


def do_paths(out_list):
    src, names = PATH_SET
    img = Image.open(SRC / src).convert("RGBA")
    boxes = find_cards(np.array(img)[..., :3].astype(np.int16), len(names))
    done = set()
    for dirs, box in zip(names, boxes):
        x0, y0, x1, y1 = box
        pad = 3  # 去掉卡片邊緣的米白縫
        base = img.crop((x0 + pad, y0 + pad, x1 - pad, y1 - pad)).resize((16 * PPU, 16 * PPU), Image.LANCZOS)
        base = _match_grass(base)
        for k in range(4):
            d = _rotate_dirs(dirs, k)
            if d in done:
                continue
            done.add(d)
            # PIL 的 rotate 是逆時針，所以順時針 k 次 = 逆時針 -90k 度
            save(base.rotate(-90 * k), f"tiles/path_{d}.png", out_list)


def grid_cuts(solid: np.ndarray, n: int, axis: int) -> list:
    """把整張表切成 n 等份，但每條切線吸附到附近最空的地方，避免切到角色（Gemini 的格子常常不等高）。"""
    prof = solid.sum(axis=axis).astype(float)
    nz = np.nonzero(prof > prof.max() * 0.01)[0]
    lo, hi = int(nz[0]), int(nz[-1]) + 1
    cuts = [0]
    start = lo
    for k in range(1, n):
        step = (hi - start) / (n - k + 1)
        win = int(step * 0.3)
        e = int(start + step)
        a, b = max(cuts[-1] + 1, e - win), min(len(prof) - 1, e + win)
        seg = prof[a:b]
        m = seg.min()
        idx = np.nonzero(seg <= m + max(1.0, m * 0.05))[0]
        cuts.append(a + int(idx[np.argmin(abs(idx + a - e))]))
        start = cuts[-1]
    cuts.append(len(prof))
    return cuts


def do_chars(out_list):
    cols, rows = 4, 6
    cell = CHAR_CELL * CHAR_PPU
    for name, src in CHARS.items():
        rgba = remove_bg(load(SRC / src))
        H, W = rgba.shape[:2]
        frames = []
        ys = grid_cuts(rgba[..., 3] >= 120, rows, axis=1)
        xs = grid_cuts(rgba[..., 3] >= 120, cols, axis=0)
        for r in range(rows):
            for c in range(cols):
                part = rgba[ys[r]:ys[r + 1], xs[c]:xs[c + 1]]
                frames.append(trim(keep_main(part), alpha_min=120))
        stand_h = max(f.height for f in frames[:16])
        scale = CHAR_HEIGHT * CHAR_PPU / stand_h
        sheet = Image.new("RGBA", (cols * cell, rows * cell), (0, 0, 0, 0))
        for i, f in enumerate(frames):
            s = scale
            if f.width * s > cell:
                s = cell / f.width
            f2 = f.resize((max(1, round(f.width * s)), max(1, round(f.height * s))), Image.LANCZOS)
            x = (i % cols) * cell + (cell - f2.width) // 2
            y = (i // cols) * cell + cell - f2.height - 2
            sheet.alpha_composite(f2, (x, y))
        save(sheet, f"chars/{name}.png", out_list)


def _main_only(img: Image.Image) -> Image.Image:
    """只留最大的一塊和跟它上下重疊的碎片（例如第二滴汗），去掉底下獨立的影子。"""
    a = np.array(img)
    solid = a[..., 3] >= 60
    lab, n = ndimage.label(ndimage.binary_dilation(solid, iterations=2))
    if n <= 1:
        return img
    areas = ndimage.sum(solid, lab, range(1, n + 1))
    main = int(np.argmax(areas)) + 1
    ys = np.where(lab == main)[0]
    y0, y1 = ys.min(), ys.max()
    keep = [main]
    for i, sl in enumerate(ndimage.find_objects(lab), start=1):
        if i != main and sl[0].start < y1 - (y1 - y0) * 0.15:
            keep.append(i)
    a[~np.isin(lab, keep), 3] = 0
    return trim(Image.fromarray(a))


def do_levels(out_list):
    for name, (src, lv3_units) in LEVELS.items():
        rgba = remove_bg(load(SRC / src), holes=name in HOLES)
        parts = split_row(rgba, 4)
        k = lv3_units * PPU / parts[2].width
        for lv, part in enumerate(parts, start=1):
            img = part.resize((max(1, round(part.width * k)), max(1, round(part.height * k))), Image.LANCZOS)
            save(img, f"buildings/{name}_{lv}.png", out_list)
    src, (tw, th) = FIELD_LEVELS
    parts = split_row(remove_bg(load(SRC / src)), 4)
    for lv, part in enumerate(parts, start=1):
        a = np.array(part)
        ys, xs = np.where(a[..., 3] > 200)
        # 往內縮一點，避開鋸齒草邊；再依 3:2 從中間裁
        x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
        ins = int((x1 - x0) * 0.04)
        x0, x1, y0, y1 = x0 + ins, x1 - ins, y0 + ins, y1 - ins
        h = int((x1 - x0) * th / tw)
        cy = (y0 + y1) // 2
        crop = part.crop((x0, cy - h // 2, x1, cy - h // 2 + h)).resize((tw * PPU, th * PPU), Image.LANCZOS)
        save(crop, f"buildings/field_{lv}.png", out_list)
    src, names = PLOT_SET
    for (name, units), part in zip(names, split_row(remove_bg(load(SRC / src)), len(names))):
        save(fit_width(part, units), f"buildings/{name}.png", out_list)
    src, names = ICON_ROW
    for (name, units), part in zip(names, split_row(remove_bg(load(SRC / src)), len(names))):
        save(fit_width(part, units), f"icons/{name}.png", out_list)
    src, names = FX_SET
    for (name, units), part in zip(names, split_row(remove_bg(load(SRC / src)), len(names))):
        save(fit_width(_main_only(part), units), f"icons/{name}.png", out_list)


def do_events(out_list):
    for name in EVENT_ART:
        im = Image.open(SRC / "events" / f"{name}.jpeg").convert("RGB")
        w, h = im.size
        ch = w // 2
        top = max(0, (h - ch) // 2)
        im = im.crop((0, top, w, top + ch)).resize((600, 300), Image.LANCZOS)
        dst = OUT / "events" / f"{name}.jpg"
        dst.parent.mkdir(parents=True, exist_ok=True)
        im.save(dst, quality=86)
        print(f"  events/{name}.jpg  600×300")


def do_ui(out_list):
    """UI 套件：卷軸框、玉飾頭像框、資源條、三色按鈕。保留較高解析度，遊戲裡用九宮格縮放。"""
    rgba = remove_bg(load(SRC / "ui/ui_kit.webp"))
    parts = split_objects(rgba, 6)
    frames, buttons = parts[:3], parts[3:]
    names = ["panel_scroll", "frame_jade", "bar_pill"]
    for name, img in zip(names, frames):
        save(img.resize((img.width // 2, img.height // 2), Image.LANCZOS), f"ui/{name}.png", out_list)
    for img in buttons:
        a = np.array(img).astype(int)
        m = a[..., 3] > 200
        r, g, b = (a[..., i][m].mean() for i in range(3))
        name = "btn_green" if g > r else ("btn_red" if g < r * 0.6 else "btn_yellow")
        save(img.resize((img.width // 2, img.height // 2), Image.LANCZOS), f"ui/{name}.png", out_list)


def save(img: Image.Image, rel: str, out_list):
    p = OUT / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    img.save(p)
    out_list.append((rel, img))
    print(f"  {rel}  {img.width}×{img.height}")


def preview(items):
    """全部輸出貼在草綠底上，方便人工檢查去背和影子。"""
    pad, x, y, row_h, W = 12, 12, 12, 0, 1400
    pos = []
    for rel, img in items:
        if x + img.width + pad > W:
            x, y, row_h = 12, y + row_h + pad, 0
        pos.append((x, y, img))
        x += img.width + pad
        row_h = max(row_h, img.height)
    canvas = Image.new("RGBA", (W, y + row_h + pad), (140, 170, 110, 255))
    for x, y, img in pos:
        canvas.alpha_composite(img, (x, y))
    out = ROOT / "build" / "art_preview.png"
    out.parent.mkdir(exist_ok=True)
    canvas.save(out)
    print("預覽：", out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", choices=["events", "buildings", "levels", "props", "tiles", "paths", "chars", "ui"])
    a = ap.parse_args()
    items = []
    steps = {"events": do_events, "buildings": do_buildings, "levels": do_levels, "props": do_props, "tiles": do_tiles, "paths": do_paths, "chars": do_chars, "ui": do_ui}
    for key, fn in steps.items():
        if a.only in (None, key):
            print(f"▶ {key}")
            fn(items)
    preview(items)


if __name__ == "__main__":
    main()
