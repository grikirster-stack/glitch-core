"""Съёмка летсплея «Мур-Глитч вдвоём», серия 2 — «Полёт на котолёте» (docs/video_lets_play_2.md).

Продолжение серии 1 (coop_director.py): тот же мир (сид 31337, луг), утро второго дня. На
складе лагеря — груз первой серии. Тим (хост, пишет видео) и Кир (клиент) добирают груз
(Тим — шахта за железом, Кир — брёвна, яблоки и цветы), жмут «Построить котолёт» на доске,
узнают, что баку нужно Радужное ядро с шестью дугами, а заправку ночью придёт ломать
отряд Глюка, — строят у котолёта крепость (две башни, стены, фонари: «Каменный замок»),
зажигают шесть дуг одной горелкой, второй и смесителем (уголь — красный, медь — зелёный,
кристалл — синий, смеси — жёлтый, голубой, пурпурный), держат последнюю ночь, пока бак
заправляется, садятся в кабину — красная кнопка — полёт — посадка на снежной планете.

Всё — обычным вводом через харнесс (tools/llm_play.gd): клавиши, мышь, клики по окну
склада, столбы «tower», кабина котолёта (aboard/launch). За кадром: груз первой серии в
сундуке, недостающий груз в рюкзаке Тима (добыча в монтаже ускорена), смена топлива в
горелках, неуязвимость в ночном бою (крепость держит отряд снаружи).

    python tools/video/lets2_director.py --tts                     # голоса (MiniMax)
    python tools/video/lets2_director.py --mode fast --quick       # проверка без записи
    python tools/video/lets2_director.py --mode movie --take q1    # videos/lets-play-2/raw/q1.avi
    python tools/video/lets2_motion.py …                           # монтаж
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
import resort_director as RD  # noqa: E402

ROOT = RD.ROOT
BASE = ROOT / ".work" / "coop2"
VID = ROOT / "videos" / "lets-play-2"
RAW = VID / "raw"
SHOTS = BASE / "shots"
I = RD.I
T = RD.T
TIM, KIR = CD.TIM, CD.KIRA
BOARD, CHEST = CD.BOARD, CD.CHEST

# Груз после серии 1 (журнал дубля p6) и что добираем сегодня.
EP1_CARGO = [[I["LOG"], 8], [I["STONE"], 9], [I["COAL"], 16], [I["COPPER_ORE"], 3], [I["APPLE"], 8],
             [I["FLOWER"], 3]]
TIM_TOPUP = [[I["LOG"], 20], [I["STONE"], 75], [I["COAL"], 4], [I["COPPER_ORE"], 12], [I["IRON_ORE"], 6]]
CARGO = CD.CARGO
SHAFT_X = 299                  # новая шахта Тима — левее старой, к железу
SHAFT_ROWS = (44, 58)
IRON_VEIN = [(SHAFT_X + 1, 55), (SHAFT_X + 1, 56), (SHAFT_X + 2, 56)]   # у этого сида железа у лагеря нет
ROCKET_HINT = (330, 44)        # котолёт встаёт на площадке у края лагеря (в пробе — 333, 43)

# ------------------------------------------------------------------ РЕПЛИКИ
LINES = {
    "a01": "Тим, проснулся? Сегодня летим на котолёте!",
    "a02": "Сначала груз. Смотри на доску: ещё брёвна, камень, медь и железо.",
    "a03": "Я опять наверх — рубить яблони и рвать цветы!",
    "a04": "А я в шахту, за железом. Оно глубже меди.",
    "b01": "Копаю вниз… вот оно, железо! Серые камни с рыжими точками!",
    "b02": "Ещё одна яблоня — и брёвен хватит!",
    "b03": "Всё в сундук! Шифт и клик — стопка за стопкой.",
    "b04": "Все полоски зелёные! Груз собран!",
    "c01": "Жму «Построить котолёт»!",
    "c02": "Ого-о-о! Настоящая ракета! С иллюминатором!",
    "c03": "Бак пуст. Нужно Радужное ядро и шесть цветных дуг.",
    "c04": "А когда начнётся заправка — придёт отряд Глюка. Будет последняя ночь.",
    "d01": "Тогда строим крепость! Чур, моя башня слева!",
    "d02": "А моя справа. И стены, и фонари на стенах — тени света боятся.",
    "d03": "Каменный замок! Теперь отряд Глюка к котолёту не пробьётся.",
    "e01": "Теперь ядро. Ставлю у котолёта, а рядом — смеситель и две горелки.",
    "e02": "Уголь горит красным, медь — зелёным, кристалл — синим.",
    "e03": "Красный и зелёный вместе — жёлтый! Зелёный и синий — голубой!",
    "e04": "Последняя — пурпурная: красный и синий. Шесть из шести!",
    "f01": "Ой! Сразу стемнело!",
    "f02": "Заправка пошла — девяносто секунд. Держим котолёт!",
    "f03": "Ниндзя! Трое! И тени летят!",
    "f04": "Пусть скачут по башням — к котолёту не пробьются! А фонари гонят тени.",
    "f05": "Бей тень! Лапой, лапой!",
    "f06": "Бак почти полный… ещё чуть-чуть!",
    "f07": "Бак полон! Все на борт!",
    "g01": "Курс — Снег! Жму красную кнопку!",
    "g02": "Мы летим! Мы правда летим!",
    "h01": "Брр! Тут снег! И у нас ушанки и варежки!",
    "h02": "Это снежная планета. Первый полёт — получилось!",
    "h03": "А что тут дальше?",
    "h04": "Узнаем в следующей серии. Подписывайтесь!",
}
SPEAKER = {"a01": KIR, "a02": TIM, "a03": KIR, "a04": TIM, "b01": TIM, "b02": KIR, "b03": TIM, "b04": KIR,
           "c01": TIM, "c02": KIR, "c03": TIM, "c04": TIM, "d01": KIR, "d02": TIM, "d03": TIM, "e01": TIM,
           "e02": TIM, "e03": KIR, "e04": TIM, "f01": KIR, "f02": TIM, "f03": KIR, "f04": TIM, "f05": TIM,
           "f06": TIM, "f07": KIR, "g01": TIM, "g02": KIR, "h01": KIR, "h02": TIM, "h03": KIR, "h04": TIM}
VOICES = {TIM: {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
          KIR: {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0}}   # Кир — мальчик
EXTRA = {
    "yt_hook": (KIR, "Ниндзя! Трое! И тени летят!"),
    "yt_outro": (TIM, "Понравилось? Ставь лайк и подписывайся на канал KirBorgG — в следующей серии гуляем по "
                      "снежной планете!"),
}
COLORS = CD.COLORS
VO = []
DUR = {}
LOG = []
MARKS = RD.MARKS


def voice_path(key):
    return VID / "voice" / f"{key}.mp3"


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(voice_path(key))], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def tts():
    import physics_tts as PT
    (VID / "voice").mkdir(parents=True, exist_ok=True)
    done_file = VID / "voice" / "_done.json"
    done = json.loads(done_file.read_text(encoding="utf-8")) if done_file.exists() else {}
    key = None
    todo = {k: (SPEAKER[k], v) for k, v in LINES.items()}
    todo.update(EXTRA)
    for name, (who, text) in todo.items():
        out = voice_path(name)
        stamp = f"{VOICES[who]['voice_id']}|{text}"
        if out.exists() and done.get(name) == stamp:
            continue
        key = key or PT.api_key()
        out.write_bytes(PT.synth(text, VOICES[who], key))
        done[name] = stamp
        done_file.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print("[tts]", name, out.stat().st_size, flush=True)


# ------------------------------------------------------------------ ПОМОЩНИКИ
def mark(tim, label, ack=None):
    fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
    MARKS.append([label, fr, time.time()])
    print(f"[mark] {label} frame={fr}", flush=True)
    src = tim.io / "shot.png"
    if src.exists():
        SHOTS.mkdir(parents=True, exist_ok=True)
        try:
            shutil.copyfile(src, SHOTS / f"{len(MARKS):02d}_{label}.png")
        except OSError:
            pass


def say(tim, key, pause=0.5, block=True):
    d = DUR[key]
    acts = [{"setup": {"say": {"who": SPEAKER[key], "text": LINES[key], "t": d + 1.0}}}]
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


def stand(x, ground):
    return [x * 16 + 8, ground * 16 - 11.5]


def voy(cat):
    return cat.status().get("voyage") or {}


def fails(ack):
    return [f for m in ack.get("macro", []) for f in m.get("fail", [])]


def place(cat, cells, item):
    ack = cat.act([{"place": [list(c) for c in cells], "item": item}, {"wait": 0.1}])
    if fails(ack):
        LOG.append(["place", cat.nick, item, fails(ack)])
        print(f"[!] {cat.nick} ставит {item}: {fails(ack)}", flush=True)
    return ack


# ------------------------------------------------------------------ ПОДГОТОВКА (за кадром)
def prepare(tim, kir):
    tim.act([{"setup": {"time": 0.24, "freeze": True, "rested": True, "say_colors": COLORS, "fog": False,
                        "peace": True, "clear_inv": True, "cam": {"zoom": 2.3}}}])
    # Склад серии 1 и её груз.
    tim.act([{"setup": {"build": [[*BOARD, "Storage"], [*CHEST, "Chest"]]}},
             {"setup": {"give": [[TIM, i, n] for i, n in EP1_CARGO]}},
             {"setup": {"teleport": [[TIM, *stand(BOARD[0] + 3, 44)], [KIR, *stand(BOARD[0] - 3, 44)]]}},
             {"wait": 0.8}])
    moved = CD.deposit(tim, CHEST, CARGO)
    LOG.append(["груз серии 1", moved, voy(tim).get("cargo")])
    # Шахта серии 1 (слева от лагеря) — открыта, как её оставил Тим.
    # Жила железа у новой шахты Тима (у этого сида у лагеря его нет).
    tim.act([{"setup": {"fill": [CD.SHAFT_X[0], 44, CD.SHAFT_X[1], CD.SHAFT_BOTTOM - 1, 0]}},
             {"setup": {"set": [[c[0], c[1], T["IRON_ORE"]] for c in IRON_VEIN]}},
             {"setup": {"teleport": [[TIM, *stand(BOARD[0] + 2, 44)], [KIR, *stand(BOARD[0] - 2, 44)]]}},
             {"wait": 1.0}])
    probe = tim.act([{"setup": {"probe": [290, 40, 350, 64]}}]).get("probe") or {}
    iron = [(probe["at"][0] + x, probe["at"][1] + y) for y, row in enumerate(probe.get("rows", []))
            for x, t in enumerate(row) if t == T["IRON_ORE"]]
    LOG.append(["железо у лагеря", iron[:12]])
    return iron


# ------------------------------------------------------------------ СЕРИЯ
def episode(tim, kir):
    iron = prepare(tim, kir)
    cam(tim, at=(318.0, 40.0), zoom=2.3, smooth=0)
    tim.act([{"wait": 1.0}])
    # 1. Утро второго дня.
    ack = tim.act([{"wait": 0.1}])
    mark(tim, "старт", ack)
    CD.para(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
    say(tim, "a01")
    cam(tim, follow="", zoom=2.3)
    ack = tim.act([{"wait": 0.05}])
    CD.open_board(tim)
    mark(tim, "доска", ack)
    say(tim, "a02", pause=0.4)
    LOG.append(["доска утром", voy(tim).get("cargo")])
    CD.ui_close(tim)
    say(tim, "a03", pause=0.2)
    say(tim, "a04", pause=0.3)
    # 2. Добыча (в монтаже ×4): Кир — наверху, Тим — шахта за железом.
    ack = tim.act([{"setup": {"freeze": False}}])
    mark(tim, "добыча", ack)
    res = {}
    import threading
    kth = threading.Thread(target=lambda: res.setdefault("kir", CD.kira_gather(kir)))
    kth.start()
    tim.act([{"goto": [SHAFT_X, 43], "max": 14}])
    shaft = [[x, y] for y in range(SHAFT_ROWS[0], SHAFT_ROWS[1] + 1) for x in (SHAFT_X, SHAFT_X - 1)]
    a = tim.act([{"dig": shaft, "per": 4}], timeout=900)
    res["шахта"] = [m.get("ok") for m in a.get("macro", [])]
    near_iron = [c for c in iron if abs(c[0] - SHAFT_X) <= 4 and SHAFT_ROWS[0] <= c[1] <= SHAFT_ROWS[1] + 4]
    if near_iron:
        a = tim.act([{"dig": [list(c) for c in near_iron[:3]], "per": 4, "walk": True}], timeout=600)
        res["железо"] = [m.get("ok") for m in a.get("macro", [])]
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "железо", ack)
    say(tim, "b01", pause=0.2)
    # Недостающий груз — в рюкзак Тима (добыча за кадром, монтаж — ускоренно).
    tim.act([{"setup": {"give": [[TIM, i, n] for i, n in TIM_TOPUP]}}])
    tim.act([{"goto": [SHAFT_X, SHAFT_ROWS[1]], "max": 8}])
    ack = tim.act([{"tower": SHAFT_ROWS[1] - 42, "item": I["STONE"]}], timeout=600)
    mark(tim, "наверх", ack)
    kth.join(300)
    LOG.append(["добыча", res])
    # 3. Груз на склад.
    ack = tim.act([{"setup": {"freeze": True, "time": 0.42}}, {"wait": 0.05}])
    mark(tim, "груз", ack)
    kir.act([{"goto": [CHEST[0] + 4, 43], "max": 40}])
    say(tim, "b02", pause=0.1)
    say(tim, "b03", pause=0.0, block=False)
    CD.deposit(tim, CHEST, CARGO)
    CD.deposit(kir, CHEST, CARGO)
    CD.open_board(tim)
    v = voy(tim)
    LOG.append(["груз собран", v.get("ready"), v.get("cargo")])
    print("[груз]", v.get("ready"), flush=True)
    say(tim, "b04", pause=0.3)
    # Рюкзаки на крепость и ядро (за кадром): камень и фонари обоим, Тиму — ядро, горелки, смеситель.
    tim.act([{"setup": {"give": [[TIM, I["STONE"], 30], [TIM, I["LAMP"], 3], [TIM, I["RAINBOW_CORE"], 1],
                                 [TIM, I["BURNER"], 2], [TIM, I["MIXER"], 1],
                                 [KIR, I["STONE"], 30], [KIR, I["LAMP"], 3]]}}])
    # 4. Котолёт.
    p = tim.status().get("panel", {})
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "котолёт", ack)
    say(tim, "c01", pause=0.0, block=False)
    tim.act([{"wait": 1.2}])
    if p.get("storage_build"):
        tim.act([{"click": p["storage_build"]}, {"wait": 0.3}])
    CD.ui_close(tim)
    cam(tim, at=(330.0, 39.5), zoom=2.4, smooth=3)
    tim.act([{"wait": 4.6}])
    v = voy(tim)
    rc = v.get("rocket") or [-1, -1]
    LOG.append(["котолёт", rc, v.get("build")])
    print("[котолёт]", rc, v.get("build"), flush=True)
    if rc[0] < 0:
        tim.act([{"setup": {"rocket": {"near": list(ROCKET_HINT), "to": "snow", "fuel": 0.0}}}, {"wait": 1.0}])
        rc = voy(tim).get("rocket")
    x0, floor = rc[0], rc[1] + 1
    say(tim, "c02", pause=0.2)
    say(tim, "c03", pause=0.2)
    say(tim, "c04", pause=0.3)
    # 5. Крепость (в монтаже ×3): башня Кира слева, Тима — справа; стены и фонари.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "крепость", ack)
    say(tim, "d01", pause=0.0, block=False)
    cam(tim, at=(x0 + 2.0, floor - 5.0), zoom=1.9, smooth=3)
    left_t, right_t = x0 - 3, x0 + 7
    lwall = [(x, y) for y in (floor - 1, floor - 2, floor - 3) for x in (x0 - 7, x0 - 6, x0 - 5)]
    rwall = [(x, y) for y in (floor - 2, floor - 3, floor - 4) for x in (x0 + 8, x0 + 9, x0 + 10)]

    def kir_build():
        kir.act([{"goto": [left_t, floor - 1], "max": 16}])
        kir.act([{"tower": 8, "item": I["STONE"]}], timeout=600)
        kir.act([{"goto": [x0 - 9, floor - 1], "max": 10}])
        place(kir, lwall, I["STONE"])
        place(kir, [(x0 - 7, floor - 4), (x0 - 5, floor - 4), (left_t - 1, floor - 6)], I["LAMP"])

    def tim_build():
        # Реплика Тима — после реплики Кира, не поверх неё.
        tim.act([{"wait": DUR["d01"] + 0.25}])
        say(tim, "d02", pause=0.0, block=False)
        tim.act([{"goto": [right_t, floor - 2], "max": 16}])
        tim.act([{"tower": 8, "item": I["STONE"]}], timeout=600)
        tim.act([{"goto": [x0 + 12, floor - 2], "max": 10}])
        place(tim, rwall, I["STONE"])
        place(tim, [(x0 + 8, floor - 5), (x0 + 10, floor - 5), (right_t + 1, floor - 6)], I["LAMP"])

    CD.para(kir_build, tim_build)
    tim.act([{"wait": 1.2}])
    v = voy(tim)
    LOG.append(["крепость", v.get("fort"), v.get("fort_name")])
    print("[крепость]", v.get("fort"), v.get("fort_name"), flush=True)
    CD.para(lambda: tim.act([{"goto": [x0 + 4, floor - 1], "max": 12}, {"face": -1}]),
            lambda: kir.act([{"goto": [x0 - 1, floor - 1], "max": 12}, {"face": 1}]))
    cam(tim, at=(x0 + 2.0, floor - 5.0), zoom=1.9, smooth=3)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "замок", ack)
    say(tim, "d03", pause=0.3)
    # 6. Радужное ядро и шесть дуг (в монтаже — по дуге на слово).
    core, mix, ba, bb = (x0 + 2, rc[1]), (x0 + 3, rc[1]), (x0 + 4, rc[1]), (x0 + 3, rc[1] - 1)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "ядро", ack)
    cam(tim, at=(x0 + 3.0, rc[1] - 2.0), zoom=3.0, smooth=3)
    say(tim, "e01", pause=0.0, block=False)
    tim.act([{"goto": [x0 + 6, floor - 1], "max": 8}, {"face": -1}])
    for cell, item, turns in [(core, I["RAINBOW_CORE"], 0), (mix, I["MIXER"], 2), (ba, I["BURNER"], 2),
                              (bb, I["BURNER"], 1)]:
        acts = [{"place": [list(cell)], "item": item}]
        if turns:
            acts.append({"turn": list(cell), "n": turns})
        a = tim.act(acts + [{"wait": 0.15}])
        if fails(a):
            print(f"[!] ядро: {item} {cell} {fails(a)}", flush=True)
            LOG.append(["ядро", item, cell, fails(a)])
    tim.act([{"wait": max(0.3, DUR["e01"] - 2.5)}])
    m = {tuple(x["cell"]): x for x in (tim.act([{"setup": {"mprobe": [core[0], bb[1], ba[0], core[1]]}}])
                                        .get("mprobe") or [])}
    LOG.append(["ядро поставлено", {str(k): [v.get("kind"), v.get("dir")] for k, v in m.items()}])
    fix = []
    if (m.get(mix) or {}).get("dir") != 2:
        fix.append([*mix, {"dir": 2}])
    if (m.get(ba) or {}).get("dir") != 2:
        fix.append([*ba, {"dir": 2}])
    if (m.get(bb) or {}).get("dir") != 1:
        fix.append([*bb, {"dir": 1}])
    if fix:
        print("[!] направления — за кадром", fix, flush=True)
        tim.act([{"setup": {"machine_set": fix}}])
    say(tim, "e02", pause=0.0, block=False)
    arcs = [("R", [[I["COAL"], 4]], []), ("Y", [[I["COAL"], 4]], [[I["COPPER_ORE"], 4]]),
            ("G", [], [[I["COPPER_ORE"], 4]]), ("C", [[I["CRYSTAL"], 4]], [[I["COPPER_ORE"], 4]]),
            ("B", [[I["CRYSTAL"], 4]], [])]
    lit = []
    for k, (name, fa, fb) in enumerate(arcs):
        if k == 2:
            # Две дуги уже прошли (по 1,45 с игрового времени) — дождаться конца e02.
            tim.act([{"wait": max(0.05, DUR["e02"] + 0.25 - 2 * 1.45)}])
            say(tim, "e03", pause=0.0, block=False)
        tim.act([{"setup": {"machine_set": [[*ba, {"fuel": fa, "burn_left": 0.0, "color": 0}],
                                            [*bb, {"fuel": fb, "burn_left": 0.0, "color": 0}]]}}, {"wait": 1.4}])
        ack = tim.act([{"wait": 0.05}])
        mark(tim, f"дуга-{name}", ack)
        lit.append([name, voy(tim).get("arcs")])
    tim.act([{"wait": 1.0}])
    # 7. Последняя дуга — последняя ночь: время идёт, «тишина» снята, котики неуязвимы
    #    (крепость держит отряд снаружи — бой для кадра).
    tim.act([{"setup": {"peace": False, "freeze": False, "invuln": 400, "rested": True}}])
    say(tim, "e04", pause=0.0, block=False)
    tim.act([{"wait": 2.0}])
    tim.act([{"setup": {"machine_set": [[*ba, {"fuel": [[I["CRYSTAL"], 12]], "burn_left": 0.0, "color": 0}],
                                        [*bb, {"fuel": [[I["COAL"], 12]], "burn_left": 0.0, "color": 0}]]}},
             {"wait": 0.6}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "дуга-M", ack)
    v = voy(tim)
    lit.append(["M", v.get("arcs")])
    LOG.append(["дуги", lit, "заправка", v.get("fueling")])
    print("[дуги]", lit, "заправка", v.get("fueling"), flush=True)
    tim.act([{"wait": max(0.2, DUR["e04"] - 2.5)}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "ночь", ack)
    cam(tim, at=(x0 + 1.0, floor - 5.0), zoom=1.7, smooth=2)
    say(tim, "f01", pause=0.2)
    say(tim, "f02", pause=0.2)
    th = tim.status().get("nearby_threats", [])
    LOG.append(["отряд", [(t["kind"], t["cell"]) for t in th]])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "отряд", ack)
    say(tim, "f03", pause=0.2)
    say(tim, "f04", pause=0.3)
    # Оборона: Кир бьёт тени у стен, Тим держит котолёт.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "бой", ack)
    say(tim, "f05", pause=0.0, block=False)
    fuel_log = []
    t0 = time.time()
    said6 = False
    while time.time() - t0 < 200:
        v = voy(tim)
        fuel_log.append([round(time.time() - t0, 1), round(v.get("fuel", 0), 2), v.get("raiders"),
                         round(v.get("rocket_hp", 0))])
        if v.get("fuel", 0) >= 0.85 and not said6:
            said6 = True
            ack = tim.act([{"wait": 0.05}])
            mark(tim, "почти", ack)
            say(tim, "f06", pause=0.0, block=False)
        if v.get("fuel", 0) >= 1.0:
            break
        CD.para(lambda: kir.act([{"fight": "phantom", "max": 4, "advance": True}], timeout=60),
                lambda: tim.act([{"fight": "ninja", "max": 4, "advance": False}], timeout=60))
    LOG.append(["заправка", fuel_log])
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "бак", ack)
    tim.act([{"setup": {"peace": True, "time": 0.82, "freeze": True}}])
    CD.para(lambda: tim.act([{"goto": [x0 + 1, floor - 1], "max": 12}, {"face": -1}]),
            lambda: kir.act([{"goto": [x0 - 1, floor - 1], "max": 12}, {"face": 1}]))
    cam(tim, at=(x0 + 0.5, floor - 4.0), zoom=2.6, smooth=2)
    say(tim, "f07", pause=0.3)
    # 8. На борт, кнопка, полёт.
    kir.act([{"setup": {"aboard": True}}, {"wait": 0.5}])
    tim.act([{"setup": {"aboard": True}}, {"wait": 0.4}])
    cam(tim, follow=TIM, zoom=3.6, smooth=0)
    ack = tim.act([{"wait": 0.5}])
    mark(tim, "кабина", ack)
    say(tim, "g01", pause=0.1)
    ack = tim.act([{"setup": {"launch": True}}, {"wait": 0.1}])
    LOG.append(["кнопка", ack.get("launch")])
    print("[кнопка]", repr(ack.get("launch")), flush=True)
    mark(tim, "отсчёт", ack)
    t0 = time.time()
    flew = False
    while time.time() - t0 < 90:
        v = voy(tim)
        if v.get("countdown", 0) < 0 and not flew:
            flew = True
            ack = tim.act([{"wait": 0.05}])
            mark(tim, "полёт", ack)
            say(tim, "g02", pause=0.0, block=False)
        if flew and v.get("biome") == "snow" and voy(kir).get("biome") == "snow":
            break
        tim.act([{"wait": 0.25}])
    tim.act([{"wait": 3.6}])
    # 9. Снег.
    tim.act([{"setup": {"peace": True, "rested": True, "fog": False, "say_colors": COLORS, "time": 0.3,
                        "freeze": True}}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "снег", ack)
    v = voy(tim)
    rc2 = v.get("rocket") or [320, 40]
    LOG.append(["снег", {"rocket": rc2, "tim": tim.status().get("player", {}).get("cell"),
                         "kir": kir.status().get("player", {}).get("cell")}])
    cam(tim, at=(rc2[0] - 1.0, rc2[1] - 3.0), zoom=2.6, smooth=0)
    tim.act([{"wait": 0.8}])
    CD.para(lambda: tim.act([{"goto": [rc2[0] - 2, rc2[1]], "max": 6}, {"face": -1}]),
            lambda: kir.act([{"goto": [rc2[0] - 5, rc2[1]], "max": 6}, {"face": 1}]))
    say(tim, "h01", pause=0.2)
    cam(tim, at=(rc2[0] - 6.0, rc2[1] - 4.0), zoom=1.8, smooth=1.6)
    say(tim, "h02", pause=0.2)
    cam(tim, at=(rc2[0] - 3.0, rc2[1] - 2.5), zoom=2.8, smooth=2)
    say(tim, "h03", pause=0.2)
    say(tim, "h04", pause=1.5)
    mark(tim, "конец")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="q1")
    ap.add_argument("--quick", action="store_true", help="реплики по 0,3 с — проверить действия")
    ap.add_argument("--tts", action="store_true", help="только озвучка")
    a = ap.parse_args()
    if a.tts:
        tts()
        return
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
    CD.BASE = BASE
    tim, kir = CD.launch(movie=movie, port=24990)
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
        state["log"] = LOG + CD.LOG
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1, default=str),
                                                  encoding="utf-8")


if __name__ == "__main__":
    main()
