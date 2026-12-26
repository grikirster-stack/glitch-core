"""Звук шортсов «Звёздное зёрнышко»: голоса, музыка и шумы десяти роликов — свой синтез на numpy.

    python3 tools/video/star_shorts_score.py paw      # .work/star-shorts/sound/paw.wav и громкость
    python3 tools/video/star_shorts_score.py all

Инструменты, темп 80 уд/мин и тональности — второй и третьей частей (star2_score.py, star3_score.py):
зал звучит в ре миноре, мир без имён и Мурлуга — в фа мажоре. Норы первой части — тема Вечных нор
колокольчиками, пустыня второй — её главы «Колесо», «Смотритель», «Пыхтуны», «Потоп». Реплики встают ровно туда, где их
произносят губы в записи: секунды берутся из сценария (star_shorts_director.py). Монтаж
(star_shorts_motion.py) зовёт build(code, секунды).
"""
import functools
import math
from pathlib import Path
import re
import subprocess
import sys

import numpy as np
from scipy.ndimage import gaussian_filter1d, maximum_filter1d, minimum_filter1d
from scipy.signal import resample_poly

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star2_score as SC2  # noqa: E402
import star3_backdrop as BD  # noqa: E402
import star3_director as D3  # noqa: E402
import star3_score as SC3  # noqa: E402
import star_shorts_director as SD  # noqa: E402
from star_shorts_lines import LINES  # noqa: E402

SR, BEAT = SC3.SR, SC3.BEAT
tone, add = SC2.tone, SC2.add
VOICE = SD.VOICE
SPEECH = SC3.SPEECH
TARGET = -15.0                   # LUFS готового ролика
CEILING = -1.6                   # dBTP до кодирования: AAC добавляет пару десятых

SC2.STYLES.update({
    # Лёгкие щипки и колокольчики: дрессировка у бассейна.
    "play": dict(mode="major", pulse=0.0, lead=0.0, bell=0.55, arp=0.9, pad=0.5, drums="tick", vol=0.6),
    # Глава «Колесо» без нарастания в конце: её обрывает не кульминация, а забастовка.
    "spin": dict(mode="minor", pulse=1.0, lead=0.0, bell=0.0, arp=0.5, pad=0.5, drums="heart", vol=0.9),
    # «Потоп» без тарелки в начале: музыка разгоняется вместе с колесом, тарелка — когда разогналась.
    "rush": dict(mode="major", pulse=1.0, lead=1.0, bell=0.0, arp=0.8, pad=0.8, drums="heart", vol=0.95),
})


# ------------------------------------------------------------------ СЦЕНАРИЙ
@functools.lru_cache(maxsize=None)
def script(code):
    """Планы ролика из сценария: [(секунда начала, план)] и все реплики [(секунда, ключ, кто)]."""
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    if not D3.MASKS:
        D3.MASKS.update(BD.build())
    shots, said, start = [], [], 0.0
    for shot in SD.SHORTS[code][1]():
        shots.append((start, shot))
        said += [(start + t, key, who) for t, key, who in shot["say"]]
        start += shot["sec"]
    return shots, sorted(said), start


# ------------------------------------------------------------------ ПРИЁМЫ
def clock(sec):
    return SC3.clock(sec)


def summed(*parts):
    """Сумма моно-кусков разной длины."""
    out = np.zeros(max(len(part) for part in parts))
    for part in parts:
        out[:len(part)] += part
    return out


def midi(freq):
    return 69 + 12 * math.log2(freq / 440.0)


@functools.lru_cache(maxsize=None)
def recording(key, *filters):
    return SC3.load(VOICE / f"{key}.wav", *filters)


def pitch_of(sig):
    """Высота голоса, Гц: медиана автокорреляции по звонким кускам."""
    size, hop = int(0.04 * SR), int(0.01 * SR)
    low, high = int(SR / 800), int(SR / 70)
    loud = np.abs(sig).max()
    found = []
    window = np.hanning(size)
    for a in range(0, len(sig) - size, hop):
        frame = sig[a:a + size] * window
        if np.abs(frame).max() < loud * 0.25:
            continue
        spectrum = np.fft.rfft(frame, 2 * size)
        corr = np.fft.irfft(np.abs(spectrum) ** 2)[:size]
        if corr[0] <= 0:
            continue
        corr = corr / corr[0]
        lag = low + int(np.argmax(corr[low:high]))
        if corr[lag] > 0.5:
            found.append(SR / lag)
    return float(np.median(found)) if found else 220.0


def speech(key, side=0.0, place=None, wet=0.0, gain=0.0, filters=()):
    """Реплика на своём месте: громкость речи, сторона, эхо помещения (хвост эха гаснет плавно, без обрыва)."""
    dry = SC3.level(recording(key, "highpass=f=70", *filters), SPEECH + gain)
    sig = SC3.pan(np.concatenate([dry, np.zeros(int(2.4 * SR))]), side)
    return SC3.edges(SC3.echo(sig, place, wet), 0.001, 0.8) if place and wet else sig


@functools.lru_cache(maxsize=None)
def octave_of(key):
    """На сколько октав сдвинуть мелодию (до 4-й октавы), чтобы голос пел у своей естественной высоты."""
    return round((midi(pitch_of(recording(key))) - 67) / 12)


@functools.lru_cache(maxsize=None)
def sung(key, m, sec):
    """Реплика, спетая нотой m (мелодия в 4-й октаве, голос — в своей) и уложенная в sec секунд."""
    sig = recording(key)
    natural = midi(pitch_of(sig))
    goal = m + 12 * octave_of(key)
    ratio = 2 ** ((goal - natural) / 12)
    tempo = len(sig) / SR / sec
    out = SC3.load(VOICE / f"{key}.wav", f"rubberband=tempo={tempo:.4f}:pitch={ratio:.4f}:formant=preserved", "highpass=f=70")
    return SC3.edges(out, 0.005, 0.03)


def thud(vol=0.5, low=60, seed=1):
    """Мягкий удар о землю."""
    t = clock(0.35)
    body = SC3.glide(low + 90 * np.exp(-t * 30)) * np.exp(-t * 14)
    dirt = SC3.under(SC3.noise(0.35, 400 + seed), 1800) * np.exp(-t * 22) * 0.5
    return (body + dirt) * vol


def knock(k=0, vol=0.5):
    """Стук костяшкой по деревянной спинке."""
    t = clock(0.16)
    f = (210, 232, 222)[k % 3]
    wood = np.sin(2 * np.pi * f * t) * np.exp(-t * 38) + 0.5 * np.sin(2 * np.pi * f * 2.6 * t) * np.exp(-t * 70)
    click = SC3.band(SC3.noise(0.16, 300 + k), 1500, 5000) * np.exp(-t * 200) * 0.6
    return (wood + click) * vol


def lick(seed=0, vol=0.3):
    """Мудрец умывается: влажный шлепок языком."""
    t = clock(0.16)
    wet = SC3.band(SC3.noise(0.16, 310 + seed % 5), 1400, 4800) * np.exp(-t * 26) * np.clip(t / 0.01, 0, 1)
    flutter = 0.6 + 0.4 * np.sin(2 * np.pi * 34 * t)
    tsk = SC3.glide(2300 - 5600 * t) * np.exp(-t * 60) * 0.25
    return (wet * flutter + tsk) * vol


def scratch(vol=0.35):
    """Стоп-кадр: пластинку остановили пальцем."""
    sec = 0.24
    t = clock(sec)
    hiss = SC3.sweep(sec, 3200, 700, 321, 1.0) * np.sin(np.pi * t / sec)
    whine = SC3.glide(620 - 1700 * t) * np.exp(-t * 9) * 0.3
    return (hiss * 1.4 + whine) * vol


def boing(sec=0.7, f=150, vol=0.45):
    """Пружинка: тон с дрожью, быстро гаснет."""
    t = clock(sec)
    freq = f * (1 + 0.35 * np.exp(-t * 6) * np.sin(2 * np.pi * 15 * t)) * (1 + 0.6 * np.exp(-t * 20))
    return SC3.glide(freq) * np.exp(-t * 4.5) * vol


def fall(sec, high=1600, low=380, vol=0.2):
    """Мультяшное падение: свист вниз."""
    t = clock(sec)
    freq = high * (low / high) ** (t / sec) * (1 + 0.012 * np.sin(2 * np.pi * 7 * t))
    return SC3.edges(SC3.glide(freq), 0.03, 0.06) * vol


