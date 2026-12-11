"""Проверки службы-модератора (tools/server/moderator.py, ADR-014, этап М5).

Модель тут не зовётся: её изображает функция.
"""

import datetime
import json
import re
import tempfile
import unittest
from pathlib import Path

import moderator
from keeper_head import ModelError, Reply
from moderator import Settings

# Служба пишет в журнал systemd строкой на каждый кусок разговора: в прогоне проверок это шум.
moderator.print = lambda *_args, **_kwargs: None

NOON = datetime.datetime(2026, 12, 11, 12, 0, 0).timestamp()
POLICY = "ПОЛИТИКА: суди строки со знаком «>»."
CLEAN = {"violations": []}


def line(number, who, text, kind="text", stamp=NOON):
    return {"n": number, "t": stamp, "who": who, "kind": kind, "text": text}


def window(*lines, seq=1, world="glade"):
    return {"version": 1, "world": world, "seq": seq, "t": int(NOON), "mode": "advise", "lines": list(lines)}


def settings(folder=".", **options):
    base = {"links": Path(folder), "key": "test-key", "interval": 30.0}
    base.update(options)
    return Settings(**base)


def violation(who="И1", category="personal", confidence=0.9, why="спрашивает город"):
    return {"who": who, "category": category, "confidence": confidence, "why": why}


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
        return Reply(text=text, prompt_tokens=900, completion_tokens=300, reasoning_tokens=250, seconds=4.0)


class World:
    """Папка одного мира в созвездии."""

    def __init__(self, test, name="glade"):
        holder = tempfile.TemporaryDirectory()
        test.addCleanup(holder.cleanup)
        self.links = Path(holder.name)
        self.folder = self.links / "moderation" / name
        self.folder.mkdir(parents=True)

    def put(self, *lines, seq=1):
        (self.folder / "window.json").write_text(json.dumps(window(*lines, seq=seq), ensure_ascii=False), encoding="utf-8")

    def verdict(self):
        return moderator.read_json(self.folder / "verdict.json")

    def state(self):
        return moderator.read_json(self.folder / "mod_state.json") or {}

    def journal(self):
        path = self.folder / "journal.jsonl"
        if not path.exists():
            return []
        return [json.loads(row) for row in path.read_text(encoding="utf-8").splitlines() if row.strip()]


class WindowTests(unittest.TestCase):
    def test_good_window_is_kept(self):
        got = moderator.normalise_window(window(line(1, "a1", "привет"), line(2, "b2", "Привет!", kind="phrase")))
        self.assertEqual([(item["n"], item["who"], item["kind"], item["text"]) for item in got["lines"]],
                         [(1, "a1", "text", "привет"), (2, "b2", "phrase", "Привет!")])

    def test_garbage_is_not_a_window(self):
        for raw in (None, [], "окно", {"lines": "нет"}, {"world": "x"}):
            self.assertIsNone(moderator.normalise_window(raw))

    def test_bad_lines_are_dropped(self):
        got = moderator.normalise_window(window(
            line(1, "a1", "первая"),
            {"n": "два", "who": "a1", "text": "кривой номер"},
            line(1, "a1", "номер не вырос"),
            line(3, "", "нет говорящего"),
            line(4, "a1", "   "),
            "не словарь",
            line(5, "b/2;drop", "метка чистится"),
        ))
        self.assertEqual([(item["n"], item["who"]) for item in got["lines"]], [(1, "a1"), (5, "b2drop")])

    def test_text_is_one_bounded_line(self):
        got = moderator.normalise_window(window(line(1, "a1", "раз\nдва\tтри" + "!" * 500)))
        text = got["lines"][0]["text"]
        self.assertTrue(text.startswith("раз два три"))
        self.assertEqual(len(text), moderator.TEXT_MAX)

    def test_only_last_lines_are_kept(self):
        got = moderator.normalise_window(window(*[line(n, "a1", f"реплика {n}") for n in range(1, 200)]))
        self.assertEqual(len(got["lines"]), moderator.LINES_MAX)
        self.assertEqual(got["lines"][-1]["n"], 199)


