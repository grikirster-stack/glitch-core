"""На чистом эмуляторе проверьте главное меню, игру, паузу, загрузку после остановки процесса и «Обновить»."""
from configparser import ConfigParser
from contextlib import contextmanager
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import struct
import subprocess
import threading
import time
from urllib.parse import quote


OUT = Path(__file__).resolve().parents[2] / "target" / "android"
# Та же игра следующей версии (build.py): до неё обновляемся из самой игры.
NEXT = OUT / "mur-episode-debug-next.apk"
CASTLE = Path(__file__).resolve().parents[3] / "tools" / "fixtures" / "saves" / "v0.93.4.sav"
# Мир с червём, которому лакомств хватит на пять рейсов.
FARM = Path(__file__).resolve().parents[2] / "fixtures" / "worm.mgw"
PACKAGE = "com.glitchcore.episode"
RELEASES = "https://github.com/grikirster-stack/glitch-core/releases"


def check(ok, message):
    if not ok:
        raise RuntimeError(message)


# Эти команды только спрашивают: повторить их можно и тогда, когда связь оборвалась посреди ответа. Файлы и снимки тоже
# берём через `shell`: `exec-out` об обрыве молчит и выдаёт половину файла за целый.
READS = {"cat", "dumpsys", "getprop", "screencap"}


def call(serial, *args, data=None, timeout=60):
    """Команда adb и её ответ байтами. Под нагрузкой эмулятор на секунду пропадает из виду. До него команда тогда не дошла,
    и её можно повторить."""
    for left in reversed(range(6)):
        answer = subprocess.run(["adb", "-s", serial, *args], input=data, capture_output=True, timeout=timeout)
        said = answer.stderr.decode("utf-8", "replace").strip()
        is_lost = said.endswith("device offline") or said.endswith(f"device '{serial}' not found")
        is_cut = answer.returncode == 255 and not said and READS.intersection(args[1:2])
        if answer.returncode == 0 or not (is_lost or is_cut) or not left:
            break
        print(f"adb: {said or 'связь оборвалась'}, повторяем", flush=True)
        time.sleep(3)
    if answer.returncode:
        print(said, flush=True)
    answer.check_returncode()
    return answer.stdout


def numbers(state):
    """Состояние игры «имя=число» через пробел."""
    return {name: int(value) for name, value in (part.split("=") for part in state.split())}


def focus(adb):
    """Окна, которые получают ввод."""
    windows = adb("shell", "dumpsys", "window").splitlines()
    return [line.strip() for line in windows if "mCurrentFocus" in line]


def words_on_screen(adb):
    """Что написано в окне телефона."""
    adb("shell", "uiautomator", "dump", "/sdcard/window.xml")
    return re.findall('text="([^"]+)"', adb("shell", "cat", "/sdcard/window.xml"))


