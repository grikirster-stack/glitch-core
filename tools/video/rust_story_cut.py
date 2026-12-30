"""Монтажный лист прохождения «Кто стучит из-под земли?» (docs/video_rust_story.md).

    python3 tools/video/rust_story_cut.py             # что и когда: главы, реплики, где голоса мешают друг другу
    python3 tools/video/rust_story_cut.py tall        # то же для вертикального ролика

Фильм — это куски (дубль, доска улик, титр, заставка) подряд и накладки поверх них. Реплики стоят в дневниках дублей
метками `say:`, поэтому лист знает, где звучит голос, и переснятый дубль сам сдвигает звук, подписи и субтитры.
Кадры дублей названы метками («answered») или номерами; кадры фильма отдаёт `кусок.on(метка)`.
"""
import functools
import json
import sys
import wave

import rust_story_board as B
import rust_story_lines as L
import rust_story_pixel as P

VOICE = P.SHELF / "voice"
ACT_TAIL = 26                    # столько кадров котик ещё держит позу после реплики

# Где стоит вебка на холсте 640×360 точек: центр и крупность.
PLACES = {
    "corner": (568, 317, 1.0), "big": (320, 176, 3.0), "right": (497, 224, 1.8), "half": (481, 180, 2.15),
    "top": (563, 48, 0.95), "left": (74, 317, 1.0), "off": (568, 420, 1.0),
    "roof": (180, 104, 8 / 3),           # вертикальный холст 360×640: вебка сверху во всю ширину
}

HOW = {
    "bell": "ВЕЧЕРОМ ЗВОНИ|В КОЛОКОЛЬЧИК|ПОД БОЛЬШИМ ДЕРЕВОМ.|РИТМ ЛЮБОЙ: СНИЗУ|ОБЯЗАТЕЛЬНО ПОВТОРЯТ",
    "sprout": "РОСТКУ НУЖЕН СВЕТ.|ГОРЕЛКА И УГОЛЬ ДАЮТ|КРАСНЫЙ ЛУЧ, ПРАВАЯ|КНОПКА ЕГО ПОВОРАЧИВАЕТ",
    "paw": "ВЕЧЕРОМ НА ОЗЕРЕ|ПОКАЖИ ЛАПЕ ЛЕПЕСТОК,|ПОСЛУШАЙ ТРИ НОТЫ|И СПОЙ ИХ КЛАВИШЕЙ E",
    "letters": "ПИСЬМА СЕМЁРКИ ЛЕЖАТ|В ТЕРМИНАЛАХ: ПО ОДНОМУ|В КАЖДОМ КРАЮ. ДЕРЖИ E",
    "signal": "ЗАПУСТИ РАДУЖНОЕ ЯДРО|И ПРОДЕРЖИСЬ РЯДОМ|90 СЕКУНД. ТЕНИ БУДУТ|МЕШАТЬ",
    "name": "НА КАРТЕ КОТОЛЁТА|ЗВЕЗДЕ ДАЮТ ИМЯ:|ТРИ СЛОГА ИЗ СЕМИ",
    "search": "ИЩИ НА СЛУХ: ЧЕМ|БЛИЖЕ ДРУГ, ТЕМ|ГРОМЧЕ СТУК",
}
SYLLABLES = ["ЛУ", "НА", "МИ", "РА", "МУР", "ЛЯ", "ВИ"]
TONES = [(255, 96, 96), (92, 226, 130), (96, 160, 255), (255, 214, 92), (110, 230, 236), (226, 120, 240), (240, 240, 250)]
STARS = [("ЗАРЯ", 0), ("РАДУГА", 1), ("КОМЕТА", 2), ("ФОНАРИК", 3), ("ИСКРА", 4), ("ВЕТЕРОК", 5), ("ПЁРЫШКО", 6)]

# Кто пишет из какого края: (край, голос автора, наряд, что в подписи).
PLACES_ROUND = [
    ("snow", "lamp", "snow", "СНЕГ"), ("mushroom", "healer", "mushroom", "ГРИБНОЙ ЛЕС"), ("city", "maker", "city", "ГОРОД"),
    ("mountains", "flyer", "mountains", "ГОРЫ"), ("hell", "ringer", "hell", "АДСКИЙ КРАЙ"), ("forest", "leader", "forest", "ЁЛОЧНЫЙ ЛЕС"),
    ("bones", "miner", "bones", "КОСТЯНОЙ КРАЙ"),
]


# ------------------------------------------------------------------ ДНЕВНИК ДУБЛЯ
class Diary:
    """Метки и покадровые строки дубля."""

    def __init__(self, take):
        self.marks, self.rows = [], {}
        for line in (P.RAW / f"{take}.jsonl").read_text(encoding="utf-8").splitlines():
            row = json.loads(line)
            if "mark" in row:
                self.marks.append((row["f"], row["mark"]))
            else:
                self.rows[row["f"]] = row

    def at(self, mark, after=0):
        for frame, name in self.marks:
            if name == mark and frame >= after:
                return frame
        raise KeyError(mark)


@functools.lru_cache(maxsize=None)
def diary(take):
    return Diary(take)


@functools.lru_cache(maxsize=None)
def spoken(key):
    """Сколько кадров звучит реплика."""
    path = VOICE / f"{key}.wav"
    with wave.open(str(path)) as sound:
        return round(sound.getnframes() / sound.getframerate() * P.FPS)


# ------------------------------------------------------------------ КУСОК ДУБЛЯ
class Shot:
    """Кадры first…last дубля, сыгранные со скоростью speed. look — [(кадр дубля, x, y, крупность)]."""

    kind = "take"

    def __init__(self, cut, take, first, last, speed, look, loud):
        self.cut, self.take, self.first, self.last, self.speed, self.loud = cut, take, first, last, speed, loud
        self.start, self.frames = cut.now, max(1, round((last - first) / speed))
        self.end = self.start + self.frames
        self.look = [(self.frame(f), x, y, zoom) for f, x, y, zoom in look or [(first, P.W / 2, P.H / 2, 1)]]

    def frame(self, mark):
        """Кадр дубля по метке."""
        return mark if isinstance(mark, (int, float)) else diary(self.take).at(mark, self.first)

    def on(self, mark, shift=0):
        """Кадр фильма, на котором стоит кадр или метка дубля."""
        return self.start + round((self.frame(mark) - self.first) / self.speed) + shift

    def raw(self, now):
        """Кадр дубля на кадре фильма now."""
        return max(self.first, min(self.last - 1, self.first + int((now - self.start) * self.speed + 1e-6)))

    def eye(self, now):
        """Куда смотрит камера монтажа: (x, y, крупность) в точках кадра игры, края кадра не пересечь."""
        f = self.first + (now - self.start) * self.speed
        x, y, zoom = self.look[0][1:]
        for (f0, *a), (f1, *b) in zip(self.look, self.look[1:]):
            if f >= f1:
                x, y, zoom = b
            elif f > f0:
                k = P.ease((f - f0) / (f1 - f0))
                x, y = P.between(a[0], b[0], k), P.between(a[1], b[1], k)
                zoom = a[2] * (b[2] / a[2]) ** k
        wide, high = (side / zoom for side in self.cut.window[2:])
        x = min(max(x, wide / 2), P.W - wide / 2) if wide <= P.W else P.W / 2
        y = min(max(y, high / 2), P.H - high / 2) if high <= P.H else P.H / 2
        return x, y, zoom

    def spot(self, now, x, y):
        """Точка кадра игры → точка холста."""
        cx, cy, zoom = self.eye(now)
        left, top, wide, high = self.cut.window
        return left + wide / 2 + (x - cx) * zoom, top + high / 2 + (y - cy) * zoom

    def world(self, now, x, y):
        """Место в мире игры → точка холста."""
        cam = diary(self.take).rows[self.raw(now)]["cam"]
        return self.spot(now, (x - cam[0]) * cam[2], (y - cam[1]) * cam[2])


