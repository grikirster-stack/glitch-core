"""Серия «Робототехника с котиками» (docs/video_robotics/README.md).

Свой модуль, как у информатики: physics_episodes.py импортирует его, а он кладёт свои классы в EP.EPISODES.
Поле SERIES = "robotics" отправляет ролик в videos/robotics/<ключ>/ и даёт плейлист серии (physics_env.SERIES).

Герой серии — заводной котик (docs/clockwork.md): он выполняет ленту команд, набранную в окне пульта.
Что в кадре настоящее, а что поставлено, сказано в описании каждого класса и в описании ролика.
"""
import informatics_episodes as INF
import physics_episodes as EP

PD, I, T, G = EP.PD, EP.I, EP.T, EP.G
TIM, KIR = EP.TIM, EP.KIR
C_NOTE = EP.C_NOTE
GREEN = INF.GREEN
PLAYLIST = "Робототехника с котиками"
OUTRO_NEXT = "впереди новые серии о том, как устроены роботы!"
STEP, TURN, WAIT = 1, 2, 3                       # команды ленты пульта — числами, как в игре (ClockworkConsole.Cmd)
WORDS = {STEP: "шаг", TURN: "кругом", WAIT: "жди"}


def staged(S, tim, key, steps, pause=0.2):
    """Реплика и дела под ней по секундам: steps — [(секунда реплики, действие), …]. Действие — функция без
    аргументов; дела идут по очереди, каждое не раньше своей секунды."""
    ack = S.say(tim, key, pause=0.0, block=False)
    begin, now = ack["start_frame"], ack["end_frame"]
    for second, action in sorted(steps, key=lambda step: step[0]):
        ahead = second - (now - begin) / 30.0
        if ahead > 0.03:
            tim.act([{"wait": ahead}])
        action()
        now = tim.act([{"wait": 0.05}])["end_frame"]
    rest = S.dur[key] + pause - (now - begin) / 30.0
    if rest > 0.03:
        tim.act([{"wait": rest}])


def after(S, tim, key, extra=0.2):
    """Дождаться конца реплики key, начатой без ожидания (block=False), и ещё extra секунд."""
    begin = [frame for name, frame in S.vo if name == key][-1]
    now = tim.act([{"wait": 0.03}])["end_frame"]
    rest = S.dur[key] + extra - (now - begin) / 30.0
    if rest > 0.03:
        tim.act([{"wait": rest}])


