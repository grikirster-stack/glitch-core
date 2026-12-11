#!/usr/bin/env python3
"""Обернуть строки файла в перевод (docs/adr/0013-localization.md).

    python3 tools/i18n/wrap.py scripts/ui/hud.gd                  показать, что изменится
    python3 tools/i18n/wrap.py scripts/ui/hud.gd --write          записать
    python3 tools/i18n/wrap.py scripts/ui/hud.gd --lines 40-95    только эти строки файла

Берёт строки, до которых перевод ещё не дошёл (вид bare у extract.py), и оборачивает их:
в обычной функции — tr("…"), в static func — Tr.s("…"). Подстановки остаются снаружи:
"Глава %d" % n становится tr("Глава %d") % n.

Что решает человек, инструмент не трогает и перечисляет в отчёте:

    вне функции        const, var, enum: при разборе скрипта языка ещё нет. Оберни там, где
                       константу показывают, а её пометь «# i18n: таблица»
    умолчание          значение параметра по умолчанию в заголовке функции
    ключ               ключ словаря, образец match, индекс: d["Ключ"]
    сравнение          строка рядом с ==, != или in: это логика, а не надпись
    разбор строки      аргумент begins_with, replace, split, RegEx и подобных
    вызов у строки     "а,б".split(","): перевод сломал бы разбор
    строку разбирают   эту же строку (или её часть) где-то в игре сравнивают или ищут:
                       переведённая, она перестанет совпадать. Нужен код вместо текста

После прогона: tools/i18n/extract.py --update (каталог) и --baseline (новые числа).
Нужен только Python 3.9+ без сторонних модулей.
"""

from __future__ import annotations

import argparse
import sys
from dataclasses import dataclass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import extract  # noqa: E402
from extract import Token  # noqa: E402

# Вызовы, которые разбирают строку, а не показывают её: имя → места аргументов
# (пустой набор — все аргументы).
LOGIC_CALLS: dict[str, set[int]] = {
    "begins_with": set(), "ends_with": set(), "contains": set(), "containsn": set(),
    "find": set(), "findn": set(), "rfind": set(), "rfindn": set(), "count": set(), "countn": set(),
    "replace": set(), "replacen": set(), "split": set(), "rsplit": set(), "split_floats": set(),
    "trim_prefix": set(), "trim_suffix": set(), "lstrip": set(), "rstrip": set(),
    "match": set(), "matchn": set(), "is_subsequence_of": set(), "is_subsequence_ofn": set(),
    "similarity": set(), "get_slice": set(), "get_slice_count": set(), "erase": set(),
    "has": set(), "has_all": set(), "has_any": set(), "index": set(),
    "create_from_string": set(), "compile": set(), "search": set(), "search_all": set(), "sub": set(),
    "load": set(), "preload": set(), "get_node": set(), "get_node_or_null": set(), "has_node": set(),
    "find_child": set(), "find_children": set(),
    "connect": set(), "disconnect": set(), "is_connected": set(), "emit_signal": set(), "has_signal": set(),
    "call": set(), "callv": set(), "call_deferred": set(), "has_method": set(),
    "add_to_group": set(), "remove_from_group": set(), "is_in_group": set(), "get_nodes_in_group": set(),
    "get_first_node_in_group": set(), "call_group": set(),
    "StringName": set(), "NodePath": set(),
    # Первые аргументы — ключ, дальше может стоять надпись (значение по умолчанию).
    "get": {0}, "set": {0}, "get_meta": {0}, "set_meta": {0}, "has_meta": {0}, "remove_meta": {0},
    "get_value": {0, 1}, "set_value": {0, 1}, "has_section_key": {0, 1},
}
# Методы, которые можно звать у переведённой строки: "…{имя}…".format(…).
STRING_METHODS_OK = {"format"}
# Слова, после которых «[» открывает список, а не индекс: return ["а", "б"].
KEYWORDS_BEFORE_ARRAY = {"return", "in", "if", "else", "elif", "and", "or", "not", "for", "while", "match", "await"}
# Причины, по которым строка — логика: её перевод в другом месте ломает сравнение.
LOGIC_REASONS = {"сравнение", "разбор строки", "ключ", "вызов у строки"}
# Короче этого строку из сравнения ищем только целиком: «да» есть в половине текстов.
PART_MIN = 6


