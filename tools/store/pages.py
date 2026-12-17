#!/usr/bin/env python3
"""Страницы «Правила» и «Политика данных» для магазина и для кнопок в игре
(docs/adr/0017-store-card-and-money.md, § 3.1 и § 5).

В репозитории страницы лежат заготовками: вместо издателя и почты — {{ИЗДАТЕЛЬ}} и {{ПОЧТА}}.
Имени и адреса владельца в репозитории нет; сюда они приходят из окружения (в CI — из secrets):

    STORE_PUBLISHER="Имя Фамилия" STORE_EMAIL="почта" python3 tools/store/pages.py --out _site

Без них сайт собирается всё равно: вместо имени — «автор игры», вместо почты — ссылка на раздел
обращений. Сырой {{…}} на собранной странице невозможен: сборка падает.

Что понимает заготовка:
    {{ИЗДАТЕЛЬ}}, {{ПОЧТА}}                значение из окружения или запасные слова
    <!--заготовка-->…<!--/заготовка-->     кусок только для того, кто читает файл в репозитории
На GitHub пометки не видны: это комментарии HTML.

У страницы свой язык (поле lang в site.json, по умолчанию ru): на нём заголовок окна, подвал и
запасные слова. Английские страницы — перевод русских (docs/en/), подстановки у них те же.

Markdown в HTML переводит GitHub (тот же, что рисует файлы в репозитории), поэтому сборке нужна
сеть; проверка заготовок — `--check` — идёт без неё.
"""

from __future__ import annotations

import argparse
import html
import json
import os
import posixpath
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REPO = "grikirster-stack/glitch-core"
BRANCH = "main"
GAME = "Мур-Глитч"
MARKDOWN_API = "https://api.github.com/markdown"
MARKDOWN_TRIES = 4
MARKDOWN_PAUSE = 3.0


@dataclass(frozen=True)
class Page:
    source: str     # файл заготовки от корня репозитория
    slug: str       # папка страницы на сайте: rules, en/rules
    lang: str = "ru"


# Адрес сайта и его страницы — в site.json: тот же файл читает проверка меню игры
# (tools/menu_test.gd), чтобы кнопки «Правила целиком» и «Политика данных» вели туда же.
SITE = json.loads(Path(__file__).with_name("site.json").read_text(encoding="utf-8"))
ADDRESS = str(SITE["address"])
PAGES = tuple(Page(str(item["source"]), str(item["slug"]), str(item.get("lang", "ru"))) for item in SITE["pages"])


def address_of(page: Page) -> str:
    """Адрес собранной страницы — тот, что открывает игра и что идёт в карточку магазина."""
    return f"{ADDRESS}{page.slug}/"

# Подстановка → переменная окружения с её значением.
KEYS = {"ИЗДАТЕЛЬ": "STORE_PUBLISHER", "ПОЧТА": "STORE_EMAIL"}
# Что встаёт на место подстановки, пока значения нет (ADR-017, § 3.1).
FALLBACK = {
    "ИЗДАТЕЛЬ": "автор игры",
    "ПОЧТА": f"[раздел обращений](https://github.com/{REPO}/issues/new)",
}
# Слова сайта на языке страницы: название игры (латиницей — Mur-Glitch, решение владельца по #830),
# подвал, запасные слова на месте издателя и почты, имя языка — подпись ссылки на ту же страницу
# на другом языке.
WORDS = {
    "ru": {"game": GAME, "built": "Страница собрана из", "rev": "правка", "self": "Русский", "fallback": FALLBACK},
    "en": {"game": "Mur-Glitch", "built": "Built from", "rev": "revision", "self": "English",
           "fallback": {"ИЗДАТЕЛЬ": "the game's author",
                        "ПОЧТА": f"[the issues page](https://github.com/{REPO}/issues/new)"}},
}
# Значение идёт в текст страницы как есть, поэтому в нём — только то, что не станет разметкой.
VALID = {
    "ИЗДАТЕЛЬ": re.compile(r"[A-Za-zА-Яа-яЁё][A-Za-zА-Яа-яЁё .'’-]{1,78}"),
    "ПОЧТА": re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+"),
}
EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+")
DRAFT = re.compile(r"<!--заготовка-->.*?<!--/заготовка-->\n?", re.S)
PLACEHOLDER = re.compile(r"\{\{([^{}]*)\}\}")
LINK = re.compile(r"(?<!!)\[([^\]]*)\]\(([^)\s]+)\)")
HEADING = re.compile(r"^# +(.+?)\s*$", re.M)


