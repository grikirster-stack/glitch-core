import hashlib
import io
import json
import os
import socket
import tarfile
import tempfile
import threading
import unittest
import urllib.error
from pathlib import Path
from unittest.mock import patch

import rust_worlds

REPO = Path(__file__).resolve().parents[2]
API = "https://api.github.com/repos/grikirster-stack/glitch-core/releases/tags/"


def world(data=Path("data")):
    return rust_worlds.RustWorld("mur.service", data, "Мурград", 24642, 40, "127.0.0.1")


def channel(build="v0.94.3", tag=None):
    page = f"https://github.com/grikirster-stack/glitch-core/releases/tag/{tag or build}"
    return {"format": "glitch-channel/1", "channel": "rust", "build": build, "page": page, "files": {}}


def archive(program=b"server", name=rust_worlds.BINARY):
    packed = io.BytesIO()
    with tarfile.open(fileobj=packed, mode="w:gz") as package:
        entry = tarfile.TarInfo(name)
        entry.size = len(program)
        package.addfile(entry, io.BytesIO(program))
    return packed.getvalue()


class WorldTests(unittest.TestCase):
    def test_the_server_really_says_these_words(self):
        """По этим строкам журнала набор судит о мире: переписали их в сервере — перепишите и здесь."""
        said = (REPO / "engine/server/src/serve.rs").read_text(encoding="utf-8")
        self.assertIn(rust_worlds.OPENED, said)
        self.assertIn(rust_worlds.WRITTEN, said)

    def test_a_world_is_loaded_when_it_continued_on_its_own_port(self):
        opened = "СЕРВЕР: продолжаю мир из /srv/Мурград.mgw\n"
        waits = "СЕРВЕР: «Мурград» ждёт игроков на порту 24642 (мест 40)\n"
        self.assertTrue(world().loaded(opened + waits, 24642, 40))
        self.assertFalse(world().loaded("СЕРВЕР: новый мир, сид 7\n" + waits, 24642, 40))
        self.assertFalse(world().loaded(opened + waits, 24652, 40))
        self.assertTrue(world().saved("СЕРВЕР: мир записан, выхожу"))

    def test_the_file_is_named_as_the_server_names_it(self):
        self.assertEqual(rust_worlds.file_name("Мур-Глитч у моря"), "Мур_Глитч_у_моря.mgw")
        self.assertEqual(world().save, Path("data/Мурград.mgw"))

    def test_a_living_world_is_only_hailed(self):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as server:
            server.bind(("127.0.0.1", 0))
            server.settimeout(5)

            def answer():
                asked, guest = server.recvfrom(64)
                server.sendto(b"MG\1" + asked, guest)

            thread = threading.Thread(target=answer)
            thread.start()
            world().probe(Path("build"), *server.getsockname())
            thread.join()
            with patch.object(rust_worlds.socket.socket, "recv", side_effect=TimeoutError), \
                 self.assertRaisesRegex(RuntimeError, "не отвечает"):
                rust_worlds.hail(*server.getsockname())


class ReleaseTests(unittest.TestCase):
    def release(self, name, digest="sha256:" + "a" * 64):
        return {"assets": [{"name": "mur-glitch-v0.94.3-android.apk", "digest": "sha256:" + "b" * 64},
                           {"name": name, "digest": digest, "browser_download_url": "https://example.org/server"}]}

    def test_the_server_comes_from_the_release_the_games_take(self):
        for build, tag, name in (("v0.94.3", "v0.94.3", "mur-glitch-v0.94.3"),
                                 ("v0.94.2", "rust-v0.94.2", "mur-glitch-rust-v0.94.2")):
            found = self.release(f"{name}-server-linux-x86_64.tar.gz")
            with patch.object(rust_worlds, "fetch_json", return_value=found) as asked:
                release = rust_worlds.server_of(channel(build, tag))
            asked.assert_called_once_with(API + tag)
            self.assertEqual(release, rust_worlds.RustRelease(build, "a" * 64, "https://example.org/server"))

    def test_a_release_without_a_checked_server_is_an_error(self):
        for found in (self.release("mur-glitch-v0.94.3-windows-x86_64.zip"),
                      self.release("mur-glitch-v0.94.3-server-linux-x86_64.tar.gz", None)):
            with patch.object(rust_worlds, "fetch_json", return_value=found), \
                 self.assertRaisesRegex(RuntimeError, "нет сервера"):
                rust_worlds.server_of(channel())

    def test_only_a_checked_server_is_kept(self):
        packed = archive(b"program")
        good = rust_worlds.RustRelease("v0.94.3", hashlib.sha256(packed).hexdigest(), "https://example.org/server")
        bad = rust_worlds.RustRelease("v0.94.4", "a" * 64, "https://example.org/server")
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with patch.object(rust_worlds.urllib.request, "urlopen", side_effect=lambda *_, **__: io.BytesIO(packed)) as net:
                with self.assertRaisesRegex(RuntimeError, "SHA-256"):
                    rust_worlds.stage(root, bad)
                self.assertEqual(list((root / "releases").iterdir()), [])
                build = rust_worlds.stage(root, good)
                self.assertEqual((build / rust_worlds.BINARY).read_bytes(), b"program")
                rust_worlds.stage(root, good)
            self.assertEqual(net.call_count, 2, "готовую сборку второй раз не качают")
            self.assertEqual(list((root / "releases").iterdir()), [build])


