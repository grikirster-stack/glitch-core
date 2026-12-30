"""Съёмка «Звёздное зёрнышко 4. Многоустый» (сценарий — docs/video_star_seed_4.md).

Снимается так же, как третья часть (tools/video/star3_director.py): один процесс tools/llm_play.gd с
ожиданием команд между кадрами, декорации — блоки игры (tools/video/star4_sets.py), дали — маски
(tools/video/star4_backdrop.py), герои — котики в костюмах (tools/video/star4_folk.gd, setup "cast").

    python3 tools/video/star4_director.py --take under --view wide --mode board    # раскадровка
    python3 tools/video/star4_director.py --take under --view wide --mode movie    # запись
"""
import argparse
import functools
import math
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import star3_director as D3  # noqa: E402
import star4_backdrop as BD  # noqa: E402
import star4_sets as SET  # noqa: E402
from star4_lines import CHOIR_VOICES, CHOIR_WORDS, LINES, ROLES  # noqa: E402

ROOT = D3.ROOT
S2, ENV = D3.S2, D3.ENV
FPS = D3.FPS
at, do, cut, fly, talk, gone, cast, lips = D3.at, D3.do, D3.cut, D3.fly, D3.talk, D3.gone, D3.cast, D3.lips

VID = ROOT / "videos" / "star-seed-4"
RAW, VOICE = VID / "raw", VID / "voice"
BASE = ROOT / ".work" / "star4" / "run"

# Кто говорит: первая буква реплики → актёр. Рупор и воспоминание названы в самих планах.
SPEAKERS = {"h": "Голова", "p": "Первый", "q": "Второй", "b": "Бриндл", "s": "Морской кот", "y": "Многоустый",
            "r": "Рупор", "k": "Кир", "z": "Зелёнчик"}

NIGHT = 0.63                     # время суток: сумерки, звёзды уже видны
HERO_LIGHT, LAMP_LIGHT = 0.6, 0.6    # какую долю ночи фонари снимают с героев и с блоков
UNDER_SKY = {"sky_top": "#0C1234", "sky_hor": "#3A4E86", "far1": "#2A4A5A", "far_alt": "#4A5E8A", "far2": "#1F3A48",
             "mid1": "#1C3A3A", "mid2": "#2C5450"}
TOWER_SKY = {"sky_top": "#0E1648", "sky_hor": "#2C3E92", "far1": "#2A3478", "far_alt": "#38449A", "far2": "#222A66",
             "mid1": "#2C2A66", "mid2": "#3C3A82"}
STAGES = {
    "under": {"time": NIGHT, "far": "far_meadow", "mid": "mid_meadow", "tones": {"night": UNDER_SKY, "dusk": UNDER_SKY},
              "glow": "#FFC870"},
    "sea": {"time": NIGHT, "far": "far_meadow", "mid": "mid_meadow", "tones": {"night": UNDER_SKY, "dusk": UNDER_SKY},
            "glow": "#FFC870"},
    "tower": {"time": NIGHT, "far": "far_town", "mid": "mid_town", "tones": {"night": TOWER_SKY, "dusk": TOWER_SKY},
              "glow": "#FFC870"},
    "burrows": {"time": NIGHT, "far": "far_town", "mid": "mid_town", "tones": {"night": TOWER_SKY, "dusk": TOWER_SKY},
                "glow": "#FFC870"},
    "memory": {"time": S2.DAY, "far": "far_meadow", "mid": "mid_meadow", "tones": {}, "glow": "#FFE2A0"},
}
# С чего начинает каждый план: всё, что герой делал в прошлом, забыто.
REST = {"walk": 0, "work": 0, "hush": 0, "arms": 0, "nod": 0, "hx": 0, "hy": 0, "tilt": 0, "spin": 0, "hop": 0, "mood": 0,
        "gape": 0, "smile": 0, "mouth": 0, "swim": 0, "lit": 0}


def actor(name, kind, x, row, face=1, depth="front", **now):
    """Актёр в исходном виде: ступни в точке (столбец, ряд)."""
    return {"name": name, "kind": kind, "at": at(x, row), "face": face, "depth": depth, "now": {**REST, **now}}


def pose(name, **now):
    """Поменять числа актёра сразу."""
    return {"name": name, "now": now}


def slide(name, sec, **to):
    """Плавно довести числа актёра до новых."""
    return {"name": name, "to": to, "sec": sec}


def go(name, x, row, sec, even=False):
    """Плавно перевезти актёра в точку."""
    return {"name": name, "move": at(x, row), "sec": sec, "even": even}


def heaven(x, y, size):
    """Планета в небе (доли кадра); дневное солнце игры при ней лишнее."""
    return {"sky": {"moon": [x, y, size], "sun": 0}}


def splash(name, x, row, **now):
    return {"name": name, "kind": "splash", "at": at(x, row), "depth": "front", "now": now}


# ------------------------------------------------------------------ ПОДЛУЖЬЕ
FLOOR = SET.UNDER_FLOOR
DEEP_ROW = FLOOR + 7.6           # здесь под водой героя не видно
STAND_ROW = FLOOR + 0.7          # а так он стоит в воде по колено
HEAD_AT = (80.0, FLOOR - 3.2)
PALMS = ((73.5, FLOOR - 2.4), (86.5, FLOOR - 2.4))
FIRST_X, SECOND_X, BRINDLE_X = 68.2, 91.8, 122.5


def under_folk():
    """Все, кто живёт в Подлужье, — как стоят после пробуждения; Бриндл ещё под водой."""
    return [
        actor("Голова", "head", *HEAD_AT, zoom=2, mood=0, mouth=0),
        actor("Левая лапа", "palm", *PALMS[0], face=-1, zoom=1.6, pose=0),
        actor("Правая лапа", "palm", *PALMS[1], zoom=1.6, pose=0),
        actor("Первый", "first", FIRST_X, STAND_ROW, depth="back"),
        actor("Второй", "second", SECOND_X, STAND_ROW, face=-1, depth="back"),
        actor("Бриндл", "brindle", BRINDLE_X, DEEP_ROW, face=-1, depth="back", spin=0),
    ]


def under(*orders, light=HERO_LIGHT, lamp=LAMP_LIGHT, away=()):
    """Зал Подлужья в нужном виде с первого кадра: каждый план можно переснять отдельно."""
    named = {order.get("name") for order in orders}
    rest = [order for order in under_folk() if order["name"] not in named and order["name"] not in away]
    return do(0.0, {"light": light}, {"lamp": lamp}, *gone(*away), *rest, *orders)


def rise(name, x, start, sec=1.1):
    """Встаёт из воды по колено: брызги, круги и капли с одежды."""
    return [do(start, {"name": name, "at": at(x, DEEP_ROW)}, go(name, x, STAND_ROW - 0.5, sec * 0.7)),
            do(start + sec * 0.3, splash(f"Брызги {name}", x, FLOOR + 0.2, wide=30, tall=26)),
            do(start + sec * 0.7, go(name, x, STAND_ROW, sec * 0.3))]


