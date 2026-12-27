"""Звук шортсов «Информатика с котиками Мурры»: голоса, музыка и шумы шести роликов — свой синтез на numpy.

    python3 tools/video/informatics_shorts_score.py ten     # .work/informatics-shorts/sound/ten.wav и громкость
    python3 tools/video/informatics_shorts_score.py all

Музыка — та же, что в выпусках серии (resort_music.py, настроение «snow»), и она участвует в шутке: в «Десяти
рыбках» плёнка встаёт под рыбопадом, гости наступают на гамму до–си (а «до» достаётся Киру только со второго
раза), в «Гладь, пока мурлычу» такт заело, на «x := 0;» музыка обнуляется вместе с копилкой, а в «Если Тим спит»
её сменяет колыбельная. Сведение, громкость (−15 LUFS) и потолок пиков — общие с шортсами «Звёздного зёрнышка»
(star_shorts_score.py), приёмы и луг — из шортсов физики (physics_shorts_score.py). Секунды событий берутся из
сценария (informatics_shorts_director.py). Монтаж (informatics_shorts_motion.py) зовёт build(code, секунды).
"""
import functools
from pathlib import Path
import sys

import numpy as np
from scipy.signal import butter, resample_poly, sosfilt

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import resort_music as RM  # noqa: E402
import star2_score as SC2  # noqa: E402
import star3_director as D3  # noqa: E402
import star3_score as SC3  # noqa: E402
import star_shorts_score as SS  # noqa: E402
import physics_shorts_score as PS  # noqa: E402
import informatics_shorts_director as ID  # noqa: E402
from informatics_shorts_lines import LINES  # noqa: E402

# Сценарии прежних серий при импорте настраивают star3_director на себя — возвращаем информатику.
D3.CAST = "res://tools/video/informatics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = ID.VID, ID.RAW, ID.VOICE

SR = SS.SR
add, tone = SC2.add, SC2.tone
VOICE = ID.VOICE
bed, breeze, birds, tape_stop, whoosh = PS.bed, PS.breeze, PS.birds, PS.tape_stop, PS.whoosh
BAR_SEC = 4 * PS.BEAT_SEC        # такт музыки серии, с

SS.VOICE = VOICE                 # реплики — голоса Тима и Кира из videos/informatics-shorts/voice
SS.recording.cache_clear()


# ------------------------------------------------------------------ СЦЕНАРИЙ
@functools.lru_cache(maxsize=None)
def script(code):
    """Планы ролика из сценария: [(секунда начала, план)] и все реплики [(секунда, ключ, кто)]."""
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    shots, said, start = [], [], 0.0
    for shot in ID.SHORTS[code][1]():
        shots.append((start, shot))
        said += [(start + t, key, who) for t, key, who in shot["say"]]
        start += shot["sec"]
    return shots, sorted(said), start


SS.script = script               # Track и build из star_shorts_score берут сценарий отсюда


def clock(sec):
    return SC3.clock(sec)


def side_of(x, cam):
    """Столбец площадки → сторона в стерео: cam — столбец в середине кадра."""
    return float(np.clip((x - cam) / 5.0, -0.7, 0.7))


# ------------------------------------------------------------------ МУЗЫКА
def later(sec, t, start):
    """Музыка серии с секунды t ролика и до конца (start — с какой секунды петли): вступает мягко."""
    return SC3.edges(bed(sec - t + 0.5, start), 0.3, 0.01)


