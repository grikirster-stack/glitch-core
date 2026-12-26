#!/usr/bin/env python3
"""Сколько кода движок собирает до первого кадра меню (docs/adr/0040-light-start.md, #1516).

    python3 -B tools/boot_weight.py                # вес меню; красный код — тяжелее предела
    python3 -B tools/boot_weight.py --list         # все файлы меню, тяжёлые первыми
    python3 -B tools/boot_weight.py --why brew.gd  # через кого файл попал к меню

Игра открывается с меню, остальное догружается, пока меню на экране (scripts/core/late.gd). Держится
это на том, что меню и общие скрипты не упоминают игру: движок собирает скрипт вместе со всеми, кого
тот упоминает, — по имени класса или автозагрузки, через preload или extends. Одно слово «Player» в
main_menu.gd — и к первому кадру снова собирается почти вся игра. Само это не всплывёт: всё работает
как раньше, только меню открывается на десять секунд дольше.

Движок не нужен: упоминания ищутся в тексте скриптов.
"""

from __future__ import annotations

import re
import sys
from functools import cache
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LATE = "scripts/core/late.gd"
START = "scripts/core/start_tree.gd"

# Предел веса меню, КБ кода без комментариев. Меню подросло само — предел можно поднять; потянуло
# за собой игру — вес прыгает в разы, и лечить надо упоминание (совет — в выводе).
LIMIT_KB = 900
# Файл, который упоминает не больше стольких тяжёлых, — ещё дорога к игре, а не сама игра.
FEW = 5

TEXT = r'"""(?:.|\n)*?"""|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\''
TEXTS = re.compile(TEXT)
COMMENTS = re.compile(rf"({TEXT})|#[^\n]*")
WORDS = re.compile(r"(?<![\w.$])[A-Z]\w*")
PATHS = re.compile(r'(?:\bpreload\(|\bextends |\bpath=)"res://([^"]+\.(?:gd|tscn))"')


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


@cache
def code(path: str) -> str:
    """Текст файла без комментариев; строки остаются на своих местах."""
    return COMMENTS.sub(lambda m: m[1] or "", read(path))


def kb(paths) -> float:
    return sum(len(code(p).encode()) for p in paths if p.endswith(".gd")) / 1024


@cache
def classes() -> dict[str, str]:
    """Имя класса (class_name) → файл."""
    files = [p.relative_to(ROOT).as_posix() for d in ("scripts", "tools") for p in (ROOT / d).rglob("*.gd")]
    return {m[1]: p for p in files if (m := re.search(r"^class_name (\w+)", read(p), re.M))}


def autoloads() -> dict[str, str]:
    """Имя автозагрузки → файл, в порядке project.godot."""
    section = read("project.godot").split("[autoload]")[1].split("\n[")[0]
    return dict(re.findall(r'^(\w+)="\*?res://([^"]+)"', section, re.M))


def late_table(name: str) -> dict[str, str]:
    """Словарь «имя → файл» из late.gd."""
    body = re.search(rf"^const {name}\b.*?^\}}", read(LATE), re.S | re.M)[0]
    return dict(re.findall(r'"(\w+)": "res://([^"]+)"', body))


