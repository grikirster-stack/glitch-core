"""Съёмка ролика «Каникулы на Космосклоне» (docs/video_kosmosklon.md): два друга один день
отдыхают на гигантском горнолыжном курорте — мир сервера «Космосклон» (worlds/kosmosklon.json
и стартовое сохранение worlds/save_kosmosklon.sav, тот же мир, что на сервере ребят).

Movie Maker на этом ПК рисует кадры медленнее реального времени, поэтому живой сервер
(он идёт в реальном времени) так не снять: хост-съёмщик поднимает ту же карту у себя,
Кир входит по сети. Режим --survey сверяет карту с живым сервером (снимок клиента-бота,
.work/kosmo/server_world.json) и облетает камерой ключевые места.

    python tools/video/kosmo_director.py --survey                 # сверка и облёт (fast)
    python tools/video/kosmo_director.py --survey --mode movie    # облёт с кадрами
"""
import argparse
import json
from pathlib import Path
import shutil
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coop_director as CD  # noqa: E402
import resort_director as RD  # noqa: E402

ROOT = RD.ROOT
BASE = ROOT / ".work" / "kosmo"
VID = ROOT / "videos" / "kosmosklon"
RAW = VID / "raw"
I = RD.I
T = RD.T
TIM, KIR = "Тим", "Кир"
SLOT = "kosmosklon"
SAVE = ROOT / "worlds" / "save_kosmosklon.sav"
USERDIR = Path("Godot") / "app_userdata" / "ГЛИТЧ-КОРЕ"

# ------------------------------------------------------------------ МЕСТА КУРОРТА
START = (626, 10)          # старт: верхний правый край, площадка ряд 11
RENTAL = (629, 10)
TOP_CHEST = (631, 10)
JUMP_START = (16, 11)      # парк «Четыре трамплина»: старт на левом краю, вниз вправо
JUMP_FINISH = (150, 45)
STAGE_BUTTON = (158, 23)   # воздушная сцена: «Марш снежной орбиты»
ST_A, ST_B = (477, 46), (464, 48)    # нижние станции первого спуска: ряд A и ряд B гондол
TOP_A, TOP_B = (611, 9), (612, 8)    # их верхние станции у старта
FINISH = (25, 165)                   # табло внизу, у лавовых пещер
BRAKE_CELLS = 11                     # тормозной путь (S) на склоне с полной скорости, клеток
TOUR = [
    ("старт", (622, 8), 3.0),
    ("склон-верх", (575, 18), 2.4),
    ("гондолы", (500, 32), 1.6),
    ("середина", (330, 85), 1.4),
    ("низ", (60, 155), 2.0),
    ("трамплины", (70, 26), 1.6),
    ("сцена", (170, 25), 2.6),
    ("маска", (165, 38), 2.2),
    ("лифт-209", (215, 38), 2.0),
]

