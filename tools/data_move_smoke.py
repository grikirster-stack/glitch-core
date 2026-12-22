"""Переезд папки данных в настоящих процессах игры (scripts/core/data_move.gd).

Проект переименован, папка данных — тоже: …/app_userdata/ГЛИТЧ-КОРЕ → …/app_userdata/Мур-Глитч.
Здесь игра и выделенный сервер запускаются как у игрока — без --test и --script, — и
проверяется то, чего не видно на временных папках в tools/data_move_test.gd:

  * перенос идёт до первой автозагрузки, которая читает user://;
  * игрок: всё переехало байт в байт, прежней папки нет, второй запуск ничего не трогает;
  * выделенный сервер остаётся в прежней папке и по-настоящему читает и пишет в неё
    (user:// перенаправляется настройками проекта — это и есть проверка, что движок
    по-прежнему читает их при каждом обращении к user://);
  * игра рядом с сервером никуда не уезжает;
  * переезд сервера руками, как в docs/server.md.

Каждая проверка идёт в песочнице: APPDATA и XDG_DATA_HOME указывают на временный каталог,
папку данных игрока на этой машине процессы не видят.

    python3 -B tools/data_move_smoke.py [--godot путь/к/godot]
"""
import argparse
import hashlib
import os
import re
import shutil
import socket
import subprocess
import tempfile
import time
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
OLD_NAME = "ГЛИТЧ-КОРЕ"
NEW_NAME = "Мур-Глитч"
MARK = "moved_here.cfg"
GUARD = "server_here.txt"
STOP = "server_stop"
ENV = "MURGLITCH_USER_DIR"
ENGINE_DIRS = ("logs", "shader_cache", "vulkan")
READY = r"СЕРВЕР: «.*» ждёт игроков на порту \d+"
WORLD = "Переезд"
SLOT = f"mp_{WORLD}_auto"


def engine(path):
    # В Windows _console.exe — обёртка: после kill() движок под ней остаётся жить.
    executable = Path(path)
    if executable.name.endswith("_console.exe"):
        plain = executable.with_name(executable.name.removesuffix("_console.exe") + ".exe")
        if plain.is_file():
            return str(plain.resolve())
    return str(path)


def data_dir(box, name):
    """Папка данных игры в песочнице — так же, как её складывает движок."""
    return Path(box) / ("Godot" if os.name == "nt" else "godot") / "app_userdata" / name


def environment(box, extra=None):
    env = {**os.environ, "APPDATA": str(box), "XDG_DATA_HOME": str(box)}
    env.pop(ENV, None)
    env.update(extra or {})
    return env


def command(godot, *game_args):
    return [godot, "--headless", "--path", str(PROJECT), "--audio-driver", "Dummy", "--", *game_args]


def play(godot, box, extra=None):
    """Запуск игры, который сам выходит до построения мира. Итог — всё, что она напечатала.

    --real-files: без окна из исходников игра считает себя прогоном и файлы игрока не трогает
    (TestEnv.is_test_run), а здесь проверяется как раз игрок."""
    result = subprocess.run(command(godot, "--real-files", "--lore-dump", "--seed=1"), env=environment(box, extra),
                            capture_output=True, timeout=120)
    output = result.stdout.decode("utf-8", errors="replace") + result.stderr.decode("utf-8", errors="replace")
    assert result.returncode == 0, f"игра вышла с кодом {result.returncode}\n{output[-1500:]}"
    return output


def data_lines(output):
    return [line for line in output.splitlines() if line.startswith("ДАННЫЕ:")]


class Server:
    """Выделенный сервер в песочнице: ждём строку запуска, гасим файлом остановки."""

    def __init__(self, godot, box):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        self.log = Path(box) / f"server-{port}.log"
        self.output = self.log.open("wb")
        self.process = subprocess.Popen(
            command(godot, f"--server={port}", "--mp-bind=127.0.0.1", "--no-upnp", "--seed=31337",
                    f"--name={WORLD}", "--max=2"),
            env=environment(box), stdout=self.output, stderr=subprocess.STDOUT)

    def __enter__(self):
        return self

    def __exit__(self, *failure):
        self.kill()

    def text(self):
        return self.log.read_text(encoding="utf-8", errors="replace")

    def wait(self, pattern, seconds=90):
        """Ждать строку в журнале сервера. Итог — весь журнал на этот момент."""
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if re.search(pattern, self.text()):
                return self.text()
            if self.process.poll() is not None:
                break
            time.sleep(0.2)
        raise AssertionError(f"в журнале сервера нет «{pattern}»\n{self.text()[-2500:]}")

    def stop(self, stop_file, seconds=45):
        """Остановка с сохранением: файл должен быть новее запуска сервера (счёт на секунды)."""
        time.sleep(1.2)
        stop_file.write_text("stop", encoding="utf-8")
        try:
            code = self.process.wait(timeout=seconds)
        except subprocess.TimeoutExpired:
            raise AssertionError(f"сервер не заметил файл остановки {stop_file}\n{self.text()[-2500:]}")
        assert code == 0, f"сервер вышел с кодом {code}\n{self.text()[-2500:]}"
        return self.text()

    def kill(self):
        if self.process.poll() is None:
            self.process.kill()
            self.process.wait()
        if not self.output.closed:
            self.output.close()


