#!/usr/bin/env python3
"""Сверка ядра на Rust с игрой на Godot (ADR-037) — та же команда у себя и в CI.

    python3 -B tools/engine_check.py              # все системы и тесты Cargo
    python3 -B tools/engine_check.py terrain      # одна система, без тестов Cargo

Новую систему дописывать сюда не надо: её находят по именам файлов.

    tools/<система>_reference.gd           спрашивает игру и пишет engine/target/<система>.bin
                                           либо сам сверяет эталон, который лежит в репозитории
    engine/examples/verify_<система>.rs    считает то же на Rust, путь к файлу — первый аргумент

Проект к этому времени импортирован (`godot --headless --path . --import`). Godot — из
переменной GODOT или `godot`, Cargo — из CARGO или `cargo`.
"""

from __future__ import annotations

import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENGINE = ROOT / "engine"
TARGET = ENGINE / "target"
REFERENCE = "_reference.gd"
VERIFY = "verify_"
# Инструмент, который оборвался до quit(), сам не закроется: столько кадров и секунд ему хватит.
QUIT_AFTER = "600"
TIMEOUT = 420


def systems() -> dict[str, tuple[bool, bool]]:
    """Имя системы → (есть выгрузка из Godot, есть проверка на Rust)."""
    asked = {p.name.removesuffix(REFERENCE) for p in (ROOT / "tools").glob("*" + REFERENCE)}
    checked = {p.stem.removeprefix(VERIFY) for p in (ENGINE / "examples").glob(VERIFY + "*.rs")}
    return {name: (name in asked, name in checked) for name in sorted(asked | checked)}


def run(title: str, *command: str) -> str:
    """Запустить команду из корня. Пустая строка — всё хорошо, иначе — что не так."""
    grouped = os.environ.get("GITHUB_ACTIONS") == "true"
    print(f"::group::{title}" if grouped else f"== {title}", flush=True)
    started = time.monotonic()
    try:
        code = subprocess.run(command, cwd=ROOT, timeout=TIMEOUT).returncode
        trouble = f"{title} — код {code}" if code else ""
    except subprocess.TimeoutExpired:
        trouble = f"{title} — не закончилось за {TIMEOUT} с"
    except FileNotFoundError:
        trouble = f"{title} — не найдена команда {command[0]}"
    if grouped:
        print("::endgroup::")
    print(f"{'ПРОВАЛ' if trouble else 'ok'}  {title}, {time.monotonic() - started:.1f} с", flush=True)
    return trouble


def cargo(action: str, *arguments: str) -> tuple[str, ...]:
    program = os.environ.get("CARGO", "cargo")
    return (program, action, "--manifest-path", str(ENGINE / "Cargo.toml"), "--locked", "--offline", *arguments)


def main(argv: list[str]) -> int:
    known = systems()
    unknown = [name for name in argv if name not in known]
    if unknown:
        print(f"Нет такой системы: {', '.join(unknown)}. Есть: {', '.join(known)}")
        return 2
    chosen = argv or list(known)
    troubles = [] if argv else [run("Тесты Cargo", *cargo("test", "--workspace"))]
    for name in chosen:
        asked, checked = known[name]
        answers = TARGET / f"{name}.bin"
        # Файл прошлого прогона не должен сойти за ответ сегодняшней игры.
        answers.unlink(missing_ok=True)
        trouble = ""
        if asked:
            script = f"res://tools/{name}{REFERENCE}"
            ci_tool = str(ROOT / "tools" / "ci_tool.py")
            trouble = run(f"{name}: ответы Godot", sys.executable, "-B", ci_tool, script, "--quit-after", QUIT_AFTER)
        if not trouble and answers.exists() != checked:
            trouble = (
                f"{name}: нет engine/examples/{VERIFY}{name}.rs — файл из Godot никто не проверил"
                if answers.exists()
                else f"{name}: Godot не записал engine/target/{name}.bin"
            )
        if not trouble and checked:
            example = VERIFY + name
            trouble = run(f"{name}: проверка Rust", *cargo("run", "--release", "--example", example, "--", str(answers)))
        troubles.append(trouble)
    troubles = [text for text in troubles if text]
    print()
    for text in troubles:
        print(f"ПРОВАЛ: {text}")
    print(f"ИТОГ: систем {len(chosen)}, провалов {len(troubles)}")
    return 1 if troubles else 0


if __name__ == "__main__":
    # Журнал CI и консоль Windows: русские строки — как есть.
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main(sys.argv[1:]))
