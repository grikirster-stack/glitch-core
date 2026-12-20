#!/usr/bin/env python3
"""Замороженное сохранение старой версии для сценария save_compat.

    python tools/save_compat_fixture.py v0.95.0

Берёт тег в отдельный worktree (.work/fixture-<тег>), кладёт в его сценарии
tools/fixtures/saves/make_fixture.gd, импортирует проект и запускает сценарий: та версия ставит
все свои постройки, кладёт в сундуки все свои предметы и пишет мир своим Save.save_game.
Итог — tools/fixtures/saves/<тег>.sav и <тег>.expect (что было в мире по словам той версии).
Потом допишите тег в TAGS сценария tools/scenarios/save_compat.gd.

Движок — из переменной GODOT или `godot`. Нужен тег, в котором уже есть сценарии с помощником
put_machine (v0.20.0 и новее).
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "tools" / "fixtures" / "saves"
SEED = 31337


def machine_kinds(worktree: Path) -> list[str]:
    """Виды построек, которые знает эта версия (ветки MachineBase.create)."""
    src = (worktree / "scripts" / "machines" / "machine_base.gd").read_text(encoding="utf-8")
    start = src.index("static func create(")
    end = src.find("\nstatic func", start + 1)
    return re.findall(r'^\t\t"(\w+)":', src[start:end if end > 0 else None], re.M)


def register(worktree: Path) -> None:
    """Сценарий make_fixture — в реестр сценариев той версии."""
    runner = worktree / "tools" / "scenarios" / "scenario_runner.gd"
    text = runner.read_bytes().decode("utf-8")
    nl = "\r\n" if "\r\n" in text else "\n"
    anchor = "const REGISTRY: Dictionary = {" + nl
    if anchor not in text:
        raise SystemExit("в этой версии нет реестра сценариев — тег слишком старый")
    entry = nl.join([
        '\t"make_fixture": {',
        '\t\t"file": "make_fixture.gd",',
        '\t\t"title": "замороженное сохранение",',
        '\t\t"timeout_ms": 240000,',
        '\t\t"desc": "tools/save_compat_fixture.py",',
        "\t},",
    ]) + nl
    runner.write_bytes(text.replace(anchor, anchor + entry, 1).encode("utf-8"))


def main(argv: list[str]) -> int:
    if len(argv) != 1 or not re.fullmatch(r"v\d+\.\d+\.\d+", argv[0]):
        print(__doc__)
        return 2
    tag = argv[0]
    godot = os.environ.get("GODOT", "godot")
    worktree = ROOT / ".work" / f"fixture-{tag}"
    if worktree.exists():
        raise SystemExit(f"{worktree} уже есть — уберите его: git worktree remove --force {worktree}")
    subprocess.run(["git", "-C", str(ROOT), "worktree", "add", "--detach", str(worktree), tag], check=True)
    try:
        if not (worktree / "tools" / "scenarios" / "scenario_base.gd").exists():
            raise SystemExit("в этой версии нет сценариев — тег слишком старый")
        shutil.copyfile(FIXTURES / "make_fixture.gd", worktree / "tools" / "scenarios" / "make_fixture.gd")
        register(worktree)
        subprocess.run([godot, "--headless", "--path", str(worktree), "--import"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        kinds = machine_kinds(worktree)
        with tempfile.TemporaryDirectory() as data:
            env = dict(os.environ, COMPAT_OUT=(FIXTURES / tag).as_posix(), COMPAT_KINDS=",".join(kinds),
                       COMPAT_TAG=tag, APPDATA=data, XDG_DATA_HOME=data)
            proc = subprocess.run(
                [godot, "--headless", "--fixed-fps", "60", "--path", str(worktree), "--",
                 "--scenario=make_fixture", f"--seed={SEED}"],
                env=env, capture_output=True, text=True, encoding="utf-8", errors="replace", check=False)
        for line in (proc.stdout + proc.stderr).splitlines():
            if line.strip().startswith(("OK", "FAIL", "ИТОГ")) or "SCRIPT ERROR" in line:
                print(line)
        sav = FIXTURES / f"{tag}.sav"
        expect = FIXTURES / f"{tag}.expect"
        if proc.returncode != 0 or not sav.exists() or not expect.exists():
            print(f"не вышло: код {proc.returncode}")
            return 1
        print(f"готово: {sav.relative_to(ROOT).as_posix()} ({sav.stat().st_size} байт), "
              f"{expect.relative_to(ROOT).as_posix()}; построек {len(kinds)}")
        print("допишите тег в TAGS: tools/scenarios/save_compat.gd")
        return 0
    finally:
        subprocess.run(["git", "-C", str(ROOT), "worktree", "remove", "--force", str(worktree)], check=False)


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main(sys.argv[1:]))
