"""Проверки службы кодов (tools/server/share_codes.py, ADR-033, второй этап).

Образцы копий и правила пишет сама игра: --scenario=friend_code --write-rules.
"""

import base64
import concurrent.futures
import contextlib
import hashlib
import http.client
import io
import json
import struct
import tempfile
import threading
import unittest
import zlib
from pathlib import Path

import share_codes
from share_codes import DAY, GIVES, QUEUE_MAX, App, Limits, Refuse, Store

RULES = share_codes.load_rules()
SAMPLES = json.loads(Path(__file__).with_name("share_samples.json").read_text(encoding="utf-8"))
COPIES = {kind: base64.b64decode(s["copy"]) for kind, s in SAMPLES.items()}
CLEAN = {kind: share_codes.unpack(blob, RULES) for kind, blob in COPIES.items()}


def wire(data, version=1, size=None):
    raw = data if isinstance(data, bytes) else json.dumps(data).encode()
    packer = zlib.compressobj(9, zlib.DEFLATED, 31)
    head = struct.pack("<II", version, len(raw) if size is None else size)
    return b"MURC" + head + packer.compress(raw) + packer.flush()


def token(n):
    return "%032x" % n


def dots(png):
    """Точки PNG, который пишет Picture: один IDAT, строки без фильтра."""
    w, h = struct.unpack(">II", png[16:24])
    at, body = 8, b""
    while at < len(png):
        size = struct.unpack(">I", png[at:at + 4])[0]
        if png[at + 4:at + 8] == b"IDAT":
            body += png[at + 8:at + 8 + size]
        at += size + 12
    rows = zlib.decompress(body)
    line = w * 3 + 1
    return b"".join(rows[y * line + 1:(y + 1) * line] for y in range(h))


class Clock:
    def __init__(self):
        self.now = 1_800_000_000.0

    def __call__(self):
        return self.now


