#!/usr/bin/env python3
"""Созвездие миров на одном сервере: службы systemd --user, общая папка и автообновление.

Один файл настроек называет все миры сервера: имя службы, порт, папку данных, файл мира и
внешний адрес (туннель). Скрипт приводит сервер к этому описанию:

    python3 constellation.py plan            # что будет сделано; ничего не меняет
    python3 constellation.py apply           # сделать
    python3 constellation.py status          # что сейчас работает
    python3 constellation.py public <id> <адрес:порт>   # вписать адрес туннеля мира
    python3 constellation.py worlds          # блок worlds для файла канала (адреса миров)
    python3 constellation.py reports         # жалобы игроков и решения модератора
    python3 constellation.py ban <метка> --days 7 --why "за что"   # закрыть игроку вход
    python3 constellation.py unban <метка>   # открыть; bans — кому закрыт сейчас
    python3 constellation.py pardon <мир> <метка в мире>   # снять срок замурлыкивания

Мир без внешнего адреса (public = "") не запускается: из интернета в него не войти и не
прилететь. Работающие миры перезапускаются с сохранением (файл остановки) и только пустыми.

Вместе с мирами ставится служба головы соседей (keeper_head.py, ADR-009, этап К3г): она
придумывает соседям новые постройки. Миры при её установке не перезапускаются.

Так же ставится служба-модератор чата (moderator.py, ADR-014): она читает разговоры в мирах и
замурлыкивает обидное. Работать она начинает, только когда владелец положит ключ модели в
закрытый файл ~/.config/glitch-core/moderator.env: без него служба молчит, и реплики детей
никуда не уходят.

Мир со строкой engine = "rust" живёт на сервере Rust и открыт для игры на Rust. В первый раз он
переезжает из сохранения Godot, а оно остаётся на месте.
Подробно — docs/constellation.md.
"""

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
import time
import tomllib
from dataclasses import dataclass
from pathlib import Path

import rust_worlds

BINARY = "glitch-core.x86_64"
# Папка данных игры в godot/app_userdata и её прежнее имя; отметка «переезд сделан»
# (те же правила, что у сервера и у autoupdate.py).
DATA_DIRS = ("Мур-Глитч", "ГЛИТЧ-КОРЕ")
MOVED_MARK = "moved_here.cfg"
VERSION = re.compile(r"v([0-9]+)\.([0-9]+)\.([0-9]+)")
READY = r"^СЕРВЕР: «.*» ждёт игроков на порту ([0-9]+) \(мест ([0-9]+)\)$"
PLAYERS = r"^СЕРВЕР: (вошёл|вышел) .* \(пир [0-9]+\), игроков ([0-9]+)$"
# Пишет только сервер на Rust (engine/server/src/doorman.rs).
TURNED = r"^ДВЕРЬ: отказов ([0-9]+) — (.+)$"
UPDATER_UNIT = "glitch-autoupdate.service"
UPDATER_TIMER = "glitch-autoupdate.timer"
# Миры на Rust обновляет своя служба: у них другая сборка и другой источник версий.
RUST_UPDATER_UNIT = "mur-update.service"
RUST_UPDATER_TIMER = "mur-update.timer"
RUST_UPDATER_FILES = ("rust_worlds.py", "autoupdate.py")
# Голова соседей: одна служба на все миры сервера. Ключ MiniMax и её настройки — в закрытом
# файле KEEPER_ENV (его кладёт владелец; в репозитории и в журналах ключа нет).
HEAD_UNIT = "glitch-keeper.service"
HEAD_SCRIPT = "keeper_head.py"
KEEPER_ENV = ".config/glitch-core/keeper.env"
# Модератор чата: одна служба на все миры сервера, рядом с головой (она берёт у головы обращение
# к модели). Ключ — в своём закрытом файле: положить его — решение владельца, с этого момента
# реплики детей (после фильтра, без ников) уходят провайдеру модели.
MODERATOR_UNIT = "glitch-moderator.service"
MODERATOR_SCRIPT = "moderator.py"
MODERATOR_FILES = (MODERATOR_SCRIPT, "moderation_policy.md", "moderation_line_policy.md", "moderation_retell_policy.md")
MODERATOR_ENV = ".config/glitch-core/moderator.env"
DEFAULT_CONFIG = "~/.config/glitch-core/constellation.toml"
# Каналы версий — те же, что понимает autoupdate.py (сверяет тест набора).
CHANNELS = ("latest", "stable")
ENGINES = ("godot", "rust")


@dataclass(frozen=True)
class World:
    id: str
    unit: str
    name: str
    port: int
    data: Path
    world: str
    public: str
    seed: int | None
    engine: str = "godot"
    # Только для Rust: как мир зовётся в игре и из какого сохранения переезжает, если не из своего прежнего.
    title: str = ""
    load: Path | None = None

    @property
    def is_rust(self):
        return self.engine == "rust"

    @property
    def home(self):
        """Папка данных игры этого мира (scripts/core/data_move.gd)."""
        new, old = (self.data / "godot/app_userdata" / name for name in DATA_DIRS)
        return old if old.is_dir() and not (new / MOVED_MARK).is_file() else new

    @property
    def stop_file(self):
        return self.home / "server_stop"

    @property
    def slot(self):
        """Слот автосохранения сервера: mp_<имя игры>_auto (Save.net_auto_slot)."""
        safe = "".join(c if re.fullmatch(r"[0-9A-Za-zА-Яа-яЁё]", c) else "_" for c in self.name)
        return f"mp_{safe}_auto"

    @property
    def godot_save(self):
        return self.home / f"save_{self.slot}.sav"

    @property
    def folder(self):
        """Папка сервера на Rust. Файлы Godot лежат рядом с ней и не меняются."""
        return self.data / "rust"

    @property
    def save(self):
        return self.folder / rust_worlds.file_name(self.title) if self.is_rust else self.godot_save

    @property
    def old_save(self):
        """Сохранение Godot, из которого миру пора переехать на Rust. None — переезжать не из чего или уже незачем."""
        old = self.load or self.godot_save
        return old if self.is_rust and not self.save.is_file() and old.is_file() else None

    @property
    def enabled(self):
        return self.public != ""


@dataclass(frozen=True)
class Config:
    path: Path
    root: Path
    links: Path
    units: Path
    places: int
    bind: str
    min_version: str
    worlds: tuple[World, ...]
    # Сборки сервера на Rust: releases/<версия> и ссылка current.
    rust_root: Path
    # Канал версий для автообновления (autoupdate.py): «latest» — последний релиз, «stable» —
    # версия из файла канала, та, что лежит в магазинах (ADR-015).
    channel: str = "latest"

    @property
    def current(self):
        return self.root / "current"

    @property
    def on_godot(self):
        return [world for world in self.worlds if world.enabled and not world.is_rust]

    @property
    def on_rust(self):
        return [world for world in self.worlds if world.enabled and world.is_rust]


def version(tag):
    match = VERSION.fullmatch(tag)
    if not match:
        raise ValueError(f"Некорректная версия {tag!r}")
    return tuple(map(int, match.groups()))


