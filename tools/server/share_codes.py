#!/usr/bin/env python3
"""Код друга: служба коротких кодов для карты, схемы и нашивки (ADR-033, второй этап, #1531).

Игра присылает очищенную копию работы (MURC v1, scripts/core/friend_share.gd). Служба проверяет
её по правилам игры (share_rules.json), собирает запись заново и ставит в очередь. Код появляется
только после решения человека: сама служба ничего не одобряет.

    python3 share_codes.py serve --data ~/.local/share/glitch-codes     служба на 127.0.0.1:8787
    python3 share_codes.py queue --data … --html очередь.html           что ждёт проверки, с картинками
    python3 share_codes.py approve 12 --data …                          можно: появится код
    python3 share_codes.py reject 12 --data …                           нельзя: работа стирается
    python3 share_codes.py stats --data …                               сколько чего лежит

Наружу служба сама не выходит: HTTPS даёт прокси или туннель перед ней (docs/share-codes.md).
Ников, номеров профиля и адресов в базе нет; ключ управления лежит хэшем. В журнал пишутся только
путь запроса и ответ — без кодов и содержимого. Нужен Python 3.9+ без сторонних модулей.
"""

from __future__ import annotations

import argparse
import base64
import binascii
import collections
import contextlib
import hashlib
import hmac
import html
import json
import math
import re
import secrets
import sqlite3
import struct
import sys
import threading
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

MAGIC = b"MURC"
VERSION = 1
HEADER = 12
MAP_LIMIT, MAP_RAW = 2 * 1024 * 1024, 8 * 1024 * 1024
SCHEME_LIMIT, SCHEME_RAW = 16 * 1024, 64 * 1024
PATCH_LIMIT = 1024

DAY = 86400.0
KEEP = 7 * DAY            # срок кода и работы после одобрения
WAIT_MAX = DAY            # непроверенная работа не лежит дольше
TOMB = 7 * DAY            # сколько отправитель может узнать, чем кончилось: сама работа уже стёрта
GIVES = 10                # выдач копии на код
QUEUE_MAX = 100           # работ в очереди: больше человек не проверит
# Знаки кода: без похожих O/0, I/1, B/8, S/5 и без гласных — случайных слов в коде не бывает.
ALPHABET = "CDFGHJKLMNPQRTVWXYZ234679"
CODE_LEN = 8
# Те же буквы кириллицей: ребёнок набирает код, не переключив раскладку.
CYRILLIC = str.maketrans("СНКМРТХУ", "CHKMPTXY")
REASONS = ("rude", "personal", "scary", "other")

# Запросов с одного адреса: (сколько, за сколько секунд). Промахи по коду считаются отдельно.
LIMITS = {"share": (12, 3600), "look": (30, 60), "take": (30, 60), "state": (60, 60), "stop": (30, 60),
          "report": (10, 3600), "miss": (12, 600)}


class Refuse(Exception):
    """Отказ, который можно показать игре: слово и код HTTP."""

    def __init__(self, word: str, http: int = 400):
        super().__init__(word)
        self.word, self.http = word, http


# ------------------------------------------------------------------ СОДЕРЖИМОЕ

def load_rules(path: Path | None = None) -> dict:
    return json.loads((path or Path(__file__).with_name("share_rules.json")).read_text(encoding="utf-8"))


def _need(ok: bool) -> None:
    if not ok:
        raise Refuse("bad")


def _whole(value, low: int, high: int) -> int:
    """Целое в границах. true/false и дроби — нет: JSON игры пишет целые числом."""
    _need(type(value) in (int, float) and math.isfinite(value) and value == int(value) and low <= value <= high)
    return int(value)


def _row(value, size: int) -> list:
    _need(isinstance(value, list) and len(value) == size)
    return value


def _clean_patch(data: dict, rules: dict) -> dict:
    _need(set(data) == {"kind", "cells"})
    cells = data["cells"]
    size = rules["patch"]["w"] * rules["patch"]["h"]
    _need(isinstance(cells, str) and re.fullmatch("[0-9a-f]{%d}" % size, cells) is not None and cells.strip("0") != "")
    return {"kind": "patch", "cells": cells}


