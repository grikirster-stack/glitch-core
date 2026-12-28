"""Звук шортсов «Робототехника с котиками»: голоса, музыка и шумы шести роликов — свой синтез на numpy.

    python3 tools/video/robotics_shorts_score.py cup       # .work/robotics-shorts/sound/cup.wav и громкость
    python3 tools/video/robotics_shorts_score.py all

Музыка — та же, что в выпусках серии (resort_music.py, настроение «snow»), и она участвует в шутке: в «Весь в
меня!» робот повторяет запись — и музыка повторяется с того же такта и встаёт на том же месте; в «Где у робота
руль?» её раскручивает вместе с пылесосом; в «Я железный котик!» она выключается вместе с магнитом, а в остальных
встаёт на главном ударе и возвращается с ответом Кира. Роботы звучат одинаково во всех роликах: моторчик колёс,
сервопривод лапки, «бип» лампочки. Сведение, громкость (−15 LUFS) и потолок пиков — общие с шортсами «Звёздного
зёрнышка» (star_shorts_score.py), приёмы и луг — из шортсов физики и информатики. Секунды событий берутся из
сценария (robotics_shorts_director.py). Монтаж (robotics_shorts_motion.py) зовёт build(code, секунды).
"""
import functools
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star2_score as SC2  # noqa: E402
import star3_director as D3  # noqa: E402
import star3_score as SC3  # noqa: E402
import star_shorts_score as SS  # noqa: E402
import physics_shorts_score as PS  # noqa: E402
import robotics_shorts_director as RD  # noqa: E402
from robotics_shorts_lines import LINES  # noqa: E402

# Сценарии прежних серий при импорте настраивают star3_director на себя — возвращаем робототехнику.
D3.CAST = "res://tools/video/robotics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = RD.VID, RD.RAW, RD.VOICE

SR = SS.SR
add, tone = SC2.add, SC2.tone
VOICE = RD.VOICE
bed, breeze, birds, tape_stop, whoosh = PS.bed, PS.breeze, PS.birds, PS.tape_stop, PS.whoosh
BAR_SEC = 4 * PS.BEAT_SEC        # такт музыки серии, с
CAM = 366.0 * 16                 # px мира в середине кадра (у пылесоса — 366,25 столбца)
REACH = 80.0                     # px от середины до края стерео (в кадре видно ±77 px)
VOICE_WIDTH = 0.6                # голоса — ближе к середине, чем шумы: так их слышно и в одном динамике
SPEAKER = ("highpass=f=500", "lowpass=f=3200", "acrusher=bits=10:mix=0.35:mode=log:aa=1")   # динамик робота

SS.VOICE = VOICE                 # реплики — голоса Тима и Кира из videos/robotics-shorts/voice
SS.recording.cache_clear()


# ------------------------------------------------------------------ СЦЕНАРИЙ
@functools.lru_cache(maxsize=None)
def script(code):
    """Планы ролика из сценария: [(секунда начала, план)] и все реплики [(секунда, ключ, кто)]."""
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    shots, said, start = [], [], 0.0
    for shot in RD.SHORTS[code][1]():
        shots.append((start, shot))
        said += [(start + t, key, who) for t, key, who in shot["say"]]
        start += shot["sec"]
    return shots, sorted(said), start


SS.script = script               # Track и build из star_shorts_score берут сценарий отсюда


def clock(sec):
    return SC3.clock(sec)


def side_of(x, cam=CAM):
    """px мира → сторона в стерео: cam — px в середине кадра."""
    return float(np.clip((x - cam) / REACH, -0.7, 0.7))


def follow(sig, sides):
    """Моно → стерео со стороной на каждый отсчёт: звук едет вместе с роботом."""
    angle = (np.clip(sides[:len(sig)], -1, 1) + 1) * np.pi / 4
    return np.stack([sig * np.cos(angle), sig * np.sin(angle)], axis=1) * np.sqrt(2)


def voices(tr, where):
    """Сторона каждой реплики — там, где стоит говорящий: where — {кто: x в px или функция секунды → x}."""
    sides = {}
    for at, key, who in tr.said:
        spot = where[who]
        sides[key] = VOICE_WIDTH * side_of(spot(at) if callable(spot) else spot, where.get("cam", CAM))
    return sides


# ------------------------------------------------------------------ МУЗЫКА
def later(sec, t, start):
    """Музыка серии с секунды t ролика и до конца (start — с какой секунды петли): вступает мягко."""
    return SC3.edges(bed(sec - t + 0.5, start), 0.3, 0.01)


def stop_and_return(tr, stop, again, tape=0.45):
    """Музыка с начала ролика; на ударе stop плёнка встаёт, с секунды again — снова (уже с другого такта)."""
    tr.music(SC3.edges(bed(stop), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, stop), tape), stop)
    tr.music(later(tr.sec, again, 8 * BAR_SEC), again)


# ------------------------------------------------------------------ КОТИКИ
def hops(tr, times, side=0.0, vol=0.05, land=0.24):
    """Котик подпрыгивает: свист вверх, на посадке — мягкий шлепок."""
    for k, at in enumerate(times):
        tr.fx(SS.fwip(vol * (1 - 0.15 * (k % 3)), 620, 1150, 0.1), at, side=side)
        tr.fx(PS.paw_step(60 + k, vol * 1.6), at + land, side=side)


