"""Перемонтаж «Страж рассвета» по методике vizavi_motion (docs/video_dawn_guard_motion.md).

    python tools/video/dawn_motion.py track                     # где Страж в кадре (ореол)
    python tools/video/dawn_motion.py plan  [youtube|shorts]
    python tools/video/dawn_motion.py audio [youtube|shorts]
    python tools/video/dawn_motion.py video youtube --part 1/3
    python tools/video/dawn_motion.py stills youtube 12.5 40 …
    python tools/video/dawn_motion.py join  [youtube|shorts]

Движок — kosmo_motion.py (камера, типографика, звук): здесь только монтажный лист Стража,
его надписи (обход «из чего Страж», схема нейрона, будильник на рассвете) и особые сцены —
нырок в красное солнце и «Продолжение следует…».
"""
import json
import math
from pathlib import Path
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402
import kosmo_score as SC  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "dawn-guard"
TAKE = "d3"
PINK = (255, 170, 210)
SKY = (150, 200, 255)


# ------------------------------------------------------------------ ТРЕКЕР СТРАЖА

def halo(arr):
    """Центр ореола Стража: кольцо из 6–12 красных ламп (тёмных или горящих)."""
    r = arr[..., 0].astype(np.int16)
    g = arr[..., 1].astype(np.int16)
    b = arr[..., 2].astype(np.int16)
    dark = (r > 85) & (r < 175) & (g < 55) & (b < 55) & (r - g > 55)
    lit = (r > 180) & (g < 120) & (b < 90) & (r - g > 90)
    lab, _ = ndimage.label(dark | lit)
    blobs = []
    for i, sl in enumerate(ndimage.find_objects(lab), 1):
        h = sl[0].stop - sl[0].start
        w = sl[1].stop - sl[1].start
        area = int((lab[sl] == i).sum())
        if 12 <= area <= 260 and max(h, w) <= 2.2 * min(h, w) + 2:
            blobs.append(((sl[1].start + sl[1].stop) / 2, (sl[0].start + sl[0].stop) / 2))
    if len(blobs) < 6:
        return None
    pts = np.array(blobs)
    best = None
    for p in pts:
        d = np.hypot(*(pts - p).T)
        near = pts[d < 130]
        if len(near) >= 6:
            c = near.mean(axis=0)
            rad = np.hypot(*(near - c).T)
            # Кольцо: лампы примерно на одном радиусе.
            if rad.mean() > 18 and rad.std() < rad.mean() * 0.35:
                score = len(near)
                if best is None or score > best[0]:
                    best = (score, c, rad.mean())
    if best is None:
        return None
    return [round(float(best[1][0]), 1), round(float(best[1][1]), 1), round(float(best[2]), 1)]


