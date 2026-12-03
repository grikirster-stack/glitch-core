"""Проверка настоящих процессов llm_play, включая двух независимо управляемых котов."""
import argparse
import sys
from contextlib import ExitStack
from pathlib import Path
import tempfile
import time

from llm_session import PlayerSession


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