class PageError(Exception):
    """Страницу собрать нельзя: что не так — в тексте."""


def values_from(env) -> dict[str, str]:
    """Издатель и почта из окружения. Пустая строка — значения нет: встанут запасные слова."""
    values = {}
    for key, variable in KEYS.items():
        value = " ".join(str(env.get(variable, "")).split())
        if value and not VALID[key].fullmatch(value):
            raise PageError(f"{variable}: значение не похоже на {'имя и фамилию' if key == 'ИЗДАТЕЛЬ' else 'адрес почты'}")
        values[key] = value
    return values


def fill(text: str, values: dict[str, str], lang: str = "ru") -> str:
    """Заготовка → текст страницы: куски «только для репозитория» убраны, подстановки заменены
    (значения нет — запасные слова на языке страницы)."""
    text = DRAFT.sub("", text)
    fallback = WORDS[lang]["fallback"] if lang in WORDS else FALLBACK

    def put(found: re.Match) -> str:
        key = found.group(1)
        if key not in KEYS:
            raise PageError(f"неизвестная подстановка {{{{{key}}}}}: есть {', '.join(sorted(KEYS))}")
        return values.get(key) or fallback[key]

    text = PLACEHOLDER.sub(put, text)
    for mark in ("{{", "}}", "<!--заготовка", "<!--/заготовка"):
        if mark in text:
            raise PageError(f"на странице осталась пометка заготовки: {mark}")
    return text


def link_between(here: str, there: str) -> str:
    """Относительная ссылка со страницы-папки here на страницу-папку there: «rules» → «../privacy/»,
    «en/rules» → «../../rules/»."""
    return posixpath.relpath(there, here) + "/"


def relink(text: str, source: str) -> str:
    """Ссылки на соседние файлы репозитория: между страницами сайта — внутри сайта, на всё
    остальное — в репозиторий. Полные адреса и якоря не трогаем."""
    slugs = {page.source: page.slug for page in PAGES}
    here = slugs.get(source, "")
    folder = posixpath.dirname(source)

    def turn(found: re.Match) -> str:
        label, target = found.group(1), found.group(2)
        if re.match(r"[a-z][a-z0-9+.-]*:", target, re.I) or target.startswith("#"):
            return found.group(0)
        path, _, anchor = target.partition("#")
        resolved = posixpath.normpath(posixpath.join(folder, path))
        if resolved.startswith(".."):
            raise PageError(f"{source}: ссылка {target} ведёт за пределы репозитория")
        if resolved in slugs:
            return f"[{label}]({link_between(here, slugs[resolved]) if here else f'../{slugs[resolved]}/'})"
        address = f"https://github.com/{REPO}/blob/{BRANCH}/{resolved}"
        return f"[{label}]({address}{'#' + anchor if anchor else ''})"

    return LINK.sub(turn, text)


def title_of(text: str, source: str) -> str:
    found = HEADING.search(text)
    if not found:
        raise PageError(f"{source}: нет заголовка первого уровня")
    return found.group(1)


