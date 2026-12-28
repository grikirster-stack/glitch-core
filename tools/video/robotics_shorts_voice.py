"""Голоса шортсов «Робототехника с котиками»: MiniMax → videos/robotics-shorts/voice/*.wav (48 кГц, моно).

    python3 tools/video/robotics_shorts_voice.py              # озвучить всё, чего ещё нет
    python3 tools/video/robotics_shorts_voice.py cup_t1       # только эти реплики заново

Запрос и обрезка тишины — те же, что у «Звёздного зёрнышка 3» (star3_voice.py); голоса Тима и Кира —
серии (physics_tts.py). «Мяу» робота — тот же голос Кира: динамик ему добавляет звук (robotics_shorts_score.py).
"""
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import robotics_shorts_lines as L  # noqa: E402
import physics_env as ENV  # noqa: E402
import physics_tts as PT  # noqa: E402
import star3_voice as V3  # noqa: E402

OUT = V3.ROOT / "videos" / "robotics-shorts" / "voice"


def main(only):
    OUT.mkdir(parents=True, exist_ok=True)
    book = OUT / "_done.json"
    done = json.loads(book.read_text(encoding="utf-8")) if book.exists() else {}
    key = None
    for name, (voice_name, text, _caption) in L.LINES.items():
        voice = {**L.VOICES[voice_name], **L.MANNER.get(name, {})}
        stamp = json.dumps([voice, text], ensure_ascii=False, sort_keys=True)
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
    print(f"[голос] готово: {len(L.LINES)} реплик", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
