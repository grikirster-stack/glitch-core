"""Пиксельная графика ролика «Кто стучит из-под земли?» (docs/video_rust_story.md): холст, шрифт, плашки, наезды.

Клиент на Rust рисует кадр 640×360, ролик — 1920×1080: точка игры — ровно 3×3 точки экрана. Все вставки рисуются
в тех же точках, тем же шрифтом (он читается прямо из engine/client/src/text.rs) и той же палитрой, а двигаются
плавно, по точкам экрана.
"""
import functools
import math
from pathlib import Path
import re
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
SHELF = ROOT / "videos/rust-story"
RAW = SHELF / "raw"
W, H, FPS, UNIT = 640, 360, 60, 3

INK, PANEL, EDGE = (14, 20, 32), (18, 26, 40), (62, 84, 120)
CREAM, YEL, TEAL, RED, LILAC = (246, 238, 216), (255, 214, 120), (100, 240, 200), (255, 90, 110), (196, 176, 255)


# ------------------------------------------------------------------ ДВИЖЕНИЕ
def clip(k):
    return min(1.0, max(0.0, k))


def ease(k):
    """Плавно туда и обратно."""
    k = clip(k)
    return k * k * (3 - 2 * k)


def out(k):
    """Быстро — и мягкая остановка."""
    return 1 - (1 - clip(k)) ** 3


def back(k, over=1.7):
    """С перелётом, как у резинки."""
    k = clip(k) - 1
    return 1 + (over + 1) * k ** 3 + over * k ** 2


def between(a, b, k):
    return a + (b - a) * k


def life(now, start, stop, rise=10, fall=8):
    """Жизнь вставки: 0…1 на входе, 1, 1…0 на выходе."""
    return min(clip((now - start + 1) / rise), clip((stop - now) / fall))


# ------------------------------------------------------------------ ШРИФТ ИГРЫ
@functools.lru_cache(maxsize=1)
def glyphs():
    """Буквы 5×7 из клиента игры: знак → семь строк по пять бит."""
    source = (ROOT / "engine/client/src/text.rs").read_text(encoding="utf-8")
    book = {}
    for names, rows in re.findall(r"^\s+((?:'(?:\\.|[^'])'(?: \| )?)+) => \[([\d, ]+)\],", source, re.M):
        art = np.array([[int(row) >> (4 - x) & 1 for x in range(5)] for row in rows.split(",")], bool)
        for name in re.findall(r"'(\\.|[^'])'", names):
            book[name[-1]] = art
    return book


def ink(text):
    """Строка как маска 7×N."""
    book = glyphs()
    text = text.upper()
    mask = np.zeros((7, max(1, len(text) * 6 - 1)), bool)
    for k, sign in enumerate(text):
        if sign in book:
            mask[:, k * 6:k * 6 + 5] = book[sign]
    return mask


def fold(text, width):
    """Разбить текст на строки не шире width знаков; «|» — перенос."""
    rows = []
    for part in text.split("|"):
        row = ""
        for word in part.split():
            if row and len(row) + 1 + len(word) > width:
                rows.append(row)
                row = word
            else:
                row = f"{row} {word}".strip()
        rows.append(row)
    return rows


