"""Доска улик ролика «Кто стучит из-под земли?»: семь фотографий, красная нитка и версии Кира (docs/video_rust_story.md).

Точки, где висят снимки, — то же созвездие, что игра рисует на небе после сказок звёзд: с каждым письмом нитка
становится длиннее, на пятом у неё появляются ушки, на седьмом она замыкается в кошачью мордочку.
"""
import functools
import math

import numpy as np
from PIL import Image, ImageDraw

import rust_story_pixel as P

CENTER, STEP = (300, 163), (18.75, 13.1)
STARS = [(-8, 4), (-8, -9), (-3, -5), (3, -5), (8, -9), (8, 4), (0, 9)]
PINS = [(CENTER[0] + x * STEP[0], CENTER[1] + y * STEP[1]) for x, y in STARS]
PLACES = ["СНЕГ", "ГРИБНОЙ ЛЕС", "ГОРОД", "ГОРЫ", "АДСКИЙ КРАЙ", "ЁЛОЧНЫЙ ЛЕС", "КОСТЯНОЙ КРАЙ"]
SHOTS = [("letters", 300), ("letters", 1010), ("letters", 1700), ("letters", 2410), ("letters", 3525), ("letters", 4275), ("letters", 5110)]
CLUES = ["СТУЧИТ|ИЗ-ПОД СНЕГА", "ПОВТОРЯЕТ|СЛОВА", "ДОМА У НЕГО|ПОКА НЕТ", "ПЛАНЕТА|ДЫШИТ", "ВНУТРИ КТО-ТО|ЖИВОЙ",
         "СПИТ|КОТЁНОК", "ТЁПЛЫЙ БОК.|МУРЛЫЧЕТ"]
TONES = [(150, 220, 255), (214, 150, 250), (255, 214, 120), (170, 200, 255), (255, 130, 100), (130, 215, 140), (240, 220, 180)]
TILT = [-3.2, 2.4, -2.0, 2.6, -2.6, 3.0, -1.6]
THREAD, SHADE = (222, 48, 66), (96, 50, 40)
VERSIONS = ["САНТЕХНИК", "СНЕЖНЫЙ КРОТ", "ПОПУГАЙ", "КУРЬЕР", "МЫ НА КОМ-ТО|СТОИМ!"]


