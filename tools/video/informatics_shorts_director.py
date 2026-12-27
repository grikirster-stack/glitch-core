"""Съёмка шортсов «Информатика с котиками Мурры»: 10–15 секунд, одна шутка, петля (вертикаль 1080×1920, 60 к/с).

Площадка — тот же луг у домика, что в шортсах физики (tools/video/physics_shorts_director.py): настоящие
постройки игры (пульт заводного котика, кошка-копилка, лежанка) и блоки игры (камень). Табло и листинги —
те же, что в выпусках серии (tools/video/film_fx.gd: Board, CodeListing), а котики Тим и Кир, рыбки, горка
рыбок, плитка и кувшинчик молока — tools/video/informatics_shorts_folk.gd. Каждый ролик — отдельный запуск
игры, их можно снимать одновременно (тогда заранее положи override.cfg — см. docs/video_informatics_shorts.md):

    python3 tools/video/informatics_shorts_director.py --short ten                 # раскадровка
    python3 tools/video/informatics_shorts_director.py --short ten --mode movie    # запись
"""
import argparse
import json
import math
from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star2_director as S2  # noqa: E402
import star3_director as D3  # noqa: E402
from informatics_shorts_lines import LINES  # noqa: E402
from star3_director import FPS, at, cut, do, fly, frames_of  # noqa: E402

ROOT = D3.ROOT
VID = ROOT / "videos" / "informatics-shorts"
RAW, VOICE = VID / "raw", VID / "voice"
WORK = ROOT / ".work" / "informatics-shorts"
VIEW = "tall"

D3.CAST = "res://tools/video/informatics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = VID, RAW, VOICE

TIM, KIR = "Тим", "Кир"
LOOK = {TIM: 73, KIR: 67}                    # окрас: те же котики, что в выпусках серии
FLOOR = 42                                   # ряд травы на площадке у домика
GROUND = FLOOR * 16                          # px мира: здесь ступни
ROW, ZOOM = 39.95, 7.0                       # камера: земля чуть ниже середины кадра, внизу место подписям
STRIDE = 2.625                               # клеток в секунду при gait 1.9: так котик не скользит
RUN_UP = 0.5                                 # разбег плана, где табло есть с первого кадра: успевает проявиться
HOME_X = 326                                 # где ждёт игровой Зелёнчик — далеко за кадром
T = S2.T
DROPS, HEARTS, DUST, SPARKS, NOTES, SNORE, PEBBLES, BUBBLES, SWEAT, BANG, WHAT, STEAM, BLOW = range(13)
FISHDIVE, PURR = 13, 14                      # россыпи informatics_shorts_folk.gd: рыбки в копилку, мурчание
LIT = "#3FA35B"                              # горящий разряд — тем же зелёным, что на табло выпусков
CHEER = {"arms": 7, "hx": 9, "hy": -26, "kx": -8, "ky": -26}     # обе лапки вверх, в стороны: «ура!»


# ------------------------------------------------------------------ ПРИКАЗЫ
def spot(p):
    """Точка в px мира."""
    return [round(float(p[0]), 2), round(float(p[1]), 2)]


def col(x):
    """Столбец (дробный) → px мира."""
    return round(x * 16, 2)


def stage(*orders):
    """Чистая сцена с первого кадра разбега."""
    return do(-9.0, {"sweep": True, "keep": []}, *orders)


def kitty(name, x, face=1, row=FLOOR, depth="front", **state):
    return {"name": name, "kind": "cat", "depth": depth, "at": at(x, row), "face": face,
            "now": {"look": LOOK[name], **state}}


def look_of(coat, head, acc, pack):
    """Вид котика (Profile.Look): окрас, голова, одёжка, рюкзачок — по четыре бита."""
    return coat | head << 4 | acc << 8 | pack << 12


def thing(name, kind, where, face=1, depth="front", **state):
    return {"name": name, "kind": kind, "depth": depth, "at": spot(where), "face": face, "now": state}


def now(name, **state):
    return {"name": name, "now": state}


def to(name, sec, **goal):
    return {"name": name, "to": goal, "sec": sec}


def place(name, where, **state):
    order = {"name": name, "at": spot(where)}
    if state:
        order["now"] = state
    return order


def glide(name, where, sec, even=False):
    return {"name": name, "move": spot(where), "sec": sec, "even": even}


def turn(name, face):
    return {"name": name, "face": face}


def spray(name, what, where, face=1, **state):
    """Россыпь (пыль, сердечки, нотки, «z», пот, рыбки в копилку, мурчание…) в точке px мира."""
    return {"name": name, "kind": "burst", "depth": "front", "at": spot(where), "face": face, "now": {"what": what, **state}}


def gone(name):
    return {"name": name, "remove": True}


def hop(name, t, high, sec=0.24):
    """Подскок на месте: вверх и вниз."""
    return [do(t, to(name, sec * 0.45, hop=high)), do(t + sec * 0.5, to(name, sec * 0.5, hop=0))]


