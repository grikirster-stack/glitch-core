"""Дубли прохождения «Кто стучит из-под земли?» (docs/video_rust_story.md).

    python3 tools/video/rust_story_takes.py evening lake      снять эти дубли
    python3 tools/video/rust_story_takes.py all               снять все
    python3 tools/video/rust_story_takes.py list              какие дубли есть

Играет настоящий клиент игры на Rust, собранный студией (rust_story_studio.py): котик ходит, прыгает и щёлкает мышью
теми же клавишами, что и человек. Дубль снимают с записи мира, до которой историю домотал rust_story_worlds.py.

Дубль пишет `videos/rust-story/raw/<дубль>.mkv` (1280×720, 60 кадров, без потерь), звук игры `.s16` и дневник `.jsonl`.
В дневнике стоят метки, по ним потом собирается фильм:

    on:сцена / off:сцена   кусок, который пойдёт в монтаж
    say:реплика            отсюда звучит голос; картинка ждёт, пока он договорит
    fast:6 / fast:1        тут ничего не происходит, в монтаже ускорить
    всё остальное          событие: наехать, подписать, добавить звук
"""
from __future__ import annotations

import json
import shutil
import sys
from contextlib import contextmanager
from pathlib import Path

import numpy as np
from scipy.io import wavfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from rust_story_studio import ROOT, WORK, Studio  # noqa: E402

FILM = ROOT / "videos" / "rust-story"
VOICE, RAW, SAVES = FILM / "voice", FILM / "raw", WORK / "saves"
FPS = 60


# ------------------------------------------------------------------ ГОЛОС НА ПЛОЩАДКЕ
def phrases(key: str, hush: float = 0.16) -> list[tuple[float, float]]:
    """Где в записи слова, а где паузы: [(начало, конец)] в секундах."""
    rate, sound = wavfile.read(VOICE / f"{key}.wav")
    size = int(0.01 * rate)
    count = len(sound) // size
    level = np.sqrt((sound[:count * size].astype(np.float64).reshape(count, size) ** 2).mean(axis=1))
    loud = level > max(120.0, level.max() * 0.045)
    out: list[list[float]] = []
    for n in np.flatnonzero(loud):
        at = n * 0.01
        if out and at - out[-1][1] <= hush:
            out[-1][1] = at + 0.01
        else:
            out.append([at, at + 0.01])
    return [(a, b) for a, b in out if b - a > 0.04]


def length(key: str) -> float:
    rate, sound = wavfile.read(VOICE / f"{key}.wav")
    return len(sound) / rate


