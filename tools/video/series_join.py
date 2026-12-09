"""Сборка длинного выпуска по теме из готовых серий «Информатики с котиками» (#615).

    python3 tools/video/series_join.py <номер выпуска> [--hook i05] [--check] [--md] [--thumbs]

Состав и название выпуска — в docs/video_informatics/episodes.json (поля release, release_title).
Серии берутся без своих крючков, заставок и концовок: videos/informatics/<серия>/<серия>.mp4.
Итог — в videos/informatics/release_<NN>/youtube/:
  release_<NN>_youtube.mp4 — крючок одной из серий → заставка канала → серии подряд, перед каждой
                             двухсекундный титр с её вопросом → одна общая концовка (1280×720);
  release_<NN>.ru.srt      — субтитры серий со сдвигом по времени;
  thumb_a.jpg, thumb_b.jpg, timeline.json, youtube.md — как у серии: название выпуска, описание с главами.
Крючок — у первой серии выпуска с оценкой «A» (настоящая механика), иначе у первой; --hook задаёт серию явно,
HOOK_FROM закрепляет её за выпуском.
Если какой-то серии выпуска нет на диске, скрипт называет её и ничего не собирает. --check только проверяет состав.
--md переписывает youtube.md готового выпуска по его timeline.json: видео, субтитры и превью остаются как были.
--thumbs перерисовывает превью готового выпуска: видео, субтитры и youtube.md остаются как были.
Перед запуском у каждой серии должен быть собран пакет (physics_pack.py): оттуда берётся готовый крючок.
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import physics_episodes as EP  # noqa: E402
import physics_pack as PP  # noqa: E402  (настраивает пути ffmpeg и шрифты пакета)
import physics_tts as TTS  # noqa: E402
import youtube_pack as YP  # noqa: E402
import yt_art as YA  # noqa: E402

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter  # noqa: E402

ROOT = ENV.ROOT
PLAN = ROOT / "docs" / "video_informatics" / "episodes.json"
SIZE = (1280, 720)
CARD_SECONDS = 2.0
OUTRO_SAY = ("Вот и весь выпуск. Ставь лайк и подписывайся на канал Кирборг — "
             "впереди новые выпуски о том, как думает компьютер!")
BANNED = ("урок", "класс", "учебник", "параграф", "школ", "экзамен")   # слова, которых нет в названии и описании
# Слова, которые не оставляем в конце первой строки титра: предлог или союз читается вместе со следующим словом.
HANGING = {"и", "а", "но", "в", "во", "на", "с", "со", "из", "к", "ко", "по", "о", "об", "у", "за", "от", "до",
           "для", "без", "не", "что", "как", "или"}
# Заголовок превью выпуска, когда название не делится на две строки близкой длины: пакет рисует короткую строку
# крупнее, а ровный разрез оставляет в конце строки предлог («…ЛОГИКА, ИЗ»).
THUMB_LINES = {3: ["ДА И НЕТ: ЛОГИКА", "ВНУТРИ КОМПЬЮТЕРА"],
               7: ["ПО ПОРЯДКУ, ЕСЛИ, ПОКА:", "ИЗ ЧЕГО СОБРАНА ПРОГРАММА"]}
# Серия, чей крючок открывает выпуск, когда первая серия с оценкой «A» — не самое яркое место выпуска.
# Выпуск 1: крючок I01 — рисованные зарубки, счётчики появляются позже; открывают выпуск лампы I02.
HOOK_FROM = {1: "i02"}
# Столько знаков YouTube оставляет названию ролика.
TITLE_LIMIT = 100
# О чём выпуск — вторая половина первой фразы описания; ключ — сезон серий выпуска до точки.
SEASON_ABOUT = {
    "Сезон 1": "котики Тим и Кир разбираются, как устроен компьютер, на лампах, рычагах и лучах.",
    "Сезон 2": "котики Тим и Кир разбираются, что такое алгоритм и как его записать, — на сундуках, досках "
               "и командах.",
    "Сезон 3": "котики Тим и Кир пишут первые программы на Паскале и смотрят, как компьютер выполняет их "
               "строка за строкой.",
}


def release_plan(number):
    """Серии выпуска по плану: (название выпуска, [записи episodes.json])."""
    plan = [item for item in json.loads(PLAN.read_text(encoding="utf-8")) if item["release"] == number]
    if not plan:
        raise SystemExit(f"В плане нет выпуска {number}")
    return plan[0]["release_title"], plan


def missing_parts(keys, hook_key):
    """Чего не хватает на диске: {серия: [файлы]}. Серия должна быть в модуле серий, смонтирована и упакована."""
    lost = {}
    for key in keys:
        if key not in EP.EPISODES:
            lost[key] = ["серия ещё не снята (нет её класса в tools/video/informatics_episodes.py)"]
            continue
        vid = ENV.video_dir(key)
        need = [vid / f"{key}.mp4", vid / "edit.json"]
        if key == hook_key:
            need += [vid / "youtube" / "tmp" / "yt_hook.mp4", vid / "voice" / "yt_hook.mp3"]
        gone = ["нет " + str(path.relative_to(ROOT)) for path in need if not path.is_file()]
        if gone:
            lost[key] = gone
    return lost


def two_lines(text, limit=26, tidy=False):
    """Название в одну или две строки близкой длины (для титра и превью).
    tidy — не оставлять предлог или союз в конце первой строки: такой разрез считается хуже на 12 знаков."""
    words = text.split()
    if len(text) <= limit or len(words) < 2:
        return [text]

    def cost(cut):
        hanging = tidy and words[cut - 1].strip("«»,:;—").lower() in HANGING
        return abs(len(" ".join(words[:cut])) - len(" ".join(words[cut:]))) + (12 if hanging else 0)

    cut = min(range(1, len(words)), key=cost)
    return [" ".join(words[:cut]), " ".join(words[cut:])]


def plural(count, one, few, many):
    """Слово при числительном: 1 история, 2 истории, 5 историй, 11 историй, 21 история."""
    if count % 10 == 1 and count % 100 != 11:
        return one
    if count % 10 in (2, 3, 4) and count % 100 not in (12, 13, 14):
        return few
    return many


def release_tags(keys):
    """Теги выпуска: теги его серий по порядку, без повторов, пока строка не длиннее 480 знаков."""
    tags = []
    for key in keys:
        for tag in EP.EPISODES[key].PACK["yt_tags"]:
            if tag not in tags and len(", ".join(tags + [tag])) <= 480:
                tags.append(tag)
    return tags


def sentence(title):
    """Название выпуска как предложение: за ним идёт следующее, поэтому без знака в конце оно получает точку."""
    return title if title[-1] in "?!.…" else title + "."


def release_title(title, number):
    """Название ролика выпуска. Длинное название выпуска вместе с «Информатика с котиками» не помещается
    в сто знаков (выпуск 7 — 101) — тогда серия названа короче."""
    for series in ("Информатика с котиками", "Информатика"):
        full = f"{sentence(title)} {series}, выпуск {number} | Мур-Глитч"
        if len(full) <= TITLE_LIMIT:
            break
    return full


def question_card(video, index, count, question, tmp):
    """Двухсекундный титр перед серией: её вопрос на размытом кадре этой же серии. Возвращает клип."""
    width, height = SIZE
    still = PP.frame(video, 4.5, tmp / f"card_{index:02d}_src.png").resize(SIZE)
    card = ImageEnhance.Brightness(still.filter(ImageFilter.GaussianBlur(9))).enhance(0.5)
    draw = ImageDraw.Draw(card)
    YA.text_outlined(draw, (width / 2, height * 0.3), f"ЧАСТЬ {index} ИЗ {count}", 46, fill=YA.YELLOW, stroke=6, shadow=4)
    lines = two_lines(question, tidy=True)
    size = min(YA.fit_size(line, width - 200, 84, stroke=10) for line in lines)
    y = height * 0.48
    for line in lines:
        box = YA.text_outlined(draw, (width / 2, y), line, size, fill=YA.WHITE, stroke=10, shadow=7)
        y = box[3] + size * 0.6
    png = tmp / f"card_{index:02d}.png"
    card.save(png)
    clip = tmp / f"card_{index:02d}.mp4"
    YP.run([YP.FF, "-y", "-v", "error", "-loop", "1", "-t", f"{CARD_SECONDS:.2f}", "-i", png,
            "-f", "lavfi", "-t", f"{CARD_SECONDS:.2f}", "-i", "anullsrc=r=48000:cl=stereo",
            "-vf", f"fps={YP.FPS},fade=t=in:st=0:d=0.25,fade=t=out:st={CARD_SECONDS - 0.25:.2f}:d=0.25,setsar=1",
            "-shortest", *YP.VCODEC, *YP.ACODEC, clip])
    return clip


def release_thumbs(number, title, keys, hook_key, yt, tmp):
    """Превью выпуска: кадры двух серий (крючка и последней) с названием выпуска. Заголовок и наклейка
    «ВЫПУСК N» стоят там же, где у серии: её пакет уже выбрал места, которые не закрывают главное в кадре
    (у I41 низ кадра занят линейкой, и наклейка внизу легла бы на её отметки). Наклейка выпуска выше
    наклейки серии, поэтому ниже 0,93 высоты кадра она не опускается: иначе её край срезается."""
    pack = EP.EPISODES[hook_key].PACK
    cats = [(pack["cats"][0], 0.10, 0.62, False), (pack["cats"][1], 0.90, 0.62, False)]
    words = THUMB_LINES.get(number) or [line.upper() for line in two_lines(title)]
    for letter, key in (("a", hook_key), ("b", keys[-1] if keys[-1] != hook_key else keys[0])):
        source = EP.EPISODES[key].PACK
        # Кадр превью серии уже выбран её пакетом; нет его — берём кадр из середины ролика.
        shot = ENV.video_dir(key) / "youtube" / "tmp" / ("thumb_src.png" if letter == "a" else "thumb_b_src.png")
        if shot.is_file():
            still = Image.open(shot).convert("RGB")
        else:
            series_mp4 = ENV.video_dir(key) / f"{key}.mp4"
            still = PP.frame(series_mp4, YP.duration(series_mp4) / 2, tmp / f"thumb_{letter}_src.png")
        crop = source.get(f"thumb_{letter}_crop", (640, 360, 1.3))
        sticker_x, sticker_y = source["thumbs"].get(f"sticker_{letter}", (0.5, 0.93))
        YA.thumbnail(still, (crop[0], crop[1]), crop[2], words, str(yt / f"thumb_{letter}.jpg"), cats=cats,
                     sticker_text=f"ВЫПУСК {number}", sticker_at=(sticker_x, min(sticker_y, 0.93)),
                     lines_y=source["thumbs"].get(f"lines_y_{letter}", 0.17), line_size=110)


def release_md(number, title, plan, yt, timeline, tags, playlist, name):
    """youtube.md выпуска: название, описание с главами, теги, плейлист."""
    mmss = lambda s: "%d:%02d" % (int(s) // 60, int(s) % 60)  # noqa: E731
    full = release_title(title, number)
    chapters = "\n".join(f"{t} {text}" for t, text in timeline["chapters"])
    questions = "\n".join(f"• {item['title']}" for item in plan)
    stories = plural(len(plan), "короткая история", "короткие истории", "коротких историй")
    about = (f"{sentence(title)} В этом выпуске — {len(plan)} {stories} из игры «Мур-Глитч»: "
             f"{SEASON_ABOUT[plan[0]['season'].split('.')[0]]}\n\n{questions}")
    parts = plural(len(plan), "серия", "серии", "серий")
    series = ENV.SERIES["informatics"]
    md = f"""# YouTube: {full}

