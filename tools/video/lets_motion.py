"""Перемонтаж летсплея «Первый раз в Мур-Глитч» по методике vizavi_motion (docs/video_lets_play_motion.md).

    python tools/video/coop_director.py --mode movie --take p6    # запись videos/lets-play/raw/p6.avi
    python tools/video/lets_motion.py plan   [youtube|shorts]
    python tools/video/lets_motion.py stills youtube 10 20.5 …
    python tools/video/lets_motion.py audio  [youtube|shorts]
    python tools/video/lets_motion.py video youtube --part 1/4    # …/4 — параллельно
    python tools/video/lets_motion.py join   [youtube|shorts]
    python tools/video/lets_motion.py srt youtube
    python tools/video/lets_motion.py thumbs

Движок — kosmo_motion.py. Нить ролика — **груз для котолёта**: на доске склада появляется список
(брёвна, камень, уголь, медь, железо, яблоки, цветы), после первого похода полоски растут до
того, что принесли на самом деле, а утром видно, сколько ещё осталось.
"""
import json
import math
from pathlib import Path
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "lets-play"
TAKE = "p6"
SKY = (150, 200, 255)

D = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
M = {name: int(f) for name, f, *_ in D["marks"] if f is not None}
VOF = {k: int(f) for k, f in D.get("vo", [])}
# Метка без кадра (статус хоста не успел обновиться): «рубка» — сразу после реплики a06
# (в дублях p5 и p6 — через 111 кадров).
M.setdefault("рубка", VOF.get("a06", 0) + 111)
K = E.K


def _log(name):
    for e in D.get("log", []):
        if e and e[0] == name:
            return e
    return None


def cargo():
    """Груз на доске после похода: [(имя, принесли, надо)]."""
    e = _log("груз")
    rows = e[1] if e else []
    names = {"Бревно": "БРЁВНА", "Камень": "КАМЕНЬ", "Уголь": "УГОЛЬ", "Медная руда": "МЕДЬ",
             "Железная руда": "ЖЕЛЕЗО", "Яблоко": "ЯБЛОКИ", "Цветок": "ЦВЕТЫ"}
    return [(names.get(r["name"], r["name"].upper()), int(r["have"]), int(r["need"])) for r in rows]


def hurts():
    """Укусы в бою: [(кто, метка волны, с от начала волны)]; в логе волна = [макрос Тима, макрос Кира]."""
    e = _log("бой")
    out = []
    if not e:
        return out
    for k, wave in enumerate(e[1]):
        for who, macro in zip(("tim", "kir"), wave):
            for hurt in ((macro or [{}])[0] or {}).get("hurt") or []:
                out.append((who, f"бой{k + 1}", float(hurt[0])))
    return out


# «Ай!» того, кого укусили на самом деле: f05 — Кир (как в сценарии), f05t — Тим (дубль p6).
OUCH = {"kir": "f05", "tim": "f05t"}
OUCH_TEXT = {"f05t": "Ай! Он меня цапнул!"}


def fight_voices():
    """Кадры записи для «Ай!» и f04 так, чтобы реплики боя не наезжали друг на друга."""
    m = M
    v = VOF
    fr = lambda key: int(E.vdur(key) * E.SFPS)
    f03_end = v["f03"] + fr("f03")
    f04 = m["бой1"] + 60
    out = {}
    for who, wave, sec in hurts():
        f = m[wave] + int(sec * E.SFPS)
        if f > f03_end + 4:
            key = OUCH[who]
            out[key] = f
            if f < f04 + fr("f04") and f + fr(key) > f04:
                f04 = f + fr(key) + 6
            break
    out["f04"] = max(f04, f03_end + 4)
    return out


# Слова внутри реплик (секунды от начала файла).
WORD = {"a03": {"task": 0.3}, "a05": {"mouse": 1.2}, "a07": {"logs": 0.5}, "a08": {"bag": 2.6},
        "c03": {"list": 0.2}, "c04": {"share": 2.4}, "e01": {"shift": 2.2}}


