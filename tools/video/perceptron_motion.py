"""Перемонтаж «Перцептрона Розенблатта» по методике vizavi_motion (docs/video_perceptron_motion.md).

    python tools/video/neuron_director.py --mode movie --take n3    # запись videos/perceptron/raw/n3.avi
    python tools/video/perceptron_motion.py plan   [youtube|shorts]
    python tools/video/perceptron_motion.py stills youtube 10 20.5 …
    python tools/video/perceptron_motion.py audio  [youtube|shorts]
    python tools/video/perceptron_motion.py video youtube --part 1/3   # …2/3, 3/3 — параллельно
    python tools/video/perceptron_motion.py join   [youtube|shorts]
    python tools/video/perceptron_motion.py srt youtube
    python tools/video/perceptron_motion.py thumbs

Движок — kosmo_motion.py. Нить ролика — **лента времени** 1958 → 1969 → 1986 → сегодня и
**схема перцептрона**: входы, рычаги-веса «за» и «против», порог и дверь; на уроках веса
меняются прямо на схеме, счётчик ошибок растёт и останавливается на трёх.
"""
import json
import math
from pathlib import Path
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "perceptron"
TAKE = "n3"
SKY = (150, 200, 255)
PLUS = (124, 227, 139)
MINUS = (255, 138, 122)
GREY = (140, 148, 168)

D = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
M = {name: int(f) for name, f, *_ in D["marks"]}
VOF = {k: int(f) for k, f in D.get("vo", [])}
K = E.K

# Слова внутри реплик (секунды от начала файла; по огибающей голоса).
WORD = {"n01": {"year": 0.2, "rosen": 2.8, "perc": 5.6, "learns": 7.6},
        "n02": {"mark": 0.2, "cells": 1.8, "weights": 3.62, "cats": 7.0, "motors": 9.6},
        "n03": {"two": 0.8, "za": 2.42, "protiv": 6.5, "off": 11.02},
        "n04": {"sum": 2.04, "against": 3.94, "thr": 6.04},
        "n06": {"rule": 2.3, "nobody": 4.6},
        "n08": {"year": 0.2, "cant": 4.78, "line": 7.28, "two": 9.88},
        "n10": {"layer": 0.16, "hidden": 1.8, "lamp": 4.1},
        "n11": {"y1986": 3.6, "today": 5.42, "ours": 8.5},
        "t04": {"rule": 2.68, "up": 6.08, "bell": 8.4},
        "t05": {"error": 4.2, "down": 6.4, "change": 8.8},
        "t06": {"plus": 1.68},
        "t09": {"error": 3.72},
        "t10": {"two": 0.12, "small": 1.84, "only_a": 4.8},
        "k10": {"only_b": 1.0, "lamp": 3.1},
        "k11": {"a": 0.28, "b": 2.0, "a_off": 3.04}}

HISTORY = [("1958", "ПЕРЦЕПТРОН"), ("1969", "ПРЕДЕЛ ОДНОГО СЛОЯ"), ("1986", "СКРЫТЫЕ СЛОИ"),
           ("СЕГОДНЯ", "МИЛЛИАРДЫ ВЕСОВ")]


# ------------------------------------------------------------------ МОНТАЖНЫЙ ЛИСТ