@functools.lru_cache(maxsize=1)
def cork():
    """Пробка в деревянной раме, в точках игры."""
    rng = np.random.default_rng(7)
    dots = np.zeros((P.H, P.W, 3), np.float32) + (172, 122, 80)
    dots += rng.normal(0, 7, (P.H, P.W, 1))
    for tone, count in (((-34, -30, -24), 2600), ((26, 22, 16), 2200)):
        ys, xs = rng.integers(0, P.H, count), rng.integers(0, P.W, count)
        dots[ys, xs] += tone
        dots[ys, np.minimum(xs + 1, P.W - 1)] += tone
    ys, xs = np.mgrid[0:P.H, 0:P.W]
    lamp = 1.08 - 0.5 * np.clip(np.hypot((xs - 300) / 420, (ys - 150) / 260) - 0.35, 0, 1)
    art = Image.fromarray((dots * lamp[:, :, None]).clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")
    pen = ImageDraw.Draw(art)
    for k, tone in enumerate([(70, 44, 36), (104, 68, 50), (122, 82, 60), (122, 82, 60), (104, 68, 50), (62, 40, 34)]):
        pen.rectangle([k, k, P.W - 1 - k, P.H - 1 - k], outline=tone)
    return art


@functools.lru_cache(maxsize=8)
def photo(n):
    """Снимок края с подписью; рисуется в точках экрана, чтобы картинка была мельче бумаги."""
    unit = P.UNIT
    paper = Image.new("RGBA", (82, 64), (246, 240, 224, 255))
    pen = ImageDraw.Draw(paper)
    pen.rectangle([0, 0, 81, 63], outline=(206, 194, 170))
    label = P.write(PLACES[n], (70, 56, 60))
    P.over(paper, label, (82 - label.width) // 2, 53)
    big = paper.resize((82 * unit, 64 * unit), Image.NEAREST)
    take, frame = SHOTS[n]
    view = P.picture(P.snap(take, frame), (222, 84, 74 * unit, 45 * unit))
    big.paste(view, (4 * unit, 4 * unit))
    return big


@functools.lru_cache(maxsize=8)
def pinned(n):
    """Снимок, приколотый под своим углом, вместе с тенью: (рисунок, где в нём булавка)."""
    card = photo(n)
    space = Image.new("RGBA", (card.width * 2, card.height * 2 + 40), (0, 0, 0, 0))
    pin = (card.width, 40)
    space.paste(card, (pin[0] - card.width // 2, pin[1] - 5 * P.UNIT))
    space = space.rotate(TILT[n], Image.BICUBIC, center=pin)
    shadow = Image.new("RGBA", space.size, (0, 0, 0, 0))
    shadow.paste(Image.new("RGBA", space.size, (40, 20, 16, 110)), (6, 8), space.getchannel("A").point(lambda v: v * 110 // 255))
    shadow.alpha_composite(space)
    return shadow, pin


def paper_strip(rows, tone, title):
    """Листок из блокнота: заголовок и строки (текст, зачёркнут)."""
    height = 18 + sum(11 * (text.count("|") + 1) + 3 for text, _off in rows)
    art = Image.new("RGBA", (104, max(30, height)), (250, 244, 226, 255))
    pen = ImageDraw.Draw(art)
    pen.rectangle([0, 0, 103, 12], fill=(*tone, 255))
    pen.rectangle([0, 0, 103, art.height - 1], outline=(196, 182, 156))
    P.over(art, P.write(title, P.INK), 5, 3)
    y = 17
    for text, off in rows:
        for line in text.split("|"):
            P.over(art, P.write(line, (150, 134, 122) if off else (64, 48, 56)), 5, y)
            if off:
                pen.line([(4, y + 4), (6 + len(line) * 6, y + 3)], fill=THREAD, width=1)
            y += 11
        y += 3
    return art


@functools.lru_cache(maxsize=1)
def paw():
    """Лапа под вопросом."""
    art = Image.new("RGBA", (56, 50), (0, 0, 0, 0))
    pen = ImageDraw.Draw(art)
    tone = (118, 74, 52, 255)
    pen.ellipse([13, 22, 43, 48], fill=tone)
    for x, y in ((2, 14), (13, 2), (31, 2), (42, 14)):
        pen.ellipse([x, y, x + 12, y + 16], fill=tone)
    return art


def along(points, length):
    """Точка ломаной на расстоянии length (в отрезках) от начала и пройденные вершины."""
    n = min(int(length), len(points) - 2)
    k = min(1.0, length - n)
    (x0, y0), (x1, y1) = points[n], points[n + 1]
    return points[:n + 1] + [(P.between(x0, x1, k), P.between(y0, y1, k))]


def thread(art, length, glow=0.0):
    """Нитка по булавкам: тень, сама нитка и блик. length — сколько отрезков уже протянуто."""
    if length <= 0:
        return None
    road = along(PINS + PINS[:1], min(length, 7))
    pen = ImageDraw.Draw(art)
    pen.line([(x + 2, y + 3) for x, y in road], fill=(70, 34, 30, 255), width=2)
    pen.line(road, fill=tuple(int(P.between(a, b, glow)) for a, b in zip(THREAD, (255, 210, 120))) + (255,), width=3 if glow > 0.3 else 2)
    return road[-1]


def yarn(art, x, y, turn):
    """Клубок: катится и крутится."""
    pen = ImageDraw.Draw(art)
    pen.ellipse([x - 8, y + 5, x + 10, y + 10], fill=(70, 34, 30, 120))
    pen.ellipse([x - 8, y - 8, x + 8, y + 8], fill=(206, 40, 58, 255), outline=(130, 22, 40, 255))
    for k in range(3):
        a = turn * 57 + k * 60
        pen.arc([x - 6 + k, y - 6, x + 6 - k, y + 6], a, a + 110, fill=(255, 128, 128, 255) if k % 2 else (150, 26, 46, 255))


def face(art, k, t):
    """Нитка узнана: спящие глаза, нос и усы проступают на доске."""
    if k <= 0:
        return
    pen = ImageDraw.Draw(art)
    tone = (255, 226, 150, int(255 * P.clip(k * 1.6)))
    x, y = CENTER
    y += 6
    reach = P.out(k)
    for side in (-1, 1):
        pen.arc([x + side * 62 - 24, y - 12, x + side * 62 + 24, y + 16], 20, 20 + 140 * reach, fill=tone, width=4)
        for row in (-1, 0, 1):
            x0 = x + side * 44
            pen.line([(x0, y + 46 + row * 9), (x0 + side * 58 * reach, y + 42 + row * 16 + math.sin(t / 30) * 2)], fill=tone, width=2)
    pen.polygon([(x - 9, y + 32), (x + 9, y + 32), (x, y + 41)], fill=(255, 150, 170, tone[3]))
    pen.arc([x - 16, y + 34, x, y + 50], 20, 170, fill=tone, width=3)
    pen.arc([x, y + 34, x + 16, y + 50], 10, 160, fill=tone, width=3)


def since(t, at, frames=14):
    """0…1 с кадра at; None — ещё не началось."""
    return 0.0 if at is None else P.clip((t - at) / frames)


def board(t, log, strips=True):
    """Кадр доски 1920×1080. log: photos — кадр каждого снимка, thread — [(кадр начала, конца)] отрезков,
    versions — кадры версий, clues — кадры улик, face — кадр мордочки (или None). strips — висят ли листки по бокам."""
    base = cork().copy()
    found = since(t, log.get("face"), 50)
    question = 1 - found
    if question > 0.02:
        layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
        P.over(layer, paw(), 272, 168)
        P.over(layer, P.write("КТО СТУЧИТ?", (92, 54, 44), 2), 235, 226)
        if question < 1:
            layer.putalpha(layer.getchannel("A").point(lambda v: int(v * question)))
        base.alpha_composite(layer)
    page = base.convert("RGB").resize((P.W * P.UNIT, P.H * P.UNIT), Image.NEAREST)
    # Снимки: прилетают и прикалываются.
    for n, at in enumerate(log["photos"]):
        if t < at:
            continue
        k = P.clip((t - at) / 11)
        art, pin = pinned(n)
        size = 1 + 0.7 * (1 - P.out(k))
        if size > 1.01:
            art = art.resize((round(art.width * size), round(art.height * size)), Image.BILINEAR)
        mask = art.getchannel("A")
        fade = P.clip(k * 2) * (1 - 0.72 * found)
        if fade < 0.99:
            mask = mask.point(lambda v: int(v * fade))
        page.paste(art.convert("RGB"), (round(PINS[n][0] * 3 - pin[0] * size), round(PINS[n][1] * 3 - pin[1] * size - 60 * (1 - P.out(k)))), mask)
    # Нитка, булавки и клубок.
    layer = Image.new("RGBA", (P.W, P.H), (0, 0, 0, 0))
    length, turn = 0.0, 0.0
    for start, stop in log["thread"]:
        length += P.ease((t - start) / max(1, stop - start)) if t > start else 0
    end = thread(layer, length, found)
    pen = ImageDraw.Draw(layer)
    for n, at in enumerate(log["photos"]):
        if t >= at + 6:
            x, y = PINS[n]
            pen.ellipse([x - 3, y - 3, x + 3, y + 3], fill=(*TONES[n], 255), outline=(60, 40, 44, 255))
            pen.point([(x - 1, y - 1)], fill=(255, 255, 255, 255))
    face(layer, found, t)
    if log["photos"] and t >= log["photos"][0] and length < 6.999:
        x, y = end or PINS[0]
        yarn(layer, x + 9, y + 8, length * 3)
    page.paste(layer.convert("RGB").resize(page.size, Image.NEAREST), (0, 0), layer.getchannel("A").resize(page.size, Image.NEAREST))
    if not strips:
        return page
    # Листки: версии Кира слева, улики справа.
    stage = P.Stage(page)
    said = [k for k, at in enumerate(log["versions"]) if t >= at]
    if said and found < 0.98:
        rows = [(f"{k + 1} {VERSIONS[k]}", k != said[-1]) for k in said]
        art = paper_strip(rows, P.YEL, "ВЕРСИИ КИРА")
        fresh = P.back((t - log["versions"][said[-1]]) / 12)
        stage.put(art, 57, 150 - 4 * (1 - fresh), 1, -1.5, 1 - found, anchor=(0.5, 0.5))
    seen = [k for k, at in enumerate(log["clues"]) if t >= at]
    if seen and found < 0.98:
        art = paper_strip([(CLUES[k], False) for k in seen[-5:]], P.TEAL, "УЛИКИ")
        fresh = P.back((t - log["clues"][seen[-1]]) / 12)
        stage.put(art, 566, 14 - 4 * (1 - fresh), 1, 1.2, 1 - found, anchor=(0.5, 0.0))
    return page
