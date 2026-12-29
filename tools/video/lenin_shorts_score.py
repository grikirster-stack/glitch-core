"""Звук шортсов «Ленин с котиками»: голоса, музыка и шумы десяти роликов — свой синтез на numpy.

    python3 tools/video/lenin_shorts_score.py glass     # .work/lenin-shorts/sound/glass.wav и громкость
    python3 tools/video/lenin_shorts_score.py all

Музыка — та же, что в выпусках серии (resort_music.py, настроение «snow»), и она участвует в шутке: в «Спирали» каждый
круг она та же самая, только выше; в «Коте в мешке» и «Всерьёз и надолго» звучит из-под мешковины и из-под картона,
пока их не откроют; в «Верхах и низах» на «верхах» остаются одни верха, на «низах» — один бас; «Шаг вперёд, два шага
назад» — танец, и каждый шаг попадает в долю; в «Электрификации» музыка прибывает вместе со светом, а каждое
зажжённое окошко — следующая нота. «Сказка» начинается и кончается колыбельной Брамса (она в общественном достоянии).
Сведение, громкость (−15 LUFS) и потолок пиков — общие с шортсами «Звёздного зёрнышка» (star_shorts_score.py), приёмы,
луг и мелкие вещи — из шортсов по физике, робототехнике, «Капиталу» и антеннам. Секунды событий берутся из сценария
(lenin_shorts_director.py). Монтаж (lenin_shorts_motion.py) зовёт build(code, секунды).
"""
import functools
import math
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
import robotics_shorts_score as RS  # noqa: E402
import capital_shorts_score as CS  # noqa: E402
import antenna_shorts_score as AS  # noqa: E402
import lenin_shorts_director as LD  # noqa: E402
from lenin_shorts_lines import LINES  # noqa: E402

# Сценарии прежних серий при импорте настраивают star3_director на себя — возвращаем Ленина.
D3.CAST = "res://tools/video/lenin_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = LD.VID, LD.RAW, LD.VOICE

SR = SS.SR
add, tone, clock = SC2.add, SC2.tone, SC3.clock
VOICE = LD.VOICE
TIM, KIR = LD.TIM, LD.KIR
bed, tape_stop, whoosh = PS.bed, PS.tape_stop, PS.whoosh
side_of, voices, later, stop_and_return = RS.side_of, RS.voices, RS.later, RS.stop_and_return
hops, stroll = RS.hops, RS.stroll
through, muffled, ramp, blend = AS.through, AS.muffled, AS.ramp, AS.blend
pop, crunch, tambourine = AS.pop, AS.crunch, AS.tambourine
meadow_day, meadow_night = AS.meadow_day, AS.meadow_night
BAR_SEC = RS.BAR_SEC             # такт музыки серии, с
JOY = (84, 88, 91, 96)           # радость: колокольчики вверх

SS.VOICE = VOICE                 # реплики — голоса Тима и Кира из videos/lenin-shorts/voice
SS.recording.cache_clear()


# ------------------------------------------------------------------ СЦЕНАРИЙ
@functools.lru_cache(maxsize=None)
def script(code):
    """Планы ролика из сценария: [(секунда начала, план)] и все реплики [(секунда, ключ, кто)]."""
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    shots, said, start = [], [], 0.0
    for shot in LD.SHORTS[code][1]():
        shots.append((start, shot))
        said += [(start + t, key, who) for t, key, who in shot["say"]]
        start += shot["sec"]
    return shots, sorted(said), start


SS.script = script               # Track и build из star_shorts_score берут сценарий отсюда


# ------------------------------------------------------------------ ВЕЩИ
def page(vol=0.16, seed=0):
    """Том открыли: корешок хрустнул, страница легла — «шурх»."""
    out = np.zeros(int(0.45 * SR))
    add(out, SS.thud(0.25, 170, seed), 0.0)
    for k, (at, sec, loud) in enumerate(((0.02, 0.12, 0.6), (0.13, 0.24, 1.0))):
        t = clock(sec)
        paper = SC3.band(SC3.noise(sec, 5000 + 10 * seed + k), 1500, 7500) * np.sin(np.pi * t / sec) ** 0.8
        add(out, paper * (0.7 + 0.3 * SC3.wander(sec, 60, 5005 + seed)) * loud, at)
    return out * vol


def shut(vol=0.2, seed=0):
    """Том захлопнули: мягкое «пух»."""
    t = clock(0.12)
    air = SC3.band(SC3.noise(0.12, 5050 + seed), 500, 3000) * np.exp(-t * 45) * 0.5
    return SS.summed(SS.thud(0.7, 120, seed), air) * vol


def carton(vol=0.3, seed=0):
    """Картон: глухой хлопок коробки и шорох клапана."""
    t = clock(0.18)
    skin = SC3.glide(130 + 110 * np.exp(-t * 40)) * np.exp(-t * 26)
    slap = SC3.band(SC3.noise(0.18, 5100 + seed), 250, 2400) * np.exp(-t * 32) * 0.9
    return (skin + slap) * vol


