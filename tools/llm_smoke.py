"""Проверка настоящих процессов llm_play, включая двух независимо управляемых котов."""
import argparse
import math
import struct
import sys
from contextlib import ExitStack
from pathlib import Path
import tempfile
import time
import zlib

from llm_session import PlayerSession


def check_npc_hide(camera, coop):
    def frame(setup):
        _, state = camera.play([{"setup": setup, "dur": 0.6}])
        return state["npcs"]

    def hidden(residents):
        return {n["idx"] for n in residents if not n["visible"]}

    def on_set(n):
        x, y = n["cell"]
        return 325 <= x <= 403 and 0 <= y <= 60  # площадка T09 и ближайшие дома на лугу

    day = frame({"time": 0.30, "freeze": True})
    nearby = [n["idx"] for n in day if on_set(n)]
    assert set(nearby) == {0, 1, 4} and not hidden(day), day
    for setup in ({"npc_hide": nearby}, {"time": 0.80}, {"time": 0.30}):
        residents = frame(setup)
        assert hidden(residents) == set(nearby)
        assert not any(n["visible"] and on_set(n) for n in residents)
    if not coop:
        assert hidden(frame({"test_regenerate_world": True})) == set(nearby)
    assert hidden(frame({"npc_hide": [1]})) == {1}
    assert not hidden(frame({"npc_hide": [], "freeze": False}))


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


def check_glow(camera):
    def frame(regions, duration):
        setup = {} if regions is None else {"glow": regions}
        ack, state = camera.play([{"setup": setup, "dur": duration}])
        glow = state["film"]["glow"]
        disk = camera.wait("status.json", lambda s: s.get("seq") == ack["seq"])
        assert disk["film"]["glow"] == glow
        return glow

    def levels(state, name):
        return {(x, y): t for x, y, t in state[name]["cells"]}

    # До конца U-образного мостика по материалу четыре шага; справа отдельный островок.
    path = [[0, 0], [0, 1], [1, 1], [2, 1], [2, 0], [4, 1]]
    fast = {"id": "fast", "cells": path, "t": 0.1, "spread": {"from": [0, 0], "speed": 2, "to": 0.9}}
    slow = dict(fast, id="slow", spread=dict(fast["spread"], speed=1))
    panel = {"id": "panel", "rect": [10, 5, 11, 6], "t": 0, "to": 1, "sec": 1, "pulse": True}
    state = frame([fast, slow, panel], 0.75)
    hot = levels(state, "fast")
    assert hot[0, 0] == 0.9 and 0.45 <= hot[0, 1] <= 0.57 and hot[1, 1] == 0.1, hot
    cold = levels(state, "slow")
    assert 0.65 <= cold[0, 0] <= 0.75 and cold[0, 1] == 0.1, cold
    wall = levels(state, "panel")
    assert set(wall) == {(10, 5), (11, 5), (10, 6), (11, 6)} and all(0.73 <= t <= 0.79 for t in wall.values())
    assert state["panel"]["pulse"]
    # Новая цель продолжает с текущего значения, даже если нагрев ещё идёт.
    state = frame([{"id": "panel", "to": 0, "sec": 1, "pulse": False}], 0.5)
    assert not state["panel"]["pulse"] and all(0.35 <= t <= 0.41 for t in levels(state, "panel").values())
    assert levels(state, "fast")[2, 0] == 0.1
    state = frame(None, 1.5)
    assert set(levels(state, "panel").values()) == {0}
    hot = levels(state, "fast")
    assert hot[2, 0] == 0.9 and hot[4, 1] == 0.1 and levels(state, "slow")[2, 0] == 0.1
    assert frame(False, 0) == {}


def check_lines(camera):
    def frame(figures, duration):
        setup = {} if figures is None else {"lines": figures}
        ack, state = camera.play([{"setup": setup, "dur": duration}])
        lines = state["film"]["lines"]
        disk = camera.wait("status.json", lambda s: s.get("seq") == ack["seq"])
        assert disk["film"]["lines"] == lines
        return lines

    pts = [[350, 40], [351, 40], [351, 40], [351, 37]]
    arrow = {"id": "up", "kind": "arrow", "pts": pts, "flow": 1, "grow": 2}
    bar = {"id": "bar", "kind": "field_bar", "at": [350, 38], "len": 3, "n": 3, "grow": 2}
    wire = {"id": "cw", "kind": "field_wire", "at": [350, 38], "len": 2, "n": 2, "grow": 2}
    uniform = {"id": "flat", "kind": "field_uniform", "rect": [0, 0, 4, 3], "n": 3}
    flip = dict(bar, id="flip", flip=True, thick=7, bare=True)   # магнит наоборот: север справа
    state = frame([arrow, dict(arrow, id="back", kind="path", flow=-1), bar, flip, wire,
                   dict(wire, id="ccw", dir=-1, filings=True), uniform], 0.5)
    assert 0.24 <= state["up"]["progress"] <= 0.26
    assert abs(state["up"]["tips"][0][0] - 351) < 0.05 and abs(state["up"]["tips"][0][1] - 40) < 0.05
    assert abs(state["up"]["phase_px"] - 8) < 0.3 and abs(state["back"]["phase_px"] - 2) < 0.3
    assert len(state["bar"]["tips"]) == 6 and all(y < 38 for _, y in state["bar"]["tips"][::2])
    assert all(y > 38 for _, y in state["bar"]["tips"][1::2])
    assert state["cw"]["tips"][-1][1] > 39.9 and state["ccw"]["tips"][-1][1] < 36.1
    assert state["ccw"]["filings"] and state["flat"]["tips"] == [[4, 0.5], [4, 1.5], [4, 2.5]]
    # Смена опилок и цвета оставляет положение растущей линии и часы остальных фигур.
    state = frame([{"id": "ccw", "filings": False}, {"id": "up", "color": "#ffa060"}], 0.5)
    assert not state["ccw"]["filings"] and 0.49 <= state["up"]["progress"] <= 0.51
    assert abs(state["up"]["tips"][0][1] - 39) < 0.05
    state = frame(None, 1)
    assert state["up"]["tips"] == [[351, 37]] and state["up"]["progress"] == 1
    assert state["bar"]["tips"] == [[351.5, 38]] * 6
    assert state["flip"]["tips"] == [[348.5, 38]] * 6 and state["flip"]["bare"] and state["flip"]["thick"] == 7
    assert state["cw"]["tips"] == state["ccw"]["tips"] == [[351, 38], [352, 38]]
    state = frame([{"id": "flip", "remove": True}, {"id": "up", "color": "#ffd86e"}], 0)
    assert "flip" not in state and "bar" in state and state["up"]["color"] == "#ffd86e"
    assert frame(False, 0) == {}


