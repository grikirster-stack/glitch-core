#!/usr/bin/env python3
"""Карточка игры для магазина (docs/adr/0017-store-card-and-money.md, § 3.5).

Тексты карточки, значок и кадры лежат в папке store/ — это открытая часть: в ней нет ни имени,
ни почты издателя. Сборка складывает их в одну папку вместе с версией из канала stable и
адресами «Правил» и «Политики данных»; имя и почту берёт из окружения (в CI — из secrets):

    python3 tools/store/card.py --check             # тексты, значок и кадры — по пределам магазина
    python3 tools/store/card.py --out _card         # собрать карточку

Карточка из прогона GetApps всегда открытая; её сверяем с проверенным экспортом.

Пределы полей у GetApps в открытых источниках расходятся (название 30 или 50 знаков, краткое
описание 34 или до 96, кадров 3–8 или 4–5, файл до 2 или до 5 МБ). Здесь — самые строгие:
то, что прошло проверку, влезет в любом случае. В консоли магазина их сверяет владелец.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import sys
from dataclasses import dataclass
from pathlib import Path

import pages

ROOT = pages.ROOT
STORE = "store"
CHANNEL = "channels/stable.json"
APK_PACKAGE = re.compile(
    r"^package: name='(?P<name>[^'\r\n]+)' versionCode='(?P<code>[1-9][0-9]{0,9})' "
    r"versionName='(?P<version>[^'\r\n]+)'(?:[ \r]|$)", re.M
)

# Пределы полей: (не меньше, не больше) знаков.
LIMITS = {
    "name": (2, 30),
    "short": (10, 34),
    "description": (200, 4000),
    "whats_new": (10, 500),
}
KEYWORDS_MAX = 8
KEYWORD_LEN = 10
ICON_SIDE = 512
SHOTS = (4, 5)                    # столько кадров на язык
SHOT_SIZES = ((1920, 1080), (1080, 1920))
SHOT_BYTES = 2 * 1024 * 1024
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
# Чего в тексте карточки быть не должно: адреса, почта, подстановки и разметка — поле магазина
# покажет их как есть.
FORBIDDEN = (
    (re.compile(r"https?://|www\.", re.I), "адрес сайта"),
    (pages.EMAIL, "адрес почты"),
    (re.compile(r"\{\{|\}\}"), "подстановка"),
    (re.compile(r"[*_`#<>\[\]]"), "знак разметки"),
)


class CardError(Exception):
    """Карточку собрать нельзя: что не так — в тексте."""


def read_card(root: Path) -> dict:
    path = root / STORE / "card.json"
    try:
        card = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as failure:
        raise CardError(f"{STORE}/card.json не читается: {failure}") from failure
    if not isinstance(card, dict) or not card.get("languages") or not card.get("package"):
        raise CardError(f"{STORE}/card.json: нужны package и languages")
    return card


def read_text(root: Path, language: str, name: str) -> str:
    """Поле карточки: файл store/<язык>/<поле>.txt; нет файла — пустая строка."""
    try:
        return (root / STORE / language / f"{name}.txt").read_text(encoding="utf-8").strip()
    except OSError:
        return ""


def png_size(path: Path) -> tuple[int, int] | None:
    """Ширина и высота PNG из его заголовка; None — это не PNG."""
    try:
        with path.open("rb") as file:
            head = file.read(24)
    except OSError:
        return None
    if len(head) < 24 or head[:8] != PNG_SIGNATURE or head[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", head[16:24])


def shots_of(root: Path, language: str) -> list[Path]:
    folder = root / STORE / language / "shots"
    return sorted(folder.glob("*.png")) if folder.is_dir() else []


def listing(root: Path, language: str) -> dict:
    """Тексты карточки на одном языке, как они лягут в поля магазина."""
    fields = {name: read_text(root, language, name) for name in LIMITS}
    fields["keywords"] = read_text(root, language, "keywords").split()
    return fields


def problems(root: Path, need_shots: bool = True) -> list[str]:
    """Что в карточке не пройдёт в магазин. need_shots=False — кадров ещё нет, и это не ошибка."""
    try:
        card = read_card(root)
    except CardError as failure:
        return [str(failure)]
    found = []
    for language in card["languages"]:
        fields = listing(root, language)
        for name, (least, most) in LIMITS.items():
            text = fields[name]
            where = f"{STORE}/{language}/{name}.txt"
            if not least <= len(text) <= most:
                found.append(f"{where}: {len(text)} знаков, а нужно от {least} до {most}")
            if name != "description" and "\n" in text:
                found.append(f"{where}: поле в одну строку")
            for pattern, what in FORBIDDEN:
                if pattern.search(text):
                    found.append(f"{where}: {what} — в поле магазина он встанет как есть")
        words = fields["keywords"]
        where = f"{STORE}/{language}/keywords.txt"
        if not 1 <= len(words) <= KEYWORDS_MAX:
            found.append(f"{where}: слов {len(words)}, а нужно от 1 до {KEYWORDS_MAX}")
        for word in words:
            if len(word) > KEYWORD_LEN:
                found.append(f"{where}: «{word}» длиннее {KEYWORD_LEN} знаков")
        if len(set(word.lower() for word in words)) != len(words):
            found.append(f"{where}: слово повторяется")
        shots = shots_of(root, language)
        where = f"{STORE}/{language}/shots"
        if shots or need_shots:
            if not SHOTS[0] <= len(shots) <= SHOTS[1]:
                found.append(f"{where}: кадров {len(shots)}, а нужно от {SHOTS[0]} до {SHOTS[1]}")
        for shot in shots:
            size = png_size(shot)
            name = f"{where}/{shot.name}"
            if size is None:
                found.append(f"{name}: это не PNG")
            elif size not in SHOT_SIZES:
                found.append(f"{name}: {size[0]}×{size[1]}, а нужно 1920×1080 или 1080×1920")
            if shot.stat().st_size > SHOT_BYTES:
                found.append(f"{name}: {shot.stat().st_size // 1024} КБ, а нужно не больше {SHOT_BYTES // 1024}")
    icon = root / STORE / str(card.get("icon", ""))
    size = png_size(icon) if card.get("icon") else None
    if size != (ICON_SIDE, ICON_SIDE):
        found.append(f"{STORE}/{card.get('icon', 'icon')}: значок — PNG {ICON_SIDE}×{ICON_SIDE}"
                     + (f", а тут {size[0]}×{size[1]}" if size else ", а файла нет или это не PNG"))
    return found


@dataclass(frozen=True)
class GetAppsBuild:
    """Проверенный экспорт: APK и `aapt dump badging` этого же файла из шага сборки."""

    apk: Path
    badging: Path
    revision: str

    def describe(self, out: Path, package: str, version: str) -> dict:
        expected_apk = f"glitch-core-{version}-android-getapps.apk"
        if self.apk.name != expected_apk or self.apk.resolve().parent != out.resolve().parent:
            raise CardError(f"APK GetApps должен лежать рядом с папкой карточки и называться {expected_apk}")
        if not re.fullmatch(r"[0-9a-f]{40}", self.revision):
            raise CardError("для карточки GetApps нужен полный хеш коммита сборки (--revision)")
        try:
            output = self.badging.read_text(encoding="utf-8")
            apk_info = APK_PACKAGE.search(output)
            if not apk_info:
                raise CardError("в выводе aapt для APK GetApps нет пакета, кода и версии")
            if apk_info["name"] != package or f"v{apk_info['version']}" != version:
                raise CardError(
                    f"APK GetApps: {apk_info['name']}, v{apk_info['version']}; карточка: {package}, {version}"
                )
            if self.apk.stat().st_size == 0:
                raise CardError(f"APK GetApps пуст: {self.apk.name}")
            digest = hashlib.sha256()
            with self.apk.open("rb") as binary:
                for chunk in iter(lambda: binary.read(1024 * 1024), b""):
                    digest.update(chunk)
        except (OSError, UnicodeError) as failure:
            raise CardError(f"не прочитался APK GetApps или вывод aapt: {failure}") from failure
        return {
            "apk": self.apk.name,
            "version_code": int(apk_info["code"]),
            "revision": self.revision,
            "sha256": digest.hexdigest(),
        }


def channel_build(root: Path) -> str:
    """Версия игры, которая лежит в магазинах (channels/stable.json, ADR-015)."""
    try:
        return str(json.loads((root / CHANNEL).read_text(encoding="utf-8")).get("build", ""))
    except (OSError, ValueError):
        return ""


def build(root: Path, out: Path, values: dict[str, str], version: str = "", *,
          getapps: GetAppsBuild | None = None) -> list[Path]:
    """Собрать карточку в папку out. Вернуть написанные файлы."""
    card = read_card(root)
    wrong = problems(root, need_shots=getapps is not None)
    if wrong:
        raise CardError("карточка не по пределам магазина: " + "; ".join(wrong))
    if getapps is not None and not version:
        raise CardError("для карточки GetApps укажите версию из плана сборки (--version), не из stable")
    version = version or channel_build(root)
    if not re.fullmatch(r"v\d+\.\d+\.\d+", version):
        raise CardError(f"версия «{version}» — нужна vX.Y.Z (ключ --version или build в {CHANNEL})")
    candidate = getapps.describe(out, card["package"], version) if getapps is not None else None
    if candidate is not None:
        values = {}  # Артефакт экспорта всегда открыт, даже если в окружении есть контакты.
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    made = []
    summary = {
        "package": card["package"],
        "version": version,
        "privacy_url": pages.address_of(next(page for page in pages.PAGES if page.slug == "privacy")),
        "rules_url": pages.address_of(next(page for page in pages.PAGES if page.slug == "rules")),
        "publisher": values.get("ИЗДАТЕЛЬ", ""),
        "email": values.get("ПОЧТА", ""),
        "icon": str(card["icon"]),
        "notes": list(card.get("notes", [])),
        "listings": {},
    }
    if candidate is not None:
        summary["getapps"] = candidate
    shutil.copyfile(root / STORE / str(card["icon"]), out / str(card["icon"]))
    made.append(out / str(card["icon"]))
    for language in card["languages"]:
        fields = listing(root, language)
        folder = out / language
        folder.mkdir()
        for name in LIMITS:
            (folder / f"{name}.txt").write_text(fields[name] + "\n", encoding="utf-8", newline="\n")
            made.append(folder / f"{name}.txt")
        (folder / "keywords.txt").write_text("\n".join(fields["keywords"]) + "\n", encoding="utf-8", newline="\n")
        made.append(folder / "keywords.txt")
        shots = []
        for shot in shots_of(root, language):
            (folder / "shots").mkdir(exist_ok=True)
            shutil.copyfile(shot, folder / "shots" / shot.name)
            made.append(folder / "shots" / shot.name)
            shots.append(f"{language}/shots/{shot.name}")
        summary["listings"][language] = {**fields, "shots": shots}
    (out / "card.json").write_text(json.dumps(summary, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8", newline="\n")
    made.append(out / "card.json")
    (out / "README.md").write_text(readme(summary), encoding="utf-8", newline="\n")
    made.append(out / "README.md")
    return made


def readme(summary: dict) -> str:
    """Памятка тому, кто заполняет карточку в консоли магазина: что куда вставить."""
    missing = [name for name, value in (("издатель", summary["publisher"]), ("почта", summary["email"])) if not value]
    rows = [
        f"# Карточка «{next(iter(summary['listings'].values()))['name']}» — {summary['version']}",
        "",
        "Собрано из папки `store/` основного репозитория; руками тут ничего не правится.",
        "",
        "| Поле консоли | Что вставить |",
        "|---|---|",
        f"| Пакет | `{summary['package']}` |",
        f"| Версия | `{summary['version']}` |",
        f"| Издатель | {summary['publisher'] or '— нет: добавьте секрет STORE_PUBLISHER'} |",
        f"| Почта поддержки | {summary['email'] or '— нет: добавьте секрет STORE_EMAIL'} |",
        f"| Политика конфиденциальности | {summary['privacy_url']} |",
        f"| Правила | {summary['rules_url']} |",
        f"| Значок | `{summary['icon']}` |",
    ]
    for language, fields in summary["listings"].items():
        rows += [
            f"| Название ({language}) | `{language}/name.txt` — {len(fields['name'])} зн. |",
            f"| Краткое описание ({language}) | `{language}/short.txt` — {len(fields['short'])} зн. |",
            f"| Описание ({language}) | `{language}/description.txt` — {len(fields['description'])} зн. |",
            f"| Что нового ({language}) | `{language}/whats_new.txt` — {len(fields['whats_new'])} зн. |",
            f"| Ключевые слова ({language}) | `{language}/keywords.txt` — {len(fields['keywords'])} |",
            f"| Кадры ({language}) | {len(fields['shots'])} в `{language}/shots/`" + ("" if fields["shots"] else " — ещё не сняты") + " |",
        ]
    rows.append("")
    if missing:
        rows += [f"**Не хватает:** {', '.join(missing)} — политика без них показывает «автор игры», магазину её отдавать рано.", ""]
    if candidate := summary.get("getapps"):
        apk = candidate["apk"]
        rows += [
            "## APK GetApps из этого прогона", "",
            f"- APK: [{apk}](../{apk})",
            f"- Код версии Android: `{candidate['version_code']}`",
            f"- Коммит: `{candidate['revision']}`",
            f"- SHA-256 APK: `{candidate['sha256']}`",
            "- Тип подписи — в соседнем `signing.txt`; `debug` не подходит для подачи.", "",
        ]
    if summary["notes"]:
        rows += ["## Для анкеты магазина", ""] + [f"- {note}" for note in summary["notes"]] + [""]
    return "\n".join(rows)


def main(argv=None, env=None) -> int:
    parser = argparse.ArgumentParser(description="Карточка игры для магазина.")
    parser.add_argument("--out", help="собрать карточку в эту папку (папка пересоздаётся)")
    parser.add_argument("--check", action="store_true", help="проверить тексты, значок и кадры по пределам магазина")
    parser.add_argument("--no-shots", action="store_true",
                        help="с --check: языку карточки кадры ещё не сняты, и это не ошибка")
    parser.add_argument("--version", default="", help=f"версия сборки vX.Y.Z; без ключа — build из {CHANNEL}")
    parser.add_argument("--getapps-apk", type=Path, help="APK GetApps рядом с папкой карточки")
    parser.add_argument("--getapps-badging", type=Path, help="вывод aapt dump badging этого APK")
    parser.add_argument("--revision", default="", help="полный коммит экспорта GetApps")
    parser.add_argument("--root", default=str(ROOT), help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    env = os.environ if env is None else env
    root = Path(args.root)
    if not args.out and not args.check:
        parser.error("нужен --out или --check")
    getapps = None
    if args.getapps_apk or args.getapps_badging or args.revision:
        if not (args.out and args.version and args.getapps_apk and args.getapps_badging and args.revision):
            parser.error("для GetApps нужны --out, --version, --getapps-apk, --getapps-badging и --revision")
        getapps = GetAppsBuild(args.getapps_apk, args.getapps_badging, args.revision)
    if args.check:
        wrong = problems(root, need_shots=not args.no_shots)
        for problem in wrong:
            print(f"карточка: {problem}", file=sys.stderr)
        if wrong:
            return 1
        print("карточка: тексты, значок и кадры — по пределам магазина")
    if args.out:
        try:
            values = {} if getapps is not None else pages.values_from(env)
            made = build(root, Path(args.out), values, args.version, getapps=getapps)
        except (CardError, pages.PageError) as failure:
            print(f"карточка: {failure}", file=sys.stderr)
            return 1
        print(f"карточка: {len(made)} файлов в {Path(args.out).as_posix()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
