"""Проверки службы головы соседей (tools/server/keeper_head.py, ADR-009, этап К3г).

Модель тут не зовётся: её изображает функция или маленький сервер на 127.0.0.1.
"""

import datetime
import http.server
import json
import random
import socket
import tempfile
import threading
import time
import types
import unittest
from pathlib import Path

import keeper_head
from keeper_head import ModelError, Reply, Settings

# Служба пишет в журнал systemd строкой на каждую просьбу: в прогоне проверок это шум.
keeper_head.print = lambda *_args, **_kwargs: None

GOOD = {"name": "Башенка", "note": "Сложил башенку.", "rows": ["..G..", ".SGS.", ".S.S.", "SSSSS"],
        "legend": {"S": "STONE", "G": "GLASS"}}
FLOATING = {"name": "Облако", "rows": ["SSS", "...", "SSS", "SSS"], "legend": {"S": "STONE"}}
NOON = datetime.datetime(2026, 12, 10, 12, 0, 0).timestamp()


def raw_ask(seq=1, width=12, height=8, keys=("RUBBER", "STONE", "GLASS", "LOG"), built=("Беседка", "Батут"),
            error="", players=1, have=None):
    """Просьба в том виде, в каком её кладёт мир (KeeperHead.ask). have — сколько каких блоков есть."""
    ask = {
        "v": 1, "seq": seq, "t": int(NOON), "kind": "build",
        "world": {"id": "glade", "title": "Поляна Попрыгуна", "biome": "meadow", "day": 3, "players": players},
        "keeper": {"name": "Попрыгун", "prompt": "Ты весёлый котик. Любишь батуты и башенки."},
        "site": {"w": width, "h": height},
        "palette": [{"key": key, "name": {"RUBBER": "Резина", "STONE": "Камень"}.get(key, key.title())} for key in keys],
        "examples": [{"name": "Батут", "rows": ["S.......S", "SRRRRRRRS"], "legend": {"R": "RUBBER", "S": "STONE"}}],
        "built": list(built),
    }
    for entry in ask["palette"]:
        if have is not None and entry["key"] in have:
            entry["have"] = have[entry["key"]]
    if error:
        ask["error"] = error
    return ask


def ask_of(**options):
    return keeper_head.normalise_ask(raw_ask(**options))


def settings(folder=".", **options):
    base = {"links": Path(folder), "key": "test-key", "per_day": 60, "per_hour": 8}
    base.update(options)
    return Settings(**base)


class Scripted:
    """Модель по сценарию: отдаёт ответы по очереди и помнит, что у неё спросили."""

    def __init__(self, *replies):
        self.replies = list(replies)
        self.asked = []

    def __call__(self, _settings, messages):
        self.asked.append(messages)
        reply = self.replies.pop(0)
        if isinstance(reply, Exception):
            raise reply
        text = reply if isinstance(reply, str) else json.dumps(reply, ensure_ascii=False)
        return Reply(text=text, prompt_tokens=700, completion_tokens=2000, reasoning_tokens=1800, seconds=12.5)


