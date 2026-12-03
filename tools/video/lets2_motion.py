"""Монтаж летсплея «Мур-Глитч вдвоём», серия 2 — «Полёт на котолёте» (vizavi_motion,
docs/video_lets_play_2.md) на движке kosmo_motion.py.

    python tools/video/lets2_director.py --mode movie --take q3     # запись
    python tools/video/lets2_motion.py plan   [youtube|shorts]
    python tools/video/lets2_motion.py stills youtube 10 20.5 …
    python tools/video/lets2_motion.py audio  [youtube|shorts]
    python tools/video/lets2_motion.py video youtube --part 1/4     # …/4 — параллельно
    python tools/video/lets2_motion.py join   [youtube|shorts]
    python tools/video/lets2_motion.py srt youtube
    python tools/video/lets2_motion.py thumbs

Нить ролика — **готовность котолёта**: груз (доска склада игры, камера крупнее) → котолёт собран →
крепость (шкала «Палатка → Форт → Замок → Цитадель», сила — замер игры) → шесть дуг ядра
(кружки загораются по меткам, у смесей — формула) → бак (процент как на карточке игры:
90 с от последней дуги) → красная кнопка → Снег.
"""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402
import lets_motion as L1  # noqa: E402  (подписи панелей серии 1)

ROOT = E.ROOT
VID = ROOT / "videos" / "lets-play-2"
TAKE = "q3"
SKY = (150, 200, 255)
SNOWB = (220, 236, 255)

D = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
M = {name: int(f) for name, f, *_ in D["marks"] if f is not None}
VOF = {k: int(f) for k, f in D.get("vo", [])}
K = E.K


def _log(name):
    for e in D.get("log", []):
        if e and e[0] == name:
            return e
    return None


def _lines():
    import lets2_director as LD
    out = dict(LD.LINES)
    out.update({k: v[1] for k, v in LD.EXTRA.items()})
    return out


LINES = _lines()
def fort():
    e = _log("крепость") or [None, 0, ""]
    return int(e[1] or 0), str(e[2] or "")


def word(key, w):
    text = LINES[key].lower()
    i = text.find(w.lower())
    if i < 0:
        return 0.0
    d = E.vdur(key)
    return 0.15 + (d - 0.4) * (i / max(1, len(text)))


WORDS = {"b01": ["железо"], "b03": ["шифт"], "c01": ["построить"], "c03": ["ядро"],
         "c04": ["отряд"], "d03": ["каменный"], "e02": ["уголь", "медь", "кристалл"],
         "e03": ["жёлтый", "голубой"], "e04": ["пурпурная", "шесть"], "f02": ["девяносто"], "g01": ["кнопку"],
         "h01": ["ушанки"]}


def _words():
    return {k: {w: word(k, w) for w in ws} for k, ws in WORDS.items()}


