"""Монтаж летсплея «Первый раз в Мур-Глитч — вдвоём по сети» из записи coop_director.py.

    python tools/video/coop_edit.py p1

Берёт videos/lets-play/raw/<take>.avi (30 к/с) и метки (<take>_marks.json): кадры сцен,
начала реплик (облачка) и журнал игры. Разговоры — в реальном времени, добыча — таймлапс
×3 (реплики d01–d05 кладутся поверх), «КАМЕРА КИРЫ» — когда камера у Киры. Музыка:
день — voice/fly.wav, ночь — voice/night.wav (resort_music.py). Пишет lets_play.mp4,
lets_play_vertical.mp4 и edit.json (крючок, голоса и главы — для youtube_pack.py).
"""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from scipy.io import wavfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coop_director as CD  # noqa: E402
import resort_edit as RE  # noqa: E402

ROOT = RE.ROOT
VID = ROOT / "videos" / "lets-play"
FPS = 30
TITLE = ("Первый раз в Мур-Глитч!", "Тим и Кира · вдвоём по сети · серия 1")
HOLD = 2.5
FAST = 3.0
KIRA_CAM = "камера Киры"


def load(take):
    d = json.loads((VID / "raw" / f"{take}_marks.json").read_text(encoding="utf-8"))
    return {m[0]: int(m[1]) for m in d["marks"]}, [(k, int(f)) for k, f in d["vo"]], d


def night_lines(m, kira_hurts):
    """«Бей его!» — сразу после «Вон он!» (она звучит с началом боя), «Ай!» — на первый укус
    Киры, когда Тим уже договорил; иначе сразу после «Бей его!»."""
    f04 = (m["бой1"] - m["ночь"]) / FPS + 3.0
    free = f04 + 2.4
    times = [(m[wave] - m["ночь"]) / FPS + t for wave, t in kira_hurts]
    later = [t for t in times if t >= free]
    lines = [("f04", f04)]
    if later or times:
        lines.append(("f05", later[0] if later else free))
    return lines


def plan(m, kira_hurt):
    """Куски: (от, до, параметры segment, [(реплика, секунда от начала куска)])."""
    return [
        (m["старт"] - 4, m["кира-деревня"], {"title": TITLE, "hold": HOLD, "game_vol": 0.7}, []),
        (m["кира-деревня"], m["склад"], {"label": KIRA_CAM, "game_vol": 0.7}, []),
        (m["склад"], m["добыча"], {"game_vol": 0.7}, []),
        (m["добыча"], m["кира-сбор0"], {"speed": FAST, "label": "ускорено ×3"}, [("d01", 0.6)]),
        (m["кира-сбор0"], m["тим-шахта1"], {"speed": FAST / 2, "label": KIRA_CAM}, [("d02", 0.2)]),
        (m["тим-шахта1"], m["кира-сбор1"], {"speed": FAST, "label": "ускорено ×3"}, []),
        (m["кира-сбор1"], m["тим-шахта2"], {"speed": FAST / 2, "label": KIRA_CAM}, [("d03", 0.2)]),
        (m["тим-шахта2"], m["наверх"], {"speed": FAST, "label": "ускорено ×3"}, [("d04", 0.8)]),
        (m["наверх"], m["груз"], {"speed": FAST, "label": "ускорено ×3"}, [("d05", 0.2)]),
        (m["груз"], m["ночь"], {"game_vol": 0.75}, []),
        (m["ночь"], m["утро"], {"game_vol": 0.9}, night_lines(m, kira_hurt)),
        (m["утро"], m["конец"], {"game_vol": 0.7, "fade_out": 1.5}, []),
    ]