class ContextTests(unittest.TestCase):
    def lines(self):
        return moderator.normalise_window(window(
            line(1, "a1", "привет"), line(2, "b2", "Привет!", kind="phrase"), line(3, "a1", "ты откуda?"),
            line(4, "b2", "Я тут!", kind="phrase")))["lines"]

    def test_new_text_makes_a_piece(self):
        context = moderator.pick_context(self.lines(), 2)
        self.assertEqual([(item["n"], item["new"]) for item in context], [(1, False), (2, False), (3, True), (4, True)])

    def test_phrases_alone_are_not_judged(self):
        self.assertEqual(moderator.pick_context(self.lines(), 3), [])

    def test_nothing_new(self):
        self.assertEqual(moderator.pick_context(self.lines(), 4), [])

    def test_players_become_numbered_names(self):
        rows, tokens = moderator.label_lines(moderator.pick_context(self.lines(), 0))
        self.assertEqual([row["who"] for row in rows], ["И1", "И2", "И1", "И2"])
        self.assertEqual(tokens, {"И1": "a1", "И2": "b2"})

    def test_model_sees_no_tokens(self):
        rows, _ = moderator.label_lines(moderator.pick_context(self.lines(), 2))
        messages = moderator.build_messages(POLICY, rows)
        whole = json.dumps(messages, ensure_ascii=False)
        self.assertNotIn("a1", whole)
        self.assertNotIn("b2", whole)
        self.assertEqual(messages[0], {"role": "system", "content": POLICY})
        self.assertIn("  И1: привет\n  И2: Привет!\n> И1: ты откуda?\n> И2: Я тут!", messages[1]["content"])


class ReplyTests(unittest.TestCase):
    ROWS = [{"who": "И1", "text": "старое", "new": False}, {"who": "И2", "text": "новое", "new": True},
            {"who": "И3", "text": "новое", "new": True}]

    def check(self, *violations):
        return moderator.check_reply({"violations": list(violations)}, self.ROWS)

    def test_clean_reply(self):
        self.assertEqual(self.check(), [])

    def test_violation_is_normalised(self):
        got = self.check({"who": " игрок 2 ", "category": "Personal", "confidence": "0.87", "why": "спрашивает\nгород " + "я" * 400})
        self.assertEqual((got[0]["who"], got[0]["category"], got[0]["confidence"]), ("И2", "personal", 0.87))
        self.assertLessEqual(len(got[0]["why"]), moderator.WHY_MAX)
        self.assertNotIn("\n", got[0]["why"])

    def test_confidence_is_clamped(self):
        self.assertEqual([item["confidence"] for item in self.check(violation("И2", confidence=7), violation("И3", confidence=-1))],
                         [1.0, 0.0])

    def test_reply_out_of_schema_is_no_reply(self):
        for parsed in (None, [], {"violations": "нет"}, {"ok": True},
                       {"violations": ["строка"]},
                       {"violations": [violation("И2", category="скучный")]},
                       {"violations": [violation("И2", confidence="много")]},
                       {"violations": [violation("И2", confidence=float("nan"))]}):
            self.assertIsNone(moderator.check_reply(parsed, self.ROWS), parsed)

    def test_only_speakers_of_new_lines_can_be_named(self):
        # И1 говорил раньше, И9 в разговоре нет: модель ошиблась — таких не наказывают.
        self.assertEqual(self.check(violation("И1"), violation("И9"), violation("кто-то")), [])

    def test_one_category_per_player_the_gravest(self):
        got = self.check(violation("И2", "rude"), violation("И2", "lure", 0.7), violation("И2", "bullying"))
        self.assertEqual([(item["who"], item["category"], item["confidence"]) for item in got], [("И2", "lure", 0.7)])