def check_sprites(camera):
    def frame(sprites, duration):
        setup = {} if sprites is None else {"sprite": sprites}
        ack, state = camera.play([{"setup": setup, "dur": duration}])
        props = state["film"]["sprites"]
        disk = camera.wait("status.json", lambda s: s.get("seq") == ack["seq"])
        assert disk["film"]["sprites"] == props
        return props

    kinds = {"wheel": {"spin": 1.5}, "frame": {"spin": 0.5, "angle": 30}, "coil": {"magnet": -1},
             "ring": {"swing": -1, "cut": True}, "atom": {"speed": 0.5, "n": 4}, "drop": {"wet": 0},
             "aurora": {"k": 1}, "screw": {"turn": -1}, "filament": {"heat": 0}}
    props = frame([{"kind": kind, "id": kind, "at": [350.25, 38], **args} for kind, args in kinds.items()], 0.2)
    assert set(props) == set(kinds) and all(p["at"] == [350.25, 38] and p["scale"] == 1 for p in props.values())
    assert 0.38 <= props["wheel"]["spin_now"] <= 0.42 and 13 <= props["wheel"]["angle"] <= 16
    assert 65 <= props["frame"]["angle"] <= 67 and 35 <= props["atom"]["angle"] <= 37
    assert 287 <= props["screw"]["angle"] <= 289 and 0.019 <= props["aurora"]["phase"] <= 0.021
    assert props["ring"]["cut"] and props["atom"]["n"] == 4
    props = frame([{"id": "frame", "angle": 90, "flip": True}, {"id": "coil", "magnet": 1, "scale": 1.5},
                   {"id": "ring", "swing": 1, "cut": False}, {"id": "drop", "wet": 1},
                   {"id": "aurora", "k": 0}, {"id": "screw", "turn": 0}, {"id": "filament", "heat": 1}], 0.8)
    assert props["wheel"]["spin_now"] == 1.5 and props["frame"]["angle"] == 90 and props["frame"]["spin"] == 0
    assert props["frame"]["flip"] and not props["ring"].get("flip", False)
    assert props["coil"]["magnet"] == 1 and props["coil"]["scale"] == 1.5
    assert props["ring"]["swing"] == 1 and not props["ring"]["cut"] and props["filament"]["heat"] == 1
    assert props["drop"]["wet"] == 1 and props["aurora"]["k"] == 0 and 287 <= props["screw"]["angle"] <= 289
    props = frame([{"id": "wheel", "spin": -1}, {"id": "atom", "n": 0}, {"id": "screw", "turn": 1}], 0.5)
    assert props["wheel"]["spin_now"] == 0.5 and 107 <= props["screw"]["angle"] <= 109
    assert props["atom"]["n"] == 0
    props = frame([{"id": "coil", "kind": "drop", "wet": -1}], 1)
    assert props["wheel"]["spin_now"] == -1 and props["coil"]["wet"] == 0 and "magnet" not in props["coil"]
    # Опыт Ленца: кольцо уходит от приближающегося магнита и возвращается без перелёта — к магниту ближе, чем
    # висело, не подходит; за уходящим магнитом тянется; в разрезанном кольце тока нет, и оно стоит.
    frame([{"kind": "lenz", "id": "lenz", "at": [350.25, 38]}], 0)
    ring = frame([{"id": "lenz", "magnet": 0}], 2.5)["lenz"]
    assert ring["magnet_now"] == 0 and -0.9 < ring["swing_low"] < -0.5 and ring["swing_high"] <= 0.02, ring
    assert abs(ring["swing_now"]) < 0.05 and ring["glow_high"] > 0.5, ring
    ring = frame([{"id": "lenz", "magnet": 1}], 2.0)["lenz"]
    assert ring["magnet_now"] == 1 and 0.7 < ring["swing_high"] < 1.2 and ring["swing_low"] > -0.15, ring
    ring = frame([{"id": "lenz", "cut": True, "magnet": 0}], 1.0)["lenz"]
    assert ring["magnet_now"] == 0 and max(abs(ring["swing_low"]), abs(ring["swing_high"])) < 0.02, ring
    assert ring["glow_high"] < 0.05, ring
    assert frame(False, 0) == {}


def check_boards(camera):
    def frame(boards, duration):
        setup = {} if boards is None else {"board": boards}
        ack, state = camera.play([{"setup": setup, "dur": duration}])
        table = state["film"]["boards"]
        disk = camera.wait("status.json", lambda s: s.get("seq") == ack["seq"])
        assert disk["film"]["boards"] == table
        return table

    bits = {"id": "bits", "at": [352, 34], "head": [8, 4, 2, 1], "side": ["число"], "cells": [[1, 0, 1, 1]],
            "mark": [[0, 0]], "ink": [[0, 0, "#8ee07a"]]}
    truth = {"id": "truth", "at": [356.5, 30], "cell": [14, 10], "head": ["A", "B", "A и B"], "tone": "screen",
             "cells": [["0", "0", "0"], ["0", "1", "0"], ["1", "0", "0"], ["1", "1", "1"]], "grow": 2}
    state = frame([bits, truth], 0.5)
    board = state["bits"]
    assert board["at"] == [352, 34] and board["cell"] == [12, 12] and board["size"] == [4, 1], board
    # Числа из JSON попадают в клетки без «.0».
    assert board["head"] == ["8", "4", "2", "1"] and board["cells"] == [["1", "0", "1", "1"]], board
    assert board["mark"] == [[0, 0]] and board["ink"] == [[0, 0, "#8ee07a"]] and board["changed"] == [], board
    assert board["rect"] == [5632, 544, 5680, 556] and board["shown"] == 1 and board["tone"] == "paper", board
    table = state["truth"]
    # Четыре строки проявляются за две секунды: через полсекунды видна одна.
    assert table["size"] == [3, 4] and table["tone"] == "screen" and 0.95 <= table["shown"] <= 1.05, table
    # Смена клетки: вспыхивает только она; второе табло идёт по своим часам.
    state = frame([{"id": "bits", "set": [[0, 1, 1]], "mark": [[0, 1]], "row": 0}], 0.2)
    board = state["bits"]
    assert board["cells"] == [["1", "1", "1", "1"]] and board["changed"] == [[0, 1]], board
    assert board["mark"] == [[0, 1]] and board["row"] == 0 and board["col"] == -1, board
    assert 1.35 <= state["truth"]["shown"] <= 1.45, state["truth"]
    state = frame(None, 1.0)
    assert state["bits"]["changed"] == [] and 3.35 <= state["truth"]["shown"] <= 3.45, state
    # Таблица целиком: вспыхивают только отличающиеся клетки, новая строка добавляется.
    state = frame([{"id": "bits", "cells": [[1, 1, 0, 1], ["", "", "", "13"]], "strike": [1], "dim": [[1, 3]],
                    "cross": [2], "row": None}], 0.1)
    board = state["bits"]
    assert board["changed"] == [[0, 2], [1, 3]] and board["size"] == [4, 2] and board["row"] == -1, board
    assert board["strike"] == [1] and board["dim"] == [[1, 3]] and board["cells"][1] == ["", "", "", "13"], board
    # Перечёркнутый столбец; у второго табло их нет.
    assert board["cross"] == [2] and state["truth"]["cross"] == [], state
    # Быстрый счётчик: с quick клетка меняется сразу и не вспыхивает.
    board = frame([{"id": "bits", "set": [[0, 3, 0]], "quick": True}], 0.1)["bits"]
    assert board["cells"][0] == ["1", "1", "0", "0"] and [0, 3] not in board["changed"], board
    state = frame([{"id": "bits", "remove": True}], 0.6)
    assert "bits" not in state and state["truth"]["shown"] == 4, state
    # Клетка с текстом бывает широкой: ширина — до 160 px, высота — до 64.
    state = frame([{"id": "plan", "at": [352, 38], "cell": [124, 13], "cells": [["огонёк — к двери"]]},
                   {"id": "huge", "at": [352, 40], "cell": [400, 400], "cells": [[""]]}], 0.1)
    assert state["plan"]["cell"] == [124, 13] and state["huge"]["cell"] == [160, 64], state
    assert frame(False, 0) == {}