class Insert:
    """Кусок, который рисует монтаж: доска, титр, заставка, концовка."""

    def __init__(self, cut, kind, frames, about):
        self.cut, self.kind, self.frames, self.about = cut, kind, frames, about
        self.start, self.end = cut.now, cut.now + frames
        self.loud = 0.0


# ------------------------------------------------------------------ ЛИСТ
class Cut:
    """Куски, реплики, накладки, места вебки и вид комнаты."""

    def __init__(self, name, window):
        self.name, self.window = name, window
        self.now = 0
        self.pieces, self.voices, self.events = [], [], []
        self.places, self.moods, self.chapters = [], [], []
        self.board = {"photos": [], "thread": [], "versions": [0], "clues": [], "face": None}
        self.clock = 0                  # сколько кадров доска уже была в кадре

    def shot(self, take, first, last, speed=1.0, look=None, mute=(), loud=1.0):
        """Кусок дубля. mute — чьи метки реплик пропустить (их ставят руками); loud — громкость звуков игры."""
        book = diary(take)
        first = first if isinstance(first, int) else book.at(first)
        last = last if isinstance(last, int) else book.at(last, first)
        piece = Shot(self, take, first, last, speed, look, loud if speed == 1 else 0.0)
        self.pieces.append(piece)
        self.now = piece.end
        for frame, mark in book.marks:
            if mark.startswith("say:") and first <= frame < last and mark[4:] not in mute:
                self.say(mark[4:], piece.on(frame))
        return piece

    def insert(self, kind, frames, **about):
        piece = Insert(self, kind, frames, about)
        self.pieces.append(piece)
        self.now = piece.end
        return piece

    def panel(self, frames):
        """Доска улик: её часы идут, только пока она в кадре."""
        piece = self.insert("board", frames, clock=self.clock)
        self.clock += frames
        return piece

    def pin(self, kind, at, frames=34):
        """Событие на доске в кадр фильма at; frames — за сколько протянется отрезок нитки."""
        piece = next(one for one in self.pieces if one.kind == "board" and one.start <= at < one.end)
        clock = piece.about["clock"] + at - piece.start
        if kind == "face":
            self.board["face"] = clock
        elif kind == "thread":
            self.board["thread"].append((clock, clock + frames))
        else:
            self.board[kind].append(clock)

    def say(self, key, at):
        self.voices.append((at, key))
        return at + spoken(key)

    def put(self, kind, at, frames, **about):
        """Накладка: видна с кадра at, frames кадров."""
        self.events.append({"kind": kind, "at": at, "frames": frames, **about})

    def hurry(self, piece, skip=0, text=None, **about):
        """Значок перемотки на куске piece, с его кадра skip: число — настоящая скорость куска."""
        self.put("fast", piece.start + skip, piece.frames - skip, text=text or f"×{piece.speed:.0f}", **about)

    def web(self, place, at=None):
        self.places.append((self.now if at is None else at, place))

    def mood(self, at=None, **changes):
        self.moods.append((self.now if at is None else at, changes))

    def chapter(self, name, at=None, plate=True, y=99):
        at = self.now if at is None else at
        self.chapters.append((at, name))
        if plate:
            self.put("title", at + 10, 132, text=name.upper(), y=y)

    def iris(self, out, into=None, at=None, half=15):
        """Кошачья диафрагма на стыке: закрывается на точке out, открывается из точки into (без неё — из середины окна игры)."""
        left, top, wide, high = self.window
        at = self.now if at is None else at
        self.put("iris", at - half, 2 * half, out=out, into=into or (left + wide / 2, top + high / 2))

    # -------------------------------------------------------------- ЧТО СЕЙЧАС
    def piece(self, now):
        return next(one for one in self.pieces if one.start <= now < one.end)

    def ready(self):
        """Всё расставлено: упорядочить."""
        self.voices.sort()
        self.events.sort(key=lambda one: one["at"])
        self.places.sort(key=lambda one: one[0])
        self.moods.sort(key=lambda one: one[0])
        self.total = self.now
        return self

    def clashes(self):
        """Реплики, которые налезают друг на друга или на конец ролика."""
        rows = [(at, at + spoken(key), key) for at, key in self.voices]
        out = [(a[2], b[2], round((a[1] - b[0]) / P.FPS, 2)) for a, b in zip(rows, rows[1:]) if b[0] < a[1] - 3]
        return out + [(row[2], "конец", 0) for row in rows if row[1] > self.total]


