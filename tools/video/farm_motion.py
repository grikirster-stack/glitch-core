"""Монтаж «Кто украл наш уголь?!» по методике vizavi_motion (docs/video_farm_motion.md).

    python tools/video/farm_director.py --tts                     # голоса реплик (MiniMax)
    python tools/video/farm_director.py --mode movie --take f3    # запись videos/own-farm/raw/f3.avi
    python tools/video/farm_motion.py plan
    python tools/video/farm_motion.py audio
    python tools/video/farm_motion.py video youtube --part 1/4
    python tools/video/farm_motion.py join
    python tools/video/farm_motion.py master                      # лимитер пика и подпись BT.709

Движок — kosmo_motion.py. Нить ролика — **счётчик угля**: плашка в углу кадра показывает,
сколько угля в хозяйстве (ящик запроса, склад и рюкзак Кира). Он растёт рывками, раз в рейс,
краснеет и падает вдвое на краже, а в финале рядом встаёт строка доски хозяйства.
Дубль выбирает переменная FARM_TAKE (по умолчанию f3).
"""
import json
import math
import os
from pathlib import Path
import sys

from PIL import Image, ImageDraw, ImageEnhance

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402
import farm_director as FD  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "own-farm"
TAKE = os.environ.get("FARM_TAKE", "f3")
COAL_GREY = (150, 150, 165)
STONE = (170, 176, 196)
APPLE = (236, 96, 86)
FISH = (120, 200, 255)
WORM_PINK = (255, 150, 190)

D = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
M = {name: int(f) for name, f, *_ in D["marks"]}
VOF = {k: int(f) for k, f in D.get("vo", [])}
COAL = [(int(f), int(n)) for f, n in D.get("coal", [])]
SAID = [(int(f), s) for f, s in D.get("said", [])]
FACTS = D.get("facts", {})
K = E.K
SF = E.SFPS


def vend(key, pad=0.3):
    """Кадр записи, на котором реплика key уже отзвучала."""
    return int(VOF[key] + (FD.vdur(key) + pad) * SF)


def said(part, last=False):
    """Строка игры с частью part из записи дубля (слова игры — как есть) и её кадр."""
    found = [(f, text) for f, text in SAID if part in text]
    if not found:
        return None, None
    f, text = found[-1] if last else found[0]
    return text, f


def scr(x, y, cam, zoom):
    """Клетка мира (x, y) → точка кадра записи при камере игры cam (клетки) и её зуме."""
    return 640 + (x + 0.5 - cam[0]) * 16 * zoom, 360 + (y + 0.5 - cam[1]) * 16 * zoom


# Камеры игры по сценам (режиссёр): центр в клетках и зум.
CAM_SITE = ((350.0, 40.0), 2.6)
CAM_TAME = ((349.5, 41.5), 2.8)
CAM_BOX = ((347.5, 40.5), 2.8)
CAM_STORE = ((344.5, 40.0), 2.8)
CAM_JOBS = ((354.0, 40.0), 2.8)
CAM_PAIL = ((352.5, 40.5), 3.0)