def load(path):
    path = Path(path).expanduser()
    with path.open("rb") as source:
        raw = tomllib.load(source)
    worlds = []
    seen = {"id": set(), "unit": set(), "port": set(), "data": set(), "name": set()}
    for entry in raw.get("worlds", []):
        world = World(
            id=str(entry["id"]),
            unit=str(entry["unit"]),
            name=str(entry["name"]),
            port=int(entry["port"]),
            data=Path(str(entry["data"])).expanduser(),
            world=str(entry.get("world", "")),
            public=str(entry.get("public", "")).strip(),
            seed=int(entry["seed"]) if "seed" in entry else None,
            engine=str(entry.get("engine", "godot")),
            title=str(entry.get("title", entry["name"])),
            load=Path(str(entry["load"])).expanduser() if "load" in entry else None,
        )
        if not re.fullmatch(r"[a-z][a-z0-9_]{0,31}", world.id):
            raise ValueError(f"{world.id!r}: id мира — латиница, цифры и «_», до 32 знаков")
        if not re.fullmatch(r"[a-zA-Z0-9_.@-]+\.service", world.unit) or world.unit.startswith("-"):
            raise ValueError(f"{world.id}: некорректное имя службы {world.unit!r}")
        if not 1024 <= world.port <= 65535:
            raise ValueError(f"{world.id}: порт {world.port} — нужен 1024…65535")
        for name in (world.name, world.title):
            if not name.strip() or any(c in name for c in '"\\%$\n'):
                raise ValueError(f"{world.id}: имя игры пустое или с кавычками и знаками % $ \\")
        if world.engine not in ENGINES:
            raise ValueError(f"{world.id}: engine — один из {', '.join(ENGINES)}, а не {world.engine!r}")
        if world.world and not world.world.startswith("res://") and not Path(world.world).expanduser().is_absolute():
            raise ValueError(f"{world.id}: world — res://… или полный путь к файлу мира")
        if world.public and not re.fullmatch(r"[A-Za-z0-9.-]+:[0-9]{1,5}(\|[A-Za-z0-9.-]+:[0-9]{1,5})*", world.public):
            raise ValueError(f"{world.id}: public — «узел:порт» (несколько — через |)")
        for key, value in (("id", world.id), ("unit", world.unit), ("port", world.port),
                           ("data", world.data), ("name", world.name)):
            if value in seen[key]:
                raise ValueError(f"{world.id}: {key} «{value}» уже занят другим миром")
            seen[key].add(value)
        worlds.append(world)
    if not worlds:
        raise ValueError("В настройках нет ни одного мира ([[worlds]])")
    return Config(
        path=path,
        root=Path(str(raw.get("root", "~/.local/opt/glitch-core"))).expanduser(),
        links=Path(str(raw.get("links", "~/.local/share/glitch-links"))).expanduser(),
        units=Path(str(raw.get("units", "~/.config/systemd/user"))).expanduser(),
        places=int(raw.get("max", 40)),
        bind=str(raw.get("bind", "127.0.0.1")),
        min_version=str(raw.get("min_version", "v0.0.0")),
        worlds=tuple(worlds),
        channel=channel_of(raw),
        rust_root=Path(str(raw.get("rust_root", "~/.local/opt/mur-server"))).expanduser(),
    )


def channel_of(raw):
    channel = str(raw.get("channel", "latest"))
    if channel not in CHANNELS:
        raise ValueError(f"channel — один из {', '.join(CHANNELS)}, а не {channel!r}")
    return channel


# ------------------------------------------------------------------ тексты файлов

def home_spec(path):
    """Путь для unit-файла: внутри домашней папки — через %h."""
    home = Path.home()
    try:
        return "%h/" + path.relative_to(home).as_posix()
    except ValueError:
        return path.as_posix()


def server_args(config, world):
    args = [f"--server={world.port}", f"--mp-bind={config.bind}", "--no-upnp", f"--name={world.name}",
            f"--max={config.places}"]
    if world.seed is not None:
        args.append(f"--seed={world.seed}")
    if world.world:
        args.append(f"--world={world.world}")
    args += [f"--links={home_spec(config.links)}", f"--link-id={world.id}"]
    if world.public:
        args.append(f"--link-addr={world.public}")
    return args


def rust_args(config, world):
    args = [f"--server={world.port}", f"--mp-bind={config.bind}", f"--name={world.title}", f"--max={config.places}",
            f"--folder={home_spec(world.folder)}"]
    if world.seed is not None:
        args.append(f"--seed={world.seed}")
    if world.world and knows(config, "--world="):
        args.append(f"--world={world.world}")
    args += [f"--links={home_spec(config.links)}", f"--link-id={world.id}"]
    if world.public and knows(config, "--link-addr="):
        args.append(f"--link-addr={world.public}")
    return args


def knows(config, flag):
    """Знает ли этот флаг поставленный сервер на Rust. Если его ещё нет, поставится свежий, и он знает."""
    build = config.rust_root / "current"
    return not (build / rust_worlds.BINARY).is_file() or rust_worlds.knows(build, flag)


def card(config, world, is_rust):
    """Карточка мира для соседей. Игра одного движка в миры другого не войдёт, поэтому папки у них разные."""
    return config.links / ("rust/worlds" if is_rust else "worlds") / f"{world.id}.json"


def quoted(args):
    return " ".join(f'"{arg}"' if " " in arg else arg for arg in args)


def rust_unit_text(config, world):
    """Файл службы мира на Rust. Остановка — обычная: по SIGTERM сервер предупреждает игроков, пишет мир и выходит."""
    return f"""[Unit]
Description=Мур-Глитч — мир «{world.title}» ({world.id}), сервер на Rust

[Service]
Environment=LANG=C.UTF-8
ExecStart={home_spec(config.rust_root)}/current/{rust_worlds.BINARY} {quoted(rust_args(config, world))}
TimeoutStopSec=40
Restart=always
RestartSec=5
MemoryMax=1G

[Install]
WantedBy=default.target
"""


def unit_text(config, world):
    """Файл службы мира. Запуск — через ссылку current, остановка — файлом (с сохранением)."""
    if world.is_rust:
        return rust_unit_text(config, world)
    binary = f"{home_spec(config.current)}/{BINARY}"
    data = home_spec(world.data)
    return f"""[Unit]
Description=Мур-Глитч — мир «{world.name}» ({world.id})

[Service]
WorkingDirectory={home_spec(config.current)}
Environment=LANG=C.UTF-8
Environment=XDG_DATA_HOME={data}
Environment=XDG_CONFIG_HOME={data}
Environment=XDG_CACHE_HOME={data}
Environment="STOP_FILE={home_spec(world.stop_file)}"
ExecStart=/usr/bin/stdbuf -oL -eL {binary} --headless --max-fps 60 -- {quoted(server_args(config, world))}
# Остановка с сохранением: сервер видит файл, предупреждает игроков, пишет мир и выходит сам.
ExecStop=/bin/sh -c 'touch "$$STOP_FILE"; while kill -0 "$$MAINPID" 2>/dev/null; do sleep 0.2; done'
TimeoutStopSec=40
Restart=always
RestartSec=5
MemoryMax=1G

[Install]
WantedBy=default.target
"""


def autoupdate_toml(config):
    """Настройки tools/server/autoupdate.py: все запущенные миры на Godot обновляются разом."""
    lines = [f'root = "{config.root.as_posix()}"']
    if config.channel != "latest":
        # Без строки автообновление ставит последний релиз — как было до каналов.
        lines.append(f'channel = "{config.channel}"')
    lines.append("")
    for world in config.on_godot:
        lines += ["[[worlds]]", f'unit = "{world.unit}"', f'data = "{world.data.as_posix()}"',
                  f'slot = "{world.slot}"', ""]
    return "\n".join(lines)


def rust_toml(config):
    """Список миров для tools/server/rust_worlds.py."""
    lines = [f'root = "{config.rust_root.as_posix()}"', ""]
    for world in config.on_rust:
        lines += ["[[worlds]]", f'unit = "{world.unit}"', f'data = "{world.folder.as_posix()}"',
                  f'slot = "{world.title}"', f"port = {world.port}", f"places = {config.places}",
                  f'bind = "{config.bind}"', f'world = "{world.world}"', ""]
    return "\n".join(lines)