def fill_old(old):
    """Прежняя папка игрока: профиль, сохранение, вложенные папки и то, что завёл движок."""
    files = {
        "profile.cfg": "[cat]\nfish=42\nlook=73\n".encode(),
        "save_1.sav": bytes(range(256)) * 40,
        "playtest/2026-11-30_вечер.md": "первый вечер\n".encode(),
        "universe_Мурра/snow/save_snow.sav": b"\x00snow\xff" * 100,
        "logs/godot.log": "старый журнал\n".encode(),
        "shader_cache/a/b.cache": b"cache",
    }
    for name, payload in files.items():
        path = old / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(payload)
    past = time.time() - 3 * 24 * 3600       # сохранения трёхдневной давности
    for name in files:
        os.utime(old / name, (past, past))
    return files


def snapshot(root, skip=()):
    """Файлы папки данных без того, что движок пишет сам: {имя: (хэш, секунда изменения)}."""
    out = {}
    for path in sorted(root.rglob("*")):
        name = path.relative_to(root).as_posix()
        if path.is_file() and name.split("/")[0] not in ENGINE_DIRS and name not in skip:
            out[name] = (hashlib.sha256(path.read_bytes()).hexdigest(), int(path.stat().st_mtime))
    return out


def intact(before, after):
    """Все прежние файлы на месте и не изменились (новые рядом — можно)."""
    return all(after.get(name) == value for name, value in before.items())


def check_fresh(godot, box):
    lines = data_lines(play(godot, box))
    new = data_dir(box, NEW_NAME)
    assert not lines, lines
    assert new.is_dir() and not (new / MARK).exists() and not data_dir(box, OLD_NAME).exists()
    print("  OK   свежая установка: переезжать нечему, игра молчит")


def check_player(godot, box):
    old, new = data_dir(box, OLD_NAME), data_dir(box, NEW_NAME)
    files = fill_old(old)
    before = snapshot(old)
    assert set(before) == {name for name in files if name.split("/")[0] not in ENGINE_DIRS}
    # Тестовый прогон до первого настоящего запуска: его процесс-ребёнок оставил в новой
    # папке пустой профиль под настоящим именем.
    new.mkdir(parents=True)
    (new / "profile.cfg").write_text("[cat]\nfish=0\n", encoding="utf-8")

    lines = data_lines(play(godot, box))
    assert len(lines) == 1 and "папка игры переехала" in lines[0] and "перенесено записей: 4" in lines[0], lines
    assert not old.exists(), f"прежняя папка осталась: {sorted(p.name for p in old.iterdir())}"
    # Профиль игра открывает при запуске и вправе дописать в него своё: сверяем его по
    # содержимому, остальное — байт в байт и по времени.
    after = snapshot(new, skip=(MARK,))
    aside = [name for name in after if re.fullmatch(r"profile\.cfg\.\d+\.bak", name)]
    assert len(aside) == 1 and "fish=0" in (new / aside[0]).read_text(encoding="utf-8"), sorted(after)
    assert "отложено как .bak: profile.cfg" in lines[0], lines
    del after[aside[0]]
    assert set(after) == set(before), sorted(set(after) ^ set(before))
    changed = [name for name in before if after[name] != before[name] and name != "profile.cfg"]
    assert not changed, f"после переезда изменились: {changed}"
    profile = (new / "profile.cfg").read_text(encoding="utf-8")
    assert "fish=42" in profile and "look=73" in profile, f"игра завела профиль заново:\n{profile}"
    assert (new / MARK).is_file()
    assert not (new / "shader_cache").exists(), "кэш шейдеров прежней папки переехал вместе с данными"
    print("  OK   игрок: всё переехало байт в байт, время файлов прежнее, прежней папки нет")
    print("  OK   игрок: автозагрузки открыли уже переехавший профиль (рыбки и окрас на месте)")
    print("  OK   игрок: пустой профиль, оставленный тестовым прогоном, отложен как .bak")

    settled = snapshot(new)
    assert not data_lines(play(godot, box))
    assert snapshot(new) == settled and not old.exists()
    print("  OK   игрок: второй запуск ничего не переносит и ничего не пишет в журнал")


