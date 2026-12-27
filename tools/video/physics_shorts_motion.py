"""Монтаж шортсов «Физика с котиками Мурры»: запись, подписи и звук → готовые вертикальные ролики для YouTube Shorts.

    python3 tools/video/physics_shorts_motion.py stills lava 0.5 4.3 …   # кадры для проверки: .work/physics-shorts/stills/
    python3 tools/video/physics_shorts_motion.py make lava               # ролик, субтитры, обложка, описание, лист кадров, проверка
    python3 tools/video/physics_shorts_motion.py make all
    python3 tools/video/physics_shorts_motion.py paper all               # только обложка, описание и субтитры — без пересборки
    python3 tools/video/physics_shorts_motion.py docs all                # материалы для других агентов: docs/video_physics_shorts/<код>/
    python3 tools/video/physics_shorts_motion.py overview all            # лист обложек: videos/physics-shorts/shorts_overview.jpg

Монтаж — тот же, что у шортсов «Звёздного зёрнышка» (star_shorts_motion.py): чистый контент без заставки, логотипа
и призывов, крючок с первого кадра, одна шутка, подписи с табличкой говорящего, надписи-звуки, конец переходит
в начало; 1080×1920, 60 кадров/с. Здесь — только своё: запись (physics_shorts_director.py), реплики
(physics_shorts_lines.py), звук (physics_shorts_score.py), названия, обложки и надписи-звуки.
"""
import json
from pathlib import Path
import sys
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import physics_shorts_score as PS  # noqa: E402,F401  (первым: переводит звук шортсов на физику)
import physics_shorts_director as PD  # noqa: E402
import star3_director as D3  # noqa: E402
import star_shorts_motion as M  # noqa: E402
from physics_shorts_lines import LINES, who  # noqa: E402

# star_shorts_director при импорте настраивает star3_director на свою серию — возвращаем физику.
D3.CAST = "res://tools/video/physics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = PD.VID, PD.RAW, PD.VOICE

# Монтаж «Звёздного зёрнышка» берёт запись, голоса и папки отсюда.
M.SD = SimpleNamespace(FPS=PD.FPS, ROOT=PD.ROOT, VID=PD.VID, RAW=PD.RAW, VOICE=PD.VOICE, WORK=PD.WORK, SHORTS=PD.SHORTS)
M.LINES, M.who = LINES, who
M.DOCS = PD.ROOT / "docs" / "video_physics_shorts"
M.STILLS = PD.WORK / "stills"

# Выпуск серии, о котором ролик (физика — та же, слова — те же).
EPISODE = {
    "lava": "T15 «Лава становится камнем»",
    "swing": "T14 «Энергия не появляется и не исчезает»",
    "fluff": "E01 «Янтарь и шёрстка»",
    "garland": "E18 «Почему погасла вся ёлка»",
    "saw": "M01B «Два полюса магнита»",
    "disco": "M10 «Как из магнита добыли ток»",
}

# Ролик: название, описание, кадр обложки (секунда), фраза обложки и высота её первой строки.
M.ABOUT = {
    "lava": ("Как остудить лаву",
             "Кир дует на лаву, чтобы добраться до рыбки. У Тима способ быстрее — ведро воды. "
             "Лава снова становится камнем… а вот рыбка ещё горячая.",
             0.9, ("Подую —", "остынет?"), 520),
    "swing": ("Клубок не долетит",
              "Тим отпускает клубок от самого носа: обратно он не долетит, энергия сама не появляется. "
              "А Кир решил помочь и толкнуть.",
              7.3, ("А если", "толкнуть?"), 520),
    "fluff": ("Поделился зарядом",
              "Кир потёрся о янтарь — шёрстка встала дыбом и трещит. Тим объясняет почему. "
              "А Кир решил поделиться.",
              7.6, ("Не подходи —", "я заряжен!"), 520),
    "garland": ("Одну лампочку — себе",
                "Кир берёт с ёлки всего одну лампочку. И гаснет вся гирлянда. Почему — объясняет Тим.",
                1.0, ("Одну —", "себе"), 360),
    "saw": ("Распилил магнит пополам",
            "Кир пилит магнит, чтобы вышел отдельно красный и отдельно синий. "
            "Но у каждого куска снова два полюса. А потом они слипаются.",
            2.0, ("Распилю", "магнит!"), 520),
    "disco": ("Дискотека от магнита",
              "Кир двигает магнит в катушке — и лампочка горит. Быстрее — ярче. Тим танцует. А если остановиться?",
              5.0, ("Дискотека!",), 560),
}
M.HASHTAGS = "#МурГлитч #Shorts"

