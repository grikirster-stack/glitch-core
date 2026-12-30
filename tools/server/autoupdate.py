#!/usr/bin/env python3
"""Обновление официальных Linux-сборок для независимых миров в systemd --user.

Какую версию ставить, решает канал (строка channel в настройках, docs/adr/0015-release-channels.md):

    channel = "latest"   последний релиз GitHub — так без строки;
    channel = "stable"   версия из файла канала channels/stable.json в репозитории: та, что
                         лежит в магазинах. Игрок из магазина войдёт в мир, только если у мира
                         та же сборка, — поэтому мир ждёт магазин, а не бежит за каждым релизом.

Назад версию скрипт не откатывает: в канале версия старее установленной — мир остаётся как есть.

Миры на сервере Rust обновляет rust_worlds.py. Переключение, копии и откат у них общие — отсюда.
"""

import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import socket
import subprocess
import tempfile
import time
import tomllib
import urllib.error
import urllib.request
import zipfile
from dataclasses import dataclass
from pathlib import Path


REPOSITORY = "grikirster-stack/glitch-core"
BINARY = "glitch-core.x86_64"
# Так кончается имя архива с сервером на Rust под эту машину: x86_64 или aarch64 (Raspberry Pi).
MACHINE = {"amd64": "x86_64", "arm64": "aarch64"}.get(platform.machine().lower(), platform.machine())
RUST_SERVER = f"-server-linux-{MACHINE}.tar.gz"
# Каналы версий: «latest» — последний релиз, остальные — файл channels/<имя>.json в репозитории.
CHANNELS = ("latest", "stable")
CHANNEL_FORMAT = "glitch-channel/1"
CHANNEL_URL = "https://raw.githubusercontent.com/{repository}/main/channels/{channel}.json"
# Папка данных игры в godot/app_userdata и её прежнее имя; отметка «переезд сделан».
DATA_DIRS = ("Мур-Глитч", "ГЛИТЧ-КОРЕ")
MOVED_MARK = "moved_here.cfg"
VERSION = re.compile(r"v([0-9]+)\.([0-9]+)\.([0-9]+)")
READY = r"^СЕРВЕР: «.*» ждёт игроков на порту ([0-9]+) \(мест ([0-9]+)\)$"
PLAYERS = r"^СЕРВЕР: (вошёл|вышел) .* \(пир [0-9]+\), игроков ([0-9]+)$"
# Сколько секунд ждать новую сборку. Ожидание кончается, как только мир готов: запас ничего не
# стоит, а нехватка стоит отката и двух перезапусков всех миров. На сервере в два ядра четыре
# мира поднимаются разом за 18–20 с — при прежнем пределе в 20 с обновление проходило на волоске
# и 12.12.2026 откатило исправную v0.76.0 (#960).
PREVIEW_WAIT = 60   # копия мира на временном порту
READY_WAIT = 120    # рабочая служба после переключения: все миры стартуют разом
PROBE_WAIT = 60     # контрольный клиент: поднять игру, войти и получить мир
# Начатое переключение. Оборвалось — следующая проверка вернёт прежнюю сборку.
TRANSACTION = ".update-transaction.json"
# Ответы GitHub, после которых стоит просто спросить позже: лимит запросов и сбои его серверов.
# Остальные (404 — нет файла канала или тега) — настоящая ошибка настроек: пусть падает.
OFFLINE_HTTP = (403, 429, 500, 502, 503, 504)


@dataclass(frozen=True)
class World:
    unit: str
    data: Path
    slot: str

    # Программа в папке сборки. Без аннотации: это не поле.
    binary = BINARY

    @property
    def home(self):
        """Папка данных игры — по тем же правилам, что у сервера (scripts/core/data_move.gd).

        Игра переименована: новые установки держат данные в папке с новым именем. Сервер,
        поставленный раньше, остаётся в прежней, пока админ не переедет (docs/server.md).
        """
        new, old = (self.data / "godot/app_userdata" / name for name in DATA_DIRS)
        return old if old.is_dir() and not (new / MOVED_MARK).is_file() else new

    @property
    def save(self):
        return self.home / f"save_{self.slot}.sav"

    def loaded(self, log, port, places):
        return f"загружено сохранение «{self.slot}»" in log and is_open(log, port, places)

    def saved(self, log):
        """Сказал ли мир перед выходом, что записался."""
        return f"автосохранение «{self.slot}» (остановка)" in log

    def probe(self, build, host, port):
        probe(build, host, port)


@dataclass(frozen=True)
class RunningWorld:
    world: World
    invocation: str
    port: int
    places: int
    bind: str
    preview_args: tuple[str, ...]


