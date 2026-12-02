"""Съёмка ролика «Страж рассвета» (docs/video_dawn_guard.md) — по мотивам сюрреалистичного
референса: робот с ореолом красных ламп будит спящего путника, двери открываются, красная
капсула везёт его по звёздной дороге мимо планет к красному солнцу.

У нас — Мурра, сид 31337, луг. Тим (хост, пишет видео) и Кир (клиент) вечером собирают в
лаборатории у лагеря Стража рассвета из блоков логики на лучах (docs/logic.md):
  глаза — датчик «ДЕНЬ» с огоньком, антенна-будильник — огонёк и рычаг,
  голова — чип «Нейрон» (вес «день» +1, вес «будильник» +1, порог 2: оба — значит пора),
  голос — три мяу-пианино с задержками (до — ми — соль), руки — дверь на луче.
Кир уезжает на канатке к Звёздочке на небесный остров, Тим спит на лежанке. Рассвет —
датчик — нейрон — ореол загорается — «мяу-мяу-мяу» — дверь открывается, Тим просыпается
и едет на красной гондоле вверх. В обсерватории Звёздочка показывает в телескоп звёздную
дорогу мимо миров к Адскому краю — красному солнцу. Монтаж (dawn_edit.py) ныряет в него.

Всё — обычным вводом через харнесс (tools/llm_play.gd): ставят блоки ПКМ, E по рычагу,
лежанке и опоре, окно нейрона, гондола. Подготовка, не видная зрителю: стены лаборатории,
канатка, уголь в огоньках, время суток и таймлапс рассвета, «сонный» Тим.

    python tools/video/dawn_director.py --mode fast --quick     # проверка действий
    python tools/video/dawn_director.py --mode movie --take d1  # videos/dawn-guard/raw/d1.avi
    python tools/video/dawn_edit.py d1                          # монтаж
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coop_director as CD  # noqa: E402
import neuron_director as ND  # noqa: E402
import resort_director as RD  # noqa: E402

ROOT = RD.ROOT
BASE = ROOT / ".work" / "dawn"
VID = ROOT / "videos" / "dawn-guard"
RAW = VID / "raw"
SHOTS = BASE / "shots"
I = RD.I
T = RD.T
TIM, KIR = ND.TIM, ND.KIR
G = 41                      # ряд, по которому ходят у лаборатории (пол — 42)

# ------------------------------------------------------------------ ПЛОЩАДКА
# Лаборатория: стены и крыша из панелей, внутри зелёная обшивка (как кафельный зал
# референса), окно справа. Пол — панели. Дверь на луче — в левой стене, ставит Тим.
LAB_X = (346, 357)
ROOF = 35
FLOOR = 42
WINDOW = [(357, 38), (357, 39)]
DOOR = [(346, 41), (346, 40)]
BED = (356, 41)
APPLE = (356, 42)           # яблоня на месте лаборатории — срубить при подготовке
# Страж: голова — нейрон, выход влево; справа — глаза (датчик ДЕНЬ и огонёк), сверху —
# антенна-будильник (огонёк ↓ и рычаг). Слева — голос: пианино, задержка, пианино, …
NEURON = (353, 40)
SENSOR = (354, 40)
E_DAY = (355, 40)           # огонёк ←
LEVER = (353, 39)           # будильник
E_ALARM = (353, 38)         # огонёк ↓
VOICE = [((352, 40), "PIANO", 0), ((351, 40), "DELAY", 3), ((350, 40), "PIANO", 2),
         ((349, 40), "DELAY", 3), ((348, 40), "PIANO", 4), ((347, 40), "DELAY", 3)]
# Канатка: нижняя опора у двери (ступенька), верхняя — на левом краю небесного острова.
P_LOW = (328, 43)            # у лагеря: подъём ~46° — круче кабинка задевает край острова у станции
P_TOP = (350, 20)
ISLAND_BUSH = (350, 21)     # куст на месте верхней опоры — срубить при подготовке
STARGAZER = 4               # Звёздочка в Village.NPCS
GUARD = "@at:353.5,37.8"    # облачко Стража — над антенной
STAR = f"@npc:{STARGAZER}"

C_TAG = "#FFE6A8"
TAGS = [
    {"at": [354.5, 43.6], "text": "глаза: датчик «ДЕНЬ»", "color": C_TAG},
    {"at": [353.5, 36.9], "text": "будильник", "color": C_TAG},
    {"at": [353.5, 42.75], "text": "голова: чип «Нейрон»", "color": "#FF9A7A"},
    {"at": [350.0, 39.75], "text": "голос: мяу-пианино", "color": C_TAG},
    {"at": [346.5, 43.6], "text": "руки: дверь на луче", "color": C_TAG},
]

TIM_GIVE = [[I["NEURON"], 1], [I["PIANO"], 3], [I["DELAY"], 3], [I["LIGHT_DOOR"], 2], [I["PYLON"], 2],
            [I["CABLE"], 1], [I["GONDOLA"], 1]]
KIR_GIVE = [[I["EMBER"], 2], [I["SENSOR"], 1], [I["LEVER"], 1]]

# ------------------------------------------------------------------ РЕПЛИКИ
LINES = {
    "n01": "Планета Мурра. Вечер. Завтра на рассвете Тима ждут на небесном острове у Звёздочки.",
    "k01": "Тим, только не проспи! Звёздочка покажет нам в телескоп звёздную дорогу.",
    "t01": "Я всегда просыпаю… Значит, построим Стража рассвета. Он меня разбудит!",
    "n02": "У Стража всё из блоков. Глаза — датчик «День». Антенна — будильник. "
           "Голова — чип «Нейрон». Голос — мяу-пианино. А руки — дверь на луче.",
    "t02": "Нейрон слушает два входа: рассвет и будильник. Каждому — вес один, а порог — два.",
    "k02": "Значит, Страж проснётся, только когда горят оба?",
    "t03": "Ага. Сейчас ещё светло, но будильник выключен — Страж молчит. Включу его перед сном.",
    "k03": "Спокойной ночи, Тим! Жду тебя наверху, у Звёздочки.",
    "t04": "Пока! А дверь я закрою — до утра её откроет только Страж.",
    "n03": "Кир уезжает на канатке на небесный остров.",
    "t05": "Будильник — включаю! Мр-р… Спокойной ночи, Страж…",
    "n04": "Ночь. Тим спит. А Страж не спит: он ждёт рассвета.",
    "g01": "Рассвет. Будильник включён. Доброе утро, Тим.",
    "t06": "Ой! Уже утро? Страж, ты меня разбудил! И дверь открыл!",
    "g02": "Путь открыт. Гондола ждёт.",
    "n05": "Красная гондола везёт Тима над лабораторией — прямо к небесному острову.",
    "k04": "Ты не проспал! Страж сработал?",
    "t07": "Ещё как! Ореол загорелся, мяукнул три раза — и дверь открылась!",
    "z01": "Доброе утро, котики! Идёмте в обсерваторию — покажу звёздную дорогу.",
    "z02": "Вот наша Мурра. А дальше по дороге — Снег, Грибной лес, Город и Горы.",
    "z03": "А в самом конце — Адский край. Он красный и горячий, как солнце.",
    "t08": "Вот бы туда долететь!",
    "k05": "Долетим! Нужен только котолёт… и немножко смелости.",
}
SPEAKER = {"t": TIM, "k": KIR, "n": None, "g": GUARD, "z": STAR}
CAST = {
    TIM: CD.CAST[CD.TIM],
    KIR: CD.CAST[CD.KIRA],
    None: {"voice": "Russian_BrightHeroine", "speed": 1.0, "pitch": 0},
    GUARD: {"voice": "Russian_AmbitiousWoman", "speed": 0.9, "pitch": -2},
    STAR: {"voice": "Russian_HandsomeChildhoodFriend", "speed": 1.0, "pitch": 0},
}
COLORS = {TIM: "#9070C0", KIR: "#F2D24A", GUARD: "#E8483A", STAR: "#7FB8FF"}
VO = []
DUR = {}
LOG = []
MARKS = RD.MARKS


def who(key):
    return SPEAKER[key[0]]


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(VID / "voice" / f"{key}.mp3")], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def shot(tim, label):
    """Кадр хоста (shot.png харнесса) — в .work/dawn/shots для разбора дубля."""
    src = tim.io / "shot.png"
    if src.exists():
        SHOTS.mkdir(parents=True, exist_ok=True)
        try:
            shutil.copyfile(src, SHOTS / f"{len(MARKS):02d}_{label}.png")
        except OSError:
            pass


def mark(tim, label, ack=None):
    fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
    MARKS.append([label, fr, time.time()])
    print(f"[mark] {label} frame={fr}", flush=True)
    shot(tim, label)


def say(tim, key, pause=0.5, block=True):
    """Реплика: облачко над говорящим (у рассказчицы — без облачка), пауза на длину голоса."""
    d = DUR[key]
    acts = []
    if who(key):
        acts.append({"setup": {"say": {"who": who(key), "text": LINES[key], "t": d + 1.0}}})
    acts.append({"wait": max(0.05, d + pause) if block else 0.05})
    ack = tim.act(acts)
    VO.append([key, ack["start_frame"]])
    print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с{'' if block else ' (в фоне)'}", flush=True)
    return ack


def cam(tim, at=None, zoom=None, follow=None, smooth=4):
    c = {"smooth": smooth}
    if at is not None:
        c["at"] = [at[0] * 16, at[1] * 16]
    if follow is not None:
        c["follow"] = follow
    if zoom is not None:
        c["zoom"] = zoom
    tim.act([{"setup": {"cam": c}}])


def stand(x, ground=FLOOR):
    return [x * 16 + 8, ground * 16 - 11.5]


def place(cat, cell, item, turns=0):
    acts = [{"place": [list(cell)], "item": item}]
    if turns:
        acts.append({"turn": list(cell), "n": turns})
    ack = cat.act(acts + [{"wait": 0.2}])
    fails = [f for m in ack.get("macro", []) for f in m.get("fail", [])]
    if fails:
        LOG.append(["place", cat.nick, list(cell), fails])
        print(f"[!] {cat.nick} {cell}: {fails}", flush=True)
    return ack


def check(ack, what):
    fails = [f for m in ack.get("macro", []) for f in m.get("fail", [])]
    if fails:
        LOG.append([what, fails])
        print(f"[!] {what}: {fails}", flush=True)
    return not fails


def machines(cat, rect):
    ack = cat.act([{"setup": {"mprobe": list(rect)}}])
    return {tuple(m["cell"]): m for m in (ack.get("mprobe") or [])}


def neuron(tim):
    return ND.neuron_state(tim, NEURON)


def door_open(tim):
    ack = tim.act([{"setup": {"probe": [DOOR[0][0], DOOR[1][1], DOOR[0][0], DOOR[0][1]]}}])
    rows = (ack.get("probe") or {}).get("rows") or []
    return bool(rows) and all(int(r[0]) == T["LIGHT_DOOR_OPEN"] for r in rows)


def player(cat):
    return cat.status().get("player", {})


def sleeping(cat):
    return bool((cat.status().get("rest") or {}).get("sleeping"))


# ------------------------------------------------------------------ ПОДГОТОВКА (за кадром)
def prepare(tim, kir):
    tim.act([{"setup": {"time": 0.30, "freeze": True, "rested": True, "say_colors": COLORS, "fog": False,
                        "peace": True, "clear_inv": True, "quiet_card": True, "decor": False}}, {"hud": False}])
    tim.act([{"setup": {"give": [[TIM, i, n] for i, n in TIM_GIVE] + [[KIR, i, n] for i, n in KIR_GIVE]}},
             {"wait": 0.5}])
    # Яблоня на месте лаборатории и куст на месте верхней опоры.
    tim.act([{"setup": {"teleport": [[TIM, *stand(359)], [KIR, *stand(353, 21)]]}}, {"wait": 1.0}])
    res = ND.para(lambda: CD.chop(tim, APPLE, side=1), lambda: CD.chop(kir, ISLAND_BUSH, side=1))
    LOG.append(["срубили", res])
    # Стены, крыша, пол и окно; обшивка внутри; лежанка.
    x0, x1 = LAB_X
    tim.act([{"setup": {"fill": [x0, ROOF, x1, ROOF, T["ROOM_PANEL"]]}},
             {"setup": {"fill": [x0, ROOF + 1, x0, DOOR[1][1] - 1, T["ROOM_PANEL"]]}},
             {"setup": {"fill": [x1, ROOF + 1, x1, FLOOR - 1, T["ROOM_PANEL"]]}},
             {"setup": {"fill": [x0, FLOOR, x1, FLOOR, T["ROOM_PANEL"]]}},
             {"setup": {"set": [[c[0], c[1], T["GLASS"]] for c in WINDOW]}},
             {"setup": {"sheath": [x0 + 1, ROOF + 1, x1 - 1, FLOOR - 1, 1]}},
             {"setup": {"build": [[BED[0], BED[1], "CatBed"]]}}, {"wait": 0.3}])
    # Канатка (хост — его герой переносится сразу): верхняя опора на острове, нижняя у
    # двери, трос между ними, гондола внизу.
    tim.act([{"setup": {"teleport": [[TIM, *stand(P_TOP[0] + 2, P_TOP[1] + 1)]]}}, {"wait": 0.6}])
    check(tim.act([{"place": [list(P_TOP)], "item": I["PYLON"]}, {"wait": 0.3}]), "верхняя опора")
    tim.act([{"setup": {"teleport": [[TIM, *stand(P_LOW[0] - 1, P_LOW[1] + 1)], [KIR, *stand(354, FLOOR)]]}},
             {"wait": 0.6}])
    # Трос в рюкзаке — опора сама натягивает канат к ближайшей опоре.
    check(tim.act([{"place": [list(P_LOW)], "item": I["PYLON"]}, {"wait": 0.5},
                   {"place": [list(P_LOW)], "item": I["GONDOLA"]}, {"wait": 0.5}]), "нижняя опора, трос, гондола")
    st = tim.status().get("cable") or {}
    LOG.append(["канатка", {"links": st.get("links"), "cabins": st.get("cabins")}])
    print("[канатка]", st.get("links"), st.get("cabins"), flush=True)
    # Вечер: котики в лаборатории.
    tim.act([{"setup": {"time": 0.56, "freeze": True,
                        "teleport": [[TIM, *stand(350, FLOOR)], [KIR, *stand(354, FLOOR)]]}}, {"wait": 1.0}])
    probe = tim.act([{"setup": {"probe": [324, 33, 360, 45]}}]).get("probe") or {}
    LOG.append(["лаборатория", probe])
    x, y = probe.get("at", [0, 0])
    for dy, row in enumerate(probe.get("rows", [])):
        print(f"{y + dy:3d} " + "".join("." if t == 0 else ("#" if t in (1, 2, 3, 4) else chr(55 + t % 40))
                                        for t in row), flush=True)


# ------------------------------------------------------------------ РОЛИК
def episode(tim, kir):
    prepare(tim, kir)
    cam(tim, at=(351.5, 31.5), zoom=2.0, smooth=0)
    tim.act([{"wait": 1.2}])
    # 1. Вечер. Задумка.
    ack = tim.act([{"wait": 0.1}])
    mark(tim, "старт", ack)
    say(tim, "n01", pause=0.3)
    cam(tim, at=(351.5, 38.6), zoom=3.4, smooth=2.5)
    para_face(tim, kir, -1, -1)
    say(tim, "k01", pause=0.2)
    say(tim, "t01", pause=0.3)
    # 2. Стройка (монтаж ускорит): Тим — голова и голос, Кир — глаза и антенна.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "стройка", ack)

    def tim_build():
        place(tim, NEURON, I["NEURON"], turns=2)
        for cell, kind, turns in VOICE:
            place(tim, cell, I[kind], turns=turns)

    def kir_build():
        place(kir, E_DAY, I["EMBER"], turns=2)
        place(kir, SENSOR, I["SENSOR"])
        place(kir, LEVER, I["LEVER"])
        place(kir, E_ALARM, I["EMBER"], turns=1)

    ND.para(tim_build, kir_build)
    tim.act([{"setup": {"machine_set": [[E_DAY[0], E_DAY[1], {"coal": 8}], [E_ALARM[0], E_ALARM[1], {"coal": 8}]]}}])
    ND.para(lambda: tim.act([{"goto": [351, G], "max": 10}, {"face": 1}]),
            lambda: kir.act([{"goto": [355, G], "max": 10}, {"face": -1}]))
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "построили", ack)
    LOG.append(["страж", list(machines(tim, (346, 36, 357, 41)).values())])
    # 3. Из чего Страж.
    tim.act([{"setup": {"halo": {"at": list(NEURON), "src": list(NEURON), "n": 12, "r": 13.0}}}])
    cam(tim, at=(351.0, 39.2), zoom=3.6)
    tim.act([{"setup": {"tags": TAGS}}])
    say(tim, "n02", pause=0.4)
    tim.act([{"setup": {"tags": []}}])
    # 4. Голова: веса и порог в окне нейрона.
    cam(tim, at=(356.5, 39.6), zoom=3.6)
    ND.panel(tim, NEURON, dock=1)
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "нейрон", ack)
    say(tim, "t02", pause=0.0, block=False)
    # Сначала порог 2, потом веса: иначе на миг «день +1 ≥ порог 1» — Страж мяукнул бы вечером.
    for btn in ["t+", "w+:0", "w+:3"]:
        tim.act([{"wait": 0.9}, {"setup": {"neuron_press": btn}}])
    tim.act([{"wait": max(0.3, DUR["t02"] - 2.7)}])
    st = neuron(tim)
    LOG.append(["нейрон", {"w": st.get("weights"), "t": st.get("threshold")}])
    print(f"[нейрон] веса {st.get('weights')} порог {st.get('threshold')}", flush=True)
    say(tim, "k02", pause=0.2)
    ND.panel(tim, None)
    cam(tim, at=(352.5, 39.0), zoom=3.6)
    say(tim, "t03", pause=0.3)
    # 5. Кир уходит; Тим закрывает дверь.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "прощание", ack)
    cam(tim, at=(349.0, 39.0), zoom=3.4)
    say(tim, "k03", pause=0.1)
    kir.act([{"goto": [P_LOW[0] + 1, P_LOW[1]], "max": 12}, {"face": -1}])
    say(tim, "t04", pause=0.0, block=False)
    tim.act([{"goto": [348, G], "max": 8}, {"face": -1}])
    for c in DOOR:
        place(tim, c, I["LIGHT_DOOR"])
    tim.act([{"wait": max(0.2, DUR["t04"] - 2.0)}])
    # 6. Кир — на канатке вверх (сумерки).
    tim.act([{"setup": {"time_lapse": {"to": 0.68, "sec": 14.0}}}])
    cam(tim, follow=KIR, zoom=2.4, smooth=3)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "кир-едет", ack)
    say(tim, "n03", pause=0.0, block=False)
    check(kir.act([{"board": list(P_LOW), "max": 40}]), "Кир: сел")
    check(kir.act([{"ride": list(P_TOP), "max": 60}, {"goto": [355, 20], "sprint": False, "max": 10},
                   {"face": 1}]), "Кир: наверху")
    LOG.append(["Кир", player(kir).get("cell")])
    # 7. Ночь: Тим ложится.
    tim.act([{"setup": {"time": 0.71, "freeze": True, "sleepy": [TIM]}}])
    cam(tim, at=(352.5, 39.0), zoom=3.4, smooth=0)
    tim.act([{"wait": 0.4}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "ночь", ack)
    say(tim, "t05", pause=0.0, block=False)
    ND.weight(tim, LEVER, True)
    tim.act([{"wait": 0.6}])
    LOG.append(["будильник", ND.logic_on(tim, LEVER), "нейрон", neuron(tim).get("lit"), neuron(tim).get("firing")])
    tim.act([{"goto": [BED[0] - 1, G], "max": 10, "sprint": False}, {"face": 1}])
    for attempt in range(3):
        tim.act([{"use": list(BED), "key": 69}, {"wait": 0.6}])
        if sleeping(tim):
            break
        print(f"[!] лежанка: не уснул (попытка {attempt + 1}), цель {player(tim).get('target')}", flush=True)
    LOG.append(["сон", sleeping(tim)])
    tim.act([{"wait": max(0.5, DUR["t05"] - 3.5)}])
    cam(tim, at=(353.5, 39.6), zoom=4.4, smooth=1.5)
    say(tim, "n04", pause=0.5)
    # 8. Рассвет: таймлапс неба — датчик — нейрон — ореол — мяу — дверь.
    cam(tim, at=(351.5, 31.5), zoom=2.0, smooth=1.2)
    tim.act([{"setup": {"time_lapse": {"to": 0.058, "sec": 11.0}}}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "рассвет", ack)
    t0 = time.time()
    while time.time() - t0 < 150 and not neuron(tim).get("firing"):
        tim.act([{"wait": 0.25}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "страж-проснулся", ack)
    LOG.append(["рассвет", {"нейрон": neuron(tim), "секунд": round(time.time() - t0, 1)}])
    cam(tim, at=(351.5, 39.4), zoom=3.6, smooth=3)
    tim.act([{"wait": 2.4}])
    opened = door_open(tim)
    LOG.append(["дверь", opened])
    print(f"[рассвет] нейрон {'горит' if neuron(tim).get('firing') else 'НЕ горит'}, "
          f"дверь {'открыта' if opened else 'закрыта'}", flush=True)
    cam(tim, at=(354.0, 39.4), zoom=4.2, smooth=2)
    say(tim, "g01", pause=0.3)
    # Тим просыпается: сон отпущен, усталость — ноль (на лежанке встаёт сам).
    tim.act([{"setup": {"sleepy": [], "fatigue": [[TIM, 0.0]]}}, {"wait": 0.8}])
    LOG.append(["проснулся", not sleeping(tim)])
    say(tim, "t06", pause=0.2)
    say(tim, "g02", pause=0.3)
    # 9. На канатку и вверх.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "выход", ack)
    cam(tim, follow=TIM, zoom=3.0, smooth=3)
    check(tim.act([{"goto": [P_LOW[0] + 1, P_LOW[1]], "max": 12, "sprint": False}]), "Тим: к опоре")
    check(tim.act([{"board": list(P_LOW), "max": 60}]), "Тим: сел")
    cam(tim, follow=TIM, zoom=2.2, smooth=2.5)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "подъём", ack)
    say(tim, "n05", pause=0.0, block=False)
    check(tim.act([{"ride": list(P_TOP), "max": 60}]), "Тим: наверху")
    # 10. Остров.
    cam(tim, at=(355.5, 18.8), zoom=3.4, smooth=3)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "остров", ack)
    ND.para(lambda: tim.act([{"goto": [353, 20], "max": 8, "sprint": False}, {"face": 1}]),
            lambda: kir.act([{"goto": [355, 20], "max": 8, "sprint": False}, {"face": -1}]))
    say(tim, "k04", pause=0.1)
    say(tim, "t07", pause=0.2)
    say(tim, "z01", pause=0.4)
    # 11. Телескоп: ночное небо в окуляре, миры по дороге — к красному.
    ack = tim.act([{"setup": {"time": 0.90, "freeze": True, "house": STARGAZER,
                              "visited": ["snow", "mushroom", "city", "mountains", "hell"]}},
                   {"wait": 0.3}, {"setup": {"telescope": True}}, {"setup": {"telescope_sel": 0}}])
    mark(tim, "телескоп", ack)
    say(tim, "z02", pause=0.0, block=False)
    per = max(0.6, (DUR["z02"] - 1.5) / 4.0)
    for i in range(1, 5):
        tim.act([{"wait": per}, {"setup": {"telescope_sel": i}}])
    tim.act([{"wait": 1.0}])
    tim.act([{"setup": {"telescope_sel": 5}}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "красное", ack)
    say(tim, "z03", pause=0.3)
    say(tim, "t08", pause=0.1)
    say(tim, "k05", pause=1.5)
    mark(tim, "конец")


def para_face(tim, kir, ft, fk):
    ND.para(lambda: tim.act([{"face": ft}]), lambda: kir.act([{"face": fk}]))


# ------------------------------------------------------------------ ЗАПУСК
def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="d1")
    ap.add_argument("--quick", action="store_true", help="реплики по 0,3 с — проверить действия")
    a = ap.parse_args()
    for k in LINES:
        DUR[k] = 0.3 if a.quick else vdur(k)
    RAW.mkdir(parents=True, exist_ok=True)
    if SHOTS.exists():
        shutil.rmtree(SHOTS, ignore_errors=True)
    movie = RAW / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    MARKS.clear()
    VO.clear()
    ND.BASE = BASE
    tim, kir = ND.launch(movie=movie, port=24896)
    state = {"take": a.take}
    try:
        episode(tim, kir)
        state["ok"] = True
    finally:
        for c in (kir, tim):
            c.quit()
        state["marks"] = list(MARKS)
        state["vo"] = list(VO)
        state["dur"] = DUR
        state["log"] = LOG + ND.LOG
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1, default=str),
                                                  encoding="utf-8")


if __name__ == "__main__":
    main()
