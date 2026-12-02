"""Перемонтаж «Охота на Большого червя» по методике vizavi_motion (docs/video_worm_hunt_motion.md).

    python tools/video/worm_director.py --tts                     # голоса реплик (MiniMax)
    python tools/video/worm_director.py --mode movie --take w6    # новая запись videos/worm-hunt/raw/w6.avi
    python tools/video/worm_motion.py plan  [youtube|shorts]
    python tools/video/worm_motion.py audio [youtube|shorts]
    python tools/video/worm_motion.py video youtube --part 1/3
    python tools/video/worm_motion.py join  [youtube|shorts]

Движок — kosmo_motion.py. Нить ролика — **глубиномер**: справа шкала глубины, котики спускаются
по ней, ниже 25 клеток — красная зона червя; на смене главы шкала дёргается вместе с камерой.
"""
import json
import math
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "worm-hunt"
TAKE = "w6"
DEPTH = 26          # шахта: от травы (ряд 48) до дна (ряд 74)
WORM_ZONE = 25      # червь живёт глубже 25 клеток
WORM_PINK = (255, 150, 190)

D = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
M = {name: int(f) for name, f, *_ in D["marks"]}
VOF = {k: int(f) for k, f in D.get("vo", [])}
K = E.K
C = (640, 380)


def cam_talk(f0, f1, z=1.5, at=C):
    return [K(f0, z, *at), K(f1, z, *at)]


def chapters(mode):
    m = M
    fight0 = max(m["дно"] + 60, m["червь"] - 10)     # «БОЙ» — как только червь показался
    win = m["победа"] + 45                          # побеждённый червь уползает ещё ~4 с
    bite = m["укус"]
    up_end = VOF.get("n02", m["конец"] - 150) - 30
    yt = mode == "youtube"
    ch = [
        {"key": "start", "title": "НА ОХОТУ", "sub": "луг у лагеря", "music": "morning", "clips": [
            {"a": m["старт"] + 20, "b": m["шахта"],
             "cam": [K(m["старт"] + 20, 1.0, 640, 360), K(VOF["n01"] + 90, 1.15, 660, 420),
                     K(VOF["t01"], 1.6, 700, 470), K(VOF["t02"] + 120, 1.6, 700, 470),
                     K(m["к шахте"] + 40, 1.4, 700, 450), K(m["шахта"], 1.3, 640, 420)]}]},
        {"key": "shaft", "title": "КОПАЕМ ШАХТУ", "sub": "каждый свою половину", "music": "descent", "clips": [
            {"a": m["шахта"], "b": m["дно"], "speed": [(m["шахта"] + 150, m["дно"] - 10, 2.5)], "fast": True,
             "fast_label": "×2,5", "cam": [K(m["шахта"], 1.3, 640, 400), K(m["дно"], 1.25, 640, 400)]}]},
        {"key": "rustle", "title": "ШУРШИТ!", "sub": "червь слышит шум", "music": "cave", "clips": [
            {"a": m["дно"], "b": fight0, "cam": [K(m["дно"], 1.4, 630, 390), K(fight0 - 60, 1.3, 610, 380),
                                                 K(fight0, 1.25, 590, 380)]}]},
        {"key": "fight", "title": "БОЙ", "sub": "три удара — отскок", "music": "race", "clips": [
            {"a": fight0, "b": win, "speed": [(bite - 12, bite + 22, 0.4)],
             "cam": [K(fight0, 1.25, 590, 380), K(m["бой"], 1.3, 610, 370), K(bite - 14, 1.45, 620, 370),
                     K(bite + 4, 1.75, 620, 370), K(bite + 30, 1.6, 630, 370), K(win, 1.3, 650, 360)],
             "shake": [(bite - 4, bite + 30, 9.0)]}]},
        {"key": "win", "title": "ПОБЕДА", "sub": "рудный клубок", "music": "jumps", "clips": [
            {"a": win, "b": m["наверх"], "speed": [(win + 80, VOF.get("k05", win + 230) - 20, 1.7)],
             "cam": [K(win, 1.3, 660, 360), K(VOF.get("k05", win + 60), 1.6, 640, 350),
                                                 K(m["наверх"], 1.5, 640, 360)]}]},
        {"key": "home", "title": "ДОМОЙ", "sub": "столбиком наверх", "music": "morning", "clips": [
            {"a": m["наверх"], "b": up_end, "speed": [(m["наверх"] + 20, up_end, 3.0)], "fast": True,
             "fast_label": "×3", "cam": [K(m["наверх"], 1.3, 640, 400), K(up_end, 1.2, 640, 400)]},
            {"a": up_end, "b": m["конец"], "cam": [K(up_end, 1.15, 700, 450), K(VOF.get("n02", up_end) + 40, 1.35, 740, 500),
                                                    K(m["конец"], 1.5, 760, 520)]}]},
    ]
    if not yt:
        # Shorts: то же, но знакомство короче (с вопроса Кира).
        ch[0]["clips"][0]["a"] = VOF["t01"] - 6
        ch[0]["clips"][0]["cam"][0] = K(VOF["t01"] - 6, 1.3, 680, 450)
    return ch


