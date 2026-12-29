"""На чистом эмуляторе: выпуск Rust ставится поверх прошлого и открывает тот же мир.

release_smoke.py прошлый.apk новый.apk — оба подписаны одним разовым ключом. Прошлого выпуска ещё нет — дайте новый
дважды: система поставит его поверх самого себя.
"""
import argparse
from pathlib import Path
import re
import subprocess
import time

from smoke import check, focus, numbers, wait_for_launcher


PACKAGE = "com.glitchcore.rust"
ACTIVITY = PACKAGE + "/com.glitchcore.episode.Episode"


def emulator():
    devices = subprocess.check_output(["adb", "devices"], text=True, timeout=30)
    names = re.findall(r"^(emulator-\d+)\s+device$", devices, re.MULTILINE)
    check(len(names) == 1, "Нужен один работающий эмулятор Android")

    def adb(*args, timeout=60):
        answer = subprocess.check_output(["adb", "-s", names[0], *args], timeout=timeout)
        return answer.decode("utf-8", "replace").strip()

    check(adb("shell", "getprop", "ro.kernel.qemu") == "1", "Только для эмулятора")
    check(not adb("shell", "pm", "list", "packages", PACKAGE), "Игра уже установлена, остановка без перезаписи")
    return adb


def install(adb, apk, previous=0):
    """Поставить APK, не удаляя прежний. Ответ — его versionCode."""
    result = adb("install", "-r", str(apk), timeout=300)
    check("Success" in result.splitlines(), result)
    details = adb("shell", "dumpsys", "package", PACKAGE)
    code = int(re.search(r"\bversionCode=(\d+)", details)[1])
    name = re.search(r"\bversionName=(\S+)", details)[1]
    check(code >= previous, f"Версия уменьшилась: {previous} → {code}")
    check("DEBUGGABLE" not in details, "Выпуск собран отладочным")
    print(f"{PACKAGE} {name} ({code})", flush=True)
    return code


class Game:
    """Один запуск: события читаем из журнала именно этого процесса."""

    def __init__(self, adb):
        self.adb = adb
        adb("shell", "am", "start", "-W", "-n", ACTIVITY, timeout=120)
        self.pid = adb("shell", "pidof", PACKAGE)
        self.menu = self.wait("FRAME")
        for _ in range(40):
            if any(PACKAGE in line for line in focus(adb)):
                break
            time.sleep(0.3)
        else:
            raise RuntimeError("Игра не получила фокус")
        # Последний AREA приходит после того, как спрячутся системные панели.
        time.sleep(1)

    def events(self):
        lines = self.adb("logcat", "-d", "--pid=" + self.pid, "-v", "raw", "-s", "MurEpisode:I").splitlines()
        for line in lines:
            check(not line.startswith("ERROR "), line)
        return lines

    def wait(self, kind, offset=0):
        deadline = time.monotonic() + 60
        while True:
            lines = self.events()[offset:]
            found = [line for line in lines if line.startswith(kind + " ")]
            if found:
                print(found[-1], flush=True)
                return numbers(found[-1].split(" ", 1)[1])
            check(time.monotonic() < deadline, f"Нет события {kind}. Журнал: {lines}")
            time.sleep(0.3)

    def press(self, x, y):
        """Коснуться точки меню: оно стоит посередине кадра."""
        lines = self.events()
        area = [line for line in lines if line.startswith("AREA ")][-1]
        left, top, width, height, wide, tall = map(float, area.split()[1:])
        self.adb("shell", "input", "tap", str(round(left + width * (x + (wide - 640) / 2) / wide)),
                 str(round(top + height * (y + (tall - 360) / 2) / tall)))
        return self.wait("RELEASE", len(lines))

    def save(self):
        """Записать мир из паузы: край, где только погуляли, сам в список миров не просится."""
        offset = len(self.events())
        self.adb("shell", "input", "keyevent", "KEYCODE_BACK")
        self.wait("BACK", offset)
        return self.press(476, 256)

    def leave(self):
        """Свернуть игру и закрыть её совсем."""
        offset = len(self.events())
        self.adb("shell", "input", "keyevent", "KEYCODE_HOME")
        paused = self.wait("PAUSE", offset)
        self.wait("STOP", offset)
        self.adb("shell", "am", "force-stop", PACKAGE)
        return paused


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path)
    parser.add_argument("release", type=Path)
    args = parser.parse_args()
    check(args.previous.is_file() and args.release.is_file(), "Нужны оба APK")
    adb = emulator()
    try:
        wait_for_launcher(adb)
        code = install(adb, args.previous)
        game = Game(adb)
        check(game.menu.get("menu") == 1 and game.menu.get("worlds") == 0, f"Не чистое меню: {game.menu}")
        world = game.press(384, 268)
        check(world.get("world") == 31337 and world.get("bag", 0) > 0, f"Мир не открылся: {world}")
        time.sleep(1)
        saved = game.save()
        game.leave()

        install(adb, args.release, code)
        game = Game(adb)
        check(game.menu.get("worlds") == 1, f"После обновления мир пропал: {game.menu}")
        again = game.press(372, 300)
        check(again.get("world") == saved["world"] and again.get("bag") == saved["bag"],
              f"«Продолжить» открыло другой мир: {again} вместо {saved}")
        game.leave()
    finally:
        adb("uninstall", PACKAGE)
    print("Выпуск обновился поверх прошлого, мир и рюкзак на месте.")


if __name__ == "__main__":
    main()
