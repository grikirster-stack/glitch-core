"""Монтаж шортсов «Робототехника с котиками»: запись, подписи и звук → готовые вертикальные ролики для YouTube Shorts.

    python3 tools/video/robotics_shorts_motion.py stills cup 0.5 9.9 …   # кадры для проверки: .work/robotics-shorts/stills/
    python3 tools/video/robotics_shorts_motion.py make cup               # ролик, субтитры, обложка, описание, лист кадров, проверка
    python3 tools/video/robotics_shorts_motion.py make all
    python3 tools/video/robotics_shorts_motion.py paper all              # только обложка, описание и субтитры — без пересборки
    python3 tools/video/robotics_shorts_motion.py docs all               # материалы для других агентов: docs/video_robotics_shorts/<код>/
    python3 tools/video/robotics_shorts_motion.py overview all           # лист обложек: videos/robotics-shorts/shorts_overview.jpg

Монтаж — тот же, что у шортсов «Звёздного зёрнышка», физики и информатики (star_shorts_motion.py): чистый контент
без заставки, логотипа и призывов, крючок с первого кадра, одна шутка, подписи с табличкой говорящего, надписи-звуки,
конец переходит в начало; 1080×1920, 60 кадров/с. Здесь — только своё: запись (robotics_shorts_director.py), реплики
(robotics_shorts_lines.py), звук (robotics_shorts_score.py), названия, обложки и надписи-звуки.
"""
import json
from pathlib import Path
import sys
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent))
import robotics_shorts_score as RS  # noqa: E402,F401  (первым: переводит звук шортсов на робототехнику)
import robotics_shorts_director as RD  # noqa: E402
import star3_director as D3  # noqa: E402
import star_shorts_motion as M  # noqa: E402
import shorts_captions as SC  # noqa: E402
from robotics_shorts_lines import LINES, who  # noqa: E402

# Сценарии прежних серий при импорте настраивают star3_director на себя — возвращаем робототехнику.
D3.CAST = "res://tools/video/robotics_shorts_folk.gd"
D3.VID, D3.RAW, D3.VOICE = RD.VID, RD.RAW, RD.VOICE

# Монтаж «Звёздного зёрнышка» берёт запись, голоса и папки отсюда.
M.SD = SimpleNamespace(FPS=RD.FPS, ROOT=RD.ROOT, VID=RD.VID, RAW=RD.RAW, VOICE=RD.VOICE, WORK=RD.WORK, SHORTS=RD.SHORTS)
M.LINES, M.who = LINES, who
M.DOCS = RD.ROOT / "docs" / "video_robotics_shorts"
M.STILLS = RD.WORK / "stills"

# Выпуск серии, о котором ролик (тема — та же, слова — те же).
EPISODE = {
    "cup": "R15 «Как научить робота без слов?»",
    "vacuum": "R10 «Зачем роботу чувства?»",
    "bath": "R22 «Куда посылают роботов вместо людей?»",
    "moon": "R19 «Как управлять роботом на Луне?»",
    "milk": "R17 «Как робот узнаёт, что хватит?»",
    "magnet": "R06 «Чем робот берёт предметы?» (в плане)",
}

# Ролик: название, описание, кадр обложки (секунда), фраза обложки и высота её первой строки.
M.ABOUT = {
    "cup": ("Научил робота ронять кружки",
            "Робот учится показом: смотрит, запоминает и повторяет. Тим включает запись — а Кир в это время "
            "медленно сталкивает кружку с ящика. Робот повторил точь-в-точь.",
            9.95, ("Весь", "в меня!"), 1345),
    "vacuum": ("Где у пылесоса руль?",
               "Кир катается на роботе-пылесосе и уверен, что тот его слушается. Но слов робот не слышит: "
               "стукнулся бампером — повернул. Кир понял, где руль…",
               10.85, ("Так вот", "где руль!"), 1345),
    "bath": ("Послал мыться робота",
             "Тим зовёт Кира мыться. «Уже бегу!» — и в бадью прыгает робот в картонной маске Кира. "
             "Роботов ведь посылают туда, где опасно.",
             4.0, ("Какой ты", "твёрдый…"), 1345),
    "moon": ("Луноход слушается с опозданием",
             "Кир ведёт луноход: «Вперёд!» — ничего. Жмёт ещё и ещё… Сигнал до Луны идёт больше секунды, "
             "а туда и обратно — две с половиной. И все «вперёд» доходят.",
             6.7, ("Это я", "из прошлого!"), 1345),
    "milk": ("Спрятал датчик робота",
             "Робот наливает молоко, пока датчик в миске не скажет «полная». А Кир тихонько вынул датчик. "
             "Теперь молоко везде — и Кир этому рад.",
             5.3, ("Кир, где", "датчик?!"), 1345),
    "magnet": ("Магнит нашёл консервы",
               "Тим ищет свои консервы, а Кир их не видел. Тим включает кран с магнитом: он берёт только "
               "железное. И почему-то поднимает Кира.",
               7.6, ("Я железный", "котик!"), 1345),
}
# Правило серии (docs/video_robotics/README.md, «Тон и запреты»): где в кадре постановка, это пишется в описании.
# Роботов шортсов в игре нет — их рисует и ведёт сценарий (robotics_shorts_director.py).
STAGED = "Постановка: роботы нарисованы для ролика и двигаются по сценарию."
M.ABOUT = {code: (title, f"{about}\n\n{STAGED}", *rest) for code, (title, about, *rest) in M.ABOUT.items()}
M.HASHTAGS = "#МурГлитч #Shorts"

