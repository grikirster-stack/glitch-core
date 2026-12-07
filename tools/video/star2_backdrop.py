"""Фоны декораций «Звёздного зёрнышка 2»: силуэты барханов для дальнего и среднего плана.

Игра рисует дали по маскам (scripts/ui/sky_backdrop.gd): яркость 40, 80 и 120 — три тона слоя,
0 — небо. Съёмка подменяет маски своими (setup "backdrop" в tools/llm_play.gd) — у сухой долины,
башни Смотрителя и колеса вместо деревьев луга на горизонте барханы.

    python tools/video/star2_backdrop.py        # PNG в .work/star2/backdrop/ и лист-превью
"""
import math
from pathlib import Path
import random

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / ".work" / "star2" / "backdrop"
FAR_SIZE = (640, 96)      # период и высота дальнего плана, px мира
MID_SIZE = (960, 128)     # среднего
STEP = 2                  # всё квадратное: столбики по 2 px, высоты кратны 2
TONE = (40, 80, 120)      # яркости маски: первый, второй и третий тон слоя
# Столбец далёкой башни на маске среднего плана. Слой едет за камерой в 0,3 её хода: на общих
# планах долины (камера у x 123–126) башня стоит у левого края кадра, на крупных — за кадром.
TOWER_AT = 498