def burlap(sec=0.3, vol=0.14, seed=0):
    """Мешковина: мешок качнулся или подпрыгнул — шершавое «шурх»."""
    t = clock(sec)
    rough = SC3.band(SC3.noise(sec, 5150 + seed), 250, 2600) * (0.45 + 0.55 * SC3.wander(sec, 45, 5155 + seed))
    return SC3.edges(rough * np.sin(np.pi * t / sec) ** 0.7, 0.01, 0.05) * vol


def wind(sec, vol=0.12, seed=0):
    """Порыв ветра на пустой лужайке: длинное «у-у-у»."""
    t = clock(sec)
    gust = np.sin(np.pi * t / sec) ** 1.5
    moan = SC3.glide(330 + 90 * np.sin(np.pi * t / sec) + 12 * np.sin(2 * np.pi * 4 * t)) * 0.12
    return (SC3.band(SC3.noise(sec, 5200 + seed), 250, 1500) + moan) * gust * vol


def rising(sec, low, high, vol=0.07, shiver=9.0):
    """Растёт: тон едет снизу вверх и чуть дрожит."""
    t = clock(sec)
    tone_ = SC3.glide(low * (high / low) ** (t / sec)) * (0.8 + 0.2 * np.sin(2 * np.pi * shiver * t))
    return SC3.edges(tone_, 0.06, 0.08) * vol


def little_snore(seed=0, vol=0.3):
    """Храп котёнка: тот же храп, но маленький — выше и короче."""
    big = SS.snore(1.7, vol, seed)
    return SS.vary(big, np.full(int(len(big) / 1.65), 1.65))


def chomp(vol=0.4, seed=0):
    """Пасть рыбы захлопнулась: деревянное «клац» и глухой удар."""
    return SS.summed(PS.clack(vol * 0.7, 620 + 60 * (seed % 3), seed), SS.thud(vol, 70, seed))


LULLABY = ((81, 0, 0.5), (81, 0.5, 0.5), (84, 1, 2), (81, 3, 0.5), (81, 3.5, 0.5), (84, 4, 2), (81, 6, 0.5),
           (84, 6.5, 0.5), (89, 7, 1), (88, 8, 1.5), (86, 9.5, 0.5), (86, 10, 1), (84, 11, 1))
#            Брамс: нота, на какой доле, сколько долей
CRADLE = 0.56                    # доля колыбельной, с


def lullaby(sec, vol=0.1):
    """Музыкальная шкатулка: начало «Колыбельной» Брамса длиной sec и покачивание двумя нотами снизу."""
    out = np.zeros(int((sec + 1.6) * SR))
    for m, at, long in LULLABY:
        if at * CRADLE < sec - 0.05:
            add(out, tone(m, long * CRADLE + 0.7, "bell", vol), at * CRADLE)
    for k in range(int(sec / CRADLE)):
        add(out, tone((65, 72, 69)[k % 3], 0.9, "bell", vol * 0.35), k * CRADLE)
    return SC3.edges(out, 0.01, 0.5)


# ------------------------------------------------------------------ 1. «СТАКАН» (т. 42, с. 289)
def glass():
    """Стакан скребёт по столу. Кир смотрит Тиму в глаза — музыка встала; стакан свистит вниз — «дзынь!». Тим читает в
    тишине, и на «И правда!» музыка снова. Новый стакан звякает в лапке и встаёт на стол — тук."""
    tr = SS.Track("glass")
    tim, table, floor = side_of(5812), side_of(5846), side_of(5833)
    meadow_day(tr, 10)
    for k, at in enumerate(LD.GLASS_TAPS):
        tr.fx(RS.scrape(0.3, k, 0.16), at, side=table)
        tr.fx(CS.clink(1850 + 60 * k, 0.07, k), at + 0.02, side=table)
    tr.fx(SS.fall(LD.GLASS_CRASH - LD.GLASS_DROP, 1700, 520, 0.12), LD.GLASS_DROP, side=floor)
    tr.fx(SS.summed(RS.shatter(1, 0.62), SS.thud(0.25, 90, 2)), LD.GLASS_CRASH, side=floor)
    hops(tr, (LD.GLASS_CRASH,), tim, 0.05)
    tr.fx(page(), 6.75, side=tim)
    tr.fx(pop(), 7.8, side=0.0)
    tr.fx(pop(0.09, 1200), 9.5, side=0.0)
    tr.fx(SC3.shimmer(JOY, 0.06, 0.04), 9.5, side=tim)
    hops(tr, (10.25, 10.6), side_of(5864), 0.05)
    # Новый стакан: том — под мышку, стакан — со звоном из ящика.
    tr.fx(shut(), 10.88, side=tim)
    tr.fx(CS.clink(2250, 0.13, 3), 11.2, side=side_of(5804))
    stroll(tr, 5812, 5834, 11.4, pace=1.35, seed=10)
    tr.fx(SS.summed(SS.knock(1, 0.2), CS.clink(1850, 0.1, 4)), LD.GLASS_BACK, side=table)
    stroll(tr, 5834, 5812, LD.GLASS_BACK + 0.2, pace=1.35, seed=20)
    tr.lines(side=voices(tr, {TIM: 5812, KIR: 5864}))
    stop_and_return(tr, 5.0, 9.47, 0.4)
    return tr


