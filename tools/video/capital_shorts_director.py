"""Съёмка шортсов «„Капитал“ с котиками»: 10–15 секунд, одна мысль из книги, одна шутка, петля (вертикаль
1080×1920, 60 к/с).

Площадка — тот же луг у домика, что в шортсах физики, информатики и робототехники, и блоки игры (доски, крыша,
дверь, стекло). Котики Тим и Кир и реквизит ярмарки — tools/video/capital_shorts_folk.gd: яблоко, молоко, яйцо, хлеб
и лежанка — значки предметов игры, прилавок — как у ярмарки хозяйства. Табло — те же, что в выпусках серии
(tools/video/film_fx.gd: Board). Каждый ролик — отдельный запуск игры, их можно снимать одновременно (тогда заранее
положи override.cfg — см. docs/video_capital_shorts.md):

    python3 tools/video/capital_shorts_director.py --short air                 # раскадровка
    python3 tools/video/capital_shorts_director.py --short air --mode movie    # запись
"""
import argparse
import itertools
import json
import math
from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star2_director as S2  # noqa: E402
import star3_director as D3  # noqa: E402
from capital_shorts_lines import LINES  # noqa: E402
from star3_director import FPS, at, cut, do, frames_of  # noqa: E402

ROOT = D3.ROOT
VID = ROOT / "videos" / "capital-shorts"
RAW, VOICE = VID / "raw", VID / "voice"
WORK = ROOT / ".work" / "capital-shorts"
VIEW = "tall"

D3.CAST = "res://tools/video/capital_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = VID, RAW, VOICE

TIM, KIR = "Тим", "Кир"
LOOK = {TIM: 73, KIR: 67}                    # окрас: те же котики, что в выпусках серии (у Кира рюкзачок)
FLOOR = 42                                   # ряд травы на площадке у домика
GROUND = FLOOR * 16                          # px мира: здесь ступни
BEHIND = GROUND - 10                         # котик за прилавком стоит на ящичке: над стойкой видны лапки
ROW, ZOOM = 39.95, 7.0                       # камера: земля чуть ниже середины кадра, внизу место подписям
CAM = 366.0                                  # все ролики сняты с одной точки: середина кадра — x 5856
STRIDE = 2.625                               # клеток в секунду при gait 1.9: так котик не скользит
RUN_UP = 0.5                                 # разбег плана: табло успевает проявиться
HOME_X = 326                                 # где ждёт игровой Зелёнчик — далеко за кадром
T = S2.T
DROPS, HEARTS, DUST, SPARKS, NOTES, SNORE, PEBBLES, BUBBLES, SWEAT, BANG, WHAT, STEAM, BLOW = range(13)
FISHDIVE, PURR, SOAP, RING, INHALE = 13, 14, 15, 16, 17   # россыпи шортсов: рыбки, мурчание, пузыри, звон, вдох
LIT = "#3FA35B"                              # «да», «в подарок» — тем же зелёным, что на табло выпусков
RED = "#D9483B"                              # «нет», «0 рыбок»
CHEER = {"arms": 7, "hx": 9, "hy": -26, "kx": -8, "ky": -26}     # обе лапки вверх, в стороны: «ура!»
THROW = {"hx": 13, "hy": -22}                # лапка после броска: вперёд-вверх, мордочку не закрывает
SHOULDER = (4.0, -12.0)                      # плечо котика от ступней (вперёд по взгляду, вверх с минусом)
ARM = 11.0                                   # длиннее лапка не тянется: дальше — показывает туда
APPLE, MILK, EGG, BREAD, CAT_BED, WHEAT = range(6)   # значки предметов игры (capital_shorts_folk.gd: ITEMS)
SINK = {APPLE: 2, MILK: 1, EGG: 2, BREAD: 3, CAT_BED: 1, WHEAT: 1}    # пустой край снизу у значка, px
TALL = {APPLE: 11, MILK: 12, EGG: 11, BREAD: 8, CAT_BED: 14, WHEAT: 14}  # высота нарисованного значка, px
NUMBERS = itertools.count(1)                 # россыпи нумеруются: актёр с тем же именем не родится заново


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
    """Котик со ступнями в точке (x, y) px мира. Рост и ширина заданы сразу: «to» без начала растёт с нуля."""
    return {"name": name, "kind": "cat", "depth": depth, "at": spot((x, y)), "face": face,
            "now": {"look": LOOK[name], "wide": 1.0, "tall": 1.0, **state}}


def thing(name, kind, where, face=1, depth="front", **state):
    return {"name": name, "kind": kind, "depth": depth, "at": spot(where), "face": face, "now": state}


def item(name, what, where, zoom=1.0, face=1, **state):
    """Предмет игры: where — середина низа нарисованного значка (пустой край значка уходит вниз)."""
    return thing(name, "item", where, face=face, item=what, zoom=zoom, sink=SINK[what], **state)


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
    """Россыпь (капли, пыль, искры, нотки, «!», вдох…) в точке px мира. Имя получает номер: актёр с тем же именем
    у харнесса не рождается заново, и вторая россыпь не сыграла бы."""
    return {"name": f"{name}{next(NUMBERS)}", "kind": "burst", "depth": "front", "at": spot(where), "face": face,
            "now": {"what": what, **state}}


def gone(name):
    return {"name": name, "remove": True}


def shake(power, sec):
    return {"shake": power, "sec": sec}


def tiles(*cells):
    """Блоки мира: [(столбец, ряд, блок)…]."""
    return {"set": [[x, y, block] for x, y, block in cells]}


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


def tumble(name, start, end, t0, sec, spin, spin0=0.0):
    """Падение: вбок ровно, вниз с ускорением; кувыркается на spin градусов."""
    def make(t):
        k = min(1.0, max(0.0, (t - t0) / sec))
        x = start[0] + (end[0] - start[0]) * k
        y = start[1] + (end[1] - start[1]) * k * k
        return [place(name, (x, y), spin=round(spin0 + spin * k, 1))]
    return each(t0, t0 + sec, make)


def arc(name, start, end, t0, sec, high, spin=0.0, spin0=0.0):
    """Бросок: вбок ровно, по высоте — дуга на high px выше прямой; кувыркается на spin градусов."""
    def make(t):
        k = min(1.0, max(0.0, (t - t0) / sec))
        x = start[0] + (end[0] - start[0]) * k
        y = start[1] + (end[1] - start[1]) * k - 4 * high * k * (1 - k)
        return [place(name, (x, y), spin=round(spin0 + spin * k, 1))]
    return each(t0, t0 + sec, make)


def reach(cat_x, face, point, feet=GROUND):
    """Лапка котика (arms 6/7) — в точку px мира: hx вперёд по взгляду, hy вверх с минусом (px от ступней)."""
    return {"hx": round((point[0] - cat_x) * face, 2), "hy": round(point[1] - feet, 2)}


def aim(cat_x, face, point, feet=GROUND, longest=ARM):
    """Лапка тянется к точке, но не длиннее longest px от плеча: дальше — просто показывает туда."""
    hx, hy = (point[0] - cat_x) * face, point[1] - feet
    dx, dy = hx - SHOULDER[0], hy - SHOULDER[1]
    size = math.hypot(dx, dy)
    if size > longest:
        hx, hy = SHOULDER[0] + dx * longest / size, SHOULDER[1] + dy * longest / size
    return {"hx": round(hx, 2), "hy": round(hy, 2)}


def neck(x, face, spin=0.0, high=0.0, feet=GROUND):
    """Ошейник котика (туда вешают ценник), когда он перевернулся на spin° и подскочил на high px: точка px мира.
    Котик крутится вокруг точки на 11 px выше ступней; ошейник — на 4 px вперёд и 5 px выше неё."""
    a = math.radians(spin)
    rx = 4 * math.cos(a) + 5 * math.sin(a)
    ry = 4 * math.sin(a) - 5 * math.cos(a)
    return (x + rx * face, feet - 11 - high + ry)


def lens(x):
    return (x, ROW, ZOOM)


class Panels:
    """Табло плана. Харнесс берёт в кадре один список табло (merge кладёт новый поверх прежнего), поэтому записи
    одного кадра собираются здесь в один приказ."""

    def __init__(self):
        self.table = {}

    def put(self, t, key, entry):
        self.table.setdefault(frames_of(t), {}).setdefault(key, []).append(entry)

    def board(self, t, name, **entry):
        self.put(t, "board", {"id": name, **entry})

    def steps(self):
        return [(frame / FPS, setup) for frame, setup in sorted(self.table.items())]


