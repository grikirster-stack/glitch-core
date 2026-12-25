"""Фоны декораций «Звёздного зёрнышка 3»: зал под красным месяцем, мир без имён, ворота.

Манера та же, что во второй части (tools/video/star2_backdrop.py): маски дальнего и среднего плана в
тонах 40, 80 и 120, всё квадратное, период бесшовный. Луга Мурлуги берутся оттуда без изменений.

    python tools/video/star3_backdrop.py        # PNG в .work/star3/backdrop/
"""
from pathlib import Path
import random
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import star2_backdrop as BD  # noqa: E402

ROOT = BD.ROOT
OUT = ROOT / ".work" / "star3" / "backdrop"
FAR_SIZE, MID_SIZE, STEP, TONE = BD.FAR_SIZE, BD.MID_SIZE, BD.STEP, BD.TONE


def boxes(draw, width, tone, rects):
    """Прямоугольники (x0, y0, x1, y1) с заворотом через край периода."""
    for x0, y0, x1, y1 in rects:
        for shift in (-width, 0, width):
            draw.rectangle((x0 + shift, y0, x1 + shift, y1), fill=tone)


def far_hall(seed=71):
    """Дали зала: низкие холмы в дымке — над ними много неба, в нём висит месяц."""
    img = Image.new("L", FAR_SIZE, 0)
    BD.paint(img, BD.dune_line(FAR_SIZE[0], [(4, 26, 44, 120, 190)], 24, seed, lee=1.0), TONE[1])
    BD.paint(img, BD.dune_line(FAR_SIZE[0], [(5, 12, 24, 90, 150)], 14, seed + 1, lee=1.0), TONE[2])
    BD.paint(img, BD.dune_line(FAR_SIZE[0], [(6, 6, 14, 70, 120)], 6, seed + 2, lee=1.0), TONE[0])
    return img


def mid_hall(seed=83):
    """Колоннада вдали: столбы парами, на них балки; на некоторых горят фонари (третий тон)."""
    img = Image.new("L", MID_SIZE, 0)
    width, bottom = MID_SIZE
    BD.paint(img, BD.dune_line(width, [(5, 8, 18, 130, 210)], 8, seed, lee=1.0), TONE[0])
    draw = ImageDraw.Draw(img)
    rng = random.Random(seed)
    count = 8
    for k in range(count):
        x = int((k + rng.uniform(0.2, 0.6)) * width / count) // STEP * STEP
        tall = rng.choice((56, 72, 88))
        gap = rng.choice((36, 44))
        top = bottom - tall
        for left in (x, x + gap):
            boxes(draw, width, TONE[1], [(left, top, left + 7, bottom - 10), (left - 2, top, left + 9, top + 3)])
        if rng.random() < 0.65:                     # балка на паре столбов
            boxes(draw, width, TONE[1], [(x - 4, top - 6, x + gap + 11, top - 1)])
        lamp = x + rng.choice((0, gap)) + 3
        boxes(draw, width, TONE[2], [(lamp, top + 14, lamp + 1, top + 17)])
    return img


def bank(draw, width, base, seed, count, radius, tone):
    """Гряда облаков: ряд кругов разного размера, под ними сплошной низ."""
    rng = random.Random(seed)
    for k in range(count):
        cx = int((k + rng.uniform(0.1, 0.9)) * width / count)
        r = int(rng.uniform(*radius))
        for shift in (-width, 0, width):
            draw.ellipse((cx - r + shift, base - r, cx + r + shift, base + r), fill=tone)
    draw.rectangle((0, base, width - 1, 10 ** 4), fill=tone)


def far_dream():
    """Розовые облака до самого горизонта: три гряды, ближние темнее."""
    img = Image.new("L", FAR_SIZE, 0)
    draw = ImageDraw.Draw(img)
    width, bottom = FAR_SIZE
    bank(draw, width, bottom - 44, 5, 11, (18, 34), TONE[1])
    bank(draw, width, bottom - 26, 6, 13, (14, 26), TONE[2])
    bank(draw, width, bottom - 8, 7, 15, (10, 20), TONE[0])
    return img


def islet(draw, width, cx, top, half, tone, tip):
    """Парящий островок: плоский верх, низ сходится ступеньками."""
    rows = []
    wide = half
    y = top
    while wide > 3:
        rows.append((cx - wide, y, cx + wide - 1, y + 3))
        wide -= tip
        y += 4
    boxes(draw, width, tone, rows)


def mid_dream():
    """Парящие острова и огромные арки вдали."""
    img = Image.new("L", MID_SIZE, 0)
    draw = ImageDraw.Draw(img)
    width, bottom = MID_SIZE
    for x, tall, wide, thick in ((130, 92, 60, 10), (164, 66, 44, 8), (610, 104, 74, 12), (660, 72, 48, 8)):
        top = bottom - tall
        boxes(draw, width, TONE[1], [(x, top, x + wide - 1, top + thick - 1), (x, top, x + thick - 1, bottom),
                                     (x + wide - thick, top, x + wide - 1, bottom)])
    for cx, up, half, tip in ((60, 70, 26, 5), (300, 96, 34, 6), (372, 62, 18, 4), (470, 84, 24, 5),
                              (800, 98, 30, 6), (880, 66, 20, 4)):
        islet(draw, width, cx, bottom - up, half, TONE[0], tip)
    return img


def build():
    """Все маски фильма → {имя: путь}."""
    OUT.mkdir(parents=True, exist_ok=True)
    masks = {
        "far_hall": far_hall(),
        "mid_hall": mid_hall(),
        "far_dream": far_dream(),
        "mid_dream": mid_dream(),
        "mid_none": Image.new("L", MID_SIZE, 0),
        "far_meadow": BD.far_meadow(41),
        "mid_meadow": BD.mid_meadow(57),
    }
    paths = {}
    for name, img in masks.items():
        path = OUT / f"{name}.png"
        img.save(path)
        paths[name] = path.as_posix()
    return paths


if __name__ == "__main__":
    for name, path in build().items():
        print(name, path)