# ------------------------------------------------------------------ 2. «СПИРАЛЬ» (т. 26, с. 55)
def spiral():
    """Лапки топочут вокруг столба: спереди громче, за столбом тише. Дорожка вырастает — и с каждым кругом вся музыка та
    же самая, только выше. Тим прыгает по прямой — «бойнь» и бух. «О! Хвост!» — и музыка съезжает вниз вместе с
    Киром."""
    tr = SS.Track("spiral")
    sec = tr.sec
    tim, pole = side_of(5832), side_of(5877)
    top = LD.SPIRAL_UP[1]
    meadow_day(tr, 11)
    at, k = 0.0, 0
    while at < sec:
        if not top <= at < LD.SPIRAL_DOWN[0]:
            laps, lift, _back = LD.spiral_run(at)
            angle = math.tau * (laps % 1)
            near = 1.0 if math.sin(angle) >= 0 else 0.45
            tr.fx(PS.paw_step(k, 0.085 * near, hard=lift > 0), at, side=pole + 0.35 * math.cos(angle))
        at += PS.STEP / 2
        k += 1
    tr.fx(page(), 3.5, side=side_of(5812))
    tr.fx(pop(), 3.6, side=0.0)
    a, b = LD.SPIRAL_GROW
    tr.fx(pop(0.09, 1200), a, side=0.0)
    tr.fx(rising(b - a, 210, 880, 0.1), a, side=pole)
    tr.fx(SC3.shimmer(JOY, 0.06, 0.05), b, side=pole)
    # По прямой не выходит.
    tr.fx(shut(), 7.7, side=side_of(5812))
    stroll(tr, 5812, 5832, 8.1, pace=1.3, seed=10)
    tr.fx(SS.summed(SS.boing(0.5, 170, 0.22), SS.fwip(0.08, 520, 1300, 0.22)), LD.SPIRAL_JUMP, side=tim)
    tr.fx(pop(0.09, 650), 9.1, side=0.0)
    tr.fx(SS.thud(0.42, 75, 3), LD.SPIRAL_JUMP + 0.55, side=tim)
    stroll(tr, 5832, 5812, 9.55, pace=0.9, seed=20)
    # «На более высокой базе!» — и хвост.
    hops(tr, (top + 0.01,), pole, 0.05)
    tr.fx(SC3.shimmer((88, 91, 96, 100), 0.06, 0.05), 10.25, side=pole)
    tr.fx(SS.peek(1400, 0.2), 11.86, side=pole)
    for j, spin in enumerate((12.62, 12.72, 12.8, 12.88)):
        tr.fx(PS.paw_step(40 + j, 0.1, hard=True), spin, side=pole + (0.2 if j % 2 else -0.2))
    down = LD.SPIRAL_DOWN[1] - LD.SPIRAL_DOWN[0]
    tr.fx(SS.fall(down, 1500, 420, 0.07), LD.SPIRAL_DOWN[0], side=pole)
    tr.lines(side=voices(tr, {TIM: 5812, KIR: 5880}))
    steps = [2 ** (semitones / 12) for semitones in (0, 2, 4, 7)]
    lap = (LD.SPIRAL_UP[1] - LD.SPIRAL_UP[0]) / 3
    keys = [(0, 1.0)]
    for k in range(3):
        turn = LD.SPIRAL_UP[0] + lap * (k + 1)
        keys += [(turn - 0.12, steps[k]), (turn, steps[k + 1])]
    keys += [(LD.SPIRAL_DOWN[0], steps[-1]), (LD.SPIRAL_DOWN[1], 1.0)]
    rate = ramp(int((sec + 0.1) * SR), keys)
    loop = bed(sec * 1.3 + 1.0)
    played = np.stack([SS.vary(loop[:, j], rate) for j in range(2)], axis=1)
    tr.music(SC3.edges(played, 0.001, 0.01), 0.0)
    return tr


