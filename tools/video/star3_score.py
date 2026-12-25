"""Звук «Звёздного зёрнышка 3»: музыка, хор, голоса и шумы — свой синтез на numpy (docs/video_star_seed_3.md).

    python3 tools/video/star3_score.py wide      # фильм без картинки: videos/star-seed-3/motion/film_wide.wav

Музыка — темы, инструменты и 80 ударов в минуту второй части (star2_score.py): зал в ре миноре, видение и
Мурлуга в фа мажоре. Новое — выход Адеквита на три четверти: хор и копытца в такт. Где сценарий просит дать
услышать другое (вода и свист в вихре, плеск и шаги у реки, реплика Адеквита), музыка молчит или уходит вниз.

Когда что звучит — из film_<вид>.json, его пишет сборка фильма (star3_film.py). Переснятый план сам сдвинет звук.
"""
import json
import math
from pathlib import Path
import subprocess
import sys

import numpy as np
from scipy.ndimage import gaussian_filter1d, maximum_filter1d
from scipy.signal import butter, fftconvolve, sosfilt

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star2_score as SC2  # noqa: E402
import star3_director as D3  # noqa: E402
from star3_lines import CHOIR_VOICES  # noqa: E402

SR, BEAT, FPS = SC2.SR, SC2.BEAT, D3.FPS
tone, add = SC2.tone, SC2.add

SC2.STYLES.update({
    "hall": dict(mode="minor", pulse=0.35, lead=0.0, bell=0.7, arp=0.0, pad=1.0, drums="", vol=0.72),
    "vision": dict(mode="major", pulse=0.0, lead=0.0, bell=1.0, arp=0.5, pad=1.0, drums="", vol=0.72),
    "birth": dict(mode="major", pulse=0.45, lead=0.5, bell=0.6, arp=0.8, pad=0.9, drums="", vol=0.78),
    "doubt": dict(mode="minor", pulse=0.6, lead=0.0, bell=0.0, arp=0.0, pad=1.0, drums="", vol=0.7, low=True),
    "river": dict(mode="major", pulse=0.2, lead=0.0, bell=0.9, arp=0.7, pad=0.8, drums="", vol=0.62),
})


# ------------------------------------------------------------------ КОГДА
class Cue:
    """Времена фильма, с: планы, главы, реплики и звуки."""

    def __init__(self, view):
        book = json.loads((D3.RAW / f"film_{view}.json").read_text(encoding="utf-8"))
        self.total = book["frames"] / FPS
        self.chapter = {key: frame / FPS for key, frame in book["chapters"]}
        self.shot = {row["shot"]: row["start"] / FPS for row in book["cuts"]}
        self.voice = {key: frame / FPS for key, frame in book["vo"]}
        self.noise = {}
        for name, frame in book["fx"]:
            self.noise.setdefault(name, []).append(frame / FPS)

    def beat(self, chapter, k):
        return self.chapter[chapter] + k * BEAT


# ------------------------------------------------------------------ ПРИЁМЫ
def clock(sec):
    return np.arange(int(sec * SR)) / SR


def noise(sec, seed):
    return np.random.default_rng(seed).uniform(-1, 1, int(sec * SR))


def band(sig, low, high):
    return sosfilt(butter(2, [low, high], btype="band", fs=SR, output="sos"), sig)


def under(sig, high):
    return sosfilt(butter(2, high, btype="low", fs=SR, output="sos"), sig)


def edges(sig, rise, fall):
    """Плавный вход и выход, с. Моно или стерео."""
    t = np.arange(len(sig)) / SR
    shape = np.clip(t / rise, 0, 1) * np.clip((len(sig) / SR - t) / fall, 0, 1)
    return sig * (shape if sig.ndim == 1 else shape[:, None])


def wander(sec, rate, seed):
    """Медленное случайное дыхание 0…1: вода, ветер, листья."""
    x = clock(sec) * rate
    knots = np.random.default_rng(seed).uniform(0, 1, int(sec * rate) + 3)
    k = x.astype(int)
    w = x - k
    w = w * w * (3 - 2 * w)
    return knots[k] * (1 - w) + knots[k + 1] * w


def glide(freq):
    """Синус, чья частота — массив."""
    return np.sin(2 * np.pi * np.cumsum(freq) / SR)


def pan(sig, a=0.0, b=None):
    """Моно → стерео: −1 слева, 1 справа; b — куда звук уезжает к концу."""
    angle = (np.linspace(a, a if b is None else b, len(sig)) + 1) * math.pi / 4
    return np.stack([sig * np.cos(angle), sig * np.sin(angle)], axis=1) * math.sqrt(2)


def wide(make, seed, sec):
    """Шум во всю ширину: слева и справа — разные записи одного и того же."""
    return np.stack([make(seed)[:int(sec * SR)], make(seed + 1)[:int(sec * SR)]], axis=1)


def put(bus, sig, at, vol=1.0):
    """Стерео или моно на стереошину, at — секунда."""
    if sig.ndim == 1:
        sig = pan(sig)
    k = int(round(at * SR))
    skip = max(0, -k)
    k = max(0, k)
    size = min(len(sig) - skip, len(bus) - k)
    if size > 0:
        bus[k:k + size] += sig[skip:skip + size] * vol


