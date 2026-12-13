"""Старт выделенного сервера из сохранения — настоящими процессами (scripts/main.gd, #960).

Служба мира после обновления должна успеть подтвердить загрузку сохранения, пока её ждёт
автообновление (tools/server/autoupdate.py). На старте сервер делал лишнее: строил мир по
случайному сиду, а потом ещё раз — по сиду сохранения; заводил тысячи тайлов для показа и
заполнял ими слой, хотя без окна рисовать некому. Здесь сервер запускается как у хозяина — без
--test и --script — и проверяется:

  * первый запуск: новый мир строится один раз, слой тайлов не заполняется (sync — нули),
    при остановке мир сохранён;
  * второй запуск (с другим --seed=): мир строится один раз и сразу по сиду сохранения,
    сохранение загружено — быстро, без второй сборки мира;
  * третий запуск: сохранение, записанное после такой загрузки, читается снова;
  * --new-world: прежнее сохранение отложено, мир новый — по сиду из флага.

Слой тайлов не заполняет только сервер без окна (--server под --headless). Игра и сервер с
окном рисуют, как рисовали: это держат остальные сценарии — они идут со слоем тайлов.

Каждая проверка идёт в песочнице: APPDATA и XDG_DATA_HOME указывают на временный каталог.

    python3 -B tools/server_boot_smoke.py [--godot путь/к/godot]
"""
import argparse
import os
import re
import shutil
import socket
import subprocess
import tempfile
import time
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
STOP = "server_stop"
WORLD = "Старт"
SLOT = f"mp_{WORLD}_auto"
READY = r"СЕРВЕР: «.*» ждёт игроков на порту \d+"
BUILT = r"\[Мир\] генерация: gen=(\d+) мс astar=\d+ мс sync=(\d+) мс"
LORE = r"\[Lore\] сид=(\d+)"
LOADED = rf"СЕТЬ: загружено сохранение «{SLOT}» \(([0-9.]+) мс\)"
SAVED = rf"автосохранение «{SLOT}» \(остановка\)"
# Слой тайлов на сервере без окна не заполняется: его «sync» — доли миллисекунды. С тайлами
# он занимает десятки миллисекунд и на быстрой машине.
SYNC_MAX_MS = 5


def engine(path):
    # В Windows _console.exe — обёртка: после kill() движок под ней остаётся жить.
    executable = Path(path)
    if executable.name.endswith("_console.exe"):
        plain = executable.with_name(executable.name.removesuffix("_console.exe") + ".exe")
        if plain.is_file():
            return str(plain.resolve())
    return str(path)


def environment(box):
    return {**os.environ, "APPDATA": str(box), "XDG_DATA_HOME": str(box)}


def data_dir(box):
    """Папка данных игры в песочнице (её заводит сам сервер)."""
    found = [path for path in Path(box).glob("*/app_userdata/*") if path.is_dir()]
    assert len(found) == 1, f"папок данных в песочнице: {found}"
    return found[0]


class Server:
    """Выделенный сервер в песочнице: ждём строку в журнале, гасим файлом остановки."""

    def __init__(self, godot, box, *game_args):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        self.log = Path(box) / f"server-{port}-{time.monotonic_ns()}.log"
        self.output = self.log.open("wb")
        self.process = subprocess.Popen(
            [godot, "--headless", "--path", str(PROJECT), "--audio-driver", "Dummy", "--", f"--server={port}",
             "--mp-bind=127.0.0.1", "--no-upnp", f"--name={WORLD}", "--max=2", *game_args],
            env=environment(box), stdout=self.output, stderr=subprocess.STDOUT)

    def __enter__(self):
        return self

    def __exit__(self, *failure):
        self.kill()

    def text(self):
        return self.log.read_text(encoding="utf-8", errors="replace")

    def wait(self, pattern, seconds=120):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if re.search(pattern, self.text()):
                return self.text()
            if self.process.poll() is not None:
                break
            time.sleep(0.2)
        raise AssertionError(f"в журнале сервера нет «{pattern}»\n{self.text()[-2500:]}")

    def stop(self, stop_file, seconds=60):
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


