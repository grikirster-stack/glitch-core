"""Звук шортсов «Антенны с котиками»: голоса, музыка и шумы десяти роликов — свой синтез на numpy.

    python3 tools/video/antenna_shorts_score.py polar     # .work/antenna-shorts/sound/polar.wav и громкость
    python3 tools/video/antenna_shorts_score.py all

Музыка — та же, что в выпусках серии (resort_music.py, настроение «snow»), и она участвует в шутке: в «Антенне лёжа» её
глушит шипение, пока приёмник не ляжет набок; в «Лисах» она смолкает вместе с пеленгатором; в метеорном ролике её
слышно, только пока светится след; в «Верше» и «Катушке» у неё узкая полоса — пока Кир не пообедает, а в штырь не
вставят катушку; в «Отрежу ещё» каждый надрез делает её выше: антенна короче — нота выше; на рассвете её приносит
включённый трансивер. Морзянка настоящая: «лиса» передаёт свой позывной «MOE», дальние станции на рассвете — «CQ»,
«DX» и «MUR». Сведение, громкость (−15 LUFS) и потолок пиков — общие с шортсами «Звёздного зёрнышка»
(star_shorts_score.py), приёмы и луг — из шортсов физики и робототехники. Секунды событий берутся из сценария
(antenna_shorts_director.py). Монтаж (antenna_shorts_motion.py) зовёт build(code, секунды).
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
import robotics_shorts_score as RS  # noqa: E402
import antenna_shorts_director as AD  # noqa: E402
from antenna_shorts_lines import LINES  # noqa: E402

# Сценарии прежних серий при импорте настраивают star3_director на себя — возвращаем антенны.
D3.CAST = "res://tools/video/antenna_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = AD.VID, AD.RAW, AD.VOICE

SR = SS.SR
add, tone, clock = SC2.add, SC2.tone, SC3.clock
VOICE = AD.VOICE
TIM, KIR = AD.TIM, AD.KIR
bed, breeze, birds, tape_stop, whoosh = PS.bed, PS.breeze, PS.birds, PS.tape_stop, PS.whoosh
side_of, voices, later, stop_and_return = RS.side_of, RS.voices, RS.later, RS.stop_and_return
hops, stroll, follow = RS.hops, RS.stroll, RS.follow
BAR_SEC = RS.BAR_SEC             # такт музыки серии, с
SPEAKER = ("highpass=f=450", "lowpass=f=3000")      # динамик трансивера: телефонная полоса

SS.VOICE = VOICE                 # реплики — голоса Тима и Кира из videos/antenna-shorts/voice
SS.recording.cache_clear()


# ------------------------------------------------------------------ СЦЕНАРИЙ
@functools.lru_cache(maxsize=None)
def script(code):
    """Планы ролика из сценария: [(секунда начала, план)] и все реплики [(секунда, ключ, кто)]."""
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    shots, said, start = [], [], 0.0
    for shot in AD.SHORTS[code][1]():
        shots.append((start, shot))
        said += [(start + t, key, who) for t, key, who in shot["say"]]
        start += shot["sec"]
    return shots, sorted(said), start


SS.script = script               # Track и build из star_shorts_score берут сценарий отсюда


# ------------------------------------------------------------------ МУЗЫКА
def through(sig, low, high):
    """Музыка сквозь узкую полосу (стерео)."""
    return np.stack([SC3.band(sig[:, k], low, high) for k in range(2)], axis=1)


def muffled(sig, high=420):
    """Музыка из-под подушки: только низ (стерео)."""
    return np.stack([SC3.under(sig[:, k], high) for k in range(2)], axis=1)


def ramp(size, keys):
    """Плавная кривая по точкам [(секунда, значение)] — на каждый отсчёт."""
    return np.interp(np.arange(size) / SR, [at for at, _ in keys], [value for _, value in keys])


def blend(sec, keys, narrow, vol):
    """Музыка серии на весь ролик: keys — [(секунда, 1 — открыта, 0 — звучит как narrow(музыка) с громкостью vol)]."""
    loop = bed(sec + 0.5)
    k = ramp(len(loop), keys)[:, None]
    return SC3.edges(loop * k + narrow(loop) * vol * (1 - k), 0.001, 0.01)


# ------------------------------------------------------------------ ЭФИР
def ether(level, seed=0, vol=0.17):
    """Пустой эфир: шипение в полосе динамика и мелкий треск; level — громкость на каждый отсчёт."""
    sec = len(level) / SR + 0.02
    hiss = SC3.band(SC3.noise(sec, 4000 + seed), 450, 3800)
    breath = 0.75 + 0.25 * SC3.wander(sec, 6, 4010 + seed)
    dust = PS.crackle(sec, 12, 0.9, 90 + seed)
    size = len(level)
    return (hiss[:size] * breath[:size] + dust[:size]) * level * vol


def keyed(word, sec, dit, f, vol=0.1, start=0.0):
    """Морзянка по кругу: тон f Гц, края знаков мягкие — без щелчков. start — с какой секунды круга."""
    marks, units = AD.morse_marks(word)
    t = clock(sec)
    u = ((t + start) / dit) % units
    key = np.zeros(len(t))
    for a, b in marks:
        key[(u >= a) & (u < b)] = 1.0
    soft = np.hanning(2 * int(0.004 * SR) + 1)
    key = np.convolve(key, soft / soft.sum(), "same")
    return (np.sin(2 * np.pi * f * t) + 0.12 * np.sin(6 * np.pi * f * t)) * key * vol


def tuned(sec=0.3, high=2700, low=260, vol=0.06):
    """Приёмник поймал волну: свист настройки съезжает вниз и пропадает."""
    t = clock(sec)
    k = t / sec
    return SC3.edges(SC3.glide(high * (low / high) ** k) * (1 - 0.6 * k), 0.02, 0.05) * vol


def on_air(key, db, *filters):
    """Голос из динамика трансивера: телефонная полоса и «ступеньки», громкость речи db."""
    return RS.lofi(SC3.level(SS.recording(key, *filters, *SPEAKER), db), 24)


def lock(vol=0.07):
    """Есть связь: два «бип» вверх."""
    return RS.beeps((81, 88), 0.09, 0.08, vol)


# ------------------------------------------------------------------ ВЕЩИ
def pop(vol=0.09, f=950):
    """Табло появилось или в нём новая строка."""
    return SC2.sfx_pop(vol, f)


def falling_star(vol=0.05, seed=0):
    """Чиркнул метеор: свист вниз и звёздная пыль — колокольчики сверху вниз."""
    return SS.summed(whoosh(0.6, vol * 1.6, seed, 5600, 1300), SC3.shimmer((103, 100, 96, 93, 91, 88), 0.055, vol))


def tambourine(vol=0.12, seed=0):
    """Бубен: шлепок по коже и россыпь медных тарелочек."""
    t = clock(0.35)
    rng = np.random.default_rng(4300 + seed)
    skin = SC3.glide(150 + 90 * np.exp(-t * 50)) * np.exp(-t * 22)
    plates = sum(np.sin(2 * np.pi * f * t + p) for f, p in zip(rng.uniform(5200, 10500, 9), rng.uniform(0, 6.28, 9))) / 4
    shake = np.exp(-t * 14) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 34 * t)))
    brush = SC3.band(SC3.noise(0.35, 4310 + seed), 5500, 12000) * np.exp(-t * 20)
    return SC3.edges(skin * 0.9 + plates * shake * 0.5 + brush * 0.6, 0.001, 0.05) * vol


def rainfall(level, seed=0, vol=0.09):
    """Дождь: ровный шелест во всю ширину и редкие крупные капли; level — сила на каждый отсчёт."""
    size = len(level)
    sec = size / SR
    sheet = SC3.wide(lambda s: SC3.band(SC3.noise(sec + 0.02, s), 1100, 8500) * (0.8 + 0.2 * SC3.wander(sec + 0.02, 3, s + 9)),
                     4400 + seed, sec)
    out = np.zeros((size, 2))
    out[:len(sheet)] = sheet * vol
    rng = np.random.default_rng(4420 + seed)
    at = 0.0
    while at < sec - 0.2:
        SC3.put(out, SC3.pan(SC3.drip(rng.uniform(900, 2600), rng.uniform(0.02, 0.06)), rng.uniform(-0.8, 0.8)), at)
        at += rng.exponential(1 / 9)
    return out * level[:, None]


def crunch(vol=0.2, seed=0):
    """«Ам!» — хрустнула рыбка: несколько коротких хрустов подряд."""
    rng = np.random.default_rng(3400 + seed)
    out = np.zeros(int(0.35 * SR))
    for k in range(5):
        tt = clock(0.05)
        bite = SC3.band(SC3.noise(0.05, 3401 + seed * 7 + k), 900, 5200) * np.exp(-tt * 85)
        add(out, bite * rng.uniform(0.5, 1.0), k * 0.028 + rng.uniform(0, 0.012))
    add(out, SS.thud(0.25, 150, 3), 0.0)
    return out * vol


def snip(vol=0.2, seed=0):
    """Кусачки: «чик» — губки сошлись, металл тонко звякнул."""
    out = np.zeros(int(0.2 * SR))
    for k, (at, loud) in enumerate(((0.0, 0.45), (0.045, 1.0))):
        t = clock(0.12)
        blade = SC3.band(SC3.noise(0.12, 4500 + seed * 3 + k), 2500, 9500) * np.exp(-t * 130)
        ring = np.sin(2 * np.pi * 3350 * t) * np.exp(-t * 75) * 0.35
        add(out, (blade + ring) * loud, at)
    return out * vol


def twang(f, vol=0.12):
    """Провод дрогнул, как струна: чем короче антенна, тем выше нота."""
    t = clock(0.7)
    string = sum(np.sin(2 * np.pi * f * k * (1 + 0.0008 * k * k) * t) * np.exp(-t * (4.5 + 2.4 * k)) / k for k in range(1, 7))
    return SC3.edges(string, 0.002, 0.05) * vol


def needle(values, vol=0.06):
    """Стрелка прибора бежит по шкале: частые тики, тон — по значению 0…1 (к красному — выше)."""
    out = np.zeros(int((len(values) * 0.055 + 0.2) * SR))
    for k, value in enumerate(values):
        add(out, SC2.sfx_tick(vol, 700 + 1100 * value), k * 0.055)
    return out


def meadow_day(tr, seed):
    """Луг под дневными роликами: ветерок и далёкие птички (в каждом — свои)."""
    tr.fx(breeze(tr.sec + 1, 311 + 2 * seed), 0)
    tr.fx(birds(tr.sec, 63 + 2 * seed), 0)


def meadow_night(tr, seed, keys=((0, 1),)):
    """Луг ночью: ветерок тише и сверчки; keys — [(секунда, громкость сверчков)]."""
    tr.fx(breeze(tr.sec + 1, 331 + 2 * seed, 0.3), 0)
    choir = SS.crickets(tr.sec + 0.5, 281 + seed, 0.035)
    tr.fx(choir * ramp(len(choir), keys)[:, None], 0)


# ------------------------------------------------------------------ 1. «АНТЕННА ЛЁЖА» (4.14)
def polar():
    """Кир трясёт приёмник: шипение дрожит вместе с ним, музыка еле слышна сквозь треск. Приёмник лёг набок — свист
    настройки съехал вниз, шипение пропало, и музыка чистая, во всю ширину. Приёмник на землю — тук, Кир рядом — бух,
    и Тим — бух."""
    tr = SS.Track("polar")
    sec, play = tr.sec, AD.POLAR_PLAY
    tim, kir, radio = side_of(5808), side_of(5880), side_of(5866)
    meadow_day(tr, 0)
    size = int(sec * SR)
    t = np.arange(size) / SR
    shaking = (t > 0.1) & (t < 2.0)
    level = ramp(size, [(0, 1.9), (2.1, 1.9), (2.5, 0.6), (8.1, 0.6), (8.2, 1.4), (play, 0)])
    level *= np.where(shaking, 0.7 + 0.3 * np.sin(2 * np.pi * 12 * (t - 0.1)), 1.0)
    tr.fx(ether(level, 0), 0, side=radio)
    for k in range(22):                                # внутри приёмничка дребезжит на каждом взмахе
        tr.fx(SC2.sfx_tick(0.035 + 0.015 * (k % 2), 520 + 90 * (k % 3)), 0.12 + k / 12, side=radio)
    tr.fx(pop(), 4.2, side=0.0)
    tr.fx(SS.fwip(0.05, 1100, 600, 0.2), 8.15, side=radio)
    tr.fx(tuned(), 8.15, side=radio)
    tr.fx(pop(0.09, 1200), 8.52, side=0.0)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.04), 8.55, side=radio)
    # Приёмник — на землю, Кир ложится рядом, за ним и Тим.
    tr.fx(SS.summed(SS.knock(1, 0.14), SS.thud(0.1, 130, 2)), 9.7, side=radio)
    tr.fx(SS.fwip(0.06, 900, 420, 0.24), 9.78, side=kir)
    tr.fx(SS.thud(0.34, 78, 3), 10.04, side=kir)
    tr.fx(SS.fwip(0.06, 900, 420, 0.24), 12.92, side=tim)
    tr.fx(SS.thud(0.34, 74, 4), 13.19, side=tim)
    tr.fx(SS.purr(0.9, 0.34, 1), 13.1, side=kir)
    tr.lines(side=voices(tr, {TIM: 5808, KIR: 5876}))
    tr.music(blend(sec, [(0, 0), (8.2, 0), (play + 0.05, 1)], lambda loop: through(loop, 500, 1800), 0.35), 0.0)
    return tr


# ------------------------------------------------------------------ 2. «ОХОТА НА ЛИС» (28.3)
def fox():
    """Пеленгатор пищит морзянкой «MOE», и громкость ходит вместе с антенной. Стержень посмотрел на «лису» — пеленгатор
    смолк, и музыка вместе с ним. «Лиса» выглянула из рюкзака — «пик!», и музыка снова. Кир кружится: вжух, вжух."""
    tr = SS.Track("fox")
    sec, out = tr.sec, AD.FOX_OUT
    tim, near, bag = side_of(5806), side_of(5850), side_of(5863)
    meadow_day(tr, 1)
    grid = np.arange(0, sec + 0.1, 0.01)
    across = np.interp(clock(sec), grid, [abs(np.sin(np.radians(AD.fox_yaw(float(at))))) for at in grid])
    tr.fx(keyed("MOE", sec, AD.DIT, 880, 0.085) * across, 0, side=near)
    stroll(tr, 5862, 5850, 6.0, seed=10)
    # «Антенна смотрит в обе стороны!» — вперёд, назад, на рюкзак.
    tr.fx(SS.fwip(0.05, 600, 1200, 0.14), 7.9, side=tim)
    tr.fx(pop(), 8.1, side=0.0)
    tr.fx(SS.fwip(0.05, 700, 1300, 0.12), 8.85, side=tim)
    tr.fx(SS.peek(1400, 0.2), out + 0.05, side=bag)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.045), out + 0.15, side=bag)
    # Кир кружится за «лисой», а она всё сзади.
    for k, at in enumerate((9.85, 10.15, 10.45, 10.75)):
        tr.fx(whoosh(0.28, 0.2, 20 + k, 500, 2400), at - 0.03, side=near + (0.2 if k % 2 == 0 else -0.2))
        tr.fx(PS.paw_step(40 + k, 0.1), at + 0.1, side=near)
    tr.fx(pop(0.09, 1200), 10.92, side=0.0)
    tr.lines(side=voices(tr, {TIM: 5806, KIR: 5852}))
    stop_and_return(tr, 5.45, out, 0.4)
    return tr


# ------------------------------------------------------------------ 3. «ГОВОРИ КОРОЧЕ» (2.10.4.2)
def meteor():
    """Ночь, сверчки. Музыку слышно, только пока светится след метеора. Кир говорит — след погас, и вместо связи треск.
    Новый след: «Приветпока!» — и из динамика чужое «Мяу!»."""
    tr = SS.Track("meteor")
    sec, answer = tr.sec, AD.METEOR_ANSWER
    kir, rig = side_of(5866), side_of(5840)
    meadow_night(tr, 0)
    glow = AD.METEOR_FLY + AD.METEOR_HOLD + AD.METEOR_FADE
    flashes = [at for at, _a, _b in AD.METEORS]
    for k, (at, a, b) in enumerate(AD.METEORS):
        tr.fx(SC3.pan(falling_star(0.055, k), side_of(a[0]), side_of(b[0])), at)
    lost = flashes[1] + glow                           # след погас: связь пропала
    tr.fx(pop(), 1.6, side=0.0)
    tr.fx(pop(0.09, 1100), 6.9, side=0.0)
    for at in (4.16, 9.76):                            # кнопка на микрофоне
        tr.fx(PS.click(0.07, 1300), at, side=kir)
    level = ramp(int(sec * SR), [(0, 0.3), (flashes[1], 0.3), (4.2, 0.04), (lost - 0.08, 0.04), (lost, 1.0), (6.5, 0.9),
                                 (6.8, 0.25), (flashes[2], 0.25), (9.6, 0.03), (12.0, 0.03), (12.4, 0.2)])
    tr.fx(ether(level, 1), 0, side=rig)
    tr.fx(PS.crackle(1.0, 45, 0.5, 5), lost - 0.02, side=rig)
    tr.fx(PS.bzzt(0.2, 0.2, 2), lost - 0.02, side=rig)
    # Ответ: кто-то далеко мяукнул в микрофон.
    tr.fx(lock(0.05), answer - 0.06, side=rig)
    meow = on_air("echo_k1", SS.SPEECH - 3, "rubberband=tempo=1.45:pitch=0.72")
    tr.put("voice", SC3.pan(meow, rig), answer + 0.02)
    tr.fx(SC3.shimmer((88, 91, 96, 100), 0.06, 0.035), answer + 0.2, side=rig)
    tr.lines(side=voices(tr, {TIM: 5798, KIR: 5866}))
    open_, shut = 0.15, 0.35
    keys = [(0, 0)]
    for at in flashes[:2]:
        keys += [(at, 0), (at + open_, 1), (at + glow - shut, 1), (at + glow, 0)]
    keys += [(flashes[2], 0), (flashes[2] + open_, 1)]
    tr.music(blend(sec, keys, muffled, 0.5), 0.0)
    return tr


# ------------------------------------------------------------------ 4. «ТАНЕЦ ДОЖДЯ» (2.10.4.3)
def rain():
    """«Сейчас будет!» — музыка замолчала, один бубен: Кир пляшет, над ним ворчит тучка. Полило — тарелка повернулась,
    «бип-бип» — есть связь, и музыка снова. Кир отряхивается, и теперь под бубен пляшет Тим."""
    tr = SS.Track("rain")
    sec, link = tr.sec, AD.RAIN_LINK
    tim, kir, dish, rig = side_of(5800), side_of(5878), side_of(5820), side_of(5847)
    meadow_day(tr, 2)
    tr.fx(pop(), 2.0, side=0.0)
    for k, at in enumerate(AD.RAIN_HOPS):
        tr.fx(tambourine(0.34, k), at, side=kir)
        tr.fx(tambourine(0.16, 10 + k), at + 0.18, side=kir)
    hops(tr, AD.RAIN_HOPS, kir, 0.05)
    tr.fx(SC2.sfx_puff(0.12, 71), AD.RAIN_CLOUD, side=kir)
    tr.fx(SC3.edges(SS.rumble(1.5, 0.9, 3), 0.25, 0.7), AD.RAIN_CLOUD + 0.15, side=0.6 * kir)
    start = AD.RAIN_START
    level = ramp(int((sec - start + 0.3) * SR), [(0, 0), (0.45, 1)])
    tr.fx(rainfall(level), start)
    # Тарелка поворачивается к тучке — есть связь.
    tr.fx(RS.servo(0.38, True, 0.1, 3), 7.66, side=dish)
    tr.fx(lock(0.09), link, side=rig)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.045), link + 0.15, side=rig)
    hops(tr, (8.15,), tim, 0.05)
    tr.fx(pop(0.09, 1200), 9.4, side=0.0)
    tr.fx(SS.shake_off(0.4, 0.34), 12.28, side=kir)
    for k, at in enumerate(AD.RAIN_ENCORE):
        tr.fx(tambourine(0.36, 20 + k), at, side=tim)
        tr.fx(tambourine(0.16, 30 + k), at + PS.BEAT_SEC / 2, side=tim)
    hops(tr, AD.RAIN_ENCORE, tim, 0.05)
    tr.lines(side=voices(tr, {TIM: 5800, KIR: 5878}))
    # Музыка вступает с такой доли, чтобы пляска Тима попала в неё.
    beat = PS.BEAT_SEC
    phase = (link - AD.RAIN_ENCORE[0]) % beat
    dance = AD.RAIN_DANCE[0] - 0.05
    tr.music(SC3.edges(bed(dance), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, dance), 0.35), dance)
    tr.music(later(sec, link, 8 * BAR_SEC + phase), link)
    return tr


# ------------------------------------------------------------------ 5. «ВЕРША» (12.2.2.1, 4.11)
def trap():
    """Тонкая антенна — узкая полоса: и музыка сидит в узкой полосе, как в телефоне. Ам, ам, глоть — Кир раздался
    вширь, и музыка вместе с ним: во всю полосу, с басом."""
    tr = SS.Track("trap")
    sec, round_ = tr.sec, 9.8
    tim, kir, food = side_of(5810), side_of(5878), side_of(5867)
    meadow_day(tr, 3)
    hops(tr, (2.85,), tim, 0.05)
    tr.fx(pop(), 6.0, side=0.0)
    tr.fx(pop(0.09, 1050), 7.2, side=0.0)
    tr.fx(SC3.flop(1) * 0.4, 8.68, side=food)
    tr.fx(SS.fwip(0.05, 600, 1200, 0.18), 8.85, side=food)
    for k, at in enumerate(AD.TRAP_BITES):
        tr.fx(crunch(1.0, k + 1), at, side=kir)
    tr.fx(SS.gulp(0.24), 9.68, side=kir)
    tr.fx(SS.boing(0.55, 130, 0.3), round_, side=kir)
    tr.fx(SC3.shimmer((84, 88, 91), 0.07, 0.04), round_ + 0.15, side=kir)
    tr.fx(pop(0.09, 1300), 11.3, side=0.0)
    tr.lines(side=voices(tr, {TIM: 5810, KIR: 5878}))
    keys = [(0, 0), (round_, 0), (round_ + 0.4, 1)]
    tr.music(blend(sec, keys, lambda loop: through(loop, 700, 1100), 4.5), 0.0)
    bass = muffled(bed(sec + 0.5), 180)
    tr.music(bass * ramp(len(bass), keys)[:, None], 0.0)
    return tr


# ------------------------------------------------------------------ 6. «ОТРЕЖУ ЕЩЁ» (9.1.1)
def trim():
    """Антенна короче — нота выше: на каждый «чик» провод отзывается выше, и вся музыка подскакивает вместе с ним. После
    второго надреза она звучит как надо — «Идеально!», после третьего пищит."""
    tr = SS.Track("trim")
    sec = tr.sec
    tim, meter = side_of(5808), side_of(5830)
    meadow_day(tr, 4)
    right = AD.TRIM_RIGHT
    pitch = [right[2] / size for size in right]        # длина после второго надреза — «в лад»
    needles = [1 - 1 / swr for swr in AD.TRIM_SWR]
    tr.fx(pop(), 3.6, side=0.0)
    for k, at in enumerate(AD.TRIM_SNIPS):
        end = side_of(5852 + right[k + 1])
        tr.fx(snip(0.5, k), at, side=end)
        tr.fx(twang(294 * pitch[k + 1], 0.16), at + 0.05, side=end)
        tr.fx(SS.fall(0.34, 1700, 700, 0.035), at + 0.08, side=end)
        tr.fx(RS.tonk(1850 + 260 * k, 0.12, k), at + 0.46, side=end)
        tr.fx(needle(np.linspace(needles[k], needles[k + 1], 9), 0.075), at + 0.2, side=meter)
        tr.fx(pop(0.08, (1000, 1250, 620)[k]), (5.75, 6.85, 9.35)[k], side=0.0)
    for k, (at, stand) in enumerate(((5.9, 5886), (7.7, 5881), (9.5, 5873))):
        for j in range(2):
            tr.fx(PS.paw_step(20 + 3 * k + j, 0.09), at + 0.04 + 0.12 * j, side=side_of(stand))
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.05), 7.02, side=tim)      # «Идеально!»
    tr.fx(PS.bzzt(0.3, 0.3, 3), 9.62, side=meter)                          # стрелка упёрлась в красное
    tr.fx(SS.fwip(0.05, 700, 1200, 0.14), 13.3, side=side_of(5873))
    tr.lines(side=voices(tr, {TIM: 5808, KIR: 5880}))
    keys = [(0, pitch[0])]
    for k, at in enumerate(AD.TRIM_SNIPS):
        keys += [(at + 0.06, pitch[k]), (at + 0.24, pitch[k + 1])]
    rate = ramp(int((sec + 0.1) * SR), keys)
    loop = bed(sec * 1.2 + 1.0)
    played = np.stack([SS.vary(loop[:, j], rate) for j in range(2)], axis=1)
    tr.music(SC3.edges(played, 0.001, 0.01), 0.0)
    return tr


# ------------------------------------------------------------------ 7. «ДИРЕКТОР» (17.2)
def yagi():
    """«Директор, вы в эфире!» — щёлк, волна побежала от антенны вправо, и — бз-з! — шёрстка дыбом: музыку выбило.
    Кир доволен — и музыка снова."""
    tr = SS.Track("yagi")
    tim, kir, rig, front = side_of(5796), side_of(5868), side_of(5816), side_of(5858)
    tx, hit = AD.YAGI_TX, AD.YAGI_HIT
    meadow_day(tr, 5)
    hops(tr, (2.75,), tim, 0.05)
    tr.fx(pop(), 5.5, side=0.0)
    tr.fx(SC3.shimmer((88, 91, 96), 0.09, 0.035), 5.62, side=side_of(5847))
    stroll(tr, 5880, 5868, 7.3, pace=2.0, vol=0.07, seed=10)
    tr.fx(SS.fwip(0.06, 600, 1300, 0.14), 7.8, side=kir)
    tr.fx(pop(0.09, 1200), 9.2, side=0.0)
    hops(tr, (9.15,), kir, 0.05)
    # Щёлк — волна бежит к Киру.
    tr.fx(PS.click(0.2, 1500), tx, side=rig)
    tr.fx(SC3.pan(SS.summed(RS.beam(0.5, True, 0.05), whoosh(0.5, 0.24, 7, 500, 3000)), front, kir), tx + 0.02)
    tr.fx(PS.zap(0.4), hit, side=kir)
    tr.fx(SS.boing(0.6, 230, 0.2), hit + 0.04, side=kir)
    tr.fx(PS.crackle(0.9, 34, 0.35, 7), hit + 0.1, side=kir)
    hops(tr, (hit,), kir, 0.05)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.05), 11.95, side=kir)
    tr.fx(SS.fwip(0.05, 600, 1200, 0.14), 12.6, side=kir)
    tr.lines(side=voices(tr, {TIM: 5796, KIR: lambda at: 5880 if at < 5 else 5868}))
    stop_and_return(tr, hit, 11.9, 0.3)
    return tr


# ------------------------------------------------------------------ 8. «КРУГОСВЕТНОЕ ЭХО» (2.10.6)
def echo():
    """Без музыки: «Мяу!» — и через 0,14 секунды то же самое из динамика. Тим объясняет — вступает музыка, огонёк сигнала
    облетает глобус по стерео. Перед последним «Мяу!» музыка снова молчит: слышно эхо, эхо, эхо."""
    tr = SS.Track("echo")
    tim, kir, rig, globe = side_of(5798), side_of(5880), side_of(5850), side_of(5822)
    begin, stop = 3.0, 11.05
    meadow_day(tr, 6)
    first, last = AD.ECHO_MEOWS
    for start, key, count in ((first, "echo_k1", 1), (AD.ECHO_GRUMBLE, "echo_k2", 1), (last, "echo_k1", 4)):
        tr.fx(PS.click(0.05, 1300), start - 0.05, side=kir)
        for k in range(1, count + 1):                  # каждый круг вокруг Земли — тише
            back = on_air(key, SS.SPEECH - 2.0 - 3.5 * (k - 1))
            tr.put("voice", SC3.pan(back, (rig, -0.5, 0.5, 0.0)[k - 1]), start + AD.ECHO_DELAY * k)
    tr.fx(PS.question(0.06), 0.97, side=kir)
    tr.fx(pop(), 5.4, side=0.0)
    tr.fx(pop(0.09, 1200), 7.0, side=0.0)
    # Сигнал облетает глобус: спереди громче, за глобусом — тише.
    a, b = AD.ECHO_SLOW
    t = clock(b - a)
    lap = np.array([AD.smooth(k) for k in np.linspace(0, 1, 200)])
    lap = np.interp(t / (b - a), np.linspace(0, 1, 200), lap)
    near = 0.6 + 0.4 * np.cos(2 * np.pi * lap)
    ping = SC3.glide(1250 + 260 * near) * (0.55 + 0.45 * np.sign(np.sin(2 * np.pi * 11 * t)))
    tr.fx(follow(SC3.edges(ping * near, 0.05, 0.08) * 0.06, globe + 0.55 * np.sin(2 * np.pi * lap)), a)
    tr.fx(lock(0.05), b, side=rig)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.045), 8.55, side=kir)
    tr.lines(side=voices(tr, {TIM: 5798, KIR: 5880}))
    tr.music(SC3.edges(bed(stop - begin), 0.25, 0.01), begin)
    tr.music(tape_stop(bed(0.6, stop - begin), 0.3), stop)
    return tr


# ------------------------------------------------------------------ 9. «СЕРАЯ ЛИНИЯ» (2.10.7)
def dawn():
    """Ночь: сверчки, храп Тима, музыка под подушкой. Светает — птички; щёлк трансивером — и эфир открылся: морзянка
    дальних станций плывёт со всех сторон, музыка вместе с ней. Встало солнце — станции ушли, и снова храп."""
    tr = SS.Track("dawn")
    sec, on = tr.sec, AD.DAWN_ON
    tim, kir, rig = side_of(5818), side_of(5872), side_of(5842)
    tr.fx(breeze(sec + 1, 351, 0.35), 0)
    night = SS.crickets(sec + 0.5, 285, 0.04)
    tr.fx(night * ramp(len(night), [(0, 1), (1.6, 1), (3.4, 0.2), (5.5, 0)])[:, None], 0)
    choir = birds(sec, 75, 0.04)
    tr.fx(choir * ramp(len(choir), [(0, 0), (1.8, 0), (3.2, 0.7), (10.6, 0.7), (11.8, 1.3)])[:, None], 0)
    for k, at in enumerate((0.15, 1.35)):
        tr.fx(SS.snore(1.15, 0.5, k), at, side=tim)
    hops(tr, (2.6, 3.3, 9.35), kir, 0.05)
    tr.fx(SS.peek(1100, 0.12), 3.6, side=tim)
    tr.fx(PS.click(0.2, 1500), on, side=rig)
    size = int((sec - on) * SR)
    grid = np.arange(0, sec - on + 0.05, 0.02)
    heard = np.interp(np.arange(size) / SR, grid, [AD.dawn_band(on + float(at)) for at in grid])
    for word, dit, f, spot, seed, skip in (("CQ", 0.06, 640, -0.6, 1, 0.0), ("MUR", 0.08, 880, 0.5, 2, 0.4),
                                           ("DX", 0.05, 1180, 0.1, 3, 0.9)):
        fading = 0.2 + 0.8 * SC3.wander(sec - on + 0.02, 0.9, 4600 + seed)[:size]      # замирания: сигнал плывёт
        tone_ = keyed(word, sec - on, dit, f, 0.075, skip)[:size]
        tr.fx(SC3.edges(tone_ * fading * heard, 0.25, 0.05), on, side=spot)
    tr.fx(ether(0.22 * (0.3 + 0.7 * heard), 2), on, side=rig)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.08, 0.04), on + 0.1, side=rig)
    tr.fx(pop(), 6.4, side=0.0)
    tr.fx(pop(0.09, 1200), 7.6, side=0.0)
    # Солнце встало: дальние станции ушли, котики спят.
    tr.fx(SS.fwip(0.03, 900, 500, 0.3), 11.3, side=kir)
    tr.fx(SS.snore(1.2, 0.45, 3), 12.95, side=kir)
    tr.lines(side=voices(tr, {TIM: 5818, KIR: 5872}))
    a, b = AD.DAWN_RAMPS[1]
    tr.music(blend(sec, [(0, 0), (on, 0), (on + 0.3, 1), (a, 1), (b, 0)], muffled, 0.5), 0.0)
    return tr


# ------------------------------------------------------------------ 10. «УДЛИНЯЮЩАЯ КАТУШКА» (28.1.1.3)
def coil():
    """Маленькая антенна — маленькая музыка: одни верха. Катушка встала на место — щёлк, дзынь, — и появился бас.
    Пунктир растёт — тон съезжает вниз: антенна длиннее — нота ниже. А в душе у Кира — бас."""
    tr = SS.Track("coil")
    sec, put_in = tr.sec, AD.COIL_IN
    tim, kir, whip = side_of(5806), side_of(5874), side_of(5844)
    meadow_day(tr, 7)
    stroll(tr, 5858, 5874, 2.3, seed=10)
    stroll(tr, 5806, 5832, 3.6, seed=20)
    tr.fx(SS.fwip(0.05, 600, 1200, 0.14), 2.6, side=tim)
    tr.fx(SS.summed(PS.clack(0.3, 900, 1), SS.boing(0.5, 170, 0.2)), put_in, side=whip)
    stroll(tr, 5832, 5806, 5.0, seed=30)
    a, b = AD.COIL_GHOST
    t = clock(b - a)
    longer = SC3.glide(900 * (150 / 900) ** (t / (b - a)))
    tr.fx(SC3.edges(longer * (0.8 + 0.2 * np.sin(2 * np.pi * 9 * t)), 0.08, 0.1) * 0.075, a, side=whip)
    tr.fx(SS.thud(0.3, 62, 5), b, side=whip)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.045), b, side=whip)
    tr.fx(pop(), 6.2, side=0.0)
    tr.fx(SS.fwip(0.05, 600, 1200, 0.14), 7.8, side=kir)
    # «…а в душе большой!» — вместе с Киром это говорит его душа, басом.
    tr.fx(pop(0.09, 1200), 9.5, side=0.0)
    said_at = next(at for at, key, _who in tr.said if key == "coil_k2")
    deep = SC3.level(SS.recording("coil_k2", "rubberband=pitch=0.5", "highpass=f=60"), SS.SPEECH - 4.5)
    word = 1.84                                        # здесь в реплике начинается «а в душе большой»
    deep = SC3.edges(deep[int(word * SR):], 0.04, 0.12)
    tr.put("voice", SC3.pan(deep, 0.35), said_at + word)
    tr.fx(sum(SC3.edges(SC3.aah(m, 1.7, 0.05, m), 0.3, 0.6) for m in (41, 48, 53)), 9.6, side=0.3)
    tr.fx(SS.purr(1.6, 0.22, 3), 10.9, side=kir)
    tr.fx(SS.fwip(0.05, 600, 1200, 0.14), 11.4, side=kir)
    tr.lines(side=voices(tr, {TIM: 5806, KIR: lambda at: 5858 if at < 2 else 5874}))
    keys = [(0, 0), (put_in, 0), (put_in + 0.3, 1)]
    tr.music(blend(sec, keys, lambda loop: through(loop, 1500, 6000), 3.6), 0.0)
    bass = muffled(bed(sec + 0.5), 180)
    tr.music(bass * ramp(len(bass), keys)[:, None] * 0.9, 0.0)
    return tr


SHORTS = {"polar": polar, "fox": fox, "meteor": meteor, "rain": rain, "trap": trap, "trim": trim, "yagi": yagi,
          "echo": echo, "dawn": dawn, "coil": coil}
SS.SHORTS = SHORTS               # build() из star_shorts_score собирает эти ролики


def build(code, seconds=None):
    """Звук ролика: стерео 48 кГц ровно на seconds, −15 LUFS, истинный пик ниже −1 dBTP. И отчёт по дорожкам."""
    return SS.build(code, seconds)


def main(codes):
    folder = AD.WORK / "sound"
    for code in (list(SHORTS) if codes == ["all"] else codes):
        out, facts = build(code)
        SC3.save(out, folder / f"{code}.wav")
        print(f"{code}: {facts['lufs']:.1f} LUFS, пик {facts['true_peak']:.1f} dBTP, дорожки {facts['rms']}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:] or ["all"])
