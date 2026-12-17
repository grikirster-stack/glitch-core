#!/usr/bin/env python3
"""Голова соседей: служба, которая придумывает им новые постройки (ADR-009, этап К3г).

Сосед мира (KeeperPost) чинит и строит сам, без модели. Когда всё в порядке и он отдохнул,
мир кладёт в общую папку созвездия просьбу «придумай постройку». Эта служба читает просьбу,
зовёт модель MiniMax, проверяет рисунок и кладёт ответ. Мир проверяет рисунок ещё раз и строит
его по блоку. С мирами служба по сети не говорит: канал один — папка.

    <папка созвездия>/keepers/<мир>/ask.json        просьба мира
    <папка созвездия>/keepers/<мир>/plan.json       ответ службы
    <папка созвездия>/keepers/<мир>/journal.jsonl   журнал службы: запрос, ответ, токены
    <папка созвездия>/keepers/<мир>/head_state.json счётчики суток и часа

Запуск:

    python3 keeper_head.py --links ~/.local/share/glitch-links

Ключ — в переменной MINIMAX_API_KEY (на сервере её даёт systemd из закрытого файла, см.
docs/constellation.md). Ключа нет, предел исчерпан или API не отвечает — служба собирает
постройку жребием из заготовок: сосед строит новое и без модели.

Что уходит модели: характер соседа из файла мира, размер площадки, список блоков, пример его
постройки, названия прежних и сколько каких блоков у него есть: из воздуха сосед не строит.
Ников, чата и своего текста игроков в просьбе нет. Что приходит:
рисунок из блоков, название и строка дневника. В игру идёт только рисунок; название и строка
остаются в журнале.

Нужен только Python 3.9+ без сторонних модулей.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import datetime
import json
import os
import random
import re
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

VERSION = 1
# Модель головы — решение владельца 11.12.2026 (#817, #908; ADR-009, § 12 и § 20): MiniMax-M4 с
# reasoning_effort=low рисует не хуже M3 (10 годных рисунков из 10), тратит вдвое меньше токенов
# и за ход дешевле: 0,40 ₽ против 0,58 ₽.
DEFAULT_MODEL = "MiniMax-M4"
DEFAULT_EFFORT = "low"
# Модели, которые понимают reasoning_effort: только им глубина по умолчанию и уходит. MiniMax-M3
# думает сама, сколько хочет, — KEEPER_MODEL=MiniMax-M3 идёт без этого поля.
EFFORT_MODELS = ("MiniMax-M4", "MiniMax-M3.1-Flash")
DEFAULT_BASE_URL = "https://api.minimax.io/v1"
# Пределы на один мир. Считаются обращения к модели, вместе с повторами.
DEFAULT_PER_DAY = 60
DEFAULT_PER_HOUR = 8
# Размышление модели идёт в тот же счёт токенов, что и ответ: M3 думает от полутора до шести
# тысяч токенов на рисунок, при меньшем потолке половина ответов обрывалась (замер 10.12.2026).
# M4 с low укладывается в 0,6–2,1 тысячи; потолок оставлен с запасом — для KEEPER_MODEL=MiniMax-M3.
DEFAULT_MAX_TOKENS = 16000
DEFAULT_TIMEOUT = 300
# API ответил ошибкой — столько секунд модель не зовём: постройки идут жребием.
COOLDOWN_SEC = 600
POLL_SEC = 2.0
JOURNAL_MAX_BYTES = 2_000_000

# Те же пределы, что у мира (scripts/world/keeper_head.gd).
SITE_MIN = (6, 4)
SITE_MAX = (24, 16)
BLOCKS_MIN = 6
NAME_MAX = 24
NOTE_MAX = 120
PALETTE_MAX = 12
BUILT_MAX = 16
PROMPT_MAX = 600
# Ничьих ферм в просьбе мира (хозяин не приходил дольше срока, ADR-018, этап С2).
FREE_MAX = 4

THINK_RE = re.compile(r"<think>.*?</think>", flags=re.DOTALL)
# Отказ с кодом HTTP 200: по каким кодам MiniMax и словам ответа видно, что кончился предел или
# деньги, а по каким — что не принят ключ (ModelError.kind).
LIMIT_CODES = (1002, 1008, 1039)
LIMIT_WORDS = ("limit", "quota", "balance", "too many requests")
AUTH_CODES = (1004, 2049)
NAME_BAD_RE = re.compile(r"[^А-Яа-яЁё0-9 \-]")
SPACES_RE = re.compile(r"\s+")

# Подсказки жребия: с них модель начинает, когда «своя» идея у неё одна и та же.
HINTS = [
    "башня", "мост", "арка", "домик", "беседка", "горка", "качели", "лабиринт", "корабль",
    "замок", "маяк", "мельница", "фонтан", "лестница в небо", "ворота", "пирамида", "карусель",
    "трибуна", "смотровая вышка", "туннель", "домик на дереве", "ракета", "паровозик",
    "статуя котика", "рыбка", "сердце", "звезда", "гриб", "снеговик", "колодец", "сцена",
    "часы", "мостик с фонарями", "крепостная стена", "шатёр", "робот", "воздушный шар",
    "песочница", "трон", "эстакада",
]

DEFAULT_EXAMPLE = {
    "name": "Навес",
    "rows": ["FPPPPPPPF", "L.......L", "L.......L", "L.......L", "SSSSSSSSS"],
    "legend": {"F": "LIGHT_CRYSTAL", "P": "PANEL", "L": "LOG", "S": "STONE"},
}


@dataclass
class Settings:
    links: Path
    key: str = ""
    model: str = DEFAULT_MODEL
    base_url: str = DEFAULT_BASE_URL
    per_day: int = DEFAULT_PER_DAY
    per_hour: int = DEFAULT_PER_HOUR
    max_tokens: int = DEFAULT_MAX_TOKENS
    timeout: int = DEFAULT_TIMEOUT
    effort: str = DEFAULT_EFFORT
    dry: bool = False


@dataclass
class Reply:
    """Ответ модели: текст, счётчики токенов, сколько секунд она думала и какая модель отвечала."""

    text: str
    prompt_tokens: int = 0
    completion_tokens: int = 0
    reasoning_tokens: int = 0
    seconds: float = 0.0
    model: str = ""


class ModelError(Exception):
    """Модель не ответила: сеть, код HTTP, отказ API или пустой ответ.

    spent — токены, которые всё равно ушли (модель думала до потолка и не успела ответить):
    тогда это не сбой API, и паузы после него нет.

    kind — что случилось, одним словом; по нему служба решает, звать ли запасного поставщика
    (moderator.Providers): limit — предел или деньги кончились, auth — ключ не принят, request —
    запрос не принят (нет такой модели), server — у поставщика сбой, timeout — ответа не
    дождались, network — нет связи, api — ответ не разобрать, empty — модель ответила пусто.
    "" — не сказано (ошибку создал не call_minimax и не call_openai).
    """

    def __init__(self, message: str, spent: "Reply | None" = None, kind: str = ""):
        super().__init__(message)
        self.spent = spent
        self.kind = kind


@dataclass
class Outcome:
    """Что служба решила по одной просьбе: план для мира и строка журнала."""

    plan: dict
    record: dict = field(default_factory=dict)


# ------------------------------------------------------------------ ФАЙЛЫ

def read_json(path: Path):
    """JSON из файла; None — файла нет или он не читается (мир как раз пишет его)."""
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def write_json_atomic(path: Path, data) -> None:
    """Записать файл целиком: рядом, потом переименовать — мир не прочтёт половину."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
    os.replace(tmp, path)


