"""Карточка магазина (tools/store/card.py, ADR-017): пределы полей и сборка."""

import hashlib
import io
import json
import struct
import tempfile
import unittest
import unittest.mock
import zlib
from pathlib import Path

import card
import pages
from card import CardError

FULL = {"ИЗДАТЕЛЬ": "Имя Фамилия", "ПОЧТА": "pochta@example.org"}
TEXTS = {
    "name": "Мур-Глитч",
    "short": "Котики строят машины из света",
    "description": "Песочница про котиков. " * 12,
    "whats_new": "Первый выпуск в магазине.",
    "keywords": "котики\nпесочница\nдети",
}


def png(width: int, height: int, pad: int = 0) -> bytes:
    """Самый маленький настоящий PNG нужного размера; pad — лишние байты в конце, для веса."""
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    head = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    return card.PNG_SIGNATURE + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(b"\0")) + chunk(b"IEND", b"") + b"\0" * pad


class Store:
    """Папка store/ во временном репозитории: карточка, которая проходит проверку."""

    def __init__(self, shots: int = 4, **texts):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        self.write("store/card.json", json.dumps({"package": "com.example.game", "languages": ["ru"],
                                                  "icon": "icon_512.png", "notes": ["В игре есть чат."]}))
        for name, text in {**TEXTS, **texts}.items():
            self.write(f"store/ru/{name}.txt", text + "\n")
        self.write_bytes("store/icon_512.png", png(512, 512))
        for number in range(shots):
            self.write_bytes(f"store/ru/shots/{number + 1:02d}.png", png(1920, 1080))
        self.write("channels/stable.json", json.dumps({"build": "v1.2.3"}))

    def write(self, name: str, text: str) -> None:
        self.write_bytes(name, text.encode("utf-8"))

    def write_bytes(self, name: str, data: bytes) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def close(self) -> None:
        self.folder.cleanup()


class CardCase(unittest.TestCase):
    def store(self, **options) -> Store:
        made = Store(**options)
        self.addCleanup(made.close)
        return made

    def one_problem(self, store: Store, part: str, **options) -> str:
        found = card.problems(store.root, **options)
        self.assertEqual(len(found), 1, found)
        self.assertIn(part, found[0])
        return found[0]


