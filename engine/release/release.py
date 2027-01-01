#!/usr/bin/env python3
"""Выпуск «Мур-Глитч на Rust»: номер версии, заметки и файлы.

    release.py plan --bump patch --notes notes.md    следующая версия и заметки «что нового»
    release.py pack --version 0.94.0 …               архивы, APK, контрольные суммы и файл канала
    release.py worlds --channel rust.json            вписать в файл канала наши миры из worlds.json

Зовут его .github/workflows/episode.yml и our-worlds.yml, но работает он и дома: для plan нужен git со всей историей
и тегами, для pack — собранные файлы.

Версии Rust продолжают счёт версии на Godot (последняя — v0.93.23). Теги с 0.94.3 тоже такие же, vX.Y.Z: другой кнопка
«Обновить» в старой игре не поймёт. Первые три выпуска звались rust-vX.Y.Z.
"""
import argparse
from datetime import datetime, timezone
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
TAG = re.compile(r"^(?:rust-)?v(\d+)\.(\d+)\.(\d+)$")
# Всё, что младше, — версия на Godot.
FIRST = (0, 94, 0)
SITE = "https://github.com"
# Как зовут программу в архиве, который игра на Rust качает сама (client/src/update.rs).
PROGRAM = "mur-glitch.exe"
# И в архиве для всех остальных: запустить это имя просит страница «Новая версия» в игре на Godot.
OLD_PROGRAM = "glitch-core.exe"
# Для Linux архив один: и для человека, и для самой игры.
LINUX_PROGRAM = "mur-glitch"
FORMAT = "glitch-channel/1"
NOTES = Path(__file__).resolve().parent / "NOTES.md"
# Что прочтёт тот, кто скачал сервер.
SERVER = Path(__file__).resolve().parent / "SERVER.txt"
# Наши миры, которые уже на сервере Rust. Вид файла и предел — как у страницы «Наши миры»
# (client/src/title/lobby/worlds_list.rs).
WORLDS = Path(__file__).resolve().parent / "worlds.json"
WORLDS_FORMAT = "glitch-servers/1"
MOST_WORLDS = 12


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True,
                          encoding="utf-8").stdout.strip()


def last_release(tags):
    """Последний выпуск Rust: ((0, 94, 0), "rust-v0.94.0") или None."""
    found = [(tuple(map(int, match.groups())), tag) for tag in tags if (match := TAG.match(tag))]
    return max((release for release in found if release[0] >= FIRST), default=None)


def code_of(version):
    """versionCode для Android растёт вместе с версией, как у версии на Godot."""
    major, minor, patch = version
    if minor >= 100 or patch >= 100:
        raise ValueError("Вторая и третья части версии — меньше ста: иначе versionCode собьётся. Поднимите первую")
    return major * 10000 + minor * 100 + patch


def next_version(last, bump):
    """Первый выпуск — FIRST, дальше поднимаем названную часть."""
    if last is None:
        return FIRST
    major, minor, patch = last[0]
    return {"major": (major + 1, 0, 0), "minor": (major, minor + 1, 0), "patch": (major, minor, patch + 1)}[bump]


def is_for_players(paths):
    """Правит ли PR саму игру, а не только документы, проверки и сборку."""
    outside = re.compile(r"\.md$|^engine/(tests|examples|tools|release)/|/tests?(/|\.rs$)|\.py$")
    game = re.compile(r"^engine/|^i18n/[\w-]+\.po$")
    return any(game.search(path) and not outside.search(path) for path in paths)


def merged(log):
    """PR из истории main: номер и название GitHub сам пишет в коммит слияния. Коммиты мимо PR пропускаем."""
    prs = []
    for entry in log.split("\x1e"):
        commit, _, words = entry.strip().partition("\x1f")
        subject, _, body = words.partition("\x1f")
        if match := re.match(r"Merge pull request #(\d+) from ", subject):
            title = body.strip().split("\n")[0]
        elif match := re.search(r"\s*\(#(\d+)\)$", subject):
            title = subject[:match.start()]
        else:
            continue
        if title:
            prs.append({"number": int(match[1]), "title": title, "commit": commit})
    return prs


def headline(title):
    """Название PR для игроков: без пометок, что это про Rust, — здесь всё про него."""
    title = re.sub(r"^Rust:\s*|\s*\((?:на )?Rust\)", "", title.strip())
    return title[:1].upper() + title[1:]


def news(prs):
    """Строки «что нового» по порядку PR."""
    prs = sorted(prs, key=lambda pr: pr["number"])
    return [f"- {headline(pr['title'])} (#{pr['number']})" for pr in prs] or ["- Мелкие починки."]


def notes(version, lines, text):
    """Заметки выпуска: что нового, а ниже — как поставить и во что играть."""
    return "\n".join(["**Что нового**", "", *lines, "", text.replace("{version}", version).strip(), ""])


