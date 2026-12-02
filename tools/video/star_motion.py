"""Перемонтаж «Звёздное зёрнышко» по методике vizavi_motion (docs/video_star_seed_motion.md).

    python tools/video/star_director.py --mode movie --take s4     # запись videos/star-seed/raw/s4.avi
    python tools/video/star_motion.py plan   [youtube|shorts]
    python tools/video/star_motion.py stills youtube 10 20.5 …
    python tools/video/star_motion.py audio  [youtube|shorts]
    python tools/video/star_motion.py video youtube --part 1/3   # …2/3, 3/3 — параллельно
    python tools/video/star_motion.py join   [youtube|shorts]
    python tools/video/star_motion.py srt youtube
    python tools/video/star_motion.py thumbs

Движок — kosmo_motion.py. Нить ролика — **свет зёрнышка**: белый луч → призма → цвета → глаза
Мурлита, потом красный луч → рычаг → часики-задержки → люки; оба пути разобраны схемами
прямо в кадре, по словам рассказчицы.
"""
import json
import math
from pathlib import Path
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "star-seed"
TAKE = "s4"
GREEN = (120, 220, 90)
CAT = (111, 245, 224)
SKY = (150, 200, 255)
WHITE = (250, 250, 255)
# Призма в голове Мурлита: красный уходит вверх к зеркалу и рычагу, зелёный и синий — в лампы-глаза.
RGB = [((240, 70, 70), "КРАСНЫЙ", "к рычагу"), ((90, 220, 100), "ЗЕЛЁНЫЙ", "глаз"), ((90, 140, 255), "СИНИЙ", "глаз")]
STAR_AT = (775, 108)    # звезда Мурлуга в окуляре телескопа (px записи)
MURRA_AT = (470, 270)   # зелёная планета Мурра в окуляре

D = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
M = {name: int(f) for name, f, *_ in D["marks"]}
VOF = {k: int(f) for k, f in D.get("vo", [])}
K = E.K
C = (640, 360)

# Слова внутри реплик (секунды от начала файла; по огибающей голоса).
WORD = {"n01": {"holes": 1.6, "murlit": 4.75},
        "t01": {"seed": 2.6},
        "n02": {"prism": 1.3, "colors": 2.6, "eyes": 3.7},
        "z05": {"home": 0.7},
        "n03": {"lever": 0.3, "delay": 2.0, "hatch": 3.9},
        "n04": {"scope": 4.0, "star": 5.0, "wink": 5.9, "murra": 6.6}}

# Люки открываются по очереди: рычаг → 0,5 + 0,5 с → люк 1 → 1 с → люк 2 → 1 с → люк 3 (сцена star_director).
CHAIN = [("РЫЧАГ", 0.0, "lever"), ("0,5 с", 0.5, "delay"), ("0,5 с", 1.0, "delay"), ("ЛЮК 1", 1.05, "hatch"),
         ("1 с", 2.05, "delay"), ("ЛЮК 2", 2.1, "hatch"), ("1 с", 3.1, "delay"), ("ЛЮК 3", 3.15, "hatch")]

# Облачко каждой реплики в записи s4: центр по x и низ (px записи) — сюда смотрит камера Shorts.
BUBBLE = {"z01": (688, 408), "t01": (465, 389), "z02": (806, 388), "k01": (614, 388), "z03": (813, 395),
          "c01": (553, 350), "z05": (581, 390), "c02": (440, 374), "k02": (760, 388), "z06": (581, 388),
          "z07": (864, 420), "t02": (572, 407)}
# Облачко Радужного кота уезжает вместе с ним (кот летит за Зелёнчиком): (кадр от начала реплики, x, низ).
BUBBLE_MOVES = {"c02": [(165, 440, 374), (195, 535, 312)]}