class LimitTests(CardCase):
    def test_card_within_limits_has_no_problems(self):
        self.assertEqual(card.problems(self.store().root), [])

    def test_card_of_the_repository_fits_the_limits(self):
        """Настоящая карточка: всё по пределам, кадры на месте."""
        self.assertEqual(card.problems(card.ROOT), [])

    def test_text_longer_or_shorter_than_the_field_is_a_problem(self):
        self.one_problem(self.store(name="Н" * 31), "store/ru/name.txt: 31 знаков, а нужно от 2 до 30")
        self.one_problem(self.store(short="К" * 35), "store/ru/short.txt: 35 знаков")
        self.one_problem(self.store(description="Коротко."), "store/ru/description.txt: 8 знаков")
        self.one_problem(self.store(description="Д" * 4001), "от 200 до 4000")
        self.one_problem(self.store(whats_new="Н" * 501), "store/ru/whats_new.txt")

    def test_missing_text_is_a_problem(self):
        store = self.store()
        (store.root / "store" / "ru" / "short.txt").unlink()
        self.one_problem(store, "store/ru/short.txt: 0 знаков")

    def test_address_mail_placeholder_and_markup_are_problems(self):
        base = TEXTS["description"]
        for extra, what in (("Сайт: https://example.org", "адрес сайта"), ("Пишите: a@example.org", "адрес почты"),
                            ("Издатель: {{ИЗДАТЕЛЬ}}", "подстановка"), ("**Жирно**", "знак разметки")):
            self.one_problem(self.store(description=base + extra), what)

    def test_one_line_fields_stay_one_line(self):
        self.one_problem(self.store(short="Котики строят\nмашины"), "поле в одну строку")
        self.assertEqual(card.problems(self.store(description=TEXTS["description"] + "\n\nВторой абзац.").root), [])

    def test_keywords_are_few_short_and_different(self):
        self.one_problem(self.store(keywords="\n".join(f"слово{n}" for n in range(9))), "слов 9, а нужно от 1 до 8")
        self.one_problem(self.store(keywords="котики\nдлинноеслово"), "«длинноеслово» длиннее 10 знаков")
        self.one_problem(self.store(keywords="котики\nКотики"), "слово повторяется")
        self.one_problem(self.store(keywords=""), "слов 0")

    def test_icon_is_a_png_of_the_store_size(self):
        store = self.store()
        store.write_bytes("store/icon_512.png", png(192, 192))
        self.one_problem(store, "значок — PNG 512×512, а тут 192×192")
        store.write("store/icon_512.png", "не картинка")
        self.one_problem(store, "файла нет или это не PNG")
        (store.root / "store" / "icon_512.png").unlink()
        self.one_problem(store, "файла нет или это не PNG")

    def test_shots_are_counted_measured_and_weighed(self):
        self.one_problem(self.store(shots=3), "кадров 3, а нужно от 4 до 5")
        self.one_problem(self.store(shots=6), "кадров 6")
        store = self.store()
        store.write_bytes("store/ru/shots/01.png", png(1280, 720))
        self.one_problem(store, "01.png: 1280×720, а нужно 1920×1080 или 1080×1920")
        store.write_bytes("store/ru/shots/01.png", png(1080, 1920))
        self.assertEqual(card.problems(store.root), [])
        store.write_bytes("store/ru/shots/01.png", png(1920, 1080, pad=card.SHOT_BYTES))
        self.one_problem(store, "01.png: 2048 КБ, а нужно не больше 2048")
        store.write_bytes("store/ru/shots/01.png", b"JFIF")
        self.one_problem(store, "01.png: это не PNG")

    def test_no_shots_yet_is_a_problem_only_when_they_are_due(self):
        store = self.store(shots=0)
        self.one_problem(store, "кадров 0")
        self.assertEqual(card.problems(store.root, need_shots=False), [])
        # Но уж если кадры есть, их число проверяется всегда.
        self.one_problem(self.store(shots=2), "кадров 2", need_shots=False)

    def test_broken_card_file_is_one_clear_problem(self):
        store = self.store()
        store.write("store/card.json", "{не json")
        self.one_problem(store, "store/card.json не читается")
        store.write("store/card.json", json.dumps({"languages": ["ru"]}))
        self.one_problem(store, "нужны package и languages")


class BuildTests(CardCase):
    def test_card_is_put_together_in_one_folder(self):
        store = self.store()
        out = store.root / "_card"
        made = card.build(store.root, out, FULL)
        names = sorted(path.relative_to(out).as_posix() for path in made)
        self.assertEqual(names, ["README.md", "card.json", "icon_512.png", "ru/description.txt", "ru/keywords.txt",
                                 "ru/name.txt", "ru/short.txt", "ru/shots/01.png", "ru/shots/02.png", "ru/shots/03.png",
                                 "ru/shots/04.png", "ru/whats_new.txt"])
        summary = json.loads((out / "card.json").read_text(encoding="utf-8"))
        self.assertEqual((summary["package"], summary["version"]), ("com.example.game", "v1.2.3"))
        self.assertEqual((summary["publisher"], summary["email"]), ("Имя Фамилия", "pochta@example.org"))
        self.assertEqual(summary["privacy_url"], pages.ADDRESS + "privacy/")
        self.assertEqual(summary["rules_url"], pages.ADDRESS + "rules/")
        self.assertEqual(summary["listings"]["ru"]["keywords"], ["котики", "песочница", "дети"])
        self.assertEqual(len(summary["listings"]["ru"]["shots"]), 4)
        self.assertEqual((out / "ru" / "name.txt").read_text(encoding="utf-8"), "Мур-Глитч\n")

    def test_memo_says_what_goes_where(self):
        store = self.store()
        card.build(store.root, store.root / "_card", FULL, version="v2.0.0")
        memo = (store.root / "_card" / "README.md").read_text(encoding="utf-8")
        for part in ("# Карточка «Мур-Глитч» — v2.0.0", "| Издатель | Имя Фамилия |", "| Почта поддержки | pochta@example.org |",
                     pages.ADDRESS + "privacy/", "`ru/short.txt` — 29 зн.", "4 в `ru/shots/`", "- В игре есть чат."):
            self.assertIn(part, memo)
        self.assertNotIn("Не хватает", memo)

    def test_without_secrets_the_card_has_no_publisher(self):
        store = self.store(shots=0)
        card.build(store.root, store.root / "_card", pages.values_from({}))
        summary = json.loads((store.root / "_card" / "card.json").read_text(encoding="utf-8"))
        self.assertEqual((summary["publisher"], summary["email"]), ("", ""))
        memo = (store.root / "_card" / "README.md").read_text(encoding="utf-8")
        self.assertIn("добавьте секрет STORE_PUBLISHER", memo)
        self.assertIn("**Не хватает:** издатель, почта", memo)
        self.assertIn("ещё не сняты", memo)

    def test_old_files_do_not_survive_a_rebuild(self):
        store = self.store()
        out = store.root / "_card"
        out.mkdir()
        (out / "старое.txt").write_text("прежняя сборка", encoding="utf-8")
        card.build(store.root, out, FULL)
        self.assertFalse((out / "старое.txt").exists())

    def test_card_out_of_limits_is_not_built(self):
        store = self.store(name="Н" * 40)
        with self.assertRaises(CardError) as failure:
            card.build(store.root, store.root / "_card", FULL)
        self.assertIn("store/ru/name.txt", str(failure.exception))
        self.assertFalse((store.root / "_card").exists())

    def test_version_must_look_like_a_release_tag(self):
        store = self.store()
        for version in ("1.2.3", "v1.2", "последняя"):
            with self.assertRaises(CardError, msg=version):
                card.build(store.root, store.root / "_card", FULL, version=version)
        (store.root / "channels" / "stable.json").unlink()
        with self.assertRaises(CardError):
            card.build(store.root, store.root / "_card", FULL)