HOOK = {"a": M["укус"] - 60, "b": M["укус"] + 60,
        "cam": [K(M["укус"] - 60, 1.7, 640, 390), K(M["укус"], 2.0, 640, 390), K(M["укус"] + 60, 2.2, 640, 390)],
        "shake": [(M["укус"] - 4, M["укус"] + 50, 10.0)]}

SPEAKER = {"yt_hook": "kir"}
for k in list(VOF) + ["k03", "k04", "t04"]:
    SPEAKER[k] = {"n": "nar", "t": "tim", "k": "kir"}[k[0]]

WORD = {"t01": {"blind": 0.1, "hear": 1.5, "light": 3.6, "stone": 5.0}, "t02": {"deep": 0.1},
        "t04": {"three": 1.3}}


def fight_voices(tl):
    """Реплики боя без облачков: «Вот он!» — червь показался, совет Тима — в начале драки, «Ай!» — на укусе."""
    out = []
    t_worm = E.out_time(tl, M["червь"] + 20)
    t_fight = E.out_time(tl, M["бой"] + 6)
    t_bite = E.out_time(tl, M["укус"])
    if t_worm is not None:
        out.append((t_worm, "k03"))
    if t_fight is not None:
        out.append((t_fight, "t04"))
    if t_bite is not None:
        out.append((t_bite - 0.1, "k04"))
    return out


def worm_events(tl, at, add, sfx, chs):
    # Факты о черве — по фразам Тима.
    facts = [("blind", "СЛЕПОЙ"), ("hear", "СЛЫШИТ ШУМ"), ("light", "БОИТСЯ СВЕТА"), ("stone", "НЕ ГРЫЗЁТ КАМЕНЬ")]
    end = (at("t01") or 0) + E.vdur("t01") + 0.6
    for i, (w, txt) in enumerate(facts):
        t = at("t01", w, 0.0)
        if t is not None:
            add(t, end - t, "callout", text=txt, color=WORM_PINK, row=i, icon=None)
    add(at("t02", "deep", 0.2), 2.6, "shout", lines=["ГЛУБЖЕ 25 КЛЕТОК"], y=0.14, small=True, color=E.ORANGE)
    # Шорох, укус, бой.
    t03 = at("t03")
    if t03 is not None:
        add(t03 + 0.8, 4.0, "rustle")
    for t, key in tl["voices"]:
        if key == "k03":
            add(t + 0.1, 2.4, "shout", lines=["БОЛЬШОЙ ЧЕРВЬ!"], y=0.12, color=WORM_PINK)
        if key == "k04":
            add(t, 1.2, "shout", lines=["АЙ!"], y=0.14)
            sfx.append((t, "hit", {"vol": 0.7}))
        if key == "t04":
            add(at("t04", "three", 0.0), 2.8, "counter3")
    # Добыча — по фразе Тима; числа — состав клубка в игре (giant_worm.gd: _drop_ore, WORM_FISH).
    t05 = at("t05")
    if t05 is not None:
        loot = [("УГОЛЬ ×4", (150, 150, 165)), ("МЕДЬ ×4", (230, 140, 80)), ("ЖЕЛЕЗО ×3", (205, 175, 160)),
                ("КРИСТАЛЛ!", (120, 230, 240))]
        for i, (txt, col) in enumerate(loot):
            add(t05 + 0.1 + i * 0.6, 4.6 - i * 0.6, "callout", text=txt, color=col, row=i, icon=None)
            sfx.append((t05 + 0.1 + i * 0.6, "pop", {"f0": 700 + 80 * i}))
        add(t05 + 2.9, 2.2, "shout", lines=["+4 РЫБКИ"], y=0.14, small=True, color=E.YEL)
        sfx.append((t05 + 2.9, "ding", {}))


# ------------------------------------------------------------------ ГЛУБИНОМЕР