def snore(sec=1.5, vol=0.35, seed=0):
    """Храп спящей звезды: хриплый вдох и свист выдоха."""
    inhale = sec * 0.55
    t = clock(inhale)
    buzz = SC3.band(SC3.noise(inhale, 330 + seed), 120, 900) * (0.55 + 0.45 * np.sign(np.sin(2 * np.pi * 38 * t)))
    breath_in = buzz * np.sin(np.pi * t / inhale) ** 1.5
    exhale = sec - inhale
    u = clock(exhale)
    whistle = SC3.glide(980 - 260 * u / exhale) * 0.25 + SC3.band(SC3.noise(exhale, 331 + seed), 1800, 4500) * 0.5
    breath_out = whistle * np.sin(np.pi * u / exhale) ** 2
    return np.concatenate([breath_in * 0.8, breath_out * 0.6]) * vol


def purr(sec, vol=0.5, seed=0):
    """Мурлыканье: низкий шершавый гул, дрожь 24 Гц."""
    t = clock(sec)
    shiver = 0.55 + 0.45 * np.sin(2 * np.pi * 24 * t)
    rough = SC3.under(SC3.noise(sec, 340 + seed), 260) * shiver * 3
    hum = np.sin(2 * np.pi * 52 * t) * 0.4 * shiver
    return SC3.edges(rough + hum, 0.15, 0.4) * vol


def plop(vol=0.45, seed=0):
    """Зёрнышко в лунке: глухой «плюк» и земля."""
    t = clock(0.25)
    body = SC3.glide(320 * np.exp(-t * 9) + 90) * np.exp(-t * 22)
    dirt = SC3.band(SC3.noise(0.25, 350 + seed), 400, 2600) * np.exp(-t * 30) * 0.5
    return (body + dirt) * vol


def peek(f=1300, vol=0.3):
    """Росток выглянул: «пик!»."""
    t = clock(0.18)
    chirp = SC3.glide(f * (1 + 0.6 * np.clip(t / 0.05, 0, 1))) * np.exp(-t * 22)
    return summed(chirp, SC2.sfx_pop(0.5, f * 0.7)) * vol


def fwip(vol=0.25, high=1700, low=420, sec=0.09):
    """Спрятался: короткий свист вниз."""
    t = clock(sec)
    return SC3.glide(high * (low / high) ** (t / sec)) * np.sin(np.pi * t / sec) * vol


def squeak(vol=0.16, sec=0.22):
    """Ушко застряло: резиновый писк."""
    t = clock(sec)
    freq = 1500 + 500 * np.sin(np.pi * t / sec) + 120 * np.sin(2 * np.pi * 30 * t)
    return SC3.glide(freq) * np.sin(np.pi * t / sec) ** 2 * vol


def bloop(k, vol=0.4):
    """Звезда подросла: пузырь, у каждого шага свой тон."""
    sec = 0.4
    t = clock(sec)
    base = (150, 185, 225, 270)[k % 4]
    return SC3.glide(base * (1 + 1.2 * (t / sec) ** 0.6)) * np.exp(-t * 6) * vol


def pebbles(count, seed, sec=1.0, vol=1.0):
    """Камешки разлетаются и стучат."""
    rng = np.random.default_rng(seed)
    out = np.zeros(int((sec + 0.2) * SR))
    for _k in range(count):
        add(out, SC2.sfx_tick(rng.uniform(0.08, 0.22), rng.uniform(1600, 3600)), rng.uniform(0.2, sec))
    return out * vol


def rumble(sec, vol=0.5, seed=0):
    """Земля гудит: низкий шум."""
    return SC3.edges(SC3.under(SC3.noise(sec, 410 + seed), 110) * 2.2, 0.08, sec * 0.5) * vol


def sting(vol=0.5):
    """Испуг: удар и звонкий кластер."""
    return summed(SC2.sfx_hit(0.7), tone(86, 0.7, "bell", 0.2), tone(87, 0.7, "bell", 0.1), tone(74, 0.7, "bell", 0.14)) * vol


def tape_stop(notes, sec=0.5, vol=0.12):
    """Музыка встала, как плёнка: аккорд съезжает вниз."""
    t = clock(sec)
    slow = 0.25 + 0.75 * (1 - t / sec) ** 1.4
    out = sum(SC3.glide(440 * 2 ** ((m - 69) / 12) * slow) for m in notes) / len(notes)
    return out * (1 - t / sec) * vol


def flap(vol=0.3, seed=0):
    """Уши шлёпнули: два мягких хлопка."""
    out = np.zeros(int(0.3 * SR))
    for k in range(2):
        t = clock(0.07)
        add(out, SC3.under(SC3.noise(0.07, 360 + seed + k), 900) * np.exp(-t * 60) * 1.5, k * 0.11)
    return out * vol


def shake_off(sec=0.35, vol=0.35):
    """Отряхнулся: брызги часто-часто."""
    out = np.zeros(int((sec + 0.2) * SR))
    for k in range(int(sec / 0.045)):
        t = clock(0.06)
        add(out, SC3.band(SC3.noise(0.06, 370 + k), 1500, 6000) * np.exp(-t * 50), k * 0.045)
    return out * vol


def wobble(sec=0.7, vol=0.12):
    """Котик качается на задних лапках: скрип туда-сюда."""
    t = clock(sec)
    sway = SC3.glide(620 + 160 * np.sin(2 * np.pi * 3.6 * t)) * (0.5 + 0.5 * np.sin(2 * np.pi * 7.2 * t)) ** 2
    return SC3.edges(sway, 0.05, 0.1) * vol


def giggle(seed, vol=0.07):
    """Лица хихикают: быстрые щипки сверху вниз."""
    out = np.zeros(int(0.9 * SR))
    for k, m in enumerate((84, 81, 84, 79)):
        add(out, tone(m + seed % 3, 0.16, "pluck", vol), k * 0.085)
    return out


def swell(sec, vol=0.3, seed=380):
    """Шелест нарастает к вспышке."""
    t = clock(sec)
    return SC3.sweep(sec, 600, 6000, seed, 1.3) * (t / sec) ** 2 * vol


def blip(f=2600, vol=0.08):
    """Моргнул."""
    return SC2.sfx_tick(vol, f)


def jet(sec, keys, seed):
    """Реактивное кресло: рёв. keys — [(секунда, сила 0…2)], высота растёт вместе с силой."""
    t = clock(sec)
    power = np.interp(t, *zip(*keys))
    roar = SC3.band(SC3.noise(sec, 390 + seed), 250, 2600) * (0.6 + 0.4 * SC3.wander(sec, 18, 391 + seed))
    hum = SC3.glide(70 + 45 * power) * 0.4 + SC3.glide(140 + 90 * power) * 0.2
    return (roar * 0.9 + hum) * power / 2


def hall_air(sec, seed=205):
    """Воздух зала под красным месяцем, как в третьей части."""
    return SC3.wide(lambda s: SC3.edges(SC3.under(SC3.noise(sec, s), 420), 0.05, 0.05), seed, sec) * 0.035


def meadow(sec, seed=241):
    """Луг Мурлуги: ветер и далёкая река."""
    wind = SC3.wide(lambda s: SC3.breeze(sec, s), seed, sec) * 0.45
    river = SC3.wide(lambda s: SC2.sfx_water(sec, 0.16, s), 67, sec)
    return wind + river


# ------------------------------------------------------------------ ДОРОЖКИ
class Track:
    """Дорожки одного ролика: голос, музыка, шумы — стерео, с запасом в конце на хвосты."""

    def __init__(self, code):
        self.code = code
        self.shots, self.said, self.sec = script(code)
        size = int((self.sec + 2.5) * SR)
        self.parts = {name: np.zeros((size, 2)) for name in ("voice", "music", "fx")}

    def put(self, part, sig, at, vol=1.0, side=None):
        if sig.ndim == 1 and side is not None:
            sig = SC3.pan(sig, side)
        SC3.put(self.parts[part], sig, at, vol)

    def fx(self, sig, at, vol=1.0, side=None):
        self.put("fx", sig, at, vol, side)

    def music(self, sig, at, vol=1.0, side=None):
        self.put("music", sig, at, vol, side)

    def lines(self, place=None, wet=0.0, side=None, gain=None, filters=None):
        """Все реплики сценария — каждая там, где её говорят губы. Словари — поправки по ключу."""
        for at, key, _who in self.said:
            self.say(key, at, (side or {}).get(key, 0.0), *((place or {}).get(key, (None, 0.0))),
                     gain=(gain or {}).get(key, 0.0), filters=(filters or {}).get(key, ()))

    def say(self, key, at, side=0.0, place=None, wet=0.0, gain=0.0, filters=()):
        SC3.put(self.parts["voice"], speech(key, side, place, wet, gain, filters), at)