@dataclass(frozen=True)
class Release:
    tag: str
    digest: str


def is_open(log, port, places):
    return any((int(p), int(n)) == (port, places) for p, n in re.findall(READY, log, re.M))


def version(tag):
    match = VERSION.fullmatch(tag)
    if not match:
        raise ValueError(f"Некорректная версия {tag!r}")
    return tuple(map(int, match.groups()))


def fetch_json(url):
    request = urllib.request.Request(
        url, headers={"Accept": "application/vnd.github+json", "User-Agent": "Glitch-Core-Server-Updater"})
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.load(response)


def release_of(release):
    """Релиз GitHub в проверенном виде: тег и SHA-256 его Linux-сборки."""
    tag = release["tag_name"]
    version(tag)
    if release["draft"] or release["prerelease"]:
        raise RuntimeError(f"{tag} ещё не стабильный релиз")
    for asset in release["assets"]:
        digest = asset.get("digest") or ""
        if asset["name"] == f"glitch-core-{tag}-linux-x86_64.zip" and re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
            return Release(tag, digest.removeprefix("sha256:"))
    raise RuntimeError(f"У {tag} нет Linux-сборки с опубликованным SHA-256")


def offline_reason(error):
    """Почему не узнать релиз, если это временный сбой сети; "" — сбой не сетевой.

    DNS не ответил, соединение оборвалось или истекло, GitHub упёрся в лимит — через пять минут
    таймер спросит снова, а до проверки релиза ничего не тронуто. Журналу хватит одной строки:
    трассировка на тридцать строк пусть остаётся настоящим сбоям (#960).
    """
    if isinstance(error, urllib.error.HTTPError):
        return f"GitHub ответил {error.code} ({error.reason})" if error.code in OFFLINE_HTTP else ""
    if isinstance(error, urllib.error.URLError):
        return str(error.reason)
    if isinstance(error, (TimeoutError, ConnectionError)):
        return str(error) or type(error).__name__
    return ""


def latest_release():
    """Последний релиз. None — это уже игра на Rust: миру на Godot она не подходит."""
    release = fetch_json(f"https://api.github.com/repos/{REPOSITORY}/releases/latest")
    is_rust = any("-server-linux-" in asset["name"] for asset in release["assets"])
    return None if is_rust else release_of(release)


def channel_build(data, channel):
    """Версия из файла канала (channels/<канал>.json). Мусор в файле — ошибка: мир не обновляется."""
    if not isinstance(data, dict) or data.get("format") != CHANNEL_FORMAT or data.get("channel") != channel:
        raise RuntimeError(f"Файл канала «{channel}» не того вида: нужен {CHANNEL_FORMAT}")
    tag = data.get("build")
    if not isinstance(tag, str):
        raise RuntimeError(f"В файле канала «{channel}» нет версии (build)")
    version(tag)
    return tag


def channel_release(channel):
    """Релиз, который сейчас положено ставить мирам этого канала."""
    if channel == "latest":
        return latest_release()
    tag = channel_build(fetch_json(CHANNEL_URL.format(repository=REPOSITORY, channel=channel)), channel)
    release = release_of(fetch_json(f"https://api.github.com/repos/{REPOSITORY}/releases/tags/{tag}"))
    if release.tag != tag:
        raise RuntimeError(f"Канал «{channel}» называет {tag}, а релиз вернулся {release.tag}")
    return release


def channel_of(path):
    """Канал версий из настроек: строка channel, без неё — «latest»."""
    with path.open("rb") as source:
        channel = tomllib.load(source).get("channel", "latest")
    if channel not in CHANNELS:
        raise ValueError(f"Некорректный канал {channel!r}: нужен один из {', '.join(CHANNELS)}")
    return channel


def settings(path):
    with path.open("rb") as source:
        config = tomllib.load(source)
    root = Path(config["root"]).expanduser().resolve(strict=True)
    worlds = []
    for entry in config["worlds"]:
        # При восстановлении после прерывания каталог мира может быть ещё не на месте.
        data = Path(entry["data"]).expanduser().resolve()
        unit, slot = entry["unit"], entry["slot"]
        if not re.fullmatch(r"[a-zA-Z0-9_.@-]+\.service", unit) or unit.startswith("-"):
            raise ValueError(f"Некорректное имя службы: {unit!r}")
        if not slot or Path(slot).name != slot or slot in {".", ".."}:
            raise ValueError(f"Некорректный слот: {slot!r}")
        if data.is_relative_to(root) or root.is_relative_to(data):
            raise ValueError(f"{unit}: данные мира должны лежать отдельно от сборок")
        for world in worlds:
            if unit == world.unit or data.is_relative_to(world.data) or world.data.is_relative_to(data):
                raise ValueError("Для каждого мира нужны отдельная служба и каталог данных")
        worlds.append(World(unit, data, slot))
    if not worlds:
        raise ValueError("Добавьте хотя бы один мир")
    return root, worlds