def stroll(tr, x0, x1, t0, pace=1.0, cam=CAM, vol=0.05, seed=0):
    """Котик идёт из x0 в x1 (px) с секунды t0, pace 2 — бегом: шаги едут по стерео и стихают за кадром.
    Возвращает, когда пришёл."""
    sec = abs(x1 - x0) / (RD.STRIDE * 16 * pace)
    step = PS.STEP / pace
    for k in range(int(sec / step) + 1):
        x = x0 + (x1 - x0) * min(1.0, k * step / sec)
        near = float(np.clip(1 - (abs(x - cam) - 70) / 30, 0, 1))
        if near > 0:
            tr.fx(PS.paw_step(seed + k, vol * near * (0.8 + 0.2 * (k % 2))), t0 + 0.05 + k * step, side=side_of(x, cam))
    return t0 + sec


def tiptoe(vol=0.07):
    """Лапка крадётся: щипки на цыпочках."""
    out = np.zeros(int(0.8 * SR))
    for k, m in enumerate((57, 60, 63, 66)):
        add(out, tone(m, 0.16, "pluck", vol), k * 0.085)
    return out


def whistle_bit(notes, vol=0.06):
    """Кир насвистывает: чистые ноты (нота, секунды) с лёгким подъездом и дыханием."""
    out = np.zeros(int((sum(sec for _m, sec in notes) + 0.3) * SR))
    at = 0.0
    for m, sec in notes:
        t = clock(sec)
        freq = 440 * 2 ** ((m - 69) / 12) * (1 + 0.012 * np.sin(2 * np.pi * 6 * t)) * (1 - 0.03 * np.exp(-t * 30))
        sig = SC3.glide(freq) + SC3.band(SC3.noise(sec, 2200 + m), 1500, 4000) * 0.08
        add(out, SC3.edges(sig, 0.02, 0.05) * vol, at)
        at += sec
    return out


# ------------------------------------------------------------------ РОБОТЫ
def motor(speed, seed=0, vol=0.1, base=240.0, rise=380.0):
    """Моторчик робота: вой шестерёнок растёт со скоростью (speed — 0…1 на каждый отсчёт), под ним — шорох
    редуктора."""
    sec = len(speed) / SR + 0.01
    freq = base + rise * speed
    whine = SC3.glide(freq) + 0.4 * SC3.glide(2.01 * freq) + 0.15 * SC3.glide(3.03 * freq)
    teeth = 0.75 + 0.25 * np.sign(SC3.glide(freq / 6))
    grit = SC3.band(SC3.noise(sec, 1100 + seed)[:len(speed)], 1200, 4200) * 0.5
    level = np.clip(speed / 0.2, 0, 1) * (0.6 + 0.4 * speed)
    return SC3.under((whine * teeth * 0.4 + grit) * level, 4000) * vol


def ride(tr, x0, x1, t0, sec, cam=CAM, seed=0, vol=0.1):
    """Робот едет из x0 в x1 (px) за sec — с разгоном и торможением, как в сценарии: моторчик едет по стерео вместе с
    ним и тише, пока робот за кадром."""
    t = clock(sec + 0.1)
    k = np.clip(t / sec, 0, 1)
    x = x0 + (x1 - x0) * k * k * (3 - 2 * k)
    near = np.clip(1 - (np.abs(x - cam) - 75) / 40, 0.3, 1)
    sig = SC3.edges(motor(4 * k * (1 - k), seed, vol) * near, 0.01, 0.06)
    tr.fx(follow(sig, np.clip((x - cam) / REACH, -0.7, 0.7)), t0)


def servo(sec=0.16, up=True, vol=0.06, seed=0):
    """Сервопривод лапки робота: короткое «вз-з», тон ползёт вверх (или вниз)."""
    t = clock(sec)
    k = t / sec
    freq = 700 + 450 * (k if up else 1 - k)
    buzz = SC3.glide(freq) * (0.7 + 0.3 * np.sign(SC3.glide(freq / 4)))
    grit = SC3.band(SC3.noise(sec, 1150 + seed), 1500, 5000) * 0.3
    return SC3.under(SC3.edges(buzz * 0.6 + grit, 0.012, 0.03), 4500) * vol


def beep(m, sec=0.08, vol=0.07):
    """«Бип» робота: квадратный тон с мягкими краями."""
    return SC3.under(tone(m, sec, "square", vol, a=0.003, d=0.03, s=0.8, r=0.03), 3200)


def beeps(notes, gap=0.1, sec=0.08, vol=0.07):
    """«Бип» подряд: одной нотой — «запись», снизу вверх — «повтор» и «готово»."""
    out = np.zeros(int((len(notes) * gap + sec + 0.1) * SR))
    for k, m in enumerate(notes):
        add(out, beep(m, sec, vol), k * gap)
    return out


def tonk(f=520, vol=0.2, seed=0):
    """Стук по железному корпусу: гулкое «тонк» — обертоны колокольчика и короткий щелчок."""
    t = clock(0.5)
    ring = (np.sin(2 * np.pi * f * t) + 0.6 * np.sin(2 * np.pi * f * 2.32 * t) * np.exp(-t * 9)
            + 0.35 * np.sin(2 * np.pi * f * 4.1 * t) * np.exp(-t * 16)) * np.exp(-t * 7)
    hit = SC3.band(SC3.noise(0.5, 1400 + seed), 1500, 6000) * np.exp(-t * 150) * 0.7
    return (ring * 0.6 + hit) * vol


def speaker_hiss(sec, vol=0.012, seed=0):
    """Динамик робота включён: тихое шипение под записью."""
    return SC3.edges(SC3.band(SC3.noise(sec, 1750 + seed), 2500, 7000), 0.02, 0.05) * vol


def tick(line, vol=0.07):
    """Полоса листинга встала на строку: чем ниже строка, тем ниже щелчок."""
    return SC2.sfx_tick(vol, {1: 1500, 2: 1260, 3: 1000}.get(line, 1260))


