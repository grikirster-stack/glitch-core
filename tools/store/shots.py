#!/usr/bin/env python3
"""Кадры карточки магазина — все одной командой (docs/adr/0017-store-card-and-money.md, § 3.5).

    python3 tools/store/shots.py                  # четыре кадра в store/ru/shots/
    python3 tools/store/shots.py light coop       # переснять только эти
    python3 tools/store/shots.py --out _shots     # в другую папку: посмотреть, не трогая карточку

Кадр снимает tools/store_shot.gd: один запуск игры — один кадр, у каждого свой мир и свои флаги.
Без окна игра не рисует, поэтому она идёт с окном за краем экрана и выходит сама. Движок — из
переменной GODOT или `godot`. Снятый файл тут же сверяется с пределами магазина (card.py): PNG
1920×1080 не тяжелее 2 МБ. Что на кадре — смотрят глазами: видно ли, что это за игра, и не
закрывает ли раскладка телефона главное.
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import card

ROOT = card.ROOT
TOOL = "res://tools/store_shot.gd"
SIZE = card.SHOT_SIZES[0]
# Вид кадра: файл (номер задаёт порядок в карточке) и флаги игры, с которыми он снимается.
# Те же виды и файлы — в tools/store_shot.gd (FILES); расхождение ловит test_shots.py.
VIEWS = {
    "murgrad": ("01_murgrad.png", ("--seed=31337",)),
    "light": ("02_light.png", ("--seed=31337",)),
    "story": ("03_story.png", ("--mission=postcard",)),
    "coop": ("04_coop.png", ("--seed=31337",)),
}
# Сколько ждём один кадр, с: сам инструмент выходит не позже чем через минуту.
TIMEOUT = 180
# Строки, после которых кадру верить нельзя (как в tools/ci_tool.py).
SCRIPT_ERRORS = re.compile(r"SCRIPT ERROR|Parse Error|Compile Error|Failed to load script")
# Сколько последних строк вывода игры показать, когда кадр не вышел.
SHOWN = 12


def command(view: str, out: Path, language: str, engine: str) -> list[str]:
    """Запуск игры для одного кадра: окно 1920×1080 за краем экрана, без звука."""
    _name, flags = VIEWS[view]
    game = ["--touch", *flags, f"--view={view}", f"--out={out.as_posix()}"]
    if language != "ru":
        game.append(f"--lang={language}")
    return [
        engine, "--path", str(ROOT), "--audio-driver", "Dummy", "--windowed",
        "--position", "-10000,-10000", "--resolution", f"{SIZE[0]}x{SIZE[1]}",
        "--script", TOOL, "--", *game,
    ]


def problem_of(path: Path) -> str:
    """Что не так со снятым кадром; пустая строка — он годится."""
    if not path.is_file():
        return "игра вышла, а кадр не записан"
    size = card.png_size(path)
    if size is None:
        return "это не PNG"
    if size != SIZE:
        return f"{size[0]}×{size[1]}, а нужно {SIZE[0]}×{SIZE[1]}"
    if path.stat().st_size > card.SHOT_BYTES:
        return f"{path.stat().st_size // 1024} КБ, а нужно не больше {card.SHOT_BYTES // 1024}"
    return ""


def shoot(view: str, out: Path, language: str, engine: str, run=subprocess.run) -> str:
    """Снять один кадр в папку out. Вернуть, что пошло не так, или пустую строку.

    Игра пишет кадр во временную папку, и в out он ложится, только когда годится: неудачная
    съёмка прежний кадр карточки не портит.
    """
    name = VIEWS[view][0]
    with tempfile.TemporaryDirectory(prefix="store_shot_") as folder:
        fresh = Path(folder) / name
        try:
            done = run(command(view, Path(folder), language, engine), capture_output=True, text=True,
                       encoding="utf-8", errors="replace", timeout=TIMEOUT)
        except FileNotFoundError:
            return f"движка «{engine}» нет — путь к Godot задаёт переменная GODOT"
        except subprocess.TimeoutExpired:
            return f"игра не вышла за {TIMEOUT} с"
        lines = ((done.stdout or "") + (done.stderr or "")).splitlines()
        broken = [line.strip() for line in lines if SCRIPT_ERRORS.search(line)]
        if done.returncode != 0 or broken:
            tail = broken[:SHOWN] or [line.strip() for line in lines if line.strip()][-SHOWN:]
            return "\n    ".join([f"игра вернула код {done.returncode}", *tail])
        problem = problem_of(fresh)
        if problem:
            return problem
        out.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(fresh, out / name)
    return ""


def main(argv=None, env=None, run=subprocess.run) -> int:
    parser = argparse.ArgumentParser(description="Кадры карточки магазина.")
    parser.add_argument("views", nargs="*", metavar="вид",
                        help=f"какие кадры снять: {', '.join(VIEWS)}; без видов — все")
    parser.add_argument("--lang", default="ru", help="язык игры и карточки: кадры лягут в store/<язык>/shots")
    parser.add_argument("--out", help="папка для кадров вместо store/<язык>/shots")
    parser.add_argument("--root", default=str(ROOT), help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    unknown = [view for view in args.views if view not in VIEWS]
    if unknown:
        parser.error(f"вида «{unknown[0]}» нет — есть {', '.join(VIEWS)}")
    env = os.environ if env is None else env
    engine = env.get("GODOT", "godot")
    out = (Path(args.out) if args.out else Path(args.root) / card.STORE / args.lang / "shots").resolve()
    failed = 0
    for view in args.views or list(VIEWS):
        problem = shoot(view, out, args.lang, engine, run)
        path = out / VIEWS[view][0]
        if problem:
            failed += 1
            print(f"кадры: {view} — {problem}", file=sys.stderr)
        else:
            print(f"кадры: {view} — {path.as_posix()}, {path.stat().st_size // 1024} КБ")
    if failed:
        return 1
    print("кадры: сняты — посмотрите их глазами, потом python3 tools/store/card.py --check")
    return 0


if __name__ == "__main__":
    # Консоль Windows: русские строки — как есть.
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main())
