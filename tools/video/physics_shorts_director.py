"""Съёмка шортсов «Физика с котиками Мурры»: 10–15 секунд, одна шутка, петля (вертикаль 1080×1920, 60 к/с).

Площадка — луг у домика, где котики ставят опыты в выпусках серии: настоящие блоки игры (лава и камень,
брёвна, доски, медный блок-«янтарь»), ёлка игры. Камера, приказы и способ записи — как у шортсов
«Звёздного зёрнышка» (tools/video/star_shorts_director.py, tools/video/star3_director.py); котики Тим
и Кир и реквизит опытов — tools/video/physics_shorts_folk.gd. Каждый ролик — отдельный запуск игры,
их можно снимать одновременно (тогда заранее положи override.cfg — см. docs/video_physics_shorts.md):

    python3 tools/video/physics_shorts_director.py --short lava                 # раскадровка
    python3 tools/video/physics_shorts_director.py --short lava --mode movie    # запись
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
from physics_shorts_lines import LINES  # noqa: E402
from star3_director import FPS, at, cut, do, frames_of  # noqa: E402

ROOT = D3.ROOT
VID = ROOT / "videos" / "physics-shorts"
RAW, VOICE = VID / "raw", VID / "voice"
WORK = ROOT / ".work" / "physics-shorts"
VIEW = "tall"

D3.CAST = "res://tools/video/physics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = VID, RAW, VOICE

TIM, KIR = "Тим", "Кир"
LOOK = {TIM: 73, KIR: 67}                    # окрас: те же котики, что в выпусках серии
FLOOR = 42                                   # ряд травы на площадке у домика
GROUND = FLOOR * 16                          # px мира: здесь ступни
ROW, ZOOM = 39.95, 7.0                       # камера: земля чуть ниже середины кадра, внизу место подписям
STRIDE = 2.625                               # клеток в секунду при gait 1.9: так котик не скользит
HOME_X = 326                                 # где ждёт игровой Зелёнчик — далеко за кадром
T = S2.T
DROPS, HEARTS, DUST, SPARKS, NOTES, SNORE, PEBBLES, BUBBLES, SWEAT, BANG, WHAT, STEAM, BLOW = range(13)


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


def kitty(name, x, face=1, row=FLOOR, **state):
    return {"name": name, "kind": "cat", "depth": "front", "at": at(x, row), "face": face,
            "now": {"look": LOOK[name], **state}}


def thing(name, kind, where, face=1, depth="front", **state):
    return {"name": name, "kind": kind, "depth": depth, "at": spot(where), "face": face, "now": state}


def now(name, **state):
    return {"name": name, "now": state}


def to(name, sec, **goal):
    return {"name": name, "to": goal, "sec": sec}


def jolt(name, sec, start, goal):
    """Сразу в start и плавно к goal: {ключ: значение}."""
    return {"name": name, "now": start, "to": goal, "sec": sec}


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
    """Россыпь (капли, искры, пар, дуновение…) в точке px мира."""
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


def walk(name, x0, x1, t0, face=None):
    """Пешком из столбца x0 в x1 с секунды t0: (приказы, когда пришёл)."""
    sec = abs(x1 - x0) / STRIDE
    way = face if face is not None else (1 if x1 >= x0 else -1)
    steps = [do(t0, turn(name, way), now(name, walk=1, gait=1.9), glide(name, at(x1, FLOOR), sec, even=True)),
             do(t0 + sec, now(name, walk=0, gait=0))]
    return steps, t0 + sec


def lens(x):
    return (x, ROW, ZOOM)


# ------------------------------------------------------------------ 1. «ОСТЫВАЙ!» (T15)
def lava_shots():
    """Кир дует на лаву, чтобы добраться до рыбки. Тим плещет водой: лава остывает и снова становится
    камнем. Рыбка, полежавшая у лавы, — горячая: Кир дует уже на неё (петля к первому кадру)."""
    k0, k1 = 364.55, 368.0                   # Кир: у лавы и у рыбки
    t0, t1 = 359.0, 362.6                    # Тим с ведром: из-за кадра к лаве
    fish, bucket, water = "Рыбка", "Ведро", "Вода"
    lava = [[x, FLOOR] for x in (365, 366, 367)]
    hold = (col(t1) + 10, GROUND - 17)       # дужка ведра в лапке у Тима
    swing = (col(t1) + 13, GROUND - 21)      # ведро на взмахе
    wisp = {"count": 5, "life": 1.6, "wide": 6, "high": 22, "size": 0.8}

    def mouth(x):                            # рот Кира, он смотрит вправо
        return (col(x) + 7, 655)

    def blow(t, sec=0.45, x=k0, wide=24):
        return [do(t, now(KIR, gape=1), spray(f"дуть{round(t * 100)}", BLOW, mouth(x), wide=wide, count=6, life=0.8,
                                              high=4, size=1.2)),
                do(t + sec, now(KIR, gape=0))]

    steps = [
        stage(thing(fish, "fish", (5897.6, 668), face=-1),
              kitty(KIR, k0, 1, mood=4),
              kitty(TIM, t0, 1, arms=7, hx=10, hy=-17, kx=8, ky=-16),
              thing(bucket, "bucket", (col(t0) + 10, GROUND - 17), full=1)),
        # «Остывай… остывай…» — дует между словами.
        *blow(-0.2, 0.35), *blow(0.70, 0.22), *blow(1.6), *blow(2.15), *blow(2.7),
        do(1.9, spray("пот", SWEAT, (col(k0), 646), count=5, life=0.8, wide=8, high=10)),
        *[do(t, spray(f"дымок{k}", STEAM, (x, 671), **wisp)) for k, (t, x) in enumerate(
            [(0.4, 5850), (1.8, 5874), (3.1, 5860), (9.9, 5868), (10.7, 5852), (13.4, 5862)])],
        # «Дуть долго. Пригнись!» — Тим с ведром.
        do(3.4, now(KIR, sit=1)),
        do(3.45, now(TIM, arms=6)),
        do(3.55, to(bucket, 0.13, tip=-25)),
        do(3.68, to(bucket, 0.17, tip=55), glide(bucket, swing, 0.17), to(TIM, 0.17, hx=13, hy=-21)),
        do(3.85, thing(water, "water", (5811.3, 653.3), x1=5864, y1=668, high=26, size=3, head=0, tail=0),
           to(water, 0.45, head=1)),
        do(3.9, now(bucket, full=0)),
        do(4.0, to(water, 0.45, tail=1)),
        do(4.5, gone(water)),
        # Пш-ш-ш: лава каменеет от середины к краям, камень ещё горячий.
        (4.30, {"set": [[366, FLOOR, T["STONE"]]], "glow": [{"id": "камень", "cells": lava, "t": 0.95, "pulse": True}]}),
        do(4.30, spray("пар", STEAM, (5864, 670), count=18, life=1.7, wide=26, high=46, size=1.6),
           spray("плеск", DROPS, (5864, 668), count=16, life=0.6, wide=20, high=18, size=1), shake(3, 0.35)),
        do(4.32, jolt(KIR, 3.0, {"wet": 0.7}, {"wet": 0})),
        (4.36, {"set": [[367, FLOOR, T["STONE"]]]}),
        (4.42, {"set": [[365, FLOOR, T["STONE"]]]}),
        (4.45, {"glow": [{"id": "камень", "to": 0.35, "sec": 2.9}]}),
        do(4.9, spray("пар1", STEAM, (5856, 670), count=8, life=1.5, wide=18, high=30, size=1.2)),
        do(5.8, spray("пар2", STEAM, (5872, 670), count=7, life=1.5, wide=16, high=28, size=1.1)),
        do(7.0, spray("пар3", STEAM, (5862, 670), count=6, life=1.5, wide=14, high=26, size=1.0)),
        # «Она окаменела!»
        do(4.75, now(KIR, sit=0, mood=2, gx=1, gy=1)),
        do(5.15, now(KIR, arms=6, hx=12, hy=-9)),
        do(6.0, to(bucket, 0.3, tip=0), glide(bucket, (col(t1) + 14, 658), 0.3), to(TIM, 0.3, hx=14, hy=-14)),
        do(6.25, now(KIR, arms=0)),
        do(6.35, now(TIM, arms=0)),
        # «Лава — это расплавленный камень. Остыла — снова камень.»
        do(6.6, now(TIM, arms=6, hx=14, hy=-10)),
        do(7.3, now(KIR, mood=1, gx=0, gy=0)),
        do(7.6, now(TIM, arms=0)),
        do(9.0, now(KIR, arms=6, hx=9, hy=-4), to(KIR, 0.2, tilt=8)),
        do(9.3, glide(fish, (5898, 660), 0.25), to(KIR, 0.25, hx=10, hy=-12, tilt=0)),
        do(9.7, now(KIR, mood=6)),
        do(11.4, now(TIM, mood=3)),
        # «Ай! Горячая!» — рыбка с лапки на лапку.
        do(11.35, now(KIR, arms=7, hx=10, hy=-12, kx=6, ky=-12, mood=2, gx=1, gy=0)),
        do(11.5, spray("пот2", SWEAT, (col(k1), 646), count=6, life=0.8, wide=8, high=10)),
        *each(11.35, 12.61, lambda t: [place(fish, (5896 + 2 * math.cos(math.pi * (t - 11.35) / 0.315),
                                                    660 - 10 * abs(math.sin(math.pi * (t - 11.35) / 0.315))),
                                             spin=round(360 * (t - 11.35) / 0.315, 1))]),
        *[step for j in range(4) for step in hop(KIR, 11.35 + 0.315 * j, 2, 0.2)],
        do(12.63, place(fish, (5898, 660), spin=0), now(KIR, arms=6, hx=10, hy=-12, mood=4)),
        *blow(12.7, 0.35, k1, 8), *blow(13.15, 0.35, k1, 8),
    ]
    walking, _ = walk(TIM, t0, t1, 1.45)
    steps += walking + [do(1.45, glide(bucket, hold, (t1 - t0) / STRIDE, even=True))]
    walking, _ = walk(KIR, k0, k1, 7.4)
    steps += walking
    say = [(0.15, "lava_k1", KIR), (1.55, "lava_t1", TIM), (5.2, "lava_k2", KIR), (6.5, "lava_t2", TIM),
           (11.35, "lava_k3", KIR)]
    return [cut("lava", 13.6, lens(366.0), steps, say,
                board=(0.1, 0.8, 1.9, 2.9, 3.5, 3.75, 4.0, 4.33, 5.3, 6.8, 8.0, 9.4, 10.5, 11.6, 12.2, 12.8, 13.5))]


# ------------------------------------------------------------------ 2. «НЕ ДОЛЕТИТ» (T14)
SWING = {"sec": 11.4, "release": 2.8, "nose": 45.57, "k": 10.94, "drag": 0.153, "push_near": 7.55, "push_amp": 62.0,
         "bounce": 0.45, "catch_near": 10.0, "settle": 0.6}
PIVOT, STRING = (5864.0, 624.0), 40.0        # где нитка привязана к перекладине, длина нитки


def swing_angles(sec, release, nose, k, drag, push_near, push_amp, bounce, catch_near, settle, sub=10):
    """Клубок на нитке: угол (°) на каждый кадр и секунды событий. Маятник с трением; Кир толкает его в
    левой крайней точке — клубок взлетает выше носа Тима (бом!) и отскакивает; Тим ловит его справа и
    поднимает обратно к носу (петля)."""
    dt = 1.0 / (FPS * sub)
    top = math.radians(nose)
    th, w, t = top, 0.0, 0.0
    angles, events = [], {"left": [], "right": []}
    state, pushed, bonked = "held", False, False
    for _frame in range(frames_of(sec) + 1):
        angles.append(math.degrees(th))
        for _ in range(sub):
            if state == "held":
                if t + dt >= release:
                    state = "free"
            elif state == "free":
                w_new = w + (-k * math.sin(th) - drag * w) * dt
                th_new = th + w_new * dt
                if w < 0 <= w_new:
                    events["left"].append((t, math.degrees(th)))
                    if not pushed and abs(t - push_near) < 0.6:
                        pushed = True
                        events["push"] = (t, math.degrees(th))
                        w_new = math.sqrt(2 * k * (math.cos(th) - math.cos(math.radians(push_amp))))
                if w > 0 >= w_new:
                    events["right"].append((t, math.degrees(th)))
                    if pushed and bonked and abs(t - catch_near) < 0.6:
                        events["catch"] = (t, math.degrees(th))
                        state = "caught"
                if state == "free" and th_new >= top and w_new > 0 and pushed and not bonked:
                    bonked = True
                    events["bonk"] = t
                    w_new, th_new = -bounce * w_new, top
                th, w = th_new, w_new
            t += dt
    tc, thc = events["catch"]
    for frame in range(len(angles)):
        if frame / FPS > tc:
            angles[frame] = thc + (nose - thc) * smooth((frame / FPS - tc) / settle)
    return angles, events


def swing_shots():
    """Тим отпускает клубок от носа: «обратно не долетит» — и правда, каждый раз ниже. Кир толкает
    клубок — и тот прилетает Тиму в нос. Тим ловит клубок и снова держит у носа (петля)."""
    angles, events = swing_angles(**SWING)
    nose = SWING["nose"]
    tp, tb, tc = events["push"][0], events["bonk"], events["catch"][0]
    ball, stars = "Клубок", "Звёздочки"
    tx, kx0 = col(369.1), 363.4

    def center(theta):
        r = math.radians(theta)
        return PIVOT[0] + STRING * math.sin(r), PIVOT[1] + STRING * math.cos(r)

    def tim_paw(theta):                      # лапка Тима держит клубок справа и чуть снизу
        cx, cy = center(theta)
        return {"hx": round(tx - (cx + 3), 2), "hy": round(cy + 2 - GROUND, 2)}

    push_x, push_y = center(events["push"][1])
    kx1 = (push_x - 17.5) / 16               # отсюда лапка Кира достаёт клубок в крайней точке
    steps = [
        stage({"name": ball, "kind": "yarn", "depth": "front", "at": spot(PIVOT),
               "now": {"ang": nose, "len": STRING, "r": 5, "spin": -2 * nose}},
              kitty(KIR, kx0, 1),
              kitty(TIM, 369.1, -1, arms=6, **tim_paw(nose))),
        *[do(k / FPS, now(ball, ang=round(a, 3), spin=round(-2 * a, 2))) for k, a in enumerate(angles)],
        # «Отпущу от носа — обратно не долетит.»
        do(2.8, now(TIM, arms=0, mood=3)),
        # «А если толкнуть?»
        do(6.5, now(KIR, mood=6)),
        do(7.4, now(KIR, arms=6, hx=11, hy=round(push_y - GROUND, 2))),
        do(tp, to(KIR, 0.1, hx=15)), do(tp + 0.16, to(KIR, 0.15, hx=11)),
        do(8.0, now(KIR, arms=0)),
        do(8.05, glide(KIR, at(kx0, FLOOR), 0.3)), *hop(KIR, 8.05, 3, 0.3),
        # Бом!
        do(tb, jolt(TIM, 0.45, {"mood": 2, "tilt": -14}, {"tilt": 0}), shake(3, 0.3),
           thing(stars, "dizzy", (tx, 636), count=3, spin=0.9, rx=9, ry=3),
           now(KIR, mood=2, gape=1)),
        do(tb + 0.6, now(TIM, mood=3)),
        do(8.5, now(KIR, mood=1, gape=0)), *hop(KIR, 8.5, 2, 0.2), *hop(KIR, 8.7, 2, 0.2),
        do(8.85, now(KIR, mood=2), to(KIR, 0.2, tilt=-6)),
        do(9.12, to(KIR, 0.2, tilt=0)),
        do(9.3, now(KIR, mood=1)),
        # Тим ловит клубок и поднимает к носу.
        do(9.75, now(TIM, arms=6, hx=12, hy=-16)),
        *[do(k / FPS, now(TIM, **tim_paw(a))) for k, a in enumerate(angles) if k / FPS >= tc],
        do(10.6, gone(stars)),
    ]
    walking, _ = walk(KIR, kx0, kx1, 7.1)
    steps += walking
    say = [(0.1, "swing_t1", TIM), (4.7, "swing_t2", TIM), (6.55, "swing_k1", KIR), (round(tb + 0.6, 2), "swing_t3", TIM)]
    return [cut("swing", SWING["sec"], lens(366.5), steps, say,
                board=(0.1, 1.5, 2.9, 3.8, 4.8, 6.0, 6.7, 7.4, 7.7, 7.95, 8.16, 8.6, 9.02, 9.8, 10.05, 10.7, 11.35))]


# ------------------------------------------------------------------ 3. «ПОДЕЛИЛСЯ» (E01)
def fluff_shots():
    """Кир потёрся о янтарь — шёрстка дыбом и трещит. Тим тянет лапку — щёлк! Теперь шёрстка дыбом и
    у Тима: «Поделился!» — «…Спасибо». Кир снова трётся о янтарь (петля)."""
    kx, tx0, tx1 = 364.45, 368.2, 366.0
    back = (5824, 655)                       # спинка Кира у янтаря
    paw, nose = (5846, 654), (5838.2, 651)   # лапка Тима и носик Кира: между ними искра
    zap = "Искра"

    def rub(t0, t1):
        def make(t):
            w = math.sin(2 * math.pi * 2.5 * (t - t0))
            return [now(KIR, hop=round(1 + w, 2), tilt=round(-2 - 2 * w, 2))]
        crackle = [do(t, spray(f"треск{round(t * 10)}", SPARKS, back, count=4, life=0.5, wide=4, high=8, size=1))
                   for t in [t0 + 0.6 * j for j in range(int((t1 - t0) / 0.6) + 1)]]
        return each(t0, t1, make) + crackle

    steps = [
        stage(kitty(KIR, kx, 1, mood=1, puff=0.8), kitty(TIM, tx0, -1)),
        # «Тим! Я потёрся о янтарь — и шёрстка трещит!»
        do(0.2, to(KIR, 2.6, puff=1)),
        *rub(0.0, 3.4),
        do(3.42, now(KIR, hop=0, tilt=0)),
        # «Шерстинки зарядились одинаково — и отталкиваются.» — Тим подходит и тянет лапку.
        do(6.9, now(TIM, arms=6, hx=8, hy=-18), to(TIM, 1.65, hx=10)),
        # «Не подходи — я заряжен!»
        do(7.25, now(KIR, mood=2, gx=1, gy=0), to(KIR, 0.3, tilt=-6)),
        # Щёлк!
        do(8.6, thing(zap, "zap", paw, x1=nose[0], y1=nose[1], on=1),
           spray("искры-а", SPARKS, paw, count=6, life=0.45, wide=8, high=10, size=1),
           spray("искры-б", SPARKS, nose, count=6, life=0.45, wide=8, high=10, size=1),
           shake(4, 0.35), now(KIR, mood=2, gx=0, gy=0), to(KIR, 0.3, tilt=0, puff=0.5),
           now(TIM, mood=2), to(TIM, 0.2, puff=0.55)),
        *hop(KIR, 8.6, 6), *hop(TIM, 8.6, 6),
        do(8.7, now(TIM, arms=0)),
        do(8.75, gone(zap)),
        # «Поделился!» — «…Спасибо.»
        do(9.2, now(KIR, mood=1)),
        do(10.45, now(TIM, mood=3)),
        # И снова о янтарь.
        do(11.5, to(KIR, 1.5, puff=0.8)),
        *rub(11.5, 13.0),
        do(12.0, to(TIM, 1.2, puff=0)),
        do(12.45, turn(TIM, -1), now(TIM, mood=0)),
    ]
    walking, _ = walk(TIM, tx0, tx1, 4.2)
    steps += walking
    walking, _ = walk(TIM, tx1, tx0, 11.6)
    steps += walking
    say = [(0.1, "fluff_k1", KIR), (3.75, "fluff_t1", TIM), (7.25, "fluff_k2", KIR), (9.2, "fluff_k3", KIR),
           (10.45, "fluff_t2", TIM)]
    return [cut("fluff", 13.0, lens(366.0), steps, say,
                board=(0.1, 1.0, 2.5, 3.6, 4.6, 5.5, 7.0, 7.6, 8.62, 8.9, 9.5, 10.6, 11.7, 12.2, 12.9))]


# ------------------------------------------------------------------ 4. «ОДНУ — СЕБЕ» (E18)
def garland_shots():
    """Кир выкручивает одну лампочку гирлянды себе — гаснет вся ёлка. Вкрутил — горит. Тим объясняет:
    дорога у тока одна. «Понял» — и выкручивает снова."""
    fir, bulb = "Ёлка", "Лампочка"
    kx = 364.28
    hook = (5838.0, 652.0)                   # крючок нижней левой лампочки гирлянды

    def held(hx, hy):                        # лампочка в лапке Кира (лапка — у стекла)
        return (col(kx) + hx - 0.5, GROUND + hy - 4)

    def wiggle(t0, t1):
        return each(t0, t1, lambda t: [now(bulb, tilt=round(14 * math.sin(2 * math.pi * 6 * (t - t0)), 1))])

    flicker = [(1.75, 0.25), (1.78, 0.8), (1.81, 0.1), (1.84, 0.55), (1.88, 0.0)]
    steps = [
        stage(thing(fir, "fir", (5856, GROUND), lit=1, gone=-1),
              thing(bulb, "bulb", hook, c=0, hide=1),
              kitty(KIR, kx, 1, mood=1, arms=6, hx=10, hy=-16),
              kitty(TIM, 369.3, -1)),
        # «Возьму одну лампочку — себе.»
        do(1.55, now(fir, gone=0), now(bulb, hide=0)), *wiggle(1.55, 1.74),
        do(1.75, now(bulb, tilt=0), glide(bulb, held(6, -14), 0.15), to(KIR, 0.15, hx=6, hy=-14)),
        *[do(t, now(fir, lit=lit)) for t, lit in flicker],
        # «Ой.»
        do(2.0, now(KIR, mood=2, gx=1, gy=-1)),
        do(2.6, glide(bulb, hook, 0.15), to(KIR, 0.15, hx=10, hy=-16)),
        do(2.75, now(bulb, hide=1), now(fir, gone=-1, lit=1)),
        # «О!»
        do(2.85, now(KIR, mood=6, gx=0, gy=0)), *hop(KIR, 2.85, 4),
        do(3.1, now(KIR, arms=0)),
        # «Дорога у тока одна. Разорвал в одном месте — погасло всё.»
        do(3.8, now(TIM, arms=6, hx=9.8, hy=-9)),
        do(5.0, now(TIM, arms=0)),
        do(5.6, now(TIM, arms=6, hx=13, hy=-22)),
        do(7.0, now(TIM, arms=0)),
        do(7.2, now(KIR, mood=0)),
        # «Понял.» — и снова.
        do(8.8, now(KIR, mood=1), to(KIR, 0.1, tilt=6)), do(8.92, to(KIR, 0.1, tilt=0)),
        do(9.04, to(KIR, 0.1, tilt=6)), do(9.16, to(KIR, 0.1, tilt=0)),
        do(9.3, now(KIR, arms=6, hx=10, hy=-16)),
        do(9.6, now(fir, gone=0), now(bulb, hide=0), to(fir, 0.08, lit=0), glide(bulb, held(6, -14), 0.15),
           to(KIR, 0.15, hx=6, hy=-14)),
        do(9.9, glide(bulb, held(8, -22), 0.25), to(KIR, 0.25, hx=8, hy=-22), now(KIR, mood=6)),
        do(10.5, spray("?", WHAT, (col(kx), 640), count=1, life=1.1, high=8, size=2, spread=0),
           now(KIR, mood=2, gx=1, gy=-1), now(TIM, mood=3)),
    ]
    say = [(0.1, "garland_k1", KIR), (2.0, "garland_k2", KIR), (2.85, "garland_k3", KIR), (3.6, "garland_t1", TIM),
           (8.8, "garland_k4", KIR)]
    return [cut("garland", 11.6, lens(366.6), steps, say,
                board=(0.1, 1.0, 1.6, 1.8, 2.1, 2.7, 3.0, 4.2, 6.0, 8.9, 9.5, 9.7, 10.1, 10.7, 11.5))]


# ------------------------------------------------------------------ 5. «РАСПИЛЮ!» (M01B)
def saw_shots():
    """Кир пилит магнит, чтобы красный полюс был отдельно от синего. У половинок — снова по два полюса.
    Пилит ещё — четыре магнитика, у каждого два полюса. И они слипаются обратно в один (петля)."""
    magnet, saw = "Магнит", "Пила"
    kx = col(368.45)
    rest, low, up = (5886.2, 650), (5884, 648), (5884, 640)

    def grip(where):                         # лапка Кира на рукоятке пилы (он смотрит влево)
        return {"hx": round(kx - where[0], 2), "hy": round(where[1] - GROUND, 2)}

    def lift(t, where, tilt, sec):
        return do(t, glide(saw, where, sec), to(saw, sec, tilt=tilt), to(KIR, sec, **grip(where)))

    def strokes(t0, t1, mid, swing, rate, y0, y1):
        def make(t):
            k = (t - t0) / (t1 - t0)
            where = (mid + swing * math.sin(2 * math.pi * rate * (t - t0)), y0 + (y1 - y0) * k)
            return [place(saw, where), now(KIR, **grip(where))]
        return each(t0, t1, make)

    def filings(t0, t1, x):
        return [do(t, spray(f"опилки{round(t * 100)}", DUST, (x, 650), count=3, life=0.5, wide=5, high=6, size=0.6))
                for t in [t0 + 0.25 * j for j in range(int((t1 - t0) / 0.25) + 1)]]

    steps = [
        stage(thing(magnet, "magnet", (5868, 656), len=32, tall=6, pieces=1, was=1, gap=0, fresh=1, cut=0, flash=0),
              kitty(TIM, 362.4, 1),
              kitty(KIR, 368.45, -1, mood=1, arms=6, **grip(rest)),
              thing(saw, "saw", rest, face=-1, tilt=-25)),
        # «Распилю магнит — будет отдельно красный и отдельно синий!» — «Пили.»
        do(3.3, now(TIM, mood=3)),
        lift(3.95, low, 0, 0.25),
        *strokes(4.2, 5.7, 5884, 4, 4.5, 648, 654),
        *each(4.2, 5.7, lambda t: [now(magnet, cut=round((t - 4.2) / 1.5, 3))]),
        *filings(4.2, 5.6, 5868),
        # Распилил: у каждой половинки — снова красный и синий.
        do(5.7, now(magnet, pieces=2, was=1, gap=0, fresh=0, flash=1, cut=0), to(magnet, 0.35, gap=6, flash=0),
           now(KIR, mood=1)),
        lift(5.7, up, -12, 0.2), *hop(KIR, 5.7, 3),
        do(6.0, to(magnet, 0.6, fresh=1)),
        # «Что?! Опять два полюса!»
        do(6.3, now(KIR, mood=2, gx=1, gy=1)),
        do(8.3, now(TIM, mood=0)),
        # «Магнита с одним полюсом не бывает.» — а Кир пилит обе половинки.
        lift(8.9, (5888, 652), 0, 0.1),
        do(9.0, now(KIR, mood=4)),
        *strokes(9.0, 9.45, 5888, 3, 6, 652, 652), *filings(9.0, 9.4, 5879),
        do(9.2, spray("пот", SWEAT, (kx, 646), count=6, life=0.8, wide=8, high=10)),
        lift(9.45, (5880, 652), 0, 0.05),
        *strokes(9.5, 9.95, 5880, 3, 6, 652, 652), *filings(9.5, 9.9, 5857),
        do(10.0, now(magnet, pieces=4, was=2, gap=2, fresh=0, flash=1), to(magnet, 0.3, gap=4, flash=0),
           now(KIR, mood=1)),
        lift(10.0, up, -12, 0.2),
        do(10.25, to(magnet, 0.5, fresh=1)),
        do(10.6, now(KIR, mood=5)),
        do(10.9, now(TIM, mood=3)),
        # Слиплись — снова один магнит.
        do(11.2, to(magnet, 0.12, gap=0), shake(3, 0.3), now(KIR, mood=2, gx=1, gy=1)),
        do(11.32, now(magnet, pieces=1, was=1, fresh=1, flash=1, gap=0), to(magnet, 0.3, flash=0)),
        do(11.5, now(KIR, mood=1, gx=0, gy=0)),
        do(12.0, now(TIM, mood=0)),
        lift(12.3, rest, -25, 0.3),
    ]
    say = [(0.1, "saw_k1", KIR), (3.3, "saw_t1", TIM), (6.3, "saw_k2", KIR), (8.8, "saw_t2", TIM), (11.5, "saw_k3", KIR)]
    return [cut("saw", 12.8, lens(365.8), steps, say,
                board=(0.1, 2.0, 3.4, 4.5, 5.5, 5.8, 6.2, 6.8, 8.9, 9.2, 9.7, 10.05, 10.6, 11.25, 11.6, 12.7))]


# ------------------------------------------------------------------ 6. «ДИСКОТЕКА» (M10)
DISCO = {"sec": 10.8, "start": 1.0, "slow": (1.0, 0.25), "speed_up": (3.4, 3.7), "fast": (3.0, 0.27),
         "stop_near": 8.4, "jiggle": (10.2, 0.3, 0.08)}


def disco_curve(sec, start, slow, speed_up, fast, stop_near, jiggle):
    """Магнит в катушке: где он (m: 1 — у правого края, 17 px на единицу), накал лампочки и лучи на
    каждый кадр. Ток в катушке — пока магнит движется: накал следует за скоростью магнита."""
    dt = 1.0 / FPS
    n = frames_of(sec) + 1
    phase, prev = 0.0, None
    m, phases, stop = [], [], None
    for k in range(n):
        t = k * dt
        if t < start:
            f, a = 0.0, slow[1]
        elif t < speed_up[0]:
            f, a = slow
        else:
            s = smooth((t - speed_up[0]) / (speed_up[1] - speed_up[0]))
            f, a = slow[0] + (fast[0] - slow[0]) * s, slow[1] + (fast[1] - slow[1]) * s
        if stop is None and prev is not None and t > stop_near - 0.2:
            if math.floor(phase / (2 * math.pi)) > math.floor(prev / (2 * math.pi)):
                stop = t
        if stop is not None:
            value = 0.75 + fast[1]
            j0, js, depth = jiggle
            if j0 <= t <= j0 + js:
                value -= depth * math.sin(math.pi * (t - j0) / js)
        else:
            value = 0.75 + a * math.cos(phase)
        m.append(value)
        phases.append(phase)
        prev = phase
        if stop is None:
            phase += 2 * math.pi * f * dt
    heat, rays = [], []
    h = r = 0.0
    for k in range(n):
        v = abs(m[min(n - 1, k + 1)] - m[max(0, k - 1)]) / (2 * dt) if 0 < k < n - 1 else 0.0
        h += (min(1.0, v / 2.2) - h) * (1 - math.exp(-dt / 0.08))
        r += (min(1.0, max(0.0, (v - 1.8) / 1.4)) - r) * (1 - math.exp(-dt / 0.25))
        heat.append(h)
        rays.append(r)
    return m, phases, heat, rays, stop


def disco_shots():
    """Магнит в катушке стоит — темно. Двигает — лампочка горит. Быстрее — дискотека! Остановился —
    темно. Кир чуть шевелит магнит: огонёк мигнул (петля)."""
    coil, lamp = "Катушка", "Лампочка"
    m, phases, heat, rays, stop = disco_curve(**DISCO)
    beat = 60 / 132                          # такт музыки шортса
    fast0 = DISCO["speed_up"][1]

    def kir(k):
        x = 5896 + 8.5 * (m[k] - 1)
        hop_px = 2 * max(0.0, math.sin(phases[k])) if fast0 <= k / FPS < stop else 0.0
        return place(KIR, (x, 656), hx=round(16.5 - 8.5 * m[k], 2), hop=round(hop_px, 2))

    frames = range(len(m))
    beats = [fast0 + beat * j for j in range(int((stop - fast0) / beat) + 1)]
    steps = [
        stage(thing("Провод1", "wire", (5839, 658), x1=5834, y1=655, sag=0.5),
              thing("Провод2", "wire", (5884, 658), x1=5836, y1=656, sag=1),
              thing(lamp, "lamp", (5834, 656), heat=0, rays=0),
              thing(coil, "coil", (5862, 647), turns=7, magnet=1),
              {**kitty(KIR, 0, -1, mood=0, arms=6, hx=8, hy=-9), "at": spot((5896, 656))},
              kitty(TIM, 362.6, 1)),
        *[do(k / FPS, now(coil, magnet=round(m[k], 4)), now(lamp, heat=round(heat[k], 3), rays=round(rays[k], 3)), kir(k))
          for k in frames],
        # «Стою — темно.» — «Двигаю — горит!» — «А быстрее?» — «Дискотека!»
        do(1.2, now(KIR, mood=1)),
        do(2.4, now(TIM, mood=0)),
        do(fast0, now(TIM, arms=7, hx=7, hy=-26, kx=5, ky=-26, mood=1)),
        *[step for j, t in enumerate(beats) for step in [do(t, to(TIM, 0.12, tilt=4 if j % 2 == 0 else -4)),
                                                           *hop(TIM, t, 3, 0.25)]],
        *[do(t, spray(f"ноты{j % 2}", NOTES, (5834, 624), count=2, life=1.2, wide=10, high=16, size=1))
          for j, t in enumerate([fast0 + 0.6 * i for i in range(int((stop - fast0) / 0.6) + 1)])],
        # «А если остановиться?» — «…Темно.»
        do(stop, now(TIM, arms=0, mood=0), to(TIM, 0.15, tilt=0), now(KIR, mood=0)),
        do(9.0, now(KIR, mood=5)),
        do(9.0, now(TIM, mood=3)),
    ]
    say = [(0.1, "disco_k1", KIR), (1.2, "disco_k2", KIR), (2.4, "disco_t1", TIM), (3.9, "disco_k3", KIR),
           (7.0, "disco_t2", TIM), (9.0, "disco_k4", KIR)]
    return [cut("disco", DISCO["sec"], lens(366.0), steps, say,
                board=(0.1, 0.9, 1.3, 1.6, 2.5, 3.5, 4.0, 5.0, 6.0, 7.2, 8.5, 9.1, 10.3, 10.7))]


# ------------------------------------------------------------------ ПЛОЩАДКА
LOG, PLANKS = T["LOG"], T["PLANKS"]
LABS = {
    # день: время суток как у опытов серии на лугу; вечер — чтобы светились гирлянда и лампочка
    "lava": {"time": 0.30, "light": 0.0, "set": [[x, FLOOR, T["LAVA"]] for x in (365, 366, 367)]},
    "swing": {"time": 0.30, "light": 0.0,
              "set": [[x, y, LOG] for x in (362, 370) for y in (39, 40, 41)] + [[x, 38, PLANKS] for x in range(362, 371)]},
    "fluff": {"time": 0.30, "light": 0.0, "set": [[363, 41, T["COPPER_BLOCK"]]]},
    "garland": {"time": 0.70, "light": 0.55, "set": []},
    "saw": {"time": 0.30, "light": 0.0, "set": [[x, 41, LOG] for x in range(363, 368)]},
    "disco": {"time": 0.70, "light": 0.55, "set": [[x, 41, LOG] for x in range(364, 369)]},
}


def build(cam, code, shots):
    """Площадка у домика: мирно, без тумана и жителей, блоки опыта, свет и камера."""
    lab = LABS[code]
    cam.act([{"setup": {"time": lab["time"], "freeze": True, "rested": True, "fog": False, "peace": True,
                        "clear_inv": True, "quiet_card": True, "decor": False, "reveal": [0, 0, 640, 110]}},
             {"hud": False}])
    cam.act([{"setup": {"teleport": [[S2.ZEL, HOME_X * 16 + 8, GROUND - 11.5]]}}, {"wait": 0.5}])
    npcs = cam.status().get("npcs") or []
    near = [n["idx"] for n in npcs if abs(n["cell"][0] - 365) < 45]
    if near:
        cam.act([{"setup": {"npc_hide": near}}])
    if lab["set"]:
        cam.act([{"setup": {"set": lab["set"]}}])
    first = shots[0]["lens"][0]
    cam.act([{"setup": D3.cast({"light": lab["light"]}, {"lens": {"at": at(first[1], first[2]), "zoom": first[3]}})},
             {"wait": 0.3}])
    D3.warm_up(cam, shots)


# ------------------------------------------------------------------ ЗАПУСК
SHORTS = {"lava": ("lab", lava_shots), "swing": ("lab", swing_shots), "fluff": ("lab", fluff_shots),
          "garland": ("lab", garland_shots), "saw": ("lab", saw_shots), "disco": ("lab", disco_shots)}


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
