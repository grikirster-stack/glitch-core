"""Лист всех предметов игры: иконки из docs/img/items с именами из docs/blocks.md.

Нужен, чтобы видеть все предметы рядом: один ли стиль, не похожи ли две иконки друг на
друга, все ли имена понятны. Сначала обнови справочник и иконки:

    godot --headless --path . --script res://tools/item_guide.gd
    godot --path . --windowed --position -10000,-10000 --script res://tools/gallery_dump.gd -- --items-only
    python tools/item_sheet.py

Пишет docs/img/items_sheet.png. Подписи — системным шрифтом с кириллицей (Arial, DejaVu);
если его нет, лист выходит без подписей.

Список листа (файл иконки и имя каждого предмета, по порядку) лежит в самой картинке —
текстом PNG под ключом «items». `python tools/item_sheet.py --check` сверяет его со
справочником без Pillow: новый предмет в docs/blocks.md без нового листа — код выхода 1
(аудит 2026-12, § 17: лист отставал от игры на три десятка предметов).
"""

import re
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOC = ROOT / "docs" / "blocks.md"
OUT = ROOT / "docs" / "img" / "items_sheet.png"
COLUMNS = 10
CELL_W, CELL_H, ICON = 134, 92, 48
FONTS = [
    Path("C:/Windows/Fonts/arial.ttf"),
    Path("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"),
    Path("/Library/Fonts/Arial.ttf"),
]
ROW = re.compile(r'^\| <img src="(img/items/[a-z0-9_]+\.png)"[^|]*\| ([^|]+) \|')
# Таблица предметов в справочнике — между этими метками. Ниже — таблица разделов крафта, у её
# строк тоже есть иконки (раздела), но это не предметы.
BEGIN, END = "<!-- items:begin -->", "<!-- items:end -->"
# Ключ текста PNG со списком листа.
KEY = "items"
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def items() -> list[tuple[Path, str]]:
    found = []
    inside = False
    for line in DOC.read_text(encoding="utf-8").splitlines():
        if line.strip() in (BEGIN, END):
            inside = line.strip() == BEGIN
            continue
        match = ROW.match(line) if inside else None
        if match:
            found.append((ROOT / "docs" / match.group(1), match.group(2).strip()))
    return found


def manifest(entries: list[tuple[Path, str]]) -> str:
    """Список листа: «файл иконки<TAB>имя» по строке на предмет, в порядке справочника."""
    return "\n".join(f"{path.name}\t{name}" for path, name in entries)


def read_manifest(path: Path) -> str | None:
    """Список листа из текста PNG (iTXt или tEXt под ключом KEY); None — его нет."""
    data = path.read_bytes()
    if not data.startswith(PNG_SIGNATURE):
        return None
    at = len(PNG_SIGNATURE)
    while at + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + length]
        at += 12 + length
        if kind == b"iTXt":
            key, _, rest = body.partition(b"\0")
            if key.decode("latin-1") != KEY or len(rest) < 2:
                continue
            compressed = rest[0] == 1
            # Дальше — язык и переведённый ключ, оба до нуля, потом сам текст.
            _lang, _, rest = rest[2:].partition(b"\0")
            _tkey, _, text = rest.partition(b"\0")
            return (zlib.decompress(text) if compressed else text).decode("utf-8")
        if kind == b"tEXt":
            key, _, text = body.partition(b"\0")
            if key.decode("latin-1") == KEY:
                return text.decode("latin-1")
        if kind == b"IEND":
            break
    return None


def check() -> int:
    """Лист свежий: список в картинке тот же, что строки справочника."""
    entries = items()
    if not entries:
        print("item_sheet: в docs/blocks.md нет строк с иконками — сначала tools/item_guide.gd")
        return 1
    if not OUT.exists():
        print(f"item_sheet: нет листа {OUT.relative_to(ROOT).as_posix()} — python tools/item_sheet.py")
        return 1
    sheet = read_manifest(OUT)
    want = manifest(entries)
    if sheet == want:
        print(f"item_sheet: лист свежий, предметов {len(entries)}")
        return 0
    had = sheet.splitlines() if sheet else []
    now = want.splitlines()
    added = [row.split("\t")[-1] for row in now if row not in had]
    gone = [row.split("\t")[-1] for row in had if row not in now]
    print(f"item_sheet: лист {OUT.relative_to(ROOT).as_posix()} отстал от docs/blocks.md — пересобери: python tools/item_sheet.py")
    if sheet is None:
        print("  в листе нет списка предметов (собран до проверки)")
    print(f"  в справочнике {len(now)}, в листе {len(had)}")
    if added:
        print("  нет в листе: " + ", ".join(added[:12]) + (" …" if len(added) > 12 else ""))
    if gone:
        print("  лишние в листе: " + ", ".join(gone[:12]) + (" …" if len(gone) > 12 else ""))
    if not added and not gone:
        print("  другой порядок предметов")
    return 1


def label_font():
    from PIL import ImageFont

    for path in FONTS:
        if path.exists():
            return ImageFont.truetype(str(path), 12)
    return None


def build() -> int:
    from PIL import Image, ImageDraw
    from PIL.PngImagePlugin import PngInfo

    entries = items()
    if not entries:
        print("item_sheet: в docs/blocks.md нет строк с иконками — сначала tools/item_guide.gd")
        return 1
    missing = [str(path) for path, _name in entries if not path.exists()]
    if missing:
        print("item_sheet: нет картинок:", ", ".join(missing))
        return 1
    font = label_font()
    rows = (len(entries) + COLUMNS - 1) // COLUMNS
    sheet = Image.new("RGB", (CELL_W * COLUMNS, CELL_H * rows), (34, 38, 46))
    draw = ImageDraw.Draw(sheet)
    for index, (path, name) in enumerate(entries):
        x = (index % COLUMNS) * CELL_W
        y = (index // COLUMNS) * CELL_H
        icon = Image.open(path).convert("RGBA").resize((ICON, ICON), Image.NEAREST)
        sheet.paste(icon, (x + (CELL_W - ICON) // 2, y + 8), icon)
        if font is not None:
            width = draw.textlength(name, font=font)
            draw.text((x + (CELL_W - width) / 2, y + ICON + 16), name, font=font, fill=(235, 235, 225))
    info = PngInfo()
    info.add_itxt(KEY, manifest(entries))
    sheet.save(OUT, pnginfo=info)
    print(f"item_sheet: предметов {len(entries)}, лист {sheet.width}x{sheet.height} -> {OUT.relative_to(ROOT).as_posix()}")
    return 0


def main() -> int:
    if "--check" in sys.argv[1:]:
        return check()
    return build()


if __name__ == "__main__":
    sys.exit(main())