class Weight:
    """Кто кого тянет за собой, когда автозагрузки начинают с файлов starts."""

    def __init__(self, starts: dict[str, str]) -> None:
        self.names = {**classes(), **starts}
        self.links: dict[str, dict[str, tuple[int, str]]] = {}
        self.pulls: dict[str, dict[str, str]] = {}

    def mentions(self, path: str) -> dict[str, tuple[int, str]]:
        """Кого упоминает path: файл → (строка, слово)."""
        if path not in self.links:
            text = code(path)
            hits = [(m.start(1), m[1], m[1]) for m in PATHS.finditer(text)]
            if path.endswith(".gd"):
                bare = TEXTS.sub(lambda m: re.sub(r"[^\n]", " ", m[0]), text)
                hits += [(m.start(), m[0], self.names[m[0]]) for m in WORDS.finditer(bare) if m[0] in self.names]
            self.links[path] = found = {}
            for at, word, target in sorted(hits):
                if target != path:
                    found.setdefault(target, (text.count("\n", 0, at) + 1, word))
        return self.links[path]

    def pull(self, *roots: str) -> dict[str, str]:
        """Всё, что соберётся вместе с roots: файл → кто его привёл."""
        key = " ".join(roots)
        if key not in self.pulls:
            self.pulls[key] = came = dict.fromkeys(roots, "")
            queue = list(roots)
            for path in queue:
                fresh = [t for t in self.mentions(path) if t not in came]
                came.update(dict.fromkeys(fresh, path))
                queue += fresh
        return self.pulls[key]

    def heavy(self, path: str) -> list[str]:
        """Те, кого упоминает path и кто один тяжелее предела."""
        return [t for t in self.mentions(path) if kb(self.pull(t)) > LIMIT_KB]

    def gates(self, roots: list[str]) -> list[str]:
        """Где кончается дорога и начинается сама игра: первые файлы, за которыми она вся."""
        queue = [r for r in roots if kb(self.pull(r)) > LIMIT_KB]
        found = []
        for path in queue:
            if len(self.heavy(path)) > FEW:
                found.append(path)
            else:
                queue += [t for t in self.heavy(path) if t not in queue]
        return found

    def road(self, path: str, came: dict[str, str]) -> str:
        """Дорога от запуска к файлу: кто, в какой строке и каким словом его привёл."""
        steps = []
        while came[path]:
            line, word = self.mentions(came[path])[path]
            steps.append(f"{came[path]}:{line} упоминает {word}")
            path = came[path]
        return "\n    ".join(reversed(steps)) or f"{path} стоит в project.godot"


def broken_tables(real: dict[str, str], light: dict[str, str], late: dict[str, str]) -> list[str]:
    """Что в таблицах late.gd указывает не туда."""
    wrong = [f"LIGHT: автозагрузки {t} нет в project.godot" for t in light if t not in real]
    wrong += [f"нет файла {p}" for p in [*light.values(), *late.values()] if not (ROOT / p).exists()]
    wrong += [f"CLASSES: {t} — не класс из {p}" for t, p in late.items() if classes().get(t) != p]
    if not wrong and [t for t in real if t in light] != list(light):
        wrong.append("LIGHT: порядок не как в project.godot — автозагрузки проснутся не по очереди")
    for title, path in light.items():
        if not wrong and path.endswith("_light.gd") and path not in code(real[title]).split("\n\n")[0]:
            wrong.append(f"{real[title]} не продолжает {path}: проснётся без того, что меню уже поменяло")
    return wrong


def main(argv: list[str]) -> int:
    real, light = autoloads(), late_table("LIGHT")
    wrong = broken_tables(real, light, late_table("CLASSES"))
    if wrong:
        print(f"{LATE}:", *wrong, sep="\n  ")
        return 1
    menu = Weight({**real, **light})
    scene = dict(re.findall(r'const (\w+)_SCENE: String = "res://([^"]+)"', read(START)))
    roots = [START, *{**real, **light}.values(), scene["START"], scene["MENU"]]
    came = menu.pull(*roots)
    files = [p for p in came if p.endswith(".gd")]
    if "--why" in argv:
        found = [p for p in files if p.endswith(argv[-1])]
        print("\n".join(f"{p}\n    {menu.road(p, came)}" for p in found) or f"{argv[-1]} к меню не попадает")
        return 0
    if "--list" in argv:
        for path in sorted(files, key=lambda p: -kb([p])):
            print(f"{kb([path]):7.1f} КБ  {path}")
    game = Weight(real).pull(*real.values(), scene["MENU"], scene["GAME"])
    print(f"К первому кадру меню собирается {len(files)} файлов, {kb(files):.0f} КБ кода (предел {LIMIT_KB});"
          f" вся игра — {len([p for p in game if p.endswith('.gd')])} файлов, {kb(game):.0f} КБ.")
    if kb(files) <= LIMIT_KB:
        return 0
    print("Меню стало тяжелее предела — игра будет открываться дольше.")
    gates = menu.gates(roots)
    for path in gates:
        print(f"  Игру потянул {path}:\n    {menu.road(path, came)}")
    if gates:
        print("Меню — без упоминаний игры: её классы звать через Late.of(), общее вынести в лёгкий файл")
        print("(docs/adr/0040-light-start.md).")
    else:
        print("Игры среди этих файлов нет, меню подросло само: посмотреть --list и поднять LIMIT_KB.")
    return 1


if __name__ == "__main__":
    # Журнал CI и консоль Windows: русские строки — как есть.
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main(sys.argv[1:]))