def chapters(mode):
    m = M
    v = VOF
    yt = mode == "youtube"
    n10 = v.get("n10", m["свет"]) - 12
    ch = [
        {"key": "intro", "title": "ПЕРЦЕПТРОН", "sub": "Розенблатт, 1958", "music": "lunch", "clips": [
            {"a": m["старт"] + 2, "b": m["стройка"],
             "cam": [K(m["старт"] + 2, 1.0, 640, 360), K(v["n02"], 1.25, 620, 420), K(v["n02"] + 300, 1.45, 620, 430),
                     K(v["t01"], 1.5, 640, 420), K(m["стройка"], 1.25, 640, 390)]}]},
        {"key": "build", "title": "СОБИРАЕМ ИЗ БЛОКОВ", "sub": "рычаги-веса «за» и «против»", "music": "jumps", "clips": [
            {"a": m["стройка"], "b": m["построили"], "speed": [(m["стройка"], m["построили"], 4.0)], "fast": True,
             "fast_label": "×4", "cam": [K(m["стройка"], 1.15, 640, 380), K(m["построили"], 1.15, 640, 380)]},
            {"a": m["построили"], "b": m["уроки"],
             "cam": [K(m["построили"], 1.15, 640, 380), K(v["n03"] + 90, 1.3, 600, 400),
                     K(m["уроки"], 1.25, 620, 400)]}]},
        {"key": "lessons", "title": "УРОКИ", "sub": "правило Розенблатта", "music": "gondola", "clips": [
            {"a": m["уроки"], "b": m["ночь"],
             "cam": [K(m["уроки"], 1.25, 620, 400), K(v["t04"], 1.35, 600, 400), K(v["k04"], 1.3, 640, 400),
                     K(v["t05"] + 60, 1.4, 620, 400), K(v["n06"], 1.2, 640, 380), K(m["ночь"], 1.15, 640, 380)]}]},
        {"key": "night", "title": "НОЧНАЯ ПРОВЕРКА", "sub": "фантом у двери", "music": "night", "clips": [
            {"a": m["ночь"], "b": m["выключатель"],
             "cam": [K(m["ночь"], 1.15, 640, 380), K(v["k07"], 1.4, 600, 400), K(v["t07"] + 60, 1.3, 600, 400),
                     K(m["выключатель"], 1.2, 640, 380)]}]},
        {"key": "xor", "title": "ПРОХОДНОЙ ВЫКЛЮЧАТЕЛЬ", "sub": "чип «Нейрон» учится сам", "music": "cave", "clips": [
            {"a": m["выключатель"], "b": m["стройка2"],
             "cam": [K(m["выключатель"], 1.2, 640, 380), K(v["k08"] + 60, 1.35, 640, 400),
                     K(m["стройка2"], 1.3, 640, 400)]},
            {"a": m["стройка2"], "b": m["учим-xor"], "speed": [(m["стройка2"], m["учим-xor"], 4.0)], "fast": True,
             "fast_label": "×4", "cam": [K(m["стройка2"], 1.3, 640, 400), K(m["учим-xor"], 1.3, 640, 400)]},
            {"a": m["учим-xor"], "b": m["xor-много"],
             "cam": [K(m["учим-xor"], 1.15, 640, 380), K(m["учим-xor"] + 60, 1.0, 640, 360),
                     K(m["xor-много"], 1.0, 640, 360)]},
            {"a": m["xor-много"], "b": m["xor-итог"], "speed": [(m["xor-много"], m["xor-итог"], 4.0)], "fast": True,
             "fast_label": "ещё 16 уроков ×4", "cam": [K(m["xor-много"], 1.0, 640, 360), K(m["xor-итог"], 1.0, 640, 360)]}]},
        {"key": "minsky", "title": "1969", "sub": "Минский и Пейперт", "music": "night", "clips": [
            {"a": m["xor-итог"], "b": m["стройка3"],
             "cam": [K(m["xor-итог"], 1.0, 640, 360), K(v["n09"], 1.0, 640, 360), K(v["t10"], 1.35, 640, 400),
                     K(m["стройка3"], 1.3, 640, 400)]}]},
        {"key": "layers", "title": "ДВА СЛОЯ", "sub": "маленькая нейросеть из лучей", "music": "outro", "clips": [
            {"a": m["стройка3"], "b": n10, "speed": [(m["стройка3"], n10, 4.0)], "fast": True, "fast_label": "×4",
             "cam": [K(m["стройка3"], 1.3, 640, 400), K(n10, 1.3, 640, 400)]},
            {"a": n10, "b": m["конец"],
             "cam": [K(n10, 1.3, 640, 400), K(v["k11"], 1.4, 640, 400), K(v["t11"], 1.3, 640, 390),
                     K(v["n11"], 1.1, 640, 370), K(v["k12"], 1.35, 640, 400), K(m["конец"], 1.2, 640, 380)]}]},
    ]
    if not yt:
        ch = shorts_cut(ch)
    return ch


# Облачко реплики в записи n3: центр по x (px записи) — сюда смотрит узкая камера Shorts.
BUBBLE_X = {"t03": 607, "k02": 546, "t04": 606, "k03": 463, "k04": 463, "t05": 516, "k05": 461, "t06": 461,
            "k06": 460, "k07": 568, "t07": 622, "k11": 821, "t11": 714, "k12": 821}


def talk_cam(a, b, lines, z=1.3, y=370, start=None):
    """Камера Shorts «на говорящего»: держит облачко реплики и переводится к следующему."""
    keys = [K(a, z, start or BUBBLE_X.get(lines[0], 640), y)]
    prev = keys[0]["x"]
    for key in lines:
        f = VOF.get(key)
        if f is None or not (a < f < b) or key not in BUBBLE_X:
            continue
        x = BUBBLE_X[key]
        keys.append(K(max(keys[-1]["f"] + 1, f - 12), z, prev, y))
        keys.append(K(f + 8, z, x, y))
        prev = x
    keys.append(K(max(keys[-1]["f"] + 1, b), z, prev, y))
    return keys


