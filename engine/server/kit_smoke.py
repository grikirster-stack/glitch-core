"""Проба набора tools/server на настоящем systemd: мир переезжает с Godot на сервер Rust, обновляется вслед за игрой и не
страдает от сломанного выпуска. GitHub подставной: его адреса ведут во временную папку.

    CI=1 python3 -B engine/server/kit_smoke.py <mur-server>

Службы ставятся в домашнюю папку, поэтому без CI проба не идёт. Зовёт её smoke.py.
"""
import getpass
import hashlib
import io
import json
import os
import pathlib
import platform
import re
import subprocess
import sys
import tarfile
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
KIT = ROOT / "tools" / "server"
SAVE = ROOT / "tools" / "fixtures" / "saves" / "v0.93.4.sav"
REPO = "grikirster-stack/glitch-core"
UPDATER = "mur-update.service"
UNITS = ["mur-smoke.service", "mur-yard.service", "mur-update.timer", "glitch-keeper.service", "glitch-moderator.service"]
# Этот модуль Python читает сам при каждом запуске, поэтому подставной GitHub видит и служба обновления.
GITHUB = """
import io, os, pathlib, urllib.error, urllib.request

def urlopen(request, *_args, **_named):
    url = getattr(request, "full_url", request)
    path = pathlib.Path(os.environ["PYTHONPATH"]) / url.split("://", 1)[1]
    if not path.is_file():
        raise urllib.error.HTTPError(url, 404, "Not Found", {}, None)
    return io.BytesIO(path.read_bytes())

urllib.request.urlopen = urlopen
"""


def systemctl(*args, check=True):
    done = subprocess.run(["systemctl", "--user", *args], capture_output=True, text=True, check=check, timeout=200)
    return done.stdout.strip()


def wake_systemd():
    """Службы пользователя живут без входа в систему, если он «lingering»."""
    runtime = pathlib.Path(f"/run/user/{os.getuid()}")
    if not (runtime / "bus").exists():
        subprocess.run(["sudo", "loginctl", "enable-linger", getpass.getuser()], check=True)
    os.environ["XDG_RUNTIME_DIR"] = str(runtime)
    for _ in range(100):
        if (runtime / "bus").exists() and systemctl("is-system-running", check=False):
            return
        time.sleep(0.2)
    raise SystemExit("systemd пользователя не поднялся")


def publish(shelf, version, program):
    """Выпуск, каким его выкладывает engine/release/release.py."""
    tag = f"v{version}"
    name = f"mur-glitch-{tag}-server-linux-{platform.machine()}.tar.gz"
    downloads = shelf / "github.com" / REPO / "releases" / "download"
    tags = shelf / "api.github.com" / "repos" / REPO / "releases" / "tags"
    for folder in (downloads / tag, downloads / "rust-channel", tags):
        folder.mkdir(parents=True, exist_ok=True)
    packed = io.BytesIO()
    with tarfile.open(fileobj=packed, mode="w:gz") as package:
        entry = tarfile.TarInfo("mur-server")
        entry.size, entry.mode = len(program), 0o755
        package.addfile(entry, io.BytesIO(program))
    (downloads / tag / name).write_bytes(packed.getvalue())
    page = f"https://github.com/{REPO}/releases/tag/{tag}"
    channel = {"format": "glitch-channel/1", "channel": "rust", "build": tag, "page": page, "files": {}}
    (downloads / "rust-channel" / "rust.json").write_text(json.dumps(channel), encoding="utf-8")
    asset = {"name": name, "digest": "sha256:" + hashlib.sha256(packed.getvalue()).hexdigest(),
             "browser_download_url": f"https://github.com/{REPO}/releases/download/{tag}/{name}"}
    (tags / tag).write_text(json.dumps({"tag_name": tag, "assets": [asset]}), encoding="utf-8")


def journal(unit):
    """Что служба записала с последнего запуска. Она кончается раньше, чем журнал допишет её последние строки: дождёмся."""
    subprocess.run(["sudo", "journalctl", "--sync"], check=True, timeout=60)
    run = systemctl("show", "--property=InvocationID", "--value", unit)
    log = subprocess.run(["journalctl", "--user-unit", unit, f"_SYSTEMD_INVOCATION_ID={run}", "-o", "cat", "--no-pager"],
                         capture_output=True, text=True, check=True).stdout
    print(log)
    return log


def update():
    """Один приход таймера. Ответ — что служба записала в журнал."""
    systemctl("start", UPDATER, check=False)
    return journal(UPDATER)


def check(program):
    with tempfile.TemporaryDirectory() as folder:
        folder = pathlib.Path(folder)
        (folder / "sitecustomize.py").write_text(GITHUB, encoding="utf-8")
        os.environ["PYTHONPATH"] = str(folder)
        systemctl("set-environment", f"PYTHONPATH={folder}")
        settings = folder / "constellation.toml"
        settings.write_text(f'''
rust_root = "{folder}/rust"
root = "{folder}/godot"
links = "{folder}/links"
max = 8

[[worlds]]
id = "smoke"
engine = "rust"
unit = "mur-smoke.service"
name = "Проба"
port = 25652
data = "{folder}/data"
load = "{SAVE}"
world = "res://worlds/murgrad.json"
public = "example.org:1"

[[worlds]]
id = "yard"
engine = "rust"
unit = "mur-yard.service"
name = "Двор"
port = 25653
data = "{folder}/yard"
world = "res://worlds/clockwork_yard.json"
public = "example.org:2"
''', encoding="utf-8")

        def kit(command, expected):
            done = subprocess.run([sys.executable, "-B", KIT / "constellation.py", "--config", settings, command],
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=300)
            print(done.stdout)
            assert done.returncode == 0 and re.search(expected, done.stdout), f"{command}: ждали «{expected}»"

        world = folder / "data" / "rust" / "Проба.mgw"
        publish(folder, "1.0.1", program)
        kit("plan", "переезд")
        kit("apply", r"smoke: работает, порт 25652[^$]*yard: работает, порт 25653")
        kit("status", r"smoke +работает +v1\.0\.1 .* игроков 0 .*сервер на Rust, карточка \d+ с назад")
        kit("plan", "делать нечего")
        # Второй мир поднялся рядом с первым: котолёт летает между ними.
        neighbours = journal("mur-yard.service")
        assert "СОЗВЕЗДИЕ: соседи — «Проба»" in neighbours and "СОЗВЕЗДИЕ: адреса для игроков — example.org:2" in neighbours
        # В этом сохранении соседа не было: он пришёл из файла мира.
        assert "мир держит сосед Пончик" in journal("mur-smoke.service"), "файл мира до сервера не дошёл"
        assert world.is_file() and "Обновление не нужно" in update()

        publish(folder, "1.0.2", program)
        assert "Установлена v1.0.2" in update()
        kept = world.read_bytes()
        publish(folder, "1.0.3", b"#!/bin/sh\nexit 2\n")
        assert "Миры остались на прежней версии" in update()
        assert world.read_bytes() == kept, "сломанный выпуск тронул мир"
        kit("status", r"smoke +работает +v1\.0\.2 ")


def main(program):
    if not os.environ.get("CI") or os.name == "nt":
        print("Набор на systemd проверяем только в CI на Linux: он ставит службы в домашнюю папку")
        return
    wake_systemd()
    try:
        check(pathlib.Path(program).read_bytes())
    finally:
        systemctl("disable", "--now", *UNITS, check=False)
        systemctl("unset-environment", "PYTHONPATH", check=False)
    print("Набор: мир переехал, обновился и пережил сломанный выпуск")


if __name__ == "__main__":
    main(sys.argv[1])