def chapters(mode):
    m = M
    v = VOF
    yt = mode == "youtube"
    chop_end = v["a07"] - 20
    dep_a, dep_b = v["e01"] + 150, v["e02"] - 15
    ch = [
        {"key": "hello", "title": "ЗНАКОМСТВО", "sub": "лагерь · первое задание", "music": "morning", "clips": [
            {"a": m["старт"] - 2, "b": m["рубка"],
             "cam": [K(m["старт"] - 2, 1.0, 640, 360), K(v["a02"], 1.25, 640, 400), K(v["a04"], 1.3, 640, 400),
                     K(m["рубка"], 1.2, 640, 380)]}]},
        {"key": "logs", "title": "ПЕРВЫЕ БРЁВНА", "sub": "рюкзак и рецепты", "music": "lunch", "clips": [
            {"a": m["рубка"], "b": chop_end, "speed": [(m["рубка"] + 30, chop_end - 10, 2.0)], "fast": True,
             "fast_label": "×2", "cam": [K(m["рубка"], 1.2, 640, 380), K(chop_end, 1.3, 640, 400)]},
            {"a": chop_end, "b": m["кир-деревня"],
             "cam": [K(chop_end, 1.3, 640, 400), K(m["рюкзак"], 1.05, 640, 360), K(m["кир-деревня"], 1.05, 640, 360)]}]},
        {"key": "village", "title": "МУРГРАД", "sub": "Кир нашёл деревню", "music": "gondola", "clips": [
            {"a": m["кир-деревня"], "b": m["склад"],
             "cam": [K(m["кир-деревня"], 1.15, 640, 380), K(v["b01"] + 60, 1.35, 640, 400),
                     K(v["b04"], 1.4, 640, 400), K(m["склад"], 1.2, 640, 380)]}]},
        {"key": "board", "title": "СКЛАД", "sub": "груз для котолёта", "music": "lunch", "clips": [
            {"a": m["склад"], "b": m["добыча"],
             "cam": [K(m["склад"], 1.2, 640, 380), K(m["доска"], 1.05, 640, 360), K(v["c04"] - 20, 1.05, 640, 360),
                     K(v["c04"] + 20, 1.35, 640, 400), K(m["добыча"], 1.3, 640, 400)]}]},
        {"key": "gather", "title": "ДОБЫЧА", "sub": "Тим — вниз, Кир — наверх", "music": "jumps", "clips": [
            {"a": m["добыча"], "b": m["груз"],
             "speed": [(m["добыча"] + 20, m["кир-сбор0"], 3.0), (m["кир-сбор0"], m["тим-шахта1"], 1.5),
                       (m["тим-шахта1"], m["кир-сбор1"], 3.0), (m["кир-сбор1"], m["тим-шахта2"], 1.5),
                       (m["тим-шахта2"], m["груз"], 3.5)], "fast": True, "fast_label": "×3",
             "cam": [K(m["добыча"], 1.3, 640, 400), K(m["груз"], 1.3, 640, 400)]}]},
        {"key": "cargo", "title": "ГРУЗ", "sub": "Shift + клик", "music": "lunch", "clips": [
            {"a": m["груз"], "b": m["вечер"], "speed": [(dep_a, dep_b, 2.5)],
             "cam": [K(m["груз"], 1.3, 640, 400), K(v["e01"] + 40, 1.35, 640, 400), K(v["e03"], 1.05, 640, 360),
                     K(m["вечер"], 1.1, 640, 370)]}]},
        {"key": "night", "title": "ПЕРВАЯ НОЧЬ", "sub": "эхо-фантомы", "music": "race", "clips": [
            {"a": m["вечер"], "b": m["утро"],
             "cam": [K(m["вечер"], 1.15, 640, 380), K(m["ночь"], 1.2, 640, 380), K(m["бой1"] + 20, 1.45, 640, 390),
                     K(m["бой2"] + 60, 1.35, 600, 390), K(m["ночь-конец"], 1.3, 620, 390), K(m["утро"], 1.2, 640, 380)],
             "shake": [(m["бой1"] - 2, m["бой1"] + 18, 5.0)]}]},
        {"key": "morning", "title": "УТРО", "sub": "день 2 — скоро котолёт", "music": "outro", "clips": [
            {"a": m["утро"], "b": m["конец"],
             "cam": [K(m["утро"], 1.15, 640, 380), K(v["g01"], 1.35, 640, 400), K(v["g03"], 1.3, 640, 400),
                     K(m["конец"], 1.15, 640, 380)]}]},
    ]
    if not yt:
        ch = shorts_cut(ch)
    return ch