def github_markdown(text: str, token: str = "", tries: int = MARKDOWN_TRIES, pause: float = MARKDOWN_PAUSE) -> str:
    """Markdown → HTML так же, как GitHub рисует файл в репозитории. Сеть рвётся — пробуем ещё."""
    request = urllib.request.Request(
        MARKDOWN_API,
        # mode=markdown — как файл в репозитории: перенос строки внутри абзаца остаётся пробелом
        # (в gfm он стал бы <br>, а заготовки набраны короткими строками). Русский текст — как
        # есть, а не шестью знаками \uXXXX на букву: запрос втрое короче.
        data=json.dumps({"text": text, "mode": "markdown"}, ensure_ascii=False).encode("utf-8"),
        headers={"Accept": "application/vnd.github+json", "Content-Type": "application/json; charset=utf-8",
                 "User-Agent": "glitch-core-store-pages"},
    )
    if token:
        request.add_header("Authorization", f"Bearer {token}")
    failure: Exception | None = None
    for attempt in range(tries):
        if attempt:
            time.sleep(pause)
        try:
            with urllib.request.urlopen(request, timeout=30) as reply:
                return reply.read().decode("utf-8")
        except urllib.error.HTTPError as refused:
            # Отказ — не обрыв: ключ не тот или запросов слишком много. Повтор не поможет.
            raise PageError(f"GitHub не перевёл страницу в HTML: ответ {refused.code}") from refused
        except OSError as broken:        # обрыв связи, TLS, срок ожидания
            failure = broken
    raise PageError(f"GitHub не перевёл страницу в HTML: {failure}") from failure


ANCHOR = re.compile(r'<a id="user-content-[^"]*" class="anchor"[^>]*>.*?</a>', re.S)


def tidy(body: str) -> str:
    """HTML от GitHub — под свою страницу: без значков-якорей у заголовков (их рисует только сам
    GitHub), а таблицы — в обёртке, которая прокручивается вбок на узком экране."""
    body = ANCHOR.sub("", body)
    return body.replace("<table", '<div class="wide"><table').replace("</table>", "</table></div>")


STYLE = """
:root { color-scheme: light dark; }
body { margin: 0; font: 17px/1.55 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  color: #1f2328; background: #ffffff; }
main, footer { max-width: 46rem; margin: 0 auto; padding: 1rem 1.1rem; }
h1 { font-size: 1.7rem; line-height: 1.25; }
h2 { font-size: 1.3rem; margin-top: 2rem; border-bottom: 1px solid #d0d7de; padding-bottom: .3rem; }
h3 { font-size: 1.1rem; margin-top: 1.5rem; }
a { color: #0969da; }
code { font-size: .9em; background: #eff1f3; padding: .1em .3em; border-radius: 4px; overflow-wrap: anywhere; }
.wide { overflow-x: auto; margin: 1rem 0; }
table { border-collapse: collapse; min-width: 100%; }
th, td { border: 1px solid #d0d7de; padding: .45rem .6rem; text-align: left; vertical-align: top; }
th { background: #f6f8fa; }
li { margin: .3rem 0; }
footer { color: #59636e; font-size: .9rem; border-top: 1px solid #d0d7de; margin-top: 2rem; }
@media (prefers-color-scheme: dark) {
  body { color: #e6edf3; background: #0d1117; }
  a { color: #4493f8; }
  code { background: #262c36; }
  h2, th, td, footer { border-color: #3d444d; }
  th { background: #151b23; }
  footer { color: #9198a1; }
}
""".strip()


def shell(title: str, body: str, footer: str, lang: str = "ru") -> str:
    """Страница целиком: её открывают с телефона из игры, поэтому ширина — по экрану."""
    game = WORDS[lang]["game"] if lang in WORDS else GAME
    return (
        f'<!doctype html>\n<html lang="{html.escape(lang)}">\n<head>\n<meta charset="utf-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
        f"<title>{html.escape(title)} — {html.escape(game)}</title>\n<style>\n{STYLE}\n</style>\n</head>\n"
        f"<body>\n<main>\n{body.strip()}\n</main>\n<footer>\n{footer.strip()}\n</footer>\n</body>\n</html>\n"
    )


