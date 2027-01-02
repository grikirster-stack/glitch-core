"""Проверки прохождения «Кто стучит из-под земли?» (docs/video_rust_story.md).

    python3 tools/video/rust_story_check.py repeat               # сыграть все дубли вхолостую и сверить со снятыми
    python3 tools/video/rust_story_check.py repeat lake theater  # только эти
    python3 tools/video/rust_story_check.py heard wide           # слышна ли речь поверх музыки; нужен faster-whisper
    python3 tools/video/rust_story_check.py sheet wide           # раскадровка документа: docs/img/shots/rust_story.jpg

`repeat` отвечает, не разошлась ли игра с фильмом. Студия играет дубли на нынешнем коде, но не пишет их, а метки сверяет с
дневниками снятых. Перед ним соберите студию (rust_story_studio.py build) и вырастите миры (rust_story_worlds.py).
"""
from __future__ import annotations

import io
import json
import re
import subprocess
import sys
import traceback
from concurrent.futures import ThreadPoolExecutor
from difflib import SequenceMatcher
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rust_story_cut as C  # noqa: E402
import rust_story_film as F  # noqa: E402
import rust_story_lines as L  # noqa: E402
import rust_story_takes as T  # noqa: E402

CREW = 5                         # сколько дублей играть сразу
CLEAR = 0.7                      # похожесть речи на текст, ниже которой реплику стоит переслушать
EARS = 16000                     # отсчётов в секунду у распознавателя
# Раскадровка: файл, размер кадра, сколько в ряду, буквы, место под время и какой кадр главы показать — секунды от её начала.
SHOTS = T.ROOT / "docs/img/shots"
NOTE = 34
SHEETS = {
    "wide": (SHOTS / "rust_story.jpg", (480, 270), 3, 17, 60,
             (7.1, 24.4, 7.1, 36.9, 34.3, 16.8, 31.1, 22.5, 15.9, 87.6, 9.2, 28.9, 9.1, 15.1, 34.4, 19.0, 2.9, 4.0)),
    "tall": (SHOTS / "rust_story_tall.jpg", (240, 426), 6, 14, 42,
             (6.5, 5.4, 7.2, 5.8, 6.3, 4.6, 2.0, 8.9, 3.0, 14.9, 13.5, 2.0)),
}


# ------------------------------------------------------------------ ПОВТОР
class Rehearsal(T.Stage):
    """Дубль без плёнки: котик играет по-настоящему, а метки остаются в памяти."""

    HOME = "repeat"

    def __init__(self, name: str, **setup) -> None:
        self.marks: list[tuple[int, str]] = []
        self.rolling = False
        super().__init__(name, **setup)

    def roll(self) -> None:
        self.count = self.free = 0
        self.rolling = True

    def mark(self, words: str) -> None:
        if self.rolling:
            self.marks.append((self.count, words))


def filmed(name: str) -> list[tuple[int, str]]:
    """Метки снятого дубля: [(кадр, слова)]."""
    rows = [json.loads(line) for line in (T.RAW / f"{name}.jsonl").read_text(encoding="utf-8").splitlines()]
    return [(row["f"], row["mark"]) for row in rows if "mark" in row]


def rehearse(name: str) -> tuple[bool, str]:
    """Сыграть дубль и сказать, совпали ли метки со снятыми."""
    stage, trouble = T.fresh(name, Rehearsal), ""
    try:
        T.TAKES[name](stage)
    except Exception:  # дубль сорвался — это и есть ответ, остальные доигрывают
        trouble = "\n" + traceback.format_exc()[-600:]
    stage.close()
    was, now = filmed(name), stage.marks
    words_was, words_now = [words for _, words in was], [words for _, words in now]
    same = words_was == words_now and not trouble
    told = f"{name:12} {'совпал' if same else 'РАЗОШЁЛСЯ'}: меток {len(now)} из {len(was)}"
    if same:
        moved = [(words, there - here) for (here, words), (there, _) in zip(was, now) if there != here]
        told += f", сдвинуты {len(moved)}, первая — «{moved[0][0]}» на {moved[0][1]} кадров" if moved else ", кадр в кадр"
    if words_was != words_now:
        lost = [words for words in words_was if words not in words_now]
        extra = [words for words in words_now if words not in words_was]
        told += f"\n   пропали: {', '.join(lost) or 'нет'}\n   новые: {', '.join(extra) or 'нет'}"
    return same, told + trouble


