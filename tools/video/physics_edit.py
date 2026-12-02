"""Монтаж серии «Физика с котиками Мурры» из записи physics_director.py.

    python3 tools/video/physics_edit.py t09 a1              # 1280×720 → t09.mp4, edit.json
    python3 tools/video/physics_edit.py t09 --portrait      # 1080×1920 → t09_portrait.mp4, edit_portrait.json

Берёт videos/physics/<серия>/raw/<дубль>.avi (30 к/с) и метки (<дубль>_marks.json): кадры сцен и
начала реплик. Куски — по плану серии (CUT в physics_episodes.py): разговоры в реальном времени,
стройка и ожидание — ускорены. Поверх — motion-вставки (physics_cards.py), голос по кадрам начала
реплик, музыка — resort_music. Вертикальный ролик — кроп того же дубля во всю высоту кадра
(не уменьшенный кадр на размытом фоне): окно едет за говорящим (PAN серии), вставки рисуются
сразу вертикальными. В Shorts видно детали.
"""
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402  (подменяет пути ffmpeg и шрифт)
import physics_cards as CARDS  # noqa: E402
import physics_episodes as EP  # noqa: E402
import resort_edit as RE  # noqa: E402
import resort_music as RM  # noqa: E402

ROOT = ENV.ROOT
FPS = 30


def segment(out, src, a, b, size, speed=1.0, game_vol=0.8, label=None, hold=0.0, fade_out=0.0):
    """Кусок [a, b] (кадры записи) → out нужного размера; speed > 1 — без звука игры;
    hold — заморозить первый кадр. Возвращает длину, с."""
    w, h = size
    t0, t1 = a / FPS, b / FPS
    dur = (t1 - t0) / speed + hold
    vf = f"[0:v]setpts=(PTS-STARTPTS)/{speed},fps={FPS},scale={w}:{h}:flags=neighbor"
    if hold > 0:
        vf += f",tpad=start_mode=clone:start_duration={hold:.2f}"
    if label:
        vf += (f",drawtext=fontfile='{RE.FONT}':text='{label}':fontsize={40 if h > w else 26}:fontcolor=white:"
               f"borderw=3:bordercolor=0x1B2330:x=w-text_w-24:y=h-text_h-{120 if h > w else 20}")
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
    subprocess.run([str(ENV.FFMPEG), "-y", "-v", "error", "-ss", f"{t0:.3f}", "-to", f"{t1:.3f}", "-i", str(src),
                    "-filter_complex", vf + ";" + af, "-map", "[v]", "-map", "[a]", "-t", f"{dur:.3f}",
                    "-c:v", "libx264", "-preset", "veryfast", "-crf", "19", "-pix_fmt", "yuv420p",
                    "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", str(out)], check=True)
    return dur


def cards(ep, tmp, joined, voice_at):
    """Motion-вставки поверх склейки: кадры physics_cards → overlay с плавным входом и выходом.
    Возвращает новую склейку и звук вставок [(файл, секунда)]."""
    from PIL import Image
    plan = []
    for i, (kind, anchor, shift, seconds, params) in enumerate(getattr(ep, "CARDS", []), 1):
        t0 = shift if anchor == "abs" else voice_at[anchor] + shift
        params = dict(params)
        if kind == "title":
            params.update(big=ep.TITLE_BIG, sub=ep.TITLE[1])
        if kind == "summary":
            still = tmp / f"card{i}_bg.png"
            subprocess.run([str(ENV.FFMPEG), "-y", "-v", "error", "-ss", f"{t0:.3f}", "-i", str(joined),
                            "-frames:v", "1", str(still)], check=True)
            params["bg"] = Image.open(still)
        folder = tmp / f"card{i}_{kind}"
        CARDS.render(kind, folder, seconds, **params)
        plan.append((folder, t0, seconds))
    if not plan:
        return joined, []
    cmd = [str(ENV.FFMPEG), "-y", "-v", "error", "-i", str(joined)]
    chain, last = [], "0:v"
    for k, (folder, t0, seconds) in enumerate(plan, 1):
        cmd += ["-framerate", str(FPS), "-i", str(folder / "%04d.png")]
        chain.append(f"[{k}:v]format=rgba,fade=t=in:st=0:d=0.3:alpha=1,fade=t=out:st={seconds - 0.35:.2f}:d=0.35:alpha=1,"
                     f"setpts=PTS-STARTPTS+{t0:.3f}/TB[c{k}]")
        chain.append(f"[{last}][c{k}]overlay=0:0:eof_action=pass:enable='between(t,{t0:.3f},{t0 + seconds:.3f})'[v{k}]")
        last = f"v{k}"
    out = tmp / "joined_cards.mp4"
    cmd += ["-filter_complex", ";".join(chain), "-map", f"[{last}]", "-map", "0:a", "-c:v", "libx264", "-preset",
            "veryfast", "-crf", "19", "-pix_fmt", "yuv420p", "-r", str(FPS), "-c:a", "copy", str(out)]
    subprocess.run(cmd, check=True)
    return out, [(folder / "sfx.wav", t0) for folder, t0, _ in plan]


