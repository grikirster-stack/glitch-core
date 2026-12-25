"""Сборка «Звёздного зёрнышка 3»: из дублей — один фильм без монтажа (сценарий — docs/video_star_seed_3.md).

    python3 tools/video/star3_film.py wide           # videos/star-seed-3/raw/film_wide.mov + film_wide.json
    python3 tools/video/star3_film.py tall           # то же для вертикали
    python3 tools/video/star3_film.py wide --stills папка кадр кадр …   # отдельные кадры фильма в png

Дубли сняты порознь по декорациям (tools/video/star3_director.py), здесь планы встают по порядку сценария.
Кадры MJPEG переносятся из дублей байт в байт. Заново рисуются только два перехода, которых в игре не снять:
камера входит в правый экран Адеквита («поклон» → Мурлуга) и выходит из него («розовый» → «навсегда»).

Планы подрезаны так, чтобы каждая глава занимала целое число долей музыки (доля — 45 кадров, 80 уд/мин).
В film_*.json — где какой план, на каком кадре звучит каждая реплика и каждый звук.
"""
import io
import json
from pathlib import Path
import struct
import subprocess
import sys
import wave

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star3_director as D3  # noqa: E402

FPS = D3.FPS
RAW = D3.RAW
SIZE = {view: tuple(int(v) for v in text.split("x")) for view, text in D3.SIZES.items()}
BEAT = 45                        # кадров в доле музыки
RATE = 48000
STEP = RATE // FPS               # отсчётов звука на кадр
FEET = tuple(v * 16 for v in D3.ADEKVIT_SPOT)          # ступни Адеквита, px мира
MONITORS = {"left": (-57, -76, -9, -49), "right": (9, -76, 57, -49)}     # экраны от ступней, когда он кланяется

# Главы: ключ → первый план. Подрезка планов (кадры плана): с какого и до какого; None — как снято.
CHAPTERS = (("hall", "небо"), ("dream", "вихрь"), ("adekvit", "рухнуло"), ("murluga", "холм"), ("luminara", "навсегда"))
TRIM = {"небо": (15, None), "огни": (0, 150), "достаточно": (0, 162), "холм": (144, 324), "ступай": (0, 375)}
PUSH = (204, 288)                # кадры «поклона», за которые камера входит в экран
PULL = (0, 60)                   # кадры «навсегда», за которые она из него выходит
STEPS_GAIN = 12.0                # шаги и прыжок Зелёнчика в записи игры очень тихие


# ------------------------------------------------------------------ ДУБЛЬ
class Reel:
    """Запись Godot (AVI: кадр JPEG, за ним его звук) с доступом к любому кадру."""

    def __init__(self, path):
        self.file = open(path, "rb")
        movi = self.file.read(65536).find(b"movi")
        self.file.seek(movi - 4)
        self.file.seek(movi + struct.unpack("<I", self.file.read(4))[0])         # за кадрами — их указатель
        tag, size = struct.unpack("<4sI", self.file.read(8))
        if tag != b"idx1":
            raise SystemExit(f"{path}: запись не закончена, нет указателя кадров")
        index = np.frombuffer(self.file.read(size), dtype=[("tag", "S4"), ("flags", "<u4"), ("at", "<u4"), ("size", "<u4")])
        self.pictures, self.sounds = (
            [(movi + 8 + int(one["at"]), int(one["size"])) for one in index[index["tag"] == tag]] for tag in (b"00db", b"01wb"))

    def block(self, place):
        self.file.seek(place[0])
        return self.file.read(place[1])


