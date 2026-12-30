"""Звук прохождения «Кто стучит из-под земли?»: музыка, шумы, голоса и звук игры (docs/video_rust_story.md).

    python3 tools/video/rust_story_score.py wide          # videos/rust-story/parts/wide.wav
    python3 tools/video/rust_story_score.py tall          # вертикаль: videos/rust-story/parts/tall.wav
    python3 tools/video/rust_story_score.py wide stems    # и дорожки по отдельности рядом

Вся музыка выросла из стука самой игры. Снизу отвечают тремя ударами «соль, соль, до», а семь слогов поются гаммой до
мажор (engine/src/sound/synth.rs). Тема сыщиков — те же «соль, соль, до» над ля минором; когда загадка решена, под тремя
нотами встаёт до мажор, и выходит колыбельная. Темп около ста: каждая сцена чуть подтягивает его, чтобы кончиться ровно
на склейке. Инструменты — синтез на numpy, без чужих записей. Когда что звучит, знает монтажный лист (rust_story_cut.py).
"""
import functools
import math
import re
import subprocess
import sys

import numpy as np
from scipy.io import wavfile
from scipy.ndimage import gaussian_filter1d, maximum_filter1d, minimum_filter1d
from scipy.signal import resample_poly

import physics_env as ENV
import rust_story_cut as C
import rust_story_lines as L
import rust_story_pixel as P
import star2_score as SC2
import star3_score as SC3

SR, FPS, BEAT = SC3.SR, P.FPS, 0.6
clock, noise, band, under, edges, glide, pan, echo, put = (SC3.clock, SC3.noise, SC3.band, SC3.under, SC3.edges, SC3.glide, SC3.pan, SC3.echo, SC3.put)
SCALE = (72, 74, 76, 77, 79, 81, 83)            # семь слогов игры: ЛУ НА МИ РА МУР ЛЯ ВИ


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


# ------------------------------------------------------------------ КОГДА
class Cue:
    """Секунды фильма: метки дублей и реплики."""

    def __init__(self, cut):
        self.cut, self.total = cut, cut.total / FPS
        self.words = {}
        for at, key in cut.voices:
            self.words.setdefault(key, (at / FPS, (at + C.spoken(key)) / FPS))

    def at(self, take, mark, shift=0):
        """Секунда, на которой в кадре метка или кадр дубля."""
        for piece in self.cut.pieces:
            if piece.kind == "take" and piece.take == take:
                try:
                    frame = piece.frame(mark)
                except KeyError:
                    continue
                if piece.first <= frame < piece.last:
                    return (piece.on(frame) + shift) / FPS
        raise KeyError(f"{take}: {mark}")

    def say(self, key):
        return self.words[key][0]

    def done(self, key):
        return self.words[key][1]

    def pieces(self, name):
        """Куски одного дубля (или вида: board, title…): [(начало, конец)]."""
        return [(one.start / FPS, one.end / FPS) for one in self.cut.pieces if name in (one.kind, getattr(one, "take", None))]


# ------------------------------------------------------------------ ИНСТРУМЕНТЫ
def plucked(place, soft, fade, dark, count=24):
    """Обертоны щипка: place — где щипнули, soft — мягкость, fade — как быстро гаснет, dark — насколько верх гаснет раньше."""
    return tuple((k * math.sqrt(1 + 0.00012 * k * k), abs(math.sin(math.pi * k * place)) / k ** soft, fade * (1 + dark * (k - 1)))
                 for k in range(1, count + 1))


# инструмент: обертоны (во сколько раз выше, громкость, затухание), стук в начале (верх шума, громкость), дрожь, сколько звенит, сторона
TOOLS = {
    "bass": (plucked(0.28, 0.95, 2.0, 0.5, 16), (700, 0.35), 0, None, 0.0),
    "pizz": (plucked(0.17, 0.95, 7.0, 0.26), (2400, 0.2), 0, 0.7, -0.25),
    "harp": (plucked(0.42, 1.25, 1.9, 0.5), (1800, 0.05), 0, 2.2, -0.4),
    "vibe": (((1, 1, 1.5), (4, 0.2, 4.5), (10.3, 0.05, 16)), (1600, 0.05), 0.28, 2.0, 0.28),
    "marimba": (((1, 1, 7), (3.93, 0.28, 17), (9.6, 0.08, 38)), (1200, 0.12), 0, 0.7, 0.3),
    "box": (((1, 1, 2.8), (2, 0.2, 4), (3.01, 0.25, 6), (5.4, 0.09, 12)), (5000, 0.04), 0, 1.8, 0.4),
    "anvil": (((1, 0.6, 7), (2.76, 0.8, 9), (5.4, 0.5, 12), (8.9, 0.3, 18)), (5000, 0.2), 0, 0.7, -0.4),
}


@functools.lru_cache(maxsize=400)
def struck(kind, m, sec):
    """Нота, по которой ударили или которую щипнули: обертоны гаснут каждый по-своему."""
    rows, (top, thud), shiver, _ring, _side = TOOLS[kind]
    t, f = clock(sec), hz(m)
    haste = (f / 262) ** 0.3                    # высокие гаснут скорее низких
    out = sum(np.sin(2 * np.pi * ratio * f * t) * np.exp(-t * fade * haste) * gain for ratio, gain, fade in rows if ratio * f < 9000)
    if shiver:
        out *= 1 - shiver * (0.5 - 0.5 * np.cos(2 * np.pi * 5.1 * t))
    out *= np.clip(t / 0.003, 0, 1) / np.abs(out).max()
    start = min(len(out), int(0.03 * SR))
    out[:start] += (under(noise(0.03, m), top) * np.exp(-clock(0.03) * 140))[:start] * thud
    return (out * np.clip((sec - t) / min(0.08, sec / 3), 0, 1)).astype(np.float32)


@functools.lru_cache(maxsize=120)
def strings(m, sec):
    """Струнные: по три скрипки слева и справа, верх мягкий. Стерео."""
    t, f = clock(sec), hz(m)
    rng = np.random.default_rng(m)
    sides = []
    for _side in range(2):
        out = np.zeros(len(t))
        for detune in (-0.0032, 0.0, 0.0035):
            sway = 0.0025 * np.sin(2 * np.pi * rng.uniform(4.4, 5.6) * t + rng.uniform(0, 6.28))
            phase = 2 * np.pi * np.cumsum(f * (1 + detune + sway)) / SR
            for k in range(1, max(2, min(9, int(2400 / f)))):
                out += np.sin(k * phase + rng.uniform(0, 6.28)) / k ** 1.25
        sides.append(out)
    both = np.stack(sides, axis=1)
    return (edges(both / np.sqrt((both ** 2).mean()), min(0.5, sec * 0.3), min(0.7, sec * 0.35)) * 0.3).astype(np.float32)


@functools.lru_cache(maxsize=200)
def reed(m, sec):
    """Кларнет: нечётные обертоны, дыхание и дрожь к концу ноты."""
    t, f = clock(sec), hz(m)
    phase = 2 * np.pi * np.cumsum(f * (1 + 0.004 * np.sin(2 * np.pi * 5.2 * t) * np.clip((t - 0.25) / 0.3, 0, 1))) / SR
    out = sum(np.sin(k * phase) * gain for k, gain in ((1, 1), (2, 0.06), (3, 0.42), (4, 0.05), (5, 0.2), (7, 0.1), (9, 0.05)) if k * f < 7000)
    out = out * 0.6 + band(noise(sec, m)[:len(t)], 1500, 5000) * 0.03
    return edges(out, 0.04, 0.08).astype(np.float32)


def wah(notes, gap):
    """Тромбон с сурдиной: «уа, уа, уа, уа-а-а» — версия Кира не прошла."""
    out = np.zeros(int((gap * (len(notes) + 3) + 0.2) * SR))
    for n, m in enumerate(notes):
        last = n == len(notes) - 1
        sec = gap * (3.4 if last else 0.92)
        t = clock(sec)
        f = hz(m) * (1 - (0.05 * (t / sec) ** 2 if last else 0)) * (1 + 0.012 * np.sin(2 * np.pi * 5.5 * t) * last)
        mouth = 380 + 950 * (np.abs(np.sin(2 * np.pi * 2.6 * t)) if last else np.sin(np.pi * np.clip(t / sec, 0, 1)))
        phase = 2 * np.pi * np.cumsum(f) / SR
        sig = sum(np.sin(k * phase) * (np.exp(-((k * f - mouth) / 420) ** 2) + 0.05 / k) for k in range(1, 16))
        SC2.add(out, edges(sig, 0.03, 0.09), n * gap)
    return out * 0.35


# ------------------------------------------------------------------ УДАРНЫЕ
@functools.lru_cache(maxsize=4)
def snap(k=0):
    """Щелчок пальцами: сначала палец соскользнул, потом шлёпнул."""
    t = clock(0.14)
    hit = np.clip(t - 0.012, 0, None)
    body = band(noise(0.14, 11 + k), 1500, 4300) * np.exp(-hit * 65) * (t > 0.012) + 0.4 * np.sin(2 * np.pi * 2150 * t) * np.exp(-hit * 95) * (t > 0.012)
    return body + band(noise(0.14, 21 + k), 3000, 7000) * np.exp(-((t - 0.005) / 0.003) ** 2) * 0.25


@functools.lru_cache(maxsize=8)
def brush(k=0):
    t = clock(0.16)
    return band(noise(0.16, 31 + k), 3400, 10000) * np.clip(t / 0.015, 0, 1) * np.exp(-t * 26)


@functools.lru_cache(maxsize=8)
def shaker(k=0):
    t = clock(0.09)
    return band(noise(0.09, 41 + k), 6000, 12000) * np.sin(np.pi * t / 0.09) ** 2


