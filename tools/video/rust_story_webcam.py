"""«Вебка» ролика «Кто стучит из-под земли?»: комната, где сидят Тим и Кир (docs/video_rust_story.md).

    python3 tools/video/rust_story_webcam.py          # снять листы котиков у клиента игры: videos/rust-story/cats

Котиков рисует сам клиент на Rust: листы 18 поз × 9 нарядов отдаёт студия командой cats (rust_story_studio.py).
Рот, прыжки и мебель — здесь, в точках игры. Окно темнеет к финалу, печенье убывает, клубок лежит на столе, пока
он в сюжете, а дверь ждёт последней шутки.
"""
import functools
import math

import numpy as np
from PIL import Image, ImageDraw

import rust_story_pixel as P

CATS = P.SHELF / "cats"
# Облик в клиенте: у своих — 64 + номер масти в меню, у первой семёрки и котёнка — как их рисует точка сбора
# (engine/src/telescope/clearing.rs): масть | мордочка | украшение | ноша.
LOOKS = {"tim": 73, "kir": 67, "mum": 70, "zel": 65, "kitten": 12876, "ringer": 613, "healer": 4729, "miner": 8770, "maker": 12874,
         "flyer": 596, "leader": 4733, "lamp": 8808}
WEARS = {"own": 0, "meadow": 1, "snow": 2, "mushroom": 3, "city": 4, "mountains": 5, "hell": 6, "forest": 7, "bones": 8}
SIZE = (135, 78)
DESK = 62
SEAT = {"tim": 36, "kir": 99}
DOOR = (55, 9, 81, DESK)
DARK, TONGUE = (62, 24, 44), (240, 120, 140)
LAMPS = ((255, 120, 120), (255, 214, 120), (120, 230, 170), (140, 190, 255))
MARKS = {"!": P.RED, "?": P.TEAL, "…": P.CREAM, "★": P.YEL}

HEART = P.drawn([".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."], {"#": (255, 110, 140)})
NOTE = P.drawn(["..####", "..#..#", "..#..#", "..#..#", ".##.##", "##.##.", "##.##."], {"#": P.TEAL})

