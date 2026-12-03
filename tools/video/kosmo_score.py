"""Музыка и звуки перемонтажа «24 часа на Космосклоне» — свой синтез на numpy (без лицензий).

Одна тема на весь ролик (фа мажор, 120 уд/мин: доля 0,5 с, такт 2 с), но в каждой главе
своя аранжировка: утро — колокольчики, спуск — полный грув, канатка — воздушные пэды без
барабанов, трамплины — грув со стопами, обед — тихо и тепло, гонка — быстрые хэты и бас
шестнадцатыми, вечеринка — музыка уступает маршу игры, отбой — колыбельная с замедлением.
Звуки (whoosh, прокрутка цифр, «поп» букв, удар, «динь») — тоже синтез.

Функции зовёт kosmo_motion.py: score(sections, total) и sfx_*(…).
"""
import numpy as np
from scipy.signal import butter, sosfilt

SR = 48000
BPM = 120
BEAT = 60.0 / BPM
BAR = BEAT * 4

# F — C — Dm — B♭ | F — C — B♭ — C (тоники аккордов и трезвучия, MIDI).
CHORDS_A = [[53, 57, 60], [48, 52, 55], [50, 53, 57], [46, 50, 53]]
CHORDS_B = [[53, 57, 60], [48, 52, 55], [46, 50, 53], [48, 52, 55]]
# Тема: восьмые, None — пауза, 0 — продлить ноту.
THEME = [
    [69, 72, 77, 72, 69, None, 67, 69],
    [67, 72, 76, 72, 67, None, 64, 67],
    [65, 69, 74, 69, 65, None, 64, 65],
    [62, 65, 70, 74, 72, 0, 0, None],
]
THEME_B = [
    [77, 0, 76, 74, 72, 0, 69, 72],
    [76, 0, 74, 72, 67, 0, 72, 76],
    [74, 0, 72, 70, 65, 0, 70, 74],
    [72, 0, 74, 76, 77, 0, 0, None],
]

# Аранжировка глав: какие партии играют и громкость.
STYLES = {
    "hook":    dict(lead=False, bell=False, arp=True, bass="stab", pad=False, drums="full", vol=0.9, riser=True),
    "morning": dict(lead=False, bell=True, arp=True, bass="long", pad=True, drums="light", vol=0.75),
    "descent": dict(lead=True, bell=False, arp=True, bass="eighth", pad=False, drums="full", vol=0.85),
    "gondola": dict(lead=False, bell=True, arp=True, bass="long", pad=True, drums="none", vol=0.7),
    "jumps":   dict(lead=True, bell=False, arp=True, bass="eighth", pad=False, drums="full", vol=0.85),
    "lunch":   dict(lead=False, bell=True, arp=False, bass="long", pad=True, drums="none", vol=0.6),
    "race":    dict(lead=True, bell=False, arp=True, bass="sixteenth", pad=False, drums="fast", vol=0.95,
                    theme_b=True),
    "party":   dict(lead=False, bell=False, arp=False, bass="long", pad=True, drums="none", vol=0.35),
    "night":   dict(lead=False, bell=True, arp=False, bass="long", pad=True, drums="none", vol=0.65, slow=True),
    "outro":   dict(lead=True, bell=True, arp=True, bass="long", pad=True, drums="light", vol=0.75, final=True),
    "cave":    dict(lead=False, bell=True, arp=True, bass="long", pad=True, drums="light", vol=0.7, minor=True),
}
# Пещера: ля минор — Am — F — C — E (червь шуршит), тема на ступень ниже и в миноре.
CHORDS_MINOR = [[57, 60, 64], [53, 57, 60], [48, 52, 55], [52, 56, 59]]
THEME_MINOR = [
    [69, None, 72, None, 76, 74, 72, None],
    [69, None, 65, None, 69, 72, 69, None],
    [67, None, 64, 67, 72, None, 71, 72],
    [71, None, 68, None, 64, None, 68, 71],
]


def hz(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def env_adsr(n, a=0.005, d=0.08, s=0.6, r=0.05):
    t = np.arange(n) / SR
    e = np.ones(n) * s
    na = max(1, int(a * SR))
    nd = max(1, int(d * SR))
    e[:na] = np.linspace(0, 1, na)
    if na + nd < n:
        e[na:na + nd] = np.linspace(1, s, nd)
    nr = max(1, int(r * SR))
    if nr < n:
        e[-nr:] *= np.linspace(1, 0, nr)
    return e * (t >= 0)


def tone(m, dur, kind="square", vol=0.2, vib=0.0, a=0.005, d=0.08, s=0.6, r=0.06):
    n = max(1, int(dur * SR))
    t = np.arange(n) / SR
    f = hz(m) * (1.0 + vib * np.sin(2 * np.pi * 5.5 * t) * np.clip(t / 0.25, 0, 1))
    ph = 2 * np.pi * np.cumsum(f) / SR
    if kind == "square":
        w = np.sign(np.sin(ph)) * 0.6 + np.sin(ph) * 0.4
    elif kind == "tri":
        w = 2.0 / np.pi * np.arcsin(np.sin(ph))
    elif kind == "bell":
        w = np.sin(ph) + 0.35 * np.sin(ph * 2.76) * np.exp(-t * 6.0) + 0.2 * np.sin(ph * 5.4) * np.exp(-t * 12.0)
        return w * np.exp(-t * 3.2) * vol
    elif kind == "pluck":
        w = 2.0 / np.pi * np.arcsin(np.sin(ph)) + 0.3 * np.sign(np.sin(ph))
        return w * np.exp(-t * 9.0) * vol
    elif kind == "pad":
        w = sum(np.sin(ph * k * (1.0 + det)) / k for k, det in [(1, 0.0), (1, 0.004), (2, -0.003), (3, 0.002)])
        return w * env_adsr(n, a=0.35, d=0.2, s=0.8, r=0.4) * vol
    else:
        w = np.sin(ph)
    return w * env_adsr(n, a, d, s, r) * vol


def noise(n, seed=0):
    return np.random.default_rng(seed).uniform(-1, 1, n)


def kick(vol=0.9):
    n = int(0.22 * SR)
    t = np.arange(n) / SR
    f = 45 + 95 * np.exp(-t * 28)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 14) * vol