def dune_line(width, bumps, base, seed, lee=0.62):
    """Высота гряды барханов по столбцам: бархан — пологая дуга слева и крутая справа
    (lee — во сколько раз правый склон короче; 1 — круглый холм луга).
    bumps — [(число, высота от, до, полуширина от, до)]; период бесшовный."""
    rng = random.Random(seed)
    arcs = []
    for count, h0, h1, w0, w1 in bumps:
        for k in range(count):
            centre = (k + rng.uniform(0.15, 0.85)) * width / count
            arcs.append((centre, rng.uniform(h0, h1), rng.uniform(w0, w1)))
    heights = []
    for x in range(0, width, STEP):
        top = base
        for centre, height, half in arcs:
            for shift in (-width, 0, width):
                d = x - (centre + shift)
                reach = half if d < 0 else half * lee       # подветренный склон круче
                if abs(d) < reach:
                    top = max(top, base + height * (1.0 - (d / reach) ** 2))
        heights.append(int(top // STEP) * STEP)
    return heights


def paint(img, heights, tone, lit=None, lit_tone=None):
    """Гряда на маске снизу вверх; lit — толщина светлой кромки на наветренном склоне."""
    draw = ImageDraw.Draw(img)
    width, bottom = img.size
    for k, h in enumerate(heights):
        x = k * STEP
        if h <= 0:
            continue
        draw.rectangle((x, bottom - h, x + STEP - 1, bottom - 1), fill=tone)
        left = heights[k - 1]
        if lit and h >= left:          # склон поднимается слева направо: на него светит солнце
            draw.rectangle((x, bottom - h, x + STEP - 1, bottom - h + lit - 1), fill=lit_tone)


def far_dunes(seed=7):
    """Дальний план: три гряды в дымке — чем дальше, тем выше и светлее."""
    img = Image.new("L", FAR_SIZE, 0)
    paint(img, dune_line(FAR_SIZE[0], [(4, 52, 84, 120, 190)], 30, seed), TONE[1])
    paint(img, dune_line(FAR_SIZE[0], [(5, 30, 50, 90, 150)], 20, seed + 1), TONE[2])
    paint(img, dune_line(FAR_SIZE[0], [(6, 14, 28, 70, 120)], 8, seed + 2), TONE[0])
    return img


def mid_dunes(seed=21, tower_at=None):
    """Средний план: ближние барханы со светлой кромкой; tower_at — столбец далёкой башни
    Смотрителя (домик на высоких ногах, глаза — третий тон: в сумерках и ночью светятся)."""
    img = Image.new("L", MID_SIZE, 0)
    heights = dune_line(MID_SIZE[0], [(5, 22, 46, 120, 210)], 8, seed)
    if tower_at is not None:
        tower(img, tower_at, heights[tower_at // STEP] - 4)
    paint(img, heights, TONE[0], lit=2, lit_tone=TONE[1])
    return img


def tower(img, x, base):
    """Силуэт башни вдали: две ноги, домик, крыша ступеньками, начало лестницы и два огонька-глаза
    (лестница короткая: на крупных планах долины башня уходит за левый край кадра целиком).
    base — на какой высоте над низом маски стоят ноги (на гребне бархана)."""
    draw = ImageDraw.Draw(img)
    ground = img.size[1] - base
    floor = ground - 40                    # пол домика
    for leg in (x - 6, x + 4):
        draw.rectangle((leg, floor, leg + 1, ground), fill=TONE[0])
    draw.rectangle((x - 7, floor - 9, x + 6, floor), fill=TONE[0])         # домик
    for k in range(3):                                                      # крыша ступеньками
        draw.rectangle((x - 9 + k * 3, floor - 11 - k * 2, x + 8 - k * 3, floor - 10 - k * 2), fill=TONE[0])
    for k in range(4):                                                      # начало лестницы вправо вниз
        draw.rectangle((x + 7 + k * 2, floor + k * 2, x + 9 + k * 2, floor + k * 2 + 1), fill=TONE[0])
    draw.rectangle((x - 3, floor - 6, x - 2, floor - 5), fill=TONE[2])
    draw.rectangle((x + 1, floor - 6, x + 2, floor - 5), fill=TONE[2])


def far_meadow(seed=41):
    """Дали Мурлуги: розовые облака у горизонта (третий тон) и две гряды круглых зелёных холмов."""
    img = Image.new("L", FAR_SIZE, 0)
    draw = ImageDraw.Draw(img)
    rng = random.Random(seed)
    bottom = FAR_SIZE[1]
    for k in range(5):                                   # облака: гроздья кругов, низ плоский
        cx = int((k + rng.uniform(0.2, 0.8)) * FAR_SIZE[0] / 5)
        cy = bottom - rng.randint(52, 74)
        for shift in (-FAR_SIZE[0], 0, FAR_SIZE[0]):
            for dx, r in ((-22, 9), (-9, 14), (8, 17), (24, 11), (38, 7)):
                x = cx + dx + shift
                draw.ellipse((x - r, cy - r, x + r, cy + r), fill=TONE[2])
            draw.rectangle((cx - 30 + shift, cy, cx + 44 + shift, cy + 6), fill=TONE[2])
    paint(img, dune_line(FAR_SIZE[0], [(4, 30, 52, 110, 180)], 20, seed + 1, lee=1.0), TONE[1])
    paint(img, dune_line(FAR_SIZE[0], [(5, 14, 28, 80, 140)], 8, seed + 2, lee=1.0), TONE[0])
    return img


def mid_meadow(seed=57):
    """Средний план Мурлуги: ближние холмы и сиреневые домики на ножках (второй тон)."""
    img = Image.new("L", MID_SIZE, 0)
    heights = dune_line(MID_SIZE[0], [(5, 30, 56, 130, 210)], 10, seed, lee=1.0)
    paint(img, heights, TONE[0])
    draw = ImageDraw.Draw(img)
    rng = random.Random(seed + 1)
    bottom = MID_SIZE[1]
    for k in range(5):
        x = int((k + rng.uniform(0.25, 0.75)) * MID_SIZE[0] / 5)
        ground = bottom - heights[(x // STEP) % len(heights)] + 2
        leg = rng.choice((18, 22, 28))
        draw.rectangle((x - 2, ground - leg, x + 1, ground), fill=TONE[1])                 # ножка
        top = ground - leg - 14
        draw.rectangle((x - 11, top, x + 10, ground - leg), fill=TONE[1])                  # домик
        draw.rectangle((x - 9, top - 2, x + 8, top), fill=TONE[1])                         # скруглённый верх
        for wx in (x - 8, x + 2):                                                          # окошки — насквозь
            draw.rectangle((wx, top + 4, wx + 4, top + 8), fill=0)
    return img


def build():
    """Все маски фильма → {имя: путь}."""
    OUT.mkdir(parents=True, exist_ok=True)
    masks = {
        "far_dunes": far_dunes(7),
        "mid_dunes": mid_dunes(21),
        "mid_tower": mid_dunes(21, tower_at=TOWER_AT),
        "far_wheel": far_dunes(19),
        "mid_wheel": mid_dunes(33),
        "mid_none": Image.new("L", MID_SIZE, 0),
        "far_meadow": far_meadow(41),
        "mid_meadow": mid_meadow(57),
    }
    paths = {}
    for name, img in masks.items():
        path = OUT / f"{name}.png"
        img.save(path)
        paths[name] = path.as_posix()
    return paths


def preview(far_path, mid_path, colors, path):
    """Как фон ляжет в кадре (без параллакса): небо, дальний и средний план."""
    far = Image.open(far_path)
    mid = Image.open(mid_path)
    width, height = 960, 300
    horizon = 190
    out = Image.new("RGB", (width, height), colors["sky_top"])
    px = out.load()
    top, hor = (hex_rgb(colors[k]) for k in ("sky_top", "sky_hor"))
    for y in range(height):
        t = min(1.0, max(0.0, y / horizon)) ** 1.25
        row = tuple(round(top[c] + (hor[c] - top[c]) * t) for c in range(3))
        for x in range(width):
            col = row
            fy = horizon - y
            if fy <= 0:
                col = hex_rgb(colors["far2"])
            elif fy <= FAR_SIZE[1]:
                v = far.getpixel((x % FAR_SIZE[0], FAR_SIZE[1] - fy))
                if v >= 20:
                    col = hex_rgb(colors[{40: "far2", 80: "far1", 120: "far_alt"}[v]])
            my = horizon + 6 - y
            if 0 < my <= MID_SIZE[1]:
                v = mid.getpixel((x % MID_SIZE[0], MID_SIZE[1] - my))
                if v >= 20:
                    col = hex_rgb(colors[{40: "mid1", 80: "mid2", 120: "glow"}[v]])
            px[x, y] = col
    out.save(path)
    return out


def hex_rgb(text):
    text = text.lstrip("#")
    return tuple(int(text[k:k + 2], 16) for k in (0, 2, 4))


if __name__ == "__main__":
    for name, path in build().items():
        print(name, path)