# ------------------------------------------------------------------ 3. «КОТ В МЕШКЕ» (т. 44, с. 386)
def sack():
    """Музыка и голос — из мешка: сквозь мешковину. Мешок шуршит, хвост — «пик!», картошка — вжух и бух. Мешок вздохнул,
    развязался — и музыка с голосом зазвучали в полную силу. Завязали — снова из мешка."""
    tr = SS.Track("sack")
    tim, bag, spud = side_of(5820), side_of(5864), side_of(5842)
    meadow_day(tr, 12)
    for k, at in enumerate((0.15, 1.15, 3.5)):
        tr.fx(burlap(0.28, 0.24, k), at, side=bag)
        tr.fx(SS.thud(0.16, 95, k), at + 0.24, side=bag)
    tr.fx(PS.question(0.05), 0.35, side=tim)
    tr.fx(SS.peek(1250, 0.2), 3.54, side=bag)
    # «То есть картошка!»
    toss = 0.5
    tr.fx(SS.summed(burlap(0.2, 0.2, 5), SS.fwip(0.1, 500, 1350, 0.32)), LD.SACK_SPUD, side=bag)
    tr.fx(SS.summed(SS.thud(0.4, 110, 2), SS.knock(2, 0.12)), LD.SACK_SPUD + toss, side=spud)
    tr.fx(page(), 5.85, side=tim)
    tr.fx(pop(0.09, 700), 7.3, side=0.0)
    tr.fx(SS.summed(PS.blow(0.5, 0.34, 1), burlap(0.45, 0.12, 6)), 8.72, side=bag)
    tr.fx(SS.summed(burlap(0.3, 0.26, 7), SS.fwip(0.1, 480, 1250, 0.2)), LD.SACK_OPEN - 0.02, side=bag)
    # «В подарок — берём!»
    tr.fx(shut(), 10.62, side=tim)
    tr.fx(SC3.shimmer(JOY, 0.06, 0.055), 10.7, side=tim)
    tr.fx(SC3.shimmer((88, 91, 96, 100), 0.06, 0.045), 11.0, side=bag)
    hops(tr, (10.75, 11.15), tim, 0.05)
    tr.fx(pop(0.09, 1250), 11.3, side=0.0)
    tr.fx(SS.fwip(0.08, 520, 1300, 0.3), 11.75, side=spud)
    tr.fx(SS.thud(0.22, 120, 4), 12.15, side=bag)
    tr.fx(SS.summed(burlap(0.3, 0.26, 8), SS.fwip(0.08, 1100, 480, 0.14)), LD.SACK_SHUT - 0.03, side=bag)
    tr.fx(SS.thud(0.16, 95, 5), LD.SACK_SHUT + 0.26, side=bag)
    from_bag = ("highpass=f=140", "lowpass=f=1900")
    tr.lines(side=voices(tr, {TIM: 5820, KIR: 5864, "Мешок": 5864}), gain={"sack_k1": 1.0, "sack_k2": 1.0},
             filters={"sack_k1": from_bag, "sack_k2": from_bag})
    keys = [(0, 0), (LD.SACK_OPEN, 0), (LD.SACK_OPEN + 0.06, 1), (LD.SACK_SHUT, 1), (LD.SACK_SHUT + 0.06, 0)]
    tr.music(blend(tr.sec, keys, muffled, 0.95), 0.0)
    return tr


# ------------------------------------------------------------------ 4. «СКАЗКА» (т. 36, с. 19)
def tale():
    """Шкатулка играет колыбельную, котята посапывают. «Жил-был кот!» — глазки открываются, «пик, пик, пик», и вступает
    музыка. Петух запел — плёнка встала; котята один за другим засыпают, и снова колыбельная."""
    tr = SS.Track("tale")
    stand, hall = side_of(5876), side_of(5832)
    wake, cock, crow, sleep = LD.TALE_WAKE, LD.TALE_COCK, LD.TALE_CROW, LD.TALE_SLEEP
    meadow_day(tr, 13)
    seats = [side_of(x) for x, _y, _look in LD.KITTENS]
    for k, (at, who) in enumerate(LD.TALE_SNORE):
        tr.fx(little_snore(k, 0.34), at, side=seats[who])
    tr.fx(page(), 1.75, side=side_of(5796))
    tr.fx(pop(0.09, 700), 2.3, side=0.0)
    tr.fx(shut(), 6.42, side=side_of(5796))
    for k, side in enumerate(seats):
        tr.fx(SS.peek(1150 + 130 * k, 0.15), wake + 0.14 * k, side=side)
        tr.fx(SS.fwip(0.035, 700 + 60 * k, 1300, 0.1), 8.4 + 0.09 * k, side=side)
        tr.fx(SS.fwip(0.035, 720 + 60 * k, 1350, 0.1), 10.0 + 0.08 * k, side=side)
        tr.fx(SS.fwip(0.06, 950 - 70 * k, 420, 0.22), sleep + 0.16 * k, side=side)
    tr.fx(pop(0.09, 1200), 8.0, side=0.0)
    tr.fx(SC3.shimmer(JOY, 0.06, 0.05), 8.4, side=hall)
    # «А петух?!»
    tr.fx(SS.summed(SS.boing(0.45, 230, 0.2), SS.fwip(0.08, 480, 1300, 0.2)), cock, side=stand)
    tr.fx(SS.flap(0.3, 1), 9.27, side=stand)
    for k in range(4):
        tr.fx(SS.flap(0.34, 2 + k), crow - 0.1 + 0.3 * k, side=stand)
    tr.fx(pop(0.09, 700), 11.45, side=0.0)
    tr.fx(SS.fwip(0.06, 1000, 420, 0.2), 12.55, side=stand)
    tr.lines(side=voices(tr, {TIM: 5796, KIR: 5862, "Петух": 5887}))
    tr.music(lullaby(wake - 0.3, 0.13), 0.0)
    tr.music(SC3.edges(bed(crow - wake), 0.02, 0.01), wake)
    tr.music(tape_stop(bed(0.6, crow - wake), 0.4), crow)
    tr.music(lullaby(tr.sec - 11.55, 0.13), 11.55)
    return tr