# ------------------------------------------------------------------ 1. «ПРОДАЮ ВОЗДУХ» (гл. 1, разд. 1)
def air_shots():
    """Кир за прилавком торгует воздухом: «Свежий воздух! Три рыбки за банку!» Тим: так он же везде и даром — и
    вдыхает полной грудью. Кир выбегает и зажимает ему рот: «Не дыши! Ты мне цену сбиваешь!» Тим выдыхает (Кира
    сдувает): Маркс писал — в воздухе нет труда, нет и стоимости (цена воздуха на табло падает до нуля). Кир не
    теряется: «Тогда продаю банки! Воздух — в подарок!»"""
    jar, jar2, stall = "Банка", "Банка2", "Прилавок"
    tim_x, kir_x, stall_x, out_x = 5800, 5880, 5880, 5815
    shelf = GROUND - 14                          # верх стойки прилавка: на нём стоят банки
    held = (5869, shelf - 2)                     # банка в лапке Кира — середина донышка
    nose = (tim_x + 7, GROUND - 21)
    mouth = (tim_x + 6, GROUND - 20)
    panels = Panels()
    panels.board(1.6, "shop", at=[px(5800), 35.4], cell=[50, 14], font=9, title="лавка Кира", head=["товар", "цена"],
                 cells=[["воздух", "3 рыбки"]])
    panels.board(10.45, "shop", set=[[0, 1, "0 рыбок"]], ink=[[0, 1, RED]])
    panels.board(12.75, "shop", cells=[["банка", "3 рыбки"]], ink=[])
    panels.board(13.8, "shop", cells=[["банка", "3 рыбки"], ["воздух", "в подарок"]], ink=[[1, 1, LIT]])

    def offer(t):
        """Кир потряхивает банкой: «Свежий воздух!»"""
        lift = round(1.5 * abs(math.sin(math.tau * 1.4 * (t - 0.1))), 2)
        return [place(jar, (held[0], held[1] - lift)),
                now(KIR, **reach(kir_x, -1, (held[0], held[1] - 6 - lift), BEHIND))]

    steps = [
        stage(kitty(TIM, tim_x, 1, mood=3),
              kitty(KIR, kir_x, -1, y=BEHIND, mood=1, arms=6, **reach(kir_x, -1, (held[0], held[1] - 6), BEHIND)),
              thing(stall, "stall", (stall_x, GROUND), w=36, h=13, high=46),
              thing(jar, "jar", held, face=-1),
              thing(jar2, "jar", (5893, shelf), face=-1)),
        *each(0.1, 2.8, offer),
        # «Так он же везде. И даром.» — и Тим вдыхает полной грудью.
        do(3.0, now(TIM, arms=7, hx=12, hy=-17, kx=-10, ky=-17)),
        do(4.3, now(TIM, arms=0)),
        do(4.5, now(TIM, mood=1)),
        do(5.15, spray("вдох", INHALE, nose, count=9, life=0.9, wide=18), to(TIM, 0.5, tall=1.07, wide=1.05),
           now(TIM, mood=4)),
        # «Не дыши! Ты мне цену сбиваешь!» — банку на прилавок, бегом к Тиму, лапкой — ему на рот.
        do(5.3, place(jar, (held[0], shelf)), now(KIR, arms=0, mood=2)),
        do(5.35, now(KIR, walk=1, gait=round(1.9 * 2.2, 3)), glide(KIR, (5862, GROUND), 0.2, even=True)),
        do(5.55, glide(KIR, (out_x, GROUND), 0.51, even=True)),
        do(6.06, now(KIR, walk=0, gait=0, mood=3, arms=6, **reach(out_x, -1, mouth)),
           now(TIM, mood=2, gx=1, gy=0), to(TIM, 0.25, wide=1.12, tall=1.04)),
        # Тим выдыхает — Кира сдувает назад, шёрстка дыбом.
        do(7.75, now(KIR, arms=0)),
        do(7.85, spray("выдох", BLOW, nose, count=10, life=0.8, wide=22, high=5),
           to(TIM, 0.25, wide=1.0, tall=1.0), now(TIM, mood=1, gx=0, gy=0),
           glide(KIR, (5828, GROUND), 0.3), now(KIR, puff=1.0, mood=2), to(KIR, 0.15, tilt=-10)),
        do(8.3, to(KIR, 0.6, puff=0.0, tilt=0.0), now(KIR, mood=3)),
        # «Маркс писал: в воздухе нет труда — нет и стоимости.» — цена воздуха на табло падает до нуля.
        do(8.05, now(TIM, mood=0)),
        do(9.0, now(TIM, arms=6, hx=8, hy=-25)),
        do(10.55, now(KIR, mood=5)),
        do(11.2, now(TIM, arms=0)),
    ]
    back, came = walk(KIR, 5828, 5862, 11.0, pace=1.2)
    steps += back + [
        do(came, now(KIR, walk=1, gait=1.9), glide(KIR, (kir_x, BEHIND), 0.36, even=True)),
        do(came + 0.36, now(KIR, walk=0, gait=0), turn(KIR, -1)),
        # «Тогда продаю банки! Воздух — в подарок!»
        do(12.35, now(KIR, arms=6, mood=1, **reach(kir_x, -1, (held[0], shelf - 7), BEHIND))),
        do(12.6, now(KIR, mood=6), to(KIR, 0.2, **reach(kir_x, -1, (held[0], shelf - 17), BEHIND)),
           glide(jar, (held[0], shelf - 10), 0.2)),
        do(13.0, spray("искры", SPARKS, (held[0], shelf - 18), count=8, life=0.9, wide=10, high=10)),
        do(13.9, now(TIM, mood=1)),
    ]
    say = [(0.10, "air_k1", KIR), (2.95, "air_t1", TIM), (5.45, "air_k2", KIR), (8.05, "air_t2", TIM),
           (12.3, "air_k3", KIR)]
    return [cut("air", 15.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.0, 2.0, 3.4, 4.8, 5.5, 5.75, 6.3, 7.2, 7.95, 8.6, 9.5, 10.7, 11.5, 12.2, 12.7, 13.2,
                       14.0, 14.9))]


# ------------------------------------------------------------------ 2. «ТАБУРЕТ ЗА СТО РЫБОК» (гл. 1, разд. 1)
def lazy_shots():
    """Кир продаёт кривую табуретку: «Три дня строгал! Отдам за сто рыбок!» Тим: Маркс писал — тогда ленивый был бы
    богаче всех. Кир сияет: «Вот! Я и есть богаче всех!» Тим: считают обычное время — час (на табло «3 дня»
    зачёркнуто). Кир садится на табуретку показать, какая она крепкая, — та разваливается. «Зато мой — разборный!»"""
    stool = "Табуретка"
    tim_x, kir_x, stool_x = 5806, 5868, 5850
    seat = (5852, GROUND - 11)
    panels = Panels()
    panels.board(0.7, "t", at=[px(5850), 35.6], cell=[40, 14], font=9, side=["Кир", "обычно"], head=["строгал"],
                 cells=[["3 дня"]])
    panels.board(11.0, "t", cells=[["3 дня"], ["1 час"]])
    panels.board(12.0, "t", strike=[0], ink=[[1, 0, LIT]])
    steps = [
        stage(kitty(TIM, tim_x, 1, mood=1),
              thing(stool, "stool", (stool_x, GROUND), price=100, wobble=0.5),
              kitty(KIR, kir_x, -1, mood=1, arms=6, hx=12, hy=-17)),
    ]
    # «Три дня строгал! Отдам за сто рыбок!» — Кир хлопает по сиденью, табуретка шатается.
    for t in (0.35, 0.65, 0.95):
        steps += [do(t, to(KIR, 0.08, hy=-12.5), to(stool, 0.1, wobble=1.0)), do(t + 0.13, to(KIR, 0.1, hy=-17))]
    steps += [
        do(1.3, to(stool, 0.8, wobble=0.5)),
        do(2.6, now(KIR, arms=0)),
        # «Маркс писал: тогда ленивый был бы богаче всех.»
        do(2.85, now(TIM, mood=3)),
        do(2.9, now(TIM, arms=6, hx=8, hy=-25)),
        do(4.2, now(TIM, arms=0)),
        do(4.4, now(KIR, mood=4)),
        do(5.7, now(KIR, mood=6), spray("искры", SPARKS, (kir_x, GROUND - 34), count=8, life=0.8, wide=12, high=10)),
        # «Вот! Я и есть богаче всех!» — ура, и лапка на груди.
        do(7.15, now(KIR, **CHEER)), *hop(KIR, 7.15, 5),
        do(7.8, now(KIR, arms=6, hx=5, hy=-15)),
        do(9.3, now(KIR, arms=0)),
        # «Но считают обычное время — час!» — Тим показывает на табло.
        do(9.65, now(TIM, mood=3)),
        do(10.8, now(TIM, arms=6, **aim(tim_x, 1, (5850, 590)))),
        do(11.2, now(KIR, mood=3)),
        do(12.2, now(TIM, arms=0)),
        # Кир прыгает на табуретку — и та разваливается.
        do(12.35, now(KIR, mood=1)),
        *arc(KIR, (kir_x, GROUND), seat, 12.35, 0.25, 10),
        do(12.6, now(KIR, sit=1)),
        do(12.7, to(stool, 0.25, broken=1.0), now(KIR, mood=2, gx=0, gy=1),
           spray("пыль", DUST, (stool_x, GROUND - 4), count=10, life=0.6, wide=16, high=8), shake(2, 0.25)),
        *tumble(KIR, seat, (seat[0], GROUND), 12.7, 0.2, 0),
        do(13.0, to(stool, 0.6, rest=1.0)),
        do(13.3, now(TIM, mood=5)),
        # «Зато мой — разборный!» — и лапкой на кучку досок.
        do(13.4, now(KIR, sit=0, mood=1, gx=0, gy=0)),
    ]
    aside, came = walk(KIR, seat[0], 5864, 13.4)
    steps += aside + [
        do(came, turn(KIR, -1), now(KIR, mood=6)),
        do(13.85, now(KIR, arms=6, **reach(5864, -1, (5854, GROUND - 8)))),
    ]
    say = [(0.10, "lazy_k1", KIR), (2.85, "lazy_t1", TIM), (7.1, "lazy_k2", KIR), (9.65, "lazy_t2", TIM),
           (13.05, "lazy_k3", KIR)]
    return [cut("lazy", 15.15, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.4, 1.2, 3.5, 4.8, 6.0, 7.3, 8.5, 10.0, 11.2, 12.3, 12.5, 12.65, 12.85, 13.2, 13.6, 14.0,
                       15.0))]


