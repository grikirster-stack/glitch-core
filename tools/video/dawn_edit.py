"""Монтаж ролика «Страж рассвета» из записи dawn_director.py.

    python tools/video/dawn_edit.py d1

Берёт videos/dawn-guard/raw/<take>.avi (30 к/с) и метки (<take>_marks.json): кадры сцен и
начала реплик. Разговоры, ночь и рассвет — в реальном времени, стройка — таймлапс ×2,
дорога к гондоле — ×1,5. Голос Стража — ниже и с эхом (он робот в пустой лаборатории).
В конце — окуляр телескопа крупно (как в «Звёздном зёрнышке»), а за ним, как в
референсе, нырок в красную планету: наезд на Адский край, вспышка, «Продолжение
следует…». Музыка: вечер и утро — voice/fly.wav, ночь — voice/night.wav.
Пишет dawn_guard.mp4, dawn_guard_vertical.mp4 и edit.json (крючок, голоса и главы —
для youtube_pack.py).
"""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy.io import wavfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coop_edit as CE  # noqa: E402
import dawn_director as DD  # noqa: E402
import resort_edit as RE  # noqa: E402

ROOT = RE.ROOT
VID = ROOT / "videos" / "dawn-guard"
FPS = 30
TITLE = ("Страж рассвета", "Мур-Глитч · робот-будильник из лучей")
HOLD = 2.5
# Окуляр телескопа в кадре 1280×720 (TelescopeView): квадрат вокруг круга.
TELE_CROP = (392, 0, 496, 496)
ENC = ["-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", *RE.COLOR_TAGS, "-r", str(FPS)]
AENC = ["-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2"]


def load(take):
    d = json.loads((VID / "raw" / f"{take}_marks.json").read_text(encoding="utf-8"))
    return {m[0]: int(m[1]) for m in d["marks"]}, [(k, int(f)) for k, f in d["vo"]], d


def voice_file(key):
    """Голос реплики; у Стража — чуть ниже, медленнее и с эхом пустой лаборатории."""
    src = VID / "voice" / f"{key}.mp3"
    if not key.startswith("g"):
        return src
    out = VID / "voice" / f"{key}_echo.mp3"
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-i", str(src), "-af",
                    "aresample=48000,asetrate=48000*0.92,aresample=48000,atempo=1.04,"
                    "aecho=0.8:0.7:60|130:0.32|0.18,volume=1.15", "-b:a", "160k", str(out)], check=True)
    return out


def plan(m, vo):
    """Куски: (от, до, параметры segment)."""
    return [
        (m["старт"] - 4, m["стройка"], {"title": TITLE, "hold": HOLD, "game_vol": 0.6}),
        (m["стройка"], m["построили"], {"speed": 2.0, "label": "стройка ×2"}),
        (m["построили"], m["прощание"], {"game_vol": 0.7}),
        (m["прощание"], m["кир-едет"], {"game_vol": 0.7}),
        (m["кир-едет"], m["ночь"], {"game_vol": 0.7}),
        (m["ночь"], m["рассвет"], {"game_vol": 0.8}),
        (m["рассвет"], m["страж-проснулся"], {"game_vol": 0.8}),
        (m["страж-проснулся"], m["выход"], {"game_vol": 1.0}),
        (m["выход"], m["подъём"], {"speed": 1.5, "label": "×1,5"}),
        (m["подъём"], m["остров"], {"game_vol": 0.8}),
        (m["остров"], m["телескоп"], {"game_vol": 0.7}),
    ]


def telescope(out, src, a, b):
    """Окуляр крупно: квадрат вокруг круга телескопа на чёрном 16:9, с проявлением."""
    x, y, w, h = TELE_CROP
    d = (b - a) / FPS
    vf = (f"[0:v]setpts=PTS-STARTPTS,fps=30,crop={w}:{h}:{x}:{y},scale=-2:680:flags=neighbor{RE.TV709},"
          f"pad=1280:720:(ow-iw)/2:(oh-ih)/2:black,fade=t=in:st=0:d=0.6[v]")
    af = f"[0:a]asetpts=PTS-STARTPTS,volume=0.6,apad,atrim=0:{d:.3f}[a]"
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-ss", f"{a / FPS:.3f}", "-to", f"{b / FPS:.3f}", "-i", str(src),
                    "-filter_complex", vf + ";" + af, "-map", "[v]", "-map", "[a]", "-t", f"{d:.3f}"] + ENC + AENC
                   + [str(out)], check=True)
    return d


def last_frame(video, png):
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-sseof", "-0.1", "-i", str(video), "-frames:v", "1",
                    "-update", "1", str(png)], check=True)
    return Image.open(png).convert("RGB")


def red_planet(img):
    """Центр Адского края в окуляре: самое большое красно-оранжевое пятно в круге."""
    a = np.asarray(img).astype(int)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    mask = (r > 190) & (g > 50) & (g < 120) & (b < 90)
    ys, xs = np.nonzero(mask)
    if len(xs) < 20:
        return 867.0, 390.0
    # Вокруг медианы — без случайных пикселей кнопок и подписей.
    mx, my = np.median(xs), np.median(ys)
    keep = (np.abs(xs - mx) < 60) & (np.abs(ys - my) < 60)
    return float(xs[keep].mean()), float(ys[keep].mean())


