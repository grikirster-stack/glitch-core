"""Разбор журнала и снимков телефона — без эмулятора."""

import struct
import unittest
import zlib

from check_android_start import (
    CONTINUE_FRAME, EmulatorTrouble, GameTrouble, Launch, PLAY_FRAME, Picture, parse_row, slow_phone,
    summary, troubles)
import check_android_start as phone_check


JOURNAL = """\
         1766790000.100  612  700 I ActivityTaskManager: START u0 {cmp=com.glitchcore.game/com.godot.game.GodotAppLauncher}
         1766790000.300  612  700 I ActivityManager: Start proc 4321:com.glitchcore.game/u0a191 for next-top-activity
         1766790003.500  4321  4400 I godot   : МЕНЮ: первый кадр через 3100 мс от запуска процесса (сборка — 80 мс)
         1766790003.600  4321  4400 W godot   : WARNING: Failed to load cached shader, recompiling.
"""


def rows(text):
    return [row for line in text.splitlines() if (row := parse_row(line))]


def screen(width, height, back=(10, 15, 26)):
    return bytearray(bytes((*back, 255)) * (width * height))


def frame(pixels, width, box, colour):
    """Рамка в две точки толщиной: слева, сверху, справа, снизу."""
    left, top, right, bottom = box
    for y in range(top, bottom + 1):
        for x in range(left, right + 1):
            if min(x - left, right - x, y - top, bottom - y) < 2:
                at = (y * width + x) * 4
                pixels[at:at + 3] = bytes(colour)


class Journal(unittest.TestCase):
    def test_row(self):
        row = rows(JOURNAL)[2]
        self.assertEqual((row.pid, row.tag), (4321, "godot"))
        self.assertTrue(row.text.startswith("МЕНЮ: первый кадр"))
        self.assertAlmostEqual(row.time - rows(JOURNAL)[0].time, 3.4, places=2)

    def test_other_lines_are_skipped(self):
        self.assertIsNone(parse_row("--------- beginning of main"))

    def test_calm_start_has_no_troubles(self):
        self.assertEqual(troubles(rows(JOURNAL)), [])

    def test_own_errors(self):
        for tag, text in (
            ("godot", "SCRIPT ERROR: Invalid call."),
            ("godot", "USER ERROR: Late: не догрузился res://scenes/main.tscn"),
            ("AndroidRuntime", "FATAL EXCEPTION: main"),
            ("libc", "Fatal signal 11 (SIGSEGV), code 1"),
        ):
            with self.subTest(tag=tag, text=text):
                line = f"1766790004.000  4321  4400 E {tag}: {text}\n"
                self.assertEqual(troubles(rows(JOURNAL + line * 2)), [text])

    def test_strange_apps_do_not_count(self):
        line = "1766790004.000  900  901 E AndroidRuntime: FATAL EXCEPTION: main\n"
        self.assertEqual(troubles(rows(JOURNAL + line)), [])

    def test_hang_is_reported_by_the_system(self):
        line = "1766790004.000  612  700 E ActivityManager: ANR in {}\n"
        self.assertEqual(troubles(rows(JOURNAL + line.format("com.android.systemui"))), [])
        self.assertEqual(
            troubles(rows(JOURNAL + line.format("com.glitchcore.game (com.glitchcore.game/.App)"))),
            ["ANR in com.glitchcore.game (com.glitchcore.game/.App)"])


class Screen(unittest.TestCase):
    def test_raw_screencap_with_and_without_colour_space(self):
        pixels = bytes(range(24))
        for head in (struct.pack("<III", 3, 2, 1), struct.pack("<IIII", 3, 2, 1, 1)):
            shot = Picture.read(head + pixels)
            self.assertEqual((shot.width, shot.height, shot.pixels), (3, 2, pixels))

    def test_words_instead_of_picture(self):
        for raw in (b"", b"error: device offline"):
            with self.assertRaises(EmulatorTrouble):
                Picture.read(raw)

    def test_button_with_focus(self):
        pixels = screen(1600, 720)
        frame(pixels, 1600, (860, 150, 1570, 260), PLAY_FRAME)
        self.assertEqual(Picture(1600, 720, bytes(pixels)).button(CONTINUE_FRAME), None)
        x, y = Picture(1600, 720, bytes(pixels)).button(PLAY_FRAME)
        self.assertTrue(abs(x - 1215) <= Picture.STEP and abs(y - 205) <= 2, (x, y))

    def test_lower_of_two_frames(self):
        """Есть что продолжить: у «Играть» рамка того же цвета, а фокус — на кнопке под ней."""
        pixels = screen(1600, 720)
        frame(pixels, 1600, (860, 150, 1570, 260), CONTINUE_FRAME)
        frame(pixels, 1600, (860, 340, 1570, 420), CONTINUE_FRAME)
        x, y = Picture(1600, 720, bytes(pixels)).button(CONTINUE_FRAME)
        self.assertTrue(abs(x - 1215) <= Picture.STEP and abs(y - 380) <= 2, (x, y))

    def test_letters_are_not_a_button(self):
        pixels = screen(1600, 720)
        frame(pixels, 1600, (500, 60, 560, 120), CONTINUE_FRAME)
        self.assertIsNone(Picture(1600, 720, bytes(pixels)).button(CONTINUE_FRAME))

    def test_empty_screen(self):
        pixels = screen(1600, 720, (0, 0, 0))
        frame(pixels, 1600, (20, 20, 400, 120), PLAY_FRAME)   # кнопка на краю пустого экрана
        self.assertTrue(Picture(1600, 720, bytes(pixels)).empty())
        for at in range(0, len(pixels), 4):
            pixels[at] = at // 4 % 251
        self.assertFalse(Picture(1600, 720, bytes(pixels)).empty())

    def test_png(self):
        pixels = bytes(range(48))
        png = Picture(4, 3, pixels).png()
        self.assertEqual(png[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(struct.unpack(">II", png[16:24]), (4, 3))
        size = struct.unpack(">I", png[33:37])[0]
        lines = zlib.decompress(png[41:41 + size])
        self.assertEqual(lines, b"".join(b"\0" + pixels[at:at + 16] for at in (0, 16, 32)))


class Load(unittest.TestCase):
    def test_broken_check_leaves_no_load_behind(self):
        with self.assertRaises(GameTrouble), slow_phone() as loops:
            self.assertTrue(all(loop.poll() is None for loop in loops))
            raise GameTrouble("экран пуст")
        self.assertTrue(all(loop.poll() is not None for loop in loops))


class Table(unittest.TestCase):
    def test_summary(self):
        launch = Launch.__new__(Launch)
        launch.title = "Продолжить"
        launch.seconds = {phone_check.MENU: 3.14, phone_check.AWAKE: 6.0, phone_check.WORLD: 8.25}
        launch.memory = 612
        self.assertIn("| Продолжить | 3,1 | 6,0 | 8,2 | 612 |", summary([launch]))


if __name__ == "__main__":
    unittest.main()
