"""Музыка «Звёздного зёрнышка 2» — свой синтез на numpy (без лицензий), «на наш лад».

Референс («Distend», музыка Saboteur) разобран по звуку: ля минор, около 83 уд/мин, бас
пульсирует шестнадцатыми с прыжками на октаву, над ним — долгие ноты синтезатора с квартой
и секундой вместо терции, барабанов почти нет. Отсюда взяты только приёмы: пульс баса,
долгие ноты, медленный ход. Ноты свои: тональность и тема — из первой части сказки
(ре минор «Вечных нор», tools/video/resort_music.py STAR_MELODY), на воде музыка уходит в
фа мажор полёта Зелёнчика. 80 уд/мин: доля 0,75 с — 45 кадров монтажа, такт 3 с.

Функции те же, что у kosmo_score.py: их зовёт движок монтажа kosmo_motion.py.
"""
import numpy as np
from scipy.signal import butter, sosfilt

from kosmo_score import (SR, add, crash, hat, kick, noise, sfx_count, sfx_ding, sfx_hit, sfx_pop, sfx_roll,  # noqa: F401
                         sfx_tick, sfx_whoosh, tone)

BPM = 80
BEAT = 60.0 / BPM
BAR = BEAT * 4

# Ре минор: Dm — Dm — B♭ — C | Dm — Dm — B♭ — A. Корень (бас) и ноты долгого аккорда без терции.
MINOR = [(38, [62, 64, 69]), (38, [62, 64, 69]), (34, [58, 60, 65]), (36, [60, 62, 67]),
         (38, [62, 64, 69]), (38, [62, 65, 69]), (34, [58, 62, 65]), (33, [57, 61, 64])]
# Фа мажор полёта: F — C — Dm — B♭ | F — C — B♭ — C.
MAJOR = [(41, [65, 67, 72]), (36, [60, 64, 67]), (38, [62, 65, 69]), (34, [58, 62, 65]),
         (41, [65, 69, 72]), (36, [60, 64, 67]), (34, [58, 62, 65]), (36, [60, 64, 67])]
# Тема Вечных нор (первая часть), растянутая вдвое: [нота, долей]; None — пауза.
THEME_MINOR = [[(74, 3), (77, 1)], [(76, 2), (74, 2)], [(74, 2), (70, 2)], [(69, 4)],
               [(72, 2), (69, 1), (72, 1)], [(77, 2), (76, 2)], [(74, 2), (77, 2)], [(76, 2), (73, 2)]]
# Тема полёта Зелёнчика (первая часть), тоже долгими нотами.
THEME_MAJOR = [[(77, 2), (81, 2)], [(84, 2), (79, 2)], [(81, 2), (77, 2)], [(74, 3), (77, 1)],
               [(77, 1), (81, 1), (84, 2)], [(79, 2), (76, 2)], [(82, 2), (81, 2)], [(79, 3), (None, 1)]]

# Аранжировка глав: pulse — пульс баса шестнадцатыми (0…1), lead — долгая тема, bell — её отзвук
# колокольчиками, arp — щипки, pad — долгие аккорды, drums — "", "heart" (бочка на долю), "tick".
STYLES = {
    "hook":     dict(mode="minor", pulse=0.9, lead=0.0, bell=0.0, arp=0.0, pad=0.6, drums="heart", vol=0.9, riser=True),
    "return":   dict(mode="minor", pulse=0.0, lead=0.0, bell=0.9, arp=0.0, pad=1.0, drums="", vol=0.7),
    "watch":    dict(mode="minor", pulse=0.45, lead=0.0, bell=0.5, arp=0.0, pad=0.9, drums="", vol=0.72),
    "puffers":  dict(mode="minor", pulse=0.5, lead=0.0, bell=0.0, arp=0.9, pad=0.6, drums="tick", vol=0.75),
    "distend":  dict(mode="minor", pulse=0.8, lead=0.7, bell=0.0, arp=0.6, pad=0.7, drums="tick", vol=0.85),
    "decree":   dict(mode="minor", pulse=0.7, lead=0.0, bell=0.0, arp=0.0, pad=1.0, drums="", vol=0.7, low=True),
    "wheel":    dict(mode="minor", pulse=1.0, lead=0.0, bell=0.0, arp=0.5, pad=0.5, drums="heart", vol=0.9, riser=True),
    "flood":    dict(mode="major", pulse=1.0, lead=1.0, bell=0.0, arp=0.8, pad=0.8, drums="heart", vol=0.95, crash=True),
    "murluga":  dict(mode="major", pulse=0.35, lead=0.0, bell=1.0, arp=0.9, pad=0.9, drums="", vol=0.75),
    "epilogue": dict(mode="major", pulse=0.0, lead=0.0, bell=0.8, arp=0.0, pad=1.0, drums="", vol=0.65),
    "outro":    dict(mode="major", pulse=0.5, lead=0.8, bell=0.8, arp=0.7, pad=0.9, drums="tick", vol=0.75, final=True),
}
# Движок берёт стили из глав других роликов по умолчанию: незнакомый — как «watch».
FALLBACK = "watch"


