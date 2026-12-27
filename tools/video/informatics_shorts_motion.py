"""Монтаж шортсов «Информатика с котиками Мурры»: запись, подписи и звук → готовые вертикальные ролики для YouTube Shorts.

    python3 tools/video/informatics_shorts_motion.py stills ten 0.5 9.7 …   # кадры для проверки: .work/informatics-shorts/stills/
    python3 tools/video/informatics_shorts_motion.py make ten               # ролик, субтитры, обложка, описание, лист кадров, проверка
    python3 tools/video/informatics_shorts_motion.py make all
    python3 tools/video/informatics_shorts_motion.py paper all              # только обложка, описание и субтитры — без пересборки
    python3 tools/video/informatics_shorts_motion.py docs all               # материалы для других агентов: docs/video_informatics_shorts/<код>/
    python3 tools/video/informatics_shorts_motion.py overview all           # лист обложек: videos/informatics-shorts/shorts_overview.jpg

Монтаж — тот же, что у шортсов «Звёздного зёрнышка» (star_shorts_motion.py): чистый контент без заставки, логотипа
и призывов, крючок с первого кадра, одна шутка, подписи с табличкой говорящего, надписи-звуки, конец переходит
в начало; 1080×1920, 60 кадров/с. Здесь — только своё: запись (informatics_shorts_director.py), реплики
(informatics_shorts_lines.py), звук (informatics_shorts_score.py), названия, обложки и надписи-звуки.
"""
import json
from pathlib import Path
import sys
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent))
import informatics_shorts_score as IS  # noqa: E402,F401  (первым: переводит звук шортсов на информатику)
import informatics_shorts_director as ID  # noqa: E402
import star3_director as D3  # noqa: E402
import star_shorts_motion as M  # noqa: E402
import shorts_captions as SC  # noqa: E402
from informatics_shorts_lines import LINES, who  # noqa: E402

# Сценарии прежних серий при импорте настраивают star3_director на себя — возвращаем информатику.
D3.CAST = "res://tools/video/informatics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = ID.VID, ID.RAW, ID.VOICE

# Монтаж «Звёздного зёрнышка» берёт запись, голоса и папки отсюда.
M.SD = SimpleNamespace(FPS=ID.FPS, ROOT=ID.ROOT, VID=ID.VID, RAW=ID.RAW, VOICE=ID.VOICE, WORK=ID.WORK, SHORTS=ID.SHORTS)
M.LINES, M.who = LINES, who
M.DOCS = ID.ROOT / "docs" / "video_informatics_shorts"
M.STILLS = ID.WORK / "stills"

# Выпуск серии, о котором ролик (тема — та же, слова — те же).
EPISODE = {
    "ten": "I02 «Как считать, если цифр всего две?»",
    "guest": "I07 «Сколько чисел помещается в восемь ламп?»",
    "robot": "I18 «Кто выполняет команды не думая?»",
    "purr": "I33 «Сколько шагов до стены?»",
    "plus": "I27 «Почему икс равно икс плюс один — не ошибка?»",
    "sleep": "I31 «Как алгоритм выбирает дорогу?»",
}

# Ролик: название, описание, кадр обложки (секунда), фраза обложки и высота её первой строки.
M.ABOUT = {
    "ten": ("Попросил миллион рыбок",
            "Кир просит десять рыбок, а Тим даёт две: он считает по-двоичному. "
            "Тогда Кир просит миллион…",
            12.1, ("Миллион", "рыбок!"), 1345),
    "guest": ("Восьмой гость обнулил счётчик",
              "Тим считает гостей: у счётчика всего три ячейки, и до семи всё сходится. "
              "Восьмым приходит Кир.",
              5.6, ("Я восьмой —", "а тут ноль?!"), 1345),
    "robot": ("Сказал роботу «пожалуйста»",
              "Кир упрашивает заводного котика принести рыбку. Но тот слов не понимает — только ленту с командами. "
              "А кнопки «прыгни» на пульте нет.",
              2.4, ("Ну", "пожалуйста!"), 1345),
    "purr": ("Гладь меня, пока я мурлычу",
             "Тим обещал гладить Кира, пока тот мурлычет. Прошли сутки. Кир всё ещё мурлычет.",
             12.133, ("Бесконечный", "цикл"), 1345),
    "plus": ("Икс плюс сто рыбок",
             "Икс — это копилка с рыбками. Кир прибавил к нему сразу сто, а Тим дописал всего одну строку.",
             9.3, ("Икс плюс", "сто рыбок"), 1345),
    "sleep": ("Если Тим спит — беру молоко",
              "План Кира прост: если Тим спит — взять молоко, иначе мурлыкать. "
              "Но Тим всё время приоткрывает глаз.",
              1.8, ("Если Тим", "спит…"), 1345),
}
M.HASHTAGS = "#МурГлитч #Shorts"