# ------------------------------------------------------------------ ПОЛНЫЙ РОЛИК
def wide():
    cut = Cut("wide", (0, 0, P.W, P.H))
    cut.mood(wear="own", late=0.45, cookies=7, ball=False)
    cut.web("corner")

    # ---- Крючок: лапа из озера.
    cut.chapters.append((0, "Из озера торчит лапа"))
    hook = cut.shot("hook", 0, 484, look=[(8, 320, 180, 1.2), (130, 272, 172, 2), (285, 272, 172, 2), (480, 244, 160, 2.6)])
    cut.put("vignette", hook.start, hook.frames, power=0.55)
    cut.web("off", hook.end - 22)
    cut.iris(hook.spot(hook.end - 1, 238, 160), (320, 170))
    name = cut.insert("title", 176, hits=(44, 62, 80))
    cut.put("beats", name.start, name.frames, hits=[(name.start + t, power) for t, power in zip(name.about["hits"], (1, 1, 2))])
    cut.insert("intro", 360)

    # ---- Меню: кто играет и что ищем.
    cut.chapters.append((cut.now, "Кто играет"))
    cut.web("big")
    cut.mood(late=0.0)
    menu = cut.shot("menu", 0, 1796, look=[(850, 320, 180, 1), (905, 205, 147, 2), (1500, 205, 147, 2), (1540, 320, 180, 1)])
    cut.web("corner", menu.on(200))
    cut.put("dim", menu.start, 206, power=0.62)
    cut.put("crab", menu.on("say:m02", 52), 236)
    knock = menu.on("say:m04", 116)
    cut.put("words", knock, 110, shot=menu, rows=[(0, "ТУК", 150, 318), (14, "ТУК", 246, 310), (28, "ТУ-У-УК", 380, 318)], size=4, color=P.YEL)
    cut.put("beats", knock, 60, hits=[(knock, 1), (knock + 14, 1), (knock + 28, 2)])
    cut.put("mouse", menu.on(880), menu.end - menu.on(880) - 60, shot=menu)
    cut.put("tag", menu.on("coal", 34), 120, shot=menu, text="ЭТО КИР", x=205, y=77, color="kir")
    cut.put("tag", menu.on("lavender", 4), 130, shot=menu, text="ЭТО ТИМ", x=205, y=77, color="tim")

    # ---- День первый.
    cut.iris((320, 200), (300, 150))
    cut.chapter("День первый")
    tree = cut.shot("first_day", 0, 671, look=[(500, 320, 180, 1), (670, 330, 185, 1.12)])
    cut.put("place", tree.on("say:a02", 104), 128, text="МУРРА", sub="ПЛАНЕТА КОТИКОВ")
    cut.shot("first_day", 731, 1149, look=[(731, 320, 180, 1)])

    # ---- Вечер: стук.
    cut.iris((320, 180), (320, 190))
    cut.chapter("Кто стучит?")
    cut.mood(late=0.5, cookies=6)
    bell = cut.shot("evening", 0, 515, look=[(110, 320, 180, 1), (200, 341, 208, 1.5), (515, 342, 208, 1.55)])
    ding = [(0, "ДЗЫНЬ", 5080, 668), (28, "ДЗЫНЬ", 5150, 660), (56, "ДЗЫ-Ы-ЫНЬ", 5112, 636)]
    cut.put("words", bell.on(126), 130, shot=bell, rows=ding, size=2, world=True, color=P.YEL)
    cut.shot("evening", 517, 772, look=[(517, 300, 148, 2), (772, 300, 142, 2.15)])
    ask = cut.shot("evening", 782, 1191, look=[(782, 320, 200, 1.5), (900, 320, 200, 1.5), (960, 320, 180, 1)])
    cut.put("how", ask.on("say:b05", 6), 330, text=HOW["bell"])
    presses = [(ask.on(1129), 9), (ask.on(1143), 9), (ask.on(1158), 26)]
    cut.put("keys", ask.on("say:b05", 8), ask.end - ask.on("say:b05", 8) + 30, hits=presses, preview=ask.on("say:b05", 8))
    hush = cut.shot("evening", 1191, 1237, speed=46 / 140, look=[(1191, 320, 180, 1), (1237, 322, 215, 1.6)])
    cut.say("b06", hush.start + 8)
    reply = cut.shot("evening", 1237, 1882, look=[(1237, 322, 215, 1.6), (1400, 324, 232, 2), (1476, 324, 232, 2), (1500, 320, 190, 1.35),
                                                  (1700, 320, 190, 1.35), (1760, 320, 180, 1)], mute=("b06",))
    tuk = [(0, "ТУК", 262, 262), (14, "ТУК", 316, 268), (28, "ТУ-У-УК", 392, 260)]
    cut.put("words", reply.on(1239), 100, shot=reply, rows=tuk, size=2)
    own = [(0, "ТУК", 250, 262), (28, "ТУК", 306, 268), (56, "ТУ-У-У-УК", 396, 260)]
    cut.put("words", reply.on(1344), 130, shot=reply, rows=own, size=2)
    first, second = ([(reply.on(f), 1 if n < 2 else 2) for n, f in enumerate(row)] for row in ((1239, 1253, 1267), (1344, 1372, 1400)))
    cut.put("beats", reply.on(1239), 200, hits=first + second)
    cut.put("act", reply.on(1239), 236, acts={"kir": "scared", "tim": "wow"})
    cut.put("flash", reply.on("say:b07"), 12, power=0.55)
    silly = cut.shot("evening", 1882, 2566, look=[(2020, 320, 180, 1), (2075, 322, 212, 1.6), (2170, 322, 212, 1.6), (2230, 320, 165, 1.8),
                                                  (2330, 320, 170, 1.8), (2395, 320, 180, 1.0)])
    taps = (1888, 1900, 1912, 1924, 1952, 1964, 1976, 2004)
    cut.put("keys", silly.start, silly.on(2050) - silly.start, hits=[(silly.on(f), 7) for f in taps])
    answers = (2027, 2040, 2051, 2063, 2091, 2104, 2115, 2143)
    places = [(236, 272), (290, 272), (344, 272), (398, 272), (263, 246), (317, 246), (371, 246), (320, 220)]
    cut.put("words", silly.on(2027), 190, shot=silly, rows=[(f - 2027, "ТУК", x, y) for f, (x, y) in zip(answers, places)], size=2)
    cut.put("beats", silly.on(2027), 150, hits=[(silly.on(f), 1) for f in answers])
    cut.put("stamp", silly.on("say:b12", 74), silly.end - silly.on("say:b12", 74), number=1, text="САНТЕХНИК")

    # ---- Опрос свидетелей.
    cut.iris((320, 180), (200, 170))
    cut.chapter("Опрос свидетелей")
    cut.mood(late=0.0, cookies=5)
    granny = cut.shot("folk", 0, 592, look=[(110, 320, 180, 1), (186, 326, 150, 2), (592, 326, 146, 2.1)])
    smith = cut.shot("folk", 676, 1218, look=[(676, 326, 150, 2), (1218, 326, 146, 2.1)])
    scout = cut.shot("folk", 1334, 1721, look=[(1334, 284, 150, 2), (1721, 284, 146, 2.1)])
    star = cut.shot("folk", 1806, 2077, look=[(1806, 326, 150, 2), (2077, 326, 146, 2.1)])
    zel = cut.shot("folk", 2117, 3207, look=[(2117, 320, 180, 1), (2170, 345, 165, 1.5), (2300, 345, 165, 1.5), (2372, 326, 150, 2),
                                             (2740, 326, 148, 2.08), (2960, 326, 160, 1.5), (3190, 326, 160, 1.5)])
    notes = [(granny.on("say:c02", 4), "СЕМЬ КОТИКОВ ЕГО ИЩУТ"), (smith.on("say:c03", 4), "ТРУБЫ НЕ МУРЧАТ"),
             (scout.on("say:c13", 330), "СТУЧИТ РОВНО, КАК СЕРДЦЕ"), (star.on("say:c14", 190), "ПУСТОЕ МЕСТО СРЕДИ ЗВЁЗД"),
             (zel.on("say:c05", 6), "ЕМУ НУЖЕН ДРУГ")]
    cut.put("notes", notes[0][0], zel.end - notes[0][0] - 10, rows=notes)
    cut.put("poster", zel.on("say:c04", 60), 196)
    cut.put("ring", zel.on("say:c04", 66), 100, shot=zel, x=339, y=173, r=17)
    cut.put("act", zel.on("say:c04"), 60, acts={"kir": "jump"})

    # ---- Подарок снизу.
    cut.iris((330, 180), (250, 186))
    cut.chapter("Подарок снизу")
    cut.mood(late=0.05, cookies=5)
    gift = cut.shot("gift", 0, 392, look=[(0, 285, 180, 1.25), (40, 300, 185, 1.3), (110, 340, 205, 1.4), (392, 341, 205, 1.4)])
    cut.put("ring", gift.on(16), 46, shot=gift, x=5117, y=690, r=16, world=True)
    radio = cut.shot("gift", 452, 1456, look=[(452, 380, 170, 1.4), (560, 400, 160, 1.7), (660, 400, 165, 1.8), (715, 232, 165, 2), (940, 232, 165, 2),
                                                 (985, 372, 165, 2), (1180, 372, 165, 2), (1212, 236, 165, 2), (1456, 242, 165, 2.05)])
    cut.put("tag", radio.on("say:e01", 84), 88, shot=radio, text="ТИМ", x=5356, y=704, color="tim", world=True, under=True)
    cut.put("tag", radio.on("say:e01", 100), 72, shot=radio, text="КИР", x=5463, y=704, color="kir", world=True, under=True)
    cut.put("tag", radio.on("say:e04", 104), 84, shot=radio, text="ДИРЕКТОР", x=5463, y=704, color="kir", world=True, under=True)
    plant = cut.shot("gift", 1456, 2002, look=[(1456, 320, 175, 1), (1790, 330, 180, 1), (1830, 320, 172, 1.45), (1895, 320, 172, 1.45), (1950, 315, 188, 1.65),
                                                  (2002, 315, 185, 1.7)])
    cut.put("how", plant.on("say:d03", 10), 320, text=HOW["sprout"], y=245)
    grow = cut.shot("gift", 2017, 2341, look=[(2017, 290, 185, 1.7), (2231, 270, 180, 2.2), (2341, 262, 178, 2.3)])
    pick = cut.shot("gift", 2341, 2581, look=[(2341, 300, 180, 2), (2400, 304, 182, 1.9), (2455, 341, 200, 1.4), (2581, 341, 200, 1.36)])

    # ---- Лапа.
    cut.iris((320, 190), (320, 180))
    cut.chapter("Лапа из озера")
    cut.mood(late=0.5, cookies=4)
    cut.shot("lake", 0, 208)
    cut.shot("lake", 208, 700, look=[(208, 320, 180, 1), (300, 320, 185, 1.4), (420, 320, 200, 1.5), (650, 320, 190, 1.25), (690, 320, 180, 1)],
             mute=("f03",))
    sink = cut.shot("lake", 700, 948, look=[(700, 320, 180, 1)])
    cut.say("f03", sink.start - 8)
    cut.put("ring", sink.on(712), 112, shot=sink, x=320, y=317, r=0, box=(146, 13))
    paw = cut.shot("lake", 1018, 2300, look=[(1040, 320, 180, 1), (1110, 296, 165, 1.8), (1300, 292, 158, 2.4), (1600, 292, 158, 2.5),
                                             (1660, 300, 165, 1.8), (1930, 310, 165, 1.8), (1960, 420, 140, 1.9), (2085, 430, 136, 2),
                                             (2180, 370, 150, 1.5), (2300, 350, 165, 1.35)])
    cut.put("vignette", paw.on(1070), paw.on(1740) - paw.on(1070), power=0.45)
    cut.put("how", paw.on("say:f08", 4), 290, text=HOW["paw"], y=150)
    cut.put("words", paw.on(1865), 84, shot=paw, rows=[(0, "ЛУ", 240, 104), (14, "ЛУ", 290, 92), (28, "ЛУ", 340, 104)], size=3, color=TONES[0])

    # ---- Семь имён.
    cut.iris((330, 180), (300, 160))
    cut.chapter("Семь имён", y=60)
    cut.mood(late=0.55, cookies=4)
    sung = [("naluna", 60, 331), ("minami", 391, 582), ("ramira", 642, 804), ("murramur", 864, 1088), ("lyamurlya", 1148, 1341), ("vilyavi", 1401, 1580)]
    counted = [(cut.now, 1)]
    born = {0: (405, 133), 2: (434, 93), 3: (486, 95), 4: (382, 93), 5: (538, 98)}   # домик второго имени спрятан за сакурой
    for n, (word, first, last) in enumerate(sung):
        far = (385, 145, 1.8) if n < 4 else (370, 145, 1.65)
        piece = cut.shot("names", first, last, look=[(first, *far), (last, far[0] + 2, far[1] - 1, far[2] + 0.06)])
        counted.append((piece.on(f"mask{n}", 16), n + 2))
        parts = L.CHOIR[word][2].rstrip("!").upper().split("-")
        tone = [TONES[SYLLABLES.index(part)] for part in parts]
        rows = [(k * 16, part, 268 + 52 * k, 262) for k, part in enumerate(parts)]
        cut.put("words", piece.on(f"say:{word}", 4), 78, shot=piece, rows=rows, size=3, tones=tone)
        if n in born:
            cut.put("ring", piece.on(f"mask{n}", 16), 40, shot=piece, x=born[n][0], y=born[n][1], r=24)
    seven = cut.shot("names", 1640, 2080, look=[(1640, 370, 145, 1.65), (1700, 370, 145, 1.65), (1786, 340, 155, 1.7), (1860, 288, 164, 2.6),
                                               (2080, 288, 160, 2.8)])
    cut.put("beads", counted[0][0] + 20, seven.on("say:g03") - counted[0][0] - 24, rows=counted)
    cut.put("vignette", seven.on("say:g03"), seven.end - seven.on("say:g03"), power=0.5)

    # ---- Котолёт.
    cut.iris((330, 170), (330, 150))
    cut.chapter("Полетели!")
    cut.mood(late=0.1, cookies=3)
    cut.shot("flight", 0, 240, look=[(0, 330, 170, 1.15), (240, 330, 165, 1.45)])
    cabin = cut.shot("flight", 240, 443, look=[(240, 375, 160, 2), (283, 375, 160, 2), (345, 246, 160, 2), (410, 246, 160, 2), (443, 313, 182, 1.8)])
    cut.put("act", cabin.on(410), 60, acts={"kir": "grab"})
    cut.hurry(cut.shot("flight", 443, 799, speed=2.6, look=[(443, 313, 182, 1.8)]))
    down = cut.shot("flight", 799, 1031, speed=60 / 32.4, look=[(799, 313, 182, 1.8), (1031, 315, 182, 1.85)], mute=("count",))
    cut.say("count", down.on(851, -1))
    cut.put("tick", down.on(851), 90, hits=[down.on(f) for f in (851, 911, 971)])
    space = cut.shot("flight", 1031, 1513, look=[(1031, 312, 165, 1.6), (1100, 320, 180, 1), (1343, 320, 180, 1.15),
                                                (1393, 320, 180, 1.15), (1513, 320, 175, 1)])
    cut.put("beats", space.start, 40, hits=[(space.start, 3)])

    # ---- Семь писем и доска улик.
    cut.iris((320, 160), (300, 170))
    letters(cut)

    # ---- Разгадка.
    cut.chapter("Кто она на самом деле", plate=False)
    truth = cut.shot("truth", 62, 1441, look=[(62, 175, 178, 1.12), (75, 175, 178, 1.12), (130, 320, 180, 1), (360, 320, 180, 1), (800, 320, 180, 1)])
    cut.web("off", truth.start)
    cut.web("half", truth.on("say:k02", -16))
    cut.mood(at=truth.on("say:k02", -16), wear="own")
    cut.put("act", truth.on("say:k11", 150), 140, acts={"kir": "scared", "tim": "wow"})
    cut.put("stamp", truth.on("say:k03", 128), 150, number=5, text="МЫ НА КОМ-ТО|СТОИМ!", right=True, x=172, y=250)
    cut.put("heart", truth.on("say:k05", 118), 300, x=175, y=183)
    cut.put("beats", truth.on("say:k05", 118), 300, hits=[(truth.on("say:k05", 118 + 46 * k), 0) for k in range(6)])

    # ---- Перекличка.
    cut.iris((175, 180), (330, 180))
    cut.web("corner")
    cut.chapter("Перекличка")
    cut.mood(late=0.75, cookies=2, wear="own")
    night = cut.shot("rollcall", 0, 236)
    cut.put("how", night.on("say:l01", 20), 330, text=HOW["signal"], y=128)
    beam = cut.shot("rollcall", 398, 729, speed=1.5, look=[(398, 330, 170, 1.0), (460, 335, 160, 1.3), (729, 335, 155, 1.5)], mute=("l02",))
    cut.say("l02", beam.start + 14)
    cut.hurry(beam, text="90 СЕКУНД")            # держать надо полторы минуты, в дубле ожидание сокращено
    cut.shot("rollcall", 729, 806, look=[(729, 335, 155, 1.5), (806, 338, 145, 1.8)])
    calls = cut.shot("rollcall", 880, 1480, look=[(880, 342, 140, 1.85), (1480, 342, 138, 2)])
    names = [(calls.on(f), n) for n, f in enumerate((923, 993, 1061, 1185, 1253, 1323, 1391))]
    sung = cut.shot("rollcall", 1600, 2560, look=[(1600, 342, 138, 2), (1671, 344, 132, 2.3), (1900, 344, 132, 2.3), (2040, 342, 138, 2),
                                                 (2230, 342, 138, 2), (2330, 330, 160, 1.4), (2560, 320, 175, 1.1)])
    cut.put("roll", names[0][0] - 8, sung.on("say:l04") - names[0][0], rows=names)

    # ---- Точка сбора.
    cut.iris((330, 170), (175, 180))
    cut.chapter("Точка сбора", y=300)
    cut.mood(late=0.8, cookies=2)
    cut.web("off", cut.now)
    answer = cut.shot("meeting", 60, 462, look=[(60, 200, 180, 1.2), (216, 200, 180, 1.2), (222, 320, 180, 1), (462, 175, 185, 1.25)])
    cut.put("mouse", answer.on(120), answer.end - answer.on(120), shot=answer)
    grove = cut.shot("meeting", 462, 1080, look=[(462, 320, 180, 1), (760, 320, 180, 1), (850, 330, 166, 2), (912, 330, 166, 2), (980, 320, 180, 1)],
                     mute=("n01",))
    cut.say("n01", grove.on("say:n01", 14))
    cut.web("top", grove.on("say:n01", -10))
    cut.web("off", grove.on("say:n01", 160))
    cut.shot("meeting", 1080, 1393, look=[(1080, 320, 180, 1), (1190, 320, 180, 1), (1260, 345, 150, 1.7), (1393, 345, 150, 1.75)])
    cut.shot("meeting", 1393, 1616, look=[(1393, 320, 180, 1), (1480, 320, 180, 1), (1550, 190, 150, 1.7), (1616, 188, 150, 1.75)])
    plant = cut.shot("meeting", 1616, 2208, look=[(1616, 320, 180, 1), (1640, 320, 180, 1), (1700, 340, 156, 1.8),
                                                 (2050, 340, 156, 1.8), (2088, 320, 180, 1), (2208, 320, 180, 1)])
    knocks = [(0, "ТУК", 236, 72), (27, "ТУК", 320, 62), (55, "ТУ-У-УК", 414, 72)]
    cut.put("words", plant.on(2089), 118, shot=plant, rows=knocks, size=3, color=P.TEAL)
    cut.put("beats", plant.on(2089), 90, hits=[(plant.on(2089), 1), (plant.on(2116), 1), (plant.on(2144), 2)])
    heard = cut.shot("meeting", 2300, 2731, look=[(2300, 320, 180, 1), (2360, 320, 180, 1), (2430, 340, 150, 1.7), (2560, 340, 150, 1.7), (2600, 320, 180, 1)])
    cut.web("top", heard.on("say:n03", -14))
    cut.put("flash", heard.on("say:n03"), 10, power=0.4)

    # ---- Звезда.
    cut.iris((330, 180), (420, 180))
    cut.web("corner", cut.now)
    cut.chapter("Звезда без имени")
    cut.mood(late=0.9, cookies=1)
    star = cut.shot("star_knock", 0, 579, look=[(0, 320, 180, 1), (200, 320, 180, 1), (300, 290, 130, 1.5), (430, 275, 110, 2.2), (579, 275, 108, 2.4)])
    cut.put("keys", star.on(196), 74, hits=[(star.on(213), 9), (star.on(227), 9), (star.on(241), 26)])
    cut.put("ring", star.on(318), 116, shot=star, x=267.5, y=86, r=13)
    naming = cut.shot("star_name", 60, 1014, look=[(60, 200, 180, 1.15), (110, 320, 180, 1)])
    cut.iris((275, 100), (200, 180), at=naming.start, half=10)
    cut.put("mouse", naming.on(80), naming.on(860) - naming.on(80), shot=naming)
    cut.put("how", naming.on("say:o03", 40), 230, text=HOW["name"], x=336, y=212)
    cut.web("right", naming.on(500))
    cut.web("corner", naming.on(980))
    cut.put("flash", naming.on(829), 12, power=0.5)
    cut.put("beats", naming.on(829), 30, hits=[(naming.on(829), 2)])

    # ---- Полёт к звезде Ми-ми-ми.
    cut.chapter("Планета Ми-ми-ми", plate=False)
    wait = cut.shot("star_flight", 0, 500, speed=3.4, look=[(0, 336, 178, 1.7)])
    cut.hurry(wait, 10)
    fly = cut.shot("star_flight", 500, 1112, look=[(500, 336, 178, 1.7), (600, 336, 178, 1.7), (680, 320, 180, 1), (1112, 320, 170, 1.2)])
    cut.put("beats", fly.on(620), 40, hits=[(fly.on(620), 3)])
    search = cut.shot("star_land", 0, 532, look=[(0, 320, 170, 1.15), (170, 320, 180, 1), (300, 320, 180, 1), (346, 320, 190, 1.5), (532, 320, 190, 1.4)])
    cut.mood(late=0.92, wear="own")
    cut.put("title", search.start + 12, 128, text="НА СЛУХ!", y=99)
    cut.put("how", search.start + 44, 268, text=HOW["search"], y=128)
    cut.put("beats", search.on(345), 24, hits=[(search.on(345), 3)])
    cut.hurry(cut.shot("star_land", 532, 1010, speed=1.7))
    friend = cut.shot("star_land", 1085, 1741, look=[(1085, 350, 165, 1.5), (1200, 350, 160, 2), (1741, 350, 160, 2.1)])
    ball = cut.shot("star_land", 2140, 2520, look=[(2140, 345, 160, 2), (2520, 345, 156, 2.15)], mute=("o23", "o13"))
    cut.say("o23", ball.start + 6)
    cut.put("yarn", ball.start + 100, 240, x=64, y=300)
    look = cut.panel(136)
    cut.say("o13", look.start + 6)
    cut.mood(at=look.start + 40, ball=False)
    cut.put("ring", look.start + 50, 78, shot=None, x=163, y=226, r=19)
    cut.put("words", look.start + 58, 74, rows=[(0, "ТУТ БЫЛ КЛУБОК!", 262, 262)], size=2, color=P.YEL)
    cut.put("act", friend.on("apple", 4), 40, acts={"kir": "love"})
    cut.shot("star_land", 2712, 3021, look=[(2712, 345, 160, 2.1), (3021, 345, 158, 2.2)])

    # ---- Колокольчик и утренний театр.
    cut.iris((345, 180), (320, 180))
    cut.chapter("Кукольный театр", at=cut.now + 330, plate=False)
    cut.mood(late=0.6, cookies=1, wear="own")
    hang = cut.shot("bell", 24, 392, look=[(24, 320, 180, 1), (130, 350, 150, 1.6), (392, 356, 140, 2)])
    cut.put("words", hang.on(143), 90, shot=hang, rows=[(0, "ДЗЫНЬ", 392, 110)], size=2, color=P.TEAL)
    cut.iris((356, 140), (230, 160))
    theater(cut)

    # ---- Финал.
    cut.iris((320, 180), (285, 90))
    cut.chapter("Ушки на небе")
    cut.mood(late=1.0, cookies=0)
    home = cut.shot("final", 0, 2690, look=[(40, 320, 180, 1), (130, 292, 92, 2), (320, 292, 92, 2.2), (420, 300, 170, 1),
                                           (745, 300, 170, 1), (820, 288, 95, 2), (1340, 288, 95, 2.1), (1400, 320, 180, 1)])
    cut.put("sky", home.on("say:r00", 70), 178, shot=home)
    cut.put("wheel", home.on("say:r03", 118), home.on("say:r04", 300) - home.on("say:r03", 118))
    cut.web("big", home.on("say:r05", -12))
    cut.put("dim", home.on("say:r05", -12), home.end - home.on("say:r05", -12), power=0.6)
    like = home.on("say:r06")
    cut.put("like", like - 6, home.on(2116) - like - 10, hits=[like + 100, like + 126, like + 154], start=like)
    raps = [home.on("door", k) for k in (0, 16, 32, 78, 94, 110)]
    cut.put("door", raps[0], home.end - raps[0], hits=raps, opened=home.on("say:r11", -12), mum=home.on("say:r11", -4))
    cut.put("beats", raps[0], 130, hits=[(at, 1) for at in raps])
    cut.put("stamp", home.on("say:r09", 50), home.end - home.on("say:r09", 50) + 10, number=6, text="МАМА!", right=True, x=66, y=176)
    cut.insert("outro", 560)
    cut.web("off", home.end + 2)
    cut.chapters.append((home.end, "До встречи!"))
    return cut.ready()