@dataclass
class Edit:
    line: int
    start: int
    end: int
    call: str            # "tr" или "Tr.s"
    text: str


@dataclass
class Skip:
    line: int
    reason: str
    text: str


@dataclass
class Seen:
    """Русская строка файла: как идёт к игроку и можно ли обернуть её самому."""

    token: Token
    status: str          # вид по extract.py
    reason: str          # почему нельзя обернуть ("" — можно)
    inside: str          # "func", "static", "class" или "" (верх файла)


def _is_op(token: Token | None, text: str) -> bool:
    return token is not None and token.kind == "op" and token.text == text


def _is_name(token: Token | None, text: str) -> bool:
    return token is not None and token.kind == "name" and token.text == text


def _statements(tokens: list[Token]) -> list[tuple[int, int]]:
    """Операторы файла: (первый знак, знак после последнего). Перенос внутри скобок оператор не рвёт."""
    out: list[tuple[int, int]] = []
    depth = 0
    start = -1
    for at, token in enumerate(tokens):
        if token.kind == "nl":
            if depth == 0 and start >= 0:
                out.append((start, at))
                start = -1
            continue
        if start < 0:
            start = at
        if token.kind == "op":
            if token.text in "([{":
                depth += 1
            elif token.text in ")]}":
                depth = max(0, depth - 1)
    if start >= 0:
        out.append((start, len(tokens)))
    return out


def _indent(source: str, start: int) -> int:
    """Отступ строки, в которой стоит знак start: табуляция — четыре пробела."""
    line_start = source.rfind("\n", 0, start) + 1
    width = 0
    for char in source[line_start:start]:
        if char == "\t":
            width += 4
        elif char == " ":
            width += 1
        else:
            break
    return width


def _closer(tokens: list[Token], opener: int, last: int) -> int:
    """Место скобки, закрывающей opener (last — если её нет)."""
    depth = 0
    for index in range(opener, last):
        token = tokens[index]
        if token.kind != "op":
            continue
        if token.text in "([{":
            depth += 1
        elif token.text in ")]}":
            depth -= 1
            if depth == 0:
                return index
    return last


def _header(tokens: list[Token], first: int, last: int) -> str:
    """Чем начинается оператор: "func", "static", "class", "const" или "" (всё остальное)."""
    at = first
    # Пометки перед заголовком: @rpc("any_peer") func …
    while at + 1 < last and _is_op(tokens[at], "@"):
        at += 2
        if at < last and _is_op(tokens[at], "("):
            at = _closer(tokens, at, last) + 1
    if at >= last or tokens[at].kind != "name":
        return ""
    word = tokens[at].text
    if word == "static" and at + 1 < last and _is_name(tokens[at + 1], "func"):
        return "static"
    return word if word in ("func", "class", "const") else ""


def _openers(tokens: list[Token], at: int, floor: int) -> list[int]:
    """Места открывающих скобок, внутри которых стоит знак at: от ближней к дальней."""
    out: list[int] = []
    depth = 0
    for index in range(at - 1, floor - 1, -1):
        token = tokens[index]
        if token.kind != "op":
            continue
        if token.text in ")]}":
            depth += 1
        elif token.text in "([{":
            if depth == 0:
                out.append(index)
            else:
                depth -= 1
    return out


def _argument_index(tokens: list[Token], opener: int, at: int) -> int:
    """Каким по счёту аргументом вызова (скобка opener) стоит знак at."""
    depth = 0
    index = 0
    for token in tokens[opener + 1:at]:
        if token.kind != "op":
            continue
        if token.text in "([{":
            depth += 1
        elif token.text in ")]}":
            depth -= 1
        elif token.text == "," and depth == 0:
            index += 1
    return index


def _lambda_between(tokens: list[Token], opener: int, at: int) -> bool:
    """Между скобкой вызова и строкой начинается func(): pressed.connect(func(): x.text = "…")."""
    depth = 0
    for token in tokens[opener + 1:at]:
        if token.kind == "op" and token.text in "([{":
            depth += 1
        elif token.kind == "op" and token.text in ")]}":
            depth -= 1
        elif depth == 0 and token.kind == "name" and token.text == "func":
            return True
    return False