class Take:
    """Дубль: планы одной декорации, снятые одним куском или с досъёмкой."""

    def __init__(self, take, view):
        shot = D3.reels(take, view)
        paths = {path for path, _mark in shot.values()}
        files = {path: Reel(path) for path in paths}
        self.marks = {name: mark for name, (_path, mark) in shot.items()}
        self.reels = {name: files[path] for name, (path, _mark) in shot.items()}

    def jpeg(self, shot, frame):
        reel = self.reels[shot]
        return reel.block(reel.pictures[self.marks[shot]["start"] + frame])

    def picture(self, shot, frame):
        return Image.open(io.BytesIO(self.jpeg(shot, frame))).convert("RGB")

    def sound(self, shot, a, b):
        """Звук кадров a…b плана: (b − a) · STEP отсчётов стерео."""
        reel, start = self.reels[shot], self.marks[shot]["start"]
        blocks = [np.frombuffer(reel.block(place), np.int16) for place in reel.sounds[start + a:start + b]]
        return np.concatenate(blocks).reshape(-1, 2).astype(np.float32) / 32768.0


def encode(picture):
    """Кадр → JPEG того же вида, что пишет игра (4:2:0, полный диапазон)."""
    out = io.BytesIO()
    picture.save(out, "JPEG", quality=96, subsampling=2)
    return out.getvalue()


# ------------------------------------------------------------------ ЭКРАН АДЕКВИТА
def monitor_box(view, lens, side):
    """Где экран в кадре: x0, y0, x1, y1 (px, дробные). lens — кадр режиссёра (столбец, ряд, зум)."""
    width, height = SIZE[view]
    scale = lens[2] * (height / 720.0 if view == "wide" else 1.0)      # px кадра на px мира
    x0, y0, x1, y1 = MONITORS[side]
    left = width / 2 + (FEET[0] - lens[0] * 16) * scale
    top = height / 2 + (FEET[1] - lens[1] * 16) * scale
    return left + x0 * scale, top + y0 * scale, left + x1 * scale, top + y1 * scale