@functools.lru_cache(maxsize=None)
def march():
    """Под гамму гостей: те же бас, бочка и бубенцы, что в музыке серии, но 125 уд/мин (гость — четверть, 0,48 с)
    и без мелодии: её играют сами гости. Такты — соль, до, соль, до…; громкость — как у музыки серии."""
    rng = np.random.default_rng(7)
    chords = [[55, 59, 62], [60, 64, 67]] * 4
    loop = np.concatenate([RM.bar(i, rng, chords, [[None] * 8] * 8, 125) for i in range(8)])
    sos = butter(4, 5000, "low", fs=RM.SR, output="sos")
    late = int(0.012 * RM.SR)
    st = np.stack([sosfilt(sos, loop), sosfilt(sos, np.concatenate([np.zeros(late), loop[:-late]]))], axis=1)
    st = resample_poly(st, 160, 147, axis=0)
    return st / np.sqrt((st ** 2).mean()) * 10 ** (PS.MUSIC_RMS / 20)


def part(loop, start, sec):
    """Кусок петли: с секунды start, длиной sec."""
    a = int(round(start * SR))
    return loop[a:a + int(round(sec * SR))]


# ------------------------------------------------------------------ ШУМЫ
def hops(tr, times, side=0.0, vol=0.05, land=0.24):
    """Котик подпрыгивает: свист вверх, на посадке — мягкий шлепок."""
    for k, at in enumerate(times):
        tr.fx(SS.fwip(vol * (1 - 0.15 * (k % 3)), 620, 1150, 0.1), at, side=side)
        tr.fx(PS.paw_step(60 + k, vol * 1.6), at + land, side=side)


def tick(line, vol=0.07):
    """Полоса листинга встала на строку: чем ниже строка, тем ниже щелчок."""
    return SC2.sfx_tick(vol, {1: 1500, 2: 1260, 3: 1000}.get(line, 1260))


def key_press(seed=0, vol=0.12):
    """Клавиша: сухой щелчок и глухой корпус."""
    t = clock(0.07)
    snap = SC3.band(SC3.noise(0.07, 920 + seed), 1800, 6500) * np.exp(-t * 130)
    body = np.sin(2 * np.pi * (230 + 25 * (seed % 3)) * t) * np.exp(-t * 75) * 0.7
    return (snap + body) * vol


def flop(seed=0, vol=0.12):
    """Рыбка шлёпнулась: мокрый шлепок, у каждой — свой голос."""
    rng = np.random.default_rng(930 + seed)
    t = clock(0.13)
    wet = SC3.band(SC3.noise(0.13, 940 + seed), 900, 4200) * np.exp(-t * rng.uniform(38, 60)) * np.clip(t / 0.003, 0, 1)
    body = SC3.glide(rng.uniform(170, 260) * np.exp(-t * 9) + 70) * np.exp(-t * 32) * 0.7
    return (wet + body) * vol


def cog(seed=0, vol=0.14):
    """Шаг заводного котика: «тик-так» шестерёнок и короткий скрип пружины."""
    out = np.zeros(int(0.4 * SR))
    add(out, SC2.sfx_tick(vol, 880), 0.0)
    add(out, PS.clack(vol * 0.45, 980, 8 + seed), 0.0)
    add(out, SC2.sfx_tick(vol * 0.8, 1240), 0.17)
    t = clock(0.3)
    teeth = 0.5 + 0.5 * np.sign(np.sin(2 * np.pi * 27 * t))
    add(out, SC3.band(SC3.noise(0.3, 950 + seed), 700, 2600) * teeth * np.sin(np.pi * t / 0.3) * vol * 0.35, 0.02)
    return out


def refusal(vol=0.16):
    """«Не могу»: два низких гудка."""
    out = np.zeros(int(0.7 * SR))
    for at, m in ((0.0, 52), (0.2, 47)):
        add(out, tone(m, 0.17 if at == 0 else 0.34, "square", vol, a=0.004, d=0.04, s=0.7, r=0.06), at)
    return SC3.under(out, 1800)


def huh(vol=0.13):
    """Заводной котик не понял: «бип-бип?» — второй гудок вопросительно ползёт вверх."""
    out = np.zeros(int(0.36 * SR))
    for at, length, m, rise in ((0.0, 0.07, 72, 0), (0.11, 0.17, 74, 6)):
        t = clock(length)
        freq = 440 * 2 ** ((m - 69 + rise * (t / length) ** 1.5) / 12)
        sig = SC3.glide(freq) + 0.3 * np.sign(SC3.glide(freq))
        add(out, SC3.edges(sig, 0.006, 0.03) * vol, at)
    return SC3.under(out, 2600)