def dive(out, still, tmp, sec=2.6, flash=1.3):
    """Нырок в красную планету (как капсула референса в красное солнце): наезд по
    пикселям, всё краснее и ярче, вспышка и угасание. Звук — гул и удар."""
    frames = tmp / "dive"
    frames.mkdir(exist_ok=True)
    for f in frames.glob("*.png"):
        f.unlink()
    tx, ty = red_planet(still)
    n_zoom = int(sec * FPS)
    n_flash = int(flash * FPS)
    W, H = still.size
    k = 0
    for i in range(n_zoom):
        t = i / (n_zoom - 1)
        e = t * t * (3 - 2 * t)
        z = 1.0 + 15.0 * (t ** 2.2)
        cx = W / 2 + (tx - W / 2) * min(1.0, e * 1.4)
        cy = H / 2 + (ty - H / 2) * min(1.0, e * 1.4)
        cw, ch = W / z, H / z
        box = (int(cx - cw / 2), int(cy - ch / 2), int(cx + cw / 2), int(cy + ch / 2))
        fr = still.crop(box).resize((W, H), Image.NEAREST)
        heat = Image.new("RGB", (W, H), (255, int(110 + 60 * t), 40))
        fr = Image.blend(fr, heat, 0.55 * t ** 1.5)
        fr.save(frames / f"{k:04d}.png")
        k += 1
    # Вспышка: сначала всё белеет, потом пиксельный огненный шар (как взрыв солнца в
    # референсе) — белое ядро, жёлтый, оранжевый, красный край с языками, и угасание.
    lw, lh = W // 4, H // 4
    yy, xx = np.mgrid[0:lh, 0:lw]
    ang = np.arctan2(yy - lh / 2, xx - lw / 2)
    dist = np.hypot(xx - lw / 2, (yy - lh / 2) * 1.05)
    ramp = np.array([[255, 255, 240], [255, 236, 150], [255, 180, 60], [240, 96, 30], [150, 34, 18], [40, 8, 6]],
                    dtype=float)
    white = Image.new("RGB", (W, H), (255, 244, 220))
    n_white = max(2, int(n_flash * 0.25))
    for i in range(n_flash):
        if i < n_white:
            base = Image.open(frames / f"{k - 1:04d}.png") if i == 0 else fr
            fr = Image.blend(base, white, (i + 1) / n_white)
        else:
            u = (i - n_white) / max(1, n_flash - n_white - 1)
            rad = lw * (0.75 - 0.45 * u)
            flick = 3.0 * np.sin(ang * 7 + i * 1.7) + 2.0 * np.sin(ang * 13 - i * 2.3)
            q = np.clip((dist - flick) / max(1.0, rad), 0.0, 1.4) / 1.4 * (len(ramp) - 1)
            q = np.clip(q + u * 2.2, 0, len(ramp) - 1)
            lo = np.floor(q).astype(int)
            hi = np.minimum(lo + 1, len(ramp) - 1)
            f = (q - lo)[..., None]
            rgb = ramp[lo] * (1 - f) + ramp[hi] * f
            rgb *= (1.0 - u ** 1.6)
            rgb[..., 1] *= 1.0 - 0.45 * u     # гаснет в красное, не в серое
            rgb[..., 2] *= 1.0 - 0.8 * u
            fr = Image.fromarray(rgb.astype(np.uint8)).resize((W, H), Image.NEAREST)
        fr.save(frames / f"{k:04d}.png")
        k += 1
    total = k / FPS
    # Звук: нарастающий гул (шум с подъёмом) и удар во вспышке.
    sr = 48000
    nz = int(sec * sr)
    rng = np.random.default_rng(7)
    noise = rng.standard_normal(nz + int(flash * sr) + sr)
    kern = np.ones(60) / 60.0
    rumble = np.convolve(noise, kern, mode="same")[:nz] * np.linspace(0.0, 1.0, nz) ** 2 * 1.6
    tt = np.arange(nz) / sr
    rumble += 0.25 * np.sin(2 * np.pi * (60 + 140 * tt / sec) * tt) * (tt / sec) ** 2
    nb = int((flash + 0.6) * sr)
    tb = np.arange(nb) / sr
    boom = (0.9 * np.sin(2 * np.pi * 48 * tb) + 0.6 * np.convolve(noise[:nb], kern, mode="same")) * np.exp(-tb * 3.2)
    audio = np.concatenate([rumble, boom])[: int(total * sr)]
    audio = np.clip(audio / max(1e-6, np.abs(audio).max()) * 0.8, -1, 1)
    wav = tmp / "dive.wav"
    wavfile.write(wav, sr, (np.stack([audio, audio], 1) * 32767).astype(np.int16))
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-framerate", str(FPS), "-i", str(frames / "%04d.png"),
                    "-i", str(wav), "-map", "0:v", "-map", "1:a", "-t", f"{total:.3f}"] + ENC + AENC + [str(out)],
                   check=True)
    return total