class GetAppsTests(CardCase):
    version = "v0.93.0"
    revision = "0123456789abcdef0123456789abcdef01234567"
    apk_bytes = b"getapps APK from the test build"

    def candidate(self, store, *, package="com.example.game", version="0.93.0"):
        out = store.root / "build" / "out" / "getapps-card"
        apk = out.parent / f"glitch-core-{self.version}-android-getapps.apk"
        apk.parent.mkdir(parents=True)
        apk.write_bytes(self.apk_bytes)
        badging = store.root / "aapt.txt"
        badging.write_text(
            f"package: name='{package}' versionCode='9300' versionName='{version}' "
            "compileSdkVersion='36'\nsdkVersion:'24'\n", encoding="utf-8"
        )
        return out, card.GetAppsBuild(apk, badging, self.revision)

    def test_explicit_version_and_apk_identity_in_public_card(self):
        store = self.store()
        out, candidate = self.candidate(store)
        args = [
            "--root", str(store.root), "--out", str(out), "--version", self.version,
            "--getapps-apk", str(candidate.apk), "--getapps-badging", str(candidate.badging),
            "--revision", self.revision,
        ]
        env = {"STORE_PUBLISHER": "Тестовый издатель", "STORE_EMAIL": "contact@example.org"}
        with unittest.mock.patch("sys.stdout", io.StringIO()):
            self.assertEqual(card.main(args, env), 0)
        summary = json.loads((out / "card.json").read_text(encoding="utf-8"))
        self.assertEqual(summary["version"], self.version)
        expected = {
            "apk": candidate.apk.name,
            "version_code": 9300,
            "revision": self.revision,
            "sha256": hashlib.sha256(self.apk_bytes).hexdigest(),
        }
        self.assertEqual(summary["getapps"], expected)
        self.assertEqual((summary["publisher"], summary["email"]), ("", ""))
        self.assertEqual(len(summary["listings"]["ru"]["shots"]), 4)
        memo = (out / "README.md").read_text(encoding="utf-8")
        for marker in (f"../{candidate.apk.name}", "9300", self.revision, expected["sha256"], "`debug`"):
            self.assertIn(marker, memo)
        self.assertNotIn(env["STORE_EMAIL"], memo)
        self.assertNotIn(env["STORE_PUBLISHER"], memo)
        self.assertEqual(card.channel_build(store.root), "v1.2.3")

    def test_actual_apk_package_and_version_must_match_card(self):
        for package, version in (("com.example.other", "0.93.0"), ("com.example.game", "0.92.0")):
            with self.subTest(package=package, version=version):
                store = self.store()
                out, candidate = self.candidate(store, package=package, version=version)
                out.mkdir()
                old_card = out / "card.json"
                old_card.write_text("прежняя карточка", encoding="utf-8")
                with self.assertRaisesRegex(CardError, r"APK GetApps: .*; карточка:"):
                    card.build(store.root, out, {}, self.version, getapps=candidate)
                self.assertEqual(old_card.read_text(encoding="utf-8"), "прежняя карточка")

    def test_partial_cli_arguments_do_not_fall_back_to_stable(self):
        store = self.store()
        out, candidate = self.candidate(store)
        with self.assertRaises(SystemExit) as failure, unittest.mock.patch("sys.stderr", io.StringIO()) as stderr:
            card.main([
                "--root", str(store.root), "--out", str(out), "--getapps-apk", str(candidate.apk),
                "--getapps-badging", str(candidate.badging), "--revision", self.revision,
            ], {})
        self.assertEqual(failure.exception.code, 2)
        self.assertIn("--version", stderr.getvalue())
        self.assertFalse(out.exists())

    def test_incomplete_or_empty_export_cannot_get_a_card(self):
        store = self.store()
        out, candidate = self.candidate(store)
        with self.assertRaisesRegex(CardError, r"полный хеш коммита"):
            card.build(store.root, out, {}, self.version,
                       getapps=card.GetAppsBuild(candidate.apk, candidate.badging, self.revision[:8]))
        candidate.apk.write_bytes(b"")
        with self.assertRaisesRegex(CardError, r"APK GetApps пуст"):
            card.build(store.root, out, {}, self.version, getapps=candidate)
        candidate.badging.write_text("нет пакета в выводе", encoding="utf-8")
        with self.assertRaisesRegex(CardError, r"в выводе aapt"):
            card.build(store.root, out, {}, self.version, getapps=candidate)
        self.assertFalse(out.exists())

    def test_apk_must_be_the_named_getapps_export_next_to_card(self):
        store = self.store()
        out, candidate = self.candidate(store)
        wrong_files = (
            candidate.apk.with_name(f"glitch-core-{self.version}-android.apk"),
            out.parent.parent / candidate.apk.name,
        )
        for apk in wrong_files:
            with self.subTest(apk=apk.name, folder=apk.parent.name):
                apk.write_bytes(self.apk_bytes)
                with self.assertRaisesRegex(CardError, r"APK GetApps должен лежать рядом"):
                    card.build(store.root, out, {}, self.version,
                               getapps=card.GetAppsBuild(apk, candidate.badging, self.revision))
        self.assertFalse(out.exists())

    def test_card_with_apk_requires_screenshots(self):
        store = self.store(shots=0)
        out, candidate = self.candidate(store)
        with self.assertRaisesRegex(CardError, r"кадров 0"):
            card.build(store.root, out, {}, self.version, getapps=candidate)
        self.assertFalse(out.exists())