def check_codes(camera):
    def frame(codes, duration):
        setup = {} if codes is None else {"code": codes}
        _, state = camera.play([{"setup": setup, "dur": duration}])
        return state["film"]["codes"]

    lines = ["var x: integer;", "begin", "  x := 5;", "  x := x + 1;", "  writeln(x)", "end."]
    listing = frame([{"id": "prog", "at": [352, 30], "lang": "pascal", "lines": lines, "line": 3}], 0.1)["prog"]
    assert listing["at"] == [352, 30] and listing["lines"] == lines and listing["lang"] == "pascal", listing
    # Ширина — по самой длинной строке; первая полоса встаёт сразу на свою строку.
    assert listing["cols"] == 15 and listing["shown"] == 6 and listing["line"] == 3 and listing["bar"] == 3, listing
    assert listing["size"] == [81, 58] and not listing["screen_on"], listing
    # Полоса переезжает на новую строку, а не прыгает: двенадцать строк в секунду.
    listing = frame([{"id": "prog", "line": 5}], 0.1)["prog"]
    assert listing["line"] == 5 and 3.9 <= listing["bar"] <= 4.5, listing
    assert frame(None, 0.3)["prog"]["bar"] == 5
    # Строка меняется на месте, листинг показан не целиком, ошибка помечена.
    listing = frame([{"id": "prog", "set": [[4, "  x := x + 2;"]], "show": 4, "error": 4}], 0.1)["prog"]
    assert listing["lines"][3] == "  x := x + 2;" and listing["shown"] == 4 and listing["error"] == 4, listing
    # Экран: вывод печатается по буквам, 24 знака в секунду; ввод дописывается в ту же строку.
    typing = {"id": "prog", "show": None, "error": 0, "screen": ["готово"], "type": "Сколько рыбок? "}
    listing = frame([typing], 0.25)["prog"]
    assert listing["screen"] == ["готово", "Сколько рыбок? "] and 5 <= listing["typed"] <= 7, listing
    listing = frame([{"id": "prog", "cursor": True}], 0.6)["prog"]
    assert listing["typed"] == 15 and listing["cursor"] and listing["shown"] == 6 and listing["error"] == 0, listing
    listing = frame([{"id": "prog", "input": 7, "cursor": False}], 0.2)["prog"]
    assert listing["screen"][1] == "Сколько рыбок? 7" and listing["typed"] == 16, listing
    assert listing["inputs"] == [[1, 15]] and not listing["cursor"], listing
    # Незнакомый язык — обычный текст; масштаб удваивает панель; второй листинг живёт сам по себе.
    state = frame([{"id": "words", "at": [352, 36], "lang": "basic", "lines": ["шаг 1", "шаг 2"], "nums": True,
                    "scale": 2}], 0.1)
    assert state["words"]["lang"] == "plain" and state["words"]["size"] == [88, 44] and "prog" in state, state
    assert state["words"]["scale"] == 2 and state["prog"]["scale"] == 1, state
    assert set(frame([{"id": "prog", "remove": True}], 0.1)) == {"words"}
    assert frame(False, 0) == {}