def under_shots(view):
    def choose(wide, tall):
        return wide if view == "wide" else tall

    asleep = [actor("Голова", "head", 80.0, FLOOR + 0.1, zoom=2, mood=4, float=0, tilt=0, mouth=0),
              actor("Левая лапа", "palm", PALMS[0][0], FLOOR + 3.2, face=-1, depth="back", zoom=1.6, pose=0, float=0),
              actor("Правая лапа", "palm", PALMS[1][0], FLOOR + 3.2, depth="back", zoom=1.6, pose=0, float=0)]
    nobody = [actor("Первый", "first", FIRST_X, DEEP_ROW, depth="back"),
              actor("Второй", "second", SECOND_X, DEEP_ROW, face=-1, depth="back")]
    shots = []
    # 1. Ночной луг, круглая нора — и вниз по розовому спуску, до самого зала.
    murra = choose((0.73, 0.27, 0.2), (0.72, 0.2, 0.13))
    shots.append(cut(
        "луг", 7.5, choose([(0, 80, 17.4, 2.0), (1.3, 80, 17.4, 2.0), (6.6, 80, 63.6, 2.667)],
                           [(0, 80, 18.0, 3.0), (1.3, 80, 18.0, 3.0), (6.6, 80, 60.5, 3.0)]),
        [under(heaven(*murra), *asleep, *nobody, lamp=0.2), do(1.6, {"lamp": LAMP_LIGHT, "sec": 2.4})],
        fx=[(0.0, "сверчки"), (1.3, "спуск")], board=(0.1, 2.6, 3.6, 4.6, 5.6, 7.4), pre=0.6))
    # 2. Голова открывает глаза, лапы выходят из колодцев.
    shots.append(cut(
        "раскройтесь", 6.0, choose([(0, 80, 66.0, 3.333), (1.5, 80, 64.8, 3.333)], (80, 63.5, 4.0)),
        [under(*asleep, *nobody),
         do(0.2, go("Левая лапа", *PALMS[0], 0.9)), do(0.35, go("Правая лапа", *PALMS[1], 0.9)),
         do(0.35, pose("Голова", mood=0)), do(0.5, go("Голова", *HEAD_AT, 0.9), slide("Голова", 0.9, float=1.6)),
         do(1.1, pose("Левая лапа", float=1.2), pose("Правая лапа", float=1.2)),
         do(2.5, slide("Голова", 0.3, nod=8)), do(3.1, slide("Голова", 0.4, nod=0)),
         do(4.5, pose("Левая лапа", pose=1), pose("Правая лапа", pose=1)), do(5.3, pose("Левая лапа", pose=0), pose("Правая лапа", pose=0))],
        say=[(0.9, "h01")], fx=[(0.2, "лапы"), (0.5, "парит")], board=(0.05, 0.6, 1.4, 3.5, 5.8)))
    # 3. Из воды под тёмной аркой встаёт Первый.
    shots.append(cut(
        "первый", 2.25, choose((66.0, 66.6, 4.0), (66.4, 65.6, 6.0)),
        [under(nobody[0], nobody[1]), *rise("Первый", FIRST_X, 0.15)],
        fx=[(0.4, "всплеск")], board=(0.1, 0.55, 0.9, 1.4, 2.2)))
    # 4. Весь зал: Первый стоит, поднимается Второй.
    shots.append(cut(
        "зал", 3.0, choose((80, 63.6, 2.667), [(0, 75, 62.0, 3.0), (2.8, 85, 62.0, 3.0)]),
        [under(nobody[1]), *rise("Второй", SECOND_X, 0.5), do(1.6, slide("Голова", 0.4, nod=6))],
        fx=[(0.75, "всплеск")], board=(0.1, 1.0, 2.9)))
    # 5–6. Кого услышат? Только не Второго.
    shots.append(cut(
        "кого", 2.0, choose((68.6, 69.2, 10.667), (68.2, 68.2, 12.0)),
        [under(), do(0.2, pose("Первый", nod=-6)), do(1.4, slide("Первый", 0.3, nod=0))], say=[(0.3, "p01")],
        board=(0.1, 0.9, 1.9)))
    shots.append(cut(
        "не меня", 4.25, choose((91.3, 68.95, 10.667), (91.8, 68.2, 12.0)),
        [under(actor("Второй", "second", SECOND_X, STAND_ROW, face=-1, depth="back", mood=4, nod=6)),
         do(1.55, pose("Второй", mood=2, nod=0)), do(2.3, pose("Второй", hush=1)), do(3.75, pose("Второй", hush=0, mood=5))],
        say=[(0.4, "q01")], board=(0.2, 1.3, 1.8, 3.0, 4.2)))
    # 7. Лапа указывает туда, где ещё никто не встал.
    shots.append(cut(
        "а он", 2.0, choose((81.8, 64.4, 4.667), (82.4, 64.0, 6.0)),
        [under(), do(0.15, pose("Правая лапа", pose=2), go("Правая лапа", 86.2, FLOOR - 3.6, 0.35)), do(0.2, slide("Голова", 0.3, hx=1.5))],
        say=[(0.5, "h02")], fx=[(0.15, "жест")], board=(0.1, 0.7, 1.9)))
    # 8. Встаёт Бриндл.
    shots.append(cut(
        "бриндл", 3.25, choose([(0, 122.5, 66.4, 4.0), (1.0, 122.5, 66.4, 4.0), (2.6, 122.9, 67.6, 5.333)],
                               [(0, 122.5, 65.6, 6.0), (1.0, 122.5, 65.6, 6.0), (2.6, 122.5, 66.6, 7.0)]),
        [under(), *rise("Бриндл", BRINDLE_X, 0.2), do(1.55, pose("Бриндл", nod=-5))],
        say=[(1.75, "b01")], fx=[(0.45, "всплеск")], board=(0.1, 0.7, 1.4, 2.2, 3.2)))
    # 9–11. Хватит ли дыхания? Голова подлетела, за ней — окно в звёзды.
    head_x, near_x = choose((115.0, 124.2), (116.2, 122.8))      # вертикали нужно теснее
    near = [actor("Голова", "head", head_x, FLOOR - 2.0, zoom=2), actor("Правая лапа", "palm", 110.2, FLOOR - 1.6, face=-1, zoom=1.6, pose=0),
            actor("Левая лапа", "palm", choose(119.4, 120.0), FLOOR - choose(1.6, 1.0), zoom=1.6, pose=0),
            actor("Бриндл", "brindle", near_x, STAND_ROW, face=-1, depth="back")]
    shots.append(cut(
        "дыхания", 2.25, choose((117.4, 66.0, 4.0), (119.0, 65.0, 5.0)),
        [under(*near), do(0.5, slide("Голова", 0.4, nod=7))], say=[(0.4, "h03")], board=(0.1, 1.1, 2.2)))
    shots.append(cut(
        "больше", 2.25, choose((123.6, 68.95, 10.667), (near_x, 68.2, 12.0)),
        [under(*near), do(0.9, slide("Бриндл", 0.3, nod=-7)), do(1.95, pose("Бриндл", smile=1))], say=[(0.25, "b02")],
        board=(0.1, 1.0, 2.2)))
    shots.append(cut(
        "отнеси", 2.5, choose((116.0, 64.5, 5.333), (116.4, 65.3, 7.0)),
        [under(*near), do(1.0, slide("Голова", 0.35, nod=8)), do(1.9, slide("Голова", 0.35, nod=0))], say=[(0.35, "h04")],
        board=(0.1, 1.2, 2.4)))
    # 12. Нырок: только ноги над водой.
    dive = actor("Бриндл", "brindle", 122.4, STAND_ROW, face=1, depth="back", spin=0, arms=1)
    shots.append(cut(
        "нырок", 2.5, choose((121.0, 66.7, 4.667), (121.6, 65.4, 6.0)),
        [under(*near[:3], dive),
         *fly("Бриндл", ((122.4, STAND_ROW), (123.4, FLOOR - 5.6), (125.4, FLOOR + 0.8)), 0.3, 0.62, even=True,
              make=lambda k: {"now": {"spin": 172 * S2.smooth(k)}}),
         do(0.86, splash("Брызги нырка", 125.4, FLOOR + 0.2, wide=44, tall=52, many=40)),
         do(0.95, pose("Бриндл", walk=1, gait=3.2)), do(1.55, go("Бриндл", 125.6, FLOOR + 6.5, 0.7)),
         do(1.66, splash("Брызги ног", 125.5, FLOOR + 0.2, wide=26, tall=22)), do(1.9, slide("Голова", 0.4, nod=9))],
        fx=[(0.3, "прыжок"), (0.86, "всплеск"), (1.66, "буль")], board=(0.1, 0.5, 0.75, 1.0, 1.4, 1.8, 2.4)))
    return shots