def _clean_scheme(data: dict, rules: dict) -> dict:
    _need(set(data) == {"kind", "cells", "beams"})
    rule = rules["scheme"]
    w, h = rule["w"], rule["h"]
    _need(isinstance(data["cells"], list) and 0 < len(data["cells"]) <= rule["cells"])
    _need(isinstance(data["beams"], list) and len(data["beams"]) <= rule["beams"])
    cells, used = [], set()
    for raw in data["cells"]:
        c = _row(raw, 5)
        x, y = _whole(c[0], 0, w - 1), _whole(c[1], 0, h - 1)
        item, turn, setting = _whole(c[2], 1, 65535), _whole(c[3], -1, 7), _whole(c[4], -1, 0xFFFFFF)
        _need((x, y) not in used and str(item) in rule["items"])
        # Экран помнит свой текст в этих двух числах: чужих букв служба не раздаёт.
        _need(item != rule["screen"] or (turn == -1 and setting == -1))
        used.add((x, y))
        cells.append([x, y, item, turn, setting])
    beams = []
    for raw in data["beams"]:
        b = _row(raw, 5)
        beams.append([_whole(b[0], 0, w - 1), _whole(b[1], 0, h - 1), _whole(b[2], 0, w - 1),
                      _whole(b[3], 0, h - 1), _whole(b[4], 0, 7)])
    return {"kind": "scheme", "cells": cells, "beams": beams}