# Подписи — как записаны в репликах; заголовков, вспышек и чужих имён нет.
M.PILL, M.TEXT, M.TITLE, M.FLASH = {}, {}, {}, {}
# Надпись-звук: (секунда, сколько держится, текст, x, y, кегль, наклон) — в такт шумам informatics_shorts_score.py.
M.POPS = {
    "ten": [(9.62, 0.9, "ПЛЮХ!", 760, 880, 120, 8)],
    "plus": [(10.3, 0.9, "ПУФ!", 540, 920, 112, -6)],
}

# Реплики — частями, в такт голосу: ключ → [(секунда голоса, текст)]. Секунды — паузы в записи
# (videos/informatics-shorts/voice/<ключ>.wav).
SPLIT = {
    "ten_k2": [(0.0, "Тут же две!"), (0.99, "Тогда дай миллион!")],
    "ten_t2": [(0.0, "Двоичный миллион?"), (1.51, "Лови!")],
    "guest_t1": [(0.0, "Считаю гостей."), (1.66, "Заходите!")],
    "guest_k1": [(0.0, "Я восьмой!"), (1.29, "А тут ноль?!")],
    "guest_t2": [(0.0, "Три ячейки — счёт до семи."), (1.98, "Восьмой — и снова ноль.")],
    "robot_k1": [(0.0, "Котик, принеси рыбку!"), (1.31, "Ну пожалуйста!")],
    "robot_t1": [(0.0, "Он слов не понимает."), (1.79, "Только ленту.")],
    "robot_k3": [(0.0, "Ладно."), (0.89, "Шаг, шаг…"), (2.52, "Прыг!")],
    "purr_t2": [(0.0, "Кир…"), (0.95, "Это же бесконечный цикл!")],
    "purr_k2": [(0.0, "Мур-р-р…"), (0.78, "Не останавливайся.")],
    "plus_k1": [(0.0, "Икс равно икс плюс один?"), (1.98, "Так не бывает!")],
    "plus_t1": [(0.0, "Это не «равно», а «положи»."), (2.01, "Было пять — стало шесть.")],
    "sleep_k3": [(0.0, "Тогда…"), (1.38, "Баю-бай, Тим!")],
}
M.fit = SC.fit
# Подпись в две строки поднимала табличку говорящего на лапки котиков — здесь всё ниже, под полоской травы
# (рабочее поле кончается на y 1480).
M.PILL_Y, M.TEXT_Y = 1326, 1414
M.QUIET, M.EXTRA = SC.split_rows(ID.SHORTS, SPLIT)

_star_materials = M.materials


def materials(short, folder):
    """Материалы для других агентов — как у «Звёздного зёрнышка»; ролик — в videos/informatics-shorts, плюс выпуск серии."""
    _star_materials(short, folder)
    path = folder / "lines.json"
    book = json.loads(path.read_text(encoding="utf-8"))
    book["video"] = f"videos/informatics-shorts/{short.code}/{short.code}.mp4"
    book["episode"] = EPISODE[short.code]
    path.write_text(json.dumps(book, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


M.materials = materials


def main(command="make", *rest):
    if command not in ("stills", "make", "paper", "docs", "overview") or not rest:
        raise SystemExit(__doc__)
    M.main(command, *rest)


if __name__ == "__main__":
    main(*(sys.argv[1:] or ["make", "all"]))
