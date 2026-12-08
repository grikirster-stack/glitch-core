"""Режиссёр научно-популярных серий: «Физика с котиками Мурры» (docs/video_physics/) и
«Информатика с котиками Мурры» (docs/video_informatics/).

    python3 tools/video/physics_director.py t09 --mode fast --quick   # проверка действий
    python3 tools/video/physics_director.py t09 --mode movie --take a1
    python3 tools/video/physics_director.py recon                      # карта площадки

Тим (хост, пишет видео) и Кир (клиент) по сети ставят опыт; рассказчица — без облачка.
Сцены серий — в tools/video/physics_episodes.py (информатика — informatics_episodes.py). Запись:
videos/<серия>/<ролик>/raw/<дубль>.avi и <дубль>_marks.json (кадры сцен и начала реплик) — для
physics_edit.py. Папку серии называет поле SERIES у класса ролика (physics_env.video_dir).

После дубля и после репетиции режиссёр читает журналы игры (tim.log и kira.log в рабочей папке серии).
Есть в них ошибки скриптов — дубль не засчитан: игра с такими ошибками идёт дальше, но часть её не работает.
Так бывает после слияния main с новым классом (class_name), пока не выполнен импорт:
godot --headless --path . --import. Ключ --allow-script-errors снимает запрет. Чтобы импорт шёл секунды,
режиссёр кладёт в videos/ пустой .gdignore: кадры монтажа Godot не разбирает.
"""
import argparse
import json
from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402  (подменяет пути Godot и ffmpeg)
import coop_director as CD  # noqa: E402
import resort_director as RD  # noqa: E402

ROOT, I, T = RD.ROOT, RD.I, RD.T
TIM, KIR = "Тим", "Кир"      # Кир — мальчик: ник над котиком и облачка (папка клиента — kira)
SEED = 31337
G = 41                       # ряд, по которому ходят котики справа от лагеря (пол — ряд 42)
TILE_NAME = {v: k for k, v in T.items()}


class Shoot:
    """Один дубль: метки, реплики, журнал."""

    def __init__(self, ep, quick):
        self.ep = ep
        self.vid = ENV.video_dir(ep)
        self.raw = self.vid / "raw"
        self.base = ENV.work_dir(ep)
        self.marks, self.vo, self.log, self.dur = [], [], [], {}
        self.quick = quick
        self.lines, self.speaker = {}, {}

    def load_lines(self, lines):
        """lines: {ключ: (кто, текст)}; кто — "n" (рассказчица), "t" (Тим), "k" (Кир)."""
        who = {"n": "", "t": TIM, "k": KIR}
        for key, (speaker, text) in lines.items():
            self.lines[key] = text
            self.speaker[key] = who[speaker]
            path = self.vid / "voice" / f"{key}.mp3"
            self.dur[key] = 0.3 if self.quick else ENV.duration(path)

    def mark(self, tim, label, ack=None):
        fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
        self.marks.append([label, fr, time.time()])
        print(f"[mark] {label} frame={fr}", flush=True)

    def say(self, tim, key, pause=0.4, block=True, mid=()):
        """Реплика: облачко над говорящим (у рассказчицы — без облачка) и пауза на длину голоса.
        mid — [(секунда от начала реплики, setup), …]: что сделать, пока звучит голос. Шаг без длительности
        занимает полсекунды игры, и следующие шаги съезжают; (секунда, setup, 0) — мгновенный шаг."""
        d = self.dur[key]
        acts = []
        if self.speaker[key]:
            acts.append({"setup": {"say": {"who": self.speaker[key], "text": self.lines[key], "t": d + 0.8}}})
        if not block:
            acts.append({"wait": 0.05})
        else:
            at = 0.0
            for step in sorted(mid, key=lambda m: m[0]):
                t, s = step[0], step[1]
                if t > at:
                    acts.append({"wait": t - at})
                    at = t
                if len(step) > 2:
                    acts.append({"setup": s, "dur": step[2]})
                    at += step[2]
                else:
                    acts.append({"setup": s})
            acts.append({"wait": max(0.05, d + pause - at)})
        ack = tim.act(acts)
        self.vo.append([key, ack["start_frame"]])
        print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с", flush=True)
        return ack

    def note(self, *row):
        self.log.append(list(row))
        print("[log]", *row, flush=True)