def track():
    src = VID / "raw" / f"{TAKE}.avi"
    out = VID / "motion" / f"halo_{TAKE}.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    step = 3
    proc = subprocess.Popen([str(E.FF), "-v", "error", "-i", str(src), "-vf", f"select='not(mod(n\\,{step}))'",
                             "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                            stdout=subprocess.PIPE)
    res = {}
    n = 0
    while True:
        buf = proc.stdout.read(E.SW * E.SH * 3)
        if len(buf) < E.SW * E.SH * 3:
            break
        arr = np.frombuffer(buf, np.uint8).reshape(E.SH, E.SW, 3)
        res[n * step] = halo(arr)
        n += 1
        if n % 300 == 0:
            print(n * step, flush=True)
    proc.wait()
    out.write_text(json.dumps({"step": step, "frames": res}), encoding="utf-8")
    print(out, sum(1 for v in res.values() if v), "из", len(res))


def load_halo():
    """Сглаженный центр ореола по кадрам записи (NaN — не виден) — «трекер» для камеры."""
    d = json.loads((VID / "motion" / f"halo_{TAKE}.json").read_text(encoding="utf-8"))
    n = int(E.MARKS["marks"][-1][1]) + 400
    ks = np.array(sorted(int(k) for k in d["frames"]))
    xs = np.full(len(ks), np.nan)
    ys = np.full(len(ks), np.nan)
    for i, k in enumerate(ks):
        v = d["frames"][str(k)]
        if v:
            xs[i], ys[i] = v[0], v[1]
    out = []
    for arr in (xs, ys):
        med = arr.copy()
        for i in range(len(arr)):
            w = arr[max(0, i - 6):i + 7]
            w = w[~np.isnan(w)]
            med[i] = np.median(w) if len(w) >= 4 else np.nan
        ok = ~np.isnan(med)
        full = np.full(n, np.nan)
        if ok.sum() > 1:
            v = np.interp(np.arange(n), ks[ok], med[ok])
            valid = np.interp(np.arange(n), ks, ok.astype(float)) > 0.5
            # Скачки камеры игры (склейки) не размываем: сглаживание — короткое.
            from scipy.ndimage import gaussian_filter1d
            v = gaussian_filter1d(v, 4)
            v[~valid] = np.nan
            full[:] = v
        out.append(full)
    return out[0], out[1]


# ------------------------------------------------------------------ МОНТАЖНЫЙ ЛИСТ

K = E.K
G = (0, 0)   # ключ «на Страже»: смещение от центра ореола


def T(dx, dy):
    return (dx, dy)


CHAPTERS = [
    {"key": "evening", "hour": 19.0, "title": "СТРАЖ РАССВЕТА", "sub": "вечер · лаборатория у лагеря",
     "music": "morning", "clips": [
        {"a": 955, "b": 1160, "cam": [K(955, 1.3, 790, 230), K(1030, 1.3, 760, 290), K(1120, 1.75, 660, 600),
                                      K(1160, 1.8, 660, 610)]},
        {"a": 1160, "b": 1591, "cam": [K(1160, 1.45, 660, 520), K(1180, 1.6, 760, 540), K(1320, 1.6, 700, 430),
                                       K(1370, 1.75, 600, 410), K(1591, 1.6, 640, 420)]},
        {"a": 1591, "b": 1843, "speed": [(1591, 1843, 2.2)], "fast": True, "fast_label": "стройка ×2",
         "cam": [K(1591, 1.4, 660, 420), K(1843, 1.35, 700, 425)]}]},
    {"key": "parts", "hour": 19.5, "title": "ИЗ ЧЕГО СТРАЖ", "sub": "логика на лучах", "music": "lunch", "clips": [
        {"a": 1843, "b": 2263, "cam": [K(1843, 1.35, track=T(-90, -10)), K(1890, 1.4, track=T(-110, -10)),
                                       K(1949, 2.3, track=T(58, -22)), K(1995, 2.3, track=T(58, -22)),
                                       K(2005, 2.3, track=T(3, -100)), K(2045, 2.3, track=T(3, -100)),
                                       K(2054, 2.5, track=G), K(2100, 2.5, track=G),
                                       K(2109, 2.1, track=T(-182, 3)), K(2160, 2.1, track=T(-182, 3)),
                                       K(2170, 1.9, track=T(-375, 30)), K(2205, 1.9, track=T(-375, 30)),
                                       K(2263, 1.35, track=T(-60, -10))]},
        {"a": 2263, "b": 2915, "cam": [K(2263, 1.3, track=T(330, -20)), K(2290, 1.22, track=T(360, -30)),
                                       K(2505, 1.22, track=T(360, -30)), K(2531, 1.55, track=T(130, 0)),
                                       K(2640, 1.55, track=T(130, 0)), K(2665, 1.55, track=T(-40, -10)),
                                       K(2915, 1.5, track=T(0, -10))]}]},
    {"key": "night", "hour": 22.0, "clock_to": 23.5, "title": "НОЧЬ", "sub": "будильник на 06:00", "music": "night",
     "clips": [
        {"a": 2915, "b": 3259, "cam": [K(2915, 1.55, track=T(-30, -20)), K(3100, 1.55, track=T(-30, -20)),
                                       K(3130, 1.5, track=T(-200, -30)), K(3259, 1.5, track=T(-200, -30))]},
        {"a": 3259, "b": 3580, "speed": [(3350, 3580, 2.0)], "fast": True,
         "cam": [K(3259, 1.5, 420, 360), K(3344, 1.4, 500, 330), K(3420, 1.3, 700, 280), K(3580, 1.2, 800, 250)]},
        {"a": 3580, "b": 4015, "cam": [K(3580, 1.5, track=T(-150, -20)), K(3800, 1.5, track=T(-150, -20)),
                                       K(3840, 1.3, track=T(80, -30)), K(4015, 1.25, track=T(80, -40))]}]},
    {"key": "dawn", "hour": 6.0, "clock_to": 6.1, "title": "РАССВЕТ", "sub": "датчик видит день", "music": "gondola",
     "clips": [
        {"a": 4015, "b": 4348, "speed": [(4035, 4330, 2.0)], "fast": True, "fast_label": "рассвет ×2",
         "cam": [K(4015, 1.15, track=T(0, -220)), K(4200, 1.2, track=T(0, -170)), K(4348, 1.3, track=T(0, -120))]},
        {"a": 4348, "b": 4895, "cam": [K(4348, 1.5, track=T(0, -20)), K(4430, 1.5, track=T(0, -20)),
                                       K(4452, 2.3, track=T(0, -40)), K(4560, 2.0, track=T(0, -40)),
                                       K(4615, 1.6, track=T(150, -20)), K(4780, 1.6, track=T(150, -20)),
                                       K(4805, 1.9, track=T(0, -70)), K(4895, 1.7, track=T(0, -70))]}]},
    {"key": "island", "hour": 6.5, "title": "НА ОСТРОВ", "sub": "красная гондола", "music": "descent", "clips": [
        {"a": 4895, "b": 5455, "speed": [(4905, 5195, 1.6)], "fast": True, "fast_label": "×1,5",
         "cam": [K(4895, 1.3, 640, 380), K(5195, 1.4, 640, 350), K(5300, 1.3, 680, 300), K(5455, 1.25, 700, 280)]},
        {"a": 5455, "b": 5947, "cam": [K(5455, 1.3, 700, 360), K(5490, 1.6, 650, 360), K(5565, 1.6, 650, 360),
                                       K(5585, 1.6, 560, 360), K(5750, 1.6, 560, 360), K(5775, 1.6, 800, 360),
                                       K(5947, 1.4, 700, 380)]}]},
    {"key": "road", "hour": 7.0, "title": "ЗВЁЗДНАЯ ДОРОГА", "sub": "телескоп Звёздочки", "music": "lunch", "clips": [
        {"a": 5947, "b": 6700, "cam": [K(5947, 1.35, 640, 290), K(6200, 1.45, 640, 275), K(6230, 1.5, 640, 270),
                                       K(6700, 1.75, 650, 262)]}]},
]

SHORTS = [
    {"key": "evening", "hour": 19.0, "title": "СТРАЖ РАССВЕТА", "music": "morning", "clips": [
        {"a": 1352, "b": 1585, "cam": [K(1352, 1.35, 600, 420), K(1585, 1.35, 620, 420)]},
        {"a": 1591, "b": 1843, "speed": [(1591, 1843, 3.0)], "fast": True, "fast_label": "×3",
         "cam": [K(1591, 1.2, 660, 420), K(1843, 1.2, 700, 425)]}]},
    {"key": "parts", "hour": 19.5, "title": "ИЗ ЧЕГО СТРАЖ", "music": "lunch", "clips": [
        {"a": 1878, "b": 2215, "cam": [K(1878, 1.2, track=T(-60, -10)), K(1949, 2.0, track=T(58, -22)),
                                       K(1995, 2.0, track=T(58, -22)), K(2005, 2.0, track=T(3, -100)),
                                       K(2045, 2.0, track=T(3, -100)), K(2054, 2.2, track=G),
                                       K(2100, 2.2, track=G), K(2109, 1.8, track=T(-182, 3)),
                                       K(2160, 1.8, track=T(-182, 3)), K(2170, 1.7, track=T(-375, 30)),
                                       K(2215, 1.7, track=T(-375, 30))]},
        {"a": 2270, "b": 2645, "cam": [K(2270, 1.1, track=T(60, -20)), K(2505, 1.1, track=T(60, -20)),
                                       K(2531, 1.3, track=T(130, 0)), K(2645, 1.3, track=T(130, 0))]}]},
    {"key": "night", "hour": 22.0, "clock_to": 23.5, "title": "НОЧЬ", "music": "night", "clips": [
        {"a": 3598, "b": 4000, "speed": [(3830, 4000, 1.0)],
         "cam": [K(3598, 1.3, track=T(-150, -20)), K(3800, 1.3, track=T(-150, -20)),
                 K(3840, 1.15, track=T(100, -30)), K(4000, 1.15, track=T(100, -40))]}]},
    {"key": "dawn", "hour": 6.0, "clock_to": 6.1, "title": "РАССВЕТ", "music": "gondola", "clips": [
        {"a": 4030, "b": 4340, "speed": [(4030, 4340, 3.0)], "fast": True, "fast_label": "×3",
         "cam": [K(4030, 1.0, track=T(0, -200)), K(4340, 1.15, track=T(0, -120))]},
        {"a": 4425, "b": 4885, "cam": [K(4425, 1.4, track=T(0, -20)), K(4452, 1.9, track=T(0, -40)),
                                       K(4560, 1.7, track=T(0, -40)), K(4615, 1.35, track=T(150, -20)),
                                       K(4780, 1.35, track=T(150, -20)), K(4805, 1.6, track=T(0, -70)),
                                       K(4885, 1.5, track=T(0, -70))]}]},
    {"key": "island", "hour": 6.5, "title": "НА ОСТРОВ", "music": "descent", "clips": [
        {"a": 5205, "b": 5345, "cam": [K(5205, 1.3, 640, 350), K(5345, 1.2, 690, 300)]},
        {"a": 5570, "b": 5752, "cam": [K(5570, 1.35, 560, 360), K(5752, 1.35, 560, 360)]}]},
    {"key": "road", "hour": 7.0, "title": "ЗВЁЗДНАЯ ДОРОГА", "music": "lunch", "clips": [
        {"a": 6208, "b": 6668, "cam": [K(6208, 1.1, 640, 290), K(6668, 1.3, 650, 270)]}]},
]

HOOK = {"a": 4400, "b": 4520, "cam": [K(4400, 1.9, track=T(0, -40)), K(4445, 2.2, track=T(0, -45)),
                                      K(4520, 2.4, track=T(0, -50))], "shake": [(4440, 4520, 5.0)]}

SPEAKER = {}
for _k, _f in json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))["vo"]:
    SPEAKER[_k] = {"n": "nar", "t": "tim", "k": "kir", "z": "zv", "g": "guard"}[_k[0]]
