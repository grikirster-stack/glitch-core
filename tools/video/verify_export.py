"""Проверка готового ролика перед публикацией — по самому файлу, а не по тому, что задумано.

    python tools/video/verify_export.py videos/physics/t13/youtube/t13_youtube.mp4
    python tools/video/verify_export.py ролик.mp4 --size 1080x1920 --fps 30 --json отчёт.json
    python tools/video/verify_export.py --self-test      # два синтетических ролика: годный и нет

Монтаж (resort_edit, physics_edit, youtube_pack) пишет файл и верит, что он получился. Здесь файл
открывается заново (ffprobe и один проход ffmpeg) и сверяется с правилами канала:

  ПРОВАЛ — формат или звук не годятся для публикации:
    * видео не H.264 / yuv420p, диапазон яркости «pc» (ffprobe пишет yuvj420p — так выходило из
      записи Godot без пересчёта, часть плееров показывает такой ролик блёклым);
    * размер или частота кадров не те, что заданы; кадры идут неровно; кадров не столько,
      сколько длится ролик;
    * звука нет, он не AAC 48 кГц стерео или длится не столько, сколько видео (больше 0,1 с);
    * истинный пик звука выше −1 dBTP (после сжатия будет треск) или громкость вне −18…−12 LUFS.
  ЗАМЕЧАНИЕ — посмотреть глазами и ушами:
    * чёрный экран дольше 0,5 с и стоп-кадр дольше 4 с, с таймкодами (финальная карточка и пауза
      на вопросе — нормально, зависший кадр посреди опыта — нет);
    * разброс громкости LRA больше 12 LU (на телефоне тихие места пропадут);
    * в потоке нет подписи BT.709.

Код возврата: 0 — провалов нет, 1 — есть. Просмотр и прослушивание целиком скрипт не заменяет:
он ловит то, что видно прибором.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]

LUFS_RANGE = (-18.0, -12.0)      # интегральная громкость; площадки приводят к −14
TRUE_PEAK_MAX = -1.0             # dBTP
LRA_NOTE = 12.0                  # LU
BLACK_SECONDS = 0.5
FREEZE_SECONDS = 4.0
AV_GAP_MAX = 0.1                 # с: звук и видео кончаются вместе


def _tool(name):
    """ffmpeg / ffprobe: переменная окружения, .tools/ffmpeg проекта или PATH."""
    for candidate in (os.environ.get(name.upper()), ROOT / ".tools" / "ffmpeg" / f"{name}.exe",
                      ROOT / ".tools" / "ffmpeg" / name, shutil.which(name)):
        if candidate and Path(candidate).is_file():
            return str(candidate)
    raise SystemExit(f"Нет {name}: поставьте ffmpeg в PATH или в .tools/ffmpeg, либо задайте переменную {name.upper()}")


def _ratio(text):
    if not text or text in ("0/0", "N/A"):
        return 0.0
    a, _, b = str(text).partition("/")
    return float(a) / float(b or 1)


def probe(path):
    """Потоки и контейнер как их видит ffprobe."""
    out = subprocess.run([_tool("ffprobe"), "-v", "error", "-show_entries",
                          "format=duration:stream=codec_type,codec_name,pix_fmt,width,height,r_frame_rate,avg_frame_rate,"
                          "nb_frames,duration,color_range,color_space,color_transfer,color_primaries,sample_rate,channels",
                          "-of", "json", str(path)], capture_output=True, text=True, encoding="utf-8", check=True).stdout
    data = json.loads(out)
    video = next((s for s in data["streams"] if s["codec_type"] == "video"), None)
    audio = next((s for s in data["streams"] if s["codec_type"] == "audio"), None)
    return video, audio, float(data["format"].get("duration", 0.0))


def measure(path, has_audio):
    """Один проход декодера: громкость (EBU R128), чёрные экраны и стоп-кадры."""
    graph = f"[0:v]blackdetect=d={BLACK_SECONDS}:pix_th=0.06,freezedetect=n=0.003:d={FREEZE_SECONDS}[v]"
    maps = ["-map", "[v]"]
    if has_audio:
        graph += ";[0:a]ebur128=peak=true[a]"
        maps += ["-map", "[a]"]
    log = subprocess.run([_tool("ffmpeg"), "-hide_banner", "-nostats", "-i", str(path), "-filter_complex", graph, *maps,
                          "-f", "null", "-"], capture_output=True, text=True, encoding="utf-8", errors="replace").stderr

    def last(pattern):
        found = re.findall(pattern, log)
        return float(found[-1]) if found else None

    return {
        "lufs": last(r"I:\s+(-?\d+(?:\.\d+)?) LUFS"),
        "lra": last(r"LRA:\s+(-?\d+(?:\.\d+)?) LU"),
        "true_peak": last(r"Peak:\s+(-?\d+(?:\.\d+)?) dBFS"),
        "black": [(float(a), float(b)) for a, b in re.findall(r"black_start:(\d+(?:\.\d+)?) black_end:(\d+(?:\.\d+)?)", log)],
        "freeze": [float(a) for a in re.findall(r"freeze_start: (\d+(?:\.\d+)?)", log)],
    }


def _clock(seconds):
    return "%d:%04.1f" % (int(seconds) // 60, seconds % 60)


def verify(path, size=None, fps=None, silent=False):
    """Возвращает {"file", "fails": [...], "notes": [...], "facts": {...}}."""
    video, audio, total = probe(path)
    fails, notes, facts = [], [], {"duration": round(total, 3)}
    if video is None:
        return {"file": str(path), "fails": ["нет видеопотока"], "notes": [], "facts": facts}
    rate, avg = _ratio(video.get("r_frame_rate")), _ratio(video.get("avg_frame_rate"))
    v_dur = float(video.get("duration") or total)
    frames = int(video.get("nb_frames") or 0)
    facts.update(video="%s %s" % (video.get("codec_name"), video.get("pix_fmt")),
                 size="%sx%s" % (video.get("width"), video.get("height")), fps=round(rate, 3), frames=frames,
                 color="%s %s/%s/%s" % (video.get("color_range"), video.get("color_space"), video.get("color_transfer"),
                                        video.get("color_primaries")))
    if video.get("codec_name") != "h264":
        fails.append("видео %s, нужен h264" % video.get("codec_name"))
    if video.get("pix_fmt") != "yuv420p" or video.get("color_range") == "pc":
        fails.append("формат пикселей %s, диапазон %s — нужен yuv420p с диапазоном tv (resort_edit.TV709)"
                     % (video.get("pix_fmt"), video.get("color_range")))
    if size and facts["size"] != size:
        fails.append("размер кадра %s, задан %s" % (facts["size"], size))
    if fps and abs(rate - fps) > 0.01:
        fails.append("частота кадров %.3f, задана %g" % (rate, fps))
    if rate <= 0.0 or abs(rate - avg) > rate * 0.002:
        fails.append("кадры идут неровно: заявлено %.3f к/с, в среднем %.3f" % (rate, avg))
    if frames and rate > 0.0 and abs(frames - v_dur * rate) > 1.5:
        fails.append("кадров %d, а по длительности должно быть %.1f" % (frames, v_dur * rate))
    if video.get("color_space") != "bt709":
        notes.append("нет подписи BT.709 (матрица: %s) — цвет зависит от плеера" % video.get("color_space"))

    if audio is None:
        if not silent:
            fails.append("звука нет (для немого ролика — ключ --silent)")
    else:
        a_dur = float(audio.get("duration") or total)
        facts.update(audio="%s %s Гц, каналов %s" % (audio.get("codec_name"), audio.get("sample_rate"), audio.get("channels")))
        if audio.get("codec_name") != "aac" or str(audio.get("sample_rate")) != "48000" or int(audio.get("channels") or 0) != 2:
            fails.append("звук %s — нужен AAC 48000 Гц стерео" % facts["audio"])
        if abs(a_dur - v_dur) > AV_GAP_MAX:
            fails.append("звук длится %.2f с, видео %.2f с" % (a_dur, v_dur))

    seen = measure(path, audio is not None)
    if audio is not None:
        facts.update(lufs=seen["lufs"], lra=seen["lra"], true_peak=seen["true_peak"])
        if seen["lufs"] is None:
            fails.append("громкость не измерена")
        elif seen["lufs"] < -60.0:
            fails.append("звуковая дорожка есть, но в ней тишина (%.1f LUFS)" % seen["lufs"])
        elif not LUFS_RANGE[0] <= seen["lufs"] <= LUFS_RANGE[1]:
            fails.append("громкость %.1f LUFS вне %g…%g" % (seen["lufs"], LUFS_RANGE[0], LUFS_RANGE[1]))
        if seen["true_peak"] is not None and seen["true_peak"] > TRUE_PEAK_MAX:
            fails.append("истинный пик %+.1f dBTP выше %+.1f — после сжатия будет треск" % (seen["true_peak"], TRUE_PEAK_MAX))
        if seen["lra"] is not None and seen["lra"] > LRA_NOTE:
            notes.append("разброс громкости LRA %.1f LU (> %g): тихие места на телефоне пропадут" % (seen["lra"], LRA_NOTE))
    for a, b in seen["black"]:
        notes.append("чёрный экран %s–%s" % (_clock(a), _clock(b)))
    if seen["freeze"]:
        notes.append("стоп-кадр дольше %g с: с %s" % (FREEZE_SECONDS, ", ".join(_clock(t) for t in seen["freeze"])))
    return {"file": str(path), "fails": fails, "notes": notes, "facts": facts}


def report(result):
    print(result["file"])
    for key, value in result["facts"].items():
        print("  %-10s %s" % (key, value))
    for line in result["fails"]:
        print("  ПРОВАЛ     " + line)
    for line in result["notes"]:
        print("  ЗАМЕЧАНИЕ  " + line)
    print("  ИТОГ       %s" % ("провалов нет" if not result["fails"] else "провалов %d" % len(result["fails"])))


def self_test():
    """Годный ролик проходит, негодный (полный диапазон, моно, тихий) — нет."""
    ffmpeg = _tool("ffmpeg")
    with tempfile.TemporaryDirectory() as folder:
        good, bad = Path(folder) / "good.mp4", Path(folder) / "bad.mp4"
        source = ["-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30", "-f", "lavfi", "-i",
                  "anoisesrc=color=pink:sample_rate=48000:amplitude=0.25", "-t", "6"]
        subprocess.run([ffmpeg, "-y", "-v", "error", *source, "-vf",
                        "format=yuv420p,setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709",
                        "-af", "loudnorm=I=-14:TP=-2:LRA=7", "-ar", "48000", "-c:v", "libx264", "-preset", "veryfast",
                        "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-ac", "2", str(good)], check=True)
        subprocess.run([ffmpeg, "-y", "-v", "error", *source, "-vf", "format=yuvj420p", "-af", "volume=0.02",
                        "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuvj420p", "-color_range", "pc",
                        "-c:a", "aac", "-ar", "44100", "-ac", "1", str(bad)], check=True)
        ok, no = verify(good, size="1280x720", fps=30), verify(bad, size="1920x1080", fps=60)
        report(ok)
        report(no)
        text = " | ".join(no["fails"])
        checks = [
            ("годный ролик проходит", not ok["fails"]),
            ("у годного измерены громкость и пик", ok["facts"].get("lufs") is not None and ok["facts"].get("true_peak") is not None),
            ("полный диапазон пойман", "yuvj420p" in text),
            ("чужой размер и частота пойманы", "размер кадра" in text and "частота кадров" in text),
            ("моно 44,1 кГц поймано", "AAC 48000" in text),
            ("тихий звук пойман", "LUFS" in text),
        ]
        old_peak, new_peak = _limiter_peak("alimiter=limit=0.95"), _limiter_peak(_limiter())
        print("  лимитер на резких всплесках: прежний %+.1f dBTP, нынешний %+.1f dBTP" % (old_peak, new_peak))
        checks.append(("лимитер монтажа держит истинный пик не выше %+.1f dBTP" % TRUE_PEAK_MAX, new_peak <= TRUE_PEAK_MAX))
        checks.append(("проверка чувствительна: прежний лимитер на том же сигнале не проходит", old_peak > TRUE_PEAK_MAX))
        for label, passed in checks:
            print("  %s %s" % ("OK  " if passed else "FAIL", label))
        return 0 if all(passed for _, passed in checks) else 1


def _limiter():
    """Цепочка лимитера из монтажа (resort_edit.LIMITER) — та же строка, что уходит в ffmpeg."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import resort_edit
    return resort_edit.LIMITER