# ------------------------------------------------------------------ 1. «ДАЙ ЛАПУ!»
def paw():
    """Бассейн: вода, плески, мурлыканье. Музыка: щипки — гул великана — тёплый конец."""
    tr = Track("paw")
    sec = tr.sec
    tr.fx(hall_air(sec + 1), 0)
    tr.fx(SC3.wide(lambda s: SC3.under(SC2.sfx_water(sec + 1, 0.35, s), 1400), 45, sec + 1), 0)
    for k, at in enumerate((0.0, 4.75, 11.25)):
        for j in range(5 + 2 * k):
            tr.fx(SC3.drip(500 + 140 * ((j * 7 + k) % 5), 0.16), at + 0.07 + j * 0.11, side=-0.2 + 0.1 * (j % 4))
    for at, side, vol in ((0.72, -0.3, 0.6), (2.18, 0.35, 0.6), (4.35, 0.0, 0.45), (5.0, 0.0, 0.7), (11.06, -0.1, 0.95),
                          (11.74, -0.1, 0.5), (13.88, -0.35, 0.35)):
        tr.fx(SC2.sfx_splash(vol, 43 + int(at * 10)), at, side=side)
    tr.fx(shake_off(0.32, 0.3), 13.9, side=-0.35)
    # Прыжки Зелёнчика, мурлыканье, когда его лапу гладят, сердечки.
    for at in (0.84, 2.3, 4.2, 6.35):
        tr.fx(fwip(0.08, 900, 1500, 0.1), at, side=-0.3)
    tr.fx(purr(1.1, 0.35), 2.85, side=-0.3)
    tr.fx(SC3.shimmer((81, 84, 88, 93), 0.08, 0.06), 3.0, side=-0.25)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.08, 0.05), 12.55, side=0.15)
    # Великан поднимается: гул и пузыри; открыл глаза — тёмный звон.
    tr.fx(rumble(1.6, 0.4, 1), 4.85)
    tr.fx(SC3.ember(2.2), 5.75, 0.55)
    tr.fx(sting(0.5), 6.35, side=-0.3)
    tr.fx(SC3.drip(1500, 0.22), 7.5, side=-0.3)
    tr.fx(wobble(0.72), 10.0, side=-0.3)
    tr.fx(fall(0.34, 1300, 500, 0.16), 10.72, side=-0.2)
    tr.fx(SC2.sfx_inflate(0.6, 0.12), 11.74, side=-0.1)
    tr.lines(place={key: ("hall", 0.32) for key in ("paw_g1", "paw_g2", "paw_g3")} | {key: ("hall", 0.1) for key in ("paw_z1", "paw_z2", "paw_z3")},
             side={"paw_z1": -0.3, "paw_z2": -0.3, "paw_z3": -0.3},
             filters={key: ("rubberband=pitch=0.86:formant=shifted",) for key in ("paw_g1", "paw_g2", "paw_g3")})
    # Музыка.
    tr.music(SC3.edges(SC2.section("play", 4.75), 0.02, 0.4), 0.0)
    dread = np.zeros(int(7.0 * SR))
    SC3.chords(dread, [(0.0, 2.2, 38, (50, 57)), (2.2, 3.8, 38, (50, 57, 62, 65))], 0.06)
    dread[:SR] *= np.linspace(0, 1, SR)
    tr.music(SC3.edges(dread, 0.3, 0.6)[:int(5.95 * SR)], 4.75)
    tr.music(SC3.edges(SC2.section("watch", 4.0, 4), 0.3, 0.4), 7.2, 0.8)
    tr.music(tape_stop((62, 65, 69), 0.4, 0.1), 10.72)
    tr.music(SC2.section("epilogue", sec - 12.1 + 1.0), 12.1, 0.9)
    return tr


# ------------------------------------------------------------------ 2. «ОДИН ИЗ НИХ НЕ КОТ»
PITCH = {"E": 64, "C": 60, "F": 65, "D": 62, "G": 67, "A": 69, "B": 71, "C'": 72}
SINGERS = ("odd_man", "odd_lady", "odd_girl", "odd_boy", "odd_queen")
# Гармония «Чижика»: восьмая → бас.
ROOTS = ((0, 48), (2, 48), (4, 43), (6, 43), (8, 48), (10, 48), (11, 43), (12, 48), (13, 48))


def singer(cell):
    return SINGERS[(cell[0] * 7 + cell[1]) % len(SINGERS)]


def side_of(cell):
    return (cell[1] - 3) / 4 * 0.7