# ------------------------------------------------------------------ 3. «СТОЛ ВСТАЛ НА ГОЛОВУ» (гл. 1, разд. 4)
def table_shots():
    """Кир вешает на стол ценник — и стол встаёт на голову и пускается в пляс. Тим: Маркс так и писал — стал товаром
    и встал на голову! Кир проверяет: снял ценник — стоит, повесил — пляшет (табло). «А если на себя повесить?..» —
    и сам переворачивается вверх лапками. Тим снимает с него ценник: «Кир! Ты же бесценный!»"""
    table, tag = "Стол", "Ценник"
    tim_x, table_x, kir_x, perch_x = 5806, 5845, 5861, 5876
    hook = (table_x, GROUND - 9)                 # ценник под столешницей стоящего стола
    under = (table_x, GROUND - 3)                # …и стола вверх ножками
    held = (kir_x - 8, GROUND - 18)              # ценник в лапке Кира
    panels = Panels()
    panels.board(5.55, "p", at=[px(5849), 35.4], cell=[52, 14], font=9, side=["с ценником", "без ценника", "Кир"],
                 cells=[["пляшет"], ["стоит"]], row=1)
    panels.board(7.1, "p", row=0)
    panels.board(8.1, "p", cells=[["пляшет"], ["стоит"], ["?"]], row=-1)
    panels.board(9.4, "p", set=[[2, 0, "пляшет"]], ink=[[2, 0, RED]])
    panels.board(10.6, "p", set=[[2, 0, "бесценный"]], ink=[[2, 0, LIT]])

    def flip(t0, up, sec=0.4):
        """Стол подлетает и делает пол-оборота: up — на голову, иначе обратно на ножки."""
        def make(t):
            k = min(1.0, max(0.0, (t - t0) / sec))
            turned = 180 * (smooth(k) if up else 1 - smooth(k))
            return [now(table, lift=round(14 * math.sin(math.pi * k), 2), spin=round(turned, 1))]
        return each(t0, t0 + sec, make)

    def somersault(t0, up, carry, sec=0.3):
        """Кир переворачивается вверх лапками (up) или обратно; carry — ценник на ошейнике крутится с ним."""
        def make(t):
            k = smooth((t - t0) / sec)
            spin = 180 * (k if up else 1 - k)
            high = 9 * (k if up else 1 - k)
            orders = [now(KIR, spin=round(spin, 1), hop=round(high, 2))]
            if carry:
                orders.append(place(tag, neck(perch_x, -1, spin, high), spin=round(-spin, 1)))
            return orders
        return each(t0, t0 + sec, make)

    def unhook(t):
        """Кир снимает ценник со стола вверх ножками: стол замирает и встаёт обратно."""
        return [do(t, now(KIR, arms=6, **reach(kir_x, -1, under))),
                do(t + 0.1, now(table, price=0, dance=0.0), thing(tag, "tag", under, cord=1, price=10, spin=180)),
                *flip(t + 0.1, False),
                do(t + 0.15, to(KIR, 0.3, **reach(kir_x, -1, held)), glide(tag, held, 0.3), to(tag, 0.3, spin=0))]

    def rehang(t):
        """Ценник — под столешницу: стол подлетает, встаёт на голову и пляшет."""
        return [do(t, now(KIR, arms=6), to(KIR, 0.25, **reach(kir_x, -1, hook)), glide(tag, hook, 0.25)),
                do(t + 0.3, gone(tag), now(table, price=10), now(KIR, arms=0)),
                *flip(t + 0.5, True),
                do(t + 0.9, now(table, dance=1.0))]

    steps = [
        stage(thing(table, "table", (table_x, GROUND)),
              kitty(KIR, kir_x, -1, mood=1, arms=6, **reach(kir_x, -1, held)),
              kitty(TIM, tim_x, 1, mood=1),
              thing(tag, "tag", held, cord=1, price=10)),
        # «Продаю стол!» — ценник под столешницу, и стол встаёт на голову.
        *rehang(0.45),
        do(1.0, now(KIR, mood=2), now(TIM, mood=2)),
        do(1.6, now(KIR, mood=6)),
        do(2.5, now(TIM, mood=1)),
        *[do(t, spray("нотки", NOTES, (table_x, GROUND - 22), count=3, life=1.0, wide=10, high=12))
          for t in (1.4, 2.4, 3.4, 7.6)],
        # «Маркс так и писал: стал товаром — и встал на голову!»
        do(4.0, now(TIM, arms=6, hx=14, hy=-16)),
        do(5.0, now(TIM, arms=0)),
        # «Снял ценник — стоит. Повесил — пляшет!»
        *unhook(5.35),
        *rehang(6.5),
        # «А если на себя повесить?..» — ценник на ошейник, и Кир сам встаёт на голову.
        *unhook(7.95),
    ]
    aside, came = walk(KIR, kir_x, perch_x, 8.45)
    steps += aside + [
        do(8.45, glide(tag, (perch_x + 8, held[1]), came - 8.45, even=True)),
        do(came, turn(KIR, -1), place(tag, (perch_x - 8, held[1]))),
        do(8.95, place(tag, neck(perch_x, -1)), now(KIR, arms=0, mood=1)),
        *somersault(9.15, True, True),
        do(9.45, now(KIR, walk=1, gait=2.4, mood=6)),
    ]
    # «Кир! Ты же бесценный!» — Тим бежит и снимает с него ценник.
    run, came = walk(TIM, tim_x, 5866, 9.5, pace=1.6)
    knot = neck(perch_x, -1, 180, 9)
    tossed = (5868, GROUND - 34)                 # откуда Тим бросает ценник: над макушкой
    steps += run + [
        do(9.45, now(TIM, mood=2)),
        do(10.45, now(TIM, arms=6, **reach(5866, 1, knot)), place(tag, knot, spin=0)),
        do(10.5, now(KIR, walk=0, gait=0)),
        *somersault(10.5, False, False, 0.35),
        # Ценник — прочь, за кадр: через плечо и ниже табло.
        do(10.6, to(TIM, 0.12, hx=3, hy=-27), glide(tag, tossed, 0.12)),
        *arc(tag, tossed, (5765, GROUND - 24), 10.72, 0.43, 12, spin=-720),
        do(10.9, now(KIR, mood=6), now(TIM, mood=1),
           spray("сердечки", HEARTS, (perch_x, GROUND - 32), count=5, life=1.0, wide=8, high=14)),
        # Обнимашки.
        do(11.0, now(TIM, arms=6, hx=14, hy=-15), now(KIR, arms=6, hx=12, hy=-14, mood=4),
           spray("мур", PURR, (perch_x + 6, GROUND - 20), count=3, life=0.9)),
    ]
    say = [(0.10, "table_k1", KIR), (1.25, "table_t1", TIM), (5.3, "table_k2", KIR), (7.95, "table_k3", KIR),
           (9.45, "table_t2", TIM)]
    return [cut("table", 12.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.6, 1.1, 1.5, 2.6, 4.3, 5.4, 5.9, 6.7, 7.1, 7.6, 8.2, 8.7, 9.05, 9.3, 9.7, 10.4, 10.6,
                       11.0, 11.9))]


