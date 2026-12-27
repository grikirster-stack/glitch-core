#!/usr/bin/env python3
"""Поставить в шаблон сборки Android калитку поверхности SurfaceGate (ADR-040, § 8).

Шаблон распаковывают из шаблонов экспорта Godot на каждую сборку, поэтому наш класс живёт рядом, в
tools/release/android, а в GodotApp.java дописывается одна строка — его вызов. Место для неё не
нашлось — движок обновили: ошибка, а не молчание, иначе игра снова возвращалась бы на чёрный экран.

    python3 tools/release/android_template.py android/build
"""

from pathlib import Path
import shutil
import sys


GATE = Path(__file__).with_name("android") / "SurfaceGate.java"
SCREEN_READY = "super.onCreate(savedInstanceState);"   # экран игры создан, поверхности ещё нет
INSTALL = "SurfaceGate.install(getGodot());"


def with_gate(activity: str) -> str:
    """GodotApp.java с вызовом калитки."""
    rows = activity.splitlines(keepends=True)
    places = [index for index, row in enumerate(rows) if row.strip() == SCREEN_READY]
    if len(places) != 1:
        raise SystemExit(
            f"::error::в GodotApp.java строка «{SCREEN_READY}» нужна одна, а их {len(places)}."
            " Движок обновили? См. ADR-040, § 8")
    row = rows[places[0]]
    rows.insert(places[0] + 1, row.replace(SCREEN_READY, INSTALL))
    return "".join(rows)


def install(template: Path) -> Path:
    """Дописать шаблон, распакованный в template. Ответ — где лежит GodotApp.java."""
    found = list(template.glob("**/com/godot/game/GodotApp.java"))
    if len(found) != 1:
        raise SystemExit(f"::error::в шаблоне сборки нужен один GodotApp.java, а их {len(found)}")
    activity = found[0]
    activity.write_text(with_gate(activity.read_text(encoding="utf-8")), encoding="utf-8")
    shutil.copy(GATE, activity.parent)
    return activity


if __name__ == "__main__":
    print("Калитка поверхности:", install(Path(sys.argv[1])))
