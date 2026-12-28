"""Проверки сборщика каталога строк (tools/i18n/extract.py)."""

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import extract  # noqa: E402


def statuses(source: str) -> list[tuple[str, str]]:
    return [(item.status, item.text) for item in extract.scan_file("scripts/x.gd", source)]


class TokenizerTest(unittest.TestCase):
    def test_comment_is_not_a_string(self):
        self.assertEqual(statuses('var a = 1  # "Привет"\n'), [])

    def test_hash_inside_string_is_text(self):
        self.assertEqual(statuses('var a = "Схема №1 # не комментарий"\n'), [("bare", "Схема №1 # не комментарий")])

    def test_escapes_become_real_text(self):
        found = extract.scan_file("scripts/x.gd", 'var a = "Он сказал: \\"Мяу\\"\\nИ ушёл"\n')
        self.assertEqual(found[0].text, 'Он сказал: "Мяу"\nИ ушёл')

    def test_single_quotes_and_triple_quotes(self):
        source = "var a = 'Одинарные'\nvar b = \"\"\"Три\nстроки\"\"\"\n"
        self.assertEqual([text for _, text in statuses(source)], ["Одинарные", "Три\nстроки"])

    def test_string_name_and_node_path_are_not_text(self):
        self.assertEqual(statuses('var a = &"Имя"\nvar b = ^"Путь"\nvar c = r"Сырая"\n'), [])

    def test_latin_strings_are_ignored(self):
        self.assertEqual(statuses('var a = "hello"\n'), [])

    def test_line_numbers(self):
        found = extract.scan_file("scripts/x.gd", '\n\nvar a = "Третья строка"\n')
        self.assertEqual(found[0].line, 3)

    def test_newline_inside_plain_string(self):
        # Обычная строка тоже бывает в две строки файла: дальше разбор не должен съехать.
        source = 'func f():\n\tx.text = "%s\nЧему учит: %s." % [a, b]\n\treturn "Дальше"\n'
        self.assertEqual([text for _, text in statuses(source)], ["%s\nЧему учит: %s.", "Дальше"])