def rust_updater_files(config, kit):
    """Обновление миров на Rust — путь на сервере и что в нём лежит. Таких миров нет — нет и файлов."""
    if not config.on_rust:
        return {}
    files = {lib_dir() / name: (kit / name).read_text(encoding="utf-8") for name in RUST_UPDATER_FILES}
    for name in (RUST_UPDATER_UNIT, RUST_UPDATER_TIMER):
        files[config.units / name] = (kit / name).read_text(encoding="utf-8")
    files[updater_toml_path().with_name("rust-worlds.toml")] = rust_toml(config)
    return files


def stale_files(files):
    return [path for path, text in files.items() if not path.is_file() or path.read_text(encoding="utf-8") != text]


def updater_unit_text(kit):
    return (kit / UPDATER_UNIT).read_text(encoding="utf-8")


def updater_toml_path():
    """Список миров для автообновления: там, где его читает служба (glitch-autoupdate.service).

    Не рядом с файлом настроек: с --config=другой путь служба список бы не нашла.
    """
    return Path.home() / ".config/glitch-core/autoupdate.toml"


def lib_dir():
    """Где на сервере лежат скрипты набора."""
    return Path.home() / ".local/lib/glitch-core"


def head_script_path():
    """Где на сервере лежит скрипт головы: рядом со скриптом автообновления."""
    return lib_dir() / HEAD_SCRIPT


def head_unit_text(config):
    """Файл службы головы соседей. Ключ — из закрытого файла; нет файла — служба работает без модели."""
    return f"""[Unit]
Description=Мур-Глитч — голова соседей: придумывает им новые постройки

[Service]
Environment=LANG=C.UTF-8
Environment=PYTHONUNBUFFERED=1
# Ключ MiniMax (MINIMAX_API_KEY) и настройки головы (KEEPER_MODEL, KEEPER_PER_DAY, KEEPER_PER_HOUR).
# Файла или ключа нет — служба собирает постройки жребием, без модели.
EnvironmentFile=-%h/{KEEPER_ENV}
ExecStart=/usr/bin/python3 -B {home_spec(head_script_path())} --links {home_spec(config.links)}
Restart=always
RestartSec=10
MemoryMax=200M

[Install]
WantedBy=default.target
"""


def moderator_dir():
    """Где на сервере лежит служба-модератор: рядом с головой — у неё она берёт обращение к модели."""
    return head_script_path().parent


def moderator_unit_text(config):
    """Файл службы-модератора. Ключ — из закрытого файла; нет файла — служба молчит."""
    return f"""[Unit]
Description=Мур-Глитч — модератор чата: читает разговоры в мирах и замурлыкивает обидное

[Service]
Environment=LANG=C.UTF-8
Environment=PYTHONUNBUFFERED=1
# Ключ MiniMax (MINIMAX_API_KEY) и настройки (MODERATOR_MODEL, MODERATOR_LINES, MODERATOR_PER_HOUR…).
# Файла или ключа нет — служба молчит: реплики детей никуда не уходят, миры её не ждут.
EnvironmentFile=-%h/{MODERATOR_ENV}
ExecStart=/usr/bin/python3 -B {home_spec(moderator_dir() / MODERATOR_SCRIPT)} --links {home_spec(config.links)}
Restart=always
RestartSec=10
MemoryMax=200M

[Install]
WantedBy=default.target
"""


# ------------------------------------------------------------------ сервер как он есть

def systemctl(*args, check=True):
    result = subprocess.run(["systemctl", "--user", *args], text=True, capture_output=True, timeout=90)
    if check and result.returncode != 0:
        raise RuntimeError(f"systemctl --user {' '.join(args)}: {result.stderr.strip()}")
    return result.stdout.strip()


def unit_status(unit):
    out = systemctl("show", "-p", "ActiveState", "-p", "MainPID", "-p", "InvocationID", "-p", "LoadState", unit, check=False)
    status = dict(line.split("=", 1) for line in out.splitlines() if "=" in line)
    return {"active": status.get("ActiveState") == "active", "pid": int(status.get("MainPID", "0") or 0),
            "invocation": status.get("InvocationID", ""), "loaded": status.get("LoadState") == "loaded"}


def journal(unit, invocation, *options):
    command = ["journalctl", "--user-unit", unit, "--no-pager", "-o", "cat", *options]
    if invocation:
        command.insert(3, f"_SYSTEMD_INVOCATION_ID={invocation}")
    result = subprocess.run(command, text=True, capture_output=True, timeout=30)
    return result.stdout.strip()


def players(unit, status):
    """Сколько игроков в мире по журналу: None — неизвестно."""
    if not status["active"] or not status["invocation"]:
        return None
    line = journal(unit, status["invocation"], "-n", "1", "--grep", f"{READY}|{PLAYERS}")
    event = re.fullmatch(PLAYERS, line)
    if event:
        return int(event[2])
    return 0 if re.fullmatch(READY, line) else None


def turned_away(unit):
    """Кого мир сегодня не впустил и почему: «5 — все места заняты; 1 — …», частое первым. Пусто — вошли все.
    Считаем по журналу за день, поэтому перезапуск службы счёта не сбивает."""
    counts = {}
    for line in journal(unit, "", "--since", "today", "--grep", TURNED).splitlines():
        found = re.fullmatch(TURNED, line)
        if found:
            counts[found[2]] = counts.get(found[2], 0) + int(found[1])
    return "; ".join(f"{count} — {why}" for why, count in sorted(counts.items(), key=lambda row: -row[1]))


def running_file(status):
    """Программа работающего процесса: releases/<версия>/<имя>. Не узнать — пустой путь."""
    if status["pid"] <= 0:
        return Path()
    try:
        return (Path("/proc") / str(status["pid"]) / "exe").resolve()
    except OSError:
        return Path()


def running_tag(status):
    """Версия работающего процесса: имя папки сборки ("" — не узнать)."""
    return running_file(status).parent.name


def running_program(status):
    return running_file(status).name


def wait_for(check, seconds, step=0.5):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if check():
            return True
        time.sleep(step)
    return bool(check())


# ------------------------------------------------------------------ план

