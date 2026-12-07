"""Монтаж «Звёздное зёрнышко 2. Большая вода» по методике vizavi_motion (docs/video_star_seed_2.md).

    python tools/video/star2_director.py --mode movie --take d2   # запись videos/star-seed-2/raw/d2.avi
    python tools/video/star2_motion.py plan   [youtube|shorts]
    python tools/video/star2_motion.py stills youtube 10 20.5 …
    python tools/video/star2_motion.py audio  [youtube|shorts]
    python tools/video/star2_motion.py video youtube --part 1/3   # …2/3, 3/3 — параллельно
    python tools/video/star2_motion.py join   [youtube|shorts]
    python tools/video/star2_motion.py srt youtube

Движок — kosmo_motion.py, музыка — star2_score.py (ре минор первой части, пульс баса и долгие
ноты — как в референсе, но ноты свои). Нить ролика — **воздух и вода**: пыхтуны надувают упавших,
колесо пускает воду, надутое не тонет — и вода уносит надувашек к звезде, где их ждёт Зелёнчик.

Декораций три, и стоят они порознь (как в референсе): долина с упавшими, башня Смотрителя и
колесо. Между ними — прямые склейки: Смотритель говорит издалека, а что он видит в подзорную
трубу, показывает круг трубы (от метки «труба» до «труба_конец»).
"""
import json
from pathlib import Path
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402
import star2_director as S2  # noqa: E402
import star2_score as SC2  # noqa: E402

ROOT = E.ROOT
VID = ROOT / "videos" / "star-seed-2"
TAKE = "d2"
GREEN = (120, 220, 90)
SKY = (150, 200, 255)
WHITE = (250, 250, 255)
COPPER = (232, 132, 84)
REDC = (240, 96, 76)
PINK = (246, 176, 210)
WATER = (120, 200, 255)

D = json.loads((VID / "raw" / f"{TAKE}_marks.json").read_text(encoding="utf-8"))
M = {name: int(f) for name, f, *_ in D["marks"]}
VOF = {k: int(f) for k, f in D.get("vo", [])}
K = E.K
SF = E.SFPS
# Кадр записи, на котором из песка вылезает Пых (Пух — через 0,6 с).
EMERGE = VOF["n01"] + int(round(S2.EMERGE * SF))

# Кадры записи, на которых Мак и Роза падают в реку Мурлуги (всплески и рапид).
SPLASH = (M["всплеск"] + 75, M["всплеск"] + 86)

# Слова внутри реплик (секунды от начала файла голоса).
WORD = {"n03": {"air": 3.3}, "c03": {"water": 2.4, "float": 4.6}, "n02": {"name": 2.9}}

SPEAKER = {"yt_hook": "puh", "h01": "pyh", "h02": "puh", "p01": "pyh", "p02": "puh"}
for _k in VOF:
    SPEAKER.setdefault(_k, {"n": "nar", "z": "zel", "c": "watch", "m": "mak", "r": "roza", "w": "choir"}.get(_k[0], "pyh"))


def drift(a, b, z0=1.0, z1=1.06, x=640, y0=360, y1=355):
    """Спокойный наезд на весь план: у режиссёра камера уже в движении, монтаж только дышит."""
    return [K(a, z0, x, y0), K(b, z1, x, y1)]