def _limiter_peak(chain):
    """Истинный пик после лимитера на худшем для него звуке: тихий тон и короткие громкие всплески
    меандра 3,1 кГц (резкие фронты дают пик между отсчётами)."""
    source = ("aevalsrc=exprs='if(lt(mod(t\\,0.5)\\,0.03)\\,1.6*sgn(sin(2*PI*3100*t))\\,0.35*sin(2*PI*220*t))'"
              ":sample_rate=48000:duration=8,aformat=channel_layouts=stereo")
    log = subprocess.run([_tool("ffmpeg"), "-hide_banner", "-nostats", "-f", "lavfi", "-i",
                          f"{source},{chain},ebur128=peak=true", "-f", "null", "-"],
                         capture_output=True, text=True, encoding="utf-8", errors="replace").stderr
    found = re.findall(r"Peak:\s+(-?\d+(?:\.\d+)?) dBFS", log)
    if not found:
        raise SystemExit("ffmpeg не измерил пик лимитера:\n" + log[-400:])
    return float(found[-1])


def main():
    parser = argparse.ArgumentParser(description="Проверка готового ролика по правилам канала")
    parser.add_argument("files", nargs="*")
    parser.add_argument("--size", help="ожидаемый размер кадра, например 1280x720")
    parser.add_argument("--fps", type=float, help="ожидаемая частота кадров")
    parser.add_argument("--silent", action="store_true", help="ролик без звука — так и задумано")
    parser.add_argument("--json", help="куда записать отчёт")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if not args.files:
        parser.error("нужен файл ролика или --self-test")
    results = [verify(Path(name), args.size, args.fps, args.silent) for name in args.files]
    for result in results:
        report(result)
    if args.json:
        Path(args.json).write_text(json.dumps(results, ensure_ascii=False, indent=1), encoding="utf-8")
    return 1 if any(result["fails"] for result in results) else 0


if __name__ == "__main__":
    sys.exit(main())