def lofi(sig, steps=20):
    """Через динамик экрана: узкая полоса и «ступеньки» — меньше разрядов."""
    narrow = SC3.band(sig, 350, 3200)
    peak = np.abs(narrow).max() + 1e-9
    return np.round(narrow / peak * steps) / steps * peak


# ------------------------------------------------------------------ 1. «ВЕСЬ В МЕНЯ!» (R15)
REPLAY = 6.35                    # робот повторяет запись Кира с этим сдвигом (как в сценарии)


def scrape(sec, seed=0, vol=0.08):
    """Кружку толкнули по ящику: «тук» сдвига и шорох керамики по доске."""
    t = clock(sec)
    env = np.sin(np.pi * t / sec) ** 0.8
    grit = SC3.band(SC3.noise(sec, 1200 + seed), 700, 3600) * (0.6 + 0.4 * SC3.wander(sec, 40, 1201 + seed))
    squeal = SC3.glide(1700 + 300 * np.sin(np.pi * t / sec) + 60 * np.sin(2 * np.pi * 23 * t)) * 0.12
    out = (grit + squeal) * env
    add(out, SC2.sfx_tick(0.6, 900 + 40 * (seed % 3)), 0.0)
    return out * vol


def shatter(seed=0, vol=0.3):
    """Кружка разбилась — «дзынь!»: удар, звонкие осколки (у каждого свой высокий тон) и дребезг по траве."""
    rng = np.random.default_rng(1300 + seed)
    out = np.zeros(int(1.2 * SR))
    t = clock(0.5)
    add(out, SC3.band(SC3.noise(0.5, 1301 + seed), 1800, 9000) * np.exp(-t * 38), 0.0)
    add(out, SC3.glide(380 + 420 * np.exp(-t * 6)) * np.exp(-t * 30) * 0.5, 0.0)
    for _k in range(7):
        f = rng.uniform(2400, 6200)
        tt = clock(rng.uniform(0.15, 0.45))
        ring = (np.sin(2 * np.pi * f * tt) + 0.5 * np.sin(2 * np.pi * f * 1.47 * tt)) * np.exp(-tt * rng.uniform(14, 30))
        add(out, ring * rng.uniform(0.15, 0.35), rng.uniform(0.0, 0.03))
    for _k in range(9):
        tt = clock(0.08)
        tink = np.sin(2 * np.pi * rng.uniform(3000, 7000) * tt) * np.exp(-tt * 60) * rng.uniform(0.08, 0.2)
        add(out, tink, 0.06 + min(0.9, rng.exponential(0.14)))
    return SC3.edges(out, 0.001, 0.2) * vol


def cup():
    """Кир толкает кружку: шорох, шорох, шорох — «дзынь!». Робот повторяет запись — те же шорохи и тот же «дзынь»
    (буквально те же звуки), только с жужжанием сервопривода. И музыка повторяется: с начала — и встаёт там же."""
    tr = SS.Track("cup")
    sec = tr.sec
    tim, kir, bot, crate, land = side_of(5796), side_of(5838), side_of(5878), side_of(5820), side_of(5812)
    nudges = ((1.05, 0.45), (1.95, 0.45), (2.85, 0.6))
    tip, crash = 3.5, 3.82
    tr.fx(breeze(sec + 1, 271), 0)
    tr.fx(birds(sec, 23), 0)

    def push(shift, arm):
        """Три толчка и падение — у Кира и у робота одни и те же звуки; у робота ещё и сервопривод."""
        for k, (at, length) in enumerate(nudges):
            if arm is not None:
                tr.fx(servo(length, True, 0.05, k), at + shift, side=arm)
            tr.fx(scrape(length, k, 0.09), at + shift, side=crate)
        tr.fx(SS.fall(crash - tip, 1500, 520, 0.07), tip + shift, side=land)
        tr.fx(shatter(1, 0.32), crash + shift, side=land)
        tr.fx(SS.thud(0.18, 90, 3), crash + shift, side=land)

    # «Запись»: щелчок пульта, лампочка робота — красная, «бип».
    tr.fx(PS.click(0.14, 1500), 0.35, side=tim)
    tr.fx(beep(76, 0.12, 0.07), 0.38, side=bot)
    push(0.0, None)
    hops(tr, (crash,), tim)
    # Тим ставит новую кружку и отходит.
    stroll(tr, 5796, 5810, 4.7, seed=10)
    tr.fx(SS.knock(1, 0.1), 5.6, side=crate)
    stroll(tr, 5810, 5796, 5.85, seed=20)
    # «Повтор»: щелчок, «бип-бип» вверх, лампочка зелёная. Кир отходит, робот подъезжает на его место.
    tr.fx(PS.click(0.14, 1700), 6.25, side=tim)
    tr.fx(beeps((76, 83), 0.1, 0.08, 0.07), 6.28, side=bot)
    stroll(tr, 5838, 5900, 6.3, seed=30)
    ride(tr, 5878, 5838, 6.45, 0.85, seed=1)
    tr.fx(servo(0.15, False, 0.05, 7), 7.35, side=kir)
    push(REPLAY, kir)
    hops(tr, (REPLAY + crash,), tim)
    hops(tr, (REPLAY + crash + 0.1,), side_of(5900), 0.04)
    tr.fx(beeps((79, 84, 88), 0.07, 0.06, 0.06), 10.32, side=kir)          # «готово»: глаза — дужки радости
    # «Весь в меня!» — Кир возвращается и гладит робота по железной макушке.
    stroll(tr, 5900, 5858, 11.6, seed=40)
    tr.fx(tonk(640, 0.1, 1), 12.7, side=kir)
    hops(tr, (13.0,), side_of(5858), 0.04)
    tr.lines(side=voices(tr, {RD.TIM: 5796, RD.KIR: lambda at: 5838 if at < 11 else 5858}))
    # Музыка: встаёт на «дзынь»; на «повтор» играет с начала — и встаёт на втором «дзынь» там же; с «Весь в меня!» —
    # снова.
    tr.music(SC3.edges(bed(crash), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, crash), 0.45), crash)
    tr.music(SC3.edges(bed(crash), 0.02, 0.01), REPLAY)
    tr.music(tape_stop(bed(0.6, crash), 0.45), REPLAY + crash)
    tr.music(later(sec, 12.8, 8 * BAR_SEC), 12.8)
    return tr


