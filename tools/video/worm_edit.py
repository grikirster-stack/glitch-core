"""Монтаж ролика «Охота на Большого червя» из записи режиссёра (worm_director.py).

    python tools/video/worm_edit.py w2

Берёт videos/worm-hunt/raw/<take>.avi (30 к/с) с метками кадров (<take>_marks.json),
озвучку videos/worm-hunt/voice/*.mp3 и музыку voice/music.wav (resort_music.py, пресет
cave) и склеивает videos/worm-hunt/worm_hunt.mp4: заставка на лугу, копка шахты —
таймлапс ×2,5, червь и бой — в реальном времени со звуком игры, подъём — ×3. Голос кладётся
поверх по своим отметкам, игра и музыка под ним приглушаются (resort_edit.mix).
Вертикальная версия для телефона — worm_hunt_vertical.mp4.
"""
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import resort_edit as RE  # noqa: E402

ROOT = RE.ROOT
VID = ROOT / "videos" / "worm-hunt"
FPS = 30


def marks(take):
    d = json.loads((VID / "raw" / f"{take}_marks.json").read_text(encoding="utf-8"))
    return {m[0]: int(m[1]) for m in d["marks"]}, d


def RE_dur(path):
    """Длина звука, с (ffprobe рядом с ffmpeg)."""
    probe = RE.FFMPEG.with_name("ffprobe.exe")
    out = subprocess.run([str(probe), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                         capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def voice(name):
    return VID / "voice" / f"{name}.mp3"


def plan(m, bite_at=None):
    """Куски: (от, до, параметры segment, [(голос, сек от начала куска)]).
    bite_at — кадр первого укуса Киры (метка «укус»), к нему подгоняется «Ам!»."""
    fight0 = max(m["дно"] + 60, m["бой"] - 4 * FPS)    # бой в 1× — за 4 с до встречи
    win = m["победа"] + 45
    # «Вот он… Ам! Укусил Киру!» — «Ам!» ~4,6 с от начала фразы.
    w05 = 0.3 if bite_at is None else max(0.2, (bite_at - fight0) / FPS - 4.8)
    return [
        # 1. Луг у лагеря — заставка: первый кадр стоит, потом котики идут к месту.
        (m["старт"] + 24, m["шахта"],
         {"title": ("Охота на Большого червя", "Мур-Глитч · Тим и Кира по сети"), "hold": 4.0, "game_vol": 0.5},
         [("w01_intro", 0.5), ("w02_facts", 5.4)]),
        # 2. Шахта вдвоём — таймлапс ×2,5.
        (m["шахта"], m["дно"], {"speed": 2.5, "label": "ускорено ×2,5"}, [("w03_dig", 5.6)]),
        # 3. Зал на дне; червь услышал копку и ползёт по глине (камера между ним и Тимом).
        (m["дно"], fight0, {"game_vol": 0.8}, [("w04_rustle", 0.3)]),
        # 4. Встреча и бой — в реальном времени со звуком игры.
        (fight0, win, {"game_vol": 0.9}, [("w05_bite", w05), ("w06_fight", w05 + 6.7)]),
        # 5. Рудный клубок.
        (win, m["наверх"], {"game_vol": 0.8}, [("w07_win", 0.1)]),
        # 6. Домой столбиком — ×3.
        (m["наверх"], m["конец"] - 110, {"speed": 3.0, "label": "ускорено ×3"}, [("w08_out", 0.6)]),
        # 7. Финал на лугу.
        (m["конец"] - 110, m["конец"], {"game_vol": 0.6, "fade_out": 1.5}, []),
    ]


def main(take):
    m, _ = marks(take)
    src = VID / "raw" / f"{take}.avi"
    tmp = VID / "tmp"
    tmp.mkdir(exist_ok=True)
    bite = m.get("укус")
    at = 0.0
    voices = []
    files = []
    for i, (a, b, kw, vs) in enumerate(plan(m, bite), 1):
        out = tmp / f"{i:02d}.mp4"
        d = RE.segment(out, src, FPS, a, b, **kw)
        voices += [(voice(name), at + off) for name, off in vs]
        files.append(out)
        at += d
    # Реплики не наезжают друг на друга: следующая — не раньше, чем через 0,3 с после прошлой.
    voices.sort(key=lambda v: v[1])
    end = 0.0
    for k, (path, t) in enumerate(voices):
        t = max(t, end + 0.3) if k else t
        voices[k] = (path, t)
        end = t + RE_dur(path)
    if end > at - 1.0:
        print(f"!! голос кончается в {end:.1f} с, ролик {at:.1f} с")
    joined = RE.concat(files, tmp)
    out = VID / "worm_hunt.mp4"
    RE.mix(joined, voices, VID / "voice" / "music.wav", at, out, music_vol=0.22)
    RE.vertical(out, VID / "worm_hunt_vertical.mp4", "Охота на Большого червя", "Мур-Глитч · Тим и Кира по сети")
    print(out, round(at, 1), "с")
    for path, t in voices:
        print(f"  {t:6.1f} с  {path.stem}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "w2")