@functools.lru_cache(maxsize=512)
def write(text, color=CREAM, size=1, edge=None, align="left", leading=3):
    """Надпись шрифтом игры → RGBA в точках игры; edge — цвет обводки в одну точку."""
    rows = text.split("|")
    masks = [ink(row).repeat(size, 0).repeat(size, 1) for row in rows]
    pad = 1 if edge else 0
    width = max(mask.shape[1] for mask in masks) + 2 * pad
    step = (7 + leading) * size
    height = step * (len(rows) - 1) + 7 * size + 2 * pad
    body = np.zeros((height, width), bool)
    for k, mask in enumerate(masks):
        spare = width - 2 * pad - mask.shape[1]
        x = pad + {"left": 0, "center": spare // 2, "right": spare}[align]
        body[pad + k * step:pad + k * step + 7 * size, x:x + mask.shape[1]] = mask
    art = np.zeros((height, width, 4), np.uint8)
    if edge:
        fat = body.copy()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                fat |= np.roll(np.roll(body, dy, 0), dx, 1)
        art[fat] = (*edge, 255)
    art[body] = (*color, 255)
    return Image.fromarray(art, "RGBA")


def plate(w, h, fill=PANEL, edge=EDGE, alpha=235):
    """Плашка интерфейса игры: тёмное поле и рамка в точку."""
    art = Image.new("RGBA", (w, h), (*fill, alpha))
    ImageDraw.Draw(art).rectangle([0, 0, w - 1, h - 1], outline=(*edge, 255))
    return art


def over(art, piece, x, y):
    """Положить рисунок на рисунок, точка в точку."""
    art.alpha_composite(piece, (max(0, int(x)), max(0, int(y))), (max(0, -int(x)), max(0, -int(y))))
    return art


def drawn(rows, colors):
    """Рисунок из строк: знак → цвет, точка — пусто."""
    art = Image.new("RGBA", (max(map(len, rows)), len(rows)), (0, 0, 0, 0))
    for y, row in enumerate(rows):
        for x, sign in enumerate(row):
            if sign in colors:
                art.putpixel((x, y), (*colors[sign], 255))
    return art


# ------------------------------------------------------------------ СЦЕНА
class Stage:
    """Кадр 1920×1080 (или вертикальный): кладёт рисунки в точках игры, крупнее в unit раз."""

    def __init__(self, picture, unit=UNIT):
        self.picture, self.unit = picture, unit

    def put(self, art, x, y, scale=1.0, angle=0.0, alpha=1.0, squash=1.0, anchor=(0.5, 0.5)):
        """Рисунок якорем в точку (x, y) холста."""
        if alpha <= 0.02 or scale <= 0.02:
            return
        w = max(1, round(art.width * scale * self.unit * squash))
        h = max(1, round(art.height * scale * self.unit / squash))
        big = art if (w, h) == art.size else art.resize((w, h), Image.NEAREST)
        if abs(angle) > 0.05:
            big = big.rotate(angle, Image.BICUBIC, expand=True)
        mask = big.getchannel("A")
        if alpha < 0.99:
            mask = mask.point(lambda v: int(v * alpha))
        left = round(x * self.unit - big.width * anchor[0])
        top = round(y * self.unit - big.height * anchor[1])
        self.picture.paste(big.convert("RGB"), (left, top), mask)

    def shade(self, alpha, color=INK):
        """Затемнить весь кадр."""
        if alpha > 0.01:
            veil = Image.new("RGB", self.picture.size, color)
            self.picture.paste(veil, (0, 0), Image.new("L", self.picture.size, int(255 * clip(alpha))))


def view(frame, x=W / 2, y=H / 2, zoom=1.0, size=(W * UNIT, H * UNIT), unit=UNIT):
    """Часть кадра игры вокруг (x, y), крупнее в zoom раз. Края точек остаются резкими при любом наезде."""
    scale = unit * zoom
    w, h = size[0] / scale, size[1] / scale
    left = min(max(x - w / 2, 0), W - w) if w <= W else (W - w) / 2
    top = min(max(y - h / 2, 0), H - h) if h <= H else (H - h) / 2
    whole = abs(scale - round(scale)) < 1e-6 and all(abs(v * scale - round(v * scale)) < 1e-6 for v in (left, top))
    if whole and w <= W and h <= H:
        cols = ((np.arange(size[0]) + 0.5) / scale + left).astype(int).clip(0, W - 1)
        rows = ((np.arange(size[1]) + 0.5) / scale + top).astype(int).clip(0, H - 1)
        return Image.frombytes("RGB", size, frame[:, cols][rows].tobytes(), "raw", "RGBX")
    fat = math.ceil(scale - 1e-6)
    x0, y0 = max(0, int(left)), max(0, int(top))
    x1, y1 = min(W, math.ceil(left + w) + 1), min(H, math.ceil(top + h) + 1)
    part = frame[y0:y1, x0:x1].repeat(fat, 1).repeat(fat, 0)
    big = Image.frombytes("RGB", (part.shape[1], part.shape[0]), part.tobytes(), "raw", "RGBX")
    if w <= W and h <= H:
        box = ((left - x0) * fat, (top - y0) * fat, min(big.width, (left - x0 + w) * fat), min(big.height, (top - y0 + h) * fat))
        return big.resize(size, Image.BOX, box=box)
    # Кадр уже экрана: поля остаются тёмными.
    page = Image.new("RGB", size, INK)
    fit = big.resize((round((x1 - x0) * scale), round((y1 - y0) * scale)), Image.BOX)
    page.paste(fit, (round((x0 - left) * scale), round((y0 - top) * scale)))
    return page


# ------------------------------------------------------------------ КАДРЫ ДУБЛЕЙ
class Reel:
    """Дубль покадрово: читает подряд, а на прыжок открывает заново."""

    def __init__(self, take):
        self.path, self.pipe, self.next, self.last = RAW / f"{take}.mkv", None, 0, None

    def open(self, index):
        self.close()
        self.pipe = subprocess.Popen(
            [str(ENV.FFMPEG), "-v", "fatal", "-threads", "2", "-ss", f"{max(0, index - 0.5) / FPS:.5f}", "-i", str(self.path),
             "-vf", f"scale={W}:{H}:flags=neighbor,settb=1/{FPS},setpts=N", "-fps_mode", "passthrough",
             "-f", "rawvideo", "-pix_fmt", "rgb0", "-"],
            stdout=subprocess.PIPE)
        self.next = index

    def at(self, index):
        """Кадр index как массив 360×640 точек RGBX."""
        if self.last is not None and index == self.next - 1:
            return self.last
        if self.pipe is None or index < self.next or index > self.next + 90:
            self.open(index)
        while self.next <= index:
            data = self.pipe.stdout.read(W * H * 4)
            if len(data) < W * H * 4:
                break
            self.last = np.frombuffer(data, np.uint32).reshape(H, W)
            self.next += 1
        return self.last

    def close(self):
        if self.pipe:
            self.pipe.kill()
            self.pipe.wait()
            self.pipe = None


@functools.lru_cache(maxsize=64)
def snap(take, index):
    """Один кадр дубля."""
    reel = Reel(take)
    frame = reel.at(index)
    reel.close()
    return frame


def picture(frame, box=(0, 0, W, H)):
    """Кусок кадра игры как рисунок в точках игры."""
    x, y, w, h = box
    part = np.ascontiguousarray(frame[y:y + h, x:x + w])
    return Image.frombytes("RGB", (w, h), part.tobytes(), "raw", "RGBX").convert("RGBA")


# ------------------------------------------------------------------ ДИАФРАГМА
def cat_hole(radius, x, y, w=W, h=H):
    """Кошачья голова радиуса radius вокруг (x, y): маска в точках игры."""
    mask = Image.new("L", (w, h), 0)
    if radius < 1:
        return mask
    pen = ImageDraw.Draw(mask)
    pen.ellipse([x - radius, y - radius * 0.86, x + radius, y + radius * 0.86], fill=255)
    for side in (-1, 1):
        pen.polygon([(x + side * radius * 0.97, y - radius * 0.2), (x + side * radius * 0.86, y - radius * 1.32),
                     (x + side * radius * 0.2, y - radius * 0.82)], fill=255)
    return mask


def iris(stage, radius, x, y, rim=YEL):
    """Закрыть всё, кроме кошачьей головы."""
    w, h = math.ceil(stage.picture.width / stage.unit), math.ceil(stage.picture.height / stage.unit)
    hole = cat_hole(radius, x, y, w, h)
    veil = Image.new("RGB", (w, h), INK)
    if radius > 1:
        veil.paste(Image.new("RGB", (w, h), rim), (0, 0), cat_hole(radius + 3, x, y, w, h))
    size = (w * stage.unit, h * stage.unit)
    stage.picture.paste(veil.resize(size, Image.NEAREST), (0, 0), hole.point(lambda v: 255 - v).resize(size, Image.NEAREST))
