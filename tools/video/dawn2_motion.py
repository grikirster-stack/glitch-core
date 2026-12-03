"""Монтаж серии 2 «Стража рассвета» — «Огненное озеро» по методике vizavi_motion
(docs/video_dawn_guard_2.md) на движке kosmo_motion.py.

    python tools/video/dawn2_director.py --tts                     # голоса
    python tools/video/dawn2_director.py --mode movie --take e2    # запись
    python tools/video/dawn2_motion.py recap                       # кадры «в прошлой серии» из серии 1
    python tools/video/dawn2_motion.py plan   [youtube|shorts]
    python tools/video/dawn2_motion.py stills youtube 10 20.5 …
    python tools/video/dawn2_motion.py audio  [youtube|shorts]
    python tools/video/dawn2_motion.py video youtube --part 1/4    # …/4 — параллельно
    python tools/video/dawn2_motion.py join   [youtube|shorts]
    python tools/video/dawn2_motion.py srt youtube
    python tools/video/dawn2_motion.py thumbs

Нить ролика — **Страж**: голова из первой серии летит в рюкзаке Тима, в Адском краю ей
собирают новое тело; схема нейрона «враг + охрана ≥ 2», «красный + зелёный = жёлтый»,
«заслонка — кран»; ночью схема загорается вся — тревога, свет, червь пятится.
"""
import json
import math
from pathlib import Path
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "dawn-guard-2"
EP1 = ROOT / "videos" / "dawn-guard" / "motion" / "dawn_guard_motion.mp4"
TAKE = "e2"
SKY = (150, 200, 255)
LAVA = (255, 120, 50)

D = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
M = {name: int(f) for name, f, *_ in D["marks"] if f is not None}
VOF = {k: int(f) for k, f in D.get("vo", [])}
K = E.K


def _lines():
    import dawn2_director as DD
    out = dict(DD.LINES)
    out.update({k: v[1] for k, v in DD.EXTRA.items()})
    return out


LINES = _lines()


def word(key, w, frac=None):
    """Время слова w в реплике key (с от начала файла) — по доле букв: голос ровный."""
    text = LINES[key].lower()
    i = text.find(w.lower())
    if i < 0:
        return 0.0
    d = E.vdur(key)
    return 0.15 + (d - 0.4) * (i / max(1, len(text))) if frac is None else d * frac


WORDS = {"n01": ["котолёт", "адский"], "g01": ["возьмите"], "t01": ["голову"], "t02": ["поехали"],
         "g02": ["шум", "света"], "t03": ["озеро"], "k05": ["день", "ночь", "враг"],
         "t05": ["врага", "охрану", "один", "два"], "t06": ["светом", "красная", "зелёная", "жёлтый", "прожектор"],
         "n04": ["кран", "тонкий", "толстый"], "g04": ["доброе"], "k11": ["последний"], "t10": ["звёзды"],
         "g05": ["уголь"], "n03": ["глаза", "выключатель", "голова", "голос", "прожектор"]}


def _words():
    out = {}
    for key, ws in WORDS.items():
        out[key] = {w: word(key, w) for w in ws}
    return out