class CheckTests(unittest.TestCase):
    def test_good_drawing_is_normalised(self):
        error, drawing = keeper_head.check_build(
            {"rows": ["S S", "SGS", "SSS"], "legend": {"S": "stone", "G": "GLASS", "X": "LOG"}}, ask_of())
        self.assertEqual(error, "")
        self.assertEqual(drawing["rows"], ["S.S", "SGS", "SSS"])
        # Символ, которого нет в рисунке, в ответ не идёт.
        self.assertEqual(drawing["legend"], {"S": "STONE", "G": "GLASS"})

    def test_ragged_rows_are_padded(self):
        error, drawing = keeper_head.check_build({"rows": ["S", "SSS", "SSSSS"], "legend": {"S": "STONE"}}, ask_of())
        self.assertEqual((error, drawing["rows"]), ("", ["S....", "SSS..", "SSSSS"]))

    def test_trailing_air_does_not_make_the_drawing_wider(self):
        """Лишние точки в конце строки — частая ошибка модели: рисунок от них шире не становится."""
        rows = ["..S" + "." * 20, "SSSSSSSSSSSS....", "SSSSSSSSSSSS"]
        error, drawing = keeper_head.check_build({"rows": rows, "legend": {"S": "STONE"}}, ask_of())
        self.assertEqual((error, drawing["rows"]), ("", ["..S.........", "SSSSSSSSSSSS", "SSSSSSSSSSSS"]))

    def test_same_refusals_as_the_world(self):
        """Те же случаи и те же слова, что в сценарии keeper_head (KeeperHead.check)."""
        cases = {
            "rows": {"rows": "SSS", "legend": {"S": "STONE"}},
            "legend:": {"rows": ["SSS", "SSS"], "legend": ["STONE"]},
            "строк": {"rows": ["S"] * 9, "legend": {"S": "STONE"}},
            "символов": {"rows": ["S" * 13], "legend": {"S": "STONE"}},
            "«LAVA»": {"rows": ["SSS", "SLS"], "legend": {"S": "STONE", "L": "LAVA"}},
            "без legend": {"rows": ["SSS", "SXS"], "legend": {"S": "STONE"}},
            "не меньше": {"rows": ["SS", "SS"], "legend": {"S": "STONE"}},
            "нижняя строка": {"rows": ["SSS", "SSS", "..."], "legend": {"S": "STONE"}},
            "висит": {"rows": ["S....", ".....", "SSSSS", "SSSSS"], "legend": {"S": "STONE"}},
            "один символ": {"rows": ["SSS", "SSS"], "legend": {"SS": "STONE"}},
        }
        for part, plan in cases.items():
            with self.subTest(part=part):
                error, drawing = keeper_head.check_build(plan, ask_of())
                self.assertIn(part, error)
                self.assertEqual(drawing, {})
        self.assertNotEqual(keeper_head.check_build("башня", ask_of())[0], "")

    def test_not_more_blocks_than_the_keeper_has(self):
        """Из воздуха сосед не строит: блоков каждого вида в рисунке — не больше, чем у него есть."""
        wall = {"rows": ["SSSS", "SSSS"], "legend": {"S": "STONE"}}
        poor = ask_of(have={"STONE": 3, "GLASS": 50})
        error, drawing = keeper_head.check_build(wall, poor)
        self.assertIn("STONE в рисунке 8", error)
        self.assertIn("только 3", error)
        self.assertEqual(drawing, {})
        self.assertEqual(keeper_head.check_build(wall, ask_of(have={"STONE": 8}))[0], "")
        # −1 — сколько угодно: блок ставится даром; нет числа в просьбе — то же самое.
        self.assertEqual(keeper_head.check_build(wall, ask_of(have={"STONE": -1}))[0], "")
        self.assertEqual(keeper_head.check_build(wall, ask_of())[0], "")

    def test_arch_and_diagonal_do_not_hang(self):
        for rows in (["SSSSS", "S...S", "S...S"], ["..S", ".S.", "S..", "SSS"]):
            self.assertEqual(keeper_head.check_build({"rows": rows, "legend": {"S": "STONE"}}, ask_of())[0], "")