# ------------------------------------------------------------------ R01. РОБОТ ИЛИ АВТОМАТ
class R01:
    """Чем робот отличается от автомата. Всё в кадре — настоящая механика. Автомат с угощением из каталога схем:
    огонёк светит сквозь нажимную плитку в раздатчик, над ним сундук с яблоками — встал на плитку, получил яблоко.
    Заводной котик (docs/clockwork.md) выполняет ленту команд; ленту Тим набирает в окне пульта сам — щелчками
    по тем же кнопкам, что и игрок. Постройки ставит режиссёр, перестройка между автоматом и пультом вырезана
    (CUT). Рисунок съёмки — табло «лента словами»: какая команда выполняется, оно берёт из игры."""

    SERIES = "robotics"
    TITLE = ("Чем робот отличается от автомата?", "Мур-Глитч · робототехника с котиками")
    TITLE_BIG = ("РОБОТ ИЛИ", "АВТОМАТ?")
    EMB, PLATE, DISP = 362, 364, 366             # автомат с угощением: огонёк, плитка, раздатчик (сундук над ним)
    TIM_AUTO = 360                               # у автомата Тим стоит слева: яблоко летит к тому, кто ближе
    CON = 368                                    # пульт: заводной котик встаёт слева от него и смотрит влево
    KIR_X = 361
    CENTER = 365.0                               # середина площадки — для вертикального кадра
    WIDE_X = 362.0                               # середина широкого кадра: окно пульта слева, пульт и котик — правее
    CAM_Y = 38.6
    APPLES = 5
    PATROL = [STEP, STEP, STEP, TURN, STEP, STEP, STEP, TURN]                 # дозор: три шага и обратно
    DANCE = [TURN, TURN, STEP, TURN, STEP, TURN, WAIT, TURN]                  # танец: на месте и шажками
    LONG = [STEP] * 5 + [TURN] + [STEP] * 5 + [TURN]                          # дозор до Кира: пять шагов и обратно
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, гляди! Встал на плитку — и вот оно, яблоко!"),
        "t01": ("t", "Это автомат. Он умеет одно дело — и делает его всегда одинаково."),
        "k02": ("k", "Автомат, посторожи мои яблоки! Ой… Опять яблоко."),
        "t02": ("t", "Сторожить он не умеет. Для нового дела его придётся перестроить."),
        "n01": ("n", "Автомат — машина для одного дела. Дверь в магазине умеет только открываться. Автомат с водой — "
                     "только наливать воду."),
        "t03": ("t", "А вот заводной котик. Его дело записано на ленте. Набираю дозор!"),
        "n02": ("n", "Шаг, шаг, шаг, кругом. И обратно: шаг, шаг, шаг, кругом. Это программа."),
        "k03": ("k", "Он сходил дозором: туда и обратно. Настоящий сторож!"),
        "t04": ("t", "А теперь я меняю только ленту. Котик — тот же!"),
        "n03": ("n", "Новая лента — новая программа."),
        "k04": ("k", "Он танцует! Котик тот же, а дело — другое!"),
        "n04": ("n", "В этом и разница. Автомат умеет одно дело. А робот — любое, для которого ему написали "
                     "программу."),
        "n05": ("n", "Проверь себя. Сторожу надо ходить дальше — до самого Кира, на пять шагов. Что придётся "
                     "менять?"),
        "k05": ("k", "Только ленту! Пять шагов туда, кругом — и пять обратно."),
        "t05": ("t", "Пульт тот же, котик тот же. Новая — только программа."),
        "n06": ("n", "Слово «робот» появилось больше ста лет назад, в пьесе писателя Карела Чапека. Так он назвал "
                     "механических рабочих, которые делали за людей тяжёлую работу."),
        "n07": ("n", "Запомни. Автомат умеет одно дело. Робот — любое, для которого есть программа. Сменил "
                     "программу — сменил работу."),
    }
    TTS_TEXT = {   # рассказчица читает команды в такт котику: он делает одну команду в секунду
        "n02": "Шаг… шаг… шаг… кругом. И обратно: шаг… шаг… шаг… кругом. Это программа.",
        "k02": "Автомат, посторожи мои яблоки! Ой! Опять яблоко.",   # с многоточием голос молчит три секунды
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "k01": ["Встал на плитку"],
        "t01": ["Он умеет", "и делает"],
        "k02": ["Ой…"],
        "t02": ["Для нового"],
        "n01": [(0.6, "одно дело", "k"), ("Дверь в магазине", "дверь — открывается", "k"),
                ("Автомат с водой", "автомат — наливает", "k")],
        "t03": ["Его дело", "Набираю"],
        # Первые секунды пуска — без заметок: из них берётся кадр превью.
        "n02": [("И обратно", "и обратно!", "k"), ("Это программа", "это программа!", "k")],
        "k03": ["туда и", "Настоящий"],
        "t04": ["Котик —"],
        "k04": ["Котик тот же"],
        "n04": [(0.5, "вот в чём разница", "k"), ("Автомат умеет", "автомат — одно дело", "k"),
                ("А робот", "робот — по программе", "k"), ("для которого", "есть программа — умеет", "k")],
        "n05": [(1.0, "ходить дальше?", "k"), ("на пять шагов", "пять шагов!", "k"),
                ("Что придётся", "что менять?", "k")],
        "k05": ["Пять шагов"],
        "t05": ["Новая —"],
        "n06": [(0.8, "больше ста лет назад", "k"), ("в пьесе", "Карел Чапек, 1920 год", "k"),
                ("Так он назвал", "механические рабочие", "k"), ("которые делали", "тяжёлая работа", "k")],
    }
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("робот", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Автомат: одно дело"), ("робот", "Заводной котик и его лента"),
                ("смена", "Новая лента — новое дело"), ("проверь", "Проверь себя"),
                ("слово", "Откуда слово «робот»"), ("вывод", "Что запомнить")]
    HOOK = ("танец", 50, 130)            # ленту сменили — и котик-сторож танцует; в крючке — шаги и реплика Кира
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n07", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Автомат умеет", "badge:1", "АВТОМАТ — ОДНО ДЕЛО", "", 0, (255, 255, 255)),
            ("Робот —", "bulb", "РОБОТ — ЛЮБОЕ, ЕСЛИ ЕСТЬ ПРОГРАММА", "", 0, (255, 255, 255)),
            ("Сменил программу", "spin", "СМЕНИЛ ПРОГРАММУ — СМЕНИЛ РАБОТУ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ТОТ ЖЕ КОТИК —", "НОВОЕ ДЕЛО!"],
        "hook_say": "Сменили ленту — и он уже танцует!",
        "hook_crop": (800, 440, 1.25),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "РОБОТ ИЛИ АВТОМАТ?",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, чем робот отличается от автомата. Ставь лайк и подписывайся на канал "
                     "Кирборг — " + OUTRO_NEXT,
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["РОБОТ ИЛИ", "АВТОМАТ?"], "b": ["СМЕНИЛ ЛЕНТУ —", "СМЕНИЛ РАБОТУ!"],
                   "sticker": "ЗАВОДНОЙ КОТИК", "sticker_a": (0.57, 0.93), "sticker_b": (0.57, 0.93),
                   "sticker_shorts": (0.5, 0.62)},
        # Превью: A — котик идёт дозором, на ленте над пультом рамка; B — тот же котик танцует по новой ленте.
        # Кадры — в первые секунды пуска: заметка и реплика Кира появляются позже.
        "thumb_a_at": ("дозор", 1.9), "thumb_a_crop": (977, 470, 1.9),
        "thumb_b_at": ("танец", 1.9), "thumb_b_crop": (977, 470, 1.9),
        "yt_title": "Чем робот отличается от автомата? Заводной котик меняет работу | Мур-Глитч",
        "yt_alt": ["Робот или автомат: в чём разница? Объясняют котики",
                   "Сменил программу — сменил работу: что умеет робот"],
        "yt_about": [
            "Автомат с яблоками умеет одно дело: встал на плитку — получил яблоко. А заводной котик умеет столько "
            "дел, сколько лент ему наберут: сейчас он сторож, а через минуту — танцор. Тим и Кир в игре «Мур-Глитч» "
            "разбираются, чем робот отличается от автомата.",
            "Слово «робот» появилось в 1920 году в пьесе чешского писателя Карела Чапека: так он назвал "
            "механических рабочих.",
            "Автомат с яблоками и заводной котик в ролике настоящие — так они работают в игре. Ленту Тим набирает "
            "в окне пульта, как любой игрок. Постройки для съёмки поставил монтаж, перестройку между опытами мы "
            "вырезали. Табло с командами словами нарисовано: какая команда выполняется, оно берёт из игры.",
        ],
        "yt_remember": ["автомат — машина для одного дела;",
                        "робот делает то, что записано в его программе;",
                        "сменил программу — сменил работу: перестраивать робота не нужно;",
                        "слово «робот» придумали больше ста лет назад — в пьесе Карела Чапека."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "робототехника для детей", "что такое робот",
                    "робот и автомат", "как работает робот", "программа для робота", "заводной котик",
                    "Карел Чапек", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #робототехника #роботы",
        "yt_home": "Попробуй дома: поиграй в заводного котика. Один пишет на листке ленту из команд «шаг», "
                   "«кругом» и «жди», другой выполняет её точь-в-точь. А теперь поменяйте ленту: «робот» тот же, "
                   "а дело новое!",
        "yt_shorts": "Сменил ленту — сменил работу! Робот или автомат?",
        "yt_playlist": PLAYLIST,
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        EMB, PLATE, DISP, CON = cls.EMB, cls.PLATE, cls.DISP, cls.CON
        kir_x = cls.KIR_X
        near_x = CON + 1                     # отсюда Тим достаёт до пульта клавишей E
        aside_x = CON + 2                    # сюда он отходит, пока котик идёт: лента над пультом открыта
        apple = I["APPLE"]
        pads = {}                            # кнопки окна пульта: имя → точка экрана (из статуса игры)

        def probe(rect):
            ack = tim.act([{"setup": {"mprobe": rect}, "dur": 0}, {"wait": 0.05}])
            return {tuple(m["cell"]): m for m in ack.get("mprobe") or []}

        def given():
            """Сколько яблок выдал раздатчик и сколько осталось в сундуке над ним — из игры."""
            found = probe([DISP, G - 1, DISP, G])
            left = int((found.get((DISP, G - 1), {}).get("items") or {}).get(str(apple), 0))
            return int(found.get((DISP, G), {}).get("given", 0)), left

        def robot():
            return probe([CON, G, CON, G]).get((CON, G), {})

        def names(rows):
            return {"tags": [{"at": [x, y], "text": text, "color": C_NOTE} for x, y, text in rows]}

        def camera():
            PD.cam(tim, at=(cls.CENTER if portrait else cls.WIDE_X, cls.CAM_Y), zoom=3.2 if portrait else 4.4,
                   smooth=0)

        def tape_board(cmds, per_row, title):
            """Табло «лента словами»: команды строками по per_row клеток. Рисунок съёмки."""
            rows = [[WORDS[c] for c in cmds[i:i + per_row]] for i in range(0, len(cmds), per_row)]
            width = 29 if per_row <= 4 else 28       # шесть клеток по 28 px — 10,5 клетки мира: входят в узкий кадр
            middle = cls.CENTER if portrait else cls.WIDE_X
            left = middle - per_row * width / 32.0
            return {"board": [{"id": "tape", "remove": True},
                              {"id": "tape", "at": [left, 34.8], "cell": [width, 12], "title": title, "cells": rows,
                               "grow": 0.4}]}

        def window(show):
            """Окно пульта: Тим подходит и открывает его клавишей E. В широком кадре окно стоит слева — пульт
            и котик видны рядом; в вертикальном оно занимает кадр целиком."""
            if not show:
                tim.act([{"setup": {"clockwork_ui": False}, "dur": 0}, {"wait": 0.15}])
                return
            ack = tim.act([{"setup": {"clockwork_ui": {"dock": 0 if portrait else -1}}, "dur": 0},
                           {"goto": [near_x, G], "max": 6}, {"face": -1},
                           {"use": [CON, G], "key": 69}, {"wait": 0.4}])
            panel = ((ack.get("status") or {}).get("panel") or {}).get("clockwork") or {}
            if not panel:
                S.note("окно пульта открыл режиссёр")
                ack = tim.act([{"setup": {"clockwork_ui": {"at": [CON, G], "dock": 0 if portrait else -1}}},
                               {"wait": 0.3}])
                panel = ((ack.get("status") or {}).get("panel") or {}).get("clockwork") or {}
            pads.clear()
            pads.update(panel.get("buttons") or {})

        def press(name, gap=0.3):
            """Кнопка окна пульта: щелчок мышью в её середину; нет точки — та же кнопка по имени."""
            if name in pads:
                tim.act([{"click": pads[name], "dur": gap}])
            else:
                S.note("кнопку окна нажал режиссёр по имени", name)
                tim.act([{"setup": {"clockwork_press": name}, "dur": 0}, {"wait": gap}])

        def type_tape(cmds, gap=0.28, clear=False):
            """Тим набирает ленту кнопками окна. Что встало на ленту, сверяется с игрой."""
            if clear:
                press("clear", 0.35)
            for cmd in cmds:
                press(f"cmd:{cmd}", gap)
            want = ", ".join(WORDS[c] for c in cmds)
            got = str(robot().get("tape", ""))
            if got != want:
                S.note("ленту поставил режиссёр: в окне набралось", got)
                tim.act([{"setup": {"machine_set": [[CON, G, {"tape": cmds}]]}, "dur": 0}, {"wait": 0.2}])

        def follow(cmds, per_row, limit, timed=(), on_cur=None):
            """Пока котик выполняет ленту, рамка на табло идёт за ним: какую клетку он выполняет — из игры.
            timed — [(секунда от пуска, действие)], on_cur — {номер клетки ленты: действие}. Возвращает последнее
            состояние пульта; в нём far — самый левый столбец, до которого дошёл котик."""
            def clock(ack):
                """Часы игры, с: по ним, а не по кадрам, — репетиция идёт без записи, и кадры там не секунды."""
                return float((((ack.get("status") or {}).get("game") or {}).get("time")) or 0.0)

            start = clock(tim.act([{"wait": 0.02}]))
            todo = sorted(timed, key=lambda row: row[0])
            hooks = dict(on_cur or {})
            shown, seen, far = None, {}, None
            for _turn in range(int(limit / 0.1) + 20):
                ack = tim.act([{"setup": {"mprobe": [CON, G, CON, G]}, "dur": 0}, {"wait": 0.1}])
                now = next((m for m in ack.get("mprobe") or [] if m.get("kind") == "Clockwork"), {})
                seen = now or seen
                elapsed = clock(ack) - start
                while todo and elapsed >= todo[0][0]:
                    todo.pop(0)[1]()
                if now.get("cat"):
                    far = now["cat"][0] if far is None else min(far, now["cat"][0])
                cur = int(now.get("cur", -1))
                if cur != shown and 0 <= cur < len(cmds):
                    tim.act([{"setup": {"board": [{"id": "tape", "mark": [[cur // per_row, cur % per_row]]}]},
                              "dur": 0}])
                    shown = cur
                    if cur in hooks:
                        hooks.pop(cur)()
                if (int(now.get("state", 0)) != 1 and elapsed > 0.6) or elapsed > limit:
                    break
            for _second, action in todo:
                action()
            tim.act([{"setup": {"board": [{"id": "tape", "mark": []}]}, "dur": 0}])
            return dict(seen, far=far)

        def launch(cmds, per_row, label, voice=None):
            """Пуск: Тим жмёт кнопку, окно закрывается, над стендом встаёт табло с лентой словами, Тим отходит
            от пульта. voice — реплика рассказчицы, которая начинается вместе с пуском. Возвращает ack пуска."""
            press("run", 0.2)
            window(False)
            ack = tim.act([{"setup": tape_board(cmds, per_row, label), "dur": 0}, {"wait": 0.05}])
            if voice:
                S.say(tim, voice, pause=0.0, block=False)
            tim.act([{"goto": [aside_x, G], "max": 4}, {"face": -1}])
            return ack

        EP.prepare(tim, kir)
        if not portrait:
            # В широком кадре Тим стоит у правого края: облачко не должно уходить за кадр.
            tim.act([{"setup": {"say_style": {"clamp": [0.01, 0.99]}}, "dur": 0}])
        kir.act([{"goto": [PLATE + 1, G], "max": 22}, {"face": -1}, {"wait": 0.3}])
        INF.hide_vine(S, tim)
        INF.hide_bush(tim)
        # 0. Автомат с угощением (каталог схем): огонёк → плитка → раздатчик, над раздатчиком сундук с яблоками.
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_AUTO)]}}, {"wait": 0.3},
                 {"setup": {"build": [[EMB, G, "Ember", 0, GREEN], [PLATE, G, "Plate"], [DISP, G, "Dispenser", 0],
                                      [DISP, G - 1, "Chest"]]}},
                 {"setup": {"machine_set": [[EMB, G, {"coal": 8}]], "stock": [[DISP, G - 1, apple, cls.APPLES]]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        camera()
        labels = [(PLATE + 0.5, 42.6, "плитка"), (DISP + 0.5, 43.3, "раздатчик")]
        ack = tim.act([{"setup": names(labels)}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: раздатчик выдал, яблок в сундуке", list(given()))

        # 1. Автомат: одно дело.
        def step_on():
            kir.soft([{"goto": [PLATE, G], "max": 4}, {"face": 1}])

        def step_off():
            """Кир сходит с плитки вправо, к раздатчику: плитка отпущена, луч погас."""
            kir.soft([{"goto": [PLATE + 1, G], "max": 4}, {"face": -1}])

        # Яблоко раздатчик бросает вперёд, и оно само летит к ближнему котику — к Киру: Тим стоит далеко слева.
        staged(S, tim, "k01", [(0.3, step_on)], pause=0.2)
        S.note("Кир встал на плитку: раздатчик выдал, яблок в сундуке", list(given()))
        S.say(tim, "t01", pause=0.0, block=False)
        tim.act([{"wait": 1.2}])
        step_off()
        after(S, tim, "t01", 0.2)
        staged(S, tim, "k02", [(INF.at_phrase(S, "k02", "Ой…", -0.5), step_on)], pause=0.3)
        out = given()
        got = EP.inv_count(kir, apple)
        S.note("Кир встал на плитку ещё раз: раздатчик выдал, яблок в сундуке, яблок у Кира", list(out), got,
               "" if out == (2, cls.APPLES - 2) and got == 2 else "ОПЫТ НЕ СОШЁЛСЯ")
        S.say(tim, "t02", pause=0.3)
        S.say(tim, "n01", pause=0.4)
        ack = tim.act([{"wait": 0.2}])
        S.mark(tim, "перестройка", ack)

        # 2. За склейкой: автомат убран, на площадке — пульт заводного котика; Тим переходит к нему.
        kir.soft([{"goto": [kir_x, G], "max": 8}, {"face": 1}])
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(aside_x)]}}, {"wait": 0.2}, {"face": -1},
                 {"setup": {"unbuild": [[EMB, G], [PLATE, G], [DISP, G], [DISP, G - 1]], "tags": []}}, {"wait": 0.2},
                 {"setup": {"build": [[CON, G, "Clockwork", 1]]}}, {"wait": 0.3},
                 {"setup": {"machine_set": [[CON, G, {"slow": True}]]}}, {"wait": 0.4}])
        home = robot()
        S.note("пульт и котик: клетка котика, куда смотрит", home.get("cat"), home.get("face"))
        tim.act([{"goto": [aside_x, G], "max": 4}, {"face": -1}])
        ack = tim.act([{"setup": names([(CON + 0.5, 42.6, "пульт")])}, {"wait": 0.8}])
        S.mark(tim, "робот", ack)

        # 3. Лента «дозор»: Тим набирает её в окне пульта, рассказчица читает команды в такт котику.
        open_at = INF.at_phrase(S, "t03", "Его дело", 0.1)
        staged(S, tim, "t03", [(open_at, lambda: window(True)),
                               (max(open_at + 0.5, INF.at_phrase(S, "t03", "Набираю", 0.1)),
                                lambda: type_tape(cls.PATROL))], pause=0.0)
        ack = launch(cls.PATROL, 4, "ЛЕНТА: ДОЗОР", voice="n02")
        S.mark(tim, "дозор", ack)            # кадр превью — через 1,9 с: котик идёт, на ленте рамка, облачка нет
        done = follow(cls.PATROL, 4, 14.0)
        S.note("дозор: состояние пульта, выполнено команд, клетка котика", done.get("state"), done.get("steps"),
               done.get("cat"), "" if done.get("cat") == home.get("cat") else "КОТИК НЕ ВЕРНУЛСЯ НА МЕСТО")
        after(S, tim, "n02", 0.2)
        S.say(tim, "k03", pause=0.3)

        # 4. Тот же пульт, тот же котик — другая лента.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "смена", ack)
        staged(S, tim, "t04", [(0.3, lambda: window(True)),
                               (max(0.8, INF.at_phrase(S, "t04", "только ленту", -0.2)),
                                lambda: type_tape(cls.DANCE, clear=True))], pause=0.0)
        ack = launch(cls.DANCE, 4, "ЛЕНТА: ТАНЕЦ", voice="n03")
        S.mark(tim, "танец", ack)            # кадр превью — через 1,9 с: тот же котик танцует, облачка нет
        done = follow(cls.DANCE, 4, 14.0, timed=[(3.2, lambda: S.say(tim, "k04", pause=0.0, block=False))])
        S.note("танец: состояние пульта, выполнено команд, клетка котика", done.get("state"), done.get("steps"),
               done.get("cat"))
        after(S, tim, "k04", 0.3)
        tim.act([{"setup": {"machine_set": [[CON, G, {"run": "home"}]]}, "dur": 0}, {"wait": 0.5}])
        S.say(tim, "n04", pause=0.4)

        # 5. Проверка: сторожу надо ходить дальше — меняется только лента.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверь", ack)
        S.say(tim, "n05", pause=0.2)
        staged(S, tim, "k05", [(0.2, lambda: window(True)),
                               (0.9, lambda: type_tape(cls.LONG, gap=0.2, clear=True))], pause=0.0)
        ack = launch(cls.LONG, 6, "ЛЕНТА: ДОЗОР ДО КИРА")
        S.mark(tim, "дальше", ack)

        def greet():
            """Котик дошёл до Кира и поворачивает обратно — Кир здоровается (без голоса)."""
            tim.act([{"setup": {"say": {"who": KIR, "text": "привет, сторож!", "t": 1.8}}, "dur": 0}])

        def word():
            """Котик идёт обратно, а рассказчица начинает про слово «робот»."""
            mark = tim.act([{"wait": 0.05}])
            S.mark(tim, "слово", mark)
            S.say(tim, "n06", pause=0.0, block=False)

        done = follow(cls.LONG, 6, 18.0, timed=[(1.2, lambda: S.say(tim, "t05", pause=0.0, block=False))],
                      on_cur={5: greet, 7: word})
        S.note("дозор до Кира: самый дальний столбец котика, выполнено команд, клетка в конце", done.get("far"),
               done.get("steps"), done.get("cat"),
               "" if done.get("far") == CON - 6 and done.get("cat") == home.get("cat") else "ОПЫТ НЕ СОШЁЛСЯ")

        # 6. Слово «робот» (началось, пока котик шёл обратно) и вывод.
        if not any(row[0] == "слово" for row in S.marks):
            word()
        after(S, tim, "n06", 0.4)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n07", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["r01"] = R01