Готовые файлы (папка `{yt}`):

| Что | Файл |
|---|---|
| Видео для YouTube (1280×720, {mmss(timeline['total'])}) | `{yt / (name + '_youtube.mp4')}` |
| Превью A (основное) | `{yt / 'thumb_a.jpg'}` |
| Превью B (для «Проверки и сравнения») | `{yt / 'thumb_b.jpg'}` |
| Субтитры (русский) | `{yt / (name + '.ru.srt')}` |

Структура: крючок 0:00–{mmss(timeline['hook'])} → заставка KirBorgG → {len(plan)} {parts} подряд, перед каждой титр
с её вопросом → концовка {mmss(timeline['outro_at'])}–{mmss(timeline['total'])} (лайк и подписка — под конечную заставку).

## Основные сведения

**Название** ({len(full)} из {TITLE_LIMIT}):

```
{full}
```

**Описание** (скопировать целиком):

```
{about}

Это наша игра «Мур-Глитч» — 2D-песочница про котиков, свет и стройку. Её делаем вместе с детьми: многие герои нарисованы ребёнком, а вся графика и звук написаны кодом. Игра бесплатная, с открытым кодом, играть можно вдвоём и вчетвером по сети.

🎮 Скачать игру (Windows, Linux, Android): https://github.com/grikirster-stack/glitch-core/releases/latest
💻 Исходный код: https://github.com/grikirster-stack/glitch-core

⏱ Главы
{chapters}

Понравилось? Ставь лайк 👍 и подписывайся на KirBorgG 🔔 — {series["next"]}

Голоса героев и рассказчицы — синтез речи, музыка сгенерирована кодом прямо в проекте игры.

#МурГлитч #информатикадлядетей
```