def _logic_method(tokens: list[Token], dot: int, last: int) -> bool:
    """После знака стоит .метод из тех, что разбирают строку: ["да", "ага"].has(x)."""
    name = tokens[dot + 1] if dot + 1 < last else None
    return _is_op(tokens[dot] if dot < last else None, ".") and name is not None and name.kind == "name" \
        and name.text.split(".")[0] in LOGIC_CALLS


def _why_not(tokens: list[Token], at: int, first: int, last: int, header: str) -> str:
    """Почему строку tokens[at] оператора [first, last) нельзя обернуть самому ("" — можно)."""
    before = tokens[at - 1] if at > first else None
    before2 = tokens[at - 2] if at - 1 > first else None
    after = tokens[at + 1] if at + 1 < last else None
    after2 = tokens[at + 2] if at + 2 < last else None
    if header in ("func", "static"):
        return "умолчание"
    if header == "const":
        return "вне функции"                           # константе нужен литерал и внутри функции
    if at == first or _is_op(after, ":"):
        return "ключ"                                  # образец match или ключ словаря
    if _is_op(before, "=") and before2 is not None and before2.kind == "op" and before2.text in "=!":
        return "сравнение"
    if after is not None and after.kind == "op" and after.text in "=!" and _is_op(after2, "="):
        return "сравнение"
    if _is_name(before, "in") or _is_name(after, "in"):
        return "сравнение"
    if _is_op(after, "."):
        method = after2.text.split(".")[0] if after2 is not None and after2.kind == "name" else ""
        if method not in STRING_METHODS_OK:
            return "вызов у строки"
    openers = _openers(tokens, at, first)
    if openers and _is_op(tokens[openers[0]], "["):
        nearest = openers[0]
        owner = tokens[nearest - 1] if nearest > first else None
        if _is_name(owner, "in"):
            return "сравнение"                         # x in ["а", "б"]
        if owner is not None and (
            (owner.kind == "name" and owner.text not in KEYWORDS_BEFORE_ARRAY)
            or owner.kind == "str"
            or (owner.kind == "op" and owner.text in ")]")
        ):
            return "ключ"                              # индекс: d["Ключ"]
        if _logic_method(tokens, _closer(tokens, nearest, last) + 1, last):
            return "сравнение"                         # ["да", "ага"].has(x)
    for opener in openers:
        if not _is_op(tokens[opener], "("):
            continue
        if _lambda_between(tokens, opener, at):
            break                                      # строка — в теле func() внутри вызова
        owner = tokens[opener - 1] if opener > first else None
        if owner is None or owner.kind != "name":
            continue
        short_name = owner.text.split(".")[-1]
        if short_name in LOGIC_CALLS:
            places = LOGIC_CALLS[short_name]
            if not places or _argument_index(tokens, opener, at) in places:
                return "разбор строки"
        break
    return ""


def survey(path: str, source: str) -> list[Seen]:
    """Все русские строки файла с тем, можно ли обернуть каждую. source — с переводами строк «\\n»."""
    tokens, hits = extract.walk(path, source)
    by_place = {hit.at: hit for hit in hits}
    out: list[Seen] = []
    if not by_place:
        return out
    blocks: list[tuple[int, str]] = []                 # открытые блоки: (отступ, вид)
    for first, last in _statements(tokens):
        indent = _indent(source, tokens[first].start)
        while blocks and blocks[-1][0] >= indent:
            blocks.pop()
        header = _header(tokens, first, last)
        inside = blocks[-1][1] if blocks else ""
        for at in range(first, last):
            hit = by_place.get(at)
            if hit is None:
                continue
            reason = _why_not(tokens, at, first, last, header)
            if not reason and inside not in ("func", "static"):
                reason = "вне функции"
            out.append(Seen(tokens[at], hit.status, reason, inside))
        if header in ("func", "static", "class"):
            blocks.append((indent, header))
    return out


