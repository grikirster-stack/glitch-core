#!/usr/bin/env python3
"""Миры на сервере Rust: поставить его и обновлять вместе с игрой (docs/constellation.md).

    rust_worlds.py ~/.config/glitch-core/rust-worlds.toml

Раз в пять минут это делает таймер mur-update.timer. Версию называет файл канала — тот же, по которому обновляются игры
на Rust (docs/adr/0015-release-channels.md, § 4.4): с другой версией игра в мир не войдёт.

Шаги — как у миров на Godot (autoupdate.py): в мирах пусто → сборка скачана и сверена → на копии каждого мира она
поднялась, впустила гостя и записалась → миры остановлены, их папки скопированы, ссылка current переставлена → миры
поднялись и отвечают. Не вышло — всё как было, следующая попытка через час.
"""

import argparse
import hashlib
import io
import re
import shutil
import socket
import subprocess
import tarfile
import tempfile
import tomllib
import urllib.request
from dataclasses import dataclass
from pathlib import Path

from autoupdate import (PREVIEW_WAIT, PROBE_WAIT, READY, REPOSITORY, RUST_SERVER, TRANSACTION, Release, RunningWorld,
                        World, alone, channel_build, clone, empty, fetch_json, is_open, offline_reason, point_current,
                        recover, roll_out, service_status, version, wait_for)

BINARY = "mur-server"
CHANNEL = f"https://github.com/{REPOSITORY}/releases/download/rust-channel/rust.json"
OPENED = "СЕРВЕР: продолжаю мир из "
WRITTEN = "СЕРВЕР: мир записан, выхожу"
# Выпуски выходят по несколько в день. Столько последних сборок и копий миров остаётся на диске.
BUILDS = 5
COPIES = 40


@dataclass(frozen=True)
class RustWorld(World):
    """data — папка сервера, slot — имя мира: по нему сервер находит в папке файл."""

    port: int
    places: int
    bind: str
    # Файл мира из настроек (--world=). Он приходит с новой сборкой, поэтому и проба идёт с ним.
    world: str = ""

    binary = BINARY

    @property
    def save(self):
        return self.data / file_name(self.slot)

    def loaded(self, log, port, places):
        return OPENED in log and is_open(log, port, places)

    def saved(self, log):
        return WRITTEN in log

    def probe(self, build, host, port):
        """Живой мир только окликаем: гость остался бы в нём навсегда."""
        hail(host, port)


@dataclass(frozen=True)
class RustRelease(Release):
    url: str


def file_name(title):
    """Файл мира с таким названием (engine/server/src/vault.rs)."""
    return "".join(letter if letter.isalnum() else "_" for letter in title) + ".mgw"


def hail(host, port):
    """Спросить мир «кто тут играет?», как спрашивает игра (engine/net/src/packet.rs)."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.settimeout(1)
        for _ in range(10):
            sock.sendto(b"MG\0", (host, port))
            try:
                if sock.recv(2048).startswith(b"MG\1"):
                    return
            except OSError:
                pass
    raise RuntimeError(f"Мир {host}:{port} не отвечает")


def server_of(channel):
    """Сервер для Linux из выпуска, который назвал файл канала."""
    tag = channel["page"].rsplit("/", 1)[-1]
    release = fetch_json(f"https://api.github.com/repos/{REPOSITORY}/releases/tags/{tag}")
    for asset in release["assets"]:
        digest = asset.get("digest") or ""
        if asset["name"].endswith(RUST_SERVER) and re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
            build = channel_build(channel, "rust")
            return RustRelease(build, digest.removeprefix("sha256:"), asset["browser_download_url"])
    raise RuntimeError(f"У {tag} нет сервера «…{RUST_SERVER}» с опубликованным SHA-256")


def stage(root, release):
    """Сервер в releases/<версия>. Папка появляется целиком и только из сверенного архива: второй раз его не качаем."""
    build = root / "releases" / release.tag
    if build.is_dir():
        return build
    build.parent.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(release.url, timeout=30) as response:
        archive = response.read()
    if hashlib.sha256(archive).hexdigest() != release.digest:
        raise RuntimeError(f"SHA-256 сервера {release.tag} не совпал")
    with tarfile.open(fileobj=io.BytesIO(archive)) as package:
        program = package.extractfile(BINARY).read()
    with tempfile.TemporaryDirectory(prefix=".download-", dir=build.parent) as directory:
        staging = Path(directory) / release.tag
        staging.mkdir()
        (staging / BINARY).write_bytes(program)
        (staging / BINARY).chmod(0o755)
        staging.rename(build)
    return build


def install(root):
    """Первая сборка на этом компьютере."""
    build = stage(root, server_of(fetch_json(CHANNEL)))
    point_current(root, build.name)
    return build


def knows(build, flag):
    """Понимает ли эта сборка флаг: с незнакомым сервер не поднимается."""
    said = subprocess.run([str(build / BINARY), "--help"], text=True, encoding="utf-8", capture_output=True, timeout=20)
    return f"  {flag}" in said.stdout


def rehearse(build, folder, title, load=None, guest=True, world=""):
    """Поднять сервер на минуту: открыть мир из папки (или взять его из файла load), впустить гостя, записать и выйти.

    Гость в мире остаётся, поэтому папка с ним — всегда копия."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    program = str(build / BINARY)
    command = [program, f"--server={port}", "--mp-bind=127.0.0.1", "--max=2", f"--name={title}", f"--folder={folder}",
               "--moderator=off", "--server-stats=0"]
    if load:
        command.append(f"--load={load}")
    if world and knows(build, "--world="):
        command.append(f"--world={world}")
    with tempfile.TemporaryDirectory() as links, tempfile.TemporaryFile("w+", encoding="utf-8") as output:
        # Запреты входа и жалобы — не дело этой пробы.
        command.append(f"--links={links}")

        def log():
            output.seek(0)
            return output.read()

        server = subprocess.Popen(command, stdout=output, stderr=subprocess.STDOUT)
        try:
            wait_for(lambda: server.poll() is not None or re.search(READY, log(), re.M), PREVIEW_WAIT,
                     f"{build.name}: мир «{title}» не поднялся за {PREVIEW_WAIT} с")
            if server.poll() is not None or OPENED not in log():
                raise RuntimeError(f"{build.name}: мир «{title}» не открылся\n{log()[-1200:]}")
            if guest:
                visit = subprocess.run([program, f"--visit=127.0.0.1:{port}"], text=True, encoding="utf-8",
                                       capture_output=True, timeout=PROBE_WAIT)
                print(visit.stdout.strip() or visit.stderr.strip())
                if visit.returncode:
                    raise RuntimeError(f"{build.name}: в мир «{title}» не войти\n{log()[-1200:]}")
        finally:
            server.terminate()
            try:
                server.wait(timeout=20)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait()
        if WRITTEN not in log():
            raise RuntimeError(f"{build.name}: мир «{title}» не записался\n{log()[-1200:]}")