def snare(vol=0.45, seed=1):
    n = int(0.16 * SR)
    t = np.arange(n) / SR
    sos = butter(2, [1500, 7000], btype="band", fs=SR, output="sos")
    return (sosfilt(sos, noise(n, seed)) * 1.4 + 0.4 * np.sin(2 * np.pi * 190 * t)) * np.exp(-t * 22) * vol


def hat(vol=0.18, seed=2, dur=0.045):
    n = int(dur * SR)
    t = np.arange(n) / SR
    sos = butter(2, 7000, btype="high", fs=SR, output="sos")
    return sosfilt(sos, noise(n, seed)) * np.exp(-t * 70) * vol


def crash(vol=0.35, seed=3):
    n = int(1.4 * SR)
    t = np.arange(n) / SR
    sos = butter(2, 5000, btype="high", fs=SR, output="sos")
    return sosfilt(sos, noise(n, seed)) * np.exp(-t * 3.2) * vol


def add(buf, sig, at):
    i = int(round(at * SR))
    if i >= len(buf) or i + len(sig) <= 0:
        return
    j0 = max(0, -i)
    i0 = max(0, i)
    n = min(len(sig) - j0, len(buf) - i0)
    if n > 0:
        buf[i0:i0 + n] += sig[j0:j0 + n]


