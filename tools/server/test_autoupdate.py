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


class ChannelTests(unittest.TestCase):
    """Канал версий (ADR-015): «stable» — версия из файла канала, а не последний релиз."""

    def release(self, tag):
        return {"tag_name": tag, "draft": False, "prerelease": False,
                "assets": [{"name": f"glitch-core-{tag}-linux-x86_64.zip", "digest": "sha256:" + "b" * 64}]}

    def channel_file(self, build="v0.70.0", **changes):
        data = {"format": "glitch-channel/1", "channel": "stable", "build": build}
        data.update(changes)
        return data

    def answers(self, *payloads):
        """Сеть по сценарию: ответы по очереди; заодно помнит, что спросили."""
        asked = []

        def urlopen(request, timeout=0):
            asked.append(request.full_url)
            return io.BytesIO(json.dumps(payloads[len(asked) - 1]).encode())

        return asked, patch.object(updater.urllib.request, "urlopen", side_effect=urlopen)

    def test_repository_channel_file_is_valid(self):
        path = Path(updater.__file__).resolve().parents[2] / "channels" / "stable.json"
        tag = updater.channel_build(json.loads(path.read_text(encoding="utf-8")), "stable")
        self.assertGreaterEqual(updater.version(tag), (0, 65, 1))

    def test_stable_takes_the_build_of_the_channel_not_the_latest_release(self):
        asked, network = self.answers(self.channel_file("v0.70.0"), self.release("v0.70.0"))
        with network:
            release = updater.channel_release("stable")
        self.assertEqual(release, updater.Release("v0.70.0", "b" * 64))
        self.assertEqual(asked, [
            "https://raw.githubusercontent.com/grikirster-stack/glitch-core/main/channels/stable.json",
            "https://api.github.com/repos/grikirster-stack/glitch-core/releases/tags/v0.70.0"])

    def test_latest_is_as_before(self):
        asked, network = self.answers(self.release("v0.70.5"))
        with network:
            self.assertEqual(updater.channel_release("latest").tag, "v0.70.5")
        self.assertEqual(asked, ["https://api.github.com/repos/grikirster-stack/glitch-core/releases/latest"])

    def test_a_rust_release_is_not_for_godot_worlds(self):
        """После перехода последним на GitHub стоит выпуск Rust. Для миров на Godot это не сбой."""
        release = {"tag_name": "v0.94.3", "draft": False, "prerelease": False,
                   "assets": [{"name": "mur-glitch-v0.94.3-server-linux-x86_64.tar.gz", "digest": "sha256:" + "b" * 64}]}
        _, network = self.answers(release)
        with network:
            self.assertIsNone(updater.channel_release("latest"))
        said, went_on = self.update("v0.93.23", "latest", None)
        self.assertIn("игра на Rust", said)
        self.assertFalse(went_on)

    def test_broken_channel_file_updates_nothing(self):
        for broken in ("не словарь", self.channel_file(format="чужой/1"), self.channel_file(channel="latest"),
                       self.channel_file(build=70), self.channel_file(build="0.70"), self.channel_file(build="v0.70.0-rc1")):
            _, network = self.answers(broken, self.release("v0.70.0"))
            with network, self.assertRaises((RuntimeError, ValueError), msg=str(broken)):
                updater.channel_release("stable")

    def test_release_must_be_the_one_the_channel_names(self):
        _, network = self.answers(self.channel_file("v0.70.0"), self.release("v0.70.5"))
        with network, self.assertRaisesRegex(RuntimeError, "v0.70.0"):
            updater.channel_release("stable")

    def test_channel_comes_from_the_settings(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "autoupdate.toml"
            path.write_text('root = "/srv"\n', encoding="utf-8")
            self.assertEqual(updater.channel_of(path), "latest")
            path.write_text('root = "/srv"\nchannel = "stable"\n', encoding="utf-8")
            self.assertEqual(updater.channel_of(path), "stable")
            path.write_text('root = "/srv"\nchannel = "beta"\n', encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "beta"):
                updater.channel_of(path)

    def update(self, installed, channel, release_tag):
        """Одна проверка обновления: что напечатано и дошло ли дело до установки."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            build = root / "releases" / installed
            build.mkdir(parents=True)
            (build / updater.BINARY).write_text("")
            (root / "current").mkdir()
            release = release_tag and updater.Release(release_tag, "b" * 64)
            with patch.object(updater, "recover"), \
                 patch.object(updater, "channel_release", return_value=release) as asked, \
                 patch.object(updater.Path, "resolve", lambda self, strict=False: build if self.name == "current" else self), \
                 patch.object(updater, "running_world", return_value=None) as went_on, patch("builtins.print") as said:
                updater.update(root, [updater.World("world.service", Path("data"), "slot")], channel)
            asked.assert_called_once_with(channel)
            return (said.call_args[0][0] if said.call_args else ""), went_on.called

    def test_stable_world_ignores_newer_releases_until_the_channel_moves(self):
        said, went_on = self.update("v0.70.0", "stable", "v0.70.0")
        self.assertIn("версия канала «stable»", said)
        self.assertFalse(went_on)
        said, went_on = self.update("v0.70.0", "stable", "v0.71.0")
        self.assertTrue(went_on)

    def test_never_goes_back(self):
        said, went_on = self.update("v0.71.0", "stable", "v0.70.0")
        self.assertIn("ждём, пока канал догонит", said)
        self.assertFalse(went_on)


class OfflineTests(unittest.TestCase):
    """Нет связи с GitHub при проверке релиза (#960): одна строка в журнал, миры не тронуты."""

    def check(self, error):
        """Одна проверка, где вопрос о релизе кончился ошибкой error: что напечатано и тронуты ли миры."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            build = root / "releases" / "v0.70.0"
            build.mkdir(parents=True)
            (build / updater.BINARY).write_text("")
            (root / "current").mkdir()
            with patch.object(updater, "recover"), patch.object(updater, "channel_release", side_effect=error), \
                 patch.object(updater.Path, "resolve", lambda self, strict=False: build if self.name == "current" else self), \
                 patch.object(updater, "running_world", return_value=None) as went_on, patch("builtins.print") as said:
                updater.update(root, [updater.World("world.service", Path("data"), "slot")], "latest")
            return [call[0][0] for call in said.call_args_list], went_on.called

    def test_dns_failure_is_one_line(self):
        said, went_on = self.check(updater.urllib.error.URLError(OSError(-3, "Temporary failure in name resolution")))
        self.assertEqual(len(said), 1)
        self.assertIn("Нет связи с GitHub", said[0])
        self.assertIn("Temporary failure in name resolution", said[0])
        self.assertFalse(went_on)

    def test_rate_limit_is_one_line(self):
        error = updater.urllib.error.HTTPError("https://api.github.com/", 403, "rate limit exceeded", {}, None)
        said, went_on = self.check(error)
        self.assertEqual(said, ["Нет связи с GitHub: GitHub ответил 403 (rate limit exceeded). "
                                "Миры не тронуты — проверю снова через пять минут"])
        self.assertFalse(went_on)

    def test_timeout_is_one_line(self):
        said, went_on = self.check(TimeoutError("timed out"))
        self.assertEqual(len(said), 1)
        self.assertIn("timed out", said[0])
        self.assertFalse(went_on)

    def test_missing_channel_file_still_fails_loudly(self):
        error = updater.urllib.error.HTTPError("https://raw.githubusercontent.com/", 404, "Not Found", {}, None)
        with self.assertRaises(updater.urllib.error.HTTPError):
            self.check(error)

    def test_broken_release_still_fails_loudly(self):
        with self.assertRaises(RuntimeError):
            self.check(RuntimeError("У v0.70.1 нет Linux-сборки с опубликованным SHA-256"))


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


class WaitTests(unittest.TestCase):
    """Ожидание новой сборки (#960): четыре мира на двух ядрах поднимаются разом за 18–20 с."""

    def waited(self, ready_at, seconds):
        """Сколько «секунд» ждал wait_for, если мир готов на ready_at-й секунде."""
        clock = [0.0]

        def sleep(pause):
            clock[0] += pause

        with patch.object(updater.time, "monotonic", lambda: clock[0]), patch.object(updater.time, "sleep", sleep):
            updater.wait_for(lambda: clock[0] >= ready_at, seconds, "не готов")
        return clock[0]

    def test_slow_start_fits_with_room_to_spare(self):
        slowest_seen = 20
        for seconds in (updater.PREVIEW_WAIT, updater.READY_WAIT, updater.PROBE_WAIT):
            self.assertGreaterEqual(seconds, 3 * slowest_seen)
        # Служба, которая поднялась за двадцать секунд, — не повод для отката.
        self.assertLess(self.waited(20.0, updater.READY_WAIT), 21.0)

    def test_wait_ends_as_soon_as_the_world_is_ready(self):
        self.assertLess(self.waited(3.0, updater.READY_WAIT), 4.0)

    def test_wait_gives_up_with_the_reason(self):
        with self.assertRaisesRegex(RuntimeError, "не готов"):
            self.waited(updater.READY_WAIT + 30.0, updater.READY_WAIT)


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