def systemctl(*args):
    return subprocess.check_output(["systemctl", "--user", *args], text=True, timeout=55).strip()


def service_status(world):
    status = systemctl("show", "-p", "ActiveState", "-p", "MainPID", "-p", "InvocationID", "-p", "ExecStop", world.unit)
    return dict(line.split("=", 1) for line in status.splitlines())


def journal(world, invocation, *options):
    result = subprocess.run(
        ["journalctl", "--user-unit", world.unit, f"_SYSTEMD_INVOCATION_ID={invocation}", "--no-pager",
         "-o", "cat", *options], text=True, capture_output=True, timeout=15,
    )
    if result.returncode not in {0, 1}:
        raise RuntimeError(result.stderr.strip())
    return result.stdout.strip()


def player_count(log_line):
    event = re.fullmatch(PLAYERS, log_line)
    if event:
        return int(event[2])
    return 0 if re.fullmatch(READY, log_line) else None


def empty(world, status):
    if status["ActiveState"] == "active" and status["InvocationID"]:
        line = journal(world, status["InvocationID"], "-n", "1", "--grep", f"{READY}|{PLAYERS}")
        count = player_count(line)
    else:
        count = None
    if count == 0:
        return True
    reason = "нет сведений об игроках" if count is None else f"игроков {count}"
    print(f"Обновление отложено, {world.unit}: {reason}")
    return False


def running_world(root, world):
    status = service_status(world)
    if not empty(world, status):
        return None
    if not world.save.is_file() or not status["ExecStop"]:
        raise RuntimeError(f"{world.unit}: нужны существующее сохранение и штатный ExecStop")
    process = Path("/proc") / status["MainPID"]
    command = [os.fsdecode(arg) for arg in (process / "cmdline").read_bytes().rstrip(b"\x00").split(b"\x00")]
    if command[0] != str(root / "current" / BINARY) or (process / "exe").resolve() != (root / "current" / BINARY).resolve():
        raise RuntimeError(f"{world.unit}: ExecStart должен использовать {root / 'current' / BINARY}")
    environment = (process / "environ").read_bytes().split(b"\x00")
    data = next((os.fsdecode(item.partition(b"=")[2]) for item in environment if item.startswith(b"XDG_DATA_HOME=")), "")
    if not data or Path(data).resolve() != world.data:
        raise RuntimeError(f"{world.unit}: XDG_DATA_HOME должен совпадать с data из конфигурации")
    if "--" not in command:
        raise RuntimeError(f"{world.unit}: параметры сервера должны идти после --")
    args = command[command.index("--") + 1:]
    flags = dict(arg.split("=", 1) if "=" in arg else (arg, "") for arg in args)
    if "--server" not in flags or "--universe" in flags or "--new-world" in flags:
        raise RuntimeError(f"{world.unit}: нужен отдельный мир --server без --universe и --new-world")
    line = journal(world, status["InvocationID"], "-n", "1", "--grep", READY)
    banner = re.fullmatch(READY, line)
    if not banner:
        raise RuntimeError(f"{world.unit}: в журнале нет строки запуска")
    port, places = map(int, banner.groups())
    bind = flags.get("--mp-bind", "*")
    options = [arg for arg in args if arg.startswith(("--name=", "--seed=", "--chat="))]
    pack = flags.get("--world")
    if pack:
        if not pack.startswith("res://"):
            pack = str(((process / "cwd").resolve() / pack).resolve(strict=True))
        options.append(f"--world={pack}")
    return RunningWorld(world, status["InvocationID"], port, places, bind, tuple(options))