class ClassifyTest(unittest.TestCase):
    def test_tr_and_static_helpers(self):
        source = 'func f():\n\tvar a = tr("Играть")\n\tvar b = Tr.s("Назад")\n\tvar c = TranslationServer.translate("Ещё")\n'
        self.assertEqual(statuses(source), [("tr", "Играть"), ("tr", "Назад"), ("tr", "Ещё")])

    def test_tr_with_format(self):
        self.assertEqual(statuses('func f():\n\tsay(tr("Кисть: %s.") % name)\n'), [("tr", "Кисть: %s.")])

    def test_context_is_not_a_message(self):
        found = extract.scan_file("scripts/x.gd", 'func f():\n\treturn Tr.s("Назад", "кнопка")\n')
        self.assertEqual([(item.text, item.context) for item in found], [("Назад", "кнопка")])

    def test_named_arguments_inside_format_are_bare(self):
        source = 'func f():\n\treturn Tr.f("Схема «{title}» готова.", {"title": "Автодверь"})\n'
        self.assertEqual(statuses(source), [("tr", "Схема «{title}» готова."), ("bare", "Автодверь")])

    def test_plural_forms_become_one_entry(self):
        found = extract.scan_file("scripts/x.gd", 'func f(n):\n\treturn Tr.n(n, ["блок", "блока", "блоков"])\n')
        self.assertEqual([(item.status, item.text, item.plural) for item in found], [("tr", "блок", "блоков")])

    def test_plural_forms_through_packed_array(self):
        source = 'func f(n):\n\treturn Lore._plural(n, PackedStringArray(["шаг", "шага", "шагов"]))\n'
        found = extract.scan_file("scripts/x.gd", source)
        self.assertEqual([(item.status, item.text, item.plural) for item in found], [("tr", "шаг", "шагов")])

    def test_tr_n(self):
        found = extract.scan_file("scripts/x.gd", 'func f(n):\n\treturn tr_n("%d кот", "%d котов", n)\n')
        self.assertEqual([(item.status, item.text, item.plural) for item in found], [("tr", "%d кот", "%d котов")])

    def test_sink_takes_whole_argument_only(self):
        source = 'func f():\n\tGame.notify("Отменять нечего.")\n\tGame.notify("Кисть: %s." % name)\n'
        self.assertEqual(statuses(source), [("sink", "Отменять нечего."), ("bare", "Кисть: %s.")])

    def test_tell_is_a_sink(self):
        source = ('func f(p):\n\tp.tell("Удочка занята.", c)\n\t_tell_owner("Нора пуста.", c)\n'
                  '\tto._tell_owner("%s ушёл." % who, c)\n')
        self.assertEqual(statuses(source), [("sink", "Удочка занята."), ("sink", "Нора пуста."), ("bare", "%s ушёл.")])

    def test_control_text(self):
        source = 'func f():\n\tb.text = "Играть"\n\tb.text = "Чат: %s" % mode\n\tb.tooltip_text = "Подсказка"\n\tlocal = "Не узел"\n'
        self.assertEqual(statuses(source), [("control", "Играть"), ("bare", "Чат: %s"), ("control", "Подсказка"), ("bare", "Не узел")])

    def test_comparison_is_not_assignment(self):
        self.assertEqual(statuses('func f():\n\tif b.text == "Играть":\n\t\tpass\n'), [("bare", "Играть")])

    def test_log_calls_are_skipped(self):
        source = 'func f():\n\tprint("СЕРВЕР: запущен")\n\tpush_error("Файл не найден: %s" % path)\n'
        self.assertEqual(statuses(source), [("skip", "СЕРВЕР: запущен"), ("skip", "Файл не найден: %s")])

    def test_mark_on_same_line(self):
        self.assertEqual(statuses('const SLOT: String = "s_Мастерская"   # i18n: нет\n'), [("skip", "s_Мастерская")])

    def test_mark_above_covers_whole_statement(self):
        source = '# i18n: таблица\nconst NAMES: Array = [\n\t"Камень",\n\t"Глина",\n]\nconst OTHER: String = "Дальше"\n'
        self.assertEqual(statuses(source), [("table", "Камень"), ("table", "Глина"), ("bare", "Дальше")])

    def test_translator_note(self):
        found = extract.scan_file("scripts/x.gd", 'func f():\n\t# TRANSLATORS: кнопка в главном меню\n\treturn tr("Играть")\n')
        self.assertEqual(found[0].note, "кнопка в главном меню")

    def test_skip_file(self):
        self.assertEqual(extract.scan_file("scripts/core/chat_filter.gd", 'const W = ["слово"]\n'), [])


class CatalogTest(unittest.TestCase):
    def test_same_text_in_two_files_is_one_entry(self):
        source = 'func f():\n\treturn tr("Играть")\n'
        found = extract.scan_file("scripts/a.gd", source) + extract.scan_file("scripts/b.gd", source)
        catalog = extract.catalog_of(found)
        self.assertEqual(len(catalog), 1)
        self.assertEqual(catalog[("", "Играть")].refs, ["scripts/a.gd", "scripts/b.gd"])

    def test_context_separates_entries(self):
        source = 'func f():\n\treturn [Tr.s("Назад"), Tr.s("Назад", "кнопка")]\n'
        self.assertEqual(sorted(extract.catalog_of(extract.scan_file("scripts/a.gd", source))), [("", "Назад"), ("кнопка", "Назад")])

    def test_skipped_strings_stay_out(self):
        self.assertEqual(extract.catalog_of(extract.scan_file("scripts/a.gd", 'func f():\n\tprint("Журнал")\n')), {})

    def test_unwrapped_strings_wait_outside_the_catalog(self):
        # Строку, до которой перевод не дошёл, переводчику давать рано: её всё равно не покажут.
        source = 'func f():\n\tvar a = "Мимо перевода"\n\treturn tr("Через перевод")\n'
        self.assertEqual(list(extract.catalog_of(extract.scan_file("scripts/a.gd", source))), [("", "Через перевод")])