# ------------------------------------------------------------------ МОРСКОЙ КОТ
LAIR = (138.9, 54.4)             # середина головы Морского кота в нише
SEA_FOLK = ("Бриндл", "Морской кот", "Волны", "Волны позади", "Толща", "Пузыри", "Пузыри кота", "Дыхание")


def sea(*orders, light=HERO_LIGHT, lamp=LAMP_LIGHT):
    """Морские ходы: в кадре только те, кого назвали."""
    named = {order.get("name") for order in orders}
    return do(0.0, {"light": light}, {"lamp": lamp}, *gone(*[name for name in SEA_FOLK if name not in named]), *orders)


def murk(lit=1.0, ray=1.0, run=0.0):
    """Толща воды поверх кадра."""
    return {"name": "Толща", "kind": "murk", "at": [0, 0], "depth": "over", "now": {"lit": lit, "ray": ray, "run": run}}


def bubbles(name, x, row, **now):
    return {"name": name, "kind": "bubbles", "at": at(x, row), "depth": "front", "now": now}


def seacat(x, row, face=-1, **now):
    """Морской кот: at — середина головы."""
    return actor("Морской кот", "seacat", x, row, face=face, **{"zoom": 1.4, "curl": 1, "ride": 0, "rider_lit": 0, "rise": 0, **now})