def card(out, text="Продолжение следует…", sec=3.6):
    """Чёрная карточка с надписью: проявляется и гаснет."""
    vf = (f"drawtext=fontfile='{RE.FONT}':text='{text}':fontsize=54:fontcolor=0xFFD86E:borderw=3:"
          f"bordercolor=0x3A1010:x=(w-text_w)/2:y=(h-text_h)/2,fade=t=in:st=0.3:d=0.8,"
          f"fade=t=out:st={sec - 0.9:.2f}:d=0.9")
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-f", "lavfi", "-i", f"color=c=black:s=1280x720:r={FPS}:d={sec}",
                    "-f", "lavfi", "-i", f"anullsrc=r=48000:cl=stereo", "-vf", vf, "-t", f"{sec:.2f}"] + ENC + AENC
                   + [str(out)], check=True)
    return sec


def music(total, night, out):
    old = CE.VID
    CE.VID = VID
    try:
        return CE.music(total, night, out)
    finally:
        CE.VID = old


def main(take):
    m, vo, d = load(take)
    src = VID / "raw" / f"{take}.avi"
    tmp = VID / "tmp"
    tmp.mkdir(exist_ok=True)
    at = 0.0
    files, voices, starts, seg_at = [], [], {}, {}
    for i, (a, b, kw) in enumerate(plan(m, vo), 1):
        out = tmp / f"{i:02d}.mp4"
        dur = RE.segment(out, src, FPS, a, b, **kw)
        hold = float(kw.get("hold", 0.0))
        speed = float(kw.get("speed", 1.0))
        seg_at[a] = at
        for key, fr in vo:
            if a <= fr < b and key not in starts and speed == 1.0:
                starts[key] = at + hold + (fr - a) / FPS
        files.append(out)
        at += dur
    # Телескоп: окуляр крупно до конца записи, потом нырок и карточка.
    a, b = m["телескоп"], m["конец"]
    tele = tmp / "tele.mp4"
    seg_at[a] = at
    dur = telescope(tele, src, a, b)
    for key, fr in vo:
        if a <= fr < b and key not in starts:
            starts[key] = at + (fr - a) / FPS
    files.append(tele)
    at += dur
    still = last_frame(tele, tmp / "tele_last.png")
    dv = tmp / "dive.mp4"
    seg_at["нырок"] = at
    at += dive(dv, still, tmp)
    files.append(dv)
    cd = tmp / "card.mp4"
    seg_at["карточка"] = at
    at += card(cd)
    files.append(cd)
    # Реплики не наезжают: следующая — не раньше конца прошлой + 0,25 с.
    order = sorted(starts.items(), key=lambda kv: kv[1])
    end = 0.0
    cues = []
    for key, t in order:
        t = max(t, end + 0.25)
        path = voice_file(key)
        voices.append((path, t))
        cues.append([key, round(t, 2), DD.LINES[key]])
        end = t + CE.RE_dur(path)
    joined = RE.concat(files, tmp)
    # Окуляр, нырок и карточка закодированы иначе, чем куски записи: склейка копированием
    # даёт поток, на котором фильтр concat в youtube_pack терял ~9 с. Перекодировать целиком.
    clean = tmp / "joined_clean.mp4"
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-i", str(joined)] + ENC + AENC + [str(clean)], check=True)
    clean.replace(joined)
    night = (seg_at.get(m["кир-едет"], at * 0.3) + 2.0, seg_at.get(m["страж-проснулся"], at * 0.6) + 1.0)
    mus = music(at, night, tmp / "music.wav")
    out = VID / "dawn_guard.mp4"
    RE.mix(joined, voices, mus, at, out, music_vol=0.2)
    RE.vertical(out, VID / "dawn_guard_vertical.mp4", TITLE[0], TITLE[1])
    t_of = lambda key, dflt: round(starts.get(key, dflt), 1)
    wake = seg_at[m["страж-проснулся"]]
    edit = {
        "hook": [round(wake - 0.3, 2), round(wake + 3.5, 2)],
        "voices": [[f"{k}_echo" if k.startswith("g") else k, t, txt] for k, t, txt in cues],
        "chapters": [
            [0.0, "Вечер: Тим и Кир строят Стража рассвета"],
            [round(seg_at[m["построили"]], 1), "Из чего Страж: глаза, антенна, голова, голос и руки"],
            [round(seg_at[m["кир-едет"]], 1), "Кир уезжает на канатке, Тим ложится спать"],
            [round(seg_at[m["рассвет"]], 1), "Рассвет: Страж просыпается и будит Тима"],
            [round(seg_at[m["выход"]], 1), "Красная гондола — на небесный остров"],
            [round(seg_at[m["телескоп"]] - 0.5, 1), "Телескоп Звёздочки: дорога к красному солнцу"],
        ],
        "log": d.get("log", []),
    }
    (VID / "edit.json").write_text(json.dumps(edit, ensure_ascii=False, indent=1, default=str), encoding="utf-8")
    print(out, round(at, 1), "с")
    for key, t, _ in cues:
        print(f"  {t:6.1f} с  {key}")
    print("главы:", edit["chapters"])


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "d1")