def _bass_note(m, dur, vol):
    """Нота пульса: треугольник с примесью квадрата, быстрый спад — «секвенсор»."""
    n = max(1, int(dur * SR))
    t = np.arange(n) / SR
    ph = 2 * np.pi * (440.0 * 2.0 ** ((m - 69) / 12.0)) * t
    w = 2.0 / np.pi * np.arcsin(np.sin(ph)) * 0.75 + np.sign(np.sin(ph)) * 0.25
    return w * np.exp(-t * 11.0) * vol


def section(style, dur, bar0=0):
    """Одна глава: dur секунд; bar0 — номер такта от начала ролика (гармония идёт дальше)."""
    st = STYLES.get(style) or STYLES[FALLBACK]
    n = int(dur * SR) + SR * 3
    low = np.zeros(n)
    mid = np.zeros(n)
    top = np.zeros(n)
    drm = np.zeros(n)
    chords = MAJOR if st["mode"] == "major" else MINOR
    theme = THEME_MAJOR if st["mode"] == "major" else THEME_MINOR
    bars = int(np.ceil(dur / BAR)) + 1
    six = BEAT / 4
    for b in range(bars):
        t0 = b * BAR
        if t0 >= dur + 0.01:
            break
        k = (bar0 + b) % 8
        root, chord = chords[k]
        last = st.get("final") and t0 + BAR >= dur - 0.01
        if last:
            root, chord = chords[0]
        # Пульс баса: шестнадцатые, на каждой третьей — прыжок на октаву (как в референсе).
        if st["pulse"] > 0 and not last:
            for q in range(16):
                jump = 12 if q % 4 == 2 else (7 if q == 15 else 0)
                accent = 1.0 if q % 4 == 0 else 0.62
                add(low, _bass_note(root + jump - (12 if st.get("low") else 0), six * 0.95, 0.30 * st["pulse"] * accent),
                    t0 + q * six)
        elif st["pad"] > 0:
            add(low, tone(root, BAR * 0.98, "tri", 0.2 * st["pad"], a=0.05, s=0.85, r=0.3), t0)
        # Долгие аккорды: кварта и секунда вместо терции — «открытый» звук.
        if st["pad"] > 0:
            for m in chord:
                add(mid, tone(m, BAR * 1.04, "pad", 0.05 * st["pad"]), t0)
        # Щипки: аккорд вверх восьмыми.
        if st["arp"] > 0 and not last:
            seq = [chord[0], chord[1], chord[2], chord[1] + 12, chord[2], chord[1], chord[0] + 12, chord[1]]
            for q in range(8):
                add(mid, tone(seq[q] + 12, BEAT * 0.45, "pluck", 0.075 * st["arp"]), t0 + q * BEAT / 2)
        # Тема: долгие ноты (квадрат с вибрато) и колокольчики.
        if last:
            for m, v in ((77, 0.22), (72, 0.13), (65, 0.13)):
                add(top, tone(m, BAR * 1.6, "bell", v), t0)
        else:
            at = t0
            for m, beats in theme[k]:
                length = beats * BEAT
                if m is not None:
                    if st["lead"] > 0:
                        add(top, tone(m, length * 0.96, "square", 0.07 * st["lead"], vib=0.007, a=0.03, d=0.2, s=0.7, r=0.18), at)
                    if st["bell"] > 0:
                        add(top, tone(m + (0 if st["lead"] > 0 else 12), length * 1.6, "bell", 0.11 * st["bell"]), at)
                at += length
        # Барабаны: «сердце» — бочка на каждую долю; «tick» — тихие хэты восьмыми.
        if st["drums"] and not last:
            for q in range(4):
                if st["drums"] == "heart":
                    add(drm, kick(0.7 if q % 2 == 0 else 0.45), t0 + q * BEAT)
                for h in range(2):
                    add(drm, hat(0.09 if h else 0.06, seed=b * 9 + q * 3 + h), t0 + q * BEAT + h * BEAT / 2)
        if b == 0 and st.get("crash"):
            add(drm, crash(0.3), t0)
    if st.get("riser"):
        nr = int(dur * SR)
        tt = np.arange(nr) / SR
        sos = butter(2, 2500, btype="high", fs=SR, output="sos")
        add(drm, sosfilt(sos, noise(nr, 7)) * (tt / max(dur, 0.1)) ** 2.5 * 0.22, 0)
    mix = low + mid + top + drm
    lp = butter(2, 5200, btype="low", fs=SR, output="sos")
    mix = sosfilt(lp, mix) * st["vol"]
    m = int(dur * SR)
    if st.get("final") or style == "epilogue":
        return mix[:m + 2 * SR]
    out = mix[:m].copy()
    tail = int(0.05 * SR)
    out[-tail:] *= np.linspace(1, 0, tail)
    return out


