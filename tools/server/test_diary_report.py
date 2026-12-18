"""Сводка дневников сессий (tools/server/diary_report.py, #1481)."""
import json
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

import diary_report


def stamp(day, hour=12):
    return int(datetime(2026, 12, day, hour, tzinfo=timezone.utc).timestamp())


def rec(key, who, day, sec, **extra):
    base = {"v": 1, "key": key, "who": who, "world": "Мурград", "from": stamp(day), "to": stamp(day) + sec,
            "sec": sec, "activity": {}, "areas": {}, "did": {}, "talked": {}, "firsts": [], "deaths": {}}
    base.update(extra)
    return base


class DiaryReportTest(unittest.TestCase):
    def setUp(self):
        self.records = [
            rec("a1", "Аня", 1, 600, activity={"строил": 300, "копал": 200, "стоял": 100},
                areas={"двор у Большого дерева": 500, "пещера": 100},
                did={"build": {"Печка": 1}, "place": {"доски": 40}, "dig": {"земля": 30}},
                talked={"Пушок-сосед": 2}, firsts=[[30, "Яйцо"]], deaths={"fall": 1}),
            rec("a1", "Аня", 2, 1200, activity={"строил": 900, "ходил": 300}, areas={"Мурград": 1200},
                did={"place": {"доски": 60}}, firsts=[[10, "Мука"]]),
            rec("b2", "Боря", 1, 300, activity={"копал": 250, "стоял": 50}, areas={"пещера": 300},
                did={"dig": {"камень": 50}}, firsts=[[5, "Яйцо"]], deaths={"lava": 2}),
            rec("b2", "Боря", 9, 120, activity={"ходил": 120}, areas={"луг": 120}),
            rec("", "Гость", 3, 60, activity={"ходил": 60}, areas={"луг": 60}),
        ]

    def test_returns(self):
        players, next_day, week = diary_report.returns(self.records)
        self.assertEqual(players, 3)
        self.assertEqual(next_day, 1)   # Аня — назавтра; Боря вернулся через восемь дней
        self.assertEqual(week, 1)

    def test_summary(self):
        text = diary_report.summary(self.records)
        self.assertIn("игроков: **3**, сессий: **5**", text)
        self.assertIn("вернулись назавтра: **33 %** (1 из 3)", text)
        self.assertIn("| строил | 20:00 |", text)
        self.assertIn("**Блоки:** доски ×100 (1 игр.)", text)
        self.assertIn("| Яйцо | 2 | 67 % |", text)
        self.assertIn("лава ×2", text)
        self.assertIn("| Аня | 2 | 30:00 | строил |", text)
        self.assertIn("| Гость | 1 | 1:00 | ходил |", text)

    def test_load_skips_bad_lines(self):
        with tempfile.TemporaryDirectory() as box:
            path = Path(box) / "sessions.jsonl"
            lines = [json.dumps(r, ensure_ascii=False) for r in self.records[:2]] + ["{битая", "", "[]"]
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
            records, bad = diary_report.load([path])
            self.assertEqual(len(records), 2)
            self.assertEqual(bad, 2)
            out = Path(box) / "report.md"
            self.assertEqual(diary_report.main([str(path), "--out", str(out)]), 0)
            self.assertIn("игроков: **1**, сессий: **2**", out.read_text(encoding="utf-8"))

    def test_empty(self):
        self.assertIn("Записей нет.", diary_report.summary([]))


if __name__ == "__main__":
    unittest.main()
