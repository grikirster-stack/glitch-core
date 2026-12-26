"""Монтаж шортсов «Звёздное зёрнышко»: запись, подписи и звук → готовые вертикальные ролики для YouTube Shorts.

    python3 tools/video/star_shorts_motion.py stills paw 0.5 6.2 …   # кадры для проверки: .work/star-shorts/stills/
    python3 tools/video/star_shorts_motion.py make paw               # ролик, субтитры, обложка, описание, лист кадров, проверка
    python3 tools/video/star_shorts_motion.py make all
    python3 tools/video/star_shorts_motion.py paper all              # только обложка, описание и субтитры — без пересборки ролика
    python3 tools/video/star_shorts_motion.py docs all               # материалы для других агентов: docs/video_star_seed_shorts/<код>/
    python3 tools/video/star_shorts_motion.py overview all           # лист обложек: videos/star-seed-shorts/shorts_overview.jpg

Чистый контент: без заставки, логотипа и призывов. Крючок — с первого кадра, одна шутка, конец переходит в начало.
Запись — star_shorts_director.py (videos/star-seed-shorts/raw/), звук — star_shorts_score.py. Формат —
docs/video_instagram_shorts.md: 1080×1920, 60 кадров/с, как в записи; реплики вшиты подписями не длиннее двух строк
в рабочем поле x 90–900, y 240–1480 (справа и снизу — кнопки и подпись площадки).
"""
import io
import json
from pathlib import Path
import subprocess
import sys
import time

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402
import physics_env as ENV  # noqa: E402
import star3_film as F3  # noqa: E402
import star3_motion as M3  # noqa: E402
import star3_score as SC3  # noqa: E402
import star_shorts_director as SD  # noqa: E402
import star_shorts_score as SS  # noqa: E402
from star_shorts_lines import LINES, who  # noqa: E402

FPS = SD.FPS
W, H = 1080, 1920
DOCS = SD.ROOT / "docs" / "video_star_seed_shorts"
LEFT, RIGHT = 90, 900                         # рабочее поле по ширине: правее — кнопки площадки
CX = (LEFT + RIGHT) / 2
SIZE, ONE_LINE, SMALLEST = 76, 64, 60         # кегль подписи; до ONE_LINE — лучше мельче, чем две строки
PILL_Y, TEXT_Y, LINE_STEP = 1290, 1378, 92    # одна строка; у двух всё поднимается на LINE_STEP
STILLS = SD.WORK / "stills"

# Ролик: название, описание, кадр обложки (секунда), фраза обложки и высота её первой строки.
ABOUT = {
    "paw": ("Кто кого дрессирует?",
            "Зелёнчик учит лапу из воды команде «Дай лапу!». Учится она быстро. Даже слишком.",
            12.8, ("Кто кого", "дрессирует?"), 470),
    "odd": ("Найди, кто тут не кот",
            "Синие лица на стене поют песенку. Все мяукают. Ну, почти все.",
            0.02, ("Найди,", "кто не кот"), 290),
    "sage": ("Спросил мудреца о смысле жизни",
             "Зелёнчик пришёл к Мудрецу с главным вопросом. Кресло медленно поворачивается…",
             6.3, ("В чём смысл", "жизни?"), 470),
    "race": ("Гонка летающих кресел",
             "Гость и Мудрец летят наперегонки к самому небу. Наверху кое-кто спит.",
             4.0, ("Гонка", "кресел"), 470),
    "name": ("Мир, где у вещей нет имён",
             "Гость называет вещи — и они появляются. А потом встречает того, у кого имени нет.",
             5.6, ("Мир", "без имён"), 470),
    "seed": ("Посадил звезду",
             "Зелёнчик посадил зёрнышко и ждёт. Не растёт… Или растёт, просто не там, куда он смотрит.",
             10.2, ("Посадил", "звезду"), 360),
    # По первой части — Вечные норы и каменный Мурлит, по второй — пустыня, колесо и медный Смотритель.
    "wake": ("Как разбудить каменного кота",
             "Зёрнышко зажигает глаза Мурлита, но он просит ещё пять минуточек. Будить кота надо по-кошачьи.",
             3.95, ("Ещё пять", "минуточек…"), 290),
    "dot": ("Красная точка работает всегда",
            "Тим просит положить зёрнышко в нишу. Зелёнчик не торопится. Но у Кира есть осколок красного кристалла.",
            4.6, ("Красная", "точка"), 290),
    "wheel": ("Без рыбки не крутим",
              "Белые котики крутят колесо и дарят пустыне воду. Но у старшего на колесе есть одно условие.",
              4.3, ("Без рыбки", "не крутим"), 290),
    "scope": ("Смотритель ищет пыхтунов",
              "Медный Смотритель высматривает пыхтунов в подзорную трубу за дальними барханами. А они совсем рядом.",
              5.2, ("Где же", "вы?"), 290),
}
HASHTAGS = "#МурГлитч #Shorts"

