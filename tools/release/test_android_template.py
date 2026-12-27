"""Калитка поверхности в шаблоне сборки Android."""

from pathlib import Path
import tempfile
import unittest

from android_template import GATE, INSTALL, install, with_gate


ACTIVITY = """\
public class GodotApp extends GodotActivity {
	@Override
	public void onCreate(Bundle savedInstanceState) {
		EdgeToEdge.enable(this);
		super.onCreate(savedInstanceState);

		Godot godot = getGodot();
	}
}
"""


class Gate(unittest.TestCase):
    def test_right_after_the_screen(self):
        rows = with_gate(ACTIVITY).splitlines()
        at = rows.index("\t\t" + INSTALL)
        self.assertEqual(rows[at - 1], "\t\tsuper.onCreate(savedInstanceState);")
        self.assertEqual(rows[:at] + rows[at + 1:], ACTIVITY.splitlines())

    def test_new_engine_is_an_error(self):
        for activity in (ACTIVITY.replace("super.onCreate", "super.onStart"), ACTIVITY * 2):
            with self.assertRaisesRegex(SystemExit, "GodotApp.java"):
                with_gate(activity)

    def test_template(self):
        with tempfile.TemporaryDirectory() as folder:
            template = Path(folder)
            with self.assertRaisesRegex(SystemExit, "а их 0"):
                install(template)
            game = template / "src/main/java/com/godot/game"
            game.mkdir(parents=True)
            (game / "GodotApp.java").write_text(ACTIVITY, encoding="utf-8")
            self.assertEqual(install(template), game / "GodotApp.java")
            self.assertIn(INSTALL, (game / "GodotApp.java").read_text(encoding="utf-8"))
            self.assertEqual((game / GATE.name).read_bytes(), GATE.read_bytes())


if __name__ == "__main__":
    unittest.main()
