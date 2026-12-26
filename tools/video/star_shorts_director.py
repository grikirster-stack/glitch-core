"""Съёмка коротких вертикальных роликов по «Звёздному зёрнышку» (10–15 секунд, одна шутка, петля).

Декорации, камера и способ записи — третьей части (tools/video/star3_director.py): зал под красным месяцем,
мир без имён, холм Мурлуги. Ролики по первым двум частям стоят в их декорациях: норы и каменный Мурлит
(tools/video/star_director.py), пустыня с колесом и башней Смотрителя (tools/video/star2_director.py).
Новые актёры — tools/video/star_shorts_folk.gd. Каждый ролик снимается отдельным запуском игры, поэтому
ролики можно снимать одновременно (тогда заранее положи override.cfg с качеством записи — см.
docs/video_star_seed_shorts.md):

    python3 tools/video/star_shorts_director.py --short paw                  # раскадровка
    python3 tools/video/star_shorts_director.py --short paw --mode movie     # запись, 1080×1920, 60 к/с
"""
import argparse
import json
import math
from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star2_backdrop as BD2  # noqa: E402
import star2_director as S2  # noqa: E402
import star3_backdrop as BD  # noqa: E402
import star3_director as D3  # noqa: E402
import star_director as S1  # noqa: E402
from star3_director import FPS, T, at, cut, do, face_name, frames_of, grow_steps, hill_ground, tree_cells, wipe  # noqa: E402
from star_shorts_lines import LINES  # noqa: E402

ROOT = D3.ROOT
VID = ROOT / "videos" / "star-seed-shorts"
RAW, VOICE = VID / "raw", VID / "voice"
WORK = ROOT / ".work" / "star-shorts"
VIEW = "tall"

D3.CAST = "res://tools/video/star_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = VID, RAW, VOICE

Z, G, M = "Зелёнчик", "Гость", "Мудрец"
KEEP = {"hall": ["Стена", "лицо", "Проём", "Шар"], "dream": ["облако"], "murluga": [], "burrows": [], "desert": []}
FACES = [(row, col) for row in range(8) for col in range(7)]
DROPS, HEARTS, DUST, SPARKS, NOTES, SNORE, PEBBLES, BUBBLES, SWEAT, BANG, WHAT = range(11)


# ------------------------------------------------------------------ ПРИКАЗЫ
def stage(take, *orders):
    """Чистая сцена: от прошлого плана остаются только декорации. Ставится в начале разбега."""
    calm = {"lit": 0, "mouth": 0, "sing": 0, "hop": 0, "stare": 0, "gx": 0, "gy": 0}
    faces = [{"name": face_name(*cell), "now": calm} for cell in FACES] if take == "hall" else []
    return do(-9.0, {"sweep": True, "keep": KEEP[take]}, *faces, *orders)


def cat(spot, face=1, depth="front", **now):
    return {"name": Z, "kind": "cat", "depth": depth, "at": at(*spot), "face": face, "now": now}


def now(name, **state):
    return {"name": name, "now": state}


def to(name, sec, **goal):
    return {"name": name, "to": goal, "sec": sec}


def move(name, spot, sec, even=False, **more):
    return {"name": name, "move": at(*spot), "sec": sec, "even": even, **more}


def burst(name, what, spot, depth="front", **state):
    return {"name": name, "kind": "burst", "depth": depth, "at": at(*spot), "now": {"what": what, **state}}


def shake(power, sec):
    return {"shake": power, "sec": sec}


def hop(name, t, high, sec=0.24):
    """Подскок на месте: вверх и вниз."""
    return [do(t, to(name, sec * 0.45, hop=high)), do(t + sec * 0.5, to(name, sec * 0.5, hop=0))]


def path(name, sec, start, where, make=None):
    """Движение по формуле: where(секунда) → (столбец, ряд), приказ на каждый кадр."""
    steps = []
    for k in range(frames_of(sec) + 1):
        order = {"name": name, "at": at(*where(k / FPS))}
        if make is not None:
            order["now"] = make(k / FPS)
        steps.append(do(start + k / FPS, order))
    return steps


def smooth(k):
    k = min(1.0, max(0.0, k))
    return k * k * (3 - 2 * k)


# ------------------------------------------------------------------ 1. «ДАЙ ЛАПУ!»
def paw_shots():
    """Зелёнчик учит великана из бассейна давать лапу. Великан учит Зелёнчика."""
    left, right, middle, base = 72.4, 78.6, 1208 / 16, 53.3
    brink = 70.1
    pat = 0.34                               # лапа у самого края: подушечка на высоте Зелёнчика
    wide, near = (74.4, 49.2, 5.2), (71.3, 50.2, 8.4)

    def hand(name, x, face=1, **state):
        return {"name": name, "kind": "hand", "depth": "back", "at": at(x, base), "face": face, "now": {"rise": 0, **state}}

    L, R, B = "Левая лапа", "Правая лапа", "Великан"
    splash = {"count": 34, "life": 0.95, "wide": 46, "high": 74, "size": 2, "spread": 0.2}
    lift = 0.60                              # насколько поднимает мокрого Зелёнчика
    top = base - lift * 148 / 16 + 0.35      # где он при этом сидит
    steps = [
        stage("hall", {"name": B, "kind": "giant", "depth": "back", "at": at(middle, base), "now": {"rise": 0}},
              hand(L, left), hand(R, right, -1), cat((brink, 52), work=1)),
        do(0.0, burst("пузыри", BUBBLES, (left + 0.6, 52.2), count=10, life=0.9, wide=16, high=14, size=1.5, spread=0.7)),
        # Левая.
        do(0.72, to(L, 0.42, rise=1), burst("плеск", DROPS, (left, 52), **splash)),
        do(0.84, now(Z, mood=2, work=0, gape=1)), *hop(Z, 0.84, 7), do(1.0, shake(3, 0.35)),
        do(1.36, now(Z, mood=1, gape=0)),
        # Правая.
        do(1.5, now(Z, mood=0, work=1)),
        do(2.18, to(R, 0.42, rise=1), burst("плеск", DROPS, (right, 52), **splash)),
        *hop(Z, 2.3, 4), do(2.45, shake(3, 0.35)), do(2.5, now(Z, mood=1, work=0)),
        # Левая лапа опускается к краю — гладит.
        do(2.55, to(L, 0.3, rise=pat)),
        do(2.85, now(Z, arms=3, mood=1, beat=12, swing=2)),
        do(3.0, burst("сердечки", HEARTS, (left - 0.4, 49.4), count=7, life=1.5, wide=22, high=30, size=1.5, spread=0.55)),
        *[do(2.95 + k * 0.2, to(L, 0.1, rise=pat - 0.03)) for k in range(5)], *[do(3.05 + k * 0.2, to(L, 0.1, rise=pat)) for k in range(5)],
        # Отвернулся, гордый.
        do(4.0, now(Z, arms=0, mood=4, smile=1), {"name": Z, "face": -1}, to(L, 0.6, rise=0), to(R, 0.6, rise=0)),
        do(4.35, burst("плеск", DROPS, (middle, 52), count=20, life=0.7, wide=56, high=26, size=1.5)),
        *hop(Z, 4.2, 3, 0.3),
        # За спиной поднимается голова.
        do(4.75, burst("пузыри", BUBBLES, (middle, 52.2), count=16, life=1.4, wide=44, high=12, size=2, spread=0.8)),
        do(4.95, to(B, 0.95, rise=1)),
        do(5.0, burst("плеск", DROPS, (middle, 52), count=26, life=1.0, wide=62, high=34, size=2, spread=0.4)),
        do(5.75, to(B, 0.22, open=1)),
        # «А теперь ты».
        do(6.0, to(B, 0.3, gx=-1, gy=0.6)),
        do(6.35, now(Z, mood=2, smile=0, gx=1), burst("испуг", BANG, (brink, 50.1), life=0.7, high=8, size=2, count=1, spread=0)),
        *hop(Z, 6.35, 6, 0.2),
        do(7.35, to(Z, 0.3, gx=-2)), do(7.5, burst("пот", SWEAT, (brink, 50.6), count=6, life=0.7, wide=8, high=10)),
        do(7.95, {"name": Z, "face": 1, "now": {"gx": 1}}), do(8.1, now(Z, gx=0, gy=-1)),
        do(8.45, now(Z, arms=1, gy=0)),
        do(9.05, to(B, 0.15, open=0.5)), do(9.3, to(B, 0.15, open=1)),
        # Обе лапки — и равновесие кончилось.
        do(10.0, now(Z, arms=2, gx=1, gy=1)),
        *[do(10.0 + k * 0.14, to(Z, 0.13, tilt=(9 + 4 * k) * (1 if k % 2 == 0 else -0.8))) for k in range(5)],
        do(10.72, now(Z, air=1, gape=1)),
        *path(Z, 0.34, 10.72, lambda t: (brink + 0.4 + 7.2 * t, 52 - 3.6 * t + 17.5 * t * t),
              lambda t: {"tilt": 20, "spin": 200 * t}),
        do(11.06, now(Z, hide=1), burst("плеск", DROPS, (72.8, 52), **splash), shake(2.5, 0.3)),
        do(11.1, to(B, 0.2, gx=-0.7, gy=1)),
        do(11.25, burst("пузыри", BUBBLES, (72.9, 52.2), count=9, life=0.9, wide=10, high=12, size=1.5, spread=0.7)),
        # Огромная лапа достаёт мокрого котика.
        do(11.7, {"name": L, "at": at(73.1, base)},
           {**cat((73.1, base + 0.35), depth="back", sit=1, wet=1, mood=3), "now": {
               "sit": 1, "wet": 1, "mood": 3, "hide": 0, "tilt": 0, "spin": 0, "air": 0, "gape": 0, "arms": 0, "gx": 0, "gy": 0}}),
        do(11.74, to(L, 0.55, rise=lift), move(Z, (73.1, top), 0.55),
           burst("плеск", DROPS, (73.1, 52), count=22, life=0.8, wide=34, high=40, size=2)),
        do(12.3, now(B, happy=1)),
        do(12.55, burst("сердечки", HEARTS, (middle + 1.2, 46.2), count=6, life=1.3, wide=22, high=24, size=1.5, spread=0.5)),
        # Обратно на берег: отряхнулся — и всё сначала.
        do(13.5, to(L, 0.4, rise=0), to(B, 0.6, rise=0), now(B, happy=0, open=0)),
        do(13.5, {"name": Z, "face": -1, "depth": "front", "now": {"sit": 0, "air": 1, "mood": 0}}),
        *path(Z, 0.34, 13.52, lambda t: (73.1 - (73.1 - brink) * t / 0.34, top + (52 - top) * t / 0.34 - 26 * t * (0.34 - t))),
        do(13.88, now(Z, air=0, wet=0), {"name": Z, "face": 1},
           burst("плеск", DROPS, (brink, 51), count=24, life=0.45, wide=26, high=22, size=1)),
        *[do(13.9 + k * 0.06, now(Z, wide=0.86 if k % 2 == 0 else 1.1)) for k in range(5)],
        do(13.95, move(L, (left, base), 0.3)),
        do(14.2, now(Z, wide=1, work=1)),
    ]
    say = [(0.05, "paw_z1", Z), (1.5, "paw_z2", Z), (2.95, "paw_z3", Z), (6.0, "paw_g1", B), (8.95, "paw_g2", B),
           (12.3, "paw_g3", B)]
    lens = [(0, *wide), (7.2, *wide), (7.24, *near), (8.8, *near), (8.84, *wide), (14.4, *wide)]
    return [cut("paw", 14.4, lens, steps, say, moon=D3.RED_MOON[VIEW],
                board=(0.05, 0.95, 1.3, 2.6, 3.4, 4.4, 5.5, 6.45, 7.6, 8.6, 9.2, 10.4, 10.9, 11.4, 12.7, 13.7, 14.35))]