# ------------------------------------------------------------------ ГЛАВЫ
def chapters(mode):
    m, v = M, VOF
    yt = mode == "youtube"
    ch = [
        {"key": "morning", "title": "СЕРИЯ 2: ПОЛЁТ", "sub": "утро второго дня", "music": "morning", "clips": [
            {"a": m["старт"] - 2, "b": m["добыча"],
             "cam": [K(m["старт"] - 2, 1.2, 640, 380), K(v["a01"] + 10, 1.4, 640, 380), K(m["доска"], 1.1, 640, 360),
                     K(v["a02"], 1.3, 640, 360), K(vend("a02"), 1.3, 640, 360), K(v["a03"], 1.35, 640, 380),
                     K(m["добыча"], 1.3, 640, 380)]}]},
        {"key": "gather", "title": "ДОБЫЧА", "sub": "Тим — за железом, Кир — наверх", "music": "jumps", "clips": [
            {"a": m["добыча"], "b": m["груз"],
             "speed": [(m["добыча"] + 15, m["железо"] - 40, 4.0), (m["железо"] + 140, m["груз"] - 10, 4.0)],
             "fast": True, "fast_label": "×4",
             "cam": [K(m["добыча"], 1.3, 640, 400), K(m["железо"], 1.45, 640, 400), K(m["груз"], 1.3, 640, 380)]}]},
        {"key": "cargo", "title": "ГРУЗ СОБРАН", "sub": "Shift + клик — в сундук", "music": "lunch", "clips": [
            {"a": m["груз"], "b": m["котолёт"], "speed": [(v["b03"] + 40, m["котолёт"] - 120, 2.5)],
             "quiet_speed": True,
             "cam": [K(m["груз"], 1.3, 640, 380), K(v["b04"] - 20, 1.3, 640, 360), K(m["котолёт"], 1.2, 640, 360)]}]},
        {"key": "rocket", "title": "КОТОЛЁТ", "sub": "строим ракету", "music": "gondola", "clips": [
            {"a": m["котолёт"], "b": m["крепость"],
             "cam": [K(m["котолёт"], 1.2, 640, 360), K(m["котолёт"] + 50, 1.0, 640, 360),
                     K(v["c02"], 1.25, 640, 330), K(v["c04"] + 40, 1.2, 640, 340), K(m["крепость"], 1.1, 640, 350)]}]},
        {"key": "fort", "title": "КРЕПОСТЬ", "sub": "башни, стены и фонари", "music": "descent", "clips": [
            {"a": m["крепость"], "b": m["ядро"], "speed": [fort_speed(3.0)],
             "fast": True, "fast_label": "стройка ×3",
             "cam": [K(m["крепость"], 1.05, 640, 360), K(m["замок"], 1.05, 640, 360), K(m["ядро"], 1.15, 640, 360)]}]},
        {"key": "rainbow", "title": "РАДУГА", "sub": "шесть дуг ядра", "music": "lunch", "clips": [
            {"a": m["ядро"], "b": m["ночь"],
             "cam": [K(m["ядро"], 1.2, 640, 380), K(m["дуга-R"], 1.35, 620, 400), K(m["дуга-M"], 1.35, 620, 400),
                     K(m["ночь"], 1.1, 640, 370)]}]},
        {"key": "night", "title": "ПОСЛЕДНЯЯ НОЧЬ", "sub": "бак заправляется 90 секунд", "music": "race", "clips": [
            {"a": m["ночь"], "b": m["бой"] + 60,
             "cam": [K(m["ночь"], 1.0, 640, 370), K(m["отряд"], 1.0, 640, 370), K(m["бой"] + 60, 1.15, 640, 380)]},
            {"a": m["бой"] + 60, "b": v["f06"] - 6, "speed": [(m["бой"] + 70, m["почти"] - 20, 4.0)],
             "fast": True, "fast_label": "×4",
             "cam": [K(m["бой"] + 60, 1.1, 640, 380), K(v["f06"] - 6, 1.1, 640, 380)]},
            {"a": v["f06"] - 6, "b": m["бак"] + 20, "speed": [(vend("f06") + 8, m["бак"] - 10, 3.0)],
             "quiet_speed": True,
             "cam": [K(v["f06"] - 6, 1.1, 640, 380), K(m["бак"] + 20, 1.2, 640, 380)]},
            {"a": m["бак"] + 20, "b": m["кабина"],
             "cam": [K(m["бак"] + 20, 1.2, 640, 380), K(v["f07"], 1.35, 640, 360), K(m["кабина"], 1.3, 640, 360)]}]},
        {"key": "flight", "title": "ПОЛЁТ", "sub": "курс — Снег", "music": "race", "clips": [
            {"a": m["кабина"], "b": m["снег"], "speed": [(m["отсчёт"] + 20, m["полёт"] - 95, 2.2)], "quiet_speed": True,
             "cam": [K(m["кабина"], 1.9, 640, 330), K(m["отсчёт"], 1.9, 640, 330), K(m["полёт"] - 5, 2.1, 640, 320),
                     K(m["полёт"] + 15, 1.0, 640, 360), K(m["снег"], 1.0, 640, 360)]}]},
        {"key": "snow", "title": "СНЕГ", "sub": "снежная планета", "music": "outro", "clips": [
            {"a": m["снег"], "b": m["конец"],
             "cam": [K(m["снег"], 1.0, 640, 360), K(v["h01"] - 6, 1.6, 560, 400), K(v["h02"] - 6, 1.6, 700, 400),
                     K(v["h03"] - 6, 1.6, 640, 400), K(m["конец"], 1.7, 640, 400)]}]},
    ]
    if not yt:
        ch = shorts_cut(ch)
    return ch