def portrait(key):
    """Вертикаль из готового горизонтального монтажа: кроп 405×720 → 1080×1920 без сглаживания."""
    ep = EP.EPISODES[key]
    vid = ROOT / "videos" / "physics" / key
    edit = json.loads((vid / "edit.json").read_text(encoding="utf-8"))
    tmp = vid / "tmp_portrait"
    tmp.mkdir(exist_ok=True)
    when = {name: t for name, t, _ in edit["voices"]}
    when.update(edit["marks"])
    keys = sorted((when[k], x) for k, x in getattr(ep, "PAN", {}).items() if k in when)
    expr, prev = "640", 640
    for t, x in keys:                       # каждый ключ — плавный сдвиг за 0,5 с перед репликой
        if x != prev:
            expr += f"+({x - prev})*clip((t-{max(0.0, t - 0.5):.2f})/0.5,0,1)"
            prev = x
    joined = tmp / "joined.mp4"
    subprocess.run([str(ENV.FFMPEG), "-y", "-v", "error", "-i", str(vid / "tmp" / "joined.mp4"), "-vf",
                    f"crop=404:720:x='clip({expr}-202,0,876)':y=0,scale=1080:1920:flags=neighbor,setsar=1",
                    "-c:v", "libx264", "-preset", "veryfast", "-crf", "19", "-pix_fmt", "yuv420p", "-c:a", "copy",
                    str(joined)], check=True)
    CARDS.set_size(1080, 1920)
    voices = [(name, t) for name, t, _ in edit["voices"]]
    with_cards, sfx = cards(ep, tmp, joined, dict(voices))
    out = vid / f"{key}_portrait.mp4"
    RE.mix(with_cards, [(vid / "voice" / f"{name}.mp3", t) for name, t in voices] + sfx, vid / "voice" / "music.wav",
           edit["total"], out)
    (vid / "edit_portrait.json").write_text(json.dumps(edit, ensure_ascii=False, indent=1), encoding="utf-8")
    print(out, edit["total"], "с")


def main(key, take):
    ep = EP.EPISODES[key]
    vid = ROOT / "videos" / "physics" / key
    size = (1280, 720)
    suffix = ""
    CARDS.set_size(*size)
    d = json.loads((vid / "raw" / f"{take}_marks.json").read_text(encoding="utf-8"))
    m = {label: int(frame) for label, frame, *_ in d["marks"]}
    src = vid / "raw" / f"{take}.avi"
    tmp = vid / f"tmp{suffix}"
    tmp.mkdir(exist_ok=True)
    at, files, spans = 0.0, [], []
    for i, (ma, da, mb, db, kw) in enumerate(ep.CUT, 1):
        a, b = m[ma] + da, m[mb] + db
        out = tmp / f"{i:02d}.mp4"
        dur = segment(out, src, a, b, size, **kw)
        spans.append((a, b, at, kw.get("speed", 1.0), kw.get("hold", 0.0)))
        files.append(out)
        at += dur

    def when(frame):
        """Кадр записи → секунда ролика (None — кадр вырезан)."""
        for a, b, t0, speed, hold in spans:
            if a <= frame < b:
                return t0 + hold + (frame - a) / FPS / speed
        return None

    voices = []
    for name, frame in d["vo"]:
        t = when(int(frame))
        if t is None:
            print(f"[!] реплика {name} вне плана монтажа (кадр {frame})")
            continue
        voices.append((name, round(t, 2)))
    joined = RE.concat(files, tmp)
    with_cards, sfx = cards(ep, tmp, joined, dict(voices))
    music = vid / "voice" / "music.wav"
    if not music.exists():
        RM.main(str(music), at + 40.0, ep.MUSIC)
    out = vid / f"{key}{suffix}.mp4"
    RE.mix(with_cards, [(vid / "voice" / f"{name}.mp3", t) for name, t in voices] + sfx, music, at, out)
    hook_mark, hook_shift, hook_len = ep.HOOK
    h0 = when(m[hook_mark] + hook_shift)
    edit = {
        "hook": [round(h0, 2), round(h0 + hook_len / FPS, 2)],
        "voices": [[name, t, ep.LINES[name][1]] for name, t in voices],
        "chapters": [[round(when(m[label]), 1), text] for label, text in ep.CHAPTERS if when(m[label]) is not None],
        "marks": {label: round(when(frame), 2) for label, frame in m.items() if when(frame) is not None},
        "total": round(at, 2),
    }
    (vid / f"edit{suffix}.json").write_text(json.dumps(edit, ensure_ascii=False, indent=1), encoding="utf-8")
    print(out, round(at, 1), "с")


if __name__ == "__main__":
    args = [x for x in sys.argv[1:] if not x.startswith("--")]
    if "--portrait" in sys.argv:
        portrait(args[0])
    else:
        main(args[0], args[1] if len(args) > 1 else "a1")