def _grid(value, size: int) -> bytes:
    _need(isinstance(value, str) and len(value) == (size + 2) // 3 * 4)
    try:
        out = base64.b64decode(value, validate=True)
    except (binascii.Error, ValueError):
        raise Refuse("bad") from None
    _need(len(out) == size)
    return out


def _clean_map(data: dict, rules: dict) -> dict:
    _need(set(data) == {"kind", "biome", "canvas", "seed", "village", "tiles", "fluid", "surface", "start", "buildings"})
    rule = rules["map"]
    w, h = rule["w"], rule["h"]
    _need(isinstance(data["biome"], str) and data["biome"] in rule["biomes"])
    _need(isinstance(data["canvas"], str) and data["canvas"] in rule["canvases"])
    tiles, fluid = _grid(data["tiles"], w * h), _grid(data["fluid"], w * h)
    known = {i for i, color in enumerate(rule["tiles"]) if color}
    _need(set(tiles) <= known and max(fluid) <= rule["fluid_max"])
    surface = [_whole(v, 0, h - 1) for v in _row(data["surface"], w)]
    start = data["start"]
    if start != []:
        start = [_whole(_row(start, 2)[0], 0, w - 1), _whole(start[1], 0, h - 1)]
    _need(isinstance(data["buildings"], list) and len(data["buildings"]) <= rule["buildings"])
    buildings, used = [], set()
    for raw in data["buildings"]:
        b = _row(raw, 5)
        x, y = _whole(b[0], 0, w - 1), _whole(b[1], 0, h - 1)
        _need((x, y) not in used and isinstance(b[2], str) and b[2] in rule["kinds"])
        setting = _whole(b[4], -1, 7)
        _need(setting == -1 or setting in rule["kinds"][b[2]])
        used.add((x, y))
        buildings.append([x, y, b[2], _whole(b[3], 0, 7), setting])
    return {"kind": "map", "biome": data["biome"], "canvas": data["canvas"], "seed": _whole(data["seed"], 0, 0xFFFFFFFF),
            "village": _whole(data["village"], -1, rule["village"]), "tiles": base64.b64encode(tiles).decode(),
            "fluid": base64.b64encode(fluid).decode(), "surface": surface, "start": start, "buildings": buildings}


CLEANERS = {"map": (_clean_map, MAP_LIMIT, MAP_RAW), "scheme": (_clean_scheme, SCHEME_LIMIT, SCHEME_RAW),
            "patch": (_clean_patch, PATCH_LIMIT, PATCH_LIMIT)}


def _no_constant(_name: str):
    raise ValueError("не число")


def unpack(blob: bytes, rules: dict) -> dict:
    """Копия из игры → проверенная запись. Всё незнакомое — отказ, а не молчаливая чистка."""
    _need(HEADER < len(blob) <= MAP_LIMIT and blob[:4] == MAGIC)
    version, size = struct.unpack("<II", blob[4:HEADER])
    if version != VERSION:
        raise Refuse("version")
    _need(0 < size <= MAP_RAW)
    packer = zlib.decompressobj(31)
    try:
        raw = packer.decompress(blob[HEADER:], size + 1)
        _need(len(raw) == size and packer.eof and not packer.unused_data)
        data = json.loads(raw.decode("utf-8"), parse_constant=_no_constant)
    except (zlib.error, ValueError, RecursionError):
        raise Refuse("bad") from None
    _need(isinstance(data, dict) and isinstance(data.get("kind"), str) and data["kind"] in CLEANERS)
    cleaner, limit, raw_limit = CLEANERS[data["kind"]]
    _need(len(blob) <= limit and size <= raw_limit)
    return cleaner(data, rules)


def pack(clean: dict) -> bytes:
    """Запись собирается заново из проверенных значений: байты игрока дальше не идут."""
    raw = json.dumps(clean, ensure_ascii=True, separators=(",", ":")).encode()
    packer = zlib.compressobj(9, zlib.DEFLATED, 31)
    return MAGIC + struct.pack("<II", VERSION, len(raw)) + packer.compress(raw) + packer.flush()


# ------------------------------------------------------------------ КАРТИНКИ

class Picture:
    def __init__(self, w: int, h: int, color: str):
        self.w, self.h = w, h
        self.dots = bytearray(bytes.fromhex(color) * (w * h))

    def dot(self, x: int, y: int, color: str) -> None:
        if 0 <= x < self.w and 0 <= y < self.h:
            at = (y * self.w + x) * 3
            self.dots[at:at + 3] = bytes.fromhex(color)

    def box(self, x: int, y: int, w: int, h: int, color: str) -> None:
        for dy in range(h):
            for dx in range(w):
                self.dot(x + dx, y + dy, color)

    def png(self) -> bytes:
        def chunk(name: bytes, body: bytes) -> bytes:
            return struct.pack(">I", len(body)) + name + body + struct.pack(">I", zlib.crc32(name + body))
        line = self.w * 3
        rows = b"".join(b"\0" + self.dots[y * line:(y + 1) * line] for y in range(self.h))
        return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", self.w, self.h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def _map_dot(cells: list, rule: dict) -> int:
    """Блок для точки: как FriendSharePanel._map_blocks — твёрдый, которого больше всего, иначе вода."""
    counts = collections.Counter(cells)
    counts.pop(rule["air"], None)
    wet = (rule["water"], rule["lava"])
    for group in ([t for t in counts if t not in wet], [t for t in counts if t in wet]):
        if group:
            return min(group, key=lambda t: (-counts[t], t))
    return rule["air"]


def picture(clean: dict, rules: dict, full: bool = False) -> bytes:
    """PNG работы. full — для проверяющего: карта клетка в точку, мелкую надпись видно."""
    if clean["kind"] == "patch":
        rule = rules["patch"]
        out = Picture(rule["w"], rule["h"], rule["cloth"])
        for i, digit in enumerate(clean["cells"]):
            if digit != "0":
                out.dot(i % rule["w"], i // rule["w"], rule["palette"][int(digit, 16)])
        return out.png()
    if clean["kind"] == "scheme":
        rule, cell = rules["scheme"], 6
        out = Picture(rule["w"] * cell, rule["h"] * cell, "25314a")
        for x in range(rule["w"]):
            out.box(x * cell, 0, 1, out.h, "465370")
        for y in range(rule["h"]):
            out.box(0, y * cell, out.w, 1, "465370")
        for x1, y1, x2, y2, _color in clean["beams"]:
            steps = max(1, math.ceil(math.hypot(x2 - x1, y2 - y1) * cell))
            for i in range(steps + 1):
                out.dot(int(x1 * cell + 3 + (x2 - x1) * cell * i / steps),
                        int(y1 * cell + 3 + (y2 - y1) * cell * i / steps), "ffdf93")
        for x, y, item, _turn, _setting in clean["cells"]:
            out.box(x * cell + 1, y * cell + 1, cell - 1, cell - 1, rule["items"][str(item)])
        return out.png()
    rule = rules["map"]
    step, w, h = (1 if full else 4), rule["w"], rule["h"]
    tiles = base64.b64decode(clean["tiles"])
    out = Picture(math.ceil(w / step), math.ceil(h / step), rule["sky"])
    for by in range(out.h):
        for bx in range(out.w):
            block = [t for y in range(by * step, min((by + 1) * step, h))
                     for t in tiles[y * w + bx * step:y * w + min((bx + 1) * step, w)]]
            tile = _map_dot(block, rule)
            if tile != rule["air"]:
                out.dot(bx, by, rule["tiles"][tile])
    for x, y, _kind, _turn, _setting in clean["buildings"]:
        out.dot(x // step, y // step, "ffc777")
    if clean["start"]:
        out.dot(clean["start"][0] // step, clean["start"][1] // step, "ffffff")
    return out.png()


# ------------------------------------------------------------------ ХРАНИЛИЩЕ

def read_code(text: str) -> str:
    """Код как набрали → восемь знаков или "": регистр, пробелы, дефисы, «МУР» — не важны."""
    if not isinstance(text, str) or len(text) > 40:
        return ""
    code = re.sub(r"[\s\-–—_.]", "", text.upper().translate(CYRILLIC))
    if len(code) == CODE_LEN + 3 and code[:3] in ("MUR", "MYP"):
        code = code[3:]
    return code if len(code) == CODE_LEN and all(c in ALPHABET for c in code) else ""


def show_code(code: str) -> str:
    return "MUR-%s-%s" % (code[:4], code[4:]) if code else ""


def _hash(key: str) -> str:
    return hashlib.sha256(key.encode()).hexdigest()


def _token(value) -> str:
    if not isinstance(value, str) or re.fullmatch("[0-9a-f]{32}", value) is None:
        raise Refuse("bad")
    return value


class Store:
    """Работы и коды в одном файле SQLite. Состояния: wait — ждёт человека, ok — код действует,
    held — на код пожаловались, no — нельзя, late — не успели проверить, stopped — отозвали."""

    def __init__(self, folder: Path, clock=time.time):
        folder.mkdir(parents=True, exist_ok=True, mode=0o700)
        self.path, self.clock, self.lock = folder / "codes.db", clock, threading.Lock()
        with self.open() as db:
            db.execute("""create table if not exists works(n integer primary key autoincrement, op text unique not null,
                key text not null, kind text not null, state text not null, code text unique, data blob, picture blob,
                until real not null, gives integer not null default 0, reason text not null default '')""")
            db.execute("create table if not exists gives(n integer, op text, primary key(n, op))")
        self.path.chmod(0o600)

    @contextlib.contextmanager
    def open(self):
        """Одна запись за раз и внутри процесса, и рядом с командой проверяющего."""
        with self.lock:
            db = sqlite3.connect(self.path, timeout=15, isolation_level=None)
            db.row_factory = sqlite3.Row
            try:
                db.execute("pragma secure_delete=on")
                db.execute("begin immediate")
                yield db
                db.execute("commit")
            except BaseException:
                if db.in_transaction:
                    db.execute("rollback")
                raise
            finally:
                db.close()

    def _tidy(self, db) -> None:
        now = self.clock()
        for row in db.execute("select n, state from works where until <= ?", (now,)).fetchall():
            if row["state"] == "wait":
                self._bury(db, row["n"], "late")
            else:
                db.execute("delete from works where n = ?", (row["n"],))
                db.execute("delete from gives where n = ?", (row["n"],))

    def _bury(self, db, n: int, state: str) -> None:
        """Работа стёрта, осталась отметка для отправителя: чем кончилось."""
        db.execute("update works set state = ?, code = null, data = null, picture = null, until = ? where n = ?",
                   (state, self.clock() + TOMB, n))
        db.execute("delete from gives where n = ?", (n,))

    @staticmethod
    def _answer(row) -> dict:
        out = {"state": "wait" if row["state"] == "held" else row["state"]}
        if row["state"] == "ok":
            out.update(code=show_code(row["code"]), until=int(row["until"]), left=max(0, GIVES - row["gives"]))
        return out

    def _own(self, db, op, key):
        row = db.execute("select * from works where op = ?", (_token(op),)).fetchone()
        if row is None or not hmac.compare_digest(row["key"], _hash(_token(key))):
            raise Refuse("gone", 404)
        return row

    def share(self, op, key, clean: dict, small: bytes) -> dict:
        op, key = _token(op), _token(key)
        with self.open() as db:
            self._tidy(db)
            if db.execute("select 1 from works where op = ?", (op,)).fetchone():
                return self._answer(self._own(db, op, key))
            if db.execute("select count(*) from works where state in ('wait', 'held')").fetchone()[0] >= QUEUE_MAX:
                raise Refuse("busy", 503)
            db.execute("insert into works(op, key, kind, state, data, picture, until) values(?, ?, ?, 'wait', ?, ?, ?)",
                       (op, _hash(key), clean["kind"], pack(clean), small, self.clock() + WAIT_MAX))
            return {"state": "wait"}

    def state(self, op, key) -> dict:
        with self.open() as db:
            self._tidy(db)
            return self._answer(self._own(db, op, key))

    def stop(self, op, key) -> dict:
        with self.open() as db:
            self._tidy(db)
            row = self._own(db, op, key)
            if row["state"] in ("wait", "ok", "held"):
                self._bury(db, row["n"], "stopped")
            return {"state": "stopped"}

    def _live(self, db, text):
        self._tidy(db)
        code = read_code(text)
        row = db.execute("select * from works where code = ? and state = 'ok'", (code,)).fetchone() if code else None
        if row is None:
            raise Refuse("gone", 404)
        return row

    def look(self, text) -> dict:
        with self.open() as db:
            row = self._live(db, text)
            if row["gives"] >= GIVES:
                raise Refuse("gone", 404)
            return {"kind": row["kind"], "until": int(row["until"]), "picture": base64.b64encode(row["picture"]).decode()}

    def take(self, text, op) -> bytes:
        op = _token(op)
        with self.open() as db:
            row = self._live(db, text)
            # Обрыв связи: тот же запрос ещё раз — та же копия, выдача не тратится.
            if not db.execute("select 1 from gives where n = ? and op = ?", (row["n"], op)).fetchone():
                if row["gives"] >= GIVES:
                    raise Refuse("gone", 404)
                db.execute("insert into gives values(?, ?)", (row["n"], op))
                db.execute("update works set gives = gives + 1 where n = ?", (row["n"],))
            return bytes(row["data"])

    def report(self, text, reason) -> dict:
        if reason not in REASONS:
            raise Refuse("bad")
        with self.open() as db:
            row = self._live(db, text)
            # Код молчит, пока человек не посмотрит ещё раз: лучше зря придержать, чем зря раздать.
            db.execute("update works set state = 'held', reason = ? where n = ?", (reason, row["n"]))
            return {"state": "held"}

    # Дальше — команды проверяющего, из сети их не зовут.

    def queue(self) -> list:
        with self.open() as db:
            self._tidy(db)
            return [dict(r) for r in db.execute("select n, kind, state, reason, until, data from works "
                                                "where state in ('wait', 'held') order by state, n")]

    def approve(self, n: int) -> str:
        with self.open() as db:
            self._tidy(db)
            row = db.execute("select * from works where n = ? and state in ('wait', 'held')", (n,)).fetchone()
            if row is None:
                raise Refuse("в очереди нет работы № %d" % n)
            if row["state"] == "held":
                db.execute("update works set state = 'ok', reason = '' where n = ?", (n,))
                return row["code"]
            while True:
                code = "".join(secrets.choice(ALPHABET) for _ in range(CODE_LEN))
                if not db.execute("select 1 from works where code = ?", (code,)).fetchone():
                    break
            db.execute("update works set state = 'ok', code = ?, until = ? where n = ?", (code, self.clock() + KEEP, n))
            return code

    def reject(self, n: int) -> None:
        with self.open() as db:
            self._tidy(db)
            if not db.execute("select 1 from works where n = ? and state in ('wait', 'held', 'ok')", (n,)).fetchone():
                raise Refuse("нет работы № %d" % n)
            self._bury(db, n, "no")

    def stats(self) -> dict:
        with self.open() as db:
            self._tidy(db)
            return dict(db.execute("select state, count(*) from works group by state").fetchall())


# ------------------------------------------------------------------ СЕТЬ

class Limits:
    """Счёт запросов с адреса — только в памяти, адрес хранится хэшем со случайной солью."""

    def __init__(self, clock=time.time):
        self.clock, self.salt, self.lock = clock, secrets.token_bytes(16), threading.Lock()
        self.seen: dict = {}

    def _times(self, what: str, address: str):
        name = (what, hashlib.sha256(self.salt + address.encode()).digest()[:12])
        if len(self.seen) > 20000:
            hour_ago = self.clock() - 3600
            self.seen = {k: v for k, v in self.seen.items() if v and v[-1] > hour_ago}
        times = self.seen.setdefault(name, collections.deque())
        while times and times[0] <= self.clock() - LIMITS[what][1]:
            times.popleft()
        return times

    def full(self, what: str, address: str) -> bool:
        with self.lock:
            return len(self._times(what, address)) >= LIMITS[what][0]

    def add(self, what: str, address: str) -> None:
        with self.lock:
            self._times(what, address).append(self.clock())


class Handler(BaseHTTPRequestHandler):
    server_version, sys_version = "glitch-codes", ""
    protocol_version = "HTTP/1.1"
    timeout = 20
    app: "App"

    def log_message(self, *_args) -> None:
        pass

    def _address(self) -> str:
        header = self.app.address_header
        # Последний адрес дописал наш прокси; прежние мог придумать сам клиент.
        named = self.headers.get(header, "").split(",")[-1].strip() if header else ""
        return named or self.client_address[0]

    def _send(self, status: int, body: bytes, kind: str) -> None:
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
        self.close_connection = True

    def do_POST(self) -> None:
        what = self.path[len("/v1/"):] if self.path.startswith("/v1/") else ""
        status = 200
        try:
            answer = self.app.answer(what, self._address(), self.headers, self.rfile)
        except Refuse as no:
            status, answer = no.http, {"error": no.word}
        except (TimeoutError, ConnectionError):
            self.close_connection = True
            return
        except Exception as error:  # noqa: BLE001 — служба не падает от одного запроса
            print("ошибка /%s: %s" % (what if what in LIMITS else "?", type(error).__name__), flush=True)
            status, answer = 500, {"error": "server"}
        if isinstance(answer, bytes):
            self._send(status, answer, "application/octet-stream")
        else:
            self._send(status, json.dumps(answer).encode(), "application/json")
        print("%s %d" % (what if what in LIMITS else "?", status), flush=True)


class App:
    def __init__(self, store: Store, rules: dict, address_header: str = "", limits: Limits | None = None):
        self.store, self.rules, self.address_header = store, rules, address_header
        self.limits = limits or Limits()
        # Карта распаковывается до 8 МиБ: разом разбираем немного.
        self.heavy = threading.BoundedSemaphore(2)

    def answer(self, what: str, address: str, headers, stream):
        if what not in LIMITS or what == "miss":
            raise Refuse("path", 404)
        try:
            size = int(headers.get("Content-Length", ""))
        except ValueError:
            raise Refuse("bad", 411) from None
        if size < 0 or size > (MAP_LIMIT if what == "share" else 1024):
            raise Refuse("big", 413)
        if self.limits.full(what, address) or (what in ("look", "take", "report") and self.limits.full("miss", address)):
            raise Refuse("slow", 429)
        self.limits.add(what, address)
        body = stream.read(size)
        if len(body) != size:
            raise Refuse("bad")
        if what == "share":
            op, key = _token(headers.get("X-Op")), _token(headers.get("X-Key"))
            with self.heavy:
                clean = unpack(body, self.rules)
                return self.store.share(op, key, clean, picture(clean, self.rules))
        try:
            ask = json.loads(body.decode("utf-8"))
        except (ValueError, RecursionError):
            raise Refuse("bad") from None
        _need(isinstance(ask, dict))
        if what == "state":
            return self.store.state(ask.get("op"), ask.get("key"))
        if what == "stop":
            return self.store.stop(ask.get("op"), ask.get("key"))
        try:
            if what == "look":
                return self.store.look(ask.get("code"))
            if what == "take":
                return self.store.take(ask.get("code"), ask.get("op"))
            return self.store.report(ask.get("code"), ask.get("reason"))
        except Refuse as no:
            if no.word == "gone":
                self.limits.add("miss", address)
            raise


def make_server(app: App, host: str, port: int) -> ThreadingHTTPServer:
    server = ThreadingHTTPServer((host, port), type("BoundHandler", (Handler,), {"app": app}))
    server.daemon_threads = True
    return server


# ------------------------------------------------------------------ ПРОВЕРЯЮЩЕМУ

KIND_NAMES = {"map": "карта", "scheme": "схема", "patch": "нашивка"}
REASON_NAMES = {"": "", "rude": "грубое", "personal": "личное", "scary": "страшное", "other": "другое"}


def review_page(rows: list, rules: dict) -> str:
    """Страница очереди: картинки внутри файла, наружу она не ходит."""
    out = ["<!doctype html><meta charset=utf-8><title>Код друга: очередь</title><style>body{font:18px sans-serif;"
           "background:#121722;color:#eee}img{image-rendering:pixelated;display:block;margin:8px 0 28px;max-width:100%%}</style>"
           "<h1>Код друга: ждут проверки — %d</h1>" % len(rows)]
    for row in rows:
        clean = unpack(row["data"], rules)
        image = base64.b64encode(picture(clean, rules, True)).decode()
        width = {"map": 1280, "scheme": 750, "patch": 320}[row["kind"]]
        why = " · жалоба: " + REASON_NAMES.get(row["reason"], row["reason"]) if row["state"] == "held" else ""
        out.append("<h2>№ %d · %s%s</h2><img width=%d src='data:image/png;base64,%s'>"
                   % (row["n"], KIND_NAMES[row["kind"]], html.escape(why), width, image))
    return "\n".join(out)


def main(argv: list | None = None) -> int:
    parser = argparse.ArgumentParser(description="Код друга: коды для карты, схемы и нашивки")
    todo = parser.add_subparsers(dest="todo", required=True)
    for name in ("serve", "queue", "approve", "reject", "stats"):
        sub = todo.add_parser(name)
        sub.add_argument("--data", type=Path, required=True, help="папка базы")
        if name == "serve":
            sub.add_argument("--host", default="127.0.0.1")
            sub.add_argument("--port", type=int, default=8787)
            sub.add_argument("--address-header", default="", help="где прокси пишет адрес игрока, например X-Forwarded-For")
        elif name == "queue":
            sub.add_argument("--html", type=Path, help="записать страницу с картинками")
        elif name != "stats":
            sub.add_argument("n", type=int, help="номер работы из очереди")
    args = parser.parse_args(argv)
    store = Store(args.data.expanduser())
    try:
        if args.todo == "serve":
            server = make_server(App(store, load_rules(), args.address_header), args.host, args.port)
            print("Код друга: слушаю %s:%d" % server.server_address[:2], flush=True)
            with contextlib.suppress(KeyboardInterrupt):
                server.serve_forever()
        elif args.todo == "queue":
            rows = store.queue()
            for row in rows:
                left = max(0, int((row["until"] - time.time()) / 3600))
                why = "жалоба: " + REASON_NAMES.get(row["reason"], row["reason"]) if row["state"] == "held" else "новая"
                print("№ %d · %s · %s · осталось %d ч" % (row["n"], KIND_NAMES[row["kind"]], why, left))
            if not rows:
                print("Очередь пуста.")
            if args.html:
                args.html.write_text(review_page(rows, load_rules()), encoding="utf-8")
                print("Картинки: %s" % args.html)
        elif args.todo == "approve":
            print("№ %d можно: %s" % (args.n, show_code(store.approve(args.n))))
        elif args.todo == "reject":
            store.reject(args.n)
            print("№ %d нельзя: работа стёрта." % args.n)
        else:
            print(json.dumps(store.stats(), ensure_ascii=False))
    except Refuse as no:
        print("Не вышло: %s" % no.word, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
