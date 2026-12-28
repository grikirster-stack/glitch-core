"""Съёмка шортсов «Антенны с котиками» по книге Карла Ротхаммеля «Антенны»: 10–15 секунд, одна мысль из книги,
одна шутка, петля (вертикаль 1080×1920, 60 к/с).

Площадка — тот же луг у домика, что в шортсах физики, информатики, робототехники и «Капитала», и блоки игры.
Котики Тим и Кир и реквизит радиолюбителя — tools/video/antenna_shorts_folk.gd: диполь на столбиках, трансивер,
приёмничек, пеленгатор и рыжая «лиса», волновой канал, тарелка, верша, штырь с катушкой, глобус. Табло — те же,
что в выпусках серии (tools/video/film_fx.gd: Board). Ночь и рассвет — часы самой игры. Каждый ролик — отдельный
запуск игры, их можно снимать одновременно (тогда заранее положи override.cfg — см. docs/video_antenna_shorts.md):

    python3 tools/video/antenna_shorts_director.py --short polar                 # раскадровка
    python3 tools/video/antenna_shorts_director.py --short polar --mode movie    # запись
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
from antenna_shorts_lines import LINES  # noqa: E402
from star3_director import FPS, at, do, cut, frames_of  # noqa: E402

ROOT = D3.ROOT
VID = ROOT / "videos" / "antenna-shorts"
RAW, VOICE = VID / "raw", VID / "voice"
WORK = ROOT / ".work" / "antenna-shorts"
VIEW = "tall"

D3.CAST = "res://tools/video/antenna_shorts_folk.gd"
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
RED = "#D9483B"                              # «нет», «плохо»
CHEER = {"arms": 7, "hx": 9, "hy": -26, "kx": -8, "ky": -26}     # обе лапки вверх, в стороны: «ура!»
LECTURE = {"arms": 6, "hx": 8, "hy": -25}    # «Ротхаммель пишет…» — лапка вверх, как в прошлых шортсах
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


# ------------------------------------------------------------------ 1. «АНТЕННА ЛЁЖА» (4.14)
POLAR_PLAY = 8.45                            # приёмник лёг набок — заиграла музыка (для звука)


def polar_shots():
    """Кир с приёмничком: «Тим, у тебя в эфире одно шипение!» Тим: Ротхаммель пишет — поляризация должна
    совпадать; моя антенна — лёжа (показывает на провод диполя). Кир кладёт приёмник набок: его антенна легла, как
    у Тима, — заиграло! Он ставит приёмник на землю и ложится рядом сам: «Наконец-то наука, где надо лежать!»
    Тим ложится тоже."""
    dipole, waves, box, rig, radio = "Диполь", "Волны", "Ящик", "Трансивер", "Приёмник"
    tim_x, kir_x, lie_x = 5808, 5876, 5892
    rig_x, desk = 5836, GROUND - 10              # трансивер на ящике
    wire = (5832, GROUND - 34)                   # изолятор посередине диполя
    hold = {"hx": 9, "hy": -13}                  # приёмник в лапке перед грудью
    held = paw(kir_x, -1, hold)
    floor_at = (5866, GROUND - 6)                # приёмник на боку: корпус стоит, антенна — вдоль земли
    panels = Panels()
    panels.board(4.2, "pol", at=[px(5844), 35.4], cell=[38, 12], font=9, head=["антенна"], side=["Тим", "Кир"],
                 cells=[["лёжа"], ["стоя"]], ink=[[1, 0, RED]])
    panels.board(8.5, "pol", set=[[1, 0, "лёжа"]], ink=[[0, 0, LIT], [1, 0, LIT]])

    def shiver(t):
        """Кир трясёт приёмник: «одно шипение!»"""
        dx = round(1.2 * math.sin(math.tau * 6.0 * (t - 0.1)), 2)
        return [place(radio, (held[0] + dx, held[1])), now(KIR, hx=round(hold["hx"] - dx, 2), hy=hold["hy"])]

    steps = [
        stage(thing(dipole, "dipole", (wire[0], GROUND), span=52, high=34, fx=rig_x - 6, fy=desk - 13, sag=3),
              thing(waves, "waves", (wire[0], wire[1] + 2), power=0.5, spread=22, reach=46, dir=-28, rate=1.2),
              thing(box, "crate", (rig_x, GROUND), w=24, h=10),
              thing(rig, "rig", (rig_x, desk), on=1, freq=145, dec=0, tx=1, level=0.75),
              kitty(TIM, tim_x, 1, mood=1),
              kitty(KIR, kir_x, -1, mood=5, arms=6, **hold),
              thing(radio, "radio", held, face=-1, noise=1.0)),
        *each(0.1, 2.0, shiver),
        do(2.05, place(radio, held), now(KIR, **hold)),
        # «Ротхаммель пишет: поляризация должна совпадать.»
        do(2.5, now(TIM, mood=0, **LECTURE)),
        do(4.2, now(TIM, arms=0)),
        do(4.4, now(KIR, mood=0)),
        # «Моя антенна — лёжа!» — Тим показывает на провод над головой.
        do(6.4, now(TIM, mood=1, arms=6, **aim(tim_x, 1, wire))),
        do(7.9, now(TIM, arms=0)),
        # Кир кладёт приёмник набок: антенна легла, как у Тима, — заиграло.
        do(7.95, now(KIR, mood=3)),
        do(8.15, to(radio, 0.3, spin=90)),
        do(POLAR_PLAY, now(radio, noise=0.0, play=1), now(KIR, mood=1)),
        # «Заиграло!»
        do(8.7, now(KIR, mood=6)),
        # Приёмник — на землю, и Кир ложится рядом: на спину, головой к музыке.
        do(9.45, now(KIR, mood=1), to(KIR, 0.25, **aim(kir_x, -1, (floor_at[0], floor_at[1] - 1))),
           glide(radio, floor_at, 0.25)),
        do(9.75, now(KIR, arms=0), turn(KIR, 1), glide(KIR, (lie_x, GROUND + 6), 0.3), to(KIR, 0.3, spin=-90)),
        # «Наконец-то наука, где надо лежать!»
        do(10.3, now(KIR, mood=1)),
        do(12.5, now(KIR, mood=4)),
        # Тим ложится тоже: на спину, головой к краю кадра.
        do(12.9, now(TIM, mood=4), glide(TIM, (tim_x + 4, GROUND + 6), 0.3), to(TIM, 0.3, spin=-90)),
        do(13.35, spray("мур", PURR, (lie_x - 12, GROUND - 14), count=3, life=0.9, wide=8, high=6)),
    ]
    for t in (8.5, 9.8, 11.1, 12.4, 13.6):
        where = (held[0] - 2, held[1] - 9) if t < 9.5 else (floor_at[0] - 3, floor_at[1] - 9)
        steps.append(do(t, spray("нотки", NOTES, where, count=4, life=1.3, wide=10, high=10)))
    say = [(0.10, "polar_k1", KIR), (2.5, "polar_t1", TIM), (8.7, "polar_k2", KIR), (10.3, "polar_k3", KIR)]
    return [cut("polar", 14.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.0, 2.6, 4.6, 6.6, 8.0, 8.3, 8.6, 9.6, 9.9, 10.5, 12.0, 13.1, 13.5, 13.95))]


# ------------------------------------------------------------------ 2. «ОХОТА НА ЛИС» (28.3)
MORSE = {"M": "--", "O": "---", "E": ".", "C": "-.-.", "Q": "--.-", "D": "-..", "X": "-..-", "U": "..-", "R": ".-."}
DIT = 0.1                                    # секунда на точку: «лиса» передаёт медленно, её разберёт и новичок


def morse_marks(word):
    """Нажатия ключа (начало, конец) в точках и длина круга: тире — три точки, паузы — одна, три и семь."""
    marks, u = [], 0
    for ci, ch in enumerate(word):
        signs = MORSE[ch]
        for si, sign in enumerate(signs):
            size = 3 if sign == "-" else 1
            marks.append((u, u + size))
            u += size + (1 if si < len(signs) - 1 else 0)
        u += 3 if ci < len(word) - 1 else 7
    return marks, u


FOX_MARKS, FOX_UNITS = morse_marks("MOE")    # позывной первой «лисы»: 32 точки на круг


def fox_keying(t):
    """Ключ «лисы» в секунду t ролика: 1 — тон звучит."""
    u = (t / DIT) % FOX_UNITS
    return 1.0 if any(a <= u < b for a, b in FOX_MARKS) else 0.0


def fox_yaw(t):
    """Поворот ферритовой антенны Кира, °: 90 — стержень смотрит на зрителя (лиса слева или справа слышна громко),
    0 — лежит поперёк кадра, вдоль линии «Тим — рюкзак»: в обе стороны тишина."""
    if t < 5.2:
        return 90.0 + 50.0 * math.sin(math.tau * 0.45 * t)
    start = 90.0 + 50.0 * math.sin(math.tau * 0.45 * 5.2)
    return start * (1.0 - smooth((t - 5.2) / 0.7))


def fox_loud(t):
    """Громкость морзянки в пеленгаторе 0…1."""
    return fox_keying(t) * abs(math.sin(math.radians(fox_yaw(t))))


FOX_OUT = 9.0                                # «лиса» выглядывает из рюкзака


def fox_shots():
    """Кир охотится на лис с пеленгатором — пищит морзянка «MOE». Тим: Ротхаммель пишет — крути антенну; замолчит —
    смотрит на лису. Кир крутит: тишина, а стержень смотрит прямо на Тима. «Тим, лиса — это ты!» Тим: антенна
    смотрит в обе стороны! — и из рюкзачка Кира (прутик-антенна торчит из него с первого кадра) выглядывает рыжая
    «лиса» с мигающей лампочкой. Кир кружится, ищет её за спиной: «Ой! Я же лису в рюкзак положил!»"""
    finder, fox = "Пеленгатор", "Лиса"
    tim_x, kir_x, near_x = 5806, 5862, 5850
    grip = {"arms": 7, "hx": 10, "hy": -7, "kx": 7, "ky": -8}
    panels = Panels()
    panels.board(8.1, "fox", at=[px(5826), 35.4], cell=[64, 12], font=9, head=["антенна молчит —"],
                 cells=[["лиса впереди"], ["или сзади"]], grow=1.0)
    panels.board(10.9, "fox", ink=[[1, 0, LIT]])

    def finder_at(x, face):
        """Пеленгатор в лапках у пояса: мордочку не закрывает."""
        return (x + 10 * face, GROUND - 7)

    def bag_at(x, face):
        """Рюкзачок с «лисой» — за спиной, против взгляда; «лиса» видна из-за головы целиком."""
        return (x - 13 * face, GROUND - 4)

    def signal(t):
        return [now(finder, yaw=round(fox_yaw(t), 1), level=round(fox_loud(t), 2)),
                now(fox, lamp=fox_keying(t))]

    def spin_round(face):
        """Кир оборачивается: пеленгатор — в лапках перед ним, рюкзак с «лисой» — снова за спиной."""
        return [turn(KIR, face), place(finder, finder_at(near_x, face)), turn(finder, face),
                place(fox, bag_at(near_x, face)), turn(fox, -face)]

    steps = [
        stage(kitty(TIM, tim_x, 1, mood=0),
              thing(fox, "fox", bag_at(kir_x, -1), face=1, rise=0),
              kitty(KIR, kir_x, -1, mood=1, **grip),
              thing(finder, "finder", finder_at(kir_x, -1), face=-1, yaw=90, level=0)),
        *each(0.0, 13.6, signal),
        # «Ротхаммель пишет: крути антенну. Замолчит — смотрит на лису.»
        do(0.2, now(TIM, **LECTURE)),
        do(1.7, now(TIM, arms=0)),
        do(3.5, now(KIR, mood=0)),
        # Тишина: стержень смотрит на Тима. «Тим, лиса — это ты!»
        do(5.9, now(KIR, mood=3)),
    ]
    there, came = walk(KIR, kir_x, near_x, 6.0, face=-1)
    steps += there + [
        do(6.0, glide(finder, finder_at(near_x, -1), came - 6.0, even=True),
           glide(fox, bag_at(near_x, -1), came - 6.0, even=True)),
        do(6.2, now(TIM, mood=2, gx=1, gy=0)),
        # «Антенна смотрит в обе стороны!» — Тим показывает вперёд и назад, потом на рюкзак.
        do(7.9, now(TIM, mood=0, gx=0, gy=0, arms=7, hx=11, hy=-17, kx=-9, ky=-17)),
        do(8.85, now(TIM, arms=6, **aim(tim_x, 1, (bag_at(near_x, -1)[0], GROUND - 17)))),
        do(FOX_OUT, to(fox, 0.3, rise=9)),
        do(9.4, now(TIM, mood=3)),
        # Кир ищет «лису» за спиной — кружится, а она всё сзади.
        do(9.85, now(KIR, mood=2), spray("ах", BANG, (near_x, GROUND - 36), count=1, life=0.6), *spin_round(1)),
        do(10.15, *spin_round(-1)),
        # «Ой! Я же лису в рюкзак положил!»
        do(10.45, *spin_round(1)),
        do(10.75, *spin_round(-1)),
        do(11.1, now(KIR, mood=1)),
        do(11.3, now(TIM, arms=0, mood=5)),
        do(12.9, now(KIR, mood=6)),
    ]
    say = [(0.10, "fox_t1", TIM), (5.9, "fox_k1", KIR), (7.9, "fox_t2", TIM), (10.4, "fox_k2", KIR)]
    return [cut("fox", 13.6, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 0.6, 2.0, 3.3, 5.0, 5.9, 6.6, 8.0, 9.1, 9.5, 9.9, 10.2, 10.5, 11.5, 13.0, 13.55))]


# ------------------------------------------------------------------ 3. «ГОВОРИ КОРОЧЕ» (2.10.4.2)
# Метеоры: (вспыхнул, откуда, куда). След светится около секунды и гаснет — радио отражается, пока он светится.
METEORS = [(0.15, (5826, 540), (5876, 556)), (3.95, (5832, 546), (5884, 560)),
           (9.3, (5820, 538), (5868, 552)), (12.6, (5836, 542), (5888, 557))]
METEOR_FLY, METEOR_HOLD, METEOR_FADE = 0.45, 0.7, 0.4
METEOR_ANSWER = 10.6                         # «Приветпока!» долетело — ответ


def meteor_shots():
    """Ночь, маленький волновой канал смотрит в небо. Тим: Ротхаммель пишет — радио отражается от следа метеора!
    Чирк — Кир хватает микрофон: «Алло! Меня зовут Кир, я живу на ферме…» — след погас, связь обрывается на
    полуслове, в трансивере треск. Тим: след живёт доли секунды, говори короче! Новый метеор — «Приветпока!» — ответ
    пришёл. Кир зажмуривается: «И желание загадал!»"""
    yagi, box, rig, mic, beam, cable = "Яги", "Ящик", "Трансивер", "Микрофон", "Луч", "Кабель"
    tim_x, kir_x, mast_x = 5798, 5866, 5814
    rig_x, desk = 5840, GROUND - 10
    tilt, small = 50, 0.6
    pivot = (mast_x, GROUND - 30)
    nose = (pivot[0] + 15 * math.cos(math.radians(tilt)), pivot[1] - 15 * math.sin(math.radians(tilt)))
    far = (5935, 584)
    hold = {"hx": 7, "hy": -17}
    held = paw(kir_x, -1, hold)
    panels = Panels()
    panels.board(1.6, "met", at=[px(5869), 37.6], cell=[36, 11], font=9, side=["высота"], cells=[["100 км"]])
    panels.board(6.9, "met", side=["высота", "живёт"], cells=[["100 км"], ["< 1 с"]], ink=[[1, 0, RED]])

    def trail_mid(n):
        a, b = METEORS[n][1], METEORS[n][2]
        return ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)

    def streak(n):
        t, a, b = METEORS[n]
        name = f"Метеор{n + 1}"
        return [do(t, thing(name, "meteor", a, x1=b[0], y1=b[1], k=0.0, trail=1.0), to(name, METEOR_FLY, k=1.0)),
                do(t + METEOR_FLY + METEOR_HOLD, to(name, METEOR_FADE, trail=0.0)),
                do(t + METEOR_FLY + METEOR_HOLD + METEOR_FADE + 0.05, gone(name))]

    def link(n, sec):
        """Луч: антенна → след → дальний корреспондент за краем кадра; гаснет вместе со следом."""
        t = METEORS[n][0] + METEOR_FLY * 0.6
        mid = trail_mid(n)
        name = f"{beam}{n}"
        return [do(t, thing(name, "beam", nose, x1=mid[0], y1=mid[1], x2=far[0], y2=far[1], k=0.0),
                   to(name, 0.2, k=1.0)),
                do(t + sec, to(name, 0.3, k=0.0)),
                do(t + sec + 0.35, gone(name))]

    def hiss(t):
        """Шкала трансивера: в пустом эфире — треск, пока говорит Кир — передача, в ответ — сигнал."""
        talking = 4.2 <= t < 6.5 or 9.8 <= t < 10.5
        if METEOR_ANSWER <= t < 11.4:
            level = 0.85 + 0.15 * wobble(t, 3)
        elif talking:
            level = 0.55 + 0.1 * wobble(t, 2)
        else:
            level = 0.12 + 0.18 * wobble(math.floor(t * 12) / 12, 1)
        return [now(rig, level=round(level, 2), tx=1 if talking else 0)]

    steps = [
        stage(thing(yagi, "yagi", (mast_x, GROUND), high=30, tilt=tilt, zoom=small),
              thing(cable, "coax", (mast_x + 1, GROUND - 22), x1=rig_x - 12, y1=desk - 6, sag=3),
              thing(box, "crate", (rig_x, GROUND), w=24, h=10),
              thing(rig, "rig", (rig_x, desk), on=1, freq=144, dec=0, level=0.2),
              kitty(TIM, tim_x, 1, mood=0),
              kitty(KIR, kir_x, -1, mood=1, arms=6, **hold),
              thing(mic, "mic", held, face=-1, x1=rig_x + 12, y1=desk - 4, sag=4)),
        *each(0.0, 13.6, hiss),
        # «Ротхаммель пишет: радио отражается от следа метеора!» — Тим показывает в небо.
        do(0.4, now(TIM, arms=6, **aim(tim_x, 1, trail_mid(0)))),
        do(1.6, now(TIM, **LECTURE)),
        do(2.9, now(TIM, arms=0)),
        do(3.95, now(KIR, mood=6)),
        # «Алло! Меня зовут Кир, я живу на ферме…» — след погас, в эфире треск.
        do(4.2, now(KIR, mood=1)),
        do(5.6, now(TIM, mood=2, gx=1, gy=0)),
        # «След живёт доли секунды. Говори короче!»
        do(6.6, now(TIM, mood=0, gx=0, gy=0, **LECTURE), now(KIR, mood=2)),
        do(8.0, now(TIM, arms=6, **aim(tim_x, 1, trail_mid(2)))),
        do(8.9, now(TIM, arms=0)),
        do(9.0, now(KIR, mood=3)),
        # «Приветпока!» — и ответ: зелёная лампочка.
        do(9.8, now(KIR, mood=1)),
        do(METEOR_ANSWER, now(rig, ok=1), now(KIR, mood=6), now(TIM, mood=1),
           spray("искры", SPARKS, (rig_x + 8, desk - 16), count=7, life=0.8, wide=10, high=8)),
        # «И желание загадал!» — зажмурился, лапки с микрофоном у груди.
        do(11.0, now(KIR, mood=4, arms=7, kx=5, ky=-16, **hold)),
        do(12.0, now(rig, ok=0)),
    ]
    for n in range(len(METEORS)):
        steps += streak(n)
    steps += link(1, 1.0) + link(2, 1.3)
    say = [(0.3, "meteor_t1", TIM), (4.2, "meteor_k1", KIR), (6.6, "meteor_t2", TIM), (9.8, "meteor_k2", KIR),
           (11.0, "meteor_k3", KIR)]
    return [cut("meteor", 13.6, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.2, 0.5, 1.0, 2.0, 4.1, 4.6, 5.4, 6.2, 7.2, 9.5, 9.9, 10.7, 11.5, 12.8, 13.55))]


# ------------------------------------------------------------------ 4. «ТАНЕЦ ДОЖДЯ» (2.10.4.3)
RAIN_DANCE = (5.8, 7.6)                      # Кир пляшет: бубен в звуке
RAIN_HOPS = (5.8, 6.16, 6.52, 6.88, 7.24)    # его подскоки
RAIN_ENCORE = (13.3, 13.755)                 # Тим пляшет: подскок на каждую долю музыки серии (132 уд/мин)
RAIN_CLOUD, RAIN_START = 6.3, 7.35           # тучка собирается, дождь льёт
RAIN_LINK = 8.0                              # тарелка повернулась к тучке — связь


def rain_shots():
    """Тарелка на мачте. Тим: Ротхаммель пишет — сантиметровые волны отражаются от дождя. Кир: «Дождь? Сейчас
    будет!» — танец дождя, и над ним собирается тучка. Льёт; Тим наводит тарелку на тучку — луч уходит за край
    кадра: «Есть связь! Шестьсот километров!» Мокрый Кир: «В следующий раз танцуешь ты…» — и Тим пускается в пляс."""
    dish, box, rig, cloud, beam = "Тарелка", "Ящик", "Трансивер", "Тучка", "Луч"
    tim_x, kir_x, dish_x = 5800, 5878, 5820
    rig_x, desk = 5847, GROUND - 8
    sky = (kir_x, GROUND - 46)                   # низ тучки — над Киром
    middle = (sky[0], sky[1] - 7)
    head = (dish_x, GROUND - 16)                 # где тарелка крепится к мачте
    look = round(math.degrees(math.atan2(head[1] - middle[1], middle[0] - head[0])))
    focus = (head[0] + 11 * math.cos(math.radians(look)), head[1] - 11 * math.sin(math.radians(look)))
    far = (5935, 646)                            # дождь рассеивает луч: дальше он идёт вниз, за горизонт
    panels = Panels()
    panels.board(2.0, "rain", at=[px(5837), 35.2], cell=[34, 12], font=9, side=["волна"], cells=[["3 см"]])
    panels.board(9.4, "rain", side=["волна", "дальность"], cells=[["3 см"], ["600 км"]], ink=[[1, 0, LIT]])

    def meter(t):
        level = 0.1 + 0.08 * wobble(math.floor(t * 10) / 10, 4) if t < RAIN_LINK else 0.7 + 0.25 * wobble(t, 5)
        return [now(rig, level=round(level, 2))]

    steps = [
        stage(thing(dish, "parabola", (dish_x, GROUND), aim=18),
              thing(box, "crate", (rig_x, GROUND), w=22, h=8),
              thing(rig, "rig", (rig_x, desk), on=1, freq=10.4, dec=1, level=0.1),
              kitty(TIM, tim_x, 1, mood=0),
              kitty(KIR, kir_x, -1, mood=0)),
        *each(0.0, 14.2, meter),
        # «Ротхаммель пишет: сантиметровые волны отражаются от дождя.»
        do(0.2, now(TIM, **LECTURE)),
        do(1.6, now(TIM, arms=6, **aim(tim_x, 1, head))),
        do(3.6, now(TIM, arms=0)),
        # «Дождь? Сейчас будет!»
        do(4.4, now(KIR, mood=6)),
        do(5.75, now(KIR, mood=1, **CHEER)),
        # Танец дождя — над Киром собирается тучка.
        do(RAIN_CLOUD, thing(cloud, "raincloud", sky, zoom=0.0, rain=0.0, floor=46), to(cloud, 1.0, zoom=1.0)),
        do(RAIN_START, to(cloud, 0.4, rain=1.0)),
        do(7.5, to(KIR, 1.2, wet=1.0)),
        do(7.6, now(KIR, arms=0, mood=2), to(KIR, 0.15, tilt=0)),
        # Тим наводит тарелку на тучку: «Есть связь! Шестьсот километров!»
        do(7.65, now(TIM, arms=6, **aim(tim_x, 1, (head[0] - 4, head[1]))), to(dish, 0.4, aim=look)),
        do(RAIN_LINK, now(rig, ok=1), thing(beam, "beam", focus, x1=middle[0], y1=middle[1], x2=far[0], y2=far[1],
                                            k=0.0), to(beam, 0.3, k=1.0)),
        do(8.1, now(TIM, mood=1, **CHEER)), *hop(TIM, 8.15, 4),
        do(9.3, now(TIM, arms=0)),
        do(9.0, now(KIR, mood=5)),
        # «В следующий раз танцуешь ты…» — Кир отряхивается.
        do(12.3, spray("брызги", DROPS, (kir_x, GROUND - 16), count=10, life=0.7, wide=18, high=8)),
        do(12.3, to(KIR, 0.08, tilt=7)), do(12.4, to(KIR, 0.08, tilt=-7)), do(12.5, to(KIR, 0.08, tilt=6)),
        do(12.6, to(KIR, 0.1, tilt=0)),
        # Тим пускается в пляс.
        do(13.3, now(TIM, mood=1, **CHEER)),
    ]
    for i, t in enumerate(RAIN_HOPS):
        side = 1 if i % 2 == 0 else -1
        steps += [do(t, to(KIR, 0.12, tilt=8 * side))] + hop(KIR, t, 4, 0.3)
    for i, t in enumerate(RAIN_ENCORE):
        steps += [do(t, to(TIM, 0.12, tilt=-8 if i % 2 == 0 else 8))] + hop(TIM, t, 4, 0.3)
    say = [(0.1, "rain_t1", TIM), (4.4, "rain_k1", KIR), (8.0, "rain_t2", TIM), (11.2, "rain_k2", KIR)]
    return [cut("rain", 14.2, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.0, 2.2, 4.5, 5.9, 6.5, 7.0, 7.5, 8.0, 8.3, 9.5, 11.3, 12.4, 13.4, 14.15))]


# ------------------------------------------------------------------ 5. «ВЕРША» (12.2.2.1, 4.11)
TRAP_BITES = (9.15, 9.45)                    # ам, ам


def trap_shots():
    """Кир сидит у антенны-верши, как рыбак: «Тим, а рыба в твою вершу когда заплывёт?» Тим: «Это антенна!
    Ротхаммель пишет: чем толще антенна, тем шире полоса.» Кир съедает свой обед и становится круглым: «Тогда после
    обеда я — широкополосный!»"""
    cage, lunch = "Верша", "Обед"
    tim_x, kir_x, cage_x = 5810, 5878, 5846
    lunch_at = (kir_x - 11, GROUND - 3)          # обед лежит у лапок
    mouth = (kir_x - 9, GROUND - 15)             # сидящий Кир: рыбка у рта
    panels = Panels()
    panels.board(6.0, "trap", at=[px(5852), 35.0], cell=[40, 11], font=9, head=["полоса"], side=["тонкая", "толстая"],
                 cells=[["узкая"], ["широкая"]], grow=1.2)
    panels.board(11.3, "trap", side=["тонкая", "толстая", "сытый Кир"], cells=[["узкая"], ["широкая"], ["шире всех"]],
                 ink=[[2, 0, LIT]])
    steps = [
        stage(thing(cage, "cage", (cage_x, GROUND), high=40),
              kitty(TIM, tim_x, 1, mood=0),
              kitty(KIR, kir_x, -1, sit=1, mood=0),
              thing(lunch, "meal", lunch_at, face=-1)),
        # «Тим, а рыба в твою вершу когда заплывёт?»
        do(0.1, now(KIR, mood=3)),
        # «Это антенна!»
        do(2.8, now(TIM, mood=2), spray("ах", BANG, (tim_x + 2, GROUND - 38), count=1, life=0.7)),
        *hop(TIM, 2.85, 4),
        # «Ротхаммель пишет: чем толще антенна, тем шире полоса.»
        do(3.9, now(TIM, mood=0, **LECTURE)),
        do(5.4, now(TIM, arms=6, **aim(tim_x, 1, (cage_x, GROUND - 24)))),
        do(7.4, now(KIR, mood=0)),
        do(8.5, now(TIM, arms=0)),
        # Кир обедает: рыбка — в лапку, ам, ам.
        do(8.6, now(KIR, arms=6, **aim(kir_x, -1, lunch_at, shoulder=SIT_SHOULDER))),
        do(8.8, to(KIR, 0.25, **aim(kir_x, -1, (mouth[0] - 1, mouth[1] + 1), shoulder=SIT_SHOULDER)),
           glide(lunch, mouth, 0.25), to(lunch, 0.25, spin=-25)),
        do(TRAP_BITES[0], now(lunch, bite=1), now(KIR, gape=1)),
        do(TRAP_BITES[0] + 0.15, now(KIR, gape=0)),
        do(TRAP_BITES[1], now(lunch, bite=2), now(KIR, gape=1)),
        do(TRAP_BITES[1] + 0.15, now(KIR, gape=0)),
        do(9.8, now(lunch, hide=1), now(KIR, arms=0, mood=1), to(KIR, 0.45, wide=1.3)),
        do(9.9, spray("сердечки", HEARTS, (kir_x, GROUND - 28), count=4, life=1.0, wide=8, high=10)),
        # «Тогда после обеда я — широкополосный!»
        do(10.2, now(KIR, mood=6)),
        do(12.4, now(TIM, mood=5)),
    ]
    say = [(0.1, "trap_k1", KIR), (2.8, "trap_t1", TIM), (10.2, "trap_k2", KIR)]
    return [cut("trap", 13.5, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.5, 2.9, 4.2, 5.6, 6.6, 7.6, 8.7, 9.0, 9.2, 9.5, 9.9, 10.5, 11.6, 12.6, 13.45))]


# ------------------------------------------------------------------ 6. «ОТРЕЖУ ЕЩЁ» (9.1.1)
TRIM_SNIPS = (5.45, 6.5, 9.05)               # чик, чик, чик
TRIM_RIGHT = (52, 47, 42, 34)                # правая половинка диполя до и после каждого надреза, px
TRIM_SWR = (3.0, 1.7, 1.1, 4.5)              # КСВ на приборе


def trim_shots():
    """Диполь между столбиками, внизу — измеритель КСВ. Тим: Ротхаммель пишет — режь диполь с запасом, а потом
    подрезай по прибору. Кир с кусачками: «Чик!» — КСВ лучше; чик — ещё лучше. Тим: «Стоп! Идеально!» Кир: «Чик!» —
    стрелка в красном. «Отрезал три раза — а она всё короткая!» — и снова тянется кусачками."""
    dipole, meter, cutters = "Диполь", "КСВ-метр", "Кусачки"
    mid, span, high, left = 5852, 112, 22, 42
    wire_y = GROUND - high
    tim_x, meter_x = 5808, 5830
    grip = {"arms": 6, "hx": 6, "hy": -19}       # кусачки у конца провода
    low = {"arms": 6, "hx": 9, "hy": -12}        # кусачки наготове
    needles = [round(1 - 1 / swr, 3) for swr in TRIM_SWR]
    marks = [f"{swr:.1f}".replace(".", ",") for swr in TRIM_SWR]
    panels = Panels()
    panels.board(3.6, "swr", at=[px(5838), 35.6], cell=[30, 13], font=9, title="КСВ", cells=[[marks[0]]])
    panels.board(5.75, "swr", set=[[0, 0, marks[1]]])
    panels.board(6.85, "swr", set=[[0, 0, marks[2]]], ink=[[0, 0, LIT]])
    panels.board(9.35, "swr", set=[[0, 0, marks[3]]], ink=[[0, 0, RED]])

    def kir_at(n):
        """Кир стоит так, чтобы губки кусачек доставали до конца провода после n надрезов."""
        return mid + TRIM_RIGHT[n] - 13

    def cutters_at(x):
        return (x + 9, wire_y + 2)

    def ready(x, face):
        """Кусачки в опущенной лапке."""
        return (x + 10 * face, GROUND - 12)

    def snip(n):
        t = TRIM_SNIPS[n]
        cut_from, cut_to = mid + TRIM_RIGHT[n + 1], mid + TRIM_RIGHT[n]
        piece = f"Обрезок{n + 1}"
        centre = ((cut_from + cut_to) / 2, wire_y)
        land = (centre[0] + 4, GROUND - 1)
        return [do(t, to(cutters, 0.06, snip=1.0)),
                do(t + 0.06, now(dipole, right=TRIM_RIGHT[n + 1]),
                   thing(piece, "scrap", centre, len=cut_to - cut_from)),
                do(t + 0.14, to(cutters, 0.1, snip=0.0)),
                *tumble(piece, centre, land, t + 0.06, 0.4, 170),
                do(t + 0.2, to(meter, 0.5, needle=needles[n + 1]))]

    def step_left(t, n):
        """После надреза Кир переступает к новому концу провода."""
        x = kir_at(n)
        return [do(t, now(KIR, walk=1, gait=1.9), glide(KIR, (x, GROUND), 0.2, even=True),
                   glide(cutters, cutters_at(x), 0.2, even=True)),
                do(t + 0.2, now(KIR, walk=0, gait=0))]

    steps = [
        stage(thing(dipole, "dipole", (mid, GROUND), span=span, high=high, left=left, right=TRIM_RIGHT[0],
                    fx=meter_x + 7, fy=GROUND - 3, sag=6),
              thing(meter, "swr", (meter_x, GROUND), needle=needles[0]),
              kitty(TIM, tim_x, 1, mood=0),
              kitty(KIR, kir_at(0), -1, mood=1, **low),
              thing(cutters, "cutters", ready(kir_at(0), -1), face=-1, spin=20)),
        # «Ротхаммель пишет: режь диполь с запасом, а потом подрезай по прибору.»
        do(0.2, now(TIM, **LECTURE)),
        do(1.5, now(TIM, arms=0)),
        do(3.35, now(TIM, arms=6, **aim(tim_x, 1, (meter_x, GROUND - 10)))),
        do(5.0, now(TIM, arms=0)),
        # Кир — к проводу: кусачки на конце. «Чик!»
        do(5.0, turn(KIR, 1), now(KIR, mood=3, **grip), turn(cutters, 1),
           place(cutters, cutters_at(kir_at(0)), spin=-25)),
        *snip(0),
        *step_left(5.9, 1),
        *snip(1),
        # «Стоп! Идеально!»
        do(7.0, now(TIM, mood=1, **CHEER)),
        *step_left(7.7, 2),
        do(8.6, now(TIM, arms=0)),
        # «Чик!» — стрелка в красном.
        *snip(2),
        do(9.2, now(TIM, mood=2, gx=1, gy=0), spray("ах", BANG, (tim_x + 2, GROUND - 38), count=1, life=0.7)),
        *step_left(9.5, 3),
        # «Отрезал три раза — а она всё короткая!»
        do(9.9, turn(KIR, -1), now(KIR, mood=2, **low), turn(cutters, -1), place(cutters, ready(kir_at(3), -1), spin=20)),
        do(11.8, now(KIR, mood=5)),
        do(12.2, now(TIM, mood=5, gx=0, gy=0)),
        # И снова тянется кусачками к проводу.
        do(13.3, turn(KIR, 1), now(KIR, mood=3, **grip), turn(cutters, 1),
           place(cutters, cutters_at(kir_at(3)), spin=-25)),
    ]
    say = [(0.1, "trim_t1", TIM), (5.4, "trim_k1", KIR), (7.0, "trim_t2", TIM), (9.0, "trim_k2", KIR),
           (10.2, "trim_k3", KIR)]
    return [cut("trim", 14.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.0, 3.7, 5.2, 5.5, 5.8, 6.55, 7.1, 8.0, 9.1, 9.45, 10.0, 11.0, 12.5, 13.5, 13.95))]


# ------------------------------------------------------------------ 7. «ДИРЕКТОР» (17.2)
YAGI_TX, YAGI_HIT = 10.45, 10.9              # Тим жмёт «передачу» — волна докатилась до Кира


def yagi_shots():
    """Волновой канал на мачте. Кир: «Ого! Кто съел такую большую рыбу?» Тим: «Это антенна! Ротхаммель пишет:
    короткие впереди — директоры.» Кир бежит и встаёт впереди: «Самый короткий впереди — это я! Я директор!» Тим
    жмёт «передачу»: «Директор, вы в эфире!» — волна докатывается до Кира, шёрстка дыбом."""
    yagi, rig, cable, waves = "Яги", "Трансивер", "Кабель", "Волны"
    mast_x, high = 5832, 32
    boom_y = GROUND - high
    tim_x, kir_x, front_x, rig_x = 5796, 5880, 5868, 5816
    directors = (mast_x + 15, boom_y)
    nose = (mast_x + 26, boom_y)
    key = (rig_x - 9, GROUND - 8)                # кнопка «передача» на трансивере
    panels = Panels()
    panels.board(5.5, "yagi", at=[px(5812), 35.0], cell=[46, 11], font=9, head=["сзади", "впереди"],
                 cells=[["рефлектор", "директоры"]])
    panels.board(9.2, "yagi", cells=[["рефлектор", "директоры"], ["", "Кир"]], ink=[[1, 1, LIT]])
    steps = [
        stage(thing(yagi, "yagi", (mast_x, GROUND), high=high),
              thing(cable, "coax", (mast_x - 14, boom_y + 2), x1=rig_x + 4, y1=GROUND - 13, sag=2),
              thing(rig, "rig", (rig_x, GROUND), on=1, freq=144, dec=0, level=0.2),
              kitty(TIM, tim_x, 1, mood=0),
              kitty(KIR, kir_x, -1, mood=2, arms=6, **aim(kir_x, -1, (mast_x + 4, boom_y)))),
        # «Ого! Кто съел такую большую рыбу?»
        do(2.4, now(KIR, arms=0, mood=0)),
        # «Это антенна!»
        do(2.7, now(TIM, mood=2), spray("ах", BANG, (tim_x + 2, GROUND - 38), count=1, life=0.7)),
        *hop(TIM, 2.75, 4),
        # «Ротхаммель пишет: короткие впереди — директоры.»
        do(4.0, now(TIM, mood=0, **LECTURE)),
        do(5.3, now(TIM, arms=6, **aim(tim_x, 1, directors))),
        do(5.6, spray("искры", SPARKS, (directors[0], boom_y - 6), count=7, life=0.8, wide=18, high=8)),
        do(7.0, now(TIM, arms=0)),
        do(6.4, now(KIR, mood=6)),
    ]
    # «Самый короткий впереди — это я!» — бегом вперёд, лицом туда, куда смотрит антенна.
    there, came = walk(KIR, kir_x, front_x, 7.3, pace=2.0)
    steps += there + [
        do(came, turn(KIR, 1)),
        do(7.8, now(KIR, mood=1, **CHEER)),
        # «Я директор!» — лапка на груди.
        do(9.1, now(KIR, mood=6, arms=6, hx=5, hy=-15)), *hop(KIR, 9.15, 4),
        # «Директор, вы в эфире!» — Тим жмёт кнопку, волна бежит к Киру.
        do(10.1, now(TIM, mood=1, arms=6, **aim(tim_x, 1, key))),
        do(YAGI_TX, now(rig, tx=1, level=0.9),
           thing(waves, "waves", nose, power=1.0, spread=22, reach=44, dir=-8, rate=1.8)),
        do(YAGI_HIT, to(KIR, 0.15, puff=1.0), now(KIR, mood=2, arms=0),
           spray("искры", SPARKS, (front_x, GROUND - 20), count=9, life=0.8, wide=16, high=12)),
        *hop(KIR, YAGI_HIT, 5),
        do(11.3, now(TIM, arms=0)),
        do(11.9, now(KIR, mood=6)),
        do(12.6, now(KIR, **CHEER)),
    ]
    say = [(0.1, "yagi_k1", KIR), (2.7, "yagi_t1", TIM), (7.3, "yagi_k2", KIR), (10.1, "yagi_t2", TIM)]
    return [cut("yagi", 13.6, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.2, 2.8, 4.2, 5.7, 6.8, 7.5, 8.0, 9.2, 10.2, 10.6, 11.0, 11.5, 12.7, 13.55))]


# ------------------------------------------------------------------ 8. «КРУГОСВЕТНОЕ ЭХО» (2.10.6)
ECHO_DELAY = 0.14                            # круг вокруг Земли: 40 000 км за 0,13–0,14 с
ECHO_MEOWS = (0.1, 11.3)                     # «Мяу!»
ECHO_GRUMBLE = 1.3                           # «Кто там передразнивается?!»
ECHO_SLOW = (6.0, 7.6)                       # пока Тим рассказывает, огонёк облетает глобус медленно


def echo_shots():
    """Кир в микрофон: «Мяу!» — и через седьмую долю секунды из трансивера: «Мяу!» «Кто там передразнивается?!» —
    передразнивается и это. Тим у глобуса: Ротхаммель пишет — сигнал может облететь всю Землю и вернуться эхом.
    Кир: «Значит, моё мяу слышал весь мир!» — и мяукает снова, эхо за эхом."""
    globe, gbox, rbox, rig, mic = "Глобус", "Ящик", "Ящик2", "Трансивер", "Микрофон"
    tim_x, kir_x = 5798, 5880
    globe_x, rig_x, desk = 5822, 5850, GROUND - 10
    hold = {"hx": 7, "hy": -17}
    held = paw(kir_x, -1, hold)
    panels = Panels()
    panels.board(5.4, "echo", at=[px(5840), 35.2], cell=[46, 12], font=9, title="вокруг Земли", side=["путь"],
                 cells=[["40 000 км"]])
    panels.board(7.0, "echo", side=["путь", "время"], cells=[["40 000 км"], ["0,13 с"]], ink=[[1, 0, LIT]])
    sends = [(ECHO_MEOWS[0], 0.72), (ECHO_GRUMBLE, 1.43), (ECHO_MEOWS[1], 0.72)]

    def laps(t):
        """Огонёк сигнала на глобусе: быстрые круги после каждой реплики Кира, медленный — пока объясняет Тим."""
        for start, _ in sends:
            if start <= t < start + ECHO_DELAY * (3 if start == ECHO_MEOWS[1] else 1):
                return [now(globe, dot=1, lap=round((t - start) / ECHO_DELAY, 3))]
        if ECHO_SLOW[0] <= t < ECHO_SLOW[1]:
            return [now(globe, dot=1, lap=round(smooth((t - ECHO_SLOW[0]) / (ECHO_SLOW[1] - ECHO_SLOW[0])), 3))]
        return [now(globe, dot=0, spin=round(30 * t, 1))]

    def lamp(t):
        talking = any(start <= t < start + sec for start, sec in sends)
        heard = any(start + ECHO_DELAY <= t < start + ECHO_DELAY + sec for start, sec in sends)
        heard = heard or any(ECHO_MEOWS[1] + ECHO_DELAY * k <= t < ECHO_MEOWS[1] + ECHO_DELAY * k + 0.72
                             for k in (2, 3))
        level = 0.85 + 0.1 * wobble(t, 6) if heard else 0.08
        return [now(rig, tx=1 if talking else 0, level=round(level, 2))]

    steps = [
        stage(thing(gbox, "crate", (globe_x, GROUND), w=14, h=10),
              thing(globe, "globe", (globe_x, desk), orbit=0.45, dot=0),
              thing(rbox, "crate", (rig_x, GROUND), w=24, h=10),
              thing(rig, "rig", (rig_x, desk), on=1, freq=14.2, dec=1, level=0.08),
              kitty(TIM, tim_x, 1, mood=0),
              kitty(KIR, kir_x, -1, mood=1, arms=6, **hold),
              thing(mic, "mic", held, face=-1, x1=rig_x + 12, y1=desk - 4, sag=5)),
        *each(0.0, 13.0, laps),
        *each(0.0, 13.0, lamp),
        # «Мяу!» … «Мяу!» — Кир озирается.
        do(0.95, now(KIR, mood=2, gx=-1, gy=0), spray("что", WHAT, (kir_x, GROUND - 36), count=1, life=0.7)),
        # «Кто там передразнивается?!»
        do(1.3, now(KIR, mood=5, gx=0)),
        do(2.0, now(KIR, mood=2, gx=1)),
        do(2.9, now(KIR, mood=0, gx=0)),
        # «Ротхаммель пишет: сигнал может облететь всю Землю и вернуться эхом.»
        do(3.1, now(TIM, **LECTURE)),
        do(4.5, now(TIM, arms=6, **aim(tim_x, 1, (globe_x, desk - 13))), to(globe, 0.4, orbit=1.0)),
        do(7.8, now(TIM, arms=0)),
        # «Значит, моё мяу слышал весь мир!»
        do(8.5, now(KIR, mood=6), spray("искры", SPARKS, (kir_x, GROUND - 34), count=8, life=0.8, wide=12, high=10)),
        do(10.0, spray("сердечки", HEARTS, (kir_x, GROUND - 30), count=4, life=1.0, wide=8, high=10)),
        # И снова «Мяу!» — эхо за эхом.
        do(11.25, now(KIR, mood=1)),
        do(11.6, now(TIM, mood=3)),
        do(12.4, to(globe, 0.5, orbit=0.45)),
    ]
    say = [(ECHO_MEOWS[0], "echo_k1", KIR), (ECHO_GRUMBLE, "echo_k2", KIR), (3.0, "echo_t1", TIM),
           (8.5, "echo_k3", KIR), (ECHO_MEOWS[1], "echo_k1", KIR)]
    return [cut("echo", 13.0, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.12, 0.2, 0.9, 1.5, 2.2, 3.3, 4.7, 5.6, 6.5, 7.2, 8.7, 10.2, 11.35, 11.5, 12.95))]


# ------------------------------------------------------------------ 9. «СЕРАЯ ЛИНИЯ» (2.10.7)
DAWN_RAMPS = ((1.5, 3.0), (10.6, 11.8))     # ночь → сумерки, сумерки → день (ускоренная съёмка)
# (секунда, свет игры): до 0,2 — ночь, 0,45 — сумерки, с 0,75 — день (scripts/ui/sky_backdrop.gd: phase_weights).
DAWN_LIGHT = ((DAWN_RAMPS[0][0], 0.19), (DAWN_RAMPS[0][1], 0.345), (DAWN_RAMPS[1][0], 0.345),
              (DAWN_RAMPS[1][1] - 0.2, 0.78), (DAWN_RAMPS[1][1], 1.0))
DAWN_ON = 4.5                               # трансивер включён: дальние станции


def dawn_clock(t):
    """Время суток игры в секунду t ролика (0 — полночь, 0,04 — рассвет, 0,3 — полдень). Ровно прибывает не
    время, а свет: сами часы игры на рассвете светлеют рывком."""
    light = DAWN_LIGHT[0][1] if t < DAWN_LIGHT[0][0] else DAWN_LIGHT[-1][1]
    for (a, before), (b, after) in zip(DAWN_LIGHT, DAWN_LIGHT[1:]):
        if a <= t < b:
            light = before + (after - before) * (t - a) / (b - a)
    # Обратная кривая Game.daylight(): свет → время.
    return round(light / 0.55 * 0.04 if light < 0.55 else 0.04 + (light - 0.55) / 0.45 * 0.26, 5)


def dawn_band(t):
    """Как хорошо слышно дальние станции 0…1: в сумерках — лучше всего, днём сигнал уходит."""
    if t < DAWN_ON:
        return 0.0
    if t < DAWN_RAMPS[1][0]:
        return 1.0
    return max(0.0, 1.0 - (t - DAWN_RAMPS[1][0]) / (DAWN_RAMPS[1][1] - DAWN_RAMPS[1][0]))


def dawn_shots():
    """Ночь. Тим спит у трансивера под диполем. Светает (ускоренная съёмка), Кир: «Тим! Подъём! Светает!» Тим
    включает трансивер — морзянка дальних станций: Ротхаммель пишет — в сумерках дальние станции слышно лучше
    всего. Кир: «Котики всегда это знали!» Солнце встаёт, эфир стихает, Кир сворачивается клубочком: «А днём котики
    спят…»"""
    dipole, box, rig = "Диполь", "Ящик", "Трансивер"
    tim_x, kir_x = 5818, 5872
    rig_x, desk = 5842, GROUND - 10
    panels = Panels()
    panels.board(6.4, "dawn", at=[px(5845), 35.0], cell=[58, 12], font=9, head=["дальние станции"],
                 side=["днём", "в сумерках"], cells=[["не слышно"], ["слышно"]], grow=1.0)
    panels.board(7.6, "dawn", ink=[[1, 0, LIT]])

    def clock(t):
        return [now(rig, level=round(dawn_band(t) * (0.45 + 0.45 * wobble(math.floor(t * 8) / 8, 7)), 2))]

    steps = [
        stage(thing(dipole, "dipole", (5848, GROUND), span=96, high=40, fx=rig_x + 2, fy=desk - 13, sag=4),
              thing(box, "crate", (rig_x, GROUND), w=24, h=10),
              thing(rig, "rig", (rig_x, desk), on=0, freq=7.01, dec=2, level=0.0),
              kitty(TIM, tim_x, 1, sit=1, mood=4),
              kitty(KIR, kir_x, -1, sit=1, mood=0)),
        *each(DAWN_ON, 14.2, clock),
    ]
    for t0, t1 in DAWN_RAMPS:
        steps += [(t, {"time": dawn_clock(t), "freeze": True}) for t in
                  (t0 + k / FPS for k in range(frames_of(t1 - t0) + 2))]
    for t in (0.2, 1.4):
        steps.append(do(t, spray("храп", SNORE, (tim_x + 3, GROUND - 26), count=3, life=1.1, wide=6, high=8)))
    steps += [
        do(2.0, now(KIR, mood=2)),
        # «Тим! Подъём! Светает!»
        do(2.5, now(KIR, sit=0, mood=1, **CHEER)), *hop(KIR, 2.6, 5), *hop(KIR, 3.3, 4),
        do(3.6, now(TIM, mood=2, sit=0), now(KIR, arms=0)),
        do(3.8, to(TIM, 0.25, tall=1.08)), do(4.05, to(TIM, 0.25, tall=1.0)),
        # Тим включает трансивер — морзянка дальних станций.
        do(4.3, now(TIM, mood=0, arms=6, **aim(tim_x, 1, (rig_x - 9, desk - 3)))),
        do(DAWN_ON, now(rig, on=1)),
        # «Ротхаммель пишет: в сумерках дальние станции слышно лучше всего.»
        do(4.9, now(TIM, **LECTURE)),
        do(6.3, now(TIM, arms=0)),
        do(7.6, now(TIM, mood=1)),
        # «Котики всегда это знали!»
        do(9.3, now(KIR, mood=6, **CHEER)), *hop(KIR, 9.35, 5),
        do(10.4, now(KIR, arms=0, mood=1)),
        # Встаёт солнце, эфир стихает. Кир зевает и сворачивается клубочком: «А днём котики спят…»
        do(11.0, now(KIR, mood=4, gape=1)),
        do(11.35, now(KIR, gape=0, sit=1)),
        do(11.9, now(TIM, mood=5)),
        do(12.9, spray("храп", SNORE, (kir_x - 3, GROUND - 24), count=3, life=1.1, wide=6, high=8)),
        do(13.2, now(TIM, mood=4, sit=1)),
        do(13.7, spray("храп", SNORE, (tim_x + 3, GROUND - 26), count=3, life=1.1, wide=6, high=8)),
    ]
    say = [(2.6, "dawn_k1", KIR), (4.8, "dawn_t1", TIM), (9.3, "dawn_k2", KIR), (11.9, "dawn_k3", KIR)]
    return [cut("dawn", 14.2, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.6, 2.3, 2.9, 3.7, 4.6, 5.2, 6.8, 8.0, 9.4, 10.8, 11.3, 11.9, 12.5, 13.4, 14.15))]


# ------------------------------------------------------------------ 10. «УДЛИНЯЮЩАЯ КАТУШКА» (28.1.1.3)
COIL_IN = 4.65                               # катушка встала в штырь
COIL_GHOST = (5.6, 7.2)                      # пунктир «электрической длины» растёт


def coil_shots():
    """Штырь на подставке. Кир: «Тим, антенна же совсем маленькая!» Тим вставляет катушку: Ротхаммель пишет — с
    катушкой короткая антенна работает как длинная (над штырём вырастает пунктир). Кир: «Как я! На вид маленький —
    а в душе большой!» — и за ним проступает большой пунктирный Кир."""
    whip, box, spool, soul = "Штырь", "Ящик", "Катушка", "Душа"
    tim_x, kir_x, near_x, home_x = 5806, 5858, 5832, 5874
    whip_x, desk = 5844, GROUND - 8
    tip = (whip_x, desk - 3 - 28 - 2)
    hold = {"hx": 9, "hy": -14}
    panels = Panels()
    panels.board(6.2, "coil", at=[px(5830), 34.35], cell=[37, 11], font=9, head=["на вид", "на деле"], side=["антенна"],
                 cells=[["2 м", "10 м"]])
    panels.board(9.5, "coil", side=["антенна", "Кир"], cells=[["2 м", "10 м"], ["малыш", "гигант"]], ink=[[1, 1, LIT]])

    def spool_at(x, hand):
        """Катушка в лапке: ладошка — посередине катушки."""
        point = paw(x, 1, hand)
        return (point[0], point[1] + 4)

    steps = [
        stage(thing(box, "crate", (whip_x, GROUND), w=14, h=8),
              thing(whip, "whip", (whip_x, desk), coil=0.0, ghost=0),
              thing(soul, "soul", (home_x, GROUND), face=-1, zoom=3, lit=0.0, look=LOOK[KIR]),
              kitty(TIM, tim_x, 1, mood=0, arms=6, **hold),
              thing(spool, "spool", spool_at(tim_x, hold)),
              kitty(KIR, kir_x, -1, mood=2, arms=6, **aim(kir_x, -1, tip))),
        # «Тим, антенна же совсем маленькая!»
        do(2.2, now(KIR, arms=0)),
    ]
    back, came = walk(KIR, kir_x, home_x, 2.3)
    steps += back + [do(came, turn(KIR, -1), now(KIR, mood=0))]
    # «Ротхаммель пишет: с катушкой короткая антенна работает как длинная.»
    raised = {"hx": 9, "hy": -22}
    steps += [do(2.6, now(TIM, **raised), place(spool, spool_at(tim_x, raised))),
              do(3.5, now(TIM, **hold), place(spool, spool_at(tim_x, hold)))]
    there, came = walk(TIM, tim_x, near_x, 3.6)
    steps += there + [do(3.6, glide(spool, spool_at(near_x, hold), came - 3.6, even=True))]
    slot = (whip_x, desk - 3)
    steps += [
        do(came + 0.05, to(TIM, 0.3, **reach(near_x, 1, (slot[0], slot[1] - 4))), glide(spool, slot, 0.3)),
        do(COIL_IN, now(spool, hide=1), to(whip, 0.25, coil=1.0)),
        do(COIL_IN + 0.3, now(TIM, arms=0)),
    ]
    back, came = walk(TIM, near_x, tim_x, 5.0)
    steps += back + [
        do(came, turn(TIM, 1)),
        do(COIL_GHOST[0], now(TIM, arms=6, **aim(tim_x, 1, (whip_x, tip[1] - 8))), to(whip, COIL_GHOST[1] - COIL_GHOST[0],
                                                                                    ghost=42)),
        do(COIL_GHOST[1], spray("искры", SPARKS, (whip_x, tip[1] - 8 - 42), count=8, life=0.8, wide=12, high=8)),
        do(7.5, now(TIM, arms=0)),
        do(7.0, now(KIR, mood=6)),
        # «Как я!»
        do(7.8, now(KIR, mood=1, **CHEER)),
        # «На вид маленький — а в душе большой!»
        do(8.75, now(KIR, mood=0, arms=7, hx=7, hy=-12, kx=4, ky=-12)),
        do(9.6, now(KIR, mood=6, arms=6, hx=5, hy=-15), to(soul, 0.6, lit=1.0)),
        do(10.2, to(KIR, 0.2, puff=1.0)),
        do(10.9, now(TIM, mood=1)),
        do(11.4, to(KIR, 0.5, puff=0.0), now(KIR, **CHEER)),
    ]
    say = [(0.1, "coil_k1", KIR), (2.5, "coil_t1", TIM), (7.8, "coil_k2", KIR)]
    return [cut("coil", 12.8, lens(CAM), steps + panels.steps(), say, pre=RUN_UP,
                board=(0.1, 1.5, 2.7, 3.9, 4.5, 4.8, 5.4, 6.4, 7.3, 8.0, 9.0, 9.9, 10.5, 11.6, 12.75))]


# ------------------------------------------------------------------ ПЛОЩАДКА
DAY = {"time": 0.30, "light": 0.0}
LABS = {
    "polar": DAY, "fox": DAY, "rain": DAY, "trap": DAY, "trim": DAY, "yagi": DAY, "echo": DAY, "coil": DAY,
    "meteor": {"time": 0.80, "light": 0.8},    # ночь: звёзды, метеоры; котики подсвечены, как в ночных планах серии
    "dawn": {"time": dawn_clock(0), "light": 0.55},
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
SHORTS = {"polar": ("lab", polar_shots), "fox": ("lab", fox_shots), "meteor": ("lab", meteor_shots),
          "rain": ("lab", rain_shots), "trap": ("lab", trap_shots), "trim": ("lab", trim_shots),
          "yagi": ("lab", yagi_shots), "echo": ("lab", echo_shots), "dawn": ("lab", dawn_shots),
          "coil": ("lab", coil_shots)}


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
