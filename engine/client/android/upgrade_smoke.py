"""Проверка обновления на чистом эмуляторе: upgrade_smoke.py прежний.apk новый.apk."""
import argparse
from pathlib import Path
import re
import subprocess
import time

from smoke import call, check, focus, numbers, wait_for_launcher


PACKAGE = "com.glitchcore.game"
ACTIVITY = "com.glitchcore.episode.Episode"
DATA = "/data/data/" + PACKAGE
FILES = DATA + "/files"
SAVES = Path(__file__).resolve().parents[3] / "tools" / "fixtures" / "saves"
PROFILE = """[profile]
nick="Барсик"
look=12

[wallet]
fish=147

[campaign]
done=PackedStringArray("postcard")
stars={"postcard": 3}
""".encode()


def emulator():
    devices = subprocess.check_output(["adb", "devices"], text=True, timeout=30)
    rows = [line.split() for line in devices.splitlines()[1:] if line.strip()]
    check(len(rows) == 1 and rows[0][1:] == ["device"] and re.fullmatch(r"emulator-\d+", rows[0][0]),
          "Для проверки нужен единственный подключённый эмулятор")
    serial = rows[0][0]

    def adb(*args, binary=False, data=None, timeout=60):
        answer = call(serial, *args, data=data, timeout=timeout)
        return answer if binary else answer.decode("utf-8", "replace").strip()

    check(adb("shell", "getprop", "ro.kernel.qemu") == "1"
          and adb("shell", "getprop", "ro.build.version.sdk") == "35"
          and adb("shell", "getprop", "ro.product.cpu.abi") == "x86_64",
          "Нужен эмулятор Android API 35 x86_64")
    check(not adb("shell", "pm", "list", "packages", "-u", PACKAGE),
          "На устройстве уже есть игра, проверка остановлена")
    # При перезапуске adbd эмулятор ненадолго пропадает из списка, а сразу после загрузки может и не послушаться.
    deadline = time.monotonic() + 60
    while True:
        adb("wait-for-device")
        try:
            if adb("shell", "id", "-u") == "0":
                break
            adb("root")
        except subprocess.CalledProcessError:
            pass
        check(time.monotonic() < deadline, "Для данных игры нужен образ google_apis с adb root")
        time.sleep(0.5)
    adb("shell", f"test ! -e {DATA}")
    wait_for_launcher(adb)
    return adb


def install(adb, apk, previous=None):
    flags = [] if previous is None else ["-r"]
    result = adb("install", *flags, apk, timeout=300)
    check("Success" in result.splitlines(), result)
    details = adb("shell", "dumpsys", "package", PACKAGE)
    activity = "com.godot.game.GodotAppLauncher" if previous is None else ACTIVITY
    version = re.search(r"\bversionCode=(\d+)", details)
    check(version and activity in details, f"В {PACKAGE} не найдено приложение {activity}")
    code = int(version[1])
    if previous is not None:
        check(code > previous, f"Версия не выросла: {previous} → {code}")
        check("DEBUGGABLE" not in details, "Для обновления собран отладочный APK")
    print(f"{activity} versionCode={code}", flush=True)
    return code


def prepare(adb):
    """Расположение, владелец и метка доступа как в tools/release/check_android_start.py."""
    original = {
        "save_s_Garden.sav": (SAVES / "v0.60.0.sav").read_bytes(),
        "save_1.sav": (SAVES / "v0.93.4.sav").read_bytes(),
        # Битый мир не мешает остальным.
        "save_2.sav": b"GCSV",
        "profile.cfg": PROFILE,
    }
    adb("shell", f"mkdir -p {FILES}")
    for name, data in original.items():
        path = f"{FILES}/{name}"
        adb("shell", "-T", f"test ! -e {path} && cat > {path}", data=data)
    # «Продолжить» должно вести в последний мир независимо от порядка обхода папки.
    paths = " ".join(f"{FILES}/{name}" for name in original)
    adb("shell", f"set -e; touch -t 202401011200 {FILES}/save_s_Garden.sav;"
                 f" chown $(stat -c %u:%g {DATA}) {FILES} {paths};"
                 f" chcon $(stat -c %C {DATA}) {FILES} {paths}; chmod 660 {paths}")
    return original


def read(adb, name):
    return adb("exec-out", "cat", f"{FILES}/{name}", binary=True)


def check_original(adb, original):
    for name, data in original.items():
        check(read(adb, name) == data, f"Изменён исходный файл Godot {name}")


def copies(adb):
    check(read(adb, "worlds/upgrade-v1") == b"profile", "Перенос профиля не завершился")
    check(read(adb, "worlds/godot/Мур-Глитч/profile.cfg") == PROFILE, "Потерян профиль Godot")
    names = adb("shell", f"cd {FILES}/worlds && ls -1 *.mgw").splitlines()
    check(sorted(names) == ["1.mgw", "s_Garden.mgw"], f"Слоты после переноса: {names}")
    files = [read(adb, "worlds/" + name) for name in sorted(names)]
    check(all(data.startswith(b"MGRW") for data in files) and files[0] != files[1],
          "Не получились два разных мира Rust")
    return files