def append_journal(folder: Path, record: dict) -> None:
    path = folder / "journal.jsonl"
    try:
        if path.exists() and path.stat().st_size > JOURNAL_MAX_BYTES:
            os.replace(path, folder / "journal.1.jsonl")
        with open(path, "a", encoding="utf-8") as out:
            out.write(json.dumps(record, ensure_ascii=False) + "\n")
    except OSError as error:
        print(f"ГОЛОВА: журнал {path} не пишется: {error}", flush=True)


# ------------------------------------------------------------------ ПРОСЬБА

def clean_line(value, max_len: int) -> str:
    """Одна строка без управляющих знаков, не длиннее max_len."""
    if not isinstance(value, str):
        return ""
    return SPACES_RE.sub(" ", "".join(" " if ord(char) < 32 else char for char in value)).strip()[:max_len]


def normalise_ask(raw) -> dict | None:
    """Просьба мира в проверенном виде; None — это не просьба о постройке."""
    if not isinstance(raw, dict) or raw.get("kind") != "build":
        return None
    try:
        seq = int(raw.get("seq", 0))
        site = raw.get("site") or {}
        width = max(SITE_MIN[0], min(SITE_MAX[0], int(site.get("w", 16))))
        height = max(SITE_MIN[1], min(SITE_MAX[1], int(site.get("h", 10))))
    except (TypeError, ValueError, AttributeError):
        return None
    if seq <= 0:
        return None
    palette = []
    for entry in raw.get("palette") or []:
        if isinstance(entry, dict) and isinstance(entry.get("key"), str) and entry["key"].strip():
            key = clean_line(entry["key"], 40)
            # have — сколько таких блоков у соседа есть на эту постройку; −1 — сколько угодно.
            try:
                have = max(-1, int(entry.get("have", -1)))
            except (TypeError, ValueError):
                have = -1
            if key not in [known["key"] for known in palette] and len(palette) < PALETTE_MAX:
                palette.append({"key": key, "name": clean_line(entry.get("name", ""), 40), "have": have})
    if not palette:
        return None
    keys = {entry["key"] for entry in palette}
    examples = []
    for example in raw.get("examples") or []:
        if not isinstance(example, dict):
            continue
        rows = example.get("rows")
        legend = example.get("legend")
        if (
            isinstance(rows, list) and rows and all(isinstance(row, str) for row in rows)
            and isinstance(legend, dict) and all(value in keys for value in legend.values())
            and len(rows) <= height and max(len(row) for row in rows) <= width
        ):
            examples.append({"name": clean_line(example.get("name", ""), 40), "rows": rows, "legend": legend})
    world = raw.get("world") if isinstance(raw.get("world"), dict) else {}
    keeper = raw.get("keeper") if isinstance(raw.get("keeper"), dict) else {}
    try:
        players = int(world.get("players", 0))
        day = int(world.get("day", 0))
    except (TypeError, ValueError):
        players, day = 0, 0
    built = [clean_line(name, 40) for name in (raw.get("built") or []) if isinstance(name, str)]
    # Ничьи фермы: что стоит и где от поста. Мир ников не шлёт; строки всё равно чистим.
    free = []
    for entry in world.get("free") or []:
        if isinstance(entry, dict) and len(free) < FREE_MAX:
            what = clean_line(entry.get("what", ""), 80)
            if what:
                free.append({"what": what, "where": clean_line(entry.get("where", ""), 60)})
    return {
        "seq": seq,
        "site": {"w": width, "h": height},
        "palette": palette,
        "examples": examples[:2],
        "built": [name for name in built if name][-BUILT_MAX:],
        "world": {"title": clean_line(world.get("title", ""), 80), "players": players, "day": day, "free": free},
        "keeper": {
            "name": clean_line(keeper.get("name", ""), 24) or "Котик",
            "prompt": clean_line(keeper.get("prompt", ""), PROMPT_MAX),
        },
        "error": clean_line(raw.get("error", ""), 300),
    }


