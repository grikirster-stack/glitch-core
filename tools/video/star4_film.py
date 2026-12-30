"""Сборка «Звёздного зёрнышка 4»: из дублей — один фильм без монтажа (сценарий — docs/video_star_seed_4.md).

    python3 tools/video/star4_film.py wide           # videos/star-seed-4/raw/film_wide.mov + film_wide.json
    python3 tools/video/star4_film.py tall           # то же для вертикали
    python3 tools/video/star4_film.py wide --stills папка кадр кадр …   # отдельные кадры фильма в png

Дубли сняты порознь по декорациям (tools/video/star4_director.py); здесь планы встают по порядку сценария, а
кадры MJPEG переносятся байт в байт. Сборщик — из третьей части (tools/video/star3_film.py): рисовать заново
здесь нечего, каждый план снят в игре целиком. Воспоминание — свой дубль, оно встаёт между «странником» и
«не вечны». Главы занимают целое число долей музыки (доля — 45 кадров, 80 уд/мин).
"""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import star3_film as F3  # noqa: E402
import star4_director as D4  # noqa: E402

D3 = D4.D3

# Планы фильма по порядку: дубль → его планы подряд.
STORY = (
    ("under", ("луг", "раскройтесь", "первый", "зал", "кого", "не меня", "а он", "бриндл", "дыхания", "больше", "отнеси", "нырок")),
    ("sea", ("туннель", "плывёт", "ниша", "услышаны", "вспышка", "хвост", "поднимись", "колодец", "белый зал")),
    ("tower", ("подол", "винтовая", "холм", "глаз", "снизу",
               "многоустый", "повторю", "возвестить", "на звёздах", "вечные норы", "не дозволяет", "колесо", "ждут", "шёпот")),
    ("burrows", ("сад", "рупор", "слушатели", "аркада", "странник")),
    ("memory", ("прощание",)),
    ("burrows", ("не вечны", "дымок")),
)
# Главы: ключ → первый план.
CHAPTERS = (("under", "луг"), ("sea", "туннель"), ("tower", "подол"), ("mouths", "многоустый"), ("burrows", "сад"))


def open_takes(view):
    """Все дубли этого формата и планы, как их задумал режиссёр."""
    F3.SHOTS[view] = {take: make(view) for take, make in D4.TAKES.items()}
    return {(take, view): F3.Take(take, view) for take in dict(STORY)}


def configure():
    """Общему сборщику — планы, главы и папки четвёртой части."""
    D4.configure("under")
    D3.STORY = [(take, shot, 0.0) for take, shots in STORY for shot in shots]
    F3.RAW, F3.CHAPTERS, F3.TRIM = D4.RAW, CHAPTERS, {}
    F3.STEPS_GAIN = 0.0              # герой игры ждёт за кадром: все звуки серии — из star4_score.py
    F3.open_takes = open_takes
    F3.redraw = lambda _view, _shot, _frame, _takes: None


configure()

if __name__ == "__main__":
    if "--stills" in sys.argv:
        place = sys.argv.index("--stills")
        F3.stills(sys.argv[1], sys.argv[place + 1], [int(v) for v in sys.argv[place + 2:]])
    else:
        F3.assemble(sys.argv[1])