# ------------------------------------------------------------------ 2. «ГДЕ У РОБОТА РУЛЬ?» (R10)
VAC_CAM = 366.25 * 16


def vacuum_legs():
    return RD.vacuum_legs(RD.VAC_NEAR + 0.2, -RD.RUN_UP, RD.TAP + 1)


def vacuum_path(sec):
    """Где пылесос (px) на каждый отсчёт — как в сценарии: туда-сюда, на бампере Кира — волчком, потом дальше."""
    t = np.arange(int((sec + 0.5) * SR)) / SR
    x = np.full(len(t), vacuum_legs()[0][3])
    for _kind, t0, t1, x0, x1, _face in vacuum_legs():
        inside = (t >= t0) & (t < t1)
        x[inside] = x0 + (x1 - x0) * (t[inside] - t0) / (t1 - t0)
    tap_x = float(np.interp(RD.TAP, t, x))
    x[t >= RD.TAP] = tap_x
    after = t >= RD.LET_GO
    x[after] = tap_x + RD.VAC_SPEED * (t[after] - RD.LET_GO)
    return x


def spin_rate(size):
    """Обороты пылесоса в секунду на каждый отсчёт: волчком, пока Кир держит бампер (RD.spin_turns)."""
    table = np.array(RD.spin_turns())
    times = RD.TAP + (np.arange(len(table) - 1) + 0.5) / RD.FPS
    return np.interp(np.arange(size) / SR, times, np.diff(table) * RD.FPS, left=0.0, right=0.0)


def vacuum_hum(sec, seed=0):
    """Робот-пылесос: ровный вентилятор, щётки и лёгкий вой мотора."""
    t = clock(sec)
    fan = SC3.band(SC3.noise(sec, 1500 + seed), 500, 2600) * (0.85 + 0.15 * SC3.wander(sec, 3, 1501 + seed))
    brush = SC3.band(SC3.noise(sec, 1502 + seed), 150, 600) * (0.6 + 0.4 * np.abs(np.sin(2 * np.pi * 9 * t)))
    whine = SC3.glide(540 * (1 + 0.004 * np.sin(2 * np.pi * 5 * t))) * 0.25 + np.sin(2 * np.pi * 1080 * t) * 0.1
    return fan * 0.6 + brush * 0.5 + whine


def swivel(sec=0.3, vol=0.07, seed=0):
    """Разворот на месте: колёса крутятся в разные стороны — резиновый «вжик»."""
    t = clock(sec)
    k = t / sec
    squeal = SC3.glide(900 + 500 * np.sin(np.pi * k) + 40 * np.sin(2 * np.pi * 31 * t)) * np.sin(np.pi * k) ** 2
    grit = SC3.band(SC3.noise(sec, 1900 + seed), 400, 1800) * np.sin(np.pi * k)
    return (squeal * 0.4 + grit * 0.6) * vol


def whirl(rate, seed=0, vol=0.09):
    """Пылесос волчком: вой колёс растёт с оборотами, на каждом обороте — «вжух»."""
    sec = len(rate) / SR + 0.01
    turns = np.cumsum(rate) / SR
    squeal = SC3.glide(700 + 260 * rate) * 0.35
    air = SC3.band(SC3.noise(sec, 1950 + seed)[:len(rate)], 500, 2500) * (0.4 + 0.6 * np.cos(np.pi * turns) ** 2)
    return (squeal + air * 0.7) * np.clip(rate / 2.5, 0, 1) * vol


def dizzy(sec, vol=0.035):
    """Звёздочки над головой: тоненькие «тинь» по кругу — то слева, то справа."""
    out = np.zeros((int((sec + 0.6) * SR), 2))
    for k in range(int(sec / 0.22)):
        at = k * 0.22
        SC3.put(out, SC3.pan(tone((96, 100, 103)[k % 3], 0.25, "bell", vol), 0.5 * np.sin(2 * np.pi * at / 0.66)), at)
    return out