def vend(key, pad=0):
    """Кадр записи, где кончается реплика key."""
    return int(VOF[key] + E.vdur(key) * E.SFPS) + pad


def shorts_cut(ch):
    """Shorts (< 3 мин): джамп-каты лишних реплик (a03/a04, b02, c03, h03/h04), добыча ×10,
    стройка ×8, паузы радуги ×3, ночь ×10, полёт быстрее."""
    m, v = M, VOF
    out = [dict(c, clips=[dict(x) for x in c["clips"]]) for c in ch]
    # Утро: «летим на котолёте» и доска; роли расскажет подпись главы «Добыча».
    mo = out[0]["clips"][0]
    mo["a"], mo["b"] = v["a01"] - 4, vend("a02", 10)
    # Добыча ×10, b01 — целиком в нормальной скорости.
    g = out[1]["clips"][0]
    g["speed"] = [(m["добыча"] + 15, m["железо"] - 40, 10.0), (vend("b01", 4), m["груз"] - 10, 10.0)]
    g["fast_label"] = "×10"
    # Груз: с реплики Тима «всё в сундук» (без b02).
    cg = out[2]["clips"][0]
    cg["a"] = v["b03"] - 20
    cg["speed"] = [(v["b03"] + 40, m["котолёт"] - 120, 3.0)]
    # Котолёт: без c03 (про ядро скажет e01).
    r = out[3]["clips"][0]
    out[3]["clips"] = [dict(r, b=vend("c02", 8)), dict(r, a=v["c04"] - 8)]
    # Крепость ×8.
    f = out[4]["clips"][0]
    f["speed"] = [fort_speed(8.0)]
    f["fast_label"] = "×8"
    # Радуга: паузы между репликами ×3 (дуги загораются в них же — не вырезать).
    rb = out[5]["clips"][0]
    rb["speed"] = [(vend("e01", 4), v["e02"] - 4, 3.0), (vend("e03", 4), v["e04"] - 4, 3.0)]
    rb["quiet_speed"] = True
    rb["b"] = vend("e04", 12)
    # Ночь ×10, хвост заправки ×5.
    n1 = out[6]["clips"][1]
    n1["speed"] = [(m["бой"] + 70, m["почти"] - 20, 10.0)]
    n1["fast_label"] = "×10"
    out[6]["clips"][2]["speed"] = [(vend("f06", 8), m["бак"] - 10, 5.0)]
    # Полёт: отсчёт ×8, полёт после «мы летим» ×2.
    fl = out[7]["clips"][0]
    fl["speed"] = [(m["отсчёт"] + 20, m["полёт"] - 95, 8.0), (vend("g02", 6), m["снег"] - 20, 2.0)]
    # Снег: кончаем на «первый полёт — получилось!» (подписка — в концовке).
    out[8]["clips"][0]["b"] = vend("h02", 20)
    # Камера «на говорящего» — там, где говорят; добыча, стройка, бой и полёт — общим планом.
    for ci, k in [(0, 0), (2, 0), (3, 1), (5, 0), (6, 0), (6, 2), (6, 3), (8, 0)]:
        c = out[ci]["clips"][k]
        c["cam"] = talk_cam(c["a"], c["b"], c["cam"])
    # Доска склада открыта (a02, b04) — окно игры целиком, не облачко.
    mo["cam"] = [x for x in mo["cam"] if x["f"] < m["доска"] - 2]
    mo["cam"] += [K(m["доска"] - 2, mo["cam"][-1]["z"], mo["cam"][-1]["x"], mo["cam"][-1]["y"]),
                  K(m["доска"] + 8, 1.0, 640, 360), K(mo["b"], 1.0, 640, 360)]
    cg["cam"] = [x for x in cg["cam"] if x["f"] < v["b04"] - 30]
    cg["cam"] += [K(v["b04"] - 30, cg["cam"][-1]["z"], cg["cam"][-1]["x"], cg["cam"][-1]["y"]),
                  K(v["b04"] - 18, 1.0, 640, 360), K(cg["b"], 1.0, 640, 360)]
    # Котолёт: окно → сборка корпуса → «Ого!» — Кир и ракета в одном кадре.
    r1 = out[3]["clips"][0]
    r1["cam"] = [K(r1["a"], 1.0, 640, 360), K(r1["a"] + 50, 1.0, 700, 360), K(v["c02"] - 12, 1.0, 700, 360),
                 K(v["c02"] + 6, 0.9, 530, 400), K(r1["b"], 0.9, 530, 400)]
    return out


