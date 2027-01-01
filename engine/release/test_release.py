"""Выпуск Rust: номера, заметки и файл канала. python3 -m unittest discover -s engine/release"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import tarfile
import tempfile
import tomllib
import unittest
import unittest.mock
import zipfile

import release

ENGINE = Path(__file__).resolve().parents[1]


class Versions(unittest.TestCase):
    def test_the_first_release_goes_after_the_last_one_on_godot(self):
        self.assertIsNone(release.last_release(["rust-preview-449-c0b445d5", "rust-channel", "v0.93.24", "rust-v1.2"]))
        self.assertEqual(release.next_version(None, "patch"), (0, 94, 0))
        self.assertGreater(release.code_of(release.FIRST), 9323)

    def test_parts_are_numbers_and_not_letters(self):
        tags = ["rust-v0.94.2", "v0.94.9", "v0.94.10", "v0.94.3", "rust-preview-9-a", "v0.93.23"]
        last = release.last_release(tags)
        self.assertEqual(last, ((0, 94, 10), "v0.94.10"))
        self.assertEqual(release.next_version(last, "patch"), (0, 94, 11))
        self.assertEqual(release.next_version(last, "minor"), (0, 95, 0))
        self.assertEqual(release.next_version(last, "major"), (1, 0, 0))

    def test_the_code_grows_with_the_version(self):
        codes = [release.code_of(v) for v in [(0, 94, 0), (0, 94, 1), (0, 94, 99), (0, 95, 0), (1, 0, 0)]]
        self.assertEqual(codes, sorted(set(codes)))
        for far in [(0, 100, 0), (0, 94, 100)]:
            with self.assertRaises(ValueError):
                release.code_of(far)


class Notes(unittest.TestCase):
    def test_only_changes_in_the_game_are_news(self):
        for path in ["engine/src/hero.rs", "engine/client/i18n/menu.tsv", "i18n/en.po", "engine/client/android/Episode.java"]:
            self.assertTrue(release.is_for_players(["docs/README.md", path]), path)
        for path in ["docs/adr/0041-rust-net.md", "engine/README.md", "engine/tests/monkey/main.rs", "engine/client/tests/title.rs",
                     "engine/client/src/title/atelier/tests.rs", "engine/examples/verify_hero.rs", "engine/client/android/build.py",
                     "engine/release/release.py", ".github/workflows/episode.yml", "tools/hero_reference.gd", "i18n/glossary.md"]:
            self.assertFalse(release.is_for_players([path]), path)

    def test_the_history_names_every_pull_request(self):
        entries = [
            ("a1", "Merge pull request #2291 from grikirster-stack/fix/guide", "Rust: помощь мастерской\n\nподробности (#7)\n"),
            ("b2", "Котик машет лапой (#2300)", ""),
            ("c3", "Правка мимо PR", "Merge pull request #1 from x"),
        ]
        log = "\n".join(f"{commit}\x1f{subject}\x1f{body}\x1e" for commit, subject, body in entries)
        self.assertEqual(release.merged(log), [
            {"number": 2291, "title": "Rust: помощь мастерской", "commit": "a1"},
            {"number": 2300, "title": "Котик машет лапой", "commit": "b2"},
        ])
        self.assertEqual(release.merged(""), [])

    def test_titles_do_not_repeat_that_it_is_rust(self):
        for title, words in {
            "Rust: язык при первом запуске": "Язык при первом запуске",
            "Ателье на языке игрока (Rust)": "Ателье на языке игрока",
            "Модератор на сервере Rust": "Модератор на сервере Rust",
            "«Заводной шахтёр» считает камень для груза, как в Godot": "«Заводной шахтёр» считает камень для груза, как в Godot",
        }.items():
            self.assertEqual(release.headline(title), words)
        lines = release.news([{"number": 12, "title": "Второе"}, {"number": 3, "title": "Rust: первое"}])
        self.assertEqual(lines, ["- Первое (#3)", "- Второе (#12)"])
        self.assertEqual(release.news([]), ["- Мелкие починки."])

    def test_the_text_names_the_real_files(self):
        text = release.notes("0.94.3", ["- Новое (#1)"], release.NOTES.read_text("utf-8"))
        self.assertNotIn("{version}", text)
        self.assertIn(release.OLD_PROGRAM, text)
        with tempfile.TemporaryDirectory() as folder:
            made = {path.name for path in make(Path(folder))}
        named = set(re.findall(r"`(mur-glitch-v[^`]+)`", text))
        self.assertEqual(len(named), 8)
        self.assertLessEqual(named, made)


def make(folder):
    """Файлы выпуска 0.94.3 из маленьких подделок."""
    windows = folder / "windows"
    windows.mkdir()
    for name in ["mur-episode.exe", "THIRD_PARTY.txt", "Meeting.mgw"]:
        (windows / name).write_text(name)
    (folder / "mur-episode").write_text("linux")
    (folder / "game.apk").write_text("на место старой")
    (folder / "beside.apk").write_text("рядом")
    for system in ["linux-x86_64", "linux-aarch64", "windows"]:
        place = folder / "servers" / f"mur-server-{system}"
        place.mkdir(parents=True)
        (place / ("mur-server.exe" if system == "windows" else "mur-server")).write_text(system)
    release.pack(argparse.Namespace(
        repo="grikirster-stack/glitch-core", version="0.94.3", windows=windows, linux=folder / "mur-episode",
        game=folder / "game.apk", beside=folder / "beside.apk", servers=folder / "servers", out=folder / "out",
        channel=folder / "rust.json"))
    return sorted((folder / "out").iterdir())


class Files(unittest.TestCase):
    def test_the_archives_hold_what_a_player_needs(self):
        with tempfile.TemporaryDirectory() as folder:
            folder = Path(folder)
            files = {path.name: path for path in make(folder)}
            self.assertEqual(len(files), 10)
            for end, program in {"x86_64": release.OLD_PROGRAM, "update": release.PROGRAM}.items():
                with zipfile.ZipFile(files[f"mur-glitch-v0.94.3-windows-{end}.zip"]) as archive:
                    self.assertEqual(sorted(archive.namelist()), ["THIRD_PARTY.txt", program])
                    self.assertEqual(archive.read(program), b"mur-episode.exe")
            with zipfile.ZipFile(files["mur-glitch-v0.94.3-linux.zip"]) as archive:
                rights = {entry.filename: entry.external_attr >> 16 & 0o777 for entry in archive.infolist()}
                self.assertEqual(rights, {release.LINUX_PROGRAM: 0o755, "THIRD_PARTY.txt": 0o644})
                self.assertEqual(archive.read(release.LINUX_PROGRAM), b"linux")
            guide = "Прочти меня.txt"
            for machine in "x86_64", "aarch64":
                with tarfile.open(files[f"mur-glitch-v0.94.3-server-linux-{machine}.tar.gz"]) as archive:
                    self.assertEqual([(entry.name, entry.mode) for entry in archive],
                                     [("mur-server", 0o755), (guide, 0o644), ("THIRD_PARTY.txt", 0o644)])
                    self.assertEqual(archive.extractfile("mur-server").read(), f"linux-{machine}".encode())
            with zipfile.ZipFile(files["mur-glitch-v0.94.3-server-windows.zip"]) as archive:
                self.assertEqual(archive.namelist(), ["mur-server.exe", guide, "THIRD_PARTY.txt"])
                self.assertIn("«Мур-Глитч» 0.94.3", archive.read(guide).decode("utf-8"))
            sums = files["SHA256SUMS.txt"].read_text("utf-8").splitlines()
            self.assertEqual(len(sums), 9)
            for line in sums:
                digest, name = line.split("  ")
                self.assertEqual(digest, hashlib.sha256(files[name].read_bytes()).hexdigest())

            news = json.loads((folder / "rust.json").read_text("utf-8"))
            self.assertEqual((news["format"], news["channel"], news["build"]), (release.FORMAT, "rust", "v0.94.3"))
            self.assertTrue(news["page"].endswith("/releases/tag/v0.94.3"))
            ends = {"windows": "windows-update.zip", "linux": "linux.zip", "android": "android-beside.apk",
                    "android-game": "android.apk", "server-windows": "server-windows.zip",
                    "server-linux-x86_64": "server-linux-x86_64.tar.gz",
                    "server-linux-aarch64": "server-linux-aarch64.tar.gz"}
            self.assertEqual(set(news["files"]), set(ends))
            for build, end in ends.items():
                file = news["files"][build]
                page, name = file["url"].rsplit("/", 1)
                self.assertTrue(page.endswith("/releases/download/v0.94.3"))
                self.assertEqual(name, f"mur-glitch-v0.94.3-{end}")
                self.assertEqual(file["sha256"], hashlib.sha256(files[name].read_bytes()).hexdigest())
                self.assertEqual(file["size"], files[name].stat().st_size)

    def test_the_same_builds_make_the_same_files(self):
        """Упавший выпуск запускают ещё раз, а половина игроков уже скачала файлы первого."""
        with tempfile.TemporaryDirectory() as one, tempfile.TemporaryDirectory() as two:
            first = [path.read_bytes() for path in make(Path(one))]
            with unittest.mock.patch("time.time", return_value=2e9):
                second = [path.read_bytes() for path in make(Path(two))]
            self.assertEqual(first, second)

    def test_the_old_game_finds_the_new_one(self):
        """Кнопка «Обновить» в игре на Godot: тег, файл своей системы по концу имени и программа, которую она зовёт
        запустить. На Android файл встаёт поверх неё, и пакет обязан быть тот же."""
        scripts = ENGINE.parent / "scripts"
        check = (scripts / "core" / "update_check.gd").read_text("utf-8")
        ends = dict(re.findall(r'\t"(\w+)": "(-[\w.-]+)",', check))
        self.assertEqual(set(ends), {"Android", "Windows", "Linux"})
        with tempfile.TemporaryDirectory() as folder:
            folder = Path(folder)
            files = make(folder)
            found = {system: [path for path in files if path.name.endswith(end)] for system, end in ends.items()}
            self.assertEqual({system: len(paths) for system, paths in found.items()},
                             {"Android": 1, "Windows": 1, "Linux": 0})
            self.assertEqual(found["Android"][0].read_text("utf-8"), "на место старой")
            with zipfile.ZipFile(found["Windows"][0]) as archive:
                programs = [name for name in archive.namelist() if name.endswith(".exe")]
        menu = (scripts / "ui" / "main_menu.gd").read_text("utf-8")
        self.assertIn(f"запусти {programs[0]}.", menu)
        # Тег без «rust-»: другой она не поймёт (UpdateCheck._version_of).
        self.assertIn('"tag": "v" + version', Path(release.__file__).read_text("utf-8"))
        workflow = (ENGINE.parent / ".github" / "workflows" / "episode.yml").read_text("utf-8")
        for job in ["look", "sign"]:
            self.assertTrue(f"{job} game com.glitchcore.game\n" in workflow, job)

    def test_our_worlds_go_into_the_channel_without_a_release(self):
        with tempfile.TemporaryDirectory() as folder:
            news = Path(folder) / "rust.json"
            make(Path(folder))
            before = json.loads(news.read_text("utf-8"))
            self.assertNotIn("worlds", before)
            worlds = [{"id": "murgrad", "addr": "a-b.tun.ply.gg:51164"}, {"id": "nova", "title": "Нова", "addr": "10.0.0.7:1"}]
            for listed in (worlds, worlds[:1], []):
                known = Path(folder) / "worlds.json"
                known.write_text(json.dumps({"format": release.WORLDS_FORMAT, "worlds": listed}), "utf-8")
                with unittest.mock.patch.object(release, "WORLDS", known):
                    release.tell_worlds(argparse.Namespace(channel=news))
                # Версия и файлы — прежние.
                self.assertEqual(json.loads(news.read_text("utf-8")), {**before, "worlds": listed})
            news.write_text(json.dumps({**before, "channel": "stable"}), "utf-8")
            with self.assertRaises(SystemExit):
                release.tell_worlds(argparse.Namespace(channel=news))

    def test_a_wrong_world_does_not_reach_the_players(self):
        good = {"id": "murgrad", "addr": "a.b:1"}
        for wrong in ([{**good, "id": "Мурград"}], [{**good, "id": ""}], [{"addr": "a.b:1"}], [good, good],
                      [{"id": "murgrad"}], [{**good, "addr": "a.b"}], [{**good, "addr": ":1"}], [{**good, "addr": "a b:1"}],
                      [{**good, "addr": "a.b:0"}], [{**good, "addr": "a.b:65536"}], [{**good, "addr": "a.b:имя"}],
                      [{"id": f"w{i}", "addr": "a.b:1"} for i in range(release.MOST_WORLDS + 1)], {"murgrad": "a.b:1"}):
            with self.assertRaises(ValueError, msg=wrong):
                release.read_worlds(json.dumps({"format": release.WORLDS_FORMAT, "worlds": wrong}))
        with self.assertRaises(ValueError):
            release.read_worlds(json.dumps({"format": "glitch-servers/2", "worlds": []}))

    def test_our_worlds_are_the_ones_the_game_and_the_server_know(self):
        """Адрес берут из панели туннелей, и опечатку в нём заметят только игроки. Тот же адрес записан в настройках
        наших серверов."""
        listing = ENGINE / "client" / "src" / "title" / "lobby" / "worlds_list.rs"
        code = listing.read_text("utf-8")
        self.assertIn(f'const FORMAT: &str = "{release.WORLDS_FORMAT}";', code)
        self.assertIn(f"const LIMIT: usize = {release.MOST_WORLDS};", code)
        cards = (listing.with_suffix("") / "postcards.rs").read_text("utf-8")
        known = set(re.findall(r'\bid: "(\w+)"', cards))
        self.assertIn("murgrad", known)
        servers = tomllib.loads((ENGINE.parent / "tools" / "server" / "constellation.toml").read_text("utf-8"))
        public = {world["id"]: world["public"] for world in servers["worlds"]}
        for world in release.read_worlds(release.WORLDS.read_text("utf-8")):
            self.assertTrue(world["id"] in known or world.get("title"), f"{world['id']}: игра его не знает, нужен title")
            self.assertEqual(world["addr"], public.get(world["id"], world["addr"]), world["id"])

    def test_the_game_and_the_release_speak_about_the_same_things(self):
        """Адрес и вид файла канала, имя программы: их знают и игра, и выпуск."""
        channel = (ENGINE / "renew" / "src" / "channel.rs").read_text("utf-8")
        self.assertIn(f'const FORMAT: &str = "{release.FORMAT}";', channel)
        address = re.search(r'const CHANNEL: &str =\s*"([^"]+)"', channel)[1]
        tag, name = address.rsplit("/", 2)[1:]
        for workflow in ["episode.yml", "our-worlds.yml"]:
            steps = (ENGINE.parent / ".github" / "workflows" / workflow).read_text("utf-8")
            for line in [f"CHANNEL_TAG: {tag}\n", f"release.py worlds --channel {name}", "concurrency: rust-channel\n"]:
                self.assertIn(line, steps, workflow)
        self.assertIn(f"--out out --channel {name}", (ENGINE.parent / ".github/workflows/episode.yml").read_text("utf-8"))
        update = (ENGINE / "client" / "src" / "update.rs").read_text("utf-8")
        self.assertIn(f'"linux" => "{release.LINUX_PROGRAM}"', update)
        self.assertIn(f'_ => "{release.PROGRAM}"', update)
        self.assertIn('const INSTEAD_OF_GODOT: &str = "android-game";', update)
        scout = (ENGINE / "server" / "src" / "renew" / "scout.rs").read_text("utf-8")
        code = (ENGINE / "release" / "release.py").read_text("utf-8")
        # Сервер внутри игры берёт из выпуска файлы игры.
        for build in "server-windows", "server-linux-x86_64", "server-linux-aarch64", "windows", "linux":
            self.assertIn(f'=> "{build}",', scout)
            self.assertIn(f'"{build}": place(', code)


if __name__ == "__main__":
    unittest.main()