def talk_cam(a, b, keys, lines, z=1.35, dy=20):
    """Камера Shorts «на говорящего»: держит кадр на облачке реплики и коротко переводится
    к следующему (за ~0,7 с до/после её начала). keys — начальные ключи до первой реплики."""
    out = list(keys)
    prev = None
    for key in lines:
        f = VOF[key]
        x, y = BUBBLE[key]
        if prev is None:
            out.append(K(max(out[-1]["f"] + 1, f - 10), z, x, y + dy))
        else:
            out.append(K(max(out[-1]["f"] + 1, f - 12), z, *prev))
            out.append(K(f + 8, z, x, y + dy))
        prev = (x, y + dy)
        for df, mx, my in BUBBLE_MOVES.get(key, []):
            out.append(K(f + df, z, mx, my + dy))
            prev = (mx, my + dy)
    out.append(K(max(out[-1]["f"] + 1, b), z * 0.92, *prev))
    return out


def chapters(mode):
    m = M
    v = VOF
    yt = mode == "youtube"
    open0 = v["c03"] - 75                  # кот летит к рычагу
    bye0 = v["z07"] - 75                   # прощание у шахты
    ch = [
        {"key": "holes", "title": "ВЕЧНЫЕ НОРЫ", "sub": "глубоко под Мурградом", "music": "night", "clips": [
            {"a": m["старт"] + 4, "b": m["приход"],
             "cam": [K(m["старт"] + 4, 1.0, 640, 330), K(v["n01"] + 120, 1.08, 640, 370),
                     K(m["приход"], 1.2, 640, 400)]}]},
        {"key": "guest", "title": "ПУТНИК", "sub": "Зелёнчик хочет домой", "music": "cave", "clips": [
            {"a": m["приход"], "b": m["свет"],
             "cam": [K(m["приход"], 1.2, 700, 400), K(v["z01"], 1.55, 690, 420), K(v["t01"], 1.6, 620, 420),
                     K(v["z02"], 1.6, 690, 420), K(v["k01"], 1.6, 640, 420), K(m["свет"], 1.3, 640, 400)]}]},
        {"key": "light", "title": "МОЙ СВЕТ", "sub": "белый луч и призма", "music": "gondola", "clips": [
            {"a": m["свет"], "b": m["кот"],
             "cam": [K(m["свет"], 1.15, 640, 370), K(v["z04"], 1.3, 600, 400), K(m["пробуждение"], 1.15, 640, 340),
                     K(m["пробуждение"] + 40, 1.35, 640, 330), K(v["n02"], 1.25, 640, 340),
                     K(m["кот"], 1.15, 640, 350)],
             "shake": [(m["пробуждение"] - 2, m["пробуждение"] + 24, 6.0)]}]},
        {"key": "cat", "title": "РАДУЖНЫЙ КОТ", "sub": "дух Мурлита", "music": "lunch", "clips": [
            {"a": m["кот"], "b": open0,
             "cam": [K(m["кот"], 1.15, 640, 350), K(m["кот"] + 90, 1.3, 620, 330), K(v["c01"], 1.25, 640, 370),
                     K(v["c02"] + 120, 1.3, 600, 390), K(v["k02"], 1.2, 640, 380), K(open0, 1.15, 640, 370)]}]},
        {"key": "open", "title": "ЛЮКИ НА ЛУЧЕ", "sub": "рычаг и часики-задержки", "music": "descent", "clips": [
            {"a": open0, "b": bye0,
             "cam": [K(open0, 1.15, 640, 360), K(v["c03"], 1.3, 640, 340), K(m["рычаг"], 1.1, 640, 360),
                     K(m["рычаг"] + 100, 1.2, 700, 330), K(bye0, 1.15, 660, 360)]}]},
        {"key": "fly", "title": "ДОМОЙ", "sub": "элитры и фейерверки", "music": "jumps", "clips": [
            {"a": bye0, "b": m["телескоп"], "speed": [(m["взлёт"] + 4, m["взлёт"] + 26, 0.5)],
             "cam": [K(bye0, 1.3, 650, 400), K(v["z07"], 1.6, 660, 420), K(v["t02"] + 40, 1.6, 660, 420),
                     K(m["взлёт"] - 10, 1.25, 660, 370), K(m["взлёт"] + 20, 1.0, 640, 360),
                     K(m["небо"], 1.0, 640, 360), K(m["телескоп"], 1.1, 640, 340)]}]},
        {"key": "scope", "title": "ЗВЕЗДА МУРЛУГА", "sub": "телескоп Звёздочки", "music": "night", "clips": [
            {"a": m["телескоп"], "b": m["конец"],
             "cam": [K(m["телескоп"], 1.0, 640, 360), K(v["n04"] + 120, 1.1, 640, 350),
                     K(m["конец"], 1.2, 640, 340)]}]},
    ]
    if not yt:
        # Shorts: начало сразу с прихода Зелёнчика, сказка рассказчицы — короче.
        ch[0]["clips"][0]["a"] = v["n01"] - 4
        ch[0]["clips"][0]["cam"][0] = K(v["n01"] - 4, 1.1, 640, 350)
        # Узкий кадр: в разговорах камера переводится на того, кто говорит.
        g = ch[1]["clips"][0]
        g["cam"] = talk_cam(g["a"], g["b"], [K(g["a"], 1.2, 700, 420)], ["z01", "t01", "z02", "k01"])
        c = ch[3]["clips"][0]
        c["cam"] = talk_cam(c["a"], c["b"], [K(c["a"], 1.1, 640, 330), K(c["a"] + 60, 1.2, 600, 330)],
                            ["c01", "z05", "c02", "k02", "z06"])
        f = ch[5]["clips"][0]
        bye = talk_cam(f["a"], v["t02"] + 60, [K(f["a"], 1.2, 700, 420)], ["z07", "t02"])
        f["cam"] = bye + [K(m["взлёт"] - 10, 1.2, 640, 370), K(m["взлёт"] + 20, 1.0, 640, 360),
                          K(m["небо"], 1.0, 640, 360), K(m["телескоп"], 1.1, 640, 340)]
    return ch