def bwomp(vol=0.3):
    """Счётчик обнулился: унылый тон съезжает вниз."""
    sec = 0.75
    t = clock(sec)
    freq = 262 * np.where(t < 0.16, 1.0, 1 - 0.36 * np.clip((t - 0.16) / 0.5, 0, 1)) * (1 + 0.02 * np.sin(2 * np.pi * 6 * t))
    sig = SC3.glide(freq) + 0.35 * np.sign(SC3.glide(freq)) + 0.3 * SC3.glide(freq / 2)
    return SC3.under(SC3.edges(sig * np.exp(-t * 1.6), 0.008, 0.25), 1500) * vol


def tiptoe(vol=0.07, up=True):
    """Лапка крадётся: щипки на цыпочках."""
    out = np.zeros(int(0.8 * SR))
    for k, m in enumerate((57, 60, 63, 66) if up else (66, 60)):
        add(out, tone(m, 0.16, "pluck", vol), k * 0.085)
    return out


def swish(sec, seed=0, vol=0.1):
    """Лапка провела по шёрстке: одно «шух»."""
    t = clock(sec)
    return SC3.band(SC3.noise(sec, 960 + seed), 900, 4600) * np.sin(np.pi * t / sec) ** 2 * vol


# ------------------------------------------------------------------ 1. «ПОПРОСИЛ МИЛЛИОН РЫБОК» (I02)
def ten():
    """Две рыбки — два шлепка. На «Лови!» плёнка встаёт вместе с падением: шестьдесят четыре мокрых шлепка.
    Музыка возвращается, когда Кир выныривает из горки."""
    tr = SS.Track("ten")
    sec = tr.sec
    kir, tim, mid = side_of(364.15, 366), side_of(367.6, 366), 0.0
    tr.fx(breeze(sec + 1, 255), 0)
    tr.fx(birds(sec, 11), 0)
    hops(tr, (0.9, 1.25), kir)
    tr.fx(SS.fwip(0.06, 700, 1300, 0.16), 2.4, side=mid)                              # две рыбки из лапок в лапки
    tr.fx(flop(1, 0.16), 2.63, side=kir)
    tr.fx(flop(2, 0.14), 2.74, side=kir)
    for k in range(2):                                                                 # «десять по-двоичному»
        tr.fx(SC2.sfx_tick(0.08, 1300 + 260 * k), 3.38 + 0.12 * k, side=mid)
    tr.fx(SC2.sfx_pop(0.16, 760), 4.12, side=0.05)
    hops(tr, (6.34, 6.7), kir, 0.06)
    for k in range(7):                                                                 # миллион: семь разрядов
        tr.fx(SC2.sfx_tick(0.08, 1100 + 190 * k), 8.08 + 0.065 * k, side=-0.35 + 0.11 * k)
    tr.fx(tone(91, 0.7, "bell", 0.05), 8.56, side=0.3)
    tr.fx(whoosh(0.3, 0.12, 3, 500, 2600), 8.98, side=tim)                             # «Лови!»
    # Рыбопад: первые рыбки свистят, дальше — сплошные шлепки.
    drop, fall, gap = 9.15, 0.45, 0.026
    tr.fx(SS.fall(fall, 1500, 520, 0.12), drop, side=kir)
    rng = np.random.default_rng(64)
    for i in range(64):
        at = drop + fall + gap * i
        tr.fx(flop(10 + i, 0.15 if i < 3 else rng.uniform(0.06, 0.12)), at, side=kir + rng.uniform(-0.15, 0.2))
    tr.fx(SS.thud(0.3, 70, 9), drop + fall, side=kir)
    tr.fx(SC2.sfx_pop(0.18, 1050), 10.87, side=0.05)                                   # на табло — 64
    tr.fx(flop(90, 0.07), 11.42, side=kir + 0.1)                                       # последняя соскользнула
    tr.fx(SC2.sfx_pop(0.3, 520), 11.75, side=kir)                                      # Кир вынырнул
    tr.fx(SS.fwip(0.1, 500, 1500, 0.14), 11.75, side=kir)
    for k, at in enumerate((11.8, 11.86, 11.95)):
        tr.fx(flop(80 + k, 0.09), at, side=kir + 0.08 * (k - 1))
    for k, at in enumerate((12.35, 12.95, 13.55)):                                     # радуется на горке: внизу хлюпает
        tr.fx(SS.fwip(0.05, 620, 1150, 0.1), at, side=kir)
        tr.fx(flop(84 + k, 0.08), at + 0.24, side=kir)
    tr.lines(side={key: kir for key in ("ten_k1", "ten_k2", "ten_k4")} | {key: tim for key in ("ten_t1", "ten_t2", "ten_t3")})
    tr.music(SC3.edges(bed(drop), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, drop), fall), drop)
    tr.music(later(sec, 11.75, 8 * BAR_SEC), 11.75)
    return tr


