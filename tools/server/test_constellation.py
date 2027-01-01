import contextlib
import io
import json
import os
import re
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import autoupdate
import constellation
import rust_worlds

KIT = Path(__file__).resolve().parent
OURS = KIT / "constellation.toml"


def write_config(folder, worlds, extra=""):
    """Файл настроек во временной папке: всё лежит внутри неё."""
    lines = [f'root = "{(folder / "opt").as_posix()}"', f'links = "{(folder / "links").as_posix()}"',
             f'units = "{(folder / "units").as_posix()}"', f'rust_root = "{(folder / "rust").as_posix()}"',
             "max = 40", 'bind = "127.0.0.1"', extra, ""]
    for world in worlds:
        lines.append("[[worlds]]")
        for key, value in world.items():
            lines.append(f"{key} = {value}" if isinstance(value, int) else f'{key} = "{value}"')
        lines.append("")
    path = folder / "config" / "constellation.toml"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines), encoding="utf-8")
    return path


def two_worlds(folder):
    return [
        {"id": "home", "unit": "glitch-core.service", "name": "Мур-Глитч", "port": 24642,
         "data": (folder / "data/home").as_posix(), "world": "res://worlds/murgrad.json", "public": "a.example.org:51164"},
        {"id": "yard", "unit": "glitch-yard.service", "name": "Заводной двор", "port": 24672,
         "data": (folder / "data/yard").as_posix(), "world": "res://worlds/clockwork_yard.json", "public": ""},
    ]


