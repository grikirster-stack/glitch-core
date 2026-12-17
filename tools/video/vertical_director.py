"""Режиссёр вертикальных историй KirBorgG: пилот 01 (docs/video_instagram_shorts.md).

    python3 tools/video/vertical_director.py recon                  # карта площадки
    python3 tools/video/vertical_director.py v01 --mode fast        # репетиция без записи
    python3 tools/video/vertical_director.py v01 --mode movie --take a1

Коды V01–V06 не входят в EPISODES старых серий: здесь свой режиссёр поверх тех же частей
(tools/video/physics_director.py — Cat.act, cam, probe, метки; tools/llm_play.gd — ЛЛМ-игрок).
Хост — Кир: его кадр пишет Movie Maker (540×960, 30 к/с), он открывает окно пульта и жмёт кнопки,
как игрок. Клиент — Тим, без окна, идёт с хостом кадр в кадр. Хост запущен через адаптер
tools/video/vertical_play.gd: он кладёт мячик в клетку (декорация) и отвечает, где
мячики и какой счёт у ворот. Удар, полёт, гол и отказ «нет мячика» делает игра.

Запись: videos/kirborgg_vertical/pilot01/<код>/raw/<дубль>.avi и <дубль>_marks.json — кадры сцен,
камера (для разметки клеток в монтаже), что ответила игра.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "video"))
import physics_env as ENV  # noqa: E402  (пути Godot и ffmpeg)
import physics_director as PD  # noqa: E402
import resort_director as RD  # noqa: E402

HERE = Path(__file__).resolve().parent
ADAPTER = "res://" + (HERE / "vertical_play.gd").relative_to(ROOT).as_posix()
OUT = ROOT / "videos" / "kirborgg_vertical" / "pilot01"
I, T = RD.I, RD.T
KIR, TIM = "Кир", "Тим"
FPS = 30
TILE = 16


class Cat(PD.Cat):
    """Герой-процесс: как в серии, но хост может идти через адаптер."""

    script = "res://tools/llm_play.gd"

    def start(self, args, env, movie=None, fps=30, throttle=0, res="540x960", clock_out=None, clock_in=None):
        if self.io.exists():
            shutil.rmtree(self.io, ignore_errors=True)
        self.io.mkdir(parents=True)
        cmd = [str(RD.GODOT), "--path", str(ROOT), "--audio-driver", "Dummy"]
        if movie:
            cmd += ["--rendering-method", "gl_compatibility", "--resolution", res,
                    "--write-movie", str(movie), "--fixed-fps", str(fps)]
        else:
            cmd += ["--headless"]
            if throttle or clock_in:
                cmd += ["--fixed-fps", str(fps)]
        cmd += ["--script", self.script, "--", f"--mp={self.role}", f"--nick={self.nick}",
                f"--io={self.io.as_posix()}", f"--res={res}"] + args
        if clock_out:
            cmd.append(f"--clock-out={Path(clock_out).as_posix()}")
        if clock_in:
            cmd.append(f"--clock-in={Path(clock_in).as_posix()}")
        self.log = open(self.io.parent / f"{self.name}.log", "w", encoding="utf-8", errors="replace")
        self.proc = subprocess.Popen(cmd, stdout=self.log, stderr=subprocess.STDOUT, cwd=ROOT,
                                     env={**os.environ, **env})


def launch(base, movie=None, res="540x960", port=24930, biome="meadow"):
    """Кир — хост (пишет кадр), Тим — клиент. Сохранения и профили — свои, в base (изолированно)."""
    kir = Cat("kira", KIR, base / "kira", "host")
    kir.script = ADAPTER
    tim = Cat("tim", TIM, base / "tim", "client")
    clock = base / "clock.txt"
    base.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    kir.start([f"--port={port}", "--look=67", f"--seed={PD.SEED}", f"--biome={biome}", "--real-files"],
              {"APPDATA": str(base / "app_kira"), "XDG_DATA_HOME": str(base / "app_kira")},
              movie=movie, fps=FPS, res=res, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 180 and not (kir.io / "lobby.json").exists():
        if kir.proc.poll() is not None:
            raise RuntimeError("Кир (хост) вышел при запуске — см. kira.log")
        time.sleep(0.5)
    for attempt in range(5):
        if tim.proc is not None and tim.proc.poll() is None:
            tim.proc.kill()
            time.sleep(1.0)
        tim.start([f"--port={port}", "--look=73", "--real-files"],
                  {"APPDATA": str(base / "app_tim"), "XDG_DATA_HOME": str(base / "app_tim")},
                  fps=FPS, clock_in=clock if movie else None)
        try:
            tim.wait_ready(300)
            kir.wait_ready(300)
            ok = False
            for _ in range(40):
                time.sleep(0.5)
                hs, ts = kir.status(), tim.status()
                if len((hs.get("diag") or {}).get("players", [])) >= 2 and (ts.get("game") or {}).get("time", 0) > 0:
                    ok = True
                    break
                if tim.proc.poll() is not None:
                    break
            if ok:
                break
            raise RuntimeError("Тим не в мире")
        except RuntimeError:
            if attempt == 4:
                raise
            time.sleep(2.0)
    return kir, tim


class Take:
    """Один дубль: метки кадров, журнал и ответы игры."""

    def __init__(self, code, take):
        self.code, self.take = code, take
        self.dir = OUT / code
        self.raw = self.dir / "raw"
        self.base = ROOT / ".work" / "kirborgg_vertical" / "run" / code
        self.marks, self.log, self.facts = [], [], {}

    def mark(self, host, label, ack=None):
        frame = ack["start_frame"] if ack else (host.status().get("diag") or {}).get("frame")
        self.marks.append([label, frame, round(time.time(), 2)])
        print(f"[mark] {label} frame={frame}", flush=True)
        return frame

    def note(self, *row):
        self.log.append(list(row))
        print("[log]", *row, flush=True)


def stand(x, ground):
    """Мировая точка героя, стоящего на блоке ряда ground в столбце x."""
    return [x * TILE + 8, ground * TILE - 11.5]


def recon(take):
    base = take.base.parent / "recon"
    kir, tim = launch(base)
    try:
        rect = [336, 24, 384, 46]
        rows = PD.probe(kir, rect)
        st = kir.status()
        out = {"rect": rect, "rows": rows, "names": PD.TILE_NAME, "npcs": st.get("npcs"),
               "players": (st.get("diag") or {}).get("players"),
               "plants": ((st.get("diag") or {}).get("tiles") or {}).get("plants"), "machines": st.get("machines")}
        path = HERE / "recon.json"
        path.write_text(json.dumps(out, ensure_ascii=False), encoding="utf-8")
        print("[recon]", path, flush=True)
    finally:
        for c in (tim, kir):
            c.quit()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("code")
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="a1")
    ap.add_argument("--allow-script-errors", action="store_true")
    a = ap.parse_args()
    ENV.hide_videos_from_godot()
    take = Take(a.code, a.take)
    if a.code == "recon":
        recon(take)
        return
    import vertical_scenes as SC
    scene = SC.SCENES[a.code]
    take.raw.mkdir(parents=True, exist_ok=True)
    movie = take.raw / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    res = getattr(scene, "RES", "540x960")
    kir, tim = launch(take.base, movie=movie, res=res, biome=getattr(scene, "BIOME", "meadow"))
    state = {"code": a.code, "take": a.take, "mode": a.mode, "size": [int(v) for v in res.split("x")], "fps": FPS,
             "biome": getattr(scene, "BIOME", "meadow"),
             "revision": subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True,
                                        text=True).stdout.strip()}
    params = json.loads(os.environ.get("VSCENE_ARGS", "{}") or "{}")
    state["params"] = params
    try:
        scene(take, kir, tim, **params)
        state["ok"] = True
    finally:
        for c in (tim, kir):
            c.quit()
        state.update({"marks": take.marks, "log": take.log, "facts": take.facts})
        (take.raw / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1, default=str),
                                                       encoding="utf-8")
    errors = PD.script_errors(take.base)
    for name, (count, first) in errors.items():
        print(f"[!] {name}.log: ошибок скриптов — {count}; первая: {first}", flush=True)
    if errors and not a.allow_script_errors:
        sys.exit("дубль не засчитан: в журнале игры ошибки скриптов")


if __name__ == "__main__":
    sys.path.insert(0, str(HERE))
    main()
