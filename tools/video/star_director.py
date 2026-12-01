"""Съёмка «Звёздное зёрнышко» — ролик по мотивам ретро-фильма про странника, каменную
голову-великана и духа, открывающего путь домой (разбор — docs/video_star_seed.md).

Три процесса tools/llm_play.gd по сети: хост Тим (пишет видео), клиенты Кира и Зелёнчик.
Сцена строится напрямую (setup fill/set/build): Вечные норы под западным краем Мурграда —
зал с головой Мурлита, нора, шахта с люками на луче до улицы Мурграда. Реплики — облачка
над героями (tools/video/film_fx.gd) и голоса videos/star-seed/voice/*.mp3: режиссёр
ждёт длину каждой реплики во времени игры и пишет кадр её начала для монтажа.

    python tools/video/star_director.py --mode fast             # проверка без записи
    python tools/video/star_director.py --mode movie --take s1  # videos/star-seed/raw/s1.avi
    python tools/video/star_edit.py s1                          # монтаж

Мир — сид 31337, луг. Голова Мурлита — по оси x=336: шея-постамент с нишей для зёрнышка
(накопитель с белым светом), рот — дверь на луче, нос — канал, на уровне глаз призма и две
цветные лампы, красный луч — вверх к зеркалу, рычагу и часикам-задержкам, дальше в шахту
x 360–362: люки (двери на луче) в рядах 52, 48 и 42 (последний — в улице Мурграда).
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import threading
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import resort_director as RD  # noqa: E402

ROOT = RD.ROOT
BASE = ROOT / ".work" / "star"
VID = ROOT / "videos" / "star-seed"
RAW = VID / "raw"
T, I = RD.T, RD.I

# ------------------------------------------------------------------ СЦЕНА
# Рисунок сцены задан в рядах «как задумано» и сдвинут на DY: пол зала — ряд 74, глубже
# у этих столбцов начинается нижний пласт с другой палитрой стены и почвы.
DY = -3
HALL_X0, HALL_X1 = 326, 362          # воздух зала
HALL_Y0, HALL_Y1 = 53 + DY, 76 + DY  # воздух зала (пол — ряд FLOOR)
FLOOR = 77 + DY
SHAFT_X = (360, 361, 362)
HATCHES = (49, 46, 42)               # люки на луче; 42 — люк в улице Мурграда
TUNNEL = (363, 388, 74 + DY, 76 + DY)   # нора, откуда приходит Зелёнчик: x0, x1, y0, y1
HEAD_CX = 336                        # ось головы Мурлита и луча
EYE_ROW = 65 + DY
MOUTH_ROW = 71 + DY
NICHE = (336, 76 + DY)               # ниша в шее: сюда Зелёнчик ставит зёрнышко
LEVER = (342, 56 + DY)
BEAM_ROW = 56 + DY                   # красный луч под сводом: зеркало, рычаг, задержки
LIGHTS = [(x, y + DY) for x, y in [(328, 53), (334, 53), (344, 53), (350, 53), (356, 53), (326, 66), (326, 67),
                                   (363, 60), (363, 69), (327, 76), (326, 76), (326, 75), (368, 73), (376, 73),
                                   (384, 73)]]
VEINS = [(x, y + DY) for x, y in [(325, 58), (325, 59), (324, 59), (363, 64), (363, 65), (364, 65), (340, 52),
                                  (341, 52), (331, 52)]]


def head_tiles():
    """Голова Мурлита: мрамор (IRON_BLOCK) с тёмным контуром, уши и нос медные,
    рот — дверь на луче. Канал луча — воздух: ниша, подбородок, нос, щели глаз, лоб."""
    cx = HEAD_CX
    shape = {61: (cx - 6, cx + 6), 62: (cx - 7, cx + 7), 72: (cx - 7, cx + 7), 73: (cx - 5, cx + 5)}
    for y in range(63, 72):
        shape[y] = (cx - 8, cx + 8)
    mask = set()
    for y, (a, b) in shape.items():
        mask |= {(x, y) for x in range(a, b + 1)}
    for side in (-1, 1):                 # уши — треугольники
        base = cx + side * 6
        for y, half in ((60, 2), (59, 1), (58, 0)):
            mask |= {(x, y) for x in range(base - half, base + half + 1)}
    mask |= {(x, y) for y in range(74, 77) for x in range(cx - 2, cx + 3)}   # шея
    out = {}
    for (x, y) in mask:
        edge = any((x + dx, y + dy) not in mask for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
        out[(x, y)] = T["STEEL_WALL"] if edge and y < 74 else T["IRON_BLOCK"]
    for side in (-1, 1):
        out[(cx + side * 6, 60)] = T["COPPER_BLOCK"]
        out[(cx + side * 6, 59)] = T["COPPER_BLOCK"]
        # Глазница: тёмный ромб вокруг лампы.
        for c in ((cx + side * 3, 64), (cx + side * 3, 66), (cx + side * 4, 65)):
            out[c] = T["STEEL_WALL"]
        out[(cx + side * 5, 69)] = T["COPPER_BLOCK"]     # румянец
    out[(cx - 1, 67)] = T["COPPER_BLOCK"]               # нос
    out[(cx + 1, 67)] = T["COPPER_BLOCK"]
    air = [(cx, 76), (cx + 1, 76), (cx + 2, 76), (cx, 75), (cx, 74)]
    air += [(cx, y) for y in list(range(61, 65)) + list(range(66, 71)) + [72, 73]]
    air += [(cx + d, 65) for d in (-3, -2, -1, 0, 1, 2, 3)]
    for c in air:
        out[c] = T["AIR"]
    for x in range(cx - 3, cx + 4):
        out[(x, 71)] = T["LIGHT_DOOR"]
    return {(x, y + DY): t for (x, y), t in out.items()}


def scene_setup():
    """Партия setup: тайлы сцены (несколько fill по одному на действие), затем set и build."""
    fills = [
        [318, 46, 392, 80, T["STONE"]],
        [HALL_X0, HALL_Y0, HALL_X1, HALL_Y1, T["AIR"]],
        [TUNNEL[0], TUNNEL[2], TUNNEL[1], TUNNEL[3], T["AIR"]],
        [HALL_X0, FLOOR, TUNNEL[1], FLOOR, T["GRASS"]],
        [HALL_X0, FLOOR + 1, TUNNEL[1], FLOOR + 2, T["DIRT"]],
        [SHAFT_X[0], 42, SHAFT_X[-1], HALL_Y0 - 1, T["AIR"]],
    ]
    sets = {}
    for y in HATCHES:
        for x in SHAFT_X:
            sets[(x, y)] = T["LIGHT_DOOR"]
    sets.update(head_tiles())
    for c in LIGHTS:
        sets[c] = T["LIGHT_CRYSTAL"]
    for c in VEINS:
        sets[c] = T["CRYSTAL_BLOCK"]
    acts = [{"setup": {"fill": f}} for f in fills]
    acts.append({"setup": {"set": [[x, y, t] for (x, y), t in sets.items()]}})
    cx = HEAD_CX
    acts.append({"setup": {"build": [
        [cx, EYE_ROW, "Prism", 3],
        [cx - 3, EYE_ROW, "SignalLamp"],
        [cx + 3, EYE_ROW, "SignalLamp"],
        [cx, BEAM_ROW, "Mirror", 0],
        [LEVER[0], LEVER[1], "Lever"],
        [347, BEAM_ROW, "Delay", 3],       # 0,5 с
        [356, BEAM_ROW, "Delay", 3],
        [361, BEAM_ROW, "Mirror", 0],
        [361, 48, "Delay", 4],             # 1 с: между люками 49 и 46
        [361, 44, "Delay", 4],             # между люками 46 и 42
    ]}})
    return acts


def stand(x, row=FLOOR):
    return [x * 16 + 8, row * 16 - 11.5]


def cell_px(x, y):
    return [x * 16 + 8, y * 16 + 8]


# ------------------------------------------------------------------ РЕПЛИКИ
LINES = {
    "n01": "Глубоко под Мурградом тянутся Вечные норы. В самом большом зале спит каменный великан — Мурлит.",
    "z01": "Пожалуйста... Я так долго бродил по этим норам. Я хочу домой.",
    "t01": "Чтобы выбраться из Вечных нор, отдай своё звёздное зёрнышко.",
    "z02": "Не могу. Это всё, что осталось от моей звезды.",
    "k01": "Но Мурлит не проснётся без твоего света.",
    "z03": "Тогда смотрите. Вот мой свет!",
    "z04": "Проснись, Мурлит!",
    "n02": "Белый луч проходит через призму и делится на цвета — и глаза Мурлита загораются!",
    "c01": "Где твой дом, путник?",
    "z05": "На звезде Мурлуге.",
    "c02": "Ну что ж. Тогда зёрнышко тебе больше не нужно. Пусть оно светит Мурлиту.",
    "k02": "Подожди! А можно нам с тобой?",
    "z06": "Нет. Ваш дом — здесь, на Мурре.",
    "c03": "Раскройся!",
    "c04": "Развернись!",
    "n03": "Рычаг включён — и луч бежит через часики-задержки: люки открываются один за другим!",
    "z07": "Спасибо, стражи! Прощайте!",
    "t02": "Лети, Зелёнчик!",
    "n04": "С тех пор Мурлит больше не спит. А если ночью заглянуть в телескоп Звёздочки — "
           "звезда Мурлуга подмигивает котикам Мурры.",
}
SPEAKER = {"z": "Зелёнчик", "t": "Тим", "k": "Кира", "c": "@cat", "n": None}
COLORS = {"Зелёнчик": "#5BC236", "Тим": "#9070C0", "Кира": "#F2D24A", "@cat": "#6FF5E0"}
VO = []          # [реплика, кадр хоста] — для монтажа


def vdur(key):
    path = VID / "voice" / f"{key}.mp3"
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(path)], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


DUR = {}


def say(tim, key, pause=0.6, also=None, mid=()):
    """Реплика key: облачко над говорящим (у рассказчицы — нет) и ожидание длины голоса
    во времени игры. also — действие других котиков в это же время (поток; партии хоста
    ждут друг друга, поэтому его камера и кот — через mid: [(секунда реплики, setup)])."""
    d = DUR[key]
    who = SPEAKER[key[0]]
    acts = []
    if who:
        acts.append({"setup": {"say": {"who": who, "text": LINES[key], "t": d + 1.0}}})
    at = 0.0
    for t, s in sorted(mid, key=lambda m: m[0]):
        if t > at:
            acts.append({"wait": t - at})
            at = t
        acts.append({"setup": s})
    acts.append({"wait": max(0.05, d + pause - at)})
    th = None
    if also is not None:
        th = threading.Thread(target=also)
        th.start()
    ack = tim.act(acts)
    VO.append([key, ack["start_frame"]])
    print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с", flush=True)
    if th is not None:
        th.join()
    return ack


def para(*fns):
    """Действия разных котиков одновременно (по потоку на каждого)."""
    out = [None] * len(fns)
    err = []

    def run(i, f):
        try:
            out[i] = f()
        except Exception as e:  # noqa: BLE001
            err.append(e)
    ts = [threading.Thread(target=run, args=(i, f)) for i, f in enumerate(fns)]
    for t in ts:
        t.start()
    for t in ts:
        t.join()
    if err:
        raise err[0]
    return out


def mark(tim, label, ack=None):
    fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
    RD.MARKS.append([label, fr, time.time()])
    print(f"[mark] {label} frame={fr}", flush=True)


def cam(tim, **c):
    return tim.act([{"setup": {"cam": c}}], timeout=120)


def setup(tim, **s):
    return tim.act([{"setup": s}], timeout=120)


# ------------------------------------------------------------------ ФИЛЬМ
DUSK, DAY, NIGHT = 0.70, 0.45, 0.92   # время суток: сонные норы, Мурлит проснулся, телескоп


def ramp(t0, t1, secs, steps=12):
    """Плавная смена времени суток (свет в норах) — партия setup и пауз хоста."""
    out = []
    for k in range(1, steps + 1):
        out.append({"setup": {"time": t0 + (t1 - t0) * k / steps, "freeze": True}})
        out.append({"wait": secs / steps})
    return out


def shot(x, y, zoom, smooth=1.2):
    """Камера в точку (клетки) — setup cam."""
    return {"cam": {"at": [x * 16, y * 16], "zoom": zoom, "smooth": smooth}}


def film(tim, kira, zel):
    zelc, kirac = "Зелёнчик", "Кира"
    walk = lambda cat, x, mx=10, sprint=False: cat.act([{"goto": [x, FLOOR - 1], "sprint": sprint, "max": mx}])
    # 0. Сцена: сумерки в норах, без врагов; зал и машины; трое на местах.
    tim.act([{"setup": {"peace": True, "time": DUSK, "freeze": True, "rested": True, "fog": False,
                        "quiet_card": True, "reveal": [300, 0, 400, 90], "npc_hide": [5],
                        "say_colors": COLORS}}, {"hud": False}])
    tim.act(scene_setup())
    tim.act([{"setup": {"clear_inv": True,
                        "give": [[zelc, I["ACCUMULATOR"], 1], [zelc, I["ELYTRA"], 1], [zelc, I["FIREWORK"], 16]],
                        "teleport": [["Тим", *stand(347)], [kirac, *stand(350)], [zelc, *stand(386)]]}},
             {"setup": shot(343, 54, 2.0, 50)}, {"wait": 1.5}])
    para(lambda: tim.act([{"face": 1}]), lambda: kira.act([{"face": 1}]), lambda: zel.act([{"face": -1}]))
    tim.act([{"wait": 2.0}])
    # 1. Вечные норы: камера медленно опускается к спящему Мурлиту.
    ack = tim.act([{"setup": shot(343, 64, 2.2, 0.55)}])
    mark(tim, "старт", ack)
    say(tim, "n01", pause=0.4)
    # 2. Из норы выходит Зелёнчик.
    ack = tim.act([{"setup": shot(360, 69.5, 2.6, 1.0)}])
    mark(tim, "приход", ack)
    RD.check(zel, walk(zel, 356, 14), "Зелёнчик идёт")
    zel.act([{"face": -1}])
    say(tim, "z01", pause=0.5, mid=[(0.3, shot(354, 71, 2.9, 1.2))])
    # 3. Стражи.
    tim.act([{"goto": [349, FLOOR - 1], "sprint": False, "max": 4}, {"face": 1}, {"setup": shot(353, 71, 2.9, 1.2)}])
    say(tim, "t01")
    say(tim, "z02")
    kira.act([{"goto": [352, FLOOR - 1], "sprint": False, "max": 4}, {"face": 1}])
    say(tim, "k01", pause=0.6)
    # 4. «Вот мой свет»: Зелёнчик идёт к шее Мурлита и ставит зёрнышко в нишу.
    mark(tim, "свет")
    para(lambda: say(tim, "z03", pause=0.2, mid=[(0.8, shot(343, 70.5, 2.6, 0.9))]),
         lambda: zel.act([{"wait": 1.0}, {"goto": [340, FLOOR - 1], "sprint": False, "max": 10}]),
         lambda: (time.sleep(0.6), kira.act([{"face": -1}])))
    tim.act([{"face": -1}])
    zel.act([{"face": -1}])
    RD.check(zel, zel.act([{"place": [list(NICHE)], "item": I["ACCUMULATOR"], "walk": False}]), "зёрнышко")
    say(tim, "z04", pause=0.1)
    ack = tim.act([{"setup": {"build": [[NICHE[0], NICHE[1], "Accumulator", 3]],
                              "machine_set": [[NICHE[0], NICHE[1], {"stored": 900.0, "color": 7, "mode": 1}]],
                              **shot(HEAD_CX, 64, 2.3, 1.2)}}])
    mark(tim, "пробуждение", ack)
    tim.act([{"wait": 0.5}] + ramp(DUSK, DAY, 2.6))
    say(tim, "n02", pause=0.3)
    # 5. Изо рта Мурлита выходит Радужный кот.
    ack = tim.act([{"setup": {"cat": {"hatch": cell_px(HEAD_CX, MOUTH_ROW), "speed": 60}, **shot(340, 66, 2.6, 1.0)}},
                   {"setup": {"cat": {"to": cell_px(HEAD_CX + 3, 62 + DY)}}}, {"wait": 1.8},
                   {"setup": {"cat": {"follow": zelc, "off": [-14, -36], "speed": 80}}}, {"wait": 1.4},
                   {"setup": shot(342, 71, 2.8, 1.0)}])
    mark(tim, "кот", ack)
    zel.act([{"face": 1}])
    zel.act([{"face": -1}])
    say(tim, "c01")
    say(tim, "z05")
    # «Пусть оно светит Мурлиту»: кот облетает нишу с зёрнышком и возвращается.
    tim.act([{"setup": {"cat": {"to": cell_px(NICHE[0] + 1, NICHE[1] - 1), "speed": 70}}}])
    say(tim, "c02", mid=[(5.2, {"cat": {"follow": zelc, "off": [-14, -36]}})])
    # 6. Можно с тобой? — Нет.
    kira.act([{"goto": [344, FLOOR - 1], "sprint": True, "max": 6}, {"face": -1}])
    zel.act([{"face": 1}])
    say(tim, "k02")
    say(tim, "z06", pause=0.6)
    # 7. «Раскройся! Развернись!» — кот у рычага, луч бежит по задержкам к люкам.
    tim.act([{"setup": {"cat": {"to": [LEVER[0] * 16 + 8, LEVER[1] * 16 - 6], "speed": 110}, **shot(345, 58, 2.2, 1.0)}},
             {"wait": 2.2}])
    say(tim, "c03", pause=0.1)
    ack = tim.act([{"setup": {"machine_set": [[LEVER[0], LEVER[1], {"on": True}]], **shot(352, 54, 1.8, 0.9)}}])
    mark(tim, "рычаг", ack)
    tim.act([{"wait": 0.4}])
    say(tim, "c04", pause=0.2)
    tim.act([{"setup": {"cat": {"to": cell_px(361, 63 + DY + 3), "speed": 100}}}])
    say(tim, "n03", pause=0.3)
    # 8. Прощание и взлёт.
    tim.act([{"setup": shot(354, 70.5, 2.6, 1.0)}])
    para(lambda: zel.act([{"goto": [359, FLOOR - 1], "sprint": False, "max": 10}, {"face": -1}]),
         lambda: kira.act([{"wait": 0.6}, {"goto": [354, FLOOR - 1], "sprint": False, "max": 8}, {"face": 1}]),
         lambda: tim.act([{"goto": [352, FLOOR - 1], "sprint": False, "max": 8}, {"face": 1}]))
    say(tim, "z07", pause=0.2)
    say(tim, "t02", pause=0.1)
    tim.act([{"setup": {"cat": {"follow": zelc, "off": [12, -40], "speed": 700},
                        "cam": {"follow": zelc, "zoom": 2.0, "smooth": 5.0}}}])
    zel.act([{"face": 1}])
    mark(tim, "взлёт")
    res = zel.act([{"rocket": 1, "until_row": 24, "max": 6.0, "gap": 0.45}])
    print("[взлёт]", res.get("macro"), flush=True)
    # Камера остаётся у островка звездочёта, Зелёнчик улетает к звёздам.
    ack = tim.act([{"setup": shot(366, 21, 1.6, 1.5)}])
    mark(tim, "небо", ack)
    zel.act([{"rocket": 1, "until_row": -10, "max": 4.0, "gap": 0.45}])
    tim.act([{"wait": 1.5}, {"setup": {"cat": {"bye": True}}}, {"wait": 1.0}])
    # 9. Ночь. Телескоп Звёздочки.
    ack = tim.act([{"setup": {"time": NIGHT, "freeze": True, "house": 4}}, {"wait": 0.3},
                   {"setup": {"telescope": True}}])
    mark(tim, "телескоп", ack)
    say(tim, "n04", pause=2.5)
    mark(tim, "конец")


class Cat(RD.Cat):
    """Кот режиссёра: действие без макроса (setup, hud) идёт 0 с, а не 0,5 с по умолчанию
    харнесса, — паузы между репликами и смена света считаются точно."""

    def act(self, actions, timeout=900, **extra):
        for a in actions:
            if "dur" not in a and not any(k in a for k in ("wait", "goto", "place", "face", "rocket", "dig")):
                a["dur"] = 0.0
        return super().act(actions, timeout=timeout, **extra)


def launch(movie=None, fps=30, port=24830):
    tim = Cat("tim", "Тим", BASE / "tim", "host")
    kira = Cat("kira", "Кира", BASE / "kira", "client")
    zel = Cat("zel", "Зелёнчик", BASE / "zel", "client")
    clock = BASE / "clock.txt"
    BASE.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    tim.start([f"--port={port}", "--look=73", "--seed=31337", "--biome=meadow", "--real-files"],
              {"APPDATA": str(BASE / "app_tim")}, movie=movie, fps=fps, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 120 and not (tim.io / "lobby.json").exists():
        time.sleep(0.5)
    for cat, look in ((kira, 67), (zel, 8785)):
        for attempt in range(4):
            cat.start([f"--port={port}", f"--look={look}", "--real-files"], {"APPDATA": str(BASE / f"app_{cat.name}")},
                      fps=fps, clock_in=clock if movie else None)
            try:
                cat.wait_ready(300)
                break
            except RuntimeError:
                if attempt == 3:
                    raise
                time.sleep(2.0)
    tim.wait_ready(300)
    return tim, kira, zel


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="s1")
    a = ap.parse_args()
    for k in LINES:
        DUR[k] = vdur(k)
    RAW.mkdir(parents=True, exist_ok=True)
    movie = RAW / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    RD.MARKS.clear()
    VO.clear()
    tim, kira, zel = launch(movie=movie)
    state = {"take": a.take}
    try:
        film(tim, kira, zel)
        state["ok"] = True
    finally:
        state["marks"] = list(RD.MARKS)
        state["vo"] = list(VO)
        state["dur"] = DUR
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
        for c in (zel, kira, tim):
            c.quit()


if __name__ == "__main__":
    main()
