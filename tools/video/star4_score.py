"""Звук «Звёздного зёрнышка 4»: музыка, хор, голоса и шумы — свой синтез на numpy (docs/video_star_seed_4.md).

    python3 tools/video/star4_score.py wide      # фильм без картинки: videos/star-seed-4/motion/film_wide.wav

Инструменты, сведение и 80 ударов в минуту — из третьей части (star3_score.py). Через всю серию идёт один мотив:
посвист из вихря третьей части, тема «Вечных нор». Он звучит, когда Бриндл встаёт из воды, когда он идёт к башне,
когда Многоустый соглашается передать весть и когда из рупора в Вечных норах слышен его голос.

Когда что звучит — из film_<вид>.json, его пишет сборка фильма (star4_film.py). Переснятый план сам сдвинет звук.
"""
import math
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import star2_score as SC2  # noqa: E402
import star3_score as SC3  # noqa: E402
import star4_director as D4  # noqa: E402
from star4_lines import CHOIR_VOICES  # noqa: E402

D3 = D4.D3
D4.configure("under")
SR, BEAT, FPS = SC3.SR, SC3.BEAT, SC3.FPS
tone, add, put, pan, echo, edges = SC2.tone, SC2.add, SC3.put, SC3.pan, SC3.echo, SC3.edges
clock, noise, band, under, glide, wide = SC3.clock, SC3.noise, SC3.band, SC3.under, SC3.glide, SC3.wide

SC2.STYLES.update({
    "summon": dict(mode="minor", pulse=0.5, lead=0.0, bell=0.5, arp=0.0, pad=1.0, drums="", vol=0.95),
    "oath": dict(mode="minor", pulse=0.6, lead=0.0, bell=0.0, arp=0.3, pad=0.9, drums="heart", vol=0.56),
    "current": dict(mode="minor", pulse=1.0, lead=0.0, bell=0.0, arp=0.6, pad=0.6, drums="heart", vol=0.85, crash=True),
    "chase": dict(mode="minor", pulse=1.0, lead=0.0, bell=0.0, arp=0.9, pad=0.6, drums="heart", vol=0.88, riser=True),
    "climb": dict(mode="minor", pulse=0.45, lead=0.0, bell=0.0, arp=1.0, pad=0.7, drums="tick", vol=1.05),
    "terrace": dict(mode="minor", pulse=0.4, lead=0.0, bell=0.5, arp=0.0, pad=0.9, drums="", vol=0.7),
    "broadcast": dict(mode="minor", pulse=0.45, lead=0.0, bell=0.3, arp=0.0, pad=0.9, drums="", vol=0.85, low=True),
})


# ------------------------------------------------------------------ КОГДА
class Cue(SC3.Cue):
    """Времена фильма, с. Один и тот же звук бывает в разных главах."""

    def within(self, name, chapter):
        """Все секунды звука name в этой главе."""
        begin = self.chapter[chapter]
        end = min([at for at in self.chapter.values() if at > begin] + [self.total])
        return [at for at in self.noise.get(name, ()) if begin <= at < end]


# ------------------------------------------------------------------ МУЗЫКА
def motif(voice, shift=0, vol=0.1, pace=1.0):
    """Мотив Бриндла: ля — ре — фа — ми — ре. voice — чем сыгран, shift — полутоны, pace — во сколько раз медленнее."""
    out, at = np.zeros(int((5.5 * BEAT * pace + 2.5) * SR)), 0.0
    for m, beats in SC3.WHISTLE:
        sec = beats * BEAT * pace
        if voice == "horn":
            note = under(tone(m + shift, sec * 1.04, "square", vol, vib=0.005, a=0.05, d=0.2, s=0.8, r=0.16), 1500)
        elif voice == "reed":
            note = SC3.reed(m + shift, sec * 0.92, vol)
        elif voice == "pluck":
            note = tone(m + shift, min(0.6, sec * 1.4), "pluck", vol)
        else:
            note = tone(m + shift, sec * 1.8, "bell", vol)
        add(out, note, at)
        at += sec
    return out


def descent():
    """Спуск в Подлужье: щипки по ре-минорному трезвучию — всё ниже, шаг вверх на каждые два вниз."""
    ladder = [m for m in range(88, 48, -1) if m % 12 in (2, 5, 9)]
    notes = [ladder[k + j] for k in range(len(ladder) - 2) for j in range(3)]
    out = np.zeros(int((len(notes) * BEAT / 4 + 2.5) * SR))
    for k, m in enumerate(notes):
        add(out, tone(m, 0.7, "pluck", 0.075 + 0.04 * k / len(notes)), k * BEAT / 4)
    add(out, tone(38, 2.0, "tri", 0.2, a=0.02, s=0.7, r=0.8), len(notes) * BEAT / 4)
    return out