def chapters(mode):
    """Главы ролика. Проходы героев, ожидание и смену суток режем: остаётся действие и реплики."""
    m = M
    trip0, coal1, coal2 = m["рейс"], m["уголь"], m["уголь2"]
    bx, by = scr(347, 41, *CAM_TAME)
    thief, tip = m["вор"], m["опрокинут"]
    idea0 = VOF["n01"] - 4
    tame0 = VOF["t03"] - 24
    ninja0 = m["ниндзя"] - 70
    theft0 = VOF["n03"] - 6
    clues0 = m["улики"] - 50
    n2_0 = m["ниндзя2"] - 60
    raid0 = VOF["n05"] - 10
    works0 = m["цепочка"] - 80
    works1 = m.get("ночь3", m["доска закрыта"] + 30)
    ch = [
        {"key": "idea", "title": "СВОЁ ХОЗЯЙСТВО", "sub": "уголь сам не придёт", "music": "morning", "clips": [
            {"a": idea0, "b": m["дом"],
             "cam": [K(idea0, 1.0, 640, 360), K(VOF["k01"], 1.25, 640, 400), K(m["дом"], 1.3, 640, 400)]}]},
        {"key": "home", "title": "ДОМ ДЛЯ ЧЕРВЯ", "sub": "нора · кормушка · ящик", "music": "descent", "clips": [
            {"a": m["дом"], "b": vend("k02"),
             "cam": [K(m["дом"], 1.15, 640, 390), K(m["ящик"], 1.2, 600, 390), K(vend("k02"), 1.25, 640, 400)]}]},
        {"key": "tame", "title": "ПРИРУЧАЕМ", "sub": "яблоко в лапе", "music": "gondola", "clips": [
            {"a": tame0, "b": vend("k04"),
             "speed": [(m["сердечки"] - 14, m["сердечки"] + 10, 0.5)],
             "cam": [K(tame0, 1.1, 640, 380), K(m["червь"] + 40, 1.3, 620, 400),
                     K(m["сердечки"], 1.55, 610, 400), K(m["друг"], 1.55, 620, 400),
                     K(m["жужа"], 1.3, 640, 390), K(vend("k04"), 1.3, 640, 390)]}]},
        {"key": "trip", "title": "ПЕРВЫЙ РЕЙС", "sub": "одно яблоко — один рейс", "music": "jumps", "clips": [
            {"a": vend("k04"), "b": trip0 + 30,
             "cam": [K(vend("k04"), 1.2, 640, 390), K(m["кормим"], 1.5, 660, 400), K(trip0 + 30, 1.3, 640, 400)]},
            {"a": trip0 + 30, "b": coal1 - 20, "speed": [(trip0 + 40, coal1 - 30, 8.0)], "fast": True, "fast_label": "×8",
             "cam": [K(trip0 + 30, 1.3, 640, 400), K(coal1 - 20, 1.4, bx + 60, 410)]},
            {"a": coal1 - 20, "b": vend("n02"),
             "cam": [K(coal1 - 20, 1.4, bx + 60, 410), K(coal1 + 20, 1.7, bx + 30, by), K(VOF["k05"] + 60, 1.4, 620, 400),
                     K(vend("n02"), 1.2, 640, 400)]},
            {"a": vend("n02"), "b": coal2 + 40, "speed": [(vend("n02") + 10, coal2 - 10, 12.0)], "fast": True,
             "fast_label": "×12", "cam": [K(vend("n02"), 1.2, 640, 400), K(coal2 + 40, 1.5, bx + 40, by)]}]},
        {"key": "ninja", "title": "НОЧЬ: НИНДЗЯ", "sub": "отбей звёздочку", "music": "cave", "clips": [
            {"a": ninja0, "b": vend("t07"),
             "speed": [(m["спасибо"] - 24, m["спасибо"] + 4, 0.4)],
             "cam": [K(ninja0, 1.1, 640, 370), K(m["ниндзя"], 1.15, 660, 370), K(m["спасибо"], 1.4, 680, 380),
                     K(vend("t07"), 1.2, 680, 380)]}]},
        {"key": "theft", "title": "КРАЖА", "sub": "пока все заняты", "music": "night", "clips": [
            {"a": theft0, "b": tip + 80,
             "cam": [K(theft0, 1.1, 640, 370), K(m["дрожь"], 1.3, 640, 400), K(thief, 1.55, 640, 420),
                     K(tip, 1.7, 640, 420), K(tip + 80, 1.4, 640, 400)],
             "shake": [(m["дрожь"], thief + 20, 6.0), (tip - 6, tip + 26, 10.0)]}]},
        {"key": "clues", "title": "КТО ЭТО БЫЛ?", "sub": "улики", "music": "lunch", "clips": [
            {"a": clues0, "b": m["склад"], "speed": [(vend("t08") + 6, VOF["k08"] - 12, 2.5)],
             "cam": [K(clues0, 1.15, 640, 380), K(m["улики"], 1.5, 620, 410), K(VOF["t08"] + 40, 1.7, 600, 430),
                     K(VOF["k08"], 1.35, 660, 390), K(m["склад"], 1.3, 660, 390)]}]},
        {"key": "store", "title": "СТРОИМ СКЛАД", "sub": "пол · стены · дверь · фонарь", "music": "descent", "clips": [
            {"a": m["пол"] - 20, "b": m["мебель"], "speed": [(m["пол"] + 10, m["мебель"] - 10, 2.0)], "fast": True,
             "fast_label": "×2", "cam": [K(m["пол"] - 20, 1.1, 640, 380), K(m["мебель"], 1.2, 660, 400)]},
            {"a": m["мебель"], "b": m["стены"],
             "cam": [K(m["мебель"], 1.2, 660, 400), K(m["стены"], 1.25, 680, 400)]},
            {"a": m["стены"], "b": m["фонарь"], "speed": [(m["стены"] + 10, m["фонарь"] - 10, 2.0)], "fast": True,
             "fast_label": "×2", "cam": [K(m["стены"], 1.25, 680, 400), K(m["фонарь"], 1.2, 640, 380)]},
            {"a": m["фонарь"], "b": m["закрыл"] + 30,
             "cam": [K(m["фонарь"], 1.2, 640, 380), K(m["дверь"], 1.45, 540, 390), K(m["открыл"], 1.75, 510, 400),
                     K(m["вошёл"], 1.5, 560, 400), K(m["закрыл"], 1.6, 520, 400), K(m["закрыл"] + 30, 1.4, 560, 390)]}]},
        {"key": "jobs", "title": "РАБОЧИЕ МЕСТА", "sub": "корзина · тележки · копилка", "music": "jumps", "clips": [
            {"a": VOF["t11"] - 20, "b": vend("k10"),
             "cam": [K(VOF["t11"] - 20, 1.1, 640, 380), K(m["корзина"], 1.4, 760, 400), K(m["тележка"], 1.4, 660, 400),
                     K(m["копилка"], 1.5, 780, 400), K(m["рыбки"] + 30, 1.6, 800, 400), K(vend("k10"), 1.3, 720, 390)]}]},
        {"key": "night2", "title": "ТРИ РАБОТНИКА", "sub": "и незваный гость", "music": "race", "clips": [
            {"a": n2_0, "b": vend("t13"),
             "speed": [(m["работник1"] - 24, m["работник1"] + 4, 0.4)],
             "cam": [K(n2_0, 1.1, 640, 370), K(m["ниндзя2"], 1.15, 640, 370), K(m["работник1"], 1.35, 640, 380),
                     K(VOF["t13"], 1.25, 640, 380), K(vend("t13"), 1.2, 640, 380)]},
            {"a": raid0, "b": vend("k12") + 12,
             "cam": [K(raid0, 1.2, 640, 380), K(m["уполз"], 1.5, 700, 380), K(vend("k12") + 12, 1.3, 680, 380)]}]},
        {"key": "works", "title": "РАБОТАЕТ САМО", "sub": "доска хозяйства", "music": "morning", "clips": [
            {"a": works0, "b": works1,
             "cam": [K(works0, 1.1, 640, 380), K(m["цепочка"], 1.3, 640, 400), K(VOF["t14"], 1.2, 640, 390),
                     K(m["доска"], 1.0, 640, 360), K(m["доска закрыта"], 1.07, 640, 350), K(works1, 1.2, 640, 390)]}]},
    ]
    # Неполный дубль (проба) обрывается раньше — монтируем то, что снято.
    if all(k in m for k in ("тень", "рыбка", "анонс")):
        # Тень идёт к копилке и возится у неё секунд двадцать: оставляем её выход и саму кражу.
        shade0 = VOF["n07"] - 20
        shade1 = vend("n07", 1.2)
        grab0 = max(shade1 + 30, m["рыбка"] - 170)
        ch.append({"key": "shade", "title": "ТРЕТЬЯ НОЧЬ", "sub": "кто-то идёт…", "music": "cave", "clips": [
            {"a": shade0, "b": shade1, "cam": [K(shade0, 1.1, 640, 370), K(shade1, 1.2, 660, 380)]},
            {"a": grab0, "b": vend("t15", 0.8),
             "cam": [K(grab0, 1.2, 640, 390), K(m["рыбка"] - 20, 1.6, 640, 400), K(m["рыбка"] + 30, 1.6, 640, 400),
                     K(VOF["k14"] + 20, 1.15, 560, 390), K(vend("t15", 0.8), 1.2, 560, 390)],
             "shake": [(m["рыбка"] - 4, m["рыбка"] + 24, 7.0)]}]})
    if all(k in m for k in ("анонс", "конец")):
        spots = {"Rod": 516, "Stall": 600, "Bench": 686, "Guard": 764, "Mail": 980}
        cam = [K(m["анонс"] + 4, 1.2, 700, 340)]
        for kind, x in spots.items():
            if f"анонс:{kind}" in m:
                cam += [K(m[f"анонс:{kind}"] + 22, 2.3, x, 322), K(m[f"анонс:{kind}"] + 70, 2.3, x, 322)]
        cam.append(K(m["конец"], 1.3, 760, 340))
        ch.append({"key": "next", "title": "ВО ВТОРОЙ СЕРИИ", "sub": "кто таскает рыбки?", "music": "jumps", "clips": [
            {"a": m["анонс"] + 4, "b": m["конец"], "cam": cam}]})
    return ch