# Что делают котики на реплике: ключ → {кто: поза}. Кто молчит — слушает.
ACTS = {
    "h01": {"kir": "scared", "tim": "wow"}, "h02": {"tim": "lean"}, "h03": {"kir": "jump", "tim": "wow"},
    "m01": {"tim": "jump", "kir": "jump"}, "m03": {"kir": "think"}, "m04": {"tim": "lean", "kir": "wow"},
    "m05": {"kir": "point"}, "m06": {"tim": "proud", "kir": "wow"}, "m07": {"kir": "sad"}, "m08": {"tim": "jump"},
    "a01": {"kir": "jump"}, "a03": {"kir": "love"},
    "b02": {"kir": "point"}, "b03": {"tim": "wow", "kir": "scared"}, "b04": {"kir": "scared", "tim": "wow"},
    "b06": {"kir": "lean", "tim": "lean"}, "b07": {"kir": "hide", "tim": "wow"}, "b08": {"tim": "jump", "kir": "scared"},
    "b09": {"kir": "point"}, "b10": {"kir": "laugh", "tim": "laugh"}, "b11": {"tim": "think"}, "b12": {"kir": "proud", "tim": "dots"},
    "c02": {"kir": "scared"}, "c03": {"kir": "jump", "tim": "dots"}, "c04": {"kir": "jump", "tim": "wow"},
    "c05": {"kir": "sad"}, "c06": {"tim": "proud", "kir": "jump"},
    "d01": {"kir": "point"}, "d04": {"kir": "dots"}, "d05": {"tim": "dots"}, "d06": {"kir": "jump", "tim": "jump"},
    "e01": {"kir": "lean", "tim": "wow"}, "e02": {"kir": "laugh"}, "e04": {"kir": "proud", "tim": "laugh"},
    "e05": {"tim": "laugh", "kir": "proud"}, "e06": {"kir": "jump", "tim": "dots"},
    "f02": {"kir": "jump"}, "f03": {"kir": "think"}, "f04": {"tim": "proud"}, "f05": {"kir": "scared", "tim": "hide"},
    "f06": {"kir": "hide", "tim": "wow"}, "f07": {"tim": "lean", "kir": "love"}, "f09": {"tim": "sing", "kir": "sing"},
    "lululu": {"tim": "sing", "kir": "sing"}, "f11": {"kir": "jump", "tim": "wow"}, "f12": {"tim": "proud", "kir": "love"},
    "g01": {"kir": "jump"}, "g02": {"tim": "proud"}, "g03": {"kir": "think"}, "g04": {"tim": "point"},
    "i01": {"tim": "proud"}, "i02": {"kir": "jump", "tim": "dots"},
    "j00": {"kir": "proud"}, "j01": {"kir": "point", "tim": "dots"}, "j02": {"kir": "point"}, "j03": {"kir": "point", "tim": "dots"},
    "j04": {"kir": "jump", "tim": "wow"}, "j05": {"tim": "dots", "kir": "sad"}, "j06": {"kir": "lean", "tim": "think"},
    "j07": {"tim": "dots"}, "j08": {"kir": "sad", "tim": "wow"}, "j09": {"tim": "sad", "kir": "sad"},
    "j10": {"kir": "wow", "tim": "scared"}, "j18": {"kir": "scared", "tim": "wow"},
    "k02": {"kir": "scared", "tim": "wow"}, "k03": {"tim": "lean"}, "k04": {"kir": "jump", "tim": "dots"},
    "k05": {"tim": "love", "kir": "love"}, "k06": {"kir": "hide", "tim": "laugh"},
    "l01": {"tim": "proud"}, "l02": {"kir": "sad"}, "l03": {"kir": "jump", "tim": "wow"}, "l04": {"tim": "love"},
    "l05": {"kir": "jump", "tim": "laugh"}, "eighth": {"tim": "wow"}, "murtim": {"tim": "love", "kir": "wow"},
    "n01": {"kir": "love"}, "n03": {"kir": "scared", "tim": "wow"},
    "o01": {"tim": "point", "kir": "wow"}, "o02": {"kir": "jump", "tim": "wow"}, "o03": {"tim": "proud", "kir": "dots"},
    "o04": {"kir": "grab", "tim": "wow"}, "o05": {"tim": "scared", "kir": "grab"}, "o06": {"kir": "hide", "tim": "dots"},
    "o07": {"tim": "dots", "kir": "sad"}, "o08": {"kir": "proud", "tim": "dots"}, "o10": {"kir": "lean"},
    "o11": {"tim": "hide", "kir": "wow"}, "o12": {"kir": "point"}, "o13": {"kir": "scared", "tim": "wow"},
    "o14": {"kir": "love", "tim": "love"},
    "q02": {"kir": "jump", "tim": "wow"}, "q03": {"kir": "jump"}, "q04": {"kir": "lean", "tim": "wow"},
    "q05": {"kir": "proud", "tim": "laugh"},
    "r00": {"kir": "jump", "tim": "wow"}, "r01": {"tim": "love"}, "r02": {"kir": "proud"}, "r04": {"kir": "point"},
    "r06": {"kir": "jump"}, "r07": {"tim": "point", "kir": "laugh"}, "r08": {"kir": "lean", "tim": "wow"},
    "r11": {"kir": "scared", "tim": "scared"}, "r09": {"kir": "jump", "tim": "laugh"},
    "naluna": {"tim": "sing", "kir": "sing"}, "minami": {"tim": "sing", "kir": "sing"}, "ramira": {"tim": "sing", "kir": "sing"},
    "murramur": {"tim": "sing", "kir": "sing"}, "lyamurlya": {"tim": "sing", "kir": "sing"},
    "vilyavi": {"tim": "sing", "kir": "sing"}, "count": {"tim": "jump", "kir": "jump"}, "go": {"tim": "jump", "kir": "jump"},
    "s01": {"tim": "lean", "kir": "wow"}, "s02": {"tim": "proud"}, "s03": {"kir": "point"}, "s04": {"kir": "jump", "tim": "dots"},
    "s05": {"tim": "lean", "kir": "love"}, "s06": {"tim": "proud", "kir": "dots"}, "s07": {"kir": "point", "tim": "wow"},
}