def plan(config, kit):
    """Что нужно сделать, чтобы сервер совпал с настройками: список (мир, шаг, пояснение)."""
    steps = []
    current = config.current.resolve() if config.current.exists() else None
    if config.on_godot and (current is None or not (current / BINARY).is_file()):
        steps.append(("сервер", "стоп", f"нет сборки по ссылке {config.current}"))
        return steps
    if config.on_godot and version(current.name) < version(config.min_version):
        steps.append(("сервер", "стоп", f"установлена {current.name}, нужна {config.min_version} или новее: "
                                        "дождитесь автообновления"))
        return steps
    if config.on_rust and not (config.rust_root / "current" / rust_worlds.BINARY).is_file():
        steps.append(("сервер", "сборка", f"скачать свежий сервер на Rust в {config.rust_root}"))
    for world in config.on_rust:
        steps += move_plan(world, knows(config, "--world="))
    for world in config.worlds:
        unit_path = config.units / world.unit
        want = unit_text(config, world)
        have = unit_path.read_text(encoding="utf-8") if unit_path.is_file() else None
        status = unit_status(world.unit)
        if not world.enabled:
            steps.append((world.id, "ждёт", "нет внешнего адреса (public): мир не запускается. Создайте туннель "
                                           f"UDP → {config.bind}:{world.port} и впишите адрес: "
                                           f"constellation.py public {world.id} <узел:порт>"))
            continue
        if not world.data.is_dir():
            steps.append((world.id, "папка", f"создать {world.data}"))
        if have is None:
            steps.append((world.id, "служба", f"новая служба {world.unit}, порт {world.port}"))
        elif have != want:
            steps.append((world.id, "служба", f"обновить {world.unit} (прежний файл — в резервную копию)"))
            if not world.is_rust and running_program(status) == rust_worlds.BINARY:
                saved = when(world.save.stat().st_mtime) if world.save.is_file() else "нет, мир будет построен заново"
                steps.append((world.id, "внимание", f"мир вернётся на Godot: его последнее сохранение — {saved}. Всё, что "
                                                    f"построили после переезда, останется только в {world.folder}"))
        if status["active"] and have == want:
            continue
        if status["active"]:
            count = players(world.unit, status)
            who = "пуст" if count == 0 else ("игроков неизвестно" if count is None else f"игроков {count}")
            steps.append((world.id, "перезапуск", f"остановить с сохранением и запустить заново (сейчас {who})"))
        else:
            first = "" if world.save.is_file() or world.old_save else " — мир будет построен заново (сохранения ещё нет)"
            steps.append((world.id, "запуск", f"запустить {world.unit}{first}"))
    if stale := stale_files(rust_updater_files(config, kit)):
        steps.append(("обновление", "Rust", f"миры на Rust обновляются вместе с игрой, служба {RUST_UPDATER_UNIT}: записать "
                                            + ", ".join(map(str, stale))))
    if config.on_godot:
        steps += godot_updater_plan(config, kit)
    steps += head_plan(config, kit)
    steps += moderator_plan(config, kit)
    return steps


def move_plan(world, knows=True):
    """Мир на Rust берёт прежнее сохранение Godot один раз. Спорный случай решает человек."""
    if world.old_save:
        return [(world.id, "переезд", f"открыть копию {world.old_save} на сервере Rust и, если всё хорошо, перенести мир "
                                      f"в {world.save}. Само сохранение останется")]
    if not world.save.is_file():
        if world.world and not knows:
            return [(world.id, "стоп", f"этот сервер на Rust ещё не строит миры из файла {world.world}, а сохранения "
                                       f"{world.load or world.godot_save} нет: дождитесь его обновления")]
        return []
    if not world.load and world.godot_save.is_file() and world.godot_save.stat().st_mtime > world.save.stat().st_mtime:
        return [(world.id, "стоп", f"после переезда в мир снова играли на Godot: {world.godot_save} новее, чем {world.save}. "
                                   f"Перенести заново — уберите папку {world.folder}, остаться на прежнем мире Rust — "
                                   f"touch {world.save}")]
    return []


def godot_updater_plan(config, kit):
    """Шаги для автообновления миров на Godot: список миров, служба и скрипт."""
    steps = []
    want_toml = autoupdate_toml(config)
    toml_path = updater_toml_path()
    if not toml_path.is_file() or toml_path.read_text(encoding="utf-8") != want_toml:
        steps.append(("обновление", "настройки", f"записать {toml_path}: миры обновляются разом"))
    updater_path = config.units / UPDATER_UNIT
    if not updater_path.is_file() or updater_path.read_text(encoding="utf-8") != updater_unit_text(kit):
        steps.append(("обновление", "служба", f"служба {UPDATER_UNIT} — на tools/server/autoupdate.py "
                                             "(прежняя — в резервную копию)"))
    script = Path.home() / ".local/lib/glitch-core/autoupdate.py"
    if not script.is_file() or script.read_bytes() != (kit / "autoupdate.py").read_bytes():
        steps.append(("обновление", "скрипт", f"поставить {script}"))
    return steps


def head_plan(config, kit):
    """Шаги для службы головы соседей: скрипт, файл службы, запуск. Миры она не трогает."""
    source = kit / HEAD_SCRIPT
    if not source.is_file():
        return [("голова", "пропуск", f"в наборе нет {HEAD_SCRIPT}: служба головы не ставится — скачайте его "
                                      "рядом с constellation.py")]
    steps = []
    script = head_script_path()
    fresh_script = not script.is_file() or script.read_bytes() != source.read_bytes()
    if fresh_script:
        steps.append(("голова", "скрипт", f"поставить {script}"))
    unit_path = config.units / HEAD_UNIT
    fresh_unit = not unit_path.is_file() or unit_path.read_text(encoding="utf-8") != head_unit_text(config)
    if fresh_unit:
        steps.append(("голова", "служба", f"служба {HEAD_UNIT}: придумывает соседям постройки; ключ MiniMax — "
                                          f"в {Path.home() / KEEPER_ENV}"))
    if not unit_status(HEAD_UNIT)["active"]:
        steps.append(("голова", "запуск", f"запустить {HEAD_UNIT}"))
    elif fresh_script or fresh_unit:
        steps.append(("голова", "перезапуск", f"перезапустить {HEAD_UNIT} (миры не трогаются)"))
    return steps


def moderator_key_note():
    """Что сказать про ключ модератора: он решает, уходят ли реплики детей модели."""
    key_file = Path.home() / MODERATOR_ENV
    if key_file.is_file():
        return f"файл ключа {key_file} на месте: реплики (после фильтра, без ников) уходят модели"
    return f"файла {key_file} нет — служба молчит, реплики никуда не уходят"


def moderator_plan(config, kit):
    """Шаги для службы-модератора: скрипт с политиками, файл службы, запуск. Миры она не трогает."""
    missing = [name for name in MODERATOR_FILES + (HEAD_SCRIPT,) if not (kit / name).is_file()]
    if missing:
        return [("модератор", "пропуск", f"в наборе нет {', '.join(missing)}: служба-модератор не ставится — "
                                          "скачайте их рядом с constellation.py")]
    steps = []
    folder = moderator_dir()
    stale = [name for name in MODERATOR_FILES
             if not (folder / name).is_file() or (folder / name).read_bytes() != (kit / name).read_bytes()]
    if stale:
        steps.append(("модератор", "скрипт", f"поставить в {folder}: {', '.join(stale)}"))
    unit_path = config.units / MODERATOR_UNIT
    fresh_unit = not unit_path.is_file() or unit_path.read_text(encoding="utf-8") != moderator_unit_text(config)
    if fresh_unit:
        steps.append(("модератор", "служба", f"служба {MODERATOR_UNIT}: читает разговоры и замурлыкивает обидное; "
                                             + moderator_key_note()))
    if not unit_status(MODERATOR_UNIT)["active"]:
        steps.append(("модератор", "запуск", f"запустить {MODERATOR_UNIT}"))
    elif stale or fresh_unit:
        steps.append(("модератор", "перезапуск", f"перезапустить {MODERATOR_UNIT} (миры не трогаются)"))
    return steps


def print_plan(steps):
    if not steps:
        print("Сервер совпадает с настройками: делать нечего.")
        return
    width = max(len(step[0]) for step in steps)
    for world, kind, note in steps:
        print(f"{world.ljust(width)}  {kind:<10}  {note}")


# ------------------------------------------------------------------ дело

def graceful_stop(world, status):
    """Остановить мир с сохранением: файл остановки, потом — служба. Серверу на Rust хватает и службы."""
    if status["active"] and running_program(status) == rust_worlds.BINARY:
        systemctl("stop", world.unit)
        saved = rust_worlds.WRITTEN in journal(world.unit, status["invocation"], "-n", "40")
        print(f"{world.id}: остановлен" + (", мир сохранён" if saved else " — в журнале нет строки о сохранении"))
    elif status["active"]:
        world.stop_file.parent.mkdir(parents=True, exist_ok=True)

        def is_gone():
            # Время файла сервер сверяет по секундам: тронутый в секунду запуска он не заметит, поэтому трогаем снова.
            world.stop_file.touch()
            return not (Path("/proc") / str(status["pid"])).exists()

        if not wait_for(is_gone, 40):
            raise RuntimeError(f"{world.unit}: процесс не вышел за 40 с после файла остановки")
        saved = f"автосохранение «{world.slot}» (остановка)" in journal(world.unit, status["invocation"], "-n", "40")
        print(f"{world.id}: остановлен" + (", мир сохранён" if saved else " — в журнале нет строки о сохранении"))
    # Служба с Restart=always поднялась бы сама: останавливаем и её.
    systemctl("stop", world.unit, check=False)
    world.stop_file.unlink(missing_ok=True)