def repeat(names: list[str]) -> bool:
    """Сыграть дубли вхолостую."""
    good = 0
    with ThreadPoolExecutor(CREW) as crew:
        for same, told in crew.map(rehearse, names):
            good += same
            print(told, flush=True)
    print(f"Повторились {good} из {len(names)}")
    return good == len(names)


# ------------------------------------------------------------------ РАЗБОРЧИВОСТЬ
def plain(words: str) -> str:
    """Только буквы, цифры и пробелы: знаки и «ё» распознаватель ставит по-своему."""
    return " ".join(re.sub(r"[^а-я0-9 ]", " ", words.lower().replace("ё", "е")).split())


def heard(name: str) -> None:
    """Распознать каждую реплику прямо из сведённого звука и сравнить с текстом."""
    from faster_whisper import WhisperModel

    done = subprocess.run(
        [F.ENV.FFMPEG, "-v", "error", "-i", str(F.PARTS / f"{name}.wav"), "-f", "f32le", "-ac", "1", "-ar", str(EARS), "-"],
        capture_output=True, check=True)
    sound = np.frombuffer(done.stdout, np.float32)
    model = WhisperModel("small", device="cpu", compute_type="int8", download_root=str(T.WORK / "asr"))
    rows = []
    for at, key in C.film(name).voices:
        begin, end = at / T.FPS - 0.12, (at + C.spoken(key)) / T.FPS + 0.25
        parts, _info = model.transcribe(sound[max(0, int(begin * EARS)):int(end * EARS)], language="ru", beam_size=5)
        got = " ".join(part.text.strip() for part in parts)
        want = (L.LINES.get(key) or L.CHOIR.get(key))[1]
        rows.append((SequenceMatcher(None, plain(want), plain(got)).ratio(), at / T.FPS, key, want, got))
    for alike, second, key, want, got in sorted(rows):
        if alike < CLEAR:
            print(f"{alike:.2f}  {second:6.1f} с  {key}: {want}\n{'':16}{got}")
    print(f"Реплик — {len(rows)}, средняя похожесть — {sum(row[0] for row in rows) / len(rows):.2f}")


# ------------------------------------------------------------------ РАСКАДРОВКА
def sheet(name: str) -> None:
    """По кадру готового фильма на главу, под каждым — время и название."""
    out, (wide, high), columns, letters, indent, frames = SHEETS[name]
    chapters = C.film(name).chapters
    rows = -(-len(chapters) // columns)
    page = Image.new("RGB", (columns * wide, rows * (high + NOTE)), (18, 16, 28))
    pen, font = ImageDraw.Draw(page), ImageFont.truetype(str(F.FONT), letters)
    for number, ((start, title), after) in enumerate(zip(chapters, frames, strict=True)):
        done = subprocess.run(
            [F.ENV.FFMPEG, "-v", "error", "-ss", str(start / T.FPS + after), "-i", str(T.FILM / F.FILES[name]), "-frames:v", "1",
             "-vf", f"scale={wide}:{high}:flags=lanczos", "-f", "image2pipe", "-vcodec", "png", "-"], capture_output=True, check=True)
        x, y = number % columns * wide, number // columns * (high + NOTE)
        page.paste(Image.open(io.BytesIO(done.stdout)).convert("RGB"), (x, y))
        second, middle = start // T.FPS, y + high + NOTE // 2
        pen.text((x + 12, middle), f"{second // 60}:{second % 60:02}", font=font, fill=(255, 214, 92), anchor="lm")
        pen.text((x + 12 + indent, middle), title, font=font, fill=(240, 236, 250), anchor="lm")
    page.save(out, quality=84, optimize=True, progressive=True)
    print(out, *page.size)


if __name__ == "__main__":
    match sys.argv[1:]:
        case ["repeat", *names]:
            sys.exit(0 if repeat(names or list(T.TAKES)) else 1)
        case ["heard", ("wide" | "tall") as film_name]:
            heard(film_name)
        case ["sheet", ("wide" | "tall") as film_name]:
            sheet(film_name)
        case _:
            sys.exit(__doc__)