# ------------------------------------------------------------------ ГЛАВЫ
def chapters(mode):
    m, v = M, VOF
    yt = mode == "youtube"
    cd_fast = (m["отсчёт"] + 20, m["полёт"] - 95)          # отсчёт 10 с: середина быстрее
    ch = [
        {"key": "home", "hour": 7.0, "title": "СТРАЖ РАССВЕТА 2", "sub": "Мурград · котолёт готов",
         "music": "morning", "clips": [
            {"a": m["старт"] - 2, "b": m["к-котолёту"],
             "cam": [K(m["старт"] - 2, 1.05, 640, 380), K(v["k01"] - 10, 1.05, 640, 380),
                     K(v["k01"] + 10, 1.5, 700, 330), K(v["g01"] + 10, 1.7, 760, 300),
                     K(m["голова"] + 30, 1.7, 760, 320), K(m["к-котолёту"], 1.5, 700, 340)]},
            {"a": m["к-котолёту"], "b": m["кабина"], "speed": [(m["к-котолёту"] + 10, m["кабина"] - 10, 1.6)],
             "quiet_speed": True,
             "cam": [K(m["к-котолёту"], 1.3, 640, 380), K(m["кабина"], 1.3, 640, 380)]}]},
        {"key": "flight", "hour": 7.2, "title": "ПОЛЁТ", "sub": "по звёздной дороге", "music": "race", "clips": [
            {"a": m["кабина"], "b": m["посадка"], "speed": [(cd_fast[0], cd_fast[1], 2.2)], "quiet_speed": True,
             "cam": [K(m["кабина"], 1.9, 640, 330), K(m["отсчёт"], 1.9, 640, 330), K(m["полёт"] - 5, 2.1, 640, 320),
                     K(m["полёт"] + 15, 1.0, 640, 360), K(m["посадка"], 1.0, 640, 360)]}]},
        {"key": "hell", "hour": 7.5, "title": "АДСКИЙ КРАЙ", "sub": "жар, дым и огненное озеро",
         "music": "cave", "clips": [
            {"a": m["посадка"], "b": m["стройка"],
             "cam": [K(m["посадка"], 1.0, 640, 360), K(v["k03"], 1.35, 640, 360), K(v["t03"] + 20, 1.35, 640, 360),
                     K(m["озеро"] - 20, 1.0, 640, 380), K(m["озеро"] + 40, 1.0, 640, 400),
                     K(v["g02"], 1.4, 640, 360), K(v["t04"] + 60, 1.4, 640, 360), K(m["стройка"], 1.2, 640, 380)]}]},
        {"key": "build", "hour": 9.0, "title": "НОВОЕ ТЕЛО", "sub": "Страж из логики на лучах", "music": "lunch",
         "clips": [
            {"a": m["стройка"], "b": m["построили"], "speed": [(m["стройка"] + 5, m["построили"] - 5, 2.0)],
             "fast": True, "fast_label": "стройка ×2",
             "cam": [K(m["стройка"], 1.3, 640, 380), K(m["построили"], 1.3, 640, 380)]},
            {"a": m["построили"], "b": m["ночь"],
             "cam": [K(m["построили"], 1.3, 640, 380), K(v["n03"], 1.3, 640, 380), K(v["k05"], 1.6, 560, 370),
                     K(m["нейрон"] - 8, 1.0, 640, 360), K(v["k06"] - 8, 1.0, 640, 360), K(v["k06"] + 6, 1.35, 600, 380),
                     K(m["прожектор"], 1.3, 640, 380), K(m["кран"], 1.3, 640, 380), K(m["ночь"], 1.2, 640, 380)]}]},
        {"key": "night", "hour": 22.0, "clock_to": 23.5, "title": "НОЧЬ", "sub": "охрана включена",
         "music": "night", "clips": [
            {"a": m["ночь"], "b": m["червь"], "speed": [(m["ночь"] + 30, m["охрана"] - 20, 2.0)], "quiet_speed": True,
             "cam": [K(m["ночь"], 1.0, 640, 380), K(m["охрана"], 1.3, 640, 380), K(m["червь"], 1.3, 640, 380)]},
            {"a": m["червь"], "b": m["тревога"] - 6, "speed": [(m["червь"] + 20, m["плывёт"] - 10, 1.6)],
             "quiet_speed": True,
             "cam": [K(m["червь"], 1.0, 640, 370), K(m["тревога"] - 6, 1.15, 640, 400)]},
            {"a": m["тревога"] - 6, "b": m["рассвет"], "speed": [(m["тревога"] - 6, m["тревога"] + 30, 0.5)],
             "shake": [(m["тревога"], m["тревога"] + 24, 5.0)],
             "cam": [K(m["тревога"] - 6, 1.15, 640, 400), K(m["тревога"] + 30, 1.5, 620, 400),
                     K(v["k09"], 1.4, 640, 400), K(m["нырнул"], 1.3, 640, 410), K(v["k10"], 1.5, 680, 380),
                     K(m["рассвет"], 1.3, 640, 380)]}]},
        {"key": "dawn", "hour": 6.0, "clock_to": 6.1, "title": "РАССВЕТ", "sub": "доброе утро, Тим",
         "music": "gondola", "clips": [
            {"a": m["рассвет"], "b": m["конец"], "speed": [(m["рассвет"] + 10, v["g04"] - 40, 2.0)], "quiet_speed": True,
             "cam": [K(m["рассвет"], 1.0, 640, 360), K(v["g04"] - 40, 1.3, 640, 380), K(v["g04"], 1.5, 640, 380),
                     K(v["k11"], 1.4, 660, 380), K(v["t10"], 1.4, 640, 380), K(v["g05"], 1.6, 620, 370),
                     K(m["конец"], 1.3, 640, 380)]}]},
    ]
    if not yt:
        ch = shorts_cut(ch)
    return ch