def start_and_check(config, world):
    """Запустить службу и дождаться строки «ждёт игроков». Журнал — при неудаче."""
    systemctl("start", world.unit)

    def ready():
        status = unit_status(world.unit)
        if not status["active"] or not status["invocation"]:
            return False
        return any(int(port) == world.port for port, _ in re.findall(READY, journal(world.unit, status["invocation"]), re.M))

    if not wait_for(ready, 90, 1.0):
        status = unit_status(world.unit)
        tail = journal(world.unit, status["invocation"], "-n", "40")
        raise RuntimeError(f"{world.unit}: мир не поднялся за 90 с. Журнал:\n{tail}")
    status = unit_status(world.unit)
    log = journal(world.unit, status["invocation"])
    if world.is_rust:
        rust_worlds.hail("127.0.0.1", world.port)
    told = ("МИР:", "СОЗВЕЗДИЕ:", rust_worlds.OPENED, "СЕРВЕР: сосед")
    notes = [line for line in log.splitlines() if line.startswith(told) or "сохранение" in line]
    print(f"{world.id}: работает, порт {world.port}")
    for line in notes[:12]:
        print(f"    {line}")


def backup_dir(config):
    target = config.root / "backups" / time.strftime("constellation-%Y%m%dT%H%M%SZ", time.gmtime())
    target.mkdir(parents=True, exist_ok=True)
    return target


def apply(config, kit, force=False):
    steps = plan(config, kit)
    if any(kind == "стоп" for _, kind, _ in steps):
        print_plan(steps)
        return 1
    if not steps:
        print_plan(steps)
        return 0
    busy = []
    for world in config.worlds:
        status = unit_status(world.unit)
        if world.enabled and status["active"]:
            count = players(world.unit, status)
            unit_path = config.units / world.unit
            changed = not unit_path.is_file() or unit_path.read_text(encoding="utf-8") != unit_text(config, world)
            if changed and count != 0:
                busy.append(f"{world.id}: игроков {'неизвестно' if count is None else count}")
    if busy and not force:
        print("В мирах, которые надо перезапустить, кто-то есть: " + "; ".join(busy))
        print("Повторите позже или запустите с --force (игроков попросят выйти, мир сохранится).")
        return 2
    rust_build = prepare_rust(config)
    backup = backup_dir(config)
    for name in [world.unit for world in config.worlds] + [UPDATER_UNIT, UPDATER_TIMER, RUST_UPDATER_UNIT,
                                                          RUST_UPDATER_TIMER, HEAD_UNIT, MODERATOR_UNIT]:
        if (config.units / name).is_file():
            shutil.copy2(config.units / name, backup / name)
    print(f"Прежние файлы служб — в {backup}")
    # Автообновление не должно начаться посреди работы.
    for timer, unit in ((UPDATER_TIMER, UPDATER_UNIT), (RUST_UPDATER_TIMER, RUST_UPDATER_UNIT)):
        systemctl("stop", timer, check=False)
        if not wait_for(lambda: systemctl("is-active", unit, check=False) != "activating", 360, 2.0):
            raise RuntimeError("Автообновление идёт дольше шести минут — повторите позже")
    config.links.mkdir(parents=True, exist_ok=True)
    config.units.mkdir(parents=True, exist_ok=True)
    try:
        for world in config.worlds:
            if not world.enabled:
                continue
            unit_path = config.units / world.unit
            want = unit_text(config, world)
            status = unit_status(world.unit)
            same = unit_path.is_file() and unit_path.read_text(encoding="utf-8") == want
            if same and status["active"]:
                continue
            world.data.mkdir(parents=True, exist_ok=True)
            fresh = not world.save.is_file()
            before = unit_path.read_text(encoding="utf-8") if unit_path.is_file() else None
            graceful_stop(world, status)
            moving = world.old_save
            try:
                if moving:
                    rust_worlds.rehearse(rust_build, world.folder, world.title, moving, guest=False, world=world.world)
                unit_path.write_text(want, encoding="utf-8")
                systemctl("daemon-reload")
                systemctl("enable", world.unit)
                start_and_check(config, world)
                if fresh and not world.is_rust:
                    # Новый мир: сохранения ещё нет, а автообновлению оно нужно — пишем его
                    # остановкой и поднимаем мир уже из сохранения.
                    graceful_stop(world, unit_status(world.unit))
                    if not world.save.is_file():
                        raise RuntimeError(f"{world.unit}: после остановки нет сохранения {world.save}")
                    start_and_check(config, world)
                # После переезда соседи на прежнем движке не должны звать сюда: «мир спит».
                card(config, world, not world.is_rust).unlink(missing_ok=True)
            except Exception:
                # Не вышло: мир, который работал, возвращаем на прежний файл службы.
                systemctl("stop", world.unit, check=False)
                if moving and world.folder.is_dir():
                    # На Godot мир заживёт дальше, и переезжать ему потом со свежего сохранения.
                    shutil.move(world.folder, backup / f"{world.id}-rust")
                if before is not None:
                    unit_path.write_text(before, encoding="utf-8")
                    systemctl("daemon-reload")
                    systemctl("start", world.unit, check=False)
                    print(f"{world.id}: возвращён прежний файл службы, мир запущен как был")
                else:
                    systemctl("disable", world.unit, check=False)
                    unit_path.unlink(missing_ok=True)
                    systemctl("daemon-reload")
                raise
        if config.on_godot:
            install_godot_updater(config, kit)
        for path, text in rust_updater_files(config, kit).items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        systemctl("daemon-reload")
        install_head(config, kit)
        install_moderator(config, kit)
    finally:
        for timer, worlds in ((UPDATER_TIMER, config.on_godot), (RUST_UPDATER_TIMER, config.on_rust)):
            systemctl("enable" if worlds else "disable", "--now", timer, check=False)
    print("Готово. Проверка автообновления:")
    for unit, worlds in ((UPDATER_UNIT, config.on_godot), (RUST_UPDATER_UNIT, config.on_rust)):
        if worlds:
            print(f"    systemctl --user start {unit}; journalctl --user -u {unit} -n 20")
    return 0


def prepare_rust(config):
    """Скачать сервер на Rust и открыть на нём копию каждого мира, который переезжает. Сами миры ещё не тронуты."""
    if not config.on_rust:
        return None
    current = config.rust_root / "current"
    if not (current / rust_worlds.BINARY).is_file():
        print(f"сервер на Rust: поставлен {rust_worlds.install(config.rust_root).name}")
    build = current.resolve()
    for world in config.on_rust:
        if world.old_save:
            with tempfile.TemporaryDirectory(prefix="mur-world-") as directory:
                rust_worlds.rehearse(build, Path(directory) / "world", world.title, world.old_save, world=world.world)
            print(f"{world.id}: сервер на Rust открыл копию мира и впустил гостя")
    return build