def hook():
    """Крючок: утро, Кир бежит к перевёрнутому ящику — до его реплики, чтобы облачко не спорило с надписью."""
    a = M["улики"] - 105
    return {"a": a, "b": a + 120,
            "cam": [K(a, 1.3, 620, 390), K(a + 70, 1.7, 600, 410), K(a + 120, 1.9, 596, 414)],
            "shake": [(a + 30, a + 80, 4.0)]}


SPEAKER = {"yt_hook": "kir"}
for key in FD.LINES:
    if not key.startswith("yt_"):
        SPEAKER[key] = {"n": "nar", "t": "tim", "k": "kir"}[key[0]]

RECIPES = {
    "нора": ("НОРА: 4 бревна + 6 глины", WORM_PINK),
    "кормушка": ("КОРМУШКА: 3 бревна + 2 камня", APPLE),
    "ящик": ("ЯЩИК ЗАПРОСА: 4 бревна + слиток меди", COAL_GREY),
    "корзина": ("КОРЗИНА: 2 бревна + 3 цветка", E.GREEN),
    "тележка": ("ТЕЛЕЖКА: 5 брёвен + медь + железо", E.ORANGE),
    "копилка": ("КОПИЛКА: 2 слитка меди + железо", FISH),
}
TEASER_NAMES = {"Rod": "УДОЧКА", "Stall": "ПРИЛАВОК", "Bench": "ВЕРСТАК", "Guard": "СТОРОЖ", "Mail": "ПОЧТОВАЯ РАКЕТА"}