def vacuum():
    """Пылесос гудит и ездит туда-сюда: бампер стукнул — «вжик» разворота, полоса листинга щёлкает по строкам. Кир
    жмёт бампер лапкой — пылесос волчком, и музыку раскручивает вместе с ним; отпустил — звёздочки и снова ровно."""
    tr = SS.Track("vacuum")
    sec = tr.sec
    cam = VAC_CAM
    path = vacuum_path(sec)
    t = np.arange(len(path)) / SR
    sides = np.clip((path - cam) / REACH, -0.7, 0.7)
    rate = spin_rate(len(path))
    whirling = np.clip(rate / 2.5, 0, 1)
    tim = side_of(5806, cam)
    tr.fx(breeze(sec + 1, 273), 0)
    tr.fx(birds(sec, 25), 0)
    hum = SC3.edges(vacuum_hum(len(path) / SR + 0.01, 1)[:len(path)], 0.01, 0.3)
    tr.fx(follow(hum * (1 + 0.5 * whirling) * 0.05, sides), 0)
    tr.fx(follow(whirl(rate, 1, 0.09), sides), 0)
    for k, (kind, t0, t1, x0, _x1, face) in enumerate(vacuum_legs()):
        if kind != "turn" or t0 >= RD.TAP:
            continue
        if face > 0:                                   # бампер — в камень: стук пластика о камень
            tr.fx(SS.summed(PS.clack(0.2, 640, k), SS.thud(0.16, 100, k)), t0, side=side_of(x0 + 10, cam))
        else:                                          # бампер — в Тима: мягко
            tr.fx(SS.thud(0.14, 140, k), t0, side=tim)
            hops(tr, (t0,), tim)
        tr.fx(swivel(t1 - t0, 0.07, k), t0 + 0.02, side=side_of(x0, cam))
        tr.fx(tick(2), t0, side=0.0)
        tr.fx(tick(3), t0 + 0.12, side=0.0)
        tr.fx(tick(1), t1, side=0.0)
    stone = next(t0 for kind, t0, _t1, _x0, _x1, face in vacuum_legs() if kind == "turn" and face > 0)
    hops(tr, (stone,), side_of(RD.VAC_FAR, cam), 0.04)
    # «Так вот где руль!» — лапкой на бампер; программа крутит пылесос, пока бампер нажат.
    tap_side = float(np.interp(RD.TAP, t, sides))
    tr.fx(PS.click(0.12, 1200), RD.TAP, side=tap_side)
    tr.fx(tick(2), RD.TAP, side=0.0)
    tr.fx(tick(3), RD.TAP + 0.12, side=0.0)
    tr.fx(dizzy(1.6), RD.SLOW, side=None)
    tr.fx(tick(1), RD.LET_GO, side=0.0)
    tr.lines(side=voices(tr, {RD.TIM: 5806, RD.KIR: lambda at: float(np.interp(at, t, path)), "cam": cam}))
    # Музыка: всё время, но пока пылесос волчком — быстрее и выше, как карусель.
    loop = bed(sec * 1.3 + 1.0)
    music_rate = 1 + 0.12 * whirling
    tr.music(SC3.edges(np.stack([SS.vary(loop[:, j], music_rate) for j in range(2)], axis=1), 0.001, 0.01), 0.0)
    return tr


# ------------------------------------------------------------------ 3. «КИР, МЫТЬСЯ!» (R22)
def foam(sec, seed=0, rate=9.0, vol=0.05):
    """Пена: мелкие пузырьки лопаются."""
    rng = np.random.default_rng(1600 + seed)
    out = np.zeros(int((sec + 0.2) * SR))
    at = rng.exponential(1 / rate)
    while at < sec:
        n = rng.uniform(0.02, 0.05)
        t = clock(n)
        pop = SC3.glide(rng.uniform(900, 2600) * (1 + 0.8 * t / n)) * np.sin(np.pi * t / n) ** 2
        add(out, pop * rng.uniform(0.3, 1.0), at)
        at += rng.exponential(1 / rate)
    return out[:int(sec * SR)] * vol


def scrub(sec, rate=3.0, vol=0.08, seed=0):
    """Губка по железу: мокрое «шварк» на каждый круг и писк, когда губка идёт по сухому."""
    t = clock(sec)
    phase = np.sin(2 * np.pi * rate * t)
    wet = SC3.band(SC3.noise(sec, 1700 + seed), 600, 3200) * (0.3 + 0.7 * np.abs(phase)) ** 2
    squeal = SC3.glide(1250 + 350 * phase) * np.clip(phase, 0, 1) ** 3 * 0.35
    return SC3.edges(wet + squeal, 0.05, 0.1) * vol


def bath():
    """Пена шипит пузырьками. Робот въезжает, прыжок — плюх! Губка скрипит по железу, «тук-тук» — и музыка встаёт: в
    тишине динамик робота мяукает записью. Маска — плюх. Кир возвращается — и музыка с ним."""
    tr = SS.Track("bath")
    sec = tr.sec
    tub, tim = side_of(5862), side_of(5886)
    knock = 4.45
    tr.fx(breeze(sec + 1, 275), 0)
    tr.fx(birds(sec, 27), 0)
    tr.fx(SC3.edges(foam(sec, 1, 7.0, 0.035), 0.3, 0.3), 0, side=tub)
    # «Уже бегу!» — и бежит прочь.
    tr.fx(SC2.sfx_puff(0.12, 51), 1.3, side=side_of(5822))
    stroll(tr, 5822, 5760, 1.3, pace=2.0, vol=0.06, seed=10)
    # Робот в маске: подъехал, прыгнул — плюх.
    ride(tr, 5758, 5832, 2.0, 0.6, seed=2)
    tr.fx(servo(0.12, True, 0.05, 3), 2.52, side=side_of(5832))
    tr.fx(SS.boing(0.35, 240, 0.07), 2.62, side=side_of(5842))
    tr.fx(whoosh(0.35, 0.1, 6, 600, 2400), 2.62, side=side_of(5850))
    tr.fx(SC2.sfx_splash(0.45, 47), 2.97, side=tub)
    tr.fx(tonk(380, 0.08, 1), 2.99, side=tub)
    # «Какой ты сегодня…» — губка по железу, пена. «Тук-тук.» — «…твёрдый».
    tr.fx(scrub(2.65, 3.0, 0.09, 1), 3.0, side=tub + 0.1)
    for k, at in enumerate((3.1, 3.7, 4.3, 4.9, 5.5)):
        tr.fx(foam(0.5, 10 + k, 30.0, 0.05), at, side=tub)
    for k, at in enumerate((knock, 4.7)):
        tr.fx(tonk(470, 0.24, k), at, side=tub + 0.1)
    # Динамик: щёлк — «Мяу. Мяу. Мяу.» (запись) — щёлк.
    tr.fx(PS.click(0.06, 1800), 5.66, side=tub)
    tr.fx(speaker_hiss(2.5), 5.66, side=tub)
    tr.fx(PS.click(0.05, 1500), 8.12, side=tub)
    # Маска сползла — плюх. Робот доволен: глаза — дужки, «бип-бип».
    hops(tr, (8.15,), tim)
    tr.fx(beeps((84, 88), 0.07, 0.06, 0.05), 8.18, side=tub)
    tr.fx(SS.fwip(0.07, 1300, 500, 0.14), 8.2, side=tub)
    tr.fx(SC2.sfx_splash(0.25, 53), 8.5, side=side_of(5868))
    # Кир вернулся. «Робота помыли. Теперь тебя!» — Тим с губкой к нему; «Не-е-ет!» — и бегом.
    stroll(tr, 5750, 5806, 8.0, seed=30)
    came = stroll(tr, 5886, 5836, 12.2, seed=50)
    stroll(tr, 5836, 5796, came, seed=60)
    tr.fx(SC2.sfx_puff(0.12, 52), 13.15, side=side_of(5806))
    stroll(tr, 5806, 5730, 13.15, pace=2.0, vol=0.06, seed=70)
    tr.lines(side=voices(tr, {RD.TIM: 5886, RD.BOT: 5862, RD.KIR: lambda at: 5822 if at < 8 else (5763 if at < 12 else 5806)}),
             filters={"bath_r1": SPEAKER})
    stop_and_return(tr, knock, 8.3, 0.4)
    return tr