class PoTest(unittest.TestCase):
    def test_round_trip(self):
        entries = [
            extract.Entry("Играть", msgstr=["Play"], refs=["scripts/a.gd"], notes=["кнопка"]),
            extract.Entry("Назад", context="кнопка", msgstr=["Back"], refs=["scripts/a.gd"]),
            extract.Entry("блок", plural="блоков", msgstr=["block", "blocks"], refs=["scripts/b.gd"]),
            extract.Entry('Строка с "кавычками"\nи переносом', msgstr=['A "quoted"\nline'], refs=["scripts/c.gd"]),
        ]
        header = {"Language": "en", "Plural-Forms": "nplurals=2; plural=(n != 1);"}
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "en.po"
            extract.write_po(path, header, entries)
            read_header, read_entries = extract.read_po(path)
        self.assertEqual(read_header["Language"], "en")
        self.assertEqual(extract.plural_count(read_header), 2)
        by_key = {entry.key: entry for entry in read_entries}
        self.assertEqual(by_key[("", "Играть")].msgstr, ["Play"])
        self.assertEqual(by_key[("", "Играть")].notes, ["кнопка"])
        self.assertEqual(by_key[("кнопка", "Назад")].msgstr, ["Back"])
        self.assertEqual(by_key[("", "блок")].msgstr, ["block", "blocks"])
        self.assertEqual(by_key[("", 'Строка с "кавычками"\nи переносом')].msgstr, ['A "quoted"\nline'])

    def test_sync_keeps_translations_adds_new_and_drops_gone(self):
        old = [extract.Entry("Играть", msgstr=["Play"]), extract.Entry("Ушедшая", msgstr=["Gone"])]
        catalog = extract.catalog_of(extract.scan_file("scripts/a.gd", 'func f():\n\treturn [tr("Играть"), tr("Новая")]\n'))
        entries, added, removed = extract.sync_po({}, old, catalog)
        self.assertEqual((added, removed), (1, 1))
        self.assertEqual({entry.msgid: entry.msgstr for entry in entries}, {"Играть": ["Play"], "Новая": [""]})

    def test_placeholders(self):
        self.assertEqual(extract.placeholders("Схема «%s»: %d из %d, 100%%"), ["%s", "%d", "%d"])
        self.assertEqual(extract.placeholders("{b} и {a}"), ["{a}", "{b}"])

    def test_check_po_finds_wrong_placeholders_and_missing(self):
        source = 'func f():\n\treturn [tr("Кисть: %s."), tr("Играть"), tr("{a} и {b}")]\n'
        catalog = extract.catalog_of(extract.scan_file("scripts/a.gd", source))
        entries = [extract.Entry("Кисть: %s.", msgstr=["Brush."]), extract.Entry("{a} и {b}", msgstr=["{b} and {a}"])]
        problems, missing, stale = extract.check_po("en", {}, entries, catalog)
        self.assertEqual(missing, 1)
        self.assertEqual(stale, 0)
        self.assertEqual(len(problems), 1)
        self.assertIn("Кисть: %s.", problems[0])


class MergeTest(unittest.TestCase):
    def test_merge_fills_known_and_reports_unknown(self):
        entries = [extract.Entry("Назад"), extract.Entry("Назад", "кнопка"), extract.Entry("блок", plural="блоков", msgstr=["", ""])]
        done, unknown = extract.merge_translations(entries, {
            "Назад": "Back",
            "кнопка\u0004Назад": "Go back",
            "блок": ["block", "blocks"],
            "Такой строки нет": "Nope",
        })
        self.assertEqual((done, unknown), (3, ["Такой строки нет"]))
        self.assertEqual([entry.msgstr for entry in entries], [["Back"], ["Go back"], ["block", "blocks"]])

    def test_edges_must_match(self):
        catalog = extract.catalog_of([extract.Found("scripts/x.gd", 1, "Сеть: ", "tr"), extract.Found("scripts/x.gd", 2, "  (вы)", "tr")])
        entries = [extract.Entry("Сеть: ", msgstr=["Network:"]), extract.Entry("  (вы)", msgstr=["  (you)"])]
        problems, missing, _ = extract.check_po("en", {}, entries, catalog)
        self.assertEqual(missing, 0)
        self.assertEqual(len(problems), 1)
        self.assertIn("пробелы по краям", problems[0])


class BaselineTest(unittest.TestCase):
    def test_growth_is_a_problem_and_shrink_is_not(self):
        counts = {"scripts/a.gd": 3, "scripts/new.gd": 1}
        problems = extract.check_baseline(counts, {"scripts/a.gd": 5})
        self.assertEqual(len(problems), 1)
        self.assertIn("scripts/new.gd", problems[0])

    def test_counts_only_bare(self):
        found = extract.scan_file("scripts/a.gd", 'func f():\n\tvar a = "Голая"\n\tvar b = tr("Обёрнутая")\n\tprint("Журнал")\n')
        self.assertEqual(extract.bare_counts(found), {"scripts/a.gd": 1})


