"""Голоса «Звёздного зёрнышка 4»: MiniMax → videos/star-seed-4/voice/*.wav (48 кГц, моно).

    python3 tools/video/star4_voice.py            # озвучить всё, чего ещё нет
    python3 tools/video/star4_voice.py b05 y03    # только эти реплики заново

Запрос и обрезка тишины — те же, что у третьей части (star3_voice.py). Готовые файлы с тем же текстом
и голосом не перезаписываются (отпечаток — voice/_done.json).
"""
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import physics_tts as PT  # noqa: E402
import star3_voice as V3  # noqa: E402
import star4_lines as L  # noqa: E402

OUT = V3.ROOT / "videos" / "star-seed-4" / "voice"


def jobs():
    """Все записи: реплики и заготовки хора → (голос, текст)."""
    todo = {key: (voice, text) for key, (voice, text, _caption) in L.LINES.items()}
    for word, text in L.CHOIR_WORDS.items():
        for voice in L.CHOIR_VOICES:
            todo[f"choir_{word}_{voice}"] = (voice, text)
    return todo


def voice_job(name, voice_name, text):
    """Параметры и отпечаток реплики — для записи и для проверки без обращения к сервису."""
    voice = {**L.VOICES[voice_name], **L.MANNER.get(name, {})}
    return voice, json.dumps([voice, text], ensure_ascii=False, sort_keys=True)


def main(only):
    OUT.mkdir(parents=True, exist_ok=True)
    book = OUT / "_done.json"
    done = json.loads(book.read_text(encoding="utf-8")) if book.exists() else {}
    key = None
    for name, (voice_name, text) in jobs().items():
        voice, stamp = voice_job(name, voice_name, text)
        path = OUT / f"{name}.wav"
        if only and name not in only:
            continue
        if not only and path.exists() and done.get(name) == stamp:
            continue
        key = key or PT.api_key()
        V3.save(path, V3.synth(text, voice, key))
        done[name] = stamp
        book.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[голос] {name}: {ENV.duration(path):.2f} с", flush=True)
    print(f"[голос] готово: {len(jobs())} записей в {OUT}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