def depth_at(s):
    """Глубина котиков (клетки) по кадру записи."""
    m = M
    if s <= m["шахта"]:
        return 0.0
    if s <= m["дно"]:
        return DEPTH * (s - m["шахта"]) / max(1, m["дно"] - m["шахта"])
    if s <= m["наверх"]:
        return float(DEPTH)
    top = VOF.get("n02", m["конец"] - 150) - 60
    return max(0.0, DEPTH * (1 - (s - m["наверх"]) / max(1, top - m["наверх"])))


def gauge(r, img, t, sg, j, cam, rect):
    if sg.kind != "raw" or sg.part == "hook":
        return
    t_show = getattr(r, "_gauge_t", None)
    if t_show is None:
        vt = {k: tt for tt, k in r.tl["voices"]}
        r._gauge_t = t_show = vt.get("t02", 0) + 0.3
    if t < t_show:
        return
    a = min(1.0, (t - t_show) / 0.5)
    x0, y0, rw, rh = rect
    big = rw > 1200
    gx = x0 + rw - (70 if big else 56)
    gy0 = y0 + (150 if big else 165)      # в Shorts ниже значков «РАПИД» и «×2,5»
    gy1 = y0 + rh - (150 if big else 120)
    w = 22 if big else 18
    d = ImageDraw.Draw(img, "RGBA")
    al = int(220 * a)
    d.rounded_rectangle((gx - w, gy0 - 10, gx + w, gy1 + 10), radius=w, fill=E.INK + (int(190 * a),),
                        outline=(255, 255, 255, int(90 * a)), width=2)
    zy = gy0 + (gy1 - gy0) * WORM_ZONE / DEPTH
    d.rounded_rectangle((gx - w + 6, zy, gx + w - 6, gy1 + 4), radius=w - 6, fill=(200, 60, 80, al))
    for k in range(0, DEPTH + 1, 5):
        yy = gy0 + (gy1 - gy0) * k / DEPTH
        d.line((gx - w - 8, yy, gx - w, yy), fill=(255, 255, 255, al), width=2)
    dep = depth_at(getattr(r, "cur_s", 0))
    yy = gy0 + (gy1 - gy0) * dep / DEPTH
    d.polygon([(gx - w - 22, yy - 12), (gx - w - 4, yy), (gx - w - 22, yy + 12)], fill=E.YEL + (al,), outline=E.INK)
    lab = E.text_img(f"{int(round(dep))}", "bahn", 40 if big else 34, E.YEL, stroke=5, wdth=80)
    E.place(img, lab, gx - w - 24 - lab.width / 2, yy, alpha=a)
    cap = E.text_img("ГЛУБИНА", "bahn", 24, E.SNOWC, stroke=4, wdth=86)
    E.place(img, cap, min(gx, x0 + rw - cap.width / 2 - 6), gy0 - 34, alpha=a)
    worm = E.text_img("ЧЕРВЬ", "bahn", 22, WORM_PINK, stroke=4, wdth=86)
    E.place(img, worm, min(gx, x0 + rw - worm.width / 2 - 6), gy1 + 34, alpha=a)


def ev_rustle(self, img, lt, dur, p, cam, rect):
    """«Шурх-шурх» справа: дуги звука и слово, плывущее к котикам."""
    x0, y0, rw, rh = rect
    out = E.ease_in((lt - (dur - 0.4)) / 0.4)
    cx, cy = x0 + rw * 0.92, y0 + rh * 0.62
    d = ImageDraw.Draw(img, "RGBA")
    for k in range(3):
        ph = (lt * 0.9 + k / 3) % 1.0
        rr = 40 + 220 * ph
        a = int(200 * (1 - ph) * (1 - out))
        d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 140, 220, fill=WORM_PINK + (a,), width=6)
    for k, word in enumerate(["шурх", "шурх…"]):
        st = 0.3 + k * 0.9
        if lt < st:
            continue
        e = E.ease_out((lt - st) / 1.2)
        im = E.text_img(word, "black", 64 if rw > 1200 else 54, WORM_PINK, 8, shadow=4)
        E.place(img, im, cx - 120 - 260 * e, cy - 60 - k * 70 + 10 * math.sin(lt * 6), rot=8 * math.sin(lt * 4 + k),
                alpha=min(1, (lt - st) / 0.2) * (1 - out))


