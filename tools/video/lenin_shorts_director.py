"""Съёмка шортсов «Ленин с котиками» по Полному собранию сочинений В. И. Ленина (5-е издание, 55 томов):
10–15 секунд, одна цитата, одна шутка, петля (вертикаль 1080×1920, 60 к/с).

Площадка — тот же луг у домика, что в шортсах физики, информатики, робототехники, «Капитала» и антенн, и блоки
игры. Котики Тим и Кир и реквизит — tools/video/lenin_shorts_folk.gd: синий том с номером (котик держит тот самый
том, из которого цитата), стакан, столб со спиралью, кот в мешке, кукольный театр с петухом, рыба-мечта, телеграфный
столб, коробка, зеркало, ночная деревня. Табло — те же, что в выпусках серии (tools/video/film_fx.gd: Board). Каждый
ролик — отдельный запуск игры, их можно снимать одновременно (тогда заранее положи override.cfg — см.
docs/video_lenin_shorts.md):

    python3 tools/video/lenin_shorts_director.py --short glass                 # раскадровка
    python3 tools/video/lenin_shorts_director.py --short glass --mode movie    # запись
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
from lenin_shorts_lines import LINES  # noqa: E402
from star3_director import FPS, at, do, cut, frames_of  # noqa: E402

ROOT = D3.ROOT
VID = ROOT / "videos" / "lenin-shorts"
RAW, VOICE = VID / "raw", VID / "voice"
WORK = ROOT / ".work" / "lenin-shorts"
VIEW = "tall"

D3.CAST = "res://tools/video/lenin_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = VID, RAW, VOICE

TIM, KIR = "Тим", "Кир"
LOOK = {TIM: 73, KIR: 67}                    # окрас: те же котики, что в выпусках серии (у Кира рюкзачок)
FLOOR = 42                                   # ряд травы на площадке у домика
GROUND = FLOOR * 16                          # px мира: здесь ступни
ROW, ZOOM = 39.95, 7.0                       # камера: земля чуть ниже середины кадра, внизу место подписям
CAM = 366.0                                  # все ролики сняты с одной точки: середина кадра — x 5856
STRIDE = 2.625                               # клеток в секунду при gait 1.9: так котик не скользит
RUN_UP = 0.5                                 # разбег плана: табло успевает проявиться
HOME_X = 326                                 # где ждёт игровой Зелёнчик — далеко за кадром
DROPS, HEARTS, DUST, SPARKS, NOTES, SNORE, PEBBLES, BUBBLES, SWEAT, BANG, WHAT, STEAM, BLOW = range(13)
FISHDIVE, PURR, SOAP, RING, INHALE = 13, 14, 15, 16, 17   # россыпи шортсов: рыбки, мурчание, пузыри, звон, вдох
LIT = "#3FA35B"                              # «да», «слышно» — тем же зелёным, что на табло выпусков
GLOW = "#8DF08A"                             # «да» на тёмном экране табло: LIT там теряется
RED = "#D9483B"                              # «нет», «плохо»
CHEER = {"arms": 7, "hx": 9, "hy": -26, "kx": -8, "ky": -26}     # обе лапки вверх, в стороны: «ура!»
LECTURE = {"arms": 6, "hx": 8, "hy": -25}    # лапка вверх, как в прошлых шортсах
SHOULDER = (4.0, -12.0)                      # плечо котика от ступней (вперёд по взгляду, вверх с минусом)
SIT_SHOULDER = (4.0, -9.0)                   # у сидящего котика плечо ниже
ARM = 11.0                                   # длиннее лапка не тянется: дальше — показывает туда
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
    """Россыпь (капли, пыль, искры, нотки, «!», храп…) в точке px мира. Имя получает номер: актёр с тем же именем
    у харнесса не рождается заново, и вторая россыпь не сыграла бы."""
    return {"name": f"{name}{next(NUMBERS)}", "kind": "burst", "depth": "front", "at": spot(where), "face": face,
            "now": {"what": what, **state}}


def gone(name):
    return {"name": name, "remove": True}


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
    steps = [do(t0, turn(name, way), now(name, walk=1, gait=round(1.9 * pace, 3)),
                glide(name, (x1, y), sec, even=True)),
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


def reach(cat_x, face, point, feet=GROUND):
    """Лапка котика (arms 6/7) — в точку px мира: hx вперёд по взгляду, hy вверх с минусом (px от ступней)."""
    return {"hx": round((point[0] - cat_x) * face, 2), "hy": round(point[1] - feet, 2)}


def aim(cat_x, face, point, feet=GROUND, longest=ARM, shoulder=SHOULDER):
    """Лапка тянется к точке, но не длиннее longest px от плеча: дальше — просто показывает туда."""
    hx, hy = (point[0] - cat_x) * face, point[1] - feet
    dx, dy = hx - shoulder[0], hy - shoulder[1]
    size = math.hypot(dx, dy)
    if size > longest:
        hx, hy = shoulder[0] + dx * longest / size, shoulder[1] + dy * longest / size
    return {"hx": round(hx, 2), "hy": round(hy, 2)}


def paw(cat_x, face, hand, feet=GROUND):
    """Где ладошка котика (hx, hy от ступней) в px мира."""
    return (cat_x + hand["hx"] * face, feet + hand["hy"])


def wobble(t, salt):
    """Ровный «шум» 0…1 без случайностей: раскадровка и запись видят одно и то же."""
    v = math.sin(t * 12.9898 + salt * 78.233) * 43758.5453
    return v - math.floor(v)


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


def toss(name, start, end, t0, sec, high, spin=0.0, spin0=0.0):
    """Бросок по дуге: вбок ровно, вверх на high px над прямой; по пути поворачивается на spin градусов."""
    def make(t):
        k = min(1.0, max(0.0, (t - t0) / sec))
        x = start[0] + (end[0] - start[0]) * k
        y = start[1] + (end[1] - start[1]) * k - 4 * high * k * (1 - k)
        return [place(name, (x, y), spin=round(spin0 + spin * k, 1))]
    return each(t0, t0 + sec, make)


def jump(name, start, end, t0, sec, high, hand=None, face=1):
    """Прыжок котика по дуге: ступни из start в end, вверх на high px; том в лапке hand летит вместе с ним."""
    def make(t):
        k = min(1.0, max(0.0, (t - t0) / sec))
        x, y = start[0] + (end[0] - start[0]) * k, start[1] + (end[1] - start[1]) * k
        up = 4 * high * k * (1 - k)
        orders = [place(name, (x, y), hop=round(up, 2))]
        if hand:
            orders.append(place(BOOK, book_at(x, hand, face, feet=y - up)))
        return orders
    return each(t0, t0 + sec, make)


# ------------------------------------------------------------------ ТОМ В ЛАПКЕ
BOOK = "Том"
HOLD = {"hx": 10, "hy": -10}                 # том у груди
RAISED = {"hx": 9, "hy": -18}                # том приподнят: «Ленин пишет…»
READ = {"hx": 9, "hy": -12}                  # раскрытый том перед мордочкой
BEHIND = {"kx": -9, "ky": -10}               # том в дальней лапке: ближняя свободна


def book_at(x, hand=HOLD, face=1, feet=GROUND):
    """Середина тома: ладошка котика держит его за нижний угол."""
    palm = paw(x, face, hand, feet)
    return (palm[0] + 3 * face, palm[1] - 4)


def behind_at(x, face=1, feet=GROUND):
    """Середина тома в дальней лапке — за спиной."""
    return (x + (BEHIND["kx"] - 3) * face, feet + BEHIND["ky"] - 3)


def tome(num, x, hand=HOLD, face=1, feet=GROUND, **state):
    """Синий том номер num в лапке котика."""
    return thing(BOOK, "book", book_at(x, hand, face, feet), num=num, **state)


def book_to(t, x, hand, sec=0.2, face=1, feet=GROUND, **state):
    """Тим поднимает или опускает том: лапка и книга двигаются вместе. state — как лежит книга: open, line."""
    orders = [now(TIM, arms=6), to(TIM, sec, **hand), glide(BOOK, book_at(x, hand, face, feet), sec)]
    if state:
        orders.append(now(BOOK, **state))
    return do(t, *orders)


# ------------------------------------------------------------------ 1. «СТАКАН» (т. 42, с. 289)
GLASS_TAPS = (1.3, 4.5, 5.65)                # Кир подвигает стакан: трижды, последний раз — через край (для звука)
GLASS_DROP, GLASS_CRASH = 5.96, 6.26         # стакан летит и бьётся
GLASS_BACK = 12.05                           # новый стакан встал на стол


def glass_shots():
    """Кир на столе, лапка на стакане, под столом уже лежат осколки. Тим: «Стакан — чтобы пить!» Кир подвигает
    стакан к краю: «Ленин пишет: стакан может быть инструментом для бросания!» — и, глядя Тиму в глаза, сталкивает.
    Тим открывает том 42: «Страница 289… И правда!» — «Неси ещё! Изучу все его стороны!» Тим несёт новый стакан."""
    desk, glass, box, bits = "Стол", "Стакан", "Ящик", "Осколки"
    tim_x, desk_x, box_x, serve_x = 5812, 5862, 5793, 5834
    top, shelf = GROUND - 16, GROUND - 10
    stops = (5848, 5845.5, 5843, 5839)           # где стоит стакан после каждого толчка; край стола — 5840
    seats = (5864, 5864, 5862, 5859)             # Кир подвигается следом: лапка длиннее не станет
    rest = {"hx": 8, "hy": -3}
    floor = (5833, GROUND)
    panels = Panels()
    panels.board(7.8, "glass", at=[px(5836), 35.4], cell=[64, 12], font=9, head=["стакан —"],
                 cells=[["чтобы пить"]])
    panels.board(9.5, "glass", cells=[["чтобы пить"], ["чтобы бросать"]], ink=[[1, 0, LIT]])
    panels.board(12.9, "glass", remove=True)

    def touch(k):
        """Лапка сидящего Кира — у стенки стакана на месте k."""
        return reach(seats[k], -1, (stops[k] + 6, top - 5), feet=top)

    def push(k, sec=0.3):
        return [do(GLASS_TAPS[k] - 0.2, now(KIR, arms=6), to(KIR, 0.18, **touch(k))),
                do(GLASS_TAPS[k], to(KIR, sec, **touch(k + 1)), glide(KIR, (seats[k + 1], top), sec),
                   glide(glass, (stops[k + 1], top), sec))]

    def grip(x, face):
        """Стакан в ближней лапке: ладошка — у стенки."""
        return (x + 16 * face, GROUND - 10)

    carry = {"hx": 10, "hy": -15}
    steps = [
        stage(thing(box, "crate", (box_x, GROUND), w=22, h=10),
              *[thing(f"Запас{k}", "glass", (x, shelf), water=0.7) for k, x in enumerate((5786, 5793, 5800))],
              thing(desk, "desk", (desk_x, GROUND), w=44, h=16),
              thing(bits, "bits", floor, count=12, wide=15),
              kitty(TIM, tim_x, 1, mood=5, arms=6, **HOLD),
              tome(42, tim_x),
              thing(glass, "glass", (stops[0], top), water=0.7),
              kitty(KIR, seats[0], -1, y=top, sit=1, mood=0, arms=6, **touch(0))),
        # «Кир! Стакан — чтобы пить!» — а стакан уже едет к краю.
        book_to(0.15, tim_x, RAISED),
        *push(0),
        do(1.2, now(KIR, mood=3)),
        book_to(2.05, tim_x, HOLD),
        do(1.75, now(TIM, mood=2, gx=1)),
        # «Ленин пишет: стакан может быть инструментом для бросания!»
        do(2.25, now(KIR, mood=1, arms=7, kx=2, ky=-13), to(KIR, 0.16, kx=4, ky=-23)),
        do(4.2, now(KIR, arms=6)),
        *push(1),
        # Молча смотрит Тиму в глаза — и сталкивает.
        do(5.0, now(KIR, mood=3)),
        *push(2),
        *tumble(glass, (stops[3], top), floor, GLASS_DROP, GLASS_CRASH - GLASS_DROP, -160),
        do(GLASS_CRASH, gone(glass), thing("Дзынь", "bits", floor, count=11, wide=13, high=12, salt=1),
           spray("брызги", DROPS, (floor[0], GROUND - 3), count=10, life=0.6, wide=16, high=14),
           {"shake": 3, "sec": 0.2}, now(TIM, mood=2, gx=1)),
        *hop(TIM, GLASS_CRASH, 6),
        do(6.35, to(KIR, 0.25, **rest), glide(KIR, (seats[0], top), 0.25)),
        # «Страница 289… И правда!»
        book_to(6.75, tim_x, READ, open=1, line=1),
        do(7.0, now(TIM, mood=0), now(KIR, mood=0)),
        do(7.8, now(BOOK, line=2)),
        do(8.7, now(BOOK, line=3)),
        do(9.47, now(TIM, mood=2, gx=1), now(BOOK, line=4),
           spray("ах", BANG, (tim_x + 2, GROUND - 38), count=1, life=0.7)),
        # «Неси ещё! Изучу все его стороны!»
        do(10.2, now(KIR, mood=6, arms=7, hx=9, hy=-23, kx=-8, ky=-23)),
        *hop(KIR, 10.25, 4), *hop(KIR, 10.6, 4),
        do(11.4, now(KIR, mood=1, arms=6, **rest)),
        # Тим берёт из запасов новый стакан: том — в дальней лапке.
        do(10.5, now(TIM, mood=6)),
        do(10.85, now(BOOK, open=0, line=0), turn(TIM, -1), now(TIM, mood=1, arms=7, hx=6, hy=-12, **BEHIND),
           glide(BOOK, behind_at(tim_x, -1), 0.12)),
        do(10.95, to(TIM, 0.18, **reach(tim_x, -1, (5804, shelf - 5)))),
        do(11.2, turn(TIM, 1), now(TIM, **carry), thing(glass, "glass", grip(tim_x, 1), water=0.7),
           now("Запас2", hide=1), glide(BOOK, behind_at(tim_x, 1), 0.14)),
    ]
    there, came = walk(TIM, tim_x, serve_x, 11.4, pace=1.35)
    steps += there + [do(11.4, glide(glass, grip(serve_x, 1), came - 11.4, even=True),
                         glide(BOOK, behind_at(serve_x, 1), came - 11.4, even=True))]
    steps += [
        do(came + 0.03, to(TIM, GLASS_BACK - came - 0.03, **reach(serve_x, 1, (stops[0] - 6, top - 5))),
           glide(glass, (stops[0], top), GLASS_BACK - came - 0.03)),
        do(GLASS_BACK + 0.12, turn(TIM, -1), now(TIM, arms=6, **HOLD), glide(BOOK, book_at(serve_x, HOLD, -1), 0.12)),
    ]
    back, came = walk(TIM, serve_x, tim_x, GLASS_BACK + 0.2, pace=1.35)
    steps += back + [
        do(GLASS_BACK + 0.2, glide(BOOK, book_at(tim_x, HOLD, -1), came - GLASS_BACK - 0.2, even=True)),
        do(came + 0.02, turn(TIM, 1), glide(BOOK, book_at(tim_x), 0.14), now("Запас2", hide=0)),
        do(12.95, now(TIM, mood=5), now(KIR, mood=0), to(KIR, 0.25, **touch(0))),
    ]
    say = [(0.1, "glass_t1", TIM), (2.2, "glass_k1", KIR), (6.75, "glass_t2", TIM), (10.2, "glass_k2", KIR)]
    return [cut("glass", 13.4, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.05, 1.7, 2.6, 4.9, 5.5, 5.85, 6.1, 6.34, 7.2, 8.2, 9.6, 10.4, 11.1, 11.6, 12.1, 12.4, 13.35))]


# ------------------------------------------------------------------ 2. «СПИРАЛЬ» (т. 26, с. 55)
SPIRAL_LAP = 0.9                             # круг за хвостом по земле, с
SPIRAL_RISE, SPIRAL_R = 29, 17               # на сколько выше каждый круг; радиус бега, px
SPIRAL_GROW = (5.2, 6.35)                    # дорожка-спираль вырастает
SPIRAL_UP, SPIRAL_DOWN = (6.5, 10.0), (12.95, 13.65)
SPIRAL_JUMP = 8.75                           # Тим прыгает «по прямой»
SPIRAL_END = SPIRAL_DOWN[1] + 0.7            # к концу Кир там же, где был в первом кадре: петля


def spiral_run(t):
    """Кир бегает вокруг столба: (сколько кругов от правого края, на сколько кругов поднялся, бежит ли назад)."""
    if SPIRAL_UP[0] <= t <= SPIRAL_UP[1]:
        k = 3 * (t - SPIRAL_UP[0]) / (SPIRAL_UP[1] - SPIRAL_UP[0])
        return k, k, False
    if SPIRAL_DOWN[0] <= t < SPIRAL_DOWN[1]:
        k = 3 * (SPIRAL_DOWN[1] - t) / (SPIRAL_DOWN[1] - SPIRAL_DOWN[0])
        return k, k, True
    start = SPIRAL_UP[0] if t < SPIRAL_UP[0] else SPIRAL_DOWN[1]
    return (t - start) / SPIRAL_LAP, 0.0, False


def spiral_shots():
    """Кир гоняется за хвостом вокруг когтеточки, наверху — рыбка. Тим: «Ты бегаешь по кругу!» Кир: «Не по кругу!
    Ленин пишет: развитие идёт по спирали!» — вокруг столба вырастает дорожка, и Кир теми же кругами бежит выше и
    выше; Тим прыгает за рыбкой по прямой — не достаёт. «На более высокой базе!» — и тут Кир видит свой хвост: «О!
    Хвост!» — и всё сначала."""
    post, cover, fish = "Столб", "Столб-спереди", "Рыбка"
    tim_x, pole_x, jump_x = 5812, 5877, 5832
    high = SPIRAL_RISE * 3
    deck = GROUND - high - 4
    stand = (pole_x + 4, deck)
    snack = (pole_x - 8, deck - 4)
    panels = Panels()
    panels.board(3.6, "way", at=[px(5794), 34.8], cell=[50, 12], font=9, head=["развитие"], cells=[["по кругу"]])
    panels.board(5.2, "way", cells=[["по кругу"], ["по спирали"]], strike=[0], ink=[[1, 0, LIT]])
    panels.board(9.1, "way", cells=[["по прямой"], ["по спирали"]], strike=[0], ink=[[0, 0, RED], [1, 0, LIT]])
    panels.board(13.4, "way", remove=True)

    def lap(t):
        """Кир на кругу: впереди столба бежит влево, позади — вправо; назад — наоборот."""
        laps, lift, back = spiral_run(t)
        angle = math.tau * (laps % 1)
        front = math.sin(angle) >= 0
        way = (-1 if front else 1) * (-1 if back else 1)
        where = (pole_x + SPIRAL_R * math.cos(angle), GROUND - SPIRAL_RISE * lift + 3 * math.sin(angle))
        orders = [{"name": KIR, "at": spot(where), "face": way, "now": {"walk": 1, "gait": 3.8}},
                  now(cover, hide=1 if front else 0)]
        if back or t >= SPIRAL_DOWN[1]:
            orders += [now(post, grow=round(lift, 3)), now(cover, grow=round(lift, 3))]
        return orders

    steps = [
        stage(kitty(TIM, tim_x, 1, mood=0, arms=6, **HOLD),
              tome(26, tim_x),
              thing(post, "spiral", (pole_x, GROUND), rise=SPIRAL_RISE, turns=3, grow=0),
              thing(fish, "meal", snack, face=-1),
              kitty(KIR, pole_x, 1, mood=6, walk=1, gait=3.8),
              thing(cover, "spiral", (pole_x, GROUND), rise=SPIRAL_RISE, turns=3, grow=0, part=1)),
        *each(-RUN_UP, SPIRAL_UP[1], lap),
        # «Кир, ты бегаешь по кругу!»
        book_to(0.15, tim_x, RAISED),
        book_to(2.3, tim_x, HOLD),
        # «Не по кругу! Ленин пишет: развитие идёт по спирали!»
        do(2.5, now(KIR, mood=1)),
        book_to(3.5, tim_x, READ, open=1, line=2),
        do(4.6, now(BOOK, line=3)),
        do(SPIRAL_GROW[0], to(post, SPIRAL_GROW[1] - SPIRAL_GROW[0], grow=3),
           to(cover, SPIRAL_GROW[1] - SPIRAL_GROW[0], grow=3),
           now(TIM, mood=2, gx=1, gy=-1)),
        do(SPIRAL_GROW[1], spray("искры", SPARKS, (pole_x, deck - 4), count=8, life=0.8, wide=18, high=8)),
    ]
    # Тим хочет рыбку по прямой: разбегается, прыгает с томом в лапке — не достаёт.
    there, came = walk(TIM, tim_x, jump_x, 8.1, pace=1.3)
    steps += [book_to(7.7, tim_x, HOLD, open=0, line=0), do(7.75, now(TIM, mood=3))] + there + [
        do(8.1, glide(BOOK, book_at(jump_x), came - 8.1, even=True)),
        do(SPIRAL_JUMP - 0.12, to(TIM, 0.1, tall=0.86, wide=1.08)),
        do(SPIRAL_JUMP, to(TIM, 0.1, tall=1.0, wide=1.0), now(TIM, air=1, mood=6, **RAISED)),
    ]
    landed = SPIRAL_JUMP + 0.55
    steps += jump(TIM, (jump_x, GROUND), (jump_x, GROUND), SPIRAL_JUMP, 0.55, 17, RAISED) + [
        do(landed, now(TIM, air=0, hop=0, mood=5),
           spray("пыль", DUST, (jump_x, GROUND), count=8, life=0.6, wide=16, high=5)),
        book_to(landed + 0.02, jump_x, HOLD),
    ]
    back, came = walk(TIM, jump_x, tim_x, 9.55, face=1, pace=0.9)
    steps += back + [do(9.55, glide(BOOK, book_at(tim_x), came - 9.55, even=True))]
    # Кир наверху: «На более высокой базе!»
    steps += [
        do(SPIRAL_UP[1], turn(KIR, -1), now(KIR, walk=0, gait=0), glide(KIR, stand, 0.16), now(cover, hide=1)),
        *hop(KIR, SPIRAL_UP[1] + 0.01, 6),
        do(10.2, now(KIR, mood=1, **CHEER)),
        do(10.3, spray("искры", SPARKS, (stand[0], deck - 30), count=8, life=0.8, wide=18, high=8),
           now(TIM, mood=2, gx=1, gy=-1)),
        do(11.35, now(KIR, mood=6, arms=6, **aim(stand[0], -1, snack, feet=deck))),
        # «О! Хвост!» — рыбка забыта.
        do(11.9, turn(KIR, 1), now(KIR, mood=2, arms=0, gx=-1),
           spray("ах", BANG, (stand[0] + 2, deck - 37), count=1, life=0.6)),
        do(12.35, now(TIM, mood=3)),
        do(12.62, turn(KIR, -1), now(KIR, mood=6, walk=1, gait=3.8)),
        do(12.72, turn(KIR, 1)), do(12.8, turn(KIR, -1)), do(12.88, turn(KIR, 1)),
        *each(SPIRAL_DOWN[0], SPIRAL_END, lap),
        do(13.75, now(TIM, mood=0)),
    ]
    say = [(0.1, "spiral_t1", TIM), (2.5, "spiral_k1", KIR), (10.2, "spiral_k2", KIR), (11.9, "spiral_k3", KIR)]
    return [cut("spiral", SPIRAL_END, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.05, 0.4, 0.7, 2.7, 4.2, 5.6, 6.4, 7.0, 7.4, 8.5, 9.0, 9.4, 10.4, 11.5, 12.1, 13.2, 14.3))]


# ------------------------------------------------------------------ 3. «КОТ В МЕШКЕ» (т. 44, с. 386)
SACK_SPUD = 4.36                             # из мешка вылетает картошка
SACK_OPEN, SACK_SHUT = 9.2, 12.3             # мешок развязан и снова завязан


def sack_shots():
    """Мешок с ценником и кошачьими ушками зазывает: «Купи мешок! Хороший мешок!» — «А что в мешке?» — «Мяу… То есть
    картошка!» (и правда вылетает картошка). Тим открывает том 44: «Ленин пишет: кота в мешке мы не купим!» Мешок
    вздыхает, из него выглядывает Кир: «А если в подарок?» — «В подарок — берём!»"""
    sack, inside, tag, spud = "Мешок", "Мешок-нутро", "Ценник", "Картошка"
    tim_x, sack_x = 5820, 5864
    neck, rim = (sack_x + 6, GROUND - 26), (sack_x + 11, GROUND - 17)
    spud_at = (5842, GROUND - 3)
    mouth = (sack_x, GROUND - 34)
    panels = Panels()
    panels.board(7.3, "deal", at=[px(5852), 35.2], cell=[46, 12], font=9, side=["кот в мешке"], cells=[["не купим"]],
                 ink=[[0, 0, RED]])
    panels.board(11.3, "deal", side=["кот в мешке", "в подарок"], cells=[["не купим"], ["берём!"]],
                 ink=[[0, 0, RED], [1, 0, LIT]])
    panels.board(12.55, "deal", remove=True)
    steps = [
        stage(thing(inside, "sack", (sack_x, GROUND), part=1, open=1, hide=1),
              kitty(KIR, sack_x, -1, y=GROUND - 8, hide=1),
              thing(sack, "sack", (sack_x, GROUND), sway=3, beat=8),
              thing(tag, "tag", neck, price=5, cord=4, sway=8),
              kitty(TIM, tim_x, 1, mood=0, arms=6, **HOLD),
              tome(44, tim_x)),
        do(0.02, now(TIM, mood=2, gx=1)),
        do(0.35, spray("что", WHAT, (tim_x, GROUND - 36), count=1, life=0.7)),
        *hop(sack, 0.15, 3), *hop(sack, 1.15, 3),
        do(1.6, now(TIM, mood=0)),
        do(2.1, now(sack, sway=0)),
        # «А что в мешке?» — Тим наклоняется к мешку.
        do(2.25, to(TIM, 0.2, tilt=7), glide(BOOK, (book_at(tim_x)[0] + 2, book_at(tim_x)[1] + 2), 0.2)),
        do(3.3, to(TIM, 0.2, tilt=0), glide(BOOK, book_at(tim_x), 0.2)),
        # «Мяу…» — и сбоку высунулся хвост. «То есть картошка!»
        do(3.52, now(sack, tail=1)), *hop(sack, 3.5, 4),
        do(3.75, now(TIM, mood=3)),
        do(SACK_SPUD, thing(spud, "potato", mouth), now(sack, sway=4, beat=11)),
        *toss(spud, mouth, spud_at, SACK_SPUD, 0.5, 18, spin=-400),
        do(SACK_SPUD + 0.5, spray("пыль", DUST, (spud_at[0], GROUND), count=5, life=0.5, wide=10, high=4)),
        do(5.3, now(sack, sway=0)),
        # «Ленин пишет: кота в мешке мы не купим!»
        book_to(5.85, tim_x, READ, open=1, line=2),
        do(6.6, now(BOOK, line=3)),
        do(7.26, now(TIM, mood=0)),
        do(8.4, now(TIM, mood=5)),
        do(8.75, now(sack, tail=0), to(sack, 0.35, fat=0.14)),
        # Из мешка выглядывает Кир: «А если в подарок?»
        do(SACK_OPEN, now(sack, open=1, fat=0, hop=0), now(inside, hide=0), place(tag, rim),
           now(KIR, hide=0, mood=5, tall=0.45, arms=7, hx=9, hy=-12, kx=-9, ky=-12), now(TIM, mood=2, gx=1)),
        do(SACK_OPEN + 0.01, to(KIR, 0.2, tall=1.0)),
        do(9.8, now(KIR, mood=6)),
        do(10.2, now(TIM, mood=6)),
        # «В подарок — берём!»
        book_to(10.6, tim_x, RAISED, open=0, line=0),
        do(10.7, now(TIM, mood=1),
           spray("сердечки", HEARTS, (tim_x + 4, GROUND - 32), count=6, life=1.2, wide=12, high=14)),
        *hop(TIM, 10.75, 5), *hop(TIM, 11.15, 5),
        do(11.0, now(KIR, mood=1, **CHEER),
           spray("сердечки", HEARTS, (sack_x, GROUND - 38), count=5, life=1.1, wide=10, high=10)),
        do(11.6, now(KIR, arms=7, hx=9, hy=-12, kx=-9, ky=-12)),
        book_to(11.7, tim_x, HOLD),
        # Картошка — обратно, Кир — обратно: мешок снова на продажу.
        *toss(spud, spud_at, (sack_x, GROUND - 24), 11.75, 0.4, 22, spin=400),
        do(12.15, gone(spud), to(KIR, 0.14, tall=0.45)),
        do(SACK_SHUT, now(KIR, hide=1), now(inside, hide=1), now(sack, open=0), place(tag, neck)),
        *hop(sack, SACK_SHUT + 0.02, 4),
        do(12.7, now(TIM, mood=2, gx=1), now(sack, sway=3, beat=8)),
    ]
    say = [(0.1, "sack_k1", sack), (2.25, "sack_t1", TIM), (3.5, "sack_k2", sack), (5.9, "sack_t2", TIM),
           (9.3, "sack_k3", KIR), (10.7, "sack_t3", TIM)]
    return [cut("sack", 13.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.05, 0.6, 1.4, 2.6, 3.7, 4.6, 5.0, 6.2, 7.6, 9.0, 9.25, 9.6, 10.9, 11.5, 11.95, 12.2, 12.95))]


# ------------------------------------------------------------------ 4. «СКАЗКА» (т. 36, с. 19)
TALE_WAKE, TALE_COCK, TALE_CROW = 7.45, 9.0, 10.5    # котята просыпаются; встаёт петух; петух поёт (для звука)
TALE_SLEEP = 11.3
TALE_SNORE = ((0.05, 1), (1.7, 3), (3.0, 0), (4.2, 4), (5.6, 2), (12.0, 1))    # когда сопит и который котёнок
KITTENS = ((5825, -2, 12), (5840, -2, 3), (5816, 5, 40), (5832, 5, 21), (5847, 5, 58))    # x, y от земли, окрас


def doze(t, who):
    """Две буквы «z» одна за другой поднимаются над спящим котёнком — между томом Тима и прилавком. Чаще и ближе
    нельзя: буквы слипаются в кляксу."""
    x, dy, _look = KITTENS[who]
    return do(t, spray("храп", SNORE, (min(max(x, 5824), 5840), GROUND + dy - 20), count=2, life=2.0, spread=0.5,
                       wide=4, high=36))


def tale_shots():
    """Кукольный театр: Кир из-за прилавка говорит «Мяу» — котята спят. Тим открывает том 36: «Ленин говорил: если в
    сказке кошка не разговаривает, детям неинтересно!» — «Ладно. Жил-был кот!» Котята просыпаются. Из-за прилавка
    встаёт петух: «А петух?!» — и вместо сказки поёт «Ку-ка-ре-ку!» Котята снова спят."""
    stand, cock = "Театр", "Петух"
    tim_x, kir_x, cock_x, stand_x = 5796, 5862, 5887, 5876
    names = [f"Котёнок{k}" for k in range(len(KITTENS))]
    panels = Panels()
    panels.board(2.3, "tale", at=[px(5798), 34.6], cell=[47, 12], font=9, head=["на сцене", "в зале"],
                 cells=[["мяу", "спят"]], ink=[[0, 1, RED]])
    panels.board(8.0, "tale", cells=[["мяу", "спят"], ["жил-был", "слушают"]], ink=[[0, 1, RED], [1, 1, LIT]])
    panels.board(11.45, "tale", cells=[["мяу", "спят"], ["жил-был", "слушают"], ["кукареку", "спят"]],
                 ink=[[0, 1, RED], [1, 1, LIT], [2, 1, RED]])
    panels.board(12.65, "tale", remove=True)
    steps = [
        stage(kitty(KIR, kir_x, -1, mood=3),
              thing(cock, "rooster", (cock_x, GROUND - 2), face=-1, hide=1),
              thing(stand, "stall", (stand_x, GROUND), w=52, h=13, high=44),
              kitty(TIM, tim_x, 1, mood=0, arms=6, **HOLD),
              tome(36, tim_x),
              *[thing(name, "kitten", (x, GROUND + dy), look=look, asleep=1, mood=0)
                for name, (x, dy, look) in zip(names, KITTENS)]),
        *[doze(t, who) for t, who in TALE_SNORE],
        # «Ленин говорил: если в сказке кошка не разговаривает, детям неинтересно!»
        book_to(0.95, tim_x, RAISED),
        book_to(1.75, tim_x, READ, open=1, line=1),
        do(2.0, now(KIR, mood=0)),
        do(2.8, now(BOOK, line=2)),
        do(3.8, now(BOOK, line=3)),
        do(4.9, now(BOOK, line=4)),
        # «Мяу?»
        do(5.75, now(KIR, mood=2, gx=-1, arms=6, hx=5, hy=-15)),
        do(6.35, now(KIR, mood=3, arms=0)),
        book_to(6.4, tim_x, HOLD, open=0, line=0),
        # «Ладно. Жил-был кот!»
        do(7.3, now(KIR, mood=1, **LECTURE)),
        do(8.3, now(KIR, mood=6)),
        do(8.7, now(KIR, mood=1, arms=0), now(TIM, mood=1)),
        do(8.4, spray("сердечки", HEARTS, (5832, GROUND - 16), count=7, life=1.2, wide=26, high=12)),
        # Из-за прилавка встаёт петух: «А петух?!»
        do(TALE_COCK, now(cock, hide=0, tall=0.4)), do(TALE_COCK + 0.01, to(cock, 0.18, tall=1.0)),
        do(TALE_COCK + 0.15, turn(KIR, 1), now(KIR, mood=2, gx=1),
           spray("ах", BANG, (kir_x, GROUND - 38), count=1, life=0.6)),
        *hop(cock, 9.25, 3),
        do(9.9, turn(KIR, -1), now(KIR, mood=1, arms=7, hx=9, hy=-13, kx=-10, ky=-15)),
        do(TALE_CROW - 0.1, now(KIR, arms=0), now(cock, flap=1), to(cock, 0.15, tilt=-12)),
        # «Ку-ка-ре-ку!» — на человеческом языке не вышло.
        do(TALE_CROW + 0.05, spray("нотки", NOTES, (cock_x - 12, GROUND - 26), count=5, life=1.2, wide=12, high=12)),
        do(TALE_CROW + 0.9, spray("нотки", NOTES, (cock_x - 12, GROUND - 26), count=5, life=1.2, wide=12, high=12),
           now(KIR, mood=2, gx=1)),
        do(12.0, now(KIR, mood=3), now(TIM, mood=3)),
        do(12.2, now(cock, flap=0), to(cock, 0.15, tilt=0)),
        do(12.55, to(cock, 0.2, tall=0.35)), do(12.75, now(cock, hide=1)),
        do(12.8, now(TIM, mood=0)),
    ]
    for k, name in enumerate(names):
        wake, sleep = TALE_WAKE + 0.14 * k, TALE_SLEEP + 0.16 * k
        steps += [do(wake, now(name, asleep=0, mood=0)), *hop(name, wake, 4),
                  do(8.35 + 0.04 * k, now(name, mood=1)), *hop(name, 8.4 + 0.09 * k, 6),
                  do(9.15, now(name, mood=2)),
                  do(9.95 + 0.05 * k, now(name, mood=1)), *hop(name, 10.0 + 0.08 * k, 6),
                  do(TALE_CROW + 0.25, now(name, mood=0)),
                  do(sleep, now(name, asleep=1, mood=0))]
    say = [(0.2, "tale_k1", KIR), (1.0, "tale_t1", TIM), (5.8, "tale_k2", KIR), (6.5, "tale_k3", KIR),
           (9.2, "tale_r1", cock), (TALE_CROW, "tale_r2", cock)]
    return [cut("tale", 13.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.3, 1.2, 2.6, 4.0, 5.9, 6.6, 7.7, 8.2, 8.6, 9.1, 9.5, 10.1, 10.7, 11.4, 12.0, 12.6, 12.95))]


# ------------------------------------------------------------------ 5. «НАДО МЕЧТАТЬ» (т. 6, с. 171)
DREAM_GROW = (8.05, 8.65)                    # рыба-мечта растёт в два приёма (для звука)
DREAM_BITE, DREAM_POP = 9.5, 12.35           # «АМ!» — и рыба лопнула, как мыльный пузырь


def dream_shots():
    """Кир лежит и мечтает о рыбке, тяпка скучает рядом. Тим: «Кир, работать надо!» — «Ленин пишет: надо мечтать!» Тим
    открывает том 6: «А дальше: „Написал я эти слова и испугался“». — «Испугался? Чего?» А рыба в облачке растёт,
    растёт — и АМ! Кир прячется за Тима: «Тим! Теперь и я испугался!» Рыба лопается, Кир ложится: «Ещё разок!»"""
    cloud, small, big, hoe = "Мечта", "Рыбка", "Рыбища", "Тяпка"
    tim_x, lie_x, hide_x = 5814, 5884, 5799
    sky = (5872, GROUND - 68)
    head = {"x1": 5873, "y1": GROUND - 15}
    jaws, chase = (5868, GROUND - 26), (5852, GROUND - 38)
    steps = [
        stage(thing(hoe, "hoe", (5840, GROUND), spin=7),
              kitty(KIR, lie_x, 1, y=GROUND + 6, mood=4, spin=-90),
              kitty(TIM, tim_x, 1, mood=5, arms=6, **HOLD),
              tome(6, tim_x),
              thing(cloud, "dreamcloud", sky, depth="back", zoom=1.0, **head),
              thing(small, "meal", sky, face=-1, depth="back")),
        # «Кир, работать надо!»
        book_to(0.12, tim_x, RAISED),
        book_to(1.65, tim_x, HOLD),
        # «Ленин пишет: надо мечтать!» — не открывая глаз.
        do(1.8, now(KIR, mood=1)),
        do(2.7, now(KIR, mood=4), spray("сердечки", HEARTS, (sky[0], sky[1] - 6), count=4, life=1.1, wide=14, high=8)),
        # «А дальше: „Написал я эти слова и испугался“.»
        book_to(3.85, tim_x, READ, open=1, line=1),
        do(4.9, now(BOOK, line=2)),
        do(6.4, now(BOOK, line=3), now(TIM, mood=2, gx=1)),
        do(7.3, now(TIM, mood=0)),
        # «Испугался? Чего?» — а рыбка растёт.
        do(7.55, now(KIR, mood=0), spray("что", WHAT, (lie_x - 16, GROUND - 24), count=1, life=0.9)),
        do(7.75, to(small, 0.3, zoom=1.6)),
        do(DREAM_GROW[0], gone(small), thing(big, "trout", sky, face=-1, depth="back", zoom=0.45),
           to(big, 0.2, zoom=0.62)),
        do(DREAM_GROW[1], to(big, 0.22, zoom=1.0), to(cloud, 0.2, zoom=0.0),
           spray("пузыри", BUBBLES, sky, count=8, life=0.8, wide=26, high=12), now(TIM, mood=2, gx=1, gy=-1)),
        book_to(8.75, tim_x, HOLD, open=0, line=0),
        do(9.1, now(big, gape=1), now(KIR, mood=2, gx=0, gy=-1)),
        do(9.15, to(big, 0.3, spin=-38), glide(big, jaws, DREAM_BITE - 9.15)),
        do(DREAM_BITE, now(big, gape=0), {"shake": 3, "sec": 0.2}),
    ]
    # Кир вскакивает и прячется за Тима.
    steps += [
        do(9.28, to(KIR, 0.1, spin=0), glide(KIR, (lie_x - 6, GROUND), 0.1), now(KIR, mood=2)),
        *hop(KIR, 9.28, 9, sec=0.2),
    ]
    away, came = walk(KIR, lie_x - 6, hide_x, 9.4, pace=3.6)
    steps += away + [
        do(9.42, spray("пыль", DUST, (lie_x - 4, GROUND), count=8, life=0.6, wide=14, high=6)),
        do(came, turn(KIR, 1), now(KIR, mood=2, gx=1),
           spray("пот", SWEAT, (hide_x - 2, GROUND - 24), count=5, life=0.8, wide=12, high=8)),
        do(9.75, to(big, 0.35, spin=0), glide(big, chase, 0.5)),
        do(10.0, now(big, gape=1)), do(10.25, now(big, gape=0)),
        # «Тим! Теперь и я испугался!»
        do(10.5, now(big, gape=1)), do(10.8, now(big, gape=0)),
        do(11.1, now(TIM, mood=3)),
        do(11.3, now(big, gape=1)), do(11.6, now(big, gape=0)),
        # Тим тычет в мечту томом — чпок!
        do(12.0, now(big, gape=1)),
        book_to(DREAM_POP - 0.16, tim_x, {"hx": 14, "hy": -17}, sec=0.14),
        do(DREAM_POP, gone(big), spray("мыло", SOAP, chase, count=16, life=0.9, wide=34, high=20),
           spray("рыбки", FISHDIVE, chase, count=5, life=1.0, wide=24, high=12), now(TIM, mood=1), now(KIR, mood=6)),
        book_to(12.65, tim_x, HOLD),
    ]
    back, came = walk(KIR, hide_x, lie_x, 12.6, pace=3.4)
    steps += back + [
        do(came, turn(KIR, 1), now(KIR, mood=1), glide(KIR, (lie_x, GROUND + 6), 0.16), to(KIR, 0.16, spin=-90)),
        # «Ещё разок!»
        do(13.35, to(cloud, 0.4, zoom=1.0), thing(small, "meal", sky, face=-1, depth="back", zoom=0.1)),
        do(13.4, to(small, 0.35, zoom=1.0)),
        do(13.95, now(KIR, mood=4), now(TIM, mood=5)),
    ]
    say = [(0.1, "dream_t1", TIM), (1.8, "dream_k1", KIR), (3.9, "dream_t2", TIM), (7.55, "dream_k2", KIR),
           (10.2, "dream_k3", KIR), (13.2, "dream_k4", KIR)]
    return [cut("dream", 14.3, lens(CAM), steps, say, pre=RUN_UP,
                board=(0.1, 1.0, 2.2, 3.2, 4.6, 6.6, 7.9, 8.3, 8.95, 9.3, 9.45, 9.55, 9.8, 10.6, 11.9, 12.4, 13.0,
                       14.2))]


# ------------------------------------------------------------------ 6. «ВЕРХИ И НИЗЫ» (т. 26, с. 218)
TOPS_SLIDE, TOPS_LAND = 10.75, 11.15         # Кир съезжает по столбу
TOPS_BITE = 11.4
TOPS_CLIMB = (13.5, 14.05)


def tops_shots():
    """Кир погнался за бабочкой и сидит на телеграфном столбе: «Тим! Сними меня отсюда!» — «Лезть не хочу!» — «А я
    слезть не могу!» Тим открывает том 26: «Верхи не могут, низы не хотят… Ленин пишет: революционная ситуация!» —
    и достаёт рыбку. Кир съезжает в тот же миг: «Ситуация изменилась!» А бабочка летит обратно."""
    pole, fly, fish = "Столб", "Бабочка", "Рыбка"
    tim_x, pole_x, eat_x = 5818, 5878, 5846
    high = 76
    roof = GROUND - high
    perch = (pole_x + 6, roof - 27)
    front = {"hx": 11, "hy": -15}
    panels = Panels()
    panels.board(5.5, "tops", at=[px(5822), 34.9], cell=[39, 12], font=9, side=["верхи"], cells=[["не могут"]],
                 ink=[[0, 0, RED]])
    panels.board(6.7, "tops", side=["верхи", "низы"], cells=[["не могут"], ["не хотят"]],
                 ink=[[0, 0, RED], [1, 0, RED]])
    panels.board(11.5, "tops", cells=[["могут!"], ["не хотят"]], ink=[[0, 0, LIT], [1, 0, RED]])
    panels.board(13.3, "tops", remove=True)

    def flutter(points, t0, t1):
        """Бабочка летит через точки, покачиваясь."""
        def make(t):
            k = min(0.9999, max(0.0, (t - t0) / (t1 - t0))) * (len(points) - 1)
            i = int(k)
            a, b, f = points[i], points[i + 1], smooth(k - i)
            y = a[1] + (b[1] - a[1]) * f + 3 * math.sin(math.tau * 1.7 * (t - t0))
            return [{"name": fly, "at": spot((a[0] + (b[0] - a[0]) * f, y)), "face": 1 if b[0] >= a[0] else -1}]
        return each(t0, t1, make)

    def climb(t):
        """Кир лезет по столбу: рывками, перебирая лапками."""
        k = smooth((t - TOPS_CLIMB[0]) / (TOPS_CLIMB[1] - TOPS_CLIMB[0]))
        grab = math.sin(math.tau * 5 * (t - TOPS_CLIMB[0]))
        return [place(KIR, (pole_x, GROUND - high * k)),
                now(KIR, arms=7, hx=5, hy=round(-20 - 4 * grab, 1), kx=2, ky=round(-20 + 4 * grab, 1), tall=1.06)]

    steps = [
        stage(thing(pole, "telegraph", (pole_x, GROUND), high=high),
              kitty(TIM, tim_x, 1, mood=0, arms=6, **HOLD),
              tome(26, tim_x),
              kitty(KIR, pole_x, -1, y=roof, mood=2, gx=-1, gy=1),
              thing(fly, "butterfly", perch, beat=7)),
        *flutter([perch, (5902, roof - 38), (5945, roof - 60)], 0.0, 1.5),
        # «Тим! Сними меня отсюда!»
        do(0.1, now(KIR, arms=6, hx=9, hy=-16)),
        do(1.95, now(KIR, arms=0)),
        # «Лезть не хочу!»
        do(2.1, now(TIM, mood=3)),
        do(2.2, to(TIM, 0.2, tilt=-5)), do(3.0, to(TIM, 0.2, tilt=0)),
        # «А я слезть не могу!»
        do(3.2, now(KIR, mood=5), spray("слёзы", DROPS, (pole_x - 4, roof - 18), count=6, life=1.0, wide=12, high=8)),
        do(4.3, spray("слёзы", DROPS, (pole_x - 4, roof - 18), count=6, life=1.0, wide=12, high=8)),
        # «Верхи не могут, низы не хотят… Ленин пишет: революционная ситуация!»
        book_to(5.4, tim_x, READ, open=1, line=1),
        do(5.45, now(TIM, mood=0), now(KIR, mood=0)),
        do(6.7, now(BOOK, line=2)),
        do(7.9, now(BOOK, line=3)),
        do(8.75, now(BOOK, line=4), now(TIM, mood=2, gx=1, gy=-1), now(KIR, mood=2, gx=-1, gy=1)),
        do(9.0, spray("ах", BANG, (tim_x + 2, GROUND - 38), count=1, life=0.8)),
        # Тим достаёт рыбку: том — за спину.
        do(10.1, now(BOOK, open=0, line=0), glide(BOOK, behind_at(tim_x), 0.14),
           now(TIM, mood=1, arms=7, hx=6, hy=-8, **BEHIND), thing(fish, "meal", (tim_x + 9, GROUND - 9), face=1)),
        do(10.15, to(TIM, 0.16, **front), glide(fish, (tim_x + 17, GROUND - 17), 0.16)),
        do(10.35, now(KIR, mood=6, gape=1),
           spray("сердечки", HEARTS, (pole_x, roof - 28), count=4, life=0.9, wide=10, high=8)),
    ]

    def slide(t):
        k = min(1.0, (t - TOPS_SLIDE) / (TOPS_LAND - TOPS_SLIDE))
        return [place(KIR, (pole_x, roof + high * k * k))]

    steps += each(TOPS_SLIDE, TOPS_LAND, slide) + [
        do(TOPS_SLIDE, now(KIR, gape=0, mood=1, arms=7, hx=5, hy=-24, kx=2, ky=-24)),
        do(TOPS_LAND, spray("пыль", DUST, (pole_x, GROUND), count=9, life=0.6, wide=20, high=6),
           {"shake": 2, "sec": 0.15}, now(KIR, arms=0)),
        do(TOPS_LAND + 0.02, glide(KIR, (eat_x, GROUND), 0.2)), *hop(KIR, TOPS_LAND + 0.02, 12, sec=0.2),
        do(TOPS_BITE - 0.03, now(KIR, gape=1)),
        do(TOPS_BITE, now(fish, bite=1),
           now(KIR, gape=0, mood=1, arms=6, **reach(eat_x, -1, (tim_x + 19, GROUND - 16))),
           spray("чешуя", SPARKS, (tim_x + 18, GROUND - 18), count=6, life=0.6, wide=12, high=8)),
        # «Ситуация изменилась!»
        do(11.6, now(TIM, mood=1)),
        do(12.3, now(fish, bite=2)),
        do(12.7, now(KIR, mood=6)),
        # А вот и бабочка: снова на столб.
        do(12.3, thing(fly, "butterfly", (5945, GROUND - 40), beat=7)),
        *flutter([(5945, GROUND - 40), (5880, GROUND - 24), (5862, GROUND - 30), (5884, GROUND - 60), perch], 12.35,
                 14.05),
        do(13.05, turn(KIR, 1), now(KIR, arms=0, mood=6)),
        do(13.1, now(TIM, arms=7, hx=6, hy=-8)),
        do(13.15, now(fish, hide=1)),
        do(13.25, turn(KIR, 1), glide(KIR, (pole_x, GROUND), 0.22)), *hop(KIR, 13.25, 8, sec=0.22),
        *each(TOPS_CLIMB[0], TOPS_CLIMB[1], climb),
        do(13.4, now(TIM, arms=6, mood=3, **HOLD), glide(BOOK, book_at(tim_x), 0.14)),
        do(TOPS_CLIMB[1], place(KIR, (pole_x, roof)), turn(KIR, -1), now(KIR, arms=0, tall=1.0, mood=2, gx=-1, gy=1)),
        do(14.2, now(TIM, mood=0)),
    ]
    say = [(0.1, "tops_k1", KIR), (2.15, "tops_t1", TIM), (3.25, "tops_k2", KIR), (5.45, "tops_t2", TIM),
           (11.5, "tops_k3", KIR)]
    return [cut("tops", 14.4, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.05, 0.6, 1.2, 2.5, 3.8, 5.8, 7.0, 9.1, 10.3, 10.6, 10.95, 11.2, 11.45, 12.0, 12.8, 13.3, 13.75,
                       14.35))]


# ------------------------------------------------------------------ 7. «ШАГ ВПЕРЁД, ДВА ШАГА НАЗАД» (т. 8, с. 185)
STEP_BEAT = 60 / 132                         # доля музыки: каждый шаг — в долю
STEP_DANCE, STEP_BACK = 9 * STEP_BEAT, 22 * STEP_BEAT      # танец от рыбки и танец обратно
STEP_PX = 12                                 # длина шага
STEP_MOVES = (1, -1, -1, 0)                  # шаг вперёд, два шага назад, хлопок
STEP_BITE = STEP_BACK + 8 * STEP_BEAT + 0.3


def step_shots():
    """Кир уже тянется к рыбкам, а Тим читает вслух: «Ленин. „Шаг вперёд, два шага назад“». — «Это же танец!» Кир
    танцует, и до рыбок всё дальше: на табло два шага, три, четыре. «Стой! Рыбка-то впереди!» — «Тогда — кругом!»
    Он поворачивается спиной и теми же шагами приезжает к рыбкам."""
    dish, pile, snack = "Тарелка", "Рыбки", "Рыбка"
    tim_x, home_x, dish_x = 5800, 5862, 5897
    panels = Panels()

    def left(x):
        """Сколько шагов от Кира до рыбок."""
        n = round((home_x + STEP_PX - x) / STEP_PX) + 1
        return f"{n} шаг" if n == 1 else f"{n} шага" if n < 5 else f"{n} шагов"

    panels.board(2.0, "way", at=[px(5838), 35.4], cell=[46, 12], font=9, head=["до рыбок"], cells=[[left(home_x)]])

    def dance(t0, x, face):
        """Два круга танца от точки x; вперёд — по взгляду. Возвращает приказы и где остановился."""
        steps = []
        for k in range(8):
            t, move = t0 + k * STEP_BEAT, STEP_MOVES[k % 4]
            if move:
                x += move * face * STEP_PX
                steps += [do(t, glide(KIR, (x, GROUND), 0.22), to(KIR, 0.12, tilt=9 * move), now(KIR, mood=1, arms=7,
                             hx=10, hy=-20 if move > 0 else -9, kx=-9, ky=-9 if move > 0 else -20)),
                          do(t + 0.26, to(KIR, 0.12, tilt=0)), *hop(KIR, t, 5, sec=0.22)]
                panels.board(t + 0.05, "way", cells=[[left(x)]], ink=[[0, 0, RED]] if left(x)[0] in "45" else [],
                             quick=True)
            else:
                steps += [do(t, now(KIR, mood=1, arms=7, hx=8, hy=-15, kx=8, ky=-13)),
                          do(t, spray("нотки", NOTES, (x + 8 * face, GROUND - 24), count=4, life=0.9,
                                      wide=14, high=10)),
                          *hop(KIR, t, 3, sec=0.2)]
        return steps, x

    away, far_x = dance(STEP_DANCE, home_x, 1)
    home, near_x = dance(STEP_BACK, far_x, -1)
    done = STEP_BACK + 8 * STEP_BEAT
    grab_x = home_x + STEP_PX
    steps = [
        stage(kitty(TIM, tim_x, 1, mood=0, arms=6, **READ),
              tome(8, tim_x, READ, open=1, line=1),
              thing(dish, "dish", (dish_x, GROUND)),
              thing(pile, "fishpile", (dish_x, GROUND - 2), count=7, ready=1),
              kitty(KIR, home_x, 1, mood=6, arms=6, hx=13, hy=-9)),
        # «Ленин. „Шаг вперёд, два шага назад“.»
        do(1.2, now(BOOK, line=2)),
        do(1.3, now(KIR, mood=0, arms=0), turn(KIR, -1)),
        do(2.1, now(BOOK, line=3)),
        # «Это же танец!»
        do(3.1, turn(KIR, 1), now(KIR, mood=6, **CHEER),
           spray("искры", SPARKS, (home_x, GROUND - 34), count=7, life=0.7, wide=16, high=8)),
        *hop(KIR, 3.15, 6),
        do(3.85, now(KIR, arms=0)),
        *away,
        do(5.0, now(TIM, mood=2, gx=1)),
        do(6.2, now(TIM, mood=0)),
        # «Стой! Рыбка-то впереди!»
        book_to(6.95, tim_x, RAISED, open=0, line=0),
        do(6.95, now(TIM, mood=2, gx=1), spray("ах", BANG, (tim_x + 2, GROUND - 40), count=1, life=0.8)),
        do(STEP_DANCE + 8 * STEP_BEAT, now(KIR, mood=2, gx=1, arms=0)),
        do(8.5, now(TIM, mood=0)),
        # «Тогда — кругом!»
        do(9.15, now(KIR, mood=6)),
        do(9.3, turn(KIR, -1)), do(9.42, turn(KIR, 1)), do(9.54, turn(KIR, -1)), *hop(KIR, 9.2, 6, sec=0.36),
        do(9.6, now(KIR, mood=1)),
        book_to(9.4, tim_x, HOLD),
        *home,
        do(10.9, now(TIM, mood=3)),
        do(12.4, now(TIM, mood=1)),
        # Приехал: рыбка за спиной.
        do(done, turn(KIR, 1), now(KIR, mood=6, arms=6, hx=10, hy=-12)),
        do(done + 0.04, glide(KIR, (grab_x, GROUND), 0.16)), *hop(KIR, done + 0.04, 4, sec=0.16),
        do(STEP_BITE, thing(snack, "meal", (grab_x + 13, GROUND - 13), face=1, bite=1), now(KIR, mood=1, hx=11, hy=-12),
           spray("сердечки", HEARTS, (grab_x, GROUND - 32), count=5, life=0.55, wide=12, high=10)),
        do(done + 0.62, glide(KIR, (home_x, GROUND), 0.2), glide(snack, (home_x + 13, GROUND - 13), 0.2)),
        do(done + 0.75, now(snack, hide=1), now(KIR, mood=6, arms=6, hx=13, hy=-9)),
        book_to(done + 0.5, tim_x, READ, open=1, line=1),
        do(done + 0.6, now(TIM, mood=0)),
    ]
    panels.board(done + 0.1, "way", cells=[["ням!"]], ink=[[0, 0, LIT]], quick=True)
    panels.board(done + 0.72, "way", remove=True)
    say = [(0.1, "step_t1", TIM), (3.15, "step_k1", KIR), (7.0, "step_t2", TIM), (9.15, "step_k2", KIR)]
    return [cut("step", done + 2 * STEP_BEAT, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.05, 1.5, 2.5, 3.4, 4.3, 4.75, 5.2, 5.6, 6.1, 6.6, 7.2, 8.2, 9.5, 10.15, 10.7, 11.2, 12.9,
                       13.75, 14.0, 14.5))]


# ------------------------------------------------------------------ 8. «ВСЕРЬЁЗ И НАДОЛГО» (т. 44, с. 311)
BOX_SHUT, BOX_TIN, BOX_OPEN = 8.85, 9.3, 10.0        # закрыто на обед; ПШИК; крышка нараспашку
BOX_TIM = (10.85, 11.25)                     # Тим прыгает в коробку
BOX_SWAP = (13.2, 13.6)                      # Кир возвращается, Тим вылетает


def box_shots():
    """Кир сидит в коробке. Тим: «Кир, вылезай из коробки!» — «Ленин говорил: всерьёз и надолго!» Тим открывает том
    44: «Там дальше: „…не навсегда“!» — «Закрыто на обед!» — клапаны захлопнулись, внутри ПШИК. Кир выпрыгивает с
    банкой: «Не навсегда!» — а коробка уже занята. Тим: «Всерьёз и надолго!»"""
    back, front, tin = "Коробка-нутро", "Коробка", "Банка"
    tim_x, box_x, out_x = 5816, 5867, 5895
    seat = GROUND - 5
    rim = {"arms": 7, "hx": 11, "hy": -14, "kx": -10, "ky": -14}
    panels = Panels()
    panels.board(3.6, "box", at=[px(5850), 34.6], cell=[24, 12], font=9, side=["всерьёз"], cells=[["да"]],
                 ink=[[0, 0, LIT]])
    panels.board(4.45, "box", side=["всерьёз", "надолго"], cells=[["да"], ["да"]], ink=[[0, 0, LIT], [1, 0, LIT]])
    panels.board(6.8, "box", side=["всерьёз", "надолго", "навсегда"], cells=[["да"], ["да"], ["нет"]],
                 ink=[[0, 0, LIT], [1, 0, LIT], [2, 0, RED]])
    panels.board(13.3, "box", remove=True)
    steps = [
        stage(thing(back, "carton", (box_x, GROUND), part=1),
              kitty(KIR, box_x, -1, y=seat, mood=1, **rim),
              kitty(TIM, tim_x, 1, mood=5, arms=6, **HOLD),
              tome(44, tim_x),
              thing(front, "carton", (box_x, GROUND), part=0)),
        # «Кир, вылезай из коробки!»
        book_to(0.15, tim_x, RAISED),
        do(1.0, now(KIR, mood=3)),
        book_to(2.2, tim_x, HOLD),
        # «Ленин говорил: всерьёз и надолго!»
        do(2.4, now(KIR, mood=1), to(KIR, 0.15, hx=9, hy=-25)),
        do(2.6, now(TIM, mood=0)),
        do(5.0, to(KIR, 0.15, hx=11, hy=-14), now(KIR, mood=4)),
        # «Там дальше: „…не навсегда“!»
        book_to(5.35, tim_x, READ, open=1, line=2),
        do(6.1, now(BOOK, line=3)),
        do(6.8, now(TIM, mood=1), now(BOOK, line=4), now(KIR, mood=2, gx=-1)),
        # «Закрыто на обед!» — клапаны захлопнулись.
        do(7.7, now(KIR, mood=3)),
        do(BOX_SHUT - 0.18, now(KIR, arms=0), to(KIR, 0.16, tall=0.4)),
        do(BOX_SHUT, now(KIR, hide=1), now(front, shut=1), now(back, shut=1),
           spray("пыль", DUST, (box_x, GROUND - 20), count=8, life=0.5, wide=26, high=5)),
        do(BOX_SHUT + 0.05, now(TIM, mood=2, gx=1)),
        do(BOX_TIN, spray("пшик", STEAM, (box_x + 4, GROUND - 22), count=7, life=0.8, wide=10, high=12),
           now(front, shake=1), now(back, shake=1)),
        do(9.6, to(front, 0.12, peek=1.0)),
        do(9.86, now(front, shake=0), now(back, shake=0)),
        book_to(9.5, tim_x, HOLD, open=0, line=0),
        # «Не навсегда!» — выпрыгивает с банкой.
        do(BOX_OPEN, now(front, shut=0, peek=0), now(back, shut=0),
           now(KIR, hide=0, mood=1, arms=7, hx=9, hy=-24, kx=-8, ky=-24),
           to(KIR, 0.1, tall=1.0), turn(KIR, 1), glide(KIR, (out_x, GROUND), 0.4, even=True)),
        *hop(KIR, BOX_OPEN, 26, sec=0.4),
        do(BOX_OPEN + 0.4, thing(tin, "tin", (out_x - 13, GROUND)),
           spray("пыль", DUST, (out_x, GROUND), count=6, life=0.5, wide=14, high=4),
           turn(KIR, -1)),
        # Коробка пустая — Тим уже летит.
        do(10.5, now(TIM, mood=6)),
        do(10.72, to(TIM, 0.1, tall=0.86, wide=1.08)),
        do(BOX_TIM[0], to(TIM, 0.1, tall=1.0, wide=1.0), now(TIM, mood=1, **RAISED)),
        *jump(TIM, (tim_x, GROUND), (box_x, seat), BOX_TIM[0], BOX_TIM[1] - BOX_TIM[0], 30, RAISED),
        do(BOX_TIM[1], spray("пыль", DUST, (box_x, GROUND - 20), count=7, life=0.5, wide=26, high=5),
           now(KIR, mood=2, gx=-1, arms=0)),
        # «Всерьёз и надолго!»
        do(12.3, now(TIM, mood=4)),
        do(12.7, now(KIR, mood=3)),
        # Меняются местами: всё сначала.
        do(BOX_SWAP[0] - 0.12, to(KIR, 0.1, tall=0.86, wide=1.08)),
        do(BOX_SWAP[0], to(KIR, 0.1, tall=1.0, wide=1.0), now(KIR, mood=1),
           glide(KIR, (box_x, seat), BOX_SWAP[1] - BOX_SWAP[0], even=True),
           gone(tin)),
        *hop(KIR, BOX_SWAP[0], 28, sec=BOX_SWAP[1] - BOX_SWAP[0]),
        do(BOX_SWAP[0] + 0.12, now(TIM, mood=2, gx=1)),
        *jump(TIM, (box_x, seat), (tim_x, GROUND), BOX_SWAP[0] + 0.12, 0.36, 24, RAISED),
        do(BOX_SWAP[1], now(KIR, **rim), spray("пыль", DUST, (box_x, GROUND - 20), count=7, life=0.5, wide=26, high=5)),
        do(BOX_SWAP[1] - 0.1, now(TIM, mood=5)),
        book_to(BOX_SWAP[0] + 0.12 + 0.36 + 0.02, tim_x, HOLD),
    ]
    say = [(0.1, "box_t1", TIM), (2.45, "box_k1", KIR), (5.4, "box_t2", TIM), (7.65, "box_k2", KIR),
           (10.05, "box_k3", KIR), (11.25, "box_t3", TIM)]
    return [cut("box", 14.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.05, 1.3, 2.8, 4.6, 5.8, 7.0, 7.9, 8.75, 8.95, 9.4, 9.75, 10.1, 10.25, 10.6, 11.0, 11.5, 12.6,
                       13.35, 13.95))]


# ------------------------------------------------------------------ 9. «ЛЕВ И ЗЕРКАЛО» (т. 17, с. 206)
LION_SEEN, LION_ROAR, LION_SAGE = 5.05, 6.65, 11.45      # лев проступил; рык; в зеркале — Тим с бородой (для звука)


def lion_shots():
    """Тим читает вслух название статьи: «Лев Толстой, как зеркало…» Кир: «Лев? Толстый? В зеркале?» — и из зеркала
    на него глядит лев: «Это же я!» — «Толстой! Лев Николаевич!» — «Лев — это я! А Толстой кто?» Тим заглядывает в
    зеркало — а там он с длинной белой бородой: «Толстой, кажется, я…»"""
    mirror = "Зеркало"
    tim_x, kir_x, near_x, mirror_x = 5806, 5892, 5883, 5850
    look_x = 5816
    chest = {"hx": 5, "hy": -15}
    steps = [
        stage(thing(mirror, "mirror", (mirror_x, GROUND), who=0, seen=0, side=1),
              kitty(TIM, tim_x, 1, mood=0, arms=6, **READ),
              tome(17, tim_x, READ, open=1, line=1),
              kitty(KIR, kir_x, 1, mood=0, arms=6, hx=5, hy=-17)),
        # Кир умывается; «Ленин пишет: „Лев Толстой…“» — навострил ушки.
        *each(0.0, 1.45, lambda t: [now(KIR, hx=5, hy=round(-17 + 2.2 * math.sin(math.tau * 2.2 * t), 2))]),
        do(1.5, now(KIR, mood=2, gx=-1, arms=0), turn(KIR, -1),
           spray("ах", BANG, (kir_x, GROUND - 38), count=1, life=0.6)),
        do(1.4, now(BOOK, line=2)),
        do(2.45, now(BOOK, line=3)),
        # «Лев? Толстый? В зеркале?»
        do(3.4, now(KIR, mood=0, arms=6, **chest)),
        do(4.25, now(KIR, mood=2, gx=-1, gy=1), to(KIR, 0.2, wide=1.16)),
    ]
    there, came = walk(KIR, kir_x, near_x, 4.7)
    steps += there + [
        do(4.95, now(KIR, mood=2, gx=-1, gy=0, arms=6, **aim(near_x, -1, (mirror_x + 16, GROUND - 26)))),
        do(LION_SEEN, now(mirror, who=1, side=1, mood=2, gx=1), to(mirror, 0.5, seen=1.0)),
        do(LION_SEEN + 0.45, spray("искры", SPARKS, (mirror_x, GROUND - 50), count=9, life=0.9, wide=30, high=8),
           now(TIM, mood=2, gx=1)),
        # «Это же я!» — отражение повторяет.
        do(5.85, now(KIR, mood=1, wide=1.0, **CHEER), now(mirror, mood=1, **CHEER)),
        do(LION_ROAR, now(KIR, gape=1, arms=0, mood=0), now(mirror, gape=1, arms=0, mood=0),
           {"shake": 2.5, "sec": 0.45}),
        do(LION_ROAR + 0.5, now(KIR, gape=0, mood=6), now(mirror, gape=0, mood=6)),
        # «Толстой! Лев Николаевич!»
        book_to(7.1, tim_x, RAISED),
        do(7.1, now(TIM, mood=5)),
        do(8.0, now(BOOK, line=4)),
        book_to(9.1, tim_x, READ),
        # «Лев — это я! А Толстой кто?»
        do(9.3, now(KIR, mood=1, arms=6, **chest), now(mirror, mood=1, arms=6, **chest)),
        do(10.4, now(KIR, mood=0, arms=6, **aim(near_x, -1, (tim_x, GROUND - 16))), now(mirror, arms=0),
           now(TIM, mood=2, gx=1)),
        do(10.95, to(mirror, 0.3, seen=0.0)),
        do(11.3, now(KIR, arms=0)),
    ]
    there, came = walk(TIM, tim_x, look_x, 11.0)
    steps += there + [
        do(11.0, now(BOOK, open=0, line=0), glide(BOOK, book_at(look_x), came - 11.0, even=True), now(TIM, **HOLD)),
        do(LION_SAGE - 0.05, now(mirror, who=2, side=-1, seen=0, mood=2, gx=-1, gape=0, arms=0)),
        do(LION_SAGE, to(mirror, 0.45, seen=1.0)),
        do(LION_SAGE + 0.4, now(TIM, mood=2, gx=1), now(KIR, mood=6),
           spray("искры", SPARKS, (mirror_x, GROUND - 50), count=9, life=0.9, wide=30, high=8)),
        # «Толстой, кажется, я…» — гладит бороду, отражение тоже.
        do(12.4, now(mirror, arms=6, hx=6, hy=-12), now(TIM, arms=7, hx=6, hy=-13, **BEHIND),
           glide(BOOK, behind_at(look_x), 0.12)),
        *each(12.5, 13.6, lambda t: [now(TIM, hy=round(-12 + 2.5 * math.sin(math.tau * 1.6 * (t - 12.5)), 2)),
                                     now(mirror, hy=round(-11 + 2.5 * math.sin(math.tau * 1.6 * (t - 12.5)), 2))]),
        do(13.0, now(KIR, mood=1)),
        do(13.65, to(mirror, 0.3, seen=0.0)),
    ]
    back, came = walk(TIM, look_x, tim_x, 13.65, face=1, pace=1.0)
    steps += back + [
        do(13.65, now(TIM, arms=6, mood=0, **READ), now(BOOK, open=1, line=1),
           glide(BOOK, book_at(tim_x, READ), came - 13.65)),
    ]
    home, came = walk(KIR, near_x, kir_x, 13.7, pace=1.0)
    steps += home + [do(came, now(KIR, mood=0, arms=6, hx=5, hy=-17), now(mirror, who=0))]
    say = [(0.1, "lion_t1", TIM), (3.45, "lion_k1", KIR), (5.9, "lion_k2", KIR), (7.15, "lion_t2", TIM),
           (9.3, "lion_k3", KIR), (12.05, "lion_t3", TIM)]
    return [cut("lion", 14.2, lens(CAM), steps, say, pre=RUN_UP,
                board=(0.05, 0.8, 1.7, 3.5, 4.5, 5.3, 5.7, 6.2, 6.85, 7.6, 9.4, 10.6, 11.3, 11.7, 12.2, 12.9, 13.5,
                       14.15))]


# ------------------------------------------------------------------ 10. «ЭЛЕКТРИФИКАЦИЯ» (т. 42, с. 159)
LIGHT_MATCH = 1.65                           # Тим зажигает свечку
LIGHT_RUB, LIGHT_FAST, LIGHT_FULL = 7.95, 10.0, 11.5     # гладит; быстрее; горят все окошки
LIGHT_ZAP = 12.35                            # БЗ-З! — и снова темно
LIGHT_PANES = 16


def light_level(t):
    """Сколько света дают искры в секунду t: 0…1."""
    return smooth((t - LIGHT_RUB - 0.3) / (LIGHT_FULL - LIGHT_RUB - 0.3)) if t < LIGHT_ZAP else 0.0


def light_shots():
    """Темнота, в ней две пары глаз: «Тим, кто выключил свет?» Тим зажигает свечку и читает том 42: «Ленин говорил:
    Советская власть плюс электрификация всей страны!» — «Всей страны? Тогда гладь!» Тим гладит Кира, летят искры —
    в домиках одно за другим загораются окошки, над лужайкой — лампочки. «Быстрее! Вся страна ждёт!» Горит всё — и
    тут искра с носа: БЗ-З! Снова темно."""
    village, garland, shine, dark, box, candle = "Деревня", "Гирлянда", "Сияние", "Тьма", "Ящик", "Свечка"
    tim_eyes, kir_eyes = "Глаза Тима", "Глаза Кира"
    tim_x, far_x, near_x, box_x = 5824, 5874, 5850, 5803
    halo = (5822, GROUND - 22)
    panels = Panels()
    panels.board(8.0, "power", at=[px(5836), 36.5], cell=[52, 12], font=9, head=["свет в окошках"],
                 cells=[["0 из 16"]], tone="screen")
    shown = 0

    def flick(t):
        """Свет прибывает: окошки, лампочки, круг света; трещит, пока Тим гладит."""
        k = light_level(t)
        return [now(village, lit=round(LIGHT_PANES * k + 0.02, 2)), now(garland, lit=round(9 * k + 0.02, 2)),
                now(dark, k=round(1.0 - k, 3), r=round(36 + 120 * k, 1)), now(KIR, puff=round(k, 3)),
                now(shine, k=round(k, 3))]

    def rub(t):
        """Тим гладит Кира по спине: лапка ходит вдоль спины, под конец — вдвое быстрее."""
        rate = 2.2 if t < LIGHT_FAST else 4.2
        start = LIGHT_RUB if t < LIGHT_FAST else LIGHT_FAST
        return [now(TIM, hx=14, hy=round(-12 + 5 * math.cos(math.tau * rate * (t - start)), 2))]

    for k in range(frames_of(LIGHT_FULL - LIGHT_RUB) + 1):
        t = LIGHT_RUB + k / FPS
        lit = int(LIGHT_PANES * light_level(t) + 0.02)
        if lit != shown:
            shown = lit
            panels.board(t, "power", cells=[[f"{lit} из 16"]], ink=[[0, 0, GLOW]] if lit == LIGHT_PANES else [],
                         quick=True)
    panels.board(LIGHT_ZAP, "power", remove=True)
    steps = [
        stage(thing(village, "village", (5856, GROUND + 1), depth="back", lit=0),
              thing(garland, "festoon", (5770, GROUND - 126), depth="back", x1=5942, y1=GROUND - 126, sag=12, count=9,
                    lit=0),
              thing(shine, "halo", (near_x, GROUND - 13), r=24, k=0),
              thing(box, "crate", (box_x, GROUND), w=16, h=9),
              thing(candle, "candle", (box_x, GROUND - 9), lit=0),
              kitty(TIM, tim_x, 1, mood=0, arms=6, **HOLD),
              tome(42, tim_x),
              kitty(KIR, far_x, -1, mood=0),
              thing(dark, "dark", halo, k=1.0, r=0),
              thing(tim_eyes, "eyes", (tim_x, GROUND), depth="over", look=LOOK[TIM], open=1, gx=1),
              thing(kir_eyes, "eyes", (far_x, GROUND), face=-1, depth="over", look=LOOK[KIR], open=1, gx=1)),
        # «Тим, кто выключил свет?» — чирк! свечка.
        do(LIGHT_MATCH, now(candle, lit=1), now(tim_eyes, open=0), now(dark, r=12), to(dark, 0.3, r=36),
           now(TIM, **READ), now(BOOK, open=1, line=1), place(BOOK, book_at(tim_x, READ))),
        # «Ленин говорил: Советская власть плюс электрификация всей страны!»
        do(3.0, now(BOOK, line=2)),
        do(4.4, now(BOOK, line=3)),
        do(5.4, now(BOOK, line=4)),
        do(6.0, now(TIM, mood=6)),
    ]
    # «Всей страны? Тогда гладь!» — Кир выходит на свет и садится спиной к Тиму.
    there, came = walk(KIR, far_x, near_x + 2, 6.85, pace=1.0)
    steps += there + [
        do(6.85, glide(kir_eyes, (near_x + 2, GROUND), came - 6.85, even=True)),
        do(7.15, now(kir_eyes, open=0)),
        do(7.0, now(BOOK, open=0, line=0), glide(BOOK, behind_at(tim_x), 0.15),
           now(TIM, arms=7, hx=9, hy=-12, **BEHIND)),
        do(came, turn(KIR, 1), place(KIR, (near_x, GROUND), sit=1), now(KIR, mood=1)),
        do(7.8, to(TIM, 0.15, hx=14, hy=-7)),
        *each(LIGHT_RUB, LIGHT_ZAP - 0.4, rub),
        *each(LIGHT_RUB, LIGHT_ZAP, flick),
        do(8.9, now(KIR, mood=4)),
        # «Быстрее! Вся страна ждёт!»
        do(9.95, now(KIR, mood=6)),
        do(LIGHT_FULL, now(KIR, mood=1), now(TIM, mood=1),
           spray("искры", SPARKS, (5856, GROUND - 80), count=14, life=1.0, wide=80, high=14)),
        # Искра с носа — и снова темно.
        do(11.95, turn(KIR, -1), now(KIR, mood=6), to(TIM, 0.2, hx=13, hy=-13)),
        do(LIGHT_ZAP, now(dark, k=1.0, r=0), now(village, lit=0), now(garland, lit=0), now(candle, lit=0),
           now(KIR, puff=0), now(shine, k=0),
           spray("разряд", SPARKS, (tim_x + 16, GROUND - 14), count=12, life=0.5, wide=20, high=12),
           {"shake": 3, "sec": 0.2}),
        do(LIGHT_ZAP + 0.12, now(tim_eyes, open=1), now(kir_eyes, open=1, sit=1), place(kir_eyes, (near_x, GROUND))),
        do(LIGHT_ZAP + 0.35, now(kir_eyes, sit=0), glide(kir_eyes, (far_x, GROUND), 0.5)),
        do(LIGHT_ZAP + 0.15, now(TIM, arms=6, **HOLD), place(BOOK, book_at(tim_x)), now(KIR, sit=0),
           place(KIR, (far_x, GROUND))),
    ]
    for k, t in enumerate((8.3, 8.8, 9.3, 9.75, 10.1, 10.4, 10.7, 11.0, 11.3)):
        steps.append(do(t, spray("искры", SPARKS, (near_x - 9, GROUND - 12 - 3 * (k % 3)), count=4 + k // 2, life=0.5,
                                 wide=12, high=9)))
    say = [(0.1, "light_k1", KIR), (1.75, "light_t1", TIM), (6.85, "light_k2", KIR), (10.0, "light_k3", KIR)]
    return [cut("light", 13.3, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.05, 1.0, 1.7, 2.1, 4.0, 6.4, 7.1, 7.8, 8.4, 9.0, 9.6, 10.2, 10.8, 11.3, 11.7, 12.2, 12.4, 12.6,
                       13.2))]


# ------------------------------------------------------------------ ПЛОЩАДКА
DAY = {"time": 0.30, "light": 0.0}
LABS = {
    "glass": DAY, "spiral": DAY, "sack": DAY, "tale": DAY, "dream": DAY, "tops": DAY, "step": DAY, "box": DAY,
    "lion": DAY,
    "light": {"time": 0.72, "light": 1.0},     # сумерки: темноту делает актёр «dark», и зажжённая лужайка нарядная
}


def build(cam, code, shots):
    """Площадка у домика: мирно, без тумана и жителей, свет и камера."""
    lab = LABS[code]
    cam.act([{"setup": {"time": lab["time"], "freeze": True, "rested": True, "fog": False, "peace": True,
                        "clear_inv": True, "quiet_card": True, "decor": False, "reveal": [0, 0, 640, 110]}},
             {"hud": False}])
    cam.act([{"setup": {"teleport": [[S2.ZEL, HOME_X * 16 + 8, GROUND - 11.5]]}}, {"wait": 0.5}])
    npcs = cam.status().get("npcs") or []
    near = [n["idx"] for n in npcs if abs(n["cell"][0] - 365) < 45]
    if near:
        cam.act([{"setup": {"npc_hide": near}}])
    first = shots[0]["lens"][0]
    cam.act([{"setup": D3.cast({"light": lab["light"]}, {"lens": {"at": at(first[1], first[2]), "zoom": first[3]}})},
             {"wait": 0.3}])
    D3.warm_up(cam, shots)


# ------------------------------------------------------------------ ЗАПУСК
SHORTS = {"glass": ("lab", glass_shots), "spiral": ("lab", spiral_shots), "sack": ("lab", sack_shots),
          "tale": ("lab", tale_shots), "dream": ("lab", dream_shots), "tops": ("lab", tops_shots),
          "step": ("lab", step_shots), "box": ("lab", box_shots), "lion": ("lab", lion_shots),
          "light": ("lab", light_shots)}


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