def logic_strings(root: Path) -> dict[str, str]:
    """Строки, которые игра сравнивает или разбирает: текст → «файл:строка»."""
    out: dict[str, str] = {}
    for path in sorted((root / extract.SCRIPTS).rglob("*.gd")):
        relative = path.relative_to(root).as_posix()
        source = path.read_text(encoding="utf-8").replace("\r\n", "\n")
        for seen in survey(relative, source):
            if seen.reason in LOGIC_REASONS and seen.status in ("bare", "skip"):
                out.setdefault(seen.token.text, f"{relative}:{seen.token.line}")
    return out


def parsed_elsewhere(text: str, logic: dict[str, str]) -> str:
    """Где строку text (или её часть) сравнивают или разбирают ("" — нигде)."""
    if text in logic:
        return logic[text]
    for part, place in logic.items():
        if len(part) >= PART_MIN and part in text:
            return place
    return ""


def plan(path: str, source: str, logic: dict[str, str] | None = None) -> tuple[list[Edit], list[Skip]]:
    """Что обернуть в файле и что оставить человеку. logic — строки, которые игра разбирает."""
    edits: list[Edit] = []
    skips: list[Skip] = []
    for seen in survey(path, source):
        if seen.status != "bare":
            continue
        token = seen.token
        reason = seen.reason
        if not reason and logic:
            place = parsed_elsewhere(token.text, logic)
            if place:
                reason = f"строку разбирают: {place}"
        if reason:
            skips.append(Skip(token.line, reason, token.text))
        else:
            edits.append(Edit(token.line, token.start, token.end, "Tr.s" if seen.inside == "static" else "tr", token.text))
    return edits, skips


def apply(source: str, edits: list[Edit]) -> str:
    """Исходник с обёрнутыми строками."""
    out = source
    for edit in sorted(edits, key=lambda item: item.start, reverse=True):
        out = out[:edit.start] + edit.call + "(" + out[edit.start:edit.end] + ")" + out[edit.end:]
    return out


def wrap_file(root: Path, relative: str, write: bool, logic: dict[str, str] | None = None,
              lines: tuple[int, int] | None = None) -> tuple[list[Edit], list[Skip]]:
    """Обернуть строки файла; lines — только в этих строках файла (первая, последняя)."""
    path = root / relative
    raw = path.read_bytes().decode("utf-8")
    crlf = "\r\n" in raw
    source = raw.replace("\r\n", "\n")
    edits, skips = plan(relative, source, logic)
    if lines is not None:
        edits = [edit for edit in edits if lines[0] <= edit.line <= lines[1]]
        skips = [skip for skip in skips if lines[0] <= skip.line <= lines[1]]
    if write and edits:
        result = apply(source, edits)
        if crlf:
            result = result.replace("\n", "\r\n")
        path.write_bytes(result.encode("utf-8"))
    return edits, skips


def short(text: str, limit: int = 70) -> str:
    flat = text.replace("\n", "⏎")
    return flat if len(flat) <= limit else flat[:limit - 1] + "…"


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Обернуть строки файла в tr() и Tr.s() (ADR-013).")
    parser.add_argument("files", nargs="+", help="файлы .gd от корня проекта")
    parser.add_argument("--root", default=str(extract.ROOT))
    parser.add_argument("--write", action="store_true", help="записать (без флага — только показать)")
    parser.add_argument("--quiet", action="store_true", help="не перечислять обёрнутые строки")
    parser.add_argument("--lines", default="", help="только строки файла ОТ-ДО: одна функция, а не весь файл")
    args = parser.parse_args(argv)
    root = Path(args.root)
    logic = logic_strings(root)
    lines = None
    if args.lines:
        first, _, last = args.lines.partition("-")
        lines = (int(first), int(last or first))
    for name in args.files:
        relative = Path(name).as_posix()
        edits, skips = wrap_file(root, relative, args.write, logic, lines)
        plain = sum(1 for edit in edits if edit.call == "tr")
        verb = "обёрнуто" if args.write else "можно обернуть"
        print(f"{relative}: {verb} {len(edits)} (tr — {plain}, Tr.s — {len(edits) - plain}), человеку — {len(skips)}")
        if not args.quiet:
            for edit in edits:
                print(f"  {edit.line}: {edit.call}({short(edit.text)!r})")
        for skip in skips:
            print(f"  {skip.line}: [{skip.reason}] {short(skip.text)!r}")
    return 0


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main(sys.argv[1:]))