# ------------------------------------------------------------------ 5. «НАДО МЕЧТАТЬ» (т. 6, с. 171)
def dream():
    """Рыба-мечта растёт — и музыка всё ниже и тяжелее, пока плёнка не встанет совсем. «Ам!» — клац пастью, лапки
    топочут, клац, клац. Чпок томом — пузырьки, и музыка снова лёгкая."""
    tr = SS.Track("dream")
    sec = tr.sec
    tim, lie, hide, sky = side_of(5814), side_of(5884), side_of(5799), side_of(5872)
    bite, burst = LD.DREAM_BITE, LD.DREAM_POP
    meadow_day(tr, 14)
    tr.fx(SC3.shimmer((88, 91, 96), 0.09, 0.035), 2.7, side=sky)
    tr.fx(page(), 3.85, side=tim)
    tr.fx(PS.question(0.06), 7.5, side=lie)
    for at, k in ((7.75, 3), (LD.DREAM_GROW[0], 1), (LD.DREAM_GROW[1], 0)):
        tr.fx(SS.bloop(k, 0.34), at, side=sky)
    tr.fx(RS.foam(0.5, 1, 26, 0.12), LD.DREAM_GROW[1], side=sky)
    tr.fx(shut(), 8.77, side=tim)
    tr.fx(SS.rumble(0.45, 0.5, 4), 9.08, side=sky)
    # «АМ!» — и бегом за Тима.
    tr.fx(SS.summed(chomp(0.9, 1), crunch(0.5, 5)), bite, side=side_of(5868))
    hops(tr, (9.28,), lie, 0.06)
    came = stroll(tr, 5878, 5799, 9.4, pace=3.6, vol=0.09, seed=10)
    tr.fx(SS.squeak(0.06), came, side=hide)
    for k, at in enumerate((10.25, 10.8, 11.6)):
        tr.fx(chomp(0.5, 2 + k), at, side=side_of(5852))
    tr.fx(SS.fwip(0.05, 600, 1200, 0.14), burst - 0.16, side=tim)
    tr.fx(SS.summed(SC2.sfx_pop(0.42, 720), RS.foam(0.9, 2, 30, 0.16)), burst, side=side_of(5852))
    tr.fx(SC3.shimmer((84, 88, 91, 96, 100), 0.05, 0.055), burst + 0.04, side=side_of(5852))
    back = stroll(tr, 5799, 5884, 12.6, pace=3.4, vol=0.09, seed=30)
    tr.fx(SS.thud(0.3, 80, 3), back + 0.14, side=lie)
    tr.fx(SS.bloop(2, 0.14), 13.4, side=sky)
    tr.fx(SC3.shimmer((88, 91, 96), 0.08, 0.035), 13.5, side=sky)
    tr.lines(side=voices(tr, {TIM: 5814, KIR: lambda at: 5799 if 9.8 < at < 12.6 else 5884}))
    still = 9.5
    rate = ramp(int(still * SR), [(0, 1), (7.75, 1), (7.95, 0.92), (8.05, 0.92), (8.25, 0.82), (8.65, 0.82), (8.9, 0.7),
                                  (9.1, 0.7), (still, 0.02)])
    loop = bed(still + 0.5)
    heavy = np.stack([SS.vary(loop[:, j], rate) for j in range(2)], axis=1)
    tr.music(SC3.edges(heavy, 0.001, 0.12), 0.0)
    tr.music(later(sec, burst + 0.05, 8 * BAR_SEC), burst + 0.05)
    return tr


# ------------------------------------------------------------------ 6. «ВЕРХИ И НИЗЫ» (т. 26, с. 218)
def tops():
    """«Верхи не могут» — в музыке одни верха, «низы не хотят» — один бас. «Революционная ситуация!» — музыка встала,
    ветер гуляет по лужайке. Рыбка — свист вниз по столбу, бух, ам — и музыка снова."""
    tr = SS.Track("tops")
    tim, pole, eat = side_of(5818), side_of(5878), side_of(5846)
    slide, land, bite = LD.TOPS_SLIDE, LD.TOPS_LAND, LD.TOPS_BITE
    meadow_day(tr, 15)
    tr.fx(SC3.pan(SC3.shimmer((96, 100, 103), 0.12, 0.025), pole, 0.7), 0.1)
    for k, at in enumerate((3.25, 3.5, 3.8, 4.35, 4.6, 4.9)):
        tr.fx(SC3.drip(1700 + 170 * (k % 3), 0.05), at, side=pole)
    tr.fx(page(), 5.4, side=tim)
    tr.fx(pop(0.09, 1300), 5.5, side=0.0)
    tr.fx(pop(0.09, 560), 6.7, side=0.0)
    tr.fx(wind(1.5, 0.3, 1), 8.9)
    # Рыбка! Верхи — смогли.
    tr.fx(SC3.flop(1) * 0.3, 10.14, side=tim)
    tr.fx(SC3.shimmer(JOY, 0.05, 0.05), 10.2, side=tim)
    tr.fx(SS.peek(1500, 0.18), 10.35, side=pole)
    down = land - slide
    t = clock(down)
    scrub = SC3.band(SC3.noise(down, 5300), 1200, 5200) * np.sin(np.pi * t / down) * 0.12
    tr.fx(SS.summed(SS.fall(down, 1900, 330, 0.15), scrub), slide, side=pole)
    tr.fx(SS.thud(0.6, 62, 3), land, side=pole)
    hops(tr, (land + 0.02,), eat, 0.05)
    tr.fx(crunch(1.0, 1), bite, side=eat)
    tr.fx(pop(0.09, 1250), 11.5, side=0.0)
    tr.fx(crunch(0.8, 2), 12.3, side=eat)
    # Бабочка — и всё сначала.
    tr.fx(SC3.pan(SC3.shimmer((103, 100, 103, 107), 0.1, 0.03), 0.7, pole), 12.4)
    hops(tr, (13.25,), pole, 0.05)
    a, b = LD.TOPS_CLIMB
    tr.fx(rising(b - a, 380, 1300, 0.05, 10), a, side=pole)
    for k in range(6):
        tr.fx(PS.paw_step(50 + k, 0.13, hard=True), a + 0.09 * k, side=pole)
    tr.lines(side=voices(tr, {TIM: 5818, KIR: lambda at: 5878 if at < 11 else 5846}))
    said = next(at for at, key, _who in tr.said if key == "tops_t2")
    # «верхи», «низы», «Ленин пишет», «ситуация»
    tops_, lows, both, stop = said, said + 1.12, said + 2.24, said + 3.2
    loop = bed(stop)
    size, soft = len(loop), 0.08
    high = ramp(size, [(tops_, 0), (tops_ + soft, 1), (lows - soft, 1), (lows, 0)])[:, None]
    low = ramp(size, [(lows - soft, 0), (lows, 1), (both - soft, 1), (both, 0)])[:, None]
    played = loop * (1 - high - low) + through(loop, 1900, 5000) * high * 4.0 + muffled(loop, 170) * low * 1.5
    tr.music(SC3.edges(played, 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, stop), 0.45), stop)
    tr.music(later(tr.sec, 11.45, 8 * BAR_SEC), 11.45)
    return tr


