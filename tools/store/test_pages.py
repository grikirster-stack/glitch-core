"""Страницы для магазина (tools/store/pages.py, ADR-017): заготовка → страница."""

import io
import re
import tempfile
import unittest
import unittest.mock
import urllib.error
from pathlib import Path

import pages
from pages import PageError

FULL = {"ИЗДАТЕЛЬ": "Имя Фамилия", "ПОЧТА": "pochta@example.org"}


def plain(text: str) -> str:
    """Вместо GitHub: абзац с текстом как есть — тестам сеть не нужна."""
    return "<p>" + text + "</p>"


def note(slug: str) -> str:
    """Строка для читающего файл в репозитории: ведёт к собранной странице."""
    return f"<!--заготовка-->\n> Читать [здесь]({pages.ADDRESS}{slug}/).\n\n<!--/заготовка-->\n"


class Site:
    """Маленький репозиторий во временной папке: заготовки, как в настоящем, — две русские и
    их английский перевод (docs/en/)."""

    def __init__(self, rules: str = "", privacy: str = ""):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        (self.root / "docs").mkdir()
        self.write("docs/rules.md", rules or "# Правила\n\n" + note("rules") + "Пишите: **{{ПОЧТА}}**. И [политика](privacy.md).\n")
        self.write("docs/privacy.md", privacy or "# Политика\n\n" + note("privacy") + "Издатель — **{{ИЗДАТЕЛЬ}}**, почта — {{ПОЧТА}}.\n")
        self.write("docs/en/rules.md", "# Rules\n\n" + note("en/rules")
                   + "Write: **{{ПОЧТА}}**. And the [policy](privacy.md), the [chat](../chat.md).\n")
        self.write("docs/en/privacy.md", "# Policy\n\n" + note("en/privacy") + "Publisher — **{{ИЗДАТЕЛЬ}}**, mail — {{ПОЧТА}}.\n")

    def write(self, name: str, text: str) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def close(self) -> None:
        self.folder.cleanup()


class FillTests(unittest.TestCase):
    def test_values_stand_in_place_of_placeholders(self):
        text = pages.fill("Издатель — **{{ИЗДАТЕЛЬ}}**, писать: {{ПОЧТА}}.", FULL)
        self.assertEqual(text, "Издатель — **Имя Фамилия**, писать: pochta@example.org.")

    def test_without_values_fallback_words_stand(self):
        text = pages.fill("Издатель — **{{ИЗДАТЕЛЬ}}**, писать: {{ПОЧТА}}.", {})
        self.assertIn("**автор игры**", text)
        self.assertIn("[раздел обращений](https://github.com/grikirster-stack/glitch-core/issues/new)", text)
        # Пустое значение — то же, что его нет.
        self.assertEqual(pages.fill("{{ИЗДАТЕЛЬ}}", {"ИЗДАТЕЛЬ": ""}), "автор игры")

    def test_fallback_words_speak_the_language_of_the_page(self):
        text = pages.fill("Publisher — **{{ИЗДАТЕЛЬ}}**, write: {{ПОЧТА}}.", {}, "en")
        self.assertEqual(text, "Publisher — **the game's author**, write: "
                               "[the issues page](https://github.com/grikirster-stack/glitch-core/issues/new).")
        self.assertEqual(pages.fill("{{ИЗДАТЕЛЬ}}", FULL, "en"), "Имя Фамилия")     # значение — как есть

    def test_note_for_repository_readers_is_cut(self):
        text = "# Страница\n\n<!--заготовка-->\n> Вместо `{{ПОЧТА}}` встанет адрес.\n\n<!--/заготовка-->\nТекст.\n"
        self.assertEqual(pages.fill(text, FULL), "# Страница\n\nТекст.\n")

    def test_unknown_placeholder_stops_the_build(self):
        with self.assertRaises(PageError) as failure:
            pages.fill("Телефон: {{ТЕЛЕФОН}}", FULL)
        self.assertIn("ТЕЛЕФОН", str(failure.exception))

    def test_leftover_mark_stops_the_build(self):
        for broken in ("Начало {{ИЗДАТЕЛЬ без конца", "<!--заготовка-->не закрыта", "конец без начала }}"):
            with self.assertRaises(PageError, msg=broken):
                pages.fill(broken, FULL)


