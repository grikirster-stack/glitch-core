"""Съёмка «Звёздное зёрнышко 2. Большая вода» — продолжение сказки про Зелёнчика по мотивам
ретро-ролика «Distend» (разбор и раскадровка — docs/video_star_seed_2.md).

Один процесс tools/llm_play.gd: одиночная игра с ожиданием команд между кадрами (--step), герой —
Зелёнчик (он нужен только в финале, до того стоит у озера за кадром). Тима и Кира в этой серии нет.
Странные существа — пыхтуны Пых и Пух, надувашки Мак и Роза, медный Смотритель и колесо с хором
белых котиков — это scripts/entities/strange_folk.gd: в кадре их ведёт режиссёр (setup "folk").
Вода в долине настоящая: её уровень поднимает setup "spring", надувашки в ней плавают.

    python tools/video/star2_director.py --tts                    # голоса (ключ MiniMax)
    python tools/video/star2_director.py --mode fast              # проверка без записи
    python tools/video/star2_director.py --mode movie --take d2   # videos/star-seed-2/raw/d2.avi
    python tools/video/star2_motion.py …                          # монтаж

Мир — сид 31337, луг. Карта для съёмки не важна: декорации строит режиссёр. Сухая пора —
пустыня x 14–232, залитая песком от края до края кадра. В ней три декорации, и стоят они
порознь, как в референсе: башня Смотрителя (ночь), долина с упавшими и пыхтунами (сумерки) и
колесо на трубе гейзера (день). У каждой свой свет и свой фон: вместо деревьев луга на
горизонте барханы (tools/video/star2_backdrop.py, setup "backdrop"). Мурлуга — четвёртая
декорация на востоке (x 540–639): зелёные луга и река, домики на ножках с водопадами и островок,
на котором ждёт Зелёнчик. Трава и домики — свои блоки мира (tools/video/star2_world.json,
docs/world-packs.md): файл добавляет только блоки, карта остаётся обычной.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import resort_director as RD  # noqa: E402
import star2_backdrop as BD  # noqa: E402

ROOT = RD.ROOT
BASE = ROOT / ".work" / "star2" / "run"
VID = ROOT / "videos" / "star-seed-2"
RAW = VID / "raw"
T, I = RD.T, RD.I
ZEL = "Зелёнчик"
ZEL_LOOK = 8785                  # тот же облик, что в первой части: усики и плащ странника
WORLD_PACK = Path(__file__).resolve().parent / "star2_world.json"     # свои блоки Мурлуги
# Свои блоки в порядке файла: трава, бережок островка, стена домика, ножка, окошко.
GRASS, BANK, LILAC, PINK, WINDOW = (T[f"CUSTOM_{k}"] for k in range(5))

# ------------------------------------------------------------------ ПУСТЫНЯ
DESERT = (14, 232)               # столбцы пустыни: в них только песок
DEEP_ROW = 64                    # до этого ряда песок (ниже кадр не опускается), под ним песчаник
SKY_ROW = 24                     # с этого ряда чистим небо над пустыней (небесный тайник)
# Рельеф песка: (столбец, верхний твёрдый ряд); между точками — плавный склон бархана.
GROUND_KEYS = (
    (14, 48), (24, 47), (32, 49), (40, 50), (68, 50), (76, 48), (82, 49), (88, 45), (90, 45),
    (108, 53), (138, 53), (152, 44), (160, 44), (172, 49), (180, 48), (188, 50), (210, 50),
    (218, 48), (226, 49), (232, 47),
)

# Башня Смотрителя (ночь): домик на двух высоких ногах, от порога вниз идёт лестница.
HOUSE = (46, 50)                 # столбцы домика (ноги — крайние)
SILL = 38                        # пол домика: на нём стоит голова, от него вниз идёт лестница
ROOF = ((SILL - 3, 45, 51), (SILL - 4, 46, 50), (SILL - 5, 47, 49), (SILL - 6, 48, 48))   # ряд, от, до
STAIRS = (51, 62)                # лестница от порога на песок: ступень на столбец
WATCHER_AT = (48.9, SILL)        # ступни Смотрителя: столбец (дробный) и ряд пола

# Сухая долина (сумерки): песчаная чаша, на дне лежат упавшие; сюда придёт вода.
FLOOR = 53                       # верх песчаного дна (ряд клеток под лапами)
BASIN = (90, 152)                # столбцы чаши: от гребня до гребня
FLOOD_ROW = 48                   # вода поднимается до верха этого ряда
SACKS = (121.5, 125.0)           # где лежат Мак и Роза
PUFF_HOLES = (117.9, 128.6)      # где вылезают Пых и Пух
PUFF_WORK = (119.5, 127.0)       # откуда они дуют
POUR_X = 134.5                   # сюда с неба льётся вода гейзера
SHORE_HOLES = (147.5, 150.5)     # эпилог: пыхтуны выглядывают на сухом берегу

# Колесо (день): труба гейзера, на ней колесо с котиками-работниками.
POLE_X = 198
POLE_TOP = 36
NOZZLE = (POLE_X, 35)
WHEEL_AT = (POLE_X + 0.5, 41.5)  # ось колеса: клетки (дробные)

# ------------------------------------------------------------------ МУРЛУГА: луга и река
MEADOW = (540, 639)              # столбцы декорации (до правого края мира)
RIVER = (552, 620)               # река: вода в рядах RIVER_ROW … RIVER_BED − 1
RIVER_ROW = 46                   # верхний ряд воды
RIVER_BED = 50                   # ряд песчаного дна
# Берега: (столбец, верхний твёрдый ряд травы); между точками — плавный склон холма.
MEADOW_KEYS = ((540, 38), (544, 38), (551, 45), (621, 45), (626, 40), (639, 40))
ISLET = (569, 574)               # островок Зелёнчика посреди реки
ISLET_ROW = 44                   # трава островка: на ней стоит Зелёнчик. Ряд ниже — бережок: не
                                 # твёрдый, надувашки проплывают перед ним, мимо островка
ZEL_AT = 571
FALL_X = 606.5                   # небесный водопад: столбец (дробный)
FALL_TOP = 6
# Домики на ножках: (левый столбец, ряд пола, ряд низа ножки). Домик 8×5 клеток, ножка в две.
HOUSES = (
    (589, 39, RIVER_ROW - 1),    # посреди реки: ножка стоит в воде, из-под домика льются струи
    (627, 33, 39),               # на правом берегу
)
RIVER_SPEED = 44.0               # как быстро река несёт надувашек, px/с

# ------------------------------------------------------------------ КАДРЫ: (столбец, ряд, зум)
VALLEY_WIDE = (123, 43.5, 1.45)
VALLEY_GAZE = (117, 44.6, 1.9)       # пыхтуны внизу, кот в небе слева
VALLEY_FLOOR = (123.3, 50.4, 2.6)
VALLEY_SCOPE = (122.4, 51.6, 3.0)    # что видит Смотритель в трубу
VALLEY_TWO = (123.3, 50.0, 3.1)
VALLEY_FLOOD = (124, 45, 1.6)
VALLEY_LAKE = (128, 44.5, 1.5)
TOWER_WIDE = (55, 41, 1.9)
TOWER_CLOSE = (51.5, 37.4, 3.0)
TOWER_FACE = (49.8, 36.6, 4.4)
WHEEL_CLOSE = (198.5, 42.3, 2.4)
WHEEL_WIDE = (198.5, 38.5, 1.6)
LAKE_SHORE = (143, 46.5, 2.3)        # эпилог: пыхтуны на берегу
MURLUGA_SKY = (608, 30, 1.45)        # небесные ворота над рекой
MURLUGA_RIVER = (602, 41.5, 1.9)     # водопад падает в реку у домика на ножке
MURLUGA_ISLET = (575, 42.2, 2.0)     # островок Зелёнчика

# ------------------------------------------------------------------ СВЕТ И ФОН ДЕКОРАЦИЙ
NIGHT, DUSK, NOON, DAY, MORNING = 0.72, 0.64, 0.30, 0.45, 0.42
GLOW = "#FF8A4A"                 # огоньки на фоне (глаза далёкой башни) и пылинки в воздухе
# Барханы на фоне по фазам суток: дальние гряды светлее и в дымке, ближние темнее.
SAND_SKY = {
    "day": {"far1": "#DDC9AE", "far_alt": "#CFB591", "far2": "#BFA07A", "mid1": "#AC8A66", "mid2": "#C4A27A"},
    "dusk": {"far1": "#C08E7C", "far_alt": "#A97A6E", "far2": "#7E555A", "mid1": "#6A464F", "mid2": "#86595A"},
    "night": {"far1": "#40324A", "far_alt": "#382C42", "far2": "#2F253A", "mid1": "#261E30", "mid2": "#31273C"},
}
BLUE_DAY = {"sky_top": "#4F86CC", "sky_hor": "#C4DCEE"}      # небо над колесом — ясное, синее
# Луга Мурлуги (как в референсе): синее небо, розовые облака у горизонта, две гряды зелёных
# холмов, ближние холмы темнее — на них сиреневые домики на ножках.
MEADOW_SKY = {
    "day": {"sky_top": "#3F7FE0", "sky_hor": "#B7E0F5", "far1": "#9BDD97", "far_alt": "#F9C6B8", "far2": "#6CCB5E",
            "mid1": "#2F9455", "mid2": "#B2AAF4"},
}
# Декорация: время суток, маски дальнего и среднего плана, цвета планов по фазам суток (tones),
# поправки неба и цвет огоньков (glow; без него — как в игре).
STAGES = {
    "valley": {"time": DUSK, "far": "far_dunes", "mid": "mid_tower", "tones": SAND_SKY, "glow": GLOW},
    # В трубу своей башни не видно: тот же фон без башни.
    "scope": {"time": DUSK, "far": "far_dunes", "mid": "mid_dunes", "tones": SAND_SKY, "glow": GLOW},
    "tower": {"time": NIGHT, "far": "far_dunes", "mid": "mid_dunes", "tones": SAND_SKY, "glow": GLOW},
    "wheel": {"time": NOON, "far": "far_wheel", "mid": "mid_wheel", "tones": SAND_SKY, "glow": GLOW, "day": BLUE_DAY},
    "lake": {"time": DAY, "far": "far_dunes", "mid": "mid_tower", "tones": SAND_SKY, "glow": GLOW},
    "murluga": {"time": MORNING, "far": "far_meadow", "mid": "mid_meadow", "tones": MEADOW_SKY},
}
MASKS = {}                       # имя маски → путь к PNG (BD.build() перед съёмкой)


def smooth(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3.0 - 2.0 * t)


def ground(x):
    """Верхний твёрдый ряд песка в столбце пустыни (на него встают ступни)."""
    for (xa, ya), (xb, yb) in zip(GROUND_KEYS, GROUND_KEYS[1:]):
        if xa <= x <= xb:
            return int(ya + (yb - ya) * smooth((x - xa) / (xb - xa)) + 0.5)
    return GROUND_KEYS[0][1] if x < GROUND_KEYS[0][0] else GROUND_KEYS[-1][1]


def stair_top(x):
    """Лестница от порога домика на песок: ступень на столбец."""
    return SILL + (x - STAIRS[0])


def stand(x, row):
    """Точка героя (середина тела), стоящего на клетках ряда row."""
    return [x * 16 + 8, row * 16 - 11.5]


def feet(x, row):
    """Ступни существа: столбец (можно дробный) и ряд клетки под лапами."""
    return [x * 16, row * 16]


def tower_cells():
    """Домик Смотрителя (как в референсе): две ноги, пол, задняя стена, крыша ступеньками;
    перед открыт — голова смотрит из него, от порога вниз идёт лестница."""
    cells = {}
    for x in (HOUSE[0], HOUSE[1]):
        for y in range(SILL + 1, ground(x)):
            cells[(x, y)] = T["SANDSTONE"]
    for x in range(HOUSE[0], HOUSE[1] + 1):
        cells[(x, SILL)] = T["SANDSTONE"]
    for y in (SILL - 2, SILL - 1):
        cells[(HOUSE[0], y)] = T["SANDSTONE"]
    for row, a, b in ROOF:
        for x in range(a, b + 1):
            cells[(x, row)] = T["SANDSTONE"]
    for x in range(STAIRS[0], STAIRS[1] + 1):
        for y in (stair_top(x), stair_top(x) + 1):
            if y < ground(x):
                cells[(x, y)] = T["SANDSTONE"]
    # Лампа в домике: ночью лицо Смотрителя видно.
    cells[(HOUSE[0] + 1, SILL - 2)] = T["LIGHT_CRYSTAL"]
    return cells


def wheel_cells():
    """Труба гейзера с соплом: колесо с котиками висит на ней."""
    cells = {}
    for y in range(POLE_TOP, ground(POLE_X)):
        cells[(POLE_X, y)] = T["STEEL_WALL"]
    cells[NOZZLE] = T["COPPER_BLOCK"]
    return cells


def desert_setup():
    """Партия setup: полоса луга становится пустыней с башней Смотрителя и трубой гейзера."""
    x0, x1 = DESERT
    top = min(ground(x) for x in range(x0, x1 + 1))
    acts = [
        # Сначала воздух до самого дна: озёра луга уходят (блок в воду её только вытеснил бы).
        {"setup": {"fill": [x0, top - 8, x1, DEEP_ROW + 1, T["AIR"]]}},
        {"setup": {"fill": [BASIN[0] - 2, SKY_ROW, BASIN[1] + 8, top - 9, T["AIR"]]}},
        {"setup": {"fill": [x0, top, x1, DEEP_ROW - 1, T["SAND"]]}},
        {"setup": {"fill": [x0, DEEP_ROW, x1, DEEP_ROW + 1, T["SANDSTONE"]]}},
    ]
    cells = {}
    for x in range(x0, x1 + 1):
        for y in range(top, ground(x)):
            cells[(x, y)] = T["AIR"]
    cells.update(tower_cells())
    cells.update(wheel_cells())
    acts.append({"setup": {"set": [[x, y, t] for (x, y), t in cells.items()]}})
    # Рельеф теперь песчаный: без этого в срытых холмах видна стена пещер, а на дне растут «полки».
    acts.append({"setup": {"relief": [[x, x, ground(x)] for x in range(x0, x1 + 1)]}})
    # Тёмная стена внутри домика: обшивка — фон клетки, а не блок.
    acts.append({"setup": {"sheath": [HOUSE[0] + 1, SILL - 2, HOUSE[1], SILL - 1, 1]}})
    return acts


def meadow_ground(x):
    """Верхний твёрдый ряд травы на берегах Мурлуги (в русле реки — ряд дна)."""
    if RIVER[0] <= x <= RIVER[1]:
        return RIVER_BED
    for (xa, ya), (xb, yb) in zip(MEADOW_KEYS, MEADOW_KEYS[1:]):
        if xa <= x <= xb:
            return int(ya + (yb - ya) * smooth((x - xa) / (xb - xa)) + 0.5)
    return MEADOW_KEYS[-1][1]


def house_cells(left, floor, foot):
    """Домик на ножке (как в референсе): сиреневый кубик с двумя окошками на розовой ножке.
    Блоки не твёрдые: надувашки проплывают перед ножкой."""
    cells = {}
    for x in range(left, left + 8):
        for y in range(floor - 4, floor + 1):
            cells[(x, y)] = LILAC
    for wx in (left + 1, left + 5):
        for x in (wx, wx + 1):
            for y in (floor - 3, floor - 2):
                cells[(x, y)] = WINDOW
    for x in (left + 3, left + 4):
        for y in range(floor + 1, foot + 1):
            cells[(x, y)] = PINK
    return cells


def house_jets():
    """Струи из-под домиков: вода льётся вниз, в реку (приказы существам)."""
    orders = []
    for k, (left, floor, foot) in enumerate(HOUSES):
        orders += jet(f"house{k}a", [(left + 0.5) * 16, (floor + 1) * 16], 70, (2, 4), down=True)
        orders += jet(f"house{k}b", [(left + 7.5) * 16, (floor + 1) * 16], 70, (2, 4), down=True)
    return orders


def house_jets_off():
    return [order for k in range(len(HOUSES)) for side in "ab" for order in jet_off(f"house{k}{side}", 2)]


def meadow_setup():
    """Партия setup: край луга у озера становится Мурлугой — зелёные берега-холмы, река с
    песчаным дном, островок Зелёнчика и домики на ножках."""
    x0, x1 = MEADOW
    deep = 62
    banks = [x for x in range(x0, x1 + 1) if not RIVER[0] <= x <= RIVER[1]]
    cells = {(x, y): GRASS for x in banks for y in range(meadow_ground(x), deep + 1)}
    for x in range(ISLET[0], ISLET[1] + 1):
        cells[(x, ISLET_ROW)] = GRASS
        cells[(x, ISLET_ROW + 1)] = BANK
    for house in HOUSES:
        cells.update(house_cells(*house))
    return [
        # Сначала воздух: старое озеро уходит. Потом дно и берега — и только тогда вода: русло
        # уже закрыто, ей некуда утечь.
        {"setup": {"fill": [x0, 20, x1, deep, T["AIR"]]}},
        {"setup": {"fill": [RIVER[0], RIVER_BED, RIVER[1], deep, T["SAND"]]}},
        {"setup": {"set": [[x, y, t] for (x, y), t in cells.items()]}},
        {"setup": {"fill": [RIVER[0], RIVER_ROW, RIVER[1], RIVER_BED - 1, T["WATER"]]}},
        {"setup": {"relief": [[x, x, meadow_ground(x)] for x in range(x0, x1 + 1)]}},
    ]


def backdrop(name):
    """Фон декорации для setup "backdrop": маски барханов и цвета по фазам суток."""
    st = STAGES[name]
    colors = {phase: dict(tones) for phase, tones in st["tones"].items()}
    for phase in colors:
        colors[phase].update(st.get(phase, {}))
    bd = {"reset": True, "far": MASKS[st["far"]], "mid": MASKS[st["mid"]], "colors": colors}
    if st.get("glow"):
        bd["glow"] = st["glow"]
    return bd


def scene(name, view, smooth_rate=0.0):
    """Склейка на декорацию: её свет, её фон и камера (сразу в точке, без проезда)."""
    return {"time": STAGES[name]["time"], "freeze": True, "backdrop": backdrop(name), **shot(*view, smooth_rate)}


# ------------------------------------------------------------------ РЕПЛИКИ
CHANT = "Крути колесо — дари воду!"
LINES = {
    "n01": "Радужный кот проводил Зелёнчика до звезды Мурлуги — и полетел обратно, на Мурру.",
    "h01": "Пух, гляди! Радужный кот!",
    "h02": "Домой летит!",
    "n02": "С высокой башни на них смотрел в подзорную трубу медный Смотритель.",
    "c01": "Добрые пыхтуны! Вон они лежат. Их надо надуть.",
    "p01": "Пусть наш воздух вернёт им форму!",
    "p02": "Надуйся!",
    "c02": "А теперь — под землю, пыхтуны. Вас ждёт Парк Пара.",
    "m01": "Нам обещали, что мы останемся здесь навсегда.",
    "r01": "Я так устала... Можно мы отдохнём тут?",
    "c03": "Сухая пора кончилась. Теперь здесь будет вода. Плывите на Мурлугу!",
    "w01": CHANT,
    "w02": CHANT,
    "w03": CHANT,
    "n03": "Вода хлынула в долину. А надувашки не тонут: внутри у них воздух, он легче воды!",
    "n04": "Фонтан поднял их до самого неба — к звезде Мурлуге.",
    "n06": "Река понесла их мимо зелёных лугов и домиков на ножках.",
    "z01": "Добро пожаловать на Мурлугу! Здесь можно отдыхать сколько захочется.",
    "r02": "Наконец-то...",
    "n05": "Так в сухую долину вернулась вода, а на Мурлуге стало на двух жителей больше. "
           "А пыхтунов ждал Парк Пара... Но это уже другая сказка.",
}
# Кто говорит: ник героя, "@folk:имя" существа или None (рассказчица — без облачка).
SPEAKER = {"n": None, "z": ZEL, "c": "@folk:Смотритель", "p01": "@folk:Пых", "p02": "@folk:Пух",
           "h01": "@folk:Пых", "h02": "@folk:Пух", "m": "@folk:Мак", "r": "@folk:Роза", "w": "@folk:Колесо"}
COLORS = {ZEL: "#5BC236", "@folk:Смотритель": "#E3703E", "@folk:Пых": "#F4F0EA", "@folk:Пух": "#B492D2",
          "@folk:Мак": "#E04A34", "@folk:Роза": "#F2B6D2", "@folk:Колесо": "#DCCBE8"}
# Голоса MiniMax (как в первой части; Смотритель говорит голосом Радужного кота — с эхом в монтаже).
VOICES = {
    "n": {"voice_id": "Russian_BrightHeroine", "speed": 1.0, "pitch": 0},
    "z": {"voice_id": "Russian_ReliableMan", "speed": 1.0, "pitch": 2},
    "c": {"voice_id": "Russian_AttractiveGuy", "speed": 0.85, "pitch": -2},
    "p01": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.15, "pitch": 8},
    "p02": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.1, "pitch": 7},
    "h01": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.15, "pitch": 8},      # Пых
    "h02": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.1, "pitch": 7},          # Пух
    "m": {"voice_id": "Russian_HandsomeChildhoodFriend", "speed": 0.92, "pitch": -1},
    "r": {"voice_id": "Russian_AmbitiousWoman", "speed": 0.9, "pitch": 2},
    # Два голоса, из которых складывается хор белых котиков (choir()).
    "t01": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
    "k02": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0},
}
EXTRA_LINES = {   # реплики монтажа и заготовки хора: ключ → (голос, текст)
    "yt_hook": ("p02", "Надуйся!"),
    "yt_outro": ("n", "Понравилась сказка про надувашек? Ставь лайк и подписывайся на канал Кирборг — "
                      "впереди Парк Пара и новые приключения котиков Мурры!"),
    "t01": ("t01", CHANT),
    "k02": ("k02", CHANT),
}
# Хор: слои [заготовка, сдвиг в полутонах, задержка в мс, громкость] — от двух голосов до толпы.
CHOIR = {
    "w01": [("t01", 4, 0, 0.8), ("k02", 5, 40, 0.7)],
    "w02": [("t01", 4, 0, 0.7), ("k02", 5, 40, 0.65), ("t01", 7, 85, 0.5), ("k02", 2, 20, 0.5)],
    "w03": [("t01", 4, 0, 0.7), ("k02", 5, 40, 0.65), ("t01", 7, 85, 0.55), ("k02", 2, 20, 0.55),
            ("t01", 9, 120, 0.4), ("k02", 8, 65, 0.4)],
}
VO = []
DUR = {}
MARKS = []


def who_of(key):
    return SPEAKER.get(key, SPEAKER.get(key[0]))


def voice_of(key):
    return VOICES.get(key) or VOICES[key[0]]


def api_key():
    """Ключ MiniMax: переменная окружения, .env.secrets проекта или .env этажом выше."""
    key = os.environ.get("MINIMAX_API_KEY", "")
    for path, names in ((ROOT / ".env.secrets", ("MINIMAX_API_KEY",)), (ROOT.parent / ".env", ("MINIMAX_API_KEY", "MINIMAX"))):
        if key or not path.exists():
            continue
        for line in path.read_text(encoding="utf-8").splitlines():
            name, _, value = line.partition("=")
            if name.strip() in names:
                key = value.strip().strip('"').strip("'")
    if not key:
        raise SystemExit("Нет ключа MiniMax: MINIMAX_API_KEY, .env.secrets или ../.env")
    return key


def tts():
    """Голоса реплик → videos/star-seed-2/voice/*.mp3; готовые с тем же текстом и голосом не трогаем."""
    import physics_tts as PT
    out_dir = VID / "voice"
    out_dir.mkdir(parents=True, exist_ok=True)
    done_file = out_dir / "_done.json"
    done = json.loads(done_file.read_text(encoding="utf-8")) if done_file.exists() else {}
    jobs = {key: (voice_of(key), text) for key, text in LINES.items() if key not in CHOIR}
    for key, (voice_key, text) in EXTRA_LINES.items():
        jobs[key] = (voice_of(voice_key), text)
    key_value = None
    for key, (voice, text) in jobs.items():
        stamp = json.dumps([voice, text], ensure_ascii=False, sort_keys=True)
        path = out_dir / f"{key}.mp3"
        if path.exists() and done.get(key) == stamp:
            continue
        key_value = key_value or api_key()
        path.write_bytes(PT.synth(text, voice, key_value))
        done[key] = stamp
        done_file.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[tts] {key}: {path.stat().st_size} байт", flush=True)
    choir(out_dir)
    print("[tts] готово:", len(jobs) + len(CHOIR), "реплик в", out_dir, flush=True)


def choir(out_dir):
    """Хор белых котиков: те же две заготовки, поднятые на разные полутона и чуть разведённые по времени."""
    ffmpeg = ROOT / ".tools" / "ffmpeg" / "ffmpeg.exe"
    for key, layers in CHOIR.items():
        cmd = [str(ffmpeg), "-y", "-v", "error"]
        chains = []
        for k, (src, semitones, delay, gain) in enumerate(layers):
            cmd += ["-i", str(out_dir / f"{src}.mp3")]
            ratio = 2.0 ** (semitones / 12.0)
            # Выше тоном без смены длительности: быстрее проиграть и растянуть обратно.
            chains.append(f"[{k}:a]aresample=32000,asetrate={int(32000 * ratio)},aresample=32000,atempo={1.0 / ratio:.5f},"
                          f"adelay={delay}:all=1,volume={gain}[v{k}]")
        mix = "".join(f"[v{k}]" for k in range(len(layers)))
        chains.append(f"{mix}amix=inputs={len(layers)}:duration=longest:normalize=0,alimiter=limit=0.9[a]")
        subprocess.run(cmd + ["-filter_complex", ";".join(chains), "-map", "[a]", "-ar", "32000", "-b:a", "128k",
                              str(out_dir / f"{key}.mp3")], check=True)


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(VID / "voice" / f"{key}.mp3")], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


# ------------------------------------------------------------------ ПРИЁМЫ

class Cat(RD.Cat):
    """Кот режиссёра: действие без макроса (setup, hud) идёт 0 с, а не 0,5 с по умолчанию харнесса."""

    POLL = 0.03   # с --step игра ждёт команду между кадрами: отвечаем быстро

    def act(self, actions, timeout=300, **extra):
        for a in actions:
            if "dur" not in a and not any(k in a for k in ("wait", "goto", "face")):
                a["dur"] = 0.0
        return super().act(actions, timeout=timeout, **extra)


def play(steps, total=None):
    """[(секунда, setup)] → действия с паузами между шагами; total — сколько длится всё вместе."""
    acts = []
    at = 0.0
    for t, s in sorted(steps, key=lambda m: m[0]):
        if t > at:
            acts.append({"wait": round(t - at, 3)})
            at = t
        acts.append({"setup": s})
    if total is not None:
        acts.append({"wait": round(max(0.05, total - at), 3)})
    return acts


def glide(start, a, b, sec, rate=8.0):
    """Плавный проезд камеры от кадра a к кадру b (столбец, ряд, зум) за sec секунд, начиная с
    секунды start: шаги для play() и say(mid=…). Зум меняется вместе с точкой, а не рывком."""
    steps = []
    n = max(2, int(round(sec / 0.1)))
    for k in range(1, n + 1):
        w = smooth(k / n)
        zoom = a[2] * (b[2] / a[2]) ** w
        steps.append((round(start + sec * k / n, 3), shot(a[0] + (b[0] - a[0]) * w, a[1] + (b[1] - a[1]) * w,
                                                           round(zoom, 4), rate)))
    return steps


def say(cam, key, pause=0.5, mid=(), talk=True):
    """Реплика: облачко над говорящим, рот существа шевелится, пауза на длину голоса.
    mid — [(секунда от начала, setup)]: что сделать, пока звучит голос."""
    d = DUR[key]
    who = who_of(key)
    first = {}
    if who:
        first["say"] = {"who": who, "text": LINES[key], "t": d + 0.9}
        if who.startswith("@folk:") and talk:
            first["folk"] = [{"name": who[6:], "talk": d}]
    acts = ([{"setup": first}] if first else []) + play(mid, d + pause)
    ack = cam.act(acts)
    VO.append([key, ack["start_frame"]])
    print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с", flush=True)
    return ack


def mark(cam, label, ack=None):
    frame = ack["start_frame"] if ack else (cam.status().get("diag") or {}).get("frame")
    MARKS.append([label, frame, time.time()])
    print(f"[mark] {label} frame={frame}", flush=True)


def shot(x, y, zoom, smooth_rate=1.2):
    """Камера в точку (клетки). smooth_rate — как быстро доезжает (1/с); 0 — склейка: сразу и зум."""
    cam = {"at": [x * 16, y * 16], "zoom": zoom, "smooth": smooth_rate}
    if smooth_rate <= 0:
        cam["now"] = True
    return {"cam": cam}


def folk(*orders):
    return {"folk": list(orders)}


def jet(name, at, power, wides, sec=600, down=False):
    """Струя воды из нескольких слоёв брызг (чем больше слоёв, тем она плотнее): приказы существам."""
    return [{"spout": {"id": f"{name}{k}", "at": at, "sec": sec, "power": power, "wide": wide, "down": down}}
            for k, wide in enumerate(wides)]


def jet_off(name, layers):
    return [{"spout": {"id": f"{name}{k}", "sec": 0}} for k in range(layers)]


# ------------------------------------------------------------------ ФИЛЬМ
WHEEL_PX = [WHEEL_AT[0] * 16, WHEEL_AT[1] * 16]
# Струи воды — слои брызг разной ширины, px: гейзер, поток с неба в долину, фонтаны, водопад Мурлуги.
GEYSER_WIDE = (4, 7, 11)
POUR_WIDE = (8, 14, 20)
LIFT_WIDE = (5, 9)
FALL_WIDE = (9, 13)
FAR_LEFT = feet(60, SILL)        # туда смотрят из долины: башня Смотрителя далеко на западе
CAT_WAY = feet(93, 35.6)         # туда улетает Радужный кот: за ним смотрят пыхтуны
EMERGE = 2.3                     # на какой секунде первой реплики из песка вылезает Пых (Пух — через 0,6 с)


def prepare(cam):
    """Сцена: мирно, без тумана, пустыня и Мурлуга построены, существа на местах."""
    cam.act([{"setup": {"peace": True, "time": DUSK, "freeze": True, "rested": True, "fog": False,
                        "quiet_card": True, "reveal": [0, 0, 260, 90], "say_colors": COLORS}}, {"hud": False}])
    cam.act([{"setup": {"reveal": [520, 0, 639, 90], "npc_hide": [5]}}])
    # Небесный тайник, растения луга и рыбки засыпанных озёр в пустыне лишние: прячем. На Мурлуге
    # прячем только растения: рыбки её озера остаются жить в реке.
    band = [DESERT[0] - 1, DESERT[1] + 1]
    cam.act([{"setup": {"hide": {"classes": ["SkyWreck"], "plants": band, "critters": band}}}])
    cam.act([{"setup": {"hide": {"plants": [MEADOW[0] - 1, MEADOW[1]]}}}])
    # Сундуки и постройки луга (и сундук небесного тайника) остались бы висеть над декорациями.
    for box in ([DESERT[0], 0, DESERT[1], DEEP_ROW + 1], [MEADOW[0], 0, MEADOW[1], DEEP_ROW]):
        found = cam.act([{"setup": {"mprobe": box}}]).get("mprobe") or []
        if found:
            cam.act([{"setup": {"unbuild": [m["cell"] for m in found]}}])
    cam.act(desert_setup())
    cam.act(meadow_setup())
    cam.act([{"setup": {"clear_inv": True, "teleport": [[ZEL, *stand(ZEL_AT, ISLET_ROW)]]}}])
    cam.act([{"setup": {"folk": [
        {"name": "Колесо", "kind": "wheel", "at": WHEEL_PX, "spin": 0.0},
        {"name": "Смотритель", "kind": "watcher", "at": feet(*WATCHER_AT), "face": 1},
        {"name": "Мак", "kind": "mak", "at": feet(SACKS[0], FLOOR), "air": 0.0, "now": True, "face": 1},
        {"name": "Роза", "kind": "roza", "at": feet(SACKS[1], FLOOR), "air": 0.0, "now": True, "face": -1},
        {"name": "Пых", "kind": "pyh", "at": feet(PUFF_HOLES[0], FLOOR), "out": 0.0, "now": True, "face": 1},
        {"name": "Пух", "kind": "puh", "at": feet(PUFF_HOLES[1], FLOOR), "out": 0.0, "now": True, "face": -1},
    ], **scene("valley", VALLEY_WIDE)}}, {"face": 1}, {"wait": 0.5}])
    warm_up(cam)


# Кадры, которые увидит фильм: (декорация, кадр). Самые широкие — крупные планы лежат внутри них.
WARM_VIEWS = (
    ("tower", TOWER_WIDE), ("wheel", WHEEL_WIDE), ("wheel", WHEEL_CLOSE), ("murluga", MURLUGA_SKY),
    ("murluga", MURLUGA_RIVER), ("murluga", MURLUGA_ISLET), ("lake", VALLEY_LAKE), ("lake", LAKE_SHORE),
    ("valley", (123.5, 24, 1.5)), ("valley", VALLEY_FLOOD), ("valley", VALLEY_WIDE),
)


def warm_up(cam):
    """Показать камере каждую декорацию до съёмки. Свет клеток игра досчитывает, когда место
    впервые попадает в кадр: без прогрева первые кадры после склейки — в тёмных пятнах на месте
    срытых холмов. Эти кадры идут до метки «старт», в фильм они не попадают."""
    for name, view in WARM_VIEWS:
        cam.act([{"setup": scene(name, view)}, {"wait": 0.4}])
    cam.act([{"wait": 0.6}])


def film(cam):
    prepare(cam)
    # 1. Возвращение: Радужный кот летит мимо над сухой долиной. В этом же кадре из песка
    #    вылезают пыхтуны — посмотреть, кто летит, — и говорят о нём.
    ack = cam.act([{"setup": {**scene("valley", VALLEY_WIDE), "cat": {"hatch": [153.5 * 16, 30 * 16], "speed": 150}}},
                   {"setup": {"cat": {"to": [134 * 16, 32 * 16]}}}, {"wait": 0.5}])
    mark(cam, "старт", ack)
    say(cam, "n01", pause=0.3, mid=[
        (1.5, {"cat": {"to": [115 * 16, 34.5 * 16], "speed": 110}}),
        (EMERGE, folk({"name": "Пых", "out": 1.0, "look": CAT_WAY})),
        (EMERGE + 0.6, folk({"name": "Пух", "out": 1.0, "look": CAT_WAY})),
        *glide(3.4, VALLEY_WIDE, VALLEY_GAZE, 2.6),
        (4.4, {"cat": {"to": [CAT_WAY[0], CAT_WAY[1]], "speed": 80}}),
    ])
    say(cam, "h01", pause=0.2)
    say(cam, "h02", pause=0.9)
    # 2. Башня далеко за долиной: медный Смотритель глядит в подзорную трубу. Первые секунды —
    #    общий план под заголовок главы. Кот к этому времени улетел за край кадра.
    ack = cam.act([{"setup": {**scene("tower", TOWER_WIDE), "cat": {"bye": True}}}, {"wait": 1.6}])
    mark(cam, "смотритель", ack)
    say(cam, "n02", pause=0.4, mid=glide(0.6, TOWER_WIDE, TOWER_CLOSE, 3.0))
    # 3. Что видно в трубу: упавшие на песке и пыхтуны рядом. Труба медленно ведёт по долине;
    #    круг трубы от метки «труба» до «труба_конец» кладёт монтаж.
    ack = cam.act([{"setup": scene("scope", (VALLEY_SCOPE[0] - 1.2, *VALLEY_SCOPE[1:]))},
                   {"setup": shot(VALLEY_SCOPE[0] + 1.0, *VALLEY_SCOPE[1:], 0.6)}, {"wait": 2.4}])
    mark(cam, "труба", ack)
    ack = cam.act([{"setup": scene("tower", TOWER_CLOSE)}, {"wait": 0.5}])
    mark(cam, "труба_конец", ack)
    say(cam, "c01", pause=1.0)
    # 4. Пыхтуны ползут к упавшим (под заголовок) и дуют: «Надуйся!»
    ack = cam.act([{"setup": {**scene("valley", VALLEY_FLOOR),
                              **folk({"name": "Пых", "walk": PUFF_WORK[0] * 16, "look": feet(SACKS[0], FLOOR)},
                                     {"name": "Пух", "walk": PUFF_WORK[1] * 16, "look": feet(SACKS[1], FLOOR)})}},
                   {"wait": 3.0}])
    mark(cam, "ползут", ack)
    say(cam, "p01", pause=0.2)
    ack = cam.act([{"setup": folk(
        {"name": "Пых", "puff": {"at": [SACKS[0] * 16, FLOOR * 16 - 8], "sec": 4.8}},
        {"name": "Пух", "puff": {"at": [SACKS[1] * 16, FLOOR * 16 - 8], "sec": 4.8}})}])
    mark(cam, "надуйся", ack)
    say(cam, "p02", pause=0.1, mid=[(0.25, folk({"name": "Мак", "air": 1.0, "sec": 3.4},
                                                {"name": "Роза", "air": 1.0, "sec": 3.8}))])
    cam.act([{"wait": 3.6}])
    # 5. «Под землю, пыхтуны!» Смотритель в башне молчит первые секунды — под заголовок главы.
    ack = cam.act([{"setup": scene("tower", TOWER_CLOSE)}, {"wait": 2.4}])
    mark(cam, "приказ", ack)
    say(cam, "c02", pause=0.3)
    ack = cam.act([{"setup": scene("valley", VALLEY_FLOOR)}, {"wait": 0.8},
                   {"setup": folk({"name": "Пых", "out": 0.0})}, {"wait": 0.4},
                   {"setup": folk({"name": "Пух", "out": 0.0})}, {"wait": 1.7}])
    mark(cam, "нырок", ack)
    # 6. Надувашки просятся отдохнуть: смотрят на запад, где башня.
    cam.act([{"setup": folk({"name": "Мак", "look": FAR_LEFT}, {"name": "Роза", "look": FAR_LEFT})}]
            + play(glide(0.0, VALLEY_FLOOR, VALLEY_TWO, 1.2), 1.5))
    say(cam, "m01", pause=0.3)
    say(cam, "r01", pause=0.6)
    # 7. «Сухая пора кончилась»: лицо Смотрителя во весь кадр.
    ack = cam.act([{"setup": scene("tower", TOWER_FACE)}, {"wait": 1.0}])
    mark(cam, "указ", ack)
    say(cam, "c03", pause=1.0)
    # 8. Колесо: хор белых котиков — по котику на каждой лопасти. Раскручивается под заголовок.
    ack = cam.act([{"setup": {**scene("wheel", WHEEL_CLOSE), "hush": True,
                              **folk({"name": "Колесо", "spin": 0.12})}}, {"wait": 2.5}])
    mark(cam, "колесо", ack)
    say(cam, "w01", pause=0.2, mid=[(0.1, folk({"name": "Колесо", "spin": 0.22}))])
    say(cam, "w02", pause=0.2, mid=[(0.1, folk({"name": "Колесо", "spin": 0.34}))])
    say(cam, "w03", pause=0.3, mid=[(0.1, folk({"name": "Колесо", "spin": 0.5}))])
    cam.act([{"setup": {"hush": True}}] + play(glide(0.0, WHEEL_CLOSE, WHEEL_WIDE, 1.6), 2.0))
    # 9. Гейзер бьёт из трубы до самого неба.
    ack = cam.act([{"setup": folk(*jet("geyser", [(POLE_X + 0.5) * 16, NOZZLE[1] * 16], 600, GEYSER_WIDE))},
                   {"wait": 3.0}])
    mark(cam, "гейзер", ack)
    # 10. Потоп: вода гейзера льётся с неба в долину. Струя — брызги (рисунок существ), а воду
    #     поднимает съёмка: ряд за рядом, по две порции за шаг. Вода настоящая — в ней плавают.
    ack = cam.act([{"setup": {**scene("valley", VALLEY_FLOOD), **folk(
        *jet("pour", [POUR_X * 16, (SKY_ROW + 2) * 16], 320, POUR_WIDE, down=True))}}, {"wait": 1.4}])
    mark(cam, "потоп", ack)
    say(cam, "n03", pause=0.3, mid=flood_steps(0.3))
    cam.act([{"wait": 1.0}])
    # 11. Фонтаны поднимают надувашек к небу.
    ack = cam.act([{"setup": folk(
        *jet_off("pour", len(POUR_WIDE)),
        *jet("lift_mak", [SACKS[0] * 16, FLOOD_ROW * 16], 900, LIFT_WIDE, sec=14),
        *jet("lift_roza", [SACKS[1] * 16, FLOOD_ROW * 16], 900, LIFT_WIDE, sec=14),
        {"name": "Мак", "lift": 92.0, "drift": 0.0}, {"name": "Роза", "lift": 78.0, "drift": 0.0})}])
    mark(cam, "подъём", ack)
    say(cam, "n04", pause=0.2, mid=[(0.9, shot(123.5, 38, 1.5, 0.5)), (3.2, shot(123.5, 24, 1.5, 0.45))])
    cam.act([{"wait": 2.4}])
    # 12. Мурлуга: утро, зелёные луга и река. В небе сияющие ворота, из них льётся водопад — и в
    #     нём летят надувашки. Из-под домиков на ножках тоже льётся вода.
    ack = cam.act([{"setup": {**scene("murluga", MURLUGA_SKY),
                              "sprite": [{"id": "sky", "kind": "aurora", "at": [FALL_X, 27], "k": 0.0, "scale": 3.0}],
                              **folk({"name": "Мак", "remove": True}, {"name": "Роза", "remove": True},
                                     *jet_off("geyser", len(GEYSER_WIDE)),
                                     *jet("fall", [FALL_X * 16, FALL_TOP * 16], 300, FALL_WIDE, down=True),
                                     *house_jets())}},
                   {"wait": 0.4}, {"setup": {"sprite": [{"id": "sky", "k": 0.9}]}}, {"wait": 2.8}])
    mark(cam, "мурлуга", ack)
    ack = cam.act([{"setup": folk(
        {"name": "Мак", "kind": "mak", "at": feet(FALL_X - 0.6, FALL_TOP + 3), "air": 1.0, "now": True, "face": -1},
        {"name": "Роза", "kind": "roza", "at": feet(FALL_X + 0.8, FALL_TOP - 3), "air": 1.0, "now": True, "face": -1})}]
        + play(glide(0.0, MURLUGA_SKY, MURLUGA_RIVER, 3.4), 4.4))
    mark(cam, "всплеск", ack)
    # 13. Река несёт надувашек мимо лугов и домиков на ножках. Камера идёт рядом с Маком: он
    #     чуть правее середины кадра — видно, куда плывут. Роза отстаёт на секунду.
    ack = cam.act([{"setup": {"cam": {"follow": "@folk:Мак", "shift": [-56, -76], "zoom": 2.0, "smooth": 1.6},
                              **folk({"name": "Мак", "drift": -RIVER_SPEED})}},
                   {"wait": 1.0}, {"setup": folk({"name": "Роза", "drift": -RIVER_SPEED})}, {"wait": 0.4}])
    mark(cam, "река", ack)
    say(cam, "n06", pause=2.6)
    # 14. Островок Зелёнчика: надувашки плывут мимо — перед бережком островка, у него под лапами.
    ack = cam.act([{"setup": {**shot(*MURLUGA_ISLET, 0.9), **folk({"name": "Мак", "drift": -24.0},
                                                                   {"name": "Роза", "drift": -24.0})}},
                   {"face": 1}, {"wait": 0.5}])
    mark(cam, "островок", ack)
    say(cam, "z01", pause=0.4)
    say(cam, "r02", pause=0.5)
    cam.act([{"wait": 1.9}, {"setup": folk({"name": "Мак", "drift": 0.0}, {"name": "Роза", "drift": 0.0})},
             {"face": -1}, {"wait": 1.3}])
    # 15. Эпилог: в долине озеро между барханами; на сухом берегу из песка выглядывают пыхтуны.
    holes = [(x, ground(int(x))) for x in SHORE_HOLES]
    ack = cam.act([{"setup": {**scene("lake", VALLEY_LAKE), "sprite": [{"id": "sky", "remove": True}],
                              **folk(*jet_off("fall", len(FALL_WIDE)), *house_jets_off())}}, {"wait": 2.6},
                   {"setup": folk({"name": "Пых", "at": feet(*holes[0]), "out": 1.0, "face": -1})}, {"wait": 0.5},
                   {"setup": folk({"name": "Пух", "at": feet(*holes[1]), "out": 1.0, "face": -1})}])
    mark(cam, "эпилог", ack)
    say(cam, "n05", pause=2.0, mid=glide(4.0, VALLEY_LAKE, LAKE_SHORE, 5.0))
    mark(cam, "конец")


FLOOD_STEP = 0.3                    # секунд на две порции воды в ряду


def flood_steps(start):
    """Подъём воды в долине для say(mid=…): [(секунда, setup)] — ряд за рядом, по две порции."""
    steps = []
    at = start
    for row in range(FLOOR - 1, FLOOD_ROW - 1, -1):
        cells = [[x, row] for x in range(BASIN[0], BASIN[1] + 1) if ground(x) > row]
        for level in (2, 4, 6, 8):
            steps.append((round(at, 2), {"spring": [{"id": "flood", "cells": cells, "level": level, "sec": 0.12}]}))
            at += FLOOD_STEP
    return steps


def launch(movie=None, fps=30):
    """Одиночная игра с ожиданием команд между кадрами: в записи нет кадров простоя."""
    cam = Cat("zel", ZEL, BASE / "zel", "single")
    BASE.mkdir(parents=True, exist_ok=True)
    cam.start([f"--look={ZEL_LOOK}", "--seed=31337", "--biome=meadow", "--real-files", "--step",
               f"--world={WORLD_PACK.as_posix()}"],
              {"APPDATA": str(BASE / "app_zel")}, movie=movie, fps=fps)
    cam.wait_ready(300)
    return cam


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="d2")
    ap.add_argument("--tts", action="store_true", help="только голоса")
    a = ap.parse_args()
    if a.tts:
        tts()
        return
    for key in LINES:
        DUR[key] = vdur(key)
    MASKS.update(BD.build())
    RAW.mkdir(parents=True, exist_ok=True)
    movie = RAW / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    MARKS.clear()
    VO.clear()
    cam = launch(movie=movie)
    state = {"take": a.take}
    try:
        film(cam)
        state["ok"] = True
    finally:
        state["marks"] = list(MARKS)
        state["vo"] = list(VO)
        state["dur"] = DUR
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
        cam.quit()


if __name__ == "__main__":
    main()