def song(tr, start, encore=False):
    """«Чижик-пыжик» хором мяуканья. На бис каждую вторую ноту поёт тот, кто не кот."""
    notes = SD.SONG if encore else SD.SONG[:-1]
    for n, (beat, step, cell) in enumerate(notes):
        at = start + beat * SD.UNIT
        if encore and at > 12.0:
            break
        following = notes[n + 1][0] if n + 1 < len(notes) else beat + 1
        length = max(0.22, (following - beat) * SD.UNIT * 0.95)
        m = PITCH.get(step, 72)
        if encore and n % 2 == 1:
            tr.say_sig(sung("odd_woof", m, length * 0.9), at - 0.02, 0.0, -21.0, side_of(SD.ODD))
        elif encore:
            group = [c for c in SD.FACES if c != SD.ODD and (c[0] + c[1] + n // 2) % 2 == 0][:5]
            for j, c in enumerate(group):
                tr.say_sig(sung(singer(c), m, length), at - 0.02 + 0.006 * j, 0.0, -27.0, side_of(c))
        else:
            tr.say_sig(sung(singer(cell), m, length), at - 0.02, 0.0, -21.0, side_of(cell))
        tr.music(tone(m + 12, length * 1.3, "pluck", 0.11), at, side=0.1)
    for beat, root in ROOTS:
        at = start + beat * SD.UNIT
        if encore and at > 12.0:
            break
        tr.music(tone(root, SD.UNIT * 1.8, "tri", 0.2, a=0.01, s=0.7, r=0.1), at)
        tr.music(tone(root + 19, SD.UNIT * 1.2, "pluck", 0.05), at + SD.UNIT, side=-0.3)
        if encore:
            tr.music(SC2.kick(0.45), at)
            tr.music(SC2.hat(0.07, seed=beat), at + SD.UNIT)


def odd():
    """Хор лиц мяукает песенку — и одно лицо гавкает в конце."""
    tr = Track("odd")
    sec = tr.sec
    tr.fx(hall_air(sec + 1), 0)
    song(tr, SD.SONG_AT)
    bark = SD.SONG_AT + SD.SONG[-1][0] * SD.UNIT
    tr.music(tape_stop((60, 64, 67), 0.45, 0.1), bark + 0.05)
    tr.fx(fwip(0.18, 1500, 380, 0.16), bark + 0.42, side=side_of(SD.ODD))
    tr.fx(flap(0.35), bark + 0.5, side=side_of(SD.ODD))
    for k in range(3):
        tr.fx(SC3.drip(1400 + 180 * k, 0.16), bark + 0.78 + 0.22 * k, side=side_of(SD.ODD))
    # Все поворачиваются: удар и шелест взглядов.
    tr.fx(summed(tone(38, 0.9, "tri", 0.25, a=0.005, s=0.5, r=0.4), SC2.kick(0.6)), SD.STARE_AT)
    rng = np.random.default_rng(5)
    for k in range(18):
        tr.fx(blip(rng.uniform(2000, 3400), 0.06), SD.STARE_AT + 0.75 * (k / 18) ** 0.8, side=rng.uniform(-0.8, 0.8))
    tr.fx(blip(2400, 0.05), 7.45)
    # «…Мяу?» — и приняли: «МЯУ!» всей стеной, аккордом до мажора.
    for j, (key, m) in enumerate(zip(SINGERS, (60, 67, 72, 64, 76))):
        tr.say_sig(sung(key, m, 0.42), 8.0 + 0.008 * j, 0.0, -21.0, (j - 2) * 0.3)
    tr.music(SC2.crash(0.2), 8.0)
    tr.music(SC3.shimmer((72, 76, 79, 84, 88), 0.05, 0.07), 8.0)
    song(tr, SD.ENCORE_AT, encore=True)
    tr.lines(place={key: ("faces", 0.3) for key in ("odd_woof", "odd_meow")}, side={"odd_woof": side_of(SD.ODD), "odd_meow": side_of(SD.ODD)},
             gain={"odd_woof": 2.0, "odd_meow": -2.0})
    return tr


# ------------------------------------------------------------------ 3. «МУДРЕЦ ЗАНЯТ»
LICK_AT, LICK_EVERY = 5.167, 1 / 1.9          # кадры записи: язык идёт вниз раз в 0,526 с


def sage():
    """Вопрос, эхо стены, торжественный поворот кресла — а там умываются."""
    tr = Track("sage")
    sec = tr.sec
    tr.fx(hall_air(sec + 1), 0)
    tr.fx(SC3.ratchet(1.75), 3.35, 0.8, side=0.2)
    tr.fx(SC3.roll(1.75), 3.35, 0.5)
    for k in range(-1, 3):
        tr.fx(lick(k, 0.32), LICK_AT + k * LICK_EVERY, side=0.25)
    tr.fx(scratch(0.3), 6.35, side=0.2)
    tr.fx(blip(2800, 0.06), 7.05, side=0.25)
    tr.fx(SC3.ratchet(0.75), 8.6, 0.7, side=0.2)
    # За спинкой продолжают умываться — глухо.
    behind = summed(*[np.concatenate([np.zeros(int(k * LICK_EVERY * SR)), lick(k, 0.2)]) for k in range(3)])
    behind = SC3.under(behind, 1200) * 2.0
    tr.fx(behind, 9.55, side=0.25)
    tr.fx(behind, 11.95, side=0.25)
    for k in range(3):
        tr.fx(SC3.echo(SC3.pan(knock(k, 0.6), 0.15), "hall", 0.2), 10.45 + k * 0.24)
    for k, side in enumerate((-0.6, -0.2, 0.3, -0.4)):
        tr.fx(giggle(k), 11.5 + k * 0.09, side=side)
    faces = {key: ("faces", 0.45) for key in ("sage_f1", "sage_f2", "sage_f3", "sage_f4", "sage_f5")}
    tr.lines(place=faces | {"sage_z1": ("hall", 0.12), "sage_z2": ("hall", 0.16), "sage_m1": ("hall", 0.1), "sage_m2": ("hall", 0.08)},
             side={"sage_z1": -0.2, "sage_z2": -0.2, "sage_f1": -0.6, "sage_f2": 0.5, "sage_f3": -0.3, "sage_f4": -0.6, "sage_f5": 0.4,
                   "sage_m1": 0.2, "sage_m2": 0.2},
             gain={"sage_f1": -3.0, "sage_f2": -4.5, "sage_f3": -6.0, "sage_f4": -3.0, "sage_f5": -4.5},
             filters={"sage_m2": ("lowpass=f=1500",)})
    # Хорал ре минора; поворот — подъём к ля мажору; на лапке кверху музыка обрывается.
    calm = np.zeros(int(4.0 * SR))
    SC3.chords(calm, [(0.0, 3.5, 38, (62, 65, 69))], 0.035)
    tr.music(SC3.edges(calm, 0.6, 0.5)[:int(3.5 * SR)], 0.0)
    rise = np.zeros(int(2.4 * SR))
    SC3.chords(rise, [(0.0, 0.9, 34, (58, 62, 65, 70)), (0.9, 0.95, 33, (57, 61, 64, 69))], 0.06)
    rise *= np.linspace(0.3, 1.6, len(rise))[:] ** 1.5
    tr.music(rise[:int(1.75 * SR)], 3.35)
    tr.music(tone(81, 0.4, "bell", 0.12), 4.8)
    tail = np.zeros(int(2.0 * SR))
    SC3.chords(tail, [(0.0, 1.6, 38, (62, 65, 69))], 0.03)
    tr.music(SC3.edges(tail, 0.5, 0.5)[:int((sec - 11.0) * SR)], 11.0)
    return tr


# ------------------------------------------------------------------ 4. «ГОНКА КРЕСЕЛ»
def race():
    """Отсчёт, взлёт, гонка вверх, бонк о спящую звезду, падение, ничья."""
    tr = Track("race")
    sec = tr.sec
    climb, crash = SD.CLIMB_AT, SD.CRASH_AT
    go = 1.12
    bonk = climb + 4.75
    fell = climb + 7.25
    for at, high in ((0.0, False), (0.55, False), (go, True)):
        tr.fx(SC2.sfx_count(0.5, 84 if high else 72), at)
    tr.fx(hall_air(climb + 0.5), 0)
    tr.fx(hall_air(sec - crash + 1, 207), crash)
    tr.fx(SC3.roll(go), 0.0, 0.5)
    # Моторы: холостые, старт, гонка; у каждого кресла своя сторона.
    guest_power = [(0, 0), (0.5, 0.35), (go, 0.35), (go + 0.15, 1.6), (climb + 0.2, 1.4), (climb + 0.5, 1.5), (climb + 2.2, 1.9), (bonk, 1.9),
                   (bonk + 0.1, 0.4), (fell - 0.16, 0.4), (fell - 0.1, 0)]
    sage_power = [(0, 0), (0.5, 0.35), (go, 0.35), (go + 0.15, 1.6), (climb + 1.55, 1.4), (climb + 1.75, 2.2), (bonk, 2.0),
                  (bonk + 0.1, 0.4), (fell - 0.16, 0.4), (fell - 0.1, 0)]
    tr.fx(jet(fell, guest_power, 1), 0.0, 0.5, side=-0.45)
    tr.fx(jet(fell, sage_power, 2), 0.0, 0.5, side=0.45)
    tr.fx(SC2.sfx_whoosh(0.9, up=True, vol=0.4), go - 0.1)
    tr.fx(rumble(1.4, 0.6, 3), go)
    tr.fx(SC2.sfx_whoosh(1.0, up=False, vol=0.45), 2.3)
    tr.fx(SC3.wide(lambda s: SC3.edges(SC3.sweep(bonk - climb, 400, 2400, s, 1.0), 0.3, 0.2), 421, bonk - climb), climb, 0.25)
    tr.fx(SC2.sfx_whoosh(0.6, up=True, vol=0.35), climb + 1.5, side=0.45)
    # Бонк — и звезда спит дальше.
    tr.fx(summed(SC2.sfx_hit(0.9), boing(0.8, 140, 0.5)), bonk)
    tr.fx(SC3.shimmer((88, 91, 96, 100), 0.05, 0.05), bonk + 0.02)
    tr.fx(snore(1.4, 0.3), bonk + 0.1, side=0.3)
    tr.fx(blip(2200, 0.06), bonk + 0.55)
    tr.fx(snore(1.6, 0.25, 1), fell + 0.3, side=0.3)
    for side in (-0.45, 0.45):
        tr.fx(SC2.sfx_puff(0.35, 47 + int(side * 10)), fell - 0.16, side=side)
    tr.fx(fall(crash - fell + 0.05, 1500, 340, 0.13), fell, side=-0.3)
    tr.fx(fall(crash - fell + 0.05, 1420, 320, 0.13), fell + 0.04, side=0.3)
    # Посадка.
    tr.fx(summed(thud(0.55, 55, 2), SC2.sfx_hit(0.42)), crash + 0.32, side=-0.35)
    tr.fx(summed(thud(0.55, 50, 3), SC2.sfx_hit(0.36)), crash + 0.42, side=0.35)
    tr.fx(rumble(0.8, 0.5, 4), crash + 0.32)
    tr.fx(SC3.sparkles(1.4, 207), crash + 0.45, 0.8)
    for side in (-0.35, 0.35):
        tr.fx(SC2.sfx_puff(0.3, 51 + int(side * 10)), crash + 2.2, side=side)
    shout = {key: ("faces", 0.35) for key in ("race_31", "race_32", "race_33", "race_21", "race_22", "race_23", *SINGERS)}
    tr.lines(place=shout | {"race_g1": ("air", 0.15), "race_m1": ("air", 0.15), "race_p1": ("air", 0.3), "race_g2": ("hall", 0.12), "race_m2": ("hall", 0.12)},
             side={"race_31": -0.5, "race_32": 0.1, "race_33": 0.5, "race_21": -0.5, "race_22": 0.1, "race_23": 0.5, "odd_man": -0.7,
                   "odd_lady": -0.3, "odd_girl": 0.3, "odd_boy": -0.1, "odd_queen": 0.6, "race_g1": -0.3, "race_m1": 0.3, "race_g2": -0.3,
                   "race_m2": 0.3},
             gain={"race_31": -2.0, "race_32": -4.0, "race_33": -5.0, "race_21": -2.0, "race_22": -4.0, "race_23": -5.0,
                   **{key: -3.0 for key in SINGERS}},
             filters={"race_p1": ("rubberband=pitch=0.9:formant=shifted",)})
    # Музыка: гонка — тема полёта Зелёнчика; на бонке — стоп; после посадки — точка.
    tr.music(SC2.section("flood", bonk - go), go, 0.75)
    tr.music(tape_stop((65, 69, 72), 0.5, 0.12), bonk)
    for k, m in enumerate((72, 76, 79)):
        tr.music(tone(m, 0.3, "pluck", 0.09), crash + 1.9 + k * 0.1)
    tr.music(tone(84, 1.2, "bell", 0.1), crash + 2.2)
    return tr


# ------------------------------------------------------------------ 5. «ДАЙ ИМЯ»
WALK_STEP = 1 / 3.8                          # шаг Гостя на gait 1.9


def name():
    """Мир без имён: шаги, вещи складываются от слова. На «А ты?» — тишина и вспышка."""
    tr = Track("name")
    sec = tr.sec
    tr.fx(SC3.wide(lambda s: SC3.breeze(sec + 1, s), 217, sec + 1), 0, 0.35)
    for k in range(int(7.35 / WALK_STEP)):
        tr.fx(SC3.step(k), 0.08 + k * WALK_STEP, 0.32, side=-0.2)
    for k in range(int(1.65 / WALK_STEP)):
        tr.fx(SC3.step(k + 1), 10.6 + k * WALK_STEP, 0.3 * (1 - k / 9), side=0.3 + 0.05 * k)
    for at, high, size in ((1.05, 0, 0.5), (3.0, 5, 0.5), (5.15, 12, 0.3)):
        tr.fx(SC3.growing(size, high), at, 0.6)
        tr.fx(SC3.shimmer((84 + high % 12, 88 + high % 12, 91 + high % 12), 0.06, 0.05), at + 0.05)
    tr.fx(SC3.shimmer((86, 93), 0.12, 0.05), 7.95, side=0.35)
    tr.fx(SC3.ember(1.6), 8.0, 0.25)
    tr.fx(blip(2600, 0.05), 8.9, side=-0.3)
    tr.fx(swell(0.45, 0.3), 9.3)
    tr.fx(SC3.shimmer((77, 81, 84, 89, 93, 96), 0.04, 0.09), 9.75)
    tr.fx(SC2.sfx_whoosh(0.5, up=True, vol=0.3), 9.6)
    tr.lines(place={key: ("air", 0.12) for key in ("name_g1", "name_g2", "name_g3", "name_g4")} | {"name_g5": ("air", 0.5)},
             side={"name_g5": 0.35, "name_g4": -0.2}, filters={"name_g5": ("rubberband=pitch=1.03:formant=preserved",)})
    tr.music(SC3.edges(SC2.section("vision", 6.7), 0.02, 0.6), 0.0, 0.9)
    tr.music(SC3.edges(SC2.section("vision", sec - 10.2 + 0.5), 1.0, 0.05), 10.2, 0.9)
    return tr


# ------------------------------------------------------------------ 6. «ПОСАДИЛ ЗВЕЗДУ»
def seed():
    """Луг: ветер и птицы. Росток выглядывает, пока не смотрят; звезда вырастает за спиной."""
    tr = Track("seed")
    sec = tr.sec
    tr.fx(meadow(sec + 1), 0)
    for k, at in enumerate((1.3, 3.2, 6.1, 11.0, 13.2)):
        tr.fx(SC3.chirp(k), at, 0.5, side=(-0.6, 0.5, 0.2, -0.3, 0.6)[k])
    tr.fx(SC2.sfx_whoosh(0.4, up=False, vol=0.12), 0.05, side=0.2)
    tr.fx(plop(0.5), 0.47, side=0.3)
    # Росток.
    tr.fx(fwip(0.1, 700, 1100, 0.12), 2.35, side=-0.1)
    tr.fx(peek(1300, 0.3), 2.95, side=0.3)
    tr.fx(fwip(0.22), 3.65, side=0.3)
    tr.fx(peek(1500, 0.3), 4.92, side=0.3)
    tr.fx(fwip(0.22), 5.72, side=0.3)
    tr.fx(squeak(0.12), 5.8, side=0.3)
    tr.fx(fwip(0.12, 900, 400, 0.3), 6.35, side=0.3)
    for k in range(3):
        tr.fx(SC3.grass(k), 6.95 + k * 0.16, 0.5, side=-0.1)
    # Звезда растёт за спиной.
    for k, at in enumerate((7.35, 7.95, 8.6, 9.2)):
        tr.fx(bloop(k, 0.35 + 0.08 * k), at, side=0.3)
        tr.fx(pebbles(6 + 3 * k, 430 + k, 1.0), at, side=0.3)
        tr.fx(rumble(0.6, 0.3 + 0.12 * k, 5 + k), at)
    tr.fx(SC3.ember(2.0), 9.75, 0.5)
    tr.fx(purr(0.9, 0.6), 10.0, side=0.2)
    tr.fx(sting(0.45), 10.35, side=-0.2)
    tr.fx(SC3.shimmer((81, 84, 89, 93, 96), 0.04, 0.08), 13.55, side=0.2)
    tr.fx(SC2.sfx_pop(0.3, 1100), 13.55, side=0.3)
    tr.fx(SC2.sfx_whoosh(0.4, up=True, vol=0.12), 13.7, side=0.1)
    tr.fx(tone(96, 0.5, "bell", 0.06), 14.1, side=-0.1)
    tr.lines(place={key: ("air", 0.1) for key in ("seed_z1", "seed_z2", "seed_z3")} | {"seed_p1": ("air", 0.35)},
             side={"seed_z1": -0.2, "seed_z2": -0.2, "seed_z3": -0.2, "seed_p1": 0.25},
             filters={"seed_p1": ("rubberband=pitch=0.84:formant=shifted",)})
    # Музыка: тёплый фа мажор; на цыпочках, пока он отвернулся; грустное «уа-уа»; звезда растёт по ступеням.
    calm = np.zeros(int(3.0 * SR))
    SC3.chords(calm, [(0.0, 2.6, 41, (60, 65, 69))], 0.04)
    tr.music(SC3.edges(calm, 0.05, 0.5)[:int(2.4 * SR)], 0.0)
    for at, notes in ((2.42, (72, 74, 76)), (4.55, (74, 76, 77))):
        for k, m in enumerate(notes):
            tr.music(tone(m, 0.12, "pluck", 0.12), at + k * 0.15, side=0.15)
    tr.music(SC3.reed(58, 0.32, 0.12), 6.9)
    tr.music(SC3.reed(57, 0.6, 0.12), 7.25)
    grow = np.zeros(int(3.0 * SR))
    SC3.chords(grow, [(0.0, 2.6, 41, (53, 60, 65))], 0.05)
    grow *= np.linspace(0.2, 1.4, len(grow))
    tr.music(SC3.edges(grow, 0.2, 0.4), 7.35)
    for k, m in enumerate((65, 69, 72, 77)):
        tr.music(tone(m, 1.0, "bell", 0.1 + 0.02 * k), (7.35, 7.95, 8.6, 9.2)[k])
    hold = clock(0.75)
    tr.music(tone(62, 0.75, "tri", 0.1, a=0.1, s=0.9, r=0.2) * (0.6 + 0.4 * np.sin(2 * np.pi * 8 * hold)), 11.3)
    warm = np.zeros(int(2.0 * SR))
    SC3.chords(warm, [(0.0, 1.4, 41, (60, 65, 69, 72))], 0.04)
    tr.music(SC3.edges(warm, 0.2, 0.3)[:int((sec - 13.05) * SR)], 13.05)
    for m, vol in ((77, 0.12), (72, 0.08), (69, 0.08)):
        tr.music(tone(m, 1.2, "bell", vol), 13.05)
    return tr


# ------------------------------------------------------------------ ПРИЁМЫ ПЕРВОЙ И ВТОРОЙ ЧАСТЕЙ
def vary(sig, rate):
    """Плёнка с переменной скоростью: rate — скорость на каждый отсчёт выхода (1 — как записано, 0 — стоит)."""
    where = np.concatenate([[0.0], np.cumsum(rate[:-1])])
    return np.interp(where, np.arange(len(sig)), sig, right=0.0)


def burrows_air(sec, seed=251):
    """Вечные норы первой части: гул под камнем и редкие капли где-то в глубине."""
    out = SC3.wide(lambda s: SC3.edges(SC3.under(SC3.noise(sec, s), 300), 0.05, 0.05), seed, sec) * 0.05
    rng = np.random.default_rng(seed)
    at = rng.uniform(0.4, 1.2)
    while at < sec - 0.3:
        SC3.put(out, SC3.pan(SC3.drip(rng.uniform(900, 1700), rng.uniform(0.05, 0.1)), rng.uniform(-0.8, 0.8)), at)
        at += rng.uniform(1.2, 2.6)
    return SC3.echo(out, "hall", 0.25)


def desert_wind(sec, seed=271):
    """Пустыня второй части: ветер над барханами и шорох песка."""
    wind = SC3.wide(lambda s: SC3.breeze(sec, s), seed, sec) * 0.4
    sand = SC3.wide(lambda s: SC3.band(SC3.noise(sec, s), 2500, 7000) * (0.3 + 0.7 * SC3.wander(sec, 0.8, s + 7)), seed + 4, sec)
    return wind + sand * 0.04


def crickets(sec, seed=261, vol=0.03):
    """Звёздный вечер в пустыне: редкие сверчки вдалеке."""
    rng = np.random.default_rng(seed)
    out = np.zeros((int((sec + 0.5) * SR), 2))
    at = rng.uniform(0.2, 0.8)
    while at < sec - 0.4:
        f, side = rng.uniform(4200, 5200), rng.uniform(-0.9, 0.9)
        t = clock(0.045)
        trill = np.sin(2 * np.pi * f * t) * np.sin(np.pi * t / 0.045) ** 2 * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 220 * t)))
        for k in range(int(rng.integers(2, 5))):
            SC3.put(out, SC3.pan(trill * vol, side), at + k * 0.07)
        at += rng.uniform(0.5, 1.4)
    return out