HOOK_A = M["пробуждение"] - 25
HOOK = {"a": HOOK_A, "b": HOOK_A + 120,
        "cam": [K(HOOK_A, 1.5, 640, 330), K(HOOK_A + 30, 1.75, 640, 320), K(HOOK_A + 120, 2.0, 640, 320)],
        "shake": [(M["пробуждение"] - 2, M["пробуждение"] + 30, 7.0)]}

SPEAKER = {"yt_hook": "zel"}
for _k in VOF:
    SPEAKER[_k] = {"n": "nar", "t": "tim", "k": "kir", "z": "zel", "c": "cat"}[_k[0]]


# ------------------------------------------------------------------ СОБЫТИЯ

def star_events(tl, at, add, sfx, chs):
    yt = tl["mode"] == "youtube"
    add(at("n01", "murlit", -0.05), 3.0, "callout", text="МУРЛИТ — КАМЕННЫЙ ВЕЛИКАН", color=(200, 200, 215),
        row=0, icon=None)
    add(at("z01", off=0.3), 3.2, "callout", text="ЗЕЛЁНЧИК · ПУТНИК СО ЗВЕЗДЫ", color=GREEN, row=0, icon=None)
    if yt:
        add(at("t01", off=0.1), 2.4, "callout", text="ТИМ И КИР · СТРАЖИ НОР", color=E.LILAC, row=0, icon=None)
    t = at("t01", "seed", -0.05)
    if t is not None:
        add(t, 4.6, "callout", text="ЗВЁЗДНОЕ ЗЁРНЫШКО", color=E.YEL, row=1, icon=None)
        add(t + 0.5, 4.1, "callout", text="= НАКОПИТЕЛЬ С БЕЛЫМ СВЕТОМ", color=WHITE, row=0, icon=None)
    # «Проснись, Мурлит!» — крупно, на пробуждении — вспышка и аккорд.
    z04 = at("z04")
    if z04 is not None:
        add(z04 - 0.02, 1.9, "shout", lines=["ПРОСНИСЬ,", "МУРЛИТ!"], y=0.12, line_delay=0.45)
    tw = E.out_time(tl, M["пробуждение"])
    if tw is not None:
        add(tw, 0.9, "flash")
        for k, m in enumerate((72, 76, 79, 84)):
            sfx.append((tw + 0.05 + k * 0.09, "count", {"m": m}))
    # Призма: белый → три цвета → глаза.
    n02 = at("n02")
    if n02 is not None:
        add(n02 + 0.05, E.vdur("n02") + 0.3, "prism",
            phases=[at("n02", "prism", -0.1), at("n02", "colors", -0.1), at("n02", "eyes", -0.1)])
        for w in ("prism", "colors", "eyes"):
            sfx.append((at("n02", w, -0.1), "pop", {"f0": 860}))
    # Радужный кот.
    tc = E.out_time(tl, M["кот"] + 75)
    if tc is not None:
        add(tc, 3.2, "callout", text="РАДУЖНЫЙ КОТ · ДУХ МУРЛИТА", color=CAT, row=0, icon=None)
        sfx.append((tc, "ding", {}))
    add(at("z05", "home", -0.05), 3.0, "callout", text="ДОМ — ЗВЕЗДА МУРЛУГА", color=E.YEL, row=0, icon=None)
    # «Раскройся! Развернись!» и цепочка задержек.
    add(at("c03", off=0.0), 1.4, "stretch", text="РАСКРОЙСЯ!")
    add(at("c04", off=0.0), 1.5, "stretch", text="РАЗВЕРНИСЬ!")
    tl_lever = E.out_time(tl, M["рычаг"])
    if tl_lever is not None:
        add(tl_lever - 0.3, 8.6, "chain", t_lever=tl_lever)
        for name, dt, kind in CHAIN:
            if kind == "hatch":
                sfx.append((tl_lever + dt, "pop", {"f0": 620}))
            elif kind == "delay":
                sfx.append((tl_lever + dt, "roll", {"dur": 0.3}))
        sfx.append((tl_lever + 3.2, "ding", {}))
    # Полёт.
    add(at("t02", off=0.0), 1.6, "shout", lines=["ЛЕТИ, ЗЕЛЁНЧИК!"], y=0.14, small=True, color=GREEN)
    tf = E.out_time(tl, M["взлёт"] + 6)
    if tf is not None:
        add(tf, 2.6, "callout", text="ЭЛИТРЫ + ФЕЙЕРВЕРКИ", color=E.ORANGE, row=0, icon=None)
    # Телескоп: звезда Мурлуга подмигивает.
    add(at("n04", "star", -0.1), E.vdur("n04") - WORD["n04"]["star"] + 2.0, "wink",
        t_wink=at("n04", "wink", 0.0))
    if at("n04", "wink") is not None:
        sfx.append((at("n04", "wink"), "ding", {}))
    add(at("n04", "murra", -0.1), 2.6, "tags", pts=[("МУРРА — НАШ ДОМ", MURRA_AT[0], MURRA_AT[1], GREEN)])


