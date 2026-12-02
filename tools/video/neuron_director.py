"""Съёмка научно-популярного ролика «Перцептрон Розенблатта» (docs/video_perceptron.md).

Тим (хост, пишет видео) и Кир (клиент) по сети собирают перцептрон ИЗ ОБЫЧНЫХ БЛОКОВ
логики на лучах (docs/logic.md) и учат его, как Mark I, — только «моторчики» здесь они сами:
  1. «Умная дверь» в лагерь. Входы — кнопка-звонок и датчик «ВРАГ». У каждого входа два
     рычага-веса: «за» — луч входа идёт в смеситель (голоса «за» складываются), «против» —
     луч бьёт в бок заслонки «НЕ» перед дверью и запирает её. Порог — один голос.
     Рычаг и кнопка пропускают луч и поперёк, и вдоль: один вход кормит обе ветки.
     Котики щёлкают рычаги-веса по правилу Розенблатта: три ошибки — и дверь пускает
     котика, но не фантома. Ночью — проверка.
  2. «Проходной выключатель» (исключающее ИЛИ): чип «Нейрон» — перцептрон в одной клетке —
     учится и не может (Минский и Пейперт, 1969). Второй слой из двух заслонок «НЕ» и лампы —
     и свет переключается любым рычагом.

Всё — обычным вводом через харнесс (tools/llm_play.gd): ставят блоки ПКМ, поворачивают,
E по рычагам и кнопке, окно нейрона. Подготовка, не видная зрителю: время дня, уголь в
огоньках, без усталости и случайных врагов, учебный фантом (harmless).

    python tools/video/neuron_director.py --mode fast --quick     # проверка действий
    python tools/video/neuron_director.py --mode movie --take n1  # videos/perceptron/raw/n1.avi
    python tools/video/neuron_edit.py n1                          # монтаж
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coop_director as CD  # noqa: E402
import resort_director as RD  # noqa: E402

ROOT = RD.ROOT
BASE = ROOT / ".work" / "perceptron"
VID = ROOT / "videos" / "perceptron"
RAW = VID / "raw"
I = RD.I
TIM, KIR = "Тим", "Кира"     # ник клиента — «Кира» (облик Кира), в репликах он Кир
SEED = 31337

# ------------------------------------------------------------------ ПЛОЩАДКА (сид 31337, луг)
# Лагерь ступеньками поднимается вправо: с x 345 ровная земля, пол — ряд 42, котики ходят
# по ряду 41 (до домиков Мурграда у x 375). Дверь — в первой клетке ровного, лагерь слева.
G = 41
# 1. Умная дверь — «пульт» над дорожкой. Главный луч: смеситель (голоса «за») → задержка
#    0,1 с (подзаряжает луч — смеситель укорачивает) → заслонка «НЕ» звонка → заслонка «НЕ»
#    врага → дверь (верхняя клетка, ряд 40).
TREE = (356, 42)           # яблоня на месте пульта — срубить
WALL = [(345, 39), (345, 38)]
DOOR = [(345, 41), (345, 40)]
MIXER = (353, 40)          # выход влево
REPEAT = (352, 40)         # задержка 0,1 с
NOT_BELL = (350, 40)       # заслонка «НЕ»: звонок «против» — сверху
NOT_FOE = (349, 40)        # заслонка «НЕ»: враг «против» — снизу
# Звонок: «за» — по ряду 39 вправо, через зеркало вниз в смеситель; «против» — вверх по
# столбцу 347, зеркалами вправо и вниз в бок заслонки звонка.
BELL = (347, 39)
E_BELL_PLUS = (346, 39)    # огонёк → вправо
W_BELL_PLUS = (348, 39)    # рычаг «звонок — за»
M_BELL_PLUS = (353, 39)    # «\»: вправо → вниз (в смеситель сверху)
E_BELL_MINUS = (347, 41)   # огонёк ↑ (в дорожке)
W_BELL_MINUS = (347, 38)   # рычаг «звонок — против»
M_BELL_M1 = (347, 37)      # «/»: вверх → вправо
M_BELL_M2 = (350, 37)      # «\»: вправо → вниз (в бок заслонки звонка)
# Датчик «ВРАГ»: «за» — по ряду 40 влево в смеситель; «против» — вниз по столбцу 355,
# зеркалами по дорожке влево и вверх в бок заслонки врага.
FOE = (355, 40)
E_FOE_PLUS = (357, 40)     # огонёк ←
W_FOE_PLUS = (356, 40)     # рычаг «враг — за»
E_FOE_MINUS = (355, 38)    # огонёк ↓
W_FOE_MINUS = (355, 39)    # рычаг «враг — против»
M_FOE_M1 = (355, 41)       # «/»: вниз → влево
M_FOE_M2 = (349, 41)       # «\»: влево → вверх (в бок заслонки врага)
# 2. Проходной выключатель. Рычаги A и B на высоте головы: по ряду 40 их лучи идут к
#    середине (сначала в чип «Нейрон», потом через заслонки в лампу), вверх — через
#    зеркала в бок «чужой» заслонки.
E_A = (358, 40)
LEVER_A = (359, 40)
E_A_UP = (359, 41)
CHIP = (362, 40)           # чип «Нейрон», выход вверх
CHIP_LAMP = (362, 39)
LEVER_B = (365, 40)
E_B = (366, 40)
E_B_UP = (365, 41)
NOT_A = (361, 40)          # «только A»: луч A, заслонка «НЕ» — сбоку B
NOT_B = (363, 40)          # «только B»
LAMP = (362, 40)           # «свет в коридоре»
M_A1 = (359, 38)           # «/»: вверх → вправо
M_A2 = (363, 38)           # «\»: вправо → вниз (в бок «только B»)
M_B1 = (365, 37)           # «\»: вверх → влево
M_B2 = (361, 37)           # «/»: влево → вниз (в бок «только A»)

# Подписи к блокам (film_fx): в воздухе у рычагов-весов и на земле под пультом.
C_PLUS, C_MINUS, C_NOTE = "#7CE38B", "#FF8A7A", "#FFE6A8"
TAGS_WEIGHTS = [
    {"at": [348.5, 38.75], "text": "за", "color": C_PLUS},
    {"at": [346.3, 37.75], "text": "против", "color": C_MINUS},
    {"at": [356.5, 39.75], "text": "за", "color": C_PLUS},
    {"at": [356.6, 38.75], "text": "против", "color": C_MINUS},
]
TAGS_PARTS = [
    {"at": [345.5, 42.75], "text": "дверь", "color": C_NOTE},
    {"at": [347.5, 43.6], "text": "звонок", "color": C_NOTE},
    {"at": [350.0, 42.75], "text": "заслонки «НЕ»", "color": C_MINUS},
    {"at": [353.5, 43.6], "text": "смеситель «ИЛИ»", "color": C_PLUS},
    {"at": [355.9, 42.75], "text": "датчик врага", "color": C_NOTE},
]
TAGS_XOR1 = [
    {"at": [359.5, 43.6], "text": "рычаг A", "color": C_NOTE},
    {"at": [365.5, 43.6], "text": "рычаг B", "color": C_NOTE},
    {"at": [362.5, 42.75], "text": "чип «Нейрон»", "color": C_PLUS},
    {"at": [362.5, 38.75], "text": "свет", "color": C_NOTE},
]
TAGS_XOR2 = [
    {"at": [359.5, 43.6], "text": "рычаг A", "color": C_NOTE},
    {"at": [365.5, 43.6], "text": "рычаг B", "color": C_NOTE},
    {"at": [361.1, 42.75], "text": "только A", "color": C_MINUS},
    {"at": [363.9, 42.75], "text": "только B", "color": C_MINUS},
    {"at": [362.5, 39.75], "text": "свет", "color": C_NOTE},
]

TIM_GIVE = [[I["STONE"], 2], [I["LIGHT_DOOR"], 2], [I["MIXER"], 1], [I["DELAY"], 1], [I["SHUTTER"], 4],
            [I["MIRROR"], 7], [I["NEURON"], 1], [I["SIGNAL_LAMP"], 2]]
KIR_GIVE = [[I["EMBER"], 8], [I["BUTTON"], 1], [I["LEVER"], 6], [I["SENSOR"], 1], [I["MIRROR"], 2]]


def stand(x, ground=G + 1):
    return [x * 16 + 8, ground * 16 - 11.5]


def px(c):
    return [c[0] * 16 + 8, c[1] * 16 + 8]


# ------------------------------------------------------------------ РЕПЛИКИ
LINES = {
    "n01": "1958 год. Американский учёный Фрэнк Розенблатт придумал перцептрон — машину, которая учится на своих ошибках.",
    "n02": "В его машине «Марк один» было четыреста фотоэлементов, а веса — ручки, которые крутили электромоторчики. "
           "Тим и Кир соберут перцептрон из обычных блоков, а моторчиками будут сами.",
    "t01": "Кир, строим умную дверь в лагерь: звонок и датчик врага решают, открыть или нет.",
    "k01": "А почему не просто дверь со звонком?",
    "t02": "Потому что правило дверь найдёт сама. Мы её научим на примерах.",
    "n03": "У каждого входа — два рычага-веса. «За»: луч входа идёт в смеситель, и дверь хочет открыться. "
           "«Против»: луч бьёт в бок заслонки «НЕ» и запирает дверь. Оба выключены — вход не слушаем.",
    "n04": "Это и есть перцептрон: голоса «за» складываются, а голос «против» перевешивает. Порог — один голос.",
    "t03": "Сейчас все рычаги-веса выключены. Дверь ещё ничего не знает.",
    "k02": "Звоню!",
    "t04": "Не открылась. А надо! Правило Розенблатта: не открыла, когда надо, — горящим входам вес вверх. "
           "Звонок горел — включаю ему «за».",
    "k03": "Звоню ещё… Открылась!",
    "n05": "Ошибка двигает веса только тех входов, что горели. Остальных правило не трогает.",
    "k04": "А теперь рядом фантом — учебный, он не кусается. Звоню!",
    "t05": "Открылась! А фантом проскочит следом. Ошибка: открыла зря — горящим входам вес вниз. "
           "У звонка «за» выключаю, у врага включаю «против».",
    "k05": "Фантом улетел. Звоню без него… Опять закрыто!",
    "t06": "Снова ошибка. Звонку — снова «за».",
    "k06": "Пускает! А с фантомом — звоню… Не пускает!",
    "n06": "Три ошибки — и правило найдено: звонок — «за», враг — «против». "
           "Никто не писал программу — веса нашлись из примеров.",
    "n07": "Ночь. Проверим умную дверь.",
    "k07": "Фантом прилетел — а дверь заперта, хоть звони!",
    "t07": "Работает! А как фантом улетит — заходи.",
    "k08": "Тим, а сделаем проходной выключатель? Как свет в коридоре: щёлкнул любой рычаг — свет переключился.",
    "t08": "У меня есть чип «Нейрон» от Звездочёта — это перцептрон в одной клетке, и учится он сам. Научим его!",
    "t09": "Один рычаг — свет должен гореть, оба — не гореть… Опять ошибка!",
    "k09": "Уже двадцать уроков, а он всё ошибается!",
    "n08": "В 1969 году Марвин Минский и Сеймур Пейперт доказали: один перцептрон такому не научится. "
           "Он проводит одну прямую черту между «да» и «нет», а здесь нужно две.",
    "n09": "Многие тогда решили, что нейросети — тупик, и на годы о них почти забыли.",
    "t10": "Значит, два слоя! Заслонка «НЕ» — это маленький перцептрон: «первый рычаг, но не второй».",
    "k10": "А вторая — «второй, но не первый». И обе светят в одну лампу!",
    "n10": "Это второй слой. Заслонки в середине — скрытые нейроны, а лампа складывает их голоса.",
    "k11": "Щёлкаю первый — свет! Второй — погас! Первый выключаю — снова горит!",
    "t11": "Работает! Настоящая маленькая нейросеть — из лучей!",
    "n11": "Как учить скрытые слои, учёные показали в 1986 году. Сегодня в нейросетях миллиарды весов и сотни слоёв — "
           "но каждый нейрон устроен почти как наш.",
    "k12": "Значит, мы построили прадедушку нейросетей!",
    "t12": "Подписывайтесь — в следующий раз соберём из лучей что-нибудь ещё умнее!",
}
## Голосу годы и числа — словами (в облачке и субтитрах — цифрами).
TTS_TEXT = {
    "n01": LINES["n01"].replace("1958 год", "Тысяча девятьсот пятьдесят восьмой год"),
    "n08": LINES["n08"].replace("В 1969 году", "В тысяча девятьсот шестьдесят девятом году"),
    "n11": LINES["n11"].replace("в 1986 году", "в тысяча девятьсот восемьдесят шестом году"),
}
SPEAKER = {k: ({"t": TIM, "k": KIR, "n": None}[k[0]]) for k in LINES}
CAST = {TIM: CD.CAST[CD.TIM], KIR: CD.CAST[CD.KIRA],
        None: {"voice": "Russian_BrightHeroine", "speed": 1.0, "pitch": 0}}
COLORS = {TIM: "#9070C0", KIR: "#F2D24A"}
VO = []
DUR = {}
LOG = []
MARKS = RD.MARKS


def vdur(key):
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(VID / "voice" / f"{key}.mp3")], capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def mark(tim, label, ack=None):
    fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
    MARKS.append([label, fr, time.time()])
    print(f"[mark] {label} frame={fr}", flush=True)


def say(tim, key, pause=0.5, block=True):
    """Реплика: облачко над говорящим (у рассказчицы — без облачка) и пауза на длину голоса.
    block=False — сцена идёт дальше, пока звучит голос."""
    d = DUR[key]
    acts = []
    if SPEAKER[key]:
        acts.append({"setup": {"say": {"who": SPEAKER[key], "text": LINES[key], "t": d + 1.0}}})
    acts.append({"wait": max(0.05, d + pause) if block else 0.05})
    ack = tim.act(acts)
    VO.append([key, ack["start_frame"]])
    print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с{'' if block else ' (в фоне)'}", flush=True)
    return ack


para = CD.para


# ------------------------------------------------------------------ ДЕЙСТВИЯ
def place(cat, cell, item, turns=0):
    """ПКМ: поставить блок и повернуть (ПКМ по нему: огонёк, нейрон, зеркало — куда светит;
    датчик — режим; задержка — сколько) — как игрок."""
    acts = [{"place": [list(cell)], "item": item}]
    if turns:
        acts.append({"turn": list(cell), "n": turns})
    ack = cat.act(acts + [{"wait": 0.2}])
    fails = [f for m in ack.get("macro", []) for f in m.get("fail", [])]
    if fails:
        LOG.append(["place", cat.nick, list(cell), fails])
        print(f"[!] {cat.nick} {cell}: {fails}", flush=True)
    return ack


def fuel(tim, cells):
    """Уголь в огоньки (подготовка за кадром): ночью и в полу солнца нет."""
    tim.act([{"setup": {"machine_set": [[c[0], c[1], {"coal": 6}] for c in cells]}}])


def neurons(cat):
    return {tuple(n["cell"]): n for n in cat.status().get("panel", {}).get("neurons", [])}


def neuron_state(cat, cell):
    return neurons(cat).get(tuple(cell), {})


def panel(tim, cell=None, dock=1):
    """Окно нейрона у Тима (у правого края кадра) или закрыть (cell=None)."""
    if cell is None:
        tim.act([{"setup": {"neuron_ui": False}}])
    else:
        tim.act([{"setup": {"neuron_ui": {"at": list(cell), "dock": dock}}}, {"wait": 0.4}])


def lesson(tim, cell, target, label):
    """Урок кнопкой окна: что было на входах, что ответил нейрон, что стало."""
    before = neuron_state(tim, cell)
    tim.act([{"setup": {"neuron_press": "yes" if target else "no"}}, {"wait": 0.5}])
    after = neuron_state(tim, cell)
    note = tim.status().get("panel", {}).get("neuron", {}).get("note", "")
    LOG.append(["урок", label, {"lit": before.get("lit"), "firing": before.get("firing"), "target": target,
                                "w": after.get("weights"), "t": after.get("threshold"),
                                "mistakes": after.get("mistakes"), "note": note}])
    print(f"[урок] {label}: входы {before.get('lit')} горел {before.get('firing')} → надо {target}; "
          f"веса {after.get('weights')} порог {after.get('threshold')} · {note}", flush=True)
    return after


def wait_input(tim, cell, side, lit, maxt=8.0):
    """Подождать, пока вход нейрона (грань) загорится или погаснет (плитка, датчик)."""
    t0 = time.time()
    while time.time() - t0 < maxt:
        st = neuron_state(tim, cell)
        if (side in (st.get("lit") or [])) == lit:
            return True
        tim.act([{"wait": 0.2}])
    LOG.append(["нет входа", list(cell), side, lit])
    return False


def cam(tim, at=None, zoom=None, follow=None, smooth=4):
    c = {"smooth": smooth}
    if at is not None:
        c["at"] = [at[0] * 16, at[1] * 16]
    if follow is not None:
        c["follow"] = follow
    if zoom is not None:
        c["zoom"] = zoom
    tim.act([{"setup": {"cam": c}}])


LEVERS = {}


def lever(kir, cell, on):
    """Кир щёлкает рычаг (E вплотную), только если он не в нужном положении."""
    if LEVERS.get(cell, False) == on:
        return
    kir.act([{"goto": [cell[0], G], "max": 8}, {"use": list(cell), "key": 69}, {"wait": 0.4}])
    LEVERS[cell] = on


# ------------------------------------------------------------------ РОЛИК
T_DOOR_OPEN = RD.T["LIGHT_DOOR_OPEN"]


def door_open(tim):
    ack = tim.act([{"setup": {"probe": [DOOR[0][0], DOOR[1][1], DOOR[0][0], DOOR[0][1]]}}])
    rows = (ack.get("probe") or {}).get("rows") or []
    return bool(rows) and all(int(r[0]) == T_DOOR_OPEN for r in rows)


def logic_on(cat, cell):
    return bool((cat.status().get("panel", {}).get("levers") or {}).get(f"{cell[0]},{cell[1]}"))


def weight(tim, cell, on):
    """Тим щёлкает рычаг-вес (E вплотную, снизу); не вышло — ещё раз (до трёх)."""
    for attempt in range(3):
        if logic_on(tim, cell) == on:
            return True
        tim.act([{"goto": [cell[0], G], "max": 10}, {"use": list(cell), "key": 69}, {"wait": 0.5}])
        if logic_on(tim, cell) != on:
            p = tim.status().get("player", {})
            print(f"[!] вес {cell}: не щёлкнул (попытка {attempt + 1}), Тим {p.get('cell')} {p.get('pos')}, "
                  f"цель {p.get('target')}", flush=True)
    LOG.append(["вес", list(cell), on, logic_on(tim, cell)])
    return logic_on(tim, cell) == on


def mprobe(tim, rect, label):
    ack = tim.act([{"setup": {"mprobe": list(rect)}}])
    LOG.append(["постройки", label, ack.get("mprobe")])
    return ack.get("mprobe")


def ring(kir, tim, label):
    """Кир жмёт звонок (кнопка горит 2 с) — открылась ли дверь."""
    kir.act([{"goto": [BELL[0], G], "max": 10}, {"face": -1}, {"use": list(BELL), "key": 69}, {"wait": 0.6}])
    opened = door_open(tim)
    LOG.append(["звонок", label, {"дверь": opened, "враг": logic_on(tim, FOE),
                                  "веса": {k: logic_on(tim, c) for k, c in (("звонок+", W_BELL_PLUS),
                                           ("звонок-", W_BELL_MINUS), ("враг+", W_FOE_PLUS), ("враг-", W_FOE_MINUS))}}])
    print(f"[звонок] {label}: дверь {'открыта' if opened else 'закрыта'}, враг {logic_on(tim, FOE)}", flush=True)
    return opened


def phantom(tim, at=(354, 36)):
    tim.act([{"setup": {"phantom": [{"kind": "echo", "at": px(at), "seek": True, "harmless": True}]}}])
    t0 = time.time()
    while time.time() - t0 < 10 and not logic_on(tim, FOE):
        tim.act([{"wait": 0.25}])


def no_phantom(tim):
    tim.act([{"setup": {"peace": True}}, {"wait": 0.4}])
    t0 = time.time()
    while time.time() - t0 < 6 and logic_on(tim, FOE):
        tim.act([{"wait": 0.25}])


def episode(tim, kir):
    tim.act([{"setup": {"time": 0.30, "freeze": True, "rested": True, "say_colors": COLORS, "fog": False,
                        "peace": True, "clear_inv": True, "quiet_card": True, "decor": False,
                        "teleport": [[TIM, *stand(350)], [KIR, *stand(354)]]}}, {"hud": False}])
    tim.act([{"setup": {"give": [[TIM, i, n] for i, n in TIM_GIVE] + [[KIR, i, n] for i, n in KIR_GIVE]}},
             {"wait": 1.0}])
    cam(tim, at=(351, 39.2), zoom=3.0, smooth=0)
    tim.act([{"wait": 1.5}])
    # 1. Начало: Розенблатт, Mark I, задумка.
    ack = tim.act([{"wait": 0.1}])
    mark(tim, "старт", ack)
    say(tim, "n01", pause=0.3)
    say(tim, "n02", pause=0.3)
    say(tim, "t01")
    say(tim, "k01")
    say(tim, "t02", pause=0.3)
    # 2. Стройка пульта (монтаж ускорит): Тим — дверь, смеситель, заслонки, зеркала;
    #    Кир — огоньки, звонок, датчик, рычаги-веса.
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "стройка", ack)

    def tim_build():
        LOG.append(["яблоня", CD.chop(tim, TREE, side=-1)])
        for c in WALL:
            place(tim, c, I["STONE"])
        for c in DOOR:
            place(tim, c, I["LIGHT_DOOR"])
        place(tim, NOT_FOE, I["SHUTTER"])
        place(tim, NOT_BELL, I["SHUTTER"])
        place(tim, REPEAT, I["DELAY"])
        place(tim, MIXER, I["MIXER"], turns=2)
        place(tim, M_BELL_PLUS, I["MIRROR"], turns=1)
        place(tim, M_BELL_M1, I["MIRROR"])
        place(tim, M_BELL_M2, I["MIRROR"], turns=1)

    def kir_build():
        place(kir, E_FOE_PLUS, I["EMBER"], turns=2)
        place(kir, W_FOE_PLUS, I["LEVER"])
        place(kir, FOE, I["SENSOR"], turns=2)
        place(kir, W_FOE_MINUS, I["LEVER"])
        place(kir, E_FOE_MINUS, I["EMBER"], turns=1)
        place(kir, M_FOE_M1, I["MIRROR"])
        place(kir, M_FOE_M2, I["MIRROR"], turns=1)
        place(kir, W_BELL_PLUS, I["LEVER"])
        place(kir, BELL, I["BUTTON"])
        place(kir, E_BELL_PLUS, I["EMBER"])
        place(kir, W_BELL_MINUS, I["LEVER"])
        place(kir, E_BELL_MINUS, I["EMBER"], turns=3)

    para(tim_build, kir_build)
    fuel(tim, [E_BELL_PLUS, E_BELL_MINUS, E_FOE_PLUS, E_FOE_MINUS])
    para(lambda: tim.act([{"goto": [350, G], "max": 10}, {"face": -1}]),
         lambda: kir.act([{"goto": [354, G], "max": 10}, {"face": -1}]))
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "построили", ack)
    LOG.append(["пульт", {"дверь": door_open(tim), "рычаги": tim.status().get("panel", {}).get("levers")}])
    mprobe(tim, (343, 35, 358, 42), "пульт")
    # 3. Как устроено: веса-рычаги, смеситель, заслонки «НЕ», порог.
    cam(tim, at=(351, 39.6), zoom=3.3)
    tim.act([{"setup": {"tags": TAGS_WEIGHTS}}])
    say(tim, "n03", pause=0.3)
    tim.act([{"setup": {"tags": TAGS_WEIGHTS + TAGS_PARTS}}])
    say(tim, "n04", pause=0.3)
    say(tim, "t03", pause=0.2)
    # 4. Уроки — котики сами «моторчики».
    cam(tim, at=(351, 39.6), zoom=3.3)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "уроки", ack)
    say(tim, "k02", pause=0.0, block=False)
    ring(kir, tim, "1: звонок, весов нет")
    say(tim, "t04", pause=0.1)
    weight(tim, W_BELL_PLUS, True)
    say(tim, "k03", pause=0.0, block=False)
    ring(kir, tim, "2: звонок, «за» звонку")
    tim.act([{"wait": 1.0}])
    say(tim, "n05", pause=0.3)
    say(tim, "k04", pause=0.1)
    phantom(tim)
    ring(kir, tim, "3: звонок и фантом")
    say(tim, "t05", pause=0.1)
    weight(tim, W_BELL_PLUS, False)
    weight(tim, W_FOE_MINUS, True)
    no_phantom(tim)
    say(tim, "k05", pause=0.0, block=False)
    ring(kir, tim, "4: звонок без фантома")
    tim.act([{"wait": 1.2}])
    say(tim, "t06", pause=0.1)
    weight(tim, W_BELL_PLUS, True)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "проверка", ack)
    say(tim, "k06", pause=0.0, block=False)
    ring(kir, tim, "5: звонок")
    tim.act([{"wait": 1.5}])
    phantom(tim)
    ring(kir, tim, "6: звонок и фантом")
    tim.act([{"wait": 1.0}])
    no_phantom(tim)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "выучил", ack)
    say(tim, "n06", pause=0.4)
    # 5. Ночь.
    tim.act([{"setup": {"time": 0.78, "freeze": True}}, {"wait": 0.8}])
    cam(tim, at=(349, 39.4), zoom=3.0)
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "ночь", ack)
    say(tim, "n07", pause=0.2)
    phantom(tim, at=(359, 36))
    ring(kir, tim, "ночь: звонок и фантом")
    say(tim, "k07", pause=0.1)
    say(tim, "t07", pause=0.1)
    no_phantom(tim)
    ring(kir, tim, "ночь: звонок")
    kir.act([{"goto": [340, 42], "max": 14}, {"face": 1}])
    tim.act([{"wait": 0.6}])
    LOG.append(["ночь: Кир в лагере", kir.status().get("player", {}).get("cell")])
    # Утро — новая сцена: котики уже у места выключателя (склейка).
    tim.act([{"setup": {"peace": True, "time": 0.30, "freeze": True,
                        "teleport": [[TIM, *stand(362)], [KIR, *stand(360)]]}}, {"wait": 0.8}])
    # 6. Проходной выключатель: чип «Нейрон» учится и не может.
    tim.act([{"setup": {"tags": []}}])
    cam(tim, at=(362, 39.4), zoom=3.0)
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "выключатель", ack)
    say(tim, "k08", pause=0.2)
    say(tim, "t08", pause=0.2)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "стройка2", ack)
    para(lambda: (place(tim, CHIP, I["NEURON"], turns=3), place(tim, CHIP_LAMP, I["SIGNAL_LAMP"])),
         lambda: (place(kir, E_A, I["EMBER"]), place(kir, LEVER_A, I["LEVER"]), place(kir, LEVER_B, I["LEVER"]),
                  place(kir, E_B, I["EMBER"], turns=2)))
    fuel(tim, [E_A, E_B])
    tim.act([{"setup": {"tags": TAGS_XOR1}}])
    LEVERS.clear()
    para(lambda: tim.act([{"goto": [CHIP[0], G], "max": 8}, {"face": -1}]),
         lambda: kir.act([{"goto": [LEVER_A[0], G], "max": 8}, {"face": 1}]))
    cam(tim, at=(368.5, 39.6), zoom=3.2)
    panel(tim, CHIP)
    ack = tim.act([{"wait": 0.3}])
    mark(tim, "учим-xor", ack)
    combos = [(False, False), (True, False), (False, True), (True, True)]
    for a, b in combos:
        lever(kir, LEVER_A, a)
        lever(kir, LEVER_B, b)
        tim.act([{"wait": 0.5}])
        lesson(tim, CHIP, a != b, f"xor {int(a)}{int(b)}")
    say(tim, "t09", pause=0.2)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "xor-много", ack)
    # Ещё четыре круга — быстро (монтаж ускорит): рычаги ставит хост, уроки — кнопкой окна.
    for epoch in range(4):
        for a, b in combos:
            tim.act([{"setup": {"machine_set": [[LEVER_A[0], LEVER_A[1], {"on": a}],
                                                [LEVER_B[0], LEVER_B[1], {"on": b}]]}}, {"wait": 0.45}])
            lesson(tim, CHIP, a != b, f"xor круг {epoch + 2}: {int(a)}{int(b)}")
    LEVERS.update({LEVER_A: combos[-1][0], LEVER_B: combos[-1][1]})
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "xor-итог", ack)
    say(tim, "k09", pause=0.2)
    say(tim, "n08", pause=0.3)
    say(tim, "n09", pause=0.3)
    panel(tim, None)
    # 7. Второй слой — из заслонок.
    say(tim, "t10", pause=0.2)
    say(tim, "k10", pause=0.1)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "стройка3", ack)
    tim.act([{"setup": {"tags": []}}])
    cam(tim, at=(362, 39.4), zoom=3.0)
    tim.act([{"setup": {"machine_set": [[LEVER_A[0], LEVER_A[1], {"on": False}],
                                        [LEVER_B[0], LEVER_B[1], {"on": False}]]}}])
    LEVERS.update({LEVER_A: False, LEVER_B: False})

    def tim_layer2():
        # Чип и его лампу — забрать ([X]); на их место — две заслонки «НЕ» и лампа.
        tim.act([{"goto": [CHIP[0], G], "max": 8}, {"use": list(CHIP_LAMP), "key": 88}, {"wait": 0.4},
                 {"use": list(CHIP), "key": 88}, {"wait": 0.4}])
        place(tim, NOT_A, I["SHUTTER"])
        place(tim, NOT_B, I["SHUTTER"])
        place(tim, LAMP, I["SIGNAL_LAMP"])
        place(tim, M_A1, I["MIRROR"])
        place(tim, M_A2, I["MIRROR"], turns=1)
        place(tim, M_B1, I["MIRROR"], turns=1)
        place(tim, M_B2, I["MIRROR"])

    def kir_layer2():
        place(kir, E_A_UP, I["EMBER"], turns=3)
        place(kir, E_B_UP, I["EMBER"], turns=3)

    para(tim_layer2, kir_layer2)
    fuel(tim, [E_A_UP, E_B_UP])
    tim.act([{"setup": {"tags": TAGS_XOR2}}])
    cam(tim, at=(362, 39.6), zoom=3.3)
    mprobe(tim, (357, 35, 367, 42), "два слоя")
    para(lambda: tim.act([{"goto": [CHIP[0] + 1, G], "max": 8}, {"face": -1}]),
         lambda: kir.act([{"goto": [LEVER_A[0], G], "max": 8}, {"face": 1}]))
    say(tim, "n10", pause=0.3)
    ack = tim.act([{"wait": 0.05}])
    mark(tim, "свет", ack)
    say(tim, "k11", pause=0.0, block=False)
    states = []
    for a, b in [(True, False), (True, True), (False, True), (False, False)]:
        lever(kir, LEVER_A, a)
        lever(kir, LEVER_B, b)
        tim.act([{"wait": 0.9}])
        lit = logic_on(tim, LAMP)
        states.append([int(a), int(b), lit])
    LOG.append(["свет", states])
    print(f"[свет] {states}", flush=True)
    say(tim, "t11", pause=0.3)
    say(tim, "n11", pause=0.3)
    say(tim, "k12", pause=0.2)
    say(tim, "t12", pause=1.2)
    mark(tim, "конец")


# ------------------------------------------------------------------ ЗАПУСК
def launch(movie=None, fps=30, port=24890):
    tim = CD.Cat("tim", TIM, BASE / "tim", "host")
    kir = CD.Cat("kira", KIR, BASE / "kira", "client")
    clock = BASE / "clock.txt"
    BASE.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    tim.start([f"--port={port}", "--look=73", f"--seed={SEED}", "--biome=meadow", "--real-files"],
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
            ok = False
            for _ in range(40):
                time.sleep(0.5)
                hs = tim.status()
                ks = kir.status()
                if len((hs.get("diag") or {}).get("players", [])) >= 2 and (ks.get("game") or {}).get("time", 0) > 0:
                    ok = True
                    break
                if kir.proc.poll() is not None:
                    break
            if ok:
                break
            raise RuntimeError("Кир не в мире")
        except RuntimeError:
            if attempt == 4:
                raise
            time.sleep(2.0)
    return tim, kir


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take", default="n1")
    ap.add_argument("--quick", action="store_true", help="реплики по 0,3 с — проверить действия")
    a = ap.parse_args()
    for k in LINES:
        DUR[k] = 0.3 if a.quick else vdur(k)
    RAW.mkdir(parents=True, exist_ok=True)
    movie = RAW / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    MARKS.clear()
    VO.clear()
    tim, kir = launch(movie=movie)
    state = {"take": a.take}
    try:
        episode(tim, kir)
        state["ok"] = True
    finally:
        state["marks"] = list(MARKS)
        state["vo"] = list(VO)
        state["dur"] = DUR
        state["log"] = LOG
        (RAW / f"{a.take}_marks.json").write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
        for c in (kir, tim):
            c.quit()


if __name__ == "__main__":
    main()