class AskTests(unittest.TestCase):
    def test_ask_is_cleaned_and_clamped(self):
        raw = raw_ask(width=200, height=1)
        raw["keeper"]["prompt"] = "мяу " * 400
        raw["built"] = ["Постройка %d" % number for number in range(40)]
        raw["palette"].append({"key": "STONE", "name": "повтор"})
        raw["examples"].append({"name": "Чужое", "rows": ["XX"], "legend": {"X": "LAVA"}})
        raw["examples"].append({"name": "Высокое", "rows": ["S"] * 5, "legend": {"S": "STONE"}})
        ask = keeper_head.normalise_ask(raw)
        self.assertEqual(ask["site"], {"w": 24, "h": 4})
        self.assertEqual(len(ask["keeper"]["prompt"]), keeper_head.PROMPT_MAX)
        self.assertEqual(len(ask["built"]), keeper_head.BUILT_MAX)
        self.assertEqual(ask["built"][-1], "Постройка 39")
        self.assertEqual([entry["key"] for entry in ask["palette"]], ["RUBBER", "STONE", "GLASS", "LOG"])
        # Пример с блоком не из списка и пример выше площадки отброшены.
        self.assertEqual([example["name"] for example in ask["examples"]], ["Батут"])

    def test_not_a_build_request(self):
        for broken in (None, [], {"kind": "chat", "seq": 1}, {"kind": "build", "seq": 0, "palette": [{"key": "STONE"}]},
                       {"kind": "build", "seq": 3, "palette": []}, {"kind": "build", "seq": "первый"},
                       {"kind": "build", "seq": 2, "site": "большая", "palette": [{"key": "STONE"}]}):
            self.assertIsNone(keeper_head.normalise_ask(broken), broken)

    def test_prompt_has_what_the_model_needs_and_no_players(self):
        messages = keeper_head.build_messages(ask_of(), ["маяк", "мост", "ракета"])
        system, user = messages[0]["content"], messages[1]["content"]
        self.assertIn("Попрыгун", system)
        self.assertIn("Поляна Попрыгуна", system)
        self.assertIn("Любишь батуты и башенки", system)
        for part in ("не больше 12 символов", "не больше 8 строк", "RUBBER — Резина", "STONE — Камень",
                     "Уже построено: Беседка, Батут", "маяк, мост, ракета", "SRRRRRRRS", "Ответь только JSON"):
            self.assertIn(part, user)
        self.assertNotIn("Прошлый рисунок", user)
        # Сколько чего есть — в запросе: резины мало, камень он добудет сам, панель ставится даром.
        counted = keeper_head.build_messages(ask_of(have={"RUBBER": 16, "STONE": 104, "GLASS": -1}), [])[1]["content"]
        for part in ("каждого — не больше, чем у тебя есть", "RUBBER — Резина: есть 16", "STONE — Камень: есть 104",
                     "GLASS — Glass: сколько угодно", "LOG — Log: сколько угодно"):
            self.assertIn(part, counted)
        # Об игроках модель не знает ничего: ни числа, ни имён.
        self.assertNotIn("players", system + user)
        fixed = keeper_head.build_messages(ask_of(error="висит в воздухе блоков: 3"), [])[1]["content"]
        self.assertIn("Прошлый рисунок не подошёл: висит в воздухе блоков: 3", fixed)

    def test_free_farms_reach_the_model_without_names(self):
        """Ничьи фермы (хозяин не приходил дольше срока): что и где — в запросе; не больше FREE_MAX."""
        plain = keeper_head.build_messages(ask_of(), [])[1]["content"]
        self.assertNotIn("ничьё хозяйство", plain)
        raw = raw_ask()
        raw["world"]["free"] = [
            {"what": "сундук ×3, копилка", "where": "40 кл. вправо, 6 кл. вверх от поста", "n": 4},
            {"what": "нора червя", "where": "", "n": 1},
            {"what": "", "where": "нигде"}, "мусор", {"what": 7},
        ] + [{"what": f"сундук {number}", "where": "далеко"} for number in range(8)]
        ask = keeper_head.normalise_ask(raw)
        self.assertEqual(len(ask["world"]["free"]), keeper_head.FREE_MAX)
        self.assertEqual(ask["world"]["free"][0], {"what": "сундук ×3, копилка", "where": "40 кл. вправо, 6 кл. вверх от поста"})
        user = keeper_head.build_messages(ask, [])[1]["content"]
        for part in ("ничьё хозяйство", "сундук ×3, копилка (40 кл. вправо, 6 кл. вверх от поста)", "нора червя;",
                     "новую жизнь"):
            self.assertIn(part, user)

    def test_prompt_without_examples_uses_blocks_of_this_world(self):
        raw = raw_ask(keys=("ICE",))
        raw["examples"] = []
        user = keeper_head.build_messages(keeper_head.normalise_ask(raw), [])[1]["content"]
        self.assertIn('"A": "ICE"', user)
        self.assertNotIn("LIGHT_CRYSTAL", user)


class ReplyTests(unittest.TestCase):
    def test_json_is_found_in_the_reply(self):
        body = json.dumps(GOOD, ensure_ascii=False)
        for text in (body, "<think>сначала башня {не json}</think>\n\n" + body, "```json\n" + body + "\n```",
                     "Вот постройка:\n" + body + "\nНадеюсь, понравится!"):
            self.assertEqual(keeper_head.parse_reply(text), GOOD)
        for text in ("", "башня", "{не json}", "[1, 2]", "<think>" + body + "</think>"):
            self.assertIsNone(keeper_head.parse_reply(text))

    def test_names(self):
        self.assertEqual(keeper_head.clean_name("  «Башня\nс окном!»  ", [], 7), "Башня с окном")
        self.assertEqual(keeper_head.clean_name("Подвесной мост с фонарями и флажками", [], 7), "Подвесной мост")
        self.assertEqual(keeper_head.clean_name("Tower <b>", [], 7), "Постройка 7")
        self.assertEqual(keeper_head.clean_name(None, [], 7), "Постройка 7")
        self.assertEqual(keeper_head.clean_name("Башня", ["башня", "Мост"], 7), "Башня 2")
        self.assertEqual(keeper_head.clean_name("Башня", ["Башня", "Башня 2"], 7), "Башня 3")
        self.assertEqual(keeper_head.clean_name("Очень высокая башня часов", ["Очень высокая башня"], 7),
                         "Очень высокая башня 2")
        crowded = keeper_head.clean_name("Смотровая вышка у причала", ["Смотровая вышка у причала"], 7)
        self.assertLessEqual(len(crowded), keeper_head.NAME_MAX)