# ------------------------------------------------------------------ ПЛОЩАДКА
class Stage(Studio):
    """Игра и съёмочная группа при ней: считает кадры, ждёт голоса и водит котика."""

    HOME = "take"           # папка этой игры: .work/rust-story/home/take_<дубль>

    def __init__(self, name: str, **setup) -> None:
        self.name, self.count, self.free, self.at = name, 0, 0, (330.0, 200.0)
        self.begun: dict[str, int] = {}
        self.clock: float | None = None
        super().__init__(WORK / "home" / f"{self.HOME}_{name}", **setup)

    def go(self, frames: int = 1) -> dict:
        """Снять кадры. Часы мира стоят, если дубль их остановил: за длинный разговор не стемнеет."""
        self.count += int(frames)
        if self.clock is None:
            return super().go(frames)
        info, left = {}, int(frames)
        while left > 0:
            if self.count % 20 == 0 or left > 1:
                self.ask(f"time {self.clock}")
                self.ask("noshadows")
            info = super().go(min(left, 20))
            left -= 20
        return info

    # --- мир
    def play(self, save: str | None, *lines: str, settle: int = 40) -> dict:
        """Открыть запись мира и прибрать площадку: туман, тени, уведомления. `time` ещё и останавливает часы."""
        if save:
            self.ask(f"load {SAVES}/{save}.world")
            self.clock = None
        for line in lines:
            self.ask(line)
            if line.startswith("time "):
                self.clock = float(line.split()[1])
        info = self.go(settle)
        self.ask("hush")
        return info

    # --- плёнка
    def roll(self) -> None:
        self.film(RAW / self.name)
        self.count = self.free = 0

    def mark(self, words: str) -> None:
        self.ask(f"mark {words}")

    @contextmanager
    def scene(self, name: str, tail: float = 0.25):
        self.mark(f"on:{name}")
        yield
        self.quiet(tail)
        self.mark(f"off:{name}")

    @contextmanager
    def fast(self, times: float):
        self.mark(f"fast:{times}")
        yield
        self.mark("fast:1")

    # --- голос
    def quiet(self, pause: float = 0.12) -> None:
        """Дождаться, пока договорят."""
        rest = self.free + round(pause * FPS) - self.count
        if rest > 0:
            self.go(rest)

    def say(self, key: str, pause: float = 0.12) -> None:
        """Реплика: начинается, когда договорили прошлую, а кадр идёт дальше сразу."""
        self.quiet(pause)
        self.mark(f"say:{key}")
        self.begun[key] = self.count
        self.free = self.count + round(length(key) * FPS)

    def talk(self, *keys: str, pause: float = 0.12) -> None:
        """Разговор: реплики одна за другой, картинка ждёт последнюю."""
        for key in keys:
            self.say(key, pause)
        self.quiet(0)

    def until(self, key: str, second: float) -> None:
        """Дойти до этой секунды реплики."""
        rest = self.begun[key] + round(second * FPS) - self.count
        if rest > 0:
            self.go(rest)

    # --- мышь
    def glide(self, x: float, y: float, frames: int = 18) -> None:
        """Провести курсор по экрану, как рукой."""
        start = self.at
        for n in range(1, frames + 1):
            k = n / frames
            k = k * k * (3 - 2 * k)
            self.at = (start[0] + (x - start[0]) * k, start[1] + (y - start[1]) * k)
            self.mouse(*self.at)
            self.go(1)

    def press(self, x: float, y: float, frames: int = 18, hold: int = 5, after: int = 12) -> dict:
        """Подвести курсор и щёлкнуть."""
        self.glide(x, y, frames)
        self.ask("button 0 1")
        self.go(hold)
        self.ask("button 0 0")
        return self.go(after)

    def point(self, x: float, y: float, frames: int = 12, limit: int = 90) -> None:
        """Навести мышь на точку мира и держать её там, пока камера не остановится."""
        start, before = self.at, None
        for n in range(1, limit + 1):
            camera = json.loads(self.ask("brief"))["cam"]
            left, top, scale = camera
            goal = ((x - left) * scale, (y - top) * scale)
            k = min(1.0, n / frames)
            k = k * k * (3 - 2 * k)
            self.at = (start[0] + (goal[0] - start[0]) * k, start[1] + (goal[1] - start[1]) * k)
            self.mouse(*self.at)
            self.go(1)
            if n > frames and before and max(abs(a - b) for a, b in zip(camera, before)) < 0.02:
                return
            before = camera

    def put(self, kind: str, x: float, y: float) -> None:
        """Поставить постройку из лапы. Место не попало под мышь — навести ещё раз."""
        for _ in range(4):
            self.point(x, y)
            self.turn()
            if any(name == kind for name, *_ in self.state()["buildings"]):
                return
        raise RuntimeError(f"{self.name}: {kind} так и не встал")

    # --- лапы
    def walk(self, x: float, run: bool = False, near: float = 4, limit: int = 1500, jump: bool = True) -> dict:
        """Дойти до точки мира. Упёрся в ступеньку — прыгает."""
        info = json.loads(self.ask("brief"))
        side, stuck = None, 0
        if run:
            self.key("Sprint", True)
        for _ in range(limit):
            gap = x - info["hero"][0]
            if abs(gap) <= near:
                break
            want = "Right" if gap > 0 else "Left"
            if want != side:
                if side:
                    self.key(side, False)
                self.key(want, True)
                side = want
            info = self.go(1)
            stuck = 0 if abs(info["hero"][2]) > 12 else stuck + 1
            if jump and stuck in (6, 40, 80, 120):
                self.key("Jump", True)
                for _ in range(16):
                    info = self.go(1)
                self.key("Jump", False)
        if side:
            self.key(side, False)
        if run:
            self.key("Sprint", False)
        return self.go(1)

    def hop(self, times: int = 1, gap: int = 34) -> None:
        """Подпрыгнуть на месте от радости."""
        for _ in range(times):
            self.tap("Jump", hold=7, after=gap)

    def visit(self, number: int) -> None:
        """Подойти к жителю Мурграда и заговорить."""
        place = self.state()["folk"][number][1]
        hero = self.state()["hero"][0]
        self.walk(place + (24 if hero > place else -24), near=3)
        self.quiet(0.05)
        for _ in range(60):
            if "поговорить" in self.state()["plate"]:
                break
            place = self.state()["folk"][number][1]
            self.walk(place, near=14, limit=3)
        self.tap("Use", hold=6, after=20)

    def rhythm(self, *gaps: int) -> None:
        """Позвонить в колокольчик: паузы между ударами в кадрах."""
        for gap in gaps:
            self.tap("Use", hold=6, after=gap)

    def turn(self) -> None:
        """Правая кнопка мыши: поставить из лапы или повернуть постройку."""
        self.ask("button 1 1")
        self.go(6)
        self.ask("button 1 0")
        self.go(10)

    def wait(self, word: str, limit: int, where: str = "notes", step: int = 3) -> bool:
        """Снимать, пока игра не напишет это слово: в уведомлении, на плашке (plate) или у радистов (radio)."""
        for _ in range(limit // step):
            if word in str(self.state()[where]):
                return True
            self.go(step)
        return False

    def cabin(self, where: float = 168) -> None:
        """Зайти в котолёт и подойти к карте (136) или к красной кнопке (168)."""
        self.tap("Use", hold=6, after=30)
        corner = self.state()["room"]
        self.walk(corner[0] + where, near=3)


DAY = ("time 0.36", "noshadows", "reveal 250 0 420 70")


# ------------------------------------------------------------------ ДУБЛИ
def hook(s: Stage) -> None:
    """Крючок: сумерки, озеро, и из воды тянется лапа."""
    s.play("petal_in_paw", "time 0.64", "reveal 140 0 340 75", "tp 3130 700", "select 0")
    s.roll()
    with s.scene("paw"):
        s.walk(3050)
        s.say("h01")
        s.walk(2988)
        s.talk("h02", "h03")
        s.go(50)


def menu(s: Stage) -> None:
    """Меню: выбираем котика, пишем имя, начинаем."""
    s.go(40)
    s.roll()
    with s.scene("menu"):
        s.say("m01")
        s.glide(500, 230, 60)
        s.say("m02")
        s.glide(330, 150, 70)
        s.say("m03")
        s.say("m04")
        s.glide(420, 215, 80)
        s.quiet(0.1)
        s.glide(294, 225, 20)
        s.say("m05")
        words = [at for at, _ in phrases("m05")]
        stop = next((at for at in words if at > 2.0), 2.6)
        for n in range(3):
            s.until("m05", 0.9 + n * (stop - 1.0) / 3)
            s.press(294, 225, frames=2, after=4)
        s.mark("coal")
        s.say("m06")
        s.go(20)
        for _ in range(6):
            s.press(294, 225, frames=2, after=5)
        s.mark("lavender")
        s.say("m07")
        s.glide(445, 111, 30)
        s.quiet(0.1)
    with s.scene("name", tail=0.1):
        s.press(445, 111, frames=4, after=30)
        for x, y in ((363, 260), (318, 260), (272, 260)):
            s.press(x, y, frames=13, after=6)
        s.press(556, 321, frames=16, after=20)
        s.say("m08")
        s.press(384, 268, frames=26, after=0)
    s.go(30)


def first_day(s: Stage) -> None:
    """Начало мира: Большое дерево целиком, потом котик и первое бревно."""
    s.ask("begin 31337 0")
    s.roll()
    with s.scene("tree"):
        s.go(20)
        s.talk("a01", "a02", "a03")
    s.go(60)
    with s.scene("logs"):
        s.say("a04")
        s.walk(4936)
        y = json.loads(s.ask("brief"))["hero"][1] + 2
        s.point(4904, y)
        s.quiet(0)
        with s.fast(4):
            s.ask("button 0 1")
            s.go(130)
            s.ask("button 0 0")
            s.walk(4890)
            s.walk(4930)
            s.go(20)
    s.go(5)


def evening(s: Stage) -> None:
    """Вечер первого дня: колокольчик звонит сам, снизу отвечают."""
    s.play(None, "world 31337 0", "reveal 250 0 420 70", "time 0.592", "tp 5340 677", "select 8", settle=60)
    s.roll()
    with s.scene("bell"):
        s.say("b01")
        s.walk(5117)
        # Солнце садится, пока котик стоит у колокольчика: звонить внизу начинают в сумерках.
        for _ in range(30):
            s.clock += (0.645 - 0.592) / 30
            s.ask(f"time {s.clock:.4f}")
            s.go(2)
        s.mark("rings")
        s.go(64)
        s.talk("b02", "b03")
        s.ask("gaze 5070 566 4.6")
        s.go(26)
        s.mark("neighbour")
        s.talk("b13")
        s.go(16)
        s.talk("b04", "b05")
        s.go(10)
        s.mark("knock")
        s.rhythm(8, 8, 26)
        s.mark("asked")
        s.go(66)
        s.say("b06")
        s.wait("повторили", 420)
        s.mark("answered")
        s.go(6)
        s.free = s.count
        s.say("b07", 0)
        s.hop(2)
        s.talk("b08", "b09")
        s.go(8)
        s.ask("hush")
        s.mark("silly")
        s.rhythm(6, 6, 6, 22, 6, 6, 22, 6, 6, 6, 6)
        s.wait("слушай", 200, "plate")
        s.mark("silly_answer")
        s.go(150)
        s.say("b10")
        s.hop(3)
        s.talk("b11", "b12")
        s.go(30)


def folk(s: Stage) -> None:
    """Утренний опрос: кто что думает о стуке."""
    s.play("answered", *DAY, "reveal 250 0 480 75", "tp 5960 640", "select 8")
    s.roll()
    with s.scene("granny"):
        s.say("c01")
        s.visit(0)
        s.talk("c11", "c02")
    s.play(None, "tp 6240 640", "hush")
    with s.scene("smith"):
        s.visit(1)
        s.talk("c12", "c03")
    s.play(None, "tp 7120 860", "hush")
    with s.scene("scout"):
        s.visit(2)
        s.talk("c13")
    s.play(None, "tp 5690 300", "hush")
    with s.scene("star"):
        s.visit(4)
        s.talk("c14")
    s.play(None, "tp 6830 640", "hush")
    with s.scene("zel"):
        s.say("c04")
        s.visit(5)
        s.talk("c15", "c05", "c06", pause=0.25)
        s.go(20)


def gift(s: Stage) -> None:
    """Утро второго дня: подарок снизу, встреча у антенны и цветок."""
    s.play("dawn_gift", *DAY, "tp 5200 677")
    s.roll()
    with s.scene("gift"):
        s.say("d01")
        s.walk(5117)
        s.quiet(0.1)
        s.tap("Use", hold=6, after=30)
        s.mark("sprout")
        s.talk("d02")
        s.go(20)
    # Дальше один мир: у антенны поговорили, рядом посадили, рядом и выросло.
    s.play("plant", *DAY, "slot 1 39 1", "slot 2 4 14", "tp 5330 677", settle=60)
    with s.scene("antenna"):
        s.say("e01")
        s.walk(5400)
        s.quiet(0.1)
        s.walk(5446)
        for key, words in (("e02", "Кто съел"), ("e03", "Это антенна"), ("e04", "директор!"), ("e05", "вы в эфире")):
            s.wait(words, 420, "radio", step=1)
            s.mark(f"radio:{key}")
            s.talk(key, pause=0.05)
            if key != "e05" and words in str(s.state()["radio"]):
                s.tap("Use", hold=4, after=2)
        s.talk("e06", pause=0.3)
    s.ask("hush")
    with s.scene("plant"):
        s.say("d03")
        s.walk(5500)
        s.put("LightBud", 5528, 664)
        s.mark("planted")
        s.go(24)
        s.ask("select 1")
        s.walk(5550)
        s.put("Burner", 5576, 664)
        s.mark("burner")
        s.go(12)
        s.ask("select 2")
        s.walk(5562, near=3)
        s.point(5576, 664)
        s.go(4)
        s.tap("Use", hold=6, after=30)
        s.mark("beam")
        s.ask("hush")
        s.quiet(0.2)
        s.go(10)
        s.talk("d04", "d05")
        s.turn()
        s.go(18)
        s.turn()
        s.mark("aimed")
        s.go(20)
    s.walk(5596)
    with s.scene("grow"):
        s.go(10)
        s.mark("growing")
        # Дни ростка — по четыре секунды за кадр. Уголь подсыпаем заранее, свет держим дневной.
        for step in range(66):
            s.ask("walk live 4")
            if step % 30 == 29:
                s.ask("select 2")
                s.tap("Use", hold=2, after=1)
            s.ask("hush")
            s.go(3)
        s.mark("grown")
        s.go(16)
        s.talk("d06")
    with s.scene("pick"):
        s.say("d07")
        s.walk(5541, near=3)
        s.point(5528, 660)
        s.go(20)
        s.tap("Use", hold=6, after=40)
        s.mark("petals")
        s.quiet(0.2)
        s.go(40)


def lake(s: Stage) -> None:
    """Озеро вечером: рыбка, нырок, лапа и первое имя."""
    s.play("dawn_gift", "file game.day_number 5", "time 0.585", "reveal 140 0 340 75", "tp 3110 700", "select 8")
    s.roll()
    with s.scene("shore"):
        s.say("f01")
        s.walk(2935)
    with s.scene("dive"):
        s.walk(2836, jump=False)
        s.key("Down", True)
        s.key("Left", True)
        s.wait("рыбк", 1500, "plate", step=1)
        s.mark("fish")
        s.say("f02")
        s.tap("Use", hold=6, after=20)
        s.key("Left", False)
        s.mark("caught")
        s.quiet(0.1)
        s.say("f04")
        s.walk(2776, jump=False)
        with s.fast(2):
            s.wait("воздух", 600)
        s.mark("air")
        s.go(8)
        s.say("f03")
        s.quiet(0.1)
        s.talk("f05")
        s.go(20)
        s.key("Down", False)
        s.key("Up", True)
        s.go(80)
        s.key("Up", False)
    s.play("petal_in_paw", "time 0.62", "reveal 140 0 340 75", "tp 3060 700", "select 0")
    with s.scene("paw"):
        s.walk(2940)
        s.mark("paw")
        s.go(20)
        s.talk("f06", pause=0.3)
        s.talk("f07", "f08")
        s.tap("Use", hold=6, after=50)
        s.mark("mask")
        s.talk("f09")
        s.tap("Use", hold=6, after=6)
        s.mark("sing")
        s.talk("lululu", pause=0)
        s.go(40)
        s.mark("grove")
        s.talk("f11", "f12")
        s.go(60)


NAMES = (("meet", 154, "naluna"), ("two", 156, "minami"), ("three", 155, "ramira"),
         ("four", 158, "murramur"), ("five", 157, "lyamurlya"), ("six", 159, "vilyavi"))


def names(s: Stage) -> None:
    """Ещё шесть имён подряд: каждое — новый остров в небе."""
    s.roll()
    for number, (save, petal, word) in enumerate(NAMES):
        s.play(save, "file game.star_echo.worked 126; game.time_of_day 0.60", "reveal 140 0 340 75", "noshadows",
               f"slot 0 {petal} 3", "select 0", "tp 2940 700", settle=60)
        with s.scene(word):
            if number == 0:
                s.talk("g01")
            s.tap("Use", hold=6, after=22)
            s.mark(f"mask{number}")
            s.go(10)
            s.tap("Use", hold=6, after=2)
            s.mark(f"sing{number}")
            s.talk(word, pause=0)
            s.go(26)
            s.mark(f"island{number}")
            s.go(34)
    s.play("seven", "time 0.60", "reveal 140 0 340 75", "noshadows", "select 8", settle=60)
    with s.scene("seven"):
        s.talk("g02", "g03", "g04", pause=0.2)
        s.go(20)


def flight(s: Stage) -> None:
    """Первый полёт: котолёт, красная кнопка, космос, снег."""
    s.play("core", "file voyage.fuel 1.0; game.time_of_day 0.36; game.day_number 27", "noshadows",
           "reveal 140 0 260 75", "select 8")
    s.roll()
    with s.scene("rocket"):
        s.go(20)
        s.talk("i01")
    with s.scene("cabin"):
        s.cabin(168)
        s.talk("i02")
        s.go(8)
        s.tap("Use", hold=6, after=6)
        s.mark("button")
        with s.fast(3):
            s.go(60 * 6)
        s.mark("countdown")
        s.say("count")
        s.go(60 * 4)
        s.mark("liftoff")
        s.say("go")
        s.go(60 * 5)
    with s.scene("landing"):
        while s.state()["biome"] == 0:
            s.go(4)
        s.go(50)
        s.mark("landed")
        s.go(60 * 2)


LANDS = (("snow", 613, "j11"), ("mushroom", 661, "j12"), ("city", 693, "j13"), ("mountains", 789, "j14"),
         ("hell", 741, "j15"), ("forest", 517, "j16"), ("bones", 469, "j17"))


def letters(s: Stage) -> None:
    """Семь краёв — семь писем: котик подходит к терминалу и читает."""
    s.roll()
    for land, y, key in LANDS:
        s.play(f"arrive_{land}", "reveal 280 10 360 70", "noshadows", "time 0.4", f"tp 5120 {y}", "select 9", settle=70)
        with s.scene(land):
            s.go(34)
            s.walk(5220)
            s.go(16)
            s.key("Use", True)
            s.go(110)
            s.mark(f"letter:{land}")
            s.talk(key, pause=0)
            s.key("Use", False)
            if key == "j17":
                s.go(20)
        s.go(10)


def truth(s: Stage) -> None:
    """Карта полётов: у планеты ушки и хвост."""
    s.play("before_meeting", "time 0.61", "noshadows", "select 8", "tp 4872 677", settle=40)
    s.tap("Use", hold=6, after=30)
    corner = s.state()["room"]
    s.walk(corner[0] + 80, near=3)
    s.ask("hush")
    s.roll()
    with s.scene("map"):
        s.walk(corner[0] + 136, near=3)
        s.go(10)
        s.tap("Use", hold=6, after=44)
        s.mark("globe")
        s.talk("k11")
        s.talk("k02", "k03", "k04", "k05", "k06", pause=0.2)
        s.go(40)


# Что звучит, когда над ядром появились эти слова.
CALLS = {"Комета": ("l11",), "Искра": ("l12",), "Пёрышко": ("l13",), "Лу": ("l14", "l03"), "кто восьмой": ("eighth",),
         "Мур, ": ("murtim", "l04", "l05")}


def rollcall(s: Stage) -> None:
    """Ночь у Радужного ядра: сигнал семерым и первый голос котёнка."""
    s.play("home_card", "reveal 150 0 260 75", "time 0.8", "noshadows", "select 8", "tp 3120 693")
    s.roll()
    with s.scene("signal"):
        s.say("l01")
        s.walk(3052)
        s.quiet(0.1)
        s.key("Use", True)
        s.go(200)
        s.key("Use", False)
        s.mark("signal")
        s.ask("noshadows")
        s.talk("l02")
        s.ask("hold 4")
        s.go(60 * 4)
        s.mark("sent")
        waiting, script, before = [], dict(CALLS), ""
        for _ in range(60 * 45 // 2):
            state = s.state()
            words = state["call"]
            if words and words != before:
                s.mark(f"call:{words}")
                for start in [start for start in script if words.startswith(start) or start in words]:
                    waiting += script.pop(start)
            before = words
            if waiting and s.count >= s.free:
                s.say(waiting.pop(0), 0)
            if not script and not waiting and not state["concert"]:
                break
            s.go(2)
        s.go(40)


def meeting(s: Stage) -> None:
    """Точка сбора: семь хвостов, котёнок у грядки и ещё одно семечко."""
    s.play("before_meeting", "time 0.84", "noshadows", "select 8", "tp 4872 677", settle=40)
    s.tap("Use", hold=6, after=30)
    corner = s.state()["room"]
    s.walk(corner[0] + 110, near=3)
    s.ask("hush")
    s.roll()
    with s.scene("answer"):
        s.walk(corner[0] + 136, near=3)
        s.tap("Use", hold=6, after=60)
        s.mark("map")
        s.say("k12")
        s.go(60)
        s.press(92, 38, frames=40, after=40)
        s.mark("circle")
        s.quiet(0.1)
        s.press(160, 245, frames=30, after=2)
    with s.scene("grove"):
        s.mark("landing")
        s.go(60)
        s.talk("n11", pause=0.05)
        s.go(20)
        s.mark("tim")
        s.talk("murtim", "n12", "n01")
    for number, key in ((3, "n13"), (1, "n14")):
        s.ask(f"select {number}")
        with s.scene(f"friend{number}"):
            s.go(16)
            s.talk(key)
            s.go(16)
    with s.scene("plant"):
        s.say("n02")
        s.tap("Use", hold=6, after=60)
        s.tap("Use", hold=6, after=30)
        s.mark("flower")
        s.go(40)
        s.talk("n15")
        s.go(260)
        s.mark("stars")
        s.talk("n16")
        s.talk("n03")
        s.go(50)


def star_knock(s: Stage) -> None:
    """Вечером стучат уже с неба: звезда мигает, котик отвечает, и она повторяет."""
    s.play("seeded", "reveal 220 0 460 75", "time 0.72", "tp 5330 677", "select 8", "noshadows", settle=4)
    s.roll()
    with s.scene("call"):
        s.go(12)
        s.mark("blinks")
        s.go(52)
        s.say("o01")
        s.go(50)
        s.walk(5136, near=3)
        s.quiet(0.05)
        s.mark("ask")
        s.rhythm(8, 8, 26)
        for _ in range(300):
            if s.state()["star_light"] > 0.3:
                break
            s.go(1)
        s.mark("star")
        s.go(110)
        s.talk("o02")
        s.go(30)


SYLLABLES = {"LU": (159, 95), "NA": (243, 136), "MI": (264, 227), "RA": (206, 301)}


def star_name(s: Stage) -> None:
    """Телескоп: Тим набирает Лу-ми-на, Кир — Ми-ми-ми."""
    s.play("star_hears", "time 0.80", "noshadows", "select 8", "tp 4872 677", settle=40)
    s.cabin(136)
    s.ask("hush")
    s.roll()
    with s.scene("name"):
        s.tap("Use", hold=6, after=50)
        s.press(472, 117, frames=34, after=26)
        s.mark("wheel")
        s.say("o03")
        words = phrases("o03")
        s.until("o03", max(0.0, words[-2][0] - 1.6) if len(words) > 2 else 3.0)
        for syllable in ("LU", "MI", "NA"):
            s.press(*SYLLABLES[syllable], frames=16, after=6)
        s.mark("lumina")
        s.quiet(0.1)
        s.press(403, 324, frames=22, after=10)
        s.mark("kir_grabs")
        s.glide(*SYLLABLES["MI"], 14)
        s.say("o04", 0.05)
        for at, _ in (phrases("o04") + [(1.2, 0), (1.7, 0), (2.2, 0)])[1:4]:
            s.until("o04", at)
            s.press(*SYLLABLES["MI"], frames=1, after=3)
        s.mark("mimimi")
        s.quiet(0)
        s.say("o05", 0.05)
        s.glide(552, 324, 40)
        s.quiet(0)
        s.press(552, 324, frames=2, after=20)
        s.mark("named")
        s.go(20)
        s.talk("o06")
        s.go(60)


def star_flight(s: Stage) -> None:
    """Полёт к звезде по имени Ми-ми-ми."""
    number = 2 * 49 + 2 * 7 + 2
    s.play("star_hears", f"file game.afar.phase 3; game.afar.name {number}; voyage.loaded_for star/{number}; "
           f"voyage.target star/{number}; voyage.fuel 1.0", "time 0.36", "noshadows", "select 8", "tp 4872 677")
    s.cabin(168)
    s.ask("hush")
    s.roll()
    with s.scene("flight"):
        s.go(20)
        s.tap("Use", hold=6, after=6)
        s.mark("button")
        with s.fast(4):
            s.go(60 * 8)
        s.go(60 * 2)
        s.mark("liftoff")
        s.talk("o07", "o08")
        s.go(60 * 6)
        s.mark("landed")
        s.go(60 * 5)


def star_land(s: Stage) -> None:
    """На звезде: на слух, через обрыв, к котёнку, у которого кончился перекус."""
    s.play("mimimi_landed", "reveal 280 0 470 75", "noshadows", "time 0.36", "select 8", settle=50)
    s.roll()
    with s.scene("search"):
        s.say("o09")
        s.go(30)
        s.walk(5262)
        s.quiet(0.1)
        s.say("o10")
        s.go(16)
        s.walk(5300, near=2)
        spoken = phrases("o10")
        s.until("o10", spoken[-1][0] - 0.12)
        s.key("Right", True)
        s.go(26)
        s.mark("fall")
        while s.state()["hp"] > 90:
            s.go(1)
        s.key("Right", False)
        s.mark("ouch")
        s.say("o11", 0)
        s.quiet(0.1)
    with s.scene("swim"):
        with s.fast(4):
            s.walk(6340, run=True)
    s.play("mimimi_landed", "reveal 280 0 470 75", "noshadows", "time 0.36", "slot 7 56 4", "select 7", "tp 6440 760",
           settle=50)
    with s.scene("friend"):
        s.walk(6478)
        s.go(20)
        s.talk("o21", "o12")
        s.walk(6494, near=3)
        s.go(6)
        s.tap("Use", hold=6, after=30)
        s.mark("apple")
        s.go(16)
        s.talk("o22")
        s.go(20)
    s.go(60 * 6)
    with s.scene("ball"):
        s.mark("ball")
        s.talk("o23", "o13")
        s.go(10)
    s.go(60 * 2)
    with s.scene("gift"):
        s.mark("bell")
        s.talk("o24")
        s.go(40)


def bell(s: Stage) -> None:
    """Колокольчик звезды — на своё дерево."""
    s.play("star_hears", "file game.afar.phase 4; game.afar.name 114", "reveal 220 0 420 75", "time 0.64", "noshadows",
           "tp 5190 677", "select 8", settle=60)
    s.roll()
    with s.scene("bell"):
        s.walk(5110)
        s.ask("hush")
        s.go(24)
        s.tap("Use", hold=6, after=50)
        s.mark("hung")
        s.talk("o14")
        s.go(80)


# Какие страницы сказок идут в фильм и что на них звучит. Остальные котик пролистывает.
SHOWS = (
    ("theater_one", (("Куда укатился", ()), ("За клубком", ()), ("глаза у лапы", ()), ("у красной нитки", ("q11",)),
                     ("Последний узелок", ("q12", "q03")), ("А ещё раз", ()))),
    ("theater_two", (("Кто съел такую большую", ()), ("два котика", ("q13", "q04")), ("крутит ручку", ("q14",)),
                     ("вовсе не рыба", ("q15", "q05")), ("Конец!", ()))),
)


def theater(s: Stage) -> None:
    """Утренний театр: сказка про клубок и сказка про рыбу."""
    s.roll()
    for save, pages in SHOWS:
        s.play(save, "reveal 220 0 420 75", "time 0.36", "noshadows", "select 8", "tp 4860 700", settle=60)
        if save == "theater_one":
            with s.scene("curtain"):
                s.say("q01")
                s.walk(4790)
                s.quiet(0.1)
                s.talk("q02")
        else:
            s.walk(4790)
        for words, keys in pages:
            for _ in range(60):
                if words in s.state()["stage"]:
                    break
                s.tap("Use", hold=4, after=24)
            s.ask("hush")
            with s.scene(f"{save}:{words}", tail=0.15):
                s.mark(f"page:{words}")
                s.go(8)
                for key in keys:
                    s.talk(key)
                s.go(14 if keys else 84)


def final(s: Stage) -> None:
    """Прощание под звёздами: семь островов, семь колокольчиков и кошка из семи звёзд. И снова стук."""
    s.play("theater_one", "file game.afar.tales 1; game.afar.tale_day 40", "reveal 180 0 460 75", "time 0.72", "noshadows",
           "tp 5290 677", "select 8", settle=60)
    s.roll()
    with s.scene("home"):
        s.walk(5392)
        s.go(6)
        s.talk("r00")
        s.go(40)
        s.talk("r01", "r02", "r03", "r04", "r05", "r06", "r07", pause=0.2)
        s.go(30)
        s.mark("door")
        s.go(110)
        s.talk("r08")
        s.go(10)
        s.talk("r11", "r09", pause=0.25)
        s.go(120)


TAKES = {take.__name__: take for take in (
    hook, menu, first_day, evening, folk, gift, lake, names, flight, letters, truth, rollcall, meeting, star_knock,
    star_name, star_flight, star_land, bell, theater, final)}


def fresh(name: str, kind: type[Stage] = Stage) -> Stage:
    """Открыть дублю свою игру в пустой папке: прошлых проб она не помнит. В меню котик ещё не выбран."""
    shutil.rmtree(WORK / "home" / f"{kind.HOME}_{name}", ignore_errors=True)
    return kind(name, look=0, nick="Игрок") if name == "menu" else kind(name)


def shoot(name: str) -> None:
    """Снять один дубль."""
    stage = fresh(name)
    TAKES[name](stage)
    frames = stage.cut()
    stage.close()
    print(f"[дубль] {name}: {frames} кадров, {frames / FPS:.1f} с", flush=True)


if __name__ == "__main__":
    if sys.argv[1:] in ([], ["list"]):
        for take_name, take in TAKES.items():
            print(f"{take_name:12} {take.__doc__}")
    else:
        for take_name in TAKES if sys.argv[1:] == ["all"] else sys.argv[1:]:
            shoot(take_name)