def sea_shots(view):
    def choose(wide, tall):
        return wide if view == "wide" else tall

    shots = []
    # 1. Затопленный ход: бурная вода под сводами с красными окнами.
    stroke, pace = 0.55, 4.6         # гребок, с; скорость, клеток в секунду
    waves = [{"name": name, "kind": "waves", "at": at(SET.TUNNEL[0], SET.WATERLINE + low), "depth": depth,
              "now": {"wide": 90 * 16, "tall": tall, "run": run, "shift": shift}}
             for name, depth, low, tall, run, shift in (("Волны", "front", 0.5, 9, 96, 0), ("Волны позади", "back", 0.1, 8, 60, 200))]
    shots.append(cut(
        "туннель", 4.0, choose([(0, 44, 55.4, 3.333), (4.0, 44 + pace * 4, 55.4, 3.333, "ровно")],
                               [(0, 43, 55.6, 6.0), (4.0, 43 + pace * 4, 55.6, 6.0, "ровно")]),
        [sea(actor("Бриндл", "brindle", 42.6, SET.WATERLINE - 0.4, depth="back", swim=1), *waves),
         do(0.0, go("Бриндл", 42.6 + pace * 4 + 1.6, SET.WATERLINE - 0.4, 4.0, even=True)),
         *[do(0.2 + k * stroke, splash(f"Брызги {k % 2}", 44.6 + (0.2 + k * stroke) * (pace + 0.4), SET.WATERLINE + 0.1,
                                       wide=18, tall=20, many=18, life=0.7)) for k in range(7)]],
        fx=[(0.0, "поток")], board=(0.1, 1.4, 2.7, 3.9)))
    # 2. Под водой: пузыри и мантия волной.
    shots.append(cut(
        "плывёт", 1.75, choose([(0, 120.6, 55.0, 5.333), (1.75, 125.2, 55.2, 5.333, "ровно")], [(0, 120.4, 55.0, 7.0), (1.75, 125.0, 55.2, 7.0, "ровно")]),
        [sea(actor("Бриндл", "brindle", 119.6, 55.4, swim=1), murk(0.8, run=-6), bubbles("Пузыри", 121.0, 54.8, many=16, wide=16, tall=60, drift=-46)),
         do(0.0, go("Бриндл", 124.6, 55.6, 1.75, even=True), go("Пузыри", 126.0, 55.0, 1.75, even=True))],
        fx=[(0.0, "пузыри")], board=(0.1, 0.9, 1.7)))
    # 3. Морской кот спит в тёмной нише.
    shots.append(cut(
        "ниша", 2.5, choose((132.4, 55.4, 3.333), (134.6, 55.0, 5.0)),
        [sea(actor("Бриндл", "brindle", choose(121.0, 127.2), 56.4, swim=1), seacat(*LAIR, mood=4), murk(0.8),
             bubbles("Пузыри", choose(122.4, 128.6), 55.8, many=12, wide=14, tall=56, drift=-24)),
         do(0.0, go("Бриндл", 130.4, 56.0, 2.1), go("Пузыри", 131.8, 55.4, 2.1)), do(1.7, pose("Морской кот", mood=0))],
        fx=[(0.0, "пузыри"), (1.7, "глаза")], board=(0.1, 1.2, 2.4)))
    # 4. Глаза загораются, лиловое дыхание уходит к Бриндлу.
    shots.append(cut(
        "услышаны", 4.0, choose((137.4, 53.5, 6.667), (138.2, 54.2, 9.0)),
        [sea(seacat(*LAIR), murk(0.6), bubbles("Пузыри кота", 137.4, 56.0, many=6, wide=10, tall=50)),
         do(0.1, slide("Морской кот", 0.5, lit=1)),
         do(0.7, {"name": "Дыхание", "kind": "breath", "at": at(LAIR[0] - 1.2, LAIR[1] + 0.7), "depth": "front",
                  "now": {"grow": 0, "aim": 176, "long": 120, "lit": 1}}, slide("Дыхание", 3.0, grow=1)),
         do(3.35, slide("Морской кот", 0.35, lit=0)), do(3.6, pose("Морской кот", mood=4))],
        say=[(0.45, "s01")], fx=[(0.1, "глаза"), (0.7, "выдох")], board=(0.1, 1.2, 2.4, 3.9)))
    # 5. Дыхание доходит до Бриндла: глаза вспыхивают и гаснут, он улыбается.
    shots.append(cut(
        "вспышка", 3.0, choose((130.4, 55.3, 10.667), (130.2, 55.0, 12.0)),
        [sea(actor("Бриндл", "brindle", 130.2, 56.4), murk(0.6), bubbles("Пузыри", 129.6, 55.4, many=8, wide=22, tall=60),
             {"name": "Дыхание", "kind": "breath", "at": at(136.0, 55.0), "depth": "front", "now": {"grow": 0, "aim": 180, "long": 90, "lit": 0.9}}),
         do(0.05, slide("Дыхание", 0.8, grow=1)), do(0.55, pose("Бриндл", mood=2), slide("Бриндл", 0.35, lit=1)),
         do(1.5, slide("Дыхание", 0.6, lit=0)), do(1.75, slide("Бриндл", 0.4, lit=0)), do(2.15, pose("Бриндл", mood=0, smile=1))],
        fx=[(0.05, "выдох"), (0.55, "глаза")], board=(0.1, 0.8, 1.5, 2.2, 2.9)))
    # 6. За хвост — и в темноту.
    shots.append(cut(
        "хвост", 3.75, choose([(0, 143.0, 54.6, 3.333), (3.75, 187.0, 54.0, 3.333, "ровно")], [(0, 143.6, 54.6, 4.0), (3.75, 187.6, 54.0, 4.0, "ровно")]),
        [sea(seacat(146.0, 55.0, face=1, curl=0, ride=1), murk(0.8, run=-10), bubbles("Пузыри", 141.0, 55.0, many=18, wide=40, tall=70, drift=-60)),
         do(0.0, go("Морской кот", 191.0, 53.2, 3.75, even=True), go("Пузыри", 186.0, 53.4, 3.75, even=True)),
         do(0.7, {"lamp": 0.2, "sec": 2.6}, {"light": 0.45}), do(1.0, slide("Морской кот", 1.4, rider_lit=0.7, lit=0.5))],
        fx=[(0.0, "рывок")], board=(0.1, 1.2, 2.4, 3.6)))
    # 7. Дно колодца: «Поднимись».
    shots.append(cut(
        "поднимись", 1.5, choose((216.8, 84.2, 5.333), (217.0, 84.0, 6.0)),
        [sea(seacat(219.4, 84.6, mood=0, lit=0.3), actor("Бриндл", "brindle", 214.4, 86.6, nod=-12), murk(0.8, ray=1.6),
             bubbles("Пузыри", 214.8, 85.0, many=8, wide=14, tall=70), lamp=0.45)],
        say=[(0.35, "s02")], board=(0.1, 0.8, 1.4)))
    # 8. Наверх, мимо ажурного окна.
    shots.append(cut(
        "колодец", 4.5, choose([(0, 217.0, 82.4, 4.0), (0.35, 217.0, 82.4, 4.0), (4.3, 217.0, 54.8, 4.0)],
                               [(0, 217.0, 81.0, 6.0), (0.35, 217.0, 81.0, 6.0), (4.3, 217.0, 59.2, 6.0)]),
        [sea(actor("Бриндл", "brindle", 215.6, 85.0, arms=2, air=1, nod=-10), seacat(219.4, 84.6), murk(0.8, ray=1.6),
             bubbles("Пузыри", 215.6, 84.0, many=18, wide=22, tall=90), lamp=0.4),
         do(0.35, go("Бриндл", 217.0, choose(56.4, 57.6), 3.95), go("Пузыри", 217.0, choose(55.6, 57.0), 3.95)), do(1.6, {"lamp": 0.65, "sec": 2.4})],
        fx=[(0.35, "вверх")], board=(0.1, 1.4, 2.2, 3.0, 4.4)))
    # 9. Белый зал: выбирается из круглого бассейна.
    shots.append(cut(
        "белый зал", 3.5, choose([(0, 216.4, 33.8, 2.667), (0.9, 216.4, 33.8, 2.667), (2.7, 221.4, 36.0, 4.0)],
                                 [(0, 216.8, 33.6, 5.0), (1.2, 216.8, 33.6, 5.0), (2.6, 222.4, 34.4, 6.0)]),
        [sea(actor("Бриндл", "brindle", 216.4, SET.WHITE_FLOOR + 5.0, depth="back")),
         do(0.1, go("Бриндл", 216.4, SET.WHITE_FLOOR + 0.4, 0.8)), do(0.4, splash("Брызги 0", 216.4, SET.WHITE_FLOOR + 0.2, wide=34, tall=34)),
         *fly("Бриндл", ((216.4, SET.WHITE_FLOOR + 0.6), (219.6, SET.WHITE_FLOOR - 6.6), (225.2, SET.WHITE_FLOOR)), 1.35, 0.75, even=True,
              make=lambda k: {"depth": "front", "now": {"air": int(k < 1), "arms": int(k < 0.9)}}),
         do(1.5, splash("Брызги 1", 217.4, SET.WHITE_FLOOR + 0.2, wide=24, tall=26)),
         *[do(2.3 + k * 0.08, pose("Бриндл", tilt=(7 if k % 2 else -7) if k < 6 else 0)) for k in range(7)],
         do(2.95, pose("Бриндл", nod=-9))],
        fx=[(0.4, "всплеск"), (1.35, "прыжок"), (2.3, "капли")], board=(0.1, 0.8, 1.3, 1.7, 2.2, 3.4)))
    return shots


# ------------------------------------------------------------------ БАШНЯ И МНОГОУСТЫЙ
TOWER_FOLK = ("Бриндл", "Многоустый", "Капли 0", "Капли 1", "Капли 2", "Эхо")
PACE = 2.625                     # шаг котика, клеток в секунду: walk 1, gait 1.9
RING_SIDE, RING_FACE = 200.6, 185.0      # где стоит кольцо: у лиловой стены и на фоне ночи


def tower(*orders, moon=(0.17, 0.24, 0.17), light=HERO_LIGHT, lamp=LAMP_LIGHT):
    """Башня и терраса: в кадре только те, кого назвали; глаз смотрит вниз, на холм."""
    named = {order.get("name") for order in orders}
    eye = [] if "Глаз" in named else [pose("Глаз", big=0, zoom=2, gx=-0.3, gy=0.3, lid=0, awake=0)]
    return do(0.0, {"light": light}, {"lamp": lamp}, heaven(*moon), *gone(*[name for name in TOWER_FOLK if name not in named]), *eye, *orders)