# ------------------------------------------------------------------ 7. «ШАГ ВПЕРЁД, ДВА ШАГА НАЗАД» (т. 8, с. 185)
def step():
    """Танец в долю: шаг вперёд — нота вверх, два шага назад — две вниз, хлопок с бубном. «Стой!» — плёнка встала, и
    хлопок звучит в тишине. «Кругом!» — и на сильную долю всё снова, до самой рыбки."""
    tr = SS.Track("step")
    sec, beat = tr.sec, LD.STEP_BEAT
    tim, kir, dish = side_of(5800), side_of(5862), side_of(5890)
    meadow_day(tr, 16)
    tr.fx(page(0.1), 1.2, side=tim)
    tr.fx(pop(), 2.0, side=0.0)
    hops(tr, (3.15,), kir, 0.05)
    tr.fx(SC3.shimmer(JOY, 0.06, 0.045), 3.15, side=kir)
    for start, face, x in ((LD.STEP_DANCE, 1, 5862), (LD.STEP_BACK, -1, 5838)):
        for k in range(8):
            at, move = start + k * beat, LD.STEP_MOVES[k % 4]
            x += move * face * LD.STEP_PX
            spot = side_of(x)
            if move:
                notes = (620, 1150) if move > 0 else (980, 560)
                tr.fx(SS.fwip(0.07, *notes, 0.12), at, side=spot)
                tr.fx(SS.summed(PS.paw_step(20 + k, 0.2, hard=True), SS.thud(0.16, 110, k % 4)), at + 0.02, side=spot)
                tr.fx(SC2.sfx_tick(0.05, 900 + 260 * move * face), at + 0.06, side=0.0)
            else:
                tr.fx(SS.slap(0.34), at, side=spot)
                tr.fx(tambourine(0.4, k), at, side=spot)
    # «Тогда — кругом!»
    for k, at in enumerate((9.3, 9.42, 9.54)):
        tr.fx(whoosh(0.18, 0.2, 20 + k, 500, 2400), at - 0.04, side=side_of(5838) + (0.2 if k % 2 else -0.2))
    tr.fx(shut(), 6.97, side=tim)
    done = LD.STEP_BACK + 8 * beat
    tr.fx(pop(0.09, 1300), done + 0.1, side=0.0)
    tr.fx(SS.fwip(0.05, 600, 1200, 0.14), done + 0.04, side=dish)
    tr.fx(crunch(1.0, 1), LD.STEP_BITE, side=dish)
    tr.fx(SC3.shimmer(JOY, 0.05, 0.05), LD.STEP_BITE + 0.05, side=dish)
    tr.lines(side=voices(tr, {TIM: 5800, KIR: lambda at: 5862 if at < 5 else 5838}))
    stop, again = 6.95, LD.STEP_BACK
    tr.music(SC3.edges(bed(stop), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, stop), 0.45), stop)
    tr.music(SC3.edges(bed(sec - again + 0.5, 8 * BAR_SEC), 0.004, 0.01), again)
    return tr


