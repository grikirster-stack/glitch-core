"""Пути съёмки научно-популярных серий («Физика с котиками Мурры», «Информатика с котиками Мурры»,
«Робототехника с котиками») на любой машине.

Готовые режиссёры и монтаж (resort_director, resort_edit, youtube_pack) ждут Windows-сборки в
.tools/. Здесь пути подменяются при импорте: Godot — из переменной GODOT, .tools/godot или PATH;
ffmpeg — из .tools/ffmpeg или PATH; шрифт — первый найденный жирный с кириллицей.
"""
import os
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import resort_director as RD  # noqa: E402
import resort_edit as RE  # noqa: E402

ROOT = RD.ROOT


def _first(paths):
    for p in paths:
        if p and Path(p).is_file():
            return Path(p)
    return None


# Godot: переменная GODOT, .tools проекта, PATH, домашняя папка, C:/tools/godot (обычное место на Windows,
# когда .tools в рабочей копии нет — она не в репозитории).
GODOT = _first([os.environ.get("GODOT"), RD.GODOT, ROOT / ".tools/godot/godot", shutil.which("godot"),
                shutil.which("godot4"), Path.home() / "godot-4.7.2/godot",
                *sorted(Path("C:/tools/godot").glob("Godot_v*_console.exe"), reverse=True)])
FFMPEG = _first([RE.FFMPEG, ROOT / ".tools/ffmpeg/ffmpeg", shutil.which("ffmpeg")])
FFPROBE = _first([RE.FFMPEG.with_name("ffprobe.exe"), ROOT / ".tools/ffmpeg/ffprobe", shutil.which("ffprobe")])
FONT_BLACK = _first(["C:/Windows/Fonts/seguibl.ttf", os.environ.get("PHYSICS_FONT_BLACK"),
                     "/usr/share/fonts/truetype/noto/NotoSans-Black.ttf",
                     "/usr/share/fonts/truetype/roboto/unhinted/RobotoTTF/Roboto-Black.ttf",
                     "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"])
FONT_BOLD = _first(["C:/Windows/Fonts/segoeuib.ttf", os.environ.get("PHYSICS_FONT_BOLD"),
                    "/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf",
                    "/usr/share/fonts/truetype/ubuntu/Ubuntu-B.ttf",
                    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"])

if GODOT is None or FFMPEG is None or FFPROBE is None:
    raise SystemExit(f"Нет Godot или ffmpeg: GODOT={GODOT} FFMPEG={FFMPEG} FFPROBE={FFPROBE}. "
                     "Задайте переменную окружения GODOT (путь к Godot 4.7.2, консольная сборка) "
                     "или положите ffmpeg в PATH либо в .tools/ffmpeg.")

RD.GODOT = GODOT
RE.FFMPEG = FFMPEG
if not Path("C:/Windows/Fonts/segoeuib.ttf").is_file():
    RE.FONT = str(FONT_BOLD).replace(":", "\\:")


# Серии конвейера: папка в videos/ и .work/, плейлист по умолчанию и обещание в конце описания.
# Серия называет себя полем SERIES у класса (physics_episodes.py); без поля — физика.
SERIES = {
    "physics": {"playlist": "Физика с котиками: тепло", "next": "впереди новые опыты котиков Мурры!"},
    "informatics": {"playlist": "Информатика с котиками: числа и логика",
                    "next": "впереди новые серии о том, как думает компьютер!"},
    "robotics": {"playlist": "Робототехника с котиками",
                 "next": "впереди новые серии о том, как устроены роботы!"},
}


def series(key):
    """Имя серии ролика key; «recon» и незнакомые ключи — физика."""
    import physics_episodes as EP   # здесь, а не сверху: physics_episodes сам импортирует этот модуль
    name = getattr(EP.EPISODES.get(key), "SERIES", "physics")
    if name not in SERIES:
        raise SystemExit(f"Серия {key}: неизвестное SERIES = {name!r}; есть {sorted(SERIES)}")
    return name


def video_dir(key):
    """Папка ролика: videos/<серия>/<ключ>/ — дубли, голос, монтаж, пакет для YouTube."""
    return ROOT / "videos" / series(key) / key


def work_dir(key):
    """Рабочая папка съёмки (обмен файлами с игрой, профили героев): .work/<серия>/run/<ключ>/."""
    return ROOT / ".work" / series(key) / "run" / key


def hide_videos_from_godot():
    """В videos/ лежат десятки тысяч кадров монтажа. Пустой .gdignore говорит Godot их не импортировать:
    импорт проекта (godot --headless --path . --import) идёт секунды, а не десятки минут. Папка videos/
    в репозиторий не входит, поэтому файл кладёт съёмка."""
    folder = ROOT / "videos"
    folder.mkdir(exist_ok=True)
    marker = folder / ".gdignore"
    if not marker.exists():
        marker.write_text("", encoding="utf-8")


def duration(path):
    import subprocess
    out = subprocess.run([str(FFPROBE), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(path)], capture_output=True, text=True, check=True).stdout
    return float(out.strip())