class ValuesTests(unittest.TestCase):
    def test_values_come_from_environment(self):
        values = pages.values_from({"STORE_PUBLISHER": "  Имя   Фамилия ", "STORE_EMAIL": "pochta@example.org\n"})
        self.assertEqual(values, FULL)
        self.assertEqual(pages.values_from({}), {"ИЗДАТЕЛЬ": "", "ПОЧТА": ""})

    def test_value_that_would_become_markup_is_refused(self):
        for env in ({"STORE_PUBLISHER": "Имя <b>Фамилия</b>"}, {"STORE_PUBLISHER": "[Имя](http://x)"},
                    {"STORE_PUBLISHER": "И"}, {"STORE_EMAIL": "не почта"}, {"STORE_EMAIL": "a@b"},
                    {"STORE_EMAIL": "a@b.c, d@e.f"}):
            with self.assertRaises(PageError, msg=str(env)):
                pages.values_from(env)

    def test_refusal_does_not_repeat_the_value(self):
        with self.assertRaises(PageError) as failure:
            pages.values_from({"STORE_EMAIL": "tajna-ne-pochta"})
        self.assertNotIn("tajna", str(failure.exception))


class RelinkTests(unittest.TestCase):
    def test_pages_link_to_each_other_inside_the_site(self):
        self.assertEqual(pages.relink("см. [политику](privacy.md)", "docs/rules.md"), "см. [политику](../privacy/)")
        self.assertEqual(pages.relink("[правила](rules.md#для-игроков)", "docs/privacy.md"), "[правила](../rules/)")

    def test_other_files_lead_to_the_repository(self):
        base = "https://github.com/grikirster-stack/glitch-core/blob/main/"
        self.assertEqual(pages.relink("[чат](chat.md#модератор)", "docs/rules.md"), f"[чат]({base}docs/chat.md#модератор)")
        self.assertEqual(pages.relink("[код](../scripts/net/net_chat.gd)", "docs/rules.md"), f"[код]({base}scripts/net/net_chat.gd)")

    def test_full_addresses_anchors_and_pictures_stay(self):
        for text in ("[сайт](https://example.org/a.md)", "[почта](mailto:a@example.org)", "[вверх](#коротко)",
                     "![кадр](img/shot.png)"):
            self.assertEqual(pages.relink(text, "docs/rules.md"), text)

    def test_pages_of_one_language_link_inside_their_folder(self):
        """Английские страницы лежат в en/: соседняя — «../privacy/», русская — «../../rules/»."""
        self.assertEqual(pages.relink("the [policy](privacy.md)", "docs/en/rules.md"), "the [policy](../privacy/)")
        self.assertEqual(pages.relink("[по-русски](../rules.md)", "docs/en/privacy.md"), "[по-русски](../../rules/)")
        self.assertEqual(pages.link_between("rules", "en/rules"), "../en/rules/")
        base = "https://github.com/grikirster-stack/glitch-core/blob/main/"
        self.assertEqual(pages.relink("[chat](../chat.md)", "docs/en/rules.md"), f"[chat]({base}docs/chat.md)")

    def test_link_out_of_the_repository_stops_the_build(self):
        with self.assertRaises(PageError):
            pages.relink("[чужое](../../etc/passwd)", "docs/rules.md")


class TidyTests(unittest.TestCase):
    def test_heading_anchors_go_and_tables_get_a_scrolling_wrap(self):
        raw = ('<div class="markdown-heading"><h2 class="heading-element">Раздел</h2>'
               '<a id="user-content-раздел" class="anchor" aria-label="Permalink: Раздел" href="#раздел">'
               '<span aria-hidden="true" class="octicon octicon-link"></span></a></div>\n<table>\n<tr><td>а</td></tr>\n</table>')
        clean = pages.tidy(raw)
        self.assertNotIn("anchor", clean)
        self.assertIn('<h2 class="heading-element">Раздел</h2>', clean)
        self.assertIn('<div class="wide"><table>', clean)
        self.assertIn("</table></div>", clean)