def stone_snore(vol=0.45, seed=0):
    """Храп каменного Мурлита: храп спящей звезды на кварту ниже — и гул камня под ним."""
    sig = resample_poly(snore(1.5, 1.0, seed), 4, 3)
    return summed(sig, rumble(len(sig) / SR, 0.25, 20 + seed)) * vol


def laser(sec, vol=0.025):
    """Точка от осколка красного кристалла: тонкий звон с дрожью."""
    t = clock(sec)
    whine = SC3.glide(3150 + 60 * np.sin(2 * np.pi * 5.5 * t)) * (0.75 + 0.25 * np.sin(2 * np.pi * 31 * t))
    return SC3.edges(whine, 0.04, 0.06) * vol


def wiggle(count, step, vol=0.1):
    """Котик виляет задом перед прыжком: тики всё выше и громче."""
    out = np.zeros(int((count * step + 0.3) * SR))
    for k in range(count):
        add(out, SC2.sfx_tick(vol * (0.6 + 0.4 * k / max(count - 1, 1)), 1300 + 160 * k), k * step)
    return out


def slap(vol=0.35):
    """Лапа по морде: один мягкий шлепок."""
    t = clock(0.12)
    fur = SC3.under(SC3.noise(0.12, 371), 1400) * np.exp(-t * 45) * 1.6
    body = SC3.glide(160 * np.exp(-t * 8) + 60) * np.exp(-t * 30) * 0.4
    return (fur + body) * vol