def farm_events(tl, at, add, sfx, chs):
    """Надписи ролика: рецепты, слова игры, улики, чек-лист склада, счёт работников."""
    def t_of(label, off=0):
        return E.out_time(tl, M[label] + off) if label in M else None

    starts = {tl["chapters"][ci]["key"]: t0 for ci, t0 in chs}
    order = [tl["chapters"][ci]["key"] for ci, _ in chs]

    def ch_end(key):
        """Когда кончается глава key (с) — плашки главы живут до её конца."""
        if key not in starts:
            return None
        k = order.index(key)
        return (starts[order[k + 1]] if k + 1 < len(order) else tl["segs"][-1].t0) - 0.35

    def words(part, chapter, last=False):
        """Плашка «игра говорит» — в тот миг, когда игра это сказала, и не дольше своей главы."""
        text, f = said(part, last)
        t = E.out_time(tl, f + 8) if f is not None else None
        end = ch_end(chapter)
        if t is None or end is None:
            return
        add(t, min(max(3.2, len(text) / 16.0), max(1.5, end - t)), "gameword", text=text)
        sfx.append((t, "ding", {}))

    # Дом для червя и рабочие места: карточка рецепта в миг установки.
    for row, label in enumerate(("нора", "кормушка", "ящик")):
        t = t_of(label)
        end = ch_end("home")
        if t is not None and end is not None:
            add(t, max(1.5, end - t - 0.3), "callout", text=RECIPES[label][0], color=RECIPES[label][1], row=2 - row, icon=None)
            sfx.append((t, "pop", {"f0": 700 + 90 * row}))
    for row, label in enumerate(("корзина", "тележка", "копилка")):
        t = t_of(label)
        end = ch_end("jobs")
        if t is not None and end is not None:
            add(t, max(1.5, end - t), "callout", text=RECIPES[label][0], color=RECIPES[label][1], row=2 - row, icon=None)
            sfx.append((t, "pop", {"f0": 700 + 90 * row}))
    # Приручение: счёт сердечек.
    add(t_of("сердечки", 4), 2.4, "shout", lines=["2 СЕРДЕЧКА!"], y=0.14, color=WORM_PINK)
    add(t_of("друг", 4), 2.0, "shout", lines=["3 — ДРУГ!"], y=0.14, color=WORM_PINK)
    if FACTS.get("worm"):
        add(t_of("жужа", 20), 2.4, "shout", lines=[FACTS["worm"].upper() + "!"], y=0.14, small=True)
    # Рейс.
    add(t_of("кормим", 4), 2.2, "key", letter="E", text="яблоки в кормушку")
    add(t_of("уголь", 6), 2.2, "shout", lines=["+4 УГЛЯ"], y=0.14, color=E.YEL)
    # Ниндзя: отбить звёздочку; слова игры про рецепты.
    add(at("t06", off=4.6), 2.6, "shout", lines=["ОТБЕЙ ЗВЁЗДОЧКУ!"], y=0.14, small=True)
    words("В рецептах появились", "ninja")
    # Кража.
    add(t_of("дрожь", 6), 2.4, "warn", text="ЗЕМЛЯ ДРОЖИТ!")
    stolen = FACTS.get("stolen")
    if stolen:
        add(t_of("опрокинут", 8), 2.6, "shout", lines=[f"−{stolen} УГЛЯ"], y=0.14, color=E.RED)
        sfx.append((t_of("опрокинут", 8) or 0.0, "hit", {"vol": 0.7}))
    # Улики — по фразам героев.
    clues = [("k07", 0.2, "ЯЩИК ПЕРЕВЁРНУТ", E.RED), ("t08", 0.4, "НОРА ПОД ЯЩИКОМ", WORM_PINK),
             ("k08", 1.6, "КАМЕНЬ НЕ ГРЫЗЁТ", STONE), ("k08", 3.0, "СВЕТА БОИТСЯ", E.YEL)]
    end = ch_end("clues")
    for row, (key, off, text, color) in enumerate(clues):
        t = at(key, off=off)
        if t is not None and end is not None:
            add(t, end - t, "callout", text=text, color=color, row=3 - row, icon=None)
            sfx.append((t, "pop", {"f0": 640 + 70 * row}))
    # Склад: чек-лист по мере стройки.
    steps = [("мебель", "ПОЛ — КАМЕНЬ", STONE), ("фонарь", "СТЕНЫ И КРЫША", STONE), ("дверь", "ФОНАРЬ", E.YEL),
             ("открыл", "ДВЕРЬ", E.ORANGE)]
    end = ch_end("store")
    for row, (label, text, color) in enumerate(steps):
        t = t_of(label)
        if t is not None and end is not None:
            add(t, max(1.0, end - t), "callout", text=text, color=color, row=3 - row, icon=None)
            sfx.append((t, "ding", {"m": 76 + 2 * row}))
    add(at("t10", off=0.2), 2.4, "key", letter="E", text="открыть дверь")
    # Копилка.
    add(t_of("рыбки", 4), 2.4, "shout", lines=["РЫБКА ЗА СМЕНУ"], y=0.14, small=True, color=FISH)
    # Вторая ночь: счёт работников и слова игры о спасённом ящике.
    names = [v[1] for _, v in sorted((FACTS.get("workers") or {}).items())]
    for n in (1, 2, 3):
        t = t_of(f"работник{n}", 6)
        if t is not None:
            add(t, 1.8, "shout", lines=[f"{n} ИЗ 3" + ("!" if n == 3 else "")], y=0.14, small=n < 3)
    if names:
        add(at("t13", off=3.4), 3.0, "shout", lines=[" · ".join(str(n).upper() for n in names if n)], y=0.14, small=True,
            color=E.LILAC)
    words("уполз", "night2", last=True)
    # Цепочка — по словам рассказчицы; доска — её строка.
    chain = [(0.6, "ЯБЛОНЯ → КОРЗИНА → СУНДУК", E.GREEN), (2.9, "ТЕЛЕЖКА → КОРМУШКА", APPLE),
             (4.9, "ЖУЖА → ЯЩИК", WORM_PINK), (6.6, "ТЕЛЕЖКА → СКЛАД", COAL_GREY)]
    end = t_of("доска")
    for row, (off, text, color) in enumerate(chain):
        t = at("n06", off=off)
        if t is not None and end is not None:
            add(t, end - t - 0.2, "callout", text=text, color=color, row=3 - row, icon=None)
            sfx.append((t, "pop", {"f0": 640 + 70 * row}))
    add(t_of("доска", 10), 2.2, "key", letter="J", text="журнал → хозяйство", y=0.9)
    # Третья ночь и анонс.
    add(t_of("рыбка", 4), 2.2, "warn", text="РЫБКУ УТАЩИЛИ!")
    for kind, name in TEASER_NAMES.items():
        t = t_of(f"анонс:{kind}", 6)
        if t is not None:
            add(t, 1.5, "shout", lines=[name], y=0.16, small=True)