class Cat(CD.Cat):
    """Ждём ответа не дольше пяти минут: клиент изредка замирает на файле часов записи."""

    lost = False
    portrait_center = None   # столбец центра площадки в вертикальном дубле
    # В записи игра не ждёт режиссёра: пока он читает ответ и пишет следующую команду, идут кадры простоя.
    # Вертикальный дубль рисуется быстрее широкого, и при опросе раз в 0,2 с он выходил длиннее на 7–14 с.
    POLL = 0.05

    def act(self, actions, timeout=300, **extra):
        return super().act(actions, timeout=timeout, **extra)

    def soft(self, actions, timeout=40):
        """Необязательное действие (ходьба клиента): не ответил — сцена идёт дальше без него."""
        if self.lost:
            return None
        try:
            return super().act(actions, timeout=timeout)
        except RuntimeError as e:
            self.lost = True
            print(f"[!] {self.nick} не ответил ({e}) — дальше без его действий", flush=True)
            return None


def stand(x, ground=G + 1):
    return [x * 16 + 8, ground * 16 - 11.5]


def cam(tim, at=None, zoom=None, follow=None, smooth=4):
    c = {"smooth": smooth}
    if tim.portrait_center is not None and at is not None:
        # Узкий кадр: площадка по центру, облачка не режутся краем; горизонт ниже середины.
        x = at[0] if (zoom or 0) >= 4.0 else min(max(at[0], tim.portrait_center - 0.6), tim.portrait_center + 0.6)
        at = (x, at[1] - 2.0)
    if tim.portrait_center is not None and zoom is not None and zoom < 4.0:
        zoom = 3.0
    if at is not None:
        c["at"] = [at[0] * 16, at[1] * 16]
    if follow is not None:
        c["follow"] = follow
    if zoom is not None:
        c["zoom"] = zoom
    tim.act([{"setup": {"cam": c}}])


def probe(tim, rect):
    """Карта тайлов прямоугольника [x0, y0, x1, y1]: строки id."""
    ack = tim.act([{"setup": {"probe": list(rect)}}])
    return (ack.get("probe") or {}).get("rows") or []