def check_flows(camera):
    def frame(flows, duration):
        setup = {} if flows is None else {"flow": flows}
        _, state = camera.play([{"setup": setup, "dur": duration}])
        return state["film"]["flows"]

    nodes = [{"id": "s", "kind": "start", "text": "начало", "at": [0, 0]},
             {"id": "q", "kind": "if", "text": "равны?", "at": [0, 2]},
             {"id": "cut", "kind": "op", "text": "отрежь\nменьшую", "at": [4, 2]},
             {"id": "e", "kind": "end", "text": "конец", "at": [0, 4]}]
    links = [["s", "q"], ["q", "e", "да"], ["q", "cut", "нет"], ["cut", "q"]]
    chart = frame([{"id": "f", "at": [352, 27], "nodes": nodes, "links": links, "active": "q"}], 0.1)["f"]
    assert chart["at"] == [352, 27] and chart["active"] == "q" and chart["shown"] == 4 and chart["panel"], chart
    assert [(node["id"], node["kind"], node["at"]) for node in chart["nodes"]] == [
        ("s", "start", [0, 0]), ("q", "if", [0, 2]), ("cut", "op", [4, 2]), ("e", "end", [0, 4])], chart
    assert chart["nodes"][2]["text"] == "отрежь\nменьшую" and chart["done"] and not chart["moving"], chart
    # Ромб выше прямоугольника в одну строку, блок в две строки — выше блока в одну.
    high = {node["id"]: node["size"][1] for node in chart["nodes"]}
    assert high["q"] > high["s"] == high["e"] and high["cut"] > high["s"], high
    assert chart["rect"][0] < 352 * 16 < chart["rect"][2] and chart["rect"][1] < 27 * 16 < chart["rect"][3], chart
    arrows = {(link["from"], link["to"]): link for link in chart["links"]}
    # Стрелка вниз — прямая из нижней стороны в верхнюю; «нет» уходит из правого угла ромба по горизонтали.
    down = arrows[("s", "q")]
    assert (down["out"], down["in"]) == ("bottom", "top") and len(down["pts"]) == 2, down
    assert down["pts"][0][0] == down["pts"][1][0] == 0 and 0 < down["pts"][0][1] < down["pts"][1][1] < 2, down
    side = arrows[("q", "cut")]
    assert side["text"] == "нет" and (side["out"], side["in"]) == ("right", "left"), side
    assert [point[1] for point in side["pts"]] == [2, 2] and 0 < side["pts"][0][0] < side["pts"][1][0] < 4, side
    # Обратная стрелка не ложится на прямую: обходит блоки сверху и входит в ромб сверху.
    back = arrows[("cut", "q")]
    assert (back["out"], back["in"]) == ("top", "top") and len(back["pts"]) == 4, back
    assert back["pts"][0][0] == back["pts"][1][0] == 4 and back["pts"][2][0] == back["pts"][3][0] == 0, back
    assert back["pts"][1][1] == back["pts"][2][1] < min(back["pts"][0][1], back["pts"][3][1]), back
    # Огонёк шага: стоит на первом блоке, идёт по стрелке (блоки не горят), зажигает следующий блок.
    chart = frame([{"id": "f", "walk": ["s", "q", "cut", "q", "e"], "speed": 2, "pause": 0.5}], 0.2)["f"]
    assert chart["active"] == "s" and chart["step"] == 0 and not chart["moving"] and not chart["done"], chart
    chart = frame(None, 0.5)["f"]
    assert chart["moving"] and chart["active"] == "" and chart["step"] == 0, chart
    assert chart["light"][0] == 0 and down["pts"][0][1] < chart["light"][1] < down["pts"][1][1], chart
    chart = frame(None, 0.5)["f"]
    assert chart["active"] == "q" and chart["step"] == 1 and not chart["moving"] and "light" not in chart, chart
    chart = frame([{"id": "f", "speed": 40, "pause": 0}], 1.5)["f"]
    assert chart["done"] and chart["active"] == "e" and chart["step"] == 4 and not chart["moving"], chart
    # Явно названный блок отменяет прогулку; схема проявляется по порядку блоков.
    chart = frame([{"id": "f", "active": "cut", "grow": 1.0}], 0.5)["f"]
    assert chart["active"] == "cut" and chart["walk"] == [] and 1.5 <= chart["shown"] <= 2.5, chart
    assert frame(None, 0.7)["f"]["shown"] == 4
    # Свой размер блока, связь словарём с обходом через точки, схема без панели; вторая схема живёт сама.
    loop = {"from": "b", "to": "a", "text": "ещё", "out": "left", "in": "left", "via": [[-3, 3], [-3, 0]]}
    state = frame([{"id": "g", "at": [360, 27], "panel": False,
                    "nodes": [{"id": "a", "kind": "io", "text": "ввод", "at": [0, 0], "size": [3, 1]},
                              {"id": "b", "kind": "op", "text": "шаг", "at": [0, 3]}], "links": [loop]}], 0.1)
    other = state["g"]
    assert other["nodes"][0]["size"] == [48, 16] and not other["panel"] and "f" in state, state
    route = other["links"][0]
    assert (route["out"], route["in"], route["text"]) == ("left", "left", "ещё"), route
    assert len(route["pts"]) == 4 and route["pts"][1] == [-3, 3] and route["pts"][2] == [-3, 0], route
    assert set(frame([{"id": "f", "remove": True}], 0.1)) == {"g"}
    assert frame(False, 0) == {}


def check_cat_pen(camera):
    def frame(cat, duration):
        _, state = camera.play([{"setup": {"cat": cat}, "dur": duration}])
        return state["film"]["cat"]

    spot = camera.status()["player"]["pos"]
    start = [round(spot[0]) + 40, round(spot[1]) - 64]
    state = frame({"hatch": start, "speed": 120}, 0.3)
    assert state["alive"] and not state["pen"] and state["strokes"] == 0, state
    # Перо опущено: кот чертит — летит по прямой с постоянной скоростью и встаёт точно в точку. Три клетки
    # на скорости 120 — это 0,4 с. До этого он покачивался, поэтому линия может начаться на пару пикселей
    # выше или ниже цели; кончается она ровно в цели, и кот стоит там же.
    goal = [start[0] + 48, start[1]]
    state = frame({"pen": True, "to": goal}, 0.6)
    assert state["pen"] and state["strokes"] == 1 and state["points"] >= 12, state
    first, last = state["ends"]
    assert abs(last[0] - first[0] - 3) < 0.2 and abs(last[1] - first[1]) < 0.25, state
    for axis in (0, 1):
        assert abs(last[axis] - goal[axis] / 16.0) < 0.011 and abs(state["at"][axis] - goal[axis] / 16.0) < 0.011, state
    # Стрелка «куда кот смотрит»: первый показ — сразу под заданным углом, к новому углу она доворачивает
    # плавно (360 градусов в секунду), false убирает её.
    assert "head" not in state, state
    state = frame({"head": 0}, 0.1)
    assert state["head"] == 0 and state["head_now"] == 0, state
    state = frame({"head": 90}, 0.1)
    assert state["head"] == 90 and 0 < state["head_now"] < 90, state
    assert frame({"speed": 120}, 0.4)["head_now"] == 90
    assert "head" not in frame({"head": False}, 0.1)
    state = frame({"speed": 120}, 0.1)
    # Перо поднято: кот летит дальше, линия не растёт; erase стирает нарисованное.
    count = state["points"]
    state = frame({"pen": False, "to": start}, 1.0)
    assert not state["pen"] and state["points"] == count and state["strokes"] == 1, state
    assert frame({"erase": True}, 0.1)["strokes"] == 0
    assert not frame({"bye": True}, 0.1)["alive"]