def checksum(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def stage(root, release):
    releases = root / "releases"
    destination = releases / release.tag
    with tempfile.TemporaryDirectory(prefix=".download-", dir=releases) as directory:
        staging = Path(directory)
        archive = staging / "release.zip"
        url = f"https://github.com/{REPOSITORY}/releases/download/{release.tag}/glitch-core-{release.tag}-linux-x86_64.zip"
        with urllib.request.urlopen(url, timeout=30) as source, archive.open("wb") as target:
            shutil.copyfileobj(source, target)
        if checksum(archive) != release.digest:
            raise RuntimeError(f"SHA-256 архива {release.tag} не совпал")

        payload = staging / "payload"
        payload.mkdir()
        with zipfile.ZipFile(archive) as package:
            for entry in package.infolist():
                if not (payload / entry.filename).resolve().is_relative_to(payload):
                    raise RuntimeError(f"Неожиданный путь в архиве: {entry.filename}")
                package.extract(entry, path=payload)
        binary = payload / BINARY
        binary.chmod(0o755)
        if destination.exists():
            if not destination.is_dir() or any(
                not (destination / file.relative_to(payload)).is_file()
                or checksum(destination / file.relative_to(payload)) != checksum(file)
                for file in payload.rglob("*") if file.is_file()
            ):
                raise RuntimeError(f"Локальная сборка {release.tag} отличается от опубликованной")
        else:
            payload.rename(destination)
    return destination


def clone(source, destination):
    def ignore(directory, names):
        skipped = {"logs", "shader_cache"} & set(names)
        for name in set(names) - skipped:
            path = Path(directory) / name
            if path.is_symlink():
                raise RuntimeError(f"В каталоге данных нужна отдельная копия файла вместо ссылки: {path}")
        return skipped

    shutil.copytree(source, destination, ignore=ignore)


def environment(path):
    return dict(os.environ, XDG_DATA_HOME=str(path), XDG_CONFIG_HOME=str(path), XDG_CACHE_HOME=str(path))


def wait_for(check, seconds, message):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if check():
            return
        time.sleep(0.25)
    raise RuntimeError(message)


def probe(build, host, port):
    with tempfile.TemporaryDirectory(prefix="glitch-client-") as directory:
        command = [
            str(build / BINARY), "--headless", "--quit-after", "360", "--max-fps", "60",
            "--", f"--mp-join={host}:{port}", "--nick=Release check",
        ]
        result = subprocess.run(command, cwd=build, env=environment(Path(directory)), text=True,
                                capture_output=True, timeout=PROBE_WAIT)
    if result.returncode or "мир хоста получен" not in result.stdout:
        raise RuntimeError(f"Клиент не загрузил мир {host}:{port}\n{result.stdout[-1200:]}\n{result.stderr[-600:]}")


def preview(build, game):
    with tempfile.TemporaryDirectory(prefix="glitch-world-") as directory:
        root = Path(directory)
        data, log = root / "data", root / "server.log"
        clone(game.world.data, data)
        # Файл остановки копии мира относится к прошлому запуску.
        stop = data / game.world.save.parent.relative_to(game.world.data) / "server_stop"
        stop.unlink(missing_ok=True)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        command = [
            "stdbuf", "-oL", "-eL", str(build / BINARY), "--headless", "--max-fps", "60", "--",
            f"--server={port}", "--mp-bind=127.0.0.1", "--no-upnp",
            f"--max={game.places}", f"--mp-load={game.world.slot}", *game.preview_args,
        ]
        with log.open("w") as output:
            server = subprocess.Popen(command, cwd=build, env=environment(data), stdout=output, stderr=subprocess.STDOUT)
            try:
                wait_for(lambda: game.world.loaded(log.read_text(), port, game.places), PREVIEW_WAIT,
                         f"{game.world.unit}: копия сохранения не загрузилась в новой версии")
                probe(build, "127.0.0.1", port)
            finally:
                server.terminate()
                try:
                    server.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()
        print(f"{game.world.unit}: копия мира открылась, клиент вошёл")


def write_json(path, details):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as output:
        temporary = Path(output.name)
        try:
            json.dump(details, output)
            output.flush()
            os.fsync(output.fileno())
        except BaseException:
            temporary.unlink(missing_ok=True)
            raise
    try:
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)


def point_current(root, tag):
    with tempfile.TemporaryDirectory(prefix=".switch-", dir=root) as directory:
        link = Path(directory) / "current"
        link.symlink_to(root / "releases" / tag)
        link.replace(root / "current")


def recover(root, worlds, transaction):
    if not transaction.exists():
        return
    state = json.loads(transaction.read_text())
    units = [world.unit for world in worlds]
    if state["restore"]:
        systemctl("stop", *units)
        backup = root / "backups" / state["backup"]
        point_current(root, state["previous"])
        for world in worlds:
            if world.data.exists():
                failed = Path(tempfile.mkdtemp(prefix=f".{world.data.name}-failed-", dir=world.data.parent))
                world.data.rename(failed / "data")
            clone(backup / world.unit, world.data)
    systemctl("start", *units)
    transaction.unlink()
    print("Восстановлена прежняя сборка")


