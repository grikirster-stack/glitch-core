"""Звук шортсов «„Капитал“ с котиками»: голоса, музыка и шумы десяти роликов — свой синтез на numpy.

    python3 tools/video/capital_shorts_score.py table     # .work/capital-shorts/sound/table.wav и громкость
    python3 tools/video/capital_shorts_score.py all

Музыка — та же, что в выпусках серии (resort_music.py, настроение «snow»), и она участвует в шутке: в «Столе» она
играет, только пока висит ценник; на «Фабрике» её разгоняет вместе с лентой; в «Рабочем дне» она спит вместе с Киром;
в «Воздухе» задерживает дыхание вместе с Тимом; в «Марше» остаётся один барабан — товары не идут; в остальных роликах
встаёт на главном ударе и возвращается с ответом. Рыбка-деньги звенит, как касса. Сведение, громкость (−15 LUFS) и
потолок пиков — общие с шортсами «Звёздного зёрнышка» (star_shorts_score.py), приёмы и луг — из шортсов физики и
робототехники. Секунды событий берутся из сценария (capital_shorts_director.py). Монтаж (capital_shorts_motion.py)
зовёт build(code, секунды).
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
import capital_shorts_director as CD  # noqa: E402
from capital_shorts_lines import LINES  # noqa: E402

# Сценарии прежних серий при импорте настраивают star3_director на себя — возвращаем «Капитал».
D3.CAST = "res://tools/video/capital_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = CD.VID, CD.RAW, CD.VOICE

SR = SS.SR
add, tone, clock = SC2.add, SC2.tone, SC3.clock
VOICE = CD.VOICE
TIM, KIR = CD.TIM, CD.KIR
bed, breeze, birds, tape_stop, whoosh = PS.bed, PS.breeze, PS.birds, PS.tape_stop, PS.whoosh
side_of, voices, later, stop_and_return = RS.side_of, RS.voices, RS.later, RS.stop_and_return
hops, stroll, whistle_bit, follow = RS.hops, RS.stroll, RS.whistle_bit, RS.follow
BAR_SEC = RS.BAR_SEC             # такт музыки серии, с

SS.VOICE = VOICE                 # реплики — голоса Тима и Кира из videos/capital-shorts/voice
SS.recording.cache_clear()


# ------------------------------------------------------------------ СЦЕНАРИЙ
@functools.lru_cache(maxsize=None)
def script(code):
    """Планы ролика из сценария: [(секунда начала, план)] и все реплики [(секунда, ключ, кто)]."""
    for key in LINES:
        D3.DUR[key] = ENV.duration(VOICE / f"{key}.wav")
    shots, said, start = [], [], 0.0
    for shot in CD.SHORTS[code][1]():
        shots.append((start, shot))
        said += [(start + t, key, who) for t, key, who in shot["say"]]
        start += shot["sec"]
    return shots, sorted(said), start


SS.script = script               # Track и build из star_shorts_score берут сценарий отсюда


# ------------------------------------------------------------------ МУЗЫКА
def muffled(sig, high=420):
    """Музыка из-под подушки: только низ (стерео)."""
    return np.stack([SC3.under(sig[:, k], high) for k in range(2)], axis=1)


def half_asleep(sec, keys, high=420, low_vol=0.9):
    """Музыка серии на весь ролик, но местами «под подушкой»: keys — [(секунда, 1 — открыта, 0 — приглушена)]."""
    loop = bed(sec + 0.5)
    t = np.arange(len(loop)) / SR
    awake = np.interp(t, [at for at, _ in keys], [value for _, value in keys])[:, None]
    return loop * awake + muffled(loop, high) * (1 - awake) * low_vol


def snippet(tr, t0, t1, start, rate=1.0, tape=0.22):
    """Кусок музыки с t0 до t1 (с секунды start петли); в конце плёнка встаёт. rate > 1 — быстрее и выше."""
    sec = t1 - t0
    cut = bed((sec + tape) * rate + 0.1, start)
    if rate != 1.0:
        cut = np.stack([SS.vary(cut[:, k], np.full(int((sec + tape) * SR), rate)) for k in range(2)], axis=1)
    edge = int(round(sec * SR))
    tr.music(SC3.edges(cut[:edge], 0.01, 0.01), t0)
    tr.music(tape_stop(cut[edge:edge + int(tape * SR)], tape), t1)


# ------------------------------------------------------------------ ВЕЩИ
def pop(vol=0.09, f=950):
    """Табло появилось или в нём новая строка."""
    return SC2.sfx_pop(vol, f)


def till(vol=0.1):
    """Касса: щелчок ящика и «дзынь» — считают деньги."""
    return SS.summed(SC2.sfx_tick(vol * 1.2, 900), np.concatenate([np.zeros(int(0.06 * SR)), tone(91, 0.7, "bell", vol)]),
                     np.concatenate([np.zeros(int(0.12 * SR)), tone(96, 0.8, "bell", vol * 0.8)]))


def strike(vol=0.12, seed=0):
    """Строку зачеркнули: карандаш «вжик» по бумаге."""
    sec = 0.24
    t = clock(sec)
    paper = SC3.band(SC3.noise(sec, 3100 + seed), 1800, 7000) * np.sin(np.pi * t / sec) ** 0.6
    return paper * (0.75 + 0.25 * np.sin(2 * np.pi * 70 * t)) * vol


def clink(f=2100, vol=0.12, seed=0):
    """Стеклянная банка: короткий звон."""
    t = clock(0.35)
    ring = (np.sin(2 * np.pi * f * t) + 0.5 * np.sin(2 * np.pi * f * 1.52 * t) * np.exp(-t * 6)
            + 0.3 * np.sin(2 * np.pi * f * 2.71 * t) * np.exp(-t * 14)) * np.exp(-t * 16)
    hit = SC3.band(SC3.noise(0.35, 3150 + seed), 2500, 9000) * np.exp(-t * 180) * 0.6
    return (ring * 0.6 + hit) * vol


def creaky(sec=0.3, vol=0.06, seed=0, f=290):
    """Кривая табуретка скрипит: дерево о дерево, мелкой дрожью."""
    t = clock(sec)
    freq = f + 120 * np.sin(np.pi * t / sec) + 18 * np.sin(2 * np.pi * (31 + seed) * t)
    stick = 0.55 + 0.45 * np.sign(np.sin(2 * np.pi * (43 + 5 * (seed % 3)) * t))
    sig = SC3.glide(freq) * stick + SC3.band(SC3.noise(sec, 3200 + seed), 500, 2200) * 0.25 * stick
    return SC3.under(sig * np.sin(np.pi * t / sec) ** 1.5, 2800) * vol


def planks(count=9, seed=0, vol=0.4):
    """Табуретка развалилась — «хрясь!»: треск, доски стучат о землю вразнобой."""
    rng = np.random.default_rng(3300 + seed)
    out = np.zeros(int(1.3 * SR))
    t = clock(0.3)
    snap = SC3.band(SC3.noise(0.3, 3301 + seed), 700, 6000) * np.exp(-t * 26) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 95 * t)))
    add(out, snap * 1.1, 0.0)
    add(out, SS.thud(0.9, 66, 7), 0.12)
    for k in range(count):
        at = 0.05 + min(0.85, rng.exponential(0.2))
        tt = clock(0.16)
        f = rng.uniform(180, 520)
        wood = np.sin(2 * np.pi * f * tt) * np.exp(-tt * 34) + 0.5 * np.sin(2 * np.pi * f * 2.7 * tt) * np.exp(-tt * 60)
        add(out, (wood + SC3.band(SC3.noise(0.16, 3310 + k), 1200, 5000) * np.exp(-tt * 160) * 0.5) * rng.uniform(0.3, 0.7), at)
    return SC3.edges(out, 0.001, 0.2) * vol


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


def splat(vol=0.35, seed=0):
    """Ломтик лёг на макушку — «шлёп!»: мягкий хлебный шлепок."""
    t = clock(0.22)
    soft = SC3.under(SC3.noise(0.22, 3450 + seed), 1500) * np.exp(-t * 42) * 1.8
    body = SC3.glide(170 + 130 * np.exp(-t * 45)) * np.exp(-t * 24)
    return SS.summed((soft + body) * vol, SS.slap(vol * 0.5))


def knife(sec=0.2, vol=0.1, seed=0):
    """Батон режут: «вжик-вжик» по корочке."""
    t = clock(sec)
    saw = np.abs(np.sin(2 * np.pi * t / sec)) ** 0.8
    crust = SC3.band(SC3.noise(sec, 3500 + seed), 1500, 6500) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 85 * t)))
    return SC3.edges(crust * saw, 0.008, 0.03) * vol


def block(kind, k=0, vol=0.3):
    """Блок поставлен: доска — глухо, крыша — черепичный цок, стекло — звон, дверь — деревянный удар пониже."""
    if kind == CD.ROOF:
        return SS.summed(PS.clack(vol * 0.5, 620 + 40 * (k % 3), k), SS.knock(k, vol * 0.6))
    if kind == CD.GLASS:
        return SS.summed(clink(1750, vol * 0.7, k), SS.knock(1, vol * 0.3))
    if kind in (CD.DOOR, CD.DOOR_OPEN):
        return SS.summed(SS.knock(0, vol), SS.thud(vol * 0.5, 100, k))
    return SS.summed(SS.knock(k, vol * 1.1), SS.thud(vol * 0.5, 120, k))


def hinge(sec=0.3, vol=0.05, seed=0):
    """Дверь открывается: петли поют вверх."""
    t = clock(sec)
    freq = 420 + 260 * t / sec + 22 * np.sin(2 * np.pi * 37 * t)
    sig = SC3.glide(freq) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 41 * t)))
    return SC3.under(sig * np.sin(np.pi * t / sec) ** 1.2, 3000) * vol


def bee_buzz(sec, vol=0.06, seed=0):
    """Настоящая пчела: пила с дрожью крыльев, тон плавает."""
    t = clock(sec)
    freq = 215 + 24 * np.sin(2 * np.pi * 1.7 * t) + 10 * SC3.wander(sec, 9, 3600 + seed)
    phase = np.cumsum(freq) / SR
    saw = 2 * (phase % 1.0) - 1
    wings = 0.75 + 0.25 * np.sin(2 * np.pi * 27 * t)
    return SC3.edges(SC3.band(saw * wings, 180, 3400), 0.12, 0.12) * vol


def drum(k=0, vol=0.3):
    """Барабан марша: на «левой» — бочка, на «правой» — малый с дробью."""
    t = clock(0.22)
    if k % 2 == 0:
        return SC3.glide(62 + 90 * np.exp(-t * 34)) * np.exp(-t * 17) * vol
    snare = SC3.band(SC3.noise(0.22, 3700 + k), 900, 7000) * np.exp(-t * 26) * 0.55
    return (snare + SC3.glide(185 + 40 * np.exp(-t * 60)) * np.exp(-t * 32) * 0.5) * vol


def rattle(k, vol=0.08):
    """Товар качнулся на месте: у яблока, кружки, яйца и хлеба — свой стук."""
    f = (330, 940, 1500, 250)[k % 4]
    out = np.zeros(int(0.4 * SR))
    for j, at in enumerate((0.0, 0.1, 0.22)):
        tt = clock(0.08)
        hit = np.sin(2 * np.pi * f * (1 + 0.06 * j) * tt) * np.exp(-tt * 70)
        add(out, hit * (1 - 0.25 * j) + SC3.under(SC3.noise(0.08, 3750 + k), 1500) * np.exp(-tt * 90) * 0.4, at)
    return out * vol


def bell_ring(vol=0.07, count=5):
    """Звонок «смена кончилась»: частый колокольчик."""
    out = np.zeros(int((count * 0.075 + 1.0) * SR))
    for k in range(count):
        add(out, tone(93, 0.35 if k < count - 1 else 0.9, "bell", vol * (0.8 + 0.2 * (k % 2))), k * 0.075)
    return out


def meadow_day(tr, seed):
    """Луг под всеми роликами: ветерок и далёкие птички (в каждом — свои)."""
    tr.fx(breeze(tr.sec + 1, 291 + 2 * seed), 0)
    tr.fx(birds(tr.sec, 43 + 2 * seed), 0)


# ------------------------------------------------------------------ 1. «ПРОДАЮ ВОЗДУХ» (гл. 1, разд. 1)
def air():
    """Кир звенит банкой о прилавок. Тим вдыхает полной грудью; лапка на рот — и музыка задерживает дыхание вместе с
    ним; выдох — «ф-ф-ф», и музыка снова дышит. Цена воздуха со свистом падает до нуля. Банка — дзынь!"""
    tr = SS.Track("air")
    sec = tr.sec
    tim, jar = side_of(5800), side_of(5869)
    hold, out = 6.06, 7.85
    meadow_day(tr, 0)
    for k in range(1, 8):                              # банка подпрыгивает в лапке и звякает о стойку
        tr.fx(clink(1900 + 120 * (k % 2), 0.07, k), 0.1 + k / 2.8, side=jar)
    tr.fx(pop(), 1.6, side=0.0)
    # Вдох полной грудью.
    t = clock(0.9)
    breath_in = SC3.sweep(0.9, 500, 3000, 3801, 1.2)[:len(t)] * (t / 0.9) ** 1.2
    tr.fx(SC3.edges(breath_in, 0.05, 0.05) * 0.4, 5.15, side=tim)
    # «Не дыши!» — банку на стойку, бегом к Тиму, лапкой — на рот.
    tr.fx(SS.summed(clink(1800, 0.09, 9), SS.knock(1, 0.08)), 5.3, side=jar)
    stroll(tr, 5880, 5815, 5.35, pace=2.2, vol=0.06, seed=10)
    tr.fx(SS.slap(0.09), hold, side=side_of(5808))
    tr.fx(SS.squeak(0.05, 0.3), hold + 0.55, side=tim)          # щёки надулись — тоненько скрипит
    tr.fx(SS.squeak(0.06, 0.35), hold + 1.15, side=tim)
    # Выдох: «ф-ф-ф», Кира отнесло, шёрстка дыбом.
    tr.fx(PS.blow(0.75, 0.6, 1), out, side=tim)
    tr.fx(whoosh(0.5, 0.12, 3, 500, 2400), out + 0.05, side=side_of(5824))
    tr.fx(SS.fwip(0.07, 500, 1300, 0.2), out + 0.08, side=side_of(5826))
    # Нет труда — нет и стоимости: цена падает до нуля.
    tr.fx(SS.fall(0.4, 1300, 330, 0.08), 10.3, side=0.0)
    tr.fx(SS.summed(pop(0.09, 420), SS.thud(0.14, 90, 2)), 10.62, side=0.0)
    stroll(tr, 5828, 5880, 11.0, pace=1.2, seed=30)
    # «Тогда продаю банки! Воздух — в подарок!»
    tr.fx(SS.summed(clink(2200, 0.14, 11), SS.fwip(0.05, 700, 1500, 0.12)), 12.6, side=jar)
    tr.fx(pop(0.09, 1050), 12.75, side=0.0)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.045), 13.0, side=jar)
    tr.fx(SS.summed(pop(0.09, 1250), SC3.shimmer((88, 93), 0.07, 0.04)), 13.8, side=0.0)
    tr.lines(side=voices(tr, {TIM: 5800, KIR: lambda at: 5880 if at < 5 or at > 12 else 5822}))
    tr.music(SC3.edges(half_asleep(sec, [(0, 1), (hold, 1), (hold + 0.12, 0), (out, 0), (out + 0.15, 1)], 300, 0.6),
                       0.001, 0.01), 0.0)
    return tr


# ------------------------------------------------------------------ 2. «ТАБУРЕТ ЗА СТО РЫБОК» (гл. 1, разд. 1)
def lazy():
    """Кир хлопает по кривой табуретке — скрипит. «Час» на табло тикает, «3 дня» зачёркнуты. Кир прыгнул, сел — скрип…
    хрясь! — доски вразнобой, и музыка встала. «Зато мой — разборный!» — и музыка снова."""
    tr = SS.Track("lazy")
    kir, stool = side_of(5868), side_of(5850)
    crash = 12.7
    meadow_day(tr, 1)
    for k, at in enumerate((0.35, 0.65, 0.95)):
        tr.fx(SS.summed(SS.slap(0.1), SS.knock(k, 0.14)), at + 0.07, side=stool)
        tr.fx(creaky(0.28, 0.075, k, 270 + 40 * k), at + 0.1, side=stool)
    tr.fx(creaky(0.4, 0.035, 5, 240), 1.45, side=stool)
    tr.fx(pop(), 0.7, side=0.0)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.06, 0.045), 5.7, side=kir)
    hops(tr, (7.15,), kir, 0.05)
    # «Считают обычное время — час»: тик-так; «3 дня» зачёркнуты.
    tr.fx(pop(0.09, 1100), 11.0, side=0.0)
    for k in range(4):
        tr.fx(SC2.sfx_tick(0.09, (1500, 1150)[k % 2]), 11.12 + 0.22 * k, side=0.0)
    tr.fx(strike(0.13, 1), 12.0, side=0.0)
    # Прыг на табуретку — скрип — хрясь!
    tr.fx(SS.fwip(0.07, 600, 1200, 0.14), 12.35, side=kir)
    tr.fx(creaky(0.16, 0.13, 7, 360), 12.56, side=stool)
    tr.fx(planks(10, 1, 0.42), crash, side=stool)
    tr.fx(SC2.sfx_puff(0.12, 61), crash + 0.12, side=stool)
    tr.fx(rattle(3, 0.09), 13.15, side=stool)                 # последняя доска улеглась
    stroll(tr, 5852, 5864, 13.4, seed=20)
    tr.fx(SS.knock(2, 0.09), 13.9, side=stool)
    tr.lines(side=voices(tr, {TIM: 5806, KIR: lambda at: 5868 if at < 12 else 5856}))
    stop_and_return(tr, crash, 13.75, 0.4)
    return tr


# ------------------------------------------------------------------ 3. «СТОЛ ВСТАЛ НА ГОЛОВУ» (гл. 1, разд. 4)
TAP_RATE = 4.4                   # стол касается травы столько раз в секунду: восьмые музыки серии (132 уд/мин)
TAP_FROM = CD.RUN_UP + 1 / 60    # «часы» пляски идут с начала разбега плана и на кадр впереди


def table():
    """Музыка играет, только пока висит ценник: повесил — стол на голове и отстукивает восьмые столешницей; снял — и
    плёнка встала. Кир с ценником — тоже вверх лапками, и музыка ещё быстрее. «Ты же бесценный!» — и музыка играет уже
    без ценника, под мурлыканье."""
    tr = SS.Track("table")
    sec = tr.sec
    tim, desk, kir, perch = side_of(5806), side_of(5845), side_of(5861), side_of(5876)
    dances = ((1.35, 5.45), (7.4, 8.05))
    meadow_day(tr, 2)

    def taps(t0, t1):
        """Столешница касается травы — в такт пляске на экране (capital_shorts_folk.gd: TABLE)."""
        first = int(np.ceil((t0 + TAP_FROM) * TAP_RATE + 0.2))
        for k in range(first, int((t1 + TAP_FROM) * TAP_RATE) + 1):
            tr.fx(SS.knock(k, 0.15 if k % 2 == 0 else 0.09), k / TAP_RATE - TAP_FROM, side=desk)

    def turn_over(at, up):
        tr.fx(SS.fwip(0.07, *((420, 1200) if up else (1200, 420)), 0.3), at, side=desk)
        tr.fx(SS.summed(SS.knock(0, 0.3), SS.thud(0.25, 85, 3)), at + 0.39, side=desk)

    def tag(at, on):
        tr.fx(SS.summed(SC2.sfx_tick(0.1, 2100 if on else 1500), PS.click(0.06, 2600)), at, side=desk)

    for at in (0.75, 6.8):
        tag(at, True)
        turn_over(at + 0.2, True)
    for at in (5.45, 8.05):
        tag(at, False)
        turn_over(at, False)
    for t0, t1 in dances:
        taps(t0, t1)
    # Табло: с ценником — пляшет, без ценника — стоит.
    tr.fx(pop(), 5.55, side=0.0)
    tr.fx(SC2.sfx_tick(0.07, 1500), 7.1, side=0.0)
    tr.fx(PS.question(0.05), 8.1, side=0.0)
    # Кир с ценником сам встаёт на голову — и пляшет в воздухе.
    stroll(tr, 5861, 5876, 8.45, seed=10)
    tag(8.95, True)
    tr.fx(SS.fwip(0.09, 420, 1400, 0.28), 9.15, side=perch)
    tr.fx(SS.thud(0.25, 95, 5), 9.44, side=perch)
    tr.fx(pop(0.09, 1200), 9.42, side=0.0)
    for k in range(4):
        tr.fx(PS.paw_step(80 + k, 0.09), 9.55 + 0.21 * k, side=perch)
    # Тим бежит, снимает ценник — и тот улетает за кадр.
    stroll(tr, 5806, 5866, 9.5, pace=1.6, vol=0.06, seed=30)
    tag(10.45, False)
    tr.fx(SS.fwip(0.08, 1300, 500, 0.25), 10.5, side=perch)
    tr.fx(SS.thud(0.2, 100, 6), 10.84, side=perch)
    tr.fx(whoosh(0.5, 0.14, 4, 2200, 700), 10.62, side=tim)
    tr.fx(pop(0.09, 1350), 10.6, side=0.0)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.07, 0.05), 10.9, side=kir)
    tr.fx(SS.purr(1.5, 0.3, 1), 11.0, side=kir)
    tr.lines(side=voices(tr, {TIM: lambda at: 5806 if at < 9 else 5850, KIR: lambda at: 5861 if at < 9 else 5876}))
    # Музыка = ценник. Доли — на касаниях стола: петля вступает с такой секунды, чтобы восьмые совпали.
    beat = 1 / TAP_RATE
    place = 0.0
    for t0, t1 in dances:
        phase = (t0 + TAP_FROM) % beat
        snippet(tr, t0, t1, place + phase)
        place += 4 * BAR_SEC
    snippet(tr, 9.42, 10.45, 0.0, rate=1.14)
    tr.music(later(sec, 10.95, 8 * BAR_SEC), 10.95)
    return tr


# ------------------------------------------------------------------ 4. «СЪЕЛ ДЕНЬГИ» (гл. 1, разд. 3; гл. 3)
def fish():
    """Сколько за яблоко — столько и «чпок»: одно яблоко, три молока, два яйца. Рыбка на прилавке — «дзынь!», как касса.
    «Ам!» — деньги хрустнули, и музыка встала. «Деньги — тоже товар!» — и музыка снова."""
    tr = SS.Track("fish")
    tim, desk, kir = side_of(5814), side_of(5866), side_of(5888)
    bite = 10.45
    meadow_day(tr, 3)
    for at, count, x, f in ((0.2, 1, 5872, 760), (1.05, 3, 5880, 900), (2.75, 2, 5888, 1080)):
        for k in range(count):
            tr.fx(SS.summed(pop(0.11, f * (1 + 0.12 * k)), SS.knock(k, 0.05)), at + 0.16 * k, side=side_of(x))
    # Тим кладёт на прилавок рыбку — цены считают в рыбках.
    stroll(tr, 5814, 5848, 5.5, seed=10)
    tr.fx(SS.summed(SC3.flop(1) * 0.5, SS.knock(1, 0.08)), 6.55, side=desk)
    tr.fx(till(0.09), 6.6, side=desk)
    stroll(tr, 5848, 5818, 6.75, seed=20)
    # «А мы возьмём рыбку!» — хвать и ам!
    stroll(tr, 5892, 5876, 9.15, pace=1.5, vol=0.04, seed=30)
    tr.fx(SS.fwip(0.07, 600, 1300, 0.14), 9.6, side=desk)
    tr.fx(crunch(1.0, 1), bite, side=kir)
    tr.fx(SS.fall(0.4, 1500, 500, 0.05), bite + 0.12, side=kir)
    hops(tr, (bite,), tim)
    tr.fx(SS.gulp(0.2), 11.75, side=kir)
    # «Деньги — тоже товар! Ням.»
    tr.fx(crunch(0.8, 2), 13.5, side=kir)
    tr.fx(strike(0.13, 2), 13.55, side=0.0)
    tr.fx(SC3.shimmer((84, 88, 91, 96), 0.07, 0.045), 13.6, side=kir)
    tr.lines(side=voices(tr, {TIM: 5816, KIR: 5888}))
    stop_and_return(tr, bite, 12.35)
    return tr


# ------------------------------------------------------------------ 5. «ТОВАРЫ, ШАГОМ МАРШ!» (гл. 2)
def walk():
    """«Левой! Левой!» — музыка замолчала, один барабан: Кир марширует, товары только стучат на месте. Потом всё летит
    Тиму на голову — каждая вещь своей нотой вверх, и башенка уходит под марш."""
    tr = SS.Track("walk")
    sec = tr.sec
    tim, kir = side_of(5806), side_of(5900)
    order, again = 2.95, 4.85
    meadow_day(tr, 4)
    tr.fx(SS.fwip(0.05, 600, 1200, 0.12), 0.1, side=kir)
    tr.fx(SS.fwip(0.06, 1200, 700, 0.12), 1.1, side=kir)
    step = 0.5 / 1.6                                   # шаг на gait 1.6, с
    for k in range(6):
        tr.fx(drum(k, 0.3), order + 0.02 + k * step, side=kir)
        tr.fx(PS.paw_step(10 + k, 0.09), order + 0.02 + k * step, side=kir)
    for at in (3.0, 4.05):
        for k, x in enumerate((5838, 5852, 5866, 5880)):
            tr.fx(rattle(k, 0.11), at + 0.05 * k, side=side_of(x))
    tr.fx(pop(), 6.4, side=0.0)
    # «Поздравляю! Ты теперь товаровладелец!» — вещи летят на макушку: до, ми, соль, до.
    came_from, start = 5900, 9.45
    for k, (at, stand, note) in enumerate(((9.9, 5892, 72), (10.3, 5878, 76), (10.65, 5864, 79), (11.0, 5850, 84))):
        stroll(tr, came_from, stand, start, vol=0.04, seed=20 + 3 * k)
        came_from, start = stand, at + 0.05
        tr.fx(SS.fwip(0.08, 500 + 60 * k, 1300 + 100 * k, 0.3), at, side=0.5 * (side_of(stand) + tim))
        tr.fx(SS.summed(tone(note, 0.4, "pluck", 0.16), SS.knock(k, 0.16)), at + 0.35, side=tim)
    tr.fx(SS.summed(pop(0.1, 1250), SC3.shimmer((84, 88, 91), 0.05, 0.04)), 10.2, side=0.0)
    # «На ярмарку — шагом марш!» — Тим уходит с башенкой, Кир марширует следом.
    stroll(tr, 5806, 5750, 12.0, pace=0.8, seed=40)
    stroll(tr, 5850, 5772, 12.35, pace=1.15, vol=0.06, seed=50)
    for k in range(7):
        away = max(0.35, 1 - 0.11 * k)
        tr.fx(drum(k, 0.26 * away), 12.0 + k * step * 0.96, side=side_of(5806 - 10 * k))
        tr.fx(rattle(k, 0.07 * away), 12.08 + k * step * 0.96, side=side_of(5804 - 10 * k))
    tr.lines(side=voices(tr, {TIM: 5806, KIR: lambda at: 5900 if at < 9 else (5885 if at < 11 else 5846)}))
    tr.music(SC3.edges(bed(order), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, order), 0.35), order)
    tr.music(later(sec, again, 8 * BAR_SEC), again)
    return tr


# ------------------------------------------------------------------ 6. «ДЕНЬГИ — ТОВАР — ДЕНЬГИ» (гл. 4)
def formula():
    """Рыбки летают туда и обратно, каждая звенит монеткой; яблоко — «чпок». «И зачем?» — и музыка сама задумалась.
    За три рыбки — три монетки вверх, касса: дзынь! И тут музыка смолкает: Кир невинно насвистывает…"""
    tr = SS.Track("formula")
    sec = tr.sec
    tim, kir, mid = side_of(5808), side_of(5868), side_of(5838)
    meadow_day(tr, 5)

    def fish_toss(at, to_side, k, note):
        """Рыбка перелетела: свист, шлепок и монетка."""
        tr.fx(SS.fish_flight(0.45, 0.06), at, side=mid)
        tr.fx(SS.summed(SC3.flop(k) * 0.35, tone(note, 0.35, "bell", 0.05)), at + 0.45, side=to_side)

    def apple_toss(at, to_side, length=0.35):
        tr.fx(SS.fwip(0.05, 500, 1000, length * 0.8), at, side=mid)
        tr.fx(SS.plop(0.16, 5), at + length, side=to_side)

    # Купил за две — продал за две.
    for k, at in enumerate((0.35, 0.5)):
        fish_toss(at, tim, k, 88 + 3 * k)
    apple_toss(0.6, kir)
    apple_toss(1.6, tim)
    for k, at in enumerate((1.75, 1.9)):
        fish_toss(at, kir, 2 + k, 88 + 3 * k)
    # «Деньги — товар — деньги!»
    tr.fx(pop(), 4.9, side=0.0)
    hops(tr, (4.95,), kir, 0.05)
    tr.fx(SS.fwip(0.04, 600, 1100, 0.2), 6.5, side=tim)
    tr.fx(SS.fwip(0.04, 1100, 600, 0.2), 8.0, side=tim)
    for k in range(2):                                 # две — и те же две: два одинаковых «тук»
        tr.fx(SS.summed(SC2.sfx_tick(0.09, 900), SS.knock(1, 0.12)), 9.6 + 0.18 * k, side=0.0)
    # «Тогда купи его у меня за три!»
    for k, at in enumerate((10.5, 10.62)):
        fish_toss(at, tim, 4 + k, 88 + 3 * k)
    apple_toss(10.6, kir, 0.3)
    for k, at in enumerate((11.4, 11.55, 11.7)):
        fish_toss(at, kir, 6 + k, 88 + 4 * k)
    apple_toss(11.9, tim, 0.3)
    tr.fx(till(0.11), 12.2, side=kir)
    # «Погоди…» — Кир отвернулся и насвистывает. «…моя?!»
    tr.fx(whistle_bit(((84, 0.16), (88, 0.16), (91, 0.3), (88, 0.18), (84, 0.34)), 0.05), 13.4, side=kir)
    tr.fx(SS.peek(1500, 0.14), 14.25, side=tim)
    hops(tr, (14.25,), tim)
    tr.lines(side=voices(tr, {TIM: 5808, KIR: 5868}))
    # Музыка: смолкла перед «И зачем?», вернулась с «По Марксу!», смолкла на «Погоди…» — слышно, как Кир свистит.
    wonder, answer, wait = 2.72, 3.85, 12.5
    tr.music(SC3.edges(bed(wonder), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, wonder), 0.4), wonder)
    tr.music(SC3.edges(bed(wait - answer, 4 * BAR_SEC), 0.1, 0.01), answer)
    tr.music(tape_stop(bed(0.6, 4 * BAR_SEC + wait - answer), 0.45), wait)
    tr.music(SC3.edges(bed(sec - 14.3 + 0.5, 8 * BAR_SEC), 0.02, 0.01), 14.3)
    return tr


# ------------------------------------------------------------------ 7. «СТРОЮ КАК ПЧЕЛА» (гл. 5)
def bee():
    """Кир кладёт доски вразнобой, Тим — ровно, как по нотам. Пчела жужжит и кружит слева направо. Кир стучит изнутри:
    тук-тук-тук — и музыка встала. Скрипнула дверь у Тима — и музыка снова."""
    tr = SS.Track("bee")
    kir, home = side_of(5896), side_of(5816)
    stuck = 8.6
    meadow_day(tr, 6)
    for k, (at, x, kind) in enumerate(((0.25, 5912, CD.PLANKS), (0.5, 5912, CD.PLANKS), (0.75, 5912, CD.ROOF),
                                       (1.0, 5896, CD.ROOF), (1.25, 5880, CD.ROOF), (1.55, 5880, CD.PLANKS),
                                       (1.85, 5880, CD.PLANKS))):
        tr.fx(block(kind, k, 0.26), at, side=side_of(x))
    tr.fx(pop(), 3.0, side=0.0)
    # Чертёж засветился — и дом строится по нему.
    tr.fx(SC3.shimmer((79, 84, 88, 91), 0.09, 0.04), 3.9, side=home)
    tr.fx(pop(0.09, 1150), 6.0, side=0.0)
    for k, (at, kind) in enumerate(((5.75, CD.PLANKS), (5.9, CD.GLASS), (6.05, CD.DOOR), (6.2, CD.DOOR), (6.35, CD.ROOF),
                                    (6.4, CD.ROOF), (6.45, CD.ROOF), (6.5, CD.ROOF), (6.55, CD.ROOF))):
        tr.fx(block(kind, 10 + k, 0.2 if kind != CD.ROOF else 0.14), at, side=home + 0.05 * (k % 3 - 1))
    # Пчела: влетела справа, полтора круга над крышей, улетела.
    span = 1.7
    t = clock(span)
    k = np.clip((t - 0.0) / 1.6, 0, 1)
    angle = 2 * np.pi * 1.5 * np.clip((k - 0.2) / 0.65, 0, 1)
    x = np.where(k < 0.2, 5940 - 22 * k / 0.2, np.where(k < 0.85, 5896 + 22 * np.cos(angle), 5874 + 71 * (k - 0.85) / 0.15))
    tr.fx(follow(bee_buzz(span, 0.24, 1), np.clip((x - RS.CAM) / RS.REACH, -0.7, 0.7)), 7.0)
    for j in range(4):
        tr.fx(SS.flap(0.1, j), 7.35 + 0.16 * j, side=kir)
    # Дверь-то где?! Тук-тук-тук изнутри.
    for j, at in enumerate((8.6, 8.85, 9.1)):
        tr.fx(SS.summed(SS.knock(j, 0.34), SS.thud(0.16, 110, j)), at, side=kir)
    tr.fx(SC3.drip(1900, 0.07), 9.55, side=kir)
    tr.fx(SS.summed(pop(0.09, 700), SC2.sfx_tick(0.05, 600)), 9.6, side=0.0)
    # Тим входит в свою дверь.
    tr.fx(hinge(0.3, 0.07, 1), 10.3, side=side_of(5832))
    stroll(tr, 5864, 5816, 10.45, pace=1.5, seed=30)
    tr.fx(block(CD.DOOR, 3, 0.2), 11.3, side=side_of(5832))
    tr.lines(side=voices(tr, {TIM: 5864, KIR: 5896}))
    stop_and_return(tr, stuck, 10.35, 0.35)
    return tr


# ------------------------------------------------------------------ 8. «РАБОЧИЙ ДЕНЬ КОТИКА» (гл. 8)
def day():
    """Кир спит — и музыка спит: из-под подушки, под храп. Проснулся — открылась. Часы на табло тают, каждый тик ниже.
    Рыбка в ящик — звонок «смена кончилась», и музыка с Киром снова под подушку."""
    tr = SS.Track("day")
    sec = tr.sec
    tim, kir, box = side_of(5810), side_of(5856), side_of(5900)
    meadow_day(tr, 7)
    for k, at in enumerate((0.3, 2.3, 4.3)):
        tr.fx(SS.snore(1.6, 0.5, k), at, side=kir)
    tr.fx(SS.snore(1.6, 0.5, 0), 12.75, side=kir)
    tr.fx(pop(0.07, 900), 0.3, side=0.0)
    # Сон, еда, умывание, погладиться — от суток остаётся всё меньше.
    for k, at in enumerate((6.6, 7.6, 8.8, 9.8)):
        tr.fx(SS.summed(pop(0.08, 1150 - 160 * k), SC2.sfx_tick(0.08, 1500 - 220 * k)), at, side=0.0)
    tr.fx(SS.fwip(0.05, 600, 1200, 0.12), 7.6, side=kir)
    tr.fx(crunch(0.7, 3), 7.8, side=kir)
    tr.fx(crunch(0.7, 4), 8.15, side=kir)
    tr.fx(whoosh(0.45, 0.1, 6, 600, 2200), 8.4, side=0.5 * (kir + tim))
    tr.fx(PS.clack(0.08, 1500, 2), 8.9, side=side_of(5794))
    for k in range(3):
        tr.fx(SS.lick(k, 0.4), 8.78 + 0.22 * k, side=kir)
    stroll(tr, 5810, 5841, 9.2, seed=10)
    tr.fx(PS.rub(0.6, 3.3, 0.06, 2), 9.98, side=kir)
    tr.fx(SS.purr(1.0, 0.34, 2), 9.92, side=kir)
    tr.fx(SC3.shimmer((84, 88, 91), 0.07, 0.04), 9.95, side=kir)
    stroll(tr, 5841, 5810, 10.6, seed=20)
    # Работа: одна рыбка. Звонок!
    stroll(tr, 5856, 5876, 10.75, seed=30)
    tr.fx(SS.fish_flight(0.25, 0.08), 11.35, side=0.5 * (kir + box))
    tr.fx(SS.summed(SS.plop(0.3, 4), SS.knock(1, 0.12)), 11.6, side=box)
    tr.fx(SS.summed(pop(0.08, 1300), SC3.shimmer((88, 93), 0.06, 0.03)), 11.42, side=0.0)
    tr.fx(bell_ring(0.05, 6), 11.62, side=0.2)
    hops(tr, (11.6,), side_of(5876), 0.05)
    stroll(tr, 5876, 5856, 11.95, seed=40)
    tr.fx(SS.thud(0.2, 80, 8), 12.52, side=kir)
    tr.lines(side=voices(tr, {TIM: 5810, KIR: lambda at: 5856 if at < 11 else 5874}))
    tr.music(SC3.edges(half_asleep(sec, [(0, 0), (5.3, 0), (5.6, 1), (12.4, 1), (12.8, 0)], 380, 1.0), 0.001, 0.01), 0.0)
    return tr


# ------------------------------------------------------------------ 9. «НЕ МОЙ УЧАСТОК» (гл. 12)
def division():
    """Семьдесят два мастера — иголка звенит из лап в лапы. Нож по батону, хлеб лёг, рыбка легла, второй хлеб…
    шлёп — Тиму на макушку: музыка встала. «А куда — не мой участок!» — и третий туда же: шлёп, и музыка опять встала."""
    tr = SS.Track("division")
    sec = tr.sec
    tim, kir, desk, loaf = side_of(5844), side_of(5872), side_of(5858), side_of(5886)
    first, second = 7.2, 9.55
    meadow_day(tr, 8)
    # Иголка — из рук в руки: тонкие «дзинь» бегут слева направо, один за другим.
    for k in range(16):
        note = (96, 98, 100, 103)[k % 4]
        tr.fx(tone(note, 0.14, "bell", 0.022), 1.55 + 0.17 * k, side=-0.6 + 1.2 * k / 15)
    tr.fx(pop(), 1.5, side=0.0)
    for k, at in enumerate((5.0, 6.55, 8.85)):
        tr.fx(knife(0.2, 0.34, k), at, side=loaf)
        tr.fx(SS.fwip(0.03, 700, 1100, 0.1), at + 0.3, side=kir)
    tr.fx(pop(0.09, 1050), 5.7, side=0.0)
    tr.fx(SS.summed(splat(0.12, 1), SS.knock(1, 0.06)), 6.15, side=desk)
    tr.fx(SC3.flop(3) * 0.5, 6.6, side=desk)
    # Шлёп! «Кир!» И ещё раз: шлёп!
    tr.fx(SS.fwip(0.08, 500, 1300, 0.28), 6.9, side=0.5 * (tim + kir))
    tr.fx(splat(0.5, 2), first, side=tim)
    hops(tr, (7.3,), tim, 0.03)
    tr.fx(SS.fwip(0.08, 500, 1300, 0.32), 9.2, side=0.5 * (tim + kir))
    tr.fx(splat(0.5, 3), second, side=tim)
    tr.fx(SS.summed(pop(0.09, 600), SC2.sfx_tick(0.07, 700)), 9.4, side=0.0)
    tr.lines(side=voices(tr, {TIM: 5844, KIR: 5872}))
    back, last = 7.95, 10.35
    tr.music(SC3.edges(bed(first), 0.001, 0.01), 0.0)
    tr.music(tape_stop(bed(0.6, first), 0.4), first)
    tr.music(SC3.edges(bed(second - back, 4 * BAR_SEC), 0.1, 0.01), back)
    tr.music(tape_stop(bed(0.6, 4 * BAR_SEC + second - back), 0.4), second)
    tr.music(later(sec, last, 8 * BAR_SEC), last)
    return tr


# ------------------------------------------------------------------ 10. «ФАБРИКА РЫБОК» (гл. 13, разд. 4)
def machine():
    """Лента стрекочет: щелчок на каждые восемь точек пути. Рыбка — в ящик, рыбка — в ящик. Пульт: щёлк — лента
    разгоняется, и музыка вместе с ней; Кир глотает рыбку за рыбкой, лишние шлёпаются на траву. Щёлк — лента встала, и
    плёнка тоже."""
    tr = SS.Track("machine")
    sec = tr.sec
    tim, kir, belt, box = side_of(5792), side_of(5878), side_of(5843), side_of(5906)
    meadow_day(tr, 9)
    t = np.arange(int((sec + 0.5) * SR)) / SR
    coarse = np.arange(0, sec + 0.51, 0.01)
    speed = np.interp(t, coarse, [max(0.0, CD.belt_speed(float(at))) if at < CD.HALT else 0.0 for at in coarse])
    level = speed / CD.FAST_V
    tr.fx(RS.motor(0.75 * level, 21, 0.055, 130.0, 260.0), 0, side=belt)
    way = np.cumsum(speed) / SR
    for at in np.flatnonzero(np.diff(np.floor(way / 8.0)) > 0) / SR:
        tr.fx(SC2.sfx_tick(0.045, 620 + 90 * (int(round(at * 100)) % 2)), at, side=belt)
    # Рыбки: в ящик — «плюх», в рот — «глоть», мимо — «шлёп».
    _way_at, _start, _enter, arrive = CD.belt_fish(sec)
    eaten = 0
    for k, at in enumerate(arrive):
        fate = CD.fish_fate(k, at)
        if fate == "box":
            tr.fx(SS.fwip(0.06, 500, 1200, 0.3), at, side=0.5 * (kir + box))
            tr.fx(SS.summed(SS.plop(0.22, k), SS.knock(k, 0.09)), at + 0.4, side=box)
        elif fate == "eat":
            tr.fx(SS.fwip(0.03, 700, 1200, 0.08), at, side=kir)
            tr.fx(SS.gulp(0.13 + 0.01 * (eaten % 3)), at + 0.1, side=kir)
            eaten += 1
        elif fate == "fall":
            tr.fx(SC3.flop(k) * 0.45, at + 0.3, side=side_of(5870))
    tr.fx(pop(), 4.0, side=0.0)
    tr.fx(pop(0.09, 1150), 6.5, side=0.0)
    tr.fx(PS.click(0.16, 1600), CD.SPEED_UP, side=tim)
    tr.fx(SS.fwip(0.06, 300, 1100, 0.7), CD.SPEED_UP + 0.05, side=belt)
    # Стоп. Кир круглый и счастливый.
    tr.fx(PS.click(0.16, 1300), CD.BRAKE, side=tim)
    tr.fx(PS.clack(0.12, 420, 3), CD.HALT, side=belt)
    tr.fx(SS.boing(0.3, 210, 0.09), 13.1, side=kir)
    tr.lines(side=voices(tr, {TIM: 5792, KIR: 5878}))
    # Музыка — на ленте: быстрее лента — быстрее и выше музыка; лента встала — и плёнка.
    slow = CD.SLOW_V / CD.FAST_V
    rate = 1 + 0.26 * np.clip((level[:int(CD.BRAKE * SR)] - slow) / (1 - slow), 0, 1)
    loop = bed(sec * 1.35 + 1.0)
    played = np.stack([SS.vary(loop[:, j], rate) for j in range(2)], axis=1)
    tr.music(SC3.edges(played, 0.001, 0.01), 0.0)
    stopped = int(rate.sum())
    tr.music(tape_stop(loop[stopped:stopped + int(0.6 * SR)], 0.4), CD.BRAKE)
    return tr


SHORTS = {"air": air, "lazy": lazy, "table": table, "fish": fish, "walk": walk, "formula": formula, "bee": bee,
          "day": day, "division": division, "machine": machine}
SS.SHORTS = SHORTS               # build() из star_shorts_score собирает эти ролики


def build(code, seconds=None):
    """Звук ролика: стерео 48 кГц ровно на seconds, −15 LUFS, истинный пик ниже −1 dBTP. И отчёт по дорожкам."""
    return SS.build(code, seconds)


def main(codes):
    folder = CD.WORK / "sound"
    for code in (list(SHORTS) if codes == ["all"] else codes):
        out, facts = build(code)
        SC3.save(out, folder / f"{code}.wav")
        print(f"{code}: {facts['lufs']:.1f} LUFS, пик {facts['true_peak']:.1f} dBTP, дорожки {facts['rms']}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:] or ["all"])