# ------------------------------------------------------------------ СЧЁТЧИК УГЛЯ

def coal_at(s):
    """Уголь в хозяйстве на кадре записи s и кадр последней перемены."""
    value, since, prev = 0, -10 ** 9, 0
    for f, n in COAL:
        if f <= s:
            prev, value, since = value, n, f
    return value, since, prev


NIGHT_PARTS = {"ninja", "theft", "night2", "shade"}


def coal_counter(r, img, t, sg, j, cam, rect):
    if sg.kind != "raw":
        return
    if sg.part in NIGHT_PARTS:
        # Ночь в игре тёмная: в ролике её поднимаем, чтобы было видно, кто что делает.
        img.paste(ImageEnhance.Brightness(img).enhance(1.5))
    s = getattr(r, "cur_s", 0)
    hooked = sg.part == "hook"
    if not hooked and M.get("доска", 10 ** 9) - 2 <= s <= M.get("доска закрыта", -1) + 2:
        return   # журнал открыт во весь кадр: счётчик его не закрывает
    if hooked:
        # Крючок: счётчик падает вдвое на глазах — нить заявлена в первые секунды.
        lost = int(FACTS.get("stolen") or 4)
        lt = t - sg.t0
        value, prev, age = (lost * 2, lost * 2, 9.0) if lt < 1.0 else (lost, lost * 2, lt - 1.0)
    else:
        if not COAL or s < COAL[0][0] or s < M.get("уголь", 0) - 30 or s >= M.get("анонс", 10 ** 9):
            return
        value, since, prev = coal_at(s)
        age = (s - since) / SF
    x0, y0, rw, rh = rect
    big = rw > 1200
    left_side = not hooked and "t13" in VOF and VOF["t13"] - 20 <= s <= vend("t13", 0.6)
    drop = value < prev and age < 6.0
    rise = value > prev and age < 1.2
    color = E.RED if drop else E.YEL
    pulse = 1.0 + (0.35 * max(0.0, 1.0 - age / 0.5) if (rise or drop) and age >= 0 else 0.0)
    label = E.text_img("УГОЛЬ", "bahn", 30 if big else 26, E.SNOWC, stroke=4, wdth=86)
    num = E.text_img(str(value), "black", 86 if big else 70, color, stroke=8, shadow=4)
    w = max(label.width, num.width) + 96
    h = num.height + label.height + 26
    cx = x0 + w / 2 + 34 if left_side else x0 + rw - w / 2 - 34
    cy = y0 + (132 if big else 150) + h / 2
    shake = 5 * math.sin(age * 46) * max(0.0, 1.0 - age / 0.7) if drop else 0.0
    d = ImageDraw.Draw(img, "RGBA")
    d.rounded_rectangle((cx - w / 2 + shake, cy - h / 2, cx + w / 2 + shake, cy + h / 2), radius=22,
                        fill=E.INK + (205,), outline=color + (235,) if drop else (255, 255, 255, 110), width=3)
    # Кусок угля — пиксельный значок слева.
    ix, iy = cx - w / 2 + 34 + shake, cy + 6
    d.polygon([(ix - 16, iy + 4), (ix - 6, iy - 16), (ix + 12, iy - 12), (ix + 18, iy + 6), (ix + 4, iy + 18), (ix - 10, iy + 14)],
              fill=(42, 44, 56, 255), outline=(190, 196, 214, 255))
    d.line((ix - 4, iy - 8, ix + 6, iy - 6), fill=(120, 126, 150, 255), width=2)
    E.place(img, label, cx + 22 + shake, cy - h / 2 + label.height / 2 + 10)
    E.place(img, num, cx + 22 + shake, cy + label.height / 2 + 2, scale=pulse)
    # Шрам кражи: красная строка под счётчиком остаётся до конца ролика.
    lost = int(FACTS.get("stolen") or 0)
    scar = (hooked and value < prev) or (not hooked and "опрокинут" in M and s >= M["опрокинут"])
    if lost and scar:
        tag = E.pill(f"УКРАДЕНО {lost}", "bahn", 26 if big else 22, E.SNOWC, E.RED, padx=14, pady=6, wdth=90)
        E.place(img, tag, cx + shake, cy + h / 2 + tag.height / 2 + 8)