def shorts_cut(ch):
    """Shorts (< 3 мин): Мурград — с просьбы Стража, в кабине — сразу «Поехали!», отсчёт и
    таймлапсы быстрее, у озера — без «рюкзак разговаривает», стройка ×3."""
    m, v = M, VOF
    out = [dict(c, clips=[dict(x) for x in c["clips"]]) for c in ch]
    out[0]["clips"][0]["a"] = v["g01"] - 6
    out[0]["clips"][0]["cam"] = [K(v["g01"] - 6, 1.6, 740, 310), K(v["g01"] + 10, 1.7, 760, 300),
                                 K(m["к-котолёту"], 1.5, 700, 340)]
    out[0]["clips"][1]["speed"] = [(m["к-котолёту"] + 5, m["кабина"] - 5, 2.5)]
    f = out[1]["clips"][0]
    f["a"] = v["t02"] - 6
    f["speed"] = [(m["отсчёт"] + 20, m["полёт"] - 95, 4.0)]
    f["cam"] = [K(v["t02"] - 6, 1.9, 640, 330)] + f["cam"][1:]
    h = out[2]["clips"][0]
    h["b"] = v["k04"] - 24
    h["cam"] = [k for k in h["cam"] if k["f"] <= v["k04"] - 24] + [K(v["k04"] - 24, 1.4, 640, 360)]
    b = out[3]["clips"][0]
    b["speed"] = [(m["стройка"] + 5, m["построили"] - 5, 3.0)]
    b["fast_label"] = "×3"
    n0, n1 = out[4]["clips"][0], out[4]["clips"][1]
    n0["speed"] = [(m["ночь"] + 30, m["охрана"] - 20, 3.0)]
    n1["speed"] = [(m["червь"] + 20, m["плывёт"] - 10, 2.5)]
    out[5]["clips"][0]["speed"] = [(m["рассвет"] + 10, v["g04"] - 40, 3.0)]
    # Камера Shorts «на говорящего»: узкий кадр держит облачко реплики и котика под ним.
    for ci, k in [(0, 0), (2, 0), (3, 1), (4, 0), (4, 2), (5, 0)]:
        c = out[ci]["clips"][k]
        c["cam"] = talk_cam(c["a"], c["b"], c["cam"])
    return out


# ------------------------------------------------------------------ ОБЛАЧКА (для Shorts)
def bubble_boxes():
    """Облачко каждой реплики в записи: рамка (x0, y0, x1, y1) в px записи — светлый прямоугольник
    в верхних двух третях кадра, через секунду после начала реплики. Кэш — motion/bubbles.json."""
    from scipy import ndimage
    cache = VID / "motion" / f"bubbles_{TAKE}.json"
    if cache.exists():
        return json.loads(cache.read_text(encoding="utf-8"))
    out = {}
    tmp = VID / "motion" / "frames"
    tmp.mkdir(parents=True, exist_ok=True)
    for key, f in VOF.items():
        if key[0] == "n":
            continue
        n = f + int(min(1.2, E.vdur(key) * 0.5) * E.SFPS)
        p = tmp / f"bub_{key}.png"
        subprocess.run([str(E.FF), "-v", "error", "-y", "-ss", f"{n / E.SFPS:.4f}", "-i", str(E.RAW), "-frames:v", "1",
                        str(p)], check=True)
        a = np.asarray(Image.open(p).convert("RGB")).astype(int)
        mask = (a[..., 0] > 232) & (a[..., 1] > 222) & (a[..., 2] > 190) & (a[..., 0] - a[..., 2] < 60)
        mask[int(a.shape[0] * 0.8):] = False
        lab, cnt = ndimage.label(mask)
        if cnt == 0:
            continue
        sizes = ndimage.sum(mask, lab, range(1, cnt + 1))
        big = int(np.argmax(sizes)) + 1
        if sizes[big - 1] < 1500:
            continue
        ys, xs = np.nonzero(lab == big)
        out[key] = [int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())]
    cache.write_text(json.dumps(out), encoding="utf-8")
    return out


def talk_cam(a, b, base):
    """Ключи камеры Shorts: к облачку каждой реплики клипа; зум — чтобы облачко влезло в 4:5."""
    boxes = bubble_boxes()
    lines = sorted((f, k) for k, f in VOF.items() if a <= f < b and k in boxes)
    if not lines:
        return base

    def aim(k):
        x0, y0, x1, y1 = boxes[k]
        w = x1 - x0
        z = max(1.0, min(1.4, 560 / (w + 70)))
        cy = min(560, (y0 + y1) / 2 + 95)        # облачко и котик под ним
        return z, (x0 + x1) / 2, cy

    z, x, y = aim(lines[0][1])
    keys = [K(a, z, x, y)]
    for f, k in lines:
        z2, x2, y2 = aim(k)
        if f - 12 > keys[-1]["f"]:
            keys.append(K(f - 12, keys[-1]["z"], keys[-1]["x"], keys[-1]["y"]))
        keys.append(K(max(keys[-1]["f"] + 1, f + 6), z2, x2, y2))
    keys.append(K(max(keys[-1]["f"] + 1, b), keys[-1]["z"], keys[-1]["x"], keys[-1]["y"]))
    return keys


