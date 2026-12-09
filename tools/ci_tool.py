#!/usr/bin/env python3
"""Запуск инструмента Godot (--script) так, чтобы ошибка скрипта роняла шаг CI.

    python3 -B tools/ci_tool.py res://tools/net_test.gd
    python3 -B tools/ci_tool.py res://tools/anim_test.gd -- --seed=31337

Инструмент сам возвращает ненулевой код, когда провалилась проверка. Но ошибку скрипта он
не видит: она обрывает функцию на полуслове, проверки ниже неё не считаются, а итог остаётся
«провалов 0». Так с версии 0.47.0 по 0.52.0 tools/net_test.gd молча терял семьдесят проверок
кодека: ссылка на класс с автозагрузками не давала собрать инструмент в режиме --script.

Здесь вывод инструмента идёт в журнал как есть, а шаг красный, если инструмент вернул
ненулевой код или в выводе нашлась ошибка скрипта. Движок — из переменной GODOT или `godot`.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys

# Строки, после которых результату инструмента верить нельзя.
SCRIPT_ERRORS = re.compile(r"SCRIPT ERROR|Parse Error|Compile Error|Failed to load script")
# Сколько таких строк показать в итоге: первая обычно и есть причина.
SHOWN = 5


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    command = [os.environ.get("GODOT", "godot"), "--headless", "--path", ".", "--script", *argv]
    process = subprocess.Popen(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    broken: list[str] = []
    assert process.stdout is not None
    for line in process.stdout:
        sys.stdout.write(line)
        if SCRIPT_ERRORS.search(line):
            broken.append(line.strip())
    code = process.wait()
    sys.stdout.flush()
    if broken:
        print("")
        print(f"ОШИБКИ СКРИПТА: {len(broken)} — проверки ниже них могли не выполниться:")
        for line in broken[:SHOWN]:
            print(f"  {line}")
        return code or 1
    return code


if __name__ == "__main__":
    # Журнал CI и консоль Windows: русские строки инструмента — как есть.
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main(sys.argv[1:]))