def page_markdown(root: Path, page: Page, values: dict[str, str]) -> str:
    """Текст страницы, каким он уйдёт на перевод в HTML."""
    template = (root / page.source).read_text(encoding="utf-8")
    return relink(fill(template, values, page.lang), page.source)


def build(root: Path, out: Path, values: dict[str, str], render=github_markdown, rev: str = "") -> list[Path]:
    """Собрать сайт в папку out: главная и по странице в своей папке. Вернуть написанные файлы."""
    # Сначала тексты всех страниц: ошибка в любой заготовке — и на диск не пишется ничего.
    unknown = sorted({page.lang for page in PAGES if page.lang not in WORDS})
    if unknown:
        raise PageError(f"язык страниц без слов сайта: {', '.join(unknown)} (pages.py, WORDS)")
    texts = {page.slug: page_markdown(root, page, values) for page in PAGES}
    titles = {page.slug: title_of(texts[page.slug], page.source) for page in PAGES}
    made = []
    for page in PAGES:
        words = WORDS[page.lang]
        stamp = f", {words['rev']} {html.escape(rev[:7])}" if rev else ""
        body = tidy(render(texts[page.slug]))
        if "{{" in body or "}}" in body:
            raise PageError(f"{page.source}: в HTML осталась подстановка")
        # Подвал: главная, соседние страницы того же языка и эта же страница на другом языке.
        links = [f'<a href="{link_between(page.slug, other.slug)}">{html.escape(titles[other.slug])}</a>'
                 for other in PAGES if other.lang == page.lang and other.slug != page.slug]
        links += [f'<a href="{link_between(page.slug, twin.slug)}" lang="{twin.lang}">{html.escape(WORDS[twin.lang]["self"])}</a>'
                  for twin in PAGES if twin.lang != page.lang and posixpath.basename(twin.slug) == posixpath.basename(page.slug)]
        home = posixpath.relpath(".", page.slug) + "/"
        footer = (f'<p><a href="{home}">{html.escape(words["game"])}</a> · {" · ".join(links)}</p>\n'
                  f'<p>{words["built"]} <a href="https://github.com/{REPO}/blob/{BRANCH}/{page.source}">'
                  f"{html.escape(page.source)}</a>{stamp}.</p>")
        target = out / page.slug / "index.html"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(shell(titles[page.slug], body, footer, page.lang), encoding="utf-8", newline="\n")
        made.append(target)
    stamp = f", правка {html.escape(rev[:7])}" if rev else ""
    links = "\n".join(f'<li><a href="{page.slug}/">{html.escape(titles[page.slug])}</a></li>'
                      for page in PAGES if page.lang == "ru")
    body = f"<h1>{html.escape(GAME)}</h1>\n<p>Страницы для игроков и взрослых.</p>\n<ul>\n{links}\n</ul>"
    # Страницы на других языках — своим списком, со своим lang: экранный диктор прочтёт их верно.
    for lang, words in WORDS.items():
        own = [page for page in PAGES if page.lang == lang and lang != "ru"]
        if own:
            items = "\n".join(f'<li><a href="{page.slug}/">{html.escape(titles[page.slug])}</a></li>' for page in own)
            body += f'\n<div lang="{lang}">\n<h2>{html.escape(words["game"])} · {html.escape(words["self"])}</h2>\n<ul>\n{items}\n</ul>\n</div>'
    footer = f'<p><a href="https://github.com/{REPO}">Игра и её исходный код</a>{stamp}.</p>'
    index = out / "index.html"
    index.write_text(shell("Страницы игры", body, footer), encoding="utf-8", newline="\n")
    (out / ".nojekyll").write_text("", encoding="utf-8")
    made.append(index)
    return made