class TablesTest(unittest.TestCase):
    def test_file_directive_marks_table_builders(self):
        source = ('# i18n: таблицы _add_item_def:1\n'
                  'func f():\n\t_add_item_def(IDs.I.COAL, "Уголь", Color.BLACK, "lump", 99, "")\n'
                  '\t_add_item_def(IDs.I.DOOR, "Дверь", WOOD, "door", 20,\n\t\t\t"tile:%d" % IDs.T.DOOR)\n'
                  '\tother(1, "Голая")\n')
        self.assertEqual(statuses(source), [("table", "Уголь"), ("table", "Дверь"), ("bare", "Голая")])

    def test_only_the_named_argument_and_only_whole(self):
        source = ('# i18n: таблицы _add:1\n'
                  'func f(n):\n\t_add("Ключ", "Имя")\n\t_add(1, "Имя %d" % n)\n\tself._add(2, "Ещё имя")\n\tbox._add(3, "Чужое")\n')
        self.assertEqual(statuses(source), [("bare", "Ключ"), ("table", "Имя"), ("bare", "Имя %d"), ("table", "Ещё имя"),
                                            ("bare", "Чужое")])

    def test_table_strings_go_to_the_catalog(self):
        found = extract.scan_file("scripts/x.gd", '# i18n: таблицы _add:1\nfunc f():\n\t_add(1, "Уголь")\n')
        self.assertEqual(list(extract.catalog_of(found)), [("", "Уголь")])
        self.assertEqual(extract.bare_counts(found), {})

    def test_single_and_plural_directive_do_not_clash(self):
        # «таблица» — пометка оператора, «таблицы» — пометка файла: одно в другом не читается.
        source = '# i18n: таблицы _add:0\nconst A: Array = ["Раз"]\nconst B: Array = ["Два"]   # i18n: таблица\n'
        self.assertEqual(statuses(source), [("bare", "Раз"), ("table", "Два")])


class LabelsTest(unittest.TestCase):
    def test_file_directive_marks_label_helpers(self):
        source = ('# i18n: надписи _button _field_row:1\n'
                  'func f():\n\tvar a = _button("Играть")\n\t_field_row(page, "Порт", edit)\n\tvar b = _button("Ещё %d" % n)\n\tother("Голая")\n')
        self.assertEqual(statuses(source), [("control", "Играть"), ("control", "Порт"), ("bare", "Ещё %d"), ("bare", "Голая")])

    def test_literals_joined_by_plus_are_one_string(self):
        source = '# i18n: надписи _note\nfunc f():\n\t_note("Первая половина. "\n\t\t\t+ "Вторая половина.")\n'
        self.assertEqual(statuses(source), [("control", "Первая половина. Вторая половина.")])

    def test_label_argument_on_its_own_line(self):
        source = '# i18n: надписи _cell:1\nfunc f():\n\t_cell(grid,\n\t\t\t"Пояснение с новой строки.")\n'
        self.assertEqual(statuses(source), [("control", "Пояснение с новой строки.")])

    def test_method_call_binds_tighter_than_plus(self):
        # "а: " + ", ".join(x): вторая строка — владелец вызова, а не продолжение первой.
        source = 'func f(ips):\n\treturn "Адреса: " + ", ".join(ips)\n'
        self.assertEqual(statuses(source), [("bare", "Адреса: ")])

    def test_format_binds_tighter_than_plus(self):
        source = 'func f(n):\n\treturn "Всего " + "котиков: %d" % n\n'
        self.assertEqual(statuses(source), [("bare", "Всего "), ("bare", "котиков: %d")])

    def test_format_argument_is_not_joined(self):
        source = 'func f(fmt):\n\treturn fmt % "котик" + " и птица"\n'
        self.assertEqual(statuses(source), [("bare", "котик"), ("bare", " и птица")])

    def test_plus_with_a_variable_is_not_joined(self):
        self.assertEqual(statuses('func f():\n\tvar a = "Ник: " + err\n'), [("bare", "Ник: ")])