def fort_speed(k):
    """Стройку ускорить после реплик Кира и Тима (d01, d02), чтобы голоса шли как есть."""
    a = int(VOF["d02"] + E.vdur("d02") * E.SFPS) + 8
    b = M["замок"] - 10
    return (min(a, b - 30), b, k)


HOOK_A = M["отряд"] + 10
HOOK = {"a": HOOK_A, "b": HOOK_A + 120, "cam": [K(HOOK_A, 1.55, 700, 420), K(HOOK_A + 120, 1.75, 700, 420)],
        "shake": [(HOOK_A + 30, HOOK_A + 60, 5.0)]}

SPEAKER = {"yt_hook": "kir"}


def _init_speakers():
    import lets2_director as LD
    for k, who in LD.SPEAKER.items():
        SPEAKER[k] = "tim" if who == LD.TIM else "kir"


# ------------------------------------------------------------------ ОБЛАЧКА (Shorts)
def bubble_boxes():
    from scipy import ndimage
    cache = VID / "motion" / f"bubbles_{TAKE}.json"
    if cache.exists():
        return json.loads(cache.read_text(encoding="utf-8"))
    out = {}
    tmp = VID / "motion" / "frames"
    tmp.mkdir(parents=True, exist_ok=True)
    for key, f in VOF.items():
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
    boxes = bubble_boxes()
    lines = sorted((f, k) for k, f in VOF.items() if a <= f < b and k in boxes)
    if not lines:
        return base

    def aim(k):
        x0, y0, x1, y1 = boxes[k]
        z = max(1.0, min(1.4, 560 / (x1 - x0 + 70)))
        return z, (x0 + x1) / 2, min(560, (y0 + y1) / 2 + 95)

    z, x, y = aim(lines[0][1])
    keys = [K(a, z, x, y)]
    for f, k in lines:
        z2, x2, y2 = aim(k)
        if f - 12 > keys[-1]["f"]:
            keys.append(K(f - 12, keys[-1]["z"], keys[-1]["x"], keys[-1]["y"]))
        keys.append(K(max(keys[-1]["f"] + 1, f + 6), z2, x2, y2))
    keys.append(K(max(keys[-1]["f"] + 1, b), keys[-1]["z"], keys[-1]["x"], keys[-1]["y"]))
    return keys


# ------------------------------------------------------------------ НАДПИСИ
ARC_ORDER = [("R", "КРАСНАЯ", (232, 72, 58), "уголь"), ("Y", "ЖЁЛТАЯ", (255, 220, 80), "красный + зелёный"),
             ("G", "ЗЕЛЁНАЯ", (120, 210, 110), "медь"), ("C", "ГОЛУБАЯ", (110, 220, 230), "зелёный + синий"),
             ("B", "СИНЯЯ", (90, 130, 240), "кристалл"), ("M", "ПУРПУРНАЯ", (220, 100, 220), "красный + синий")]