def climb(name, x0, x1, start, sec, row_of):
    """Подъём по ступеням: под ступнями — ряд декорации, у кромки следующей ступени — мягко вверх."""
    def feet(x):
        here, ahead = row_of(math.floor(x)), row_of(math.floor(x) + 1)
        edge = S2.smooth(max(0.0, (x - math.floor(x) - 0.4) / 0.6))
        return here + (ahead - here) * edge if ahead < here else here

    count = round(sec * FPS)
    walk = [do(start, pose(name, walk=1, gait=1.9))]
    for k in range(count + 1):
        x = x0 + (x1 - x0) * k / count
        walk.append(do(start + k / FPS, {"name": name, "at": at(x, feet(x))}))
    return walk


def echo(name, x, row, start, sec, moon=(0.17, 0.24, 0.17), **now):
    """Голос уходит вверх, и звёзды зажигаются одна за другой — кроме тех, что за планетой."""
    now = {"grow": 0, "fade": 0, "mx": moon[0], "my": moon[1], "mr": moon[2], **now}
    return [do(start, {"name": name, "kind": "echo", "at": at(x, row), "depth": "front", "now": now}, slide(name, sec, grow=1))]


def mouths(x, turn=0, face=-1, **now):
    """Многоустый на своих колёсиках: turn 0 — лицом к нам, 90 — ребром."""
    return actor("Многоустый", "mouths", x, SET.TERRACE_FLOOR, face=face, **{"turn": turn, "many": 0.12, **now})