def preview(build, game):
    with tempfile.TemporaryDirectory(prefix="mur-world-") as directory:
        folder = Path(directory) / "world"
        clone(game.world.data, folder)
        rehearse(build, folder, game.world.slot, world=game.world.world)
    print(f"{game.world.unit}: {build.name} открыла копию мира и впустила гостя")


def running_world(root, world):
    status = service_status(world)
    if not empty(world, status):
        return None
    program = (Path("/proc") / status["MainPID"] / "exe").resolve()
    if program != (root / "current" / BINARY).resolve():
        raise RuntimeError(f"{world.unit}: работает {program}, а не {root / 'current' / BINARY}")
    return RunningWorld(world, status["InvocationID"], world.port, world.places, world.bind, ())


def settings(path):
    """Список миров. Пишет и проверяет его constellation.py."""
    with path.open("rb") as source:
        config = tomllib.load(source)
    return Path(config["root"]), [RustWorld(**{**entry, "data": Path(entry["data"])}) for entry in config["worlds"]]


def tidy(root):
    """Убрать давние сборки и копии миров перед обновлениями: за год они заняли бы весь диск. Свежие лежат, чтобы было куда
    вернуться, а копию за каждый из семи последних дней рядом с миром держит сам сервер (engine/server/src/vault.rs)."""
    busy = (root / "current").resolve()
    builds = [path for path in (root / "releases").glob("v*") if re.fullmatch(r"v[\d.]+", path.name) and path != busy]
    copies = [path for path in (root / "backups").glob("v*-*") if re.match(r"v[\d.]+-\d{8}T\d{6}Z-", path.name)]
    builds.sort(key=lambda path: version(path.name))
    copies.sort(key=lambda path: path.name.split("-")[1])
    for path in builds[:1 - BUILDS] + copies[:-COPIES]:
        shutil.rmtree(path)
        print(f"Убрано старое: {path.relative_to(root)}")


def update(root, worlds):
    recover(root, worlds, root / TRANSACTION)
    tidy(root)
    installed = (root / "current").resolve(strict=True).name
    try:
        channel = fetch_json(CHANNEL)
        build = channel_build(channel, "rust")
        if version(build) <= version(installed):
            print(f"Установлена {installed}, игры получают {build}. Обновление не нужно")
            return
        release = server_of(channel)
    except OSError as error:
        reason = offline_reason(error)
        if reason == "":
            raise
        print(f"Нет связи с GitHub: {reason}. Миры не тронуты — проверю снова через пять минут")
        return
    roll_out(root, worlds, release, running_world, stage, preview)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("config", type=Path, help="список миров, который пишет constellation.py")
    root, worlds = settings(parser.parse_args().config)
    try:
        alone(root, lambda: update(root, worlds))
    except RuntimeError as error:
        raise SystemExit(f"Миры остались на прежней версии. {error}")


if __name__ == "__main__":
    main()
