"""Облачко в кадре превью и заметка в крючке — проверка готовых дублей.

    python3 tools/video/preview_check.py i01 i04     # серии; без них — все серии информатики

Кадр превью пакет берёт из дубля. В кадре, выбранном меткой (PACK["thumb_a_at"]), облачку не место: оно
закрывает опыт и спорит с заголовком. В кадре из крючка и в самом крючке лишняя только заметка слушателя.
Те же замечания режиссёр пишет сразу после дубля (Shoot.frame_notes). Скрипт нужен, когда дубль уже снят,
а кадр превью сдвинули: пересъёмка тогда не нужна, хватит пакета.

Облачка записаны в <дубль>_marks.json. В дублях старше этой проверки их нет — тогда они восстанавливаются
по кадрам реплик и полю BEATS; заметки помощника notes в такой дубль не попадают. Есть замечания — код
возврата 1.
"""
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import physics_director as PD  # noqa: E402
import physics_episodes as EP  # noqa: E402

TAKES = (("широкий дубль", "h1", False), ("вертикальный дубль", "a1_portrait", True))


def take_notes(key, take, portrait):
    """Замечания к дублю серии; None — дубля нет."""
    ep = EP.EPISODES[key]
    path = ENV.video_dir(key) / "raw" / f"{take}_marks.json"
    if not path.is_file():
        return None
    state = json.loads(path.read_text(encoding="utf-8"))
    shoot = PD.Shoot(key, quick=False)
    shoot.load_lines(ep.LINES, dur=state["dur"])
    shoot.load_beats(getattr(ep, "BEATS", None))
    shoot.marks = state["marks"]
    if "bubbles" in state:
        shoot.bubbles = state["bubbles"]
    else:
        for line, frame in state["vo"]:
            text, life, plan = shoot.beat_plan(line, portrait)
            shoot.track(line, frame, text, life, plan, ())
    return shoot.frame_notes(ep, portrait)


def main(keys):
    sys.stdout.reconfigure(encoding="utf-8")
    keys = keys or sorted(key for key, ep in EP.EPISODES.items() if getattr(ep, "SERIES", "physics") == "informatics")
    found = 0
    for key in keys:
        if key not in EP.EPISODES:
            sys.exit(f"Нет серии {key}")
        for title, take, portrait in TAKES:
            rows = take_notes(key, take, portrait)
            if rows is None:
                print(f"{key}, {title}: нет файла {take}_marks.json")
                continue
            found += len(rows)
            for row in rows:
                print(f"{key}, {title} — {row}")
    print(f"серий: {len(keys)}, замечаний: {found}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