class BuildTests(unittest.TestCase):
    def setUp(self):
        self.site = Site()
        self.addCleanup(self.site.close)
        self.out = self.site.root / "_site"

    def read(self, name: str) -> str:
        return (self.out / name).read_text(encoding="utf-8")

    def test_site_has_a_front_page_and_a_folder_per_page(self):
        made = pages.build(self.site.root, self.out, FULL, render=plain, rev="0123456789abcdef")
        self.assertEqual([path.relative_to(self.out).as_posix() for path in made],
                         ["rules/index.html", "privacy/index.html", "en/rules/index.html", "en/privacy/index.html",
                          "index.html"])
        self.assertTrue((self.out / ".nojekyll").is_file())
        front = self.read("index.html")
        self.assertIn('<a href="rules/">Правила</a>', front)
        self.assertIn('<a href="privacy/">Политика</a>', front)
        self.assertIn('<div lang="en">', front)
        self.assertIn('<a href="en/rules/">Rules</a>', front)
        self.assertIn("правка 0123456", front)

    def test_english_page_speaks_english_and_leads_to_its_russian_twin(self):
        pages.build(self.site.root, self.out, pages.values_from({}), render=plain, rev="0123456789abcdef")
        rules = self.read("en/rules/index.html")
        self.assertIn('<html lang="en">', rules)
        self.assertIn("<title>Rules — Mur-Glitch</title>", rules)
        self.assertIn("[the issues page](https://github.com/grikirster-stack/glitch-core/issues/new)", rules)
        self.assertIn("**the game's author**", self.read("en/privacy/index.html"))
        self.assertIn('<a href="../../">Mur-Glitch</a>', rules)                       # подвал: главная
        self.assertIn('<a href="../privacy/">Policy</a>', rules)                       # соседняя английская
        self.assertIn('<a href="../../rules/" lang="ru">Русский</a>', rules)           # она же по-русски
        self.assertIn("Built from", rules)
        self.assertIn("revision 0123456", rules)
        self.assertIn("[policy](../privacy/)", rules)
        self.assertIn('<a href="../en/rules/" lang="en">English</a>', self.read("rules/index.html"))
        self.assertIn('<html lang="ru">', self.read("rules/index.html"))

    def test_page_in_a_language_without_words_is_refused(self):
        odd = pages.PAGES + (pages.Page("docs/rules.md", "xx/rules", "xx"),)
        with unittest.mock.patch.object(pages, "PAGES", odd):
            with self.assertRaises(PageError) as failure:
                pages.build(self.site.root, self.out, FULL, render=plain)
            self.assertIn("xx", str(failure.exception))
            self.assertIn("docs/rules.md: язык xx без слов сайта (pages.py, WORDS)",
                          pages.template_problems(self.site.root))
        self.assertFalse(self.out.exists())

    def test_publisher_and_mail_stand_on_the_page(self):
        pages.build(self.site.root, self.out, FULL, render=plain)
        privacy = self.read("privacy/index.html")
        self.assertIn("Издатель — **Имя Фамилия**, почта — pochta@example.org.", privacy)
        self.assertIn("<title>Политика — Мур-Глитч</title>", privacy)
        self.assertIn('<meta name="viewport" content="width=device-width, initial-scale=1">', privacy)
        self.assertIn('<a href="../rules/">Правила</a>', privacy)          # подвал: соседняя страница
        self.assertIn("blob/main/docs/privacy.md", privacy)                 # и откуда страница собрана
        self.assertIn("[политика](../privacy/)", self.read("rules/index.html"))

    def test_without_them_the_page_names_the_author_and_the_issues(self):
        pages.build(self.site.root, self.out, pages.values_from({}), render=plain)
        privacy = self.read("privacy/index.html")
        self.assertIn("**автор игры**", privacy)
        self.assertIn("issues/new", privacy)
        for name in ("privacy/index.html", "rules/index.html", "index.html"):
            self.assertNotIn("{{", self.read(name), name)

    def test_broken_template_writes_nothing(self):
        self.site.write("docs/privacy.md", "# Политика\n\nТелефон: {{ТЕЛЕФОН}}\n")
        with self.assertRaises(PageError):
            pages.build(self.site.root, self.out, FULL, render=plain)
        self.assertFalse(self.out.exists())

    def test_page_without_a_title_is_refused(self):
        self.site.write("docs/rules.md", "Пишите: {{ПОЧТА}}\n")
        with self.assertRaises(PageError) as failure:
            pages.build(self.site.root, self.out, FULL, render=plain)
        self.assertIn("docs/rules.md", str(failure.exception))

    def test_placeholder_that_survived_rendering_is_refused(self):
        with self.assertRaises(PageError):
            pages.build(self.site.root, self.out, FULL, render=lambda text: "<p>{{ИЗДАТЕЛЬ}}</p>")