def shorts_cut(ch):
    """Shorts (< 3 мин): только рассказ про 1958, уроки без пояснения рассказчицы, выключатель —
    с ошибки чипа, без разговора о двух слоях до стройки (схему объясняет рассказчица)."""
    m = M
    v = VOF
    fr = lambda key: int(E.vdur(key) * E.SFPS)
    out = [dict(c, clips=[dict(x) for x in c["clips"]]) for c in ch]
    out[0]["clips"] = [{"a": m["старт"] + 2, "b": v["n02"] - 4,
                        "cam": [K(m["старт"] + 2, 1.1, 620, 400), K(v["n02"] - 4, 1.4, 620, 430)]}]
    out[1]["clips"][0]["speed"] = [(m["стройка"], m["построили"], 6.0)]
    out[1]["clips"][0]["fast_label"] = "×6"
    out[1]["clips"][1]["b"] = v["t03"] - 6
    out[1]["clips"][1]["cam"] = [K(m["построили"], 1.15, 640, 380), K(v["n03"] + 90, 1.3, 600, 400),
                                 K(v["t03"] - 6, 1.25, 620, 400)]
    l1b, l2a, l2b = v["k03"] - 6, v["k04"] - 8, v["n06"] + fr("n06") + 15
    out[2]["clips"] = [{"a": m["уроки"], "b": l1b, "cam": talk_cam(m["уроки"], l1b, ["k02", "t04"])},
                       {"a": l2a, "b": l2b, "cam": talk_cam(l2a, l2b, ["k04", "t05", "k05", "t06", "k06"])}]
    out[3]["clips"][0]["b"] = v["t07"] - 4
    out[3]["clips"][0]["cam"] = talk_cam(m["ночь"], v["t07"] - 4, ["k07"], start=600)
    out[4]["clips"] = [{"a": v["t09"] - 10, "b": m["xor-много"],
                        "cam": [K(v["t09"] - 10, 1.0, 640, 360), K(m["xor-много"], 1.0, 640, 360)]},
                       {"a": m["xor-много"], "b": m["xor-итог"], "speed": [(m["xor-много"], m["xor-итог"], 8.0)],
                        "fast": True, "fast_label": "ещё 16 уроков ×8",
                        "cam": [K(m["xor-много"], 1.0, 640, 360), K(m["xor-итог"], 1.0, 640, 360)]}]
    out[5]["clips"] = [{"a": m["xor-итог"], "b": v["n09"] - 30,
                        "cam": [K(m["xor-итог"], 1.0, 640, 360), K(v["n09"] - 30, 1.0, 640, 360)]}]
    lay = out[6]["clips"]
    lay[0]["speed"] = [(m["стройка3"], lay[0]["b"], 6.0)]
    lay[0]["fast_label"] = "×6"
    lay[1]["b"] = v["t12"] - 30
    lay[1]["cam"] = talk_cam(lay[1]["a"], lay[1]["b"], ["k11", "t11", "k12"], start=640)
    return out


HOOK_A = VOF["k07"] - 20
HOOK = {"a": HOOK_A, "b": HOOK_A + 120,
        "cam": [K(HOOK_A, 1.35, 600, 330), K(HOOK_A + 120, 1.6, 590, 320)]}

SPEAKER = {"yt_hook": "kir"}
for _k in VOF:
    SPEAKER[_k] = {"n": "nar", "t": "tim", "k": "kir"}[_k[0]]


# ------------------------------------------------------------------ СОБЫТИЯ

def perc_states(at):
    """Состояния схемы двери по репликам: веса, горящие входы, дверь, вердикт, ошибки."""
    s = []

    def put(t, **kw):
        if t is not None:
            s.append((t, kw))
    put(at("n03", "two", -0.1), bell=0, foe=0, err=0)
    put(at("n03", "za", -0.1), hi="za")
    put(at("n03", "protiv", -0.1), hi="protiv")
    put(at("n03", "off", -0.1), hi=None)
    put(at("n04", "sum", -0.1), hi="sum")
    put(at("n04", "thr", -0.1), hi="thr")
    put(at("t03", off=0.0), hi=None)
    # Урок 1: звонок, весов нет → закрыто, а надо открыть.
    put(at("k02", off=0.0), lit_b=True, lit_f=False, door=False, verdict="err")
    put(at("t04", "rule", -0.1), err=1, rule="up")
    put(at("t04", "bell", -0.1), bell=1)
    # Урок 2: звонок → открыто, верно.
    put(at("k03", off=0.6), lit_b=True, lit_f=False, door=True, verdict="ok", rule=None)
    # Урок 3: звонок и фантом → открыто зря.
    put(at("k04", off=2.0), lit_b=True, lit_f=True, door=True, verdict="err")
    put(at("t05", "error", -0.1), err=2, rule="down")
    put(at("t05", "change", -0.1), bell=0, foe=-1)
    # Урок 4: звонок без фантома → закрыто, а надо открыть.
    put(at("k05", off=1.2), lit_b=True, lit_f=False, door=False, verdict="err", rule=None)
    put(at("t06", off=0.0), err=3, rule="up")
    put(at("t06", "plus", -0.1), bell=1)
    # Уроки 5 и 6: всё верно.
    put(at("k06", off=0.2), lit_b=True, lit_f=False, door=True, verdict="ok", rule=None)
    put(at("k06", off=2.0), lit_b=True, lit_f=True, door=False, verdict="ok")
    put(at("n06", "rule", -0.1), found=True)
    s.sort(key=lambda x: x[0])
    return s