def letters(cut):
    """Семь писем: край, письмо, доска."""
    cut.chapter("Семь писем", plate=False)
    cut.mood(late=0.15, cookies=3, ball=True)
    board = cut.panel(268)
    cut.say("j00", board.start + 8)
    cut.put("title", board.start + 4, 128, text="СЕМЬ ПИСЕМ", y=318, x=14)
    talk = [("j01",), ("j02",), ("j03",), ("j04", "j05"), ("j06", "j07"), ("j08", "j09"), ("j10", "j18")]
    guess = {"j01": 90, "j02": 62, "j03": 0, "j04": 68}
    papers = [(281, 703), (994, 1393), (1684, 2101), (2392, 3246), (3537, 3965), (4256, 4802), (5093, 5431)]
    leave = [70, 783, 1473, 2181, 3326, 4045, 4882]
    for n, ((place, author, wear, _title), (first, last), away) in enumerate(zip(PLACES_ROUND, papers, leave)):
        cut.mood(wear=wear, late=0.15 + 0.07 * n, cookies=3 if n < 3 else 2)
        travel = cut.shot("letters", away, first, speed=3.4, look=[(away, 320, 150, 1.25), (first, 320, 160, 1.5)])
        cut.put("region", travel.start + 4, 104, number=n + 1, text=_title)
        look = [(first, 320, 160, 1.5), (first + 50, 321, 165, 2), (last, 321, 163, 2.05)]
        if place == "mountains":
            look = [(first, 320, 160, 1.5), (first + 50, 321, 165, 2), (first + 236, 321, 165, 2), (first + 300, 320, 180, 1), (last, 320, 180, 1)]
        paper = cut.shot("letters", first, last - 8, look=look, loud=0.35)
        cut.put("portrait", paper.start + 10, paper.frames - 16, author=author, wear=wear, voice=paper.on(first))
        if n == 0:
            cut.put("how", paper.start + 26, 300, text=HOW["letters"], y=14)
        if place == "mountains":
            cut.put("sway", paper.start + 600, paper.frames - 600, power=7, period=70)
        cut.put("snapshot", paper.end - 6, 12)
        keys = talk[n]
        size = sum(spoken(key) + 14 for key in keys) + (96 if n == 6 else 54)
        page = cut.panel(size)
        cut.pin("photos", page.start + 8)
        if n:
            cut.pin("thread", page.start + 20)
        cut.pin("clues", page.start + 44)
        at = page.start + 26
        for key in keys:
            if key in guess:
                cut.pin("versions", at + guess[key])
            stop = cut.say(key, at)
            if key == "j10":
                cut.pin("thread", at + 24)
                cut.pin("face", at + 176)
                cut.put("glow", at + 176, 150)
            at = stop + 14
        cut.put("slap", page.start + 8, 20)


