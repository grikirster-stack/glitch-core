"""Motion-вставки серии «Физика с котиками Мурры»: титр, «луч через космос», итог.

Методика — навык vizavi-motion: раскадровка до сборки, типографика в действии, камера с
параллаксом и смазом, звук по событиям, просмотр первой сборки. Формат — по правилам канала,
а не по умолчаниям навыка: 1280×720, 30 к/с, пиксели «по ближайшему».

Кадры считаются по времени i / FPS (воспроизводимо), звук вставки — синтез numpy.
render(kind, out_dir, seconds, **params) пишет out_dir/%04d.png и out_dir/sfx.wav.
"""
from functools import lru_cache
import math
from pathlib import Path
import sys
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402

W, H, FPS = 1280, 720, 30
PX = 4
LW, LH = W // PX, H // PX
INK, YELLOW, WHITE, RED = (27, 35, 48), (255, 216, 110), (255, 255, 255), (229, 45, 39)
SUB = 3          # субкадры: смаз движения в пиксельном слое
SR = 48000
PORTRAIT = False


def set_size(w, h):
    """Размер кадра вставок: 1280×720 или вертикальный 1080×1920 (раскладка меняется)."""
    global W, H, LW, LH, PORTRAIT
    W, H = w, h
    LW, LH = w // PX, h // PX
    PORTRAIT = h > w


@lru_cache(maxsize=256)
def font(size):
    return ImageFont.truetype(str(ENV.FONT_BLACK), max(6, int(size)))


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease_io(x):
    x = clamp(x)
    return x * x * (3 - 2 * x)


def ease_back(x, s=1.9):
    x = clamp(x) - 1.0
    return x * x * ((s + 1) * x + s) + 1.0


def fit(text, size, max_w):
    """Самый крупный кегль не больше size, при котором строка влезает в max_w."""
    while size > 18 and font(size).getlength(text) > max_w:
        size -= 2
    return size


