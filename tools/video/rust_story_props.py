"""Вставки ролика «Кто стучит из-под земли?»: титры, карточки «Как пройти», штампы версий, слова-удары (docs/video_rust_story.md).

Каждая вставка — функция (stage, film, now, e): stage — холст, film — режиссёр кадра (rust_story_film.py: где камера, кто
говорит), now — кадр фильма, e — строка монтажного листа (rust_story_cut.py): вид, кадр начала, длина и подробности.
Всё рисуется в точках игры её же шрифтом; крупность 4/3 — это ровно четыре точки экрана на точку рисунка. Холст полного
ролика — 640×360 точек, вертикального — 360×640: где края важны, вставка спрашивает film.w и film.cut.window.
"""
import functools
import math

import numpy as np
from PIL import Image, ImageDraw

import rust_story_board as B
import rust_story_cut as C
import rust_story_lines as L
import rust_story_pixel as P
import rust_story_webcam as W

BIG = 4 / 3
PAPER, WRIT, STAMP, GREEN = (250, 244, 226), (64, 48, 56), (206, 40, 58), (38, 146, 84)
GREY = (104, 116, 146)
FLOOR = ((490, 0.0), (540, 0.82), (640, 0.82))      # низ вертикального кадра: (высота, темнота)

GLASS = P.drawn(["#.........#...", "##.......##...", "#.#.....#.#...", "#..#####..#...", "#.........#...", "#..o...o..#...", "#....o....#...",
                 ".#.......#....", "..#######.....", "........##....", ".........##...", "..........##..", "...........##."], {"#": P.YEL, "o": P.TEAL})
PAW = P.drawn(["....##.##....", "...#oo#oo#...", ".###oo#oo###.", "#oo#oo#oo#oo#", "#oo##o#o##oo#", ".##opppppo##.", ".#opppppppo#.",
               ".#opppppppo#.", ".#oopppppoo#.", "..#ooooooo#..", "...#######..."], {"#": P.INK, "o": (252, 248, 240), "p": (255, 150, 172)})
CRAB = [P.drawn(["..oo..............oo..", ".o..o............o..o.", ".o..oo..........oo..o.", ".oo.oo..ww..ww..oo.oo.", "..ooo...wk..wk...ooo..",
                 "...oo.oooooooooo.oo...", "....oooooooooooooo....", "...oooooooooooooooo...", "...ooooookkkkoooooo...", "....oooooooooooooo....",
                 *legs], {"o": (236, 104, 56), "w": (255, 255, 255), "k": P.INK})
        for legs in (["..oo.oo.oo.oo.oo.oo...", ".oo..o..oo.oo..o..oo.."], ["...oo.oo.oooo.oo.oo...", "..o..oo...oo...oo..o.."])]
WHITE = P.drawn([".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."], {"#": (255, 255, 255)})


def span(now, e, rise=10, fall=8):
    """Жизнь вставки 0…1…0."""
    return P.life(now, e["at"], e["at"] + e["frames"], rise, fall)


def layer(film):
    """Пустой рисунок во весь холст."""
    return Image.new("RGBA", (film.w, film.h), (0, 0, 0, 0))


# ------------------------------------------------------------------ СВЕТ И ТЕНЬ
@functools.lru_cache(maxsize=20)
def dusk(size, power):
    """Тень по краям кадра: power — двадцатые доли."""
    w, h = size[0] // 6, size[1] // 6
    ys, xs = np.mgrid[0:h, 0:w]
    far = np.hypot((xs - w / 2) / (w / 2), (ys - h / 2) / (h / 2))
    dark = np.clip((far - 0.42) / 0.85, 0, 1) ** 1.4 * 255 * power / 20
    return Image.fromarray(dark.astype(np.uint8)).resize(size, Image.BILINEAR)


def vignette(stage, film, now, e):
    power = round(20 * e["power"] * span(now, e, 40, 30))
    if power:
        left, top, wide, high = (side * stage.unit for side in film.cut.window)
        stage.picture.paste(P.INK, (left, top), dusk((wide, high), power))


def dim(stage, film, now, e):
    stage.shade(e["power"] * span(now, e, 1, 24))