# ------------------------------------------------------------------ 2. «ВОСЬМОЙ ГОСТЬ» (I07)
SCALE = (72, 74, 76, 77, 79, 81, 83)         # до ре ми фа соль ля си — по ноте на гостя


def stroll(tr, x0, x1, t0, cam, vol=0.045, seed=0):
    """Гость идёт через кадр: шаги едут по стерео вместе с ним."""
    for k in range(int(abs(x1 - x0) / ID.STRIDE / PS.STEP) + 1):
        x = x0 + (x1 - x0) * k * PS.STEP * ID.STRIDE / abs(x1 - x0)
        if abs(x - cam) < 5.2:
            tr.fx(PS.paw_step(seed + k, vol * (0.8 + 0.2 * (k % 2))), t0 + 0.05 + k * PS.STEP, side=side_of(x, cam))


def guest():
    """Каждый гость наступает на свою ноту: до, ре, ми… си. Восьмому — вместо верхнего «до» унылый «бу-у».
    «До!» звучит, когда Кир встаёт на плитку снова."""
    tr = SS.Track("guest")
    sec = tr.sec
    cam, plate_x = 365.2, 364.5
    plate, tim = side_of(plate_x, cam), side_of(368.5, cam)
    near = 0.35 / ID.STRIDE
    tr.fx(breeze(sec + 1, 257), 0)
    tr.fx(birds(sec, 13), 0)
    for i, m in enumerate(SCALE):
        on = 0.9 + 0.48 * i
        t0 = max(-0.2, on - (plate_x - 359.6) / ID.STRIDE)
        stroll(tr, plate_x + ID.STRIDE * (t0 - on), 371.0, t0, cam, 0.03, 100 + 20 * i)
        tr.fx(PS.click(0.13, 900), on - near, side=plate)
        tr.fx(SS.summed(tone(m, 0.5, "pluck", 0.16), tone(m + 12, 0.6, "bell", 0.03)), on - near, side=plate)
        tr.fx(PS.click(0.05, 700), on + near, side=plate)
        tr.fx(SC2.sfx_tick(0.04, 1700), on - near + 0.06, side=0.1)
    # Восьмой — Кир: щёлк, и счётчик в ноль.
    came = 4.38 - near
    stroll(tr, 359.6, plate_x, 4.38 - (plate_x - 359.6) / ID.STRIDE, cam, 0.045, 300)
    tr.fx(PS.click(0.16, 800), came, side=plate)
    for k in range(3):
        tr.fx(SC2.sfx_tick(0.07, 1500 - 320 * k), came + 0.05 + 0.07 * k, side=-0.2)
    tr.fx(bwomp(0.24), came + 0.04, side=plate)
    # Спрыгнул — и встал первым.
    tr.fx(SS.fwip(0.06, 620, 1200, 0.12), 10.45, side=plate)
    tr.fx(PS.click(0.06, 700), 10.5, side=plate)
    tr.fx(PS.paw_step(330, 0.1), 10.75, side=plate + 0.1)
    tr.fx(SS.fwip(0.06, 620, 1200, 0.12), 10.85, side=plate + 0.1)
    tr.fx(PS.click(0.16, 900), 11.1, side=plate)
    tr.fx(SS.summed(tone(84, 0.7, "pluck", 0.16), tone(72, 0.7, "pluck", 0.1)), 11.1, side=plate)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.05), 11.14, side=plate)
    hops(tr, (11.4, 11.9), plate, 0.05)
    tr.lines(side={"guest_t1": tim, "guest_t2": tim, "guest_k1": plate, "guest_k2": plate})
    # Музыка: первый гость — на первую долю такта «до»; на нуле плёнка встаёт; дальше такт сходится с «До!».
    bar_sec = 1.92
    start = bar_sec - (0.9 - near)
    tr.music(SC3.edges(part(march(), start, came), 0.001, 0.01), 0.0)
    tr.music(tape_stop(part(march(), start + came, 0.6), 0.5), came)
    again = 7.0
    tr.music(SC3.edges(part(march(), 3 * bar_sec - (11.1 - again), sec - again + 0.5), 0.35, 0.01), again)
    return tr