@functools.lru_cache(maxsize=24)
def tuk(m, long=False):
    """Стук снизу: низкая нота с толчком земли. Обертоны слышны и на телефоне."""
    t = clock(1.3 if long else 0.7)
    phase = 2 * np.pi * np.cumsum(hz(m) * (1 + 0.8 * np.exp(-t * 55))) / SR
    body = (np.sin(phase) + 0.4 * np.sin(2 * phase) + 0.22 * np.sin(3 * phase) + 0.1 * np.sin(5 * phase)) * np.exp(-t * (3.6 if long else 7.5))
    return body * 0.6 + under(noise(len(t) / SR, m)[:len(t)], 260) * np.exp(-t * 20) * 1.2


@functools.lru_cache(maxsize=8)
def wood(m):
    """Деревянный кубик."""
    t = clock(0.12)
    return (np.sin(2 * np.pi * hz(m) * t) * np.exp(-t * 52) + 0.4 * np.sin(2 * np.pi * hz(m) * 2.4 * t) * np.exp(-t * 90))


def drumroll(sec, low=0.1, high=0.5):
    """Дробь: всё ближе."""
    out = np.zeros(int((sec + 0.3) * SR))
    count = int(sec / 0.075)
    for k in range(count):
        SC2.add(out, SC2.kick(1.0)[:int(0.16 * SR)] * 0.5 + brush(k % 4)[:int(0.16 * SR)] * 0.7, k * 0.075 + 0.004 * math.sin(k * 2.4))
    size = int(sec * SR)
    out[:size] *= low + (high - low) * (np.arange(size) / size) ** 1.8
    out[size:] *= high
    return out


def riser(sec, low=300, high=5200, seed=61):
    """Нарастающий ветер к склейке."""
    return edges(SC3.sweep(sec, low, high, seed) * (clock(sec)[:int(sec * SR)] / sec) ** 1.6, 0.05, 0.03)


# ------------------------------------------------------------------ НОТЫ
def knock(short, long, at=1.0):
    """Мотив игры: две коротких, одна длинная."""
    return [(at, short, 0.5), (at + 0.5, short, 0.5), (at + 1, long, 2.0)]


# Восемь тактов: бас по долям, аккорды (доля, ноты), мелодия (доля, нота, долей). Загадка — ля минор, ответ — до мажор.
MINOR = [
    ((45, 48, 52, 54), [(0, (57, 60, 64))], knock(67, 72)),
    ((55, 52, 48, 43), [(0, (55, 60, 64))], knock(67, 74)),
    ((41, 45, 48, 51), [(0, (57, 60, 63))], knock(69, 75)),
    ((40, 44, 47, 50), [(0, (56, 59, 62))], [(0, 76, 0.5), (0.5, 74, 0.5), (1, 71, 1), (2, 68, 1.5)]),
    ((45, 52, 48, 45), [(0, (57, 60, 64))], knock(69, 76)),
    ((50, 53, 57, 53), [(0, (57, 62, 65))], knock(69, 77)),
    ((47, 50, 52, 44), [(0, (57, 62, 65)), (2, (56, 62, 64))], [(0, 76, 0.5), (0.5, 74, 0.5), (1, 72, 0.5), (1.5, 71, 0.5), (2, 68, 1.5)]),
    ((45, None, None, None), [(0, (57, 60, 64))], [(0, 69, 1.5)]),
]
MAJOR = [
    ((48, 55, 52, 55), [(0, (60, 64, 67))], knock(67, 72)),
    ((47, 55, 50, 55), [(0, (59, 62, 67))], knock(67, 74)),
    ((45, 52, 48, 52), [(0, (57, 60, 64))], knock(69, 76)),
    ((41, 48, 45, 48), [(0, (57, 60, 64))], [(0, 76, 0.5), (0.5, 74, 0.5), (1, 72, 1), (2, 69, 1.5)]),
    ((40, 48, 43, 48), [(0, (60, 64, 67))], knock(67, 76)),
    ((41, 48, 45, 48), [(0, (60, 65, 69))], knock(69, 77)),
    ((43, 50, 47, 50), [(0, (59, 62, 65))], [(0, 79, 0.5), (0.5, 77, 0.5), (1, 74, 1), (2, 71, 1.5)]),
    ((48, None, None, None), [(0, (60, 64, 67))], [(0, 72, 1.5)]),
]
TUNES = {"vibe": 0, "box": 12, "marimba": 0, "reed": 0, "high": 12}


