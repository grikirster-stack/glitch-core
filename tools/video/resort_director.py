"""Съёмка «Горнолыжный курорт»: два котика по сети строят курорт в снежном мире.

Режиссёр управляет двумя процессами tools/llm_play.gd (хост Тим и клиент Кира) через
файловый протокол (docs/llm-agent.md) и макросы харнесса: копать, ставить, строить
столбом, лепить шейпером, ехать, прыгать. Хост пишет видео Movie Maker; клиент без окна
держит тот же темп (--throttle), чтобы часы игры у обоих шли одинаково.

    python tools/video/resort_director.py --mode fast      # проверка без записи
    python tools/video/resort_director.py --mode movie     # запись take.avi у хоста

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
    body = src[src.index(f"enum {name} {{"):]
    body = body[:body.index("}")]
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

    def start(self, args, env, movie=None, fps=30, throttle=0, res="1280x720"):
        if self.io.exists():
            shutil.rmtree(self.io, ignore_errors=True)
        self.io.mkdir(parents=True)
        cmd = [str(GODOT), "--path", str(ROOT), "--audio-driver", "Dummy"]
        if movie:
            cmd += ["--rendering-method", "gl_compatibility", "--resolution", res,
                    "--write-movie", str(movie), "--fixed-fps", str(fps)]
        else:
            cmd += ["--headless"]
            if throttle:
                cmd += ["--fixed-fps", str(fps)]
        cmd += ["--script", "res://tools/llm_play.gd", "--", f"--mp={self.role}", f"--nick={self.nick}",
                f"--io={self.io.as_posix()}", f"--res={res}"] + args
        if throttle:
            cmd.append(f"--throttle={throttle}")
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
                time.sleep(0.2)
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
# Платформа старта (ряд 26) на столбе x=453; склон ◣ (454..463, 26..35) на опорах 458 и 462;
# выкат (ряд 36, x 464..471) на опорах 466 и 471; трамплин ◢ (470,35), (471,34); край — x=472.
# Площадка приземления — котлован x 485..511, дно — ряд 58. Канатка: P1 (485,57) — лифт по
# столбцу 485 — P2 (485,25) у столба x=486 — P3 (453,25) на платформе. Прокат и табло — внизу.
PLATFORM_ROW = 26
SLOPE = [(454 + i, 26 + i) for i in range(10)]
RUNOUT = [(x, 36) for x in range(464, 472)]
KICKER = [(470, 35), (471, 34)]
PIT_X = range(485, 512)
PIT_FLOOR = 58
P1, P2, P3 = (485, 57), (485, 25), (453, 25)
RENTAL, BOARD = (489, 57), (493, 57)
EMBER, LEVER = (447, 25), (449, 25)


def surface(cat, x0, x1):
    """Верх земли по столбцам — из статуса (tiles вокруг) нет; берём из таблицы рельефа."""
    return None


def pit_cells(world_top):
    cells = []
    for r in range(min(world_top.values()), PIT_FLOOR):
        for x in PIT_X:
            if r >= world_top.get(x, 99):
                cells.append([x, r])
    return cells
