#!/usr/bin/env python3
"""Каталог строк игры для перевода (docs/adr/0013-localization.md).

Русский — исходный язык: строки лежат в коде как есть, перевод — в i18n/<язык>.po. Этот
инструмент читает scripts/**/*.gd и собирает каждую строку, которую видит игрок, а из файлов
наших миров worlds/*.json — их текст для игрока (WORLD_FIELDS; вид table):

    tr          строка идёт через перевод: tr(), tr_n(), atr(), Tr.s(), Tr.f(), Tr.n()
    sink        строку переводит функция, в которую её отдали целиком (Game.notify, p.tell)
    control     надпись узла: X.text = "…" — движок переводит её сам
    table       таблица-константа с пометкой «# i18n: таблица»: переводит функция, которая её отдаёт
    bare        до строки ещё не дошли: в английской игре она останется русской; в каталог
                она попадёт, когда её обернут (tools/i18n/wrap.py)
    skip        не для игрока: журнал, ключ сохранения, пометка «# i18n: нет»

Команды:

    python3 tools/i18n/extract.py                 сводка: сколько строк и в каком они виде
    python3 tools/i18n/extract.py --check         проверка для CI (см. ниже)
    python3 tools/i18n/extract.py --update        дописать в i18n/*.po новые строки, убрать ушедшие
    python3 tools/i18n/extract.py --baseline      записать tools/i18n/baseline.json — сколько строк bare в каждом файле
    python3 tools/i18n/extract.py --pot ФАЙЛ      шаблон каталога (POT) для инструментов переводчика
    python3 tools/i18n/extract.py --merge ФАЙЛ    вписать в i18n/<язык>.po переводы из JSON {строка: перевод}

--check красит шаг, когда:
  * в файле стало больше строк bare, чем записано в tools/i18n/baseline.json (новая строка мимо перевода);
  * в переводе не те подстановки (%s, %d, {имя}), что в исходной строке, или потерян пробел
    с краю («Сеть: » склеивают с причиной);
  * у языка, помеченного готовым в i18n/languages.json, есть непереведённые строки — или
    в игре ещё остались строки мимо перевода: такой язык готовым не назвать;
  * регистр переведённого текста меняют String.to_upper() или to_lower() — tr(…).to_lower(),
    «первая буква заглавная» через substr(0, 1).to_upper(): по-турецки так выходит «işık»
    вместо «ışık» и «ISTEK» вместо «İSTEK». Нужно Tr.lower(), Tr.upper(), Tr.cap();
  * строку, которую прочтёт и гость (p.tell, _notify, team_notify…), собрали tr() или Tr.f() у
    хозяина мира: гость на другом языке прочтёт её по-хозяйски. Нужно Tr.pack() и Tr.word().

Пометки в коде (комментарий в той же строке или строкой выше оператора):
    # i18n: нет        строка не для игрока
    # i18n: таблица    константа, которую переводит отдающая её функция
    # i18n: регистр    to_upper()/to_lower() здесь нарочно (не показанный текст)
    # i18n: своему     строку видит только свой герой: гостю она не уходит, перевести можно сразу
    # TRANSLATORS: …   пояснение переводчику — уходит в каталог
Пометки файла (в любом его комментарии; имя функции и место аргумента с нуля):
    # i18n: надписи _button _field_row:1     функция кладёт аргумент в надпись узла — переведёт движок
    # i18n: таблицы _add_item_def:1          функция собирает таблицу — переведёт тот, кто таблицу отдаёт

Нужен только Python 3.9+ без сторонних модулей.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = "scripts"
I18N = "i18n"
BASELINE = "tools/i18n/baseline.json"   # рядом с инструментом: в папке i18n/ — только то, что читает игра
LANGUAGES = "i18n/languages.json"

WORLDS = "worlds"
# Текст файла мира, который видит игрок: путь к полю, «*» — каждый элемент списка или каждое
# значение словаря. Переводит тот, кто показывает (WorldPack.shown, KeeperRules.fill): файл мира
# сервер шлёт клиенту как есть, и каждый читает его на своём языке. Чужой файл мира, строк
# которого в каталоге нет, остаётся как написан. Мимо каталога: описание и автор (в игре не
# показываются), ленты пультов и ключи нашивок (слова-команды), просьба к модели (prompt),
# названия областей соседа (их читает только он).
WORLD_FIELDS = (
    "title",
    "blocks.*.name",
    "cards.*.name",
    "structures.*.name",
    "keeper.name",
    "keeper.phrases.*.*",
    "lore.intro.*",
    "lore.chapters.*.title",
    "lore.chapters.*.text",
    "npcs.*.name",
    "npcs.*.role",
    "npcs.*.hello",
    "npcs.*.thanks",
)

CYRILLIC = re.compile(r"[А-Яа-яЁё]")
# Файлы, где русские строки — данные, а не текст для игрока.
SKIP_FILES = {
    "scripts/core/chat_filter.gd",   # списки слов фильтра чата
    "scripts/core/data_move.gd",     # переезд папки данных: журнал и записки взрослому, до загрузки перевода
    "scripts/core/playtest_log.gd",  # протокол живого прогона (#318): файл читает взрослый
    "scripts/core/play_diary.gd",    # дневник прогона (#1479): строки записи для взрослого
    "scripts/net/server_diary.gd",   # дневник сессий сервера (#1481): журнал и файл — владельцу
    "scripts/world/keeper_head.gd",  # голова соседа: просьба модели, ответ ей и отчёт файла мира — модели и взрослому
    "scripts/world/pack_report.gd",  # справка и проверка файла мира (--pack-reference, --pack-check): автору и модели
    "scripts/world/world_pack.gd",   # разбор файла мира: ошибки и предупреждения — автору файла и в журнал сервера
}
# Вызовы, в которых строка идёт через перевод: имя → место строки среди аргументов.
# Tr.pack и Tr.word — строка для другого (этап Л3б): шаблон и слово переводит получатель (Tr.shown).
TR_CALLS = {"tr": 0, "atr": 0, "Tr.s": 0, "Tr.f": 0, "TranslationServer.translate": 0, "Tr.pack": 0, "Tr.word": 0}
PLURAL_CALLS = {"tr_n": (0, 1), "atr_n": (0, 1)}
FORMS_CALLS = {"Tr.n": 1, "Lore._plural": 1, "_plural": 1, "Tr.plural": 1}
# Где в вызове стоит контекст (msgctxt), если он есть.
CONTEXT_ARG = {"tr": 1, "atr": 1, "Tr.s": 1, "Tr.f": 2, "TranslationServer.translate": 1, "tr_n": 3, "atr_n": 3, "Tr.pack": 2}
# Функции, которые сами переводят строку, отданную им целиком: имя → место аргумента.
# p.tell(…) и p._notify(…) героя, _tell_owner(…) построек и NetCoop.team_notify(…) доносят её
# до Game.notify — у своего героя или у клиента, которому строку шлёт хост (событие NOTIFY
# клиент показывает тем же Game.notify): целая строка переводится там, где её покажут.
SINK_CALLS = {"Game.notify": 0, "tell": 0, "_tell_owner": 0, "_notify": 0, "team_notify": 0}
# Вызовы журнала: их строки не для игрока.
LOG_CALLS = {"print", "prints", "print_rich", "printerr", "print_debug", "push_error", "push_warning", "assert"}
# Свойства узлов, которые движок переводит сам.
CONTROL_PROPS = {"text", "tooltip_text", "placeholder_text"}
# Обёртки типа вокруг списка форм: Tr.n(n, PackedStringArray(["блок", "блока", "блоков"])).
TRANSPARENT_CALLS = {"PackedStringArray", "Array"}

# Пометка файла: функции, которые кладут строку-аргумент в надпись узла, — движок переведёт
# её сам. «# i18n: надписи _button make_label _field_row:1» — имя и место аргумента (с нуля).
MARK_LABELS = re.compile(r"#\s*i18n:\s*надписи\s+(.+)$")
# Пометка файла: функции, которые собирают таблицу из своих аргументов, — строку переведёт
# тот, кто таблицу отдаёт. «# i18n: таблицы _add_item_def:1» — имя и место аргумента (с нуля).
# Таблица в сотню вызовов размечена одной строкой, и новая запись в ней — уже в каталоге.
MARK_TABLES = re.compile(r"#\s*i18n:\s*таблицы\s+(.+)$")
MARK_NO = re.compile(r"#\s*i18n:\s*нет\b")
MARK_TABLE = re.compile(r"#\s*i18n:\s*таблица\b")
MARK_NOTE = re.compile(r"#\s*TRANSLATORS:\s*(.+)$")

PLACEHOLDER = re.compile(r"%(?:[-+ 0]*\d*(?:\.\d+)?[sdfcxXv]|%)|\{[A-Za-zА-Яа-яЁё_][A-Za-zА-Яа-яЁё_0-9]*\}")


# ------------------------------------------------------------------ РАЗБОР GDSCRIPT

@dataclass
class Token:
    kind: str            # "str", "name", "op", "nl"
    text: str            # значение строки (уже без кавычек и экранирования), имя или знак
    line: int
    raw: bool = False    # r"…", &"…", ^"…": такие строки не переводят
    start: int = 0       # место в исходном тексте: первый знак…
    end: int = 0         # …и первый знак после (у строки — вместе с кавычками)


@dataclass
class Found:
    """Одна русская строка в коде."""

    path: str
    line: int
    text: str
    status: str
    context: str = ""
    plural: str = ""
    note: str = ""


ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"', "'": "'", "a": "\a", "b": "\b", "f": "\f", "v": "\v", "0": "\0"}


def unescape(body: str) -> str:
    """Тело строки GDScript → текст, как его увидит игра."""
    out = []
    index = 0
    while index < len(body):
        char = body[index]
        if char != "\\" or index + 1 >= len(body):
            out.append(char)
            index += 1
            continue
        nxt = body[index + 1]
        if nxt == "\n":                      # перенос строки внутри литерала
            index += 2
        elif nxt == "u" and index + 6 <= len(body):
            out.append(chr(int(body[index + 2:index + 6], 16)))
            index += 6
        elif nxt == "U" and index + 8 <= len(body):
            out.append(chr(int(body[index + 2:index + 8], 16)))
            index += 8
        else:
            out.append(ESCAPES.get(nxt, nxt))
            index += 2
    return "".join(out)


def tokenize(source: str) -> tuple[list[Token], dict[int, str]]:
    """Код → знаки и комментарии по строкам. Строки-литералы уже разэкранированы."""
    tokens: list[Token] = []
    comments: dict[int, str] = {}
    index = 0
    line = 1
    length = len(source)
    name_re = re.compile(r"[A-Za-z_][A-Za-z_0-9]*(?:\.[A-Za-z_][A-Za-z_0-9]*)*")
    while index < length:
        char = source[index]
        if char == "\n":
            tokens.append(Token("nl", "\n", line, False, index, index + 1))
            line += 1
            index += 1
        elif char in " \t\r":
            index += 1
        elif char == "\\" and index + 1 < length and source[index + 1] == "\n":
            line += 1                        # оператор продолжается на следующей строке
            index += 2
        elif char == "#":
            end = source.find("\n", index)
            end = length if end < 0 else end
            comments[line] = (comments.get(line, "") + " " + source[index:end]).strip()
            index = end
        elif char in "\"'":
            raw = bool(tokens) and tokens[-1].kind == "op" and tokens[-1].text in "&^" and tokens[-1].line == line
            if tokens and tokens[-1].kind == "name" and tokens[-1].text == "r" and source[index - 1] == "r":
                tokens.pop()
                raw = True
            triple = source.startswith(char * 3, index)
            closer = char * 3 if triple else char
            start_line = line
            cursor = index + len(closer)
            body_start = cursor
            while cursor < length and not source.startswith(closer, cursor):
                if source[cursor] == "\\" and cursor + 1 < length:
                    if source[cursor + 1] == "\n":
                        line += 1
                    cursor += 2
                    continue
                if source[cursor] == "\n":
                    line += 1                # перенос бывает и в обычной строке: "первая⏎вторая"
                cursor += 1
            body = source[body_start:cursor]
            tokens.append(Token("str", body if raw else unescape(body), start_line, raw, index, cursor + len(closer)))
            index = cursor + len(closer)
        else:
            match = name_re.match(source, index)
            if match:
                tokens.append(Token("name", match.group(0), line, False, index, match.end()))
                index = match.end()
            else:
                tokens.append(Token("op", char, line, False, index, index + 1))
                index += 1
    return _join_literals(tokens), comments


# Знаки, которые связывают сильнее «+»: в "а: " + ", ".join(x) и "а " + "б %d" % n вторая
# строка — уже часть другого выражения, а не продолжение первой.
TIGHTER_THAN_PLUS = set(".%[*/")


def _join_literals(tokens: list[Token]) -> list[Token]:
    """«Строка» + «строка» — одна строка: так в коде переносят длинный текст."""

    def skip_newlines(at: int) -> int:
        while at < len(tokens) and tokens[at].kind == "nl":
            at += 1
        return at

    def tighter(at: int) -> bool:
        return at < len(tokens) and tokens[at].kind == "op" and tokens[at].text in TIGHTER_THAN_PLUS

    out: list[Token] = []
    index = 0
    while index < len(tokens):
        token = tokens[index]
        if token.kind == "str" and not token.raw:
            text = token.text
            end = token.end
            cursor = index + 1
            # fmt % "а" + "б": первая строка — аргумент подстановки, склеивать её нельзя.
            alone = bool(out) and out[-1].kind == "op" and out[-1].text in "%*/"
            while not alone:
                probe = skip_newlines(cursor)
                if not (probe < len(tokens) and tokens[probe].kind == "op" and tokens[probe].text == "+"):
                    break
                probe = skip_newlines(probe + 1)
                if not (probe < len(tokens) and tokens[probe].kind == "str" and not tokens[probe].raw):
                    break
                if tighter(skip_newlines(probe + 1)):
                    break
                text += tokens[probe].text
                end = tokens[probe].end
                cursor = probe + 1
            out.append(Token("str", text, token.line, False, token.start, end))
            index = cursor
            continue
        out.append(token)
        index += 1
    return out


def _is_assign(tokens: list[Token], at: int) -> bool:
    """Знак «=» в позиции at — присваивание, а не ==, !=, <=, >=, += и подобные."""
    if tokens[at].kind != "op" or tokens[at].text != "=":
        return False
    before = tokens[at - 1] if at > 0 else None
    after = tokens[at + 1] if at + 1 < len(tokens) else None
    if after is not None and after.kind == "op" and after.text == "=":
        return False
    if before is not None and before.kind == "op" and before.text in "=!<>+-*/%&|^:":
        return False
    return True


@dataclass
class Hit:
    """Русская строка в потоке знаков: где стоит и как идёт к игроку."""

    at: int                  # место в списке знаков
    token: Token
    status: str              # tr, sink, control, table, bare, skip, forms
    context: str = ""
    plural: str = ""
    note: str = ""
    stack: list = field(default_factory=list)   # открытые скобки: [знак, имя вызова, номер аргумента]


def walk(path: str, source: str) -> tuple[list[Token], list[Hit]]:
    """Знаки файла и все его русские строки (инструменты поверх каталога: extract, wrap)."""
    tokens, comments = tokenize(source)
    if path in SKIP_FILES:
        return tokens, []
    labels: dict[str, int] = {}
    tables: dict[str, int] = {}
    for text in comments.values():
        for pattern, places in ((MARK_LABELS, labels), (MARK_TABLES, tables)):
            match = pattern.search(text)
            if match:
                for part in match.group(1).split():
                    name, _, place = part.partition(":")
                    places[name] = int(place) if place.isdigit() else 0
    hits: list[Hit] = []
    stack: list[list] = []
    statement_mark = ""      # «нет» или «таблица» для оператора, который сейчас идёт
    statement_note = ""
    statement_start = True
    pending_mark = ""
    pending_note = ""
    seen_lines: set[int] = set()

    def marks_of(line: int) -> tuple[str, str]:
        text = comments.get(line, "")
        mark = "нет" if MARK_NO.search(text) else ("таблица" if MARK_TABLE.search(text) else "")
        note = MARK_NOTE.search(text)
        return mark, (note.group(1).strip() if note else "")

    for at, token in enumerate(tokens):
        if token.kind == "nl":
            # Комментарий на своей строке относится к оператору ниже.
            if token.line not in seen_lines:
                mark, note = marks_of(token.line)
                if mark or note:
                    pending_mark = mark or pending_mark
                    pending_note = note or pending_note
            if not stack:
                statement_start = True
                statement_mark = ""
                statement_note = ""
            continue
        seen_lines.add(token.line)
        if statement_start:
            statement_start = False
            statement_mark, statement_note = pending_mark, pending_note
            pending_mark, pending_note = "", ""
        if token.kind == "op":
            if token.text in "([{":
                callee = ""
                if token.text == "(" and at > 0 and tokens[at - 1].kind == "name":
                    callee = tokens[at - 1].text
                stack.append([token.text, callee, 0])
            elif token.text in ")]}":
                if stack:
                    stack.pop()
            elif token.text == "," and stack:
                stack[-1][2] += 1
            continue
        if token.kind != "str" or token.raw or not CYRILLIC.search(token.text):
            continue
        line_mark, line_note = marks_of(token.line)
        mark = line_mark or statement_mark
        note = line_note or statement_note
        status, context, plural = _classify(tokens, at, stack, labels, tables)
        if status == "context":
            continue
        if status == "log" or mark == "нет":
            status = "skip"
        elif status == "bare" and mark == "таблица":
            status = "table"
        hits.append(Hit(at, token, status, context, plural, note, [list(level) for level in stack]))
    return tokens, hits


def scan_file(path: str, source: str) -> list[Found]:
    """Все русские строки файла с тем, как они идут к игроку."""
    _, hits = walk(path, source)
    found = [Found(path, hit.token.line, hit.token.text, hit.status, hit.context, hit.plural, hit.note) for hit in hits]
    return _join_plural_forms(found)


def _classify(tokens: list[Token], at: int, stack: list[list], labels: dict[str, int] | None = None,
              tables: dict[str, int] | None = None) -> tuple[str, str, str]:
    """Как строка tokens[at] идёт к игроку: (вид, контекст, форма множественного числа)."""
    labels = labels or {}
    tables = tables or {}
    # Ближайший вызов с именем и то, каким по счёту аргументом в нём стоит строка.
    depth_inside = 0
    for level in range(len(stack) - 1, -1, -1):
        bracket, callee, arg = stack[level]
        if bracket != "(" or not callee or callee in TRANSPARENT_CALLS:
            depth_inside += 1
            continue
        short = callee.split(".")[-1]
        name = callee if callee in TR_CALLS or callee in PLURAL_CALLS or callee in FORMS_CALLS or callee in SINK_CALLS else short
        if short in LOG_CALLS and "." not in callee:
            return "log", "", ""
        if name in TR_CALLS or callee.endswith(".tr") or callee.endswith(".atr"):
            key = name if name in TR_CALLS else short
            if arg == TR_CALLS.get(key, 0) and depth_inside == 0:
                return "tr", _context_of(tokens, at, key), ""
            if arg == CONTEXT_ARG.get(key, -1) and depth_inside == 0:
                return "context", "", ""
            return "bare", "", ""
        if name in PLURAL_CALLS or short in PLURAL_CALLS:
            key = name if name in PLURAL_CALLS else short
            one, many = PLURAL_CALLS[key]
            if depth_inside == 0 and arg == one:
                return "tr", _context_of(tokens, at, key), _next_string(tokens, at)
            if depth_inside == 0 and arg in (many, CONTEXT_ARG.get(key, -1)):
                return "context", "", ""
            return "bare", "", ""
        if name in FORMS_CALLS or short in FORMS_CALLS:
            key = name if name in FORMS_CALLS else short
            if arg == FORMS_CALLS[key]:
                return "forms", "", ""
            return "bare", "", ""
        if name in SINK_CALLS:
            whole = depth_inside == 0 and arg == SINK_CALLS[name] and _whole_argument(tokens, at)
            return ("sink" if whole else "bare"), "", ""
        if short in labels and "." not in callee.replace("self.", ""):
            whole = depth_inside == 0 and arg == labels[short] and _whole_argument(tokens, at)
            return ("control" if whole else "bare"), "", ""
        if short in tables and "." not in callee.replace("self.", ""):
            whole = depth_inside == 0 and arg == tables[short] and _whole_argument(tokens, at)
            return ("table" if whole else "bare"), "", ""
        break
    # Надпись узла: <что-то>.text = "…" — и больше ничего в правой части.
    if at >= 2 and _is_assign(tokens, at - 1) and tokens[at - 2].kind == "name":
        prop = tokens[at - 2].text.split(".")[-1]
        dotted = "." in tokens[at - 2].text
        after = tokens[at + 1] if at + 1 < len(tokens) else None
        if dotted and prop in CONTROL_PROPS and (after is None or after.kind == "nl"):
            return "control", "", ""
    return "bare", "", ""


def _whole_argument(tokens: list[Token], at: int) -> bool:
    """Строка — весь аргумент вызова: до неё «(» или «,», после — «,» или «)»."""
    left = at - 1
    while left >= 0 and tokens[left].kind == "nl":      # аргумент с новой строки: f(a,⏎"…")
        left -= 1
    right = at + 1
    while right < len(tokens) and tokens[right].kind == "nl":
        right += 1
    before = tokens[left] if left >= 0 else None
    after = tokens[right] if right < len(tokens) else None
    ok_before = before is not None and before.kind == "op" and before.text in "(,"
    ok_after = after is not None and after.kind == "op" and after.text in ",)"
    return ok_before and ok_after


def _next_string(tokens: list[Token], at: int) -> str:
    """Следующая строка-аргумент того же вызова (форма множественного числа tr_n)."""
    depth = 0
    for token in tokens[at + 1:]:
        if token.kind == "op" and token.text in "([{":
            depth += 1
        elif token.kind == "op" and token.text in ")]}":
            if depth == 0:
                return ""
            depth -= 1
        elif token.kind == "str" and depth == 0:
            return token.text
    return ""


def _context_of(tokens: list[Token], at: int, key: str) -> str:
    """Контекст (msgctxt) вызова перевода: строка на месте CONTEXT_ARG, если она там есть."""
    want = CONTEXT_ARG.get(key, -1)
    if want < 0:
        return ""
    depth = 0
    arg = TR_CALLS.get(key, PLURAL_CALLS.get(key, (0, 1))[0] if key in PLURAL_CALLS else 0)
    last_string = None
    for token in tokens[at + 1:]:
        if token.kind == "op" and token.text in "([{":
            depth += 1
        elif token.kind == "op" and token.text in ")]}":
            if depth == 0:
                break
            depth -= 1
        elif token.kind == "op" and token.text == "," and depth == 0:
            arg += 1
        elif token.kind == "str" and depth == 0 and arg == want:
            last_string = token.text
    return last_string or ""


def _join_plural_forms(found: list[Found]) -> list[Found]:
    """Три формы слова из Tr.n(n, ["блок", "блока", "блоков"]) — одна запись каталога."""
    out: list[Found] = []
    run: list[Found] = []

    def flush() -> None:
        if not run:
            return
        first = run[0]
        out.append(Found(first.path, first.line, first.text, "tr", "", run[-1].text if len(run) > 1 else "", first.note))
        run.clear()

    for item in found:
        if item.status == "forms":
            if run and (item.line - run[-1].line > 1 or len(run) >= 3):
                flush()
            run.append(item)
        else:
            flush()
            out.append(item)
    flush()
    return out


def _world_values(node, parts: list[str]) -> list[str]:
    """Строки файла мира по пути parts («*» — все элементы списка или значения словаря)."""
    if not parts:
        return [node] if isinstance(node, str) else []
    head, rest = parts[0], parts[1:]
    if head == "*":
        children = node if isinstance(node, list) else list(node.values()) if isinstance(node, dict) else []
    else:
        children = [node[head]] if isinstance(node, dict) and head in node else []
    out: list[str] = []
    for child in children:
        out.extend(_world_values(child, rest))
    return out


def scan_world(path: str, source: str) -> list[Found]:
    """Текст файла мира для игрока (WORLD_FIELDS) — записи вида table. Строка — как её увидит игра:
    без пробелов по краям (WorldPack._str). Файл, который не разобрать, — пусто: его проверяет
    сама игра (--pack-check)."""
    try:
        data = json.loads(source)
    except ValueError:
        return []
    found: list[Found] = []
    seen: set[str] = set()
    for field_path in WORLD_FIELDS:
        for value in _world_values(data, field_path.split(".")):
            text = value.strip()
            if text in seen or not CYRILLIC.search(text):
                continue
            seen.add(text)
            found.append(Found(path, source.count("\n", 0, max(source.find(json.dumps(value, ensure_ascii=False)), 0)) + 1,
                               text, "table"))
    return found


def scan_project(root: Path) -> list[Found]:
    found: list[Found] = []
    for path in sorted((root / SCRIPTS).rglob("*.gd")):
        relative = path.relative_to(root).as_posix()
        found.extend(scan_file(relative, path.read_text(encoding="utf-8").replace("\r\n", "\n")))
    for path in sorted((root / WORLDS).glob("*.json")):
        relative = path.relative_to(root).as_posix()
        found.extend(scan_world(relative, path.read_text(encoding="utf-8").replace("\r\n", "\n")))
    return found


# ------------------------------------------------------------------ РЕГИСТР БУКВ

# Регистр показанного текста меняют Tr.upper, Tr.lower и Tr.cap — по правилам языка игрока:
# у турецкого две пары «i» (i — İ, ı — I), а String.to_upper() и to_lower() знают одну (ADR-013, Л4г).
CASE_CALL = re.compile(r"\.to_(lower|upper)\(\)")
# Выражение перед to_lower() — переведённая строка: так начинается вызов перевода.
CASE_HEADS = ("tr(", "atr(", "Tr.s(", "Tr.f(", "Tr.n(", "Tr.shown(")
FIRST_LETTER = re.compile(r"\.(?:substr\(0,\s*1\)|left\(1\))\.to_upper\(\)")
CASE_MARK = "# i18n: регистр"
# Сам Tr: в нём to_upper() и to_lower() и живут.
CASE_OWNER = "scripts/core/tr.gd"


def _expression_start(line: str, end: int) -> int:
    """Начало выражения, которое кончается перед line[end]: имена через точку, вызовы
    со скобками и индексы — «Tr.s(DB.item_name(int(r[0])))»."""
    at = end - 1
    while at >= 0:
        if line[at] in ")]":
            close = line[at]
            opening = "(" if close == ")" else "["
            depth = 0
            while at >= 0:
                if line[at] == close:
                    depth += 1
                elif line[at] == opening:
                    depth -= 1
                    if depth == 0:
                        break
                at -= 1
            at -= 1
            continue
        if line[at].isalnum() or line[at] == "_":
            while at >= 0 and (line[at].isalnum() or line[at] == "_"):
                at -= 1
            if at >= 0 and line[at] == ".":
                at -= 1
                continue
        break
    return at + 1


def case_problems_in(path: str, source: str) -> list[str]:
    """Где файл меняет регистр переведённого текста мимо Tr.upper, Tr.lower, Tr.cap."""
    if path == CASE_OWNER:
        return []
    problems: list[str] = []
    for number, line in enumerate(source.split("\n"), 1):
        if CASE_MARK in line or line.lstrip().startswith("#"):
            continue
        if FIRST_LETTER.search(line):
            problems.append(f"{path}:{number}: первая буква заглавная — Tr.cap(…), не substr(0, 1).to_upper()")
        for match in CASE_CALL.finditer(line):
            expression = line[_expression_start(line, match.start()):match.start()]
            if expression.startswith(CASE_HEADS):
                kind = match.group(1)
                problems.append(f"{path}:{number}: {expression}.to_{kind}() — регистр по правилам языка: Tr.{kind}(…)")
    return problems


def case_problems(root: Path) -> list[str]:
    problems: list[str] = []
    for path in sorted((root / SCRIPTS).rglob("*.gd")):
        relative = path.relative_to(root).as_posix()
        problems.extend(case_problems_in(relative, path.read_text(encoding="utf-8").replace("\r\n", "\n")))
    return problems


# ------------------------------------------------------------------ СТРОКА ДЛЯ ГОСТЯ

# Сюда отдают строку, которую прочтёт и гость: герою клиента её шлёт хост, а переводит гость (Tr.shown).
GUEST_SINKS = {"tell", "tell_others", "tell_peer", "_tell_owner", "_notify", "team_notify", "_team_say", "answer"}
# Эти вызовы отдают строку уже на языке того, кто её собрал.
READY_CALLS = {"tr", "tr_n", "atr", "Tr.s", "Tr.f", "Tr.n", "Tr.shown", "Tr.cap", "Tr.lower", "Tr.upper"}
MARK_OWN = re.compile(r"#\s*i18n:\s*своему\b")


@dataclass
class Func:
    """Функция файла: её операторы и отдаёт ли она готовую (уже переведённую) строку."""

    path: str
    line: int
    name: str
    text: bool = False                                  # отдаёт строку или список строк
    body: list = field(default_factory=list)            # операторы: списки знаков без переносов
    ready: bool = False


def functions_of(path: str, source: str) -> tuple[list[Func], dict[int, str]]:
    """Функции верхнего уровня файла, разрезанные на операторы, и комментарии по строкам."""
    tokens, comments = tokenize(source)
    out: list[Func] = []
    statement: list[Token] = []
    depth = 0
    for token in tokens:
        if token.kind == "nl":
            if depth == 0:
                _close_statement(path, out, statement, source)
                statement = []
            continue
        if token.kind == "op":
            depth += (token.text in "([{") - (token.text in ")]}")
        statement.append(token)
    _close_statement(path, out, statement, source)
    for function in out:
        names: set[str] = set()
        for statement in function.body:
            _note_ready(statement, names, {})
            if statement[0].text == "return" and _is_ready(statement[1:], names, {}):
                function.ready = True
    return out, comments


def _close_statement(path: str, out: list[Func], statement: list[Token], source: str) -> None:
    if not statement:
        return
    names = [token.text for token in statement[:3]]
    top = statement[0].start == 0 or source[statement[0].start - 1] == "\n"
    if top:
        at = names.index("func") if "func" in names[:2] else -1
        if at >= 0 and len(statement) > at + 1:
            arrow = [token.text for token in statement[-7:]]
            text = ">" in arrow and bool({"String", "PackedStringArray", "Array"} & set(arrow))
            out.append(Func(path, statement[0].line, statement[at + 1].text, text))
        else:
            out.append(Func(path, statement[0].line, ""))   # константа или переменная файла: тела нет
        return
    if out:
        out[-1].body.append(statement)


def _is_ready(tokens: list[Token], names: set[str], makers: dict[str, Func]) -> str:
    """Чем строка уже переведена: имя вызова или переменной ("" — ничем)."""
    for at, token in enumerate(tokens):
        if token.kind != "name":
            continue
        call = at + 1 < len(tokens) and tokens[at + 1].kind == "op" and tokens[at + 1].text == "("
        if call and token.text in READY_CALLS:
            return token.text + "()"
        if call and token.text.rpartition(".")[2] in makers:
            maker = makers[token.text.rpartition(".")[2]]
            return f"{maker.name}() из {maker.path}:{maker.line}"
        if not call and token.text.partition(".")[0] in names:
            return token.text
    return ""


def _first_argument(tokens: list[Token], at: int) -> list[Token]:
    """Первый аргумент вызова, чья скобка стоит в позиции at."""
    out: list[Token] = []
    depth = 0
    for token in tokens[at:]:
        if token.kind == "op" and token.text in "([{":
            depth += 1
            if depth == 1:
                continue
        elif token.kind == "op" and token.text in ")]}":
            depth -= 1
            if depth == 0:
                break
        elif token.kind == "op" and token.text == "," and depth == 1:
            break
        out.append(token)
    return out


def _note_ready(statement: list[Token], names: set[str], makers: dict[str, Func]) -> None:
    """Переменная, в которую положили готовый перевод, — тоже готовая."""
    name, value = _assigned(statement)
    if name and _is_ready(value, names, makers):
        names.add(name)


def _assigned(statement: list[Token]) -> tuple[str, list[Token]]:
    """Имя переменной и что в неё кладут: «var x: T = …», «x = …», «x += …», «x.append(…)», «for x in …»."""
    if statement[0].text == "for" and len(statement) > 3:
        inside = next((index for index, token in enumerate(statement) if token.kind == "name" and token.text == "in"), 0)
        return (statement[1].text, statement[inside + 1:]) if inside else ("", [])
    at = 1 if statement[0].text == "var" else 0
    if len(statement) <= at + 1 or statement[at].kind != "name":
        return "", []
    name, _, method = statement[at].text.partition(".")
    if method == "append" and at == 0:
        return name, statement[2:]
    if method:
        return "", []
    # «var x = », «var x := », «var x: Array[int] = », «x += »; у «if x == y» второе слово — имя, не знак.
    for index in range(at + 1, min(at + 8, len(statement))):
        token = statement[index]
        if token.kind == "op" and token.text == "=":
            return name, statement[index + 1:]
        if not (token.text in ":+[]" if token.kind == "op" else at == 1):
            break
    return "", []


def guest_problems_in(functions: list[Func], comments: dict[int, str], makers: dict[str, Func]) -> list[str]:
    """Где в строку для гостя кладут уже переведённый текст: он прочтёт её на языке хозяина мира."""
    problems: list[str] = []
    for function in functions:
        ready: set[str] = set()
        for statement in function.body:
            _note_ready(statement, ready, makers)
            for at, token in enumerate(statement[:-1]):
                sink = token.text.rpartition(".")[2]
                if token.kind != "name" or sink not in GUEST_SINKS or statement[at + 1].text != "(":
                    continue
                if any(MARK_OWN.search(comments.get(line, "")) for line in range(statement[0].line - 1, statement[-1].line + 1)):
                    continue
                why = _is_ready(_first_argument(statement, at + 1), ready, makers)
                if why:
                    problems.append(f"{function.path}:{token.line}: {sink}(…) получает готовый перевод ({why}), а прочтёт его и гость "
                                    "на другом языке — Tr.pack и Tr.word (видит только свой герой — пометка «# i18n: своему»)")
    return problems


def guest_problems(root: Path) -> list[str]:
    files = []
    for path in sorted((root / SCRIPTS).rglob("*.gd")):
        relative = path.relative_to(root).as_posix()
        if relative not in SKIP_FILES:
            files.append(functions_of(relative, path.read_text(encoding="utf-8").replace("\r\n", "\n")))
    named: dict[str, list[Func]] = {}
    for functions, _ in files:
        for function in functions:
            named.setdefault(function.name, []).append(function)
    # Имя одно на весь проект — тогда по вызову видно, чья это функция.
    makers = {name: found[0] for name, found in named.items() if name and len(found) == 1 and found[0].text and found[0].ready}
    problems: list[str] = []
    for functions, comments in files:
        problems.extend(guest_problems_in(functions, comments, makers))
    return problems


# ------------------------------------------------------------------ КАТАЛОГ И PO

@dataclass
class Entry:
    msgid: str
    context: str = ""
    plural: str = ""
    msgstr: list[str] = field(default_factory=lambda: [""])
    notes: list[str] = field(default_factory=list)
    refs: list[str] = field(default_factory=list)
    flags: list[str] = field(default_factory=list)

    @property
    def key(self) -> tuple[str, str]:
        return (self.context, self.msgid)

    def translated(self) -> bool:
        return all(part != "" for part in self.msgstr)


def catalog_of(found: list[Found]) -> dict[tuple[str, str], Entry]:
    """Строки кода → записи каталога (одна на пару «контекст, строка»). В каталог идёт то, что
    уже идёт через перевод: строку вида bare переводчику давать рано — её не покажут."""
    catalog: dict[tuple[str, str], Entry] = {}
    for item in found:
        if item.status in ("skip", "bare"):
            continue
        key = (item.context, item.text)
        entry = catalog.get(key)
        if entry is None:
            entry = Entry(item.text, item.context)
            catalog[key] = entry
        if item.plural and not entry.plural:
            entry.plural = item.plural
        if item.note and item.note not in entry.notes:
            entry.notes.append(item.note)
        if item.path not in entry.refs:
            entry.refs.append(item.path)
    return catalog


def po_quote(text: str) -> str:
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t") + '"'


def po_unquote(text: str) -> str:
    return unescape(text.strip()[1:-1])


def po_field(name: str, text: str) -> list[str]:
    """Поле PO: длинный текст с переводами строк пишется по строке на кусок."""
    if "\n" not in text.rstrip("\n") or text == "":
        return [f"{name} {po_quote(text)}"]
    lines = [f'{name} ""']
    parts = text.split("\n")
    for index, part in enumerate(parts):
        tail = "\n" if index < len(parts) - 1 else ""
        if part or tail:
            lines.append(po_quote(part + tail))
    return lines


def write_po(path: Path, header: dict[str, str], entries: list[Entry]) -> None:
    out: list[str] = ['msgid ""', 'msgstr ""']
    for key, value in header.items():
        out.append(po_quote(f"{key}: {value}\n"))
    for entry in sorted(entries, key=lambda item: (item.refs[0] if item.refs else "", item.msgid, item.context)):
        out.append("")
        for note in entry.notes:
            out.append(f"#. {note}")
        for ref in entry.refs:
            out.append(f"#: {ref}")
        if entry.flags:
            out.append("#, " + ", ".join(entry.flags))
        if entry.context:
            out.extend(po_field("msgctxt", entry.context))
        out.extend(po_field("msgid", entry.msgid))
        if entry.plural:
            out.extend(po_field("msgid_plural", entry.plural))
            for index, part in enumerate(entry.msgstr):
                out.extend(po_field(f"msgstr[{index}]", part))
        else:
            out.extend(po_field("msgstr", entry.msgstr[0] if entry.msgstr else ""))
    path.write_text("\n".join(out) + "\n", encoding="utf-8", newline="\n")


def read_po(path: Path) -> tuple[dict[str, str], list[Entry]]:
    header: dict[str, str] = {}
    entries: list[Entry] = []
    current: dict = {}
    last = ""

    def flush() -> None:
        nonlocal current, last
        if "msgid" in current:
            if current["msgid"] == "" and not current.get("msgctxt"):
                for line in current.get("msgstr", {}).get(0, "").split("\n"):
                    if ":" in line:
                        name, value = line.split(":", 1)
                        header[name.strip()] = value.strip()
            else:
                parts = current.get("msgstr", {0: ""})
                entries.append(Entry(current["msgid"], current.get("msgctxt", ""), current.get("msgid_plural", ""),
                                     [parts[index] for index in sorted(parts)], current.get("notes", []),
                                     current.get("refs", []), current.get("flags", [])))
        current = {}
        last = ""

    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line:
            flush()
            continue
        if line.startswith("#."):
            current.setdefault("notes", []).append(line[2:].strip())
        elif line.startswith("#:"):
            current.setdefault("refs", []).extend(line[2:].split())
        elif line.startswith("#,"):
            current.setdefault("flags", []).extend(part.strip() for part in line[2:].split(",") if part.strip())
        elif line.startswith("#"):
            continue
        elif line.startswith('"'):
            if last.startswith("msgstr"):
                index = int(last[7:-1]) if last.endswith("]") else 0
                current["msgstr"][index] += po_unquote(line)
            elif last:
                current[last] += po_unquote(line)
        else:
            name, _, value = line.partition(" ")
            if name.startswith("msgstr"):
                index = int(name[7:-1]) if name.endswith("]") else 0
                current.setdefault("msgstr", {})[index] = po_unquote(value)
                last = name
            else:
                if name == "msgid" and "msgid" in current:
                    flush()
                current[name] = po_unquote(value)
                last = name
    flush()
    return header, entries


def placeholders(text: str) -> list[str]:
    """Подстановки строки по порядку: %s и %d — как есть, {имя} — по именам (порядок не важен)."""
    found = [match.group(0) for match in PLACEHOLDER.finditer(text) if match.group(0) != "%%"]
    positional = [item for item in found if item.startswith("%")]
    named = sorted(item for item in found if item.startswith("{"))
    return positional + named


def edges(text: str) -> tuple[str, str]:
    """Пробелы и переводы строк в начале и в конце: "Сеть: " склеивают с причиной, и без
    пробела в переводе слова слипнутся."""
    return text[:len(text) - len(text.lstrip())], text[len(text.rstrip()):]


def merge_translations(entries: list[Entry], incoming: dict) -> tuple[int, list[str]]:
    """Вписать переводы из словаря {строка: перевод} (у слова по числу перевод — список форм;
    строка с контекстом — «контекст\u0004строка»). Возвращает (сколько вписано, чего в каталоге нет)."""
    known = {entry.key: entry for entry in entries}
    done = 0
    unknown: list[str] = []
    for raw_key, value in incoming.items():
        context, _, msgid = raw_key.rpartition("\u0004")
        entry = known.get((context, msgid))
        if entry is None:
            unknown.append(raw_key)
            continue
        forms = [str(part) for part in value] if isinstance(value, list) else [str(value)]
        if entry.plural:
            entry.msgstr = (forms + [forms[-1]] * len(entry.msgstr))[:max(len(entry.msgstr), 1)]
        else:
            entry.msgstr = forms[:1]
        done += 1
    return done, unknown


def plural_count(header: dict[str, str]) -> int:
    match = re.search(r"nplurals\s*=\s*(\d+)", header.get("Plural-Forms", ""))
    return int(match.group(1)) if match else 2


def sync_po(header: dict[str, str], old: list[Entry], catalog: dict[tuple[str, str], Entry]) -> tuple[list[Entry], int, int]:
    """Перевод под нынешний код: (записи, сколько добавлено, сколько убрано)."""
    known = {entry.key: entry for entry in old}
    forms = plural_count(header)
    out: list[Entry] = []
    added = 0
    for key, fresh in catalog.items():
        entry = known.get(key)
        if entry is None:
            added += 1
            entry = Entry(fresh.msgid, fresh.context)
        entry.plural = fresh.plural
        entry.notes = list(fresh.notes)
        entry.refs = list(fresh.refs)
        want = forms if fresh.plural else 1
        entry.msgstr = (list(entry.msgstr) + [""] * want)[:want]
        out.append(entry)
    removed = sum(1 for key in known if key not in catalog)
    return out, added, removed


# ------------------------------------------------------------------ ПРОВЕРКИ

def bare_counts(found: list[Found]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for item in found:
        if item.status == "bare":
            counts[item.path] = counts.get(item.path, 0) + 1
    return dict(sorted(counts.items()))


def check_baseline(counts: dict[str, int], baseline: dict[str, int]) -> list[str]:
    """Файлы, где строк мимо перевода стало больше, чем записано."""
    problems = []
    for path, count in counts.items():
        allowed = int(baseline.get(path, 0))
        if count > allowed:
            problems.append(f"{path}: строк мимо перевода {count}, было {allowed} — оберни новые: "
                            f"python3 tools/i18n/wrap.py {path} --write (строка не для игрока — пометка «# i18n: нет»)")
    return problems


def check_po(language: str, header: dict[str, str], entries: list[Entry], catalog: dict[tuple[str, str], Entry]) -> tuple[list[str], int, int]:
    """Ошибки перевода, сколько строк без перевода и сколько лишних (которых в коде уже нет)."""
    problems: list[str] = []
    forms = plural_count(header)
    known = {entry.key: entry for entry in entries}
    missing = 0
    for key, fresh in catalog.items():
        entry = known.get(key)
        if entry is None or not entry.translated():
            missing += 1
            continue
        if fresh.plural and len(entry.msgstr) != forms:
            problems.append(f"{language}: у «{fresh.msgid}» форм {len(entry.msgstr)}, а языку нужно {forms}")
        sources = [fresh.msgid] + ([fresh.plural] if fresh.plural else [])
        wanted = placeholders(sources[-1])
        for part in entry.msgstr:
            if placeholders(part) != wanted and placeholders(part) != placeholders(sources[0]):
                problems.append(f"{language}: подстановки не сошлись: «{fresh.msgid}» → «{part}»")
            if edges(part) != edges(fresh.msgid):
                problems.append(f"{language}: пробелы по краям не сошлись: «{fresh.msgid}» → «{part}»")
    stale = sum(1 for key in known if key not in catalog)
    return problems, missing, stale


def load_json(path: Path, default):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return default


def languages_of(root: Path) -> dict[str, dict]:
    """Языки перевода: код → {name, ready}. Файл i18n/languages.json."""
    data = load_json(root / LANGUAGES, {})
    return {code: info for code, info in data.items() if isinstance(info, dict)}


# ------------------------------------------------------------------ КОМАНДЫ

def summary(found: list[Found]) -> str:
    counts: dict[str, int] = {}
    for item in found:
        counts[item.status] = counts.get(item.status, 0) + 1
    order = ["tr", "sink", "control", "table", "bare", "skip"]
    parts = [f"{name} {counts.get(name, 0)}" for name in order]
    total = sum(counts.get(name, 0) for name in order if name != "skip")
    covered = total - counts.get("bare", 0)
    share = 100.0 * covered / total if total else 100.0
    return f"строк для игрока {total}: " + ", ".join(parts) + f"; через перевод идут {covered} ({share:.1f} %)"


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Каталог строк игры для перевода (ADR-013).")
    parser.add_argument("--root", default=str(ROOT))
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--update", action="store_true")
    parser.add_argument("--baseline", action="store_true")
    parser.add_argument("--force", action="store_true", help="с --baseline: разрешить рост чисел")
    parser.add_argument("--pot", default="")
    parser.add_argument("--list", default="", help="показать строки вида: bare, tr, sink, control, table, skip")
    parser.add_argument("--file", default="", help="с --list: только этот файл")
    parser.add_argument("--merge", default="", help="вписать переводы из файла JSON {строка: перевод}")
    parser.add_argument("--lang", default="", help="с --merge: язык (если в languages.json он не один)")
    args = parser.parse_args(argv)
    root = Path(args.root)
    found = scan_project(root)
    catalog = catalog_of(found)
    counts = bare_counts(found)
    print("i18n: " + summary(found) + f"; в каталоге {len(catalog)}")

    if args.list:
        for item in found:
            if item.status == args.list and (not args.file or item.path == args.file):
                print(f"{item.path}:{item.line}: {item.text!r}")

    if args.pot:
        header = {"Project-Id-Version": "Мур-Глитч", "Language": "ru", "MIME-Version": "1.0",
                  "Content-Type": "text/plain; charset=UTF-8", "Content-Transfer-Encoding": "8bit"}
        write_po(Path(args.pot), header, list(catalog.values()))
        print(f"i18n: шаблон каталога — {args.pot}")

    if args.baseline:
        old = load_json(root / BASELINE, {})
        grown = check_baseline(counts, old) if old and not args.force else []
        if grown:
            print("i18n: базовые числа не записаны — строк мимо перевода стало больше:")
            for line in grown:
                print("  " + line)
            return 1
        (root / BASELINE).write_text(json.dumps(counts, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
        print(f"i18n: {BASELINE} — файлов {len(counts)}, строк мимо перевода {sum(counts.values())}")

    languages = languages_of(root)
    if args.update:
        for code in sorted(languages):
            path = root / I18N / f"{code}.po"
            header, old_entries = read_po(path) if path.exists() else ({}, [])
            header.setdefault("Project-Id-Version", "Мур-Глитч")
            header.setdefault("Language", code)
            header.setdefault("MIME-Version", "1.0")
            header.setdefault("Content-Type", "text/plain; charset=UTF-8")
            header.setdefault("Content-Transfer-Encoding", "8bit")
            header.setdefault("Plural-Forms", "nplurals=2; plural=(n != 1);")
            entries, added, removed = sync_po(header, old_entries, catalog)
            write_po(path, header, entries)
            done = sum(1 for entry in entries if entry.translated())
            print(f"i18n: {code}.po — записей {len(entries)}, переведено {done}, новых {added}, убрано {removed}")

    if args.merge:
        code = args.lang or (sorted(languages)[0] if len(languages) == 1 else "")
        path = root / I18N / f"{code}.po"
        if not code or not path.exists():
            print("i18n: --merge: назови язык флагом --lang (файл i18n/<язык>.po должен быть)")
            return 1
        header, entries = read_po(path)
        done, unknown = merge_translations(entries, json.loads(Path(args.merge).read_text(encoding="utf-8")))
        write_po(path, header, entries)
        print(f"i18n: {code}.po — вписано переводов {done}; в каталоге нет {len(unknown)}")
        for key in unknown[:20]:
            print(f"  нет в каталоге: {key!r}")

    if not args.check:
        return 0

    problems = check_baseline(counts, load_json(root / BASELINE, {}))
    case = case_problems(root)
    print(f"i18n: регистр показанного текста мимо Tr.upper, Tr.lower, Tr.cap — {len(case)}")
    problems.extend(case)
    guest = guest_problems(root)
    print(f"i18n: строки для гостя, переведённые у хозяина мира, — {len(guest)}")
    problems.extend(guest)
    for code in sorted(languages):
        path = root / I18N / f"{code}.po"
        if not path.exists():
            problems.append(f"{code}: в {LANGUAGES} язык есть, а файла {code}.po нет")
            continue
        header, entries = read_po(path)
        po_problems, missing, stale = check_po(code, header, entries, catalog)
        problems.extend(po_problems)
        ready = bool(languages[code].get("ready", False))
        print(f"i18n: {code} — переведено {len(catalog) - missing} из {len(catalog)}, без перевода {missing}, лишних {stale}"
              + (" (язык готов)" if ready else " (перевод не закончен)"))
        if ready and missing:
            problems.append(f"{code}: язык помечен готовым, а строк без перевода {missing}")
        if ready and counts:
            problems.append(f"{code}: язык помечен готовым, а мимо перевода в игре идут ещё {sum(counts.values())} строк")
    if problems:
        print(f"i18n: ПРОВАЛ — {len(problems)}")
        for line in problems[:40]:
            print("  " + line)
        return 1
    print("i18n: проверка пройдена")
    return 0


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main(sys.argv[1:]))