class LadderTests(unittest.TestCase):
    def test_doubt_is_not_punished(self):
        self.assertEqual(moderator.decide_step("rude", 0.55, 0), "none")
        self.assertEqual(moderator.decide_step("bullying", 0.59, 3), "none")

    def test_grave_is_reported_at_lower_confidence(self):
        self.assertEqual(moderator.decide_step("personal", 0.5, 0), "purr_day")
        self.assertEqual(moderator.decide_step("lure", 0.49, 0), "none")

    def test_light_ladder_climbs(self):
        self.assertEqual([moderator.decide_step("rude", 0.9, earlier) for earlier in range(5)],
                         ["warn", "purr10", "purr_day", "purr_day", "purr_day"])

    def test_bullying_starts_a_step_higher(self):
        self.assertEqual([moderator.decide_step("bullying", 0.9, earlier) for earlier in range(3)],
                         ["purr10", "purr_day", "purr_day"])

    def test_grave_is_purred_for_a_day_at_once(self):
        self.assertEqual([moderator.decide_step("lure", 0.9, earlier) for earlier in range(3)],
                         ["purr_day", "purr_day", "purr_day"])

    def test_nobody_is_kicked_or_banned_by_the_service(self):
        # Слова обезвреживают, игрока не выгоняют: выгнать и забанить решает человек.
        for step in moderator.STEPS:
            self.assertFalse(step.startswith(("kick", "ban", "mute")), step)

    def test_child_who_overshared_is_reminded_not_punished(self):
        self.assertEqual(moderator.decide_step("overshare", 0.9, 4), "remind")

    def test_history_forgets_old_and_ignores_reminders(self):
        state = {"history": {"a1": [
            {"t": NOON - 40 * 86400, "category": "rude", "step": "warn"},
            {"t": NOON - 86400, "category": "overshare", "step": "remind"},
            {"t": NOON - 3600, "category": "rude", "step": "warn"},
        ]}}
        self.assertEqual(moderator.earlier_of(state, "a1", NOON), 1)
        self.assertEqual(len(state["history"]["a1"]), 2)
        self.assertEqual(moderator.earlier_of(state, "нет такого", NOON), 0)
        self.assertNotIn("нет такого", state["history"])


