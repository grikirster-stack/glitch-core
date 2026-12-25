"""Перемонтаж «24 часа на Космосклоне» по методике vizavi_motion (docs/video_kosmosklon_motion.md).

    python tools/video/kosmo_motion.py plan  [youtube|shorts]       # таймлайн, без рендера
    python tools/video/kosmo_motion.py audio [youtube|shorts]       # музыка, голоса, звуки → wav
    python tools/video/kosmo_motion.py video youtube --part 1/3     # кусок видео (параллельно)
    python tools/video/kosmo_motion.py video youtube --from 30 --to 40 --out probe.mp4   # проба
    python tools/video/kosmo_motion.py join  [youtube|shorts]       # склейка кусков + звук → mp4

Исходник — запись kosmo_director.py (videos/kosmosklon/raw/k1.avi, 1280×720, 30 к/с), голоса
MiniMax (voice/*.mp3), заставка канала (videos/brand/kirborgg_intro.mp4).
Выход: motion/kosmosklon_motion.mp4 — 1920×1080, 60 к/с, H.264 yuv420p, AAC;
motion/kosmosklon_shorts_v.mp4 — вертикальный монтаж 1080×1920, 60 к/с.

Камера виртуальная: окно по записи с плавным ходом (два полюса сглаживания), лёгким дрейфом,
подъездами к говорящему (трекер kosmo_track.py) и «хлыстом» по диагонали склона на смене
главы со смазом движения. Источник 30 к/с, выход 60 к/с: камера движется каждый кадр, рапид
0,5× идёт кадр в кадр без дублей.
"""
import json
import math
from pathlib import Path
import subprocess
import sys
import time

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from scipy.ndimage import gaussian_filter1d

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_score as SC  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
FF = ROOT / ".tools" / "ffmpeg" / "ffmpeg.exe"
FP = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
VID = ROOT / "videos" / "kosmosklon"
RAW = VID / "raw" / "k1.avi"
OUT = VID / "motion"
BRAND = ROOT / "videos" / "brand"
FPS = 60
SFPS = 30
SW, SH = 1280, 720
SNAP_FR = 30           # доля музыки (0,5 с) в кадрах выхода: главы режутся по долям
FONT_BLACK = "C:/Windows/Fonts/seguibl.ttf"
FONT_BAHN = "C:/Windows/Fonts/bahnschrift.ttf"
INK = (27, 35, 48)
YEL = (255, 226, 122)
SNOWC = (246, 250, 255)
LILAC = (196, 176, 255)
RED = (232, 72, 58)
ORANGE = (255, 150, 70)
GREEN = (120, 210, 110)
SLOPE = np.array([-0.86, 0.5])   # «вниз по склону» в кадре: влево и вниз

_MARKS = VID / "raw" / "k1_marks.json"      # записи «Космосклона» может не быть: движок берут и другие ролики
MARKS = json.loads(_MARKS.read_text(encoding="utf-8")) if _MARKS.exists() else {"marks": [], "vo": []}
VO = {k: int(f) for k, f in MARKS["vo"]}
SPEAKER = {"yt_hook": "kir", "a01": "tim", "a02": "kir", "a03": "tim", "a04": "kir", "a05": "tim", "b01": "tim", "b02": "kir",
           "b03": "tim", "b04": "kir", "c01": "tim", "c02": "kir", "c03": "tim", "c04": "kir", "c05": "tim",
           "d01": "tim", "d02": "kir", "d03": "tim", "d04": "kir", "d05": "tim", "e01": "kir", "e02": "tim",
           "e03": "kir", "f01": "kir", "f02": "tim", "f03": "kir", "f04": "tim", "f05": "kir", "f06": "tim",
           "g01": "tim", "g02": "kir", "g03": "tim", "h01": "kir", "h02": "tim"}
# Слова внутри реплик (секунды от начала файла голоса; по огибающей, см. разбор).
WORD = {"f02": {"three": 3.36, "two": 4.02, "one": 4.72, "go": 5.88},
        "f03": {"les": 0.21, "tunnel": 1.09, "lava": 2.8},
        "b02": {"brakes": 2.91}, "g02": {"ogo": 1.47, "march": 2.54}, "e03": {"sily": 1.75},
        "d04": {"lechu": 1.29}, "a04": {"lyzhi": 5.11}, "h01": {"best": 0.4}, "f05": {"first": 0.2}}

# --- Настройки проекта. Этот файл — и движок, и монтажный лист «Космосклона»; другие ролики
# (dawn_motion.py) подменяют эти имена перед build(): функции берут их в момент вызова.
PROJECT = "kosmosklon_motion"          # имя файлов горизонтального ролика
SHORTS_NAME = "kosmosklon_shorts_v"    # имя файлов вертикальных Shorts
CLOCK_LABEL = "REC"                    # подпись на плашке часов
NAMES = {"tim": ("ТИМ", LILAC), "kir": ("КИР", YEL)}
GAME_VOL = {"party": 2.2, "race": 0.9, "hook": 0.8}
GAME_VOL_DEFAULT = 0.75
HOOK_TEXT = ["ГДЕ ТУТ", "ТОРМОЗА?!"]
HOOK_SHOUT_AT = 1.82
HOOK_SAY = "Ой-ой-ой! Где тут тормоза?!"
OUTRO_Q = "ПОНРАВИЛИСЬ КАНИКУЛЫ?"
OUTRO_SAY = "Понравились наши каникулы? Ставь лайк и подписывайся на канал KirBorgG — завтра прыгнем ещё дальше!"
OUTRO_CATS = ("tim_snow", "kira_snow")
OUTRO_TIMES = (2.75, 3.7, 5.2)         # ЛАЙК, ПОДПИСКА, название канала (с начала концовки)
END_SEGS = []                          # [(вид, секунды)] после последней главы: «dive», «card»…
START_SEGS = []                        # [(вид, секунды)] перед первой главой (после заставки): «recap»…;
                                       # или {"youtube": […], "shorts": […]} — свои для каждого монтажа
END_MUSIC = {}                         # вид → стиль музыки (None — тишина)
SPECIAL = {}                           # вид → функция кадра (renderer, seg, j, size) → Image
NO_WHIP = set()                        # виды сегментов, в которые входим без хлыста
EXTRA_AUDIO = None                     # (tl, fx, sr) → звуки особых сегментов
EXTRA_VOICES = None                    # (tl) → [(время, ключ)] — реплики в особых сегментах
LAST_SETTERS = set()                   # особые сегменты, чей кадр — «последний кадр» для следующих
PROJECT_OVERLAY = None                 # (renderer, img, t, seg, j, cam, rect) — своя плашка ролика (глубиномер…)
FLAKES = "snow"                        # частицы переднего плана: "snow" снежинки вниз, "embers" искры вверх


def voice_file(key):
    return VID / "voice" / f"{key}.mp3"


def fmt_hour(h):
    m = int(round(h * 60)) % 1440
    return f"{m // 60:02d}:{m % 60:02d}"