def gulp(vol=0.4):
    """Проглотил рыбку: «глоть» вниз и пузырёк."""
    t = clock(0.22)
    down = SC3.glide(520 * np.exp(-t * 7) + 140) * np.exp(-t * 14)
    return summed(down, bloop(0, 0.2)) * vol


def rainbow(sec, up=True, vol=0.05):
    """Радужный кот летит: колокольчики радугой вверх (туда) или вниз (обратно), ноты фа мажора."""
    notes = (72, 74, 76, 77, 79, 81, 84, 86, 88, 89, 91, 93, 96)
    return SC3.shimmer(notes if up else notes[::-1], sec / len(notes), vol)


def fish_flight(sec, vol=0.1):
    """Рыбка летит по дуге: свист вверх и вниз."""
    t = clock(sec)
    return SC3.glide(850 * (1 + 0.8 * np.sin(np.pi * t / sec))) * np.sin(np.pi * t / sec) * vol


def tube(up=True, vol=0.12):
    """Подзорная труба: колена со щелчками выезжают (up) или задвигаются."""
    out = np.zeros(int(0.6 * SR))
    for k in range(3):
        add(out, SC2.sfx_tick(vol, (1500, 1850, 2250)[k if up else 2 - k]), k * 0.07)
    add(out, fwip(vol * 0.6, 700, 1600, 0.2) if up else fwip(vol * 0.6, 1600, 600, 0.2), 0.0)
    return out


def geyser(sec, vol=0.5, seed=281):
    """Гейзер у колеса: струя бьёт вверх и шумит водой."""
    water = SC3.wide(lambda s: SC2.sfx_water(sec, 0.6, s), seed, sec)
    jet_noise = SC3.wide(lambda s: SC3.band(SC3.noise(sec, s), 300, 2400) * (0.7 + 0.3 * SC3.wander(sec, 9, s + 3)), seed + 2, sec)
    return SC3.edges(water + jet_noise * 0.35, 0.15, 0.6) * vol


def spokes(sec, vol=0.1):
    """Колесо второй части по ходу из сценария (SD.wheel_turn): скрип оси и щелчок защёлки на каждой из 12 спиц.
    Защёлка — между спицами: колесо, вставшее старшим наверх, не щёлкает, пока покачивается."""
    t = clock(sec)
    grid = np.arange(0, len(t) + 48, 48) / SR
    angle = np.interp(t, grid, [SD.wheel_turn(x) for x in grid])
    speed = np.abs(np.gradient(angle) * SR) / SD.SPIN["w0"]          # 1 — обычный ход
    out = np.zeros(len(t) + int(0.3 * SR))
    creak = SC3.band(SC3.noise(sec, 501), 160, 560) * (0.6 + 0.4 * SC3.glide(18 + 20 * np.clip(speed, 0, 3)))
    out[:len(t)] += creak * np.clip(speed, 0, 1.6) * 0.35
    marks = np.floor((angle - 15.0) / 30.0)
    for k in np.nonzero(np.diff(marks))[0]:
        add(out, SC2.sfx_tick(vol * min(1.0, 0.5 + 0.5 * speed[k]), (950, 1020, 980)[int(marks[k + 1]) % 3]), k / SR)
    return out


# ------------------------------------------------------------------ 7. «ЕЩЁ ПЯТЬ МИНУТОЧЕК»
def wake():
    """Норы: зёрнышко зажигает глаза Мурлита — гаснут, храп. Будит только рыбка: Радужный кот, хап — и снова сон."""
    tr = Track("wake")
    sec = tr.sec
    hatch, grab, home = 7.15, 8.15, 9.267
    take = home + 3.45
    tr.fx(burrows_air(sec + 1), 0)
    # Зёрнышко в нишу: глаза загораются.
    tr.fx(fwip(0.1, 700, 1100, 0.12), 0.5, side=0.05)
    tr.fx(plop(0.45), 0.92)
    tr.fx(SC3.shimmer((74, 77, 81, 86), 0.06, 0.07), 0.95)
    tr.fx(SC3.ember(1.8), 0.95, 0.55)
    tr.fx(fwip(0.06, 900, 1400, 0.08), 1.2, side=-0.4)
    tr.fx(fwip(0.06, 950, 1450, 0.08), 1.3, side=0.35)
    # «Ещё пять минуточек…» — гаснут; храп.
    tr.fx(fall(0.5, 900, 260, 0.1), 3.55)
    for k, at in enumerate((3.8, 5.0, home + 0.75)):
        tr.fx(stone_snore(0.45 - 0.03 * k, k), at)
    # «Подъём!» — Тим топает так, что сыплются камешки.
    tr.fx(summed(thud(0.5, 55, 4), rumble(0.6, 0.45, 6)), 4.2, side=-0.35)
    tr.fx(pebbles(5, 441, 0.6, 0.6), 4.25)
    tr.fx(thud(0.25, 70, 5), 4.5, side=-0.35)
    # «Кис-кис-кис… Рыбка!» — глаза открылись, Радужный кот за рыбкой и обратно в рот.
    tr.fx(summed(tone(91, 0.5, "bell", 0.05), SC3.drip(1900, 0.1)), 5.47, side=0.3)
    tr.fx(SC3.ember(1.4), 7.0, 0.5)
    tr.fx(SC3.shimmer((74, 77, 81, 86), 0.06, 0.07), 7.0)
    tr.fx(swell(0.3, 0.25), hatch - 0.3)
    tr.fx(SC2.sfx_whoosh(0.5, up=True, vol=0.3), hatch, side=0.1)
    tr.fx(rainbow(grab - hatch, True), hatch, side=0.2)
    tr.fx(summed(SC2.sfx_pop(0.35, 900), peek(1100, 0.25)), grab, side=0.3)
    tr.fx(rainbow(home - grab, False, 0.045), grab, side=0.15)
    tr.fx(SC2.sfx_whoosh(0.6, up=False, vol=0.25), home - 0.6)
    tr.fx(gulp(0.35), home)
    tr.fx(fall(0.45, 800, 280, 0.08), home + 0.08)
    # Зёрнышко — обратно в лапки.
    tr.fx(summed(fwip(0.12, 1100, 700, 0.15), SC3.drip(1500, 0.12)), take, side=0.05)
    tr.fx(plop(0.25, 1), take + 0.4, side=0.05)
    tr.fx(SC3.shimmer((84, 88, 91), 0.05, 0.04), take + 0.42, side=0.05)
    tr.lines(place={"wake_c1": ("hall", 0.45), "wake_c2": ("hall", 0.45)} | {key: ("hall", 0.08) for key in ("wake_z1", "wake_z2", "wake_t1", "wake_k1")},
             side={"wake_z1": 0.05, "wake_z2": 0.05, "wake_t1": -0.35, "wake_k1": 0.3})
    # Музыка: тема Вечных нор колокольчиками; погасли глаза — плёнка встала. Сон — низкая квинта,
    # Радужный кот — фа мажор, «Ням.» — снова стоп, в конце — тёплый аккорд.
    theme = SC2.section("return", 4.1)
    t = clock(4.1)
    rate = np.clip(np.where(t < 3.55, 1.0, 1.0 - (t - 3.55) / 0.5), 0.0, 1.0)
    tr.music(vary(theme, rate) * np.clip(rate / 0.35, 0, 1), 0.0, 0.85)
    sleep = np.zeros(int(3.0 * SR))
    SC3.chords(sleep, [(0.0, 2.9, 38, (50, 57))], 0.04)
    tr.music(SC3.edges(sleep, 0.4, 0.3)[:int(2.9 * SR)], 4.1)
    magic = np.zeros(int(2.6 * SR))
    SC3.chords(magic, [(0.0, 2.4, 41, (60, 65, 69))], 0.05)
    tr.music(SC3.edges(magic, 0.25, 0.1)[:int((home + 0.05 - 7.0) * SR)], 7.0)
    tr.music(tape_stop((65, 69, 72), 0.45, 0.1), home + 0.05)
    warm = np.zeros(int(3.6 * SR))
    SC3.chords(warm, [(0.0, 3.3, 41, (60, 65, 69, 72))], 0.04)
    tr.music(SC3.edges(warm, 0.4, 0.3)[:int((sec - 10.4) * SR)], 10.4)
    for m, vol in ((77, 0.1), (72, 0.07), (69, 0.07)):
        tr.music(tone(m, 1.2, "bell", vol), home + 1.3)
    return tr


