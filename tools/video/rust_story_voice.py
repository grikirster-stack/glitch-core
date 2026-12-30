"""Голоса прохождения «Кто стучит из-под земли?»: MiniMax → videos/rust-story/voice/*.wav (48 кГц, моно).

    python3 tools/video/rust_story_voice.py            # озвучить всё, чего ещё нет
    python3 tools/video/rust_story_voice.py b07 c12    # только эти реплики заново

Запрос и обрезка тишины — те же, что у «Звёздного зёрнышка 3» (star3_voice.py). Запись сервиса ложится в voice/raw и
с тем же текстом и голосом не перезаписывается (отпечаток — voice/raw/_done.json). Из неё делается чистовая: длинные паузы
внутри реплики укорочены — дети перебивают друг друга, а не читают по ролям. Хор складывается из отдельных записей.
"""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from scipy.io import wavfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import physics_tts as PT  # noqa: E402
import rust_story_lines as L  # noqa: E402
import star3_voice as V3  # noqa: E402

OUT = V3.ROOT / "videos" / "rust-story" / "voice"
RAW = OUT / "raw"
RATE = 48000
# Сколько тишины оставить между словами: ребятам поменьше, рассказчикам писем побольше, а где пауза играет — ещё больше.
PAUSE = {"tim": 0.26, "kir": 0.26}
PAUSE_OTHERS = 0.34
PAUSE_LINE = {"h01": 0.5, "c05": 0.5, "f06": 0.6, "j05": 0.4, "j06": 0.45, "j08": 0.5, "j10": 0.55, "k03": 0.45, "o06": 0.4,
              "o07": 0.4, "r08": 0.5, "e01": 0.36, "n16": 0.45, "count": 0.4}


def jobs():
    """Все записи: реплики и отдельные голоса хора → (голос, текст)."""
    todo = {key: (voice, text) for key, (voice, text, _caption) in L.LINES.items()}
    for word, (who, text, _caption) in L.CHOIR.items():
        for voice in L.CHOIR_VOICES[who]:
            todo[f"choir_{word}_{voice}"] = (voice, text)
    return todo


def voice_job(name, voice_name, text):
    """Параметры и отпечаток реплики — для записи и для проверки без обращения к сервису."""
    voice = {**L.VOICES[voice_name], **L.MANNER.get(name, {})}
    return voice, json.dumps([voice, text], ensure_ascii=False, sort_keys=True)


def tighten(sound, limit):
    """Укоротить паузы внутри реплики до limit секунд; стык сглажен, чтобы не щёлкал."""
    size = int(0.01 * RATE)
    count = len(sound) // size
    if count < 10:
        return sound
    level = np.sqrt((sound[:count * size].astype(np.float64).reshape(count, size) ** 2).mean(axis=1))
    quiet = level < max(110.0, level.max() * 0.035)
    keep = int(limit * 100)
    pieces, at, n = [], 0, 0
    while n < count:
        if not quiet[n]:
            n += 1
            continue
        end = n
        while end < count and quiet[end]:
            end += 1
        if n > 0 and end < count and end - n > keep:
            pieces.append(sound[at:(n + keep // 2) * size].copy())
            at = (end - (keep - keep // 2)) * size
        n = end
    pieces.append(sound[at:].copy())
    fade = int(0.006 * RATE)
    for k, piece in enumerate(pieces):
        ramp = np.linspace(0, 1, min(fade, len(piece)))
        if k:
            piece[:len(ramp)] = piece[:len(ramp)] * ramp
        if k < len(pieces) - 1:
            piece[-len(ramp):] = piece[-len(ramp):] * ramp[::-1]
    return np.concatenate(pieces)


def finish(name, voice_name):
    """Чистовая запись: паузы, а у бортового компьютера ещё и динамик."""
    _rate, sound = wavfile.read(RAW / f"{name}.wav")
    limit = PAUSE_LINE.get(name, PAUSE.get(voice_name, PAUSE_OTHERS))
    path = OUT / f"{name}.wav"
    wavfile.write(path, RATE, tighten(sound, limit).astype(np.int16))
    if voice_name == "computer":
        robot(path)


def robot(path):
    """Бортовой компьютер: тот же голос через маленький динамик."""
    raw = path.with_suffix(".raw.wav")
    path.rename(raw)
    chain = ("highpass=f=260,lowpass=f=4200,acrusher=bits=9:mix=0.35:mode=log:aa=1,"
             "aecho=0.8:0.6:11:0.35,tremolo=f=32:d=0.25,volume=1.35")
    subprocess.run([str(ENV.FFMPEG), "-y", "-v", "error", "-i", str(raw), "-af", chain,
                    "-ar", str(RATE), "-ac", "1", "-c:a", "pcm_s16le", str(path)], check=True)
    raw.unlink()


def loudness(sound):
    """Громкость речи без пауз: среднее по верхней половине окон."""
    size = int(0.05 * RATE)
    count = max(1, len(sound) // size)
    frames = sound[:count * size].reshape(count, size) if len(sound) >= size else sound[None]
    power = np.sort((frames.astype(np.float64) ** 2).mean(axis=1))
    return float(np.sqrt(power[len(power) // 2:].mean()) + 1e-9)


def choir(word):
    """Сложить голоса хора: подтянуть к одной длине и чуть развести — слышно толпу, а слова не тонут."""
    names = [f"choir_{word}_{voice}" for voice in L.CHOIR_VOICES[L.CHOIR[word][0]]]
    sizes = [ENV.duration(OUT / f"{name}.wav") for name in names]
    common = float(np.median(sizes))
    parts = []
    for name, size in zip(names, sizes):
        pace = min(1.7, max(0.6, size / common))
        got = subprocess.run([str(ENV.FFMPEG), "-v", "error", "-i", str(OUT / f"{name}.wav"), "-af", f"atempo={pace:.4f}",
                              "-f", "f32le", "-ar", str(RATE), "-ac", "1", "-"], capture_output=True, check=True).stdout
        parts.append(np.frombuffer(got, np.float32))
    late = [int(0.012 * RATE * (k % 3)) for k in range(len(parts))]
    out = np.zeros(max(len(part) + at for part, at in zip(parts, late)), np.float32)
    for part, at in zip(parts, late):
        out[at:at + len(part)] += part * (0.1 / loudness(part))
    out *= 0.9 / max(0.9, np.abs(out).max())
    wavfile.write(OUT / f"{word}.wav", RATE, (out * 32767).astype(np.int16))


def main(only):
    RAW.mkdir(parents=True, exist_ok=True)
    book = RAW / "_done.json"
    done = json.loads(book.read_text(encoding="utf-8")) if book.exists() else {}
    key = None
    for name, (voice_name, text) in jobs().items():
        voice, stamp = voice_job(name, voice_name, text)
        path = RAW / f"{name}.wav"
        if only and name not in only:
            continue
        if not only and path.exists() and done.get(name) == stamp:
            finish(name, voice_name)
            continue
        key = key or PT.api_key()
        V3.save(path, V3.synth(text, voice, key))
        finish(name, voice_name)
        done[name] = stamp
        book.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[голос] {name}: {ENV.duration(path):.2f} с", flush=True)
    for word in L.CHOIR:
        choir(word)
    print(f"[голос] готово: {len(jobs())} записей в {OUT}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