class ConfigTests(unittest.TestCase):
    def test_our_constellation_is_valid(self):
        config = constellation.load(OURS)
        self.assertEqual([world.id for world in config.worlds], ["murgrad", "kosmosklon", "rubber_forest", "clockwork_yard"])
        self.assertEqual([world.port for world in config.worlds], [24642, 24652, 24662, 24672])
        # У всех четырёх миров есть туннель: созвездие развёрнуто целиком.
        self.assertEqual([world.enabled for world in config.worlds], [True, True, True, True])
        self.assertEqual(config.worlds[0].slot, "mp_Мур_Глитч_auto")
        self.assertEqual(config.worlds[1].slot, "mp_Космосклон_auto")
        self.assertEqual(config.worlds[3].slot, "mp_Заводной_двор_auto")
        for world in config.worlds:
            self.assertTrue((KIT.parent.parent / "worlds" / world.world.removeprefix("res://worlds/")).is_file(), world.world)

    def test_channel_goes_to_the_updater(self):
        """Канал версий (ADR-015): из настроек созвездия — в настройки автообновления."""
        self.assertEqual(constellation.CHANNELS, autoupdate.CHANNELS)
        # Последний релиз — уже игра на Rust: вернись наш мир на Godot, ставить её ему нельзя.
        self.assertEqual(constellation.load(OURS).channel, "stable")
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            (folder / "opt").mkdir()
            worlds = two_worlds(folder)
            config = constellation.load(write_config(folder, worlds))
            self.assertEqual(config.channel, "latest")
            # Без строки автообновление ставит последний релиз: файл настроек — как до каналов.
            self.assertNotIn("channel", constellation.autoupdate_toml(config))
            config = constellation.load(write_config(folder, worlds, 'channel = "stable"'))
            toml_path = folder / "autoupdate.toml"
            toml_path.write_text(constellation.autoupdate_toml(config), encoding="utf-8")
            self.assertEqual((config.channel, autoupdate.channel_of(toml_path)), ("stable", "stable"))
            self.assertEqual(len(autoupdate.settings(toml_path)[1]), 1)
            with self.assertRaisesRegex(ValueError, "beta"):
                constellation.load(write_config(folder, worlds, 'channel = "beta"'))

    def test_game_list_has_the_same_addresses(self):
        """Игра и сервер называют один адрес мира: список «Наши миры» и настройки набора."""
        game_list = (KIT.parent.parent / "scripts" / "net" / "world_list.gd").read_text(encoding="utf-8")
        builtin = game_list[game_list.index("const WORLDS: Array = ["):game_list.index("const ART_SPARE")]
        in_game = dict(re.findall(r'\{"id": "([a-z_0-9]+)".*?\n\s*"addr": "([^"]+)"', builtin))
        config = constellation.load(OURS)
        self.assertEqual(in_game, {world.id: world.public for world in config.worlds})
        self.assertEqual(list(in_game), [world.id for world in config.worlds])

    def test_channel_file_has_the_same_addresses(self):
        """Файл канала называет сборке из магазина те же адреса, что стоят в настройках набора."""
        channel_file = KIT.parent.parent / "channels" / "stable.json"
        in_channel = json.loads(channel_file.read_text(encoding="utf-8"))["worlds"]
        # Та сборка — на Godot, а наши миры уже на Rust. Адреса у них прежние: вернётся мир — она его и найдёт.
        self.assertEqual(constellation.channel_worlds(constellation.load(OURS)), [])
        with tempfile.TemporaryDirectory() as directory:
            back = Path(directory) / "constellation.toml"
            back.write_text(OURS.read_text(encoding="utf-8").replace('engine = "rust"\n', ""), encoding="utf-8")
            config = constellation.load(back)
        self.assertEqual(in_channel, constellation.channel_worlds(config))
        # Блок, который печатает «constellation.py worlds», — тот самый, что стоит в файле.
        self.assertIn(constellation.channel_block(config), channel_file.read_text(encoding="utf-8").replace("\r\n", "\n"))

    def test_channel_worlds_skip_a_world_without_address(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            worlds = two_worlds(folder)
            config = constellation.load(write_config(folder, worlds))
            self.assertEqual(constellation.channel_worlds(config), [{"id": "home", "addr": "a.example.org:51164"}])
            worlds[1]["public"] = "b.example.org:40001|c.example.org:40002"
            config = constellation.load(write_config(folder, worlds))
            self.assertEqual(constellation.channel_worlds(config), [
                {"id": "home", "addr": "a.example.org:51164"}, {"id": "yard", "addr": "b.example.org:40001"}])

    def test_rejects_clashing_and_malformed_worlds(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            worlds = two_worlds(folder)
            cases = {
                "уже занят": dict(worlds[1], port=24642),
                "id мира": dict(worlds[1], id="Заводной двор"),
                "public": dict(worlds[1], public="http://a.example.org"),
                "имя службы": dict(worlds[1], unit="yard"),
                "имя игры": dict(worlds[1], name="Двор на 100%"),
            }
            for message, broken in cases.items():
                with self.assertRaisesRegex(ValueError, message):
                    constellation.load(write_config(folder, [worlds[0], broken]))

    def test_public_address_is_written_into_the_right_world(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            path = write_config(folder, two_worlds(folder))
            path.write_text("# наш сервер\n" + path.read_text(encoding="utf-8"), encoding="utf-8")
            with patch("builtins.print"):
                constellation.set_public(constellation.load(path), "yard", "b.example.org:40001")
            config = constellation.load(path)
            self.assertEqual([world.public for world in config.worlds], ["a.example.org:51164", "b.example.org:40001"])
            self.assertTrue(path.read_text(encoding="utf-8").startswith("# наш сервер\n"))
            with self.assertRaisesRegex(ValueError, "нет мира"):
                constellation.set_public(config, "нет", "b.example.org:1")
            with self.assertRaisesRegex(ValueError, "узел:порт"):
                constellation.set_public(config, "yard", "не адрес")


def write_rows(path, rows):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows), encoding="utf-8")


class OwnerModerationTests(unittest.TestCase):
    """Обращения игроков (ADR-014, § 3.9): сводка, запрет входа, снятие срока."""

    NOW = 1_800_000_000.0
    BULLY = ("19b281985adc", "6b013fa9795a")        # метка в мире и метка для запрета
    QUIET = ("43e40c32e081", "f65e9e2427d8")

    def world_files(self, folder):
        """Мир «home»: на одного игрока жалуются трое, другого модератор отметил для взрослого."""
        config = constellation.load(write_config(folder, two_worlds(folder)))
        home = config.links / "moderation" / "home"
        day = 86400
        write_rows(home / "reports.jsonl", [
            {"t": self.NOW - 3 * day, "from": "aaaaaaaaaaaa", "on": self.BULLY[0], "reason": "rude", "n": 5,
             "text": "ты ничего не умеешь, отойди", "tag": self.BULLY[1]},
            {"t": self.NOW - 2 * day, "from": "bbbbbbbbbbbb", "on": self.BULLY[0], "reason": "scare", "n": 9,
             "text": "я тебя найду", "tag": self.BULLY[1]},
            {"t": self.NOW - 2 * day + 60, "from": "bbbbbbbbbbbb", "on": self.BULLY[0], "reason": "rude", "n": 0, "text": "",
             "tag": self.BULLY[1]},
            {"t": self.NOW - day, "from": "cccccccccccc", "on": self.BULLY[0], "reason": "rude", "n": 12,
             "text": "уходи отсюда", "tag": self.BULLY[1]},
            {"t": self.NOW - day, "from": self.BULLY[0], "on": "p7", "reason": "other", "n": 0, "text": ""},
            {"t": self.NOW - 45 * day, "from": "aaaaaaaaaaaa", "on": "dddddddddddd", "reason": "rude", "n": 1,
             "text": "давняя жалоба", "tag": "111111111111"},
            {"нет": "времени"},
        ])
        (home / "reports.jsonl").write_text((home / "reports.jsonl").read_text(encoding="utf-8") + "не json\n", encoding="utf-8")
        write_rows(home / "log.jsonl", [
            {"t": self.NOW - 2 * day, "event": "act", "id": 4, "who": self.BULLY[0], "step": "purr10", "told": True,
             "tag": self.BULLY[1]},
            {"t": self.NOW - day, "event": "act", "id": 6, "who": self.BULLY[0], "step": "purr_day", "told": True},
            {"t": self.NOW - day, "event": "act", "id": 6, "who": self.BULLY[0], "step": "warn", "told": True},
            {"t": self.NOW - day, "event": "line", "n": 12, "who": self.BULLY[0], "category": "bullying", "acted": True},
            {"t": self.NOW - day, "event": "line", "n": 13, "who": self.BULLY[0], "category": "bullying", "acted": False},
            {"t": self.NOW - 3600, "event": "advice", "id": 9, "who": self.QUIET[0], "category": "lure", "confidence": 0.9,
             "step": "purr_day", "online": True, "owner": True, "tag": self.QUIET[1]},
            {"t": self.NOW - 3600, "event": "advice", "id": 9, "who": "eeeeeeeeeeee", "category": "rude", "confidence": 0.7,
             "step": "warn", "online": True, "owner": False},
        ])
        constellation.write_json(home / "sanctions.json", {"version": 1, "purr": {self.BULLY[0]: self.NOW + 3600,
                                                                                "ffffffffffff": self.NOW - 5}})
        return config

    def test_summary_names_who_needs_a_look_first(self):
        with tempfile.TemporaryDirectory() as directory:
            config = self.world_files(Path(directory))
            home, yard = constellation.moderation_summary(config, self.NOW)
            self.assertEqual((home["id"], yard["id"], yard["players"]), ("home", "yard", []))
            # Первым — тот, кого модератор отметил для взрослого; потом — на кого жалуется больше игроков.
            self.assertEqual([entry["token"] for entry in home["players"]], [self.QUIET[0], self.BULLY[0], "p7"])
            quiet, bully, guest = home["players"]
            self.assertEqual((quiet["tag"], len(quiet["owner"]), quiet["owner"][0]["category"], quiet["reports"]),
                             (self.QUIET[1], 1, "lure", []))
            self.assertEqual((bully["tag"], len(bully["reports"]), bully["reporters"], bully["reasons"]),
                             (self.BULLY[1], 4, 3, {"rude": 3, "scare": 1}))
            # Замурлыкан дважды («сказать, что так не надо» — не срок); замурлыкана одна реплика.
            self.assertEqual((bully["purrs"], bully["lines"], bully["purr_until"]), (2, 1, self.NOW + 3600))
            # Игрок без номера профиля: жалоба есть, метки для запрета нет.
            self.assertEqual((guest["tag"], len(guest["reports"]), guest["ban"]), ("", 1, None))

    def test_summary_in_words_has_no_nicks_and_tells_what_to_do(self):
        with tempfile.TemporaryDirectory() as directory:
            config = self.world_files(Path(directory))
            with patch("builtins.print"):
                constellation.ban(config, self.BULLY[1], 7, "травля", now=self.NOW)
            text = "\n".join(constellation.summary_lines(config, self.NOW))
            self.assertIn(f"метка {self.BULLY[1]} (в мире {self.BULLY[0]}): 4 жалобы от 3 игроков — грубит 3, пугает 1", text)
            self.assertIn("«уходи отсюда»", text)
            self.assertIn("на игрока, без реплики", text)
            self.assertIn("… и ещё 1 раньше", text)
            self.assertNotIn("ты ничего не умеешь", text)        # показаны три последние жалобы
            self.assertIn("модератор: замурлыкан 2 раза; реплик замурлыкано 1; сейчас мурчит до", text)
            self.assertIn("нужен взгляд взрослого: уговор уйти из игры", text)
            self.assertIn("вход закрыт до", text)
            self.assertIn("«травля»", text)
            self.assertIn("метки для запрета нет", text)
            self.assertIn("yard\n  жалоб и решений нет", text)
            self.assertNotIn("давняя жалоба", text)              # старше тридцати дней
            self.assertIn("constellation.py ban <метка>", text)
            self.assertIn("constellation.py pardon <мир> <метка в мире>", text)

    def test_ban_file_is_what_the_worlds_read(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            config = constellation.load(write_config(folder, two_worlds(folder)))
            path = config.links / "moderation" / "bans.json"
            with patch("builtins.print") as said:
                self.assertEqual(constellation.ban(config, self.BULLY[1], 7, "  травля,\n два дня подряд ", now=self.NOW), 0)
            self.assertIn("вход в наши миры закрыт до", said.call_args[0][0])
            # Вид файла — тот, что читает игра (BanList): {"version": 1, "bans": {метка: {until, why, t}}}.
            saved = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(saved, {"version": 1, "bans": {self.BULLY[1]: {
                "until": int(self.NOW + 7 * 86400), "why": "травля, два дня подряд", "t": int(self.NOW)}}})
            self.assertFalse(path.with_name("bans.json.tmp").exists())
            with patch("builtins.print"):
                constellation.ban(config, self.QUIET[1], 0.5, "", now=self.NOW)
                # Через сутки короткий запрет вышел: новая запись его из файла убирает.
                constellation.ban(config, "0123456789ab", constellation.FOREVER_DAYS, "", now=self.NOW + 86400)
            saved = json.loads(path.read_text(encoding="utf-8"))["bans"]
            self.assertEqual(sorted(saved), sorted([self.BULLY[1], "0123456789ab"]))
            self.assertGreater(saved["0123456789ab"]["until"], self.NOW + 50 * 365 * 86400)
            for broken in ("Борис", "0123456789AB", "0123456789a", ""):
                with self.assertRaisesRegex(ValueError, "двенадцать знаков"):
                    constellation.ban(config, broken, 7, "", now=self.NOW)
            with self.assertRaisesRegex(ValueError, "больше нуля"):
                constellation.ban(config, self.BULLY[1], 0, "", now=self.NOW)

    def test_unban_and_list(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            config = constellation.load(write_config(folder, two_worlds(folder)))
            with patch("builtins.print") as said:
                self.assertEqual(constellation.show_bans(config, now=self.NOW), 0)
                self.assertEqual(said.call_args[0][0], "Запретов нет.")
                constellation.ban(config, self.BULLY[1], 7, "травля", now=self.NOW)
                constellation.ban(config, self.QUIET[1], 1, "", now=self.NOW)
                constellation.show_bans(config, now=self.NOW)
                listed = [call[0][0] for call in said.call_args_list[-2:]]
                self.assertTrue(listed[0].startswith(self.QUIET[1]) and listed[1].startswith(self.BULLY[1]), listed)
                self.assertIn("«травля»", listed[1])
                self.assertEqual(constellation.unban(config, self.BULLY[1], now=self.NOW), 0)
                self.assertEqual(constellation.unban(config, self.BULLY[1], now=self.NOW), 1)
            self.assertEqual(list(constellation.read_bans(config, self.NOW)), [self.QUIET[1]])
            self.assertEqual(constellation.read_bans(config, self.NOW + 2 * 86400), {})
            # Мусор вместо файла — запретов нет, команда не падает.
            (config.links / "moderation" / "bans.json").write_text("не json", encoding="utf-8")
            self.assertEqual(constellation.read_bans(config, self.NOW), {})

    def test_pardon_removes_the_term_from_the_world_file(self):
        with tempfile.TemporaryDirectory() as directory:
            config = self.world_files(Path(directory))
            path = config.links / "moderation" / "home" / "sanctions.json"
            with patch("builtins.print"):
                self.assertEqual(constellation.pardon(config, "home", self.BULLY[0]), 0)
                self.assertEqual(constellation.pardon(config, "home", self.BULLY[0]), 1)
                self.assertEqual(constellation.pardon(config, "yard", self.BULLY[0]), 1)     # у мира файла сроков нет
            self.assertEqual(json.loads(path.read_text(encoding="utf-8")), {"version": 1, "purr": {"ffffffffffff": self.NOW - 5}})
            with self.assertRaisesRegex(ValueError, "нет мира"):
                constellation.pardon(config, "нет", self.BULLY[0])
            home = constellation.moderation_summary(config, self.NOW)[0]
            self.assertEqual([entry["purr_until"] for entry in home["players"] if entry["token"] == self.BULLY[0]], [0])


class UnitTests(unittest.TestCase):
    def test_unit_runs_the_current_build_and_stops_with_a_save(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            worlds = two_worlds(folder)
            worlds[1]["public"] = "b.example.org:40001"
            config = constellation.load(write_config(folder, worlds))
            with patch.object(constellation.Path, "home", return_value=folder):
                text = constellation.unit_text(config, config.worlds[1])
            self.assertIn("ExecStart=/usr/bin/stdbuf -oL -eL %h/opt/current/glitch-core.x86_64 --headless --max-fps 60 -- "
                          '--server=24672 --mp-bind=127.0.0.1 --no-upnp "--name=Заводной двор" --max=40 '
                          "--world=res://worlds/clockwork_yard.json --links=%h/links --link-id=yard "
                          "--link-addr=b.example.org:40001\n", text)
            self.assertIn("Environment=XDG_DATA_HOME=%h/data/yard\n", text)
            self.assertIn('Environment="STOP_FILE=%h/data/yard/godot/app_userdata/Мур-Глитч/server_stop"\n', text)
            self.assertIn("ExecStop=/bin/sh -c 'touch \"$$STOP_FILE\"; while kill -0 \"$$MAINPID\"", text)
            self.assertIn("Restart=always\n", text)

    def test_old_data_folder_keeps_its_stop_file(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            config = constellation.load(write_config(folder, two_worlds(folder)))
            home = config.worlds[0]
            old = home.data / "godot/app_userdata/ГЛИТЧ-КОРЕ"
            old.mkdir(parents=True)
            (home.data / "godot/app_userdata/Мур-Глитч/logs").mkdir(parents=True)
            self.assertEqual(home.stop_file, old / "server_stop")
            self.assertEqual(home.save, old / "save_mp_Мур_Глитч_auto.sav")
            # Те же правила, что у автообновления.
            twin = autoupdate.World(home.unit, home.data, home.slot)
            self.assertEqual(twin.save, home.save)

    def test_autoupdate_gets_only_running_worlds(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            config = constellation.load(write_config(folder, two_worlds(folder)))
            (folder / "opt").mkdir()
            toml_path = folder / "autoupdate.toml"
            toml_path.write_text(constellation.autoupdate_toml(config), encoding="utf-8")
            root, worlds = autoupdate.settings(toml_path)
            self.assertEqual(root, (folder / "opt").resolve())
            self.assertEqual([(world.unit, world.slot) for world in worlds], [("glitch-core.service", "mp_Мур_Глитч_auto")])

    def test_head_unit_reads_the_key_from_the_closed_file(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            config = constellation.load(write_config(folder, two_worlds(folder)))
            with patch.object(constellation.Path, "home", return_value=folder):
                text = constellation.head_unit_text(config)
            # Минус перед путём: файла нет — служба всё равно стартует (и строит жребием).
            self.assertIn("EnvironmentFile=-%h/.config/glitch-core/keeper.env\n", text)
            self.assertIn("ExecStart=/usr/bin/python3 -B %h/.local/lib/glitch-core/keeper_head.py --links %h/links\n", text)
            self.assertIn("Restart=always\n", text)
            self.assertNotIn("MINIMAX_API_KEY=", text)

    def test_head_usage_in_status(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            config = constellation.load(write_config(folder, two_worlds(folder)))
            state = config.links / "keepers" / "home" / "head_state.json"
            state.parent.mkdir(parents=True)
            state.write_text('{"answered": 7, "day": "2026-12-10", "calls": 5, "tokens": 31000}', encoding="utf-8")
            (config.links / "keepers" / "yard").mkdir()
            (config.links / "keepers" / "yard" / "head_state.json").write_text("{не json", encoding="utf-8")
            self.assertEqual(constellation.head_usage(config),
                             ["home             ответов 7, за 2026-12-10: обращений к модели 5, токенов 31000"])

    def test_updater_list_lives_where_the_service_reads_it(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            with patch.object(constellation.Path, "home", return_value=folder):
                path = constellation.updater_toml_path()
            # Служба читает список по этому пути: файл настроек созвездия может лежать где угодно.
            self.assertEqual(path, folder / ".config/glitch-core/autoupdate.toml")
            self.assertIn("%h/.config/glitch-core/autoupdate.toml", constellation.updater_unit_text(KIT))


class RustWorldTests(unittest.TestCase):
    """Мир на сервере Rust рядом с мирами на Godot."""

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.folder = Path(self.directory.name)

    def config(self, **changes):
        home, yard = two_worlds(self.folder)
        yard["public"] = "b.example.org:40001"
        home.update({"engine": "rust", "title": "Мурград"}, **changes)
        return constellation.load(write_config(self.folder, [home, yard]))

    def put(self, path, age=0):
        """Файл, который записали столько секунд назад."""
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()
        os.utime(path, (1_800_000_000 - age,) * 2)
        return path

    def test_unit_runs_the_rust_server_with_flags_it_knows(self):
        config = self.config()
        with patch.object(constellation.Path, "home", return_value=self.folder.parent):
            text = constellation.unit_text(config, config.worlds[0])
        flags = (KIT.parent.parent / "engine/server/src/flags.rs").read_text(encoding="utf-8")
        for flag in re.findall(r"--[a-z-]+", " ".join(constellation.rust_args(config, config.worlds[0]))):
            self.assertIn(f'"{flag}"', flags)
        here = "%h/" + self.folder.name
        self.assertIn("/current/mur-server --server=24642 --mp-bind=127.0.0.1 --name=Мурград --max=40 "
                      f"--folder={here}/data/home/rust --world={config.worlds[0].world} "
                      f"--links={here}/links --link-id=home --link-addr=a.example.org:51164\n", text)
        self.assertIn("Restart=always\n", text)
        self.assertNotIn("glitch-core.x86_64", text)

    def test_an_older_server_is_not_told_about_newer_flags(self):
        """С незнакомым флагом сервер не поднимется, а набор берут из main раньше, чем выйдет новый сервер."""
        config = self.config()
        self.put(config.rust_root / "current" / rust_worlds.BINARY)
        for knows in (True, False):
            with patch.object(rust_worlds, "knows", return_value=knows):
                args = constellation.rust_args(config, config.worlds[0])
                for flag in ("--world=", "--link-addr="):
                    self.assertEqual(any(arg.startswith(flag) for arg in args), knows)
                    self.assertEqual(constellation.knows(config, flag), knows)

    def test_worlds_of_one_engine_have_their_own_cards(self):
        config = self.config()
        home, yard = config.worlds
        # Папку карточек сервера на Rust называет он сам.
        self.assertIn('common.join("rust")', (KIT.parent.parent / "engine/server/src/links.rs").read_text(encoding="utf-8"))
        rust = self.put(constellation.card(config, home, True), age=5)
        self.assertEqual(rust.relative_to(config.links).as_posix(), "rust/worlds/home.json")
        godot = constellation.card(config, yard, False)
        self.assertEqual(godot.relative_to(config.links).as_posix(), "worlds/yard.json")
        status = {"active": True, "loaded": True, "invocation": "", "exec": ""}
        shown = io.StringIO()
        programs = {home.unit: rust_worlds.BINARY, yard.unit: "glitch-core.x86_64"}
        with (
            patch.object(constellation, "unit_status", side_effect=lambda unit: dict(status, exec=unit)),
            patch.object(constellation, "running_program", side_effect=lambda status: programs[status["exec"]]),
            patch.object(constellation, "running_tag", return_value="v1.0.0"),
            patch.object(constellation, "players", return_value=0),
            patch.object(constellation, "journal", return_value="ДВЕРЬ: отказов 2 — все места заняты"),
            patch.object(constellation, "systemctl", return_value="active"),
            patch.object(constellation.time, "time", return_value=1_800_000_000),
            contextlib.redirect_stdout(shown),
        ):
            constellation.show_status(config)
        lines = shown.getvalue().splitlines()
        self.assertIn("сервер на Rust, карточка 5 с назад", lines[0])
        # О тех, кто не вошёл, рассказывает только сервер на Rust.
        self.assertEqual(lines[1], "    сегодня не вошли: 2 — все места заняты")
        self.assertIn("карточки нет", lines[2])

    def test_status_says_who_could_not_come_in_today(self):
        lines = [
            "ДВЕРЬ: отказов 1 — у гостя другая версия игры",
            "ДВЕРЬ: отказов 1 — все места заняты",
            "ДВЕРЬ: отказов 12 — все места заняты",
            "ДВЕРЬ: отказов сколько-то",
        ]
        with patch.object(constellation, "journal", return_value="\n".join(lines)) as asked:
            self.assertEqual(constellation.turned_away("glitch-core.service"),
                             "13 — все места заняты; 1 — у гостя другая версия игры")
        # Весь день, а не с последнего запуска службы.
        self.assertEqual(asked.call_args.args[:4], ("glitch-core.service", "", "--since", "today"))
        with patch.object(constellation, "journal", return_value=""):
            self.assertEqual(constellation.turned_away("glitch-core.service"), "")
        # Так пишет сам сервер.
        source = (KIT.parent.parent / "engine/server/src/doorman.rs").read_text(encoding="utf-8")
        line = re.search(r'format!\("(ДВЕРЬ: [^"]+)"', source)[1]
        self.assertRegex(line.replace("{count}", "3").replace("{}", "слова"), constellation.TURNED)

    def test_every_updater_gets_its_own_worlds(self):
        config = self.config()
        (self.folder / "opt").mkdir()
        godot, rust = self.folder / "autoupdate.toml", self.folder / "rust-worlds.toml"
        godot.write_text(constellation.autoupdate_toml(config), encoding="utf-8")
        rust.write_text(constellation.rust_toml(config), encoding="utf-8")
        self.assertEqual([world.unit for world in autoupdate.settings(godot)[1]], ["glitch-yard.service"])
        root, worlds = rust_worlds.settings(rust)
        self.assertEqual(root, config.rust_root)
        home = config.worlds[0]
        self.assertEqual(worlds, [rust_worlds.RustWorld("glitch-core.service", home.folder, "Мурград", 24642, 40, "127.0.0.1",
                                                        home.world)])
        self.assertEqual(worlds[0].save, home.save)
        # Сборка из магазина — на Godot, и мир на Rust она не откроет.
        self.assertEqual([entry["id"] for entry in constellation.channel_worlds(config)], ["yard"])

    def test_a_world_moves_from_godot_once(self):
        home = self.config().worlds[0]
        # Сохранения нет — новый мир строится по своему файлу, если сервер это уже умеет.
        self.assertEqual(constellation.move_plan(home), [])
        self.assertIn("не строит миры из файла", constellation.move_plan(home, knows=False)[0][2])
        old = self.put(home.godot_save, age=60)
        self.assertEqual(home.old_save, old)
        self.assertEqual([kind for _, kind, _ in constellation.move_plan(home)], ["переезд"])
        self.put(home.save)
        self.assertIsNone(home.old_save)
        self.assertEqual(constellation.move_plan(home), [])
        # Вернулись на Godot и поиграли: какой мир настоящий, решает человек.
        self.put(home.godot_save, age=-60)
        self.assertEqual([kind for _, kind, _ in constellation.move_plan(home)], ["стоп"])
        self.assertIsNone(home.old_save)

    def test_a_second_world_may_start_from_a_copy_of_the_first(self):
        saved = self.put(self.folder / "elsewhere/save.sav", age=60)
        home = self.config(load=saved.as_posix()).worlds[0]
        self.assertEqual(home.old_save, saved)
        self.put(home.save, age=30)
        # Прежний мир живёт дальше и становится новее, но этот уже идёт сам.
        self.put(saved)
        self.assertEqual((home.old_save, constellation.move_plan(home)), (None, []))

    def test_an_unknown_engine_is_refused(self):
        with self.assertRaisesRegex(ValueError, "engine"):
            self.config(engine="unity")
        with self.assertRaisesRegex(ValueError, "имя игры"):
            self.config(title="Мурград на 100%")


class ModeratorInstallTests(unittest.TestCase):
    """Служба-модератор чата ставится как голова соседей; включает её владелец — файлом с ключом."""

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.folder = Path(self.directory.name)
        self.config = constellation.load(write_config(self.folder, two_worlds(self.folder)))
        self.config.units.mkdir(parents=True)
        self.lib = self.folder / ".local/lib/glitch-core"

    def tearDown(self):
        self.directory.cleanup()

    def plan(self, active=False, kit=KIT):
        status = {"active": active, "pid": 0, "invocation": "x" if active else "", "loaded": active}
        with patch.object(constellation, "unit_status", return_value=status), \
             patch.object(constellation.Path, "home", return_value=self.folder):
            return constellation.moderator_plan(self.config, kit)

    def install_by_hand(self):
        self.lib.mkdir(parents=True, exist_ok=True)
        for name in constellation.MODERATOR_FILES:
            (self.lib / name).write_bytes((KIT / name).read_bytes())
        with patch.object(constellation.Path, "home", return_value=self.folder):
            (self.config.units / constellation.MODERATOR_UNIT).write_text(
                constellation.moderator_unit_text(self.config), encoding="utf-8")

    def test_unit_reads_the_key_from_its_own_closed_file(self):
        with patch.object(constellation.Path, "home", return_value=self.folder):
            text = constellation.moderator_unit_text(self.config)
        # Свой файл, не файл головы: ключ в нём — решение владельца слать реплики модели.
        self.assertIn("EnvironmentFile=-%h/.config/glitch-core/moderator.env\n", text)
        self.assertNotIn("keeper.env", text)
        self.assertIn("ExecStart=/usr/bin/python3 -B %h/.local/lib/glitch-core/moderator.py --links %h/links\n", text)
        self.assertIn("Restart=always\n", text)
        self.assertNotIn("MINIMAX_API_KEY=", text)

    def test_service_lives_next_to_the_head(self):
        with patch.object(constellation.Path, "home", return_value=self.folder):
            self.assertEqual(constellation.moderator_dir(), constellation.head_script_path().parent)

    def test_fresh_server(self):
        steps = self.plan()
        self.assertEqual([(world, kind) for world, kind, _ in steps],
                         [("модератор", "скрипт"), ("модератор", "служба"), ("модератор", "запуск")])
        for name in constellation.MODERATOR_FILES:
            self.assertIn(name, steps[0][2])
        # Ключа нет: план говорит прямо, что служба будет молчать.
        self.assertIn("служба молчит, реплики никуда не уходят", steps[1][2])

    def test_installed_and_running_needs_nothing(self):
        self.install_by_hand()
        self.assertEqual(self.plan(active=True), [])
        self.assertEqual([kind for _, kind, _ in self.plan()], ["запуск"])

    def test_changed_policy_restarts_only_the_service(self):
        self.install_by_hand()
        (self.lib / "moderation_line_policy.md").write_text("# прежняя политика\n", encoding="utf-8")
        steps = self.plan(active=True)
        self.assertEqual([kind for _, kind, _ in steps], ["скрипт", "перезапуск"])
        self.assertIn("moderation_line_policy.md", steps[0][2])
        self.assertNotIn("moderator.py", steps[0][2])
        self.assertIn("миры не трогаются", steps[1][2])

    def test_kit_without_a_policy_or_the_head(self):
        with tempfile.TemporaryDirectory() as directory:
            kit = Path(directory)
            for name in ("moderator.py", "moderation_policy.md", "keeper_head.py"):
                (kit / name).write_bytes((KIT / name).read_bytes())
            steps = self.plan(kit=kit)
            self.assertEqual([kind for _, kind, _ in steps], ["пропуск"])
            self.assertIn("moderation_line_policy.md", steps[0][2])
            (kit / "moderation_line_policy.md").write_bytes((KIT / "moderation_line_policy.md").read_bytes())
            (kit / "keeper_head.py").unlink()
            steps = self.plan(kit=kit)
            # Обращение к модели служба берёт у головы: без её скрипта не заработает.
            self.assertEqual([kind for _, kind, _ in steps], ["пропуск"])
            self.assertIn("keeper_head.py", steps[0][2])

    def test_key_file_is_the_owner_s_switch(self):
        with patch.object(constellation.Path, "home", return_value=self.folder):
            self.assertIn("служба молчит, реплики никуда не уходят", constellation.moderator_key_note())
            key_file = self.folder / constellation.MODERATOR_ENV
            key_file.parent.mkdir(parents=True, exist_ok=True)
            key_file.write_text("MINIMAX_API_KEY=тайна\n", encoding="utf-8")
            note = constellation.moderator_key_note()
        self.assertIn("уходят модели", note)
        self.assertNotIn("тайна", note)

    def test_install_copies_the_kit_and_starts_the_service(self):
        calls = []

        def fake_systemctl(*args, check=True):
            calls.append(args)
            return "active"

        with patch.object(constellation.Path, "home", return_value=self.folder), \
             patch.object(constellation, "systemctl", side_effect=fake_systemctl), patch("builtins.print") as said:
            constellation.install_moderator(self.config, KIT)
            want = constellation.moderator_unit_text(self.config)
        for name in constellation.MODERATOR_FILES:
            self.assertEqual((self.lib / name).read_bytes(), (KIT / name).read_bytes(), name)
        self.assertEqual((self.config.units / constellation.MODERATOR_UNIT).read_text(encoding="utf-8"), want)
        self.assertEqual(calls[:3], [("daemon-reload",), ("enable", constellation.MODERATOR_UNIT),
                                     ("restart", constellation.MODERATOR_UNIT)])
        self.assertIn("служба молчит", said.call_args[0][0])
        # Второй раз: ничего не изменилось — служба не перезапускается.
        calls.clear()
        with patch.object(constellation.Path, "home", return_value=self.folder), \
             patch.object(constellation, "systemctl", side_effect=fake_systemctl), patch("builtins.print"):
            constellation.install_moderator(self.config, KIT)
        self.assertIn(("start", constellation.MODERATOR_UNIT), calls)
        self.assertNotIn(("restart", constellation.MODERATOR_UNIT), calls)

    def test_install_without_the_kit_does_nothing(self):
        with tempfile.TemporaryDirectory() as directory, \
             patch.object(constellation.Path, "home", return_value=self.folder), \
             patch.object(constellation, "systemctl") as ctl, patch("builtins.print"):
            constellation.install_moderator(self.config, Path(directory))
            ctl.assert_not_called()
        self.assertFalse((self.config.units / constellation.MODERATOR_UNIT).exists())

    def test_usage_in_status(self):
        folder = self.config.links / "moderation" / "home"
        folder.mkdir(parents=True)
        (folder / "mod_state.json").write_text('{"day": "2026-12-11", "calls": 12, "tokens": 30000}', encoding="utf-8")
        (folder / "line_state.json").write_text('{"day": "2026-12-11", "calls": 140, "tokens": 250000}', encoding="utf-8")
        (folder / "reports.jsonl").write_text('{"t": 1}\n{"t": 2}\n\n', encoding="utf-8")
        (self.config.links / "moderation" / "yard").mkdir()
        (self.config.links / "moderation" / "yard" / "mod_state.json").write_text("{не json", encoding="utf-8")
        self.assertEqual(constellation.moderator_usage(self.config), [
            "home             за 2026-12-11: разговоров 12, реплик 140, токенов 280000; жалоб в файле 2",
            "yard             за —: разговоров 0, реплик 0, токенов 0; жалоб в файле 0"])


@unittest.skipUnless(os.name == "posix", "Ссылка current проверяется на Linux")
class PlanTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.folder = Path(self.directory.name)
        worlds = two_worlds(self.folder)
        self.path = write_config(self.folder, worlds, 'min_version = "v0.61.0"')
        self.build("v0.61.0")

    def tearDown(self):
        self.directory.cleanup()

    def build(self, tag):
        release = self.folder / "opt/releases" / tag
        release.mkdir(parents=True, exist_ok=True)
        (release / constellation.BINARY).write_text("")
        link = self.folder / "opt/current"
        if link.is_symlink():
            link.unlink()
        link.symlink_to(release)

    def plan(self, active=False, count=0):
        status = {"active": active, "pid": 0, "invocation": "x" if active else "", "loaded": active}
        with patch.object(constellation, "unit_status", return_value=status), \
             patch.object(constellation, "players", return_value=count), \
             patch.object(constellation.Path, "home", return_value=self.folder):
            return constellation.plan(constellation.load(self.path), KIT)

    def test_fresh_server(self):
        steps = self.plan()
        self.assertEqual([(world, kind) for world, kind, _ in steps], [
            ("home", "папка"), ("home", "служба"), ("home", "запуск"), ("yard", "ждёт"),
            ("обновление", "настройки"), ("обновление", "служба"), ("обновление", "скрипт"),
            ("голова", "скрипт"), ("голова", "служба"), ("голова", "запуск"),
            ("модератор", "скрипт"), ("модератор", "служба"), ("модератор", "запуск")])
        self.assertIn("мир будет построен заново", steps[2][2])
        self.assertIn("127.0.0.1:24672", steps[3][2])
        # Список для автообновления — в домашней папке, а не рядом с файлом настроек.
        self.assertIn((self.folder / ".config/glitch-core/autoupdate.toml").as_posix(), steps[4][2])

    def test_head_service_steps(self):
        """Голова соседей: поставлена и работает — шагов нет; сменился скрипт — перезапуск без миров."""
        config = constellation.load(self.path)
        config.units.mkdir(parents=True)
        script = self.folder / ".local/lib/glitch-core/keeper_head.py"
        script.parent.mkdir(parents=True)
        script.write_bytes((KIT / "keeper_head.py").read_bytes())
        with patch.object(constellation.Path, "home", return_value=self.folder):
            (config.units / constellation.HEAD_UNIT).write_text(constellation.head_unit_text(config), encoding="utf-8")
        self.assertEqual([step for step in self.plan(active=True) if step[0] == "голова"], [])
        self.assertEqual([kind for world, kind, _ in self.plan() if world == "голова"], ["запуск"])
        script.write_text("# прежняя версия\n", encoding="utf-8")
        steps = [step for step in self.plan(active=True) if step[0] == "голова"]
        self.assertEqual([kind for _, kind, _ in steps], ["скрипт", "перезапуск"])
        self.assertIn("миры не трогаются", steps[1][2])

    def test_kit_without_the_head_script(self):
        with tempfile.TemporaryDirectory() as directory:
            kit = Path(directory)
            for name in ("autoupdate.py", constellation.UPDATER_UNIT):
                (kit / name).write_bytes((KIT / name).read_bytes())
            status = {"active": False, "pid": 0, "invocation": "", "loaded": False}
            with patch.object(constellation, "unit_status", return_value=status), \
                 patch.object(constellation.Path, "home", return_value=self.folder):
                steps = constellation.plan(constellation.load(self.path), kit)
            self.assertEqual([kind for world, kind, _ in steps if world == "голова"], ["пропуск"])

    def test_running_world_with_old_unit_is_restarted_with_a_save(self):
        config = constellation.load(self.path)
        config.units.mkdir(parents=True)
        (config.units / "glitch-core.service").write_text("[Service]\nExecStart=старый\n", encoding="utf-8")
        config.worlds[0].data.mkdir(parents=True)
        steps = self.plan(active=True, count=2)
        self.assertEqual([(world, kind) for world, kind, _ in steps][:2], [("home", "служба"), ("home", "перезапуск")])
        self.assertIn("игроков 2", steps[1][2])

    def test_old_build_waits_for_the_update(self):
        self.build("v0.60.0")
        steps = self.plan()
        self.assertEqual([(world, kind) for world, kind, _ in steps], [("сервер", "стоп")])
        self.assertIn("v0.61.0", steps[0][2])

    def test_apply_does_not_kick_players(self):
        config = constellation.load(self.path)
        config.units.mkdir(parents=True)
        (config.units / "glitch-core.service").write_text("[Service]\nExecStart=старый\n", encoding="utf-8")
        status = {"active": True, "pid": 0, "invocation": "x", "loaded": True}
        with patch.object(constellation, "unit_status", return_value=status), \
             patch.object(constellation, "players", return_value=3), \
             patch.object(constellation.Path, "home", return_value=self.folder), \
             patch.object(constellation, "systemctl") as ctl, patch("builtins.print"):
            self.assertEqual(constellation.apply(config, KIT), 2)
            ctl.assert_not_called()
        self.assertEqual((config.units / "glitch-core.service").read_text(encoding="utf-8"), "[Service]\nExecStart=старый\n")


if __name__ == "__main__":
    unittest.main()