def tower_shots(view):
    def choose(wide, tall):
        return wide if view == "wide" else tall

    murra = choose((0.17, 0.24, 0.17), (0.22, 0.17, 0.105))
    stage, call = functools.partial(tower, moon=murra), functools.partial(echo, "Эхо", moon=murra)
    shots = []

    # 1. Ступени и мокрый подол: он уже поднимается.
    def flight(x):
        return SET.spiral_row(x, 1)

    hem = 33.6
    shots.append(cut(
        "подол", 1.75, choose([(0, hem - 0.6, flight(32) + 1.3, 10.667), (1.75, hem + 1.6, flight(32) + 0.5, 10.667, "ровно")],
                              [(0, 32.3, flight(32) + 0.5, 14.0), (0.4, 32.5, flight(32) + 0.4, 14.0), (1.7, 35.2, flight(32) - 1.4, 14.0)]),
        [stage(actor("Бриндл", "brindle", 31.2, flight(31))), *climb("Бриндл", 31.2, 31.2 + PACE * 1.75, 0.0, 1.75, flight),
         *[do(0.25 + k * 0.45, splash(f"Капли {k}", 31.9 + PACE * (0.25 + k * 0.45), flight(int(31.9 + PACE * (0.25 + k * 0.45))) + 0.05,
                                      wide=7, tall=5, many=6, life=0.4)) for k in range(3)]],
        fx=[(0.0, "шаги"), (0.25, "капли")], board=(0.1, 0.9, 1.7)))
    # 2. Винтовая лестница: крошечный Бриндл среди красных дверей.
    shots.append(cut(
        "винтовая", 4.0, choose([(0, 48.0, 52.0, 2.0), (1.0, 48.0, 52.0, 2.0), (3.8, 48.4, 49.2, 4.0)],
                                [(0, 46.0, 50.0, 3.0), (1.0, 46.0, 50.0, 3.0), (3.8, 48.0, 48.8, 5.0)]),
        [stage(actor("Бриндл", "brindle", 38.0, flight(38))), *climb("Бриндл", 38.0, 38.0 + PACE * 4.0, 0.0, 4.0, flight)],
        fx=[(0.0, "шаги")], board=(0.1, 1.2, 2.6, 3.9)))
    # 3. Ночной холм: тропа к башне, взгляд скользит вверх по стене.
    walk_x = choose(111.0, 117.6)
    shots.append(cut(
        "холм", 3.5, choose([(0, 122.0, 60.4, 2.0), (0.9, 122.0, 60.4, 2.0), (3.3, 130.0, 43.6, 2.0)],
                            [(0, 122.6, 57.6, 5.0), (0.5, 122.6, 57.6, 5.0), (3.3, 130.2, 50.6, 3.0)]),
        [stage(actor("Бриндл", "brindle", walk_x, SET.hill_row(math.floor(walk_x)))),
         *climb("Бриндл", walk_x, walk_x + PACE * 3.5, 0.0, 3.5, SET.hill_row)],
        fx=[(0.0, "сверчки"), (0.0, "шаги")], board=(0.1, 0.9, 1.7, 2.5, 3.4)))
    # 4. Глаз башни закатывается к небу — и опускается на гостя.
    look = {"big": 1, "zoom": 1, "lid": 0, "awake": 1}
    shots.append(cut(
        "глаз", 3.0, choose((135.0, 37.5, 5.333), (135.0, 37.5, 6.0)),
        [stage(pose("Глаз", gx=0.1, gy=0.1, **look)), do(0.5, slide("Глаз", 0.6, gy=-1.0, gx=0.0)),
         do(1.6, slide("Глаз", 0.7, gy=0.7, gx=-0.5))],
        fx=[(0.5, "глаз"), (1.6, "глаз")], board=(0.1, 0.8, 1.3, 2.0, 2.9)))
    # 5. Бриндл внизу смотрит на неё.
    shots.append(cut(
        "снизу", 2.0, choose((128.4, 61.2, 8.0), (127.6, 60.4, 10.0)),
        [stage(actor("Бриндл", "brindle", 126.8, SET.hill_row(126), nod=-14)), do(1.1, slide("Бриндл", 0.4, nod=-5))],
        board=(0.1, 1.0, 1.9)))

    # ---- Терраса: Бриндл и Многоустый.
    floor = SET.TERRACE_FLOOR
    side_x, face_x = RING_SIDE - 8.0, RING_FACE - 5.8
    shots.append(cut(
        "многоустый", 4.0, choose([(0, 194.6, 41.6, 2.667), (0.3, 194.6, 41.6, 2.667), (2.4, 196.6, 38.6, 3.333)],
                                  [(0, 197.0, 40.0, 4.0), (0.3, 197.0, 40.0, 4.0), (2.4, 197.0, 39.4, 5.0)]),
        [stage(actor("Бриндл", "brindle", choose(side_x, RING_SIDE - 6.4), floor), mouths(RING_SIDE, turn=90)),
         do(2.2, slide("Многоустый", 1.2, turn=0)), do(3.4, pose("Многоустый", smile=1))],
        say=[(0.4, "b03")], fx=[(2.2, "кольцо")], board=(0.1, 1.4, 2.6, 3.0, 3.9)))
    shots.append(cut(
        "повторю", 6.5, choose([(0, 184.4, 39.9, 4.667), (4.4, 184.4, 39.9, 4.667), (6.3, 185.2, 39.6, 5.333)],
                               [(0, 183.0, 40.2, 6.0), (6.4, 184.0, 40.2, 6.0)]),
        [stage(actor("Бриндл", "brindle", choose(face_x, RING_FACE - 5.0), floor, nod=-6), mouths(RING_FACE)),
         do(1.9, slide("Многоустый", 0.3, nod=6)), do(2.4, slide("Многоустый", 0.3, nod=0)), do(3.6, slide("Многоустый", 1.6, many=1)),
         do(6.1, slide("Многоустый", 0.3, many=0.12))],
        say=[(0.35, "y01")], fx=[(4.4, "хор")], board=(0.1, 2.0, 3.8, 4.8, 5.8, 6.4)))
    # Хор подхватывает одно слово.
    start = 2.3
    shots.append(cut(
        "возвестить", 4.25, choose((183.0, 40.2, 5.333), (183.0, 40.2, 6.0)),
        [stage(actor("Бриндл", "brindle", choose(face_x, RING_FACE - 5.0), floor, nod=-5), mouths(RING_FACE)),
         *call(RING_FACE, floor - 3.2, start, 2.6, long=230, many=14),
         do(start - 0.1, slide("Многоустый", 1.1, many=1)), *talk("Многоустый", "choir_luminara_mouth", start),
         do(4.0, slide("Многоустый", 0.25, many=0.12))],
        say=[(0.3, "b04")], fx=[(start, "луминара")], board=(0.1, 1.4, 2.6, 3.3, 4.2)))
    # Взгляд — к звёздам, которые его услышат.
    shots.append(cut(
        "на звёздах", 3.5, choose([(0, 185.0, 39.4, 5.333), (0.7, 185.0, 39.4, 5.333), (3.2, 184.8, 33.2, 3.333)],
                                  [(0, 184.0, 40.2, 6.0), (0.7, 184.0, 40.2, 6.0), (3.2, 184.8, 38.4, 4.0)]),
        [stage(actor("Бриндл", "brindle", choose(face_x, RING_FACE - 5.0), floor, nod=-8), mouths(RING_FACE, nod=-9)),
         do(0.2, slide("Многоустый", 0.6, many=0.6)), *call(RING_FACE, floor - 3.2, 0.7, 2.6, long=choose(270, 330), many=40)],
        say=[(0.3, "y02")], fx=[(0.7, "звёзды")], board=(0.1, 1.2, 1.8, 2.4, 3.0, 3.45)))
    # «У меня своя весть»: оглядывается и говорит тише.
    near_x = RING_FACE - 4.6
    shots.append(cut(
        "вечные норы", 5.75, choose([(0, 182.4, 41.6, 6.667), (1.2, 182.4, 41.6, 6.667), (4.4, 181.4, 42.0, 8.0)],
                                    [(0, 181.0, 41.6, 10.0), (1.2, 181.0, 41.6, 10.0), (4.4, 180.8, 41.9, 12.0)]),
        [stage(actor("Бриндл", "brindle", near_x, floor), mouths(RING_FACE)), do(0.35, pose("Бриндл", mood=3)),
         do(0.95, {"name": "Бриндл", "face": -1}), do(1.45, {"name": "Бриндл", "face": 1}, pose("Бриндл", mood=0)),
         do(1.6, slide("Бриндл", 0.4, tilt=5, hx=1)), do(4.0, slide("Бриндл", 0.4, nod=7))],
        say=[(0.3, "b05")], board=(0.1, 1.1, 1.8, 3.4, 5.6), cols=24))
    shots.append(cut(
        "не дозволяет", 3.25, choose((184.6, 39.1, 8.0), (184.8, 41.5, 9.0)),
        [stage(actor("Бриндл", "brindle", near_x, floor, nod=-6), mouths(RING_FACE, mood=3)),
         *[do(0.5 + k * 0.34, slide("Многоустый", 0.3, nod=(-7 if k % 2 else 7) if k < 6 else 0)) for k in range(7)]],
        say=[(0.4, "y03")], board=(0.1, 1.2, 2.2, 3.1)))
    # Раскручивает кольцо: быстрее всяких слов.
    turns = 5
    shots.append(cut(
        "колесо", 3.0, choose((183.6, 40.0, 5.333), (183.8, 40.7, 7.0)),
        [stage(actor("Бриндл", "brindle", near_x, floor), mouths(RING_FACE, mood=2)), do(0.1, pose("Бриндл", walk=1, gait=1.9)),
         do(0.1, go("Бриндл", 182.2, floor, 0.55)), do(0.65, pose("Бриндл", walk=0, work=1)),
         *[do(0.75 + k / FPS, pose("Многоустый", turn=360.0 * turns * (1.0 - (1.0 - k / 120) ** 2.2))) for k in range(121)],
         do(1.2, pose("Бриндл", work=0)), do(1.2, go("Бриндл", 181.0, floor, 0.4)), do(2.8, pose("Многоустый", turn=0, mood=6))],
        fx=[(0.75, "крутит")], board=(0.1, 0.7, 0.95, 1.2, 1.7, 2.3, 2.9)))
    shots.append(cut(
        "ждут", 3.5, choose((184.0, 40.0, 5.333), (183.8, 40.2, 6.0)),
        [stage(actor("Бриндл", "brindle", 181.0, floor, nod=-5), mouths(RING_FACE, mood=6)), do(1.3, slide("Многоустый", 0.3, nod=6)),
         do(2.5, slide("Многоустый", 0.3, nod=0))],
        say=[(0.4, "y04")], board=(0.1, 1.6, 3.4)))
    # Весть — шёпотом, на ухо.
    shots.append(cut(
        "шёпот", 3.0, choose([(0, 183.4, 41.4, 6.667), (2.8, 183.4, 41.2, 8.0)], [(0, 183.2, 41.4, 9.0), (2.8, 183.2, 41.7, 10.0)]),
        [stage(actor("Бриндл", "brindle", 181.0, floor), mouths(RING_FACE, mood=0)), do(0.1, pose("Бриндл", walk=1, gait=1.9)),
         do(0.1, go("Бриндл", 182.4, floor, 0.5)), do(0.6, pose("Бриндл", walk=0, hush=1), slide("Бриндл", 0.3, nod=-10)),
         *[do(0.9 + k * 0.16, pose("Бриндл", mouth=k % 2)) for k in range(12)], do(1.6, pose("Многоустый", mood=2))],
        fx=[(0.9, "шёпот")], board=(0.1, 0.8, 1.8, 2.9)))
    # Крючок для YouTube: в фильм не входит. Многоустый обещает — и тут же заговаривают все его рты.
    if view == "wide":
        shots.append(cut(
            "крючок", 4.0, [(0, 184.6, 41.7, 4.667), (1.5, 184.6, 41.7, 4.667), (3.9, 185.0, 42.0, 5.333)],
            [stage(actor("Бриндл", "brindle", face_x, floor, nod=-6), mouths(RING_FACE)), *talk("Многоустый", "yt_hook", 0.05),
             do(1.5, slide("Многоустый", 1.0, many=1)), do(3.75, slide("Многоустый", 0.2, many=0.12))],
            say=[(0.05, "yt_hook", None)], board=(0.1, 1.2, 2.2, 3.0, 3.6, 3.95)))
    return shots


# ------------------------------------------------------------------ ВЕЧНЫЕ НОРЫ
BURROW = SET.BURROW_FLOOR
HORNS = ("Рупор", "Рупор арки", "Рупор аркады", "Рупор сада")
# Слушатели под аркой: на сколько столбцов от середины, ряд, размер, чьё платье, слой. Ближе — крупнее.
LISTENERS = ((0.0, BURROW, 1.9, 1, "front"), (-2.7, BURROW - 1, 1.6, 0, "front"), (2.7, BURROW - 1, 1.6, 0, "front"),
             (-4.9, BURROW - 2, 1.4, 1, "back"), (4.9, BURROW - 2, 1.4, 1, "back"))