# ------------------------------------------------------------------ ПРОВЕРКА РИСУНКА

def hanging_blocks(blocks: set, bottom: int) -> int:
    """Сколько блоков не связано с нижней строкой (−1 — нижняя строка пустая)."""
    grounded = {cell for cell in blocks if cell[1] == bottom}
    if not grounded:
        return -1
    todo = list(grounded)
    while todo:
        x, y = todo.pop()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                near = (x + dx, y + dy)
                if near in blocks and near not in grounded:
                    grounded.add(near)
                    todo.append(near)
    return len(blocks) - len(grounded)


def check_build(plan, ask: dict) -> tuple[str, dict]:
    """Проверить рисунок так же, как это сделает мир (KeeperHead.check).

    Возвращает (ошибка, рисунок): ошибка "" — рисунок годен, тогда рисунок — {rows, legend} со
    строками одной ширины.
    """
    if not isinstance(plan, dict):
        return "ответ — не объект JSON", {}
    rows = plan.get("rows")
    legend = plan.get("legend")
    width_max, height_max = ask["site"]["w"], ask["site"]["h"]
    if not isinstance(rows, list) or not rows or not all(isinstance(row, str) for row in rows):
        return "rows: нужен список строк рисунка", {}
    if not isinstance(legend, dict):
        return "legend: нужен объект «символ → блок»", {}
    if len(rows) > height_max:
        return f"строк {len(rows)} — на площадке помещается {height_max}", {}
    # Пробел — тот же воздух; воздух в конце строки ничего не значит: модель часто дописывает
    # лишнюю точку, и из-за неё рисунок был бы «шире площадки».
    rows = [row.replace(" ", ".").rstrip(".") for row in rows]
    width = max(len(row) for row in rows)
    if width > width_max:
        return f"в строке {width} символов — на площадке помещается {width_max}", {}
    keys = {entry["key"].lower(): entry["key"] for entry in ask["palette"]}
    clean_legend = {}
    for symbol, key in legend.items():
        if not isinstance(symbol, str) or len(symbol) != 1 or symbol in ". ":
            return f"legend: «{symbol}» — нужен один символ, не точка и не пробел", {}
        found = keys.get(key.strip().lower()) if isinstance(key, str) else None
        if found is None:
            return f"legend: «{key}» — такого блока в списке нет (есть: {', '.join(keys.values())})", {}
        clean_legend[symbol] = found
    rows = [row.ljust(width, ".") for row in rows]
    blocks = {(x, y) for y, row in enumerate(rows) for x, char in enumerate(row) if char != "."}
    unknown = sorted({char for row in rows for char in row if char != "." and char not in clean_legend})
    if unknown:
        return "символы без legend: " + "".join(unknown), {}
    if len(blocks) < BLOCKS_MIN:
        return f"блоков {len(blocks)} — нужно не меньше {BLOCKS_MIN}", {}
    hanging = hanging_blocks(blocks, len(rows) - 1)
    if hanging < 0:
        return "нижняя строка пустая: постройка должна стоять на земле", {}
    if hanging > 0:
        return f"висит в воздухе блоков: {hanging} — каждый блок должен держаться за соседний или за землю", {}
    used = {char for row in rows for char in row if char != "."}
    # Из воздуха сосед не строит: блоков каждого вида — не больше, чем у него есть.
    have = {entry["key"]: entry.get("have", -1) for entry in ask["palette"]}
    spent: dict[str, int] = {}
    for row in rows:
        for char in row:
            if char != ".":
                spent[clean_legend[char]] = spent.get(clean_legend[char], 0) + 1
    for key, count in spent.items():
        if 0 <= have.get(key, -1) < count:
            return f"блока {key} в рисунке {count}, а есть только {have[key]} — рисуй из того, что есть", {}
    return "", {"rows": rows, "legend": {symbol: key for symbol, key in clean_legend.items() if symbol in used}}


def clean_name(value, built: list[str], number: int) -> str:
    """Название постройки для журнала и для следующих просьб: коротко, по-русски, без повтора."""
    name = SPACES_RE.sub(" ", NAME_BAD_RE.sub("", clean_line(value, 80))).strip(" -")
    if len(name) > NAME_MAX:
        # Режем по слову и не оставляем в конце предлог: «Подвесной мост с» — не название.
        words = name[:NAME_MAX].rsplit(" ", 1)[0].split(" ")
        while len(words) > 1 and len(words[-1]) <= 2:
            words.pop()
        name = " ".join(words).strip(" -") or name[:NAME_MAX]
    if len(name) < 2:
        name = f"Постройка {number}"
    taken = {old.lower() for old in built}
    base = name
    extra = 2
    while name.lower() in taken:
        suffix = f" {extra}"
        name = base[: NAME_MAX - len(suffix)].rstrip() + suffix
        extra += 1
    return name