def screen_picture(view, wide, tall=None):
    """Что показывает экран: широкий кадр; для вертикали в его середину врезан вертикальный — он чётче."""
    if view == "wide" or tall is None:
        return wide
    height = tall.height
    picture = wide.resize((round(wide.width * height / wide.height), height), Image.BICUBIC)
    picture.paste(tall, ((picture.width - tall.width) // 2, 0))
    return picture


def window_at(size, box, share):
    """Окно камеры по дороге от полного кадра (share = 0) до экрана box (share = 1): прямой наезд в одну точку.
    Окно держит пропорции кадра: вертикальное входит в экран по высоте."""
    width, height = size
    goal_height = box[3] - box[1]
    goal_width = goal_height * width / height
    zoom = (goal_width / width) ** share
    now_width = width * zoom
    part = (now_width - goal_width) / (width - goal_width)
    cx = (box[0] + box[2]) / 2 * (1 - part) + width / 2 * part
    cy = (box[1] + box[3]) / 2 * (1 - part) + height / 2 * part
    half_w, half_h = now_width / 2, height * zoom / 2
    return cx - half_w, cy - half_h, cx + half_w, cy + half_h


def look(hall, window, boxes, picture, mix):
    """Кадр зала через окно window; в экраны boxes вложен настоящий кадр Мурлуги (mix — его непрозрачность)."""
    width, height = hall.size
    zoom = width / (window[2] - window[0])
    frame = hall.resize((width, height), Image.NEAREST, box=window) if zoom > 1.0001 else hall.copy()
    if mix <= 0:
        return frame
    for box in boxes:
        x0, y0, x1, y1 = ((v - window[k % 2]) * zoom for k, v in enumerate(box))
        ix0, iy0 = max(0, round(x0)), max(0, round(y0))
        ix1, iy1 = min(width, round(x1)), min(height, round(y1))
        if ix1 <= ix0 or iy1 <= iy0:
            continue
        sx, sy = picture.width / (x1 - x0), picture.height / (y1 - y0)
        source = (max(0.0, (ix0 - x0) * sx), max(0.0, (iy0 - y0) * sy),
                  min(picture.width, (ix1 - x0) * sx), min(picture.height, (iy1 - y0) * sy))
        same = abs(source[2] - source[0] - (ix1 - ix0)) < 0.01 and abs(source[3] - source[1] - (iy1 - iy0)) < 0.01
        inside = picture.resize((ix1 - ix0, iy1 - iy0), Image.NEAREST if same else Image.LANCZOS, box=source)
        if mix < 1:
            inside = Image.blend(frame.crop((ix0, iy0, ix1, iy1)), inside, mix)
        frame.paste(inside, (ix0, iy0))
    return frame


def smoother(x):
    x = min(1.0, max(0.0, x))
    return x * x * x * (x * (x * 6 - 15) + 10)


def redraw(view, shot, frame, takes):
    """Кадр перехода заново или None, если кадр остаётся как снят."""
    lens = {one["name"]: one["lens"][0][1:4] for one in SHOTS[view]["hall"]}
    if shot == "поклон" and PUSH[0] <= frame < PUSH[1]:
        # Экраны показывают холм с кадра 0 в секунду FEED_AT; к склейке камера — ровно на экране.
        there = frame - round(D3.FEED_AT * FPS)
        picture = screen_picture(view, takes["murluga", "wide"].picture("холм", there),
                                 takes["murluga", "tall"].picture("холм", there) if view == "tall" else None)
        share = smoother((frame - PUSH[0]) / (PUSH[1] - 1 - PUSH[0]))
        mix = smoother((frame - PUSH[0]) / 24)
        box = monitor_box(view, lens["поклон"], "right")
        boxes = (monitor_box(view, lens["поклон"], "left"), box)
        return look(takes["hall", view].picture("поклон", frame), window_at(SIZE[view], box, share), boxes, picture, mix)
    if shot == "навсегда" and PULL[0] <= frame < PULL[1]:
        # Розовый уже ускакал: на экранах — последний, пустой кадр холма. Вертикаль не выезжает из экрана
        # (её кадр холма шире экрана), там обычная склейка.
        last = takes["murluga", "wide"].marks["розовый"]["frames"] - 1
        picture = screen_picture(view, takes["murluga", "wide"].picture("розовый", last))
        box = monitor_box(view, lens["навсегда"], "right")
        boxes = (monitor_box(view, lens["навсегда"], "left"), box)
        share = 1 - smoother((frame + 1) / 52) if view == "wide" else 0.0
        mix = 1 - smoother((frame - 46) / 13)
        if view == "tall":
            picture = picture.resize(D3.SCREEN, Image.BOX)
        return look(takes["hall", view].picture("навсегда", frame), window_at(SIZE[view], box, share), boxes, picture, mix)
    return None


# ------------------------------------------------------------------ ФИЛЬМ
SHOTS = {}


def plan(view, takes):
    """Планы фильма по порядку: [{"take", "shot", "a", "b", "start"}] — кадры плана a…b и место в фильме."""
    rows, start = [], 0
    for take, shot, _since in D3.STORY:
        a, b = TRIM.get(shot, (0, None))
        b = b or takes[take, view].marks[shot]["frames"]
        rows.append({"take": take, "shot": shot, "a": a, "b": b, "start": start})
        start += b - a
    return rows, start


def tables(view, rows):
    """Кадры фильма, на которых звучат реплики и звуки."""
    said, noises = [], []
    for row in rows:
        one = next(shot for shot in SHOTS[view][row["take"]] if shot["name"] == row["shot"])
        length = row["b"] - row["a"]
        for t, key, *_who in one["say"]:
            said.append((key, row["start"] + D3.frames_of(t) - row["a"]))
        for t, name in one["fx"]:
            at = D3.frames_of(t) - row["a"]
            if -FPS < at < length:
                noises.append((name, row["start"] + at))
    return said, noises


def sound_track(view, rows, takes):
    """Звук игры: шаги и прыжок Зелёнчика; в экране Адеквита они слышны сначала тихо."""
    parts = []
    for row in rows:
        part = takes[row["take"], view].sound(row["shot"], row["a"], row["b"]) * STEPS_GAIN
        if row["shot"] == "поклон":
            shift = round(D3.FEED_AT * FPS)
            far = takes["murluga", view].sound("холм", PUSH[0] - shift, PUSH[1] - shift) * STEPS_GAIN
            loud = np.linspace(0.0, 1.0, len(far))[:, None] ** 1.5
            part[(PUSH[0] - row["a"]) * STEP:(PUSH[1] - row["a"]) * STEP] += far * loud
        parts.append(part)
    return np.concatenate(parts)


def open_takes(view):
    names = {(take, view) for take, *_rest in D3.STORY} | {("murluga", "wide")}
    if view == "tall":
        names.add(("murluga", "tall"))
    for view_name in {name[1] for name in names} | {view}:
        SHOTS.setdefault(view_name, {take: make(view_name) for take, make in D3.TAKES.items()})
    return {name: Take(*name) for name in names}


def frame_bytes(view, row, frame, takes):
    drawn = redraw(view, row["shot"], frame, takes)
    return encode(drawn) if drawn is not None else takes[row["take"], view].jpeg(row["shot"], frame)


def assemble(view):
    takes = open_takes(view)
    rows, total = plan(view, takes)
    chapters = []
    for key, first in CHAPTERS:
        chapters.append([key, next(row["start"] for row in rows if row["shot"] == first)])
    for (key, start), (_next, stop) in zip(chapters, chapters[1:] + [["", total]]):
        if (stop - start) % BEAT:
            raise SystemExit(f"глава {key}: {(stop - start) / BEAT:.3f} доли — подрежьте план")
    said, noises = tables(view, rows)

    track = sound_track(view, rows, takes)
    if len(track) != total * STEP:
        raise SystemExit(f"звук: {len(track)} отсчётов, нужно {total * STEP}")
    sound = RAW / f"film_{view}.wav"
    with wave.open(str(sound), "wb") as out:
        out.setnchannels(2)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes((np.clip(track, -1, 1) * 32767).astype(np.int16).tobytes())

    film = RAW / f"film_{view}.mov"           # не AVI: при копировании MJPEG ffmpeg пишет в него 600 «кадров» в секунду
    writer = subprocess.Popen(
        [str(ENV.FFMPEG), "-y", "-v", "error", "-f", "mjpeg", "-framerate", str(FPS), "-i", "-", "-i", str(sound),
         "-map", "0:v", "-map", "1:a", "-c", "copy", "-video_track_timescale", str(FPS), str(film)], stdin=subprocess.PIPE)
    for row in rows:
        for frame in range(row["a"], row["b"]):
            writer.stdin.write(frame_bytes(view, row, frame, takes))
        print(f"[фильм] {view}: {row['shot']} — {row['start']}…{row['start'] + row['b'] - row['a']}", flush=True)
    writer.stdin.close()
    if writer.wait():
        raise SystemExit("ffmpeg не собрал фильм")
    sound.unlink()
    book = {"view": view, "fps": FPS, "frames": total, "chapters": chapters, "cuts": rows, "vo": said, "fx": noises}
    (RAW / f"film_{view}.json").write_text(json.dumps(book, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"готово: {film} — {total} кадров, {total / FPS:.2f} с")


def stills(view, folder, frames):
    """Кадры фильма прямо из дублей (без сборки)."""
    takes = open_takes(view)
    rows, _total = plan(view, takes)
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    for number in frames:
        row = next(row for row in rows if row["start"] <= number < row["start"] + row["b"] - row["a"])
        frame = number - row["start"] + row["a"]
        Image.open(io.BytesIO(frame_bytes(view, row, frame, takes))).save(folder / f"{view}_{number:05d}.png")
        print(number, row["shot"], frame)


if __name__ == "__main__":
    if "--stills" in sys.argv:
        place = sys.argv.index("--stills")
        stills(sys.argv[1], sys.argv[place + 1], [int(v) for v in sys.argv[place + 2:]])
    else:
        assemble(sys.argv[1])