def agree(adb):
    """Нажать главную кнопку в окне телефона: «Обновить» в установщике. Окно ещё растёт вместе со своими словами, и нажатие
    мимо кнопки его закрыло бы: ждём, пока кнопка дважды окажется на одном месте."""
    deadline = time.monotonic() + 40
    last = None
    while True:
        adb("shell", "uiautomator", "dump", "/sdcard/window.xml")
        page = adb("shell", "cat", "/sdcard/window.xml")
        button = re.search(r'<node [^>]*resource-id="android:id/button1"[^>]*>', page)
        if button:
            place = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', button[0]).groups()
            if place == last:
                left, top, right, bottom = map(int, place)
                adb("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))
                return
            last = place
        check(time.monotonic() < deadline, f"В окне телефона нет кнопки: {re.findall('text="([^"]+)"', page)}")
        time.sleep(1)


def wait_for_launcher(adb):
    """Дождаться рабочего стола. sys.boot_completed наступает раньше, а смена размера
    экрана запускает его ещё раз."""
    deadline = time.monotonic() + 120
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    calm = 0
    while calm < 6:
        windows = focus(adb)
        check(time.monotonic() < deadline, f"Рабочий стол не запустился. Фокус окна {windows}")
        # У окна «Приложение не отвечает» в имени тоже есть лаунчер, но нет Activity после «/».
        ready = any(re.search(r"launcher\S*/\S+", line, re.IGNORECASE) for line in windows)
        calm = calm + 1 if ready else 0
        time.sleep(0.5)


@contextmanager
def news(version, apk):
    """Файл канала с такой версией и она сама на этом компьютере. Ответ — адрес канала и файла для эмулятора, список
    запросов и выключатель: пока его не включат, файла на месте нет."""
    game = apk.read_bytes()
    asked, is_ready = [], threading.Event()

    class Site(BaseHTTPRequestHandler):
        def do_GET(self):
            asked.append((self.path, dict(self.headers)))
            body = channel if self.path == "/rust.json" else game if is_ready.is_set() else b""
            self.send_response(200 if body else 404)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Site)
    # Так эмулятор зовёт компьютер, на котором он запущен.
    place = f"http://10.0.2.2:{server.server_port}"
    file = {"url": place + "/next.apk", "size": len(game), "sha256": hashlib.sha256(game).hexdigest()}
    channel = json.dumps({"format": "glitch-channel/1", "channel": "rust", "build": "v" + version,
                          "page": f"{RELEASES}/tag/v{version}", "files": {"android": file}}).encode()
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        yield place + "/rust.json", file["url"], asked, is_ready
    finally:
        server.shutdown()


def test(adb):
    def events():
        return adb("logcat", "-d", "-v", "raw", "-s", "MurEpisode:I").splitlines()

    def find(kind, seconds):
        """Последнее событие этого вида. None, если за отведённое время его не было."""
        deadline = time.monotonic() + seconds
        while True:
            lines = events()[offset:]
            for line in lines:
                check(not line.startswith("ERROR "), line)
            matches = [line for line in lines if line.startswith(kind + " ")]
            if matches:
                print(matches[-1], flush=True)
                return matches[-1].split(" ", 1)[1]
            if time.monotonic() >= deadline:
                return None
            time.sleep(0.3)

    def wait(kind):
        state = find(kind, 20)
        check(state is not None, f"Нет события {kind}. Журнал: {events()[offset:]}")
        return state

    def start(*extras):
        adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.Episode", *extras)
        frame = wait("FRAME")
        # Первый нарисованный кадр может появиться раньше передачи фокуса окну, а прежняя программа — забрать его ещё раз.
        calm = 0
        for _ in range(40):
            windows = focus(adb)
            calm = calm + 1 if any(PACKAGE in line for line in windows) else 0
            if calm == 3:
                # Экран ещё поворачивается и прячет системные панели: нажатие в этот миг теряется, а место кадра меняется.
                time.sleep(1)
                return frame
            time.sleep(0.3)
        raise RuntimeError(f"Ввод не у игры. Фокус окна {windows}")

    def leave_to(other):
        """Дождаться, пока вместо игры встанет другая программа: на эмуляторе она открывается не сразу."""
        deadline = time.monotonic() + 40
        while True:
            windows = [line for line in focus(adb) if re.search(r"\S+/\S+", line)]
            if windows and not any(PACKAGE in line for line in windows):
                return
            check(time.monotonic() < deadline, f"Не открылось: {other}. Фокус окна {windows}")
            time.sleep(0.5)

    def home():
        nonlocal offset
        offset = len(events())
        # Рабочий стол уже нарисован, но первые секунды занят своим запуском. Тогда система
        # возвращает игру наверх без паузы, и «Домой» нужно нажать ещё раз.
        for _ in range(5):
            adb("shell", "input", "keyevent", "KEYCODE_HOME")
            if find("STOP", 6) is not None:
                break
        # При переходе на рабочий стол экран может повернуться. Игра уже скрыта:
        # сверяем состояние с моментом постановки на паузу.
        paused = wait("PAUSE")
        check(wait("STOP") == paused, "Мир изменился до ухода в фон")
        check(not any(line.startswith("OPEN ") for line in events()[offset:]),
              "При сворачивании повторно открыт слот")
        return paused

    def resume(saved):
        nonlocal offset
        offset = len(events())
        check(start() == saved, "При возврате из фона изменилось состояние")
        check(not any(line.startswith("OPEN ") for line in events()[offset:]),
              "Вместо возобновления Activity создана заново")

    def last(kind):
        """Последняя такая строка за всё время: место кадра и пульта пишут, когда они меняются."""
        return [line for line in events() if line.startswith(kind + " ")][-1].split()[1:]

    def send(kind, *gesture):
        """Касание или кнопка и ответ игры на них. Под нагрузкой эмулятор их иногда теряет, поэтому один раз повторяем:
        то, что сломано по-настоящему, промолчит и во второй раз."""
        nonlocal offset
        offset = len(events())
        adb("shell", "input", *gesture)
        state = find(kind, 20)
        if state is None:
            print("Телефон не донёс, повторяем:", *gesture, flush=True)
            adb("shell", "input", *gesture)
            state = wait(kind)
        return numbers(state)

    def touch(start, duration=0, end=None):
        """Коснуться точки кадра, подержать палец или провести им."""
        left, top, width, height, wide, tall = map(float, last("AREA"))
        points = [str(round(value)) for x, y in (start, end or start)
                  for value in (left + width * x / wide, top + height * y / tall)]
        gesture = ("swipe", *points, str(duration)) if duration else ("tap", *points[:2])
        return send("RELEASE", *gesture)

    def ticked():
        """Ответил ли телефон толчком на последнее касание."""
        return any(line.startswith("TICK ") for line in events()[offset:])

    def press(x, duration=0, y=325):
        """Меню, карта и окна стоят посередине кадра, какой бы ширины он ни был."""
        wide, tall = map(int, last("AREA")[4:])
        return touch((x + (wide - 640) / 2, y + (tall - 360) / 2), duration)

    def pad(key, duration=0, pull=0):
        """Круг на пульте телефона. pull ведёт палец вбок на столько его радиусов."""
        places = dict(place.split("=") for place in last("PAD"))
        x, y, r = map(int, places[key].split(","))
        return touch((x, y), duration, (x + pull * r, y))

    def pinch(near, far):
        """Два пальца встают в near точках кадра по бокам середины экрана и доезжают до far. Их шлём от имени самого экрана:
        команда input умеет только один палец."""
        nonlocal offset
        pages = adb("shell", "getevent", "-pl").split("add device ")
        page = next(page for page in pages if '"virtio_input_multi_touch_1"' in page)
        screen = re.search(r"/dev/input/\S+", page)[0]
        across, along = (int(re.search(rf"ABS_MT_POSITION_{axis} .*max (\d+)", page)[1]) for axis in "XY")
        # Экран стоит, а игра лежит: вбок в ней — вдоль его длинной стороны. На какой бок её положили, неважно, пальцы стоят
        # ровно по сторонам середины.
        _, _, width, _, wide, _ = map(float, last("AREA"))
        length = max(map(int, re.findall(r"(\d+)x(\d+)", adb("shell", "wm", "size"))[-1]))
        dot = along / length * width / wide
        report = "0 0 0"
        lines = []
        for step in range(9):
            shift = round((near + (far - near) * step / 8) * dot)
            for slot, side in enumerate((-1, 1)):
                lines.append(f"3 47 {slot}")
                if step == 0:
                    # Номер касания, нажим и место поперёк экрана.
                    lines += [f"3 57 {slot + 1}", "3 58 512", f"3 53 {across // 2}"]
                lines.append(f"3 54 {along // 2 + side * shift}")
            if step == 0:
                lines.append("1 330 1")
            lines.append(report)
        for slot in range(2):
            lines += [f"3 47 {slot}", "3 57 -1"]
        lines += ["1 330 0", report]
        script = "; ".join(f"sendevent {screen} {line}" for line in lines)
        offset = len(events())
        adb("shell", f"su 0 sh -c '{script}'")
        wait("RELEASE")

    def zoomed(expected):
        """Запомнила ли игра такое приближение. Пишет она его, когда камера доедет."""
        deadline = time.monotonic() + 10
        while True:
            settings = ConfigParser(interpolation=None)
            settings.read_string(adb("shell", "run-as", PACKAGE, "cat", "files/worlds/settings.cfg"))
            zoom = settings.getfloat("view", "zoom", fallback=0)
            if abs(zoom - expected) < 0.01:
                return
            check(time.monotonic() < deadline, f"После щипка приближение {zoom}, а не {expected}")
            time.sleep(0.5)

    def back():
        return send("BACK", "keyevent", "KEYCODE_BACK")

    def leave():
        """«В меню» в открытой паузе."""
        menu = press(476, y=303)
        check(menu.get("menu") == 1, f"Из паузы не вернулись в главное меню. {menu}")

    def begin(opened, name):
        """Перед главой и перед самым первым миром — три картинки. Первые полсекунды они касаний не слушают."""
        check(opened.get("comic") == 1, f"Не открылись картинки. {opened}")
        time.sleep(1)
        check("comic" not in press(320, y=330), f"Под картинками не нажалась кнопка «{name}»")
        check(ticked(), f"«{name}» не отозвалась толчком")

    def worlds():
        return press(568, y=300)

    def open_menu():
        first = start()
        check(first.startswith("menu=1"), f"Не открылось главное меню. {first}")

    # В чистом тестовом пакете оставляем запись прошлого сбоя до первого запуска.
    adb("shell", f"run-as {PACKAGE} sh -c 'mkdir -p files && echo smoke-test > files/crash.txt'")
    offset = len(events())
    open_menu()
    wait("SOUND")
    # Название игры мятное. Поменяйся красный с синим местами, оно пожелтело бы, а игра ничего бы не заметила.
    screen = adb("shell", "screencap", binary=True)
    mint, yellow = (screen.count(bytes([*dot, 255])) for dot in [(0x61, 0xf5, 0xd2), (0xd2, 0xf5, 0x61)])
    check(mint > 2000 and not yellow, f"Цвета кадра не те: мятных точек {mint}, жёлтых {yellow}")
    check(press(62, y=343).get("menu") == 1, "«Нашёл ошибку?» не оставило игру в главном меню")
    # Ответ Java должен дойти до Rust. Содержимое буфера у Android не читаем.
    deadline = time.monotonic() + 8
    while True:
        names = adb("shell", "run-as", PACKAGE, "ls", "files").split()
        if "crash-told.txt" in names and "crash.txt" not in names:
            break
        check(time.monotonic() < deadline, "После копирования отчёта осталось напоминание о сбое")
        time.sleep(0.3)

    # «Играть» сразу ведёт в первую главу. До первого дела она не записывается.
    game = press(430, y=146)
    check(game.get("chapter") == 1 and game.get("found") == 0 and game.get("bag", 0) > 0,
          f"«Играть» не привело в первую главу. {game}")
    check(ticked(), "«Играть» не отозвалась толчком")
    begin(game, "Начать главу")
    pad("menu")
    check(ticked(), "Пауза на пульте не отозвалась толчком")
    question = press(476, y=292)
    check(ticked(), "Кнопка паузы не отозвалась толчком")
    check(question.get("chapter") == 1, "Вышли из главы без подтверждения")
    check(press(320, y=236).get("menu") == 1, "Не вышли из главы после подтверждения")
    # «Главы»: вторая ещё закрыта.
    check(press(468, y=300).get("chapter") == 1, "Не открылась страница «Главы»")
    check(press(200, y=100).get("chapter") == 1, "Закрытая глава выбралась")
    check("chapter" not in back(), "«Назад» не закрыло «Главы»")
    game = press(384, y=268)
    check(game.get("world") == 31337 and game.get("biome") == 0 and game.get("bag", 0) > 0
          and "chapter" not in game, f"«Свободная игра» не привела в лагерь. {game}")
    begin(game, "Играть")
    # Номер мира дня — дата на телефоне. По субботам он начинается в другом краю, и сид там свой.
    pad("menu")
    leave()
    daily = press(430, y=193)
    # Без пробела: оболочка телефона режет строку по нему.
    number, weekday = map(int, adb("shell", "date", "+%Y%m%d:%u").split(":"))
    check((daily.get("world") == number) == (weekday != 6) and daily.get("bag", 0) > 0,
          f"Кнопка «Мир дня» открыла не мир {number}. {daily}")
    home()
    adb("shell", "am", "force-stop", PACKAGE)

    # После перезапуска без сохранений кнопка «Миры» открывает первый край.
    offset = len(events())
    open_menu()
    # «Настройки», «Читать вслух»: голос телефона заводится и отвечает, знает ли он язык игрока. Какие голоса стоят на
    # эмуляторе, решает не игра, поэтому договорил ли он, только записываем.
    press(62, y=279)
    press(130, y=324)
    deadline = time.monotonic() + 40
    while True:
        voice = [line for line in events()[offset:] if line.startswith("VOICE ")]
        if voice == ["VOICE none"] or len(voice) > 1:
            break
        check(time.monotonic() < deadline, f"Голос телефона не отозвался: {voice}")
        time.sleep(0.3)
    print(voice, "договорил:", find("VOICE done", 10), flush=True)
    settings = ConfigParser(interpolation=None)
    settings.read_string(adb("shell", "run-as", PACKAGE, "cat", "files/worlds/settings.cfg"))
    check(settings.get("access", "aloud", fallback=None) == "true", "«Читать вслух» не запомнилось")
    press(130, y=324)
    check(back().get("menu") == 1, "«Назад» не закрыло «Настройки»")
    # «Играть вместе»: правила, потом код друга. Копировать ещё нечего, и «Вставить» код не меняет.
    press(390, y=322)
    press(150, y=329)
    check(press(345, y=329).get("typed") == 0, "Не открылась страница «Войти по коду»")
    check(press(122, y=143)["typed"] == 1, "Не набирается код")
    press(518, y=185)
    time.sleep(1)
    check(back().get("menu") == 1, "«Назад» не закрыло страницу кода")
    check("typed" not in back(), "«Назад» не закрыло «Играть вместе»")
    atlas = {"seed": 31337, "biome": 0}
    check(worlds() == atlas, "Не открылась карта нового мира")
    check(back().get("menu") == 1, "«Назад» не закрыло карту")
    check(worlds() == atlas, "Карта не открылась повторно")
    # Закрываем карту кнопкой геймпада. При возврате с рабочего стола меню остаётся открытым.
    adb("shell", "input", "keyevent", "KEYCODE_BUTTON_B")
    saved = home()
    check(numbers(saved).get("menu") == 1, "Кнопка B не закрыла карту")
    resume(saved)
    check(worlds() == atlas, "После возврата не открылись миры")
    check(press(359, y=58) == atlas, "Карточка знаков цвета изменила атлас")
    for expected in ("true", "false"):
        check(press(409, y=270) == atlas, "Переключение знаков цвета изменило атлас")
        settings = ConfigParser(interpolation=None)
        settings.read_string(adb("shell", "run-as", PACKAGE, "cat", "files/worlds/settings.cfg"))
        check(settings.get("access", "color_marks", fallback=None) == expected,
              f"В настройках не сохранилось color_marks={expected}")
    check(press(198, y=270) == atlas, "Закрытие карточки знаков цвета изменило атлас")
    check(press(38)["biome"] == 8, "Не открылся Звёздный сад")
    check(press(38)["biome"] == 7, "Не открылся Костяной край")
    check(press(542) == {"seed": 4242, "biome": 7}, "Смена сида сбросила биом")
    saved = home()
    check(saved == "seed=4242 biome=7", "Атлас закрылся при сворачивании")
    resume(saved)
    check(press(602).get("menu") == 1, "Кнопка «Меню» не закрыла карту")

    def mountains():
        page = worlds()
        check("own" not in page and page.get("seed") == 31337,
              f"Вместо нового края открылась другая карта. {page}")
        biome = page["biome"]
        for _ in range((4 - biome) % 9):
            biome = (biome + 1) % 9
            check(press(98)["biome"] == biome, "Не работает переход к следующему биому")
        world = press(300, y=120)
        check(world.get("world") == 31337 and world["biome"] == 4, "Касание карты не открыло мир Гор")
        # Ни один мир ещё не записан, и этот тоже самый первый.
        begin(world, "Играть")
        return world

    world = mountains()
    check(pad("stick", 600, pull=1)["x"] > world["x"] + 8, "Котик не идёт вправо")
    check(pad("jump", 260)["y"] < world["y"], "Котик не прыгнул")
    check(not ticked(), "Телефон толкается на каждый прыжок")
    # Край, где только гуляли, не записан. Входим ещё раз: на этом месте под лапами мягкая
    # земля, а не камень, который котик грыз бы семь секунд.
    pad("menu")
    leave()
    check(mountains()["x"] == world["x"], "Котик встал не туда")
    time.sleep(1)
    # Долгое касание под лапами роет яму. В режиме «строить» фонарь из первой ячейки встаёт,
    # когда палец отпустят, поэтому рюкзак проверяем следующим касанием.
    kit = world["bag"]
    check(kit > 0, "Новая игра началась без стартового набора")
    check(press(320, 5000, y=205)["bag"] > kit, "Котик ничего не выкопал")
    full = pad("build")["bag"]
    press(320, 600, y=150)
    time.sleep(1)
    check(pad("build")["bag"] == full - 1, "Котик не поставил фонарь")
    # Окно рюкзака: стопка из первой ячейки в лапу. Кнопка «Закрыть» и «Назад» возвращают её.
    for close in (lambda: press(587, y=20), back):
        pad("bag")
        check(press(25, y=70)["hand"] > 0, "Стопка не взялась в лапу")
        check(close()["hand"] == 0, "Окно не вернуло стопку в рюкзак")
    time.sleep(1)
    # Развели пальцы — мир вдвое крупнее, свели — вдвое мельче. В конце возвращаем обычный вид.
    for near, far, zoom in ((60, 150, 4.4), (150, 30, 1.1), (50, 100, 2.2)):
        pinch(near, far)
        zoomed(zoom)
    # Вечером телефон сам темнеет, а в его настройках меняют размер значков. Игра идёт дальше, а не открывается заново.
    offset = len(events())
    for change in (("cmd", "uimode", "night", "yes"), ("cmd", "uimode", "night", "no"),
                   ("wm", "density", "320"), ("wm", "density", "280")):
        adb("shell", *change)
        time.sleep(2)
    lines = events()[offset:]
    check(not any(line.startswith(("OPEN ", "PAUSE ")) for line in lines), f"Настройки телефона закрыли игру: {lines}")
    # Сохранить из паузы до сворачивания. Копия уже должна лежать на диске.
    paused = pad("menu")
    check(press(476, y=256) == paused, "Запись из паузы изменила мир")
    # Мир пишет отдельный поток: кнопка его не ждёт, а медленный эмулятор и подавно.
    for _ in range(20):
        written = "mountains_31337.mgw" in adb("shell", "run-as", PACKAGE, "ls", "files/worlds").split()
        if written:
            break
        time.sleep(0.5)
    check(written, "Кнопка «Сохранить» не записала мир Гор")
    saved = home()
    check(saved.startswith("world=31337 biome=4 "), "Мир закрылся при сворачивании")
    resume(saved)

    home()
    adb("shell", "am", "force-stop", PACKAGE)
    offset = len(events())
    # С сохранением обычный запуск тоже ведёт в меню. В атласе первым стоит свой мир.
    open_menu()
    own = worlds()
    check(own == {"own": 0, "day": 1, "seed": 31337, "biome": 4}, f"Нет мира Гор в атласе. {own}")
    again = press(300, y=120)
    check(again["world"] == 31337 and again["bag"] == full - 1, "Мир открылся не таким, каким был")

    def receive(world):
        """Прислать файл мира, как от друга, прямо в открытую игру."""
        nonlocal offset
        adb("push", world, "/data/local/tmp/" + world.name)
        adb("shell", f"run-as {PACKAGE} sh -c 'cat > files/{world.name}' < /data/local/tmp/{world.name}")
        offset = len(events())
        adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.Episode",
            "-a", "android.intent.action.VIEW", "-t", "application/octet-stream",
            "-d", f"file:///data/data/{PACKAGE}/files/{world.name}")
        return wait("RECEIVED")

    # Мир из версии на Godot.
    home()
    received = receive(CASTLE)
    check(received.startswith("own=0 day=1 seed="), f"Файл мира не открылся. {received}")
    time.sleep(1)
    castle = press(300, y=120)
    check(castle["bag"] > 0 and f"seed={castle['world']} " in received, "Не тот мир из файла")
    # «Открытка» со страницы «Мир» журнала: снимок места уходит картинкой в окно «Поделиться», а после него она всё ещё открыта.
    pad("diary")
    press(487, y=21)
    press(70, y=336)
    press(320, y=335)
    card = wait("SEND")
    check(card.endswith(".png"), f"Открытка для друга названа иначе: {card}")
    leave_to("окно «Поделиться» для открытки")
    time.sleep(2)
    (OUT / "share.png").write_bytes(adb("shell", "screencap", "-p", binary=True))
    picture = adb("shell", f"run-as {PACKAGE} sh -c 'cat files/worlds/share/*.png'", binary=True)
    (OUT / "card.png").write_bytes(picture)
    size = struct.unpack(">II", picture[16:24])
    check(picture.startswith(b"\x89PNG\r\n\x1a\n") and picture[-8:-4] == b"IEND" and size == (1290, 786),
          f"Вместо открытки другу ушло не то: {len(picture)} байт, {size}")
    offset = len(events())
    start()
    back()
    back()
    leave()
    check(worlds() == numbers(received), "Из меню не вернулись к принятому миру")

    # «Файл мира»: уходит в окно «Поделиться», оттуда же приходит новым миром, а потом удаляется.
    def saved_worlds():
        return sum(name.endswith(".mgw") for name in adb("shell", "run-as", PACKAGE, "ls", "files/worlds").split())

    before = saved_worlds()
    press(175, y=319)
    press(320, y=114)
    parcel = wait("SEND")
    check(parcel.endswith(", день 1.mgw"), f"Файл для друга назван иначе: {parcel}")
    leave_to("окно «Поделиться»")
    offset = len(events())
    start("-a", "android.intent.action.SEND", "-t", "application/octet-stream",
          "--eu", "android.intent.extra.STREAM", f"content://{PACKAGE}.courier/worlds/share/{quote(parcel)}")
    check(numbers(wait("RECEIVED")) == numbers(received) and saved_worlds() == before + 1,
          "Файл для друга не открылся новым миром")
    time.sleep(1)
    press(175, y=319)
    # Дважды по одному месту — мир цел.
    for _ in range(3):
        press(320, y=200)
    check(saved_worlds() == before + 1, "Мир удалился без второго вопроса")
    left = press(425, y=290)
    check(saved_worlds() == before and left == numbers(received), f"Мир не удалился. На экране {left}")
    press(300, y=120)
    time.sleep(1)

    # Мастерская сразу открывается в обзоре. На прогулке обзор заменит импульс.
    back()
    leave()
    check("own" in worlds(), "Не открылись свои миры")
    check(press(542) == atlas, "Не открылась карта нового мира для мастерской")
    press(47, y=40)
    check(back() == atlas, "«Назад» не закрыло выбор мастерской")
    press(47, y=40)
    press(200, y=290)  # Ровный холст под списком мастерских.
    view = press(155, y=136)  # Вторая строка списка.
    check(view.get("world") == 31337, "Не открылась мастерская")
    check("view_x" in view and view["undo"] == 0, "Ожидается редактор без случайного мазка")
    hand = touch((view["hand_x"], view["hand_y"]))
    check(hand["tool"] == 4, "Не выбрана рука для перемещения камеры")
    moved = touch((360, 180), 450, (260, 180))
    check(moved["view_x"] > view["view_x"] + 30 and moved["x"] == view["x"],
          "При перетаскивании в обзоре должна двигаться только камера")
    walk = touch((moved["walk_x"], moved["walk_y"]))
    check("view_x" not in walk and walk["x"] > view["x"] + 30,
          "Котик не вышел на прогулку возле центра вида")
    restored = pad("pulse")
    check(restored["view_x"] == moved["view_x"], "Потерян вид после прогулки")
    selected = touch((restored["slot_x"], restored["slot_y"]))
    check(selected["quick"] == 1 and selected["tile"] == 2, "Не выбрана земля")
    opened = touch((selected["palette_x"], selected["palette_y"]))
    check(opened["palette"] == 1, "Не открылась палитра")
    ore = touch((opened["ore_x"], opened["ore_y"]))
    check(ore["tab"] == 1, "Не открылись руды")
    coal = touch((ore["brush_x"], ore["brush_y"]))
    check(coal["quick"] == 4 and coal["tile"] == 11 and coal["palette"] == 0,
          "Не выбрана ячейка угля или палитра осталась открыта")
    check(coal["view_x"] == moved["view_x"], "При выборе кисти сдвинулась карта")
    check(coal["tool"] == 0, "Выбор блока не вернул кисть")
    drawn = touch((320, 146), 320, (368, 146))
    check(drawn["undo"] == 1 and drawn["view_x"] == moved["view_x"],
          "Один мазок должен дать один шаг отмены, камера остаётся на месте")
    undone = touch((drawn["undo_x"], drawn["undo_y"]))
    check(undone["undo"] == 0 and undone["redo"] == 1, "Не отменился мазок")
    redone = touch((undone["redo_x"], undone["redo_y"]))
    check(redone["undo"] == 1 and redone["redo"] == 0, "Не повторился мазок")
    # «Назад» сначала открывает паузу, затем возвращает на тот же холст.
    back()
    check(back().get("undo") == 1, "После закрытия паузы пропал мазок в мастерской")
    back()
    leave()
    time.sleep(1)

    # Вышла новая версия: меню зовёт обновиться, спрашивает ещё раз и качает её само.
    with news("9.9.9", NEXT) as (channel, link, asked, is_ready):
        # Сеть эмулятора просыпается не всегда вовремя. Если до компьютера не дошёл ни один запрос, открываем игру снова.
        for _ in range(3):
            adb("shell", "am", "force-stop", PACKAGE)
            offset = len(events())
            start("--es", "version", "0.0.1", "--es", "channel", channel)
            menu = numbers(wait("NEWS"))
            if asked:
                break
        check(menu.get("update") == 1, "Меню не узнало о новой версии")
        check(find("FETCH", 1) is None, "Новая версия качается без спроса")
        time.sleep(1)
        press(540, y=25)
        check(wait("FETCH") == link, "Качается не та версия")
        # Файла пока нет. Три попытки, и страница предлагает браузер.
        check(wait("FETCHED") == "false", "Игра приняла файл, которого нет")
        check([path for path, _ in asked] == ["/rust.json"] * 2 + ["/next.apk"] * 3, f"Лишние запросы: {asked}")
        agents = {headers.get("User-Agent") for _, headers in asked}
        check(agents == {"glitch-core-update-check"}, f"Игра назвалась иначе: {agents}")
        press(515, y=329)
        check(wait("LINK") == link, "Браузеру отдали не ту ссылку")
        leave_to("браузер")
        # Вернулись из браузера: на экране — что делать со скачанным файлом.
        offset = len(events())
        check(numbers(start()).get("update") == 2, "Нет страницы «Новая версия»")
        check(back().get("update") == 1, "«Назад» не закрыло страницу «Новая версия»")

        # Файл появился. Дальше игра зовёт установщика, а ставит её телефон. Разрешение ставить игры отсюда человек даёт
        # в настройках, а проверка Google на эмуляторе без сети только мешает.
        is_ready.set()
        kept = saved_worlds()
        adb("shell", "appops", "set", PACKAGE, "REQUEST_INSTALL_PACKAGES", "allow")
        adb("shell", "settings", "put", "global", "package_verifier_user_consent", "-1")
        press(540, y=25)
        check(wait("FETCHED") == "true", "Новая версия не скачалась")
        press(400, y=329)
        leave_to("установщик")
        agree(adb)
    def is_new():
        return "versionCode=2 " in adb("shell", "dumpsys", "package", PACKAGE)

    # Окно «Установлено» приходит чуть позже самой установки. Открыть игру раньше него — и оно встанет поверх игры.
    deadline = time.monotonic() + 90
    is_first = True
    while "InstallSuccess" not in (windows := " ".join(focus(adb))):
        check(time.monotonic() < deadline, f"Телефон не поставил новую версию. Фокус окна {windows}")
        has_failed = "InstallFailed" in windows
        # Впереди снова игра, а версия прежняя: установщик закрылся, ничего не поставив.
        has_closed = PACKAGE + "/" in windows and not is_new()
        if (has_failed or has_closed) and is_first:
            # Раз в сотню запусков установщик эмулятора отказывает, а с тем же файлом у него всё выходит со второго раза.
            # Записываем, что он сказал, и пробуем ещё раз, как сделал бы человек.
            is_first = False
            print("Установщик отказал:" if has_failed else "Установщик закрылся:", *words_on_screen(adb), flush=True)
            print(adb("logcat", "-d", "-s", "PackageInstaller", "PackageInstallerSession", "PackageManager"), flush=True)
            # Бывает и так: окно пишет «не установлено», а новая версия уже стоит. Второй раз ставить нечего.
            if is_new():
                break
            if has_failed:
                offset = len(events())
                check(numbers(start()).get("update") == 2, "После отказа установщика нет страницы «Новая версия»")
            press(400, y=329)
            leave_to("установщик")
            agree(adb)
            deadline = time.monotonic() + 90
        time.sleep(0.5)
    check(is_new(), "Телефон поставил не ту версию")
    offset = len(events())
    start()
    check(saved_worlds() == kept, "После обновления пропали миры")
    check(not adb("shell", "run-as", PACKAGE, "ls", "files/update").split(), "Скачанный файл остался лежать")

    # Хозяйство зовёт. Разрешение на уведомления даём заранее: системный вопрос Android — не наш экран. Час зова наступил
    # бы завтра, поэтому тестовая сборка торопит его.
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")
    offset = len(events())
    start("--ei", "ring", "6")
    receive(FARM)
    time.sleep(1)
    farm = press(300, y=120)
    check(farm.get("world") == 4242, f"Не открылся мир с червём. {farm}")
    pad("menu")
    leave()
    press(62, y=279)
    # Слева от «Звать на телефон» — «Читать вслух».
    press(260, y=324)
    check(wait("BELL") == "ask", "Выключатель зова не спросил про уведомления")
    memory = ConfigParser(interpolation=None)
    memory.read_string(adb("shell", "run-as", PACKAGE, "cat", "files/worlds/settings.cfg"))
    check(memory.get("calls", "on", fallback=None) == "true", "Зов не включился")
    # «Вибрация» выключается одним нажатием, а включили — телефон тут же мурлычет.
    press(259, y=68)
    check(find("BUZZ", 1) is None, "Вибрацию выключили, а телефон вздрогнул")
    press(259, y=68)
    check(int(wait("BUZZ")) > 0, "Вибрацию включили, а телефон не замурлыкал")
    back()
    # Свернули игру из меню: зовут дела мира, из которого вышли.
    offset = len(events())
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    check(wait("BELL") == "ring", "Уведомление не поставлено")
    words = "Буся сходил в 5 рейсов и ждёт лакомств."
    check(wait("RANG") == words, "Уведомление сказало не то")

    def shade():
        return [line for line in adb("shell", "dumpsys", "notification", "--noredact").splitlines() if words in line]

    check(shade(), "Уведомления нет в шторке")
    offset = len(events())
    start()
    check(wait("BELL") == "hush" and not shade(), "Игрок вернулся, а уведомление висит")


def main():
    devices = subprocess.check_output(["adb", "devices"], text=True, timeout=30)
    emulators = re.findall(r"^(emulator-\d+)\s+device$", devices, re.MULTILINE)
    check(len(emulators) == 1, "Нужен один работающий эмулятор Android")

    def adb(*args, binary=False):
        result = call(emulators[0], *args)
        return result if binary else result.decode("utf-8", "replace").strip()

    check(adb("shell", "getprop", "ro.kernel.qemu") == "1", "Только для эмулятора")
    check(not adb("shell", "pm", "list", "packages", PACKAGE),
          "Тестовый пакет уже установлен, остановка без перезаписи")
    result = adb("install", "-t", OUT / "mur-episode-debug.apk")
    check("Success" in result, result)
    try:
        wait_for_launcher(adb)
        test(adb)
    except Exception:
        # Зависшую игру система закрывает сама и записывает, чем был занят каждый её поток. Первый — главный.
        print(adb("shell", "su 0 sh -c 'cat /data/anr/* | head -n 400'"), flush=True)
        raise
    finally:
        try:
            (OUT / "episode.png").write_bytes(adb("shell", "screencap", "-p", binary=True))
        finally:
            adb("uninstall", PACKAGE)


if __name__ == "__main__":
    main()