def play(adb, saved=None):
    """По журналу именно этого запуска дождаться кадра, касаний и записи при сворачивании."""
    # Проверяем тот же компонент, который запомнил рабочий стол до обновления.
    adb("shell", "am", "start", "-W", "-n", PACKAGE + "/com.godot.game.GodotAppLauncher", timeout=120)
    pid = adb("shell", "pidof", PACKAGE)

    def events():
        lines = adb("logcat", "-d", "--pid=" + pid, "-v", "raw", "-s", "MurEpisode:I").splitlines()
        for line in lines:
            check(not line.startswith("ERROR "), line)
        return lines

    def wait(kind, offset=0):
        deadline = time.monotonic() + 75
        while True:
            lines = events()[offset:]
            for line in reversed(lines):
                if line.startswith(kind + " "):
                    print(line, flush=True)
                    return numbers(line.split(" ", 1)[1])
            check(time.monotonic() < deadline, f"Нет события {kind}. Журнал: {lines}")
            time.sleep(0.3)

    def press(x, y):
        lines = events()
        area = next(line for line in reversed(lines) if line.startswith("AREA "))
        left, top, width, height, wide, tall = map(float, area.split()[1:])
        px = round(left + width * (x + (wide - 640) / 2) / wide)
        py = round(top + height * (y + (tall - 360) / 2) / tall)
        adb("shell", "input", "tap", str(px), str(py))
        return wait("RELEASE", len(lines))

    menu = wait("FRAME")
    check(menu.get("menu") == 1 and menu.get("worlds") == 3, f"Видно не все миры: {menu}")
    before = copies(adb)
    check(saved is None or before == saved, "При перезапуске миры перенеслись заново")
    for _ in range(40):
        if any(PACKAGE in line for line in focus(adb)):
            break
        time.sleep(0.3)
    else:
        raise RuntimeError("Игра не получила фокус")
    # Дождаться последнего AREA после скрытия системных панелей.
    time.sleep(1)
    check(press(468, 300).get("chapter") == 2, "Сброшено прохождение первой главы")
    check("chapter" not in press(510, 329), "Не закрылись «Главы»")
    world = press(372, 300)
    check(world.get("world") == 31337 and world.get("bag", 0) > 0 and "chapter" not in world,
          f"«Продолжить» не открыло прежний мир: {world}")
    # Точка входа — именно те байты, которые игра открыла до расчёта «Пока тебя не было».
    check(read(adb, "worlds/history/1.mgw/e1.mgw") == before[0], "Открыта другая версия мира")
    time.sleep(1)
    offset = len(events())
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    paused = wait("PAUSE", offset)
    check(paused.get("world") == 31337 and wait("STOP", offset) == paused, "Мир не ушёл в фон")
    after = copies(adb)
    check(after[0] != before[0] and after[1] == before[1], "Записан не тот слот")
    adb("shell", "am", "force-stop", PACKAGE)
    return after


def reboot(adb):
    """Перезагрузка стирает будильники телефона, и поставленный зов приёмник заводит заново."""
    folder, bell = DATA + "/shared_prefs", ACTIVITY.rsplit(".", 1)[0] + ".Bell"
    tomorrow = (int(time.time()) + 86400) * 1000
    plan = f'<map><long name="at" value="{tomorrow}" /><string name="words">Буся ждёт лакомств.</string></map>'
    adb("shell", "-T", f"mkdir -p {folder} && cat > {folder}/bell.xml"
                       f" && chown -R $(stat -c %u:%g {DATA}) {folder} && chcon -R $(stat -c %C {DATA}) {folder}",
        data=plan.encode())
    check(bell not in adb("shell", "dumpsys", "alarm"), "Будильник стоит ещё до перезагрузки")
    adb("shell", "am", "broadcast", "--include-stopped-packages", "-a", "android.intent.action.BOOT_COMPLETED",
        "-n", f"{PACKAGE}/{bell}")
    deadline = time.monotonic() + 30
    while bell not in adb("shell", "dumpsys", "alarm"):
        check(time.monotonic() < deadline, "После перезагрузки зов не поставлен заново")
        time.sleep(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path)
    parser.add_argument("upgrade", type=Path)
    args = parser.parse_args()
    check(args.previous.is_file() and args.upgrade.is_file(), "Нужны файлы обоих APK")
    adb = emulator()
    code = install(adb, args.previous)
    original = prepare(adb)
    check_original(adb, original)
    install(adb, args.upgrade, code)
    check_original(adb, original)
    saved = play(adb)
    check_original(adb, original)
    play(adb, saved)
    check_original(adb, original)
    reboot(adb)
    print("Оба мира и профиль на месте, запись и повторный вход проверены. Зов пережил перезагрузку.")


if __name__ == "__main__":
    main()