def shorts_cut(ch):
    """Shorts (< 3 мин): знакомство и рюкзак короче, склад — с груза, добыча ×5; переходы
    (к Бабушке, к складу с грузом, в темноту) — тихо быстрее."""
    m = M
    v = VOF
    fr = lambda key: int(E.vdur(key) * E.SFPS)
    out = [dict(c, clips=[dict(x) for x in c["clips"]]) for c in ch]
    out[0]["clips"][0]["a"] = v["a01"] - 4
    out[0]["clips"][0]["b"] = v["a03"] - 6      # Тим и Кир здороваются
    out[1]["clips"] = [{"a": v["a07"] - 20, "b": v["a08"] - 6,
                        "cam": [K(v["a07"] - 20, 1.3, 640, 400), K(v["a08"] - 6, 1.3, 640, 400)]}]
    out[2]["clips"][0]["speed"] = [(v["b03"] + fr("b03") + 12, v["b04"] - 12, 2.2)]
    out[3]["clips"][0]["a"] = m["доска"]
    out[3]["clips"][0]["cam"][0] = K(m["доска"], 1.05, 640, 360)
    g = out[4]["clips"][0]
    g["speed"] = [(a, b, sp * 1.7) for a, b, sp in g["speed"]]
    g["fast_label"] = "×5"
    c = out[5]["clips"][0]
    c["speed"] = [(a, b, 5.0) for a, b, _ in c["speed"]]
    out[6]["clips"][0]["speed"] = [(v["f02"] + fr("f02") + 10, m["бой1"] - 20, 2.5)]
    return out


HOOK_A = M["бой1"] - 15
HOOK = {"a": HOOK_A, "b": HOOK_A + 120,
        "cam": [K(HOOK_A, 1.35, 640, 390), K(HOOK_A + 120, 1.65, 640, 400)],
        "shake": [(HOOK_A + 10, HOOK_A + 40, 6.0)]}

SPEAKER = {"yt_hook": "kir"}
SPEAKER["f05t"] = "tim"


def _init_speakers():
    import coop_director as CD
    for k, who in CD.SPEAKER.items():
        SPEAKER[k] = "tim" if who == CD.TIM else "kir"


def extra_voices(tl):
    """Реплики без облачков: добыча (d01–d05) и бой (f04, f05) — по событиям записи."""
    m = M
    at = lambda f: E.out_time(tl, f)
    out = []
    for key, f in [("d01", m["добыча"] + 25), ("d02", m["кир-сбор0"] + 10), ("d03", m["кир-сбор1"] + 10),
                   ("d04", m["тим-шахта2"] + 30), ("d05", m["наверх"] - 60)]:
        t = at(f)
        if t is not None:
            out.append((t, key))
    for key, f in fight_voices().items():
        t = at(f)
        if t is not None:
            out.append((t + (0.1 if key in OUCH.values() else 0.0), key))
    return out