def chapters(mode):
    m, v = M, VOF
    ch = [
        # Кот летит мимо, пыхтуны вылезают в том же кадре: кот — у верхнего края, наезд не нужен.
        {"key": "return", "title": "ВОЗВРАЩЕНИЕ", "sub": "Радужный кот летит домой", "music": "return", "clips": [
            {"a": m["старт"] + 2, "b": m["смотритель"], "cam": drift(m["старт"] + 2, m["смотритель"], 1.0, 1.03)}]},
        {"key": "watcher", "title": "БАШНЯ", "sub": "оттуда всё видно в подзорную трубу", "music": "puffers", "clips": [
            {"a": m["смотритель"], "b": m["труба"], "cam": drift(m["смотритель"], m["труба"], 1.0, 1.05, 620, 350, 340)},
            # Круг трубы — поверх кадра записи: монтажная камера стоит.
            {"a": m["труба"], "b": m["труба_конец"], "cam": [K(m["труба"], 1.0, 640, 360)]},
            {"a": m["труба_конец"], "b": m["ползут"], "cam": drift(m["труба_конец"], m["ползут"], 1.04, 1.12, 600, 330, 320)}]},
        {"key": "distend", "title": "НАДУЙСЯ!", "sub": "воздух возвращает форму", "music": "distend", "clips": [
            {"a": m["ползут"], "b": m["приказ"], "cam": [
                K(m["ползут"], 1.0, 640, 380), K(m["надуйся"], 1.15, 640, 400), K(m["надуйся"] + 110, 1.28, 640, 380),
                K(m["приказ"], 1.12, 640, 370)],
             "shake": [(v["p02"] + 6, v["p02"] + 30, 5.0)]}]},
        {"key": "decree", "title": "ПРИКАЗ СМОТРИТЕЛЯ", "sub": "пыхтунам — под землю, надувашкам — в путь",
         "music": "decree", "clips": [
            {"a": m["приказ"], "b": m["нырок"], "cam": drift(m["приказ"], m["нырок"], 1.0, 1.1, 600, 335, 325)},
            {"a": m["нырок"], "b": m["указ"], "cam": [
                K(m["нырок"], 1.0, 640, 390), K(v["m01"], 1.06, 640, 380), K(m["указ"], 1.14, 650, 370)]},
            {"a": m["указ"], "b": m["колесо"], "cam": drift(m["указ"], m["колесо"], 1.0, 1.1, 640, 345, 335)}]},
        {"key": "wheel", "title": "КРУТИ КОЛЕСО", "sub": "белые котики дарят воду", "music": "wheel", "clips": [
            {"a": m["колесо"], "b": m["потоп"], "cam": [
                K(m["колесо"], 1.0, 640, 360), K(v["w01"], 1.08, 640, 345), K(v["w03"] + 50, 1.16, 640, 335),
                K(m["гейзер"] - 20, 1.0, 640, 360), K(m["потоп"], 1.06, 640, 330)],
             "shake": [(v["w01"], v["w03"] + 56, 3.5), (m["гейзер"], m["гейзер"] + 40, 7.0)]}]},
        {"key": "flood", "title": "БОЛЬШАЯ ВОДА", "sub": "надутое не тонет", "music": "flood", "clips": [
            {"a": m["потоп"], "b": m["мурлуга"], "cam": [
                K(m["потоп"], 1.0, 640, 360), K(v["n03"] + 100, 1.06, 640, 385), K(m["подъём"], 1.08, 640, 380),
                K(m["мурлуга"], 1.12, 640, 330)]}]},
        {"key": "murluga", "title": "ЗВЕЗДА МУРЛУГА", "sub": "зелёные луга и река", "music": "murluga", "clips": [
            # Небесные ворота и падение в реку; рапид — на всплеске.
            {"a": m["мурлуга"], "b": m["река"], "speed": [(SPLASH[0] - 8, SPLASH[1] + 10, 0.5)], "cam": [
                K(m["мурлуга"], 1.0, 640, 340), K(m["всплеск"], 1.05, 640, 335), K(m["река"], 1.04, 640, 380)]},
            # Река несёт надувашек: камера режиссёра идёт рядом, монтаж только чуть наезжает.
            {"a": m["река"], "b": m["островок"], "cam": drift(m["река"], m["островок"], 1.04, 1.1, 660, 380, 385)},
            {"a": m["островок"], "b": m["эпилог"], "cam": [
                K(m["островок"], 1.06, 620, 380), K(v["z01"] + 60, 1.16, 560, 385), K(m["эпилог"], 1.12, 520, 390)]}]},
        {"key": "epilogue", "title": "ДРУГАЯ СКАЗКА", "sub": "а пыхтуны смотрят из песка", "music": "epilogue", "clips": [
            {"a": m["эпилог"], "b": m["конец"], "cam": [
                K(m["эпилог"], 1.0, 640, 360), K(v["n05"] + 150, 1.05, 660, 360), K(m["конец"], 1.12, 680, 355)]}]},
    ]
    if mode != "youtube":
        ch[0]["clips"][0]["a"] = v["n01"] - 4
        ch[0]["clips"][0]["cam"][0] = K(v["n01"] - 4, 1.0, 640, 360)
    return ch