# ------------------------------------------------------------------ 4. «СЪЕЛ ДЕНЬГИ» (гл. 1, разд. 3; гл. 3)
def fish_shots():
    """Кир за прилавком считает: яблоко — это три молока, или два яйца… Тим: Маркс писал — всё удобно мерить одним
    товаром, у него это золото — и кладёт на прилавок рыбку: на табло цены в рыбках. Кир: «А мы возьмём рыбку!» —
    и откусывает от неё. «Кир! Это же деньги!» — «Деньги — тоже товар! Ням.»"""
    fish, stall = "Рыбка", "Прилавок"
    goods = [("Яблоко", APPLE, 5872), ("Молоко", MILK, 5880), ("Яйцо", EGG, 5888)]
    tim_x, kir_x, stall_x, near_x, home_x = 5814, 5892, 5878, 5848, 5818
    shelf = GROUND - 14
    lay = (5862, shelf - 3)                      # рыбка на прилавке (середина)
    snack = (5880, BEHIND - 19)                  # рыбка у рта Кира: голова — к ротику
    panels = Panels()
    # Товары — строками, а «обмен» и «в рыбках» — столбцами: так табло уже и не выходит за рабочее поле.
    panels.board(0.25, "x", at=[px(5831), 34.7], cell=[34, 14], font=9, side=["яблоко", "молоко", "яйцо"],
                 head=["обмен", "в рыбках"], cells=[[1, ""], ["", ""], ["", ""]])
    panels.board(1.05, "x", set=[[1, 0, 3]])
    panels.board(2.9, "x", set=[[2, 0, 2]])
    panels.board(6.5, "x", cells=[[1, 6], [3, 2], [2, 3]])     # яблоко — 6 рыбок, молоко — 2, яйцо — 3: 6 = 3 × 2 = 2 × 3
    panels.board(13.55, "x", cross=[1])      # цены зачёркнуты: деньги съедены. Цифры тёмные — видны на кресте

    def bounce(name, what, t):
        """Кир называет товар — тот подпрыгивает на прилавке."""
        return [do(t, to(name, 0.1, sink=SINK[what] - 4)), do(t + 0.1, to(name, 0.14, sink=SINK[what]))]

    steps = [
        stage(thing(fish, "meal", (tim_x + 9, GROUND - 14)),
              kitty(TIM, tim_x, 1, mood=1, arms=6, hx=9, hy=-14),
              kitty(KIR, kir_x, -1, y=BEHIND, mood=1),
              thing(stall, "stall", (stall_x, GROUND), w=44, h=13, high=46),
              *[item(name, what, (x, shelf), zoom=0.75) for name, what, x in goods]),
    ]
    # «Яблоко — это три молока. Или два яйца…» — Кир показывает лапкой, товары подпрыгивают.
    for (name, what, x), t in zip(goods, (0.2, 1.05, 2.75)):
        steps += [do(t - 0.1, now(KIR, arms=6, **aim(kir_x, -1, (x, shelf - 5), BEHIND)))] + bounce(name, what, t)
    steps += [do(3.7, now(KIR, arms=0, mood=3))]
    # «Маркс писал: всё удобно мерить одним товаром. У него — золото.» — Тим кладёт на прилавок рыбку.
    there, came = walk(TIM, tim_x, near_x, 5.5)
    steps += there + [
        do(4.05, now(TIM, mood=0)),
        do(5.5, glide(fish, (near_x + 9, GROUND - 14), came - 5.5, even=True)),
        do(came + 0.04, to(TIM, 0.2, **reach(near_x, 1, lay)), glide(fish, lay, 0.2)),
        do(came + 0.25, gone(fish), thing(fish, "meal", lay)),      # на прилавке — поверх стойки
        do(came + 0.35, now(TIM, arms=0, mood=1)),
        do(7.0, now(KIR, mood=6)),
    ]
    back, came = walk(TIM, near_x, home_x, came + 0.4)
    steps += back + [do(came, turn(TIM, 1))]
    # «А мы возьмём рыбку!» — Кир хватает рыбку и тянет ко рту.
    steps += [
        do(9.15, glide(KIR, (5876, BEHIND), 0.25)),
        do(9.4, now(KIR, arms=6, **reach(5876, -1, lay, BEHIND))),
        do(9.6, to(KIR, 0.15, **reach(5876, -1, (lay[0], snack[1]), BEHIND)), glide(fish, (lay[0], snack[1]), 0.15)),
        do(9.75, glide(KIR, (kir_x, BEHIND), 0.3), glide(fish, snack, 0.3)),
        # «Кир! Это же деньги!» — ам!
        do(10.4, gone(fish), thing(fish, "meal", snack)),
        do(10.45, now(fish, bite=1), now(KIR, gape=1, mood=4), now(TIM, mood=2, gx=1, gy=0),
           spray("ах", BANG, (home_x + 2, GROUND - 38), count=1, life=0.7)),
        *hop(TIM, 10.45, 4),
        do(10.62, now(KIR, gape=0)),
        do(11.0, now(KIR, mood=1)),
        # «Деньги — тоже товар! Ням.»
        do(13.0, now(TIM, mood=5, gx=0, gy=0)),
        do(13.5, now(fish, bite=2)),
        do(13.6, now(KIR, mood=4), spray("сердечки", HEARTS, (kir_x - 2, BEHIND - 34), count=5, life=1.0, wide=8,
                                         high=12)),
    ]
    say = [(0.10, "fish_k1", KIR), (4.05, "fish_t1", TIM), (9.1, "fish_k2", KIR), (10.35, "fish_t2", TIM),
           (12.35, "fish_k3", KIR)]
    return [cut("fish", 14.4, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.3, 1.1, 2.85, 3.9, 5.0, 6.0, 6.4, 6.9, 8.0, 9.3, 9.5, 9.7, 10.2, 10.5, 11.5, 13.1, 13.6,
                       14.3))]


# ------------------------------------------------------------------ 5. «ТОВАРЫ, ШАГОМ МАРШ!» (гл. 2)
def walk_shots():
    """Кир командует товарам: «Товары! На ярмарку — шагом марш! Левой! Левой!» Яблоко, молоко, яйцо и хлеб только
    покачиваются. Тим: Маркс писал — товары не могут сами пойти на рынок (табло: ног нет ни у кого). Кир: «Поздравляю!
    Ты теперь товаровладелец!» — и всё летит Тиму на голову. «На ярмарку — шагом марш!» — Тим уходит с башенкой."""
    zoom = 0.85
    goods = [("Яблоко", APPLE, 5838), ("Молоко", MILK, 5852), ("Яйцо", EGG, 5866), ("Хлеб", BREAD, 5880)]
    kind = {name: what for name, what, _ in goods}
    tim_x, kir_x, gone_x = 5806, 5900, 5750
    crown = GROUND - 29                          # макушка Тима: сюда ложится первый товар
    pile = ["Хлеб", "Яйцо", "Молоко", "Яблоко"]  # снизу вверх
    bottoms, y = {}, crown
    for name in pile:
        bottoms[name] = round(y, 2)
        y -= TALL[kind[name]] * zoom
    panels = Panels()
    panels.board(6.4, "n", at=[px(5862), 34.3], cell=[34, 12], font=9,
                 side=["яблоко", "молоко", "яйцо", "хлеб", "Тим"], head=["ноги"], cells=[["нет"]] * 4,
                 ink=[[r, 0, RED] for r in range(4)], grow=1.2)
    panels.board(10.2, "n", cells=[["нет"]] * 4 + [["есть!"]], ink=[[r, 0, RED] for r in range(4)] + [[4, 0, LIT]])

    def wiggle(name, t):
        """Товар качается на месте — пытается шагнуть."""
        return [do(t, to(name, 0.08, spin=12)), do(t + 0.1, to(name, 0.1, spin=-10)), do(t + 0.22, to(name, 0.1, spin=0))]

    steps = [
        stage(*[item(name, what, (x, GROUND), zoom=zoom) for name, what, x in goods],
              kitty(TIM, tim_x, 1, mood=1),
              kitty(KIR, kir_x, -1, mood=1)),
        # «Товары! На ярмарку — шагом марш!»
        do(0.1, now(KIR, arms=6, hx=6, hy=-27)),
        do(1.1, now(KIR, arms=6, hx=14, hy=-18)),
        do(2.6, now(KIR, arms=0)),
        # «Левой! Левой!..» — Кир марширует на месте, товары только качаются.
        do(2.95, now(KIR, walk=1, gait=1.6, mood=6)),
        do(4.6, now(KIR, walk=0, gait=0, mood=3)),
        do(3.0, now(TIM, mood=3)),
    ]
    for t in (3.0, 4.05):
        for k, (name, _, _) in enumerate(goods):
            steps += wiggle(name, t + 0.05 * k)
    steps += [
        # «Маркс писал: товары не могут сами пойти на рынок.»
        do(4.85, now(TIM, mood=0)),
        do(5.0, now(TIM, arms=6, hx=8, hy=-25)),
        do(6.3, now(TIM, arms=0)),
        do(7.2, now(KIR, mood=5)),
    ]
    # «Поздравляю! Ты теперь товаровладелец!» — Кир подбрасывает товары Тиму на голову.
    stack_x = tim_x + 1
    plan = [("Хлеб", 5892, 9.9), ("Яйцо", 5878, 10.3), ("Молоко", 5864, 10.65), ("Яблоко", 5850, 11.0)]
    x_from = kir_x
    walk_at = 9.45
    for name, stand_x, toss in plan:
        moved, came = walk(KIR, x_from, stand_x, walk_at)
        spot_x = dict((n, x) for n, _, x in goods)[name]
        land = toss + 0.35
        steps += moved + [
            do(toss - 0.12, now(KIR, arms=6, **aim(stand_x, -1, (spot_x, GROUND - 4)))),
            do(toss, now(KIR, arms=6, **THROW)),
            *arc(name, (spot_x, GROUND), (stack_x, bottoms[name]), toss, 0.35, 24, spin=360),
            do(land, to(TIM, 0.06, tall=0.93)),
            do(land + 0.07, to(TIM, 0.12, tall=1.0)),
        ]
        x_from, walk_at = stand_x, toss + 0.05
    steps += [
        do(9.15, now(KIR, mood=1)),
        do(9.9, now(TIM, mood=2, gx=0, gy=-1)),
        do(10.8, now(TIM, mood=5, gx=0, gy=0)),
        do(11.3, now(KIR, arms=0, mood=6)),
        # «На ярмарку — шагом марш!» — Тим уходит с башенкой из товаров.
        do(11.6, now(KIR, arms=6, **aim(5850, -1, (5780, 640)), walk=1, gait=1.6)),
        do(11.9, turn(TIM, -1)),
    ]
    way, came = walk(TIM, tim_x, gone_x, 12.0, pace=0.8)
    steps += way
    after, _ = walk(KIR, 5850, 5772, 12.35, pace=1.15)      # …и Кир марширует следом
    steps += after

    def carry(t):
        k = min(1.0, (t - 12.0) / (came - 12.0))
        x = tim_x + (gone_x - tim_x) * k - 1
        orders = []
        for i, name in enumerate(pile):
            sway = (i + 1) * 0.9 * math.sin(math.tau * 1.6 * (t - 12.0))
            orders.append(place(name, (x + sway, bottoms[name]), spin=round(sway * 3, 1)))
        return orders

    steps += [do(11.9, *[place(name, (tim_x - 1, bottoms[name])) for name in pile])]
    steps += each(12.0, min(came, 13.99), carry)
    say = [(0.10, "walk_k1", KIR), (2.95, "walk_k2", KIR), (4.85, "walk_t1", TIM), (9.15, "walk_k3", KIR),
           (11.6, "walk_k4", KIR)]
    return [cut("walk", 14.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.3, 3.05, 3.15, 4.1, 5.5, 6.6, 7.8, 9.8, 10.1, 10.45, 10.8, 11.2, 11.5, 12.2, 12.9, 13.5,
                       13.95))]


