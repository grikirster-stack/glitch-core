"""Лист всех предметов игры: иконки из docs/img/items с именами из docs/blocks.md.

Нужен, чтобы видеть все предметы рядом: один ли стиль, не похожи ли две иконки друг на
друга, все ли имена понятны. Сначала обнови справочник и иконки:

    godot --headless --path . --script res://tools/item_guide.gd
    godot --path . --windowed --position -10000,-10000 --script res://tools/gallery_dump.gd -- --items-only
    python tools/item_sheet.py

Пишет docs/img/items_sheet.png. Подписи — системным шрифтом с кириллицей (Arial, DejaVu);
если его нет, лист выходит без подписей.
"""

import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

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


def items() -> list[tuple[Path, str]]:
    found = []
    for line in DOC.read_text(encoding="utf-8").splitlines():
        match = ROW.match(line)
        if match:
            found.append((ROOT / "docs" / match.group(1), match.group(2).strip()))
    return found


def label_font():
    for path in FONTS:
        if path.exists():
            return ImageFont.truetype(str(path), 12)
    return None


def main() -> int:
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
    sheet.save(OUT)
    print(f"item_sheet: предметов {len(entries)}, лист {sheet.width}x{sheet.height} -> {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
