"""Съёмка «Звёздное зёрнышко 3» (сценарий — docs/video_star_seed_3.md).

Снимается так же, как вторая часть (tools/video/star2_director.py): один процесс tools/llm_play.gd с
ожиданием команд между кадрами, декорации — блоки игры, дали — маски (tools/video/star3_backdrop.py).
Гость, Мудрец, синие лица и Адеквит — tools/video/star3_folk.gd (setup "cast"); Мак и Роза — жители
игры (setup "folk"), Зелёнчик — сам герой, облик 8785.

Декорации строятся на месте луга x 14–232, каждая — в своём дубле: зал под красным месяцем (ночь),
мир без имён (утро, парящие острова и арки), ворота-мордочка. Мурлуга — та же, что во второй части
(meadow_setup), с холмом на левом берегу.
"""
import argparse
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star2_director as S2  # noqa: E402
import star3_backdrop as BD  # noqa: E402
from star3_lines import LINES, ROLES  # noqa: E402

ROOT = S2.ROOT
T = S2.T
CAST = "res://tools/video/star3_folk.gd"
WORLD_PACK = Path(__file__).resolve().parent / "star3_world.json"
# Свои блоки: пять от второй части (Мурлуга), дальше — кирпич зала, безымянный камень, красная листва.
BRICK, PALE, LEAVES = (T[f"CUSTOM_{k}"] for k in (5, 6, 7))
AIR, LAMP = T["AIR"], T["LIGHT_CRYSTAL"]

FIELD = (14, 232)                # столбцы, на которых стоят декорации
SKY_TOP, DEEP = 4, 78            # небо чистим с этого ряда, земля — до этого

# ------------------------------------------------------------------ ЗАЛ
HALL_FLOOR = 52                  # верх пола
STAIRS = (20, 63)                # лестница с неба: ступень на столбец, как у башни второй части
POOL = (71, 79)                  # бассейн, из которого поднимается лапа
POOL_BED = 56
DAIS = (91, 101)                 # возвышение Мудреца, две ступени
WALL = (88, 106)                 # стена синих лиц
WALL_TOP = 30
COLUMNS = ((66, 18), (86, WALL_TOP - 2), (107, WALL_TOP - 2))        # столбы: левый столбец, верх
GALLERY = (107, 140)             # галерея, откуда выходит Адеквит
GALLERY_TOP = 34
GALLERY_COLUMN = 119             # между колонной и простенком он умещается целиком, с экранами
PIER = 131                       # отсюда до конца галереи — простенок: за ним он ждёт выхода
PALE_ROWS = 2                    # капитель и балка — светлый камень

SAGE_AT = (96, HALL_FLOOR - 2)
PAW_AT = (75, HALL_FLOOR + 1.3)  # рука уходит под воду
GUEST_SPOT = (82, HALL_FLOOR - 1.2)
GUEST_AWAY = (78.6, HALL_FLOOR - 1.2)
ADEKVIT_SPOT = (85, HALL_FLOOR)


def stair_top(x):
    return HALL_FLOOR - (STAIRS[1] + 1 - x)


def column_cells(left, top, floor):
    """Столб в две клетки: кирпич, сверху капитель шире на клетку, внизу — плита."""
    cells = {}
    for y in range(top, floor):
        for x in (left, left + 1):
            cells[(x, y)] = BRICK
    for x in range(left - 1, left + 3):
        cells[(x, top)] = PALE
        cells[(x, floor - 1)] = PALE
    return cells


def hall_cells():
    cells = {}
    for x in range(STAIRS[0], STAIRS[1] + 1):
        for y in (stair_top(x), stair_top(x) + 1):
            if y < HALL_FLOOR:
                cells[(x, y)] = BRICK
    for left, top in COLUMNS:
        cells.update(column_cells(left, top, HALL_FLOOR))
    for x in range(WALL[0] - 3, WALL[1] + 4):             # балка над стеной лиц
        cells[(x, WALL_TOP - 2)] = PALE
        cells[(x, WALL_TOP - 1)] = BRICK
    cells.update(column_cells(GALLERY_COLUMN, GALLERY_TOP, HALL_FLOOR))
    for x in range(PIER, GALLERY[1] + 1):
        for y in range(GALLERY_TOP, HALL_FLOOR):
            cells[(x, y)] = PALE if y in (GALLERY_TOP, HALL_FLOOR - 1) else BRICK
    for x in range(GALLERY[0] + 2, GALLERY[1] + 2):       # балка галереи
        cells[(x, GALLERY_TOP - 1)] = PALE
        cells.setdefault((x, GALLERY_TOP), BRICK)
    for x in range(DAIS[0], DAIS[1] + 1):
        cells[(x, HALL_FLOOR - 1)] = BRICK
        if DAIS[0] < x < DAIS[1]:
            cells[(x, HALL_FLOOR - 2)] = PALE
    # Фонари: на столбах со стороны сцены и в галерее.
    for cell in ((68, 45), (85, 43), (109, 43), (GALLERY_COLUMN + 2, 43), (PIER - 1, 43)):
        cells[cell] = LAMP
    return cells


def hall_setup():
    """Партия setup: полоса луга становится залом под открытым небом."""
    x0, x1 = FIELD
    floor = {x: HALL_FLOOR for x in range(x0, x1 + 1)}
    return [
        {"setup": {"fill": [x0, SKY_TOP, x1, DEEP, AIR]}},
        {"setup": {"fill": [x0, HALL_FLOOR, x1, DEEP, BRICK]}},
        {"setup": {"fill": [POOL[0], HALL_FLOOR, POOL[1], POOL_BED - 1, AIR]}},
        {"setup": {"set": [[x, y, t] for (x, y), t in {**hall_cells(), **gate_cells()}.items()]}},
        {"setup": {"fill": [POOL[0], HALL_FLOOR, POOL[1], POOL_BED - 1, T["WATER"]]}},
        {"setup": {"relief": [[x, x, row] for x, row in floor.items()]}},
    ]


def faces():
    """Стена синих лиц: кирпич в тени, в нём ниши ровными рядами."""
    wide = WALL[1] - WALL[0] + 1
    orders = [{"name": "Стена", "kind": "slab", "depth": "wall", "at": at(WALL[0] + wide / 2, HALL_FLOOR),
               "now": {"wide": wide, "tall": HALL_FLOOR - WALL_TOP}}]
    for row in range(8):
        for col in range(7):
            orders.append({"name": f"лицо{row}_{col}", "kind": "face", "depth": "wall",
                           "at": [WALL[0] * 16 + 26 + col * 42, WALL_TOP * 16 + 30 + row * 40],
                           "now": {"who": (row * 3 + col * 2) % 5, "lit": 0}})
    return orders


# ------------------------------------------------------------------ МИР БЕЗ ИМЁН
DREAM_ROW = 52
ISLANDS = ((24, 79), (88, 152), (162, 197))          # острова: первый и последний столбец
ARCHES = ((92, 15, 17), (111, 19, 27), (134, 15, 21))    # левый столбец, ширина, высота в клетках
RED_TREE = 173                   # дерево с красными листьями
BOUGH_AT = (173.2, DREAM_ROW - 1.75)
CLIFF = ISLANDS[2][1]            # край скалы
SKERRIES = ((206, 47, 5), (216, 41, 7), (224, 50, 4))    # островки, что рождаются на глазах: середина, верх, полуширина
# Вещи, которых ещё нет: чертежи из клеток [x0, y0, x1, y1].
THINGS = {
    "дом": [[36, 48, 41, 51], [35, 47, 42, 47], [36, 46, 41, 46], [37, 45, 40, 45]],
    "мордочка": [[49, 46, 54, 49], [49, 45, 49, 45], [54, 45, 54, 45], [50, 50, 53, 51]],
    "дерево": [[64, 49, 64, 51], [62, 46, 66, 48], [63, 45, 65, 45]],
    "фонарь": [[73, 48, 73, 51], [72, 46, 74, 47]],
}


def island_cells(x0, x1, top, cliff=False):
    """Парящий остров: светлый верх, под ним кирпич, книзу сходится лодочкой; cliff — правый край отвесный."""
    cells = {}
    half = (x1 - x0) / 2
    for depth, share in enumerate((0, 0.03, 0.1, 0.2, 0.34, 0.5, 0.68, 0.84)):
        inset = share * half
        for x in range(x0, x1 + 1):
            ragged = ((x * 7 + depth * 5) % 5) * (0.5 if depth > 1 else 0)
            left = x0 + inset + ragged
            right = x1 - (inset * 0.25 if cliff else inset) - ragged * (0.4 if cliff else 1)
            if left <= x <= right:
                cells[(x, top + depth)] = PALE if depth == 0 else BRICK
    return cells


