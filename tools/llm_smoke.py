"""Проверка настоящих процессов llm_play, включая двух независимо управляемых котов."""
import argparse
import sys
from contextlib import ExitStack
from pathlib import Path
import tempfile
import time

from llm_session import PlayerSession


def check_dots(camera):
    rect = [350, 36, 353, 38]  # 48 × 32 px
    clouds = [{"id": mode, "mode": mode, "rect": rect, "n": 36}
              for mode in ("solid", "liquid", "gas", "bubbles", "lattice")]
    clouds[0].update(temp=0.2, to=0.9, sec=1)
    clouds[2]["big"] = 1
    clouds[4]["drift"] = [12, 0]

    def frame(dots, duration):
        setup = {} if dots is None else {"dots": dots}
        _, state = camera.play([{"setup": setup, "dur": duration}])
        return state["film"]["dots"]

    first = frame(clouds, 0.5)
    assert 0.50 < first["solid"]["temp"] < 0.60, first["solid"]["temp"]
    assert frame(False, 0.1) == {}
    assert frame(clouds, 0.5) == first, "Одинаковые сид и команды дали разные дубли"
    after = frame(None, 0.5)
    assert after["solid"]["temp"] == 0.9
    for mode, cloud in after.items():
        assert cloud["n"] == len(cloud["points"]) == 36 and cloud["rect"] == rect
        assert all(0 <= x < 48 and 0 <= y < 32 for x, y, _ in cloud["points"]), mode
        assert cloud["points"] != first[mode]["points"], mode
    assert after["lattice"]["points"][::2] == first["lattice"]["points"][::2]
    assert after["lattice"]["points"][1::2] != first["lattice"]["points"][1::2]
    assert after["gas"]["dust"] != first["gas"]["dust"]
    gas_y = [p[1] for p in after["gas"]["points"]]
    assert min(gas_y) < 10 and max(gas_y) > 22
    assert min(p[1] for p in after["liquid"]["points"]) >= 18
    rising = [(a, b) for a, b in zip(first["bubbles"]["points"], after["bubbles"]["points"]) if b[1] < a[1]]
    assert len(rising) > 10 and all(b[2] > a[2] for a, b in rising)

    # Сразу после смены режима можно узнать каждую частицу на прежнем узле.
    melting = frame([{"id": "solid", "mode": "liquid"}], 0)
    for old, new in zip(after["solid"]["points"], melting["solid"]["points"]):
        assert abs(new[0] - old[0]) < 1 and abs(new[1] - old[1]) < 1
    melted = frame(None, 1)
    assert melted["solid"]["mode"] == "liquid"
    assert min(p[1] for p in melted["solid"]["points"]) >= 18
    assert frame([], 0) == {}
    still = frame([dict(clouds[4], drift=[0, 0])], 0.5)["lattice"]["points"]
    assert still[::2] == first["lattice"]["points"][::2]
    assert still[1::2] != first["lattice"]["points"][1::2]
    assert frame(False, 0) == {}


def check(godot, coop, port):
    root = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory() as tmp, ExitStack() as stack:
        def start(role, nick, look):
            game = PlayerSession(godot, root, Path(tmp) / role, role=role, nick=nick,
                                 look=look, port=port, harness="res://tools/llm_smoke_fixture.gd")
            stack.callback(game.close)
            return game

        camera = start("host" if coop else "single", "Кира", 67)
        actors = [camera]
        if coop:
            camera.wait("lobby.json")
            actors.append(start("client", "Тим", 73))
        before = [a.status() for a in actors]
        if coop:
            camera.wait("status.json", lambda s: len(s["diag"]["players"]) == 2)
            _, client = actors[1].play([{"setup": {"dots": [{"id": "client", "mode": "gas"}]}, "dur": 0.1}])
            assert "client" in client["film"]["dots"]
            _, host = camera.play([{"dur": 0.1}])
            assert not host.get("film", {}).get("dots")
        else:
            assert len(before[0]["diag"]["players"]) == 1
            time.sleep(0.35)
            batch, st = camera.play([{"dur": 0.25}])
            assert batch["end_frame"] - batch["start_frame"] == 8, batch
            assert batch["start_frame"] - before[0]["diag"]["frame"] <= 1
            assert st["npcs"][0]["quest"]["need"] > 0 and "cargo" in st["voyage"]
            _, st = camera.play([{"ui_key": 73, "dur": 0.25}])
            assert st["panel"]["open"] and st["panel"]["recipes"]
            camera.play([{"ui_key": 73, "dur": 0.1}])
            # Прибор съёмки (#452): значение идёт к цели за время игры и видно в статусе.
            _, st = camera.play([{"setup": {"gauge": [{"id": "t", "kind": "thermo", "at": [0, 0], "min": 0, "max": 100,
                                                       "value": 20, "to": 60, "sec": 1.0}]}, "dur": 0.5}])
            assert 35 <= st["film"]["gauges"]["t"] <= 45, st["film"]
            _, st = camera.play([{"dur": 1.0}])
            assert st["film"]["gauges"]["t"] == 60, st["film"]
            _, st = camera.play([{"setup": {"gauge": False}, "dur": 0.1}])
            assert st["film"]["gauges"] == {}, st["film"]
            check_dots(camera)
        for i, actor in enumerate(actors):
            actor.submit([{"keys": {("65" if i else "68"): True, "87": True}, "dur": 0.85}])
        after = [actor.result()[1] for actor in actors]
        for i, state in enumerate(after):
            delta = state["player"]["pos"][0] - before[i]["player"]["pos"][0]
            print(state["player"]["nick"], "dx", round(delta, 1))
            direction = -1 if i else 1
            assert delta * direction > 24, state["player"]
        if coop:
            def both_moved(s):
                peers = {p["nick"]: p["pos"][0] for p in s["diag"]["players"]}
                return all(abs(peers.get(b["player"]["nick"], b["player"]["pos"][0])
                               - b["player"]["pos"][0]) > 24 for b in before)
            camera.wait("status.json", both_moved, timeout=8)
        actor = actors[-1]
        (actor.directory / "test-death").touch()
        ack, st = actor.play([{"dur": 30}, {"ui_key": 73}], if_deaths=0)
        assert st["diag"]["dead"] and st["life"]["deaths"] == 1, st["life"]
        assert st["life"]["last_death_cell"] and ack["interrupted"]["started"] == 1, ack["interrupted"]
        assert ack["interrupted"]["remaining"] > 0
        if coop:
            assert camera.status()["life"]["deaths"] == 0
        deadline = time.monotonic() + 60
        while st["diag"]["dead"] and time.monotonic() < deadline:
            _, st = actor.play([{"dur": 1.0}])
        assert not st["diag"]["dead"] and st["player"]["hp"] > 0, st["player"]
        ack, st = actor.play([{"ui_key": 73}], if_deaths=0)
        assert ack["interrupted"]["started"] == 0 and not st["panel"]["open"]
        ack, st = actor.play([{"ui_key": 73}], if_deaths=1)
        assert "interrupted" not in ack and st["panel"]["open"]
        for actor in actors:
            log = actor.log.read_text(encoding="utf-8")
            assert "SCRIPT ERROR" not in log and "ERROR:" not in log, log[-1600:]


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--coop", action="store_true")
    parser.add_argument("--port", type=int, default=24715)
    args = parser.parse_args()
    check(args.godot, args.coop, args.port)