class CheckTests(unittest.TestCase):
    def test_templates_of_the_repository_are_sound(self):
        self.assertEqual(pages.template_problems(pages.ROOT), [])

    def test_mail_address_in_a_template_is_a_problem(self):
        site = Site(privacy="# Политика\n\n" + note("privacy") + "Пишите: {{ПОЧТА}} или lichnaya@example.org\n")
        self.addCleanup(site.close)
        problems = pages.template_problems(site.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("docs/privacy.md", problems[0])
        self.assertNotIn("lichnaya@example.org", problems[0])     # сам адрес в журнал не идёт

    def test_unknown_placeholder_and_missing_contact_are_problems(self):
        site = Site(rules="# Правила\n\n{{ТЕЛЕФОН}}\n")
        self.addCleanup(site.close)
        problems = " | ".join(pages.template_problems(site.root))
        self.assertIn("ТЕЛЕФОН", problems)
        self.assertIn("нет {{ПОЧТА}}", problems)

    def test_template_must_lead_the_reader_to_the_built_page(self):
        """Файл в репозитории открывают прежние версии игры: в нём должна быть ссылка на страницу."""
        site = Site(rules="# Правила\n\nПишите: {{ПОЧТА}}\n")
        self.addCleanup(site.close)
        self.assertEqual(pages.template_problems(site.root),
                         [f"docs/rules.md: в куске «заготовка» нет ссылки на страницу {pages.ADDRESS}rules/"])
        # Ссылка на чужую страницу или вне куска «заготовка» не считается.
        site.write("docs/rules.md", "# Правила\n\n" + note("privacy") + f"Пишите: {{{{ПОЧТА}}}}, читать [тут]({pages.ADDRESS}rules/)\n")
        self.assertEqual(len(pages.template_problems(site.root)), 1)

    def test_site_address_and_pages_come_from_the_shared_file(self):
        """site.json читает и проверка меню игры: адрес — https, страницы — файлы репозитория."""
        self.assertTrue(pages.ADDRESS.startswith("https://") and pages.ADDRESS.endswith("/"))
        self.assertEqual([(page.slug, page.lang) for page in pages.PAGES],
                         [("rules", "ru"), ("privacy", "ru"), ("en/rules", "en"), ("en/privacy", "en")])
        for page in pages.PAGES:
            self.assertTrue((pages.ROOT / page.source).is_file(), page.source)
            self.assertEqual(pages.address_of(page), f"{pages.ADDRESS}{page.slug}/")

    def test_game_buttons_open_the_built_pages(self):
        """Кнопки «Правила целиком» и «Политика данных» (scripts/ui/main_menu.gd) ведут на страницы
        этого сайта. То же с другой стороны сверяет проверка меню игры."""
        menu = (pages.ROOT / "scripts" / "ui" / "main_menu.gd").read_text(encoding="utf-8")
        in_game = dict(re.findall(r'^const ((?:RULES|PRIVACY)_URL(?:_EN)?): String = "([^"]+)"', menu, re.M))
        built = {page.slug: pages.address_of(page) for page in pages.PAGES}
        self.assertEqual(in_game, {"RULES_URL": built["rules"], "PRIVACY_URL": built["privacy"],
                                   "RULES_URL_EN": built["en/rules"], "PRIVACY_URL_EN": built["en/privacy"]})

    def test_missing_template_is_a_problem(self):
        site = Site()
        self.addCleanup(site.close)
        (site.root / "docs" / "rules.md").unlink()
        self.assertEqual(pages.template_problems(site.root), ["docs/rules.md: файла нет"])


class LeakTests(unittest.TestCase):
    def setUp(self):
        self.site = Site()
        self.addCleanup(self.site.close)

    def test_publisher_in_a_file_is_found_and_not_repeated(self):
        self.site.write("docs/about.md", "Игру сделал имя фамилия.\n")
        self.site.write("notes.txt", "Писать: POCHTA@example.org\n")
        (self.site.root / "picture.png").write_bytes(b"\x89PNG\x00\xff\xfe")
        files = ["docs/about.md", "docs/rules.md", "notes.txt", "picture.png", "gone.md"]
        found = pages.leaks(self.site.root, FULL, files)
        self.assertEqual(found, ["docs/about.md: имя издателя", "notes.txt: почта издателя"])

    def test_without_values_there_is_nothing_to_look_for(self):
        self.site.write("docs/about.md", "Игру сделал Имя Фамилия.\n")
        self.assertEqual(pages.leaks(self.site.root, {"ИЗДАТЕЛЬ": "", "ПОЧТА": ""}, ["docs/about.md"]), [])


class RenderTests(unittest.TestCase):
    def reply(self, text: str):
        answer = unittest.mock.MagicMock()
        answer.read.return_value = text.encode("utf-8")
        answer.__enter__.return_value = answer
        return answer

    def test_broken_connection_is_tried_again(self):
        attempts = [OSError("связь оборвалась"), OSError("ещё раз"), self.reply("<p>готово</p>")]
        with unittest.mock.patch("urllib.request.urlopen", side_effect=attempts) as opened:
            self.assertEqual(pages.github_markdown("текст", "ключ", pause=0), "<p>готово</p>")
        self.assertEqual(opened.call_count, 3)
        request = opened.call_args.args[0]
        self.assertEqual(request.get_header("Authorization"), "Bearer ключ")
        self.assertIn('"mode": "markdown"', request.data.decode("utf-8"))
        self.assertIn("текст", request.data.decode("utf-8"))          # русские буквы — как есть

    def test_connection_that_never_comes_back_stops_the_build(self):
        with unittest.mock.patch("urllib.request.urlopen", side_effect=OSError("нет сети")) as opened:
            with self.assertRaises(PageError):
                pages.github_markdown("текст", pause=0, tries=3)
        self.assertEqual(opened.call_count, 3)

    def test_refusal_is_not_retried(self):
        refused = urllib.error.HTTPError(pages.MARKDOWN_API, 403, "Forbidden", None, io.BytesIO(b""))
        with unittest.mock.patch("urllib.request.urlopen", side_effect=refused) as opened:
            with self.assertRaises(PageError) as failure:
                pages.github_markdown("текст", pause=0)
        self.assertEqual(opened.call_count, 1)
        self.assertIn("403", str(failure.exception))


class MainTests(unittest.TestCase):
    def run_main(self, argv, env):
        out, err = io.StringIO(), io.StringIO()
        with unittest.mock.patch("sys.stdout", out), unittest.mock.patch("sys.stderr", err):
            code = pages.main(argv, env)
        return code, out.getvalue(), err.getvalue()

    def test_check_passes_on_the_repository(self):
        code, out, err = self.run_main(["--check"], {})
        self.assertEqual((code, err), (0, ""))
        self.assertIn("заготовки в порядке", out)

    def test_check_fails_when_the_publisher_lies_in_the_repository(self):
        site = Site()
        self.addCleanup(site.close)
        site.write("docs/about.md", "Игру сделал Имя Фамилия.\n")
        with unittest.mock.patch.object(pages, "tracked_files", return_value=["docs/about.md", "docs/rules.md", "docs/privacy.md"]):
            code, out, err = self.run_main(["--check", "--root", str(site.root)],
                                           {"STORE_PUBLISHER": "Имя Фамилия", "STORE_EMAIL": "pochta@example.org"})
        self.assertEqual(code, 1)
        self.assertIn("docs/about.md: имя издателя", err)
        self.assertNotIn("Имя Фамилия", out + err)

    def test_bad_value_stops_before_anything_is_built(self):
        code, _out, err = self.run_main(["--check"], {"STORE_EMAIL": "не почта"})
        self.assertEqual(code, 1)
        self.assertIn("STORE_EMAIL", err)

    def test_build_reports_what_it_wrote(self):
        site = Site()
        self.addCleanup(site.close)
        with unittest.mock.patch.object(pages, "github_markdown", side_effect=lambda text, token="": plain(text)):
            code, out, err = self.run_main(["--out", str(site.root / "_site"), "--root", str(site.root)], {})
        self.assertEqual((code, err), (0, ""))
        self.assertIn("встанут запасные слова", out)
        self.assertTrue((site.root / "_site" / "privacy" / "index.html").is_file())

    def test_no_work_is_an_error(self):
        with self.assertRaises(SystemExit), unittest.mock.patch("sys.stderr", io.StringIO()):
            pages.main([], {})


if __name__ == "__main__":
    unittest.main()
