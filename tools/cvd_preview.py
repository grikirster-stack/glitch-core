"""Как видит лучи ребёнок с дальтонизмом (docs/adr/0030-color-marks.md).

Симуляция Machado, Oliveira, Fernandes (2009) полной силы, в линейном RGB; разница цветов —
ΔE CIE76 в Lab (D65). Цвета луча — BeamColors.COLOR из scripts/world/beam_colors.gd.

    python tools/cvd_preview.py --pairs
        ближайшие пары цветов луча: обычное зрение, протанопия, дейтеранопия, тританопия;
    python tools/cvd_preview.py IN.png OUT.png [--crop X0,Y0,X1,Y1] [--scale 0.6]
        кадр три раза рядом: обычное зрение, протанопия, дейтеранопия (слева направо).
"""

import argparse
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
BEAMS = ROOT / "scripts" / "world" / "beam_colors.gd"
NAMES = ["красный", "зелёный", "жёлтый", "синий", "пурпурный", "голубой", "белый"]

CVD = {
    "протанопия": np.array([[0.152286, 1.052583, -0.204868],
                            [0.114503, 0.786281, 0.099216],
                            [-0.003882, -0.048116, 1.051998]]),
    "дейтеранопия": np.array([[0.367322, 0.860646, -0.227968],
                              [0.280085, 0.672501, 0.047413],
                              [-0.011820, 0.042940, 0.968881]]),
    "тританопия": np.array([[1.255528, -0.076749, -0.178779],
                            [-0.078411, 0.930809, 0.147602],
                            [0.004733, 0.691367, 0.303900]]),
}


def to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def simulate(rgb, matrix):
    """sRGB 0…1 (последняя ось — каналы) → то же, как видит глаз с этой матрицей."""
    return to_srgb(to_linear(rgb) @ matrix.T)


def lab(rgb):
    xyz = to_linear(rgb) @ np.array([[0.4124, 0.3576, 0.1805],
                                     [0.2126, 0.7152, 0.0722],
                                     [0.0193, 0.1192, 0.9505]]).T
    t = xyz / np.array([0.95047, 1.0, 1.08883])
    f = np.where(t > (6 / 29) ** 3, np.cbrt(t), t / (3 * (6 / 29) ** 2) + 4 / 29)
    return np.array([116 * f[1] - 16, 500 * (f[0] - f[1]), 200 * (f[1] - f[2])])


def beam_colors():
    """Цвета луча по маскам 1…7 из Beams.COLOR (белый — Color.WHITE)."""
    text = BEAMS.read_text(encoding="utf-8")
    block = text[text.index("const COLOR: Array[Color] = ["):]
    block = block[:block.index("]\n")]
    out = []
    for line in block.splitlines()[1:]:
        m = re.search(r'Color\("#([0-9A-Fa-f]{6})"\)', line)
        if m:
            h = m.group(1)
            out.append(np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]))
        elif "Color.WHITE" in line:
            out.append(np.array([1.0, 1.0, 1.0]))
    if len(out) != 7:
        sys.exit("cvd_preview: в Beams.COLOR не семь цветов: %d" % len(out))
    return out


def pairs(colors, matrix=None, top=3):
    seen = [simulate(c, matrix) if matrix is not None else c for c in colors]
    out = []
    for i in range(len(seen)):
        for j in range(i + 1, len(seen)):
            out.append((float(np.linalg.norm(lab(seen[i]) - lab(seen[j]))), NAMES[i], NAMES[j]))
    out.sort()
    return out[:top]


def print_pairs():
    colors = beam_colors()
    rows = [("обычное зрение", None)] + list(CVD.items())
    for title, matrix in rows:
        near = ", ".join("%s и %s — %.1f" % (a, b, d) for d, a, b in pairs(colors, matrix))
        print("%s: %s" % (title, near))


def preview(src, dst, crop, scale):
    img = Image.open(src).convert("RGB")
    if crop:
        img = img.crop(crop)
    rgb = np.asarray(img).astype(float) / 255.0
    frames = [rgb] + [simulate(rgb, CVD[k]) for k in ("протанопия", "дейтеранопия")]
    gap = 12
    w, h = img.size
    sheet = Image.new("RGB", (w * 3 + gap * 2, h), (24, 20, 28))
    for k, f in enumerate(frames):
        sheet.paste(Image.fromarray((f * 255).round().astype(np.uint8)), (k * (w + gap), 0))
    if scale != 1.0:
        sheet = sheet.resize((round(sheet.width * scale), round(sheet.height * scale)), Image.LANCZOS)
    sheet.save(dst)
    print("cvd_preview: %s, %dx%d" % (dst, sheet.width, sheet.height))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("src", nargs="?")
    ap.add_argument("dst", nargs="?")
    ap.add_argument("--pairs", action="store_true")
    ap.add_argument("--crop", default="")
    ap.add_argument("--scale", type=float, default=1.0)
    args = ap.parse_args()
    if args.pairs:
        print_pairs()
        return
    if not args.src or not args.dst:
        ap.error("нужны IN.png и OUT.png или --pairs")
    crop = tuple(int(v) for v in args.crop.split(",")) if args.crop else None
    preview(args.src, args.dst, crop, args.scale)


if __name__ == "__main__":
    main()