def write_gray_png(path, width, height, value):
    """Серый PNG одной яркости без сторонних библиотек — маска силуэтов для setup backdrop."""
    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    rows = (b"\x00" + bytes([value]) * width) * height
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def check_folk(camera, tmp):
    """Странные существа и декорации съёмки (ролик «Звёздное зёрнышко 2», docs/strange_folk.md)."""
    def folk(orders, duration=0.1):
        # Отчёт о существах снимается в момент приказа: второй, пустой приказ читает их после ожидания.
        ack, _ = camera.play([{"setup": {"folk": orders}, "dur": duration}, {"setup": {"folk": []}, "dur": 0.05}])
        return {row["name"]: row for row in ack["probe"]["folk"]}

    spot = camera.status()["player"]["pos"]
    feet = [round(spot[0]) + 48, round(spot[1] + 11.5)]
    # Пыхтун появляется под землёй и вылезает; надувашку надувают за заданное время.
    rows = folk([{"name": "Пых", "kind": "pyh", "at": feet, "out": 0, "now": True}])
    assert rows["Пых"]["kind"] == "pyh" and rows["Пых"]["out"] == 0 and not rows["Пых"]["ambient"], rows
    assert folk([{"name": "Пых", "out": 1}], 1.2)["Пых"]["out"] == 1
    rows = folk([{"name": "Мак", "kind": "mak", "at": [feet[0] + 32, feet[1]], "air": 0, "now": True}])
    assert rows["Мак"]["air"] == 0, rows
    rows = folk([{"name": "Мак", "air": 1, "sec": 0.5}], 0.25)
    assert 0.2 < rows["Мак"]["air"] < 0.8, rows
    assert folk([], 0.6)["Мак"]["air"] == 1
    # Колесо с котиками и струя брызг: струя в отчёт не идёт — это рисунок.
    rows = folk([{"name": "Колесо", "kind": "wheel", "at": [feet[0], feet[1] - 120], "spin": 0.3},
                 {"spout": {"id": "s", "at": [feet[0], feet[1] - 60], "sec": 1, "power": 200}}], 0.3)
    assert sorted(rows) == ["Колесо", "Мак", "Пых"] and rows["Колесо"]["kind"] == "wheel", rows
    # Склейка: камера и зум встают на место сразу, без доводки.
    target = [round(spot[0]) + 96, round(spot[1]) - 32]
    _, state = camera.play([{"setup": {"cam": {"at": target, "zoom": 3.0, "smooth": 0, "now": True}}, "dur": 0.05}])
    assert math.dist(state["cam"]["pos"], target) < 1.5 and abs(state["cam"]["zoom"] - 3.0) < 0.01, state["cam"]
    # Камера за существом: Пых в середине кадра (со сдвигом shift).
    _, state = camera.play([{"setup": {"cam": {"follow": "@folk:Пых", "shift": [0, -24], "zoom": 2.2, "smooth": 0,
                                               "now": True}}, "dur": 0.2}])
    at = folk([])["Пых"]["at"]
    assert math.dist(state["cam"]["pos"], [at[0], at[1] - 24]) < 3.0, (state["cam"], at)
    camera.play([{"setup": {"cam": {"follow": "", "zoom": 2.2, "smooth": 6}}, "dur": 0.3}])
    # false убирает всех.
    ack, _ = camera.play([{"setup": {"folk": False}, "dur": 0.1}])
    assert ack["probe"]["folk"] == [], ack["probe"]
    # Фон декорации: свои маски дальнего и среднего плана и цвета; reset возвращает фон края.
    far, mid = Path(tmp) / "far.png", Path(tmp) / "mid.png"
    write_gray_png(far, 640, 96, 80)
    write_gray_png(mid, 960, 128, 40)
    ack, _ = camera.play([{"setup": {"backdrop": {"far": far.as_posix(), "mid": mid.as_posix(), "glow": "#FF8A4A",
                                                   "colors": {"day": {"sky_top": "#3F7FE0", "far1": "#9BDD97"},
                                                              "night": {"mid1": "#261E30"}}}}, "dur": 0.2}])
    assert ack["probe"]["backdrop"] == {"far": True, "mid": True, "colors": 3, "reset": False}, ack["probe"]
    ack, _ = camera.play([{"setup": {"backdrop": {"reset": True}}, "dur": 0.2}])
    assert ack["probe"]["backdrop"] == {"far": False, "mid": False, "colors": 0, "reset": True}, ack["probe"]
    # Рельеф площадки: столько столбцов получили новый верхний ряд.
    ack, _ = camera.play([{"setup": {"relief": [[10, 12, 40], [14, 14, 41]]}, "dur": 0.2}])
    assert ack["probe"]["relief"] == 4, ack["probe"]