def check_server(godot, box):
    old, new = data_dir(box, OLD_NAME), data_dir(box, NEW_NAME)
    saved_line = f"автосохранение «{SLOT}» \\(остановка\\)"
    loaded_line = f"загружено сохранение «{SLOT}»"

    # Сохранение мира делает сам сервер — на новой установке, в новой папке.
    with Server(godot, box) as server:
        text = server.wait(READY)
        assert not data_lines(text), data_lines(text)
        text = server.stop(new / STOP)
        assert re.search(saved_line, text), text[-1500:]
    assert (new / f"save_{SLOT}.sav").is_file() and not old.exists()
    print("  OK   сервер, новая установка: мир сохранён в новой папке")

    # Сервер, поставленный до переименования: его данные — в прежней папке.
    for name in ENGINE_DIRS:
        shutil.rmtree(new / name, ignore_errors=True)
    new.rename(old)
    was = (old / f"save_{SLOT}.sav").stat().st_mtime_ns

    with Server(godot, box) as server:
        text = server.wait(loaded_line)
        text = server.wait(READY)
        lines = data_lines(text)
        assert len(lines) == 1 and "остаёмся в прежней папке" in lines[0] and "выделенный сервер" in lines[0], lines
        stop_line = next(line for line in text.splitlines() if "остановить с сохранением" in line)
        assert stop_line.rstrip().endswith(f"{OLD_NAME}/{STOP}"), stop_line
        assert (old / GUARD).is_file()
        text = server.stop(old / STOP)
        assert re.search(saved_line, text), text[-1500:]
    assert (old / f"save_{SLOT}.sav").stat().st_mtime_ns > was, "сохранение при остановке легло не в прежнюю папку"
    assert not list(new.glob("save_*")) and not (new / MARK).exists() and not (new / STOP).exists()
    print("  OK   сервер остаётся в прежней папке: читает сохранение оттуда, пишет туда, файл остановки там же")

    # Игра на той же учётной записи: метка сервера — никуда не уезжаем.
    world = snapshot(old)
    lines = data_lines(play(godot, box))
    assert len(lines) == 1 and "остаёмся в прежней папке" in lines[0] and GUARD in lines[0], lines
    assert intact(world, snapshot(old)) and not (new / MARK).exists()
    print("  OK   игра рядом с сервером остаётся в его папке")

    # Переезд руками (docs/server.md): в новой папке только журналы — убрать, прежнюю переименовать.
    shutil.rmtree(new)
    old.rename(new)
    with Server(godot, box) as server:
        text = server.wait(loaded_line)
        text = server.wait(READY)
        assert not data_lines(text), data_lines(text)
        text = server.stop(new / STOP)
        assert re.search(saved_line, text) and not old.exists(), text[-1500:]
    print("  OK   после переезда руками сервер работает в новой папке и больше ничего не спрашивает")


def check_inherited(godot, box):
    old, new = data_dir(box, OLD_NAME), data_dir(box, NEW_NAME)
    fill_old(old)
    before = snapshot(old)
    rest = {name: value for name, value in before.items() if name != "profile.cfg"}

    # Родитель остался в прежней папке: ребёнок работает в ней же — профиль открывает там.
    lines = data_lines(play(godot, box, {ENV: old.as_posix()}))
    assert not lines, lines
    assert intact(rest, snapshot(old)) and not (new / MARK).exists(), "ребёнок перевёз данные сам"
    assert "fish=42" in (old / "profile.cfg").read_text(encoding="utf-8") and not (new / "profile.cfg").exists()

    # Родитель работает в новой папке (тестовый прогон): ребёнок прежнюю не трогает вовсе.
    settled = snapshot(old)
    lines = data_lines(play(godot, box, {ENV: new.as_posix()}))
    assert not lines, lines
    assert snapshot(old) == settled and not (new / MARK).exists(), "ребёнок перевёз данные сам"
    print("  OK   решение родителя (переменная окружения) ребёнок не пересматривает")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default="godot")
    args = parser.parse_args()
    godot = engine(args.godot)
    print("== Переезд папки данных: настоящие процессы ==")
    for check in (check_fresh, check_player, check_server, check_inherited):
        with tempfile.TemporaryDirectory(prefix="murglitch-data-", ignore_cleanup_errors=True) as box:
            check(godot, Path(box))
    print("ИТОГ: переезд папки данных проверен")


if __name__ == "__main__":
    main()