# ------------------------------------------------------------------ 3. «НЕТ КНОПКИ «ПРЫГНИ»» (I18)
def robot():
    """На слова котик отвечает «бип-бип?». По ленте — тик-так: шаг, шаг, шаг — «не могу». Кир шагает под те же
    шестерёнки, а прыжок — уже свой."""
    tr = SS.Track("robot")
    sec = tr.sec
    cam = 365.3
    kir, tim = side_of(364.05, cam), side_of(361.25, cam)
    tr.fx(breeze(sec + 1, 259), 0)
    tr.fx(birds(sec, 15), 0)
    hops(tr, (1.45, 1.8), kir, 0.05)
    for at, x in ((1.33, 362.6), (2.28, 362.6), (7.36, 365.6)):                        # «принеси», «пожалуйста», «прыгни»
        tr.fx(huh(), at, side=side_of(x, cam))
    for k in range(4):                                                                 # лента: четыре шага
        tr.fx(SC2.sfx_count(0.05, 79 + 2 * k), 3.96 + 0.075 * k, side=tim)
    tr.fx(PS.click(0.2, 1300), 4.3, side=tim)
    for k, at in enumerate((4.5, 5.0, 5.5)):
        tr.fx(cog(k), at, side=side_of(363.5 + k, cam))
    tr.fx(refusal(0.13), 5.97, side=side_of(366, cam))
    for k, at in enumerate((6.67, 6.75)):                                              # на ленте — «прыгни»
        tr.fx(key_press(k, 0.09), at, side=0.0)
    tr.fx(SC2.sfx_pop(0.1, 900), 10.3, side=0.0)                                       # «программа Кира»
    # «Шаг, шаг… прыг!»
    for k, (at, x) in enumerate(((11.0, 364.4), (11.82, 365.1))):
        tr.fx(cog(5 + k, 0.13), at, side=side_of(x, cam))
        tr.fx(PS.paw_step(340 + k, 0.08), at + 0.05, side=side_of(x, cam))
    tr.fx(SS.boing(0.5, 210, 0.16), 12.62, side=side_of(365.5, cam))
    tr.fx(SC3.pan(whoosh(0.6, 0.2, 4, 500, 2600), 0.05, 0.6), 12.62)
    far = side_of(368.8, cam)
    tr.fx(SS.thud(0.32, 80, 6), 13.22, side=far)
    tr.fx(PS.paw_step(345, 0.12), 13.22, side=far)
    tr.fx(SS.fwip(0.06, 700, 1500, 0.14), 13.42, side=far)
    tr.fx(flop(7, 0.08), 13.5, side=far)
    tr.fx(SC3.shimmer((79, 84, 88, 91), 0.06, 0.06), 13.55, side=far)
    hops(tr, (13.8,), far, 0.05)
    tr.lines(side={key: kir for key in ("robot_k1", "robot_k2", "robot_k3")} | {"robot_t1": tim, "robot_t2": tim})
    # Музыка: на «Не могу» встаёт; под вздох Кира — снова; перед «прыг!» — пауза на вдох.
    stop, again, breath, jump = 5.97, 7.45, 12.2, 12.62
    tr.music(SC3.edges(bed(stop), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, stop), 0.45), stop)
    tr.music(SC3.edges(bed(breath - again, stop), 0.3, 0.06), again)
    tr.music(SC3.edges(bed(sec - jump + 0.5, 8 * BAR_SEC), 0.004, 0.01), jump)
    return tr