def check_venns(camera):
    def frame(venns, duration):
        setup = {} if venns is None else {"venn": venns}
        ack, state = camera.play([{"setup": setup, "dur": duration}])
        figures = state["film"]["venns"]
        disk = camera.wait("status.json", lambda s: s.get("seq") == ack["seq"])
        assert disk["film"]["venns"] == figures
        return figures

    # Два круга: центры разведены на gap, заливки нет, контур обводится за 0,6 с.
    pair = {"id": "v", "at": [352, 34], "r": 2.5, "gap": 3, "labels": ["рыба", "яблоки"], "title": "рыба"}
    venn = frame([pair], 0.3)["v"]
    assert venn["n"] == 2 and venn["r"] == 2.5 and venn["centers"] == [[350.5, 34], [353.5, 34]], venn
    assert venn["mode"] == "none" and venn["regions"] == [] and venn["blend"] == 1, venn
    assert venn["show"] == "ab" and all(0.4 <= part <= 0.6 for part in venn["drawn"]), venn
    # Рамка «всего» — круги с полем в клетку.
    assert venn["box"] == [347, 30.5, 357, 37.5] and venn["labels"] == ["рыба", "яблоки"], venn
    # «И» — только пересечение; заливка меняется за 0,4 с.
    # Запрос можно дать кусками со своим цветом: в статусе он одной строкой.
    venn = frame([{"id": "v", "mode": "and", "title": ["рыба ", ["И", "#FFD86E"], " яблоки"]}], 0.2)["v"]
    assert venn["mode"] == "and" and venn["regions"] == ["ab"] and 0.35 <= venn["blend"] <= 0.65, venn
    venn = frame(None, 0.5)["v"]
    assert venn["blend"] == 1 and venn["drawn"] == [1, 1] and venn["title"] == "рыба И яблоки", venn
    # «ИЛИ» — все три области, «НЕ рыба» — всё вне первого круга, «исключающее ИЛИ» — без пересечения.
    assert frame([{"id": "v", "mode": "or"}], 0)["v"]["regions"] == ["a", "b", "ab"]
    assert frame([{"id": "v", "mode": "not_a"}], 0)["v"]["regions"] == ["out", "b"]
    assert frame([{"id": "v", "mode": "xor"}], 0)["v"]["regions"] == ["a", "b"]
    # Режим считает только нарисованные круги: без второго круга «ИЛИ» — это первый круг целиком.
    assert frame([{"id": "v", "show": "a", "mode": "or"}], 0)["v"]["regions"] == ["a"]
    assert frame([{"id": "v", "show": "ab"}], 0)["v"]["regions"] == ["a", "b", "ab"]
    # Области поимённо и своя рамка; убранный круг в заливке не участвует.
    venn = frame([{"id": "v", "regions": ["a", "out"], "show": "a", "box": [346, 30, 358, 38]}], 0.1)["v"]
    assert venn["mode"] == "regions" and venn["regions"] == ["out", "a"] and venn["show"] == "a", venn
    assert venn["box"] == [346, 30, 358, 38] and venn["drawn"] == [1, 0], venn
    # Круг вернули: без draw и fade он на месте сразу.
    venn = frame([{"id": "v", "show": "ab", "draw": 0, "fade": 0, "mode": "b", "box": False}], 0.05)["v"]
    assert venn["drawn"] == [1, 1] and venn["blend"] == 1 and venn["regions"] == ["b", "ab"], venn
    assert venn["box"] == [347, 30.5, 357, 37.5], venn
    # Три круга: третий внизу посередине, «И» — середина рисунка.
    trio = frame([{"id": "t", "at": [360, 34], "n": 3, "r": 2, "gap": 2, "mode": "and"}], 0.1)["t"]
    assert trio["n"] == 3 and trio["regions"] == ["abc"] and trio["centers"][2][0] == 360, trio
    assert trio["centers"][0][1] == trio["centers"][1][1] < trio["centers"][2][1], trio
    assert frame([{"id": "t", "mode": "xor"}], 0)["t"]["regions"] == ["a", "b", "c", "abc"]
    # Свои круги: центры и радиусы поимённо, третий стоит отдельно; тень ложится на невыбранное.
    loose = frame([{"id": "t", "circles": [[358, 34, 2], [360, 34, 2], [364, 34, 1]], "regions": ["ab", "c"],
                    "dim": 0.4}], 0.1)["t"]
    assert loose["n"] == 3 and loose["centers"] == [[358, 34], [360, 34], [364, 34]], loose
    assert loose["radii"] == [2, 2, 1] and loose["regions"] == ["ab", "c"] and loose["dim"] == 0.4, loose
    assert loose["box"] == [355, 31, 366, 37], loose
    # Два своих круга вместо трёх: число кругов следует за списком, области — за режимом.
    loose = frame([{"id": "t", "circles": [[358, 34, 2], [361, 34, 1.5]], "mode": "or"}], 0.1)["t"]
    assert loose["n"] == 2 and loose["radii"] == [2, 1.5] and loose["regions"] == ["a", "b", "ab"], loose
    assert set(frame([{"id": "t", "remove": True}], 0.1)) == {"v"}
    assert frame(False, 0) == {}


def check_tags(camera):
    def frame(tags, duration):
        setup = {} if tags is None else {"tags": tags}
        _, state = camera.play([{"setup": setup, "dur": duration}])
        return {tag["text"]: tag for tag in state["film"]["tags"]}

    lamp = {"at": [352.5, 34.25], "text": "лампа", "color": "#FFE6A8"}
    state = frame([lamp, {"at": [355.5, 34.25], "text": "ЛОЖЬ = 0"}], 0.2)
    assert state["лампа"]["at"] == [352.5, 34.25] and 0.4 <= state["лампа"]["alpha"] <= 0.65, state
    assert frame(None, 0.5)["лампа"]["alpha"] == 1
    # Сменилась одна подпись: прежняя не мигает, новая проявляется.
    state = frame([lamp, {"at": [355.5, 34.25], "text": "ПРАВДА = 1"}], 0.1)
    assert state["лампа"]["alpha"] == 1 and 0.15 <= state["ПРАВДА = 1"]["alpha"] <= 0.4, state
    assert "ЛОЖЬ = 0" not in state
    # Ярлык с иконками предметов: номера предметов видны в статусе, у обычной подписи их нет.
    state = frame([lamp, {"at": [355.5, 36], "text": "×3", "items": [1, 2]}], 0.1)
    assert state["×3"]["items"] == [1, 2] and "items" not in state["лампа"], state
    # Число в углу иконки: приходит строкой, а при его смене ярлык не проявляется заново.
    stack = {"at": [355.5, 36], "items": [1]}
    assert frame([lamp, dict(stack, count=5)], 0.5)[""]["count"] == "5"
    state = frame([lamp, dict(stack, count=7)], 0.1)
    assert state[""]["count"] == "7" and state[""]["alpha"] == 1 and "count" not in state["лампа"], state
    assert frame([], 0) == {}


def check_say_style(camera):
    speech = "Солнце греет землю, а лучи согревают воду и котиков на крыше"
    assert len(speech) == 60
    player = camera.status()["player"]
    who = player["nick"]
    x = round(player["pos"][0])

    def frame(setup, duration=0.1):
        _, state = camera.play([{"setup": setup, "dur": duration}])
        return state, state["film"]["bubbles"][who]

    def inside(bubble, start, end):
        left, right = bubble["bounds"]
        assert start <= left < right <= end, bubble
        assert bubble["tip"] == [x - 1, x + 1], bubble
        assert max(map(len, bubble["lines"])) <= 18

    say = {"who": who, "text": speech, "t": 12}
    _, default = frame({"say": say})
    assert default["bounds"][0] < x - 3 and abs(sum(default["bounds"]) / 2 - x) <= 1
    _, left = frame({"say_style": {"cols": 18, "clamp": [x - 3, x + 115]}, "say": say})
    inside(left, x - 3, x + 115)
    assert left["bounds"][0] == x - 3 and " ".join(left["lines"]) == speech
    _, right = frame({"say_style": {"clamp": [x - 115, x + 3]}})
    inside(right, x - 115, x + 3)
    assert right["bounds"][1] == x + 3

    # Центральный кроп 404×720 из 1280×720. Границы пересчитываются при движении камеры.
    crop = [438 / 1280, 842 / 1280]
    for offset in (55, -55):
        state, bubble = frame({"cam": {"at": [x + offset, player["pos"][1]], "zoom": 3.4, "smooth": 0},
                               "say_style": {"clamp": crop}}, 1)
        cam = state["cam"]
        half = 202 / cam["zoom"]  # половина кропа логического кадра 1280×720
        lo, hi = math.ceil(cam["pos"][0] - half), math.floor(cam["pos"][0] + half)
        inside(bubble, lo, hi)
        assert bubble["bounds"][0] == lo if offset > 0 else bubble["bounds"][1] == hi

    word = "Ш" * 60
    _, narrow = frame({"say_style": {"clamp": [x - 3, x + 42]}, "say": {**say, "text": word}})
    inside(narrow, x - 3, x + 42)
    assert "".join(narrow["lines"]) == word
    _, reset = frame({"say_style": False, "say": say, "cam": {"zoom": 1}})
    assert reset == default
    camera.play([{"setup": {"hush": True}, "dur": 0}])


