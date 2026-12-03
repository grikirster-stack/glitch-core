"""Перемонтаж «Горнолыжного курорта» по методике vizavi_motion (docs/video_ski_resort_motion.md).

    python tools/video/resort_director.py --tts                       # голоса реплик героев
    python tools/video/resort_director.py --mode movie --take m1      # стройка (15 к/с) и шоу (30 к/с)
    python tools/video/ski_motion.py combine                          # одна запись 30 к/с + метки
    python tools/video/ski_motion.py tts                              # рассказчица и крючок (MiniMax)
    python tools/video/ski_motion.py plan   [youtube|shorts]
    python tools/video/ski_motion.py stills youtube 10 20.5 …
    python tools/video/ski_motion.py audio  [youtube|shorts]
    python tools/video/ski_motion.py video youtube --part 1/3         # …2/3, 3/3 — параллельно
    python tools/video/ski_motion.py join   [youtube|shorts]
    python tools/video/ski_motion.py srt youtube
    python tools/video/ski_motion.py thumbs

Движок — kosmo_motion.py. Нить ролика — **чек-лист стройки и табло**: пока котики строят,
справа отмечаются части курорта; на готовом курорте они подписаны прямо на месте, а каждый
заезд заканчивается карточкой табло (прыжок, скорость, «БУМ!»).
"""
import json
import math
from pathlib import Path
import subprocess
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "ski-resort"
TAKE = "m1"
SKY = (150, 200, 255)
ICE = (200, 230, 255)

# ------------------------------------------------------------------ ЗАПИСЬ: СТРОЙКА + ШОУ → ОДИН ФАЙЛ


def combine():
    """Стройка (15 к/с) → 30 к/с, за ней шоу (30 к/с): один файл raw/<take>_all.mkv для движка;
    метки стройки ×2, метки и реплики шоу — со сдвигом на длину стройки."""
    raw = VID / "raw"
    build, show = raw / f"{TAKE}_build.avi", raw / f"{TAKE}_show.avi"
    probe = ROOT / ".tools" / "ffmpeg" / "ffprobe.exe"
    nb = int(subprocess.run([str(probe), "-v", "error", "-select_streams", "v:0", "-count_packets",
                             "-show_entries", "stream=nb_read_packets", "-of", "csv=p=0", str(build)],
                            capture_output=True, text=True, check=True).stdout.strip())
    off = 2 * nb
    out = raw / f"{TAKE}_all.mkv"
    fc = ("[0:v]fps=30,setsar=1[v0];[1:v]setsar=1[v1];[0:a]aresample=48000,aformat=channel_layouts=stereo[a0];"
          "[1:a]aresample=48000,aformat=channel_layouts=stereo[a1];[v0][a0][v1][a1]concat=n=2:v=1:a=1[v][a]")
    subprocess.run([str(E.FF), "-y", "-v", "error", "-i", str(build), "-i", str(show), "-filter_complex", fc,
                    "-map", "[v]", "-map", "[a]", "-c:v", "libx264", "-preset", "fast", "-crf", "12", "-g", "30",
                    "-pix_fmt", "yuv420p", "-c:a", "pcm_s16le", str(out)], check=True)
    mb = json.loads((raw / f"{TAKE}_build_marks.json").read_text(encoding="utf-8"))
    ms = json.loads((raw / f"{TAKE}_show_marks.json").read_text(encoding="utf-8"))
    marks = [[f"b:{n}", int(f) * 2, t] for n, f, t in mb["marks"]]
    marks += [[n, int(f) + off, t] for n, f, t in ms["marks"]]
    vo = [[k, int(f) + off] for k, f in ms.get("vo", [])]
    data = {"take": TAKE, "build_frames": off, "marks": marks, "vo": vo, "result": ms.get("result", {})}
    (raw / f"{TAKE}_all_marks.json").write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
    print(out, "стройка", off, "кадров 30 к/с")


