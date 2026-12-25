"""Голоса «Звёздного зёрнышка 3»: MiniMax → videos/star-seed-3/voice/*.wav (48 кГц, моно).

    python3 tools/video/star3_voice.py            # озвучить всё, чего ещё нет
    python3 tools/video/star3_voice.py g08 m04    # только эти реплики заново

Готовые файлы с тем же текстом и голосом не перезаписываются (отпечаток — voice/_done.json).
Ключ — MINIMAX_API_KEY или .env.secrets, как у остальных роликов (physics_tts.py).
"""
import json
from pathlib import Path
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import physics_tts as PT  # noqa: E402
import star3_lines as L  # noqa: E402

OUT = ROOT / "videos" / "star-seed-3" / "voice"


def synth(text, voice, key):
    """Одна реплика. Смесь тембров (mix) в physics_tts не поддержана — запрос собираем сами."""
    setting = {"speed": voice["speed"], "vol": 1.0, "pitch": voice["pitch"]}
    if voice.get("emotion"):
        setting["emotion"] = voice["emotion"]
    body = {
        "model": voice.get("model", PT.MODEL),
        "text": text,
        "stream": False,
        "language_boost": "Russian",
        "voice_setting": setting,
        "audio_setting": {"sample_rate": 44100, "bitrate": 256000, "format": "mp3", "channel": 1},
    }
    if "mix" in voice:
        setting["voice_id"] = ""
        body["timber_weights"] = [{"voice_id": name, "weight": weight} for name, weight in voice["mix"]]
    else:
        setting["voice_id"] = voice["voice_id"]
    errors = []
    for attempt in range(4):
        if attempt:
            time.sleep(6 * attempt)
        errors = []
        for host in PT.HOSTS:
            request = urllib.request.Request(
                host + "/v1/t2a_v2",
                data=json.dumps(body).encode("utf-8"),
                headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"},
            )
            try:
                with urllib.request.urlopen(request, timeout=120) as response:
                    answer = json.loads(response.read())
            except urllib.error.HTTPError as error:
                errors.append(f"{host}: HTTP {error.code}")
                continue
            except Exception as error:  # noqa: BLE001
                errors.append(f"{host}: {type(error).__name__}")
                continue
            base = answer.get("base_resp") or {}
            audio = (answer.get("data") or {}).get("audio")
            if base.get("status_code") == 0 and audio:
                return bytes.fromhex(audio)
            errors.append(f"{host}: {base.get('status_code')} {base.get('status_msg')}")
    raise RuntimeError("MiniMax не ответил звуком: " + "; ".join(errors))


def save(path, data):
    """mp3 → wav 48 кГц моно с обрезанной тишиной по краям: так реплику можно ставить точно в кадр."""
    raw = path.with_suffix(".mp3")
    raw.write_bytes(data)
    trim = ("silenceremove=start_periods=1:start_threshold=-46dB:start_silence=0.03,areverse,"
            "silenceremove=start_periods=1:start_threshold=-46dB:start_silence=0.08,areverse")
    subprocess.run([str(ENV.FFMPEG), "-y", "-v", "error", "-i", str(raw), "-af", trim,
                    "-ar", "48000", "-ac", "1", "-c:a", "pcm_s16le", str(path)], check=True)


def jobs():
    todo = {key: (voice, text) for key, (voice, text, _caption) in L.LINES.items()}
    for word, text in L.CHOIR_WORDS.items():
        for voice in L.CHOIR_VOICES:
            todo[f"choir_{word}_{voice}"] = (voice, text)
    return todo


def voice_job(name, voice_name, text):
    """Параметры и отпечаток реплики для генерации и проверки без обращения к сервису."""
    voice = {**L.VOICES[voice_name], **L.MANNER.get(name, {})}
    return voice, json.dumps([voice, text], ensure_ascii=False, sort_keys=True)


def main(only):
    OUT.mkdir(parents=True, exist_ok=True)
    done_file = OUT / "_done.json"
    done = json.loads(done_file.read_text(encoding="utf-8")) if done_file.exists() else {}
    key = None
    for name, (voice_name, text) in jobs().items():
        voice, stamp = voice_job(name, voice_name, text)
        path = OUT / f"{name}.wav"
        if only and name not in only:
            continue
        if not only and path.exists() and done.get(name) == stamp:
            continue
        key = key or PT.api_key()
        save(path, synth(text, voice, key))
        done[name] = stamp
        done_file.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[голос] {name}: {ENV.duration(path):.2f} с", flush=True)
    print(f"[голос] готово: {len(jobs())} записей в {OUT}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