# ------------------------------------------------------------------ 8. «КРАСНАЯ ТОЧКА»
def dot():
    """Норы: Зелёнчик не отдаёт зёрнышко — Кир светит точкой, прыжок, зёрнышко в нише. Потом точка достаётся и Киру."""
    tr = Track("dot")
    sec = tr.sec
    jump = 4.5
    tr.fx(burrows_air(sec + 1, 253), 0)
    # Осколок красного кристалла — и точка на полу.
    tr.fx(summed(SC3.shimmer((93, 98), 0.05, 0.04), blip(3200, 0.06)), 2.55, side=0.4)
    tr.fx(blip(3000, 0.05), 2.85)
    tr.fx(laser(jump + 0.38 - 2.85), 2.85, side=0.05)
    tr.fx(summed(tone(88, 0.15, "pluck", 0.08), fwip(0.06, 900, 1500, 0.08)), 3.25, side=-0.1)
    tr.fx(fwip(0.05, 600, 900, 0.1), 3.7, side=-0.1)
    tr.fx(wiggle(6, 0.08), 4.0, side=-0.1)
    # Прыг! — зёрнышко летит в нишу, глаза Мурлита горят.
    tr.fx(summed(SC2.sfx_whoosh(0.35, up=True, vol=0.3), fwip(0.18, 900, 1700, 0.12)), jump, side=-0.1)
    tr.fx(summed(thud(0.35, 65, 6), SC2.sfx_puff(0.25, 55)), jump + 0.38, side=-0.15)
    tr.fx(plop(0.45, 2), jump + 0.42)
    tr.fx(rumble(0.5, 0.45, 7), jump + 0.42)
    tr.fx(SC3.ember(2.0), jump + 0.45, 0.55)
    tr.fx(SC3.shimmer((74, 77, 81, 86), 0.06, 0.08), jump + 0.45)
    tr.fx(fwip(0.06, 900, 1400, 0.08), jump + 0.7, side=0.2)
    tr.fx(scratch(0.25), jump + 0.95, side=-0.1)
    tr.fx(fwip(0.05, 600, 900, 0.1), jump + 1.6, side=-0.1)
    # «Работает каждый раз.» — точка у его лап.
    tr.fx(blip(3000, 0.05), jump + 3.55, side=0.35)
    tr.fx(laser(sec - jump - 3.55), jump + 3.55, side=0.45)
    tr.fx(summed(tone(90, 0.15, "pluck", 0.07), fwip(0.06, 950, 1550, 0.08)), jump + 3.7, side=0.35)
    tr.fx(fwip(0.05, 600, 900, 0.1), jump + 4.1, side=0.4)
    tr.fx(wiggle(4, 0.08), jump + 4.3, side=0.4)
    tr.fx(summed(SC2.sfx_whoosh(0.35, up=True, vol=0.3), fwip(0.18, 900, 1700, 0.12)), jump + 4.65, side=0.4)
    tr.fx(slap(0.35), jump + 5.0, side=0.15)
    tr.fx(thud(0.3, 65, 7), jump + 5.1, side=0.55)
    tr.fx(SC2.sfx_whoosh(0.3, up=True, vol=0.22), jump + 5.12, side=0.6)
    tr.fx(thud(0.2, 65, 8), jump + 5.62, side=0.8)
    tr.lines(place={key: ("hall", 0.08) for key in ("dot_t1", "dot_z1", "dot_z2", "dot_k1")},
             side={"dot_t1": 0.2, "dot_z1": -0.1, "dot_z2": -0.1, "dot_k1": 0.35})
    # Музыка: тема Вечных нор; на цыпочках за точкой; глаза горят — фа мажор, «…Эй!» — стоп;
    # Кир доволен — «та-дам», и погоня под щипки.
    tr.music(SC3.edges(SC2.section("return", 2.85), 0.02, 0.3), 0.0, 0.85)
    for k, m in enumerate((62, 65, 62, 65, 67, 69, 70, 72)):
        tr.music(tone(m + 12, 0.14, "pluck", 0.1), 2.9 + k * 0.2, side=0.1)
    for k in range(6):
        tr.music(tone(50 + k, 0.08, "pluck", 0.08), 4.0 + k * 0.08, side=-0.1)
    lit = np.zeros(int(1.2 * SR))
    SC3.chords(lit, [(0.0, 1.0, 41, (65, 69, 72, 77))], 0.05)
    tr.music(SC3.edges(lit, 0.05, 0.15)[:int(0.55 * SR)], jump + 0.42)
    tr.music(tape_stop((65, 69, 72), 0.3, 0.1), jump + 0.95)
    for k, m in enumerate((72, 76, 79, 84)):
        tr.music(tone(m, 0.25, "pluck", 0.1), jump + 3.42 + k * 0.06, side=0.3)
    tr.music(SC3.edges(SC2.section("play", sec - jump - 3.55), 0.05, 0.3), jump + 3.55, 0.8)
    return tr


# ------------------------------------------------------------------ 9. «БЕЗ РЫБКИ НЕ КРУТИМ»
def wheel():
    """Пустыня: колесо крутят с песней, гейзер бьёт. Песня кончилась — колесо и музыка встали. За рыбку — потоп."""
    tr = Track("wheel")
    sec = tr.sec
    slow, stop, go = SD.SPIN["slow"], SD.SPIN["stop"], SD.SPIN["go"]
    fly, land = 6.6, 7.22
    tr.fx(desert_wind(sec + 1), 0)
    tr.fx(spokes(sec), 0)
    tr.fx(geyser(3.8, 0.45), -0.6)
    # Стоп: старший наверху, колесо покачивается.
    tr.fx(summed(SC2.sfx_hit(0.25), wobble(0.5, 0.06)), stop)
    # Рыбка — жалованье: прямо в рот. Сердечки.
    tr.fx(summed(tone(91, 0.5, "bell", 0.05), SC3.drip(1900, 0.1)), fly + 0.02, side=0.4)
    tr.fx(fish_flight(land - fly), fly, side=0.25)
    tr.fx(gulp(0.4), land)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.06), land + 0.02)
    tr.fx(purr(0.8, 0.3), land + 0.1)
    # «Другое дело!» — колесо летит, гейзер бьёт выше прежнего.
    tr.fx(SC2.sfx_whoosh(0.6, up=True, vol=0.35), go - 0.1)
    tr.fx(SC2.sfx_splash(0.7, 59), go + 0.3)
    tr.fx(geyser(sec - go + 1.0, 0.6, 283), go + 0.3)
    tr.fx(summed(SC2.sfx_splash(0.6, 61), rumble(0.6, 0.4, 9)), go + 0.5)
    tr.fx(SC2.sfx_splash(0.45, 62), go + 1.3, side=-0.3)
    tr.fx(SC2.sfx_splash(0.45, 63), go + 1.7, side=0.3)
    tr.lines(place={key: ("air", 0.2) for key in ("wheel_w1", "wheel_w2", "wheel_w3")} | {key: ("air", 0.08) for key in ("wheel_b1", "wheel_b2")})
    # Музыка: глава «Колесо»; колесо встаёт — плёнка вместе с ним (скорость плёнки — скорость колеса).
    # Ждут — низкий ре минор; «Не крутим!» — фагот; за рыбку — «Потоп» разгоняется с колесом.
    turning = SC2.section("spin", stop + 0.1)
    t = clock(stop + 0.1)
    rate = np.clip(np.where(t < slow, 1.0, 1.0 - (t - slow) / (stop - slow)), 0.0, 1.0)
    tr.music(vary(turning, rate) * np.clip(rate / 0.3, 0, 1), 0.0, 0.85)
    wait = np.zeros(int(3.0 * SR))
    SC3.chords(wait, [(0.0, 2.8, 38, (50, 57, 62))], 0.03)
    tr.music(SC3.edges(wait, 0.5, 0.3)[:int((6.45 - 3.7) * SR)], 3.7)
    tr.music(SC3.reed(50, 0.18, 0.1), 6.33)
    tr.music(SC3.reed(45, 0.3, 0.1), 6.5)
    for k, m in enumerate((77, 81, 84)):
        tr.music(tone(m, 0.9, "bell", 0.07), land + 0.05 + k * 0.08)
    rush = SC2.section("rush", sec - go + 0.2)
    t = clock(sec - go + 0.2)
    tr.music(vary(rush, np.clip(t / SD.SPIN["ramp"], 0, 1)), go, 0.85)
    tr.music(SC2.crash(0.3), go + SD.SPIN["ramp"])
    return tr


