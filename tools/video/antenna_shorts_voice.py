"""Голоса шортсов «Антенны с котиками»: MiniMax → videos/antenna-shorts/voice/*.wav (48 кГц, моно).

    python3 tools/video/antenna_shorts_voice.py               # озвучить всё, чего ещё нет
    python3 tools/video/antenna_shorts_voice.py polar_k1      # только эти реплики заново

Запрос и обрезка тишины — те же, что у «Звёздного зёрнышка 3» (star3_voice.py); голоса Тима и Кира —
серии (physics_tts.py). Реплику из antenna_shorts_lines.py: CUT эфир обрывает на полуслове — обрезана сама запись,
поэтому губы, подпись и звук кончаются вместе.
"""
import array
import json
from pathlib import Path
import sys
import wave

sys.path.insert(0, str(Path(__file__).resolve().parent))
import antenna_shorts_lines as L  # noqa: E402
import physics_env as ENV  # noqa: E402
import physics_tts as PT  # noqa: E402
import star3_voice as V3  # noqa: E402

OUT = V3.ROOT / "videos" / "antenna-shorts" / "voice"


def cut_short(path, sec, fade=0.03):
    """Связь пропала: запись кончается на секунде sec, последние fade секунд гаснут — без щелчка."""
    with wave.open(str(path), "rb") as record:
        shape = record.getparams()
        samples = array.array("h", record.readframes(int(sec * shape.framerate)))
    tail = int(fade * shape.framerate)
    for k in range(tail):
        samples[-1 - k] = int(samples[-1 - k] * k / tail)
    with wave.open(str(path), "wb") as record:
        record.setparams(shape)
        record.writeframes(samples.tobytes())


def main(only):
    OUT.mkdir(parents=True, exist_ok=True)
    book = OUT / "_done.json"
    done = json.loads(book.read_text(encoding="utf-8")) if book.exists() else {}
    key = None
    for name, (voice_name, text, _caption) in L.LINES.items():
        voice = {**L.VOICES[voice_name], **L.MANNER.get(name, {})}
        cut = L.CUT.get(name)
        stamp = json.dumps([voice, text, cut] if cut else [voice, text], ensure_ascii=False, sort_keys=True)
        path = OUT / f"{name}.wav"
        if only and name not in only:
            continue
        if not only and path.exists() and done.get(name) == stamp:
            continue
        key = key or PT.api_key()
        V3.save(path, V3.synth(text, voice, key))
        if cut:
            cut_short(path, cut)
        done[name] = stamp
        book.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[голос] {name}: {ENV.duration(path):.2f} с", flush=True)
    print(f"[голос] готово: {len(L.LINES)} реплик", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