# ------------------------------------------------------------------ 4. «ЭТО Я ИЗ ПРОШЛОГО!» (R19)
def beam(sec, forward=True, vol=0.035, seed=0):
    """Сигнал по дороге над экраном: команда — тонкий писк с морзянкой, картинка — тёплое журчание данных."""
    t = clock(sec)
    if forward:
        sig = SC3.glide(1900 - 300 * t / sec) * (0.55 + 0.45 * np.sign(np.sin(2 * np.pi * 14 * t)))
    else:
        freq = 900 + 120 * np.sin(2 * np.pi * 7 * t) + 60 * SC3.wander(sec, 30, 1800 + seed)
        sig = SC3.glide(freq) * 0.8 + SC3.band(SC3.noise(sec, 1801 + seed), 1500, 4000) * 0.2
    return SC3.edges(sig, 0.04, 0.08) * vol


def tumble_crash(seed=0):
    """Луноход кувыркается в кратер: удары, звяк и камешки."""
    out = np.zeros(int(1.0 * SR))
    for at, low in ((0.0, 80), (0.17, 95), (0.33, 70)):
        add(out, SS.thud(0.5, low, seed + int(at * 10)), at)
    add(out, PS.clack(0.3, 900, seed), 0.12)
    add(out, PS.crackle(0.45, 26, 0.3, seed), 0.08)
    return out


def moon():
    """Пульт щёлкает, команда пищит к Луне по дороге над экраном, картинка журчит обратно — и только тогда на экране
    жужжит луноход. Кувырок в кратер — из динамика экрана, и музыка встаёт; на «Это я из прошлого!» — снова."""
    tr = SS.Track("moon")
    sec = tr.sec
    trip = RD.TRIP
    kir, tim, screen = side_of(5828), side_of(5802), side_of(5884)
    earth, far = side_of(5884 - 32), side_of(5884 + 33)
    goes, stops = (1.35, 2.65, 3.6), (4.4, 5.29)
    tr.fx(breeze(sec + 1, 277), 0)
    tr.fx(birds(sec, 29), 0)

    def signal(at, forward, seed):
        a, b = (earth, far) if forward else (far, earth)
        tr.fx(SC3.pan(beam(trip, forward, 0.035, seed), a, b), at)
        tr.fx(SS.blip(3200 if forward else 2400, 0.04), at + trip, side=b)

    for k, at in enumerate(goes):                      # «вперёд»: команда туда, картинка обратно, на экране — едет
        tr.fx(PS.click(0.12, 1500), at, side=kir)
        tr.fx(beep(84, 0.07, 0.05), at + 0.02, side=kir)
        signal(at, True, k)
        signal(at + trip, False, 10 + k)
        tr.fx(lofi(SC3.edges(motor(np.full(int(0.4 * SR), 0.7), 5 + k, 0.12), 0.03, 0.12)), at + 2 * trip, side=screen)
    fell = goes[-1] + trip + 0.3                       # на Луне луноход уже в кратере — картинка ещё летит
    signal(fell, False, 20)
    crash = fell + trip
    for k, at in enumerate(stops):                     # «стой!» — поздно
        tr.fx(PS.click(0.14, 1300), at, side=kir)
        tr.fx(beeps((72, 72), 0.09, 0.06, 0.05), at + 0.02, side=kir)
        signal(at, True, 30 + k)
    tr.fx(lofi(tumble_crash(3)), crash, side=screen)
    hops(tr, (crash,), kir)
    # Тим показывает: туда — 1,28 с, обратно — 1,28 с, всего — 2,56 с.
    signal(7.0, True, 40)
    signal(7.0 + trip, False, 41)
    tr.fx(SC2.sfx_pop(0.1, 900), 7.0 + trip, side=tim)
    tr.fx(SC2.sfx_pop(0.1, 1000), 7.0 + 2 * trip, side=tim)
    tr.fx(SS.summed(SC2.sfx_pop(0.12, 1200), SC3.shimmer((84, 88, 91), 0.05, 0.04)), 7.04 + 2 * trip, side=tim)
    # «Это не я! Это я из прошлого!» — Кир показывает за спину, потом на себя.
    tr.fx(SS.fwip(0.05, 700, 1300, 0.1), 10.95, side=kir)
    tr.fx(SS.fwip(0.05, 700, 1300, 0.1), 12.14, side=kir)
    tr.lines(side=voices(tr, {RD.TIM: 5802, RD.KIR: 5828}))
    stop_and_return(tr, crash, 10.95)
    return tr


