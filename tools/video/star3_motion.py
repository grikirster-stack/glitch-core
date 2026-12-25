"""Монтаж «Звёздного зёрнышка 3» (docs/video_star_seed_3.md): заголовки, подписи, звук и готовые файлы.

    python3 tools/video/star3_motion.py wide plan               # что за чем идёт
    python3 tools/video/star3_motion.py wide stills 10.5 34 …   # кадры для проверки: motion/stills/
    python3 tools/video/star3_motion.py wide audio
    python3 tools/video/star3_motion.py wide video --part 1/4   # …2/4, 3/4, 4/4 — параллельно
    python3 tools/video/star3_motion.py wide join               # куски и звук → mp4
    python3 tools/video/star3_motion.py wide srt                # русские субтитры и главы
    python3 tools/video/star3_motion.py wide cover

wide — YouTube: крючок, заставка канала, фильм, концовка. Движок и надписи — kosmo_motion.py, как в прошлых частях.
tall — Instagram: тот же фильм, снятый под вертикаль, реплики — подписями; без заставки и призыва.
Сам фильм (raw/film_*.mov) собирает star3_film.py, дорожки звука — star3_score.py.
"""
import functools
import math
from pathlib import Path
import re
import subprocess
import sys
import time
import urllib.request
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402
import physics_env as ENV  # noqa: E402
import star2_score as SC2  # noqa: E402
import star3_director as D3  # noqa: E402
import star3_film as F3  # noqa: E402
import star3_score as SC3  # noqa: E402
from star3_lines import CHOIR_WORDS, LINES, ROLES  # noqa: E402
import yt_art as ART  # noqa: E402

FPS = D3.FPS
OUT = D3.VID / "motion"
NAMES = {"wide": "star_seed_3_motion", "tall": "star_seed_3_instagram"}
SIZE = {"wide": (1920, 1080), "tall": (1080, 1920)}

PINK, BLUE, GREEN = (246, 176, 210), (127, 184, 255), (120, 220, 90)
GUEST, SAGE = (246, 235, 216), (255, 142, 122)

# Заголовки глав: план, секунда плана, заголовок, строчка под ним.
TITLES = (
    ("небо", 0.1, "ГОСТЬ И МУДРЕЦ", "зал под красным месяцем"),
    ("вихрь", 0.1, "ВИДЕНИЕ", "мир, которого ещё нет на картах"),
    ("хор", 0.0, "АДЕКВИТ", "приходит, если позвать хором"),
    ("островок", 0.1, "ЗВЕЗДА МУРЛУГА", "зелёные луга и река"),
    ("ворота", 1.5, "ЛУМИНАРА", "а что это — в следующей сказке"),
)
# Кто на экране: план, секунда плана, сколько секунд, подпись, цвет.
CALLOUTS = (
    ("раскройся", 0.35, 1.4, "ГОСТЬ", GUEST),
    ("соединись", 2.2, 2.7, "МУДРЕЦ", SAGE),
    ("тревожит", 0.2, 2.8, "СИНИЕ ЛИЦА", BLUE),
    ("холм", 0.35, 2.4, "ЗЕЛЁНЧИК", GREEN),
    ("помощь", 0.4, 3.0, "МАК И РОЗА", PINK),
    ("розовый", 0.45, 2.2, "А ЭТО КТО?..", PINK),
)
SHOUT = ["МЕНЯ ВПОЛНЕ", "ДОСТАТОЧНО!"]
SHOUT_WORDS = 0.86               # «достаточно» звучит через столько секунд после «меня»

# Медленный наезд: план → во сколько раз он крупнее к концу. Остальные планы ведёт камера режиссёра.
PUSH = {"раскройся": 1.03, "тревожит": 1.04, "звезда": 1.03, "миры": 1.02, "тише": 1.03, "вихрь": 1.06, "огни": 1.06,
        "туннель": 1.06, "арки": 1.04, "листья": 1.04, "о чём": 1.04, "позовите": 1.05, "хор": 1.03, "стоп": 1.03,
        "островок": 1.03, "помощь": 1.03, "втроём": 1.04, "ступай": 1.04, "отправимся": 1.03}
STILL = 0.98                     # зум меньше единицы: движок отдаёт кадр как снят, пиксель в пиксель