class LotteryTests(unittest.TestCase):
    def test_every_drawing_passes_the_check(self):
        names = set()
        shapes = set()
        for width in range(keeper_head.SITE_MIN[0], keeper_head.SITE_MAX[0] + 1, 3):
            for height in range(keeper_head.SITE_MIN[1], keeper_head.SITE_MAX[1] + 1, 2):
                for keys in (("ICE",), ("ICE", "SNOW"), ("RUBBER", "STONE", "GLASS", "LOG", "ICE")):
                    ask = ask_of(width=width, height=height, keys=keys)
                    for seed in range(20):
                        build = keeper_head.lottery_build(ask, random.Random(seed))
                        self.assertEqual(keeper_head.check_build(build, ask)[0], "", (width, height, keys, seed, build))
                        names.add(build["name"])
                        shapes.add(tuple(build["rows"]))
        # Жребий — не одна и та же стенка: все восемь заготовок в деле и рисунков много.
        self.assertEqual(len(names), len(keeper_head.TEMPLATES))
        self.assertGreater(len(shapes), 40)

    def test_lottery_builds_from_what_the_keeper_has(self):
        """Жребий тоже не строит из воздуха: блоки — по запасу, а мало блоков — постройка меньше."""
        for have in ({"RUBBER": 0, "STONE": 400, "GLASS": 0, "LOG": 0}, {"RUBBER": 9, "STONE": 14, "GLASS": 3, "LOG": 6},
                     {"RUBBER": 0, "STONE": 0, "GLASS": -1, "LOG": 2}):
            ask = ask_of(width=16, height=10, have=have)
            for seed in range(40):
                build = keeper_head.lottery_build(ask, random.Random(seed))
                self.assertEqual(keeper_head.check_build(build, ask)[0], "", (have, seed, build))
                for symbol, key in build["legend"].items():
                    spent = sum(row.count(symbol) for row in build["rows"])
                    self.assertTrue(have[key] < 0 or spent <= have[key], (have, seed, build))

    def test_every_template_fits_the_smallest_and_the_largest_site(self):
        for template in keeper_head.TEMPLATES:
            for size in (keeper_head.SITE_MIN, keeper_head.SITE_MAX, (16, 10)):
                for seed in range(10):
                    _name, grid = template(random.Random(seed), size[0], size[1])
                    rows = ["".join(row) for row in grid]
                    legend = {symbol: "STONE" for symbol in "ABC"}
                    ask = ask_of(width=size[0], height=size[1])
                    self.assertEqual(keeper_head.check_build({"rows": rows, "legend": legend}, ask)[0], "",
                                     (template.__name__, size, seed, rows))