PILGRIMS = {"Тим": 73, "Кир": 67, "Третий": 12872}      # трое в оранжевом: кто в накидке (облик котика)
BURROW_FOLK = (*[f"Слушатель {k}" for k in range(len(LISTENERS))], *PILGRIMS, "Дымок", "Вспышка", "Голос")


def burrows(*orders, light=HERO_LIGHT, lamp=LAMP_LIGHT):
    """Вечные норы: в кадре только те, кого назвали; рупоры выехали и молчат."""
    named = {order.get("name") for order in orders}
    horns = [pose(name, out=1, turn=200, wave=0) for name in HORNS if name not in named]
    return do(0.0, {"light": light}, {"lamp": lamp}, *gone(*[name for name in BURROW_FOLK if name not in named]), *horns, *orders)


def pilgrim(name, x, row, face=1, depth="front", **now):
    return actor(name, "ward", x, row, face=face, depth=depth, **{"look": PILGRIMS[name], "zoom": 1.5, "gx": 0, "gy": 0, **now})


def loud(name, start, sec):
    """Рупор говорит: расходятся кольца, раструб вертится из стороны в сторону."""
    turns = [do(start + 0.6 * k, slide(name, 0.35, turn=(275, 190, 240, 160)[k % 4])) for k in range(max(1, int(sec / 0.6)))]
    return [do(start, slide(name, 0.15, wave=1)), *turns, do(start + sec, slide(name, 0.3, wave=0))]


def words(view, who, text, start, sec):
    """Кусок реплики облачком (только в широком кадре: в вертикали подписи кладёт монтаж)."""
    return [(start, {"say": {"who": f"@cast:{who}", "text": text, "t": sec}})] if view == "wide" else []


def burrows_shots(view):
    def choose(wide, tall):
        return wide if view == "wide" else tall

    shots = []
    # 1. Сад на уступах под землёй: здесь живут.
    walkers = [actor("Слушатель 0", "dweller", 56.0, SET.TERRACES[1][2], face=-1, who=0, walk=1, gait=1.6),
               actor("Слушатель 1", "dweller", 28.0, SET.TERRACES[2][2], who=1, walk=1, gait=1.6),
               actor("Слушатель 2", "dweller", 52.6, BURROW, face=-1, who=1),
               actor("Слушатель 3", "dweller", 22.6, SET.TERRACES[0][2], who=0)]
    shots.append(cut(
        "сад", 2.0, choose([(0, 40, 38.0, 2.0), (2.0, 40, 40.6, 2.0, "ровно")], [(0, 31.6, 35.0, 3.0), (2.0, 31.6, 38.0, 3.0, "ровно")]),
        [burrows(*walkers), do(0.0, go("Слушатель 0", 52.0, SET.TERRACES[1][2], 2.0, even=True), go("Слушатель 1", 32.0, SET.TERRACES[2][2], 2.0, even=True))],
        fx=[(0.0, "сад")], board=(0.1, 1.0, 1.9)))
    # 2. Из серой плитки выезжает рупор — и говорит голосом Бриндла.
    shots.append(cut(
        "рупор", 3.75, choose((81.0, 43.0, 6.667), (81.0, 43.0, 10.0)),
        [burrows(pose("Рупор", out=0, turn=200, wave=0)), do(0.5, slide("Рупор", 0.8, out=1)), do(1.35, slide("Рупор", 0.35, turn=270)),
         *loud("Рупор", 1.85, 1.45), *words(view, "Рупор", "Жители Вечных нор!", 1.85, 1.9)],
        say=[(1.85, "r01", None)], fx=[(0.5, "рупор"), (1.35, "раструб")], board=(0.1, 0.8, 1.4, 2.4, 3.6)))
    # 3. Слушатели под розовой аркой.
    crowd = [actor(f"Слушатель {k}", "dweller", SET.CHAPEL[0] + x, row, face=-1 if x > 0 else 1, depth=depth, who=who, zoom=zoom, nod=-6)
             for k, (x, row, zoom, who, depth) in enumerate(LISTENERS)]
    shots.append(cut(
        "слушатели", 2.5, choose([(0, 110.5, 46.0, 4.667), (2.5, 110.5, 46.4, 5.333, "ровно")], [(0, 110.5, 46.8, 6.0), (2.5, 110.5, 47.0, 6.4, "ровно")]),
        [burrows(*crowd), *loud("Рупор арки", 0.1, 2.2), do(1.5, pose("Слушатель 1", mood=2), pose("Слушатель 2", mood=2)),
         do(1.7, {"name": "Слушатель 0", "face": -1}), *words(view, "Рупор арки", "За вашими стенами что-то просыпается.", 0.15, 2.4)],
        board=(0.1, 1.2, 2.4)))
    # 4. Аркада уходит в глубину; по ней идут трое в оранжевом.
    near, far = 1.0, 2.4
    walk = []
    for k in range(round(2.25 * FPS) + 1):
        z = far + (near - far) * k / (2.25 * FPS)
        orders = [{"name": name, "at": at(SET.VANISH[0] + lane / z, SET.VANISH[1] + SET.ARCADE_LOW / z), "now": {"zoom": 1.5 / z}}
                  for name, lane in zip(PILGRIMS, (-2.4, 0.3, 2.9))]
        walk.append(do(k / FPS, *orders))
    shots.append(cut(
        "аркада", 2.25, choose([(0, 152, 43.9, 2.4), (2.25, 152, 44.6, 2.9, "ровно")], [(0, 154.4, 43.0, 3.0), (2.25, 154.4, 43.8, 3.3, "ровно")]),
        [burrows(*[pilgrim(name, 152, 48, walk=1, gait=1.7, face=1) for name in PILGRIMS]), *walk, *loud("Рупор аркады", 0.3, 1.8),
         *words(view, "Рупор аркады", "Вы ещё можете увидеться…", 0.3, 2.2)],
        say=[(0.3, "r02", None)], fx=[(0.0, "аркада")], board=(0.1, 1.2, 2.2)))
    # 5. Тим и Кир: этот странник — их друг.
    voice = {"name": "Голос", "kind": "echo", "at": at(152.0, 50.4), "depth": "front", "now": {"grow": 0}}
    pair = [pilgrim("Тим", 150.2, 52.4, mood=2, gy=-1), pilgrim("Кир", 153.8, 52.4, face=-1, mood=2, gy=-1)]
    shots.append(cut(
        "странник", 2.25, choose((152.0, 49.3, 8.0), (152.0, 49.2, 11.0)),
        [burrows(*pair, voice), do(1.45, pose("Тим", mood=6, gy=0)), do(1.6, pose("Кир", mood=6, gy=0)),
         *words(view, "Голос", "…со своим другом-странником.", 0.05, 1.8)],
        board=(0.1, 1.2, 2.2)))
    # 7. (Шестым в фильме идёт воспоминание — дубль memory.) Скитания не вечны.
    deep = 48.4                      # ряд, где они стоят: камера опустилась к их глазам
    voice = {**voice, "at": at(152.0, deep - 1.5)}
    shots.append(cut(
        "не вечны", 2.75, choose([(0, 152.0, 46.0, 7.2), (2.75, 152.0, 46.2, 8.0, "ровно")], [(0, 152.0, 45.4, 11.0), (2.75, 152.0, 45.8, 12.0, "ровно")]),
        [burrows(pilgrim("Тим", 150.0, deep, mood=6), pilgrim("Кир", 154.0, deep, face=-1, mood=6), voice),
         do(1.7, pose("Тим", smile=1)), do(1.9, pose("Кир", smile=1)), do(2.0, slide("Кир", 0.15, hop=3)), do(2.15, slide("Кир", 0.15, hop=0)),
         *words(view, "Голос", "Ваши скитания не вечны.", 0.4, 2.1)],
        say=[(0.4, "r03", None)], board=(0.1, 1.2, 2.6)))
    # 8. Кто-то ещё слушает: в нимбе загорается звезда.
    x, star = SET.LADY_X, BURROW - 5.625
    shots.append(cut(
        "дымок", 5.25, choose([(0, x, 46.6, 4.0), (1.7, x, 46.6, 4.0), (4.9, x, star, 16.0)], [(0, 202.9, 47.0, 5.0), (1.5, 202.9, 47.0, 5.0), (4.9, x, star, 20.0)]),
        [burrows(actor("Дымок", "lady", x, BURROW, zoom=2)), *loud("Рупор сада", 0.35, 1.4),
         *words(view, "Рупор сада", "Слушайте внимательно.", 0.35, 1.75), do(2.0, slide("Дымок", 0.5, star=0.4)),
         do(2.2, pose("Дымок", mood=6)), do(2.7, slide("Дымок", 1.0, star=1)),
         do(3.7, {"name": "Вспышка", "kind": "flash", "at": at(x, star), "depth": "over", "now": {"grow": 0}}, slide("Вспышка", 1.2, grow=1))],
        say=[(0.35, "r04", None)], fx=[(2.0, "звезда"), (3.9, "вспышка")], board=(0.1, 1.4, 2.6, 3.6, 4.2, 4.6, 5.2)))
    return shots