# ------------------------------------------------------------------ КОТИКИ
@functools.lru_cache(maxsize=16)
def sheet(name):
    return np.array(Image.open(CATS / f"{LOOKS[name]}.ppm").convert("RGB"))


@functools.lru_cache(maxsize=256)
def crown(name, column):
    """Верхняя строка котика без шапки."""
    bare = sheet(name)[:48, column * 48:column * 48 + 48]
    return int(np.flatnonzero((bare != (255, 0, 255)).any(axis=2).any(axis=1))[0])


@functools.lru_cache(maxsize=600)
def cat(name, wear="own", column=0, mouth=0):
    """Котик 48×48 из листа игры; mouth: 0 — закрыт, 1 — приоткрыт, 2 — открыт."""
    row = WEARS[wear]
    cell = sheet(name)[row * 48:row * 48 + 48, column * 48:column * 48 + 48]
    lift = crown(name, column) - crown(name, 0)      # котик вдохнул — голова выше
    art = np.dstack([cell, np.where((cell == (255, 0, 255)).all(axis=2), 0, 255).astype(np.uint8)])
    dots = {1: [(29, 24, DARK), (30, 24, DARK)],
            2: [(28, 24, DARK), (29, 24, DARK), (30, 24, DARK), (28, 25, DARK), (29, 25, TONGUE), (30, 25, TONGUE)]}
    for x, y, color in () if wear in ("hell", "bones") else dots.get(mouth, ()):      # под респиратором рта не видно
        art[y + lift, x] = (*color, 255)
    picture = Image.fromarray(art, "RGBA")
    return picture.transpose(Image.FLIP_LEFT_RIGHT) if name == "kir" else picture


def pose(name, act, t, since, loud):
    """Поза котика: колонка листа, рот, сдвиг, крупность и значок над головой."""
    breath = int(t / 42 + (0.5 if name == "kir" else 0)) % 2
    wink = (t + (97 if name == "kir" else 0)) % 211 < 7
    column = (14 if wink else 0) + breath
    mouth = 0 if loud < 0.12 else 1 if loud < 0.42 else 2
    x, y, near, mark = 0.0, -2.2 * loud, 1.0, None
    side = 1 if name == "tim" else -1
    into = P.out(since / 12)
    if act == "jump":
        y -= 11 * abs(math.sin(math.pi * P.clip(since / 34) * 2)) * (1 - 0.35 * P.clip(since / 34))
        mark = "!"
    elif act == "wow":
        y -= 7 * math.sin(math.pi * P.clip(since / 14))
        mark = "!"
    elif act == "scared":
        x += 1.2 * math.sin(t * 1.6)
        y += 5 * into
        mark = "!"
    elif act == "hide":
        y += 25 * into
        x += 0.8 * math.sin(t * 1.9)
    elif act == "laugh":
        y -= 4 * abs(math.sin(since * 0.3))
        column = 14 + breath
        mouth = max(mouth, 1)
    elif act == "point":
        column = 2 + breath
        x += 4 * side * into
    elif act == "grab":
        column = 2 + breath
        x += 24 * side * into
        near = 1 + 0.25 * into
    elif act == "lean":
        near = 1 + 0.45 * into
        y += 9 * into
    elif act == "proud":
        near = 1 + 0.14 * into
        y -= 3 * into
        column = 12 + breath
        mark = "★"
    elif act == "sad":
        y += 5 * into
        column = 12 + breath
        mark = "…"
    elif act == "dots":
        column = 12 + breath
        mark = "…"
    elif act == "think":
        x += 2 * math.sin(t / 20)
        mark = "?"
    elif act == "love":
        x += 1.5 * math.sin(t / 14)
        mark = "heart"
    elif act == "sing":
        x += 5 * math.sin(t / 9) * side
        y -= 3 * abs(math.sin(t / 9))
        mark = "note"
    return column, mouth, x, y, near, mark