SHARP = {"АДЕКВИТ": 0.25}        # под этим заголовком фон почти резкий: лица зовут его вслух
OUTRO = 10.0                     # концовка, с: место под конечную заставку YouTube
FADE = 45                        # вертикаль: столько кадров в конце догорает последний аккорд


# ------------------------------------------------------------------ НАСТРОЙКА
def font_file(windows, name, url):
    """Шрифт надписей: на Windows — системный, как в прошлых частях; иначе — похожий свободный (OFL) в .tools/fonts."""
    system = Path("C:/Windows/Fonts") / windows
    if system.is_file():
        return str(system)
    local = D3.ROOT / ".tools" / "fonts" / name
    if not local.is_file():
        local.parent.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(url, local)
    return str(local)


def setup():
    """Движок и монтажный лист «Космосклона» — под этот ролик."""
    E.FF, E.FP = ENV.FFMPEG, ENV.FFPROBE
    E.SW, E.SH = SIZE["wide"]
    E.SFPS = FPS
    E.SLOPE = E.SLOPE * 1.5                      # хлыст рассчитан на запись 1280×720
    E.Reader = functools.partial(E.Reader, w=E.SW, h=E.SH, fps=FPS)
    E.RAW = D3.RAW / "film_wide.mov"
    E.FONT_BLACK = ART.FONT_BLACK = ART.FONT_BOLD = font_file(
        "seguibl.ttf", "NotoSans-Black.ttf",
        "https://github.com/notofonts/notofonts.github.io/raw/main/fonts/NotoSans/hinted/ttf/NotoSans-Black.ttf")
    E.FONT_BAHN = font_file("bahnschrift.ttf", "NotoSans[wdth,wght].ttf",
                            "https://github.com/google/fonts/raw/main/ofl/notosans/NotoSans%5Bwdth%2Cwght%5D.ttf")
    E.CLOCK_LABEL = None
    E.OUTRO_LEN = OUTRO
    E.OUTRO_Q = "ПОНРАВИЛАСЬ СКАЗКА?"
    E.OUTRO_CATS = ("zel_stand", "zel_jump")
    E.OUTRO_TIMES = (2.6, 3.5, 4.6)
    E.Renderer._flakes = motes


def motes(_renderer):
    """Частицы переднего плана — тёплые пылинки, как во второй части."""
    rng = np.random.default_rng(11)
    out = []
    for _k in range(14):
        r = rng.uniform(4, 15)
        im = Image.new("RGBA", (int(r * 4), int(r * 4)), (0, 0, 0, 0))
        color = (255, int(rng.uniform(222, 244)), int(rng.uniform(176, 214)), int(rng.uniform(60, 125)))
        ImageDraw.Draw(im).ellipse((r, r, 3 * r, 3 * r), fill=color)
        out.append({"im": im.filter(ImageFilter.GaussianBlur(r * 0.45)), "x": rng.uniform(0, 1), "y": rng.uniform(0, 1),
                    "vx": rng.uniform(0.025, 0.06), "vy": rng.uniform(-0.008, 0.012), "depth": 1.2 + r / 10.0,
                    "ph": rng.uniform(0, 6.28)})
    return out


# ------------------------------------------------------------------ СЛОВА
SHORT = {"а", "и", "в", "на", "к", "не", "но", "что", "как", "где", "их", "им"}      # ими кусок не кончается


def pieces(text, limit):
    """Реплика → куски не длиннее limit букв: по знакам препинания; длинный кусок — пополам между словами."""
    out = []
    for sentence in re.findall(r"[^.!?…]+[.!?…]+", text):
        for k, clause in enumerate(re.findall(r"[^,.!?…]+[,.!?…]+", sentence)):
            clause = clause.strip()
            if out and len(out[-1]) + len(clause) < limit and (k > 0 or len(out[-1]) < 6):
                out[-1] += " " + clause
            else:
                out.append(clause)
    halves = []
    for piece in out:
        words = piece.split()
        if len(piece) > limit:
            cuts = [k for k in range(1, len(words)) if words[k - 1].lower() not in SHORT]
            cut = min(cuts, key=lambda k: abs(len(" ".join(words[:k])) - len(piece) / 2))
            halves += [" ".join(words[:cut]), " ".join(words[cut:])]
        else:
            halves.append(piece)
    return halves


