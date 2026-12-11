"""Проверки кодмода «обернуть строки в перевод» (tools/i18n/wrap.py)."""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import wrap  # noqa: E402


def wrapped(source: str, logic=None) -> str:
    edits, _ = wrap.plan("scripts/x.gd", source, logic)
    return wrap.apply(source, edits)


def reasons(source: str, logic=None) -> list[tuple[str, str]]:
    _, skips = wrap.plan("scripts/x.gd", source, logic)
    return [(skip.reason, skip.text) for skip in skips]


class WrapTest(unittest.TestCase):
    def test_instance_function_gets_tr(self):
        source = 'func f():\n\tsay("Привет")\n'
        self.assertEqual(wrapped(source), 'func f():\n\tsay(tr("Привет"))\n')

    def test_static_function_gets_helper(self):
        source = 'static func f() -> String:\n\treturn "Привет"\n'
        self.assertEqual(wrapped(source), 'static func f() -> String:\n\treturn Tr.s("Привет")\n')

    def test_format_stays_outside(self):
        source = 'func f(n):\n\tlabel.text = "Глава %d" % n\n'
        self.assertEqual(wrapped(source), 'func f(n):\n\tlabel.text = tr("Глава %d") % n\n')

    def test_both_branches_of_a_choice(self):
        source = 'func f(on):\n\tb.text = "Да" if on else "Нет"\n'
        self.assertEqual(wrapped(source), 'func f(on):\n\tb.text = tr("Да") if on else tr("Нет")\n')

    def test_literals_joined_by_plus_are_wrapped_as_one(self):
        source = 'func f():\n\tnote(page, "Первая половина "\n\t\t\t+ "и вторая.", 3)\n'
        self.assertEqual(wrapped(source), 'func f():\n\tnote(page, tr("Первая половина "\n\t\t\t+ "и вторая."), 3)\n')

    def test_already_translated_is_left_alone(self):
        source = 'func f():\n\tsay(tr("Привет"))\n\tlabel.text = "Надпись"\n'
        self.assertEqual(wrapped(source), source)

    def test_second_run_changes_nothing(self):
        once = wrapped('func f(n):\n\treturn "Глава %d" % n\n')
        self.assertEqual(wrapped(once), once)

    def test_class_level_is_for_a_human(self):
        source = 'const TITLE: String = "Название"\nvar note: String = "Заметка"\n'
        self.assertEqual(wrapped(source), source)
        self.assertEqual(reasons(source), [("вне функции", "Название"), ("вне функции", "Заметка")])

    def test_statement_after_function_is_class_level(self):
        source = 'func f():\n\tpass\n\nconst TITLE: String = "Название"\n'
        self.assertEqual(reasons(source), [("вне функции", "Название")])

    def test_local_constant_needs_a_literal(self):
        source = 'func f():\n\tconst TITLE: String = "Название"\n\treturn TITLE\n'
        self.assertEqual(reasons(source), [("вне функции", "Название")])

    def test_inner_class_members(self):
        source = 'class Row:\n\tconst T: String = "Строка"\n\tfunc f():\n\t\treturn "Внутри"\n\tstatic func g():\n\t\treturn "Статика"\n'
        self.assertEqual(wrapped(source), 'class Row:\n\tconst T: String = "Строка"\n\tfunc f():\n\t\treturn tr("Внутри")\n\tstatic func g():\n\t\treturn Tr.s("Статика")\n')

    def test_default_argument(self):
        source = 'func f(title: String = "Без названия"):\n\tpass\n'
        self.assertEqual(reasons(source), [("умолчание", "Без названия")])

    def test_dictionary_key_and_value(self):
        source = 'func f():\n\treturn {"Ключ": 1, "name": "Значение"}\n'
        self.assertEqual(wrapped(source), 'func f():\n\treturn {"Ключ": 1, "name": tr("Значение")}\n')
        self.assertEqual(reasons(source), [("ключ", "Ключ")])

    def test_match_pattern(self):
        source = 'func f(x):\n\tmatch x:\n\t\t"да", "ага":\n\t\t\treturn "Согласен"\n'
        self.assertEqual(wrapped(source), 'func f(x):\n\tmatch x:\n\t\t"да", "ага":\n\t\t\treturn tr("Согласен")\n')

    def test_subscript_is_a_key(self):
        self.assertEqual(reasons('func f(d):\n\treturn d["Имя"]\n'), [("ключ", "Имя")])

    def test_array_literal_is_not_a_subscript(self):
        source = 'func f(k):\n\treturn ["Первый", "Второй"][k]\n'
        self.assertEqual(wrapped(source), 'func f(k):\n\treturn [tr("Первый"), tr("Второй")][k]\n')

    def test_comparisons(self):
        source = 'func f(x, list):\n\tif x == "да" or "нет" != x or x in ["ага", "угу"] or ["так"].has(x):\n\t\tpass\n'
        self.assertEqual(wrapped(source), source)
        self.assertEqual({reason for reason, _ in reasons(source)}, {"сравнение"})

    def test_string_parsing_calls(self):
        source = 'func f(s):\n\tif s.begins_with("версии разные"):\n\t\treturn s.replace("котик", "кот")\n'
        self.assertEqual(wrapped(source), source)
        self.assertEqual({reason for reason, _ in reasons(source)}, {"разбор строки"})

    def test_default_of_get_is_a_label(self):
        source = 'func f(d):\n\treturn d.get("title", "Без названия")\n'
        self.assertEqual(wrapped(source), 'func f(d):\n\treturn d.get("title", tr("Без названия"))\n')

    def test_method_on_literal(self):
        source = 'func f():\n\treturn "а,б".split(",")\n'
        self.assertEqual(reasons(source), [("вызов у строки", "а,б")])

    def test_format_method_is_fine(self):
        source = 'func f(n):\n\treturn "Котиков: {n}".format({"n": n})\n'
        self.assertEqual(wrapped(source), 'func f(n):\n\treturn tr("Котиков: {n}").format({"n": n})\n')

    def test_lambda_inside_connect(self):
        source = 'func f():\n\tbox.toggled.connect(func(on: bool) -> void:\n\t\t\tbox.text = "Да" if on else "Нет")\n'
        self.assertEqual(wrapped(source), 'func f():\n\tbox.toggled.connect(func(on: bool) -> void:\n\t\t\tbox.text = tr("Да") if on else tr("Нет"))\n')

    def test_log_and_marked_strings_are_not_touched(self):
        source = 'func f():\n\tprint("Журнал")\n\tvar key = "Ключ сохранения"   # i18n: нет\n'
        self.assertEqual(wrapped(source), source)
        self.assertEqual(reasons(source), [])

    def test_string_parsed_elsewhere_is_for_a_human(self):
        logic = {"версии разные": "scripts/ui/main_menu.gd:10"}
        source = 'func f(a, b):\n\treturn "версии разные: хост %s, у вас %s" % [a, b]\n'
        self.assertEqual(wrapped(source, logic), source)
        self.assertEqual(reasons(source, logic), [("строку разбирают: scripts/ui/main_menu.gd:10", "версии разные: хост %s, у вас %s")])

    def test_short_logic_string_matches_only_whole(self):
        logic = {"да": "scripts/x.gd:1"}
        source = 'func f():\n\treturn ["Когда-то давно", "да"]\n'
        self.assertEqual(wrapped(source, logic), 'func f():\n\treturn [tr("Когда-то давно"), "да"]\n')


class SurveyTest(unittest.TestCase):
    def test_logic_strings_include_marked_ones(self):
        source = 'func f(s):\n\tif s.begins_with("версии разные"):   # i18n: нет\n\t\tpass\n'
        seen = wrap.survey("scripts/x.gd", source)
        self.assertEqual([(item.status, item.reason) for item in seen], [("skip", "разбор строки")])


if __name__ == "__main__":
    unittest.main()