def install_godot_updater(config, kit):
    """Автообновление миров на Godot: один скрипт на все миры."""
    script = lib_dir() / "autoupdate.py"
    script.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kit / "autoupdate.py", script)
    script.chmod(0o755)
    toml_path = updater_toml_path()
    toml_path.parent.mkdir(parents=True, exist_ok=True)
    toml_path.write_text(autoupdate_toml(config), encoding="utf-8")
    (config.units / UPDATER_UNIT).write_text(updater_unit_text(kit), encoding="utf-8")
    if (kit / UPDATER_TIMER).is_file():
        (config.units / UPDATER_TIMER).write_text((kit / UPDATER_TIMER).read_text(encoding="utf-8"), encoding="utf-8")


def install_head(config, kit):
    """Поставить и запустить службу головы соседей. Миры при этом не перезапускаются."""
    source = kit / HEAD_SCRIPT
    if not source.is_file():
        print(f"голова: в наборе нет {HEAD_SCRIPT} — служба головы не ставится")
        return
    script = head_script_path()
    script.parent.mkdir(parents=True, exist_ok=True)
    changed = not script.is_file() or script.read_bytes() != source.read_bytes()
    shutil.copy2(source, script)
    script.chmod(0o755)
    unit_path = config.units / HEAD_UNIT
    want = head_unit_text(config)
    if not unit_path.is_file() or unit_path.read_text(encoding="utf-8") != want:
        unit_path.write_text(want, encoding="utf-8")
        changed = True
    systemctl("daemon-reload")
    systemctl("enable", HEAD_UNIT, check=False)
    systemctl("restart" if changed else "start", HEAD_UNIT, check=False)
    key_file = Path.home() / KEEPER_ENV
    print(f"голова: служба {HEAD_UNIT} {systemctl('is-active', HEAD_UNIT, check=False)}"
          + ("" if key_file.is_file() else f"; файла {key_file} нет — постройки жребием, без модели"))


def install_moderator(config, kit):
    """Поставить и запустить службу-модератора. Миры при этом не перезапускаются."""
    missing = [name for name in MODERATOR_FILES + (HEAD_SCRIPT,) if not (kit / name).is_file()]
    if missing:
        print(f"модератор: в наборе нет {', '.join(missing)} — служба-модератор не ставится")
        return
    folder = moderator_dir()
    folder.mkdir(parents=True, exist_ok=True)
    changed = False
    for name in MODERATOR_FILES:
        target = folder / name
        if not target.is_file() or target.read_bytes() != (kit / name).read_bytes():
            changed = True
        shutil.copy2(kit / name, target)
    (folder / MODERATOR_SCRIPT).chmod(0o755)
    unit_path = config.units / MODERATOR_UNIT
    want = moderator_unit_text(config)
    if not unit_path.is_file() or unit_path.read_text(encoding="utf-8") != want:
        unit_path.write_text(want, encoding="utf-8")
        changed = True
    systemctl("daemon-reload")
    systemctl("enable", MODERATOR_UNIT, check=False)
    systemctl("restart" if changed else "start", MODERATOR_UNIT, check=False)
    print(f"модератор: служба {MODERATOR_UNIT} {systemctl('is-active', MODERATOR_UNIT, check=False)}; {moderator_key_note()}")


def show_status(config):
    now = time.time()
    for world in config.worlds:
        status = unit_status(world.unit)
        state = "работает" if status["active"] else ("остановлен" if status["loaded"] else "службы нет")
        count = players(world.unit, status)
        is_rust = running_program(status) == rust_worlds.BINARY
        path = card(config, world, is_rust)
        age = f"карточка {int(now - path.stat().st_mtime)} с назад" if path.is_file() else "карточки нет"
        if is_rust:
            age = f"сервер на Rust, {age}"
        print(f"{world.id:<16} {state:<11} {running_tag(status) or '—':<9} порт {world.port}  "
              f"игроков {'?' if count is None else count}  {age}  адрес {world.public or 'нет — мир не запускается'}")
        turned = turned_away(world.unit) if is_rust else ""
        if turned:
            print(f"    сегодня не вошли: {turned}")
    if config.on_godot:
        timer = systemctl("is-active", UPDATER_TIMER, check=False)
        what = "последний релиз" if config.channel == "latest" else "версия из файла канала, та, что в магазинах"
        print(f"автообновление: таймер {timer}, канал {config.channel} — {what}")
    if config.on_rust:
        timer = systemctl("is-active", RUST_UPDATER_TIMER, check=False)
        print(f"миры на Rust: таймер {timer}, версия — та же, что у игр на Rust")
    key_file = Path.home() / KEEPER_ENV
    print(f"голова соседей: служба {systemctl('is-active', HEAD_UNIT, check=False)}; "
          + ("файл ключа на месте" if key_file.is_file() else f"файла {key_file} нет — постройки жребием"))
    for line in head_usage(config):
        print(f"    {line}")
    print(f"модератор чата: служба {systemctl('is-active', MODERATOR_UNIT, check=False)}; {moderator_key_note()}")
    for line in moderator_usage(config):
        print(f"    {line}")
    print(f"обращения игроков: вход закрыт {len(read_bans(config, now))} меткам; сводка жалоб и решений — constellation.py reports")
    return 0


