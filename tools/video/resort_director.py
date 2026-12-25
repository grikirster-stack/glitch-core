"""Съёмка «Горнолыжный курорт»: два котика по сети строят курорт в снежном мире.

Режиссёр управляет двумя процессами tools/llm_play.gd (хост Тим и клиент Кир) через
файловый протокол (docs/llm-agent.md) и макросы харнесса: копать, ставить, строить
столбом, лепить шейпером, ехать, прыгать. Хост пишет видео Movie Maker; клиент без окна
идёт с ним кадр в кадр (--clock-out / --clock-in), чтобы часы игры у обоих совпадали.
Стройка — с пустой долины (запись 15 к/с, в монтаже таймлапс), шоу — на сохранённом
готовом курорте (30 к/с). В конце мир сохраняется слотом ski_resort — карта для сервера.

    python tools/video/resort_director.py --mode fast             # проверка без записи
    python tools/video/resort_director.py --mode movie --take t1  # videos/ski-resort/raw/t1_*.avi
    python tools/video/resort_edit.py t1                          # монтаж ski_resort.mp4

Координаты — сид 31337, биом «Снег» (рельеф у Мурграда).
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import threading
import time

ROOT = Path(__file__).resolve().parents[2]
GODOT = ROOT / ".tools/godot/Godot_v4.7.2-stable_win64_console.exe"


def _enum(src, name):
    body = src[src.index(f"class {name}:"):]
    body = body[body.index("enum {"):body.index("}")]
    out, i = {}, 0
    for line in body.splitlines()[1:]:
        token = line.strip().split(",")[0].split("#")[0].strip()
        if token and not token.startswith("#"):
            out[token] = i
            i += 1
    return out


_IDS = (ROOT / "scripts/core/ids.gd").read_text(encoding="utf-8")
I = _enum(_IDS, "I")
T = _enum(_IDS, "T")


class Cat:
    """Один герой — один процесс llm_play.gd."""

    def __init__(self, name, nick, io, role):
        self.name, self.nick, self.io, self.role = name, nick, Path(io), role
        self.seq = 0
        self.proc = None
        self.log = None
        self.lock = threading.Lock()

    def start(self, args, env, movie=None, fps=30, throttle=0, res="1280x720", clock_out=None, clock_in=None):
        if self.io.exists():
            shutil.rmtree(self.io, ignore_errors=True)
        self.io.mkdir(parents=True)
        cmd = [str(GODOT), "--path", str(ROOT), "--audio-driver", "Dummy"]
        if movie:
            cmd += ["--rendering-method", "gl_compatibility", "--resolution", res,
                    "--write-movie", str(movie), "--fixed-fps", str(fps)]
        else:
            cmd += ["--headless"]
            if throttle or clock_in:
                cmd += ["--fixed-fps", str(fps)]
        cmd += ["--script", "res://tools/llm_play.gd", "--", f"--mp={self.role}", f"--nick={self.nick}",
                f"--io={self.io.as_posix()}", f"--res={res}"] + args
        if throttle:
            cmd.append(f"--throttle={throttle}")
        if clock_out:
            cmd.append(f"--clock-out={Path(clock_out).as_posix()}")
        if clock_in:
            cmd.append(f"--clock-in={Path(clock_in).as_posix()}")
        self.log = open(self.io.parent / f"{self.name}.log", "w", encoding="utf-8", errors="replace")
        self.proc = subprocess.Popen(cmd, stdout=self.log, stderr=subprocess.STDOUT, cwd=ROOT,
                                     env={**os.environ, **env})

    def _read(self, fname):
        try:
            return json.loads((self.io / fname).read_text(encoding="utf-8"))
        except Exception:
            return None

    def status(self):
        return self._read("status.json") or {}

    def wait_ready(self, timeout=180):
        t0 = time.time()
        while time.time() - t0 < timeout:
            st = self._read("status.json")
            if st and st.get("player"):
                return st
            if self.proc.poll() is not None:
                raise RuntimeError(f"{self.name}: процесс вышел")
            time.sleep(0.5)
        raise RuntimeError(f"{self.name}: нет статуса")

    POLL = 0.2   # как часто смотреть, ответила ли игра, с

    def act(self, actions, timeout=900, **extra):
        """Партия действий; ждёт ack. Возвращает ack (dict)."""
        with self.lock:
            self.seq += 1
            seq = self.seq
            cmd = {"seq": seq, "actions": actions, **extra}
            tmp = self.io / "cmd.tmp"
            tmp.write_text(json.dumps(cmd), encoding="utf-8")
            for _ in range(100):
                try:
                    os.replace(tmp, self.io / "cmd.json")
                    break
                except PermissionError:
                    time.sleep(0.02)
            t0 = time.time()
            while time.time() - t0 < timeout:
                ack = self._read("ack.json")
                if ack and ack.get("seq") == seq:
                    return ack
                if self.proc.poll() is not None:
                    raise RuntimeError(f"{self.name}: процесс вышел")
                time.sleep(self.POLL)
            raise RuntimeError(f"{self.name}: нет ack {seq}")

    def quit(self):
        try:
            self.seq += 1
            (self.io / "cmd.tmp").write_text(json.dumps({"seq": self.seq, "quit": True}), encoding="utf-8")
            os.replace(self.io / "cmd.tmp", self.io / "cmd.json")
            self.proc.wait(timeout=60)
        except Exception:
            self.proc.kill()


def log_macro(cat, ack, label):
    ms = ack.get("macro", [])
    fails = [f for m in ms for f in m.get("fail", [])]
    ok = sum(int(m.get("ok", 0)) for m in ms)
    pos = ack.get("status", {}).get("player", {}).get("cell")
    print(f"[{cat.name}] {label}: ok={ok} fail={len(fails)} at={pos} {fails[:4]}", flush=True)
    return ms


# ------------------------------------------------------------------ ПЛАН КУРОРТА
# Сид 31337, биом «Снег». Слева — Мурград (дома до x=442, у x=443–444 — лаз к Угольку),
# справа — пологая долина. Курорт:
#   перрон у входа (ряд 42, x 445–452): нижняя станция P_A (446,41) и прокат (449,41);
#   стартовая башня — столб x=453 (ряды 26–42), площадка старта — ряд 26, x 447–453;
#   верхняя станция P_B (446,25) у края площадки; огонёк (450,25) → рычаг (448,25) → P_B;
#   склон ◣ (454..463, 26..35) на опорах 458 и 462; выкат — снег, ряд 36, x 464–470,
#   опора 466; трамплин ◢ (470,35), (471,34) на опоре 471; край — x=472;
#   котлован приземления x 485–511, пол — ряд 58; табло (492,57);
#   башня лифта x=511 (ряды 27–57), P1 (510,57) на дне, P2 (510,25) наверху.
# Одна линия P_A — P_B — P2 — P1: снизу у Мурграда лифт на площадку, со дна котлована —
# лифт и канат над трамплином (пролёт 64 клетки). У P_B гондола останавливается.
P_A, P_B, P2, P1 = (446, 41), (446, 25), (510, 25), (510, 57)
RENTAL, SCOREBOARD = (449, 41), (492, 57)
EMBER, LEVER = (450, 25), (448, 25)
PLATFORM = [(x, 26) for x in range(452, 446, -1)]
SLOPE = [(454 + k, 26 + k) for k in range(10)]
RUNOUT = [(x, 36) for x in range(464, 471)]
KICKER = [(470, 35), (471, 34)]
# Опоры: x → (ряд, где стоит котик перед стройкой столбом, сколько блоков).
PILLARS = [(471, 46, 12), (466, 44, 8), (462, 43, 9), (458, 43, 13)]
START_TOWER = (453, 42, 17)
LIFT_TOWER = (511, 57, 31)
PIT_X = range(485, 512)
PIT_FLOOR = 58
LEDGE_ROW = 42
TIM_START, KIRA_START = (450, 42), (490, 51)
# Туман над курортом открыт для съёмки (у хоста; туман у каждого свой).
REVEAL = [400, 0, 560, 75]


def stand(x, ground_row):
    """Мировая точка героя, стоящего на клетке (x, ground_row) (середина тела)."""
    return [x * 16 + 8, ground_row * 16 - 11.5]


def pit_cells(probe):
    """Клетки котлована по слоям сверху вниз, змейкой — копать, стоя на остатке."""
    x0, y0 = probe["at"]
    rows = probe["rows"]
    cells = []
    for y in range(y0, PIT_FLOOR):
        layer = [x for x in PIT_X if rows[y - y0][x - x0] != 0]
        if (y % 2) == 1:
            layer.reverse()
        cells += [[x, y] for x in layer]
    return cells


def check(cat, ack, label, allow=0):
    ms = log_macro(cat, ack, label)
    fails = [f for m in ms for f in m.get("fail", [])]
    if len(fails) > allow:
        raise RuntimeError(f"{cat.name}: {label}: {fails[:6]}")
    return ms


# ------------------------------------------------------------------ ФАЗЫ
def phase_setup(tim, kira, cam=True):
    """Подготовка: день, инструменты и материалы, навыки, рыбки; оба у курорта."""
    give = [
        ["Тим", I["STONE"], 99], ["Тим", I["SNOW"], 30], ["Тим", I["SHAPER"], 1], ["Тим", I["PYLON"], 2],
        ["Тим", I["CABLE"], 1], ["Тим", I["EMBER"], 1], ["Тим", I["LEVER"], 1], ["Тим", I["SKI_RENTAL"], 1],
        ["Тим", I["ELYTRA"], 1],
        ["Кир", I["STONE"], 40], ["Кир", I["PYLON"], 2], ["Кир", I["CABLE"], 2], ["Кир", I["GONDOLA"], 1],
        ["Кир", I["SCOREBOARD"], 1], ["Кир", I["ELYTRA"], 1],
    ]
    tim.act([{"setup": {"time": 0.31, "freeze": True, "rested": True, "clear_inv": True, "give": give, "reveal": REVEAL, "fog": False,
                        "teleport": [["Тим", *stand(*TIM_START)], ["Кир", *stand(*KIRA_START)]]}}], timeout=120)
    tim.act([{"setup": {"fish": 40, "skills": {"hp": 3, "dig": 3}}}], timeout=60)
    kira.act([{"setup": {"fish": 40, "skills": {"hp": 0, "dig": 3}}}], timeout=60)
    if cam:
        tim.act([{"setup": {"cam": {"at": [478.5 * 16, 40 * 16], "zoom": 1.1, "smooth": 3}}}], timeout=60)
    probe = tim.act([{"setup": {"probe": [PIT_X[0], 40, PIT_X[-1], PIT_FLOOR]}}], timeout=60)["probe"]
    return probe


def tim_build(tim, ev_pb, pit_right):
    """Тим: нижняя станция и прокат, опоры столбами, стартовая башня, площадка, верхняя
    станция, огонёк с рычагом, склон, выкат, трамплин; потом — правую половину котлована."""
    S = I["STONE"]
    check(tim, tim.act([{"place": [list(P_A)], "item": I["PYLON"]},
                        {"place": [list(RENTAL)], "item": I["SKI_RENTAL"]}]), "станция у входа")
    for x, row, n in PILLARS:
        down = [{"glide": -1}]
        if x == PILLARS[-1][0]:
            # С последней опоры планировать некуда: влево — лаз к Угольку, вправо — за
            # опоры. Шаг влево с вершины: 13 клеток — больно (−42), зато рядом с башней.
            down = [{"hold": {"keys": {"65": True}}, "max": 0.3}, {"hold": {"keys": {}}, "until": "ground", "max": 5}]
        check(tim, tim.act([{"goto": [x, row], "max": 20}, {"tower": n, "item": S}] + down), f"опора {x}")
    x, row, n = START_TOWER
    check(tim, tim.act([{"goto": [x, row], "max": 20}, {"tower": n, "item": S}]), "стартовая башня")
    check(tim, tim.act([{"place": [list(c) for c in PLATFORM], "item": S},
                        {"place": [list(P_B)], "item": I["PYLON"]}]), "площадка и верхняя станция")
    ev_pb.set()
    check(tim, tim.act([{"place": [list(LEVER)], "item": I["LEVER"]},
                        {"place": [list(EMBER)], "item": I["EMBER"]}]), "огонёк и рычаг")
    turn_ember(tim)
    # Склон — лесенкой из целых снежных блоков (на плоском верху котик стоит надёжно),
    # шейпер доводит до горки ◣ блок позади — тот, с которого котик только что сошёл.
    for k, (x, y) in enumerate(SLOPE):
        acts = [{"place": [[x, y]], "item": I["SNOW"]}, {"goto": [x, y - 1], "max": 6, "sprint": False}]
        if k > 0:
            px, py = SLOPE[k - 1]
            acts.append({"shape": [[px, py, T["SNOW_RAMP_L"]]], "walk": False})
        check(tim, tim.act(acts), f"склон {x},{y}")
    lx, ly = SLOPE[-1]
    check(tim, tim.act([{"place": [list(c) for c in RUNOUT], "item": I["SNOW"]},
                        {"shape": [[lx, ly, T["SNOW_RAMP_L"]]]}]), "выкат")
    check(tim, tim.act([{"place": [list(c) for c in KICKER], "item": I["SNOW"]},
                        {"shape": [[c[0], c[1], T["SNOW_RAMP_R"]] for c in KICKER]}]), "трамплин")
    check(tim, tim.act([{"glide": 1, "max": 12}]), "вниз, в котлован")
    check(tim, tim.act([{"dig": pit_right, "per": 4}], timeout=1800), "котлован справа", allow=len(pit_right))


def turn_ember(tim):
    """Огонёк — лучом влево, на рычаг и верхнюю станцию."""
    for _ in range(4):
        st = tim.status()
        m = [m for m in st.get("machines", []) if m.get("kind") == "Ember" and m.get("cell") == list(EMBER)]
        if m and int(m[0].get("dir", 0)) == 2:
            return
        tim.act([{"turn": list(EMBER)}], timeout=60)
    print("[tim] огонёк: направление не проверено", flush=True)


def kira_build(kira, ev_pb, pit_all):
    """Кир: котлован (весь, сверху вниз), нижняя станция P1, башня лифта, P2 и канат
    над трамплином, гондола, табло."""
    check(kira, kira.act([{"dig": pit_all, "per": 4}], timeout=2400), "котлован", allow=len(pit_all))
    check(kira, kira.act([{"place": [list(P1)], "item": I["PYLON"]}]), "станция на дне")
    x, row, n = LIFT_TOWER
    check(kira, kira.act([{"goto": [x, row], "max": 20}, {"tower": n, "item": I["STONE"]},
                          {"place": [list(P2)], "item": I["PYLON"]}]), "башня лифта и P2")
    ev_pb.wait(1800)
    check(kira, kira.act([{"select": I["CABLE"]}, {"use": list(P2)}]), "канат над трамплином")
    check(kira, kira.act([{"glide": -1, "max": 14}]), "вниз, в котлован")
    check(kira, kira.act([{"place": [list(P1)], "item": I["GONDOLA"]},
                          {"place": [list(SCOREBOARD)], "item": I["SCOREBOARD"]}]), "гондола и табло")


def phase_build(tim, kira, probe):
    cells = pit_cells(probe)
    right = [c for c in cells if c[0] >= 499]
    ev_pb = threading.Event()
    errors = []

    def run(fn, *args):
        try:
            fn(*args)
        except Exception as e:  # noqa: BLE001 — режиссёр: показать и идти дальше
            errors.append(f"{fn.__name__}: {e}")
            print("!!", fn.__name__, e, flush=True)

    ths = [threading.Thread(target=run, args=(tim_build, tim, ev_pb, right)),
           threading.Thread(target=run, args=(kira_build, kira, ev_pb, cells))]
    for t in ths:
        t.start()
    for t in ths:
        t.join()
    return errors


# ------------------------------------------------------------------ ШОУ
KEY_D, KEY_SPACE = 68, 32
CAM_WIDE = {"at": [478.5 * 16, 40 * 16], "zoom": 1.1, "smooth": 3}
MARKS = []   # (метка, кадр хоста, время) — для монтажа и озвучки
VO = []      # [реплика, кадр хоста] — облачка героев в шоу
RESULT = {}  # рекорды табло после заездов — для рассказчицы в монтаже
VID = ROOT / "videos" / "ski-resort"

# Реплики героев в шоу — облачками над говорящим (Кир — мальчик). Рассказчица и крючок
# кладутся в монтаже (tools/video/ski_motion.py), их текст — там.
LINES = {
    "k01": "Курорт открыт! Чур, я первый! Мне санки!",
    "t01": "А мне лыжи — они самые быстрые.",
    "k02": "Ух ты, гондола сама остановилась у старта!",
    "t02": "Включаю рычаг — теперь гондола будет ездить сама.",
    "k03": "Поехали-и-и!",
    "t03": "Здоровье у меня — три звезды. Смотри, как надо!",
    "k04": "Я вернулся! Теперь у меня сноуборд, элитры и фейерверк!",
    "t04": "Вот это курорт! Сохраняем карту — пусть на сервере катаются все!",
}
SPEAKER = {"t": "Тим", "k": "Кир"}
SAY_COLORS = {"Тим": "#9070C0", "Кир": "#F2D24A"}
VOICES = {
    "n": {"voice_id": "Russian_BrightHeroine", "speed": 1.0, "pitch": 0},
    "t": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
    "k": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0},
}


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(VID / "voice" / f"{key}.mp3")], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def tts(lines=None, who_of=None):
    """Голоса (MiniMax, ключ MINIMAX_API_KEY). Файлы с тем же голосом и текстом не перезаписываются."""
    import sys as _sys
    _sys.path.insert(0, str(Path(__file__).resolve().parent))
    import physics_tts as PT
    lines = lines or LINES
    done_file = VID / "voice" / "_done.json"
    done = json.loads(done_file.read_text(encoding="utf-8")) if done_file.exists() else {}
    key = None
    for name, text in lines.items():
        who = (who_of or {}).get(name, name[0])
        out = VID / "voice" / f"{name}.mp3"
        stamp = f"{VOICES[who]['voice_id']}|{text}"
        if out.exists() and done.get(name) == stamp:
            continue
        key = key or PT.api_key()
        out.write_bytes(PT.synth(text, VOICES[who], key))
        done[name] = stamp
        done_file.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print("[tts]", name, out.stat().st_size, flush=True)


def say(tim, key, pause=0.4):
    """Реплика облачком над говорящим; хост ждёт длину голоса во времени игры."""
    d = vdur(key)
    ack = tim.act([{"setup": {"say": {"who": SPEAKER[key[0]], "text": LINES[key], "t": d + 1.0}}, "dur": 0.0},
                   {"wait": max(0.05, d + pause)}])
    VO.append([key, ack.get("start_frame")])
    print(f"[vo] {key} frame={ack.get('start_frame')} {d:.1f} с", flush=True)
    return ack


def mark(tim, label):
    st = tim.status()
    fr = (st.get("diag") or {}).get("frame") if isinstance(st.get("diag"), dict) else None
    MARKS.append([label, fr, time.time()])
    print(f"[mark] {label} frame={fr}", flush=True)


def cam(tim, **c):
    tim.act([{"setup": {"cam": c}}], timeout=120)


def both(fa, fb):
    """Два действия одновременно (у каждого кота свой поток)."""
    out = [None, None]
    err = []

    def ra():
        try:
            out[0] = fa()
        except Exception as e:  # noqa: BLE001
            err.append(e)

    def rb():
        try:
            out[1] = fb()
        except Exception as e:  # noqa: BLE001
            err.append(e)

    ts = [threading.Thread(target=ra), threading.Thread(target=rb)]
    for t in ts:
        t.start()
    for t in ts:
        t.join()
    if err:
        raise err[0]
    return out


KEY_F = 70


def run_down(cat, gear, elytra=False, maxt=9.0):
    """С площадки старта: вправо по склону, трамплин, полёт. С элитрами — после отрыва
    пробел (крылья) и фейерверк (F): выше и дальше, садится мягко."""
    d = {str(KEY_D): True}
    acts = [{"select": held(cat, gear)}]
    if not elytra:
        acts.append({"hold": {"keys": d}, "until": "", "max": maxt, "trace": True})
    else:
        acts += [{"hold": {"keys": d}, "until": "launch", "max": 8},
                 {"hold": {"keys": d}, "max": 0.35},
                 {"hold": {"keys": {**d, str(KEY_SPACE): True}}, "max": 0.12},
                 {"hold": {"keys": d}, "max": 0.25},
                 {"hold": {"keys": {**d, str(KEY_F): True}}, "max": 0.12},
                 # Фейерверк уносит выше башни лифта; там — разворот (A) и пике (S) в котлован.
                 {"hold": {"keys": d}, "max": 0.8},
                 {"hold": {"keys": {"65": True, "83": True}}, "until": "ground", "max": 14, "trace": True}]
    return cat.act(acts, timeout=600)


# Прокат выдаёт снаряжение на срок прокатной копией (docs/ski.md): в рюкзаке — она.
RENT = {I["SLED"]: I["RENT_SLED"], I["SKIS"]: I["RENT_SKIS"], I["SNOWBOARD"]: I["RENT_SNOWBOARD"]}


def held(cat, gear):
    """Что брать в руку вместо gear: прокатную копию, если она в рюкзаке."""
    have = {int(s.get("item", 0)) for s in cat.status().get("inv", {}).get("slots", [])}
    return RENT[gear] if RENT.get(gear) in have else gear


def rent(cat, gear, side=-1):
    """Прокат: ПКМ — пока не выбрано нужное, E — взять за рыбок. Ничей прокат первое E
    занимает (хозяин берёт бесплатно), поэтому без снаряжения жмём E ещё раз."""
    check(cat, cat.act([{"goto": [RENTAL[0] + side, RENTAL[1]], "sprint": False}]), f"{cat.nick}: к прокату")
    for _ in range(4):
        ms = [m for m in cat.status().get("machines", []) if m.get("kind") == "SkiRental"]
        if ms and int(ms[0].get("gear", -1)) == gear:
            break
        cat.act([{"turn": list(RENTAL)}, {"wait": 0.5}])
    check(cat, cat.act([{"use": list(RENTAL)}, {"wait": 1.2}]), f"{cat.nick}: напрокат {gear}")
    if held(cat, gear) != RENT[gear]:
        check(cat, cat.act([{"use": list(RENTAL)}, {"wait": 1.2}]), f"{cat.nick}: напрокат {gear} (прокат занят)")
    if held(cat, gear) != RENT[gear]:
        raise RuntimeError(f"{cat.nick}: прокат не выдал {gear}")


def phase_show(tim, kira):
    # 1. Вход: оба на перроне у Мурграда, прокат. Гондолу — вниз, к перрону.
    tim.act([{"setup": {"teleport": [["Тим", *stand(451, LEDGE_ROW)], ["Кир", *stand(447, LEDGE_ROW)]],
                        "time": 0.31, "freeze": True, "reveal": REVEAL, "fog": False, "quiet_card": True,
                        "rested": True, "say_colors": SAY_COLORS,
                        "cam": {"at": [449 * 16, 36 * 16], "zoom": 2.2, "smooth": 4}}}])
    tim.act([{"setup": {"skills": {"hp": 3, "dig": 3}}}])
    kira.act([{"setup": {"skills": {"hp": 0, "dig": 3}}}])
    tim.act([{"wait": 1.0}, {"use": list(P_A)}])   # позвать гондолу к перрону
    mark(tim, "прокат")
    say(tim, "k01", pause=0.2)
    rent(kira, I["SLED"], -1)
    say(tim, "t01", pause=0.2)
    rent(tim, I["SKIS"], 1)
    # 2. Подъём: оба в гондолу у перрона, наверх, выход у площадки старта.
    mark(tim, "гондола вверх")
    cam(tim, follow="Тим", zoom=2.0, smooth=4)
    both(lambda: check(kira, kira.act([{"board": list(P_A), "max": 90}]), "Кир: сел"),
         lambda: check(tim, tim.act([{"wait": 0.8}, {"board": list(P_A), "max": 90}]), "Тим: сел"))
    both(lambda: check(kira, kira.act([{"ride": list(P_B), "max": 60}, {"goto": [449, 25], "sprint": False}]), "Кир: наверху"),
         lambda: check(tim, tim.act([{"ride": list(P_B), "max": 60}, {"goto": [451, 25], "sprint": False}]), "Тим: наверху"))
    say(tim, "k02", pause=0.3)
    # 3. Автоматика: Тим включает рычаг — огонёк светит в опору, гондола ходит сама.
    mark(tim, "рычаг")
    say(tim, "t02", pause=0.0)
    check(tim, tim.act([{"goto": [LEVER[0] + 1, 25], "sprint": False}, {"use": list(LEVER)}, {"wait": 2.0}]), "Тим: рычаг")
    tim.act([{"goto": [452, 25], "sprint": False}])
    # 4. Кир на санках: без прокачки здоровья — посадка на ровное больно, могилка.
    say(tim, "k03", pause=0.0)
    mark(tim, "Кир едет")
    cam(tim, follow="Кир", zoom=2.0, smooth=5)
    ack_k = run_down(kira, I["SLED"])
    print("[kira] заезд:", ack_k.get("status", {}).get("player"), flush=True)
    time.sleep(1.0)
    RESULT["kir_sled"] = tim.status().get("cable", {})
    print("[табло]", RESULT["kir_sled"].get("rec_last"), flush=True)
    tim.act([{"wait": 4.0}])
    mark(tim, "табло после Кира")
    cam(tim, at=[(SCOREBOARD[0] + 6) * 16, 52 * 16], zoom=2.2, smooth=3)
    tim.act([{"wait": 3.0}])
    # 5. Тим на лыжах: здоровье прокачано — выжил, рекорд на табло.
    cam(tim, follow="Тим", zoom=2.0, smooth=5)
    tim.act([{"goto": [450, 25], "sprint": False}])
    mark(tim, "Тим едет")
    say(tim, "t03", pause=0.1)
    ack_t = run_down(tim, I["SKIS"])
    print("[tim] заезд:", ack_t.get("status", {}).get("player"), flush=True)
    cam(tim, at=[(SCOREBOARD[0] + 8) * 16, 52 * 16], zoom=2.2, smooth=3)
    mark(tim, "рекорд Тима")
    tim.act([{"wait": 5.0}])
    RESULT["tim_skis"] = tim.status().get("cable", {})
    print("[табло]", {k: RESULT["tim_skis"].get(k) for k in ("rec_jump", "rec_speed", "rec_last")}, flush=True)
    # 6. Кир вернулся (после могилки) — сноуборд и элитры: улетает и садится мягко.
    deadline = time.time() + 120
    while kira.status().get("diag", {}).get("dead") and time.time() < deadline:
        time.sleep(1.0)
    tim.act([{"setup": {"teleport": [["Кир", *stand(448, LEDGE_ROW)]],
                        "give": [["Кир", I["ELYTRA"], 1], ["Кир", I["FIREWORK"], 3]]}}])
    kira.act([{"wait": 1.0}])
    mark(tim, "Кир снова")
    cam(tim, follow="Кир", zoom=2.2, smooth=5)
    say(tim, "k04", pause=0.2)
    rent(kira, I["SNOWBOARD"], -1)
    check(kira, kira.act([{"board": list(P_A), "max": 120}, {"ride": list(P_B), "max": 90},
                          {"goto": [450, 25], "sprint": False}]), "Кир: наверх")
    mark(tim, "Кир летит")
    ack_k2 = run_down(kira, I["SNOWBOARD"], elytra=True)
    print("[kira] полёт:", ack_k2.get("status", {}).get("player"), flush=True)
    kira.act([{"wait": 2.0}])
    # 7. Финал: оба у табло, общий план курорта, гондола ходит сама.
    mark(tim, "финал")
    # Тим у края кадра на общем плане — его облачко резалось бы: реплика крупно, потом общий план.
    cam(tim, follow="Тим", zoom=2.2, smooth=4)
    tim.act([{"wait": 1.5}])
    say(tim, "t04", pause=0.6)
    cam(tim, **CAM_WIDE)
    tim.act([{"wait": 4.0}])
    RESULT["final"] = tim.status().get("cable", {})
    mark(tim, "конец")


# ------------------------------------------------------------------ ЗАПУСК
BASE = ROOT / ".work" / "resort"
RAW = ROOT / "videos" / "ski-resort" / "raw"


def launch(load=None, movie=None, fps=30, port=24813):
    """Хост Тим (снежный мир сида 31337 или сохранение load) и клиент Кир. С movie хост
    пишет видео, клиент идёт с ним кадр в кадр (--clock-out / --clock-in)."""
    tim = Cat("tim", "Тим", BASE / "tim", "host")
    kira = Cat("kira", "Кир", BASE / "kira", "client")
    clock = BASE / "clock.txt"
    if clock.exists():
        clock.unlink()
    # Съёмка длиннее срока проката по умолчанию (10 минут) — берём с запасом.
    args = [f"--port={port}", "--look=73", "--biome=snow", "--seed=31337", "--real-files", "--rent-time=120"]
    if load:
        args.append(f"--mp-load={load}")
    tim.start(args, {"APPDATA": str(BASE / "app_tim")}, movie=movie, fps=fps,
              clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 120 and not (tim.io / "lobby.json").exists():
        time.sleep(0.5)
    kira.start([f"--port={port}", "--look=67", "--real-files"], {"APPDATA": str(BASE / "app_kira")},
               fps=fps, clock_in=clock if movie else None)
    tim.wait_ready(300)
    kira.wait_ready(300)
    return tim, kira


def run_part(take, part, mode):
    """build — стройка с пустой долины (запись 15 к/с, потом таймлапс); show — шоу на
    готовом курорте (30 к/с). Метки кадров — в raw/<take>_<part>_marks.json."""
    RAW.mkdir(parents=True, exist_ok=True)
    movie = RAW / f"{take}_{part}.avi" if mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    MARKS.clear()
    VO.clear()
    RESULT.clear()
    state = {"take": take, "part": part}
    tim, kira = launch(load=None if part == "build" else "resort_movie_built", movie=movie,
                       fps=15 if part == "build" else 30)
    try:
        mark(tim, "старт")
        if part == "build":
            probe = phase_setup(tim, kira)
            tim.act([{"hud": False}, {"wait": 3.0}])
            mark(tim, "стройка")
            state["build_errors"] = phase_build(tim, kira, probe)
            mark(tim, "стройка готова")
            tim.act([{"wait": 4.0}, {"setup": {"save": "resort_movie_built"}}])
            mark(tim, "сохранено")
        else:
            tim.act([{"hud": False}])
            phase_show(tim, kira)
            tim.act([{"setup": {"save": "ski_resort"}}])
        state["ok"] = not state.get("build_errors")
    finally:
        state["marks"] = list(MARKS)
        state["vo"] = list(VO)
        state["result"] = dict(RESULT)
        (RAW / f"{take}_{part}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1),
                                                       encoding="utf-8")
        for c in (kira, tim):
            c.quit()
    return state


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="take1")
    ap.add_argument("--part", choices=["build", "show", "all"], default="all")
    ap.add_argument("--tts", action="store_true", help="только голоса реплик (MiniMax)")
    a = ap.parse_args()
    if a.tts:
        tts()
        return
    parts = ["build", "show"] if a.part == "all" else [a.part]
    for p in parts:
        st = run_part(a.take, p, a.mode)
        print(p, "ok" if st.get("ok") else f"ошибки: {st.get('build_errors')}", flush=True)
        if not st.get("ok"):
            break


if __name__ == "__main__":
    main()