# ------------------------------------------------------------------ 8. «ВСЕРЬЁЗ И НАДОЛГО» (т. 44, с. 311)
def box():
    """Кир мурлычет в коробке. «Закрыто на обед!» — хлоп клапанами: музыка осталась внутри, под картоном, и там же
    ПШИК и хруст. Коробка нараспашку — и музыка во всю ширину. Прыг, прыг — поменялись местами."""
    tr = SS.Track("box")
    tim, carton_at, out = side_of(5816), side_of(5867), side_of(5895)
    closed, tin, opened = LD.BOX_SHUT, LD.BOX_TIN, LD.BOX_OPEN
    meadow_day(tr, 17)
    tr.fx(pop(0.09, 1100), 3.6, side=0.0)
    tr.fx(pop(0.09, 1250), 4.45, side=0.0)
    tr.fx(SS.purr(1.3, 0.32, 2), 4.7, side=carton_at)
    tr.fx(page(), 5.35, side=tim)
    tr.fx(pop(0.09, 620), 6.8, side=0.0)
    tr.fx(SS.fwip(0.08, 1200, 450, 0.16), closed - 0.18, side=carton_at)
    for k in range(2):
        tr.fx(carton(0.55, k), closed + 0.075 * k, side=carton_at)
    # Внутри открыли банку: «ПШИК», и кто-то хрустит.
    tr.fx(SS.summed(PS.click(0.3, 2300), PS.hiss(0.55, 0.62, 1, 6.0)), tin, side=carton_at)
    for k, at in enumerate((9.56, 9.76)):
        tr.fx(SC3.under(crunch(1.1, 6 + k), 1300), at, side=carton_at)
    tr.fx(SS.peek(1100, 0.13), 9.62, side=carton_at)
    # «Не навсегда!» — прыжок с банкой, и коробка уже занята.
    tr.fx(SS.summed(carton(0.5, 3), SS.fwip(0.11, 480, 1350, 0.34)), opened, side=carton_at)
    tr.fx(SS.summed(SS.thud(0.42, 75, 3), RS.tonk(1250, 0.14, 2)), opened + 0.4, side=out)
    tr.fx(shut(), 9.52, side=tim)
    a, b = LD.BOX_TIM
    tr.fx(SS.fwip(0.11, 480, 1400, 0.34), a, side=side_of(5840))
    tr.fx(SS.summed(carton(0.55, 4), SS.thud(0.3, 85, 4)), b, side=carton_at)
    a, b = LD.BOX_SWAP
    tr.fx(SS.fwip(0.09, 520, 1350, 0.3), a, side=out)
    tr.fx(SS.fwip(0.09, 640, 1550, 0.28), a + 0.12, side=side_of(5842))
    tr.fx(SS.summed(carton(0.5, 5), SS.thud(0.26, 85, 5)), b, side=carton_at)
    tr.fx(SS.thud(0.32, 80, 6), a + 0.48, side=tim)
    tr.lines(side=voices(tr, {TIM: lambda at: 5816 if at < 11 else 5867, KIR: lambda at: 5867 if at < 10 else 5895}))
    keys = [(0, 1), (closed, 1), (closed + 0.05, 0), (opened, 0), (opened + 0.05, 1)]
    tr.music(blend(tr.sec, keys, muffled, 0.95), 0.0)
    return tr


# ------------------------------------------------------------------ 9. «ЛЕВ И ЗЕРКАЛО» (т. 17, с. 206)
def lion():
    """Кир умывается. В зеркале проступил лев — колокольчики; рык — то же «мяу», только втрое ниже, и музыка пригнулась.
    В зеркале Тим с белой бородой — музыка за дверью, хор тянет басом: торжественно."""
    tr = SS.Track("lion")
    sec = tr.sec
    tim, kir, mirror = side_of(5810), side_of(5886), side_of(5850)
    seen, roar, sage = LD.LION_SEEN, LD.LION_ROAR, LD.LION_SAGE
    meadow_day(tr, 18)
    for k in range(3):
        tr.fx(SS.lick(k, 0.16), 0.12 + 0.455 * k, side=kir)
    tr.fx(SS.peek(1300, 0.18), 1.5, side=kir)
    tr.fx(page(0.08, 1), 1.4, side=tim)
    stroll(tr, 5892, 5883, 4.7, seed=10)
    tr.fx(SC3.shimmer((76, 83, 88, 95, 100), 0.08, 0.055), seen, side=mirror)
    tr.fx(sum(SC3.aah(m, 1.0, 0.04, m) for m in (53, 60, 65)), seen, side=mirror)
    # Рык льва — это «мяу» Кира, но от всей души.
    voice = SC3.level(SS.recording("tale_k1", "rubberband=tempo=0.55:pitch=0.42"), SS.SPEECH + 1.5)
    tr.put("voice", SC3.pan(voice, mirror), roar)
    tr.fx(SC3.edges(SS.rumble(0.7, 0.7, 5), 0.05, 0.3), roar, side=mirror)
    tr.fx(SS.fwip(0.05, 1200, 480, 0.24), 10.95, side=mirror)
    # Тим подходит — а там борода.
    stroll(tr, 5806, 5816, 11.0, seed=20)
    tr.fx(shut(), 11.02, side=tim)
    tr.fx(SC3.shimmer((57, 64, 69, 76), 0.12, 0.09), sage, side=mirror)
    tr.fx(sum(SC3.aah(m, 2.3, 0.05, m) for m in (41, 48, 53)), sage, side=mirror)
    tr.fx(PS.rub(1.1, 1.6, 0.09, 2), 12.5, side=tim)
    stroll(tr, 5816, 5806, 13.65, seed=30)
    stroll(tr, 5883, 5892, 13.7, seed=40)
    tr.lines(side=voices(tr, {TIM: lambda at: 5806 if at < 11 else 5816, KIR: 5884}))
    keys = [(0, 1), (sage - 0.1, 1), (sage + 0.15, 0), (13.55, 0), (13.8, 1)]
    music = blend(sec, keys, muffled, 0.7)
    duck = ramp(len(music), [(roar - 0.06, 1), (roar, 0.2), (roar + 0.55, 0.2), (roar + 0.9, 1)])
    tr.music(music * duck[:, None], 0.0)
    return tr