def outlined(d, xy, text, size, fill=WHITE, stroke=8, anchor="mm", alpha=255, shadow=5):
    """Текст с обводкой и тенью. Рисуется на своём слое и накладывается с прозрачностью:
    ImageDraw в RGBA не смешивает цвета, а пишет альфу прямо в кадр."""
    if alpha <= 2 or not text:
        return
    f = font(size)
    base = d._image
    box = d.textbbox(xy, text, font=f, anchor=anchor, stroke_width=stroke)
    pad = stroke + shadow + 4
    x0, y0 = int(box[0]) - pad, int(box[1]) - pad
    w, h = int(box[2] - box[0]) + 2 * pad, int(box[3] - box[1]) + 2 * pad
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    x, y = xy[0] - x0, xy[1] - y0
    if shadow:
        ld.text((x + shadow, y + shadow), text, font=f, fill=(0, 0, 0, 140), anchor=anchor,
                stroke_width=stroke, stroke_fill=(0, 0, 0, 140))
    ld.text((x, y), text, font=f, fill=fill + (255,), anchor=anchor, stroke_width=stroke, stroke_fill=INK + (255,))
    if alpha < 255:
        layer.putalpha(layer.getchannel("A").point(lambda v: v * alpha // 255))
    left, top = max(0, x0), max(0, y0)
    right, bottom = min(base.width, x0 + w), min(base.height, y0 + h)
    if right > left and bottom > top:
        base.alpha_composite(layer.crop((left - x0, top - y0, right - x0, bottom - y0)), (left, top))


def kinetic(d, cx, y, text, size, fill, t, t0, per=0.06, stroke=8, pulse=1.0):
    """Буквы по очереди выпрыгивают снизу с перелётом; раскладка — по готовой строке."""
    f = font(size)
    x = cx - f.getlength(text) / 2
    for i, ch in enumerate(text):
        w = f.getlength(ch)
        u = (t - t0 - i * per) / 0.26
        if u > 0 and ch != " ":
            k = ease_back(u) * pulse
            rise = (1 - clamp(u)) * size * 0.35
            outlined(d, (x + w / 2, y + rise), ch, size * k, fill, stroke, alpha=int(255 * clamp(u * 2.5)))
        x += w


def words(d, cx, y, text, size, fill, t, t0, per=0.14, stroke=9):
    """Слова по очереди: масштаб с перелётом."""
    f = font(size)
    parts = text.split(" ")
    space = f.getlength(" ")
    x = cx - f.getlength(text) / 2
    for i, word in enumerate(parts):
        w = f.getlength(word)
        u = (t - t0 - i * per) / 0.3
        if u > 0:
            outlined(d, (x + w / 2, y + (1 - clamp(u)) * 26), word, size * ease_back(u), fill, stroke,
                     alpha=int(255 * clamp(u * 2.2)))
        x += w + space


# ------------------------------------------------------------------ ЗВУК
def _env(n, attack, decay):
    t = np.arange(n) / SR
    return np.minimum(1.0, t / max(attack, 1e-4)) * np.exp(-t / decay)


def sfx(path, seconds, events):
    """events: [(секунда, вид, параметр)]: whoosh (длина), blip, ding (частота), pop."""
    out = np.zeros(int(seconds * SR) + SR)
    rng = np.random.default_rng(11)
    for at, kind, p in events:
        i0 = int(max(0.0, at) * SR)
        if kind == "whoosh":
            n = int(p * SR)
            noise = rng.uniform(-1, 1, n)
            sweep = np.linspace(0.02, 0.35, n)
            y = np.zeros(n)
            acc = 0.0
            for i in range(n):          # скользящий ФНЧ: шум «раскрывается»
                acc += sweep[i] * (noise[i] - acc)
                y[i] = acc
            shape = np.sin(np.linspace(0, math.pi, n)) ** 2
            sig = 0.22 * y * shape
        elif kind in ("blip", "ding"):
            dur = 0.16 if kind == "blip" else 0.9
            n = int(dur * SR)
            t = np.arange(n) / SR
            tone = np.sin(2 * math.pi * p * t) + 0.35 * np.sin(2 * math.pi * 2 * p * t)
            sig = (0.10 if kind == "blip" else 0.16) * tone * _env(n, 0.004, 0.05 if kind == "blip" else 0.28)
        else:                            # pop
            n = int(0.12 * SR)
            t = np.arange(n) / SR
            sig = 0.16 * np.sin(2 * math.pi * (220 + 380 * np.exp(-t * 40)) * t) * _env(n, 0.002, 0.03)
        out[i0:i0 + len(sig)] += sig[:max(0, len(out) - i0)]
    out = np.clip(out[:int(seconds * SR)], -0.9, 0.9)
    data = (np.stack([out, out], axis=1) * 32767).astype(np.int16)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(data.tobytes())


# ------------------------------------------------------------------ 1. ТИТР (прозрачный слой)
def title_frame(t, seconds, big=("", ""), sub=""):
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    band = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    a = int(150 * ease_io(t / 0.4))
    size = min(fit(big[0], 96 if PORTRAIT else 88, W - 120), fit(big[1], 96 if PORTRAIT else 88, W - 120))
    y1 = H * (0.20 if PORTRAIT else 0.25)
    y2 = y1 + size * 1.22
    ImageDraw.Draw(band).rectangle((0, int(y1 - size * 1.5), W, int(y2 + size * 2.0)), fill=(20, 14, 34, a))
    img.alpha_composite(band.filter(ImageFilter.GaussianBlur(40)))
    d = ImageDraw.Draw(img)
    words(d, W / 2, y1, big[0], size, WHITE, t, 0.15)
    words(d, W / 2, y2, big[1], size, YELLOW, t, 0.70)
    u = (t - 1.45) / 0.35
    if u > 0:
        outlined(d, (W / 2, y2 + size * 0.98 + (1 - ease_io(u)) * 18), sub, fit(sub, 40 if PORTRAIT else 34, W - 120),
                 WHITE, 5, alpha=int(255 * clamp(u)), shadow=3)
    return img


def title_events(big):
    ev = []
    for line, t0 in ((big[0], 0.15), (big[1], 0.70)):
        for i, _ in enumerate(line.split(" ")):
            ev.append((t0 + i * 0.14, "pop", 0))
    ev.append((1.45, "ding", 880.0))
    return ev


# ------------------------------------------------------------------ 2. ЛУЧ ЧЕРЕЗ КОСМОС
ARRIVE = 4.6
_STARS = np.random.default_rng(5).uniform(0, 1, (90, 3))


def _cam_ends():
    """Камера: от Солнца слева до планеты (в вертикали планета по центру)."""
    return 60 - LW * 0.31, 790 - LW * (0.5 if PORTRAIT else 0.72)


def _cam(ts):
    c0, c1 = _cam_ends()
    return c0 + (c1 - c0) * ease_io(ts / ARRIVE) + 5.0 * max(0.0, ts - ARRIVE)


def _space_low(ts):
    img = Image.new("RGB", (LW, LH))
    d = ImageDraw.Draw(img)
    for y in range(LH):
        k = y / LH
        d.line((0, y, LW, y), fill=(int(10 + 16 * k), int(9 + 6 * k), int(26 + 20 * k)))
    cam = _cam(ts)
    speed = abs(_cam(ts + 0.01) - _cam(ts - 0.01)) / 0.02
    bob = (LH - 180) // 2 + 3.0 * math.sin(ts * 0.9)
    for sx, sy, layer in _STARS:
        par = (0.12, 0.3, 0.55)[int(layer * 3)]
        x = (sx * 420 - cam * par) % 420 - 50
        y = (sy * LH + 3.0 * math.sin(ts * 0.9) * par) % LH
        tail = 1 + int(speed * par * 0.022)
        c = int(120 + 135 * par / 0.55)
        d.line((x, y, x + tail, y), fill=(c, c, min(255, c + 30)))
    # Солнце: диск, ядро, корона из квадратов.
    sx, sy = 60 - cam, 92 + bob
    for k in range(10):
        ang = ts * 0.7 + k * math.pi / 5
        r = 56 + 3 * math.sin(ts * 3 + k)
        d.rectangle((sx + r * math.cos(ang) - 3, sy + r * math.sin(ang) - 3,
                     sx + r * math.cos(ang) + 3, sy + r * math.sin(ang) + 3), fill=(255, 190, 80))
    d.ellipse((sx - 46, sy - 46, sx + 46, sy + 46), fill=(255, 205, 96))
    d.ellipse((sx - 34, sy - 34, sx + 34, sy + 34), fill=(255, 232, 150))
    d.ellipse((sx - 18, sy - 18, sx + 18, sy + 18), fill=(255, 248, 214))
    # Планета Мурра: лиловый диск с полосами, домик и коллектор на макушке.
    px, py = 790 - cam, 106 + bob
    d.ellipse((px - 64, py - 64, px + 64, py + 64), fill=(170, 142, 204))
    for k, (dy, hh) in enumerate(((-34, 9), (-8, 12), (22, 8), (40, 6))):
        half = math.sqrt(max(0.0, 64 ** 2 - (dy + hh / 2) ** 2))
        d.rectangle((px - half, py + dy, px + half, py + dy + hh), fill=(148, 118, 188) if k % 2 else (192, 166, 222))
    d.rectangle((px + 8, py - 78, px + 24, py - 64), fill=(214, 200, 236))
    d.polygon([(px + 5, py - 78), (px + 16, py - 88), (px + 27, py - 78)], fill=(132, 104, 176))
    d.rectangle((px - 20, py - 70, px - 8, py - 65), fill=(206, 230, 244))
    # Лучи: три ряда штрихов бегут от Солнца, фронт ведёт камеру.
    edge = 726.0
    lead = LW * 0.47
    front = cam + lead + (edge - _cam_ends()[1] - lead) * ease_io(ts / ARRIVE)
    for row, yy in enumerate((90, 96, 102)):
        for j in range(60):
            wx = 104 + ((ts * 230 + j * 11 + row * 4) % 640)
            if wx < min(front, edge):
                x = wx - cam
                d.line((x, yy + bob, x + 5, yy + bob), fill=(255, 250, 220))
    if ts < ARRIVE:
        hx = min(front, edge) - cam
        d.rectangle((hx - 3, 92 + bob, hx + 3, 100 + bob), fill=(255, 255, 255))
        d.rectangle((hx - 9, 94 + bob, hx - 4, 98 + bob), fill=(255, 236, 170))
    else:
        u = ts - ARRIVE
        warm = clamp(u / 1.2)
        r = 64 + 70 * clamp(u / 0.8)
        if u < 0.8:
            c = int(255 * (1 - u / 0.8))
            d.ellipse((px - r, py - r, px + r, py + r), outline=(c, int(c * 0.86), int(c * 0.5)))
        d.arc((px - 66, py - 66, px + 66, py + 66), 150, 300, fill=(255, int(170 + 50 * warm), 110), width=2)
        d.rectangle((px - 22, py - 72, px - 6, py - 63), fill=(255, 250, 220))
    return img


def space_frame(t, seconds, word="ИЗЛУЧЕНИЕ", void=("ПУСТОТА", "ни воздуха, ни проводов")):
    acc = np.zeros((LH, LW, 3))
    for s in range(SUB):
        acc += np.asarray(_space_low(t + s / (SUB * FPS)), dtype=float)
    img = Image.fromarray((acc / SUB).astype(np.uint8)).resize((W, H), Image.NEAREST).convert("RGBA")
    d = ImageDraw.Draw(img)
    cam = _cam(t)
    lx = (LW / 2 + (250 - cam) * 0.5) * PX
    if -500 < lx < W + 500:
        a = int(255 * clamp(1.4 - abs(lx - W / 2) / (W * 0.5)) * (1 - clamp((t - ARRIVE + 0.9) / 0.6)))
        ly = H * (0.30 if PORTRAIT else 0.24)
        outlined(d, (lx, ly), void[0], 80 if PORTRAIT else 64, WHITE, 7, alpha=a)
        outlined(d, (lx, ly + (72 if PORTRAIT else 58)), void[1], 38 if PORTRAIT else 30, YELLOW, 5, alpha=a, shadow=3)
    pulse = 1.0 + 0.09 * math.exp(-max(0.0, t - ARRIVE) * 5) * (1 if t >= ARRIVE else 0)
    kinetic(d, W / 2, H * (0.68 if PORTRAIT else 0.84), word, fit(word, 150 if PORTRAIT else 112, W - 80), YELLOW,
            t, 2.9, per=0.13, stroke=10, pulse=pulse)
    return img


def space_events(word="ИЗЛУЧЕНИЕ"):
    scale = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.66, 1318.5, 1568.0]
    ev = [(0.0, "whoosh", 3.4)]
    ev += [(2.9 + i * 0.13, "blip", scale[i % len(scale)]) for i in range(len(word))]
    ev.append((ARRIVE, "ding", 1046.5))
    return ev


# ------------------------------------------------------------------ 3. ИТОГ
def _dashes(d, x0, x1, y, t, color=(255, 250, 220), vertical=False):
    span = abs(x1 - x0)
    for j in range(int(span // 26) + 2):
        p = (t * 170 + j * 26) % max(1.0, span)
        if vertical:
            d.rectangle((y - 4, x0 - p - 14, y + 4, x0 - p), fill=color)
        else:
            d.rectangle((x0 + p, y - 4, x0 + p + 14, y + 4), fill=color)


def summary_frame(t, seconds, bg=None, rows=(), head="ЗАПОМНИ"):
    k = 1.0 + 0.07 * t / max(seconds, 0.1)
    base = bg.resize((int(W * k), int(H * k)), Image.BILINEAR)
    ox, oy = int((base.width - W) * (0.5 + 0.2 * math.sin(t * 0.25))), (base.height - H) // 2
    img = base.crop((ox, oy, ox + W, oy + H)).convert("RGBA")
    d = ImageDraw.Draw(img)
    u = (t - 0.1) / 0.3
    if u > 0:
        s = ease_back(u)
        f = font(44 * s)
        hy = H * (0.25 if PORTRAIT else 0.103)
        box = d.textbbox((W / 2, hy), head, font=f, anchor="mm")
        d.rounded_rectangle((box[0] - 28, box[1] - 14, box[2] + 28, box[3] + 14), radius=16, fill=YELLOW + (255,),
                            outline=INK + (255,), width=6)
        d.text((W / 2, hy), head, font=f, fill=INK + (255,), anchor="mm")
    if len(rows) > 3:       # четыре строки стоят плотнее: раньше четвёртая в кадр не попадала (E11)
        ys = [H * k for k in ((0.33, 0.45, 0.57, 0.69) if PORTRAIT else (0.27, 0.45, 0.63, 0.81))]
    else:
        ys = [H * k for k in ((0.36, 0.50, 0.64) if PORTRAIT else (0.303, 0.572, 0.82))]
    icon_x, text_x = (120, 236) if PORTRAIT else (170, 330)
    for (t0, kind, text, sub, sub_t, color), y in zip(rows, ys):
        u = (t - t0) / 0.5
        if u <= 0:
            continue
        shift = (1 - ease_back(u, 1.3)) * (W + 200)
        ta = int(255 * clamp(u * 2))
        a = 255
        ix = icon_x + shift
        if kind == "sun":
            d.ellipse((ix - 46, y - 46, ix + 46, y + 46), fill=(255, 205, 96, a), outline=INK + (a,), width=5)
            d.ellipse((ix - 24, y - 24, ix + 24, y + 24), fill=(255, 244, 200, a))
            _dashes(d, ix + 58, ix + 150, y, t)
        elif kind == "dark":
            heat = clamp((t - t0 - 0.5) / 1.6)
            glow = 0.5 + 0.5 * math.sin(t * 6)
            col = (int(60 + 58 * heat), int(58 - 6 * heat), int(72 - 24 * heat))
            edge = (int(27 + 228 * heat * (0.6 + 0.4 * glow)), int(35 + 110 * heat), int(48 + 10 * heat))
            _dashes(d, ix - 130, ix - 46, y, t)
            d.rectangle((ix - 42, y - 42, ix + 42, y + 42), fill=col + (a,), outline=edge + (a,), width=7)
            for j in range(3):          # струйки тепла над камнем
                up = (t * 34 + j * 17) % 50
                wx = ix - 24 + j * 24 + 5 * math.sin(t * 5 + j)
                if heat * (1 - up / 50) > 0.35:
                    d.rectangle((wx - 3, y - 54 - up, wx + 3, y - 46 - up), fill=(255, 150, 70, 255))
        elif kind in FLAME:
            _flame(d, ix, y - 4, FLAME[kind], t)
        elif kind == "ice":
            d.rectangle((ix - 40, y - 40, ix + 40, y + 40), fill=(191, 230, 245, 255), outline=INK + (255,), width=6)
            d.line((ix - 24, y - 10, ix - 6, y - 28), fill=WHITE + (255,), width=8)
        elif kind == "drop":
            bob = 4 * math.sin(t * 3)
            d.polygon([(ix, y - 44 + bob), (ix - 30, y + 6 + bob), (ix + 30, y + 6 + bob)], fill=(112, 172, 255, 255))
            d.ellipse((ix - 32, y - 20 + bob, ix + 32, y + 40 + bob), fill=(112, 172, 255, 255), outline=INK + (255,), width=6)
        elif kind == "cloud":
            for k, (dx, dy, r) in enumerate(((-26, 8, 22), (0, -10, 28), (28, 8, 22))):
                ox = 6 * math.sin(t * 1.6 + k * 2.1)
                d.ellipse((ix + dx - r + ox, y + dy - r, ix + dx + r + ox, y + dy + r), fill=(236, 240, 250, 255),
                          outline=INK + (255,), width=5)
        elif kind in ("magnet", "attract", "repel"):
            _magnets(d, ix, y, kind, t - t0)
        elif kind == "spin":            # круговая стрелка: что-то крутится
            a0 = (t - t0) * 220
            d.arc((ix - 40, y - 40, ix + 40, y + 40), a0, a0 + 290, fill=INK + (255,), width=14)
            d.arc((ix - 40, y - 40, ix + 40, y + 40), a0, a0 + 290, fill=YELLOW + (255,), width=8)
            r, ang = 40, math.radians(a0 + 290)
            hx, hy = ix + r * math.cos(ang), y + r * math.sin(ang)
            tx, ty = -math.sin(ang), math.cos(ang)       # касательная по ходу дуги
            nx, ny = math.cos(ang), math.sin(ang)
            d.polygon([(hx + tx * 20, hy + ty * 20), (hx + nx * 14, hy + ny * 14), (hx - nx * 14, hy - ny * 14)],
                      fill=YELLOW + (255,), outline=INK + (255,))
        elif kind == "bolt":            # молния: ток
            k = 1.0 + 0.08 * math.sin((t - t0) * 8)
            pts = [(-10, -46), (20, -46), (4, -8), (24, -8), (-14, 46), (-2, 6), (-20, 6)]
            d.polygon([(ix + px * k, y + py * k) for px, py in pts], fill=YELLOW + (255,), outline=INK + (255,), width=5)
        elif kind == "bulb":            # горящая лампа: «это можно проверить»
            pulse = 1.0 + 0.06 * math.sin((t - t0) * 6)
            r = 38 * pulse
            d.rectangle((ix - 16, y + 26, ix + 16, y + 46), fill=(120, 130, 146, 255), outline=INK + (255,), width=5)
            d.ellipse((ix - r, y - 6 - r, ix + r, y - 6 + r), fill=(142, 224, 122, 255), outline=INK + (255,), width=6)
            d.ellipse((ix - 20, y - 30, ix - 4, y - 14), fill=(226, 250, 216, 255))
        elif kind == "bits":            # единица и ноль: правда и ложь
            for dx, digit, fill in ((-32, "1", (142, 224, 122)), (32, "0", (255, 138, 122))):
                d.rounded_rectangle((ix + dx - 28, y - 42, ix + dx + 28, y + 42), radius=10, fill=INK + (255,),
                                    outline=fill + (255,), width=5)
                d.text((ix + dx, y), digit, font=font(62), fill=fill + (255,), anchor="mm")
        elif kind.startswith("badge:"):  # слово на жёлтой плашке: «И», «ИЛИ», «НЕ», «ЕСЛИ»…
            word = kind.split(":", 1)[1]
            size = fit(word, 54, 150)
            box = d.textbbox((ix, y), word, font=font(size), anchor="mm")
            half = max(46, (box[2] - box[0]) // 2 + 18)
            d.rounded_rectangle((ix - half, y - 40, ix + half, y + 40), radius=14, fill=YELLOW + (255,),
                                outline=INK + (255,), width=6)
            d.text((ix, y), word, font=font(size), fill=INK + (255,), anchor="mm")
        elif kind == "ask":             # вопросительный знак: не высказывание
            d.ellipse((ix - 44, y - 44, ix + 44, y + 44), fill=(201, 205, 214, 255), outline=INK + (255,), width=6)
            d.text((ix, y), "?", font=font(66), fill=INK + (255,), anchor="mm")
        else:   # mirror
            _dashes(d, ix - 130, ix - 20, y, t)
            _dashes(d, y - 44, y - 96, ix, t, vertical=True)
            d.rectangle((ix - 40, y - 40, ix + 40, y + 40), fill=(222, 236, 246, a), outline=INK + (a,), width=6)
            d.line((ix - 30, y + 30, ix + 30, y - 30), fill=WHITE + (a,), width=10)
        outlined(d, (text_x + shift, y - (16 if sub else 0)), text, fit(text, 56, W - text_x - 40), color, 8,
                 anchor="lm", alpha=ta)
        if sub and t > sub_t:
            su = clamp((t - sub_t) / 0.35)
            outlined(d, (text_x + 2 + shift, y + 38 + (1 - su) * 12), sub, 32, YELLOW, 5, anchor="lm", alpha=int(255 * su), shadow=3)
    return img


MAG_RED, MAG_BLUE = (242, 116, 100), (80, 158, 224)


def _bar(d, cx, y, w, h, flip=False):
    """Полосовой магнит: красный (северный) полюс слева, синий справа; flip — наоборот."""
    left, right = (MAG_BLUE, MAG_RED) if flip else (MAG_RED, MAG_BLUE)
    d.rectangle((cx - w / 2, y - h / 2, cx, y + h / 2), fill=left + (255,), outline=INK + (255,), width=5)
    d.rectangle((cx, y - h / 2, cx + w / 2, y + h / 2), fill=right + (255,), outline=INK + (255,), width=5)


def _arrow(d, x0, x1, y, color=YELLOW):
    """Короткая стрелка по горизонтали: остриё у x1."""
    s = 1 if x1 > x0 else -1
    d.line((x0, y, x1 - 10 * s, y), fill=INK + (255,), width=12)
    d.line((x0, y, x1 - 10 * s, y), fill=color + (255,), width=6)
    d.polygon([(x1, y), (x1 - 18 * s, y - 13), (x1 - 18 * s, y + 13)], fill=color + (255,), outline=INK + (255,))


def _magnets(d, ix, y, kind, t):
    """Значки «Запомни»: магнит; разные полюса сходятся; одинаковые расходятся."""
    if kind == "magnet":
        _bar(d, ix, y + 2 * math.sin(t * 3), 96, 36)
        return
    k = 0.5 + 0.5 * math.sin(t * 4)
    gap = (8 + 14 * k) if kind == "attract" else (16 + 16 * k)
    w = 58
    _bar(d, ix - gap / 2 - w / 2, y - 8, w, 26)
    _bar(d, ix + gap / 2 + w / 2, y - 8, w, 26, flip=kind == "repel")
    if kind == "attract":
        _arrow(d, ix - gap / 2 - w - 18, ix - gap / 2 - w + 22, y + 30)
        _arrow(d, ix + gap / 2 + w + 18, ix + gap / 2 + w - 22, y + 30)
    else:
        _arrow(d, ix - gap / 2 - w + 10, ix - gap / 2 - w - 30, y + 30)
        _arrow(d, ix + gap / 2 + w - 10, ix + gap / 2 + w + 30, y + 30)


# ------------------------------------------------------------------ 4. ГОНКА: растущие полоски
FLAME = {"red": (255, 104, 80), "green": (116, 222, 126), "blue": (112, 172, 255)}


def _flame(d, x, y, color, t, s=1.0):
    """Пиксельный язычок пламени: ступеньки сужаются кверху и дрожат."""
    flick = 3 * math.sin(t * 9 + x * 0.05)
    light = tuple(min(255, c + 70) for c in color)
    for w, h, dy in ((52, 22, 20), (42, 20, 0), (28, 20, -20), (14, 16, -38 + flick)):
        d.rectangle((x - w * s / 2, y + (dy - h / 2) * s, x + w * s / 2, y + (dy + h / 2) * s), fill=INK + (255,))
        d.rectangle((x - w * s / 2 + 5, y + (dy - h / 2) * s + 5, x + w * s / 2 - 5, y + (dy + h / 2) * s - 3),
                    fill=color + (255,))
    d.rectangle((x - 9 * s, y + 4 * s, x + 9 * s, y + 24 * s), fill=light + (255,))


def bars_frame(t, seconds, title="", rows=(), unit="с", champion="ЧЕМПИОН!", notes=()):
    """Полоски растут с одной скоростью, как горело топливо: короткая останавливается раньше.
    notes — [(секунда, строка)]: подпись под полосками сменяется по словам рассказа. Без неё готовая таблица
    стоит в кадре без движения до конца реплики."""
    img = Image.new("RGB", (LW, LH))
    d = ImageDraw.Draw(img)
    for y in range(LH):
        k = y / LH
        d.line((0, y, LW, y), fill=(int(14 + 14 * k), int(12 + 8 * k), int(30 + 22 * k)))
    for sx, sy, layer in _STARS:
        par = (0.12, 0.3, 0.55)[int(layer * 3)]
        x = (sx * 420 - t * 14 * par * 6) % 420 - 50
        c = int(70 + 90 * par / 0.55)
        d.point((x, (sy * LH + t * 3 * par) % LH), fill=(c, c, min(255, c + 30)))
    img = img.resize((W, H), Image.NEAREST).convert("RGBA")
    d = ImageDraw.Draw(img)
    words(d, W / 2, H * (0.22 if PORTRAIT else 0.15), title, fit(title, 76 if PORTRAIT else 64, W - 100), WHITE, t, 0.1)
    vmax = max(v for _, v, _ in rows)
    grow = vmax * ease_io((t - 0.7) / 2.6)
    x0 = 110 if PORTRAIT else 360
    full = W - x0 - (230 if PORTRAIT else 240)
    ys = [H * k for k in ((0.40, 0.54, 0.68) if PORTRAIT else (0.40, 0.58, 0.76))]
    for (label, value, color_name), y in zip(rows, ys):
        color = FLAME[color_name]
        shown = min(value, grow)
        done = grow >= value
        w = full * shown / vmax
        if PORTRAIT:
            outlined(d, (x0, y - 62), label, 44, WHITE, 6, anchor="lm", shadow=3)
        else:
            outlined(d, (x0 - 90, y), label, fit(label, 44, x0 - 130), WHITE, 6, anchor="rm", shadow=3)
            _flame(d, x0 - 46, y - 4, color, t, 0.8)
        d.rectangle((x0, y - 30, x0 + max(8, w), y + 30), fill=color + (255,), outline=INK + (255,), width=6)
        pop = 1.0 + (0.22 * math.exp(-max(0.0, grow - value) * 0.5) if done and value < vmax else 0.0)
        outlined(d, (x0 + max(8, w) + 24, y), f"{int(round(shown))} {unit}", 54 * pop, YELLOW if done else WHITE, 7,
                 anchor="lm")
        if done and value == vmax and champion:
            u = (t - 3.5) / 0.3
            if u > 0:
                f = font(40 * ease_back(u))
                cx, cy = x0 + w * 0.5, y + (78 if PORTRAIT else 70)
                box = d.textbbox((cx, cy), champion, font=f, anchor="mm")
                d.rounded_rectangle((box[0] - 22, box[1] - 10, box[2] + 22, box[3] + 10), radius=14, fill=YELLOW + (255,),
                                    outline=INK + (255,), width=6)
                d.text((cx, cy), champion, font=f, fill=INK + (255,), anchor="mm")
    line = None
    for when, text in notes:
        if t >= when:
            line = (when, text)
    if line:
        u = (t - line[0]) / 0.3
        size = fit(line[1], 56 if PORTRAIT else 46, W - 120)
        outlined(d, (W / 2, H * (0.80 if PORTRAIT else 0.94) + (1 - clamp(u)) * 18), line[1], size * ease_back(u),
                 YELLOW, 7, alpha=int(255 * clamp(u * 2.2)))
    return img


def bars_events(rows):
    vmax = max(v for _, v, _ in rows)
    ev = [(0.1, "pop", 0), (0.7, "whoosh", 2.6)]
    # ease_io: полоска доходит до доли q в момент, близкий к 0,7 + 2,6·q — этого хватает для щелчка.
    ev += [(0.7 + 2.6 * (0.5 + (v / vmax - 0.5) * 0.8), "blip", 660.0 + 220 * i) for i, (_, v, _) in enumerate(rows) if v < vmax]
    ev += [(3.3, "ding", 1046.5), (3.5, "pop", 0)]
    return ev


# ------------------------------------------------------------------ 5. ТРИ СОСТОЯНИЯ: частицы
def _tri(u):
    """Пила 0…1…0: частица летит от стенки к стенке."""
    u = u % 2.0
    return u if u < 1.0 else 2.0 - u


def states_frame(t, seconds, title="", panels=()):
    """Три окна с частицами: строем (твёрдое), толпой (жидкость), врассыпную (газ).
    panels: [(вид, подпись, доля времени, когда подпись выпрыгивает)]."""
    img = Image.new("RGB", (W, H), (16, 13, 34)).convert("RGBA")
    d = ImageDraw.Draw(img)
    words(d, W / 2, H * (0.20 if PORTRAIT else 0.13), title, fit(title, 76 if PORTRAIT else 62, W - 100), WHITE, t, 0.1)
    n = len(panels)
    for i, (kind, label, when) in enumerate(panels):
        if PORTRAIT:
            bw, bh = W * 0.56, H * 0.15
            cx, cy = W * 0.36, H * (0.33 + 0.205 * i)
        else:
            bw, bh = W * 0.24, H * 0.42
            cx, cy = W * (0.5 + (i - (n - 1) / 2) * 0.31), H * 0.50
        x0, y0, x1, y1 = cx - bw / 2, cy - bh / 2, cx + bw / 2, cy + bh / 2
        active = t >= when * seconds
        d.rectangle((x0 - 8, y0 - 8, x1 + 8, y1 + 8), fill=(30, 26, 56, 255), outline=(YELLOW if active else (90, 90, 120)) + (255,), width=8)
        color = {"solid": (191, 230, 245), "liquid": (112, 172, 255), "gas": (236, 240, 250)}[kind]
        cols, rows_n, r = 6, 4, max(9, int(min(bw, bh) * 0.045))
        for k in range(cols * rows_n):
            gx, gy = k % cols, k // cols
            ph = k * 1.713
            if kind == "solid":          # узлы решётки дрожат на месте
                px_ = x0 + bw * (gx + 0.5) / cols + 3 * math.sin(t * 17 + ph)
                py_ = y0 + bh * 0.30 + bh * 0.62 * (gy + 0.5) / rows_n + 3 * math.cos(t * 15 + ph * 1.3)
            elif kind == "liquid":       # толпятся внизу и перетекают друг мимо друга
                px_ = x0 + r + (bw - 2 * r) * _tri(gx / cols + 0.11 * math.sin(ph) + t * (0.07 + 0.05 * math.sin(ph * 2.2)))
                py_ = y1 - r - bh * 0.42 * (gy + 0.5) / rows_n + 5 * math.sin(t * 2.4 + ph)
            else:                        # летают по всему окну и отскакивают от стенок
                px_ = x0 + r + (bw - 2 * r) * _tri(0.37 * ph + t * (0.55 + 0.35 * math.sin(ph * 3.1)))
                py_ = y0 + r + (bh - 2 * r) * _tri(0.61 * ph + t * (0.45 + 0.3 * math.cos(ph * 2.3)))
            d.ellipse((px_ - r, py_ - r, px_ + r, py_ + r), fill=color + (255,), outline=INK + (255,), width=3)
        u = (t - when * seconds) / 0.3
        if u > 0:
            if PORTRAIT:
                for j, part in enumerate(label.split("|")):
                    outlined(d, (x1 + 34, cy - 26 + j * 58), part, fit(part, 46, W - x1 - 60) * ease_back(u), WHITE if j else YELLOW, 6,
                             anchor="lm", alpha=int(255 * clamp(u * 2)))
            else:
                for j, part in enumerate(label.split("|")):
                    outlined(d, (cx, y1 + 52 + j * 50), part, fit(part, 42, bw + 60) * ease_back(u), WHITE if j else YELLOW, 6,
                             alpha=int(255 * clamp(u * 2)))
    return img


def render(kind, out_dir, seconds, **params):
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    for old in out_dir.glob("*.png"):
        old.unlink()
    n = int(round(seconds * FPS))
    if kind == "title":
        events = title_events(params["big"])
    elif kind == "space":
        events = space_events()
    elif kind == "bars":
        events = bars_events(params["rows"]) + [(when, "pop", 0) for when, _ in params.get("notes", ())]
    elif kind == "states":
        events = [(0.1, "pop", 0)] + [(when * seconds, "blip", 587.33 + 196 * i) for i, (_, _, when) in enumerate(params["panels"])]
    else:
        events = [(0.1, "pop", 0)] + [(row[0], "pop", 0) for row in params["rows"]] + [(params["rows"][-1][0] + 0.5, "ding", 784.0)]
        params = dict(params)
        params["bg"] = ImageEnhance.Brightness(params["bg"].convert("RGB").resize((W, H)).filter(
            ImageFilter.GaussianBlur(9))).enhance(0.42)
    draw = FRAMES[kind]
    for i in range(n):
        draw(i / FPS, seconds, **params).save(out_dir / f"{i:04d}.png", compress_level=1)
    sfx(out_dir / "sfx.wav", seconds, events)
    return n


FRAMES = {"title": title_frame, "space": space_frame, "summary": summary_frame, "bars": bars_frame, "states": states_frame}