def spoken(key, limit):
    """Куски реплики по времени голоса: [(начало, конец, текст)], с от начала записи.
    Длина куска — по числу букв, паузы в счёт не идут: на знаке препинания граница встаёт в ближайшую паузу."""
    sound = np.abs(SC3.load(D3.VOICE / f"{key}.wav"))
    hop = SC3.SR // 100
    loud = sound[:len(sound) // hop * hop].reshape(-1, hop).max(axis=1)
    voiced = loud > loud.max() * 0.04
    edges = np.flatnonzero(np.diff(np.concatenate([[0], voiced.astype(int), [0]])))
    runs = [list(run) for run in edges.reshape(-1, 2)]
    joined = [runs[0]]
    for a, b in runs[1:]:
        if a - joined[-1][1] < 12:
            joined[-1][1] = b                    # короче 0,12 с — не пауза, а глухая согласная
        else:
            joined.append([a, b])
    speech = np.zeros(len(loud))
    for a, b in joined:
        speech[a:b] = 1
    passed = np.cumsum(speech)
    texts = pieces(LINES[key][2], limit)
    letters = np.cumsum([len(text) for text in texts]) / sum(len(text) for text in texts)
    pauses = [(a, b) for (_a, a), (b, _b) in zip(joined, joined[1:])]
    starts, ends = [joined[0][0]], []
    for text, share in zip(texts[:-1], letters[:-1]):
        at = int(np.searchsorted(passed, share * passed[-1]))
        reach = {",": 45}.get(text[-1], 80)      # после точки пауза длиннее, и искать её можно дальше
        near = [gap for gap in pauses if text[-1] in ",.!?…" and abs(passed[gap[0]] - passed[at]) < reach]
        if near:
            a, b = min(near, key=lambda gap: abs(passed[gap[0]] - passed[at]) - (gap[1] - gap[0]) / 2)
            ends.append(a)
            starts.append(b)
        else:
            ends.append(at)
            starts.append(at)
    ends.append(joined[-1][1])
    return [(a / 100, b / 100, text) for a, b, text in zip(starts, ends, texts)]


def said(cue, limit):
    """Всё, что говорят в фильме: [(начало, конец, кто, цвет, текст)], с фильма."""
    rows = []
    for key, at in cue.voice.items():
        name, color = ROLES[key[0]]
        rows += [(at + a, at + b, name, color, text) for a, b, text in spoken(key, limit)]
    for word, sec in (("адеквит", 0.82), ("луминара", 1.3)):
        text = CHOIR_WORDS["adekvit" if word == "адеквит" else "luminara"].replace("...", "…")
        rows += [(at, at + sec, "Хор", ROLES["f"][1], text) for at in cue.noise[word]]
    return sorted(rows)


# ------------------------------------------------------------------ YOUTUBE: ТАЙМЛАЙН
def timeline(cue):
    """Ролик для движка: крючок, заставка, фильм план за планом, концовка."""
    frame = lambda sec: round(sec * FPS)
    line = frame(cue.voice["a01"])
    parts = [("hook", line - 7, frame(cue.noise["погасли"][0]) - 3)]       # крючок: реплика и поклон, пока экраны горят
    parts.append(("intro", 0, round(ENV.duration(E.BRAND / "kirborgg_intro.mp4") * FPS)))
    starts = [frame(at) for at in cue.shot.values()] + [frame(cue.total)]
    parts += list(zip(cue.shot, starts, starts[1:]))
    parts.append(("outro", 0, round(OUTRO * FPS)))
    E.HOOK = {"a": parts[0][1], "b": parts[0][2]}

    segs, at = [], 0
    for number, (name, a, b) in enumerate(parts):
        seg = E.Seg(name if name in ("intro", "outro") else "raw", b - a, part=name, i0=at, t0=at / FPS)
        seg.whip = np.zeros(seg.n)
        if seg.kind == "raw":
            push = PUSH.get(name)
            clip = {"cam": [E.K(a, 1.0 if push else STILL, E.SW / 2, E.SH / 2), E.K(b, push or STILL, E.SW / 2, E.SH / 2)]}
            seg.src = np.arange(a, b, dtype=float)
            seg.cx, seg.cy, seg.z = E.camera_arrays(clip, seg.src, 100 + number, 16 / 9)
        segs.append(seg)
        at += seg.n
    # Хлыст между частями ролика. Вихрь, вход в экран Адеквита и выход из него сняты камерой — там его нет.
    names = [seg.part for seg in segs]
    for name in ("intro", "небо", "рухнуло", "outro"):
        k = names.index(name)
        segs[k - 1].whip[-16:] = np.linspace(0, 1, 16) ** 3
        segs[k].whip[:16] = -np.linspace(1, 0, 16) ** 3

    film = segs[2].t0
    shot = {name: film + sec for name, sec in cue.shot.items()}
    events = [(shot[name] + sec, shot[name] + sec + 2.3, "title", {"title": title, "sub": sub, "dof": SHARP.get(title, 0.75)})
              for name, sec, title, sub in TITLES]
    events += [(shot[name] + sec, shot[name] + sec + length, "callout", {"text": text, "color": color, "row": 0, "icon": None})
               for name, sec, length, text, color in CALLOUTS]
    for start, stop in ((7 / FPS, (frame(cue.shot["поклон"]) - parts[0][1]) / FPS), (film + cue.voice["a01"], shot["поклон"])):
        events.append((start, stop, "shout", {"lines": SHOUT, "y": 0.79, "line_delay": SHOUT_WORDS}))
    return {"mode": "youtube", "segs": segs, "total_n": at, "events": sorted(events, key=lambda one: one[0]), "chapter_t": [],
            "film": film, "shot": shot}


# ------------------------------------------------------------------ INSTAGRAM: КАДР
class Tall:
    """Вертикаль: фильм кадр в кадр, внизу — кто и что говорит."""

    def __init__(self, cue):
        self.reader = E.Reader(D3.RAW / "film_tall.mov", w=1080, h=1920)
        self.film = round(cue.total * FPS)
        self.total = self.film + FADE
        self.rows = said(cue, 28)

    def frame(self, i):
        img = Image.fromarray(self.reader.get(min(i, self.film - 1))).copy()
        t = i / FPS
        self.name(img, t)
        self.caption(img, t)
        dark = (i - (self.film - 15)) / (self.total - 3 - (self.film - 15))
        if dark > 0:
            img = Image.blend(img, Image.new("RGB", img.size), min(1.0, dark))
        return img

    def name(self, img, t):
        """Название сказки — в первые секунды."""
        shown = min(E.ease_out((t - 0.2) / 0.4), 1 - E.ease_in((t - 2.7) / 0.4))
        for k, (text, size, color) in enumerate((("ЗВЁЗДНОЕ ЗЁРНЫШКО 3", 68, E.SNOWC), ("ГОСТЬ И МУДРЕЦ", 44, E.LILAC))):
            E.place(img, E.text_img(text, "black" if k == 0 else "bahn", size, color, stroke=8 - 3 * k, shadow=5),
                    img.width / 2, 300 + 84 * k - 20 * (1 - shown), alpha=shown)

    def caption(self, img, t):
        rows = [row for k, row in enumerate(self.rows)
                if row[0] - 0.04 <= t < min(row[1] + 0.3, self.rows[k + 1][0] - 0.04 if k + 1 < len(self.rows) else 1e9)]
        if not rows:
            return
        start, _stop, who, color, text = rows[-1]
        words = text.upper().split()
        width = lambda line: E.font("black", 76).getlength(line)
        lines = [" ".join(words)]
        if width(lines[0]) > img.width - 130:
            cut = min(range(1, len(words)), key=lambda k: max(width(" ".join(words[:k])), width(" ".join(words[k:]))))
            lines = [" ".join(words[:cut]), " ".join(words[cut:])]
        grow = 0.85 + 0.15 * E.ease_out_back((t - start + 0.04) / 0.18, 1.6)
        for k, line in enumerate(lines):
            E.place(img, E.text_img(line, "black", 76, E.SNOWC, stroke=8, shadow=6), img.width / 2, 1470 + 92 * k, scale=grow)
        tag = tuple(int(color[k:k + 2], 16) for k in (1, 3, 5))
        E.place(img, E.pill(who.upper(), "bahn", 34, E.INK, tag, padx=18, pady=6), img.width / 2, 1376)


# ------------------------------------------------------------------ ЗВУК
def soundtrack(view, cue):
    """Звук ролика целиком. Музыка, голоса и шумы фильма — дорожками, чтобы сводить их вместе с крючком и концовкой."""
    _cue, film = SC3.stems(view, tail=FADE / FPS)
    if view == "tall":
        out = SC3.mix(film, sorted((at, name) for name, at in cue.chapter.items()))
        return out * np.clip((len(out) - np.arange(len(out))) / (0.6 * SC3.SR), 0, 1)[:, None]
    line = timeline(cue)
    hook, intro, *_film, outro = line["segs"]
    size = round(line["total_n"] / FPS * SC3.SR)
    parts = {name: np.zeros((size, 2)) for name in film}
    for name, sig in film.items():
        SC3.put(parts[name], sig, line["film"])
    a, b = (round(v / FPS * SC3.SR) for v in (hook.src[0], hook.src[-1] + 1))
    for name in ("voice", "fx"):
        SC3.put(parts[name], SC3.edges(film[name][a:b], 0.01, 0.25), 0)
    SC3.put(parts["music"], SC2.section("hook", hook.n / FPS), 0)
    brand = E.load_audio(E.BRAND / "kirborgg_intro.mp4", sr=SC3.SR, t=intro.n / FPS)
    SC3.put(parts["fx"], brand.astype(float), intro.t0, 0.48)
    SC3.put(parts["music"], SC3.edges(SC2.section("outro", OUTRO), 0.02, 0.9), outro.t0)
    SC3.put(parts["voice"], SC3.speech("yt_outro"), outro.t0 + 0.45)
    for at, up in ((intro.t0, False), (line["film"], True), (line["shot"]["рухнуло"], False)):
        SC3.put(parts["fx"], SC2.sfx_whoosh(0.55, up=up, vol=0.45), at - 0.3)
    for start, _stop, kind, about in line["events"]:
        if kind == "title" and about["title"] != "ВИДЕНИЕ":              # в вихре — только вода и свист
            SC3.put(parts["fx"], SC2.sfx_pop(0.32, 820), start + 0.02)
    marks = [(0.0, "крючок"), (intro.t0, "заставка")] + [(line["film"] + at, name) for name, at in cue.chapter.items()]
    return SC3.mix(parts, marks + [(outro.t0, "концовка")])


# ------------------------------------------------------------------ ФАЙЛЫ
def painter(view, cue):
    """Кто рисует кадры ролика и сколько их."""
    if view == "tall":
        tall = Tall(cue)
        return tall, tall.total
    line = timeline(cue)
    return E.Renderer(line), line["total_n"]


def draw(artist, i):
    """Кадр i. Концовке нужен последний кадр фильма: с него её размытый фон."""
    if isinstance(artist, E.Renderer) and artist.last_main is None and i >= artist.tl["segs"][-1].i0:
        artist.frame(artist.tl["segs"][-1].i0 - 1)
    return artist.frame(i)


def render(view, artist, a, b, path):
    width, height = SIZE[view]
    coder = subprocess.Popen(
        [str(ENV.FFMPEG), "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height}", "-r", str(FPS), "-i", "-",
         "-vf", "scale=out_color_matrix=bt709:out_range=tv:flags=accurate_rnd+full_chroma_int,format=yuv420p",
         "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
         "-color_range", "tv", str(path)], stdin=subprocess.PIPE)
    began = time.time()
    for i in range(a, b):
        coder.stdin.write(draw(artist, i).tobytes())
        if (i - a) % 300 == 299:
            print(f"{path.name}: {i - a + 1}/{b - a} кадров, {time.time() - began:.0f} с", flush=True)
    coder.stdin.close()
    if coder.wait():
        raise SystemExit(f"ffmpeg не записал {path}")
    print(f"готово: {path}", flush=True)


def join(view):
    """Сверить все части с WAV до перезаписи MP4. Дубли остаются для повторной сборки."""
    parts = sorted(OUT.glob(f"{NAMES[view]}_part*.mp4"), key=lambda path: int(path.stem.rsplit("part", 1)[1]))
    if not parts or parts != [OUT / f"{NAMES[view]}_part{k}.mp4" for k in range(1, len(parts) + 1)]:
        raise SystemExit("Нет фрагментов или пропуск в нумерации")
    audio = OUT / f"{NAMES[view]}.wav"
    with wave.open(str(audio), "rb") as wav:
        frames = round(wav.getnframes() * FPS / wav.getframerate())
    for k, part in enumerate(parts):
        expected = frames * (k + 1) // len(parts) - frames * k // len(parts)
        actual = subprocess.check_output([str(ENV.FFPROBE), "-v", "error", "-select_streams", "v:0",
                                          "-show_entries", "stream=nb_frames", "-of", "csv=p=0", str(part)], text=True).strip()
        if actual != str(expected):
            raise SystemExit(f"{part.name}: кадров {actual}, ожидалось {expected}. Проверьте комплект фрагментов")
    listing = OUT / f"{NAMES[view]}_parts.txt"
    listing.write_text("".join(f"file '{path.name}'\n" for path in parts), encoding="utf-8")
    ready = OUT / f"{NAMES[view]}.mp4"
    temp = ready.with_suffix(".joining.mp4")
    gain = ["-af", "volume=-0.5dB"] if view == "wide" else []  # запас по пику в версии YouTube
    subprocess.run([str(ENV.FFMPEG), "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", str(listing), "-i", str(audio),
                    "-map", "0:v", "-map", "1:a", "-c:v", "copy", *gain, "-c:a", "aac", "-b:a", "192k", "-ar", "48000",
                    "-movflags", "+faststart", str(temp)], check=True)
    temp.replace(ready)
    listing.unlink()
    print(ready)


def subtitles(cue):
    """Русские субтитры YouTube: реплики и хор — ровно по голосу."""
    line = timeline(cue)
    outro = line["segs"][-1].t0
    name, color = ROLES["a"]
    rows = [(7 / FPS + a, 7 / FPS + b, name, color, text) for a, b, text in spoken("a01", 90)]
    rows += [(line["film"] + a, line["film"] + b, *rest) for a, b, *rest in said(cue, 90)]
    rows += [(outro + 0.45 + a, outro + 0.45 + b, "", "", text) for a, b, text in spoken("yt_outro", 90)]
    clock = lambda sec: f"{int(sec // 3600):02d}:{int(sec % 3600 // 60):02d}:{int(sec % 60):02d},{int(sec % 1 * 1000):03d}"
    out = []
    for k, (a, b, who, _color, text) in enumerate(rows):
        room = rows[k + 1][0] - 0.04 if k + 1 < len(rows) else line["total_n"] / FPS
        stop = min(max(b + 0.35, a + 1.0), room)                        # лица говорят внахлёст, подписи — по очереди
        out.append(f"{k + 1}\n{clock(a)} --> {clock(stop)}\n{who}{': ' if who else ''}{text}\n")
    path = OUT / f"{NAMES['wide']}.ru.srt"
    path.write_text("\n".join(out), encoding="utf-8")
    print(path)
    for name, at in [("крючок", 0.0)] + [(name, line["film"] + sec) for name, sec in cue.chapter.items()] + [("концовка", outro)]:
        print(f"{int(at // 60)}:{int(at % 60):02d} {name}")


def cover():
    """Обложка: Адеквит анфас — оба уровня лица и два включённых экрана (план «обложка»)."""
    frame = F3.Take("hall", "wide").picture("обложка", 28)
    path = OUT / "star_seed_3_cover.jpg"
    ART.thumbnail(frame, (960, 458), 1.2, SHOUT, str(path), lines_y=0.10, line_size=104)
    print(path)


def main(view, command, *rest):
    setup()
    OUT.mkdir(parents=True, exist_ok=True)
    cue = SC3.Cue(view)
    if command == "plan":
        line = timeline(cue)
        for seg in line["segs"]:
            print(f"{seg.t0:7.2f} {seg.n / FPS:6.2f} с  {seg.part}")
        for start, stop, kind, about in line["events"]:
            print(f"{start:7.2f}–{stop:.2f} {kind}: {about.get('title') or about.get('text') or ' '.join(about['lines'])}")
        print(f"всего {line['total_n'] / FPS:.2f} с")
    elif command == "audio":
        SC3.save(soundtrack(view, cue), OUT / f"{NAMES[view]}.wav")
    elif command == "stills":
        artist, _total = painter(view, cue)
        (OUT / "stills").mkdir(exist_ok=True)
        for sec in sorted(float(v) for v in rest):
            draw(artist, round(sec * FPS)).save(OUT / "stills" / f"{view}_{sec:07.2f}.png")
    elif command == "video":
        k, count = (int(v) for v in rest[rest.index("--part") + 1].split("/"))
        if not 1 <= k <= count:
            raise SystemExit("Требуется --part номер/всего, номера начинаются с 1")
        artist, total = painter(view, cue)
        render(view, artist, total * (k - 1) // count, total * k // count, OUT / f"{NAMES[view]}_part{k}.mp4")
    elif command == "join":
        join(view)
    elif command == "srt":
        subtitles(cue)
    elif command == "cover":
        cover()
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(*sys.argv[1:])
