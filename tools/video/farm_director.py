"""Съёмка «Кто украл наш уголь?!» — своё хозяйство, серия 1 (docs/video_farm.md).

Кир и Тим по сети строят хозяйство на лугу у Мурграда: приручают червя, расколдовывают
котиков-ниндзя в работников, теряют половину угля из-за дикого червя и строят склад.
Хозяйство — Кира, поэтому он хост: запись идёт с хоста, и доска хозяйства в журнале — его.
Те же процессы и протокол, что у курорта (resort_director.Cat). Реплики (LINES) — облачками
над героями; рассказчица — без облачка. Голоса: --tts (MiniMax, ключ MINIMAX_API_KEY).

    python tools/video/farm_director.py --tts                     # голоса реплик
    python tools/video/farm_director.py --mode fast               # проверка без записи
    python tools/video/farm_director.py --mode movie --take f1    # videos/own-farm/raw/f1.avi

Мир — сид 31337, биом «Луг» (--biome=meadow). Площадка — столбцы 340–358, земля — ряд 42.
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import resort_director as RD  # noqa: E402

ROOT = RD.ROOT
BASE = ROOT / ".work" / "farm"
VID = ROOT / "videos" / "own-farm"
RAW = VID / "raw"
KIR, TIM = "Кир", "Тим"
I, T = RD.I, RD.T

# Реплики: n — рассказчица (без облачка), t — Тим, k — Кир (он мальчик).
LINES = {
    "n01": "Тим и Кир целыми днями копают уголь. А что, если уголь будет приходить сам?",
    "k01": "Лапы отваливаются! Копаем, копаем, а угля всё мало.",
    "t01": "А давай заведём хозяйство! Червь будет носить уголь, а котики-работники — возить его на склад.",
    "t02": "Червю нужен дом: нора, кормушка и ящик запроса. Ставь их рядом — не дальше шести клеток.",
    "k02": "Нора, кормушка, ящик. Готово! А где взять червя?",
    "t03": "Возьми в лапу яблоко. С лакомством червь не кусается — он принюхивается.",
    "k03": "Ой, ползёт! Кушай, червячок. Два сердечка сразу!",
    "t04": "Яблоки он любит больше всего. Ещё одно — и он твой друг.",
    "k04": "Он уполз в нору! Теперь его зовут Жужа!",
    "t05": "Положи яблоки в кормушку. На ящике нарисован уголь — значит, Жужа принесёт уголь.",
    "k05": "Жужа вернулась! Четыре угля — и я не копал!",
    "n02": "Одно яблоко — один рейс. Пока кормушка полна, Жужа носит уголь и днём, и ночью.",
    "t06": "Ночь! Это котики-ниндзя. Видишь искорки? Они заколдованы. Отбей звёздочку — и чары спадут!",
    "k06": "Получай! Эй, ты куда?! Убежал.",
    "t07": "Ему негде работать. Зато теперь мы знаем рецепты: корзина и тележка. Поставим — и следующий останется.",
    "n03": "А пока друзья гонялись за ниндзя, у ящика задрожала земля.",
    "k07": "Тим, смотри! Ящик перевёрнут, половины угля нет!",
    "t08": "И нора прямо под ящиком. Это дикий червь — он пришёл из-под земли.",
    "k08": "Помнишь охоту? Камень он не грызёт. И света боится!",
    "t09": "Значит, строим склад: каменный пол, стены, дверь — и фонарь.",
    "n04": "Пол, стены и крыша — из камня. Ящик закрыт со всех сторон.",
    "t10": "Дверь открывается на E. Заходи, проверь!",
    "k09": "Фонарь горит, ящик в камне. Попробуй теперь укради!",
    "t11": "Теперь рабочие места. Корзина у яблони: котик трясёт дерево и носит яблоки в сундук.",
    "t12": "Тележка везёт из сундука за спиной в то, что впереди. Одна — яблоки в кормушку, вторая — уголь на склад.",
    "k10": "А это копилка! Работники трудятся за рыбку в смену.",
    "k11": "Ниндзя вернулись! Раз, два, три!",
    "t13": "Смотри: побелели, надели фартуки и идут работать. У каждого теперь имя!",
    "n05": "А дикий червь пришёл снова.",
    "k12": "Ха! Испугался фонаря и уполз ни с чем!",
    "n06": "Утро. Корзина собирает яблоки, тележка везёт их Жуже. Жужа носит уголь, вторая тележка увозит его на склад.",
    "t14": "Открой журнал, вкладку «Хозяйство». Тут видно всё: кто работает, сколько рыбок в копилке и где затор.",
    "k13": "Заторов нет! Хозяйство работает само. А я пойду полежу.",
    "n07": "Но на третью ночь…",
    "k14": "Эй! Это ещё кто?! Она тащит рыбку из копилки!",
    "t15": "Тень! И фонаря она не боится.",
    "n08": "Кто таскает рыбки и как их вернуть? А ещё — удочка, прилавок, верстак и почтовая ракета. Смотри во второй серии!",
    "yt_hook": "Кто украл наш уголь?!",
    "yt_outro": "Построй своё хозяйство в Мур-Глитч! Ставь лайк и подписывайся на канал Кирборг — Тим и Кир ждут тебя во второй серии!",
}
SPEAKER = {"n": None, "t": TIM, "k": KIR, "y": None}
VOICES = {
    "n": {"voice_id": "Russian_BrightHeroine", "speed": 1.0, "pitch": 0},
    "t": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
    "k": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0},
}
VO = []       # [реплика, кадр хоста]
MARKS = []    # [метка, кадр хоста]
COAL = []     # [кадр хоста, уголь в хозяйстве] — нить ролика
SAID = []     # [кадр хоста, строка игры] — слова игры для подписей
FACTS = {}    # что получилось в дубле: имена, счёт, откаты
DUR = {}

# Площадка (docs/video_farm.md): земля — ряд 42, герои стоят на ряду 41.
GROUND, ROW = 42, 41
X_PORCH, X_DOOR, X_CHEST, X_CART_B, X_BOX, X_WALL = 340, 341, 345, 346, 347, 348
X_BURROW, X_FEEDER, X_CART_A, X_FRUIT, X_TREE, X_BASKET, X_PAIL = 349, 350, 354, 355, 356, 357, 358
# Столбцы 351–353 — фонтан Мурграда: постройки его обходят. В кадре он лишний (замечание
# владельца: «зачем-то снимаешь на фоне фонтана»), поэтому на съёмке спрятан (setup.decor).
# Спрятанный фонтан по-прежнему отвечает на E: Кир стоит там, где ближе постройка, — у
# кормушки (351), а пока её нет — у будущей норы (349). Тим — в четырёх клетках от него:
# стоя рядом, герои сливались, а их облачка наезжали друг на друга.
X_KIR, X_KIR_EARLY, X_TIM, X_TIM_LATE = 351, 349, 355, 353
ROOF = 39
LAMP_CELL = (345, ROOF)
WILD_AT = [347, 45]       # дикий червь выходит здесь — под будущей стеной склада
TEASER = [("Rod", 361), ("Stall", 363), ("Bench", 365), ("Guard", 367), ("Mail", 372)]
NIGHT, DAY = 0.85, 0.31


def px(x, y=ROW):
    return [x * 16 + 8, y * 16 + 8]


def stand(x, ground_row=GROUND):
    return [x * 16 + 8, ground_row * 16 - 11.5]


def vdur(key):
    """Длина голоса реплики; пока голоса нет — оценка по числу букв (прогон --mode fast)."""
    voice = VID / "voice" / f"{key}.mp3"
    if not voice.exists():
        return max(1.2, len(LINES[key]) / 14.0)
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(voice)],
                         capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def tts():
    """Голоса реплик (MiniMax). Готовые файлы с тем же голосом и текстом не перезаписываются."""
    import physics_tts as PT
    (VID / "voice").mkdir(parents=True, exist_ok=True)
    done_file = VID / "voice" / "_done.json"
    done = json.loads(done_file.read_text(encoding="utf-8")) if done_file.exists() else {}
    key = None
    for name, text in LINES.items():
        who = "k" if name == "yt_hook" else ("n" if name == "yt_outro" else name[0])
        out = VID / "voice" / f"{name}.mp3"
        stamp = f"{VOICES[who]['voice_id']}|{text}"
        if out.exists() and done.get(name) == stamp:
            continue
        key = key or PT.api_key()
        out.write_bytes(PT.synth(text, VOICES[who], key))
        done[name] = stamp
        done_file.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print("[tts]", name, out.stat().st_size, flush=True)


# ------------------------------------------------------------------ ПОМОЩНИКИ

def status(cat):
    """Статус героя; файл в этот миг может перезаписываться — тогда читаем ещё раз."""
    for _ in range(40):
        st = cat.status()
        if st.get("player"):
            return st
        time.sleep(0.05)
    return {}


def machines(cat):
    return {tuple(m["cell"]): m for m in status(cat).get("machines", [])}


def frame(cat):
    return int((status(cat).get("diag") or {}).get("frame") or 0)


def mark(kir, label, ack=None):
    """Метка монтажа: кадр конца партии ack или текущий кадр хоста."""
    at = int(ack["end_frame"]) if ack and ack.get("end_frame") is not None else frame(kir)
    MARKS.append([label, at])
    print(f"[mark] {label} frame={at}", flush=True)
    return at


SPEECH = {"until": 0}   # кадр хоста, на котором отзвучит предыдущая реплика


def say(kir, key, pause=0.4, block=True):
    """Реплика облачком над говорящим (рассказчица — без облачка); пауза на длину голоса.

    Реплики идут по очереди: новая ждёт, пока отзвучит прежняя, даже если та пущена «на фоне»
    (block=False). Иначе облачка героев наезжают друг на друга, а монтаж сдвигает голос
    относительно облачка.
    """
    d = DUR.setdefault(key, vdur(key))
    who = SPEAKER[key[0]]
    now = int(kir.act([{"wait": 0.02}]).get("end_frame") or 0)
    if now < SPEECH["until"]:
        kir.act([{"wait": (SPEECH["until"] - now) / 30.0}])
    acts = []
    if who:
        acts.append({"setup": {"say": {"who": who, "text": LINES[key], "t": d + 0.3}}})
    acts.append({"wait": max(0.05, d + pause) if block else 0.05})
    ack = kir.act(acts)
    start = int(ack.get("start_frame") or 0)
    SPEECH["until"] = start + int((d + 0.45) * 30)
    VO.append([key, start])
    print(f"[vo] {key} frame={start} {d:.1f} с", flush=True)
    return ack


def until(cat, pred, maxt, what, need=True, step=0.4):
    """Ждать, пока pred(статус) не станет правдой: maxt — секунд игры (по кадрам процесса)."""
    f0 = frame(cat)
    fps = 30.0
    t0 = time.time()
    while True:
        st = status(cat)
        if st and pred(st):
            return True
        played = (int((st.get("diag") or {}).get("frame") or f0) - f0) / fps
        if played > maxt or time.time() - t0 > maxt * 6 + 60:
            if need:
                raise RuntimeError(f"не дождались: {what}")
            print(f"[!] не дождались: {what}", flush=True)
            return False
        time.sleep(step)


def note_new(kir, part, since):
    """Строка игры с частью part, сказанная после кадра since (или None)."""
    for fr, text in status(kir).get("notes", []):
        if int(fr) >= since and part in text:
            return [int(fr), text]
    return None


def keep_notes(kir, since):
    for fr, text in status(kir).get("notes", []):
        if int(fr) >= since and [int(fr), text] not in SAID:
            SAID.append([int(fr), text])


def coal_now(kir):
    """Уголь в хозяйстве: ящик запроса, склад и рюкзак Кира."""
    st = status(kir)
    total = 0
    for m in st.get("machines", []):
        if tuple(m["cell"]) in ((X_BOX, ROW), (X_CHEST, ROW)):
            total += int((m.get("items") or {}).get("Уголь", 0))
    for slot in (st.get("inv") or {}).get("slots", []):
        if slot.get("item") == I["COAL"]:
            total += int(slot["n"])
    return total


def coal_mark(kir, value=None):
    n = coal_now(kir) if value is None else value
    at = frame(kir)
    if not COAL or COAL[-1][1] != n:
        COAL.append([at, n])
        print(f"[уголь] {n} frame={at}", flush=True)
    return n


def has_item(cat, item):
    return any(s.get("item") == I[item] for s in (status(cat).get("inv") or {}).get("slots", []))


def place(cat, item, cells, label, timeout=300):
    ack = cat.act([{"place": [list(c) for c in cells], "item": I[item]}], timeout=timeout)
    RD.check(cat, ack, label)
    return ack


def probe(kir, rect):
    """Тайлы прямоугольника [x0, y0, x1, y1] — словарь {(x, y): тайл} (хост)."""
    ack = kir.act([{"setup": {"probe": rect}}])
    rows = (ack.get("probe") or {}).get("rows") or []
    out = {}
    for dy, row in enumerate(rows):
        for dx, tile in enumerate(row):
            out[(rect[0] + dx, rect[1] + dy)] = int(tile)
    return out


def lay_stone(kir, worker, cells, label, dig_first=False):
    """Каменная кладка героем worker; что макрос не осилил — доложить и поправить напрямую.

    Откат нужен, чтобы дубль не погиб из-за одной клетки: в монтаже стройка идёт таймлапсом,
    а число поправленных клеток пишется в FACTS и в журнал дубля.
    """
    xs = [c[0] for c in cells]
    ys = [c[1] for c in cells]
    rect = [min(xs), min(ys), max(xs), max(ys)]
    if dig_first:
        tiles = probe(kir, rect)
        soft = [list(c) for c in cells if tiles.get(tuple(c), 0) not in (T["AIR"], T["STONE"])]
        if soft:
            RD.log_macro(worker, worker.act([{"dig": soft, "per": 4}], timeout=600), f"{label}: копка")
    tiles = probe(kir, rect)
    todo = [list(c) for c in cells if tiles.get(tuple(c), 0) != T["STONE"]]
    if todo:
        RD.log_macro(worker, worker.act([{"place": todo, "item": I["STONE"]}], timeout=600), f"{label}: камень")
    tiles = probe(kir, rect)
    left = [c for c in cells if tiles.get(tuple(c), 0) != T["STONE"]]
    FACTS.setdefault("patched", {})[label] = [list(c) for c in left]
    for c in left:
        print(f"[!] {label}: клетка {c} не легла, ставлю напрямую", flush=True)
        kir.act([{"setup": {"fill": [c[0], c[1], c[0], c[1], T["STONE"]]}}])


def time_to(kir, to, sec):
    """Сутки — к часу to за sec секунд игры (время в съёмке стоит, двигает его режиссёр)."""
    kir.act([{"setup": {"time_lapse": {"to": to, "sec": sec}}}, {"wait": sec + 0.3},
             {"setup": {"time": to, "freeze": True}}])


def launch(movie=None, fps=30, port=24826):
    kir = RD.Cat("kir", KIR, BASE / "kir", "host")
    tim = RD.Cat("tim", TIM, BASE / "tim", "client")
    clock = BASE / "clock.txt"
    BASE.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    kir.start([f"--port={port}", "--look=67", "--seed=31337", "--biome=meadow", "--real-files"],
              {"APPDATA": str(BASE / "app_kir")}, movie=movie, fps=fps, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 180 and not (kir.io / "lobby.json").exists():
        time.sleep(0.5)
    # Клиент мог постучаться в тот миг, когда хост уже запускал мир, или потерять связь на
    # загрузке мира — тогда входим ещё раз. Готово, когда хост видит обоих героев.
    for attempt in range(4):
        tim.start([f"--port={port}", "--look=73", "--real-files"], {"APPDATA": str(BASE / "app_tim")},
                  fps=fps, clock_in=clock if movie else None)
        try:
            tim.wait_ready(400)
            kir.wait_ready(400)
            t1 = time.time()
            while time.time() - t1 < 60 and not together(kir, tim):
                time.sleep(1.0)
            if together(kir, tim):
                print(f"[сеть] оба в игре, попытка {attempt + 1}", flush=True)
                return kir, tim
        except RuntimeError as error:
            print(f"[сеть] попытка {attempt + 1}: {error}", flush=True)
        if tim.proc.poll() is None:
            tim.proc.kill()
        time.sleep(2.0)
    raise RuntimeError("клиент не вошёл в мир хоста")


def together(kir, tim):
    """Оба героя в одном мире: хост видит клиента, клиент — хоста."""
    seen = []
    for cat in (kir, tim):
        seen.append({p.get("nick") for p in (status(cat).get("diag") or {}).get("players", [])})
    return all({KIR, TIM} <= nicks for nicks in seen)


# ------------------------------------------------------------------ СЦЕНЫ

def scene_start(kir, tim):
    """Подготовка и «Затея»: оба у площадки, день, без тумана и подсказок."""
    kir.act([{"setup": {"time": DAY, "freeze": True, "rested": True, "fog": False, "quiet_card": True, "peace": True,
                        "reveal": [290, 0, 420, 110], "clear_inv": True, "invuln": 1.0e9, "decor": False,
                        "give": [[KIR, I["WORM_BURROW"], 1], [KIR, I["WORM_FEEDER"], 1], [KIR, I["REQUEST_BOX"], 1],
                                 [KIR, I["APPLE"], 16], [TIM, I["APPLE"], 4], [TIM, I["STONE"], 60]],
                        "teleport": [[KIR, *stand(X_KIR_EARLY)], [TIM, *stand(X_TIM)]],
                        "cam": {"at": [352 * 16, 40 * 16], "zoom": 2.2, "smooth": 4},
                        "say_colors": {TIM: "#9070C0", KIR: "#F2D24A"}}}, {"hud": False}])
    kir.act([{"setup": {"fish": 40}}])
    tim.act([{"setup": {"fog": False, "quiet_card": True}}, {"hud": False}])
    kir.act([{"face": 1}, {"wait": 1.0}])
    tim.act([{"face": -1}])
    mark(kir, "старт")
    coal_mark(kir, 0)
    for key in ("n01", "k01", "t01"):
        say(kir, key)


def scene_home(kir, tim):
    """Дом для червя: нора, кормушка и ящик запроса."""
    mark(kir, "дом")
    RD.cam(kir, at=[350 * 16, 40 * 16], zoom=2.6, smooth=3)
    say(kir, "t02", block=False)
    kir.act([{"wait": 1.6}])
    for item, x, label in (("WORM_BURROW", X_BURROW, "нора"), ("WORM_FEEDER", X_FEEDER, "кормушка"),
                           ("REQUEST_BOX", X_BOX, "ящик")):
        ack = place(kir, item, [(x, ROW)], label)
        mark(kir, label, ack)
        kir.act([{"wait": 1.5}])
    kir.act([{"goto": [X_KIR, ROW], "sprint": False}, {"face": 1}])
    say(kir, "k02")


def scene_tame(kir, tim):
    """Приручение: яблоко в лапе, два угощения — и червь уползает в нору.

    Червь выходит у самой площадки, под будущей стеной склада: правее его пугает свет
    Мурграда, левее — лагеря («щурится от света и уползает»), и сердечки пропадают.
    """
    mark(kir, "к червю")
    RD.cam(kir, at=px(349, 41), zoom=2.8, smooth=3)
    # Червь выходит на клетку левее героя: Кир стоит у норы — яма окажется под будущей стеной.
    RD.both(lambda: RD.check(kir, kir.act([{"goto": [X_BURROW, ROW], "sprint": False}, {"select": I["APPLE"]}, {"face": -1}]), "Кир с яблоком"),
            lambda: RD.check(tim, tim.act([{"goto": [X_TIM, ROW], "sprint": False}, {"select": I["APPLE"]}, {"face": -1}]), "Тим с яблоком"))
    say(kir, "t03")
    since = frame(kir)
    kir.act([{"setup": {"worm": [{"at": WILD_AT, "seed": 7}]}}])
    mark(kir, "червь")
    until(kir, lambda st: any(t["kind"] == "worm" and t["d"] < 70 for t in st.get("nearby_threats", [])), 40, "червь подполз")

    def feed(part, label):
        """Угощать (E по червю), пока игра не скажет строку с частью part."""
        f0 = frame(kir)
        for _ in range(8):
            worms = [t for t in status(kir).get("nearby_threats", []) if t["kind"] == "worm"]
            if worms:
                kir.act([{"use": worms[0]["cell"], "key": 69, "n": 1}, {"wait": 0.7}])
            if note_new(kir, part, f0):
                mark(kir, label)
                return True
            time.sleep(0.4)
        return False

    if not feed("сердечк", "сердечки"):
        raise RuntimeError("червь не взял яблоко")
    # Червь ждёт угощения десять секунд (PET_SNIFF), потом сердится: второе яблоко — под
    # реплику Тима, а не после неё.
    say(kir, "k03", pause=0.2)
    say(kir, "t04", block=False)
    kir.act([{"wait": 2.2}])
    if not feed("друг", "друг"):
        keep_notes(kir, since)
        raise RuntimeError(f"червь не стал другом: {SAID[-3:]}")
    until(kir, lambda st: any(m["kind"] == "WormBurrow" and m.get("has_worm") for m in st.get("machines", [])), 30, "червь в норе")
    FACTS["worm"] = machines(kir)[(X_BURROW, ROW)].get("name")
    mark(kir, "жужа")
    keep_notes(kir, since)
    kir.act([{"wait": max(1.0, DUR["t04"] - 3.5)}])
    say(kir, "k04")


def scene_trip(kir, tim):
    """Первый рейс: яблоки в кормушку, уголь в ящике. Второй рейс идёт под рассказчицу."""
    say(kir, "t05", block=False)
    ack = kir.act([{"goto": [X_FEEDER, ROW], "sprint": False}, {"select": I["APPLE"]},
                   {"use": [X_FEEDER, ROW], "key": 69, "n": 1}, {"wait": 0.6}])
    mark(kir, "кормим", ack)
    FACTS["feeder"] = machines(kir)[(X_FEEDER, ROW)].get("hint")
    kir.act([{"wait": max(0.5, DUR["t05"] - 2.0)}, {"goto": [X_KIR, ROW], "sprint": False}, {"face": 1}])
    until(kir, lambda st: any(m["kind"] == "WormBurrow" and "в рейсе" in m.get("hint", "") for m in st.get("machines", [])),
          120, "Жужа ушла в рейс")
    mark(kir, "рейс")
    until(kir, lambda st: any(tuple(m["cell"]) == (X_BOX, ROW) and (m.get("items") or {}).get("Уголь") for m in st.get("machines", [])),
          120, "уголь в ящике")
    mark(kir, "уголь")
    coal_mark(kir)
    say(kir, "k05")
    say(kir, "n02")
    # Второй рейс — до вечера: к ночи в ящике восемь углей.
    kir.act([{"setup": {"time_lapse": {"to": 0.74, "sec": 50}}}])
    until(kir, lambda st: any(tuple(m["cell"]) == (X_BOX, ROW) and int((m.get("items") or {}).get("Уголь", 0)) >= 8
                              for m in st.get("machines", [])), 150, "второй рейс")
    mark(kir, "уголь2")
    coal_mark(kir)


def scene_night_one(kir, tim):
    """Ночь: первый расколдованный убегает; пока герои заняты ниндзя, дикий червь грабит ящик."""
    mark(kir, "ночь1")
    RD.cam(kir, at=[352 * 16, 40 * 16], zoom=2.2, smooth=3)
    RD.both(lambda: kir.act([{"goto": [356, ROW], "sprint": False}, {"face": 1}]),
            lambda: tim.act([{"goto": [360, ROW], "sprint": False}, {"face": 1}]))
    time_to(kir, NIGHT, 5)
    since = frame(kir)
    ack = kir.act([{"setup": {"ninjas": {"seed": 5}}}, {"wait": 0.8}])
    FACTS["ninjas1"] = (ack.get("probe") or {}).get("ninjas")
    mark(kir, "ниндзя")
    say(kir, "t06")
    ack = kir.act([{"parry": 1, "max": 90}], timeout=600)
    RD.check(kir, ack, "первая звёздочка")
    mark(kir, "спасибо", ack)
    kir.act([{"wait": 1.2}])
    keep_notes(kir, since)
    say(kir, "k06")
    say(kir, "t07")
    # Герои уходят за ниндзя вправо; камера — к ящику.
    RD.both(lambda: kir.act([{"goto": [364, ROW], "sprint": True}]),
            lambda: tim.act([{"goto": [368, ROW], "sprint": True}]))
    RD.cam(kir, at=px(X_BOX, 40), zoom=2.8, smooth=2.5)
    say(kir, "n03")
    coal_before = coal_mark(kir)
    since = frame(kir)
    kir.act([{"setup": {"worm_raid": [[X_BOX, ROW, 1.0]]}}])
    mark(kir, "дрожь")
    until(kir, lambda st: any(t["kind"] == "worm" for t in st.get("nearby_threats", [])) or
          not any(tuple(m["cell"]) == (X_BOX, ROW) for m in st.get("machines", [])), 30, "дикий червь у ящика")
    mark(kir, "вор")
    until(kir, lambda st: not any(tuple(m["cell"]) == (X_BOX, ROW) for m in st.get("machines", [])), 40, "ящик опрокинут")
    mark(kir, "опрокинут")
    coal_mark(kir, coal_before // 2)
    FACTS["stolen"] = coal_before - coal_before // 2
    kir.act([{"wait": 4.0}])
    keep_notes(kir, since)
    time_to(kir, DAY, 5)


def scene_clues(kir, tim):
    """Утро: перевёрнутый ящик, улики и вывод."""
    mark(kir, "утро1")
    RD.cam(kir, at=px(X_BOX + 1, 40), zoom=2.8, smooth=3)
    RD.both(lambda: kir.act([{"goto": [X_BOX + 2, ROW], "sprint": True}, {"face": -1}]),
            lambda: tim.act([{"wait": 0.8}, {"goto": [X_BOX + 6, ROW], "sprint": True}, {"face": -1}]))
    mark(kir, "улики")
    say(kir, "k07")
    say(kir, "t08")
    # Кир собирает уцелевшее: ящик и половину угля.
    kir.act([{"goto": [X_BOX - 1, ROW], "sprint": False}, {"wait": 0.4}, {"goto": [X_BOX + 2, ROW], "sprint": False},
             {"face": 1}])
    coal_mark(kir)
    say(kir, "k08")
    say(kir, "t09")


def scene_store(kir, tim):
    """Склад: каменный пол, стены, крыша, дверь и фонарь. Ящик закрыт со всех четырёх сторон."""
    mark(kir, "склад")
    RD.cam(kir, at=[344.5 * 16, 40 * 16], zoom=2.8, smooth=3)
    give = [[KIR, I["WORK_CART"], 1], [KIR, I["CHEST"], 1], [KIR, I["LAMP"], 1], [KIR, I["DOOR"], 2]]
    if not has_item(kir, "REQUEST_BOX"):
        print("[!] ящик не подобран — выдаю новый", flush=True)
        FACTS["box_regiven"] = True
        give.append([KIR, I["REQUEST_BOX"], 1])
    kir.act([{"setup": {"give": give}}, {"goto": [X_KIR, ROW], "sprint": False}, {"face": -1}])
    # Пол: левее 345-го столбца земля на клетку ниже — там камень кладут в воздух.
    mark(kir, "пол")
    floor = [(x, GROUND) for x in range(X_WALL, X_PORCH - 1, -1)]
    lay_stone(kir, tim, floor, "пол", dig_first=True)
    say(kir, "n04", block=False)
    mark(kir, "мебель")
    # Между постройками — пауза: иначе три вещи встают за две секунды, и зритель их не различит.
    ack = place(kir, "REQUEST_BOX", [(X_BOX, ROW)], "ящик на место")
    mark(kir, "ящик2", ack)
    kir.act([{"wait": 0.9}])
    place(kir, "WORK_CART", [(X_CART_B, ROW)], "тележка Б")
    kir.act([{"turn": [X_CART_B, ROW], "n": 2}, {"wait": 0.9}])
    place(kir, "CHEST", [(X_CHEST, ROW)], "сундук-склад")
    kir.act([{"wait": 0.9}, {"goto": [X_KIR, ROW], "sprint": False}, {"face": -1}])
    mark(kir, "стены")
    walls = [(X_WALL, ROW), (X_WALL, ROW - 1), (X_WALL, ROOF)] + \
            [(x, ROOF) for x in range(X_WALL - 1, X_DOOR - 1, -1) if (x, ROOF) != LAMP_CELL] + [(X_BOX, ROW - 1)]
    tim.act([{"goto": [349, ROW], "sprint": False}])
    lay_stone(kir, tim, walls, "стены")
    mark(kir, "фонарь")
    tim.act([{"goto": [338, ROW + 1], "sprint": False}, {"face": 1}])
    kir.act([{"goto": [X_PORCH, ROW], "sprint": False}])
    ack = kir.act([{"place": [list(LAMP_CELL)], "item": I["LAMP"]}], timeout=300)
    if RD.log_macro(kir, ack, "фонарь в крышу")[-1].get("fail"):
        print("[!] фонарь не встал в крышу — ставлю напрямую", flush=True)
        FACTS.setdefault("patched", {})["фонарь"] = [list(LAMP_CELL)]
        kir.act([{"setup": {"fill": [*LAMP_CELL, *LAMP_CELL, T["LIGHT_CRYSTAL"]]}}])
    mark(kir, "дверь")
    kir.act([{"goto": [X_PORCH, ROW], "sprint": False}])
    place(kir, "DOOR", [(X_DOOR, ROW), (X_DOOR, ROW - 1)], "дверь")
    say(kir, "t10")
    ack = kir.act([{"goto": [X_PORCH, ROW], "sprint": False}, {"use": [X_DOOR, ROW], "key": 69, "n": 1}, {"wait": 0.35},
                   {"use": [X_DOOR, ROW - 1], "key": 69, "n": 1}, {"wait": 0.35}])
    mark(kir, "открыл", ack)
    ack = kir.act([{"goto": [X_DOOR + 2, ROW], "max": 6, "sprint": False}, {"wait": 0.8}])
    FACTS["inside"] = status(kir)["player"]["cell"]
    mark(kir, "вошёл", ack)
    say(kir, "k09")
    ack = kir.act([{"goto": [X_PORCH, ROW], "max": 6, "sprint": False}, {"use": [X_DOOR, ROW], "key": 69, "n": 1},
                   {"wait": 0.35}, {"use": [X_DOOR, ROW - 1], "key": 69, "n": 1}, {"wait": 0.5}])
    mark(kir, "закрыл", ack)
    door = probe(kir, [X_DOOR, ROW - 1, X_DOOR, ROW])
    FACTS["door_closed"] = all(t == T["DOOR"] for t in door.values())


def scene_jobs(kir, tim):
    """Рабочие места: корзина у яблони, сундук плодов, тележка к кормушке, копилка."""
    mark(kir, "места")
    RD.cam(kir, at=[354 * 16, 40 * 16], zoom=2.8, smooth=2.5)
    kir.act([{"setup": {"give": [[KIR, I["WORK_BASKET"], 1], [KIR, I["CHEST"], 1], [KIR, I["WORK_CART"], 1],
                                 [KIR, I["FISH_PAIL"], 1]]}}])
    RD.both(lambda: kir.act([{"goto": [X_BASKET + 1, ROW], "sprint": True}, {"face": -1}]),
            lambda: tim.act([{"goto": [X_TIM_LATE, ROW], "sprint": True}, {"face": 1}]))
    say(kir, "t11", block=False)
    ack = place(kir, "WORK_BASKET", [(X_BASKET, ROW)], "корзина")
    mark(kir, "корзина", ack)
    kir.act([{"wait": 0.9}])
    ack = place(kir, "CHEST", [(X_FRUIT, ROW)], "сундук плодов")
    mark(kir, "сундук плодов", ack)
    kir.act([{"wait": max(0.3, DUR["t11"] - 4.0)}])
    say(kir, "t12", block=False)
    ack = place(kir, "WORK_CART", [(X_CART_A, ROW)], "тележка А")
    kir.act([{"turn": [X_CART_A, ROW], "n": 2}, {"wait": 0.3}])
    mark(kir, "тележка", ack)
    kir.act([{"wait": max(0.3, DUR["t12"] - 3.0)}])
    ack = place(kir, "FISH_PAIL", [(X_PAIL, ROW)], "копилка")
    mark(kir, "копилка", ack)
    ack = kir.act([{"goto": [X_PAIL, ROW], "sprint": False}, {"use": [X_PAIL, ROW], "key": 69, "n": 2}, {"wait": 0.5}])
    mark(kir, "рыбки", ack)
    say(kir, "k10")
    ms = machines(kir)
    FACTS["pail"] = ms.get((X_PAIL, ROW), {}).get("hint")
    FACTS["carts"] = {str(x): ms.get((x, ROW), {}).get("dir") for x in (X_CART_A, X_CART_B)}
    # Кормушку до полной не досыпаем: полная не примет яблоки тележки, и та повезёт их дальше
    # по прямой — в сундук на складе, сквозь стену. Досыпаем, только если Жуже нечего есть.
    hint = machines(kir).get((X_FEEDER, ROW), {}).get("hint", "")
    left = int(hint.split(":")[-1].split("из")[0].strip() or 0) if "из" in hint else 0
    FACTS["feeder_before_night"] = left
    if left < 2:
        kir.act([{"goto": [X_FEEDER, ROW], "sprint": False}, {"select": I["APPLE"]},
                 {"use": [X_FEEDER, ROW], "key": 69, "n": 1}, {"wait": 0.4}])
    kir.act([{"goto": [X_KIR, ROW], "sprint": False}])


def workers(kir):
    return {cell: m for cell, m in machines(kir).items() if int(m.get("worker", 0)) > 0}


def scene_night_two(kir, tim):
    """Вторая ночь: три звёздочки — три работника; дикий червь уходит ни с чем."""
    mark(kir, "ночь2")
    # Герои встречают ниндзя на лугу правее хозяйства: ниндзя держатся в 6–10 клетках от
    # героя, и у склада их звёздочки втыкались бы в его стены.
    RD.cam(kir, at=[355 * 16, 40 * 16], zoom=2.2, smooth=3)
    RD.both(lambda: kir.act([{"goto": [361, ROW], "sprint": False}, {"face": -1}]),
            lambda: tim.act([{"goto": [365, ROW], "sprint": False}, {"face": -1}]))
    time_to(kir, NIGHT, 5)
    since = frame(kir)
    ack = kir.act([{"setup": {"ninjas": {"seed": 5}}}, {"wait": 0.8}])
    FACTS["ninjas2"] = (ack.get("probe") or {}).get("ninjas")
    mark(kir, "ниндзя2")
    say(kir, "k11", block=False)
    done = 0
    for attempt in range(6):
        ack = kir.act([{"parry": 1, "max": 60}], timeout=900)
        if int((RD.log_macro(kir, ack, f"звёздочка, попытка {attempt + 1}")[-1]).get("ok", 0)) > 0:
            done += 1
            mark(kir, f"работник{done}", ack)
        kir.act([{"wait": 1.0}])
        if done >= 3 or len(workers(kir)) >= 3:
            break
    kir.act([{"wait": 1.5}])
    hired = workers(kir)
    FACTS["workers"] = {f"{c[0]}": [m["kind"], m.get("name")] for c, m in sorted(hired.items())}
    keep_notes(kir, since)
    if len(hired) < 3:
        raise RuntimeError(f"нанято {len(hired)} из 3: {FACTS['workers']}")
    say(kir, "t13")
    # Дикий червь приходит снова: ящик должен быть с углём — иначе ему незачем приходить.
    RD.cam(kir, at=[345 * 16, 40 * 16], zoom=2.8, smooth=2.5)
    until(kir, lambda st: any(tuple(m["cell"]) == (X_BOX, ROW) and (m.get("items") or {}).get("Уголь") for m in st.get("machines", [])),
          150, "уголь в ящике перед вторым набегом")
    coal_mark(kir)
    say(kir, "n05")
    since = frame(kir)
    kir.act([{"setup": {"worm_raid": [[X_BOX, ROW, 0.5]]}}, {"wait": 2.5}])
    saved = note_new(kir, "уполз", since)
    FACTS["raid2"] = saved[1] if saved else None
    keep_notes(kir, since)
    if not saved or (X_BOX, ROW) not in machines(kir):
        raise RuntimeError(f"склад не уберёг ящик: {saved}")
    mark(kir, "уполз")
    say(kir, "k12")
    time_to(kir, DAY, 5)


def scene_works(kir, tim):
    """Утро: цепочка работает сама; доска хозяйства в журнале."""
    mark(kir, "утро2")
    RD.cam(kir, at=[355 * 16, 40 * 16], zoom=2.8, smooth=2.5)
    RD.both(lambda: kir.act([{"goto": [X_KIR, ROW], "sprint": False}, {"face": 1}]),
            lambda: tim.act([{"goto": [X_TIM_LATE, ROW], "sprint": False}, {"face": -1}]))
    # Ждём, пока каждый работник что-нибудь перенесёт: тогда цепочка видна целиком.
    until(kir, lambda st: sum(1 for m in st.get("machines", []) if int(m.get("worker", 0)) > 0 and int(m.get("moved", 0)) > 0) >= 3,
          120, "все три работника при деле", need=False)
    mark(kir, "цепочка")
    say(kir, "n06", block=False)
    half = DUR["n06"] / 2.0
    kir.act([{"wait": half}])
    RD.cam(kir, at=[346 * 16, 40 * 16], zoom=2.8, smooth=1.2)
    kir.act([{"wait": half + 1.0}])
    coal_mark(kir)
    FACTS["moved"] = {f"{c[0]}": [m["kind"], m.get("name"), m.get("moved")] for c, m in sorted(workers(kir).items())}
    RD.cam(kir, at=[350 * 16, 40 * 16], zoom=2.4, smooth=3)
    say(kir, "t14", block=False)
    kir.act([{"wait": 2.2}, {"setup": {"journal": "farm"}}, {"wait": 0.4}])
    mark(kir, "доска")
    kir.act([{"wait": max(1.0, DUR["t14"] - 2.2) + 2.5}])
    FACTS["board"] = status(kir).get("board")
    say(kir, "k13")
    ack = kir.act([{"setup": {"journal": False}}, {"wait": 0.6}])
    mark(kir, "доска закрыта", ack)
    coal_mark(kir)


def scene_night_three(kir, tim):
    """Третья ночь: тень вытаскивает рыбку из копилки — крючок ко второй серии."""
    mark(kir, "ночь3")
    RD.cam(kir, at=px(X_PAIL, 40), zoom=3.0, smooth=3)
    RD.both(lambda: kir.act([{"goto": [X_KIR, ROW], "sprint": False}, {"face": 1}]),
            lambda: tim.act([{"goto": [X_TIM_LATE, ROW], "sprint": False}, {"face": 1}]))
    time_to(kir, NIGHT, 5)
    say(kir, "n07")
    since = frame(kir)
    fish0 = int(machines(kir)[(X_PAIL, ROW)].get("fish", 0))
    at = px(X_PAIL + 6, ROW)
    kir.act([{"setup": {"phantom": [{"kind": "shade", "at": [at[0], at[1] - 4], "seek": True}]}}])
    mark(kir, "тень")
    until(kir, lambda st: any(tuple(m["cell"]) == (X_PAIL, ROW) and int(m.get("fish", fish0)) < fish0 for m in st.get("machines", [])),
          60, "тень вытащила рыбку")
    mark(kir, "рыбка")
    keep_notes(kir, since)
    FACTS["fish"] = [fish0, int(machines(kir)[(X_PAIL, ROW)].get("fish", 0))]
    say(kir, "k14")
    say(kir, "t15", pause=1.2)
    kir.act([{"setup": {"peace": True}}])


def scene_teaser(kir, tim):
    """Вторая серия в пяти кадрах: удочка, прилавок, верстак, сторож, почтовая ракета."""
    time_to(kir, DAY, 3)
    builds = [[x, ROW, kind] for kind, x in TEASER]
    kir.act([{"setup": {"build": builds, "teleport": [[KIR, *stand(X_KIR)], [TIM, *stand(X_TIM_LATE)]]}}, {"wait": 0.5}])
    mark(kir, "анонс")
    say(kir, "n08", block=False)
    shot = max(1.6, (DUR["n08"] + 0.6) / len(TEASER))
    for kind, x in TEASER:
        RD.cam(kir, at=px(x, 40), zoom=3.2, smooth=30)
        mark(kir, f"анонс:{kind}")
        kir.act([{"wait": shot}])
    FACTS["teaser"] = {kind: (x, ROW) in machines(kir) for kind, x in TEASER}
    mark(kir, "конец")


SCENES = [scene_start, scene_home, scene_tame, scene_trip, scene_night_one, scene_clues, scene_store, scene_jobs,
          scene_night_two, scene_works, scene_night_three, scene_teaser]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="f1")
    ap.add_argument("--tts", action="store_true", help="только озвучить реплики")
    ap.add_argument("--until", default="", help="остановиться после сцены (имя функции без scene_)")
    a = ap.parse_args()
    if a.tts:
        tts()
        return
    RAW.mkdir(parents=True, exist_ok=True)
    movie = RAW / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    for key in LINES:
        if not key.startswith("yt_"):
            DUR[key] = vdur(key)
    kir, tim = launch(movie=movie)
    state = {"take": a.take, "mode": a.mode, "ok": False}
    try:
        for scene in SCENES:
            print(f"== {scene.__name__}", flush=True)
            scene(kir, tim)
            if a.until and scene.__name__ == f"scene_{a.until}":
                break
        state["ok"] = True
    finally:
        state.update({"marks": MARKS, "vo": VO, "coal": COAL, "said": SAID, "facts": FACTS})
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
        for c in (tim, kir):
            c.quit()


if __name__ == "__main__":
    main()
