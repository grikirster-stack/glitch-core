"""Монтаж ролика «Звёздное зёрнышко» из записи режиссёра (star_director.py).

    python tools/video/star_edit.py s2

Берёт videos/star-seed/raw/<take>.avi (30 к/с) и метки (<take>_marks.json: кадры сцен и
начала каждой реплики), голоса videos/star-seed/voice/*.mp3 и музыку voice/star.wav (норы,
ре минор) → voice/fly.wav (пробуждение и полёт, фа мажор) — resort_music.py.
Ролик идёт в реальном времени, как снят: заставка с названием на первом кадре, норы и
разговор, пробуждение Мурлита, люки, взлёт и небо; в конце — телескоп Звёздочки крупно
(круг окуляра на чёрном). Голос Радужного кота — с эхом. Пишет star_seed.mp4,
star_seed_vertical.mp4 и edit.json (крючок, реплики со временем и главы — для youtube_pack.py).
"""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from scipy.io import wavfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import resort_edit as RE  # noqa: E402
import star_director as SD  # noqa: E402

ROOT = RE.ROOT
VID = ROOT / "videos" / "star-seed"
FPS = 30
TITLE = ("Звёздное зёрнышко", "Мур-Глитч · сказка про Зелёнчика")
HOLD = 3.0
# Окуляр телескопа в кадре 1280×720 (TelescopeView): квадрат вокруг круга.
TELE_CROP = (392, 0, 496, 496)


def load(take):
    d = json.loads((VID / "raw" / f"{take}_marks.json").read_text(encoding="utf-8"))
    return {m[0]: int(m[1]) for m in d["marks"]}, [(k, int(f)) for k, f in d["vo"]], d


def voice_file(key, tmp):
    """Голос реплики; у Радужного кота — с эхом (он дух Мурлита)."""
    src = VID / "voice" / f"{key}.mp3"
    if not key.startswith("c"):
        return src
    out = VID / "voice" / f"{key}_echo.mp3"
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-i", str(src), "-af",
                    "aresample=48000,aecho=0.85:0.75:70|140:0.28|0.16,volume=1.1", "-b:a", "160k", str(out)], check=True)
    return out


def telescope(out, src, a, b):
    """Окуляр крупно: квадрат вокруг круга телескопа, на чёрном 16:9."""
    x, y, w, h = TELE_CROP
    d = (b - a) / FPS
    vf = (f"[0:v]setpts=PTS-STARTPTS,fps=30,crop={w}:{h}:{x}:{y},scale=-2:680:flags=neighbor{RE.TV709},"
          f"pad=1280:720:(ow-iw)/2:(oh-ih)/2:black,fade=t=in:st=0:d=0.6,fade=t=out:st={d - 1.2:.2f}:d=1.2[v]")
    af = f"[0:a]asetpts=PTS-STARTPTS,volume=0.6,apad,atrim=0:{d:.3f}[a]"
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-ss", f"{a / FPS:.3f}", "-to", f"{b / FPS:.3f}", "-i", str(src),
                    "-filter_complex", vf + ";" + af, "-map", "[v]", "-map", "[a]", "-t", f"{d:.3f}",
                    "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", *RE.COLOR_TAGS,
                    "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", str(out)], check=True)
    return d


def music(total, wake_at, out):
    """Норы (star.wav) до пробуждения, дальше — полёт (fly.wav), переход 2,5 с."""
    sr, a = wavfile.read(VID / "voice" / "star.wav")
    _, b = wavfile.read(VID / "voice" / "fly.wav")
    a = a.astype(np.float32) / 32767.0
    b = b.astype(np.float32) / 32767.0
    n = int(total * sr)
    cut = int(wake_at * sr)
    xf = int(2.5 * sr)
    tile = lambda x: np.tile(x, (int(np.ceil(n / len(x))) + 1, 1))[:n]
    a, b = tile(a), tile(b)
    w = np.clip((np.arange(n) - cut) / xf, 0.0, 1.0)[:, None]
    mix = a * (1.0 - w) * 0.8 + b * w     # норы — тише и таинственнее
    mix[-3 * sr:] *= np.linspace(1, 0, 3 * sr)[:, None]
    wavfile.write(out, sr, (mix * 32767).astype(np.int16))
    return out


def main(take):
    m, vo, _ = load(take)
    src = VID / "raw" / f"{take}.avi"
    tmp = VID / "tmp"
    tmp.mkdir(exist_ok=True)
    a0 = m["старт"] - 6
    a1 = m["телескоп"] - 2
    da = RE.segment(tmp / "01.mp4", src, FPS, a0, a1, game_vol=0.7, title=TITLE, hold=HOLD)
    db = telescope(tmp / "02.mp4", src, m["телескоп"] + 4, m["конец"])
    total = da + db
    voices, cues = [], []
    for key, fr in vo:
        if fr < a1:
            t = HOLD + (fr - a0) / FPS
        else:
            t = da + (fr - m["телескоп"] - 4) / FPS
        t = max(0.2, t)
        voices.append((voice_file(key, tmp), t))
        cues.append([key, round(t, 2), SD.LINES[key]])
    joined = RE.concat([tmp / "01.mp4", tmp / "02.mp4"], tmp)
    wake = HOLD + (m["пробуждение"] - a0) / FPS
    mus = music(total, wake, tmp / "music.wav")
    out = VID / "star_seed.mp4"
    RE.mix(joined, voices, mus, total, out, music_vol=0.24)
    RE.vertical(out, VID / "star_seed_vertical.mp4", TITLE[0], TITLE[1])
    # Для youtube_pack.py: крючок (секунды склейки без голоса), голоса и главы ролика.
    at = lambda fr: HOLD + (fr - a0) / FPS
    hook0 = at(m["пробуждение"]) - 0.9
    edit = {
        "hook": [round(hook0, 2), round(hook0 + 3.8, 2)],
        "voices": [[f"{k}_echo" if k.startswith("c") else k, t, txt] for k, t, txt in cues],
        "chapters": [
            [0.0, "Вечные норы и спящий Мурлит"],
            [round(at(m["свет"]) - 0.5, 1), "Звёздное зёрнышко: Мурлит просыпается"],
            [round(at(m["кот"]), 1), "Радужный кот: «Где твой дом?»"],
            [round(at(m["рычаг"]) - 3.0, 1), "«Раскройся! Развернись!» — люки на луче"],
            [round(at(m["взлёт"]) - 6.0, 1), "Полёт домой и телескоп Звёздочки"],
        ],
    }
    (VID / "edit.json").write_text(json.dumps(edit, ensure_ascii=False, indent=1), encoding="utf-8")
    print(out, round(total, 1), "с")
    for k, t, _ in cues:
        print(f"  {t:6.1f} с  {k}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "s2")