def music(total, night, out):
    """День (fly.wav) → ночь (night.wav) → утро (fly.wav), переходы 2 с."""
    sr, day = wavfile.read(VID / "voice" / "fly.wav")
    _, dark = wavfile.read(VID / "voice" / "night.wav")
    n = int(total * sr)
    tile = lambda x: np.tile(x.astype(np.float32) / 32767.0, (int(np.ceil(n / len(x))) + 1, 1))[:n]
    day, dark = tile(day), tile(dark)
    t = np.arange(n) / sr
    w = np.clip((t - night[0]) / 2.0, 0, 1) * np.clip((night[1] - t) / 2.0, 0, 1)
    mix = day * (1 - w[:, None]) * 0.8 + dark * w[:, None]
    mix[-3 * sr:] *= np.linspace(1, 0, 3 * sr)[:, None]
    wavfile.write(out, sr, (mix * 32767).astype(np.int16))
    return out


def main(take):
    m, vo, d = load(take)
    src = VID / "raw" / f"{take}.avi"
    tmp = VID / "tmp"
    tmp.mkdir(exist_ok=True)
    kira_hurt = []   # [(метка волны, секунда укуса от её начала)] — к ним «Ай! Он меня задел!»
    for e in d.get("log", []):
        if isinstance(e, list) and e and e[0] == "бой":
            for k, wave in enumerate(e[1]):
                for hurt in ((wave[1] or [{}])[0] or {}).get("hurt") or []:
                    kira_hurt.append((f"бой{k + 1}", float(hurt[0]) + 0.2))
    at = 0.0
    files, voices, starts = [], [], {}
    vo_frames = dict(vo)
    for i, (a, b, kw, extra) in enumerate(plan(m, kira_hurt), 1):
        out = tmp / f"{i:02d}.mp4"
        dur = RE.segment(out, src, FPS, a, b, **kw)
        hold = float(kw.get("hold", 0.0))
        speed = float(kw.get("speed", 1.0))
        for key, fr in vo:
            if a <= fr < b and key not in starts:
                starts[key] = at + hold + (fr - a) / FPS / speed
        for key, off in extra:
            starts[key] = at + (off if off >= 0 else dur + off)
        files.append(out)
        at += dur
    # Реплики не наезжают: следующая — не раньше конца прошлой + 0,25 с.
    order = sorted(starts.items(), key=lambda kv: kv[1])
    end = 0.0
    cues = []
    for key, t in order:
        t = max(t, end + 0.25)
        path = VID / "voice" / f"{key}.mp3"
        voices.append((path, t))
        cues.append([key, round(t, 2), CD.LINES[key]])
        end = t + RE_dur(path)
    joined = RE.concat(files, tmp)
    night = (starts.get("f01", at * 0.7) - 1.0, starts.get("g01", at - 10) - 1.0)
    mus = music(at, night, tmp / "music.wav")
    out = VID / "lets_play.mp4"
    RE.mix(joined, voices, mus, at, out, music_vol=0.2)
    RE.vertical(out, VID / "lets_play_vertical.mp4", TITLE[0], TITLE[1])
    t_of = lambda key, dflt: round(starts.get(key, dflt), 1)
    edit = {
        "hook": [round(max(0.0, starts.get("f03", 60) - 1.5), 2), round(starts.get("f03", 60) + 2.3, 2)],
        "voices": cues,
        "chapters": [
            [0.0, "Первый раз в игре: кто мы и что делать"],
            [t_of("b01", 30) - 0.5, "Кир нашёл деревню Мурград"],
            [t_of("c01", 50) - 0.5, "Склад и груз для котолёта"],
            [t_of("d01", 80) - 0.6, "Делимся: шахта и сбор наверху"],
            [t_of("f01", 120) - 0.5, "Первая ночь: фантомы!"],
            [t_of("g01", 150) - 1.0, "Утро и что дальше"],
        ],
        "log": d.get("log", []),
    }
    (VID / "edit.json").write_text(json.dumps(edit, ensure_ascii=False, indent=1), encoding="utf-8")
    print(out, round(at, 1), "с")
    for key, t, _ in cues:
        print(f"  {t:6.1f} с  {key}")


def RE_dur(path):
    probe = RE.FFMPEG.with_name("ffprobe.exe")
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                         capture_output=True, text=True, check=True).stdout
    return float(out.strip())


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "p1")
