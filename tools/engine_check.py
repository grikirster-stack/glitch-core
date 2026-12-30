#!/usr/bin/env python3
"""Сверка ядра на Rust с игрой на Godot (ADR-037) — та же команда у себя и в CI.

    python3 -B tools/engine_check.py              # все системы и тесты Cargo
    python3 -B tools/engine_check.py terrain      # одна система, без тестов Cargo
    python3 -B tools/engine_check.py --part 1/5   # одна часть (так в CI): первая — это тесты Cargo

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
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENGINE = ROOT / "engine"
TARGET = ENGINE / "target"
REFERENCE = "_reference.gd"
VERIFY = "verify_"
# Инструмент, который оборвался до quit(), сам не закроется: столько кадров и секунд ему хватит.
QUIT_AFTER = "600"
TIMEOUT = 420
# Тесты Cargo сперва собираются. Медленной машине CI не хватало то 420 с (27.12.2026), то 660 — рядом
# с системами (28.12.2026) и уже без них (29.12.2026), хотя все дошедшие тесты были зелёные. Больше некуда:
# шагу CI отведено 13 минут.
TESTS_TIMEOUT = 760
# Тесты считают целые миры. С оптимизацией сборка идёт на три минуты дольше, зато сами тесты — на пять
# быстрее (замер в CI 29.12.2026: 274 + 171 с вместо 92 + 450). Проверки переполнения остаются.
TESTS_OPT_LEVEL = ("CARGO_PROFILE_DEV_OPT_LEVEL", "1")
IN_CI = os.environ.get("GITHUB_ACTIONS") == "true"
# Сколько систем сверять разом: Godot считает в один поток, и по очереди они идут девять минут.
# В CI заняты все ядра, у себя — половина: рядом ещё работают.
JOBS = max(1, (os.cpu_count() or 1) // (1 if IN_CI else 2))
# Сколько секунд идёт система в CI вместе со своей проверкой (замер 28.12.2026). Если делить не по
# времени, а по списку, долгие попадают в одну часть.
SECONDS = {
    130: "phantom raid fair load",
    105: "mates rooms mail fish farm_board flask rest keeper",
    80: "potion blast kitten toy worm clockwork farm_goal splash cabin paw pack",
    68: "folk birds paws siege crater mur graves rainbow stall ninja play wild",
    50: "wings scheme ski terminal work cable now hero knock voyage registry climb strange away",
}
# Остальные — короткие.
USUAL = 16
PRINTING = threading.Lock()


def systems() -> dict[str, tuple[bool, bool]]:
    """Имя системы → (есть выгрузка из Godot, есть проверка на Rust)."""
    asked = {p.name.removesuffix(REFERENCE) for p in (ROOT / "tools").glob("*" + REFERENCE)}
    checked = {p.stem.removeprefix(VERIFY) for p in (ENGINE / "examples").glob(VERIFY + "*.rs")}
    return {name: (name in asked, name in checked) for name in sorted(asked | checked)}


def run(title: str, *command: str, data: str = "", limit: int = TIMEOUT) -> str:
    """Запустить команду из корня. Пустая строка — всё хорошо, иначе — что не так.

    Вывод печатается одним куском, когда команда закончилась: рядом идут другие, и строки
    перемешались бы. Папка data — свои «данные игрока» для Godot.
    """
    env = dict(os.environ, XDG_DATA_HOME=data, APPDATA=data) if data else None
    started = time.monotonic()
    # Через файл, а не через трубу: снятый по времени Godot трубу не закрывает, и мы ждали бы его.
    with tempfile.TemporaryFile() as journal:
        try:
            code = subprocess.run(
                command, cwd=ROOT, timeout=limit, env=env, stdout=journal, stderr=subprocess.STDOUT
            ).returncode
            trouble = f"{title} — код {code}" if code else ""
        except subprocess.TimeoutExpired:
            trouble = f"{title} — не закончилось за {limit} с"
        except FileNotFoundError:
            trouble = f"{title} — не найдена команда {command[0]}"
        spent = time.monotonic() - started
        journal.seek(0)
        output = journal.read().decode("utf-8", errors="replace").rstrip()
    with PRINTING:
        print(f"::group::{title}" if IN_CI else f"== {title}")
        print(output)
        if IN_CI:
            print("::endgroup::")
        print(f"{'ПРОВАЛ' if trouble else 'ok'}  {title}, {spent:.1f} с", flush=True)
    return trouble


def cargo(action: str, *arguments: str) -> tuple[str, ...]:
    program = os.environ.get("CARGO", "cargo")
    return (program, action, "--manifest-path", str(ENGINE / "Cargo.toml"), "--locked", "--offline", *arguments)


def check(name: str, asked: bool, checked: bool, data: str) -> str:
    """Сверить одну систему: сперва ответы игры, потом Rust. Пустая строка — совпали."""
    answers = TARGET / f"{name}.bin"
    # Файл прошлого прогона не должен сойти за ответ сегодняшней игры.
    answers.unlink(missing_ok=True)
    if asked:
        script = f"res://tools/{name}{REFERENCE}"
        ci_tool = str(ROOT / "tools" / "ci_tool.py")
        command = (sys.executable, "-B", ci_tool, script, "--quit-after", QUIT_AFTER)
        trouble = run(f"{name}: ответы Godot", *command, data=data)
        if trouble:
            return trouble
    if answers.exists() != checked:
        return (
            f"{name}: нет engine/examples/{VERIFY}{name}.rs — файл из Godot никто не проверил"
            if answers.exists()
            else f"{name}: Godot не записал engine/target/{name}.bin"
        )
    if checked:
        return run(f"{name}: проверка Rust", *cargo("run", "--release", "--example", VERIFY + name, "--", str(answers)))
    return ""


def share(names: list[str], part: int, parts: int) -> list[str]:
    """Системы этой части: каждая, начиная с долгих, идёт туда, где пока меньше всего работы.

    Первой части систем не достаётся: тесты Cargo занимают все ядра сами.
    """
    if parts == 1:
        return names
    seconds = {name: spent for spent, group in SECONDS.items() for name in group.split()}
    loads = [0] * (parts - 1)
    mine = []
    for name in sorted(names, key=lambda name: -seconds.get(name, USUAL)):
        lightest = loads.index(min(loads))
        loads[lightest] += seconds.get(name, USUAL)
        if lightest == part - 2:
            mine.append(name)
    return mine


def main(argv: list[str]) -> int:
    known = systems()
    part, parts = 1, 1
    if argv[:1] == ["--part"]:
        part, parts = map(int, argv[1].split("/"))
        argv = argv[2:]
    unknown = [name for name in argv if name not in known]
    if unknown:
        print(f"Нет такой системы: {', '.join(unknown)}. Есть: {', '.join(known)}")
        return 2
    chosen = argv or share(list(known), part, parts)
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as data, ThreadPoolExecutor(JOBS) as pool:
        jobs = []
        if not argv and part == 1:
            # Упал один набор — остальные всё равно пройдут: за прогон видно все поломки, а не первую.
            tests = cargo("test", "--workspace", "--no-fail-fast")
            os.environ.setdefault(*TESTS_OPT_LEVEL)
            jobs.append(pool.submit(run, "Тесты Cargo", *tests, limit=TESTS_TIMEOUT))
        jobs += [pool.submit(check, name, *known[name], str(Path(data) / name)) for name in chosen]
        troubles = [trouble for trouble in (job.result() for job in jobs) if trouble]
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