def cheer(name, item, where, t, high, sec=0.24):
    """Подскок с ношей: котик и то, что он держит над головой (в точке where), — вместе."""
    return [*hop(name, t, high, sec), do(t, glide(item, (where[0], where[1] - high), sec * 0.45)),
            do(t + sec * 0.5, glide(item, where, sec * 0.5))]


def smooth(k):
    k = min(1.0, max(0.0, k))
    return k * k * (3 - 2 * k)


def walk(name, x0, x1, t0, face=None):
    """Пешком из столбца x0 в x1 с секунды t0: (приказы, когда пришёл)."""
    sec = abs(x1 - x0) / STRIDE
    way = face if face is not None else (1 if x1 >= x0 else -1)
    steps = [do(t0, turn(name, way), now(name, walk=1, gait=1.9), glide(name, at(x1, FLOOR), sec, even=True)),
             do(t0 + sec, now(name, walk=0, gait=0))]
    return steps, t0 + sec


def step(name, x1, t0, sec=0.25):
    """Один шажок к столбцу x1."""
    return [do(t0, now(name, walk=1, gait=1.9), glide(name, at(x1, FLOOR), sec)), do(t0 + sec, now(name, walk=0, gait=0))]


def lens(x):
    return (x, ROW, ZOOM)


class Panels:
    """Табло, листинги и свойства построек плана. Харнесс берёт в кадре один список каждого вида (merge
    кладёт новый поверх прежнего), поэтому записи одного кадра собираются здесь в один приказ."""

    def __init__(self):
        self.table = {}

    def put(self, t, key, entry):
        self.table.setdefault(frames_of(t), {}).setdefault(key, []).append(entry)

    def board(self, t, name, **entry):
        self.put(t, "board", {"id": name, **entry})

    def code(self, t, name, **entry):
        self.put(t, "code", {"id": name, **entry})

    def machine(self, t, cell, **props):
        self.put(t, "machine_set", [cell[0], cell[1], props])

    def steps(self):
        return [(frame / FPS, setup) for frame, setup in sorted(self.table.items())]


# ------------------------------------------------------------------ 1. «ДЕСЯТЬ РЫБОК» (I02)
def ten_shots():
    """Кир просит десять рыбок — Тим даёт «десять по-двоичному»: две. Кир просит миллион — Тим сыплет
    двоичный миллион: шестьдесят четыре рыбки, горкой прямо на Кира. Кир выныривает на вершине: «Всё
    равно больше десяти!» (петля к первой реплике)."""
    cam, kir_x, tim_x = 366.0, 364.15, 367.6
    one, two, pile = "Рыбка1", "Рыбка2", "Горка"
    give = [(col(tim_x) - 13, 655), (col(tim_x) - 13, 661)]      # две рыбки в лапке у Тима
    take = [(col(kir_x) + 12, 655), (col(kir_x) + 12, 661)]      # и в лапках у Кира
    panels = Panels()
    panels.board(3.34, "bits", at=[cam - 1.0, 35.4], cell=[16, 14], font=10, head=["2", "1"], cells=[["1", "0"]],
                 title="десять по-двоичному", ink=[[0, 0, LIT]])
    panels.board(4.1, "n", at=[cam - 13 / 16, 37.4], cell=[26, 14], font=10, head=["рыбок"], cells=[[2]])
    panels.board(7.9, "bits", remove=True)
    panels.board(8.05, "bits2", at=[cam - 3.5, 35.4], cell=[16, 14], font=10, head=[64, 32, 16, 8, 4, 2, 1],
                 cells=[[1, 0, 0, 0, 0, 0, 0]], title="миллион по-двоичному", ink=[[0, 0, LIT]])
    panels.board(10.85, "n", cells=[[64]])
    steps = [
        stage(kitty(KIR, kir_x, 1, mood=6, arms=6, hx=11, hy=-12),
              kitty(TIM, tim_x, -1, arms=6, hx=13, hy=-14),
              thing(one, "fish", give[0], face=-1), thing(two, "fish", give[1], face=-1)),
        # «Тим, дай десять рыбок!»
        *hop(KIR, 0.9, 2), *hop(KIR, 1.25, 2),
        do(1.6, now(TIM, mood=3)),
        # «Держи: десять по-двоичному.» — две рыбки из лапки в лапки.
        do(2.3, to(TIM, 0.2, hx=18)),
        do(2.4, glide(one, (take[0][0] + 4, take[0][1]), 0.25), glide(two, (take[1][0] + 4, take[1][1]), 0.25)),
        do(2.45, now(KIR, arms=7, hx=16, hy=-17, kx=16, ky=-11, mood=1)),
        do(2.65, glide(one, take[0], 0.2), glide(two, take[1], 0.2), to(KIR, 0.2, hx=12, kx=12), to(TIM, 0.2, hx=13)),
        do(2.9, now(TIM, arms=0, mood=0)),
        do(3.3, now(TIM, arms=6, hx=7, hy=-25)),           # «десять» — лапкой на табло
        do(5.0, now(TIM, arms=0)),
        # «Тут же две! Тогда дай миллион!»
        do(5.38, now(KIR, mood=2, gx=0, gy=1)),
        do(6.34, now(KIR, mood=6)), *hop(KIR, 6.34, 3), *hop(KIR, 6.7, 2),
        # «Двоичный миллион? Лови!» — двоичный миллион горкой.
        do(7.6, now(TIM, mood=3)),
        do(8.05, now(TIM, arms=6, hx=7, hy=-25)),
        do(8.9, now(TIM, arms=0)),
        do(9.06, now(TIM, **CHEER, mood=1)),
        do(9.15, thing(pile, "fishpile", (col(kir_x), GROUND), count=64, gap=0.026, drop=150, fall=0.45)),
        do(9.2, now(KIR, mood=2, gx=0, gy=-1)),
        do(9.8, now(TIM, arms=0, mood=0)),
        # «…Шестьдесят четыре.»
        do(10.05, now(TIM, mood=3)),
        # «Всё равно больше десяти!» — Кир выныривает на вершине горки.
        do(11.6, gone(KIR), gone(one), gone(two)),
        do(11.75, kitty(KIR, kir_x, 1, row=40.25, mood=6, **CHEER),
           spray("пыль", DUST, (col(kir_x), 645), count=8, life=0.5, wide=14, high=8)),
        *hop(KIR, 11.75, 4, 0.3), *hop(KIR, 12.35, 3), *hop(KIR, 12.95, 3), *hop(KIR, 13.55, 2),
    ]
    say = [(0.10, "ten_k1", KIR), (2.25, "ten_t1", TIM), (5.35, "ten_k2", KIR), (7.55, "ten_t2", TIM),
           (10.05, "ten_t3", TIM), (12.0, "ten_k4", KIR)]
    return [cut("ten", 14.6, lens(cam), steps + panels.steps(), say,
                board=(0.1, 1.0, 2.5, 2.8, 3.6, 4.5, 5.6, 6.5, 8.3, 9.1, 9.5, 10.0, 10.9, 11.5, 11.9, 12.5, 14.5))]


