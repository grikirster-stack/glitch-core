import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import autoupdate as updater


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.payload = {
            "tag_name": "v0.16.10",
            "draft": False,
            "prerelease": False,
            "assets": [{
                "name": "glitch-core-v0.16.10-linux-x86_64.zip",
                "digest": "sha256:" + "a" * 64,
            }],
        }

    def latest(self):
        with patch.object(updater.urllib.request, "urlopen", return_value=io.BytesIO(json.dumps(self.payload).encode())):
            return updater.latest_release()

    def test_selects_stable_linux_asset_and_compares_numbers(self):
        release = self.latest()
        self.assertEqual(release, updater.Release("v0.16.10", "a" * 64))
        self.assertGreater(updater.version(release.tag), updater.version("v0.16.9"))

    def test_rejects_prerelease(self):
        self.payload["prerelease"] = True
        with self.assertRaises(RuntimeError):
            self.latest()

    def test_requires_published_sha256(self):
        self.payload["assets"][0]["digest"] = None
        with self.assertRaises(RuntimeError):
            self.latest()

    def test_does_not_stage_mismatched_download(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "releases").mkdir()
            with patch.object(updater.urllib.request, "urlopen", return_value=io.BytesIO(b"wrong file")):
                with self.assertRaisesRegex(RuntimeError, "SHA-256"):
                    updater.stage(root, updater.Release("v0.16.10", "a" * 64))
            self.assertEqual(list((root / "releases").iterdir()), [])


class WorldTests(unittest.TestCase):
    def test_only_server_events_establish_occupancy(self):
        self.assertEqual(updater.player_count("СЕРВЕР: «Мир» ждёт игроков на порту 24642 (мест 8)"), 0)
        self.assertEqual(updater.player_count("СЕРВЕР: вошёл Игрок (пир 123), игроков 1"), 1)
        self.assertEqual(updater.player_count("СЕРВЕР: вышел Игрок (пир 123), игроков 0"), 0)
        self.assertIsNone(updater.player_count("СЕТЬ: загружено сохранение «мир», игроков ждёт 0"))
        self.assertIsNone(updater.player_count(""))

    def test_player_joining_during_preview_prevents_switch(self):
        world = updater.World("world.service", Path("data"), "slot")
        running = updater.RunningWorld(world, "old-invocation", 24642, 8, "*", ())
        with patch.object(updater, "service_status", return_value={"InvocationID": "old-invocation"}), \
             patch.object(updater, "empty", return_value=False), \
             patch.object(updater, "systemctl") as ctl, patch("builtins.print"):
            updater.deploy(Path("install"), [running], Path("releases/v1.0.0"), Path("transaction"))
            ctl.assert_not_called()

    def test_data_home_follows_the_server_rule(self):
        with tempfile.TemporaryDirectory() as directory:
            data = Path(directory)
            world = updater.World("world.service", data, "slot")
            new, old = (data / "godot/app_userdata" / name for name in updater.DATA_DIRS)
            # Новая установка: прежней папки нет.
            self.assertEqual(world.save, new / "save_slot.sav")
            # Сервер, поставленный до переименования, остаётся в прежней папке —
            # даже когда движок уже завёл рядом новую (в ней только журналы).
            old.mkdir(parents=True)
            (new / "logs").mkdir(parents=True)
            self.assertEqual(world.save, old / "save_slot.sav")
            # Отметка переезда в новой папке: в прежнюю больше не смотрим.
            (new / updater.MOVED_MARK).write_text("[moved]\n")
            self.assertEqual(world.save, new / "save_slot.sav")

    def test_worlds_cannot_share_data(self):
        with tempfile.TemporaryDirectory() as directory:
            parent = Path(directory)
            (parent / "install").mkdir()
            config = parent / "autoupdate.toml"
            config.write_text(
                f"root = {json.dumps(str(parent / 'install'))}\n"
                f"[[worlds]]\nunit = 'a.service'\ndata = {json.dumps(str(parent / 'data'))}\nslot = 'a'\n"
                f"[[worlds]]\nunit = 'b.service'\ndata = {json.dumps(str(parent / 'data/nested'))}\nslot = 'b'\n"
            )
            with self.assertRaisesRegex(ValueError, "отдельная служба и каталог"):
                updater.settings(config)


@unittest.skipUnless(os.name == "posix", "Восстановление симлинка проверяется на Linux")
class RecoveryTests(unittest.TestCase):
    def test_restores_two_worlds_even_if_one_directory_is_missing(self):
        with tempfile.TemporaryDirectory() as directory:
            parent = Path(directory)
            root = parent / "install"
            for tag in ("v1.0.0", "v1.1.0"):
                (root / "releases" / tag).mkdir(parents=True)
            updater.point_current(root, "v1.1.0")
            worlds = [updater.World(f"{name}.service", parent / name, name) for name in ("first", "second")]
            backup = root / "backups" / "before-update"
            for world in worlds:
                saved = backup / world.unit
                saved.mkdir(parents=True)
                (saved / "world.sav").write_text(world.slot)
            worlds[0].data.mkdir()
            (worlds[0].data / "world.sav").write_text("новые данные")
            transaction = root / ".update-transaction.json"
            updater.write_json(transaction, {"previous": "v1.0.0", "backup": backup.name, "restore": True})
            with patch.object(updater, "systemctl") as ctl:
                updater.recover(root, worlds, transaction)
                self.assertEqual([call.args for call in ctl.call_args_list], [
                    ("stop", "first.service", "second.service"),
                    ("start", "first.service", "second.service"),
                ])
            self.assertEqual((root / "current").resolve(), root / "releases/v1.0.0")
            self.assertFalse(transaction.exists())
            self.assertEqual([(world.data / "world.sav").read_text() for world in worlds], ["first", "second"])
            displaced = list(parent.glob(".first-failed-*/data/world.sav"))
            self.assertEqual([path.read_text() for path in displaced], ["новые данные"])


if __name__ == "__main__":
    unittest.main()