SPEAKER["yt_hook"] = "guard"
SPEAKER.update({"z04": "zv", "k06": "kir", "z05": "zv", "t09": "tim"})

# Слова внутри реплик (секунды от начала файла; по огибающей голоса).
WORD = {"n02": {"eyes": 2.2, "ant": 4.08, "head": 5.71, "voice": 7.53, "hands": 9.57},
        "t02": {"dawn": 2.43, "alarm": 3.57, "weight": 4.9, "thr": 6.59},
        "t03": {"silent": 2.93, "sleep": 6.48},
        "g01": {"morning": 2.97}, "t06": {"door": 4.58},
        "z02": {"murra": 0.16, "snow": 3.42, "shroom": 3.9, "city": 4.91, "mount": 6.33},
        "z03": {"hell": 2.21}, "k05": {"go": 0.19}, "t05": {"on": 0.17}, "n04": {"sleep": 1.1}}


def dawn_events(tl, at, add, sfx, chs):
    yt = tl["mode"] == "youtube"
    # Герои при первом появлении (облачко Кира — над ним).
    if yt:
        add(at("k01", off=0.3), 3.6, "tags", pts=[("КИР", 797, 560, E.YEL), ("ТИМ · всегда просыпает", 581, 560, E.LILAC)])
    # Обход Стража: часть — подпись снизу и кольцо вокруг неё в кадре.
    parts = [("eyes", "ГЛАЗА", "датчик «ДЕНЬ»", (58, -22), 1), ("ant", "АНТЕННА", "будильник", (3, -100), 2),
             ("head", "ГОЛОВА", "чип «Нейрон»", (0, 0), 3), ("voice", "ГОЛОС", "мяу-пианино", (-182, 3), 4),
             ("hands", "РУКИ", "дверь на луче", (-375, 30), 5)]
    for k, (w, big, small, off, num) in enumerate(parts):
        t = at("n02", w, -0.1)
        nxt = at("n02", parts[k + 1][0], -0.15) if k + 1 < len(parts) else (at("n02") or 0) + 11.2
        add(t, (nxt - t) if t is not None else 0, "part", big=big, small=small, off=off, num=num)
        if t is not None:
            sfx.append((t, "pop", {"f0": 700 + 60 * k}))
    # Схема нейрона: входы, веса, порог; потом «оба горят — проснётся», «будильник выключен — молчит».
    t0 = at("t02")
    if t0 is not None:
        k02 = at("k02")
        t03 = at("t03")
        end = (t03 + 8.0) if t03 is not None else t0 + 14
        ph = [(t0 + 0.1, "box"), (at("t02", "dawn", -0.05), "in1"), (at("t02", "alarm", -0.05), "in2"),
              (at("t02", "weight", -0.05), "w"), (at("t02", "thr", -0.05), "thr")]
        if k02 is not None:
            ph.append((k02 + 0.3, "both"))
        if t03 is not None:
            ph.append((at("t03", "silent", -0.1), "day_only"))
        add(t0 + 0.1, end - t0 - 0.1, "neuron", phases=ph)
        for tt, name in ph[1:]:
            if tt is not None:
                sfx.append((tt, "pop", {"f0": 900}))
    # Ночь: будильник включён, «з-з-з» над спящим Тимом.
    add(at("t05", "on", 0.0), 2.4, "callout", text="БУДИЛЬНИК: ВКЛ", color=E.GREEN, row=0, icon=None)
    add(at("n04", "sleep", 0.0), 5.5, "zzz", off=(215, 75))
    # Рассвет: будильник звенит, схема «1 + 1 = 2», «доброе утро!».
    g01 = at("g01")
    if g01 is not None:
        add(g01 - 0.2, 3.2, "ring")
        add(g01 + 0.2, 3.4, "neuron", phases=[(g01 + 0.2, "box"), (g01 + 0.2, "in1"), (g01 + 0.2, "in2"),
                                               (g01 + 0.2, "w"), (g01 + 0.2, "thr"), (g01 + 0.5, "both")])
        add(at("g01", "morning", -0.05), 1.8, "shout", lines=["ДОБРОЕ УТРО!"], y=0.18, color=E.YEL)
        for k in range(3):
            sfx.append((g01 - 0.2 + k * 0.5, "count", {"m": [72, 76, 79][k]}))
    add(at("t06", "door", -0.05), 2.0, "callout", text="ДВЕРЬ ОТКРЫТА", color=E.YEL, row=0, icon=None)
    # Звёздная дорога: миры по очереди, Адский край — красным.
    worlds = [("murra", "МУРРА", (150, 220, 120)), ("snow", "СНЕГ", (220, 236, 255)),
              ("shroom", "ГРИБНОЙ ЛЕС", (200, 160, 240)), ("city", "ГОРОД", (250, 210, 160)),
              ("mount", "ГОРЫ", (180, 186, 200))]
    z2 = at("z02")
    for i, (w, txt, col) in enumerate(worlds):
        t = at("z02", w, -0.05)
        if t is not None:
            add(t, z2 + 7.7 - t, "callout", text=txt, color=col, row=i, icon=None)
    add(at("z03", "hell", -0.05), 3.0, "shout", lines=["АДСКИЙ КРАЙ"], y=0.12, color=E.ORANGE)
    add(at("k05", "go", 0.0), 1.6, "shout", lines=["ДОЛЕТИМ!"], y=0.14, small=True)
    portal_events(tl, at, add, sfx)