class ContentTest(unittest.TestCase):
    def refused(self, blob, word="bad"):
        with self.assertRaises(Refuse) as got:
            share_codes.unpack(blob, RULES)
        self.assertEqual(got.exception.word, word)

    def test_game_copies_pass_and_look_the_same(self):
        self.assertEqual(set(CLEAN), {"patch", "scheme", "map"})
        for kind, clean in CLEAN.items():
            with self.subTest(kind):
                self.assertEqual(share_codes.unpack(share_codes.pack(clean), RULES), clean)
                shown = dots(share_codes.picture(clean, RULES))
                self.assertEqual(hashlib.sha256(shown).hexdigest(), SAMPLES[kind]["picture"])

    def test_review_picture_of_a_map_is_cell_by_cell(self):
        png = share_codes.picture(CLEAN["map"], RULES, True)
        self.assertEqual(struct.unpack(">II", png[16:24]), (RULES["map"]["w"], RULES["map"]["h"]))

    def test_unknown_fields_are_refused(self):
        for kind, clean in CLEAN.items():
            with self.subTest(kind):
                self.refused(wire({**clean, "nick": "Аня"}))
                self.refused(wire({k: v for k, v in list(clean.items())[:-1]}))

    def test_bad_patch(self):
        for cells in ("0" * 56, "1" * 55, "g" * 56, "1" * 55 + "\n", 5, None):
            with self.subTest(cells):
                self.refused(wire({"kind": "patch", "cells": cells}))

    def test_bad_scheme(self):
        item = next(int(i) for i in RULES["scheme"]["items"])
        screen = RULES["scheme"]["screen"]
        good = [1, 1, item, -1, -1]
        share_codes.unpack(wire({"kind": "scheme", "cells": [good], "beams": []}), RULES)
        for cells in ([], [good, good], [[25, 1, item, -1, -1]], [[1, 1, 1, -1, -1]], [[1.5, 1, item, -1, -1]],
                      [[True, 1, item, -1, -1]], [good + ["текст"]], [[1, 1, item, "слово", -1]],
                      [[1, 1, screen, 0, -1]], [[1, 1, screen, -1, 12345]]):
            with self.subTest(cells):
                self.refused(wire({"kind": "scheme", "cells": cells, "beams": []}))
        self.refused(wire({"kind": "scheme", "cells": [good], "beams": [[0, 0, 99, 0, 0]]}))

    def test_bad_map(self):
        good = CLEAN["map"]
        hidden = RULES["map"]["tiles"].index("")
        n = RULES["map"]["w"] * RULES["map"]["h"]
        tiles = lambda value: base64.b64encode(bytes([value]) * n).decode()
        for field, value in (("biome", "нет такого"), ("canvas", []), ("seed", -1), ("tiles", tiles(hidden)),
                             ("tiles", tiles(255)), ("tiles", "AAAA"), ("fluid", tiles(RULES["map"]["fluid_max"] + 1)),
                             ("surface", [0]), ("start", [1]), ("start", "тут"), ("buildings", [[1, 1, "Turret", 0, -1]]),
                             ("buildings", [[1, 1, "Lever", 0, 5]]), ("buildings", [[1, 1, ["Lever"], 0, -1]])):
            with self.subTest(field=field, value=str(value)[:30]):
                self.refused(wire({**good, field: value}))

    def test_broken_wrapping(self):
        good = COPIES["patch"]
        self.refused(b"")
        self.refused(b"NOPE" + good[4:])
        self.refused(good[:-3])
        self.refused(good + b"more")
        self.refused(wire(CLEAN["patch"], size=5))
        self.refused(wire(CLEAN["patch"], version=2), "version")
        for raw in (b"[1]", b"null", b"{", b'{"kind":["map"]}', b'{"kind":NaN}', b"\xff\xfe", b"[" * 200000):
            with self.subTest(raw[:20]):
                self.refused(wire(raw))

    def test_unpacking_stops_at_the_stated_size(self):
        self.refused(wire(b" " * (64 * 1024 * 1024), size=100))
        self.refused(wire(b" " * 100, size=share_codes.MAP_RAW + 1))
        # Лимит вида, а не общий: нашивка размером с карту — отказ.
        self.refused(wire(json.dumps(CLEAN["patch"]).encode() + b" " * 5000))

    def test_code_is_read_as_children_type_it(self):
        for typed in ("MUR-7H9K-P3W2", "7h9kp3w2", " mur 7H9K P3W2 ", "МУР-7Н9К-Р3W2"):
            self.assertEqual(share_codes.read_code(typed), "7H9KP3W2", typed)
        for typed in ("", None, 7, "7H9K-P3W", "7H9K-P3WO", "7H9KP3W2" * 9):
            self.assertEqual(share_codes.read_code(typed), "")


class StoreTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder, self.clock = Path(folder.name), Clock()
        self.store = Store(self.folder, self.clock)

    def put(self, n=1, kind="patch"):
        return self.store.share(token(n), token(n + 1000), CLEAN[kind], b"png")

    def approved(self, n=1):
        self.put(n)
        return self.store.approve(self.store.queue()[-1]["n"])

    def state(self, n=1):
        return self.store.state(token(n), token(n + 1000))

    def gone(self, call, *args):
        with self.assertRaises(Refuse) as got:
            call(*args)
        self.assertEqual((got.exception.word, got.exception.http), ("gone", 404))

    def test_no_code_before_a_person_decides(self):
        self.assertEqual(self.put(), {"state": "wait"})
        self.assertEqual(self.state(), {"state": "wait"})
        code = self.store.approve(1)
        self.assertRegex(code, "^[%s]{8}$" % share_codes.ALPHABET)
        self.assertEqual(self.state()["code"], share_codes.show_code(code))
        self.assertEqual(share_codes.unpack(self.store.take(code, token(5)), RULES), CLEAN["patch"])

    def test_repeat_after_a_lost_answer(self):
        self.put()
        self.put()
        self.assertEqual(len(self.store.queue()), 1)
        code = self.store.approve(1)
        self.assertEqual(self.put()["code"], share_codes.show_code(code))
        for _ in range(GIVES + 3):
            self.store.take(code, token(7))
        self.assertEqual(self.state()["left"], GIVES - 1)

    def test_gives_run_out(self):
        code = self.approved()
        for n in range(GIVES):
            self.store.look(code)
            self.store.take(code, token(n))
        self.gone(self.store.take, code, token(99))
        self.gone(self.store.look, code)
        self.store.take(code, token(0))
        self.assertEqual(self.state()["left"], 0)

    def test_gives_at_once(self):
        code = self.approved()

        def one(n):
            try:
                self.store.take(code, token(n))
                return 1
            except Refuse:
                return 0
        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            self.assertEqual(sum(pool.map(one, range(30))), GIVES)

    def test_terms(self):
        self.put()
        self.clock.now += DAY + 1
        self.assertEqual(self.state(), {"state": "late"})
        self.assertEqual(self.store.queue(), [])
        code = self.approved(2)
        self.clock.now += 7 * DAY - 1
        self.store.look(code)
        self.clock.now += 2
        self.gone(self.store.look, code)
        self.gone(self.state, 2)
        self.gone(self.state, 1)
        self.assertEqual(self.store.stats(), {})

    def test_stop_and_reject_erase_the_work(self):
        code = self.approved(1)
        self.assertEqual(self.store.stop(token(1), token(1001)), {"state": "stopped"})
        self.gone(self.store.take, code, token(5))
        self.put(2)
        self.store.reject(2)
        self.assertEqual(self.state(2), {"state": "no"})
        self.assertEqual(self.store.stop(token(2), token(1002)), {"state": "stopped"})
        with self.store.open() as db:
            self.assertEqual([tuple(r) for r in db.execute("select code, data, picture from works")], [(None,) * 3] * 2)

    def test_stop_does_not_hide_the_refusal(self):
        self.put()
        self.store.reject(1)
        self.store.stop(token(1), token(1001))
        self.assertEqual(self.state(), {"state": "no"})

    def test_strangers_key(self):
        code = self.approved()
        self.gone(self.store.state, token(1), token(5))
        self.gone(self.store.stop, token(1), token(5))
        self.gone(self.store.share, token(1), token(5), CLEAN["patch"], b"")
        self.store.look(code)

    def test_report_holds_the_code_until_a_person_looks(self):
        code = self.approved()
        until = self.state()["until"]
        self.store.report(code, "rude")
        self.gone(self.store.look, code)
        self.assertEqual(self.state(), {"state": "wait"})
        self.assertEqual([(r["state"], r["reason"]) for r in self.store.queue()], [("held", "rude")])
        self.assertEqual(self.store.approve(1), code)
        self.assertEqual(self.state()["until"], until)
        self.store.report(code, "rude")
        self.store.reject(1)
        self.gone(self.store.look, code)

    def test_queue_is_limited(self):
        for n in range(QUEUE_MAX):
            self.put(n)
        with self.assertRaises(Refuse) as got:
            self.put(500)
        self.assertEqual(got.exception.word, "busy")
        self.assertEqual(self.put(3), {"state": "wait"})

    def test_nothing_personal_in_the_base(self):
        self.put()
        raw = (self.folder / "codes.db").read_bytes()
        self.assertNotIn(token(1001).encode(), raw)


class NetTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder, self.clock, self.log = Path(folder.name), Clock(), io.StringIO()
        self.store = Store(self.folder)
        self.server = share_codes.make_server(App(self.store, RULES, "X-Forwarded-For", Limits(self.clock)), "127.0.0.1", 0)
        thread = threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True)
        thread.start()
        share_codes.print = lambda *args, **_kwargs: self.log.write(" ".join(map(str, args)) + "\n")

        def stop():
            self.server.shutdown()
            self.server.server_close()
            thread.join()
            del share_codes.print
        self.addCleanup(stop)

    def ask(self, what, body, headers=None, method="POST"):
        link = http.client.HTTPConnection(*self.server.server_address, timeout=10)
        try:
            raw = body if isinstance(body, bytes) else json.dumps(body).encode()
            link.request(method, "/v1/" + what, raw, headers or {})
            answer = link.getresponse()
            data = answer.read()
            is_json = answer.getheader("Content-Type") == "application/json"
            return answer.status, json.loads(data) if is_json else data
        finally:
            link.close()

    def share(self, n=1, kind="patch"):
        return self.ask("share", COPIES[kind], {"X-Op": token(n), "X-Key": token(n + 1000)})

    def test_whole_way(self):
        for n, kind in enumerate(COPIES, 1):
            self.assertEqual(self.share(n, kind), (200, {"state": "wait"}))
            code = share_codes.show_code(self.store.approve(n))
            own = {"op": token(n), "key": token(n + 1000)}
            self.assertEqual(self.ask("state", own)[1]["code"], code)
            status, seen = self.ask("look", {"code": code})
            self.assertEqual((status, seen["kind"]), (200, kind))
            self.assertEqual(hashlib.sha256(dots(base64.b64decode(seen["picture"]))).hexdigest(), SAMPLES[kind]["picture"])
            status, copy = self.ask("take", {"code": code, "op": token(50)})
            self.assertEqual((status, share_codes.unpack(copy, RULES)), (200, CLEAN[kind]))
            self.assertEqual(self.ask("stop", own), (200, {"state": "stopped"}))
            self.assertEqual(self.ask("look", {"code": code}), (404, {"error": "gone"}))
            self.assertNotIn(code, self.log.getvalue())
            self.assertNotIn(token(n), self.log.getvalue())

    def test_report(self):
        self.share()
        code = self.store.approve(1)
        self.assertEqual(self.ask("report", {"code": code, "reason": "свои слова"})[0], 400)
        self.assertEqual(self.ask("report", {"code": code, "reason": "other"}), (200, {"state": "held"}))
        self.assertEqual(self.ask("take", {"code": code, "op": token(5)})[0], 404)

    def test_wrong_requests(self):
        self.assertEqual(self.ask("queue", {})[0], 404)
        self.assertEqual(self.ask("miss", {})[0], 404)
        self.assertEqual(self.ask("look", b"[]")[0], 400)
        self.assertEqual(self.ask("look", b"\xff")[0], 400)
        self.assertEqual(self.ask("look", b" " * 2000)[0], 413)
        self.assertEqual(self.ask("state", {"op": 5, "key": None})[0], 400)
        self.assertEqual(self.ask("share", COPIES["patch"])[0], 400)
        self.assertEqual(self.ask("share", wire(CLEAN["patch"], version=9), {"X-Op": token(1), "X-Key": token(2)}),
                         (400, {"error": "version"}))
        self.assertEqual(self.ask("look", b"", method="GET")[0], 501)

    def test_guessing_codes_is_slowed_by_address(self):
        # Первый адрес в заголовке мог придумать клиент: считаем по последнему, его пишет прокси.
        tries = [self.ask("look", {"code": "CCCCCCCC"}, {"X-Forwarded-For": "10.0.0.%d, 5.5.5.5" % n})[0] for n in range(14)]
        self.assertEqual(tries, [404] * 12 + [429] * 2)
        self.assertEqual(self.ask("take", {"code": "CCCCCCCC", "op": token(1)}, {"X-Forwarded-For": "5.5.5.5"})[0], 429)
        self.assertEqual(self.ask("look", {"code": "CCCCCCCC"}, {"X-Forwarded-For": "6.6.6.6"})[0], 404)
        self.clock.now += 601
        self.assertEqual(self.ask("look", {"code": "CCCCCCCC"}, {"X-Forwarded-For": "5.5.5.5"})[0], 404)


class CommandsTest(unittest.TestCase):
    def run_it(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = share_codes.main([args[0], "--data", str(self.folder), *map(str, args[1:])])
        return status, out.getvalue() + err.getvalue()

    def test_queue_page_and_decisions(self):
        with tempfile.TemporaryDirectory() as name:
            self.folder = Path(name) / "data"
            self.assertIn("Очередь пуста", self.run_it("queue")[1])
            store = Store(self.folder)
            for n, kind in enumerate(COPIES, 1):
                store.share(token(n), token(n), CLEAN[kind], b"png")
            page = Path(name) / "queue.html"
            status, said = self.run_it("queue", "--html", page)
            self.assertEqual(status, 0)
            self.assertIn("№ 2", said)
            self.assertEqual(page.read_text(encoding="utf-8").count("<img"), 3)
            self.assertRegex(self.run_it("approve", 1)[1], r"MUR-\w{4}-\w{4}")
            self.assertEqual(self.run_it("reject", 2)[0], 0)
            self.assertEqual(self.run_it("approve", 2)[0], 1)
            self.assertEqual(json.loads(self.run_it("stats")[1]), {"ok": 1, "no": 1, "wait": 1})


if __name__ == "__main__":
    unittest.main()