# ------------------------------------------------------------------ 2. «ВОСЬМОЙ ГОСТЬ» (I07)
# Гости: окрас, голова, одёжка (шарфик, бантик, без одёжки, гогглы, грибная шляпка), рюкзачок (рюкзачок,
# сумка, плащ, ничего).
GUESTS = [(0, 4, 1, 3), (6, 6, 4, 3), (11, 4, 3, 1), (2, 7, 0, 3), (13, 4, 2, 3), (7, 6, 1, 1), (14, 4, 4, 3)]


def guest_shots():
    """Тим считает гостей: каждый наступает на плитку, счётчик из трёх ячеек прибавляет единицу. Кир —
    восьмой, а на счётчике ноль! Три ячейки считают только до семи. Кир спрыгивает с плитки и встаёт снова:
    «Зато я первый!»"""
    cam, plate_x, tim_x = 365.2, 364.5, 368.5
    plate = "Плитка"
    near = 0.35 / STRIDE                     # сколько секунд проходящий гость стоит на плитке
    panels = Panels()

    def count(t, n):
        bits = [(n >> k) & 1 for k in (2, 1, 0)]
        panels.board(t, "b", cells=[bits], ink=[[0, c, LIT] for c, v in enumerate(bits) if v])
        panels.board(t, "n", cells=[[n]])

    panels.board(-RUN_UP, "b", at=[362.5, 36.75], cell=[16, 12], font=9, title="счётчик", head=["4", "2", "1"],
                 cells=[[0, 0, 0]])
    panels.board(-RUN_UP, "n", at=[366.25, 36.75], cell=[26, 12], font=9, head=["гостей"], cells=[[0]])
    steps = [stage(thing(plate, "plate", (col(plate_x), GROUND), depth="back", on=0),
                   kitty(TIM, tim_x, -1, depth="back", mood=1))]
    for i, (coat, head, acc, pack) in enumerate(GUESTS):
        name = f"Гость{i + 1}"
        on = 0.9 + 0.48 * i                  # когда гость на плитке
        t0 = max(-0.2, on - (plate_x - 359.6) / STRIDE)
        x0 = plate_x + STRIDE * (t0 - on)
        steps.append(do(t0, {"name": name, "kind": "cat", "depth": "front", "at": at(x0, FLOOR), "face": 1,
                             "now": {"look": look_of(coat, head, acc, pack)}}))
        walking, t1 = walk(name, x0, 371.0, t0)
        steps += walking + [do(t1, gone(name)), do(on - near, now(plate, on=1)), do(on + near, now(plate, on=0))]
        count(on - near, i + 1)
    # Кир — восьмой: встаёт на плитку, и счётчик — в ноль.
    t0 = 4.38 - (plate_x - 359.6) / STRIDE
    walking, arrive = walk(KIR, 359.6, plate_x, t0)
    steps += [do(t0, kitty(KIR, 359.6, 1))] + walking + [do(arrive - near, now(plate, on=1))]
    count(arrive - near, 0)
    steps += [
        # «Считаю гостей. Заходите!»
        do(1.2, now(TIM, arms=6, hx=10, hy=-11)),
        do(2.4, now(TIM, arms=0)),
        # «Я восьмой! А тут ноль?!»
        do(4.75, now(KIR, mood=6, arms=6, hx=9, hy=-18)),
        do(6.0, now(KIR, mood=2, gx=0, gy=-1, arms=6, hx=3, hy=-27)),
        do(5.0, now(TIM, mood=0)),
        # «Три ячейки — счёт до семи. Восьмой — и снова ноль.»
        do(7.05, now(KIR, arms=0, mood=0), now(TIM, arms=6, hx=8, hy=-25)),
        do(9.0, now(KIR, mood=5)),
        do(10.2, now(TIM, arms=0)),
        # Кир спрыгивает с плитки и встаёт обратно: «Зато я первый!»
        do(10.45, glide(KIR, at(365.45, FLOOR), 0.3), to(KIR, 0.14, hop=5), now(KIR, mood=3)),
        do(10.6, to(KIR, 0.15, hop=0)),
        do(10.5, now(plate, on=0)),
        do(10.85, glide(KIR, at(plate_x, FLOOR), 0.3), to(KIR, 0.14, hop=5)),
        do(11.0, to(KIR, 0.15, hop=0)),
        do(11.1, now(plate, on=1)),
        do(11.25, now(KIR, mood=6, **CHEER)), *hop(KIR, 11.4, 3), *hop(KIR, 11.9, 2),
        do(11.5, now(TIM, mood=3)),
    ]
    count(11.1, 1)
    say = [(0.10, "guest_t1", TIM), (4.75, "guest_k1", KIR), (7.0, "guest_t2", TIM), (11.25, "guest_k2", KIR)]
    return [cut("guest", 12.9, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.95, 1.4, 2.4, 3.8, 4.3, 4.8, 6.1, 7.2, 8.1, 9.2, 10.3, 10.6, 11.15, 11.5, 12.8))]