# ------------------------------------------------------------------ НАДПИСИ СТРАЖА

def anchor(r, off):
    """Точка у Стража (смещение от ореола) на текущем кадре записи; None — не виден."""
    p = E.tracked(getattr(r, "cur_s", 0))
    if p is None:
        return None
    return p[0] + off[0], p[1] + off[1]


def ev_part(self, img, lt, dur, p, cam, rect):
    x0, y0, rw, rh = rect
    e = E.ease_out_back(lt / 0.35, 2.0)
    out = E.ease_in((lt - (dur - 0.25)) / 0.25)
    big = rw > 1200
    # Кольцо вокруг детали в кадре.
    a = anchor(self, p["off"])
    if a is not None and cam is not None:
        x, y = self.proj(cam, a[0], a[1], rect)
        rad = (62 if big else 54) * (1.6 - 0.6 * e)
        d = ImageDraw.Draw(img)
        for k in range(3):
            rr = rad + k * 2
            d.ellipse((x - rr, y - rr, x + rr, y + rr), outline=E.YEL if k == 1 else E.INK, width=3)
        # Номер детали — на кольце.
        badge = E.pill(str(p["num"]), "black", 34, E.INK, E.YEL, padx=12, pady=4)
        E.place(img, badge, x + rad * 0.75, y - rad * 0.75, scale=0.5 + 0.5 * e, alpha=1 - out)
    # Подпись снизу: «ГЛАЗА · датчик «ДЕНЬ»».
    key = ("partlab", p["big"], p["small"], big)
    if key not in E._txt:
        t1 = E.text_img(p["big"], "black", 76 if big else 64, E.YEL, 9, shadow=5)
        t2 = E.text_img(p["small"], "bahn", 54 if big else 46, E.SNOWC, stroke=6, wdth=86, shadow=4)
        w = t1.width + 30 + t2.width + 56
        hh = max(t1.height, t2.height) + 16
        im = Image.new("RGBA", (w, hh), (0, 0, 0, 0))
        ImageDraw.Draw(im).rounded_rectangle((0, 4, w - 1, hh - 4), radius=(hh - 8) // 2, fill=E.INK + (225,),
                                             outline=E.YEL + (255,), width=3)
        im.alpha_composite(t1, (28, (hh - t1.height) // 2))
        im.alpha_composite(t2, (28 + t1.width + 30, (hh - t2.height) // 2 + 6))
        E._txt[key] = im
    lab = E._txt[key]
    if not big and lab.width > rw - 60:
        sc = (rw - 60) / lab.width
    else:
        sc = 1.0
    E.place(img, lab, x0 + rw / 2 + 120 * (1 - e), y0 + rh - (90 if big else 80), scale=sc, alpha=min(1, lt / 0.15) * (1 - out))


def ev_neuron(self, img, lt, dur, p, cam, rect):
    """Схема нейрона: два входа со своими весами → Σ → порог → «проснуться» или «молчит»."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    t = lt + 0.0
    now = self._ev_t
    state = set()
    last_mode = None
    for tt, name in sorted([ph for ph in p["phases"] if ph[0] is not None]):
        if now >= tt:
            state.add(name)
            if name in ("both", "day_only"):
                last_mode = name
    # Важна последняя фаза: «оба горят» сменяется «будильник выключен — молчит».
    state.discard("both")
    state.discard("day_only")
    if last_mode:
        state.add(last_mode)
    a_in = E.ease_out(t / 0.35)
    out = E.ease_in((lt - (dur - 0.35)) / 0.35)
    W_, H_ = (620, 300) if big else (560, 280)
    pan = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    d = ImageDraw.Draw(pan)
    d.rounded_rectangle((0, 0, W_ - 1, H_ - 1), radius=26, fill=E.INK + (215,), outline=(255, 255, 255, 90), width=3)
    both = "both" in state
    day_only = "day_only" in state and not both
    lit1 = both or day_only
    lit2 = both
    cxs, cys = W_ * 0.62, H_ * 0.5
    # Входы.
    for k, (name, key, lit, yy) in enumerate([("РАССВЕТ", "in1", lit1, H_ * 0.3), ("БУДИЛЬНИК", "in2", lit2, H_ * 0.7)]):
        if key not in state:
            continue
        col = E.YEL if lit else (110, 118, 140)
        d.ellipse((24, yy - 16, 56, yy + 16), fill=col, outline=E.SNOWC if lit else (80, 86, 100), width=3)
        tx = E.text_img(name, "bahn", 34, E.SNOWC if lit else (150, 156, 175), wdth=86)
        pan.alpha_composite(tx, (66, int(yy - tx.height / 2)))
        d.line((66 + tx.width + 8, yy, cxs - 52, cys + (yy - cys) * 0.3), fill=col, width=5)
        if "w" in state:
            wt = E.pill("×1", "black", 26, E.INK, E.YEL if lit else (150, 156, 175), padx=10, pady=2)
            pan.alpha_composite(wt, (int(66 + tx.width + 14), int(yy - wt.height - 6)))
    # Σ и порог.
    sumv = (1 if lit1 else 0) + (1 if lit2 else 0)
    fire = both
    ring = (120, 220, 120) if fire else ((232, 72, 58) if day_only else (200, 206, 220))
    d.ellipse((cxs - 50, cys - 50, cxs + 50, cys + 50), fill=(40, 48, 66), outline=ring, width=6)
    sig = E.text_img("Σ" if not (both or day_only) else str(sumv), "black", 56, E.SNOWC)
    pan.alpha_composite(sig, (int(cxs - sig.width / 2), int(cys - sig.height / 2)))
    if "thr" in state:
        th = E.pill("порог 2", "bahn", 28, E.INK, E.LILAC, padx=12, pady=2)
        pan.alpha_composite(th, (int(cxs - th.width / 2), int(cys + 56)))
    # Выход.
    if both or day_only:
        res = E.pill("ПРОСНУТЬСЯ!" if both else "МОЛЧИТ", "black", 30, E.INK if both else E.SNOWC,
                     E.GREEN if both else (90, 96, 112), padx=14, pady=6)
        d.line((cxs + 52, cys, W_ - 24 - res.width + 4, cys), fill=ring, width=5)
        pan.alpha_composite(res, (int(W_ - 18 - res.width), int(cys - res.height / 2)))
    xx = x0 + (40 + W_ / 2 if big else rw / 2)
    yy = y0 + (rh - 70 - H_ / 2 if big else 70 + H_ / 2)
    E.place(img, pan, xx - 60 * (1 - a_in), yy, alpha=a_in * (1 - out))


def ev_zzz(self, img, lt, dur, p, cam, rect):
    a = anchor(self, p["off"])
    if a is None or cam is None:
        return
    x, y = self.proj(cam, a[0], a[1], rect)
    out = E.ease_in((lt - (dur - 0.4)) / 0.4)
    for k in range(3):
        ph = (lt * 0.6 + k / 3.0) % 1.0
        z = E.text_img("z", "black", 40 + 14 * k, E.SNOWC, 6, shadow=3)
        E.place(img, z, x + 30 * ph + 8 * math.sin(ph * 6 + k), y - 40 - 120 * ph,
                alpha=math.sin(math.pi * ph) * (1 - out) * min(1, lt / 0.4))


def ev_ring(self, img, lt, dur, p, cam, rect):
    # Свет рассвета на стыке: тёплая вспышка, пока звенит будильник.
    a = max(0.0, 1 - lt / 1.2) * 0.35
    if a > 0.01:
        glow = Image.new("RGB", img.size, (255, 214, 150))
        img.paste(Image.blend(img, glow, a), (0, 0))


# ------------------------------------------------------------------ НЫРОК И КАРТОЧКА

def _red_spot(im):
    a = np.asarray(im).astype(int)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    mask = (r > 190) & (g > 50) & (g < 130) & (b < 100)
    ys, xs = np.nonzero(mask)
    if len(xs) < 30:
        return im.width * 0.68, im.height * 0.5
    mx, my = np.median(xs), np.median(ys)
    keep = (np.abs(xs - mx) < im.width * 0.06) & (np.abs(ys - my) < im.width * 0.06)
    return float(xs[keep].mean()), float(ys[keep].mean())


def _dive_img(still, t_zoom, u_flash, size):
    W, H = size
    if u_flash is None:
        t = t_zoom
        e = t * t * (3 - 2 * t)
        tx, ty = _red_spot(still) if not hasattr(still, "_spot") else still._spot
        z = 1.0 + 15.0 * (t ** 2.2)
        cx = W / 2 + (tx - W / 2) * min(1.0, e * 1.4)
        cy = H / 2 + (ty - H / 2) * min(1.0, e * 1.4)
        cw, ch = W / z, H / z
        box = (cx - cw / 2, cy - ch / 2, cx + cw / 2, cy + ch / 2)
        box = (max(0, box[0]), max(0, box[1]), min(W, box[2]), min(H, box[3]))
        fr = still.resize((W, H), Image.NEAREST, box=box)
        heat = Image.new("RGB", (W, H), (255, int(110 + 60 * t), 40))
        return Image.blend(fr, heat, 0.55 * t ** 1.5)
    # Вспышка: белое, потом пиксельный огненный шар, гаснет в красное.
    lw, lh = W // 6, H // 6
    yy, xx = np.mgrid[0:lh, 0:lw]
    ang = np.arctan2(yy - lh / 2, xx - lw / 2)
    dist = np.hypot(xx - lw / 2, (yy - lh / 2) * 1.05)
    ramp = np.array([[255, 255, 240], [255, 236, 150], [255, 180, 60], [240, 96, 30], [150, 34, 18], [40, 8, 6]], float)
    u = u_flash
    rad = min(lw, lh) * (0.75 - 0.45 * u) * 1.4
    flick = 3.0 * np.sin(ang * 7 + u * 30) + 2.0 * np.sin(ang * 13 - u * 40)
    q = np.clip((dist - flick) / max(1.0, rad), 0.0, 1.4) / 1.4 * (len(ramp) - 1)
    q = np.clip(q + u * 2.2, 0, len(ramp) - 1)
    lo = np.floor(q).astype(int)
    hi = np.minimum(lo + 1, len(ramp) - 1)
    f = (q - lo)[..., None]
    rgb = ramp[lo] * (1 - f) + ramp[hi] * f
    rgb *= (1.0 - u ** 1.6)
    rgb[..., 1] *= 1.0 - 0.45 * u
    rgb[..., 2] *= 1.0 - 0.8 * u
    return Image.fromarray(rgb.astype(np.uint8)).resize((W, H), Image.NEAREST)


DIVE_ZOOM = 2.6
DIVE_FLASH = 1.3


def dive_frame(r, sg, j, size):
    v = size[0] < size[1]
    if not hasattr(r, "_dive_still"):
        if v:
            still = getattr(r, "last_fg", None) or Image.new("RGB", (1080, 1350), (20, 10, 10))
        else:
            still = r.last_main or Image.new("RGB", size, (20, 10, 10))
        r._dive_still = still.copy()
        r._dive_still._spot = _red_spot(r._dive_still)
        if v:
            r._dive_bg = getattr(r, "last_bg", None) or Image.new("RGB", size, E.INK)
    t = j / E.FPS
    st = r._dive_still
    n_white = 0.3
    if t < DIVE_ZOOM:
        fr = _dive_img(st, t / DIVE_ZOOM, None, st.size)
    elif t < DIVE_ZOOM + n_white:
        last = _dive_img(st, 1.0, None, st.size)
        fr = Image.blend(last, Image.new("RGB", st.size, (255, 244, 220)), (t - DIVE_ZOOM) / n_white)
    else:
        u = min(1.0, max(0.0, (t - DIVE_ZOOM - n_white) / max(0.1, DIVE_FLASH - n_white)))
        fr = _dive_img(st, 1.0, u, st.size)
    if not v:
        return fr
    canvas = r._dive_bg.copy()
    red = Image.new("RGB", size, (120, 30, 20))
    canvas = Image.blend(canvas, red, min(1.0, t / DIVE_ZOOM) * 0.5)
    r._window(canvas, fr, (0, 300, 1080, 1350))
    return canvas


CARD_TEXT = "ПРОДОЛЖЕНИЕ СЛЕДУЕТ…"


def card_frame(r, sg, j, size):
    W, H = size
    t = j / E.FPS
    dur = sg.n / E.FPS
    v = W < H
    if not hasattr(r, "_card_bg") or r._card_bg.size != size:
        yy = np.linspace(0, 1, H)[:, None, None]
        top = np.array([40, 8, 10], float)
        bot = np.array([8, 4, 8], float)
        g = (top * (1 - yy) + bot * yy) * np.ones((1, W, 1))
        r._card_bg = Image.fromarray(g.astype(np.uint8))
        rng = np.random.default_rng(5)
        r._embers = [(rng.uniform(0, 1), rng.uniform(0, 1), rng.uniform(0.05, 0.16), rng.uniform(2, 6)) for _ in range(40)]
    img = r._card_bg.copy()
    d = ImageDraw.Draw(img)
    # Искры поднимаются вверх.
    for (ex, ey, sp, sz) in r._embers:
        y = ((ey - sp * t) % 1.0) * H
        x = ex * W + 10 * math.sin(t * 2 + ex * 20)
        c = (255, int(150 + 80 * ex), 60)
        d.rectangle((x, y, x + sz, y + sz), fill=c)
    words = CARD_TEXT.split() if v else [CARD_TEXT]
    size_ = 92 if not v else 88
    k = 0
    for li, line in enumerate(words):
        ls = E.letters(line, "black", size_, E.YEL, 9)
        for im, dx in ls:
            st = 0.3 + k * 0.05
            k += 1
            e = E.ease_out((t - st) / 0.5)
            if t < st:
                continue
            fade = 1 - E.ease_in((t - (dur - 0.8)) / 0.8)
            E.place(img, im, W / 2 + dx, H / 2 + (li - (len(words) - 1) / 2) * size_ * 1.15 + 30 * (1 - e),
                    alpha=min(1, (t - st) / 0.25) * fade)
    return img


def dive_audio(tl, fx, sr):
    """Гул нарастает к вспышке, во вспышке — удар (как в dawn_edit)."""
    for sg in tl["segs"]:
        if sg.kind != "dive":
            continue
        nz = int(DIVE_ZOOM * sr)
        rng = np.random.default_rng(7)
        noise = rng.standard_normal(nz + int(DIVE_FLASH * sr) + sr)
        kern = np.ones(60) / 60.0
        rumble = np.convolve(noise, kern, mode="same")[:nz] * np.linspace(0.0, 1.0, nz) ** 2 * 1.6
        tt = np.arange(nz) / sr
        rumble += 0.25 * np.sin(2 * np.pi * (60 + 140 * tt / DIVE_ZOOM) * tt) * (tt / DIVE_ZOOM) ** 2
        nb = int((DIVE_FLASH + 0.8) * sr)
        tb = np.arange(nb) / sr
        boom = (0.9 * np.sin(2 * np.pi * 48 * tb) + 0.6 * np.convolve(noise[:nb], kern, mode="same")) * np.exp(-tb * 3.2)
        a = np.concatenate([rumble, boom])
        a = a / max(1e-6, np.abs(a).max()) * 0.9
        SC.add(fx, a, sg.t0)


# ------------------------------------------------------------------ ВЫБОР ПУТИ (новые реплики)

# Сцена из референса, которой не было в первой версии: две арки в зелёной стене — вверх, к
# звёздам, или вниз, в пещеры; «там не холодно?» — «только на мгновение» — «тогда вверх!».
NEW_LINES = {
    "z04": ("zv", "Дорога ведёт вверх, к звёздам, или вниз, в глубокие пещеры. Выбирайте!"),
    "k06": ("kir", "А у звёзд там не холодно?"),
    "z05": ("zv", "Только на мгновение."),
    "t09": ("tim", "Тогда — вверх! К красному солнцу!"),
}
TTS_VOICES = {
    "zv": {"voice_id": "Russian_HandsomeChildhoodFriend", "speed": 1.0, "pitch": 0},
    "kir": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0},
    "tim": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
}


def tts():
    """Озвучка новых реплик (MiniMax, ключ — MINIMAX_API_KEY). Готовые файлы не трогает."""
    import physics_tts as PT
    key = None
    for name, (who, text) in NEW_LINES.items():
        out = VID / "voice" / f"{name}.mp3"
        if out.exists():
            continue
        key = key or PT.api_key()
        out.write_bytes(PT.synth(text, TTS_VOICES[who], key))
        print("[tts]", name, out.stat().st_size, flush=True)


# Сцена выбора: тайминги от начала сегмента (по огибающим новых реплик).
PORTAL_VO = [("z04", 0.4), ("k06", 9.1), ("z05", 10.8), ("t09", 12.6)]
PORTAL_LEN = 14.2
P_UP, P_DOWN, P_CHOOSE = 0.4 + 1.0, 0.4 + 3.3, 0.4 + 7.3    # «вверх», «вниз», «выбирайте»
P_PUSH = 12.9                                                # «Тогда — вверх!» — влёт в левую арку


def portal_voices(tl):
    out = []
    for sg in tl["segs"]:
        if sg.kind == "portal":
            out += [(sg.t0 + off, key) for key, off in PORTAL_VO]
    return out


def _arch_mask(w, h):
    m = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(m)
    d.ellipse((0, 0, w - 1, w - 1), fill=255)
    d.rectangle((0, w // 2, w - 1, h - 1), fill=255)
    return m


def _portal_assets(r, size):
    """Стена из зелёной обшивки лаборатории и две арки: звёздная дорога и пещеры с лавой."""
    W, H = size
    key = ("portal", size)
    if getattr(r, "_portal_key", None) == key:
        return r._portal
    tex = Image.fromarray(r.reader.get(2000)).crop((420, 240, 700, 360))
    tex = tex.resize((tex.width * 3, tex.height * 3), Image.NEAREST)
    wall = Image.new("RGB", (W, H))
    for y in range(0, H, tex.height):
        for x in range(0, W, tex.width):
            wall.paste(tex, (x, y))
    # Виньетка: стена темнее к краям — свет из арок.
    yy, xx = np.mgrid[0:H, 0:W]
    vig = 1 - 0.55 * np.clip(np.hypot((xx - W / 2) / (W * 0.6), (yy - H / 2) / (H * 0.7)), 0, 1) ** 1.6
    wall = Image.fromarray((np.asarray(wall).astype(np.float32) * vig[..., None]).astype(np.uint8))
    aw = int(W * (0.24 if W > H else 0.30))
    ah = int(aw * 1.45)
    ax = [W * 0.33, W * 0.67] if W > H else [W * 0.27, W * 0.73]
    ay = H * (0.47 if W > H else 0.45)
    mask = _arch_mask(aw, ah)
    # Левая арка: звёздная дорога из окуляра телескопа (до красного солнца).
    tele = Image.fromarray(r.reader.get(6690)).crop((392, 0, 888, 496))
    sc = max(aw / tele.width, ah / tele.height) * 1.25
    left = tele.resize((int(tele.width * sc), int(tele.height * sc)), Image.NEAREST)
    # Правая арка: вниз — красная дорога в пещеры с лавой.
    right = Image.new("RGB", (aw, ah))
    g = np.linspace(0, 1, ah)[:, None]
    col = (np.array([40, 10, 16]) * (1 - g) + np.array([170, 46, 20]) * g)[:, None, :] * np.ones((1, aw, 1))
    right = Image.fromarray(col.astype(np.uint8))
    dr = ImageDraw.Draw(right)
    for k in range(40):
        x = (k * 97) % aw
        y = (k * 53) % int(ah * 0.6)
        dr.rectangle((x, y, x + 3, y + 3), fill=(255, 140 + (k * 7) % 80, 60))
    pts = [(aw * 0.5 + aw * 0.28 * math.sin(i * 0.35), ah * 0.25 + i * ah * 0.75 / 20) for i in range(21)]
    dr.line(pts, fill=(255, 120, 40), width=max(8, aw // 18))
    dr.line(pts, fill=(255, 200, 90), width=max(3, aw // 60))
    dr.ellipse((aw * 0.1, ah * 0.86, aw * 0.9, ah * 1.08), fill=(255, 110, 30))
    frame = Image.new("RGBA", (aw + 60, ah + 40), (0, 0, 0, 0))
    fd = ImageDraw.Draw(frame)
    fm = _arch_mask(aw + 40, ah + 20)
    stone = Image.new("RGBA", (aw + 40, ah + 20), (232, 220, 200, 255))
    frame.paste(stone, (10, 10), fm)
    fd.rounded_rectangle((0, 0, 0, 0), radius=1)
    r._portal = {"wall": wall, "aw": aw, "ah": ah, "ax": ax, "ay": ay, "mask": mask, "left": left, "right": right,
                 "frame": frame}
    r._portal_key = key
    return r._portal


def _portal_compose(r, t, size):
    W, H = size
    A = _portal_assets(r, size)
    img = A["wall"].copy()
    aw, ah = A["aw"], A["ah"]
    for k, (cx, opened) in enumerate(zip(A["ax"], (P_UP, P_DOWN))):
        e = E.ease_out_back((t - opened + 0.4) / 0.6, 1.4) if t > opened - 0.4 else 0.0
        x0 = int(cx - aw / 2)
        y0 = int(A["ay"] - ah / 2)
        img.paste(A["frame"], (x0 - 30, y0 - 20), A["frame"])
        inner = Image.new("RGB", (aw, ah), (10, 8, 14))
        if e > 0:
            if k == 0:
                src = A["left"]
                # Справа в окуляре — Адский край (красное солнце): держим его в арке.
                ox = int(src.width - aw - 16 + 14 * math.sin(t * 0.3))
                oy = int((src.height - ah) / 2 + 20 * math.cos(t * 0.25))
                cont = src.crop((ox, oy, ox + aw, oy + ah))
            else:
                cont = A["right"].copy()
                fl = Image.new("RGB", (aw, ah), (255, 170, 80))
                cont = Image.blend(cont, fl, 0.08 + 0.06 * math.sin(t * 5))
            # Арка «открывается»: круг света растёт от центра.
            rm = Image.new("L", (aw, ah), 0)
            rr = max(aw, ah) * min(1.0, e)
            ImageDraw.Draw(rm).ellipse((aw / 2 - rr, ah * 0.55 - rr, aw / 2 + rr, ah * 0.55 + rr), fill=255)
            inner.paste(cont, (0, 0), rm)
        glow = 0.0
        if t > P_PUSH - 0.4:
            glow = (0.25 if k == 0 else -0.35) * min(1.0, (t - P_PUSH + 0.4) / 0.6)
        if glow > 0:
            inner = Image.blend(inner, Image.new("RGB", (aw, ah), (255, 250, 230)), glow)
        elif glow < 0:
            inner = Image.blend(inner, Image.new("RGB", (aw, ah), (0, 0, 0)), -glow)
        img.paste(inner, (x0, y0), A["mask"])
        txt = ("ВВЕРХ · К ЗВЁЗДАМ" if k == 0 else "ВНИЗ · В ПЕЩЕРЫ") if W > H else ("ВВЕРХ" if k == 0 else "ВНИЗ")
        lab = E.pill(txt, "black", 40 if W > H else 38,
                     E.INK if k == 0 else E.SNOWC, E.SNOWC if k == 0 else E.RED, padx=22, pady=8)
        E.place(img, lab, cx, y0 - 50, scale=0.4 + 0.6 * e, alpha=min(1.0, e * 1.5))
    # Котики смотрят на арки.
    for k, (name, dx) in enumerate([("tim_stand", -0.06), ("kira_stand", 0.06)]):
        c = r.cats.get(name)
        if c is None:
            c = Image.open(E.BRAND / "cats" / f"{name}.png").convert("RGBA")
            r.cats[name] = c
        s = (H * 0.2) / c.height
        ci = c.resize((int(c.width * s), int(c.height * s)), Image.NEAREST)
        if k == 1:
            ci = ci.transpose(Image.FLIP_LEFT_RIGHT)
        E.place(img, ci, W * (0.5 + dx), H - ci.height / 2 - H * 0.03 + 4 * math.sin(t * 2 + k))
    return img


def portal_frame(r, sg, j, size):
    t = j / E.FPS
    v = size[0] < size[1]
    wsize = (1080, 1350) if v else size
    W, H = wsize
    img = _portal_compose(r, t, wsize)
    A = r._portal
    # Камера: медленный наезд; на «Тогда — вверх!» — влёт в левую арку (смаз по наезду).
    z = 1.0 + 0.05 * t / PORTAL_LEN
    cx, cy = W / 2, H / 2
    if t > P_PUSH:
        u = E.ease_in(min(1.0, (t - P_PUSH) / (PORTAL_LEN - P_PUSH)))
        z_end = W / A["aw"] * 1.15
        z = z * (1 - u) + z_end * u
        cx = W / 2 + (A["ax"][0] - W / 2) * min(1.0, u * 1.6)
        cy = H / 2 + (A["ay"] + A["ah"] * 0.1 - H / 2) * min(1.0, u * 1.6)
    vw, vh = W / z, H / z
    cx = min(max(cx, vw / 2), W - vw / 2)
    cy = min(max(cy, vh / 2), H - vh / 2)
    out = img.resize(wsize, Image.BICUBIC, box=(cx - vw / 2, cy - vh / 2, cx + vw / 2, cy + vh / 2))
    if t < 0.5:
        out = Image.blend(Image.new("RGB", wsize, (0, 0, 0)), out, t / 0.5)
    if not v:
        return out
    r.last_fg = out
    canvas = Image.blend(out.resize((size[0] // 8, size[1] // 8)).filter(ImageFilter.GaussianBlur(3)).resize(size),
                         Image.new("RGB", size, E.INK), 0.45)
    r._window(canvas, out, (0, 300, 1080, 1350))
    r.last_bg = canvas
    return canvas


def portal_events(tl, at, add, sfx):
    for sg in tl["segs"]:
        if sg.kind != "portal":
            continue
        t0 = sg.t0
        sfx.append((t0 + P_UP - 0.3, "whoosh", {"up": True, "vol": 0.35}))
        sfx.append((t0 + P_DOWN - 0.3, "whoosh", {"vol": 0.35}))
        add(t0 + P_CHOOSE, 1.8, "shout", lines=["ВЫБИРАЙТЕ!"], y=0.1, small=True)
        sfx.append((t0 + P_PUSH, "whoosh", {"up": True, "vol": 0.6}))


# ------------------------------------------------------------------ НАСТРОЙКА ДВИЖКА

def setup():
    import dawn_director as DD
    E.VID = VID
    E.RAW = VID / "raw" / f"{TAKE}.avi"
    E.OUT = VID / "motion"
    E.MARKS = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
    E.VO = {k: int(f) for k, f in E.MARKS["vo"]}
    E.SPEAKER = SPEAKER
    E.WORD = WORD
    E.CHAPTERS = CHAPTERS
    E.SHORTS = SHORTS
    E.HOOK = HOOK
    E.OUTRO_LEN = 10.0
    E.LINES = lambda: {**DD.LINES, **{k: v[1] for k, v in NEW_LINES.items()}}
    E.load_track = load_halo
    E.TRACK = None
    E.PROJECT = "dawn_guard_motion"
    E.SHORTS_NAME = "dawn_guard_shorts_v"
    E.CLOCK_LABEL = "СТРАЖ"
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL), "nar": ("РАССКАЗЧИЦА", SKY),
               "zv": ("ЗВЁЗДОЧКА", PINK), "guard": ("СТРАЖ", E.RED)}
    E.GAME_VOL = {"hook": 0.9, "dawn": 0.9}
    E.GAME_VOL_DEFAULT = 0.75
    E.HOOK_TEXT = ["СТРАЖ", "ПРОСНУЛСЯ!"]
    E.HOOK_SHOUT_AT = 1.3
    E.HOOK_SAY = "Рассвет. Доброе утро, Тим."
    E.OUTRO_Q = "ПОНРАВИЛСЯ СТРАЖ?"
    E.OUTRO_SAY = ("Понравился Страж рассвета? Ставь лайк и подписывайся на канал KirBorgG — скоро узнаем, "
                   "что ждёт котиков у красного солнца!")
    E.OUTRO_CATS = ("tim_stand", "kira_stand")
    E.OUTRO_TIMES = (2.6, 3.5, 4.5)
    E.END_SEGS = [("portal", PORTAL_LEN), ("dive", DIVE_ZOOM + DIVE_FLASH), ("card", 3.6)]
    E.END_MUSIC = {"portal": "gondola", "dive": None, "card": "night"}
    E.NO_WHIP = {"portal", "dive", "card"}
    E.SPECIAL = {"portal": portal_frame, "dive": dive_frame, "card": card_frame}
    E.LAST_SETTERS = {"portal"}
    E.EXTRA_VOICES = portal_voices
    E.EXTRA_AUDIO = dive_audio
    E.PROJECT_EVENTS = dawn_events
    E.voice_file = lambda key: VID / "voice" / (f"{key}_echo.mp3" if key[0] == "g" and key != "yt_hook" else f"{key}.mp3")
    for name, fn in [("ev_part", ev_part), ("ev_neuron", ev_neuron), ("ev_zzz", ev_zzz), ("ev_ring", ev_ring)]:
        setattr(E.Renderer, name, fn)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "track":
        track()
    elif len(sys.argv) > 1 and sys.argv[1] == "tts":
        tts()
    else:
        setup()
        E.main()