HOOK_A = VOF["p02"] + 12
HOOK = {"a": HOOK_A, "b": HOOK_A + 114,
        "cam": [K(HOOK_A, 1.25, 640, 390), K(HOOK_A + 50, 1.5, 640, 370), K(HOOK_A + 114, 1.7, 640, 350)],
        "shake": [(HOOK_A, HOOK_A + 26, 6.0)]}


# ------------------------------------------------------------------ СОБЫТИЯ

def star2_events(tl, at, add, sfx, chs):
    add(at("n01", off=0.3), 3.4, "callout", text="РАДУЖНЫЙ КОТ · ДУХ МУРЛИТА", color=(111, 245, 224), row=0, icon=None)
    t = E.out_time(tl, EMERGE)
    if t is not None:
        add(max(t + 0.5, (at("n01", off=3.9) or 0.0)), 3.0, "callout", text="ПЫХ И ПУХ · ПЫХТУНЫ", color=WHITE, row=0,
            icon=None)
        sfx.append((t, "pop", {"f0": 520}))
        sfx.append((t + 0.6, "pop", {"f0": 600}))
    add(at("n02", "name", -0.1), 3.0, "callout", text="МЕДНЫЙ СМОТРИТЕЛЬ", color=COPPER, row=0, icon=None)
    tp = E.out_time(tl, M["труба"] + 4)
    if tp is not None:
        add(tp, 2.2, "callout", text="МАК И РОЗА · СДУЛИСЬ", color=PINK, row=0, icon=None)
    add(at("p02", off=0.0), 2.0, "shout", lines=["НАДУЙСЯ!"], y=0.12)
    tb = E.out_time(tl, M["надуйся"] + 150)
    if tb is not None:
        add(tb, 3.0, "callout", text="ВОЗДУХ ВНУТРИ — И ОНИ ВСТАЛИ", color=E.YEL, row=0, icon=None)
    add(at("c02", off=2.8), 2.8, "callout", text="ПАРК ПАРА — В СЛЕДУЮЩЕЙ СКАЗКЕ", color=SKY, row=0, icon=None)
    add(at("c03", "water", -0.05), 2.6, "callout", text="ТЕПЕРЬ ЗДЕСЬ БУДЕТ ВОДА", color=WATER, row=1, icon=None)
    add(at("c03", "float", -0.05), 2.4, "callout", text="ПЛЫВИТЕ НА МУРЛУГУ!", color=E.YEL, row=0, icon=None)
    add(at("w01", off=0.0), 1.9, "shout", lines=["КРУТИ КОЛЕСО —", "ДАРИ ВОДУ!"], y=0.1, line_delay=0.8, small=True)
    add(at("w03", off=0.9), 1.3, "stretch", text="ДАРИ ВОДУ!")
    tg = E.out_time(tl, M["гейзер"])
    if tg is not None:
        add(tg, 0.8, "flash")
        for k, note in enumerate((62, 65, 69, 74)):
            sfx.append((tg + 0.05 + k * 0.09, "count", {"m": note}))
        add(tg + 0.9, 2.2, "callout", text="ГЕЙЗЕР!", color=WATER, row=0, icon=None)
    add(at("n03", "air", -0.1), 3.6, "callout", text="НАДУТОЕ НЕ ТОНЕТ: ВОЗДУХ ЛЕГЧЕ ВОДЫ", color=E.YEL, row=0, icon=None)
    tm = E.out_time(tl, M["мурлуга"] + 60)
    if tm is not None:
        add(tm, 3.2, "callout", text="НЕБЕСНЫЕ ВОРОТА МУРЛУГИ", color=(140, 235, 225), row=0, icon=None)
        sfx.append((tm, "ding", {}))
    add(at("n06", off=1.6), 3.0, "callout", text="ДОМИКИ НА НОЖКАХ", color=(190, 180, 250), row=0, icon=None)
    add(at("z01", off=0.2), 3.0, "callout", text="ЗЕЛЁНЧИК ДОМА", color=GREEN, row=0, icon=None)
    add(at("n05", off=6.0), 3.6, "callout", text="ПЫХТУНЫ СМОТРЯТ…", color=WHITE, row=0, icon=None)