def lp_events(tl, at, add, sfx, chs):
    yt = tl["mode"] == "youtube"
    starts = sorted(t0 for _, t0 in tl.get("chapter_t", []))

    def till_chapter(t, dur):
        """Плашка не заезжает на карточку следующей главы."""
        if t is None:
            return dur
        nxt = [s for s in starts if s > t + 0.5]
        return min(dur, nxt[0] - t - 0.2) if nxt else dur

    # Кто есть кто.
    add(at("a01", off=0.3), 3.2, "callout", text="ТИМ · ХОСТ, ПИШЕТ ВИДЕО", color=E.LILAC, row=1, icon=None)
    add(at("a02", off=0.3), 3.0, "callout", text="КИР · ЗАШЁЛ ПО СЕТИ", color=E.YEL, row=0, icon=None)
    add(at("a03", "task", 0.0), 3.4, "callout", text="ЗАДАНИЕ: БРЁВНА ДЛЯ СКЛАДА", color=E.GREEN, row=0, icon=None)
    add(at("a05", "mouse", -0.1), 2.4, "callout", text="ДЕРЖИ ЛКМ НА ДЕРЕВЕ", color=SKY, row=0, icon=None)
    logs = (_log("брёвна Тима") or [None, 7])[1]
    # Надписи сверху (y ≈ 0,1) — облачка реплик в игре висят ниже, над головами котиков.
    add(at("a07", "logs", -0.1), 2.6, "shout", lines=[f"+{logs} БРЁВЕН!"], y=0.09, small=True, color=E.YEL)
    add(at("a08", "bag", -0.1), 2.2, "key", letter="I", text="рюкзак", y=0.11)
    # Мурград: название уже на карточке главы — только звон.
    t = at("b01", off=0.1)
    if t is not None:
        sfx.append((t, "ding", {}))
    add(at("b03", off=1.5), 2.4, "key", letter="E", text="поговорить", y=0.11)
    add(at("b04", off=0.3), 3.0, "callout", text="ЗАДАНИЕ БАБУШКИ МУРЛЫКИ", color=E.ORANGE, row=0, icon=None)
    # Груз для котолёта: список — на «доске», полоски — после похода, остаток — утром.
    # В вертикали окно склада игры занимает весь кадр и само показывает список с полосками —
    # там только утренний остаток.
    rows = cargo()
    if rows:
        if yt:
            t = at("c03", "list", -0.1)
            add(t, till_chapter(t, E.vdur("c03") + 1.0), "cargo", rows=rows, fill=False, title="ГРУЗ ДЛЯ КОТОЛЁТА")
            t = at("e03", off=0.0)
            add(t, till_chapter(t, E.vdur("e03") + 3.0), "cargo", rows=rows, fill=True, title="ПРИНЕСЛИ ЗА ДЕНЬ")
        t = at("g02", off=0.0)
        add(t, till_chapter(t, E.vdur("g02") + 1.6), "cargo", rows=rows, fill=True, title="ЕЩЁ НУЖНО", left=True)
    # Делёж ролей.
    t = at("c04", "share", -0.1)
    if t is not None:
        add(t, 5.5, "callout", text="КИР ▲ БРЁВНА, ЯБЛОКИ, ЦВЕТЫ", color=E.YEL, row=1, icon=None)
    add(at("c05", off=0.2), 3.6, "callout", text="ТИМ ▼ КАМЕНЬ, УГОЛЬ, МЕДЬ", color=E.LILAC, row=0, icon=None)
    # Итог добычи — в конце похода, до карточки главы «Груз».
    mine = _log("медь у Тима") or [None, 0, None, 0]
    gath = ((_log("шахта") or [None, {}])[1].get("kira") or [{}])[-1]
    if isinstance(gath, dict):
        t = E.out_time(tl, M["груз"])
        if t is not None:
            t -= 3.8
            add(t, 3.4, "callout", text=f"ТИМ: КАМЕНЬ {mine[3]} · МЕДЬ {mine[1]}", color=E.LILAC, row=1, icon=None)
            add(t + 0.3, 3.1, "callout", text=f"КИР: БРЁВНА {gath.get('брёвна', 0)} · ЯБЛОКИ {gath.get('яблоки', 0)}"
                                              f" · ЦВЕТЫ {gath.get('цветы', 0)}", color=E.YEL, row=0, icon=None)
    add(at("e01", "shift", -0.1), 3.0, "callout", text="SHIFT + КЛИК — ВСЯ СТОПКА", color=SKY, row=0, icon=None)
    # Ночь.
    add(at("f02", off=1.0), 3.0, "callout", text="НОЧЬЮ ПРИХОДЯТ ФАНТОМЫ", color=E.RED, row=0, icon=None)
    tb = E.out_time(tl, M["бой1"])
    if tb is not None:
        add(tb - 0.2, 1.6, "shout", lines=["ВОН ОН!"], y=0.09, color=E.RED)
    for t, key in tl["voices"]:
        if key in OUCH.values():
            add(t, 1.2, "shout", lines=["АЙ!"], y=0.18, small=True)
            sfx.append((t, "hit", {"vol": 0.6}))
    t = at("f06", off=0.0)
    if t is not None:
        add(t, 2.4, "shout", lines=["ОТБИЛИСЬ!"], y=0.09, color=E.GREEN)
        sfx.append((t, "ding", {}))
    # Утро.
    t = at("g01", off=0.0)
    if t is not None:
        add(t, 2.4, "shout", lines=["ДЕНЬ 2"], y=0.16, color=E.YEL)
    add(at("g03", off=0.3), 3.4, "callout", text="СЕРИЯ 2: ПОЛЁТ НА КОТОЛЁТЕ", color=SKY, row=0, icon=None)


# ------------------------------------------------------------------ ГРАФИКА

def _txt(s, size=28, col=E.SNOWC, kind="bahn"):
    key = ("lp", s, size, col, kind)
    if key not in E._txt:
        E._txt[key] = E.text_img(s, kind, size, col, wdth=86) if kind == "bahn" else E.text_img(s, kind, size, col, 5)
    return E._txt[key]