class AnswerTests(unittest.TestCase):
    def answer(self, model, state=None, now=NOON, **options):
        ask_options = {key: options.pop(key) for key in ("seq", "error", "players", "built") if key in options}
        state = {} if state is None else state
        outcome = keeper_head.answer(ask_of(**ask_options), settings(**options), state, random.Random(1), call=model, now=now)
        return outcome, state

    def test_model_drawing_goes_to_the_world(self):
        model = Scripted(GOOD)
        outcome, state = self.answer(model)
        self.assertEqual(outcome.plan, {"v": 1, "seq": 1, "kind": "build", "by": "MiniMax-M4", "name": "Башенка",
                                        "note": "Сложил башенку.", "rows": GOOD["rows"], "legend": GOOD["legend"]})
        self.assertEqual(len(model.asked), 1)
        self.assertEqual((state["calls"], state["tokens"], len(state["hour"])), (1, 2700, 1))
        self.assertEqual(outcome.record["by"], "model")
        self.assertEqual(outcome.record["calls"][0]["reasoning_tokens"], 1800)
        self.assertNotIn("why_lottery", outcome.record)

    def test_bad_drawing_is_asked_again_with_the_reason(self):
        model = Scripted(FLOATING, GOOD)
        outcome, state = self.answer(model)
        self.assertEqual(outcome.plan["name"], "Башенка")
        self.assertEqual(state["calls"], 2)
        self.assertNotIn("Прошлый рисунок", model.asked[0][1]["content"])
        self.assertIn("Прошлый рисунок не подошёл: висит в воздухе блоков: 3", model.asked[1][1]["content"])
        self.assertIn("висит", outcome.record["calls"][0]["rejected"])

    def test_two_bad_drawings_then_lottery(self):
        model = Scripted(FLOATING, "я не умею рисовать")
        outcome, state = self.answer(model)
        self.assertEqual(outcome.plan["by"], "lottery")
        self.assertEqual(state["calls"], 2)
        self.assertEqual(len(model.asked), 2)
        self.assertIn("не прошёл проверку", outcome.record["why_lottery"])
        self.assertEqual(keeper_head.check_build(outcome.plan, ask_of())[0], "")
        self.assertEqual(outcome.plan["note"], "")

    def test_world_asks_again_and_the_reason_reaches_the_model(self):
        model = Scripted(GOOD)
        self.answer(model, seq=2, error="legend: «LAVA» — такого блока в списке нет")
        self.assertIn("Прошлый рисунок не подошёл: legend: «LAVA»", model.asked[0][1]["content"])

    def test_name_is_not_repeated(self):
        outcome, _state = self.answer(Scripted(GOOD), built=["Беседка", "Башенка"])
        self.assertEqual(outcome.plan["name"], "Башенка 2")

    def test_no_model_without_key_dry_or_players(self):
        for options, reason in (({"key": ""}, "нет ключа"), ({"dry": True}, "--dry"), ({"players": 0}, "никого")):
            with self.subTest(options=options):
                model = Scripted()
                outcome, state = self.answer(model, **options)
                self.assertEqual((outcome.plan["by"], model.asked, state.get("calls", 0)), ("lottery", [], 0))
                self.assertIn(reason, outcome.record["why_lottery"])
                self.assertEqual(keeper_head.check_build(outcome.plan, ask_of())[0], "")

    def test_day_limit(self):
        state = {}
        for seq in (1, 2):
            outcome, state = self.answer(Scripted(GOOD), state=state, seq=seq, per_day=2)
            self.assertEqual(outcome.record["by"], "model")
        model = Scripted()
        outcome, state = self.answer(model, state=state, seq=3, per_day=2)
        self.assertEqual((outcome.plan["by"], model.asked), ("lottery", []))
        self.assertIn("предел в сутки (2)", outcome.record["why_lottery"])
        # Новые сутки — счёт с нуля.
        outcome, state = self.answer(Scripted(GOOD), state=state, seq=4, per_day=2, now=NOON + 86400)
        self.assertEqual((outcome.record["by"], state["calls"]), ("model", 1))

    def test_hour_limit(self):
        state = {}
        for seq in (1, 2, 3):
            self.answer(Scripted(GOOD), state=state, seq=seq, per_hour=3, now=NOON + seq * 60)
        model = Scripted()
        outcome, state = self.answer(model, state=state, seq=4, per_hour=3, now=NOON + 600)
        self.assertEqual((outcome.plan["by"], model.asked), ("lottery", []))
        self.assertIn("предел в час (3)", outcome.record["why_lottery"])
        # Час прошёл — можно снова.
        outcome, state = self.answer(Scripted(GOOD), state=state, seq=5, per_hour=3, now=NOON + 3700)
        self.assertEqual(outcome.record["by"], "model")

    def test_retry_counts_against_the_limit(self):
        model = Scripted(FLOATING)
        outcome, state = self.answer(model, per_day=1)
        self.assertEqual((outcome.plan["by"], state["calls"], len(model.asked)), ("lottery", 1, 1))

    def test_api_failure_means_lottery_and_a_pause(self):
        state = {}
        outcome, state = self.answer(Scripted(ModelError("HTTP 500: упал")), state=state)
        self.assertEqual(outcome.plan["by"], "lottery")
        self.assertIn("модель не ответила: HTTP 500", outcome.record["why_lottery"])
        self.assertEqual(outcome.record["calls"][0]["error"], "HTTP 500: упал")
        model = Scripted()
        outcome, state = self.answer(model, state=state, seq=2, now=NOON + 60)
        self.assertEqual((outcome.plan["by"], model.asked), ("lottery", []))
        self.assertIn("пауза", outcome.record["why_lottery"])
        outcome, state = self.answer(Scripted(GOOD), state=state, seq=3, now=NOON + keeper_head.COOLDOWN_SEC + 1)
        self.assertEqual(outcome.record["by"], "model")


    def test_thinking_to_the_limit_costs_tokens_but_gives_no_pause(self):
        """Модель думала до потолка и не ответила: токены в счёт, постройка — жребием, паузы нет."""
        spent = Reply(text="", prompt_tokens=800, completion_tokens=16000, reasoning_tokens=16000, seconds=170.0)
        state = {}
        outcome, state = self.answer(Scripted(ModelError("пустой ответ (finish_reason=length, токенов 16000)", spent=spent)),
                                     state=state)
        self.assertEqual(outcome.plan["by"], "lottery")
        self.assertEqual((state["calls"], state["tokens"]), (1, 16800))
        self.assertNotIn("cooldown", state)
        self.assertEqual(outcome.record["calls"][0]["completion_tokens"], 16000)
        outcome, state = self.answer(Scripted(GOOD), state=state, seq=2, now=NOON + 60)
        self.assertEqual(outcome.record["by"], "model")


class FolderTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.links = Path(self.temp.name)
        self.world = self.links / "keepers" / "glade"
        self.world.mkdir(parents=True)
        self.addCleanup(self.temp.cleanup)

    def put_ask(self, **options):
        (self.world / "ask.json").write_text(json.dumps(raw_ask(**options), ensure_ascii=False), encoding="utf-8")

    def test_plan_state_and_journal(self):
        self.put_ask()
        model = Scripted(GOOD, GOOD)
        self.assertEqual(keeper_head.run_once(settings(self.links), random.Random(1), call=model), 1)
        plan = json.loads((self.world / "plan.json").read_text(encoding="utf-8"))
        self.assertEqual((plan["seq"], plan["name"], plan["rows"]), (1, "Башенка", GOOD["rows"]))
        self.assertFalse((self.world / "plan.json.tmp").exists())
        # Та же просьба второй раз не отвечается: модель не зовём.
        self.assertEqual(keeper_head.run_once(settings(self.links), random.Random(1), call=model), 0)
        self.assertEqual(len(model.asked), 1)
        self.put_ask(seq=2, built=("Беседка", "Батут", "Башенка"))
        self.assertEqual(keeper_head.run_once(settings(self.links), random.Random(1), call=model), 1)
        plan = json.loads((self.world / "plan.json").read_text(encoding="utf-8"))
        self.assertEqual((plan["seq"], plan["name"]), (2, "Башенка 2"))
        state = json.loads((self.world / "head_state.json").read_text(encoding="utf-8"))
        self.assertEqual((state["answered"], state["calls"]), (2, 2))
        journal = [json.loads(line) for line in (self.world / "journal.jsonl").read_text(encoding="utf-8").splitlines()]
        self.assertEqual([(line["world"], line["seq"], line["by"], line["day_calls"]) for line in journal],
                         [("glade", 1, "model", 1), ("glade", 2, "model", 2)])
        self.assertEqual(journal[0]["note"], "Сложил башенку.")
        self.assertEqual(journal[0]["calls"][0]["prompt_tokens"], 700)

    def test_half_written_or_foreign_ask_is_skipped(self):
        (self.world / "ask.json").write_text('{"v": 1, "seq": 5, "kind": "bu', encoding="utf-8")
        self.assertEqual(keeper_head.run_once(settings(self.links), random.Random(1), call=Scripted()), 0)
        (self.world / "ask.json").write_text('{"v": 1, "seq": 5, "kind": "chat"}', encoding="utf-8")
        self.assertEqual(keeper_head.run_once(settings(self.links), random.Random(1), call=Scripted()), 0)
        self.assertFalse((self.world / "plan.json").exists())

    def test_one_broken_world_does_not_stop_the_others(self):
        self.put_ask()
        other = self.links / "keepers" / "yard"
        other.mkdir()
        raw = raw_ask(seq=9)
        raw["world"]["title"] = "Заводной двор"
        (other / "ask.json").write_text(json.dumps(raw, ensure_ascii=False), encoding="utf-8")

        def model(_settings, messages):
            if "Поляна" in messages[0]["content"]:
                raise RuntimeError("сломалось")
            return Reply(text=json.dumps(GOOD, ensure_ascii=False))

        self.assertEqual(keeper_head.run_once(settings(self.links), random.Random(1), call=model), 1)
        self.assertTrue((other / "plan.json").exists())
        self.assertFalse((self.world / "plan.json").exists())

    def test_no_keepers_folder(self):
        self.assertEqual(keeper_head.pending_worlds(self.links / "нет такой"), [])

    def test_journal_is_rotated(self):
        (self.world / "journal.jsonl").write_text("x" * (keeper_head.JOURNAL_MAX_BYTES + 1), encoding="utf-8")
        keeper_head.append_journal(self.world, {"seq": 1})
        self.assertTrue((self.world / "journal.1.jsonl").exists())
        self.assertEqual((self.world / "journal.jsonl").read_text(encoding="utf-8"), '{"seq": 1}\n')