# ------------------------------------------------------------------ НАДПИСИ

def _panel(w, h):
    pan = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(pan).rounded_rectangle((0, 0, w - 1, h - 1), radius=26, fill=E.INK + (215,),
                                          outline=(255, 255, 255, 90), width=3)
    return pan


def ev_flash(self, img, lt, dur, p, cam, rect):
    """Белая вспышка пробуждения."""
    x0, y0, rw, rh = rect
    a = max(0.0, 1.0 - lt / dur) ** 2
    if a <= 0:
        return
    ImageDraw.Draw(img, "RGBA").rectangle((x0, y0, x0 + rw, y0 + rh), fill=(255, 250, 230, int(170 * a)))


def ev_prism(self, img, lt, dur, p, cam, rect):
    """Схема: БЕЛЫЙ ЛУЧ → призма → красный, зелёный, синий → глаза Мурлита."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    now = self._ev_t
    ph = [tt if tt is not None else 1e9 for tt in p["phases"]]
    W_, H_ = 780, 300
    pan = _panel(W_, H_)
    d = ImageDraw.Draw(pan)
    cy = H_ * 0.5
    px = 250
    # Белый луч и подпись.
    lab = E.text_img("БЕЛЫЙ", "bahn", 34, WHITE, wdth=86)
    pan.alpha_composite(lab, (24, int(cy - lab.height - 14)))
    grow = E.ease_out((now - ph[0]) / 0.5) if now >= ph[0] else 0.25
    d.line((24, cy, 24 + (px - 40 - 24) * max(0.25, grow), cy), fill=WHITE, width=8)
    # Призма.
    if now >= ph[0]:
        e = E.ease_out_back((now - ph[0]) / 0.35, 2.0)
        s = 46 * e
        d.polygon([(px, cy - s), (px - s * 0.9, cy + s * 0.75), (px + s * 0.9, cy + s * 0.75)],
                  fill=(210, 230, 255, 230), outline=E.INK, width=3)
        pl = E.text_img("ПРИЗМА", "bahn", 26, E.SNOWC, wdth=86)
        pan.alpha_composite(pl, (int(px - pl.width / 2), int(cy + 52)))
    # Три цвета.
    if now >= ph[1]:
        f = E.ease_out((now - ph[1]) / 0.6)
        for k, (col, name, _) in enumerate(RGB):
            yy = cy + (k - 1) * 78
            x1 = px + 30 + (220 * f)
            d.line((px + 24, cy, x1, cy + (yy - cy) * f), fill=col, width=7)
            if f > 0.8:
                tx = E.text_img(name, "bahn", 28, col, wdth=86)
                # Подпись — у конца луча: красный и зелёный — над лучом, синий — под ним.
                lx = px + 250 - tx.width
                ly_line = cy + (yy - cy) * (lx + tx.width / 2 - px - 24) / 226
                ly = ly_line - tx.height - 8 if k < 2 else ly_line + 8
                pan.alpha_composite(tx, (int(lx), int(ly)))
    # Куда идут цвета: красный — к рычагу (стрелка вверх), зелёный и синий — лампы-глаза.
    if now >= ph[2]:
        e = E.ease_out_back((now - ph[2]) / 0.3, 2.2)
        ex = W_ - 200
        for k, (col, _, where) in enumerate(RGB):
            yy = cy + (k - 1) * 78
            r = 20 * e
            if where == "глаз":
                glow = 1 + 0.15 * math.sin(now * 8 + k)
                d.ellipse((ex - r * glow - 8, yy - r * glow - 8, ex + r * glow + 8, yy + r * glow + 8), fill=col + (90,))
                d.ellipse((ex - r, yy - r, ex + r, yy + r), fill=col, outline=E.SNOWC, width=3)
            else:
                d.polygon([(ex, yy - r * 1.3), (ex - r, yy + r * 0.2), (ex - r * 0.4, yy + r * 0.2),
                           (ex - r * 0.4, yy + r), (ex + r * 0.4, yy + r), (ex + r * 0.4, yy + r * 0.2),
                           (ex + r, yy + r * 0.2)], fill=col, outline=E.SNOWC)
            wl = E.text_img(where.upper(), "black", 24, E.YEL if where == "глаз" else col, 4)
            pan.alpha_composite(wl, (int(ex + 30), int(yy - wl.height / 2)))
    a_in = E.ease_out(lt / 0.35)
    out = E.ease_in((lt - (dur - 0.35)) / 0.35)
    sc = 1.0 if big else min(1.0, (rw - 40) / W_)
    E.place(img, pan, x0 + (40 + W_ / 2 if big else rw / 2) - 120 * (1 - a_in), y0 + (40 + H_ / 2 if big else 30 + H_ * sc / 2),
            scale=sc, alpha=a_in * (1 - out))


def ev_chain(self, img, lt, dur, p, cam, rect):
    """Цепочка: РЫЧАГ → 0,5 с → 0,5 с → ЛЮК 1 → 1 с → ЛЮК 2 → 1 с → ЛЮК 3 — узлы загораются по времени."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    now = self._ev_t - p["t_lever"]
    key = "chain_nodes"
    if key not in E._txt:
        nodes = []
        for name, _, kind in CHAIN:
            nodes.append({
                "off": E.pill(name, "black", 32, (150, 156, 175), E.INK, padx=14, pady=6),
                "on": E.pill(name, "black", 32, E.INK, E.YEL if kind == "hatch" else (E.RED if kind == "lever" else E.SNOWC),
                             padx=14, pady=6)})
        E._txt[key] = nodes
    nodes = E._txt[key]
    gap = 26
    total = sum(n["on"].width for n in nodes) + gap * (len(nodes) - 1)
    hh = max(n["on"].height for n in nodes)
    pan = Image.new("RGBA", (total + 40, hh + 40), (0, 0, 0, 0))
    ImageDraw.Draw(pan).rounded_rectangle((0, 0, total + 39, hh + 39), radius=26, fill=E.INK + (200,),
                                          outline=(255, 255, 255, 80), width=3)
    d = ImageDraw.Draw(pan)
    x = 20
    for k, ((name, dt, kind), n) in enumerate(zip(CHAIN, nodes)):
        lit = now >= dt
        im = n["on"] if lit else n["off"]
        if k > 0:
            col = E.RED if lit else (90, 96, 116)
            d.line((x - gap, 20 + hh / 2, x, 20 + hh / 2), fill=col, width=6)
        pop = 1.0
        if lit and now - dt < 0.25:
            pop = 1.0 + 0.25 * math.sin(math.pi * (now - dt) / 0.25)
        if pop != 1.0:
            big_im = im.resize((int(im.width * pop), int(im.height * pop)))
            pan.alpha_composite(big_im, (int(x + im.width / 2 - big_im.width / 2), int(20 + hh / 2 - big_im.height / 2)))
        else:
            pan.alpha_composite(im, (int(x), int(20 + (hh - im.height) / 2)))
        x += im.width + gap
    a_in = E.ease_out(lt / 0.3)
    out = E.ease_in((lt - (dur - 0.35)) / 0.35)
    sc = min(1.0, (rw - 40) / pan.width)
    E.place(img, pan, x0 + rw / 2, y0 + rh - (80 if big else 60) * 1.0 + 60 * (1 - a_in), scale=sc,
            alpha=a_in * (1 - out))


