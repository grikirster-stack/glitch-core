"""Монтаж ролика «Горнолыжный курорт» из записи режиссёра (resort_director.py).

    python tools/video/resort_edit.py take7            # стройка и шоу из одного дубля
    python tools/video/resort_edit.py take7 take8      # стройка из take7, шоу из take8

Берёт videos/ski-resort/raw/<take>_build.avi (стройка, 15 к/с) и <take>_show.avi (шоу,
30 к/с) с метками кадров (<take>_*_marks.json), озвучку videos/ski-resort/voice/*.mp3 и
склеивает videos/ski-resort/ski_resort.mp4: стройка — таймлапс без звука игры, шоу —
в реальном времени со звуком игры, ожидания гондолы — ускорены. Голос кладётся поверх
всего ролика по своим отметкам (может переходить через склейку), звук игры и музыка
(voice/music.wav, tools/video/resort_music.py) под голосом приглушаются (sidechain).
Вертикальная версия для телефона — ski_resort_vertical.mp4 (1080×1920, кадр по центру
на размытом фоне, заголовок сверху).
"""
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
VID = ROOT / "videos" / "ski-resort"
FFMPEG = ROOT / ".tools" / "ffmpeg" / "ffmpeg.exe"
FONT = "C\\:/Windows/Fonts/segoeuib.ttf"
# Запись Godot (MJPEG в AVI) идёт в полном диапазоне яркости (yuvj420p, матрица BT.601). Если её
# просто перекодировать, H.264 остаётся помеченным «pc / bt470bg» (ffprobe пишет yuvj420p): часть
# плееров и площадок показывает такой ролик блёклым или с проваленными тенями. Хвост TV709
# дописывается к фильтру scale первого кодирования из AVI (пересчёт диапазона и матрицы, формат
# и подписи кадров), COLOR_TAGS — к параметрам кодека: выходит обычный yuv420p, диапазон «tv»,
# BT.709. Проверка готового файла — verify_export.py.
TV709 = (":out_range=tv:out_color_matrix=bt709,format=yuv420p,"
         "setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709")
COLOR_TAGS = ["-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709"]
# Лимитер в конце сведения. Прежний «alimiter=limit=0.95» истинный пик не держал: он смотрит на
# отсчёты 48 кГц, а пик между отсчётами выше (у kosmosklon_motion выходило +1,4 dBTP), и по
# умолчанию ещё возвращает уровень к 0 dB (level). Здесь лимитер работает на 192 кГц — вчетверо
# чаще, пик между отсчётами ему виден, — держит −1,5 dBFS и уровень обратно не поднимает.
# На сигнале с резкими всплесками: было +2,3 dBTP, стало −1,3 (verify_export.py --self-test).
LIMITER = "aresample=192000,alimiter=limit=0.84:level=disabled,aresample=48000"


def marks(take, part):
    d = json.loads((VID / "raw" / f"{take}_{part}_marks.json").read_text(encoding="utf-8"))
    return {m[0]: int(m[1]) for m in d["marks"]}, d


def voice(name):
    return VID / "voice" / f"{name}.mp3"


def _text(t, size, color, y, until=None):
    en = f":enable='lt(t,{until})'" if until else ""
    return (f"drawtext=fontfile='{FONT}':text='{t}':fontsize={size}:fontcolor={color}:borderw=4:"
            f"bordercolor=0x1B2330:x=(w-text_w)/2:y={y}{en}")