def template_problems(root: Path) -> list[str]:
    """Что не так с заготовками — без сети: собираются ли они с издателем и без него и нет ли
    в них адреса почты."""
    problems = []
    sample = {"ИЗДАТЕЛЬ": "Имя Фамилия", "ПОЧТА": "pochta@example.org"}
    for page in PAGES:
        path = root / page.source
        if not path.is_file():
            problems.append(f"{page.source}: файла нет")
            continue
        template = path.read_text(encoding="utf-8")
        for address in EMAIL.findall(template):
            problems.append(f"{page.source}: в заготовке адрес почты ({address.split('@')[0][:2]}…@…) — его место в secrets")
        if page.lang not in WORDS:
            problems.append(f"{page.source}: язык {page.lang} без слов сайта (pages.py, WORDS)")
            continue
        for values, mode in ((sample, "с издателем"), ({}, "без издателя")):
            try:
                text = relink(fill(template, values, page.lang), page.source)
                title_of(text, page.source)
            except PageError as failure:
                problems.append(f"{page.source} ({mode}): {failure}")
        if "{{ПОЧТА}}" not in template:
            problems.append(f"{page.source}: нет {{{{ПОЧТА}}}} — писать некуда")
        # Файл в репозитории открывают и прежние версии игры: строка заготовки ведёт к странице.
        notes = "".join(DRAFT.findall(template))
        if f"]({address_of(page)})" not in notes:
            problems.append(f"{page.source}: в куске «заготовка» нет ссылки на страницу {address_of(page)}")
    return problems


def tracked_files(root: Path) -> list[str]:
    done = subprocess.run(["git", "ls-files", "-z"], cwd=root, capture_output=True, check=True)
    return [name for name in done.stdout.decode("utf-8").split("\0") if name]


def leaks(root: Path, values: dict[str, str], files: list[str] | None = None) -> list[str]:
    """Файлы репозитория, в которых лежит имя или почта издателя: их там быть не должно
    (ADR-017, § 3.3). Сами значения в ответ не попадают."""
    wanted = {key: value.lower() for key, value in values.items() if value}
    if not wanted:
        return []
    found = []
    for name in files if files is not None else tracked_files(root):
        try:
            text = (root / name).read_text(encoding="utf-8").lower()
        except (OSError, UnicodeDecodeError):
            continue                     # картинка или звук: текста издателя там нет
        for key, value in wanted.items():
            if value in text:
                found.append(f"{name}: {'имя издателя' if key == 'ИЗДАТЕЛЬ' else 'почта издателя'}")
    return found


def main(argv=None, env=None) -> int:
    parser = argparse.ArgumentParser(description="Страницы «Правила» и «Политика данных» для магазина.")
    parser.add_argument("--out", help="собрать сайт в эту папку")
    parser.add_argument("--check", action="store_true", help="проверить заготовки и что издателя нет в репозитории; сеть не нужна")
    parser.add_argument("--rev", default="", help="правка, из которой собран сайт: пойдёт в подвал страницы")
    parser.add_argument("--root", default=str(ROOT), help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    env = os.environ if env is None else env
    root = Path(args.root)
    if not args.out and not args.check:
        parser.error("нужен --out или --check")
    try:
        values = values_from(env)
    except PageError as failure:
        print(f"страницы: {failure}", file=sys.stderr)
        return 1
    known = [key for key in KEYS if values[key]]
    print("страницы: " + (f"заданы {', '.join(known)}" if known else "издатель и почта не заданы — встанут запасные слова"))
    if args.check:
        problems = template_problems(root) + [f"{hit} — в репозитории этого быть не должно" for hit in leaks(root, values)]
        for problem in problems:
            print(f"страницы: {problem}", file=sys.stderr)
        if problems:
            return 1
        print(f"страницы: заготовки в порядке ({', '.join(page.source for page in PAGES)})")
    if args.out:
        token = env.get("GITHUB_TOKEN", "") or env.get("GH_TOKEN", "")
        try:
            made = build(root, Path(args.out), values, render=lambda text: github_markdown(text, token), rev=args.rev)
        except PageError as failure:
            print(f"страницы: {failure}", file=sys.stderr)
            return 1
        for path in made:
            print(f"страницы: {path.as_posix()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
