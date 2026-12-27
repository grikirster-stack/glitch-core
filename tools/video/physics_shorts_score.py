"""Звук шортсов «Физика с котиками Мурры»: голоса, музыка и шумы шести роликов — свой синтез на numpy.

    python3 tools/video/physics_shorts_score.py lava     # .work/physics-shorts/sound/lava.wav и громкость
    python3 tools/video/physics_shorts_score.py all

Музыка — та же, что в выпусках серии (resort_music.py, настроение «snow», 132 уд/мин), только тише, и она
участвует в шутке: на «бом!» плёнка встаёт, в «Одну — себе» музыка гаснет вместе с ёлкой, в «Дискотеке»
играет ровно настолько, насколько горит лампочка. Сведение, громкость (−15 LUFS) и потолок пиков — общие
с шортсами «Звёздного зёрнышка» (star_shorts_score.py); здесь — сценарии, музыка и шумы. Секунды событий
берутся из сценария (physics_shorts_director.py). Монтаж (physics_shorts_motion.py) зовёт build(code, секунды).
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
import star_shorts_score as SS  # noqa: E402  (тянет за собой star_shorts_director)
import physics_shorts_director as PD  # noqa: E402
from physics_shorts_lines import LINES  # noqa: E402

# star_shorts_director при импорте настраивает star3_director на свою серию — возвращаем физику.
D3.CAST = "res://tools/video/physics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = PD.VID, PD.RAW, PD.VOICE

SR = SS.SR
add, tone = SC2.add, SC2.tone
VOICE = PD.VOICE
MUSIC_RMS = -27.0                # дБ: музыка серии под голосами, как главы в шортсах «Звёздного зёрнышка»
STEP = 1 / 3.8                   # шаг котика на gait 1.9, с

SS.VOICE = VOICE                 # реплики — голоса Тима и Кира из videos/physics-shorts/voice
SS.recording.cache_clear()


# ------------------------------------------------------------------ СЦЕНАРИЙ
@functools.lru_cache(maxsize=None)
def script(code):
    """Планы ролика из сценария: [(секунда начала, план)] и все реплики [(секунда, ключ, кто)]."""
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    shots, said, start = [], [], 0.0
    for shot in PD.SHORTS[code][1]():
        shots.append((start, shot))
        said += [(start + t, key, who) for t, key, who in shot["say"]]
        start += shot["sec"]
    return shots, sorted(said), start


SS.script = script               # Track и build из star_shorts_score берут сценарий отсюда


def clock(sec):
    return SC3.clock(sec)


def side_of(x):
    """Столбец площадки → сторона в стерео (камера смотрит на столбец 366)."""
    return float(np.clip((x - 366.0) / 5.0, -0.6, 0.6))


def curve(values, sec, fps=PD.FPS):
    """Значения на каждый кадр → на каждый отсчёт звука (sec секунд)."""
    return np.interp(clock(sec), np.arange(len(values)) / fps, values)


def gate(size, keys, smooth=0.006):
    """Ступеньки громкости [(секунда, значение)] → огибающая на size отсчётов, края сглажены (без щелчков)."""
    t = np.arange(size) / SR
    out = np.zeros(size)
    for at, value in keys:
        out[t >= at] = value
    width = max(1, int(smooth * SR))
    return np.convolve(np.pad(out, (width, width), mode="edge"), np.ones(2 * width + 1) / (2 * width + 1), "valid")


# ------------------------------------------------------------------ МУЗЫКА СЕРИИ
@functools.lru_cache(maxsize=None)
def series_music():
    """Музыка выпусков серии (resort_music, «snow»: те же такты и тот же зерно-шум) — две петли по 8 тактов,
    стерео 48 кГц, громкость MUSIC_RMS."""
    rng = np.random.default_rng(7)
    loop = np.concatenate([RM.bar(i, rng) for i in range(8)])
    track = np.tile(loop, 2)
    sos = butter(4, 5000, "low", fs=RM.SR, output="sos")
    d = int(0.012 * RM.SR)
    st = np.stack([sosfilt(sos, track), sosfilt(sos, np.concatenate([np.zeros(d), track[:-d]]))], axis=1)
    st = resample_poly(st, 160, 147, axis=0)
    return st / np.sqrt((st ** 2).mean()) * 10 ** (MUSIC_RMS / 20)


BEAT_SEC = (int(4 * 60.0 / RM.BPM * RM.SR) // 4) / RM.SR      # четверть в такте resort_music, с


def bed(sec, start=0.0):
    """Музыка серии длиной sec с секунды start петли."""
    loop = series_music()
    a = int(round(start * SR))
    return loop[a:a + int(round(sec * SR))]


def tape_stop(sig, sec=0.5):
    """Плёнка встаёт: кусок музыки (стерео) замедляется до нуля за sec секунд — и тон съезжает вниз."""
    t = clock(sec)
    rate = (1 - t / sec) ** 1.6
    out = np.stack([SS.vary(sig[:, k], rate) for k in range(2)], axis=1)
    return out * np.sqrt(1 - t / sec)[:, None]


# ------------------------------------------------------------------ ШУМЫ
def paw_step(seed=0, vol=0.1, hard=False):
    """Шаг лапкой: мягко по траве, звонче по камню."""
    t = clock(0.09)
    if hard:
        sig = SC3.band(SC3.noise(0.09, 600 + seed), 1400, 5200) * np.exp(-t * 90) + np.sin(2 * np.pi * 420 * t) * np.exp(-t * 80) * 0.4
    else:
        sig = SC3.band(SC3.noise(0.09, 600 + seed), 250, 1800) * np.exp(-t * 60) * 1.4
    return sig * vol


def walk(tr, t0, sec, side=0.0, vol=0.1, hard=False, seed=0):
    """Шаги котика: sec секунд с t0 (шаг на gait 1.9)."""
    for k in range(int(sec / STEP) + 1):
        tr.fx(paw_step(seed + k, vol * (0.8 + 0.2 * (k % 2)), hard), t0 + 0.05 + k * STEP, side=side)


def breeze(sec, seed=241, vol=0.4):
    """Луг у домика днём: тёплый ветерок."""
    return SC3.wide(lambda s: SC3.breeze(sec, s), seed, sec) * vol


def birds(sec, seed=0, vol=0.03):
    """Далёкие птички: короткие посвисты по два-три."""
    rng = np.random.default_rng(700 + seed)
    out = np.zeros((int((sec + 0.6) * SR), 2))
    at = rng.uniform(0.6, 1.8)
    while at < sec - 0.5:
        side = rng.uniform(-0.8, 0.8)
        base = rng.uniform(3000, 4200)
        for k in range(int(rng.integers(2, 4))):
            n = rng.uniform(0.05, 0.09)
            t = clock(n)
            chirp = SC3.glide(base * (1 + 0.35 * t / n) * (1 + 0.04 * k)) * np.sin(np.pi * t / n) ** 2
            SC3.put(out, SC3.pan(chirp * vol, side), at + k * 0.11)
        at += rng.uniform(1.6, 3.4)
    return out


def blow(sec=0.4, vol=0.3, seed=0):
    """Кир дует: мягкое «ффф»."""
    t = clock(sec)
    env = np.sin(np.pi * np.clip(t / sec, 0, 1)) ** 0.7
    return SC3.edges(SC3.band(SC3.noise(sec, 710 + seed), 700, 3800) * env, 0.02, 0.06) * vol


def bubbles(sec, seed=0, vol=0.25, rate=3.0):
    """Лава булькает: густые пузыри и тихое шипение."""
    rng = np.random.default_rng(800 + seed)
    out = np.zeros(int((sec + 0.5) * SR))
    at = rng.exponential(1 / rate)
    while at < sec:
        n = rng.uniform(0.12, 0.25)
        t = clock(n)
        pop = SC3.glide(rng.uniform(70, 140) * (1 + 1.5 * (t / n) ** 1.5)) * np.sin(np.pi * t / n) ** 2
        add(out, pop * rng.uniform(0.5, 1.0), at)
        at += rng.exponential(1 / rate)
    sizzle = SC3.band(SC3.noise(sec + 0.5, 810 + seed), 2500, 7000) * 0.08 * (0.5 + 0.5 * SC3.wander(sec + 0.5, 2.0, 811 + seed))
    return SC3.edges(out + sizzle, 0.01, 0.3) * vol


def hiss(sec=1.7, vol=0.5, seed=0, decay=2.0):
    """Пар: «пш-ш-ш» с быстрым началом и долгим хвостом."""
    t = clock(sec)
    sig = SC3.band(SC3.noise(sec, 820 + seed), 1800, 9000) * np.exp(-t * decay) * np.clip(t / 0.02, 0, 1)
    return SC3.edges(sig, 0.004, 0.25) * vol


def crack(vol=0.3, seed=0):
    """Камень схватился: сухой треск."""
    t = clock(0.12)
    return (SC3.band(SC3.noise(0.12, 830 + seed), 900, 4000) * np.exp(-t * 55) + np.sin(2 * np.pi * 190 * t) * np.exp(-t * 40) * 0.5) * vol


def whoosh(sec=0.3, vol=0.2, seed=0, low=500, high=2600):
    """Взмах: шум, чья полоса едет вверх, с мягким входом и выходом."""
    t = clock(sec)
    return SC3.sweep(sec, low, high, 840 + seed, 1.0)[:len(t)] * np.sin(np.pi * t / sec) ** 2 * vol


def sizzle(sec=0.25, vol=0.12, seed=0):
    """Горячая рыбка в лапках: короткое «тсс»."""
    t = clock(sec)
    return SC3.band(SC3.noise(sec, 850 + seed), 3000, 9000) * np.exp(-t * 14) * vol


def rub(sec, rate=2.5, vol=0.2, seed=0):
    """Шёрстка трётся о янтарь: «шух-шух» в такт."""
    t = clock(sec)
    return SC3.edges(SC3.band(SC3.noise(sec, 855 + seed), 900, 5000) * (0.25 + 0.75 * np.abs(np.sin(2 * np.pi * rate * t))) ** 2,
                     0.05, 0.1) * vol


def crackle(sec, rate=18, vol=0.2, seed=0):
    """Заряженная шёрстка трещит: мелкие сухие щелчки."""
    rng = np.random.default_rng(860 + seed)
    out = np.zeros(int((sec + 0.1) * SR))
    at = rng.exponential(1 / rate)
    n = int(0.012 * SR)
    t = np.arange(n) / SR
    while at < sec:
        click = SC3.band(rng.uniform(-1, 1, n), 2500, 9000) * np.exp(-t * 600)
        add(out, click * rng.uniform(0.3, 1.0), at)
        at += rng.exponential(1 / rate)
    return out * vol


def zap(vol=0.6):
    """Щёлк! Искра с лапки на нос: треск, жужжание и короткий писк."""
    t = clock(0.3)
    snap = SC3.band(SC3.noise(0.3, 870), 1500, 9000) * np.exp(-t * 70)
    buzz = np.sign(np.sin(2 * np.pi * 110 * t)) * SC3.band(SC3.noise(0.3, 871), 300, 4000) * np.exp(-t * 18) * 0.5
    body = SC3.glide(900 * np.exp(-t * 30) + 200) * np.exp(-t * 40) * 0.6
    return (snap + buzz + body) * vol


def twist(vol=0.08, seed=0):
    """Лампочку крутят в патроне: стеклянный скрип."""
    t = clock(0.14)
    squeal = SC3.glide(2600 + 700 * np.sin(np.pi * t / 0.14) + 90 * np.sin(2 * np.pi * 45 * t)) * np.sin(np.pi * t / 0.14) ** 2
    grit = SC3.band(SC3.noise(0.14, 875 + seed), 2500, 7000) * np.sin(np.pi * t / 0.14) * 0.6
    return (squeal * 0.6 + grit) * vol


def click(vol=0.25, f=1900):
    """Щелчок контакта."""
    t = clock(0.06)
    return SS.summed(SC2.sfx_tick(vol, f), SC3.under(SC3.noise(0.06, 877), 1500) * np.exp(-t * 90) * vol * 0.8)


def bzzt(sec=0.14, vol=0.15, seed=0):
    """Ток дёрнулся: короткое электрическое «бз-з»."""
    t = clock(sec)
    return np.sign(np.sin(2 * np.pi * 100 * t)) * SC3.band(SC3.noise(sec, 880 + seed), 200, 3000) * np.exp(-t * 12) * vol


def question(vol=0.08):
    """«?» над Киром: две ноты вверх."""
    out = np.zeros(int(0.6 * SR))
    add(out, tone(79, 0.14, "pluck", vol), 0.0)
    add(out, tone(86, 0.3, "pluck", vol), 0.13)
    return out


def rasp(sec, rate, vol=0.3, seed=0):
    """Пила по металлу: «вжик» на каждый ход (громче, когда пила быстрее)."""
    t = clock(sec)
    speed = np.abs(np.cos(2 * np.pi * rate * t))
    grit = SC3.band(SC3.noise(sec, 890 + seed), 2000, 7000) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 180 * t)))
    whine = SC3.glide(3200 + 600 * speed) * 0.15
    return SC3.edges((grit + whine) * speed ** 1.5, 0.02, 0.05) * vol


def shing(vol=0.12):
    """Пилу подняли: металлический звон вверх."""
    t = clock(0.3)
    return (SC3.glide(2400 + 2200 * np.clip(t / 0.12, 0, 1)) * np.exp(-t * 11) * 0.5
            + SC3.band(SC3.noise(0.3, 895), 3000, 9000) * np.exp(-t * 25) * 0.4) * vol


def clack(vol=0.5, f=1400, seed=0):
    """Магниты стукнулись: звонкий металлический щелчок."""
    t = clock(0.2)
    ring = (np.sin(2 * np.pi * f * t) + 0.6 * np.sin(2 * np.pi * f * 2.4 * t)) * np.exp(-t * 45)
    hit = SC3.band(SC3.noise(0.2, 900 + seed), 1500, 8000) * np.exp(-t * 120)
    return (ring * 0.5 + hit) * vol


def hum(level, seed=0):
    """Катушка и лампочка гудят: 100 Гц с обертонами; level — громкость на каждый отсчёт."""
    t = np.arange(len(level)) / SR
    tone_ = np.sin(2 * np.pi * 100 * t) + 0.5 * np.sin(2 * np.pi * 200 * t) + 0.2 * np.sign(np.sin(2 * np.pi * 100 * t))
    buzz = SC3.band(SC3.noise(len(t) / SR + 0.01, 905 + seed), 1500, 5000)[:len(t)] * 0.3
    return (tone_ * 0.5 + buzz) * level


def slide(level, seed=0):
    """Магнит ходит в катушке: шорох трения; level — громкость на каждый отсчёт."""
    sec = len(level) / SR + 0.01
    return SC3.band(SC3.noise(sec, 910 + seed), 600, 2600)[:len(level)] * level


# ------------------------------------------------------------------ 1. «ОСТЫВАЙ!» (T15)
def lava():
    """Лава булькает, Кир дует. Ведро — взмах — «пш-ш-ш»: камень трещит, пар. Шаги по камню, горячая рыбка."""
    tr = SS.Track("lava")
    sec = tr.sec
    tr.fx(breeze(sec + 1), 0)
    tr.fx(birds(sec, 3), 0)
    tr.fx(bubbles(4.3, 1, 0.3), 0, side=0.0)
    tr.fx(bubbles(1.2, 2, 0.12, 1.5), 4.3)
    for k, (at, length) in enumerate([(0.0, 0.25), (0.70, 0.22), (1.6, 0.45), (2.15, 0.45), (2.7, 0.45), (12.7, 0.35),
                                      (13.15, 0.35)]):
        tr.fx(blow(length + 0.1, 0.22 if at < 12 else 0.16, k), at, side=side_of(364.55 if at < 12 else 368.0))
    walk(tr, 1.45, 1.37, side_of(361.0), 0.08, seed=10)
    tr.fx(SS.fwip(0.07, 1300, 600, 0.12), 3.4, side=side_of(364.5))                   # «Пригнись!» — Кир присел
    tr.fx(whoosh(0.3, 0.12, 1, 500, 2200), 3.55, side=side_of(362.6))                 # ведро назад
    tr.fx(whoosh(0.32, 0.22, 2, 700, 3200), 3.68, side=side_of(363.5))                # и вперёд
    tr.fx(SC2.sfx_water(0.6, 0.1, 51)[:int(0.6 * SR)] * np.sin(np.pi * clock(0.6) / 0.6), 3.85, side=side_of(364.5))
    # Пш-ш-ш!
    tr.fx(SC2.sfx_splash(0.55, 44), 4.28, side=side_of(366.0))
    tr.fx(hiss(2.2, 0.55, 1, 1.4), 4.3, side=side_of(366.0))
    for k, at in enumerate((4.3, 4.36, 4.42)):
        tr.fx(crack(0.28, k), at + 0.02, side=side_of(366 + (0, 1, -1)[k]))
    tr.fx(SS.shake_off(0.3, 0.12), 4.45, side=side_of(364.5))                          # Кира забрызгало
    for k, at in enumerate((4.9, 5.8, 7.0)):
        tr.fx(hiss(1.2, 0.12, 5 + k, 2.5), at, side=side_of(365.5 + k * 0.5))
    tr.fx(SS.knock(1, 0.22), 6.3, side=side_of(362.6))                                 # ведро на землю
    walk(tr, 7.4, 1.31, side_of(366.3), 0.1, hard=True, seed=20)                      # по тёплому камню
    tr.fx(SS.fwip(0.06, 700, 1400, 0.12), 9.3, side=side_of(368.0))                   # рыбку — в лапки
    for j in range(4):                                                                 # «Ай! Горячая!»
        at = 11.35 + 0.315 * j
        tr.fx(SS.slap(0.12), at, side=side_of(368.0))
        tr.fx(sizzle(0.22, 0.08, j), at + 0.01, side=side_of(368.0))
        tr.fx(SS.fwip(0.05, 900, 1700, 0.1), at + 0.04, side=side_of(368.0))
    tr.fx(SS.slap(0.1), 12.63, side=side_of(368.0))
    tr.lines(side={"lava_k1": -0.15, "lava_k2": -0.1, "lava_t1": -0.2, "lava_t2": -0.2, "lava_k3": 0.2})
    tr.music(bed(sec + 0.5), 0.0)
    return tr


# ------------------------------------------------------------------ 2. «НЕ ДОЛЕТИТ» (T14)
def swing():
    """Клубок свистит на каждом проходе. Кир толкает — «бом!»: пружинка, звёздочки, музыка встаёт как плёнка."""
    tr = SS.Track("swing")
    sec = tr.sec
    angles, events = PD.swing_angles(**PD.SWING)
    tp, tb, tc = events["push"][0], events["bonk"], events["catch"][0]
    tr.fx(breeze(sec + 1, 243), 0)
    tr.fx(birds(sec, 5), 0)
    tr.fx(SS.fwip(0.06, 1500, 800, 0.1), PD.SWING["release"], side=0.45)              # отпустил
    for k in range(1, len(angles)):                                                    # проходы через низ
        a, b = angles[k - 1], angles[k]
        if a * b < 0 or (b == 0 and a != 0):
            speed = abs(b - a) * PD.FPS                                                # °/с
            vol = 0.05 + 0.2 * min(1.0, speed / 220)
            way = (0.4, -0.4) if b < a else (-0.4, 0.4)                               # клубок летит справа налево или обратно
            tr.fx(SC3.pan(whoosh(0.34, vol, k % 7, 400, 2400), *way), k / PD.FPS - 0.17)
    tr.fx(SS.slap(0.16), tp, side=-0.4)                                                # толкнул
    tr.fx(SS.boing(0.7, 165, 0.32), tb, side=0.45)                                     # бом!
    tr.fx(SS.thud(0.3, 90, 3), tb, side=0.45)
    tr.fx(SC3.shimmer((88, 93, 96, 100), 0.06, 0.05), tb + 0.08, side=0.45)
    tr.fx(SS.giggle(1, 0.05), 8.5, side=-0.35)
    tr.fx(SS.giggle(2, 0.045), 8.7, side=-0.35)
    tr.fx(SS.slap(0.1), tc, side=0.4)                                                  # поймал
    walk(tr, 7.1, 0.27, -0.45, 0.07, seed=30)
    walk(tr, 8.05, 0.3, -0.5, 0.06, seed=33)
    tr.lines(side={"swing_t1": 0.3, "swing_t2": 0.3, "swing_t3": 0.3, "swing_k1": -0.3})
    # Музыка: до «бом!», плёнка встаёт, и снова — когда Тим вздохнул.
    stop = tb + 0.01
    tr.music(SC3.edges(bed(stop), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, stop), 0.5), stop)
    again = round(tb + 1.25, 2)
    tr.music(SC3.edges(bed(sec - again + 0.5, stop), 0.35, 0.01), again)
    return tr


# ------------------------------------------------------------------ 3. «ПОДЕЛИЛСЯ» (E01)
def fluff():
    """Шёрстка трётся и трещит. Лапка тянется к носу — щёлк! Музыку выбило, вернулась на «Поделился!»."""
    tr = SS.Track("fluff")
    sec = tr.sec
    tr.fx(breeze(sec + 1, 247), 0)
    tr.fx(birds(sec, 7), 0)
    tr.fx(rub(3.4, 2.5, 0.16, 1), 0.0, side=-0.35)
    tr.fx(crackle(4.2, 16, 0.12, 1), 0.0, side=-0.35)
    tr.fx(crackle(4.0, 5, 0.06, 2), 4.2, side=-0.3)                                    # шёрстка ещё потрескивает
    walk(tr, 4.2, 0.84, 0.25, 0.08, seed=40)
    tr.fx(SS.swell(1.6, 0.06, 381), 7.0, side=-0.1)                                    # лапка всё ближе
    tr.fx(zap(0.55), 8.6, side=-0.1)
    tr.fx(crackle(0.5, 40, 0.15, 3), 8.62, side=-0.1)
    for at, x in ((8.6, -0.25), (8.6, 0.05)):
        tr.fx(SS.fwip(0.05, 700, 1500, 0.1), at + 0.02, side=x)                        # оба подскочили
    tr.fx(crackle(3.0, 4, 0.05, 4), 9.0, side=0.0)
    tr.fx(rub(1.5, 2.5, 0.14, 2), 11.5, side=-0.35)
    tr.fx(crackle(1.5, 14, 0.1, 5), 11.5, side=-0.35)
    walk(tr, 11.6, 0.84, 0.25, 0.07, seed=45)
    tr.lines(side={"fluff_k1": -0.3, "fluff_k2": -0.3, "fluff_k3": -0.3, "fluff_t1": 0.25, "fluff_t2": 0.1})
    # Музыка: щелчок выбивает её, как пробки; на «Поделился!» — снова.
    tr.music(SC3.edges(bed(8.6), 0.001, 0.008), 0.0)
    tr.music(SC3.edges(bed(sec - 9.2 + 0.5, 9.2), 0.25, 0.01), 9.2)
    return tr


# ------------------------------------------------------------------ 4. «ОДНУ — СЕБЕ» (E18)
GARLAND_LIT = [(0.0, 1.0), (1.75, 0.25), (1.78, 0.8), (1.81, 0.1), (1.84, 0.55), (1.88, 0.0), (2.75, 1.0), (9.6, 0.5),
               (9.64, 0.0)]          # как в сценарии: ёлка гаснет, горит, снова гаснет — и музыка вместе с ней


def garland():
    """Вечер, сверчки. Музыка горит вместе с гирляндой: выкрутил лампочку — тишина, вкрутил — играет."""
    tr = SS.Track("garland")
    sec = tr.sec
    tr.fx(SS.crickets(sec + 0.5, 263, 0.035), 0)
    tr.fx(breeze(sec + 1, 249, 0.25), 0)
    for k, at in enumerate((1.55, 1.64)):
        tr.fx(twist(0.09, k), at, side=-0.3)
    tr.fx(click(0.2), 1.75, side=-0.3)
    for k, (at, _lit) in enumerate(GARLAND_LIT[1:6]):
        tr.fx(bzzt(0.05, 0.06, k), at, side=0.0)
    tr.fx(twist(0.07, 3), 2.6, side=-0.3)
    tr.fx(click(0.25, 2100), 2.75, side=-0.3)
    tr.fx(SS.fwip(0.05, 700, 1500, 0.1), 2.85, side=-0.35)                             # «О!» — подскок
    tr.fx(twist(0.09, 4), 9.45, side=-0.3)
    tr.fx(click(0.2), 9.6, side=-0.3)
    tr.fx(bzzt(0.1, 0.08, 9), 9.6, side=0.0)
    tr.fx(question(0.07), 10.5, side=-0.35)
    tr.lines(side={key: -0.3 for key in ("garland_k1", "garland_k2", "garland_k3", "garland_k4")} | {"garland_t1": 0.35})
    music = bed(sec + 0.5)
    tr.music(music * gate(len(music), GARLAND_LIT)[:, None], 0.0)
    return tr


# ------------------------------------------------------------------ 5. «РАСПИЛЮ!» (M01B)
def saw():
    """Вжик-вжик пилой, щелчок распила, звон новых полюсов. В конце магнитики — щёлк-щёлк-ХЛОП!"""
    tr = SS.Track("saw")
    sec = tr.sec
    tr.fx(breeze(sec + 1, 251), 0)
    tr.fx(birds(sec, 9), 0)
    tr.fx(shing(0.1), 3.95, side=0.3)
    tr.fx(rasp(1.5, 4.5, 0.2, 1), 4.2, side=0.15)
    tr.fx(clack(0.4, 1200, 1), 5.7, side=0.0)                                          # распилил
    tr.fx(SS.fwip(0.05, 700, 1500, 0.1), 5.72, side=0.35)
    tr.fx(SC3.shimmer((84, 88, 91), 0.07, 0.04), 6.0, side=0.0)                        # у половинок — снова два цвета
    tr.fx(rasp(0.45, 6.0, 0.18, 2), 9.0, side=0.2)
    tr.fx(rasp(0.45, 6.0, 0.18, 3), 9.5, side=0.0)
    tr.fx(clack(0.35, 1500, 2), 10.0, side=0.0)
    tr.fx(SC3.shimmer((86, 89, 93, 98), 0.06, 0.04), 10.25, side=0.0)
    for k, at in enumerate((11.2, 11.25, 11.29)):                                      # слиплись
        tr.fx(clack(0.18 + 0.05 * k, 1600 + 150 * k, 3 + k), at, side=(-0.2, 0.15, 0.0)[k])
    tr.fx(clack(0.55, 1100, 7), 11.32, side=0.0)
    tr.fx(SS.thud(0.2, 120, 5), 11.32, side=0.0)
    tr.fx(whoosh(0.3, 0.07, 9, 500, 1800), 12.3, side=0.35)
    tr.lines(side={"saw_k1": 0.3, "saw_k2": 0.3, "saw_k3": 0.3, "saw_t1": -0.35, "saw_t2": -0.35})
    tr.music(bed(sec + 0.5), 0.0)
    return tr


# ------------------------------------------------------------------ 6. «ДИСКОТЕКА» (M10)
def disco():
    """Музыка играет, пока магнит ходит в катушке: громкость — накал лампочки. Встал — плёнка встаёт."""
    tr = SS.Track("disco")
    sec = tr.sec
    m, _phases, heat, _rays, stop = PD.disco_curve(**PD.DISCO)
    tr.fx(SS.crickets(sec + 0.5, 265, 0.035), 0)
    tr.fx(breeze(sec + 1, 253, 0.25), 0)
    span = len(m) / PD.FPS
    glow = curve(heat, span)
    speed = curve([abs(m[min(len(m) - 1, k + 1)] - m[max(0, k - 1)]) * PD.FPS / 2 for k in range(len(m))], span)
    tr.fx(hum(glow * 0.05), 0.0, side=-0.25)
    tr.fx(slide(np.clip(speed / 5.0, 0, 1) * 0.12), 0.0, side=0.35)
    tr.lines(side={key: 0.3 for key in ("disco_k1", "disco_k2", "disco_k3", "disco_k4")} | {"disco_t1": -0.35, "disco_t2": -0.35})
    # Такт музыки совпадает с притопами Тима: доля петли приходится на начало танца.
    dance = PD.DISCO["speed_up"][1]
    start = 12 * BEAT_SEC - dance
    music = bed(sec + 0.5, start)
    level = np.clip(np.concatenate([glow, np.zeros(max(0, len(music) - len(glow)))])[:len(music)] / 0.85, 0, 1) ** 0.7
    cut = int(stop * SR)
    level[cut:] = level[cut:] * (np.arange(len(level) - cut) > int(1.5 * SR))   # после «стоп» — только отблеск в конце
    tr.music(music * level[:, None], 0.0)
    tr.music(tape_stop(bed(0.6, start + stop), 0.45), stop, float(level[cut - 1]) if cut > 0 else 1.0)
    return tr


SHORTS = {"lava": lava, "swing": swing, "fluff": fluff, "garland": garland, "saw": saw, "disco": disco}
SS.SHORTS = SHORTS               # build() из star_shorts_score собирает эти ролики


def build(code, seconds=None):
    """Звук ролика: стерео 48 кГц ровно на seconds, −15 LUFS, истинный пик ниже −1 dBTP. И отчёт по дорожкам."""
    return SS.build(code, seconds)


def main(codes):
    folder = PD.WORK / "sound"
    for code in (list(SHORTS) if codes == ["all"] else codes):
        out, facts = build(code)
        SC3.save(out, folder / f"{code}.wav")
        print(f"{code}: {facts['lufs']:.1f} LUFS, пик {facts['true_peak']:.1f} dBTP, дорожки {facts['rms']}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:] or ["all"])
