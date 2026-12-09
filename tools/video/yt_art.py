"""Картинки для YouTube: превью (1280×720 и 1080×1920 для Shorts) и фон концовки.

Пиксельная игра — пиксельные значки: лайк и колокольчик рисуются сеткой, котики —
из tools/video/cat_pose.gd (videos/brand/cats/*.png), кадры — из записи игры
(увеличение «по ближайшему», без мыла). Шрифт — Segoe UI Black (кириллица).
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
CATS = ROOT / "videos" / "brand" / "cats"
FONT_BLACK = "C:/Windows/Fonts/seguibl.ttf"
FONT_BOLD = "C:/Windows/Fonts/segoeuib.ttf"
INK = (27, 35, 48)
YELLOW = (255, 216, 110)
RED = (229, 45, 39)
WHITE = (255, 255, 255)

# Пиксельные значки: # — контур, w — белый, b — рукав, y — золото.
THUMB = [
    ".......##.......",
    "......#ww#......",
    "......#ww#......",
    ".....#www#......",
    ".....#www#......",
    "....#wwww######.",
    "###.#wwwwwwwwww#",
    "#b##wwwwwwwwww#.",
    "#b#wwwwwwwwwwww#",
    "#b#wwwwwwwwwww#.",
    "#b#wwwwwwwwwwww#",
    "#b##wwwwwwwwww#.",
    "###.##########..",
]
BELL = [
    "......##......",
    ".....#yy#.....",
    "....#yyyy#....",
    "...#yyyyyy#...",
    "...#yyyyyy#...",
    "...#yyyyyy#...",
    "..#yyyyyyyy#..",
    "..#yyyyyyyy#..",
    ".#yyyyyyyyyy#.",
    "##############",
    ".....#yy#.....",
    "......##......",
]
PIX = {"#": INK + (255,), "w": WHITE + (255,), "b": (88, 150, 214, 255), "y": YELLOW + (255,)}


def pixel_icon(grid, scale):
    h = len(grid)
    w = max(len(r) for r in grid)
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for y, row in enumerate(grid):
        for x, ch in enumerate(row):
            if ch in PIX:
                im.putpixel((x, y), PIX[ch])
    return im.resize((w * scale, h * scale), Image.NEAREST)


def font(size, black=True):
    return ImageFont.truetype(FONT_BLACK if black else FONT_BOLD, size)


def text_outlined(draw, xy, text, size, fill=WHITE, stroke=10, anchor="mm", black=True, shadow=6):
    f = font(size, black)
    x, y = xy
    if shadow:
        draw.text((x + shadow, y + shadow), text, font=f, fill=(0, 0, 0, 160), anchor=anchor,
                  stroke_width=stroke, stroke_fill=(0, 0, 0, 160))
    draw.text((x, y), text, font=f, fill=fill, anchor=anchor, stroke_width=stroke, stroke_fill=INK)
    return draw.textbbox((x, y), text, font=f, anchor=anchor, stroke_width=stroke)


def fit_size(text, max_w, size, black=True, stroke=10):
    """Самый крупный кегль ≤ size, при котором строка влезает в max_w."""
    s = size
    while s > 20:
        f = font(s, black)
        box = f.getbbox(text, stroke_width=stroke)
        if box[2] - box[0] <= max_w:
            return s
        s -= 4
    return s


def line_below(draw, xy, text, size, floor, stroke=10):
    """Высота центра строки заголовка, которая стоит под другой; floor — низ строки над ней.
    Шаг строк считается по кеглю верхней, и крупная строка под мелкой наезжала на её буквы. Теперь нижняя
    опускается ровно настолько, чтобы её обводка заходила на верхнюю не дальше толщины обводки: контуры
    сливаются, буквы целы. Точки «Ё» и «Й» в счёт не идут: они выше заглавных и встают между буквами."""
    x, y = xy
    plain = text.replace("Ё", "Е").replace("Й", "И")
    top = draw.textbbox((x, y), plain, font=font(size, True), anchor="mm", stroke_width=stroke)[1]
    return y + max(0.0, floor - stroke - top)


def cat(name, height):
    im = Image.open(CATS / f"{name}.png").convert("RGBA")
    w = round(im.width * height / im.height)
    return im.resize((w, height), Image.NEAREST)


def crop_zoom(frame, center, zoom, size=(1280, 720)):
    """Кусок кадра вокруг center (в px кадра) с увеличением zoom → size, по ближайшему."""
    fw, fh = frame.size
    cw, ch = size[0] / zoom, size[1] / zoom
    cx = min(max(center[0], cw / 2), fw - cw / 2)
    cy = min(max(center[1], ch / 2), fh - ch / 2)
    box = (round(cx - cw / 2), round(cy - ch / 2), round(cx + cw / 2), round(cy + ch / 2))
    return frame.crop(box).resize(size, Image.NEAREST)


def punch(im, sat=1.35, contrast=1.12, bright=1.04):
    im = ImageEnhance.Color(im).enhance(sat)
    im = ImageEnhance.Contrast(im).enhance(contrast)
    return ImageEnhance.Brightness(im).enhance(bright)


def vignette(im, strength=0.55):
    w, h = im.size
    mask = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(mask)
    d.ellipse((-w * 0.25, -h * 0.35, w * 1.25, h * 1.35), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(min(w, h) * 0.18))
    dark = Image.new("RGB", (w, h), (0, 0, 0))
    return Image.composite(im, Image.blend(im, dark, strength), mask)


def sticker(draw, center, text, size=44, fill=YELLOW, ink=INK, pad=(26, 12), angle_box=None):
    f = font(size)
    box = draw.textbbox(center, text, font=f, anchor="mm")
    r = (box[0] - pad[0], box[1] - pad[1], box[2] + pad[0], box[3] + pad[1])
    draw.rounded_rectangle((r[0] + 6, r[1] + 6, r[2] + 6, r[3] + 6), radius=18, fill=(0, 0, 0, 150))
    draw.rounded_rectangle(r, radius=18, fill=fill, outline=ink, width=6)
    draw.text(center, text, font=f, fill=ink, anchor="mm")
    return r


def _button_width(d, scale=1.0):
    f = font(int(40 * scale))
    tb = d.textbbox((0, 0), "ПОДПИСАТЬСЯ", font=f)
    bell = len(BELL[0]) * max(2, int(5 * scale))
    return int(tb[2] - tb[0] + bell + 90 * scale)


def subscribe_button(img, center, scale=1.0):
    """Красная кнопка «ПОДПИСАТЬСЯ» с колокольчиком — как на YouTube, но пиксельно."""
    d = ImageDraw.Draw(img)
    f = font(int(40 * scale))
    text = "ПОДПИСАТЬСЯ"
    tb = d.textbbox((0, 0), text, font=f)
    tw, th = tb[2] - tb[0], tb[3] - tb[1]
    bell = pixel_icon(BELL, max(2, int(5 * scale)))
    w = int(tw + bell.width + 90 * scale)
    h = int(max(th, bell.height) + 40 * scale)
    x0, y0 = int(center[0] - w / 2), int(center[1] - h / 2)
    d.rounded_rectangle((x0 + 7, y0 + 7, x0 + w + 7, y0 + h + 7), radius=int(16 * scale), fill=(0, 0, 0, 150))
    d.rounded_rectangle((x0, y0, x0 + w, y0 + h), radius=int(16 * scale), fill=RED, outline=INK, width=6)
    d.text((x0 + int(30 * scale), y0 + h / 2), text, font=f, fill=WHITE, anchor="lm")
    img.alpha_composite(bell, (x0 + w - bell.width - int(24 * scale), int(y0 + (h - bell.height) / 2)))
    return (x0, y0, x0 + w, y0 + h)


def outro_card(bg_frame, title, big, out_png, size=(1280, 720)):
    """Фон концовки без котиков (котики — отдельными слоями, прыгают в ffmpeg): размытый
    последний кадр, вопрос сверху, призыв крупно, лайк и кнопка «ПОДПИСАТЬСЯ» внизу."""
    w, h = size
    bg = bg_frame.convert("RGB").resize(size, Image.LANCZOS).filter(ImageFilter.GaussianBlur(7))
    bg = ImageEnhance.Brightness(bg).enhance(0.55)
    img = bg.convert("RGBA")
    d = ImageDraw.Draw(img)
    s1 = fit_size(title, w - 160, 64)
    text_outlined(d, (w / 2, h * 0.14), title, s1, fill=YELLOW, stroke=8)
    s2 = fit_size(big, w - 160, 92)
    text_outlined(d, (w / 2, h * 0.30), big, s2, fill=WHITE, stroke=10)
    # Нижний ряд по центру между котиками: [лайк] ЛАЙК  [ПОДПИСАТЬСЯ 🔔].
    like = pixel_icon(THUMB, 6)
    lf = font(48)
    like_w = like.width + 14 + (d.textbbox((0, 0), "ЛАЙК", font=lf, stroke_width=7)[2])
    btn_w = _button_width(d, 0.82)
    gap = 34
    x0 = w / 2 - (like_w + gap + btn_w) / 2
    cy = h * 0.80
    img.alpha_composite(like, (int(x0), int(cy - like.height / 2)))
    text_outlined(d, (x0 + like.width + 14, cy), "ЛАЙК", 48, anchor="lm", stroke=7)
    subscribe_button(img, (x0 + like_w + gap + btn_w / 2, cy), scale=0.82)
    text_outlined(d, (w / 2, h * 0.93), "KirBorgG", 34, fill=YELLOW, stroke=6, black=False, shadow=3)
    img.convert("RGB").save(out_png)
    return out_png


TITLE_TOP = 10      # ближе стольких px к верхнему краю заголовок превью не подходит


def thumbnail(frame, center, zoom, lines, out_jpg, cats=(), sticker_text=None, sticker_at=(0.79, 0.60),
              size=(1280, 720), lines_y=0.17, line_size=128, accent_line=1):
    """Превью: увеличенный кусок кадра, яркость и виньетка, 1–2 строки крупно, котики
    по бокам, наклейка-акцент. lines — строки; accent_line — какая строка жёлтая."""
    w, h = size
    img = vignette(punch(crop_zoom(frame.convert("RGB"), center, zoom, size)), 0.5).convert("RGBA")
    d = ImageDraw.Draw(img)
    for name, x_frac, height, flip in cats:
        c = cat(name, int(h * height))
        if flip:
            c = c.transpose(Image.FLIP_LEFT_RIGHT)
        img.alpha_composite(c, (int(w * x_frac - c.width / 2), h - c.height + int(h * 0.04)))
    y = h * lines_y
    floor = 0.0
    for i, line in enumerate(lines):
        s = fit_size(line, w - 90, line_size, stroke=12)
        if i == 0:
            # Короткая строка рисуется крупно: у верха кадра её срезал бы край (у «Ё» пропадали точки).
            top = d.textbbox((w / 2, y), line, font=font(s, True), anchor="mm", stroke_width=12)[1]
            y += max(0.0, TITLE_TOP - top)
        else:
            y = line_below(d, (w / 2, y), line, s, floor, stroke=12)
        box = text_outlined(d, (w / 2, y), line, s, fill=YELLOW if i == accent_line else WHITE, stroke=12, shadow=8)
        floor = box[3]
        y = floor + s * 0.42
    if sticker_text:
        sticker(d, (w * sticker_at[0], h * sticker_at[1]), sticker_text, size=int(min(w, h) * 0.065))
    text_outlined(d, (w - 24, h - 22), "KirBorgG", int(min(w, h) * 0.045), fill=YELLOW, stroke=5,
                  anchor="rs", black=False, shadow=3)
    img = img.convert("RGB")
    img.save(out_jpg, quality=92, optimize=True)
    return out_jpg