def score(sections, total):
    """sections: [(начало, конец, стиль)]. Гармония идёт без сброса через главы (номер такта)."""
    buf = np.zeros(int((total + 3) * SR))
    bar_no = 0
    for t0, t1, style in sections:
        if style is None:
            continue
        add(buf, section(style, t1 - t0, bar0=bar_no), t0)
        bar_no += int(round((t1 - t0) / BAR))
    buf = buf[:int(total * SR)]
    return np.stack([buf, buf], axis=1)


def sfx_inflate(dur=3.2, vol=0.4):
    """Надувание: шипение воздуха с подъёмом тона и «скрип» шарика по ступенькам."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    air = noise(n, 31)
    out = np.zeros(n)
    steps = 20
    for k in range(steps):
        a, b = int(k * n / steps), int((k + 1) * n / steps)
        f = 700 + 2600 * (k / steps)
        sos = butter(2, [f * 0.7, f * 1.3], btype="band", fs=SR, output="sos")
        out[a:b] = sosfilt(sos, air[max(0, a - 1500):b])[-(b - a):]
    squeak = np.sin(2 * np.pi * np.cumsum(220 + 380 * (t / dur) ** 1.5) / SR) * 0.25 * (0.5 + 0.5 * np.sin(2 * np.pi * 7 * t))
    envelope = np.clip(t / 0.15, 0, 1) * np.clip((dur - t) / 0.2, 0, 1)
    return (out * 1.6 + squeak) * envelope * vol


def sfx_water(dur=6.0, vol=0.4, seed=41):
    """Шум воды: гейзер и потоп — широкий шум с медленным дыханием."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    sos = butter(2, [350, 4200], btype="band", fs=SR, output="sos")
    body = sosfilt(sos, noise(n, seed))
    swell = 0.7 + 0.3 * np.sin(2 * np.pi * 0.45 * t + 1.0)
    envelope = np.clip(t / 0.5, 0, 1) * np.clip((dur - t) / 1.2, 0, 1)
    return body * swell * envelope * vol


def sfx_splash(vol=0.5, seed=43):
    """Всплеск: короткий шум с быстрым спадом и низким ударом."""
    n = int(0.7 * SR)
    t = np.arange(n) / SR
    sos = butter(2, [500, 5000], btype="band", fs=SR, output="sos")
    body = sosfilt(sos, noise(n, seed)) * np.exp(-t * 6.5)
    thump = np.sin(2 * np.pi * np.cumsum(70 + 60 * np.exp(-t * 20)) / SR) * np.exp(-t * 12) * 0.6
    return (body + thump) * vol


def sfx_puff(vol=0.3, seed=47):
    """«Пых»: короткий выдох."""
    n = int(0.22 * SR)
    t = np.arange(n) / SR
    sos = butter(2, [900, 3800], btype="band", fs=SR, output="sos")
    return sosfilt(sos, noise(n, seed)) * np.sin(np.pi * np.clip(t / 0.22, 0, 1)) ** 2 * vol