def ev_gameword(self, img, lt, dur, p, cam, rect):
    """Слова игры — строка, которую игра сказала герою: плашка внизу, как уведомление в игре."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    out = E.ease_in((lt - (dur - 0.3)) / 0.3)
    e = E.ease_out(lt / 0.3)
    size = 38 if big else 34
    max_w = rw * (0.72 if big else 0.9)
    words_list = p["text"].split()
    lines, cur = [], ""
    for wd in words_list:
        probe = (cur + " " + wd).strip()
        if cur and E.text_img(probe, "bahn", size, E.SNOWC, wdth=92).width > max_w:
            lines.append(cur)
            cur = wd
        else:
            cur = probe
    if cur:
        lines.append(cur)
    ims = [E.text_img(line, "bahn", size, E.SNOWC, stroke=3, wdth=92) for line in lines]
    tag = E.text_img("ИГРА ГОВОРИТ", "bahn", 24, E.YEL, stroke=3, wdth=86)
    w = max(max(im.width for im in ims), tag.width) + 64
    h = sum(im.height for im in ims) + 6 * (len(ims) - 1) + tag.height + 40
    cx = x0 + rw / 2
    cy = y0 + rh - (150 if big else 300) - h / 2 + 30 * (1 - e)
    a = e * (1 - out)
    panel = Image.new("RGBA", (int(w), int(h)), (0, 0, 0, 0))
    pd = ImageDraw.Draw(panel)
    pd.rounded_rectangle((0, 0, w - 1, h - 1), radius=18, fill=E.INK + (225,), outline=E.YEL + (230,), width=3)
    E.place(img, panel, cx, cy, alpha=a)
    E.place(img, tag, cx, cy - h / 2 + tag.height / 2 + 12, alpha=a)
    y = cy - h / 2 + tag.height + 24
    for im in ims:
        E.place(img, im, cx, y + im.height / 2, alpha=a)
        y += im.height + 6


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
    """Превью A/B (1280×720) из кадров записи → motion/."""
    import yt_art as YA
    out = VID / "motion"
    cats = [("tim_work", 0.10, 0.62, False), ("kira_stand", 0.90, 0.62, False)]
    theft = raw_frame(M["опрокинут"] - 20)     # дикий червь у ящика
    clue = raw_frame(M["улики"] + 30)          # утро, перевёрнутый ящик
    YA.thumbnail(clue, (640, 400), 1.9, ["КТО УКРАЛ", "НАШ УГОЛЬ?!"], str(out / "thumb_a.jpg"), cats=cats,
                 sticker_text="СВОЁ ХОЗЯЙСТВО", sticker_at=(0.76, 0.66))
    YA.thumbnail(theft, (640, 400), 2.2, ["ВОР", "ПОД ЗЕМЛЁЙ!"], str(out / "thumb_b.jpg"), cats=cats[:1],
                 sticker_text="−4 УГЛЯ", sticker_at=(0.80, 0.70))
    for name in ("thumb_a.jpg", "thumb_b.jpg"):
        print(out / name)


def setup():
    E.VID = VID
    E.RAW = VID / "raw" / f"{TAKE}.avi"
    E.OUT = VID / "motion"
    E.MARKS = D
    E.VO = dict(VOF)
    E.SPEAKER = SPEAKER
    E.WORD = {}
    E.CHAPTERS = chapters("youtube")
    E.SHORTS = chapters("shorts")
    E.HOOK = hook()
    E.OUTRO_LEN = 10.0
    E.LINES = lambda: FD.LINES
    E.TRACK = None
    E.PROJECT = "own_farm_motion"
    E.SHORTS_NAME = "own_farm_shorts_v"
    E.CLOCK_LABEL = None
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL), "nar": ("РАССКАЗЧИЦА", (150, 200, 255))}
    E.GAME_VOL = {"hook": 1.0, "theft": 1.0}
    E.GAME_VOL_DEFAULT = 0.75
    E.HOOK_TEXT = ["КТО УКРАЛ", "НАШ УГОЛЬ?!"]
    E.HOOK_SHOUT_AT = 0.5
    E.HOOK_SAY = FD.LINES["yt_hook"]
    E.OUTRO_Q = "ПОСТРОИШЬ СВОЁ ХОЗЯЙСТВО?"
    E.OUTRO_SAY = FD.LINES["yt_outro"]
    E.OUTRO_CATS = ("tim_work", "kira_stand")
    E.OUTRO_TIMES = (3.0, 3.9, 5.3)
    E.PROJECT_EVENTS = farm_events
    E.PROJECT_OVERLAY = coal_counter
    setattr(E.Renderer, "ev_gameword", ev_gameword)


def master():
    """Мастер-копия после join: лимитер истинного пика и подпись BT.709; видео не перекодируется.

    Без лимитера проверка экспорта находит пик −0,7 dBTP (после сжатия YouTube — треск),
    без подписи цвет зависит от плеера. Лимитер — тот же, что в resort_edit.py.
    """
    import subprocess
    out = VID / "motion"
    name = "own_farm_motion"
    tmp = out / f"{name}_master.mp4"
    subprocess.run([str(E.FF), "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", str(out / f"{name}_parts.txt"),
                    "-i", str(out / f"{name}.wav"), "-map", "0:v", "-map", "1:a", "-c:v", "copy",
                    "-bsf:v", "h264_metadata=colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1"
                              ":video_full_range_flag=0",
                    "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                    "-af", "aresample=192000,alimiter=limit=0.84:level=disabled,aresample=48000",
                    "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-movflags", "+faststart", str(tmp)], check=True)
    os.replace(tmp, out / f"{name}.mp4")
    print(out / f"{name}.mp4")


if __name__ == "__main__":
    setup()
    if sys.argv[1:2] == ["thumbs"]:
        thumbs()
        sys.exit(0)
    if sys.argv[1:2] == ["master"]:
        master()
        sys.exit(0)
    E.main()