class MainTests(CardCase):
    def run_main(self, argv, env):
        out, err = io.StringIO(), io.StringIO()
        with unittest.mock.patch("sys.stdout", out), unittest.mock.patch("sys.stderr", err):
            code = card.main(argv, env)
        return code, out.getvalue(), err.getvalue()

    def test_check_names_every_problem(self):
        store = self.store(shots=1, name="Н" * 40)
        code, _out, err = self.run_main(["--check", "--root", str(store.root)], {})
        self.assertEqual(code, 1)
        self.assertIn("store/ru/name.txt", err)
        self.assertIn("кадров 1", err)

    def test_check_and_build_of_a_sound_card(self):
        store = self.store()
        code, out, err = self.run_main(["--check", "--out", str(store.root / "_card"), "--root", str(store.root)],
                                       {"STORE_PUBLISHER": "Имя Фамилия"})
        self.assertEqual((code, err), (0, ""))
        self.assertIn("по пределам магазина", out)
        self.assertIn("12 файлов", out)
        self.assertNotIn("Имя Фамилия", out)

    def test_bad_secret_stops_the_build(self):
        store = self.store()
        code, _out, err = self.run_main(["--out", str(store.root / "_card"), "--root", str(store.root)], {"STORE_EMAIL": "не почта"})
        self.assertEqual(code, 1)
        self.assertIn("STORE_EMAIL", err)

    def test_no_work_is_an_error(self):
        with self.assertRaises(SystemExit), unittest.mock.patch("sys.stderr", io.StringIO()):
            card.main([], {})


if __name__ == "__main__":
    unittest.main()