def lp2_events(tl, at, add, sfx, chs):
    yt = tl["mode"] == "youtube"
    starts = sorted(t0 for _, t0 in tl.get("chapter_t", []))

    def till(t, dur):
        if t is None:
            return dur
        nxt = [s for s in starts if s > t + 0.5]
        return min(dur, nxt[0] - t - 0.2) if nxt else dur

    ot = lambda f: E.out_time(tl, f)
    # Утро: список груза — на доске игры (камера крупнее), своих полосок не надо.
    add(at("a03", off=0.2), 3.0, "callout", text="КИР ▲ БРЁВНА, ЯБЛОКИ, ЦВЕТЫ", color=E.YEL, row=1, icon=None)
    add(at("a04", off=0.2), 3.0, "callout", text="ТИМ ▼ ЖЕЛЕЗО В ШАХТЕ", color=E.LILAC, row=0, icon=None)
    t = at("b01", "железо", -0.1)
    if t is not None:
        add(t, 2.4, "shout", lines=["ЖЕЛЕЗО!"], y=0.10, small=True, color=SKY)
    add(at("b03", "шифт", -0.1), 3.0, "callout", text="SHIFT + КЛИК — ВСЯ СТОПКА", color=SKY, row=0, icon=None)
    t = at("b04")
    if t is not None:
        add(t + 0.2, 2.2, "shout", lines=["ГРУЗ СОБРАН!"], y=0.10, color=E.GREEN)
    # Котолёт.
    add(at("c01", "построить", -0.1), 2.0, "key", letter="ЛКМ", text="построить котолёт", y=0.11)
    tr = ot(M["котолёт"] + 150)   # корпус собрался (сборка ~4 с после клика)
    if tr is not None:
        add(tr, 2.4, "shout", lines=["КОТОЛЁТ!"], y=0.10, color=E.ORANGE)
        sfx.append((tr, "ding", {}))
    add(at("c03", "ядро", -0.1), 3.4, "callout", text="БАК: РАДУЖНОЕ ЯДРО + 6 ДУГ", color=E.YEL, row=1, icon=None)
    add(at("c04", "отряд", -0.1), 3.4, "callout", text="ЗАПРАВКА = ПОСЛЕДНЯЯ НОЧЬ", color=E.RED, row=0, icon=None)
    # Крепость.
    f, name = fort()
    t = at("d03", "каменный", -0.3)
    if t is not None:
        add(t, till(t, 4.0), "fort", value=f, name=name)
        sfx.append((t + 1.2, "ding", {}))
    # Радуга: кружки загораются по меткам, у смесей — формула.
    t0 = at("e01")
    tm = ot(M["дуга-M"])
    if t0 is not None and tm is not None:
        ph = []
        for code, _, _, _ in ARC_ORDER:
            tt = ot(M[f"дуга-{code}"] + 8)
            ph.append((tt, code))
            if tt is not None:
                sfx.append((tt, "pop", {"f0": 700 + 70 * len(ph)}))
        add(t0 + 0.4, till(t0, tm + 3.0 - t0), "arcs", phases=ph)
    # Ночь.
    tn = ot(M["ночь"])
    if tn is not None:
        add(tn + 2.4, 2.4, "warn", text="ПОСЛЕДНЯЯ НОЧЬ!")
    ta = ot(M["отряд"])
    if ta is not None:
        add(ta + 0.2, 3.2, "callout", text="ОТРЯД ГЛЮКА: 3 НИНДЗЯ + ТЕНИ", color=E.RED, row=1, icon=None)
    add(at("f04", off=0.5), 3.0, "callout", text="ЗАМОК ДЕРЖИТ ОТРЯД СНАРУЖИ", color=E.GREEN, row=0, icon=None)
    tb = ot(M["дуга-M"] + 4)
    te = ot(M["бак"])
    if tb is not None and te is not None:
        # Бак — как в игре: 90 с игрового времени от последней дуги; кадр записи под
        # временем ролика — по сетке (время ролика нелинейно из-за ускорений).
        grid = [(ot(f), f) for f in range(M["дуга-M"], M["бак"] + 60, 6)]
        add(tb + 1.0, te - tb + 2.0, "fuel", grid=[g for g in grid if g[0] is not None], f0=M["дуга-M"])
    tf = at("f07")
    if tf is not None:
        add(tf - 0.2, 2.2, "shout", lines=["БАК ПОЛОН!"], y=0.10, color=E.GREEN)
    # Полёт.
    add(at("g01", "кнопку", -0.1), 2.0, "key", letter="E", text="красная кнопка", y=0.11)
    tl0 = ot(M["полёт"])
    if tl0 is not None:
        sfx.append((tl0, "whoosh", {"up": True, "vol": 0.6}))
    # Снег.
    ts = ot(M["снег"])
    if ts is not None:
        add(ts + 2.4, 3.2, "callout", text="ПОСАДКА! СНЕГ, ЛЁД И ЁЛОЧКИ", color=SNOWB, row=0, icon=None)
    add(at("h01", "ушанки", -0.1), 3.0, "callout", text="УШАНКИ · ВАРЕЖКИ · ВАЛЕНКИ", color=E.YEL, row=0, icon=None)
    t = at("h04", off=0.2)
    if t is not None:
        add(t, 3.4, "callout", text="СЕРИЯ 3: СНЕЖНАЯ ПЛАНЕТА", color=SKY, row=0, icon=None)