def perc_events(tl, at, add, sfx, chs):
    yt = tl["mode"] == "youtube"
    # Лента времени: 1958 — в начале, 1969 — Минский, 1986 и сегодня — в финале.
    add(at("n01", "year", -0.1), 6.0, "history", hi=0, upto=1)
    add(at("n01", "rosen", -0.05), 4.0, "callout", text="ФРЭНК РОЗЕНБЛАТТ", color=SKY, row=0, icon=None)
    for i, (w, txt, col) in enumerate([("mark", "МАШИНА «МАРК I»", E.YEL), ("cells", "400 ФОТОЭЛЕМЕНТОВ", SKY),
                                       ("weights", "ВЕСА — РУЧКИ НА МОТОРЧИКАХ", E.ORANGE)]):
        t = at("n02", w, -0.05)
        if t is not None:
            add(t, (at("n02") or 0) + 7.0 - t, "callout", text=txt, color=col, row=i, icon=None)
    add(at("n02", "motors", -0.05), 2.0, "shout", lines=["МОТОРЧИКИ — КОТИКИ!"], y=0.14, small=True)
    # Схема перцептрона: от рычагов-весов до конца уроков.
    t0 = at("n03", "two", -0.2)
    t_end = E.out_time(tl, M["ночь"])
    if t0 is not None and t_end is not None:
        st = perc_states(at)
        add(t0, t_end - t0 - 0.3, "perc", states=st)
        for t, kw in st:
            if "verdict" in kw:
                sfx.append((t, "ding" if kw["verdict"] == "ok" else "hit", {} if kw["verdict"] == "ok" else {"vol": 0.4}))
            if "bell" in kw or "foe" in kw:
                sfx.append((t, "pop", {"f0": 900}))
    add(at("n06", "nobody", -0.05), 2.8, "callout", text="ВЕСА НАШЛИСЬ ИЗ ПРИМЕРОВ", color=PLUS, row=0, icon=None)
    # Ночь.
    add(at("k07", off=0.4), 1.8, "shout", lines=["ЗАПЕРТО!"], y=0.16, color=E.RED)
    add(at("t07", off=0.2), 3.0, "callout", text="ВРАГ «ПРОТИВ» ПЕРЕВЕШИВАЕТ", color=MINUS, row=0, icon=None)
    # Выключатель: таблица и счётчик уроков чипа.
    tx0 = E.out_time(tl, M["учим-xor"])
    txm = E.out_time(tl, M["xor-много"])
    tx1 = E.out_time(tl, M["xor-итог"])
    t_k = at("k08", off=2.5) if at("k08") is not None else at("t09", off=-0.4)
    add(t_k, 4.5, "callout", text="ПРОХОДНОЙ = «ИСКЛЮЧАЮЩЕЕ ИЛИ»", color=E.YEL, row=0, icon=None)
    # Уроки чипа видны в его собственном окне (веса, порог, ошибки) — поверх только счётчик на ускорении.
    if txm is not None and tx1 is not None:
        add(txm, tx1 - txm, "xor", keys=[(txm, 4, 2), (tx1, 20, 17)])
    add(at("t09", "error", -0.05), 1.6, "shout", lines=["ОШИБКА!"], y=0.16, color=E.RED, small=True)
    add(at("k09", off=0.2), 2.4, "shout", lines=["20 УРОКОВ — 17 ОШИБОК"], y=0.14, small=True, color=E.ORANGE)
    # 1969: Минский и Пейперт — одной чертой не разделить.
    n08 = at("n08")
    if n08 is not None:
        add(n08 - 0.1, 6.0, "history", hi=1, upto=2)
        add(at("n08", "cant", -0.1), E.vdur("n08") - WORD["n08"]["cant"] + (4.0 if yt else 1.2), "plot",
            t_line=at("n08", "line", -0.1), t_two=at("n08", "two", -0.1))
    # Два слоя: схема.
    t10 = at("t10", "small", -0.1)
    n10 = at("n10")
    if t10 is not None:
        add(t10, (n10 or t10) + 6.5 - t10, "layers",
            ph=[at("t10", "small", -0.1), at("t10", "only_a", -0.1), at("k10", "only_b", -0.1),
                at("k10", "lamp", -0.1), at("n10", "hidden", -0.1)])
    elif n10 is not None:
        # Shorts: без разговора Тима и Кира — схема собирается по словам рассказчицы.
        add(n10, E.vdur("n10") + 1.0, "layers",
            ph=[n10, n10 + 0.3, n10 + 0.6, at("n10", "lamp", -0.1), at("n10", "hidden", -0.1)])
    # Свет: таблица переключений по словам Кира.
    for w, txt, col in [("a", "A — СВЕТ", E.YEL), ("b", "A + B — ТЕМНО", GREY), ("a_off", "B — СВЕТ", E.YEL)]:
        t = at("k11", w, -0.05)
        if t is not None:
            add(t, (at("k11") or 0) + 5.6 - t, "callout", text=txt, color=col,
                row={"a": 2, "b": 1, "a_off": 0}[w], icon=None)
    # 1986 и сегодня.
    if at("n11") is not None:
        add(at("n11", "y1986", -0.1), 2.0, "history", hi=2, upto=3)
        add(at("n11", "today", -0.1), 5.6, "history", hi=3, upto=4)
        add(at("n11", "ours", 0.0), 2.6, "shout", lines=["ПОЧТИ КАК НАШ!"], y=0.16, small=True, color=E.YEL)
    add(at("k12", off=0.1), 2.6, "winner", text="НЕЙРОСЕТЬ ИЗ ЛУЧЕЙ!")