# ------------------------------------------------------------------ КОМНАТА
def _sky(late):
    """Небо за окном: 0 — день, 0,5 — закат, 1 — ночь."""
    tones = [((120, 190, 235), (196, 226, 240)), ((96, 70, 140), (255, 160, 110)), ((16, 18, 48), (52, 44, 96))]
    k = P.clip(late) * 2
    n = min(1, int(k))
    k -= n
    top, low = (tuple(P.between(a, b, k) for a, b in zip(tones[n][j], tones[n + 1][j])) for j in (0, 1))
    rows = [tuple(int(P.between(a, b, y / 27)) for a, b in zip(top, low)) for y in range(28)]
    return rows


@functools.lru_cache(maxsize=64)
def room(late16, cookies, ball):
    """Стена, окно, плакат, дверь и стол: late16 — время суток, 0…16."""
    art = Image.new("RGBA", SIZE, (70, 58, 104, 255))
    pen = ImageDraw.Draw(art)
    for x in range(0, SIZE[0], 9):
        pen.rectangle([x, 0, x + 3, DESK], fill=(76, 63, 112))
    # Окно.
    pen.rectangle([3, 7, 28, 38], fill=(120, 88, 70))
    for y, tone in enumerate(_sky(late16 / 16)):
        pen.line([(5, 9 + y), (26, 9 + y)], fill=tone)
    if late16 >= 10:
        for x, y in ((8, 13), (13, 20), (22, 11), (19, 26), (9, 30), (24, 22)):
            art.putpixel((x, y), (255, 244, 200, 255))
    pen.line([(15, 9), (15, 36)], fill=(120, 88, 70))
    pen.line([(5, 22), (26, 22)], fill=(120, 88, 70))
    pen.rectangle([1, 38, 30, 40], fill=(150, 112, 86))
    # Плакат с котолётом.
    pen.rectangle([107, 7, 131, 40], fill=(28, 30, 62))
    pen.rectangle([107, 7, 131, 40], outline=(226, 214, 184))
    for x, y in ((111, 12), (127, 16), (113, 30), (128, 34), (124, 10)):
        art.putpixel((x, y), (255, 230, 150, 255))
    pen.polygon([(119, 11), (124, 19), (114, 19)], fill=(232, 78, 70))
    pen.rectangle([114, 19, 124, 31], fill=(240, 176, 92))
    pen.ellipse([116, 21, 122, 27], fill=(120, 214, 240))
    pen.polygon([(114, 27), (110, 34), (114, 32)], fill=(232, 78, 70))
    pen.polygon([(124, 27), (128, 34), (124, 32)], fill=(232, 78, 70))
    pen.polygon([(116, 32), (122, 32), (119, 38)], fill=(255, 214, 120))
    # Дверь.
    x0, y0, x1, y1 = DOOR
    pen.rectangle([x0 - 2, y0 - 2, x1 + 2, y1], fill=(92, 62, 52))
    door(art)
    # Стол.
    pen.rectangle([0, DESK, SIZE[0], SIZE[1]], fill=(126, 84, 60))
    pen.line([(0, DESK), (SIZE[0], DESK)], fill=(196, 142, 98))
    pen.line([(0, DESK + 1), (SIZE[0], DESK + 1)], fill=(158, 110, 76))
    return art