# ------------------------------------------------------------------ ГРАФИКА
def _panel(w, h):
    pan = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(pan)
    d.rounded_rectangle((0, 0, w - 1, h - 1), radius=22, fill=E.INK + (215,), outline=(255, 255, 255, 90), width=3)
    return pan, d


def _place_side(img, pan, lt, dur, rect, right=True):
    x0, y0, rw, rh = rect
    big = rw > 1200
    a = min(1.0, lt / 0.3) * (1 - E.ease_in((lt - (dur - 0.3)) / 0.3))
    e = E.ease_out(lt / 0.35)
    if big:
        cx = (x0 + rw - 36 - pan.width / 2 + 60 * (1 - e)) if right else (x0 + 36 + pan.width / 2 - 60 * (1 - e))
        cy = y0 + 150 + pan.height / 2
        sc = 1.0
    else:
        sc = min(1.45, (rw - 40) / pan.width)
        cx = x0 + rw / 2
        cy = y0 + rh - 16 - pan.height * sc / 2 + 40 * (1 - e)
    E.place(img, pan, cx, cy, scale=sc, alpha=a)


FORT_LEVELS = [(0, "ПАЛАТКА"), (30, "ФОРТ"), (80, "ЗАМОК"), (150, "ЦИТАДЕЛЬ")]


