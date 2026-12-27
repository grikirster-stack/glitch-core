#!/usr/bin/env python3
"""Запустить готовый APK на эмуляторе Android и пройти путь игрока (ADR-040, #1516).

Автотесты идут на компьютере и не заметят сборку, которая на телефоне не открывается или теряет
мир. Здесь с APK делают то же, что ребёнок: обновили игру поверх прежней, нажали «Продолжить»,
свернули и вернулись — не спеша, а потом сразу и на занятом телефоне, — закрыли и открыли снова.
Потом — самый первый запуск, где «Играть» нажато, пока игра ещё догружается.

Начинает прежний релиз: не открылся и он — дело в эмуляторе, а не в новой сборке.
Код 1 — сломана сборка, код 2 — подвёл эмулятор, и задание стоит перезапустить.
"""

import argparse
from contextlib import contextmanager
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import threading
import time
from typing import Callable, Iterator, NamedTuple
import zlib


PACKAGE = "com.glitchcore.game"
ACTIVITY = PACKAGE + "/com.godot.game.GodotAppLauncher"
DATA = "/data/data/" + PACKAGE
WORLD_FILE = DATA + "/files/save_1.sav"

# Что игра пишет в журнал: MainMenu, Late, World и Main._menu_load.
MENU = "МЕНЮ: первый кадр"
AWAKE = "МЕНЮ: игра догружена"
WORLD = "[Мир] генерация"
SAVED_WORLD = "сохранение «1»"
REFUSED = "не загружено"
# И калитка поверхности (android/SurfaceGate.java): стоит; придержала новую поверхность.
GATE = "SurfaceGate: стоит"
HELD = "SurfaceGate: поверхность отдана"

# Рамка кнопки, на которой стоит фокус меню: у «Играть» белая, у остальных — MainMenu.ACCENT.
PLAY_FRAME = (255, 255, 255)
CONTINUE_FRAME = (102, 242, 204)

EMULATOR_FLAGS = (
    "-cores", "4", "-memory", "4096", "-gpu", "swangle_indirect", "-no-snapshot", "-no-boot-anim",
    "-no-window", "-no-audio", "-camera-back", "none",
)
JOURNAL_TAGS = (
    "godot:V", "MurGlitch:V", "GLThread:W", "GLSurfaceView:W", "ActivityTaskManager:I",
    "ActivityManager:I", "AndroidRuntime:E", "libc:F", "*:S",
)
# Меню на эмуляторе открывается за 3–4 с (ADR-040, § 4). Вдвое дольше — лёгкий старт сломан.
SLOW_MENU = 10.0
# Столько секунд гостим на рабочем столе занятого телефона. Без калитки после половины таких
# отлучек экран оставался чёрным, а двухсекундная ловила его семь раз из восьми (ADR-040, § 8).
VISITS = (2.0, 1.0, 4.0, 2.0)

ROW = re.compile(r"\s*(\d+\.\d+)\s+(\d+)\s+\d+\s+[VDIWEF]\s+(.*?)\s*: (.*)$")
PROCESS = re.compile(r"Start proc (\d+):" + re.escape(PACKAGE) + "/")
ERROR = re.compile(r"\bERROR:|Parse Error")


class EmulatorTrouble(RuntimeError):
    """Подвёл эмулятор: о сборке это ничего не говорит."""


class GameTrouble(RuntimeError):
    """На телефоне сломана сборка."""


# ---------------------------------------------------------------- журнал телефона


class Row(NamedTuple):
    time: float
    pid: int
    tag: str
    text: str


def parse_row(line: str) -> Row | None:
    """Строка `adb logcat -v epoch`."""
    match = ROW.match(line)
    return Row(float(match[1]), int(match[2]), match[3], match[4]) if match else None