def ev_cargo(self, img, lt, dur, p, cam, rect):
    """Груз для котолёта: строки с полосками «принесли / надо»; полоски растут при fill."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    rows = p["rows"]
    W_, row_h = 470, 38
    H_ = 64 + row_h * len(rows) + 14
    pan = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    d = ImageDraw.Draw(pan)
    d.rounded_rectangle((0, 0, W_ - 1, H_ - 1), radius=22, fill=E.INK + (215,), outline=(255, 255, 255, 90), width=3)
    tt = _txt(p["title"], 30, E.YEL, "black")
    pan.alpha_composite(tt, (int(W_ / 2 - tt.width / 2), 12))
    grow = E.ease_out((lt - 0.4) / 1.4) if p["fill"] else 0.0
    for k, (name, have, need) in enumerate(rows):
        y = 60 + k * row_h
        pan.alpha_composite(_txt(name, 24, E.SNOWC), (18, y))
        bx0, bx1 = 150, 360
        d.rounded_rectangle((bx0, y + 6, bx1, y + 26), radius=9, fill=(50, 56, 74, 255))
        frac = min(1.0, have / max(1, need)) * grow
        if frac > 0:
            col = E.GREEN if have >= need else E.YEL
            d.rounded_rectangle((bx0, y + 6, bx0 + (bx1 - bx0) * frac, y + 26), radius=9, fill=col + (255,))
        shown = int(round(have * grow))
        if p.get("left"):
            label = "ГОТОВО" if have >= need else f"ещё {need - have}"
        else:
            label = f"{shown}/{need}" if p["fill"] else f"{need}"
        li = _txt(label, 22, E.GREEN if (p["fill"] and have >= need and grow > 0.9) else E.SNOWC)
        pan.alpha_composite(li, (int(W_ - 18 - li.width), y + 2))
    a = min(1.0, lt / 0.3) * (1 - E.ease_in((lt - (dur - 0.3)) / 0.3))
    e = E.ease_out(lt / 0.35)
    if big:
        sc = 1.0
        cx = x0 + rw - 36 - W_ / 2 + 60 * (1 - e)
        cy = y0 + 150 + H_ / 2
    else:
        sc = min(1.45, (rw - 40) / W_)
        cx = x0 + rw / 2
        cy = y0 + rh - 16 - H_ * sc / 2 + 40 * (1 - e)
    E.place(img, pan, cx, cy, scale=sc, alpha=a)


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
    # Вторая волна: оба котика и фантом в кадре, без облачка и без плашки задания сверху.
    night = raw_frame(M["бой2"] + 30)
    village = raw_frame(VOF["b01"] + 45)
    YA.thumbnail(night, (640, 370), 1.5, ["ПЕРВАЯ НОЧЬ…", "ФАНТОМЫ!"], str(out / "thumb_a.jpg"), cats=cats,
                 sticker_text="ВДВОЁМ", sticker_at=(0.78, 0.62))
    YA.thumbnail(village, (640, 330), 1.4, ["МЫ НАШЛИ", "ДЕРЕВНЮ!"], str(out / "thumb_b.jpg"), cats=cats,
                 sticker_text="СЕРИЯ 1", sticker_at=(0.78, 0.62))
    YA.thumbnail(night, (560, 370), 2.7, ["ПЕРВЫЙ РАЗ", "В МУР-ГЛИТЧ"], str(out / "thumb_shorts.jpg"),
                 cats=[("tim_stand", 0.25, 0.30, False), ("kira_stand", 0.75, 0.30, False)],
                 sticker_text="ПО СЕТИ", sticker_at=(0.5, 0.60), size=(1080, 1920), lines_y=0.08,
                 line_size=140, accent_line=1)
    for name in ("thumb_a.jpg", "thumb_b.jpg", "thumb_shorts.jpg"):
        print(out / name)


# ------------------------------------------------------------------ НАСТРОЙКА

def setup():
    import coop_director as CD
    _init_speakers()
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
    E.LINES = lambda: dict(CD.LINES, **OUCH_TEXT)
    E.TRACK = None
    E.PROJECT = "lets_play_motion"
    E.SHORTS_NAME = "lets_play_shorts_v"
    E.CLOCK_LABEL = None
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL)}
    E.GAME_VOL = {"hook": 0.9, "night": 0.95}
    E.GAME_VOL_DEFAULT = 0.75
    E.HOOK_TEXT = ["ПЕРВАЯ НОЧЬ…", "ФАНТОМЫ!"]
    E.HOOK_SHOUT_AT = 0.6
    E.HOOK_SAY = "Вон он! Летит на нас!"
    E.OUTRO_Q = "ПОНРАВИЛОСЬ?"
    E.OUTRO_SAY = "Понравилось? Ставь лайк и подписывайся на канал Кирборг — в следующей серии строим котолёт!"
    E.OUTRO_CATS = ("tim_stand", "kira_stand")
    E.OUTRO_TIMES = (1.8, 2.7, 3.9)
    E.EXTRA_VOICES = extra_voices
    E.PROJECT_EVENTS = lp_events
    setattr(E.Renderer, "ev_cargo", ev_cargo)


if __name__ == "__main__":
    setup()
    if sys.argv[1:2] == ["thumbs"]:
        thumbs()
        sys.exit(0)
    E.main()
