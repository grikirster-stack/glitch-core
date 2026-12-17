"""Пакет для YouTube по правилам канала KirBorgG — научно-популярные серии (физика, информатика).

    python3 tools/video/physics_pack.py t09

Собирает в videos/<серия>/<ролик>/youtube/ (серия — поле SERIES у класса ролика, по умолчанию physics):
  <серия>_youtube.mp4 — крючок → заставка канала → ролик → концовка (1280×720);
  <серия>_shorts.mp4  — крючок → ролик → концовка, кроп во весь вертикальный кадр (1080×1920);
  thumb_a.jpg, thumb_b.jpg, thumb_shorts.jpg, <серия>.ru.srt, timeline.json, youtube.md.
Крючок, заставка, концовка, субтитры и превью — функции youtube_pack.py и yt_art.py; здесь только
настройки серии (PACK в physics_episodes.py) и вертикальная сборка без уменьшения кадра.
Перед запуском: physics_edit.py <серия> <дубль> и physics_edit.py <серия> --portrait.

В конце оба ролика открываются заново и проверяются прибором (verify_export.py): кодек и диапазон
яркости, размер и частота кадров, звук, громкость и истинный пик, чёрные экраны и стоп-кадры.
Итог — в консоли и в youtube.md; провал — код выхода 1 (файлы остаются для разбора).
"""
import json
import os
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import physics_cards as CARDS  # noqa: E402
import physics_episodes as EP  # noqa: E402
import physics_tts as TTS  # noqa: E402
import verify_export as VE  # noqa: E402
import youtube_pack as YP  # noqa: E402
import yt_art as YA  # noqa: E402

from PIL import Image  # noqa: E402

ROOT = ENV.ROOT
YP.FF, YP.FFPROBE = str(ENV.FFMPEG), str(ENV.FFPROBE)
# Прибор ищет ffmpeg по переменным окружения — тот же, что нашёл physics_env.
os.environ.setdefault("FFMPEG", str(ENV.FFMPEG))
os.environ.setdefault("FFPROBE", str(ENV.FFPROBE))
# Размер и частота кадров готовых роликов: основной и Shorts.
MAIN_SIZE, SHORTS_SIZE, FPS = "1280x720", "1080x1920", 30
if not Path(YA.FONT_BLACK).is_file():
    YA.FONT_BLACK, YA.FONT_BOLD = str(ENV.FONT_BLACK), str(ENV.FONT_BOLD)
_OUTRO_CARD = YA.outro_card


def frame(video, t, out_png):
    subprocess.run([YP.FF, "-y", "-v", "error", "-ss", f"{t:.3f}", "-i", str(video), "-frames:v", "1", str(out_png)],
                   check=True)
    return Image.open(out_png).convert("RGB")


def still_at(p, edit, key, shift):
    """Секунда склейки для кадра превью. PACK[key + "_at"] = (метка, секунд после неё) — когда нужен точный миг
    опыта, а дубли идут с разной скоростью; иначе сдвиг от начала крючка: PACK[key + "_shift"] или shift."""
    mark = p.get(key + "_at")
    if mark:
        return edit["marks"][mark[0]] + mark[1]
    return edit["hook"][0] + p.get(key + "_shift", shift)


def build(cfg, vid, tmp, main_mp4, size, intro=True):
    """Крючок → (заставка) → ролик → концовка нужного размера. Возвращает части и их длины."""
    YP.W, YP.H = size
    YA.outro_card = lambda bg, title, big, out, **kw: _OUTRO_CARD(bg, title, big, out, size=size)
    tmp.mkdir(parents=True, exist_ok=True)
    hook, dh = YP.build_hook(cfg, vid, tmp)
    parts, di = [hook], 0.0
    if intro and YP.INTRO.exists():
        intro_mp4, di = YP.build_intro(tmp)
        parts.append(intro_mp4)
    outro, do = YP.build_outro(cfg, vid, tmp, main_mp4)
    parts += [main_mp4, outro]
    return parts, dh, di, do


def checked_md(checks):
    """Строки памятки о проверке файлов прибором (verify_export): итог и замечания по каждому ролику."""
    rows = []
    for result in checks:
        name = Path(result["file"]).name
        facts = result["facts"]
        loud = ""
        if facts.get("lufs") is not None:
            loud = f", громкость {facts['lufs']:.1f} LUFS, истинный пик {facts.get('true_peak', 0.0):+.1f} dBTP"
        verdict = "провалов нет" if not result["fails"] else "ПРОВАЛ: " + "; ".join(result["fails"])
        rows.append(f"- `{name}` — {facts.get('size', '?')}, {facts.get('fps', '?')} к/с{loud}: {verdict}.")
        rows += [f"  - посмотреть: {note}" for note in result["notes"]]
    return "\n".join(rows)