**Значок видео:** `thumb_a.jpg`. В «Проверке и сравнении» (Test & Compare) добавить `thumb_b.jpg`.

**Плейлист:** «{playlist}».

**Аудитория:** рекомендация — «Да, это видео для детей», как у прошлых научно-популярных роликов канала.

## Другие параметры

- **Изменённый или синтетический контент:** «Нет». Голоса — синтез речи, в кадре мультяшные котики; об этом сказано в описании.
- **Автоматические главы:** выключить — главы уже в описании.
- **Субтитры:** загрузить `{name}.ru.srt`, язык видео — русский.
- **Теги** (скопировать):

```
{", ".join(tags)}
```

## Проверить перед публикацией

- [ ] Просмотреть файл целиком со звуком: при сборке проверены только уровни.
- [ ] Главы начинаются с 0:00 и идут не чаще чем раз в 10 секунд.
"""
    public = (full + about + " ".join(tags)).lower()
    found = [word for word in BANNED if word in public]
    if found:
        raise SystemExit(f"В названии, описании или тегах выпуска есть запретные слова: {found}")
    (yt / "youtube.md").write_text(md, encoding="utf-8")


def main(argv):
    parser = argparse.ArgumentParser(description="Сборка выпуска из готовых серий")
    parser.add_argument("release", type=int)
    parser.add_argument("--hook", help="серия, чей крючок открывает выпуск")
    parser.add_argument("--check", action="store_true", help="только проверить, что все серии на месте")
    parser.add_argument("--md", action="store_true", help="только переписать youtube.md готового выпуска")
    parser.add_argument("--thumbs", action="store_true", help="только перерисовать превью готового выпуска")
    args = parser.parse_args(argv)

    title, plan = release_plan(args.release)
    keys = [item["id"].lower() for item in plan]
    hook_key = (args.hook or HOOK_FROM.get(args.release)
                or next((item["id"].lower() for item in plan if item["grade"] == "A"), keys[0]))
    if hook_key not in keys:
        raise SystemExit(f"Серии {hook_key} нет в выпуске {args.release}: {', '.join(keys)}")
    lost = missing_parts(keys, hook_key)
    if lost:
        print(f"Выпуск {args.release} «{title}» не собран: готовы не все серии.")
        for key, files in lost.items():
            print(f"  {key}: {', '.join(files)}")
        raise SystemExit(2)
    print(f"Выпуск {args.release} «{title}»: серии {', '.join(keys)}; крючок — {hook_key}")
    if args.check:
        return

    name = f"release_{args.release:02d}"
    vid = ROOT / "videos" / "informatics" / name
    yt, tmp = vid / "youtube", vid / "youtube" / "tmp"
    playlist = EP.EPISODES[hook_key].PACK.get("yt_playlist", ENV.SERIES["informatics"]["playlist"])
    if args.md:
        ready = yt / "timeline.json"
        if not ready.is_file():
            raise SystemExit(f"Выпуск {args.release} ещё не собран: нет {ready.relative_to(ROOT)}")
        release_md(args.release, title, plan, yt, json.loads(ready.read_text(encoding="utf-8")),
                   release_tags(keys), playlist, name)
        print(f"{(yt / 'youtube.md').relative_to(ROOT)} переписан")
        return
    for folder in (vid / "voice", tmp):
        folder.mkdir(parents=True, exist_ok=True)
    YP.W, YP.H = SIZE
    if args.thumbs:
        ready = yt / "timeline.json"
        if not ready.is_file():
            raise SystemExit(f"Выпуск {args.release} ещё не собран: нет {ready.relative_to(ROOT)}")
        # Крючок — тот, с которым выпуск собран: его серия даёт кадр превью A.
        built_with = args.hook or json.loads(ready.read_text(encoding="utf-8")).get("hook_from", hook_key)
        release_thumbs(args.release, title, keys, built_with, yt, tmp)
        print(f"превью выпуска {args.release} перерисованы: {(yt / 'thumb_a.jpg').relative_to(ROOT)}, "
              f"{(yt / 'thumb_b.jpg').relative_to(ROOT)}")
        return

    # Крючок — готовый, из пакета серии; заставка канала; общая концовка со своим голосом.
    hook_vid = ENV.video_dir(hook_key)
    hook = hook_vid / "youtube" / "tmp" / "yt_hook.mp4"
    parts, at = [hook], YP.duration(hook)
    cues = [(0.25, YP.duration(hook_vid / "voice" / "yt_hook.mp3"), EP.EPISODES[hook_key].PACK["hook_say"])]
    timeline = {"hook": at, "hook_from": hook_key, "series": []}
    if YP.INTRO.exists():
        intro, seconds = YP.build_intro(tmp)
        parts.append(intro)
        at += seconds
    chapters = [[0.0, "Самый интересный момент и заставка"]]

    # Серии подряд: титр с вопросом и сам ролик; субтитры — со сдвигом на начало ролика.
    for index, (key, item) in enumerate(zip(keys, plan), 1):
        series_vid = ENV.video_dir(key)
        main_mp4 = series_vid / f"{key}.mp4"
        parts.append(question_card(main_mp4, index, len(keys), item["title"], tmp))
        chapters.append([at, item["title"]])
        at += CARD_SECONDS
        edit = json.loads((series_vid / "edit.json").read_text(encoding="utf-8"))
        cues += [(at + start, YP.duration(series_vid / "voice" / f"{voice}.mp3"), text)
                 for voice, start, text in edit["voices"]]
        timeline["series"].append({"id": key, "at": round(at, 3)})
        parts.append(main_mp4)
        at += YP.duration(main_mp4)

    last_vid = ENV.video_dir(keys[-1])
    lines = {"yt_outro": {"voice": "narrator", "text": OUTRO_SAY}}
    (vid / "voice" / "lines_pack.json").write_text(json.dumps(lines, ensure_ascii=False, indent=1), encoding="utf-8")
    TTS.main(vid / "voice", vid / "voice" / "lines_pack.json")
    pack = EP.EPISODES[hook_key].PACK
    cfg = {"outro_title": "ВОТ И ВЕСЬ ВЫПУСК!", "outro_big": "ПОДПИШИСЬ!", "cats": pack["cats"], "music_from": 20.0,
           "music": str((last_vid / "voice" / "music.wav").resolve())}
    outro, outro_len = YP.build_outro(cfg, vid, tmp, last_vid / f"{keys[-1]}.mp4")
    parts.append(outro)
    cues.append((at + 0.45, YP.duration(vid / "voice" / "yt_outro.mp3"), OUTRO_SAY))

    final = yt / f"{name}_youtube.mp4"
    YP.concat(parts, final)
    YP.srt(cues, yt / f"{name}.ru.srt")
    timeline.update({"outro_at": at, "outro": outro_len, "total": YP.duration(final),
                     "chapters": YP.chapter_marks(chapters)})
    (yt / "timeline.json").write_text(json.dumps(timeline, ensure_ascii=False, indent=1), encoding="utf-8")

    release_thumbs(args.release, title, keys, hook_key, yt, tmp)
    release_md(args.release, title, plan, yt, timeline, release_tags(keys), playlist, name)
    print(json.dumps(timeline, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main(sys.argv[1:])