HOOK_A = M["тревога"] - 20
HOOK = {"a": HOOK_A, "b": HOOK_A + 120, "speed": [(HOOK_A + 10, HOOK_A + 50, 0.6)], "quiet_speed": True,
        "cam": [K(HOOK_A, 1.5, 600, 420), K(HOOK_A + 120, 1.9, 600, 420)],
        "shake": [(HOOK_A + 18, HOOK_A + 50, 6.0)]}

SPEAKER = {"yt_hook": "kir", "r01": "nar"}
for _k in LINES:
    if _k[0] in "tkng" and _k[1:].isdigit():
        SPEAKER[_k] = {"t": "tim", "k": "kir", "n": "nar", "g": "guard"}[_k[0]]


# ------------------------------------------------------------------ «В ПРОШЛОЙ СЕРИИ»
# Кадры серии 1 (секунды dawn_guard_motion.mp4) и с какого слова рассказчицы каждый.
RECAP_SHOTS = [(45.0, None), (113.5, "построили"), (172.0, "звёздочка"), (194.0, "красный")]


def recap_extract():
    out = VID / "motion" / "recap"
    out.mkdir(parents=True, exist_ok=True)
    for k, (t, _) in enumerate(RECAP_SHOTS):
        subprocess.run([str(E.FF), "-v", "error", "-y", "-ss", f"{t:.2f}", "-i", str(EP1), "-frames:v", "1",
                        str(out / f"r{k}.png")], check=True)
        print(out / f"r{k}.png")


def recap_len():
    return E.vdur("r01") + 0.9


def recap_voices(tl):
    return [(sg.t0 + 0.35, "r01") for sg in tl["segs"] if sg.kind == "recap"]


def _recap_stills(r):
    if not hasattr(r, "_recap"):
        ims = []
        for k in range(len(RECAP_SHOTS)):
            im = Image.open(VID / "motion" / "recap" / f"r{k}.png").convert("RGB")
            # Плёнка воспоминания: чуть тёплый тон и виньетка.
            arr = np.asarray(im).astype(np.float32)
            g = arr.mean(axis=2, keepdims=True)
            arr = arr * 0.55 + g * np.array([1.08, 0.92, 0.74]) * 0.45
            h, w = arr.shape[:2]
            yy, xx = np.mgrid[0:h, 0:w]
            vig = 1 - 0.5 * np.clip(np.hypot((xx - w / 2) / (w * 0.62), (yy - h / 2) / (h * 0.62)), 0, 1) ** 2
            ims.append(Image.fromarray(np.clip(arr * vig[..., None], 0, 255).astype(np.uint8)))
        r._recap = ims
        starts = [0.0]
        for _, w in RECAP_SHOTS[1:]:
            starts.append(0.35 + word("r01", w))
        r._recap_t = starts
    return r._recap, r._recap_t