# ------------------------------------------------------------------ 6. «ДЕНЬГИ — ТОВАР — ДЕНЬГИ» (гл. 4)
def formula_shots():
    """Кир покупает у Тима яблоко за две рыбки — и тут же продаёт обратно за две. «И зачем?» — «По Марксу! Деньги —
    товар — деньги!» Тим: Маркс писал — менять две рыбки на те же две нелепо. Кир: «Тогда купи его у меня за три!» —
    Тим платит три. «Погоди… Эта лишняя рыбка — моя?!»"""
    apple = "Яблоко"
    tim_x, kir_x = 5808, 5868
    tim_paw, kir_paw = (tim_x + 9, GROUND - 14), (kir_x - 9, GROUND - 14)
    tim_apple, kir_apple = (tim_paw[0], tim_paw[1] + 6), (kir_paw[0], kir_paw[1] + 6)   # середина низа яблока
    mine = [(5826, 669), (5827, 665), (5825, 661)]   # горка рыбок Тима (середины), снизу вверх
    his = [(5850, 669), (5849, 665), (5851, 661)]    # горка Кира
    f1, f2, f3 = "Рыбка1", "Рыбка2", "Рыбка3"
    panels = Panels()
    panels.board(4.9, "d", at=[px(5796), 35.4], cell=[36, 14], font=8, title="деньги — товар — деньги",
                 head=["Д", "Т", "Д"], cells=[["2 рыбки", "яблоко", "2 рыбки"]])
    panels.board(9.6, "d", ink=[[0, 0, RED], [0, 2, RED]])
    panels.board(12.0, "d", head=["Д", "Т", "Д′"], cells=[["2 рыбки", "яблоко", "3 рыбки"]], ink=[[0, 2, LIT]])

    def toss(t, fish, src, dst):
        return arc(fish, src, dst, t, 0.45, 16, spin=360)

    def apple_to(t, src, dst, sec=0.35):
        return arc(apple, src, dst, t, sec, 14)

    steps = [
        stage(thing(f1, "fish", mine[0], spin=-8),
              thing(f2, "fish", his[1], face=-1, spin=10),
              thing(f3, "fish", his[0], spin=-6),
              kitty(TIM, tim_x, 1, mood=1, arms=6, **reach(tim_x, 1, tim_paw)),
              kitty(KIR, kir_x, -1, mood=1),
              item(apple, APPLE, tim_apple, zoom=0.8)),
        # «Купил яблоко за две рыбки — и продал за две!»
        do(0.3, now(KIR, arms=6, hx=12, hy=-14)),
        *toss(0.35, f2, his[1], mine[1]), *toss(0.5, f3, his[0], mine[2]),
        do(0.6, now(TIM, arms=0)), *apple_to(0.6, tim_apple, kir_apple),
        do(0.95, now(KIR, arms=6, **reach(kir_x, -1, kir_paw))),
        do(1.6, now(KIR, arms=0)), *apple_to(1.6, kir_apple, tim_apple),
        do(1.75, now(TIM, arms=6, hx=12, hy=-14)),
        *toss(1.75, f3, mine[2], his[0]), *toss(1.9, f2, mine[1], his[1]),
        do(2.0, now(TIM, **reach(tim_x, 1, tim_paw))),
        # «И зачем?»
        do(2.85, now(TIM, mood=3)),
        # «По Марксу! Деньги — товар — деньги!»
        do(3.85, now(KIR, mood=6)),
        do(4.95, now(KIR, **CHEER)), *hop(KIR, 4.95, 4),
        do(6.2, now(KIR, arms=0, mood=1)),
        # «Маркс писал: менять две рыбки на те же две — нелепо.» — Тим поднимает яблоко.
        do(6.4, now(TIM, mood=0)),
        do(6.5, to(TIM, 0.3, hx=10, hy=-22), glide(apple, (tim_x + 10, GROUND - 16), 0.3)),
        do(8.0, to(TIM, 0.3, **reach(tim_x, 1, tim_paw)), glide(apple, tim_apple, 0.3)),
        do(9.6, now(TIM, mood=3)),
        # «Тогда купи его у меня за три!» — снова за две… и обратно за три.
        do(10.45, now(KIR, arms=6, hx=12, hy=-14, mood=1)),
        *toss(10.5, f2, his[1], mine[1]), *toss(10.62, f3, his[0], mine[2]),
        do(10.6, now(TIM, arms=0)), *apple_to(10.6, tim_apple, kir_apple, 0.3),
        do(10.9, now(KIR, **reach(kir_x, -1, kir_paw))),
        do(11.0, now(KIR, mood=6), to(KIR, 0.2, hx=12, hy=-18), glide(apple, (kir_x - 12, GROUND - 12), 0.2)),
        do(11.2, now(TIM, mood=4)),
        do(11.35, now(TIM, arms=6, hx=12, hy=-14)),
        *toss(11.4, f3, mine[2], his[0]), *toss(11.55, f2, mine[1], his[1]), *toss(11.7, f1, mine[0], his[2]),
        do(11.9, now(KIR, arms=0)), *apple_to(11.9, (kir_x - 12, GROUND - 12), tim_apple, 0.3),
        do(12.2, now(TIM, **reach(tim_x, 1, tim_paw))),
        # «Погоди… Эта лишняя рыбка — моя?!»
        do(12.5, now(TIM, mood=3, gx=1, gy=1)),
        do(13.4, turn(KIR, 1), now(KIR, mood=4),
           spray("нотки", NOTES, (kir_x + 4, GROUND - 32), count=3, life=1.2, wide=8, high=12)),
        do(14.25, now(TIM, mood=2, gx=1, gy=0), spray("ах", BANG, (tim_x + 2, GROUND - 38), count=1, life=0.7)),
        *hop(TIM, 14.25, 4),
        do(14.25, glide(apple, (tim_apple[0], tim_apple[1] - 4), 0.108)),
        do(14.37, glide(apple, tim_apple, 0.12)),
    ]
    say = [(0.10, "dmd_k1", KIR), (2.85, "dmd_t1", TIM), (3.85, "dmd_k2", KIR), (6.4, "dmd_t2", TIM),
           (10.5, "dmd_k3", KIR), (12.5, "dmd_t3", TIM)]
    return [cut("formula", 15.1, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.55, 0.9, 1.8, 2.3, 3.0, 5.2, 7.0, 9.8, 10.7, 11.1, 11.5, 11.8, 12.3, 13.0, 13.6, 14.4,
                       15.0))]


# ------------------------------------------------------------------ 7. «СТРОЮ КАК ПЧЕЛА» (гл. 5)
PLANKS, ROOF, DOOR, DOOR_OPEN, GLASS, AIR = T["PLANKS"], T["ROOF"], T["DOOR"], T["DOOR_OPEN"], T["GLASS"], T["AIR"]