class FakeApi(http.server.BaseHTTPRequestHandler):
    """MiniMax на 127.0.0.1: помнит запрос и отвечает тем, что велели."""

    seen = []
    status = 200
    body = {}
    delay = 0.0

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        FakeApi.seen.append({"path": self.path, "auth": self.headers.get("Authorization"),
                             "body": json.loads(self.rfile.read(length).decode("utf-8"))})
        time.sleep(FakeApi.delay)
        payload = json.dumps(FakeApi.body, ensure_ascii=False).encode("utf-8")
        try:
            self.send_response(FakeApi.status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
        except OSError:
            pass                             # спросивший не дождался ответа и ушёл

    def log_message(self, *_args):
        pass


class ApiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeApi)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.url = "http://127.0.0.1:%d/v1" % cls.server.server_address[1]

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        FakeApi.seen = []
        FakeApi.status = 200
        FakeApi.delay = 0.0
        FakeApi.body = {
            "model": "MiniMax-M3",
            "choices": [{"finish_reason": "stop", "message": {"role": "assistant", "content": json.dumps(GOOD, ensure_ascii=False),
                                                              "reasoning_content": "думаю"}}],
            "usage": {"prompt_tokens": 744, "completion_tokens": 2028, "completion_tokens_details": {"reasoning_tokens": 1904}},
            "base_resp": {"status_code": 0, "status_msg": ""},
        }

    def call(self, **options):
        return keeper_head.call_minimax(settings(base_url=self.url, timeout=5, **options),
                                        [{"role": "user", "content": "нарисуй"}])

    def test_request_and_reply(self):
        reply = self.call(key="secret-123", effort="high")
        self.assertEqual(keeper_head.parse_reply(reply.text), GOOD)
        self.assertEqual((reply.prompt_tokens, reply.completion_tokens, reply.reasoning_tokens), (744, 2028, 1904))
        sent = FakeApi.seen[0]
        self.assertEqual(sent["path"], "/v1/chat/completions")
        self.assertEqual(sent["auth"], "Bearer secret-123")
        self.assertEqual(sent["body"], {"model": "MiniMax-M4", "messages": [{"role": "user", "content": "нарисуй"}],
                                        "max_completion_tokens": keeper_head.DEFAULT_MAX_TOKENS, "reasoning_split": True,
                                        "reasoning_effort": "high"})

    def test_m4_low_by_default(self):
        self.call()
        body = FakeApi.seen[0]["body"]
        self.assertEqual((body["model"], body["reasoning_effort"]), ("MiniMax-M4", "low"))

    def test_no_effort_when_empty(self):
        self.call(model="MiniMax-M3", effort="")
        self.assertNotIn("reasoning_effort", FakeApi.seen[0]["body"])

    def test_failures_are_model_errors(self):
        FakeApi.status = 500
        with self.assertRaisesRegex(ModelError, "HTTP 500"):
            self.call()
        FakeApi.status = 200
        FakeApi.body = {"base_resp": {"status_code": 1008, "status_msg": "insufficient balance"}, "choices": []}
        with self.assertRaisesRegex(ModelError, "отказ API 1008: insufficient balance"):
            self.call()
        FakeApi.body = {"choices": [{"finish_reason": "length", "message": {"content": ""}}],
                        "usage": {"prompt_tokens": 800, "completion_tokens": 16000}}
        with self.assertRaisesRegex(ModelError, "пустой ответ .*length") as caught:
            self.call()
        # Токены ушли, хоть ответа и нет: служба их посчитает.
        self.assertEqual(caught.exception.spent.completion_tokens, 16000)
        FakeApi.body = {"choices": []}
        with self.assertRaisesRegex(ModelError, "нет choices"):
            self.call()

    def test_no_connection(self):
        # Порт, на котором точно никто не слушает: заняли и тут же отпустили.
        probe = socket.socket()
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
        probe.close()
        with self.assertRaisesRegex(ModelError, "нет связи"):
            keeper_head.call_minimax(settings(base_url="http://127.0.0.1:%d/v1" % port, timeout=2), [])

    def kind_of_failure(self) -> str:
        with self.assertRaises(ModelError) as caught:
            self.call()
        return caught.exception.kind

    def test_failure_says_what_kind_it_is(self):
        # По виду отказа модератор решает, звать ли запасного поставщика (moderator.Providers).
        for status, kind in ((429, "limit"), (402, "limit"), (401, "auth"), (403, "auth"), (404, "request"),
                             (400, "request"), (500, "server"), (503, "server")):
            FakeApi.status = status
            self.assertEqual(self.kind_of_failure(), kind, status)
        FakeApi.status = 200
        for code, said, kind in ((1008, "insufficient balance", "limit"), (1002, "", "limit"), (2056, "usage limit exceeded", "limit"),
                                 (1004, "login fail", "auth"), (2049, "invalid api key", "auth"), (2013, "invalid params", "api")):
            FakeApi.body = {"base_resp": {"status_code": code, "status_msg": said}, "choices": []}
            self.assertEqual(self.kind_of_failure(), kind, code)
        FakeApi.body = {"choices": []}
        self.assertEqual(self.kind_of_failure(), "api")
        FakeApi.body = ["не объект"]
        self.assertEqual(self.kind_of_failure(), "api")
        FakeApi.body = {"choices": [{"finish_reason": "length", "message": {"content": ""}}], "usage": {"completion_tokens": 9}}
        self.assertEqual(self.kind_of_failure(), "empty")

    def test_no_answer_in_time_is_a_timeout_not_a_broken_link(self):
        FakeApi.delay = 1.6
        with self.assertRaisesRegex(ModelError, "нет связи") as caught:
            keeper_head.call_minimax(settings(base_url=self.url, timeout=1), [])
        self.assertEqual(caught.exception.kind, "timeout")
        probe = socket.socket()
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
        probe.close()
        # Срок с запасом: Windows отказывает в соединении не сразу, а секунды через две.
        with self.assertRaises(ModelError) as refused:
            keeper_head.call_minimax(settings(base_url="http://127.0.0.1:%d/v1" % port, timeout=8), [])
        self.assertEqual(refused.exception.kind, "network")

    def test_reply_names_the_model_that_answered(self):
        self.assertEqual(self.call(model="MiniMax-M4").model, "MiniMax-M4")

    def spare(self, **options):
        base = {"base_url": self.url, "key": "spare-key-456", "model": "spare-fast", "max_tokens": 1200, "timeout": 5, "extra": {}}
        base.update(options)
        return types.SimpleNamespace(**base)

    def test_other_vendor_gets_a_plain_openai_request(self):
        reply = keeper_head.call_openai(self.spare(), [{"role": "user", "content": "суди"}])
        self.assertEqual((keeper_head.parse_reply(reply.text), reply.model, reply.prompt_tokens), (GOOD, "spare-fast", 744))
        sent = FakeApi.seen[0]
        self.assertEqual((sent["path"], sent["auth"]), ("/v1/chat/completions", "Bearer spare-key-456"))
        # Полей MiniMax (reasoning_split, max_completion_tokens) другому поставщику не шлём.
        self.assertEqual(sent["body"], {"model": "spare-fast", "messages": [{"role": "user", "content": "суди"}], "max_tokens": 1200})

    def test_other_vendor_extra_adds_and_removes_fields(self):
        extra = {"enable_thinking": False, "max_tokens": None, "max_completion_tokens": 900}
        keeper_head.call_openai(self.spare(extra=extra), [])
        self.assertEqual(FakeApi.seen[0]["body"], {"model": "spare-fast", "messages": [], "enable_thinking": False,
                                                   "max_completion_tokens": 900})

    def test_other_vendor_failures_have_kinds_too(self):
        FakeApi.status = 429
        with self.assertRaisesRegex(ModelError, "HTTP 429") as caught:
            keeper_head.call_openai(self.spare(), [])
        self.assertEqual(caught.exception.kind, "limit")

    def test_key_never_reaches_the_journal(self):
        with tempfile.TemporaryDirectory() as folder:
            world = Path(folder) / "keepers" / "glade"
            world.mkdir(parents=True)
            (world / "ask.json").write_text(json.dumps(raw_ask(), ensure_ascii=False), encoding="utf-8")
            keeper_head.run_once(settings(folder, base_url=self.url, key="secret-123", timeout=5), random.Random(1))
            written = "".join(path.read_text(encoding="utf-8") for path in world.iterdir())
            self.assertIn("Башенка", written)
            self.assertNotIn("secret-123", written)


