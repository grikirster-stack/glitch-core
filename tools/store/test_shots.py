"""Кадры карточки магазина (tools/store/shots.py, ADR-017): запуск съёмки и проверка кадра."""

import io
import re
import subprocess
import tempfile
import unittest
import unittest.mock
from pathlib import Path

import card
import shots
from test_card import png

ENGINE = "godot-для-проверки"


class Game:
    """Игра вместо настоящей: пишет кадр туда, куда просили, и помнит, как её запускали."""

    def __init__(self, data=b"", code=0, output="", failure=None):
        self.data = data or png(1920, 1080)
        self.code = code
        self.output = output
        self.failure = failure
        self.commands = []

    def __call__(self, command, **_options):
        self.commands.append(command)
        if self.failure is not None:
            raise self.failure
        view = next(flag[7:] for flag in command if flag.startswith("--view="))
        out = Path(next(flag[6:] for flag in command if flag.startswith("--out=")))
        if self.code == 0 and self.data != b"-":
            (out / shots.VIEWS[view][0]).write_bytes(self.data)
        return subprocess.CompletedProcess(command, self.code, self.output, "")


class ShotsCase(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)

    def run_main(self, argv, game, env=None):
        out, err = io.StringIO(), io.StringIO()
        with unittest.mock.patch("sys.stdout", out), unittest.mock.patch("sys.stderr", err):
            code = shots.main([*argv, "--root", str(self.root)], {"GODOT": ENGINE} if env is None else env, game)
        return code, out.getvalue(), err.getvalue()


class ViewTests(unittest.TestCase):
    def test_views_and_files_are_those_of_the_tool(self):
        """Виды и файлы названы дважды — здесь и в инструменте съёмки: они должны совпадать."""
        source = (shots.ROOT / "tools" / "store_shot.gd").read_text(encoding="utf-8")
        table = source[source.index("const FILES: Dictionary = {"):]
        table = table[:table.index("}")]
        self.assertEqual(dict(re.findall(r'"(\w+)": "([\w.]+)"', table)),
                         {view: name for view, (name, _flags) in shots.VIEWS.items()})

    def test_shots_are_as_many_as_the_store_takes(self):
        self.assertTrue(card.SHOTS[0] <= len(shots.VIEWS) <= card.SHOTS[1])
        names = [name for name, _flags in shots.VIEWS.values()]
        self.assertEqual(names, sorted(names), "номер в имени файла задаёт порядок кадров в карточке")

    def test_story_chapter_is_in_the_campaign(self):
        chapter = next(flag for flag in shots.VIEWS["story"][1] if flag.startswith("--mission="))[10:]
        campaign = (shots.ROOT / "scripts" / "campaign" / "campaign.gd").read_text(encoding="utf-8")
        chapters = re.search(r"const CHAPTERS: Array\[String\] = \[(.*?)\]", campaign).group(1)
        self.assertIn(f'"{chapter}"', chapters)

    def test_game_runs_with_a_phone_sized_window_off_the_screen(self):
        command = shots.command("light", Path("/кадры"), "ru", ENGINE)
        self.assertEqual(command[command.index("--path") + 1], str(shots.ROOT))
        split = command.index("--")
        engine, game = command[:split], command[split + 1:]
        self.assertEqual(engine[0], ENGINE)
        self.assertNotIn("--headless", engine)
        for pair in (("--resolution", "1920x1080"), ("--position", "-10000,-10000"), ("--script", shots.TOOL),
                     ("--audio-driver", "Dummy")):
            self.assertEqual(engine[engine.index(pair[0]) + 1], pair[1])
        self.assertEqual(game, ["--touch", "--seed=31337", "--view=light", "--out=/кадры"])

    def test_another_language_is_told_to_the_game(self):
        self.assertNotIn("--lang=ru", shots.command("coop", Path("/кадры"), "ru", ENGINE))
        self.assertEqual(shots.command("coop", Path("/кадры"), "en", ENGINE)[-1], "--lang=en")