def troubles(rows: list[Row]) -> list[str]:
    """Сбои, зависания и ошибки игры. Падения чужих приложений эмулятора не в счёт."""
    own = {int(match[1]) for row in rows if (match := PROCESS.search(row.text))}
    found: list[str] = []
    for row in rows:
        hung = row.tag == "ActivityManager" and f"ANR in {PACKAGE}" in row.text
        fell = row.pid in own and row.tag in ("AndroidRuntime", "libc")
        wrong = row.pid in own and row.tag == "godot" and ERROR.search(row.text)
        if (hung or fell or wrong) and row.text not in found:
            found.append(row.text)
    return found


# ---------------------------------------------------------------- снимок экрана


class Picture:
    """Снимок экрана: по четыре байта на точку, красный первым."""

    STEP = 8         # через столько точек смотрим строку
    BUTTON = 200     # короче — не край кнопки, а буква или стрелка
    EMPTY = 25       # меньше цветов в середине — экран пуст

    def __init__(self, width: int, height: int, pixels: bytes) -> None:
        self.width = width
        self.height = height
        self.pixels = pixels

    @classmethod
    def read(cls, raw: bytes) -> "Picture":
        """Ответ screencap без сжатия: ширина, высота, формат, а в новых Android и палитра."""
        width, height = struct.unpack("<II", raw[:8]) if len(raw) > 8 else (0, 0)
        size = width * height * 4
        if not size or not 12 <= len(raw) - size <= 16:
            raise EmulatorTrouble(f"снимок экрана не удался: {raw[:200]!r}")
        return cls(width, height, raw[len(raw) - size:])

    def colour(self, x: int, y: int) -> tuple[int, ...]:
        at = (y * self.width + x) * 4
        return tuple(self.pixels[at:at + 3])

    def empty(self) -> bool:
        """Пусто ли в середине. По краям могут стоять кнопки и над чёрным экраном."""
        seen = {
            self.colour(x, y)
            for y in range(self.height // 4, self.height * 3 // 4, 16)
            for x in range(self.width // 4, self.width * 3 // 4, 16)
        }
        return len(seen) < self.EMPTY

    def edge(self, y: int, colour: tuple[int, int, int]) -> tuple[int, int] | None:
        """Самая длинная черта этого цвета в строке y — (слева, справа)."""
        best: tuple[int, int] | None = None
        begin: int | None = None
        for x in range(0, self.width + self.STEP, self.STEP):
            same = x < self.width and all(
                abs(have - want) <= 24 for have, want in zip(self.colour(x, y), colour))
            if same and begin is None:
                begin = x
            elif not same and begin is not None:
                if x - begin >= self.BUTTON and (best is None or x - begin > best[1] - best[0]):
                    best = (begin, x - self.STEP)
                begin = None
        return best

    def button(self, colour: tuple[int, int, int]) -> tuple[int, int] | None:
        """Середина нижней кнопки в рамке этого цвета."""
        edges: list[tuple[int, tuple[int, int]]] = []
        for y in range(self.height):
            if edge := self.edge(y, colour):
                if edges and y - edges[-1][0] <= 4:   # рамка толщиной в несколько точек
                    edges.pop()
                edges.append((y, edge))
        if len(edges) < 2:
            return None
        (top, (left, right)), (bottom, _) = edges[-2:]
        return (left + right) // 2, (top + bottom) // 2

    def png(self) -> bytes:
        def part(kind: bytes, body: bytes) -> bytes:
            return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

        size = self.width * 4
        lines = b"".join(
            b"\0" + self.pixels[at:at + size] for at in range(0, len(self.pixels), size))
        return (
            b"\x89PNG\r\n\x1a\n"
            + part(b"IHDR", struct.pack(">IIBBBBB", self.width, self.height, 8, 6, 0, 0, 0))
            + part(b"IDAT", zlib.compress(lines, 6))
            + part(b"IEND", b""))


# ---------------------------------------------------------------- телефон


def adb(*args: object, timeout: float = 60) -> bytes:
    """Команда телефону. Ответ — вместе с ошибками: по нему и видно, что вышло."""
    try:
        return subprocess.run(
            ["adb", *map(str, args)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout,
        ).stdout
    except subprocess.TimeoutExpired:
        raise EmulatorTrouble(f"телефон не ответил за {timeout:.0f} с: {args}") from None


def shell(command: str) -> str:
    return adb("shell", command).decode("utf-8", "replace").strip()


def key(name: str) -> None:
    shell("input keyevent KEYCODE_" + name)


def focus() -> str:
    """Окно, которому достаются касания и клавиши."""
    return " ".join(
        line.strip() for line in shell("dumpsys window").splitlines() if "mCurrentFocus" in line)


def pid() -> str:
    return shell("pidof " + PACKAGE)


def until(ready: Callable[[], bool], seconds: float) -> bool:
    deadline = time.monotonic() + seconds
    while not ready():
        if time.monotonic() > deadline:
            return False
        time.sleep(0.2)
    return True


@contextmanager
def slow_phone() -> Iterator[list[subprocess.Popen]]:
    """Телефон послабее: пустые циклы отбирают у эмулятора процессор, и кадры игры тянутся."""
    loops = [subprocess.Popen([sys.executable, "-c", "while True: pass"]) for _ in range(4)]
    try:
        yield loops
    finally:
        for loop in loops:
            loop.kill()
            loop.wait()


class Phone:
    """Эмулятор с экраном 20:9, как у нынешних телефонов. Снимки и журнал — в папку out."""

    def __init__(self, avd: str, out: Path) -> None:
        self.avd = avd
        self.out = out
        self.rows: list[Row] = []
        self.processes: list[subprocess.Popen] = []   # эмулятор и чтение журнала

    def boot(self) -> None:
        if not (self._start() or self._start()):
            raise EmulatorTrouble("эмулятор не загрузился и со второго раза")
        adb("root")   # без этого мир в данные игры не положить
        if not until(lambda: shell("id -u") == "0", 60):
            raise EmulatorTrouble("эмулятор не даёт прав на данные игры")
        key("WAKEUP")
        for command in (
            "wm dismiss-keyguard",
            "settings put secure immersive_mode_confirmations confirmed",
            "settings put global window_animation_scale 0",
            "settings put global transition_animation_scale 0",
            "settings put global animator_duration_scale 0",
            "wm size 720x1600",
            "wm density 280",
        ):
            shell(command)
        self._rest()
        journal = subprocess.Popen(
            ["adb", "logcat", "-v", "epoch", *JOURNAL_TAGS],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.processes.append(journal)
        threading.Thread(target=self._read, args=(journal,), daemon=True).start()

    def _start(self) -> bool:
        self.close()
        emulator = subprocess.Popen(
            [os.environ["ANDROID_HOME"] + "/emulator/emulator", "-avd", self.avd, *EMULATOR_FLAGS],
            stdout=open(self.out / "emulator.txt", "ab"), stderr=subprocess.STDOUT)
        self.processes.append(emulator)
        booted = until(
            lambda: emulator.poll() is not None or shell("getprop sys.boot_completed") == "1", 300)
        return booted and emulator.poll() is None

    def _rest(self) -> None:
        """Дождаться рабочего стола и тишины: первые минуты система занимает процессор сама, и
        время запуска игры вышло бы случайным."""
        def busy() -> tuple[int, int]:
            title, *fields = shell("head -1 /proc/stat").split()
            if title != "cpu":
                raise EmulatorTrouble(f"нет сведений о процессоре: {title} {fields}")
            spent = [int(field) for field in fields[:8]]
            return sum(spent) - spent[3] - spent[4], sum(spent)

        began = time.monotonic()
        key("HOME")
        quiet = 0
        share = 1.0
        while quiet < 3 and time.monotonic() - began < 240:
            before = busy()
            time.sleep(5)
            after = busy()
            share = (after[0] - before[0]) / max(1, after[1] - before[1])
            quiet = quiet + 1 if share < 0.12 and "launcher" in focus().lower() else 0
        print(f"Телефон готов: ждали {time.monotonic() - began:.0f} с, занято {share:.0%}", flush=True)

    def _read(self, journal: subprocess.Popen) -> None:
        for line in journal.stdout:
            if row := parse_row(line.decode("utf-8", "replace").rstrip("\r\n")):
                self.rows.append(row)

    def check(self) -> None:
        if any(process.poll() is not None for process in self.processes):
            raise EmulatorTrouble("эмулятор остановился посреди проверки")

    def picture(self, name: str) -> Picture:
        shot = Picture.read(adb("exec-out", "screencap 2>/dev/null"))
        (self.out / (name + ".png")).write_bytes(shot.png())
        return shot

    def put_world(self, save: Path) -> None:
        """Положить мир к остальным файлам игры: владелец и метка доступа — как у её папки."""
        adb("push", save, "/data/local/tmp/world.sav")
        print(shell(
            f"set -e; mkdir -p {DATA}/files; cp /data/local/tmp/world.sav {WORLD_FILE};"
            f" chown $(stat -c %u:%g {DATA}) {DATA}/files {WORLD_FILE};"
            f" chcon $(stat -c %C {DATA}) {DATA}/files {WORLD_FILE};"
            f" chmod 660 {WORLD_FILE}; ls -lZ {WORLD_FILE}"), flush=True)

    def close(self) -> None:
        for process in reversed(self.processes):
            process.kill()
            process.wait()
        self.processes.clear()


# ---------------------------------------------------------------- запуск игры


class Launch:
    """Один запуск игры: что и через сколько секунд она написала в журнал."""

    def __init__(self, phone: Phone, title: str) -> None:
        self.phone = phone
        self.title = title
        self.seconds: dict[str, float] = {}
        self.memory = 0   # МБ в мире
        shell("am force-stop " + PACKAGE)
        time.sleep(2)
        self.first = len(phone.rows)
        shell("am start -n " + ACTIVITY)
        self.began = self.wait("START u0", 20).time

    def fail(self, why: str) -> GameTrouble:
        return GameTrouble(f"{self.title}: {why}")

    def check(self) -> None:
        """Сбой виден сразу, а не когда кончится ожидание."""
        self.phone.check()
        if wrong := troubles(self.phone.rows[self.first:]):
            raise self.fail("; ".join(wrong[:5]))

    def wait(self, words: str, seconds: float) -> Row:
        deadline = time.monotonic() + seconds
        while True:
            self.check()
            for row in self.phone.rows[self.first:]:
                if words in row.text:
                    return row
            if time.monotonic() > deadline:
                raise self.fail(f"за {seconds:.0f} с в журнале нет «{words}», на экране {focus()}")
            time.sleep(0.1)

    def count(self, words: str) -> int:
        return sum(words in row.text for row in self.phone.rows[self.first:])

    def mark(self, words: str, seconds: float) -> Row:
        row = self.wait(words, seconds)
        self.seconds[words] = row.time - self.began
        print(f"{self.title}: {self.seconds[words]:.1f} с — {row.text}", flush=True)
        return row

    def press(self, title: str, frame: tuple[int, int, int]) -> None:
        """Нажать кнопку пальцем. Меню перекрасили, и рамки нет — Enter: фокус на той же кнопке."""
        for _ in range(8):
            if point := self.phone.picture(self.title + " — меню").button(frame):
                shell("input swipe {0} {1} {0} {1} 90".format(*point))
                return
            time.sleep(0.4)
        print(f"::warning::{self.title}: на снимке нет рамки кнопки «{title}» — нажали Enter", flush=True)
        key("ENTER")

    def look(self, name: str) -> None:
        """Снимок экрана. Журнал обгоняет экран, поэтому пустому дают время."""
        name = f"{self.title} — {name}"
        if not until(lambda: not self.phone.picture(name).empty(), 15):
            raise self.fail(f"на экране пусто, снимок «{name}.png»")
        self.check()

    def enter(self, saved: bool) -> None:
        """Мир построен и виден; saved — это мир ребёнка, а не новый."""
        self.mark(WORLD, 90)
        if saved:
            row = self.wait(SAVED_WORLD, 60)
            if REFUSED in row.text:
                raise self.fail(row.text)
            print(f"{self.title}: {row.text}", flush=True)
        time.sleep(4)
        self.look("мир")
        if match := re.search(r"TOTAL PSS:\s+(\d+)", shell("dumpsys meminfo " + PACKAGE)):
            self.memory = int(match[1]) // 1024


# ---------------------------------------------------------------- путь игрока


def install(apk: Path) -> str:
    """Поставить поверх прежней игры. Ответ — чем телефон недоволен."""
    answer = adb("install", "-r", apk, timeout=300).decode("utf-8", "replace").strip()
    return "" if "Success" in answer else answer


def previous_opens(phone: Phone, apk: Path) -> bool:
    """Прежний релиз на этом телефоне открывается. Нет — о новой сборке судить рано."""
    if why := install(apk):
        print(f"::warning::прежний релиз не поставился: {why}", flush=True)
        return False
    try:
        Launch(phone, "Прежний релиз").mark(MENU, 90)
    except GameTrouble as trouble:
        print(f"::warning::{trouble}", flush=True)
        return False
    return True


def update(phone: Phone, apk: Path, save: Path, over: bool) -> None:
    """Поставить новую сборку. over — поверх прежнего релиза, в котором уже есть мир."""
    if over:
        phone.put_world(save)
        if why := install(apk):
            raise GameTrouble(f"APK не ставится поверх прежнего релиза, миры игроков пропали бы: {why}")
    else:
        adb("uninstall", PACKAGE)
        if why := install(apk):
            raise GameTrouble(f"APK не ставится: {why}")
        phone.put_world(save)
    print(shell(f"dumpsys package {PACKAGE} | grep versionName"), flush=True)


def leave_and_return(launch: Launch) -> None:
    """«Домой» — мир записан; вернулись — та же игра, а не новый запуск; «Назад» её не закрывает."""
    def stamp() -> str:
        return shell(f"stat -c '%Y %s' {WORLD_FILE}")

    was, written = pid(), stamp()
    for _ in range(3):   # рабочий стол после загрузки занят и может вернуть игру наверх
        key("HOME")
        if until(lambda: stamp() != written, 8):
            break
    else:
        raise launch.fail("свернули «Домой», а мир не записан")
    time.sleep(2)
    shell("am start -n " + ACTIVITY)
    if not until(lambda: PACKAGE in focus(), 15) or pid() != was:
        raise launch.fail(f"свернули и вернулись, а игра уже другая: {was} → {pid()}, {focus()}")
    time.sleep(3)   # сначала система показывает последний кадр перед «Домой»
    launch.look("вернулись")
    for _ in range(2):   # первое «Назад» закрывает паузу, второе открывает
        key("BACK")
        time.sleep(1.5)
    if pid() != was or PACKAGE not in focus():
        raise launch.fail(f"«Назад» в мире закрывает игру: {was} → {pid()}, {focus()}")
    launch.look("пауза")


def hurry_back(launch: Launch) -> None:
    """Свернули и сразу вернулись, а телефон занят: кадр игры длиннее всей отлучки (ADR-040, § 8)."""
    was = pid()
    with slow_phone():
        for number, visit in enumerate(VISITS, 1):
            key("BACK")   # закрыть паузу: сворачивают идущую игру, и мир она запишет ещё раз
            time.sleep(1.5)
            key("HOME")
            until(lambda: PACKAGE not in focus(), 10)
            time.sleep(visit)
            shell("am start -n " + ACTIVITY)
            if not until(lambda: PACKAGE in focus(), 30) or pid() != was:
                raise launch.fail(f"сразу вернулись, а игра уже другая: {was} → {pid()}, {focus()}")
            time.sleep(3)
            launch.look(f"вернулись сразу, {number}")
    print(
        f"{launch.title}: сразу вернулись — {len(VISITS)}, калитка придержала поверхность —"
        f" {launch.count(HELD)}", flush=True)


def walk(phone: Phone) -> list[Launch]:
    """Весь путь: от мира ребёнка до самого первого запуска."""
    own = Launch(phone, "Продолжить")
    own.mark(MENU, 90)
    if not own.count(GATE):
        raise own.fail("в сборке нет калитки поверхности, из фона игра вернётся на чёрный экран (ADR-040, § 8)")
    own.mark(AWAKE, 90)
    own.press("Продолжить", CONTINUE_FRAME)
    own.enter(saved=True)
    leave_and_return(own)
    hurry_back(own)

    again = Launch(phone, "Закрыли и открыли")
    again.mark(MENU, 90)
    again.press("Продолжить", CONTINUE_FRAME)   # не дожидаясь, пока игра догрузится
    again.mark(AWAKE, 90)
    again.enter(saved=True)

    gone = Launch(phone, "«Назад» в меню")
    gone.mark(MENU, 90)
    key("BACK")
    if not until(lambda: not pid(), 10):
        raise gone.fail("игра не закрылась за 10 с")
    gone.check()

    shell("pm clear " + PACKAGE)
    fresh = Launch(phone, "Самый первый запуск")
    fresh.mark(MENU, 90)
    fresh.press("Играть", PLAY_FRAME)
    fresh.mark(AWAKE, 90)
    fresh.enter(saved=False)
    return [own, again, fresh]


def summary(launches: list[Launch]) -> str:
    """Таблица времени для сводки задания."""
    def cell(launch: Launch, words: str) -> str:
        return f"{launch.seconds[words]:.1f}".replace(".", ",")

    head = [
        "### Телефон: секунды от запуска",
        "",
        "| Запуск | Меню | Вся игра | Мир | Память в мире, МБ |",
        "|---|---|---|---|---|",
    ]
    return "\n".join(head + [
        f"| {launch.title} | {cell(launch, MENU)} | {cell(launch, AWAKE)} | {cell(launch, WORLD)}"
        f" | {launch.memory} |"
        for launch in launches]) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("apk", type=Path, help="новая сборка")
    parser.add_argument("--save", type=Path, required=True, help="мир прежней версии")
    parser.add_argument("--previous", type=Path, help="APK прежнего релиза")
    parser.add_argument("--debug-key", action="store_true", help="сборка подписана разовым ключом")
    parser.add_argument("--avd", default="phone", help="имя эмулятора")
    parser.add_argument("--out", type=Path, default=Path("phone"), help="папка снимков и журнала")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    phone = Phone(args.avd, args.out)
    known = False
    try:
        phone.boot()
        known = args.previous is not None and previous_opens(phone, args.previous)
        update(phone, args.apk, args.save, known and not args.debug_key)
        launches = walk(phone)
    except EmulatorTrouble as trouble:
        print(f"::error::Подвёл эмулятор, а не сборка: {trouble}. Перезапустите задание", file=sys.stderr)
        return 2
    except GameTrouble as trouble:
        try:
            phone.check()
            phone.picture("Сбой")
        except EmulatorTrouble as reason:
            print(f"::error::Подвёл эмулятор: {reason}. Перезапустите задание ({trouble})", file=sys.stderr)
            return 2
        if args.previous is not None and not known:
            print(f"::error::Не открылся и прежний релиз — похоже, подвёл эмулятор. {trouble}", file=sys.stderr)
            return 2
        print(f"::error::{trouble}", file=sys.stderr)
        return 1
    finally:
        phone.close()
        (args.out / "journal.txt").write_text(
            "\n".join("%.3f %d %s: %s" % row for row in phone.rows), encoding="utf-8")
    table = summary(launches)
    print(table)
    if path := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(path, "a", encoding="utf-8") as sheet:
            sheet.write(table)
    slowest = max(launch.seconds[MENU] for launch in launches)
    if slowest > SLOW_MENU:
        print(f"::warning::Меню открывалось {slowest:.1f} с — лёгкий старт (ADR-040) сломан?")
    return 0


if __name__ == "__main__":
    sys.exit(main())