def youtube_md(ep, key, yt, tl, dm, shorts_len, checks=()):
    p = ep.PACK
    series = ENV.SERIES[ENV.series(key)]      # плейлист по умолчанию и обещание в конце описания
    title = p["yt_title"]
    mmss = lambda s: "%d:%02d" % (int(s) // 60, int(s) % 60)  # noqa: E731
    chapters = "\n".join(f"{t} {name}" for t, name in tl["chapters"])
    about = "\n\n".join(p["yt_about"])
    remember = "\n".join(f"• {line}" for line in p["yt_remember"])
    md = f"""# YouTube: {title}

Готовые файлы (папка `{yt}`):

| Что | Файл |
|---|---|
| Видео для YouTube (1280×720, {mmss(tl['total'])}) | `{yt / (key + '_youtube.mp4')}` |
| Shorts (1080×1920, {mmss(shorts_len)}, кроп во весь кадр, окно едет за говорящим) | `{yt / (key + '_shorts.mp4')}` |
| Превью A (основное) | `{yt / 'thumb_a.jpg'}` |
| Превью B (для «Проверки и сравнения») | `{yt / 'thumb_b.jpg'}` |
| Обложка Shorts | `{yt / 'thumb_shorts.jpg'}` |
| Субтитры (русский, только для основного видео) | `{yt / (key + '.ru.srt')}` |

Структура: крючок 0:00–{mmss(tl['hook'])} («{p['hook_say']}») → заставка KirBorgG → ролик →
концовка {mmss(tl['outro_at'])}–{mmss(tl['total'])} (лайк и подписка — под конечную заставку).

## Основные сведения

**Название** ({len(title)} из 100):

```
{title}
```

Запасные варианты:
""" + "\n".join(f"- {alt}" for alt in p["yt_alt"]) + f"""

**Описание** (скопировать целиком):

```
{about}

Это наша игра «Мур-Глитч» — 2D-песочница про котиков, свет и стройку. Её делаем вместе с детьми: многие герои нарисованы ребёнком, а вся графика и звук написаны кодом. Игра бесплатная, с открытым кодом, играть можно вдвоём и вчетвером по сети.

🎮 Скачать игру (Windows, Linux, Android): https://github.com/grikirster-stack/glitch-core/releases/latest
💻 Исходный код: https://github.com/grikirster-stack/glitch-core

⏱ Главы
{chapters}

Что запомнить:
{remember}

{p["yt_home"]}

Понравилось? Ставь лайк 👍 и подписывайся на KirBorgG 🔔 — {series["next"]}

Голоса героев и рассказчицы — синтез речи, музыка сгенерирована кодом прямо в проекте игры.

{p['yt_hash']}
```

**Значок видео:** `thumb_a.jpg`. В «Проверке и сравнении» (Test & Compare) добавить `thumb_b.jpg`.

**Плейлист:** «{p.get("yt_playlist", series["playlist"])}» (серию можно добавить и в «Мур-Глитч — игра про котиков»).

**Аудитория:** рекомендация — «Да, это видео для детей», как у прошлых научно-популярных роликов канала.

**Ограничение по возрасту:** нет.

## Другие параметры

- **Платная реклама:** нет.
- **Изменённый или синтетический контент:** «Нет». Голоса — синтез речи, в кадре мультяшные котики; об этом сказано в описании.
- **Автоматические главы:** выключить — главы уже в описании.
- **Субтитры:** загрузить `{key}.ru.srt`, язык видео — русский.
- **Теги** (скопировать):

```
{", ".join(p["yt_tags"])}
```

## Shorts

- Файл `{key}_shorts.mp4` ({mmss(shorts_len)}): кроп во всю высоту кадра, окно едет за говорящим; вставки нарисованы вертикальными.
- Название: `{p["yt_shorts"]} #shorts`
- Обложка — кадр из последних 0,6 с ролика (`thumb_shorts.jpg`).
- В описании — ссылка на полное видео.

## Проверить перед публикацией

Прибор (`tools/video/verify_export.py`) открыл готовые файлы заново:

{checked_md(checks) if checks else "- файлы прибором не проверялись"}

- [ ] Просмотреть оба файла целиком со звуком: голоса, музыка и звук вставок при сборке не прослушивались, проверены только уровни.
- [ ] Название, описание, превью и теги не содержат слов «урок», «класс», «учебник», «школа».
- [ ] Главы начинаются с 0:00 и идут не чаще чем раз в 10 секунд.
"""
    (yt / "youtube.md").write_text(md, encoding="utf-8")


def main(key):
    ep = EP.EPISODES[key]
    p = ep.PACK
    vid = ENV.video_dir(key)
    yt = vid / "youtube"
    yt.mkdir(parents=True, exist_ok=True)
    lines = {"yt_hook": {"voice": "kir", "text": p["hook_say"]}, "yt_outro": {"voice": "narrator", "text": p["outro_say"]}}
    (vid / "voice" / "lines_pack.json").write_text(json.dumps(lines, ensure_ascii=False, indent=1), encoding="utf-8")
    TTS.main(vid / "voice", vid / "voice" / "lines_pack.json")
    base = {"name": key, "music": "voice/music.wav", "music_from": 20.0, "hook_text": p["hook_text"],
            "outro_title": p["outro_title"], "outro_big": p["outro_big"], "cats": p["cats"]}

    # 1. Shorts: кроп во весь вертикальный кадр (без заставки: она горизонтальная).
    edit_p = json.loads((vid / "edit_portrait.json").read_text(encoding="utf-8"))
    cfg_p = {**base, "game": "tmp_portrait/joined.mp4", "hook": edit_p["hook"], "hook_crop": p["hook_crop_portrait"]}
    # Подпись вертикального крючка обычно стоит над листингом. Когда там главное в кадре (блок-схема),
    # ей дают свою высоту: PACK["hook_text_y_portrait"].
    if "hook_text_y_portrait" in p:
        cfg_p["hook_text_y"] = p["hook_text_y_portrait"]
    main_p = vid / f"{key}_portrait.mp4"
    parts, _, _, _ = build(cfg_p, vid, yt / "tmp_portrait", main_p, (1080, 1920), intro=False)
    body = yt / "tmp_portrait" / "shorts_body.mp4"
    YP.concat(parts, body)
    # Обложка Shorts — кадр превью A; свой миг для неё — PACK["thumb_shorts_at"], своя высота заголовка —
    # PACK["thumbs"]["lines_y_shorts"].
    cover = "thumb_shorts" if "thumb_shorts_at" in p else "thumb_a"
    still = frame(vid / "tmp_portrait" / "joined.mp4", still_at(p, edit_p, cover, 2.6),
                  yt / "tmp_portrait" / "thumb_src.png")
    cats_p = [(p["cats"][0], 0.24, 0.20, False), (p["cats"][1], 0.76, 0.20, False)] if p.get("shorts_cats", True) else []
    # Строки обложки — как у превью A; свои — PACK["thumbs"]["shorts"] (когда у превью A одна длинная строка).
    YA.thumbnail(still, (p["thumb_portrait"][0], p["thumb_portrait"][1]), p["thumb_portrait"][2],
                 p["thumbs"].get("shorts", p["thumbs"]["a"]),
                 str(yt / "thumb_shorts.jpg"), cats=cats_p, sticker_text=p["thumbs"]["sticker"],
                 sticker_at=p["thumbs"].get("sticker_shorts", (0.5, 0.72)), size=(1080, 1920),
                 lines_y=p["thumbs"].get("lines_y_shorts", 0.16), line_size=150)
    shorts = yt / f"{key}_shorts.mp4"
    subprocess.run([YP.FF, "-y", "-v", "error", "-i", str(body), "-loop", "1", "-t", "0.6", "-i", str(yt / "thumb_shorts.jpg"),
                    "-f", "lavfi", "-t", "0.6", "-i", "anullsrc=r=48000:cl=stereo", "-filter_complex",
                    "[0:v]fps=30,setsar=1,format=yuv420p[v0];[1:v]scale=1080:1920,fps=30,setsar=1,format=yuv420p[v1];"
                    "[0:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo[a0];"
                    "[2:a]aformat=sample_fmts=fltp:channel_layouts=stereo[a1];[v0][a0][v1][a1]concat=n=2:v=1:a=1[v][a]",
                    "-map", "[v]", "-map", "[a]", "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt",
                    "yuv420p", *YP.ACODEC, "-movflags", "+faststart", str(shorts)], check=True)
    shorts_len = YP.duration(shorts)

    # 2. Основное видео: крючок → заставка канала → ролик → концовка.
    edit = json.loads((vid / "edit.json").read_text(encoding="utf-8"))
    cfg = {**base, "game": "tmp/joined.mp4", "hook": edit["hook"], "hook_crop": p["hook_crop"]}
    # У широкого крючка может быть своя подпись и её высота: две крупные строки закрывают табло у верха кадра.
    if "hook_text_wide" in p:
        cfg["hook_text"] = p["hook_text_wide"]
    if "hook_text_y" in p:
        cfg["hook_text_y"] = p["hook_text_y"]
    main_mp4 = vid / f"{key}.mp4"
    parts, dh, di, do = build(cfg, vid, yt / "tmp", main_mp4, (1280, 720))
    final = yt / f"{key}_youtube.mp4"
    YP.concat(parts, final)
    dm, t0 = YP.duration(main_mp4), dh + di
    cues = [(0.25, YP.duration(vid / "voice" / "yt_hook.mp3"), p["hook_say"])]
    cues += [(t0 + t, YP.duration(vid / "voice" / f"{name}.mp3"), text) for name, t, text in edit["voices"]]
    cues.append((t0 + dm + 0.45, YP.duration(vid / "voice" / "yt_outro.mp3"), p["outro_say"]))
    YP.srt(cues, yt / f"{key}.ru.srt")
    chapters = [[0.0, "Самый интересный момент и заставка"]] + [[t0 + t, name] for t, name in edit["chapters"]]
    tl = {"hook": dh, "intro": di, "main": dm, "outro": do, "total": YP.duration(final), "main_at": t0,
          "outro_at": t0 + dm, "chapters": YP.chapter_marks(chapters), "shorts": shorts_len}
    (yt / "timeline.json").write_text(json.dumps(tl, ensure_ascii=False, indent=1), encoding="utf-8")

    # 3. Превью: A — кадр опыта, B — кадр вставки «космос».
    still = frame(vid / "tmp" / "joined.mp4", still_at(p, edit, "thumb_a", 2.6), yt / "tmp" / "thumb_src.png")
    # Обычно в обоих превью — те же два котика. thumb_a_cats и thumb_b_cats — свой набор: (слева, справа),
    # None — места не занимать; так кадру оставляют край, где в игре стоит герой.
    cats_a = [(name, x, 0.62, False) for name, x in zip(p.get("thumb_a_cats", p["cats"]), (0.10, 0.90)) if name]
    cats_b = [(name, x, 0.62, False) for name, x in zip(p.get("thumb_b_cats", p["cats"]), (0.10, 0.90)) if name]
    ax, ay, za = p.get("thumb_a_crop", (p["hook_crop"][0], p["hook_crop"][1], 1.5))        # свой кадр для A
    # Заголовок превью обычно у верха кадра; когда там главное (прибор, табло), его опускают: lines_y_a, lines_y_b.
    YA.thumbnail(still, (ax, ay), za, p["thumbs"]["a"], str(yt / "thumb_a.jpg"), cats=cats_a,
                 sticker_text=p["thumbs"]["sticker"], sticker_at=p["thumbs"].get("sticker_a", (0.79, 0.60)),
                 lines_y=p["thumbs"].get("lines_y_a", 0.17))
    CARDS.set_size(1280, 720)
    if "thumb_b_card" in p:                                   # превью B — кадр motion-вставки
        kind, at, seconds, params = p["thumb_b_card"]
        card = CARDS.FRAMES[kind](at, seconds, **params).convert("RGB")
        YA.thumbnail(card, (640, 360), 1.0, p["thumbs"]["b"], str(yt / "thumb_b.jpg"), cats=cats_b,
                     sticker_text=p["thumbs"]["sticker"], sticker_at=p["thumbs"].get("sticker_b", (0.36, 0.66)))
    else:                                                     # или другой момент опыта
        other = frame(vid / "tmp" / "joined.mp4", still_at(p, edit, "thumb_b", 0.5), yt / "tmp" / "thumb_b_src.png")
        cx, cy, zb = p.get("thumb_b_crop", (p["hook_crop"][0], p["hook_crop"][1], 1.9))   # свой кадр для B
        YA.thumbnail(other, (cx, cy), zb, p["thumbs"]["b"], str(yt / "thumb_b.jpg"), cats=cats_b,
                     sticker_text=p["thumbs"]["sticker"], sticker_at=p["thumbs"].get("sticker_b", (0.79, 0.60)),
                     lines_y=p["thumbs"].get("lines_y_b", 0.17))
    # 4. Готовые файлы — прибором: то, что вышло, а не то, что задумано (аудит 2026-12, § 7).
    checks = [VE.verify(final, MAIN_SIZE, FPS), VE.verify(shorts, SHORTS_SIZE, FPS)]
    for result in checks:
        VE.report(result)
    youtube_md(ep, key, yt, tl, dm, shorts_len, checks)
    print(json.dumps(tl, ensure_ascii=False, indent=1))
    if any(result["fails"] for result in checks):
        sys.exit(1)


if __name__ == "__main__":
    main(sys.argv[1])