def recap_frame(r, sg, j, size):
    W, H = size
    v = W < H
    t = j / E.FPS
    dur = sg.n / E.FPS
    ims, starts = _recap_stills(r)
    k = max(i for i, s in enumerate(starts) if t >= s)
    wsize = (1080, 608) if v else (W, H)

    def shot(i, tt):
        im = ims[i]
        z = 1.0 + 0.06 * tt / 3.0
        cw, ch = im.width / z, im.height / z
        cx = im.width / 2 + (18 if i % 2 else -18) * tt
        box = (cx - cw / 2, im.height / 2 - ch / 2, cx + cw / 2, im.height / 2 + ch / 2)
        return im.resize(wsize, Image.BICUBIC, box=box)

    fr = shot(k, t - starts[k])
    if k > 0 and t - starts[k] < 0.35:
        prev = shot(k - 1, t - starts[k - 1])
        fr = Image.blend(prev, fr, (t - starts[k]) / 0.35)
    if t < 0.3:
        fr = Image.blend(Image.new("RGB", wsize, (0, 0, 0)), fr, t / 0.3)
    if t > dur - 0.3:
        fr = Image.blend(fr, Image.new("RGB", wsize, (0, 0, 0)), min(1.0, (t - (dur - 0.3)) / 0.3))
    if v:
        canvas = Image.new("RGB", size, E.INK)
        bg = fr.resize((W // 8, H // 8)).filter(ImageFilter.GaussianBlur(3)).resize(size)
        canvas = Image.blend(bg, canvas, 0.5)
        canvas.paste(fr, (0, int(H * 0.30)))
        img = canvas
    else:
        img = fr
    # Плашка «В прошлой серии».
    e = E.ease_out_back(t / 0.4, 1.8)
    pl = E.pill("В ПРОШЛОЙ СЕРИИ", "black", 46 if not v else 52, E.INK, E.YEL, padx=24, pady=10)
    E.place(img, pl, 60 + pl.width / 2 - 400 * (1 - e) if not v else W / 2, 70 if not v else H * 0.22,
            alpha=min(1.0, t / 0.2) * (1 - E.ease_in((t - (dur - 0.4)) / 0.4)))
    sub = E.text_img("СТРАЖ РАССВЕТА · СЕРИЯ 1", "bahn", 34, E.SNOWC, wdth=86)
    E.place(img, sub, 60 + sub.width / 2 if not v else W / 2, 132 if not v else H * 0.22 + 62,
            alpha=min(1.0, max(0.0, t - 0.3) / 0.3) * (1 - E.ease_in((t - (dur - 0.4)) / 0.4)))
    return img


# ------------------------------------------------------------------ НАДПИСИ
def d2_events(tl, at, add, sfx, chs):
    yt = tl["mode"] == "youtube"
    starts = sorted(t0 for _, t0 in tl.get("chapter_t", []))

    def till(t, dur):
        if t is None:
            return dur
        nxt = [s for s in starts if s > t + 0.5]
        return min(dur, nxt[0] - t - 0.2) if nxt else dur

    # Мурград.
    t = at("n01", "котолёт", -0.1)
    add(t, till(t, 3.4), "callout", text="КОТОЛЁТ СОБРАН · БАК ПОЛОН", color=E.GREEN, row=0, icon=None)
    add(at("t01", "голову", -0.1), 2.4, "key", letter="X", text="забрать", y=0.11)
    t = at("t01", "голову", 0.4)
    add(t, 3.0, "callout", text="ГОЛОВА СТРАЖА — В РЮКЗАК", color=E.YEL, row=0, icon=None)
    # Кабина, отсчёт, полёт.
    t = at("t02", "поехали", -0.05)
    if t is not None:
        add(t, 1.8, "shout", lines=["ПОЕХАЛИ!"], y=0.12, color=E.YEL)
    tf = E.out_time(tl, M["полёт"])
    if tf is not None:
        sfx.append((tf, "whoosh", {"up": True, "vol": 0.6}))   # отсчёт и цифры — свои, из игры
    # Адский край.
    tp = E.out_time(tl, M["посадка"])
    if tp is not None:
        add(tp + 2.4, 3.4, "callout", text="ПОСАДКА! ЛАВА, ЖАР И ОГНЕННЫЕ КОТИКИ", color=LAVA, row=0, icon=None)
    add(at("k03", off=1.2), 3.2, "callout", text="ОГНЕУПОРНЫЙ ШЛЕМ + РЕСПИРАТОР", color=E.YEL, row=0, icon=None)
    t = at("t03", "озеро", 0.2)
    if t is not None:
        add(t, 2.6, "shout", lines=["ОГНЕННОЕ ОЗЕРО"], y=0.12, color=E.ORANGE)
    add(at("g02", "шум", -0.1), 4.0, "callout", text="ИДЁТ НА ШУМ", color=E.RED, row=1, icon=None)
    add(at("g02", "света", -0.1), 3.0, "callout", text="БОИТСЯ СВЕТА", color=E.YEL, row=0, icon=None)
    # Новое тело: схемы.
    add(at("k05", "день", -0.1), 3.4, "key", letter="E", text="день → ночь → враг", y=0.11)
    t0 = at("t05")
    if t0 is not None:
        ph = [(t0 + 0.1, "box"), (at("t05", "врага", -0.05), "in1"), (at("t05", "охрану", -0.05), "in2"),
              (at("t05", "один", -0.05), "w"), (at("t05", "два", -0.05), "thr")]
        add(t0 + 0.1, E.vdur("t05") + 1.2, "neuron2", phases=ph)
        for tt, _ in ph[1:]:
            if tt is not None:
                sfx.append((tt, "pop", {"f0": 900}))
    t0 = at("t06", "красная", -0.1)
    if t0 is not None:
        ph = [(t0, "r"), (at("t06", "зелёная", -0.1), "g"), (at("t06", "жёлтый", -0.1), "y"),
              (at("t06", "прожектор", -0.1), "p")]
        add(t0, (at("t06") or 0) + E.vdur("t06") + 0.6 - t0, "mix", phases=ph)
        for tt, _ in ph:
            if tt is not None:
                sfx.append((tt, "pop", {"f0": 760}))
    add(at("n04", "кран", -0.1), 3.0, "key", letter="E", text="заслонка: «ДА»", y=0.11)
    add(at("n04", "тонкий", -0.1), 3.2, "callout", text="ТОНКИЙ ЛУЧ НЕЙРОНА", color=E.GREEN, row=1, icon=None)
    add(at("n04", "толстый", -0.1), 2.6, "callout", text="ОТКРЫВАЕТ ТОЛСТЫЙ ЛУЧ", color=E.YEL, row=0, icon=None)
    # Ночь.
    add(at("t07", off=0.1), 2.6, "callout", text="ОХРАНА: ВКЛ", color=E.GREEN, row=0, icon=None)
    tw = E.out_time(tl, M["плывёт"])
    if tw is not None:
        ta0 = E.out_time(tl, M["тревога"])
        add(tw, min(3.0, (ta0 or tw + 3.2) - tw - 0.2), "callout", text="ОГНЕННЫЙ ЧЕРВЬ ПЛЫВЁТ НА ШУМ",
            color=E.RED, row=0, icon=None)
    ta = E.out_time(tl, M["тревога"])
    if ta is not None:
        add(ta, 2.2, "warn", text="ТРЕВОГА!")
        add(ta + 0.2, 4.6, "neuron2", phases=[(ta + 0.2, "box"), (ta + 0.2, "in1"), (ta + 0.2, "in2"),
                                               (ta + 0.2, "w"), (ta + 0.2, "thr"), (ta + 0.4, "fire")])
        for k in range(2):
            sfx.append((ta + 0.1 + k * 0.4, "count", {"m": [79, 84][k]}))
    tn = E.out_time(tl, M["нырнул"])
    if tn is not None:
        add(tn + 0.3, 2.6, "callout", text="НЫРНУЛ В ГЛУБИНУ", color=LAVA, row=1, icon=None)
    tg = E.out_time(tl, M["погас"])
    if tg is not None:
        add(tg + 0.4, 3.0, "callout", text="ПРОЖЕКТОР ПОГАС САМ", color=E.YEL, row=0, icon=None)
    add(at("t09", off=1.2), 2.6, "callout", text="ВРАГА НЕТ — УГОЛЬ БЕРЕЖЁМ", color=E.GREEN, row=0, icon=None)
    # Рассвет.
    g4 = at("g04")
    if g4 is not None:
        add(g4 - 0.2, 3.0, "ring")
        add(at("g04", "доброе", -0.05), 1.8, "shout", lines=["ДОБРОЕ УТРО!"], y=0.12, color=E.YEL)
    t = at("k11", "последний", -0.1)
    if t is not None:
        add(t, 3.4, "callout", text="ЗВЁЗДНАЯ ДОРОГА ПРОЙДЕНА", color=SKY, row=0, icon=None)
    t = at("t10", "звёзды", -0.1)
    if t is not None:
        add(t, 2.2, "shout", lines=["ДАЛЬШЕ — ЗВЁЗДЫ!"], y=0.12, small=True, color=E.YEL)
    add(at("g05", "уголь", -0.05), 2.4, "callout", text="ГЛАВНОЕ — УГОЛЬ", color=LAVA, row=0, icon=None)


# ------------------------------------------------------------------ СХЕМЫ
def _phases(self, p):
    now = self._ev_t
    return {name for tt, name in p["phases"] if tt is not None and now >= tt}


def ev_neuron2(self, img, lt, dur, p, cam, rect):
    """Голова Стража: «враг» и «охрана» с весом 1 → Σ ≥ 2 → «ТРЕВОГА: СВЕТ!»."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    state = _phases(self, p)
    fire = "fire" in state
    a_in = E.ease_out(lt / 0.35)
    out = E.ease_in((lt - (dur - 0.35)) / 0.35)
    W_, H_ = (640, 300) if big else (560, 280)
    pan = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    d = ImageDraw.Draw(pan)
    d.rounded_rectangle((0, 0, W_ - 1, H_ - 1), radius=26, fill=E.INK + (215,), outline=(255, 255, 255, 90), width=3)
    cxs, cys = W_ * 0.6, H_ * 0.5
    for name, key, yy in [("ВРАГ", "in1", H_ * 0.3), ("ОХРАНА", "in2", H_ * 0.7)]:
        if key not in state:
            continue
        lit = fire
        col = E.RED if lit else (110, 118, 140)
        d.ellipse((24, yy - 16, 56, yy + 16), fill=col, outline=E.SNOWC if lit else (80, 86, 100), width=3)
        tx = E.text_img(name, "bahn", 34, E.SNOWC if lit else (170, 176, 195), wdth=86)
        pan.alpha_composite(tx, (66, int(yy - tx.height / 2)))
        d.line((66 + tx.width + 8, yy, cxs - 52, cys + (yy - cys) * 0.3), fill=col, width=5)
        if "w" in state:
            wt = E.pill("+1", "black", 26, E.INK, E.YEL, padx=10, pady=2)
            pan.alpha_composite(wt, (int(66 + tx.width + 14), int(yy - wt.height - 6)))
    ring = (120, 220, 120) if fire else (200, 206, 220)
    d.ellipse((cxs - 50, cys - 50, cxs + 50, cys + 50), fill=(40, 48, 66), outline=ring, width=6)
    sig = E.text_img("2" if fire else "Σ", "black", 56, E.SNOWC)
    pan.alpha_composite(sig, (int(cxs - sig.width / 2), int(cys - sig.height / 2)))
    if "thr" in state:
        th = E.pill("порог 2", "bahn", 28, E.INK, E.LILAC, padx=12, pady=2)
        pan.alpha_composite(th, (int(cxs - th.width / 2), int(cys + 56)))
    res = E.pill("СВЕТ!" if fire else "ЖДЁТ", "black", 30, E.INK if fire else E.SNOWC,
                 E.YEL if fire else (90, 96, 112), padx=14, pady=6)
    d.line((cxs + 52, cys, W_ - 24 - res.width + 4, cys), fill=ring, width=5)
    pan.alpha_composite(res, (int(W_ - 18 - res.width), int(cys - res.height / 2)))
    xx = x0 + (40 + W_ / 2 if big else rw / 2)
    yy = y0 + (rh - 70 - H_ / 2 if big else 70 + H_ / 2)
    E.place(img, pan, xx - 60 * (1 - a_in), yy, alpha=a_in * (1 - out))


def ev_mix(self, img, lt, dur, p, cam, rect):
    """Красный + зелёный = жёлтый → прожектор."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    state = _phases(self, p)
    out = E.ease_in((lt - (dur - 0.3)) / 0.3)
    W_, H_ = (600, 200) if big else (560, 190)
    pan = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    d = ImageDraw.Draw(pan)
    d.rounded_rectangle((0, 0, W_ - 1, H_ - 1), radius=26, fill=E.INK + (215,), outline=(255, 255, 255, 90), width=3)
    cy = 84
    items = [("r", 70, (232, 72, 58), "уголь"), ("g", 230, (120, 210, 110), "медь"), ("y", 450, (255, 226, 90), "")]
    for key, cx, col, cap in items:
        if key not in state:
            continue
        r = 44 if key != "y" else 54
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=col, outline=E.SNOWC, width=4)
        if cap:
            c = E.text_img(cap, "bahn", 26, E.SNOWC, wdth=86)
            pan.alpha_composite(c, (int(cx - c.width / 2), int(cy + r + 6)))
    for key, txt, x in [("g", "+", 150), ("y", "=", 340)]:
        if key in state:
            s = E.text_img(txt, "black", 64, E.SNOWC)
            pan.alpha_composite(s, (int(x - s.width / 2), int(cy - s.height / 2)))
    if "p" in state:
        c = E.text_img("ПРОЖЕКТОР", "black", 30, E.YEL)
        pan.alpha_composite(c, (int(450 - c.width / 2), int(cy + 62)))
    a_in = E.ease_out(lt / 0.35)
    xx = x0 + (40 + W_ / 2 if big else rw / 2)
    yy = y0 + (rh - 70 - H_ / 2 if big else 70 + H_ / 2)
    E.place(img, pan, xx - 60 * (1 - a_in), yy, alpha=a_in * (1 - out))


def ev_ring(self, img, lt, dur, p, cam, rect):
    a = max(0.0, 1 - lt / 1.2) * 0.35
    if a > 0.01:
        glow = Image.new("RGB", img.size, (255, 200, 140))
        img.paste(Image.blend(img, glow, a), (0, 0))


# ------------------------------------------------------------------ ПРЕВЬЮ
def raw_frame(n):
    out = VID / "motion" / "frames" / f"raw_{n}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(E.FF), "-v", "error", "-y", "-ss", f"{n / E.SFPS:.4f}", "-i", str(E.RAW), "-frames:v", "1",
                    str(out)], check=True)
    return Image.open(out).convert("RGB")