# ------------------------------------------------------------------ 5. «ХВАТИТ!» (R17)
def pour(sec, full=2.5, seed=0, vol=0.06):
    """Струя молока в миску: журчание, чей тон растёт, пока миска наполняется (воздуха над молоком всё меньше);
    полная — тон встал, а струя всё льётся."""
    t = clock(sec)
    centre = 420 * (1100 / 420) ** np.clip(t / full, 0, 1)
    raw = SC3.noise(sec + 0.1, 2000 + seed)
    out = np.zeros(len(t))
    steps = max(1, int(sec * 40))
    for j in range(steps):
        a, b = j * len(t) // steps, (j + 1) * len(t) // steps
        f = centre[min(a, len(t) - 1)]
        out[a:b] = SC3.band(raw[max(0, a - 2400):b], f * 0.85, f * 1.18)[-(b - a):]
    gurgle = 0.6 + 0.4 * SC3.wander(sec, 14, 2001 + seed)
    stream = SC3.band(SC3.noise(sec, 2002 + seed), 1500, 6000) * 0.25
    return SC3.edges(out * gurgle * 1.6 + stream, 0.05, 0.3) * vol


def flood(sec, seed=0, vol=0.05):
    """Молоко растекается по лугу: мягкое широкое шуршание и редкие «блоп»."""
    t = clock(sec)
    grow = np.clip(t / 1.2, 0, 1) * (0.7 + 0.3 * np.clip(t / 6, 0, 1))

    def sheet(s):
        return SC3.band(SC3.noise(sec + 0.01, s), 300, 1800)[:len(t)] * (0.7 + 0.3 * SC3.wander(sec, 3, s + 7))

    out = SC3.wide(sheet, 2100 + seed, sec) * grow[:, None]
    rng = np.random.default_rng(2110 + seed)
    for at in np.cumsum(rng.uniform(0.4, 1.1, 20)):
        if at < sec - 0.3:
            SC3.put(out, SC3.pan(SS.plop(0.15, int(at * 10)), rng.uniform(-0.6, 0.6)), at)
    return out * vol


def milk():
    """Струя журчит, миска наполняется — тон струи растёт. Датчик вынут — чпок, а молоко всё льётся: через край
    капает, по лугу растекается. «Хватит!» — музыка встала, а молоко — нет. Кир лакает — и музыка вернулась."""
    tr = SS.Track("milk")
    sec = tr.sec
    bowl, bot, kir, tim = side_of(5862), side_of(5892), side_of(5832), side_of(5798)
    tr.fx(breeze(sec + 1, 279), 0)
    tr.fx(birds(sec, 31), 0)
    tr.fx(motor(np.full(int((sec + 0.5) * SR), 0.12), 9, 0.03), 0, side=bot)     # робот включён и держит кувшин
    tr.fx(pour(sec + 0.5, 2.5, 1), 0, side=bowl + 0.05)
    # Кир за спиной: на цыпочках — чпок, датчик в лапке.
    tr.fx(tiptoe(0.06), 1.9, side=kir)
    tr.fx(SS.summed(SS.plop(0.14, 3), SS.fwip(0.06, 700, 1500, 0.12)), 2.2, side=side_of(5850))
    # Через край — капли, потом молоко по лугу.
    for k, at in enumerate((2.6, 2.72, 2.81, 2.95, 3.1)):
        tr.fx(SC3.drip(900 + 120 * (k % 3), 0.06), at, side=bowl + 0.1 * (k % 2 - 0.5))
    tr.fx(flood(sec - 2.8 + 0.5, 2), 2.8)
    hops(tr, (4.0,), tim)
    hops(tr, (6.7,), kir, 0.04)
    # «У меня такого тоже нет!» — лакает с луга, сердечки.
    for k, at in enumerate((9.9, 10.3, 10.7)):
        tr.fx(SS.lick(k, 0.13), at, side=kir)
    tr.fx(SC3.shimmer((79, 84, 88, 91), 0.07, 0.05), 11.3, side=kir)
    tr.lines(side=voices(tr, {RD.TIM: 5798, RD.KIR: 5832}))
    stop_and_return(tr, 4.0, 11.1)
    return tr


# ------------------------------------------------------------------ 6. «Я ЖЕЛЕЗНЫЙ КОТИК!» (R06)
def creak(seed=0, vol=0.04):
    """Крюк качается: короткий ржавый скрип."""
    sec = 0.22
    t = clock(sec)
    freq = 330 + 110 * np.sin(np.pi * t / sec) + 25 * np.sin(2 * np.pi * (37 + seed) * t)
    sig = SC3.glide(freq) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 37 * t)))
    return SC3.under(sig * np.sin(np.pi * t / sec) ** 2, 2500) * vol


def winch(sec, seed=0, vol=0.08):
    """Лебёдка тянет: моторчик пониже и щелчки храповика."""
    t = clock(sec)
    out = np.zeros(int((sec + 0.2) * SR))
    add(out, SC3.edges(motor(np.sin(np.pi * t / sec) ** 0.5, seed, 1.0, 160.0, 240.0), 0.03, 0.06), 0.0)
    for j in range(1, 13):
        add(out, SC2.sfx_tick(0.25, 1100 + 80 * (j % 3)), sec * j / 13)
    return out * vol


