"""Монтаж вертикальных историй KirBorgG (пилот 01): Reel (ig) и Short (yt) из общего дубля.

    python3 tools/video/vertical_edit.py v01 a3

Без заставки kirborgg_intro.mp4, её звука и финальной заставки: ролик начинается с действия. Куски —
кадры записи (30 к/с, правая граница не входит), вид — весь кадр ×2 или крупный план с целым увеличением
(пиксели ровные); ускорение и замедление — только с меткой в кадре. Где что случилось, монтаж узнаёт по
самой записи и по ответам игры в <дубль>_marks.json: лента и счёт, клавиши, рост цветка, сердечки, яблоки.

Поверх кадра — рисунки монтажа по данным игры (карточка ленты, клавиши, табло, шкала роста, метки
«ПОВТОР» и «РОСТ УСКОРЕН», обводка блока) и реплики крупно внизу цветом говорящего (Кир жёлтый, Тим
сиреневый). Звук — игра, голос MiniMax (tools/video/physics_tts.py, одна запись на реплику во всех версиях),
музыка проекта (tools/video/resort_music.py) под голосом тише, в V02 — звон лифта (звук монтажа);
громкость −15 LUFS, истинный пик ≤ −1,5 dBTP.
Если речь реплики не успевает кончиться за 0,1 с до конца ролика, сборка останавливается.
Выход в videos/kirborgg_vertical/pilot01/<код>/: <код>_ig.mp4, <код>_yt.mp4, их .ru.srt, чистые версии
<код>_ig_clean.mp4 и <код>_yt_clean.mp4 (игра и музыка, без речи, подписей и рисунков монтажа), edit.json.
Обложку собирают отдельно, из кадра записи.
"""
import json
import math
from pathlib import Path
import re
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "video"))
import physics_env as ENV  # noqa: E402  (пути ffmpeg)
import resort_edit as RE  # noqa: E402
import resort_music as RM  # noqa: E402