THUMB_A = (M["тревога"] + 30, (720, 394), 1.3)
THUMB_B = (M["посадка"] + 45, (640, 330), 1.5)


def thumbs():
    import yt_art as YA
    out = VID / "motion"
    cats = [("tim_stand", 0.10, 0.62, False), ("kira_stand", 0.90, 0.62, False)]
    a = raw_frame(THUMB_A[0])
    b = raw_frame(THUMB_B[0])
    YA.thumbnail(a, THUMB_A[1], THUMB_A[2], ["ОГНЕННЫЙ ЧЕРВЬ", "VS СТРАЖ!"], str(out / "thumb_a.jpg"), cats=cats, lines_y=0.12, line_size=104,
                 sticker_text="СЕРИЯ 2", sticker_at=(0.78, 0.62))
    YA.thumbnail(b, THUMB_B[1], THUMB_B[2], ["ЛЕТИМ В", "АДСКИЙ КРАЙ!"], str(out / "thumb_b.jpg"), cats=cats,
                 sticker_text="КОТОЛЁТ", sticker_at=(0.78, 0.62))
    YA.thumbnail(a, (700, 480), 2.2, ["ОГНЕННЫЙ", "ЧЕРВЬ!"], str(out / "thumb_shorts.jpg"),
                 cats=[("tim_stand", 0.25, 0.30, False), ("kira_stand", 0.75, 0.30, False)],
                 sticker_text="СТРАЖ 2", sticker_at=(0.5, 0.60), size=(1080, 1920), lines_y=0.08,
                 line_size=140, accent_line=1)
    for name in ("thumb_a.jpg", "thumb_b.jpg", "thumb_shorts.jpg"):
        print(out / name)