def theater(cut):
    """Кукольный театр: сцена крупно, лишнее ожидание вырезано."""
    crop = (256, 160, 1.95)
    curtain = cut.shot("theater", 60, 497, look=[(60, 320, 180, 1), (330, 300, 178, 1.15), (404, *crop), (497, *crop)])
    cut.put("title", curtain.start + 200, 128, text="КУКОЛЬНЫЙ ТЕАТР", y=60)
    for first, last in ((805, 897), (1009, 1101), (1129, 1221), (1249, 1481), (1509, 1922), (1922, 2000),
                        (2270, 2362), (2474, 2826), (2826, 3162), (3190, 3595), (3623, 3715)):
        cut.shot("theater", first, last, look=[(first, *crop), (last, 256, 158, 1.99)])


# ------------------------------------------------------------------ ВЕРТИКАЛЬНЫЙ РОЛИК
def near(frame, x, y, zoom):
    """Взгляд вертикальной камеры: точка (x, y) кадра игры стоит чуть выше середины окна, потому что ниже лежат кнопки Shorts."""
    return frame, x, y + 41 / zoom, zoom


def tall():
    """Та же история за три минуты: вебка сверху, игра снизу, крупные подписи между ними."""
    cut = Cut("tall", (0, 208, 360, 432))
    cut.web("roof")
    cut.mood(wear="own", late=0.45, cookies=7, ball=False)

    # ---- Крючок и титр.
    cut.chapter("Лапа из озера", plate=False)
    hook = cut.shot("hook", 36, 460, look=[near(36, 236, 170, 1.2), near(130, 279, 165, 1.7), near(300, 276, 163, 1.8), near(455, 246, 158, 2.4)])
    cut.put("vignette", hook.start, hook.frames, power=0.55)
    cut.iris(hook.spot(hook.end - 1, 238, 160))
    name = cut.insert("title", 124, hits=(28, 42, 56))
    cut.put("beats", name.start, name.frames, hits=[(name.start + t, power) for t, power in zip(name.about["hits"], (1, 1, 2))])
    cut.put("act", name.start + 28, 80, acts={"kir": "scared", "tim": "wow"})

    # ---- Что за игра и что за планета.
    cut.chapter("Планета котиков", plate=False)
    cut.mood(late=0.0)
    tree = cut.shot("first_day", 0, 460, look=[near(0, 330, 165, 1.2), near(460, 334, 160, 1.4)], mute=("a01", "a02"))
    cut.say("s01", tree.start + 4)
    cut.put("crab", tree.start + 30, 134, y=478)
    cut.say("s02", tree.start + 212)
    cut.put("place", tree.start + 262, 128, text="МУРРА", sub="ПЛАНЕТА КОТИКОВ", y=300)
    cut.say("a03", tree.start + 304)

    # ---- Колокольчик, стук и ответ.
    cut.iris((180, 400))
    cut.chapter("Кто стучит?", plate=False)
    cut.mood(late=0.5, cookies=6)
    bell = cut.shot("evening", 112, 478, look=[near(112, 330, 170, 1.4), near(230, 326, 178, 1.9), near(478, 326, 178, 1.9)], mute=("b02", "b03"))
    cut.put("words", bell.on(126), 130, shot=bell, size=2, world=True, color=P.YEL,
            rows=[(0, "ДЗЫНЬ", 5080, 668), (28, "ДЗЫНЬ", 5150, 660), (56, "ДЗЫ-Ы-ЫНЬ", 5112, 636)])
    cut.say("b02", bell.on(206))
    cut.say("b03", bell.on(290))
    ask = cut.shot("evening", 906, 1191, look=[near(906, 324, 180, 1.8), near(1191, 322, 180, 1.6)])
    cut.put("keys", ask.on("say:b05", 8), ask.end - ask.on("say:b05", 8) + 20, preview=ask.on("say:b05", 8), x=130, y=474,
            hits=[(ask.on(1129), 9), (ask.on(1143), 9), (ask.on(1158), 26)])
    hush = cut.shot("evening", 1191, 1237, speed=46 / 132, look=[near(1191, 322, 180, 1.6), near(1237, 326, 214, 1.9)])
    cut.say("b06", hush.start + 4)
    reply = cut.shot("evening", 1237, 1310, look=[near(1237, 326, 214, 1.9), near(1310, 326, 222, 2.1)], mute=("b06",))
    taps = [reply.on(f) for f in (1239, 1253, 1267)]
    cut.put("words", taps[0], 73, rows=[(0, "ТУК", 104, 452), (14, "ТУК", 180, 462), (28, "ТУ-У-УК", 258, 448)], size=2)
    cut.put("beats", taps[0], 60, hits=list(zip(taps, (1, 1, 2))))
    cut.put("act", taps[0], 74, acts={"kir": "scared", "tim": "wow"})
    scream = cut.shot("evening", 1476, 1600, look=[near(1476, 324, 200, 1.7), near(1600, 322, 185, 1.5)])
    cut.put("flash", scream.on("say:b07"), 12, power=0.5)
    who = cut.shot("evening", 2334, 2566, look=[near(2334, 322, 178, 1.6), near(2566, 322, 176, 1.8)])
    cut.put("stamp", who.on("say:b12", 74), who.end - who.on("say:b12", 74), number=1, text="САНТЕХНИК", x=180, y=452)

    # ---- Росток.
    cut.iris((180, 400))
    cut.chapter("Подарок снизу", plate=False)
    cut.mood(late=0.05, cookies=5)
    shine = cut.shot("gift", 10, 70, look=[near(10, 262, 188, 1.7), near(70, 300, 186, 1.6)], mute=("d01",))
    cut.put("ring", shine.on(16), 46, shot=shine, x=5117, y=690, r=16, world=True)
    cut.shot("gift", 228, 376, look=[near(228, 326, 178, 1.5), near(376, 326, 178, 1.8)])
    grow = cut.shot("gift", 2027, 2235, speed=2.2, look=[near(2027, 280, 178, 1.8), near(2235, 266, 178, 2.4)])
    cut.hurry(grow, y=300)
    cut.shot("gift", 2235, 2332, look=[near(2235, 266, 178, 2.4), near(2332, 268, 178, 2.2)])

    # ---- Лапа.
    cut.iris((180, 400))
    cut.chapter("Чья лапа?", plate=False)
    cut.mood(late=0.5, cookies=4)
    paw = cut.shot("lake", 1072, 1486, look=[near(1072, 302, 170, 1.4), near(1290, 290, 160, 1.9), near(1486, 289, 158, 2.4)], mute=("f07",))
    cut.put("vignette", paw.start, paw.frames, power=0.45)
    cut.say("s05", paw.on(1307))
    sing = cut.shot("lake", 1738, 2270, look=[near(1738, 302, 155, 1.9), near(1930, 302, 155, 1.9), near(1975, 440, 135, 1.8), near(2085, 446, 132, 1.9),
                                              near(2150, 320, 160, 1.4), near(2270, 320, 160, 1.4)])
    cut.put("words", sing.on("sing"), 84, rows=[(0, "ЛУ", 110, 312), (14, "ЛУ", 172, 298), (28, "ЛУ", 234, 312)], size=3, color=TONES[0])

    # ---- Ещё шесть имён: четыре спеты в кадре, бусины дозаполняются на стыках.
    cut.iris((180, 400))
    cut.chapter("Семь имён", plate=False)
    cut.mood(late=0.55, cookies=4)
    counted = [(cut.now, 1)]
    sung = [("naluna", 167, 327, 0, (345, 170, 1.4)), ("ramira", 682, 800, 2, (360, 165, 1.35)), ("lyamurlya", 1188, 1337, 4, (335, 160, 1.5)),
            ("vilyavi", 1441, 1576, 5, (500, 150, 1.5))]
    for word, first, last, n, (x, y, zoom) in sung:
        if counted[-1][1] < n + 1:
            counted.append((cut.now, n + 1))
        piece = cut.shot("names", first, last, speed=1.5, look=[near(first, x, y, zoom), near(last, x + 2, y - 1, zoom + 0.08)])
        counted.append((piece.on(f"sing{n}", 34), n + 2))
        parts = L.CHOIR[word][2].rstrip("!").upper().split("-")
        rows = [(k * 14, part, 116 + 64 * k, 452) for k, part in enumerate(parts)]
        cut.put("words", piece.on(f"say:{word}", 4), piece.end - piece.on(f"say:{word}", 4), rows=rows, size=3,
                tones=[TONES[SYLLABLES.index(part)] for part in parts])
    seven = cut.shot("names", 1640, 1872, look=[near(1640, 400, 140, 1.4), near(1760, 400, 140, 1.4), near(1800, 290, 160, 2), near(1872, 288, 160, 2.3)])
    cut.put("beads", counted[0][0] + 12, seven.on("say:g03") - counted[0][0] - 16, rows=counted, x=24, y=492, step=44)

    # ---- Котолёт.
    cut.iris((180, 400))
    cut.chapter("Полетели!", plate=False)
    cut.mood(late=0.1, cookies=3)
    cut.shot("flight", 14, 222, look=[near(14, 330, 165, 1.3), near(222, 330, 160, 1.6)])
    space = cut.shot("flight", 1054, 1118, look=[near(1054, 318, 160, 1.3)])
    cut.say("go", space.start + 8)
    cut.put("beats", space.start, 40, hits=[(space.start, 3)])
    cut.put("act", space.start, 40, acts={"kir": "wow", "tim": "wow"})

    tall_letters(cut)

    # ---- Разгадка.
    cut.chapter("Мы живём на кошке!", plate=False)
    cut.mood(wear="own")
    truth = cut.shot("truth", 344, 1404, look=[(344, 176, 180, 1.2), (1404, 176, 180, 1.24)])
    cut.put("stamp", truth.on("say:k03", 128), 150, number=5, text="МЫ НА КОМ-ТО|СТОИМ!", right=True, x=170, y=440)
    heart = truth.on("say:k05", 118)
    cut.put("heart", heart, 300, x=truth.spot(heart, 176, 178)[0], y=truth.spot(heart, 176, 178)[1])
    cut.put("beats", heart, 300, hits=[(heart + 46 * k, 0) for k in range(6)])

    # ---- Перекличка и котёнок.
    cut.iris((180, 424))
    cut.chapter("Перекличка", plate=False)
    cut.mood(late=0.75, cookies=2)
    cut.shot("rollcall", 4, 208, look=[near(4, 351, 150, 1.4), near(208, 351, 145, 1.7)])
    calls = cut.shot("rollcall", 905, 1640, speed=2.5, look=[near(905, 330, 140, 1.8), near(1640, 330, 138, 1.9)], mute=("l13",))
    cut.say("l13", calls.start + 219)
    marks = [(calls.on(f), n) for n, f in enumerate((923, 993, 1061, 1185, 1253, 1323, 1391))]
    cut.put("roll", calls.on(923) - 8, calls.end - calls.on(923) + 8, y=282, rows=marks)
    cut.shot("rollcall", 1660, 1985, look=[near(1660, 351, 125, 2.1), near(1985, 351, 122, 2.3)])
    cut.mood(late=0.8)
    met = cut.shot("meeting", 835, 1083, look=[(835, 348, 198, 1.9), (1083, 348, 198, 2.1)], mute=("n01",))
    cut.say("n01", met.on(929))

    # ---- Звезда.
    cut.iris((180, 400))
    cut.chapter("Звезда без имени", plate=False)
    cut.mood(late=0.9, cookies=1)
    cut.shot("star_knock", 50, 188, look=[near(50, 296, 160, 1.4), near(188, 292, 160, 1.5)])
    tap = cut.shot("star_knock", 203, 275, look=[near(203, 292, 160, 1.5), near(275, 292, 160, 1.5)])
    cut.put("keys", tap.start, tap.frames, hits=[(tap.on(213), 9), (tap.on(227), 9), (tap.on(241), 26)], x=130, y=474)
    star = cut.shot("star_knock", 318, 437, look=[near(318, 290, 150, 1.5), near(437, 278, 105, 2)], mute=("o02",))
    cut.say("o02", star.start + 2)
    cut.put("ring", star.start, 100, shot=star, x=267.5, y=86, r=13)
    cut.iris((180, 380), half=10)
    luna = cut.shot("star_name", 134, 438, look=[(134, 160, 180, 1.2)], mute=("o03",))
    cut.say("s06", luna.on(138))
    cut.put("words", luna.on(237), luna.end - luna.on(237), size=2, tones=[TONES[0], TONES[2], TONES[1]],
            rows=[(0, "ЛУ", 132, 380), (27, "МИ", 180, 380), (54, "НА", 228, 380)])
    mimi = cut.shot("star_name", 522, 960, look=[(522, 160, 180, 1.2)])
    cut.put("mouse", luna.start, luna.frames, shot=luna)
    cut.put("mouse", mimi.start, mimi.on(856) - mimi.start, shot=mimi)
    cut.put("flash", mimi.on(829), 12, power=0.5)
    cut.put("beats", mimi.on(829), 30, hits=[(mimi.on(829), 2)])

    # ---- Ушки на небе, просьба и стук в дверь.
    cut.iris((180, 420))
    cut.chapter("Ушки на небе", plate=False)
    cut.mood(late=1.0, cookies=0)
    ears = cut.shot("final", 1052, 1276, look=[(1052, 288, 143, 1.6), (1276, 288, 138, 1.8)], mute=("r04",))
    cut.say("s07", ears.start + 4)
    cut.put("sky", ears.start + 6, 178, shot=ears)
    cut.put("wheel", ears.start + 20, ears.frames - 20, x=82, y=404)
    ask = cut.shot("final", 1661, 1865, look=[near(1661, 311, 160, 1.4), near(1865, 311, 160, 1.5)])
    like = ask.on("say:r06")
    cut.put("like", like - 2, ask.end - like, hits=[like + 100, like + 126, like + 154], start=like, x=180, y=400)
    door = cut.shot("final", 2108, 2168, look=[near(2108, 311, 160, 1.5), near(2168, 311, 160, 1.6)])
    raps = [door.on("door", k) for k in (0, 16, 32)]
    home = cut.shot("final", 2222, 2690, look=[near(2222, 311, 160, 1.6), near(2690, 311, 160, 1.4)])
    cut.put("door", raps[0], home.end - raps[0], hits=raps, opened=home.on("say:r11", -12), mum=home.on("say:r11", -4))
    cut.put("beats", raps[0], 60, hits=[(at, 1) for at in raps])
    cut.put("stamp", home.on("say:r09", 50), home.end - home.on("say:r09", 50) + 10, number=6, text="МАМА!", right=True, x=160, y=366)
    cut.put("words", home.end - 96, 100, rows=[(0, "ВСЯ ИСТОРИЯ", 180, 472), (10, "НА КАНАЛЕ", 180, 494)], size=2, color=P.YEL)

    # ---- Низ кадра темнеет под кнопками Shorts, сверху под подписью прячутся кнопки карты.
    for piece in cut.pieces:
        take = getattr(piece, "take", None)
        if take == "star_name":
            cut.put("floor", piece.start, piece.frames, stops=((208, 0.92), (262, 0.92), (285, 0.0)))
        elif take == "letters":
            cut.put("floor", piece.start, piece.frames, stops=((466, 0.0), (500, 0.85), (640, 0.85)))
        elif take and take != "truth":
            cut.put("floor", piece.start, piece.frames)
    cut.put("trail", 0, cut.now, y=626)
    return cut.ready()


