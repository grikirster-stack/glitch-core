"""Дали «Звёздного зёрнышка 4»: луг над Подлужьем, город с башнями и сады Вечных нор.

Манера прежняя (tools/video/star3_backdrop.py): маски дальнего и среднего плана в тонах 40, 80 и 120, период
бесшовный. Луг — тот же, что в Мурлуге второй и третьей частей: Подлужье под ним.

    python3 tools/video/star4_backdrop.py       # PNG в .work/star4/backdrop/
"""
from pathlib import Path
import random
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import star2_backdrop as BD  # noqa: E402
from star3_backdrop import FAR_SIZE, MID_SIZE, STEP, TONE, boxes  # noqa: E402

OUT = BD.ROOT / ".work" / "star4" / "backdrop"


def far_town(seed=23):
    """Холмы и на них маленькие башни-грибки с огоньками: родня той, что с глазом."""
    img = Image.new("L", FAR_SIZE, 0)
    width, bottom = FAR_SIZE
    BD.paint(img, BD.dune_line(width, [(3, 30, 50, 130, 200)], 26, seed, lee=1.0), TONE[1])
    BD.paint(img, BD.dune_line(width, [(4, 14, 30, 90, 160)], 14, seed + 1, lee=1.0), TONE[2])
    draw = ImageDraw.Draw(img)
    rng = random.Random(seed)
    for k in range(7):
        x = int((k + rng.uniform(0.15, 0.75)) * width / 7) // STEP * STEP
        tall = rng.choice((26, 32, 40))
        top = bottom - 22 - tall
        boxes(draw, width, TONE[0], [(x, top + 8, x + 5, bottom - 10), (x - 3, top, x + 8, top + 9), (x - 1, top - 3, x + 6, top)])
        boxes(draw, width, TONE[1], [(x + 2, top + 3, x + 3, top + 5)])
    BD.paint(img, BD.dune_line(width, [(6, 6, 14, 70, 120)], 6, seed + 2, lee=1.0), TONE[0])
    return img


def mid_town(seed=37):
    """Ближний ряд: ступенчатые холмы, на них кипарисы и столбики с огнями."""
    img = Image.new("L", MID_SIZE, 0)
    width, bottom = MID_SIZE
    BD.paint(img, BD.dune_line(width, [(5, 14, 30, 130, 210)], 12, seed, lee=1.0), TONE[0])
    draw = ImageDraw.Draw(img)
    rng = random.Random(seed)
    for k in range(16):
        x = int((k + rng.uniform(0.1, 0.9)) * width / 16) // STEP * STEP
        tall = rng.choice((30, 38, 48))
        base = bottom - 10
        rows = [(x - 1 - w, base - tall + y, x + 2 + w, base - tall + y + 5)
                for y, w in zip(range(0, tall, 6), (0, 1, 2, 3, 3, 3, 2, 2))]
        boxes(draw, width, TONE[1] if k % 3 else TONE[0], rows)
        if k % 4 == 1:
            boxes(draw, width, TONE[2], [(x + 12, base - 18, x + 13, base - 16)])
    return img


def build():
    """Все маски фильма → {имя: путь}."""
    OUT.mkdir(parents=True, exist_ok=True)
    masks = {
        "far_meadow": BD.far_meadow(41),
        "mid_meadow": BD.mid_meadow(57),
        "far_town": far_town(),
        "mid_town": mid_town(),
        "mid_none": Image.new("L", MID_SIZE, 0),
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