def bee_shots():
    """Кир строит домик без плана: «Строю без плана — как пчела!» Тим: Маркс писал — даже самый плохой архитектор
    сначала строит в голове. Над Тимом светится чертёж, он строит по нему — с окном и дверью. Кир изображает пчелу
    («Бз-з…»), вокруг его домика кружит настоящая пчела, а Кир стучит в стенку: «Тим! А где дверь?!» Тим входит в
    свой домик через дверь и машет."""
    plan, bee = "Чертёж", "Пчела"
    tim_x, kir_x, home_x = 5864, 5896, 5816
    hut = [(0.25, 369, 41, PLANKS, 1, (10, -8)), (0.5, 369, 40, PLANKS, 1, (10, -22)), (0.75, 369, 39, ROOF, 1, (6, -26)),
           (1.0, 368, 39, ROOF, 1, (2, -27)), (1.25, 367, 39, ROOF, -1, (6, -26)), (1.55, 367, 40, PLANKS, -1, (10, -22)),
           (1.85, 367, 41, PLANKS, -1, (10, -8))]
    house = [(5.75, 362, 41, PLANKS), (5.9, 362, 40, GLASS), (6.05, 364, 41, DOOR), (6.2, 364, 40, DOOR),
             (6.35, 361, 39, ROOF), (6.4, 362, 39, ROOF), (6.45, 363, 39, ROOF), (6.5, 364, 39, ROOF),
             (6.55, 365, 39, ROOF)]
    panels = Panels()
    panels.board(3.0, "b", at=[px(5823), 35.6], cell=[40, 14], font=9, side=["план", "дверь"], head=["Тим", "Кир"],
                 cells=[["", "нет"]], ink=[[0, 1, RED]])
    panels.board(6.0, "b", set=[[0, 0, "в голове"]], ink=[[0, 0, LIT], [0, 1, RED]])
    panels.board(9.6, "b", cells=[["в голове", "нет"], ["есть", "нет"]],
                 ink=[[0, 0, LIT], [0, 1, RED], [1, 0, LIT], [1, 1, RED]])

    def cell_mid(x, y):
        return (x * 16 + 8, y * 16 + 8)

    steps = [
        stage(kitty(TIM, tim_x, 1, depth="back", mood=1),
              kitty(KIR, kir_x, -1, depth="back", mood=1),
              {**thing(plan, "plan", (0, 0), lit=0.0), "plan": [[361, 39, 365, 39], [362, 40, 362, 41], [364, 40, 364, 41]]},
              thing(bee, "bee", (5940, 600), face=-1, hide=1)),
    ]
    # «Строю без плана — как пчела!» — Кир ставит доски вокруг себя как попало.
    for t, x, y, block, face, (hx, hy) in hut:
        steps.append(do(t, turn(KIR, face), now(KIR, arms=6, hx=hx, hy=hy),
                        spray("пыль", DUST, cell_mid(x, y), count=5, life=0.45, wide=8, high=6)))
        steps.append((t, tiles((x, y, block))))
    steps += [
        do(2.1, now(KIR, arms=0, mood=6)),
        # «Маркс писал: даже самый плохой архитектор сначала строит в голове.» — чертёж Тима, и он строит по нему.
        do(2.3, now(TIM, mood=0)),
        do(3.9, to(plan, 0.4, lit=1.0)),
        do(4.0, now(TIM, mood=4, arms=6, hx=3, hy=-28)),
        do(5.2, now(TIM, arms=0, mood=1)),
        do(5.6, turn(TIM, -1)),
    ]
    for t, x, y, block in house:
        gesture = aim(tim_x, -1, cell_mid(x, y))
        steps.append(do(t, now(TIM, arms=6, **gesture),
                        spray("пыль", DUST, cell_mid(x, y), count=4, life=0.4, wide=7, high=5)))
        steps.append((t, tiles((x, y, block))))
    steps += [
        do(6.7, now(TIM, arms=0, mood=1), turn(TIM, 1)),
        do(6.8, to(plan, 0.4, lit=0.0)),
    ]

    # «Бз-з… Тим! А где дверь?!» — Кир машет лапками, как пчела; настоящая пчела кружит у его крыши.
    def flight(t):
        k = (t - 7.0) / 1.6
        ring = (5896, 628)
        if k < 0.2:
            s = smooth(k / 0.2)
            first = (ring[0] + 22, ring[1])
            x, y = 5940 + (first[0] - 5940) * s, 600 + (first[1] - 600) * s
        elif k < 0.85:
            a = math.tau * 1.5 * (k - 0.2) / 0.65
            x, y = ring[0] + 22 * math.cos(a), ring[1] - 9 * math.sin(a)
        else:
            s = smooth((k - 0.85) / 0.15)
            last = (ring[0] + 22 * math.cos(math.tau * 1.5), ring[1] - 9 * math.sin(math.tau * 1.5))
            x, y = last[0] + (5945 - last[0]) * s, last[1] + (560 - last[1]) * s
        return (x, y)

    def buzz(t):
        x, y = flight(t)
        x2, _ = flight(t + 1 / FPS)
        return [place(bee, (x, y), hide=0), turn(bee, 1 if x2 >= x else -1)]

    steps += each(7.0, 8.6, buzz) + [do(8.62, now(bee, hide=1))]
    steps += [do(7.35, now(KIR, mood=4))]
    for k in range(8):
        t = 7.35 + k * 0.08
        up = -24 if k % 2 == 0 else -19
        steps.append(do(t, now(KIR, arms=7, hx=10, hy=up, kx=-8, ky=up)))
    steps += [
        do(8.0, now(KIR, arms=0, mood=0)),
        do(8.2, turn(KIR, 1)),
        do(8.4, turn(KIR, -1)),
    ]
    for t in (8.6, 8.85, 9.1):
        steps += [do(t, now(KIR, arms=6, hx=7, hy=-20, mood=2),
                     spray("звон", RING, (kir_x - 8, 652), count=2, life=0.4)),
                  do(t + 0.12, now(KIR, hx=4, hy=-18))]
    steps += [
        do(9.3, now(KIR, arms=0)),
        do(9.52, now(KIR, mood=5), spray("пот", SWEAT, (kir_x, GROUND - 30), count=4, life=0.7, wide=8, high=8)),
        # Тим открывает дверь своего домика, входит и машет.
        (10.35, tiles((364, 40, DOOR_OPEN), (364, 41, DOOR_OPEN))),
    ]
    inside, came = walk(TIM, tim_x, home_x, 10.45, pace=1.5)
    steps += inside + [
        (11.3, tiles((364, 40, DOOR), (364, 41, DOOR))),
        do(11.35, turn(TIM, 1), now(TIM, arms=6, hx=8, hy=-26, mood=1)),
        do(11.5, to(TIM, 0.12, hx=11)),
        do(11.62, to(TIM, 0.12, hx=8)),
    ]
    say = [(0.10, "bee_k1", KIR), (2.3, "bee_t1", TIM), (7.35, "bee_k2", KIR)]
    return [cut("bee", 11.8, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.6, 1.1, 1.9, 2.5, 3.5, 4.3, 5.8, 6.1, 6.6, 7.2, 7.6, 8.1, 8.65, 9.6, 10.5, 11.0, 11.4,
                       11.75))]