# ------------------------------------------------------------------ НАСТРОЙКА
def setup():
    E.VID = VID
    E.RAW = VID / "raw" / f"{TAKE}.avi"
    E.OUT = VID / "motion"
    E.voice_file = lambda key: VID / "voice" / (f"{key}_echo.mp3" if key[0] == "g" and key[1:].isdigit() else f"{key}.mp3")
    E.MARKS = D
    E.VO = dict(VOF)
    E.SPEAKER = SPEAKER
    E.WORD = _words()
    E.CHAPTERS = chapters("youtube")
    E.SHORTS = chapters("shorts")
    E.HOOK = HOOK
    E.OUTRO_LEN = 10.0
    E.LINES = lambda: dict(LINES)
    E.TRACK = None
    E.PROJECT = "dawn_guard_2_motion"
    E.SHORTS_NAME = "dawn_guard_2_shorts_v"
    E.CLOCK_LABEL = "СТРАЖ"
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL), "nar": ("РАССКАЗЧИЦА", SKY),
               "guard": ("СТРАЖ", E.RED)}
    E.GAME_VOL = {"hook": 0.9, "flight": 1.0, "night": 0.9}
    E.GAME_VOL_DEFAULT = 0.75
    E.HOOK_TEXT = ["ОГНЕННЫЙ", "ЧЕРВЬ!"]
    E.HOOK_SHOUT_AT = 0.6
    E.HOOK_SAY = LINES["yt_hook"]
    E.OUTRO_Q = "ПОНРАВИЛСЯ СТРАЖ?"
    E.OUTRO_SAY = LINES["yt_outro"]
    E.OUTRO_CATS = ("tim_stand", "kira_stand")
    E.OUTRO_TIMES = (2.4, 3.3, 4.4)
    E.START_SEGS = {"youtube": [("recap", recap_len())], "shorts": []}
    E.END_MUSIC = {"recap": "lunch"}
    E.SPECIAL = {"recap": recap_frame}
    E.NO_WHIP = {"recap"}
    E.EXTRA_VOICES = recap_voices
    E.PROJECT_EVENTS = d2_events
    E.FLAKES = "embers"
    for name, fn in [("ev_neuron2", ev_neuron2), ("ev_mix", ev_mix), ("ev_ring", ev_ring)]:
        setattr(E.Renderer, name, fn)


if __name__ == "__main__":
    if sys.argv[1:2] == ["recap"]:
        recap_extract()
    else:
        setup()
        if sys.argv[1:2] == ["thumbs"]:
            thumbs()
        else:
            E.main()