def ev_fort(self, img, lt, dur, p, cam, rect):
    """Шкала крепости: полоска растёт до замера игры, метки уровней, итог крупно."""
    W_, H_ = 520, 150
    pan, d = _panel(W_, H_)
    tt = L1._txt("КРЕПОСТЬ", 30, E.YEL, "black")
    pan.alpha_composite(tt, (20, 12))
    grow = E.ease_out((lt - 0.2) / 1.2)
    val = p["value"] * grow
    bx0, bx1, by = 20, W_ - 20, 70
    d.rounded_rectangle((bx0, by, bx1, by + 26), radius=12, fill=(50, 56, 74, 255))
    frac = min(1.0, val / 150.0)
    col = E.GREEN if p["value"] >= 80 else E.YEL
    if frac > 0:
        d.rounded_rectangle((bx0, by, bx0 + (bx1 - bx0) * frac, by + 26), radius=12, fill=col + (255,))
    for v0, nm in FORT_LEVELS:
        x = bx0 + (bx1 - bx0) * v0 / 150.0
        d.line((x, by - 6, x, by + 32), fill=(255, 255, 255, 140), width=2)
        lab = L1._txt(nm, 18, E.SNOWC)
        pan.alpha_composite(lab, (int(min(W_ - lab.width - 4, x + 4)), by + 32))
    num = L1._txt(f"{int(round(val))}", 30, E.SNOWC, "black")
    pan.alpha_composite(num, (W_ - 20 - num.width, 10))
    _place_side(img, pan, lt, dur, rect, right=True)
    if lt > 1.5 and p.get("name"):
        big = rect[2] > 1200
        e = E.ease_out_back((lt - 1.5) / 0.35, 2.0)
        s = E.text_img(p["name"].upper(), "black", 70 if big else 60, E.YEL, 8, shadow=4)
        E.place(img, s, rect[0] + rect[2] / 2, rect[1] + rect[3] * 0.14, scale=0.5 + 0.5 * e,
                alpha=min(1.0, (lt - 1.5) / 0.2) * (1 - E.ease_in((lt - (dur - 0.3)) / 0.3)))


def ev_arcs(self, img, lt, dur, p, cam, rect):
    """Шесть дуг ядра: кружок загорается в своей фазе; у смесей — «красный + зелёный»."""
    now = self._ev_t
    done = {code for tt, code in p["phases"] if tt is not None and now >= tt}
    last = None
    for tt, code in p["phases"]:
        if tt is not None and now >= tt:
            last = (tt, code)
    W_, H_ = 560, 170
    pan, d = _panel(W_, H_)
    tt_ = L1._txt(f"ДУГИ ЯДРА  {len(done)}/6", 30, E.YEL, "black")
    pan.alpha_composite(tt_, (20, 12))
    for k, (code, name, col, recipe) in enumerate(ARC_ORDER):
        cx = 52 + k * 91
        cy = 84
        lit = code in done
        r = 26
        pulse = 1.0
        if last and last[1] == code:
            pulse = 1.0 + 0.25 * max(0.0, 1 - (now - last[0]) / 0.5)
        rr = r * pulse
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=(col if lit else (70, 76, 92)) + (255,),
                  outline=(255, 255, 255, 200 if lit else 80), width=3)
    if last:
        code = last[1]
        rec = next(x for x in ARC_ORDER if x[0] == code)
        lab = L1._txt(f"{rec[1]} — {rec[3]}", 26, rec[2] if code not in ("B",) else (160, 190, 255))
        pan.alpha_composite(lab, (int(W_ / 2 - lab.width / 2), 124))
    _place_side(img, pan, lt, dur, rect, right=True)


FUEL_SEC = 90.0   # Voyage: заправка от последней дуги до полного бака, с игрового времени


def ev_fuel(self, img, lt, dur, p, cam, rect):
    """Бак котолёта: процент — как на карточке игры (кадр записи → 90 с заправки)."""
    now = self._ev_t
    grid = p["grid"]
    f = grid[-1][1]
    for (t0, f0), (t1, f1) in zip(grid, grid[1:]):
        if t0 <= now <= t1:
            f = f0 + (f1 - f0) * (now - t0) / max(1e-6, t1 - t0)
            break
    else:
        if now < grid[0][0]:
            f = grid[0][1]
    frac = min(1.0, max(0.0, (f - p["f0"]) / (FUEL_SEC * E.SFPS)))
    W_, H_ = 440, 100
    pan, d = _panel(W_, H_)
    tt = L1._txt("БАК КОТОЛЁТА", 28, E.YEL, "black")
    pan.alpha_composite(tt, (20, 10))
    pct = L1._txt(f"{int(round(frac * 100))}%", 30, E.GREEN if frac >= 1 else E.SNOWC, "black")
    pan.alpha_composite(pct, (W_ - 20 - pct.width, 8))
    d.rounded_rectangle((20, 58, W_ - 20, 82), radius=11, fill=(50, 56, 74, 255))
    if frac > 0:
        d.rounded_rectangle((20, 58, 20 + (W_ - 40) * frac, 82), radius=11,
                            fill=(E.GREEN if frac >= 1 else E.ORANGE) + (255,))
    _place_side(img, pan, lt, dur, rect, right=True)