# Подписи: кто говорит вместо имени из записи, какой текст, какие реплики без подписи.
FACES = who("odd_man")
PILL = {"name_g5": ("Никто", "#C4B0FF")}
TEXT = {("race", key): "Мяу!" for key in SS.SINGERS}
QUIET = {"odd": {"odd_woof"}}                 # вместо подписи — «ГАВ!» у самой морды

# «Один из них не кот»: заголовок до первого «гав», затем надписи-звуки у собачьей морды.
BARK = SD.SONG_AT + SD.SONG[-1][0] * SD.UNIT
ENCORE_BARKS = [SD.ENCORE_AT + beat * SD.UNIT for n, (beat, _step, _cell) in enumerate(SD.SONG)
                if n % 2 == 1 and SD.ENCORE_AT + beat * SD.UNIT <= 12.0]
EXTRA = {"odd": [(8.0, 8.42, *FACES, "Мяу!")]}            # приняли: «МЯУ!» всей стеной
TITLE = {"odd": ("ОДИН ИЗ НИХ\nНЕ КОТ", BARK - 0.02, 290)}
# Надпись-звук: (секунда, сколько держится, текст, x, y, кегль, наклон).
POPS = {"odd": [(BARK, 1.05, "ГАВ!", 540, 690, 132, 8)]
               + [(at, 0.34, "гав!", 752 + 18 * (-1) ** k, 574, 60, 10 * (-1) ** k) for k, at in enumerate(ENCORE_BARKS)]}
FLASH = {"name": [9.75]}                      # «Дай имя»: вспышка там, где двое меняются местами


# ------------------------------------------------------------------ ЗАПИСЬ
class Film:
    """Последняя целая запись ролика: кадры планов подряд, как их снял режиссёр."""

    def __init__(self, code):
        takes = sorted(SD.RAW.glob(f"{code}_*.json"), key=lambda path: int(path.stem.rsplit("_", 1)[1]))
        if not takes:
            raise SystemExit(f"{code}: нет записи — сначала star_shorts_director.py --short {code} --mode movie")
        marks = json.loads(takes[-1].read_text(encoding="utf-8"))
        self.path = takes[-1].with_suffix(".avi")
        self.reel = F3.Reel(self.path)
        self.frames = [marks["shots"][name]["start"] + k for name in marks["order"] for k in range(marks["shots"][name]["frames"])]

    def __len__(self):
        return len(self.frames)

    def picture(self, i):
        place = self.reel.pictures[self.frames[min(max(i, 0), len(self.frames) - 1)]]
        return Image.open(io.BytesIO(self.reel.block(place))).convert("RGB")


# ------------------------------------------------------------------ ПОДПИСИ
def captions(code):
    """Подписи ролика: [(с, по, кто, цвет, текст)]. Одну реплику хором — одной подписью; следующая сменяет прежнюю."""
    _shots, said, total = SS.script(code)
    rows = []
    for at, key, _actor in said:
        if key in QUIET.get(code, ()):
            continue
        name, color = PILL.get(key) or who(key)
        text = TEXT.get((code, key), LINES[key][2])
        end = at + ENV.duration(SD.VOICE / f"{key}.wav")
        if rows and abs(rows[-1][0] - at) < 0.05 and rows[-1][4] == text:
            rows[-1] = (rows[-1][0], max(rows[-1][1], end), *rows[-1][2:])
            continue
        rows.append((at, end, name, color, text))
    rows = sorted(rows + EXTRA.get(code, []))
    out = []
    for k, (a, b, name, color, text) in enumerate(rows):
        room = rows[k + 1][0] - 0.04 if k + 1 < len(rows) else total
        start = a - 0.04 if a > 0.14 else 0.0                     # первая реплика — уже на первом кадре: крючок
        out.append((start, min(max(b + 0.3, a + 0.8), room), name, color, text))
    return out