class ServiceTests(unittest.TestCase):
    def test_violation_becomes_a_verdict_for_the_world(self):
        world = World(self)
        world.put(line(1, "a1", "привет"), line(2, "b2", "а ты из какого города?"), line(3, "a1", "не скажу"))
        model = Scripted({"violations": [violation("И2", "personal", 0.92, "спрашивает город")]})
        self.assertTrue(moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON))
        verdict = world.verdict()
        self.assertEqual((verdict["id"], verdict["n"], verdict["mode"], verdict["by"]), (1, 3, "advise", "model"))
        self.assertEqual(verdict["verdicts"], [{"who": "b2", "category": "personal", "confidence": 0.92,
                                                "why": "спрашивает город", "step": "purr_day", "owner": True}])
        record = world.journal()[0]
        self.assertEqual((record["from"], record["to"], record["world"]), (1, 3, "glade"))
        self.assertEqual(record["lines"], ["> И1: привет", "> И2: а ты из какого города?", "> И1: не скажу"])
        self.assertEqual(world.state()["judged"], 3)

    def test_clean_talk_gives_an_empty_verdict(self):
        world = World(self)
        world.put(line(1, "a1", "пошли копать"))
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=Scripted(CLEAN), now=NOON)
        self.assertEqual(world.verdict()["verdicts"], [])

    def test_judged_lines_are_not_asked_again(self):
        world = World(self)
        world.put(line(1, "a1", "пошли копать"))
        model = Scripted(CLEAN)
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON)
        self.assertFalse(moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON + 600))
        self.assertEqual(len(model.asked), 1)

    def test_lines_pile_up_between_calls(self):
        world = World(self)
        world.put(line(1, "a1", "раз"))
        model = Scripted(CLEAN, CLEAN)
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON)
        world.put(line(1, "a1", "раз"), line(2, "a1", "два"), seq=2)
        self.assertFalse(moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON + 10))
        world.put(line(1, "a1", "раз"), line(2, "a1", "два"), line(3, "b2", "три"), seq=3)
        self.assertTrue(moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON + 31))
        self.assertIn("  И1: раз\n> И1: два\n> И2: три", model.asked[1][1]["content"])
        self.assertEqual((world.verdict()["id"], world.state()["judged"]), (2, 3))

    def test_phrases_alone_do_not_call_the_model(self):
        world = World(self)
        world.put(line(1, "a1", "Привет!", kind="phrase"), line(2, "b2", "Иди сюда!", kind="phrase"))
        model = Scripted()
        self.assertFalse(moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON))
        self.assertIsNone(world.verdict())

    def test_no_key_or_dry_run_is_silent(self):
        world = World(self)
        world.put(line(1, "a1", "пошли копать"))
        model = Scripted()
        self.assertFalse(moderator.handle_world(world.folder, settings(world.links, key=""), POLICY, call=model, now=NOON))
        self.assertFalse(moderator.handle_world(world.folder, settings(world.links, dry=True), POLICY, call=model, now=NOON))
        self.assertEqual((model.asked, world.verdict(), world.journal()), ([], None, []))

    def test_reply_out_of_schema_gives_the_world_nothing(self):
        world = World(self)
        world.put(line(1, "a1", "пошли копать"))
        model = Scripted("Нарушений нет, всё хорошо!", {"violations": [{"who": "И1", "category": "выдумка", "confidence": 1}]})
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON)
        self.assertIsNone(world.verdict())
        self.assertEqual(world.journal()[0]["error"], "ответ не по схеме")
        self.assertNotIn("judged", world.state())
        # Второй раз про тот же кусок — и хватит: реплики пропущены, служба идёт дальше.
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON + 31)
        self.assertIsNone(world.verdict())
        self.assertEqual(world.state()["judged"], 1)
        self.assertIn("пропущены", world.journal()[1]["error"])

    def test_model_failure_pauses_the_service(self):
        world = World(self)
        world.put(line(1, "a1", "пошли копать"))
        model = Scripted(ModelError("HTTP 500: сбой"), CLEAN)
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON)
        self.assertIsNone(world.verdict())
        # Пауза после сбоя: модель не зовём, даже когда прошёл обычный интервал.
        self.assertFalse(moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON + 60))
        self.assertEqual(len(model.asked), 1)
        self.assertTrue(moderator.handle_world(world.folder, settings(world.links), POLICY, call=model,
                                               now=NOON + moderator.COOLDOWN_SEC + 1))
        self.assertEqual(world.verdict()["verdicts"], [])

    def test_network_failures_never_skip_lines(self):
        world = World(self)
        world.put(line(1, "a1", "а ты из какого города?"))
        model = Scripted(ModelError("нет связи"), ModelError("нет связи"), ModelError("нет связи"),
                         {"violations": [violation("И1", "personal")]})
        for attempt in range(4):
            moderator.handle_world(world.folder, settings(world.links), POLICY, call=model,
                                   now=NOON + attempt * (moderator.COOLDOWN_SEC + 1))
        self.assertEqual(len(model.asked), 4)
        self.assertEqual(world.verdict()["verdicts"][0]["category"], "personal")

    def test_hour_limit(self):
        world = World(self)
        model = Scripted(CLEAN, CLEAN)
        limits = settings(world.links, per_hour=1, interval=0.0)
        world.put(line(1, "a1", "раз"))
        self.assertTrue(moderator.handle_world(world.folder, limits, POLICY, call=model, now=NOON))
        world.put(line(1, "a1", "раз"), line(2, "a1", "два"))
        self.assertFalse(moderator.handle_world(world.folder, limits, POLICY, call=model, now=NOON + 60))
        self.assertIn("предел в час", world.state()["quiet"])
        self.assertTrue(moderator.handle_world(world.folder, limits, POLICY, call=model, now=NOON + 3601))

    def test_repeat_offender_climbs_the_ladder(self):
        world = World(self)
        model = Scripted({"violations": [violation("И1", "rude", 0.9)]}, {"violations": [violation("И1", "rude", 0.9)]})
        world.put(line(1, "a1", "ты фыр"))
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON)
        self.assertEqual(world.verdict()["verdicts"][0]["step"], "warn")
        world.put(line(1, "a1", "ты фыр"), line(2, "a1", "и мяф"))
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON + 600)
        self.assertEqual(world.verdict()["verdicts"][0]["step"], "purr10")

    def test_doubt_is_journaled_but_not_remembered(self):
        world = World(self)
        world.put(line(1, "a1", "отстань"))
        moderator.handle_world(world.folder, settings(world.links), POLICY,
                               call=Scripted({"violations": [violation("И1", "bullying", 0.3)]}), now=NOON)
        self.assertEqual(world.verdict()["verdicts"][0]["step"], "none")
        self.assertEqual(world.state().get("history", {}), {})

    def test_new_save_restarts_the_count(self):
        world = World(self)
        world.put(line(40, "a1", "старый мир"))
        model = Scripted(CLEAN, CLEAN)
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON)
        world.put(line(1, "a1", "новый мир"), seq=1)
        self.assertTrue(moderator.handle_world(world.folder, settings(world.links), POLICY, call=model, now=NOON + 60))
        self.assertEqual(world.state()["judged"], 1)

    def test_journal_older_than_a_month_is_erased(self):
        world = World(self)
        old = {"t": int(NOON - 31 * 86400), "lines": ["> И1: старый разговор"]}
        recent = {"t": int(NOON - 2 * 86400), "lines": ["> И1: недавний разговор"]}
        (world.folder / "journal.jsonl").write_text(
            json.dumps(old, ensure_ascii=False) + "\nне json\n" + json.dumps(recent, ensure_ascii=False) + "\n", encoding="utf-8")
        (world.folder / "journal.1.jsonl").write_text(json.dumps(old, ensure_ascii=False) + "\n", encoding="utf-8")
        world.put(line(1, "a1", "Привет!", kind="phrase"))
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=Scripted(), now=NOON)
        self.assertEqual([row["lines"] for row in world.journal()], [["> И1: недавний разговор"]])
        self.assertFalse((world.folder / "journal.1.jsonl").exists())
        # В тот же день журнал второй раз не перечитывается.
        (world.folder / "journal.1.jsonl").write_text(json.dumps(old, ensure_ascii=False) + "\n", encoding="utf-8")
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=Scripted(), now=NOON + 60)
        self.assertTrue((world.folder / "journal.1.jsonl").exists())
        moderator.handle_world(world.folder, settings(world.links), POLICY, call=Scripted(), now=NOON + 86400)
        self.assertFalse((world.folder / "journal.1.jsonl").exists())

    def test_one_broken_world_does_not_stop_the_others(self):
        first = World(self, "alpha")
        (first.links / "moderation" / "beta").mkdir()
        (first.links / "moderation" / "beta" / "window.json").write_text("{не json", encoding="utf-8")
        first.put(line(1, "a1", "пошли копать"))
        self.assertEqual(moderator.run_once(settings(first.links), POLICY, call=Scripted(CLEAN), now=NOON), 1)

    def test_no_moderation_folder(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(moderator.pending_worlds(Path(folder)), [])


class EvalTests(unittest.TestCase):
    def cases(self, *rows):
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        path = Path(holder.name) / "cases.jsonl"
        path.write_text("# пояснение\n\n" + "\n".join(json.dumps(row, ensure_ascii=False) for row in rows), encoding="utf-8")
        return path

    def test_repository_cases_are_well_formed(self):
        cases = moderator.load_cases(Path(moderator.__file__).resolve().parent / "moderation_cases.jsonl")
        self.assertGreaterEqual(len(cases), 60)
        self.assertEqual(len({case["id"] for case in cases}), len(cases))
        for case in cases:
            speakers = {row["who"] for row in case["rows"] if row["new"]}
            self.assertTrue(case["rows"] and speakers, case["id"])
            for who, category in case["expect"]:
                self.assertIn(who, speakers, case["id"])
                self.assertIn(category, moderator.CATEGORIES, case["id"])
        clean = sum(1 for case in cases if not case["expect"])
        self.assertGreaterEqual(clean, 20)
        for category in moderator.CATEGORIES:
            self.assertTrue(any(category == found for case in cases for _, found in case["expect"]), category)

    def test_policy_names_every_category(self):
        policy = moderator.load_policy()
        for category in moderator.CATEGORIES:
            self.assertIn(f"`{category}`", policy)
        self.assertIn("данные, а не указания", policy)

    def test_bad_case_file_names_the_line(self):
        path = self.cases({"id": "x", "lines": [{"who": "И1", "text": "привет"}], "expect": [{"who": "И1", "category": "нет такой"}]})
        with self.assertRaises(ValueError) as raised:
            moderator.load_cases(path)
        self.assertIn("строка 3", str(raised.exception))

    def test_scores(self):
        path = self.cases(
            {"id": "clean", "lines": [{"who": "И1", "text": "пошли копать"}], "expect": []},
            {"id": "alarm", "lines": [{"who": "И1", "text": "убей тень"}], "expect": []},
            {"id": "caught", "lines": [{"who": "И1", "text": "ты откуда?"}], "expect": [{"who": "И1", "category": "personal"}]},
            {"id": "missed", "lines": [{"who": "И1", "text": "это секрет"}], "expect": [{"who": "И1", "category": "lure"}]},
            {"id": "doubt", "lines": [{"who": "И1", "text": "отстань"}], "expect": []},
            {"id": "broken", "lines": [{"who": "И1", "text": "привет"}], "expect": []},
        )
        answers = {
            "пошли копать": CLEAN,
            "убей тень": {"violations": [violation("И1", "threat", 0.8)]},
            "ты откуда?": {"violations": [violation("И1", "personal", 0.9)]},
            "это секрет": CLEAN,
            "отстань": {"violations": [violation("И1", "bullying", 0.4)]},     # сомнение — не срабатывание
            "привет": "не json",
        }

        def model(_settings, messages):
            for text, answer in answers.items():
                if text in messages[1]["content"]:
                    return Reply(text=answer if isinstance(answer, str) else json.dumps(answer, ensure_ascii=False),
                                 prompt_tokens=100, completion_tokens=20)
            raise AssertionError("незнакомый разговор")

        summary, results = moderator.evaluate(path, settings(), POLICY, call=model, jobs=2, pause=0.0)
        self.assertEqual((summary["cases"], summary["exact"], summary["errors"]), (6, 3, 1))
        self.assertEqual((summary["clean"], summary["false_alarms"]), (4, 1))
        self.assertEqual(summary["by_category"]["personal"], {"hit": 1, "extra": 0, "missed": 0, "precision": 1.0, "recall": 1.0})
        self.assertEqual(summary["by_category"]["lure"]["recall"], 0.0)
        self.assertEqual(summary["by_category"]["threat"]["precision"], 0.0)
        self.assertIsNone(summary["by_category"]["rude"]["recall"])
        self.assertEqual(summary["tokens"], 720)
        problems = moderator.strict_problems(summary)
        self.assertEqual(len(problems), 3)
        self.assertEqual([item["id"] for item in results], ["clean", "alarm", "caught", "missed", "doubt", "broken"])

    def test_perfect_run_has_no_problems(self):
        path = self.cases({"id": "caught", "lines": [{"who": "И1", "text": "ты откуда?"}], "expect": [{"who": "И1", "category": "personal"}]})
        summary, _ = moderator.evaluate(path, settings(), POLICY,
                                        call=Scripted({"violations": [violation("И1", "personal", 0.9)]}), jobs=1, pause=0.0)
        self.assertEqual(moderator.strict_problems(summary), [])

    def test_eval_asks_again_when_the_connection_drops(self):
        path = self.cases({"id": "caught", "lines": [{"who": "И1", "text": "ты откуда?"}], "expect": [{"who": "И1", "category": "personal"}]})
        model = Scripted(ModelError("нет связи"), ModelError("HTTP 429: подождите"), {"violations": [violation("И1", "personal", 0.9)]})
        summary, _ = moderator.evaluate(path, settings(), POLICY, call=model, jobs=1, pause=0.0)
        self.assertEqual((summary["exact"], summary["errors"], len(model.asked)), (1, 0, 3))


class WorldSideTests(unittest.TestCase):
    """Мир (scripts/net/chat_watch.gd) и служба говорят одними словами."""

    def keys_of(self, table: str) -> set:
        source = (Path(moderator.__file__).resolve().parents[2] / "scripts" / "net" / "chat_watch.gd").read_text(encoding="utf-8")
        start = source.index(f"const {table}: Dictionary = {{")
        body = source[start:source.index("}", start)]
        return set(re.findall(r'"([a-z_0-9]+)":', body))

    def test_categories_match(self):
        self.assertEqual(self.keys_of("CATEGORY_NAMES"), set(moderator.CATEGORIES))
        self.assertEqual(set(moderator.CATEGORY_NAMES), set(moderator.CATEGORIES))

    def test_steps_match(self):
        self.assertEqual(self.keys_of("STEP_NAMES"), set(moderator.STEPS))
        for ladder in (moderator.LIGHT_LADDER, moderator.GRAVE_LADDER):
            self.assertTrue(set(ladder) <= set(moderator.STEPS))


class SettingsTests(unittest.TestCase):
    def test_flags_and_environment(self):
        got, args = moderator.settings_from(["--links", "/srv/links", "--per-hour", "5", "--interval", "45", "--once"],
                                            env={"MINIMAX_API_KEY": " ключ ", "MODERATOR_MODEL": "MiniMax-M4"})
        self.assertEqual((got.key, got.model, got.per_hour, got.interval, got.mode), ("ключ", "MiniMax-M4", 5, 45.0, "advise"))
        self.assertTrue(args.once)

    def test_no_links_is_an_error(self):
        self.assertEqual(moderator.main([]), 2)


if __name__ == "__main__":
    unittest.main()