def deploy(root, games, build, transaction):
    for game in games:
        status = service_status(game.world)
        if status["InvocationID"] != game.invocation or not empty(game.world, status):
            print(f"{game.world.unit}: состояние изменилось, повторим при следующей проверке")
            return
    worlds = [game.world for game in games]
    units = [world.unit for world in worlds]
    backups = root / "backups"
    backups.mkdir(exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix=f"{build.name}-{time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())}-", dir=backups))
    state = {"backup": backup.name, "previous": (root / "current").resolve().name, "restore": False}
    write_json(transaction, state)
    try:
        systemctl("stop", *units)
        for game in games:
            world = game.world
            if not world.saved(journal(world, game.invocation, "-n", "30")):
                raise RuntimeError(f"{world.unit}: журнал не подтвердил сохранение при остановке")
            clone(world.data, backup / world.unit)
        (backup / "previous-version").write_text(state["previous"] + "\n")
        state["restore"] = True
        write_json(transaction, state)
        point_current(root, build.name)
        systemctl("start", *units)
        for game in games:
            def ready():
                status = service_status(game.world)
                try:
                    program = (Path("/proc") / status["MainPID"] / "exe").resolve()
                except OSError:   # процесс только что вышел, служба запустит его снова
                    return False
                return (status["ActiveState"] == "active" and program == build / game.world.binary
                        and game.world.loaded(journal(game.world, status["InvocationID"]), game.port, game.places))

            wait_for(ready, READY_WAIT, f"{game.world.unit}: новая служба не подтвердила загрузку сохранения")
            host = {"*": "127.0.0.1", "0.0.0.0": "127.0.0.1", "::": "::1"}.get(game.bind, game.bind)
            game.world.probe(build, host, game.port)
    except BaseException:
        recover(root, worlds, transaction)
        raise
    transaction.unlink()
    print(f"Установлена {build.name}. Резервные копии: {backup}")


def update(root, worlds, channel="latest"):
    recover(root, worlds, root / TRANSACTION)
    current = (root / "current").resolve(strict=True)
    if current.parent != root / "releases" or not (current / BINARY).is_file():
        raise RuntimeError("current должен указывать на установленную сборку в releases")
    try:
        release = channel_release(channel)
    except OSError as error:   # URLError, HTTPError, тайм-ауты и обрывы — всё это OSError
        reason = offline_reason(error)
        if reason == "":
            raise
        print(f"Нет связи с GitHub: {reason}. Миры не тронуты — проверю снова через пять минут")
        return
    if release is None:
        print(f"Установлена {current.name}. Последний выпуск — игра на Rust: мирам на Godot обновляться не на что")
        return
    if version(release.tag) <= version(current.name):
        if channel == "latest":
            print(f"Установлена {current.name}, свежий релиз {release.tag}. Обновление не нужно")
        elif version(release.tag) < version(current.name):
            # Назад не откатываем: сохранение новой сборки старая может не прочитать.
            print(f"Установлена {current.name}, в канале «{channel}» — {release.tag}: ждём, пока канал догонит")
        else:
            print(f"Установлена {current.name} — версия канала «{channel}». Обновление не нужно")
        return
    roll_out(root, worlds, release, running_world, stage, preview)


def roll_out(root, worlds, release, inspect, stage, preview):
    """Поставить выпуск, если в мирах пусто: скачать, открыть им копию каждого мира и переключить все миры разом.

    inspect, stage и preview — свои у миров на Godot и у миров на Rust."""
    retry_file = root / ".update-retry.json"
    if retry_file.exists():
        retry = json.loads(retry_file.read_text())
        if retry["digest"] == release.digest and time.time() < retry["until"]:
            print(f"Повтор установки {release.tag} отложен после сбоя")
            return
    games = []
    for world in worlds:
        game = inspect(root, world)
        if game is None:
            return
        games.append(game)
    try:
        build = stage(root, release)
        for game in games:
            preview(build, game)
        deploy(root, games, build, root / TRANSACTION)
    except Exception:
        write_json(retry_file, {"digest": release.digest, "until": time.time() + 3600})
        raise
    retry_file.unlink(missing_ok=True)


def alone(root, work):
    """Одна проверка за раз."""
    import fcntl

    with (root / ".update-lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("Проверка обновлений уже идёт")
            return
        work()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path, help="путь к конфигурации TOML")
    args = parser.parse_args()
    root, worlds = settings(args.config)
    channel = channel_of(args.config)
    alone(root, lambda: update(root, worlds, channel))


if __name__ == "__main__":
    main()