class CaseTest(unittest.TestCase):
    """Регистр переведённого текста — Tr.upper, Tr.lower, Tr.cap (турецкие İ и ı)."""

    def problems(self, source: str, path: str = "scripts/x.gd") -> list[str]:
        return extract.case_problems_in(path, source)

    def test_lower_of_translation_is_flagged(self):
        found = self.problems('\tvar a = tr(DB.item_name(int(r[0]))).to_lower()\n')
        self.assertEqual(len(found), 1)
        self.assertIn("Tr.lower", found[0])
        self.assertIn("scripts/x.gd:1", found[0])

    def test_upper_of_static_translation_is_flagged(self):
        found = self.problems('\treturn Tr.s("ДНЕВНИК %s") % Tr.s(Lore.CREW_NAME_GEN).to_upper()\n')
        self.assertEqual(len(found), 1)
        self.assertIn("Tr.upper", found[0])

    def test_first_letter_is_flagged(self):
        self.assertEqual(len(self.problems("\treturn s.substr(0, 1).to_upper() + s.substr(1)\n")), 1)
        self.assertEqual(len(self.problems("\treturn s.left(1).to_upper() + s.substr(1)\n")), 1)

    def test_keys_and_variables_pass(self):
        source = ('\tvar h: String = host.strip_edges().to_lower()\n'
                  '\tvar i: int = IDs.I.keys().find(k.to_upper())\n'
                  '\tvar name: String = Tr.lower(Tr.s(DB.item_name(id)))\n'
                  '\t# tr(x).to_lower() в комментарии\n'
                  '\tvar t: String = tr("Ключ").to_lower()   # i18n: регистр\n')
        self.assertEqual(self.problems(source), [])

    def test_tr_itself_is_the_owner(self):
        self.assertEqual(self.problems("\treturn text.left(1).to_upper() + text.substr(1)\n", extract.CASE_OWNER), [])

    def test_project_has_no_case_problems(self):
        self.assertEqual(extract.case_problems(extract.ROOT), [])


class GuestTest(unittest.TestCase):
    """Строку для гостя переводит гость: Tr.pack и Tr.word, а не tr() у хозяина мира (ADR-013, Л3к)."""

    def problems(self, source: str, others: str = "") -> list[str]:
        functions, comments = extract.functions_of("scripts/x.gd", source)
        named: dict[str, list] = {}
        for function in functions + extract.functions_of("scripts/y.gd", others)[0]:
            named.setdefault(function.name, []).append(function)
        makers = {name: found[0] for name, found in named.items() if len(found) == 1 and found[0].text and found[0].ready}
        return extract.guest_problems_in(functions, comments, makers)

    def test_translation_inside_the_call(self):
        found = self.problems('func f(p):\n\tp.tell(tr("Серия %d!") % n, C)\n')
        self.assertEqual(len(found), 1)
        self.assertIn("scripts/x.gd:2", found[0])
        self.assertIn("Tr.pack", found[0])

    def test_variable_built_before_the_call(self):
        source = ('func _walk_away(c) -> void:\n\tvar said: String = tr("%s ушёл.") % [Farm.customer_name(1),\n\t\t\t2]\n'
                  '\tif c:\n\t\tsaid += " Да."\n\t_tell_owner(said, C)\n')
        self.assertEqual(len(self.problems(source)), 1)

    def test_word_put_into_a_pack_and_a_list(self):
        source = 'func f(h):\n\tvar who: String = Tr.s("Большой Мур")\n\th.tell(Tr.pack("Гол! {who}", {"who": who}))\n'
        self.assertEqual(len(self.problems(source)), 1)
        source = 'func f(h):\n\tvar parts: Array = []\n\tparts.append(tr("раз"))\n\th.tell(Tr.join(parts))\n'
        self.assertEqual(len(self.problems(source)), 1)

    def test_function_that_returns_a_translation(self):
        other = 'static func clue(inv) -> String:\n\treturn tr("Мудрец: %s.") % Tr.s(HOW[1])\n'
        found = self.problems('func f(p):\n\tp.tell(choir.clue(p.inv), LIGHT)\n', other)
        self.assertEqual(len(found), 1)
        self.assertIn("scripts/y.gd:1", found[0])

    def test_packed_lines_and_local_ones_pass(self):
        source = ('func f(p):\n\tvar who: String = Tr.word("Большой Мур")\n\tp.tell(Tr.pack("Гол! {who}", {"who": who}))\n'
                  '\tp.tell("Целая строка — ключ")\n\tGame.notify(tr("Себе: %d") % 2)\n'
                  '\tprint(tr("журнал"))\n\tvar mine: String = tr("Себе")\n\tp._notify(mine, C)   # i18n: своему\n')
        self.assertEqual(self.problems(source), [])

    def test_the_other_arguments_do_not_matter(self):
        self.assertEqual(self.problems('func f(p):\n\tp.tell("Ключ", color_of(tr("Ключ")))\n'), [])

    def test_comparison_is_not_assignment(self):
        source = ('func f(p):\n\tif kind == tr("Прокат"):\n\t\treturn\n'
                  '\tvar why: String = refusal(1 if big else 2)\n\tp.tell(why)\n')
        self.assertEqual(self.problems(source), [])

    def test_list_of_lines_told_one_by_one(self):
        other = ('func turned_note(_hero) -> PackedStringArray:\n\tvar out: PackedStringArray = PackedStringArray()\n'
                 '\tout.append(tr("Ящик червя: %s.") % name)\n\treturn out\n')
        source = 'func f(p):\n\tfor line in box.turned_note(p):\n\t\tp._notify(String(line), C)\n'
        self.assertEqual(len(self.problems(source, other)), 1)

    def test_project_speaks_to_guests_in_their_language(self):
        self.assertEqual(extract.guest_problems(extract.ROOT), [])