# Подписи — как записаны в репликах; заголовков, вспышек и чужих имён нет.
M.PILL, M.TEXT, M.TITLE, M.FLASH = {}, {}, {}, {}
# Надпись-звук: (секунда, сколько держится, текст, x, y, кегль, наклон) — в такт шумам robotics_shorts_score.py.
# В «Весь в меня!» робот бьёт кружку там же, где Кир, — и «ДЗЫНЬ!» встаёт на то же место.
M.POPS = {
    "cup": [(3.82, 0.9, "ДЗЫНЬ!", 330, 880, 120, -8), (10.17, 0.9, "ДЗЫНЬ!", 330, 880, 120, -8)],
    "bath": [(4.45, 0.9, "ТУК-ТУК", 640, 860, 112, 6)],
    "magnet": [(9.27, 0.9, "БРЯК!", 690, 880, 132, 8)],
}

# Реплики — частями, в такт голосу: ключ → [(секунда голоса, текст)]. Секунды — паузы в записи
# (videos/robotics-shorts/voice/<ключ>.wav).
SPLIT = {
    "cup_t1": [(0.0, "Робот учится показом:"), (1.93, "запоминает — и повторяет.")],
    "cup_k1": [(0.0, "Что?"), (0.93, "Я показываю!")],
    "vac_k2": [(0.0, "Ой!"), (0.69, "То есть… назад!")],
    "vac_k3": [(0.0, "Видал?"), (0.83, "Слушается!")],
    "vac_t1": [(0.0, "Он не слышит."), (1.24, "Стукнулся бампером — повернул.")],
    "bath_t2": [(0.0, "Какой ты сегодня…"), (1.95, "твёрдый.")],
    "bath_t3": [(0.0, "Робота помыли."), (1.54, "Теперь тебя!")],
    "moon_k2": [(0.0, "Ну?"), (0.58, "Вперёд!"), (1.6, "Вперёд!")],
    "moon_k3": [(0.0, "Стой!"), (0.89, "Стой!")],
    "moon_t1": [(0.0, "Сигнал до Луны и обратно —"), (1.58, "две с половиной секунды.")],
    "moon_k4": [(0.0, "Это не я!"), (1.19, "Это я из прошлого!")],
    "milk_t1": [(0.0, "Датчик скажет «полная» —"), (2.03, "и робот остановится.")],
    "milk_t2": [(0.0, "Хватит!"), (1.12, "Кир, где датчик?!")],
    "mag_t2": [(0.0, "Магнит найдёт:"), (1.52, "он берёт только железное.")],
    "mag_k2": [(0.0, "Просто…"), (0.86, "я железный котик!")],
    "mag_k3": [(0.0, "О!"), (0.71, "Нашлись!")],
}
M.fit = SC.fit
# Подпись в две строки поднимала табличку говорящего на лапки котиков — здесь всё ниже, под полоской травы
# (рабочее поле кончается на y 1480), как в шортсах информатики.
M.PILL_Y, M.TEXT_Y = 1326, 1414
M.QUIET, M.EXTRA = SC.split_rows(RD.SHORTS, SPLIT)

_star_materials = M.materials


def materials(short, folder):
    """Материалы для других агентов — как у «Звёздного зёрнышка»; ролик — в videos/robotics-shorts, плюс выпуск серии."""
    _star_materials(short, folder)
    path = folder / "lines.json"
    book = json.loads(path.read_text(encoding="utf-8"))
    book["video"] = f"videos/robotics-shorts/{short.code}/{short.code}.mp4"
    book["episode"] = EPISODE[short.code]
    path.write_text(json.dumps(book, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


M.materials = materials


def main(command="make", *rest):
    if command not in ("stills", "make", "paper", "docs", "overview") or not rest:
        raise SystemExit(__doc__)
    M.main(command, *rest)


if __name__ == "__main__":
    main(*(sys.argv[1:] or ["make", "all"]))