# ------------------------------------------------------------------ 8. «РАБОЧИЙ ДЕНЬ КОТИКА» (гл. 8)
def day_shots():
    """Тим: Маркс писал — часть суток уходит на сон, еду и мытьё. Кир просыпается на лежанке и считает: котики спят
    шестнадцать часов, ещё поесть, умыться, погладиться (табло: из 24 часов на работу остаётся 5 минут). Кир кладёт
    в ящик одну рыбку: «Всё! Смена кончилась!» — и снова спать."""
    bed, meal, work, crate = "Лежанка", "Обед", "Работа", "Ящик"
    tim_x, kir_x, pet_x, desk_x = 5810, 5856, 5841, 5876
    nap = GROUND - 3                             # Кир сидит на подушке лежанки
    panels = Panels()
    panels.board(0.3, "w", at=[px(5848), 34.2], cell=[52, 12], font=9, title="рабочий день",
                 side=["сутки", "сон", "еда", "умыться", "гладят", "работа"], cells=[["24 ч"]])
    rows = [["24 ч"]]
    for t, value in ((6.6, "–16 ч"), (7.6, "–3 ч"), (8.8, "–2 ч"), (9.8, "–2 ч 55 мин"), (11.4, "5 мин")):
        rows = rows + [[value]]
        panels.board(t, "w", cells=rows, **({"ink": [[5, 0, LIT]]} if value == "5 мин" else {}))
    steps = [
        stage(item(bed, CAT_BED, (kir_x, GROUND), zoom=1.2),
              thing(crate, "crate", (5900, GROUND), w=14, h=12),
              kitty(KIR, kir_x, -1, y=nap, sit=1, mood=4),
              kitty(TIM, tim_x, 1, mood=1),
              thing(meal, "meal", (5840, GROUND - 4)),
              thing(work, "fish", (5884, GROUND - 4), spin=6)),
        *[do(t, spray("храп", SNORE, (kir_x - 8, nap - 24), count=3, life=1.6, wide=6, high=14)) for t in (0.3, 2.3, 4.3)],
        # «Маркс писал: часть суток уходит на сон, еду и мытьё.»
        do(1.2, now(TIM, arms=6, hx=8, hy=-25)),
        do(2.6, now(TIM, arms=0)),
        do(3.5, now(TIM, arms=6, **aim(tim_x, 1, (kir_x, nap - 16)))),
        do(5.0, now(TIM, arms=0)),
        # «Котики спят шестнадцать часов!»
        do(5.35, now(KIR, mood=6)),
        # «Ещё поесть… умыться… погладиться…»
        do(7.45, now(KIR, arms=6, **reach(kir_x, -1, (5840, GROUND - 4), nap))),
        do(7.6, to(KIR, 0.15, **reach(kir_x, -1, (5844, nap - 17), nap)), glide(meal, (5844, nap - 17), 0.15)),
        do(7.8, now(meal, bite=1), now(KIR, mood=4)),
        do(8.15, now(meal, bite=2)),
        # Скелетик — через Тима, за спину.
        do(8.4, now(KIR, arms=6, mood=1, **THROW), now(TIM, gx=0, gy=-1)),
        *arc(meal, (5844, nap - 17), (5794, GROUND - 2), 8.4, 0.5, 22, spin=-540),
        do(8.7, now(KIR, arms=0)),
        do(8.95, now(TIM, gx=0, gy=0)),
        do(8.75, now(KIR, mood=4)),
    ]
    for k in range(6):
        t = 8.75 + k * 0.11
        steps.append(do(t, now(KIR, arms=6, hx=7 if k % 2 == 0 else 9, hy=-14 if k % 2 == 0 else -18)))
    steps += [do(9.45, now(KIR, arms=0, mood=1))]
    there, came = walk(TIM, tim_x, pet_x, 9.2)
    steps += there + [do(came, now(TIM, arms=6, hx=12, hy=-26, mood=1), now(KIR, mood=4, smile=1),
                         spray("мур", PURR, (kir_x + 4, nap - 20), count=3, life=0.8),
                         spray("сердечки", HEARTS, (kir_x, nap - 30), count=4, life=0.9, wide=8, high=12))]
    for k in range(4):
        t = came + 0.1 + k * 0.15
        steps.append(do(t, to(TIM, 0.13, hx=14 if k % 2 == 0 else 11, hy=-25 if k % 2 == 0 else -26.5)))
    back, home = walk(TIM, pet_x, tim_x, 10.6)
    steps += [do(10.58, now(TIM, arms=0))] + back + [do(home, turn(TIM, 1))]
    # «Всё! Смена кончилась!» — одна рыбка в ящик, и снова спать.
    steps += [do(10.7, now(KIR, sit=0, smile=0, mood=1), place(KIR, (kir_x, GROUND)))]
    to_work, came = walk(KIR, kir_x, desk_x, 10.75)
    steps += to_work + [
        do(11.25, now(KIR, arms=6, **reach(desk_x, 1, (5884, GROUND - 4)))),
        do(11.35, now(KIR, arms=6, **THROW)),
        *arc(work, (5884, GROUND - 4), (5900, GROUND - 12), 11.35, 0.25, 10, spin=180),
        do(11.6, gone(work), now(KIR, **CHEER, mood=6)), *hop(KIR, 11.6, 5),
        do(11.9, now(KIR, arms=0)),
    ]
    back, came = walk(KIR, desk_x, kir_x, 11.95)
    steps += back + [
        do(came, turn(KIR, -1)),
        do(12.5, place(KIR, (kir_x, nap)), now(KIR, sit=1, mood=4)),
        do(12.9, spray("храп", SNORE, (kir_x - 8, nap - 24), count=3, life=1.6, wide=6, high=14)),
    ]
    say = [(0.10, "day_t1", TIM), (5.4, "day_k1", KIR), (7.35, "day_k2", KIR), (11.5, "day_k3", KIR)]
    return [cut("day", 13.8, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.5, 3.8, 5.6, 6.8, 7.5, 7.7, 7.9, 8.3, 8.6, 9.0, 9.9, 10.2, 10.9, 11.3, 11.45, 11.7, 12.6,
                       13.7))]


# ------------------------------------------------------------------ 9. «НЕ МОЙ УЧАСТОК» (гл. 12)
def division_shots():
    """Тим: Маркс писал — иголка проходила через руки 72 мастеров! Кир: «Тогда чур, я кладу хлеб!» Бутерброд делят
    по участкам (табло): хлеб — Кир, рыбка — Тим, хлеб — Кир. Кир кладёт ломтик, Тим — рыбку, а второй ломтик Кир
    кладёт… Тиму на голову. «Кир!» — «Я кладу хлеб. А куда — не мой участок!» — и третий ломтик туда же."""
    crate, dish, fish, loaf = "Ящик", "Тарелка", "Рыбка", "Батон"
    tim_x, kir_x, crate_x = 5844, 5872, 5858
    top = GROUND - 12                            # верх ящика-столика
    loaf_x = 5886
    hold = (kir_x - 9, GROUND - 14)              # ломтик в лапке Кира
    crown = (tim_x + 2, GROUND - 30)             # макушка Тима
    slices = ["Ломтик1", "Ломтик2", "Ломтик3"]
    panels = Panels()
    panels.board(1.5, "n", at=[px(5826), 35.6], cell=[60, 14], font=9, title="иголка", cells=[["72 мастера"]])
    panels.board(4.8, "n", remove=True)
    panels.board(5.7, "s", at=[px(5846), 34.2], cell=[38, 13], font=9, title="бутерброд",
                 side=["хлеб", "рыбка", "хлеб", "куда"], cells=[["Кир"], ["Тим"], ["Кир"]])
    panels.board(9.4, "s", cells=[["Кир"], ["Тим"], ["Кир"], ["ничей"]], ink=[[3, 0, RED]])

    def cut_slice(name, t):
        """Кир поворачивается к батону, отрезает ломтик и поворачивается обратно с ним в лапке."""
        return [do(t, turn(KIR, 1)),
                do(t + 0.1, now(KIR, arms=6, **reach(kir_x, 1, (loaf_x, GROUND - 6)))),
                do(t + 0.25, place(name, (loaf_x - 2, GROUND - 3), hide=0)),
                do(t + 0.4, turn(KIR, -1), now(KIR, **reach(kir_x, -1, hold)), place(name, (hold[0], hold[1] + 3)))]

    steps = [
        stage(thing(crate, "crate", (crate_x, GROUND), w=20, h=12),
              thing(dish, "dish", (crate_x, top)),
              item(loaf, BREAD, (loaf_x, GROUND), zoom=0.9),
              *[thing(name, "slice", (loaf_x, GROUND), hide=1) for name in slices],
              thing(fish, "fish", (tim_x + 9, GROUND - 14)),
              kitty(TIM, tim_x, 1, mood=1, arms=6, hx=9, hy=-14),
              kitty(KIR, kir_x, -1, mood=1)),
        # «Маркс писал: иголка проходила через руки 72 мастеров!»
        do(3.0, now(KIR, mood=2)),
        # «Тогда чур, я кладу хлеб!»
        do(4.85, now(KIR, mood=6)),
        *cut_slice(slices[0], 4.9),
        do(5.9, glide(slices[0], (crate_x, top - 2), 0.25), to(KIR, 0.25, **reach(kir_x, -1, (crate_x + 2, top - 5)))),
        do(6.2, now(KIR, arms=0)),
        do(6.3, to(TIM, 0.3, **reach(tim_x, 1, (crate_x - 2, top - 10))), glide(fish, (crate_x, top - 11), 0.3)),
        do(6.65, now(TIM, arms=0)),
        *cut_slice(slices[1], 6.45),
        *arc(slices[1], (hold[0], hold[1] + 3), crown, 6.9, 0.3, 12, spin=-360),
        do(6.9, now(KIR, arms=6, **THROW)),
        do(7.25, now(KIR, arms=0)),
        # «Кир!»
        do(7.3, now(TIM, mood=2, gx=0, gy=-1), spray("ах", BANG, (tim_x - 6, GROUND - 38), count=1, life=0.7)),
        # «Я кладу хлеб. А куда — не мой участок!»
        do(8.0, now(KIR, arms=7, hx=9, hy=-20, kx=-7, ky=-20, mood=6)),
        do(8.7, now(KIR, arms=0)),
        *cut_slice(slices[2], 8.75),
        *arc(slices[2], (hold[0], hold[1] + 3), (crown[0], crown[1] - 5), 9.2, 0.35, 14, spin=-360),
        do(9.2, now(KIR, arms=6, **THROW)),
        do(9.6, now(KIR, arms=0, mood=1)),
        do(9.7, now(TIM, mood=5, gx=0, gy=0)),
    ]
    say = [(0.10, "div_t1", TIM), (4.85, "div_k1", KIR), (7.3, "div_t2", TIM), (7.9, "div_k2", KIR)]
    return [cut("division", 11.2, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.8, 3.2, 4.95, 5.2, 5.4, 6.0, 6.5, 6.7, 7.0, 7.2, 7.5, 8.3, 8.9, 9.3, 9.5, 10.0, 11.1))]


# ------------------------------------------------------------------ 10. «ФАБРИКА РЫБОК» (гл. 13, разд. 4)
BELT_X, BELT_W = 5818, 50                    # лента: земля под левым концом, длина
RIDE0, RIDE1, GAP = 5822.0, 5862.0, 16.0     # рыбки едут от x RIDE0 до RIDE1, через GAP px
RIDE_Y = GROUND - 18                         # середина рыбки на ленте
SLOW_V, FAST_V = 16 / 1.35, 48.0             # px в секунду: рыбка раз в 1,35 с — и втрое быстрее
SPEED_UP, FAST, BRAKE, HALT = 7.0, 7.8, 12.8, 13.05