# ------------------------------------------------------------------ 4. «ГЛАДЬ, ПОКА МУРЛЫЧУ» (I33)
def stroke_times():
    """Когда Тим проводит лапкой (как считает сценарий): [(секунда, сколько длится одно поглаживание)]."""
    sec, start = tr_sec("purr"), 2.6
    strokes, phase = [], 0.0
    for k in range(int(round((sec - start) * ID.FPS)) + 1):
        t = start + k / ID.FPS
        if int(phase) >= len(strokes):
            strokes.append((t, 1 / ID.purr_rate(t)))
        phase += ID.purr_rate(t) / ID.FPS
    return strokes


def tr_sec(code):
    return script(code)[2]


def purr():
    """«Шух» на каждое поглаживание, мурчание без конца; птицы — сверчки — птицы. Музыку заело: один и тот же
    такт по кругу, всё быстрее; утром отпустило."""
    tr = SS.Track("purr")
    sec = tr.sec
    cam = 365.65
    kir, tim = side_of(365.0, cam), side_of(366.35, cam)
    dark, dawn = 6.0, 12.1
    size = int((sec + 0.5) * SR)
    t = np.arange(size) / SR
    day = np.clip(1 - (t - dark) / 0.8, 0, 1) + np.clip((t - dawn) / 0.5, 0, 1)
    tr.fx(breeze(sec + 1, 261), 0)
    song = np.concatenate([birds(sec, 17), np.zeros((SR, 2))])[:size]
    tr.fx(song * day[:, None], 0)
    tr.fx(SC3.edges(SS.crickets(dawn - dark, 267, 0.04), 0.8, 0.5), dark + 0.3)
    for k, (at, length) in enumerate(stroke_times()):
        tr.fx(swish(length * 0.62, k % 9, 0.09), at + length * 0.1, side=kir)
        climb = min(1.0, max(0.0, (at - 3.6) / 8.0)) if at < 12.6 else 0.2
        tr.fx(SC2.sfx_tick(0.05, 1000 + 900 * climb), at + length * 0.3, side=kir)
    tr.fx(SS.purr(sec - 2.75 + 0.4, 0.2, 3), 2.75, side=kir)
    tr.fx(SC3.shimmer((76, 81, 84, 88), 0.09, 0.03), dawn + 0.1, side=0.4)              # солнце встало
    tr.lines(side={"purr_k1": kir, "purr_k2": kir, "purr_t1": tim, "purr_t2": tim})
    # Музыка: два такта как есть, дальше второй такт — по кругу, быстрее и быстрее, пока не рассвело.
    stuck, free = 2 * BAR_SEC, 12.45
    tr.music(bed(stuck), 0.0)
    again = np.tile(bed(BAR_SEC, BAR_SEC), (10, 1))
    u = clock(free - stuck)
    rate = 1 + 0.28 * np.clip((u - 0.6) / 4.0, 0, 1) - 0.28 * np.clip((u - (free - stuck - 0.5)) / 0.5, 0, 1)
    spun = np.stack([SS.vary(again[:, k], rate) for k in range(2)], axis=1)
    tr.music(SC3.edges(spun, 0.002, 0.02), stuck)
    tr.music(SC3.edges(bed(sec - free + 0.5, 2 * BAR_SEC), 0.01, 0.01), free)
    return tr