def ffprobe_dur(path):
    out = subprocess.run([str(FP), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                         capture_output=True, text=True).stdout.strip()
    return float(out)


def vdur(key):
    cache = OUT / "vdur.json"
    d = json.loads(cache.read_text(encoding="utf-8")) if cache.exists() else {}
    if key not in d:
        d[key] = ffprobe_dur(voice_file(key))
        OUT.mkdir(parents=True, exist_ok=True)
        cache.write_text(json.dumps(d), encoding="utf-8")
    return d[key]


def LINES():
    import kosmo_director as KD
    return KD.LINES


# ------------------------------------------------------------------ ТРЕКЕР

def load_track():
    """Сглаженный центр котиков по кадрам записи: x, y (NaN — не нашли)."""
    d = json.loads((OUT / "track_k1.json").read_text(encoding="utf-8"))
    step = int(d["step"])
    n = int(MARKS["marks"][-1][1]) + 400
    ks = sorted(int(k) for k in d["frames"])
    xs = np.full(len(ks), np.nan)
    ys = np.full(len(ks), np.nan)
    prev = None
    for i, k in enumerate(ks):
        cats = [c for c in d["frames"][str(k)]["cats"] if 140 < c[1] < 690 and 30 < c[0] < SW - 30]
        if not cats:
            continue
        cx = np.array([c[0] for c in cats])
        cy = np.array([c[1] for c in cats])
        if cx.max() - cx.min() > 460 and prev is not None:
            near = np.abs(cx - prev[0]) < 260
            if near.any():
                cx, cy = cx[near], cy[near]
        xs[i], ys[i] = cx.mean(), cy.mean()
        prev = (xs[i], ys[i])

    def clean(v):
        out = v.copy()
        half = 4
        for i in range(len(v)):
            w = v[max(0, i - half):i + half + 1]
            w = w[~np.isnan(w)]
            out[i] = np.median(w) if len(w) >= 3 else np.nan
        # Короткие дыры (до 4 с) — линейно; длинные остаются NaN (там камера по ключам).
        ok = ~np.isnan(out)
        idx = np.arange(len(out))
        if ok.sum() < 2:
            return out
        filled = np.interp(idx, idx[ok], out[ok])
        gap = np.zeros(len(out), bool)
        i = 0
        while i < len(out):
            if not ok[i]:
                j = i
                while j < len(out) and not ok[j]:
                    j += 1
                if j - i > 4 * SFPS // step or i == 0 or j == len(out):
                    gap[i:j] = True
                i = j
            else:
                i += 1
        filled[gap] = np.nan
        return filled

    xs, ys = clean(xs), clean(ys)
    full_x = np.full(n, np.nan)
    full_y = np.full(n, np.nan)
    kk = np.array(ks)
    for arr_in, arr_out in [(xs, full_x), (ys, full_y)]:
        ok = ~np.isnan(arr_in)
        v = np.interp(np.arange(n), kk[ok], arr_in[ok])
        valid = np.interp(np.arange(n), kk, ok.astype(float)) > 0.5
        sm = gaussian_filter1d(v, sigma=12)
        sm[~valid] = np.nan
        arr_out[:] = sm
    return full_x, full_y


TRACK = None


def tracked(s):
    global TRACK
    if TRACK is None:
        TRACK = load_track()
    i = int(min(max(s, 0), len(TRACK[0]) - 1))
    x, y = TRACK[0][i], TRACK[1][i]
    if np.isnan(x):
        return None
    return float(x), float(y)


# ------------------------------------------------------------------ МОНТАЖНЫЙ ЛИСТ

def K(f, z, x=None, y=None, track=None):
    """Ключ камеры: кадр записи, зум, точка (x, y) или track=(dx, dy) — от центра котиков."""
    return {"f": f, "z": z, "x": x, "y": y, "track": track}


TALK = (0, -70)     # говорящие + облачко над ними
RIDE = (-70, -30)   # на спуске — запас по ходу (влево-вниз)

CHAPTERS = [
    {"key": "start", "hour": 8, "title": "ПРИЕХАЛИ!", "sub": "прокат", "music": "morning", "clips": [
        {"a": 596, "b": 1530, "cam": [K(596, 1.0, 640, 360), K(700, 1.02, 660, 360), K(770, 1.32, 845, 356),
                                      K(850, 1.32, 845, 356), K(885, 1.6, 691, 352), K(990, 1.6, 691, 352),
                                      K(1035, 1.42, 900, 356), K(1140, 1.42, 900, 356), K(1185, 1.55, track=TALK),
                                      K(1300, 1.62, track=TALK), K(1330, 1.85, track=TALK), K(1380, 1.5, track=TALK),
                                      K(1530, 1.4, track=TALK)]}]},
    {"key": "descent", "hour": 9, "title": "ПЕРВЫЙ СПУСК", "sub": "лыжи и сноуборд", "music": "descent", "clips": [
        {"a": 1540, "b": 2350, "cam": [K(1540, 1.45, track=TALK), K(1690, 1.45, track=TALK), K(1730, 1.22, track=RIDE),
                                       K(1990, 1.25, track=RIDE), K(2040, 1.75, track=TALK), K(2135, 1.75, track=TALK),
                                       K(2160, 1.5, track=TALK), K(2240, 1.6, track=TALK), K(2350, 1.5, track=TALK)],
         "shake": [(2070, 2135, 7.0)]}]},
    {"key": "gondola", "hour": 10, "title": "КАНАТКА", "sub": "вдвоём в гондоле", "music": "gondola", "clips": [
        {"a": 2376, "b": 2500, "cam": [K(2376, 1.4, track=TALK), K(2500, 1.4, track=TALK)]},
        {"a": 2500, "b": 2650, "speed": [(2500, 2650, 2.2)], "fast": True,
         "cam": [K(2500, 1.3, 640, 380), K(2650, 1.25, 680, 330)]},
        {"a": 2650, "b": 3290, "cam": [K(2650, 1.25, 690, 330), K(2700, 1.0, 640, 360), K(2820, 1.0, 640, 360),
                                       K(2860, 1.12, 560, 430), K(3010, 1.12, 560, 430), K(3060, 1.55, 690, 300),
                                       K(3290, 1.5, 690, 300)]}]},
    {"key": "jumps", "hour": 11, "title": "ЧЕТЫРЕ ТРАМПЛИНА", "sub": "кто дальше", "music": "jumps", "clips": [
        {"a": 3484, "b": 4232, "speed": [(3772, 3802, 0.5), (3996, 4030, 0.5)],
         "cam": [K(3484, 1.42, track=TALK), K(3680, 1.45, track=TALK), K(3740, 1.2, track=(0, -20)),
                 K(3766, 1.3, track=(10, -30)), K(3782, 1.75, track=(20, -50)), K(3802, 1.75, track=(20, -50)),
                 K(3830, 1.25, track=(0, -20)), K(3910, 1.2, track=(0, -20)), K(3950, 1.45, track=TALK),
                 K(3988, 1.3, track=(0, -10)), K(4004, 1.8, track=(0, 0)), K(4030, 1.8, track=(0, 0)),
                 K(4060, 1.25, track=(0, -20)), K(4110, 1.25, track=(0, -20)), K(4150, 1.5, track=TALK),
                 K(4232, 1.5, track=TALK)]}]},
    {"key": "lunch", "hour": 13, "title": "ОБЕД", "sub": "у светящейся маски", "music": "lunch", "clips": [
        {"a": 4288, "b": 4700, "cam": [K(4288, 1.0, 640, 360), K(4340, 1.08, 560, 420), K(4440, 1.5, 475, 500),
                                       K(4560, 1.62, 475, 505), K(4700, 1.5, 475, 500)]}]},
    {"key": "race", "hour": 15, "title": "ГОНКА", "sub": "до лавовых пещер", "music": "race", "clips": [
        {"a": 4760, "b": 6070, "speed": [(5150, 5470, 1.5)],
         "cam": [K(4760, 1.4, track=TALK), K(5050, 1.45, track=TALK), K(5090, 1.2, track=RIDE),
                 K(5520, 1.22, track=RIDE), K(5560, 1.3, track=(0, -40)), K(5840, 1.3, track=(0, -40)),
                 K(5880, 1.6, track=TALK), K(6070, 1.5, track=TALK)],
         "shake": [(5090, 5150, 3.0)]}]},
    {"key": "party", "hour": 19, "title": "ВЕЧЕРИНКА", "sub": "воздушная сцена", "music": "party", "clips": [
        {"a": 6124, "b": 6800, "cam": [K(6124, 1.6, 330, 540), K(6300, 1.6, 330, 540), K(6345, 1.0, 640, 400),
                                       K(6590, 1.04, 640, 400), K(6640, 1.12, 640, 300), K(6800, 1.08, 640, 320)]}]},
    {"key": "night", "hour": 21, "title": "ОТБОЙ", "sub": "лучший день", "music": "night", "clips": [
        {"a": 6828, "b": 7240, "cam": [K(6828, 1.0, 640, 380), K(6900, 1.15, 560, 470), K(7240, 1.45, 520, 480)]}]},
]

HOOK = {"a": 1994, "b": 2114, "cam": [K(1994, 1.95, track=(0, -55)), K(2060, 2.15, track=(0, -50)),
                                      K(2114, 2.35, track=(0, -45))],
        "shake": [(2030, 2114, 8.0)]}
OUTRO_LEN = 10.0

# Shorts: лучшее, вертикально (окно 4:5 ведёт котиков, снизу — субтитры).
SHORTS = [
    {"key": "start", "hour": 8, "title": "ПРИЕХАЛИ!", "music": "morning", "clips": [
        {"a": 1150, "b": 1520, "cam": [K(1150, 1.15, track=TALK), K(1520, 1.15, track=TALK)]}]},
    {"key": "descent", "hour": 9, "title": "ПЕРВЫЙ СПУСК", "music": "descent", "clips": [
        {"a": 1540, "b": 2000, "speed": [(1700, 1990, 1.7)],
         "cam": [K(1540, 1.15, track=TALK), K(1700, 1.0, track=RIDE), K(2000, 1.05, track=RIDE)]},
        {"a": 2140, "b": 2350, "cam": [K(2140, 1.2, track=TALK), K(2350, 1.2, track=TALK)]}]},
    {"key": "gondola", "hour": 10, "title": "КАНАТКА", "music": "gondola", "clips": [
        {"a": 2660, "b": 2800, "cam": [K(2660, 1.1, 690, 330), K(2800, 1.0, 660, 360)]}]},
    {"key": "jumps", "hour": 11, "title": "ТРАМПЛИНЫ", "music": "jumps", "clips": [
        {"a": 3925, "b": 4222, "speed": [(3996, 4030, 0.5)],
         "cam": [K(3925, 1.2, track=TALK), K(3988, 1.1, track=(0, -10)), K(4004, 1.6, track=(0, 0)),
                 K(4030, 1.6, track=(0, 0)), K(4060, 1.05, track=(0, -20)), K(4110, 1.05, track=(0, -20)),
                 K(4222, 1.2, track=TALK)]}]},
    {"key": "lunch", "hour": 13, "title": "ОБЕД", "music": "lunch", "clips": [
        {"a": 4566, "b": 4690, "cam": [K(4566, 1.25, 475, 500), K(4690, 1.3, 475, 500)]}]},
    {"key": "race", "hour": 15, "title": "ГОНКА", "music": "race", "clips": [
        {"a": 4850, "b": 5690, "speed": [(5070, 5520, 1.7)],
         "cam": [K(4850, 1.15, track=TALK), K(5060, 1.15, track=TALK), K(5090, 1.0, track=RIDE),
                 K(5520, 1.0, track=RIDE), K(5560, 1.05, track=(0, -40)), K(5690, 1.05, track=(0, -40))]},
        {"a": 5860, "b": 6060, "cam": [K(5860, 1.2, track=TALK), K(6060, 1.2, track=TALK)]}]},
    {"key": "party", "hour": 19, "title": "ВЕЧЕРИНКА", "music": "party", "clips": [
        {"a": 6280, "b": 6700, "cam": [K(6280, 1.25, 330, 540), K(6340, 1.0, 560, 420), K(6590, 1.0, 600, 400),
                                       K(6640, 1.0, 600, 320), K(6700, 1.0, 600, 320)]}]},
    {"key": "night", "hour": 21, "title": "ОТБОЙ", "music": "night", "clips": [
        {"a": 6838, "b": 7215, "cam": [K(6838, 1.0, 520, 480), K(7215, 1.25, 520, 480)]}]},
]


# ------------------------------------------------------------------ ТАЙМЛАЙН

def speed_at(clip, s):
    """Скорость в точке записи: 1, а в зонах speed — своя; края зон сглажены (8 кадров)."""
    v = 1.0
    for f0, f1, sp in clip.get("speed", []):
        if f0 - 8 <= s <= f1 + 8:
            k = min(1.0, max(0.0, min(s - (f0 - 8), (f1 + 8) - s) / 8.0))
            k = k * k * (3 - 2 * k)
            v = 1.0 + (sp - 1.0) * k
    return v


def map_clip(clip):
    """Кадры выхода → кадр записи (float)."""
    s = float(clip["a"])
    out = []
    while s < clip["b"] - 1e-6:
        out.append(s)
        s += speed_at(clip, s) * SFPS / FPS
    return np.array(out)


def smoothstep(x):
    x = min(1.0, max(0.0, x))
    return x * x * (3 - 2 * x)


def cam_target(clip, s):
    keys = clip["cam"]
    if s <= keys[0]["f"]:
        k0 = k1 = keys[0]
        w = 0.0
    elif s >= keys[-1]["f"]:
        k0 = k1 = keys[-1]
        w = 0.0
    else:
        for i in range(len(keys) - 1):
            if keys[i]["f"] <= s <= keys[i + 1]["f"]:
                k0, k1 = keys[i], keys[i + 1]
                w = smoothstep((s - k0["f"]) / max(1e-6, k1["f"] - k0["f"]))
                break

    def pos(k):
        if k["track"] is not None:
            p = tracked(s)
            if p is None:
                p = (640.0, 420.0)
            return p[0] + k["track"][0], p[1] + k["track"][1]
        return float(k["x"]), float(k["y"])

    p0, p1 = pos(k0), pos(k1)
    z = math.exp(math.log(k0["z"]) * (1 - w) + math.log(k1["z"]) * w)
    return p0[0] * (1 - w) + p1[0] * w, p0[1] * (1 - w) + p1[1] * w, z


def clamp_cam(cx, cy, z, vw_ratio=16 / 9):
    vh = SH / z
    vw = vh * vw_ratio
    if vw > SW:
        vw = SW
        vh = vw / vw_ratio
    cx = min(max(cx, vw / 2), SW - vw / 2)
    cy = min(max(cy, vh / 2), SH - vh / 2)
    return cx, cy


class Seg:
    def __init__(self, kind, n, **kw):
        self.kind = kind
        self.n = n
        self.t0 = 0.0
        self.i0 = 0
        self.__dict__.update(kw)


def camera_arrays(clip, src, seed, aspect):
    n = len(src)
    tx = np.zeros(n)
    ty = np.zeros(n)
    tz = np.zeros(n)
    for j, s in enumerate(src):
        tx[j], ty[j], tz[j] = cam_target(clip, s)
    # Два полюса сглаживания (τ = 0,22 с): плавный разгон и торможение без рывков трекера.
    a = 1 - math.exp(-1 / (FPS * 0.16))
    for arr in (tx, ty, tz):
        for _ in range(2):
            v = arr[0]
            for j in range(n):
                v += (arr[j] - v) * a
                arr[j] = v
    rng = np.random.default_rng(seed)
    ph = rng.uniform(0, 2 * np.pi, 3)
    t = np.arange(n) / FPS
    tx += 7 * np.sin(2 * np.pi * t / 7.3 + ph[0])
    ty += 4 * np.sin(2 * np.pi * t / 5.1 + ph[1])
    tz *= 1 + 0.012 * np.sin(2 * np.pi * t / 9.0 + ph[2])
    # Толчки камеры (паника, старт гонки): шум ~10 Гц в пикселях записи.
    for f0, f1, amp in clip.get("shake", []):
        m = (src >= f0) & (src <= f1)
        if m.any():
            nz = gaussian_filter1d(rng.normal(0, 1, (n, 2)), 2.5, axis=0)
            nz /= nz.std() + 1e-6
            env = np.clip(np.minimum(src - f0, f1 - src) / 10.0, 0, 1) * m
            tx += nz[:, 0] * amp * env / tz
            ty += nz[:, 1] * amp * env / tz
    for j in range(n):
        tx[j], ty[j] = clamp_cam(tx[j], ty[j], tz[j], aspect)
    return tx, ty, tz


def build(mode="youtube"):
    """Сегменты выхода: крючок, заставка, главы, концовка (Shorts — без заставки)."""
    aspect = 16 / 9 if mode == "youtube" else 4 / 5
    chapters = CHAPTERS if mode == "youtube" else SHORTS
    segs = []
    hsrc = map_clip(HOOK)
    hx, hy, hz = camera_arrays(HOOK, hsrc, 5, aspect)
    segs.append(Seg("raw", len(hsrc), src=hsrc, cx=hx, cy=hy, z=hz, clip=HOOK, chapter=-1, part="hook"))
    if mode == "youtube":
        intro_n = int(round(ffprobe_dur(BRAND / "kirborgg_intro.mp4") * FPS))
        segs.append(Seg("intro", intro_n, chapter=-1, part="intro"))
    starts = START_SEGS.get(mode, []) if isinstance(START_SEGS, dict) else START_SEGS
    for kind, sec in starts:
        segs.append(Seg(kind, int(round(sec * FPS)), chapter=-1, part=kind))
    main_from = len(segs)
    chapters = [dict(ch, clips=[dict(c) for c in ch["clips"]]) for ch in chapters]
    for ci, ch in enumerate(chapters):
        srcs = [map_clip(c) for c in ch["clips"]]
        total = sum(len(s) for s in srcs)
        # Глава — целое число долей (0,5 с): склейка падает на сильную долю новой музыки.
        # Лучше подрезать хвост, если там нет реплики; иначе продлить, а следующую главу
        # начать позже (без повтора кадров).
        last = ch["clips"][-1]
        ends = [VO[k] + vdur(k) * SFPS for k in VO if last["a"] <= VO[k] < last["b"]]
        tail_free = (last["b"] - max(ends)) * FPS / SFPS if ends else 1e9
        want = (total // SNAP_FR) * SNAP_FR
        if want == 0 or total - want > tail_free - 6:
            want += SNAP_FR
        diff = want - total
        s_last = srcs[-1]
        if diff < 0:
            srcs[-1] = s_last[:len(s_last) + diff]
        elif diff > 0:
            ext = s_last[-1] + np.arange(1, diff + 1) * SFPS / FPS
            srcs[-1] = np.concatenate([s_last, ext])
        end_src = srcs[-1][-1] + SFPS / FPS
        if ci + 1 < len(chapters):
            nxt = chapters[ci + 1]["clips"][0]
            if nxt["a"] < end_src:
                nxt["a"] = int(math.ceil(end_src))
        for k, (clip, src) in enumerate(zip(ch["clips"], srcs)):
            cx, cy, z = camera_arrays(clip, src, 100 + ci * 10 + k, aspect)
            segs.append(Seg("raw", len(src), src=src, cx=cx, cy=cy, z=z, clip=clip, chapter=ci, part=ch["key"],
                            first=(k == 0)))
    for kind, sec in END_SEGS:
        segs.append(Seg(kind, int(round(sec * FPS)), chapter=-1, part=kind))
    if mode == "youtube":
        segs.append(Seg("outro", int(OUTRO_LEN * FPS), chapter=-1, part="outro"))
    else:
        segs.append(Seg("outro", int(6.0 * FPS), chapter=-1, part="outro"))
    i = 0
    for sg in segs:
        sg.i0 = i
        sg.t0 = i / FPS
        i += sg.n
    tl = {"mode": mode, "segs": segs, "total_n": i, "chapters": chapters, "main_from": main_from}
    _whips(tl)
    _events(tl)
    return tl


def _whips(tl):
    """Хлыст на стыках глав (и крючок → заставка, заставка → глава 1): смещение и смаз."""
    segs = tl["segs"]
    for sg in segs:
        sg.whip = np.zeros(sg.n)
    cuts = []
    for k in range(1, len(segs)):
        a, b = segs[k - 1], segs[k]
        if (a.chapter != b.chapter or a.part != b.part) and b.kind not in NO_WHIP:
            cuts.append(k)
    tl["cuts"] = [segs[k].i0 for k in cuts]
    w = 16
    for k in cuts:
        a, b = segs[k - 1], segs[k]
        u = np.linspace(0, 1, min(w, a.n))
        a.whip[-len(u):] = u ** 3
        u2 = np.linspace(1, 0, min(w, b.n))
        b.whip[:len(u2)] = -(u2 ** 3)


def out_time(tl, src_frame, part=None):
    """Время выхода (с), когда показывается кадр записи src_frame (первое попадание)."""
    for sg in tl["segs"]:
        if sg.kind != "raw" or (part and sg.part != part):
            continue
        if part is None and sg.part == "hook":
            continue
        if sg.src[0] - 0.5 <= src_frame <= sg.src[-1]:
            j = int(np.searchsorted(sg.src, src_frame))
            return (sg.i0 + min(j, sg.n - 1)) / FPS
    return None


def kosmo_events(tl, at, add, sfx, chs):
    """Надписи «Космосклона» по словам реплик."""
    if tl["mode"] == "youtube":
        add(at("a01", off=0.6), 4.2, "tags", pts=[("ТИМ · сноуборд", 999, 382, LILAC), ("КИР · первый раз!", 691, 382, YEL)])
    add(at("a04", "lyzhi", -0.05), 1.4, "shout", lines=["БЕРУ ЛЫЖИ!"], y=0.2, small=True)
    add(at("b02", "brakes", -0.05), 1.5, "shout", lines=["ГДЕ ТОРМОЗА?!"], y=0.2)
    add(at("b03", off=0.05), 1.8, "arrow", text="ЖМИ ВНИЗ!")
    add(at("b04", off=1.3), 1.6, "shout", lines=["Я САМ!"], y=0.2, small=True)
    add(at("c05", off=0.1), 2.6, "key", letter="E", text="у опоры")
    add(at("d04", "lechu", -0.05), 1.8, "stretch", text="ЛЕЧУ-У-У!")
    add(at("e03", "sily", -0.1), 2.0, "bar", text="СИЛЫ")
    for word, txt, big in [("three", "3", True), ("two", "2", True), ("one", "1", True), ("go", "ПОЕХАЛИ!", False)]:
        t = at("f02", word, -0.03)
        add(t, 0.62 if big else 1.2, "count", text=txt)
        if t is not None:
            sfx.append((t, "count", {"m": 72 if big else 84}))
    for i, (word, txt, col) in enumerate([("les", "ЛЕС", GREEN), ("tunnel", "ТОННЕЛЬ", (170, 176, 196)),
                                         ("lava", "ПЕЩЕРА С ЛАВОЙ", ORANGE)]):
        t = at("f03", word, -0.05)
        if t is not None:
            add(t, (at("f03") + 4.6) - t, "callout", text=txt, color=col, row=i)
    add(at("f04", off=0.0), 1.8, "warn", text="НЕ В ЛАВУ!")
    add(at("f05", "first", -0.05), 2.0, "winner", text="Я ПЕРВЫЙ!")
    add(at("g02", "march", -0.1), 2.6, "counter", n=48, text="МЯУ-ПИАНИНО")
    night_t = [t0 for ci, t0 in chs if tl["chapters"][ci]["key"] == "night"]
    if at("h01") is not None:
        st = max(at("h01", "best"), (night_t[0] + 2.25) if night_t else 0)
        add(st, 3.2, "snowtext", text="ЛУЧШИЙ ДЕНЬ КАНИКУЛ!")


PROJECT_EVENTS = kosmo_events


def _events(tl):
    """Голоса, надписи и звуки: всё по времени выхода."""
    segs = tl["segs"]
    mode = tl["mode"]
    ev = []        # (t0, t1, kind, params)
    voices = []    # (t, key)
    sfx = []       # (t, name, params)
    hook = segs[0]
    voices.append((0.12, "yt_hook"))
    ev.append((HOOK_SHOUT_AT, 3.95, "shout", {"lines": HOOK_TEXT, "y": 0.11, "line_delay": 0.7}))
    tl["hook_end"] = hook.n / FPS
    # Голоса в главах — там, где кадр записи их реплики.
    for key, f in VO.items():
        t = out_time(tl, f)
        if t is not None:
            voices.append((t, key))
    if EXTRA_VOICES is not None:
        voices += EXTRA_VOICES(tl)
    voices.sort()
    # Пересечения: следующий не раньше конца предыдущего + 0,15 с.
    fixed = []
    end = -1
    for t, key in voices:
        t = max(t, end + 0.15)
        fixed.append((t, key))
        end = t + vdur(key)
    voices = fixed
    vt = {k: t for t, k in voices}
    tl["voices"] = voices
    # Главы: часы, заголовок, хлыст.
    chs = []
    for sg in segs:
        if sg.kind == "raw" and sg.chapter >= 0 and getattr(sg, "first", False):
            chs.append((sg.chapter, sg.t0))
    tl["chapter_t"] = chs
    for ci, t0 in chs:
        ch = tl["chapters"][ci]
        ev.append((t0 + 0.1, t0 + 2.2, "title", {"hour": ch.get("hour"), "title": ch["title"], "sub": ch.get("sub", "")}))
        sfx.append((t0 - 0.3, "whoosh", {}))
        sfx.append((t0 - 0.45, "roll", {}))
        sfx.append((t0 + 0.12, "pop", {"f0": 820}))
    if mode == "youtube":
        intro = segs[1]
        sfx.append((intro.t0 - 0.3, "whoosh", {}))
        sfx.append((intro.t0 + intro.n / FPS - 0.3, "whoosh", {"up": True}))
    else:
        sfx.append((segs[0].n / FPS - 0.3, "whoosh", {}))

    def at(key, word=None, off=0.0):
        if key not in vt:
            return None
        return vt[key] + (WORD.get(key, {}).get(word, 0.0) if word else 0.0) + off

    def add(t, dur, kind, **p):
        if t is not None:
            ev.append((t, t + dur, kind, p))

    PROJECT_EVENTS(tl, at, add, sfx, chs)
    # Ускорения — значок «▶▶».
    for sg in segs:
        if sg.kind == "raw" and sg.clip.get("fast"):
            ev.append((sg.t0 + 0.1, sg.t0 + sg.n / FPS - 0.1, "fast", {"text": sg.clip.get("fast_label", "×2")}))
    # Рапид — «шшш» и удар на приземлении.
    for sg in segs:
        if sg.kind != "raw" or sg.clip.get("quiet_speed"):
            continue
        for f0, f1, sp in sg.clip.get("speed", []):
            if sp < 1:
                t0 = out_time(tl, f0, sg.part)
                t1 = out_time(tl, f1, sg.part)
                if t0 is not None and t1 is not None:
                    sfx.append((t0 - 0.2, "whoosh", {"up": True, "vol": 0.35}))
                    sfx.append((t1, "hit", {"vol": 0.45}))
                    ev.append((t0, t1, "slowmo", {"sp": sp}))
    for t0, t1, kind, p in ev:
        if kind in ("shout", "stretch", "winner", "warn"):
            sfx.append((t0, "pop", {"f0": 640}))
        if kind == "bar":
            sfx.append((t0 + 0.9, "ding", {}))
        if kind == "counter":
            sfx.append((t0, "roll", {"dur": 1.0}))
    tl["events"] = sorted(ev, key=lambda e: e[0])
    tl["sfx"] = sorted(sfx, key=lambda e: e[0])
    # Субтитры (Shorts): фразы по 2–4 слова, длительность по числу букв.
    caps = []
    lines = dict(LINES())
    lines["yt_hook"] = HOOK_SAY
    for t, key in voices:
        text = lines.get(key)
        if not text:
            continue
        d = vdur(key)
        words = text.replace("—", " — ").split()
        chunks, cur = [], []
        for wd in words:
            cur.append(wd)
            if len(cur) >= 3 or wd[-1] in ".!?…," and len(cur) >= 2:
                chunks.append(" ".join(cur).replace(" — ", " —"))
                cur = []
        if cur:
            chunks.append(" ".join(cur))
        total = sum(len(c) for c in chunks)
        tt = t + 0.12
        span = d - 0.25
        for c in chunks:
            dd = span * len(c) / total
            caps.append((tt, tt + dd, c, SPEAKER.get(key, "tim")))
            tt += dd
    tl["captions"] = caps


# ------------------------------------------------------------------ ИСТОЧНИК

class Reader:
    """Кадры записи по порядку (ffmpeg → rawvideo); назад — переоткрыть."""

    def __init__(self, path=None, w=SW, h=SH, fps=SFPS):
        self.path, self.w, self.h, self.fps = path or RAW, w, h, fps
        self.proc = None
        self.pos = -1
        self.cache = {}

    def _open(self, f):
        if self.proc:
            self.proc.kill()
        self.proc = subprocess.Popen([str(FF), "-v", "error", "-ss", f"{f / self.fps:.4f}", "-i", str(self.path),
                                      "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE,
                                     stderr=subprocess.DEVNULL, bufsize=self.w * self.h * 3 * 2)
        self.pos = f - 1
        self.cache = {}

    def get(self, f):
        f = int(f)
        if f in self.cache:
            return self.cache[f]
        if self.proc is None or f < self.pos - 0 or f > self.pos + 90:
            self._open(f)
        arr = None
        while self.pos < f:
            buf = self.proc.stdout.read(self.w * self.h * 3)
            if len(buf) < self.w * self.h * 3:
                arr = self.cache.get(self.pos)
                break
            self.pos += 1
            arr = np.frombuffer(buf, np.uint8).reshape(self.h, self.w, 3)
            self.cache[self.pos] = arr
            for k in [k for k in self.cache if k < self.pos - 6]:
                del self.cache[k]
        return self.cache.get(f, arr)


# ------------------------------------------------------------------ ТИПОГРАФИКА

_fonts = {}
_txt = {}


def font(kind, size, wdth=100, wght=700):
    key = (kind, size, wdth, wght)
    if key not in _fonts:
        if kind == "black":
            f = ImageFont.truetype(FONT_BLACK, size)
        else:
            f = ImageFont.truetype(FONT_BAHN, size)
            f.set_variation_by_axes([wght, wdth])
        _fonts[key] = f
    return _fonts[key]


def text_img(s, kind="black", size=100, fill=SNOWC, stroke=0, stroke_fill=INK, wdth=100, shadow=0):
    key = (s, kind, size, fill, stroke, stroke_fill, wdth, shadow)
    if key in _txt:
        return _txt[key]
    f = font(kind, size, wdth)
    l, t, r, b = f.getbbox(s, stroke_width=stroke)
    # Высота — по общей строке шрифта: у всех букв одна базовая линия (Г, Д, У не скачут).
    _, rt, _, rb = f.getbbox("ЁЙДУЩ|01", stroke_width=stroke)
    t, b = min(t, rt), max(b, rb)
    pad = stroke + shadow * 2 + 4
    w, h = int(r - l + 2 * pad), int(b - t + 2 * pad)
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    if shadow:
        sh = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        ImageDraw.Draw(sh).text((pad - l + shadow * 0.5, pad - t + shadow), s, font=f, fill=(8, 10, 22, 170),
                                stroke_width=stroke, stroke_fill=(8, 10, 22, 170))
        im = Image.alpha_composite(im, sh.filter(ImageFilter.GaussianBlur(shadow * 0.7)))
    ImageDraw.Draw(im).text((pad - l, pad - t), s, font=f, fill=fill, stroke_width=stroke, stroke_fill=stroke_fill)
    _txt[key] = im
    return im


def pill(text, kind="bahn", size=40, fg=INK, bg=YEL, padx=24, pady=12, wdth=100, icon=None):
    key = ("pill", text, kind, size, fg, bg, padx, pady, wdth, icon)
    if key in _txt:
        return _txt[key]
    t = text_img(text, kind, size, fg, wdth=wdth)
    iw = int(size * 0.9) if icon else 0
    w = t.width + 2 * padx + iw
    h = t.height + 2 * pady
    im = Image.new("RGBA", (w + 12, h + 14), (0, 0, 0, 0))
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle((6, 10, w + 6, h + 10), radius=h // 2, fill=(8, 10, 22, 120))
    im = Image.alpha_composite(im, sh.filter(ImageFilter.GaussianBlur(5)))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((6, 4, w + 6, h + 4), radius=h // 2, fill=bg + (255,), outline=INK + (255,), width=3)
    if icon:
        cx, cy, r = 6 + padx + iw // 2 - 4, 4 + h // 2, iw // 2 - 2
        if icon == "tree":
            d.polygon([(cx, cy - r), (cx - r, cy + r * 0.6), (cx + r, cy + r * 0.6)], fill=(46, 120, 60), outline=INK)
            d.rectangle((cx - 3, cy + r * 0.6, cx + 3, cy + r), fill=(110, 70, 40))
        elif icon == "tunnel":
            d.pieslice((cx - r, cy - r, cx + r, cy + r + r), 180, 360, fill=INK)
            d.rectangle((cx - r, cy, cx + r, cy + r), fill=INK)
        elif icon == "ff":
            for dx in (-r * 0.55, r * 0.45):
                d.polygon([(cx + dx - r * 0.5, cy - r * 0.7), (cx + dx + r * 0.5, cy), (cx + dx - r * 0.5, cy + r * 0.7)],
                          fill=INK)
        elif icon == "lava":
            d.ellipse((cx - r, cy - r * 0.4, cx + r, cy + r), fill=(255, 90, 30), outline=INK)
            d.ellipse((cx - r * 0.4, cy - r, cx + r * 0.3, cy - r * 0.2), fill=(255, 200, 60))
    im.alpha_composite(t, (6 + padx + iw, 4 + pady))
    _txt[key] = im
    return im


def place(frame, img, cx, cy, scale=1.0, rot=0.0, alpha=1.0, sx=None, sy=None):
    if alpha <= 0.02 or scale <= 0.02:
        return
    sx = scale if sx is None else sx
    sy = scale if sy is None else sy
    if abs(sx - 1) > 0.01 or abs(sy - 1) > 0.01:
        img = img.resize((max(1, int(img.width * sx)), max(1, int(img.height * sy))), Image.BICUBIC)
    if abs(rot) > 0.3:
        img = img.rotate(rot, resample=Image.BICUBIC, expand=True)
    if alpha < 0.98:
        img = img.copy()
        img.putalpha(img.getchannel("A").point(lambda v: int(v * alpha)))
    frame.paste(img, (int(round(cx - img.width / 2)), int(round(cy - img.height / 2))), img)


def ease_out_back(x, k=1.7):
    x = min(1.0, max(0.0, x)) - 1
    return 1 + (k + 1) * x ** 3 + k * x ** 2


def ease_out(x):
    x = min(1.0, max(0.0, x))
    return 1 - (1 - x) ** 3


def ease_in(x):
    x = min(1.0, max(0.0, x))
    return x ** 3


def letters(s, kind, size, fill, stroke, wdth=100):
    """Буквы по отдельности: [(картинка, смещение центра от центра строки)]."""
    f = font(kind, size, wdth)
    total = f.getlength(s)
    out = []
    for i, ch in enumerate(s):
        if ch == " ":
            continue
        x0 = f.getlength(s[:i])
        x1 = f.getlength(s[:i + 1])
        im = text_img(ch, kind, size, fill, stroke, wdth=wdth, shadow=4)
        out.append((im, (x0 + x1) / 2 - total / 2))
    return out


# ------------------------------------------------------------------ КАДР

class Renderer:
    def __init__(self, tl):
        self.tl = tl
        self.mode = tl["mode"]
        self.W, self.H = (1920, 1080) if self.mode == "youtube" else (1080, 1920)
        self.reader = Reader()
        self.brand = None
        self.flakes = self._flakes()
        self.cats = {k: Image.open(BRAND / "cats" / f"{k}.png").convert("RGBA") for k in OUTRO_CATS}
        self.last_main = None

    # --- снежинки переднего плана (боке): глубже — крупнее и быстрее сдвигаются камерой
    def _flakes(self):
        rng = np.random.default_rng(7)
        out = []
        embers = FLAKES == "embers"
        for k in range(14):
            r = rng.uniform(5, 20)
            im = Image.new("RGBA", (int(r * 4), int(r * 4)), (0, 0, 0, 0))
            col = (255, int(rng.uniform(120, 200)), 60) if embers else (255, 255, 255)
            ImageDraw.Draw(im).ellipse((r, r, 3 * r, 3 * r), fill=col + (int(rng.uniform(70, 150)),))
            im = im.filter(ImageFilter.GaussianBlur(r * 0.45))
            vy = rng.uniform(0.03, 0.07)
            out.append({"im": im, "x": rng.uniform(0, 1), "y": rng.uniform(0, 1), "vx": rng.uniform(-0.01, 0.02),
                        "vy": -vy * 0.8 if embers else vy, "depth": 1.2 + r / 10.0, "ph": rng.uniform(0, 6.28)})
        return out

    def draw_flakes(self, frame, t, cx, cy, z, alpha=1.0):
        W, H = frame.size
        for f in self.flakes:
            sc = 1.5 * z * f["depth"]
            x = (f["x"] + f["vx"] * t + 0.02 * math.sin(t * 0.9 + f["ph"])) * W - cx * sc * 0.35
            y = (f["y"] + f["vy"] * t) * H - cy * sc * 0.35
            x = (x % (W + 200)) - 100
            y = (y % (H + 200)) - 100
            place(frame, f["im"], x, y, alpha=alpha)

    def locate(self, i):
        for sg in self.tl["segs"]:
            if sg.i0 <= i < sg.i0 + sg.n:
                return sg, i - sg.i0
        sg = self.tl["segs"][-1]
        return sg, sg.n - 1

    # --- кадр записи: камера, смаз, рапид/ускорение
    def src_frame(self, sg, j):
        s = sg.src[j]
        f = int(s)
        if j > 0 and sg.src[j] - sg.src[j - 1] > 0.75:
            # Ускорение: смешиваем кадры, пройденные за этот кадр выхода (смаз времени).
            fs = list(range(int(sg.src[j - 1]) + 1, f + 1))[-4:]
            arrs = [self.reader.get(k) for k in fs]
            arrs = [a for a in arrs if a is not None]
            if len(arrs) > 1:
                return np.mean(np.stack(arrs).astype(np.float32), axis=0).astype(np.uint8)
        return self.reader.get(f)

    def view(self, arr, cx, cy, z, out_size, aspect, pad_img=None):
        vh = SH / z
        vw = vh * aspect
        if vw > SW:
            vw = SW
            vh = vw / aspect
        box = (cx - vw / 2, cy - vh / 2, cx + vw / 2, cy + vh / 2)
        if box[0] < 0 or box[1] < 0 or box[2] > SW or box[3] > SH:
            P = 760
            if pad_img is None:
                pad_img = Image.fromarray(np.pad(arr, ((P, P), (P, P), (0, 0)), mode="edge"))
            box = tuple(min(max(v + P, 0), lim) for v, lim in zip(box, (SW + 2 * P, SH + 2 * P) * 2))
            return pad_img.resize(out_size, Image.BILINEAR, box=box), pad_img
        return Image.fromarray(arr).resize(out_size, Image.BICUBIC, box=box), pad_img

    def cam_at(self, sg, j):
        cx, cy, z = sg.cx[j], sg.cy[j], sg.z[j]
        w = sg.whip[j]
        if abs(w) > 1e-4:
            # Хлыст: камера разгоняется вниз по склону и одновременно наезжает — окно
            # почти не выходит за кадр записи (за краем — продолжение краёв, под смазом).
            z *= 1 + 0.7 * abs(w)
            off = SLOPE * 420 * w
            cx += off[0]
            cy += off[1]
        return cx, cy, z

    def raw_image(self, sg, j, out_size, aspect):
        arr = self.src_frame(sg, j)
        cx, cy, z = self.cam_at(sg, j)
        if j > 0:
            px, py, pz = self.cam_at(sg, j - 1)
        else:
            px, py, pz = cx, cy, z
        sc = out_size[0] / (SH / z * aspect)
        speed = math.hypot(cx - px, cy - py) * sc + abs(math.log(z / pz)) * out_size[0]
        n_sub = int(min(8, speed / 14))
        if n_sub <= 1:
            img, _ = self.view(arr, cx, cy, z, out_size, aspect)
            return img, (cx, cy, z)
        # Смаз движения камеры: подкадры за половину кадра (затвор 180°), в половинном размере.
        half = (out_size[0] // 2, out_size[1] // 2)
        acc = None
        pad = None
        for k in range(n_sub):
            u = 0.5 + 0.5 * k / (n_sub - 1)
            ccx = px + (cx - px) * u
            ccy = py + (cy - py) * u
            cz = pz * (z / pz) ** u
            im, pad = self.view(arr, ccx, ccy, cz, half, aspect, pad)
            a = np.asarray(im, np.float32)
            acc = a if acc is None else acc + a
        img = Image.fromarray((acc / n_sub).astype(np.uint8)).resize(out_size, Image.BILINEAR)
        return img, (cx, cy, z)

    def dof(self, img, amount):
        """Расфокус фона под заголовком (перевод фокуса на текст)."""
        if amount <= 0.02:
            return img
        small = img.resize((img.width // 4, img.height // 4), Image.BILINEAR)
        small = small.filter(ImageFilter.GaussianBlur(1.2 + 3.5 * amount))
        blur = small.resize(img.size, Image.BILINEAR)
        dark = Image.blend(blur, Image.new("RGB", img.size, INK), 0.18 * amount)
        return Image.blend(img, dark, min(1.0, amount * 1.4))

    def proj(self, cam, x, y, rect):
        """Точка записи → экран (rect — окно игры на холсте: x0, y0, w, h)."""
        cx, cy, z = cam
        x0, y0, w, h = rect
        sc = w / (SH / z * (w / h))
        return x0 + w / 2 + (x - cx) * sc, y0 + h / 2 + (y - cy) * sc

    # --- кадр целиком
    def frame(self, i):
        sg, j = self.locate(i)
        t = i / FPS
        if self.mode == "youtube":
            return self.frame_h(sg, j, t)
        return self.frame_v(sg, j, t)

    def title_dof(self, t):
        a = 0.0
        for t0, t1, kind, p in self.tl["events"]:
            if kind == "title" and t0 - 0.2 <= t <= t1:
                a = max(a, p.get("dof", 0.75) * min(ease_out((t - t0 + 0.2) / 0.35),
                                                    1 - ease_in((t - (t1 - 0.6)) / 0.5) if t > t1 - 0.6 else 1))
        return a

    def frame_h(self, sg, j, t):
        W, H = self.W, self.H
        rect = (0, 0, W, H)
        cam = None
        if sg.kind == "raw":
            self.cur_s = sg.src[j]
            img, cam = self.raw_image(sg, j, (W, H), 16 / 9)
            img = self.dof(img, self.title_dof(t))
            if sg.part not in ("race",) or not (5500 <= sg.src[j] <= 5880):
                self.draw_flakes(img, t, cam[0], cam[1], cam[2], alpha=0.8)
            self.last_main = img if sg.part not in ("hook",) else self.last_main
        elif sg.kind == "intro":
            img = self.intro(j, (W, H))
        elif sg.kind in SPECIAL:
            img = SPECIAL[sg.kind](self, sg, j, (W, H))
            if sg.kind in LAST_SETTERS:
                self.last_main = img
        else:
            img = self.outro(j, t - sg.t0, (W, H))
        self.overlays(img, t, sg, j, cam, rect)
        return img

    def frame_v(self, sg, j, t):
        W, H = self.W, self.H
        win = (0, 300, 1080, 1350)
        canvas = Image.new("RGB", (W, H), INK)
        cam = None
        if sg.kind == "raw":
            self.cur_s = sg.src[j]
            arr = self.src_frame(sg, j)
            cx, cy, z = self.cam_at(sg, j)
            # Фон: тот же кадр крупнее и в расфокусе, движется медленнее окна (глубина).
            bz = max(1.0, z * 0.9)
            bcx = 640 + (cx - 640) * 0.6
            bcy = 360 + (cy - 360) * 0.6
            bcx, bcy = clamp_cam(bcx, bcy, bz, 9 / 16)
            bg, _ = self.view(arr, bcx, bcy, bz, (135, 240), 9 / 16)
            bg = bg.filter(ImageFilter.GaussianBlur(4)).resize((W, H), Image.BILINEAR)
            canvas = Image.blend(bg, Image.new("RGB", (W, H), INK), 0.45)
            fg, cam = self.raw_image(sg, j, (win[2], win[3]), 4 / 5)
            fg = self.dof(fg, self.title_dof(t) * 0.6)
            self.draw_flakes(fg, t, cam[0], cam[1], cam[2], alpha=0.7)
            self._window(canvas, fg, win)
            self.last_fg, self.last_bg = fg, canvas.copy()
        elif sg.kind in SPECIAL:
            canvas = SPECIAL[sg.kind](self, sg, j, (W, H))
        else:
            img = self.outro(j, t - sg.t0, (W, H))
            canvas = img
        self.overlays(canvas, t, sg, j, cam, win)
        return canvas

    def _window(self, canvas, fg, win):
        x0, y0, w, h = win
        if not hasattr(self, "_win_mask"):
            m = Image.new("L", (w, h), 0)
            ImageDraw.Draw(m).rounded_rectangle((0, 0, w - 1, h - 1), radius=0, fill=255)
            self._win_mask = m
            sh = Image.new("RGBA", (w + 80, h + 80), (0, 0, 0, 0))
            ImageDraw.Draw(sh).rectangle((40, 52, w + 40, h + 52), fill=(5, 8, 16, 170))
            self._win_shadow = sh.filter(ImageFilter.GaussianBlur(18))
        canvas.paste(self._win_shadow, (x0 - 40, y0 - 40), self._win_shadow)
        canvas.paste(fg, (x0, y0), self._win_mask)
        d = ImageDraw.Draw(canvas)
        d.line((0, y0 - 2, w, y0 - 2), fill=(255, 255, 255), width=3)
        d.line((0, y0 + h + 1, w, y0 + h + 1), fill=(255, 255, 255), width=3)

    # --- заставка канала в рамке над размытым склоном
    def intro(self, j, size):
        W, H = size
        if self.brand is None:
            p = subprocess.run([str(FF), "-v", "error", "-i", str(BRAND / "kirborgg_intro.mp4"), "-f", "rawvideo",
                                "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
            n = len(p) // (688 * 464 * 3)
            self.brand = np.frombuffer(p, np.uint8)[:n * 688 * 464 * 3].reshape(n, 464, 688, 3)
            hook_last = self.reader.get(int(HOOK["b"]) - 1)
            bg = Image.fromarray(hook_last).resize((W // 6, H // 6), Image.BILINEAR).filter(ImageFilter.GaussianBlur(3))
            self.intro_bg = Image.blend(bg.resize((W, H), Image.BILINEAR), Image.new("RGB", (W, H), INK), 0.5)
            ch = int(H * 0.78)
            cw = int(ch * 688 / 464)
            m = Image.new("L", (cw, ch), 0)
            ImageDraw.Draw(m).rounded_rectangle((0, 0, cw - 1, ch - 1), radius=28, fill=255)
            self.intro_mask = m
            sh = Image.new("RGBA", (cw + 120, ch + 120), (0, 0, 0, 0))
            ImageDraw.Draw(sh).rounded_rectangle((60, 76, cw + 60, ch + 76), radius=28, fill=(4, 6, 14, 200))
            self.intro_shadow = sh.filter(ImageFilter.GaussianBlur(24))
        n = self.tl["segs"][1].n
        t = j / FPS
        bf = self.brand[min(len(self.brand) - 1, int(t * 24))]
        # Фон медленно плывёт (параллакс к карточке).
        bg = self.intro_bg.resize((int(W * 1.08), int(H * 1.08)), Image.BILINEAR)
        ox = int(W * 0.04 + 30 * math.sin(t * 0.6))
        oy = int(H * 0.04 + 12 * math.cos(t * 0.5))
        img = bg.crop((ox, oy, ox + W, oy + H))
        self.draw_flakes(img, t, 640 + t * 40, 360, 1.0, alpha=0.9)
        cw, ch = self.intro_mask.size
        enter = ease_out_back(j / 22.0, 1.3)
        leave = ease_in((j - (n - 18)) / 18.0)
        sc = (0.7 + 0.3 * enter) * (1 + 0.25 * leave)
        card = Image.fromarray(bf).resize((cw, ch), Image.BICUBIC)
        card.putalpha(self.intro_mask)
        if abs(sc - 1) > 0.01:
            card = card.resize((int(cw * sc), int(ch * sc)), Image.BICUBIC)
            shadow = self.intro_shadow.resize((int(self.intro_shadow.width * sc), int(self.intro_shadow.height * sc)))
        else:
            shadow = self.intro_shadow
        a = min(1.0, j / 8.0) * (1 - leave)
        place(img, shadow, W / 2, H / 2, alpha=a)
        place(img, card, W / 2, H / 2 - 10 * (1 - enter), alpha=a)
        return img

    # --- концовка: лайк, подписка, название канала, котики
    def outro(self, j, t, size):
        W, H = size
        if not hasattr(self, "_outro_bg") or self._outro_bg.size != (W, H):
            base = self.last_main
            if base is None:
                base = getattr(self, "last_bg", None)
            if base is None:
                arr = self.reader.get(int(MARKS["marks"][-1][1]) - 10)
                base = Image.fromarray(arr)
            if self.mode != "youtube" and base.width > base.height:
                base = base.resize((int(H * 16 / 9), H), Image.BILINEAR).crop((int(H * 16 / 9 - W) // 2, 0,
                                                                               int(H * 16 / 9 - W) // 2 + W, H))
            small = base.resize((W // 6, H // 6), Image.BILINEAR).filter(ImageFilter.GaussianBlur(3))
            self._outro_bg = Image.blend(small.resize((W, H), Image.BILINEAR), Image.new("RGB", (W, H), INK), 0.55)
        z = 1.0 + 0.04 * t / OUTRO_LEN
        img = self._outro_bg.resize((int(W * z), int(H * z)), Image.BILINEAR).crop(
            (int((W * z - W) / 2), int((H * z - H) / 2), int((W * z - W) / 2) + W, int((H * z - H) / 2) + H))
        self.draw_flakes(img, t, 640, 360, 1.0, alpha=0.9)
        v = self.mode != "youtube"
        cy0 = H * (0.30 if not v else 0.28)
        # «Понравились каникулы?» — слово за словом.
        q = text_img(OUTRO_Q, "bahn", 88 if not v else 66, LILAC, stroke=7, wdth=82, shadow=4)
        a = ease_out(t / 0.4)
        place(img, q, W / 2, cy0 - 40 * (1 - a), alpha=a)
        # Две плашки: ЛАЙК и ПОДПИСКА — выпрыгивают по очереди (в такт голосу).
        times = OUTRO_TIMES if not v else (0.8, 1.4, 2.0)
        for k, (txt, bg, at) in enumerate([("ЛАЙК", YEL, times[0]), ("ПОДПИСКА", RED, times[1])]):
            p = pill(txt, "black", 84 if not v else 70, INK if k == 0 else SNOWC, bg, padx=44, pady=18)
            e = ease_out_back((t - at) / 0.35, 2.2)
            if t >= at:
                x = W / 2 + (-300 if k == 0 else 270) * (1 if not v else 0)
                y = cy0 + 170 + (k * 160 if v else 0)
                place(img, p, x, y, scale=0.4 + 0.6 * e, rot=(4 if k == 0 else -3) * (1 - e))
        # Название канала: буквы собираются из разлёта.
        name = "KirBorgG"
        ls = letters(name, "black", 150 if not v else 130, YEL, 10)
        rng = np.random.default_rng(3)
        for k, (im, dx) in enumerate(ls):
            st = times[2] + k * 0.05
            e = ease_out_back((t - st) / 0.5, 1.5)
            if t < st:
                continue
            sx, sy = rng.uniform(-500, 500), rng.uniform(-300, 300)
            x = W / 2 + dx + sx * (1 - e)
            y = cy0 + (330 if not v else 480) + sy * (1 - e) + 6 * math.sin(t * 3 + k)
            place(img, im, x, y, rot=(1 - e) * rng.uniform(-60, 60), alpha=min(1, (t - st) / 0.15))
        # Котики выглядывают снизу и подпрыгивают по очереди.
        for k, (name_c, side) in enumerate([(OUTRO_CATS[0], -1), (OUTRO_CATS[1], 1)]):
            c = self.cats[name_c]
            s = (H * (0.30 if not v else 0.17)) / c.height
            ci = c.resize((int(c.width * s), int(c.height * s)), Image.NEAREST)
            if side > 0:
                ci = ci.transpose(Image.FLIP_LEFT_RIGHT)
            rise = ease_out_back((t - 0.5 - 0.25 * k) / 0.5, 1.6)
            hop = abs(math.sin(2 * math.pi * 1.1 * t + k * 1.6)) * 26 if t > 1.2 else 0
            x = W / 2 + side * (W * 0.36 if not v else W * 0.28)
            y = H + ci.height / 2 - ci.height * 0.95 * rise - hop
            place(img, ci, x, y)
        fade = ease_in((t - (OUTRO_LEN - 0.8)) / 0.8) if not v else ease_in((t - 5.2) / 0.8)
        if fade > 0:
            img = Image.blend(img, Image.new("RGB", (W, H), (0, 0, 0)), fade)
        return img

    # --- надписи
    def overlays(self, img, t, sg, j, cam, rect):
        W, H = img.size
        v = self.mode != "youtube"
        x0, y0, rw, rh = rect
        # Часы влога: со старта первой главы до конца.
        chs = self.tl["chapter_t"]
        if CLOCK_LABEL and chs and chs[0][1] - 0.5 <= t and sg.kind == "raw" and sg.part != "hook":
            self.clock(img, t, (40, 30) if not v else (36, 64))
        if PROJECT_OVERLAY is not None:
            PROJECT_OVERLAY(self, img, t, sg, j, cam, rect)
        self._ev_t = t
        if v:
            busy = any(t0 <= t <= t1 for t0, t1, kind, _ in self.tl["events"]
                       if kind in ("shout", "arrow", "stretch", "count", "winner", "warn"))
            if not busy:
                self.captions(img, t)
        for t0, t1, kind, p in self.tl["events"]:
            if not (t0 - 0.05 <= t <= t1 + 0.05):
                continue
            lt = t - t0
            dur = t1 - t0
            fn = getattr(self, "ev_" + kind, None)
            if fn:
                fn(img, lt, dur, p, cam, rect)

    def clock_value(self, t):
        """(минуты дня, прогресс прокрутки или None, минуты «откуда»)."""
        chs = self.tl["chapter_t"]
        # Минуты дня по главам; через полночь — дальше счёт (22:00 → 06:00 = +8 ч).
        mins = []
        for ci, _ in chs:
            m = int(round(self.tl["chapters"][ci]["hour"] * 60))
            while mins and m < mins[-1]:
                m += 1440
            mins.append(m)
        times = [t0 for _, t0 in chs]
        end_t = self.tl["segs"][-1].t0
        k = 0
        for i, t0 in enumerate(times):
            if t >= t0 - 0.5:
                k = i
        nxt_t = times[k + 1] if k + 1 < len(times) else end_t
        h0 = mins[k]
        h1 = mins[k + 1] if k + 1 < len(mins) else h0
        span = (h1 - h0) * 0.8
        ch_k = self.tl["chapters"][chs[k][0]]
        if "clock_to" in ch_k:
            # Своя скорость часов в главе: к её концу — ровно clock_to (дальше — прокрутка).
            span = (int(round(ch_k["clock_to"] * 60)) - h0 % 1440) % 1440
        tt = t - times[k]
        if tt < 0:
            # Прокрутка к часу главы k (последние 0,5 с перед ней).
            prev = h0
            if k > 0:
                pch = self.tl["chapters"][chs[k - 1][0]]
                if "clock_to" in pch:
                    prev = int(round(pch["clock_to"] * 60))
                else:
                    prev = mins[k - 1] + int((h0 - mins[k - 1]) * 0.8)
            return h0 % 1440, ease_out((tt + 0.5) / 0.5), prev % 1440
        m = h0 + int(span * min(1.0, tt / max(1e-3, nxt_t - 0.5 - times[k])))
        return m % 1440, None, None

    def clock(self, img, t, at):
        x, y = at
        if not hasattr(self, "_plate"):
            pl = Image.new("RGBA", (320, 104), (0, 0, 0, 0))
            ImageDraw.Draw(pl).rounded_rectangle((0, 0, 319, 103), radius=22, fill=INK + (190,), outline=(255, 255, 255, 60),
                                                 width=2)
            self._plate = pl
        ring = 0.0
        for t0, t1, kind, p in self.tl["events"]:
            if kind == "ring" and t0 <= t <= t1:
                ring = 1.0
        if ring:
            # Будильник звенит: плашка дрожит и краснеет.
            x += 6 * math.sin(t * 70)
            y += 3 * math.cos(t * 55)
        img.paste(self._plate, (int(x), int(y)), self._plate)
        if ring:
            ImageDraw.Draw(img).rounded_rectangle((x, y, x + 319, y + 103), radius=22, outline=RED, width=5)
        if (t % 1.0) < 0.6 or ring:
            ImageDraw.Draw(img).ellipse((x + 22, y + 20, x + 42, y + 40), fill=RED)
        rec = text_img(CLOCK_LABEL, "bahn", 26, SNOWC, wdth=100)
        img.paste(rec, (int(x + 50), int(y + 14)), rec)
        dx = max(120, 50 + rec.width + 6)
        m, prog, frm = self.clock_value(t)
        txt = f"{m // 60:02d}:{m % 60:02d}"
        if prog is None:
            ti = text_img(txt, "bahn", 64, YEL, wdth=80)
            img.paste(ti, (int(x + dx), int(y + 10)), ti)
            return
        old = f"{frm // 60:02d}:{frm % 60:02d}"
        f = font("bahn", 64, 80)
        dh = 70
        strip_w = int(f.getlength(txt)) + 20
        box = Image.new("RGBA", (strip_w, 84), (0, 0, 0, 0))
        for k, (a_, b_) in enumerate(zip(old, txt)):
            xk = f.getlength(txt[:k])
            if a_ == b_ or not a_.isdigit():
                ch = text_img(b_, "bahn", 64, YEL, wdth=80)
                box.paste(ch, (int(xk), 2), ch)
                continue
            steps = (int(b_) - int(a_)) % 10 or 10
            pk = min(1.0, max(0.0, prog * 1.25 - 0.08 * k))
            off = pk * steps
            for s in range(steps + 1):
                dy = (s - off) * dh
                if abs(dy) > dh:
                    continue
                ch = text_img(str((int(a_) + s) % 10), "bahn", 64, YEL, wdth=80)
                if 0.05 < pk < 0.95:
                    ch = ch.filter(ImageFilter.GaussianBlur(1.5))
                box.paste(ch, (int(xk), int(2 - dy)), ch)
        img.paste(box, (int(x + dx), int(y + 10)), box)

    def captions(self, img, t):
        W, H = img.size
        for t0, t1, text, who in self.tl["captions"]:
            if t0 <= t < t1:
                e = ease_out_back((t - t0) / 0.18, 1.6)
                name, tag_col = NAMES.get(who, (who.upper(), SNOWC))
                col = YEL if tag_col == YEL else SNOWC
                lines = [text]
                if font("black", 76).getlength(text) > W - 120:
                    words = text.split()
                    half = (len(words) + 1) // 2
                    lines = [" ".join(words[:half]), " ".join(words[half:])]
                for k, ln in enumerate(lines):
                    im = text_img(ln.upper(), "black", 76, col, stroke=8, shadow=6)
                    place(img, im, W / 2, 1790 + k * 92 - (len(lines) - 1) * 46, scale=0.85 + 0.15 * e)
                tag = pill(name, "bahn", 34, INK, tag_col, padx=18, pady=6)
                place(img, tag, W / 2, 1690 - (len(lines) - 1) * 40, alpha=min(1, (t - t0) / 0.1))
                break

    # --- события
    def ev_title(self, img, lt, dur, p, cam, rect):
        W, H = img.size
        v = self.mode != "youtube"
        cx = W / 2
        cy = H * 0.30 if not v else 200
        out = ease_in((lt - (dur - 0.45)) / 0.45)
        size = 150 if not v else 104
        if len(p["title"]) > 10:
            size = int(size * (0.8 if not v else 0.78))
        ls = letters(p["title"], "black", size, SNOWC, 10)
        target = (60 + 200, 82) if not v else (190, 116)
        for k, (im, dx) in enumerate(ls):
            st = 0.05 + k * 0.035
            e = ease_out_back((lt - st) / 0.42, 1.8)
            if lt < st:
                continue
            fly = (1 - e)
            x = cx + dx + 320 * fly
            y = cy - 190 * fly + 4 * math.sin(lt * 3 + k * 0.7)
            sc = 1.0
            if out > 0:
                x = x + (target[0] - x) * out * 0.75
                y = y + (target[1] - y) * out * 0.75
                sc = 1 - 0.7 * out
            place(img, im, x, y, scale=sc, rot=-14 * fly, alpha=min(1, (lt - st) / 0.12) * (1 - out))
        if not v and p.get("hour") is not None:
            hour = text_img(fmt_hour(p["hour"]), "bahn", 76, YEL, stroke=6, wdth=80, shadow=3)
            e = ease_out((lt - 0.0) / 0.35)
            place(img, hour, cx, cy - size * 0.78 - 20 * (1 - e), alpha=e * (1 - out))
        if p.get("sub") and not v:
            sub = text_img(p["sub"].upper(), "bahn", 40, LILAC, stroke=4, wdth=90, shadow=3)
            e2 = ease_out((lt - 0.45) / 0.35)
            place(img, sub, cx, cy + size * 0.62 + 40 + 18 * (1 - e2), alpha=e2 * (1 - out))

    def ev_shout(self, img, lt, dur, p, cam, rect):
        W, H = img.size
        x0, y0, rw, rh = rect
        small = p.get("small")
        size = (120 if not small else 92) if rw > 1200 else (96 if not small else 78)
        out = ease_in((lt - (dur - 0.22)) / 0.22)
        rng = np.random.default_rng(int(max(0.0, lt) * 30))
        for li, line in enumerate(p["lines"]):
            col = p.get("color", YEL if li == len(p["lines"]) - 1 else SNOWC)
            ls = letters(line, "black", size, col, 10)
            cy = y0 + rh * p.get("y", 0.2) + li * size * 1.0
            for k, (im, dx) in enumerate(ls):
                st = li * p.get("line_delay", 0.12) + k * 0.02
                e = ease_out_back((lt - st) / 0.25, 2.6)
                if lt < st:
                    continue
                jx, jy = rng.normal(0, 3.0, 2) if not small else (0, 0)
                place(img, im, x0 + rw / 2 + dx * (0.6 + 0.4 * e) + jx, cy + jy - 8 * math.sin(lt * 9 + k),
                      scale=(0.3 + 0.7 * e) * (1 - 0.4 * out), alpha=1 - out)

    def ev_arrow(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        out = ease_in((lt - (dur - 0.25)) / 0.25)
        e = ease_out_back(lt / 0.3, 2.0)
        cx = x0 + rw * (0.5 if rw < 1200 else 0.5)
        cy = y0 + rh * 0.2
        t_im = text_img(p["text"], "black", 96 if rw > 1200 else 80, SNOWC, 10, shadow=5)
        place(img, t_im, cx, cy, scale=0.4 + 0.6 * e, alpha=1 - out)
        if not hasattr(self, "_arrow"):
            a = Image.new("RGBA", (150, 170), (0, 0, 0, 0))
            ImageDraw.Draw(a).polygon([(50, 8), (100, 8), (100, 80), (140, 80), (75, 160), (10, 80), (50, 80)],
                                      fill=YEL + (255,), outline=INK + (255,), width=8)
            self._arrow = a
        bob = 22 * abs(math.sin(lt * 7))
        place(img, self._arrow, cx, cy + 140 + bob, scale=(0.4 + 0.6 * e) * (1.0 if rw > 1200 else 0.85),
              alpha=1 - out)

    def ev_key(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        out = ease_in((lt - (dur - 0.25)) / 0.25)
        e = ease_out_back(lt / 0.3, 2.0)
        caps = self.__dict__.setdefault("_keycaps", {})
        if p["letter"] not in caps:
            k = Image.new("RGBA", (170, 180), (0, 0, 0, 0))
            d = ImageDraw.Draw(k)
            d.rounded_rectangle((10, 22, 160, 172), radius=26, fill=(60, 70, 92, 255))
            d.rounded_rectangle((10, 6, 160, 150), radius=26, fill=(246, 250, 255, 255), outline=INK + (255,), width=5)
            t_im = text_img(p["letter"], "black", 96, INK)
            k.alpha_composite(t_im, (85 - t_im.width // 2, 78 - t_im.height // 2))
            caps[p["letter"]] = k
        self._keycap = caps[p["letter"]]
        press = 1 - 0.12 * max(0.0, math.sin(lt * 9)) if lt > 0.4 else 1
        cx = x0 + rw * 0.5
        cy = y0 + rh * p.get("y", 0.24)
        tx = text_img(p["text"].upper(), "black", 70 if rw > 1200 else 60, SNOWC, 8, shadow=4)
        gap = 40
        total_w = self._keycap.width + gap + tx.width
        kx = cx - total_w / 2 + self._keycap.width / 2
        place(img, self._keycap, kx, cy, sx=(0.4 + 0.6 * e), sy=(0.4 + 0.6 * e) * press, alpha=1 - out)
        place(img, tx, kx + self._keycap.width / 2 + gap + tx.width / 2, cy + 6, scale=0.5 + 0.5 * e, alpha=1 - out)

    def ev_stretch(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        out = ease_in((lt - (dur - 0.3)) / 0.3)
        e = ease_out(lt / 1.1)
        wd = int(75 + 25 * e)
        size = 150 if rw > 1200 else 110
        im = text_img(p["text"], "bahn", size, YEL, stroke=10, wdth=wd, shadow=5)
        spread = 1.0 + 0.5 * e
        place(img, im, x0 + rw / 2 - 260 * (1 - e) * (rw / 1920), y0 + rh * 0.22 - 30 * math.sin(lt * 2.4),
              sx=spread * (0.5 + 0.5 * ease_out_back(lt / 0.3)), sy=1.0, rot=6 * (1 - e), alpha=1 - out)

    def ev_bar(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        out = ease_in((lt - (dur - 0.3)) / 0.3)
        e = ease_out_back(lt / 0.3, 1.6)
        fill = ease_out((lt - 0.25) / 0.7)
        bw, bh = (520, 54) if rw > 1200 else (440, 48)
        cx = x0 + rw / 2
        cy = y0 + rh * 0.2
        bar = Image.new("RGBA", (bw + 16, bh + 16), (0, 0, 0, 0))
        d = ImageDraw.Draw(bar)
        d.rounded_rectangle((8, 8, bw + 8, bh + 8), radius=bh // 2, fill=INK + (230,), outline=(255, 255, 255, 255), width=4)
        fw = int((bw - 12) * (0.18 + 0.82 * fill))
        col = (int(232 + (120 - 232) * fill), int(72 + (210 - 72) * fill), int(58 + (110 - 58) * fill))
        d.rounded_rectangle((14, 14, 14 + fw, bh + 2), radius=(bh - 12) // 2, fill=col + (255,))
        place(img, bar, cx, cy + 70, scale=0.5 + 0.5 * e, alpha=1 - out)
        lab = text_img(p["text"] + (" 100%" if fill > 0.98 else ""), "black", 64, SNOWC, 8, shadow=4)
        place(img, lab, cx, cy - 10, scale=0.5 + 0.5 * e, alpha=1 - out)

    def ev_count(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        big = p["text"].isdigit()
        e = ease_out(lt / 0.2)
        out = ease_in((lt - (dur - 0.18)) / 0.18)
        size = (260 if rw > 1200 else 220) if big else (130 if rw > 1200 else 104)
        im = text_img(p["text"], "black", size, YEL if big else SNOWC, 12, shadow=6)
        sc = (2.0 - 1.0 * e) * (1 - 0.5 * out)
        place(img, im, x0 + rw / 2, y0 + rh * (0.16 if big else 0.13), scale=sc, alpha=min(1, lt / 0.08) * (1 - out))

    def ev_callout(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        icon = p.get("icon", {0: "tree", 1: "tunnel", 2: "lava"}.get(p["row"]))
        pl = pill(p["text"], "black", 44 if rw > 1200 else 40, INK, p["color"], padx=22, pady=10, icon=icon)
        e = ease_out_back(lt / 0.35, 1.8)
        out = ease_in((lt - (dur - 0.3)) / 0.3)
        x = x0 + 40 + pl.width / 2 - (pl.width + 60) * (1 - e) - 400 * out
        y = y0 + rh - 120 - p["row"] * 86 if rw > 1200 else y0 + rh - 90 - p["row"] * 80
        place(img, pl, x, y, alpha=1 - out)

    def ev_warn(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        pl = pill(p["text"], "black", 60 if rw > 1200 else 50, SNOWC, RED, padx=30, pady=14)
        e = ease_out_back(lt / 0.25, 2.2)
        out = ease_in((lt - (dur - 0.25)) / 0.25)
        place(img, pl, x0 + rw / 2 + 6 * math.sin(lt * 40), y0 + rh * 0.2, scale=0.4 + 0.6 * e, alpha=1 - out)

    def ev_winner(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        e = ease_out_back(lt / 0.35, 2.4)
        out = ease_in((lt - (dur - 0.3)) / 0.3)
        if not hasattr(self, "_medal"):
            m = Image.new("RGBA", (190, 190), (0, 0, 0, 0))
            d = ImageDraw.Draw(m)
            d.ellipse((8, 8, 182, 182), fill=(255, 205, 60, 255), outline=INK + (255,), width=7)
            d.ellipse((30, 30, 160, 160), outline=(255, 240, 170, 255), width=5)
            one = text_img("1", "black", 110, INK)
            m.alpha_composite(one, (95 - one.width // 2, 92 - one.height // 2))
            self._medal = m
        cx = x0 + rw / 2
        cy = y0 + rh * 0.2
        tx = text_img(p["text"], "black", 120 if rw > 1200 else 100, YEL, 10, shadow=5)
        if rw > 1200:
            mx, my = cx - tx.width / 2 - 70, cy
            tx_x, tx_y = cx + 60, cy
        else:
            mx, my = cx, cy - 130
            tx_x, tx_y = cx, cy + 40
        place(img, self._medal, mx, my, scale=0.3 + 0.7 * e, rot=90 * (1 - e), alpha=1 - out)
        place(img, tx, tx_x, tx_y, scale=0.4 + 0.6 * e, alpha=1 - out)

    def ev_counter(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        e = ease_out_back(lt / 0.3, 1.8)
        out = ease_in((lt - (dur - 0.3)) / 0.3)
        n = max(1, int(p["n"] * ease_out(lt / 1.0)))
        num = text_img(str(n), "black", 170 if rw > 1200 else 140, YEL, 12, shadow=6)
        cx = x0 + rw / 2
        cy = y0 + rh * 0.2
        place(img, num, cx, cy, scale=0.4 + 0.6 * e, alpha=1 - out)
        lab = text_img(p["text"], "black", 64 if rw > 1200 else 56, SNOWC, 8, shadow=4)
        place(img, lab, cx, cy + 120, scale=0.4 + 0.6 * e, alpha=1 - out)

    def ev_snowtext(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        words = p["text"].split()
        lines = [" ".join(words[:2]), " ".join(words[2:])] if rw < 1200 else [p["text"]]
        size = 96 if rw > 1200 else 84
        out = ease_in((lt - (dur - 0.5)) / 0.5)
        idx = 0
        for li, line in enumerate(lines):
            ls = letters(line, "black", size, SNOWC, 9)
            for k, (im, dx) in enumerate(ls):
                st = idx * 0.045
                idx += 1
                e = ease_out((lt - st) / 0.7)
                if lt < st:
                    continue
                x = x0 + rw / 2 + dx + 14 * math.sin(lt * 2 + k) * (1 - e)
                y = y0 + rh * 0.2 + li * size * 1.05 - 160 * (1 - e)
                place(img, im, x, y, rot=20 * math.sin(k * 1.7) * (1 - e), alpha=min(1, (lt - st) / 0.3) * (1 - out))

    def ev_tags(self, img, lt, dur, p, cam, rect):
        if cam is None:
            return
        out = ease_in((lt - (dur - 0.3)) / 0.3)
        for k, (txt, sx, sy, col) in enumerate(p["pts"]):
            e = ease_out_back((lt - k * 0.25) / 0.35, 2.0)
            if lt < k * 0.25:
                continue
            x, y = self.proj(cam, sx, sy + 78, rect)
            pl = pill(txt, "bahn", 38, INK, col, padx=18, pady=8, wdth=90)
            y = min(y, rect[1] + rect[3] - pl.height)
            place(img, pl, x, y + 30 * (1 - e), scale=0.5 + 0.5 * e, alpha=1 - out)
            if e > 0.6 and out < 0.5:
                d = ImageDraw.Draw(img)
                ax, ay = x, y - pl.height / 2 + 6
                d.polygon([(ax - 12, ay), (ax + 12, ay), (ax, ay - 16)], fill=col, outline=INK)

    def ev_fast(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        pl = pill(p["text"], "black", 40, INK, SNOWC, padx=20, pady=8, icon="ff")
        a = min(1, lt / 0.2) * (1 - ease_in((lt - (dur - 0.2)) / 0.2))
        place(img, pl, x0 + rw - pl.width / 2 - 36, y0 + 70, alpha=a)

    def ev_slowmo(self, img, lt, dur, p, cam, rect):
        x0, y0, rw, rh = rect
        sp = p.get("sp", 0.5)
        pl = pill(f"РАПИД ×{sp:g}".replace(".", ","), "black", 36, SNOWC, INK, padx=18, pady=8)
        a = min(1, lt / 0.2) * (1 - ease_in((lt - (dur - 0.2)) / 0.2))
        place(img, pl, x0 + rw - pl.width / 2 - 36, y0 + 70, alpha=a)


# ------------------------------------------------------------------ ЗВУК

def load_audio(path, sr=SC.SR, ss=None, t=None):
    cmd = [str(FF), "-v", "error"]
    if ss is not None:
        cmd += ["-ss", f"{ss:.4f}"]
    if t is not None:
        cmd += ["-t", f"{t:.4f}"]
    cmd += ["-i", str(path), "-f", "f32le", "-ac", "2", "-ar", str(sr), "-"]
    out = subprocess.run(cmd, capture_output=True, check=True).stdout
    return np.frombuffer(out, np.float32).reshape(-1, 2).copy()


def audio(tl, out_wav):
    sr = SC.SR
    total = tl["total_n"] / FPS
    n = int(total * sr) + sr
    game = np.zeros((n, 2), np.float32)
    raw_a = load_audio(RAW)
    # Звук игры: только где скорость 1 (рапид и ускорение — без него, там свист и музыка).
    for sg in tl["segs"]:
        if sg.kind != "raw":
            continue
        vol = GAME_VOL.get(sg.part, GAME_VOL_DEFAULT)
        sp = np.diff(sg.src, append=sg.src[-1] + 0.5) * FPS / SFPS
        j = 0
        while j < sg.n:
            if abs(sp[j] - 1) > 0.05:
                j += 1
                continue
            k = j
            while k < sg.n and abs(sp[k] - 1) <= 0.05:
                k += 1
            s0 = int(sg.src[j] / SFPS * sr)
            length = int((k - j) / FPS * sr)
            o0 = int((sg.i0 + j) / FPS * sr)
            chunk = raw_a[s0:s0 + length].copy()
            if len(chunk):
                f = min(len(chunk) // 2, int(0.03 * sr))
                ramp = np.linspace(0, 1, f)[:, None]
                chunk[:f] *= ramp
                chunk[-f:] *= ramp[::-1]
                game[o0:o0 + len(chunk)] += chunk * vol
            j = k
    # Заставка — её собственный звук.
    if tl["mode"] == "youtube":
        intro = tl["segs"][1]
        ia = load_audio(BRAND / "kirborgg_intro.mp4")
        o0 = int(intro.t0 * sr)
        ia = ia[:int(intro.n / FPS * sr)]
        game[o0:o0 + len(ia)] += ia * 0.32
    # Голоса.
    vo = np.zeros((n, 2), np.float32)
    for t, key in tl["voices"]:
        a = load_audio(voice_file(key))
        o0 = int(t * sr)
        vo[o0:o0 + len(a)] += a[:max(0, n - o0)] * 1.0
    if tl["mode"] == "youtube":
        outro = tl["segs"][-1]
        a = load_audio(voice_file("yt_outro"))
        o0 = int((outro.t0 + 0.45) * sr)
        vo[o0:o0 + len(a)] += a[:max(0, n - o0)]
    # Музыка: главы — свои стили; заставка — тихо (у неё свой звук).
    secs = [(0.0, tl["segs"][0].n / FPS, "hook")]
    for ci, t0 in tl["chapter_t"]:
        secs.append([t0, None, tl["chapters"][ci]["music"]])
    for k in range(1, len(secs)):
        nxt = secs[k + 1][0] if k + 1 < len(secs) else tl["segs"][-1].t0
        secs[k][1] = nxt
    outro = tl["segs"][-1]
    for sg in tl["segs"]:
        if sg.kind in END_MUSIC:
            # Особые сегменты: своя музыка или тишина; главе — конец до них.
            for k in range(len(secs)):
                if isinstance(secs[k], list) and secs[k][1] > sg.t0 >= secs[k][0]:
                    secs[k][1] = sg.t0
            secs.append([sg.t0, sg.t0 + sg.n / FPS, END_MUSIC[sg.kind]])
    secs.append((outro.t0, total, "outro"))
    music = SC.score([tuple(s) for s in secs], total).astype(np.float32)
    music = np.pad(music, ((0, n - len(music)), (0, 0)))
    # Ducking: музыка и игра тише под голосом.
    hop = sr // 100
    m = len(vo) // hop
    env = np.abs(vo[:m * hop]).max(axis=1).reshape(m, hop).max(axis=1)
    duck = np.clip(gaussian_filter1d(np.clip(env / 0.05, 0, 1), 8), 0, 1)
    duck = np.interp(np.arange(len(vo)) / hop, np.arange(m), duck)
    music *= (1 - 0.7 * duck)[:, None]
    game *= (1 - 0.45 * duck)[:, None]
    # Звуки.
    fx = np.zeros(n)
    for t, name, p in tl["sfx"]:
        if name == "whoosh":
            s = SC.sfx_whoosh(0.55, up=p.get("up", False), vol=p.get("vol", 0.45))
        elif name == "roll":
            s = SC.sfx_roll(p.get("dur", 0.45), 9 if p.get("dur", 0.45) < 0.8 else 16)
        elif name == "pop":
            s = SC.sfx_pop(0.32, p.get("f0", 800))
        elif name == "hit":
            s = SC.sfx_hit(p.get("vol", 0.6))
        elif name == "ding":
            s = SC.sfx_ding(0.3)
        elif name == "count":
            s = SC.sfx_count(0.55, p.get("m", 72))
        else:
            continue
        SC.add(fx, s, t)
    fx2 = np.stack([fx, fx], 1)
    if EXTRA_AUDIO is not None:
        EXTRA_AUDIO(tl, fx, sr)
        fx2 = np.stack([fx, fx], 1)
    mix = game * 0.9 + vo * 1.25 + music * 0.36 + fx2 * 0.6
    mix = mix[:int(total * sr)]
    # Громкость: голос — опора. Нормируем по 99,5-му перцентилю, пики — мягкий лимитер: колено 0,7,
    # потолок 0,84 (−1,5 дБ), чтобы после AAC межотсчётные пики не уходили выше 0 дБ.
    ref = np.percentile(np.abs(mix), 99.5)
    mix *= 0.6 / max(ref, 1e-6)
    peak = float(np.abs(mix).max())
    ax = np.abs(mix)
    over = ax > 0.7
    mix[over] = np.sign(mix[over]) * (0.7 + 0.14 * np.tanh((ax[over] - 0.7) / 0.14))
    mix *= 0.89    # −1 дБ: громкость около −14 LUFS (норма YouTube), true peak после AAC ниже 0 дБ
    # Отчёт по главам: RMS (дБ) голоса, музыки, игры, звуков.
    marks = [(0.0, "hook")] + ([(tl["segs"][1].t0, "intro")] if tl["mode"] == "youtube" else []) + [(t, tl["chapters"][ci]["key"]) for ci, t in tl["chapter_t"]] + [(tl["segs"][-1].t0, "outro")]
    g = 0.6 / max(ref, 1e-6)
    for k, (t0, name) in enumerate(marks):
        t1 = marks[k + 1][0] if k + 1 < len(marks) else total
        a, b = int(t0 * sr), int(t1 * sr)
        db = lambda x: round(20 * math.log10(np.sqrt(np.mean(x[a:b] ** 2)) * g + 1e-9), 1)
        print(f"  {name:8s} голос {db(vo * 1.25):6.1f}  музыка {db(music * 0.36):6.1f}  игра {db(game * 0.9):6.1f}"
              f"  звуки {db(fx2 * 0.6):6.1f}  смесь {round(20 * math.log10(np.sqrt(np.mean(mix[a:b] ** 2)) + 1e-9), 1)}")
    pcm = (np.clip(mix, -1, 1) * 32767).astype(np.int16)
    from scipy.io import wavfile
    wavfile.write(str(out_wav), sr, pcm)
    print(out_wav, round(total, 2), "с, пик", round(float(peak), 3))


# ------------------------------------------------------------------ ВЫВОД

def render(tl, i0, i1, out_path):
    r = Renderer(tl)
    W, H = r.W, r.H
    enc = subprocess.Popen([str(FF), "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
                            "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "veryfast", "-crf", "18",
                            "-pix_fmt", "yuv420p", "-r", str(FPS), str(out_path)], stdin=subprocess.PIPE)
    t_start = time.time()
    # Особым сегментам и концовке нужен последний кадр главы — прогреваем.
    first, _ = r.locate(i0)
    if first.kind not in ("raw", "intro"):
        prev = [sg for sg in tl["segs"] if (sg.kind == "raw" or sg.kind in LAST_SETTERS) and sg.i0 + sg.n <= i0][-1]
        r.frame(prev.i0 + prev.n - 1)
    for i in range(i0, i1):
        img = r.frame(i)
        enc.stdin.write(img.tobytes())
        if (i - i0) % 120 == 0:
            el = time.time() - t_start
            print(f"{out_path.name}: {i - i0}/{i1 - i0} кадров, {el:.0f} с", flush=True)
    enc.stdin.close()
    enc.wait()
    print("готово", out_path, round(time.time() - t_start), "с")


def name_of(mode):
    return PROJECT if mode == "youtube" else SHORTS_NAME


def main():
    args = sys.argv[1:]
    cmd = args[0] if args else "plan"
    mode = args[1] if len(args) > 1 and not args[1].startswith("--") else "youtube"
    OUT.mkdir(parents=True, exist_ok=True)
    tl = build(mode)
    if cmd == "plan":
        for sg in tl["segs"]:
            print(f"{sg.t0:7.2f}  {sg.n / FPS:6.2f} с  {sg.kind:5s} {sg.part}")
        print("всего", round(tl["total_n"] / FPS, 2), "с;", "главы:", [(round(t, 2)) for _, t in tl["chapter_t"]])
        for t, k in tl["voices"]:
            print(f"   {t:7.2f} {k}")
        return
    if cmd == "audio":
        audio(tl, OUT / f"{name_of(mode)}.wav")
        return
    if cmd == "video":
        part = None
        frm, to, out = None, None, None
        for k, a in enumerate(args):
            if a == "--part":
                part = [int(v) for v in args[k + 1].split("/")]
            if a == "--from":
                frm = float(args[k + 1])
            if a == "--to":
                to = float(args[k + 1])
            if a == "--out":
                out = OUT / args[k + 1]
        n = tl["total_n"]
        if part:
            # Куски по границам сегментов, примерно поровну.
            k, m = part
            edges = [round(n * q / m) for q in range(m + 1)]
            i0, i1 = edges[k - 1], edges[k]
            out = OUT / f"{name_of(mode)}_part{k}.mp4"
        else:
            i0 = int((frm or 0) * FPS)
            i1 = int((to or n / FPS) * FPS)
            out = out or OUT / f"{name_of(mode)}_probe.mp4"
        render(tl, i0, i1, out)
        return
    if cmd == "srt":
        # Субтитры по голосам (время выхода) и главы для описания.
        lines = dict(LINES())
        lines["yt_hook"] = HOOK_SAY
        fmt = lambda x: f"{int(x // 3600):02d}:{int(x % 3600 // 60):02d}:{int(x % 60):02d},{int(round(x % 1 * 1000)) % 1000:03d}"
        rows = []
        for k, (t, key) in enumerate(tl["voices"], 1):
            d = vdur(key)
            name = NAMES.get(SPEAKER.get(key, "tim"), ("",))[0].capitalize()
            rows.append(f"{k}\n{fmt(t + 0.1)} --> {fmt(t + d - 0.05)}\n{name}: {lines[key]}\n")
        if mode == "youtube":
            t = tl["segs"][-1].t0 + 0.45
            rows.append(f"{len(rows) + 1}\n{fmt(t)} --> {fmt(t + vdur('yt_outro') - 0.05)}\n"
                        f"{OUTRO_SAY}\n")
        out = OUT / f"{name_of(mode)}.ru.srt"
        out.write_text("\n".join(rows), encoding="utf-8")
        print(out)
        for ci, t0 in tl["chapter_t"]:
            ch = tl["chapters"][ci]
            print(f"{int(t0 // 60)}:{int(t0 % 60):02d} {fmt_hour(ch['hour']) if ch.get('hour') is not None else ''} {ch['title']}")
        print("концовка", round(tl["segs"][-1].t0, 2), "всего", round(tl["total_n"] / FPS, 2))
        return
    if cmd == "stills":
        # Отдельные кадры для проверки: stills youtube 10.5 34 59.6 … → motion/frames/, лист sheet_*.png
        ts = [float(a) for a in args[2:] if not a.startswith("--")]
        r = Renderer(tl)
        d = OUT / "frames"
        d.mkdir(exist_ok=True)
        ims = []
        for t in sorted(ts):
            sgt, _ = r.locate(int(t * FPS))
            if sgt.kind not in ("raw", "intro"):
                ml = [sg for sg in tl["segs"] if (sg.kind == "raw" or sg.kind in LAST_SETTERS)
                      and sg.i0 + sg.n <= int(t * FPS)][-1]
                if getattr(r, "_warm", None) != ml.i0:
                    r.frame(ml.i0 + ml.n - 1)
                    r._warm = ml.i0
            im = r.frame(int(t * FPS))
            im.save(d / f"{mode}_{t:07.2f}.png")
            ims.append(im)
            print(t, flush=True)
        w = 480 if mode == "youtube" else 270
        h = int(w * ims[0].height / ims[0].width)
        cols = 4 if mode == "youtube" else 6
        rows = (len(ims) + cols - 1) // cols
        sh = Image.new("RGB", (cols * w, rows * h))
        for k, im in enumerate(ims):
            sh.paste(im.resize((w, h)), ((k % cols) * w, (k // cols) * h))
        sh.save(d / f"sheet_{mode}.png")
        print(d / f"sheet_{mode}.png")
        return
    if cmd == "join":
        name = name_of(mode)
        parts = sorted(OUT.glob(f"{name}_part*.mp4"), key=lambda p: int(p.stem.split("part")[1]))
        lst = OUT / f"{name}_parts.txt"
        lst.write_text("".join(f"file '{p.as_posix()}'\n" for p in parts), encoding="utf-8")
        final = OUT / f"{name}.mp4"
        subprocess.run([str(FF), "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", str(lst),
                        "-i", str(OUT / f"{name}.wav"), "-map", "0:v", "-map", "1:a", "-c:v", "copy",
                        "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-movflags", "+faststart", str(final)],
                       check=True)
        print(final)


if __name__ == "__main__":
    main()