def arch_cells(left, wide, tall, floor=DREAM_ROW):
    """Огромная прямоугольная арка: два столба по три клетки и балка."""
    cells = {}
    top = floor - tall
    for y in range(top, floor):
        for x in range(left, left + wide):
            side = min(x - left, left + wide - 1 - x)
            if side < 3 or y < top + 3:
                cells[(x, y)] = BRICK if y in (top + 3, floor - 2) and side < 3 else PALE
    return cells


def grow(cells, floor=DREAM_ROW):
    """Порядок, в котором вещь собирается: снизу вверх, балка — от столбов к середине."""
    middle = sum(x for x, _y in cells) / len(cells)
    return sorted(cells, key=lambda c: (floor - c[1]) * 3 - abs(c[0] - middle) * 0.9 + (c[0] * 13 + c[1] * 7) % 5)


def tree_cells(x, floor=DREAM_ROW):
    """Дерево с красной листвой: ствол в клетку, крона — шапкой."""
    cells = {(x, y): T["LOG"] for y in range(floor - 6, floor)}
    for y, half in ((floor - 10, 1), (floor - 9, 3), (floor - 8, 4), (floor - 7, 4), (floor - 6, 3)):
        for k in range(-half, half + 1):
            cells.setdefault((x + k, y), LEAVES)
    return cells


def skerry_cells(cx, top, half):
    cells = {}
    for depth in range(half):
        for x in range(cx - half + depth, cx + half - depth + 1):
            cells[(x, top + depth)] = PALE if depth == 0 else BRICK
    return cells


def dream_setup():
    """Партия setup: небо до самого низа, в нём острова."""
    x0, x1 = FIELD
    cells = {}
    for k, (a, b) in enumerate(ISLANDS):
        cells.update(island_cells(a, b, DREAM_ROW, cliff=k == 2))
    cells.update(tree_cells(RED_TREE))
    return [
        {"setup": {"fill": [x0, SKY_TOP, x1, DEEP + 12, AIR]}},
        {"setup": {"relief": [[x0, x1, 170]]}},
        {"setup": {"set": [[x, y, t] for (x, y), t in cells.items()]}},
    ]


def clouds():
    """Облака, в которых стоят острова: дальние за ними, ближние перед ними."""
    orders = []
    rows = (("wall", 2, 50.4, 11, 1), ("wall", 1, 52.6, 8, 0), ("wall", 2, 57.0, 10, 1), ("front", 2, 62.6, 11, 1),
            ("front", 2, 66.4, 11, 2), ("front", 2, 70.6, 11, 2))
    for bank, (depth, size, row, step, tone) in enumerate(rows):
        for k, x in enumerate(range(FIELD[0] + 4, FIELD[1] - 2, step)):
            orders.append({"name": f"облако{bank}_{k}", "kind": "cloud", "depth": depth, "face": 1 if k % 2 else -1,
                           "at": at(x + (k * 7) % 5, row + ((k * 5) % 4) * 0.6),
                           "now": {"size": size - (k % 3 == 1), "tone": tone}})
    return orders


# ------------------------------------------------------------------ ВОРОТА-МОРДОЧКА
GATE_X = 172                     # середина ворот: стоят на том же полу, что и зал
GATE_COLUMNS = ((152, 32), (190, 32))


def gate_cells(cx=GATE_X, floor=HALL_FLOOR):
    """Мордочка котика из первой части (star_director.head_tiles), только рот — ворота в полный рост."""
    rows = {floor - 16: 7, floor - 15: 8}
    rows.update({y: 9 for y in range(floor - 14, floor)})
    mask = {(cx + k, y) for y, half in rows.items() for k in range(-half, half + 1)}
    for side in (-1, 1):                 # уши — ступеньками
        for y, half in ((floor - 17, 2), (floor - 18, 2), (floor - 19, 1), (floor - 20, 0)):
            mask |= {(cx + side * 6 + k, y) for k in range(-half, half + 1)}
    cells = {}
    for x, y in mask:
        edge = any((x + dx, y + dy) not in mask for dx, dy in ((1, 0), (-1, 0), (0, -1)))
        cells[(x, y)] = T["STEEL_WALL"] if edge else T["IRON_BLOCK"]
    for side in (-1, 1):
        for cell in ((cx + side * 6, floor - 17), (cx + side * 6, floor - 18), (cx + side * 7, floor - 8),
                     (cx + side * 6, floor - 8)):
            cells[cell] = T["COPPER_BLOCK"]      # изнанка ушей и румянец
        for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            cells[(cx + side * 4 + dx, floor - 11 + dy)] = T["STEEL_WALL"]
        cells[(cx + side * 4, floor - 11)] = LAMP
    for k in (-1, 0, 1):
        cells[(cx + k, floor - 9)] = T["COPPER_BLOCK"]      # носик
    for y in range(floor - 6, floor):                       # рот — проём в свете изнутри
        for k in range(-3, 4):
            if y > floor - 6 or abs(k) < 3:
                cells[(cx + k, y)] = AIR
    for left, top in GATE_COLUMNS:
        cells.update(column_cells(left, top, floor))
    for cell in ((154, 43), (189, 43)):
        cells[cell] = LAMP
    return cells


# ------------------------------------------------------------------ МУРЛУГА
HILL = (494, 539)                # холм на левом берегу: продолжает луг второй части (S2.MEADOW)
HILL_KEYS = ((494, 36), (504, 33), (513, 32), (523, 34), (532, 37), (539, 38))
HILL_HOUSE = (525, 28, 35)       # домик на ножке: левый столбец, пол, низ ножки


def hill_ground(x):
    for (xa, ya), (xb, yb) in zip(HILL_KEYS, HILL_KEYS[1:]):
        if xa <= x <= xb:
            return int(ya + (yb - ya) * S2.smooth((x - xa) / (xb - xa)) + 0.5)
    return HILL_KEYS[-1][1]


def murluga_setup():
    """Партия setup: берега, река и островок второй части, слева — холм с домиком."""
    x0, x1 = HILL
    deep = 66
    cells = {(x, y): S2.GRASS for x in range(x0, x1 + 1) for y in range(hill_ground(x), deep + 1)}
    cells.update(S2.house_cells(*HILL_HOUSE))
    return [
        {"setup": {"fill": [x0, 12, x1, deep, AIR]}},
        {"setup": {"set": [[x, y, t] for (x, y), t in cells.items()]}},
        {"setup": {"relief": [[x, x, hill_ground(x)] for x in range(x0, x1 + 1)]}},
    ] + S2.meadow_setup()


# ------------------------------------------------------------------ СВЕТ И ФОН
# Ночь зала: небо темнее и лиловее, чем над башней второй части, — на нём красный месяц. Час —
# самое начало ночи: звёзды уже есть, а мордочки ещё не тонут в темноте.
HALL_TIME = 0.63
HERO_LIGHT = 0.45                # какую долю ночи фонари снимают с героев
HALL_SKY = {
    "night": {"sky_top": "#141024", "sky_hor": "#4A2A48", "far1": "#40304F", "far_alt": "#372A48",
              "far2": "#2C2140", "mid1": "#231A35", "mid2": "#2E2347"},
    "dusk": {"sky_top": "#1E1638", "sky_hor": "#7A3A58", "far1": "#5A3E66", "far_alt": "#4C345A",
             "far2": "#3A2A4C", "mid1": "#2E2242", "mid2": "#3C2E56"},
}
# Мир без имён: лиловое утреннее небо и розовые облака.
DREAM_SKY = {
    "day": {"sky_top": "#6C62D8", "sky_hor": "#FFD0C4", "far1": "#FFC4CC", "far_alt": "#FFE0DA",
            "far2": "#F4A6C0", "mid1": "#B48AD8", "mid2": "#C8A6E8"},
}
STAGES = {
    "hall": {"time": HALL_TIME, "far": "far_hall", "mid": "mid_hall", "tones": HALL_SKY, "glow": "#FFC870"},
    "dream": {"time": S2.MORNING, "far": "far_dream", "mid": "mid_dream", "tones": DREAM_SKY},
    "murluga": {"time": S2.MORNING, "far": "far_meadow", "mid": "mid_meadow", "tones": S2.MEADOW_SKY},
}
MASKS = {}


def backdrop(name):
    st = STAGES[name]
    bd = {"reset": True, "far": MASKS[st["far"]], "mid": MASKS[st["mid"]],
          "colors": {phase: dict(tones) for phase, tones in st["tones"].items()}}
    if st.get("glow"):
        bd["glow"] = st["glow"]
    return bd