# ------------------------------------------------------------------ 5. «ИКС ПЛЮС СТО РЫБОК» (I27)
def plus():
    """Одна рыбка — один звоночек, сто — водопад звоночков вверх. «x := 0;» — пуф, и музыка тоже ноль."""
    tr = SS.Track("plus")
    sec = tr.sec
    cam = 365.5
    kir, tim, pail = side_of(363.55, cam), side_of(367.45, cam), side_of(365.5, cam)
    tr.fx(breeze(sec + 1, 263), 0)
    tr.fx(birds(sec, 19), 0)
    tr.fx(tick(2, 0.1), 4.02, side=0.0)                                                # «положи»
    tr.fx(SS.fwip(0.07, 700, 1500, 0.14), 5.62, side=pail)                             # рыбка — в копилку
    tr.fx(SS.plop(0.2, 1), 5.88, side=pail)
    tr.fx(SC3.shimmer((84, 91), 0.06, 0.08), 5.9, side=pail)
    tr.fx(SC2.sfx_tick(0.06, 1700), 5.95, side=pail)
    for k, at in enumerate((7.82, 7.92, 8.02)):                                        # Кир дописал два нуля
        tr.fx(key_press(k, 0.13), at, side=kir)
    tr.fx(tick(2), 8.45, side=0.0)
    ladder = (72, 74, 76, 79, 81, 84, 86, 88)                                          # пентатоника вверх
    dive, life = 8.45, 1.4
    tr.fx(whoosh(0.5, 0.1, 5, 500, 2200), dive, side=pail)
    for j in range(1, 25):                                                             # сто рыбок (в кадре — 24)
        at = dive + (j - 1) / 24 * 0.65 * life + 0.35 * life
        m = ladder[(j - 1) // 3]
        tr.fx(tone(m + (12 if j % 3 == 0 else 0), 0.5, "bell", 0.05), at, side=pail + 0.25 * ((j % 3) - 1))
        tr.fx(SS.plop(0.07, j % 7), at, side=pail)
    hops(tr, (9.0, 9.35, 9.7), kir, 0.05)
    for k, at in enumerate((9.86, 9.93, 10.0)):                                        # Тим: x := 0;
        tr.fx(key_press(5 + k, 0.13), at, side=tim)
    tr.fx(tick(2), 10.2, side=0.0)
    poof = 10.3
    tr.fx(SC2.sfx_puff(0.5, 49), poof, side=pail)
    tr.fx(SS.fall(0.4, 1200, 260, 0.14), poof + 0.02, side=pail)
    tr.fx(SS.thud(0.16, 110, 8), poof + 0.4, side=pail)
    tr.lines(side={key: kir for key in ("plus_k1", "plus_k2", "plus_k3")} | {"plus_t1": tim, "plus_t2": tim})
    tr.music(SC3.edges(bed(poof), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, poof), 0.4), poof)
    tr.music(later(sec, 12.0, 8 * BAR_SEC), 12.0)
    return tr


# ------------------------------------------------------------------ 6. «ЕСЛИ ТИМ СПИТ» (I31)
LULLABY = ((9.35, 79, 1.0), (9.65, 76, 0.7), (9.95, 72, 1.0), (10.25, 76, 0.7), (10.55, 74, 1.0), (10.85, 71, 0.7),
           (11.15, 72, 1.2))                 # (секунда, нота, громкость): трёхдольная колыбельная шкатулкой


