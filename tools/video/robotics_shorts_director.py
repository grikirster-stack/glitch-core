"""Съёмка шортсов «Робототехника с котиками»: 10–15 секунд, одна шутка, петля (вертикаль 1080×1920, 60 к/с).

Площадка — тот же луг у домика, что в шортсах физики и информатики, и блоки игры (камень). Котики Тим и Кир,
роботы и реквизит — tools/video/robotics_shorts_folk.gd: роботы нарисованы в цветах заводного котика игры, кувшинчик
молока — значок предмета игры. Табло и листинги — те же, что в выпусках серии (tools/video/film_fx.gd: Board,
CodeListing). Каждый ролик — отдельный запуск игры, их можно снимать одновременно (тогда заранее положи override.cfg —
см. docs/video_robotics_shorts.md):

    python3 tools/video/robotics_shorts_director.py --short cup                 # раскадровка
    python3 tools/video/robotics_shorts_director.py --short cup --mode movie    # запись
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
from robotics_shorts_lines import LINES  # noqa: E402
from star3_director import FPS, at, cut, do, fly, frames_of  # noqa: E402

ROOT = D3.ROOT
VID = ROOT / "videos" / "robotics-shorts"
RAW, VOICE = VID / "raw", VID / "voice"
WORK = ROOT / ".work" / "robotics-shorts"
VIEW = "tall"

D3.CAST = "res://tools/video/robotics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = VID, RAW, VOICE

TIM, KIR, BOT = "Тим", "Кир", "Робот"
LOOK = {TIM: 73, KIR: 67}                    # окрас: те же котики, что в выпусках серии (у Кира рюкзачок)
FLOOR = 42                                   # ряд травы на площадке у домика
GROUND = FLOOR * 16                          # px мира: здесь ступни и колёса
ROW, ZOOM = 39.95, 7.0                       # камера: земля чуть ниже середины кадра, внизу место подписям
STRIDE = 2.625                               # клеток в секунду при gait 1.9: так котик не скользит
RUN_UP = 0.5                                 # разбег плана: табло и листинг успевают проявиться
HOME_X = 326                                 # где ждёт игровой Зелёнчик — далеко за кадром
T = S2.T
DROPS, HEARTS, DUST, SPARKS, NOTES, SNORE, PEBBLES, BUBBLES, SWEAT, BANG, WHAT, STEAM, BLOW = range(13)
FISHDIVE, PURR, SOAP, RING = 13, 14, 15, 16  # россыпи шортсов: рыбки, мурчание, мыльные пузыри, звон железа
LIT = "#3FA35B"                              # «да», «повтор» — тем же зелёным, что на табло выпусков
RED = "#D9483B"                              # «нет», «запись»
CHEER = {"arms": 7, "hx": 9, "hy": -26, "kx": -8, "ky": -26}     # обе лапки вверх, в стороны: «ура!»


# ------------------------------------------------------------------ ПРИКАЗЫ
def spot(p):
    """Точка в px мира."""
    return [round(float(p[0]), 2), round(float(p[1]), 2)]


def px(x):
    """px мира → столбец (дробный)."""
    return round(x / 16, 4)


def stage(*orders):
    """Чистая сцена с первого кадра разбега."""
    return do(-9.0, {"sweep": True, "keep": []}, *orders)


def kitty(name, x, face=1, y=GROUND, depth="front", **state):
    """Котик со ступнями в точке (x, y) px мира."""
    return {"name": name, "kind": "cat", "depth": depth, "at": spot((x, y)), "face": face,
            "now": {"look": LOOK[name], **state}}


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
    """Россыпь (капли, пыль, пот, «!», пузыри, звон…) в точке px мира."""
    return {"name": name, "kind": "burst", "depth": "front", "at": spot(where), "face": face, "now": {"what": what, **state}}


def gone(name):
    return {"name": name, "remove": True}


def shake(power, sec):
    return {"shake": power, "sec": sec}


def hop(name, t, high, sec=0.24):
    """Подскок на месте: вверх и вниз."""
    return [do(t, to(name, sec * 0.45, hop=high)), do(t + sec * 0.5, to(name, sec * 0.5, hop=0))]


def smooth(k):
    k = min(1.0, max(0.0, k))
    return k * k * (3 - 2 * k)


def each(t0, t1, make):
    """Приказы на каждый кадр от t0 до t1: make(секунда) → список приказов."""
    steps = []
    for k in range(frames_of(t1 - t0) + 1):
        t = t0 + k / FPS
        orders = make(t)
        if orders:
            steps.append(do(t, *orders))
    return steps


def walk(name, x0, x1, t0, face=None, pace=1.0, y=GROUND):
    """Пешком из x0 в x1 (px) с секунды t0; pace 2 — бегом: (приказы, когда пришёл)."""
    sec = abs(x1 - x0) / (STRIDE * 16 * pace)
    way = face if face is not None else (1 if x1 >= x0 else -1)
    steps = [do(t0, turn(name, way), now(name, walk=1, gait=round(1.9 * pace, 3)), glide(name, (x1, y), sec, even=True)),
             do(t0 + sec, now(name, walk=0, gait=0))]
    return steps, t0 + sec


def drive(name, x0, x1, t0, sec, roll=0.0, y=GROUND):
    """Робот едет из x0 в x1 (px) за sec: корпус и спицы колёс — с одним разгоном: (приказы, пройдено колёсами)."""
    way = abs(x1 - x0)
    steps = [do(t0, now(name, run=1), glide(name, (x1, y), sec), to(name, sec, roll=roll + way)),
             do(t0 + sec, now(name, run=0))]
    return steps, roll + way


def tumble(name, start, end, t0, sec, spin, spin0=0.0):
    """Падение: вбок ровно, вниз с ускорением; кувыркается на spin градусов."""
    def make(t):
        k = min(1.0, max(0.0, (t - t0) / sec))
        x = start[0] + (end[0] - start[0]) * k
        y = start[1] + (end[1] - start[1]) * k * k
        return [place(name, (x, y), spin=round(spin0 + spin * k, 1))]
    return each(t0, t0 + sec, make)


def lens(x):
    return (x, ROW, ZOOM)


class Panels:
    """Табло и листинги плана. Харнесс берёт в кадре один список каждого вида (merge кладёт новый поверх прежнего),
    поэтому записи одного кадра собираются здесь в один приказ."""

    def __init__(self):
        self.table = {}

    def put(self, t, key, entry):
        self.table.setdefault(frames_of(t), {}).setdefault(key, []).append(entry)

    def board(self, t, name, **entry):
        self.put(t, "board", {"id": name, **entry})

    def code(self, t, name, **entry):
        self.put(t, "code", {"id": name, **entry})

    def steps(self):
        return [(frame / FPS, setup) for frame, setup in sorted(self.table.items())]


# ------------------------------------------------------------------ 1. «ВЕСЬ В МЕНЯ!» (R15)
def cup_shots():
    """Тим включает роботу запись: «Робот учится показом — запоминает и повторяет». А в кадре Кир медленно, глядя
    Тиму в глаза, толкает кружку с ящика — дзынь! «Я показываю!» Тим ставит новую кружку и жмёт «повтор»: робот
    подъезжает и тремя толчками, точь-в-точь как Кир, роняет её. «Весь в меня!»"""
    cam = 366.0
    cup1, cup2, crate, remote = "Кружка1", "Кружка2", "Ящик", "Пульт"
    tim_x, kir_x, bot_x, crate_x = 5796, 5838, 5878, 5824
    top = GROUND - 14                        # верх ящика
    start, edge, land = (5828, top), (5815, top), (5812, GROUND)
    hold = (tim_x + 9, GROUND - 13)          # пульт в лапке Тима
    nudges = [(1.05, 0.45, 5824), (1.95, 0.45, 5820), (2.85, 0.6, 5815)]   # толчок: секунда, сколько, куда
    tip, fall = 3.5, 0.32
    replay = 6.35                            # робот повторяет запись с этим сдвигом — те же толчки
    panels = Panels()
    panels.board(0.35, "bot", at=[px(5834), 35.0], cell=[44, 14], font=10, head=["робот"], cells=[["запись"]],
                 ink=[[0, 0, RED]])
    panels.board(6.25, "bot", cells=[["повтор"]], ink=[[0, 0, LIT]])

    def push(who, cup, shift):
        """Три толчка лапкой (у робота — схватом) и падение кружки: (приказы, когда разбилась)."""
        steps = []
        for t, sec, x in nudges:
            steps.append(do(t + shift, glide(cup, (x, top), sec), to(who, sec, hx=kir_x - 4 - x)))
        steps += tumble(cup, edge, land, tip + shift, fall, -200)
        return steps, tip + shift + fall

    def crash(t, shards, cup):
        return [do(t, gone(cup), thing(shards, "shards", land, count=7, wide=14, high=8, fly=0.4),
                   spray("звон", RING, (land[0], GROUND - 4), count=2, life=0.5), shake(2, 0.25))]

    kir_push, crash1 = push(KIR, cup1, 0.0)
    bot_push, crash2 = push(BOT, cup2, replay)
    near = (5810, GROUND)                    # Тим шагнул к ящику
    steps = [
        stage(thing(BOT, "robot", (bot_x, GROUND), face=-1, gx=1),
              kitty(TIM, tim_x, 1, mood=1, arms=6, hx=9, hy=-13),
              thing(crate, "crate", (crate_x, GROUND), w=16, h=14),
              thing(cup1, "cup", start, face=-1),
              kitty(KIR, kir_x, -1, mood=3, arms=6, hx=6, hy=-16),
              thing(remote, "remote", hold),
              thing(cup2, "cup", (5816, GROUND - 20), face=-1, hide=1)),
        # «Робот учится показом: запоминает — и повторяет.» — Тим жмёт «запись», а Кир тем временем…
        do(0.35, now(remote, stop=1), now(BOT, lamp=1)),
        do(0.55, now(remote, stop=0)),
        *kir_push,
        *crash(crash1, "Осколки1", cup1),
        do(crash1, now(TIM, mood=2, gx=1, gy=1)), *hop(TIM, crash1, 4),
        do(crash1 + 0.18, now(KIR, arms=0, mood=1)),
        # «Кир!» — «Что? Я показываю!» (и лапкой — на робота: ему же показываю)
        do(4.0, now(TIM, mood=3, gx=0, gy=0)),
        do(4.6, now(KIR, mood=6, arms=7, hx=9, hy=-17, kx=-7, ky=-17)),
        do(5.53, turn(KIR, 1), now(KIR, arms=6, hx=12, hy=-18)),
        do(6.3, now(KIR, arms=0, mood=3)),
        # Тим вздыхает и ставит новую кружку — на то же место; шаг назад и «повтор».
        do(4.7, now(TIM, walk=1, gait=1.9, mood=0), glide(TIM, near, 0.33, even=True),
           glide(remote, (near[0] + 9, hold[1]), 0.33, even=True)),
        do(5.03, now(TIM, walk=0, gait=0)),
        do(5.05, now(TIM, arms=7, hx=9, hy=-13, kx=6, ky=-21), place(cup2, (near[0] + 6, GROUND - 20), hide=0)),
        do(5.15, to(TIM, 0.45, kx=18, ky=-17), glide(cup2, start, 0.45)),
        do(5.65, to(TIM, 0.15, kx=8, ky=-12)),
        do(5.8, now(TIM, arms=6, hx=9, hy=-13)),
        do(5.85, now(TIM, walk=1, gait=1.9), glide(TIM, (tim_x, GROUND), 0.33, even=True),
           glide(remote, hold, 0.33, even=True)),
        do(6.18, now(TIM, walk=0, gait=0)),
        do(6.25, now(remote, go=1), now(BOT, lamp=2), now(TIM, mood=1)),
        do(6.45, now(remote, go=0)),
    ]
    # Кир отходит посмотреть; робот подъезжает на его место и повторяет записанное.
    aside, came = walk(KIR, kir_x, 5900, 6.3)
    steps += aside + [do(came, turn(KIR, -1), now(KIR, mood=3))]
    rolled, _ = drive(BOT, bot_x, kir_x, 6.45, 0.85)
    steps += rolled + [
        do(7.35, now(BOT, arms=6, hx=6, hy=-16, eyes=1, gx=0)),
        *bot_push,
        *crash(crash2, "Осколки2", cup2),
        do(crash2, now(TIM, mood=2, gx=1, gy=1), now(KIR, mood=6)), *hop(TIM, crash2, 4), *hop(KIR, crash2 + 0.1, 3),
        do(crash2 + 0.13, now(BOT, arms=0, eyes=2, lamp=0)),
        # «Повторил точь-в-точь…» — «Весь в меня!» (Кир гладит робота по макушке)
        do(10.35, now(TIM, mood=5, gx=1, gy=1)),
    ]
    back, came = walk(KIR, 5900, 5858, 11.6)
    steps += back + [
        do(came, turn(KIR, -1)),
        do(12.65, now(KIR, arms=6, hx=13, hy=-24, mood=6)),
        *hop(KIR, 13.0, 3),
        do(13.9, now(KIR, arms=0)),
    ]
    say = [(0.10, "cup_t1", TIM), (4.0, "cup_t2", TIM), (4.6, "cup_k1", KIR), (10.35, "cup_t3", TIM),
           (12.8, "cup_k2", KIR)]
    return [cut("cup", 14.2, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.5, 1.3, 2.2, 3.2, 3.6, 3.85, 4.3, 4.9, 5.4, 5.7, 6.3, 6.9, 7.4, 8.5, 9.5, 9.95, 10.25,
                       11.0, 12.7, 13.2, 14.1))]


# ------------------------------------------------------------------ 2. «ГДЕ У РОБОТА РУЛЬ?» (R10)
VAC = "Пылесос"
VAC_NEAR, VAC_FAR = 5825.0, 5891.0          # где пылесос упирается бампером в Тима и в камень
VAC_SPEED, VAC_TURN = 28.0, 0.3              # px в секунду; разворот, с
SEAT = 8                                     # крышка пылесоса над землёй: на ней сидит Кир
TAP, SLOW, LET_GO = 10.95, 12.15, 12.5       # Кир жмёт бампер лапкой; отпустил; пылесос докрутился


def vacuum_legs(x, t, until):
    """Путь пылесоса: едет до упора, стукнулся — разворот. [(вид, с, по, x0, x1, куда смотрит)]."""
    legs, face = [], 1
    while t < until:
        goal = VAC_FAR if face > 0 else VAC_NEAR
        sec = abs(goal - x) / VAC_SPEED
        legs.append(("go", t, t + sec, x, goal, face))
        legs.append(("turn", t + sec, t + sec + VAC_TURN, goal, goal, face))
        t, x, face = t + sec + VAC_TURN, goal, -face
    return legs


def spin_turns():
    """Кир держит бампер — программа «стукнулся — повернуть» крутит пылесос на месте: фаза (обороты) по кадрам.
    Разгон, потом Кир отпускает — пылесос докручивает до целого оборота и снова смотрит вперёд."""
    rates = []
    for k in range(frames_of(LET_GO - TAP)):
        t = TAP + k / FPS
        rates.append(2.5 * smooth((t - TAP) / 0.6) * (1 - smooth((t - SLOW) / (LET_GO - SLOW))))
    total = sum(rates) / FPS
    scale = max(1, round(total)) / total
    phase, table = 0.0, []
    for rate in rates:
        table.append(phase)
        phase += rate * scale / FPS
    table.append(round(phase))
    return table


def vacuum_shots():
    """Кир катается на пылесосе: «Вперёд, мой верный робот!» Бампер — в камень: «Ой! То есть… назад!» Бампер — в Тима:
    «Видал? Слушается!» Тим: он не слышит, стукнулся бампером — повернул. «Так вот где руль!» — Кир жмёт бампер
    лапкой, и пылесос крутится на месте: «Уи-и-и!»"""
    cam = 366.25
    tim_x, stars = 5806, "Звёзды"
    legs = vacuum_legs(VAC_NEAR + 0.2, -RUN_UP, TAP + 1)
    table = spin_turns()
    tap_x = next(x0 + (x1 - x0) * (TAP - t0) / (t1 - t0) for kind, t0, t1, x0, x1, _f in legs
                 if kind == "go" and t0 <= TAP < t1)

    def pose(t):
        """Где пылесос, куда смотрит, насколько сжат в развороте, вдавлен ли бампер."""
        if t >= LET_GO:
            return tap_x + VAC_SPEED * (t - LET_GO), 1, 1.0, 0.0
        if t >= TAP:
            c = math.cos(2 * math.pi * table[min(len(table) - 1, frames_of(t - TAP))])
            return tap_x, 1 if c >= 0 else -1, max(0.12, abs(c)), 1.0 if t < SLOW else 0.0
        for kind, t0, t1, x0, x1, face in legs:
            if t0 <= t < t1:
                k = (t - t0) / (t1 - t0)
                if kind == "go":
                    return x0 + (x1 - x0) * k, face, 1.0, 0.0
                return x0, face if k < 0.5 else -face, max(0.15, abs(1 - 2 * k)), 1.0 if k < 0.75 else (1 - k) / 0.25
        return legs[-1][4], legs[-1][5], 1.0, 0.0

    def ride(t):
        x, face, wide, bump = pose(t)
        seat = x - 2 * face * wide
        orders = [{"name": VAC, "at": spot((x, GROUND)), "face": face, "now": {"wide": round(wide, 3), "bump": round(bump, 2)}},
                  {"name": KIR, "at": spot((seat, GROUND - SEAT)), "face": face, "now": {"wide": round(wide, 3)}}]
        if t >= SLOW:
            orders.append(place(stars, (seat, GROUND - SEAT - 26)))
        return orders

    panels = Panels()
    panels.code(-RUN_UP, "prog", at=[px(5811), 34.2], title="программа робота", scale=1.2,
                lines=["ехать вперёд", "если стукнулся:", "  повернуть"], line=1)
    steps = [stage(thing(VAC, "vacuum", (VAC_NEAR, GROUND), run=1),
                   kitty(TIM, tim_x, 1, mood=3),
                   kitty(KIR, VAC_NEAR, 1, y=GROUND - SEAT, sit=1, mood=1, arms=6, hx=10, hy=-12))]
    steps += each(-RUN_UP, 13.9, ride)
    for kind, t0, t1, x0, _x1, face in legs:
        if kind != "turn" or t0 >= TAP:
            continue
        panels.code(t0, "prog", line=2)
        panels.code(t0 + 0.12, "prog", line=3)
        panels.code(t1, "prog", line=1)
        if face > 0:                         # бампер — в камень
            steps.append(do(t0, spray("пыль", DUST, (x0 + 13, GROUND - 3), count=4, life=0.4, wide=4, high=5, size=0.8)))
        else:                                # бампер — в Тима
            steps += [do(t0, now(TIM, mood=2, gx=1, gy=1), spray("!", BANG, (tim_x, GROUND - 32), count=1, life=0.7)),
                      *hop(TIM, t0, 4), do(t0 + 0.6, now(TIM, mood=3, gx=0, gy=0))]
    panels.code(TAP, "prog", line=2)
    panels.code(TAP + 0.12, "prog", line=3)
    panels.code(LET_GO, "prog", line=1)
    bumps = [(t0, face) for kind, t0, _t1, _x0, _x1, face in legs if kind == "turn" and t0 < TAP]
    stone = next(t0 for t0, face in bumps if face > 0)          # бампер — в камень
    tim1, tim2 = [t0 for t0, face in bumps if face < 0][:2]     # бампер — в Тима, оба раза
    steps += [
        # «Вперёд, мой верный робот!» — бампер в камень: «Ой! То есть… назад!»
        do(stone, now(KIR, mood=2, gx=1, gy=0, arms=0)), *hop(KIR, stone, 2),
        do(stone + 0.99, now(KIR, mood=6, arms=6, hx=8, hy=-16)),
        do(4.0, now(KIR, arms=0)),
        # Бампер — в Тима: «Видал? Слушается!»
        do(tim1 + 0.09, now(KIR, mood=1, arms=6, hx=9, hy=-15)),
        do(6.2, now(KIR, arms=0, mood=0)),
        # «Он не слышит. Стукнулся бампером — повернул.» — Тим показывает на бампер.
        do(6.3, now(TIM, mood=0)),
        do(7.0, now(TIM, arms=6, hx=12, hy=-12)),
        do(9.3, now(TIM, arms=0)),
        do(8.2, now(KIR, mood=5)),
        # «Так вот где руль!» — лапкой на бампер: «Уи-и-и!»
        do(tim2 + 0.13, now(KIR, mood=6)),
        do(10.7, to(KIR, 0.25, tilt=14), now(KIR, arms=6, hx=14, hy=3)),
        do(TAP, now(KIR, mood=1), now(TIM, mood=2, gx=1, gy=0)),
        do(SLOW, now(KIR, arms=0, tilt=0, mood=4),
           thing(stars, "dizzy", (tap_x, GROUND - SEAT - 26), count=3, rx=7, ry=2, spin=1.1)),
        *[do(SLOW + 0.12 + 0.3 * j, to(KIR, 0.28, tilt=7 if j % 2 == 0 else -7)) for j in range(6)],
        do(12.6, now(TIM, mood=3, gx=0, gy=0)),
    ]
    say = [(0.10, "vac_k1", KIR), (stone + 0.3, "vac_k2", KIR), (tim1 + 0.09, "vac_k3", KIR), (6.3, "vac_t1", TIM),
           (tim2 + 0.13, "vac_k4", KIR), (TAP + 0.05, "vac_k5", KIR)]
    return [cut("vacuum", 13.9, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.0, 1.9, 2.05, 2.9, 4.0, 4.55, 4.7, 5.5, 6.6, 7.2, 7.35, 8.5, 9.85, 10.3, 10.8, 11.2, 11.45,
                       11.8, 12.3, 12.8, 13.5))]


# ------------------------------------------------------------------ 3. «КИР, МЫТЬСЯ!» (R22)
def bath_shots():
    """Тим с губкой: «Кир, мыться!» — «Уже бегу!» — и убегает. В бадью прыгает робот в картонной маске Кира. Тим трёт
    с закрытыми глазами: «Какой ты сегодня… твёрдый». Тук-тук. Динамик: «Мяу. Мяу. Мяу.» Маска сползает. Кир:
    «Роботов посылают туда, где опасно!» — «Робота помыли. Теперь тебя!» — «Не-е-ет!»"""
    cam = 366.0
    tub, sponge, mask = "Бадья", "Губка", "Маска"
    tub_x, tim_x, kir_x = 5862, 5886, 5822
    soak = (tub_x, GROUND - 7)               # робот сидит в бадье: колёса под пеной
    raised = {"arms": 6, "hx": 8, "hy": -24}
    panels = Panels()

    def scrub(t):
        if not 3.0 <= t < 5.65:
            return []
        w = 2 * math.pi * 3.0 * (t - 3.0)
        hx, hy = 14 + 1.4 * math.sin(w), -28 + 1.1 * math.cos(w)
        return [now(TIM, hx=round(hx, 2), hy=round(hy, 2)), place(sponge, (tim_x - hx, GROUND + hy))]

    steps = [
        stage(thing(BOT, "robot", (5758, GROUND), face=1, mask=1),
              thing(tub, "tub", (tub_x, GROUND), w=34, h=10, foam=1),
              kitty(TIM, tim_x, -1, mood=1, **raised),
              kitty(KIR, kir_x, 1, mood=0),
              thing(sponge, "sponge", (tim_x - 8, GROUND - 24), face=-1, foam=1)),
        # «Кир, мыться!» — «Уже бегу!» (и бежит — в другую сторону). Тим ждёт, зажмурившись от удовольствия.
        do(1.1, now(TIM, mood=4)),
        do(1.2, now(KIR, mood=2, gx=1, gy=0)),
    ]
    run, _ = walk(KIR, kir_x, 5760, 1.3, pace=2)
    steps += run + [do(1.3, spray("пыль", DUST, (kir_x, GROUND - 2), count=6, life=0.5, wide=8, high=6))]
    # Вместо Кира — робот в маске: подъезжает и прыгает в бадью.
    rolled, roll = drive(BOT, 5758, 5832, 2.0, 0.6)
    steps += rolled + fly(BOT, [(px(5832), FLOOR), (px(5842), 40.0), (px(5856), 40.0), (px(soak[0]), soak[1] / 16)], 2.62, 0.35)
    steps += [
        do(2.97, spray("плюх", DROPS, (tub_x, GROUND - 12), count=8, life=0.6, wide=12, high=10), to(BOT, 1.0, wet=1)),
        # «Какой ты сегодня… твёрдый.» — тук-тук.
        do(3.0, now(TIM, arms=6)),
        *each(3.0, 5.65, scrub),
        *[do(t, spray(f"пена{k % 2}", SOAP, (tub_x + 4, 640), count=5, life=1.3, wide=8, high=22))
          for k, t in enumerate((3.1, 3.7, 4.3, 4.9, 5.5))],
        do(4.4, now(TIM, arms=7, kx=13, ky=-31)),
        do(4.45, to(TIM, 0.06, kx=16, ky=-29), spray("тук", RING, (tub_x + 9, 642), count=1, life=0.4)),
        do(4.55, to(TIM, 0.08, kx=13, ky=-31)),
        do(4.7, to(TIM, 0.06, kx=16, ky=-29), spray("тук", RING, (tub_x + 9, 642), count=1, life=0.4)),
        do(4.8, to(TIM, 0.08, kx=13, ky=-31)),
        do(4.45, now(TIM, mood=0)),
        do(4.95, now(TIM, arms=6)),
        # «Мяу. Мяу. Мяу.» — запись из динамика. Тим прищурился.
        do(5.65, now(TIM, hx=14, hy=-28), place(sponge, (tim_x - 14, GROUND - 28))),
        do(5.7, now(BOT, lamp=2), now(TIM, mood=3)),
        do(8.14, now(BOT, lamp=0)),
        # Маска сползает в пену.
        do(8.15, now(BOT, mask=0, eyes=2), thing(mask, "mask", (tub_x + 2, soak[1] - 21), face=1, wet=1),
           now(TIM, mood=2, gx=-1, gy=0), spray("!", BANG, (tim_x, GROUND - 32), count=1, life=0.7)),
        *hop(TIM, 8.15, 4),
        *tumble(mask, (tub_x + 2, soak[1] - 21), (tub_x + 6, GROUND - 10), 8.2, 0.3, 120),
        do(8.5, now(mask, hide=1), spray("плюх", DROPS, (tub_x + 6, GROUND - 12), count=6, life=0.5, wide=8, high=8)),
        do(8.8, now(TIM, mood=3, gx=0, gy=0)),
    ]
    # Кир возвращается: «Роботов посылают туда, где опасно!»
    back, came = walk(KIR, 5750, 5806, 8.0)
    steps += [do(7.99, place(KIR, (5750, GROUND)))] + back + [
        do(came, now(KIR, mood=6)),
        do(9.4, now(KIR, arms=6, hx=8, hy=-25)),
        do(10.6, now(KIR, arms=0, mood=0)),
        # «Робота помыли. Теперь тебя!» — Тим с губкой идёт к Киру; «Не-е-ет!»
        do(10.65, now(TIM, mood=1, hx=12, hy=-20), place(sponge, (tim_x - 12, GROUND - 20))),
        do(12.15, now(TIM, mood=3, **raised), place(sponge, (tim_x - raised["hx"], GROUND + raised["hy"]))),
        do(12.2, now(KIR, mood=2, gx=1, gy=0)),
    ]
    chase, came = walk(TIM, tim_x, 5836, 12.2)
    steps += chase + [do(12.2, glide(sponge, (5836 - raised["hx"], GROUND + raised["hy"]), came - 12.2, even=True))]
    more, gone_at = walk(TIM, 5836, 5796, came)
    steps += more + [do(came, glide(sponge, (5796 - raised["hx"], GROUND + raised["hy"]), gone_at - came, even=True))]
    flee, _ = walk(KIR, 5806, 5730, 13.15, pace=2)
    steps += flee + [do(13.15, spray("пыль", DUST, (5806, GROUND - 2), count=6, life=0.5, wide=8, high=6))]
    say = [(0.10, "bath_t1", TIM), (1.2, "bath_k1", KIR), (3.0, "bath_t2", TIM), (5.7, "bath_r1", BOT),
           (8.3, "bath_k2", KIR), (10.65, "bath_t3", TIM), (13.15, "bath_k3", KIR)]
    return [cut("bath", 14.7, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.0, 1.5, 2.1, 2.5, 2.75, 3.2, 4.0, 4.47, 5.0, 6.2, 7.5, 8.2, 8.35, 8.6, 9.5, 10.9, 12.3, 12.9,
                       13.4, 14.0, 14.6))]


# ------------------------------------------------------------------ 4. «ЭТО Я ИЗ ПРОШЛОГО!» (R19)
TRIP = 1.28                                  # сигнал до Луны: 384 400 км / 300 000 км/с ≈ 1,28 с


def moon_shots():
    """Кир ведёт луноход: «Вперёд!» — ничего. «Ну? Вперёд! Вперёд!» — луноход поехал, и ещё раз, и ещё… «Стой! Стой!» —
    поздно: кувырок в кратер. Тим: сигнал до Луны и обратно — две с половиной секунды. Кир: «Это не я! Это я из
    прошлого!» Над экраном — дорога сигнала: команды летят к Луне, картинка — обратно."""
    cam = 366.0
    screen, remote = "Экран", "Пульт"
    screen_x, tim_x, kir_x = 5884, 5802, 5828
    road = GROUND - 80                       # дорога сигнала над экраном
    earth, moon = screen_x - 32, screen_x + 33
    hold = (kir_x + 10, GROUND - 14)
    panels = Panels()
    steps = [stage(thing(screen, "moonscreen", (screen_x, GROUND), rx=14, roll=0, fall=0),
                   kitty(TIM, tim_x, 1, mood=0),
                   kitty(KIR, kir_x, 1, mood=1, arms=6, hx=10, hy=-14),
                   thing(remote, "remote", hold))]

    def signal(name, t, c, forward=True):
        """Сигнал по дороге: команда к Луне (c 0 — «вперёд», 1 — «стоп») или картинка обратно (c 2)."""
        a, b = (earth, moon) if forward else (moon, earth)
        return [do(t, thing(name, "pulse", (a, road), face=1 if forward else -1, c=c), glide(name, (b, road), TRIP, even=True)),
                do(t + TRIP, gone(name), spray(name + "!", SPARKS, (b, road), count=5, life=0.35, wide=5, high=5, size=0.8))]

    def press(t, button):
        return [do(t, now(remote, **{button: 1}), to(KIR, 0.06, hx=12)),
                do(t + 0.12, to(KIR, 0.08, hx=10)),
                do(t + 0.25, now(remote, **{button: 0}))]

    goes = [1.35, 2.65, 3.6]                 # «вперёд»: по десять пикселей на экране за команду
    stops = [4.4, 5.29]                      # «стой» — уже поздно
    for k, t in enumerate(goes):
        steps += press(t, "go") + signal(f"вперёд{k}", t, 0)
        steps += signal(f"картинка{k}", t + TRIP, 2, forward=False)
        seen = t + 2 * TRIP                  # картинка дошла: на экране луноход едет
        steps.append(do(seen, to(screen, 0.3, rx=24 + 10 * k, roll=10 * (k + 1))))
    fell = goes[-1] + TRIP + 0.3             # на Луне луноход уже валится в кратер
    steps += signal("картинка3", fell, 2, forward=False)
    steps.append(do(fell + TRIP, to(screen, 0.5, fall=1)))
    for k, t in enumerate(stops):
        steps += press(t, "stop") + signal(f"стоп{k}", t, 1)
    crash = fell + TRIP
    # Тим: туда и обратно — на табло.
    panels.board(6.95, "trip", at=[px(5805), 34.8], cell=[34, 14], font=9, head=["туда", "обратно", "всего"],
                 cells=[["", "", ""]])
    steps += signal("показ", 7.0, 0) + signal("показ2", 7.0 + TRIP, 2, forward=False)
    panels.board(7.0 + TRIP, "trip", cells=[["1,28 с", "", ""]])
    panels.board(7.0 + 2 * TRIP, "trip", cells=[["1,28 с", "1,28 с", ""]])
    panels.board(7.04 + 2 * TRIP, "trip", cells=[["1,28 с", "1,28 с", "2,56 с"]], ink=[[0, 2, LIT]])
    steps += [
        # «Луноход, вперёд!» — «Ну? Вперёд! Вперёд!»
        do(1.95, now(KIR, mood=3)),
        do(goes[0] + 2 * TRIP, now(KIR, mood=1)),
        # «Стой! Стой!»
        do(4.3, now(KIR, mood=2, gx=1, gy=0)),
        do(crash, now(KIR, mood=2, gx=1, gy=-1), spray("!", BANG, (kir_x, GROUND - 32), count=1, life=0.7),
           now(TIM, mood=3)),
        *hop(KIR, crash, 4),
        # «Сигнал до Луны и обратно — две с половиной секунды.»
        do(6.95, now(TIM, mood=0)),
        do(8.2, now(TIM, arms=6, hx=8, hy=-26)),
        do(10.8, now(TIM, arms=0)),
        # «Это не я! Это я из прошлого!»
        do(10.95, turn(KIR, -1), now(KIR, mood=6, arms=7, hx=9, hy=-17, kx=-7, ky=-17),
           place(remote, (kir_x - 9, GROUND - 17))),
        do(12.14, turn(KIR, 1), now(KIR, mood=1, arms=6, hx=12, hy=-22), place(remote, (kir_x + 12, GROUND - 22))),
        do(13.7, now(KIR, hx=10, hy=-14), place(remote, hold)),
    ]
    say = [(0.10, "moon_k1", KIR), (1.95, "moon_k2", KIR), (4.3, "moon_k3", KIR), (6.95, "moon_t1", TIM),
           (10.95, "moon_k4", KIR)]
    return [cut("moon", 14.1, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.5, 2.2, 2.8, 3.4, 3.95, 4.5, 5.0, 5.3, 6.2, 6.6, 7.0, 7.6, 8.4, 9.0, 9.7, 10.5, 11.2, 12.3,
                       13.0, 14.0))]


# ------------------------------------------------------------------ 5. «ХВАТИТ!» (R17)
def milk_shots():
    """Робот наливает молоко: «Датчик скажет «полная» — и робот остановится». А Кир тихонько вынул датчик из миски и
    держит за спиной. Миска полна, молоко льётся через край, луг — в молоке. «Хватит! Кир, где датчик?!» — «Какой
    датчик?» — «Без датчика он не знает, когда хватит!» Кир лакает: «У меня такого тоже нет!»"""
    cam = 366.0
    bowl, sensor, jug, stream, flood = "Миска", "Датчик", "Молоко", "Струя", "Разлив"
    bowl_x, bot_x, sensor_x, kir_x, tim_x = 5862, 5892, 5850, 5832, 5798
    tilt = -60                               # кувшинчик наклонён к миске
    jug_at = (5876, 652)                     # середина донышка кувшинчика
    lip = (5863, 652)                        # край, откуда льётся
    panels = Panels()
    panels.board(-RUN_UP, "s", at=[px(5834), 35.0], cell=[44, 14], font=10, title="датчик", head=["полная?"],
                 cells=[["нет"]], ink=[[0, 0, RED]])
    steps = [
        stage(thing(BOT, "robot", (bot_x, GROUND), face=-1, run=1, lamp=2, arms=7, hx=19, hy=-28, kx=16, ky=-20, grip=1),
              thing(jug, "jug", jug_at, face=1, spin=tilt),
              thing(bowl, "bowl", (bowl_x, GROUND), fill=0.2),
              thing(stream, "milk", lip, x1=bowl_x - 1, y1=GROUND - 5, high=1, size=1.2),
              thing(sensor, "sensor", (sensor_x, GROUND), face=-1),
              kitty(TIM, tim_x, 1, mood=4, arms=6, hx=8, hy=-24),
              kitty(KIR, kir_x, -1, mood=0)),
        do(0.0, to(bowl, 2.5, fill=1.0)),
        # «Датчик скажет «полная» — и робот остановится.» — а Кир за спиной вынимает датчик из миски.
        do(1.9, now(KIR, mood=3, arms=7, hx=6, hy=-10, kx=-17, ky=-9)),
        do(2.2, to(KIR, 0.4, kx=-11, ky=-20), glide(sensor, (kir_x + 11, GROUND - 11), 0.4), to(sensor, 0.4, spin=12)),
        do(2.65, now(KIR, mood=6)),
        do(2.6, now(bowl, spill=1)),
        do(2.8, thing(flood, "flood", (bowl_x, GROUND), level=0, x0=5770, x1=5945)),
        do(2.8, to(flood, 1.2, level=3)),
        do(4.0, to(flood, 3.8, level=7)),
        do(7.8, to(flood, 3.2, level=10)),
        do(11.0, to(flood, 2.0, level=11)),
        do(3.9, now(TIM, arms=0)),
        # «Хватит! Кир, где датчик?!»
        do(4.0, now(TIM, mood=2, gx=1, gy=1), spray("!", BANG, (tim_x, GROUND - 32), count=1, life=0.7)),
        *hop(TIM, 4.0, 4),
        do(5.12, now(TIM, mood=3, gx=0, gy=0, arms=6, hx=12, hy=-14)),
        do(6.4, now(TIM, arms=0)),
        # «Какой датчик?»
        do(6.6, now(KIR, mood=6)),
        *hop(KIR, 6.7, 2),
        # «Без датчика он не знает, когда хватит!»
        do(7.8, now(TIM, mood=5)),
        # Кир лакает молоко с луга: «У меня такого тоже нет!»
        do(9.5, to(KIR, 0.35, tilt=24), now(KIR, mood=4, smile=1)),
        *[do(t, spray(f"лак{k % 2}", DROPS, (kir_x - 9, GROUND - 11), count=2, life=0.4, wide=3, high=4, size=0.7))
          for k, t in enumerate((9.9, 10.3, 10.7))],
        do(11.0, to(KIR, 0.25, tilt=0), now(KIR, smile=0)),
        do(11.1, now(KIR, mood=1)),
        do(11.3, spray("сердце", HEARTS, (kir_x, GROUND - 30), count=3, life=1.2, wide=6, high=14, size=0.8)),
    ]
    say = [(0.10, "milk_t1", TIM), (4.0, "milk_t2", TIM), (6.6, "milk_k1", KIR), (7.8, "milk_t3", TIM),
           (11.1, "milk_k2", KIR)]
    return [cut("milk", 13.0, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.0, 2.0, 2.4, 2.7, 3.0, 3.6, 4.1, 5.3, 6.7, 7.9, 9.0, 9.8, 10.5, 11.2, 12.0, 12.9))]


# ------------------------------------------------------------------ 6. «Я ЖЕЛЕЗНЫЙ КОТИК!» (R06)
def magnet_shots():
    """«Кир, ты не видел мои консервы?» — «Не-а.» Тим включает кран с магнитом: «Магнит найдёт: он берёт только
    железное.» Рыбка — нет, камень — нет… а над Киром банки вылетают из рюкзачка, и Кир, вцепившись в них, взлетает:
    «Просто… я железный котик!» Магнит выключен — бряк! «О! Нашлись!»"""
    cam = 366.0
    crane, fish, remote = "Кран", "Рыбка", "Пульт"
    tins = ["Банка1", "Банка2"]
    tim_x, kir_x, fish_x, post = 5800, 5880, 5822, 5786
    high, start_tx, end_tx = 84, 29, kir_x - post
    hold = (tim_x + 9, GROUND - 14)
    pack = [(kir_x + 5, GROUND - 13), (kir_x + 9, GROUND - 12)]      # банки торчат из рюкзачка (Кир смотрит влево)
    away = [(kir_x - 5, GROUND - 13), (kir_x - 9, GROUND - 12)]      # Кир отвернулся — рюкзачок с другой стороны

    def magnet_bottom(drop):
        return GROUND - high + 23 + drop     # низ магнита, px мира

    panels = Panels()
    panels.board(-RUN_UP, "m", at=[px(5805), 35.0], cell=[34, 14], font=9, title="магнит берёт:",
                 head=["рыбка", "камень", "Кир"], cells=[["", "", ""]])
    run_t0, run_t1 = 3.9, 5.9

    def trolley(t):
        k = min(1.0, max(0.0, (t - run_t0) / (run_t1 - run_t0)))
        return [now(crane, tx=round(start_tx + (end_tx - start_tx) * k, 2))]

    over = {x: run_t0 + (x - post - start_tx) / (end_tx - start_tx) * (run_t1 - run_t0) for x in (fish_x, 5848)}
    panels.board(over[fish_x] + 0.1, "m", cells=[["нет", "", ""]], ink=[[0, 0, RED]])
    panels.board(over[5848] + 0.1, "m", cells=[["нет", "нет", ""]], ink=[[0, 0, RED], [0, 1, RED]])
    panels.board(6.1, "m", cells=[["нет", "нет", "да!"]], ink=[[0, 0, RED], [0, 1, RED], [0, 2, LIT]])
    stuck = [(kir_x - 5, magnet_bottom(14) + 6), (kir_x + 5, magnet_bottom(14) + 6)]
    lift_t0, lift_t1 = 6.35, 7.35
    steps = [
        stage(thing(crane, "crane", (post, GROUND), span=140, high=high, tx=start_tx, drop=14, on=0, gy=1),
              thing(fish, "fish", (fish_x, GROUND - 4), face=1),
              thing(tins[0], "tin", pack[0], spin=12), thing(tins[1], "tin", pack[1], spin=-10),
              kitty(TIM, tim_x, 1, mood=0, arms=6, hx=9, hy=-14),
              kitty(KIR, kir_x, -1, mood=0),
              thing(remote, "remote", hold)),
        # «Кир, ты не видел мои консервы?» — «Не-а.» (отвернулся и насвистывает — а банки из рюкзачка видны Тиму)
        do(2.2, turn(KIR, 1), now(KIR, mood=4), place(tins[0], away[0]), place(tins[1], away[1])),
        *[do(t, spray(f"свист{k % 2}", NOTES, (kir_x + 6, GROUND - 26), count=2, life=1.0, wide=6, high=12, size=0.9))
          for k, t in enumerate((2.3, 2.9))],
        do(3.4, now(KIR, mood=0)),
        # «Магнит найдёт: он берёт только железное.»
        do(3.6, now(TIM, mood=3)),
        do(3.8, now(remote, go=1), now(crane, on=1)),
        *each(run_t0, run_t1, trolley),
        # Над Киром: банки — к магниту, Кир — за банками.
        do(5.9, glide(tins[0], stuck[1], 0.15), glide(tins[1], stuck[0], 0.15), to(tins[0], 0.15, spin=0), to(tins[1], 0.15, spin=0)),
        do(6.05, spray("звон", RING, (kir_x, magnet_bottom(14) + 2), count=2, life=0.5), now(KIR, mood=2, gx=0, gy=-1)),
        do(6.2, now(KIR, air=1, arms=7, hx=9, hy=-29, kx=-8, ky=-29), glide(KIR, (kir_x, magnet_bottom(14) + 32), 0.15)),
        do(lift_t0, to(crane, lift_t1 - lift_t0, drop=4)),
        do(lift_t0, glide(KIR, (kir_x, magnet_bottom(4) + 32), lift_t1 - lift_t0),
           glide(tins[0], (stuck[1][0], magnet_bottom(4) + 6), lift_t1 - lift_t0),
           glide(tins[1], (stuck[0][0], magnet_bottom(4) + 6), lift_t1 - lift_t0)),
        *[do(t, spray(f"пот{k % 2}", SWEAT, (kir_x, magnet_bottom(4) + 12), count=3, life=0.7, wide=6, high=7))
          for k, t in enumerate((6.6, 7.8))],
        # «Просто… я железный котик!» — болтается.
        do(6.8, now(KIR, mood=6)),
        *[do(7.0 + 0.4 * j, to(KIR, 0.38, tilt=5 if j % 2 == 0 else -5)) for j in range(5)],
        do(9.0, to(KIR, 0.1, tilt=0)),
        do(7.2, now(TIM, mood=3)),
        # Магнит выключен — бряк!
        do(9.0, now(remote, go=0, stop=1), now(crane, on=0)),
        do(9.25, now(remote, stop=0)),
        *tumble(KIR, (kir_x, magnet_bottom(4) + 32), (kir_x, GROUND), 9.02, 0.25, 0),
        *tumble(tins[0], (stuck[1][0], magnet_bottom(4) + 6), (kir_x + 12, GROUND), 9.02, 0.3, 200),
        *tumble(tins[1], (stuck[0][0], magnet_bottom(4) + 6), (kir_x - 13, GROUND), 9.02, 0.32, -160),
        do(9.27, now(KIR, air=0, arms=0, mood=2, gx=0, gy=0, spin=0), shake(2, 0.25),
           spray("пыль", DUST, (kir_x, GROUND - 2), count=8, life=0.5, wide=12, high=6)),
        do(9.33, spray("звон", RING, (kir_x + 12, GROUND - 4), count=2, life=0.5)),
        do(9.35, spray("звон2", RING, (kir_x - 13, GROUND - 4), count=2, life=0.5)),
        # «О! Нашлись!»
        do(9.4, now(KIR, mood=6)),
        do(10.1, now(KIR, arms=6, hx=12, hy=-6)),
        do(11.0, now(KIR, arms=0)),
    ]
    say = [(0.10, "mag_t1", TIM), (2.2, "mag_k1", KIR), (3.6, "mag_t2", TIM), (6.8, "mag_k2", KIR), (9.4, "mag_k3", KIR)]
    return [cut("magnet", 11.4, lens(cam), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.2, 2.4, 3.5, 4.0, 4.3, 5.0, 5.8, 6.0, 6.15, 6.3, 7.0, 7.4, 8.4, 9.1, 9.3, 9.6, 10.3, 11.3))]


# ------------------------------------------------------------------ ПЛОЩАДКА
STONE = T["STONE"]
LABS = {
    # день, как у опытов серии на лугу
    "cup": {"time": 0.30, "light": 0.0},
    "vacuum": {"time": 0.30, "light": 0.0, "set": [[369, 41, STONE]]},
    "bath": {"time": 0.30, "light": 0.0},
    "moon": {"time": 0.30, "light": 0.0},
    "milk": {"time": 0.30, "light": 0.0},
    "magnet": {"time": 0.30, "light": 0.0, "set": [[365, 41, STONE]]},
}


def build(cam, code, shots):
    """Площадка у домика: мирно, без тумана и жителей, блоки ролика, свет и камера."""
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
    first = shots[0]["lens"][0]
    cam.act([{"setup": D3.cast({"light": lab["light"]}, {"lens": {"at": at(first[1], first[2]), "zoom": first[3]}})},
             {"wait": 0.3}])
    D3.warm_up(cam, shots)


# ------------------------------------------------------------------ ЗАПУСК
SHORTS = {"cup": ("lab", cup_shots), "vacuum": ("lab", vacuum_shots), "bath": ("lab", bath_shots),
          "moon": ("lab", moon_shots), "milk": ("lab", milk_shots), "magnet": ("lab", magnet_shots)}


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