class ShootTests(ShotsCase):
    def test_all_shots_go_to_the_card(self):
        game = Game()
        code, out, err = self.run_main([], game)
        self.assertEqual((code, err), (0, ""))
        folder = self.root / "store" / "ru" / "shots"
        self.assertEqual(sorted(path.name for path in folder.iterdir()), [name for name, _flags in shots.VIEWS.values()])
        self.assertEqual([command[0] for command in game.commands], [ENGINE] * len(shots.VIEWS))
        self.assertIn("посмотрите их глазами", out)

    def test_only_named_shots_are_taken(self):
        game = Game()
        code, out, _err = self.run_main(["coop", "light", "--out", str(self.root / "_shots")], game)
        self.assertEqual(code, 0)
        self.assertEqual(sorted(path.name for path in (self.root / "_shots").iterdir()), ["02_light.png", "04_coop.png"])
        self.assertFalse((self.root / "store").exists())
        self.assertIn("04_coop.png", out)

    def test_unknown_view_is_an_error(self):
        with self.assertRaises(SystemExit), unittest.mock.patch("sys.stderr", io.StringIO()) as err:
            shots.main(["zavod"], {}, Game())
        self.assertIn("murgrad", err.getvalue())

    def test_shot_out_of_the_store_limits_is_a_failure(self):
        for data, part in ((png(1280, 720), "1280×720"), (b"JFIF", "не PNG"),
                           (png(1920, 1080, pad=card.SHOT_BYTES), "не больше 2048")):
            code, _out, err = self.run_main(["murgrad"], Game(data))
            self.assertEqual(code, 1, part)
            self.assertIn(part, err)

    def test_game_that_wrote_nothing_is_a_failure(self):
        code, _out, err = self.run_main(["murgrad"], Game(b"-"))
        self.assertEqual(code, 1)
        self.assertIn("кадр не записан", err)

    def test_failed_shot_leaves_the_old_one_alone(self):
        """Прежний кадр карточки не выдаётся за новый и не портится негодным."""
        old = png(1920, 1080, pad=7)
        shot = self.root / "store" / "ru" / "shots" / "01_murgrad.png"
        shot.parent.mkdir(parents=True)
        shot.write_bytes(old)
        for game, part in ((Game(b"-"), "кадр не записан"), (Game(png(1280, 720)), "1280×720"),
                           (Game(code=1), "код 1")):
            code, _out, err = self.run_main(["murgrad"], game)
            self.assertEqual(code, 1, part)
            self.assertIn(part, err)
            self.assertEqual(shot.read_bytes(), old, part)
        code, _out, _err = self.run_main(["murgrad"], Game())
        self.assertEqual(code, 0)
        self.assertEqual(shot.read_bytes(), png(1920, 1080))

    def test_failed_game_shows_its_last_words(self):
        code, _out, err = self.run_main(["light"], Game(code=1, output="мир готов\nstore_shot: дверь на луче не открылась\n"))
        self.assertEqual(code, 1)
        self.assertIn("код 1", err)
        self.assertIn("дверь на луче не открылась", err)

    def test_script_error_fails_even_with_a_zero_code(self):
        code, _out, err = self.run_main(["light"], Game(output="SCRIPT ERROR: Invalid call\nstore_shot: готово\n"))
        self.assertEqual(code, 1)
        self.assertIn("SCRIPT ERROR", err)
        self.assertNotIn("готово", err)

    def test_missing_engine_and_hung_game_are_named(self):
        code, _out, err = self.run_main(["murgrad"], Game(failure=FileNotFoundError()))
        self.assertEqual(code, 1)
        self.assertIn("GODOT", err)
        code, _out, err = self.run_main(["murgrad"], Game(failure=subprocess.TimeoutExpired("godot", shots.TIMEOUT)))
        self.assertEqual(code, 1)
        self.assertIn("не вышла", err)

    def test_one_failed_shot_does_not_stop_the_rest(self):
        class Picky(Game):
            def __call__(self, command, **options):
                self.code = 1 if "--view=light" in command else 0
                return super().__call__(command, **options)

        game = Picky()
        code, out, err = self.run_main([], game)
        self.assertEqual(code, 1)
        self.assertEqual(len(game.commands), len(shots.VIEWS))
        self.assertIn("light", err)
        self.assertIn("04_coop.png", out)
        self.assertNotIn("посмотрите их глазами", out)


if __name__ == "__main__":
    unittest.main()