class SettingsTests(unittest.TestCase):
    def test_defaults(self):
        # Решение владельца 11.12.2026 (#908, ADR-009 § 12): MiniMax-M4 с reasoning_effort=low.
        got, once = keeper_head.settings_from(["--links", "~/links"], env={})
        self.assertEqual((got.model, got.effort, got.per_day, got.per_hour, got.max_tokens, got.key, got.dry, once),
                         ("MiniMax-M4", "low", 60, 8, 16000, "", False, False))
        self.assertEqual(got.links, Path("~/links").expanduser())
        self.assertEqual(got.base_url, "https://api.minimax.io/v1")

    def test_environment_and_flags(self):
        env = {"MINIMAX_API_KEY": " ключ \n", "KEEPER_MODEL": "MiniMax-M4", "KEEPER_PER_DAY": "100",
               "KEEPER_PER_HOUR": "12", "KEEPER_EFFORT": "medium"}
        got, once = keeper_head.settings_from(["--links", "x", "--per-hour", "5", "--once", "--dry"], env=env)
        self.assertEqual((got.key, got.model, got.per_day, got.per_hour, got.effort, got.dry, once),
                         ("ключ", "MiniMax-M4", 100, 5, "medium", True, True))

    def test_effort_follows_the_model(self):
        # M3 думает сама: без KEEPER_EFFORT поле ей не идёт; M3.1-Flash понимает его — ей low.
        got, _ = keeper_head.settings_from(["--links", "x"], env={"KEEPER_MODEL": "MiniMax-M3"})
        self.assertEqual((got.model, got.effort), ("MiniMax-M3", ""))
        got, _ = keeper_head.settings_from(["--links", "x", "--model", "MiniMax-M3.1-Flash"], env={})
        self.assertEqual((got.model, got.effort), ("MiniMax-M3.1-Flash", "low"))

    def test_empty_effort_turns_it_off(self):
        got, _ = keeper_head.settings_from(["--links", "x"], env={"KEEPER_EFFORT": ""})
        self.assertEqual((got.model, got.effort), ("MiniMax-M4", ""))
        got, _ = keeper_head.settings_from(["--links", "x", "--effort", " medium "], env={"KEEPER_EFFORT": "low"})
        self.assertEqual(got.effort, "medium")


if __name__ == "__main__":
    unittest.main()