def scene(name, view, smooth_rate=0.0):
    """Склейка на декорацию: её свет, её фон и камера сразу в точке."""
    return {"time": STAGES[name]["time"], "freeze": True, "backdrop": backdrop(name), **S2.shot(*view, smooth_rate)}


def cast(*orders):
    return {"cast": {"script": CAST, "do": list(orders)}}


def at(x, row):
    """Точка актёра: столбец (дробный) и ряд клетки под ступнями → px мира."""
    return [round(x * 16, 1), round(row * 16, 1)]


def clear_field(cam, field=FIELD):
    """Мирно, без тумана; растения, рыбки, сундуки и постройки луга в полосе field — долой."""
    cam.act([{"setup": {"peace": True, "freeze": True, "rested": True, "fog": False, "quiet_card": True,
                        "reveal": [0, 0, 640, 110]}}, {"hud": False}])
    band = [field[0] - 1, field[1] + 1]
    cam.act([{"setup": {"hide": {"classes": ["SkyWreck", "RuinSign"], "plants": band, "critters": band,
                                 "lights": band}, "npc_hide": [5]}}])
    found = cam.act([{"setup": {"mprobe": [field[0], 0, field[1], DEEP]}}]).get("mprobe") or []
    if found:
        cam.act([{"setup": {"unbuild": [m["cell"] for m in found]}}])


# ------------------------------------------------------------------ СЪЁМКА: общие приёмы
FPS = 60
VID = ROOT / "videos" / "star-seed-3"
RAW, FEED, VOICE = VID / "raw", VID / "feed", VID / "voice"
BASE = ROOT / ".work" / "star3" / "run"
SIZES = {"wide": "1920x1080", "tall": "1080x1920"}      # YouTube и вертикаль
KEYS = {"влево": "65", "вправо": "68", "прыжок": "32"}

# Кто говорит: первая буква реплики → актёр выпуска. Лица названы в самих планах.
SPEAKERS = {"g": "Гость", "m": "Мудрец", "a": "Адеквит"}
# Каким голосом говорит лицо со стены (число who у актёра face).
FACE_VOICES = ("face_boy", "face_lady", "face_girl", "face_man", "face_queen")
DUR = {}                         # длина реплик, с


def frames_of(sec):
    return int(round(sec * FPS))


def do(t, *orders):
    """Приказы актёрам в секунду t от начала плана."""
    return t, cast(*orders)


def flight(name, points, start, sec, even=False, make=None):
    """Полёт по кривой Безье: точка на каждый кадр. make(доля) — что ещё приказать в этом кадре."""
    steps = []
    total = frames_of(sec)
    for k in range(total + 1):
        s = k / total if even else S2.smooth(k / total)
        row = [tuple(p) for p in points]
        while len(row) > 1:
            row = [((1 - s) * a[0] + s * b[0], (1 - s) * a[1] + s * b[1]) for a, b in zip(row, row[1:])]
        order = {"name": name, "at": at(*row[0])}
        if make is not None:
            order.update(make(k / total))
        steps.append((start + k / FPS, order))
    return steps


def fly(*args, **more):
    """flight() для актёров выпуска."""
    return [do(t, order) for t, order in flight(*args, **more)]


def carry(*args, **more):
    """flight() для жителей игры (Мак, Роза)."""
    return [(t, S2.folk(order)) for t, order in flight(*args, **more)]