# ------------------------------------------------------------------ 3. «НУ ПОЖАЛУЙСТА!» (I18)
def robot_shots():
    """Кир упрашивает заводного котика принести рыбку из-за стены. Тот слов не понимает, только ленту: шаг,
    шаг — «Не могу: стена». Кнопки «прыгни» на пульте нет. Кир вздыхает и сам, как по ленте: «Шаг, шаг…
    прыг!» — через стену к рыбке.

    Над сценой — листинг: что досталось котику. Незнакомые слова подчёркнуты красным, по ленте полоса идёт
    вместе с ним, а в конце та же лента — уже программа Кира, и команда «прыг!» в ней есть."""
    cam, tim_x, kir_x = 365.3, 361.25, 364.05
    pult = (362, 41)                         # пульт; заводной котик — в соседней клетке справа
    fish, fish_x = "Рыбка", 369.45
    trophy = (col(368.8) + 9, 642)           # рыбка над головой
    panels = Panels()
    panels.machine(4.0, pult, tape=[1, 1, 1, 1])       # четыре шага, а до стены — три
    panels.machine(4.3, pult, run=True)
    panels.machine(7.36, pult, run=False)              # пузырь «Не могу: стена» прочитан — убираем
    for k, (words, said, refused) in enumerate([("принеси рыбку", -RUN_UP, 1.33), ("ну пожалуйста", 1.45, 2.28)]):
        panels.code(said, f"слова{k}", at=[361.75, 34.3 + 1.45 * k], cols=13, scale=1.6, lines=[words],
                    title="" if k else "заводной котик")
        panels.code(refused, f"слова{k}", error=1)
        panels.code(3.7, f"слова{k}", remove=True)
    panels.code(3.75, "лента", at=[362.72, 33.9], title="лента", lines=["шаг"] * 4, show=0, cols=8, nums=True, scale=1.4)
    for k in range(4):
        panels.code(3.96 + 0.075 * k, "лента", show=k + 1)
    for k, t in enumerate((4.5, 5.0, 5.5, 5.97)):
        panels.code(t, "лента", line=k + 1, error=4 if k == 3 else 0)
    panels.code(6.75, "лента", set=[[4, "прыгни"]])     # и такой команды у котика нет
    panels.code(10.3, "лента", title="программа Кира", lines=["шаг", "шаг", "прыг!", "цап!"], show=0, line=0, error=0)
    for k, t in enumerate((11.0, 11.82, 12.62, 13.42)):
        panels.code(t, "лента", show=k + 1, line=k + 1)
    steps = [
        stage(thing(fish, "fish", (col(fish_x), 668), face=-1),
              kitty(TIM, tim_x, 1),
              kitty(KIR, kir_x, -1, depth="back", mood=6, arms=7, hx=9, hy=-13, kx=8, ky=-12)),
        # «Котик, принеси рыбку! Ну пожалуйста!»
        *hop(KIR, 1.45, 2), *hop(KIR, 1.8, 2),
        *[do(t, spray("?", WHAT, (col(x), 648), count=1, life=0.9, high=8, size=2, spread=0))
          for t, x in ((1.33, 362.6), (2.28, 362.6), (7.38, 365.6))],      # не понял: два слова и «прыгни»
        do(2.3, now(KIR, arms=0, mood=0)),
        # «Он слов не понимает. Только ленту.» — Тим жмёт на пульт.
        do(2.6, now(TIM, mood=3)),
        do(3.9, now(TIM, arms=6, hx=12, hy=-9)),
        do(4.5, now(TIM, arms=0)),
        do(4.5, turn(KIR, 1)),
        do(5.95, now(KIR, mood=2, gx=1, gy=0)),       # «Не могу: стена» — пузырь самой игры
        # «А ты перепрыгни!»
        do(6.15, now(KIR, mood=6, arms=6, hx=11, hy=-17)),
        do(7.3, now(KIR, arms=0, mood=0)),
        # «Кнопки «прыгни» на пульте нет.»
        do(7.55, now(TIM, mood=5, arms=6, hx=12, hy=-9)),
        do(9.2, now(TIM, arms=0)),
        # «Ладно. Шаг, шаг… прыг!» — шажок, шажок — и через котика и стену к рыбке.
        do(10.13, now(KIR, mood=3)),
        do(10.95, now(KIR, mood=6)),
        *step(KIR, 364.75, 11.0), *step(KIR, 365.45, 11.82),
        do(12.6, gone(KIR), kitty(KIR, 365.45, 1, mood=6, air=1)),    # перед заводным котиком и стеной
        *fly(KIR, [(365.45, FLOOR), (366.3, 38.6), (368.8, 38.6), (368.8, FLOOR)], 12.62, 0.6),
        do(13.22, now(KIR, air=0)),
        do(12.9, now(TIM, mood=2, gx=1, gy=-1)),
        do(13.3, now(KIR, arms=6, hx=10, hy=-4)),
        do(13.5, now(KIR, arms=7, hx=9, hy=-26, kx=6, ky=-27, mood=1), glide(fish, trophy, 0.2)),
        *cheer(KIR, fish, trophy, 13.8, 3),
    ]
    say = [(0.10, "robot_k1", KIR), (2.45, "robot_t1", TIM), (6.15, "robot_k2", KIR), (7.55, "robot_t2", TIM),
           (10.1, "robot_k3", KIR)]
    return [cut("robot", 14.4, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.0, 0.6, 1.4, 1.8, 2.45, 3.9, 4.3, 4.6, 5.45, 6.1, 6.6, 6.9, 7.6, 8.5, 10.5, 11.1, 12.2, 12.75,
                       12.95, 13.1, 13.6, 14.3))]


