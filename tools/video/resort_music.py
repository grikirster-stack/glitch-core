"""Фоновая музыка роликов: чиптюн, синтез на numpy (свой, без лицензий).

    python tools/video/resort_music.py videos/ski-resort/voice/music.wav 116          # курорт
    python tools/video/resort_music.py videos/worm-hunt/voice/music.wav 100 cave      # подземелье
    python tools/video/resort_music.py videos/star-seed/voice/star.wav 80 star        # Вечные норы
    python tools/video/resort_music.py videos/star-seed/voice/fly.wav 80 fly          # пробуждение и полёт

C — Am — F — G | C — Em — F — G, 132 уд/мин: квадратная мелодия, треугольный бас,
арпеджио, бочка, шум-малый, хэты и бубенцы на слабые доли; ФНЧ 5 кГц.
"""
import sys

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

SR = 44100
BPM = 132
CHORDS = [[60, 64, 67], [57, 60, 64], [53, 57, 60], [55, 59, 62], [60, 64, 67], [52, 55, 59], [53, 57, 60], [55, 59, 62]]
MELODY = [
    [72, None, 76, 79, 76, None, 72, 74],
    [76, 74, 72, None, 69, 72, 76, None],
    [77, None, 76, 74, 72, None, 69, 72],
    [74, 76, 74, 71, 67, None, 71, 74],
    [72, 76, 79, 84, 79, 76, 72, 76],
    [79, None, 76, 74, 71, 74, 76, None],
    [77, 81, 84, 81, 77, 76, 74, 72],
    [74, None, 79, 77, 76, 74, 72, None],
]


# Подземелье: ля минор, медленнее, загадочно — Am — F — C — E (червь шуршит).
CAVE_CHORDS = [[57, 60, 64], [53, 57, 60], [48, 52, 55], [52, 56, 59], [57, 60, 64], [53, 57, 60], [50, 53, 57], [52, 56, 59]]
CAVE_MELODY = [
    [69, None, 72, None, 76, 74, 72, None],
    [69, None, 65, None, 69, 72, 69, None],
    [67, None, 64, 67, 72, None, 71, 72],
    [71, None, 68, None, 64, None, 68, 71],
    [69, 72, 76, None, 81, None, 79, 76],
    [77, None, 76, 74, 72, None, 69, None],
    [74, None, 77, 76, 74, None, 72, 74],
    [76, None, 71, None, 68, 71, 64, None],
]


# «Звёздное зёрнышко»: ре минор, медленно и таинственно — Вечные норы и спящий Мурлит.
STAR_CHORDS = [[50, 53, 57], [46, 50, 53], [53, 57, 60], [48, 52, 55], [55, 58, 62], [46, 50, 53], [53, 57, 60], [57, 61, 64]]
STAR_MELODY = [
    [74, None, None, 77, 76, None, 74, None],
    [74, None, 70, None, 69, None, None, None],
    [72, None, 69, 72, 77, None, 76, None],
    [76, None, 72, None, 67, None, None, None],
    [74, None, 79, None, 77, 74, 70, None],
    [74, None, 77, 74, 70, None, None, None],
    [72, 74, 77, None, 81, None, 77, None],
    [76, None, 73, None, 69, None, None, None],
]
# Пробуждение и полёт: фа мажор, светло — F — C — Dm — B♭ | F — C — B♭ — C.
FLY_CHORDS = [[53, 57, 60], [48, 52, 55], [50, 53, 57], [46, 50, 53], [53, 57, 60], [48, 52, 55], [46, 50, 53], [48, 52, 55]]
FLY_MELODY = [
    [77, None, 81, 84, 81, None, 77, 79],
    [81, 79, 76, None, 72, 76, 79, None],
    [81, None, 77, 74, 77, None, 81, 84],
    [82, None, 81, 77, 74, None, 77, None],
    [77, 81, 84, 89, 84, 81, 77, 81],
    [84, None, 79, 76, 72, 76, 79, None],
    [82, 86, 89, 86, 82, 81, 77, 74],
    [76, None, 79, 77, 76, 74, 72, None],
]


def freq(n):
    return 440.0 * 2 ** ((n - 69) / 12)