# ------------------------------------------------------------------ РЕПЛИКИ (влог «один день на курорте»)
LINES = {
    "a01": "Всем привет! Мы на Космосклоне — это самый длинный спуск на всей Мурре! А это Кир. Он тут первый раз.",
    "a02": "Привет! Я ни разу не стоял на лыжах… Но я готов!",
    "a03": "Сначала — прокат. Тут дают санки, лыжи и сноуборд.",
    "a04": "Санки… Не, санки — для малышей. Беру лыжи!",
    "a05": "А я — сноуборд. Он выше всех прыгает.",
    "b01": "Первый спуск! Держи кнопку — и вниз. Только тормозить не забудь!",
    "b02": "Ой-ой-ой! Как быстро! Где тут тормоза?!",
    "b03": "Жми вниз! Вниз!",
    "b04": "Фух… Стою! Я сам остановился!",
    "c01": "Теперь наверх, на гондоле. Садимся вместе!",
    "c02": "Смотри, какой вид! Вся гора под нами… и огромная планета!",
    "c03": "Видишь внизу пещеры с лавой? Туда ведёт самый длинный спуск. Поедем после обеда!",
    "c04": "А как гондолу позвать, если она наверху?",
    "c05": "Нажми E у опоры — и она сама приедет!",
    "d01": "А это парк «Четыре трамплина».",
    "d02": "Четыре трамплина подряд? Ой-ой-ой…",
    "d03": "Смотри, как надо!",
    "d04": "Теперь я! Лечу-у-у!",
    "d05": "Кир, да ты прирождённый лыжник!",
    "e01": "Я так накатался, что съел бы целую гору снега!",
    "e02": "Лучше вишнёвый пирог. Лучший обед лыжника!",
    "e03": "Ням! Сил — снова полно!",
    "f01": "Тим, давай наперегонки до самого низа?",
    "f02": "Давай! Кто последний — тот снеговик! Три, два, один… Поехали!",
    "f03": "Лес! Тоннель! Ого, пещера с лавой!",
    "f04": "Не заезжай в лаву!",
    "f05": "Я первый! Новичкам везёт!",
    "f06": "Ладно-ладно, сегодня снеговик — я.",
    "g01": "Вечер — значит, вечеринка! Воздушная сцена!",
    "g02": "Жму кнопку… Ого, сорок восемь мяу-пианино играют марш!",
    "g03": "И салют! Ура каникулам!",
    "h01": "Это был лучший день каникул!",
    "h02": "Завтра снова на склон! А вы ставьте лайк и подписывайтесь на канал Кирборг — покажем, как прыгнуть ещё дальше!",
}
SPEAKER = {k: (TIM if k in ("a01", "a03", "a05", "b01", "b03", "c01", "c03", "c05", "d01", "d03", "d05", "e02", "f02",
                            "f04", "f06", "g01", "g03", "h02") else KIR) for k in LINES}
CAST = {TIM: CD.CAST[CD.TIM], KIR: CD.CAST[CD.KIRA]}
COLORS = {TIM: "#9070C0", KIR: "#F2D24A"}
# Метки влога (монтаж пишет их в кадр): метка сцены → «время · что».
VLOG = {"старт": "08:00 · ПРИЕХАЛИ!", "спуск": "09:00 · ПЕРВЫЙ СПУСК", "гондола": "10:00 · КАНАТКА",
        "трамплины": "11:00 · ПАРК ТРАМПЛИНОВ", "обед": "13:00 · ОБЕД", "гонка": "15:00 · САМЫЙ ДЛИННЫЙ СПУСК",
        "вечеринка": "19:00 · ВЕЧЕРИНКА", "отбой": "21:00 · ОТБОЙ"}
VO = []
DUR = {}
LOG = []
MARKS = RD.MARKS


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    import subprocess
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(VID / "voice" / f"{key}.mp3")], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def mark(tim, label, ack=None):
    fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
    MARKS.append([label, fr, time.time()])
    print(f"[mark] {label} frame={fr}", flush=True)


def say(tim, key, pause=0.4, block=True):
    """Реплика облачком над говорящим (облачка рисует хост) и пауза на длину голоса."""
    d = DUR[key]
    ack = tim.act([{"setup": {"say": {"who": SPEAKER[key], "text": LINES[key], "t": d + 1.0}}},
                   {"wait": max(0.05, d + pause) if block else 0.05}])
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