def extra_audio(tl, fx, sr):
    """Звуки воздуха и воды по меткам дубля: надувание, пыхи, гейзер, потоп, всплеск."""
    def put(frame, sig, off=0.0):
        t = E.out_time(tl, frame)
        if t is not None:
            SC2.add(fx, sig, t + off)
    put(M["надуйся"], SC2.sfx_inflate(3.6, 0.5), 0.3)
    for k in range(5):
        put(M["надуйся"] + k * 22, SC2.sfx_puff(0.32, 47 + k))
    SC2.add(fx, SC2.sfx_inflate(3.2, 0.45), 0.2)          # крючок — то же надувание
    put(EMERGE, SC2.sfx_puff(0.3, 51), 0.1)
    put(EMERGE + 18, SC2.sfx_puff(0.3, 52), 0.1)
    put(M["нырок"] + 24, SC2.sfx_puff(0.3, 53), 0.1)
    put(M["нырок"] + 36, SC2.sfx_puff(0.3, 55), 0.1)
    put(M["гейзер"], SC2.sfx_water(3.2, 0.5, 41))
    put(M["гейзер"], SC2.sfx_splash(0.7, 43))
    put(M["потоп"], SC2.sfx_water(9.5, 0.55, 45), 0.3)
    put(M["подъём"], SC2.sfx_water(8.0, 0.5, 61))
    put(M["мурлуга"], SC2.sfx_water(12.0, 0.32, 67), 0.4)
    put(SPLASH[0], SC2.sfx_splash(0.75, 71))
    put(SPLASH[1], SC2.sfx_splash(0.6, 73))
    put(M["река"], SC2.sfx_water(9.0, 0.3, 77))


def ev_flash(self, img, lt, dur, p, cam, rect):
    """Белая вспышка: гейзер ударил."""
    x0, y0, rw, rh = rect
    a = max(0.0, 1.0 - lt / dur) ** 2
    if a > 0:
        ImageDraw.Draw(img, "RGBA").rectangle((x0, y0, x0 + rw, y0 + rh), fill=(235, 248, 255, int(170 * a)))


_SCOPE = {}


def scope_overlay(renderer, img, t, sg, j, cam, rect):
    """Круг подзорной трубы: что Смотритель видит издалека. Ровно по кадрам записи — от склейки
    до склейки, без наплыва: это взгляд, а не переход."""
    if sg.kind != "raw" or not (M["труба"] <= sg.src[j] < M["труба_конец"]):
        return
    x0, y0, rw, rh = (int(v) for v in rect)
    if _SCOPE.get("size") != (rw, rh):
        # Чёрная маска с мягким круглым окном и медным ободком трубы.
        hole = Image.new("L", (rw, rh), 255)
        r = int(min(rw, rh) * 0.45)
        cx, cy = rw // 2, rh // 2
        ImageDraw.Draw(hole).ellipse((cx - r, cy - r, cx + r, cy + r), fill=0)
        hole = hole.filter(ImageFilter.GaussianBlur(5))
        ring = Image.new("RGBA", (rw, rh), (0, 0, 0, 0))
        ImageDraw.Draw(ring).ellipse((cx - r - 7, cy - r - 7, cx + r + 7, cy + r + 7), outline=(140, 82, 58, 255), width=9)
        _SCOPE.update(size=(rw, rh), hole=hole, ring=ring, black=Image.new("RGB", (rw, rh), (8, 6, 12)))
    img.paste(_SCOPE["black"], (x0, y0), _SCOPE["hole"])
    img.paste(_SCOPE["ring"], (x0, y0), _SCOPE["ring"])


def dust_motes(self):
    """Частицы переднего плана: не снег, а песчинки на ветру — тёплые, летят вбок."""
    import numpy as np
    rng = np.random.default_rng(11)
    out = []
    for k in range(14):
        r = rng.uniform(4, 15)
        im = Image.new("RGBA", (int(r * 4), int(r * 4)), (0, 0, 0, 0))
        col = (255, int(rng.uniform(222, 244)), int(rng.uniform(176, 214)))
        ImageDraw.Draw(im).ellipse((r, r, 3 * r, 3 * r), fill=col + (int(rng.uniform(60, 125)),))
        im = im.filter(ImageFilter.GaussianBlur(r * 0.45))
        out.append({"im": im, "x": rng.uniform(0, 1), "y": rng.uniform(0, 1), "vx": rng.uniform(0.025, 0.06),
                    "vy": rng.uniform(-0.008, 0.012), "depth": 1.2 + r / 10.0, "ph": rng.uniform(0, 6.28)})
    return out