# ------------------------------------------------------------------ 4. «ГЛАДЬ, ПОКА МУРЛЫЧУ» (I33)
def purr_rate(t):
    """Поглаживаний в секунду: спокойно, всё чаще (сутки летят), утром — снова спокойно."""
    if t < 3.6:
        return 1.6
    if t < 4.6:
        return 1.6 + 0.9 * (t - 3.6)
    if t < 12.4:
        return 2.5
    if t < 12.6:
        return 2.5 - 5.0 * (t - 12.4)
    return 1.5


DAWN = (11.5, 12.8)                          # рассвет в «Гладь, пока мурлычу»: с какой секунды и по какую


def purr_time(t):
    """Время суток на секунде t: день и вечер пролетают, ночь тянется, рассвет — за секунду с небольшим.
    На рассвете ровно прибывает свет, а не время: Game.daylight() растёт до 0.55 к 0.04 суток и до 1 — к 0.30."""
    if t < 3.6:
        return 0.30
    if t < 8.4:
        return 0.30 + 0.56 * smooth((t - 3.6) / 4.8)
    if t < DAWN[0]:
        return 0.86 + 0.14 * (t - 8.4) / (DAWN[0] - 8.4)
    light = min(1.0, (t - DAWN[0]) / (DAWN[1] - DAWN[0]))
    return 1.0 + (0.04 * light / 0.55 if light < 0.55 else 0.04 + 0.26 * (light - 0.55) / 0.45)