def write_plan(args):
    tags = git("tag", "--merged", "HEAD", "--list", "rust-*", "v*", "--sort=-creatordate").splitlines()
    last = last_release(tags)
    # До первого выпуска были пробные сборки: новое считаем от последней.
    since = last[1] if last else next((tag for tag in tags if tag.startswith("rust-preview-")), None)
    if since is None:
        raise SystemExit("Нет ни одного тега rust-*: нужна вся история с тегами (git fetch --tags)")
    log = git("log", "--first-parent", "--format=%H%x1f%s%x1f%b%x1e", f"{since}..HEAD")
    if not log:
        raise SystemExit("С прошлого выпуска в main нет новых коммитов — выпускать нечего")

    def changed(commit):
        # quotePath: имена с русскими буквами — как есть.
        return git("-c", "core.quotePath=false", "diff", "--name-only", f"{commit}^", commit).splitlines()

    prs = [pr for pr in merged(log) if is_for_players(changed(pr["commit"]))]
    number = next_version(last, args.bump)
    version = ".".join(map(str, number))
    args.notes.parent.mkdir(parents=True, exist_ok=True)
    args.notes.write_text(notes(version, news(prs), NOTES.read_text("utf-8")), encoding="utf-8")
    result = {"version": version, "tag": "v" + version, "code": code_of(number), "previous": last[1] if last else ""}
    text = "".join(f"{key}={value}\n" for key, value in result.items())
    if out := os.environ.get("GITHUB_OUTPUT"):
        with open(out, "a", encoding="utf-8") as output:
            output.write(text)
    print(text, end="")


def channel(repo, version, files):
    """Файл канала (docs/adr/0015-release-channels.md, § 4.4): по нему игра узнаёт о новой версии. `files` — файл выпуска
    для каждой сборки."""
    tag = "v" + version
    releases = f"{SITE}/{repo}/releases"
    return {
        "format": FORMAT,
        "channel": "rust",
        "build": "v" + version,
        "page": f"{releases}/tag/{tag}",
        "files": {
            build: {
                "url": f"{releases}/download/{tag}/{path.name}",
                "size": path.stat().st_size,
                "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
            }
            for build, path in files.items()
        },
    }


def zip_up(path, files, moment):
    """Архив для Windows и для игры: `files` — имя, содержимое и права каждого файла."""
    day = datetime.fromtimestamp(moment, timezone.utc).timetuple()[:6]
    with zipfile.ZipFile(path, "w") as archive:
        for name, body, rights in files:
            entry = zipfile.ZipInfo(name, day)
            # Право на запуск в архиве хранит только Unix. Windows этих слов не читает.
            entry.create_system, entry.external_attr = 3, (0o100000 | rights) << 16
            archive.writestr(entry, body, zipfile.ZIP_DEFLATED, compresslevel=9)


def tar_up(path, files, moment):
    """Архив с сервером для Linux."""
    with gzip.GzipFile(path, "wb", mtime=moment) as packed, tarfile.open(fileobj=packed, mode="w") as archive:
        for name, body, rights in files:
            entry = tarfile.TarInfo(name)
            entry.size, entry.mode, entry.mtime = len(body), rights, moment
            archive.addfile(entry, io.BytesIO(body))