def room(sec, bright, seed, pre=0.012):
    """Отклик помещения: шум, что гаснет на 60 дБ за sec; bright — его верхняя частота."""
    rng = np.random.default_rng(seed)
    t = clock(sec)
    out = np.stack([under(rng.normal(size=len(t)), bright) for _ in range(2)], axis=1) * (10 ** (-3 * t / sec))[:, None]
    out = np.concatenate([np.zeros((int(pre * SR), 2)), out])
    return out / np.sqrt((out ** 2).sum(axis=0))


ROOMS = {"hall": room(1.7, 3800, 5), "faces": room(2.4, 3000, 7, 0.03), "air": room(3.2, 6500, 9, 0.045)}


def echo(sig, name, wet):
    """Стерео в помещении: сухой звук и отклик громкостью wet."""
    return sig + wet * np.stack([fftconvolve(sig[:, k], ROOMS[name][:, k])[:len(sig)] for k in range(2)], axis=1)


def level(sig, db):
    """Громкость речи (без пауз) — к db."""
    hop = SR // 100
    power = (sig[:len(sig) // hop * hop].reshape(-1, hop) ** 2).mean(axis=1)
    loud = np.sqrt(power[power > power.max() * 0.01].mean())
    return sig * 10 ** (db / 20) / loud


def load(path, *filters):
    """Запись → моно 48 кГц; filters — фильтры ffmpeg."""
    chain = ["-af", ",".join(filters)] if filters else []
    out = subprocess.run([str(ENV.FFMPEG), "-v", "error", "-i", str(path), *chain, "-f", "f32le", "-ac", "1", "-ar", str(SR), "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(out, np.float32).astype(np.float64)


# ------------------------------------------------------------------ МУЗЫКА
def reed(m, sec, vol):
    """«Фагот»: короткая важная нота."""
    return under(tone(m, sec, "square", vol, a=0.012, d=0.06, s=0.6, r=0.05), 1500)


def aah(m, sec, vol, seed=0):
    """Поющее «а»: три голоса в унисон, гармоники под формантами."""
    t = clock(sec)
    rng = np.random.default_rng(seed + m)
    out = np.zeros(len(t))
    base = 440.0 * 2 ** ((m - 69) / 12)
    for detune in (-0.004, 0.0, 0.005):
        rate, turn = rng.uniform(4.6, 5.6), rng.uniform(0, 6.28)
        phase = 2 * np.pi * np.cumsum(base * (1 + detune + 0.004 * np.sin(2 * np.pi * rate * t + turn) * np.clip(t / 0.6, 0, 1))) / SR
        for k in range(1, int(4000 / base) + 1):
            gain = sum(g * math.exp(-((k * base - f) / w) ** 2) for f, w, g in
                       ((730, 170, 1.0), (1090, 190, 0.5), (2440, 300, 0.22), (3300, 400, 0.12))) + 0.05 / k
            out += np.sin(k * phase + rng.uniform(0, 6.28)) * gain
    return edges(out / np.sqrt((out ** 2).mean()), 0.4, 0.5) * vol


def march(sec):
    """Выход Адеквита: бас на раз, щипки на два-три, «фагот» — между выкриками хора; под конец — точка."""
    out = np.zeros(int((sec + 2) * SR))
    bars = ((38, (62, 65, 69), (62, None, 65, None, 69, 68)), (34, (58, 62, 65), (70, None, 69, None, 65, 62)),
            (33, (57, 61, 64), (64, None, 61, None, 57, 61)))
    for bar, (root, chord, tune) in enumerate(bars):
        at = bar * 3 * BEAT
        add(out, tone(root, BEAT * 0.8, "tri", 0.4, a=0.01, s=0.6, r=0.2) + 0.5 * reed(root + 12, BEAT * 0.8, 0.12), at)
        add(out, SC2.kick(0.6), at)
        for beat in (1, 2):
            add(out, tone(root + 12, BEAT * 0.3, "tri", 0.14), at + beat * BEAT)
            for m in chord:
                add(out, tone(m, BEAT * 0.4, "pluck", 0.1), at + beat * BEAT)
        for k, m in enumerate(tune):
            if m:
                add(out, reed(m - 12, 0.26, 0.17), at + k * BEAT / 2)
    stop = len(bars) * 3 * BEAT
    add(out, SC2.kick(0.9), stop)
    for m in (38, 50, 57, 62):
        add(out, tone(m, 0.3, "tri", 0.16, a=0.006, s=0.5, r=0.12), stop)
    return under(out, 5200) * 0.8


def roll(sec):
    """Дробь перед выходом: всё чаще слышна."""
    out = np.zeros(int((sec + 0.4) * SR))
    count = int(sec / 0.094)
    for k in range(count):
        add(out, SC2.kick(0.1 + 0.4 * (k / count) ** 2), k * 0.094)
    return out


def twin(sec):
    """Розовый на холме: тема Адеквита октавой выше, украдкой — и вприпрыжку вниз, когда он ускакал."""
    out = np.zeros(int((sec + 1) * SR))
    for k, m in enumerate((74, 77, 81)):
        add(out, tone(m, 0.3, "pluck", 0.16), k * BEAT / 2)
    run = (80, 81, 77, 74, 76, 73, 69, 70, 69, 65, 62, 64, 61, 57)
    for k, m in enumerate(run):
        add(out, tone(m, 0.2, "pluck", 0.17 * (1 - 0.5 * k / len(run))), 1.125 + k * BEAT / 4)
    add(out, tone(50, 0.8, "pluck", 0.14), 1.125 + len(run) * BEAT / 4)
    return out


def chords(out, rows, vol=0.05):
    """Долгие аккорды: [(секунда, длина, бас, ноты)]."""
    for at, sec, root, notes in rows:
        add(out, tone(root, sec, "tri", vol * 4, a=0.06, s=0.85, r=0.3), at)
        for m in notes:
            add(out, tone(m, sec * 1.06, "pad", vol), at)


def bloom(sec):
    """Холмы проступают сквозь рябь: фа мажор набирает силу к склейке."""
    out = np.zeros(int((sec + 1.5) * SR))
    chords(out, [(0, sec + 0.4, 41, (53, 60, 65, 69))], 0.07)
    out[:int(sec * SR)] *= np.linspace(0.0, 1.0, int(sec * SR)) ** 1.6
    for k, m in enumerate((65, 69, 72, 77, 81, 84)):
        add(out, tone(m, 0.5, "bell", 0.05 + 0.012 * k), sec - 1.125 + k * BEAT / 4)
    return out


def finale(cue):
    """Дорога к Луминаре: си-бемоль и до — взлёт, фа — ворота; хор поёт на каждое «Луминара»."""
    start, gates = cue.shot["отправимся"], cue.shot["ворота"]
    first, second = (at - 0.0 for at in cue.noise["луминара"])
    last = second + 4 * BEAT
    out = np.zeros(int((cue.total - start + 3) * SR))
    chords(out, [(0, 3 * BEAT, 34, (58, 65, 70)), (3 * BEAT, 3 * BEAT, 36, (60, 64, 67)),
                 (gates - start, first - gates + 0.1, 41, (53, 60, 65)), (first - start, 4 * BEAT, 41, (57, 60, 65, 69)),
                 (second - start, 2 * BEAT, 34, (58, 62, 65, 70)), (second - start + 2 * BEAT, 2 * BEAT, 36, (60, 64, 67, 72))], 0.055)
    for bar, notes in enumerate(((58, 62, 65, 70, 74, 77), (60, 64, 67, 72, 76, 79))):
        for k, m in enumerate(notes):
            add(out, tone(m, 0.4, "pluck", 0.05 + 0.006 * (bar * 6 + k)), (bar * 6 + k) * BEAT / 2)
    for at, notes in ((first, (57, 60, 65, 69)), (second, (58, 62, 65, 70)), (second + 2 * BEAT, (60, 64, 67, 72))):
        for k, m in enumerate(notes):
            add(out, aah(m, (3 if at == first else 1.6) * 1.05, 0.04, k), at - start)
    for at, m, beats in ((first, 77, 2), (first + 2 * BEAT, 81, 2), (second, 82, 1), (second + BEAT, 81, 1), (second + 2 * BEAT, 79, 2)):
        add(out, tone(m, beats * BEAT * 1.6, "bell", 0.13), at - start)
    for k in range(8):
        add(out, SC2.kick(0.5 if k % 2 == 0 else 0.3), first - start + k * BEAT)
    add(out, SC2.crash(0.22), first - start)
    add(out, tone(41, 2.4, "tri", 0.2, a=0.02, s=0.8, r=0.8), last - start)
    for m, vol in ((77, 0.2), (72, 0.12), (69, 0.12), (65, 0.12)):
        add(out, tone(m, 2.6, "bell", vol), last - start)
    return start, out * 0.8


def music(cue):
    """Музыка фильма, стерео."""
    out = np.zeros(int((cue.total + 3) * SR))

    def part(style, a, b, bar=0):
        add(out, SC2.section(style, b - a, bar), a)

    part("return", 0, cue.beat("hall", 8))                                  # небо и лестница
    part("hall", cue.beat("hall", 8), cue.shot["тише"] + 0.2, 2)            # «Тс-с…» — и музыка смолкает
    # Вихрь: только вода и свист (см. noises).
    part("vision", cue.beat("dream", 12), cue.beat("dream", 36))
    part("birth", cue.beat("dream", 36), cue.beat("dream", 48), 6)
    part("doubt", cue.beat("adekvit", 0), cue.beat("adekvit", 12))
    add(out, roll(BEAT), cue.beat("adekvit", 12))
    add(out, march(cue.shot["стоп"] - cue.shot["хор"]), cue.shot["хор"])
    # Реплика Адеквита и поклон — в тишине.
    ripple = cue.noise["рябь"][0]
    add(out, bloom(cue.chapter["murluga"] - ripple), ripple)
    part("river", cue.chapter["murluga"], cue.shot["розовый"])
    add(out, twin(cue.chapter["luminara"] - cue.shot["розовый"]), cue.shot["розовый"])
    part("return", cue.beat("luminara", 0), cue.beat("luminara", 12))
    part("hall", cue.beat("luminara", 12), cue.shot["отправимся"], 3)
    at, end = finale(cue)
    add(out, end, at)
    return echo(pan(out), "hall", 0.14)


# ------------------------------------------------------------------ ХОР
def choir(word, sec):
    """Одно слово хором: каждый голос — трижды, чуть выше и ниже, врассыпную; все укладываются в sec."""
    out = np.zeros((int((sec + 0.6) * SR), 2))
    rng = np.random.default_rng(len(word))
    for voice in CHOIR_VOICES:
        path = D3.VOICE / f"choir_{word}_{voice}.wav"
        tempo = len(load(path)) / SR / sec
        for copy, pitch in enumerate((0.965, 1.0, 1.035)):
            sig = level(load(path, f"rubberband=tempo={tempo:.4f}:pitch={pitch}"), -24)
            put(out, pan(sig, rng.uniform(-0.8, 0.8)), 0.0 if copy == 1 else rng.uniform(0.005, 0.035))
    return out


# ------------------------------------------------------------------ ШУМЫ
def hover(sec, up=False):
    """Летающее кресло: низкое гудение и воздух; садясь, гул оседает, на взлёте — лезет вверх."""
    t = clock(sec)
    turn = 1 + 0.9 * (t / sec) ** 1.6 if up else 1 + 0.5 * (1 - t / sec) ** 2
    phase = 2 * np.pi * np.cumsum(82 * turn) / SR
    hum = sum(np.sin(k * phase) * g for k, g in ((1, 0.5), (2, 0.35), (3, 0.2), (5, 0.08))) * (0.8 + 0.2 * np.sin(2 * np.pi * 4.2 * t))
    air = band(noise(sec, 101), 400, 1500) * (0.5 + 0.5 * wander(sec, 3, 102))
    return edges(hum * 0.3 + air * 0.8, 0.5, 0.8)


def drip(f=1500, vol=0.3):
    """Капля: короткий звон с подскоком."""
    t = clock(0.16)
    return glide(f * (1 + 0.5 * np.clip(t / 0.05, 0, 1))) * np.exp(-t * 42) * vol


def shimmer(notes, gap=0.07, vol=0.12):
    out = np.zeros(int((len(notes) * gap + 1.6) * SR))
    for k, m in enumerate(notes):
        add(out, tone(m, 1.4, "bell", vol), k * gap)
    return out


def ratchet(sec):
    """Поворот кресла: скрип и щелчки, чаще посередине хода; в конце — стук."""
    t = clock(sec)
    speed = np.sin(np.pi * t / sec)
    out = np.zeros(int((sec + 0.7) * SR))
    add(out, band(noise(sec, 111), 180, 620) * (0.6 + 0.4 * glide(24 + 30 * speed)) * speed * 0.7, 0)
    turned = np.cumsum(speed) / speed.sum()
    for k in range(1, 15):
        add(out, SC2.sfx_tick(0.16, 900 + 60 * (k % 3)), np.searchsorted(turned, k / 15) / SR)
    add(out, SC2.sfx_hit(0.35), sec)
    return out


def ember(sec=2.0):
    """Глаза разгораются: тихая дрожащая квинта внизу и один тёмный звоночек."""
    t = clock(sec)
    hum = sum(tone(m, sec, "tri", 0.2, a=0.3, s=0.9, r=1.2) for m in (38, 45, 50)) * (0.7 + 0.3 * np.sin(2 * np.pi * 6 * t))
    return hum + tone(74, sec, "bell", 0.1) + tone(75, sec, "bell", 0.04)


WHISTLE = ((81, 0.5), (86, 2.0), (89, 0.5), (88, 1.0), (86, 1.5))       # тема «Вечных нор»: ля — ре, фа, ми, ре; доли


def whistle():
    """Одинокое посвистывание в пустоте."""
    notes = np.concatenate([np.full(int(beats * BEAT * SR), 440.0 * 2 ** ((m - 69) / 12)) for m, beats in WHISTLE])
    freq = gaussian_filter1d(notes, 0.028 * SR)
    t = np.arange(len(freq)) / SR
    gate, at = np.zeros(len(freq)), 0
    for _m, beats in WHISTLE:
        size = int(beats * BEAT * SR)
        gate[at:at + size] = edges(np.ones(size), 0.09, 0.16) * 0.85 + 0.15
        at += size
    vibrato = 1 + 0.009 * np.sin(2 * np.pi * 5.1 * t) * np.clip(t / 0.8, 0, 1)
    breath = band(noise(len(t) / SR + 0.01, 121)[:len(t)], 900, 2600) * 0.07
    return edges((glide(freq * vibrato) + breath) * gate, 0.12, 0.5) * 0.4


def sweep(sec, low, high, seed, curve=1.6):
    """Шум, чья полоса едет от low к high."""
    size, steps = int(sec * SR), 60
    raw = noise(sec + 0.1, seed)
    out = np.zeros(size)
    for k in range(steps):
        a, b = k * size // steps, (k + 1) * size // steps
        f = low * (high / low) ** ((k / steps) ** curve)
        out[a:b] = band(raw[max(0, a - 2400):b], f * 0.65, min(f * 1.5, SR * 0.45))[-(b - a):]
    return out


def rush(sec):
    """Туннель: гул нарастает, огни проносятся мимо — всё чаще."""
    t = clock(sec)
    passing = 0.55 + 0.45 * glide(2.5 + 6 * (t / sec) ** 1.5)
    low = under(noise(sec, 131), 140) * 1.6
    return edges((sweep(sec, 260, 3600, 132) * passing + low) * (0.25 + 0.75 * (t / sec) ** 1.5), 0.3, 0.12) * 0.5


def dawn(sec):
    """Свет в конце туннеля: ноты фа мажора входят одна за другой."""
    out = np.zeros(int((sec + 2.2) * SR))
    for k, m in enumerate((65, 69, 72, 76, 79, 84)):
        at = k * sec / 9
        add(out, tone(m, sec + 1.6 - at, "pad", 0.07), at)
    out[:int(sec * SR)] *= np.linspace(0.05, 1, int(sec * SR)) ** 1.5
    out[int(sec * SR):] *= np.exp(-clock(3)[:len(out) - int(sec * SR)] * 2.2)
    return out


def step(k):
    """Мягкая лапка по камню."""
    t = clock(0.09)
    pat = glide(95 + (18 if k % 2 else 0) + 70 * np.exp(-t * 70)) * np.exp(-t * 48)
    return pat * 0.5 + under(noise(0.09, 140 + k % 7), 2200) * np.exp(-t * 90) * 0.35


def grass(k):
    """Лапка по траве: мягкий стук и шорох."""
    t = clock(0.1)
    pat = glide(88 + (14 if k % 2 else 0) + 60 * np.exp(-t * 60)) * np.exp(-t * 40)
    blades = band(noise(0.1, 145 + k % 6), 1800, 6500) * np.exp(-t * 55) * np.clip(t / 0.008, 0, 1)
    return pat * 0.45 + blades * 0.4


def sketch():
    """Чертёж проступает: карандаш по бумаге и стеклянный звон."""
    t = clock(0.7)
    pencil = band(noise(0.7, 151), 2600, 6500) * np.clip(np.sin(2 * np.pi * 7 * t), 0, 1) * np.exp(-t * 2)
    out = shimmer((81, 88, 93), 0.09, 0.09)
    add(out, pencil * 0.16, 0)
    return out


SCALE = (53, 55, 57, 60, 62, 65, 67, 69, 72, 74, 77, 79, 81, 84)


def growing(sec, high=0):
    """Камни складываются сами: стук кладки и щипки, что взбираются по ладу."""
    out = np.zeros(int((sec + 0.8) * SR))
    count = int(sec / 0.125)
    for k in range(count):
        at = k * 0.125
        add(out, tone(SCALE[k * (len(SCALE) - 1) // max(1, count - 1)] + high, 0.35, "pluck", 0.13), at)
        t = clock(0.05)
        add(out, np.sin(2 * np.pi * (260 + 45 * (k * 5 % 4)) * t) * np.exp(-t * 95) * 0.22, at)
    add(out, SC2.sfx_hit(0.22), sec)
    return out


def breeze(sec, seed):
    return edges(band(noise(sec, seed), 260, 900) * (0.25 + 0.75 * wander(sec, 0.9, seed + 50)), 0.6, 0.8)


def rustle(sec, seed):
    """Листья: сухой шорох, громче — когда ветку трогают и отпускают."""
    t = clock(sec)
    touch = np.exp(-((t - 0.3) / 0.28) ** 2) + 0.35 * np.exp(-((t - 1.2) / 0.6) ** 2) + 0.8 * np.exp(-((t - 2.5) / 0.35) ** 2)
    return band(noise(sec, seed), 2800, 8000) * wander(sec, 34, seed + 60) ** 2 * (0.12 + touch) * 0.8


def hoof(k, vol=0.5):
    """Копытце по камню: деревянный «цок», четыре ноги — четыре тона."""
    t = clock(0.11)
    f = (760, 610, 820, 660)[k % 4]
    body = np.sin(2 * np.pi * f * t) * np.exp(-t * 62) + 0.55 * np.sin(2 * np.pi * f * 2.32 * t) * np.exp(-t * 105)
    return (body + band(noise(0.11, 160 + k % 5), 1500, 5000) * np.exp(-t * 170) * 0.5) * vol


def screens_off():
    """Экраны гаснут: тон падает, статика потрескивает."""
    t = clock(0.5)
    fall = glide(90 + 3600 * np.exp(-t * 22)) * np.exp(-t * 13) * 0.4
    crackle = band(noise(0.5, 171), 2500, 9000) * (np.random.default_rng(172).uniform(0, 1, len(t)) > 0.994) * 3 * np.exp(-t * 7)
    return fall + crackle


def beep():
    return edges(np.sin(2 * np.pi * 1000 * clock(0.2)), 0.004, 0.01) * 0.3


def ripple(sec=0.95):
    """Голубая рябь: дрожащие тона и бульканье."""
    t = clock(sec)
    waves = sum(np.sin(2 * np.pi * f * t + 5 * np.sin(2 * np.pi * 8.5 * t + p)) for f, p in ((620, 0), (930, 1.3), (1395, 2.1))) / 3
    out = waves * 0.22 + sweep(sec, 500, 2600, 181, 1.0) * 0.4 * np.sin(np.pi * t / sec)
    out = np.concatenate([edges(out, 0.06, 0.35), np.zeros(int(0.3 * SR))])
    for k in range(6):
        add(out, drip(520 + 150 * (k * 7 % 5), 0.22), 0.08 + k * 0.13)
    return out


def chirp(k):
    """Птичка над лугом."""
    out = np.zeros(int(0.8 * SR))
    for j in range(3 + k % 2):
        t = clock(0.09)
        add(out, glide(3100 + 220 * k + 900 * np.sin(np.pi * t / 0.09)) * np.sin(np.pi * t / 0.09) * 0.1, j * 0.13)
    return out


def flop(k):
    """Надувашка плюхнулась на траву: мягкий шлепок и писк резины."""
    t = clock(0.32)
    pat = glide(120 + 90 * np.exp(-t * 30)) * np.exp(-t * 16) * 0.6 + under(noise(0.32, 191 + k), 1800) * np.exp(-t * 24) * 0.4
    squeak = glide(620 + 90 * k + 260 * np.exp(-((t - 0.13) / 0.05) ** 2)) * np.exp(-((t - 0.13) / 0.06) ** 2) * 0.16
    return pat + squeak


def sparkles(sec, seed=201):
    """Зеркальные шары: редкие искры высоких колокольчиков."""
    rng = np.random.default_rng(seed)
    out = np.zeros((int((sec + 1.5) * SR), 2))
    at = 0.4
    while at < sec - 0.5:
        put(out, pan(tone(int(rng.choice((89, 91, 93, 96, 98, 101))), 0.9, "bell", rng.uniform(0.02, 0.05)), rng.uniform(-0.9, 0.9)), at)
        at += rng.uniform(0.09, 0.3)
    return out


def noises(cue):
    """Шумы фильма, стерео: то, что в зале, — с его эхом, остальное — под открытым небом."""
    size = int((cue.total + 3) * SR)
    hall, open_air = np.zeros((size, 2)), np.zeros((size, 2))
    on = {name: times[0] for name, times in cue.noise.items()}

    # Зал: воздух, капли из бассейна, кресло с неба, лапа из воды, поворот, глаза.
    for a, b in ((0.0, on["вихрь"]), (cue.chapter["adekvit"], on["рябь"]), (cue.chapter["luminara"], cue.total)):
        put(hall, wide(lambda seed: edges(under(noise(b - a, seed), 420), 0.5, 0.5), 205, b - a), a, 0.035)
    quiet = cue.shot["достаточно"]
    for k, at in enumerate((2.6, 14.2, 25.0, 71.5, 76.9, quiet + 0.05, cue.shot["поклон"] - 0.3, 116.2, 124.0)):
        put(hall, pan(drip(1250 + 210 * (k % 4), 0.3), -0.45 + 0.1 * (k % 5)), at)
    put(hall, pan(hover(6.9), -0.7, 0.0), on["кресло"], 0.5)
    put(hall, wide(lambda seed: SC2.sfx_water(3.4, 0.5, seed), 43, 3.4), on["лапа"])
    put(hall, edges(under(noise(3.0, 211), 95), 0.6, 1.2) * 1.6, on["лапа"])
    put(hall, shimmer((62, 65, 69, 74, 76, 81)), on["лапа вверх"])
    put(hall, pan(ratchet(1.4), 0.1), on["поворот"], 0.8)
    put(hall, ember(), on["глаза"], 0.6)

    # Вихрь и туннель: вода и свист, ничего больше.
    vortex, light, land = on["вихрь"], on["свет"], cue.shot["вещи"]
    put(open_air, wide(lambda seed: edges(sweep(1.2, 240, 1500, seed), 0.5, 0.5), 215, 1.2), vortex, 0.6)
    put(open_air, wide(lambda seed: breeze(land - vortex, seed), 217, land - vortex), vortex, 0.5)
    put(open_air, wide(lambda seed: SC2.sfx_water(light + 0.8 - on["вода"], 0.55, seed), 221, light + 0.8 - on["вода"]), on["вода"])
    rng = np.random.default_rng(223)
    at = on["вода"] + 0.3
    while at < light:
        put(open_air, pan(drip(rng.uniform(600, 1700), rng.uniform(0.08, 0.2)), rng.uniform(-0.8, 0.8)), at)
        at += rng.uniform(0.12, 0.5)
    tune = np.concatenate([pan(whistle(), 0.35, -0.2), np.zeros((2 * SR, 2))])
    put(open_air, echo(tune, "air", 0.45), on["свист"] + 0.125, 0.28)
    put(open_air, wide(lambda seed: rush(land - on["туннель"]) if seed == 231 else np.roll(rush(land - on["туннель"]), 700), 231,
                       land - on["туннель"]), on["туннель"], 0.33)
    put(open_air, dawn(land - light), light)

    # Мир без имён: шаги, чертежи, арки и островки складываются сами, ветер в красных листьях.
    gone, k = cue.shot["листья"], 0
    at = on["шаги"] + 0.13
    while at < gone:
        put(open_air, pan(step(k), -0.1), at, 0.55 if at < cue.shot["арки"] else 0.3)
        at += 1 / 3.8
        k += 1
    for at, side in zip(cue.noise["чертёж"], (0.25, 0.4)):
        put(open_air, pan(sketch(), side), at)
    for at, (sec, side, high) in zip(cue.noise["растёт"], ((2.6, -0.6, 0), (3.4, 0.0, 5), (2.9, 0.6, 12), (1.8, -0.4, 0), (2.2, 0.1, 7), (1.6, 0.6, 12))):
        put(open_air, pan(growing(sec, high), side), at, 0.6)
    put(open_air, wide(lambda seed: breeze(5.0, seed), 241, 5.0), on["ветер"] - 0.5, 0.55)
    put(open_air, wide(lambda seed: rustle(3.6, seed), 243, 3.6), on["листья"], 0.5)

    # Выход Адеквита: копытца — каждые 3/16 с, пока он за колонной — издали; «стоп» — двойной цок.
    seen, stop = cue.shot["выход"], on["стоп"]
    for k in range(int(round((stop - on["копытца"]) / (BEAT / 4)))):
        at = on["копытца"] + k * BEAT / 4
        far = 0.2 + 0.3 * (at - on["копытца"]) / (seen - on["копытца"]) if at < seen else 0.65
        put(hall, pan(hoof(k, 0.5 if k % 4 == 0 else 0.36), 0.55 - 0.5 * max(0.0, at - seen) / (stop - seen)), at, far)
    put(hall, hoof(0, 0.6), stop)
    put(hall, hoof(1, 0.5), stop + 0.09)
    for at in cue.noise["адеквит"]:
        put(hall, echo(choir("adekvit", 0.82), "faces", 0.4), at - 0.03, 0.7)

    # Экраны: гаснут, писк, рябь, холмы.
    for at in cue.noise["погасли"]:
        put(hall, screens_off(), at, 0.7 if at == on["погасли"] else 0.5)
    put(hall, beep(), on["писк"])
    put(hall, ripple(), on["рябь"], 0.8)
    for k, at in enumerate((0.5, 1.5, 3.6, 6.4, 9.5, 13.2, 17.6)):
        put(open_air, pan(chirp(k), (-0.6, 0.5, 0.2, -0.3, 0.7, -0.5, 0.4)[k]), on["холмы"] + at, 0.5)

    # Мурлуга: шаги Зелёнчика по траве — сперва тихо, с экрана, — река, всплески, шлепки, надувашки, галоп влево за край.
    first, leap = on["холмы"] + 0.75, on["всплеск"] - 0.95
    for k in range(int((leap - first) * 6.4)):
        at = first + k / 6.4
        near = min(1.0, (at - first) / (cue.chapter["murluga"] - first))
        put(open_air, pan(grass(k), 0.15), at, 0.12 + 1.1 * near ** 2)
    river, hill = on["река"], cue.shot["розовый"]
    put(open_air, wide(lambda seed: SC2.sfx_water(hill - river + 1.6, 0.34, seed), 67, hill - river + 1.6), river - 0.5)
    for k, at in enumerate(cue.noise["всплеск"]):
        put(open_air, pan(SC2.sfx_splash(0.75 if k == 0 else 0.55, 71 + k), (0.2, 0.25, 0.45)[k]), at)
    for k, at in enumerate(cue.noise["шлёп"]):
        put(open_air, pan(flop(k), 0.05 + 0.15 * k), at)
    for k in range(2):
        put(open_air, pan(SC2.sfx_inflate(0.95, 0.34), 0.05 + 0.2 * k), on["надулись"] + 0.4 * k)
    run = 2.6
    for k in range(int(run * 3)):
        for j, beat in enumerate((0, 3 / 8, 4 / 8, 7 / 8)):
            at = (k + beat) / 3
            if at < run:
                put(open_air, pan(under(hoof(j, 0.6), 1600), 0.1 - 0.95 * at / run), on["галоп"] + at, 1 - 0.75 * at / run)

    # Снова зал: Адеквит уходит за стену лиц, кресло взлетает, Луминара.
    leave = cue.noise["копытца"][1]
    for k in range(30):
        at = k * BEAT / 4 / 1.2
        put(hall, pan(hoof(k, 0.42 if k % 4 == 0 else 0.3), 0.1 + 0.7 * at / 4.7), leave + at, max(0.0, 0.85 - 0.18 * at))
    put(hall, pan(hover(2.4, up=True), 0.0, -0.7), on["взлёт"] - 0.2, 0.6)
    for at in cue.noise["луминара"]:
        put(hall, echo(choir("luminara", 1.3), "faces", 0.55), at - 0.03, 0.46)
    gates = cue.shot["ворота"]
    put(open_air, sparkles(cue.total - gates), gates)
    for k, m in enumerate((77, 79, 81, 84, 86, 89, 91, 93)):         # каждый вышедший котик — свой колокольчик
        put(open_air, pan(tone(m, 0.9, "bell", 0.06), -0.2 if k % 2 == 0 else 0.2), gates + 0.6 + k * 0.95)
    return open_air + echo(hall, "hall", 0.22)


# ------------------------------------------------------------------ ГОЛОСА
SPEECH = -20.0                   # речь, дБ
GAIN = {"f01a": -2, "f01b": -5, "f01c": -8, "f02a": -3.5, "f02b": -3, "f02c": -3, "a01": 0.5, "g03": -2}
SIDE = {"f01a": 0.5, "f01b": -0.4, "f01c": 0.55, "f02a": -0.5, "f02b": 0.5, "f02c": 0.1, "g": -0.08, "m": 0.08}
# Где звучит голос: у стены лиц — гулко, в видении — просторно, Адеквит — почти у микрофона.
PLACE = {"f": ("faces", 0.38), "a": ("hall", 0.09), "g": ("hall", 0.13), "m": ("hall", 0.17), "f01b": ("faces", 0.48),
         "f01c": ("faces", 0.6), "g04": ("air", 0.3), "g05": ("air", 0.24), "g06": ("air", 0.24), "m05": ("hall", 0.26), "m06": ("hall", 0.26)}


def speech(key):
    """Реплика, как она звучит на своём месте, стерео с хвостом эха."""
    dry = level(load(D3.VOICE / f"{key}.wav", "highpass=f=70"), SPEECH + GAIN.get(key, 0))
    where, wet = PLACE.get(key) or PLACE.get(key[0]) or ("hall", 0.0)
    sig = pan(np.concatenate([dry, np.zeros(int(1.6 * SR))]), SIDE.get(key, SIDE.get(key[0], 0.0)))
    return echo(sig, where, wet) if wet else sig


def voices(cue):
    out = np.zeros((int((cue.total + 3) * SR), 2))
    for key, at in cue.voice.items():
        put(out, speech(key), at)
    return out


# ------------------------------------------------------------------ СВЕДЕНИЕ
def stems(view, tail=0.0):
    """Дорожки фильма: голоса, музыка, шумы; tail — сколько секунд после фильма им ещё звучать.
    Звук самой игры не берём: там одни щелчки шагов, и мимо лап."""
    cue = Cue(view)
    parts = {"voice": voices(cue), "music": music(cue), "fx": noises(cue)}
    return cue, {name: fit(sig, int((cue.total + tail) * SR)) for name, sig in parts.items()}


def fit(sig, size):
    return sig[:size] if len(sig) >= size else np.concatenate([sig, np.zeros((size - len(sig), 2))])


VOLUME = {"voice": 1.25, "music": 0.6, "fx": 0.6}
DUCK = {"music": 0.54, "fx": 0.3}           # на сколько дорожка уходит вниз под голосом
LOUD = 0.95                      # громкость под −14 LUFS с запасом по истинному пику (tools/video/verify_export.py)


def balance(parts):
    """Дорожки на своих местах по громкости: под голосом остальное тише."""
    hop = SR // 100
    voice = parts["voice"]
    env = np.abs(voice[:len(voice) // hop * hop]).max(axis=1).reshape(-1, hop).max(axis=1)
    speaking = gaussian_filter1d(maximum_filter1d(np.clip(env / 0.05, 0, 1), 25), 9)
    speaking = np.interp(np.arange(len(voice)) / hop, np.arange(len(speaking)), speaking)[:, None]
    layers = {name: parts[name] * VOLUME[name] * (1 - DUCK.get(name, 0) * speaking) for name in VOLUME}
    gain = 0.6 * LOUD / max(np.percentile(np.abs(sum(layers.values())), 99.5), 1e-6)
    return {name: sig * gain for name, sig in layers.items()}


def mix(parts, chapters=()):
    """Сведение: дорожки вместе, пики — мягкий лимитер. chapters — [(секунда, имя)] для отчёта."""
    layers = balance(parts)
    out = sum(layers.values()) / LOUD
    high = np.abs(out) > 0.7
    out[high] = np.sign(out[high]) * (0.7 + 0.14 * np.tanh((np.abs(out[high]) - 0.7) / 0.14))
    out *= LOUD
    total = len(out) / SR
    for (at, name), (end, _next) in zip(chapters, list(chapters[1:]) + [(total, "")]):
        a, b = int(at * SR), int(end * SR)
        table = {**layers, "вместе": out}
        print(f"  {name:10s}" + "".join(f"  {key} {20 * math.log10(np.sqrt((sig[a:b] ** 2).mean()) + 1e-6):6.1f}" for key, sig in table.items()))
    return out


def save(sig, path):
    from scipy.io import wavfile
    path.parent.mkdir(parents=True, exist_ok=True)
    wavfile.write(str(path), SR, (np.clip(sig, -1, 1) * 32767).astype(np.int16))
    print(f"{path} — {len(sig) / SR:.2f} с")


if __name__ == "__main__":
    film_cue, film_parts = stems(sys.argv[1])
    save(mix(film_parts, sorted((at, name) for name, at in film_cue.shot.items())), D3.VID / "motion" / f"film_{sys.argv[1]}.wav")
