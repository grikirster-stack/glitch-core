"""Голоса шортсов «Ленин с котиками»: MiniMax → videos/lenin-shorts/voice/*.wav (48 кГц, моно).

    python3 tools/video/lenin_shorts_voice.py               # озвучить всё, чего ещё нет
    python3 tools/video/lenin_shorts_voice.py glass_k1      # только эти реплики заново

Запрос и обрезка тишины — те же, что у «Звёздного зёрнышка 3» (star3_voice.py); голоса Тима и Кира —
серии (physics_tts.py), голос петуха — в lenin_shorts_lines.py: VOICES.
"""
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lenin_shorts_lines as L  # noqa: E402
import physics_env as ENV  # noqa: E402
import physics_tts as PT  # noqa: E402
import star3_voice as V3  # noqa: E402

OUT = V3.ROOT / "videos" / "lenin-shorts" / "voice"


def squeeze(path, longest):
    """Паузы внутри реплики короче: от каждой остаётся не больше longest секунд."""
    whole = path.with_name(path.stem + "_whole.wav")
    path.replace(whole)
    quiet = f"silenceremove=stop_periods=-1:stop_duration={longest}:stop_threshold=-40dB"
    subprocess.run([str(ENV.FFMPEG), "-y", "-v", "error", "-i", str(whole), "-af", quiet,
                    "-ar", "48000", "-ac", "1", "-c:a", "pcm_s16le", str(path)], check=True)
    whole.unlink()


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
        if name in L.SQUEEZE:
            squeeze(path, L.SQUEEZE[name])
        done[name] = stamp
        book.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[голос] {name}: {ENV.duration(path):.2f} с", flush=True)
    print(f"[голос] готово: {len(L.LINES)} реплик", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