def rolling(sec, seed=0, vol=0.07):
    """Тележка крана катится по балке: моторчик, гул колёс и стук на стыках."""
    t = clock(sec)
    speed = np.clip(t / 0.2, 0, 1) * np.clip((sec - t) / 0.2, 0, 1)
    out = np.zeros(int((sec + 0.2) * SR))
    add(out, motor(speed * 0.7, seed, 1.0, 200.0, 300.0), 0.0)
    add(out, SC3.band(SC3.noise(sec, 2300 + seed), 120, 700) * speed * 0.5, 0.0)
    for j, at in enumerate(np.arange(0.18, sec - 0.1, 0.36)):
        add(out, PS.clack(0.12, 700 + 60 * (j % 2), seed + j), at)
    return out * vol


def magnet():
    """Кир насвистывает. Пульт — магнит загудел, тележка катится по балке: над рыбкой — «нет», над камнем — «нет».
    Банки — «дзынь» к магниту, Кир — за ними, лебёдка тянет вверх, Кир болтается со скрипом. Магнит выключили — гул
    обрывается, музыка тоже: бух! звяк-звяк! «О! Нашлись!» — и музыка снова."""
    tr = SS.Track("magnet")
    sec = tr.sec
    tim, kir = side_of(5800), side_of(5880)
    on, off = 3.8, 9.0
    run_t0, run_t1 = 3.9, 5.9
    post, start_tx, end_tx = 5786, 29, 5880 - 5786
    tr.fx(breeze(sec + 1, 281), 0)
    tr.fx(birds(sec, 33), 0)
    # «Не-а.» — и посвистывает между слогами.
    tr.fx(whistle_bit(((86, 0.15), (83, 0.24))), 2.6, side=kir)
    # Пульт — магнит загудел и едет вместе с тележкой.
    t = np.arange(int((sec + 0.5) * SR)) / SR
    level = np.clip((t - on) / 0.12, 0, 1) * np.clip((off + 0.04 - t) / 0.04, 0, 1) * 0.045
    over = post + start_tx + (end_tx - start_tx) * np.clip((t - run_t0) / (run_t1 - run_t0), 0, 1)
    sides = np.clip((over - CAM) / REACH, -0.7, 0.7)
    tr.fx(PS.click(0.14, 1500), on, side=tim)
    tr.fx(SS.fwip(0.05, 300, 900, 0.15), on, side=float(sides[int(on * SR)]))
    tr.fx(follow(PS.hum(level, 3), sides), 0)
    tr.fx(follow(np.concatenate([np.zeros(int(run_t0 * SR)), rolling(run_t1 - run_t0, 1)]), sides), 0)
    # Табло: рыбка — нет, камень — нет… Кир — да!
    for x in (5822, 5848):
        at = run_t0 + (x - post - start_tx) / (end_tx - start_tx) * (run_t1 - run_t0) + 0.1
        tr.fx(SS.summed(SC2.sfx_tick(0.06, 1300), beep(55, 0.16, 0.04)), at, side=tim)
    tr.fx(SS.summed(SC2.sfx_pop(0.12, 1200), SC3.shimmer((84, 88, 91), 0.05, 0.04)), 6.1, side=tim)
    # Банки — к магниту, Кир — за ними; лебёдка — вверх.
    tr.fx(SS.fwip(0.06, 600, 1600, 0.15), 5.9, side=kir + 0.05)
    tr.fx(SS.fwip(0.05, 650, 1700, 0.15), 5.92, side=kir - 0.05)
    tr.fx(PS.clack(0.3, 1450, 1), 6.05, side=kir + 0.05)
    tr.fx(PS.clack(0.25, 1750, 2), 6.07, side=kir - 0.05)
    tr.fx(SS.fwip(0.08, 500, 1400, 0.15), 6.2, side=kir)
    tr.fx(winch(1.0, 4), 6.35, side=side_of(5850))
    for at in (6.6, 7.8):
        tr.fx(SC3.drip(2400, 0.04), at + 0.3, side=kir)
    for j in range(5):                                  # болтается: скрип на каждый мах
        tr.fx(creak(j, 0.035), 7.0 + 0.4 * j, side=kir)
    # Выключил — гул оборвался, бух! звяк-звяк!
    tr.fx(PS.click(0.14, 1300), off, side=tim)
    tr.fx(SS.summed(PS.clack(0.12, 900, 5), SS.fwip(0.06, 900, 200, 0.25)), off, side=kir)
    tr.fx(SS.fall(0.25, 1300, 500, 0.07), off + 0.02, side=kir)
    tr.fx(SS.summed(SS.thud(0.4, 60, 5), SC2.sfx_puff(0.15, 55)), 9.27, side=kir)
    tr.fx(PS.clack(0.28, 1300, 3), 9.33, side=side_of(5892))
    tr.fx(PS.clack(0.25, 1650, 4), 9.35, side=side_of(5867))
    tr.fx(PS.clack(0.08, 1300, 6), 9.48, side=side_of(5892))
    tr.lines(side=voices(tr, {RD.TIM: 5800, RD.KIR: 5880}))
    stop_and_return(tr, off, 9.4, 0.35)
    return tr


SHORTS = {"cup": cup, "vacuum": vacuum, "bath": bath, "moon": moon, "milk": milk, "magnet": magnet}
SS.SHORTS = SHORTS               # build() из star_shorts_score собирает эти ролики


def build(code, seconds=None):
    """Звук ролика: стерео 48 кГц ровно на seconds, −15 LUFS, истинный пик ниже −1 dBTP. И отчёт по дорожкам."""
    return SS.build(code, seconds)


def main(codes):
    folder = RD.WORK / "sound"
    for code in (list(SHORTS) if codes == ["all"] else codes):
        out, facts = build(code)
        SC3.save(out, folder / f"{code}.wav")
        print(f"{code}: {facts['lufs']:.1f} LUFS, пик {facts['true_peak']:.1f} dBTP, дорожки {facts['rms']}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:] or ["all"])