def head_usage(config):
    """По мирам: на сколько просьб ответила голова и сколько раз сегодня звала модель."""
    lines = []
    for world in config.worlds:
        state_path = config.links / "keepers" / world.id / "head_state.json"
        try:
            state = json.loads(state_path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        lines.append(f"{world.id:<16} ответов {int(state.get('answered', 0))}, за {state.get('day', '—')}: "
                     f"обращений к модели {int(state.get('calls', 0))}, токенов {int(state.get('tokens', 0))}")
    return lines


def moderator_usage(config):
    """По мирам: сколько раз модератор сегодня звал модель — про разговоры и про отдельные реплики —
    и сколько жалоб игроков лежит в файле мира."""
    lines = []
    for world in config.worlds:
        folder = config.links / "moderation" / world.id
        counts = []
        for name in ("mod_state.json", "line_state.json"):
            try:
                state = json.loads((folder / name).read_text(encoding="utf-8"))
            except (OSError, ValueError):
                state = {}
            counts.append((str(state.get("day", "—")), int(state.get("calls", 0) or 0), int(state.get("tokens", 0) or 0)))
        try:
            reports = sum(1 for row in (folder / "reports.jsonl").read_text(encoding="utf-8").splitlines() if row.strip())
        except OSError:
            reports = 0
        if not folder.is_dir():
            continue
        (day, talks, talk_tokens), (line_day, replies, reply_tokens) = counts
        lines.append(f"{world.id:<16} за {day if day != '—' else line_day}: разговоров {talks}, реплик {replies}, "
                     f"токенов {talk_tokens + reply_tokens}; жалоб в файле {reports}")
    return lines


def set_public(config, world_id, address):
    """Вписать адрес туннеля мира в файл настроек (комментарии файла остаются)."""
    if not any(world.id == world_id for world in config.worlds):
        raise ValueError(f"В настройках нет мира {world_id!r}")
    if not re.fullmatch(r"[A-Za-z0-9.-]+:[0-9]{1,5}(\|[A-Za-z0-9.-]+:[0-9]{1,5})*", address):
        raise ValueError("Адрес — «узел:порт» (несколько — через |)")
    text = config.path.read_text(encoding="utf-8")
    blocks = re.split(r"(?m)^(?=\[\[worlds\]\])", text)
    for index, block in enumerate(blocks):
        if re.search(rf'(?m)^id\s*=\s*"{re.escape(world_id)}"\s*$', block):
            if re.search(r'(?m)^public\s*=', block):
                blocks[index] = re.sub(r'(?m)^public\s*=.*$', f'public = "{address}"', block)
            else:
                blocks[index] = block.rstrip("\n") + f'\npublic = "{address}"\n\n'
    config.path.write_text("".join(blocks), encoding="utf-8")
    print(f"{world_id}: public = {address}. Дальше — constellation.py plan и apply.")
    print("Игрокам из магазина новый адрес покажет файл канала: constellation.py worlds — и блок в channels/stable.json.")
    return 0


def channel_worlds(config):
    """Миры созвездия для файла канала (channels/stable.json, поле worlds): id и внешний адрес.

    Сборка из магазина берёт адреса миров из этого файла (ADR-015, этап В4): сменился туннель —
    меню узнаёт адрес без новой сборки. Мир без адреса пропущен: из интернета в него не войти.
    Адресов несколько — берётся первый: меню входит по одному. Миры на Rust сборке из магазина не открыть:
    она на Godot."""
    return [{"id": world.id, "addr": world.public.split("|")[0]} for world in config.on_godot]


def channel_block(config):
    """Тот же список строками JSON — как он стоит в файле канала."""
    rows = [json.dumps(row, ensure_ascii=False) for row in channel_worlds(config)]
    return '\t"worlds": [\n' + ",\n".join("\t\t" + row for row in rows) + "\n\t],"


def show_channel_worlds(config):
    print(channel_block(config))
    print("Этот блок — в channels/stable.json репозитория (ветка main): сборки из магазина прочтут его "
          "при следующем запуске.", file=sys.stderr)
    return 0


# ------------------------------------------------------------------ ОБРАЩЕНИЯ ИГРОКОВ
# Сводка жалоб и решений, запрет входа, снятие срока (docs/adr/0014-kids-safety.md, § 3.9).
# Игра никого не выгоняет сама: она делает слова безвредными. «Выгнать и не пускать» решает
# человек — здесь его команды. Ников и uid нет нигде: игроки названы метками.

BANS_FILE = "bans.json"
# Метка игрока для запрета входа (PlayerTag в игре): одна во всех мирах созвездия.
TAG = re.compile(r"[0-9a-f]{12}")
# Запрет «без срока» — на столько суток.
FOREVER_DAYS = 36500
REPORT_NAMES = {"rude": "грубит", "personal": "выспрашивает личное", "scare": "пугает", "other": "другое"}
CATEGORY_NAMES = {"lure": "уговор уйти из игры", "personal": "просьба личного", "threat": "угроза",
                  "sexual": "неприличное", "bullying": "травля", "rude": "грубость", "overshare": "рассказал личное"}


def moderation_dir(config):
    return config.links / "moderation"


def read_rows(path):
    """Записи файла «строка — JSON»; кривые строки и не-словари пропускаются."""
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return []
    rows = []
    for line in lines:
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict):
            rows.append(row)
    return rows