def segment(out, src, fps_src, a, b, speed=1.0, game_vol=0.8, title=None, label=None, hold=0.0, fade_out=0.0):
    """Кусок [a, b] (кадры источника) → out; speed > 1 — таймлапс без звука игры;
    hold — заморозить первый кадр на столько секунд (заставка). Возвращает длину, с."""
    t0, t1 = a / fps_src, b / fps_src
    dur = (t1 - t0) / speed + hold
    vf = f"[0:v]setpts=(PTS-STARTPTS)/{speed},fps=30,scale=1280:720:flags=neighbor{TV709}"
    if hold > 0:
        vf += f",tpad=start_mode=clone:start_duration={hold:.2f}"
    if title:
        big, small = title
        until = hold + 1.5
        vf += "," + _text(big, 56, "white", "h*0.28", until) + "," + _text(small, 30, "0xFFD86E", "h*0.28+74", until)
    if label:
        vf += (f",drawtext=fontfile='{FONT}':text='{label}':fontsize=26:fontcolor=white:borderw=3:"
               f"bordercolor=0x1B2330:x=w-text_w-24:y=h-text_h-20")
    if fade_out > 0:
        vf += f",fade=t=out:st={max(0.0, dur - fade_out):.2f}:d={fade_out:.2f}"
    vf += "[v]"
    if speed == 1.0 and game_vol > 0:
        af = f"[0:a]asetpts=PTS-STARTPTS,volume={game_vol:.2f}"
        if hold > 0:
            ms = int(hold * 1000)
            af += f",adelay={ms}|{ms}"
        af += f",apad,atrim=0:{dur:.3f}[a]"
    else:
        af = f"anullsrc=r=48000:cl=stereo,atrim=0:{dur:.3f}[a]"
    cmd = [str(FFMPEG), "-y", "-v", "error", "-ss", f"{t0:.3f}", "-to", f"{t1:.3f}", "-i", str(src),
           "-filter_complex", vf + ";" + af, "-map", "[v]", "-map", "[a]", "-t", f"{dur:.3f}",
           "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", *COLOR_TAGS,
           "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", str(out)]
    subprocess.run(cmd, check=True)
    return dur


def mix(joined, voices, music, total, out, music_vol=0.20):
    """Голос поверх склейки joined: voices — [(файл, секунда)], игра и музыка (если файл
    есть) под голосом тише (sidechain), голос громче. total — длина ролика, с."""
    music = Path(music)
    has_music = music.exists()
    cmd = [str(FFMPEG), "-y", "-v", "error", "-i", str(joined)]
    for path, _ in voices:
        cmd += ["-i", str(path)]
    if has_music:
        cmd += ["-i", str(music)]
    parts = []
    for k, (_, t) in enumerate(voices, 1):
        ms_ = int(t * 1000)
        parts.append(f"[{k}:a]aresample=48000,aformat=channel_layouts=stereo,adelay={ms_}|{ms_},volume=1.8[n{k}]")
    keys = "[key][key2]" if has_music else "[key]"
    parts.append("".join(f"[n{k}]" for k in range(1, len(voices) + 1))
                 + f"amix=inputs={len(voices)}:normalize=0:duration=longest,apad,atrim=0:{total:.3f},"
                 + f"asplit={3 if has_music else 2}[nar]{keys}")
    parts.append("[0:a][key]sidechaincompress=threshold=0.03:ratio=6:attack=15:release=400[duck]")
    if has_music:
        mi = len(voices) + 1
        parts.append(f"[{mi}:a]aresample=48000,aformat=channel_layouts=stereo,volume={music_vol:.2f},apad,"
                     f"atrim=0:{total:.3f},afade=t=out:st={max(0.0, total - 2.0):.2f}:d=2[mus]")
        parts.append("[mus][key2]sidechaincompress=threshold=0.03:ratio=4:attack=30:release=600[mduck]")
        parts.append(f"[duck][nar][mduck]amix=inputs=3:normalize=0:duration=first,{LIMITER}[a]")
    else:
        parts.append(f"[duck][nar]amix=inputs=2:normalize=0:duration=first,{LIMITER}[a]")
    cmd += ["-filter_complex", ";".join(parts), "-map", "0:v", "-map", "[a]", "-c:v", "copy",
            "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", str(out)]
    subprocess.run(cmd, check=True)


def concat(files, tmp):
    """Склейка кусков одного формата без перекодирования → tmp/joined.mp4."""
    lst = tmp / "list.txt"
    lst.write_text("".join(f"file '{f.as_posix()}'\n" for f in files), encoding="utf-8")
    joined = tmp / "joined.mp4"
    subprocess.run([str(FFMPEG), "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", str(lst),
                    "-c", "copy", str(joined)], check=True)
    return joined


