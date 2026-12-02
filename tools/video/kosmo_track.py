"""Где в кадре котики и облачка реплик: трекер для виртуальной камеры перемонтажа.

    python tools/video/kosmo_track.py k1        # videos/kosmosklon/motion/track_k1.json

Запись Космосклона идёт камерой игры (котики обычно у центра, но не всегда). Чтобы
виртуальная камера монтажа подъезжала к героям, а не в пустое небо, ищем их по примете:
красный шарф и коричневая шапка-ушанка над ним (оба котика одеты так на этой карте), и
облачко реплики (кремовый прямоугольник). Кадры записи 30 к/с, проверяем каждый третий.
"""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
FF = ROOT / ".tools" / "ffmpeg" / "ffmpeg.exe"
VID = ROOT / "videos" / "kosmosklon"
W, H = 1280, 720
STEP = 3


def cats(arr):
    """Котики: [cx, cy, ширина шарфа] — центр шарфа в пикселях записи."""
    r = arr[..., 0].astype(np.int16)
    g = arr[..., 1].astype(np.int16)
    b = arr[..., 2].astype(np.int16)
    scarf = (r > 150) & (r < 220) & (g > 30) & (g < 85) & (b > 40) & (b < 100) & (r - g > 95)
    hat = (r > 74) & (r < 108) & (g > 40) & (g < 72) & (b > 22) & (b < 60)
    sc = ndimage.binary_closing(scarf, structure=np.ones((3, 5)))
    lab, _ = ndimage.label(sc)
    out = []
    for i, sl in enumerate(ndimage.find_objects(lab), 1):
        h = sl[0].stop - sl[0].start
        w = sl[1].stop - sl[1].start
        area = int((lab[sl] == i).sum())
        if not (8 <= w <= 70 and 3 <= h <= 22 and area >= 20 and w >= h * 1.6):
            continue
        cy = (sl[0].start + sl[0].stop) / 2
        cx = (sl[1].start + sl[1].stop) / 2
        reach = max(14, int(w * 1.4))
        y0 = int(max(0, cy - reach))
        y1 = int(max(0, cy - 3))
        x0 = int(max(0, cx - w))
        x1 = int(min(W, cx + w))
        if int(hat[y0:y1, x0:x1].sum()) < max(8, area // 6):
            continue
        out.append([round(cx, 1), round(cy, 1), w])
    return out


def bubbles(arr):
    """Облачка реплик: [x0, y0, x1, y1]."""
    r = arr[..., 0].astype(np.int16)
    g = arr[..., 1].astype(np.int16)
    b = arr[..., 2].astype(np.int16)
    cream = (r > 238) & (g > 230) & (b > 200) & (b < 245) & (r - b > 10)
    lab, _ = ndimage.label(ndimage.binary_closing(cream, structure=np.ones((5, 5))))
    out = []
    for i, sl in enumerate(ndimage.find_objects(lab), 1):
        h = sl[0].stop - sl[0].start
        w = sl[1].stop - sl[1].start
        if w >= 60 and h >= 18 and (lab[sl] == i).mean() > 0.55:
            out.append([sl[1].start, sl[0].start, sl[1].stop, sl[0].stop])
    return out


def main(take):
    src = VID / "raw" / f"{take}.avi"
    out = VID / "motion" / f"track_{take}.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    proc = subprocess.Popen([str(FF), "-v", "error", "-i", str(src), "-vf", f"select='not(mod(n\\,{STEP}))'",
                             "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE)
    frames = {}
    n = 0
    size = W * H * 3
    while True:
        buf = proc.stdout.read(size)
        if len(buf) < size:
            break
        arr = np.frombuffer(buf, np.uint8).reshape(H, W, 3)
        frames[n * STEP] = {"cats": cats(arr), "bubbles": bubbles(arr)}
        n += 1
        if n % 300 == 0:
            print(n * STEP, flush=True)
    proc.wait()
    out.write_text(json.dumps({"step": STEP, "frames": frames}), encoding="utf-8")
    found = sum(1 for f in frames.values() if f["cats"])
    print(out, len(frames), "кадров, котики найдены в", found)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "k1")