# ------------------------------------------------------------------ ЗАПРОС К МОДЕЛИ

def build_messages(ask: dict, hints: list[str], error: str | None = None) -> list[dict]:
    """Запрос к модели: кто он, что можно и в каком виде ответить.

    error — чем не подошёл прошлый рисунок; не назван — берётся из просьбы мира.
    """
    error = ask["error"] if error is None else error
    keeper = ask["keeper"]
    title = ask["world"]["title"] or "мир"
    palette_lines = []
    for entry in ask["palette"]:
        line = f"  {entry['key']} — {entry['name']}" if entry["name"] else f"  {entry['key']}"
        have = entry.get("have", -1)
        palette_lines.append(line + (": сколько угодно" if have < 0 else f": есть {have}"))
    palette_text = "\n".join(palette_lines)
    example = ask["examples"][0] if ask["examples"] else None
    if example is None:
        keys = [entry["key"] for entry in ask["palette"]]
        example = {
            "name": "Арка",
            "rows": ["AAAAAAA", "B.....B", "B.....B", "B.....B"],
            "legend": {"A": keys[0], "B": keys[min(1, len(keys) - 1)]},
        }
    system = (
        f"Ты — {keeper['name']}, котик, который живёт в мире «{title}» детской игры-песочницы из блоков "
        f"(вид сбоку). {keeper['prompt']}\n"
        "Дети приходят в твой мир играть. Ты строишь для них из блоков — каждый раз что-то новое."
    ).strip()
    lines = [
        "Придумай и нарисуй ОДНУ новую постройку.",
        "",
        "Правила рисунка:",
        f"- не больше {ask['site']['w']} символов в строке и не больше {ask['site']['h']} строк, все строки одной длины;",
        "- первая строка — верх, последняя — низ, она стоит на земле;",
        "- «.» — пусто (воздух), любой другой символ — блок из легенды;",
        "- блоки только из этого списка, и каждого — не больше, чем у тебя есть:",
        palette_text,
        "- каждый блок держится за соседний блок или за землю: ничего не висит в воздухе;",
        "- котик ростом 2 клетки: проходы и комнаты — не ниже 3 клеток;",
        "- постройка узнаваемая, добрая и не похожая на прежние.",
        "",
    ]
    if ask["built"]:
        lines.append(f"Уже построено: {', '.join(ask['built'])}.")
    free = ask["world"].get("free") or []
    if free:
        spots = "; ".join(
            f"{entry['what']} ({entry['where']})" if entry["where"] else entry["what"] for entry in free
        )
        lines.append(
            f"В мире осталось ничьё хозяйство — его хозяин очень давно не приходил: {spots}. "
            "Оно теперь общее. Можешь придумать постройку, которая даст этому месту новую жизнь."
        )
    if hints:
        lines.append(f"Жребий подсказывает: {', '.join(hints)}. Можно взять одну из идей или свою.")
    lines.append(f"Пример формата: {json.dumps(example, ensure_ascii=False)}")
    if error:
        lines.append("")
        lines.append(f"Прошлый рисунок не подошёл: {error}. Нарисуй заново и исправь это.")
    lines.append("")
    lines.append("Ответь только JSON, без пояснений:")
    lines.append(
        '{"name": "название по-русски, до 24 букв", "rows": ["...", "..."], '
        '"legend": {"символ": "КЛЮЧ_БЛОКА"}, "note": "одна строка в дневник от своего лица, до 80 букв"}'
    )
    return [{"role": "system", "content": system}, {"role": "user", "content": "\n".join(lines)}]


def parse_reply(text: str):
    """JSON-объект из ответа модели; None — его там нет."""
    cleaned = THINK_RE.sub("", text or "").strip()
    start = cleaned.find("{")
    end = cleaned.rfind("}")
    if start < 0 or end <= start:
        return None
    try:
        parsed = json.loads(cleaned[start : end + 1])
    except ValueError:
        return None
    return parsed if isinstance(parsed, dict) else None


def http_kind(code: int) -> str:
    """Вид отказа по коду HTTP (ModelError.kind)."""
    if code in (402, 429):
        return "limit"
    if code in (401, 403):
        return "auth"
    return "server" if code >= 500 else "request"


def refusal_kind(code: int, message: str) -> str:
    """Вид отказа, который API вернул с кодом HTTP 200 (base_resp у MiniMax): предел, ключ или иное."""
    said = message.lower()
    if code in LIMIT_CODES or any(word in said for word in LIMIT_WORDS):
        return "limit"
    if code in AUTH_CODES or "api key" in said or "apikey" in said or "unauthorized" in said:
        return "auth"
    return "api"


