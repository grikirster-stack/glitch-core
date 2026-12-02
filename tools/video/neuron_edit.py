"""Монтаж научно-популярного ролика «Перцептрон Розенблатта» из записи neuron_director.py.

    python tools/video/neuron_edit.py n1

Берёт videos/perceptron/raw/<take>.avi (30 к/с) и метки (<take>_marks.json): кадры сцен
и начала реплик. Разговоры и уроки — в реальном времени, стройка — таймлапс (×6 и ×4),
лишние круги уроков чипа — ×4. Музыка: день — voice/fly.wav, ночь — voice/night.wav.
Пишет perceptron.mp4, perceptron_vertical.mp4 и edit.json (крючок, голоса и главы — для
youtube_pack.py).
"""
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coop_edit as CE  # noqa: E402
import neuron_director as ND  # noqa: E402
import resort_edit as RE  # noqa: E402

ROOT = RE.ROOT
VID = ROOT / "videos" / "perceptron"
FPS = 30
TITLE = ("Перцептрон Розенблатта", "Тим и Кир собирают нейросеть из лучей")
HOLD = 2.5


def load(take):
    d = json.loads((VID / "raw" / f"{take}_marks.json").read_text(encoding="utf-8"))
    return {m[0]: int(m[1]) for m in d["marks"]}, [(k, int(f)) for k, f in d["vo"]], d


def plan(m, vo):
    """Куски: (от, до, параметры segment). Стройка второго слоя кончается перед «Это второй слой»."""
    n10 = dict(vo).get("n10", m["свет"]) - 12
    return [
        (m["старт"] - 4, m["стройка"], {"title": TITLE, "hold": HOLD, "game_vol": 0.6}),
        (m["стройка"], m["построили"], {"speed": 4.0, "label": "стройка ×4"}),
        (m["построили"], m["уроки"], {"game_vol": 0.7}),
        (m["уроки"], m["выучил"], {"game_vol": 0.8}),
        (m["выучил"], m["ночь"], {"game_vol": 0.7}),
        (m["ночь"], m["выключатель"], {"game_vol": 0.9}),
        (m["выключатель"], m["стройка2"], {"game_vol": 0.7}),
        (m["стройка2"], m["учим-xor"], {"speed": 4.0, "label": "стройка ×4"}),
        (m["учим-xor"], m["xor-много"], {"game_vol": 0.8}),
        (m["xor-много"], m["xor-итог"], {"speed": 4.0, "label": "ещё 16 уроков ×4"}),
        (m["xor-итог"], m["стройка3"], {"game_vol": 0.7}),
        (m["стройка3"], n10, {"speed": 4.0, "label": "стройка ×4"}),
        (n10, m["свет"], {"game_vol": 0.7}),
        (m["свет"], m["конец"], {"game_vol": 0.8, "fade_out": 1.5}),
    ]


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
    # Реплики не наезжают: следующая — не раньше конца прошлой + 0,25 с.
    order = sorted(starts.items(), key=lambda kv: kv[1])
    end = 0.0
    cues = []
    for key, t in order:
        t = max(t, end + 0.25)
        path = VID / "voice" / f"{key}.mp3"
        voices.append((path, t))
        cues.append([key, round(t, 2), ND.LINES[key]])
        end = t + CE.RE_dur(path)
    joined = RE.concat(files, tmp)
    night = (seg_at.get(m["ночь"], at * 0.5) - 1.0, seg_at.get(m["выключатель"], at * 0.6))
    mus = music(at, night, tmp / "music.wav")
    out = VID / "perceptron.mp4"
    RE.mix(joined, voices, mus, at, out, music_vol=0.18)
    RE.vertical(out, VID / "perceptron_vertical.mp4", TITLE[0], TITLE[1])
    t_of = lambda key, dflt: round(starts.get(key, dflt), 1)
    edit = {
        "hook": [round(max(0.0, t_of("k07", 90) - 1.2), 2), round(t_of("k07", 90) + 3.0, 2)],
        "voices": cues,
        "chapters": [
            [0.0, "Розенблатт и «Марк один»: машина, которая учится"],
            [round(seg_at[m["стройка"]], 1), "Собираем перцептрон из блоков"],
            [t_of("n03", 40) - 0.5, "Веса — это рычаги «за» и «против»"],
            [t_of("k02", 60) - 0.5, "Учим дверь на примерах"],
            [t_of("n07", 100) - 0.5, "Ночная проверка: фантом не пройдёт"],
            [t_of("k08", 120) - 0.5, "Проходной выключатель и чип «Нейрон»"],
            [t_of("k09", 150) - 0.5, "Минский и Пейперт: чего не может один перцептрон"],
            [t_of("t10", 170) - 0.5, "Второй слой — маленькая нейросеть"],
        ],
        "log": d.get("log", []),
    }
    (VID / "edit.json").write_text(json.dumps(edit, ensure_ascii=False, indent=1), encoding="utf-8")
    print(out, round(at, 1), "с")
    for key, t, _ in cues:
        print(f"  {t:6.1f} с  {key}")


def music(total, night, out):
    """День (fly.wav) → ночь (night.wav) → день, переходы 2 с — как в летсплее."""
    old = CE.VID
    CE.VID = VID
    try:
        return CE.music(total, night, out)
    finally:
        CE.VID = old


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "n1")