def builds(text):
    """Сборки мира в журнале: [(мс на сборку, мс на слой тайлов)]."""
    return [(int(gen), int(sync)) for gen, sync in re.findall(BUILT, text)]


def clean(text):
    """В журнале нет ошибок скриптов и движка."""
    bad = [line for line in text.splitlines() if "SCRIPT ERROR" in line or line.startswith("ERROR")]
    assert not bad, "\n".join(bad[:8])


def check_boot(godot, box):
    # Новый мир: строится один раз, слой тайлов не заполняется.
    with Server(godot, box, "--seed=31337") as server:
        text = server.wait(READY)
        made = builds(text)
        assert len(made) == 1, f"новый мир собран {len(made)} раз(а)\n{text[-1500:]}"
        assert made[0][1] <= SYNC_MAX_MS, f"сервер без окна заполняет слой тайлов: sync={made[0][1]} мс"
        assert re.findall(LORE, text) == ["31337"], re.findall(LORE, text)
        folder = data_dir(box)
        text = server.stop(folder / STOP)
        assert re.search(SAVED, text), text[-1500:]
        clean(text)
    assert (folder / f"save_{SLOT}.sav").is_file()
    print(f"  OK   новый мир собран один раз, слой тайлов не заполняется (sync {made[0][1]} мс), мир сохранён")

    # Из сохранения, а во флагах — другой сид: мир строится один раз и сразу по сиду сохранения.
    with Server(godot, box, "--seed=4242") as server:
        text = server.wait(LOADED)
        text = server.wait(READY)
        made = builds(text)
        seeds = re.findall(LORE, text)
        took = float(re.search(LOADED, text).group(1))
        assert len(made) == 1, f"мир из сохранения собран {len(made)} раз(а) — должен один\n{text[-1500:]}"
        assert seeds == ["31337"], f"мир собран по сиду {seeds}, в сохранении — 31337"
        assert made[0][1] <= SYNC_MAX_MS, f"сервер без окна заполняет слой тайлов: sync={made[0][1]} мс"
        assert re.search(r"СЕТЬ: хост .* сид 31337", text), text[-1500:]
        text = server.stop(folder / STOP)
        assert re.search(SAVED, text), text[-1500:]
        clean(text)
    print(f"  OK   из сохранения мир собран один раз, по сиду сохранения; загрузка — {took:.0f} мс")

    # Третий запуск: то же сохранение читается снова — мир после первой загрузки записан целым.
    with Server(godot, box) as server:
        text = server.wait(LOADED)
        assert len(builds(text)) == 1 and re.findall(LORE, text) == ["31337"], text[-1500:]
        clean(text)
    print("  OK   сохранение, записанное после такой загрузки, читается снова")

    # --new-world: прежнее сохранение отложено, мир новый — по сиду из флага.
    with Server(godot, box, "--new-world", "--seed=4242") as server:
        text = server.wait(READY)
        assert "прежнее сохранение отложено" in text, text[-1500:]
        assert not re.search(LOADED, text), "сервер с --new-world загрузил прежнее сохранение"
        assert len(builds(text)) == 1 and re.findall(LORE, text) == ["4242"], text[-1500:]
        clean(text)
    print("  OK   --new-world: прежнее сохранение отложено, мир новый — по сиду из флага")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    args = parser.parse_args()
    godot = engine(shutil.which(args.godot) or args.godot)
    print("Старт выделенного сервера из сохранения:")
    with tempfile.TemporaryDirectory(prefix="glitch-boot-") as box:
        check_boot(godot, box)
    print("ИТОГ: старт сервера — проверки пройдены")


if __name__ == "__main__":
    main()