# ------------------------------------------------------------------ ГРАФИКА

def _panel(w, h, alpha=210):
    pan = Image.new("RGBA", (int(w), int(h)), (0, 0, 0, 0))
    ImageDraw.Draw(pan).rounded_rectangle((0, 0, int(w) - 1, int(h) - 1), radius=24, fill=E.INK + (alpha,),
                                          outline=(255, 255, 255, 90), width=3)
    return pan


def _fade(lt, dur, a=0.3):
    return min(1.0, lt / a) * (1 - E.ease_in((lt - (dur - a)) / a))


def _put(img, pan, rect, where="tl", lt=0.0, dur=1.0):
    x0, y0, rw, rh = rect
    big = rw > 1200
    sc = 1.0 if big else min(1.0, (rw - 30) / pan.width)
    w, h = pan.width * sc, pan.height * sc
    if not big:
        # Shorts: облачка героев — в верхней половине узкого кадра, схемы — внизу.
        cx, cy = x0 + rw / 2, y0 + rh - 16 - h / 2
    elif where == "tl":
        cx, cy = x0 + 36 + w / 2, y0 + 36 + h / 2
    elif where == "tr":
        cx, cy = x0 + rw - 36 - w / 2, y0 + 36 + h / 2
    else:
        cx, cy = x0 + rw / 2, y0 + 36 + h / 2
    e = E.ease_out(lt / 0.35)
    E.place(img, pan, cx, cy - 30 * (1 - e), scale=sc, alpha=_fade(lt, dur))


def _txt(s, size=30, col=E.SNOWC, kind="bahn"):
    key = ("pm", s, size, col, kind)
    if key not in E._txt:
        E._txt[key] = E.text_img(s, kind, size, col, wdth=86) if kind == "bahn" else E.text_img(s, kind, size, col, 5)
    return E._txt[key]