def pack(args):
    """Файлы выпуска в папке out и файл канала рядом с ней. Время в архивах — время коммита: из тех же сборок выходят те
    же файлы до байта, и упавший выпуск можно запустить ещё раз."""
    if not TAG.match("v" + args.version):
        raise SystemExit(f"Это не номер версии: {args.version}")
    args.out.mkdir(parents=True)

    def place(end):
        return args.out / f"mur-glitch-v{args.version}-{end}"

    moment = int(git("show", "-s", "--format=%ct", "HEAD"))
    # Файл для своей системы игра на Godot находит по концу имени (scripts/core/update_check.gd): «-windows-x86_64.zip»
    # и «-android.apk». Поэтому второму архиву и второму APK такого конца не даём.
    # С «-linux-x86_64.zip» не зовём ничего: по такому концу серверы на Godot ищут новую версию для себя.
    # Сервер для Windows тоже не «-windows-x86_64.zip»: игра на Godot приняла бы его за себя.
    licences = ("THIRD_PARTY.txt", (args.windows / "THIRD_PARTY.txt").read_bytes(), 0o644)
    guide = SERVER.read_text("utf-8").replace("{version}", args.version)
    guide = ("Прочти меня.txt", guide.encode("utf-8"), 0o644)
    game = args.windows / "mur-episode.exe"
    for end, source, program, texts in (
        ("windows-x86_64.zip", game, OLD_PROGRAM, [licences]),
        ("windows-update.zip", game, PROGRAM, [licences]),
        ("linux.zip", args.linux, LINUX_PROGRAM, [licences]),
        ("server-windows.zip", args.servers / "mur-server-windows" / "mur-server.exe", "mur-server.exe",
         [guide, licences]),
    ):
        zip_up(place(end), [(program, source.read_bytes(), 0o755), *texts], moment)
    shutil.copyfile(args.game, place("android.apk"))
    shutil.copyfile(args.beside, place("android-beside.apk"))
    shutil.copyfile(args.windows / "Meeting.mgw", place("meeting.mgw"))
    for machine in "x86_64", "aarch64":
        # Артефакт Actions теряет право на запуск, архив его возвращает.
        program = (args.servers / f"mur-server-linux-{machine}" / "mur-server").read_bytes()
        tar_up(place(f"server-linux-{machine}.tar.gz"), [("mur-server", program, 0o755), guide, licences], moment)
    released = sorted(args.out.iterdir())
    for path in released:
        if path.stat().st_size == 0:
            raise SystemExit(f"Пустой файл в выпуске: {path.name}")
    sums = "".join(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}\n" for path in released)
    (args.out / "SHA256SUMS.txt").write_text(sums, encoding="utf-8", newline="\n")
    news_file = channel(args.repo, args.version, {
        "windows": place("windows-update.zip"),
        "linux": place("linux.zip"),
        "android": place("android-beside.apk"),
        "android-game": place("android.apk"),
        # Сервер дома обновляется сам (engine/server/src/renew.rs).
        "server-windows": place("server-windows.zip"),
        "server-linux-x86_64": place("server-linux-x86_64.tar.gz"),
        "server-linux-aarch64": place("server-linux-aarch64.tar.gz"),
    })
    write_channel(args.channel, news_file)
    for path in sorted(args.out.iterdir()):
        print(f"{path.stat().st_size:>10}  {path.name}")


def write_channel(path, file):
    path.write_text(json.dumps(file, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def read_worlds(text):
    """Записи worlds.json. Кривую игра пропустит и мир не покажет, поэтому здесь на ней останавливаемся."""
    file = json.loads(text)
    worlds = file.get("worlds")
    if file.get("format") != WORLDS_FORMAT or not isinstance(worlds, list):
        raise ValueError(f"Нужен список worlds вида {WORLDS_FORMAT}")
    if len(worlds) > MOST_WORLDS:
        raise ValueError(f"Миров не больше {MOST_WORLDS}: остальных игра не покажет")
    for world in worlds:
        if not re.fullmatch(r"[a-z][a-z0-9_]{0,31}", world.get("id", "")):
            raise ValueError(f"id мира — латиница, цифры и «_»: {world}")
        host, _, port = world.get("addr", "").rpartition(":")
        if not re.fullmatch(r"[A-Za-z0-9.-]+", host) or not port.isdecimal() or not 0 < int(port) < 65536:
            raise ValueError(f"addr мира — «узел:порт»: {world}")
    ids = [world["id"] for world in worlds]
    if len(set(ids)) < len(ids):
        raise ValueError(f"Один мир записан дважды: {ids}")
    return worlds


def tell_worlds(args):
    """Вписать наши миры в готовый файл канала. Версию игры и файлы он называет прежние."""
    file = json.loads(args.channel.read_text("utf-8"))
    if (file.get("format"), file.get("channel")) != (FORMAT, "rust"):
        raise SystemExit(f"Это не файл канала Rust: {args.channel}")
    file["worlds"] = read_worlds(WORLDS.read_text("utf-8"))
    write_channel(args.channel, file)
    print("Наши миры:", ", ".join(world["id"] for world in file["worlds"]) or "пока ни одного")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", "grikirster-stack/glitch-core"))
    commands = parser.add_subparsers(dest="command", required=True)
    planning = commands.add_parser("plan")
    planning.add_argument("--bump", choices=["patch", "minor", "major"], default="patch")
    planning.add_argument("--notes", type=Path, required=True)
    packing = commands.add_parser("pack")
    packing.add_argument("--version", required=True)
    packing.add_argument("--windows", type=Path, required=True, help="папка с mur-episode.exe, THIRD_PARTY.txt и Meeting.mgw")
    packing.add_argument("--linux", type=Path, required=True, help="игра для Linux, mur-episode")
    packing.add_argument("--game", type=Path, required=True, help="подписанный APK на место версии на Godot")
    packing.add_argument("--beside", type=Path, required=True, help="подписанный APK, который ставится рядом с ней")
    packing.add_argument("--servers", type=Path, required=True, help="папка с mur-server для каждой системы")
    packing.add_argument("--out", type=Path, required=True, help="новая папка для файлов выпуска")
    packing.add_argument("--channel", type=Path, required=True, help="куда записать файл канала")
    telling = commands.add_parser("worlds")
    telling.add_argument("--channel", type=Path, required=True, help="готовый файл канала")
    args = parser.parse_args()
    {"plan": write_plan, "pack": pack, "worlds": tell_worlds}[args.command](args)


if __name__ == "__main__":
    main()
