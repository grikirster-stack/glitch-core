"""Съёмка серии 2 «Стража рассвета» — «Огненное озеро» (docs/video_dawn_guard_2.md).

Продолжение ролика «Страж рассвета»: Звёздочка показала котикам Адский край — «красный и
горячий, как солнце». Утром в Мурграде у лаборатории стоит котолёт. Страж просится с
собой — Тим забирает его голову (чип «Нейрон»), котики садятся в кабину, красная кнопка,
отсчёт, полёт по звёздной дороге — посадка в Адском краю (настоящий перелёт игры по сети:
хост — Тим, клиент — Кир). У лагеря — огненное озеро. Голос Стража из рюкзака: в лаве
живёт Огненный червь, он идёт на шум и боится света. Котики собирают Стражу новое тело на
берегу:
  глаза — датчик (Кир переключает «ДЕНЬ» → «НОЧЬ» → «ВРАГ») с огоньком,
  антенна — рычаг «охрана» с огоньком, голова — нейрон (враг +1, охрана +1, порог 2),
  голос — два мяу-пианино, «кран» — заслонка «ДА» (тонкий луч нейрона в бок),
  прожектор — две горелки (уголь — красный, медь — зелёный) → смеситель → жёлтый маяк.
Ночью Кир бегает по берегу (шумит), червь плывёт на шум; датчик видит его — нейрон —
мяу — заслонка открывается — жёлтый маяк заливает берег светом — червь пятится. Кир
затихает, червь ныряет в глубину, прожектор гаснет сам. Рассвет: «Угроза ушла. Доброе
утро, Тим».

Всё — обычным вводом через харнесс (tools/llm_play.gd): ставят блоки ПКМ, E по датчику,
заслонке и рычагу, окно нейрона, кабина котолёта. За кадром: лаборатория и Страж первой
серии (как в dawn_director), котолёт с грузом и полным баком, площадка у озера, уголь в
огоньках, время суток и таймлапс, червь в озере и его нырок.

    python tools/video/dawn2_director.py --tts                     # голоса (MiniMax)
    python tools/video/dawn2_director.py --mode fast --quick       # проверка действий
    python tools/video/dawn2_director.py --mode movie --take e1    # videos/dawn-guard-2/raw/e1.avi
    python tools/video/dawn2_motion.py …                           # монтаж
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coop_director as CD  # noqa: E402
import dawn_director as DD  # noqa: E402
import neuron_director as ND  # noqa: E402
import resort_director as RD  # noqa: E402

ROOT = RD.ROOT
BASE = ROOT / ".work" / "dawn2"
VID = ROOT / "videos" / "dawn-guard-2"
RAW = VID / "raw"
SHOTS = BASE / "shots"
I = RD.I
T = RD.T
TIM, KIR = ND.TIM, ND.KIR
HOME_SEED = 31337          # Мурград первой серии; мир Адского края — Biomes.world_seed(31337, "hell")

# ------------------------------------------------------------------ МУРГРАД (лаборатория первой серии)
LAB_G = DD.FLOOR - 1       # ряд, где стоят в лаборатории
ROCKET_NEAR = (330, 44)    # котолёт — на площадке у лагеря, слева от лаборатории
GUARD_LAB = "@at:353.5,37.8"

# ------------------------------------------------------------------ АДСКИЙ КРАЙ (у огненного озера)
# Площадка на восточном берегу: земля ряда 51 от 279 до 288, стоят на 50. Озеро — x 221–277.
PAD = (279, 288)
PAD_G = 51
G = PAD_G - 1
# Голова, глаза и выключатель — на высоте лапы: E достаёт постройку не дальше 2,5 клетки.
PHAROS = (280, 50)         # жёлтый маяк — прожектор
SHUTTER = (281, 50)        # заслонка «ДА»: луч нейрона в бок открывает толстый луч
MIXER = (282, 50)          # красный + зелёный = жёлтый
BURN_R = (283, 50)         # горелка на угле ← красный
BURN_G = (282, 49)         # горелка на меди ↓ зелёный
PIANOS = [((281, 49), 4)]  # голос: мяу-пианино (соль) между головой и заслонкой
NEURON = (281, 48)         # голова: выход вниз
SENSOR = (280, 48)         # глаза: «ВРАГ» (вход слева)
E_EYE = (279, 48)          # огонёк → глаза
LEVER = (282, 48)          # выключатель охраны (вход справа)
E_ANT = (283, 48)          # огонёк ← выключатель
GUARD_LAKE = "@at:281.5,46.4"
WORM_AT = (267, 55)        # червь в озере: Кира слышно (копка), до берега — 10 клеток
ROCK = (288, 50)           # камень на берегу: Кир стучит по нему (копка шумит, камень цел)

C_TAG = "#FFE6A8"
TAGS = [
    {"at": [281.5, 44.8], "text": "голова: нейрон", "color": "#FF9A7A"},
    {"at": [277.6, 46.0], "text": "глаза: датчик «ВРАГ»", "color": C_TAG},
    {"at": [285.4, 46.0], "text": "выключатель охраны", "color": C_TAG},
    {"at": [277.2, 49.4], "text": "голос: мяу-пианино", "color": C_TAG},
    {"at": [277.8, 52.5], "text": "прожектор", "color": "#FFE27A"},
    {"at": [284.6, 52.5], "text": "заслонка · смеситель · горелки", "color": C_TAG},
]

TIM_GIVE = [[I["PIANO"], 1], [I["SHUTTER"], 1], [I["MIXER"], 1], [I["BURNER"], 2], [I["PHAROS"], 1],
            [I["COAL"], 10], [I["COPPER_ORE"], 10]]
KIR_GIVE = [[I["EMBER"], 2], [I["SENSOR"], 1], [I["LEVER"], 1]]

# ------------------------------------------------------------------ РЕПЛИКИ
LINES = {
    "n01": "Мурград, утро. Котолёт собран, бак полон. Сегодня Тим и Кир летят туда, куда показала "
           "Звёздочка, — в Адский край.",
    "k01": "Тим, а Стража возьмём? Без него ты там всё проспишь!",
    "g01": "Путь открыт. Возьмите меня с собой.",
    "t01": "Возьмём! Беру его голову — чип «Нейрон». А тело соберём на месте.",
    "k02": "Все на борт! Тим, жми красную кнопку!",
    "t02": "Курс — Адский край. Поехали!",
    "n02": "Котолёт летит по звёздной дороге — прямо к красному солнцу.",
    "k03": "Ух, жарко! Тим, у нас огненные шлемы и респираторы!",
    "t03": "Это от жара и дыма. Смотри — целое озеро лавы!",
    "g02": "Внимание. В лаве живёт Огненный червь. Он идёт на шум. И боится света.",
    "k04": "Ой! Твой рюкзак разговаривает!",
    "t04": "Это Страж. Он всё знает. Соберём ему новое тело — прямо у озера!",
    "n03": "Новое тело Стража. Глаза — датчик. Рядом — выключатель охраны. Голова — нейрон. "
           "Голос — мяу-пианино. А внизу — прожектор.",
    "k05": "Глаза переключаю: день… ночь… враг!",
    "t05": "Нейрон слушает два входа: врага и охрану. Вес у каждого — один, а порог — два.",
    "k06": "А чем он прогонит червя?",
    "t06": "Светом! Красная горелка и зелёная вместе дают жёлтый. Жёлтый маяк — это прожектор!",
    "n04": "А заслонка — как кран: тонкий луч нейрона открывает толстый луч прожектора.",
    "n05": "Ночь в Адском краю. Лава светится, а Страж ждёт.",
    "t07": "Охрана — включаю!",
    "k07": "А я пошумлю. Пусть приплывёт — проверим Стража!",
    "k08": "Вон он! Плывёт прямо к нам!",
    "g03": "Враг. Свет!",
    "k09": "Ага! Испугался света!",
    "t08": "Тише, Кир, не шуми. Пусть уплывает.",
    "k10": "Нырнул! А прожектор сам погас!",
    "t09": "Конечно. Врага нет — и уголь бережём.",
    "g04": "Рассвет. Угроза ушла. Доброе утро, Тим.",
    "k11": "Тим, мы прошли всю звёздную дорогу! Адский край — самый последний мир.",
    "t10": "Значит, дальше — только звёзды. Страж, полетишь с нами?",
    "g05": "Куда угодно. Только не забудьте уголь.",
}
VOICES = {
    "t": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
    "k": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0},    # Кир — мальчик
    "n": {"voice_id": "Russian_BrightHeroine", "speed": 1.0, "pitch": 0},
    "g": {"voice_id": "Russian_AmbitiousWoman", "speed": 0.9, "pitch": -2},
}
# Крючок и концовка ролика (кладёт монтаж).
EXTRA = {
    "yt_hook": ("k", "Вон он! Плывёт прямо к нам!"),
    "yt_outro": ("n", "Понравился Страж? Ставь лайк и подписывайся на канал KirBorgG — котики ещё полетят к звёздам!"),
    "r01": ("n", "В прошлой серии Тим и Кир построили Стража рассвета. А Звёздочка показала им Адский край — "
                 "красный и горячий, как солнце."),
}
COLORS = {TIM: "#9070C0", KIR: "#F2D24A"}
C_GUARD = "#E8483A"
VO = []
DUR = {}
LOG = []
MARKS = RD.MARKS
_guard_at = {"who": GUARD_LAB}


def who(key):
    return {"t": TIM, "k": KIR, "n": None, "g": _guard_at["who"]}[key[0]]


def voice_path(key):
    return VID / "voice" / f"{key}.mp3"


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(voice_path(key))], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def tts():
    """Голоса (MiniMax, MINIMAX_API_KEY): реплики, крючок, концовка, «в прошлой серии»; голос
    Стража — ещё и с эхом (_echo.mp3, ниже и гулко, как в первой серии)."""
    import physics_tts as PT
    (VID / "voice").mkdir(parents=True, exist_ok=True)
    done_file = VID / "voice" / "_done.json"
    done = json.loads(done_file.read_text(encoding="utf-8")) if done_file.exists() else {}
    key = None
    todo = {k: (k[0], v) for k, v in LINES.items()}
    todo.update(EXTRA)
    for name, (who_, text) in todo.items():
        out = voice_path(name)
        stamp = f"{VOICES[who_]['voice_id']}|{text}"
        if not (out.exists() and done.get(name) == stamp):
            key = key or PT.api_key()
            out.write_bytes(PT.synth(text, VOICES[who_], key))
            done[name] = stamp
            done_file.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
            print("[tts]", name, out.stat().st_size, flush=True)
        if who_ == "g":
            echo = VID / "voice" / f"{name}_echo.mp3"
            if not echo.exists() or echo.stat().st_mtime < out.stat().st_mtime:
                subprocess.run([str(ROOT / ".tools" / "ffmpeg" / "ffmpeg.exe"), "-v", "error", "-y", "-i", str(out),
                                "-af", "aresample=48000,asetrate=48000*0.92,aresample=48000,atempo=1.04,"
                                       "aecho=0.8:0.7:60|130:0.32|0.18,volume=1.15", "-b:a", "160k", str(echo)],
                               check=True)


# ------------------------------------------------------------------ ПОМОЩНИКИ
def shot(tim, label):
    src = tim.io / "shot.png"
    if src.exists():
        SHOTS.mkdir(parents=True, exist_ok=True)
        try:
            shutil.copyfile(src, SHOTS / f"{len(MARKS):02d}_{label}.png")
        except OSError:
            pass


def mark(tim, label, ack=None):
    fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
    MARKS.append([label, fr, time.time()])
    print(f"[mark] {label} frame={fr}", flush=True)
    shot(tim, label)


def say(tim, key, pause=0.5, block=True):
    """Реплика: облачко над говорящим (у рассказчицы — без облачка), пауза на длину голоса."""
    d = DUR[key]
    acts = []
    w = who(key)
    if w:
        if key[0] == "g":
            acts.append({"setup": {"say_colors": {w: C_GUARD}}})
        acts.append({"setup": {"say": {"who": w, "text": LINES[key], "t": d + 1.0}}})
    acts.append({"wait": max(0.05, d + pause) if block else 0.05})
    ack = tim.act(acts)
    VO.append([key, ack["start_frame"]])
    print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с{'' if block else ' (в фоне)'}", flush=True)
    return ack


def cam(tim, at=None, zoom=None, follow=None, smooth=4):
    DD.cam(tim, at=at, zoom=zoom, follow=follow, smooth=smooth)


def stand(x, ground):
    return [x * 16 + 8, ground * 16 - 11.5]


def check(ack, what):
    return DD.check(ack, what)


def place(cat, cell, item, turns=0):
    acts = [{"place": [list(cell)], "item": item}]
    if turns:
        acts.append({"turn": list(cell), "n": turns})
    ack = cat.act(acts + [{"wait": 0.15}])
    fails = [f for m in ack.get("macro", []) for f in m.get("fail", [])]
    if fails:
        LOG.append(["place", cat.nick, list(cell), fails])
        print(f"[!] {cat.nick} {cell}: {fails}", flush=True)
    return ack


def probe(tim, rect):
    ack = tim.act([{"setup": {"mprobe": list(rect)}}])
    return {tuple(m["cell"]): m for m in (ack.get("mprobe") or [])}


def player(cat):
    return cat.status().get("player", {})


def voyage(cat):
    return cat.status().get("voyage") or {}


def inv_count(cat, item):
    return sum(s.get("n", 0) for s in (cat.status().get("inv") or {}).get("slots", []) if s.get("item") == item)


def para(*fns):
    return ND.para(*fns)


def film_setup(tim):
    """После перелёта узел съёмки (облачка) и «тишина» — заново: мир построен с нуля."""
    tim.act([{"setup": {"peace": True, "rested": True, "fog": False, "say_colors": COLORS, "quiet_card": True}},
             {"hud": False}])


# ------------------------------------------------------------------ ПОДГОТОВКА МУРГРАДА (за кадром)
def prepare_home(tim, kir):
    tim.act([{"setup": {"time": 0.30, "freeze": True, "rested": True, "say_colors": COLORS, "fog": False,
                        "peace": True, "clear_inv": True, "quiet_card": True, "decor": False,
                        "visited": ["snow", "mushroom", "city", "mountains", "hell"]}}, {"hud": False}])
    # Яблоня на месте лаборатории — срубить (как в первой серии).
    tim.act([{"setup": {"teleport": [[TIM, *stand(359, DD.FLOOR)], [KIR, *stand(352, DD.FLOOR)]]}}, {"wait": 1.0}])
    LOG.append(["яблоня", CD.chop(tim, DD.APPLE, side=1)])
    # Лаборатория первой серии: стены, крыша, пол, окно, обшивка, лежанка; Страж целиком.
    x0, x1 = DD.LAB_X
    tim.act([{"setup": {"fill": [x0, DD.ROOF, x1, DD.ROOF, T["ROOM_PANEL"]]}},
             {"setup": {"fill": [x0, DD.ROOF + 1, x0, DD.DOOR[1][1] - 1, T["ROOM_PANEL"]]}},
             {"setup": {"fill": [x1, DD.ROOF + 1, x1, DD.FLOOR - 1, T["ROOM_PANEL"]]}},
             {"setup": {"fill": [x0, DD.FLOOR, x1, DD.FLOOR, T["ROOM_PANEL"]]}},
             {"setup": {"set": [[c[0], c[1], T["GLASS"]] for c in DD.WINDOW]}},
             {"setup": {"sheath": [x0 + 1, DD.ROOF + 1, x1 - 1, DD.FLOOR - 1, 1]}},
             {"setup": {"build": [[DD.BED[0], DD.BED[1], "CatBed"]]}}, {"wait": 0.3}])
    build = [[*DD.NEURON, "Neuron", 2], [*DD.SENSOR, "Sensor", 0], [*DD.E_DAY, "Ember", 2], [*DD.LEVER, "Lever"],
             [*DD.E_ALARM, "Ember", 1]]
    for cell, kind, turns in DD.VOICE:
        build.append([*cell, "Piano" if kind == "PIANO" else "Delay", turns])
    tim.act([{"setup": {"build": build}}, {"wait": 0.3}])
    tim.act([{"setup": {"machine_set": [[*DD.E_DAY, {"coal": 8}], [*DD.E_ALARM, {"coal": 8}], [*DD.LEVER, {"on": True}]],
                        "neuron": [{"at": list(DD.NEURON), "w": {"0": 1, "3": 1}, "t": 2}],
                        "halo": {"at": list(DD.NEURON), "src": list(DD.NEURON), "n": 12, "r": 13.0}}},
             {"wait": 0.5}])
    # Котолёт: собран у лагеря, в трюме груз для Адского края, бак полон.
    tim.act([{"setup": {"rocket": {"near": list(ROCKET_NEAR), "to": "hell", "fuel": 1.0}}}, {"wait": 1.0}])
    v = voyage(tim)
    LOG.append(["котолёт", {"rocket": v.get("rocket"), "target": v.get("target"), "fuel": v.get("fuel")}])
    print("[котолёт]", v.get("rocket"), v.get("target"), flush=True)
    tim.act([{"setup": {"give": [[TIM, i, n] for i, n in TIM_GIVE] + [[KIR, i, n] for i, n in KIR_GIVE]}},
             {"setup": {"teleport": [[TIM, *stand(350, DD.FLOOR)], [KIR, *stand(348, DD.FLOOR)]]}}, {"wait": 1.0}])
    st = ND.neuron_state(tim, DD.NEURON)
    LOG.append(["страж-1", {"firing": st.get("firing"), "lit": st.get("lit")}])
    return v.get("rocket") or [ROCKET_NEAR[0], ROCKET_NEAR[1]]


# ------------------------------------------------------------------ ПОДГОТОВКА БЕРЕГА (за кадром)
def prepare_shore(tim):
    x0, x1 = PAD
    tim.act([{"setup": {"fill": [x0, PAD_G, x1, PAD_G, T["GRASS"]]}},
             {"setup": {"fill": [x0, PAD_G - 7, x1, PAD_G - 1, 0]}},
             {"setup": {"set": [[ROCK[0], ROCK[1], T["STONE"]]]}}, {"wait": 0.2}])
    probe_ = tim.act([{"setup": {"probe": [x0 - 8, PAD_G - 8, x1 + 4, PAD_G + 3]}}]).get("probe") or {}
    LOG.append(["берег", probe_])


# ------------------------------------------------------------------ РОЛИК
def episode(tim, kir):
    rc = prepare_home(tim, kir)
    # 1. Мурград. Котолёт у лаборатории.
    cam(tim, at=(341.0, 37.5), zoom=2.0, smooth=0)
    tim.act([{"wait": 1.2}])
    ack = tim.act([{"wait": 0.1}])
    mark(tim, "старт", ack)
    say(tim, "n01", pause=0.3)
    cam(tim, at=(351.0, 39.2), zoom=3.3, smooth=2.5)
    para(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
    say(tim, "k01", pause=0.2)
    _guard_at["who"] = GUARD_LAB
    cam(tim, at=(352.5, 38.8), zoom=3.8, smooth=2.5)
    say(tim, "g01", pause=0.3)
    # Тим забирает голову Стража: нейрон — в рюкзак, ореол гаснет.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "голова", ack)
    say(tim, "t01", pause=0.0, block=False)
    tim.act([{"goto": [DD.NEURON[0], LAB_G], "max": 8, "sprint": False}, {"face": 1}])
    ack = tim.act([{"use": list(DD.NEURON), "key": 88}, {"wait": 0.4}])   # X — забрать постройку
    tim.act([{"setup": {"halo": False}}])
    got = inv_count(tim, I["NEURON"])
    LOG.append(["нейрон в рюкзаке", got])
    print(f"[голова] нейронов у Тима: {got}", flush=True)
    if got < 1:
        tim.act([{"setup": {"give": [[TIM, I["NEURON"], 1]]}}])
    tim.act([{"wait": max(0.3, DUR["t01"] - 3.0)}])
    # 2. К котолёту, все на борт.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "к-котолёту", ack)
    cam(tim, at=(rc[0] + 6.0, rc[1] - 3.0), zoom=2.6, smooth=3)
    door_x = rc[0]
    para(lambda: tim.act([{"goto": [door_x + 1, rc[1]], "max": 14}, {"face": -1}]),
         lambda: kir.act([{"goto": [door_x - 1, rc[1]], "max": 14}, {"face": 1}]))
    tim.act([{"wait": 0.3}])
    kir.act([{"setup": {"aboard": True}}, {"wait": 0.6}])
    tim.act([{"setup": {"aboard": True}}, {"wait": 0.4}])
    cam(tim, follow=TIM, zoom=3.6, smooth=0)
    ack = tim.act([{"wait": 0.6}])
    mark(tim, "кабина", ack)
    say(tim, "k02", pause=0.2)
    say(tim, "t02", pause=0.1)
    ack = tim.act([{"setup": {"launch": True}}, {"wait": 0.1}])
    LOG.append(["кнопка", ack.get("launch")])
    print("[кнопка]", repr(ack.get("launch")), flush=True)
    mark(tim, "отсчёт", ack)
    # Отсчёт 10 с, полёт 6 с (на третьей секунде — новый мир).
    t0 = time.time()
    flew = False
    while time.time() - t0 < 90:
        v = voyage(tim)
        if v.get("countdown", 0) < 0 and not flew:
            flew = True
            ack = tim.act([{"wait": 0.05}])
            mark(tim, "полёт", ack)
            say(tim, "n02", pause=0.0, block=False)
        if flew and v.get("biome") == "hell" and voyage(kir).get("biome") == "hell":
            break
        tim.act([{"wait": 0.25}])
    tim.act([{"wait": 3.6}])
    # 3. Адский край.
    film_setup(tim)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "посадка", ack)
    v = voyage(tim)
    rc2 = v.get("rocket") or [320, 46]
    LOG.append(["посадка", {"rocket": rc2, "tim": player(tim).get("cell"), "kir": player(kir).get("cell"),
                            "biome": [v.get("biome"), voyage(kir).get("biome")]}])
    print("[посадка]", LOG[-1], flush=True)
    prepare_shore(tim)
    cam(tim, at=(rc2[0] - 1.0, rc2[1] - 3.0), zoom=3.0, smooth=0)
    tim.act([{"wait": 1.0}])
    para(lambda: tim.act([{"goto": [rc2[0] - 2, rc2[1]], "max": 6}, {"face": -1}]),
         lambda: kir.act([{"goto": [rc2[0] - 4, rc2[1]], "max": 6}, {"face": 1}]))
    say(tim, "k03", pause=0.2)
    say(tim, "t03", pause=0.0, block=False)
    cam(tim, at=(268.0, 50.0), zoom=1.6, smooth=1.6)
    tim.act([{"wait": max(0.5, DUR["t03"] + 1.2)}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "озеро", ack)
    cam(tim, at=(rc2[0] - 3.0, rc2[1] - 2.0), zoom=3.2, smooth=2.0)
    tim.act([{"wait": 1.2}])
    tc = player(tim).get("cell") or [rc2[0] - 2, rc2[1]]
    _guard_at["who"] = f"@at:{tc[0] + 0.5},{tc[1] - 1.6}"
    say(tim, "g02", pause=0.3)
    say(tim, "k04", pause=0.2)
    say(tim, "t04", pause=0.2)
    # 4. Новое тело Стража у озера (монтаж ускорит).
    cam(tim, at=(283.0, 47.0), zoom=2.6, smooth=2.0)
    para(lambda: tim.act([{"goto": [285, G], "max": 16}, {"face": -1}]),
         lambda: kir.act([{"goto": [283, G], "max": 16}, {"face": -1}]))
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "стройка", ack)
    cam(tim, at=(282.0, 47.5), zoom=3.4, smooth=2.0)

    def tim_build():
        place(tim, NEURON, I["NEURON"], turns=1)
        for cell, note in PIANOS:
            place(tim, cell, I["PIANO"], turns=note)
        place(tim, SHUTTER, I["SHUTTER"])
        place(tim, MIXER, I["MIXER"], turns=2)
        place(tim, BURN_R, I["BURNER"], turns=2)
        place(tim, BURN_G, I["BURNER"], turns=1)
        place(tim, PHAROS, I["PHAROS"])

    def kir_build():
        place(kir, E_EYE, I["EMBER"])
        place(kir, SENSOR, I["SENSOR"])
        place(kir, E_ANT, I["EMBER"], turns=2)
        place(kir, LEVER, I["LEVER"])

    para(tim_build, kir_build)
    # Топливо горелкам (уголь — красный, медь — зелёный) и уголь огонькам — за кадром.
    tim.act([{"setup": {"machine_set": [[*E_EYE, {"coal": 8}], [*E_ANT, {"coal": 8}],
                                        [*BURN_R, {"fuel": [[I["COAL"], 12]]}],
                                        [*BURN_G, {"fuel": [[I["COPPER_ORE"], 12]]}]]}}])
    para(lambda: tim.act([{"goto": [285, G], "max": 8}, {"face": -1}]),
         lambda: kir.act([{"goto": [280, G], "max": 8}, {"face": 1}]))
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "построили", ack)
    LOG.append(["страж-2", list(probe(tim, (278, 44, 284, 50)).values())])
    # 5. Из чего новый Страж.
    tim.act([{"setup": {"halo": {"at": list(NEURON), "src": list(NEURON), "n": 12, "r": 13.0}}}])
    cam(tim, at=(281.5, 48.4), zoom=3.8)
    tim.act([{"setup": {"tags": TAGS}}])
    say(tim, "n03", pause=0.4)
    tim.act([{"setup": {"tags": []}}])
    # Глаза: Кир щёлкает E вплотную — ДЕНЬ → НОЧЬ → ВРАГ.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "глаза", ack)
    say(tim, "k05", pause=0.0, block=False)
    for k in range(2):
        kir.act([{"wait": 0.9}, {"use": list(SENSOR), "key": 69}, {"wait": 0.2}])
    tim.act([{"wait": max(0.3, DUR["k05"] - 2.4)}])
    sen = (probe(tim, (SENSOR[0], SENSOR[1], SENSOR[0], SENSOR[1])).get(SENSOR) or {}).get("dir")
    if sen != 2:
        print(f"[!] глаза в режиме {sen} — ставим «ВРАГ» за кадром", flush=True)
        tim.act([{"setup": {"machine_set": [[*SENSOR, {"dir": 2}]]}}])
    LOG.append(["глаза", sen])
    # Голова: веса и порог в окне нейрона (сначала порог, потом веса).
    cam(tim, at=(286.0, 48.4), zoom=3.4)
    ND.panel(tim, NEURON, dock=1)
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "нейрон", ack)
    say(tim, "t05", pause=0.0, block=False)
    for btn in ["t+", "w+:2", "w+:0"]:
        tim.act([{"wait": 1.0}, {"setup": {"neuron_press": btn}}])
    tim.act([{"wait": max(0.3, DUR["t05"] - 3.0)}])
    st = ND.neuron_state(tim, NEURON)
    LOG.append(["нейрон", {"w": st.get("weights"), "t": st.get("threshold")}])
    print(f"[нейрон] веса {st.get('weights')} порог {st.get('threshold')}", flush=True)
    if st.get("threshold") != 2 or (st.get("weights") or [0] * 4) != [1, 0, 1, 0]:
        tim.act([{"setup": {"neuron": [{"at": list(NEURON), "w": {"0": 1, "1": 0, "2": 1, "3": 0}, "t": 2}]}}])
    ND.panel(tim, None)
    cam(tim, at=(282.0, 48.4), zoom=3.4)
    say(tim, "k06", pause=0.2)
    # Прожектор горит (заслонка пока пропускает); на «как кран» Тим ставит её в «ДА» —
    # теперь толстый луч откроет только нейрон, и прожектор гаснет.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "прожектор", ack)
    cam(tim, at=(281.5, 48.8), zoom=3.4)
    say(tim, "t06", pause=0.2)
    tim.act([{"goto": [283, G], "max": 6}, {"face": -1}])
    cam(tim, at=(281.0, 49.4), zoom=4.0)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "кран", ack)
    say(tim, "n04", pause=0.0, block=False)
    tim.act([{"wait": 1.6}, {"use": list(SHUTTER), "key": 69}, {"wait": 0.3}])
    sh = (probe(tim, (SHUTTER[0], SHUTTER[1], SHUTTER[0], SHUTTER[1])).get(SHUTTER) or {}).get("mode")
    if sh != 1:
        print(f"[!] заслонка в режиме {sh} — «ДА» за кадром", flush=True)
        tim.act([{"setup": {"machine_set": [[*SHUTTER, {"mode": 1}]]}}])
    LOG.append(["заслонка", sh])
    tim.act([{"wait": max(0.4, DUR["n04"] - 1.9)}])
    # 6. Ночь.
    cam(tim, at=(272.0, 46.0), zoom=1.7, smooth=1.2)
    tim.act([{"setup": {"time_lapse": {"to": 0.80, "sec": 10.0}}}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "ночь", ack)
    say(tim, "n05", pause=0.0, block=False)
    tim.act([{"wait": 10.5}])
    tim.act([{"setup": {"time": 0.80, "freeze": True}}])
    cam(tim, at=(283.5, 47.6), zoom=3.2, smooth=2.0)
    para(lambda: tim.act([{"goto": [283, G], "max": 6}, {"face": -1}]),
         lambda: kir.act([{"goto": [286, G], "max": 6}, {"face": -1}]))
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "охрана", ack)
    say(tim, "t07", pause=0.0, block=False)
    # Горелки дозаправлены за кадром: медь горит 15 с, уголь 22 с — к ночи топка пустела.
    tim.act([{"setup": {"machine_set": [[*BURN_R, {"fuel": [[I["COAL"], 12]]}],
                                        [*BURN_G, {"fuel": [[I["COPPER_ORE"], 12]]}]]}}])
    ND.weight(tim, LEVER, True)
    tim.act([{"wait": max(0.2, DUR["t07"] - 1.0)}])
    say(tim, "k07", pause=0.2)
    # Червь в озере; Кир стучит по камню — шумит (копка слышна дальше шагов).
    tim.act([{"setup": {"worm": [{"at": list(WORM_AT), "hp": 900, "seed": 11}]}}])
    cam(tim, at=(276.0, 49.0), zoom=2.3, smooth=2.0)
    kir.act([{"goto": [ROCK[0] - 1, G], "max": 5}, {"face": 1}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "червь", ack)
    seen = {}
    track = []
    t0 = time.time()
    while time.time() - t0 < 120:
        ack = kir.act([{"dig": [list(ROCK)], "per": 0.35}, {"wait": 0.05}])
        if (ack.get("dig") or {}).get("broken"):
            tim.act([{"setup": {"set": [[ROCK[0], ROCK[1], T["STONE"]]]}}])
        ks = kir.status()
        w = [t for t in ks.get("nearby_threats", []) if t.get("kind") == "worm"]
        sen_on = bool((probe(tim, (SENSOR[0], SENSOR[1], SENSOR[0], SENSOR[1])).get(SENSOR) or {}).get("on"))
        track.append([round(time.time() - t0, 1), w[0]["cell"] if w else None, sen_on])
        print("[червь]", track[-1], flush=True)
        if w and w[0]["cell"][0] >= WORM_AT[0] + 4 and "видно" not in seen:
            seen["видно"] = True
            ack = tim.act([{"wait": 0.05}])
            mark(tim, "плывёт", ack)
            say(tim, "k08", pause=0.0, block=False)
        if sen_on:
            ack = tim.act([{"wait": 0.05}])
            mark(tim, "тревога", ack)
            break
    LOG.append(["тревога", round(time.time() - t0, 1), track])
    kir.act([{"goto": [286, G], "max": 4, "sprint": False}, {"face": -1}])
    _guard_at["who"] = GUARD_LAKE
    tim.act([{"wait": 0.6}])
    ph = probe(tim, (PHAROS[0], PHAROS[1], PHAROS[0], PHAROS[1])).get(PHAROS) or {}
    LOG.append(["прожектор", {"active": ph.get("active"), "color": ph.get("color")}])
    print(f"[тревога] прожектор {ph.get('active')} цвет {ph.get('color')}", flush=True)
    cam(tim, at=(277.5, 49.5), zoom=2.8, smooth=2.0)
    say(tim, "g03", pause=0.3)
    say(tim, "k09", pause=0.2)
    say(tim, "t08", pause=0.3)
    tim.act([{"wait": 1.5}])
    tim.act([{"setup": {"worm_sink": True}}, {"wait": 0.2}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "нырнул", ack)
    t0 = time.time()
    while time.time() - t0 < 10:
        ph = probe(tim, (PHAROS[0], PHAROS[1], PHAROS[0], PHAROS[1])).get(PHAROS) or {}
        if not ph.get("active"):
            break
        tim.act([{"wait": 0.25}])
    ack = tim.act([{"wait": 0.4}])
    mark(tim, "погас", ack)
    LOG.append(["погас", not ph.get("active"), round(time.time() - t0, 1)])
    cam(tim, at=(282.5, 47.8), zoom=3.2, smooth=2.0)
    say(tim, "k10", pause=0.2)
    say(tim, "t09", pause=0.4)
    # 7. Рассвет.
    cam(tim, at=(276.0, 42.0), zoom=1.5, smooth=1.2)
    tim.act([{"setup": {"time_lapse": {"to": 0.06, "sec": 9.0}}}])
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "рассвет", ack)
    tim.act([{"wait": 9.5}])
    tim.act([{"setup": {"time": 0.06, "freeze": True}}])
    cam(tim, at=(282.0, 46.8), zoom=3.4, smooth=2.0)
    para(lambda: tim.act([{"goto": [284, G], "max": 6}, {"face": -1}]),
         lambda: kir.act([{"goto": [286, G], "max": 6}, {"face": -1}]))
    say(tim, "g04", pause=0.4)
    say(tim, "k11", pause=0.2)
    say(tim, "t10", pause=0.3)
    say(tim, "g05", pause=1.5)
    mark(tim, "конец")


# ------------------------------------------------------------------ ЗАПУСК
def launch(movie=None, fps=30, port=24950):
    tim = CD.Cat("tim", TIM, BASE / "tim", "host")
    kir = CD.Cat("kira", KIR, BASE / "kira", "client")
    clock = BASE / "clock.txt"
    BASE.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    tim.start([f"--port={port}", "--look=73", f"--seed={HOME_SEED}", "--biome=meadow", "--real-files"],
              {"APPDATA": str(BASE / "app_tim")}, movie=movie, fps=fps, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 120 and not (tim.io / "lobby.json").exists():
        time.sleep(0.5)
    for attempt in range(5):
        if kir.proc is not None and kir.proc.poll() is None:
            kir.proc.kill()
            time.sleep(1.0)
        kir.start([f"--port={port}", "--look=67", "--real-files"], {"APPDATA": str(BASE / "app_kira")},
                  fps=fps, clock_in=clock if movie else None)
        try:
            kir.wait_ready(300)
            tim.wait_ready(300)
            for _ in range(60):
                time.sleep(0.5)
                if len((tim.status().get("diag") or {}).get("players", [])) >= 2:
                    return tim, kir
            raise RuntimeError("Кир не в мире")
        except RuntimeError as e:
            print("[повтор]", e, flush=True)
            if attempt == 4:
                raise
            time.sleep(2.0)
    return tim, kir


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="e1")
    ap.add_argument("--quick", action="store_true", help="реплики по 0,3 с — проверить действия")
    ap.add_argument("--tts", action="store_true", help="только озвучка")
    a = ap.parse_args()
    if a.tts:
        tts()
        return
    for k in LINES:
        DUR[k] = 0.3 if a.quick else vdur(k)
    RAW.mkdir(parents=True, exist_ok=True)
    if SHOTS.exists():
        shutil.rmtree(SHOTS, ignore_errors=True)
    movie = RAW / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    MARKS.clear()
    VO.clear()
    ND.BASE = BASE
    tim, kir = launch(movie=movie)
    state = {"take": a.take}
    try:
        episode(tim, kir)
        state["ok"] = True
    finally:
        for c in (kir, tim):
            c.quit()
        state["marks"] = list(MARKS)
        state["vo"] = list(VO)
        state["dur"] = DUR
        state["log"] = LOG + ND.LOG
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1, default=str),
                                                  encoding="utf-8")


if __name__ == "__main__":
    main()