def purr_shots():
    """Кир: «Гладь меня, пока я мурлычу!» Тим гладит — цикл «пока» идёт по кругу, сутки пролетают, счётчик
    тысячи. «Это же бесконечный цикл!» — «Мур-р-р… Не останавливайся.» (петля: утро — снова гладит)"""
    cam, kir_x, tim_x = 365.65, 365.0, 366.35
    sec, start = 14.9, 2.6
    panels = Panels()
    panels.code(-RUN_UP, "loop", at=[361.67, 33.9], lang="kumir", lines=["нц пока Кир мурлычет", "  погладить Кира", "кц"],
                scale=1.2)
    panels.board(-RUN_UP, "n", at=[364.59, 37.6], cell=[34, 12], font=9, head=["погладил"], cells=[[0]])
    # Поглаживания: фаза по кадрам; на каждое — полоса по строкам листинга и +1 (ночью — с ускорением).
    strokes, phase = [], 0.0
    pet = []
    for k in range(frames_of(sec - start) + 1):
        t = start + k / FPS
        if int(phase) >= len(strokes):
            strokes.append(t)
        swing = math.sin(2 * math.pi * phase)
        pet.append(do(t, now(TIM, hx=round(20 + 3 * swing, 2), hy=round(-25 + 0.8 * swing, 2))))
        phase += purr_rate(t) / FPS
    fast = [t for t in strokes if 3.6 <= t < 12.6]
    value = 0
    for t in strokes:
        if t < 3.6:
            value += 1
        elif t < 12.6:
            value = max(value + 1, round(3 * (40000 / 3) ** ((fast.index(t) + 1) / len(fast))))
        else:
            value += 1
        rate = 1 / purr_rate(t)
        panels.code(t, "loop", line=1)
        panels.code(t + rate * 0.3, "loop", line=2)
        panels.board(t + rate * 0.3, "n", cells=[[value]], quick=rate < 0.8)
        panels.code(t + rate * 0.6, "loop", line=3)
    lapse = [(t, {"time": round(purr_time(t) % 1.0, 5), "freeze": True})
             for t in (k / FPS for k in range(frames_of(3.5), frames_of(DAWN[1]) + 1))]
    steps = [
        stage(kitty(KIR, kir_x, 1, sit=1, mood=6), kitty(TIM, tim_x, -1)),
        # «Тим, гладь меня, пока я мурлычу!» — «Легко!»
        do(2.35, now(TIM, mood=1)),
        do(start, now(TIM, arms=6, hx=20, hy=-25)),
        do(2.75, now(KIR, mood=4, smile=1)),
        *[do(t, spray(f"мур{k % 2}", PURR, (col(kir_x) + 1, 648), count=3, life=0.9, wide=10))
          for k, t in enumerate([2.9 + 0.75 * j for j in range(16)])],
        *[do(t, spray(f"сердце{k % 2}", HEARTS, (col(kir_x) + 2, 642), count=2, life=1.1, wide=6, high=14, size=0.8))
          for k, t in enumerate([3.4, 5.6, 9.4, 13.4])],
        # Сутки летят: Тим устал, пот.
        do(3.6, now(TIM, mood=0)),
        do(6.8, now(TIM, mood=5)),
        *[do(t, spray(f"пот{k % 2}", SWEAT, (col(tim_x), 645), count=4, life=0.8, wide=7, high=9))
          for k, t in enumerate([6.4, 7.9, 9.6, 11.1])],
        # «Кир… Это же бесконечный цикл!» — утро: «Мур-р-р… Не останавливайся.»
        do(12.6, now(TIM, mood=3)),
        *pet,
    ]
    say = [(0.10, "purr_k1", KIR), (2.35, "purr_t1", TIM), (8.8, "purr_t2", TIM), (12.6, "purr_k2", KIR)]
    return [cut("purr", sec, lens(cam), steps + lapse + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.5, 2.5, 3.0, 3.5, 4.5, 5.5, 6.5, 7.5, 8.4, 9.5, 10.5, 11.5, 12.0, 12.3, 12.7, 13.5, 14.8))]


# ------------------------------------------------------------------ 5. «ИКС ПЛЮС СТО» (I27)
def plus_shots():
    """Кир: «Икс равно икс плюс один? Так не бывает!» Тим: это не «равно», а «положи» — рыбка в копилку,
    было пять — стало шесть. Кир правит строку на «плюс сто» — копилка полна. Тим пишет «x := 0;» — пуф!
    «Где мои рыбки?!» — «Икс помнит только последнее.»"""
    cam, kir_x, tim_x = 365.5, 363.55, 367.45
    pail = (365, 41)
    slot = (col(pail[0]) + 8, 661)           # прорезь копилки
    panels = Panels()
    panels.code(-RUN_UP, "x", at=[361.51, 34.2], lang="pascal", lines=["x := x + 1;"], cols=13, scale=1.8)
    panels.board(-RUN_UP, "x", at=[364.56, 37.3], cell=[30, 16], font=14, head=["x"], cells=[[5]])
    panels.code(4.02, "x", line=1)                     # «положи»
    panels.board(5.9, "x", cells=[[6]])                # «стало шесть»
    panels.machine(5.92, pail, fish=6)
    panels.code(8.02, "x", set=[[1, "x := x + 100;"]])  # «сто»
    panels.code(8.3, "x", line=0)
    panels.code(8.45, "x", line=1)
    dive, life = 8.45, 1.4
    for j in range(3, 25, 3):                          # рыбки ныряют: икс — от 6 до 106, копилка полна
        t = dive + (j - 1) / 24 * 0.65 * life + 0.35 * life
        panels.board(t, "x", cells=[[6 + round(100 * j / 24)]], quick=j < 24)
        panels.machine(t, pail, fish=min(30, 6 + j))
    panels.code(10.0, "x", set=[[1, "x := 0;"]])
    panels.code(10.05, "x", line=0)
    panels.code(10.2, "x", line=1)
    panels.board(10.3, "x", cells=[[0]])
    panels.machine(10.3, pail, fish=0)
    steps = [
        stage(kitty(KIR, kir_x, 1, mood=2, gx=0, gy=-1), kitty(TIM, tim_x, -1)),
        # «Икс равно икс плюс один? Так не бывает!»
        do(0.3, now(KIR, arms=6, hx=8, hy=-27)),
        do(1.9, now(KIR, arms=0, mood=5)),
        # «Это не «равно», а «положи». Было пять — стало шесть.»
        do(3.1, now(TIM, mood=1)),
        do(3.9, now(TIM, arms=6, hx=5, hy=-28)),
        do(5.1, now(TIM, arms=6, hx=12, hy=-22)),          # «было пять» — на табло
        do(5.62, spray("рыбка", FISHDIVE, slot, count=1, life=0.8, wide=6, high=40, size=0.9)),
        do(5.95, now(KIR, mood=2, gx=1, gy=1)),
        do(6.4, now(TIM, arms=0, mood=0)),
        # «А если плюс сто?!» — Кир правит строку.
        do(6.8, now(KIR, mood=6)),
        do(7.5, now(KIR, arms=6, hx=9, hy=-27)),
        do(8.4, now(KIR, arms=0)),
        do(dive, spray("рыбки", FISHDIVE, slot, count=24, life=life, wide=40, high=80, size=0.9)),
        do(8.9, now(TIM, mood=2, gx=-1, gy=1)),
        *hop(KIR, 9.0, 3), *hop(KIR, 9.35, 3), *hop(KIR, 9.7, 2),
        # Тим: «x := 0;» — пуф.
        do(9.9, now(TIM, mood=3, arms=6, hx=5, hy=-28)),
        do(10.3, spray("пуф", DUST, (slot[0], 664), count=12, life=0.7, wide=16, high=14, size=1.4), now(TIM, arms=0)),
        # «Где мои рыбки?!» — «Икс помнит только последнее.»
        do(10.75, now(KIR, mood=2, gx=1, gy=1, gape=1, arms=7, hx=8, hy=-23, kx=-7, ky=-23)),
        do(11.95, now(KIR, gape=0, arms=0)),
        do(12.15, now(KIR, mood=5), now(TIM, arms=6, hx=12, hy=-22)),
        do(13.4, now(TIM, arms=0)),
    ]
    say = [(0.10, "plus_k1", KIR), (3.1, "plus_t1", TIM), (6.8, "plus_k2", KIR), (10.75, "plus_k3", KIR),
           (12.15, "plus_t2", TIM)]
    return [cut("plus", 14.85, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.5, 3.2, 4.1, 5.5, 5.75, 5.95, 6.9, 8.1, 8.5, 9.0, 9.5, 9.9, 10.15, 10.35, 10.8, 11.5,
                       12.3, 13.5, 14.8))]


