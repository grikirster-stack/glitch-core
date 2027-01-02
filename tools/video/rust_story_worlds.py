"""Миры для дублей: история домотана до нужного места и записана (docs/video_rust_story.md).

    python3 tools/video/rust_story_worlds.py                     все миры
    python3 tools/video/rust_story_worlds.py seeded theater_one  эти и те, из которых они растут
    python3 tools/video/rust_story_worlds.py list                какие есть и откуда берутся

Сюжет занимает сорок семь игровых дней, поэтому снимают его кусками. По истории мир ведёт перемотка из
rust_story_walk.txt: тот же котик, который в engine/tests/story.rs проверяет, что сюжет можно пройти, слушаясь карточки
«Сейчас». Где дубль начинается посреди дела, мир доводит сама игра (`answer_star`, `land_on_star`) или правка записи (`file`).

Записи лежат в `.work/rust-story/saves/<мир>.world`, их открывает rust_story_takes.py.
"""
from __future__ import annotations

import sys
from pathlib import Path
from typing import Callable, NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
from rust_story_takes import SAVES, Stage  # noqa: E402

SEED = 31337
# Края в том порядке, в котором их держит игра: луг — номер 0.
LANDS = ("snow", "mushroom", "city", "mountains", "hell", "forest", "bones")
SEVEN = "114, 15, 228, 285, 57, 303, 9"
MI_MI_MI = 114


class World(NamedTuple):
    """Из какого мира растёт запись, что скомандовать студии и что потом сыграть вживую."""

    base: str | None
    lines: tuple[str, ...] = ()
    live: Callable[[Stage], None] | None = None


def answer_star(s: Stage) -> None:
    """Вечером звезда мигает в такт: котик отвечает ей колокольчиком и ждёт, пока она повторит."""
    s.ask("time 0.70")
    s.ask("tp 5160 677")
    s.go(60)
    s.walk(5117)
    s.wait("ответить звезде", 900, "plate")
    s.rhythm(8, 8, 26)
    if not s.wait("Звезда повторила", 1800):
        raise RuntimeError("звезда не услышала")
    s.go(60)


def land_on_star(s: Stage) -> None:
    """Котолёт заправлен: красная кнопка, отсчёт, космос, посадка на звезде Ми-ми-ми."""
    s.ask("noshadows")
    s.ask("tp 4872 677")
    s.go(40)
    s.cabin(168)
    s.tap("Use", hold=6, after=6)
    if not s.wait("Посадка!", 60 * 40):
        raise RuntimeError("котолёт не сел")
    s.go(60 * 4)


def recipes() -> dict[str, World]:
    """Все миры по порядку истории."""
    out = {
        # Пролог: стук, подарок, росток.
        "answered": World(None, ("walk until Прочитай терминал",)),
        "dawn_gift": World("answered", ("walk until Загляни под колокольчик",)),
        "plant": World("dawn_gift", ("walk until Посади росток",)),
        # Росток тянется к свету четыре минуты. Сорвал лепестки — и у озера просыпается лапа.
        "petal_in_paw": World("plant", ("walk until Сорви лепестки", "walk live 240", "walk until Отнеси лепесток")),
        # Семь имён котёнка: каждое — новый цветок и новый голос за озером.
        "meet": World(None, ("walk meet",)),
    }
    base = "meet"
    for name in ("two", "three", "four", "five", "six", "seven"):
        out[name] = World(base, ("walk teach 1",))
        base = name
    # Котолёт с Радужным ядром и семь краёв: прилетели — запись, прочитали письмо — ещё одна.
    out["core"] = World("seven", ("walk prepare",))
    base = "core"
    for number, land in enumerate(LANDS, 1):
        out[f"arrive_{land}"] = World(base, (f"walk fly {number}",))
        base = f"letter_{land}"
        out[base] = World(f"arrive_{land}", ("walk follow",))
    friends = "file game.afar.phase 0; game.afar.name -1; game.afar.friends"
    star = f"star/{MI_MI_MI}"
    out |= {
        # Снова дома: сигнал семерым, встреча на точке сбора, первая звезда.
        "home_card": World(base, ("walk fly 0",)),
        "before_meeting": World("home_card", ("walk until Открой карту",)),
        "ask_scope": World("home_card", ("walk until Загляни в телескоп",)),
        "seeded": World("ask_scope", ("walk once", "walk ask")),
        "star_hears": World("seeded", (), answer_star),
        "mimimi_landed": World(
            "star_hears",
            (f"file game.afar.phase 3; game.afar.name {MI_MI_MI}; voyage.loaded_for {star}; voyage.target {star}; "
             "voyage.fuel 1.0", "time 0.36"),
            land_on_star),
        # Театр ставит новую сказку за каждых семерых друзей со звёзд.
        "theater_one": World("star_hears", (f"{friends} [{SEVEN}]",)),
        "theater_two": World(
            "star_hears", (f"{friends} [{SEVEN}, 340, 121, 200, 61, 18, 270, 99]; game.afar.tales 1; game.afar.tale_day 0",)),
    }
    return out


def family(names: list[str], worlds: dict[str, World]) -> list[str]:
    """Эти миры и все, из которых они растут, — в порядке истории."""
    needed: set[str] = set()
    for name in names:
        while name is not None and name not in needed:
            needed.add(name)
            name = worlds[name].base
    return [name for name in worlds if name in needed]


def grow(names: list[str], folder: Path) -> None:
    """Вырастить миры и записать."""
    folder.mkdir(parents=True, exist_ok=True)
    worlds = recipes()
    s = Stage("worlds")
    for name in family(names or list(worlds), worlds):
        base, lines, live = worlds[name]
        s.ask(f"load {folder}/{base}.world" if base else f"world {SEED} 0")
        for line in lines:
            s.ask(line)
        if live:
            live(s)
        s.ask(f"keep {folder}/{name}.world")
        s.go(3)
        state = s.state()
        print(f"[мир] {name}: день {state['day']}, час {state['time']:.2f}, «{state['card'].split(' | ')[0]}»", flush=True)
    s.close()


if __name__ == "__main__":
    words = sys.argv[1:]
    if words == ["list"]:
        for world, (parent, commands, scene) in recipes().items():
            print(f"{world:16} ← {parent or 'новый мир'}: {'; '.join(commands)}{' + живая игра' if scene else ''}")
    else:
        grow(words, SAVES)