# ------------------------------------------------------------------ 10. «ЭЛЕКТРИФИКАЦИЯ» (т. 42, с. 159)
PENTATONIC = (65, 67, 69, 72, 74, 77, 79, 81, 84, 86, 89, 91, 93, 96, 98, 101)       # по ноте на окошко


def lit_at():
    """Когда загорается каждое окошко: секунды."""
    times, shown = [], 0
    for k in range(int((LD.LIGHT_ZAP - LD.LIGHT_RUB) * 60)):
        t = LD.LIGHT_RUB + k / 60
        lit = int(LD.LIGHT_PANES * LD.light_level(t) + 0.02)
        times += [t] * (lit - shown)
        shown = max(shown, lit)
    return times


def light():
    """Темнота и сверчки, музыки нет. Чирк — свечка. Лапка гладит, шёрстка трещит, каждое окошко — следующая нота, и
    вместе со светом прибывает музыка. БЗ-З! — и опять одни сверчки."""
    tr = SS.Track("light")
    tim, kir, candle = side_of(5824), side_of(5850), side_of(5803)
    rub, fast, full, zap = LD.LIGHT_RUB, LD.LIGHT_FAST, LD.LIGHT_FULL, LD.LIGHT_ZAP
    meadow_night(tr, 10, ((0, 1), (rub, 1), (full - 0.5, 0), (zap + 0.1, 0), (zap + 0.5, 1)))
    tr.fx(SS.summed(CS.strike(0.32, 1), PS.hiss(0.5, 0.3, 2, 6.0)), LD.LIGHT_MATCH - 0.12, side=candle)
    tr.fx(page(), LD.LIGHT_MATCH + 0.1, side=tim)
    stroll(tr, 5874, 5852, 6.85, seed=10)
    tr.fx(shut(), 7.0, side=tim)
    tr.fx(RS.beeps((84,), 0.1, 0.08, 0.06), 8.0, side=0.0)
    # Гладит — и трещит: чем светлее, тем громче.
    tr.fx(PS.rub(fast - rub, 2.2, 0.2, 1), rub, side=tim)
    tr.fx(PS.rub(zap - 0.4 - fast, 4.2, 0.24, 2), fast, side=tim)
    dust = PS.crackle(zap - rub, 42, 0.7, 11)
    grid = np.arange(0, zap - rub, 0.02)
    levels = [LD.light_level(rub + float(at)) for at in grid]
    glow = np.interp(np.arange(len(dust)) / SR, grid, levels)
    tr.fx(dust * (0.15 + 0.85 * glow), rub, side=kir)
    for k, at in enumerate(lit_at()):
        spot = 0.65 * math.sin(2.4 * k)                # окошки загораются по всей деревне
        tr.fx(tone(PENTATONIC[k], 0.9, "bell", 0.085), at, side=spot)
    tr.fx(SC3.shimmer((84, 89, 93, 96, 101), 0.05, 0.06), full)
    tr.fx(sum(SC3.aah(m, 0.85, 0.05, m) for m in (60, 65, 69)), full)
    tr.fx(PS.zap(0.75), zap, side=side_of(5838))
    tr.fx(SC2.sfx_puff(0.2, 81), zap + 0.04, side=candle)
    tr.fx(SS.blip(2400, 0.06), zap + 0.13, side=tim)
    tr.fx(SS.blip(2100, 0.06), zap + 0.2, side=kir)
    stroll(tr, 5850, 5874, zap + 0.35, pace=2.4, seed=30)
    tr.lines(side=voices(tr, {TIM: 5824, KIR: lambda at: 5874 if at < 7.5 else 5850}))
    start = 2 * BAR_SEC
    loop = bed(zap - rub, start)
    k = np.interp(np.arange(len(loop)) / SR, grid, levels)[:, None]
    tr.music(SC3.edges(loop * k + muffled(loop, 600) * np.sqrt(k) * (1 - k), 0.01, 0.004), rub)
    tr.music(tape_stop(bed(0.4, start + zap - rub), 0.16), zap)
    return tr


SHORTS = {"glass": glass, "spiral": spiral, "sack": sack, "tale": tale, "dream": dream, "tops": tops, "step": step,
          "box": box, "lion": lion, "light": light}
SS.SHORTS = SHORTS               # build() из star_shorts_score собирает эти ролики


def build(code, seconds=None):
    """Звук ролика: стерео 48 кГц ровно на seconds, −15 LUFS, истинный пик ниже −1 dBTP. И отчёт по дорожкам."""
    return SS.build(code, seconds)


def main(codes):
    folder = LD.WORK / "sound"
    for code in (list(SHORTS) if codes == ["all"] else codes):
        out, facts = build(code)
        SC3.save(out, folder / f"{code}.wav")
        print(f"{code}: {facts['lufs']:.1f} LUFS, пик {facts['true_peak']:.1f} dBTP, дорожки {facts['rms']}",
              flush=True)


if __name__ == "__main__":
    main(sys.argv[1:] or ["all"])