# Подписи — как записаны в репликах; заголовков, вспышек и чужих имён нет (искру в «Поделился!» видно и так).
M.PILL, M.TEXT, M.TITLE, M.FLASH = {}, {}, {}, {}
# Надпись-звук: (секунда, сколько держится, текст, x, y, кегль, наклон) — в такт шумам physics_shorts_score.py.
M.POPS = {
    "lava": [(4.3, 1.0, "ПШ-Ш-Ш!", 596, 700, 120, -6)],
    "swing": [(8.14, 1.0, "БОМ!", 760, 690, 132, 8)],
    "fluff": [(8.6, 0.9, "ЩЁЛК!", 450, 650, 120, -8)],
    "saw": [(11.32, 0.9, "ХЛОП!", 600, 700, 120, 6)],
}

# Длинные реплики — несколькими подписями подряд, каждая не длиннее двух строк: ключ → [(секунда голоса, текст)].
# Секунды — паузы и стыки слов в записи голоса (videos/physics-shorts/voice/<ключ>.wav).
SPLIT = {
    "lava_t2": [(0.0, "Лава — это"), (1.29, "расплавленный камень."), (3.23, "Остыла — снова камень.")],
    "fluff_k1": [(0.0, "Тим! Я потёрся о янтарь —"), (1.89, "и шёрстка трещит!")],
    "fluff_t1": [(0.0, "Шерстинки зарядились"), (1.5, "одинаково — и отталкиваются.")],
    "garland_t1": [(0.0, "Дорога у тока одна."), (2.07, "Разорвал в одном месте —"), (3.86, "погасло всё.")],
    "saw_k1": [(0.0, "Распилю магнит —"), (0.84, "будет отдельно красный"), (2.01, "и отдельно синий!")],
}


def split_rows():
    """Реплики из SPLIT: без своей подписи (QUIET), вместо неё — части подряд (EXTRA)."""
    quiet, extra = {}, {}
    for code in PD.SHORTS:
        _shots, said, _total = PS.script(code)
        for at, key, _actor in said:
            if key not in SPLIT:
                continue
            name, color = who(key)
            parts = SPLIT[key]
            end = at + ENV.duration(PD.VOICE / f"{key}.wav")
            quiet.setdefault(code, set()).add(key)
            for k, (start, text) in enumerate(parts):
                stop = at + parts[k + 1][0] - 0.05 if k + 1 < len(parts) else end
                extra.setdefault(code, []).append((at + start, stop, name, color, text))
    return quiet, extra


M.QUIET, M.EXTRA = split_rows()

_star_captions = M.captions


def captions(code):
    """Подписи «Звёздного зёрнышка»; первая реплика ролика — с самого первого кадра, даже если голос чуть позже."""
    rows = _star_captions(code)
    if rows and 0.0 < rows[0][0] < 0.3:
        rows[0] = (0.0, *rows[0][1:])
    return rows


M.captions = captions

STICKY = {"А", "В", "И", "К", "О", "С", "У", "Я", "НЕ"}          # держатся за следующее слово


def words_of(text):
    """Слова подписи: тире держится за слово перед ним, короткие слова — за следующее (не висят на краю строки)."""
    words, glue = [], False
    for word in text.upper().split():
        if words and (glue or word in ("—", "–")):
            words[-1] += " " + word
        else:
            words.append(word)
        glue = word in STICKY
    return words


def fit(text, size=M.SIZE, room=M.RIGHT - M.LEFT):
    """Как в «Звёздном зёрнышке» (одна строка, если влезает кеглем ONE_LINE, иначе две поровну), но строки рвутся
    по-русски: тире не начинает строку, «и», «в», «не» не остаются в конце."""
    words = words_of(text)
    width = lambda line, px: M.E.font("black", px).getlength(line) + 20          # noqa: E731  (с обводкой)
    whole = " ".join(words)
    for px in range(size, min(size, M.ONE_LINE) - 1, -4):
        if width(whole, px) <= room:
            return [whole], px
    lines = [whole]
    for px in range(size, M.SMALLEST - 1, -4):
        if len(words) > 1:
            cut = min(range(1, len(words)),
                      key=lambda k: max(width(" ".join(words[:k]), px), width(" ".join(words[k:]), px)))
            lines = [" ".join(words[:cut]), " ".join(words[cut:])]
            if max(width(line, px) for line in lines) <= room:
                return lines, px
    return lines, M.SMALLEST


M.fit = fit

_star_materials = M.materials


def materials(short, folder):
    """Материалы для других агентов — как у «Звёздного зёрнышка»; ролик — в videos/physics-shorts, плюс выпуск серии."""
    _star_materials(short, folder)
    path = folder / "lines.json"
    book = json.loads(path.read_text(encoding="utf-8"))
    book["video"] = f"videos/physics-shorts/{short.code}/{short.code}.mp4"
    book["episode"] = EPISODE[short.code]
    path.write_text(json.dumps(book, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


M.materials = materials


def main(command="make", *rest):
    if command not in ("stills", "make", "paper", "docs", "overview") or not rest:
        raise SystemExit(__doc__)
    M.main(command, *rest)


if __name__ == "__main__":
    main(*(sys.argv[1:] or ["make", "all"]))