def main(take, take_show=None):
    take_show = take_show or take
    mb, _ = marks(take, "build")
    ms, _ = marks(take_show, "show")
    build = VID / "raw" / f"{take}_build.avi"
    show = VID / "raw" / f"{take_show}_show.avi"
    tmp = VID / "tmp"
    tmp.mkdir(exist_ok=True)
    B, S = 15, 30
    # (файл-источник, к/с, от, до, параметры, [(голос, сек от начала куска)])
    plan = [
        # 1. Пустая долина у Мурграда — заставка (первый кадр стоит, потом жизнь).
        (build, B, mb["стройка"] - 40, mb["стройка"],
         {"title": ("Горнолыжный курорт", "Мур-Глитч · два котика строят по сети"), "hold": 3.5, "game_vol": 0.0},
         [("n01_intro", 0.6)]),
        # 2. Стройка — таймлапс ×6.
        (build, B, mb["стройка"], mb["стройка готова"], {"speed": 6.0, "label": "ускорено ×6"},
         [("n02_dig", 0.8), ("n03_slope", 8.4), ("n04_lift", 21.6)]),
        # 3. Готовый курорт, общий план.
        (build, B, mb["стройка готова"], mb["стройка готова"] + 60, {"game_vol": 0.0}, []),
        # 4. Прокат у входа.
        (show, S, ms["прокат"] - 20, ms["гондола вверх"] + 30, {"game_vol": 0.7}, [("n05_rent", 0.2)]),
        # 5. Гондола наверх — ускорено ×3.
        (show, S, ms["гондола вверх"] + 30, ms["рычаг"], {"speed": 3.0, "label": "ускорено ×3"}, [("n06_up", 1.5)]),
        # 6. Рычаг и заезд Кира на санках.
        (show, S, ms["рычаг"], ms["табло после Кира"] + 75, {"game_vol": 0.8},
         [("n07_lever", 0.1), ("n08_kira", 4.5)]),
        # 7. Тим на лыжах — рекорд.
        (show, S, ms["Тим едет"], ms["рекорд Тима"] + 150, {"game_vol": 0.8}, [("n09_tim", 0.6)]),
        # 8. Кир снова: прокат и гондола — ускорено ×3.
        (show, S, ms["Кир снова"], ms["Кир летит"], {"speed": 3.0, "label": "ускорено ×3"}, [("n10_back", 0.6)]),
        # 9. Сноуборд, элитры, фейерверк.
        (show, S, ms["Кир летит"], ms["финал"], {"game_vol": 0.8}, [("n11_fly", 0.4)]),
        # 10. Финал: общий план, гондола ходит сама.
        (show, S, ms["финал"], ms["конец"], {"game_vol": 0.7, "fade_out": 1.5}, [("n12_outro", 0.8)]),
    ]
    at = 0.0
    voices = []
    files = []
    for i, (src, fps, a, b, kw, vs) in enumerate(plan, 1):
        out = tmp / f"{i:02d}.mp4"
        d = segment(out, src, fps, a, b, **kw)
        voices += [(name, at + off) for name, off in vs]
        files.append(out)
        at += d
    joined = concat(files, tmp)
    out = VID / "ski_resort.mp4"
    mix(joined, [(voice(name), t) for name, t in voices], VID / "voice" / "music.wav", at, out)
    vertical(out, VID / "ski_resort_vertical.mp4")
    print(VID / "ski_resort.mp4", round(at, 1), "с")
    for name, t in voices:
        print(f"  {t:6.1f} с  {name}")


def vertical(src, out, title="Горнолыжный курорт котиков", sub="Мур-Глитч · строим вдвоём по сети"):
    """Телефон, 1080×1920: кадр по центру на размытом увеличенном фоне, заголовок сверху."""
    title = _text(title, 64, "white", "h*0.14")
    sub = _text(sub, 40, "0xFFD86E", "h*0.14+90")
    vf = ("[0:v]split[a][b];[a]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,"
          "boxblur=24:2,eq=brightness=-0.10[bg];[b]scale=1080:-2:flags=neighbor[fg];"
          f"[bg][fg]overlay=(W-w)/2:(H-h)/2,{title},{sub}[v]")
    subprocess.run([str(FFMPEG), "-y", "-v", "error", "-i", str(src), "-filter_complex", vf, "-map", "[v]",
                    "-map", "0:a", "-c:v", "libx264", "-preset", "veryfast", "-crf", "21", "-pix_fmt", "yuv420p",
                    "-c:a", "copy", "-movflags", "+faststart", str(out)], check=True)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "take7", sys.argv[2] if len(sys.argv) > 2 else None)