# ------------------------------------------------------------------ ВОСПОМИНАНИЕ: прощание из первой части
def memory_shots(view):
    floor = SET.MEMORY_FLOOR
    friends = [actor("Зелёнчик", "cat", 104.6, floor, face=-1, look=S2.ZEL_LOOK, walk=0),
               actor("Кир", "cat", 109.0, floor, face=-1, look=PILGRIMS["Кир"]), actor("Тим", "cat", 111.8, floor, face=-1, look=PILGRIMS["Тим"])]
    lens = [(0, 105.5, 55.4, 3.333), (5.5, 107.6, 56.6, 4.667, "ровно")] if view == "wide" else [(0, 107.6, 57.4, 6.0), (5.5, 108.3, 57.6, 7.0, "ровно")]
    return [cut(
        "прощание", 5.5, lens,
        [do(0.0, {"light": 0.0}, {"lamp": 0.0}, *friends, {"name": "Пелена", "kind": "veil", "at": [0, 0], "depth": "over", "now": {"lit": 1.9}},
            slide("Пелена", 0.5, lit=1)),
         do(0.35, pose("Кир", arms=1)), do(0.6, {"name": "Зелёнчик", "face": 1}), do(1.3, pose("Кир", arms=0)),
         do(2.65, pose("Зелёнчик", mood=5)), do(3.3, pose("Кир", mood=5)), do(3.5, pose("Тим", mood=5)),
         *talk("Зелёнчик", "z01", 2.65), *words(view, "Зелёнчик", LINES["z01"][2], 2.65, 2.2),
         do(3.85, pose("Зелёнчик", mood=0, arms=5)), do(5.0, slide("Пелена", 0.5, lit=2))],
        say=[(0.35, "k01"), (2.65, "z01", None)], fx=[(0.0, "память"), (5.0, "память")], board=(0.1, 0.7, 1.6, 3.0, 4.4, 5.4))]


# ------------------------------------------------------------------ ДУБЛИ
TAKES = {"under": under_shots, "sea": sea_shots, "tower": tower_shots, "burrows": burrows_shots, "memory": memory_shots}
# Где ждёт сам герой игры, за кадром.
HERO_HOME = {"under": (230, 17), "sea": (16, SET.SEA_TOP), "tower": (16, SET.SPIRAL_ROWS[0] - 4), "burrows": (230, BURROW),
             "memory": (20, 14)}


def build(cam, take, view, shots):
    """Декорация дубля: блоки, свет, фон и всё, что стоит в ней от плана к плану."""
    colors = {f"@cast:{name}": ROLES[key][1] for key, name in SPEAKERS.items()}
    colors.update({f"@cast:{name}": ROLES["r"][1] for name in (*HORNS, "Голос")})
    D3.clear_field(cam)
    for act in SET.setup(take):
        cam.act([act])
    cam.act([{"setup": {"teleport": [[S2.ZEL, *S2.stand(*HERO_HOME[take])]], "clear_inv": True, "say_colors": colors}}])
    setup = D3.scene(take, shots[0]["lens"][0][1:4])
    setup.update(cast(*SET.props(take)))
    cam.act([{"setup": setup}, {"wait": 0.3}])
    D3.warm_up(cam, shots)


def configure(take):
    """Сказать общим приёмам третьей части, что теперь снимаем четвёртую."""
    D3.CAST = "res://tools/video/star4_folk.gd"
    D3.LINES, D3.ROLES, D3.SPEAKERS, D3.FACE_VOICES = LINES, ROLES, SPEAKERS, ()
    D3.STAGES, D3.MASKS, D3.BD = STAGES, {}, BD
    D3.VID, D3.VOICE, D3.RAW, D3.BASE = VID, VOICE, RAW, BASE
    D3.DEEP, D3.TAKES, D3.HERO_HOME, D3.build = SET.DEEP, TAKES, HERO_HOME, build
    D3.WORLD_PACK = SET.write_pack(take)
    for word in CHOIR_WORDS:
        for voice in CHOIR_VOICES:
            D3.DUR[f"choir_{word}_{voice}"] = ENV.duration(VOICE / f"choir_{word}_{voice}.wav")
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--take", choices=list(TAKES), required=True, help="декорация")
    ap.add_argument("--view", choices=list(D3.SIZES), default="wide", help="широкий кадр или вертикаль")
    ap.add_argument("--mode", choices=("board", "movie"), default="board", help="раскадровка или запись")
    ap.add_argument("--shots", default="", help="только эти планы, через запятую; запись заменит их в фильме")
    a = ap.parse_args()
    configure(a.take)
    D3.film(a.take, a.view, a.mode, [name for name in a.shots.split(",") if name])


if __name__ == "__main__":
    main()