class WorldTest(unittest.TestCase):
    """Текст файла мира (worlds/*.json) для игрока — в каталог (WORLD_FIELDS)."""

    SOURCE = """{
      "title": "Тихая поляна", "author": "Мур-Глитч", "description": "Описание в игре не показывают.",
      "blocks": [{"key": "tile", "name": "Розовый кафель"}],
      "cards": [{"name": "Лестница", "tape": "шаг шаг кругом"}],
      "structures": [{"name": "Беседка", "legend": {"C": {"state": {"tape": "шаг жди"}}}}],
      "lore": {"intro": [" Это поляна. "], "chapters": [{"title": "Глава", "text": "Текст главы."}]},
      "npcs": [{"i": 0, "name": "Брат Уголёк", "role": "монах", "hello": "Привет!", "thanks": "Спасибо!"}],
      "keeper": {"name": "Попрыгун", "keeps": ["Беседка"], "patches": ["сердечко"], "prompt": "Ты добрый котик.",
                 "areas": [{"name": "Старт"}],
                 "phrases": {"hello": ["Привет, {nick}!", "Заходи."], "done": ["Готово.", "OK"]}}
    }"""

    def texts(self, source: str) -> list[str]:
        return [item.text for item in extract.scan_world("worlds/x.json", source)]

    def test_player_fields_are_collected_as_tables(self):
        found = extract.scan_world("worlds/x.json", self.SOURCE)
        self.assertEqual({item.status for item in found}, {"table"})
        self.assertEqual({item.path for item in found}, {"worlds/x.json"})
        self.assertEqual([item.text for item in found], [
            "Тихая поляна", "Розовый кафель", "Лестница", "Беседка", "Попрыгун", "Привет, {nick}!", "Заходи.", "Готово.",
            "Это поляна.", "Глава", "Текст главы.", "Брат Уголёк", "монах", "Привет!", "Спасибо!"])

    def test_keys_and_model_text_stay_out(self):
        texts = self.texts(self.SOURCE)
        for skipped in ["Мур-Глитч", "Описание в игре не показывают.", "шаг шаг кругом", "шаг жди", "сердечко",
                        "Ты добрый котик.", "Старт", "OK"]:
            self.assertNotIn(skipped, texts)

    def test_repeats_and_broken_files(self):
        twice = '{"title": "Мир", "structures": [{"name": "Мир"}, {"name": "Мир"}]}'
        self.assertEqual(self.texts(twice), ["Мир"])
        self.assertEqual(self.texts("{не json"), [])
        self.assertEqual(self.texts('["список", "а не объект"]'), [])

    def test_lines_point_into_the_file(self):
        found = extract.scan_world("worlds/x.json", '{\n  "title": "Мир",\n  "keeper": {\n    "name": "Сосед"\n  }\n}')
        self.assertEqual([(item.text, item.line) for item in found], [("Мир", 2), ("Сосед", 4)])

    def test_project_worlds_reach_the_catalog(self):
        catalog = extract.catalog_of(extract.scan_project(extract.ROOT))
        self.assertIn(("", "Привет, {nick}! Я Пончик. Котолёт в порту возит в другие миры — загляни на доску."), catalog)
        self.assertIn("worlds/murgrad.json", catalog[("", "Навес у порта")].refs)


if __name__ == "__main__":
    unittest.main()