# ------------------------------------------------------------------ 2. «ОДИН ИЗ НИХ НЕ КОТ»
UNIT = 0.27                                  # восьмая «Чижика-пыжика»
SONG_AT = 0.1
# Нота: (восьмая от начала, ступень, какое лицо поёт). Последняя достаётся тому, кто не кот.
SONG = ((0, "E", (3, 2)), (1, "C", (4, 3)), (2, "E", (3, 2)), (3, "C", (4, 3)), (4, "F", (3, 4)), (5, "E", (3, 2)),
        (6, "D", (4, 1)), (8, "G", (2, 2)), (9, "G", (2, 2)), (10, "G", (2, 2)), (11, "A", (2, 4)), (11.5, "B", (1, 1)),
        (12, "C'", (1, 2)), (13, "C'", (1, 3)), (14, "гав", (1, 4)))
ODD = (1, 4)
ENCORE_AT = 8.55                             # хор с подпевкой: та же мелодия
STARE_AT = 5.35


def odd_name():
    return "лицо-не-кот"


def odd_shots():
    """Хор синих лиц мяукает песенку, и одно лицо ошибается буквой."""
    wall = (97.6, 37.4, 5.0)
    spot = (1434 + 42 * ODD[1], 510 + 40 * ODD[0])
    close = (spot[0] / 16, spot[1] / 16 - 0.55, 12.0)
    middle = (spot[0] / 16 - 0.9, spot[1] / 16 + 0.6, 8.0)
    who = odd_name()
    singers = [cell for cell in FACES if cell != ODD]

    def name_of(cell):
        return who if cell == ODD else face_name(*cell)

    def note(t, cells, long=0.2, high=4):
        names = [name_of(cell) for cell in cells]
        return [do(t, *[now(n, sing=1, lit=1) for n in names], *[to(n, 0.07, hop=high) for n in names]),
                do(t + 0.09, *[to(n, 0.1, hop=0) for n in names]),
                do(t + long, *[now(n, sing=0) for n in names], *[to(n, 0.2, lit=0.55) for n in names])]

    dog = {"name": who, "kind": "dog", "depth": "wall", "at": list(spot), "now": {"lit": 0.55, "mask": 1}}
    steps = [stage("hall", {"name": face_name(*ODD), "remove": True}, dog, *[now(face_name(*c), lit=0.55) for c in singers])]
    for beat, tone, cell in SONG[:-1]:
        steps += note(SONG_AT + beat * UNIT, [cell])
        steps.append(do(SONG_AT + beat * UNIT, burst(f"нотка{beat}", NOTES, ((1434 + 42 * cell[1]) / 16, (490 + 40 * cell[0]) / 16),
                                                     count=1, life=0.8, wide=3, high=18, size=1, spread=0)))
    bark = SONG_AT + SONG[-1][0] * UNIT
    steps += [
        do(bark, now(who, sing=1, lit=1), to(who, 0.07, hop=5)), do(bark + 0.1, to(who, 0.12, hop=0)),
        do(bark + 0.3, now(who, sing=0)),
        # Ободок съехал, уши развернулись.
        do(bark + 0.42, to(who, 0.16, mask=0.35)), do(bark + 0.5, now(who, flap=2)), do(bark + 0.9, to(who, 0.4, flap=0)),
        do(bark + 0.62, now(who, stare=1, gx=0)), do(bark + 0.8, now(who, gx=-1)), do(bark + 1.12, now(who, gx=1)),
        do(bark + 0.75, burst("пот", SWEAT, (spot[0] / 16, spot[1] / 16 - 0.8), count=7, life=0.8, wide=5, high=9, size=1)),
    ]
    # Все смотрят. По очереди, от дальних к ближним.
    row, col = ODD
    order = sorted(singers, key=lambda c: -((c[0] - row) ** 2 + (c[1] - col) ** 2) + ((c[0] * 5 + c[1] * 3) % 4))
    seen = [c for c in order if c[0] <= 6]
    for k, cell in enumerate(order):
        gaze = {"gx": (col > cell[1]) - (col < cell[1]), "gy": (row > cell[0]) - (row < cell[0])}
        steps.append(do(STARE_AT + 0.75 * (k / len(order)) ** 0.8, now(face_name(*cell), stare=1, lit=1, sing=0, **gaze)))
    steps += [
        do(STARE_AT, now(who, gx=0, gy=1)), do(6.2, now(who, gx=-1, gy=0)),
        # «…Мяу?»
        do(6.55, now(who, gx=0, tongue=0)), do(7.2, now(who, tongue=1, gx=1)), do(7.5, now(who, gx=-1)),
        *[do(7.45, now(face_name(*c), stare=0, lit=0.2)) for c in seen], *[do(7.57, now(face_name(*c), stare=1, lit=1)) for c in seen],
        # Приняли.
        do(8.0, *[now(face_name(*c), stare=0, sing=1, lit=1, gx=0, gy=0) for c in singers],
           *[to(face_name(*c), 0.1, hop=5) for c in singers], now(who, tongue=1, gx=0, flap=3),
           burst("ура", NOTES, (97.6, 38.5), count=18, life=1.6, wide=100, high=60, size=1.5, spread=0.5), shake(1.5, 0.3)),
        do(8.12, *[to(face_name(*c), 0.14, hop=0) for c in singers]),
        do(8.4, *[now(face_name(*c), sing=0) for c in singers], now(who, stare=0)),
    ]
    # Песенка снова, теперь на всю стену и с подпевкой.
    for n, (beat, tone, cell) in enumerate(SONG):
        t = ENCORE_AT + beat * UNIT
        if t > 12.0:
            break
        if n % 2 == 1:
            steps += note(t, [ODD], 0.18, 5)
        else:
            steps += note(t, [c for c in singers if (c[0] + c[1] + n // 2) % 2 == 0], 0.18, 4)
    steps += [
        do(ENCORE_AT + 0.1, burst("припев", NOTES, (97.6, 40), count=26, life=3.4, wide=104, high=70, size=1.5, spread=0.7)),
        do(12.0, now(who, tongue=0, flap=0), to(who, 0.14, mask=1)),
        do(12.0, *[to(face_name(*c), 0.2, lit=0.55) for c in singers], to(who, 0.2, lit=0.55)),
    ]
    say = [(bark, "odd_woof", who), (6.6, "odd_meow", who)]
    lens = [(0, *wall), (bark - 0.04, *wall), (bark, *close), (STARE_AT - 0.04, *close), (STARE_AT, *wall), (6.36, *wall),
            (6.4, *middle), (7.9, *middle), (7.94, *wall), (12.35, *wall)]
    return [cut("odd", 12.35, lens, steps, say, moon=D3.RED_MOON[VIEW],
                board=(0.05, 0.75, 2.3, 3.7, 3.95, 4.6, 5.2, 5.6, 6.3, 6.7, 7.6, 8.1, 8.9, 10.4, 12.3))]


# ------------------------------------------------------------------ 3. «МУДРЕЦ ЗАНЯТ»
def sage_shots():
    """Вечный вопрос, хор, медленный поворот кресла — а мудрец умывается."""
    wide, push, close = (95.0, 47.8, 7.0), (95.6, 48.0, 8.6), (95.9, 48.5, 11.0)
    asks = (94.2, 50)                        # на помосте, у самой спинки: постучать можно не сходя с места
    door = (95.15, 49.0)                     # куда приходится стук — край спинки
    echo = [((5, 1), 2.75, "sage_f1"), ((6, 3), 3.1, "sage_f2"), ((4, 2), 3.45, "sage_f3")]
    again = [((5, 1), 9.0, "sage_f4"), ((6, 2), 9.4, "sage_f5")]
    giggle = ((4, 1), (5, 2), (6, 2), (5, 3))
    chair = {"name": M, "kind": "sage", "at": at(96, 50), "face": -1, "now": {"sit": 1, "turn": 0, "eyes": 0, "wash": 1}}
    steps = [
        stage("hall", chair, cat(asks, arms=2, mood=6)),
        do(0.95, now(Z, arms=0)), do(1.45, now(Z, work=1)),
        do(2.7, now(Z, work=0, mood=6)),
        # Кресло поворачивается со значением.
        do(3.35, to(M, 1.75, turn=1), shake(0.6, 1.7)),
        do(5.1, now(M, turn=1)),
        # Заметил.
        do(6.35, now(M, freeze=1)), do(7.05, now(M, shut=1)), do(7.17, now(M, shut=0)),
        do(8.55, now(Z, mood=2, arms=0, gx=1)),
        do(8.6, to(M, 0.75, turn=0)),
        do(9.1, now(Z, mood=3)),
        # Тук-тук — в спинку кресла.
        do(10.15, now(Z, arms=3, beat=0, swing=0, mood=0)),
        *[do(10.45 + k * 0.24, now(Z, beat=26, swing=3), shake(0.5, 0.1),
             burst(f"стук{k}", DUST, door, count=5, life=0.35, wide=6, high=6)) for k in range(3)],
        do(11.2, now(Z, arms=0, swing=0)),
        do(11.45, *[now(face_name(*cell), lit=1) for cell in giggle]),
        do(11.85, now(Z, mood=3, sit=1)),
        do(12.35, now(Z, sit=0, arms=2, mood=6), *[to(face_name(*cell), 0.15, lit=0) for cell in giggle]),
    ]
    for cell, t, key in echo + again:
        steps += D3.glow(cell, t - 0.06, D3.DUR[key] + 0.1)
    say = [(0.05, "sage_z1", Z), (1.45, "sage_z2", Z), *[(t, key, face_name(*cell)) for cell, t, key in echo + again],
           (7.25, "sage_m1", M), (11.4, "sage_m2", M)]
    lens = [(0, *wide), (2.9, *wide), (5.06, *push), (5.1, *close), (8.5, *close), (8.54, *wide), (12.55, *wide)]
    return [cut("sage", 12.55, lens, steps, say, moon=D3.RED_MOON[VIEW],
                board=(0.05, 1.6, 3.0, 4.2, 4.9, 5.3, 5.7, 6.6, 7.6, 8.3, 9.0, 9.6, 10.7, 11.6, 12.5))]


# ------------------------------------------------------------------ 4. «ГОНКА КРЕСЕЛ»
SKY = (125, 16)                              # пустое небо над галереей: сюда приходит космос
CLIMB_AT, CRASH_AT = 3.0, 11.1               # секунды ролика, с которых начинаются подъём и посадка


def race_shots():
    """Кто выше — Гость или Мудрец? Выше обоих тот, кто спит."""
    moon = D3.RED_MOON[VIEW]
    ground = {"guest": (92.6, 50.05), "sage": (99.0, 50.0)}

    def guest(spot, face=1, depth="front", **state):
        return D3.guest(spot, face, depth, **state)

    def sage(spot, face=-1, depth="front", **state):
        return {"name": M, "kind": "sage", "depth": depth, "at": at(*spot), "face": face, "now": {"sit": 1, "turn": 1, "eyes": 1, **state}}

    # а) Старт.
    count = [((3, 1), 0.0, "race_31"), ((3, 3), 0.0, "race_32"), ((4, 4), 0.0, "race_33"),
             ((3, 1), 0.55, "race_21"), ((3, 3), 0.55, "race_22"), ((4, 4), 0.55, "race_23")]
    shout = [((2, 0), "odd_man"), ((2, 2), "odd_lady"), ((3, 4), "odd_girl"), ((4, 1), "odd_boy"), ((1, 3), "odd_queen")]
    go = 1.12
    steps = [stage("hall", guest(ground["guest"]), sage(ground["sage"]))]
    for cell, t, key in count:
        steps += D3.glow(cell, max(0.0, t - 0.03), 0.42)
    steps += [do(go, *[now(face_name(*c), lit=1, stare=1, gy=-1) for c in FACES])]
    steps += [
        do(0.5, to(G, 0.4, flame=0.35), to(M, 0.4, flame=0.35)),
        do(go, to(G, 0.15, flame=1), to(M, 0.15, flame=1), shake(2, 1.2),
           burst("дымГ", DUST, (ground["guest"][0], 50), count=22, life=1.0, wide=34, high=14, size=2),
           burst("дымМ", DUST, (ground["sage"][0], 50), count=22, life=1.0, wide=34, high=14, size=2)),
        *path(G, 1.75, go + 0.12, lambda t: (ground["guest"][0], ground["guest"][1] - 9.5 * t * t)),
        *path(M, 1.7, go + 0.18, lambda t: (ground["sage"][0], ground["sage"][1] - 9.0 * t * t)),
    ]
    for k in range(6):                       # облака закрывают склейку
        x = 95.8 + (-5.2, 4.6, -1.0, 5.6, -4.0, 1.5)[k]
        steps.append(do(2.3 + k * 0.05, {"name": f"завеса{k}", "kind": "cloud", "depth": "over", "at": at(x, 15 - k * 2.2), "face": 1 if k % 2 else -1,
                                         "now": {"size": 2, "tone": 2}}, move(f"завеса{k}", (x, 58 - k * 2.2), 0.95, True)))
    start = cut("старт", CLIMB_AT, [(0, 95.8, 47.6, 6.0), (go + 0.1, 95.8, 47.6, 6.0), (2.95, 95.8, 27, 5.4)], steps,
                [(t, key, face_name(*cell)) for cell, t, key in count] + [(go, key, face_name(*cell)) for cell, key in shout],
                moon=moon, board=(0.05, 0.7, 1.3, 1.9, 2.5, 2.9))

    # б) Подъём: у каждого своя высота в кадре, px от середины; меньше — выше.
    cx, cy = SKY[0], SKY[1]
    bonk = 4.75
    # К бонку оба влетают макушками в низ планеты (её край над креслами — на 2 px ниже середины кадра).
    # Ниже 50 px кресла не опускаются: под ними субтитры.
    heights = {G: [(0, 40), (0.5, 38), (1.3, -2), (2.0, 4), (2.8, 38), (3.9, 30), (bonk, 28), (bonk + 0.6, 40), (7.3, 40)],
               M: [(0, 54), (0.6, 50), (1.3, 58), (1.9, 44), (2.5, -10), (3.2, 10), (4.0, 38), (bonk, 40), (bonk + 0.6, 48),
                   (7.3, 48)]}
    sides = {G: -2.7, M: 2.7}

    def level(name, t):
        keys = heights[name]
        for (ta, ya), (tb, yb) in zip(keys, keys[1:]):
            if ta <= t <= tb:
                return ya + (yb - ya) * smooth((t - ta) / (tb - ta))
        return keys[-1][1]

    fall = 7.25

    def ride(name):
        def where(t):
            drop = max(0.0, t - fall)
            wave = 0.0 if t > bonk else 0.12 * math.sin(t * (7 if name == G else 6))
            knock = 6 * math.exp(-(t - bonk) * 5) * math.cos((t - bonk) * 18) if t >= bonk else 0
            return cx + sides[name] + wave, cy + (level(name, t) + knock) / 16 + 1.2 * 9.5 * drop * drop
        return where

    whole = CRASH_AT - CLIMB_AT
    planet = "Соня"
    steps = [
        stage("hall", {"name": "Небо", "kind": "climb", "depth": "over", "at": at(cx, cy), "now": {"alt": 0, "gait": 1.3}},
              {"name": planet, "kind": "star", "depth": "over", "at": at(cx, cy - 30), "now": {"r": 44, "eye_l": 0, "eye_r": 0}},
              guest((cx + sides[G], cy + 4), 1, "over", flame=1), sage((cx + sides[M], cy + 5), -1, "over", flame=1)),
        do(0.0, to("Небо", 3.6, alt=1)), do(0.9, to("Небо", 0.6, gait=1.9)), do(1.9, to("Небо", 0.5, gait=2.7)),
        *path(G, whole, 0.0, ride(G)), *path(M, whole, 0.0, ride(M)),
        do(0.2, to(G, 0.3, flame=1.5)), do(1.55, to(M, 0.2, flame=2.2)), do(2.2, to(G, 0.3, flame=1.9)),
        # Бонк.
        *path(planet, 0.75, bonk - 0.75, lambda t: (cx, cy - 22 + (22 + 0.8) * t / 0.75)),
        do(bonk, now("Небо", gait=0), shake(6, 0.45), now(planet, tall=0.86, wide=1.08), to(planet, 0.35, tall=1, wide=1),
           to(G, 0.1, flame=0.25, tilt=-10), to(M, 0.1, flame=0.25, tilt=-10),
           burst("бонк", SPARKS, (cx, cy + 0.4), "over", count=16, life=0.7, wide=64, high=26, size=2)),
        do(bonk + 0.2, to(G, 0.4, tilt=0), to(M, 0.4, tilt=0)),
        do(bonk + 0.1, burst("сон", SNORE, (cx + 3.4, cy - 4.5), "over", count=2, life=0.9, wide=14, high=22, size=2)),
        do(bonk + 0.55, now(planet, eye_l=1, gx=-1, gy=1)), do(bonk + 0.85, to(planet, 0.12, gx=1)),
        do(bonk + 1.05, to(planet, 0.12, gx=-0.4)),
        do(bonk + 2.2, now(planet, eye_l=0)),
        do(fall - 0.16, now(G, flame=0), now(M, flame=0),
           burst("пшшГ", DUST, (cx + sides[G], cy + 5.2), "over", count=8, life=0.5, wide=10, high=16, size=1.5),
           burst("пшшМ", DUST, (cx + sides[M], cy + 5.2), "over", count=8, life=0.5, wide=10, high=16, size=1.5)),
        do(fall, to(G, 0.5, tilt=-14), to(M, 0.5, tilt=-14), now("Небо", gait=0)),
        do(fall + 0.3, burst("сон", SNORE, (cx + 3.4, cy - 4.5), "over", count=2, life=1.2, wide=14, high=22, size=2)),
    ]
    climb = cut("подъём", whole, (cx, cy, 5.0), steps,
                [(0.25, "race_g1", G), (1.6, "race_m1", M), (bonk + 0.65, "race_p1", planet)], moon=moon,
                board=(0.1, 0.9, 1.9, 2.7, 4.2, bonk + 0.05, bonk + 0.7, bonk + 1.6, fall, fall + 0.45, 8.0))

    # в) Посадка.
    land = 0.32
    steps = [
        stage("hall", guest((ground["guest"][0], 30), tilt=-14, mess=1), sage((ground["sage"][0], 27), tilt=-14, mess=1)),
        *path(G, land, 0.0, lambda t: (ground["guest"][0], 34 + (ground["guest"][1] - 34) * (t / land) ** 1.4)),
        *path(M, land + 0.1, 0.0, lambda t: (ground["sage"][0], 31 + (50 - 31) * (t / (land + 0.1)) ** 1.4)),
        do(land, shake(6, 0.5), to(G, 0.25, tilt=9), burst("пыльГ", DUST, (ground["guest"][0], 50), count=26, life=0.8, wide=44, high=20, size=2)),
        do(land + 0.1, to(M, 0.25, tilt=-9), burst("пыльМ", DUST, (ground["sage"][0], 50), count=26, life=0.8, wide=44, high=20, size=2)),
        do(land + 0.1, *[now(face_name(*c), lit=1, stare=1, gy=1) for c in FACES if c[0] < 5]),
        do(land + 0.25, burst("звёзды", SPARKS, (95.8, 47.5), count=10, life=1.3, wide=60, high=14, size=1)),
        do(2.05, to(G, 0.2, tilt=0), to(M, 0.2, tilt=0)), do(2.2, now(G, mess=0), now(M, mess=0),
           *[to(face_name(*c), 0.2, lit=0) for c in FACES]),
        do(2.2, burst("пуфГ", DUST, (ground["guest"][0], 48.4), count=8, life=0.3, wide=12, high=8),
           burst("пуфМ", DUST, (ground["sage"][0], 48.2), count=8, life=0.3, wide=12, high=8)),
    ]
    crash = cut("посадка", 2.6, (95.8, 47.6, 6.0), steps, [(0.72, "race_g2", G), (1.35, "race_m2", M)], moon=moon,
                board=(0.15, 0.4, 0.9, 1.6, 2.55))
    return [start, climb, crash]


# ------------------------------------------------------------------ 5. «ДАЙ ИМЯ»
STRIDE = 2.625                               # клеток в секунду при gait 1.9: так котик не скользит
LAMP_CELLS = {(0, y): T["LOG"] for y in range(-4, 0)} | {(x, y): D3.LAMP for x in (0,) for y in (-6, -5)}


def name_house(left, floor=D3.DREAM_ROW):
    """Домик в клетках: сиреневые стены, окошки, розовая крыша с ушками."""
    cells = {(x, y): S2.LILAC for x in range(left, left + 6) for y in range(floor - 4, floor)}
    for x in (left + 1, left + 4):
        for y in (floor - 3, floor - 2):
            cells[(x, y)] = S2.WINDOW
    for depth, inset in ((5, -1), (6, 0)):
        for x in range(left + inset, left + 6 - inset):
            cells[(x, floor - depth)] = S2.PINK
    for x in (left, left + 5):
        cells[(x, floor - 7)] = S2.PINK
    return cells


def outline(name, cells, **state):
    """Чертёж вещи: контур её клеток."""
    return {"name": name, "kind": "plan", "at": [0, 0], "plan": [[x, y, x, y] for x, y in cells], "now": {"lit": 0.8, **state}}


def name_shots():
    """Гость раздаёт имена. А его самого как зовут?"""
    row = D3.DREAM_ROW
    tree = {(x, y): t for (x, y), t in tree_cells(40).items()}
    house = name_house(45)
    lamp = {(56 + x, row + y): t for (x, y), t in LAMP_CELLS.items()}
    first = 34.4
    stop_at, meet = 7.35, 59.4
    here = first + STRIDE * stop_at
    twin = "Никто"
    swap = 9.75

    def walker(name, spot, face=1, **state):
        return {"name": name, "kind": "guest", "at": at(*spot), "face": face, "depth": "front",
                "now": {"sit": 0, "walk": 1, "gait": 1.9, **state}}

    def named(name, cells, start, sec=0.5):
        middle = sum(x for x, _y in cells) / len(cells) + 0.5
        return [*grow_steps(cells, start, sec, 3), do(start + 0.1, to(f"чертёж {name}", 0.35, lit=0)),
                do(start + 0.05, burst(f"искры {name}", SPARKS, (middle, row - 0.5), count=16, life=0.9, wide=46, high=90, size=2, spread=0.5)),
                do(start + sec, shake(1.2, 0.2))]

    steps = [
        wipe(tree, house, lamp),
        stage("dream", outline("чертёж дерево", tree), outline("чертёж дом", house), outline("чертёж фонарь", lamp),
              walker(twin, (meet, row), -1, ghost=1, walk=0, gait=0, open=0, lit=0.9), walker(G, (first, row))),
        do(0.0, move(G, (here, row), stop_at, True)),
        *named("дерево", tree, 1.05), *named("дом", house, 3.0), *named("фонарь", lamp, 5.15, 0.3),
        do(0.1, now(G, work=1)), do(1.2, now(G, work=0)), do(2.15, now(G, work=1)), do(3.1, now(G, work=0)),
        do(4.2, now(G, work=1)), do(5.3, now(G, work=0)),
        do(stop_at, now(G, walk=0, gait=0)),
        # «А ты кто?» — «А ты?»
        do(7.95, now(twin, open=0.4)), do(8.08, now(twin, open=1)),
        do(8.9, now(G, shut=1)), do(9.02, now(G, shut=0)),
        do(swap, now(G, ghost=1, open=1), now(twin, ghost=0, open=1),
           burst("искры имя", SPARKS, (meet, row - 0.5), count=20, life=1.0, wide=22, high=34, size=2)),
        do(10.55, {"name": twin, "face": 1}, now(twin, walk=1, gait=1.9), move(twin, (meet + STRIDE * 2.2, row), 2.2, True)),
    ]
    say = [(0.12, "name_g1", G), (2.15, "name_g2", G), (4.2, "name_g3", G), (6.7, "name_g4", G), (8.3, "name_g5", twin)]
    lead, zoom, high = 2.7, 5.6, 49.3
    lens = [(0, first + lead, high, zoom), (6.4, first + lead + STRIDE * 6.4, high, zoom, "ровно"),
            (7.6, (here + meet) / 2, 50.0, 7.0), (10.45, (here + meet) / 2, 50.0, 7.0), (12.2, meet + STRIDE * 1.65 + lead, high, zoom)]
    return [cut("name", 12.2, lens, steps, say, moon=(0.7, 0.17, 0.17),
                board=(0.05, 0.9, 1.4, 2.8, 3.5, 5.0, 5.6, 6.9, 7.7, 8.5, 9.6, 9.9, 10.9, 12.1))]


# ------------------------------------------------------------------ 6. «ПОСАДИЛ ЗВЕЗДУ»
def seed_shots():
    """Стоит отвернуться — растёт. Стоит обернуться — прячется."""
    home, hole = 510.4, 514.6
    ground, pit = hill_ground(int(home)), hill_ground(int(hole))
    near, far = (512.5, ground - 2.7, 7.0), (513.3, pit - 4.4, 4.0)
    lens = [(0, *near), (7.3, *near), (9.5, *far), (13.5, *far), (14.2, *near)]
    sprout, star, seed = "Росток", "Звезда", "Зёрнышко"
    paw_at = (home + 0.7, ground - 1.05)

    def arc(a, b, high, sec):
        return lambda t: (a[0] + (b[0] - a[0]) * t / sec, a[1] + (b[1] - a[1]) * t / sec - 4 * high * (t / sec) * (1 - t / sec))

    big = 7.0
    pops = [(big + 0.35, 14, 0.28), (big + 0.95, 27, 0.3), (big + 1.6, 42, 0.32), (big + 2.2, 54, 0.4)]
    steps = [
        (-0.2, D3.hero(511, 100)),                      # игровой Зелёнчик ждёт под холмом: в кадре только наш
        stage("murluga", {"name": star, "kind": "star", "depth": "back", "at": at(hole, pit + 0.6), "now": {"r": 0, "lie": 0.1}},
              {"name": sprout, "kind": "sprout", "depth": "back", "at": at(hole, pit), "now": {"rise": 0, "bud": 0}},
              {"name": "Лунка", "kind": "mound", "at": at(hole, pit), "now": {"filled": 0}},
              cat((home, ground), work=1), {"name": seed, "kind": "seed", "at": at(*paw_at), "now": {}}),
        # Зёрнышко летит в лунку.
        *path(seed, 0.42, 0.04, arc(paw_at, (hole, pit - 0.1), 1.6, 0.42), lambda t: {"spin": 500 * t}),
        do(0.47, {"name": seed, "remove": True}, now("Лунка", filled=1),
           burst("земля", DUST, (hole, pit), count=8, life=0.4, wide=12, high=10)),
        do(0.55, now(Z, work=0, mood=1)),
        # Ждёт.
        do(1.25, now(Z, mood=6), to(Z, 0.3, tilt=7)), do(1.6, move(Z, (home + 1.2, ground), 0.3)),
        # Отвернулся — пик!
        do(2.35, {"name": Z, "face": -1, "now": {"mood": 5, "tilt": 0}}),
        do(2.75, now("Лунка", stir=1)), do(2.95, to(sprout, 0.13, rise=1), now("Лунка", stir=0),
           burst("пик", SPARKS, (hole, pit - 0.6), count=6, life=0.5, wide=12, high=16)),
        # Обернулся — спрятался.
        do(3.65, to(sprout, 0.07, rise=0)), do(3.7, {"name": Z, "face": 1, "now": {"mood": 3}}), *hop(Z, 3.7, 3, 0.16),
        do(4.5, {"name": Z, "face": -1, "now": {"mood": 5}}),
        do(4.75, now(sprout, bud=1, mood=0), now("Лунка", stir=1)),
        do(4.92, to(sprout, 0.15, rise=1), now("Лунка", stir=0),
           burst("пик", SPARKS, (hole, pit - 1), count=8, life=0.5, wide=14, high=24)),
        do(5.3, now(sprout, mood=1)),
        # Снова обернулся: не успело одно ушко.
        do(5.72, to(sprout, 0.07, rise=0.12)), do(5.77, {"name": Z, "face": 1, "now": {"mood": 3}}), *hop(Z, 5.77, 3, 0.16),
        do(6.1, to(Z, 0.3, tilt=8)), do(6.35, to(sprout, 0.35, rise=0)),
        # Сдался.
        do(6.85, {"name": Z, "face": -1, "now": {"mood": 5, "tilt": 0}}), do(6.9, move(Z, (home, ground), 0.5), now(Z, walk=1, gait=1.6)),
        do(7.4, now(Z, walk=0, gait=0)),
    ]
    for k, (t, r, sec) in enumerate(pops):
        steps += [do(t, to(star, sec, r=r), shake(1.2 + k * 0.8, 0.35)),
                  do(t + sec, now(star, tall=1.07, wide=0.95), to(star, 0.2, tall=1, wide=1)),
                  do(t, burst(f"камешки{k}", PEBBLES, (hole, pit), count=6 + 3 * k, life=1.3, wide=26 + 26 * k, high=40 + 24 * k, size=1 + 0.5 * k, spread=0.4)),
                  do(t, burst(f"искры{k}", SPARKS, (hole, pit - 1), "back", count=8 + 3 * k, life=0.7, wide=30 + 28 * k, high=40 + 40 * k, size=2))]
    steps += [
        do(big + 0.3, now("Лунка", stir=1)), do(big + 0.5, now("Лунка", stir=0), {"name": "Лунка", "remove": True}),
        do(9.75, now(star, eye_l=1, eye_r=1, gx=-1, gy=1)),
        do(10.0, shake(2.2, 0.55)),
        do(10.35, now(Z, mood=2, gx=1), burst("испуг", BANG, (home, ground - 2), life=0.7, high=8, size=2, count=1, spread=0)),
        *hop(Z, 10.35, 5, 0.18),
        do(10.95, to(Z, 0.3, gx=-2)), do(11.45, {"name": Z, "face": 1, "now": {"gx": 1, "gy": 0}}), do(11.65, to(Z, 0.3, gy=-1)),
        do(11.7, to(star, 0.2, gx=-1, gy=0.8)),
        do(13.05, now(star, eye_l=2, eye_r=2)), do(13.05, now(Z, mood=1, smile=1)),
        # Хлоп — и снова зёрнышко в лапках.
        do(13.55, to(star, 0.16, r=4), burst("хлоп", SPARKS, (hole, pit - 3), count=22, life=0.7, wide=100, high=170, size=2),
           now(Z, work=1, mood=0, smile=0)),
        do(13.7, now(star, r=0), {"name": seed, "kind": "seed", "at": at(hole, pit - 4), "now": {}},
           {"name": "Лунка", "kind": "mound", "at": at(hole, pit), "now": {"filled": 0}}),
        *path(seed, 0.4, 13.7, arc((hole, pit - 4), paw_at, 1.2, 0.4), lambda t: {"spin": -600 * t}),
        do(14.12, now(seed, spin=0)),
    ]
    say = [(0.5, "seed_z1", Z), (7.45, "seed_z2", Z), (10.0, "seed_p1", star), (12.0, "seed_z3", Z)]
    return [cut("seed", 14.2, lens, steps, say, moon=(0.78, 0.2, 0.2),
                board=(0.03, 0.3, 1.8, 3.2, 3.8, 5.2, 5.9, 6.5, 7.6, 8.4, 9.3, 9.9, 10.5, 11.3, 12.3, 13.3, 13.75, 14.15))]


# ------------------------------------------------------------------ ПЕРВАЯ ЧАСТЬ: НОРЫ И КАМЕННЫЙ МУРЛИТ
TIM, KIR = "Тим", "Кир"
LOOK_TIM, LOOK_KIR = 73, 67                      # стражи нор — как в первой части
FLOOR1 = S1.FLOOR                                # пол зала (трава)
MOUTH = S1.cell_px(S1.HEAD_CX, 68)               # рот Мурлита: отсюда выходит Радужный кот, px
NICHE_AT = (S1.NICHE[0] + 0.5, S1.NICHE[1] + 0.55)   # где лежит зёрнышко в нише шеи (клетки)
BURROWS_WIDE = (336.5, 70.05, 3.8)               # голова целиком и котики у шеи


def kitty(name, spot, face=-1, look=None, depth="front", **state):
    """Котик-актёр: Зелёнчик (по умолчанию) или страж нор со своим окрасом."""
    order = {"name": name, "kind": "cat", "depth": depth, "at": at(*spot), "face": face, "now": dict(state)}
    if look is not None:
        order["now"]["look"] = look
    return order


def lob(a, b, high, sec):
    """Бросок по дуге из a в b (клетки) за sec секунд; high — высота дуги, клеток."""
    return lambda t: (a[0] + (b[0] - a[0]) * t / sec, a[1] + (b[1] - a[1]) * t / sec - 4 * high * (t / sec) * (1 - t / sec))


def seed_in():
    """Зёрнышко в нише — это аккумулятор первой части: луч через шею зажигает глаза Мурлита."""
    return {"build": [[*S1.NICHE, "Accumulator", 3]],
            "machine_set": [[*S1.NICHE, {"stored": 900.0, "color": 7, "mode": 1}]]}


def eyes(mode):
    """Глаза Мурлита: 1 — зёрнышко светит, 0 — погасло. Рубильник «копить» без входа всё равно
    отдаёт, поэтому гасим запасом: пустой накопитель луча не даёт."""
    if mode:
        return {"machine_set": [[*S1.NICHE, {"stored": 900.0, "color": 7, "mode": 1}]]}
    return {"machine_set": [[*S1.NICHE, {"stored": 0.0, "color": 0}]]}


def daylight(t, start, goal, sec, steps=8):
    """Норы светлеют или темнеют, как в первой части: время суток от start к goal за sec секунд."""
    return [(round(t + sec * k / steps, 4), {"time": round(start + (goal - start) * k / steps, 4), "freeze": True})
            for k in range(1, steps + 1)]


NOSE_SNORE = (S1.HEAD_CX + 1.8, 64.2)            # храп Мурлита — у носа, вверх и вправо


def glide(start, goal, speed, vel=(0.0, 0.0), near=6.0):
    """Радужный кот игры летит к точке, как в игре: мягкий подлёт (скорость не больше 3·расстояние,
    разгон 3·speed px/с²). Кадры до точки near px от цели → [(x, y)], скорость в конце."""
    x, y = start
    vx, vy = vel
    dots = []
    for _ in range(FPS * 4):
        dx, dy = goal[0] - x, goal[1] - y
        dist = math.hypot(dx, dy)
        if dist <= near:
            break
        want = min(speed, dist * 3.0)
        tx, ty = dx / dist * want, dy / dist * want
        gap = math.hypot(tx - vx, ty - vy)
        step = max(speed, 60.0) * 3.0 / FPS
        if gap <= step:
            vx, vy = tx, ty
        else:
            vx, vy = vx + (tx - vx) / gap * step, vy + (ty - vy) / gap * step
        x, y = x + vx / FPS, y + vy / FPS
        dots.append((x, y))
    return dots, (vx, vy)


def wake_shots():
    """Мурлит не просыпается от зёрнышка — только от рыбки. И то ненадолго."""
    zel_x, tim_x, kir_x, row = 339.5, 331.0, 341.4, FLOOR1
    wide, mid, near = BURROWS_WIDE, (338.4, 71.0, 5.0), (338.7, 71.9, 7.0)
    seed, fish = "Зёрнышко", "Рыбка"
    paw = (zel_x - 0.7, row - 1.05)
    fish_at = (kir_x - 0.66, row - 1.75)                  # над поднятой лапкой Кира
    fish_px = at(*fish_at)
    snore = {"count": 3, "life": 2.4, "wide": 26, "high": 56, "size": 2, "spread": 0.6, "glow": 1}
    # Радужный кот: из рта к рыбке, хап — и обратно в рот.
    hatch, speed = 7.15, 240.0
    there, vel = glide(MOUTH, fish_px, speed, near=7.0)
    grab = hatch + (len(there) + 1) / FPS
    back, _vel = glide(there[-1], MOUTH, speed, vel, near=5.0)
    home = grab + (len(back) + 1) / FPS
    steps = [
        (-0.2, D3.hero(386, row)),
        stage("burrows", kitty(Z, (zel_x, row), work=1), kitty(TIM, (tim_x, row), 1, LOOK_TIM),
              kitty(KIR, (kir_x, row), -1, LOOK_KIR), {"name": seed, "kind": "seed", "at": at(*paw), "now": {}}),
        # «Проснись, Мурлит!» — зёрнышко в нишу, глаза загораются.
        *path(seed, 0.4, 0.5, lob(paw, NICHE_AT, 0.2, 0.4)),
        do(0.92, {"name": seed, "remove": True}, now(Z, work=0),
           burst("искры", SPARKS, NICHE_AT, count=10, life=0.6, wide=18, high=20)),
        (0.92, seed_in()),
        *daylight(0.92, S1.DUSK, S1.DAY, 0.8),
        do(1.2, now(Z, mood=1), now(TIM, mood=1), now(KIR, mood=1)), *hop(TIM, 1.2, 4), *hop(KIR, 1.3, 4),
        # «Ещё пять минуточек…» — гаснут, храп.
        do(1.95, now(Z, mood=2, gy=-1), now(TIM, mood=2, gx=1, gy=-1), now(KIR, mood=2, gy=-1)),
        (3.55, eyes(0)),
        *daylight(3.55, S1.DAY, S1.DUSK, 0.5),
        do(3.8, burst("храп", SNORE, NOSE_SNORE, **snore)),
        do(4.0, now(Z, mood=5, gy=0), now(KIR, mood=5, gy=0)),
        # «Подъём!»
        do(4.2, now(TIM, mood=0, gx=0, gy=0, arms=2, gape=1), shake(2.2, 0.35)), *hop(TIM, 4.2, 10, 0.3),
        do(4.9, now(TIM, arms=0, gape=0, mood=5)),
        do(5.0, burst("храп", SNORE, NOSE_SNORE, **snore)),
        # «Кис-кис-кис… Рыбка!»
        do(5.45, now(KIR, arms=1, mood=1), now(Z, mood=0),
           {"name": fish, "kind": "fish", "at": fish_px, "face": -1, "now": {"wag": 1}}),
        (7.0, eyes(1)),
        *daylight(7.0, S1.DUSK, S1.DAY, 0.4),
        do(7.0, now(Z, mood=2, gy=-1), now(KIR, mood=2, gx=-1, gy=-1), now(TIM, mood=2, gx=1, gy=-1)),
        (hatch, {"cat": {"hatch": MOUTH, "speed": speed}}),
        (hatch + 1 / FPS, {"cat": {"to": fish_px, "speed": speed}}),
        do(grab, {"name": fish, "remove": True},
           burst("хап", SPARKS, fish_at, count=8, life=0.5, wide=16, high=14)),
        (grab, {"cat": {"to": MOUTH, "speed": speed}}),
        (home, {"cat": {"bye": True}}),
        (home + 0.05, eyes(0)),
        *daylight(home + 0.05, S1.DAY, S1.DUSK, 0.5),
        do(home + 0.1, now(KIR, mood=5, gx=0, gy=0), now(TIM, mood=3, gx=0, gy=0), now(Z, mood=3, gy=0)),
        do(home + 0.75, burst("храп", SNORE, NOSE_SNORE, **snore)),
        do(home + 1.0, now(KIR, arms=0)),
        # «Коты — они и в камне коты.» Зёрнышко — обратно в лапки.
        do(home + 1.3, now(Z, mood=0, smile=1)),
    ]
    take = home + 1.3 + 2.15
    steps += [
        (take, {"unbuild": [list(S1.NICHE)]}),
        do(take, {"name": seed, "kind": "seed", "at": at(*NICHE_AT), "now": {}}, now(Z, work=1, smile=0)),
        *path(seed, 0.4, take, lob(NICHE_AT, paw, 0.2, 0.4)),
        do(take + 0.5, now(TIM, mood=0), now(KIR, mood=0)),
    ]
    end = take + 0.95
    say = [(0.1, "wake_z1", Z), (1.45, "wake_c1", None), (4.2, "wake_t1", TIM), (5.45, "wake_k1", KIR),
           (home + 0.05, "wake_c2", None), (home + 1.3, "wake_z2", Z)]
    lens = [(0, *near), (1.1, *near), (1.14, *wide), (5.3, *wide), (5.34, *mid), (home + 1.15, *mid),
            (home + 1.19, *near), (end, *near)]
    return [cut("wake", round(end, 2), lens, steps, say,
                board=(0.05, 0.7, 1.3, 2.6, 3.9, 4.35, 5.6, 7.2, grab - 0.1, grab + 0.2, home - 0.1, home + 0.5,
                       home + 1.6, take + 0.2, end - 0.05))]


def dot_shots():
    """Зелёнчик не отдаёт зёрнышко. Кир знает, что работает на любого кота. На любого."""
    zel_x, tim_x, kir_x, row = 339.4, 341.0, 342.5, FLOOR1
    mid, wide = (339.9, 71.3, 5.5), BURROWS_WIDE
    zel_near, kir_near = (339.6, 72.2, 8.0), (341.4, 72.0, 7.5)
    seed, dot = "Зёрнышко", "Точка"
    gem = [round(kir_x * 16 - 10.5, 1), round(row * 16 - 24, 1)]     # осколок в поднятой лапке Кира
    floor = row - 0.04

    def spot(x):
        return {"name": dot, "at": at(x, floor)}

    def chase(start, sec, xs):
        """Точка бегает по полу: xs — опорные столбцы, между ними плавно."""
        out = []
        for k in range(frames_of(sec) + 1):
            u = k / frames_of(sec) * (len(xs) - 1)
            i = min(int(u), len(xs) - 2)
            out.append(do(start + k / FPS, spot(xs[i] + (xs[i + 1] - xs[i]) * smooth(u - i))))
        return out

    jump = 4.5
    steps = [
        (-0.2, D3.hero(386, row)),
        stage("burrows", kitty(Z, (zel_x, row), 1, work=1), kitty(TIM, (tim_x, row), -1, LOOK_TIM),
              kitty(KIR, (kir_x, row), -1, LOOK_KIR), {"name": seed, "kind": "seed", "at": at(zel_x + 0.7, row - 1.05), "now": {}}),
        # «Зёрнышко — в нишу!» — «Не сейчас.»
        do(0.1, now(TIM, arms=5)), do(1.45, now(TIM, arms=0)),
        do(1.6, now(Z, mood=4, smile=1), to(Z, 0.3, tilt=-7)),
        # Осколок красного кристалла — и точка на полу.
        do(2.55, now(KIR, arms=1, mood=3, smile=1),
           {"name": dot, "kind": "laser", "at": at(340.1, floor), "now": {"gem": 1, "fx": gem[0], "fy": gem[1], "beam": 1, "lit": 0}}),
        do(2.85, to(dot, 0.15, lit=1)),
        *chase(2.85, 0.4, [340.1, 340.4, 339.95, 340.2]),
        do(3.25, now(Z, mood=2, smile=0, gx=1, gy=1), to(Z, 0.12, tilt=0)), *hop(Z, 3.25, 3, 0.16),
        *chase(3.3, 0.55, [340.2, 339.6, 338.7]),
        do(3.55, now(Z, gx=0)), do(3.7, {"name": Z, "face": -1, "now": {"gx": 1}}),
        {"name": seed},
        # Охота: присел, виляет задом — прыг!
        do(3.9, to(Z, 0.2, tall=0.86, wide=1.1)),
        *[do(4.0 + k * 0.08, to(Z, 0.07, tilt=4 if k % 2 == 0 else -4)) for k in range(6)],
        do(jump, now(Z, arms=2, air=1, gape=1, tilt=0), to(Z, 0.1, tall=1.08, wide=0.94)),
        *path(Z, 0.38, jump, lob((zel_x, row), (zel_x - 0.3, row), 0.9, 0.38)),
        *path(seed, 0.4, jump, lob((zel_x - 0.7, row - 1.6), NICHE_AT, 0.7, 0.4), lambda t: {"spin": -700 * t}),
        do(jump + 0.38, now(Z, air=0, arms=0, gape=0), to(Z, 0.12, tall=1, wide=1), now(dot, lit=0),
           burst("пыль", DUST, (zel_x - 0.3, row), count=8, life=0.5, wide=20, high=8)),
        do(jump + 0.42, {"name": seed, "remove": True}, burst("искры", SPARKS, NICHE_AT, count=12, life=0.7, wide=20, high=24),
           shake(1.6, 0.3)),
        (jump + 0.42, seed_in()),
        *daylight(jump + 0.42, S1.DUSK, S1.DAY, 0.8),
        # Глаза Мурлита горят. «…Эй!»
        do(jump + 0.7, now(TIM, mood=1)), *hop(TIM, jump + 0.7, 4),
        do(jump + 1.1, now(Z, mood=2, gx=0, gy=1, arms=5)),
        do(jump + 1.6, now(Z, arms=0, gy=0), {"name": Z, "face": 1, "now": {"gx": 1}}),
        # «Работает каждый раз.» — и точка уже у его лап.
        do(jump + 3.55, to(dot, 0.12, lit=1), spot(kir_x - 0.2)),
        do(jump + 3.7, now(KIR, mood=2, smile=0, gx=0, gy=1)), *hop(KIR, jump + 3.7, 3, 0.16),
        *chase(jump + 3.9, 0.5, [kir_x - 0.2, kir_x + 0.6, kir_x + 1.3]),
        do(jump + 4.1, {"name": KIR, "face": 1, "now": {"gx": 1}}),
        do(jump + 4.2, to(KIR, 0.15, tall=0.86, wide=1.1)),
        *[do(jump + 4.3 + k * 0.08, to(KIR, 0.07, tilt=4 if k % 2 == 0 else -4)) for k in range(4)],
        do(jump + 4.65, now(KIR, air=1, tilt=0, gape=1), to(KIR, 0.1, tall=1.08, wide=0.94)),
        *path(KIR, 0.45, jump + 4.65, lob((kir_x, row), (kir_x + 3.2, row), 1.0, 0.45)),
        *[do(jump + 4.65 + k / FPS, {"name": dot, "now": {"fx": round((kir_x + 3.2 * k / frames_of(0.45)) * 16 + 10.5, 1),
                                                          "fy": gem[1]}}) for k in range(0, frames_of(0.45) + 1, 2)],
        *chase(jump + 4.65, 0.6, [kir_x + 1.3, kir_x + 3.6, kir_x + 5.2]),
        do(jump + 5.1, now(KIR, air=0), to(KIR, 0.1, tall=1, wide=1)),
        *path(KIR, 0.5, jump + 5.12, lob((kir_x + 3.2, row), (kir_x + 6.5, row), 0.8, 0.5)),
        do(jump + 5.0, now(TIM, mood=4, arms=4)), do(jump + 5.2, now(Z, mood=3)),
    ]
    steps = [one for one in steps if isinstance(one, tuple)]
    end = jump + 6.2
    say = [(0.1, "dot_t1", TIM), (1.6, "dot_z1", Z), (jump + 1.15, "dot_z2", Z), (jump + 2.05, "dot_k1", KIR)]
    lens = [(0, *mid), (jump + 0.55, *mid), (jump + 0.59, *wide), (jump + 1.0, *wide), (jump + 1.04, *zel_near),
            (jump + 1.95, *zel_near), (jump + 1.99, *kir_near), (jump + 4.4, *kir_near), (jump + 5.0, *mid), (end, *mid)]
    return [cut("dot", round(end, 2), lens, steps, say,
                board=(0.05, 1.9, 2.95, 3.4, 4.1, jump + 0.15, jump + 0.4, jump + 0.7, jump + 1.3, jump + 2.4,
                       jump + 3.8, jump + 4.45, jump + 4.9, end - 0.05))]


# ------------------------------------------------------------------ ВТОРАЯ ЧАСТЬ: ПУСТЫНЯ
WHEEL = "Колесо"
WATCH, PYH, PUH = "Смотритель", "Пых", "Пух"
NOZZLE_PX = [S2.WHEEL_AT[0] * 16, S2.NOZZLE[1] * 16]   # откуда бьёт гейзер, px


def folk(t, *orders):
    """Приказы существам игры (Смотритель, пыхтуны, струи) в секунду t."""
    return t, S2.folk(*orders)


# Ход колеса в «Без рыбки не крутим»: °/с обычного хода и хода за рыбку, секунды торможения, стопа и разгона,
# угол стопа (старший наверху). По нему же звук ставит скрип и щелчки спиц (star_shorts_score.py).
SPIN = {"w0": 300.0, "w1": 960.0, "slow": 2.0, "stop": 3.5, "go": 8.75, "ramp": 0.8, "rest": 720.0}


def wheel_turn(t):
    """Угол колеса, °, в секунду t: ровный ход, плавный стоп, покачивание на месте, разгон за рыбку."""
    w0, w1, rest = SPIN["w0"], SPIN["w1"], SPIN["rest"]
    slow, stop, go, ramp = SPIN["slow"], SPIN["stop"], SPIN["go"], SPIN["ramp"]
    start = rest - w0 * slow - w0 * (stop - slow) / 2
    if t < slow:
        return start + w0 * t
    if t < stop:
        s = t - slow
        return start + w0 * slow + w0 * s - w0 * s * s / (2 * (stop - slow))
    if t < go:
        s = t - stop
        return rest + 4.0 * math.exp(-5.0 * s) * math.sin(13.0 * s)
    s = t - go
    if s < ramp:
        return rest + w1 * s * s / (2 * ramp)
    return rest + w1 * ramp / 2 + w1 * (s - ramp)


def wheel_shots():
    """Колесо второй части крутят белые котики-работники — за рыбку, как в игре. Без рыбки не крутят."""
    hub = S2.WHEEL_AT
    wide, mid, near = (hub[0], 41.9, 4.5), (hub[0], 40.2, 6.0), (198.6, 37.55, 8.5)
    fish = "Рыбка"
    boss_mouth = (198.84, 37.69)                         # рот старшего, когда он наверху (клетки)
    go = SPIN["go"]
    end = 10.9
    toss, land = 6.6, 7.22
    spray = {"count": 26, "life": 0.9, "wide": 70, "high": 60, "size": 2, "spread": 0.5}
    steps = [
        (-0.2, D3.hero(170, S2.ground(170))),
        stage("desert", {"name": WHEEL, "kind": "wheel", "at": at(*hub), "now": {"turn": wheel_turn(0.0), "sing": 1, "crowd": 0,
                                                                                  "boss": 0}}),
        folk(-0.2, *S2.jet("geyser", NOZZLE_PX, 600, S2.GEYSER_WIDE)),
        *[do(k / FPS, now(WHEEL, turn=round(wheel_turn(k / FPS), 2))) for k in range(frames_of(end) + 1)],
        # Песня кончилась — колесо встало: старший наверху.
        do(2.35, now(WHEEL, sing=0)),
        folk(2.6, *S2.jet_off("geyser", len(S2.GEYSER_WIDE))),
        do(3.7, now(WHEEL, boss=3)),
        # «Не крутим!»
        do(5.5, now(WHEEL, crowd=3, sing=1, gape=1)), do(6.32, now(WHEEL, sing=0, gape=0)),
        # Рыбка — жалованье: прямо в рот.
        do(toss, {"name": fish, "kind": "fish", "at": at(203.4, 30.4), "face": -1, "now": {"wag": 1}}),
        do(toss + 0.15, now(WHEEL, boss=2, gx=1, gy=-1)),
        do(toss + 0.3, now(WHEEL, gape=1)),
        *path(fish, land - toss, toss, lob((203.4, 30.4), boss_mouth, 0.9, land - toss),
              lambda t: {"spin": -260 * t / (land - toss), "zoom": 1.0 - 0.6 * smooth((t - 0.4) / 0.22)}),
        do(land, {"name": fish, "remove": True}, now(WHEEL, gape=0, boss=6, smile=1),
           burst("сердечки", HEARTS, (198.9, 36.4), count=6, life=1.2, wide=18, high=22, size=1, spread=0.5)),
        do(7.5, now(WHEEL, smile=0)),
        # «Другое дело!» — и колесо летит.
        do(go, now(WHEEL, crowd=1, sing=1, boss=1)),
        folk(go + 0.3, *S2.jet("geyser", NOZZLE_PX, 950, (5, 9, 14))),
        do(go + 0.5, burst("брызги", DROPS, (hub[0], 36.2), **spray), shake(1.2, 0.5)),
        do(go + 1.3, burst("брызги2", DROPS, (hub[0] - 2.5, 40.5), **spray)),
        do(go + 1.7, burst("брызги3", DROPS, (hub[0] + 2.5, 40.0), **spray)),
    ]
    say = [(0.1, "wheel_w1", None), (3.95, "wheel_b1", WHEEL), (5.5, "wheel_w2", None), (7.5, "wheel_b2", WHEEL),
           (go + 0.15, "wheel_w3", None)]
    lens = [(0, *wide), (3.5, *wide), (3.75, *near), (5.42, *near), (5.46, *mid), (6.4, *mid), (6.44, *near),
            (go - 0.05, *near), (go - 0.01, *wide), (end, *wide)]
    one = cut("wheel", end, lens, steps, say,
              board=(0.05, 1.2, 2.6, 3.4, 4.3, 5.8, 6.9, 7.1, 7.4, 8.2, go + 0.4, go + 1.2, end - 0.05))
    one["stage"] = "wheel"
    return [one]


def scope_shots():
    """Смотритель ищет пыхтунов в подзорную трубу за тридевять барханов. А они — вот."""
    stair = lambda x: S2.stair_top(int(x))
    pyh_at, puh_at = (52.4, stair(52.4)), (54.3, stair(54.3))
    medium, wide = (49.8, 37.2, 7.0), (51.9, 39.0, 7.2)
    valley_a, valley_b = (110.0, 49.5, 3.0), (134.0, 49.5, 3.0)
    face = (pyh_at[0] - 1.4 * 7 / 16, pyh_at[1] - 1.4 * 14 / 16, 30.0)     # лицо Пыха во всю трубу
    tip = [round(S2.WATCHER_AT[0] * 16 + 34), round(S2.WATCHER_AT[1] * 16 - 7)]
    tube = "Труба"
    pov, peek, back = 1.5, 4.45, 5.9
    end = 10.3
    steps = [
        (-0.2, D3.hero(170, S2.ground(170))),
        stage("desert"),
        # «Добрые пыхтуны! Где же вы?» — и вид в трубу: пустая долина.
        folk(0.1, {"name": WATCH, "talk": D3.DUR["scope_c1"]}),
        do(pov, {"name": tube, "kind": "scope", "depth": "over", "at": at(*valley_a[:2]), "now": {"open": 0.3}},
           to(tube, 0.25, open=1)),
        folk(4.2, {"name": PYH, "out": 1, "now": True, "look": tip}),
        # Лицо во всю трубу. «Мы тут!»
        folk(peek + 0.5, {"name": PYH, "talk": D3.DUR["scope_p1"]}),
        do(back, {"name": tube, "remove": True}),
        # А они — вот. «И я!»
        folk(back + 0.2, {"name": PUH, "out": 1}),
        folk(back + 0.55, {"name": PUH, "talk": D3.DUR["scope_u1"], "look": tip}),
        folk(7.15, {"name": WATCH, "eyes": 0}), folk(7.45, {"name": WATCH, "eyes": 1}),
        folk(7.65, {"name": WATCH, "scope": False}),
        folk(8.0, {"name": WATCH, "talk": D3.DUR["scope_c2"]}),
        folk(9.15, {"name": PYH, "out": 0}), folk(9.25, {"name": PUH, "out": 0}),
        folk(9.6, {"name": WATCH, "scope": True}),
    ]
    say = [(0.1, "scope_c1", None), (peek + 0.5, "scope_p1", None), (back + 0.55, "scope_u1", None),
           (8.0, "scope_c2", None)]
    lens = [(0, *medium), (pov - 0.02, *medium), (pov, *valley_a), (peek - 0.02, *valley_b, "ровно"), (peek, *face),
            (back - 0.02, *face), (back, *wide), (9.6, *wide), (9.64, *medium), (end, *medium)]
    one = cut("scope", end, lens, steps, say,
              board=(0.05, 1.0, pov + 0.1, pov + 1.4, peek - 0.1, peek + 0.6, back + 0.1, back + 0.8, 7.3, 8.3,
                     9.4, end - 0.05))
    one["stage"] = "scope"
    one["folk"] = [{"name": WATCH, "kind": "watcher", "at": S2.feet(*S2.WATCHER_AT), "face": 1},
                   {"name": PYH, "kind": "pyh", "at": S2.feet(*pyh_at), "out": 0.0, "now": True, "face": -1},
                   {"name": PUH, "kind": "puh", "at": S2.feet(*puh_at), "out": 0.0, "now": True, "face": -1},
                   {"name": WATCH, "scope": True}]
    return [one]


HOME = {"burrows": (386, FLOOR1), "desert": (170, None)}      # где ждёт игровой Зелёнчик
LIGHT = {"burrows": 0.25, "desert": D3.HERO_LIGHT}


def build_more(cam, take, shots):
    """Декорации первой и второй частей (третья часть знает только свои): норы Мурлита и пустыня."""
    first = shots[0]["lens"][0]
    if take == "burrows":
        D3.clear_field(cam, (S1.HALL_X0 - 16, S1.TUNNEL[1] + 6))
        for act in S1.scene_setup():
            cam.act([act])
        cam.act([{"setup": {"fill": [318, FLOOR1 + 7, 392, FLOOR1 + 24, T["STONE"]]}}])   # камень ниже кадра
        look = {"time": S1.DUSK, "freeze": True}
        hero = D3.hero(*HOME[take])
    else:
        S2.MASKS.update(BD2.build())
        D3.clear_field(cam)
        cam.act(S2.desert_setup())
        look = {key: value for key, value in S2.scene(shots[0]["stage"], first[1:4]).items() if key != "cam"}
        hero = D3.hero(HOME[take][0], S2.ground(HOME[take][0]))
    cam.act([{"setup": {**hero, "clear_inv": True}}])
    setup = {**look, **S2.shot(*first[1:4], 0.0), **D3.cast({"light": LIGHT[take]})}
    if shots[0].get("folk"):
        setup["folk"] = shots[0]["folk"]
    cam.act([{"setup": setup}, {"wait": 0.3}])
    D3.warm_up(cam, shots)


# ------------------------------------------------------------------ ЗАПУСК
SHORTS = {"paw": ("hall", paw_shots), "odd": ("hall", odd_shots), "sage": ("hall", sage_shots), "race": ("hall", race_shots),
          "name": ("dream", name_shots), "seed": ("murluga", seed_shots),
          "wake": ("burrows", wake_shots), "dot": ("burrows", dot_shots),
          "wheel": ("desert", wheel_shots), "scope": ("desert", scope_shots)}


def film(code, mode, only=()):
    """Один ролик: раскадровка (board) или запись (movie)."""
    take, shots_of = SHORTS[code]
    D3.BASE = WORK / "run" / code / mode
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    D3.MASKS.update(BD.build())
    D3.dream_props = lambda: D3.clouds()                       # без вещей третьей части: здесь свои
    ENV.hide_videos_from_godot()
    RAW.mkdir(parents=True, exist_ok=True)
    shots = [one for one in shots_of() if not only or one["name"] in only]
    if not shots:
        raise SystemExit(f"{code}: нет планов {', '.join(only)}")
    # Номер растёт с каждой записью: монтаж берёт последнюю целую, у которой есть json.
    number = 1 + max([0, *[int(p.stem.rsplit("_", 1)[1]) for p in RAW.glob(f"{code}_*.avi")]])
    movie = RAW / f"{code}_{number:02d}.avi" if mode == "movie" else None
    board = None
    if mode == "board":
        board = WORK / "board" / code
        board.mkdir(parents=True, exist_ok=True)
        for one in shots:
            for old in board.glob(f"{one['name']}_*.png"):
                old.unlink()
    started = time.time()
    cam = D3.launch(take, VIEW, movie, D3.SIZES[VIEW])
    try:
        if take in ("burrows", "desert"):
            build_more(cam, take, shots)
        else:
            D3.build(cam, take, VIEW, shots)
        print(f"[ролик] {code}: декорация за {time.time() - started:.0f} с", flush=True)
        marks = D3.shoot(cam, take, VIEW, shots, board)
    finally:
        cam.quit()
    if movie is not None:
        state = {"short": code, "take": take, "fps": FPS, "order": [one["name"] for one in shots], "shots": marks}
        movie.with_suffix(".json").write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"[ролик] {code}: готово за {time.time() - started:.0f} с", flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--short", choices=list(SHORTS), required=True, help="какой ролик")
    ap.add_argument("--mode", choices=("board", "movie"), default="board", help="раскадровка или запись")
    ap.add_argument("--shots", default="", help="только эти планы раскадровки, через запятую")
    a = ap.parse_args()
    film(a.short, a.mode, [name for name in a.shots.split(",") if name])


if __name__ == "__main__":
    main()