HEADROOM = 0.91     # −0,8 дБ к общей громкости
_engine_audio = E.audio


def audio_with_headroom(tl, out_wav):
    """Звук движка с запасом по пику: у этого ролика (хор, вода) истинный пик после AAC выходил на
    −0,5 dBTP — выше порога −1 (tools/video/verify_export.py). С запасом: −14,3 LUFS, −1,6 dBTP."""
    import numpy as np
    from scipy.io import wavfile
    _engine_audio(tl, out_wav)
    rate, pcm = wavfile.read(str(out_wav))
    wavfile.write(str(out_wav), rate, np.round(pcm.astype(np.float32) * HEADROOM).astype(np.int16))


def make_echo():
    """Голос Смотрителя — с эхом (как у Радужного кота в первой части): cNN_echo.mp3."""
    for key in ("c01", "c02", "c03"):
        src = VID / "voice" / f"{key}.mp3"
        out = VID / "voice" / f"{key}_echo.mp3"
        if out.exists() and out.stat().st_mtime >= src.stat().st_mtime:
            continue
        subprocess.run([str(E.FF), "-y", "-v", "error", "-i", str(src), "-af",
                        "aresample=48000,aecho=0.85:0.75:70|140:0.28|0.16,volume=1.1", "-b:a", "160k", str(out)], check=True)


# ------------------------------------------------------------------ НАСТРОЙКА

def setup():
    make_echo()
    E.VID = VID
    E.RAW = VID / "raw" / f"{TAKE}.avi"
    E.OUT = VID / "motion"
    E.MARKS = D
    E.VO = dict(VOF)
    E.SPEAKER = SPEAKER
    E.WORD = WORD
    E.CHAPTERS = chapters("youtube")
    E.SHORTS = chapters("shorts")
    E.HOOK = HOOK
    E.OUTRO_LEN = 10.0
    E.LINES = lambda: S2.LINES
    E.TRACK = None
    E.PROJECT = "star_seed_2_motion"
    E.SHORTS_NAME = "star_seed_2_shorts_v"
    E.CLOCK_LABEL = None
    E.NAMES = {"nar": ("РАССКАЗЧИЦА", SKY), "zel": ("ЗЕЛЁНЧИК", GREEN), "watch": ("СМОТРИТЕЛЬ", COPPER),
               "pyh": ("ПЫХ", WHITE), "puh": ("ПУХ", (200, 170, 235)), "mak": ("МАК", REDC), "roza": ("РОЗА", PINK),
               "choir": ("БЕЛЫЕ КОТИКИ", E.LILAC)}
    E.GAME_VOL = {"hook": 0.6}
    E.GAME_VOL_DEFAULT = 0.55
    E.HOOK_TEXT = ["НАДУЙСЯ!"]
    E.HOOK_SHOUT_AT = 0.35
    E.HOOK_SAY = "Надуйся!"
    E.OUTRO_Q = "ПОНРАВИЛАСЬ СКАЗКА?"
    E.OUTRO_SAY = S2.EXTRA_LINES["yt_outro"][1]
    E.OUTRO_CATS = ("zel_stand", "zel_jump")     # Тима и Кира в этой серии нет
    E.OUTRO_TIMES = (2.6, 3.5, 4.6)
    E.PROJECT_EVENTS = star2_events
    E.PROJECT_OVERLAY = scope_overlay
    E.EXTRA_AUDIO = extra_audio
    E.SC = SC2                       # своя музыка: 80 уд/мин
    E.SNAP_FR = 45                   # доля 0,75 с — 45 кадров: главы режутся по долям
    E.voice_file = lambda key: VID / "voice" / (f"{key}_echo.mp3" if key[0] == "c" else f"{key}.mp3")
    E.Renderer.ev_flash = ev_flash
    E.Renderer._flakes = dust_motes
    E.audio = audio_with_headroom


if __name__ == "__main__":
    setup()
    E.main()