def ev_history(self, img, lt, dur, p, cam, rect):
    """Лента времени: годы по порядку, текущий — крупно и жёлтым."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    n = p["upto"]
    W_ = 1180 if big else 960
    pan = _panel(W_, 118)
    d = ImageDraw.Draw(pan)
    step = (W_ - 120) / 3
    for i, (year, what) in enumerate(HISTORY):
        cx = 60 + step * i
        on = i < n
        hi = i == p["hi"]
        if i > 0:
            d.line((cx - step + 18, 40, cx - 18, 40), fill=(E.YEL if on else (80, 86, 104)) + (255,), width=4)
        r = 15 if hi else 11
        d.ellipse((cx - r, 40 - r, cx + r, 40 + r), fill=(E.YEL if hi else (E.SNOWC if on else (80, 86, 104))) + (255,),
                  outline=E.INK)
        if on:
            y_im = _txt(year, 34 if hi else 28, E.YEL if hi else E.SNOWC, "black")
            pan.alpha_composite(y_im, (int(cx - y_im.width / 2), 58))
            w_im = _txt(what, 22, E.SNOWC if hi else GREY)
            if hi:
                pan.alpha_composite(w_im, (int(min(max(cx - w_im.width / 2, 8), W_ - w_im.width - 8)), 4))
    sc = 1.0 if big else min(1.0, (rw - 30) / W_)
    a = _fade(lt, dur)
    E.place(img, pan, x0 + rw / 2, (y0 + rh - 80) if big else (y0 + 16 + 118 * sc / 2), scale=sc, alpha=a)


def _weight_pill(w):
    if w > 0:
        return E.pill("ЗА +1", "black", 26, E.INK, PLUS, padx=12, pady=4)
    if w < 0:
        return E.pill("ПРОТИВ", "black", 26, E.INK, MINUS, padx=12, pady=4)
    return E.pill("0", "black", 26, E.INK, GREY, padx=16, pady=4)


def ev_perc(self, img, lt, dur, p, cam, rect):
    """Схема перцептрона двери: входы → веса → Σ ≥ 1 → дверь; ошибки и правило Розенблатта."""
    now = self._ev_t
    st = {"bell": 0, "foe": 0, "err": 0, "hi": None, "lit_b": False, "lit_f": False, "door": None,
          "verdict": None, "rule": None, "found": False}
    t_verdict = -9
    for t, kw in p["states"]:
        if now >= t:
            st.update(kw)
            if "verdict" in kw:
                t_verdict = t
    W_, H_ = 640, 300
    pan = _panel(W_, H_)
    d = ImageDraw.Draw(pan)
    ys = (92, 208)
    for k, (name, lit, w) in enumerate([("ЗВОНОК", st["lit_b"], st["bell"]), ("ВРАГ", st["lit_f"], st["foe"])]):
        y = ys[k]
        col = E.YEL if lit else (90, 96, 116)
        d.ellipse((22, y - 15, 52, y + 15), fill=col + (255,), outline=E.SNOWC, width=2)
        pan.alpha_composite(_txt(name, 28, E.SNOWC if lit else GREY), (60, y - 16))
        wp = _weight_pill(w)
        hi = (st["hi"] == "za" and w >= 0) or (st["hi"] == "protiv")
        line_col = PLUS if w > 0 else (MINUS if w < 0 else (90, 96, 116))
        d.line((200, y, 390, 150), fill=line_col + (255,), width=6 if w else 3)
        pan.alpha_composite(wp, (int(250 - wp.width / 2), int(y - wp.height / 2 + (-18 if k == 0 else 18))))
        if hi and st["hi"] in ("za", "protiv"):
            d.rounded_rectangle((250 - wp.width / 2 - 6, y - wp.height / 2 + (-18 if k == 0 else 18) - 6,
                                 250 + wp.width / 2 + 6, y + wp.height / 2 + (-18 if k == 0 else 18) + 6),
                                radius=12, outline=E.YEL + (255,), width=3)
    # Σ ≥ 1.
    hs = st["hi"] in ("sum", "thr")
    d.ellipse((380, 110, 460, 190), fill=(40, 46, 64, 255), outline=(E.YEL if hs else E.SNOWC) + (255,), width=4)
    sig = _txt("Σ≥1", 30, E.YEL if st["hi"] == "thr" else E.SNOWC, "black")
    pan.alpha_composite(sig, (int(420 - sig.width / 2), int(150 - sig.height / 2)))
    d.line((460, 150, 500, 150), fill=E.SNOWC + (255,), width=4)
    # Дверь.
    door = st["door"]
    dcol = PLUS if door else ((150, 110, 80) if door is False else (110, 116, 136))
    d.rounded_rectangle((505, 92, 560, 208), radius=8, fill=dcol + (255,), outline=E.SNOWC, width=3)
    lab = "ОТКРЫТО" if door else ("ЗАКРЫТО" if door is False else "ДВЕРЬ")
    li = _txt(lab, 20, E.SNOWC)
    pan.alpha_composite(li, (int(532 - li.width / 2), 214))
    # Вердикт урока.
    if st["verdict"] and now - t_verdict < 3.2:
        ok = st["verdict"] == "ok"
        v = E.pill("ВЕРНО" if ok else "ОШИБКА", "black", 26, E.INK, PLUS if ok else MINUS, padx=12, pady=4)
        pan.alpha_composite(v, (int(532 - v.width / 2), 40))
    # Ошибки и правило.
    er = _txt(f"ОШИБОК: {st['err']}", 26, E.YEL if st["err"] else GREY, "black")
    pan.alpha_composite(er, (22, 12))
    rule = {"up": "не открыла, когда надо → горящим вес ВВЕРХ",
            "down": "открыла зря → горящим вес ВНИЗ"}.get(st["rule"])
    if st["found"]:
        rule = "ПРАВИЛО НАЙДЕНО: звонок — за, враг — против"
    if rule:
        ri = _txt(rule, 22, E.YEL if st["found"] else E.SNOWC)
        pan.alpha_composite(ri, (int(W_ / 2 - ri.width / 2), H_ - 34))
    _put(img, pan, rect, "tr", lt, dur)


def ev_xor(self, img, lt, dur, p, cam, rect):
    """Выключатель: таблица «надо» и счётчик уроков/ошибок чипа."""
    now = self._ev_t
    ks = [k for k in p["keys"] if k[0] is not None]
    lessons, mist = 0, 0
    for (ta, la, ma), (tb, lb, mb) in zip(ks, ks[1:]):
        if now >= ta:
            u = min(1.0, (now - ta) / max(0.01, tb - ta))
            lessons, mist = int(la + (lb - la) * u), int(ma + (mb - ma) * u)
    W_, H_ = 420, 300
    pan = _panel(W_, H_)
    d = ImageDraw.Draw(pan)
    heads = ["A", "B", "СВЕТ"]
    xs = [70, 150, 280]
    for x, h in zip(xs, heads):
        im = _txt(h, 28, E.YEL, "black")
        pan.alpha_composite(im, (int(x - im.width / 2), 14))
    rows = [(0, 0, 0), (1, 0, 1), (0, 1, 1), (1, 1, 0)]
    cur = lessons % 4
    for r, (a, b, out) in enumerate(rows):
        y = 64 + r * 40
        if r == cur and lessons < 20:
            d.rounded_rectangle((14, y - 4, W_ - 14, y + 34), radius=10, fill=(70, 80, 110, 255))
        for x, val in zip(xs, (a, b)):
            im = _txt(str(val), 28, E.SNOWC, "black")
            pan.alpha_composite(im, (int(x - im.width / 2), y))
        im = _txt("ГОРИТ" if out else "НЕТ", 26, E.YEL if out else GREY)
        pan.alpha_composite(im, (int(xs[2] - im.width / 2), y + 2))
    c = _txt(f"УРОКОВ: {lessons}   ОШИБОК: {mist}", 26, E.ORANGE if mist else E.SNOWC, "black")
    pan.alpha_composite(c, (int(W_ / 2 - c.width / 2), H_ - 58))
    _put(img, pan, rect, "tl", lt, dur)


def ev_plot(self, img, lt, dur, p, cam, rect):
    """«Да» и «нет» на квадрате: одна прямая не делит, две — делят."""
    now = self._ev_t
    W_, H_ = 360, 360
    pan = _panel(W_, H_)
    d = ImageDraw.Draw(pan)
    ox, oy, s = 70, 290, 220
    d.line((ox, oy, ox + s + 20, oy), fill=GREY + (255,), width=3)
    d.line((ox, oy, ox, oy - s - 20), fill=GREY + (255,), width=3)
    pa = _txt("A", 24, GREY)
    pan.alpha_composite(pa, (ox + s + 10, oy + 4))
    pb = _txt("B", 24, GREY)
    pan.alpha_composite(pb, (ox - 34, oy - s - 30))
    pts = [((0, 0), False), ((1, 0), True), ((0, 1), True), ((1, 1), False)]
    for (a, b), yes in pts:
        x, y = ox + 30 + a * (s - 60), oy - 30 - b * (s - 60)
        if yes:
            d.ellipse((x - 18, y - 18, x + 18, y + 18), fill=E.YEL + (255,), outline=E.INK, width=3)
        else:
            d.line((x - 15, y - 15, x + 15, y + 15), fill=MINUS + (255,), width=7)
            d.line((x - 15, y + 15, x + 15, y - 15), fill=MINUS + (255,), width=7)
    t_line, t_two = p.get("t_line"), p.get("t_two")
    if t_two is not None and now >= t_two:
        # Две черты отделяют обе жёлтые точки.
        e = E.ease_out((now - t_two) / 0.5)
        for (x1, y1, x2, y2) in [(ox, oy - 90, ox + 150, oy + 0), (ox + 70, oy - s, ox + s, oy - 70)]:
            d.line((x1, y1, x1 + (x2 - x1) * e, y1 + (y2 - y1) * e), fill=PLUS + (255,), width=6)
        tw = _txt("ДВЕ ЧЕРТЫ — ДЕЛЯТ!", 24, PLUS, "black")
        pan.alpha_composite(tw, (int(W_ / 2 - tw.width / 2), 12))
    elif t_line is not None and now >= t_line:
        # Одна черта крутится и не может отделить.
        ang = math.radians(20 + 140 * (0.5 + 0.5 * math.sin((now - t_line) * 2.2)))
        cx, cy = ox + s / 2, oy - s / 2
        dx, dy = math.cos(ang) * 200, math.sin(ang) * 200
        d.line((cx - dx, cy - dy, cx + dx, cy + dy), fill=MINUS + (255,), width=5)
        tw = _txt("ОДНОЙ ЧЕРТОЙ — НИКАК", 24, MINUS, "black")
        pan.alpha_composite(tw, (int(W_ / 2 - tw.width / 2), 12))
    _put(img, pan, rect, "tl", lt, dur)


def ev_layers(self, img, lt, dur, p, cam, rect):
    """Два слоя: A и B → «только A», «только B» (скрытые) → лампа."""
    now = self._ev_t
    ph = [t if t is not None else 1e9 for t in p["ph"]]
    W_, H_ = 560, 300
    pan = _panel(W_, H_)
    d = ImageDraw.Draw(pan)
    ins = [(70, 90, "A"), (70, 210, "B")]
    hid = [(280, 90, "только A"), (280, 210, "только B")]
    for x, y, n in ins:
        d.ellipse((x - 24, y - 24, x + 24, y + 24), fill=(60, 66, 84, 255), outline=E.SNOWC, width=3)
        im = _txt(n, 28, E.SNOWC, "black")
        pan.alpha_composite(im, (int(x - im.width / 2), int(y - im.height / 2)))
    show = [now >= ph[1], now >= ph[2]]
    for k, (x, y, n) in enumerate(hid):
        if not show[k]:
            continue
        hi = now >= ph[4]
        d.rounded_rectangle((x - 80, y - 26, x + 80, y + 26), radius=14, fill=(60, 66, 84, 255),
                            outline=(E.YEL if hi else MINUS) + (255,), width=4)
        im = _txt(n, 24, E.SNOWC)
        pan.alpha_composite(im, (int(x - im.width / 2), int(y - im.height / 2)))
        # «за» от своего входа, «против» (заслонка) — от чужого.
        own, other = ins[k], ins[1 - k]
        d.line((own[0] + 24, own[1], x - 80, y), fill=PLUS + (255,), width=5)
        d.line((other[0] + 24, other[1], x - 80, y + (-12 if k == 0 else 12)), fill=MINUS + (255,), width=3)
    if now >= ph[3]:
        lx, ly = 480, 150
        glow = 1 + 0.12 * math.sin(now * 6)
        d.ellipse((lx - 34 * glow, ly - 34 * glow, lx + 34 * glow, ly + 34 * glow), fill=E.YEL + (90,))
        d.ellipse((lx - 26, ly - 26, lx + 26, ly + 26), fill=E.YEL + (255,), outline=E.INK, width=3)
        for x, y, _ in hid:
            d.line((x + 80, y, lx - 26, ly), fill=E.YEL + (255,), width=5)
        im = _txt("ЛАМПА", 22, E.YEL, "black")
        pan.alpha_composite(im, (int(lx - im.width / 2), ly + 34))
    if now >= ph[4]:
        im = _txt("СКРЫТЫЙ СЛОЙ", 22, E.YEL, "black")
        pan.alpha_composite(im, (int(280 - im.width / 2), 8))
    if now >= ph[0]:
        im = _txt("ЗАСЛОНКА «НЕ» = МАЛЕНЬКИЙ ПЕРЦЕПТРОН", 20, E.SNOWC)
        pan.alpha_composite(im, (int(W_ / 2 - im.width / 2), H_ - 30))
    _put(img, pan, rect, "tr", lt, dur)


# ------------------------------------------------------------------ ПРЕВЬЮ

def raw_frame(n):
    import subprocess
    out = VID / "motion" / "frames" / f"raw_{n}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(E.FF), "-v", "error", "-y", "-ss", f"{n / E.SFPS:.4f}", "-i", str(E.RAW), "-frames:v", "1",
                    str(out)], check=True)
    return Image.open(out).convert("RGB")


def thumbs():
    import yt_art as YA
    out = VID / "motion"
    cats = [("tim_stand", 0.10, 0.62, False), ("kira_stand", 0.90, 0.62, False)]
    night = raw_frame(VOF["k07"] + 40)
    light = raw_frame(VOF["n11"] + 90)      # свет горит, облачков нет
    YA.thumbnail(night, (600, 330), 1.5, ["ДВЕРЬ НАУЧИЛАСЬ", "САМА!"], str(out / "thumb_a.jpg"), cats=cats,
                 sticker_text="НЕЙРОСЕТЬ", sticker_at=(0.78, 0.62), line_size=110)
    YA.thumbnail(light, (640, 330), 1.5, ["НЕЙРОСЕТЬ", "ИЗ ЛУЧЕЙ!"], str(out / "thumb_b.jpg"), cats=cats,
                 sticker_text="1958", sticker_at=(0.78, 0.62))
    YA.thumbnail(light, (640, 330), 2.7, ["ПЕРЦЕПТРОН", "ИЗ ЛУЧЕЙ"], str(out / "thumb_shorts.jpg"),
                 cats=[("tim_stand", 0.25, 0.30, False), ("kira_stand", 0.75, 0.30, False)],
                 sticker_text="1958", sticker_at=(0.5, 0.60), size=(1080, 1920), lines_y=0.08,
                 line_size=140, accent_line=1)
    for name in ("thumb_a.jpg", "thumb_b.jpg", "thumb_shorts.jpg"):
        print(out / name)


# ------------------------------------------------------------------ НАСТРОЙКА

def setup():
    import neuron_director as ND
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
    E.LINES = lambda: ND.LINES
    E.TRACK = None
    E.PROJECT = "perceptron_motion"
    E.SHORTS_NAME = "perceptron_shorts_v"
    E.CLOCK_LABEL = None
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL), "nar": ("РАССКАЗЧИЦА", SKY)}
    E.GAME_VOL = {"hook": 0.9, "night": 0.9}
    E.GAME_VOL_DEFAULT = 0.7
    E.HOOK_TEXT = ["ДВЕРЬ НАУЧИЛАСЬ", "САМА!"]
    E.HOOK_SHOUT_AT = 0.6
    E.HOOK_SAY = "Фантом прилетел — а дверь заперта, хоть звони!"
    E.OUTRO_Q = "ПОНРАВИЛАСЬ НЕЙРОСЕТЬ?"
    E.OUTRO_SAY = ("Понравилось, как котики собрали нейросеть из лучей? Ставь лайк и подписывайся на канал "
                   "Кирборг — дальше соберём что-нибудь ещё умнее!")
    E.OUTRO_CATS = ("tim_stand", "kira_stand")
    E.OUTRO_TIMES = (2.8, 3.7, 5.0)
    E.PROJECT_EVENTS = perc_events
    for name, fn in [("ev_history", ev_history), ("ev_perc", ev_perc), ("ev_xor", ev_xor), ("ev_plot", ev_plot),
                     ("ev_layers", ev_layers)]:
        setattr(E.Renderer, name, fn)


if __name__ == "__main__":
    setup()
    if sys.argv[1:2] == ["thumbs"]:
        thumbs()
        sys.exit(0)
    E.main()
