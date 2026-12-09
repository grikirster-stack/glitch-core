"""Где в серии стоит кадр: неподвижные отрезки и реплики, под которыми они идут.

    python3 tools/video/still_map.py i13              # дубли, широкий и вертикальный, отрезки от трёх секунд
    python3 tools/video/still_map.py i13 3.5 --pack   # готовый ролик и Shorts; есть отрезки — код возврата 1

Мерка — ffmpeg freezedetect с порогом шума 0,003, как в verify_export.py. Он считает переменой то, что задело
около процента кадра: облачко, новое табло, длинный ярлык. Смену текста на месте, щелчок рычага и подсветку
одной клетки он не видит.

По дублю (videos/<серия>/<ключ>/<ключ>.mp4 и <ключ>_portrait.mp4) скрипт называет реплику или метку и секунду
от неё: времена берутся из edit.json монтажа. Готовый файл стоит чуть дольше дубля — сжатие сглаживает мелкие
перемены, — поэтому итог проверяют по пакету (--pack), а место ищут по дублю: в ролике перед дублем идут
крючок и заставка, в Shorts — только крючок.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402

NOISE = 0.003        # порог шума, как в verify_export.py


def freezes(video, seconds):
    """Неподвижные отрезки файла не короче seconds: [(начало, длина), …]; длина None — до конца файла."""
    run = subprocess.run([str(ENV.FFMPEG), "-hide_banner", "-i", str(video), "-vf",
                          f"freezedetect=n={NOISE}:d={seconds}", "-map", "0:v", "-f", "null", "-"],
                         capture_output=True, text=True)
    starts = [float(value) for value in re.findall(r"freeze_start: ([0-9.]+)", run.stderr)]
    lengths = [float(value) for value in re.findall(r"freeze_duration: ([0-9.]+)", run.stderr)]
    return [(start, lengths[index] if index < len(lengths) else None) for index, start in enumerate(starts)]


def named(points, second):
    """Ближайшая слева реплика или метка и сдвиг от неё."""
    last = ("начало", 0.0)
    for at, key in points:
        if at <= second + 0.001:
            last = (key, at)
    return f"{last[0]}+{second - last[1]:.1f}"


def report(title, video, seconds, points=None):
    if not video.is_file():
        print(f"== {title}: нет файла {video}")
        return 0
    found = freezes(video, seconds)
    print(f"== {title}, {ENV.duration(video):.1f} с")
    for start, length in found:
        end = start + (length or 0.0)
        span = f"{length:4.1f} с" if length is not None else "до конца"
        place = f"   {named(points, start)} … {named(points, end)}" if points else ""
        print(f"  {start:6.1f}–{end:6.1f}  {span}{place}")
    if not found:
        print("  нет")
    return len(found)


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description="Неподвижные отрезки серии и реплики, под которыми они идут.")
    parser.add_argument("episode")
    parser.add_argument("seconds", nargs="?", type=float, default=3.0)
    parser.add_argument("--pack", action="store_true", help="готовый ролик и Shorts вместо дублей")
    a = parser.parse_args()
    folder = ENV.video_dir(a.episode)
    if a.pack:
        count = sum(report(title, folder / "youtube" / f"{a.episode}_{name}.mp4", a.seconds)
                    for title, name in (("ролик", "youtube"), ("Shorts", "shorts")))
        sys.exit(1 if count else 0)
    for portrait in (False, True):
        edit = json.loads((folder / ("edit_portrait.json" if portrait else "edit.json")).read_text(encoding="utf-8"))
        points = sorted([(at, key) for key, at, _ in edit["voices"]]
                        + [(at, "«" + name + "»") for name, at in dict(edit["marks"]).items()])
        video = folder / (a.episode + ("_portrait.mp4" if portrait else ".mp4"))
        report("вертикальный дубль" if portrait else "широкий дубль", video, a.seconds, points)


if __name__ == "__main__":
    main()
