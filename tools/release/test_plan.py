"""Номер версии на Godot: python3 -m unittest discover -s tools/release"""
import unittest
import unittest.mock

import plan


class Tags(unittest.TestCase):
    def last(self, *tags):
        with unittest.mock.patch.object(plan, "run", return_value="\n".join(tags)):
            return plan.last_tag()

    def test_versions_of_the_game_on_rust_are_not_ours(self):
        """Теги у них с 0.94.3 такие же, а счёт свой: после v0.93.23 идёт v0.93.24."""
        last = self.last("v0.93.9", "v0.94.3", "v0.93.23", "v1.0.0", "vault")
        self.assertEqual(last, ((0, 93, 23), "v0.93.23"))
        self.assertEqual(plan.next_version(last[0], True, "patch", []), ((0, 93, 24), "patch"))
        self.assertIsNone(self.last("v0.94.3"))

    def test_the_next_number_does_not_step_on_them(self):
        for bump in ["minor", "major"]:
            version, _ = plan.next_version((0, 93, 23), True, bump, [])
            self.assertGreaterEqual(version, plan.RUST)


if __name__ == "__main__":
    unittest.main()