def tall_letters(cut):
    """Семь писем коротко: край, улика и версия Кира. Доску видно один раз — когда нитка замыкается в мордочку."""
    cut.iris((180, 400))
    cut.chapter("Семь писем", plate=False)
    cut.mood(late=0.15, cookies=3, ball=True)
    # Кадры письма, реплики (ключ, кадр дубля) и версия Кира: (номер, на какой реплике, через сколько кадров, текст).
    plan = [
        (290, 694, [("s08", 292), ("j01", 456)], (2, "j01", 160, "СНЕЖНЫЙ КРОТ")),
        (1010, 1102, [("s03", 1014)], (3, "s03", 44, "ПОПУГАЙ")),
        (1700, 1828, [("s04", 1704)], (4, "s04", 78, "КУРЬЕР")),
        (2410, 2726, [("j04", 2414), ("j05", 2562)], (5, "j04", 60, "МЫ НА КОМ-ТО|СТОИМ!")),
        (3563, 3643, [], None),
        (4282, 4362, [], None),
        (5093, 5415, [], None),
    ]
    for n, ((place, author, wear, title), (first, last, lines, version)) in enumerate(zip(PLACES_ROUND, plan)):
        cut.mood(wear=wear, late=0.15 + 0.07 * n, cookies=3 if n < 3 else 2)
        page = cut.shot("letters", first, last, look=[(first, 320, 180, 1.2), (last, 320, 180, 1.26)], loud=0.35)
        said = {key: cut.say(key, page.on(frame)) - spoken(key) for key, frame in lines}
        cut.put("region", page.start, min(page.frames - 4, 104), number=n + 1, text=title, y=308)
        cut.put("portrait", page.start, page.frames, author=author, wear=wear, voice=page.start, label=False, x=62, y=456)
        cut.put("clue", page.start + 14, page.frames - 18, text=B.CLUES[n], x=196, y=462)
        if version:
            number, key, shift, text = version
            cut.put("stamp", said[key] + shift, page.end - said[key] - shift, number=number, text=text, x=180, y=380)
        if place == "mountains":
            cut.put("sway", page.start + 100, page.frames - 100, power=6, period=70)
        cut.put("snapshot", page.end - 6, 12)
    cut.mood(wear="own")
    board = cut.panel(430)
    for n in range(7):
        cut.pin("photos", board.start + 6 + 8 * n)
        cut.pin("thread", board.start + 66 + 15 * n, 15)
        cut.put("slap", board.start + 6 + 8 * n, 20)
    after = cut.say("j10", board.start + 52)
    cut.pin("face", board.start + 52 + 176)
    cut.put("glow", board.start + 52 + 176, 150, x=180, y=386)
    cut.say("j18", after + 6)


@functools.lru_cache(maxsize=2)
def film(name):
    return {"wide": wide, "tall": tall}[name]()


def clock(frame):
    return f"{int(frame / P.FPS // 60)}:{frame / P.FPS % 60:05.2f}"


def main():
    cut = film(sys.argv[1] if len(sys.argv) > 1 else "wide")
    print(f"всего {clock(cut.total)}, кадров {cut.total}, кусков {len(cut.pieces)}, накладок {len(cut.events)}")
    for at, name in cut.chapters:
        print(f"  {clock(at)}  {name}")
    if "voices" in sys.argv:
        for at, key in cut.voices:
            print(f"  {clock(at)}  {key}  {L.caption(key)[2]}")
    print("мешают друг другу:", cut.clashes() or "никто")


if __name__ == "__main__":
    main()
