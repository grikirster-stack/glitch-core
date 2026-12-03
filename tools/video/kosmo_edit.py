"""Монтаж ролика «24 часа на Космосклоне» из записи kosmo_director.py.

    python tools/video/kosmo_edit.py k1

Влог «один день на курорте»: сцены идут как сняты, в начале каждой — метка влога
(«● REC 08:00 · ПРИЕХАЛИ!»), ожидание гондолы и дорога к прокату — быстрее. Музыка:
день — voice/fly.wav, отбой — voice/night.wav; на вечеринке громче звук игры (марш
мяу-пианино и салют). Пишет kosmosklon.mp4, kosmosklon_vertical.mp4 и edit.json
(крючок, голоса и главы — для youtube_pack.py).
"""
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import coop_edit as CE  # noqa: E402
import kosmo_director as KD  # noqa: E402
import resort_edit as RE  # noqa: E402

ROOT = RE.ROOT
VID = ROOT / "videos" / "kosmosklon"
FPS = 30
TITLE = ("24 часа на Космосклоне", "влог с горнолыжного курорта · Мур-Глитч")
HOLD = 2.5
ENC = ["-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", *RE.COLOR_TAGS, "-r", str(FPS)]
AENC = ["-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2"]
SCENES = ["старт", "спуск", "гондола", "трамплины", "обед", "гонка", "вечеринка", "отбой", "конец"]
GAME_VOL = {"вечеринка": 1.25, "гонка": 0.9}


def load(take):
    d = json.loads((VID / "raw" / f"{take}_marks.json").read_text(encoding="utf-8"))
    return {m[0]: int(m[1]) for m in d["marks"]}, [(k, int(f)) for k, f in d["vo"]], d


def vlog_card(text, until=3.6):
    """Метка влога сверху слева: красная точка REC, время и что сейчас."""
    en = f":enable='lt(t,{until})'"
    font = RE.FONT
    text = text.replace(":", "\\:")   # двоеточие в drawtext — разделитель опций
    return (f"drawbox=x=22:y=20:w=24:h=24:color=0xE8483A@0.95:t=fill{en},"
            f"drawtext=fontfile='{font}':text='REC':fontsize=22:fontcolor=white:borderw=2:bordercolor=0x1B2330:"
            f"x=54:y=21{en},"
            f"drawtext=fontfile='{font}':text='{text}':fontsize=40:fontcolor=0xFFE27A:borderw=4:bordercolor=0x1B2330:"
            f"x=24:y=56{en}")


def segment(out, src, a, b, card=None, speed=1.0, game_vol=0.8, title=None, hold=0.0, label=None, fade_out=0.0):
    """Кусок записи [a, b] (кадры) → out, с меткой влога в начале (card)."""
    t0, t1 = a / FPS, b / FPS
    dur = (t1 - t0) / speed + hold
    vf = f"[0:v]setpts=(PTS-STARTPTS)/{speed},fps=30,scale=1280:720:flags=neighbor{RE.TV709}"
    if hold > 0:
        vf += f",tpad=start_mode=clone:start_duration={hold:.2f}"
    if title:
        until = hold + 0.4   # заголовок уходит до первого облачка
        vf += "," + RE._text(title[0], 56, "white", "h*0.28", until) + "," + RE._text(title[1], 30, "0xFFD86E",
                                                                                 "h*0.28+74", until)
    if card:
        vf += "," + vlog_card(card, until=hold + 3.6)
    if label:
        vf += (f",drawtext=fontfile='{RE.FONT}':text='{label}':fontsize=26:fontcolor=white:borderw=3:"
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
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-ss", f"{t0:.3f}", "-to", f"{t1:.3f}", "-i", str(src),
                    "-filter_complex", vf + ";" + af, "-map", "[v]", "-map", "[a]", "-t", f"{dur:.3f}"] + ENC + AENC
                   + [str(out)], check=True)
    return dur