def ev_wink(self, img, lt, dur, p, cam, rect):
    """Звезда Мурлуга в окуляре: подписанная звёздочка, на «подмигивает» — вспышка-подмигивание."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    if cam is not None:
        cx, cy = self.proj(cam, STAR_AT[0], STAR_AT[1], rect)
    else:
        cx, cy = x0 + rw * 0.6, y0 + rh * 0.2
    a_in = E.ease_out(lt / 0.5)
    out = E.ease_in((lt - (dur - 0.4)) / 0.4)
    now = self._ev_t
    tw = p.get("t_wink")
    wink = 0.0
    if tw is not None and now >= tw:
        u = (now - tw) / 0.7
        if u < 1:
            wink = math.sin(math.pi * u)
    r = (26 + 6 * math.sin(lt * 5)) * (1 + 1.4 * wink) * (0.4 + 0.6 * a_in)
    d = ImageDraw.Draw(img, "RGBA")
    al = int(255 * a_in * (1 - out))
    # Ореол и четыре луча.
    for k in range(4):
        rr = r * (2.4 - k * 0.45)
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=(255, 230, 140, int(al * 0.10)))
    for ang in (0, 90, 45, 135):
        ln = r * (2.6 if ang % 90 == 0 else 1.5)
        dx = math.cos(math.radians(ang)) * ln
        dy = math.sin(math.radians(ang)) * ln
        d.line((cx - dx, cy - dy, cx + dx, cy + dy), fill=(255, 245, 200, al), width=5 if ang % 90 == 0 else 3)
    d.ellipse((cx - r * 0.45, cy - r * 0.45, cx + r * 0.45, cy + r * 0.45), fill=(255, 250, 230, al))
    lab = E.pill("ЗВЕЗДА МУРЛУГА", "black", 38 if big else 34, E.INK, E.YEL, padx=18, pady=8)
    E.place(img, lab, cx, cy + 78, alpha=a_in * (1 - out))


# ------------------------------------------------------------------ ПРЕВЬЮ

def raw_frame(n):
    import subprocess
    out = VID / "motion" / "frames" / f"raw_{n}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(E.FF), "-v", "error", "-y", "-ss", f"{n / E.SFPS:.4f}", "-i", str(VID / "raw" / f"{TAKE}.avi"),
                    "-frames:v", "1", str(out)], check=True)
    return Image.open(out).convert("RGB")


def thumbs():
    """Превью A/B (1280×720) и обложка Shorts (1080×1920) из кадров записи → motion/."""
    import yt_art as YA
    out = VID / "motion"
    cats = [("zel_stand", 0.10, 0.62, False), ("kira_stand", 0.90, 0.62, False)]
    awake = raw_frame(M["пробуждение"] + 75)
    fly = raw_frame(M["небо"] + 15)        # Зелёнчик на элитрах у планеты, островок звездочёта
    YA.thumbnail(awake, (640, 245), 1.5, ["ПРОСНИСЬ,", "МУРЛИТ!"], str(out / "thumb_a.jpg"), cats=cats,
                 sticker_text="СКАЗКА", sticker_at=(0.79, 0.62))
    YA.thumbnail(fly, (760, 330), 1.25, ["ЗЕЛЁНЧИК", "ЛЕТИТ ДОМОЙ!"], str(out / "thumb_b.jpg"), cats=cats[:1],
                 sticker_text="К ЗВЁЗДАМ", sticker_at=(0.62, 0.40), lines_y=0.62, line_size=110)
    YA.thumbnail(awake, (640, 320), 2.7, ["ЗВЁЗДНОЕ", "ЗЁРНЫШКО"], str(out / "thumb_shorts.jpg"),
                 cats=[("zel_stand", 0.25, 0.30, False), ("kira_stand", 0.75, 0.30, False)],
                 sticker_text="СКАЗКА", sticker_at=(0.5, 0.60), size=(1080, 1920), lines_y=0.08,
                 line_size=150, accent_line=1)
    for name in ("thumb_a.jpg", "thumb_b.jpg", "thumb_shorts.jpg"):
        print(out / name)


# ------------------------------------------------------------------ НАСТРОЙКА

def setup():
    import star_director as SD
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
    E.LINES = lambda: SD.LINES
    E.TRACK = None
    E.PROJECT = "star_seed_motion"
    E.SHORTS_NAME = "star_seed_shorts_v"
    E.CLOCK_LABEL = None
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL), "nar": ("РАССКАЗЧИЦА", SKY),
               "zel": ("ЗЕЛЁНЧИК", GREEN), "cat": ("РАДУЖНЫЙ КОТ", CAT)}
    E.GAME_VOL = {"hook": 0.9, "light": 0.9, "open": 0.9, "fly": 0.9}
    E.GAME_VOL_DEFAULT = 0.7
    E.HOOK_TEXT = ["ПРОСНИСЬ,", "МУРЛИТ!"]
    E.HOOK_SHOUT_AT = 0.9
    E.HOOK_SAY = "Проснись, Мурлит!"
    E.OUTRO_Q = "ПОНРАВИЛАСЬ СКАЗКА?"
    E.OUTRO_SAY = ("Понравилась сказка про Зелёнчика? Ставь лайк и подписывайся на канал Кирборг — "
                   "впереди новые приключения котиков Мурры!")
    E.OUTRO_CATS = ("zel_stand", "kira_stand")
    E.OUTRO_TIMES = (2.6, 3.5, 4.6)
    E.PROJECT_EVENTS = star_events
    E.voice_file = lambda key: VID / "voice" / (f"{key}_echo.mp3" if key[0] == "c" else f"{key}.mp3")
    for name, fn in [("ev_flash", ev_flash), ("ev_prism", ev_prism), ("ev_chain", ev_chain), ("ev_wink", ev_wink)]:
        setattr(E.Renderer, name, fn)


if __name__ == "__main__":
    setup()
    if sys.argv[1:2] == ["thumbs"]:
        thumbs()
        sys.exit(0)
    E.main()
