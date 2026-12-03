"""Съёмка летсплея «Первый раз в Мур-Глитч — вдвоём по сети» (серия 1).

Тим (хост, пишет видео) и Кир (клиент) — играют настоящую свободную игру с нуля, как
будто впервые: читают задание на карточке, договариваются, кто что делает, рубят
яблоню, крафтят доску склада и сундук в рюкзаке, находят Мурград, узнают список груза
для котолёта, делят работу (Кир наверху — брёвна, яблоки, цветы; Тим в шахте — камень,
уголь, медь), носят груз на склад, отбиваются от фантомов в первую ночь и встречают утро.

Всё — обычным вводом через харнесс (tools/llm_play.gd): клавиши, мышь, клики по
панелям. Подготовка только та, что не видна зрителю: время дня стоит, пока говорят,
без усталости. Реплики — облачка (tools/video/film_fx.gd) и голоса
videos/lets-play/voice/*.mp3; кадр начала каждой — в метках для монтажа.

    python tools/video/coop_director.py --mode fast             # проверка без записи
    python tools/video/coop_director.py --mode movie --take p1  # videos/lets-play/raw/p1.avi
    python tools/video/coop_edit.py p1                          # монтаж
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
BASE = ROOT / ".work" / "coop"
VID = ROOT / "videos" / "lets-play"
RAW = VID / "raw"
I = RD.I
TIM, KIRA = "Тим", "Кир"      # Кир — мальчик: ник над котиком, облачка и реплики

# ------------------------------------------------------------------ МИР (сид 31337, луг)
SEED = 31337
CAMP_CHEST = (310, 43)
APPLE_CAMP = (291, 48)       # яблоня у лагеря — первые брёвна
APPLE_VILLAGE = (356, 42)    # яблоня у Мурграда
BUSHES = [(359, 42), (370, 42), (400, 42)]
GRANNY_X = 380               # Бабушка Мурлыка
SHAFT_X = (302, 303)         # шахта Тима: слева от лагеря, к меди (303, 60)
SHAFT_BOTTOM = 61
BOARD = (320, 43)            # доска склада и сундук на полу лагеря (свободные клетки между
CHEST = (321, 43)            # фонарями и терминалами; E выбирает ближайшее — подходим сбоку)
CARGO = [I["LOG"], I["STONE"], I["COAL"], I["COPPER_ORE"], I["IRON_ORE"], I["APPLE"], I["FLOWER"]]

# ------------------------------------------------------------------ РЕПЛИКИ
LINES = {
    "a01": "Кир, ты зашёл? Я уже в лагере!",
    "a02": "Зашёл! Ой, мы котики! Смотри, у меня шарфик!",
    "a03": "Сверху задание: «Собери брёвна для склада». Четыре из шести.",
    "a04": "Брёвна — это деревья! Вон яблоня слева.",
    "a05": "Я срублю. Держу кнопку мыши на дереве…",
    "a06": "А я сбегаю направо, посмотрю, что там!",
    "a07": "Есть! Брёвна, яблоки и даже семечки!",
    "a08": "Новое задание: «Сделай доску склада». Открываю рюкзак…",
    "a09": "Вот рецепт: шесть брёвен и два медных слитка. Жму!",
    "a10": "И сундук сделаю — будет склад.",
    "b01": "Тим! Тут деревня! Домики, фонарики, и котики живут!",
    "b02": "Серьёзно? Как она называется?",
    "b03": "Мурград! А вот бабушка-кошка. Сейчас поговорю.",
    "b04": "Бабушка дала задание! Если поможем — будет награда.",
    "c01": "Ставлю доску склада… и сундук рядом.",
    "c02": "Открываю доску… Ого! Это груз для котолёта!",
    "c03": "Тридцать брёвен, восемьдесят камней, уголь, медь, железо, яблоки и цветы — и полетим на снежную планету!",
    "c04": "На котолёте?! Хочу! Давай делиться: я собираю наверху — брёвна, яблоки и цветы.",
    "c05": "А я копаю вниз: камень, уголь и медь. Кто больше принесёт!",
    "c06": "Договорились! Погнали!",
    "d01": "Копаю шахту… камень, камень… о, уголь!",
    "d02": "Трясу яблоню — яблоки сыплются!",
    "d03": "А с куста можно сорвать цветы!",
    "d04": "Нашёл медь! Оранжевые камушки!",
    "d05": "Теперь наверх — строю столбик из камней.",
    "e01": "Кладу всё в сундук. Шифт и клик — и вся стопка улетает!",
    "e02": "И я свои принёс! Смотри на доску!",
    "e03": "Полоски растут! Камня уже много.",
    "f01": "Ой, темнеет… Тим, что это гудит?",
    "f02": "Это ночь! Ночью приходят фантомы. Держимся вместе, у лагеря!",
    "f03": "Вон он! Летит на нас!",
    "f04": "Бей его! Лапой, лапой!",
    "f05": "Ай! Он меня задел!",
    "f06": "Готов! Больше никого?",
    "g01": "Ура, светает! Мы продержались!",
    "g02": "Первая ночь позади. А груза ещё много…",
    "g03": "Завтра соберём всё — и полетим на котолёте на снежную планету!",
    "g04": "Подписывайтесь, чтобы не пропустить, как мы полетим!",
}
SPEAKER = {
    "a01": TIM, "a02": KIRA, "a03": TIM, "a04": KIRA, "a05": TIM, "a06": KIRA, "a07": TIM, "a08": TIM,
    "a09": TIM, "a10": TIM, "b01": KIRA, "b02": TIM, "b03": KIRA, "b04": KIRA, "c01": TIM, "c02": TIM,
    "c03": TIM, "c04": KIRA, "c05": TIM, "c06": KIRA, "d01": TIM, "d02": KIRA, "d03": KIRA, "d04": TIM,
    "d05": TIM, "e01": TIM, "e02": KIRA, "e03": TIM, "f01": KIRA, "f02": TIM, "f03": KIRA, "f04": TIM,
    "f05": KIRA, "f06": TIM, "g01": KIRA, "g02": TIM, "g03": KIRA, "g04": TIM,
}
CAST = {TIM: {"voice": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
        KIRA: {"voice": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0}}   # Кир — мальчик
COLORS = {TIM: "#9070C0", KIRA: "#F2D24A"}
VO = []
DUR = {}
LOG = []     # что вышло в игре (для монтажа и разбора дубля)


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(VID / "voice" / f"{key}.mp3")], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


class Cat(RD.Cat):
    """Действие без макроса (setup, ui_key, click) — 0,1 с, а не 0,5 с по умолчанию."""

    def act(self, actions, timeout=900, **extra):
        for a in actions:
            if "dur" not in a and not any(k in a for k in RD_MACROS):
                a["dur"] = 0.1
        return super().act(actions, timeout=timeout, **extra)


RD_MACROS = ("wait", "goto", "dig", "place", "use", "turn", "select", "hold", "tower", "fight", "face", "rocket",
             "glide", "shape")


def mark(tim, label, ack=None):
    fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
    RD.MARKS.append([label, fr, time.time()])
    print(f"[mark] {label} frame={fr}", flush=True)


def say(tim, key, pause=0.5, mid=(), block=True):
    """Реплика: облачко над говорящим и пауза на длину голоса (время игры).

    block=False — только облачко: сцена (например, бой) идёт дальше, пока звучит голос."""
    d = DUR[key]
    acts = [{"setup": {"say": {"who": SPEAKER[key], "text": LINES[key], "t": d + 1.0}}}]
    if not block:
        ack = tim.act(acts + [{"wait": 0.05}])
        VO.append([key, ack["start_frame"]])
        print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с (в фоне)", flush=True)
        return ack
    at = 0.0
    for t, s in sorted(mid, key=lambda m: m[0]):
        if t > at:
            acts.append({"wait": t - at})
            at = t
        acts.append({"setup": s})
    acts.append({"wait": max(0.05, d + pause - at)})
    ack = tim.act(acts)
    VO.append([key, ack["start_frame"]])
    print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с", flush=True)
    return ack


def para(*fns):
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


def later(sec, fn):
    """Сделать fn через sec секунд стенного времени (в своём потоке)."""
    def run():
        time.sleep(sec)
        fn()
    th = threading.Thread(target=run, daemon=True)
    th.start()
    return th


# ------------------------------------------------------------------ ДЕЙСТВИЯ ИГРОКА
def inv_count(cat, item):
    return sum(s["n"] for s in cat.status().get("inv", {}).get("slots", []) if s["item"] == item)


def plant_at(cat, cell):
    for p in (cat.status().get("diag") or {}).get("tiles", {}).get("plants", []):
        if p["cell"] == list(cell):
            return p
    return None


def chop(cat, cell, side=1, hold=7.0):
    """Срубить дерево: подойти к стволу и держать ЛКМ внутри его рамки."""
    cat.act([{"goto": [cell[0] + 3 * side, cell[1] - 1], "max": 14}, {"face": -side}])
    p = plant_at(cat, cell)
    if p is None:
        LOG.append(["chop: дерева нет", cell])
        return False
    rx, ry, rw, rh = p["rect"]
    cat.act([{"mouse": {"x": rx + rw / 2, "y": ry + rh * 0.75}, "buttons": {"1": True}, "dur": hold}, {"dur": 0.3}])
    ok = plant_at(cat, cell) is None or not plant_at(cat, cell).get("choppable", True)
    LOG.append(["chop", cell, ok])
    return ok


def shake(cat, cell, side=1, n=1):
    """E у дерева или куста: потрясти яблоню, сорвать цветы."""
    cat.act([{"goto": [cell[0] + 2 * side, cell[1] - 1], "max": 14}, {"face": -side}])
    a = cat.act([{"use": [cell[0], cell[1] - 1], "key": 69, "n": n}, {"wait": 1.2}])
    return a


def ui_open(cat):
    cat.act([{"ui_key": 73}, {"wait": 0.4}])


ESC = 4194305


def ui_close(cat):
    """Закрыть окна (рюкзак, сундук, склад, телескоп) — ESC, как игрок."""
    for _ in range(3):
        p = cat.status().get("panel", {})
        if not (p.get("open") or p.get("storage") or p.get("telescope")):
            return
        cat.act([{"ui_key": ESC}, {"wait": 0.3}])


def open_board(cat):
    """Подойти к доске склада слева и открыть её (E)."""
    cat.act([{"goto": [BOARD[0] - 1, BOARD[1] - 1], "max": 14}, {"face": 1}, {"use": list(BOARD), "key": 69},
             {"wait": 0.6}])
    return cat.status().get("panel", {}).get("storage")


def craft(cat, name, times=1):
    """Клик по рецепту в рюкзаке (рюкзак уже открыт)."""
    st = cat.status().get("panel", {})
    for r in st.get("recipes", []):
        if r["name"] == name:
            for _ in range(times):
                cat.act([{"click": r["click"]}, {"wait": 0.5}])
            LOG.append(["craft", name, r["status"]])
            return r["status"] == "ok"
    LOG.append(["craft: нет рецепта", name])
    return False


def deposit(cat, chest, items):
    """Открыть сундук (E) и Shift+клик по стопкам груза — в сундук."""
    cat.act([{"goto": [chest[0] + 1, chest[1] - 1], "max": 14}, {"face": -1}, {"use": list(chest), "key": 69},
             {"wait": 0.6}])
    moved = 0
    for _ in range(12):
        p = cat.status().get("panel", {})
        if not p.get("chest_open"):
            break
        todo = [s for s in p.get("inv", []) if s["item"] in items]
        if not todo:
            break
        cat.act([{"click": todo[0]["click"], "shift": True}, {"wait": 0.35}])
        moved += 1
    cat.act([{"wait": 0.8}])
    ui_close(cat)
    LOG.append(["deposit", cat.nick, moved])
    return moved


def shaft_cells():
    """Шахта в две клетки под Тимом (он стоит на x=303 и падает, пока копает), внизу —
    штрек вправо к углю и кристаллу."""
    cells = []
    for y in range(44, SHAFT_BOTTOM + 1):
        for x in (SHAFT_X[1], SHAFT_X[0]):
            cells.append([x, y])
    return cells


TUNNEL = [[x, y] for x in range(304, 309) for y in (SHAFT_BOTTOM, SHAFT_BOTTOM - 1)]


# ------------------------------------------------------------------ СЕРИЯ
def episode(tim, kira):
    # Без тумана войны (иначе в кадре чёрный круг), без случайных врагов — ночь ведёт режиссёр.
    tim.act([{"setup": {"time": 0.20, "freeze": True, "rested": True, "say_colors": COLORS, "fog": False,
                        "peace": True, "cam": {"zoom": 2.3}}}])
    tim.act([{"wait": 2.0}])
    # 1. Знакомство и первое задание.
    ack = tim.act([{"wait": 0.1}])
    mark(tim, "старт", ack)
    say(tim, "a01")
    say(tim, "a02")
    say(tim, "a03", pause=0.3)
    say(tim, "a04")
    say(tim, "a05", pause=0.2)
    say(tim, "a06", pause=0.2)
    # 2. Тим рубит яблоню, Кир убегает направо.
    mark(tim, "рубка")
    para(lambda: chop(tim, APPLE_CAMP, side=1),
         lambda: kira.act([{"goto": [GRANNY_X - 6, 41], "max": 30}]))
    tim.act([{"wait": 0.6}])
    LOG.append(["брёвна Тима", inv_count(tim, I["LOG"]), "карточка", tim.status().get("card")])
    say(tim, "a07")
    # 3. Рюкзак: доска склада и сундук.
    say(tim, "a08", pause=0.2)
    ack = tim.act([{"ui_key": 73}, {"wait": 0.8}])
    mark(tim, "рюкзак", ack)
    say(tim, "a09", pause=0.1)
    craft(tim, "Доска склада")
    say(tim, "a10", pause=0.1)
    craft(tim, "Сундук")
    tim.act([{"wait": 1.0}])
    ui_close(tim)
    # 4. Кир находит Мурград (камера Кира).
    ack = tim.act([{"hud": False}, {"setup": {"cam": {"follow": KIRA, "zoom": 2.3, "smooth": 50}}}, {"wait": 0.3}])
    mark(tim, "кир-деревня", ack)
    say(tim, "b01")
    tim.act([{"setup": {"cam": {"follow": KIRA, "smooth": 6}}}])
    say(tim, "b02", pause=0.3)
    para(lambda: say(tim, "b03", pause=0.2),
         lambda: (time.sleep(0.4), kira.act([{"goto": [GRANNY_X - 2, 41], "max": 8}, {"face": 1}])))
    kira.act([{"use": [GRANNY_X, 41], "key": 69}, {"wait": 0.5}])
    tim.act([{"wait": 2.5}])
    say(tim, "b04")
    # 5. Тим ставит склад у лагеря.
    ack = tim.act([{"hud": True}, {"setup": {"cam": {"follow": "", "zoom": 2.3}}}, {"wait": 0.2}])
    mark(tim, "склад", ack)
    tim.act([{"goto": [BOARD[0] - 3, BOARD[1] - 1], "max": 20}, {"face": 1}])
    say(tim, "c01", pause=0.1)
    pl = tim.act([{"place": [list(BOARD)], "item": I["STORAGE"], "walk": False},
                  {"place": [list(CHEST)], "item": I["CHEST"], "walk": False}, {"wait": 0.5}])
    LOG.append(["поставил", [m.get("fail") for m in pl.get("macro", [])]])
    LOG.append(["склад", tim.status().get("voyage", {}).get("board"), tim.status().get("card")])
    ack = tim.act([{"wait": 0.1}])
    mark(tim, "доска", ack)
    LOG.append(["доска открыта", open_board(tim)])
    say(tim, "c02", pause=0.2)
    say(tim, "c03", pause=0.3)
    ui_close(tim)
    say(tim, "c04")
    say(tim, "c05")
    say(tim, "c06", pause=0.3)
    # 6. Добыча — монтаж (в монтаже ускорено; реплики d01–d05 кладёт монтаж). Время идёт.
    ack = tim.act([{"setup": {"freeze": False}}])
    mark(tim, "добыча", ack)
    res = {}
    kth = threading.Thread(target=lambda: res.setdefault("kira", kira_gather(kira)))
    kth.start()
    tim.act([{"goto": [SHAFT_X[1], 42], "max": 12}])
    cells = shaft_cells()
    third = len(cells) // 3
    for k, part in enumerate((cells[:third], cells[third:2 * third], cells[2 * third:] + TUNNEL)):
        a = tim.act([{"dig": part, "per": 4, "walk": k == 2}], timeout=900)
        res[f"dig{k}"] = [m.get("ok") for m in a.get("macro", [])]
        if k < 2:
            # Камера Киры: что он собирает наверху.
            ack = tim.act([{"hud": False}, {"setup": {"cam": {"follow": KIRA, "smooth": 50}}}, {"wait": 6.0}])
            mark(tim, f"кир-сбор{k}", ack)
            ack = tim.act([{"hud": True}, {"setup": {"cam": {"follow": ""}}}])
            mark(tim, f"тим-шахта{k + 1}", ack)
    LOG.append(["медь у Тима", inv_count(tim, I["COPPER_ORE"]), "камень", inv_count(tim, I["STONE"])])
    tim.act([{"goto": [SHAFT_X[1], SHAFT_BOTTOM - 1], "max": 8}])
    ack = tim.act([{"tower": SHAFT_BOTTOM - 43, "item": I["STONE"]}], timeout=600)
    mark(tim, "наверх", ack)
    kth.join(300)
    LOG.append(["шахта", res])
    # 7. Груз на склад.
    ack = tim.act([{"wait": 0.1}])
    mark(tim, "груз", ack)
    kira.act([{"goto": [CHEST[0] + 4, 42], "max": 40}])
    say(tim, "e01", pause=0.1)
    deposit(tim, CHEST, CARGO)
    deposit(kira, CHEST, CARGO)
    say(tim, "e02")
    open_board(tim)
    say(tim, "e03", pause=0.3)
    LOG.append(["груз", tim.status().get("voyage", {}).get("cargo")])
    ui_close(tim)
    # 8. Вечер и ночь (реплики боя f03–f06 кладёт монтаж).
    ack = tim.act([{"setup": {"time": 0.62, "freeze": False}}, {"wait": 2.0}])
    mark(tim, "вечер", ack)
    say(tim, "f01")
    say(tim, "f02")
    # Из света лагеря эхо уходит — котики выходят в темноту справа от лагеря.
    para(lambda: tim.act([{"goto": [340, 42], "max": 14}, {"face": 1}]),
         lambda: kira.act([{"goto": [336, 42], "max": 16}, {"face": 1}]))
    ack = tim.act([{"setup": {"time": 0.72}}, {"wait": 1.5}])
    mark(tim, "ночь", ack)
    # Первая ночь тихая: сначала одно эхо, потом ещё два. Бой начинается сразу, а «Вон он!»
    # звучит уже в бою: эхо долетает за пару секунд, и стоящий столбом котик терял 2/3 здоровья.
    tim.act([{"setup": {"phantom": [{"kind": "echo", "at": [366 * 16, 39 * 16]}]}}, {"wait": 0.6}])
    say(tim, "f03", block=False)
    fights = []
    for wave, spawn in enumerate((None, [{"kind": "echo", "at": [368 * 16, 38 * 16]},
                                          {"kind": "echo", "at": [362 * 16, 36 * 16]}])):
        if spawn:
            tim.act([{"setup": {"phantom": spawn}}, {"wait": 0.6}])
        ack = tim.act([{"wait": 0.05}])
        mark(tim, f"бой{wave + 1}", ack)
        res = para(lambda: tim.act([{"fight": "phantom", "max": 20, "advance": True}], timeout=600),
                   lambda: kira.act([{"fight": "phantom", "max": 20, "advance": True}], timeout=600))
        fights.append([r.get("macro") for r in res])
    LOG.append(["бой", fights, "hp", [c.status().get("player", {}).get("hp") for c in (tim, kira)]])
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "ночь-конец", ack)
    say(tim, "f06", pause=0.4)
    para(lambda: tim.act([{"goto": [341, 42], "max": 6}, {"face": -1}]),
         lambda: kira.act([{"goto": [335, 42], "max": 6}, {"face": 1}]))
    # 9. Утро.
    ack = tim.act([{"setup": {"time": 0.05, "freeze": True}}, {"wait": 1.5}])
    mark(tim, "утро", ack)
    say(tim, "g01")
    say(tim, "g02")
    say(tim, "g03")
    say(tim, "g04", pause=1.5)
    mark(tim, "конец")


def kira_gather(kira):
    """Кир наверху: трясёт яблоню у Мурграда, рвёт цветы с кустов, рубит яблоню."""
    out = []
    out.append(shake(kira, APPLE_VILLAGE, side=-1, n=2).get("macro"))
    for b in BUSHES:
        out.append(shake(kira, b, side=-1, n=2).get("macro"))
    out.append(chop(kira, APPLE_VILLAGE, side=-1))
    out.append({"яблоки": inv_count(kira, I["APPLE"]), "цветы": inv_count(kira, I["FLOWER"]),
                "брёвна": inv_count(kira, I["LOG"])})
    return out


def launch(movie=None, fps=30, port=24870):
    tim = Cat("tim", TIM, BASE / "tim", "host")
    kira = Cat("kira", KIRA, BASE / "kira", "client")
    clock = BASE / "clock.txt"
    BASE.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    tim.start([f"--port={port}", "--look=73", f"--seed={SEED}", "--biome=meadow", "--real-files"],
              {"APPDATA": str(BASE / "app_tim")}, movie=movie, fps=fps, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 120 and not (tim.io / "lobby.json").exists():
        time.sleep(0.5)
    for attempt in range(5):
        if kira.proc is not None and kira.proc.poll() is None:
            kira.proc.kill()   # прошлая попытка ещё жива — второго «Кира» на хосте не нужно
            time.sleep(1.0)
        kira.start([f"--port={port}", "--look=67", "--real-files"], {"APPDATA": str(BASE / "app_kira")},
                   fps=fps, clock_in=clock if movie else None)
        try:
            kira.wait_ready(300)
            tim.wait_ready(300)
            # Вход мог сорваться сразу после снимка («хост завершил игру»): ждём, что хост видит
            # двоих, а часы игры у Киры идут.
            ok = False
            for _ in range(40):
                time.sleep(0.5)
                hs = tim.status()
                ks = kira.status()
                if len((hs.get("diag") or {}).get("players", [])) >= 2 and (ks.get("game") or {}).get("time", 0) > 0:
                    ok = True
                    break
                if kira.proc.poll() is not None:
                    break
            if ok:
                break
            raise RuntimeError("Кир не в мире")
        except RuntimeError:
            if attempt == 4:
                raise
            time.sleep(2.0)
    return tim, kira


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="p1")
    a = ap.parse_args()
    for k in LINES:
        DUR[k] = vdur(k)
    RAW.mkdir(parents=True, exist_ok=True)
    movie = RAW / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    RD.MARKS.clear()
    VO.clear()
    tim, kira = launch(movie=movie)
    state = {"take": a.take}
    try:
        episode(tim, kira)
        state["ok"] = True
    finally:
        state["marks"] = list(RD.MARKS)
        state["vo"] = list(VO)
        state["dur"] = DUR
        state["log"] = LOG
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
        for c in (kira, tim):
            c.quit()


if __name__ == "__main__":
    main()