def post_chat(settings, body: dict) -> Reply:
    """Запрос /chat/completions и разбор ответа — общее у MiniMax и у любого адреса, совместимого
    с OpenAI. settings — у кого спрашиваем: base_url, key, timeout."""
    request = urllib.request.Request(
        settings.base_url.rstrip("/") + "/chat/completions",
        data=json.dumps(body).encode("utf-8"),
        headers={"Authorization": "Bearer " + settings.key, "Content-Type": "application/json"},
        method="POST",
    )
    started = time.time()
    try:
        with urllib.request.urlopen(request, timeout=settings.timeout) as response:
            payload = response.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", errors="replace")[:200]
        raise ModelError(f"HTTP {error.code}: {detail}", kind=http_kind(error.code)) from None
    except (urllib.error.URLError, OSError, ValueError) as error:
        late = isinstance(error, TimeoutError) or isinstance(getattr(error, "reason", None), TimeoutError) \
            or "timed out" in str(error)
        raise ModelError(f"нет связи: {error}", kind="timeout" if late else "network") from None
    try:
        data = json.loads(payload)
    except ValueError:
        raise ModelError("ответ API — не JSON", kind="api") from None
    if not isinstance(data, dict):
        raise ModelError("ответ API — не JSON", kind="api")
    base = data.get("base_resp") or {}
    if int(base.get("status_code", 0) or 0) != 0:
        said = str(base.get("status_msg", ""))
        raise ModelError(f"отказ API {base.get('status_code')}: {said[:160]}",
                         kind=refusal_kind(int(base.get("status_code", 0) or 0), said))
    choices = data.get("choices") or []
    if not choices:
        raise ModelError("в ответе API нет choices", kind="api")
    usage = data.get("usage") or {}
    details = usage.get("completion_tokens_details") or {}
    text = (choices[0].get("message") or {}).get("content") or ""
    reply = Reply(
        text=text,
        prompt_tokens=int(usage.get("prompt_tokens", 0) or 0),
        completion_tokens=int(usage.get("completion_tokens", 0) or 0),
        reasoning_tokens=int(details.get("reasoning_tokens", 0) or 0),
        seconds=round(time.time() - started, 1),
        model=str(body.get("model", "")),
    )
    if not text.strip():
        # Модель думала до потолка токенов и ответить не успела: токены ушли, рисунка нет.
        raise ModelError(f"пустой ответ (finish_reason={choices[0].get('finish_reason')}, "
                         f"токенов {reply.completion_tokens})", spent=reply, kind="empty")
    return reply


def call_minimax(settings: Settings, messages: list[dict]) -> Reply:
    """Один запрос к MiniMax (совместимый с OpenAI адрес /chat/completions)."""
    body = {
        "model": settings.model,
        "messages": messages,
        "max_completion_tokens": settings.max_tokens,
        # Размышление — отдельным полем, а не внутри текста ответа.
        "reasoning_split": True,
    }
    if settings.effort:
        body["reasoning_effort"] = settings.effort
    return post_chat(settings, body)


def call_openai(settings, messages: list[dict]) -> Reply:
    """Один запрос к другому поставщику с адресом, совместимым с OpenAI (DeepSeek, Qwen): без
    полей MiniMax. settings.extra — что дописать в тело запроса или убрать из него (значение
    null): у каждого поставщика свои слова для «не размышляй» и для потолка токенов."""
    body = {"model": settings.model, "messages": messages, "max_tokens": settings.max_tokens}
    for name, value in (getattr(settings, "extra", None) or {}).items():
        if value is None:
            body.pop(name, None)
        else:
            body[name] = value
    return post_chat(settings, body)


# ------------------------------------------------------------------ ЖРЕБИЙ: ПОСТРОЙКА БЕЗ МОДЕЛИ

def _blank(width: int, height: int) -> list[list[str]]:
    return [["." for _ in range(width)] for _ in range(height)]