def check_say_plan(camera):
    """Облачка по часам: реплика появляется сама через заданное время, у говорящего одна очередь.
    Между командами проходит неизвестное время, поэтому у каждой проверки запас в две с половиной секунды."""
    who = camera.status()["player"]["nick"]

    def shown(setup, duration):
        _, state = camera.play([{"setup": setup, "dur": duration}])
        return {name: " ".join(bubble["lines"]) for name, bubble in state["film"]["bubbles"].items()}

    def line(text, after=None):
        return {"who": who, "text": text, "t": 30, **({} if after is None else {"in": after})}

    plan = [line("вторая часть", 1.0), line("", 4.0), line("третья часть", 7.0)]
    assert shown({"say": line("первая часть"), "say_plan": plan}, 0.3) == {who: "первая часть"}
    assert shown({}, 1.2) == {who: "вторая часть"}, "вторая часть сменила первую"
    assert shown({}, 3.0) == {}, "облачко убрано пустой записью плана"
    assert shown({}, 3.0) == {who: "третья часть"}, "показана третья часть"
    # Обычная реплика снимает очередь говорящего, новый план — записи тех, кто в нём назван.
    late = [line("не появится", 1.0)]
    assert shown({"say_plan": late}, 0.1) == {who: "третья часть"}
    assert shown({"say": line("новая реплика")}, 1.5) == {who: "новая реплика"}
    assert shown({"say_plan": late}, 0.1) == {who: "новая реплика"}
    assert shown({"say_plan": [line("замена", 0.3)]}, 1.5) == {who: "замена"}
    assert shown({"say_plan": late}, 0.1) == {who: "замена"}
    assert shown({"say_plan": False}, 1.5) == {who: "замена"}, "false очищает очередь"
    assert shown({"say_plan": late}, 0.1) == {who: "замена"}
    assert shown({"hush": True}, 1.5) == {}, "hush убирает и облачка, и очередь"


