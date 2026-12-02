"""Съёмка «Охота на Большого червя»: Тим и Кир по сети копают шахту под лугом
у лагеря, червь приползает на шум по пласту глины, котики его побеждают и собирают
рудный клубок. Те же процессы и протокол, что у курорта (resort_director.Cat).
Реплики (LINES) — облачками над героями, как в других роликах; рассказчица — без облачка.
Голоса: python tools/video/worm_director.py --tts (MiniMax, ключ MINIMAX_API_KEY).

    python tools/video/worm_director.py --mode fast             # проверка без записи
    python tools/video/worm_director.py --mode movie --take w1  # videos/worm-hunt/raw/w1.avi

Мир — сид 31337, биом «Луг» (--biome=meadow), шахта x=291–292 от травы (ряд 48) до 74:
второй пласт глины (ряды ~69–72) — дорожка червя; глубже 25 клеток — червь появляется.
На дне — зал 8 × 3: там бой (Watch ставит метки «червь», «бой», «укус», «победа»).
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
BASE = ROOT / ".work" / "worm"
VID = ROOT / "videos" / "worm-hunt"
RAW = VID / "raw"
TIM, KIR = "Тим", "Кир"
# Реплики: n — рассказчица (без облачка), t — Тим, k — Кир (он мальчик).
LINES = {
    "n01": "Под Мурградом шуршит Большой червь. Тим и Кир идут на охоту!",
    "t01": "Червь слепой, но слышит шум — копку и бег. Света боится, а камень не грызёт.",
    "k01": "А где он живёт?",
    "t02": "Глубже двадцати пяти клеток. Копаем шахту — каждый свою половину!",
    "k02": "Глубже… ещё глубже… Тим, тут уже темно!",
    "t03": "Тихо! Шуршит справа. Он ползёт по пласту глины прямо на шум.",
    "k03": "Вот он! Розовый, в светящихся пятнышках — а рот какой большой!",
    "k04": "Ай! Он меня укусил!",
    "t04": "Держись, Кир! После трёх ударов он огрызается — отскакивай!",
    "k05": "Победа! Червь уполз в глубину и оставил рудный клубок!",
    "t05": "Уголь, медь и даже кристалл! И четыре рыбки охотникам!",
    "k06": "Домой — столбиком наверх!",
    "n02": "Червь вернётся завтра, а его тоннели останутся. Охота удалась!",
    "yt_hook": "А-а-а! Червяк атакует!",
    "yt_outro": "Червь уполз, а ты не уползай! Ставь лайк и подписывайся на канал Кирборг — Тим и Кир копают ещё глубже!",
}
SPEAKER = {"n": None, "t": TIM, "k": KIR, "y": None}
VOICES = {
    "n": {"voice_id": "Russian_BrightHeroine", "speed": 1.0, "pitch": 0},
    "t": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
    "k": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0},
}
VO = []
DUR = {}


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(VID / "voice" / f"{key}.mp3")], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def tts():
    """Голоса реплик (MiniMax). Готовые файлы с тем же текстом не перезаписываются."""
    import physics_tts as PT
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


def say(tim, key, pause=0.4, block=True):
    """Реплика облачком над говорящим (рассказчица — без облачка); пауза на длину голоса."""
    d = DUR.setdefault(key, vdur(key))
    who = SPEAKER[key[0]]
    acts = []
    if who:
        acts.append({"setup": {"say": {"who": who, "text": LINES[key], "t": d + 1.0}}})
    acts.append({"wait": max(0.05, d + pause) if block else 0.05})
    ack = tim.act(acts)
    VO.append([key, ack.get("start_frame")])
    print(f"[vo] {key} frame={ack.get('start_frame')} {d:.1f} с", flush=True)
    return ack
SX = 291                 # шахта: Тим — x, Кира — x+1
TOP, BOTTOM = 48, 74     # от травы до дна
# Зал на дне, 8 × 3 (ряды 72–74): шахта посередине, Тим копает влево, Кира — вправо.
# Просторно для боя — есть куда отскочить. Копка — шум: червь слышит и ползёт.
HALL_TIM = [(x, y) for x in range(SX - 1, SX - 5, -1) for y in (74, 73, 72)]
HALL_KIRA = [(x, y) for x in range(SX + 2, SX + 4) for y in (74, 73, 72)]


def stand(x, ground_row):
    return [x * 16 + 8, ground_row * 16 - 11.5]


class Watch(threading.Thread):
    """Метки боя по статусу (файлы статуса пишутся раз в 0,4 с и во время макроса):
    «червь» — появился рядом, «бой» — дополз до котика, «укус» — первый укус Киры,
    «победа» — уполз. Кадр — по часам Тима (хост пишет запись)."""

    def __init__(self, tim, kira):
        super().__init__(daemon=True)
        self.tim, self.kira = tim, kira
        self.seen = set()
        self._halt = threading.Event()

    def _mark(self, label):
        if label not in self.seen:
            self.seen.add(label)
            RD.mark(self.tim, label)

    def run(self):
        hp0 = None
        while not self._halt.is_set():
            st = self.tim.status()
            worms = [t for t in st.get("nearby_threats", []) if t.get("kind") == "worm"]
            if worms:
                self._mark("червь")
                if worms[0].get("d", 999) < 48:
                    self._mark("бой")
            elif "червь" in self.seen and "бой" in self.seen:
                self._mark("победа")
            kst = self.kira.status()
            kw = [t for t in kst.get("nearby_threats", []) if t.get("kind") == "worm"]
            if kw and kw[0].get("d", 999) < 48:
                self._mark("бой")
            hp = (kst.get("player") or {}).get("hp")
            if hp is not None:
                if hp0 is not None and hp < hp0 - 0.5 and "червь" in self.seen:
                    self._mark("укус")
                hp0 = hp if hp0 is None else min(hp0, hp)
            time.sleep(0.25)

    def stop(self):
        self._halt.set()
        self.join(5)


def launch(movie=None, fps=30, port=24816):
    tim = RD.Cat("tim", TIM, BASE / "tim", "host")
    kira = RD.Cat("kira", KIR, BASE / "kira", "client")
    clock = BASE / "clock.txt"
    BASE.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    tim.start([f"--port={port}", "--look=73", "--seed=31337", "--biome=meadow", "--real-files"],
              {"APPDATA": str(BASE / "app_tim")}, movie=movie, fps=fps, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 120 and not (tim.io / "lobby.json").exists():
        time.sleep(0.5)
    # Хост запускает мир, когда в лобби готов клиент. Клиент мог постучаться в тот миг,
    # когда хост уже запускал мир, — тогда он слышит «хост завершил игру». Игра у хоста
    # идёт: просто входим ещё раз.
    for attempt in range(4):
        kira.start([f"--port={port}", "--look=67", "--real-files"], {"APPDATA": str(BASE / "app_kira")},
                   fps=fps, clock_in=clock if movie else None)
        try:
            kira.wait_ready(300)
            break
        except RuntimeError:
            if attempt == 3:
                raise
            time.sleep(2.0)
    tim.wait_ready(300)
    return tim, kira


def hunt(tim, kira):
    RD.mark(tim, "старт")
    tim.act([{"setup": {"time": 0.31, "freeze": True, "rested": True, "fog": False, "quiet_card": True,
                        "reveal": [220, 0, 370, 110], "clear_inv": True,
                        "give": [["*", RD.I["STONE"], 40]],
                        "teleport": [[TIM, *stand(SX - 2, TOP)], [KIR, *stand(SX - 3, TOP)]],
                        "cam": {"at": [(SX - 4) * 16, 42 * 16], "zoom": 1.8, "smooth": 4},
                        "say_colors": {TIM: "#9070C0", KIR: "#F2D24A"}}}, {"hud": False}])
    tim.act([{"setup": {"skills": {"hp": 3, "dig": 3}}}])
    kira.act([{"setup": {"skills": {"hp": 1, "dig": 3}}}])
    tim.act([{"wait": 1.0}])
    # 0. Знакомство с червём: рассказчица, Тим объясняет, Кир спрашивает.
    for key in ("n01", "t01", "k01", "t02"):
        say(tim, key)
    # 1. К месту и вниз: шахта в две клетки, каждый копает свою.
    RD.mark(tim, "к шахте")
    RD.both(lambda: RD.check(kira, kira.act([{"goto": [SX + 1, TOP - 1], "sprint": False}]), "Кир к шахте"),
            lambda: RD.check(tim, tim.act([{"wait": 0.4}, {"goto": [SX, TOP - 1], "sprint": False}]), "Тим к шахте"))
    RD.cam(tim, follow="Тим", zoom=2.2, smooth=5)
    RD.mark(tim, "шахта")
    say(tim, "k02", block=False)
    cells = lambda x: [[x, y] for y in range(TOP, BOTTOM + 1)]
    RD.both(lambda: RD.check(tim, tim.act([{"dig": cells(SX), "per": 4, "walk": False}], timeout=900), "Тим копает"),
            lambda: RD.check(kira, kira.act([{"dig": cells(SX + 1), "per": 4, "walk": False}], timeout=900), "Кир копает"))
    RD.mark(tim, "дно")
    say(tim, "t03", pause=0.2)
    # 2. Зал на дне: копают вдвоём — шум, червь слышит и ползёт. Камера — посередине
    # между червём и Тимом (оба в кадре), пока червя нет — за Тимом. Кто докопал —
    # сразу в бой: червь может приползти и раньше. Кира (Кир) ждёт, пока его укусят (драма).
    RD.cam(tim, follow="@worm|Тим", zoom=2.6, smooth=2.5)
    watch = Watch(tim, kira)
    watch.start()
    res = {}

    def ft():
        a = tim.act([{"dig": [list(c) for c in HALL_TIM], "per": 4},
                     {"fight": "worm", "max": 120}], timeout=900)
        res["tim"] = a.get("macro", [{}, {}])[-1]
        res["tim_dig"] = a.get("macro", [{}])[0]

    def fk():
        a = kira.act([{"dig": [list(c) for c in HALL_KIRA], "per": 4},
                      {"fight": "worm", "max": 120, "wait_hit": 5.0}], timeout=900)
        res["kira"] = a.get("macro", [{}, {}])[-1]
        res["kira_dig"] = a.get("macro", [{}])[0]
    RD.both(ft, fk)
    watch.stop()
    if "победа" not in watch.seen:
        RD.mark(tim, "победа")
    print("[бой]", {k: res[k] for k in ("tim", "kira") if k in res}, "здоровье Тим/Кира:",
          tim.status().get("player", {}).get("hp"), kira.status().get("player", {}).get("hp"),
          "смерти Киры:", kira.status().get("life"), flush=True)
    tim.act([{"wait": 2.5}])
    # 4. Рудный клубок: подобрать.
    at = res.get("tim", {}).get("at") or [SX + 6, BOTTOM]
    RD.cam(tim, follow="Тим", zoom=2.4, smooth=4)
    RD.both(lambda: tim.act([{"goto": [int(at[0]), BOTTOM], "max": 10, "sprint": False}, {"wait": 1.5}]),
            lambda: kira.act([{"goto": [int(at[0]) - 1, BOTTOM], "max": 10, "sprint": False}, {"wait": 1.5}]))
    RD.mark(tim, "клубок")
    say(tim, "k05")
    say(tim, "t05")
    inv = {s["name"]: s["n"] for s in tim.status().get("inv", {}).get("slots", [])}
    print("[рюкзак Тима]", inv, flush=True)
    # 5. Домой: столбом вверх по шахте.
    say(tim, "k06", pause=0.2)
    RD.mark(tim, "наверх")
    RD.both(lambda: tim.act([{"goto": [SX, BOTTOM], "sprint": False}, {"tower": BOTTOM - TOP, "item": RD.I["STONE"]}], timeout=900),
            lambda: kira.act([{"goto": [SX + 1, BOTTOM], "sprint": False},
                              {"tower": BOTTOM - TOP, "item": RD.I["STONE"]}], timeout=900))
    RD.cam(tim, at=[(SX - 4) * 16, 40 * 16], zoom=1.8, smooth=3)
    tim.act([{"wait": 1.0}])
    say(tim, "n02", pause=1.5)
    RD.mark(tim, "конец")
    return res, inv


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="w1")
    ap.add_argument("--tts", action="store_true", help="только озвучить реплики")
    a = ap.parse_args()
    if a.tts:
        tts()
        return
    RAW.mkdir(parents=True, exist_ok=True)
    movie = RAW / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    RD.MARKS.clear()
    VO.clear()
    for key in LINES:
        if not key.startswith("yt_"):
            DUR[key] = vdur(key)
    tim, kira = launch(movie=movie)
    state = {"take": a.take}
    try:
        state["fight"], state["inv"] = hunt(tim, kira)
        state["ok"] = True
    finally:
        state["marks"] = list(RD.MARKS)
        state["vo"] = list(VO)
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
        for c in (kira, tim):
            c.quit()


if __name__ == "__main__":
    main()