# ------------------------------------------------------------------ 6. «ЕСЛИ ТИМ СПИТ» (I31)
def sleep_shots():
    """Кир: «Если Тим спит — беру молоко…» Тим открывает глаз — работает «иначе»: Кир мурлычет. Закрыл —
    лапка к молоку, открыл — «Мур-р!». «Тогда… Баю-бай, Тим!» — Тим засыпает по-настоящему, и условие
    выполнено."""
    cam, tim_x, kir_x = 367.25, 366.5, 368.75
    jug, trophy = "Молоко", (col(kir_x) - 8, 647)       # молоко и где оно над головой
    reach = {"arms": 6, "hx": 16, "hy": -8, "sit": 0, "smile": 0}
    rest = {"arms": 0, "sit": 1, "smile": 1}
    panels = Panels()
    panels.code(-RUN_UP, "if", at=[363.27, 33.7], lang="kumir", scale=1.4,
                lines=["если Тим спит", "  то взять молоко", "  иначе мурлыкать", "все"])

    def bar(t, line):
        panels.code(t, "if", line=line)

    def purr(t):
        return do(t, spray(f"мур{round(t * 100)}", PURR, (col(kir_x) - 1, 650), count=3, life=0.9, wide=10))

    for t, line in [(0.4, 1), (1.3, 2), (2.2, 3), (3.35, 2), (3.9, 3), (4.35, 2), (4.7, 3), (10.75, 1), (11.15, 2)]:
        bar(t, line)
    steps = [
        stage(thing(jug, "jug", (col(367.75), GROUND)),
              kitty(TIM, tim_x, 1, sit=1, mood=4),
              kitty(KIR, kir_x, -1)),
        # «Если Тим спит — беру молоко…»
        do(1.6, now(KIR, **reach)),
        # Тим открыл глаз — «иначе»: «Мур-р!»
        do(2.15, now(TIM, mood=3)),
        do(2.25, now(KIR, **rest)), purr(2.55),
        do(3.3, now(TIM, mood=4)), do(3.55, now(KIR, **reach)),
        do(3.85, now(TIM, mood=3)), do(3.9, now(KIR, **rest)), purr(3.95),
        do(4.3, now(TIM, mood=4)), do(4.4, now(KIR, **reach)),
        do(4.65, now(TIM, mood=3)), do(4.7, now(KIR, **rest)), purr(4.75),
        # «Пока я не сплю — работает «иначе».»
        do(6.42, now(TIM, arms=6, hx=11, hy=-19)),
        do(7.7, now(TIM, arms=0)),
        # «Тогда… Баю-бай, Тим!» — колыбельная.
        do(8.03, now(KIR, mood=6, sit=0, smile=0)),
        do(9.3, now(KIR, mood=1)),
        *[do(t, spray(f"ноты{k % 2}", NOTES, (col(kir_x) - 2, 640), count=2, life=1.2, wide=8, high=16, size=1))
          for k, t in enumerate([9.4, 10.0, 10.6])],
        *[do(9.3 + 0.3 * j, to(KIR, 0.28, tilt=6 if j % 2 == 0 else -6)) for j in range(6)],
        do(11.1, to(KIR, 0.15, tilt=0)),
        do(9.6, now(TIM, mood=3)),
        do(10.7, now(TIM, mood=4)),
        *[do(t, spray(f"храп{k % 2}", SNORE, (col(tim_x) + 4, 646), count=3, life=2.2, wide=10, high=28, size=1,
                      spread=0.6)) for k, t in enumerate([11.0, 13.1])],
        # Лапка к молоку — и молоко над головой: «Условие выполнено!»
        do(11.2, now(KIR, arms=6, hx=16, hy=-8, mood=6)),
        do(11.45, now(KIR, arms=7, hx=10, hy=-25, kx=6, ky=-26), glide(jug, trophy, 0.25)),
        do(11.55, now(KIR, mood=1)), *cheer(KIR, jug, trophy, 12.1, 2), *cheer(KIR, jug, trophy, 12.6, 2),
    ]
    say = [(0.10, "sleep_k1", KIR), (2.5, "sleep_k2", KIR), (5.3, "sleep_t1", TIM), (8.0, "sleep_k3", KIR),
           (11.55, "sleep_k4", KIR)]
    return [cut("sleep", 13.6, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.5, 1.4, 1.8, 2.3, 2.7, 3.45, 3.65, 3.95, 4.5, 4.8, 5.6, 6.6, 8.2, 9.5, 10.2, 10.8, 11.3,
                       11.6, 12.3, 13.5))]