MARKS_FILE = VID / "raw" / f"{TAKE}_all_marks.json"
D = json.loads(MARKS_FILE.read_text(encoding="utf-8")) if MARKS_FILE.exists() else {"marks": [], "vo": []}
M = {name: int(f) for name, f, *_ in D["marks"]}
VOF = {k: int(f) for k, f in D.get("vo", [])}
K = E.K


# ------------------------------------------------------------------ РАССКАЗЧИЦА

def num_words(n):
    """Число 0–99 словами (для голоса)."""
    ones = ["ноль", "один", "два", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять", "десять",
            "одиннадцать", "двенадцать", "тринадцать", "четырнадцать", "пятнадцать", "шестнадцать", "семнадцать",
            "восемнадцать", "девятнадцать"]
    tens = ["", "", "двадцать", "тридцать", "сорок", "пятьдесят", "шестьдесят", "семьдесят", "восемьдесят",
            "девяносто"]
    n = int(n)
    if n < 20:
        return ones[n]
    return tens[n // 10] + ("" if n % 10 == 0 else " " + ones[n % 10])


def tim_jump():
    """Рекорд прыжка Тима с табло (клетки-метры) — из результата шоу."""
    rec = (D.get("result", {}).get("tim_skis") or {}).get("rec_jump")
    if isinstance(rec, list) and len(rec) >= 2:
        return float(rec[1] if not isinstance(rec[0], (int, float)) else rec[0])
    if isinstance(rec, (int, float)):
        return float(rec)
    return None


def narr_lines():
    j = tim_jump()
    jump = f"Полёт — {num_words(round(j))} метров!" if j else "Какой полёт!"
    return {
        "n01": "Снежный край планеты Мурра. Котики Тим и Кир строят здесь горнолыжный курорт — вдвоём, по сети!",
        "n02": "Кир роет котлован: сюда будут приземляться прыгуны. А Тим ставит опоры — столбиком, прямо из-под лап.",
        "n03": "Стартовая башня, площадка, а дальше склон из снега: шейпер превращает снежный блок в горку. "
               "Внизу — выкат и трамплин.",
        "n04": "Кир строит башню лифта. Опоры, трос — и канат натягивается прямо над трамплином! Вешаем гондолу.",
        "n05": "На входе прокат: санки — три рыбки, лыжи — пять, сноуборд — шесть.",
        "n06": "Здоровье у Кира не прокачано, а внизу ровная площадка… Могилка! Табло пишет: БУМ!",
        "n07": f"{jump} Жёсткая посадка, но здоровье у Тима на три звезды — он цел. Новый рекорд курорта!",
        "n08": "Сальто, крылья, ракета — выше башни лифта! Разворот — и мягкая посадка.",
        "n09": "Курорт готов! Эту карту можно загрузить на свой сервер — и кататься всем вместе.",
        "yt_hook": "Ой-ой-ой! Кир, тормози-и!",
    }


def tts():
    import resort_director as RD
    RD.tts(narr_lines(), who_of={k: "n" for k in narr_lines()} | {"yt_hook": "t"})


if __name__ == "__main__" and sys.argv[1:2] == ["combine"]:
    combine()
    sys.exit(0)
if __name__ == "__main__" and sys.argv[1:2] == ["tts"]:
    tts()
    sys.exit(0)


# ------------------------------------------------------------------ МОНТАЖНЫЙ ЛИСТ
# Кадры записи (30 к/с), которых нет в метках: отрыв и посадка в заездах — сдвиг от метки заезда
# (физика в записи с фиксированными к/с повторяется от дубля к дублю; сверено по кадрам m1).
HUD_OFF = M.get("b:стройка", 858) - 83        # с этого кадра интерфейс скрыт
_k, _t, _f = M.get("Кир едет", 0), M.get("Тим едет", 0), M.get("Кир летит", 0)
KIR_LAUNCH, KIR_CRASH = _k + 59, _k + 103     # санки: отрыв с трамплина, удар о дно котлована
TIM_LAUNCH, TIM_LAND = _t + 153, _t + 195     # лыжи
FLY_LAUNCH, FLY_ROCKET, FLY_LAND = _f + 42, _f + 74, _f + 137   # сноуборд + элитры + фейерверк
RIDE = (810, 420)                             # где камера игры держит катящегося (px записи)


def board(key):
    """Табло после заезда: (длина прыжка, км/ч) из результата шоу."""
    c = D.get("result", {}).get(key) or {}
    last = c.get("rec_last") or [None, 0]
    speed = (c.get("rec_speed") or [0])[0]
    return float(last[1] or 0), int(speed or 0)

# Курорт на общем плане стройки (камера игры неподвижна): подписи частей (px записи).
MAP1 = [("СТАРТ", 150, 120, E.YEL), ("СКЛОН", 300, 210, ICE), ("ТРАМПЛИН", 510, 262, E.ORANGE),
        ("ПРОКАТ", 128, 340, E.RED)]
MAP2 = [("КАНАТ · 64 КЛЕТКИ", 640, 66, SKY), ("ЛИФТ", 1165, 300, E.LILAC), ("КОТЛОВАН", 1060, 540, ICE),
        ("ТАБЛО", 885, 612, E.YEL)]
# Чек-лист стройки: пункт загорается на слове рассказчицы.
CHECK = [("КОТЛОВАН", "n02", "pit"), ("ОПОРЫ", "n02", "pillars"), ("СТАРТ", "n03", "start"),
         ("СКЛОН", "n03", "slope"), ("ТРАМПЛИН", "n03", "kicker"), ("ЛИФТ", "n04", "lift"),
         ("КАНАТ", "n04", "cable"), ("ГОНДОЛА", "n04", "gondola")]
WORD = {"n01": {"two": 4.6},
        "n02": {"pit": 0.6, "pillars": 4.9},
        "n03": {"start": 0.3, "slope": 3.0, "kicker": 7.5},
        "n04": {"lift": 0.6, "cable": 2.8, "gondola": 5.8},
        "n05": {"sled": 1.9, "skis": 3.45, "board": 4.8},
        "n06": {"grave": 3.76, "bum": 6.26},
        "n07": {"jump": 0.16, "record": 6.24},
        "n08": {"salto": 0.28, "wings": 1.02, "rocket": 1.94, "land": 4.12}}


def chapters(mode):
    m = M
    v = VOF
    yt = mode == "youtube"
    b0, b1 = m["b:стройка"], m["b:стройка готова"]
    start_fast = b0 + 240                      # первые 8 с стройки — вживую, дальше таймлапс
    bspeed = 7.0
    up_fast_end = v["k02"] - 30
    fly_fast_a, fly_fast_b = v["k04"] + 150, M["Кир летит"] - 10
    ch = [
        {"key": "valley", "title": "КУРОРТ С НУЛЯ", "sub": "снежная долина у Мурграда", "music": "morning", "clips": [
            {"a": HUD_OFF, "b": start_fast, "cam": [K(HUD_OFF, 1.0, 640, 360), K(start_fast, 1.12, 560, 380)]}]},
        {"key": "build", "title": "СТРОЙКА", "sub": "вдвоём по сети", "music": "jumps", "clips": [
            {"a": start_fast, "b": b1, "speed": [(start_fast, b1, bspeed)], "fast": True,
             "fast_label": f"×{bspeed:g}", "cam": [K(start_fast, 1.12, 560, 380), K(b1, 1.0, 640, 360)]}]},
        {"key": "ready", "title": "ГОТОВО!", "sub": "что где на курорте", "music": "gondola", "clips": [
            {"a": b1, "b": b1 + 158, "speed": [(b1, b1 + 158, 0.55)], "quiet_speed": True,
             "cam": [K(b1, 1.0, 640, 360), K(b1 + 158, 1.06, 640, 350)]}]},
        {"key": "rent", "title": "ПРОКАТ", "sub": "санки, лыжи, сноуборд", "music": "lunch", "clips": [
            {"a": m["прокат"] - 10, "b": m["гондола вверх"] + 30,
             "cam": [K(m["прокат"] - 10, 1.25, 640, 400), K(v["k01"] + 60, 1.5, 620, 420),
                     K(v["t01"] + 30, 1.5, 660, 420), K(m["гондола вверх"] + 30, 1.3, 640, 380)]}]},
        {"key": "up", "title": "НАВЕРХ", "sub": "гондола и рычаг-автоматика", "music": "gondola", "clips": [
            {"a": m["гондола вверх"] + 30, "b": up_fast_end, "speed": [(m["гондола вверх"] + 30, up_fast_end, 3.0)],
             "fast": True, "fast_label": "×3", "cam": [K(m["гондола вверх"] + 30, 1.3, 640, 380),
                                                      K(up_fast_end, 1.3, 640, 360)]},
            {"a": up_fast_end, "b": m["Кир едет"],
             "cam": [K(up_fast_end, 1.3, 640, 360), K(v["k02"] + 30, 1.55, 600, 380),
                     K(v["t02"] + 40, 1.55, 600, 380), K(v["k03"], 1.6, 620, 380), K(m["Кир едет"], 1.3, 700, 380)]}]},
        {"key": "kir", "title": "КИР НА САНКАХ", "sub": "здоровье не прокачано", "music": "race", "clips": [
            {"a": m["Кир едет"], "b": m["табло после Кира"] + 60,
             "speed": [(KIR_LAUNCH - 8, KIR_LAUNCH + 20, 0.4), (KIR_CRASH - 10, KIR_CRASH + 10, 0.35)],
             "cam": [K(m["Кир едет"], 1.3, 720, 380), K(KIR_LAUNCH - 10, 1.45, *RIDE), K(KIR_LAUNCH + 6, 1.7, 830, 390),
                     K(KIR_CRASH - 12, 1.45, 810, 480), K(KIR_CRASH + 2, 1.7, 790, 560),
                     K(KIR_CRASH + 30, 1.6, 560, 380), K(m["табло после Кира"], 1.75, 520, 340),
                     K(m["табло после Кира"] + 60, 1.5, 640, 420)],
             "shake": [(KIR_CRASH - 2, KIR_CRASH + 28, 10.0)]}]},
        {"key": "tim", "title": "ТИМ НА ЛЫЖАХ", "sub": "здоровье ★★★", "music": "jumps", "clips": [
            {"a": m["Тим едет"], "b": m["рекорд Тима"] + 120,
             "speed": [(TIM_LAUNCH - 8, TIM_LAUNCH + 22, 0.45), (TIM_LAND - 8, TIM_LAND + 8, 0.5)],
             "cam": [K(m["Тим едет"], 1.3, 640, 380), K(v["t03"] + 40, 1.6, 600, 370), K(TIM_LAUNCH - 30, 1.35, 760, 400),
                     K(TIM_LAUNCH + 6, 1.7, 846, 420), K(TIM_LAND - 6, 1.45, 836, 500), K(TIM_LAND + 40, 1.35, 760, 500),
                     K(m["рекорд Тима"] + 120, 1.45, 640, 470)],
             "shake": [(TIM_LAND - 2, TIM_LAND + 14, 5.0)]}]},
        {"key": "fly", "title": "ЭЛИТРЫ", "sub": "сноуборд + фейерверк", "music": "descent", "clips": [
            {"a": m["Кир снова"], "b": fly_fast_a,
             "cam": [K(m["Кир снова"], 1.3, 640, 400), K(v["k04"] + 30, 1.55, 640, 420), K(fly_fast_a, 1.4, 640, 400)]},
            {"a": fly_fast_a, "b": fly_fast_b, "speed": [(fly_fast_a, fly_fast_b, 3.0)], "fast": True,
             "fast_label": "×3", "cam": [K(fly_fast_a, 1.3, 640, 380), K(fly_fast_b, 1.3, 680, 380)]},
            {"a": fly_fast_b, "b": m["финал"],
             "speed": [(FLY_LAUNCH - 6, FLY_LAUNCH + 14, 0.5)],
             "cam": [K(fly_fast_b, 1.3, 680, 380), K(FLY_LAUNCH, 1.55, *RIDE), K(FLY_ROCKET + 10, 1.35, 760, 380),
                     K(FLY_LAND, 1.35, 760, 480), K(m["финал"], 1.3, 700, 470)]}]},
        {"key": "final", "title": "ФИНАЛ", "sub": "карта для своего сервера", "music": "outro", "clips": [
            {"a": m["финал"], "b": m["конец"],
             "cam": [K(m["финал"], 1.3, 640, 380), K(v["t04"], 1.5, 640, 340), K(v["t04"] + 190, 1.4, 640, 360),
                     K(v["t04"] + 230, 1.0, 640, 360), K(m["конец"], 1.06, 640, 350)]}]},
    ]
    if not yt:
        # Shorts: узкий кадр — на общих планах камера идёт за тем, о ком говорит рассказчица,
        # в разговорах — за облачком говорящего.
        ch[0]["clips"][0]["cam"] = [K(HUD_OFF, 1.0, 420, 380), K(start_fast, 1.05, 520, 380)]
        sec = lambda t: start_fast + int(t * 30 * bspeed)        # секунда главы → кадр записи
        ch[1]["clips"][0]["cam"] = [K(start_fast, 1.0, 1000, 450), K(sec(4.6), 1.0, 1000, 450),
                                    K(sec(5.4), 1.0, 380, 330), K(sec(7.4), 1.0, 330, 260),
                                    K(sec(13.0), 1.0, 520, 300), K(sec(16.8), 1.0, 520, 300),
                                    K(sec(17.6), 1.0, 1100, 380), K(sec(19.4), 1.0, 1100, 380),
                                    K(sec(20.1), 1.0, 640, 300), K(sec(22.3), 1.0, 640, 300),
                                    K(sec(23.1), 1.0, 1100, 450), K(b1, 1.0, 900, 360)]
        ch[2]["clips"][0]["cam"] = [K(b1, 1.0, 300, 300), K(b1 + 70, 1.0, 640, 300), K(b1 + 158, 1.0, 1000, 420)]
        r = ch[3]["clips"][0]
        r["cam"] = [K(r["a"], 1.25, 640, 420), K(v["k01"] - 10, 1.4, 587, 470), K(v["t01"] - 12, 1.4, 587, 470),
                    K(v["t01"] + 8, 1.4, 729, 470), K(r["b"], 1.3, 660, 420)]
        u = ch[4]["clips"][1]
        u["cam"] = [K(u["a"], 1.3, 640, 360), K(v["k02"], 1.4, 590, 330), K(v["t02"] + 40, 1.4, 630, 330),
                    K(v["k03"], 1.45, 560, 330), K(u["b"], 1.3, 700, 380)]
        ch[6]["clips"][0]["cam"][1] = K(v["t03"] + 40, 1.4, 640, 330)
        ch[7]["clips"][0]["cam"][1] = K(v["k04"] + 30, 1.45, 640, 330)
        ch[8]["clips"][0]["cam"] = [K(m["финал"], 1.3, 640, 380), K(v["t04"], 1.4, 640, 330),
                                    K(v["t04"] + 190, 1.4, 640, 360), K(v["t04"] + 230, 1.0, 420, 360),
                                    K(m["конец"], 1.0, 860, 380)]
    return ch


HOOK = {"a": KIR_CRASH - 70, "b": KIR_CRASH + 50,
        "cam": [K(KIR_CRASH - 70, 1.5, 820, 420), K(KIR_CRASH - 10, 1.6, 810, 480), K(KIR_CRASH + 50, 1.9, 810, 560)],
        "speed": [(KIR_CRASH - 12, KIR_CRASH + 10, 0.5)],
        "shake": [(KIR_CRASH - 2, KIR_CRASH + 30, 11.0)]}

SPEAKER = {"yt_hook": "tim"}
for _k in list(VOF) + ["n01", "n02", "n03", "n04", "n05", "n06", "n07", "n08"]:
    SPEAKER[_k] = {"n": "nar", "t": "tim", "k": "kir"}[_k[0]]


def narr_voices(tl):
    """Рассказчица — по событиям записи (облачков у неё нет)."""
    at = lambda f: E.out_time(tl, f)
    out = []
    for key, f, d in [("n01", HUD_OFF + 10, 0.3), ("n02", M["b:стройка"] + 260, 0.0),
                      ("n03", M["b:стройка"] + 270, 0.0), ("n04", M["b:стройка"] + 280, 0.0),
                      ("n05", VOF["t01"] + 10, 0.0), ("n06", KIR_CRASH + 14, 0.1),
                      ("n07", TIM_LAND + 12, 0.1), ("n08", FLY_LAUNCH - 2, 0.0)]:
        t = at(f)
        if t is not None:
            out.append((t + d, key))
    return out


def ski_events(tl, at, add, sfx, chs):
    yt = tl["mode"] == "youtube"
    # Кто что строит.
    tb = E.out_time(tl, M["b:стройка"] + 245)
    if tb is not None:
        add(tb, 4.2, "callout", text="ТИМ · ОПОРЫ, СКЛОН, ТРАМПЛИН", color=E.LILAC, row=1, icon=None)
        add(tb + 0.3, 3.9, "callout", text="КИР · КОТЛОВАН И ЛИФТ", color=E.YEL, row=0, icon=None)
    # Чек-лист: от начала таймлапса до подписей на готовом курорте.
    t_end = E.out_time(tl, M["b:стройка готова"] + 8)
    t_end = t_end + 1.8 if t_end is not None else None
    if tb is not None and t_end is not None:
        add(tb + 4.4, t_end - tb - 4.4, "checklist",
            ticks=[at(line, w, -0.05) for _, line, w in CHECK])
        for _, line, w in CHECK:
            if at(line, w) is not None:
                sfx.append((at(line, w, -0.05), "pop", {"f0": 900}))
    # Готово: подписи частей курорта прямо на месте.
    tr = E.out_time(tl, M["b:стройка готова"] + 8)
    if tr is not None:
        add(tr + 1.9, 3.6, "tags", pts=MAP1)
        add(tr + 5.4, 3.8, "tags", pts=MAP2)
    # Прокат: цены по словам рассказчицы.
    for i, (w, txt) in enumerate([("sled", "САНКИ · 3 РЫБКИ"), ("skis", "ЛЫЖИ · 5 РЫБОК"), ("board", "СНОУБОРД · 6")]):
        t = at("n05", w, -0.05)
        if t is not None:
            add(t, (at("n05") or 0) + 6.4 - t, "callout", text=txt, color=[E.ORANGE, SKY, E.LILAC][i], row=i, icon=None)
    # Рычаг-автоматика.
    t = at("t02", off=0.4)
    if t is not None:
        add(t, 3.4, "callout", text="РЫЧАГ → ОГОНЁК → ОПОРА", color=E.YEL, row=1, icon=None)
        add(t + 1.2, 2.2, "callout", text="ГОНДОЛА ЕЗДИТ САМА", color=E.GREEN, row=0, icon=None)
    # Кир на санках: «Поехали!», трамплин, БУМ.
    add(at("k03", off=0.0), 1.6, "stretch", text="ПОЕХАЛИ-И-И!")
    tc = E.out_time(tl, KIR_CRASH)
    if tc is not None:
        add(tc, 1.6, "shout", lines=["БУМ!"], y=0.18, color=E.RED)
        sfx.append((tc, "hit", {"vol": 0.9}))
    t = at("n06", "bum", -0.05)
    if t is not None:
        add(t, 3.0, "callout", text=f"ТАБЛО: БУМ! КИР · {round(board('kir_sled')[0])} М", color=E.RED, row=0, icon=None)
    # Тим: рекорд.
    tj, tv = board("tim_skis")
    t = at("n07", "jump", 0.0)
    if t is not None:
        add(t, 2.6, "shout", lines=[f"{round(tj)} МЕТРОВ!"], y=0.16, color=E.YEL)
    t = at("n07", "record", -0.1)
    if t is not None:
        add(t, 2.4, "winner", text="РЕКОРД!")
        add(t + 0.3, 3.2, "callout", text=f"ПРЫЖОК {round(tj)} М · {tv} КМ/Ч", color=E.YEL, row=0, icon=None)
    # Элитры и фейерверк.
    add(at("n08", "wings", -0.05), 1.4, "shout", lines=["КРЫЛЬЯ!"], y=0.16, small=True, color=SKY)
    add(at("n08", "rocket", -0.05), 1.8, "shout", lines=["ФЕЙЕРВЕРК!"], y=0.16, color=E.ORANGE)
    t = at("n08", "land", 0.0)
    if t is not None:
        add(t, 2.6, "callout", text="МЯГКАЯ ПОСАДКА · ЗДОРОВЬЕ 100", color=E.GREEN, row=0, icon=None)
    # Финал: карта для сервера.
    t = at("t04", off=2.2)
    if t is not None:
        add(t, 4.0, "callout", text="КАРТА ski_resort — НА СВОЙ СЕРВЕР", color=SKY, row=0, icon=None)


def ev_checklist(self, img, lt, dur, p, cam, rect):
    """Чек-лист стройки: пункты загораются галочкой на словах рассказчицы."""
    x0, y0, rw, rh = rect
    big = rw > 1200
    now = self._ev_t
    key = ("checklist", big)
    if key not in E._txt:
        items = []
        for name, _, _ in CHECK:
            items.append((E.text_img(name, "bahn", 30 if big else 28, E.SNOWC, wdth=86),
                          E.text_img(name, "bahn", 30 if big else 28, (140, 148, 168), wdth=86)))
        E._txt[key] = items
    items = E._txt[key]
    row_h = 40 if big else 38
    w = 250 if big else 240
    cols = 1 if big else 2
    rows = math.ceil(len(items) / cols)
    pan = Image.new("RGBA", (w * cols + 20, rows * row_h + 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(pan)
    d.rounded_rectangle((0, 0, pan.width - 1, pan.height - 1), radius=22, fill=E.INK + (205,),
                        outline=(255, 255, 255, 80), width=3)
    title = E.text_img("КУРОРТ", "black", 30, E.YEL, 4)
    pan.alpha_composite(title, (int(pan.width / 2 - title.width / 2), 10))
    done = 0
    for k, (lit_im, dim_im) in enumerate(items):
        tt = p["ticks"][k]
        lit = tt is not None and now >= tt
        done += lit
        cx = 16 + (k // rows) * w
        cy = 52 + (k % rows) * row_h
        bx = (cx + 4, cy + 6, cx + 30, cy + 32)
        d.rounded_rectangle(bx, radius=6, fill=(E.GREEN if lit else (60, 66, 84)) + (255,), outline=E.SNOWC)
        if lit:
            e = min(1.0, (now - tt) / 0.25)
            d.line((cx + 9, cy + 19, cx + 15, cy + 26, cx + 15 + 11 * e, cy + 26 - 15 * e), fill=E.INK, width=4)
        pan.alpha_composite(lit_im if lit else dim_im, (cx + 40, cy + 2))
    a = min(1.0, lt / 0.3) * (1 - E.ease_in((lt - (dur - 0.3)) / 0.3))
    if big:
        E.place(img, pan, x0 + rw - pan.width / 2 - 30, y0 + 150 + pan.height / 2, alpha=a)
    else:
        sc = min(1.0, (rw - 30) / pan.width)
        E.place(img, pan, x0 + rw / 2, y0 + 20 + pan.height * sc / 2, scale=sc, alpha=a)


# ------------------------------------------------------------------ ПРЕВЬЮ

def raw_frame(n):
    out = VID / "motion" / "frames" / f"raw_{n}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(E.FF), "-v", "error", "-y", "-ss", f"{n / E.SFPS:.4f}", "-i", str(E.RAW), "-frames:v", "1",
                    str(out)], check=True)
    return Image.open(out).convert("RGB")


def thumbs():
    """Превью A/B (1280×720) и обложка Shorts (1080×1920) из кадров записи → motion/."""
    import yt_art as YA
    out = VID / "motion"
    cats = [("tim_snow", 0.10, 0.62, False), ("kira_snow", 0.90, 0.62, False)]
    air = raw_frame(KIR_LAUNCH + 22)
    jump = raw_frame(TIM_LAUNCH + 20)
    YA.thumbnail(air, (810, 380), 1.6, ["ТРАМПЛИН…", "И БУМ!"], str(out / "thumb_a.jpg"), cats=cats,
                 sticker_text="КУРОРТ", sticker_at=(0.78, 0.62))
    tj = round(board("tim_skis")[0])
    YA.thumbnail(jump, (830, 290), 1.6, ["РЕКОРД", f"{tj} МЕТРОВ!"], str(out / "thumb_b.jpg"), cats=cats,
                 sticker_text="ЛЫЖИ", sticker_at=(0.78, 0.62))
    YA.thumbnail(air, (810, 360), 2.7, ["ГОРНОЛЫЖНЫЙ", "КУРОРТ"], str(out / "thumb_shorts.jpg"),
                 cats=[("tim_snow", 0.25, 0.30, False), ("kira_snow", 0.75, 0.30, False)],
                 sticker_text="И БУМ!", sticker_at=(0.5, 0.60), size=(1080, 1920), lines_y=0.08,
                 line_size=140, accent_line=1)
    for name in ("thumb_a.jpg", "thumb_b.jpg", "thumb_shorts.jpg"):
        print(out / name)


# ------------------------------------------------------------------ НАСТРОЙКА

def setup():
    import resort_director as RD
    E.VID = VID
    E.RAW = VID / "raw" / f"{TAKE}_all.mkv"
    E.OUT = VID / "motion"
    E.MARKS = D
    E.VO = dict(VOF)
    E.SPEAKER = SPEAKER
    E.WORD = WORD
    E.CHAPTERS = chapters("youtube")
    E.SHORTS = chapters("shorts")
    E.HOOK = HOOK
    E.OUTRO_LEN = 10.0
    E.LINES = lambda: {**RD.LINES, **narr_lines()}
    E.TRACK = None
    E.PROJECT = "ski_resort_motion"
    E.SHORTS_NAME = "ski_resort_shorts_v"
    E.CLOCK_LABEL = None
    E.NAMES = {"tim": ("ТИМ", E.LILAC), "kir": ("КИР", E.YEL), "nar": ("РАССКАЗЧИЦА", SKY)}
    E.GAME_VOL = {"hook": 1.0, "kir": 1.0, "tim": 1.0, "fly": 0.95, "valley": 0.6}
    E.GAME_VOL_DEFAULT = 0.8
    E.HOOK_TEXT = ["ТРАМПЛИН…", "И БУМ!"]
    E.HOOK_SHOUT_AT = 0.5
    E.HOOK_SAY = narr_lines()["yt_hook"]
    E.OUTRO_Q = "КИР ТЕБЯ НАСМЕШИЛ?"
    E.OUTRO_SAY = ("Если Кир тебя насмешил — ставь лайк! Подписывайся на канал Кирборг и жми колокольчик — "
                   "в следующий раз прыгнем ещё дальше!")
    E.OUTRO_CATS = ("tim_snow", "kira_snow")
    E.OUTRO_TIMES = (2.4, 3.3, 4.6)
    E.EXTRA_VOICES = narr_voices
    E.PROJECT_EVENTS = ski_events
    setattr(E.Renderer, "ev_checklist", ev_checklist)


if __name__ == "__main__":
    setup()
    if sys.argv[1:2] == ["thumbs"]:
        thumbs()
        sys.exit(0)
    E.main()