def launch(base, movie=None, fps=30, port=24910, res="1280x720", biome="meadow"):
    tim = Cat("tim", TIM, base / "tim", "host")
    kir = Cat("kira", KIR, base / "kira", "client")
    clock = base / "clock.txt"
    base.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    tim.start([f"--port={port}", "--look=73", f"--seed={SEED}", f"--biome={biome}", "--real-files"],
              {"APPDATA": str(base / "app_tim"), "XDG_DATA_HOME": str(base / "app_tim")},
              movie=movie, fps=fps, res=res, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 120 and not (tim.io / "lobby.json").exists():
        time.sleep(0.5)
    for attempt in range(5):
        if kir.proc is not None and kir.proc.poll() is None:
            kir.proc.kill()
            time.sleep(1.0)
        kir.start([f"--port={port}", "--look=67", "--real-files"],
                  {"APPDATA": str(base / "app_kira"), "XDG_DATA_HOME": str(base / "app_kira")},
                  fps=fps, clock_in=clock if movie else None)
        try:
            kir.wait_ready(300)
            tim.wait_ready(300)
            ok = False
            for _ in range(40):
                time.sleep(0.5)
                hs, ks = tim.status(), kir.status()
                if len((hs.get("diag") or {}).get("players", [])) >= 2 and (ks.get("game") or {}).get("time", 0) > 0:
                    ok = True
                    break
                if kir.proc.poll() is not None:
                    break
            if ok:
                break
            raise RuntimeError("Кир не в мире")
        except RuntimeError:
            if attempt == 4:
                raise
            time.sleep(2.0)
    return tim, kir


def script_errors(base):
    """Ошибки скриптов в журналах игры: {имя журнала: (сколько ошибок, первая из них)}."""
    found = {}
    for name in ("tim", "kira"):
        path = base / f"{name}.log"
        if not path.is_file():
            continue
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        hits = [number for number, line in enumerate(lines) if "SCRIPT ERROR" in line]
        if hits:
            first = " ".join(part.strip() for part in lines[hits[0]:hits[0] + 2])
            found[name] = (len(hits), first)
    return found


def recon(tim, kir, rect=(330, 26, 384, 46)):
    """Карта площадки у лагеря: тайлы, постройки, герои — в .work/physics/recon.json."""
    rows = probe(tim, rect)
    st = tim.status()
    out = {"rect": list(rect), "rows": rows, "names": TILE_NAME,
           "players": (st.get("diag") or {}).get("players"), "machines": st.get("machines"),
           "npcs": st.get("npcs"), "game": st.get("game"), "plants": (st.get("diag") or {}).get("tiles", {}).get("plants")}
    path = ROOT / ".work" / "physics" / "recon.json"
    path.write_text(json.dumps(out, ensure_ascii=False), encoding="utf-8")
    print("[recon]", path, len(rows), "строк", flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("episode")
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take")
    ap.add_argument("--quick", action="store_true", help="реплики по 0,3 с — проверить действия")
    ap.add_argument("--portrait", action="store_true", help="вертикальный дубль 540×960 для Shorts")
    ap.add_argument("--allow-script-errors", action="store_true",
                    help="засчитать дубль, даже если в журнале игры есть ошибки скриптов")
    a = ap.parse_args()
    if a.take is None:
        a.take = "a1_portrait" if a.portrait else "a1"
    ENV.hide_videos_from_godot()
    if a.episode == "recon":
        base = ROOT / ".work" / "physics" / "run" / "recon"
        tim, kir = launch(base)
        try:
            recon(tim, kir)
        finally:
            for c in (kir, tim):
                c.quit()
        return
    import physics_episodes as EP
    ep = EP.EPISODES[a.episode]
    if a.episode and a.mode == "movie" or not a.quick:
        import physics_tts as TTS
        voice = ENV.video_dir(a.episode) / "voice"
        voice.mkdir(parents=True, exist_ok=True)
        names = {"n": "narrator", "t": "tim", "k": "kir"}
        spoken = getattr(ep, "TTS_TEXT", {})
        (voice / "lines.json").write_text(json.dumps(
            {k: {"voice": names[w], "text": spoken.get(k, text)} for k, (w, text) in ep.LINES.items()},
            ensure_ascii=False, indent=1), encoding="utf-8")
        TTS.main(voice, voice / "lines.json")
    shoot = Shoot(a.episode, a.quick)
    shoot.load_lines(ep.LINES)
    shoot.raw.mkdir(parents=True, exist_ok=True)
    movie = shoot.raw / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    # Мир серии: по умолчанию луг; серия может назвать свой биом полем BIOME (T14 — снег).
    tim, kir = launch(shoot.base, movie=movie, res="540x960" if a.portrait else "1280x720",
                      biome=getattr(ep, "BIOME", "meadow"))
    state = {"take": a.take, "episode": a.episode, "portrait": a.portrait}
    try:
        if a.portrait:
            tim.portrait_center = ep.CENTER
            tim.act([{"setup": {"say_style": {"cols": 18, "clamp": [0, 1]}}, "dur": 0}])
        ep.run(shoot, tim, kir)
        state["ok"] = True
    finally:
        for c in (kir, tim):
            c.quit()
        state.update({"marks": shoot.marks, "vo": shoot.vo, "dur": shoot.dur, "log": shoot.log})
        (shoot.raw / f"{a.take}_marks.json").write_text(
            json.dumps(state, ensure_ascii=False, indent=1, default=str), encoding="utf-8")
    errors = script_errors(shoot.base)
    for name, (count, first) in errors.items():
        print(f"[!] {name}.log: ошибок скриптов — {count}; первая: {first}", flush=True)
    if errors and not a.allow_script_errors:
        sys.exit("дубль не засчитан: в журнале игры ошибки скриптов. После свежего main нужен импорт: "
                 "godot --headless --path . --import")


if __name__ == "__main__":
    main()