class Scene:
    """Кусок музыки: своя запись и свои часы в долях."""

    def __init__(self, sec, beat=BEAT):
        self.sec, self.beat = sec, beat
        self.sound = np.zeros((int((sec + 3) * SR), 2), np.float32)

    @classmethod
    def fit(cls, sec, even=2, beat=BEAT):
        """Темп подтянут так, чтобы в сцену легло целое число долей."""
        return cls(sec, sec / max(even, even * round(sec / beat / even)))

    def note(self, kind, at, m, beats=1.0, vol=0.2, side=None):
        second = at * self.beat
        if not -0.01 <= second < self.sec - 0.03 or not vol:
            return
        if kind == "strings":
            put(self.sound, strings(m, round(beats * self.beat * 20) / 20), second, vol)
        elif kind == "reed":
            put(self.sound, pan(reed(m, round(beats * self.beat * 40) / 40), 0.12 if side is None else side), second, vol)
        else:
            ring = TOOLS[kind][3] or max(0.2, round(beats * self.beat * 20) / 20)
            put(self.sound, pan(struck(kind, m, ring), TOOLS[kind][4] if side is None else side), second, vol)

    def hit(self, sig, at, vol=1.0, side=0.0):
        if -0.01 <= at * self.beat < self.sec - 0.03:
            put(self.sound, pan(sig, side), at * self.beat, vol)

    def play(self, book, bar=0, plan=None, start=0.0, **parts):
        """Тема по кругу с такта bar. parts — громкость партий; plan — [(секунда, партии)], если они меняются по ходу."""
        plan = [(-1.0, parts)] + sorted(plan or [], key=lambda row: row[0])
        for n in range(int((self.sec / self.beat - start) / 4) + 1):
            at = start + 4 * n
            now = lambda shift: next(row for second, row in reversed(plan) if second <= (at + shift) * self.beat + 1e-6)
            bass, chords, tune = (now(0).get("book") or book)[(bar + n) % 8]
            for q, m in enumerate(bass):
                part = now(q)
                if m:
                    self.note("bass", at + q, m, 0.92, part.get("bass", 0))
                notes = [row for when, row in chords if when <= q][-1]
                last = bass[1] is None
                if q % 2 and not last:
                    for m in notes:
                        self.note("pizz", at + q, m, 1, part.get("pizz", 0))
                    self.hit(snap(q // 2), at + q, part.get("snap", 0), 0.1)
                    self.note("anvil", at + q, 88, 1, part.get("anvil", 0))
                if q % 2 == 0:
                    self.hit(SC2.kick(1.0), at + q, part.get("kick", 0))
                for half in (0, 0.5):
                    part = now(q + half)
                    self.hit(brush((q * 2 + int(half * 2)) % 4), at + q + half, part.get("brush", 0) * (1.0 if half else 0.6), 0.25)
                    self.hit(shaker((q * 2 + int(half * 2)) % 4), at + q + half, part.get("shaker", 0) * (0.6 if half else 1.0), -0.3)
                    if part.get("harp"):
                        ladder = [notes[0], notes[1], notes[2], notes[0] + 12, notes[1] + 12, notes[0] + 12, notes[2], notes[1]]
                        self.note("harp", at + q + half, ladder[int(q * 2 + half * 2)], 1, part["harp"] * (1.0 if q % 2 == 0 and not half else 0.75))
            for k, (when, notes) in enumerate(chords):
                until = chords[k + 1][0] if k + 1 < len(chords) else 4
                for m in notes:
                    self.note("strings", at + when, m, (until - when) * 1.08, now(when).get("strings", 0))
            for when, m, beats in tune:
                for tool, shift in TUNES.items():
                    vol = now(when).get(tool, 0)
                    self.note("reed" if tool in ("reed", "high") else tool, at + when, m + shift, beats * (0.96 if tool in ("reed", "high") else 1.0), vol)
            if bass[1] is None and now(2).get("tuk"):
                for when, m in ((2, 43), (2.5, 43), (3, 48)):
                    self.hit(tuk(m, when == 3), at + when, now(2)["tuk"])
                    self.note("bass", at + when, m, 0.5 if when < 3 else 1.2, now(2)["tuk"] * 0.8)
        return self

    def mute(self, *holes):
        """Дыры в музыке, с от начала сцены: перед ударом игры — тишина."""
        t = np.arange(len(self.sound)) / SR
        for a, b in holes:
            i, j = max(0, int((a - 0.08) * SR)), min(len(t), int((b + 0.02) * SR))
            shape = 1 - np.clip((t[i:j] - a + 0.08) / 0.08, 0, 1) * np.clip((b + 0.02 - t[i:j]) / 0.02, 0, 1)
            self.sound[i:j] *= shape[:, None].astype(np.float32)
        return self


class Score:
    """Музыкальная дорожка фильма."""

    def __init__(self, cue):
        self.cue = cue
        self.bus = np.zeros((int((cue.total + 4) * SR), 2), np.float32)

    def lay(self, start, scene, vol=1.0, wet=0.13, fade=0.35, color=None):
        """Положить сцену с секунды start. fade — за сколько стихает хвост после склейки; color — обработка целиком."""
        sound = scene.sound
        end = int(scene.sec * SR)
        tail = np.exp(-np.arange(len(sound) - end) / SR * (3.5 / fade))
        sound[end:] *= tail[:, None].astype(np.float32)
        if color:
            sound = color(sound)
        put(self.bus, echo(sound, "hall", wet), start, vol)

    def mono(self, start, sig, vol=1.0, side=0.0, wet=0.12):
        """Отдельный звук с эхом."""
        long = np.concatenate([sig, np.zeros(int(1.2 * SR))])
        put(self.bus, echo(pan(long, side), "hall", wet), start, vol)

    def groove(self, start, stop, book, bar=0, holes=(), vol=1.0, even=2, wet=0.13, color=None, plan=None, beat=BEAT, **parts):
        """Тема от секунды start до stop; plan и holes — в секундах фильма."""
        scene = Scene.fit(stop - start, even, beat)
        scene.play(book, bar, plan=[(at - start, row) for at, row in plan or ()], **parts)
        scene.mute(*((a - start, b - start) for a, b in holes))
        self.lay(start, scene, vol, wet, color=color)

    def chord(self, start, sec, notes, vol=0.12, kind="strings"):
        """Один долгий аккорд."""
        scene = Scene(sec, 1.0)
        for m in notes:
            scene.note(kind, 0, m, sec * 1.02, vol)
        self.lay(start, scene, wet=0.2, fade=0.8)

    def tune(self, start, rows, kind="box", vol=0.2, pace=1.0, wet=0.25):
        """Несколько нот подряд: [(секунда, нота)]."""
        scene = Scene(rows[-1][0] * pace + 0.1, 1.0)
        for at, m in rows:
            scene.note(kind, at * pace, m, 1.0, vol)
        scene.sec += 2.2
        self.lay(start, scene, wet=wet, fade=1.5)


KNOCK = ((0, 0), (0.3, 0), (0.6, 5))            # соль, соль, до — в секундах и полутонах от соль


def motif(low=67, pace=1.0):
    return [(at * pace, low + step) for at, step in KNOCK]


def radio(sound):
    """Из динамика антенны: узкая полоса и чуть перегруза."""
    narrow = np.stack([band(sound[:, k], 380, 3300) for k in range(2)], axis=1)
    middle = narrow.mean(axis=1, keepdims=True) * 0.6 + narrow * 0.4
    return np.tanh(middle * 3.0) * 0.42


def sunk(sound):
    """Музыка с берега, когда уши под водой."""
    return np.stack([under(sound[:, k], 620) for k in range(2)], axis=1) * 1.1


# ------------------------------------------------------------------ ПАРТИИ И ОБЩИЕ СЦЕНЫ
SLEUTH = dict(bass=0.5, snap=0.16, pizz=0.1, vibe=0.2)
SUNNY = dict(bass=0.42, harp=0.13, pizz=0.07, shaker=0.12, marimba=0.13)
LULLABY = dict(harp=0.13, strings=0.11, box=0.13)
FULL = dict(bass=0.5, kick=0.42, snap=0.17, pizz=0.09, harp=0.09, brush=0.12, strings=0.07, reed=0.15, high=0.05, vibe=0.12, tuk=0.5)
# Крючок: три аккорда, по одному на реплику.
LAKE = ((45, 52, 57, 60), (41, 53, 57, 60), (40, 52, 56, 62))
# Семь имён: бас и аккорд под каждой ступенью гаммы.
RISE = (((47, 50, 55, 50), (59, 62, 67)), ((48, 52, 55, 52), (60, 64, 67)), ((41, 45, 48, 45), (60, 65, 69)), ((43, 48, 52, 48), (60, 64, 67)),
        ((41, 45, 48, 53), (60, 65, 69)), ((43, 47, 50, 53), (59, 62, 65)), ((48, 55, 52, 55), (60, 64, 67)))
# Семь писем: у каждого края свои инструменты.
COLORS = (dict(harp=0.12, box=0.12, strings=0.06), dict(marimba=0.22, bass=0.3, shaker=0.1), dict(bass=0.46, pizz=0.13, snap=0.1, brush=0.1),
          dict(strings=0.13, harp=0.1), dict(bass=0.4, kick=0.3, strings=0.1, reed=0.1), dict(book=MAJOR, strings=0.11, harp=0.11, box=0.13),
          dict(marimba=0.18, pizz=0.12, bass=0.42))
# Перекличка: аккорд под каждым именем.
UNDER_NAMES = ((48, 55, 60, 64), (47, 55, 59, 62), (45, 52, 60, 64), (41, 53, 57, 60), (40, 55, 60, 67), (41, 53, 60, 69), (43, 55, 59, 65))


def climb(score, names, steps, stop):
    """Семь имён: слоги идут вверх по гамме, с каждой ступенью — новый инструмент. steps — на какой ступени каждый кусок."""
    crowd = Scene.fit(stop - names[0][0], 4)
    for beat in range(round(crowd.sec / crowd.beat)):
        second = names[0][0] + beat * crowd.beat
        n = steps[max(k for k, (a, _b) in enumerate(names) if a <= second + 0.05)]
        walk, notes = RISE[n]
        crowd.note("bass", beat, walk[beat % 4], 0.9, 0.44)
        for half in (0, 1):
            if n >= 1:
                crowd.note("harp", beat + half / 2, (*notes, notes[0] + 12)[(beat * 2 + half) % 4], 1, 0.12)
            if n >= 4:
                crowd.hit(brush(half), beat + half / 2, 0.08 + 0.05 * half, 0.25)
        if beat % 2 and n >= 3:
            crowd.hit(snap(), beat, 0.17, 0.1)
        if beat % 2 == 0 and n >= 4:
            crowd.hit(SC2.kick(1.0), beat, 0.36)
        if beat % 2 == 0 and n >= 2:
            for m in notes:
                crowd.note("strings", beat, m, 2.1, 0.09 + 0.01 * n)
        if beat % 4 == 1 and n >= 5:
            for when, m, beats in knock(notes[2], notes[0] + 12, 0):
                crowd.note("reed", beat + when, m, beats, 0.13)
    score.lay(names[0][0], crowd)


def dawn(score, face, stop):
    """Нитка замкнулась в мордочку: большой светлый аккорд с хором, искры и те же три ноты."""
    shine = Scene(stop - face, 1.0)
    for m in (36, 48, 55, 60, 64, 67, 72, 76):
        shine.note("strings", 0, m, shine.sec, 0.13)
    for k, m in enumerate((67, 71, 74)):
        put(shine.sound, pan(SC3.aah(m, shine.sec, 0.05, k), (-0.5, 0, 0.5)[k]), 0.1)
    score.lay(face, shine, wet=0.3, fade=0.8)
    score.mono(face, SC3.shimmer((72, 76, 79, 83, 84, 88, 91, 96), 0.08, 0.1), 1.0, 0.15)
    score.tune(face + 0.9, motif(79), "box", 0.2)


# ------------------------------------------------------------------ МУЗЫКА ПОЛНОГО РОЛИКА
def wide_music(cue):
    score = Score(cue)
    at, say, done = cue.at, cue.say, cue.done
    groove, chord, tune = score.groove, score.chord, score.tune

    # Крючок: озеро ночью, внизу медленное сердце.
    title = cue.pieces("title")[0]
    cuts = (0.0, say("h02"), say("h03"), title[0])
    for k, notes in enumerate(LAKE):
        chord(cuts[k], cuts[k + 1] - cuts[k], notes, 0.13)
    tune(2.9, motif(79, 1.5), "box", 0.09)
    score.mono(title[0] - 1.5, riser(1.5), 0.25)
    chord(title[0] + 96 / FPS, 0.9, (57, 60, 64, 67), 0.12, "pizz")
    tune(title[0] + 96 / FPS, [(0, 64), (0.3, 67), (0.6, 69)], "vibe", 0.16)

    # Меню и первый день.
    menu = cue.pieces("menu")[0]
    rap = at("menu", "say:m04", 116)
    groove(*menu, MINOR, even=4, holes=[(rap - 0.15, rap + 1.25)], bass=0.5, snap=0.15,
           plan=[(menu[0] + 4.8, dict(bass=0.5, snap=0.15, pizz=0.1)), (say("m05"), dict(SLEUTH, brush=0.09)),
                 (at("menu", "lavender"), dict(SLEUTH, brush=0.09, marimba=0.1))])
    day = cue.pieces("first_day")
    groove(day[0][0], day[-1][1], MAJOR, even=4, **SUNNY)

    # Вечер. Перед каждым стуком музыка замолкает.
    ask, answer, silly = at("evening", 1129), say("b07"), at("evening", 1882)
    groove(at("evening", 0), ask - 0.35, MINOR, even=4, strings=0.12, box=0.07,
           plan=[(say("b13"), dict(pizz=0.11, bass=0.34, box=0.05)), (say("b04"), dict(SLEUTH, vibe=0.0, strings=0.06))])
    score.mono(say("b04") - 0.05, wood(50), 0.5)
    groove(answer, silly - 0.1, MINOR, **dict(SLEUTH, kick=0.4, brush=0.13, bass=0.55, vibe=0.24))
    laugh, stamp = say("b10"), (cue.say("b12") * FPS + 74 + 7) / FPS
    end = cue.pieces("evening")[-1][1]
    groove(laugh, end, MAJOR, bar=4, holes=[(stamp, end + 3)], bass=0.5, pizz=0.11, snap=0.16, marimba=0.2, brush=0.1)
    score.mono(stamp + 0.14, wah((60, 59, 58, 57), 0.19), 0.5, -0.2)

    # Опрос: у каждого свидетеля свой голос в оркестре.
    folk = cue.pieces("folk")
    groove(folk[0][0], folk[3][0], MINOR, bass=0.5, snap=0.16, pizz=0.1,
           plan=[(say("c11"), dict(bass=0.42, snap=0.13, pizz=0.08, box=0.1)), (folk[1][0], dict(bass=0.5, snap=0.12, pizz=0.1, anvil=0.1, vibe=0.12)),
                 (say("c03"), dict(SLEUTH, brush=0.1)), (folk[2][0], dict(bass=0.46, shaker=0.11))])
    groove(folk[3][0], folk[4][0], MINOR, bar=4, harp=0.12, strings=0.1, box=0.09)
    groove(folk[4][0], say("c15"), MAJOR, bar=4, **SUNNY)
    old = Scene((say("c06") - say("c15")), (say("c06") - say("c15")) / 16)      # тема Зелёнчика из «Звёздного зёрнышка»
    for bar, (root, notes) in enumerate(((48, (60, 64, 67)), (43, (59, 62, 67)), (45, (60, 64, 69)), (41, (57, 60, 65)))):
        for m in notes:
            old.note("strings", 4 * bar, m, 4.2, 0.1)
        for q in range(8 if bar < 2 else 0):
            old.note("harp", 4 * bar + q / 2, (*notes, notes[0] + 12, notes[2], notes[1], notes[0], notes[1])[q], 1, 0.09)
        old.note("bass", 4 * bar, root, 3.5, 0.26)
        beat = 0
        for m, beats in SC2.THEME_MAJOR[bar]:
            old.note("box", 4 * bar + beat, m - 5, beats, 0.22)
            beat += beats
    score.lay(say("c15"), old, wet=0.2)
    groove(say("c06"), folk[-1][1], MINOR, bar=6, **dict(SLEUTH, kick=0.36, brush=0.12))

    # Подарок: росток, антенна с радио, луч.
    gift = cue.pieces("gift")
    groove(*gift[0], MAJOR, **dict(LULLABY, bass=0.2))
    groove(*gift[1], MAJOR, color=radio, bass=0.6, pizz=0.16, snap=0.2, reed=0.26, brush=0.16)
    groove(*gift[2], MAJOR, bar=4, bass=0.45, pizz=0.12, marimba=0.12, shaker=0.1)
    grown = at("gift", "grown")
    chord(gift[3][0], grown - gift[3][0], (48, 55, 60, 64), 0.09)
    sprout = [36, 43, 48, 52, 55, 60, 62, 64, 67, 69, 71, 72, 74, 76, 79, 81, 83, 84]
    tune(gift[3][0] + 0.2, [(k * (grown - gift[3][0] - 0.2) / len(sprout), m) for k, m in enumerate(sprout)], "harp", 0.17)
    chord(grown, gift[3][1] - grown, (48, 60, 64, 67, 72), 0.12)
    score.mono(grown, SC3.shimmer((84, 88, 91, 96), 0.07, 0.09), 0.9, 0.2)
    groove(*gift[4], MAJOR, bar=2, **dict(LULLABY, bass=0.24))

    # Озеро: под водой музыка глухая, перед лапой её нет.
    lake = cue.pieces("lake")
    chord(lake[0][0], lake[0][1] - lake[0][0], (45, 52, 60, 64), 0.12)
    tune(lake[0][0] + 0.9, motif(67, 1.2), "vibe", 0.14)
    groove(lake[1][0], lake[2][0], MAJOR, color=sunk, bass=0.6, pizz=0.18, marimba=0.24, snap=0.24)
    fall = [76 - k for k in range(25)]
    tune(lake[2][0] + 0.2, [(0.05 * k + 0.0042 * k * k, m) for k, m in enumerate(fall)], "pizz", 0.14)
    paw, song, grove = lake[3][0], at("lake", "mask"), at("lake", "grove")
    chord(paw, say("f07") - paw, (33, 45, 52, 59), 0.15)
    groove(say("f07"), song, MAJOR, bar=2, strings=0.12, harp=0.1, box=0.1, bass=0.2)
    chord(song, grove - song, (48, 55, 60), 0.08)
    score.mono(grove, SC3.shimmer((72, 76, 79, 84, 88, 91), 0.06, 0.1), 0.9, 0.2)
    groove(grove, lake[3][1], MAJOR, bar=4, **dict(LULLABY, bass=0.42, kick=0.28, reed=0.14, harp=0.15))

    # Семь имён.
    names = cue.pieces("names")
    climb(score, names, range(7), say("g03") - 0.15)
    tune(say("g03") + 0.1, [(0, 79), (0.9, 76)], "vibe", 0.17)
    groove(say("g04"), names[-1][1], MINOR, bar=6, bass=0.46, snap=0.15, pizz=0.1)

    # Котолёт.
    flight = cue.pieces("flight")
    launch, count = flight[-1][0], say("count")
    groove(flight[0][0], count, MAJOR, bar=2, **dict(SUNNY, snap=0.15, kick=0.3))
    score.mono(launch - 1.7, riser(1.7), 0.5)
    score.mono(launch - 1.7, drumroll(1.65), 0.5)
    groove(launch, flight[-1][1], MAJOR, **FULL)
    score.mono(launch, SC2.crash(0.4), 0.7)

    # Семь писем: на доске шаги сыщика, в каждом краю свой инструмент.
    boards, letters = cue.pieces("board"), cue.pieces("letters")
    last = [row for row in boards if row[0] < cue.pieces("truth")[0][0]][-1]
    look = dict(SLEUTH, vibe=0.17, box=0.0)
    plan = [(a, look) for a, _b in boards if a < last[0]]
    plan += [(letters[2 * n + 1][0] - 0.1, row) for n, row in enumerate(COLORS)]
    plan += [(a, dict(kick=0.3, brush=0.12, bass=0.4)) for a, _b in letters[::2]]
    groove(boards[0][0], last[0], MINOR, even=4, plan=plan, **look)
    face = say("j10") + 176 / FPS
    chord(last[0], face - last[0], (45, 57, 64), 0.09)
    tune(say("j10") + 0.4, [(k * 0.3, m) for k, m in enumerate((69, 71, 72, 74, 76, 77, 79))], "harp", 0.13)
    dawn(score, face, cue.pieces("truth")[0][0])

    # Разгадка: те же три ноты, но теперь мажор.
    truth = cue.pieces("truth")[0]
    groove(truth[0], say("k02") - 0.05, MAJOR, bar=3, **dict(LULLABY, bass=0.26))
    chord(say("k02"), 1.0, (53, 57, 60, 66), 0.16, "pizz")
    groove(say("k03"), say("k05"), MAJOR, bass=0.5, pizz=0.11, snap=0.15, marimba=0.17, brush=0.09)
    groove(say("k05"), say("k06"), MAJOR, bar=4, beat=0.75, strings=0.13, box=0.14, harp=0.08)
    groove(say("k06"), truth[1], MAJOR, bar=6, bass=0.48, pizz=0.12, marimba=0.16, snap=0.13)

    # Перекличка: имена поднимаются по гамме, аккорд идёт за каждым.
    roll = cue.pieces("rollcall")
    groove(roll[0][0], roll[2][0], MINOR, strings=0.12, bass=0.3, shaker=0.08, plan=[(roll[1][0], dict(strings=0.12, bass=0.42, kick=0.34, brush=0.12))])
    score.mono(roll[2][0] - 2.4, riser(2.4), 0.4)
    calls = [at("rollcall", f) for f in (923, 993, 1061, 1185, 1253, 1323, 1391)] + [at("rollcall", 1600) + 0.75]
    for k, notes in enumerate(UNDER_NAMES):
        chord(calls[k], calls[k + 1] - calls[k], notes, 0.1 + 0.008 * k)
        for m in notes[:1]:
            tune(calls[k], [(0, m + 12)], "harp", 0.14)
    eighth = at("rollcall", "say:eighth")
    groove(say("l03"), eighth, MAJOR, bar=4, **dict(FULL, tuk=0, reed=0.18))
    tim = at("rollcall", "say:murtim")
    groove(tim, say("l05"), MAJOR, bar=3, beat=0.65, strings=0.12, box=0.13, harp=0.09)
    groove(say("l05"), roll[-1][1], MAJOR, bar=6, bass=0.48, pizz=0.12, marimba=0.17, snap=0.15)

    # Точка сбора: колыбельная. «Это я стучал!» — три ноты и больше ничего.
    meeting = cue.pieces("meeting")
    met, me = at("meeting", "tim"), at("meeting", "say:n12")
    groove(meeting[0][0], met, MAJOR, even=4, **LULLABY, plan=[(meeting[1][0], dict(LULLABY, bass=0.3, reed=0.09))])
    chord(met, me - met, (53, 57, 60, 65), 0.1)
    tune(cue.done("n12") + 0.05, motif(79), "box", 0.22)
    chord(cue.done("n12"), meeting[2][0] - cue.done("n12"), (48, 55, 60, 64), 0.09)
    groove(meeting[2][0], meeting[4][0], MAJOR, bar=2, even=4, harp=0.13, strings=0.11, reed=0.1, bass=0.28)
    dark = at("meeting", 2070)
    chord(meeting[4][0], say("n15") - meeting[4][0], (48, 55, 60, 64), 0.09)
    groove(say("n15"), dark, MAJOR, bar=4, harp=0.12, strings=0.1, box=0.12)
    tune(at("meeting", 2089), [(0, 91), (27 / FPS, 91), (55 / FPS, 96)], "box", 0.13)
    chord(say("n16"), say("n03") - say("n16"), (57, 62, 67, 72), 0.1)
    tune(say("n16") + 0.2, motif(91, 1.6), "box", 0.09)
    groove(say("n03"), meeting[-1][1], MINOR, bar=6, kick=0.4, bass=0.55, brush=0.13, pizz=0.14)

    # Звезда без имени.
    star, name = cue.pieces("star_knock")[0], cue.pieces("star_name")[0]
    chord(star[0], at("star_knock", 200) - star[0], (57, 64, 69, 72), 0.1)
    tune(star[0] + 0.5, [(k * 0.45, m) for k, m in enumerate((88, 84, 91, 86, 83))], "box", 0.07)
    groove(say("o02"), star[1], MAJOR, bar=4, harp=0.15, strings=0.08, shaker=0.1, bass=0.36)
    oops = at("star_name", 829)
    groove(name[0], say("o04"), MAJOR, bar=4, bass=0.45, pizz=0.12, harp=0.1, shaker=0.08)
    score.mono(say("o05"), drumroll(oops - say("o05")), 0.55)
    score.mono(done("o06") + 0.05, wah((60, 59, 58, 57), 0.17), 0.45, -0.2)

    # К звезде: взлёт, поиск на слух, новый друг.
    trip = cue.pieces("star_flight")
    up = at("star_flight", 620)
    groove(trip[0][0], up - 0.1, MAJOR, bar=6, bass=0.42, pizz=0.1, shaker=0.12)
    score.mono(up - 1.6, riser(1.6), 0.5)
    groove(up, trip[1][1], MAJOR, **FULL)
    score.mono(up, SC2.crash(0.4), 0.7)
    land = cue.pieces("star_land")
    edge, ouch = at("star_land", "fall"), at("star_land", 345)
    ping, gap = land[0][0] + 0.7, 0.95
    while ping < edge - 0.05:
        near = (ping - land[0][0]) / (edge - land[0][0])
        tune(ping, [(0, 79 if near < 0.55 else 84)], "marimba", 0.12 + 0.12 * near)
        ping += gap
        gap = max(0.16, gap * 0.86)
    t = clock(ouch - edge)
    score.mono(edge, edges(glide(1500 * np.exp(-t * 2.6)), 0.02, 0.04), 0.2, 0.2)
    groove(*land[1], MAJOR, beat=0.4, bar=4, bass=0.42, pizz=0.13, marimba=0.17, shaker=0.12)
    waltz(score, land[2][0], land[2][1], 6, "marimba")
    groove(*land[3], MINOR, bass=0.42, vibe=0.2, strings=0.07)
    chord(land[3][1], 1.6, (53, 57, 60, 66), 0.17, "pizz")
    groove(land[4][0], land[4][1], MAJOR, bar=2, **LULLABY)
    bell = cue.pieces("bell")[0]
    chord(bell[0], bell[1] - bell[0], (48, 55, 60, 64), 0.1)
    tune(done("o14") + 0.1, motif(79, 1.3), "box", 0.16)

    # Театр: шкатулка на три четверти.
    stage = cue.pieces("theater")
    ready = say("q02")
    groove(stage[0][0], ready - 1.35, MAJOR, bar=4, harp=0.12, pizz=0.08, bass=0.3)
    score.mono(ready - 1.4, drumroll(1.35), 0.5)
    chord(ready, 1.4, (48, 60, 64, 67, 72), 0.14, "pizz")
    score.mono(ready, SC2.crash(0.3), 0.6)
    waltz(score, stage[1][0], stage[-1][1], 20, "box")

    # Финал: колыбельная, потом вся компания. Стук в дверь — в тишине.
    home = cue.pieces("final")[0]
    chord(home[0], say("r01") - home[0], (48, 55, 60, 64, 67), 0.12)
    groove(say("r01"), say("r03"), MAJOR, even=4, **dict(LULLABY, bass=0.3, reed=0.1))
    groove(say("r03"), say("r05"), MAJOR, bar=2, bass=0.46, pizz=0.11, snap=0.15, marimba=0.15, shaker=0.11)
    like = (cue.say("r06") * FPS + 100) / FPS
    groove(say("r05"), at("final", "door") - 0.25, MAJOR, holes=[(like - 0.12, like + 1.5)], **dict(FULL, tuk=0.4))
    stamp = (cue.say("r09") * FPS + 50 + 53) / FPS
    score.mono(home[1] - 1.0, drumroll(0.95), 0.5)
    score.mono(stamp, SC3.shimmer((79, 84, 88), 0.06, 0.12), 0.8)
    outro(score, cue.pieces("outro")[0])
    return score.bus


def waltz(score, start, stop, bars, tool):
    """Шкатулка на три четверти: бас — раз, щипки — два-три, наверху те же три ноты."""
    scene = Scene(stop - start, (stop - start) / bars / 3)
    for bar in range(bars):
        bass, chords, tune = MAJOR[7 if bar == bars - 1 else bar % 8]
        notes, at = chords[0][1], 3 * bar
        scene.note("bass", at, bass[0], 2.2, 0.42)
        for beat in (1, 2):
            for m in notes:
                scene.note("pizz", at + beat, m, 1, 0.085)
        if len(tune) == 3:
            for when, m, beats in ((0, tune[0][1], 0.5), (0.5, tune[1][1], 0.5), (1, tune[2][1], 2)):
                scene.note(tool, at + when, m + TUNES[tool], beats, 0.2)
        else:
            for beat, row in enumerate(tune[:4]):
                scene.note(tool, at + beat * 3 / max(3, len(tune[:4])), row[1] + TUNES[tool], 1, 0.18)
    score.lay(start, scene, wet=0.18)


def outro(score, span):
    """Концовка: котики прыгают в ритме стука, последний аккорд звенит до титра."""
    start, stop = span
    scene = Scene(stop - start, BEAT).play(MAJOR, 4, plan=[(12 * BEAT - 0.01, {})], **dict(FULL, tuk=0))
    last = ((36, "bass", 0.5), (48, "strings", 0.1), (60, "vibe", 0.16), (64, "vibe", 0.14), (67, "vibe", 0.14), (72, "box", 0.16), (84, "box", 0.1))
    for m, kind, vol in last:
        scene.note(kind, 12, m, 3.0, vol)
    for when, m in ((13, 43), (13.5, 43), (14, 48)):
        scene.hit(tuk(m, when == 14), when, 0.45)
        scene.note("marimba", when, m + 24, 1, 0.2)
    score.lay(start, scene, 0.78, wet=0.2)


# ------------------------------------------------------------------ МУЗЫКА ВЕРТИКАЛИ
def tall_music(cue):
    """Та же музыка короче: каждая сцена — одна-две фразы, перед стуком по-прежнему тишина."""
    score = Score(cue)
    at, say, done = cue.at, cue.say, cue.done
    groove, chord, tune = score.groove, score.chord, score.tune

    # Крючок, титр, планета котиков.
    title, day = cue.pieces("title")[0], cue.pieces("first_day")[0]
    cuts = (0.0, say("h02"), say("h03"), title[0])
    for k, notes in enumerate(LAKE):
        chord(cuts[k], cuts[k + 1] - cuts[k], notes, 0.13)
    tune(2.5, motif(79, 1.3), "box", 0.09)
    score.mono(title[0] - 1.4, riser(1.4), 0.25)
    chord(title[0] + 80 / FPS, 0.7, (57, 60, 64, 67), 0.12, "pizz")
    groove(*day, MAJOR, even=4, **SUNNY)

    # Вечер: на стук и ответ музыка замолкает.
    evening, ask = cue.pieces("evening"), at("evening", 1129)
    groove(evening[0][0], ask - 0.35, MINOR, even=4, strings=0.12, box=0.07, plan=[(say("b03"), dict(pizz=0.11, bass=0.36, box=0.05))])
    stamp = (say("b12") * FPS + 74 + 7) / FPS
    groove(say("b07"), stamp, MINOR, **dict(SLEUTH, kick=0.4, brush=0.13, bass=0.55, vibe=0.24))
    score.mono(stamp + 0.14, wah((60, 59, 58, 57), 0.17), 0.5, -0.2)

    # Подарок: росток вырос — гамма добежала доверху.
    gift, grown = cue.pieces("gift"), at("gift", "grown")
    groove(gift[0][0], gift[2][0], MAJOR, **dict(LULLABY, bass=0.24))
    sprout = (48, 52, 55, 60, 64, 67, 72, 76, 79, 84)
    chord(gift[2][0], grown - gift[2][0], (48, 55, 60, 64), 0.09)
    tune(gift[2][0], [(k * (grown - gift[2][0]) / len(sprout), m) for k, m in enumerate(sprout)], "harp", 0.17)
    chord(grown, gift[3][1] - grown, (48, 60, 64, 67, 72), 0.12)
    score.mono(grown, SC3.shimmer((84, 88, 91, 96), 0.07, 0.09), 0.9, 0.2)

    # Лапа: внизу гудит, потом понятно, что она добрая.
    lake, song, grove = cue.pieces("lake"), at("lake", "mask"), at("lake", "grove")
    chord(lake[0][0], say("s05") - lake[0][0], (33, 45, 52, 59), 0.15)
    groove(say("s05"), song, MAJOR, bar=2, strings=0.12, harp=0.1, box=0.1, bass=0.2)
    chord(song, grove - song, (48, 55, 60), 0.08)
    score.mono(grove, SC3.shimmer((72, 76, 79, 84, 88, 91), 0.06, 0.1), 0.9, 0.2)
    groove(grove, lake[1][1], MAJOR, bar=4, **dict(LULLABY, bass=0.42, kick=0.28, reed=0.14, harp=0.15))

    # Семь имён и котолёт.
    names, flight = cue.pieces("names"), cue.pieces("flight")
    climb(score, names, (0, 2, 4, 5, 6), say("g03") - 0.15)
    tune(say("g03") + 0.1, [(0, 79), (0.9, 76)], "vibe", 0.17)
    launch = flight[1][0]
    groove(flight[0][0], launch, MAJOR, bar=2, **dict(SUNNY, snap=0.15, kick=0.3))
    score.mono(launch - 1.3, riser(1.3), 0.5)
    score.mono(launch - 1.3, drumroll(1.25), 0.5)
    groove(*flight[1], MAJOR, **FULL)
    score.mono(launch, SC2.crash(0.4), 0.7)

    # Семь писем подряд, потом доска: нитка замыкается в мордочку.
    letters, board, truth = cue.pieces("letters"), cue.pieces("board")[0], cue.pieces("truth")[0]
    base = dict(bass=0.44, snap=0.12, pizz=0.07)
    groove(letters[0][0], board[0], MINOR, even=4, plan=[(a, dict(base, **row)) for (a, _b), row in zip(letters, COLORS)], **SLEUTH)
    face = say("j10") + 176 / FPS
    chord(board[0], face - board[0], (45, 57, 64), 0.09)
    tune(say("j10") + 0.4, [(k * 0.3, m) for k, m in enumerate((69, 71, 72, 74, 76, 77, 79))], "harp", 0.13)
    dawn(score, face, truth[0])

    # Разгадка.
    chord(say("k02"), 1.0, (53, 57, 60, 66), 0.16, "pizz")
    groove(say("k03"), say("k05"), MAJOR, bass=0.5, pizz=0.11, snap=0.15, marimba=0.17, brush=0.09)
    groove(say("k05"), say("k06"), MAJOR, bar=4, beat=0.75, strings=0.13, box=0.14, harp=0.08)
    groove(say("k06"), truth[1], MAJOR, bar=6, bass=0.48, pizz=0.12, marimba=0.16, snap=0.13)

    # Перекличка: семь быстрых аккордов, котёнок запел — все вместе.
    roll, meeting = cue.pieces("rollcall"), cue.pieces("meeting")[0]
    groove(*roll[0], MINOR, strings=0.12, bass=0.4, kick=0.3, brush=0.1)
    score.mono(roll[1][0] - 1.2, riser(1.2), 0.4)
    calls = [at("rollcall", f) for f in (923, 993, 1061, 1185, 1253, 1323, 1391)] + [say("l14")]
    for k, notes in enumerate(UNDER_NAMES):
        chord(calls[k], calls[k + 1] - calls[k], notes, 0.1 + 0.008 * k)
        tune(calls[k], [(0, notes[0] + 12)], "harp", 0.16)
    chord(calls[-1], say("l03") - calls[-1], (48, 55, 60, 64), 0.08)
    groove(say("l03"), roll[-1][1], MAJOR, bar=4, **dict(FULL, tuk=0, reed=0.18))
    chord(meeting[0], done("n12") - meeting[0], (53, 57, 60, 65), 0.1)
    tune(done("n12") + 0.05, motif(79), "box", 0.22)
    groove(done("n12"), meeting[1], MAJOR, harp=0.1, strings=0.11, bass=0.25)

    # Звезда без имени: Кир доигрался.
    tap, wish, oops = at("star_knock", 213), cue.pieces("star_name")[0][0], at("star_name", 829)
    sky = cue.pieces("star_knock")[0][0]
    chord(sky, tap - 0.1 - sky, (57, 64, 69, 72), 0.1)
    tune(sky + 0.3, [(k * 0.4, m) for k, m in enumerate((88, 84, 91, 86, 83))], "box", 0.07)
    groove(say("o02"), say("o04"), MAJOR, bar=4, even=4, harp=0.15, strings=0.08, shaker=0.1, bass=0.36,
           plan=[(wish, dict(bass=0.45, pizz=0.12, harp=0.1, shaker=0.08))])
    score.mono(say("o05"), drumroll(oops - say("o05")), 0.55)
    score.mono(oops + 0.12, wah((60, 59, 58, 57), 0.15), 0.45, -0.2)

    # Ушки на небе; лайк и стук в дверь — в тишине; «мама» — последний аккорд.
    home, like = cue.pieces("final"), (say("r06") * FPS + 100) / FPS
    groove(home[0][0], like - 0.1, MAJOR, even=4, plan=[(say("r06"), dict(FULL, tuk=0))], **dict(LULLABY, bass=0.3, reed=0.1))
    chord(home[3][0], say("r11") - 0.25 - home[3][0], (45, 57, 64), 0.07)
    stamp = (say("r09") * FPS + 50 + 53) / FPS
    groove(say("r11"), stamp, MAJOR, bar=4, harp=0.12, strings=0.1, bass=0.34, pizz=0.09)
    score.mono(stamp, SC3.shimmer((79, 84, 88), 0.06, 0.12), 0.8)
    chord(stamp, cue.total - stamp, (48, 55, 60, 64, 72), 0.12)
    chord(stamp, 1.4, (36, 60, 64, 67), 0.2, "pizz")
    tune(stamp + 0.25, motif(79), "box", 0.2)
    return score.bus


# ------------------------------------------------------------------ ШУМЫ НАКЛАДОК
def pop(f=420):
    t = clock(0.07)
    return glide(f * (1 + 1.4 * t / 0.07)) * np.sin(np.pi * t / 0.07) ** 0.7


@functools.lru_cache(maxsize=8)
def typed(k):
    """Клавиша печатной машинки."""
    t = clock(0.05)
    return band(noise(0.05, 71 + k), 1800, 6000) * np.exp(-t * 190) + 0.5 * np.sin(2 * np.pi * (210 + 14 * k) * t) * np.exp(-t * 120)


def thud():
    """Штамп по столу: удар, бумага, чернила."""
    t = clock(0.4)
    return glide(62 + 120 * np.exp(-t * 40)) * np.exp(-t * 14) + band(noise(0.4, 81), 700, 3600) * np.exp(-t * 55) * 0.8


def slap():
    """Снимок пришлёпнули к доске, булавка вошла в пробку."""
    t = clock(0.22)
    return band(noise(0.22, 82), 900, 5200) * np.exp(-t * 60) + 0.8 * np.sin(2 * np.pi * 190 * t) * np.exp(-t * 45)


def scribble(sec, seed):
    """Карандаш."""
    t = clock(sec)
    stroke = np.clip(np.sin(2 * np.pi * 7.5 * t + 0.6 * np.sin(2 * np.pi * 2.3 * t)), 0, 1)
    return edges(band(noise(sec, seed), 2400, 6500) * stroke, 0.02, 0.05)


def marker(sec=0.3):
    """Красный фломастер: круг с нажимом."""
    t = clock(sec)
    return edges(band(noise(sec, 84), 1700, 5200) * (0.6 + 0.4 * np.sin(np.pi * t / sec)) + 0.1 * glide(1700 + 500 * t / sec), 0.02, 0.06)


def paper(sec=0.22, seed=85):
    t = clock(sec)
    return band(noise(sec, seed), 1500, 7500) * np.sin(np.pi * t / sec) ** 2 * (0.7 + 0.3 * np.sin(2 * np.pi * 31 * t))


def whip(sec=0.24, down=False, seed=86):
    """Взмах: накладка пролетела."""
    low, high = (2600, 420) if down else (420, 2600)
    return SC3.sweep(sec, low, high, seed, 1.0) * np.sin(np.pi * clock(sec) / sec) ** 1.5


def shutter():
    """Щелчок фотоаппарата: шторка туда и обратно."""
    out = np.zeros(int(0.2 * SR))
    for at, vol in ((0.0, 1.0), (0.075, 0.7)):
        t = clock(0.05)
        SC2.add(out, (band(noise(0.05, 87), 1600, 7000) * np.exp(-t * 130) + 0.4 * np.sin(2 * np.pi * 420 * t) * np.exp(-t * 90)) * vol, at)
    return out


def tape(sec):
    """Перемотка: лента щебечет."""
    t = clock(sec)
    chirps = glide(1500 + 900 * np.sin(2 * np.pi * 9 * t) + 500 * np.sin(2 * np.pi * 23.7 * t))
    return edges((chirps * 0.5 + band(noise(sec, 88), 1500, 5000)) * (0.55 + 0.45 * np.sin(2 * np.pi * 14 * t)), 0.08, 0.12)


def rap(k):
    """Кулачком в дверь."""
    t = clock(0.3)
    return (np.sin(2 * np.pi * (132 + 6 * (k % 3)) * t) * np.exp(-t * 26) + 0.6 * np.sin(2 * np.pi * 318 * t) * np.exp(-t * 48)
            + under(noise(0.3, 91 + k), 1300) * np.exp(-t * 70))


def creak(sec=0.7):
    """Дверь приоткрылась."""
    t = clock(sec)
    rub = (np.sin(2 * np.pi * np.cumsum(26 + 30 * t / sec) / SR) > 0.6).astype(float)
    return edges(under(rub * glide(330 + 240 * t / sec), 2600) + 0.3 * band(noise(sec, 96), 500, 1500) * rub, 0.05, 0.25)


def purr(sec):
    """Мурлыканье: двадцать пять толчков в секунду, вдох тише выдоха."""
    t = clock(sec)
    turn = np.cumsum(25 + 1.6 * np.sin(2 * np.pi * 0.31 * t)) / SR
    breath = 0.6 + 0.4 * np.sin(2 * np.pi * 0.45 * t - 1.2)
    body = band(noise(sec, 301), 45, 420) * 1.3 + band(noise(sec, 302), 480, 1500) * 0.22
    return edges(body * np.exp(-(turn % 1) * 4.5) * breath, min(0.6, sec / 3), min(0.8, sec / 3))


def crickets(sec, seed):
    """Сверчки: у каждого свой тон, свой шаг и свои паузы. Стерео."""
    out = np.zeros((int(sec * SR), 2), np.float32)
    rng = np.random.default_rng(seed)
    t = clock(sec)
    for _one in range(5):
        pitch, rate, side = rng.uniform(3900, 5200), rng.uniform(13, 19), rng.uniform(-0.9, 0.9)
        trill = np.clip(np.sin(2 * np.pi * rate * t + rng.uniform(0, 6.28)), 0, 1) ** 2
        phrase = np.clip(np.sin(2 * np.pi * rng.uniform(0.24, 0.6) * t + rng.uniform(0, 6.28)) * 3, 0, 1)
        out += pan(np.sin(2 * np.pi * pitch * t) * trill * phrase, side).astype(np.float32) * rng.uniform(0.3, 1.0)
    return out


def bubbles(sec, seed, rate=5.0):
    """Пузыри под водой. Стерео."""
    out = np.zeros((int((sec + 0.4) * SR), 2), np.float32)
    rng = np.random.default_rng(seed)
    at = 0.1
    while at < sec - 0.2:
        put(out, pan(SC3.drip(rng.uniform(330, 1300), rng.uniform(0.1, 0.3)), rng.uniform(-0.7, 0.7)), at)
        at += rng.exponential(1 / rate)
    return out


class Effects:
    """Шумы: у каждого вида накладки свой."""

    def __init__(self, cue):
        self.cue, self.cut = cue, cue.cut
        self.bus = np.zeros((int((cue.total + 4) * SR), 2), np.float32)
        for e in self.cut.events:
            make = getattr(self, "on_" + e["kind"], None)
            if make:
                make(e, e["at"] / FPS)

    def put(self, sig, at, vol=1.0, side=0.0, wet=0.0):
        if wet:
            sig = echo(pan(np.concatenate([sig, np.zeros(SR)]), side), "hall", wet)
        put(self.bus, sig if sig.ndim == 2 else pan(sig, side), at, vol)

    # -------------------------------------------------------------- ПЛАШКИ И БУМАГА
    def on_title(self, e, at):
        self.put(whip(), at, 0.35, -0.6)
        for k in range(0, len(e["text"]), 2):
            self.put(typed(k % 7), at + (8 + 2 * k) / FPS, 0.3, -0.5)
        self.put(struck("box", 96, 1.8), at + (12 + 2 * len(e["text"])) / FPS, 0.07, -0.4)

    def on_region(self, e, at):
        self.put(whip(), at, 0.3)
        self.put(struck("box", SCALE[e["number"] - 1] + 12, 1.8), at + 0.16, 0.14)

    def on_place(self, e, at):
        for k in range(len(e["text"])):
            self.put(struck("marimba", (72, 76, 79, 79, 84)[k % 5], 0.7), at + (k * 5 + 8) / FPS, 0.3, -0.5 + 0.25 * k)
        self.put(SC3.shimmer((88, 91, 96), 0.06, 0.06), at + 36 / FPS)

    def on_how(self, e, at):
        self.put(paper(), at, 0.4, -0.6 if e.get("x", 10) < 200 else 0.2)
        self.put(typed(3), at + 0.2, 0.18, -0.5)

    def on_portrait(self, _e, at):
        self.put(paper(0.34, 97), at, 0.4, -0.5)

    def on_notes(self, e, _at):
        for k, (when, text) in enumerate(e["rows"]):
            self.put(scribble(max(0.3, len(text) / 1.2 / FPS), 98 + k), when / FPS, 0.3, -0.5)

    def on_clue(self, _e, at):
        self.put(paper(), at, 0.35, 0.1)

    def on_poster(self, _e, at):
        self.put(whip(), at, 0.35, 0.5)
        self.put(pop(520), at + 0.12, 0.25, 0.5)

    def on_tag(self, e, at):
        self.put(pop({"kir": 520, "tim": 440}.get(e["color"], 480)), at, 0.28, 0.1)

    def on_ring(self, _e, at):
        self.put(marker(), at, 0.16)

    def on_words(self, e, at):
        if "tones" not in e and e.get("shot") is None:
            self.put(pop(480), at, 0.3)

    # -------------------------------------------------------------- УДАРЫ
    def on_beats(self, e, _at):
        """Удары камеры: стук снизу слышно телом. Сердечко стучит само (on_heart)."""
        hits = [row for row in e["hits"] if row[1]]
        loud = 1.0 if self.cut.piece(e["at"]).kind == "title" else 0.62
        for k, (when, power) in enumerate(hits):
            if power >= 3 or len(hits) == 1:
                self.put(tuk(31, True), when / FPS, 0.75, wet=0.2)
                self.put(SC2.sfx_hit(0.5), when / FPS, 0.6)
                continue
            long = k % 3 == 2 if len(hits) % 3 == 0 else k == len(hits) - 1
            self.put(tuk(48 if long else 43, long), when / FPS, loud * (1.0 if long else 0.8), wet=0.25)
            if loud == 1.0:
                self.put(band(noise(0.5, 101 + k), 300, 2400) * np.exp(-clock(0.5) * 9), when / FPS, 0.22)

    def on_heart(self, e, at):
        for start in range(0, e["frames"], 92):
            for shift, m in ((0, 43), (14, 43), (28, 48)):
                if start + shift < e["frames"]:
                    self.put(tuk(m, shift == 28), at + (start + shift) / FPS, 0.3)

    def on_stamp(self, e, at):
        self.put(whip(0.14, down=True), at, 0.35, -0.3)
        self.put(thud(), at + 7 / FPS, 0.75, -0.2, wet=0.1)
        if e.get("right"):
            self.put(thud(), at + 53 / FPS, 0.75, -0.1, wet=0.1)
            self.put(SC3.shimmer((79, 84), 0.09, 0.14), at + 55 / FPS)

    def on_slap(self, _e, at):
        self.put(whip(0.16), at, 0.25)
        self.put(slap(), at + 9 / FPS, 0.5, 0.1, wet=0.08)

    def on_snapshot(self, _e, at):
        self.put(shutter(), at, 0.4)

    def on_iris(self, e, at):
        half = e["frames"] / 2 / FPS
        self.put(whip(half, down=True), at, 0.24)
        self.put(whip(half), at + half, 0.24)

    def on_flash(self, _e, at):
        self.put(SC2.crash(0.3), at, 0.4)

    # -------------------------------------------------------------- СЦЕНКИ
    def on_crab(self, e, at):
        size = e["frames"] / FPS
        for k in range(int(e["frames"] / 4)):
            when = k * 4 / FPS
            self.put(wood((93, 90, 95, 91)[k % 4]), at + when, 0.13, -1 + 2 * when / size)

    def on_yarn(self, e, at):
        sec = e["frames"] / FPS
        t = clock(sec)
        roll = under(noise(sec, 103), 520) * (0.55 + 0.45 * np.sin(2 * np.pi * 2.3 * t))
        self.put(pan(edges(roll, 0.3, 0.4), -1.0, 1.0), at, 0.9)

    def on_sky(self, _e, at):
        for n in range(7):
            self.put(struck("box", (76, 88, 84, 84, 88, 76, 72)[n], 1.8), at + (10 + n * 10) / FPS, 0.17, -0.4 + 0.13 * n, wet=0.3)
        self.put(SC3.shimmer((72, 76, 79, 84), 0.05, 0.09), at + 84 / FPS)

    def on_fast(self, e, at):
        sec = e["frames"] / FPS
        self.put(tape(sec), at, 0.045, 0.6)
        self.put(whip(0.3), at, 0.22, 0.5)

    def on_mouse(self, e, _at):
        shot, held = e["shot"], False
        for now in range(int(e["at"]), int(min(e["at"] + e["frames"], shot.end))):
            down = bool(C.diary(shot.take).rows[shot.raw(now)]["mouse"][2])
            if down and not held:
                self.put(typed(5), now / FPS, 0.3)
            held = down

    def on_keys(self, e, _at):
        for when, long in e["hits"]:
            self.put(typed(1), when / FPS, 0.24, -0.5)
            self.put(typed(6), (when + long) / FPS, 0.1, -0.5)

    def on_beads(self, e, _at):
        for when, n in e["rows"]:
            self.put(struck("box", SCALE[n - 1] + 12, 1.8), when / FPS, 0.12, -0.6 + 0.2 * n)

    def on_tick(self, e, _at):
        for when in e["hits"]:
            t = clock(0.16)
            self.put(edges(np.sin(2 * np.pi * hz(84) * t), 0.004, 0.05), when / FPS, 0.16)

    def on_sway(self, e, at):
        """Гора дышит: вдох и выдох вместе с качкой кадра."""
        sec = e["frames"] / FPS
        t = clock(sec)
        wave = np.sin(2 * np.pi * t * FPS / e["period"])
        air = band(noise(sec, 105), 200, 900) * np.clip(wave, 0, 1) + band(noise(sec, 106), 140, 520) * np.clip(-wave, 0, 1)
        self.put(edges(air, 0.8, 0.5), at, 0.55)

    def on_wheel(self, e, at):
        for start in range(0, e["frames"], 86):
            for tick in range(0, 50, 3):
                self.put(typed(tick % 7), at + (start + tick) / FPS, 0.12, -0.5)
            for slot, stop in enumerate((26, 38, 50)):
                goal = ((6, 0, 1), (4, 2, 5), (3, 6, 0), (1, 5, 4))[start // 86 % 4][slot]
                if start + stop < e["frames"]:
                    self.put(struck("marimba", SCALE[goal], 0.7), at + (start + stop) / FPS, 0.26, -0.5)

    def on_like(self, e, _at):
        for when, m in zip(e["hits"], (67, 67, 72)):
            self.put(struck("marimba", m, 0.7), when / FPS, 0.4, 0.5)
            self.put(tuk(m - 24, m == 72), when / FPS, 0.4)
            self.put(typed(2), when / FPS, 0.3, 0.5)

    def on_door(self, e, _at):
        for k, when in enumerate(e["hits"]):
            self.put(rap(k), when / FPS, 0.75, 0.25, wet=0.22)
        self.put(creak(), e["opened"] / FPS, 0.2, 0.3)

    # -------------------------------------------------------------- МЕСТА
    def place(self, sound, start, stop, vol):
        """Воздух сцены: мягкий вход и выход."""
        size = int((stop - start) * SR)
        self.put(edges(np.asarray(sound[:size], np.float64), 0.4, 0.4), start, vol)

    def air(self):
        """Что слышно вокруг: сверчки, птицы, вода, комната с часами."""
        for n, piece in enumerate(self.cut.pieces):
            a, b = piece.start / FPS, piece.end / FPS
            sec = b - a
            take = getattr(piece, "take", piece.kind)
            wide = lambda make: SC3.wide(make, 400 + 2 * n, sec)
            if take in ("hook", "star_knock", "bell", "rollcall") or take == "evening" and piece.speed == 1 or take == "lake" and piece.first < 200:
                self.place(crickets(sec, 7), a, b, 0.014)
            if take in ("hook", "lake"):
                deep = take == "lake" and 200 < piece.first < 1000
                self.place(wide(lambda seed: SC2.sfx_water(sec, 0.3, seed)), a, b, 0.05 if deep else 0.09)
                if deep:
                    self.place(bubbles(sec, 9, 6), a, b, 0.5)
            if take in ("first_day", "folk", "gift", "names", "theater"):
                self.place(wide(lambda seed: SC3.breeze(sec, seed)), a, b, 0.07)
                for k in range(int(sec / 2.7)):
                    self.put(pan(SC3.chirp((n + k) % 5), math.sin(n * 7 + k * 2.4) * 0.8), a + 0.6 + 2.7 * k + 0.5 * math.sin(k * 5 + n), 0.16)
            if take in ("letters", "meeting", "star_land", "final"):
                self.place(wide(lambda seed: SC3.breeze(sec, seed)), a, b, 0.1)
            if take == "board":
                for k in range(int(sec / 0.6)):
                    self.put(wood(98 if k % 2 else 95), a + 0.3 + k * 0.6, 0.07, -0.7)


def effects(cue):
    """Все шумы фильма, стерео."""
    fx = Effects(cue)
    fx.air()
    # Планета мурлычет задолго до разгадки — если прислушаться.
    for key, shift, sec, vol in (("a03", 0.0, 2.4, 0.5), ("c12", 4.0, 2.2, 0.35), ("j14", 6.0, 6.5, 0.35), ("j17", 1.5, 3.6, 0.7), ("k05", 0.0, 6.4, 0.8)):
        if key in cue.words:
            fx.put(purr(sec), cue.say(key) + shift, vol)
    if "j18" in cue.words:
        fx.put(purr(4.2), cue.say("j10") + 176 / FPS, 0.9)
    return fx.bus


# ------------------------------------------------------------------ ГОЛОСА
SPEECH = -20.0                   # речь, дБ
SIDE = {"tim": -0.14, "kir": 0.14, "computer": -0.3, "kitten": 0.1, "mum": 0.3}
# Где звучит голос: письма читают в своих краях, куклы — на сцене, мама — в дверях.
PLACE = {"mum": ("hall", 0.24), "kitten": ("air", 0.18), "mimi": ("air", 0.14), "computer": ("hall", 0.06), "zel": ("air", 0.1), "star": ("air", 0.16)}
PLACE.update({who: ("air", 0.14) for who in ("lamp", "healer", "maker", "flyer", "ringer", "leader", "miner")})
PLACE.update({who: ("hall", 0.12) for who in ("doll_a", "doll_b", "doll_c", "doll_d")})
FAR = {"l11": ("air", 0.4), "l12": ("air", 0.4), "l13": ("air", 0.4), "l14": ("air", 0.35), "eighth": ("air", 0.3), "n16": ("air", 0.28), "j18": ("air", 0.24)}
GAIN = {"b07": -1.0, "l11": -2.0, "l12": -2.0, "l13": -2.0, "r11": -1.0, "h02": -0.5}


def speech(key):
    """Реплика на своём месте, стерео с хвостом эха."""
    who = L.speaker(key)
    dry = SC3.level(SC3.load(C.VOICE / f"{key}.wav", "highpass=f=75"), SPEECH + GAIN.get(key, 0))
    where, wet = FAR.get(key) or PLACE.get(who) or ("hall", 0.025)
    return echo(pan(np.concatenate([dry, np.zeros(int(1.4 * SR))]), SIDE.get(who, 0.0)), where, wet)


def voices(cue):
    out = np.zeros((int((cue.total + 4) * SR), 2), np.float32)
    for at, key in cue.cut.voices:
        put(out, speech(key), at / FPS)
    return out


# ------------------------------------------------------------------ ЗВУК ИГРЫ
def game(cue):
    """Звуки самой игры из дублей и заставка канала."""
    out = np.zeros((int((cue.total + 4) * SR), 2), np.float32)
    for piece in cue.cut.pieces:
        if piece.kind == "take" and piece.loud:
            a, b = (int(frame / FPS * 44100) for frame in (piece.first, piece.last))
            sound = np.fromfile(P.RAW / f"{piece.take}.s16", np.int16).reshape(-1, 2)[a:b] / 32768
            put(out, edges(resample_poly(sound, 160, 147, axis=0), 0.012, 0.03), piece.start / FPS, piece.loud)
        elif piece.kind == "intro":
            path = P.ROOT / "videos/brand/kirborgg_intro.mp4"
            data = subprocess.run([str(ENV.FFMPEG), "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"],
                                  capture_output=True, check=True).stdout
            sound = np.frombuffer(data, np.float32).reshape(-1, 2)[:int(piece.frames / FPS * SR)]
            put(out, edges(sound, 0.01, 0.12), piece.start / FPS, 0.48 / VOLUME["game"])
    return out


# ------------------------------------------------------------------ СВЕДЕНИЕ
VOLUME = {"voice": 1.2, "music": 0.7, "fx": 0.8, "game": 1.5}
DUCK = {"music": 0.55, "fx": 0.25, "game": 0.35}    # на сколько дорожка уходит вниз под голосом
GAP, DEEP = 12.0, 14.0                              # речь громче остального на GAP дБ (300–4000 Гц); ниже DEEP ручку не уводить
TARGET, CEILING = -14.4, -1.3                       # громкость ролика, LUFS, и истинный пик, дБ
STEP = 20 * SR


def speaking(voice):
    """0…1: говорят ли сейчас, сто раз в секунду, с мягкими краями."""
    hop = SR // 100
    loud = np.abs(voice[:len(voice) // hop * hop]).max(axis=1).reshape(-1, hop).max(axis=1)
    return gaussian_filter1d(maximum_filter1d(np.clip(loud / 0.05, 0, 1), 25), 9)


def riding(cue, parts, talk):
    """Рука на ручке громкости: где музыка или игра спорят с репликой, они уходят ещё ниже. Множитель сто раз в секунду."""
    hop, extra = SR // 100, np.zeros(len(talk))
    for at, key in cue.cut.voices:
        a, b = (int(frame / FPS * 100) for frame in (at, at + C.spoken(key)))
        loud = {}
        for name, sound in parts.items():
            sig = band(sound[a * hop:b * hop].mean(axis=1), 300, 4000) * VOLUME[name]
            loud[name] = np.sqrt((sig.reshape(-1, hop) ** 2).mean(axis=1)) * (1 - DUCK.get(name, 0) * talk[a:b])
        voice = loud.pop("voice")
        said = voice > 0.12 * voice.max()
        rest = sum((row[said] ** 2).mean() for row in loud.values())
        gap = 10 * math.log10((voice[said] ** 2).mean() / (rest + 1e-12))
        extra[a:b] = np.maximum(extra[a:b], np.clip(GAP - gap, 0, DEEP))
    return 10 ** (-gaussian_filter1d(maximum_filter1d(extra, 21), 8) / 20)


def mix(cue, parts):
    """Дорожки вместе: под голосом остальное тише."""
    talk = speaking(parts["voice"])
    ride, marks = riding(cue, parts, talk), np.arange(len(talk))
    out = np.zeros_like(parts["voice"])
    for a in range(0, len(out), STEP):
        b = min(len(out), a + STEP)
        spot = np.arange(a, b) / (SR // 100)
        k, low = (np.interp(spot, marks, row)[:, None].astype(np.float32) for row in (talk, ride))
        for name, sound in parts.items():
            out[a:b] += sound[a:b] * VOLUME[name] * (1 if name == "voice" else (1 - DUCK[name] * k) * low)
    return out


def limited(sound, lift):
    """Поднять на lift дБ и прижать истинные пики: за десять миллисекунд до пика громкость уже убрана."""
    hop, gain = SR // 1000, 10 ** (lift / 20)
    peaks = []
    for a in range(0, len(sound), STEP):
        fine = np.abs(resample_poly(sound[a:a + STEP] * gain, 4, 1, axis=0)).max(axis=1)
        fine = np.concatenate([fine, np.zeros(-len(fine) % (4 * hop))])
        peaks.append(fine.reshape(-1, 4 * hop).max(axis=1))
    need = np.minimum(1, 10 ** (CEILING / 20) / np.maximum(np.concatenate(peaks), 1e-9))
    need = gaussian_filter1d(minimum_filter1d(need, 25), 3.5, truncate=3)
    out = np.empty(sound.shape, np.int16)
    for a in range(0, len(sound), STEP):
        b = min(len(sound), a + STEP)
        k = np.interp(np.arange(a, b) / hop, np.arange(len(need)) + 0.5, need)[:, None]
        out[a:b] = np.clip(sound[a:b] * gain * k, -1, 1) * 32767
    return out, 20 * math.log10(need.min()), float((need < 0.7).mean())


def lufs(path):
    """Громкость файла целиком, LUFS, и истинный пик, дБ."""
    log = subprocess.run([str(ENV.FFMPEG), "-hide_banner", "-i", str(path), "-af", "ebur128=peak=true", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    tail = log[log.rindex("Summary:"):]
    return float(re.search(r"I:\s+(-?[\d.]+)", tail)[1]), float(re.search(r"Peak:\s+(-?[\d.]+)", tail)[1])


def master(name, cue, parts):
    """Готовая дорожка нужной громкости."""
    sound = mix(cue, parts)[:int(cue.total * SR)]
    sound[-int(0.5 * SR):] *= np.linspace(1, 0, int(0.5 * SR))[:, None].astype(np.float32)
    path = P.SHELF / "parts" / f"{name}.wav"
    lift = 0.0
    for _turn in range(4):
        out, deepest, often = limited(sound, lift)
        wavfile.write(path, SR, out)
        loud, peak = lufs(path)
        print(f"подъём {lift:+.2f} дБ: {loud} LUFS, пик {peak} дБ, лимитер до {deepest:.1f} дБ, глубже 3 дБ — {often * 100:.2f}% времени", flush=True)
        if abs(loud - TARGET) < 0.15:
            break
        lift += TARGET - loud
    return path


def table(cue, parts):
    """Кто насколько громок в каждой главе, дБ."""
    rows = cue.cut.chapters + [(cue.cut.total, "")]
    for (at, title), (end, _next) in zip(rows, rows[1:]):
        a, b = int(at / FPS * SR), int(end / FPS * SR)
        loud = "".join(f"  {name} {20 * math.log10(math.sqrt(float((sound[a:b] ** 2).mean())) * VOLUME[name] + 1e-6):6.1f}" for name, sound in parts.items())
        print(f"  {title[:24]:24s}{loud}")


def main():
    name = sys.argv[1]
    cue = Cue(C.film(name))
    makers = {"voice": voices, "music": {"wide": wide_music, "tall": tall_music}[name], "fx": effects, "game": game}
    parts = {}
    for part, make in makers.items():
        parts[part] = make(cue)
        print(f"[звук] {part} готово", flush=True)
    table(cue, parts)
    if "stems" in sys.argv:
        for part, sound in parts.items():
            wavfile.write(P.SHELF / "parts" / f"{name}_{part}.wav", SR, (np.clip(sound * VOLUME[part], -1, 1) * 32767).astype(np.int16))
    print(master(name, cue, parts))


if __name__ == "__main__":
    main()