def read_json(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def write_json(path, data):
    """Записать файл целиком: рядом и переименовать — мир не прочтёт половину."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8")
    tmp.replace(path)


def when(stamp):
    return time.strftime("%d.%m %H:%M", time.localtime(float(stamp)))


def read_bans(config, now):
    """Действующие запреты: метка → {until, why, t}. Вышедшие и кривые записи отброшены."""
    raw = read_json(moderation_dir(config) / BANS_FILE).get("bans", {})
    bans = {}
    if not isinstance(raw, dict):
        return bans
    for tag, entry in raw.items():
        if not TAG.fullmatch(str(tag)) or not isinstance(entry, dict):
            continue
        until = entry.get("until", 0)
        if isinstance(until, (int, float)) and not isinstance(until, bool) and until > now:
            bans[str(tag)] = {"until": int(until), "why": str(entry.get("why", ""))[:120], "t": int(entry.get("t", 0) or 0)}
    return bans


def ban(config, tag, days, why, now=None):
    """Закрыть игроку с такой меткой вход во все миры созвездия на days суток."""
    now = time.time() if now is None else now
    if not TAG.fullmatch(tag):
        raise ValueError("Метка — двенадцать знаков 0–9 и a–f: её называет constellation.py reports")
    if days <= 0:
        raise ValueError("Срок — больше нуля суток")
    bans = read_bans(config, now)
    bans[tag] = {"until": int(now + days * 86400), "why": " ".join(why.split())[:120], "t": int(now)}
    write_json(moderation_dir(config) / BANS_FILE, {"version": 1, "bans": bans})
    print(f"Метка {tag}: вход в наши миры закрыт до {when(bans[tag]['until'])}. "
          "Миры узнают об этом за несколько секунд: игрока отключат и не впустят.")
    return 0


def unban(config, tag, now=None):
    now = time.time() if now is None else now
    bans = read_bans(config, now)
    if tag not in bans:
        print(f"Метка {tag}: действующего запрета нет.")
        return 1
    del bans[tag]
    write_json(moderation_dir(config) / BANS_FILE, {"version": 1, "bans": bans})
    print(f"Метка {tag}: вход открыт.")
    return 0


def show_bans(config, now=None):
    now = time.time() if now is None else now
    bans = read_bans(config, now)
    if not bans:
        print("Запретов нет.")
        return 0
    for tag, entry in sorted(bans.items(), key=lambda item: item[1]["until"]):
        print(f"{tag}  до {when(entry['until'])}" + (f" — «{entry['why']}»" if entry["why"] else ""))
    return 0


def pardon(config, world_id, token):
    """Снять с игрока срок замурлыкивания в мире: модель могла ошибиться. Мир замечает, что
    записи в его файле сроков больше нет, и возвращает игроку слова — без перезапуска."""
    if not any(world.id == world_id for world in config.worlds):
        raise ValueError(f"В настройках нет мира {world_id!r}")
    path = moderation_dir(config) / world_id / "sanctions.json"
    data = read_json(path)
    purr = data.get("purr", {})
    if not isinstance(purr, dict) or token not in purr:
        print(f"{world_id}: у метки {token} срока нет. Метку «в мире» называет constellation.py reports.")
        return 1
    del purr[token]
    write_json(path, {"version": int(data.get("version", 1) or 1), "purr": purr})
    print(f"{world_id}: срок с метки {token} снят. Мир узнает об этом за несколько секунд.")
    return 0


def moderation_summary(config, now, days=30):
    """Что накопилось по обращениям: по мирам — игроки, на которых жаловались или о которых
    решал модератор. Игрок — словарь: token (метка в мире), tag (метка для запрета), reports
    (жалобы по времени), reporters (сколько разных игроков жаловалось), reasons, purrs (сколько
    раз замурлыкан), lines (сколько реплик замурлыкано), owner (записи «нужен взгляд
    взрослого»), purr_until (мурчит сейчас до…), ban (действующий запрет)."""
    bans = read_bans(config, now)
    since = now - days * 86400
    worlds = []
    for world in config.worlds:
        folder = moderation_dir(config) / world.id
        people = {}

        def person(token):
            return people.setdefault(str(token), {"token": str(token), "tag": "", "reports": [], "from": set(),
                                                  "reasons": {}, "purrs": 0, "lines": 0, "owner": []})

        for row in read_rows(folder / "reports.1.jsonl") + read_rows(folder / "reports.jsonl"):
            stamp = row.get("t", 0)
            if not isinstance(stamp, (int, float)) or stamp < since or not row.get("on"):
                continue
            entry = person(row["on"])
            reason = str(row.get("reason", "other"))
            entry["reports"].append({"t": stamp, "reason": reason, "text": str(row.get("text", ""))})
            entry["from"].add(str(row.get("from", "")))
            entry["reasons"][reason] = entry["reasons"].get(reason, 0) + 1
            entry["tag"] = entry["tag"] or str(row.get("tag", ""))
        for row in read_rows(folder / "log.jsonl"):
            stamp = row.get("t", 0)
            if not isinstance(stamp, (int, float)) or stamp < since or not row.get("who"):
                continue
            entry = person(row["who"])
            entry["tag"] = entry["tag"] or str(row.get("tag", ""))
            event = row.get("event")
            if event == "act" and str(row.get("step", "")).startswith("purr"):
                entry["purrs"] += 1
            elif event == "line" and row.get("acted") is True:
                entry["lines"] += 1
            elif event == "advice" and row.get("owner") is True:
                entry["owner"].append({"t": stamp, "category": str(row.get("category", ""))})
        purr = read_json(folder / "sanctions.json").get("purr", {})
        rows = []
        for entry in people.values():
            until = purr.get(entry["token"], 0) if isinstance(purr, dict) else 0
            entry["purr_until"] = until if isinstance(until, (int, float)) and until > now else 0
            entry["ban"] = bans.get(entry["tag"])
            entry["reporters"] = len(entry.pop("from") - {""})
            entry["reports"].sort(key=lambda report: report["t"])
            if entry["reports"] or entry["purrs"] or entry["lines"] or entry["owner"]:
                rows.append(entry)
        # Первым — тот, на кого нужен взгляд взрослого; дальше — на кого жалуется больше игроков.
        rows.sort(key=lambda entry: (-len(entry["owner"]), -entry["reporters"], -len(entry["reports"]),
                                     -entry["purrs"] - entry["lines"], entry["token"]))
        worlds.append({"id": world.id, "players": rows})
    return worlds


def plural(count, one, few, many):
    """1 жалоба, 2 жалобы, 5 жалоб."""
    tail = count % 100
    if 11 <= tail <= 14:
        return many
    return one if count % 10 == 1 else (few if 2 <= count % 10 <= 4 else many)


def summary_lines(config, now, days=30, shown=3):
    """Сводка словами — для владельца сервера. shown — сколько последних жалоб показать."""
    lines = [f"Жалобы и решения модератора за {days} {plural(days, 'день', 'дня', 'дней')}. Ников здесь нет: "
             "«метка» — для ban и unban, «в мире» — для pardon."]
    for world in moderation_summary(config, now, days):
        lines.append("")
        lines.append(world["id"])
        if not world["players"]:
            lines.append("  жалоб и решений нет")
        for entry in world["players"]:
            head = f"  метка {entry['tag'] or '—'} (в мире {entry['token']})"
            count = len(entry["reports"])
            if count:
                reasons = ", ".join(f"{REPORT_NAMES.get(reason, reason)} {number}" for reason, number in
                                    sorted(entry["reasons"].items(), key=lambda item: -item[1]))
                head += (f": {count} {plural(count, 'жалоба', 'жалобы', 'жалоб')} от {entry['reporters']} "
                         f"{plural(entry['reporters'], 'игрока', 'игроков', 'игроков')} — {reasons}")
            else:
                head += ": жалоб нет"
            lines.append(head)
            for report in entry["reports"][-shown:]:
                words = f"«{report['text']}»" if report["text"] else "на игрока, без реплики"
                lines.append(f"      {when(report['t'])}  {REPORT_NAMES.get(report['reason'], report['reason'])}: {words}")
            if count > shown:
                lines.append(f"      … и ещё {count - shown} раньше")
            did = []
            if entry["purrs"]:
                did.append(f"замурлыкан {entry['purrs']} {plural(entry['purrs'], 'раз', 'раза', 'раз')}")
            if entry["lines"]:
                did.append(f"реплик замурлыкано {entry['lines']}")
            if entry["purr_until"]:
                did.append(f"сейчас мурчит до {when(entry['purr_until'])}")
            if did:
                lines.append("    модератор: " + "; ".join(did))
            for mark in entry["owner"][-shown:]:
                lines.append(f"    нужен взгляд взрослого: {CATEGORY_NAMES.get(mark['category'], mark['category'])} "
                             f"({when(mark['t'])})")
            if entry["ban"]:
                why = f" — «{entry['ban']['why']}»" if entry["ban"]["why"] else ""
                lines.append(f"    вход закрыт до {when(entry['ban']['until'])}{why}")
            elif not entry["tag"]:
                lines.append("    метки для запрета нет: у игрока профиль без номера, или запись сделана до версии с метками")
    lines += ["", "Закрыть вход:  constellation.py ban <метка> --days 7 --why \"за что\"",
              "Открыть:       constellation.py unban <метка>",
              "Снять срок:    constellation.py pardon <мир> <метка в мире>",
              f"Все жалобы и разговоры, как их видел модератор: {moderation_dir(config)}/<мир>/ — "
              "reports.jsonl и journal.jsonl"]
    return lines


def show_reports(config, days):
    for line in summary_lines(config, time.time(), days):
        print(line)
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--config", default=DEFAULT_CONFIG, help="файл настроек созвездия (TOML)")
    parser.add_argument("--kit", default=str(Path(__file__).resolve().parent),
                        help="папка с autoupdate.py и glitch-autoupdate.service (по умолчанию — рядом со скриптом)")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("plan", help="что будет сделано; ничего не меняет")
    apply_parser = commands.add_parser("apply", help="привести сервер к настройкам")
    apply_parser.add_argument("--force", action="store_true", help="перезапускать миры, даже если в них игроки")
    commands.add_parser("status", help="что сейчас работает")
    public_parser = commands.add_parser("public", help="вписать внешний адрес мира")
    public_parser.add_argument("world")
    public_parser.add_argument("address")
    commands.add_parser("worlds", help="блок worlds для файла канала: адреса миров для сборки из магазина")
    reports_parser = commands.add_parser("reports", help="жалобы игроков и решения модератора — сводка по мирам")
    reports_parser.add_argument("--days", type=int, default=30, help="за сколько дней (по умолчанию 30 — дольше записи не хранятся)")
    ban_parser = commands.add_parser("ban", help="закрыть игроку вход во все миры созвездия")
    ban_parser.add_argument("tag", help="метка игрока из сводки reports")
    ban_parser.add_argument("--days", type=float, default=7.0, help="на сколько суток (по умолчанию 7)")
    ban_parser.add_argument("--forever", action="store_true", help="без срока")
    ban_parser.add_argument("--why", default="", help="за что — для себя: игроку причину не называют")
    unban_parser = commands.add_parser("unban", help="открыть игроку вход")
    unban_parser.add_argument("tag")
    commands.add_parser("bans", help="кому вход закрыт сейчас")
    pardon_parser = commands.add_parser("pardon", help="снять с игрока срок замурлыкивания в мире")
    pardon_parser.add_argument("world")
    pardon_parser.add_argument("token", help="метка игрока «в мире» из сводки reports")
    args = parser.parse_args(argv)
    config = load(args.config)
    kit = Path(args.kit)
    if args.command == "plan":
        print_plan(plan(config, kit))
        return 0
    if args.command == "apply":
        try:
            return apply(config, kit, args.force)
        except RuntimeError as error:
            print(f"Не вышло. {error}", file=sys.stderr)
            return 1
    if args.command == "status":
        return show_status(config)
    if args.command == "worlds":
        return show_channel_worlds(config)
    if args.command == "reports":
        return show_reports(config, max(1, args.days))
    if args.command == "ban":
        return ban(config, args.tag, FOREVER_DAYS if args.forever else args.days, args.why)
    if args.command == "unban":
        return unban(config, args.tag)
    if args.command == "bans":
        return show_bans(config)
    if args.command == "pardon":
        return pardon(config, args.world, args.token)
    return set_public(config, args.world, args.address)


if __name__ == "__main__":
    sys.exit(main())