FFMPEG, FFPROBE = str(ENV.FFMPEG), str(ENV.FFPROBE)
OUT = ROOT / "videos" / "kirborgg_vertical" / "pilot01"
DOCS = ROOT / "docs" / "video_instagram_shorts"
FPS = 30
W, H = 1080, 1920
RAW_W, RAW_H = 540, 960
FONT_CANDIDATES = ("/usr/share/fonts/truetype/ubuntu/Ubuntu-B.ttf",
                   "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                   "C:/Windows/Fonts/segoeuib.ttf")
FONT = next((f for f in FONT_CANDIDATES if Path(f).exists()), FONT_CANDIDATES[0])
SAFE = (90, 900)                      # рабочие поля по x (docs/video_instagram_shorts.md, «Текст»)
CAPTION_TOP = 1262                    # реплики — на земле под линией поля, выше нижней границы 1480
COLORS = {"kir": (255, 216, 74), "tim": (217, 194, 255)}
STROKE = (20, 26, 36)
TARGET_LUFS, TARGET_TP = -15.0, -1.5


def run(cmd, **kw):
    return subprocess.run([str(c) for c in cmd], check=True, **kw)


def duration(path):
    out = subprocess.run([FFPROBE, "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                         capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def speech_end(path, floor_db=-40.0):
    """Где в файле реплики кончается речь (без хвоста тишины), с."""
    log = subprocess.run([FFMPEG, "-hide_banner", "-nostats", "-i", str(path), "-af",
                          f"silencedetect=n={floor_db}dB:d=0.08", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    total = duration(path)
    starts = [float(x) for x in re.findall(r"silence_start: (-?\d+(?:\.\d+)?)", log)]
    ends = [float(x) for x in re.findall(r"silence_end: (-?\d+(?:\.\d+)?)", log)]
    if starts and (len(ends) < len(starts) or ends[-1] >= total - 0.03):
        return starts[-1]
    return total


# ------------------------------------------------------------------ ЧТО В ЗАПИСИ

def band(src, f0, f1, y0, y1, x0=0, x1=RAW_W):
    """Кадры [f0, f1) записи, полоса y0..y1 × x0..x1, RGB uint8 (n, h, w, 3)."""
    w, h = x1 - x0, y1 - y0
    cmd = [FFMPEG, "-v", "error", "-i", str(src), "-vf",
           f"select=between(n\\,{f0}\\,{f1 - 1}),crop={w}:{h}:{x0}:{y0}", "-fps_mode", "passthrough",
           "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    data = np.frombuffer(subprocess.run(cmd, capture_output=True, check=True).stdout, dtype=np.uint8)
    n = data.size // (w * h * 3)
    return data[: n * w * h * 3].reshape(n, h, w, 3)


def spans(flags, f0):
    out, cur = [], None
    for i, flag in enumerate(flags):
        if flag and cur is None:
            cur = [f0 + i, f0 + i]
        elif flag:
            cur[1] = f0 + i
        elif cur is not None:
            out.append(tuple(cur))
            cur = None
    if cur is not None:
        out.append(tuple(cur))
    return out


def ball_x(frame):
    """Где мяч (синяя половина рядом с красной) в полосе кадра; None — не видно."""
    r, g, b = (frame[..., k].astype(int) for k in range(3))
    blue = (b > 160) & (r < 110) & (g < 160)
    ys, xs = np.nonzero(blue)
    if xs.size < 4:
        return None
    cx, cy = np.median(xs), np.median(ys)
    sel = (np.abs(xs - cx) < 20) & (np.abs(ys - cy) < 20)
    return float(xs[sel].mean())


def detect_v01(src, marks):
    """События дубля V01 по кадрам записи: окна пульта, надписи отказа, курсор и вставка «шаг», удар и гол."""
    m = marks
    f0, f1 = m["старт"], m["конец"] + 1
    lab = band(src, f0, f1, 450, 500)
    dark = [int(((fr[..., 0] < 70) & (fr[..., 1] < 70) & (fr[..., 2] < 80)).sum()) for fr in lab]
    windows = spans([d > 20000 for d in dark], f0)
    refusals = spans([3000 < d < 20000 for d in dark], f0)
    ev = {"windows": windows, "refusals": refusals}

    def tape_change(w):
        """В окне: кадр, где курсор встал перед первой клеткой, и кадр, где в первой клетке появился «шаг»."""
        tb = band(src, w[0], w[1] + 1, 85, 120)
        caret = ins = None
        for i, fr in enumerate(tb):
            slot = fr[:, 25:85].astype(int)
            yellow = int(((slot[..., 0] > 200) & (slot[..., 1] > 180) & (slot[..., 2] < 150)).sum())
            left = int((fr[:, 22:28].astype(int).mean(axis=2) > 200).sum())
            if caret is None and left > 60:
                caret = w[0] + i
            if caret is not None and ins is None and yellow > 20:
                ins = w[0] + i
        return caret, ins

    def flight(after):
        """Удар (мяч сдвинулся) и гол (мяч в створе ворот) после кадра after."""
        bf = band(src, after, after + 120, 440, 600)
        xs = [ball_x(fr) for fr in bf]
        rest = next((x for x in xs if x is not None), None)
        kick = goal = None
        for i, x in enumerate(xs):
            if x is None:
                continue
            if kick is None and rest is not None and abs(x - rest) > 1.5:
                kick = after + i
            if kick is not None and goal is None and x < 90.0:
                goal = after + i
        return kick, goal

    launch1, insert1, prep2, launch3, home, insert2 = windows[:6]
    ev["launch1"], ev["insert1"], ev["launch3"], ev["insert2"] = launch1, insert1, launch3, insert2
    ev["refusal1"] = next(r[0] for r in refusals if r[0] > launch1[1])
    ev["refusal3"] = next(r[0] for r in refusals if r[0] > launch3[1])
    ev["caret1"], ev["step1"] = tape_change(insert1)
    ev["caret2"], ev["step2"] = tape_change(insert2)
    ev["kick1"], ev["goal1"] = flight(insert1[1])
    ev["kick2"], ev["goal2"] = flight(insert2[1])
    return ev


# ------------------------------------------------------------------ РИСУНКИ ПОВЕРХ

def font(size):
    return ImageFont.truetype(FONT, size)


def wrap_caption(text, size=70):
    """Реплика шире рабочего поля — в две строки: по знаку препинания, иначе по пробелу ближе к середине."""
    f = font(size)
    width = SAFE[1] - SAFE[0]
    if "\n" in text or f.getbbox(text, stroke_width=7)[2] <= width:
        return text
    best = None
    for m in re.finditer(r" ", text):
        a, b = text[:m.start()], text[m.end():]
        wa, wb = f.getbbox(a, stroke_width=7)[2], f.getbbox(b, stroke_width=7)[2]
        if max(wa, wb) > width:
            continue
        bonus = 0 if a.endswith(("…", ".", ",", "!", "?", ":", "—")) else 120
        cost = abs(wa - wb) + bonus
        if best is None or cost < best[0]:
            best = (cost, a + "\n" + b)
    if best is None:
        raise SystemExit(f"реплика не помещается и в две строки: {text!r}")
    return best[1]


def caption_png(path, text, who, size=70, box=False):
    """Реплика: до двух строк по рабочему полю, цвет говорящего, тёмная обводка. box — тёмная плашка под
    строками (поверх окна пульта: там под репликой свой текст игры). Позиция — (x, y) на холсте."""
    f = font(size)
    lines = text.split("\n")
    widths = [f.getbbox(line, stroke_width=7)[2] for line in lines]
    if max(widths) > SAFE[1] - SAFE[0]:
        raise SystemExit(f"реплика шире рабочего поля: {text!r}")
    lh = int(size * 1.17)
    img = Image.new("RGBA", (SAFE[1] - SAFE[0], lh * len(lines) + 24), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if box:
        bw = max(widths) + 56
        d.rounded_rectangle([(img.width - bw) // 2, 0, (img.width + bw) // 2, img.height - 1], radius=20,
                            fill=(17, 22, 31, 238), outline=(84, 72, 140, 255), width=2)
    for k, line in enumerate(lines):
        w = f.getbbox(line, stroke_width=7)[2]
        d.text(((img.width - w) // 2, 6 + k * lh), line, font=f, fill=COLORS[who] + (255,), stroke_width=7,
               stroke_fill=STROKE + (255,))
    img.save(path)
    return (SAFE[0], CAPTION_TOP)


def dashed_box(d, box, color, width=5, dash=16, gap=10, radius=14):
    """Пунктирная рамка со скруглением — «пустое место» (в карточке ленты и вокруг клетки поля)."""
    x0, y0, x1, y1 = box
    r = radius
    segs = [((x0 + r, y0), (x1 - r, y0)), ((x1, y0 + r), (x1, y1 - r)), ((x1 - r, y1), (x0 + r, y1)),
            ((x0, y1 - r), (x0, y0 + r))]
    for (ax, ay), (bx, by) in segs:
        length = math.hypot(bx - ax, by - ay)
        n = max(1, int((length + gap) // (dash + gap)))
        step = length / n
        for k in range(n):
            s0, s1 = k * step, min(length, k * step + step - gap)
            d.line([(ax + (bx - ax) * s0 / length, ay + (by - ay) * s0 / length),
                    (ax + (bx - ax) * s1 / length, ay + (by - ay) * s1 / length)], fill=color, width=width)
    for cx, cy, start in ((x0 + r, y0 + r, 180), (x1 - r, y0 + r, 270), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90)):
        d.arc([cx - r, cy - r, cx + r, cy + r], start, start + 90, fill=color, width=width)


def arrow(d, x, y, w, h, color):
    """Стрелка «→» рисунком (в жирном шрифте её нет)."""
    shaft = max(6, h // 5)
    head = int(w * 0.42)
    d.rectangle([x, y + h // 2 - shaft // 2, x + w - head + 2, y + h // 2 + shaft // 2], fill=color)
    d.polygon([(x + w - head, y + h * 0.18), (x + w, y + h / 2), (x + w - head, y + h * 0.82)], fill=color)


def tape_png(path, cells):
    """Карточка ленты пульта сверху: «ЛЕНТА ПУЛЬТА» и клетки словами со стрелками; «?» — пустое место."""
    title_f, cell_f = font(30), font(58)
    pad, gap, cell_h, arrow_w = 26, 16, 88, 46
    widths = [max(118, cell_f.getbbox(c)[2] + 48) for c in cells]
    inner = sum(widths) + (len(cells) - 1) * (arrow_w + 2 * gap)
    title = "ЛЕНТА ПУЛЬТА"
    tw = title_f.getbbox(title)[2]
    pw, ph = max(inner, tw + 24) + 2 * pad, cell_h + 2 * pad + 44
    shift = (pw - 2 * pad - inner) // 2          # клетки по середине карточки
    img = Image.new("RGBA", (pw, ph), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, pw - 1, ph - 1], radius=22, fill=(17, 22, 31, 222), outline=(255, 216, 110, 255), width=3)
    d.text(((pw - tw) // 2, 14), title, font=title_f, fill=(201, 211, 230, 255))
    x, y = pad + shift, pad + 40
    for k, (c, w) in enumerate(zip(cells, widths)):
        if c == "?":
            dashed_box(d, [x + 2, y + 2, x + w - 2, y + cell_h - 2], (255, 216, 74, 255), width=5)
            col = (255, 216, 74, 255)
        else:
            d.rounded_rectangle([x, y, x + w, y + cell_h], radius=14, fill=(246, 231, 184, 255))
            col = (27, 35, 48, 255)
        cb = cell_f.getbbox(c)
        d.text((x + (w - cb[2]) // 2, y + (cell_h - (cb[3] - cb[1])) // 2 - cb[1]), c, font=cell_f, fill=col)
        x += w
        if k < len(cells) - 1:
            arrow(d, x + gap, y + cell_h // 2 - 20, arrow_w, 40, (246, 231, 184, 255))
            x += arrow_w + 2 * gap
    img.save(path)
    cx = (SAFE[0] + SAFE[1]) // 2
    return (cx - pw // 2, 236)


def cell_box(cell_x, view, cam):
    """Клетка мира (столбец, ряд поля) → прямоугольник на холсте 1080×1920 для вида view."""
    zoom, cx, cy, row = cam["zoom"], cam["cx"], cam["cy"], cam["row"]
    x0 = RAW_W / 2 + (cell_x * 16 - cx) * zoom
    y0 = RAW_H / 2 + (row * 16 - cy) * zoom
    x1, y1 = x0 + 16 * zoom, y0 + 16 * zoom
    if view == "wide":
        k, ox, oy = 2.0, 0, 0
    else:
        _, ox, oy, w, h = view
        k = W / w
    return [(x0 - ox) * k, (y0 - oy) * k, (x1 - ox) * k, (y1 - oy) * k]


def highlight_frames(folder, boxes, seconds):
    """Подсветка клеток: жёлтая рамка с мягкой заливкой пульсирует 3 раза в секунду. Кадры PNG на весь холст
    обрезаны до области рамок: (папка, x, y)."""
    folder.mkdir(parents=True, exist_ok=True)
    for old in folder.glob("*.png"):
        old.unlink()
    pad = 22
    x0 = int(min(b[0] for b in boxes)) - pad
    y0 = int(min(b[1] for b in boxes)) - pad
    x1 = int(max(b[2] for b in boxes)) + pad
    y1 = int(max(b[3] for b in boxes)) + pad
    n = int(round(seconds * FPS))
    for i in range(n):
        t = i / FPS
        k = 0.62 + 0.38 * (0.5 + 0.5 * math.cos(2 * math.pi * 3.0 * t))
        fade = min(1.0, t / 0.15, (seconds - t) / 0.2)
        a = max(0.0, min(1.0, k * fade))
        img = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        for b in boxes:
            r = [b[0] - x0 - 6, b[1] - y0 - 6, b[2] - x0 + 6, b[3] - y0 + 6]
            d.rounded_rectangle(r, radius=16, fill=(255, 216, 74, int(34 * a)))
            dashed_box(d, [r[0] - 2, r[1] - 2, r[2] + 2, r[3] + 2], (20, 26, 36, int(210 * a)), width=12, dash=20,
                       gap=12, radius=16)
            dashed_box(d, r, (255, 216, 74, int(255 * a)), width=7, dash=20, gap=12, radius=16)
        img.save(folder / f"{i:04d}.png")
    return x0, y0


# ------------------------------------------------------------------ СБОРКА

def band_audio_peaks(src, f0, f1):
    """Кадр самого громкого звука игры в [f0, f1) — щелчок E (у кадра нажатия звук на кадр-два позже)."""
    raw = subprocess.run([FFMPEG, "-v", "error", "-ss", f"{f0 / FPS:.4f}", "-t", f"{(f1 - f0) / FPS:.4f}", "-i", str(src),
                          "-vn", "-ac", "1", "-ar", "48000", "-f", "f32le", "-"], capture_output=True, check=True).stdout
    a = np.frombuffer(raw, dtype=np.float32)
    win = 48000 // FPS
    n = a.size // win
    rms = np.sqrt((a[: n * win].reshape(n, win) ** 2).mean(axis=1))
    return f0 + int(np.argmax(rms)) - 1


def seg_frames(seg):
    """Сколько кадров ролика даёт кусок (a, b, вид[, скорость])."""
    a, b = seg[0], seg[1]
    speed = seg[3] if len(seg) > 3 else 1.0
    return int(round((b - a) / speed))


def render(cut, src, folder, total_frames, clean=False):
    """Видео с рисунками (clean — без них) и звук игры; голос и музыка — в mix()."""
    segs = [tuple(s) + (1.0,) if len(s) == 3 else tuple(s) for s in cut["segments"]]
    assert sum(seg_frames(s) for s in segs) == total_frames, (cut["name"], sum(seg_frames(s) for s in segs))
    cmd = [FFMPEG, "-y", "-v", "error", "-i", str(src)]
    parts = [f"[0:v]split={len(segs)}" + "".join(f"[s{k}]" for k in range(len(segs))),
             f"[0:a]asplit={len(segs)}" + "".join(f"[t{k}]" for k in range(len(segs)))]
    for k, (a, b, view, speed) in enumerate(segs):
        if view == "wide":
            look = f"scale={W}:{H}:flags=neighbor"
        else:
            _, x, y, w, h = view
            look = f"crop={w}:{h}:{x}:{y},scale={W}:{H}:flags=neighbor"
        n_out = seg_frames((a, b, view, speed))
        if speed == 1.0:
            parts.append(f"[s{k}]trim=start_frame={a}:end_frame={b},setpts=PTS-STARTPTS,{look},setsar=1,format=rgba[v{k}]")
            parts.append(f"[t{k}]atrim=start={a / FPS:.6f}:end={b / FPS:.6f},asetpts=PTS-STARTPTS,"
                         f"aresample=48000,aformat=channel_layouts=stereo[a{k}]")
        else:
            # Замедление: каждый кадр записи повторяется, звук игры в этом куске выключен (в кадре — метка повтора).
            parts.append(f"[s{k}]trim=start_frame={a}:end_frame={b},setpts=(PTS-STARTPTS)/{speed},fps={FPS},"
                         f"trim=end_frame={n_out},{look},setsar=1,format=rgba[v{k}]")
            parts.append(f"[t{k}]atrim=start=0:end=0.01,asetpts=PTS-STARTPTS,volume=0,aresample=48000,"
                         f"aformat=channel_layouts=stereo,apad=whole_dur={n_out / FPS:.6f}[a{k}]")
    parts.append("".join(f"[v{k}][a{k}]" for k in range(len(segs))) + f"concat=n={len(segs)}:v=1:a=1[vc][game]")
    last, idx = "vc", 1
    total = total_frames / FPS
    if not clean:
        for ov in cut["overlays"]:
            if ov["kind"] == "seq":
                cmd += ["-framerate", str(FPS), "-i", str(ov["folder"] / "%04d.png")]
                parts.append(f"[{idx}:v]format=rgba,setpts=PTS-STARTPTS+{ov['t0']:.4f}/TB[o{idx}]")
            else:
                cmd += ["-loop", "1", "-framerate", str(FPS), "-t", f"{ov['t1'] - ov['t0']:.4f}", "-i", str(ov["png"])]
                fades = ""
                if ov.get("fade_in"):
                    fades += f",fade=t=in:st=0:d={ov['fade_in']}:alpha=1"
                if ov.get("fade_out"):
                    fades += f",fade=t=out:st={ov['t1'] - ov['t0'] - ov['fade_out']:.4f}:d={ov['fade_out']}:alpha=1"
                parts.append(f"[{idx}:v]format=rgba{fades},setpts=PTS-STARTPTS+{ov['t0']:.4f}/TB[o{idx}]")
            parts.append(f"[{last}][o{idx}]overlay={int(ov['x'])}:{int(ov['y'])}:eof_action=pass:"
                         f"enable='between(t,{ov['t0']:.4f},{ov['t1'] - 0.0001:.4f})'[c{idx}]")
            last, idx = f"c{idx}", idx + 1
    parts.append(f"[{last}]scale=out_range=tv:out_color_matrix=bt709,format=yuv420p,"
                 "setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709[vout]")
    video = folder / f"{cut['name']}{'_clean' if clean else ''}_video.mkv"
    cmd += ["-filter_complex", ";".join(parts), "-map", "[vout]", "-map", "[game]", "-t", f"{total:.4f}",
            "-c:v", "libx264", "-preset", "slow", "-crf", "17", "-pix_fmt", "yuv420p", "-r", str(FPS), *RE.COLOR_TAGS,
            "-c:a", "pcm_s16le", "-ar", "48000", "-ac", "2", str(video)]
    run(cmd)
    return video


def lufs(path):
    """Интегральная громкость файла, LUFS (EBU R128)."""
    log = subprocess.run([FFMPEG, "-hide_banner", "-nostats", "-i", str(path), "-af", "ebur128", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    return float(re.findall(r"I:\s+(-?\d+(?:\.\d+)?) LUFS", log)[-1])


VOICE_LUFS = -18.0                    # каждая реплика к одной громкости: Кир и Тим звучат ровно


def mix(video, voices, music, total, out, game_gain=2.8, music_vol=0.15, fx=()):
    """Игра (громче: в записи она тихая) лишь чуть тише под голосом — удар и сигнал пульта звучат между словами;
    музыка под голосом заметно тише; реплики выровнены по громкости; лимитер; затем громкость в два прохода."""
    cmd = [FFMPEG, "-y", "-v", "error", "-i", str(video)]
    voices = [v if len(v) == 3 else (v[0], v[1], 1.0) for v in voices]
    for path, _, _ in voices:
        cmd += ["-i", str(path)]
    has_music = music is not None and Path(music).exists()
    if has_music:
        cmd += ["-i", str(music)]
    fx = list(fx)
    for path, _, _ in fx:
        cmd += ["-i", str(path)]
    parts = [f"[0:a]volume={game_gain:.2f}[g0]"]
    if voices:
        for k, (path, t, tempo) in enumerate(voices, 1):
            ms = int(round(t * 1000))
            gain = 10 ** ((VOICE_LUFS - lufs(path)) / 20.0)
            speed = f"atempo={tempo:.3f}," if abs(tempo - 1.0) > 1e-3 else ""
            parts.append(f"[{k}:a]aresample=48000,aformat=channel_layouts=stereo,{speed}adelay={ms}|{ms},volume={gain:.3f}[n{k}]")
        parts.append("".join(f"[n{k}]" for k in range(1, len(voices) + 1))
                     + f"amix=inputs={len(voices)}:normalize=0:duration=longest,apad,atrim=0:{total:.4f},"
                     + f"asplit=3[vox][key][key2]")
        parts.append("[g0][key]sidechaincompress=threshold=0.08:ratio=2:attack=15:release=200[gd]")
    else:
        parts.append("[g0]anull[gd]")
    mixed = ["[gd]"] + (["[vox]"] if voices else [])
    if has_music:
        mi = len(voices) + 1
        parts.append(f"[{mi}:a]aresample=48000,aformat=channel_layouts=stereo,volume={music_vol:.3f},apad,"
                     f"atrim=0:{total:.4f},afade=t=in:st=0:d=0.25,afade=t=out:st={max(0.0, total - 0.8):.3f}:d=0.8[mus]")
        if voices:
            parts.append("[mus][key2]sidechaincompress=threshold=0.03:ratio=4:attack=20:release=400[md]")
            mixed.append("[md]")
        else:
            mixed.append("[mus]")
    base = len(voices) + 1 + (1 if has_music else 0)
    for j, (_, t, gain) in enumerate(fx):
        ms = int(round(t * 1000))
        parts.append(f"[{base + j}:a]aresample=48000,aformat=channel_layouts=stereo,adelay={ms}|{ms},volume={gain:.3f},"
                     f"apad,atrim=0:{total:.4f}[fx{j}]")
        mixed.append(f"[fx{j}]")
    parts.append("".join(mixed) + f"amix=inputs={len(mixed)}:normalize=0:duration=first,{RE.LIMITER}[a]")
    premix = out.with_suffix(".premix.wav")
    cmd += ["-filter_complex", ";".join(parts), "-map", "[a]", "-t", f"{total:.4f}", "-c:a", "pcm_s16le", str(premix)]
    run(cmd)
    # Громкость: первый проход меряет, второй приводит к −15 LUFS (линейно, если хватает запаса по пику).
    probe = subprocess.run([FFMPEG, "-hide_banner", "-nostats", "-i", str(premix), "-af",
                            f"loudnorm=I={TARGET_LUFS}:TP={TARGET_TP}:LRA=11:print_format=json", "-f", "null", "-"],
                           capture_output=True, text=True).stderr
    meas = json.loads(probe[probe.rindex("{"):probe.rindex("}") + 1])
    ln = (f"loudnorm=I={TARGET_LUFS}:TP={TARGET_TP}:LRA=11:measured_I={meas['input_i']}:measured_TP={meas['input_tp']}:"
          f"measured_LRA={meas['input_lra']}:measured_thresh={meas['input_thresh']}:offset={meas['target_offset']}:"
          f"linear=true,{RE.LIMITER},aresample=48000")
    run([FFMPEG, "-y", "-v", "error", "-i", str(video), "-i", str(premix), "-map", "0:v", "-map", "1:a",
         "-c:v", "copy", "-af", ln, "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", "-t", f"{total:.4f}",
         "-movflags", "+faststart", str(out)])
    premix.unlink()
    return meas


def srt_time(t):
    ms = int(round(t * 1000))
    return f"{ms // 3600000:02d}:{ms // 60000 % 60:02d}:{ms // 1000 % 60:02d},{ms % 1000:03d}"


def write_srt(path, rows):
    out = []
    for k, (t0, t1, text) in enumerate(rows, 1):
        out.append(f"{k}\n{srt_time(t0)} --> {srt_time(t1)}\n{text}\n")
    path.write_text("\n".join(out), encoding="utf-8")


# ------------------------------------------------------------------ V01

CAM_V01 = {"zoom": 3.0, "cx": 361.75 * 16, "cy": 640.0, "row": 41}
CLOSE_V01 = ("crop", 180, 192, 360, 640)           # крупный план: мяч, пустая клетка, котик, пульт, Кир (×3)
EMPTY_V01 = 362                                     # пустая клетка между мячом (361) и котиком (363)


def plan_v01(ev, dur):
    """Куски и рисунки обеих версий V01 по событиям дубля. dur — длины реплик, с."""
    o1, c1 = ev["launch1"]
    r1 = ev["refusal1"]
    o2, c2 = ev["insert1"]
    caret, step = ev["caret1"], ev["step1"]
    k1, g1 = ev["kick1"], ev["goal1"]
    o4, c4 = ev["launch3"]
    r3 = ev["refusal3"]
    win_from = caret - 9                             # окно: курсор встаёт перед «пни», вставка, «пуск»

    def at(segs, frame):
        """Кадр записи → секунда ролика."""
        t = 0
        for a, b, _ in segs:
            if a <= frame < b:
                return (t + frame - a) / FPS
            t += b - a
        raise ValueError(frame)

    plans = {}
    # Short (yt), 11 с: вопрос → пуск «пни» и тишина → вставка «шаг» и пуск → удар, гол, счёт 1.
    yt = [(o1 - 80, o1, "wide"), (c1 + 1, c1 + 71, "wide"), (win_from, win_from + 180, "wide")]
    t_win, t_close, t_goal = at(yt, win_from), at(yt, c2 + 1), at(yt, g1)
    t_step = at(yt, step)
    plans["yt"] = {
        "segments": yt,
        "voices": [("v01_02", 0.06), ("v01_03", 2.04), ("v01_05", 4.92), ("v01_06", round(t_goal + 0.12, 2))],
        "window": (t_win, t_close),
        "cards": [(0.0, t_win, ["?", "ПНИ"]), (t_close, 11.0, ["ШАГ", "ПНИ"])],
        "highlight": [(at(yt, r1) + 0.45, at(yt, r1) + 1.55, [EMPTY_V01], "wide")],
        "events": {"refusal": at(yt, r1), "window": t_win, "step_inserted": t_step, "run": t_close,
                   "kick": at(yt, k1), "goal": t_goal, "score_1": at(yt, g1 + 54)},
    }
    # Reel (ig), 16 с: отказ уже на экране → крупно отказ → подсказка с клеткой → вставка и пуск → удар и гол →
    # новая расстановка, та же лента — котик шагает и снова встаёт перед мячом (стык с началом).
    ig = [(r1, r1 + 60, "wide"), (r1 + 60, r1 + 150, CLOSE_V01), (r1 + 150, r1 + 240, "wide"),
          (win_from, win_from + 180, "wide"), (o4 - 34, o4, "wide"), (c4 + 1, c4 + 27, "wide")]
    assert r1 + 240 <= o2, "мало кадров отказа перед окном: нужен дубль с паузой подлиннее"
    t_win, t_close, t_goal = at(ig, win_from), at(ig, c2 + 1), at(ig, g1)
    t_far = at(ig, o4 - 34)
    plans["ig"] = {
        "segments": ig,
        "voices": [("v01_01", 0.22), ("v01_03", 2.04), ("v01_04", 5.04), ("v01_05", round(t_win - 0.06, 2)),
                   ("v01_06", round(t_goal + 0.12, 2)), ("v01_07", round(t_far + 0.1, 2))],
        "window": (t_win, t_close),
        "cards": [(0.0, 5.0, ["ПНИ"]), (5.0, t_win, ["?", "ПНИ"]), (t_close, 16.0, ["ШАГ", "ПНИ"])],
        "highlight": [(5.45, 7.75, [EMPTY_V01], "wide")],
        "events": {"refusal": 0.0, "closeup": 2.0, "window": t_win, "step_inserted": at(ig, step), "run": t_close,
                   "kick": at(ig, k1), "goal": t_goal, "score_1": at(ig, g1 + 54), "far": t_far,
                   "refusal_far": at(ig, r3) if r3 < c4 + 27 else None},
    }
    return plans



REPLAY_V02 = ("crop", 246, 522, 540, 960)           # крупный план низа трубы ×2: стенки, Кир, первые касания


def plan_v02(ev, dur):
    """Куски и рисунки V02 по журналу дубля: клавиши, отскоки, выход над стенками, приземление."""
    keys = ev["keys"]
    d_on = next(k for k in keys if k["label"] == "только D")
    c1 = next(k for k in keys if k["label"] == "взлёт1")
    c2 = next(k for k in keys if k["label"] == "взлёт2")
    d_hits = ev["d_only"].get("bounce_frames") or []
    b1 = ev["climb1"]["bounce_frames"]
    out2, land2 = ev["climb2"]["out_frame"], ev["climb2"]["land_frame"]
    press2 = c2["from"]
    base2 = press2 - 70                               # Кир уже стоит посередине после переноса на дно
    first_hit = (d_hits[0] if d_hits else d_on["from"] + 6)
    plans = {}
    # Short, 10 с: только → — отбрасывает влево; подсказка; пробел и → — взлёт; «Приехали!» со звоном; повтор ×0,5.
    yt = [(first_hit - 3, first_hit + 57, "wide"), (base2, press2, "wide"), (press2, press2 + 120, "wide"),
          (press2 - 2, press2 + 23, REPLAY_V02, 0.5)]
    t_press = 60 / FPS + 70 / FPS
    t_land = t_press + (land2 - press2) / FPS
    t_out = t_press + (out2 - press2) / FPS
    plans["yt"] = {
        "segments": yt, "raw": (1080, 1920), "caption_top": 1300,
        "voices": [("v02_01", 0.0), ("v02_04", 2.1), ("v02_05", round(t_press + 0.22, 2)), ("v02_06", round(t_land + 0.1, 2))],
        "keys_log": keys, "keys_pos": (80, 690),
        "tags": [(10.0 - 50 / FPS, 10.0, "ПОВТОР ×0,5")],
        "fx": [(None, round(t_land, 3), 0.5)],
        "events": {"d_first_hit": 3 / FPS, "press": t_press, "out": t_out, "land": t_land, "replay": 10.0 - 50 / FPS},
    }
    # Reel, 15 с: первый взлёт сразу (отскок влево при зажатых → и пробеле); только → — мимо; подсказка;
    # второй взлёт целиком; «Приехали!»; повтор первых касаний крупно ×0,5 — стык с началом.
    ig = [(b1[0] - 1, b1[0] + 59, "wide"), (d_on["from"] - 11, d_on["from"] + 88, "wide"), (base2, press2, "wide"),
          (press2, press2 + 125, "wide"), (press2 - 2, press2 + 46, REPLAY_V02, 0.5)]
    t_press = (60 + 99 + 70) / FPS
    t_land = t_press + (land2 - press2) / FPS
    t_out = t_press + (out2 - press2) / FPS
    plans["ig"] = {
        "segments": ig, "raw": (1080, 1920), "caption_top": 1300,
        "voices": [("v02_01", 0.1), ("v02_03", 2.1), ("v02_04", 5.4), ("v02_05", round(t_press + 0.22, 2)),
                   ("v02_06", round(t_land + 0.1, 2)), ("v02_07", round(15.0 - 96 / FPS + 0.1, 2))],
        "keys_log": keys, "keys_pos": (80, 690),
        "tags": [(15.0 - 96 / FPS, 15.0, "ПОВТОР ×0,5")],
        "fx": [(None, round(t_land, 3), 0.5)],
        "events": {"first_bounce": 1 / FPS, "d_press": 2.0 + 11 / FPS, "press": t_press, "out": t_out, "land": t_land,
                   "replay": 15.0 - 96 / FPS},
    }
    return plans


CLOSE_V03 = ("crop", 115, 260, 270, 480)            # крупно ×4: белка на нижней лапе и мордочка Кира
ITEM_ICONS = ROOT / "docs" / "img" / "items"


def plaque_png(path, rows, width=None, title=None, accent=(255, 216, 74)):
    """Врезка в стиле окон игры: тёмная плашка, строки — [(текст или ("icon", имя), размер, цвет)] по рядам."""
    pad, gap = 26, 12
    rendered = []
    for row in rows:
        parts, h = [], 0
        for item, size, color in row:
            if isinstance(item, tuple) and item[0] == "icon":
                icon = Image.open(ITEM_ICONS / f"{item[1]}.png").convert("RGBA").resize((size, size), Image.NEAREST)
                parts.append(("img", icon, icon.width))
                h = max(h, size)
            else:
                f = font(size)
                bb = f.getbbox(item)
                parts.append(("txt", (item, f, color), bb[2]))
                h = max(h, int(size * 1.18))
        rendered.append((parts, h, sum(p[2] for p in parts) + gap * (len(parts) - 1)))
    inner_w = max(r[2] for r in rendered)
    pw = width or inner_w + 2 * pad
    ph = sum(r[1] for r in rendered) + gap * (len(rendered) - 1) + 2 * pad + (40 if title else 0)
    img = Image.new("RGBA", (pw, ph), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, pw - 1, ph - 1], radius=22, fill=(17, 22, 31, 226), outline=accent + (255,), width=3)
    y = pad
    if title:
        tf = font(28)
        tw = tf.getbbox(title)[2]
        d.text(((pw - tw) // 2, 12), title, font=tf, fill=(201, 211, 230, 255))
        y += 40
    for parts, h, w in rendered:
        x = (pw - w) // 2
        for kind, obj, pw_ in parts:
            if kind == "img":
                img.alpha_composite(obj, (x, y + (h - obj.height) // 2))
            else:
                text_, f, color = obj
                bb = f.getbbox(text_)
                d.text((x, y + (h - (bb[3] - bb[1])) // 2 - bb[1]), text_, font=f, fill=tuple(color) + (255,))
            x += pw_ + gap
        y += h + gap
    img.save(path)
    return img.size


def plan_v03(ev, dur, tmp):
    """Куски и врезки V03: подход с пустой лапой, шишка в лапу, спуск белки, два E. Подсказка и сообщения — строки игры
    из ответов дубля (HUD у хоста прозрачный)."""
    m, f = ev["marks"], ev["facts"]
    walk, at_tree, cone, e1, e2, end = m["подход"], m["у ели"], m["шишка"], ev["e1"], ev["e2"], m["конец"]
    hint_empty = next(r["hint"] for r in f["watch"]["удирает"] if r["hint"])
    hint_cone = next(r["hint"] for r in f["watch"]["спускается"] if r["hint"])
    gift = f["feed1"]["notes"][-1]
    refusal = f["feed2"]["notes"][-1]
    c0, m0 = f["feed1"]["before"]["cones"], f["feed1"]["before"]["mush"]
    c1, m1 = f["feed1"]["after"]["cones"], f["feed1"]["after"]["mush"]
    c2, m2 = f["feed2"]["after"]["cones"], f["feed2"]["after"]["mush"]
    W_ = SAFE[1] - SAFE[0]
    pngs = {}

    def make(name, rows, **kw):
        path = tmp / f"v03_{name}.png"
        size = plaque_png(path, rows, **kw)
        pngs[name] = (path, size)
        return path, size

    white, gold, dim = (238, 242, 250), (255, 216, 74), (170, 180, 198)
    make("hint_empty", [[(hint_empty.split(" · ЛКМ")[0], 40, white)]], title="ПОДСКАЗКА ИГРЫ")
    make("hint_cone", [[(hint_cone, 46, gold)]], title="ПОДСКАЗКА ИГРЫ")
    make("in_paw", [[("в лапе:", 40, dim), (("icon", "seed_spruce"), 72, None), ("шишка ×%d" % c0, 44, white)]])
    make("trade", [[("−1", 64, (255, 150, 140)), (("icon", "seed_spruce"), 88, None), ("·", 64, dim),
                    ("+1", 64, (150, 235, 150)), (("icon", "mushroom"), 88, None)],
                   [("осталась шишка ×%d · гриб ×%d" % (c1, m1), 34, dim)]])
    frag = gift.split(" из своих")[0]                   # «Белка взяла шишку и сбросила тебе гриб» — начало строки игры
    g1, _, g2 = frag.partition(" и ")
    make("gift", [[("«" + g1, 40, white)], [("и " + g2 + "…»", 40, white)]], title="СООБЩЕНИЕ ИГРЫ")
    r1, r2 = refusal.split(" — ")[0], refusal.split(" — ")[1] if " — " in refusal else ""
    make("refusal", [[("«" + r1 + " —", 38, white)], [(r2 + "»", 38, white)]], title="СООБЩЕНИЕ ИГРЫ")
    make("same", [[(("icon", "seed_spruce"), 80, None), ("×%d" % c2, 50, white), (("icon", "mushroom"), 80, None),
                   ("×%d" % m2, 50, white)], [("запас прежний", 34, dim)]])
    for k, (p_, s_) in pngs.items():
        assert s_[0] <= W_ + 60, (k, s_)

    def top(name, t0, t1, y=246):
        p_, s_ = pngs[name]
        return {"kind": "png", "png": p_, "x": (SAFE[0] + SAFE[1]) // 2 - s_[0] // 2, "y": y, "t0": t0, "t1": t1,
                "fade_in": 0.12, "fade_out": 0.12}

    def side(name, t0, t1, y=600):
        p_, s_ = pngs[name]
        return {"kind": "png", "png": p_, "x": SAFE[1] - s_[0], "y": y, "t0": t0, "t1": t1, "fade_in": 0.12, "fade_out": 0.12}

    plans = {}
    # Short, 11 с.
    yt = [(cone - 59, cone + 1, "wide"), (cone + 1, cone + 91, "wide"), (e1 - 21, e1 + 69, "wide"), (e2 - 22, e2 + 68, "wide")]
    t_cone, t_e1, t_e2 = 59 / FPS, 5.0 + 21 / FPS, 8.0 + 22 / FPS
    plans["yt"] = {
        "segments": yt, "caption_top": 1345,
        "voices": [("v03_02", 0.05), ("v03_04", 2.25), ("v03_05", round(t_e1 + 0.15, 2)), ("v03_07", round(t_e2 + 0.15, 2))],
        "pngs": [top("hint_cone", 2.1, round(t_e1, 3)), side("trade", round(t_e1 + 0.05, 3), 8.0),
                 top("gift", round(t_e1 + 0.05, 3), 8.0), top("refusal", round(t_e2 + 0.05, 3), 11.0),
                 side("same", round(t_e2 + 0.05, 3), 11.0)],
        "events": {"cone_in_paw": t_cone, "feed1": t_e1, "feed2": t_e2},
    }
    # Reel, 17 с.
    r3_len = 96
    ig = [(walk - 2, walk + 58, "wide"), (cone - 59, cone + 31, "wide"), (cone + 31, cone + 31 + r3_len, "wide"),
          (e1 - 24, e1 + 60, "wide"), (e2 - 52, e2 + 38, "wide"), (end - 90, end, CLOSE_V03)]
    t_cone = 2.0 + 59 / FPS
    t_r4 = 5.0 + r3_len / FPS
    t_e1 = t_r4 + 24 / FPS
    t_r5 = t_r4 + 84 / FPS
    t_e2 = t_r5 + 52 / FPS
    t_r6 = t_r5 + 90 / FPS
    plans["ig"] = {
        "segments": ig, "caption_top": 1345,
        "voices": [("v03_01", 0.3), ("v03_03", 2.1), ("v03_04", 5.1), ("v03_05", round(t_e1 + 0.15, 2)),
                   ("v03_06", round(t_r5 + 0.05, 2)), ("v03_07", round(t_r6 + 0.1, 2))],
        "caption_top_at": {"v03_07": 252},              # на крупном плане внизу — рамка цели E игры
        "pngs": [top("hint_empty", 2.05, round(t_cone, 3)), side("in_paw", round(t_cone, 3), 5.0),
                 top("hint_cone", 5.0, round(t_e1, 3)), side("trade", round(t_e1 + 0.05, 3), round(t_r5, 3)),
                 top("gift", round(t_e1 + 0.05, 3), round(t_r5, 3)), top("refusal", round(t_e2 + 0.05, 3), round(t_r6, 3)),
                 side("same", round(t_e2 + 0.05, 3), round(t_r6, 3))],
        "events": {"walk_in": 2 / FPS, "cone_in_paw": t_cone, "feed1": t_e1, "feed2": t_e2, "closeup": t_r6},
    }
    return plans


def hearts_card_png(path, hearts, apples):
    """Карточка сверху: «НУЖНО 3 СЕРДЦА», три сердечка (сколько у червя в игре) и яблоки у Кира."""
    W_, H_ = 620, 214
    img = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, W_ - 1, H_ - 1], radius=22, fill=(17, 22, 31, 222), outline=(255, 216, 110, 255), width=3)
    tf = font(30)
    title = "НУЖНО 3 СЕРДЦА"
    d.text(((W_ - tf.getbbox(title)[2]) // 2, 14), title, font=tf, fill=(201, 211, 230, 255))

    def heart(cx, cy, r, on):
        pts = []
        for k in range(64):
            t = 2 * math.pi * k / 64
            x = 16 * math.sin(t) ** 3
            y = -(13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t))
            pts.append((cx + x * r / 16, cy + y * r / 16))
        if on:
            d.polygon(pts, fill=(255, 106, 138, 255), outline=(255, 214, 224, 255))
        else:
            d.polygon(pts, fill=(60, 66, 84, 255), outline=(150, 160, 180, 255))
            d.line(pts + [pts[0]], fill=(150, 160, 180, 255), width=3)

    for k in range(3):
        heart(70 + k * 92, 118, 36, k < hearts)
    apple = Image.open(ITEM_ICONS / "apple.png").convert("RGBA").resize((72, 72), Image.NEAREST)
    img.alpha_composite(apple, (370, 82))
    f = font(54)
    d.text((452, 88), "×%d" % apples, font=f, fill=(238, 242, 250, 255))
    img.save(path)
    return img.size


V04_WIDE_REPLAY = ("crop", 290, 500, 540, 960)
V04_BURROW = ("crop", 480, 500, 540, 960)
V04_NAME = ("crop", 744, 870, 270, 480)


def plan_v04(ev, dur, tmp):
    m, f = ev["marks"], ev["facts"]
    e1, e2, home = ev["e1"], ev["e2"], ev["home"]
    spawn = m["старт"] - 1
    res = f["result"]
    name = (res.get("burrow_after") or {}).get("name", "")
    cards = {}
    for key, (h, a) in {"c0": (0, 2), "c2": (2, 1), "c3": (3, 0)}.items():
        path = tmp / f"v04_{key}.png"
        size = hearts_card_png(path, h, a)
        cards[key] = (path, size)

    def card(key, t0, t1):
        p_, s_ = cards[key]
        return {"kind": "png", "png": p_, "x": (SAFE[0] + SAFE[1]) // 2 - s_[0] // 2, "y": 240, "t0": round(t0, 3),
                "t1": round(t1, 3)}

    plans = {}
    # Short, 10 с.
    yt = [(spawn, spawn + 60, "wide"), (e1 - 18, e1 + 72, "wide"), (e2 - 20, e2 + 70, "wide"), (e2 + 70, e2 + 130, V04_BURROW)]
    t1, t2, th = 2.0 + 18 / FPS, 5.0 + 20 / FPS, 5.0 + (home - e2 + 20) / FPS
    plans["yt"] = {
        "segments": yt, "raw": (1080, 1920), "caption_top": 1300, "caption_top_at": {"v04_07": 252},
        "voices": [("v04_02", 0.05), ("v04_05", round(t1 + 0.12, 2)), ("v04_06", 5.08), ("v04_07", 8.12)],
        "voice_tempo": {"v04_06": 1.09},
        "pngs": [card("c0", 0.0, t1), card("c2", t1, t2), card("c3", t2, 8.0)],
        "events": {"feed1": t1, "feed2": t2, "home": th, "burrow_closeup": 8.0},
    }
    # Reel, 18 с.
    meet = e2 - 26 - (spawn + 60)                      # встреча, первое E и жевание — одним куском, до второго E
    replay = 540 - 60 - meet - 100 - 50 - 60
    ig = [(spawn, spawn + 60, "wide"), (spawn + 60, e2 - 26, "wide"),
          (e1 - 4, e1 - 4 + replay, V04_WIDE_REPLAY), (e2 - 25, e2 + 75, "wide"), (e2 + 75, e2 + 125, V04_BURROW),
          (e2 + 125, e2 + 185, V04_NAME)]
    assert e2 - 26 >= e1 + 67 and replay >= 60, (meet, replay)
    t1 = 2.0 + (e1 - spawn - 60) / FPS
    t_rep = 2.0 + meet / FPS
    t_r5 = t_rep + replay / FPS
    t2 = t_r5 + 25 / FPS
    th = t_r5 + (home - e2 + 25) / FPS
    plans["ig"] = {
        "segments": ig, "raw": (1080, 1920), "caption_top": 1300,
        "caption_top_at": {"v04_05": 330, "v04_07": 252, "v04_08": 252},
        "voices": [("v04_01", 0.1), ("v04_03", 2.1), ("v04_04", round(t1 + 0.2, 2)), ("v04_05", round(t_rep + 0.25, 2)),
                   ("v04_06", round(t_r5 + 0.05, 2)), ("v04_07", 14.4), ("v04_08", 16.1)],
        "voice_tempo": {"v04_06": 1.09},
        "pngs": [card("c0", 0.0, t1), card("c2", t1, round(t_rep, 3)), card("c3", t2, 14.333)],
        "tags": [(round(t_rep, 3), round(t_r5, 3), "ПОВТОР")],
        "events": {"feed1": t1, "replay": t_rep, "feed2": t2, "home": th, "burrow_closeup": 14.333, "name_closeup": 16.333},
        "name": name,
    }
    return plans


V05_FLOWER = ("crop", 257, 320, 270, 480)          # крупно ×2 к общему: росток и цветок


def growth_at(log, frame):
    """Рост и доли (красный, зелёный, синий) в кадр записи — по журналу опросов игры (линейно между ними)."""
    if not log:
        return 0.0, [0.0, 0.0, 0.0]
    if frame <= log[0][0]:
        return log[0][1] or 0.0, list(log[0][2] or [0, 0, 0])
    for a, b in zip(log, log[1:]):
        if a[0] <= frame <= b[0]:
            k = (frame - a[0]) / max(1, b[0] - a[0])
            g = (a[1] or 0) + ((b[1] or 0) - (a[1] or 0)) * k
            sh = [(a[2][i] or 0) + ((b[2][i] or 0) - (a[2][i] or 0)) * k for i in range(3)]
            return g, sh
    return log[-1][1] or 0.0, list(log[-1][2] or [0, 0, 0])


BAR_COLORS = [(255, 84, 84), (84, 220, 110), (84, 140, 255)]


def bar_png(path, grow, shares, focus=None, labels=False):
    """Шкала роста: три цветные доли по порядку на одной полосе, сверху — сколько выросло (как считает игра)."""
    W_, H_ = 800, 200
    img = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, W_ - 1, H_ - 1], radius=22, fill=(17, 22, 31, 222), outline=(255, 216, 110, 255), width=3)
    tf = font(34)
    title = "РОСТ ЦВЕТКА: %d %%" % int(round(grow * 100))
    d.text((28, 16), title, font=tf, fill=(238, 242, 250, 255))
    for k, col in enumerate(BAR_COLORS):                  # три цветные точки — какие лучи будут
        cx = W_ - 150 + k * 46
        d.ellipse([cx - 14, 30, cx + 14, 58], fill=col + (255,), outline=(255, 255, 255, 200), width=2)
    x0, x1, y0, y1 = 28, W_ - 28, 82, 132
    d.rounded_rectangle([x0, y0, x1, y1], radius=12, fill=(48, 54, 70, 255))
    x = x0
    for k, sh in enumerate(shares):
        w = (x1 - x0) * max(0.0, sh)
        if w >= 1:
            a = 255 if focus is None or focus == k else 90
            d.rectangle([x, y0, x + w, y1], fill=BAR_COLORS[k] + (a,))
            if labels:
                lf = font(30)
                t = "%d %%" % int(round(sh * 100))
                tw = lf.getbbox(t)[2]
                d.text((x + w / 2 - tw / 2, y1 + 10), t, font=lf, fill=BAR_COLORS[k] + (255 if focus in (None, k) else 110,))
        x += w
    for q in (1, 2, 3):                                    # отметки четвертей
        qx = x0 + (x1 - x0) * q / 4
        d.line([(qx, y0 - 6), (qx, y0)], fill=(200, 205, 220, 255), width=2)
    img.save(path)


def plan_v05(ev, dur, tmp):
    m, f = ev["marks"], ev["facts"]
    coal, ore, crystal, bloom = m["уголь"], m["руда"], m["кристалл"], ev["bloom"]
    log = [[coal, 0.0, [0.0, 0.0, 0.0], 0, 0]] + [g for g in f["growth"] if g[0] > coal]   # до угля рост — ноль
    pre = bloom - 30
    end_rainbow = m["переливается"]                      # дальше камера уходит к контрольному ростку
    shares_final = (f.get("bloom") or {}).get("share") or [0, 0, 0]

    def lapse(a, b, n_out):
        return (a, b, "wide", (b - a) / n_out)

    def bar_seq(name, segs, t_from, t_to, labels=False, focus_plan=None):
        """Кадры шкалы на отрезке ролика [t_from, t_to): рост — по кадру записи под этим кадром ролика."""
        folder = tmp / f"v05_bar_{name}"
        folder.mkdir(parents=True, exist_ok=True)
        for old in folder.glob("*.png"):
            old.unlink()
        frames = []
        for seg in segs:
            a, b = seg[0], seg[1]
            speed = seg[3] if len(seg) > 3 else 1.0
            frames += [a + j * speed for j in range(seg_frames(seg))]
        n0, n1 = int(round(t_from * FPS)), int(round(t_to * FPS))
        cache = {}
        for i in range(n0, n1):
            g, sh = growth_at(log, frames[i]) if focus_plan is None else (1.0, shares_final)
            focus = None if focus_plan is None else focus_plan(i / FPS)
            key = (int(g * 1000), tuple(int(v * 1000) for v in sh), focus)
            if key not in cache:
                p_ = folder / f"k{len(cache):04d}.png"
                bar_png(p_, g, sh, focus=focus, labels=labels)
                cache[key] = p_
            (folder / f"{i - n0:04d}.png").write_bytes(cache[key].read_bytes())
        return {"kind": "seq", "folder": folder, "x": (SAFE[0] + SAFE[1]) // 2 - 400, "y": 240, "t0": t_from, "t1": t_to}

    plans = {}
    # Short, 11 с: вопрос → красный → зелёный → синий (рост ускорен) → раскрытие в реальном времени.
    # Крупный план — за 0,2 с до раскрытия: «Ого! Сразу радуга!» (2,7 с речи) успевает до конца 11 с.
    pre_yt = bloom - 6
    t_bloom = 8.0 + (bloom - pre_yt) / FPS
    yt = [(coal - 60, coal, "wide"), lapse(coal, ore, 60), lapse(ore, crystal, 60), lapse(crystal, pre_yt, 60),
          (pre_yt, pre_yt + 90, V05_FLOWER)]
    sp = [round((ore - coal) / 60), round((crystal - ore) / 60), round((pre_yt - crystal) / 60)]
    plans["yt"] = {
        "segments": yt, "caption_top": 1300,
        "voices": [("v05_02", 0.05), ("v05_03", 2.05), ("v05_04", 4.1), ("v05_05", 6.05),
                   ("v05_06", round(t_bloom - 0.03, 2))],
        "voice_tempo": {"v05_06": 1.06},
        "pngs": [bar_seq("yt", yt, 0.0, 8.0)],
        "tags": [(2.0, 8.0, "РОСТ УСКОРЕН ×%d" % round(sum(sp) / 3))], "tag_pos": (95, 452),
        "events": {"coal": 2.0, "copper": 4.0, "crystal": 6.0, "bloom": t_bloom},
    }
    # Reel, 18 с.
    ig = [(crystal - 30, crystal + 30, "wide"),
          (coal - 20, coal + 15, "wide"), lapse(coal + 15, ore - 15, 55),
          (ore - 15, ore + 15, "wide"), lapse(ore + 15, crystal - 30, 60),
          lapse(crystal + 30, pre - 4, 60), (pre - 4, pre + 26, "wide"),
          (pre + 26, pre + 116, V05_FLOWER), (pre + 116, end_rainbow, V05_FLOWER)]
    used = sum(seg_frames(s_) for s_ in ig)
    if used != 540:
        a_, b_, v_ = ig[-1][0], ig[-1][1], ig[-1][2]
        ig[-1] = (a_, b_ - (used - 540), v_)
    t6 = sum(seg_frames(s_) for s_ in ig[:-1]) / FPS

    def focus(t):
        k = int((t - t6 - 0.6) / 1.0)
        return None if t < t6 + 0.6 or k > 2 else k

    plans["ig"] = {
        "segments": ig, "caption_top": 1300,
        "voices": [("v05_01", 0.15), ("v05_03", 2.05), ("v05_04", 5.15), ("v05_05", 8.05), ("v05_06", 11.05),
                   ("v05_07", round(t6 + 0.1, 2))],
        "pngs": [bar_seq("ig", ig, 2.0, 11.0), bar_seq("ig_end", ig, t6, 18.0, labels=True, focus_plan=focus)],
        "tags": [(2.0 + 35 / FPS, 5.0, "РОСТ УСКОРЕН ×44"), (6.0, 11.0 - 1.0, "РОСТ УСКОРЕН ×39")], "tag_pos": (95, 452),
        "events": {"crystal_swap": 1.0, "coal": 2.0 + 20 / FPS, "copper": 5.0 + 15 / FPS, "pause": 10.0, "bloom": 11.0 + 4 / FPS,
                   "shares": t6},
    }
    return plans


CAM_V06 = {"zoom": 3.0, "cx": 354.6 * 16, "cy": 640.0, "row": 41}


def count_card_png(path, guests, table):
    """Табло сверху: сколько гостей (нажатий коврика) и сколько яблок на столе — числа из сундуков игры."""
    W_, H_ = 640, 150
    img = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, W_ - 1, H_ - 1], radius=22, fill=(17, 22, 31, 226), outline=(255, 216, 110, 255), width=3)
    lf, nf = font(30), font(64)
    d.text((34, 16), "ГОСТЕЙ", font=lf, fill=(201, 211, 230, 255))
    d.text((34, 52), str(guests), font=nf, fill=(255, 120, 120, 255) if guests == 0 else (150, 235, 150, 255))
    d.text((300, 16), "НА СТОЛЕ", font=lf, fill=(201, 211, 230, 255))
    apple = Image.open(ITEM_ICONS / "apple.png").convert("RGBA").resize((64, 64), Image.NEAREST)
    img.alpha_composite(apple, (300, 64))
    d.text((376, 52), "×%d" % table, font=nf, fill=(238, 242, 250, 255))
    img.save(path)
    return img.size


def plan_v06(ev, dur, tmp):
    m, f = ev["marks"], ev["facts"]
    lg = f["log"]
    deliveries = ev["deliveries"]                   # [(кадр, на столе)]
    d4, d8, d12 = deliveries[0], deliveries[1], deliveries[2]
    launch3, launch4 = ev["launches"][2], ev["launches"][3]
    step = m["наступил"]
    served = deliveries[-1]
    restock = m["вернул"] - 8

    def table_at(frame):
        n = 0
        for fr_, t_ in deliveries:
            if frame >= fr_:
                n = t_
        if restock <= frame < served[0]:
            n = 0
        return n

    def guests_at(frame):
        return 1 if frame >= step + 12 else 0

    def card_overlays(name, segs):
        out, cache, t = [], {}, 0
        cur, t0 = None, 0.0
        frames = []
        for seg in segs:
            frames += list(range(seg[0], seg[1]))
        for i, fr_ in enumerate(frames + [None]):
            key = None if fr_ is None else (guests_at(fr_), table_at(fr_))
            if key != cur:
                if cur is not None:
                    if cur not in cache:
                        p_ = tmp / f"v06_{name}_card{len(cache)}.png"
                        size = count_card_png(p_, *cur)
                        cache[cur] = (p_, size)
                    p_, size = cache[cur]
                    out.append({"kind": "png", "png": p_, "x": (SAFE[0] + SAFE[1]) // 2 - size[0] // 2, "y": 240,
                                "t0": round(t0, 3), "t1": round(i / FPS, 3)})
                cur, t0 = key, i / FPS
        return out

    plans = {}
    yt = [(d4[0] - 40, d4[0] + 20, "wide"), (launch3 - 20, launch3 + 70, "wide"), (step - 75, step + 15, "wide"),
          (step + 15, step + 105, "wide")]
    t_launch3, t_d12 = 2.0 + 20 / FPS, 2.0 + (d12[0] - launch3 + 20) / FPS
    plans["yt"] = {
        "segments": yt, "caption_top": 1262,
        "voices": [("v06_02", 0.05), ("v06_04", 2.1), ("v06_05", 5.1), ("v06_07", round(8.0 + (served[0] - step - 15) / FPS - 0.48, 2))],
        "pngs": card_overlays("yt", yt),
        "highlight_cam": [(round(t_launch3 - 0.3, 3), round(t_launch3 + 1.0, 3), [353], "wide", CAM_V06)],
        "events": {"delivery4": 40 / FPS, "launch3": t_launch3, "table12": t_d12, "step": 8.0 - 15 / FPS,
                   "served": 8.0 + (served[0] - step - 15) / FPS},
    }
    ig = [(d4[0] - 80, d4[0] - 20, "wide"),
          (d4[0] - 10, d4[0] + 20, "wide"), (d8[0] - 10, d8[0] + 20, "wide"), (d12[0] - 10, d12[0] + 20, "wide"),
          (launch4 - 20, launch4 + 70, "wide"), (m["снял мигалку"] - 2, m["снял мигалку"] + 88, "wide"),
          (step - 75, step + 15, "wide"), (step + 15, step + 105, "wide")]
    t_l4 = 5.0 + 20 / FPS
    plans["ig"] = {
        "segments": ig, "caption_top": 1262,
        "voices": [("v06_01", 0.1), ("v06_03", 2.05), ("v06_04", 5.1), ("v06_05", 8.1), ("v06_06", 11.6),
                   ("v06_07", round(14.0 + (served[0] - step - 15) / FPS - 0.48, 2))],
        "pngs": card_overlays("ig", ig),
        "highlight_cam": [(round(t_l4 - 0.3, 3), round(t_l4 + 1.2, 3), [353], "wide", CAM_V06)],
        "events": {"table4": 2.0 + 10 / FPS, "table8": 3.0 + 10 / FPS, "table12": 4.0 + 10 / FPS, "launch4_refusal": t_l4,
                   "blinker_off": 8.0 + 2 / FPS, "step": 14.0 - 15 / FPS, "served": 14.0 + (served[0] - step - 15) / FPS},
    }
    return plans


def ding_wav(path, seconds=1.4):
    """Звон лифта для монтажа: два тона, как у остановки лифта (звук монтажа, не игры)."""
    import wave
    sr = 48000
    t = np.arange(int(sr * seconds)) / sr
    out = np.zeros_like(t)
    for start, f0 in ((0.0, 1318.5), (0.16, 1046.5)):
        tt = np.clip(t - start, 0, None)
        env = np.where(t >= start, np.exp(-tt * 3.2) * np.minimum(1.0, tt / 0.004), 0.0)
        out += env * (np.sin(2 * np.pi * f0 * tt) + 0.35 * np.sin(2 * np.pi * 2.76 * f0 * tt) * np.exp(-tt * 6))
    out = out / np.abs(out).max() * 0.5
    pcm = (np.repeat(out[:, None], 2, axis=1) * 32767).astype(np.int16)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())
    return path


def keycaps_png(path, space_on, right_on):
    """Подсветка клавиш: сверху «Пробел — прыжок», под ним «→ (D)». Горит — что зажато в игре в этот кадр."""
    big, small = font(40), font(26)
    w, h = 230, 250
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    def key(box, label, sub, on):
        fill = (255, 216, 74, 250) if on else (17, 22, 31, 170)
        edge = (255, 240, 190, 255) if on else (120, 130, 150, 220)
        ink = (27, 35, 48, 255) if on else (170, 180, 198, 255)
        d.rounded_rectangle(box, radius=18, fill=fill, outline=edge, width=4)
        cx = (box[0] + box[2]) // 2
        if label == "→":
            arrow(d, cx - 30, box[1] + 18, 60, 40, ink)
        else:
            lb = big.getbbox(label)
            d.text((cx - (lb[2] - lb[0]) // 2, box[1] + 10 - lb[1] + 4), label, font=big, fill=ink)
        sb = small.getbbox(sub)
        d.text((cx - (sb[2] - sb[0]) // 2, box[3] - 40), sub, font=small, fill=ink)

    key([8, 6, 222, 116], "ПРОБЕЛ", "прыжок", space_on)
    key([60, 132, 170, 244], "→", "D", right_on)
    img.save(path)


def tag_png(path, text_):
    f = font(34)
    b = f.getbbox(text_)
    img = Image.new("RGBA", (b[2] + 36, 60), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, img.width - 1, img.height - 1], radius=14, fill=(17, 22, 31, 215), outline=(255, 216, 110, 255), width=3)
    d.text((18, 30 - (b[3] + b[1]) // 2), text_, font=f, fill=(255, 216, 74, 255))
    img.save(path)


def seg_time(segs):
    """Кадр записи → секунды ролика во всех кусках, где он есть: [(секунда, номер куска)]."""
    def at(frame):
        out, t = [], 0
        for k, (a, b, _) in enumerate(segs):
            if a <= frame < b:
                out.append(((t + frame - a) / FPS, k))
            t += b - a
        return out
    return at


def overlays_v01(plan, tmp, name, total):
    out = []
    for k, (t0, t1, cells) in enumerate(plan["cards"]):
        png = tmp / f"{name}_card{k}.png"
        x, y = tape_png(png, cells)
        out.append({"kind": "png", "png": png, "x": x, "y": y, "t0": t0, "t1": min(t1, total),
                    "fade_in": 0.12 if t0 > 0 else 0, "fade_out": 0.12 if t1 < total - 0.05 else 0})
    for k, (t0, t1, cells, view) in enumerate(plan["highlight"]):
        boxes = [cell_box(c, view, CAM_V01) for c in cells]
        x, y = highlight_frames(tmp / f"{name}_hl{k}", boxes, t1 - t0)
        out.append({"kind": "seq", "folder": tmp / f"{name}_hl{k}", "x": x, "y": y, "t0": t0, "t1": t1})
    return out


def overlays_keys(plan, tmp, name, total, keys_log, pos=(90, 690)):
    """Подсветка клавиш по журналу нажатий дубля: в каждый кадр ролика — то, что было зажато в этот кадр записи."""
    states = {}
    for s_on in (False, True):
        for r_on in (False, True):
            png = tmp / f"{name}_keys_{int(s_on)}{int(r_on)}.png"
            keycaps_png(png, s_on, r_on)
            states[(s_on, r_on)] = png

    def held(frame):
        space = any(e["from"] <= frame < e["to"] and 32 in e["keys"] for e in keys_log)
        right = any(e["from"] <= frame < e["to"] and 68 in e["keys"] for e in keys_log)
        return space, right

    frames = []
    for seg in plan["segments"]:
        a, speed = seg[0], (seg[3] if len(seg) > 3 else 1.0)
        frames += [held(a + int(j * speed)) for j in range(seg_frames(seg))]
    out, start = [], 0
    for i in range(1, len(frames) + 1):
        if i == len(frames) or frames[i] != frames[start]:
            out.append({"kind": "png", "png": states[frames[start]], "x": pos[0], "y": pos[1],
                        "t0": start / FPS, "t1": i / FPS})
            start = i
    return out


def build(code, take):
    vid = OUT / code
    src = vid / "raw" / f"{take}.avi"
    d = json.loads((vid / "raw" / f"{take}_marks.json").read_text(encoding="utf-8"))
    marks = {label: int(frame) for label, frame, *_ in d["marks"]}
    lines = json.loads((DOCS / code / "lines.json").read_text(encoding="utf-8"))
    voice_dir = vid / "voice"
    dur = {k: duration(voice_dir / f"{k}.mp3") for k in lines}
    tmp = vid / "tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    if code == "v01":
        ev = detect_v01(src, marks)
        plans = plan_v01(ev, dur)
    elif code == "v02":
        trd = d["facts"]["tracks"]["только D"]
        d_only = dict(d["facts"]["d_only"], bounce_frames=[r[0] for k, r in enumerate(trd) if k and r[3] != trd[k - 1][3]])
        ev = {"keys": d["facts"]["keys"], "d_only": d_only, "climb1": d["facts"]["взлёт1"],
              "climb2": d["facts"]["взлёт2"], "marks": marks}
        plans = plan_v02(ev, dur)
    elif code == "v04":
        ev = {"marks": marks, "facts": d["facts"], "e1": band_audio_peaks(src, marks["E1"] - 2, marks["E1"] + 14),
              "e2": band_audio_peaks(src, marks["E2"] - 2, marks["E2"] + 14),
              "home": band_audio_peaks(src, marks["E2"] + 50, marks["дома"] + 6)}
        plans = plan_v04(ev, dur, tmp)
    elif code == "v05":
        # Раскрытие — звук игры (Sfx «pickup» в LightBud._open) между последним «ещё нет» и «раскрылся».
        bloom = band_audio_peaks(src, marks["раскрылся"] - 14, marks["раскрылся"] + 2)
        ev = {"marks": marks, "facts": d["facts"], "bloom": bloom}
        plans = plan_v05(ev, dur, tmp)
    elif code == "v06":
        lg = d["facts"]["log"]
        deliveries, prev = [], 0
        for row in lg:
            if row[5] != prev and row[5] > 0:
                deliveries.append((row[0], row[5]))
            prev = row[5]
        launches, prev = [], None
        for row in lg:
            if prev is not None and row[1] != prev:
                launches.append(row[0])
            prev = row[1]
        ev = {"marks": marks, "facts": d["facts"], "deliveries": deliveries, "launches": launches}
        plans = plan_v06(ev, dur, tmp)
    elif code == "v03":
        e_sounds = {}
        for key in ("E1", "E2"):
            env_ = band_audio_peaks(src, marks[key] - 2, marks[key] + 12)
            e_sounds[key] = env_
        ev = {"marks": marks, "facts": d["facts"], "e1": e_sounds["E1"], "e2": e_sounds["E2"]}
        plans = plan_v03(ev, dur, tmp)
    else:
        raise SystemExit(f"нет плана монтажа для {code}")
    print("[события]", json.dumps(ev, ensure_ascii=False)[:1500], flush=True)
    music = vid / "voice" / "music.wav"
    if not music.exists():
        RM.main(str(music), 30.0)
    # Двухстрочные реплики — как в черновых субтитрах (разрыв строки по смыслу).
    split = {k: v["text"] for k, v in lines.items()}
    for draft in (DOCS / code).glob("*.srt"):
        for block in draft.read_text(encoding="utf-8").strip().split("\n\n"):
            rows = block.split("\n")[2:]
            joined = " ".join(rows)
            for k, text in list(split.items()):
                if text == joined and len(rows) > 1:
                    split[k] = "\n".join(rows)
    split = {k: wrap_caption(v) for k, v in split.items()}
    report = {"take": take, "events": ev, "cuts": {}}
    for name, plan in plans.items():
        total_frames = sum(seg_frames(s) for s in plan["segments"])
        total = total_frames / FPS
        cut = {"name": f"{code}_{name}", "segments": plan["segments"], "overlays": [], "raw": plan.get("raw", (RAW_W, RAW_H))}
        if code == "v01":
            cut["overlays"] += overlays_v01(plan, tmp, name, total)
        if plan.get("keys_log") is not None:
            cut["overlays"] += overlays_keys(plan, tmp, name, total, plan["keys_log"], plan.get("keys_pos", (90, 690)))
        cut["overlays"] += plan.get("pngs", [])
        for k, (t0, t1, cells, view, cam) in enumerate(plan.get("highlight_cam", [])):
            boxes = [cell_box(c, view, cam) for c in cells]
            x, y = highlight_frames(tmp / f"{name}_hlc{k}", boxes, t1 - t0)
            cut["overlays"].append({"kind": "seq", "folder": tmp / f"{name}_hlc{k}", "x": x, "y": y, "t0": t0, "t1": t1})
        for k, (t0, t1, label) in enumerate(plan.get("tags", [])):
            png = tmp / f"{name}_tag{k}.png"
            tag_png(png, label)
            tx, ty = plan.get("tag_pos", (90, 250))
            cut["overlays"].append({"kind": "png", "png": png, "x": tx, "y": ty, "t0": t0, "t1": t1})
        # Реплики: от начала голоса до его конца и ещё 0,6 с, не дальше следующей реплики. Первая — с первого
        # кадра (ролик смотрят и без звука). Поверх окна пульта — на тёмной плашке.
        srt = []
        starts = plan["voices"]
        w0, w1 = plan.get("window") or (-1.0, -1.0)
        top = plan.get("caption_top", CAPTION_TOP)
        tempo = plan.get("voice_tempo", {})
        for key, t in starts:
            spoken = t + speech_end(voice_dir / f"{key}.mp3") / tempo.get(key, 1.0)
            if spoken > total - 0.1:
                raise SystemExit(f"[стоп] {code}_{name}: речь {key} кончается на {spoken:.2f} с, "
                                 f"а ролик {total:.2f} с — слова обрежутся")
        for k, (key, t) in enumerate(starts):
            begin = 0.0 if k == 0 and t < 0.4 else t
            end = t + dur[key] / tempo.get(key, 1.0) + 0.6
            if k + 1 < len(starts):
                end = min(end, starts[k + 1][1] - 0.08)
            end = min(end, total - 0.02)
            srt.append((begin, end, split[key]))
            # Часть реплики над окном пульта — на плашке, остальное — без неё (стык — без мигания).
            pieces = [(begin, end, False)]
            if begin < w1 and end > w0:
                pieces = [(a, b, boxed) for a, b, boxed in ((begin, max(begin, w0), False), (max(begin, w0), min(end, w1), True),
                                                            (min(end, w1), end, False)) if b - a > 0.01]
            for j, (a, b, boxed) in enumerate(pieces):
                png = tmp / f"{name}_line{k}_{j}.png"
                x, y = caption_png(png, split[key], lines[key]["voice"], box=boxed)
                y_line = plan.get("caption_top_at", {}).get(key, top)
                cut["overlays"].append({"kind": "png", "png": png, "x": x, "y": y_line, "t0": a, "t1": b,
                                        "fade_in": 0.08 if (j == 0 and begin > 0) else 0.0,
                                        "fade_out": 0.1 if j == len(pieces) - 1 else 0.0})
        if plan.get("fx"):
            ding = ding_wav(tmp / "ding.wav")
            plan["fx"] = [(ding if p_ is None else p_, t, g) for p_, t, g in plan["fx"]]
        video = render(cut, src, tmp, total_frames)
        out = vid / f"{code}_{name}.mp4"
        voices = [(voice_dir / f"{key}.mp3", t, tempo.get(key, 1.0)) for key, t in starts]
        meas = mix(video, voices, music, total, out, fx=plan.get("fx", []))
        write_srt(vid / f"{code}_{name}.ru.srt", srt)
        clean_video = render(cut, src, tmp, total_frames, clean=True)
        mix(clean_video, [], music, total, vid / f"{code}_{name}_clean.mp4")
        for f in (video, clean_video):
            f.unlink()
        report["cuts"][name] = {"file": str(out.relative_to(ROOT)), "frames": total_frames, "seconds": total,
                                "segments": plan["segments"], "voices": starts,
                                "voice_seconds": {key: round(dur[key] / tempo.get(key, 1.0), 3) for key, _ in starts},
                                "voice_tempo": tempo,
                                "srt": [[round(a, 3), round(b, 3), t] for a, b, t in srt],
                                "cards": [[round(a, 3), round(b, 3), c] for a, b, c in plan.get("cards", [])],
                                "highlight": [[round(a, 3), round(b, 3), c] for a, b, c, _ in plan.get("highlight", [])],
                                "tags": plan.get("tags", []), "fx": [[str(p_), t, g] for p_, t, g in plan.get("fx", [])],
                                "events": {k: (None if v is None else round(v, 3)) for k, v in plan["events"].items()},
                                "loudness_premix": meas}
        print(f"[готово] {out} {total:.2f} с", flush=True)
    (vid / "edit.json").write_text(json.dumps(report, ensure_ascii=False, indent=1, default=str), encoding="utf-8")


if __name__ == "__main__":
    build(sys.argv[1], sys.argv[2])