def belt_speed(t):
    if t < SPEED_UP:
        return SLOW_V
    if t < BRAKE:
        return SLOW_V + (FAST_V - SLOW_V) * smooth((t - SPEED_UP) / (FAST - SPEED_UP))
    return FAST_V * (1 - smooth((t - BRAKE) / (HALT - BRAKE)))


def belt_way(until):
    """Сколько лента проехала, px, на каждый кадр (номер кадра от начала плана, в начале — 0)."""
    table = {f: SLOW_V * f / FPS for f in range(-frames_of(RUN_UP + 0.5), 0)}
    d = 0.0
    for f in range(frames_of(until) + 2):
        table[f] = d
        for s in range(10):
            d += belt_speed((f + (s + 0.5) / 10) / FPS) / FPS / 10
    return table


def belt_fish(sec):
    """Рыбки на ленте: путь ленты (функция секунды), место первой рыбки на нём и по каждой рыбке — когда легла на ленту
    и когда доехала до Кира (секунды; None — не успела)."""
    way = belt_way(sec)

    def way_at(t):
        return way[min(max(frames_of(t), min(way)), max(way))]

    def when(distance):
        """Первая секунда, когда лента проехала distance px (None — не доехала)."""
        for f in sorted(way):
            if way[f] >= distance:
                return f / FPS
        return None

    start = way_at(0.55) - (RIDE1 - RIDE0)
    count = int((way_at(BRAKE + 0.5) - start) / GAP) + 1
    enter = [when(start + GAP * k) for k in range(count)]
    arrive = [when(start + GAP * k + RIDE1 - RIDE0) for k in range(count)]
    return way_at, start, enter, arrive


def fish_fate(k, t):
    """Что будет с k-й рыбкой, доехавшей в секунду t: "box" — летит в ящик, "eat" — съедена, "fall" — упала с ленты."""
    if t is None or t >= BRAKE:
        return ""
    if t < 7.9:
        return "box"
    return "eat" if t < 10.45 or k % 2 == 1 else "fall"


def machine_shots():
    """Кир на фабрике рыбок: «Рыбка — в ящик. Рыбка — в ящик.» Тим: Маркс писал — в ремесле орудие служит мастеру,
    а на фабрике мастер — машине, — и жмёт на пульте «быстрее». Рыбки едут втрое чаще, Кир не успевает бросать их в
    ящик и начинает их есть. «Кир! Ты их что, ешь?!» — «Служу машине! Надо успевать!» Тим останавливает ленту; Кир —
    круглый и счастливый."""
    belt, remote, crate = "Лента", "Пульт", "Ящик"
    tim_x, kir_x = 5792, 5878
    grab = (5864, GROUND - 17)
    mouth = (kir_x - 6, GROUND - 20)
    box = (5906, GROUND - 12)
    sec = 13.5
    way_at, start, enter, arrive = belt_fish(sec)
    count = len(arrive)
    fish = [f"Рыбка{k}" for k in range(count)]
    panels = Panels()
    panels.board(4.0, "f", at=[px(5832), 35.3], cell=[36, 13], font=8, side=["ремесло", "фабрика"], head=["кто", "кому"],
                 cells=[["орудие", "мастеру"]])
    panels.board(6.5, "f", cells=[["орудие", "мастеру"], ["мастер", "машине"]])

    def roll(t):
        d = way_at(t)
        orders = [now(belt, roll=round(d, 2))]
        for k in range(count):
            if enter[k] is not None and t < enter[k]:
                continue
            if arrive[k] is not None and t >= arrive[k]:
                continue
            pop = 1.0 if enter[k] is None else min(1.0, (t - enter[k]) / 0.15)
            x = RIDE0 + d - (start + GAP * k)
            orders.append(place(fish[k], (x, RIDE_Y), hide=0, zoom=round(max(0.05, pop), 3)))
        return orders

    steps = [
        stage(thing(belt, "belt", (BELT_X, GROUND), w=BELT_W, run=1),
              thing(crate, "crate", (box[0], GROUND), w=16, h=12),
              kitty(TIM, tim_x, 1, mood=1, arms=6, hx=11, hy=-10),
              thing(remote, "remote", (tim_x + 12, GROUND - 10)),
              kitty(KIR, kir_x, -1, mood=1),
              *[thing(name, "fish", (RIDE0, RIDE_Y), hide=1) for name in fish]),
        *each(-RUN_UP, sec, roll),
    ]
    eaten = 0
    for k in range(count):
        t = arrive[k]
        fate = fish_fate(k, t)
        if fate == "box":
            # «Рыбка — в ящик»: схватил и через плечо — в ящик.
            steps += [do(t - 0.12, now(KIR, arms=6), to(KIR, 0.1, **reach(kir_x, -1, grab))),
                      *arc(fish[k], (RIDE1 + 2, RIDE_Y), box, t, 0.4, 22, spin=200),
                      do(t + 0.08, to(KIR, 0.15, hx=2, hy=-27)),
                      do(t + 0.4, gone(fish[k]), now(KIR, arms=0),
                         spray("плюх", DUST, (box[0], box[1] - 1), count=3, life=0.35, wide=5, high=4))]
        elif fate == "eat":
            # Не успевает — ест.
            eaten += 1
            steps += [do(t - 0.06, now(KIR, arms=6), to(KIR, 0.05, **reach(kir_x, -1, grab))),
                      do(t, glide(fish[k], (mouth[0] - 5, mouth[1] + 1), 0.1), to(KIR, 0.1, **reach(kir_x, -1, mouth))),
                      do(t + 0.12, gone(fish[k]), now(KIR, gape=1), to(KIR, 0.1, wide=round(min(1.25, 1 + 0.02 * eaten), 3))),
                      do(t + 0.2, now(KIR, gape=0))]
        elif fate == "fall":
            # Падает с ленты.
            land = (5868 + 4 * (k % 4), GROUND - 3)
            steps += tumble(fish[k], (RIDE1, RIDE_Y), land, t, 0.3, 170 if k % 4 else -170)
    steps += [
        # «Маркс писал: в ремесле орудие служит мастеру, а на фабрике мастер — машине.» — и «быстрее» на пульте.
        do(2.5, now(TIM, mood=0)),
        do(6.9, now(TIM, mood=3)),
        do(7.0, now(remote, go=1)),
        do(7.25, now(remote, go=0)),
        do(7.9, now(KIR, mood=2)),
        # «Кир! Ты их что, ешь?!»
        do(8.35, now(TIM, mood=2, gx=1, gy=0)),
        do(9.2, now(KIR, mood=6)),
        # «Служу машине! Надо успевать!»
        do(10.45, now(TIM, mood=5, gx=0, gy=0)),
        do(12.8, now(remote, stop=1)),
        do(13.0, now(belt, run=0)),
        do(13.05, now(remote, stop=0), now(KIR, arms=0, mood=6), to(KIR, 0.4, wide=1.0)), *hop(KIR, 13.1, 4),
    ]
    say = [(0.10, "fab_k1", KIR), (2.5, "fab_t1", TIM), (8.35, "fab_t2", TIM), (10.45, "fab_k2", KIR)]
    return [cut("machine", sec, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.6, 0.75, 1.95, 4.2, 6.6, 7.1, 7.9, 8.5, 9.0, 9.5, 10.6, 11.2, 12.0, 12.6, 13.0, 13.3,
                       13.45))]


# ------------------------------------------------------------------ ПЛОЩАДКА
LABS = {
    # день, как у опытов серии на лугу
    "air": {"time": 0.30, "light": 0.0},
    "lazy": {"time": 0.30, "light": 0.0},
    "table": {"time": 0.30, "light": 0.0},
    "fish": {"time": 0.30, "light": 0.0},
    "walk": {"time": 0.30, "light": 0.0},
    "formula": {"time": 0.30, "light": 0.0},
    "bee": {"time": 0.30, "light": 0.0, "set": [[x, y, AIR] for x in range(361, 370) for y in range(38, 42)],
            "hide": {"classes": ["LianaLayer"]}},     # лиана висит как раз там, где у Тима домик
    "day": {"time": 0.30, "light": 0.0},
    "division": {"time": 0.30, "light": 0.0},
    "machine": {"time": 0.30, "light": 0.0},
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
    if lab.get("hide"):
        cam.act([{"setup": {"hide": lab["hide"]}}])
    first = shots[0]["lens"][0]
    cam.act([{"setup": D3.cast({"light": lab["light"]}, {"lens": {"at": at(first[1], first[2]), "zoom": first[3]}})},
             {"wait": 0.3}])
    D3.warm_up(cam, shots)


# ------------------------------------------------------------------ ЗАПУСК
SHORTS = {"air": ("lab", air_shots), "lazy": ("lab", lazy_shots), "table": ("lab", table_shots),
          "fish": ("lab", fish_shots), "walk": ("lab", walk_shots), "formula": ("lab", formula_shots),
          "bee": ("lab", bee_shots), "day": ("lab", day_shots), "division": ("lab", division_shots),
          "machine": ("lab", machine_shots)}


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