def fit(text, size=SIZE, room=RIGHT - LEFT):
    """Текст → строки и кегль: одна строка, если влезает хотя бы кеглем ONE_LINE; иначе две примерно поровну."""
    words = text.upper().split()
    width = lambda line, px: E.font("black", px).getlength(line) + 20          # с обводкой
    whole = " ".join(words)
    for px in range(size, min(size, ONE_LINE) - 1, -4):
        if width(whole, px) <= room:
            return [whole], px
    lines = [whole]
    for px in range(size, SMALLEST - 1, -4):
        if len(words) > 1:
            cut = min(range(1, len(words)), key=lambda k: max(width(" ".join(words[:k]), px), width(" ".join(words[k:]), px)))
            lines = [" ".join(words[:cut]), " ".join(words[cut:])]
            if max(width(line, px) for line in lines) <= room:
                return lines, px
    return lines, SMALLEST


def color_of(value):
    return tuple(int(value[k:k + 2], 16) for k in (1, 3, 5))


class Short:
    """Кадр готового ролика: запись, заголовок, надписи-звуки, подпись с табличкой, вспышка."""

    def __init__(self, code):
        self.code = code
        self.film = Film(code)
        _shots, _said, seconds = SS.script(code)
        self.total = len(self.film)
        if abs(self.total - round(seconds * FPS)) > 1:
            raise SystemExit(f"{code}: в записи {self.total} кадров, по сценарию {round(seconds * FPS)} — перезапишите ролик")
        self.rows = captions(code)

    def frame(self, i):
        img = self.film.picture(i)
        t = i / FPS
        self.title(img, t)
        self.pops(img, t)
        self.caption(img, t)
        return self.flash(img, t)

    def title(self, img, t):
        if self.code not in TITLE:
            return
        text, stop, y = TITLE[self.code]
        if t >= stop:
            return
        alpha = min(1.0, (stop - t) / 0.1)
        size = min(fit(line, 76, 720)[1] for line in text.split("\n"))
        for k, line in enumerate(text.split("\n")):
            E.place(img, E.text_img(line, "black", size, E.SNOWC, stroke=8, shadow=6), W / 2, y + 88 * k, alpha=alpha)

    def pops(self, img, t):
        for at, hold, text, x, y, size, tilt in POPS.get(self.code, ()):
            if not at - 0.02 <= t < at + hold:
                continue
            grow = 0.4 + 0.6 * E.ease_out_back((t - at + 0.02) / 0.14, 2.4)
            alpha = min(1.0, (at + hold - t) / 0.12)
            E.place(img, E.text_img(text, "black", size, E.SNOWC, stroke=max(6, size // 11), shadow=6), x, y,
                    scale=grow, rot=tilt, alpha=alpha)

    def caption(self, img, t):
        shown = [row for row in self.rows if row[0] <= t < row[1]]
        if not shown:
            return
        start, _stop, name, color, text = shown[-1]
        lines, size = fit(text)
        lift = LINE_STEP * (len(lines) - 1)
        grow = 1.0 if start <= 0 else 0.85 + 0.15 * E.ease_out_back((t - start) / 0.18, 1.6)
        for k, line in enumerate(lines):
            E.place(img, E.text_img(line, "black", size, E.SNOWC, stroke=8, shadow=6), CX, TEXT_Y - lift + LINE_STEP * k, scale=grow)
        if name:
            E.place(img, E.pill(name.upper(), "bahn", 36, E.INK, color_of(color), padx=18, pady=6), CX, PILL_Y - lift)

    def flash(self, img, t):
        light = 0.0
        for at in FLASH.get(self.code, ()):
            if at - 0.08 <= t < at:
                light = max(light, 0.85 * (t - at + 0.08) / 0.08)
            elif at <= t < at + 0.32:
                light = max(light, 0.85 * (1 - (t - at) / 0.32) ** 1.5)
        return Image.blend(img, Image.new("RGB", img.size, (255, 252, 240)), light) if light > 0.01 else img


# ------------------------------------------------------------------ ФАЙЛЫ
def render(short, audio, path):
    """Кадры → H.264 BT.709 (телевизионный диапазон), звук → AAC 48 кГц; moov в начале файла."""
    temp = path.with_suffix(".rendering.mp4")
    coder = subprocess.Popen(
        [str(ENV.FFMPEG), "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
         "-i", str(audio), "-map", "0:v", "-map", "1:a",
         "-vf", "scale=out_color_matrix=bt709:out_range=tv:flags=accurate_rnd+full_chroma_int,format=yuv420p",
         "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-colorspace", "bt709", "-color_primaries", "bt709",
         "-color_trc", "bt709", "-color_range", "tv", "-c:a", "aac", "-b:a", "192k", "-ar", "48000",
         "-movflags", "+faststart", str(temp)], stdin=subprocess.PIPE)
    began = time.time()
    for i in range(short.total):
        coder.stdin.write(short.frame(i).tobytes())
        if i % 240 == 239:
            print(f"{path.name}: {i + 1}/{short.total} кадров, {time.time() - began:.0f} с", flush=True)
    coder.stdin.close()
    if coder.wait():
        raise SystemExit(f"ffmpeg не записал {path}")
    temp.replace(path)


def subtitles(short, path):
    """Русские субтитры: только слова, без имён — как в пилоте."""
    rows = [(a, b, text) for a, b, _name, _color, text in short.rows]
    rows += [(at, at + hold, text.capitalize()) for at, hold, text, *_rest in POPS.get(short.code, ()) if text.isupper()]
    clock = lambda sec: f"{int(sec // 3600):02d}:{int(sec % 3600 // 60):02d}:{int(sec % 60):02d},{int(round(sec % 1 * 1000)) % 1000:03d}"
    out = [f"{k + 1}\n{clock(a)} --> {clock(b)}\n{text}\n" for k, (a, b, text) in enumerate(sorted(rows))]
    path.write_text("\n".join(out), encoding="utf-8")


def cover(short, path):
    """Обложка: кадр ролика и крупная фраза, как у пилота."""
    sec, phrase, y = ABOUT[short.code][2:]
    img = short.film.picture(round(sec * FPS))
    for k, line in enumerate(phrase):
        E.place(img, E.text_img(line, "black", 112, E.SNOWC, stroke=10, shadow=8), W / 2, y + 128 * k)
    img.save(path, quality=92)


def frame_sheet(movie, path, total, count=12, columns=6):
    """Лист кадров из готового файла (не из монтажа): видно, что действительно записалось."""
    picks = [round(k * (total - 1) / (count - 1)) for k in range(count)]
    select = "+".join(f"eq(n,{n})" for n in picks)
    tw, th = 270, 480
    raw = subprocess.run([str(ENV.FFMPEG), "-v", "error", "-i", str(movie), "-vf", f"select='{select}',scale={tw}:{th}",
                          "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
    frames = np.frombuffer(raw, np.uint8).reshape(-1, th, tw, 3)
    rows = (len(frames) + columns - 1) // columns
    sheet = Image.new("RGB", (columns * (tw + 8) + 8, rows * (th + 34) + 8), (255, 255, 255))
    pen = ImageDraw.Draw(sheet)
    for k, (n, picture) in enumerate(zip(picks, frames)):
        left, top = 8 + (k % columns) * (tw + 8), 8 + (k // columns) * (th + 34)
        sheet.paste(Image.fromarray(picture), (left, top + 26))
        pen.text((left + 2, top + 4), f"{n / FPS:5.2f} с", fill=(20, 20, 30), font=E.font("bahn", 20))
    sheet.save(path, quality=88)


def paper(short, folder):
    """Всё, кроме самого ролика: субтитры, обложка, описание для YouTube."""
    code = short.code
    subtitles(short, folder / f"{code}.ru.srt")
    cover(short, folder / "cover.jpg")
    title, about = ABOUT[code][:2]
    (folder / "youtube.txt").write_text(f"{title}\n\n{about}\n\n{HASHTAGS}\n", encoding="utf-8")


def materials(short, folder):
    """Для других агентов (в git): субтитры, описание и lines.json — планы, реплики и подписи с секундами."""
    code = short.code
    folder.mkdir(parents=True, exist_ok=True)
    subtitles(short, folder / f"{code}.ru.srt")
    title, about, sec, phrase, _y = ABOUT[code]
    (folder / "youtube.txt").write_text(f"{title}\n\n{about}\n\n{HASHTAGS}\n", encoding="utf-8")
    shots, said, total = SS.script(code)
    marks = [{"from": round(at, 3), "to": round(at + hold, 3), "text": text} for at, hold, text, *_rest in POPS.get(code, ())]
    if code in TITLE:
        marks.insert(0, {"from": 0.0, "to": round(TITLE[code][1], 3), "text": TITLE[code][0].replace("\n", " ")})
    book = {
        "code": code, "title": title, "about": about, "seconds": round(total, 3), "take": SD.SHORTS[code][0],
        "video": f"videos/star-seed-shorts/{code}/{code}.mp4",
        "cover": {"second": sec, "phrase": " ".join(phrase)},
        "shots": [{"name": shot["name"], "from": round(start, 3), "seconds": shot["sec"]} for start, shot in shots],
        # who — актёр, у которого шевелятся губы; у голоса без актёра (каменный Мурлит, хор, Смотритель) — имя с таблички.
        "voice": [{"at": round(at, 3), "key": key, "who": actor or (PILL.get(key) or who(key))[0], "voice": LINES[key][0],
                   "spoken": LINES[key][1]} for at, key, actor in said],
        "captions": [{"from": round(a, 3), "to": round(b, 3), "who": name, "text": text} for a, b, name, _color, text in short.rows],
        "marks": marks,
    }
    (folder / "lines.json").write_text(json.dumps(book, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def overview(codes, path, columns=3):
    """Лист обложек готовых роликов с кодом и длиной — для обзора и документации."""
    tw, th, pad, head = 300, 533, 16, 40
    rows = (len(codes) + columns - 1) // columns
    sheet = Image.new("RGB", (pad + columns * (tw + pad), pad + rows * (th + head + pad)), (22, 20, 32))
    pen = ImageDraw.Draw(sheet)
    for k, code in enumerate(codes):
        folder = SD.VID / code
        check = folder / "check.json"
        seconds = json.loads(check.read_text(encoding="utf-8"))[0]["facts"]["duration"] if check.exists() else None
        left, top = pad + (k % columns) * (tw + pad), pad + (k // columns) * (th + head + pad)
        label = f"{code} · {seconds:.1f} с" if seconds else code
        pen.text((left, top + 4), label, fill=(255, 231, 160), font=E.font("bahn", 26))
        sheet.paste(Image.open(folder / "cover.jpg").convert("RGB").resize((tw, th), Image.LANCZOS), (left, top + head))
    sheet.save(path, quality=88)


def make(code):
    short = Short(code)
    folder = SD.VID / code
    folder.mkdir(parents=True, exist_ok=True)
    seconds = short.total / FPS
    audio = SD.WORK / "sound" / f"{code}.wav"
    out, facts = SS.build(code, seconds)
    SC3.save(out, audio)
    movie = folder / f"{code}.mp4"
    render(short, audio, movie)
    paper(short, folder)
    frame_sheet(movie, folder / f"{code}_frames.jpg", short.total)
    check = subprocess.run([sys.executable, str(Path(__file__).with_name("verify_export.py")), str(movie), "--size", f"{W}x{H}",
                            "--fps", str(FPS), "--json", str(folder / "check.json")], capture_output=True, text=True)
    print(check.stdout.strip() or check.stderr.strip(), flush=True)
    print(f"{code}: {seconds:.2f} с, звук до кодирования {facts['lufs']:.1f} LUFS, пик {facts['true_peak']:.1f} dBTP → {movie}", flush=True)


def stills(code, seconds):
    short = Short(code)
    STILLS.mkdir(parents=True, exist_ok=True)
    for sec in seconds:
        path = STILLS / f"{code}_{sec:05.2f}.png"
        short.frame(round(sec * FPS)).save(path)
        print(path, flush=True)


def main(command, *rest):
    M3.setup()
    if command == "stills":
        stills(rest[0], [float(value) for value in rest[1:]])
    elif command == "make":
        for code in (list(SD.SHORTS) if rest == ("all",) else rest):
            make(code)
    elif command == "paper":
        for code in (list(SD.SHORTS) if rest == ("all",) else rest):
            paper(Short(code), SD.VID / code)
    elif command == "docs":
        for code in (list(SD.SHORTS) if rest == ("all",) else rest):
            materials(Short(code), DOCS / code)
            print(DOCS / code, flush=True)
    elif command == "overview":
        codes = list(SD.SHORTS) if rest == ("all",) else list(rest)
        overview(codes, SD.VID / "shorts_overview.jpg", columns=5 if len(codes) > 6 else 3)
        print(SD.VID / "shorts_overview.jpg", flush=True)
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(*(sys.argv[1:] or ["make", "all"]))