def tiptoe(sec):
    """«Только не меня»: музыка на цыпочках — бас на долю, щипок между ними."""
    out = np.zeros(int((sec + 1) * SR))
    for k in range(int(sec / BEAT)):
        root = (50, 50, 46, 45)[k // 2 % 4]
        add(out, tone(root, 0.34, "pluck", 0.2), k * BEAT)
        for m in ((62, 65, 69), (62, 65, 69), (58, 62, 65), (57, 61, 64))[k // 2 % 4]:
            add(out, tone(m, 0.2, "pluck", 0.055), (k + 0.5) * BEAT)
    return out


def run_up(notes, sec, vol=0.12):
    """Разбег щипками вверх: последняя нота — ровно через sec."""
    out = np.zeros(int((sec + 1.2) * SR))
    for k, m in enumerate(notes):
        add(out, tone(m, 0.5, "pluck", vol * (0.6 + 0.4 * k / len(notes))), sec * k / max(1, len(notes) - 1))
    return out


def muffled(sig, start, sec=0.25):
    """С секунды start звук уходит под воду: верха глохнут за sec."""
    wet = np.clip((np.arange(len(sig)) / SR - start) / sec, 0, 1)
    return sig * (1 - wet) + under(sig, 520) * wet * 1.5


def abyss(cue, start):
    """Ниша Морского кота: долгие низкие аккорды, редкие огоньки; на вспышке — фа мажор."""
    flash = cue.within("глаза", "sea")[-1] - start
    end = cue.shot["хвост"] - start
    heard = cue.shot["услышаны"] - start
    out = np.zeros(int((end + 3) * SR))
    SC3.chords(out, [(0, heard + 0.2, 38, (57, 64, 69)), (heard, flash - heard + 0.1, 34, (57, 62, 65)),
                     (flash, end - flash + 0.1, 41, (57, 60, 65, 69))], 0.055)
    for k, m in enumerate((81, 88, 76, 84, 93, 79)):
        add(out, tone(m, 1.6, "bell", 0.035), 0.6 + k * 1.05)
    for k, m in enumerate((57, 62, 65)):
        add(out, SC3.aah(m, cue.shot["вспышка"] - cue.within("выдох", "sea")[0], 0.022, k), cue.within("выдох", "sea")[0] - start)
    for k, m in enumerate((77, 81, 84, 89)):
        add(out, tone(m, 1.6, "bell", 0.07), flash + k * 0.09)
    return out


def ascent(sec):
    """Колодец: ноты фа мажора входят одна за другой, щипки взбегают вверх, к свету присоединяются голоса."""
    out = np.zeros(int((sec + 3) * SR))
    add(out, SC3.dawn(sec), 0)
    ladder = [m for m in range(53, 97) if m % 12 in (0, 2, 5, 7, 9)]
    count = int(sec / (BEAT / 4))
    for k in range(count):
        add(out, tone(ladder[k * (len(ladder) - 1) // (count - 1)], 0.5, "pluck", 0.05 + 0.05 * k / count), k * BEAT / 4)
    for k, m in enumerate((57, 60, 65)):
        add(out, edges(SC3.aah(m, sec * 0.62, 0.035, k), sec * 0.45, 0.25), sec * 0.42)
    return out


def canon(sec, many):
    """«Скажи один раз — а я повторю»: мотив звучит один раз, потом ещё раз, а с секунды many — со всех сторон сразу."""
    out = np.zeros((int((sec + 2.5) * SR), 2))
    ground = np.zeros(len(out))
    SC3.chords(ground, [(0, 4 * BEAT, 38, (62, 65, 69)), (4 * BEAT, sec - 4 * BEAT, 34, (58, 62, 65))], 0.04)
    put(out, ground, 0)
    put(out, motif("reed", -12, 0.13, 0.5), 0)
    put(out, pan(motif("pluck", 0, 0.08, 0.5), -0.5), 3 * BEAT)
    voices = (("reed", -12), ("pluck", 0), ("bell", 0), ("horn", -12), ("pluck", 12), ("reed", -24))
    count = int((sec - many) / (BEAT / 4))
    for k in range(count):
        voice, shift = voices[k % len(voices)]
        put(out, pan(motif(voice, shift, 0.045 + 0.05 * k / count, 0.5), (-0.9, 0.9, -0.5, 0.5, -0.2, 0.2)[k % 6]), many + k * BEAT / 4)
    out[int(sec * SR):] *= np.exp(-clock(3)[:len(out) - int(sec * SR), None] * 5)
    return out


def herald(cue):
    """«Луминара»: хор слова — над си-бемоль и до, а звёзды зажигаются уже в фа мажоре."""
    start, word, stars = cue.shot["возвестить"], cue.within("луминара", "mouths")[0], cue.shot["на звёздах"]
    end = cue.shot["вечные норы"]
    out = np.zeros(int((end - start + 3) * SR))
    half = (stars - word) / 2
    SC3.chords(out, [(0, word - start + 0.05, 38, (57, 62, 65)), (word - start, half, 34, (58, 62, 65, 70)),
                     (word + half - start, half, 36, (60, 64, 67, 72)), (stars - start, end - stars, 41, (60, 65, 69, 72))], 0.055)
    for at, sec, notes in ((word, half, (58, 62, 65, 70)), (word + half, half, (60, 64, 67, 72)), (stars, 1.8, (57, 60, 65, 69))):
        for k, m in enumerate(notes):
            add(out, SC3.aah(m, sec * 1.15, 0.036, k), at - start)
    for at, m in ((word, 82), (word + half / 2, 81), (word + half, 79), (word + half * 1.5, 84), (stars, 81)):
        add(out, tone(m, 1.4, "bell", 0.12), at - start)
    for at in (word, word + half, stars):
        add(out, SC2.kick(0.55), at - start)
    add(out, SC2.crash(0.16), stars - start)
    # Звёзды отвечают одна за другой, всё выше.
    first, rng = cue.within("звёзды", "mouths")[0], np.random.default_rng(31)
    bells = np.zeros((len(out), 2))
    scale = (77, 79, 81, 84, 86, 89, 91, 93, 96, 98, 101)
    count = int((end - first - 0.3) / 0.16)
    for k in range(count):
        m = scale[min(len(scale) - 1, max(0, k * len(scale) // count + int(rng.integers(-1, 2))))]
        put(bells, pan(tone(m, 1.1, "bell", 0.045), rng.uniform(-0.85, 0.85)), first - start + k * 0.16)
    out[int((end - start) * SR):] *= np.exp(-clock(3.1)[:len(out) - int((end - start) * SR)] * 6)
    bells[int((end - start) * SR):] *= np.exp(-clock(3.1)[:len(out) - int((end - start) * SR), None] * 6)
    return pan(out) + bells


def secret(sec):
    """«У меня своя весть»: музыка обрывается, остаётся одна низкая нота — и мотив вполголоса."""
    out = np.zeros(int((sec + 3) * SR))
    add(out, tone(38, sec, "tri", 0.2, a=0.3, s=0.9, r=0.6), 0)
    add(out, tone(57, sec, "pad", 0.05), 0.4)
    add(out, motif("horn", -24, 0.1, 0.62), sec - 2.7)
    return out


def grumble(times):
    """«Не дозволяет»: фагот качает головой вместе с Многоустым."""
    out = np.zeros(int((times[-1] - times[0] + 1.5) * SR))
    for k, at in enumerate(times):
        add(out, SC3.reed(50 if k % 2 == 0 else 49, 0.24, 0.17) if k < len(times) - 1 else SC3.reed(45, 0.7, 0.18), at - times[0])
    return out


def agreed(sec):
    """«Ждут твоей вести»: колесо встало, и мотив звучит светло, в си-бемоль и фа."""
    out = np.zeros(int((sec + 2.5) * SR))
    SC3.chords(out, [(0, sec / 2, 34, (58, 62, 65)), (sec / 2, sec / 2, 41, (57, 60, 65))], 0.04)
    add(out, motif("bell", 0, 0.045, 0.72), 0.3)        # под репликой «Вечные норы ждут твоей вести» — вполголоса
    return out


def music_box(sec):
    """Воспоминание: тема полёта Зелёнчика из первой части — музыкальной шкатулкой, под конец завод иссякает."""
    out, at = np.zeros(int((sec + 2.5) * SR)), 0.0
    tune = [note for bar in SC2.THEME_MAJOR[:2] for note in bar]
    for k, (m, beats) in enumerate(tune):
        slow = BEAT * (0.76 + 0.09 * k)
        add(out, tone(m + 12, 1.7, "bell", 0.19), at)
        add(out, tone(m, 1.2, "bell", 0.1), at)
        for j, low in enumerate(((65, 69, 72, 69), (65, 69, 72, 69), (64, 67, 72, 67), (64, 67, 72, 67))[k]):
            add(out, tone(low + 12, 0.7, "bell", 0.06), at + j * slow * beats / 4)
        at += beats * slow
    return edges(out, 0.01, 0.4)


def answer(cue):
    """Последние планы: си-бемоль — до, звезда в нимбе разгорается, на вспышке — фа мажор во весь голос."""
    start, lady = cue.shot["не вечны"], cue.shot["дымок"]
    star, flash = cue.within("звезда", "burrows")[0], cue.within("вспышка", "burrows")[0]
    middle = (start + lady) / 2 + 0.1
    out = np.zeros(int((cue.total - start + 4) * SR))
    SC3.chords(out, [(0, middle - start, 34, (58, 62, 65)), (middle - start, lady - middle, 36, (60, 64, 67)),
                     (lady - start, star - lady, 38, (57, 62, 64))], 0.055)
    rise = np.zeros(int((flash - star + 0.05) * SR))
    half = (flash - star) / 2
    SC3.chords(rise, [(0, half, 34, (58, 62, 65, 70)), (half, half, 36, (60, 64, 67, 72))], 0.07)
    for k in range(int((flash - star) / (BEAT / 4))):
        notes = (58, 62, 65, 70, 74, 77) if k * BEAT / 4 < half else (60, 64, 67, 72, 76, 79)
        add(rise, tone(notes[k % 6] + 12, 0.4, "pluck", 0.08), k * BEAT / 4)
    air = noise(flash - star, 61)
    add(rise, SC3.sweep(flash - star, 700, 7000, 61)[:len(air)] * 0.16, 0)
    add(out, rise * np.linspace(0.25, 1.0, len(rise)) ** 1.4, star - start)
    at = flash - start
    for m, vol in ((29, 0.3), (41, 0.3)):
        add(out, tone(m, 3.2, "tri", vol, a=0.01, s=0.8, r=1.6), at)
    for k, m in enumerate((53, 60, 65, 69, 72, 77)):
        add(out, tone(m, 3.4, "pad", 0.075), at - 0.12)
        add(out, SC3.aah(m, 3.0, 0.035, k), at - 0.1)
    for k, m in enumerate((77, 81, 84, 89, 93, 96)):
        add(out, tone(m, 2.4, "bell", 0.13 - 0.012 * k), at + 0.05 * k)
    add(out, SC2.crash(0.3), at)
    add(out, SC2.kick(1.0), at)
    return start, out


def music(cue):
    """Музыка фильма, стерео."""
    out = np.zeros((int((cue.total + 4) * SR), 2))
    shot, chapter = cue.shot, cue.chapter

    def part(style, a, b, bar=0, vol=1.0):
        put(out, SC2.section(style, b - a, bar), a, vol)

    # Подлужье.
    part("return", 0, shot["раскройтесь"])
    put(out, descent(), 2 * BEAT)
    part("hall", shot["раскройтесь"], shot["первый"], 2)
    part("summon", shot["первый"], shot["кого"])
    put(out, tiptoe(shot["а он"] - shot["кого"]), shot["кого"])
    hold = np.zeros(int(3 * SR))
    SC3.chords(hold, [(0, shot["бриндл"] - shot["а он"] + 0.05, 33, (57, 62, 64))], 0.06)
    put(out, hold, shot["а он"])
    leap, dive = cue.within("прыжок", "under")[0], cue.within("всплеск", "under")[-1]
    part("oath", shot["бриндл"], leap)
    put(out, motif("horn", -12, 0.12), shot["бриндл"])
    put(out, motif("horn", -12, 0.08) + motif("bell", 0, 0.05), shot["бриндл"] + 8 * BEAT)
    put(out, run_up((62, 65, 69, 74, 77, 81, 86), dive - leap), leap)                # нырок: дальше — только вода

    # Морские ходы.
    current = SC2.section("current", shot["ниша"] - shot["туннель"])
    put(out, muffled(current, shot["плывёт"] - shot["туннель"]), shot["туннель"])
    put(out, abyss(cue, shot["ниша"]), shot["ниша"])
    part("chase", shot["хвост"], shot["поднимись"], 2)
    calm = np.zeros(int(4 * SR))
    SC3.chords(calm, [(0, shot["колодец"] - shot["поднимись"] + 0.3, 38, (57, 62))], 0.05)
    add(calm, tone(81, 2.0, "bell", 0.06), 0.1)
    put(out, calm, shot["поднимись"])
    put(out, ascent(shot["белый зал"] - shot["колодец"]), shot["колодец"])
    part("river", shot["белый зал"], chapter["tower"])

    # Башня: идёт и насвистывает — пока на него не посмотрели.
    part("climb", chapter["tower"], shot["глаз"])
    look = cue.within("глаз", "tower")[0]
    tune = edges(SC3.whistle()[:int((look - shot["холм"] - 0.1) * SR)], 0.05, 0.12)
    put(out, echo(np.concatenate([pan(tune, -0.2, 0.1), np.zeros((2 * SR, 2))]), "air", 0.4), shot["холм"] + 0.1, 0.26)
    stare = np.zeros(int(6 * SR))
    SC3.chords(stare, [(0, shot["снизу"] - shot["глаз"] + 0.2, 33, (57, 61, 64, 70))], 0.036)
    add(stare, SC2.kick(0.7), 0)
    add(stare, SC3.ember(2.6) * 0.3, 0.1)
    put(out, stare, shot["глаз"])
    ask = np.zeros(int(4 * SR))
    for k, m in enumerate((57, 62, 65, 69, 70)):
        add(ask, tone(m, 0.9, "pluck", 0.2), 0.2 + k * BEAT / 2)
    put(out, ask, shot["снизу"])

    # Многоустый.
    part("terrace", shot["многоустый"], shot["повторю"])
    put(out, run_up((62, 65, 69, 74, 77), 0.9, 0.09), cue.within("кольцо", "mouths")[0])
    put(out, canon(shot["возвестить"] - shot["повторю"], cue.within("хор", "mouths")[0] - shot["повторю"] - 0.4), shot["повторю"])
    put(out, herald(cue), shot["возвестить"])
    put(out, secret(shot["не дозволяет"] - shot["вечные норы"]), shot["вечные норы"])
    part("doubt", shot["не дозволяет"], shot["колесо"])
    put(out, grumble([shot["не дозволяет"] + 0.5 + k * 0.34 for k in range(7)]), shot["не дозволяет"] + 0.5)
    part("wheel", shot["колесо"], shot["ждут"], 2)
    put(out, agreed(shot["шёпот"] - shot["ждут"]), shot["ждут"])
    hush = np.zeros(int(6 * SR))
    add(hush, tone(38, chapter["burrows"] - shot["шёпот"], "tri", 0.14, a=0.3, s=0.9, r=0.8), 0)
    for k in range(4):
        add(hush, SC2.kick(0.28), k * BEAT)
    put(out, hush, shot["шёпот"])

    # Вечные норы.
    part("return", chapter["burrows"], shot["рупор"])
    speaker = np.zeros(int(8 * SR))
    SC3.chords(speaker, [(0, shot["слушатели"] - shot["рупор"], 38, (57, 62, 69))], 0.045)
    add(speaker, motif("horn", -12, 0.11), 0.25)
    put(out, speaker, shot["рупор"])
    part("broadcast", shot["слушатели"], shot["прощание"], 1)
    put(out, music_box(shot["не вечны"] - shot["прощание"]), shot["прощание"] + 0.15)
    start, finale = answer(cue)
    put(out, finale, start)
    return echo(out, "hall", 0.14)


# ------------------------------------------------------------------ ХОР
def choir(word, gap=0.28):
    """Рты подхватывают слово один за другим: каждый голос — трижды, чуть выше и ниже, со своей стороны."""
    out = np.zeros((int((len(CHOIR_VOICES) * gap + 2.2) * SR), 2))
    rng = np.random.default_rng(len(word))
    for k, voice in enumerate(CHOIR_VOICES):
        path = D3.VOICE / f"choir_{word}_{voice}.wav"
        for copy, pitch in enumerate((1.0, 0.96, 1.04)):
            sig = SC3.level(SC3.load(path, f"rubberband=pitch={pitch}"), -22 if copy == 0 else -27)
            late = 0.0 if copy == 0 else rng.uniform(0.01, 0.05)
            put(out, pan(sig, 0.0 if k == 0 and copy == 0 else rng.uniform(-0.85, 0.85)), k * gap + late)
    return out


# ------------------------------------------------------------------ ШУМЫ
def crickets(sec, seed):
    """Ночные сверчки: каждый трещит своим тоном и в свой черёд, стерео."""
    rng = np.random.default_rng(seed)
    out = np.zeros((int(sec * SR), 2))
    t = clock(0.34)
    for _one in range(5):
        trill = np.sin(2 * np.pi * rng.uniform(3900, 5200) * t) * np.clip(np.sin(2 * np.pi * rng.uniform(26, 34) * t), 0, 1)
        side, vol, at = rng.uniform(-0.9, 0.9), rng.uniform(0.04, 0.1), rng.uniform(0, 0.9)
        while at < sec:
            put(out, pan(trill * np.sin(np.pi * t / 0.34), side), at, vol)
            at += rng.uniform(0.75, 1.25)
    return out


def bubbling(sec, seed, rate, low=380, high=1500):
    """Пузыри: rate штук в секунду, стерео."""
    rng = np.random.default_rng(seed)
    out = np.zeros((int((sec + 0.3) * SR), 2))
    at = rng.uniform(0, 1 / rate)
    while at < sec:
        put(out, pan(SC3.drip(rng.uniform(low, high), rng.uniform(0.05, 0.2)), rng.uniform(-0.7, 0.7)), at)
        at += rng.exponential(1 / rate)
    return out


def emerge(vol, seed):
    """Кто-то встаёт из воды: всплеск, потом с одежды льёт и капает, стерео."""
    out = np.zeros((int(2.6 * SR), 2))
    put(out, SC2.sfx_splash(vol, seed), 0)
    put(out, wide(lambda s: SC2.sfx_water(1.9, vol * 0.45, s) * np.exp(-clock(1.9) * 1.6), seed + 20, 1.9), 0.12)
    rng = np.random.default_rng(seed)
    for _drop in range(9):
        put(out, pan(SC3.drip(rng.uniform(900, 1900), rng.uniform(0.05, 0.16)), rng.uniform(-0.4, 0.4)), rng.uniform(0.5, 2.2))
    return out


def chrome(notes, vol=0.07):
    """Хромовая лапа: стеклянный звон и скольжение по металлу."""
    out = SC3.shimmer(notes, 0.05, vol)
    t = clock(0.7)
    add(out, glide(900 + 700 * np.clip(t / 0.5, 0, 1)) * np.sin(np.pi * t / 0.7) * 0.03, 0)
    return out


def aloft(sec):
    """Голова парит: тихая квинта с биением и дыханием."""
    t = clock(sec)
    hum = sum(np.sin(2 * np.pi * f * t) * g for f, g in ((98, 0.5), (147, 0.35), (147.8, 0.35), (294.5, 0.1)))
    return edges(hum * (0.55 + 0.45 * SC3.wander(sec, 1.3, 71)), 0.6, 0.6)


def gulp():
    """Проглотил голос."""
    t = clock(0.22)
    return glide(330 - 210 * np.sin(np.pi * np.clip(t / 0.16, 0, 1))) * np.sin(np.pi * t / 0.22) * 0.35


def exhale(sec, seed):
    """Дыхание Морского кота: широкий тёплый выдох."""
    t = clock(sec)
    shape = np.clip(t / (sec * 0.35), 0, 1) * np.clip((sec - t) / (sec * 0.5), 0, 1)
    air = band(noise(sec, seed), 240, 1100) + 0.4 * band(noise(sec, seed + 1), 1100, 2600)
    return air * shape * (0.8 + 0.2 * np.sin(2 * np.pi * 5 * t))


def depth(sec, seed):
    """Толща воды: глухой гул с медленным дыханием."""
    return edges(under(noise(sec, seed), 210) * (0.5 + 0.5 * SC3.wander(sec, 0.8, seed + 5)), 0.12, 0.3)


def shake():
    """Отряхнулся: семь взмахов мокрой мантией, брызги во все стороны."""
    out = np.zeros((int(1.5 * SR), 2))
    for k in range(7):
        t = clock(0.09)
        flap = band(noise(0.09, 300 + k), 500, 5200) * np.sin(np.pi * t / 0.09) * (1 - 0.1 * k)
        put(out, pan(flap, -0.4 if k % 2 else 0.4), k * 0.08, 0.5)
    put(out, bubbling(0.9, 311, 16, 1100, 2400), 0.15, 0.8)
    return out


def grind(sec):
    """Каменный глаз поворачивается в стене: низкий скрежет и стук в конце."""
    t = clock(sec)
    speed = np.sin(np.pi * t / sec)
    out = np.zeros(int((sec + 0.7) * SR))
    add(out, band(noise(sec, 321), 90, 480) * (0.6 + 0.4 * glide(19 + 16 * speed)) * speed + glide(58 + 34 * speed) * speed * 0.35, 0)
    add(out, SC2.sfx_hit(0.4), sec)
    return out


def castors(sec):
    """Кольцо поворачивается на своих колёсиках: тонкий скрип и перестук."""
    t = clock(sec)
    speed = np.sin(np.pi * t / sec)
    out = np.zeros(int((sec + 0.5) * SR))
    add(out, glide(1150 + 380 * speed + 60 * np.sin(2 * np.pi * 9 * t)) * speed * 0.05, 0)
    turned = np.cumsum(speed) / speed.sum()
    for k in range(1, 12):
        add(out, SC2.sfx_tick(0.2, 620 + 80 * (k % 3)), np.searchsorted(turned, k / 12) / SR)
    return out


def spin_times(turns=5, faces=7, sec=2.0, ease=2.2):
    """Когда мимо проносится следующая мордочка — по той же формуле, что крутит кольцо в кадре (star4_director.py)."""
    count = turns * faces
    return [sec * (1 - (1 - k / count) ** (1 / ease)) for k in range(1, count + 1)]


def wheel_clicks():
    """Кольцо крутится: на каждую мордочку — щелчок и нотка; колесо тормозит, и нотки спускаются."""
    out = np.zeros(int(3.0 * SR))
    times = spin_times()
    for k, at in enumerate(times):
        add(out, SC2.sfx_tick(0.24, 900 + 90 * (k % 7)), at)
        add(out, tone((93, 89, 86, 81, 77, 74, 69)[k % 7] - 12 * (k >= len(times) - 7), 0.16, "pluck", 0.07), at)
    add(out, SC2.sfx_hit(0.3), times[-1])
    return out


def whisper(key, sec):
    """Шёпот: огибающие полос голоса — на шуме; слов не разобрать, но видно, что говорят."""
    voice = SC3.load(D3.VOICE / f"{key}.wav")[:int(sec * SR)]
    breath = noise(len(voice) / SR + 0.01, 331)[:len(voice)]
    marks = np.geomspace(500, 9000, 13)
    out = np.zeros(len(voice))
    for low, high in zip(marks, marks[1:]):
        shape = under(np.abs(band(voice, low, high)), 35)
        out += band(breath, low, high) * np.clip(shape, 0, None) * (low / 500) ** 0.35
    return edges(out / np.abs(out).max(), 0.02, 0.25) * 0.5


def stone_slide(sec):
    """Из стены выезжает рупор: камень по камню и моторчик."""
    t = clock(sec)
    out = np.zeros(int((sec + 0.8) * SR))
    rub = band(noise(sec, 341), 140, 900) * (0.65 + 0.35 * glide(np.full(len(t), 23.0)))
    motor = np.sign(glide(64 + 20 * t / sec)) * 0.12
    add(out, edges(rub * 0.9 + under(motor, 700), 0.05, 0.05), 0)
    add(out, SC2.sfx_hit(0.45), sec)
    return out


def crackle(sec, seed):
    """Рупор включён: шипение и треск."""
    size = int(sec * SR)
    pops = (np.random.default_rng(seed).uniform(0, 1, size) > 0.9993) * noise(sec, seed + 1)[:size]
    return edges(band(noise(sec, seed + 2)[:size], 900, 3600) * 0.05 + band(pops, 700, 4000) * 1.4, 0.03, 0.12)


def pour(sec, seed):
    """Струйка воды в саду."""
    return edges(band(noise(sec, seed), 700, 3400) * (0.4 + 0.6 * SC3.wander(sec, 9, seed + 3)), 0.1, 0.3)


def footsteps(bus, kind, start, stop, side, vol, pace=3.8):
    """Шаги котика: pace касаний в секунду, как у актёра с gait = pace / 2."""
    k, at = 0, start + 0.13
    while at < stop - 0.02:
        put(bus, pan(kind(k), side), at, vol(at) if callable(vol) else vol)
        at += 1 / pace
        k += 1


def wet_step(k):
    """Мокрая лапка по камню."""
    out = np.zeros(int(0.2 * SR))
    add(out, SC3.step(k), 0)
    add(out, band(noise(0.13, 350 + k % 5), 800, 3200) * np.exp(-clock(0.13) * 34) * 0.4, 0.012)
    return out


def noises(cue):
    """Шумы фильма, стерео: зал и башня — с эхом камня, море — глухо, терраса и луг — под открытым небом."""
    size = int((cue.total + 4) * SR)
    hall, deep, sky = (np.zeros((size, 2)) for _bus in range(3))
    shot, chapter = cue.shot, cue.chapter

    # Луг и спуск.
    fall = cue.within("спуск", "under")[0]
    night = crickets(fall + 2.6, 401)
    put(sky, edges(night, 0.3, 1.8), 0, 2.4)
    put(sky, wide(lambda seed: SC3.breeze(fall + 2.0, seed), 403, fall + 2.0), 0, 0.5)
    put(sky, wide(lambda seed: edges(SC3.sweep(5.3, 1100, 170, seed, 1.0), 0.8, 1.0), 405, 5.3), fall, 0.6)

    # Зал Подлужья: вода у стен, капли, лапы, парящая Голова.
    zal, dive = shot["раскройтесь"], cue.within("всплеск", "under")[-1]
    put(hall, wide(lambda seed: edges(under(noise(chapter["sea"] - 5.0, seed), 420), 1.5, 0.3), 407, chapter["sea"] - 5.0), 5.0, 0.04)
    for k, at in enumerate((5.4, 6.7, 10.9, 13.2, 18.3, 20.4, 25.0, 30.2, 34.6, 37.1)):
        put(hall, pan(SC3.drip(1200 + 190 * (k * 3 % 5), 0.24), -0.6 + 0.3 * (k % 5)), at)
    for k, side in enumerate((-0.45, 0.45)):
        put(hall, pan(chrome((74, 81, 86) if k == 0 else (77, 84, 89)), side), cue.within("лапы", "under")[0] + 0.15 * k)
    put(hall, aloft(shot["первый"] - zal), cue.within("парит", "under")[0], 0.07)
    put(hall, aloft(shot["кого"] - shot["зал"]), shot["зал"], 0.05)
    put(hall, aloft(chapter["sea"] - shot["дыхания"]), shot["дыхания"], 0.05)
    first, second, brindle = cue.within("всплеск", "under")[:3]
    put(hall, emerge(0.55, 411), first)
    put(hall, emerge(0.5, 413), second)
    put(hall, emerge(0.75, 415), brindle)
    put(hall, gulp(), shot["не меня"] + 2.95, 0.6)
    gesture = cue.within("жест", "under")[0]
    put(hall, pan(SC2.sfx_whoosh(0.4, up=True, vol=0.16), 0.0, 0.5), gesture)
    put(hall, pan(chrome((81, 86, 93)), 0.35), gesture + 0.3)
    put(hall, SC2.sfx_whoosh(0.5, up=True, vol=0.25), cue.within("прыжок", "under")[0])
    put(hall, emerge(0.95, 417), dive)
    put(hall, bubbling(1.3, 419, 14, 260, 900), cue.within("буль", "under")[0], 1.4)

    # Затопленный ход: бурлит, гребок — всплеск.
    river, below = shot["туннель"], shot["плывёт"]
    put(sky, wide(lambda seed: SC2.sfx_water(below - river + 1.0, 0.62, seed)[:int((below - river + 0.1) * SR)], 421, below - river + 0.1), river)
    put(sky, wide(lambda seed: edges(under(noise(below - river, seed), 160), 0.2, 0.1), 423, below - river), river, 0.7)
    for k in range(7):
        put(hall, pan(SC2.sfx_splash(0.34, 425 + k), 0.15 if k % 2 else -0.15), river + 0.2 + k * 0.55)

    # Под водой: гул, пузыри, дыхание, рывок за хвостом, подъём.
    white = shot["белый зал"]
    out_of = cue.within("всплеск", "sea")[0]
    put(deep, wide(lambda seed: depth(out_of - below, seed), 431, out_of - below), below, 0.75)
    put(deep, SC2.sfx_splash(0.6, 433), below)
    for at, sec, rate in ((below, 1.7, 13), (shot["ниша"], 2.3, 8), (shot["услышаны"], 4.0, 4), (shot["вспышка"], 3.0, 6),
                          (shot["хвост"], 3.6, 14), (shot["поднимись"], 1.5, 6)):
        put(deep, bubbling(sec, 435 + int(at), rate), at, 0.9)
    opened, lit, spark = cue.within("глаза", "sea")
    put(deep, SC3.shimmer((62, 69), 0.1, 0.1), opened)
    put(deep, SC3.shimmer((69, 74, 77, 81), 0.09, 0.1), lit)
    put(deep, SC3.shimmer((77, 81, 84, 89, 93), 0.07, 0.12), spark)
    long_breath, short_breath = cue.within("выдох", "sea")
    put(deep, pan(exhale(3.0, 441), 0.4, -0.5), long_breath, 0.5)
    put(deep, pan(exhale(1.4, 443), 0.6, -0.1), short_breath, 0.5)
    tail, well, up = cue.within("рывок", "sea")[0], shot["поднимись"], cue.within("вверх", "sea")[0]
    put(deep, SC2.sfx_whoosh(0.6, up=True, vol=0.5), tail - 0.1)
    put(deep, SC3.rush(well - tail), tail, 0.95)
    put(deep, wide(lambda seed: edges(SC3.sweep(out_of - up, 220, 2400, seed, 1.2), 0.5, 0.1), 445, out_of - up), up, 0.32)
    put(deep, bubbling(out_of - up - 0.2, 447, 17, 420, 1700), up)

    # Белый зал: вынырнул, прыгнул, шлёпнулся, отряхнулся.
    put(hall, emerge(0.85, 451), out_of)
    leap = cue.within("прыжок", "sea")[0]
    put(hall, SC2.sfx_whoosh(0.45, up=True, vol=0.2), leap)
    put(hall, SC3.flop(1), leap + 0.75, 0.9)
    put(hall, shake(), cue.within("капли", "sea")[0])

    # Башня: мокрые шаги по ступеням, потом тропа под звёздами.
    climb, turn_, path = cue.within("шаги", "tower")
    footsteps(hall, wet_step, climb, turn_, 0.0, 0.75)
    footsteps(hall, wet_step, turn_, path, -0.1, lambda at: 0.5 + 0.35 * (at - turn_) / (path - turn_))
    for k in range(3):
        put(hall, pan(SC3.drip(1500 + 260 * k, 0.2), 0.1 * k), cue.within("капли", "tower")[0] + 0.45 * k)
    footsteps(sky, SC3.grass, path, shot["глаз"], -0.1, lambda at: 0.8 - 0.4 * (at - path) / (shot["глаз"] - path))
    outside = cue.within("сверчки", "tower")[0]
    put(sky, edges(crickets(chapter["burrows"] - outside, 461), 0.4, 0.5), outside, 1.1)
    put(sky, wide(lambda seed: SC3.breeze(chapter["burrows"] - outside, seed), 463, chapter["burrows"] - outside), outside, 0.3)
    rolled, lowered = cue.within("глаз", "tower")
    put(sky, echo(pan(np.concatenate([grind(0.6), np.zeros(SR)])), "hall", 0.4), rolled, 0.42)
    put(sky, echo(pan(np.concatenate([grind(0.7), np.zeros(SR)])), "hall", 0.4), lowered, 0.42)

    # Терраса: кольцо на колёсиках, рты, хор, звёзды, шёпот.
    put(sky, pan(castors(1.2), 0.3), cue.within("кольцо", "mouths")[0], 0.8)
    opening = shot["повторю"] + 3.6
    for k in range(9):
        put(sky, pan(SC2.sfx_pop(0.1, 420 + 70 * k), -0.7 + 0.17 * k), opening + 0.19 * k)
    put(sky, echo(choir("luminara"), "air", 0.42), cue.within("луминара", "mouths")[0] - 0.03, 0.9)
    put(sky, pan(SC2.sfx_whoosh(0.4, up=True, vol=0.22), 0.0), shot["колесо"] + 0.5)
    put(sky, wheel_clicks(), cue.within("крутит", "mouths")[0])
    footsteps(sky, SC3.step, shot["шёпот"] + 0.1, shot["шёпот"] + 0.6, -0.1, 0.35)
    put(sky, pan(whisper("r01", 1.95), -0.15), cue.within("шёпот", "mouths")[0], 0.55)

    # Вечные норы: сад, рупор, шаги паломников.
    home, speaker = chapter["burrows"], shot["рупор"]
    put(hall, wide(lambda seed: pour(2.3, seed), 471, 2.3), home, 0.12)
    put(hall, wide(lambda seed: SC3.breeze(2.3, seed), 473, 2.3), home, 0.25)
    for k, at in enumerate((0.25, 1.1)):
        put(hall, pan(SC3.chirp(k + 2), 0.5 - k), home + at, 0.35)
    put(hall, stone_slide(0.8), cue.within("рупор", "burrows")[0], 0.8)
    put(hall, castors(0.35), cue.within("раструб", "burrows")[0], 0.9)
    for key, at in cue.voice.items():
        if key[0] == "r":
            sec = D3.DUR[key]
            put(hall, crackle(sec + 0.5, 480 + int(key[1:])), at - 0.18, 0.7)
    put(hall, wide(lambda seed: edges(under(noise(shot["прощание"] - speaker, seed), 300), 0.4, 0.3), 491, shot["прощание"] - speaker), speaker, 0.05)
    arcade = cue.within("аркада", "burrows")[0]
    for k, side in enumerate((-0.35, 0.0, 0.35)):
        footsteps(hall, SC3.step, arcade + 0.09 * k, shot["странник"], side, lambda at: 0.14 + 0.1 * (at - arcade), pace=3.4)

    # Воспоминание, звезда в нимбе и вспышка.
    came, left = cue.within("память", "burrows")
    put(sky, SC3.shimmer((77, 81, 84, 89, 93, 96), 0.06, 0.07), came)
    put(sky, SC3.shimmer((96, 93, 89, 84, 81), 0.06, 0.06), left)
    put(sky, wide(lambda seed: SC3.breeze(left - came + 0.6, seed), 493, left - came + 0.6), came, 0.3)
    star, flash = cue.within("звезда", "burrows")[0], cue.within("вспышка", "burrows")[0]
    put(sky, SC3.shimmer((89, 93, 96, 101), 0.11, 0.08), star)
    k, at = 0, star + 0.55
    while at < flash - 0.05:                         # звон учащается к вспышке
        put(sky, pan(tone(101 if k % 2 else 96, 0.7, "bell", 0.03 + 0.004 * k), -0.4 if k % 2 else 0.4), at)
        at += max(0.05, 0.2 * (flash - at) / (flash - star))
        k += 1
    put(sky, SC2.sfx_whoosh(0.8, up=True, vol=0.4), flash - 0.75)
    return sky + echo(hall, "hall", 0.22) + echo(under(deep.T, 1900).T, "faces", 0.2)


# ------------------------------------------------------------------ ГОЛОСА
SPEECH = -20.0                   # речь, дБ
GAIN = {"q01": -0.5, "b05": 0.5, "s01": -2.5, "s02": -0.5, "r": -1.0, "r02": -2.5, "r03": 0.5, "y": 1.5, "y02": 3.0, "y04": 3.0}
SIDE = {"p": -0.15, "q": 0.15, "b": -0.1, "h02": 0.05, "s01": 0.12, "s02": 0.15, "k": 0.1, "z": -0.12}
# Где звучит голос: под сводами — гулко, под водой — глухо и далеко, на террасе — просторно.
PLACE = {"h": ("hall", 0.2), "p": ("hall", 0.15), "q": ("hall", 0.13), "b": ("air", 0.12), "b01": ("hall", 0.18), "b02": ("hall", 0.14),
         "s": ("faces", 0.42), "y": ("air", 0.13), "r": ("hall", 0.22), "r02": ("faces", 0.34), "r04": ("faces", 0.3),
         "k": ("air", 0.3), "z": ("air", 0.3), "yt_hook": ("air", 0.14)}
SWELL = {"yt_hook": 1.9}         # с какой секунды реплики её подхватывают все рты


def loudhailer(sig):
    """Голос из рупора: узкая полоса, лёгкая перегрузка и призвук жести."""
    narrow = band(sig, 330, 3400)
    hot = np.tanh(narrow / np.abs(narrow).max() * 3.0)
    return hot + 0.35 * band(hot, 900, 1500)


def together(key, sig, swell):
    """Многоустый: реплику повторяют соседние рты — чуть позже, выше и ниже; с секунды swell их много. Стерео."""
    out = pan(sig)
    rng = np.random.default_rng(7)
    ramp = np.clip((np.arange(len(sig)) / SR - swell) / 0.35, 0, 1)
    for k, pitch in enumerate((0.95, 1.05, 0.9, 1.1, 0.975, 1.03)):
        copy = SC3.level(SC3.load(D3.VOICE / f"{key}.wav", "highpass=f=70", f"rubberband=pitch={pitch}"), SPEECH)
        copy = np.concatenate([copy, np.zeros(max(0, len(sig) - len(copy)))])[:len(sig)]
        near = 0.22 if k < 2 else 0.0                # два ближних рта слышны всегда
        put(out, pan(copy * (near + (0.36 - near) * ramp), (-0.7, 0.7, -0.95, 0.95, -0.4, 0.4)[k]), rng.uniform(0.02, 0.06) + 0.012 * k)
    return out


def speech(key, swell=1e9):
    """Реплика, как она звучит на своём месте, стерео с хвостом эха."""
    pick = lambda table, other: table.get(key, table.get(key[0], other))
    raw = SC3.load(D3.VOICE / f"{key}.wav", "highpass=f=70")
    if key[0] == "r":
        raw = loudhailer(raw)
    elif key[0] == "s":
        raw = under(raw, 3400)
    dry = np.concatenate([SC3.level(raw, SPEECH + pick(GAIN, 0)), np.zeros(int(1.8 * SR))])
    many = key[0] == "y" and key != "yt_outro"
    sig = together(key, dry, SWELL.get(key, swell)) if many else pan(dry, pick(SIDE, 0.0))
    where, wet = PLACE.get(key) or PLACE.get(key[0]) or ("hall", 0.0)
    return echo(sig, where, wet) if wet and key != "yt_outro" else sig


def voices(cue):
    out = np.zeros((int((cue.total + 4) * SR), 2))
    for key, at in cue.voice.items():
        many = cue.within("хор", "mouths")[0] - at if key == "y01" else 1e9
        put(out, speech(key, many), at)
    return out


# ------------------------------------------------------------------ СВЕДЕНИЕ
def stems(view, tail=0.0):
    """Дорожки фильма: голоса, музыка, шумы; tail — сколько секунд после фильма им ещё звучать."""
    cue = Cue(view)
    parts = {"voice": voices(cue), "music": music(cue), "fx": noises(cue)}
    return cue, {name: SC3.fit(sig, int((cue.total + tail) * SR)) for name, sig in parts.items()}


if __name__ == "__main__":
    film_cue, film_parts = stems(sys.argv[1])
    SC3.save(SC3.mix(film_parts, sorted((at, name) for name, at in film_cue.shot.items())), D3.VID / "motion" / f"film_{sys.argv[1]}.wav")
