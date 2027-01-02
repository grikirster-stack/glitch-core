"""Монтаж «Кто стучит из-под земли?»: камера, вебка, накладки, титры и сборка файла (docs/video_rust_story.md).

    python3 tools/video/rust_story_film.py stills wide лист.png 4 480 12.5,63,100     # кадры на секундах — листом
    python3 tools/video/rust_story_film.py video wide 1/6                             # часть картинки: videos/rust-story/parts
    python3 tools/video/rust_story_film.py join wide                                  # части и звук → готовый ролик
    python3 tools/video/rust_story_film.py srt wide                                   # субтитры
    python3 tools/video/rust_story_film.py cover wide                                 # обложка

Вертикальный ролик собирается теми же командами, только вместо wide — tall.

Кадр ролика — это кадр дубля под камерой монтажного листа (rust_story_cut.py), вставки (rust_story_props.py) и вебка
(rust_story_webcam.py). Каждый кадр зависит только от своего номера, поэтому ролик рисуется частями параллельно.
"""
import functools
import io
import math
import subprocess
import sys
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

import physics_env as ENV
import rust_story_board as B
import rust_story_cut as C
import rust_story_lines as L
import rust_story_pixel as P
import rust_story_props as X
import rust_story_webcam as W
import yt_art as YA

PARTS = P.SHELF / "parts"
MOVE = 18                       # за столько кадров вебка переезжает на новое место
KICK = {0: 0.25, 1: 1.0, 2: 1.9, 3: 3.4}
BRAND = P.ROOT / "videos/brand"
SEED = P.ROOT / "videos/star-seed/star_seed.mp4"
FILES = {"wide": "rust_story.mp4", "tall": "rust_story_shorts.mp4"}
FONT = P.ROOT / ".tools/fonts/NotoSans-Black.ttf"
SAID = 690                      # середина подписи вертикального ролика, точки экрана: на стыке вебки и игры
# Титр: взгляд на ночной двор, верхняя строка (y, крупность), нижняя (текст, крупность, высота), земля, приписка (y, крупность).
TITLE = {
    "wide": {"eye": (320, 172, 1.6), "head": (112, 6), "tail": ("ИЗ-ПОД ЗЕМЛИ?", 5.6, 52), "ground": 212, "foot": (262, 2), "dirt": 200},
    "tall": {"eye": (330, 200, 1.4), "head": (300, 5.4), "tail": ("ИЗ-ПОД|ЗЕМЛИ?", 8.2, 156), "ground": 490, "foot": (512, 1.7), "dirt": 160},
}
BOARD = (100, 6, 500, 354)      # какая часть доски улик видна в вертикальном окне, и на сколько точек экрана она ниже его края
BOARD_DROP = 110