def env(n, a=0.005, d=0.08, s=0.6, r=0.05):
    e = np.ones(n) * s
    ai, di, ri = int(a * SR), int(d * SR), int(r * SR)
    if ai:
        e[:ai] = np.linspace(0, 1, ai, endpoint=False)
    m = max(0, min(di, n - ai))
    if m:
        e[ai:ai + m] = np.linspace(1, s, di, endpoint=False)[:m]
    if ri and n > ri:
        e[-ri:] *= np.linspace(1, 0, ri)
    return e


def square(f, n, duty=0.5):
    t = np.arange(n) / SR
    return np.where((t * f) % 1.0 < duty, 1.0, -1.0)


def tri(f, n):
    t = np.arange(n) / SR
    return 2 * np.abs(2 * ((t * f) % 1.0) - 1) - 1


def bar(i, rng, chords=None, melody=None, bpm=None, bells=True):
    chords = chords or CHORDS
    melody = melody or MELODY
    bar_n = int(4 * 60.0 / (bpm or BPM) * SR)
    out = np.zeros(bar_n)
    ch = chords[i % 8]
    q, eighth, six = bar_n // 4, bar_n // 8, bar_n // 16
    for b in range(4):
        out[b * q:(b + 1) * q] += 0.32 * tri(freq(ch[0] - 12 if b % 2 == 0 else ch[0]), q) * env(q, d=0.15, s=0.5, r=0.03)
    for k in range(16):
        out[k * six:(k + 1) * six] += 0.07 * square(freq(ch[k % 3] + 12), six, 0.25) * env(six, d=0.04, s=0.3, r=0.01)
    for k, m in enumerate(melody[i % 8]):
        if m is not None:
            out[k * eighth:(k + 1) * eighth] += 0.13 * square(freq(m), eighth) * env(eighth, d=0.06, s=0.55, r=0.02)
    for b in range(4):
        if b % 2 == 0:
            n = int(0.12 * SR)
            t = np.arange(n) / SR
            f = 120 * np.exp(-t * 25) + 45
            out[b * q:b * q + n] += 0.45 * np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 18)
        else:
            n = int(0.1 * SR)
            t = np.arange(n) / SR
            out[b * q:b * q + n] += 0.16 * rng.uniform(-1, 1, n) * np.exp(-t * 30)
    for k in range(8):
        n = int(0.03 * SR)
        t = np.arange(n) / SR
        out[k * eighth:k * eighth + n] += 0.035 * rng.uniform(-1, 1, n) * np.exp(-t * 120)
    for k in range(1, 16, 2):
        if not bells:
            break
        n = int(0.06 * SR)
        t = np.arange(n) / SR
        bell = sum(np.sin(2 * np.pi * f * t) for f in (2637, 3520, 4186)) / 3
        out[k * six:k * six + n] += 0.05 * (bell + 0.5 * rng.uniform(-1, 1, n)) * np.exp(-t * 45)
    return out


def main(path, seconds, mood="snow"):
    rng = np.random.default_rng(7)
    if mood == "cave":
        loop = np.concatenate([bar(i, rng, CAVE_CHORDS, CAVE_MELODY, 104, False) for i in range(8)])
    elif mood == "star":
        loop = np.concatenate([bar(i, rng, STAR_CHORDS, STAR_MELODY, 84, True) for i in range(8)])
    elif mood == "fly":
        loop = np.concatenate([bar(i, rng, FLY_CHORDS, FLY_MELODY, 120, True) for i in range(8)])
    else:
        loop = np.concatenate([bar(i, rng) for i in range(8)])
    track = np.tile(loop, int(np.ceil(seconds * SR / len(loop))))[:int(seconds * SR)]
    track[:SR] *= np.linspace(0, 1, SR)
    track[-3 * SR:] *= np.linspace(1, 0, 3 * SR)
    sos = butter(4, 5000, "low", fs=SR, output="sos")
    d = int(0.012 * SR)
    st = np.stack([track, np.concatenate([np.zeros(d), track[:-d]])], axis=1)
    st = np.stack([sosfilt(sos, st[:, 0]), sosfilt(sos, st[:, 1])], axis=1)
    st = st / np.max(np.abs(st)) * 0.8
    wavfile.write(path, SR, (st * 32767).astype(np.int16))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "music.wav", float(sys.argv[2]) if len(sys.argv) > 2 else 116.0,
         sys.argv[3] if len(sys.argv) > 3 else "snow")