def _tower(rng, width_max, height_max):
    width = rng.choice([3, 5]) if width_max >= 5 else 3
    height = rng.randint(min(5, height_max), min(height_max, 10))
    grid = _blank(width, height)
    for y in range(1, height):
        grid[y][0] = "A"
        grid[y][width - 1] = "A"
    for x in range(width):
        grid[0][x] = "C"
        grid[height - 1][x] = "A"
    if height >= 6:
        floor = height // 2
        for x in range(width):
            grid[floor][x] = "A"
    if width == 5:
        for y in range(2, height - 1, 3):
            grid[y][2] = "B" if grid[y][2] == "A" else grid[y][2]
    grid[1][width // 2] = "B"
    return "Башня", grid


def _bridge(rng, width_max, height_max):
    width = rng.randint(min(7, width_max), min(width_max, 14))
    height = rng.randint(min(4, height_max), min(height_max, 6))
    grid = _blank(width, height)
    for y in range(1, height):
        grid[y][0] = "A"
        grid[y][width - 1] = "A"
    for x in range(width):
        grid[1][x] = "B"
    grid[0][0] = "C"
    grid[0][width - 1] = "C"
    if width >= 11:
        middle = width // 2
        for y in range(1, height):
            grid[y][middle] = "A"
    return "Мост", grid


def _pyramid(rng, width_max, height_max):
    levels = rng.randint(3, max(3, min(height_max, (width_max + 1) // 2, 6)))
    width = levels * 2 - 1
    grid = _blank(width, levels)
    for level in range(levels):
        y = levels - 1 - level
        for x in range(level, width - level):
            grid[y][x] = "A" if (level % 2 == 0) else "B"
    grid[0][width // 2] = "C"
    return "Пирамида", grid


def _house(rng, width_max, height_max):
    width = rng.choice([value for value in (7, 9, 11) if value <= width_max] or [width_max])
    walls = 4 if height_max >= 6 else 3
    roof = max(1, min((width + 1) // 2, height_max - walls))
    height = walls + roof
    grid = _blank(width, height)
    # Крыша: нижний ряд — во всю ширину, каждый следующий уже на клетку с каждой стороны.
    for level in range(roof):
        y = roof - 1 - level
        left = min(level, (width - 1) // 2)
        for x in range(left, width - left):
            grid[y][x] = "C"
    for y in range(roof, height):
        grid[y][0] = "A"
        grid[y][width - 1] = "A"
    for x in range(width):
        grid[height - 1][x] = "A"
    # Окно — в левой стене, дверь — проём в правой: стена над ним висит на крыше.
    grid[roof][0] = "B"
    for y in range(height - 3, height - 1):
        grid[y][width - 1] = "."
    return "Домик", grid


def _gate(rng, width_max, height_max):
    width = rng.randint(min(7, width_max), min(width_max, 12))
    height = rng.randint(min(5, height_max), min(height_max, 7))
    grid = _blank(width, height)
    for y in range(height):
        for x in (0, 1, width - 2, width - 1):
            grid[y][x] = "A"
    for x in range(width):
        grid[1][x] = "B"
    for x in (0, width - 1):
        grid[0][x] = "C"
    grid[0][1] = "."
    grid[0][width - 2] = "."
    return "Ворота", grid


def _wall(rng, width_max, height_max):
    width = rng.randint(min(8, width_max), min(width_max, 14))
    height = rng.randint(min(4, height_max), min(height_max, 5))
    grid = _blank(width, height)
    for y in range(1, height):
        for x in range(width):
            grid[y][x] = "A"
    for x in range(0, width, 2):
        grid[0][x] = "C"
    door = width // 2
    for y in range(height - 3, height):
        grid[y][door] = "."
    grid[height - 4][door] = "B" if height >= 5 else grid[height - 4][door]
    return "Крепостная стена", grid


def _tree(rng, width_max, height_max):
    crown = rng.choice([5, 7]) if width_max >= 7 else 5
    trunk = rng.randint(2, max(2, min(4, height_max - 3)))
    height = min(height_max, trunk + 3)
    trunk = height - 3
    grid = _blank(crown, height)
    for x in range(1, crown - 1):
        grid[0][x] = "C"
    for x in range(crown):
        grid[1][x] = "C"
        grid[2][x] = "C"
    grid[1][crown // 2] = "B"
    for y in range(3, height):
        grid[y][crown // 2] = "A"
    return "Дерево", grid


def _stairs(rng, width_max, height_max):
    steps = rng.randint(4, max(4, min(width_max, height_max, 8)))
    grid = _blank(steps, steps)
    for step in range(steps):
        y = steps - 1 - step
        for x in range(step, steps):
            grid[y][x] = "A"
        grid[y][step] = "B"
    grid[0][steps - 1] = "C"
    return "Лестница", grid


TEMPLATES = [_tower, _bridge, _pyramid, _house, _gate, _wall, _tree, _stairs]


def lottery_build(ask: dict, rng: random.Random) -> dict:
    """Постройка без модели: заготовка со случайными размерами и блоками из списка мира.

    Рисунок проверяется тем же check_build; заготовка, которая не поместилась на площадке,
    пропускается. Последний запас — стенка два на три.
    """
    width_max, height_max = ask["site"]["w"], ask["site"]["h"]
    have = {entry["key"]: entry.get("have", -1) for entry in ask["palette"]}
    keys = list(have)
    # Сначала заготовки в полный размер площадки, потом — поменьше: на большую постройку блоков
    # может не хватить. Блоки на роли подбираются по запасу: на что хватает.
    sizes = [(width_max, height_max), (max(SITE_MIN[0], width_max * 2 // 3), max(SITE_MIN[1], height_max * 2 // 3)), SITE_MIN]
    for width, height in sizes:
        order = TEMPLATES[:]
        rng.shuffle(order)
        for template in order:
            try:
                name, grid = template(rng, min(width, width_max), min(height, height_max))
            except (ValueError, IndexError):
                continue
            rows = ["".join(row) for row in grid]
            legend = {}
            taken: dict[str, int] = {}
            for symbol in sorted({char for row in rows for char in row if char != "."}):
                need = sum(row.count(symbol) for row in rows)
                fits = [key for key in keys if have[key] < 0 or have[key] - taken.get(key, 0) >= need]
                if not fits:
                    break
                legend[symbol] = rng.choice(fits)
                taken[legend[symbol]] = taken.get(legend[symbol], 0) + need
            else:
                error, drawing = check_build({"rows": rows, "legend": legend}, ask)
                if error == "":
                    return {"name": name, "rows": drawing["rows"], "legend": drawing["legend"], "note": ""}
    # Последний запас — стенка из того, чего больше всего (мир сам не просит, когда блоков нет).
    richest = max(keys, key=lambda key: 10**6 if have[key] < 0 else have[key])
    return {"name": "Стенка", "rows": ["AAA", "AAA"], "legend": {"A": richest}, "note": ""}


# ------------------------------------------------------------------ ПРЕДЕЛЫ

def load_state(folder: Path) -> dict:
    state = read_json(folder / "head_state.json")
    return state if isinstance(state, dict) else {}


def budget_left(state: dict, settings: Settings, now: float) -> str:
    """Можно ли звать модель: "" — да, иначе причина. Заодно сбрасывает счётчик новых суток."""
    today = datetime.date.fromtimestamp(now).isoformat()
    if state.get("day") != today:
        state["day"] = today
        state["calls"] = 0
        state["tokens"] = 0
    state["hour"] = [stamp for stamp in state.get("hour", []) if isinstance(stamp, (int, float)) and now - stamp < 3600]
    if float(state.get("cooldown", 0) or 0) > now:
        return "API недавно отказал — пауза"
    if int(state.get("calls", 0)) >= settings.per_day:
        return f"предел в сутки ({settings.per_day})"
    if len(state["hour"]) >= settings.per_hour:
        return f"предел в час ({settings.per_hour})"
    return ""


def count_call(state: dict, reply: Reply | None, now: float) -> None:
    state["calls"] = int(state.get("calls", 0)) + 1
    state.setdefault("hour", []).append(now)
    if reply is not None:
        state["tokens"] = int(state.get("tokens", 0)) + reply.prompt_tokens + reply.completion_tokens


# ------------------------------------------------------------------ ОДНА ПРОСЬБА

def answer(ask: dict, settings: Settings, state: dict, rng: random.Random, call=call_minimax, now=None) -> Outcome:
    """Ответ на просьбу мира: рисунок модели, а когда модели нет — жребий.

    Модель зовётся не больше двух раз на просьбу: второй — если первый рисунок не прошёл
    проверку. Каждый вызов идёт в счёт суток и часа.
    """
    now = time.time() if now is None else now
    record = {"t": datetime.datetime.fromtimestamp(now).isoformat(timespec="seconds"), "seq": ask["seq"], "calls": []}
    drawing = None
    name = ""
    note = ""
    why_not = ""
    if settings.dry:
        why_not = "служба запущена без модели (--dry)"
    elif not settings.key:
        why_not = "нет ключа MINIMAX_API_KEY"
    elif ask["world"]["players"] <= 0:
        why_not = "в мире никого"
    error = ask["error"]
    hints = rng.sample(HINTS, k=3)
    tries = 0
    while why_not == "" and drawing is None and tries < 2:
        why_not = budget_left(state, settings, now)
        if why_not:
            break
        tries += 1
        try:
            reply = call(settings, build_messages(ask, hints, error))
        except ModelError as failure:
            count_call(state, failure.spent, now)
            failed = {"model": settings.model, "error": str(failure)[:300]}
            if failure.spent is None:
                # Сбой связи или отказ API: десять минут модель не зовём.
                state["cooldown"] = now + COOLDOWN_SEC
            else:
                failed.update({"seconds": failure.spent.seconds, "prompt_tokens": failure.spent.prompt_tokens,
                               "completion_tokens": failure.spent.completion_tokens,
                               "reasoning_tokens": failure.spent.reasoning_tokens})
            record["calls"].append(failed)
            why_not = f"модель не ответила: {failure}"
            break
        count_call(state, reply, now)
        call_record = {
            "model": settings.model,
            "seconds": reply.seconds,
            "prompt_tokens": reply.prompt_tokens,
            "completion_tokens": reply.completion_tokens,
            "reasoning_tokens": reply.reasoning_tokens,
        }
        parsed = parse_reply(reply.text)
        problem, checked = check_build(parsed, ask) if parsed is not None else ("в ответе нет JSON", {})
        if problem:
            call_record["rejected"] = problem
            call_record["reply"] = reply.text[-400:]
            error = problem
        else:
            drawing = checked
            name = parsed.get("name", "")
            note = clean_line(parsed.get("note", ""), NOTE_MAX)
        record["calls"].append(call_record)
    by = "model"
    if drawing is None:
        if why_not == "":
            why_not = f"рисунок модели не прошёл проверку: {error}"
        by = "lottery"
        fallback = lottery_build(ask, rng)
        drawing = {"rows": fallback["rows"], "legend": fallback["legend"]}
        name = fallback["name"]
        note = ""
        record["why_lottery"] = why_not
    name = clean_name(name, ask["built"], ask["seq"])
    plan = {
        "v": VERSION,
        "seq": ask["seq"],
        "kind": "build",
        "by": by if by == "lottery" else settings.model,
        "name": name,
        "note": note,
        "rows": drawing["rows"],
        "legend": drawing["legend"],
    }
    record.update(
        {
            "by": by,
            "name": name,
            "note": note,
            "rows": drawing["rows"],
            "legend": drawing["legend"],
            "day_calls": int(state.get("calls", 0)),
            "day_tokens": int(state.get("tokens", 0)),
        }
    )
    return Outcome(plan=plan, record=record)


def handle_world(folder: Path, settings: Settings, rng: random.Random, call=call_minimax, now=None) -> bool:
    """Ответить на просьбу мира в папке folder, если она новая. True — ответ положен."""
    raw = read_json(folder / "ask.json")
    ask = normalise_ask(raw)
    if ask is None:
        return False
    state = load_state(folder)
    if int(state.get("answered", 0) or 0) >= ask["seq"]:
        return False
    outcome = answer(ask, settings, state, rng, call=call, now=now)
    write_json_atomic(folder / "plan.json", outcome.plan)
    state["answered"] = ask["seq"]
    write_json_atomic(folder / "head_state.json", state)
    outcome.record["world"] = folder.name
    append_journal(folder, outcome.record)
    tokens = sum(item.get("prompt_tokens", 0) + item.get("completion_tokens", 0) for item in outcome.record["calls"])
    print(
        f"ГОЛОВА: {folder.name} №{ask['seq']}: «{outcome.plan['name']}» — "
        f"{'модель ' + settings.model if outcome.record['by'] == 'model' else 'жребий (' + outcome.record.get('why_lottery', '') + ')'}"
        f", токенов {tokens}, за сутки обращений {outcome.record['day_calls']}",
        flush=True,
    )
    return True


def pending_worlds(links: Path) -> list[Path]:
    """Папки миров, в которых лежит просьба."""
    root = links / "keepers"
    if not root.is_dir():
        return []
    return sorted(folder for folder in root.iterdir() if folder.is_dir() and (folder / "ask.json").exists())


def run_once(settings: Settings, rng: random.Random, call=call_minimax) -> int:
    """Один обход всех миров. Возвращает, на сколько просьб ответили."""
    done = 0
    for folder in pending_worlds(settings.links):
        try:
            if handle_world(folder, settings, rng, call=call):
                done += 1
        except Exception as failure:  # один мир не должен ронять службу для остальных
            print(f"ГОЛОВА: {folder.name}: ошибка службы: {failure!r}", flush=True)
    return done


def run_forever(settings: Settings, rng: random.Random) -> None:
    """Обходить миры, пока службу не остановят. Миры обслуживаются параллельно: модель думает
    до минуты, и один мир не должен ждать другого."""
    busy: dict[str, concurrent.futures.Future] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        while True:
            for name in [name for name, job in busy.items() if job.done()]:
                failure = busy.pop(name).exception()
                if failure is not None:
                    print(f"ГОЛОВА: {name}: ошибка службы: {failure!r}", flush=True)
            for folder in pending_worlds(settings.links):
                if folder.name not in busy:
                    busy[folder.name] = pool.submit(handle_world, folder, settings, rng)
            time.sleep(POLL_SEC)


def default_effort(model: str) -> str:
    """Глубина размышления, когда её не назвали: low — моделям, которые её понимают
    (EFFORT_MODELS), остальным — ничего: поле в запрос не идёт."""
    return DEFAULT_EFFORT if model in EFFORT_MODELS else ""


def settings_from(argv=None, env=None) -> tuple[Settings, bool]:
    env = os.environ if env is None else env
    parser = argparse.ArgumentParser(description="Голова соседей: придумывает им новые постройки (ADR-009, этап К3г)")
    parser.add_argument("--links", required=True, help="общая папка созвездия (та же, что у миров в --links)")
    parser.add_argument("--model", default=env.get("KEEPER_MODEL", DEFAULT_MODEL))
    parser.add_argument("--base-url", default=env.get("KEEPER_BASE_URL", DEFAULT_BASE_URL))
    parser.add_argument("--per-day", type=int, default=int(env.get("KEEPER_PER_DAY", DEFAULT_PER_DAY)),
                        help="обращений к модели в сутки на мир")
    parser.add_argument("--per-hour", type=int, default=int(env.get("KEEPER_PER_HOUR", DEFAULT_PER_HOUR)),
                        help="обращений к модели в час на мир")
    parser.add_argument("--max-tokens", type=int, default=int(env.get("KEEPER_MAX_TOKENS", DEFAULT_MAX_TOKENS)))
    parser.add_argument("--timeout", type=int, default=int(env.get("KEEPER_TIMEOUT", DEFAULT_TIMEOUT)))
    parser.add_argument("--effort", default=env.get("KEEPER_EFFORT"),
                        help="reasoning_effort для моделей, которые его понимают (M4, M3.1-Flash): по умолчанию "
                             "low, пустая строка — не передавать; M3 думает сама, ей поле не идёт")
    parser.add_argument("--dry", action="store_true", help="модель не звать: постройки только жребием")
    parser.add_argument("--once", action="store_true", help="один обход и выход")
    args = parser.parse_args(argv)
    settings = Settings(
        links=Path(args.links).expanduser(),
        key=env.get("MINIMAX_API_KEY", "").strip(),
        model=args.model,
        base_url=args.base_url,
        per_day=max(0, args.per_day),
        per_hour=max(0, args.per_hour),
        max_tokens=max(256, args.max_tokens),
        timeout=max(5, args.timeout),
        effort=default_effort(args.model) if args.effort is None else args.effort.strip(),
        dry=args.dry,
    )
    return settings, args.once


def main(argv=None) -> int:
    settings, once = settings_from(argv)
    rng = random.Random()
    mode = "без модели (--dry)" if settings.dry else (
        f"модель {settings.model}" + (f" ({settings.effort})" if settings.effort else "")
        + f", до {settings.per_day} обращений в сутки и {settings.per_hour} в час на мир"
        if settings.key else "ключа MINIMAX_API_KEY нет — постройки жребием"
    )
    print(f"ГОЛОВА: папка {settings.links}, {mode}", flush=True)
    if once:
        print(f"ГОЛОВА: отвечено на просьб: {run_once(settings, rng)}", flush=True)
        return 0
    try:
        run_forever(settings, rng)
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