def lips(key):
    """Открыт ли рот по записи голоса: [(секунда, 0 | 1)]. Громкость меряем по кадрам."""
    import wave
    import numpy as np
    with wave.open(str(VOICE / f"{key}.wav"), "rb") as voice:
        rate = voice.getframerate()
        data = np.frombuffer(voice.readframes(voice.getnframes()), dtype=np.int16).astype(float)
    step = rate // FPS
    count = max(1, len(data) // step)
    loud = np.array([np.sqrt(np.mean(data[k * step:(k + 1) * step] ** 2) + 1.0) for k in range(count)])
    loud = np.convolve(loud, np.ones(3) / 3.0, mode="same")
    near = np.array([loud[max(0, k - 9):k + 10].max() for k in range(count)])
    wide = (loud > 0.55 * near) & (loud > 0.12 * loud.max())
    out, state, since = [(0.0, int(wide[0]))], bool(wide[0]), 0
    for k in range(1, count):
        if bool(wide[k]) != state and k - since >= 4:       # рот не дрожит: положение держится 4 кадра
            state, since = bool(wide[k]), k
            out.append((k / FPS, int(state)))
    out.append((count / FPS, 0))
    return out


def talk(name, key, start):
    """Губы актёра по голосу key с секунды start."""
    return [do(start + t, {"name": name, "now": {"mouth": state}}) for t, state in lips(key)]


def cut(name, sec, lens, steps=(), say=(), moon=None, hold=(), fx=(), board=None, pre=0.2, cols=26):
    """План фильма. lens — кадр (столбец, ряд, зум) или ход камеры [(секунда, столбец, ряд, зум[, "ровно"])];
    say — [(секунда, реплика[, актёр])]: актёр None — голос за кадром; moon — планета в небе, тоже можно ходом;
    hold — [(секунда, клавиши героя)]; fx — [(секунда, звук)] для монтажа; board — секунды раскадровки;
    pre — разбег: столько секунд снимается до начала плана (свет на новом месте, река уже несёт);
    cols — ширина строки в пузыре, букв: узкий пузырь не заслоняет соседей.
    Приказы с отрицательным временем идут в разбеге."""
    keys = [(0.0, *lens)] if not isinstance(lens[0], (tuple, list)) else [tuple(k) for k in lens]
    moons = [(0.0, *moon)] if moon and not isinstance(moon[0], (tuple, list)) else [tuple(m) for m in moon or ()]
    return {"name": name, "sec": sec, "lens": keys, "steps": list(steps), "say": list(say), "moon": moons,
            "hold": list(hold), "fx": list(fx), "board": board or (0.05, sec / 2, sec - 0.05), "pre": pre, "cols": cols}


def camera_steps(keys, pre):
    """Ход камеры по ключам: склейка в первый, между остальными — плавно."""
    first = keys[0]
    steps = [do(-pre, {"lens": {"at": at(first[1], first[2]), "zoom": first[3]}})]
    for a, b in zip(keys, keys[1:]):
        if a[1:4] != b[1:4]:
            steps.append(do(a[0], {"lens": {"move": at(b[1], b[2]), "to": b[3], "sec": round(b[0] - a[0], 4),
                                            "even": len(b) > 4}}))
    return steps


def moon_steps(keys, red, pre):
    """Планета в небе: одна точка или плавный ход по кадрам."""
    if not keys:
        return []
    kind = {"red": red, **({"sun": 0} if red else {})}
    steps = [do(-pre, {"sky": {"moon": list(keys[0][1:4]), **kind}})]
    for a, b in zip(keys, keys[1:]):
        for k in range(1, frames_of(b[0] - a[0]) + 1):
            w = S2.smooth(k / frames_of(b[0] - a[0]))
            spot = [round(p + (q - p) * w, 5) for p, q in zip(a[1:4], b[1:4])]
            steps.append(do(a[0] + k / FPS, {"sky": {"moon": spot, **kind}}))
    return steps


def merge(into, setup):
    """Сложить приказы одного кадра в один setup: списки — подряд, остальное — новое поверх старого."""
    for key, value in setup.items():
        if key == "cast":
            into.setdefault("cast", {"script": CAST, "do": []})["do"].extend(value["do"])
        elif key in ("folk", "set", "say", "sprite"):
            into.setdefault(key, []).extend(value if isinstance(value, list) else [value])
        else:
            into[key] = value


def batch(one, view, red):
    """План → действия харнесса: по одному на кадр, в котором что-то приказано. Первый кадр — начало разбега."""
    pre = one["pre"]
    talk_style = {"hush": True, "say_style": {"cols": one["cols"], "clamp": [0.02, 0.98]}}
    steps = [(-pre, talk_style)] + camera_steps(one["lens"], pre) + moon_steps(one["moon"], red, pre) + one["steps"]
    for t, key, *who in one["say"]:
        name = who[0] if who else SPEAKERS.get(key[0])
        if name is None:
            continue
        steps += talk(name, key, t)
        if view == "wide" and key[0] != "a":        # у Адеквита надпись кладёт монтаж
            steps.append((t, {"say": {"who": f"@cast:{name}", "text": LINES[key][2], "t": DUR[key] + 0.45}}))
    lead = frames_of(pre)
    total = lead + frames_of(one["sec"])
    table = {0: {}}
    for t, setup in steps:
        frame = max(0, lead + frames_of(t))
        if frame < total:
            merge(table.setdefault(frame, {}), setup)
    held = {}
    for t, names in one["hold"]:
        frame = max(0, lead + frames_of(t))
        held[frame] = {KEYS[name]: 1 for name in names.split()}
        table.setdefault(frame, {})
    acts, keys = [], {}
    order = sorted(table)
    for frame, after in zip(order, order[1:] + [total]):
        keys = held.get(frame, keys)
        act = {"dur": (after - frame) / FPS, "frame": frame}
        if table[frame]:
            act["setup"] = table[frame]
        if keys:
            act["keys"] = keys
        acts.append(act)
    return acts


# ------------------------------------------------------------------ АКТЁРЫ ЗАЛА
def guest(spot=GUEST_SPOT, face=1, depth="front", **now):
    state = {"sit": 1, "chair": 1, "walk": 0, "gait": 0, "hush": 0, "shut": 0, "work": 0, "mouth": 0, **now}
    return {"name": "Гость", "kind": "guest", "depth": depth, "at": at(*spot), "face": face, "now": state}


def sage(**now):
    state = {"sit": 1, "turn": 1, "eyes": 1, "shut": 0, "work": 0, "mouth": 0, **now}
    return {"name": "Мудрец", "kind": "sage", "at": at(*SAGE_AT), "face": -1, "now": state}


def adekvit(spot=ADEKVIT_SPOT, face=-1, depth="front", **now):
    state = {"front": 1, "bow": 0, "mon": 1, "feed": 0, "gait": 0, "run": 0, "hop": 0, "mouth": 0, **now}
    return {"name": "Адеквит", "kind": "adekvit", "depth": depth, "at": at(*spot), "face": face, "now": state}


def paw(rise=1.0):
    return {"name": "Лапа", "kind": "paw", "depth": "back", "at": at(*PAW_AT), "now": {"rise": rise}}


def gone(*names):
    return [{"name": name, "remove": True} for name in names]


def face_name(row, col):
    return f"лицо{row}_{col}"


def face_who(row, col):
    return (row * 3 + col * 2) % 5


FACE_CELLS = [(row, col) for row in range(8) for col in range(7)]
MONKS = 8                        # сколько котиков в оранжевом выходит из ворот


def hall(*orders, lit=0.0):
    """Весь зал в нужном виде с первого кадра плана: каждый план можно переснять отдельно."""
    wall = [{"name": face_name(*cell), "now": {"lit": lit, "mouth": 0}} for cell in FACE_CELLS]
    named = {order.get("name") for order in orders}
    rest = [order for order in (paw(), sage(), guest()) if order["name"] not in named]
    away = gone(*[name for name in ("Адеквит", "Сон", *[f"Монах{k}" for k in range(MONKS)]) if name not in named])
    return do(0.0, *wall, *away, *rest, *orders)


def glow(cell, start, sec, lit=1.0):
    """Лицо загорается, пока говорит, и гаснет."""
    name = face_name(*cell)
    return [do(start, {"name": name, "to": {"lit": lit}, "sec": 0.12}),
            do(start + sec, {"name": name, "to": {"lit": 0.0}, "sec": 0.35})]


def chant(word, start, cells=FACE_CELLS):
    """Хор: каждое лицо шевелит губами своего голоса."""
    steps = []
    for who, voice in enumerate(FACE_VOICES):
        names = [face_name(*cell) for cell in cells if face_who(*cell) == who]
        for t, state in lips(f"choir_{word}_{voice}"):
            steps.append(do(start + t, *[{"name": name, "now": {"mouth": state}} for name in names]))
    return steps


RED_MOON = {"wide": (0.2, 0.24, 0.2), "tall": (0.3, 0.16, 0.11)}
BLOOM = 1.333                    # шаг Адеквита, циклов в секунду: копытце — каждые 3/16 с, в такт хору
TROT = 2.0                       # и его скорость, клеток в секунду


# ------------------------------------------------------------------ ЗАЛ: планы
def hall_shots(view):
    def pick(wide, tall):
        return wide if view == "wide" else tall

    moon = RED_MOON[view]
    talking = pick((83.2, 48.4, 5.333), (82, 48.3, 7.0))        # Гость крупно
    ruler = pick((96, 47.6, 5.333), (96, 46.8, 6.0))            # Мудрец крупно
    shots = []

    # 1. Звёзды, красный месяц, лестница с неба: кресло Гостя спускается в зал, из воды встаёт лапа.
    high = pick((0.62, 0.52, 0.2), (0.7, 0.36, 0.11))
    shots.append(cut(
        "небо", 8.25,
        pick([(0, 36, 17, 2.0), (0.8, 36, 17, 2.0), (6.2, 80, 45.4, 2.0)],
             [(0, 33, 20.5, 3.0), (0.8, 33, 20.5, 3.0), (6.2, 79.5, 42, 3.0)]),
        [hall(guest((18, 3)), paw(0.0), sage(turn=0, eyes=0)), *fly("Гость", ((18, 3), (70, 44), GUEST_SPOT), 0.4, 6.8),
         do(5.4, {"name": "Лапа", "to": {"rise": 0.55}, "sec": 2.6})],
        moon=[(0, *high), (0.8, *high), (6.2, *moon)], fx=[(0.4, "кресло"), (5.4, "лапа")],
        board=(0.6, 2.4, 4.0, 5.6, 8.1)))
    shots.append(cut(
        "раскройся", 1.75, pick((79, 47.4, 4.0), (78.6, 47.2, 5.0)),
        [hall(guest(face=-1), paw(0.55), sage(turn=0, eyes=0)), do(0.3, {"name": "Гость", "now": {"work": 1}}),
         do(0.35, {"name": "Лапа", "to": {"rise": 1.0}, "sec": 0.9})],
        say=[(0.35, "g01")], moon=moon, fx=[(0.35, "лапа вверх")]))
    # 2. Кресло Мудреца поворачивается, загораются красные глаза.
    shots.append(cut(
        "соединись", 5.25, pick([(0, 96, 47.3, 4.0), (2.2, 96, 47.3, 4.0), (5.0, 95.6, 47.6, 4.667)], ruler),
        [hall(sage(turn=0, eyes=0)), do(0.3, {"name": "Мудрец", "to": {"turn": 1}, "sec": 1.4}),
         do(1.7, {"name": "Мудрец", "to": {"eyes": 1}, "sec": 0.4})],
        say=[(2.2, "m01")], moon=moon, fx=[(0.3, "поворот"), (1.7, "глаза")], board=(0.2, 1.1, 4.0)))
    # 3. Стена подхватывает последнее слово — всё тише.
    lady, man, girl = (2, 5), (3, 2), (4, 5)
    shots.append(cut(
        "тревожит", 3.25, pick((97.5, 39, 2.667), (97.5, 40, 3.0)),
        [hall(), *glow(lady, 0.1, 0.85), *glow(man, 1.05, 0.95, 0.85), *glow(girl, 2.0, 0.85, 0.7)],
        say=[(0.15, "f01a", face_name(*lady)), (1.1, "f01b", face_name(*man)), (2.05, "f01c", face_name(*girl))],
        moon=moon, board=(0.5, 1.5, 2.5)))
    shots.append(cut(
        "глаза", 7.0, pick([(0, 83.2, 48.4, 5.333), (7.0, 83.0, 48.5, 6.0)], [(0, 82, 48.3, 7.0), (7.0, 82, 48.5, 8.0)]),
        [hall(), do(0.9, {"name": "Гость", "now": {"shut": 1}}), do(3.4, {"name": "Гость", "now": {"shut": 0}})],
        say=[(0.35, "g02")], moon=moon, board=(0.6, 2.4, 6.5)))
    shots.append(cut("звезда", 2.0, ruler, [hall()], say=[(0.25, "m02")], moon=moon))
    # 4. Лица наперебой называют звёзды.
    man, lady, boy = (2, 1), (2, 5), (4, 4)
    shots.append(cut(
        "миры", 4.0, pick((97.5, 38, 4.667), (97.5, 38, 5.0)),
        [hall(), *glow(man, 0.05, 1.1), *glow(lady, 0.85, 1.45), *glow(boy, 2.0, 1.7)],
        say=[(0.1, "f02a", face_name(*man)), (0.9, "f02b", face_name(*lady)), (2.05, "f02c", face_name(*boy))],
        moon=moon, board=(0.7, 1.7, 3.2)))
    # 5. «Тс-с… Нет»: из-за спины Гостя раскрывается вихрь, и кресло летит сквозь него.
    shots.append(cut(
        "тише", 2.5, talking,
        [hall(), do(0.1, {"name": "Гость", "now": {"hush": 1}}), do(1.7, {"name": "Гость", "now": {"hush": 0}}),
         do(1.9, dream(GUEST_SPOT[0], GUEST_SPOT[1] - 1.2, reach=0, gait=0.5), {"name": "Гость", "depth": "over"},
            {"name": "Сон", "to": {"reach": 70}, "sec": 0.6})],
        say=[(0.35, "g03")], moon=moon, fx=[(1.9, "вихрь")], board=(0.8, 2.0, 2.3)))
    shots.append(cut(
        "вихрь", 3.25, pick((80, 46, 3.333), (80, 46, 4.0)),
        [hall(dream(80, 46, gait=0.5), guest((80, 46.9), depth="over")),
         do(0.0, {"name": "Сон", "to": {"gait": 1.0}, "sec": 3.2}), *drift_by((80, 46.9), 3.25)],
        say=[(0.45, "g04", None)], moon=moon, fx=[(0.0, "вода")]))
    shots.append(cut(
        "огни", 2.75, pick((80, 46, 2.0), (80, 46, 2.667)),
        [hall(dream(80, 46, gait=1.0)), do(0.0, {"name": "Сон", "to": {"gait": 1.7}, "sec": 2.7})],
        moon=moon, fx=[(0.0, "свист")]))
    shots.append(cut(
        "туннель", 3.75, pick((80, 46, 3.333), (80, 46, 4.0)),
        [hall(dream(80, 46, tunnel=1, gait=0.9, wide=pick(1.6, 0.56)), guest((80, 46.9), depth="over")),
         do(0.0, {"name": "Сон", "to": {"gait": 1.6}, "sec": 3.0}),
         do(2.4, {"name": "Сон", "to": {"light": pick(100, 180)}, "sec": 1.3}), *drift_by((80, 46.9), 3.75)],
        moon=moon, fx=[(0.0, "туннель"), (2.4, "свет")], board=(0.4, 2.2, 3.1, 3.7)))

    # ---- возвращение из видения
    shots.append(cut(
        "рухнуло", 6.0, pick([(0, 89.5, 46.3, 3.0), (6.0, 93.5, 46.9, 3.667)], [(0, 89.5, 45.5, 3.0), (6.0, 94.5, 46.4, 5.0)]),
        [hall()], say=[(0.6, "m03")], moon=moon))
    shots.append(cut("о чём", 1.75, talking, [hall()], say=[(0.25, "g07")], moon=moon))
    shots.append(cut(
        "позовите", 2.0, pick((95.4, 47.4, 4.667), ruler),
        [hall(), do(0.2, {"name": "Мудрец", "now": {"work": 1}})], say=[(0.3, "m04")], moon=moon))
    # 6. Хор зовёт в такт копытцам, из-за колонны выходит Адеквит.
    shots.append(cut(
        "хор", 2.25, pick((97.5, 41.5, 2.0), (97.5, 40, 3.0)),
        [hall(), do(0.05, *[{"name": face_name(*cell), "to": {"lit": 1}, "sec": 0.3} for cell in FACE_CELLS]),
         *chant("adekvit", 0.375)], moon=moon, fx=[(0.0, "копытца"), (0.375, "адеквит")]))
    shots.append(cut(
        "выход", 4.5, pick([(0, 126.5, 46.4, 3.333), (4.5, 125, 46.4, 3.333)], (126.5, 45, 4.0)),
        [hall({**adekvit((135.5, HALL_FLOOR), depth="back", front=0, gait=BLOOM, feed=0.35),
               "move": at(135.5 - TROT * 4.5, HALL_FLOOR), "sec": 4.5, "even": True}, guest(GUEST_AWAY), lit=1),
         *chant("adekvit", 0.375), *chant("adekvit", 2.625)],
        moon=pick((0.47, 0.24, 0.2), (0.47, 0.17, 0.12)), fx=[(0.375, "адеквит"), (2.625, "адеквит")],
        board=(0.5, 1.8, 3.2, 4.4)))
    shots.append(cut(
        "стоп", 1.5, pick((86, 46.2, 2.667), (85, 45.5, 4.0)),
        [hall(adekvit(gait=BLOOM, feed=0.35), guest(GUEST_AWAY)), do(0.375, {"name": "Адеквит", "now": {"gait": 0}})],
        moon=moon, fx=[(0.375, "стоп")]))
    # 7. Оба уровня лица — и ближе к котику внутри, розовая рамка остаётся в кадре.
    close = pick([(0, 85, 47.9, 6.667), (0.3, 85, 47.9, 6.667), (1.5, 85, 48.0, 10.667)],
                 [(0, 85, 47.6, 8.0), (0.3, 85, 47.6, 8.0), (1.5, 85, 47.9, 14.0)])
    shots.append(cut(
        "достаточно", 2.75, close, [hall(adekvit(feed=0.35), guest(GUEST_AWAY))],
        say=[(0.4, "a01")], moon=moon, board=(0.2, 1.0, 2.2)))
    # 8. Поклон: голова ниже экранов; гаснут, писк, рябь — и холмы Мурлуги. Дальше камеру ведёт монтаж.
    shots.append(cut(
        "поклон", 4.8, pick((85, 48.2, 5.333), (85, 47.6, 7.0)),
        [hall(adekvit(feed=0.35), guest(GUEST_AWAY)), do(0.15, {"name": "Адеквит", "to": {"bow": 1}, "sec": 0.9}),
         do(1.1, {"name": "Адеквит", "to": {"feed": 0}, "sec": 0.1}), do(1.6, {"name": "Адеквит", "to": {"feed": 1}, "sec": 0.25}),
         do(FEED_AT, {"feed": {"dir": str(FEED / "холм"), "fps": FPS}}, {"name": "Адеквит", "to": {"feed": 2}, "sec": 0.4})],
        say=[(2.9, "m05", None)], moon=moon,
        fx=[(1.1, "погасли"), (1.35, "писк"), (1.6, "рябь"), (FEED_AT, "холмы")], board=(0.1, 0.8, 1.4, 2.1, 4.7)))

    # ---- снова в зале: на экранах — опустевший холм
    shots.append(cut(
        "навсегда", 8.75, pick([(0, 86, 46.2, 2.667), (1.1, 86, 46.2, 2.667), (3.0, 81.2, 48, 4.667)],
                               [(0, 85, 45.5, 4.0), (1.1, 85, 45.5, 4.0), (3.0, 83.2, 47.2, 5.2)]),
        [hall(adekvit(bow=1, feed=2), guest(GUEST_AWAY)),
         do(0.0, {"feed": {"dir": str(FEED / "розовый"), "fps": FPS, "from": EMPTY_AT}})],
        say=[(0.9, "g08")], moon=moon, board=(0.1, 1.4, 4.5, 8.6), cols=18))       # левый экран остаётся на виду
    shots.append(cut(
        "ступай", 6.5, pick((92, 46.4, 3.333), (89.3, 45.3, 3.7)),
        [hall(adekvit(bow=1, feed=2), guest(GUEST_AWAY)),
         do(0.0, {"feed": {"dir": str(FEED / "розовый"), "fps": FPS, "from": 60.0}}),
         do(1.5, {"name": "Адеквит", "to": {"bow": 0}, "sec": 0.8}), do(1.7, {"name": "Адеквит", "to": {"feed": 0}, "sec": 0.12}),
         do(2.6, {**adekvit(face=1, depth="back", front=0, gait=BLOOM * 1.2),     # уходит за стену лиц
                  "move": at(ADEKVIT_SPOT[0] + TROT * 1.2 * 3.9, HALL_FLOOR), "sec": 3.9, "even": True})],
        say=[(0.4, "m07")], moon=moon, fx=[(1.7, "погасли"), (2.6, "копытца")], board=(0.3, 2.2, 3.4, 6.2)))
    shots.append(cut(
        "отправимся", 4.5, pick((80, 46.5, 3.333), (78.6, 46.5, 5.0)),
        [hall(guest(GUEST_AWAY)), do(2.75, {"name": "Гость", "face": -1}),
         *fly("Гость", (GUEST_AWAY, (75.5, 50.6), (66, 38)), 2.8, 1.7)],
        say=[(0.35, "g09")], moon=moon, fx=[(2.8, "взлёт")], board=(0.5, 2.2, 3.7, 4.3)))
    # 9. Ворота-мордочка: выходят котики в оранжевом, над ними зеркальные шары.
    steps = [hall(guest(GUEST_AWAY))]
    for k in range(MONKS):
        start, side = 0.25 + k * 0.95, -1 if k % 2 == 0 else 1
        steps.append(do(start, {"name": f"Монах{k}", "kind": "monk", "depth": "wall", "face": side,
                                "at": at(GATE_X + 0.5, HALL_FLOOR), "now": {"walk": 1, "gait": 1.5, "lit": 0}}))
        steps.append(do(start + 0.35, {"name": f"Монах{k}", "depth": "front", "now": {"lit": 1}, "even": True, "sec": 12.0,
                                       "move": at(GATE_X + 0.5 + side * 2.07 * 12, HALL_FLOOR)}))
    shots.append(cut(
        "ворота", 8.25,
        pick([(0, 172.5, 48.2, 4.667), (1.5, 172.5, 48.2, 4.667), (5.2, 172.5, 41.9, 2.0)],
             [(0, 172.5, 47.6, 6.0), (1.5, 172.5, 47.6, 6.0), (5.2, 172.5, 42.5, 2.667)]),
        steps, moon=pick((0.2, 0.24, 0.2), (0.24, 0.14, 0.11)), fx=[(1.5, "луминара"), (4.5, "луминара")],
        board=(0.5, 2.0, 4.0, 8.0)))
    # Не для фильма: кадр обложки — лицо и оба включённых экрана.
    shots.append(cut(
        "обложка", 0.5, pick((85, 48.0, 5.333), (85, 47.6, 7.0)),
        [hall(adekvit(feed=2), guest((60, 20)), lit=1), do(0.0, {"feed": {"dir": str(FEED / "втроём"), "fps": FPS}})],
        moon=moon, board=(0.3,)))
    return shots


FEED_AT = 2.4                    # секунда «поклона», с которой экраны показывают холм с его первого кадра
EMPTY_AT = 3.0                   # с какой секунды плана «розовый» холм на экранах уже пуст


def dream(x, row, **now):
    """Вихрь или туннель во весь кадр: середина в точке (столбец, ряд)."""
    state = {"tunnel": 0, "reach": 4000, "light": 0, "wide": 1.6, "gait": 0.5, **now}
    return {"name": "Сон", "kind": "dream", "at": at(x, row), "now": state}


def drift_by(spot, sec):
    """Кресло покачивается в вихре."""
    steps = []
    for k in range(frames_of(sec)):
        t = k / FPS
        x = spot[0] + 1.1 * math.sin(t * 1.5) + 0.35 * math.sin(t * 3.7)
        row = spot[1] + 0.45 * math.sin(t * 2.3 + 0.6)
        steps.append(do(t, {"name": "Гость", "at": at(x, row)}))
    return steps


# ------------------------------------------------------------------ МИР БЕЗ ИМЁН: планы
def grow_steps(cells, start, sec, pause=4):
    """Вещь собирается сама: клетки встают порциями раз в pause кадров."""
    order = grow(cells)
    ticks = max(1, frames_of(sec) // pause)
    steps, done = [], 0
    for k in range(1, ticks + 1):
        upto = round(len(order) * k / ticks)
        if upto > done:
            steps.append((start + k * pause / FPS, {"set": [[x, y, cells[(x, y)]] for x, y in order[done:upto]]}))
            done = upto
    return steps


def wipe(*things):
    """Убрать вещи до того, как они родятся."""
    return 0.0, {"set": [[x, y, AIR] for cells in things for x, y in cells]}


def dream_shots(view):
    def pick(wide, tall):
        return wide if view == "wide" else tall

    moon = pick((0.72, 0.26, 0.3), (0.7, 0.17, 0.17))
    walk = 2.625                 # клеток в секунду: столько котик проходит при gait 1.9
    shots = []

    def plan(name, t, lit, sec=0.8):
        return do(t, {"name": f"чертёж {name}", "to": {"lit": lit}, "sec": sec})

    start = 40.5
    shots.append(cut(
        "вещи", 9.0, pick([(0, 45, 45.6, 2.667), (9.0, 45 + walk * 9, 45.6, 2.667, "ровно")],
                          [(0, 42.5, 47, 4.0), (9.0, 42.5 + walk * 9, 47, 4.0, "ровно")]),
        [do(0.0, {**guest((start, DREAM_ROW), sit=0, walk=1, gait=1.9), "move": at(start + walk * 9, DREAM_ROW), "sec": 9.0,
                  "even": True}, *[{"name": f"чертёж {name}", "now": {"lit": 1 if name == "дом" else 0.35}} for name in THINGS]),
         plan("мордочка", 2.2, 1), plan("дерево", 6.4, 1)],
        say=[(0.7, "g05")], moon=moon, fx=[(0.0, "шаги"), (2.2, "чертёж"), (6.4, "чертёж")], board=(0.3, 3.0, 6.0, 8.8)))
    # Арки собираются на глазах; Гость идёт под ними совсем маленький.
    arches = [arch_cells(*arch) for arch in ARCHES]
    shots.append(cut(
        "арки", 5.25, pick((120, 40, 1.333), (120, 37, 2.0)),
        [wipe(*arches), do(0.0, {**guest((101, DREAM_ROW), sit=0, walk=1, gait=1.9),
                                 "move": at(101 + walk * 5.25, DREAM_ROW), "sec": 5.25, "even": True}),
         *grow_steps(arches[0], 0.1, 2.6), *grow_steps(arches[1], 0.7, 3.4), *grow_steps(arches[2], 1.5, 2.9)],
        moon=moon, fx=[(0.1, "растёт"), (0.7, "растёт"), (1.5, "растёт")], board=(0.1, 1.8, 3.2, 5.1)))
    shots.append(cut(
        "листья", 4.0, pick((171.6, 49.2, 5.333), (171.4, 48.6, 7.0)),
        [do(0.0, guest((170.2, DREAM_ROW), sit=0), {"name": "Ветка", "now": {"touch": 0}}),
         do(0.6, {"name": "Гость", "now": {"work": 1}}), do(0.9, {"name": "Ветка", "to": {"touch": 1}, "sec": 0.4}),
         do(3.0, {"name": "Ветка", "to": {"touch": 0}, "sec": 0.9})],
        moon=moon, fx=[(0.0, "ветер"), (0.9, "листья")], board=(0.4, 1.6, 3.8)))
    rocks = [skerry_cells(*one) for one in SKERRIES]
    shots.append(cut(
        "скала", 8.25, pick([(0, 208, 45, 1.667), (8.25, 205, 46.5, 2.0)], [(0, 201, 44, 2.667), (8.25, 200, 46, 3.333)]),
        [wipe(*rocks), do(0.0, guest((196.6, DREAM_ROW), sit=1, chair=0)),
         *grow_steps(rocks[0], 0.5, 1.8), *grow_steps(rocks[1], 2.2, 2.2), *grow_steps(rocks[2], 4.2, 1.6)],
        say=[(1.4, "g06")], moon=pick((0.62, 0.3, 0.36), (0.66, 0.2, 0.2)),
        fx=[(0.5, "растёт"), (2.2, "растёт"), (4.2, "растёт")], board=(0.3, 2.4, 4.6, 8.0)))
    return shots


# ------------------------------------------------------------------ МУРЛУГА: планы
def hero(x, row):
    return {"teleport": [[S2.ZEL, *S2.stand(x, row)]]}


def soft(name, spot, air=1.0, face=-1, **more):
    """Мак или Роза: ступни в точке (столбец, ряд)."""
    kind = "mak" if name == "Мак" else "roza"
    return {"name": name, "kind": kind, "at": S2.feet(*spot), "air": air, "now": True, "face": face, "drift": 0.0, **more}


NO_BLOATS = [{"name": "Мак", "remove": True}, {"name": "Роза", "remove": True}]


def murluga_shots(view):
    def pick(wide, tall):
        return wide if view == "wide" else tall

    sky = pick((0.78, 0.28, 0.36), (0.78, 0.2, 0.2))
    shots = []
    # 1. Зелёнчик бежит с холма к реке и прыгает. Первые FEED_AT секунд камера стоит: их же
    #    показывают экраны Адеквита. Вертикаль видит ровно середину широкого кадра.
    shots.append(cut(
        "холм", 5.5, pick([(0, 530, 34.5, 2.0), (FEED_AT, 530, 34.5, 2.0), (4.8, 547, 39, 2.0)],
                          [(0, 530, 34.5, 5.333), (FEED_AT, 530, 34.5, 5.333), (4.8, 553, 38.6, 3.0)]),
        [do(-0.2, *gone("Розовый")), (-0.2, {**hero(509, hill_ground(509)), **S2.folk(*NO_BLOATS)})],
        moon=pick(sky, (1.385, 0.28, 0.36)), hold=[(0.35, "вправо"), (3.78, "вправо прыжок"), (4.05, "вправо")],
        fx=[(0.5, "бег"), (4.75, "всплеск")], board=(2.4, 3.4, 3.8, 4.1, 4.4, 4.6, 4.7, 4.8, 5.0, 5.4)))
    # 2. Тот же островок, что в «Большой воде»: Мака и Розу несёт река.
    shots.append(cut(
        "островок", 3.75, pick(S2.MURLUGA_ISLET, (576, 41.5, 3.0)),
        [(-1.0, {**hero(571, S2.ISLET_ROW), **S2.folk(soft("Мак", (584.5, 45.9), drift=-24.0),
                                                      soft("Роза", (589.5, 45.9), drift=-24.0))})],
        moon=sky, hold=[(-1.0, "вправо"), (1 / FPS - 1.0, "")], fx=[(0.0, "река")], pre=1.0))
    # 3. Он помогает обоим выбраться: прыжок — и надувашка вылетает из воды на траву.
    out = S2.ISLET_ROW
    shots.append(cut(
        "помощь", 5.25, pick((574, 42.6, 3.333), (573.5, 41.6, 5.0)),
        [(-1.0, {**hero(570.4, out), **S2.folk(soft("Мак", (577.4, 45.9)), soft("Роза", (581.4, 45.9)))}),
         *carry("Мак", ((577.4, 45.9), (576.2, 39.5), (573.0, out)), 1.5, 0.75, even=True),
         *carry("Роза", ((581.4, 45.9), (578.6, 38.5), (575.0, out)), 3.2, 0.85, even=True)],
        say=[(0.4, "m06", None)], moon=sky,
        hold=[(-1.0, "вправо"), (1 / FPS - 1.0, ""), (1.35, "прыжок"), (1.5, ""), (3.05, "прыжок"), (3.2, "")],
        fx=[(1.5, "всплеск"), (2.25, "шлёп"), (3.2, "всплеск"), (4.05, "шлёп")], board=(0.1, 1.8, 2.4, 3.6, 4.4, 5.1),
        pre=1.0))
    # 4. Все трое во весь рост, за рекой — домики.
    shots.append(cut(
        "втроём", 3.0, pick((579, 40.8, 2.667), (574.5, 40.6, 4.0)),
        [(-0.2, {**hero(570.4, out), **S2.folk(soft("Мак", (573.0, out), air=0.6), soft("Роза", (575.0, out), air=0.6))}),
         (0.3, S2.folk({"name": "Мак", "air": 1.0, "sec": 0.9})), (0.7, S2.folk({"name": "Роза", "air": 1.0, "sec": 0.9}))],
        moon=sky, hold=[(-0.2, "вправо"), (1 / FPS - 0.2, ""), (1.7, "прыжок"), (1.8, ""), (2.4, "прыжок"), (2.5, "")],
        fx=[(0.3, "надулись")], board=(0.1, 1.5, 2.9)))
    # 5. На холме — такой же розовый, но без экранов: постоял и ускакал.
    run, away = 9.7, 0.95        # к последнему кадру хвост уже за краем: этот кадр остаётся на экранах
    path = [(523.0 - run * k / FPS, k) for k in range(frames_of(3.75 - away))]
    shots.append(cut(
        "розовый", 3.75, pick((520, 32.5, 2.0), (519.5, 32, 3.0)),
        [(0.0, {**hero(511, 100), **S2.folk(*NO_BLOATS)}), do(0.0, {**adekvit((523, hill_ground(523)), front=0, mon=0), "name": "Розовый"}),
         do(away, {"name": "Розовый", "now": {"run": 1, "gait": 3.0}}),
         *[do(away + k / FPS, {"name": "Розовый", "at": at(x, hill_ground(max(HILL[0], x)))}) for x, k in path]],
        moon=sky, fx=[(away, "галоп")], board=(0.3, 1.3, 2.2, 3.6)))
    return shots


# ------------------------------------------------------------------ ДУБЛИ
# Дубль — одна декорация: один процесс игры и одна запись. Экраны Адеквита показывают настоящую
# Мурлугу, поэтому сначала снимается её широкий дубль, потом зал.
TAKES = {"murluga": murluga_shots, "dream": dream_shots, "hall": hall_shots}
HERO_HOME = {"murluga": (511, 32), "dream": (20, 100), "hall": (230, HALL_FLOOR)}      # где ждёт Зелёнчик
BALLS = ((157.5, 33), (162, 40), (183, 40), (187.5, 33))        # зеркальные шары над воротами
FEEDS = ("холм", "розовый", "втроём")                           # что показывают экраны Адеквита
SCREEN = (192, 108)              # кадр экрана: сам экран 48×27, с запасом на крупный план
# Планы фильма по порядку: (дубль, план, с какой секунды плана начинается фильм).
STORY = (
    ("hall", "небо", 0.0), ("hall", "раскройся", 0.0), ("hall", "соединись", 0.0), ("hall", "тревожит", 0.0),
    ("hall", "глаза", 0.0), ("hall", "звезда", 0.0), ("hall", "миры", 0.0), ("hall", "тише", 0.0),
    ("hall", "вихрь", 0.0), ("hall", "огни", 0.0), ("hall", "туннель", 0.0),
    ("dream", "вещи", 0.0), ("dream", "арки", 0.0), ("dream", "листья", 0.0), ("dream", "скала", 0.0),
    ("hall", "рухнуло", 0.0), ("hall", "о чём", 0.0), ("hall", "позовите", 0.0), ("hall", "хор", 0.0),
    ("hall", "выход", 0.0), ("hall", "стоп", 0.0), ("hall", "достаточно", 0.0), ("hall", "поклон", 0.0),
    ("murluga", "холм", FEED_AT), ("murluga", "островок", 0.0), ("murluga", "помощь", 0.0),
    ("murluga", "втроём", 0.0), ("murluga", "розовый", 0.0),
    ("hall", "навсегда", 0.0), ("hall", "ступай", 0.0), ("hall", "отправимся", 0.0), ("hall", "ворота", 0.0),
)


def hall_props():
    """Что стоит в зале и у ворот весь дубль."""
    return [{"light": HERO_LIGHT}] + faces() + [
        {"name": "Проём", "kind": "slab", "depth": "wall", "at": at(GATE_X + 0.5, HALL_FLOOR),
         "now": {"wide": 9, "tall": 7, "lit": 1}},
        *[{"name": f"Шар{k}", "kind": "ball", "at": at(*spot), "now": {"cord": 200, "zoom": 2}}
          for k, spot in enumerate(BALLS)],
    ]


def dream_props():
    """Облака, чертежи вещей и ветка — весь дубль."""
    return clouds() + [
        *[{"name": f"чертёж {name}", "kind": "plan", "at": [0, 0], "plan": rects, "now": {"lit": 0.35}}
          for name, rects in THINGS.items()],
        {"name": "Ветка", "kind": "bough", "at": at(*BOUGH_AT), "face": -1},
    ]


def build(cam, take, view, shots):
    """Декорация дубля: блоки, свет, фон и всё, что стоит в ней от плана к плану."""
    colors = {f"@cast:{name}": ROLES[key][1] for key, name in SPEAKERS.items()}
    for one in shots:
        colors.update({f"@cast:{who[0]}": ROLES["f"][1] for _t, _key, *who in one["say"] if who and who[0]})
    if take == "murluga":
        clear_field(cam, (HILL[0], 639))
    else:
        clear_field(cam)
    for act in {"hall": hall_setup, "dream": dream_setup, "murluga": murluga_setup}[take]():
        cam.act([act])
    cam.act([{"setup": {"teleport": [[S2.ZEL, *S2.stand(*HERO_HOME[take])]], "clear_inv": True, "say_colors": colors}}])
    first = shots[0]["lens"][0]
    setup = scene(take, first[1:4])
    if take == "murluga":
        setup.update(S2.folk(*S2.house_jets()))
    else:
        setup.update(cast(*{"hall": hall_props, "dream": dream_props}[take]()))
    cam.act([{"setup": setup}, {"wait": 0.3}])
    warm_up(cam, shots)


def warm_up(cam, shots):
    """Показать камере все места съёмки: свет клеток игра досчитывает, когда место впервые в кадре."""
    seen = set()
    for one in shots:
        for key in one["lens"]:
            if key[1:4] not in seen:
                seen.add(key[1:4])
                cam.act([{"setup": cast({"lens": {"at": at(key[1], key[2]), "zoom": min(key[3], 3.0)}})}, {"wait": 0.2}])
    cam.act([{"wait": 0.4}])


class Cat(S2.Cat):
    """Кот режиссёра на любой машине: окно рисуется и без записи — раскадровке нужны кадры."""

    def start(self, args, env, movie=None, fps=FPS, size=SIZES["wide"], **_more):
        shutil.rmtree(self.io, ignore_errors=True)
        self.io.mkdir(parents=True)
        cmd = [str(ENV.GODOT), "--path", str(ROOT), "--audio-driver", "Dummy", "--rendering-method", "gl_compatibility",
               "--resolution", size, "--fixed-fps", str(fps)]
        cmd += ["--write-movie", str(movie)] if movie else ["--disable-vsync"]
        cmd += ["--script", "res://tools/llm_play.gd", "--", f"--mp={self.role}", f"--nick={self.nick}",
                f"--io={self.io.as_posix()}", f"--res={size}"] + args
        self.log = open(self.io.parent / f"{self.name}.log", "w", encoding="utf-8", errors="replace")
        self.proc = subprocess.Popen(cmd, stdout=self.log, stderr=subprocess.STDOUT, cwd=ROOT, env={**os.environ, **env})


MOVIE_QUALITY = 0.95             # качество кадров Movie Maker (в проекте — обычное, 0.75)


def launch(take, view, movie=None, size=None):
    """Одиночная игра с ожиданием команд между кадрами."""
    base = BASE / f"{take}_{view}"
    base.mkdir(parents=True, exist_ok=True)
    cam = Cat("zel", S2.ZEL, base / "zel", "single")
    home = str(base / "home")
    override = ROOT / "override.cfg"            # качество записи Godot берёт только из настроек проекта
    mine = movie is not None and not override.exists()
    if mine:
        override.write_text(f"[editor]\nmovie_writer/video_quality={MOVIE_QUALITY}\n", encoding="utf-8")
    try:
        cam.start([f"--look={S2.ZEL_LOOK}", "--seed=31337", "--biome=meadow", "--real-files", "--step",
                   f"--world={WORLD_PACK.as_posix()}"], {"APPDATA": home, "XDG_DATA_HOME": home},
                  movie=movie, size=size or SIZES[view])
        cam.wait_ready(300)
    finally:
        if mine:
            override.unlink()
    return cam


def split(acts, stops):
    """Порезать действия плана в кадрах stops: конец каждой части — кадр раскадровки."""
    parts, part, stops = [], [], sorted(set(stops))
    for act in acts:
        frame, end, piece = act["frame"], act["frame"] + frames_of(act["dur"]), dict(act)
        while stops and frame < stops[0] <= end:
            stop = stops.pop(0)
            parts.append(part + [{**piece, "dur": (stop - frame) / FPS}])
            part, frame = [], stop
            piece = {"dur": (end - stop) / FPS, "frame": stop, **({"keys": act["keys"]} if act.get("keys") else {})}
        if end > frame:
            part.append(piece)
    return parts


def clean(acts):
    return [{key: value for key, value in act.items() if key != "frame"} for act in acts]


def shoot(cam, take, view, shots, board=None):
    """Снять планы подряд. board — папка раскадровки: вместо записи кадры в заданные секунды планов."""
    marks = {}
    for one in shots:
        acts = batch(one, view, take == "hall")
        if board is None:
            ack = cam.act(clean(acts), timeout=1800)
            marks[one["name"]] = {"start": ack["start_frame"] + frames_of(one["pre"]), "frames": frames_of(one["sec"])}
        else:
            stops = [frames_of(one["pre"]) + min(frames_of(one["sec"]), max(1, frames_of(t))) for t in one["board"]]
            for k, part in enumerate(split(acts, stops)):
                ack = cam.act(clean(part), timeout=1800)
                shutil.copyfile(cam.io / f"shot_{cam.seq}.png", board / f"{one['name']}_{k}.png")
                spot = ((ack.get("status") or {}).get("player") or {}).get("pos") or [0, 0]
                print(f"   {one['board'][k]:.2f} с: герой ({spot[0] / 16:.1f}, {spot[1] / 16:.1f})", flush=True)
        print(f"[план] {one['name']} {one['sec']} с", flush=True)
    return marks


def numbered(take, view, ext):
    """Дубли по номеру, чтобы, например, десятая досъёмка шла после девятой."""
    prefix = f"{take}_{view}_"
    return {int(p.stem[len(prefix):]): p for p in RAW.glob(f"{prefix}*.{ext}") if p.stem[len(prefix):].isdigit()}


def reels(take, view):
    """Записи дубля: {план: (файл, отметка)}. Доснятые планы (дубль_вид_2, _3 …) заменяют прежние."""
    found = {}
    later = numbered(take, view, "json")
    first = RAW / f"{take}_{view}.json"
    books = [first] if first.is_file() else []
    books.extend(later[k] for k in sorted(later))
    if not books:
        raise FileNotFoundError(f"Нет записанных планов {take} ({view}) в {RAW}")
    for book in books:
        for name, mark in json.loads(book.read_text(encoding="utf-8"))["shots"].items():
            found[name] = (book.with_suffix(".avi"), mark)
    return found


def reel_name(take, view):
    """Пишем рядом даже при полной пересъёмке. Старый монтаж работает, пока нет нового JSON."""
    base = f"{take}_{view}"
    used = [*numbered(take, view, "json"), *numbered(take, view, "avi")]
    if not used and not any((RAW / f"{base}.{ext}").exists() for ext in ("avi", "json")):
        return base
    return f"{base}_{max([1, *used]) + 1}"


def feed():
    """Экраны Адеквита: маленькие кадры снятой Мурлуги (широкий дубль), 60 в секунду."""
    shot = reels("murluga", "wide")
    for name in FEEDS:
        folder = FEED / name
        shutil.rmtree(folder, ignore_errors=True)
        folder.mkdir(parents=True)
        movie, mark = shot[name]
        first = mark["start"]
        last = first + mark["frames"] - 1
        subprocess.run([str(ENV.FFMPEG), "-v", "error", "-i", str(movie), "-an", "-vf",
                        f"select='between(n,{first},{last})',scale={SCREEN[0]}:{SCREEN[1]}:flags=area",
                        "-fps_mode", "passthrough", str(folder / "%04d.png")], check=True)
        print(f"[экран] {name}: {len(list(folder.glob('*.png')))} кадров", flush=True)


def film(take, view, mode, names=()):
    """Один дубль: записать (movie) или снять раскадровку (board) — весь или только планы names."""
    for key in [*LINES, *[f"choir_{word}_{voice}" for word in ("adekvit", "luminara") for voice in FACE_VOICES]]:
        DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    MASKS.update(BD.build())
    RAW.mkdir(parents=True, exist_ok=True)
    ENV.hide_videos_from_godot()
    shots = [one for one in TAKES[take](view) if not names or one["name"] in names]
    unknown = set(names) - {one["name"] for one in shots}
    if unknown:
        raise SystemExit(f"{take}: нет планов {', '.join(sorted(unknown))}")
    movie = RAW / f"{reel_name(take, view)}.avi" if mode == "movie" else None
    board = None
    if mode == "board":
        board = BASE.parent / "stills" / "board" / view
        board.mkdir(parents=True, exist_ok=True)
        for one in shots:
            for old in board.glob(f"{one['name']}_*.png"):
                old.unlink()
    started = time.time()
    # Раскадровке широкого кадра хватает четверти точек; вертикаль считает клетки от своего размера.
    cam = launch(take, view, movie, "960x540" if board and view == "wide" else SIZES[view])
    try:
        build(cam, take, view, shots)
        print(f"[дубль] {take} {view}: декорация за {time.time() - started:.0f} с", flush=True)
        marks = shoot(cam, take, view, shots, board)
    finally:
        cam.quit()
    if movie is not None:
        state = {"take": take, "view": view, "fps": FPS, "shots": marks}
        movie.with_suffix(".json").write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"[дубль] {take} {view}: готово за {time.time() - started:.0f} с", flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--take", choices=list(TAKES), help="декорация")
    ap.add_argument("--view", choices=list(SIZES), default="wide", help="широкий кадр или вертикаль")
    ap.add_argument("--mode", choices=("board", "movie"), default="board", help="раскадровка или запись")
    ap.add_argument("--shots", default="", help="только эти планы, через запятую; запись ложится рядом с дублем и заменяет их в фильме")
    ap.add_argument("--feed", action="store_true", help="нарезать экраны Адеквита из снятой Мурлуги")
    a = ap.parse_args()
    if a.take:
        film(a.take, a.view, a.mode, [name for name in a.shots.split(",") if name])
    if a.feed:
        feed()


if __name__ == "__main__":
    main()