def door(art, shake=0, opened=0.0):
    """Дверь: дрожит, когда стучат, и открывается в тёплый свет."""
    x0, y0, x1, y1 = DOOR
    pen = ImageDraw.Draw(art)
    if opened > 0:
        pen.rectangle([x0, y0, x1, y1], fill=(255, 214, 140))
        width = round((x1 - x0) * (1 - 0.86 * P.out(opened)))
    else:
        width = x1 - x0
    left = x0 + shake
    pen.rectangle([left, y0, left + width, y1], fill=(140, 94, 66), outline=(110, 72, 54))
    if width > 14:
        for top, low in ((y0 + 4, y0 + 20), (y0 + 25, y1 - 5)):
            pen.rectangle([left + 4, top, left + width - 4, low], fill=(126, 82, 60), outline=(104, 68, 52))
        pen.rectangle([left + width - 4, y0 + 27, left + width - 3, y0 + 29], fill=(255, 214, 120))
    return art


def props(art, t, cookies, ball, pad, letters):
    """Мелочи на столе и гирлянда."""
    pen = ImageDraw.Draw(art)
    for k in range(16):
        x = k * 9 + 1
        y = 2 + round(2 * math.sin(k * 1.05) ** 2)
        lit = (k + t // 24) % 4
        tone = LAMPS[k % 4] if lit else tuple(v // 2 for v in LAMPS[k % 4])
        pen.line([(x, y), (x + 9, 2 + round(2 * math.sin((k + 1) * 1.05) ** 2))], fill=(40, 34, 58))
        pen.rectangle([x, y + 1, x + 1, y + 3], fill=tone)
    # Микрофон.
    pen.line([(62, DESK - 1), (62, DESK - 9)], fill=(60, 64, 84))
    pen.rectangle([58, DESK - 1, 66, DESK], fill=(60, 64, 84))
    pen.ellipse([59, DESK - 17, 65, DESK - 8], fill=(150, 158, 186))
    pen.line([(60, DESK - 12), (64, DESK - 12)], fill=(100, 106, 134))
    # Кружки.
    for x, tone in ((6, P.LILAC), (122, P.YEL)):
        pen.rectangle([x, DESK - 6, x + 6, DESK + 1], fill=tone)
        pen.rectangle([x + 1, DESK - 6, x + 5, DESK - 5], fill=(84, 52, 44))
        side = x - 2 if x > 60 else x + 7
        pen.rectangle([side, DESK - 4, side + 1, DESK - 1], fill=tone)
    # Тарелка: печенье убывает, пока идёт расследование.
    pen.rectangle([69, DESK, 85, DESK + 1], fill=(232, 236, 246))
    for k in range(cookies):
        x, y = 70 + (k % 4) * 4, DESK - 3 - (k // 4) * 3 + (0 if k < 4 else 0)
        pen.rectangle([x + (2 if k >= 4 else 0), y, x + 3 + (2 if k >= 4 else 0), y + 2], fill=(214, 156, 92))
        art.putpixel((x + 1 + (2 if k >= 4 else 0), y + 1), (96, 58, 40, 255))
    if ball:
        pen.ellipse([86, DESK - 9, 96, DESK + 1], fill=(214, 52, 66))
        pen.arc([87, DESK - 8, 94, DESK], 200, 340, fill=(255, 130, 130))
        pen.arc([88, DESK - 6, 96, DESK + 2], 160, 300, fill=(160, 30, 50))
    # Геймпад в лапах Тима.
    x, y = 31 + pad, DESK - 1
    pen.rectangle([x, y, x + 14, y + 6], fill=(54, 60, 86), outline=(30, 34, 52))
    pen.rectangle([x + 3, y + 2, x + 5, y + 4], fill=P.TEAL)
    pen.rectangle([x + 9, y + 2, x + 11, y + 4], fill=P.RED)
    # Подписи.
    for name, x, tone in (("ТИМ", 5, P.LILAC), ("КИР", 110, P.YEL)):
        lit = letters.get(name, 0) > 0.05
        pen.rectangle([x, 67, x + 19, 75], fill=tone if lit else P.PANEL)
        P.over(art, P.write(name, P.INK if lit else tone), x + 1, 68)


def webcam(t, acts, loud, wear="own", late=0.0, cookies=5, ball=False, glow=None, pad=0, shake=0, opened=0.0, mum=None, absent=()):
    """Кадр вебки 135×78 и значки над головами: [(рисунок, x, y, крупность)].

    acts: кто → (поза, кадров с её начала); loud: кто → громкость голоса 0…1; glow — цвет света от экрана.
    """
    art = room(round(P.clip(late) * 16), cookies, ball).copy()
    if shake or opened:
        door(art, shake, opened)
    if mum is not None:
        _mum(art, t, mum, opened)
    marks = []
    order = ("kir", "tim") if acts.get("kir", ("",))[0] != "grab" else ("tim", "kir")
    for name in order:
        if name in absent:
            continue
        act, since = acts.get(name, (None, 0))
        column, mouth, x, y, near, mark = pose(name, act, t, since, loud.get(name, 0.0))
        body = cat(name, wear, column, mouth)
        side = round(48 * 2 * near)
        big = body.resize((side, side), Image.NEAREST)
        cx = SEAT[name] + x
        top = DESK - 34 * 2 * near + y
        P.over(art, big, round(cx - side / 2), round(top))
        if mark and since < 70:
            k = P.back(since / 9) * P.clip((70 - since) / 8)
            head = max(4, top + 24 * near)
            piece = {"heart": HEART, "note": NOTE}.get(mark) or P.write(mark, MARKS[mark], 1, P.INK)
            marks.append((piece, cx + (15 if name == "tim" else -15), head - 6 - 2 * math.sin(since / 7), 1.7 * k))
    pen = ImageDraw.Draw(art)
    pen.rectangle([0, DESK, SIZE[0], SIZE[1]], fill=(126, 84, 60))
    pen.line([(0, DESK), (SIZE[0], DESK)], fill=(196, 142, 98))
    pen.line([(0, DESK + 1), (SIZE[0], DESK + 1)], fill=(158, 110, 76))
    props(art, t, cookies, ball, pad, {"ТИМ": loud.get("tim", 0), "КИР": loud.get("kir", 0)})
    # Свет экрана и вечер в комнате.
    dim = 1 - 0.28 * P.clip(late)
    dots = np.asarray(art, np.float32)[:, :, :3] * dim
    if glow is not None:
        tone = np.asarray(glow, np.float32)
        reach = np.linspace(0.05, 0.22, SIZE[1])[:, None, None]
        dots = dots * (1 - reach * 0.5) + tone * reach
    page = Image.fromarray(dots.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")
    pen = ImageDraw.Draw(page)
    pen.rectangle([0, 0, SIZE[0] - 1, SIZE[1] - 1], outline=P.INK)
    pen.rectangle([1, 1, SIZE[0] - 2, SIZE[1] - 2], outline=P.EDGE)
    return page, marks


def _mum(art, t, since, opened):
    """Мама в дверях: фартук и поварёшка."""
    body = cat("mum", "own", int(t / 40) % 2, 2 if since % 14 < 7 and since < 96 else 0).resize((96, 96), Image.NEAREST)
    x, y = 68, 12 + round(6 * (1 - P.out(since / 14)))
    window = Image.new("RGBA", (DOOR[2] - DOOR[0], DESK - DOOR[1]), (0, 0, 0, 0))
    window.alpha_composite(body, (0, 0), (48 - (x - DOOR[0]) + 0, 24 - (y - DOOR[1])))
    pen = ImageDraw.Draw(window)
    pen.rectangle([6, 34, 19, 52], fill=(255, 176, 196))
    pen.rectangle([6, 34, 19, 36], fill=(255, 236, 240))
    art.alpha_composite(window, (DOOR[0], DOOR[1]))


if __name__ == "__main__":
    import rust_story_studio as RIG

    CATS.mkdir(parents=True, exist_ok=True)
    studio = RIG.Studio(P.SHELF / "home")
    for look in LOOKS.values():
        studio.ask(f"cats {look} {CATS}/{look}.ppm")
    studio.close()
    print(CATS)