# ------------------------------------------------------------------ ГОЛОС
@functools.lru_cache(maxsize=256)
def loudness(name):
    """Громкость записи покадрово, 0…1: по ней открываются рты."""
    with wave.open(str(C.VOICE / f"{name}.wav")) as sound:
        rate = sound.getframerate()
        dots = np.frombuffer(sound.readframes(sound.getnframes()), np.int16).astype(np.float32) / 32768
    step = rate // P.FPS
    dots = dots[:len(dots) // step * step].reshape(-1, step)
    level = np.sqrt((dots ** 2).mean(1))
    level = np.convolve(level, (0.25, 0.5, 0.25), "same")
    return np.clip(level / max(1e-4, np.percentile(level, 92)), 0, 1)


# ------------------------------------------------------------------ ЧУЖОЕ ВИДЕО
class Strip:
    """Готовый ролик покадрово (заставка канала)."""

    def __init__(self, path, size, rate):
        self.path, self.size, self.rate = path, size, rate
        self.pipe, self.next, self.last = None, 0, None

    def at(self, index):
        w, h = self.size
        if self.pipe is None or index < self.next - 1:
            if self.pipe:
                self.pipe.kill()
            self.pipe = subprocess.Popen(
                [str(ENV.FFMPEG), "-v", "fatal", "-i", str(self.path), "-vf", f"fps={self.rate},scale={w}:{h}:flags=lanczos",
                 "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE)
            self.next = 0
        while self.next <= index:
            data = self.pipe.stdout.read(w * h * 3)
            if len(data) < w * h * 3:
                break
            self.last = Image.frombytes("RGB", (w, h), data)
            self.next += 1
        return self.last


@functools.lru_cache(maxsize=8)
def still(path, second, box, size):
    """Один кадр чужого ролика: вырезка box, уменьшенная до size."""
    x, y, w, h = box
    data = subprocess.run(
        [str(ENV.FFMPEG), "-v", "fatal", "-ss", str(second), "-i", str(path), "-frames:v", "1",
         "-vf", f"crop={w}:{h}:{x}:{y},scale={size[0]}:{size[1]}:flags=lanczos", "-f", "image2pipe", "-vcodec", "png", "-"],
        capture_output=True, check=True).stdout
    return Image.open(io.BytesIO(data)).convert("RGB")


# ------------------------------------------------------------------ ПОДПИСИ
@functools.lru_cache(maxsize=512)
def phrases(key, limit):
    """Реплика кусками под подпись: [(с какого кадра реплики, слова)]. Кусок сменяется в самой тихой паузе рядом со своим местом."""
    parts, size = L.pieces(L.caption(key)[2], limit), C.spoken(key)
    quiet = np.convolve(loudness(key), np.ones(9) / 9, "same")
    rows, done, total = [(0, parts[0])], 0, sum(map(len, parts))
    for before, part in zip(parts, parts[1:]):
        done += len(before)
        near, reach = size * done / total, 0.16 * size
        spots = np.arange(max(rows[-1][0] + 20, int(near - reach)), min(len(quiet) - 12, int(near + reach) + 1))
        cost = quiet[spots] + 0.2 * np.abs(spots - near) / reach if len(spots) else None
        rows.append((int(near) if cost is None else int(spots[cost.argmin()]) + 3, part))
    return rows


def stamp(frame):
    """Кадр → время субтитров."""
    ms = round(frame / P.FPS * 1000)
    return f"{ms // 3600000:02d}:{ms // 60000 % 60:02d}:{ms // 1000 % 60:02d},{ms % 1000:03d}"


def srt(name):
    """Субтитры: кто говорит и что; меняются вместе с голосом."""
    rows = []
    for at, key in C.film(name).voices:
        who = L.caption(key)[0]
        parts = phrases(key, 84 - len(who) - 2)
        stops = [start for start, _words in parts[1:]] + [max(C.spoken(key) + 12, 60)]
        rows += [[at + start, at + stop, words if start else f"{who}: {words}"] for (start, words), stop in zip(parts, stops)]
    rows.sort()
    for row, after in zip(rows, rows[1:]):
        row[1] = min(row[1], after[0] - 1)
    text = "\n".join(f"{n}\n{stamp(a)} --> {stamp(b)}\n" + "\n".join(L.halves(words, 42)) + "\n" for n, (a, b, words) in enumerate(rows, 1))
    path = P.SHELF / FILES[name].replace(".mp4", ".ru.srt")
    path.write_text(text, encoding="utf-8")
    print(path, f"титров {len(rows)}, самый короткий {min(b - a for a, b, _ in rows) / P.FPS:.2f} с")


def rounded(size, radius):
    mask = Image.new("L", (size[0] * 2, size[1] * 2), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size[0] * 2 - 1, size[1] * 2 - 1], radius * 2, fill=255)
    return mask.resize(size, Image.LANCZOS)


# ------------------------------------------------------------------ ФИЛЬМ
class Film:
    """Рисует кадр ролика по его номеру."""

    def __init__(self, name):
        self.cut = C.film(name)
        self.name = name
        self.size = (P.W * P.UNIT, P.H * P.UNIT) if name == "wide" else (1080, 1920)
        self.w, self.h = (side // P.UNIT for side in self.size)
        self.reels = {}
        self.intro = Strip(BRAND / "kirborgg_intro.mp4", (1248, 842), 24)
        self.talk = [(at, at + C.spoken(key), key) for at, key in self.cut.voices]
        self.shelf = {}
        for e in self.cut.events:
            for page in range(int(e["at"]) // 120, int(e["at"] + e["frames"]) // 120 + 1):
                self.shelf.setdefault(page, []).append(e)
        self.kicks = [(at, KICK[power]) for e in self.cut.events if e["kind"] == "beats" for at, power in e["hits"]]
        self.kicks += [(e["at"] + 7, 1.9) for e in self.cut.events if e["kind"] == "stamp"]
        self.kicks += [(e["at"] + 53, 1.9) for e in self.cut.events if e["kind"] == "stamp" and e.get("right")]
        self.kicks += [(e["at"] + 9, 1.1) for e in self.cut.events if e["kind"] == "slap"]
        self.kicks.sort()

    # -------------------------------------------------------------- ЧТО ВСТАВКИ СПРАШИВАЮТ
    def active(self, now, kind=None):
        return [e for e in self.shelf.get(now // 120, ()) if e["at"] <= now < e["at"] + e["frames"] and kind in (None, e["kind"])]

    @staticmethod
    def row(shot, now):
        """Строка дневника дубля на кадре фильма."""
        return C.diary(shot.take).rows[shot.raw(now)]

    @staticmethod
    def hold(shot, now):
        return min(max(now, shot.start), shot.end - 1)

    def spot(self, now, e):
        """Куда вставке: точка холста, кадра игры или мира."""
        shot = e.get("shot")
        if shot is None:
            return e["x"], e["y"]
        now = self.hold(shot, now)
        return shot.world(now, e["x"], e["y"]) if e.get("world") else shot.spot(now, e["x"], e["y"])

    def world(self, now, shot, x, y):
        return shot.world(self.hold(shot, now), x, y)

    def eye(self, now, shot, x, y):
        return shot.spot(self.hold(shot, now), x, y)

    def zoom(self, now, e):
        shot = e.get("shot")
        if shot is None:
            return 1.0
        now = self.hold(shot, now)
        scale = self.row(shot, now)["cam"][2] if e.get("world") else 1
        return shot.eye(now)[2] * scale

    def voice(self, who, now):
        """Громкость голоса who на этом кадре."""
        best = 0.0
        for start, stop, key in self.talk:
            if start <= now < stop:
                name = L.speaker(key)
                if name == who:
                    level = loudness(key)
                elif key in L.CHOIR and who in L.CHOIR_VOICES[L.CHOIR[key][0]]:
                    level = loudness(f"choir_{key}_{who}")
                else:
                    continue
                best = max(best, float(level[min(len(level) - 1, now - start)]))
        return best

    def keepsake(self):
        """Карточка «Звёздное зёрнышко» с Зелёнчиком, в точках экрана."""
        return keepsake()

    # -------------------------------------------------------------- КАМЕРА
    def shake(self, now):
        """Толчки от ударов и качка: сдвиг в точках кадра и наезд."""
        dx = dy = 0.0
        push = 1.0
        for at, power in self.kicks:
            t = now - at
            if 0 <= t < 24:
                fade = power * math.exp(-t / 5)
                dy += 2.4 * fade * math.cos(t * 1.25)
                dx += 1.0 * fade * math.sin(t * 1.7)
                push += 0.011 * fade
        for e in self.active(now, "sway"):
            t = now - e["at"]
            k = P.clip(t / 60) * P.clip((e["at"] + e["frames"] - now) / 40)
            dy += e["power"] * k * math.sin(t / e["period"] * math.tau)
            push += 0.045 * k
        return dx, dy, push

    def reel(self, take):
        if take not in self.reels:
            for old in [name for name in self.reels if name != take][1:]:
                self.reels.pop(old).close()
            self.reels[take] = P.Reel(take)
        return self.reels[take]

    def framed(self, page):
        """Картинка окна игры на холсте: в вертикальном ролике над ней остаётся место для вебки."""
        if page.size == self.size:
            return page
        whole = Image.new("RGB", self.size, P.INK)
        whole.paste(page, tuple(side * P.UNIT for side in self.cut.window[:2]))
        return whole

    def base(self, now):
        """Кадр без накладок и средний цвет экрана — им подсвечена комната в вебке."""
        piece = self.cut.piece(now)
        dx, dy, push = self.shake(now)
        if piece.kind == "take":
            frame = self.reel(piece.take).at(piece.raw(now))
            x, y, zoom = piece.eye(now)
            left, top, wide, high = self.cut.window
            page = P.view(frame, x + dx, y + dy, zoom * push, (wide * P.UNIT, high * P.UNIT))
            tone = frame[::15, ::15].copy().view(np.uint8).reshape(-1, 4)[:, :3].mean(0)
            return self.framed(page), tone
        if piece.kind == "board":
            clock = piece.about["clock"] + now - piece.start
            page = B.board(clock, self.cut.board) if self.name == "wide" else tall_board(B.board(clock, self.cut.board, strips=False))
            if push > 1.001:
                w, h = page.size
                mx, my = w * (1 - 1 / push) / 2, h * (1 - 1 / push) / 2
                page = page.resize(page.size, Image.BILINEAR, box=(mx, my + dy, w - mx, h - my + dy) if abs(dy) < my else (mx, my, w - mx, h - my))
            return self.framed(page), np.array((170, 120, 80))
        return {"title": self.knock, "intro": self.brand, "outro": self.goodbye}[piece.kind](now - piece.start, piece), np.array((60, 60, 110))

    # -------------------------------------------------------------- ВЕБКА
    def webcam(self, stage, now, tone):
        places = self.cut.places
        n = max(k for k, (at, _name) in enumerate(places) if at <= now)
        x, y, scale = C.PLACES[places[n][1]]
        k = (now - places[n][0]) / MOVE
        if n and k < 1:
            x0, y0, scale0 = C.PLACES[places[n - 1][1]]
            k = P.ease(k)
            x, y, scale = P.between(x0, x, k), P.between(y0, y, k), scale0 * (scale / scale0) ** k
        if y - 39 * scale >= self.h:
            return
        look = {"wear": "own", "late": 0.0, "cookies": 7, "ball": False}
        for at, changes in self.cut.moods:
            if at <= now:
                look.update(changes)
        acts, since = {}, {}
        turns = [(at, stop + C.ACT_TAIL, W.ACTS.get(key, {})) for at, stop, key in self.talk]
        turns += [(e["at"], e["at"] + e["frames"], e["acts"]) for e in self.active(now, "act")]
        for at, stop, poses in turns:
            if at <= now < stop:
                for who, act in poses.items():
                    if since.get(who, -1) <= at:
                        acts[who], since[who] = (act, now - at), at
        piece = self.cut.piece(now)
        pad = 0
        if piece.kind == "take":
            row = self.row(piece, now)
            busy = [key for key in row["keys"] if key not in ("Left", "Right")] or row["mouse"][2]
            pad = 1 if busy else (now // 9 % 2 if row["keys"] else 0)
        shake, opened, mum = 0, 0.0, None
        for e in self.active(now, "door"):
            shake = next((1 if (now - at) // 2 % 2 else -1 for at in e["hits"] if 0 <= now - at < 9), 0)
            opened = P.clip((now - e["opened"]) / 20)
            mum = now - e["mum"] if now >= e["mum"] else None
        page, marks = W.webcam(now, acts, {who: self.voice(who, now) for who in ("tim", "kir")}, glow=tone, pad=pad, shake=shake, opened=opened,
                               mum=mum, **look)
        shadow = Image.new("RGBA", (W.SIZE[0] + 4, W.SIZE[1] + 4), (*P.INK, 110))
        stage.put(shadow, x + 1.5, y + 2, scale)
        stage.put(page, x, y, scale)
        for art, mx, my, size in marks:
            stage.put(art, x + (mx - W.SIZE[0] / 2) * scale, y + (my - W.SIZE[1] / 2) * scale, size * (0.5 + 0.5 * scale))

    # -------------------------------------------------------------- КАДР
    def picture(self, now):
        page, tone = self.base(now)
        stage = P.Stage(page)
        events = self.active(now)
        for kind, draw in X.LAYERS:
            for e in events:
                if e["kind"] == kind:
                    draw(stage, self, now, e)
        for e in events:
            if e["kind"] == "iris":
                half = e["frames"] // 2
                t = now - e["at"]
                x, y = e["out"] if t < half else e["into"]
                far = max(math.hypot(x - cx, y - cy) for cx in (0, self.w) for cy in (0, self.h)) / 0.84
                k = P.clip(t / (half - 1)) if t < half else P.clip((t - half + 1) / half)
                P.iris(stage, far * ((1 - k) ** 1.6 if t < half else k ** 1.6), x, y)
        self.webcam(stage, now, tone)
        for kind, draw in X.OVER_WEB:
            for e in events:
                if e["kind"] == kind:
                    draw(stage, self, now, e)
        if self.name == "tall":
            self.subtitle(page, now)
        return page

    def subtitle(self, page, now):
        """Подпись вертикального ролика: её читают те, кто смотрит без звука."""
        said = [(start, stop, key) for start, stop, key in self.talk if start <= now < stop + 10]
        if not said:
            return
        start, _stop, key = said[-1]
        since, words = [(now - start - at, words) for at, words in phrases(key, L.SLOW.get(key, 36)) if now >= start + at][-1]
        name, color, _text = L.caption(key)
        art = lettering(None if L.speaker(key) in ("tim", "kir", "duo") else name, tuple(L.halves(words, 18)), color)
        size = 0.84 + 0.16 * P.back(since / 7, 2.4)
        if size != 1:
            art = art.resize((round(art.width * size), round(art.height * size)), Image.BILINEAR)
        page.paste(art.convert("RGB"), ((page.width - art.width) // 2, SAID - art.height // 2), art.getchannel("A"))

    # -------------------------------------------------------------- ТИТР, ЗАСТАВКА, КОНЦОВКА
    def knock(self, t, piece):
        """«КТО СТУЧИТ» падает сверху, «ИЗ-ПОД ЗЕМЛИ?» выбивается снизу в три удара."""
        dx, dy, push = self.shake(piece.start + t)
        plan = TITLE[self.name]
        x, y, zoom = plan["eye"]
        page = self.framed(P.view(P.snap("evening", 1189), x + dx, y + dy, zoom * push, tuple(side * P.UNIT for side in self.cut.window[2:])))
        stage = P.Stage(page)
        stage.shade(0.62)
        ground = plan["ground"]
        into = P.clip((t - 4) / 14)
        if into > 0:
            y, size = plan["head"]
            stage.put(P.write("КТО СТУЧИТ", P.CREAM, 1, P.INK), self.w / 2, y - 150 * (1 - P.back(into, 1.2)), size)
        hits = [e for e in piece.about["hits"] if t >= e]
        if hits:
            now = P.back((t - hits[-1]) / 9, 2.2)
            level = {1: 0.0, 2: 0.36, 3: 0.7}[len(hits)]
            step = {1: 0.36, 2: 0.34, 3: 0.3}[len(hits)]
            text, size, height = plan["tail"]
            up = (level + step * now) * height
            art = P.write(text, P.YEL, 1, P.INK, align="center")
            unit = P.UNIT
            big = art.resize((round(art.width * size * unit), round(art.height * size * unit)), Image.NEAREST)
            seen = min(big.height, max(0, round(up * unit)))
            if seen:
                part = big.crop((0, 0, big.width, seen))
                page.paste(part.convert("RGB"), (round((self.w * unit - big.width) / 2), round(ground * unit) - seen), part.getchannel("A"))
        pen = ImageDraw.Draw(page)
        for n, at in enumerate(hits):
            rng = np.random.default_rng(at)
            since = t - at
            if since < 46:
                for _ in range(26):
                    x = self.w / 2 + rng.uniform(-plan["dirt"], plan["dirt"])
                    vx, vy, side = rng.uniform(-1.3, 1.3), rng.uniform(1.4, 3.4) * (0.7 + 0.25 * n), int(rng.integers(2, 5))
                    y = ground - vy * since + 0.075 * since ** 2
                    if y < ground + 4:
                        x += vx * since
                        tone = [(122, 84, 60), (92, 62, 50), (168, 122, 84)][int(rng.integers(0, 3))]
                        pen.rectangle([x * 3, y * 3, (x + side) * 3 - 1, (y + side) * 3 - 1], fill=tone)
        k = P.clip((t - piece.about["hits"][-1] - 16) / 12)
        if k > 0:
            y, size = plan["foot"]
            stage.put(P.write("ПРОХОЖДЕНИЕ «МУР-ГЛИТЧ» НА RUST", P.TEAL, 1, P.INK), self.w / 2, y + 8 * (1 - k), size, alpha=k)
        stage.shade(1 - P.clip(t / 6))
        stage.shade(1 - P.clip((piece.frames - t) / 10))
        return page

    def brand(self, t, piece):
        """Заставка канала: карточка со скруглением поверх размытого кадра игры."""
        page = blurred("menu", 200).copy()
        k = P.back(t / 22, 1.4) if t < 22 else 1.0
        leave = P.clip((piece.frames - t) / 18)
        size = k * (0.7 + 0.3 * P.ease(leave))
        w, h = round(1248 * size), round(842 * size)
        if w > 8 and leave > 0.02:
            shot = self.intro.at(min(144, int(max(0, t - 6) * 24 / P.FPS)))
            card = shot if size == 1 else shot.resize((w, h), Image.BILINEAR)
            mask = rounded((w, h), round(36 * size)).point(lambda v: int(v * leave))
            left, top = (1920 - w) // 2, (1080 - h) // 2
            page.paste(P.INK, (left - 10, top + 6), rounded((w + 20, h + 20), round(44 * size)).point(lambda v: int(v * 0.4 * leave)))
            page.paste(card, (left, top), mask)
        return page

    def goodbye(self, t, piece):
        """Концовка: ночь, три котика прыгают, место под следующую серию."""
        page = night().copy()
        stage = P.Stage(page)
        k = P.back((t - 8) / 16)
        frame = P.plate(236, 135, fill=(10, 14, 26), edge=P.YEL, alpha=235)
        pen = ImageDraw.Draw(frame)
        for x, y in B.STARS:
            pen.ellipse([118 + x * 5.2 - 1, 66 + y * 4 - 1, 118 + x * 5.2 + 1, 66 + y * 4 + 1], fill=(255, 226, 150, 255))
        road = [(118 + x * 5.2, 66 + y * 4) for x, y in B.STARS]
        pen.line(B.along(road + road[:1], P.clip((t - 40) / 120) * 7), fill=(255, 226, 150, 150), width=1)
        stage.put(frame, 178, 122, k)
        stage.put(P.write("СМОТРИ ДАЛЬШЕ", P.YEL, 1, P.INK), 178, 40, 2 * k)
        k = P.back((t - 20) / 16)
        seat = Image.new("RGBA", (92, 92), (0, 0, 0, 0))
        ImageDraw.Draw(seat).ellipse([1, 1, 90, 90], fill=(10, 14, 26, 235), outline=(*P.TEAL, 255), width=2)
        stage.put(seat, 470, 122, k)
        stage.put(P.write("ПОДПИШИСЬ", P.TEAL, 1, P.INK), 470, 40, 2 * k)
        lines = [("НАЗОВИ СВОЮ ЗВЕЗДУ: ТРИ СЛОГА В КОММЕНТАРИЯХ", P.CREAM, 60), ("ИГРА БЕСПЛАТНАЯ, ССЫЛКА В ОПИСАНИИ", P.YEL, 90)]
        for n, (text, color, at) in enumerate(lines):
            stage.put(P.write(text, color, 1, P.INK), P.W / 2, 208 + n * 20 + 8 * (1 - P.clip((t - at) / 12)), 5 / 3, alpha=P.clip((t - at) / 12))
        for n, (who, x) in enumerate((("kir", 214), ("zel", 320), ("tim", 426))):
            beat = (t + n * 9) % 72
            hop = sum(16 * math.sin(math.pi * (beat - a) / 16) for a in (0, 18) if a <= beat < a + 16)
            hop += 26 * math.sin(math.pi * (beat - 36) / 26) if 36 <= beat < 62 else 0
            body = W.cat(who, "own", 5 if hop > 6 else t // 42 % 2, 1 if hop > 6 else 0)
            shade = Image.new("RGBA", (40, 8), (0, 0, 0, 0))
            ImageDraw.Draw(shade).ellipse([0, 0, 39, 7], fill=(*P.INK, 110))
            stage.put(shade, x, 343, 1.5 * (1 - hop / 90))
            stage.put(body, x, 297 - hop, 2.4)
        stage.shade(1 - P.clip(t / 16))
        stage.shade(1 - P.clip((piece.frames - t) / 36))
        return page

    def close(self):
        for reel in self.reels.values():
            reel.close()
        if self.intro.pipe:
            self.intro.pipe.kill()


@functools.lru_cache(maxsize=1)
def keepsake():
    paper = P.plate(108, 82, fill=(246, 240, 224), edge=(206, 194, 170), alpha=255)
    label = P.write("«ЗВЁЗДНОЕ|ЗЁРНЫШКО»", (70, 56, 60), align="center", leading=1)
    P.over(paper, label, (108 - label.width) // 2, 63)
    big = paper.resize((108 * 3, 82 * 3), Image.NEAREST)
    big.paste(still(SEED, 77, (430, 270, 320, 180), (300, 168)), (12, 12))
    return big


@functools.lru_cache(maxsize=2)
def blurred(take, frame):
    page = P.view(P.snap(take, frame), 320, 180, 1.1).filter(ImageFilter.GaussianBlur(26))
    return Image.blend(page, Image.new("RGB", page.size, P.INK), 0.45)


@functools.lru_cache(maxsize=1)
def night():
    """Ночь на Мурре из последнего кадра прохождения."""
    page = P.view(P.snap("final", 2600), 320, 180, 1.0)
    return Image.blend(page.filter(ImageFilter.GaussianBlur(7)), Image.new("RGB", page.size, P.INK), 0.5)


def board_part(page):
    """Видимая часть доски в точках вертикального экрана."""
    x0, y0, x1, y1 = (side * P.UNIT for side in BOARD)
    k = 1080 / (x1 - x0)
    return page.resize((1080, round((y1 - y0) * k)), Image.LANCZOS, box=(x0, y0, x1, y1))


@functools.lru_cache(maxsize=1)
def tall_cork():
    """Пробка на всё вертикальное окно: выше и ниже доски — та же пробка, отражённая, шва не видно."""
    part = board_part(B.cork().convert("RGB").resize((P.W * P.UNIT, P.H * P.UNIT), Image.NEAREST))
    flip = part.transpose(Image.FLIP_TOP_BOTTOM)
    page = Image.new("RGB", (1080, 1296))
    page.paste(flip, (0, BOARD_DROP - part.height))
    page.paste(flip, (0, BOARD_DROP + part.height))
    return page


def tall_board(page):
    """Доска улик в вертикальном окне 1080×1296: нитка со снимками во всю ширину."""
    out = tall_cork().copy()
    out.paste(board_part(page), (0, BOARD_DROP))
    return out


@functools.lru_cache(maxsize=12)
def lettering(name, rows, color, size=70):
    """Крупные буквы с обводкой: одна-две строки и, если говорит герой игры, кто это."""
    lines = [(row, ImageFont.truetype(str(FONT), size), color, 10) for row in rows]
    if name:
        lines.insert(0, (name, ImageFont.truetype(str(FONT), 36), P.CREAM, 7))
    steps = [round(font.size * (1.18 if stroke == 10 else 1.35)) for _text, font, _color, stroke in lines]
    art = Image.new("RGBA", (1080, sum(steps) + 40), (0, 0, 0, 0))
    pen, y = ImageDraw.Draw(art), 20
    for (text, font, tone, stroke), step in zip(lines, steps):
        for shift, fill, edge in ((5, (*P.INK, 150), (*P.INK, 150)), (0, (*tone, 255), (*P.INK, 255))):
            pen.text((540, y + step / 2 + shift), text, font=font, fill=fill, anchor="mm", stroke_width=stroke, stroke_fill=edge)
        y += step
    return art


# ------------------------------------------------------------------ КОМАНДЫ
def stills(name, out, cols, width, seconds):
    """Кадры на нужных секундах одним листом."""
    film = Film(name)
    tiles = []
    for second in seconds:
        now = min(film.cut.total - 1, round(second * P.FPS))
        page = film.picture(now)
        tiles.append(page.resize((width, round(page.height * width / page.width)), Image.LANCZOS))
    w, h = tiles[0].size
    sheet = Image.new("RGB", (cols * w, (len(tiles) + cols - 1) // cols * h))
    for n, tile in enumerate(tiles):
        sheet.paste(tile, (n % cols * w, n // cols * h))
    sheet.save(out)
    film.close()


def video(name, part):
    """Часть k из n в файл без звука."""
    k, n = map(int, part.split("/"))
    film = Film(name)
    PARTS.mkdir(parents=True, exist_ok=True)
    first, last = (film.cut.total * edge // n for edge in (k - 1, k))
    w, h = film.size
    out = PARTS / f"{name}_{k:02d}.mp4"
    pipe = subprocess.Popen(
        [str(ENV.FFMPEG), "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-r", str(P.FPS), "-i", "-",
         "-an", "-c:v", "libx264", "-preset", "faster", "-crf", "17", "-g", str(P.FPS * 2), "-bf", "2", "-pix_fmt", "yuv420p", "-threads", "3",
         "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
         "-color_range", "tv", "-video_track_timescale", "15360", str(out)], stdin=subprocess.PIPE)
    for now in range(first, last):
        pipe.stdin.write(film.picture(now).tobytes())
        if (now - first) % 300 == 0:
            print(f"{k}/{n}: {now - first} из {last - first}", flush=True)
    pipe.stdin.close()
    code = pipe.wait()
    film.close()
    if code:
        raise SystemExit(f"ffmpeg: {code}")
    print(f"{k}/{n}: готово", flush=True)


def cover(name):
    """Обложка: лапа из ночного озера и два сыщика с открытыми ртами."""
    YA.FONT_BLACK = YA.FONT_BOLD = str(FONT)
    tall = name == "tall"
    size, zoom, cat = ((1080, 1920), 9, 17) if tall else ((1280, 720), 7, 12)
    w, h = size
    frame = P.picture(P.snap("hook", 300)).convert("RGB")
    page = YA.vignette(YA.punch(YA.crop_zoom(frame, (246, 150) if tall else (240, 146), zoom, size), 1.45, 1.16, 1.08), 0.45).convert("RGBA")
    for who, x, turn in (("tim", 0.21 if tall else 0.115, 5), ("kir", 0.79 if tall else 0.885, -5)):
        body = W.cat(who, "own", 6, 2).resize((48 * cat, 48 * cat), Image.NEAREST)
        rim = Image.new("RGBA", body.size, (255, 255, 255, 255))
        rim.putalpha(body.getchannel("A").filter(ImageFilter.MaxFilter(13)))
        rim.alpha_composite(body)
        rim = rim.rotate(turn, Image.BICUBIC)
        page.alpha_composite(rim, (round(w * x - rim.width / 2), h - round(rim.height * 0.86)))
    pen = ImageDraw.Draw(page)
    rows = ("ЧЬЯ ЭТО", "ЛАПА?!") if tall else ("ЧЬЯ ЭТО ЛАПА?!",)
    y = 250 if tall else 96
    for n, row in enumerate(rows):
        letters = YA.fit_size(row, w - 80, 230 if tall else 150, stroke=14)
        YA.text_outlined(pen, (w / 2, y + n * letters), row, letters, fill=YA.YELLOW if n == len(rows) - 1 else YA.WHITE, stroke=14, shadow=8)
    YA.sticker(pen, (w / 2, h * (0.95 if tall else 0.925)), "МУР-ГЛИТЧ НА RUST", 70 if tall else 50)
    out = P.SHELF / FILES[name].replace(".mp4", "_cover.jpg")
    page.convert("RGB").save(out, quality=93, optimize=True)
    print(out)


def frames_in(path):
    """Сколько кадров в файле."""
    told = subprocess.run(
        [str(ENV.FFPROBE), "-v", "error", "-select_streams", "v:0", "-count_packets", "-show_entries", "stream=nb_read_packets",
         "-of", "csv=p=0", str(path)], capture_output=True, text=True, check=True)
    return int(told.stdout.strip().strip(","))


def join(name):
    """Части картинки и звук → готовый ролик."""
    parts = sorted(PARTS.glob(f"{name}_[0-9]*.mp4"))
    frames, total = sum(map(frames_in, parts)), C.film(name).total
    if frames != total:
        raise SystemExit(f"В частях {frames} кадров, а в монтажном листе {total}. Нарисуй все части одним делением, лишние убери: {PARTS}")
    listing = PARTS / f"{name}.txt"
    listing.write_text("".join(f"file '{path.name}'\n" for path in parts), encoding="utf-8")
    out = P.SHELF / FILES[name]
    subprocess.run(
        [str(ENV.FFMPEG), "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", str(listing), "-i", str(PARTS / f"{name}.wav"),
         "-map", "0:v", "-map", "1:a", "-c:v", "copy", "-c:a", "aac", "-b:a", "320k", "-video_track_timescale", "15360",
         "-movflags", "+faststart", str(out)], check=True)
    print(out, f"частей {len(parts)}, кадров {total}")


def main():
    verb, name, *rest = sys.argv[1:]
    if verb == "stills":
        stills(name, rest[0], int(rest[1]), int(rest[2]), [float(one) for one in rest[3].split(",")])
    elif verb == "video":
        video(name, rest[0])
    elif verb == "join":
        join(name)
    elif verb == "srt":
        srt(name)
    elif verb == "cover":
        cover(name)
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