@functools.lru_cache(maxsize=8)
def slope(width, unit, stops):
    """Полоса тени: темнота меняется по высоте от отметки к отметке."""
    dark = np.interp(np.arange(stops[0][0] * unit, stops[-1][0] * unit) / unit, *zip(*stops)) * 255
    return Image.fromarray(dark.astype(np.uint8)[:, None].repeat(width, 1))


def floor(stage, film, now, e):
    """Тень поперёк вертикального кадра: прячет края интерфейса игры и держит на себе кнопки Shorts."""
    stops = e.get("stops", FLOOR)
    stage.picture.paste(P.INK, (0, stops[0][0] * stage.unit), slope(stage.picture.width, stage.unit, stops))


def trail(stage, film, now, e):
    """Клубок катится по самому низу: сколько нитки размотано, столько ролика прошло."""
    x = (now - e["at"]) / e["frames"] * film.w
    line = Image.new("RGBA", (film.w, 12), (0, 0, 0, 0))
    points = [(px, 6 + 2 * math.sin(px / 13)) for px in range(0, int(x) + 4, 4)]
    if len(points) > 1:
        ImageDraw.Draw(line).line(points, fill=(*B.THREAD, 255), width=2)
    stage.put(line, film.w / 2, e["y"] + 4)
    ball = Image.new("RGBA", (30, 30), (0, 0, 0, 0))
    B.yarn(ball, 14, 14, x / 11)
    stage.put(ball, x, e["y"] - 2, BIG)


def flash(stage, film, now, e):
    stage.shade(e["power"] * (1 - (now - e["at"]) / e["frames"]) ** 2, (255, 246, 220))


def glow(stage, film, now, e):
    """Тёплый свет вокруг проступившей мордочки."""
    k = span(now, e, 30, 30)
    x, y = e.get("x", B.CENTER[0]), e.get("y", B.CENTER[1])
    art = layer(film)
    pen = ImageDraw.Draw(art)
    for ring in range(7, 0, -1):
        r = ring * 32
        pen.ellipse([x - r, y - r * 0.8, x + r, y + r * 0.8], fill=(255, 214, 120, 11 * (8 - ring)))
    stage.put(art, film.w / 2, film.h / 2, alpha=0.75 * k * (0.86 + 0.14 * math.sin(now / 9)))