def section(style, dur, bar0=0):
    """Одна глава: dur секунд, такты от bar0 (чтобы тема шла дальше, а не с начала)."""
    st = STYLES[style]
    n = int(dur * SR) + SR * 3
    mel = np.zeros(n)
    acc = np.zeros(n)
    bas = np.zeros(n)
    drm = np.zeros(n)
    slow = st.get("slow", False)
    beat = BEAT * (1.25 if slow else 1.0)
    bar = beat * 4
    bars = int(np.ceil(dur / bar)) + 1
    theme = THEME_MINOR if st.get("minor") else (THEME_B if st.get("theme_b") else THEME)
    for b in range(bars):
        t0 = b * bar
        if t0 >= dur + 0.01:
            break
        k = (bar0 + b) % 4
        chord = (CHORDS_A if (bar0 + b) // 4 % 2 == 0 else CHORDS_B)[k]
        if st.get("minor"):
            chord = CHORDS_MINOR[k]
        last = st.get("final") and t0 + bar >= dur - 0.01
        if last:
            chord = CHORDS_A[0]
        # Бас.
        root = chord[0] - 12
        if st["bass"] == "long":
            add(bas, tone(root, bar * 0.98, "tri", 0.32, a=0.02, s=0.8, r=0.2), t0)
        elif st["bass"] == "stab":
            for q in range(4):
                add(bas, tone(root, beat * 0.4, "tri", 0.38), t0 + q * beat)
        elif st["bass"] == "eighth":
            for q in range(8):
                add(bas, tone(root + (12 if q % 4 == 3 else 0), beat * 0.45, "tri", 0.32), t0 + q * beat / 2)
        elif st["bass"] == "sixteenth":
            for q in range(16):
                add(bas, tone(root + (7 if q % 8 == 6 else 0), beat * 0.22, "tri", 0.3), t0 + q * beat / 4)
        # Пэд.
        if st["pad"]:
            for m in chord:
                add(acc, tone(m + 12, bar * 1.02, "pad", 0.05), t0)
        # Арпеджио восьмыми.
        if st["arp"]:
            seq = [chord[0] + 12, chord[1] + 12, chord[2] + 12, chord[1] + 24]
            for q in range(8):
                add(acc, tone(seq[q % 4], beat * 0.45, "pluck", 0.09), t0 + q * beat / 2)
        # Мелодия: тема (квадрат) или колокольчики.
        line = theme[k]
        if st["lead"] or st["bell"]:
            if last:
                add(mel, tone(77, bar * 1.5, "bell", 0.22), t0)
                add(mel, tone(72, bar * 1.5, "bell", 0.12), t0)
                add(mel, tone(69, bar * 1.5, "bell", 0.12), t0)
            else:
                for q, m in enumerate(line):
                    if m is None or m == 0:
                        continue
                    ln = 1
                    while q + ln < 8 and line[q + ln] == 0:
                        ln += 1
                    d = beat / 2 * ln
                    if st["lead"]:
                        add(mel, tone(m, d * 0.92, "square", 0.085, vib=0.006), t0 + q * beat / 2)
                    if st["bell"] and (not st["lead"] or q % 2 == 0):
                        add(mel, tone(m + (12 if not st["lead"] else 0), d * 2.0, "bell", 0.12), t0 + q * beat / 2)
        # Барабаны.
        dr = st["drums"]
        if dr != "none" and not last:
            for q in range(4):
                tq = t0 + q * beat
                if dr in ("full", "fast") or q in (0, 2):
                    if q in (0, 2) or dr == "fast":
                        add(drm, kick(0.8 if dr != "light" else 0.5), tq)
                if dr in ("full", "fast") and q in (1, 3):
                    add(drm, snare(0.42, seed=q + b), tq)
                hats = 4 if dr == "fast" else 2
                for h in range(hats):
                    add(drm, hat(0.14 if h % 2 else 0.1, seed=b * 9 + q * 3 + h), tq + h * beat / hats)
            if b == 0 and dr in ("full", "fast"):
                add(drm, crash(0.28), t0)
    if st.get("riser"):
        # Подъём к концу крючка: шум по нарастающей.
        nr = int(dur * SR)
        tt = np.arange(nr) / SR
        sos = butter(2, 2500, btype="high", fs=SR, output="sos")
        add(drm, sosfilt(sos, noise(nr, 7)) * (tt / dur) ** 2.5 * 0.25, 0)
    mix = mel + acc + bas + drm
    lp = butter(2, 6000, btype="low", fs=SR, output="sos")
    mix = sosfilt(lp, mix) * st["vol"]
    m = int(dur * SR)
    tail = int(0.04 * SR)
    out = mix[:m].copy()
    if st.get("final") or style == "night":
        return mix[:m + 2 * SR]
    out[-tail:] *= np.linspace(1, 0, tail)
    return out


def score(sections, total):
    """sections: [(начало, конец, стиль)]. Тема идёт без сброса через главы (номер такта)."""
    buf = np.zeros(int((total + 3) * SR))
    bar_no = 0
    for t0, t1, style in sections:
        if style is None:
            continue
        sig = section(style, t1 - t0, bar0=bar_no)
        bar_no += int(round((t1 - t0) / BAR))
        add(buf, sig, t0)
    buf = buf[:int(total * SR)]
    return np.stack([buf, buf], axis=1)


# ------------------------------------------------------------------ ЗВУКИ

def sfx_whoosh(dur=0.5, up=False, vol=0.5, seed=11):
    """Свист камеры-хлыста: шум с полосой, скользящей вниз (или вверх)."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    x = noise(n, seed)
    out = np.zeros(n)
    steps = 24
    for k in range(steps):
        a = int(k * n / steps)
        b = int((k + 1) * n / steps)
        f = (900 + 4200 * (k / steps)) if up else (5200 - 4300 * (k / steps))
        sos = butter(2, [max(200, f * 0.6), min(SR / 2 - 100, f * 1.4)], btype="band", fs=SR, output="sos")
        out[a:b] = sosfilt(sos, x[max(0, a - 2000):b])[-(b - a):]
    e = np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 1.5
    return out * e * vol * 2.2


def sfx_tick(vol=0.35, f=2400):
    n = int(0.03 * SR)
    t = np.arange(n) / SR
    return np.sin(2 * np.pi * f * t) * np.exp(-t * 160) * vol


def sfx_roll(dur=0.5, n_ticks=8, vol=0.3):
    out = np.zeros(int((dur + 0.05) * SR))
    for k in range(n_ticks):
        tk = dur * (k / n_ticks) ** 0.8
        add(out, sfx_tick(vol * (0.6 + 0.4 * k / n_ticks), 2000 + 120 * k), tk)
    return out


def sfx_pop(vol=0.4, f0=900):
    n = int(0.12 * SR)
    t = np.arange(n) / SR
    f = f0 * (1.0 + 0.8 * np.exp(-t * 40))
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 30) * vol


def sfx_hit(vol=0.8):
    n = int(0.6 * SR)
    t = np.arange(n) / SR
    body = np.sin(2 * np.pi * np.cumsum(40 + 80 * np.exp(-t * 18)) / SR) * np.exp(-t * 7)
    sos = butter(2, 3000, btype="low", fs=SR, output="sos")
    return (body + sosfilt(sos, noise(n, 21)) * np.exp(-t * 25) * 0.6) * vol


def sfx_ding(vol=0.35, m=84):
    return tone(m, 1.2, "bell", vol)


def sfx_count(vol=0.5, m=72):
    """Отсчёт гонки: короткий писк, на «Поехали!» — выше."""
    return tone(m, 0.22, "square", vol * 0.5, a=0.002, d=0.05, s=0.7, r=0.05)