def ev_counter3(self, img, lt, dur, p, cam, rect):
    """Счёт ударов: 1 · 2 · 3 → ОТСКОК!"""
    x0, y0, rw, rh = rect
    out = E.ease_in((lt - (dur - 0.3)) / 0.3)
    cx, cy = x0 + rw / 2, y0 + rh * 0.16
    items = ["1", "2", "3", "ОТСКОК!"]
    step = 0.45
    xs = [-210, -120, -30, 150] if rw > 1200 else [-190, -110, -30, 130]
    for k, txt in enumerate(items):
        st = k * step
        if lt < st:
            continue
        e = E.ease_out_back((lt - st) / 0.25, 2.2)
        col = E.YEL if k < 3 else E.RED
        im = E.text_img(txt, "black", 84 if rw > 1200 else 66, col, 9, shadow=4)
        E.place(img, im, cx + xs[k] * (1 if rw > 1200 else 0.9), cy, scale=0.4 + 0.6 * e, alpha=1 - out)


# ------------------------------------------------------------------ НАСТРОЙКА

def raw_frame(n):
    """Кадр записи n (RGB)."""
    import subprocess
    out = VID / "motion" / "frames" / f"raw_{n}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(E.FF), "-v", "error", "-y", "-ss", f"{n / E.SFPS:.4f}", "-i", str(VID / "raw" / f"{TAKE}.avi"),
                    "-frames:v", "1", str(out)], check=True)
    return Image.open(out).convert("RGB")


def thumbs():
    """Превью A/B (1280×720) и обложка Shorts (1080×1920) из кадров новой записи → motion/."""
    import yt_art as YA
    out = VID / "motion"
    cats = [("tim_work", 0.10, 0.62, False), ("kira_stand", 0.90, 0.62, False)]
    coil = raw_frame(M["укус"] - 50)       # червь свернулся над котиками
    bite = raw_frame(M["укус"] + 2)        # укус
    YA.thumbnail(coil, (650, 262), 1.9, ["ОХОТА", "НА ЧЕРВЯ!"], str(out / "thumb_a.jpg"), cats=cats,
                 sticker_text="БОСС!", sticker_at=(0.79, 0.62))
    YA.thumbnail(bite, (650, 320), 2.4, ["ЧЕРВЬ", "АТАКУЕТ!"], str(out / "thumb_b.jpg"), cats=cats[:1],
                 sticker_text="АЙ!", sticker_at=(0.80, 0.70))
    YA.thumbnail(coil, (640, 300), 2.75, ["ОХОТА", "НА", "ЧЕРВЯ!"], str(out / "thumb_shorts.jpg"),
                 cats=[("tim_work", 0.25, 0.30, False), ("kira_stand", 0.75, 0.30, False)],
                 sticker_text="ПОД ЗЕМЛЁЙ", sticker_at=(0.5, 0.60), size=(1080, 1920), lines_y=0.08,
                 line_size=170, accent_line=2)
    for name in ("thumb_a.jpg", "thumb_b.jpg", "thumb_shorts.jpg"):
        print(out / name)


def setup():
    import worm_director as WD
    E.VID = VID
    E.RAW = VID / "raw" / f"{TAKE}.avi"
    E.OUT = VID / "motion"
    E.MARKS = D
    E.VO = dict(VOF)
    E.SPEAKER = SPEAKER
    E.WORD = WORD
    E.CHAPTERS = chapters("youtube")
    E.SHORTS = chapters("shorts")
    E.HOOK = HOOK
    E.OUTRO_LEN = 10.0
    E.LINES = lambda: WD.LINES
    E.TRACK = None
    E.PROJECT = "worm_hunt_motion"
    E.SHORTS_NAME = "worm_hunt_shorts_v"
    E.CLOCK_LABEL = None
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL), "nar": ("РАССКАЗЧИЦА", (150, 200, 255))}
    E.GAME_VOL = {"hook": 1.0, "fight": 1.0, "rustle": 0.9}
    E.GAME_VOL_DEFAULT = 0.75
    E.HOOK_TEXT = ["ЧЕРВЬ", "АТАКУЕТ!"]
    E.HOOK_SHOUT_AT = 0.9
    E.HOOK_SAY = WD.LINES["yt_hook"]
    E.OUTRO_Q = "ПОНРАВИЛАСЬ ОХОТА?"
    E.OUTRO_SAY = WD.LINES["yt_outro"]
    E.OUTRO_CATS = ("tim_work", "kira_stand")
    E.OUTRO_TIMES = (3.0, 3.9, 5.3)
    E.EXTRA_VOICES = fight_voices
    E.PROJECT_EVENTS = worm_events
    E.PROJECT_OVERLAY = gauge
    for name, fn in [("ev_rustle", ev_rustle), ("ev_counter3", ev_counter3)]:
        setattr(E.Renderer, name, fn)


if __name__ == "__main__":
    setup()
    if sys.argv[1:2] == ["thumbs"]:
        thumbs()
        sys.exit(0)
    E.main()