class UpdateTests(unittest.TestCase):
    def update(self, answer, installed="v0.94.3"):
        """Один приход таймера: что напечатано и дошло ли дело до установки."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            build = root / "releases" / installed
            build.mkdir(parents=True)
            with patch.object(rust_worlds, "recover"), patch.object(rust_worlds, "roll_out") as rolled, \
                 patch.object(rust_worlds.Path, "resolve", lambda self, strict=False: build), \
                 patch.object(rust_worlds, "fetch_json", side_effect=[answer]), \
                 patch.object(rust_worlds, "server_of", return_value="сервер"), patch("builtins.print") as said:
                rust_worlds.update(root, [world()])
            return [call[0][0] for call in said.call_args_list], rolled.called

    def test_worlds_follow_the_games_and_never_go_back(self):
        self.assertEqual(self.update(channel("v0.94.4")), ([], True))
        for build in ("v0.94.3", "v0.94.2"):
            said, rolled = self.update(channel(build))
            self.assertIn("Обновление не нужно", said[0])
            self.assertFalse(rolled)

    def test_old_builds_and_copies_do_not_fill_the_disk(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            builds = [f"v0.94.{number}" for number in range(3, 14)]
            copies = [f"v0.94.{number}-20270101T{number:06}Z-abc" for number in range(3, 48)]
            # Чужое и недокачанное не трогаем.
            others = ["backups/constellation-20270101T094405Z", "releases/.download-abc", "releases/vchera"]
            for name in [f"releases/{build}" for build in builds] + [f"backups/{copy}" for copy in copies] + others:
                (root / name).mkdir(parents=True)
                (root / name / "файл").write_text("мир")
            busy = root / "releases" / "v0.94.3"
            with patch.object(rust_worlds.Path, "resolve", lambda self, strict=False: busy), patch("builtins.print"):
                rust_worlds.tidy(root)
                rust_worlds.tidy(root)
            left = {path.relative_to(root).as_posix() for path in [*root.glob("releases/*"), *root.glob("backups/*")]}
            # Работает самая старая: её вернули, и она остаётся.
            kept = ["v0.94.3", "v0.94.10", "v0.94.11", "v0.94.12", "v0.94.13"]
            expected = {f"releases/{build}" for build in kept} | {f"backups/{copy}" for copy in copies[-40:]}
            self.assertEqual(left, expected | set(others))

    def test_no_network_is_one_line_and_a_wrong_channel_is_an_error(self):
        said, rolled = self.update(urllib.error.URLError(OSError("нет сети")))
        self.assertEqual((len(said), rolled), (1, False))
        self.assertIn("Нет связи с GitHub", said[0])
        with self.assertRaises(RuntimeError):
            self.update(dict(channel(), channel="stable"))


SERVER = """#!/usr/bin/env python3
import signal, sys
flags = dict(arg.split("=", 1) for arg in sys.argv[1:] if "=" in arg)
if "--visit" in flags:
    sys.exit(MODE == "глухой")
if MODE == "сломанный":
    sys.exit("СЕРВЕР: не поднялся. Файл повреждён")
print("СЕРВЕР: новый мир, сид 7" if MODE == "чужой" else "СЕРВЕР: продолжаю мир из файла")
print(f"СЕРВЕР: «{flags['--name']}» ждёт игроков на порту {flags['--server']} (мест 2)", flush=True)
signal.signal(signal.SIGTERM, lambda *_: sys.exit(None if MODE == "забывчивый" else print("СЕРВЕР: мир записан, выхожу")))
signal.pause()
"""


@unittest.skipUnless(os.name == "posix", "сервер здесь — сценарий с сигналами")
class RehearsalTests(unittest.TestCase):
    def rehearse(self, mode):
        with tempfile.TemporaryDirectory() as directory:
            build = Path(directory) / "v0.94.3"
            build.mkdir()
            (build / rust_worlds.BINARY).write_text(SERVER.replace("import signal, sys", f"import signal, sys\nMODE = {mode!r}"))
            (build / rust_worlds.BINARY).chmod(0o755)
            with patch("builtins.print"):
                rust_worlds.rehearse(build, Path(directory) / "world", "Мурград")

    def test_a_build_must_open_the_world_let_a_guest_in_and_save(self):
        self.rehearse("исправный")
        for mode, why in (("сломанный", "Файл повреждён"), ("чужой", "не открылся"), ("глухой", "не войти"),
                          ("забывчивый", "не записался")):
            with self.assertRaisesRegex(RuntimeError, why):
                self.rehearse(mode)


if __name__ == "__main__":
    unittest.main()