def plan(m, vo):
    """Куски: (от, до, параметры). Ожидания (посадка в гондолу) — ×2, остальное как снято."""
    v = dict(vo)
    out = []
    for i, sc in enumerate(SCENES[:-1]):
        a, b = m[sc], m[SCENES[i + 1]]
        kw = {"card": KD.VLOG.get(sc), "game_vol": GAME_VOL.get(sc, 0.75)}
        if sc == "старт":
            out.append((a - 4, b, {**kw, "title": TITLE, "hold": HOLD}))
        elif sc == "гондола" and "c01" in v and "c02" in v:
            # Посадка: от конца «Ты в свою, я в свою» до первого вида из кабины — ×2.
            c01_end = v["c01"] + int((KD.vdur("c01") + 0.2) * FPS)
            c02 = v["c02"] - 20
            out.append((a, c01_end, kw))
            if c02 - c01_end > 30:
                out.append((c01_end, c02, {"speed": 2.0, "label": "×2"}))
            out.append((max(c01_end, c02), b, {"game_vol": kw["game_vol"]}))
        elif sc == "отбой":
            out.append((a, b, {**kw, "fade_out": 2.0}))
        else:
            out.append((a, b, kw))
    return out


def music(total, night, out):
    old = CE.VID
    CE.VID = VID
    try:
        return CE.music(total, night, out)
    finally:
        CE.VID = old


def main(take):
    m, vo, d = load(take)
    src = VID / "raw" / f"{take}.avi"
    tmp = VID / "tmp"
    tmp.mkdir(exist_ok=True)
    at = 0.0
    files, starts, seg_at = [], {}, {}
    for i, (a, b, kw) in enumerate(plan(m, vo), 1):
        out = tmp / f"{i:02d}.mp4"
        dur = segment(out, src, a, b, **kw)
        hold = float(kw.get("hold", 0.0))
        speed = float(kw.get("speed", 1.0))
        seg_at.setdefault(a, at)
        for key, fr in vo:
            if a <= fr < b and key not in starts and speed == 1.0:
                starts[key] = at + hold + (fr - a) / FPS
        files.append(out)
        at += dur
    order = sorted(starts.items(), key=lambda kv: kv[1])
    end = 0.0
    voices, cues = [], []
    for key, t in order:
        t = max(t, end + 0.25)
        path = VID / "voice" / f"{key}.mp3"
        voices.append((path, t))
        cues.append([key, round(t, 2), KD.LINES[key]])
        end = t + CE.RE_dur(path)
    joined = RE.concat(files, tmp)
    clean = tmp / "joined_clean.mp4"
    subprocess.run([str(RE.FFMPEG), "-y", "-v", "error", "-i", str(joined)] + ENC + AENC + [str(clean)], check=True)
    clean.replace(joined)
    night = (seg_at.get(m["отбой"], at - 20.0) - 1.0, at + 5.0)
    mus = music(at, night, tmp / "music.wav")
    out = VID / "kosmosklon.mp4"
    RE.mix(joined, voices, mus, at, out, music_vol=0.2)
    RE.vertical(out, VID / "kosmosklon_vertical.mp4", TITLE[0], TITLE[1])
    t_of = lambda key, dflt: round(starts.get(key, dflt), 1)
    names = {"старт": "08:00 Приехали! Прокат: санки, лыжи или сноуборд", "спуск": "09:00 Первый спуск: где тормоза?!",
             "гондола": "10:00 Канатка: вдвоём в гондоле", "трамплины": "11:00 Парк «Четыре трамплина»",
             "обед": "13:00 Обед у светящейся маски", "гонка": "15:00 Гонка до лавовых пещер",
             "вечеринка": "19:00 Вечеринка: марш мяу-пианино и салют", "отбой": "21:00 Отбой"}
    edit = {
        "hook": [round(max(0.0, t_of("b02", 30) - 0.4), 2), round(t_of("b02", 30) + 3.4, 2)],
        "voices": cues,
        "chapters": [[0.0 if sc == "старт" else round(seg_at[m[sc]], 1), names[sc]] for sc in SCENES[:-1]],
        "log": d.get("log", []),
    }
    (VID / "edit.json").write_text(json.dumps(edit, ensure_ascii=False, indent=1, default=str), encoding="utf-8")
    print(out, round(at, 1), "с")
    for key, t, _ in cues:
        print(f"  {t:6.1f} с  {key}")
    print("главы:", edit["chapters"])


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "k1")
