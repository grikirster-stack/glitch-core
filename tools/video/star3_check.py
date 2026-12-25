"""Проверки съёмки «Звёздного зёрнышка 3». Результаты пишутся только в .work/star3/probe.

    python3 tools/video/star3_check.py timings                # после сборки обоих вариантов
    python3 tools/video/star3_check.py captions --view tall   # реплики и их длительность
    python3 tools/video/star3_check.py frames hall поклон 0 120 204
    python3 tools/video/star3_check.py covers
    python3 tools/video/star3_check.py mix --view wide
    python3 tools/video/star3_check.py words g01 m01          # дополнительно нужен faster-whisper
"""
import argparse
import json
import wave
from types import SimpleNamespace

import numpy as np

import star3_director as D
import star3_film as F
import star3_motion as M
import star3_score as S
import star3_voice as V

OUT = D.BASE.parent / "probe"


def timings():
    """Сверить монтаж с последними досъёмками и голосами. Сами AVI и MOV для этого не нужны."""
    jobs = V.jobs()
    stamps = D.VOICE / "_done.json"
    done = json.loads(stamps.read_text(encoding="utf-8")) if stamps.is_file() else None
    for key, (voice, text) in jobs.items():
        if done is not None and done.get(key) != V.voice_job(key, voice, text)[1]:
            raise SystemExit(f"{key}: текст или параметры голоса изменились после записи")
        with wave.open(str(D.VOICE / f"{key}.wav"), "rb") as sound:
            if (sound.getframerate(), sound.getnchannels(), sound.getsampwidth()) != (S.SR, 1, 2) or not sound.getnframes():
                raise SystemExit(f"{key}: нужна непустая монофоническая запись PCM16, {S.SR} Гц")
            D.DUR[key] = sound.getnframes() / S.SR
    print(f"Записей озвучки и хора — {len(jobs)}")
    for view in D.SIZES:
        book = json.loads((D.RAW / f"film_{view}.json").read_text(encoding="utf-8"))
        F.SHOTS[view] = {take: make(view) for take, make in D.TAKES.items()}
        takes = {(take, view): SimpleNamespace(marks={k: mark for k, (_, mark) in D.reels(take, view).items()})
                 for take in D.TAKES}
        cuts, total = F.plan(view, takes)
        for row in cuts:
            mark = takes[row["take"], view].marks[row["shot"]]
            if not 0 <= row["a"] < row["b"] <= mark["frames"]:
                raise SystemExit(f"{view}: план {row['shot']} выходит за границы дубля")
        vo, fx = F.tables(view, cuts)
        starts = {row["shot"]: row["start"] for row in cuts}
        chapters = [[key, starts[first]] for key, first in F.CHAPTERS]
        expected = dict(view=view, fps=D.FPS, frames=total, cuts=cuts, chapters=chapters,
                        vo=list(map(list, vo)), fx=list(map(list, fx)))
        for key, value in expected.items():
            if book[key] != value:
                raise SystemExit(f"{view}: разошлись данные {key}, проверьте досъёмки и пересоберите фильм")
        print(f"{view} — планов {len(cuts)}, реплик {len(vo)}, кадров {total}, длительность {total / D.FPS:.2f} с")


def captions(view):
    cue = S.Cue(view)
    for limit, title in ((28, "подписи"), (90, "субтитры")):
        print(title)
        for a, b, who, _color, text in M.said(cue, limit):
            print(f"{a:7.2f}–{b:7.2f}  {b - a:5.2f} с  {who:10s} {text}")


def frames(view, take, shot, numbers):
    reel = F.Take(take, view)
    if shot not in reel.marks:
        raise SystemExit(f"Нет плана {shot}. Доступны: {', '.join(reel.marks)}")
    for frame in numbers:
        if not 0 <= frame < reel.marks[shot]["frames"]:
            raise SystemExit(f"{shot}: кадр {frame} вне плана")
        reel.picture(shot, frame).save(OUT / f"{take}_{view}_{shot}_{frame:04d}.png")


def covers():
    M.setup()
    picture = F.Take("hall", "wide").picture("обложка", 28)
    picture.save(OUT / "cover_frame.png")
    for k, (center, zoom) in enumerate((((960, 458), 1.2), ((960, 470), 1.14))):
        M.ART.thumbnail(picture, center, zoom, M.SHOUT, str(OUT / f"cover_{k}.jpg"), lines_y=0.10, line_size=104)


def momentary(sig):
    """Громкость стереодорожки в LUFS, окно 400 мс с шагом 100 мс. Коэффициенты для 48 кГц."""
    from scipy.signal import lfilter
    if S.SR != 48000:
        raise ValueError("Для измерения громкости нужна частота 48 кГц")
    first = lfilter([1.53512485958697, -2.69169618940638, 1.19839281085285],
                    [1.0, -1.69065929318241, 0.73248077421585], sig, axis=0)
    weighted = lfilter([1.0, -2.0, 1.0], [1.0, -1.99004745483398, 0.99007225036621], first, axis=0)
    total = np.r_[0.0, np.cumsum((weighted ** 2).sum(axis=1))]
    window = S.SR * 4 // 10
    starts = np.arange(0, len(sig) - window + 1, S.SR // 10)
    return -0.691 + 10 * np.log10((total[starts + window] - total[starts]) / window + 1e-10)


def mix(view):
    _cue, parts = S.stems(view)
    levels = {}
    for name, sig in S.balance(parts).items():
        levels[name] = momentary(sig)
        S.save(sig, OUT / f"{view}_{name}.wav")
    combined = S.mix(parts)
    S.save(combined, OUT / f"{view}_mix.wav")
    levels["mix"] = momentary(combined)
    np.savez(OUT / f"loud_{view}.npz", **levels)
    for name, row in levels.items():
        print(f"{name}: максимум за 400 мс {row.max():.1f} LUFS")


def words(keys):
    from faster_whisper import WhisperModel
    model = WhisperModel("small", device="cpu", compute_type="int8", download_root=str(OUT.parent / "asr"))
    for key in keys:
        segments, _info = model.transcribe(str(D.VOICE / f"{key}.wav"), language="ru", word_timestamps=True, beam_size=5)
        print(key, " ".join(f"{word.word.strip()}[{word.start:.2f}-{word.end:.2f}]" for s in segments for word in s.words))
        print("    ", " | ".join(f"{a:.2f}-{b:.2f} {text}" for a, b, text in M.spoken(key, 28)))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = ap.add_subparsers(dest="command", required=True)
    commands.add_parser("timings")
    commands.add_parser("covers")
    commands.add_parser("words").add_argument("keys", nargs="+", choices=sorted(V.jobs()))
    for name in ("captions", "mix", "frames"):
        sub = commands.add_parser(name)
        sub.add_argument("--view", choices=D.SIZES, default="wide")
        if name == "frames":
            sub.add_argument("take", choices=D.TAKES)
            sub.add_argument("shot")
            sub.add_argument("numbers", type=int, nargs="+")
    args = vars(ap.parse_args())
    command = args.pop("command")
    OUT.mkdir(parents=True, exist_ok=True)
    actions = dict(timings=timings, covers=covers, words=words, captions=captions, mix=mix, frames=frames)
    actions[command](**args)


if __name__ == "__main__":
    main()