# ------------------------------------------------------------------ ТИТРЫ
def title(stage, film, now, e):
    """Плашка главы: лупа с ушками и печатная машинка."""
    text, t = e["text"], now - e["at"]
    width = len(text) * 12 + 36
    art = P.plate(width, 26, edge=P.YEL)
    P.over(art, GLASS, 8, 7)
    typed = max(0, min(len(text), (t - 8) // 2))
    if typed:
        P.over(art, P.write(text[:typed], P.CREAM, 2), 28, 6)
    if t % 16 < 10 and typed < len(text):
        ImageDraw.Draw(art).rectangle([28 + typed * 12, 6, 36 + typed * 12, 19], fill=(*P.YEL, 255))
    x = e.get("x", 14) - (1 - P.out(span(now, e, 12, 10))) * (width + 30)
    stage.put(art, x, e["y"], anchor=(0, 0.5))


def place(stage, film, now, e):
    """Имя планеты во весь кадр: буквы падают по одной."""
    text, t = e["text"], now - e["at"]
    size, y = 8, e.get("y", 96)
    leave = P.clip((e["at"] + e["frames"] - now) / 12)
    left = film.w / 2 - (len(text) * 6 - 1) * size / 2
    for k, sign in enumerate(text):
        into = P.clip((t - k * 5) / 13)
        if into > 0:
            wave = 3 * math.sin((now - k * 7) / 11) if into >= 1 else 0
            stage.put(P.write(sign, P.YEL, 1, P.INK), left + (k * 6 + 2.5) * size, y + wave - 90 * (1 - P.back(into, 1.3)), size, alpha=leave)
    k = P.clip((t - 34) / 12) * leave
    stage.put(P.write(e["sub"], P.CREAM, 1, P.INK), film.w / 2, y + 45 + 8 * (1 - k), 2, alpha=k)


def region(stage, film, now, e):
    """«Край 3 из 7» и его имя."""
    k = P.out(span(now, e, 12, 10))
    name = P.write(e["text"], B.TONES[e["number"] - 1], 2)
    head = P.write(f"КРАЙ {e['number']} ИЗ 7", P.CREAM)
    art = P.plate(max(name.width, head.width) + 18, 36, edge=B.TONES[e["number"] - 1])
    P.over(art, head, (art.width - head.width) // 2, 5)
    P.over(art, name, (art.width - name.width) // 2, 16)
    y = e.get("y", 26)
    stage.put(art, film.w / 2, y - 60 * (1 - k), BIG, alpha=1 if y < 60 else k)       # у края выезжает, в глубине кадра проступает


# ------------------------------------------------------------------ КАРТОЧКИ
@functools.lru_cache(maxsize=32)
def how_card(text):
    rows = text.split("|")
    art = P.plate(max(map(len, rows)) * 6 + 13, 20 + 10 * len(rows), edge=P.TEAL)
    pen = ImageDraw.Draw(art)
    pen.rectangle([1, 1, art.width - 2, 11], fill=(*P.TEAL, 255))
    P.over(art, P.write("КАК ПРОЙТИ", P.INK), 7, 3)
    for k in range(3):
        pen.rectangle([art.width - 8 - k * 5, 5, art.width - 7 - k * 5, 6], fill=(*P.INK, 255))
    P.over(art, P.write(text, P.CREAM), 7, 16)
    return art


def how(stage, film, now, e):
    """Карточка с подсказкой прохождения."""
    k = P.out(span(now, e, 14, 10))
    art = how_card(e["text"])
    x, y = e.get("x", 10), e.get("y", 115)
    if x < 120:
        stage.put(art, x - (1 - k) * (art.width * BIG + 24), y, BIG, anchor=(0, 0))
    else:
        stage.put(art, x, y + 14 * (1 - k), BIG, alpha=k, anchor=(0, 0))


def notes(stage, film, now, e):
    """Блокнот сыщика: что сказали свидетели."""
    k = P.out(span(now, e, 14, 12))
    rows = [(at, P.fold(text, 17)) for at, text in e["rows"]]
    seen = [(at, text) for at, text in rows if now >= at]
    height = 20 + sum(len(text) * 10 + 5 for _at, text in seen)
    art = Image.new("RGBA", (120, height), (*PAPER, 255))
    pen = ImageDraw.Draw(art)
    pen.rectangle([0, 0, 119, height - 1], outline=(196, 182, 156))
    pen.rectangle([0, 0, 119, 13], fill=(*P.TEAL, 255))
    for x in range(8, 118, 12):
        pen.rectangle([x, 0, x + 2, 2], fill=(*P.INK, 255))
    P.over(art, P.write("ЧТО ИЗВЕСТНО", P.INK), 8, 5)
    y = 19
    for at, text in seen:
        left = max(0, (now - at) * 1.2)
        P.over(art, P.write("✓", GREEN), 5, y)
        for row in text:
            part = row[:int(left)]
            left -= len(row)
            if part:
                P.over(art, P.write(part, WRIT), 14, y)
            y += 10
            if left <= 0:
                break
        y += 5
    fresh = max(at for at, _text in seen)
    stage.put(art, 12 - (1 - k) * 200, e.get("y", 84) + 3 * (1 - P.back((now - fresh) / 12)), BIG, -1.2, anchor=(0, 0))


def poster(stage, film, now, e):
    """Снимок из «Звёздного зёрнышка»: откуда мы знаем Зелёнчика."""
    k = P.back((now - e["at"]) / 14) * P.clip((e["at"] + e["frames"] - now) / 10)
    art = film.keepsake()
    stage.put(art, e.get("x", 548), e.get("y", 92), k / P.UNIT, 4 + 2 * (1 - k))


def tag(stage, film, now, e):
    """Имя со стрелкой: кто это. under — метка под лапами, стрелкой вверх."""
    k = P.back((now - e["at"]) / 10) * P.clip((e["at"] + e["frames"] - now) / 8)
    color = L.CAST[e["color"]][1]
    x, y = film.spot(now, e)
    name = P.write(e["text"], P.INK, 2)
    art = Image.new("RGBA", (name.width + 12, 30), (0, 0, 0, 0))
    pen = ImageDraw.Draw(art)
    middle = art.width // 2
    pen.polygon([(middle - 7, 20), (middle + 7, 20), (middle, 29)], fill=(*P.INK, 255))
    pen.rectangle([0, 0, art.width - 1, 21], fill=(*P.INK, 255))
    pen.rectangle([1, 1, art.width - 2, 20], fill=(*color, 255))
    pen.polygon([(middle - 5, 20), (middle + 5, 20), (middle, 27)], fill=(*color, 255))
    under = e.get("under", False)
    if under:
        art = art.transpose(Image.FLIP_TOP_BOTTOM)
    P.over(art, name, 6, 12 if under else 4)
    x = min(max(x, art.width / 2 + 4), film.w - art.width / 2 - 4)
    stage.put(art, x, y + 2 * math.sin(now / 8), k, anchor=(0.5, 0 if under else 1))


# ------------------------------------------------------------------ ШТАМПЫ
@functools.lru_cache(maxsize=16)
def stamp_art(head, text, color):
    body = P.write(text, color, 3, align="center")
    cap = P.write(head, color, 2) if head else None
    top = 20 if cap else 0
    art = Image.new("RGBA", (max(body.width, cap.width if cap else 0) + 20, body.height + top + 18), (*PAPER, 240))
    pen = ImageDraw.Draw(art)
    pen.rectangle([0, 0, art.width - 1, art.height - 1], outline=(*color, 255), width=2)
    pen.rectangle([4, 4, art.width - 5, art.height - 5], outline=(*color, 255))
    if cap:
        P.over(art, cap, (art.width - cap.width) // 2, 9)
    P.over(art, body, (art.width - body.width) // 2, top + 9)
    # Штамп отпечатался неровно.
    dots = np.array(art)
    rng = np.random.default_rng(len(text) * 7 + len(head))
    ys, xs = rng.integers(0, art.height, 120), rng.integers(0, art.width, 120)
    dots[ys, xs, :3] = PAPER
    return Image.fromarray(dots, "RGBA")


def stamp(stage, film, now, e):
    """Версия Кира: штамп с размаху, а если угадал — второй, зелёный."""
    t = now - e["at"]
    leave = P.clip((e["at"] + e["frames"] - now) / 8)
    x, y = e.get("x", 150), e.get("y", 235)
    fall = P.clip(t / 7) ** 2
    art = stamp_art(f"ВЕРСИЯ №{e['number']}", e["text"], STAMP)
    stage.put(art, x, y, 1 + 1.7 * (1 - fall), -7 + 16 * (1 - fall), P.clip(t / 4) * leave)
    if e.get("right") and t >= 46:
        fall = P.clip((t - 46) / 7) ** 2
        yes = stamp_art("", "ВЕРНО!", GREEN)
        stage.put(yes, x + art.width / 2 - 10, y + art.height / 2 + 15, 1 + 1.7 * (1 - fall), 9 - 16 * (1 - fall), P.clip((t - 46) / 4) * leave)


# ------------------------------------------------------------------ СЛОВА-УДАРЫ, СТРЕЛКИ, РАМКИ
def words(stage, film, now, e):
    """Слова выпрыгивают по одному и тают вместе."""
    leave = P.clip((e["at"] + e["frames"] - now) / 14)
    for k, (delay, text, x, y) in enumerate(e["rows"]):
        t = now - e["at"] - delay
        if t < 0:
            continue
        if e.get("world"):
            x, y = film.world(now, e["shot"], x, y)
        color = e["tones"][k] if "tones" in e else e.get("color", P.CREAM)
        rise = min(t, 60) * 0.12
        stage.put(P.write(text, color, 1, P.INK), x, y - rise, e.get("size", 2) * (0.4 + 0.6 * P.back(t / 9, 2.6)), alpha=leave * P.clip(t / 2 + 0.4))


def ring(stage, film, now, e):
    """Красный обвод от руки."""
    t, leave = now - e["at"], P.clip((e["at"] + e["frames"] - now) / 8)
    x, y = film.spot(now, e)
    zoom = film.zoom(now, e)
    wide, high = (side * zoom for side in e.get("box") or (e["r"], e["r"]))
    turn = 400 * P.out(t / 16)
    art = Image.new("RGBA", (int(2 * wide) + 12, int(2 * high) + 12), (0, 0, 0, 0))
    pen = ImageDraw.Draw(art)
    for grow, start in ((0, 200), (2, 214)):
        far = turn - (start - 200) * 2
        if far > 0:
            box = [5 - grow, 5 + grow // 2, art.width - 6 + grow, art.height - 6 - grow // 2]
            pen.arc([max(0, box[0]), box[1], min(art.width - 1, box[2]), box[3]], start, start + min(360, far), fill=(*P.RED, 255), width=2)
    stage.put(art, x, y, 1 + 0.03 * math.sin(now / 5), alpha=leave)


def mouse(stage, film, now, e):
    """Курсор-лапка там, где была мышь; щелчок — прижалась и пустила круг."""
    shot = e["shot"]
    row = film.row(shot, now)
    x, y = shot.spot(now, *row["mouse"][:2])
    k = span(now, e, 8, 8)
    since = next((n for n in range(18) if film.row(shot, now - n)["mouse"][2]), None)
    down = bool(row["mouse"][2])
    if since is not None:
        r = 5 + since * 1.3
        art = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
        ImageDraw.Draw(art).ellipse([32 - r, 32 - r, 32 + r, 32 + r], outline=(*P.YEL, 255), width=2)
        stage.put(art, x, y, alpha=k * (1 - since / 18))
    stage.put(PAW, x, y - 1, 1.5 * (0.84 if down else 1), alpha=k, anchor=(0.5, 0.1))


def fast(stage, film, now, e):
    """Значок перемотки."""
    k = P.back(span(now, e, 9, 7))
    art = P.plate(30 + len(e["text"]) * 12, 22, edge=P.TEAL)
    pen = ImageDraw.Draw(art)
    for n in range(2):
        tone = P.TEAL if (now // 7 + n) % 2 else (54, 128, 118)
        pen.polygon([(6 + n * 9, 5), (14 + n * 9, 10.5), (6 + n * 9, 16)], fill=(*tone, 255))
    P.over(art, P.write(e["text"], P.CREAM, 2), 27, 4)
    stage.put(art, film.w - 10 - art.width / 2, e.get("y", 76), k)


# ------------------------------------------------------------------ КЛАВИША, БУСИНЫ, СПИСКИ
def cap(sign, down):
    """Клавиша: нажатая ниже и темнее."""
    art = Image.new("RGBA", (24, 26), (0, 0, 0, 0))
    pen = ImageDraw.Draw(art)
    top = 4 if down else 0
    pen.rectangle([0, top, 23, 25], fill=(*P.INK, 255))
    pen.rectangle([1, top + 1, 22, 24], fill=(150, 158, 186, 255))
    pen.rectangle([1, top + 1, 22, 20 + (2 if down else 0)], fill=(255, 226, 150, 255) if down else (240, 242, 250, 255))
    P.over(art, P.write(sign, P.INK, 2), 7, top + 4)
    return art


def keys(stage, film, now, e):
    """Клавиша E и ритм: точка — коротко, палочка — длинно."""
    k = P.out(span(now, e, 12, 10))
    down = any(at <= now < at + long for at, long in e["hits"])
    x, y = e.get("x", 34), e.get("y", 318) + 60 * (1 - k)
    stage.put(cap("E", down), x, y, BIG)
    x += 28
    for n, (at, long) in enumerate(e["hits"]):
        size = 11 if long < 14 else 34
        lit = P.clip((now - at + 1) / long)
        beat = 1 + (0.35 * (1 - P.clip((now - at) / 12)) if now >= at else 0)
        if "preview" in e and now < at:
            wave = (now - e["preview"] - 6 - n * 16) / 16
            beat = 1 + 0.35 * math.sin(math.pi * P.clip(wave)) if wave < 1 else 1
        art = Image.new("RGBA", (size + 2, 13), (*P.INK, 255))
        pen = ImageDraw.Draw(art)
        pen.rectangle([1, 1, size, 11], fill=(*GREY, 255))
        if now >= at:
            pen.rectangle([1, 1, max(1, round(size * lit)), 11], fill=(*P.YEL, 255))
        stage.put(art, x + size / 2, y, beat)
        x += size + 7


def beads(stage, film, now, e):
    """Семь слогов: сколько имён уже спето."""
    k = P.out(span(now, e, 14, 12))
    count = max((n for at, n in e["rows"] if now >= at), default=0)
    fresh = max((at for at, _n in e["rows"] if now >= at), default=now)
    for n, (sound, tone) in enumerate(zip(C.SYLLABLES, C.TONES)):
        lit = n < count
        art = Image.new("RGBA", (34, 24), (0, 0, 0, 0))
        pen = ImageDraw.Draw(art)
        pen.rectangle([0, 2, 33, 21], fill=(*P.INK, 255))
        pen.rectangle([1, 3, 32, 20], fill=(*(tone if lit else P.PANEL), 255), outline=(*(tone if lit else P.EDGE), 255))
        name = P.write(sound if lit else "?", P.INK if lit else GREY)
        P.over(art, name, (34 - name.width) // 2, 9)
        hop = 7 * math.sin(math.pi * P.clip((now - fresh) / 16)) if n == count - 1 else 0
        stage.put(art, e.get("x", 34) + n * e.get("step", 48), e.get("y", 336) + 50 * (1 - k) - hop, BIG)


def roll(stage, film, now, e):
    """Кто уже отозвался: семь имён звёзд."""
    k = P.out(span(now, e, 14, 12))
    art = P.plate(92, 22 + 14 * 7, edge=P.YEL)
    P.over(art, P.write("ОТОЗВАЛИСЬ", P.YEL), 8, 6)
    for n, (name, tone) in enumerate(C.STARS):
        at = next(at for at, who in e["rows"] if who == n)
        lit = now >= at
        P.over(art, P.write("★", C.TONES[tone] if lit else P.EDGE), 8, 21 + n * 14)
        P.over(art, P.write(name if lit else "· · ·", P.CREAM if lit else P.EDGE), 20, 21 + n * 14)
        if 0 <= now - at < 10:
            ImageDraw.Draw(art).rectangle([4, 18 + n * 14, 87, 30 + n * 14], outline=(*C.TONES[tone], 255))
    stage.put(art, 12 - (1 - k) * 160, e.get("y", 92), BIG, anchor=(0, 0))


def heart(stage, film, now, e):
    """Стук в серединке Мурры."""
    k = span(now, e, 12, 20)
    t = (now - e["at"]) % 92
    beat = sum(math.exp(-((t - at) % 92) / 7) for at in (0, 14, 28) if t >= at)
    art = Image.new("RGBA", (160, 160), (0, 0, 0, 0))
    pen = ImageDraw.Draw(art)
    for at in (0, 14, 28):
        since = t - at
        if 0 <= since < 34:
            r = 8 + since * 1.7
            tone = int(230 * (1 - since / 34))
            pen.ellipse([80 - r, 80 - r, 80 + r, 80 + r], outline=(255, 150, 170, tone), width=2)
    stage.put(art, e["x"], e["y"], alpha=k)
    stage.put(W.HEART, e["x"], e["y"], 2.2 * (1 + 0.35 * min(1, beat)), alpha=k)


# ------------------------------------------------------------------ СЦЕНКИ
def crab(stage, film, now, e):
    """Крабик Rust пробегает по низу кадра с табличкой."""
    t = now - e["at"]
    x = -40 + t * 3.1
    y = e.get("y", 338) - 2 * abs(math.sin(t / 3))
    sign = P.plate(44, 18, fill=(250, 244, 226), edge=(120, 74, 52), alpha=255)
    P.over(sign, P.write("RUST", (190, 74, 36), 1), 11, 6)
    stage.put(sign, x, y - 44 + math.sin(t / 5), 2, 4 * math.sin(t / 6))
    stage.put(CRAB[t // 4 % 2], x, y - 5, 2.6666)


def yarn(stage, film, now, e):
    """Красный клубок катится мимо."""
    t = now - e["at"]
    x = -30 + t * 2.9
    art = Image.new("RGBA", (30, 30), (0, 0, 0, 0))
    B.yarn(art, 14, 14, t * 0.11)
    line = layer(film)
    pen = ImageDraw.Draw(line)
    points = [(px, e["y"] + 12 + 2 * math.sin(px / 13)) for px in range(-10, int(max(-9, x)), 6)]
    if len(points) > 1:
        pen.line(points, fill=(*B.THREAD, 255), width=2)
    leave = P.clip((e["at"] + e["frames"] - now) / 16)
    stage.put(line, film.w / 2, film.h / 2, alpha=leave)
    stage.put(art, x, e["y"] - 6 * abs(math.sin(t / 13)), 2, alpha=leave)


def portrait(stage, film, now, e):
    """Автор письма: рамка, одёжка края и губы под голос."""
    k = P.out(span(now, e, 16, 10))
    who = e["author"]
    name, color = L.CAST[who]
    loud = film.voice(who, now)
    art = Image.new("RGBA", (60, 60), (*P.INK, 255))
    pen = ImageDraw.Draw(art)
    pen.rectangle([1, 1, 58, 58], fill=tuple(v // 3 + 20 for v in color))
    for r, tone in ((26, 0.5), (20, 0.62)):
        pen.ellipse([30 - r, 34 - r, 30 + r, 34 + r], fill=tuple(int(v * tone) for v in color))
    blink = (now + 31) % 173 < 7
    body = W.cat(who, e["wear"], (14 if blink else 0) + now // 42 % 2, 0 if loud < 0.12 else 1 if loud < 0.42 else 2)
    piece = body.crop((6, 4, 42, 44)).resize((72, 80), Image.NEAREST)
    P.over(art, piece.crop((0, 0, 60, 56)), -1, 5 - round(2 * loud))
    pen.rectangle([0, 0, 59, 59], outline=(*P.INK, 255))
    pen.rectangle([1, 1, 58, 58], outline=(*color, 255))
    x, y = e.get("x", 62), e.get("y", 282)
    stage.put(art, x - (1 - k) * 150, y, BIG)
    if not e.get("label", True):
        return
    rows = P.fold(name, 14)
    label = P.write("|".join(rows), color, align="center")
    plate = P.plate(label.width + 10, label.height + 8, edge=color)
    P.over(plate, label, 5, 4)
    stage.put(plate, x - (1 - k) * 150, y + 48, 1, anchor=(0.5, 0))


def clue(stage, film, now, e):
    """Улика из письма одним листком: в вертикальном ролике доску видно только в конце."""
    k = P.back(span(now, e, 12, 8), 1.4)
    art = B.paper_strip([(e["text"], False)], P.TEAL, "УЛИКА")
    stage.put(art, e["x"], e["y"] + 40 * (1 - k), e.get("size", 1.5), e.get("tilt", 2), alpha=P.clip(k * 1.5))


def snapshot(stage, film, now, e):
    """Щелчок фотоаппарата."""
    t = now - e["at"]
    stage.shade(0.9 * (1 - t / e["frames"]) ** 1.5, (255, 255, 255))


def sky(stage, film, now, e):
    """Ушки на небе: точки созвездия вспыхивают по очереди и соединяются ниткой."""
    k, t = span(now, e, 8, 20), now - e["at"]
    points = [film.eye(now, e["shot"], 288 + x * 2.45, 82 + y * 2.5) for x, y in B.STARS]
    art = layer(film)
    pen = ImageDraw.Draw(art)
    length = P.clip((t - 10) / 70) * 7
    if length > 0:
        pen.line(B.along(points + points[:1], length), fill=(255, 226, 150, 255), width=2)
    stage.put(art, film.w / 2, film.h / 2, alpha=0.85 * k)
    for n, (x, y) in enumerate(points):
        since = t - 10 - n * 10
        if since > 0:
            stage.put(P.write("★", P.YEL, 1, P.INK), x, y, 1.6 + 1.6 * math.exp(-since / 6), alpha=k)


def wheel(stage, film, now, e):
    """Три барабана со слогами: сколько имён можно сложить."""
    k, t = P.out(span(now, e, 14, 12)), now - e["at"]
    art = P.plate(146, 62, edge=P.YEL)
    head = P.write("7 × 7 × 7 = 343 ИМЕНИ", P.YEL)
    P.over(art, head, (146 - head.width) // 2, 6)
    pen = ImageDraw.Draw(art)
    picks = [(6, 0, 1), (4, 2, 5), (3, 6, 0), (1, 5, 4)]
    spin = 86
    turn, phase = divmod(t, spin)
    for slot in range(3):
        left = 10 + slot * 45
        pen.rectangle([left, 19, left + 35, 54], fill=(*P.INK, 255), outline=(*P.EDGE, 255))
        stop = 26 + slot * 12
        goal = picks[int(turn) % len(picks)][slot]
        if phase < stop:
            n, slide = int(phase / 3 + slot * 2) % 7, (phase % 3) * 5
        else:
            n, slide = goal, 0
        done = phase >= stop
        name = P.write(C.SYLLABLES[n], C.TONES[n], 1 if len(C.SYLLABLES[n]) > 2 else 2)
        P.over(art, name, left + 18 - name.width // 2, 37 - name.height // 2 + slide)
        if done and phase - stop < 8:
            pen.rectangle([left, 19, left + 35, 54], outline=(*C.TONES[n], 255), width=2)
    stage.put(art, e.get("x", 14) - (1 - k) * 230, e.get("y", 232), BIG, anchor=(0, 0))


def like(stage, film, now, e):
    """Лайк под «тук, тук, ту-у-ук»: включился, выключился, включился."""
    k = P.back(span(now, e, 12, 10))
    taps = [at for at in e["hits"] if now >= at]
    on = len(taps) % 2 == 1
    fresh = now - taps[-1] if taps else 99
    art = P.plate(64, 64, fill=P.RED if on else P.PANEL, edge=P.CREAM if on else P.EDGE, alpha=255)
    P.over(art, (WHITE if on else W.HEART).resize((42, 36), Image.NEAREST), 11, 12)
    push = 1 - 0.16 * math.exp(-fresh / 4)
    x, y = e.get("x", 581), e.get("y", 172)
    stage.put(art, x, y, 1.2 * k * push)
    label = P.write("ЛАЙК!" if on else "ЛАЙК?", P.YEL if on else P.CREAM, 1, P.INK)
    stage.put(label, x, y + 52, 2 * k)
    if on and fresh < 26:
        for n in range(8):
            a = n * math.pi / 4
            stage.put(W.HEART, x + math.cos(a) * (30 + fresh * 1.6), y + math.sin(a) * (30 + fresh * 1.6), 1.1, alpha=1 - fresh / 26)
    for n, at in enumerate(e["hits"]):
        t = now - at
        if 0 <= t < 40:
            word = P.write(("ТУК", "ТУК", "ТУ-У-УК!")[n], P.CREAM, 1, P.INK)
            size = 2 * (0.5 + 0.5 * P.back(t / 8))
            stage.put(word, x, y - 58 - t * 0.3, size, alpha=P.clip((40 - t) / 10))


# Вид накладки → рисовальщик, слой снизу вверх. Чего здесь нет, то делает камера (beats, sway, slap), вебка (act, door) или звук (tick).
LAYERS = [
    ("vignette", vignette), ("dim", dim), ("floor", floor), ("trail", trail), ("glow", glow), ("sky", sky),
    ("ring", ring), ("heart", heart), ("mouse", mouse), ("tag", tag),
    ("yarn", yarn), ("how", how), ("notes", notes), ("poster", poster), ("beads", beads), ("roll", roll), ("portrait", portrait),
    ("clue", clue), ("region", region), ("wheel", wheel), ("fast", fast), ("keys", keys), ("title", title), ("place", place), ("words", words),
    ("crab", crab), ("flash", flash), ("snapshot", snapshot),
]
OVER_WEB = [("stamp", stamp), ("like", like)]