# ------------------------------------------------------------------ ПЛОЩАДКА
STONE = T["STONE"]
LABS = {
    # день, как у опытов серии на лугу; в «Гладь, пока мурлычу» сутки пролетают — ночью котиков подсвечиваем
    "ten": {"time": 0.30, "light": 0.0},
    "guest": {"time": 0.30, "light": 0.0},
    "robot": {"time": 0.30, "light": 0.0, "set": [[367, 40, STONE], [367, 41, STONE]],
              "build": [[362, 41, "Clockwork", 0]]},
    "purr": {"time": 0.30, "light": 0.9},
    "plus": {"time": 0.30, "light": 0.0, "build": [[365, 41, "Pail", 0]], "machine": [[365, 41, {"fish": 5}]]},
    "sleep": {"time": 0.30, "light": 0.0, "build": [[366, 41, "CatBed", 0]]},
}


def build(cam, code, shots):
    """Площадка у домика: мирно, без тумана и жителей, блоки и постройки ролика, свет и камера."""
    lab = LABS[code]
    cam.act([{"setup": {"time": lab["time"], "freeze": True, "rested": True, "fog": False, "peace": True,
                        "clear_inv": True, "quiet_card": True, "decor": False, "reveal": [0, 0, 640, 110]}},
             {"hud": False}])
    cam.act([{"setup": {"teleport": [[S2.ZEL, HOME_X * 16 + 8, GROUND - 11.5]]}}, {"wait": 0.5}])
    npcs = cam.status().get("npcs") or []
    near = [n["idx"] for n in npcs if abs(n["cell"][0] - 365) < 45]
    if near:
        cam.act([{"setup": {"npc_hide": near}}])
    if lab.get("set"):
        cam.act([{"setup": {"set": lab["set"]}}])
    if lab.get("build"):
        cam.act([{"setup": {"build": lab["build"]}}, {"wait": 0.3}])
    if lab.get("machine"):
        cam.act([{"setup": {"machine_set": lab["machine"]}}, {"wait": 0.2}])
    first = shots[0]["lens"][0]
    cam.act([{"setup": D3.cast({"light": lab["light"]}, {"lens": {"at": at(first[1], first[2]), "zoom": first[3]}})},
             {"wait": 0.3}])
    D3.warm_up(cam, shots)


# ------------------------------------------------------------------ ЗАПУСК
SHORTS = {"ten": ("lab", ten_shots), "guest": ("lab", guest_shots), "robot": ("lab", robot_shots),
          "purr": ("lab", purr_shots), "plus": ("lab", plus_shots), "sleep": ("lab", sleep_shots)}


def film(code, mode, only=()):
    """Один ролик: раскадровка (board) или запись (movie)."""
    take, shots_of = SHORTS[code]
    D3.BASE = WORK / "run" / code / mode
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    ENV.hide_videos_from_godot()
    RAW.mkdir(parents=True, exist_ok=True)
    shots = [one for one in shots_of() if not only or one["name"] in only]
    if not shots:
        raise SystemExit(f"{code}: нет планов {', '.join(only)}")
    # Номер растёт с каждой записью: монтаж берёт последнюю, у которой есть json.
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
        build(cam, code, shots)
        print(f"[ролик] {code}: площадка за {time.time() - started:.0f} с", flush=True)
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
    ap.add_argument("--shots", default="", help="только эти планы, через запятую")
    a = ap.parse_args()
    film(a.short, a.mode, [name for name in a.shots.split(",") if name])


if __name__ == "__main__":
    main()
