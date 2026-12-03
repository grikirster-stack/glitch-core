"""Озвучка MiniMax для роликов серии «Физика с котиками Мурры».

    python3 tools/video/physics_tts.py <папка voice> <файл реплик .json>

Файл реплик: {"ключ": {"voice": "narrator|tim|kir", "text": "..."}}. Ключ API — переменная
MINIMAX_API_KEY или файл .env.secrets в корне (в репозиторий не коммитится). Готовые файлы
не перезаписываются, пока текст и голос те же (отпечаток — в voice/_done.json).
"""
import hashlib
import json
import os
from pathlib import Path
import sys
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
HOSTS = ("https://api.minimax.io", "https://api.minimaxi.com")
MODEL = os.environ.get("MINIMAX_TTS_MODEL", "speech-02-hd")
# Голоса канала (docs/video_perceptron.md): рассказчица, Тим, Кир.
VOICES = {
    "narrator": {"voice_id": "Russian_BrightHeroine", "speed": 1.0, "pitch": 0},
    "tim": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
    "kir": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0},
}


def api_key():
    key = os.environ.get("MINIMAX_API_KEY", "")
    secrets = ROOT / ".env.secrets"
    if not key and secrets.exists():
        for line in secrets.read_text(encoding="utf-8").splitlines():
            name, _, value = line.partition("=")
            if name.strip() == "MINIMAX_API_KEY":
                key = value.strip().strip('"').strip("'")
    if not key:
        raise SystemExit("Нет MINIMAX_API_KEY (переменная окружения или .env.secrets)")
    return key


def synth(text, voice, key):
    body = {
        "model": MODEL,
        "text": text,
        "stream": False,
        "language_boost": "Russian",
        "voice_setting": {"voice_id": voice["voice_id"], "speed": voice["speed"], "vol": 1.0, "pitch": voice["pitch"]},
        "audio_setting": {"sample_rate": 32000, "bitrate": 128000, "format": "mp3", "channel": 1},
    }
    errors = []
    # Частые запросы подряд сервис иногда отбивает (лимит) — тогда пауза и ещё попытка.
    for attempt in range(4):
        if attempt:
            time.sleep(8 * attempt)
        errors = []
        for host in HOSTS:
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


def main(voice_dir, lines_file):
    voice_dir = Path(voice_dir)
    voice_dir.mkdir(parents=True, exist_ok=True)
    lines = json.loads(Path(lines_file).read_text(encoding="utf-8"))
    done_file = voice_dir / "_done.json"
    done = json.loads(done_file.read_text(encoding="utf-8")) if done_file.exists() else {}
    key = None
    for name, line in lines.items():
        voice = VOICES[line["voice"]]
        stamp = hashlib.sha1(json.dumps([MODEL, voice, line["text"]], ensure_ascii=False).encode("utf-8")).hexdigest()
        out = voice_dir / f"{name}.mp3"
        if out.exists() and done.get(name) == stamp:
            continue
        key = key or api_key()
        out.write_bytes(synth(line["text"], voice, key))
        done[name] = stamp
        done_file.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[tts] {name}: {out.stat().st_size} байт", flush=True)
    print(f"[tts] готово: {len(lines)} реплик в {voice_dir}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