def sleep():
    """Лапка крадётся на цыпочках, глаз открылся — «блик», и мурчание. Потом колыбельная шкатулкой, храп — и
    победный аккорд: условие выполнено."""
    tr = SS.Track("sleep")
    sec = tr.sec
    cam = 367.25
    kir, tim, jug = side_of(368.75, cam), side_of(366.5, cam), side_of(367.75, cam)
    tr.fx(breeze(sec + 1, 265), 0)
    tr.fx(birds(sec, 21), 0)
    for at, line in ((0.4, 1), (1.3, 2), (2.2, 3), (3.35, 2), (3.9, 3), (4.35, 2), (4.7, 3), (10.75, 1), (11.15, 2)):
        tr.fx(tick(line), at + 0.04, side=0.0)
    for at in (1.55, 3.42, 4.36):                                                      # лапка к молоку
        tr.fx(tiptoe(0.07 if at < 4 else 0.06), at, side=jug)
    for at in (2.15, 3.85, 4.65):                                                      # Тим открыл глаз
        tr.fx(SS.blip(2500, 0.1), at, side=tim)
        tr.fx(SS.fwip(0.06, 1300, 520, 0.1), at + 0.08, side=kir)                      # лапку спрятал
    for at, length in ((2.55, 0.9), (3.95, 0.5), (4.75, 0.9)):
        tr.fx(SS.purr(length, 0.24, int(at * 10)), at, side=kir)
    # «Баю-бай»: шкатулка вместо музыки, Тим захрапел.
    for at, m, vol in LULLABY:
        tr.music(SS.summed(tone(m + 12, 1.3, "bell", 0.055 * vol), tone(m, 0.9, "bell", 0.03 * vol)), at, side=0.15)
    for at, vol in ((11.0, 0.2), (13.0, 0.16)):
        tr.fx(SS.snore(1.3, vol, int(at)), at, side=tim)
    # Молоко — над головой.
    tr.fx(SS.fwip(0.06, 700, 1500, 0.14), 11.45, side=jug)
    tr.fx(SS.summed(tone(93, 0.4, "bell", 0.05), PS.clack(0.08, 2100, 11)), 11.47, side=jug)
    for k, m in enumerate((72, 76, 79, 84)):
        tr.fx(tone(m, 0.6, "pluck", 0.09), 11.62 + 0.07 * k, side=kir)
    hops(tr, (12.1, 12.6), kir, 0.05)
    for at in (12.32, 12.82):                                                          # молоко плеснуло
        tr.fx(SC3.drip(620, 0.08), at, side=kir)
    tr.lines(side={key: kir for key in ("sleep_k1", "sleep_k2", "sleep_k3", "sleep_k4")} | {"sleep_t1": tim})
    tr.music(SC3.edges(bed(9.2), 0.001, 0.6), 0.0)
    tr.music(SC3.edges(bed(sec - 11.62 + 0.5, 8 * BAR_SEC), 0.02, 0.01), 11.62)
    return tr


SHORTS = {"ten": ten, "guest": guest, "robot": robot, "purr": purr, "plus": plus, "sleep": sleep}
SS.SHORTS = SHORTS               # build() из star_shorts_score собирает эти ролики


def build(code, seconds=None):
    """Звук ролика: стерео 48 кГц ровно на seconds, −15 LUFS, истинный пик ниже −1 dBTP. И отчёт по дорожкам."""
    return SS.build(code, seconds)


def main(codes):
    folder = ID.WORK / "sound"
    for code in (list(SHORTS) if codes == ["all"] else codes):
        out, facts = build(code)
        SC3.save(out, folder / f"{code}.wav")
        print(f"{code}: {facts['lufs']:.1f} LUFS, пик {facts['true_peak']:.1f} dBTP, дорожки {facts['rms']}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:] or ["all"])