# ------------------------------------------------------------------ ПРЕВЬЮ
def raw_frame(n):
    out = VID / "motion" / "frames" / f"raw_{n}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(E.FF), "-v", "error", "-y", "-ss", f"{n / E.SFPS:.4f}", "-i", str(E.RAW), "-frames:v", "1",
                    str(out)], check=True)
    return Image.open(out).convert("RGB")


THUMB_A = (M["отряд"] + 40, (680, 374), 1.45)
THUMB_B = (M["полёт"] + 60, (640, 290), 1.7)


def thumbs():
    import yt_art as YA
    out = VID / "motion"
    cats = [("tim_stand", 0.10, 0.62, False), ("kira_stand", 0.90, 0.62, False)]
    a = raw_frame(THUMB_A[0])
    b = raw_frame(THUMB_B[0])
    YA.thumbnail(a, THUMB_A[1], THUMB_A[2], ["ПОСЛЕДНЯЯ НОЧЬ", "ПЕРЕД ВЗЛЁТОМ!"], str(out / "thumb_a.jpg"),
                 cats=cats, sticker_text="СЕРИЯ 2", sticker_at=(0.78, 0.62), lines_y=0.12, line_size=104)
    YA.thumbnail(b, THUMB_B[1], THUMB_B[2], ["МЫ ПОЛЕТЕЛИ", "НА КОТОЛЁТЕ!"], str(out / "thumb_b.jpg"), cats=cats,
                 sticker_text="В СНЕГ", sticker_at=(0.78, 0.62))
    YA.thumbnail(a, (640, 360), 2.2, ["ПОЛЁТ НА", "КОТОЛЁТЕ!"], str(out / "thumb_shorts.jpg"),
                 cats=[("tim_stand", 0.25, 0.30, False), ("kira_stand", 0.75, 0.30, False)],
                 sticker_text="СЕРИЯ 2", sticker_at=(0.5, 0.60), size=(1080, 1920), lines_y=0.08,
                 line_size=140, accent_line=1)
    for name in ("thumb_a.jpg", "thumb_b.jpg", "thumb_shorts.jpg"):
        print(out / name)


# ------------------------------------------------------------------ НАСТРОЙКА
def setup():
    _init_speakers()
    E.VID = VID
    E.RAW = VID / "raw" / f"{TAKE}.avi"
    E.OUT = VID / "motion"
    E.voice_file = lambda key: VID / "voice" / f"{key}.mp3"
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
    E.PROJECT = "lets_play_2_motion"
    E.SHORTS_NAME = "lets_play_2_shorts_v"
    E.CLOCK_LABEL = None
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL)}
    E.GAME_VOL = {"hook": 0.9, "night": 0.95, "flight": 1.0}
    E.GAME_VOL_DEFAULT = 0.75
    E.HOOK_TEXT = ["ПОСЛЕДНЯЯ", "НОЧЬ!"]
    E.HOOK_SHOUT_AT = 0.6
    E.HOOK_SAY = LINES["yt_hook"]
    E.OUTRO_Q = "ПОНРАВИЛОСЬ?"
    E.OUTRO_SAY = LINES["yt_outro"]
    E.OUTRO_CATS = ("tim_stand", "kira_stand")
    E.OUTRO_TIMES = (2.4, 3.3, 4.4)
    E.PROJECT_EVENTS = lp2_events
    for name, fn in [("ev_fort", ev_fort), ("ev_arcs", ev_arcs), ("ev_fuel", ev_fuel)]:
        setattr(E.Renderer, name, fn)


if __name__ == "__main__":
    setup()
    if sys.argv[1:2] == ["thumbs"]:
        thumbs()
    else:
        E.main()