def scene(tim, label, time_of_day, tp, cam_kw):
    """Склейка влога: время суток, герои на месте, камера сразу там."""
    acts = [{"setup": {"time": time_of_day, "freeze": True, "teleport": tp}}, {"wait": 0.6}]
    tim.act(acts)
    cam(tim, smooth=0, **cam_kw)
    tim.act([{"wait": 0.5}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, label, ack)
    return ack


def stand(x, ground):
    return [x * 16 + 8, ground * 16 - 11.5]


def launch(movie=None, fps=30, port=24910):
    tim = CD.Cat("tim", TIM, BASE / "tim", "host")
    kir = CD.Cat("kir", KIR, BASE / "kir_local", "client")
    clock = BASE / "clock.txt"
    BASE.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    app = BASE / "app_tim"
    (app / USERDIR).mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SAVE, app / USERDIR / f"save_{SLOT}.sav")
    tim.start([f"--port={port}", "--look=73", "--seed=31337", "--real-files", f"--load={SLOT}", "--rent-time=120"],
              {"APPDATA": str(app)}, movie=movie, fps=fps, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 120 and not (tim.io / "lobby.json").exists():
        time.sleep(0.5)
    for attempt in range(5):
        if kir.proc is not None and kir.proc.poll() is None:
            kir.proc.kill()
            time.sleep(1.0)
        kir.start([f"--port={port}", "--look=67", "--real-files"], {"APPDATA": str(BASE / "app_kir_local")},
                  fps=fps, clock_in=clock if movie else None)
        try:
            kir.wait_ready(300)
            tim.wait_ready(300)
            for _ in range(40):
                time.sleep(0.5)
                if len((tim.status().get("diag") or {}).get("players", [])) >= 2 \
                        and (kir.status().get("game") or {}).get("time", 0) > 0:
                    return tim, kir
                if kir.proc.poll() is not None:
                    break
            raise RuntimeError("Кир не в мире")
        except RuntimeError:
            if attempt == 4:
                raise
            time.sleep(2.0)
    return tim, kir


def world_dump(cat):
    rows = []
    for y0 in range(0, 180, 30):
        ack = cat.act([{"setup": {"probe": [0, y0, 639, min(179, y0 + 29)]}}], timeout=120)
        rows += (ack.get("probe") or {}).get("rows") or []
    ack = cat.act([{"setup": {"mprobe": [0, 0, 639, 179]}}], timeout=120)
    return rows, ack.get("mprobe") or []


def diff_with_server(tim):
    """Что на живом сервере не так, как в стартовом сохранении: тайлы и постройки."""
    srv = json.loads((BASE / "server_world.json").read_text(encoding="utf-8"))
    rows, machines = world_dump(tim)
    tiles = []
    for y, (a, b) in enumerate(zip(rows, srv["tiles"])):
        for x, (ta, tb) in enumerate(zip(a, b)):
            if ta != tb:
                tiles.append([x, y, ta, tb])
    key = lambda m: (tuple(m["cell"]), m["kind"])
    loc = {key(m): m for m in machines}
    rem = {key(m): m for m in srv["machines"] or []}
    only_srv = [m for k, m in rem.items() if k not in loc]
    only_loc = [m for k, m in loc.items() if k not in rem]
    print(f"[сверка] тайлов иначе: {len(tiles)}; построек только на сервере: {len(only_srv)}, "
          f"только в сохранении: {len(only_loc)}", flush=True)
    out = {"tiles": tiles, "only_server": only_srv, "only_local": only_loc}
    (BASE / "diff.json").write_text(json.dumps(out, ensure_ascii=False), encoding="utf-8")
    return out


def survey(tim, kir):
    tim.act([{"setup": {"time": 0.25, "freeze": True, "fog": False, "quiet_card": True, "rested": True}}, {"hud": False}])
    st = tim.status()
    print("[мир]", {k: st.get(k) for k in ("game",)}, "Тим", st.get("player", {}).get("cell"),
          "Кир", kir.status().get("player", {}).get("cell"), flush=True)
    diff_with_server(tim)
    marks = []
    for label, at, zoom in TOUR:
        ack = tim.act([{"setup": {"cam": {"at": [at[0] * 16, at[1] * 16], "zoom": zoom, "smooth": 0}}}, {"wait": 1.0}])
        marks.append([label, ack["start_frame"], at, zoom])
        print(f"[облёт] {label} {at} ×{zoom} кадр {ack['start_frame']}", flush=True)
    (BASE / "survey_marks.json").write_text(json.dumps(marks, ensure_ascii=False), encoding="utf-8")


def inv_of(cat):
    return {int(sl["item"]): int(sl.get("n", sl.get("count", 0))) for sl in cat.status().get("inv", {}).get("slots", [])
            if int(sl.get("item", 0)) > 0}


def rental_gear(cat):
    ms = [m for m in cat.status().get("machines", []) if m.get("kind") == "SkiRental"
          and tuple(m.get("cell", [])) == RENTAL]
    return int(ms[0].get("gear", -1)) if ms else -1


def rent(cat, gear, side=-1):
    """Прокат: ПКМ — пока не выбрано нужное, E — взять за рыбок. Ничей прокат первое E
    занимает (docs/ski.md), поэтому без снаряжения жмём E ещё раз. В рюкзаке —
    прокатная копия (RD.RENT)."""
    cat.act([{"goto": [RENTAL[0] + side, RENTAL[1]], "sprint": False, "max": 8}])
    for _ in range(4):
        if rental_gear(cat) == gear:
            break
        cat.act([{"turn": list(RENTAL)}, {"wait": 0.5}])
    cat.act([{"use": list(RENTAL)}, {"wait": 1.0}])
    if RD.RENT[gear] not in inv_of(cat):
        cat.act([{"use": list(RENTAL)}, {"wait": 1.0}])
    return RD.RENT[gear] in inv_of(cat)


def ski(cat, gear, key, until, maxt=30.0, brake=True, select=True):
    """Спуск: предмет в руку, держать сторону до столбца; потом S — тормоз до остановки."""
    k = {"65": True} if key == "A" else {"68": True}
    acts = [{"select": RD.held(cat, gear)}] if select else []
    acts.append({"hold": {"keys": k}, "until": until, "max": maxt, "trace": True})
    if brake:
        acts.append({"hold": {"keys": {"83": True}}, "until": "stop", "max": 6})
    t0 = time.time()
    ack = cat.act(acts, timeout=900)
    tr = [m.get("trace") for m in ack.get("macro", []) if m.get("trace")]
    p = cat.status().get("player", {})
    out = {"who": cat.nick, "until": until, "cell": p.get("cell"), "hp": p.get("hp"), "wall": round(time.time() - t0, 1),
           "frames": ack.get("end_frame", 0) - ack.get("start_frame", 0),
           "trace_tail": (tr[0][-2:] if tr else None), "fails": [f for m in ack.get("macro", []) for f in m.get("fail", [])]}
    LOG.append(["спуск", out])
    return out


def test(tim, kir):
    """Проверка механики на карте: прокат, спуск до станции, гондола, трамплины, сцена, длинный спуск."""
    res = {}
    tim.act([{"setup": {"time": 0.3, "freeze": True, "fog": False, "quiet_card": True, "rested": True, "peace": True,
                        "teleport": [[TIM, *stand(START[0] - 2, START[1] + 1)], [KIR, *stand(START[0], START[1] + 1)]]}},
             {"hud": False}, {"wait": 1.0}])
    tim.act([{"setup": {"fish": 30, "skills": {"hp": 3}}}])
    kir.act([{"setup": {"fish": 30, "skills": {"hp": 1}}}])
    res["инвентарь"] = {"Тим": inv_of(tim), "Кир": inv_of(kir)}
    res["прокат"] = {"Кир лыжи": rent(kir, I["SKIS"], -1), "Тим доска": rent(tim, I["SNOWBOARD"], 1)}
    print("[прокат]", res["прокат"], res["инвентарь"], flush=True)
    res["спуск Кира до 566"] = ski(kir, I["SKIS"], "A", "x<567", 25)
    res["спуск Тима до 563"] = ski(tim, I["SNOWBOARD"], "A", "x<564", 25)
    print("[спуск]", res["спуск Кира до 566"], res["спуск Тима до 563"], flush=True)
    t0 = time.time()
    ab = RD.both(lambda: kir.act([{"board": [565, 16], "max": 60}], timeout=300),
                 lambda: tim.act([{"board": [562, 12], "max": 60}], timeout=300))
    res["посадка"] = [[f for m in a.get("macro", []) for f in m.get("fail", [])] for a in ab] + [round(time.time() - t0, 1)]
    t0 = time.time()
    ar = RD.both(lambda: kir.act([{"ride": [611, 9], "max": 60}], timeout=300),
                 lambda: tim.act([{"ride": [612, 8], "max": 60}], timeout=300))
    res["подъём"] = [[f for m in a.get("macro", []) for f in m.get("fail", [])] for a in ar] + [round(time.time() - t0, 1),
                     kir.status().get("player", {}).get("cell"), tim.status().get("player", {}).get("cell")]
    print("[гондолы]", res["посадка"], res["подъём"], flush=True)
    # Парк трамплинов: старт на левом краю, вниз вправо.
    tim.act([{"setup": {"teleport": [[TIM, *stand(JUMP_START[0] + 2, JUMP_START[1] + 1)],
                                     [KIR, *stand(JUMP_START[0], JUMP_START[1] + 1)]]}}, {"wait": 1.0}])
    res["трамплины Тим"] = ski(tim, I["SNOWBOARD"], "D", "x>146", 40)
    res["трамплины Кир"] = ski(kir, I["SKIS"], "D", "x>146", 40)
    print("[трамплины]", res["трамплины Тим"], res["трамплины Кир"], flush=True)
    # Сцена: кнопка у синего огонька.
    tim.act([{"setup": {"teleport": [[TIM, *stand(STAGE_BUTTON[0] + 1, 24)]]}}, {"wait": 1.0},
             {"use": list(STAGE_BUTTON), "key": 69}, {"wait": 3.0}])
    res["сцена"] = {"кнопка": (tim.status().get("panel", {}).get("levers") or {}).get(f"{STAGE_BUTTON[0]},{STAGE_BUTTON[1]}"),
                    "Тим": tim.status().get("player", {}).get("cell")}
    print("[сцена]", res["сцена"], flush=True)
    # Длинный спуск: со старта до лавовых пещер.
    tim.act([{"setup": {"teleport": [[TIM, *stand(START[0] - 4, START[1] + 1)]]}}, {"wait": 1.0}])
    res["длинный спуск"] = ski(tim, I["SNOWBOARD"], "A", "x<40", 150)
    print("[длинный спуск]", res["длинный спуск"], flush=True)
    (BASE / "test.json").write_text(json.dumps(res, ensure_ascii=False, indent=1, default=str), encoding="utf-8")

# ------------------------------------------------------------------ РОЛИК
def prepare(tim, kir):
    # Неуязвимость на съёмке: три трамплина длинного спуска сажают на ровную ступень (−42…−48 здоровья
    # каждый, см. docs/video_kosmosklon.md) — в ролике про отдых котики не ушибаются.
    tim.act([{"setup": {"time": 0.06, "freeze": True, "fog": False, "quiet_card": True, "rested": True, "peace": True,
                        "say_colors": COLORS, "invuln": 1.0e6}}, {"hud": False}])
    # Карта — как сейчас на сервере ребят (снимок бота): клетки, что там поменялись.
    diff = diff_with_server(tim)
    fluid = (T["LAVA"], T["WATER"])
    sets = [[x, y, tb] for x, y, ta, tb in diff["tiles"] if ta not in fluid and tb not in fluid]
    tim.act([{"setup": {"set": sets}}])
    LOG.append(["с сервера", len(sets)])
    # Рюкзаки — только нужное (иначе пирог не попадает в хотбар): лыжи и доску дадут в прокате.
    tim.act([{"setup": {"clear_inv": True}}, {"wait": 0.3},
             {"setup": {"give": [[TIM, I["PIE"], 2], [TIM, I["FIREWORK"], 6], [KIR, I["PIE"], 2],
                                 [KIR, I["ELYTRA"], 1], [KIR, I["FIREWORK"], 8]]}}, {"wait": 0.5}])
    tim.act([{"setup": {"fish": 30, "skills": {"hp": 3}}}])
    kir.act([{"setup": {"fish": 30, "skills": {"hp": 3}}}])
    # Гондолы обеих линий — к нижним станциям первого спуска (едут, пока снимаем прокат).
    tim.act([{"setup": {"cabin_call": [list(ST_A), list(ST_B)]}}])


def episode(tim, kir):
    prepare(tim, kir)
    # 08:00 Приехали! Прокат.
    scene(tim, "старт", 0.07, [[TIM, *stand(RENTAL[0] + 3, 11)], [KIR, *stand(RENTAL[0] - 3, 11)]],
          {"at": (625.5, 8.6), "zoom": 3.2})
    ND_para(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
    say(tim, "a01", pause=0.3)
    say(tim, "a02", pause=0.3)
    say(tim, "a03", pause=0.2)
    kir.act([{"goto": [RENTAL[0] - 1, 10], "sprint": False, "max": 6}])
    for _ in range(4):
        if rental_gear(kir) == I["SLED"]:
            break
        kir.act([{"turn": list(RENTAL)}, {"wait": 0.4}])
    say(tim, "a04", pause=0.0, block=False)
    kir.act([{"wait": max(0.5, DUR["a04"] * 0.55)}])
    for _ in range(4):
        if rental_gear(kir) == I["SKIS"]:
            break
        kir.act([{"turn": list(RENTAL)}, {"wait": 0.4}])
    kir.act([{"use": list(RENTAL)}, {"wait": 0.8}])
    tim.act([{"wait": max(0.2, DUR["a04"] * 0.45 - 0.6)}])
    LOG.append(["прокат Кир", I["SKIS"] in inv_of(kir)])
    say(tim, "a05", pause=0.0, block=False)
    LOG.append(["прокат Тим", rent(tim, I["SNOWBOARD"], 1)])
    tim.act([{"wait": max(0.3, DUR["a05"] - 2.0)}])
    # 09:00 Первый спуск: Тим — до своей станции (ряд B), Кир — до своей (ряд A).
    cam(tim, follow=TIM, zoom=2.4, smooth=5)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "спуск", ack)
    say(tim, "b01", pause=0.2)
    ski(tim, I["SNOWBOARD"], "A", f"x<{ST_A[0] + BRAKE_CELLS - 2}", 25)
    tim.act([{"face": 1}])
    cam(tim, follow=KIR, zoom=2.4, smooth=0)
    tim.act([{"wait": 0.3}])
    box = {}
    th = RD_thread(lambda: box.setdefault("kir", ski(kir, I["SKIS"], "A", f"x<{ST_A[0] + BRAKE_CELLS}", 25)))
    say(tim, "b02", pause=0.0, block=False)
    tim.act([{"wait": max(1.0, DUR["b02"] + 0.2)}])
    say(tim, "b03", pause=0.0, block=False)
    th.join()
    cam(tim, follow=KIR, zoom=2.6, smooth=3)
    say(tim, "b04", pause=0.3)
    # 10:00 Канатка: каждый в свою гондолу, обе едут вверх рядом.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "гондола", ack)
    say(tim, "c01", pause=0.1)
    # Обоим — в одну гондолу ряда A (станции ряда B стоят на опорах выше склона).
    res = [kir.act([{"board": list(ST_A), "max": 60}], timeout=300),
           tim.act([{"wait": 0.3}, {"board": list(ST_A), "max": 60}], timeout=300)]
    LOG.append(["посадка", [[f for m in a.get("macro", []) for f in m.get("fail", [])] for a in res]])
    cam(tim, follow=KIR, zoom=1.9, smooth=4)
    box = {}
    th = RD_thread(lambda: box.setdefault("kir", kir.act([{"ride": list(TOP_A), "max": 90}], timeout=300)))
    tim.act([{"wait": 2.5}])
    say(tim, "c02", pause=1.0)
    say(tim, "c03", pause=1.0)
    say(tim, "c04", pause=0.2)
    say(tim, "c05", pause=0.5)
    up = tim.act([{"ride": list(TOP_A), "max": 90}], timeout=300)
    th.join()
    LOG.append(["подъём", [f for m in up.get("macro", []) for f in m.get("fail", [])],
                [f for m in (box.get("kir") or {}).get("macro", []) for f in m.get("fail", [])],
                tim.status().get("player", {}).get("cell"), kir.status().get("player", {}).get("cell")])
    # 11:00 Парк «Четыре трамплина»: сначала Тим, потом Кир.
    scene(tim, "трамплины", 0.18, [[TIM, *stand(JUMP_START[0] + 3, 12)], [KIR, *stand(JUMP_START[0], 12)]],
          {"at": (22.0, 9.0), "zoom": 2.8})
    ND_para(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
    say(tim, "d01", pause=0.2)
    say(tim, "d02", pause=0.2)
    say(tim, "d03", pause=0.0, block=False)
    cam(tim, follow=TIM, zoom=1.9, smooth=6)
    LOG.append(["трамплины Тим", ski(tim, I["SNOWBOARD"], "D", f"x>{JUMP_FINISH[0] - 6}", 40)])
    cam(tim, follow=KIR, zoom=1.9, smooth=0)
    tim.act([{"wait": 0.3}])
    th = RD_thread(lambda: LOG.append(["трамплины Кир", ski(kir, I["SKIS"], "D", f"x>{JUMP_FINISH[0] - 9}", 40)]))
    say(tim, "d04", pause=0.0, block=False)
    th.join()
    cam(tim, at=(150.0, 42.5), zoom=2.6, smooth=3)
    say(tim, "d05", pause=0.4)
    # 13:00 Обед у маски: вишнёвый пирог (усталость — чтобы котики ели).
    scene(tim, "обед", 0.30, [[TIM, *stand(157, 46)], [KIR, *stand(160, 46)]], {"at": (163.0, 40.0), "zoom": 2.6})
    ND_para(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
    # Накатались: усталость (в мирном режиме её нет — «sleepy» включает), иначе сытые котики пирог не едят.
    tim.act([{"setup": {"sleepy": [TIM, KIR]}}])
    say(tim, "e01", pause=0.2)
    say(tim, "e02", pause=0.0, block=False)
    eat = lambda cat, x: cat.act([{"select": I["PIE"]}, {"mouse": {"x": x * 16 + 8, "y": 44 * 16}, "buttons": {"2": True}, "dur": 0.2},
                                  {"wait": 0.4}])
    tim.act([{"wait": max(0.5, DUR["e02"] - 1.0)}])
    ND_para(lambda: eat(tim, 157), lambda: eat(kir, 160))
    say(tim, "e03", pause=0.4)
    tim.act([{"setup": {"sleepy": [], "rested": True}}])
    LOG.append(["пирог", {"Тим": inv_of(tim).get(I["PIE"], 0), "Кир": inv_of(kir).get(I["PIE"], 0)}])
    # 15:00 Гонка до самого низа.
    scene(tim, "гонка", 0.42, [[TIM, *stand(START[0] - 2, 11)], [KIR, *stand(START[0] - 4, 11)]],
          {"at": (620.0, 8.6), "zoom": 2.8})
    ND_para(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": -1}]))
    say(tim, "f01", pause=0.2)
    say(tim, "f02", pause=0.0)
    cam(tim, follow=KIR, zoom=1.7, smooth=6)
    th = RD_thread(lambda: LOG.append(["гонка Кир", ski(kir, I["SKIS"], "A", f"x<{FINISH[0] + 6 + BRAKE_CELLS}", 150)]))
    ski(tim, I["SNOWBOARD"], "A", "x<300", 60, brake=False)
    say(tim, "f03", pause=0.0, block=False)
    ski(tim, I["SNOWBOARD"], "A", "x<120", 60, brake=False, select=False)
    say(tim, "f04", pause=0.0, block=False)
    ski(tim, I["SNOWBOARD"], "A", f"x<{FINISH[0] + 9 + BRAKE_CELLS}", 60, select=False)
    th.join()
    cam(tim, at=(FINISH[0] + 6.0, 162.5), zoom=2.6, smooth=3)
    ND_para(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
    say(tim, "f05", pause=0.3)
    say(tim, "f06", pause=0.4)
    # 19:00 Вечеринка на воздушной сцене: марш мяу-пианино и салют.
    scene(tim, "вечеринка", 0.63, [[TIM, *stand(156, 24)], [KIR, *stand(160, 24)]], {"at": (168.0, 14.5), "zoom": 1.8})
    ND_para(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
    say(tim, "g01", pause=0.2)
    kir.act([{"goto": [STAGE_BUTTON[0] + 1, 23], "sprint": False, "max": 6}, {"face": -1},
             {"use": list(STAGE_BUTTON), "key": 69}, {"wait": 0.3}])
    say(tim, "g02", pause=0.5)
    fly = {}
    th = RD_thread(lambda: fly.setdefault("ack", kir.act([{"rocket": 1, "until_row": 9, "max": 5, "gap": 0.5},
                                                          {"hold": {"keys": {"65": True, "83": True}}, "until": "ground",
                                                           "max": 10}], timeout=300)))
    for _ in range(3):
        tim.act([{"select": I["FIREWORK"]}, {"mouse": {"x": 156 * 16, "y": 14 * 16}, "buttons": {"2": True}, "dur": 0.15},
                 {"wait": 1.3}])
    say(tim, "g03", pause=0.5)
    th.join()
    LOG.append(["полёт Кира", (fly.get("ack") or {}).get("macro"), kir.status().get("player", {}).get("cell")])
    tim.act([{"wait": 2.0}])
    # 21:00 Отбой у маски.
    scene(tim, "отбой", 0.78, [[TIM, *stand(162, 46)], [KIR, *stand(166, 46)]], {"at": (168.0, 39.5), "zoom": 2.5})
    ND_para(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
    say(tim, "h01", pause=0.3)
    say(tim, "h02", pause=1.5)
    mark(tim, "конец")


def ND_para(*fns):
    return CD.para(*fns)


def RD_thread(fn):
    import threading
    th = threading.Thread(target=fn)
    th.start()
    return th



def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--survey", action="store_true")
    ap.add_argument("--test", action="store_true")
    ap.add_argument("--quick", action="store_true", help="реплики по 0,3 с — проверить действия")
    ap.add_argument("--take", default="k1")
    a = ap.parse_args()
    RAW.mkdir(parents=True, exist_ok=True)
    movie = RAW / (("survey" if a.survey else a.take) + ".avi") if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    for k in LINES:
        DUR[k] = 0.3 if (a.quick or a.survey or a.test) else vdur(k)
    MARKS.clear()
    VO.clear()
    tim, kir = launch(movie=movie)
    state = {"take": a.take}
    try:
        if a.survey:
            survey(tim, kir)
        elif a.test:
            test(tim, kir)
        else:
            episode(tim, kir)
            state["ok"] = True
    finally:
        for c in (kir, tim):
            c.quit()
        if not (a.survey or a.test):
            state.update({"marks": list(MARKS), "vo": list(VO), "dur": DUR, "log": LOG})
            (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1, default=str),
                                                      encoding="utf-8")


if __name__ == "__main__":
    main()
