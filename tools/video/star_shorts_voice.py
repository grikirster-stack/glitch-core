"""Голоса шортсов «Звёздное зёрнышко»: MiniMax → videos/star-seed-shorts/voice/*.wav (48 кГц, моно).

    python3 tools/video/star_shorts_voice.py            # озвучить всё, чего ещё нет
    python3 tools/video/star_shorts_voice.py paw_z1     # только эти реплики заново

Запрос и обрезка тишины — те же, что у третьей части (star3_voice.py). Хор белых котиков колеса
(голос "choir") складывается из заготовок, как во второй части: слои подняты на разные полутона
и чуть разведены по времени (CHOIR в star_shorts_lines.py).
"""
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import physics_tts as PT  # noqa: E402
import star3_voice as V3  # noqa: E402
import star_shorts_lines as L  # noqa: E402

OUT = V3.ROOT / "videos" / "star-seed-shorts" / "voice"


def tempo(factor):
    """atempo умеет только 0,5…2: длинный сдвиг — цепочкой."""
    parts = []
    while factor < 0.5:
        parts.append("atempo=0.5")
        factor /= 0.5
    while factor > 2.0:
        parts.append("atempo=2.0")
        factor /= 2.0
    return ",".join(parts + [f"atempo={factor:.5f}"])


def choir(name, layers, speed):
    """Хор из заготовок: каждый слой выше на столько-то полутонов (длительность та же), с задержкой."""
    cmd = [str(ENV.FFMPEG), "-y", "-v", "error"]
    chains = []
    lead = ENV.duration(OUT / f"{layers[0][0]}.wav")      # все слои поют в темпе первого
    for k, (src, semitones, delay, gain) in enumerate(layers):
        cmd += ["-i", str(OUT / f"{src}.wav")]
        ratio = 2.0 ** (semitones / 12.0)
        fit = ENV.duration(OUT / f"{src}.wav") / lead
        chains.append(f"[{k}:a]asetrate={int(48000 * ratio)},aresample=48000,{tempo(fit / ratio)},"
                      f"adelay={delay}:all=1,volume={gain}[v{k}]")
    mix = "".join(f"[v{k}]" for k in range(len(layers)))
    # Быстрый хор — как запись на большей скорости: выше и короче.
    fast = f",asetrate={int(48000 * speed)},aresample=48000" if speed != 1.0 else ""
    chains.append(f"{mix}amix=inputs={len(layers)}:duration=longest:normalize=0{fast},alimiter=limit=0.9[a]")
    subprocess.run(cmd + ["-filter_complex", ";".join(chains), "-map", "[a]", "-ar", "48000", "-ac", "1",
                          "-c:a", "pcm_s16le", str(OUT / f"{name}.wav")], check=True)


def main(only):
    OUT.mkdir(parents=True, exist_ok=True)
    book = OUT / "_done.json"
    done = json.loads(book.read_text(encoding="utf-8")) if book.exists() else {}
    key = None
    for name, (voice_name, text, _caption) in L.LINES.items():
        if voice_name == "choir":
            continue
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
    for name, (layers, speed) in L.CHOIR.items():
        stamp = json.dumps([layers, speed, *[done.get(src) for src, *_rest in layers]], ensure_ascii=False)
        path = OUT / f"{name}.wav"
        if (only and name not in only) or (not only and path.exists() and done.get(name) == stamp):
            continue
        choir(name, layers, speed)
        done[name] = stamp
        book.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[хор] {name}: {ENV.duration(path):.2f} с", flush=True)
    print(f"[голос] готово: {len(L.LINES)} реплик", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