# ------------------------------------------------------------------ 10. «ПОДЗОРНАЯ ТРУБА»
def scope():
    """Звёздный вечер в пустыне: Смотритель ищет пыхтунов в трубу за барханами. Лицо во всю трубу. Они — рядом."""
    tr = Track("scope")
    sec = tr.sec
    pov, peek_at, back = 1.5, 4.45, 5.9
    tr.fx(desert_wind(sec + 1, 273), 0)
    tr.fx(crickets(sec), 0)
    tr.fx(summed(tube(True), SC2.sfx_whoosh(0.3, up=True, vol=0.15)), pov - 0.05)
    tr.fx(sting(0.45), peek_at)
    tr.fx(SC2.sfx_pop(0.2, 700), back)
    tr.fx(peek(1500, 0.22), back + 0.2, side=0.35)
    tr.fx(blip(2600, 0.06), 7.15, side=-0.2)
    tr.fx(blip(2900, 0.06), 7.45, side=-0.2)
    tr.fx(tube(False), 7.65, side=-0.2)
    tr.fx(fwip(0.22), 9.15, side=0.25)
    tr.fx(summed(fwip(0.2, 1500, 380), squeak(0.08)), 9.25, side=0.35)
    tr.fx(tube(True), 9.6, side=-0.2)
    tr.lines(place={"scope_c1": ("hall", 0.35), "scope_c2": ("hall", 0.35), "scope_p1": ("air", 0.1), "scope_u1": ("air", 0.1)},
             side={"scope_c1": -0.15, "scope_c2": -0.2, "scope_p1": 0.0, "scope_u1": 0.35})
    # Музыка второй части: глава «Смотритель», пока он ищет; лицо — удар; рядом — щипки «Пыхтунов».
    tr.music(SC3.edges(SC2.section("watch", peek_at), 0.02, 0.05), 0.0, 0.85)
    tr.music(SC3.edges(SC2.section("puffers", 9.6 - back), 0.3, 0.3), back + 0.05, 0.7)
    tr.music(tone(84, 1.0, "bell", 0.08), 9.65)
    tr.music(tone(79, 1.0, "bell", 0.05), 9.73)
    return tr


def _say_sig(self, sig, at, side, db, pan_to):
    """Спетая реплика (уже готовый моно-кусок) на голосовую дорожку: громкость db, сторона pan_to, эхо стены лиц."""
    dry = SC3.level(sig, db) if np.abs(sig).max() > 0 else sig
    wet = SC3.edges(SC3.echo(SC3.pan(np.concatenate([dry, np.zeros(int(2.2 * SR))]), pan_to), "faces", 0.3), 0.001, 0.7)
    SC3.put(self.parts["voice"], wet, at)


Track.say_sig = _say_sig
SHORTS = {"paw": paw, "odd": odd, "sage": sage, "race": race, "name": name, "seed": seed,
          "wake": wake, "dot": dot, "wheel": wheel, "scope": scope}


# ------------------------------------------------------------------ СВЕДЕНИЕ
VOLUME = {"voice": 1.25, "music": 0.6, "fx": 0.6}
DUCK = {"music": 0.5, "fx": 0.25}


def balance(parts):
    """Под голосом музыка и шумы тише (как в третьей части)."""
    hop = SR // 100
    voice = parts["voice"]
    env = np.abs(voice[:len(voice) // hop * hop]).max(axis=1).reshape(-1, hop).max(axis=1)
    speaking = gaussian_filter1d(maximum_filter1d(np.clip(env / 0.05, 0, 1), 25), 9)
    speaking = np.interp(np.arange(len(voice)) / hop, np.arange(len(speaking)), speaking)[:, None]
    return {name: parts[name] * VOLUME[name] * (1 - DUCK.get(name, 0) * speaking) for name in VOLUME}


def loudness(sig):
    """Интегральная громкость (LUFS) и истинный пик (dBTP) — как их меряет ffmpeg (EBU R128)."""
    raw = np.ascontiguousarray(np.clip(sig, -1, 1), dtype="<f4").tobytes()
    run = subprocess.run([str(ENV.FFMPEG), "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-",
                          "-af", "ebur128=peak=true", "-f", "null", "-"], input=raw, capture_output=True, check=True)
    report = run.stderr.decode("utf-8", "replace")
    summary = report[report.rfind("Summary:"):]
    integrated = float(re.search(r"I:\s+(-?[\d.]+) LUFS", summary).group(1))
    peak = re.search(r"Peak:\s+(-?[\d.]+|-inf) dBFS", summary).group(1)
    return integrated, float(peak) if peak != "-inf" else -99.0


def limit(sig, ceiling_db=CEILING):
    """Пики выше потолка (по четырёхкратной передискретизации) — вниз мягкой огибающей."""
    ceiling = 10 ** (ceiling_db / 20)
    for _round in range(4):
        fine = np.abs(resample_poly(sig, 4, 1, axis=0)).max(axis=1)
        need = np.minimum(1.0, ceiling / np.maximum(fine, 1e-9))
        need = need[:len(sig) * 4].reshape(-1, 4).min(axis=1)
        if need.min() > 0.999:
            break
        hold = minimum_filter1d(need, int(0.012 * SR))
        gain = np.minimum(gaussian_filter1d(hold, 0.003 * SR), 1.0)
        sig = sig * gain[:, None]
    return sig


def build(code, seconds=None):
    """Звук ролика: стерео 48 кГц ровно на seconds, −15 LUFS, истинный пик ниже −1 dBTP. И отчёт по дорожкам."""
    tr = SHORTS[code]()
    seconds = seconds or tr.sec
    size = int(round(seconds * SR))
    layers = {name: sig[:size] for name, sig in balance(tr.parts).items()}
    layers["music"] = layers["music"] * np.clip((seconds - np.arange(size) / SR) / 0.35, 0, 1)[:, None]
    out = sum(layers.values())
    out = SC3.edges(out, 0.01, 0.05)
    first, _peak = loudness(out)
    out = limit(out * 10 ** ((TARGET - first) / 20))
    final, peak = loudness(out)
    if abs(final - TARGET) > 0.4:
        out = limit(out * 10 ** ((TARGET - final) / 20))
        final, peak = loudness(out)
    gain = 10 ** ((TARGET - first) / 20)
    report = {name: round(20 * math.log10(np.sqrt((sig ** 2).mean()) * gain + 1e-9), 1) for name, sig in layers.items()}
    return out, {"lufs": final, "true_peak": peak, "rms": report, "said": tr.said, "seconds": seconds}


def main(codes):
    folder = D3.ROOT / ".work" / "star-shorts" / "sound"
    for code in (list(SHORTS) if codes == ["all"] else codes):
        out, facts = build(code)
        SC3.save(out, folder / f"{code}.wav")
        print(f"{code}: {facts['lufs']:.1f} LUFS, пик {facts['true_peak']:.1f} dBTP, дорожки {facts['rms']}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:] or ["all"])