def check_arc(camera):
    def frame(setup, duration):
        ack, state = camera.play([{"setup": setup, "dur": duration}])
        arc = state["film"]["arc"]
        disk = camera.wait("status.json", lambda s: s.get("seq") == ack["seq"])
        assert disk["film"]["arc"] == arc
        return arc

    bolt = {"from": [352, 20], "to": [352, 38], "n": 3, "gap": 0.3, "flash": 0.4, "color": "#ffc878"}
    arc = frame({"arc": bolt}, 0.04)
    assert bolt.items() <= arc.items() and arc["fired"] == 1 and arc["visible"] and 0 < arc["flash_now"] <= 0.4
    arc = frame({}, 0.16)
    assert arc["fired"] == 1 and not arc["visible"] and arc["flash_now"] == 0
    assert frame({}, 0.13)["fired"] == 2
    arc = frame({}, 0.55)
    assert arc["fired"] == 3 and not arc["visible"] and arc["flash_now"] == 0
    spark = {"from": [351.5, 38], "to": [352, 38]}
    frame({"arc": {**bolt, "gap": 0.7}}, 0)
    arc = frame({"arc": spark}, 0)
    assert arc["from"] == spark["from"] and arc["n"] == arc["fired"] == 1 and arc["visible"] and arc["flash"] == 0
    arc = frame({}, 0.75)
    assert arc["fired"] == 1 and not arc["visible"] and arc["flash_now"] == 0
    assert frame({"arc": {**spark, "gap": 0, "n": 4}}, 0)["fired"] == 4
    assert frame({"arc": {"from": [], "to": [1, 0]}}, 0)["fired"] == 4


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
            _, client = actors[1].play([{"setup": {"dots": [{"id": "client", "mode": "gas"}],
                                                    "glow": [{"id": "wire", "cells": [[1, 0]], "t": 1}],
                                                    "lines": [{"id": "force", "kind": "arrow", "pts": [[1, 0], [1, 2]]}],
                                                    "sprite": [{"id": "lamp", "kind": "filament", "at": [3, 5], "heat": 1}],
                                                    "board": [{"id": "bits", "at": [3, 2], "cells": [["1", "0"]]}],
                                                    "venn": [{"id": "sets", "at": [3, 2], "mode": "and"}],
                                                    "flow": [{"id": "plan", "at": [3, 2], "active": "a",
                                                              "nodes": [{"id": "a", "text": "шаг"}]}]},
                                         "dur": 0.1}])
            assert "client" in client["film"]["dots"]
            assert client["film"]["glow"]["wire"]["cells"] == [[1, 0, 1]]
            assert client["film"]["lines"]["force"]["tips"] == [[1, 2]]
            assert client["film"]["sprites"]["lamp"]["heat"] == 1
            assert client["film"]["boards"]["bits"]["cells"] == [["1", "0"]]
            assert client["film"]["venns"]["sets"]["regions"] == ["ab"]
            assert client["film"]["flows"]["plan"]["active"] == "a"
            _, host = camera.play([{"dur": 0.1}])
            assert not host.get("film", {}).get("dots")
            assert not host.get("film", {}).get("glow")
            assert not host.get("film", {}).get("lines")
            assert not host.get("film", {}).get("sprites")
            assert not host.get("film", {}).get("boards")
            assert not host.get("film", {}).get("venns")
            assert not host.get("film", {}).get("flows")
            for sender, observer, y in [(camera, actors[1], 20), (actors[1], camera, 37)]:
                bolt = {"from": [352, y], "to": [352, 38], "n": 3, "gap": 0.12, "flash": 0.4}
                _, own = sender.play([{"setup": {"arc": bolt}, "dur": 0.45}])
                assert own["film"]["arc"]["fired"] == 3
                remote = observer.wait("status.json", lambda s: s.get("film", {}).get("arc", {}).get("from") == bolt["from"]
                                       and s["film"]["arc"]["fired"] == 3, timeout=8)
                assert bolt.items() <= remote["film"]["arc"].items()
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
            # Стрелочный прибор со шкалой и дрожью (#659): в статусе — заданное значение, дрожит только стрелка.
            _, st = camera.play([{"setup": {"gauge": [{"id": "d", "kind": "dial", "at": [0, 0], "min": 0,
                                                       "max": 9, "value": 6.6, "marks": 9, "numbers": True,
                                                       "plain": True, "shake": 0.4, "scale": 2.4}]}, "dur": 0.4}])
            assert st["film"]["gauges"]["d"] == 6.6, st["film"]
            _, st = camera.play([{"setup": {"gauge": False}, "dur": 0.1}])
            assert st["film"]["gauges"] == {}, st["film"]
            # Сундук съёмки: stock кладёт предметы, mprobe показывает, что лежит, unstock забирает.
            ack, _ = camera.play([{"setup": {"build": [[352, 30, "Chest"]]}, "dur": 0.1},
                                  {"setup": {"stock": [[352, 30, 1, 5], [352, 30, 2, 3]]}, "dur": 0.1},
                                  {"setup": {"mprobe": [352, 30, 352, 30]}, "dur": 0.1}])
            assert ack["mprobe"][0]["items"] == {"1": 5, "2": 3}, ack["mprobe"]
            ack, _ = camera.play([{"setup": {"unstock": [[352, 30, 1, 2], [352, 30, 2, 0], [352, 30, 7, 1]]},
                                   "dur": 0.1}, {"setup": {"mprobe": [352, 30, 352, 30]}, "dur": 0.1}])
            assert ack["probe"]["unstock"] == [0, 0, 1] and ack["mprobe"][0]["items"] == {"1": 3}, ack
            camera.play([{"setup": {"unbuild": [[352, 30]]}, "dur": 0.1}])
            # Пианино в mprobe: нота и сколько раз прозвучало — съёмка мелодии сверяет их с игрой.
            ack, _ = camera.play([{"setup": {"build": [[352, 30, "Piano", 2]]}, "dur": 0.1},
                                  {"setup": {"mprobe": [352, 30, 352, 30]}, "dur": 0.1}])
            piano = ack["mprobe"][0]
            assert (piano["kind"], piano["dir"], piano["plays"]) == ("Piano", 2, 0), ack["mprobe"]
            camera.play([{"setup": {"unbuild": [[352, 30]]}, "dur": 0.1}])
            # Пруд съёмки: каменная чаша с водой, pond выпускает в неё рыб, удочка на берегу видит их в mprobe.
            # Чаша 6 × 4 клетки воды держит 12 рыб (по рыбе на две клетки); в клетке без воды pond отвечает [].
            stone, water, air = 1, 13, 0      # номера тайлов из IDs.T
            ack, _ = camera.play([{"setup": {"fill": [349, 20, 357, 25, stone]}, "dur": 0.1},
                                  {"setup": {"fill": [351, 21, 356, 24, water]}, "dur": 0.1},
                                  {"setup": {"fill": [349, 20, 357, 20, air]}, "dur": 0.1},
                                  {"setup": {"pond": [[353, 22, 7], [349, 19, 3]]}, "dur": 0.1}])
            assert ack["probe"]["pond"] == [[7, 12, 24], []], ack["probe"]
            ack, _ = camera.play([{"setup": {"build": [[350, 20, "Rod"]]}, "dur": 2.4},
                                  {"setup": {"mprobe": [350, 20, 350, 20]}, "dur": 0.1}])
            rod = ack["mprobe"][0]
            assert (rod["kind"], rod["cast"], rod["fish_n"], rod["fish_cap"]) == ("Rod", 0, 7, 12), ack["mprobe"]
            camera.play([{"setup": {"unbuild": [[350, 20]]}, "dur": 0.1},
                         {"setup": {"fill": [349, 20, 357, 25, air]}, "dur": 0.1}])
            # Раздатчик в mprobe: сколько выдал, сколько раз ждал, пока заберут прежний предмет, и сколько раз
            # сундук был пуст. Пол под носиком нужен, чтобы выданное лежало перед ним, а не падало вниз.
            camera.play([{"setup": {"fill": [349, 24, 357, 24, stone]}, "dur": 0.1},
                         {"setup": {"build": [[350, 23, "Ember", 0, 2], [351, 23, "Lever"],
                                              [352, 23, "Dispenser", 0], [352, 22, "Chest"]]}, "dur": 0.1},
                         {"setup": {"stock": [[352, 22, 1, 2]], "machine_set": [[350, 23, {"coal": 8}]]}, "dur": 0.4}])

            def feeder(switch=None, wait=0.1):
                """Щёлкнуть рычагом перед раздатчиком (None — не трогать) и прочитать его счётчики."""
                steps = [{"setup": {"machine_set": [[351, 23, {"on": switch}]]}, "dur": wait}] if switch is not None else []
                reply, _ = camera.play(steps + [{"setup": {"mprobe": [352, 23, 352, 23]}, "dur": 0.1}])
                machine = reply["mprobe"][0]
                return machine["given"], machine["waits"], machine["misses"]

            assert feeder() == (0, 0, 0)
            assert feeder(True, 1.2) == (1, 0, 0), "луч зажёгся — раздатчик выдал один предмет"
            feeder(False, 0.6)
            assert feeder(True, 1.0) == (1, 1, 0), "прежний предмет лежит у носика — раздатчик ждёт"
            camera.play([{"setup": {"unstock": [[352, 22, 1, 1]]}, "dur": 0.1}])
            feeder(False, 0.6)
            assert feeder(True, 1.0) == (1, 1, 1), "сундук пуст — раздатчик щёлкнул вхолостую"
            # Коллектор в mprobe: открыто ли над ним небо. Камень над ним — небо закрыто.
            ack, _ = camera.play([{"setup": {"build": [[356, 23, "Collector", 0]]}, "dur": 0.1},
                                  {"setup": {"set": [[356, 21, stone]]}, "dur": 0.8},
                                  {"setup": {"mprobe": [356, 23, 356, 23]}, "dur": 0.1}])
            assert ack["mprobe"][0]["sky_open"] is False, ack["mprobe"]
            camera.play([{"setup": {"unbuild": [[350, 23], [351, 23], [352, 23], [352, 22], [356, 23]]}, "dur": 0.1},
                         {"setup": {"fill": [349, 20, 357, 25, air]}, "dur": 0.1}])
            check_dots(camera)
            check_glow(camera)
            check_lines(camera)
            check_sprites(camera)
            check_boards(camera)
            check_codes(camera)
            check_flows(camera)
            check_venns(camera)
            check_tags(camera)
            check_cat_pen(camera)
            check_folk(camera, tmp)
            check_arc(camera)
            check_say_style(camera)
            check_say_plan(camera)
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
        check_npc_hide(camera, coop)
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
