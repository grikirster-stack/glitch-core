"""Серия «Информатика с котиками Мурры» (docs/video_informatics/episodes.md, I01…I51).

Свой модуль, как у сезона «Магниты и ток»: physics_episodes.py импортирует его, а он кладёт свои классы
в EP.EPISODES. Устройство серии то же: LINES, CUT, CHAPTERS, HOOK, CARDS, PACK и run(S, tim, kir).
Поле SERIES = "informatics" отправляет ролик в videos/informatics/<ключ>/ и даёт плейлист серии
(physics_env.SERIES).

Что в кадре настоящее: логика на лучах (docs/logic.md) — огонёк, датчик, плитка, лампа. Чего в игре нет
(таблиц, текста программ, блок-схем), рисует съёмка, и это говорится в ролике вслух.
"""
import physics_episodes as EP

PD, I, T, G = EP.PD, EP.I, EP.T, EP.G
TIM, KIR = EP.TIM, EP.KIR
C_NOTE = EP.C_NOTE
C_TRUE, C_FALSE, C_NONE = "#8EE07A", "#FF8A7A", "#C9CDD6"   # подписи «правда», «ложь», «не высказывание»
GREEN = 2                    # цвет луча огонька (Beams.G): горящая лампа — зелёная
VINE_X, VINE_ROWS = 363, (14, 17)   # листва у верха лианы: ниже неё лиана не рисуется (см. E22)


def lit(ack, cell):
    """Горит ли лампа (включён ли датчик, нажата ли плитка) в конце батча: состояние приходит в ack."""
    logic = (((ack.get("status") or {}).get("panel") or {}).get("levers") or {})
    return bool(logic.get(f"{cell[0]},{cell[1]}"))


def hide_vine(S, tim):
    """Лиана с островка висит над площадкой: листва у её верха, выше любого кадра, — и в кадре её нет."""
    vine = [[VINE_X, y] for y in range(VINE_ROWS[0], VINE_ROWS[1] + 1)]
    was = [EP.tile(tim, (x, y)) for x, y in vine]
    leaves = T.get("LEAVES", T["LOG"])
    tim.act([{"setup": {"set": [[x, y, leaves] for (x, y), old in zip(vine, was) if old == T["AIR"]]}}])
    S.note("лиана: тайлы у верха были", was)


BUSH = (369, 371)      # столбцы куста у дома


def hide_bush(tim):
    """Куст у дома рисуется поверх блоков и построек: что стоит в его столбцах, за ним не видно. Серия,
    которой эти клетки нужны, убирает куст из кадра — у хоста, мир при этом не меняется."""
    tim.act([{"setup": {"hide": {"plants": list(BUSH)}}}])


def door_open(tim, cell):
    """Открыта ли дверь на луче в клетке cell: тайл сменился на «открыта»."""
    return EP.tile(tim, cell) == T["LIGHT_DOOR_OPEN"]


def press(S, tim, kir, tim_use, kir_use, want, probe=None):
    """Котики щёлкают рычаги клавишей E, каждый свои и одновременно: tim_use и kir_use — списки клеток,
    want — {клетка: каким рычаг должен стать}. probe — клетка, чей тайл нужно узнать после щелчка (дверь): он
    приходит в том же ответе хоста, что и состояние рычагов. Каждый лишний батч — это кадры простоя в дубле,
    поэтому их здесь минимум. Нажатие клиента доходит до игры не сразу — ждём короткими шагами; не дошло —
    рычаг ставит режиссёр, и это пишется в журнал. Возвращает (ack хоста, тайл клетки probe или None)."""
    def taps(cells):
        return [{"use": list(cell), "key": 69} for cell in cells]

    look = [{"setup": {"probe": [probe[0], probe[1], probe[0], probe[1]]}, "dur": 0}] if probe else []
    host = taps(tim_use) + [{"wait": 0.3}] + look
    box = {}
    if kir_use:
        EP.both(lambda: box.update(ack=tim.act(host)), lambda: kir.soft(taps(kir_use) + [{"wait": 0.1}]))
        # Нажатие Кира могло дойти в последние кадры батча хоста: дверь перечитываем отдельным коротким батчем.
        box["ack"] = tim.act([{"wait": 0.12}] + look)
    else:
        box["ack"] = tim.act(host)
    for _try in range(5):
        if all(lit(box["ack"], cell) == state for cell, state in want.items()):
            break
        box["ack"] = tim.act([{"wait": 0.25}] + look)
    else:
        wrong = [cell for cell, state in want.items() if lit(box["ack"], cell) != state]
        S.note("рычаги поставил режиссёр", [list(cell) for cell in wrong])
        box["ack"] = tim.act([{"setup": {"machine_set": [[cell[0], cell[1], {"on": want[cell]}] for cell in wrong]},
                               "dur": 0}, {"wait": 0.3}] + look)
    rows = (box["ack"].get("probe") or {}).get("rows") or []
    return box["ack"], (int(rows[0][0]) if rows else None)


def cell_tags(rows, color=None):
    """Подписи под клетками: rows — (столбец, ряд подписи, текст)."""
    return {"tags": [{"at": [x + 0.5, y], "text": text, "color": color or C_NOTE} for x, y, text in rows]}


# ------------------------------------------------------------------ НЕЙРОН, ШАГИ ТАБЛО ПО СЛОВАМ
def neuron(right, down, left, up, threshold):
    """Веса нейрона по граням (вправо, вниз, влево, вверх) и порог одним числом — «режим» постройки в build.
    Упаковка та же, что в игре (Neuron.pack): по четыре бита на вес и на порог со сдвигом 5 и бит «упакован»."""
    code = (1 << 20) | ((threshold + 5) << 16)
    for index, weight in enumerate((right, down, left, up)):
        code |= (weight + 5) << (4 * index)
    return code


def bit_stand(columns, top=G - 3, tint=None):
    """Стенд «лампы-биты»: в каждом столбце огонёк светит вниз сквозь рычаг в лампу (ряды top, top + 1, top + 2).
    tint — {столбец: цвет огонька}: лампа горит цветом своего луча, по умолчанию зелёным.
    Возвращает (список для build, клетки рычагов, клетки ламп)."""
    build = []
    for x in columns:
        color = (tint or {}).get(x, GREEN)
        build += [[x, top, "Ember", 1, color], [x, top + 1, "Lever"], [x, top + 2, "SignalLamp"]]
    return build, [(x, top + 1) for x in columns], [(x, top + 2) for x in columns]


def probed(ack, cell, field):
    """Поле постройки в клетке cell из ответа на setup mprobe того же батча: firing у нейрона, on у защёлки.
    None — в ответе нет такой постройки."""
    for machine in ack.get("mprobe") or []:
        if list(machine.get("cell") or []) == [cell[0], cell[1]]:
            return machine.get(field)
    return None


def fires(ack, cell):
    """Горит ли выход нейрона в клетке cell (None — нейрона в ответе нет)."""
    value = probed(ack, cell, "firing")
    return None if value is None else bool(value)


def at_phrase(S, key, phrase, shift=0.0):
    """Секунда реплики key, на которой звучит phrase: по доле знаков до неё (голос читает ровно).
    Так шаги табло привязаны к словам, а не к секундам, и не съезжают при новой озвучке."""
    text = S.lines[key]
    return max(0.0, S.dur[key] * text.index(phrase) / len(text) + shift)


def notes(S, key, rows, gap=0.3):
    """Заметки в облачке Тима под репликой key — шаги для mid у S.say: под долгим рассказом кадр не стоит.
    rows — (когда, текст[, setup]): когда — секунда реплики или её слово; текст — что в облачке ("" — убрать,
    None — не трогать); setup — что ещё поставить в кадр в тот же миг (шаг табло, подпись, подсветку).
    Перед новым облачком прежнее на треть секунды исчезает: смена текста на месте в кадре почти не видна.
    К концу реплики облачко уходит."""
    hush = {"who": TIM, "text": " ", "t": 0.03}
    steps, shown = [], False
    for row in rows:
        second = row[0] if isinstance(row[0], (int, float)) else at_phrase(S, key, row[0], -0.2)
        text = row[1]
        setup = dict(row[2]) if len(row) > 2 else {}
        if text:
            if shown:
                steps.append((max(0.0, second - gap), {"say": hush}, 0))
            setup["say"] = {"who": TIM, "text": text, "t": 6.0}
            shown = True
        elif text is not None and shown:
            setup["say"] = hush
            shown = False
        if setup:
            steps.append((second, setup, 0))
    if shown:
        steps.append((max(0.0, S.dur[key] - 0.1), {"say": hush}, 0))
    return steps


# ------------------------------------------------------------------ I10. ВЫСКАЗЫВАНИЕ
class I10:
    """Что может быть правдой или ложью. Всё в кадре — настоящая механика: датчик пропускает луч огонька днём
    (или ночью — после переключения), нажимная плитка — пока на ней стоит котик, лампа горит, когда луч до неё
    дошёл. Лампа и есть «значение высказывания»: горит — правда, единица; не горит — ложь, ноль. Ночь наступает
    ускоренно (time_lapse). Вопрос и просьбу лампе проверять нечем — подпись «ни правда, ни ложь».
    Подписи: верхний стенд — над ним, нижний — под полом; между стендами место облачков."""

    SERIES = "informatics"
    TITLE = ("Что может быть правдой или ложью?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ПРАВДА", "ИЛИ ЛОЖЬ?")
    TOP = 36                              # ряд верхнего стенда: выше облачков, но Тим дотягивается снизу (ПКМ)
    EMB, MID, LAMP = 362, 365, 368        # огонёк, датчик или плитка, лампа
    KIR_X = 367                           # Кир ждёт между плиткой и лампой
    CENTER = 365.5
    CAM_Y = 38.4
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков: в узком кадре это четыре строки облачка
        "k01": ("k", "Тим, а машина может понять, правду я говорю или нет?"),
        "t01": ("t", "Смотря что скажешь! Вот датчик дня, а за ним лампа."),
        "t01b": ("t", "Они проверяют фразу: «Сейчас день»."),
        "n01": ("n", "Сейчас и правда день: луч прошёл сквозь датчик, и лампа горит. Фраза, про которую можно "
                     "точно сказать, правда это или ложь, называется высказыванием. Правду записывают единицей."),
        "t01c": ("t", "А теперь подождём вечера."),
        "k02": ("k", "Ой, солнце село! И лампа погасла."),
        "n02": ("n", "Теперь та же фраза — ложь. Ложь записывают нулём. Третьего не бывает: или единица, "
                     "или ноль. Компьютер внутри знает только эти два ответа."),
        "k02b": ("k", "Утро! Лампа снова горит."),
        "t02": ("t", "Вторая фраза: «На плитке стоит котик». Строю второй стенд."),
        "t02b": ("t", "На плитке никого. Значит, это ложь."),
        "k03": ("k", "Встал — горит! Правда!"),
        "k04": ("k", "Сошёл — погасла. Ложь!"),
        "k05": ("k", "А теперь моя фраза! Который час?"),
        "t03": ("t", "Это вопрос. Он не правда и не ложь — лампе нечего показать."),
        "k06": ("k", "Тогда так: Тим, встань на плитку!"),
        "t04": ("t", "А это просьба. Её можно выполнить, но она не правда и не ложь."),
        "n03": ("n", "Вопросы и просьбы — не высказывания. А вот фраза «два плюс два — пять» — высказывание. "
                     "Просто ложное."),
        "n04": ("n", "Проверь себя. Сейчас Тим переключит датчик на ночь, и тот станет проверять фразу "
                     "«Сейчас ночь». Что будет с лампой?"),
        "k07": ("k", "Сейчас день. Значит, «сейчас ночь» — ложь. Лампа погаснет!"),
        "n05": ("n", "Верно: ноль. А ночью эта же лампа загорится сама."),
        "k08": ("k", "Стемнело — и загорелась!"),
        "n06": ("n", "Запомни. Высказывание — это фраза, про которую можно сказать: правда или ложь. "
                     "Правда — это единица, ложь — ноль. А вопросы и просьбы — не высказывания."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "k01": ["правду я"],
        "k02": ["И лампа"],
        "k07": ["Лампа погаснет"],
        "n01": [("луч прошёл", "день — и лампа горит!", "k"), ("Фраза, про", "правда или ложь?"),
                ("называется", "это высказывание!", "k"), ("Правду записывают", "правда — это единица")],
        "n02": [(0.6, "та же фраза — теперь ложь"), ("Третьего не бывает", "третьего не бывает!", "k"),
                ("Компьютер внутри", "компьютер знает только 1 и 0")],
        "n05": [("А ночью", "а ночью — загорится?", "k")],
    }
    CUT = [("старт", 0, "вопрос", 0, {"hold": 2.5}), ("вопрос", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Может ли машина отличить правду"), ("ночь", "Правда — единица, ложь — ноль"),
                ("плитка", "Вторая фраза: котик на плитке"), ("вопрос", "Вопрос и просьба"),
                ("проверка", "Проверь себя"), ("вывод", "Что запомнить")]
    HOOK = ("встал", 0, 135)              # Кир шагает на плитку — лампа загорается; сошёл — гаснет
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, 12.4, {"rows": [
            (0.9, "bulb", "ВЫСКАЗЫВАНИЕ — ЭТО ФРАЗА", "про неё можно сказать: правда или ложь", "можно сказать",
             (255, 255, 255)),
            (5.9, "bits", "ПРАВДА — 1, ЛОЖЬ — 0", "", 0, (255, 255, 255)),
            (8.4, "ask", "ВОПРОС И ПРОСЬБА — НЕ ВЫСКАЗЫВАНИЯ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЛАМПА", "ЗНАЕТ ПРАВДУ!"],
        "hook_say": "Встал на плитку — и лампа горит!",
        "hook_crop": (640, 440, 1.25),         # нижний стенд, Кир и подписи под полом (кадр 1280×720)
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "outro_title": "ПРАВДА — 1, ЛОЖЬ — 0!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, что такое высказывание. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ПРАВДА", "ИЛИ ЛОЖЬ?"], "b": ["ЛАМПА", "ЗНАЕТ ПРАВДУ!"], "sticker": "1 ИЛИ 0!",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.90), "sticker_shorts": (0.5, 0.62)},
        # Превью: A — Кир на плитке, лампа горит, подписи под полом (0,5 с после метки: подпись уже проявилась,
        # облачка ещё нет); B — верхний стенд днём с подписью «ПРАВДА = 1», ниже заголовка.
        "thumb_a_at": ("горит", 0.5), "thumb_a_crop": (640, 428, 1.15),
        "thumb_b_at": ("ночь", -0.5), "thumb_b_crop": (640, 241, 1.15),
        "shorts_cats": False,                  # котики обложки закрыли бы подписи под полом
        "yt_title": "Что может быть правдой или ложью? Лампа проверяет котиков | Мур-Глитч",
        "yt_alt": ["Высказывание, единица и ноль: с чего начинается логика компьютера",
                   "Правда или ложь? Датчик дня, плитка и лампа отвечают без слов"],
        "yt_about": [
            "Может ли машина понять, правду ей говорят или нет? Тим и Кир в игре «Мур-Глитч» собирают два стенда: "
            "датчик дня с лампой проверяет фразу «Сейчас день», а нажимная плитка — фразу «На плитке стоит котик». "
            "Лампа горит — правда, единица. Не горит — ложь, ноль.",
            "А ещё котики пробуют фразы, которые проверить нельзя: вопрос и просьбу. Датчик, плитка, огонёк и лампа "
            "в ролике настоящие — так они работают в игре. Ночь наступает ускоренно.",
        ],
        "yt_remember": ["высказывание — фраза, про которую можно сказать: правда или ложь;",
                        "правду записывают единицей, ложь — нулём, третьего не бывает;",
                        "ложное высказывание — тоже высказывание;",
                        "вопросы и просьбы — не высказывания."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "логика для детей", "высказывание",
                    "правда или ложь", "истина и ложь", "единица и ноль", "алгебра логики", "как думает компьютер",
                    "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #логика",
        "yt_home": "Попробуй дома: придумай три фразы — правдивую, ложную и такую, которая не высказывание. "
                   "Пусть кто-нибудь угадает, где какая.",
        "yt_shorts": "Лампа знает правду! Что такое высказывание",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        TOP, EMB, MID, LAMP = cls.TOP, cls.EMB, cls.MID, cls.LAMP
        tim_x = EMB - 1 if portrait else EMB - 2       # узкий кадр: Тим вплотную к стенду
        sensor, top_lamp, plate, low_lamp = (MID, TOP), (LAMP, TOP), (MID, G), (LAMP, G)
        phrase_x, value_x = MID + 0.5, LAMP + 0.5
        # Места подписей: фраза и значение над верхним стендом, фраза и значение под полом у нижнего.
        at = {"top_phrase": (phrase_x, TOP - 1.75), "top_value": (value_x, TOP - 0.85),
              "low_phrase": (phrase_x, 42.75), "low_value": (value_x, 43.6)}
        shown = {}

        def tags(**changes):
            """setup с подписями кадра: место → (текст, цвет) или None — убрать."""
            for place, value in changes.items():
                if value is None:
                    shown.pop(place, None)
                else:
                    shown[place] = value
            return {"tags": [{"at": list(at[place]), "text": text, "color": color}
                             for place, (text, color) in shown.items()]}

        def settle(cell, want, limit=7.0, step=0.2):
            """Ждём, пока лампа (датчик, плитка) в клетке cell не станет want, — подпись меняется в тот же миг,
            а не после паузы. Возвращает (ack, сколько ждали)."""
            ack, waited = tim.act([{"wait": 0.05}]), 0.05
            while lit(ack, cell) != want and waited < limit:
                ack = tim.act([{"wait": step}])
                waited += step
            return ack, waited

        yes, no = ("ПРАВДА = 1", C_TRUE), ("ЛОЖЬ = 0", C_FALSE)

        def view(kind, smooth=1.2):
            """Камера: wide — оба стенда; top и low — наезд на верхний или нижний стенд. Наезд работает
            только в широком кадре: в узком PD.cam держит зум 3 и центр площадки."""
            at, zoom = {"wide": ((cls.CENTER, cls.CAM_Y), 3.2), "top": ((cls.CENTER, 37.2), 3.9),
                        "low": ((cls.CENTER, 39.4), 3.9)}[kind]
            PD.cam(tim, at=at, zoom=zoom, smooth=smooth)

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(tim_x)],
                            "give": [[TIM, I["EMBER"], 1], [TIM, I["SIGNAL_LAMP"], 1], [TIM, I["PLATE"], 1]]}},
                 {"wait": 0.3},
                 {"setup": {"build": [[EMB, TOP, "Ember", 0, GREEN], [MID, TOP, "Sensor", 0], [LAMP, TOP, "SignalLamp"]]}},
                 {"setup": {"machine_set": [[EMB, TOP, {"coal": 8}]]}}, {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        view("wide", smooth=0)
        names_y = TOP - 0.85
        ack = tim.act([{"setup": {"tags": [{"at": [EMB + 0.5, names_y], "text": "огонёк", "color": C_NOTE},
                                           {"at": [MID + 0.5, names_y], "text": "датчик дня", "color": C_NOTE},
                                           {"at": [LAMP + 0.5, names_y], "text": "лампа", "color": C_NOTE}]}},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("день: датчик и верхняя лампа", lit(ack, sensor), lit(ack, top_lamp))

        # 1. Фраза «Сейчас день»: днём лампа горит — правда, единица.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        tim.act([{"setup": tags(top_phrase=("«Сейчас день»", C_NOTE))}])
        S.say(tim, "t01b", pause=0.3)
        ack = tim.act([{"setup": tags(top_value=("ПРАВДА", C_TRUE))}, {"wait": 0.05}])
        S.mark(tim, "день", ack)
        view("top")
        S.say(tim, "n01", pause=0.4, mid=[(0.80 * S.dur["n01"], tags(top_value=yes))])

        # 2. Ночь: та же фраза стала ложью — лампа гаснет сама. Утром снова горит.
        ack = tim.act([{"setup": {"time_lapse": {"to": 0.72, "sec": 5.0}}}, {"wait": 0.05}])
        S.mark(tim, "ночь", ack)
        view("wide", smooth=2.0)
        S.say(tim, "t01c", pause=0.0, block=False)
        ack, waited = settle(top_lamp, False)
        S.note("ночь: датчик и верхняя лампа, лампа погасла через", lit(ack, sensor), lit(ack, top_lamp), round(waited, 1))
        tim.act([{"setup": tags(top_value=("ЛОЖЬ", C_FALSE))}, {"wait": max(0.3, 5.3 - waited)}])
        S.say(tim, "k02", pause=0.2)
        S.say(tim, "n02", pause=0.3, mid=[(0.30 * S.dur["n02"], tags(top_value=no))])
        ack = tim.act([{"setup": {"time_lapse": {"to": 0.30, "sec": 5.0}}}, {"wait": 0.05}])
        S.mark(tim, "утро", ack)
        ack, waited = settle(top_lamp, True)
        S.note("утро: датчик и верхняя лампа, лампа зажглась через", lit(ack, sensor), lit(ack, top_lamp), round(waited, 1))
        tim.act([{"setup": tags(top_value=yes)}])
        S.say(tim, "k02b", pause=0.2)
        tim.act([{"wait": max(0.3, 5.1 - waited - S.dur["k02b"])}])

        # 3. Фраза «На плитке стоит котик»: второй стенд Тим ставит сам, проверяет Кир.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "плитка", ack)
        view("low")
        S.say(tim, "t02", pause=0.0, block=False)
        began = S.vo[-1][1]
        tim.act([{"setup": tags(low_phrase=("«На плитке стоит котик»", C_NOTE))}])
        if not EP.place(S, tim, (EMB, G), I["EMBER"]):
            S.note("нижний огонёк поставил режиссёр")
        tim.act([{"setup": {"build": [[EMB, G, "Ember", 0, GREEN]]}},        # носик вправо, зелёный луч
                 {"setup": {"machine_set": [[EMB, G, {"coal": 8}]]}}])
        if not EP.place(S, tim, low_lamp, I["SIGNAL_LAMP"]):
            S.note("нижнюю лампу поставил режиссёр")
            tim.act([{"setup": {"build": [[LAMP, G, "SignalLamp"]]}}])
        ack = tim.act([{"wait": 0.4}])
        S.note("луч идёт прямо: нижняя лампа горит", lit(ack, low_lamp))
        if not EP.place(S, tim, plate, I["PLATE"]):
            S.note("плитку поставил режиссёр")
            tim.act([{"setup": {"build": [[MID, G, "Plate"]]}}])
        ack = tim.act([{"goto": [tim_x, G], "max": 8}, {"face": 1}, {"wait": 0.3}])
        S.note("плитка стоит, нижняя лампа погасла", list(EP.machines(tim, (EMB, G, LAMP, G)).values()),
               not lit(ack, low_lamp))
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.1, S.dur["t02"] + 0.2 - spent)}, {"setup": tags(low_value=no)}])
        S.say(tim, "t02b", pause=0.9)          # облачко Тима гаснет до шага Кира: крючок без чужих слов
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "встал", ack)
        seen = {}
        EP.both(lambda: kir.soft([{"goto": [MID, G], "max": 6}, {"face": -1}]),
                lambda: seen.update(on=settle(low_lamp, True, limit=4.0)))
        ack = tim.act([{"setup": tags(low_value=yes)}, {"wait": 0.05}])
        S.mark(tim, "горит", ack)                 # кадр превью: Кир на плитке, лампа горит, облачка ещё нет
        tim.act([{"wait": 0.7}])
        S.note("Кир на плитке: плитка и лампа, зажглась через", lit(seen["on"][0], plate), lit(seen["on"][0], low_lamp),
               round(seen["on"][1], 1))
        S.say(tim, "k03", pause=0.3)
        EP.both(lambda: kir.soft([{"goto": [cls.KIR_X, G], "max": 6}, {"face": -1}]),
                lambda: seen.update(off=settle(low_lamp, False, limit=4.0)))
        tim.act([{"setup": tags(low_value=no)}])
        S.note("Кир сошёл: плитка и лампа, погасла через", lit(seen["off"][0], plate), lit(seen["off"][0], low_lamp),
               round(seen["off"][1], 1))
        S.say(tim, "k04", pause=0.4)

        # 4. Вопрос и просьба: не высказывания. «Два плюс два — пять» — высказывание, но ложное.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вопрос", ack)
        none = ("ни правда, ни ложь", C_NONE)
        S.say(tim, "k05", pause=0.2, mid=[(0.55 * S.dur["k05"], tags(low_phrase=("«Который час?»", C_NOTE), low_value=none))])
        S.say(tim, "t03", pause=0.3)
        S.say(tim, "k06", pause=0.2, mid=[(0.45 * S.dur["k06"], tags(low_phrase=("«Тим, встань на плитку!»", C_NOTE)))])
        S.say(tim, "t04", pause=0.3)
        S.say(tim, "n03", pause=0.4, mid=[(0.38 * S.dur["n03"], tags(low_phrase=("«2 + 2 = 5»", C_NOTE), low_value=None)),
                                          (0.80 * S.dur["n03"], tags(low_value=no))])
        tim.act([{"setup": tags(low_phrase=("«На плитке стоит котик»", C_NOTE), low_value=no)}])

        # 5. Проверка: датчик переключён на «НОЧЬ». Днём фраза «Сейчас ночь» — ложь, ночью — правда.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        view("wide")
        S.say(tim, "n04", pause=0.3, mid=[(0.62 * S.dur["n04"], tags(top_phrase=("«Сейчас ночь»", C_NOTE),
                                                                    top_value=("?", C_NOTE)))])
        S.say(tim, "k07", pause=0.3)
        # ПКМ достаёт на 5,6 клетки: Тим встаёт под датчик, переключает его сам и возвращается.
        tim.act([{"goto": [MID - 1, G], "max": 6}])
        ack = tim.act([{"turn": list(sensor), "n": 1}, {"wait": 0.3}])
        mode = (EP.machines(tim, (MID, TOP, MID, TOP)).get(sensor) or {}).get("dir")
        if mode != 1:
            S.note("датчик переключил режиссёр, было", mode)
            ack = tim.act([{"setup": {"build": [[MID, TOP, "Sensor", 1]]}}, {"wait": 0.3}])
        S.mark(tim, "переключил", ack)
        S.note("датчик «НОЧЬ» днём: датчик и лампа", lit(ack, sensor), lit(ack, top_lamp))
        tim.act([{"setup": tags(top_value=no)}, {"goto": [tim_x, G], "max": 6}, {"face": 1}, {"wait": 0.3}])
        S.say(tim, "n05", pause=0.0, block=False)
        tim.act([{"wait": 0.45 * S.dur["n05"]}, {"setup": {"time_lapse": {"to": 0.72, "sec": 5.0}}}])
        ack, waited = settle(top_lamp, True)
        S.note("датчик «НОЧЬ» ночью: датчик и лампа, зажглась через", lit(ack, sensor), lit(ack, top_lamp), round(waited, 1))
        tim.act([{"setup": tags(top_value=yes)}])
        S.say(tim, "k08", pause=0.4)
        tim.act([{"wait": max(0.6, 5.6 - waited - S.dur["k08"])}])

        # 6. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i10"] = I10

# ------------------------------------------------------------------ I11. И, ИЛИ, НЕ
class I11:
    """И, ИЛИ, НЕ на двери из лучей. Всё в кадре — настоящая механика: дверь на луче открыта, пока в неё бьёт луч.
    «И» — два рычага подряд на одном луче; «ИЛИ» — два луча в одну створку, у каждого свой рычаг; «НЕ» — заслонка,
    которую рычаг запирает лучом в бок. Рычаги котики щёлкают сами (E с соседней клетки). Между опытами стенд
    перестраивает режиссёр — этот кусок вырезан монтажом (CUT). Рисунок съёмки — только табло: строка таблицы
    заполняется в тот миг, когда котики проверили это сочетание рычагов."""

    SERIES = "informatics"
    TITLE = ("И, ИЛИ, НЕ: из каких слов собран компьютер?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("И, ИЛИ, НЕ —", "ТРИ СЛОВА ЛОГИКИ")
    EMB, A, B, DOOR, CHEST, WALL = 361, 363, 365, 368, 369, 370
    KIR_X = 364                          # между рычагами: до обоих достаёт клавишей E
    CENTER = 365.0
    CAM_Y = 38.4
    BOARD = (362.8, 34.2)                # табло над стендом, выше облачков
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, за дверью мой пирог! Как её открыть?"),
        "t01": ("t", "Двумя рычагами. Она откроется, когда включён первый И второй."),
        "k02": ("k", "Включаю первый… Закрыто!"),
        "k03": ("k", "Тогда только второй… Опять закрыто!"),
        "t02": ("t", "А теперь оба сразу!"),
        "k04": ("k", "Открылась! Пирог, я иду!"),
        "n01": ("n", "Это логическое «И». Ответ «да» — только когда верны оба условия. Луч идёт через рычаги "
                     "по очереди: выключен хоть один — и луч не дойдёт."),
        "t03": ("t", "А сюда пусть входит любой из нас. Каждому — свой луч и свой рычаг."),
        "t04": ("t", "Мой рычаг — открыто."),
        "k05": ("k", "И мой — открыто!"),
        "n02": ("n", "Проверь себя: что будет, если включить оба?"),
        "k06": ("k", "Хватает и одного. Значит, откроется!"),
        "n03": ("n", "Это логическое «ИЛИ». Ответ «да», когда верно хотя бы одно условие. Оба — тоже «да»."),
        "t05": ("t", "А этот рычаг — замок. Он светит заслонке в бок и запирает луч."),
        "k07": ("k", "Сейчас проверю!"),
        "t06": ("t", "Включил — закрылась! Выключил — открылась."),
        "n04": ("n", "Это логическое «НЕ». Оно переворачивает ответ: было «да» — стало «нет»."),
        "n05": ("n", "Запомни. «И» — когда верны оба. «ИЛИ» — когда хотя бы одно. «НЕ» переворачивает ответ. "
                     "Из этих трёх слов собрана вся логика компьютера."),
    }
    TTS_TEXT = {
        "n01": "Это логическое И. Ответ «да» — только когда верны оба условия. Луч идёт через рычаги по очереди: "
               "выключен хоть один — и луч не дойдёт.",
        "n03": "Это логическое ИЛИ. Ответ «да», когда верно хотя бы одно условие. Оба — тоже «да».",
        "n04": "Это логическое НЕ. Оно переворачивает ответ: было «да» — стало «нет».",
        "n05": "Запомни. И — когда верны оба. ИЛИ — когда хотя бы одно. НЕ — переворачивает ответ. "
               "Из этих трёх слов собрана вся логика компьютера.",
    }
    # Стенд между опытами перестраивает режиссёр: эти куски вырезаны.
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "t01": ["Она откроется", "когда включён"],
        "n01": [(0.6, "это логическое «И»"), ("только когда", "«да» — когда верны оба"),
                ("Луч идёт", "луч идёт через оба рычага"), ("выключен хоть", "выключен один — луча нет")],
        "n02": [(1.0, "оба сразу? хм…", "k")],
        "n03": [(0.6, "это логическое «ИЛИ»"), ("когда верно", "«да» — хватит и одного", "k")],
        "n04": [(0.6, "это логическое «НЕ»"), ("было «да»", "было «да» — стало «нет»")],
    }
    CUT = [("старт", 0, "перестройка1", 0, {"hold": 2.5}), ("или", 0, "перестройка2", 0, {}),
           ("не", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "И: нужны оба рычага"), ("или", "ИЛИ: хватит одного"), ("не", "НЕ: рычаг-замок"),
                ("вывод", "Что запомнить")]
    HOOK = ("оба", -20, 130)             # Кир включает второй рычаг — дверь открывается
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, 12.0, {"rows": [
            (0.9, "badge:И", "ВЕРНЫ ОБА УСЛОВИЯ", "", 0, (255, 255, 255)),
            (3.6, "badge:ИЛИ", "ВЕРНО ХОТЯ БЫ ОДНО", "", 0, (255, 255, 255)),
            (6.2, "badge:НЕ", "ПЕРЕВОРАЧИВАЕТ ОТВЕТ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ДВА РЫЧАГА —", "ОДНА ДВЕРЬ!"],
        "hook_say": "Нужны оба рычага! Вот теперь открылась!",
        "hook_crop": (640, 440, 1.25),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "И, ИЛИ, НЕ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь три главных слова логики. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["И, ИЛИ, НЕ", "НА ЛУЧАХ!"], "b": ["ДВА РЫЧАГА —", "ОДНА ДВЕРЬ!"], "sticker": "НУЖНЫ ОБА!",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.80, 0.52), "sticker_shorts": (0.5, 0.62)},
        # Превью: A — оба рычага включены, дверь открыта; B — таблица «И» с зелёной единицей в последней строке.
        # 0,9 с после метки: вспышка клетки уже погасла, облачка ещё нет.
        "thumb_a_at": ("открылась", 0.9), "thumb_a_crop": (700, 470, 1.6),
        "thumb_b_at": ("открылась", 0.9), "thumb_b_crop": (614, 165, 2.4),
        "yt_title": "И, ИЛИ, НЕ: из каких слов собран компьютер? Дверь из лучей | Мур-Глитч",
        "yt_alt": ["Логические И, ИЛИ, НЕ на двери и рычагах: как думает компьютер",
                   "Почему дверь не открывается одним рычагом? Логика для любопытных"],
        "yt_about": [
            "За дверью лежит пирог, а дверь открывается лучом. Тим и Кир в игре «Мур-Глитч» собирают три замка. "
            "Первый открывается, только когда включены оба рычага, — это логическое «И». Второму хватает любого из двух — "
            "это «ИЛИ». А третий рычаг дверь запирает — это «НЕ».",
            "Дверь, рычаги, огоньки и заслонка в ролике настоящие — так они работают в игре. Таблицу над стендом "
            "мы нарисовали: строка появляется, когда котики проверили это сочетание рычагов. Перестройку стенда "
            "между опытами вырезали.",
        ],
        "yt_remember": ["«И» даёт «да», только когда верны оба условия;",
                        "«ИЛИ» даёт «да», когда верно хотя бы одно — оба тоже годятся;",
                        "«НЕ» переворачивает ответ;",
                        "из этих трёх действий собрана вся логика компьютера."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "логика для детей", "и или не",
                    "логические операции", "конъюнкция", "дизъюнкция", "таблица истинности", "как думает компьютер",
                    "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #логика",
        "yt_home": "Попробуй дома: придумай правило с «И» — например, «гулять можно, когда сделаны задания И нет дождя». "
                   "А теперь замени «И» на «ИЛИ». Что изменилось?",
        "yt_shorts": "Два рычага — одна дверь! Что такое И, ИЛИ, НЕ",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        EMB, A, B, DOOR, CHEST, WALL = cls.EMB, cls.A, cls.B, cls.DOOR, cls.CHEST, cls.WALL
        tim_x = EMB - 1 if portrait else EMB - 2
        stone, air, door_tile = T["STONE"], T["AIR"], T["LIGHT_DOOR"]
        bx, by = cls.BOARD
        yes, no = "#3FA35B", "#D9534F"

        def door_open(ack=None):
            """Открыта ли створка: тайл двери сменился на «открыта»."""
            return EP.tile(tim, (DOOR, G)) == T["LIGHT_DOOR_OPEN"]

        def flip(cat, cell, want, stand=None):
            """Котик щёлкает рычаг клавишей E; если нажатие не дошло — ставит режиссёр (и пишет в журнал)."""
            acts = [{"goto": [stand, G], "max": 6}] if stand is not None else []
            acts += [{"use": list(cell), "key": 69}, {"wait": 0.25}]
            if cat is tim:
                ack = tim.act(acts)
            else:
                cat.soft(acts)
                ack = tim.act([{"wait": 0.15}])
            for _try in range(4):
                if lit(ack, cell) == want:
                    return tim.act([{"wait": 0.2}])
                ack = tim.act([{"wait": 0.25}])
            S.note("рычаг поставил режиссёр", list(cell), want)
            return tim.act([{"setup": {"machine_set": [[cell[0], cell[1], {"on": want}]]}}, {"wait": 0.3}])

        results = {}

        def table(title, head, rows, mark_row=None):
            """Новое табло опыта: столбцы входов заполнены, столбец ответа пуст."""
            results.clear()
            spec = {"id": "t", "at": [bx, by], "cell": [18, 11], "title": title, "head": head, "cells": rows,
                    "ink": [], "grow": 0.6}
            spec["row"] = mark_row
            return {"board": [spec]}

        def answer(row, col, value):
            """Строка проверена: ответ в столбце col — зелёная единица или красный ноль."""
            results[row] = value
            return {"board": [{"id": "t", "set": [[row, col, 1 if value else 0]], "row": row,
                               "ink": [[r, col, yes if v else no] for r, v in results.items()]}]}

        def names(rows):
            return {"tags": [{"at": [x + 0.5, y], "text": text, "color": C_NOTE} for x, y, text in rows]}

        def doing(key, action, lead=0.4, pause=0.2):
            """Котик говорит и делает сразу: реплика звучит, через lead секунд — действие, потом остаток реплики
            и пауза. Так кадр под репликой не стоит, а слова не отстают от дела."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]
            tim.act([{"wait": lead}])
            action()
            now = tim.act([{"wait": 0.05}])["end_frame"]
            rest = S.dur[key] + pause - (now - begin) / 30.0
            if rest > 0.03:
                tim.act([{"wait": rest}])

        EP.prepare(tim, kir)
        kir.act([{"goto": [B + 1, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Кладовая с пирогом: дверь на луче в две клетки, каменная шапка, задняя стенка, сундук.
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(tim_x)],
                            "set": [[DOOR, G - 2, stone], [CHEST, G - 2, stone], [WALL, G - 2, stone], [WALL, G - 1, stone],
                                    [WALL, G, stone], [DOOR, G - 1, door_tile], [DOOR, G, door_tile]]}}, {"wait": 0.3},
                 {"setup": {"build": [[CHEST, G, "Chest"], [EMB, G, "Ember", 0, GREEN], [A, G, "Lever"], [B, G, "Lever"]]}},
                 {"setup": {"machine_set": [[EMB, G, {"coal": 8}], [A, G, {"on": False}], [B, G, {"on": False}]],
                            "stock": [[CHEST, G, I["PIE"], 3]]}}, {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=3.2, smooth=0)
        lever_tags = [(A, 42.75, "A"), (B, 42.75, "B"), (CHEST, 42.75, "пирог")]
        ack = tim.act([{"setup": names(lever_tags)}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: рычаги и дверь", lit(ack, (A, G)), lit(ack, (B, G)), door_open())

        # 1. «И»: два рычага подряд на одном луче.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2, mid=[(0.3 * S.dur["t01"], table("первый И второй", ["A", "B", "дверь"],
                                                                     [[0, 0, ""], [0, 1, ""], [1, 0, ""], [1, 1, ""]]))])
        tim.act([{"setup": answer(0, 2, False)}, {"wait": 0.4}])
        kir.soft([{"goto": [cls.KIR_X, G], "max": 6}, {"face": -1}])
        seen = {}

        def only_first():
            flip(kir, (A, G), True)
            seen["first"] = door_open()
            tim.act([{"setup": answer(2, 2, seen["first"]), "dur": 0}])

        def only_second():
            flip(kir, (A, G), False)
            kir.soft([{"face": 1}])
            flip(kir, (B, G), True)
            seen["second"] = door_open()
            tim.act([{"setup": answer(1, 2, seen["second"]), "dur": 0}])

        doing("k02", only_first)
        doing("k03", only_second, lead=0.2)
        first, second = seen["first"], seen["second"]
        S.note("И: только первый, только второй — дверь открыта", first, second)
        S.say(tim, "t02", pause=0.1)
        kir.soft([{"face": -1}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "оба", ack)
        flip(kir, (A, G), True)
        opened = door_open()
        S.note("оба рычага: дверь открыта", opened)
        ack = tim.act([{"setup": answer(3, 2, opened)}, {"wait": 0.05}])
        S.mark(tim, "открылась", ack)           # кадр превью: дверь открыта, строка таблицы заполнена, облачка нет
        tim.act([{"wait": 1.0}])
        S.say(tim, "k04", pause=0.0, block=False)
        kir.soft([{"goto": [CHEST, G], "max": 8}, {"face": -1}])
        tim.act([{"wait": max(0.3, S.dur["k04"] - 1.0)}])
        S.say(tim, "n01", pause=0.4)
        kir.soft([{"goto": [B + 1, G], "max": 8}, {"face": -1}])
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "перестройка1", ack)

        # 2. «ИЛИ»: два луча в одну створку, у каждого свой рычаг. Перестройка — за склейкой.
        tim.act([{"setup": {"unbuild": [[B, G]], "board": False}}, {"wait": 0.1},
                 {"setup": {"build": [[EMB, G - 1, "Ember", 0, GREEN], [B, G - 1, "Lever"]]}},
                 {"setup": {"machine_set": [[EMB, G - 1, {"coal": 8}], [A, G, {"on": False}], [B, G - 1, {"on": False}]]}},
                 {"setup": dict(names([(A, 42.75, "A"), (B, 42.75, "B"), (CHEST, 42.75, "пирог")]),
                            **table("первый ИЛИ второй", ["A", "B", "дверь"], [[0, 0, ""], [0, 1, ""], [1, 0, ""], [1, 1, ""]]))},
                 {"wait": 0.8}])
        ack = tim.act([{"setup": answer(0, 2, door_open())}, {"wait": 0.3}])
        S.mark(tim, "или", ack)
        S.say(tim, "t03", pause=0.2)
        flip(tim, (A, G), True, stand=A - 1)
        first = door_open()
        tim.act([{"setup": answer(2, 2, first)}])
        S.say(tim, "t04", pause=0.2)
        flip(tim, (A, G), False)
        flip(kir, (B, G - 1), True, stand=B)
        second = door_open()
        S.note("ИЛИ: только первый, только второй — дверь открыта", first, second)
        tim.act([{"setup": answer(1, 2, second)}])
        S.say(tim, "k05", pause=0.3)
        S.say(tim, "n02", pause=0.2)
        S.say(tim, "k06", pause=0.2)
        flip(tim, (A, G), True)
        both_on = door_open()
        S.note("ИЛИ, оба рычага: дверь открыта", both_on)
        tim.act([{"setup": answer(3, 2, both_on)}, {"goto": [tim_x, G], "max": 6}, {"face": 1}])
        S.say(tim, "n03", pause=0.4)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "перестройка2", ack)

        # 3. «НЕ»: заслонка на луче, рычаг сверху светит ей в бок и запирает проход.
        kir.soft([{"goto": [B + 1, G], "max": 6}, {"face": -1}])
        tim.act([{"setup": {"unbuild": [[A, G], [B, G - 1], [EMB, G - 1]], "board": False}}, {"wait": 0.1},
                 {"setup": {"build": [[cls.KIR_X, G, "Shutter", 0, 0], [cls.KIR_X, G - 2, "Ember", 1, GREEN],
                                      [cls.KIR_X, G - 1, "Lever"]]}},
                 {"setup": {"machine_set": [[cls.KIR_X, G - 2, {"coal": 8}], [cls.KIR_X, G - 1, {"on": False}]]}},
                 {"setup": dict(names([(cls.KIR_X, 42.75, "заслонка «НЕ»"), (CHEST, 42.75, "пирог")]),
                            **table("НЕ включён", ["рычаг", "дверь"], [[0, ""], [1, ""]]))},
                 {"wait": 0.8}])
        ack = tim.act([{"setup": answer(0, 1, door_open())}, {"wait": 0.3}])
        S.mark(tim, "не", ack)
        S.note("НЕ, рычаг выключен: дверь открыта", door_open())
        S.say(tim, "t05", pause=0.2)
        S.say(tim, "k07", pause=0.2)
        lock = (cls.KIR_X, G - 1)
        # Рычаг щёлкает Кир, стоя прямо под ним, а говорит Тим: облачко Кира закрыло бы рычаг.
        flip(kir, lock, True, stand=cls.KIR_X)
        closed = not door_open()
        S.note("НЕ, рычаг включён: дверь закрыта", closed)
        tim.act([{"setup": answer(1, 1, not closed)}])
        S.say(tim, "t06", pause=0.0, block=False)
        tim.act([{"wait": 0.55 * S.dur["t06"]}])
        flip(kir, lock, False)
        S.note("НЕ, рычаг снова выключен: дверь открыта", door_open())
        tim.act([{"setup": {"board": [{"id": "t", "row": 0}]}}, {"wait": max(0.3, 0.45 * S.dur["t06"] - 0.6)}])
        S.say(tim, "n04", pause=0.4)

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i11"] = I11


# ------------------------------------------------------------------ I13. ТАБЛИЦА ИСТИННОСТИ
class I13:
    """Таблица истинности на замке с ловушкой. Всё в кадре — настоящая механика: луч идёт через два рычага подряд
    и заслонку «НЕ», которую запирает третий рычаг; дверь на луче открыта только при «первый и второй включены,
    третий выключен». Сначала Кир гадает (третий рычаг включён с самого начала — он его не трогает, и ничего
    не выходит). Потом котики перебирают все восемь сочетаний в порядке двоичного счёта: третий рычаг щёлкает Тим,
    стоя под ним, первый и второй — Кир. Ответ в строку табло ставится по настоящему состоянию двери."""

    SERIES = "informatics"
    TITLE = ("Как проверить замок и не пропустить ни одного случая?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ВОСЕМЬ ПОПЫТОК —", "И КОД НАШ!")
    EMB, A, B, C, DOOR, CHEST, WALL = 360, 362, 364, 366, 368, 369, 370
    KIR_X = 363                          # между первым и вторым рычагом: до обоих достаёт клавишей E
    CENTER = 364.6
    CAM_Y = 37.6
    BOARD = (362.75, 31.9)               # восемь строк над стендом, выше облачков
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, тут уже три рычага! Какие включить?"),
        "t01": ("t", "Секрет! Попробуй угадать."),
        "k02": ("k", "Первый — нет. Второй — нет. Оба — тоже нет!"),
        "t02": ("t", "А третий ты не трогал. Не гадай — перебирай по порядку."),
        "n01": ("n", "Котики идут по таблице сверху вниз. Третий рычаг щёлкают на каждом шаге, второй — через раз, "
                     "первый — всего один раз. Восемь строк — и ни один случай не пропущен."),
        "k03": ("k", "Вот она! Первый и второй включены, а третий — нет!"),
        "n02": ("n", "Такая таблица называется таблицей истинности. В ней записаны все случаи до одного. "
                     "Для трёх рычагов их восемь, и дверь открыта только в одном."),
        "n03": ("n", "Проверь себя: сколько строк будет, если добавить четвёртый рычаг?"),
        "k04": ("k", "Каждый рычаг удваивает таблицу… Шестнадцать!"),
        "n04": ("n", "Верно. Один вход — две строки, два — четыре, три — восемь, четыре — шестнадцать."),
        "n05": ("n", "Запомни. Таблица истинности перебирает все наборы входов по порядку. "
                     "Каждый новый вход удваивает число строк."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "t02": ["Не гадай"],
        "n02": [(0.6, "это таблица истинности"), ("Для трёх", "три рычага — восемь случаев"),
                ("и дверь открыта", "а дверь открыта в одном!")],
        "n03": [(1.2, "а с четвёртым рычагом?")],
        "n04": [(0.5, "каждый вход удваивает строки"), ("три — восемь", "три входа — 8, четыре — 16")],
    }
    CUT = [("старт", 0, "перебор", 0, {"hold": 2.5}), ("перебор", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Три рычага и одна дверь"), ("перебор", "Перебираем по порядку"),
                ("нашли", "Что такое таблица истинности"), ("проверка", "Проверь себя"), ("вывод", "Что запомнить")]
    HOOK = ("открылась", -75, 135)       # шаг перебора «первый и второй включены, третий нет» — дверь открывается
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, 10.6, {"rows": [
            (0.9, "bits", "ВСЕ СЛУЧАИ — ПО ПОРЯДКУ", "", 0, (255, 255, 255)),
            (4.9, "badge:×2", "НОВЫЙ ВХОД — СТРОК ВДВОЕ БОЛЬШЕ", "", 0, (255, 255, 255)),
            (7.4, "badge:8", "ТРИ ВХОДА — ВОСЕМЬ СТРОК", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ВОСЕМЬ ПОПЫТОК —", "И КОД НАШ!"],
        "hook_say": "Перебираем по порядку — и дверь открылась!",
        "hook_crop": (640, 400, 1.15),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПЕРЕБИРАЙ ПО ПОРЯДКУ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как не пропустить ни одного случая. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ТРИ РЫЧАГА —", "ВОСЕМЬ СЛУЧАЕВ!"], "b": ["НЕ ГАДАЙ —", "ПЕРЕБИРАЙ!"], "sticker": "КОД НАЙДЕН!",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.80, 0.52), "sticker_shorts": (0.5, 0.68)},
        # Превью: A — стенд с открытой дверью после перебора; B — таблица с единственной зелёной единицей.
        "thumb_a_at": ("нашли", 0.9), "thumb_a_crop": (700, 500, 1.6),
        "thumb_b_at": ("нашли", 0.9), "thumb_b_crop": (636, 140, 2.0),
        "yt_title": "Как проверить замок и не пропустить ни одного случая? Таблица истинности | Мур-Глитч",
        "yt_alt": ["Три рычага и восемь попыток: зачем нужна таблица истинности",
                   "Не гадай — перебирай: как котики взломали замок с ловушкой"],
        "yt_about": [
            "На двери уже три рычага, и открывает её только одно сочетание. Кир гадает — и не угадывает. "
            "Тогда Тим и Кир в игре «Мур-Глитч» перебирают все сочетания по порядку и записывают ответы в таблицу. "
            "Восемь строк, и дверь открыта только в одной.",
            "Дверь, рычаги, огоньки и заслонка в ролике настоящие — так они работают в игре: третий рычаг — ловушка, "
            "он запирает луч. Таблицу над стендом мы нарисовали, но ответ в каждую строку записан по тому, открылась "
            "ли дверь на самом деле.",
        ],
        "yt_remember": ["таблица истинности перебирает все наборы входов по порядку;",
                        "для двух входов в ней четыре строки, для трёх — восемь;",
                        "каждый новый вход удваивает число строк;",
                        "перебор по порядку надёжнее угадывания: ни один случай не пропадёт."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "логика для детей",
                    "таблица истинности", "логические выражения", "кодовый замок", "перебор вариантов",
                    "двоичный счёт", "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #логика",
        "yt_home": "Попробуй дома: возьми три монетки и выложи все сочетания орлов и решек по порядку. "
                   "Получилось восемь? А с четырьмя монетками?",
        "yt_shorts": "Три рычага, восемь попыток — и дверь открыта!",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        EMB, A, B, C, DOOR, CHEST, WALL = cls.EMB, cls.A, cls.B, cls.C, cls.DOOR, cls.CHEST, cls.WALL
        tim_x = EMB - 1 if portrait else EMB - 2
        lever_a, lever_b, lever_c = (A, G), (B, G), (C, G - 1)
        stone, door_tile = T["STONE"], T["LIGHT_DOOR"]
        bx, by = cls.BOARD
        yes, no = "#3FA35B", "#D9534F"
        answers = {}

        door = (DOOR, G)
        OPEN = T["LIGHT_DOOR_OPEN"]

        def is_open():
            return door_open(tim, door)

        def row_set(row, value):
            """Строка проверена: в столбце «дверь» зелёная единица или красный ноль, строка подсвечена."""
            answers[row] = value
            return {"board": [{"id": "t", "set": [[row, 3, 1 if value else 0]], "row": row,
                               "ink": [[r, 3, yes if v else no] for r, v in answers.items()]}]}

        floor = [(A, 42.75, "A"), (B, 42.75, "B"), (C, 42.75, "C"), (CHEST, 42.75, "пирог")]

        def pointer(row, text=None):
            """Ярлык слева от таблицы у строки, о которой речь: «случай 3 из 8» (в узком кадре — «3 из 8»).
            Он шагает по строкам вместе с перебором — так кадр под рассказом не стоит. В узком кадре слева
            от таблицы всего 3,4 клетки: ярлык длиннее двенадцати знаков режется краем."""
            text = text or (f"{row + 1} из 8" if portrait else f"случай {row + 1} из 8")
            half = (len(text) * 3.9 + 4.0) / 32.0          # знак ярлыка — около 3,9 px, поля — по 2 px
            spot = {"at": [bx - 0.25 - half, by + (row + 0.5) * 10 / 16.0 + 0.1], "text": text, "color": C_NOTE}
            return {"tags": cell_tags(floor)["tags"] + [spot]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [B + 1, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Кладовая с пирогом и замок: два рычага подряд на луче, за ними заслонка «НЕ» с рычагом-ловушкой сверху.
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(tim_x)],
                            "set": [[DOOR, G - 2, stone], [CHEST, G - 2, stone], [WALL, G - 2, stone], [WALL, G - 1, stone],
                                    [WALL, G, stone], [DOOR, G - 1, door_tile], [DOOR, G, door_tile]]}}, {"wait": 0.3},
                 {"setup": {"build": [[CHEST, G, "Chest"], [EMB, G, "Ember", 0, GREEN], [A, G, "Lever"], [B, G, "Lever"],
                                      [C, G, "Shutter", 0, 0], [C, G - 2, "Ember", 1, GREEN], [C, G - 1, "Lever"]]}},
                 {"setup": {"machine_set": [[EMB, G, {"coal": 8}], [C, G - 2, {"coal": 8}], [A, G, {"on": False}],
                                            [B, G, {"on": False}], [C, G - 1, {"on": True}]],
                            "stock": [[CHEST, G, I["PIE"], 3]]}}, {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=3.2, smooth=0)
        ack = tim.act([{"setup": cell_tags(floor)}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: рычаги A, B, C и дверь", lit(ack, lever_a), lit(ack, lever_b), lit(ack, lever_c), is_open())

        # 1. Кир гадает: первый, второй, оба. Третий рычаг (ловушка) включён, и он его не трогает.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        kir.soft([{"goto": [cls.KIR_X, G], "max": 6}, {"face": -1}])
        S.say(tim, "k02", pause=0.0, block=False)
        began = S.vo[-1][1]
        tries = []
        for use, want in (([lever_a], {lever_a: True}), ([lever_a, lever_b], {lever_a: False, lever_b: True}),
                          ([lever_a], {lever_a: True, lever_b: True})):
            ack, tile = press(S, tim, kir, [], use, want, probe=door)
            tries.append(tile == OPEN)
            ack = tim.act([{"wait": 0.35}])
        S.note("Кир гадает: первый, второй, оба — дверь открыта", tries)
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.3, S.dur["k02"] + 0.3 - spent)}])
        S.say(tim, "t02", pause=0.3)

        # 2. Перебор по порядку двоичного счёта: 000, 001, 010 … 111. Тим встаёт под третий рычаг.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "перебор", ack)
        tim.act([{"goto": [C, G], "max": 8}, {"face": -1}])
        ack, tile = press(S, tim, kir, [lever_c], [lever_a, lever_b], {lever_a: False, lever_b: False, lever_c: False},
                          probe=door)
        rows = [[a, b, c, ""] for a in (0, 1) for b in (0, 1) for c in (0, 1)]
        tim.act([{"setup": {"board": [{"id": "t", "at": [bx, by], "cell": [14, 10], "title": "все восемь случаев",
                                       "head": ["A", "B", "C", "дверь"], "cells": rows, "grow": 0.9}]}, "dur": 0},
                 {"wait": 1.1}, {"setup": dict(row_set(0, tile == OPEN), **pointer(0)), "dur": 0}, {"wait": 0.4}])
        S.say(tim, "n01", pause=0.0, block=False)
        began = S.vo[-1][1]
        steps = [   # строка таблицы, что щёлкает Тим, что щёлкает Кир, какими рычаги должны стать
            (1, [lever_c], [], {lever_c: True}),
            (2, [lever_c], [lever_b], {lever_c: False, lever_b: True}),
            (3, [lever_c], [], {lever_c: True}),
            (4, [lever_c], [lever_b, lever_a], {lever_c: False, lever_b: False, lever_a: True}),
            (5, [lever_c], [], {lever_c: True}),
            (6, [lever_c], [lever_b], {lever_c: False, lever_b: True}),
            (7, [lever_c], [], {lever_c: True}),
        ]
        opened = [0] if answers.get(0) else []
        for row, tim_use, kir_use, want in steps:
            ack, tile = press(S, tim, kir, tim_use, kir_use, want, probe=door)
            value = tile == OPEN
            if value:
                opened.append(row)
            # Строка 110 — та самая: на ней задерживаемся подольше (это и крючок ролика).
            ack = tim.act([{"setup": dict(row_set(row, value), **pointer(row)), "dur": 0},
                           {"wait": 1.3 if row == 6 else 0.6}])
            if row == 6:
                S.mark(tim, "открылась", ack)
        S.note("перебор: дверь открыта в строках", opened)
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.3, S.dur["n01"] + 0.3 - spent)}])

        # 3. Возврат к найденной строке: третий рычаг снова выключен — дверь открыта, Кир идёт за пирогом.
        ack, tile = press(S, tim, kir, [lever_c], [], {lever_c: False}, probe=door)
        S.note("найденная строка 110: дверь открыта", tile == OPEN)
        found = dict({"board": [{"id": "t", "row": 6, "mark": [[6, 3]]}]},
                     **pointer(6, "открыта" if portrait else "дверь открыта"))
        ack = tim.act([{"setup": found, "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "нашли", ack)                 # кадр превью: дверь открыта, строка обведена, облачка нет
        tim.act([{"wait": 1.0}])
        S.say(tim, "k03", pause=0.0, block=False)
        tim.act([{"wait": 0.5 * S.dur["k03"]}])
        # Кир идёт за пирогом, а Тим возвращается на своё место: под рычагом его облачко закрыло бы стенд.
        EP.both(lambda: kir.soft([{"goto": [CHEST, G], "max": 8}, {"face": -1}]),
                lambda: tim.act([{"goto": [tim_x, G], "max": 10}, {"face": 1}]))
        tim.act([{"wait": max(0.3, 0.5 * S.dur["k03"] - 0.8)}])
        # «Все случаи до одного» — ярлык пробегает по всем восьми строкам; «только в одном» — встаёт у найденной.
        sweep = at_phrase(S, "n02", "В ней записаны", -0.2)
        S.say(tim, "n02", pause=0.4, mid=[
            (sweep + 0.3 * row, dict({"board": [{"id": "t", "row": row}]}, **pointer(row)), 0) for row in range(8)] + [
            (at_phrase(S, "n02", "и дверь открыта", -0.2), found, 0)])

        # 4. Проверка: четвёртый рычаг удвоит таблицу.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        S.say(tim, "n03", pause=0.2)
        S.say(tim, "k04", pause=0.3)
        powers = {"board": [{"id": "n", "at": [bx + 4.1, by + 1.6], "cell": [22, 10], "head": ["входов", "строк"],
                             "cells": [[1, 2], [2, 4], [3, 8], [4, 16]], "grow": 0.75 * S.dur["n04"], "row": None}]}
        S.say(tim, "n04", pause=0.5, mid=[(0.1 * S.dur["n04"], powers, 0)] + [
            (at_phrase(S, "n04", words, -0.2), {"board": [{"id": "n", "row": row}]}, 0)
            for row, words in enumerate(("Один вход", "два — четыре", "три — восемь", "четыре — шестнадцать"))])

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i13"] = I13


# ------------------------------------------------------------------ I14. ЗАКОНЫ ЛОГИКИ
class I14:
    """Законы логики: лишний рычаг и две разные схемы с одним ответом. Всё в кадре — настоящая механика.
    Первая схема — «первый ИЛИ (первый И второй)»: рычаг A пропускает сразу два луча, вдоль и поперёк (один огонёк
    светит в него сбоку, другой сверху); прямой луч идёт в лампу, а второй — через зеркало, рычаг B и ещё одно
    зеркало в ту же лампу снизу. Рычаг B ничего не меняет, и лишние четыре блока убирает режиссёр («лишнее убираем»).
    Вторая часть — закон де Моргана на двух стендах: слева одна заслонка «НЕ», которую запирают оба рычага
    (один лучом снизу через зеркало, другой сверху), справа две заслонки «НЕ» подряд. Котики ставят рычаги
    одинаково, и лампы горят одинаково во всех четырёх случаях. Рычаги котики щёлкают сами; стенды между
    частями перестраивает режиссёр — этот кусок вырезан. Ответы в табло — по настоящему состоянию ламп."""

    SERIES = "informatics"
    TITLE = ("Можно ли сделать схему проще?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ТРИ БЛОКА", "ВМЕСТО СЕМИ!")
    CENTER = 365.5
    CAM_Y = 37.8
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Смотри, какую схему я собрал! Семь блоков и два рычага!"),
        "t01": ("t", "Давай проверим, что делает каждый рычаг."),
        "k02": ("k", "Включаю второй… Не горит."),
        "k03": ("k", "Включаю первый — горит!"),
        "k04": ("k", "Выключаю второй… Всё равно горит!"),
        "t02": ("t", "Значит, второй рычаг ничего не решает. Лишнее убираем!"),
        "k05": ("k", "Три блока вместо семи — а работает так же!"),
        "n01": ("n", "У логики есть законы, как у арифметики. Вот один: условие «первый — или первый вместе "
                     "со вторым» — это просто «первый». По таким законам длинные условия заменяют короткими."),
        "n02": ("n", "А вот закон похитрее. Слева лампу гасит одна заслонка — стоит включить хоть один рычаг. "
                     "Справа заслонок две, у каждого рычага своя."),
        "n03": ("n", "Проверь себя: будут ли лампы хоть раз гореть по-разному?"),
        "k06": ("k", "Схемы-то разные… Проверим!"),
        "t03": ("t", "Включаем одинаково — и смотрим на лампы."),
        "k07": ("k", "Ни разу! Всегда одинаково!"),
        "n04": ("n", "Это закон де Моргана. «Неверно, что включён первый или второй» — то же самое, что "
                     "«не включён первый и не включён второй». Запись разная, а ответ один."),
        "n05": ("n", "Запомни. У логики есть законы. По ним сложную схему заменяют простой, "
                     "а работает она точно так же."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим]).
        # У двух стендов облачко котика закрыло бы рычаги, поэтому там заметка — подпись в точке (столбец, ряд).
        "n01": [(0.6, "законы? как в арифметике?", "k"), ("Вот один", "A или (A и B)…"),
                ("это просто", "…это просто A!", "k"), ("длинные условия", "длинное — на короткое!")],
        "n02": [("Слева лампу", "слева — одна заслонка", (362.5, 37.9)),
                ("стоит включить", "хватит любого рычага", (362.5, 37.9)),
                ("Справа заслонок", "справа две: у каждого своя", (368.5, 37.9))],
        "n03": [(1.0, "лампы — по-разному?", (365.5, 37.9))],
        "n04": [("«Неверно", "слева: НЕ (A ИЛИ B)", (362.5, 37.9)),
                ("то же самое", "справа: (НЕ A) И (НЕ B)", (368.5, 37.9)),
                ("Запись разная", "запись разная — ответ один", (365.5, 37.9))],
    }
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("две схемы", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Схема из семи блоков"), ("лишнее", "Лишний рычаг"), ("две схемы", "Две схемы — один ответ"),
                ("вывод", "Что запомнить")]
    HOOK = ("лишнее", -10, 135)          # лишние блоки исчезают один за другим, а лампа горит
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, 9.4, {"rows": [
            (0.9, "bits", "У ЛОГИКИ ЕСТЬ ЗАКОНЫ", "", 0, (255, 255, 255)),
            (3.0, "badge:7→3", "СЛОЖНОЕ ЗАМЕНЯЮТ ПРОСТЫМ", "", 0, (255, 255, 255)),
            (5.9, "bulb", "А РАБОТАЕТ ТАК ЖЕ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ТРИ БЛОКА", "ВМЕСТО СЕМИ!"],
        "hook_say": "Убрали четыре блока — а лампа горит!",
        "hook_crop": (640, 470, 1.35),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПРОЩЕ — ЗНАЧИТ ЛУЧШЕ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, что схему можно упростить по законам логики. Ставь лайк и подписывайся "
                     "на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ТРИ БЛОКА", "ВМЕСТО СЕМИ!"], "b": ["ДВЕ СХЕМЫ —", "ОДИН ОТВЕТ!"], "sticker": "ЛИШНЕЕ — УБРАТЬ!",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.66)},
        # Превью: A — схема из семи блоков, лампа горит; B — два стенда закона де Моргана, обе лампы горят.
        "thumb_a_at": ("семь", 0.9), "thumb_a_crop": (600, 500, 1.6),
        "thumb_b_at": ("две схемы", 1.2), "thumb_b_crop": (640, 500, 1.35),
        "yt_title": "Можно ли сделать схему проще? Законы логики и лишний рычаг | Мур-Глитч",
        "yt_alt": ["Три блока вместо семи: как упрощают схемы по законам логики",
                   "Закон де Моргана на лампах: две разные схемы горят одинаково"],
        "yt_about": [
            "Кир собрал схему из семи блоков и двух рычагов. Тим и Кир в игре «Мур-Глитч» проверяют каждый рычаг — "
            "и оказывается, что второй ничего не решает. Лишние блоки убирают, а лампа работает как раньше.",
            "Потом котики сравнивают две разные схемы и убеждаются, что их лампы всегда горят одинаково: это закон "
            "де Моргана. Огоньки, рычаги, зеркала, заслонки и лампы в ролике настоящие — так они работают в игре. "
            "Таблицу мы нарисовали, но ответы в ней записаны по настоящим лампам.",
        ],
        "yt_remember": ["у логики есть законы, как у арифметики;",
                        "по ним длинное условие заменяют коротким;",
                        "«неверно, что А или Б» — то же, что «не А и не Б» (закон де Моргана);",
                        "проверить, что две схемы равны, можно таблицей: перебрать все случаи."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "логика для детей", "законы логики",
                    "закон де Моргана", "упрощение выражений", "логические схемы", "таблица истинности",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #логика",
        "yt_home": "Попробуй дома: скажи по-другому фразу «неверно, что я устал или хочу спать». "
                   "Подсказка: получится «я не устал и…»",
        "yt_shorts": "Три блока вместо семи! Как упростить схему",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        tim_x = 360 if portrait else 359
        yes, no = "#3FA35B", "#D9534F"
        # Часть 1: лампа = A ИЛИ (A И B). Рычаг A в ряду 40 пропускает два луча — сбоку и сверху.
        side, top, lever_a = (361, G - 1), (362, G - 2), (362, G - 1)
        turn_1, lever_b, turn_2, lamp = (362, G), (364, G), (366, G), (366, G - 1)
        kir_x = 363                                   # достаёт до A (наискосок вверх) и до B (рядом)
        extra = [top, turn_1, lever_b, turn_2]        # четыре лишних блока
        board_1 = (362.5, 33.8)
        answers = {}

        def table(columns, at, title):
            answers.clear()
            count = len(columns) - 2
            rows = [[a, b] + [""] * count for a in (0, 1) for b in (0, 1)]
            return {"board": [{"id": "t", "at": list(at), "cell": [16, 11], "title": title, "head": columns,
                               "cells": rows, "grow": 0.6, "row": None, "ink": []}]}

        def row_set(row, values):
            """Строка проверена: в столбцах ответа зелёные единицы и красные нули."""
            answers[row] = list(values)
            ink = [[r, 2 + i, yes if v else no] for r, vals in answers.items() for i, v in enumerate(vals)]
            return {"board": [{"id": "t", "set": [[row, 2 + i, 1 if v else 0] for i, v in enumerate(values)],
                               "row": row, "ink": ink}]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [kir_x, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(tim_x)]}}, {"wait": 0.3},
                 {"setup": {"build": [[side[0], side[1], "Ember", 0, GREEN], [top[0], top[1], "Ember", 1, GREEN],
                                      [lever_a[0], lever_a[1], "Lever"], [turn_1[0], turn_1[1], "Mirror", 1],
                                      [lever_b[0], lever_b[1], "Lever"], [turn_2[0], turn_2[1], "Mirror", 0],
                                      [lamp[0], lamp[1], "SignalLamp"]]}},
                 {"setup": {"machine_set": [[side[0], side[1], {"coal": 8}], [top[0], top[1], {"coal": 8}],
                                            [lever_a[0], lever_a[1], {"on": False}], [lever_b[0], lever_b[1], {"on": False}]]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER - 1.5, cls.CAM_Y), zoom=3.2, smooth=0)
        ack = tim.act([{"setup": cell_tags([(lever_a[0], 42.75, "A"), (lever_b[0], 42.75, "B"), (lamp[0], 42.75, "лампа")])},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: рычаги A, B и лампа", lit(ack, lever_a), lit(ack, lever_b), lit(ack, lamp))

        # 1. Что делает каждый рычаг: 00 → 01 → 11 → 10. Лампа повторяет рычаг A.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2, mid=[(0.4 * S.dur["t01"], table(["A", "B", "лампа"], board_1, "что делает рычаг"))])
        tim.act([{"setup": row_set(0, [lit(ack, lamp)]), "dur": 0}, {"wait": 0.4}])
        seen = [lit(ack, lamp)]
        for row, key, use, want in ((1, "k02", lever_b, {lever_b: True}), (3, "k03", lever_a, {lever_a: True, lever_b: True}),
                                    (2, "k04", lever_b, {lever_a: True, lever_b: False})):
            press(S, tim, kir, [], [use], want)
            ack = tim.act([{"wait": 0.2}])           # лампа меняется на кадр позже рычага
            seen.append(lit(ack, lamp))
            ack = tim.act([{"setup": row_set(row, [lit(ack, lamp)]), "dur": 0}, {"wait": 0.05}])
            if row == 3:
                S.mark(tim, "семь", ack)           # кадр превью: все семь блоков, лампа горит
                tim.act([{"wait": 1.0}])
            S.say(tim, key, pause=0.3)
        S.note("лампа в строках 00, 01, 11, 10", seen)
        S.say(tim, "t02", pause=0.2)

        # 2. Лишние блоки убирает режиссёр, по одному. Лампа горит как раньше.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "лишнее", ack)
        for cell in extra:
            ack = tim.act([{"setup": {"unbuild": [list(cell)]}, "dur": 0}, {"wait": 0.5}])
        S.note("лишнее убрано: лампа горит", lit(ack, lamp))
        tim.act([{"setup": cell_tags([(lever_a[0], 42.75, "A"), (lamp[0], 42.75, "лампа")]), "dur": 0}, {"wait": 0.4}])
        after = []
        for want in (False, True):
            press(S, tim, kir, [], [lever_a], {lever_a: want})
            ack = tim.act([{"wait": 0.6}])
            after.append(lit(ack, lamp))
        S.note("три блока: рычаг A выключен, включён — лампа", after)
        S.say(tim, "k05", pause=0.3)
        S.say(tim, "n01", pause=0.4)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "перестройка", ack)

        # 3. Закон де Моргана: два стенда. Перестройка — за склейкой.
        left = {"main": (360, G - 1), "gate": (362, G - 1), "lamp": (364, G - 1), "low": (360, G), "a": (361, G),
                "turn": (362, G), "high": (362, G - 3), "b": (362, G - 2)}
        right = {"main": (366, G - 1), "gate_a": (367, G - 1), "gate_b": (369, G - 1), "lamp": (370, G - 1),
                 "high_a": (367, G - 3), "a": (367, G - 2), "high_b": (369, G - 3), "b": (369, G - 2)}
        embers = [left["main"], left["low"], left["high"], right["main"], right["high_a"], right["high_b"]]
        levers = [left["a"], left["b"], right["a"], right["b"]]
        build = [[left["main"][0], left["main"][1], "Ember", 0, GREEN], [left["gate"][0], left["gate"][1], "Shutter", 0, 0],
                 [left["lamp"][0], left["lamp"][1], "SignalLamp"], [left["low"][0], left["low"][1], "Ember", 0, GREEN],
                 [left["a"][0], left["a"][1], "Lever"], [left["turn"][0], left["turn"][1], "Mirror", 0],
                 [left["high"][0], left["high"][1], "Ember", 1, GREEN], [left["b"][0], left["b"][1], "Lever"],
                 [right["main"][0], right["main"][1], "Ember", 0, GREEN], [right["gate_a"][0], right["gate_a"][1], "Shutter", 0, 0],
                 [right["gate_b"][0], right["gate_b"][1], "Shutter", 0, 0], [right["lamp"][0], right["lamp"][1], "SignalLamp"],
                 [right["high_a"][0], right["high_a"][1], "Ember", 1, GREEN], [right["a"][0], right["a"][1], "Lever"],
                 [right["high_b"][0], right["high_b"][1], "Ember", 1, GREEN], [right["b"][0], right["b"][1], "Lever"]]
        kir.soft([{"goto": [368, G], "max": 8}, {"face": -1}])
        tim.act([{"setup": {"unbuild": [list(side), list(lever_a), list(lamp)], "board": False, "tags": []}}, {"wait": 0.1},
                 {"goto": [362, G], "max": 6}, {"face": 1},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[x, y, {"coal": 8}] for x, y in embers] + [[x, y, {"on": False}] for x, y in levers]}},
                 {"wait": 0.6}])
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=3.2, smooth=0)
        tim.act([{"setup": dict(cell_tags([(362, 42.75, "одна заслонка «НЕ»"), (368, 42.75, "две заслонки «НЕ»")]),
                            **table(["A", "B", "слева", "справа"], (363.5, 33.4), "лампы слева и справа")), "dur": 0},
                 {"wait": 0.9}])
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "две схемы", ack)
        both_lamps = [[lit(ack, left["lamp"]), lit(ack, right["lamp"])]]
        tim.act([{"setup": row_set(0, both_lamps[0]), "dur": 0}, {"wait": 0.3}])
        S.say(tim, "n02", pause=0.3)
        S.say(tim, "n03", pause=0.2)
        S.say(tim, "k06", pause=0.2)
        S.say(tim, "t03", pause=0.0, block=False)
        began = S.vo[-1][1]
        # Одинаковые щелчки на обоих стендах: Тим слева, Кир справа. 00 → 01 → 11 → 10.
        for row, name, state in ((1, "b", True), (3, "a", True), (2, "b", False)):
            want = {left[name]: state, right[name]: state}
            press(S, tim, kir, [left[name]], [right[name]], want)
            ack = tim.act([{"wait": 0.2}])
            pair = [lit(ack, left["lamp"]), lit(ack, right["lamp"])]
            both_lamps.append(pair)
            ack = tim.act([{"setup": row_set(row, pair), "dur": 0}, {"wait": 0.9}])
        S.note("лампы слева и справа в строках 00, 01, 11, 10", both_lamps)
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.2, S.dur["t03"] + 0.2 - spent)}])
        tim.act([{"setup": {"board": [{"id": "t", "row": None, "mark": [[r, c] for r in range(4) for c in (2, 3)]}]},
                  "dur": 0}, {"wait": 0.5}])
        S.say(tim, "k07", pause=0.3)
        S.say(tim, "n04", pause=0.4, mid=[(0.3, {"board": [{"id": "t", "title": "закон де Моргана"}]}, 0)])

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i14"] = I14


# ------------------------------------------------------------------ I16. ЛОГИЧЕСКИЕ ЭЛЕМЕНТЫ
class I16:
    """Логические элементы: из деталей «И», «ИЛИ», «НЕ» собирают схемы. Всё в кадре — настоящая механика.
    Первая схема — две детали: рычаг A на луче и заслонка «НЕ», которую запирает рычаг B: лампа горит при
    «первый и не второй». Вторая — пять деталей, «свет в коридоре» (исключающее ИЛИ): каждый рычаг пропускает
    два луча, вдоль и поперёк; луч рычага A идёт в лампу через заслонку «НЕ», которую держит рычаг B, и наоборот;
    зеркало сводит второй луч в ту же лампу сверху. Лампа горит, когда включён ровно один рычаг. Рычаги котики
    щёлкают сами, стенд между частями перестраивает режиссёр (вырезано). Ответы в табло — по настоящей лампе."""

    SERIES = "informatics"
    TITLE = ("Из чего сделан процессор?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ПРОЦЕССОР", "ИЗ ЛУЧЕЙ!")
    CENTER = 364.5
    CAM_Y = 37.8
    BOARD = (362.5, 33.6)
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, а из чего внутри сделан компьютер?"),
        "t01": ("t", "Из деталей «И», «ИЛИ» и «НЕ». Только очень маленьких."),
        "t01b": ("t", "Вот схема из двух таких деталей. Проверь её!"),
        "k02": ("k", "Первый включил — горит."),
        "k03": ("k", "Включил второй — погасла!"),
        "n01": ("n", "Лампа горит, когда включён первый рычаг и не включён второй. Здесь две детали: «И» и «НЕ». "
                     "Такие детали называют логическими элементами."),
        "t02": ("t", "А вот схема посложнее: свет в коридоре. Рычаги — на двух концах."),
        "t03": ("t", "Вошёл — включил."),
        "k04": ("k", "Вышел — выключил!"),
        "n02": ("n", "Проверь себя: сейчас включены оба рычага. Что будет, если Кир щёлкнет свой ещё раз?"),
        "k05": ("k", "Включённым останется один… Загорится!"),
        "n03": ("n", "Верно. Лампа горит, когда включён ровно один рычаг. Внутри этой схемы пять деталей: "
                     "две «НЕ», две «И» и одна «ИЛИ»."),
        "n04": ("n", "В настоящем процессоре таких деталей миллиарды, и бежит по ним не луч, а ток. "
                     "Но правила те же."),
        "n05": ("n", "Запомни. Логические элементы — это детали «И», «ИЛИ» и «НЕ». Из них, как из кубиков, "
                     "собирают любую схему — и целый компьютер."),
    }
    TTS_TEXT = {
        "t01": "Из деталей И, ИЛИ и НЕ. Только очень маленьких.",
        "n01": "Лампа горит, когда включён первый рычаг и не включён второй. Здесь две детали: И и НЕ. "
               "Такие детали называют логическими элементами.",
        "n03": "Верно. Лампа горит, когда включён ровно один рычаг. Внутри этой схемы пять деталей: "
               "две НЕ, две И и одна ИЛИ.",
        "n05": "Запомни. Логические элементы — это детали И, ИЛИ и НЕ. Из них, как из кубиков, "
               "собирают любую схему — и целый компьютер.",
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим]).
        # Пока речь о рычагах и лампах, облачко котика закрыло бы их: там заметка — подпись в стороне, в точке
        # (столбец, ряд); пара точек — для широкого и для вертикального кадра.
        "n01": [(0.6, "первый — да, второй — нет"), ("Здесь две детали", "две детали: «И» и «НЕ»"),
                ("Такие детали", "это логические элементы")],
        "n02": [("сейчас включены", "включены оба — темно", ((357.5, 39.6), (364.5, 31.9))),
                ("Что будет", "а если щёлкнуть ещё раз?", ((357.5, 39.6), (364.5, 31.9)))],
        "n03": [(0.5, "горит, когда включён один", ((357.5, 39.6), (364.5, 31.9))),
                ("Внутри этой", "внутри — пять деталей", ((357.5, 39.6), (364.5, 31.9))),
                ("две «НЕ»", "2 «НЕ», 2 «И» и 1 «ИЛИ»", ((357.5, 39.6), (364.5, 31.9)))],
        "n04": [(0.8, "миллиарды деталей?!", "k"), ("и бежит", "ток вместо луча, правила те же")],
    }
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("коридор", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Из чего сделан компьютер"), ("две детали", "Схема из двух деталей"),
                ("коридор", "Свет в коридоре: пять деталей"), ("миллиарды", "А в процессоре — миллиарды"),
                ("вывод", "Что запомнить")]
    HOOK = ("свет", -20, 135)            # Тим включает свет своим рычагом, Кир выключает своим
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, 11.6, {"rows": [
            (0.9, "badge:НЕ", "ЛОГИЧЕСКИЕ ЭЛЕМЕНТЫ — ДЕТАЛИ", "И, ИЛИ, НЕ", 2.2, (255, 255, 255)),
            (5.6, "bits", "ИЗ НИХ СОБИРАЮТ ЛЮБУЮ СХЕМУ", "", 0, (255, 255, 255)),
            (8.6, "bolt", "И ЦЕЛЫЙ КОМПЬЮТЕР", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ПРОЦЕССОР", "ИЗ ЛУЧЕЙ!"],
        "hook_say": "Один включил, другой выключил — и всё одной лампой!",
        "hook_crop": (640, 450, 1.3),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "КОМПЬЮТЕР — ИЗ ДЕТАЛЕЙ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, из каких деталей собран компьютер. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ПРОЦЕССОР", "ИЗ ЛУЧЕЙ!"], "b": ["ПЯТЬ ДЕТАЛЕЙ —", "ОДНА ЛАМПА!"], "sticker": "И, ИЛИ, НЕ!",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.66)},
        # Превью: A и B — «свет в коридоре»: горит от рычага Тима; не горит, когда включены оба.
        "thumb_a_at": ("свет", 1.6), "thumb_a_crop": (640, 470, 1.6),
        "thumb_b_at": ("оба", 0.9), "thumb_b_crop": (640, 470, 1.6),
        "yt_title": "Из чего сделан процессор? Логические элементы на лучах | Мур-Глитч",
        "yt_alt": ["И, ИЛИ, НЕ — детали компьютера: собираем схему из лучей",
                   "Свет в коридоре с двумя выключателями: как это устроено"],
        "yt_about": [
            "Из чего внутри сделан компьютер? Из крошечных деталей — логических элементов «И», «ИЛИ» и «НЕ». "
            "Тим и Кир в игре «Мур-Глитч» собирают из них две схемы: простую, из двух деталей, и посложнее — свет "
            "в коридоре, который включается и выключается с двух концов.",
            "Огоньки, рычаги, заслонки, зеркало и лампа в ролике настоящие — так они работают в игре. В процессоре "
            "таких деталей миллиарды, и вместо лучей по ним бежит ток. Таблицу мы нарисовали, но ответы в ней "
            "записаны по настоящей лампе.",
        ],
        "yt_remember": ["логические элементы — детали «И», «ИЛИ» и «НЕ»;",
                        "из них, как из кубиков, собирают любую схему;",
                        "свет с двумя выключателями горит, когда включён ровно один;",
                        "в процессоре таких деталей миллиарды, а вместо лучей — ток."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "логика для детей",
                    "логические элементы", "как устроен процессор", "из чего сделан компьютер", "логические схемы",
                    "исключающее или", "проходной выключатель", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #логика",
        "yt_home": "Попробуй дома: найди свет, который включается с двух мест — в коридоре или на лестнице. "
                   "Щёлкни одним выключателем, потом другим. Когда свет горит?",
        "yt_shorts": "Процессор из лучей! Из чего сделан компьютер",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        tim_x = 360 if portrait else 359
        bx, by = cls.BOARD
        yes, no = "#3FA35B", "#D9534F"
        answers = {}

        def table(title):
            answers.clear()
            rows = [[a, b, ""] for a in (0, 1) for b in (0, 1)]
            return {"board": [{"id": "t", "at": [bx, by], "cell": [16, 11], "title": title, "head": ["A", "B", "лампа"],
                               "cells": rows, "grow": 0.6, "row": None, "ink": []}]}

        def row_set(a, b, value):
            row = 2 * int(a) + int(b)
            answers[row] = value
            return {"board": [{"id": "t", "set": [[row, 2, 1 if value else 0]], "row": row,
                               "ink": [[r, 2, yes if v else no] for r, v in answers.items()]}]}

        # Часть 1: лампа = A И НЕ B. Рычаг A на луче, за ним заслонка «НЕ» с рычагом B сверху.
        emb, lever_a, gate, lever_b, top, lamp = (361, G), (363, G), (365, G), (365, G - 1), (365, G - 2), (367, G)
        kir_x = 364                                   # достаёт до A (рядом) и до B (наискосок вверх)
        EP.prepare(tim, kir)
        kir.act([{"goto": [kir_x, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(tim_x)]}}, {"wait": 0.3},
                 {"setup": {"build": [[emb[0], emb[1], "Ember", 0, GREEN], [lever_a[0], lever_a[1], "Lever"],
                                      [gate[0], gate[1], "Shutter", 0, 0], [lever_b[0], lever_b[1], "Lever"],
                                      [top[0], top[1], "Ember", 1, GREEN], [lamp[0], lamp[1], "SignalLamp"]]}},
                 {"setup": {"machine_set": [[emb[0], emb[1], {"coal": 8}], [top[0], top[1], {"coal": 8}],
                                            [lever_a[0], lever_a[1], {"on": False}], [lever_b[0], lever_b[1], {"on": False}]]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=3.2, smooth=0)
        ack = tim.act([{"setup": cell_tags([(lever_a[0], 42.75, "A"), (gate[0], 42.75, "B и «НЕ»"), (lamp[0], 42.75, "лампа")])},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: рычаги A, B и лампа", lit(ack, lever_a), lit(ack, lever_b), lit(ack, lamp))

        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "две детали", ack)
        S.say(tim, "t01b", pause=0.2, mid=[(0.2 * S.dur["t01b"], table("первый и не второй"))])
        tim.act([{"setup": row_set(0, 0, lit(ack, lamp)), "dur": 0}, {"wait": 0.4}])
        seen = {}
        # 00 → 10 (горит) → 11 (погасла) → 01 (не горит).
        for a, b, use, want, key in ((1, 0, lever_a, {lever_a: True}, "k02"), (1, 1, lever_b, {lever_b: True}, "k03"),
                                     (0, 1, lever_a, {lever_a: False}, None)):
            press(S, tim, kir, [], [use], want)
            ack = tim.act([{"wait": 0.2}])
            seen[f"{a}{b}"] = lit(ack, lamp)
            tim.act([{"setup": row_set(a, b, lit(ack, lamp)), "dur": 0}, {"wait": 0.3}])
            if key:
                S.say(tim, key, pause=0.3)
        S.note("первый и не второй: лампа", seen)
        S.say(tim, "n01", pause=0.4)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "перестройка", ack)

        # Часть 2: свет в коридоре — лампа горит, когда включён ровно один рычаг. Перестройка — за склейкой.
        row_a, row_b = G - 1, G - 2                    # ряд рычага A (40) и ряд рычага B (39)
        s_a, s_b, lamp2, turn = (363, row_a), (365, row_b), (367, row_a), (367, row_b)
        build = [[361, row_a, "Ember", 0, GREEN], [s_a[0], s_a[1], "Lever"], [365, row_a, "Shutter", 0, 0],
                 [lamp2[0], lamp2[1], "SignalLamp"],
                 [361, row_b, "Ember", 0, GREEN], [363, row_b, "Shutter", 0, 0], [s_b[0], s_b[1], "Lever"],
                 [turn[0], turn[1], "Mirror", 1],
                 [363, G, "Ember", 3, GREEN], [365, row_b - 1, "Ember", 1, GREEN]]
        embers = [(361, row_a), (361, row_b), (363, G), (365, row_b - 1)]
        tim.act([{"setup": {"unbuild": [list(c) for c in (emb, lever_a, gate, lever_b, top, lamp)], "board": False,
                            "tags": []}}, {"wait": 0.1},
                 {"goto": [362, G], "max": 6}, {"face": 1},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[x, y, {"coal": 8}] for x, y in embers]
                            + [[s_a[0], s_a[1], {"on": False}], [s_b[0], s_b[1], {"on": False}]]}},
                 {"wait": 0.6}])
        kir.soft([{"goto": [366, G], "max": 6}, {"face": -1}])
        tim.act([{"setup": dict(cell_tags([(363, 42.75, "рычаг Тима"), (366, 42.75, "рычаг Кира")]),
                            **table("свет в коридоре")), "dur": 0}, {"wait": 0.9}])
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "коридор", ack)
        S.note("коридор, оба выключены: лампа", lit(ack, lamp2))
        tim.act([{"setup": row_set(0, 0, lit(ack, lamp2)), "dur": 0}, {"wait": 0.2}])
        S.say(tim, "t02", pause=0.3)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "свет", ack)
        corridor = {}
        press(S, tim, kir, [s_a], [], {s_a: True})                      # 10: Тим включил
        ack = tim.act([{"wait": 0.2}])
        corridor["10"] = lit(ack, lamp2)
        tim.act([{"setup": row_set(1, 0, lit(ack, lamp2)), "dur": 0}, {"wait": 0.2}])
        S.say(tim, "t03", pause=0.3)
        press(S, tim, kir, [], [s_b], {s_b: True})                      # 11: Кир выключил своим
        ack = tim.act([{"wait": 0.2}])
        corridor["11"] = lit(ack, lamp2)
        ack = tim.act([{"setup": row_set(1, 1, lit(ack, lamp2)), "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "оба", ack)
        tim.act([{"wait": 0.9}])
        S.say(tim, "k04", pause=0.3)
        S.say(tim, "n02", pause=0.2)
        S.say(tim, "k05", pause=0.3)
        press(S, tim, kir, [], [s_b], {s_b: False})                     # снова 10: горит
        ack = tim.act([{"wait": 0.6}])
        corridor["10 снова"] = lit(ack, lamp2)
        tim.act([{"setup": {"board": [{"id": "t", "row": 2}]}, "dur": 0}])
        press(S, tim, kir, [s_a], [s_b], {s_a: False, s_b: True})       # 01: горит от рычага Кира
        ack = tim.act([{"wait": 0.2}])
        corridor["01"] = lit(ack, lamp2)
        tim.act([{"setup": row_set(0, 1, lit(ack, lamp2)), "dur": 0}, {"wait": 0.6}])
        S.note("коридор: лампа", corridor)
        S.say(tim, "n03", pause=0.4)

        # 3. В процессоре таких деталей миллиарды.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "миллиарды", ack)
        count = {"board": [{"id": "t", "remove": True},
                           {"id": "n", "at": [bx + 2.4, by + 0.4], "cell": [44, 11],
                            "side": ["схема 1", "схема 2", "процессор"], "head": ["деталей"],
                            "cells": [[2], [5], ["миллиарды"]], "grow": 0.7 * S.dur["n04"], "row": 2}]}
        S.say(tim, "n04", pause=0.4, mid=[(0.05 * S.dur["n04"], count)])

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i16"] = I16


# ------------------------------------------------------------------ I05. ДВОИЧНОЕ СЛОЖЕНИЕ
class I05:
    """Двоичное сложение на сумматоре из каталога схем («Сумматор: 1 + 1 = 10»), сжатом до девяти клеток.
    Стенд — настоящая механика. Два рычага — два слагаемых. Левый нейрон горит, когда включены оба: это перенос,
    его луч идёт сквозь зелёное стекло — разряд двоек. Правый нейрон складывает: рычаги по +1, перенос −2,
    порог 1 — и зажигает лампу единиц. Каждый рычаг пропускает два луча, вдоль и поперёк; ко второму нейрону их
    ведут зеркала. Свой рычаг каждый котик щёлкает сам. Ответ в строку таблицы ставится по настоящим стеклу
    и лампе. Сложение столбиком и «допиши ноль» — рисованное табло."""

    SERIES = "informatics"
    TITLE = ("Сколько будет один плюс один?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ОДИН ПЛЮС ОДИН —", "ДЕСЯТЬ?!")
    CENTER = 365.3
    CAM_Y = 37.8
    BOARD_Y = 34.3                       # табло кончается у ряда 37: ниже — место облачков
    TIM_X, KIR_X = 360, 365              # Тим достаёт до рычага A, Кир — до рычага B над нейроном
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, сколько будет один плюс один?"),
        "t01": ("t", "Два! Но у компьютера всего две цифры: ноль и один."),
        "k01b": ("k", "И как же он запишет двойку?"),
        "t01b": ("t", "Спросим у сумматора. Вот он!"),
        "n01": ("n", "У сумматора два рычага — два слагаемых. Включён — единица, выключен — ноль. "
                     "Лампа справа показывает единицы ответа."),
        "t02": ("t", "Мой рычаг — единица. Один плюс ноль…"),
        "k02": ("k", "Горит! Один."),
        "t03": ("t", "А теперь прибавь свою единицу."),
        "k03": ("k", "Погасла?! Тим, у тебя математика сломалась!"),
        "t04": ("t", "Не сломалась! Смотри левее: зажглось зелёное стекло."),
        "n02": ("n", "В разряде единиц помещается только ноль или один. Двойка туда не влезла, и единица перешла "
                     "в соседний разряд — в двойки. Получилось «один-ноль». Это и есть два, только записано "
                     "двумя цифрами."),
        "k04": ("k", "А ноль плюс один — снова один. Тут всё честно!"),
        "n03": ("n", "Длинные числа складывают так же — столбиком, справа налево. Вот пять плюс три. "
                     "Один плюс один — пишем ноль, один в уме."),
        "n03b": ("n", "Ноль плюс один и один в уме — снова ноль, один в уме. Дальше так же: ноль, один в уме. "
                      "Осталась единица в уме — её и пишем."),
        "n03c": ("n", "Получилось один-ноль-ноль-ноль. Это восемь."),
        "n04": ("n", "Проверь себя: что станет с числом, если приписать к нему справа ноль?"),
        "k05": ("k", "Каждая цифра переедет на разряд левее… Число удвоится!"),
        "n05": ("n", "Верно. Было один-ноль-один — это пять. Стало один-ноль-один-ноль — десять."),
        "n06": ("n", "Запомни. В двоичном счёте один плюс один — это один-ноль. Разряд переполнился — единица "
                     "переходит в соседний. Длинные числа складывают столбиком, справа налево."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "t02": ["Один плюс"],
        "k03": ["математика"],
        "n01": [(0.5, "два рычага — два слагаемых"), ("Включён", "включён — 1, выключен — 0"),
                ("Лампа справа", "лампа — единицы ответа")],
        "n02": [(0.6, "в единицах — только 0 или 1"), ("Двойка туда", "двойка не влезла?!", "k"),
                ("в соседний", "единица ушла в двойки"), ("Получилось", "получилось «10»!", "k"),
                ("Это и есть", "«10» — это два")],
        "n03": [(0.5, "а длинные числа?", "k"), ("справа налево", "столбиком, справа налево"),
                ("Один плюс один", "1 + 1 — ноль, один в уме", "k")],
        "n03b": [(0.5, "0 + 1 и ещё 1 в уме…"), ("снова ноль", "снова ноль, один в уме!", "k"),
                 ("Дальше так же", "дальше — так же"), ("Осталась", "единица в уме — пишем её", "k")],
        "n03c": [(0.6, "1000 — это восемь"), ("Это восемь", "5 + 3 = 8. Сошлось!", "k")],
        "n04": [("если приписать", "ноль справа… и что?", "k")],
        "n05": [(0.7, "было 101 — пять"), ("Стало", "стало 1010 — десять!", "k")],
    }
    CUT = [("старт", 0, "столбик", 0, {"hold": 2.5}), ("столбик", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Один плюс один"), ("сумматор", "Сумматор: два рычага и лампа"),
                ("столбик", "Сложение столбиком"), ("проверка", "Проверь себя"), ("вывод", "Что запомнить")]
    HOOK = ("плюс один", -10, 135)       # Кир включает второй рычаг: лампа гаснет, загорается стекло
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, 13.6, {"rows": [
            (0.9, "badge:1+1", "ОДИН ПЛЮС ОДИН — ЭТО 10", "ОДИН-НОЛЬ", 2.6, (255, 255, 255)),
            (5.0, "bits", "ЛИШНЯЯ ЕДИНИЦА УХОДИТ ВЛЕВО", "", 0, (255, 255, 255)),
            (8.6, "badge:+", "ДЛИННЫЕ ЧИСЛА — СТОЛБИКОМ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ОДИН ПЛЮС ОДИН", "РАВНО ДЕСЯТЬ?!"],
        "hook_say": "Один плюс один — и лампа погасла! Почему?",
        "hook_crop": (660, 430, 1.15),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "СЧИТАЙ, КАК КОМПЬЮТЕР!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты умеешь складывать, как компьютер. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ОДИН ПЛЮС ОДИН", "РАВНО ДЕСЯТЬ?!"], "b": ["СЧИТАЕМ,", "КАК КОМПЬЮТЕР!"], "sticker": "1 + 1 = 10",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.9)},
        # Превью: A — включены оба рычага: лампа единиц тёмная, стекло двоек горит; B — один рычаг, горит лампа.
        # Кадр обрезан со сдвигом вправо: лампа единиц не прячется за котиком на краю превью.
        "thumb_a_at": ("десять", 0.5), "thumb_a_crop": (700, 443, 1.3),
        "thumb_b_at": ("один", 0.5), "thumb_b_crop": (700, 443, 1.3),
        "yt_title": "Сколько будет один плюс один? Двоичное сложение на сумматоре | Мур-Глитч",
        "yt_alt": ["Один плюс один — десять?! Как складывает компьютер",
                   "Сумматор из лучей: почему у компьютера 1 + 1 = 10"],
        "yt_about": [
            "Сколько будет один плюс один? Два! Но у компьютера всего две цифры — ноль и один. Тим и Кир в игре "
            "«Мур-Глитч» включают сумматор: два рычага — два слагаемых, лампа — единицы ответа. Включили оба — "
            "лампа погасла, зато зажглось зелёное стекло: единица перешла в соседний разряд. Так получается "
            "«один-ноль».",
            "Сумматор в ролике настоящий — это схема из каталога игры: рычаги, огоньки, зеркала, два нейрона, "
            "цветное стекло и лампа. Таблицу и сложение столбиком мы нарисовали, но ответы в таблице записаны "
            "по настоящим лампе и стеклу.",
        ],
        "yt_remember": ["в двоичном счёте один плюс один — это «один-ноль»;",
                        "разряд переполнился — единица переходит в соседний, левый;",
                        "длинные числа складывают столбиком, справа налево;",
                        "приписал к двоичному числу ноль справа — оно удвоилось."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "двоичная система",
                    "двоичное сложение", "сумматор", "как считает компьютер", "один плюс один", "системы счисления",
                    "перенос разряда", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #двоичнаясистема",
        "yt_home": "Попробуй дома: сложи столбиком двоичные числа 110 и 11. Получилось 1001? "
                   "Проверь: шесть плюс три — девять.",
        "yt_shorts": "Один плюс один — десять?! Считаем, как компьютер",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        by = cls.BOARD_Y
        carry_ink = "#3FA35B"
        row_a, row_b = G - 1, G - 2                    # ряд рычага A (40) и ряд рычага B (39)
        lever_a, lever_b = (362, row_a), (364, row_b)
        both, glass, total, lamp = (364, row_a), (366, row_a), (367, row_a), (369, row_a)
        embers = [(361, row_a), (362, row_b), (363, row_b), (364, row_b - 1)]
        build = [
            # Рычаг A: луч по ряду — в нейрон «оба»; луч сверху вниз — зеркалами по полу к нейрону суммы снизу.
            [361, row_a, "Ember", 0, GREEN], [lever_a[0], lever_a[1], "Lever"],
            [362, row_b, "Ember", 1, GREEN], [362, G, "Mirror", 1], [total[0], G, "Mirror", 0],
            # Рычаг B: луч сверху вниз — в нейрон «оба»; луч по ряду — зеркалом к нейрону суммы сверху.
            [364, row_b - 1, "Ember", 1, GREEN], [lever_b[0], lever_b[1], "Lever"],
            [363, row_b, "Ember", 0, GREEN], [total[0], row_b, "Mirror", 1],
            # «Оба включены» — перенос: сквозь зелёное стекло в нейрон суммы слева, с весом −2.
            [both[0], both[1], "Neuron", 0, neuron(0, 0, 1, 1, 2)], [glass[0], glass[1], "ColorGlass", -1, GREEN],
            [total[0], total[1], "Neuron", 0, neuron(0, 1, -2, 1, 1)], [lamp[0], lamp[1], "SignalLamp"],
        ]
        look = [{"setup": {"mprobe": [both[0], both[1], total[0], total[1]]}, "dur": 0}]

        def answer():
            """Что показывает стенд: ack, перенос (горит ли нейрон «оба») и лампа единиц. Нейроны считают
            тактами по 0,1 с, два подряд — ждём полсекунды."""
            ack = tim.act([{"wait": 0.5}] + look)
            return ack, bool(fires(ack, both)), lit(ack, lamp)

        def table():
            return {"board": [{"id": "t", "at": [365.5, by], "cell": [22, 11], "title": "двоичное сложение",
                               "side": ["0 + 0", "0 + 1", "1 + 0", "1 + 1"], "head": ["ответ"],
                               "cells": [[""], [""], [""], [""]], "grow": 0.6, "row": None, "ink": []}]}

        def row_set(a, b, carry, ones, mark=False):
            """Строка проверена: ответ — двумя цифрами, как на стенде (стекло двоек и лампа единиц)."""
            row = 2 * a + b
            text = f"{int(carry)}{int(ones)}" if carry else str(int(ones))
            entry = {"id": "t", "set": [[row, 0, text]], "row": row}
            if mark:
                entry["mark"] = [[row, 0]]
            return {"board": [entry]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.3},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[x, y, {"coal": 8}] for x, y in embers]
                            + [[lever_a[0], lever_a[1], {"on": False}], [lever_b[0], lever_b[1], {"on": False}]]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        # Широкий кадр крупнее прежних серий (20 клеток вместо 25): стенд занимает половину ширины.
        # В вертикальном кадре PD.cam сам держит зум 3.
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=3.9, smooth=0)
        ack = tim.act([{"setup": cell_tags([(lever_a[0], 42.75, "A"), (lever_b[0], 42.75, "B"),
                                            (glass[0], 42.75, "двойки"), (lamp[0], 42.75, "единицы")])},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        ack, carry, ones = answer()
        S.note("старт: рычаги A, B, перенос, лампа", lit(ack, lever_a), lit(ack, lever_b), carry, ones,
               "нейроны в ответе:", len(ack.get("mprobe") or []))
        first = (carry, ones)

        # 1. Вопрос и сумматор.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        S.say(tim, "k01b", pause=0.2)
        S.say(tim, "t01b", pause=0.2)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "сумматор", ack)
        S.say(tim, "n01", pause=0.3, mid=[(at_phrase(S, "n01", "Включён"), table(), 0)])
        tim.act([{"setup": row_set(0, 0, *first), "dur": 0}, {"wait": 0.5}])

        # 2. Один плюс ноль — горит лампа; один плюс один — лампа гаснет, загорается стекло; ноль плюс один.
        seen = {"00": first}
        S.say(tim, "t02", pause=0.1)
        press(S, tim, kir, [lever_a], [], {lever_a: True})
        ack, carry, ones = answer()
        seen["10"] = (carry, ones)
        ack = tim.act([{"setup": row_set(1, 0, carry, ones), "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "один", ack)                 # кадр превью: горит лампа единиц, облачка нет
        tim.act([{"wait": 0.8}])
        S.say(tim, "k02", pause=0.3)
        S.say(tim, "t03", pause=0.1)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "плюс один", ack)
        press(S, tim, kir, [], [lever_b], {lever_b: True})
        ack, carry, ones = answer()
        seen["11"] = (carry, ones)
        ack = tim.act([{"setup": row_set(1, 1, carry, ones, mark=True), "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "десять", ack)               # кадр превью: лампа тёмная, стекло двоек горит, облачка нет
        tim.act([{"wait": 0.9}])
        S.say(tim, "k03", pause=0.3)
        S.say(tim, "t04", pause=0.3)
        S.say(tim, "n02", pause=0.4)
        press(S, tim, kir, [lever_a], [], {lever_a: False})
        ack, carry, ones = answer()
        seen["01"] = (carry, ones)
        tim.act([{"setup": row_set(0, 1, carry, ones), "dur": 0}, {"wait": 0.4}])
        S.say(tim, "k04", pause=0.4)
        S.note("сумматор: (перенос, единицы) при рычагах AB", seen)

        # 3. Столбиком: 0101 + 0011 = 1000. Табло рисованное; шаги — по словам рассказчицы.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "столбик", ack)
        column = {"board": [{"id": "t", "remove": True},
                            {"id": "c", "at": [364.6, by], "cell": [13, 11], "title": "столбиком",
                             "side": ["в уме", "5", "+ 3", "="], "grow": 0.8, "col": None, "row": None,
                             "cells": [["", "", "", ""], [0, 1, 0, 1], [0, 0, 1, 1], ["", "", "", ""]],
                             "ink": [[0, c, carry_ink] for c in range(4)]}]}

        def digit(col, value, carried):
            """Цифра ответа в столбце col и, если есть, единица «в уме» над соседним слева."""
            edits = [[3, col, value]] + ([[0, col - 1, 1]] if carried else [])
            return {"board": [{"id": "c", "set": edits}]}

        def focus(col):
            return {"board": [{"id": "c", "col": col}]}

        S.say(tim, "n03", pause=0.3, mid=[
            (at_phrase(S, "n03", "столбиком"), column, 0),
            (at_phrase(S, "n03", "Один плюс один"), focus(3), 0),
            (at_phrase(S, "n03", "пишем ноль"), digit(3, 0, True), 0)])
        S.say(tim, "n03b", pause=0.3, mid=[
            (0.0, focus(2), 0),
            (at_phrase(S, "n03b", "снова ноль"), digit(2, 0, True), 0),
            (at_phrase(S, "n03b", "Дальше так же"), focus(1), 0),
            (at_phrase(S, "n03b", "ноль, один в уме. Осталась"), digit(1, 0, True), 0),
            (at_phrase(S, "n03b", "Осталась"), focus(0), 0),
            (at_phrase(S, "n03b", "её и пишем"), digit(0, 1, False), 0)])
        S.say(tim, "n03c", pause=0.6, mid=[
            (0.0, {"board": [{"id": "c", "col": None, "row": 3, "side": ["в уме", "5", "+ 3", "= 8"]}]}, 0)])

        # 4. Проверь себя: ноль справа удваивает число.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        double = {"board": [{"id": "c", "remove": True},
                            {"id": "d", "at": [364.9, by + 0.9], "cell": [13, 11], "title": "допиши ноль справа",
                             "side": ["5", "?"], "cells": [["", 1, 0, 1], [1, 0, 1, 0]], "grow": 0.5,
                             "mark": [[1, 3]], "row": None}]}
        S.say(tim, "n04", pause=0.2, mid=[(0.3, double, 0)])
        S.say(tim, "k05", pause=0.3)
        S.say(tim, "n05", pause=0.5, mid=[
            (at_phrase(S, "n05", "Стало"), {"board": [{"id": "d", "side": ["5", "10"], "row": 1}]}, 0)])

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i05"] = I05


# ------------------------------------------------------------------ I07. ЯЧЕЙКИ ПАМЯТИ
class I07:
    """Ячейки памяти и переполнение. Стенд — настоящая механика: счётчик на трёх защёлках. Защёлка переключается
    каждым импульсом луча и помнит своё состояние: окошко горит — единица. Первая считает шаги по нажимной плитке
    (её луч зеркала ведут в защёлку сверху). Вторая и третья стоят за заслонками «НЕ»: луч к следующей защёлке
    открывается, когда предыдущая гаснет, — поэтому счёт идёт вверх, как в двоичной записи. Восьмой шаг гасит
    все три: переполнение. По плитке шагает Кир. Числа на табло — по настоящим защёлкам. Ряд из восьми ячеек
    (байт) — рисованное табло."""

    SERIES = "informatics"
    TITLE = ("Сколько чисел помещается в восемь ламп?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ВОСЬМОЙ ГОСТЬ —", "И СНОВА НОЛЬ!")
    X0 = 362                             # столбец старшей ячейки; стенд — девять клеток вправо от него
    CENTER = X0 + 2.6
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    BOARD_Y = 36.2                       # строка табло кончается у ряда 37: ниже — место облачков
    TIM_X, KIR_X, PLATE_X = X0 - 2, X0 + 6, X0 + 5
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, а где компьютер хранит числа?"),
        "t01": ("t", "В памяти. А память собрана из ячеек. Вот три — это защёлки."),
        "t01b": ("t", "Встань на плитку и сойди. Следи за правым окошком!"),
        "k02": ("k", "Я сошёл, а окошко горит! Защёлка запомнила."),
        "n01": ("n", "Ячейка памяти помнит одно из двух: единицу или ноль. Окошко горит — единица. "
                     "Одна такая ячейка — один бит."),
        "t02": ("t", "А три ячейки вместе считают гостей. Шагай ещё!"),
        "n02": ("n", "Каждый шаг на плитку прибавляет единицу. Окошки переключаются, как цифры двоичного числа, "
                     "а табло переводит их в привычный счёт."),
        "t03": ("t", "Семь гостей — горят все три окошка. Теперь восьмой!"),
        "k03": ("k", "Я восьмой! Почему счётчик показывает ноль?"),
        "n03": ("n", "В трёх ячейках помещается всего восемь чисел: от нуля до семи. Восьмому гостю места "
                     "не хватило — и счёт начался с нуля. Это называется переполнением."),
        "n04": ("n", "В настоящей памяти ячейки стоят по восемь. Восемь бит — это один байт. "
                     "Вот в нём число пятьдесят три."),
        "n05": ("n", "Проверь себя: какое самое большое число поместится в восемь ячеек?"),
        "k04": ("k", "Надо зажечь все восемь… Двести пятьдесят пять!"),
        "n06": ("n", "Верно. А всего чисел двести пятьдесят шесть — от нуля до двухсот пятидесяти пяти. "
                     "Прибавь к самому большому единицу — и снова получится ноль."),
        "n07": ("n", "Запомни. Память — это ряд ячеек, в каждой ноль или один. В восьми ячейках помещаются числа "
                     "от нуля до двухсот пятидесяти пяти. Не хватило ячеек — счёт начинается с нуля."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "n01": [(0.6, "ячейка помнит: 1 или 0"), ("Окошко горит", "горит — единица!", "k"),
                ("Одна такая", "одна ячейка — один бит")],
        "n03": [(0.6, "три ячейки — восемь чисел"), ("Восьмому гостю", "а мне места не хватило!", "k"),
                ("и счёт начался", "и снова с нуля"), ("Это называется", "это переполнение!", "k")],
        "n04": [(0.6, "а в настоящей памяти?", "k"), ("Восемь бит", "восемь бит — один байт"),
                ("число пятьдесят", "в нём число 53", "k")],
        "n05": [(1.4, "128 + 64 + … + 2 + 1 = ?")],
        "n06": [(0.8, "всего чисел — 256"), ("от нуля", "от 0 до 255", "k"), ("Прибавь", "255 + 1 = …"),
                ("снова получится", "снова ноль!", "k")],
    }
    CUT = [("старт", 0, "байт", 0, {"hold": 2.5}), ("байт", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Где компьютер хранит числа"), ("счётчик", "Три ячейки считают гостей"),
                ("восьмой", "Восьмой гость и переполнение"), ("байт", "Восемь ячеек — один байт"),
                ("вывод", "Что запомнить")]
    HOOK = ("восьмой", -10, 135)         # восьмой шаг по плитке: все три окошка гаснут, на табло ноль
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n07", 0.0, 14.3, {"rows": [
            (0.9, "bits", "ПАМЯТЬ — РЯД ЯЧЕЕК", "В КАЖДОЙ НОЛЬ ИЛИ ОДИН", 2.6, (255, 255, 255)),
            (4.4, "badge:255", "ВОСЕМЬ ЯЧЕЕК: ОТ 0 ДО 255", "", 0, (255, 255, 255)),
            (9.0, "badge:0", "НЕ ХВАТИЛО ЯЧЕЕК — СНОВА НОЛЬ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ВОСЬМОЙ ГОСТЬ —", "И СНОВА НОЛЬ!"],
        "hook_say": "Семь гостей счётчик посчитал, а на восьмом — ноль! Почему?",
        "hook_crop": (640, 430, 1.15),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "В ПАМЯТИ — НОЛИ И ЕДИНИЦЫ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как компьютер помнит числа. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ВОСЬМОЙ ГОСТЬ —", "И СНОВА НОЛЬ!"], "b": ["ТРИ ЯЧЕЙКИ —", "ВОСЕМЬ ЧИСЕЛ!"],
                   "sticker": "ПЕРЕПОЛНЕНИЕ!",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.9)},
        # Превью: A — после восьмого шага все окошки тёмные, на табло ноль; B — семь гостей, горят все три.
        "thumb_a_at": ("ноль", 0.4), "thumb_a_crop": (640, 443, 1.3),
        "thumb_b_at": ("семь", 0.4), "thumb_b_crop": (640, 443, 1.3),
        "yt_title": "Сколько чисел помещается в восемь ламп? Ячейки памяти и переполнение | Мур-Глитч",
        "yt_alt": ["Восьмой гость — и снова ноль: как устроена память компьютера",
                   "Бит, байт и переполнение: счётчик из трёх защёлок"],
        "yt_about": [
            "Где компьютер хранит числа? В памяти, а память собрана из ячеек: в каждой — ноль или один. "
            "Тим и Кир в игре «Мур-Глитч» включают счётчик гостей из трёх ячеек-защёлок. Семь гостей он считает "
            "верно, а на восьмом показывает ноль: места не хватило. Это переполнение.",
            "Счётчик в ролике настоящий: защёлки, заслонки, зеркала, огоньки и нажимная плитка работают так же, "
            "как в игре, а по плитке шагает Кир. Числа на табло записаны по настоящим защёлкам. Ряд из восьми "
            "ячеек — байт — мы нарисовали.",
        ],
        "yt_remember": ["память — это ряд ячеек, в каждой ноль или один;",
                        "одна ячейка — один бит, восемь ячеек — один байт;",
                        "в восьми ячейках помещаются числа от 0 до 255 — всего 256;",
                        "не хватило ячеек — счёт начинается с нуля: это переполнение."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "память компьютера",
                    "ячейка памяти", "бит и байт", "переполнение", "двоичный счётчик", "двоичная система",
                    "как компьютер хранит числа", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #память",
        "yt_home": "Попробуй дома: считай на пальцах одной руки по-двоичному — палец загнут или нет. "
                   "До скольких досчитаешь? Ответ: до тридцати одного.",
        "yt_shorts": "Восьмой гость — и счётчик показывает ноль!",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        by = cls.BOARD_Y
        lit_ink = "#3FA35B"
        cell_row = G - 1                               # ряд ячеек (40): ниже облачков
        x0 = cls.X0
        l3, l2, l1 = (x0, cell_row), (x0 + 1, cell_row), (x0 + 2, cell_row)
        plate = (cls.PLATE_X, G)
        embers = [(x0 + 7, G), (x0 + 3, G), (x0 + 3, G - 2)]
        wiring = [
            # Плитка на полу: её луч зеркала ведут вверх, влево и вниз — в первую защёлку сверху.
            [x0 + 7, G, "Ember", 2, GREEN], [plate[0], plate[1], "Plate"], [x0 + 4, G, "Mirror", 1],
            [x0 + 4, G - 3, "Mirror", 1], [x0 + 2, G - 3, "Mirror", 0],
            # Первая защёлка светит вниз, в бок заслонки «НЕ»: погасла — луч идёт во вторую защёлку снизу.
            [x0 + 3, G, "Ember", 2, GREEN], [x0 + 2, G, "Shutter", 0, 0], [x0 + 1, G, "Mirror", 1],
            # Вторая светит вверх, в бок второй заслонки: погасла — луч идёт в третью защёлку сверху.
            [x0 + 3, G - 2, "Ember", 2, GREEN], [x0 + 1, G - 2, "Shutter", 0, 0], [x0, G - 2, "Mirror", 0],
        ]
        latches = [[cell[0], cell[1], "Latch"] for cell in (l1, l2, l3)]
        look = [{"setup": {"mprobe": [l3[0], l3[1], l1[0], l1[1]]}, "dur": 0}]

        def count(wait=0.3):
            """Что помнят защёлки: ack, окошки (четвёрки, двойки, единицы) и число."""
            ack = tim.act([{"wait": wait}] + look)
            bits = [bool(probed(ack, cell, "on")) for cell in (l3, l2, l1)]
            return ack, bits, 4 * bits[0] + 2 * bits[1] + bits[2]

        def show(bits, value):
            """Табло повторяет защёлки: три цифры и число гостей."""
            return {"board": [{"id": "b", "set": [[0, i, int(bit)] for i, bit in enumerate(bits)],
                               "ink": [[0, i, lit_ink] for i, bit in enumerate(bits) if bit]},
                              {"id": "n", "set": [[0, 0, value]]}]}

        def guest(expect):
            """Кир встаёт на плитку, табло показывает новое число, Кир сходит. Счётчик должен показать expect."""
            kir.soft([{"goto": [plate[0], G], "max": 3, "sprint": False}])
            for _try in range(8):
                ack, bits, value = count(0.15)
                if value == expect:
                    break
            else:
                S.note("счётчик не дошёл: ждали", expect, "показывает", value)
            ack = tim.act([{"setup": show(bits, value), "dur": 0}, {"wait": 0.25}])
            kir.soft([{"goto": [cls.KIR_X, G], "max": 3, "sprint": False}, {"face": -1}])
            return ack, value

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Защёлки ставятся последними, в уже горящие лучи: так они не щёлкают сами при постройке.
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.3},
                 {"setup": {"build": wiring}},
                 {"setup": {"machine_set": [[x, y, {"coal": 8}] for x, y in embers]}},
                 {"wait": 0.8},
                 {"setup": {"build": latches}},
                 {"wait": 0.8}])
        ack, bits, value = count()
        if value:
            # Запасной путь: гасим по одной, от младшей — погасшая защёлка даёт импульс следующей.
            S.note("защёлки при постройке:", bits, "— гашу по одной")
            tim.act([{"setup": {"machine_set": [[cell[0], cell[1], {"on": False}]]}, "dur": 0.5} for cell in (l1, l2, l3)])
            ack, bits, value = count()
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"setup": cell_tags([(l3[0], 42.75, "4"), (l2[0], 42.75, "2"), (l1[0], 42.75, "1"),
                                            (plate[0], 42.75, "плитка")])},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: окошки (4, 2, 1) и число", bits, value)

        # 1. Одна ячейка помнит: Кир встал на плитку и сошёл, а окошко горит.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        S.say(tim, "t01b", pause=0.1)
        counter = {"board": [{"id": "b", "at": [l3[0], by], "cell": [16, 12], "title": "счётчик", "font": 9,
                              "head": ["4", "2", "1"], "cells": [[0, 0, 0]], "grow": 0.3, "ink": []},
                             {"id": "n", "at": [x0 + 4.3, by], "cell": [26, 12], "head": ["гостей"], "font": 9,
                              "cells": [[0]], "grow": 0.3}]}
        seen = []
        kir.soft([{"goto": [plate[0], G], "max": 3, "sprint": False}])
        ack, bits, value = count(0.5)
        on_plate = list(bits)
        kir.soft([{"goto": [cls.KIR_X, G], "max": 3, "sprint": False}, {"face": -1}])
        ack, bits, value = count(0.6)
        seen.append(value)
        S.note("одна ячейка: на плитке", on_plate, "сошёл", bits)
        S.say(tim, "k02", pause=0.3)
        S.say(tim, "n01", pause=0.4)

        # 2. Три ячейки считают гостей: 2, 3 … 7. Табло — по настоящим защёлкам.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "счётчик", ack)
        S.say(tim, "t02", pause=0.1, mid=[(0.4 * S.dur["t02"], dict(counter), 0),
                                          (0.4 * S.dur["t02"] + 0.4, show(bits, value), 0)])
        S.say(tim, "n02", pause=0.0, block=False)
        began = S.vo[-1][1]
        for expect in range(2, 8):
            ack, value = guest(expect)
            seen.append(value)
        S.mark(tim, "семь", ack)                 # кадр превью: горят все три окошка, на табло семь
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.8, S.dur["n02"] + 0.3 - spent)}])

        # 3. Восьмой гость: все окошки гаснут — переполнение.
        S.say(tim, "t03", pause=0.1)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "восьмой", ack)
        ack, value = guest(0)
        seen.append(value)
        S.mark(tim, "ноль", ack)                 # кадр превью: окошки тёмные, на табло ноль, облачка нет
        S.note("счётчик по шагам (1…8):", seen)
        tim.act([{"wait": 0.8}])
        S.say(tim, "k03", pause=0.3)
        S.say(tim, "n03", pause=0.4)

        # 4. Байт: восемь ячеек, число 53; самое большое — 255; ещё единица — снова ноль. Табло рисованное.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "байт", ack)
        digits = [0, 0, 1, 1, 0, 1, 0, 1]
        byte = {"board": [{"id": "b", "remove": True}, {"id": "n", "remove": True},
                          {"id": "m", "at": [x0 - 0.9, by], "cell": [14, 12], "title": "один байт — восемь ячеек",
                           "font": 9, "head": [128, 64, 32, 16, 8, 4, 2, 1], "side": ["53"], "cells": [digits],
                           "grow": 0.5, "ink": [[0, i, lit_ink] for i, d in enumerate(digits) if d]}]}
        full = {"board": [{"id": "m", "side": ["255"], "set": [[0, i, 1] for i in range(8)],
                           "ink": [[0, i, lit_ink] for i in range(8)]}]}
        empty = {"board": [{"id": "m", "side": ["0"], "set": [[0, i, 0] for i in range(8)], "ink": []}]}
        S.say(tim, "n04", pause=0.4, mid=[(at_phrase(S, "n04", "Восемь бит"), byte, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        S.say(tim, "n05", pause=0.2)
        S.say(tim, "k04", pause=0.3, mid=[(at_phrase(S, "k04", "Двести"), full, 0)])
        S.say(tim, "n06", pause=0.5, mid=[(at_phrase(S, "n06", "снова получится"), empty, 0)])

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n07", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i07"] = I07


# ------------------------------------------------------------------ I02. ДВОИЧНАЯ ЗАПИСЬ
class I02:
    """Двоичная запись на четырёх лампах-«гирях» 8, 4, 2 и 1. Стенд — настоящая механика: у каждой лампы свой
    огонёк и свой рычаг; котики набирают одиннадцать (горят 8, 2 и 1) и пятнадцать (все четыре), рычаги щёлкают
    сами. Потом три рычага сменяют мигалки с полупериодом 2, 1 и 0,5 с (перестройка вырезана): лампы сами ведут
    обратный отсчёт от семи до нуля. Число на табло — по настоящим лампам; под мигалками табло идёт по часам
    игры, тем же, по которым переключаются мигалки, и каждые две секунды сверяется заново."""

    SERIES = "informatics"
    TITLE = ("Как считать, если цифр всего две?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЧЕТЫРЕ ЛАМПЫ —", "ШЕСТНАДЦАТЬ ЧИСЕЛ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    BOARD_Y = 36.2                       # строка цифр кончается у ряда 37: ниже — место облачков
    COLUMNS = (362, 364, 366, 368)       # столбцы ламп 8, 4, 2, 1
    TIM_X, KIR_X = 363, 367              # каждый стоит между двумя своими рычагами
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, тут всего четыре лампы. Как ими записать одиннадцать?"),
        "t01": ("t", "Легко! У каждой лампы свой вес: восемь, четыре, два и один."),
        "n01": ("n", "В двоичной записи всего две цифры. Лампа горит — единица, не горит — ноль. "
                     "А вес цифры зависит от места: каждое следующее место вдвое тяжелее."),
        "t02": ("t", "Собираем одиннадцать. Зажигаю восьмёрку!"),
        "k02": ("k", "А я — двойку и единицу!"),
        "k03": ("k", "Восемь, два и один — вот и одиннадцать!"),
        "n02": ("n", "В двоичной записи одиннадцать — это один-ноль-один-один: одна восьмёрка, ни одной "
                     "четвёрки, одна двойка и одна единица."),
        "n03": ("n", "Проверь себя: какое число получится, если зажечь все четыре лампы?"),
        "k04": ("k", "Восемь, четыре, два, один… Пятнадцать!"),
        "n04": ("n", "Верно. Пятнадцать — самое большое число на четырёх лампах. А вместе с нулём чисел "
                     "шестнадцать."),
        "t03": ("t", "А теперь пусть лампы считают сами. Ставлю мигалки!"),
        "n05": ("n", "Правая лампа мигает чаще всех, каждая следующая — вдвое реже. Получается обратный отсчёт: "
                     "семь, шесть, пять — и так до нуля. Двойками считает любой компьютер."),
        "n06": ("n", "Запомни. В двоичной записи две цифры: ноль и один. У каждого места свой вес: один, два, "
                     "четыре, восемь. Сложи веса горящих ламп — и получишь число."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "t02": ["Зажигаю"],
        "k03": ["вот и"],
        "n01": [(0.6, "всего две цифры?", "k"), ("Лампа горит", "горит — 1, не горит — 0"),
                ("А вес цифры", "а вес — от места?", "k"), ("каждое следующее", "каждое место — вдвое тяжелее")],
        "n02": [(0.5, "как читать эту запись?", "k"), ("это один-ноль", "по весам: 8, 4, 2, 1"),
                ("одна восьмёрка", "восьмёрка есть, четвёрки нет", "k"), ("одна двойка", "8 + 2 + 1 = 11")],
        "n03": [(1.0, "8 + 4 + 2 + 1 — это…", "k")],
        "n04": [(0.8, "15 — самое большое"), ("А вместе", "от 0 до 15 — шестнадцать чисел!", "k")],
    }
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("мигалки", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Четыре лампы и число одиннадцать"), ("набор", "Собираем число из весов"),
                ("проверка", "Проверь себя"), ("мигалки", "Лампы считают сами"), ("вывод", "Что запомнить")]
    HOOK = ("набор", -5, 135)            # котики зажигают восьмёрку, двойку и единицу — на табло одиннадцать
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("В двоичной записи", "bits", "ДВЕ ЦИФРЫ: НОЛЬ И ОДИН", "", 0, (255, 255, 255)),
            ("У каждого места", "badge:×2", "У КАЖДОГО МЕСТА СВОЙ ВЕС", "один, два, четыре, восемь", "один, два",
             (255, 255, 255)),
            ("Сложи веса", "bulb", "СЛОЖИ ВЕСА ГОРЯЩИХ ЛАМП", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЧЕТЫРЕ ЛАМПЫ —", "ШЕСТНАДЦАТЬ ЧИСЕЛ!"],
        "hook_say": "Всего четыре лампы — а на табло одиннадцать! Как?",
        # Широкий крючок — весь кадр и подпись в одну строку у верха: на табло под ней — число одиннадцать.
        "hook_text_wide": ["ЧЕТЫРЕ ЛАМПЫ — ШЕСТНАДЦАТЬ ЧИСЕЛ!"], "hook_text_y": 0.05,
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "СЧИТАЙ ДВОЙКАМИ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты умеешь читать двоичные числа. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ЧЕТЫРЕ ЛАМПЫ —", "ШЕСТНАДЦАТЬ ЧИСЕЛ!"], "b": ["ЦИФР ВСЕГО ДВЕ —", "А ЧИСЕЛ СКОЛЬКО?"],
                   "sticker": "1011 = 11",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.9)},
        # Превью: A — набрано одиннадцать (горят 8, 2 и 1); B — горят все четыре, пятнадцать.
        "thumb_a_at": ("одиннадцать", 0.4), "thumb_a_crop": (640, 443, 1.3),
        "thumb_b_at": ("пятнадцать", 0.4), "thumb_b_crop": (640, 443, 1.3),
        "yt_title": "Как считать, если цифр всего две? Двоичная запись на лампах | Мур-Глитч",
        "yt_alt": ["Четыре лампы — шестнадцать чисел: двоичный счёт для детей",
                   "Ноль и один: как компьютер записывает любое число"],
        "yt_about": [
            "У компьютера всего две цифры — ноль и один. Как записать ими одиннадцать? Тим и Кир в игре "
            "«Мур-Глитч» зажигают четыре лампы: у каждой свой вес — восемь, четыре, два и один. Горят восьмёрка, "
            "двойка и единица — вот и одиннадцать. А потом лампы считают сами: три мигалки ведут обратный отсчёт "
            "от семи до нуля.",
            "Огоньки, рычаги, мигалки и лампы в ролике настоящие — так они работают в игре, рычаги котики щёлкают "
            "сами. Табло над стендом мы нарисовали, но число на нём записано по настоящим лампам.",
        ],
        "yt_remember": ["в двоичной записи две цифры: ноль и один;",
                        "у каждого места свой вес: один, два, четыре, восемь — каждый следующий вдвое больше;",
                        "чтобы прочитать число, сложи веса горящих ламп;",
                        "на четырёх лампах помещается шестнадцать чисел: от нуля до пятнадцати."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "двоичная система",
                    "двоичная система счисления", "двоичный счёт", "ноль и один", "системы счисления",
                    "как считает компьютер", "биты", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #двоичнаясистема",
        "yt_home": "Попробуй дома: четыре монетки — четыре лампы, орёл — единица. Выложи число тринадцать. "
                   "Получилось: орёл, орёл, решка, орёл?",
        "yt_shorts": "Четыре лампы — шестнадцать чисел! Двоичный счёт",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        by = cls.BOARD_Y
        lit_ink = "#3FA35B"
        weights = (8, 4, 2, 1)
        top, mid = G - 3, G - 2                        # ряд огоньков (38) и рычагов (39); лампы — в ряду 40
        build, levers, lamps = bit_stand(cls.COLUMNS, top)

        def number(ack):
            """Число на стенде: сумма весов горящих ламп."""
            return sum(weight for weight, lamp in zip(weights, lamps) if lit(ack, lamp))

        def show(ack):
            """Табло повторяет лампы: четыре цифры и число."""
            bits = [lit(ack, lamp) for lamp in lamps]
            return {"board": [{"id": "b", "set": [[0, i, int(bit)] for i, bit in enumerate(bits)],
                               "ink": [[0, i, lit_ink] for i, bit in enumerate(bits) if bit]},
                              {"id": "v", "set": [[0, 0, number(ack)]]}]}

        def flip(tim_use, kir_use, want):
            """Щелчок рычага, лампа, табло: табло меняется по настоящей лампе."""
            press(S, tim, kir, tim_use, kir_use, want)
            ack = tim.act([{"wait": 0.2}])
            tim.act([{"setup": show(ack), "dur": 0}, {"wait": 0.25}])
            return ack

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.3},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[x, top, {"coal": 8}] for x in cls.COLUMNS]
                            + [[x, mid, {"on": False}] for x in cls.COLUMNS]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"setup": cell_tags([(x, 42.75, str(weight)) for x, weight in zip(cls.COLUMNS, weights)])},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: лампы 8, 4, 2, 1 и число", [lit(ack, lamp) for lamp in lamps], number(ack))

        # 1. Вопрос: как записать одиннадцать четырьмя лампами.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        boards = {"board": [{"id": "b", "at": [cls.COLUMNS[0] - 0.5, by], "cell": [32, 12], "font": 9,
                             "head": list(weights), "cells": [[0, 0, 0, 0]], "grow": 0.3, "ink": []},
                            {"id": "v", "at": [cls.CENTER - 1.0, by - 2.05], "cell": [32, 14], "font": 12,
                             "head": ["число"], "cells": [[0]], "grow": 0.3}]}
        S.say(tim, "n01", pause=0.3, mid=[(at_phrase(S, "n01", "Лампа горит"), boards, 0)])

        # 2. Одиннадцать: восьмёрка, двойка, единица.
        S.say(tim, "t02", pause=0.1)
        S.say(tim, "k02", pause=0.1)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "набор", ack)
        seen = []
        ack = flip([levers[0]], [], {levers[0]: True})
        seen.append(number(ack))
        ack = flip([], [levers[2]], {levers[2]: True})
        seen.append(number(ack))
        ack = flip([], [levers[3]], {levers[3]: True})
        seen.append(number(ack))
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "одиннадцать", ack)          # кадр превью: горят 8, 2 и 1, облачка нет
        tim.act([{"wait": 0.8}])
        S.say(tim, "k03", pause=0.3)
        # Рассказ идёт по цифрам табло: столбец, о котором речь, подсвечен.
        S.say(tim, "n02", pause=0.4, mid=[
            (at_phrase(S, "n02", "одна восьмёрка", -0.2), {"board": [{"id": "b", "col": 0}]}, 0),
            (at_phrase(S, "n02", "ни одной", -0.2), {"board": [{"id": "b", "col": 1}]}, 0),
            (at_phrase(S, "n02", "одна двойка", -0.2), {"board": [{"id": "b", "col": 2}]}, 0),
            (at_phrase(S, "n02", "одна единица", -0.2), {"board": [{"id": "b", "col": 3}]}, 0),
            (S.dur["n02"], {"board": [{"id": "b", "col": None}]}, 0)])

        # 3. Проверь себя: все четыре лампы.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        S.say(tim, "n03", pause=0.2)
        S.say(tim, "k04", pause=0.2)
        ack = flip([levers[1]], [], {levers[1]: True})
        seen.append(number(ack))
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "пятнадцать", ack)           # кадр превью: горят все четыре
        tim.act([{"wait": 0.6}])
        S.note("числа на лампах по шагам (8, 10, 11, 15):", seen)
        S.say(tim, "n04", pause=0.4)
        S.say(tim, "t03", pause=0.3)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "перестройка", ack)

        # 4. Мигалки вместо трёх рычагов: 2 с, 1 с и 0,5 с. Восьмёрка выключена. Перестройка — за склейкой.
        clear = {"board": [{"id": "b", "set": [[0, i, 0] for i in range(4)], "ink": []},
                           {"id": "v", "set": [[0, 0, ""]]}]}
        tim.act([{"setup": dict(clear, unbuild=[list(cell) for cell in levers[1:]],
                                machine_set=[[levers[0][0], levers[0][1], {"on": False}]])},
                 {"wait": 0.2},
                 {"setup": {"build": [[levers[1][0], mid, "Blinker", 3], [levers[2][0], mid, "Blinker", 2],
                                      [levers[3][0], mid, "Blinker", 1]]}},
                 {"wait": 0.6}])
        half = 0.5                                     # правая мигалка переключается каждые полсекунды

        def digits(value):
            bits = [0] + [(value >> shift) & 1 for shift in (2, 1, 0)]
            return {"board": [{"id": "b", "set": [[0, i, bit] for i, bit in enumerate(bits)],
                               "ink": [[0, i, lit_ink] for i, bit in enumerate(bits) if bit]},
                              {"id": "v", "set": [[0, 0, value]]}]}

        def count_down(seconds):
            """Табло в ногу с лампами. Мигалки переключаются по часам игры: число на лампах — семь минус
            номер текущей полусекунды по модулю восемь. Расписание — на четыре шага вперёд, потом сверка
            по часам из ответа игры; батч кончается в середине полусекунды, там лампы и табло сравниваются."""
            ack = tim.act([{"wait": 0.1}])
            gap, cost, spent, misses, checks = 2 / 30.0, 1 / 30.0, 0.0, 0, 0
            while spent < seconds:
                clock = ack["status"]["game"]["time"]
                now = clock + gap
                index = int(now // half)
                first = max(0.02, (index + 1) * half - now - cost + 1 / 30.0)
                acts = [{"setup": digits(7 - index % 8), "dur": 0}, {"wait": first}]
                waits = first
                for k in (1, 2, 3, 4):
                    acts.append({"setup": digits(7 - (index + k) % 8), "dur": 0})
                    pause = half - cost if k < 4 else half / 2
                    acts.append({"wait": pause})
                    waits += pause
                before = ack
                ack = tim.act(acts)
                # Сколько игровых секунд прошло с конца прошлого батча; доля простоя — по кадрам.
                passed = ack["status"]["game"]["time"] - clock
                frames = max(1, ack["end_frame"] - before["end_frame"])
                gap = min(0.3, max(0.0, passed * (ack["start_frame"] - before["end_frame"]) / frames))
                cost = min(0.1, max(0.0, (passed - gap - waits) / 5))      # пять шагов «табло и пауза»
                checks += 1
                if number(ack) != 7 - (index + 4) % 8:
                    misses += 1
                spent += passed
            return ack, checks, misses

        tim.act([{"wait": 0.3}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "мигалки", ack)
        S.say(tim, "n05", pause=0.0, block=False)
        began = S.vo[-1][1]
        ack, checks, misses = count_down(max(6.0, S.dur["n05"] + 0.6))
        S.note("мигалки: сверок табло с лампами", checks, "расхождений", misses)
        spent = (ack["end_frame"] - began) / 30.0
        if spent < S.dur["n05"] + 0.3:
            tim.act([{"wait": S.dur["n05"] + 0.3 - spent}])

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i02"] = I02


# ------------------------------------------------------------------ I03. ВОСЬМЕРИЧНАЯ И ШЕСТНАДЦАТЕРИЧНАЯ ЗАПИСЬ
class I03:
    """Восьмеричная и шестнадцатеричная запись на тех же лампах-битах, что в I02. Стенд — настоящая механика:
    четыре лампы 8, 4, 2 и 1 с рычагами. Три лампы — одна восьмеричная цифра (котики набирают 4, 5, 7), четыре —
    одна шестнадцатеричная: котики считают от восьми до пятнадцати, и после девятки на табло идут буквы A…F.
    Рычаги щёлкают сами котики, иногда оба сразу. Цифра на табло — по настоящим лампам. Ряд из восьми ламп
    и запись FF — рисованное табло."""

    SERIES = "informatics"
    TITLE = ("Зачем цифрам буквы A, B, C?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЕСТЬ ЦИФРА", "ПО ИМЕНИ F!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    BOARD_Y = 36.2                       # строка цифр кончается у ряда 37: ниже — место облачков
    COLUMNS = (362, 364, 366, 368)       # столбцы ламп 8, 4, 2, 1
    TIM_X, KIR_X = 363, 367              # каждый стоит между двумя своими рычагами
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, я видел число из одних букв: FF. Разве так бывает?"),
        "t01": ("t", "Бывает! Это шестнадцатеричная запись. Покажу на лампах."),
        "n01": ("n", "Длинные ряды нулей и единиц читать трудно, поэтому лампы собирают в группы. "
                     "Три лампы — это одна восьмеричная цифра: от нуля до семи."),
        "t02": ("t", "Три лампы горят — это семёрка. Больше в три лампы не влезет."),
        "k02": ("k", "А если взять четвёртую лампу?"),
        "t03": ("t", "Тогда цифр станет шестнадцать. Считай: восемь, девять…"),
        "k03": ("k", "После девятки идёт… буква?!"),
        "n02": ("n", "Да! Цифр от нуля до девяти не хватило, и в ход пошли буквы. Десять — это A, одиннадцать — B, "
                     "двенадцать — C, тринадцать — D, четырнадцать — E, пятнадцать — F."),
        "n03": ("n", "Четыре лампы — одна шестнадцатеричная цифра. А восемь ламп — две такие цифры. "
                     "Все горят — получается FF. Это двести пятьдесят пять."),
        "n04": ("n", "Так записывают, например, цвет на экране: FF — ярче некуда, два нуля — совсем темно."),
        "n05": ("n", "Проверь себя: какая цифра получится, если горят лампы восемь и два?"),
        "k04": ("k", "Восемь плюс два — десять. Значит, A!"),
        "t04": ("t", "Верно! Десять — это A."),
        "n06": ("n", "Запомни. Три двоичные цифры — это одна восьмеричная. Четыре — одна шестнадцатеричная, "
                     "и после девятки в ней идут буквы от A до F."),
    }
    TTS_TEXT = {   # латинские буквы голос читает по-русски: а, бэ, цэ, дэ, е, эф
        "k01": "Тим, я видел число из одних букв: эф-эф. Разве так бывает?",
        "n02": "Да! Цифр от нуля до девяти не хватило, и в ход пошли буквы. Десять — это а, одиннадцать — бэ, "
               "двенадцать — цэ, тринадцать — дэ, четырнадцать — е, пятнадцать — эф.",
        "n03": "Четыре лампы — одна шестнадцатеричная цифра. А восемь ламп — две такие цифры. "
               "Все горят — получается эф-эф. Это двести пятьдесят пять.",
        "n04": "Так записывают, например, цвет на экране: эф-эф — ярче некуда, два нуля — совсем темно.",
        "k04": "Восемь плюс два — десять. Значит, а!",
        "t04": "Верно! Десять — это а.",
        "n06": "Запомни. Три двоичные цифры — это одна восьмеричная. Четыре — одна шестнадцатеричная, "
               "и после девятки в ней идут буквы от а до эф.",
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "k04": ["Значит"],
        # под счёт на лампах облачко котика закрыло бы его рычаги: заметка — подписью между табло и стендом
        "n01": [(0.6, "нули и единицы… длинно!", "k"), ("Три лампы", "три лампы — цифра", (365.5, 38.1))],
        "n02": [(0.6, "цифры кончились?!", "k"), ("и в ход пошли", "дальше — буквы"),
                ("Десять", "десять — это A!", "k"), ("одиннадцать", "")],
        "n03": [(0.6, "четыре лампы — одна цифра"), ("А восемь ламп", "а восемь ламп — две!", "k"),
                ("Все горят", "все горят — FF"), ("Это двести", "FF — это 255!", "k")],
        "n04": [(0.5, "а где так пишут?", "k"), ("цвет на экране", "так записывают цвет"),
                ("два нуля", "FF — ярко, 00 — темно", "k")],
        "n05": [("если горят", "восемь и два — это…", "k")],
    }
    CUT = [("старт", 0, "четыре", 0, {"hold": 2.5}), ("четыре", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Число из одних букв"), ("три", "Три лампы — восьмеричная цифра"),
                ("четыре", "Четыре лампы — шестнадцатеричная"), ("байт", "Восемь ламп — две цифры"),
                ("проверка", "Проверь себя"), ("вывод", "Что запомнить")]
    HOOK = ("буква", -25, 135)           # девятка, щелчок — и на табло вместо цифры буква A
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Три двоичные", "badge:7", "ТРИ ЛАМПЫ — ВОСЬМЕРИЧНАЯ ЦИФРА", "", 0, (255, 255, 255)),
            ("Четыре — одна", "badge:F", "ЧЕТЫРЕ — ШЕСТНАДЦАТЕРИЧНАЯ", "", 0, (255, 255, 255)),
            ("и после девятки", "badge:A…F", "ПОСЛЕ ДЕВЯТКИ — БУКВЫ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЕСТЬ ЦИФРА", "ПО ИМЕНИ F!"],
        "hook_say": "Восемь, девять… а дальше — буква! Это ещё что за цифра?",
        # Широкий крючок — весь кадр и подпись в одну строку у верха: на табло под ней девятку сменяет буква.
        "hook_text_wide": ["ЕСТЬ ЦИФРА ПО ИМЕНИ F!"], "hook_text_y": 0.05,
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПОСЛЕ ДЕВЯТКИ — БУКВЫ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, откуда в числах буквы. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ЕСТЬ ЦИФРА", "ПО ИМЕНИ F!"], "b": ["ПОСЛЕ ДЕВЯТКИ", "ИДЁТ БУКВА?!"], "sticker": "9, A, B, C…",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.9)},
        # Превью: A — горят все четыре лампы, на табло F; B — после девятки на табло буква A.
        "thumb_a_at": ("эф", 1.4), "thumb_a_crop": (640, 443, 1.3),
        "thumb_b_at": ("буква а", 0.4), "thumb_b_crop": (640, 443, 1.3),
        "yt_title": "Зачем цифрам буквы A, B, C? Восьмеричная и шестнадцатеричная запись | Мур-Глитч",
        "yt_alt": ["Цифра по имени F: шестнадцатеричная система для детей",
                   "После девятки — буква: как читать числа вроде FF"],
        "yt_about": [
            "Бывают числа из одних букв — например, FF. Откуда в числах буквы? Тим и Кир в игре «Мур-Глитч» "
            "собирают лампы в группы: три лампы — одна восьмеричная цифра, четыре — одна шестнадцатеричная. "
            "Цифр от нуля до девяти на шестнадцать значений не хватает, и после девятки идут буквы: A, B, C, D, E, F.",
            "Огоньки, рычаги и лампы в ролике настоящие — так они работают в игре, рычаги котики щёлкают сами. "
            "Табло над стендом мы нарисовали, но цифра на нём записана по настоящим лампам.",
        ],
        "yt_remember": ["три двоичные цифры — это одна восьмеричная, от 0 до 7;",
                        "четыре двоичные цифры — одна шестнадцатеричная, от 0 до F;",
                        "после девятки идут буквы: A — десять, B — одиннадцать … F — пятнадцать;",
                        "восемь ламп — две шестнадцатеричные цифры: все горят — FF, это 255."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "шестнадцатеричная система",
                    "восьмеричная система", "системы счисления", "двоичная система", "hex для детей",
                    "что значит FF", "как считает компьютер", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #системысчисления",
        "yt_home": "Попробуй дома: запиши шестнадцатеричной цифрой число двенадцать. А тринадцать? "
                   "Ответ: C и D.",
        "yt_shorts": "После девятки идёт… буква! Цифра по имени F",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        by = cls.BOARD_Y
        lit_ink = "#3FA35B"
        weights = (8, 4, 2, 1)
        build, levers, lamps = bit_stand(cls.COLUMNS)
        mine = {levers[0]: "t", levers[1]: "t", levers[2]: "k", levers[3]: "k"}    # чей рычаг

        def number(ack):
            """Число на стенде: сумма весов горящих ламп."""
            return sum(weight for weight, lamp in zip(weights, lamps) if lit(ack, lamp))

        def show(ack):
            """Табло повторяет лампы: четыре двоичные цифры и одна цифра группы (после девятки — буква)."""
            bits = [lit(ack, lamp) for lamp in lamps]
            return {"board": [{"id": "b", "set": [[0, i, int(bit)] for i, bit in enumerate(bits)],
                               "ink": [[0, i, lit_ink] for i, bit in enumerate(bits) if bit]},
                              {"id": "v", "set": [[0, 0, "0123456789ABCDEF"[number(ack)]]]}]}

        state = {"bits": [False] * 4}

        def dial(value):
            """Котики ставят на лампах число value: каждый щёлкает свои рычаги, оба — одновременно."""
            want = [bool(value & weight) for weight in weights]
            turn = [lever for lever, now, new in zip(levers, state["bits"], want) if now != new]
            press(S, tim, kir, [c for c in turn if mine[c] == "t"], [c for c in turn if mine[c] == "k"],
                  {lever: new for lever, new in zip(levers, want)})
            state["bits"] = want
            ack = tim.act([{"wait": 0.2}])
            tim.act([{"setup": show(ack), "dur": 0}, {"wait": 0.25}])
            return ack

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.3},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[x, y - 1, {"coal": 8}] for x, y in levers]
                            + [[x, y, {"on": False}] for x, y in levers]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"setup": cell_tags([(x, 42.75, str(weight)) for x, weight in zip(cls.COLUMNS, weights)])},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: лампы 8, 4, 2, 1 и число", [lit(ack, lamp) for lamp in lamps], number(ack))

        # 1. Число из букв. Три лампы — восьмеричная цифра: 4, 5, 7.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "три", ack)
        boards = {"board": [{"id": "b", "at": [cls.COLUMNS[0] - 0.5, by], "cell": [32, 12], "font": 9,
                             "head": list(weights), "cells": [[0, 0, 0, 0]], "grow": 0.3, "ink": [],
                             "dim": [[0, 0]]},
                            {"id": "v", "at": [cls.CENTER - 1.0, by - 2.0], "cell": [32, 14], "font": 12,
                             "title": "восьмеричная цифра", "cells": [[0]], "grow": 0.3}]}
        S.say(tim, "n01", pause=0.0, block=False, mid=())
        began = S.vo[-1][1]
        tim.act([{"wait": at_phrase(S, "n01", "поэтому")}, {"setup": boards, "dur": 0},
                 {"wait": max(0.3, at_phrase(S, "n01", "Три лампы") - at_phrase(S, "n01", "поэтому"))}])
        seen = []
        for value in (4, 5, 7):
            ack = dial(value)
            seen.append(number(ack))
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.5, S.dur["n01"] + 0.3 - spent)}])
        S.say(tim, "t02", pause=0.3)
        S.say(tim, "k02", pause=0.2)

        # 2. Четыре лампы — шестнадцатеричная цифра: 8, 9, а дальше буквы.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "четыре", ack)
        S.say(tim, "t03", pause=0.0, block=False)
        began = S.vo[-1][1]
        tim.act([{"setup": {"board": [{"id": "b", "dim": []}, {"id": "v", "title": "шестнадцатеричная цифра"}]},
                  "dur": 0}, {"wait": at_phrase(S, "t03", "восемь")}])
        for value in (8, 9):
            ack = dial(value)
            seen.append(number(ack))
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.3, S.dur["t03"] + 0.9 - spent)}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "буква", ack)
        ack = dial(10)
        seen.append(number(ack))
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "буква а", ack)             # кадр превью: на табло буква A, облачка нет
        tim.act([{"wait": 0.8}])
        S.say(tim, "k03", pause=0.3)
        ack = S.say(tim, "n02", pause=0.0, block=False)
        began = S.vo[-1][1]
        for value, word in ((11, "одиннадцать"), (12, "двенадцать"), (13, "тринадцать"), (14, "четырнадцать"),
                            (15, "пятнадцать")):
            lead = at_phrase(S, "n02", word) + 0.5 - (ack["end_frame"] - began) / 30.0
            if lead > 0.05:
                ack = tim.act([{"wait": lead}])
            ack = dial(value)
            seen.append(number(ack))
        S.mark(tim, "эф", ack)                   # кадр превью: горят все четыре лампы, на табло F
        S.note("числа на лампах по шагам (4, 5, 7, 8 … 15):", seen)
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.6, S.dur["n02"] + 0.4 - spent)}])

        # 3. Восемь ламп — две шестнадцатеричные цифры: FF. Табло рисованное.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "байт", ack)
        left = cls.CENTER - 3.5
        byte = {"board": [{"id": "b", "remove": True}, {"id": "v", "remove": True},
                          {"id": "h", "at": [left, by], "cell": [14, 12], "font": 9, "cells": [[1] * 8], "grow": 0.4,
                           "head": [8, 4, 2, 1, 8, 4, 2, 1], "ink": [[0, i, lit_ink] for i in range(8)]},
                          {"id": "x", "at": [left, by - 2.0], "cell": [56, 14], "font": 12, "grow": 0.4,
                           "title": "две шестнадцатеричные цифры", "cells": [["F", "F"]]}]}
        dark = {"board": [{"id": "h", "set": [[0, i, 0] for i in range(8)], "ink": []},
                          {"id": "x", "set": [[0, 0, 0], [0, 1, 0]]}]}
        S.say(tim, "n03", pause=0.4, mid=[(at_phrase(S, "n03", "А восемь ламп"), byte, 0)])
        S.say(tim, "n04", pause=0.4, mid=[(at_phrase(S, "n04", "два нуля"), dark, 0)])

        # 4. Проверь себя: лампы восемь и два — это A.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        back = {"board": [{"id": "h", "remove": True}, {"id": "x", "remove": True},
                          {"id": "b", "at": [cls.COLUMNS[0] - 0.5, by], "cell": [32, 12], "font": 9,
                           "head": list(weights), "cells": [[1, 1, 1, 1]], "grow": 0.3,
                           "ink": [[0, i, lit_ink] for i in range(4)]},
                          {"id": "v", "at": [cls.CENTER - 1.0, by - 2.0], "cell": [32, 14], "font": 12,
                           "title": "шестнадцатеричная цифра", "cells": [["F"]], "grow": 0.3}]}
        S.say(tim, "n05", pause=0.2, mid=[(0.3, back, 0)])
        S.say(tim, "k04", pause=0.1)
        ack = dial(10)
        S.note("проверка: лампы 8 и 2 —", number(ack))
        tim.act([{"wait": 0.5}])
        S.say(tim, "t04", pause=0.4)

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i03"] = I03


# ------------------------------------------------------------------ I04. ПЕРЕВОД ЧИСЛА В ДРУГУЮ ЗАПИСЬ
class I04:
    """Перевод числа в двоичную запись делением на два. Стенд — те же лампы-биты, что в I02: остаток каждого
    деления котики записывают лампой, справа налево (единицы и двойки — Кир, четвёрки и восьмёрки — Тим), рычаги
    щёлкают сами. Число над стендом складывается из весов горящих ламп по настоящим лампам — так в конце и
    проверяется ответ: 8 + 4 + 1 = 13. Столбик делений и перевод в троичную запись — рисованное табло;
    яблок в кадре нет, про них только говорят."""

    SERIES = "informatics"
    TITLE = ("Как перевести число в другую запись?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ДЕЛИ ПОПОЛАМ —", "ПОЛУЧИШЬ КОД!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    BOARD_Y = 36.2                       # строка цифр кончается у ряда 37: ниже — место облачков
    COLUMNS = (362, 364, 366, 368)       # столбцы ламп 8, 4, 2, 1
    TIM_X, KIR_X = 363, 367              # каждый стоит между двумя своими рычагами
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, у нас тринадцать яблок. Как записать это лампами?"),
        "t01": ("t", "Будем делить пополам и смотреть на остаток."),
        "n01": ("n", "Чтобы перевести число в двоичную запись, его делят на два и записывают остаток. "
                     "Потом делят то, что получилось, — и так, пока не останется ноль."),
        "t02": ("t", "Тринадцать пополам — шесть, и одно яблоко лишнее."),
        "k02": ("k", "Остаток один — зажигаю единицу!"),
        "t03": ("t", "Шесть пополам — три, остатка нет."),
        "k03": ("k", "Ноль. Лампа двоек остаётся тёмной."),
        "t04": ("t", "Три пополам — один, остаток один. Зажигаю четвёрку!"),
        "t05": ("t", "Один пополам — ноль, остаток один. И восьмёрку!"),
        "n02": ("n", "Остатки читают с конца, снизу вверх: один, один, ноль, один. "
                     "Это и есть тринадцать в двоичной записи."),
        "k04": ("k", "Проверим: восемь, четыре и один — тринадцать. Сошлось!"),
        "n03": ("n", "Проверь себя: а как записать тринадцать тройками? Дели на три."),
        "k05": ("k", "На три — четыре, остаток один. Потом один — и ещё один!"),
        "n04": ("n", "Верно: один-один-один. В троичной записи места весят девять, три и один. "
                     "Девять плюс три плюс один — тринадцать."),
        "n05": ("n", "Запомни. Чтобы перевести число в другую запись, дели его на основание и записывай остатки. "
                     "Остатки читают с конца."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "k01": ["Как записать"],
        "t02": ["и одно"],
        "n01": [(0.5, "тринадцать — в двоичную?", "k"), ("и записывают", "делим на 2 — пишем остаток"),
                ("пока не останется", "и так до нуля!", "k")],
        # Кадр превью стоит в начале n02 — все лампы и столбик на месте; заметка Кира встаёт после него.
        "n02": [("снизу вверх", "с конца? снизу вверх?", "k"), ("Это и есть", "1101 — это тринадцать")],
        "n03": [(0.7, "а если тройками?", "k")],
        "n04": [(0.6, "111 — в троичной записи"), ("девять, три и один", "веса: 9, 3 и 1", "k"),
                ("Девять плюс", "9 + 3 + 1 = 13")],
    }
    CUT = [("старт", 0, "проверка", 0, {"hold": 2.5}), ("проверка", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Тринадцать яблок"), ("деление", "Делим пополам, пишем остаток"),
                ("ответ", "Читаем остатки с конца"), ("проверка", "А тройками?"), ("вывод", "Что запомнить")]
    HOOK = ("первый", -10, 135)          # первое деление: остаток один — Кир зажигает лампу единиц
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Чтобы перевести", "badge:÷", "ДЕЛИ НА ОСНОВАНИЕ", "", 0, (255, 255, 255)),
            ("и записывай", "bits", "ЗАПИСЫВАЙ ОСТАТКИ", "", 0, (255, 255, 255)),
            ("Остатки читают", "badge:1101", "ЧИТАЙ ИХ С КОНЦА", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ДЕЛИ ПОПОЛАМ —", "ПОЛУЧИШЬ КОД!"],
        "hook_say": "Тринадцать делим пополам — одно лишнее. Записываем единицу!",
        # Широкий крючок — весь кадр и подпись в одну строку у верха: слева столбик делений, над стендом число.
        "hook_text_wide": ["ДЕЛИ ПОПОЛАМ — ПОЛУЧИШЬ КОД!"], "hook_text_y": 0.05,
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ДЕЛИ И ЗАПИСЫВАЙ ОСТАТКИ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты умеешь переводить числа в двоичную запись. Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ДЕЛИ ПОПОЛАМ —", "ПОЛУЧИШЬ КОД!"], "b": ["ТРИНАДЦАТЬ —", "ЭТО 1101?!"], "sticker": "13 = 1101",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.9)},
        # Превью: A и B — все деления сделаны: горят восьмёрка, четвёрка и единица.
        "thumb_a_at": ("ответ", 1.2), "thumb_a_crop": (640, 443, 1.3),
        "thumb_b_at": ("ответ", 1.2), "thumb_b_crop": (640, 443, 1.3),
        "yt_title": "Как перевести число в другую запись? Делим на два и пишем остатки | Мур-Глитч",
        "yt_alt": ["Дели пополам — получишь код: перевод в двоичную систему для детей",
                   "Тринадцать — это 1101: как перевести число в двоичную запись"],
        "yt_about": [
            "Как записать число тринадцать нулями и единицами? Тим и Кир в игре «Мур-Глитч» делят его пополам "
            "и после каждого деления записывают остаток лампой: горит — единица, не горит — ноль. Четыре деления — "
            "и на лампах 1101. Тем же способом число переводят в любую запись: делят на основание и читают "
            "остатки с конца.",
            "Огоньки, рычаги и лампы в ролике настоящие — так они работают в игре, рычаги котики щёлкают сами. "
            "Столбик делений мы нарисовали, а число над стендом сложено из весов ламп, которые горят на самом деле.",
        ],
        "yt_remember": ["чтобы перевести число в двоичную запись, дели его на два и записывай остатки;",
                        "делить нужно, пока не останется ноль;",
                        "остатки читают с конца: последний остаток — первая цифра;",
                        "так переводят в любую запись: делят на её основание."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "двоичная система",
                    "перевод в двоичную систему", "системы счисления", "деление с остатком", "двоичный код",
                    "как считает компьютер", "троичная система", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #двоичнаясистема",
        "yt_home": "Попробуй дома: переведи в двоичную запись число десять. Дели пополам и записывай остатки. "
                   "Получилось 1010?",
        "yt_shorts": "Дели пополам — получишь код! Тринадцать в двоичной записи",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        by = cls.BOARD_Y
        lit_ink, rest_ink = "#3FA35B", "#C0532B"
        portrait = tim.portrait_center is not None
        weights = (8, 4, 2, 1)
        build, levers, lamps = bit_stand(cls.COLUMNS)
        # Столбик делений: в широком кадре — слева от стенда, в вертикальном — над числом.
        table_at = [cls.CENTER - 2.45, by - 5.75] if portrait else [355.8, by - 1.6]

        def number(ack):
            """Число на стенде: сумма весов горящих ламп."""
            return sum(weight for weight, lamp in zip(weights, lamps) if lit(ack, lamp))

        def show(ack):
            """Табло повторяет лампы: четыре цифры и число, сложенное из их весов."""
            bits = [lit(ack, lamp) for lamp in lamps]
            return {"board": [{"id": "b", "set": [[0, i, int(bit)] for i, bit in enumerate(bits)],
                               "ink": [[0, i, lit_ink] for i, bit in enumerate(bits) if bit]},
                              {"id": "v", "set": [[0, 0, number(ack)]]}]}

        def flip(tim_use, kir_use, want):
            """Щелчок рычага, лампа, табло: табло меняется по настоящей лампе."""
            press(S, tim, kir, tim_use, kir_use, want)
            ack = tim.act([{"wait": 0.2}])
            tim.act([{"setup": show(ack), "dur": 0}, {"wait": 0.25}])
            return ack

        def division(row, value, base):
            """Строка столбика: число, частное и остаток; остаток — цветом."""
            return {"board": [{"id": "d", "set": [[row, 0, value], [row, 1, value // base], [row, 2, value % base]],
                               "row": row, "ink": [[r, 2, rest_ink] for r in range(row + 1)]}]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.3},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[x, y - 1, {"coal": 8}] for x, y in levers]
                            + [[x, y, {"on": False}] for x, y in levers]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"setup": cell_tags([(x, 42.75, str(weight)) for x, weight in zip(cls.COLUMNS, weights)])},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: лампы 8, 4, 2, 1 и число", [lit(ack, lamp) for lamp in lamps], number(ack))

        # 1. Тринадцать яблок: делим пополам и пишем остаток.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        boards = {"board": [{"id": "b", "at": [cls.COLUMNS[0] - 0.5, by], "cell": [32, 12], "font": 9,
                             "head": list(weights), "cells": [[0, 0, 0, 0]], "grow": 0.3, "ink": []},
                            {"id": "v", "at": [cls.CENTER - 1.0, by - 2.05], "cell": [32, 14], "font": 12,
                             "head": ["число"], "cells": [[0]], "grow": 0.3},
                            {"id": "d", "at": table_at, "cell": [26, 11], "title": "делим на два",
                             "head": ["число", ": 2", "остаток"], "cells": [["", "", ""] for _ in range(4)],
                             "grow": 0.4, "row": None, "ink": []}]}
        S.say(tim, "n01", pause=0.3, mid=[(at_phrase(S, "n01", "его делят"), boards, 0)])

        # 2. Четыре деления: остатки — лампами, справа налево.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "деление", ack)
        seen = []
        S.say(tim, "t02", pause=0.1, mid=[(at_phrase(S, "t02", "шесть"), division(0, 13, 2), 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "первый", ack)
        S.say(tim, "k02", pause=0.0, block=False)
        ack = flip([], [levers[3]], {levers[3]: True})
        seen.append(number(ack))
        tim.act([{"wait": max(0.3, S.dur["k02"] - 0.6)}])
        S.say(tim, "t03", pause=0.1, mid=[(at_phrase(S, "t03", "три"), division(1, 6, 2), 0)])
        S.say(tim, "k03", pause=0.3)
        S.say(tim, "t04", pause=0.0, mid=[(at_phrase(S, "t04", "один"), division(2, 3, 2), 0)])
        ack = flip([levers[1]], [], {levers[1]: True})
        seen.append(number(ack))
        S.say(tim, "t05", pause=0.0, mid=[(at_phrase(S, "t05", "ноль"), division(3, 1, 2), 0)])
        ack = flip([levers[0]], [], {levers[0]: True})
        seen.append(number(ack))
        S.note("число на лампах после остатков (1, 5, 13):", seen)

        # 3. Остатки читают с конца; проверка по весам ламп.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "ответ", ack)                # кадр превью — через секунду: все лампы и столбик на месте
        read = {"board": [{"id": "d", "row": None, "mark": [[r, 2] for r in range(4)]}]}
        # Остатки читаются снизу вверх: строка столбика и её лампа на табло подсвечены вместе, по словам.
        first = at_phrase(S, "n02", "один, один, ноль", -0.2)
        pace = (at_phrase(S, "n02", "Это и есть", -0.2) - first) / 4.0
        S.say(tim, "n02", pause=0.4, mid=[(at_phrase(S, "n02", "снизу вверх"), read, 0)] + [
            (first + pace * i, {"board": [{"id": "d", "mark": [[3 - i, 2]]}, {"id": "b", "col": i}]}, 0)
            for i in range(4)] + [
            (first + pace * 4, {"board": [{"id": "d", "mark": [[r, 2] for r in range(4)]},
                                          {"id": "b", "col": None}]}, 0)])
        S.say(tim, "k04", pause=0.4)

        # 4. Проверь себя: тройками. Табло рисованное.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        third = {"board": [{"id": "d", "title": "делим на три", "head": ["число", ": 3", "остаток"], "mark": [],
                            "cells": [["", "", ""] for _ in range(3)], "row": None, "ink": []}]}
        S.say(tim, "n03", pause=0.2, mid=[(at_phrase(S, "n03", "тройками"), third, 0)])
        S.say(tim, "k05", pause=0.3, mid=[(at_phrase(S, "k05", "четыре"), division(0, 13, 3), 0),
                                          (at_phrase(S, "k05", "Потом один"), division(1, 4, 3), 0),
                                          (at_phrase(S, "k05", "и ещё один"), division(2, 1, 3), 0)])
        S.say(tim, "n04", pause=0.5, mid=[(0.3, {"board": [{"id": "d", "row": None,
                                                            "mark": [[r, 2] for r in range(3)]}]}, 0)])

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i04"] = I04


# ------------------------------------------------------------------ I08. ЧИСЛА СО ЗНАКОМ
class I08:
    """Числа со знаком. Стенд — те же лампы-биты, но левая лампа отдана под знак: её огонёк красный, и горит
    она красным. На лампах с начала набрано пять (горят четвёрка и единица). Тим зажигает знаковую лампу —
    на табло «+5» сменяется на «−5»; потом котики набирают «−3». Рычаги щёлкают сами. Число на табло — по настоящим
    лампам: знак — по красной, величина — по весам остальных. Ячейка из восьми ламп и границы чисел — рисованное
    табло; про то, что компьютер записывает минус хитрее (дополнительный код), сказано одной фразой."""

    SERIES = "informatics"
    TITLE = ("Где у числа минус?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ОДНА ЛАМПА —", "И ЭТО ДОЛГ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    BOARD_Y = 36.2                       # строка цифр кончается у ряда 37: ниже — место облачков
    COLUMNS = (362, 364, 366, 368)       # столбцы ламп: знак, 4, 2, 1
    TIM_X, KIR_X = 363, 367              # каждый стоит между двумя своими рычагами
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, лампами мы записали пять рыбок. А как записать долг?"),
        "t01": ("t", "Долг — это число с минусом. Под минус отдадим одну лампу."),
        "n01": ("n", "Чтобы хранить числа с минусом, самую левую ячейку отдают под знак. "
                     "Она не горит — значит, плюс. Горит — минус."),
        "t02": ("t", "Смотри: пять рыбок. Зажигаю красную лампу…"),
        "k02": ("k", "Было пять рыбок, а стало минус пять!"),
        "n02": ("n", "Одна ячейка ушла под знак, и для самого числа места стало меньше. Зато чисел помещается "
                     "столько же: половина с плюсом, половина с минусом."),
        "n03": ("n", "Проверь себя: какие лампы зажечь, чтобы получилось минус три?"),
        "k03": ("k", "Знак, двойку и единицу!"),
        "t03": ("t", "Верно! Минус три."),
        "n04": ("n", "В ячейке из восьми ламп без знака помещаются числа от нуля до двухсот пятидесяти пяти. "
                     "Со знаком — от минус ста двадцати восьми до ста двадцати семи."),
        "n05": ("n", "Настоящий компьютер записывает минус чуть хитрее — так, чтобы складывать и вычитать одним "
                     "и тем же сумматором. Но знак по-прежнему хранит левая ячейка."),
        "n06": ("n", "Запомни. Знак числа хранит самая левая ячейка: ноль — плюс, единица — минус. "
                     "Чисел помещается столько же, но половина из них — отрицательные."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "n01": [(0.5, "числа с минусом?", "k"), ("отдают под знак", "левая ячейка — знак"),
                ("значит, плюс", "не горит — плюс, горит — минус", "k")],
        "n02": [(0.6, "одна ячейка ушла под знак"), ("места стало меньше", "для числа — только три!", "k"),
                ("столько же", "чисел столько же: половина с минусом")],
        "n03": [(1.3, "минус три… хм!", "k")],
        "n04": [("без знака", "без знака: от 0 до 255"), ("Со знаком", "со знаком: от −128 до 127", "k")],
        "n05": [(0.4, "а настоящий компьютер?", "k"), ("чуть хитрее", "там минус хитрее"),
                ("одним и тем же", "один сумматор на всё!", "k"), ("Но знак", "а знак — в левой ячейке")],
    }
    CUT = [("старт", 0, "проверка", 0, {"hold": 2.5}), ("проверка", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Как записать долг"), ("минус", "Знаковая лампа"), ("проверка", "Проверь себя"),
                ("байт", "Восемь ламп со знаком"), ("вывод", "Что запомнить")]
    HOOK = ("минус", -15, 135)           # Тим зажигает красную лампу: на табло «+5» сменяется на «−5»
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Знак числа", "badge:±", "ЗНАК — В ЛЕВОЙ ЯЧЕЙКЕ", "", 0, (255, 255, 255)),
            ("ноль — плюс", "bits", "НОЛЬ — ПЛЮС, ЕДИНИЦА — МИНУС", "", 0, (255, 255, 255)),
            ("Чисел помещается", "badge:−", "ПОЛОВИНА ЧИСЕЛ — С МИНУСОМ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ОДНА ЛАМПА —", "И ЭТО ДОЛГ!"],
        "hook_say": "Было пять рыбок. Одна лампа — и стало минус пять!",
        # Широкий крючок — весь кадр и подпись в одну строку у верха: на табло под ней «+5» сменяется на «−5».
        "hook_text_wide": ["ОДНА ЛАМПА — И ЭТО ДОЛГ!"], "hook_text_y": 0.05,
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "МИНУС — ЭТО ОДНА ЛАМПА!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, где у числа минус. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ОДНА ЛАМПА —", "И ЭТО ДОЛГ!"], "b": ["ГДЕ У ЧИСЛА", "МИНУС?"], "sticker": "+5 → −5",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.9)},
        # Превью: A — горит красная знаковая лампа, на табло «−5»; B — набрано «−3» (через 0,85 с после
        # метки начинается реплика Тима, кадр берём раньше).
        "thumb_a_at": ("долг", 0.9), "thumb_a_crop": (640, 443, 1.3),
        "thumb_b_at": ("минус три", 0.6), "thumb_b_crop": (640, 443, 1.3),
        "yt_title": "Где у числа минус? Как компьютер хранит отрицательные числа | Мур-Глитч",
        "yt_alt": ["Одна лампа — и это долг: числа со знаком для детей",
                   "Знаковый разряд: как записать минус нулями и единицами"],
        "yt_about": [
            "Пять рыбок записать лампами легко. А как записать долг — минус пять? Тим и Кир в игре «Мур-Глитч» "
            "отдают под знак самую левую лампу: не горит — плюс, горит — минус. Одна красная лампа — и запас "
            "превращается в долг.",
            "Огоньки, рычаги и лампы в ролике настоящие — так они работают в игре, рычаги котики щёлкают сами. "
            "Табло над стендом мы нарисовали, но число на нём записано по настоящим лампам. Настоящий компьютер "
            "записывает минус чуть хитрее, но знак и у него хранит левая ячейка.",
        ],
        "yt_remember": ["знак числа хранит самая левая ячейка: ноль — плюс, единица — минус;",
                        "одна ячейка уходит под знак, и для самого числа места становится меньше;",
                        "чисел помещается столько же, но половина из них — отрицательные;",
                        "в восьми ячейках: без знака — от 0 до 255, со знаком — от −128 до 127."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "отрицательные числа",
                    "числа со знаком", "знаковый разряд", "двоичная система", "память компьютера",
                    "как компьютер хранит числа", "бит и байт", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #числа",
        "yt_home": "Попробуй дома: четыре монетки, левая — знак: орёл — минус. Выложи минус шесть. "
                   "Получилось: орёл, орёл, орёл, решка?",
        "yt_shorts": "Одна лампа — и пять рыбок стали долгом!",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        by = cls.BOARD_Y
        lit_ink, minus_ink = "#3FA35B", "#D9534F"
        weights = (4, 2, 1)
        build, levers, lamps = bit_stand(cls.COLUMNS, tint={cls.COLUMNS[0]: 1})      # знаковый огонёк — красный
        mine = {levers[0]: "t", levers[1]: "t", levers[2]: "k", levers[3]: "k"}    # чей рычаг

        def value(ack):
            """Число на стенде: знак — по красной лампе, величина — сумма весов остальных."""
            size = sum(weight for weight, lamp in zip(weights, lamps[1:]) if lit(ack, lamp))
            return -size if lit(ack, lamps[0]) else size

        def signed(number):
            return ("−" if number < 0 else "+") + str(abs(number))

        def show(ack):
            """Табло повторяет лампы: знак, три цифры и число со знаком."""
            bits = [lit(ack, lamp) for lamp in lamps]
            ink = [[0, i, minus_ink if i == 0 else lit_ink] for i, bit in enumerate(bits) if bit]
            return {"board": [{"id": "b", "set": [[0, i, int(bit)] for i, bit in enumerate(bits)], "ink": ink},
                              {"id": "v", "set": [[0, 0, signed(value(ack))]],
                               "ink": [[0, 0, minus_ink]] if bits[0] else []}]}

        state = {"bits": [False, True, False, True]}       # с начала на лампах пять

        def dial(sign, size):
            """Котики ставят на лампах число: каждый щёлкает свои рычаги, оба — одновременно."""
            want = [sign] + [bool(size & weight) for weight in weights]
            turn = [lever for lever, now, new in zip(levers, state["bits"], want) if now != new]
            press(S, tim, kir, [c for c in turn if mine[c] == "t"], [c for c in turn if mine[c] == "k"],
                  {lever: new for lever, new in zip(levers, want)})
            state["bits"] = want
            ack = tim.act([{"wait": 0.2}])
            tim.act([{"setup": show(ack), "dur": 0}, {"wait": 0.25}])
            return ack

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.3},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[x, y - 1, {"coal": 8}] for x, y in levers]
                            + [[x, y, {"on": on}] for (x, y), on in zip(levers, state["bits"])]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        names = ("знак", "4", "2", "1")
        ack = tim.act([{"setup": cell_tags([(x, 42.75, name) for x, name in zip(cls.COLUMNS, names)])},
                       {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: лампы (знак, 4, 2, 1) и число", [lit(ack, lamp) for lamp in lamps], value(ack))

        # 1. Пять рыбок и долг: под знак — левая лампа.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        first = show(ack)
        boards = {"board": [{"id": "b", "at": [cls.COLUMNS[0] - 0.5, by], "cell": [32, 12], "font": 9,
                             "head": list(names), "cells": [[0, 0, 0, 0]], "grow": 0.3, "ink": []},
                            {"id": "v", "at": [cls.CENTER - 1.0, by - 2.05], "cell": [32, 14], "font": 12,
                             "head": ["число"], "cells": [[""]], "grow": 0.3}]}
        S.say(tim, "n01", pause=0.3, mid=[(at_phrase(S, "n01", "самую левую"), boards, 0),
                                          (at_phrase(S, "n01", "самую левую") + 0.5, first, 0)])

        # 2. Красная лампа: «+5» становится «−5».
        S.say(tim, "t02", pause=0.0)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "минус", ack)
        seen = []
        ack = dial(True, 5)
        seen.append(value(ack))
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "долг", ack)                 # кадр превью — через 0,9 с, до облачка Кира: красная лампа, «−5»
        tim.act([{"wait": 1.0}])
        S.say(tim, "k02", pause=0.3)
        S.say(tim, "n02", pause=0.4)

        # 3. Проверь себя: минус три.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        S.say(tim, "n03", pause=0.2)
        S.say(tim, "k03", pause=0.1)
        ack = dial(True, 3)
        seen.append(value(ack))
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "минус три", ack)            # кадр превью — через секунду: знак, двойка и единица
        S.note("числа на лампах по шагам (−5, −3):", seen)
        tim.act([{"wait": 0.8}])
        S.say(tim, "t03", pause=0.4)

        # 4. Ячейка из восьми ламп: без знака и со знаком. Табло рисованное.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "байт", ack)
        left = cls.CENTER - 3.5
        plain = [0, 0, 0, 0, 0, 0, 1, 1]
        byte = {"board": [{"id": "b", "remove": True}, {"id": "v", "remove": True},
                          {"id": "m", "at": [left, by], "cell": [14, 12], "font": 9, "cells": [plain], "grow": 0.4,
                           "head": [128, 64, 32, 16, 8, 4, 2, 1], "side": ["3"],
                           "ink": [[0, i, lit_ink] for i, d in enumerate(plain) if d]},
                          {"id": "r", "at": [cls.CENTER - 0.4, by - 2.55], "cell": [60, 11], "grow": 0.4,
                           "side": ["без знака", "со знаком"], "cells": [["0 … 255"], [""]], "row": 0}]}
        # Левая ячейка становится знаковой; саму запись отрицательного числа в байте не показываем:
        # в компьютере она устроена иначе (дополнительный код), об этом — следующая реплика.
        with_sign = {"board": [{"id": "m", "head": ["знак", 64, 32, 16, 8, 4, 2, 1], "mark": [[0, 0]]},
                               {"id": "r", "set": [[1, 0, "−128 … 127"]], "row": 1}]}
        S.say(tim, "n04", pause=0.4, mid=[(0.2, byte, 0), (at_phrase(S, "n04", "Со знаком"), with_sign, 0)])
        S.say(tim, "n05", pause=0.4)

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i08"] = I08


# ------------------------------------------------------------------ I06. ПОЧЕМУ ДВОЙКАМИ
class I06:
    """Почему компьютер считает двойками. Одно и то же число показывают двумя способами. Прибор на десять цифр
    со стрелкой — рисованный (setup gauge, #659): стрелка дрожит между шестёркой и семёркой, и число не прочитать.
    Лампы — настоящая механика, тот же стенд, что в I02: котики зажигают четвёрку, двойку и единицу, и число
    над стендом складывается из весов горящих ламп — семь, без сомнений. Ряд из восьми цифр, свёрнутый в два
    знака, — рисованное табло."""

    SERIES = "informatics"
    TITLE = ("Почему компьютер считает двойками?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ТАМ ШЕСТЬ", "ИЛИ СЕМЬ?")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    BOARD_Y = 36.2
    COLUMNS = (362, 364, 366, 368)       # столбцы ламп 8, 4, 2, 1
    TIM_X, KIR_X = 363, 367              # каждый стоит между двумя своими рычагами
    DIAL = (364.0, 35.1)                 # центр прибора: над стендом, ниже подписи крючка и выше облачков
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, почему компьютер считает двойками? Десять цифр ведь удобнее!"),
        "t01": ("t", "Проверим! Вот прибор на десять цифр. Какое число на нём?"),
        "k02": ("k", "Шесть… или семь? Стрелка дрожит! Я не пойму!"),
        "n01": ("n", "Чтобы различать десять цифр, прибор должен быть очень точным. Чуть помеха — "
                     "и шестёрку уже не отличить от семёрки."),
        "t02": ("t", "А теперь то же число покажем лампами. Зажигай двойку и единицу!"),
        "k03": ("k", "Горит, горит, горит — семь! Тут не ошибёшься."),
        "n02": ("n", "У лампы всего два состояния: горит или не горит. Их не перепутать даже при помехах. "
                     "Поэтому внутри компьютера всё записано нулями и единицами."),
        "n03": ("n", "Проверь себя: а чем двоичная запись неудобна человеку?"),
        "k04": ("k", "Она длинная! Одни нули да единицы — легко сбиться."),
        "n04": ("n", "Верно. Поэтому люди записывают длинные ряды короче: по четыре цифры на один знак. "
                     "Восемь нулей и единиц — всего два знака."),
        "n05": ("n", "Запомни. Два состояния трудно перепутать, поэтому компьютер считает двойками. "
                     "А люди для краткости пользуются восьмеричной и шестнадцатеричной записью."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "n01": [(0.6, "десять цифр — нужна точность"), ("Чуть помеха", "помеха — и 6 как 7!", "k")],
        "n02": [(0.6, "у лампы два состояния"), ("Их не перепутать", "их не перепутать!", "k"),
                ("Поэтому внутри", "в компьютере — нули и единицы")],
        "n03": [(1.3, "хм… чем неудобна?", "k")],
        "n04": [("Поэтому люди", "а как записать короче?", "k"), ("по четыре", "четыре цифры — один знак"),
                ("Восемь нулей", "восемь цифр — два знака!", "k")],
    }
    CUT = [("старт", 0, "проверка", 0, {"hold": 2.5}), ("проверка", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Десять цифр или две"), ("стрелка", "Прибор со стрелкой"), ("лампы", "То же число лампами"),
                ("проверка", "Проверь себя"), ("вывод", "Что запомнить")]
    HOOK = ("стрелка", -20, 135)         # стрелка дрожит между шестёркой и семёркой — Кир не может прочитать число
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Два состояния", "bulb", "ДВА СОСТОЯНИЯ НЕ ПЕРЕПУТАТЬ", "", 0, (255, 255, 255)),
            ("поэтому компьютер", "bits", "КОМПЬЮТЕР СЧИТАЕТ ДВОЙКАМИ", "", 0, (255, 255, 255)),
            ("А люди", "badge:F", "ЛЮДИ ЗАПИСЫВАЮТ КОРОЧЕ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ТАМ ШЕСТЬ", "ИЛИ СЕМЬ?"],
        "hook_say": "Стрелка дрожит! Там шесть или семь?",
        # Широкий крючок — весь кадр и подпись в одну строку у верха: прибор стоит под ней.
        "hook_text_wide": ["СТРЕЛКА ДРОЖИТ: ШЕСТЬ ИЛИ СЕМЬ?"], "hook_text_y": 0.03,
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ДВА СОСТОЯНИЯ НЕ ПЕРЕПУТАТЬ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, почему компьютер считает двойками. Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью A — прибор у верха кадра, поэтому заголовок стоит ниже него, а наклейка — справа от прибора.
        "thumbs": {"a": ["ТАМ ШЕСТЬ", "ИЛИ СЕМЬ?"], "b": ["ЛАМПУ", "НЕ ПЕРЕПУТАТЬ!"], "sticker": "0 или 1",
                   "lines_y_a": 0.6, "sticker_a": (0.73, 0.3), "sticker_b": (0.5, 0.93),
                   "sticker_shorts": (0.5, 0.9)},
        # Превью: A — стрелка дрожит между шестёркой и семёркой; B — горят четвёрка, двойка и единица.
        "thumb_a_at": ("стрелка", 0.5), "thumb_a_crop": (640, 277, 1.3),
        "thumb_b_at": ("семь", 0.5), "thumb_b_crop": (640, 443, 1.3),
        "yt_title": "Почему компьютер считает двойками? Стрелка против лампы | Мур-Глитч",
        "yt_alt": ["Шесть или семь? Почему в компьютере только нули и единицы",
                   "Десять цифр или две: что надёжнее"],
        "yt_about": [
            "У людей десять цифр, а у компьютера всего две. Почему? Тим и Кир в игре «Мур-Глитч» показывают одно "
            "и то же число двумя способами. Стрелка прибора дрожит, и не понять, шесть там или семь. А лампа либо "
            "горит, либо нет — её не перепутать даже при помехах.",
            "Огоньки, рычаги и лампы в ролике настоящие — так они работают в игре, рычаги котики щёлкают сами. "
            "Прибор со стрелкой и табло мы нарисовали; число над стендом сложено из весов ламп, которые горят "
            "на самом деле.",
        ],
        "yt_remember": ["десять цифр различить трудно: нужна большая точность;",
                        "два состояния — горит и не горит — не перепутать даже при помехах;",
                        "поэтому внутри компьютера всё записано нулями и единицами;",
                        "людям такая запись длинна, и её сворачивают: четыре двоичные цифры — один знак."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "двоичная система",
                    "почему компьютер двоичный", "ноль и один", "системы счисления", "как считает компьютер",
                    "шестнадцатеричная система", "биты", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #двоичнаясистема",
        "yt_home": "Попробуй дома: покажи другу число пальцами издалека — сколько пальцев поднято из десяти? "
                   "А теперь условьтесь: свет включён — единица, выключен — ноль. Что проще разглядеть?",
        "yt_shorts": "Шесть или семь? Почему компьютер считает двойками",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        by = cls.BOARD_Y
        lit_ink = "#3FA35B"
        weights = (8, 4, 2, 1)
        build, levers, lamps = bit_stand(cls.COLUMNS)
        floor_tags = [(x, 42.75, str(weight)) for x, weight in zip(cls.COLUMNS, weights)]

        def number(ack):
            """Число на стенде: сумма весов горящих ламп."""
            return sum(weight for weight, lamp in zip(weights, lamps) if lit(ack, lamp))

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.3},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[x, y - 1, {"coal": 8}] for x, y in levers]
                            + [[x, y, {"on": False}] for x, y in levers]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"setup": cell_tags(floor_tags)}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт: лампы 8, 4, 2, 1 и число", [lit(ack, lamp) for lamp in lamps], number(ack))

        # 1. Прибор на десять цифр: стрелка дрожит между шестёркой и семёркой (рисованный прибор).
        S.say(tim, "k01", pause=0.3)
        dial = {"gauge": [{"id": "d", "kind": "dial", "at": list(cls.DIAL), "min": 0, "max": 9, "value": 6.6,
                           "marks": 9, "numbers": True, "plain": True, "shake": 0.45, "scale": 2.4,
                           "color": "#D9534F"}],
                **cell_tags(floor_tags + [(cls.DIAL[0] - 0.5, 32.85, "стрелка")])}
        S.say(tim, "t01", pause=0.2, mid=[(at_phrase(S, "t01", "Вот прибор"), dial, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "стрелка", ack)              # кадр превью — через полсекунды: прибор и тёмные лампы
        S.note("прибор: значение в статусе", ((ack.get("status") or {}).get("film") or {}).get("gauges"))
        tim.act([{"wait": 0.8}])
        S.say(tim, "k02", pause=0.3)
        S.say(tim, "n01", pause=0.4)

        # 2. То же число лампами: четвёрка — Тим, двойка и единица — Кир.
        S.say(tim, "t02", pause=0.1)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "лампы", ack)
        press(S, tim, kir, [levers[1]], [levers[2], levers[3]],
              {levers[0]: False, levers[1]: True, levers[2]: True, levers[3]: True})
        ack = tim.act([{"wait": 0.2}])
        seen = number(ack)
        value = {"board": [{"id": "v", "at": [367.4, 34.7], "cell": [32, 14], "font": 12, "head": ["лампы"],
                            "cells": [[seen]], "grow": 0.3}]}
        tim.act([{"setup": value, "dur": 0}, {"wait": 0.4}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "семь", ack)                 # кадр превью — через полсекунды: горят три лампы, на табло семь
        S.note("число на лампах:", seen)
        tim.act([{"wait": 0.9}])
        S.say(tim, "k03", pause=0.3)
        S.say(tim, "n02", pause=0.4)

        # 3. Проверь себя: двоичная запись длинная — её сворачивают по четыре цифры. Табло рисованное.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        S.say(tim, "n03", pause=0.2)
        S.say(tim, "k04", pause=0.3)
        left = cls.CENTER - 3.5
        digits = [1, 0, 1, 1, 0, 1, 0, 1]
        row = {"gauge": False, **cell_tags(floor_tags),
               "board": [{"id": "v", "remove": True},
                         {"id": "h", "at": [left, by], "cell": [14, 12], "font": 9, "cells": [digits], "grow": 0.4,
                          "head": [8, 4, 2, 1, 8, 4, 2, 1], "ink": [[0, i, lit_ink] for i, d in enumerate(digits) if d]}]}
        pair = {"board": [{"id": "x", "at": [left, by - 2.0], "cell": [56, 14], "font": 12, "grow": 0.4,
                           "title": "два знака вместо восьми", "cells": [["B", "5"]]}]}
        S.say(tim, "n04", pause=0.5, mid=[(0.3, row, 0), (at_phrase(S, "n04", "Восемь нулей"), pair, 0)])

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i06"] = I06


# ------------------------------------------------------------------ I01. ПОЗИЦИОННАЯ ЗАПИСЬ
class I01:
    """Позиционная запись числа. Кир считает улов по зарубкам и сбивается на тринадцатой. Десятки и единицы —
    настоящая схема: огонёк → нажимная плитка → счётчик единиц → счётчик десятков. Кир шагает на плитку по шагу
    на зарубку, на десятом и двадцатом шаге перенос уходит в десятки; на счётчиках 2 и 3 — число режиссёр читает
    из игры. Счёт идёт без слов и в монтаже ускорен. Зарубки и таблицы — рисованное табло, и в ролике это
    сказано: одна и та же двойка в числе 222 весит двести, двадцать и два; римская запись XXIII — знак весит
    одинаково, где бы ни стоял, и знаков выходит пять вместо двух. Шаги табло идут по словам реплик."""

    SERIES = "informatics"
    TITLE = ("Почему цифра стоит на своём месте?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("23 ЗАРУБКИ —", "И Я СБИЛСЯ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Луч идёт справа налево, поэтому число читается как на бумаге: десятки слева, единицы справа.
    # Плитка стоит вплотную к единицам: так весь стенд с сундуком помещается в вертикальный кадр.
    CHEST_X, TENS_X, UNITS_X, PLATE_X, EMBER_X = 361, 363, 365, 366, 368
    KIR_X, TIM_X = 367, 370              # Кир — у плитки, Тим — правее огонька
    STEPS = 23                           # зарубок на табло и шагов на плитку
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, я считаю улов по зарубкам. Раз, два, три, четыре, пять, шесть…"),
        "k02": ("k", "…двенадцать, тринадцать… Ой, я сбился! Сколько тут палочек?"),
        "t01": ("t", "Зарубки — самая простая запись. Но большое число по ним не прочитать."),
        "t02": ("t", "Давай сложим их по десять."),
        "k03": ("k", "Два десятка и ещё три. Двадцать три рыбки!"),
        "n01": ("n", "В нашей записи вес цифры зависит от её места. Двойка стоит на втором месте с конца — "
                     "это два десятка. Тройка на первом — три единицы."),
        "n02": ("n", "Одна и та же цифра может весить по-разному. В числе двести двадцать два первая двойка — "
                     "это двести, вторая — двадцать, третья — просто два."),
        "n03": ("n", "Такая запись называется позиционной. Десяти цифр в ней хватает на любое число."),
        "t03": ("t", "А у древних римлян знак весил одинаково, где бы ни стоял."),
        "n04": ("n", "Двадцать три по-римски — это два знака по десять и три единицы: пять знаков вместо двух. "
                     "Большие числа выходят длинными, и считать ими трудно."),
        "n05": ("n", "Проверь себя: сколько весит семёрка в числе семьсот пять?"),
        "k04": ("k", "Она на третьем месте с конца… Семьсот!"),
        "n06": ("n", "Запомни. В позиционной записи вес цифры зависит от её места. "
                     "Поэтому десяти цифр хватает на любое число."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "n01": [(0.8, "вес цифры — от места?", "k"), ("Двойка стоит", "двойка — два десятка"),
                ("Тройка", "а тройка — три единицы!", "k")],
        # Кадр превью B стоит на словах «это двести»: заметки вокруг него нет — ни прежней, ни новой.
        "n02": [(0.5, "одна цифра — разный вес?", "k"), ("В числе", "смотри: 222"),
                ("— двадцать", "двести, двадцать и два!", "k")],
        "n03": [(0.6, "позиционная запись"), ("Десяти цифр", "десять цифр — любое число!", "k")],
        "n04": [(0.4, "по-римски?", "k"), ("два знака", "X и X — два десятка"),
                ("пять знаков", "пять знаков вместо двух!", "k"), ("Большие числа", "большое число — длинное"),
                ("считать ими", "и считать трудно…", "k")],
        "n05": [("сколько весит", "на каком она месте?")],
    }
    CUT = [("старт", 0, "счёт", 0, {"hold": 2.5}),
           ("счёт", 0, "сосчитал", 0, {"speed": 4.0, "label": "ускорено ×4"}),      # двадцать три шага Кира
           ("сосчитал", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Улов по зарубкам"), ("десятки", "Складываем по десять"),
                ("разряды", "Вес цифры зависит от места"), ("рим", "А у римлян иначе"), ("проверка", "Проверь себя"),
                ("вывод", "Что запомнить")]
    HOOK = ("сбился", -75, 135)          # Кир считает зарубки, доходит до тринадцатой и сбивается
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("В позиционной записи", "badge:222", "ВЕС ЦИФРЫ ЗАВИСИТ ОТ МЕСТА", "", 0, (255, 255, 255)),
            ("Поэтому десяти", "badge:0…9", "ДЕСЯТИ ЦИФР ХВАТАЕТ НА ЛЮБОЕ ЧИСЛО", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["23 ЗАРУБКИ —", "И Я СБИЛСЯ!"],
        "hook_say": "Раз, два, три… Ой, сбился! А ведь зарубок всего двадцать три.",
        # Широкий крючок — весь кадр и подпись в одну строку у верха: зарубки стоят под ней.
        "hook_text_wide": ["23 ЗАРУБКИ — И Я СБИЛСЯ!"], "hook_text_y": 0.04,
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "У КАЖДОЙ ЦИФРЫ СВОЁ МЕСТО!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, зачем цифре своё место. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Табло стоит у верха кадра, поэтому заголовок превью — ниже него.
        "thumbs": {"a": ["23 ЗАРУБКИ —", "И Я СБИЛСЯ!"], "b": ["ДВОЙКА ВЕСИТ", "ДВЕСТИ?!"], "sticker": "ЦИФРА НА МЕСТЕ!",
                   "lines_y_a": 0.6, "lines_y_b": 0.6, "sticker_a": (0.5, 0.08), "sticker_b": (0.5, 0.08),
                   "sticker_shorts": (0.5, 0.9)},
        # Превью: A — ряд зарубок, Кир сбился; B — табло разрядов числа 222.
        "thumb_a_at": ("палочки", 0.5), "thumb_a_crop": (640, 277, 1.3),
        "thumb_b_at": ("двести", 0.6), "thumb_b_crop": (640, 277, 1.3),
        "yt_title": "Почему цифра стоит на своём месте? Позиционная запись числа | Мур-Глитч",
        "yt_alt": ["Двадцать три зарубки: зачем цифрам разряды",
                   "Почему двойка может весить двести: системы счисления для детей"],
        "yt_about": [
            "Кир считает улов по зарубкам — и сбивается на тринадцатой. Тим в игре «Мур-Глитч» показывает способ "
            "лучше: сложить по десять. Два десятка и три единицы — двадцать три. В такой записи вес цифры зависит "
            "от места, и десяти цифр хватает на любое число. А вот у древних римлян знак весил одинаково, "
            "где бы ни стоял, — и числа выходили длинными.",
            "Счётчики в этом ролике настоящие: Кир шагает на плитку, и они считают сами — такую схему можно собрать "
            "в игре. Зарубки и таблицы мы нарисовали.",
        ],
        "yt_remember": ["зарубки — самая простая запись, но большое число по ним не прочитать;",
                        "в позиционной записи вес цифры зависит от её места;",
                        "одна и та же цифра может значить и два, и двадцать, и двести;",
                        "десяти цифр хватает, чтобы записать любое число."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "системы счисления",
                    "позиционная система счисления", "разряды числа", "римские цифры", "зарубки",
                    "как записывают числа", "десятки и единицы", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #системысчисления",
        "yt_home": "Попробуй дома: запиши число тридцать восемь римскими знаками. Сколько знаков получилось? "
                   "Ответ: семь — XXXVIII.",
        "yt_shorts": "Двадцать три зарубки — и я сбился! Зачем цифрам место",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        mid_x = cls.CENTER
        heavy = "#C0532B"

        def places(digits, weights, title, fresh=False):
            """Табло разрядов: цифры и их веса под сотнями, десятками и единицами."""
            entry = {"id": "p", "title": title, "set": [[0, i, d] for i, d in enumerate(digits)]
                     + [[1, i, w] for i, w in enumerate(weights)], "ink": [[1, i, heavy] for i in range(3)]}
            if fresh:
                entry.update({"at": [mid_x - 2.0, 34.4], "cell": [30, 13], "font": 11, "grow": 0.5,
                              "head": ["сотни", "десятки", "единицы"], "side": ["цифра", "вес"],
                              "cells": [["", "", ""], ["", "", ""]]})
            return entry

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.3},
                 {"setup": {"build": [[cls.CHEST_X, G, "Chest"], [cls.TENS_X, G, "Counter", 0],
                                      [cls.UNITS_X, G, "Counter", 0], [cls.PLATE_X, G, "Plate"],
                                      [cls.EMBER_X, G, "Ember", 2, 1]]}},
                 {"setup": {"machine_set": [[cls.EMBER_X, G, {"coal": 8}]]}}, {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        # Плитка без подписи: она вплотную к единицам, и две подписи легли бы друг на друга.
        ack = tim.act([{"setup": cell_tags([(cls.CHEST_X, 42.75, "улов"), (cls.TENS_X, 42.75, "дес."),
                                            (cls.UNITS_X, 42.75, "ед.")])}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)

        # 1. Зарубки: Кир считает и сбивается на тринадцатой.
        tally = {"board": [{"id": "z", "at": [mid_x - 4.3, 35.0], "cell": [6, 13], "font": 10, "title": "зарубки",
                            "cells": [["|"] * 23], "grow": 0.4, "col": None}]}

        def finger(col):
            return {"board": [{"id": "z", "col": col}]}

        first = at_phrase(S, "k01", "Раз")
        pace = max(0.2, (S.dur["k01"] - first) / 6.0)
        S.say(tim, "k01", pause=0.0, mid=[(0.2, tally, 0)] + [(first + pace * i, finger(i), 0) for i in range(6)])
        ack = tim.act([{"setup": finger(10), "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "сбился", ack)
        lost = at_phrase(S, "k02", "Ой")
        S.say(tim, "k02", pause=0.3, mid=[(0.35 * lost, finger(11), 0), (0.75 * lost, finger(12), 0),
                                          (lost, finger(None), 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "палочки", ack)              # кадр превью — через полсекунды: ряд зарубок, облачка нет
        tim.act([{"wait": 0.9}])
        S.say(tim, "t01", pause=0.3)

        # 2. По десять: настоящий счёт. Кир шагает на плитку — по шагу на зарубку; счётчики складывают сами.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "десятки", ack)
        S.say(tim, "t02", pause=0.3)

        def digits():
            """Что на счётчиках: (десятки, единицы, сколько импульсов сосчитано) — из игры."""
            ack = tim.act([{"setup": {"mprobe": [cls.TENS_X, G, cls.UNITS_X, G]}, "dur": 0}, {"wait": 0.05}])
            found = {tuple(m["cell"]): m for m in ack.get("mprobe") or []}
            tens, units = found.get((cls.TENS_X, G), {}), found.get((cls.UNITS_X, G), {})
            return tens.get("value"), units.get("value"), units.get("counted", 0)

        # Тим подсказывает без голоса; облачко гаснет до ускоренного куска.
        tim.act([{"setup": {"say": {"who": TIM, "text": "шаг на плитку — одна зарубка", "t": 2.2}}, "dur": 0},
                 {"wait": 2.5}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "счёт", ack)
        # Шаг на плитку и обратно: плитка нажата, пока котик задевает её клетку; проверяет она раз в 0,1 с.
        hop = [{"hold": {"keys": {"65": True}}, "until": f"x<{cls.PLATE_X + 1.15}", "max": 1.0}, {"wait": 0.2},
               {"hold": {"keys": {"68": True}}, "until": f"x>{cls.PLATE_X + 1.3}", "max": 1.0}, {"wait": 0.2}]
        hops = hop * cls.STEPS
        walking = {"on": True}

        def walk():
            kir.soft(hops, timeout=180)
            walking["on"] = False

        def follow():
            """Палец на табло зарубок идёт за настоящим счётом: сосчитанная зарубка подсвечена."""
            shown = 0
            while walking["on"]:
                seen = digits()[2]
                if seen != shown and 0 < seen <= cls.STEPS:
                    tim.act([{"setup": finger(seen - 1), "dur": 0}, {"wait": 0.05}])
                    shown = seen

        EP.both(walk, follow)
        # Шаг, который плитка не заметила, Кир делает ещё раз.
        for _extra in range(cls.STEPS):
            if digits()[2] >= cls.STEPS:
                break
            kir.soft(hop)
        kir.soft([{"face": -1}])
        tens_now, units_now, seen = digits()
        S.note("на счётчиках после шагов Кира (десятки, единицы, импульсов):", [tens_now, units_now, seen])
        if (tens_now, units_now, seen) != (2, 3, cls.STEPS):
            raise RuntimeError(f"на счётчиках {tens_now}{units_now}, импульсов {seen}, а в реплике двадцать три")
        ack = tim.act([{"setup": finger(None), "dur": 0}, {"wait": 0.3}])
        S.mark(tim, "сосчитал", ack)
        S.say(tim, "k03", pause=0.4)

        # 3. Разряды: вес цифры зависит от места.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "разряды", ack)
        number = {"board": [{"id": "z", "remove": True}, places(["", 2, 3], ["", "", ""], "двадцать три", fresh=True)]}
        S.say(tim, "n01", pause=0.4, mid=[
            (0.3, number, 0),
            (at_phrase(S, "n01", "это два десятка"), {"board": [{"id": "p", "set": [[1, 1, 20]], "col": 1}]}, 0),
            (at_phrase(S, "n01", "Тройка"), {"board": [{"id": "p", "set": [[1, 2, 3]], "col": 2}]}, 0)])
        twos = {"board": [dict(places([2, 2, 2], ["", "", ""], "двести двадцать два"), col=None)]}
        S.say(tim, "n02", pause=0.0, block=False)
        began = S.vo[-1][1]
        tim.act([{"wait": at_phrase(S, "n02", "В числе")}, {"setup": twos, "dur": 0},
                 {"wait": max(0.2, at_phrase(S, "n02", "это двести") - at_phrase(S, "n02", "В числе"))},
                 {"setup": {"board": [{"id": "p", "set": [[1, 0, 200]], "col": 0}]}, "dur": 0}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "двести", ack)               # кадр превью — через 0,6 с: под первой двойкой — двести
        tim.act([{"wait": max(0.2, at_phrase(S, "n02", "вторая") - at_phrase(S, "n02", "это двести"))},
                 {"setup": {"board": [{"id": "p", "set": [[1, 1, 20]], "col": 1}]}, "dur": 0},
                 {"wait": max(0.2, at_phrase(S, "n02", "третья") - at_phrase(S, "n02", "вторая"))},
                 {"setup": {"board": [{"id": "p", "set": [[1, 2, 2]], "col": 2}]}, "dur": 0}])
        ack = tim.act([{"wait": 0.05}])
        spent = (ack["end_frame"] - began) / 30.0
        tim.act([{"wait": max(0.4, S.dur["n02"] + 0.4 - spent)}])
        S.say(tim, "n03", pause=0.4, mid=[(0.2, {"board": [{"id": "p", "col": None}]}, 0)])

        # 4. Римская запись: знак весит одинаково, где бы ни стоял.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "рим", ack)
        roman = {"board": [{"id": "p", "remove": True},
                           {"id": "r", "at": [mid_x - 2.0, 34.4], "cell": [18, 13], "font": 11, "grow": 0.5,
                            "title": "по-римски: двадцать три", "side": ["знак", "вес"],
                            "cells": [["X", "X", "I", "I", "I"], [10, 10, 1, 1, 1]],
                            "ink": [[1, i, heavy] for i in range(5)]}]}
        S.say(tim, "t03", pause=0.3, mid=[(0.4 * S.dur["t03"], roman, 0)])
        S.say(tim, "n04", pause=0.4)

        # 5. Проверь себя: семёрка в числе 705.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        seven = {"board": [{"id": "r", "remove": True}, places([7, 0, 5], ["?", "", ""], "семьсот пять", fresh=True)]}
        S.say(tim, "n05", pause=0.2, mid=[(0.3, seven, 0)])
        S.say(tim, "k04", pause=0.4, mid=[
            (at_phrase(S, "k04", "Семьсот"), {"board": [{"id": "p", "set": [[1, 0, 700]], "col": 0}]}, 0)])

        # 6. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i01"] = I01


# ------------------------------------------------------------------ I09. ОГРОМНЫЕ ЧИСЛА
class I09:
    """Как записать огромное число коротко: значащие цифры и порядок. Рисованный слой: в кадре котики, всё
    остальное — табло, и в ролике это сказано. Кир записывает расстояние до звезды, сорок триллионов километров,
    в восемь клеток — нули не помещаются. Тим делит запись на две части: цифры и порядок (на сколько мест сдвинуть
    запятую). Таблица: число выросло в десять раз — цифры те же, порядок на единицу больше. Проверка: к огромному
    числу прибавили единицу — в цифры она не поместилась, запись не изменилась. Шаги табло идут по словам реплик."""

    SERIES = "informatics"
    TITLE = ("Как записать огромное число коротко?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЭТО ЧИСЛО", "НЕ ВЛЕЗАЕТ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    TIM_X, KIR_X = 363, 368
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, до той звезды сорок триллионов километров! Сейчас запишу."),
        "k02": ("k", "Четыре, ноль, ноль, ноль… Тут нулей больше, чем клеток!"),
        "t01": ("t", "А ты не пиши все нули. Запиши цифры и сколько раз сдвинуть запятую."),
        "n01": ("n", "Так компьютер хранит очень большие и очень маленькие числа. Отдельно — значащие цифры, "
                     "отдельно — порядок: на сколько мест сдвинуть запятую."),
        "n02": ("n", "Смотри: число стало в десять раз больше — цифры те же, а порядок вырос на единицу."),
        "k03": ("k", "Значит, у моей звезды цифры — четыре, а порядок — тринадцать!"),
        "n03": ("n", "Проверь себя: что изменится в такой записи, если прибавить к числу единицу?"),
        "k04": ("k", "Единица в цифры не влезет… Ничего не изменится!"),
        "n04": ("n", "Верно. Места под цифры мало, поэтому такие числа хранятся приближённо: мелочь теряется."),
        "n05": ("n", "Запомни. Огромное число хранят двумя частями: значащие цифры и порядок. "
                     "Места мало, поэтому такие числа хранятся приближённо."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "k01": ["Сейчас запишу"],
        "t01": ["Запиши цифры"],
        "k03": ["а порядок"],
        "n01": [(0.6, "и компьютер так умеет?", "k"), ("значащие цифры", "цифры: 4,0"),
                ("на сколько мест", "порядок: сдвинь на 13 мест", "k")],
        "n02": [("цифры те же", "цифры те же, порядок +1")],
        "n03": [(1.0, "а что изменится?", "k")],
        "n04": [(0.7, "места под цифры мало"), ("хранятся приближённо", "число хранят примерно", "k")],
    }
    CUT = [("старт", 0, "порядок", 0, {"hold": 2.5}), ("порядок", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Сорок триллионов километров"), ("части", "Цифры и порядок"),
                ("порядок", "В десять раз больше"), ("проверка", "Проверь себя"), ("вывод", "Что запомнить")]
    HOOK = ("клетки", -5, 135)           # Кир пишет нули в восемь клеток — и клетки кончаются
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Огромное число", "badge:4,0", "ДВЕ ЧАСТИ: ЦИФРЫ И ПОРЯДОК", "", 0, (255, 255, 255)),
            ("Места мало", "badge:~", "ТАКИЕ ЧИСЛА — ПРИБЛИЖЁННЫЕ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЭТО ЧИСЛО", "НЕ ВЛЕЗАЕТ!"],
        "hook_say": "Сорок триллионов километров! Тут нулей больше, чем клеток!",
        # Широкий крючок — весь кадр и подпись в одну строку у верха: клетки с нулями стоят под ней.
        "hook_text_wide": ["ТУТ НУЛЕЙ БОЛЬШЕ, ЧЕМ КЛЕТОК!"], "hook_text_y": 0.03,
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ЦИФРЫ И ПОРЯДОК!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как уместить огромное число в несколько клеток. Ставь лайк и подписывайся "
                     "на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Табло стоит у верха кадра, поэтому заголовок превью — ниже него.
        "thumbs": {"a": ["ЭТО ЧИСЛО", "НЕ ВЛЕЗАЕТ!"], "b": ["ЧЕТЫРЕ", "И 13 НУЛЕЙ"], "sticker": "40 000 000 000 000",
                   "lines_y_a": 0.6, "lines_y_b": 0.6, "sticker_a": (0.5, 0.08), "sticker_b": (0.5, 0.08),
                   "sticker_shorts": (0.5, 0.9)},
        # Превью: A — восемь клеток заняты, нули не влезли; B — запись в две части: цифры и порядок.
        "thumb_a_at": ("не влезло", 0.5), "thumb_a_crop": (640, 277, 1.3),
        "thumb_b_at": ("звезда", 0.8), "thumb_b_crop": (640, 277, 1.3),
        "yt_title": "Как записать огромное число коротко? Цифры и порядок | Мур-Глитч",
        "yt_alt": ["Число не влезает: как компьютер хранит огромные числа",
                   "Сорок триллионов в двух клетках: значащие цифры и порядок"],
        "yt_about": [
            "До ближайшей звезды — сорок триллионов километров. Кир в игре «Мур-Глитч» хочет записать это число, "
            "но нулей больше, чем клеток. Тим показывает, как делает компьютер: хранит отдельно значащие цифры "
            "и отдельно порядок — на сколько мест сдвинуть запятую. Места мало, поэтому такие числа хранятся "
            "приближённо: если прибавить к огромному числу единицу, запись не изменится.",
            "В этом ролике настоящие только котики. Клетки и таблицы мы нарисовали.",
        ],
        "yt_remember": ["очень большие и очень маленькие числа хранят двумя частями;",
                        "первая часть — значащие цифры, вторая — порядок: на сколько мест сдвинуть запятую;",
                        "число выросло в десять раз — цифры те же, порядок на единицу больше;",
                        "места под цифры мало, поэтому такие числа хранятся приближённо."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "вещественные числа",
                    "мантисса и порядок", "числа с плавающей запятой", "огромные числа", "как компьютер хранит числа",
                    "расстояние до звезды", "приближённые числа", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #числа",
        "yt_home": "Попробуй дома: запиши двумя частями число шесть миллионов. Какие цифры и какой порядок? "
                   "Ответ: шесть и шесть нулей.",
        "yt_shorts": "Число не влезает! Как записать сорок триллионов",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        mid_x = cls.CENTER
        accent = "#C0532B"

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)

        # 1. Восемь клеток: нули не помещаются.
        cells = {"board": [{"id": "w", "at": [mid_x - 3.5, 34.6], "cell": [14, 14], "font": 11, "grow": 0.4,
                            "title": "восемь клеток", "cells": [[""] * 8]}]}
        S.say(tim, "k01", pause=0.3, mid=[(at_phrase(S, "k01", "Сейчас запишу"), cells, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "клетки", ack)
        stop = at_phrase(S, "k02", "Тут нулей")
        pace = max(0.15, stop / 8.0)
        writing = [(pace * i, {"board": [{"id": "w", "set": [[0, i, 4 if i == 0 else 0]]}]}, 0) for i in range(8)]
        full = {"board": [{"id": "w", "title": "не влезло ещё шесть нулей", "mark": [[0, 7]]}]}
        S.say(tim, "k02", pause=0.0, mid=writing + [(stop + 0.3, full, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "не влезло", ack)            # кадр превью — через полсекунды: клетки заняты, облачка нет
        tim.act([{"wait": 0.9}])

        # 2. Две части: цифры и порядок.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "части", ack)
        S.say(tim, "t01", pause=0.3)
        parts = {"board": [{"id": "w", "remove": True},
                           {"id": "e", "at": [mid_x - 2.4, 34.6], "cell": [38, 14], "font": 12, "grow": 0.4,
                            "title": "сорок триллионов", "head": ["цифры", "порядок"], "cells": [["4,0", 13]],
                            "ink": [[0, 1, accent]]}]}
        S.say(tim, "n01", pause=0.4, mid=[(at_phrase(S, "n01", "Отдельно"), parts, 0)])

        # 3. В десять раз больше: цифры те же, порядок растёт.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "порядок", ack)
        table = {"board": [{"id": "e", "remove": True},
                           {"id": "s", "at": [mid_x - 3.55, 34.0], "cell": [38, 11], "font": 9, "grow": 0.0,
                            "head": ["число", "цифры", "порядок"], "cells": [["400", "4,0", 2]],
                            "ink": [[0, 2, accent]]}]}

        def grown(row, number, order):
            return {"board": [{"id": "s", "set": [[row, 0, number], [row, 1, "4,0"], [row, 2, order]], "row": row,
                               "ink": [[r, 2, accent] for r in range(row + 1)]}]}

        length = S.dur["n02"]
        S.say(tim, "n02", pause=0.4, mid=[(0.2, table, 0),
                                          (at_phrase(S, "n02", "число стало"), grown(1, "4 000", 3), 0),
                                          (0.5 * (at_phrase(S, "n02", "цифры те же") + length), grown(2, "40 000", 4), 0)])
        star = {"board": [{"id": "s", "remove": True},
                          {"id": "e", "at": [mid_x - 2.4, 34.6], "cell": [38, 14], "font": 12, "grow": 0.3,
                           "title": "до звезды, километров", "head": ["цифры", "порядок"], "cells": [["4,0", 13]],
                           "ink": [[0, 1, accent]]}]}
        S.say(tim, "k03", pause=0.0, mid=[(0.2, star, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "звезда", ack)               # кадр превью — через 0,8 с: облачко Кира уже погасло
        tim.act([{"wait": 0.9}])

        # 4. Проверь себя: прибавили единицу — запись не изменилась.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        plus = {"board": [{"id": "e", "title": "прибавили единицу", "mark": [[0, 0]]}]}
        same = {"board": [{"id": "e", "title": "запись та же", "mark": [[0, 0], [0, 1]]}]}
        S.say(tim, "n03", pause=0.2, mid=[(at_phrase(S, "n03", "если прибавить"), plus, 0)])
        S.say(tim, "k04", pause=0.3, mid=[(at_phrase(S, "k04", "Ничего"), same, 0)])
        S.say(tim, "n04", pause=0.5)

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i09"] = I09


# ------------------------------------------------------------------ I12. ПОИСК ПО ДВУМ СЛОВАМ
class I12:
    """Как искать сразу по двум словам: «И» сужает поиск, «ИЛИ» расширяет, «НЕ» берёт всё остальное, а в длинном
    запросе сначала выполняют «НЕ», потом «И», потом «ИЛИ». Постановка: стеллаж с шестью настоящими сундуками,
    в них настоящие припасы — яблоки, грибы и вишни. Рисунок съёмки: значки припасов над сундуками, круги множеств,
    строка запроса на балке и памятка порядка. Найденные сундуки остаются светлыми, остальные уходят в тень.
    Шаги рисунка идут по словам реплик; сколько сундуков нашлось, режиссёр сверяет по статусу кадра."""

    SERIES = "informatics"
    TITLE = ("Как искать сразу по двум словам?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ДОБАВИЛ СЛОВО —", "НАШЛОСЬ МЕНЬШЕ!")
    CENTER = 364.5                       # на клетку левее обычного: стеллаж не касается дома
    CAM_Y = 34.96                        # над стеллажом остаётся полоса неба — под подпись крючка
    ZOOM = 2.9                           # широкий кадр — 27 клеток; в вертикальном PD.cam держит зум 3
    C0 = 363                             # столбец сундука, где есть и яблоки, и грибы
    LEFT, RIGHT = C0 - 4, C0 + 6         # крайние столбцы стеллажа: 11 клеток — вся ширина вертикального кадра
    TOP, SHELF, ROW = 29, 35, 34         # балка с запросом, полка и ряд сундуков
    TIM_X, KIR_X = LEFT + 1, C0 + 4
    # Что лежит в сундуке — буквы кругов, в которые он попадает: a — яблоки, b — грибы, c — вишни.
    CHESTS = {C0 - 3: "a", C0 - 2: "a", C0: "ab", C0 + 2: "b", C0 + 3: "b", C0 + 5: "c"}
    # Круги: центр на границе значка и сундука, радиус — чтобы свои сундуки вошли целиком, а чужие остались снаружи.
    CIRCLES = [[C0 - 0.75, ROW, 2.55], [C0 + 1.75, ROW, 2.55], [C0 + 5.5, ROW, 1.15]]
    BOX = [LEFT + 0.1, TOP + 1.1, RIGHT + 0.9, SHELF + 1.9]      # рамка «всего» — задняя стенка стеллажа
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, на складе шесть сундуков. Как быстро найти нужный?"),
        "t01": ("t", "Как в поиске — по словам. Первое слово: «яблоки»."),
        "k02": ("k", "Нашлось три сундука!"),
        "k03": ("k", "Добавлю слово: яблоки И грибы."),
        "k04": ("k", "Остался один? Я же добавил слово! Почему нашлось меньше?"),
        "t02": ("t", "Слово «И» требует сразу оба: и яблоки, и грибы в одном сундуке."),
        "n01": ("n", "Логическое «И» сужает поиск: подходит только то, что лежит в обоих кругах сразу."),
        "t03": ("t", "А теперь вместо «И» поставим «ИЛИ»."),
        "n02": ("n", "Проверь себя: сундуков найдётся больше или меньше?"),
        "k05": ("k", "Больше! Годится любой, где есть хоть что-то одно. Целых пять!"),
        "n03": ("n", "Логическое «ИЛИ» расширяет поиск: подходит всё, что попало хотя бы в один круг."),
        "t04": ("t", "Третье слово — «НЕ». Ищем: НЕ яблоки."),
        "k06": ("k", "Три сундука: два с грибами и вишни. Всё, что снаружи круга!"),
        "n04": ("n", "А в каком порядке выполнять длинный запрос? Сначала «НЕ», потом «И» и только потом «ИЛИ». "
                     "Как в примерах: умножение раньше сложения."),
        "t05": ("t", "Проверим: вишни ИЛИ яблоки И грибы. Сначала «И» — один сундук."),
        "t06": ("t", "Потом «ИЛИ вишни» — прибавляем ещё один. Нашлось два."),
        "k07": ("k", "А если я хочу сначала «ИЛИ»?"),
        "t07": ("t", "Тогда ставь скобки: их выполняют первыми. И ответ уже другой!"),
        "n05": ("n", "Запомни. «И» сужает поиск, «ИЛИ» расширяет, «НЕ» берёт всё, что снаружи. "
                     "Сначала выполняют «НЕ», потом «И», потом «ИЛИ», а скобки — раньше всех."),
    }
    TTS_TEXT = {   # слова-операции без кавычек: так синтезатор читает их с ударением, а не скороговоркой
        "k03": "Добавлю слово: яблоки — и — грибы.",
        "t02": "Слово И требует сразу оба: и яблоки, и грибы в одном сундуке.",
        "n01": "Логическое И сужает поиск: подходит только то, что лежит в обоих кругах сразу.",
        "t03": "А теперь вместо И поставим ИЛИ.",
        "n03": "Логическое ИЛИ расширяет поиск: подходит всё, что попало хотя бы в один круг.",
        "t04": "Третье слово — НЕ. Ищем: не яблоки.",
        "n04": "А в каком порядке выполнять длинный запрос? Сначала НЕ, потом И, и только потом ИЛИ. "
               "Как в примерах: умножение раньше сложения.",
        "t05": "Проверим: вишни — или — яблоки — и — грибы. Сначала И — один сундук.",
        "t06": "Потом ИЛИ вишни — прибавляем ещё один. Нашлось два.",
        "k07": "А если я хочу сначала ИЛИ?",
        "n05": "Запомни. И — сужает поиск. ИЛИ — расширяет. НЕ — берёт всё, что снаружи. "
               "Сначала выполняют НЕ, потом И, потом ИЛИ, а скобки — раньше всех.",
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "k05": ["Целых пять"],
        "t06": ["Нашлось два"],
        "n01": [(0.5, "«И» сужает поиск"), ("что лежит", "только в обоих кругах сразу")],
        "n02": [(1.2, "больше или меньше?", "k")],
        "n04": [(0.5, "а порядок какой?", "k"), ("потом «И»", "«НЕ», потом «И», потом «ИЛИ»"),
                ("Как в примерах", "как умножение и сложение!", "k")],
    }
    CUT = [("старт", 0, "или", 0, {"hold": 2.5}), ("или", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Шесть сундуков и одно слово"), ("добавил", "И: нашлось меньше"),
                ("или", "ИЛИ: нашлось больше"), ("не", "НЕ: всё остальное"), ("порядок", "Что выполнять первым"),
                ("вывод", "Что запомнить")]
    HOOK = ("добавил", -10, 135)         # Кир добавляет слово — и из трёх светлых сундуков остаётся один
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("«И» сужает", "badge:И", "СУЖАЕТ ПОИСК", "", 0, (255, 255, 255)),
            ("«ИЛИ» расширяет", "badge:ИЛИ", "РАСШИРЯЕТ ПОИСК", "", 0, (255, 255, 255)),
            ("Сначала выполняют", "badge:1-2-3", "ПОРЯДОК: НЕ, И, ИЛИ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ДОБАВИЛ СЛОВО —", "НАШЛОСЬ МЕНЬШЕ!"],
        "hook_say": "Я же добавил слово! Почему нашлось меньше?",
        # Широкий крючок — весь кадр и подпись в одну строку в полосе неба: стеллаж с запросом стоит под ней.
        "hook_text_wide": ["ДОБАВИЛ СЛОВО — НАШЛОСЬ МЕНЬШЕ!"], "hook_text_y": 0.03,
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "И, ИЛИ, НЕ В ПОИСКЕ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как искать сразу по нескольким словам. Ставь лайк и подписывайся "
                     "на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Заголовок превью — у верха, поверх балки; наклейка — под стеллажом, где в кадре пусто.
        "thumbs": {"a": ["ДОБАВИЛ СЛОВО —", "НАШЛОСЬ МЕНЬШЕ!"], "b": ["ЗАМЕНИЛ СЛОВО —", "НАШЛОСЬ БОЛЬШЕ!"],
                   "sticker": "И, ИЛИ, НЕ", "sticker_a": (0.5, 0.9), "sticker_b": (0.5, 0.9),
                   "sticker_shorts": (0.5, 0.79)},
        # Превью: A — «яблоки И грибы», светлый один сундук; B — «яблоки ИЛИ грибы», светлых пять.
        # 1,1 с после метки: заливка уже сменилась, облачка нет.
        "thumb_a_at": ("один", 1.1), "thumb_a_crop": (640, 288, 1.25),
        "thumb_b_at": ("пять", 1.1), "thumb_b_crop": (640, 288, 1.25),
        "yt_title": "Как искать сразу по двум словам? И, ИЛИ, НЕ в поиске | Мур-Глитч",
        "yt_alt": ["Добавил слово — нашлось меньше: как работают И, ИЛИ, НЕ в поиске",
                   "Круги и сундуки: почему «И» сужает поиск, а «ИЛИ» расширяет"],
        "yt_about": [
            "На складе шесть сундуков: в одних яблоки, в других грибы, в одном — и то и другое, а в последнем вишни. "
            "Тим и Кир в игре «Мур-Глитч» ищут нужный сундук по словам, как в поисковой строке. Слово «И» сужает "
            "поиск: подходит только сундук, где есть сразу и яблоки, и грибы. Слово «ИЛИ» расширяет: годится любой, "
            "где есть хоть что-то одно. А «НЕ» берёт всё остальное. В длинном запросе сначала выполняют «НЕ», "
            "потом «И», потом «ИЛИ» — а скобки меняют этот порядок.",
            "Сундуки в ролике настоящие, и припасы в них лежат на самом деле. Значки над сундуками, круги, строку "
            "запроса и памятку порядка мы нарисовали: поиска по словам в игре нет.",
        ],
        "yt_remember": ["«И» сужает поиск: подходит только то, что лежит в обоих кругах сразу;",
                        "«ИЛИ» расширяет поиск: подходит всё, что попало хотя бы в один круг;",
                        "«НЕ» берёт всё, что снаружи круга;",
                        "в длинном запросе сначала выполняют «НЕ», потом «И», потом «ИЛИ»; скобки — раньше всех."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "логика для детей", "и или не",
                    "поиск по словам", "поисковый запрос", "круги Эйлера", "логические операции", "порядок действий",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #логика",
        "yt_home": "Попробуй дома: найди в поиске «котёнок», а потом — «рыжий котёнок». Какие картинки пропали? "
                   "Это сработало слово «И».",
        "yt_shorts": "Добавил слово — нашлось меньше! И, ИЛИ, НЕ в поиске",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        C0, ROW, SHELF, TOP = cls.C0, cls.ROW, cls.SHELF, cls.TOP
        word, logic = "#FFF4EA", "#FFD86E"
        goods = {"a": [I["APPLE"]], "b": [I["MUSHROOM"]], "ab": [I["APPLE"], I["MUSHROOM"]], "c": [I["CHERRY"]]}
        log = T["LOG"]

        def query(*parts):
            """Запрос над кругами: слова — светлые, «И», «ИЛИ», «НЕ» и скобки — жёлтые."""
            return [[part, logic if part.strip() in ("И", "ИЛИ", "НЕ", "(", ")") else word] for part in parts]

        def found(regions, **more):
            """Какие области залиты: найденные сундуки остаются светлыми, остальные уходят в тень."""
            return {"venn": [dict({"id": "v", "regions": regions}, **more)]}

        def figure(ack):
            return ack["status"]["film"]["venns"]["v"]

        def circles_of(state, x, drawn_only):
            """Буквы кругов, в которые сундук столбца x входит целиком, — по центрам и радиусам из статуса кадра."""
            name = ""
            for letter, (cx, cy), r in zip("abc", state["centers"], state["radii"]):
                far = max(((x + dx - cx) ** 2 + (ROW + dy - cy) ** 2) ** 0.5 for dx in (0, 1) for dy in (0, 1))
                if far < r and (letter in state["show"] or not drawn_only):
                    name += letter
            return name

        def light(ack):
            """Столбцы светлых сундуков: область сундука залита. Считаются только нарисованные круги."""
            state = figure(ack)
            return [x for x in sorted(cls.CHESTS) if (circles_of(state, x, True) or "out") in state["regions"]]

        def check(label, ack, count):
            """Реплика называет число найденных сундуков — в кадре должно быть столько же светлых."""
            chests = light(ack)
            S.note(label, "залито", figure(ack)["regions"], "светлые сундуки", chests)
            if len(chests) != count:
                raise RuntimeError(f"{label}: светлых сундуков {len(chests)}, а в реплике {count}")

        def stroll(key, steps, pause):
            """Рассказчица говорит, а Кир в это время ходит под сундуками: кадр не стоит на месте."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]
            kir.soft(steps)
            now = tim.act([{"wait": 0.05}])["end_frame"]
            tim.act([{"wait": max(0.2, S.dur[key] + pause - (now - begin) / 30.0)}])

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Стеллаж: балка, полка и две стойки из брёвен, задняя стенка — обшивка. Сундуки и припасы в них — настоящие.
        beams = [[x, y, log] for x in range(cls.LEFT, cls.RIGHT + 1) for y in (TOP, SHELF)]
        beams += [[x, y, log] for x in (cls.LEFT, cls.RIGHT) for y in range(SHELF + 1, G + 1)]
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)], "set": beams,
                            "sheath": [cls.LEFT, TOP + 1, cls.RIGHT, SHELF + 1, 1]}}, {"wait": 0.3},
                 {"setup": {"build": [[x, ROW, "Chest"] for x in cls.CHESTS]}}, {"wait": 0.2}])
        ack = tim.act([{"setup": {"stock": [[x, ROW, item, 4] for x, kind in cls.CHESTS.items() for item in goods[kind]]}},
                       {"wait": 0.3}])
        S.note("припасы в сундуках: не влезло", (ack.get("probe") or {}).get("stock"))
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        labels = {"tags": [{"at": [x + 0.5, ROW], "items": goods[kind]} for x, kind in cls.CHESTS.items()]}
        ack = tim.act([{"setup": labels, "dur": 0}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)

        # 1. Одно слово: круг обводит сундуки с яблоками.
        S.say(tim, "k01", pause=0.3)
        first = {"venn": [{"id": "v", "circles": cls.CIRCLES, "show": "a", "labels": ["яблоки", "грибы", "вишни"],
                           "box": cls.BOX, "font": 10, "dim": 0.45, "alpha": 0.3, "regions": ["a"],
                           "title": query("яблоки")}]}
        ack = S.say(tim, "t01", pause=0.2, mid=[(at_phrase(S, "t01", "Первое слово", -0.3), first, 0)])
        state = figure(ack)
        placed = {x: circles_of(state, x, False) for x in sorted(cls.CHESTS)}
        S.note("сундуки в кругах", placed, "центры", state["centers"], "радиусы", state["radii"])
        if placed != cls.CHESTS:
            raise RuntimeError(f"круги обводят не те сундуки: {placed}")
        check("яблоки", ack, 3)
        kir.soft([{"goto": [C0 - 1, G], "max": 6}, {"face": -1}])
        S.say(tim, "k02", pause=0.2)

        # 2. «И»: второе слово сужает поиск.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "добавил", ack)
        narrow = found(["ab"], show="ab", title=query("яблоки ", "И", " грибы"))
        ack = S.say(tim, "k03", pause=0.0, mid=[(at_phrase(S, "k03", "яблоки И грибы", -0.3), narrow, 0)])
        check("яблоки И грибы", ack, 1)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "один", ack)                 # кадр превью — через 1,1 с: светлый один сундук, облачка нет
        kir.soft([{"goto": [C0, G], "max": 6}, {"face": -1}])
        tim.act([{"wait": 1.0}])
        S.say(tim, "k04", pause=0.3)
        S.say(tim, "t02", pause=0.3)
        stroll("n01", [{"wait": 0.8}, {"goto": [C0 + 2, G], "max": 6}, {"wait": 1.2}, {"goto": [C0, G], "max": 6},
                       {"face": -1}], 0.4)

        # 3. «ИЛИ»: поиск расширяется. Сначала вопрос зрителю: тень снята, все сундуки на виду.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "или", ack)
        asked = found([], title=query("яблоки ", "ИЛИ", " грибы"))
        S.say(tim, "t03", pause=0.2, mid=[(at_phrase(S, "t03", "поставим", -0.3), asked, 0)])
        S.say(tim, "n02", pause=0.6)
        ack = S.say(tim, "k05", pause=0.0, mid=[(0.0, found(["a", "b", "ab"]), 0)])
        check("яблоки ИЛИ грибы", ack, 5)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "пять", ack)                 # кадр превью — через 1,1 с: светлых пять, облачка нет
        kir.soft([{"goto": [C0 + 2, G], "max": 6}, {"face": -1}])
        tim.act([{"wait": 1.0}])
        stroll("n03", [{"wait": 0.8}, {"goto": [C0 - 1, G], "max": 6}, {"wait": 1.0}, {"goto": [C0 + 2, G], "max": 6},
                       {"face": -1}], 0.4)

        # 4. «НЕ»: всё, что снаружи первого круга, — и грибы, и вишни.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "не", ack)
        outside = found(["b", "out"], title=query("НЕ", " яблоки"))
        ack = S.say(tim, "t04", pause=0.3, mid=[(at_phrase(S, "t04", "Ищем", -0.3), outside, 0)])
        check("НЕ яблоки", ack, 3)
        kir.soft([{"goto": [C0 + 4, G], "max": 6}, {"face": -1}])
        S.say(tim, "k06", pause=0.4)

        # 5. Порядок в длинном запросе: «НЕ», потом «И», потом «ИЛИ». Памятка — в углу стеллажа.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "порядок", ack)

        def memo(*columns):
            return {"board": [{"id": "o", "mark": [[0, column] for column in columns]}]}

        long_query = found([], show="abc", font=9, title=query("вишни ", "ИЛИ", " яблоки ", "И", " грибы"))
        order = {"board": [{"id": "o", "at": [C0 + 3.35, TOP + 1.85], "cell": [18, 12], "font": 8, "grow": 0.3,
                            "head": [1, 2, 3], "cells": [["НЕ", "И", "ИЛИ"]], "mark": [[0, 0]]}]}
        S.say(tim, "n04", pause=0.4, mid=[(at_phrase(S, "n04", "длинный запрос"), long_query, 0),
                                          (at_phrase(S, "n04", "Сначала"), order, 0),
                                          (at_phrase(S, "n04", "потом «И»"), memo(1), 0),
                                          (at_phrase(S, "n04", "только потом"), memo(2), 0),
                                          (at_phrase(S, "n04", "Как в примерах"), memo(), 0)])
        ack = S.say(tim, "t05", pause=0.3, mid=[(at_phrase(S, "t05", "Сначала", -0.3),
                                                 dict(found(["ab"]), **memo(1)), 0)])
        check("сначала И", ack, 1)
        ack = S.say(tim, "t06", pause=0.0, mid=[(at_phrase(S, "t06", "прибавляем", -0.3),
                                                 dict(found(["ab", "c"]), **memo(2)), 0)])
        check("потом ИЛИ", ack, 2)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "два", ack)
        tim.act([{"wait": 0.9}])
        S.say(tim, "k07", pause=0.3)
        brackets = found([], title=query("(", "вишни ", "ИЛИ", " яблоки", ")", " ", "И", " грибы"))
        ack = S.say(tim, "t07", pause=0.6, mid=[(0.0, dict(brackets, **memo()), 0),
                                                (at_phrase(S, "t07", "их выполняют", -0.3),
                                                 dict(found(["a", "ab", "c"]), **memo(2)), 0),
                                                (at_phrase(S, "t07", "И ответ", -0.3),
                                                 dict(found(["ab"]), **memo(1)), 0)])
        check("со скобками", ack, 1)

        # 6. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i12"] = I12


# ------------------------------------------------------------------ I15. КТО СЪЕЛ РЫБКУ
class I15:
    """Логическая задача перебором. Пропала рыбка; Рыжик говорит «не я», Мятка — «это Рыжик», Уголёк — «не я»,
    и правду сказал только один. Схема настоящая: рычаг — догадка «рыбку съел он», лампа — фраза: горит, когда
    фраза её хозяина при этой догадке правда. «Не я» — заслонка «НЕ» от рычага своего хозяина; «это Рыжик» — луч
    прямо сквозь рычаг Рыжика. Оба рычага выключены — догадка «Мятка». Рычаги котики щёлкают сами; что показали
    лампы, режиссёр читает из игры и сверяет с задачей. Рисунок съёмки — таблица перебора: столбец — догадка,
    строка — фраза; столбцы, где правдивых не один, перечёркнуты."""

    SERIES = "informatics"
    TITLE = ("Кто съел рыбку?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ПРАВДУ СКАЗАЛ", "ТОЛЬКО ОДИН!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    TOP = G - 3                          # ряд огоньков; ниже — рычаги с заслонками и лампы
    S_A, LEV_A, C_A, C_C, LEV_C, S_C = 362, 364, 365, 366, 367, 368     # столбцы ряда рычагов
    LAMPS = ((S_A, TOP + 2), (LEV_A, TOP + 2), (S_C, TOP + 2))          # лампы Рыжика, Мятки, Уголька
    LEVER_A, LEVER_C = (LEV_A, TOP + 1), (LEV_C, TOP + 1)               # рычаги «Рыжик?» и «Уголёк?»
    TIM_X, KIR_X = 363, 366              # Тим достаёт до рычага Рыжика, Кир — до рычага Уголька
    BOARD = (365.65, 34.0)               # левый верх сетки: таблица с подписями строк стоит по центру кадра
    # Что должны показать лампы Рыжика, Мятки и Уголька при каждой догадке.
    TRUTH = {"Рыжик": [False, True, True], "Мятка": [True, False, True], "Уголёк": [True, False, False]}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим! Кто-то съел мою рыбку! Тут были Рыжик, Мятка и Уголёк."),
        "t01": ("t", "И что они говорят?"),
        "k02": ("k", "Рыжик говорит: не я. Мятка говорит: это Рыжик. Уголёк тоже: не я."),
        "n01": ("n", "Известно ещё одно: правду сказал только один из троих. Кто же съел рыбку?"),
        "k03": ("k", "Мятка показала на Рыжика. Значит, это он!"),
        "t02": ("t", "Не гадай. Переберём всех по очереди и проверим лампами."),
        "n02": ("n", "Рычаг — это догадка: включаем — как будто рыбку съел он. Оба выключены — значит, Мятка. "
                     "А лампа горит, если слова её хозяина — правда."),
        "t03": ("t", "Пусть рыбку съел Рыжик."),
        "n03": ("n", "Тогда его «не я» — неправда: лампа Рыжика погасла. А Мятка и Уголёк сказали правду. "
                     "Правдивых двое, а должен быть один. Вычёркиваем."),
        "k04": ("k", "Теперь пусть Мятка: оба рычага выключены."),
        "k05": ("k", "Опять горят две лампы. Не она!"),
        "n04": ("n", "Проверь себя: сколько ламп загорится, если рыбку съел Уголёк?"),
        "k06": ("k", "Одна! Правду сказал только Рыжик. Всё сходится!"),
        "t04": ("t", "Два варианта вычеркнули, остался один. Рыбку съел Уголёк!"),
        "n05": ("n", "Запомни. Запутанную задачу решают перебором: выписывают все варианты по порядку "
                     "и вычёркивают те, что спорят с условием. Остаётся ответ."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим]).
        # Пока речь о рычагах и лампах, облачко котика закрыло бы их: там заметка — подпись в стороне, в точке
        # (столбец, ряд); пара точек — для широкого и для вертикального кадра.
        "k02": ["Мятка говорит", "Уголёк тоже"],
        "t02": ["и проверим"],
        "k06": ["Всё сходится"],
        "n01": [("только один", "только один сказал правду!", "k")],
        "n02": [(0.5, "рычаг — это догадка", ((358.6, 39.6), (365.5, 32.3))),
                ("Оба выключены", "оба выключены — Мятка", ((358.6, 39.6), (365.5, 32.3))),
                ("А лампа горит", "лампа горит — правда", ((358.6, 39.6), (365.5, 32.3)))],
        "n03": [(0.6, "«не я» Рыжика — неправда", ((358.6, 39.6), (365.5, 32.3))),
                ("А Мятка", "Мятка и Уголёк — правда", ((358.6, 39.6), (365.5, 32.3))),
                ("Правдивых двое", "двое, а нужен один: мимо!", ((358.6, 39.6), (365.5, 32.3)))],
        "n04": [(0.8, "а если это Уголёк?", ((358.6, 39.6), (365.5, 32.3)))],
    }
    CUT = [("старт", 0, "перебор", 0, {"hold": 2.5}), ("перебор", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Пропала рыбка"), ("перебор", "Рычаги и лампы"), ("рыжик", "Рыжик и Мятка: не подходят"),
                ("уголёк", "Уголёк: всё сходится"), ("вывод", "Что запомнить")]
    HOOK = ("щелчок", -10, 135)          # Кир включает рычаг Уголька — и горит одна лампа
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("выписывают", "badge:1-2-3", "ВСЕ ВАРИАНТЫ ПО ПОРЯДКУ", "", 0, (255, 255, 255)),
            ("вычёркивают", "badge:НЕТ", "ЛИШНИЕ ВЫЧЁРКИВАЕМ", "", 0, (255, 255, 255)),
            ("Остаётся ответ", "badge:ДА", "ЧТО ОСТАЛОСЬ — ОТВЕТ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ПРАВДУ СКАЗАЛ", "ТОЛЬКО ОДИН!"],
        "hook_say": "Не я! Это Рыжик! И не я! А правду сказал только один!",
        "hook_crop": (640, 450, 1.3),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "НЕ ГАДАЙ — ПЕРЕБИРАЙ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как распутать задачу перебором. Ставь лайк и подписывайся "
                     "на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ПРАВДУ СКАЗАЛ", "ТОЛЬКО ОДИН!"], "b": ["КТО ЖЕ СЪЕЛ", "МОЮ РЫБКУ?!"], "sticker": "ЛАМПА ПРАВДЫ",
                   "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93), "sticker_shorts": (0.5, 0.66)},
        # Превью: A — догадка «Уголёк», горит одна лампа; B — догадка «Мятка», горят две.
        # 1 с после метки: клетки таблицы уже не вспыхивают, облачка нет. Обрезка кончается над подписями
        # под полом: наклейка ложится на землю, а не на имена.
        "thumb_a_at": ("один", 1.0), "thumb_a_crop": (640, 420, 1.6),
        "thumb_b_at": ("двое", 1.0), "thumb_b_crop": (640, 420, 1.6),
        "yt_title": "Кто съел рыбку? Логическая задача и лампы правды | Мур-Глитч",
        "yt_alt": ["Правду сказал только один: решаем логическую задачу перебором",
                   "Трое подозреваемых и одна рыбка: как найти того, кто говорит неправду"],
        "yt_about": [
            "У Кира пропала рыбка. Под подозрением трое: Рыжик, Мятка и Уголёк. Рыжик говорит «не я», Мятка — "
            "«это Рыжик», Уголёк — тоже «не я». Известно, что правду сказал только один. Тим и Кир в игре «Мур-Глитч» "
            "не гадают, а перебирают все варианты по порядку: кто мог съесть рыбку и кто тогда сказал правду. "
            "Варианты, где правдивых не один, вычёркиваются — остаётся ответ.",
            "Схема в ролике настоящая: рычаги, огоньки, заслонки «НЕ» и лампы работают так же, как в игре. "
            "Лампа горит, когда фраза её хозяина — правда. Таблицу и подписи мы нарисовали. Рыжик, Мятка и Уголёк — "
            "жители Мурграда; задачу про рыбку мы придумали, и на самом деле никто из них не виноват.",
        ],
        "yt_remember": ["запутанную задачу решают перебором: выписывают все варианты по порядку;",
                        "для каждого варианта проверяют, не спорит ли он с условием;",
                        "варианты, которые спорят с условием, вычёркивают;",
                        "что осталось — и есть ответ."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "логика для детей",
                    "логическая задача", "задача на логику", "кто говорит правду", "перебор вариантов",
                    "детектив для детей", "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #логика",
        "yt_home": "Попробуй дома: придумай свою задачу. Трое друзей, каждый говорит по фразе, и правду сказал "
                   "только один. Проверь перебором, что ответ у задачи единственный.",
        "yt_shorts": "Правду сказал только один! Кто съел рыбку?",
        "yt_playlist": "Информатика с котиками: числа и логика",
    }

    @classmethod
    def run(cls, S, tim, kir):
        top = cls.TOP
        bx, by = cls.BOARD
        yes, no = "#3FA35B", "#D9534F"
        lever_a, lever_c = cls.LEVER_A, cls.LEVER_C
        ink = []

        def lamps_now(ack):
            """Что показывают лампы Рыжика, Мятки и Уголька: состояние приходит из игры."""
            return [lit(ack, lamp) for lamp in cls.LAMPS]

        def tested(name, ack):
            """Догадка «рыбку съел name»: лампы игры должны показать то же, что выходит по условию задачи."""
            values = lamps_now(ack)
            S.note(f"догадка {name}: лампы Рыжика, Мятки, Уголька", values)
            if values != cls.TRUTH[name]:
                raise RuntimeError(f"догадка {name}: лампы показали {values}, а по задаче {cls.TRUTH[name]}")
            return values

        def put(col, rows, values):
            """Клетки столбца-догадки col в строках rows: что показали лампы; строка 3 — сколько правды."""
            edits = []
            for row in rows:
                value = sum(values) if row == 3 else int(values[row])
                good = value == 1 if row == 3 else values[row]
                edits.append([row, col, value])
                ink.append([row, col, yes if good else no])
            return {"board": [{"id": "t", "set": edits, "col": col, "ink": list(ink)}]}

        def crossed(*columns):
            return {"board": [{"id": "t", "cross": list(columns), "col": None}]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X + 3, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Схема. Столбец заслонки: огонёк сверху светит сквозь заслонку «НЕ» в лампу; рычаг сбоку запирает её лучом.
        # Столбец рычага Рыжика: огонёк сверху светит сквозь рычаг в лампу Мятки — «это Рыжик».
        build = [[cls.S_A, top, "Ember", 1, GREEN], [cls.S_A, top + 1, "Shutter", 1, 0], [cls.S_A, top + 2, "SignalLamp"],
                 [cls.LEV_A, top, "Ember", 1, GREEN], [cls.LEV_A, top + 1, "Lever"], [cls.LEV_A, top + 2, "SignalLamp"],
                 [cls.C_A, top + 1, "Ember", 2, GREEN], [cls.C_C, top + 1, "Ember", 0, GREEN],
                 [cls.LEV_C, top + 1, "Lever"],
                 [cls.S_C, top, "Ember", 1, GREEN], [cls.S_C, top + 1, "Shutter", 1, 0], [cls.S_C, top + 2, "SignalLamp"]]
        embers = [(cls.S_A, top), (cls.LEV_A, top), (cls.C_A, top + 1), (cls.C_C, top + 1), (cls.S_C, top)]
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)], "build": build}}, {"wait": 0.2},
                 {"setup": {"machine_set": [[x, y, {"coal": 8}] for x, y in embers]
                            + [[lever_a[0], lever_a[1], {"on": False}], [lever_c[0], lever_c[1], {"on": False}]]}},
                 {"wait": 0.6}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        names = [{"at": [x + 0.5, 42.75], "text": text, "color": C_NOTE}
                 for (x, _), text in zip(cls.LAMPS, ("Рыжик", "Мятка", "Уголёк"))]
        guesses = [{"at": [x + 0.5, top - 0.25], "text": text, "color": "#FFD86E"}
                   for x, text in ((cls.LEV_A, "Рыжик?"), (cls.LEV_C, "Уголёк?"))]
        ack = tim.act([{"setup": {"tags": names}, "dur": 0}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        S.note("старт, рычаги выключены: лампы Рыжика, Мятки, Уголька", lamps_now(ack))

        # 1. Показания: три фразы — строки таблицы, условие — её нижняя строка.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)
        phrases = ["Рыжик: не я", "Мятка: это Рыжик", "Уголёк: не я"]
        empty = ["", "", ""]
        protocol = {"board": [{"id": "t", "at": [bx, by], "cell": [26, 11], "title": "если рыбку съел",
                               "head": ["Рыжик", "Мятка", "Уголёк"], "side": phrases, "cells": [empty, empty, empty],
                               "ink": [], "grow": 0.8 * S.dur["k02"]}]}
        S.say(tim, "k02", pause=0.3, mid=[(0.0, protocol, 0)])
        counted = {"board": [{"id": "t", "side": phrases + ["сколько правды"], "cells": [empty, empty, empty, empty]}]}
        S.say(tim, "n01", pause=0.4, mid=[(at_phrase(S, "n01", "правду сказал"), counted, 0)])
        S.say(tim, "k03", pause=0.3)

        # 2. Перебор: рычаг — догадка, лампа — правда ли фраза.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "перебор", ack)
        S.say(tim, "t02", pause=0.3)
        tim.act([{"setup": {"tags": names + guesses}, "dur": 0}])
        begin = S.say(tim, "n02", pause=0.0, block=False)["start_frame"]
        kir.soft([{"wait": 1.5}, {"goto": [cls.KIR_X, G], "max": 8}, {"face": -1}])
        now = tim.act([{"wait": 0.05}])["end_frame"]
        tim.act([{"wait": max(0.2, S.dur["n02"] + 0.4 - (now - begin) / 30.0)}])

        # Догадка первая: Рыжик. Его «не я» — ложь, две другие фразы — правда.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "рыжик", ack)
        S.say(tim, "t03", pause=0.1)
        press(S, tim, kir, [lever_a], [], {lever_a: True})
        values = tested("Рыжик", tim.act([{"wait": 0.4}]))
        S.say(tim, "n03", pause=0.3, mid=[(at_phrase(S, "n03", "неправда"), put(0, [0], values), 0),
                                          (at_phrase(S, "n03", "А Мятка"), put(0, [1, 2], values), 0),
                                          (at_phrase(S, "n03", "Правдивых двое"), put(0, [3], values), 0),
                                          (at_phrase(S, "n03", "Вычёркиваем"), crossed(0), 0)])

        # Догадка вторая: Мятка — оба рычага выключены.
        S.say(tim, "k04", pause=0.1)
        press(S, tim, kir, [lever_a], [], {lever_a: False})
        values = tested("Мятка", tim.act([{"wait": 0.4}]))
        S.say(tim, "k05", pause=0.0, mid=[(0.0, put(1, [0, 1, 2], values), 0),
                                          (at_phrase(S, "k05", "две лампы", -0.3), put(1, [3], values), 0),
                                          (at_phrase(S, "k05", "Не она", -0.3), crossed(0, 1), 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "двое", ack)                 # кадр превью — через 1 с: горят две лампы, облачка нет
        tim.act([{"wait": 1.2}])

        # Догадка третья: Уголёк. Вопрос зрителю — и рычаг щёлкает Кир.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "уголёк", ack)
        S.say(tim, "n04", pause=1.2)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "щелчок", ack)
        press(S, tim, kir, [], [lever_c], {lever_c: True})
        values = tested("Уголёк", tim.act([{"wait": 0.4}]))
        tim.act([{"setup": put(2, [0, 1, 2, 3], values), "dur": 0}, {"wait": 0.4}])
        found = {"board": [{"id": "t", "mark": [[3, 2]], "col": 2}]}
        S.say(tim, "k06", pause=0.0, mid=[(at_phrase(S, "k06", "Всё сходится", -0.3), found, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "один", ack)                 # кадр превью — через 1 с: горит одна лампа, облачка нет
        tim.act([{"wait": 1.2}])
        S.say(tim, "t04", pause=0.4)

        # 3. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i15"] = I15


# ------------------------------------------------------------------ I17. ЧТО ТАКОЕ АЛГОРИТМ
class I17:
    """Алгоритм — точный план из шагов. Всё в кадре — настоящая механика: огонёк, кнопка и дверь на луче.
    Блоки Тим ставит сам (ПКМ), поворачивает огонёк (ПКМ по нему) и забирает их клавишей X; кнопку нажимает Кир.
    Сначала ставят как попало: огонёк светит вверх, и дверь не открывается. Потом по плану в три шага — дверь
    открывается кнопкой и закрывается сама. Проверка: те же шаги в другом порядке — огонёк светит прямо в дверь,
    и она открыта всегда. Открыта ли дверь, режиссёр читает по её тайлу. Рисунок съёмки — табло с шагами плана."""

    SERIES = "informatics"
    TITLE = ("Что такое алгоритм?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ВСЁ ПОСТАВИЛИ —", "А НЕ РАБОТАЕТ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Кладовая в две клетки: за дверью свободная клетка, дальше сундук. В проёме Кир стоять не должен —
    # дверь на луче не закрывается, пока в ней кто-то есть.
    FIRST, SECOND, DOOR, ROOM, CHEST, WALL = 362, 363, 367, 368, 369, 370
    TIM_X, KIR_X = 361, 365              # Тим ставит блоки, Кир достаёт до кнопки и стоит у двери
    BOARD = (362.45, 34.4)               # левый верх сетки: табло с подписями строк стоит по центру кадра
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, хочу автодверь: нажал кнопку — открылась, вошёл — закрылась!"),
        "t01": ("t", "Огонёк, кнопка и дверь на луче у нас есть. Говори, куда ставить."),
        "k02": ("k", "Кнопку — сюда. Огонёк — рядом, пусть светит вверх, как фонарь!"),
        "k03": ("k", "Нажимаю… Не открывается! Всё есть, а не работает!"),
        "t02": ("t", "Мы ставили как попало: луч ушёл в небо. Нужен точный план — по шагам."),
        "n01": ("n", "Шаг первый: огонёк — носиком к двери."),
        "k04": ("k", "Ой, уже открылась!"),
        "t03": ("t", "Но сама она не закроется. Шаг второй: кнопка — сразу за огоньком."),
        "n02": ("n", "Шаг третий: нажми кнопку — и входи."),
        "k05": ("k", "Открылась — и сама закрылась за мной!"),
        "n03": ("n", "Такой точный план называют алгоритмом. Он ведёт от того, что есть, к тому, что нужно, — "
                     "шаг за шагом."),
        "n04": ("n", "Проверь себя: что будет, если поменять шаги местами — сначала кнопка, потом огонёк?"),
        "t04": ("t", "Огонёк светит мимо кнопки, прямо в дверь. Она открыта всегда!"),
        "k06": ("k", "И кнопка стала лишней. Шаги те же, а вышло по-другому!"),
        "n05": ("n", "Запомни. Алгоритм — это точный план из шагов: от того, что есть, к тому, что нужно. "
                     "Поменяешь шаги местами — получишь другой результат."),
    }
    BEATS = {      # длинные реплики котиков идут по частям, чтобы кадр под ними не стоял; здесь — свои границы
        "k01": ["нажал кнопку", "вошёл"],
        "t03": ["Шаг второй", "сразу за"],
        "t04": ["Она открыта"],
        # под рассказом — заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "n01": [(0.4, "огонёк — носиком к двери!", "k")],
        "n03": [(0.6, "точный план — это алгоритм"), ("к тому, что нужно", "от «есть» к «нужно» — по шагам")],
    }
    CUT = [("старт", 0, "план", 0, {"hold": 2.5}), ("план", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Хочу автодверь"), ("план", "Точный план по шагам"), ("проверка", "Поменяли шаги местами"),
                ("вывод", "Что запомнить")]
    HOOK = ("жму", -20, 135)             # Кир нажимает кнопку, а луч огонька уходит в небо
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("точный план", "badge:1-2-3", "АЛГОРИТМ — ПЛАН ИЗ ШАГОВ", "", 0, (255, 255, 255)),
            ("от того, что есть", "bulb", "ОТ «ЧТО ЕСТЬ» К «ЧТО НУЖНО»", "", 0, (255, 255, 255)),
            ("Поменяешь шаги", "badge:2-1-3", "ДРУГОЙ ПОРЯДОК — ДРУГОЙ ИТОГ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ВСЁ ПОСТАВИЛИ —", "А НЕ РАБОТАЕТ!"],
        "hook_say": "Всё поставили — а дверь не открывается! Почему?",
        "hook_crop": (640, 450, 1.3),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "АЛГОРИТМ — ЭТО ПЛАН!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, что такое алгоритм. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ВСЁ ПОСТАВИЛИ —", "А НЕ РАБОТАЕТ!"], "b": ["ПЛАН ПО ШАГАМ —", "И ДВЕРЬ ОТКРЫТА!"],
                   "sticker": "АЛГОРИТМ!", "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.455),
                   "sticker_shorts": (0.5, 0.66)},
        # Превью: A — огонёк светит вверх, дверь закрыта; B — огонёк светит в дверь, она открыта.
        # Кадр B крупнее и ниже: табло с планом остаётся над ним, наклейка — между заголовком и сценой.
        "thumb_a_at": ("не работает", 1.0), "thumb_a_crop": (640, 420, 1.6),
        "thumb_b_at": ("луч", 0.6), "thumb_b_crop": (614, 474, 2.1),
        "yt_title": "Что такое алгоритм? Автодверь по шагам | Мур-Глитч",
        "yt_alt": ["Всё есть, а не работает: зачем нужен точный план",
                   "Алгоритм для котиков: три шага — и дверь открывается сама"],
        "yt_about": [
            "Кир хочет дверь, которая открывается кнопкой и сама закрывается. Огонёк, кнопка и дверь на луче есть, "
            "но если ставить их как попало, ничего не выходит: луч уходит в небо. Тим и Кир в игре «Мур-Глитч» "
            "составляют точный план из трёх шагов — и дверь работает с первого раза. Такой план называют "
            "алгоритмом. А если те же шаги выполнить в другом порядке, результат получится другой.",
            "Всё в ролике настоящее: блоки котики ставят и поворачивают сами, так же, как это делает игрок. "
            "Нарисовано только табло с шагами плана.",
        ],
        "yt_remember": ["алгоритм — это точный план из шагов;",
                        "он ведёт от того, что есть, к тому, что нужно;",
                        "каждый шаг должен быть понятным и точным: «носиком к двери», а не «куда-нибудь»;",
                        "поменяешь шаги местами — получишь другой результат."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "что такое алгоритм", "алгоритм",
                    "алгоритм для детей", "план по шагам", "порядок действий", "автоматическая дверь",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: запиши по шагам, как заварить чай. А теперь поменяй два шага местами — "
                   "например, сначала налей воду в чашку, а потом вскипяти чайник. Что получится?",
        "yt_shorts": "Всё поставили — а не работает! Что такое алгоритм",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        DOOR, ROOM, CHEST, WALL = cls.DOOR, cls.ROOM, cls.CHEST, cls.WALL
        first, second = (cls.FIRST, G), (cls.SECOND, G)
        stone, door_tile = T["STONE"], T["LIGHT_DOOR"]
        ember, button = I["EMBER"], I["BUTTON"]
        kinds = {ember: "Ember", button: "Button"}
        bx, by = cls.BOARD
        done = "#3FA35B"

        def wait_door(want, seconds):
            """Ждать, пока створка откроется (want) или закроется: её тайл читается короткими шагами."""
            for _step in range(int(seconds / 0.15) + 1):
                ack = tim.act([{"setup": {"probe": [DOOR, G, DOOR, G]}, "dur": 0}, {"wait": 0.15}])
                rows = (ack.get("probe") or {}).get("rows") or []
                if rows and (int(rows[0][0]) == T["LIGHT_DOOR_OPEN"]) == want:
                    return True
            return False

        def built(cell):
            return EP.machines(tim, [cell[0], cell[1], cell[0], cell[1]]).get(tuple(cell))

        def put(cell, item, aim=None):
            """Тим ставит блок сам (ПКМ) и, если нужно, поворачивает огонёк носиком в сторону aim:
            0 — вправо, 3 — вверх. Не поставилось — ставит режиссёр, и это пишется в журнал."""
            EP.place(S, tim, cell, item)
            if built(cell) is None:
                S.note("блок поставил режиссёр", list(cell), kinds[item])
                tim.act([{"setup": {"build": [[cell[0], cell[1], kinds[item]]]}, "dur": 0}, {"wait": 0.2}])
            if aim is None:
                return
            for _turn in range(4):
                found = built(cell)
                if found and int(found["dir"]) % 4 == aim:
                    break
                tim.act([{"turn": list(cell), "n": 1}, {"wait": 0.15}])
            else:
                S.note("огонёк повернул режиссёр", list(cell), aim)
                tim.act([{"setup": {"build": [[cell[0], cell[1], "Ember", aim, GREEN]]}, "dur": 0}])
            tim.act([{"setup": {"machine_set": [[cell[0], cell[1], {"coal": 8}]]}, "dur": 0}, {"wait": 0.2}])

        def take(cell):
            """Тим забирает постройку клавишей X; не забралась — убирает режиссёр (и это пишется в журнал)."""
            tim.act([{"use": list(cell), "key": 88}, {"wait": 0.25}])
            if built(cell) is not None:
                S.note("постройку убрал режиссёр", list(cell))
                tim.act([{"setup": {"unbuild": [list(cell)]}, "dur": 0}, {"wait": 0.1}])

        def during(key, action, pause, lead=0.0, setup=None, early=None):
            """Реплика звучит, а действие идёт в это время: через lead секунд — шаг табло setup и действие,
            после него — остаток реплики и пауза. early — (секунда, setup): что поставить в кадр раньше действия.
            Действие стоит ближе к концу реплики, шаг табло — раньше: так кадр под репликой не стоит."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            if early:
                until(early[0])
                tim.act([{"setup": early[1], "dur": 0}])
            if lead > 0.0:
                until(lead)
            if setup:
                tim.act([{"setup": setup, "dur": 0}])
            action()
            until(S.dur[key] + pause)

        def step(row):
            """Шаг плана на табло: строка подсвечена, выполненные — зелёные."""
            return {"board": [{"id": "p", "row": row, "ink": [[r, 0, done] for r in range(row)]}]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Кладовая с пирогом: дверь на луче в две клетки, каменная шапка, задняя стенка, сундук.
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)],
                            "set": [[x, G - 2, stone] for x in (DOOR, ROOM, CHEST, WALL)]
                            + [[WALL, G - 1, stone], [WALL, G, stone], [DOOR, G - 1, door_tile], [DOOR, G, door_tile]]}},
                 {"wait": 0.3},
                 {"setup": {"build": [[CHEST, G, "Chest"]]}},
                 {"setup": {"stock": [[CHEST, G, I["PIE"], 3]], "give": [[TIM, ember, 3], [TIM, button, 3]]}},
                 {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        room = {"at": [CHEST, 42.75], "text": "кладовая", "color": C_NOTE}
        ack = tim.act([{"setup": {"tags": [room]}, "dur": 0}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)

        # 1. Как попало: кнопка, рядом огонёк носиком вверх — дверь не открывается. Кнопка встаёт первой:
        # новый огонёк смотрит вправо, и без кнопки на пути его луч на миг открыл бы дверь.
        # Под длинной репликой Кира кадр не стоит: на словах «нажал кнопку» он подходит к двери, о которой
        # мечтает, а на слове «вошёл» возвращается к Тиму.
        during("k01", lambda: kir.soft([{"goto": [DOOR - 1, G], "max": 4}, {"face": 1}, {"wait": 2.1},
                                        {"goto": [cls.KIR_X, G], "max": 4}, {"face": -1}]), 0.3,
               lead=at_phrase(S, "k01", "нажал кнопку", -0.2))
        # Под длинной репликой Тима кадр не стоит: под полом встаёт ярлык с тем, что есть у него в рюкзаке,
        # а на словах «говори» Кир оглядывается на дверь.
        have = {"tags": [room, {"at": [cls.TIM_X + 0.5, 43.3], "items": [ember, button]}]}
        during("t01", lambda: kir.soft([{"face": 1}, {"wait": 0.5}, {"face": -1}]), 0.2,
               lead=at_phrase(S, "t01", "Говори", -0.2), early=(0.6, have))

        def careless():
            tim.act([{"setup": {"tags": [room]}, "dur": 0}])
            put(second, button)
            put(first, ember, aim=3)

        during("k02", careless, 0.2, lead=0.8)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "жму", ack)
        begin = S.say(tim, "k03", pause=0.0, block=False)["start_frame"]
        kir.soft([{"use": list(second), "key": 69}, {"wait": 0.5}, {"use": list(second), "key": 69}])
        opened = wait_door(True, 1.0)
        S.note("как попало: кнопка нажата, дверь открылась", opened)
        if opened:
            raise RuntimeError("огонёк светит вверх, а дверь открылась")
        # Кнопка отпускается сама через две секунды; под конец реплики Кир жмёт её ещё раз.
        now = tim.act([{"wait": 0.05}])["end_frame"]
        again = max(2.9, at_phrase(S, "k03", "а не работает", -0.2)) - (now - begin) / 30.0
        if again > 0.03:
            tim.act([{"wait": again}])
        kir.soft([{"use": list(second), "key": 69}])
        now = tim.act([{"wait": 0.05}])["end_frame"]
        tim.act([{"wait": max(0.2, S.dur["k03"] - (now - begin) / 30.0)}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "не работает", ack)          # кадр превью — через 1 с: луч уходит вверх, облачка нет
        tim.act([{"wait": 1.3}])

        # 2. По плану: три шага. Постройки первой попытки Тим забирает сам.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "план", ack)
        # Строки короткие и крупные, клетка широкая: сжатую по ширине строку с телефона не прочесть.
        plan = {"board": [{"id": "p", "at": [bx, by], "cell": [124, 13], "font": 10, "title": "план: автодверь",
                           "side": ["шаг 1", "шаг 2", "шаг 3"], "ink": [], "grow": 0.5,
                           "cells": [["огонёк — к двери"], ["кнопка — за огоньком"], ["нажми и входи"]]}]}
        S.say(tim, "t02", pause=0.2, mid=[(at_phrase(S, "t02", "Нужен", -0.3), plan, 0)])
        take(second)
        take(first)
        during("n01", lambda: put(first, ember, aim=0), 0.2, lead=at_phrase(S, "n01", "носиком", -0.3),
               early=(0.0, step(0)))
        opened = wait_door(True, 1.5)
        S.note("шаг первый: огонёк светит в дверь, она открылась", opened)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "луч", ack)                  # кадр превью — через 0,6 с: луч в двери, она открыта
        tim.act([{"wait": 0.8}])
        S.say(tim, "k04", pause=0.2)
        during("t03", lambda: put(second, button), 0.2, lead=at_phrase(S, "t03", "кнопка", -0.2),
               early=(at_phrase(S, "t03", "Шаг второй", -0.1), step(1)))
        closed = wait_door(False, 2.0)
        S.note("шаг второй: кнопка на луче, дверь закрылась", closed)
        tim.act([{"setup": step(2), "dur": 0}])
        # Кир жмёт кнопку и входит, пока рассказчица говорит: «нажми кнопку — и входи».
        begin = S.say(tim, "n02", pause=0.0, block=False)["start_frame"]
        tim.act([{"wait": at_phrase(S, "n02", "нажми", -0.2)}])
        box = {}
        EP.both(lambda: box.update(opened=wait_door(True, 1.5)),
                lambda: kir.soft([{"use": list(second), "key": 69}, {"goto": [ROOM, G], "max": 5}, {"face": -1}]))
        closed_after = wait_door(False, 4.0)
        inside = kir.status()["player"]["pos"][0] / 16.0 > DOOR + 1.0
        now = tim.act([{"wait": 0.05}])["end_frame"]
        rest = S.dur["n02"] + 0.1 - (now - begin) / 30.0
        if rest > 0.03:
            tim.act([{"wait": rest}])
        S.note("шаг третий: дверь открылась", box.get("opened"), "закрылась сама", closed_after, "Кир в кладовой", inside)
        if not (opened and closed and box.get("opened") and closed_after and inside):
            raise RuntimeError("план из трёх шагов не сработал как надо")
        tim.act([{"setup": step(3), "dur": 0}])
        S.say(tim, "k05", pause=0.3)
        named = {"board": [{"id": "p", "title": "алгоритм: автодверь"}]}
        # Строка «что есть, шаги, что нужно» стоит по центру над планом: три клетки по 44 px — 8,25 клетки мира.
        formula = {"board": [{"id": "w", "at": [bx - 1.08, by - 1.75], "cell": [44, 11], "grow": 0.3,
                              "cells": [["что есть", "шаги", "что нужно"]], "mark": [[0, 0]]}]}

        def shine(column, row=None):
            """Клетка строки «что есть — шаги — что нужно» в рамке; row — какой шаг плана подсвечен."""
            boards = [{"id": "w", "mark": [[0, column]]}]
            return {"board": boards + ([{"id": "p", "row": row}] if row is not None else [])}

        paced = at_phrase(S, "n03", "шаг за шагом", -0.2)
        S.say(tim, "n03", pause=0.4, mid=[(at_phrase(S, "n03", "называют алгоритмом"), named, 0),
                                          (at_phrase(S, "n03", "от того"), formula, 0),
                                          (at_phrase(S, "n03", "к тому", -0.1), shine(2), 0),
                                          (paced, shine(1, 0), 0), (paced + 0.45, shine(1, 1), 0),
                                          (paced + 0.9, shine(1, 2), 0)])

        # 3. Проверка: те же шаги в другом порядке — сначала кнопка, потом огонёк.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        swapped = {"board": [{"id": "w", "remove": True},
                             {"id": "p", "title": "те же шаги, другой порядок", "row": None, "ink": [],
                              "set": [[0, 0, "кнопка"], [1, 0, "огонёк — к двери"]], "mark": [[0, 0], [1, 0]]}]}
        S.say(tim, "n04", pause=0.8, mid=notes(S, "n04", [
            (0.4, "проверим себя!"),
            ("если поменять", "а если поменять шаги?"),
            ("сначала кнопка", None, swapped),
            ("потом огонёк", "что теперь будет?")]))
        take(second)
        take(first)
        put(first, button)
        put(second, ember, aim=0)
        always = wait_door(True, 1.5)
        during("t04", lambda: kir.soft([{"goto": [cls.KIR_X, G], "max": 6}, {"face": -1}]), 0.3,
               lead=at_phrase(S, "t04", "Она открыта", -0.3))
        still = wait_door(True, 0.3)
        S.note("другой порядок: дверь открыта без кнопки", always, "и не закрылась", still)
        if not (always and still):
            raise RuntimeError("огонёк за кнопкой светит в дверь, а она закрыта")
        def glow(cells):
            return {"id": "x", "cells": [list(cell) for cell in cells], "t": 0.5, "to": 0.9, "sec": 0.3, "pulse": True}

        same = at_phrase(S, "k06", "Шаги те же", -0.2)
        S.say(tim, "k06", pause=0.4, mid=[
            (0.4, {"glow": [glow([first])]}, 0),
            (same, {"board": [{"id": "p", "row": 0}]}, 0),
            (same + 0.5, {"board": [{"id": "p", "row": 1}]}, 0),
            (at_phrase(S, "k06", "а вышло", -0.1),
             {"board": [{"id": "p", "row": None}], "glow": [glow([(DOOR, G - 1), (DOOR, G)])]}, 0)])

        # 4. Вывод.
        ack = tim.act([{"setup": {"glow": False}, "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i17"] = I17


# ------------------------------------------------------------------ I20. АЛГОРИТМ И СОВЕТ
class I20:
    """Чем алгоритм отличается от совета: решето Эратосфена на ряду из девяти снежных блоков с числами 2…10.
    Блоки настоящие, числа на них — подписи съёмки. Совет «убери лишние» выполнить нельзя: непонятно, какие.
    Алгоритм: оставь двойку, выбей каждое второе; оставь тройку, выбей каждое третье. Кир идёт по блокам
    и выбивает их лапами: блок под собой — сверху, соседний — сбоку (копать можно только клетку, которую видно).
    Для пятёрки выбивать уже нечего — работа кончилась, остались простые числа. Подписи чисел режиссёр ставит
    по карте тайлов: блок выбит — подписи нет. Приметы алгоритма и стена до ста — табло над площадкой."""

    SERIES = "informatics"
    TITLE = ("Чем алгоритм отличается от совета?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("КАЖДОЕ ВТОРОЕ —", "ДОЛОЙ ИЗ РЯДА!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    F0 = 361                             # столбец блока с двойкой; девять блоков — до столбца 369
    KIR_X, TIM_X = F0 - 1, F0 + 9        # Кир начинает слева и идёт по ряду к Тиму
    SIGNS = (362.3, 33.6)                # приметы алгоритма — выше облачков
    HUNDRED = (361.75, 32.3)             # стена до ста: сто клеток по центру кадра, целиком выше облачков
    PRIMES = [2, 3, 5, 7]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, в этом ряду спрятаны особенные числа. Убери лишние!"),
        "k01": ("k", "Какие лишние? Это просто совет: я не знаю, что делать!"),
        "n01": ("n", "Совет оставляет выбор. Алгоритм — нет: в нём каждый шаг понятен и выполняется одинаково, "
                     "кто бы его ни делал."),
        "t02": ("t", "Шаг первый: двойку оставь, а дальше выбей каждое второе число."),
        "k02": ("k", "Четыре! Шесть! Восемь! Десять! Все чётные — долой!"),
        "t03": ("t", "Шаг второй: тройку оставь, а дальше выбей каждое третье."),
        "k03": ("k", "Шестёрки уже нет. Остаётся девятка — долой!"),
        "n02": ("n", "Проверь себя: следующая — пятёрка. Какое число выбивать теперь?"),
        "k04": ("k", "Десятку? Её уже выбили. Больше убирать нечего!"),
        "n03": ("n", "Работа закончилась сама. Остались числа, которые делятся только на себя и на единицу. "
                     "Их называют простыми."),
        "n04": ("n", "У алгоритма пять примет. Он разбит на шаги. Каждый шаг понятен. Выбора в нём нет. "
                     "Работа обязательно кончается. И он годится для ряда любой длины."),
        "n06": ("n", "Вот числа до ста. Те же шаги — и остаются одни простые. Этот способ придумал грек Эратосфен "
                     "больше двух тысяч лет назад."),
        "n05": ("n", "Запомни. Совет оставляет выбор, а алгоритм — нет: шаги понятны, выполняются одинаково "
                     "и обязательно кончаются."),
    }
    BEATS = {}     # длинные реплики котиков идут по частям, чтобы кадр под ними не стоял
    CUT = [("старт", 0, "шаги", 0, {"hold": 2.5}), ("шаги", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Совет: убери лишние"), ("шаги", "Алгоритм: каждое второе, каждое третье"),
                ("пятёрка", "Работа кончилась сама"), ("приметы", "Пять примет алгоритма"), ("вывод", "Что запомнить")]
    HOOK = ("долой", -10, 135)           # Кир идёт по блокам и выбивает чётные
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Совет оставляет", "ask", "СОВЕТ ОСТАВЛЯЕТ ВЫБОР", "", 0, (255, 255, 255)),
            ("алгоритм — нет", "badge:1-2-3", "АЛГОРИТМ — ТОЧНЫЕ ШАГИ", "", 0, (255, 255, 255)),
            ("обязательно кончаются", "badge:СТОП", "И ОН ВСЕГДА КОНЧАЕТСЯ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["КАЖДОЕ ВТОРОЕ —", "ДОЛОЙ ИЗ РЯДА!"],
        "hook_say": "Четыре! Шесть! Восемь! Все чётные — долой!",
        "hook_crop": (640, 450, 1.3),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "АЛГОРИТМ, А НЕ СОВЕТ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, чем алгоритм отличается от совета. Ставь лайк и подписывайся "
                     "на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["КАЖДОЕ ВТОРОЕ —", "ДОЛОЙ ИЗ РЯДА!"], "b": ["ОСТАЛИСЬ ТОЛЬКО", "ОСОБЕННЫЕ ЧИСЛА!"],
                   "sticker": "РЕШЕТО ДЛЯ ЧИСЕЛ", "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.93),
                   "sticker_shorts": (0.5, 0.6)},
        # Превью: A — чётные выбиты, блоки стоят через один; B — остались простые числа, они зелёные.
        "thumb_a_at": ("чётные", 0.8), "thumb_a_crop": (640, 440, 1.6),
        "thumb_b_at": ("простые", 0.8), "thumb_b_crop": (640, 440, 1.6),
        "yt_title": "Чем алгоритм отличается от совета? Решето для чисел | Мур-Глитч",
        "yt_alt": ["Каждое второе — долой: как найти простые числа без догадок",
                   "Совет или алгоритм? Котики выбивают лишние числа из ряда"],
        "yt_about": [
            "В ряду блоков спрятаны особенные числа. Совет «убери лишние» выполнить нельзя: непонятно, какие "
            "лишние. Тим и Кир в игре «Мур-Глитч» действуют по алгоритму: оставляют двойку и выбивают каждое второе "
            "число, оставляют тройку — и выбивают каждое третье. Работа кончается сама, а в ряду остаются простые "
            "числа. Заодно — пять примет, по которым алгоритм отличают от совета.",
            "Блоки в ролике настоящие, Кир выбивает их сам. Числа на блоках, табло с приметами и числа до ста "
            "мы нарисовали. Способ называется решетом Эратосфена, ему больше двух тысяч лет.",
        ],
        "yt_remember": ["совет оставляет выбор, алгоритм — нет;",
                        "алгоритм разбит на шаги, и каждый шаг понятен исполнителю;",
                        "работа по алгоритму обязательно кончается;",
                        "один и тот же алгоритм годится для разных исходных данных — для ряда любой длины."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "алгоритм", "свойства алгоритма",
                    "решето Эратосфена", "простые числа", "алгоритм для детей", "как думает компьютер",
                    "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: выпиши числа от 2 до 50 и вычеркни по этому алгоритму лишние. Дойдя до семёрки, "
                   "ты увидишь, что вычёркивать больше нечего. Сколько чисел осталось?",
        "yt_shorts": "Каждое второе — долой! Как найти особенные числа",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        F0 = cls.F0
        snow, air = T["SNOW"], T["AIR"]
        columns = list(range(F0, F0 + 9))
        gold, red, ask = "#FFD86E", C_FALSE, "#8CEBFF"
        state = {"rule": "", "tint": {}, "left": list(range(2, 11))}

        def number(x):
            return x - F0 + 2

        def column(n):
            return F0 + n - 2

        def look(left, rule, tint, extra=()):
            """Подписи чисел left под блоками (tint — цвета) и подпись правила под полом."""
            tags = [{"at": [column(n) + 0.5, G + 0.72], "text": str(n), "color": tint.get(n, "#FFFFFF")} for n in left]
            if rule:
                tags.append({"at": [F0 + 4.5, 42.75], "text": rule, "color": gold})
            return {"tags": tags + list(extra)}

        def sync():
            """Подписи чисел — по карте тайлов: блок выбит — подписи нет. Возвращает числа, что ещё в ряду."""
            ack = tim.act([{"setup": {"probe": [F0, G, F0 + 8, G]}, "dur": 0}])
            rows = (ack.get("probe") or {}).get("rows") or []
            left = [number(x) for x in columns if rows and int(rows[0][x - F0]) == snow]
            tim.act([{"setup": look(left, state["rule"], state["tint"]), "dur": 0}])
            return left

        def phase(rule, tint):
            """Новое правило под полом и новые цвета чисел: запомнить для sync и вернуть подписи для кадра."""
            state.update(rule=rule, tint=dict(tint))
            return look(state["left"], rule, tint)

        def knock(n, from_top):
            """Кир выбивает блок с числом n: встаёт на него и копает под собой или копает соседний блок сбоку.
            Не выбился — убирает режиссёр, и это пишется в журнал."""
            x = column(n)
            walk = [{"goto": [x, G - 1], "max": 5}] if from_top else [{"face": -1 if x < kir_cell() else 1}]
            kir.soft(walk + [{"dig": [[x, G]], "per": 3, "walk": False}, {"wait": 0.15}])
            left = sync()
            if n in left:
                S.note("блок убрал режиссёр", n)
                tim.act([{"setup": {"set": [[x, G, air]]}, "dur": 0}, {"wait": 0.1}])
                left = sync()
            return left

        def kir_cell():
            return int(kir.status()["player"]["pos"][0] // 16)

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X)], "set": [[x, G, snow] for x in columns]}},
                 {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        S.note("ряд: числа", sync())
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)

        # 1. Совет: «убери лишние» — непонятно, какие.
        every = state["left"]
        S.say(tim, "t01", pause=0.3, mid=[
            (at_phrase(S, "t01", "особенные числа", -0.2), look(every, "", {n: gold for n in every}), 0),
            (at_phrase(S, "t01", "Убери лишние", -0.2), phase("совет: убери лишние", {}), 0)])
        S.say(tim, "k01", pause=0.3, mid=[
            (at_phrase(S, "k01", "Это просто совет", -0.2), phase("совет: а какие — лишние?", {}), 0),
            (at_phrase(S, "k01", "я не знаю", -0.2), phase("совет: а какие — лишние?", {n: ask for n in every}), 0)])
        S.say(tim, "n01", pause=0.4, mid=notes(S, "n01", [
            (0.4, "совет: решай сам…", phase("совет: убери лишние", {})),
            ("Алгоритм — нет", "алгоритм: выбора нет", phase("алгоритм: по шагам", {})),
            ("каждый шаг понятен", "каждый шаг понятен…"),
            ("выполняется одинаково", "…и у всех выходит одинаково")]))

        # 2. Алгоритм. Шаг первый: каждое второе после двойки. Кир идёт по блокам слева направо.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "шаги", ack)
        rule = "шаг 1: каждое второе"
        tim.act([{"setup": phase(rule, {}), "dur": 0}])
        S.say(tim, "t02", pause=0.2, mid=[
            (at_phrase(S, "t02", "двойку оставь", -0.2), phase(rule, {2: gold}), 0),
            (at_phrase(S, "t02", "каждое второе", -0.2), phase(rule, {2: gold, 4: red, 6: red, 8: red, 10: red}), 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "долой", ack)
        begin = S.say(tim, "k02", pause=0.0, block=False)["start_frame"]
        for n in (4, 6, 8, 10):
            left = knock(n, True)
        state["left"] = left
        S.note("после шага 1 в ряду", left)
        now = tim.act([{"wait": 0.05}])["end_frame"]
        tim.act([{"wait": max(0.2, S.dur["k02"] + 0.2 - (now - begin) / 30.0)}])
        if left != [2, 3, 5, 7, 9]:
            raise RuntimeError(f"после шага 1 в ряду {left}")
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "чётные", ack)               # кадр превью — через 0,8 с: блоки стоят через один, облачка нет
        tim.act([{"wait": 1.2}])

        # Шаг второй: каждое третье после тройки. Шестёрки уже нет, остаётся девятка — она сбоку от Кира.
        rule = "шаг 2: каждое третье"
        tim.act([{"setup": phase(rule, {2: gold}), "dur": 0}])
        S.say(tim, "t03", pause=0.2, mid=[
            (at_phrase(S, "t03", "тройку оставь", -0.2), phase(rule, {2: gold, 3: gold}), 0),
            (at_phrase(S, "t03", "каждое третье", -0.2), phase(rule, {2: gold, 3: gold, 9: red}), 0)])
        begin = S.say(tim, "k03", pause=0.0, block=False)["start_frame"]
        tim.act([{"wait": at_phrase(S, "k03", "Остаётся")}])
        left = knock(9, False)
        state["left"] = left
        now = tim.act([{"wait": 0.05}])["end_frame"]
        tim.act([{"wait": max(0.2, S.dur["k03"] + 0.3 - (now - begin) / 30.0)}])
        S.note("после шага 2 в ряду", left)
        if left != cls.PRIMES:
            raise RuntimeError(f"в ряду не простые числа: {left}")

        # Пятёрка: выбивать нечего — работа кончилась.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "пятёрка", ack)
        rule = "шаг 3: каждое пятое"
        tim.act([{"setup": phase(rule, {2: gold, 3: gold}), "dur": 0}])
        S.say(tim, "n02", pause=0.8, mid=notes(S, "n02", [
            ("следующая — пятёрка", None, phase(rule, {2: gold, 3: gold, 5: gold})),
            ("Какое число", "каждое пятое после пяти — это…")]))
        ghost = [{"at": [column(10) + 0.5, G + 0.72], "text": "10", "color": "#8A8F9A"}]
        S.say(tim, "k04", pause=0.3, mid=[
            (at_phrase(S, "k04", "Её уже выбили", -0.2), look(left, rule, state["tint"], ghost), 0),
            (at_phrase(S, "k04", "Больше убирать", -0.2), phase("работа кончилась!", state["tint"]), 0)])
        state["rule"] = "простые числа"
        state["tint"] = {n: C_TRUE for n in cls.PRIMES}
        sync()
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "простые", ack)              # кадр превью — через 0,8 с: простые числа зелёные, облачка нет
        tim.act([{"wait": 1.2}])
        kept = {"glow": [{"id": "x", "cells": [[column(n), G] for n in cls.PRIMES], "t": 0.5, "to": 0.9, "sec": 0.3,
                          "pulse": True}]}
        S.say(tim, "n03", pause=0.4, mid=notes(S, "n03", [
            (0.3, "работа кончилась сама!"),
            ("Остались числа", "2, 3, 5 и 7 — чем похожи?", kept),
            ("делятся только", "делятся только на себя и на 1", {"glow": False}),
            ("Их называют", "это простые числа!")]))

        # 3. Пять примет алгоритма — табло, строки проявляются по словам.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "приметы", ack)
        signs = ["разбит на шаги", "каждый шаг понятен", "выбора нет", "работа кончается", "годится для любого ряда"]
        words = ["Он разбит", "Каждый шаг", "Выбора", "Работа обязательно", "И он годится"]
        sx, sy = cls.SIGNS

        def listed(count):
            return {"board": [{"id": "c", "at": [sx, sy], "cell": [112, 11], "title": "приметы алгоритма",
                               "side": [str(i + 1) for i in range(count)], "cells": [[text] for text in signs[:count]],
                               "ink": [[row, 0, "#2E7D46"] for row in range(count)]}]}

        S.say(tim, "n04", pause=0.4, mid=notes(S, "n04", [(0.2, "пять примет алгоритма"), ("Каждый шаг", "")])
              + [(at_phrase(S, "n04", phrase), listed(index + 1), 0) for index, phrase in enumerate(words)])

        # Числа до ста: те же шаги — выбиты кратные двум, трём, пяти и семи; остались простые.
        hx, hy = cls.HUNDRED
        grid = [[str(row * 10 + col + 1) if row * 10 + col + 1 > 1 else "" for col in range(10)] for row in range(10)]

        def sieve(prime):
            """Клетки, которые гаснут на шаге prime: кратные ему, кроме него самого."""
            return {"board": [{"id": "h", "mark": [[(prime - 1) // 10, (prime - 1) % 10]],
                               "set": [[(n - 1) // 10, (n - 1) % 10, ""] for n in range(2 * prime, 101, prime)]}]}

        primes = [n for n in range(2, 101) if all(n % d for d in range(2, int(n ** 0.5) + 1))]
        hundred = {"board": [{"id": "c", "remove": True},
                             {"id": "h", "at": [hx, hy], "cell": [12, 9], "font": 6, "cells": grid, "grow": 0.4}]}
        green = {"board": [{"id": "h", "mark": [], "ink": [[(n - 1) // 10, (n - 1) % 10, "#2E7D46"] for n in primes]}]}
        length = S.dur["n06"]
        first = at_phrase(S, "n06", "Те же шаги")
        last = at_phrase(S, "n06", "Этот способ")
        pace = (last - first) / 4.0
        S.say(tim, "n06", pause=0.5, mid=[(0.0, hundred, 0)]
              + [(first + pace * index, sieve(prime), 0) for index, prime in enumerate((2, 3, 5, 7))]
              + [(min(length, last + 0.2), green, 0)]
              + notes(S, "n06", [("Этот способ", "это решето Эратосфена"),
                                 ("больше двух тысяч", "ему больше 2000 лет!")]))
        ack = tim.act([{"setup": {"probe": [F0, G, F0 + 8, G]}, "dur": 0}, {"wait": 0.05}])
        board = ack["status"]["film"]["boards"]["h"]["cells"]
        shown = sorted(int(text) for line in board for text in line if text)
        S.note("числа до ста: осталось", len(shown), "совпало с простыми", shown == primes)
        if shown != primes:
            raise RuntimeError("на табло до ста остались не простые числа")

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i20"] = I20


# ------------------------------------------------------------------ I25. ПЕРЕМЕННАЯ
class I25:
    """Что такое переменная: имя, тип и значение. Три переменные, и у каждой значение читается из игры:
    «яблоки» — сколько яблок лежит в сундуке (число), «гость» — кто стоит на нажимной плитке (слово),
    «открыто» — открыта ли дверь на луче (да или нет; кнопку нажимает Кир, дверь закрывается сама).
    Постановка: яблоки в сундук кладёт и забирает режиссёр, когда котик стоит рядом. Рисунок съёмки — табло
    «имя, тип, значение», ярлык с яблоком и числом над сундуком и подписи имён под полом. Попытка положить
    слово в «яблоки» и константа «дней в неделе» — только на табло."""

    SERIES = "informatics"
    TITLE = ("Что такое переменная?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЯРЛЫК ТОТ ЖЕ —", "ВНУТРИ ДРУГОЕ!")
    CENTER = 365.0                       # на полклетки левее обычного: в вертикальном кадре Тим не жмётся к краю
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    CHEST, PLATE, EMBER, BUTTON, DOOR, ROOM, PIE, WALL = 361, 363, 364, 365, 367, 368, 369, 370
    TIM_X, KIR_X = 360, 362              # Тим слева от сундука, Кир справа; дальше Кир идёт к плитке и к кнопке
    BOARD = (360.7, 33.9)                # табло «имя, тип, значение» — выше облачков, по центру кадра
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, зачем сундуку ярлык?"),
        "t01": ("t", "Чтобы звать его по имени. Смотри: в «яблоках» сейчас пять."),
        "k02": ("k", "Кладу ещё два. Ярлык тот же, а внутри уже семь!"),
        "t02": ("t", "А я три заберу. Теперь четыре."),
        "n01": ("n", "Сундук с ярлыком — это переменная. У неё есть имя и значение: имя остаётся, "
                     "а значение меняется."),
        "t03": ("t", "Вот ещё переменная — «гость». Встань-ка на плитку!"),
        "k03": ("k", "Встал. Теперь гость — Кир!"),
        "n02": ("n", "У «гостя» значение — слово. А у переменной «открыто» значений всего два: да или нет."),
        "k04": ("k", "Жму кнопку!"),
        "k05": ("k", "Было «да» — и само стало «нет»!"),
        "n03": ("n", "Что можно хранить в переменной, говорит её тип: число, слово или «да-нет». "
                     "В «яблоки» слово не положишь."),
        "n04": ("n", "А бывают величины, которые не меняются никогда. Дней в неделе всегда семь. Это константа."),
        "n05": ("n", "Запомни. У переменной есть имя, тип и значение. Имя и тип остаются, значение меняется. "
                     "А константа не меняется никогда."),
    }
    BEATS = {}     # длинные реплики котиков идут по частям, чтобы кадр под ними не стоял
    CUT = [("старт", 0, "типы", 0, {"hold": 2.5}), ("типы", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Сундук с ярлыком"), ("типы", "Слово, «да-нет» и константа"), ("вывод", "Что запомнить")]
    HOOK = ("кладу", -15, 135)           # Кир кладёт два яблока: ярлык тот же, а в сундуке уже семь
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("У переменной", "badge:ИМЯ", "ИМЯ, ТИП И ЗНАЧЕНИЕ", "", 0, (255, 255, 255)),
            ("значение меняется", "badge:5-7-4", "ЗНАЧЕНИЕ МЕНЯЕТСЯ", "", 0, (255, 255, 255)),
            ("константа не меняется", "badge:7", "КОНСТАНТА — НИКОГДА", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЯРЛЫК ТОТ ЖЕ —", "ВНУТРИ ДРУГОЕ!"],
        "hook_say": "Ярлык тот же, а внутри уже другое!",
        "hook_crop": (500, 450, 1.3),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ИМЯ, ТИП, ЗНАЧЕНИЕ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, что такое переменная. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ЯРЛЫК ТОТ ЖЕ —", "ВНУТРИ ДРУГОЕ!"], "b": ["ОТКРЫТО?", "ДА ИЛИ НЕТ!"],
                   "sticker": "ПЕРЕМЕННАЯ", "sticker_a": (0.5, 0.455), "sticker_b": (0.5, 0.455),
                   "sticker_shorts": (0.5, 0.66)},
        # Превью: A — сундук «яблоки» между котиками, в нём семь; B — Кир у открытой двери, «открыто» — да.
        # Кадр крупнее обычного, сцена у нижнего края, наклейка — между заголовком и сценой.
        "thumb_a_at": ("семь", 0.9), "thumb_a_crop": (422, 465, 2.0),
        "thumb_b_at": ("да", 0.5), "thumb_b_crop": (752, 465, 2.0),
        "yt_title": "Что такое переменная? Сундук с ярлыком | Мур-Глитч",
        "yt_alt": ["Ярлык тот же, а внутри другое: переменная простыми словами",
                   "Имя, тип и значение: как программа хранит то, что меняется"],
        "yt_about": [
            "На сундуке ярлык «яблоки». Положили два яблока, забрали три — ярлык тот же, а внутри уже другое число. "
            "Так устроена переменная: у неё есть имя и значение. Тим и Кир в игре «Мур-Глитч» находят ещё две "
            "переменные: «гость» — кто стоит на плитке, и «открыто» — открыта ли дверь. Что можно хранить "
            "в переменной, говорит её тип: число, слово или «да-нет». А константа не меняется никогда.",
            "Сундук, плитка, кнопка и дверь в ролике настоящие, и значения на табло взяты из игры: сколько яблок "
            "лежит в сундуке, кто стоит на плитке, открыта ли дверь. Яблоки в сундук кладём и забираем мы, "
            "за кадром. Табло и ярлыки мы нарисовали.",
        ],
        "yt_remember": ["у переменной есть имя, тип и значение;",
                        "имя и тип остаются, значение меняется;",
                        "тип говорит, что можно хранить: число, слово или «да-нет»;",
                        "константа — величина, которая не меняется никогда."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "переменная", "что такое переменная",
                    "типы данных", "константа", "программирование для детей", "как думает компьютер",
                    "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #переменная",
        "yt_home": "Попробуй дома: найди три переменные вокруг себя. Например, «носков в ящике» — число, "
                   "«кто дома» — слова, «свет горит» — да или нет. А что у вас дома константа?",
        "yt_shorts": "Ярлык тот же, а внутри другое! Что такое переменная",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        CHEST, PLATE, DOOR, ROOM, PIE, WALL = cls.CHEST, cls.PLATE, cls.DOOR, cls.ROOM, cls.PIE, cls.WALL
        ember, button = (cls.EMBER, G), (cls.BUTTON, G)
        stone, door_tile = T["STONE"], T["LIGHT_DOOR"]
        apple = I["APPLE"]
        bx, by = cls.BOARD
        no, name_ink = "#D9534F", "#FFD86E"
        names = [{"at": [x + 0.5, 42.75], "text": text, "color": name_ink}
                 for x, text in ((CHEST, "яблоки"), (PLATE, "гость"), (DOOR, "открыто"))]

        def chest_tag(count):
            """Ярлык над сундуком: яблоко и число в его углу, как в ячейке рюкзака."""
            return {"at": [CHEST + 0.5, G], "items": [apple], "count": count}

        def apples():
            """Сколько яблок лежит в сундуке на самом деле."""
            found = EP.machines(tim, [CHEST, G, CHEST, G]).get((CHEST, G)) or {}
            return int((found.get("items") or {}).get(str(apple), 0))

        def guest():
            """Кто стоит на плитке: ник котика или прочерк."""
            for nick, cat in ((TIM, tim), (KIR, kir)):
                if int(cat.status()["player"]["pos"][0] // 16) == PLATE:
                    return nick
            return "—"

        def wait_door(want, seconds):
            """Ждать, пока створка откроется (want) или закроется: её тайл читается короткими шагами."""
            for _step in range(int(seconds / 0.15) + 1):
                ack = tim.act([{"setup": {"probe": [DOOR, G, DOOR, G]}, "dur": 0}, {"wait": 0.15}])
                rows = (ack.get("probe") or {}).get("rows") or []
                if rows and (int(rows[0][0]) == T["LIGHT_DOOR_OPEN"]) == want:
                    return True
            return False

        def value(row, text, **more):
            return {"board": [dict({"id": "m", "set": [[row, 2, text]], "row": row}, **more)]}

        def counted(count):
            """Число яблок в кадре: ярлык над сундуком и клетка табло."""
            return dict(value(0, count), tags=names + [chest_tag(count)])

        def during(key, action, pause, lead=0.0, early=()):
            """Реплика звучит, а действие идёт в это время; после него — остаток реплики и пауза.
            early — [(секунда, setup), …]: что поставить в кадр до действия, чтобы кадр под репликой не стоял."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            for second, setup in early:
                until(second)
                tim.act([{"setup": setup, "dur": 0}])
            if lead > 0.0:
                until(lead)
            action()
            until(S.dur[key] + pause)

        def framed(*cells, after=None):
            """Клетки табло в рамке: [строка, столбец]. after — шаг табло, за которым встаёт рамка."""
            frame = [{"id": "m", "mark": [list(cell) for cell in cells]}]
            return {"board": (after["board"] if after else []) + frame}

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Сундук «яблоки», плитка «гость», огонёк с кнопкой и дверь кладовой «открыто».
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)],
                            "set": [[x, G - 2, stone] for x in (DOOR, ROOM, PIE, WALL)]
                            + [[WALL, G - 1, stone], [WALL, G, stone], [DOOR, G - 1, door_tile], [DOOR, G, door_tile]]}},
                 {"wait": 0.3},
                 {"setup": {"build": [[CHEST, G, "Chest"], [PIE, G, "Chest"], [PLATE, G, "Plate"],
                                      [ember[0], G, "Ember", 0, GREEN], [button[0], G, "Button"]]}},
                 {"setup": {"stock": [[CHEST, G, apple, 5], [PIE, G, I["PIE"], 3]],
                            "machine_set": [[ember[0], G, {"coal": 8}]]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        start = apples()
        S.note("старт: яблок в сундуке", start, "дверь открыта", wait_door(True, 0.0))
        if start != 5:
            raise RuntimeError(f"в сундуке {start} яблок, а не пять")
        ack = tim.act([{"setup": {"tags": names}, "dur": 0}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)

        # 1. «яблоки»: имя то же, значение меняется. Число на табло и на ярлыке — по тому, что лежит в сундуке.
        S.say(tim, "k01", pause=0.3)
        memory = {"board": [{"id": "m", "at": [bx, by], "cell": [46, 12], "font": 9, "title": "переменные",
                             "head": ["имя", "тип", "значение"], "cells": [["яблоки", "число", start]], "row": 0,
                             "ink": [], "grow": 0.3}],
                  "tags": names + [chest_tag(start)]}
        S.say(tim, "t01", pause=0.3, mid=[(at_phrase(S, "t01", "Смотри", -0.3), memory, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "кладу", ack)

        def add_two():
            tim.act([{"setup": {"stock": [[CHEST, G, apple, 2]]}, "dur": 0}, {"wait": 0.15}])
            tim.act([{"setup": counted(apples()), "dur": 0}])

        during("k02", add_two, 0.0, lead=at_phrase(S, "k02", "ещё два"))
        seven = apples()
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "семь", ack)                 # кадр превью — через 0,9 с: в сундуке семь, облачка нет
        tim.act([{"wait": 1.2}])

        def take_three():
            tim.act([{"setup": {"unstock": [[CHEST, G, apple, 3]]}, "dur": 0}, {"wait": 0.15}])
            tim.act([{"setup": counted(apples()), "dur": 0}])

        during("t02", take_three, 0.3, lead=at_phrase(S, "t02", "заберу"))
        four = apples()
        S.note("яблоки: было, положили два, забрали три", start, seven, four)
        if (seven, four) != (7, 4):
            raise RuntimeError(f"в сундуке {seven} и {four} яблок, а в репликах семь и четыре")
        S.say(tim, "n01", pause=0.4, mid=notes(S, "n01", [
            (0.3, "сундук с ярлыком — переменная"),
            ("У неё есть имя", "имя — «яблоки»", framed((0, 0))),
            ("и значение", "значение — сколько яблок", framed((0, 2))),
            ("имя остаётся", None, framed((0, 0))),
            ("а значение меняется", "было 5, стало 7, теперь 4", framed((0, 2))),
            (S.dur["n01"] - 0.15, None, framed())]))

        # 2. Другие типы: «гость» — слово, «открыто» — да или нет.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "типы", ack)
        second = {"board": [{"id": "m", "cells": [["яблоки", "число", four], ["гость", "слово", guest()]], "row": 1}]}
        S.say(tim, "t03", pause=0.1, mid=[(at_phrase(S, "t03", "«гость»", -0.3), second, 0)])
        kir.soft([{"goto": [PLATE, G], "max": 5}, {"face": -1}])
        ack = tim.act([{"wait": 0.3}])
        who = guest()
        S.note("гость: на плитке", who, "плитка нажата", lit(ack, (PLATE, G)))
        if who != KIR:
            raise RuntimeError(f"на плитке {who}, а не Кир")
        tim.act([{"setup": value(1, who), "dur": 0}])
        S.say(tim, "k03", pause=0.3)
        third = {"board": [{"id": "m", "cells": [["яблоки", "число", four], ["гость", "слово", who],
                                                 ["открыто", "да-нет", "нет"]], "row": 2}]}
        during("n02", lambda: kir.soft([{"goto": [button[0] + 1, G], "max": 5}, {"face": -1}]), 0.2,
               lead=at_phrase(S, "n02", "значений всего", -0.1),
               early=[(at_phrase(S, "n02", "значение — слово", -0.2), framed((1, 2))),
                      (at_phrase(S, "n02", "А у переменной"), framed(after=third))])
        tim.act([{"setup": framed((2, 2), after=value(1, guest())), "dur": 0}, {"wait": 0.2}])
        S.say(tim, "k04", pause=0.9)             # облачко успевает погаснуть до кадра превью
        kir.soft([{"use": list(button), "key": 69}])
        opened = wait_door(True, 1.5)
        ack = tim.act([{"setup": value(2, "да" if opened else "нет"), "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "да", ack)                   # кадр превью — через 0,5 с: дверь открыта, «открыто» — да
        closed = wait_door(False, 4.0)
        tim.act([{"setup": value(2, "нет" if closed else "да"), "dur": 0}])
        S.note("открыто: дверь открылась", opened, "и закрылась сама", closed)
        if not (opened and closed):
            raise RuntimeError("дверь не открылась кнопкой или не закрылась сама")
        S.say(tim, "k05", pause=0.3)

        # Тип: что можно хранить. Слово в «яблоки» — ошибка, клетка краснеет и возвращается к числу.
        wrong = {"board": [{"id": "m", "set": [[0, 2, KIR]], "row": 0, "ink": [[0, 2, no]], "mark": [[0, 2]]}]}
        right = {"board": [{"id": "m", "set": [[0, 2, four]], "row": None, "ink": [], "mark": []}]}
        S.say(tim, "n03", pause=0.4, mid=notes(S, "n03", [
            (0.3, "что можно хранить?"),
            ("её тип", "это решает тип", framed((0, 1), (1, 1), (2, 1))),
            ("число, слово", None, framed((0, 1))),
            ("слово или", None, framed((1, 1))),
            ("«да-нет»", "", framed((2, 1)))])
              + [(at_phrase(S, "n03", "В «яблоки»"), wrong, 0),
                 (min(S.dur["n03"], at_phrase(S, "n03", "В «яблоки»") + 1.6), right, 0)])
        # Константа — тоже величина со своим типом, только значение у неё всегда одно.
        const = {"board": [{"id": "m", "title": "переменные и константа",
                            "cells": [["яблоки", "число", four], ["гость", "слово", guest()],
                                      ["открыто", "да-нет", "нет"], ["неделя", "число", "всегда 7"]],
                            "row": 3, "mark": [[3, 2]]}]}
        S.say(tim, "n04", pause=0.5, mid=notes(S, "n04", [
            (0.3, "а что не меняется никогда?"),
            ("Дней в неделе", None, const),
            ("Это константа", "константа: всегда семь")]))

        # 3. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i25"] = I25


# ------------------------------------------------------------------ I26. ПОРЯДОК ДЕЙСТВИЙ
class I26:
    """В каком порядке считать: выражение «2 + 3 × 4» на сундуках с яблоками. В первом сундуке два яблока,
    в трёх следующих — по четыре. Кир считает запись слева направо и получает двадцать, потом идёт вдоль ряда
    и пересчитывает сундуки — четырнадцать. Сколько яблок лежит в каждом сундуке, режиссёр читает из игры
    (mprobe → items): по этим числам идут ярлыки над сундуками и счёт на табло. Проверка со скобками: сундуков
    становится два и три, в каждом по четыре — двадцать. Постановка: яблоки по сундукам раскладывает режиссёр.
    Рисунок съёмки — табло с шагами вычисления, ярлыки и запись под полом."""

    SERIES = "informatics"
    TITLE = ("В каком порядке считать?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ДВАДЦАТЬ ИЛИ", "ЧЕТЫРНАДЦАТЬ?")
    CENTER = 365.0                       # ряд сундуков 360–368 и Тим в столбце 369 — по центру вертикального кадра
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Сундуки стоят через клетку: Кир останавливается между ними и не закрывает ярлыки.
    EXTRA, FIRST, GROUP = 360, 362, (364, 366, 368)
    KIR_X, TIM_X = 361, 369
    LEFT, RIGHT = (360.4, 34.1), (366.0, 34.1)   # два столбика вычислений — выше облачков
    VALUES = (360.6, 33.4)               # итоговая таблица «выражение — значение»
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, сосчитай яблоки: в первом сундуке два и в трёх ещё по четыре."),
        "k01": ("k", "Легко! Два плюс три — пять. Пять на четыре — двадцать!"),
        "t02": ("t", "А у меня четырнадцать! Пересчитай по сундукам."),
        "k02": ("k", "Здесь два."),
        "k03": ("k", "Тут четыре — уже шесть."),
        "k04": ("k", "Ещё четыре — десять."),
        "k05": ("k", "И ещё четыре — четырнадцать!"),
        "k06": ("k", "Четырнадцать… А почему у меня вышло двадцать?"),
        "n01": ("n", "Потому что действия выполняют не подряд, а по старшинству. Сначала умножение: три на четыре — "
                     "двенадцать. Потом сложение: два плюс двенадцать — четырнадцать."),
        "n02": ("n", "А двадцать получится, если сначала нужно сложить. Тогда ставят скобки: их считают первыми."),
        "t03": ("t", "Смотри: два сундука и ещё три, в каждом по четыре яблока."),
        "k07": ("k", "Два плюс три — пять, пять на четыре — двадцать. Вот когда я прав!"),
        "n03": ("n", "У выражения всегда есть значение. Оно бывает числом, а бывает ответом «да» или «нет»: "
                     "двадцать больше четырнадцати? Да."),
        "n04": ("n", "Складывать можно даже слова: «мур» плюс «глитч» — получится «мурглитч»."),
        "n05": ("n", "Запомни. В выражении сначала считают скобки, потом умножение и деление, "
                     "и только потом сложение и вычитание."),
    }
    BEATS = {      # длинные реплики котиков идут по частям, чтобы кадр под ними не стоял; здесь — свои границы
        "t01": ["в первом", "и в трёх"],
    }
    CUT = [("старт", 0, "правило", 0, {"hold": 2.5}), ("правило", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Сколько яблок в сундуках?"), ("счёт", "Пересчитали по сундукам"),
                ("правило", "Сначала умножение"), ("скобки", "Что меняют скобки"), ("вывод", "Что запомнить")]
    HOOK = ("спор", -60, 135)            # у Кира вышло двадцать, а Тим говорит: четырнадцать
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            # Строки одной длины: длинную строку вертикальный кадр рисует мельче соседних.
            ("сначала считают скобки", "badge:( )", "СНАЧАЛА — СКОБКИ", "", 0, (255, 255, 255)),
            ("потом умножение", "badge:×", "ПОТОМ — УМНОЖЕНИЕ", "", 0, (255, 255, 255)),
            ("только потом сложение", "badge:+", "В КОНЦЕ — СЛОЖЕНИЕ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ДВАДЦАТЬ ИЛИ", "ЧЕТЫРНАДЦАТЬ?"],
        # Столбик вычислений стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ДВАДЦАТЬ ИЛИ ЧЕТЫРНАДЦАТЬ?"],
        "hook_text_y": 0.03,
        "hook_say": "У меня двадцать! А у Тима — четырнадцать! Кто прав?",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "СНАЧАЛА — УМНОЖЕНИЕ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, в каком порядке считать. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ДВАДЦАТЬ ИЛИ", "ЧЕТЫРНАДЦАТЬ?"], "b": ["СО СКОБКАМИ —", "УЖЕ ДВАДЦАТЬ!"],
                   "sticker": "2 + 3 × 4 = ?", "sticker_a": (0.5, 0.455), "sticker_b": (0.5, 0.455),
                   "sticker_shorts": (0.5, 0.66)},
        # Превью без табло: A — четыре сундука и запись под полом; B — пять сундуков и запись со скобками.
        "thumb_a_at": ("старт", 0.8), "thumb_a_crop": (671, 461, 1.4),
        "thumb_b_at": ("пять сундуков", 0.9), "thumb_b_crop": (640, 432, 1.25),
        "yt_title": "В каком порядке считать? 2 + 3 × 4 — это 20 или 14? | Мур-Глитч",
        "yt_alt": ["Двадцать или четырнадцать? Порядок действий на сундуках с яблоками",
                   "Зачем нужны скобки: один пример — два ответа"],
        "yt_about": [
            "В первом сундуке два яблока и ещё в трёх — по четыре. Кир записывает «два плюс три умножить "
            "на четыре», считает слева направо и получает двадцать. У Тима выходит четырнадцать. Котики в игре "
            "«Мур-Глитч» пересчитывают яблоки по сундукам и выясняют, почему умножение выполняют раньше сложения, "
            "что меняют скобки и какое значение бывает у выражения: число, «да-нет» или даже слово.",
            "Сундуки и яблоки в ролике настоящие: сколько яблок лежит в каждом сундуке, мы читаем из игры, "
            "и по этим числам идут ярлыки и счёт на табло. Яблоки по сундукам раскладываем мы, за кадром. "
            "Табло с вычислениями и подписи мы нарисовали.",
        ],
        "yt_remember": ["сначала считают то, что в скобках;",
                        "потом умножение и деление;",
                        "потом сложение и вычитание;",
                        "у выражения есть значение: число, «да-нет» или слово."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "порядок действий", "выражение",
                    "скобки", "умножение и сложение", "арифметика для детей", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #порядокдействий",
        "yt_home": "Попробуй дома: сосчитай «десять минус два умножить на три» сначала слева направо, а потом "
                   "по правилам. Получилось двадцать четыре и четыре? Какой ответ верный? А где поставить скобки, "
                   "чтобы вышло двадцать четыре?",
        "yt_shorts": "Двадцать или четырнадцать? В каком порядке считать",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        EXTRA, FIRST, GROUP = cls.EXTRA, cls.FIRST, cls.GROUP
        apple = I["APPLE"]
        gold, plain, good, bad = "#FFD86E", "#FFFFFF", "#2E7D46", "#D9534F"
        scene = {"row": [FIRST] + list(GROUP), "held": {}, "counted": 0, "labels": []}

        def read():
            """Сколько яблок лежит в каждом сундуке ряда на самом деле."""
            found = EP.machines(tim, [EXTRA, G, GROUP[-1], G])
            scene["held"] = {x: int(((found.get((x, G)) or {}).get("items") or {}).get(str(apple), 0))
                             for x in scene["row"]}
            return [scene["held"][x] for x in scene["row"]]

        def tags():
            """Ярлыки над сундуками (сосчитанные — жёлтые) и запись выражения под полом."""
            over = [{"at": [x + 0.5, G], "items": [apple], "count": scene["held"][x],
                     "color": gold if index < scene["counted"] else plain} for index, x in enumerate(scene["row"])]
            return over + [{"at": [x, 42.75], "text": text, "color": gold} for x, text in scene["labels"]]

        def column(key, at, title, first):
            """Табло-столбик: каждая строка — шаг вычисления."""
            return {"id": key, "at": list(at), "cell": [58, 12], "font": 10, "title": title, "cells": [[first]],
                    "ink": [], "grow": 0.3}

        def step(key, row, text, **more):
            return {"board": [dict({"id": key, "set": [[row, 0, text]]}, **more)]}

        def walk(x, face):
            """Кир идёт в клетку между сундуками; сундук мог бы и не пустить — тогда дубль останавливается."""
            kir.soft([{"goto": [x, G], "max": 6}, {"face": face}])
            at = int(kir.status()["player"]["pos"][0] // 16)
            if at != x:
                raise RuntimeError(f"Кир не дошёл до столбца {x}: стоит в {at}")

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]}}, {"wait": 0.3},
                 {"setup": {"build": [[x, G, "Chest"] for x in scene["row"]]}},
                 {"setup": {"stock": [[FIRST, G, apple, 2]] + [[x, G, apple, 4] for x in GROUP]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        start = read()
        S.note("старт: яблок в сундуках", start)
        if start != [2, 4, 4, 4]:
            raise RuntimeError(f"в сундуках {start}, а в репликах два и три раза по четыре")
        scene["labels"] = [(FIRST + 0.5, "2"), (FIRST + 1.5, "+"), (GROUP[1] + 0.5, "3 × 4")]
        ack = tim.act([{"setup": {"tags": tags()}, "dur": 0}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)                # кадр превью A — через 0,8 с: сундуки, ярлыки и запись под полом
        tim.act([{"wait": 0.7}])

        # 1. Спор: Кир считает запись слева направо — двадцать, у Тима четырнадцать.
        S.say(tim, "t01", pause=0.3)
        left = {"board": [column("a", cls.LEFT, "слева направо", "2 + 3 × 4")]}
        S.say(tim, "k01", pause=0.2, mid=[
            (at_phrase(S, "k01", "Два плюс", -0.3), left, 0),
            (at_phrase(S, "k01", "— пять", -0.3), step("a", 1, "5 × 4"), 0),
            (at_phrase(S, "k01", "— двадцать", -0.3), step("a", 2, "20", mark=[[2, 0]]), 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "спор", ack)
        S.say(tim, "t02", pause=0.3)

        # 2. Пересчёт: Кир идёт вдоль ряда, счёт на табло складывается из того, что лежит в сундуках.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "счёт", ack)
        total = 0
        spoken = [("k02", "два", 2), ("k03", "шесть", 6), ("k04", "десять", 10), ("k05", "четырнадцать", 14)]
        for index, (key, word, expected) in enumerate(spoken):
            if index:
                walk(scene["row"][index] - 1, 1)
            total += read()[index]
            if total != expected:
                raise RuntimeError(f"на сундуке {index + 1} счёт {total}, а в реплике {expected}")
            scene["counted"] = index + 1
            if index:
                shown = dict(step("c", 0, total), tags=tags())
            else:
                shown = {"board": [{"id": "c", "at": list(cls.RIGHT), "cell": [58, 14], "font": 12,
                                    "title": "по сундукам", "cells": [[total]], "grow": 0.3}], "tags": tags()}
            S.say(tim, key, pause=0.15, mid=[(at_phrase(S, key, word, -0.3), shown, 0)])
        S.note("пересчёт по сундукам", total)
        S.say(tim, "k06", pause=0.3)

        # 3. Правило: сначала умножение, потом сложение. Двадцать на левом табло зачёркнуто.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "правило", ack)
        rule = {"board": [{"id": "c", "remove": True}, column("r", cls.RIGHT, "по старшинству", "2 + 3 × 4")]}
        scene["labels"] = [(FIRST + 0.5, "2"), (FIRST + 1.5, "+"), (GROUP[1] + 0.5, "12")]
        twelve = dict(step("r", 1, "2 + 12"), tags=tags())
        answer = {"board": [{"id": "r", "set": [[2, 0, str(total)]], "ink": [[2, 0, good]], "mark": [[2, 0]]},
                            {"id": "a", "ink": [[2, 0, bad]], "strike": [2], "mark": []}]}
        S.say(tim, "n01", pause=0.4, mid=notes(S, "n01", [
            (0.4, "почему вышло двадцать?"),
            ("а по старшинству", "не подряд, а по старшинству!"),
            ("три на четыре", "сначала 3 × 4"),
            ("Потом сложение", "потом 2 + 12")])
              + [(at_phrase(S, "n01", "Сначала умножение"), rule, 0),
                 (at_phrase(S, "n01", "— двенадцать"), twelve, 0),
                 (at_phrase(S, "n01", "— четырнадцать"), answer, 0)])

        # 4. Скобки: два сундука и ещё три, в каждом по четыре — вот когда выходит двадцать.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "скобки", ack)
        brackets = {"board": [{"id": "a", "remove": True}, column("p", cls.LEFT, "со скобками", "(2 + 3) × 4")]}
        bracket_notes = notes(S, "n02", [(0.4, "а когда выйдет двадцать?"), ("Тогда ставят", ""),
                                         ("их считают первыми", "скобки считают первыми")])
        EP.both(lambda: S.say(tim, "n02", pause=0.2,
                              mid=bracket_notes + [(at_phrase(S, "n02", "Тогда ставят"), brackets, 0)]),
                lambda: kir.soft([{"goto": [FIRST + 1, G], "max": 6}, {"face": 1}]))
        tim.act([{"setup": {"build": [[EXTRA, G, "Chest"]]}},
                 {"setup": {"stock": [[EXTRA, G, apple, 4], [FIRST, G, apple, 2]]}}, {"wait": 0.2}])
        scene["row"] = [EXTRA, FIRST] + list(GROUP)
        scene["counted"] = 0
        scene["labels"] = [((EXTRA + GROUP[-1] + 1) / 2.0, "(2 + 3) × 4")]
        five = read()
        S.note("скобки: яблок в сундуках", five, "Кир в столбце", int(kir.status()["player"]["pos"][0] // 16))
        if five != [4] * 5:
            raise RuntimeError(f"в сундуках {five}, а в реплике пять раз по четыре")
        tim.act([{"setup": {"tags": tags()}, "dur": 0}, {"wait": 0.3}])

        def counted(count):
            """Ярлыки первых count сундуков — жёлтые: Тим показывает, о каких сундуках говорит."""
            scene["counted"] = count
            return {"tags": tags()}

        S.say(tim, "t03", pause=0.2, mid=[(at_phrase(S, "t03", "два сундука", -0.2), counted(2), 0),
                                          (at_phrase(S, "t03", "ещё три", -0.2), counted(5), 0)])
        twenty = {"board": [{"id": "p", "set": [[2, 0, str(sum(five))]], "ink": [[2, 0, good]], "mark": [[2, 0]]}]}
        S.say(tim, "k07", pause=0.3, mid=[(at_phrase(S, "k07", "— пять", -0.3), step("p", 1, "5 × 4"), 0),
                                          (at_phrase(S, "k07", "— двадцать", -0.3), twenty, 0)])
        if sum(five) != 20:
            raise RuntimeError(f"в пяти сундуках {sum(five)} яблок, а в реплике двадцать")

        # Значение выражения: число, «да-нет» или слово. Перед таблицей кадр без табло — для превью B.
        clear = dict(counted(0), board=[{"id": "p", "remove": True}, {"id": "r", "remove": True}])
        ack = tim.act([{"setup": clear, "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "пять сундуков", ack)        # кадр превью B — через 0,9 с: пять сундуков и запись со скобками
        tim.act([{"wait": 1.3}])
        table = {"board": [{"id": "v", "at": list(cls.VALUES), "cell": [70, 12], "font": 9,
                            "head": ["выражение", "значение"],
                            "cells": [["2 + 3 × 4", total], ["(2 + 3) × 4", sum(five)]], "ink": [], "grow": 0.4}]}
        numbers = {"board": [{"id": "v", "mark": [[0, 1], [1, 1]]}]}
        compare = {"board": [{"id": "v", "set": [[2, 0, f"{sum(five)} > {total}"], [2, 1, "?"]], "row": 2, "mark": []}]}
        yes = {"board": [{"id": "v", "set": [[2, 1, "да"]], "mark": [[2, 1]]}]}
        words = {"board": [{"id": "v", "set": [[3, 0, "«мур» + «глитч»"], [3, 1, "?"]], "row": 3, "mark": []}]}
        glued = {"board": [{"id": "v", "set": [[3, 1, "«мурглитч»"]], "mark": [[3, 1]]}]}
        # Таблица заполняется по словам рассказчицы, между шагами — заметки Тима: кадр под рассказом не стоит.
        S.say(tim, "n03", pause=0.3, mid=[(0.0, table, 0)] + notes(S, "n03", [
            (0.6, "у выражения есть значение"),
            ("Оно бывает числом", None, numbers),
            ("а бывает ответом", "а бывает «да» или «нет»"),
            ("двадцать больше", "", compare),
            ("четырнадцати?", "больше ли 20, чем 14?"),
            ("Да.", "", yes)]))
        S.say(tim, "n04", pause=0.5, mid=notes(S, "n04", [
            (0.3, "а слова складывают?"),
            ("«мур»", "", words),
            ("получится", "вышло одно слово!", glued)]))

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i26"] = I26


# ------------------------------------------------------------------ I28. МАССИВ
class I28:
    """Как хранить сто чисел под одним именем: массив «грибы» — семь сундуков подряд, по одному на день недели.
    Кир находит сундук по номеру и ищет самый большой сбор: идёт по номерам и запоминает лучший. Потом склад —
    три полки по четыре места: номеров два, полка и место. Сколько грибов лежит в сундуках, режиссёр читает
    из игры (mprobe → items) и сверяет с репликами. Постановка: грибы по сундукам раскладывает режиссёр,
    ряд сундуков сменяется складом за кадром (вырезано). Рисунок съёмки — табло массива над сундуками,
    ярлыки с числом, номера под полом и на стойке склада, сетка на сто клеток."""

    SERIES = "informatics"
    TITLE = ("Как хранить сто чисел под одним именем?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ОДНО ИМЯ —", "СЕМЬ СУНДУКОВ!")
    CENTER = 364.5                       # ряд сундуков 361–367, Кир в столбце 360, Тим в столбце 368
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    FIRST = 361                          # первый сундук ряда; семь сундуков стоят подряд
    KIR_X, TIM_X = 360, 368
    PICKED = [3, 5, 4, 9, 2, 7, 6]       # грибов по дням недели; самый большой сбор — в четвёртый день
    # Табло массива: клетка шириной в сундук — ровно над своим сундуком. Над сеткой ещё строка номеров
    # и название: они должны остаться ниже подписи крючка в одну строку.
    TABLE = (361.0, 35.0)
    RACK = 363                           # склад: места в столбцах 363–366, стойки — в 362 и 367
    SHELVES = (37, 39, 41)               # ряды сундуков на полках, сверху вниз: полка 1, 2 и 3
    STORE = [[2, 6, 1, 4], [5, 3, 8, 7], [9, 2, 6, 3]]   # грибов на складе: полка, место
    PICK = (2, 3)                        # «полка два, место три»
    GRID = (361.4, 32.5)                 # сетка на сто клеток — над складом
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, я неделю ходил за грибами! Семь дней — семь сундуков."),
        "t01": ("t", "И у каждого своё имя? «Понедельник», «вторник»… Запутаешься!"),
        "k02": ("k", "Имя у них одно — «грибы». А различаю я их по номеру."),
        "n01": ("n", "Много значений под одним именем — это массив. Каждое значение находят по номеру."),
        "t02": ("t", "Тогда скажи: сколько грибов в сундуке номер четыре?"),
        "k03": ("k", "Номер четыре — девять грибов!"),
        "t03": ("t", "А в номере два?"),
        "k04": ("k", "Пять!"),
        "n02": ("n", "Как найти самый большой сбор? Идём по номерам и запоминаем лучший. Первый — три. "
                     "Второй — пять: больше. Третий — меньше. Четвёртый — девять: новый лучший! "
                     "Пятый, шестой, седьмой — меньше. Ответ — номер четыре."),
        "t04": ("t", "Четвёртый день — четверг. Славно ты тогда погулял!"),
        "n03": ("n", "А если сундуки стоят на полках, одного номера мало. Нужны два: номер полки и номер места."),
        "n04": ("n", "Полка два, место три — здесь восемь грибов."),
        "k06": ("k", "Два номера — и любой сундук найдётся!"),
        "n05": ("n", "Десять полок по десять мест — это уже сто сундуков. А имя у них всё равно одно."),
        "n06": ("n", "Запомни. Массив — это много значений под одним именем. Каждое находят по номеру, "
                     "а в таблице номеров два: строка и столбец."),
    }
    # Между рядом сундуков и складом площадку перестраивает режиссёр — этот кусок вырезан.
    BEATS = {      # длинные реплики котиков идут по частям, чтобы кадр под ними не стоял; под рассказом
        # о складе облачко котика закрыло бы полки — заметка встаёт подписью над складом, в точке (столбец, ряд)
        "n03": [("на полках", "одного номера мало", (365.0, 35.8)),
                ("Нужны два", "два номера: полка и место", (365.0, 35.8))],
    }
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("склад", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Семь сундуков — одно имя"), ("номер", "Сундук по номеру"),
                ("поиск", "Самый большой сбор"), ("склад", "Полка и место: два номера"), ("вывод", "Что запомнить")]
    HOOK = ("номер", 30, 135)            # Тим называет номер, Кир бежит к четвёртому сундуку
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("много значений", "badge:ИМЯ", "МАССИВ: ОДНО ИМЯ", "", 0, (255, 255, 255)),
            ("находят по номеру", "badge:№", "ИЩЕМ ПО НОМЕРУ", "", 0, (255, 255, 255)),
            ("номеров два", "badge:2", "ТАБЛИЦА: ДВА НОМЕРА", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ОДНО ИМЯ —", "СЕМЬ СУНДУКОВ!"],
        # Табло массива стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ОДНО ИМЯ — СЕМЬ СУНДУКОВ!"],
        "hook_text_y": 0.03,
        "hook_say": "Семь сундуков — и у всех одно имя! Как найти нужный?",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "МАССИВ — ОДНО ИМЯ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, что такое массив. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ОДНО ИМЯ —", "СЕМЬ СУНДУКОВ!"], "b": ["ПОЛКА ДВА,", "МЕСТО ТРИ!"],
                   "sticker": "МАССИВ", "sticker_a": (0.5, 0.455), "sticker_b": (0.77, 0.5),
                   "sticker_shorts": (0.5, 0.66), "lines_y_b": 0.13},
        # Превью без табло: A — ряд сундуков с номерами под полом; B — склад целиком, найденный сундук с ярлыком.
        # Кадр B почти без увеличения и с заголовком повыше: под двумя строками должна уместиться верхняя полка.
        "thumb_a_at": ("имя", 0.9), "thumb_a_crop": (640, 461, 1.4),
        "thumb_b_at": ("место", 0.9), "thumb_b_crop": (640, 387, 1.08),
        "yt_title": "Как хранить сто чисел под одним именем? Массив | Мур-Глитч",
        "yt_alt": ["Одно имя — семь сундуков: что такое массив",
                   "Полка два, место три: как устроена таблица"],
        "yt_about": [
            "Кир неделю ходил за грибами и каждый день складывал их в новый сундук. Семь сундуков — и у всех одно "
            "имя, «грибы»: различают их по номеру. Так устроен массив. Тим и Кир в игре «Мур-Глитч» находят сундук "
            "по номеру, ищут самый большой сбор за неделю и строят склад, где номеров уже два: номер полки "
            "и номер места.",
            "Сундуки в ролике настоящие, и числа взяты из игры: сколько грибов лежит в сундуке, мы читаем "
            "из самого сундука. Грибы по сундукам раскладываем мы, за кадром. Табло, ярлыки и номера "
            "мы нарисовали.",
        ],
        "yt_remember": ["массив — много значений под одним именем;",
                        "каждое значение находят по номеру;",
                        "чтобы найти самое большое, идут по номерам и запоминают лучшее;",
                        "в таблице номеров два: строка и столбец."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "массив", "что такое массив",
                    "таблица", "номер элемента", "поиск наибольшего", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #массив",
        "yt_home": "Попробуй дома: запиши в ряд, сколько страниц ты читал в каждый день недели. Найди самое большое "
                   "число способом из ролика: иди по порядку и запоминай лучшее. А теперь так же найди самое "
                   "маленькое!",
        "yt_shorts": "Одно имя — семь сундуков! Что такое массив",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        FIRST, RACK = cls.FIRST, cls.RACK
        row = [FIRST + index for index in range(7)]
        mushroom = I["MUSHROOM"]
        gold, plain = "#FFD86E", "#FFFFFF"
        scene = {"held": [], "labels": []}

        def read():
            """Сколько грибов лежит в каждом сундуке ряда на самом деле."""
            found = EP.machines(tim, [row[0], G, row[-1], G])
            scene["held"] = [int(((found.get((x, G)) or {}).get("items") or {}).get(str(mushroom), 0)) for x in row]
            return scene["held"]

        def tags(hide=None, best=None, lifted=None):
            """Ярлыки над сундуками и подписи под полом. Ярлык сундука, перед которым стоит Кир, убран: он
            закрывал бы мордочку. Лучший — жёлтый; поднятый ярлык висит над головой Кира."""
            over = []
            for index, x in enumerate(row):
                if index == hide:
                    continue
                over.append({"at": [x + 0.5, G - 1.1 if index == lifted else G], "items": [mushroom],
                             "count": scene["held"][index], "color": gold if index == best else plain})
            return over + scene["labels"]

        def calc(text):
            """Заметка в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def shine(cells):
            """Подсветка клеток: о каких сундуках сейчас речь."""
            return {"glow": [{"id": "x", "cells": [list(cell) for cell in cells], "t": 0.5, "to": 0.9, "sec": 0.3,
                              "pulse": True}]}

        def at_chest(index, best=None):
            """Кир идёт к сундуку с этим номером: столбец табло подсвечен, лучший сундук в рамке."""
            kir.soft([{"goto": [row[index], G], "max": 5}, {"face": 1}])
            board = {"id": "m", "col": index}
            if best is not None:
                board["mark"] = [[0, best]]
            tim.act([{"setup": {"board": [board], "tags": tags(hide=index, best=best)}, "dur": 0}])

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]}}, {"wait": 0.3},
                 {"setup": {"build": [[x, G, "Chest"] for x in row]}},
                 {"setup": {"stock": [[x, G, mushroom, count] for x, count in zip(row, cls.PICKED)]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        start = list(read())
        S.note("старт: грибов в сундуках", start)
        if start != cls.PICKED:
            raise RuntimeError(f"в сундуках {start}, а по сценарию {cls.PICKED}")
        ack = tim.act([{"setup": {"tags": tags()}, "dur": 0}, {"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Семь сундуков — одно имя. Имя и номера встают под полом по словам Кира.
        S.say(tim, "k01", pause=0.3)
        days = ["пн", "вт", "ср", "чт", "пт", "сб", "вс"]

        def dated(count):
            """Под первыми count сундуками — дни недели: Тим перечисляет имена, и кадр под репликой не стоит."""
            scene["labels"] = [{"at": [x + 0.5, 42.75], "text": day, "color": plain}
                               for x, day in zip(row[:count], days)]
            return {"tags": tags()}

        S.say(tim, "t01", pause=0.3, mid=[(at_phrase(S, "t01", "«Понедельник»", -0.2), dated(1), 0),
                                          (at_phrase(S, "t01", "«вторник»", -0.2), dated(2), 0),
                                          (at_phrase(S, "t01", "Запутаешься", -0.2), dated(7), 0)])
        name = [{"at": [FIRST - 0.8, 42.75], "text": "грибы", "color": gold}]
        numbers = [{"at": [x + 0.5, 42.75], "text": str(index + 1), "color": gold} for index, x in enumerate(row)]
        scene["labels"] = name
        named = {"tags": tags()}
        scene["labels"] = name + numbers
        numbered = {"tags": tags()}
        S.say(tim, "k02", pause=0.0, mid=[(at_phrase(S, "k02", "«грибы»", -0.3), named, 0),
                                          (at_phrase(S, "k02", "по номеру", -0.3), numbered, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "имя", ack)                  # кадр превью A — через 0,9 с: ряд сундуков, имя и номера, табло нет
        tim.act([{"wait": 1.3}])
        table = {"board": [{"id": "m", "at": list(cls.TABLE), "cell": [16, 12], "font": 9, "title": "массив «грибы»",
                            "head": [str(index + 1) for index in range(7)], "cells": [list(start)], "grow": 0.3}]}
        S.say(tim, "n01", pause=0.3, mid=notes(S, "n01", [
            (0.3, "семь значений — одно имя"),
            ("это массив", "", table),
            ("Каждое значение", "номер — и сундук найден")]))

        # 2. Сундук по номеру: что лежит, Кир «читает» в сундуке, а режиссёр — в игре.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "номер", ack)
        S.say(tim, "t02", pause=0.1)
        at_chest(3)
        if read()[3] != 9:
            raise RuntimeError(f"в четвёртом сундуке {scene['held'][3]} грибов, а в реплике девять")
        S.say(tim, "k03", pause=0.3)
        S.say(tim, "t03", pause=0.1)
        at_chest(1)
        if scene["held"][1] != 5:
            raise RuntimeError(f"во втором сундуке {scene['held'][1]} грибов, а в реплике пять")
        S.say(tim, "k04", pause=0.4)

        # 3. Самый большой сбор: Кир идёт по номерам под слова рассказчицы, лучший сундук — в рамке и жёлтый.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "поиск", ack)
        begin = S.say(tim, "n02", pause=0.0, block=False)["start_frame"]

        def until(second):
            """Дождаться секунды реплики: остаток добирается по кадрам игры."""
            now = tim.act([{"wait": 0.05}])["end_frame"]
            rest = second - (now - begin) / 30.0
            if rest > 0.03:
                tim.act([{"wait": rest}])

        until(0.3)
        tim.act([{"setup": calc("где больше всего грибов?"), "dur": 0}])
        until(at_phrase(S, "n02", "Идём по номерам", -0.2))
        tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3},
                 {"setup": calc("идём по номерам, помним лучший"), "dur": 0}])
        best = None
        for index, word in enumerate(("Первый", "Второй", "Третий", "Четвёртый", "Пятый", "шестой", "седьмой")):
            until(at_phrase(S, "n02", word) - 0.45)
            if index == 0:
                tim.act([{"setup": calc(""), "dur": 0}])
            if best is None or scene["held"][index] > scene["held"][best]:
                best = index
            at_chest(index, best=best)
        S.note("поиск: лучший сундук номер", best + 1, "в нём", scene["held"][best])
        if best != 3:
            raise RuntimeError(f"самый большой сбор в сундуке {best + 1}, а в реплике — в четвёртом")
        # Ответ: Кир возвращается к лучшему сундуку и поднимает его ярлык над головой.
        until(at_phrase(S, "n02", "Ответ") - 0.6)
        kir.soft([{"goto": [row[best], G], "max": 5}, {"face": 1}])
        tim.act([{"setup": {"board": [{"id": "m", "col": best, "mark": [[0, best]]}],
                            "tags": tags(best=best, lifted=best)}, "dur": 0}])
        until(S.dur["n02"] + 0.4)
        # Облачко Тима закрыло бы поднятый ярлык: Кир возвращается на своё место, ярлык — на сундук.
        EP.both(lambda: kir.soft([{"goto": [cls.KIR_X, G], "max": 6}, {"face": 1}]),
                lambda: tim.act([{"wait": 0.25}, {"setup": {"tags": tags(best=best)}, "dur": 0}]))
        tim.act([{"wait": 0.2}])
        scene["labels"] = [dict(label, text="чт") if label["text"] == str(best + 1) else label
                           for label in scene["labels"]]
        S.say(tim, "t04", pause=0.4, mid=[(at_phrase(S, "t04", "четверг", -0.2), {"tags": tags(best=best)}, 0),
                                          (at_phrase(S, "t04", "Славно", -0.1), shine([(row[best], G)]), 0)])

        # Перестройка (вырезано): ряд сундуков убран, на его месте склад — три полки по четыре места.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "перестройка", ack)
        tim.act([{"setup": {"tags": [], "board": False, "glow": False}, "dur": 0}])
        kir.soft([{"goto": [cls.KIR_X, G], "max": 8}, {"face": 1}])
        log = T["LOG"]
        posts = [[x, y, log] for x in (RACK - 1, RACK + 4) for y in range(cls.SHELVES[0], G + 1)]
        boards = [[x, y + 1, log] for x in range(RACK, RACK + 4) for y in cls.SHELVES[:-1]]
        places = [(RACK + place, shelf_row, count) for shelf_row, line in zip(cls.SHELVES, cls.STORE)
                  for place, count in enumerate(line)]
        tim.act([{"setup": {"unstock": [[x, G, mushroom, 0] for x in row]}},
                 {"setup": {"unbuild": [[x, G] for x in row]}}, {"wait": 0.2},
                 {"setup": {"set": posts + boards, "sheath": [RACK, cls.SHELVES[0], RACK + 3, G, 1]}}, {"wait": 0.2},
                 {"setup": {"build": [[x, y, "Chest"] for x, y, _count in places]}},
                 {"setup": {"stock": [[x, y, mushroom, count] for x, y, count in places]}}, {"wait": 0.5}])
        found = EP.machines(tim, [RACK, cls.SHELVES[0], RACK + 3, G])
        stored = [[int(((found.get((RACK + place, shelf_row)) or {}).get("items") or {}).get(str(mushroom), 0))
                   for place in range(4)] for shelf_row in cls.SHELVES]
        S.note("склад: грибов по полкам", stored, "Кир в столбце", int(kir.status()["player"]["pos"][0] // 16))
        if stored != cls.STORE:
            raise RuntimeError(f"на складе {stored}, а по сценарию {cls.STORE}")
        shelf, place = cls.PICK
        value = stored[shelf - 1][place - 1]
        if value != 8:
            raise RuntimeError(f"на полке {shelf}, месте {place} лежит {value} грибов, а в реплике восемь")

        def rack_tags(shelves=False, places=False, pick_shelf=False, pick_place=False):
            """Подписи склада: имя под полом, номера полок на стойке, номера мест под полом, ярлык найденного."""
            out = [{"at": [RACK - 1.6, 42.75], "text": "склад", "color": gold}]
            if shelves:
                out += [{"at": [RACK - 0.5, shelf_row + 0.75], "text": str(number),
                         "color": gold if pick_shelf and number == shelf else plain}
                        for number, shelf_row in enumerate(cls.SHELVES, start=1)]
            if places:
                out += [{"at": [RACK + number - 0.5, 42.75], "text": str(number),
                         "color": gold if pick_place and number == place else plain} for number in range(1, 5)]
            if pick_place:
                out.append({"at": [RACK + place - 0.5, cls.SHELVES[shelf - 1]], "items": [mushroom], "count": value,
                            "color": gold})
            return {"tags": out}

        ack = tim.act([{"setup": rack_tags(), "dur": 0}, {"wait": 0.8}])
        S.mark(tim, "склад", ack)

        # 4. Склад: номеров два — полка и место.
        # Облачко Тима закрыло бы полки, поэтому под рассказом — подсветка: сначала полки по очереди, потом
        # один сундук, который нужно назвать.
        shelves = [[(RACK + spot, shelf_row) for spot in range(4)] for shelf_row in cls.SHELVES]
        wanted = (RACK + place - 1, cls.SHELVES[shelf - 1])
        down = at_phrase(S, "n03", "стоят на полках", -0.2)
        S.say(tim, "n03", pause=0.3, mid=[(down, shine(shelves[0]), 0), (down + 0.5, shine(shelves[1]), 0),
                                          (down + 1.0, shine(shelves[2]), 0),
                                          (at_phrase(S, "n03", "одного номера мало", -0.1), shine([wanted]), 0),
                                          (at_phrase(S, "n03", "Нужны два", -0.1), {"glow": False}, 0),
                                          (at_phrase(S, "n03", "номер полки"), rack_tags(shelves=True), 0),
                                          (at_phrase(S, "n03", "номер места"), rack_tags(True, True), 0)])
        S.say(tim, "n04", pause=0.0, mid=[(at_phrase(S, "n04", "Полка два"), rack_tags(True, True, True), 0),
                                          (at_phrase(S, "n04", "место три"), rack_tags(True, True, True, True), 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "место", ack)                # кадр превью B — через 0,9 с: склад, найденный сундук с ярлыком
        tim.act([{"wait": 1.3}])
        S.say(tim, "k06", pause=0.3)
        hundred = {"board": [{"id": "h", "at": list(cls.GRID), "cell": [10, 7],
                              "cells": [[""] * 10 for _line in range(10)], "mark": [[shelf - 1, place - 1]],
                              "grow": 0.6}]}
        whole = [cell for line in shelves for cell in line]
        S.say(tim, "n05", pause=0.5, mid=[(at_phrase(S, "n05", "сто сундуков", -0.6), hundred, 0),
                                          (at_phrase(S, "n05", "А имя у них", -0.2), shine(whole), 0)])

        # 5. Вывод.
        ack = tim.act([{"setup": {"glow": False}, "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i28"] = I28


# ------------------------------------------------------------------ I27. ПРИСВАИВАНИЕ
class I27:
    """Почему «икс равно икс плюс один» — не ошибка: присваивание кладёт в переменную новое значение, а старое
    пропадает. Переменные — сундуки с яблоками. Программу по строкам ведёт режиссёр: полоса листинга встаёт
    на строку, и он кладёт в сундук столько яблок, сколько велит команда; что получилось, читает из игры
    (mprobe → items) и сверяет с репликами. Сначала сундук «x»: пять, шесть, два. Потом обмен: «a := b; b := a»
    теряет тройку, а с третьим сундуком «t» значения меняются местами. Между частями площадку перестраивает
    режиссёр (вырезано). Рисунок съёмки — листинг, ярлыки с числом и имена под полом."""

    SERIES = "informatics"
    TITLE = ("Почему икс равно икс плюс один — не ошибка?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ИКС РАВНО ИКС", "ПЛЮС ОДИН?!")
    CENTER = 365.0
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    X = 364                              # сундук «x» первой части: Кир слева от него, Тим справа
    A, B, T = 362, 364, 366              # сундуки обмена стоят через клетку; запасной появляется третьим
    # Листинг в три строки рисуется вдвое крупнее: 122 px в ширину, по центру кадра, выше облачков
    # и ниже подписи крючка в одну строку. Подписи у него нет: над ним встаёт подпись крючка.
    CODE = (361.2, 33.3)
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, смотри: «икс равно икс плюс один». Так не бывает!"),
        "t01": ("t", "Это не «равно», а команда: положи в икс новое значение."),
        "n01": ("n", "Первая строка: положить в икс пять."),
        "n02": ("n", "Вторая строка: взять то, что лежит в иксе, прибавить один и положить обратно."),
        "k02": ("k", "Было пять, стало шесть! А куда делась пятёрка?"),
        "t02": ("t", "Пропала. Переменная помнит только то, что положили последним."),
        "n03": ("n", "Ещё команда: положить в икс два. И шестёрки больше нет."),
        "n04": ("n", "Новая задача. В первом сундуке три яблока, во втором — семь. Надо поменять их местами."),
        "k03": ("k", "Легко! В первый кладу столько, сколько во втором. И наоборот!"),
        "k04": ("k", "Ой… Семь и семь. А тройка пропала!"),
        "t03": ("t", "Вернём тройку и начнём сначала. Нужен третий сундук — запасной!"),
        "n05": ("n", "Шаг первый: в запасной кладём столько, сколько в первом, — три. Шаг второй: в первый — столько, "
                     "сколько во втором. Шаг третий: во второй — три из запасного."),
        "k05": ("k", "Получилось! В первом семь, во втором три. Третий сундук спас!"),
        "n06": ("n", "Запомни. Присваивание кладёт в переменную новое значение, а старое пропадает. "
                     "Чтобы поменять два значения местами, нужна третья переменная."),
    }
    # Между сундуком «x» и обменом площадку перестраивает режиссёр — этот кусок вырезан.
    BEATS = {}     # длинные реплики котиков идут по частям, чтобы кадр под ними не стоял
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("обмен", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Икс равно икс плюс один?"), ("обмен", "Как поменять значения местами"),
                ("третий", "Третий сундук"), ("вывод", "Что запомнить")]
    HOOK = ("пропала", -75, 135)         # вторая строка обмена — и в обоих сундуках семь: тройка пропала
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("кладёт в переменную", "badge::=", "ПРИСВОИЛ — ПОЛОЖИЛ", "", 0, (255, 255, 255)),
            ("старое пропадает", "badge:×", "СТАРОЕ ПРОПАДАЕТ", "", 0, (255, 255, 255)),
            ("нужна третья", "badge:3", "ДЛЯ ОБМЕНА — ТРЕТЬЯ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["БЕЗ ТРЕТЬЕГО", "НЕ ПОМЕНЯТЬ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["БЕЗ ТРЕТЬЕГО НЕ ПОМЕНЯТЬ!"],
        "hook_text_y": 0.03,
        "hook_say": "Я положил — и старое пропало! Как же поменять их местами?",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПРИСВОИЛ — ПОЛОЖИЛ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, что такое присваивание. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ИКС РАВНО ИКС", "ПЛЮС ОДИН?!"], "b": ["БЕЗ ТРЕТЬЕГО", "НЕ ПОМЕНЯТЬ!"],
                   "sticker": "x := x + 1", "sticker_a": (0.5, 0.455), "sticker_b": (0.5, 0.455),
                   "sticker_shorts": (0.5, 0.66)},
        # Превью без листинга: A — сундук «x» между котиками, в нём шесть; B — сундуки «a» и «b» до обмена,
        # пока листинг в две строки: с тремя строками он опускается в кадр превью.
        "thumb_a_at": ("шесть", 0.9), "thumb_a_crop": (609, 465, 2.0),
        "thumb_b_at": ("обмен", 1.5), "thumb_b_crop": (609, 479, 1.6),
        "yt_title": "Почему «икс равно икс плюс один» — не ошибка? | Мур-Глитч",
        "yt_alt": ["Икс равно икс плюс один: что такое присваивание",
                   "Как поменять два значения местами: нужен третий сундук"],
        "yt_about": [
            "В программе написано: икс равно икс плюс один. В математике так не бывает, а в программе это команда: "
            "возьми то, что лежит в переменной, прибавь один и положи обратно. Тим и Кир в игре «Мур-Глитч» "
            "выполняют программу по строкам на сундуках с яблоками, теряют тройку, когда кладут новое значение "
            "поверх старого, и находят способ поменять два значения местами — с третьим сундуком.",
            "Сундуки и яблоки в ролике настоящие: сколько яблок лежит в сундуке, мы читаем из игры. Программу "
            "игра не исполняет: по строкам её ведём мы и сами перекладываем яблоки, за кадром. Листинг и ярлыки "
            "мы нарисовали.",
        ],
        "yt_remember": ["присваивание кладёт в переменную новое значение;",
                        "старое значение при этом пропадает;",
                        "«икс равно икс плюс один» значит: взять, прибавить один и положить обратно;",
                        "чтобы поменять два значения местами, нужна третья переменная."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "присваивание", "переменная",
                    "икс равно икс плюс один", "обмен значений", "программирование для детей", "первая программа",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #присваивание",
        "yt_home": "Попробуй дома: возьми два стакана — с соком и с водой — и поменяй напитки местами. Без третьего, "
                   "пустого стакана не обойтись! Сколько переливаний понадобится?",
        "yt_shorts": "Икс равно икс плюс один?! Что такое присваивание",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        X, A, B, T = cls.X, cls.A, cls.B, cls.T
        apple = I["APPLE"]
        gold = "#FFD86E"
        cx, cy = cls.CODE
        scene = {"chests": [(X, "x")], "held": {}}

        def show(**more):
            """Прочитать сундуки и обновить кадр: ярлыки с числом яблок и имена под полом."""
            found = EP.machines(tim, [A, G, T, G])
            scene["held"] = {x: int(((found.get((x, G)) or {}).get("items") or {}).get(str(apple), 0))
                             for x, _name in scene["chests"]}
            tags = [{"at": [x + 0.5, G], "items": [apple], "count": scene["held"][x]} for x, _name in scene["chests"]]
            tags += [{"at": [x + 0.5, 42.75], "text": name, "color": gold} for x, name in scene["chests"]]
            tim.act([{"setup": dict({"tags": tags}, **more), "dur": 0}])
            return [scene["held"][x] for x, _name in scene["chests"]]

        def assign(x, count, listing=None, line=0):
            """Команда присваивания: полоса встаёт на строку, старое содержимое сундука убрано, новое положено."""
            if listing:
                tim.act([{"setup": {"code": [{"id": listing, "line": line}]}, "dur": 0}, {"wait": 0.25}])
            steps = [{"setup": {"unstock": [[x, G, apple, 0]]}, "dur": 0}, {"wait": 0.05}]
            if count > 0:
                steps += [{"setup": {"stock": [[x, G, apple, count]]}, "dur": 0}]
            tim.act(steps + [{"wait": 0.15}])
            show()
            if scene["held"][x] != count:
                raise RuntimeError(f"в сундуке {x} лежит {scene['held'][x]} яблок, а по команде — {count}")

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт секунды нужных слов и выполняет шаги программы."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            for phrase, action in steps:
                until(at_phrase(S, key, phrase))
                action()
            until(S.dur[key] + pause)

        def listing(key, lines, line=0):
            """Листинг вдвое крупнее обычного; ширина — по самой длинной строке серии, чтобы панель не прыгала."""
            return {"code": [{"id": key, "at": [cx, cy], "lang": "pascal", "scale": 2, "cols": 11,
                              "lines": lines, "line": line}]}

        def bar(key, line, error=0):
            """Полоса листинга на строке line; error — строка с красной чертой (0 — нет)."""
            return {"code": [{"id": key, "line": line, "error": error}]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Заметка в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def think(text):
            """Новое облачко Тима — после короткой паузы без облачка: смена текста на месте почти не видна."""
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}, {"setup": calc(text), "dur": 0}])

        def glow(cells):
            return {"glow": [{"id": "x", "cells": [[x, G] for x in cells], "t": 0.5, "to": 0.9, "sec": 0.3,
                              "pulse": True}]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [X - 1, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(X + 1), [KIR] + PD.stand(X - 1)]}}, {"wait": 0.3},
                 {"setup": {"build": [[X, G, "Chest"]]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        start = show()
        S.note("старт: яблок в сундуке x", start)
        if start != [0]:
            raise RuntimeError(f"сундук x не пуст: {start}")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Сундук «x»: пять, шесть, два. Команда кладёт новое значение, старое пропадает.
        # Под длинными репликами кадр не стоит: листинг встаёт уже в реплике Кира, строка с «икс плюс один»
        # подчёркнута как ошибка, а в ответе Тима черта уходит — это не ошибка, а команда.
        program = listing("p", ["x := 5;", "x := x + 1;"], line=2)
        S.say(tim, "k01", pause=0.3, mid=[(at_phrase(S, "k01", "«икс равно", -0.2), program, 0),
                                          (at_phrase(S, "k01", "Так не бывает", -0.2), bar("p", 2, error=2), 0)])
        S.say(tim, "t01", pause=0.3, mid=[(at_phrase(S, "t01", "а команда", -0.3), bar("p", 2), 0),
                                          (at_phrase(S, "t01", "новое значение", 0.2), bar("p", 0), 0)])
        speak("n01", [("положить", lambda: assign(X, 5, "p", 1))])
        speak("n02", [("Вторая", lambda: act(bar("p", 2))),
                      ("взять то", lambda: act(calc("в иксе лежит пять"))),
                      ("прибавить один", lambda: think("пять плюс один — шесть")),
                      ("положить обратно", lambda: (act(calc("")), assign(X, scene["held"][X] + 1)))], pause=0.1)
        if scene["held"][X] != 6:
            raise RuntimeError(f"в сундуке x {scene['held'][X]} яблок, а в реплике шесть")
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "шесть", ack)                # кадр превью A — через 0,9 с: в сундуке «x» шесть, облачка нет
        tim.act([{"wait": 1.3}])
        S.say(tim, "k02", pause=0.3)
        S.say(tim, "t02", pause=0.3)
        third = {"code": [{"id": "p", "set": [[3, "x := 2;"]]}]}
        speak("n03", [("положить в икс два", lambda: (tim.act([{"setup": third, "dur": 0}]), assign(X, 2, "p", 3))),
                      ("И шестёрки", lambda: act(calc("шестёрка пропала!")))], pause=0.6)
        S.note("сундук x после трёх команд", scene["held"][X])

        # Перестройка (вырезано): вместо сундука «x» — сундуки «a» и «b» с тремя и семью яблоками.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "перестройка", ack)
        tim.act([{"setup": dict(calc(""), tags=[], code=False), "dur": 0},
                 {"setup": {"unstock": [[X, G, apple, 0]]}}, {"setup": {"unbuild": [[X, G]]}}, {"wait": 0.2},
                 {"setup": {"teleport": [[TIM] + PD.stand(T + 1), [KIR] + PD.stand(A - 1)]}}, {"wait": 0.2},
                 {"setup": {"build": [[A, G, "Chest"], [B, G, "Chest"]]}},
                 {"setup": {"stock": [[A, G, apple, 3], [B, G, apple, 7]]}}, {"wait": 0.5}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        scene["chests"] = [(A, "a"), (B, "b")]
        pair = show(**listing("s", ["a := b;", "b := a;"]))
        S.note("обмен: яблок в сундуках a и b", pair)
        if pair != [3, 7]:
            raise RuntimeError(f"в сундуках {pair}, а в реплике три и семь")
        ack = tim.act([{"wait": 0.8}])
        S.mark(tim, "обмен", ack)

        # 2. Обмен в две команды теряет тройку.
        S.say(tim, "n04", pause=0.3, mid=notes(S, "n04", [
            ("В первом сундуке", "в первом — три", glow([A])),
            ("во втором", "во втором — семь", glow([B])),
            ("Надо поменять", "а надо — семь и три!", {"glow": False})]))
        speak("k03", [("В первый", lambda: assign(A, scene["held"][B], "s", 1)),
                      ("И наоборот", lambda: assign(B, scene["held"][A], "s", 2))], pause=0.0)
        lost = show()
        S.note("после двух команд", lost)
        if lost != [7, 7]:
            raise RuntimeError(f"после «a := b; b := a» в сундуках {lost}, а в реплике семь и семь")
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "пропала", ack)
        S.say(tim, "k04", pause=0.3, mid=[(at_phrase(S, "k04", "Семь и семь", -0.2), glow([A, B]), 0),
                                          (at_phrase(S, "k04", "А тройка", -0.2),
                                           dict(bar("s", 2, error=2), glow=False), 0)])

        # 3. Третий сундук: значение сначала откладывают.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "третий", ack)

        def spare():
            tim.act([{"setup": {"build": [[T, G, "Chest"]]}}, {"wait": 0.1}])
            scene["chests"] = [(A, "a"), (B, "b"), (T, "t")]
            show(**{"code": [{"id": "s", "lines": ["t := a;", "a := b;", "b := t;"], "line": 0, "error": 0}]})

        speak("t03", [("Вернём", lambda: assign(A, 3, "s", 0)), ("Нужен третий", spare)])
        ready = show()
        if ready != [3, 7, 0]:
            raise RuntimeError(f"перед обменом в сундуках {ready}, а должно быть три, семь и пусто")
        # Между шагами — заметки Тима: что теперь лежит в сундуке. К кадру превью облачка уже нет.
        speak("n05", [("Шаг первый", lambda: assign(T, scene["held"][A], "s", 1)),
                      ("сколько в первом", lambda: act(calc("тройка — в запасном"))),
                      ("Шаг второй", lambda: (act(calc("")), assign(A, scene["held"][B], "s", 2))),
                      ("сколько во втором", lambda: act(calc("в первом — семь"))),
                      ("Шаг третий", lambda: (act(calc("")), assign(B, scene["held"][T], "s", 3))),
                      ("три из запасного", lambda: act(calc("во втором — три. Готово!")))], pause=0.1)
        act(calc(""))
        swapped = show()
        S.note("после трёх команд", swapped)
        if swapped != [7, 3, 3]:
            raise RuntimeError(f"после обмена в сундуках {swapped}, а в реплике семь и три")
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "обмен готов", ack)          # кадр превью B — через 0,9 с: три сундука, обмен сделан
        tim.act([{"wait": 1.3}])
        S.say(tim, "k05", pause=0.4)

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i27"] = I27


# ------------------------------------------------------------------ I18. ИСПОЛНИТЕЛЬ
class I18:
    """Кто выполняет команды не думая: исполнитель — настоящий заводной котик (docs/clockwork.md) в каменном
    коридоре. Его команды — кнопки пульта: шаг, кругом, покрась и другие; других он не знает, и набрать их
    нечем. Тим набирает в окне пульта ленту «шаг · покрась · шаг · покрась», жмёт «пуск» — котик шагает
    и красит пол сам. «Подпрыгни» Тим ищет в палитре — такой кнопки нет. Лента «шаг · шаг · шаг» ведёт
    котика в стену: две команды он выполняет, на третьей встаёт, клетка ленты краснеет, над ним —
    «Не могу: стена» (ответ игры). Какую клетку ленты выполняет котик, где стоит, что покрасил и почему
    встал, режиссёр читает из игры. Пульт и стенки ставит режиссёр; лента словами — рисунок съёмки."""

    SERIES = "informatics"
    TITLE = ("Кто выполняет команды не думая?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("НЕ ПОНИМАЮ!", "НЕ МОГУ!")
    CENTER = 364.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    LEFT, RIGHT = 361, 368               # каменные стенки коридора; клетки коридора — 362…367
    PULT = 362                           # пульт у левой стенки: котик стоит справа и смотрит в коридор
    START = 363
    TIM_X = 360                          # Тим снаружи, за левой стенкой: до пульта он достаёт клавишей E
    KIR_X = 358
    TAPE_Y = 33.3                        # верх табло «лента словами» — у верха кадра, выше облачков
    PROGRAM = [1, 13, 1, 13]             # шаг · покрась · шаг · покрась (ClockworkConsole.Cmd)
    TO_WALL = [1, 1, 1]                  # шаг · шаг · шаг: третий шаг — в стену
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, знакомься: заводной котик. Он исполнитель: выполняет ленту."),
        "k01": ("k", "А что он умеет?"),
        "t02": ("t", "Только то, что есть на пульте: шаг, кругом, покрась… Больше ничего!"),
        "t03": ("t", "Вот лента: шаг, покрась, шаг, покрась. Пуск!"),
        "n01": ("n", "Котик не думает, зачем это нужно. Он берёт команду, выполняет её точно и переходит к следующей. "
                     "Так работает исполнитель."),
        "k02": ("k", "А пусть подпрыгнет!"),
        "t04": ("t", "Ищу кнопку «подпрыгни»… А её на пульте нет!"),
        "n02": ("n", "Исполнитель знает только свои команды. Подпрыгнуть? Такой команды у котика нет — "
                     "её не набрать и не понять."),
        "t05": ("t", "Ладно, новая лента: шаг, шаг, шаг. Пуск!"),
        "k03": ("k", "Не может: там стена!"),
        "n03": ("n", "Команда знакомая, но выполнить её нельзя. Исполнитель не придумывает, как быть: он останавливается "
                     "и ждёт."),
        "n04": ("n", "Запомни. Исполнитель умеет только свои команды и выполняет их точно, не думая. Незнакомую команду "
                     "он не поймёт, а невозможную — не выполнит."),
    }
    CUT = [("старт", 0, "программа", 0, {"hold": 2.5}), ("программа", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Команды котика — кнопки пульта"), ("программа", "Лента: команды по порядку"),
                ("не понимаю", "Незнакомая команда"), ("стена", "Невозможная команда"), ("вывод", "Что запомнить")]
    HOOK = ("упёрся", -75, 135)          # «шаг» — а там стена: котик встаёт, над ним — «Не могу: стена»
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n04", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("только свои команды", "badge:3", "ТОЛЬКО СВОИ КОМАНДЫ", "", 0, (255, 255, 255)),
            ("выполняет их точно", "bolt", "ТОЧНО И НЕ ДУМАЯ", "", 0, (255, 255, 255)),
            ("Незнакомую команду", "ask", "ЧУЖУЮ — НЕ ПОЙМЁТ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["НЕ ПОНИМАЮ!", "НЕ МОГУ!"],
        # Лента словами стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["НЕ ПОНИМАЮ! НЕ МОГУ!"],
        "hook_text_y": 0.03,
        "hook_say": "Шаг? Не могу: там стена! Подпрыгнуть? Такой команды нет!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ИСПОЛНИТЕЛЬ НЕ ДУМАЕТ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, кто такой исполнитель. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["НЕ ПОНИМАЮ!", "НЕ МОГУ!"], "b": ["ШАГ!", "ПОКРАСЬ!"],
                   "sticker": "ИСПОЛНИТЕЛЬ", "sticker_a": (0.5, 0.455), "sticker_b": (0.5, 0.455),
                   "sticker_shorts": (0.5, 0.66)},
        # Превью без ленты: A — котик встал у правой стенки, над ним «Не могу: стена»; B — две клетки покрашены.
        "thumb_a_at": ("упёрся", 0.9), "thumb_a_crop": (790, 482, 2.2),
        "thumb_b_at": ("покрашено", 0.9), "thumb_b_crop": (650, 482, 2.2),
        "yt_title": "Кто выполняет команды не думая? Исполнитель | Мур-Глитч",
        "yt_alt": ["Не понимаю! Не могу! Как работает исполнитель",
                   "Заводной котик выполняет ленту: что он сделает, а что — нет"],
        "yt_about": [
            "Заводной котик — исполнитель: он умеет только команды своего пульта — шаг, кругом, покрась и ещё "
            "несколько. Тим набирает ленту, и котик выполняет её команда за командой, не думая, зачем это нужно. "
            "А если попросить его подпрыгнуть? А если лента ведёт прямо в стену? Что делает исполнитель, когда "
            "команду нельзя понять или выполнить?",
            "Котик в ролике настоящий: ленту Тим набирает в окне пульта, котик шагает и красит пол сам, а «Не могу: "
            "стена» отвечает сама игра. Пульт и стенки поставили мы; ленту словами над площадкой мы нарисовали.",
        ],
        "yt_remember": ["исполнитель умеет только свои команды;",
                        "он выполняет их точно и не думает, зачем;",
                        "незнакомую команду он не поймёт;",
                        "невозможную команду — не выполнит и остановится."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "исполнитель", "команды исполнителя",
                    "что такое исполнитель", "система команд исполнителя", "заводной котик", "алгоритм", "программа",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #исполнитель",
        "yt_home": "Попробуй дома: один игрок — исполнитель, у него три команды: шаг вперёд, поворот направо "
                   "и «хлопни». Второй пишет программу, как дойти от двери до окна. А в игре собери пульт заводного "
                   "котика и набери ленту, которая заведёт его в стену: что он скажет?",
        "yt_shorts": "Не понимаю! Не могу! Кто такой исполнитель",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        import robotics_episodes as ROB
        portrait = tim.portrait_center is not None
        LEFT, RIGHT, PULT, START = cls.LEFT, cls.RIGHT, cls.PULT, cls.START
        stone = T["STONE"]
        words = {1: "шаг", 2: "кругом", 13: "покрась"}

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт секунды нужных слов и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def nth(key, phrase, number=1):
            """Секунда реплики, на которой phrase звучит в number-й раз."""
            line, index = S.lines[key], -1
            for _count in range(number):
                index = line.index(phrase, index + 1)
            return S.dur[key] * index / len(line)

        def tape_board(cmds):
            """Табло «лента словами» у верха кадра, по середине площадки."""
            width = 30
            left = cls.CENTER - len(cmds) * width / 32.0
            return {"board": [{"id": "tape", "remove": True},
                              {"id": "tape", "at": [left, cls.TAPE_Y], "cell": [width, 12], "title": "лента",
                               "cells": [[words[c] for c in cmds]], "grow": 0.4}]}

        def follow(cmds, name):
            """Котик выполняет ленту сам; режиссёр читает пульт раз в 0,1 с: рамка на табло идёт за клеткой,
            которую выполняет котик. Возвращает последнее состояние пульта."""
            shown = None
            for _turn in range(300):
                ack = tim.act([{"setup": {"mprobe": [PULT, G, PULT, G]}, "dur": 0}, {"wait": 0.1}])
                now = next((m for m in ack.get("mprobe") or [] if m.get("kind") == "Clockwork"), {})
                cur = int(now.get("cur", -1))
                if cur != shown and 0 <= cur < len(cmds):
                    tim.act([{"setup": {"board": [{"id": "tape", "mark": [[0, cur]]}]}, "dur": 0}])
                    shown = cur
                if int(now.get("state", 0)) != 1 and _turn > 4:
                    break
            final = pult.state()
            S.note(name, "котик", final.get("cat"), "состояние", final.get("state"), "клетка", final.get("cur"),
                   "почему", final.get("why"), "покрашены", final.get("paint"), "лента", final.get("tape"))
            return final

        def type_tape(key, cmds, run_word, clear=False):
            """Тим набирает ленту кнопками окна под свою реплику: команда — на своём слове; на run_word —
            «пуск». Что встало на ленту, сверяется с игрой перед пуском."""
            line = S.lines[key]
            steps, seen = [], {}
            if clear:
                steps.append((0.1, lambda: pult.press("clear", 0.2)))
            for cmd in cmds:
                word = words[cmd]
                seen[word] = seen.get(word, 0) + 1
                steps.append((nth(key, word, seen[word]) - 0.15, lambda cmd=cmd: pult.press(f"cmd:{cmd}", 0.2)))

            def launch():
                got = str(pult.state().get("tape", ""))
                want = ", ".join(words[c] for c in cmds)
                if got != want:
                    S.note("ленту поставил режиссёр: в окне набралось", got)
                    tim.act([{"setup": {"machine_set": [[PULT, G, {"tape": cmds}]]}, "dur": 0}, {"wait": 0.2}])
                pult.press("run", 0.2)
                pult.window(False)
                tim.act([{"setup": tape_board(cmds), "dur": 0}])

            steps.append((nth(key, run_word) - 0.1, launch))
            return steps

        EP.prepare(tim, kir)
        hide_vine(S, tim)
        # Кусты у пульта рисуются поверх построек: в кадре их нет (мир не меняется).
        tim.act([{"setup": {"hide": {"plants": [LEFT - 3, RIGHT + 1]}}}])
        walls = [[x, y, stone] for x in (LEFT, RIGHT) for y in (G - 1, G)]
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]}}, {"wait": 0.3},
                 {"setup": {"set": walls}}, {"wait": 0.3},
                 {"setup": {"build": [[PULT, G, "Clockwork", 0]]}}, {"wait": 0.3},
                 {"setup": {"machine_set": [[PULT, G, {"slow": True}]]}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        pult = ROB.Pult(S, tim, (PULT, G), cls.CENTER, portrait)
        pult.near_x, pult.aside_x = cls.TIM_X, cls.TIM_X - 1
        first = pult.state()
        S.note("старт: пульт", PULT, "котик", first.get("cat"), "смотрит", first.get("face"))
        if first.get("cat") != [START, G] or int(first.get("face", 0)) != 1:
            raise RuntimeError(f"котик стоит в {first.get('cat')} лицом {first.get('face')}")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Знакомство: команды котика — кнопки пульта. Тим открывает окно под свои слова о пульте.
        S.say(tim, "t01", pause=0.3)
        S.say(tim, "k01", pause=0.2)
        gold = "#FFD86E"

        def skills(count):
            """Подпись под полом с первыми count командами пульта: она растёт вслед за словами Тима."""
            shown = " · ".join(["шаг", "кругом", "покрась"][:count]) + (" …" if count == 3 else "")
            return {"tags": [{"at": [(LEFT + RIGHT + 1) / 2.0, 43.4], "text": "команды пульта: " + shown,
                              "color": gold}]}

        speak("t02", [(at_phrase(S, "t02", word, -0.3), lambda count=index + 1: tim.act([{"setup": skills(count),
                                                                                          "dur": 0}]))
                      for index, word in enumerate(("шаг", "кругом", "покрась"))], pause=0.3)
        pult.window(True, squeeze=True)

        # 2. Лента: команды по порядку. Тим набирает её на словах реплики и жмёт «пуск»; котик идёт сам.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "программа", ack)
        speak("t03", type_tape("t03", cls.PROGRAM, "Пуск"), pause=0.0)
        S.say(tim, "n01", pause=0.0, block=False)
        tim.act([{"goto": [pult.aside_x, G], "max": 3}, {"face": 1}])
        done = follow(cls.PROGRAM, "лента: шаг, покрась, шаг, покрась")
        painted = [cell[0] for cell in (done.get("paint") or [])]
        if (done.get("cat") or [0])[0] != START + 2 or painted != [START + 1, START + 2] or int(done.get("state", 0)) != 2:
            raise RuntimeError(f"первая лента выполнилась не так, как написана: {done}")
        tim.act([{"setup": {"board": [{"id": "tape", "mark": []}]}, "dur": 0}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "покрашено", ack)            # кадр превью B — через 0,9 с: две клетки покрашены, облачка нет
        ROB.after(S, tim, "n01", extra=0.4)

        # 3. Незнакомая команда: «подпрыгни» в палитре нет — набрать её нечем.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "не понимаю", ack)
        S.say(tim, "k02", pause=0.2)
        speak("t04", [(0.1, lambda: pult.window(True, squeeze=True)),
                      (max(0.6, S.dur["t04"] - 0.3), lambda: pult.window(False))], pause=0.4)
        S.say(tim, "n02", pause=0.4)

        # 4. Невозможная команда: «шаг» в стену. Котик встаёт сам, над ним — «Не могу: стена».
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "стена", ack)
        pult.window(True, squeeze=True)
        speak("t05", type_tape("t05", cls.TO_WALL, "Пуск", clear=True), pause=0.0)
        tim.act([{"goto": [pult.aside_x, G], "max": 3}, {"face": 1}])
        stuck = follow(cls.TO_WALL, "лента в стену")
        if ((stuck.get("cat") or [0])[0] != RIGHT - 1 or int(stuck.get("state", 0)) != 3 or stuck.get("why") != "стена"
                or int(stuck.get("cur", -1)) != 2):
            raise RuntimeError(f"котик должен был дойти до стенки и встать на третьей команде: {stuck}")
        tim.act([{"setup": {"board": [{"id": "tape", "mark": [[0, 2]], "ink": [[0, 2, "#D8483E"]]}]}, "dur": 0}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "упёрся", ack)               # кадр превью A — через 0,9 с: котик у стенки, над ним ответ игры
        tim.act([{"wait": 1.3}])
        S.say(tim, "k03", pause=0.3)
        S.say(tim, "n03", pause=0.5)

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n04", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i18"] = I18


# ------------------------------------------------------------------ I19. РИСУЮЩИЙ ИСПОЛНИТЕЛЬ
class I19:
    """Как нарисовать квадрат четырьмя словами: Радужный кот — рисующий исполнитель. Команд две: «вперёд» —
    кот чертит отрезок, «налево» — поворачивает на месте: стрелка у кота показывает, куда он смотрит.
    Квадрат выходит из четырёх пар команд, а с командой «повтори» программа сжимается до трёх строк. Меняя
    числа, кот рисует треугольник и почти круг из двенадцати шагов; с ошибкой в одном числе квадрат
    не сходится. Линию оставляет сам кот («перо» кота-актёра). Куда лететь, считает режиссёр по командам
    программы; команды идут шагами самой реплики, поэтому кот попадает в слова. После каждой фигуры режиссёр
    сверяет с игрой, откуда линия начата, где кот и сошлась ли фигура. Рисунок съёмки — листинг и стрелка.
    В конце — живой пример: после перестройки (вырезано) Тим набирает в окне пульта заводного котика
    (docs/clockwork.md) ленту «повтори 4 · шаг · покрась · конец», и настоящий исполнитель игры сам красит
    четыре клетки пола. Что набралось, где котик и что покрашено, режиссёр читает из игры."""

    SERIES = "informatics"
    TITLE = ("Как нарисовать квадрат четырьмя словами?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("КОТ РИСУЕТ", "ПО КОМАНДАМ!")
    CENTER = 363.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Широкий кадр: котики стоят по краям, фигура — между ними у пола. Облачко котика занимает ряды 37,5–39,7
    # и по четыре клетки в обе стороны от него: до фигуры оно не достаёт. Вертикальный кадр уже: котики ближе,
    # облачко в пять строк поднимается до ряда 36,5 — фигура стоит над ним. Листинг в обоих — над фигурой.
    WIDE = {"tim": 357, "kir": 369, "floor": 41.5, "code": (359.95, 33.3)}
    TALL = {"tim": 359, "kir": 367, "floor": 36.2, "code": (359.95, 28.0)}
    # Столбец, с которого кот начинает квадрат и треугольник, двенадцать шагов и квадрат с ошибкой: каждая
    # фигура встаёт по центру кадра и не доходит до облачка Кира. Все — на целом пикселе мира. Двенадцать
    # шагов начинаются с вершины, поэтому центр «круга» — на полклетки правее начала.
    SQUARE_X, ROUND_X, WRONG_X = 362.0, 362.75, 361.5
    # Живой пример: пульт заводного котика встаёт после перестройки, котик — справа от него и смотрит вправо.
    PULT = 361
    TAPE = [8 + 16 * 4, 1, 13, 12]       # повтори 4 · шаг · покрась · конец (ClockworkConsole.Cmd)
    TAPE_WORDS = ["повтори 4", "шаг", "покрась", "конец"]
    TAPE_Y = 33.3                        # верх табло «лента словами» — у верха кадра, выше облачков
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Знакомься: рисующий исполнитель. Команд две — «вперёд» и «налево»."),
        "k01": ("k", "Всего две? Что же таким нарисуешь?"),
        "n01": ("n", "Команда «вперёд» — кот летит и оставляет след. Команда «налево» — поворачивает на месте. "
                     "Вперёд, налево. Вперёд, налево. И ещё раз — получился квадрат!"),
        "k02": ("k", "Восемь команд ради одного квадрата? Долго!"),
        "t02": ("t", "А есть команда «повтори». С ней программа — всего три строки."),
        "n02": ("n", "Меняем числа. Повтори три раза, а поворот сделай круче — и выходит треугольник."),
        "n03": ("n", "А если шагов много и они короткие? Двенадцать маленьких шагов с небольшим поворотом — "
                     "и получается почти круг."),
        "k03": ("k", "Ого! Программа та же — поменялись только числа!"),
        "n04": ("n", "Но исполнитель делает ровно то, что написано. Ошибись в одном числе — и квадрат не сойдётся."),
        "k04": ("k", "Ой! Это я написал восемьдесят вместо девяноста."),
        "t03": ("t", "Кстати, «повтори» знает и заводной котик. Он исполнитель из игры."),
        "k05": ("k", "Пусть покрасит четыре клетки!"),
        "t04": ("t", "Набираю: повтори четыре — шаг, покрась. Пуск!"),
        "n06": ("n", "Это настоящий исполнитель игры. Котик сам шагает и красит пол — четыре раза подряд. "
                     "А без «повтори» в ленте было бы восемь команд."),
        "n05": ("n", "Запомни. У каждого исполнителя свой набор команд. Рисующему хватает двух: «вперёд» "
                     "и «налево». А команда «повтори» делает программу короткой."),
    }
    CUT = [("старт", 0, "повтори", 0, {"hold": 2.5}), ("повтори", 0, "перестройка", 0, {}),
           ("котик", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Две команды"), ("рисует", "Квадрат по командам"), ("повтори", "Команда «повтори»"),
                ("ошибка", "Ошибка в одном числе"), ("котик", "«Повтори» у заводного котика"),
                ("вывод", "Что запомнить")]
    HOOK = ("вторая", 0, 135)            # вторая, третья и четвёртая стороны: квадрат замыкается
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("свой набор команд", "bulb", "СВОИ КОМАНДЫ", "", 0, (255, 255, 255)),
            ("Рисующему хватает", "badge:2", "ВПЕРЁД И НАЛЕВО", "", 0, (255, 255, 255)),
            ("команда «повтори»", "badge:×4", "ПОВТОРИ — И КОРОЧЕ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["КОТ РИСУЕТ", "ПО КОМАНДАМ!"],
        "hook_say": "Вперёд! Налево! Вперёд! Налево! Смотри — квадрат!",
        "hook_crop": (640, 440, 1.25),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПОВТОРИ ЧЕТЫРЕ РАЗА!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как рисуют по командам. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Фигура стоит у пола между котиками: заголовок превью — как обычно, у верха, наклейка — под фигурой.
        "thumbs": {"a": ["КОТ РИСУЕТ", "ПО КОМАНДАМ!"], "b": ["ДВЕНАДЦАТЬ ШАГОВ —", "И ПОЧТИ КРУГ!"],
                   "sticker": "ВПЕРЁД! НАЛЕВО!", "sticker_a": (0.5, 0.94), "sticker_b": (0.5, 0.94),
                   "sticker_shorts": (0.5, 0.66)},
        # Превью без листинга и облачков: A — готовый квадрат; B — «круг» из двенадцати шагов.
        "thumb_a_at": ("квадрат", 0.4), "thumb_a_crop": (640, 416, 1.5),
        "thumb_b_at": ("круг", 0.9), "thumb_b_crop": (648, 372, 1.2),
        "yt_title": "Как нарисовать квадрат четырьмя словами? | Мур-Глитч",
        "yt_alt": ["Кот рисует по командам: вперёд, налево и «повтори»",
                   "Квадрат, треугольник и почти круг — одной программой в три строки"],
        "yt_about": [
            "У рисующего исполнителя всего две команды: «вперёд» и «налево». Радужный кот в игре «Мур-Глитч» летит "
            "по командам и оставляет за собой линию: четыре раза «вперёд, налево» — и получается квадрат. "
            "С командой «повтори» программа сжимается до трёх строк. Меняем в ней числа — выходит треугольник, "
            "а из двенадцати маленьких шагов — почти круг. Но стоит ошибиться в одном числе, и фигура не сойдётся.",
            "Линию в ролике оставляет сам кот. Куда ему лететь, считаем мы — по командам программы; эту "
            "программу игра не исполняет. Листинг и стрелку у кота мы нарисовали. А в конце — настоящий "
            "исполнитель игры, заводной котик: ленту с «повтори» Тим набирает в окне пульта, и котик сам "
            "шагает и красит пол.",
        ],
        "yt_remember": ["у каждого исполнителя свой набор команд;",
                        "рисующему хватает двух: «вперёд» и «налево»;",
                        "команда «повтори» делает программу короткой;",
                        "исполнитель делает ровно то, что написано: ошибка в числе — и фигура не сойдётся."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "исполнитель", "черепашка",
                    "рисующий исполнитель", "цикл", "команда повтори", "заводной котик", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #исполнитель",
        "yt_home": "Попробуй дома: возьми листок в клетку и карандаш. Команды — «вперёд на три клетки» и «налево». "
                   "Повтори четыре раза — выйдет квадрат. А какую фигуру даст «повтори два раза: вперёд на три, "
                   "налево, вперёд на шесть, налево»? А в игре собери пульт заводного котика и набери «повтори 4 — "
                   "шаг, покрась»: сколько клеток он покрасит, если поменять четвёрку на семь?",
        "yt_shorts": "Кот рисует по командам! Квадрат четырьмя словами",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        import math
        spot = cls.TALL if tim.portrait_center is not None else cls.WIDE
        floor = spot["floor"]
        square, circle, wrong = (cls.SQUARE_X, floor), (cls.ROUND_X, floor), (cls.WRONG_X, floor)
        scene = {"heading": 0.0, "at": square}

        def px(point):
            return [point[0] * 16.0, point[1] * 16.0]

        def cat_now():
            """Кот-актёр по игре: где он, что нарисовано, куда смотрит стрелка."""
            ack = tim.act([{"wait": 0.05}])
            return ((ack.get("status") or {}).get("film") or {}).get("cat") or {}

        def nth(key, phrase, number=1):
            """Секунда реплики, на которой phrase звучит в number-й раз."""
            line, index = S.lines[key], -1
            for _count in range(number):
                index = line.index(phrase, index + 1)
            return S.dur[key] * index / len(line)

        def bar(number, **more):
            """Полоса листинга на строке number; пока листинга нет — пусто."""
            return {"code": [dict({"id": "p", "line": number}, **more)]} if "p" in scene else {}

        def program(count, side, turn, word="раза"):
            """Листинг «повтори»: новые числа встают на место старых, изменённые строки вспыхивают."""
            lines = [f"повтори {count} {word}", f"  вперёд {side}", f"  налево {turn}"]
            if "p" in scene:
                return {"code": [{"id": "p", "set": [[index + 1, text] for index, text in enumerate(lines)],
                                  "line": 0, "error": 0}]}
            scene["p"] = True
            return {"code": [{"id": "p", "at": list(spot["code"]), "lang": "plain", "scale": 1.5, "cols": 14,
                              "lines": lines, "line": 0}]}

        def arrive(second, start, hop):
            """Шаги реплики: с секунды second кот встаёт в начало фигуры start, прежний рисунок стирается.
            С поднятым пером кот подлетает мягко и покачивается, поэтому сначала он летит так (hop секунд),
            потом опускает перо — с ним встаёт точно в точку — и начинает линию заново. Возвращает шаги
            и секунду, с которой можно рисовать."""
            if scene["heading"] % 360.0:
                raise RuntimeError(f"кот смотрит не вправо: {scene['heading']}")
            steps = []
            if hop > 0.0:
                steps += [(second, {"cat": {"pen": False}}, 0),
                          (second, {"cat": {"erase": True, "to": px(start), "speed": 170}}, 0)]
            steps += [(second + hop, {"cat": {"pen": True, "to": px(start), "speed": 170}}, 0),
                      (second + hop + 0.1, {"cat": {"erase": True}}, 0)]
            scene["at"] = start
            return steps, second + hop + 0.15

        def pair(second, turn_at, side, turn, fly):
            """Шаги реплики для пары команд: «вперёд side» с секунды second — кот летит fly секунд —
            и «налево turn» с секунды turn_at. Где кот окажется и куда посмотрит, считает режиссёр."""
            angle = math.radians(scene["heading"])
            scene["at"] = (scene["at"][0] + side * math.cos(angle), scene["at"][1] - side * math.sin(angle))
            scene["heading"] += turn
            go = dict(bar(2), cat={"to": px(scene["at"]), "speed": side * 16.0 / fly})
            spin = dict(bar(3), cat={"head": scene["heading"]})
            return [(second, go, 0), (turn_at, spin, 0)]

        def loop(second, count, side, turn, beat):
            """«Повтори count раз: вперёд side, налево turn» с секунды second, по beat секунд на пару команд:
            чуть меньше половины этого времени кот летит, потом поворачивает. Возвращает шаги и секунду конца."""
            steps = []
            for _turn in range(count):
                steps += pair(second, second + 0.55 * beat, side, turn, 0.45 * beat)
                second += beat
            steps.append((second, dict(bar(0), cat={"stay": True}), 0))
            return steps, second

        def verify(name, start, closed=True):
            """Сверка с игрой после фигуры: линия начата в начале фигуры, кот стоит там, куда привела программа.
            Возвращает, сколько клеток от конца линии до её начала: у замкнутой фигуры — ноль."""
            state = cat_now()
            at, ends = state.get("at") or [0.0, 0.0], state.get("ends") or [[0.0, 0.0], [99.0, 99.0]]
            if math.hypot(ends[0][0] - start[0], ends[0][1] - start[1]) > 0.02:
                raise RuntimeError(f"{name}: линия начата в {ends[0]}, а не в {start}")
            if math.hypot(at[0] - scene["at"][0], at[1] - scene["at"][1]) > 0.02:
                raise RuntimeError(f"{name}: кот в {at}, а по программе должен быть в {scene['at']}")
            gap = math.hypot(ends[1][0] - ends[0][0], ends[1][1] - ends[0][1])
            S.note(f"{name}: конец линии от начала, клеток", round(gap, 2), "точек", state.get("points"),
                   "стрелка", state.get("head_now"))
            if closed and gap > 0.07:
                raise RuntimeError(f"{name}: фигура не замкнулась, {gap:.2f} клетки")
            if not closed and gap < 1.0:
                raise RuntimeError(f"{name}: фигура почти замкнулась, {gap:.2f} клетки")
            return gap

        def where(cat):
            return int(cat.status()["player"]["pos"][0] // 16)

        EP.prepare(tim, kir)
        kir.act([{"goto": [spot["kir"], G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}},
                 {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        if (where(tim), where(kir)) != (spot["tim"], spot["kir"]):
            raise RuntimeError(f"котики стоят в столбцах {where(tim)} и {where(kir)}")
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        tim.act([{"setup": {"cat": {"hatch": px(square), "speed": 100, "head": 0}}, "dur": 0}, {"wait": 0.6}])
        if not cat_now().get("alive"):
            raise RuntimeError("Радужный кот не вышел на площадку")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Две команды и квадрат. Кот попадает в слова: «вперёд» — отрезок, «налево» — поворот стрелки.
        S.say(tim, "t01", pause=0.3)
        S.say(tim, "k01", pause=0.3)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "рисует", ack)
        words = [(at_phrase(S, "n01", "кот летит", -0.15), at_phrase(S, "n01", "поворачивает", -0.1)),
                 (nth("n01", "Вперёд, налево", 1), nth("n01", "налево", 2)),
                 (nth("n01", "Вперёд, налево", 2), nth("n01", "налево", 3)),
                 (at_phrase(S, "n01", "И ещё раз"), 0.0)]
        steps, clock = arrive(0.0, square, hop=0.0)
        second_side = 0.0
        for number, (go_at, turn_at) in enumerate(words):
            go_at = max(go_at, clock)
            fly = 0.8 if number == 0 else 0.5            # первый отрезок — не спеша: его объясняют
            turn_at = max(turn_at, go_at + fly + 0.06)
            steps += pair(go_at, turn_at, 3, 90, fly)
            if number == 1:
                second_side = go_at
            clock = turn_at + 0.35
        steps.append((clock, {"cat": {"stay": True}}, 0))
        ack = S.say(tim, "n01", pause=0.3, mid=steps)
        # Метка крючка — посреди реплики: кот начинает вторую сторону квадрата.
        S.mark(tim, "вторая", {"start_frame": ack["start_frame"] + int(round(second_side * 30.0))})
        verify("квадрат", square)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "квадрат", ack)              # кадр превью A — через 0,4 с: готовый квадрат, листинга нет
        tim.act([{"wait": 0.8}])
        S.say(tim, "k02", pause=0.3)

        # 2. «Повтори»: та же программа в три строки; меняем числа — треугольник и почти круг.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "повтори", ack)
        S.say(tim, "t02", pause=0.4, mid=[(at_phrase(S, "t02", "«повтори»", -0.3), program(4, 3, 90), 0)])
        steps = [(0.15, program(3, 3, 120), 0)]
        ready, clock = arrive(max(0.6, at_phrase(S, "n02", "Повтори три раза", -0.25)), square, hop=0.0)
        drawing, clock = loop(clock, 3, 3, 120, min(1.5, max(0.95, (S.dur["n02"] - clock) / 3.0)))
        S.say(tim, "n02", pause=0.5, mid=steps + ready + drawing)
        verify("треугольник", square)
        steps = [(0.15, program(12, 1, 30, word="раз"), 0)]
        ready, clock = arrive(0.6, circle, hop=1.4)
        clock = max(clock, at_phrase(S, "n03", "Двенадцать", -0.1))
        drawing, clock = loop(clock, 12, 1, 30, min(0.6, max(0.35, (S.dur["n03"] - clock) / 12.0)))
        S.say(tim, "n03", pause=0.4, mid=steps + ready + drawing)
        verify("двенадцать шагов", circle)
        S.say(tim, "k03", pause=0.3)

        # 3. Ошибка в одном числе: поворот восемьдесят вместо девяноста — квадрат не сходится.
        # Листинг убран, дальше говорит рассказчица: кадр превью B — «круг» без листинга и облачка, через 0,9 с.
        ack = tim.act([{"setup": {"code": False}, "dur": 0}, {"wait": 0.05}])
        scene.pop("p")
        S.mark(tim, "круг", ack)
        S.mark(tim, "ошибка", ack)
        steps = [(1.05, program(4, 3, 80), 0)]
        ready, clock = arrive(1.05, wrong, hop=1.5)
        drawing, clock = loop(clock, 4, 3, 80, min(1.5, max(0.9, (S.dur["n04"] - clock) / 4.0)))
        drawing[-1] = (clock, {"code": [{"id": "p", "line": 3, "error": 3}], "cat": {"stay": True}}, 0)
        S.say(tim, "n04", pause=0.4, mid=steps + ready + drawing)
        verify("поворот 80", wrong, closed=False)
        S.say(tim, "k04", pause=0.5)

        # 4. Живой пример: «повтори» знает и настоящий исполнитель игры — заводной котик. Перестройка (вырезано):
        # Радужный кот улетает, рисунок и листинг убраны, режиссёр ставит пульт; котик встаёт справа от него.
        import robotics_episodes as ROB
        portrait = tim.portrait_center is not None
        pult_x, start = cls.PULT, cls.PULT + 1
        lane = [start + 1 + step for step in range(4)]      # клетки, которые покрасит «повтори 4 · шаг · покрась»

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт секунды нужных слов и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "перестройка", ack)
        tim.act([{"setup": {"cat": {"erase": True, "head": False, "bye": True}, "code": False}, "dur": 0},
                 {"wait": 0.3},
                 # Кусты у пульта рисуются поверх построек: в кадре их нет (мир не меняется).
                 {"setup": {"hide": {"plants": [pult_x - 3, lane[-1] + 1]}}},
                 {"setup": {"teleport": [[TIM] + PD.stand(pult_x - 2), [KIR] + PD.stand(spot["kir"])]}},
                 {"wait": 0.3},
                 {"setup": {"build": [[pult_x, G, "Clockwork", 0]]}}, {"wait": 0.3},
                 {"setup": {"machine_set": [[pult_x, G, {"slow": True}]]}}, {"wait": 0.4}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        rows = PD.probe(tim, [start, G - 1, lane[-1], G + 1])
        if any(int(tile) != T["AIR"] for row in rows[:2] for tile in row) or any(int(tile) == T["AIR"] for tile in rows[2]):
            raise RuntimeError(f"дорожка котика занята или без пола: {rows}")
        pult = ROB.Pult(S, tim, (pult_x, G), cls.CENTER, portrait)
        pult.near_x, pult.aside_x = pult_x - 1, pult_x - 2
        first = pult.state()
        S.note("котик: пульт", pult_x, "котик", first.get("cat"), "смотрит", first.get("face"))
        if first.get("cat") != [start, G] or int(first.get("face", 0)) != 1:
            raise RuntimeError(f"заводной котик стоит в {first.get('cat')} лицом {first.get('face')}")
        ack = tim.act([{"wait": 0.6}])
        S.mark(tim, "котик", ack)
        tim.act([{"wait": 0.5}])
        S.say(tim, "t03", pause=0.3)
        S.say(tim, "k05", pause=0.2)

        def tape_board():
            """Табло «лента словами» у верха кадра, по середине площадки."""
            width = 30
            left = cls.CENTER - len(cls.TAPE_WORDS) * width / 32.0
            return {"board": [{"id": "tape", "remove": True},
                              {"id": "tape", "at": [left, cls.TAPE_Y], "cell": [width, 12], "title": "лента",
                               "cells": [cls.TAPE_WORDS], "grow": 0.4}]}

        def four():
            for _press in range(2):                     # число кругов — щелчками по клетке «повтори»: 2 → 3 → 4
                pult.press("slot:0", 0.25)

        def launch():
            """«Пуск»: что встало на ленту, сверяется с игрой; окно закрывается, над площадкой — лента словами."""
            typed = pult.state()
            S.note("лента в окне", typed.get("tape"), "числа повторов", typed.get("reps"))
            if list(typed.get("reps") or []) != [4] or str(typed.get("tape", "")).count(",") != 3:
                S.note("ленту поставил режиссёр")
                tim.act([{"setup": {"machine_set": [[pult_x, G, {"tape": cls.TAPE}]]}, "dur": 0}, {"wait": 0.2}])
            pult.press("run", 0.2)
            pult.window(False)
            tim.act([{"setup": tape_board(), "dur": 0}])

        # Тим набирает ленту в окне пульта, как игрок: «повтори» встаёт вместе с «конец», команды — внутрь.
        pult.window(True, squeeze=True)
        key = "t04"
        speak(key, [(at_phrase(S, key, "повтори", -0.15), lambda: pult.press("cmd:8", 0.2)),
                    (at_phrase(S, key, "четыре", -0.1), four),
                    (at_phrase(S, key, "шаг", -0.15), lambda: pult.press("cmd:1", 0.2)),
                    (at_phrase(S, key, "покрась", -0.15), lambda: pult.press("cmd:13", 0.2)),
                    (at_phrase(S, key, "Пуск", -0.1), launch)], pause=0.0)
        # Котик идёт сам; режиссёр читает пульт раз в 0,1 с: рамка на табло — за клеткой, которую он выполняет.
        S.say(tim, "n06", pause=0.0, block=False)
        tim.act([{"goto": [pult.aside_x, G], "max": 3}, {"face": 1}])
        shown = None
        for _turn in range(300):
            ack = tim.act([{"setup": {"mprobe": [pult_x, G, pult_x, G]}, "dur": 0}, {"wait": 0.1}])
            now = next((m for m in ack.get("mprobe") or [] if m.get("kind") == "Clockwork"), {})
            cur = int(now.get("cur", -1))
            if cur != shown and 0 <= cur < len(cls.TAPE_WORDS):
                tim.act([{"setup": {"board": [{"id": "tape", "mark": [[0, cur]]}]}, "dur": 0}])
                shown = cur
            if int(now.get("state", 0)) != 1 and _turn > 4:
                break
        done = pult.state()
        painted = [cell[0] for cell in (done.get("paint") or [])]
        S.note("котик: лента", done.get("tape"), "котик", done.get("cat"), "состояние", done.get("state"),
               "покрашены", painted)
        if (done.get("cat") or [0])[0] != lane[-1] or painted != lane or int(done.get("state", 0)) != 2:
            raise RuntimeError(f"лента «повтори 4» выполнилась не так, как написана: {done}")
        tim.act([{"setup": {"board": [{"id": "tape", "mark": []}]}, "dur": 0}])
        ROB.after(S, tim, "n06", extra=0.4)

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i19"] = I19


# ------------------------------------------------------------------ I22. АЛГОРИТМ СЛОВАМИ: ОБЩАЯ МЕРКА
class I22:
    """Как найти общую мерку для двух досок: алгоритм Евклида вычитанием, записанный словами в три строки.
    Доски — два ряда настоящих блоков между котиками: нижняя лежит на полу, верхняя — на ней, левые края
    вровень. От длинной доски отрезается кусок длиной с короткую, пока доски не сравняются: восемь и шесть,
    два и шесть, два и четыре, два и два. На строке «сравни доски» по обеим бежит синяя волна — по длинной
    дольше. Кусок перед отрезанием наливается красным, короткая доска — синим: видно, что они равны.
    Потом проверка — плитка в две клетки ложится в обе доски ровно — и другая пара
    досок, девять и шесть: те же три строки дают плитку в три клетки. Блоки убирает режиссёр шагами самой
    реплики и после каждой реплики сверяет длины досок с картой тайлов. Рисунок съёмки — листинг, подсветка
    клеток и подписи."""

    SERIES = "informatics"
    TITLE = ("Как найти общую мерку для двух досок?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ОТРЕЗАЙ, ПОКА", "НЕ СРАВНЯЮТСЯ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    X0 = 361                             # левый край обеих досок; доска — не длиннее девяти клеток
    # Котики стоят по краям, облачка проходят над досками. Чёрный Кир — слева, на светлом фоне; справа,
    # у тёмной стены дома, стоит сиреневый Тим.
    KIR_X, TIM_X = X0 - 1, X0 + 9
    LOW, TOP = G, G - 1                  # ряды досок: нижняя лежит на полу, верхняя — на ней
    FIRST, SECOND = (8, 6), (9, 6)       # длины досок, нижняя и верхняя: общая мерка — две клетки и три
    # Листинг — над облачками. В широком кадре он в полтора раза крупнее и стоит у самого верха: крючок
    # режется ниже него. В вертикальном — ниже заголовка обложки Shorts.
    CODE_WIDE, CODE_TALL = (358.5, 32.6), (360.8, 32.3)
    PROGRAM = ["сравни доски", "от длинной отрежь короткую", "повтори, пока не равны"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, пилим доски на одинаковые плитки. Самые длинные — и без обрезков!"),
        "k01": ("k", "А какой длины плитка? Наугад пилить?"),
        "n01": ("n", "Гадать не нужно: есть алгоритм. Ему больше двух тысяч лет!"),
        "k02": ("k", "Две тысячи лет? И до сих пор работает?"),
        "t02": ("t", "Ещё как! И записан он простыми словами — шаг за шагом."),
        "n02": ("n", "Шаг первый: сравни доски. Восемь и шесть — не равны. Шаг второй: от длинной отрежь кусок "
                     "длиной с короткую. Восемь без шести — осталось два."),
        "n03": ("n", "Шаг третий: повтори, пока доски не равны. Теперь длиннее верхняя: шесть без двух — четыре. "
                     "И ещё раз: четыре без двух — два."),
        "k03": ("k", "Два и два! Сравнялись — стоп!"),
        "t03": ("t", "Значит, плитка — две клетки! Проверяем: четыре плитки и три. Ровно!"),
        "n04": ("n", "Алгоритму всё равно, какие доски. Возьмём девять и шесть. Девять без шести — три. "
                     "Шесть без трёх — три. Сравнялись: плитка — три клетки."),
        "k04": ("k", "Те же три строчки — а доски другие!"),
        "n05": ("n", "Запомни. Алгоритм можно записать словами, шаг за шагом. Этот придумал древний грек Евклид: "
                     "отнимай от большего меньшее, пока числа не сравняются. Так находят наибольший общий "
                     "делитель."),
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "k03": ["стоп!"],
        "n03": [(0.5, "повторять? до каких пор?", "k")],
        "n04": [("Сравнялись", "плитка — три клетки!")],
    }
    CUT = [("старт", 0, "слова", 0, {"hold": 2.5}), ("слова", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Две доски и одинаковые плитки"), ("слова", "Алгоритм словами, шаг за шагом"),
                ("проверка", "Проверка и другие доски"), ("вывод", "Что запомнить")]
    HOOK = ("ещё", 0, 135)               # последний кусок: четыре без двух — доски сравнялись
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("записать словами", "badge:1-2-3", "АЛГОРИТМ — СЛОВАМИ", "", 0, (255, 255, 255)),
            ("отнимай от большего", "badge:8-6", "ОТНИМАЙ МЕНЬШЕЕ", "", 0, (255, 255, 255)),
            ("наибольший общий", "badge:НОД", "ОБЩАЯ МЕРКА — НОД", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ОТРЕЗАЙ, ПОКА", "НЕ СРАВНЯЮТСЯ!"],
        "hook_say": "Четыре без двух — два! Сравнялись — стоп!",
        # Крючок и превью режутся ниже листинга: в кадре доски, котики и строка шагов под полом.
        "hook_crop": (640, 470, 1.45),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "АЛГОРИТМ ЕВКЛИДА!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь алгоритм, которому две тысячи лет. Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ОТРЕЗАЙ, ПОКА", "НЕ СРАВНЯЮТСЯ!"], "b": ["ПЛИТКА ПОДОШЛА", "К ОБЕИМ ДОСКАМ!"],
                   "sticker": "АЛГОРИТМ ЕВКЛИДА", "sticker_a": (0.5, 0.5), "sticker_b": (0.5, 0.5),
                   "sticker_shorts": (0.5, 0.56)},
        # Превью: A — кусок длинной доски налит красным, сейчас его отрежут; B — обе доски выложены плитками.
        "thumb_a_at": ("кусок", 1.9), "thumb_a_crop": (640, 466, 1.6),
        "thumb_b_at": ("плитки", 0.9), "thumb_b_crop": (640, 466, 1.6),
        "yt_title": "Как найти общую мерку для двух досок? Алгоритм Евклида | Мур-Глитч",
        "yt_alt": ["Отрезай, пока не сравняются: алгоритму две тысячи лет",
                   "Три строчки словами — и плитка подходит к обеим доскам"],
        "yt_about": [
            "Две доски нужно распилить на одинаковые плитки — самые длинные и без обрезков. Какой длины плитка? "
            "Гадать не нужно: Тим и Кир в игре «Мур-Глитч» действуют по алгоритму из трёх строк. Сравни доски, "
            "от длинной отрежь кусок длиной с короткую и повторяй, пока доски не сравняются. То, что осталось, "
            "и есть общая мерка. Потом котики проверяют плитку и берут другие доски — те же три строки работают.",
            "Доски в ролике — настоящие блоки игры. Отрезаем их мы, за кадром; листинг, подсветку и числа мы "
            "нарисовали. Алгоритм придумал древнегреческий математик Евклид больше двух тысяч лет назад. "
            "Общую мерку двух чисел математики называют наибольшим общим делителем.",
        ],
        "yt_remember": ["алгоритм можно записать словами — шаг за шагом;",
                        "алгоритм Евклида: от большего числа отнимай меньшее, пока они не сравняются;",
                        "то, что осталось, — наибольший общий делитель двух чисел;",
                        "один и тот же алгоритм годится для любых двух досок."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "алгоритм Евклида",
                    "наибольший общий делитель", "НОД", "словесная запись алгоритма", "алгоритм",
                    "математика для детей", "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG",
                    "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: нарежь из бумаги две полоски — в двенадцать клеток и в восемь. От длинной "
                   "отрезай кусок длиной с короткую, пока полоски не сравняются. Какой длины получилась мерка? "
                   "Проверь: обе полоски должны делиться на неё без остатка.",
        "yt_shorts": "Отрезай, пока не сравняются! Алгоритму две тысячи лет",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        X0, LOW, TOP = cls.X0, cls.LOW, cls.TOP
        log, air = T["LOG"], T["AIR"]
        gold = "#FFD86E"
        scene = {"pair": [0, 0], "trace": []}

        def lengths():
            """Длины досок по карте тайлов: нижняя и верхняя."""
            ack = tim.act([{"setup": {"probe": [X0, TOP, X0 + 8, LOW]}, "dur": 0}, {"wait": 0.05}])
            rows = (ack.get("probe") or {}).get("rows") or [[], []]
            count = [sum(1 for tile in row if int(tile) == log) for row in rows]
            return count[1], count[0]

        def labels(caption=None):
            """Подписи: длина — на первом блоке каждой доски; под полом — пары длин по шагам или своя строка."""
            low, top = scene["pair"]
            tags = [{"at": [X0 + 0.5, LOW + 0.72], "text": str(low)}, {"at": [X0 + 0.5, TOP + 0.72], "text": str(top)}]
            text = " → ".join(scene["trace"]) if caption is None else caption
            if text:
                tags.append({"at": [cls.CENTER, 42.75], "text": text, "color": gold})
            return {"tags": tags}

        def lay(low, top):
            """Положить доски заново: нижняя — low клеток, верхняя — top. Блоки ставит режиссёр."""
            cells = [[X0 + k, LOW, log if k < low else air] for k in range(9)]
            cells += [[X0 + k, TOP, log if k < top else air] for k in range(9)]
            scene["pair"], scene["trace"] = [low, top], [f"{low} и {top}"]
            return {"set": cells}

        def bar(number):
            return {"code": [{"id": "p", "line": number}]}

        def compare(second, until):
            """Шаги реплики для первой строки, «сравни доски»: с секунды second по обеим доскам от левого
            края бежит синяя волна — по длинной она бежит дольше; к секунде until подсветка убрана."""
            low, top = scene["pair"]
            wave = {"glow": [
                {"id": "low", "rect": [X0, LOW, X0 + low - 1, LOW], "t": 0.5,
                 "spread": {"from": [X0, LOW], "speed": 7, "to": 0.12}},
                {"id": "top", "rect": [X0, TOP, X0 + top - 1, TOP], "t": 0.5,
                 "spread": {"from": [X0, TOP], "speed": 7, "to": 0.12}}]}
            wave.update(bar(1))
            return [(second, wave, 0), (max(until, second + max(low, top) / 7.0 + 0.4), {"glow": False}, 0)]

        def cut(glow_at, cut_at, ruler_at=None):
            """Шаги реплики для одного отрезания. С секунды glow_at кусок на конце длинной доски наливается
            красным, а короткая доска — синим (с секунды ruler_at, если она названа): видно, что они одной
            длины. С секунды cut_at кусок убран, числа обновлены. Полоса листинга стоит на второй строке."""
            low, top = scene["pair"]
            if low == top:
                raise RuntimeError(f"доски уже равны: {low} и {top}")
            row, other, long, short = (LOW, TOP, low, top) if low > top else (TOP, LOW, top, low)
            piece = [X0 + long - short, row, X0 + long - 1, row]
            red = {"id": "piece", "rect": piece, "t": 0.5, "to": 1.0, "sec": 0.35, "pulse": True}
            blue = {"id": "ruler", "rect": [X0, other, X0 + short - 1, other], "t": 0.5, "to": 0.1, "sec": 0.35}
            if ruler_at is None:
                steps = [(glow_at, dict(bar(2), glow=[red, blue]), 0)]
            else:
                steps = [(glow_at, dict(bar(2), glow=[red]), 0), (max(ruler_at, glow_at + 0.5), {"glow": [blue]}, 0)]
            scene["pair"] = [long - short, top] if row == LOW else [low, long - short]
            scene["trace"].append(f"{scene['pair'][0]} и {scene['pair'][1]}")
            gone = {"set": [[x, row, air] for x in range(piece[0], piece[2] + 1)], "glow": False}
            gone.update(labels())
            return steps + [(max(cut_at, steps[-1][0] + 0.8), gone, 0)]

        def tiles(size, rows):
            """Плитки длиной size на досках в рядах rows: каждая вторая подкрашена синим — видно, сколько их."""
            cells = []
            for row in rows:
                length = scene["pair"][0 if row == LOW else 1]
                if length % size:
                    raise RuntimeError(f"доска в {length} клеток не делится на плитки по {size}")
                cells += [[X0 + k, row] for k in range(length) if (k // size) % 2 == 1]
            return {"glow": [{"id": "tiles", "cells": cells, "t": 0.14}]}

        def expect(name, pair):
            """Сверка с игрой: длины досок по карте тайлов — те, что названы в реплике."""
            found = lengths()
            S.note(f"{name}: доски по карте", list(found), "по шагам", " → ".join(scene["trace"]))
            if tuple(found) != tuple(pair) or list(found) != scene["pair"]:
                raise RuntimeError(f"{name}: доски {found}, а должны быть {pair}")

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]}}, {"wait": 0.3},
                 {"setup": dict(lay(*cls.FIRST), **labels())}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        expect("старт", cls.FIRST)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Задача: одинаковые плитки без обрезков. Алгоритм — три строки словами; котики читают их, пока
        # говорят: долгую реплику рассказчицы над неподвижным кадром проверка считает стоп-кадром.
        S.say(tim, "t01", pause=0.3)
        S.say(tim, "k01", pause=0.3)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "слова", ack)
        cx, cy = cls.CODE_TALL if portrait else cls.CODE_WIDE
        listing = {"code": [{"id": "p", "at": [cx, cy], "lang": "plain", "scale": 1 if portrait else 1.5, "cols": 26,
                             "nums": True, "lines": cls.PROGRAM, "line": 0}]}
        ack = S.say(tim, "n01", pause=0.3, mid=[(at_phrase(S, "n01", "есть алгоритм", -0.2), listing, 0)])
        size = ((ack.get("status") or {}).get("film") or {}).get("codes", {}).get("p", {}).get("size")
        S.note("листинг: размер в пикселях мира", size, "левый верхний угол", [cx, cy])
        S.say(tim, "k02", pause=0.3)
        steps = [(at_phrase(S, "t02", "простыми словами"), bar(1), 0)]
        steps.append((max(steps[-1][0] + 0.5, at_phrase(S, "t02", "шаг за шагом")), bar(2), 0))
        steps.append((steps[-1][0] + 0.5, bar(3), 0))
        S.say(tim, "t02", pause=0.3, mid=steps)

        # 2. Алгоритм по шагам: восемь и шесть → два и шесть → два и четыре → два и два.
        key = "n02"
        steps = [(0.05, bar(1), 0)]
        steps += compare(max(0.5, at_phrase(S, key, "сравни доски", -0.2)), at_phrase(S, key, "не равны", 0.6))
        steps.append((max(steps[-1][0] + 0.1, at_phrase(S, key, "Шаг второй", -0.1)), bar(2), 0))
        piece_at = max(steps[-1][0] + 0.3, at_phrase(S, key, "отрежь кусок"))
        steps += cut(piece_at, at_phrase(S, key, "осталось два", -0.15), at_phrase(S, key, "длиной с короткую"))
        ack = S.say(tim, key, pause=0.4, mid=steps)
        frame_mark("кусок", ack, piece_at)       # кадр превью A — через 1,9 с: кусок красный, мерка синяя
        expect("первый кусок", (2, 6))
        key = "n03"
        steps = [(at_phrase(S, key, "Шаг третий", -0.1), bar(3), 0)]
        steps += compare(max(0.8, at_phrase(S, key, "Теперь длиннее", -0.1)), 0.0)
        steps += cut(max(steps[-1][0] + 0.1, at_phrase(S, key, "шесть без двух", -0.1)),
                     at_phrase(S, key, "— четыре", 0.1))
        again = max(steps[-1][0] + 0.3, at_phrase(S, key, "И ещё раз", -0.05))
        steps += [(again, bar(3), 0), (again + 0.4, bar(1), 0)]
        steps += cut(max(again + 0.8, at_phrase(S, key, "четыре без двух", -0.1)), at_phrase(S, key, "— два", 0.1))
        steps.append((steps[-1][0] + 0.5, bar(0), 0))
        ack = S.say(tim, key, pause=0.3, mid=steps)
        frame_mark("ещё", ack, again)            # отсюда крючок: последний кусок — и доски сравнялись
        expect("сравнялись", (2, 2))
        S.say(tim, "k03", pause=0.3)

        # 3. Проверка: плитка в две клетки ложится в обе доски; потом другие доски — те же три строки.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        measure = scene["pair"][0]
        low, top = cls.FIRST
        if measure != 2 or (low // measure, top // measure) != (4, 3):
            raise RuntimeError(f"плитка {measure}, плиток {low // measure} и {top // measure}: "
                               "в реплике — две клетки, четыре плитки и три")
        back = lay(low, top)
        back.update(labels(f"плитка — {measure} клетки"))
        low_tiles = tiles(measure, (LOW,))
        low_tiles.update(labels(f"{low} = {low // measure} плитки"))
        both_tiles = tiles(measure, (LOW, TOP))
        both_tiles.update(labels(f"{low} = {low // measure} плитки · {top} = {top // measure} плитки"))
        show_at = at_phrase(S, "t03", "Проверяем", -0.2)
        steps = [(show_at, back, 0),
                 (max(show_at + 0.7, at_phrase(S, "t03", "четыре плитки", -0.1)), low_tiles, 0),
                 (max(show_at + 1.4, at_phrase(S, "t03", "и три", -0.1)), both_tiles, 0)]
        S.say(tim, "t03", pause=0.3, mid=steps)
        expect("плитки", cls.FIRST)
        # Дальше говорит рассказчица: кадр превью B — доски в плитках, без облачка, через 0,9 с.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "плитки", ack)
        key = "n04"
        fresh = lay(*cls.SECOND)
        fresh.update({"glow": False})
        fresh.update(labels())
        steps = [(max(1.3, at_phrase(S, key, "Возьмём", -0.1)), fresh, 0)]
        steps += compare(steps[-1][0] + 0.15, 0.0)
        steps += cut(max(steps[-1][0] + 0.1, at_phrase(S, key, "Девять без шести", -0.1)),
                     at_phrase(S, key, "— три", 0.1))
        second_piece = at_phrase(S, key, "Шесть без трёх", -0.1)
        steps += [(max(steps[-1][0] + 0.2, second_piece - 0.35), bar(1), 0)]
        steps += cut(max(steps[-1][0] + 0.3, second_piece), at_phrase(S, key, "— три. Сравнялись", 0.1))
        steps.append((steps[-1][0] + 0.5, bar(0), 0))
        S.say(tim, key, pause=0.4, mid=steps)
        expect("другие доски", (3, 3))
        S.say(tim, "k04", pause=0.5)

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i22"] = I22


# ------------------------------------------------------------------ I24. ЯЗЫК ДЛЯ МАШИНЫ: ДВЕ ЯМЫ И ВЁДРА
class I24:
    """На каком языке говорят с машиной: задача о четырёх вёдрах и язык из трёх слов. Под полом вырыты две ямы,
    на пять вёдер и на три, — их видно в разрезе. Вода в них настоящая, а ведро воды в игре — ровно одна клетка.
    В большой яме пять вёдер, оставить нужно четыре. Кир говорит «отлей немного» — такую команду не выполнить.
    Тогда появляется язык из трёх слов: «перелей», «вылей», «наполни». Программа из пяти строк оставляет
    в большой яме четыре ведра. Строку с переставленными словами машина не понимает: порядок записи строгий.
    Воду переливает режиссёр шагами самой реплики, по ведру за шаг, и после каждой реплики сверяет уровни
    с картой тайлов. Рисунок съёмки — листинг, стрелки и подписи. В конце — живой пример: после перестройки
    (вырезано) у пульта заводного котика (docs/clockwork.md) лента с перепутанными словами «конец · шаг ·
    повтори 2». Её ставит режиссёр — окном такую не набрать, она приходит готовой, как из файла мира. Тим жмёт
    «пуск», и игра отвечает «Не понимаю: лишний «конец»»; ленту по правилам Тим набирает в окне сам, и котик
    делает два шага. Что на ленте, почему котик стоит и где он, режиссёр читает из игры."""

    SERIES = "informatics"
    TITLE = ("На каком языке говорят с машиной?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЧЕТЫРЕ ВЕДРА", "БЕЗ ЛИНЕЙКИ!")
    CENTER = 365.5
    CAM_Y = 41.7                         # камера ниже обычного: под полом видны ямы в разрезе, ряды 42–47
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    KIR_X, TIM_X = 361, 370              # чёрный Кир — слева, на светлом фоне; Тим — у стены дома
    FLOOR = G + 1                        # ряд пола: ямы идут от него вниз
    SIZES = {"А": 5, "Б": 3}             # сколько вёдер входит в яму; в большой с самого начала пять
    # Листинг стоит под полом слева, ямы — правее. В вертикальном кадре места меньше: листинг обычного
    # размера, ямы сдвинуты к Тиму.
    WIDE = {"wells": {"А": 364, "Б": 366}, "code": (356.0, 42.5), "scale": 1.25}
    TALL = {"wells": {"А": 366, "Б": 368}, "code": (360.15, 42.5), "scale": 1}
    PLAN = ["отлей немного"]
    WORDS = ["перелей", "вылей", "наполни"]
    MOVES = (("pour", "А", "Б"), ("empty", "Б"), ("pour", "А", "Б"), ("fill", "А"), ("pour", "А", "Б"))
    WRONG = "Б в А перелей"
    # Живой пример: после перестройки ямы засыпаны, камера поднимается к полу; пульт заводного котика — слева,
    # котик — справа от него, Кир стоит за его дорожкой. Перепутанную ленту ставит режиссёр: окном её не набрать.
    PULT = 363
    LIVE = {"tim": 361, "kir": 368, "cam_y": 37.8, "tape_y": 33.3}
    MIXED = [12, 1, 8 + 16 * 2]          # конец · шаг · повтори 2 — блоки не сходятся (ClockworkConsole.Cmd)
    MIXED_WORDS = ["конец", "шаг", "повтори 2"]
    RIGHT = [8 + 16 * 2, 1, 12]          # повтори 2 · шаг · конец
    RIGHT_WORDS = ["повтори 2", "шаг", "конец"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, задачка! В большой яме пять вёдер воды. Малая — на три, пустая."),
        "t02": ("t", "Оставь в большой ровно четыре ведра. Меток на стенках нет!"),
        "k01": ("k", "Легко! Отлей немного в малую — и готово."),
        "n01": ("n", "«Отлей немного» — это сколько?"),
        "k02": ("k", "Ну… ведро. Или два?"),
        "n02": ("n", "Вот и машина не поймёт. Ей нужен язык, где слов мало и у каждого ровно один смысл."),
        "n03": ("n", "В языке этих ям три слова. «Перелей» — лить из одной ямы в другую, пока первая не опустеет "
                     "или вторая не наполнится."),
        "n04": ("n", "«Вылей» — опустошить яму."),
        "n05": ("n", "Снова «перелей»: теперь большая яма пуста. «Наполни» — долить её до краёв."),
        "n06": ("n", "И последнее «перелей»: в малую входит одно ведро — в большой остаётся ровно четыре!"),
        "k03": ("k", "Четыре! И ни одной метки!"),
        "n07": ("n", "А порядок слов в таком языке строгий. Напишем наоборот: «Б в А перелей»."),
        "k04": ("k", "Ошибка! Машина не поняла ни слова!"),
        "n09": ("n", "В игре тоже есть исполнитель со строгим языком — заводной котик. Ленту ему принесли готовой, "
                     "а слова в ней перепутаны."),
        "t03": ("t", "Конец, шаг, повтори два… Ну, пробуем. Пуск!"),
        "k05": ("k", "Не понимает! Совсем как у нас: слова переставили — и всё."),
        "t04": ("t", "Набираю по правилам: повтори два — шаг. Пуск!"),
        "n08": ("n", "Запомни. Язык программирования устроен так: слов мало, у каждого ровно один смысл, "
                     "а порядок записи строгий."),
    }
    TTS_TEXT = {   # буквы в кавычках голос читает по именам
        "n07": "А порядок слов в таком языке строгий. Напишем наоборот: «бэ в а, перелей».",
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "n02": [("где слов мало", "слов мало — смысл один")],
        "n06": [("в малую входит", "одно ведро — и готово!", "k")],
        "n07": [("Напишем наоборот", "а если слова переставить?", "k")],
        "n09": [("заводной котик", "вот пульт, а вот котик"), ("слова в ней перепутаны", "«конец» — в начале?", "k")],
    }
    CUT = [("старт", 0, "язык", 0, {"hold": 2.5}), ("язык", 0, "перестройка", 0, {}),
           ("котик", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Задача: оставить четыре ведра"), ("язык", "Язык из трёх слов"),
                ("порядок", "Строгий порядок слов"), ("котик", "Заводной котик: «Не понимаю»"),
                ("вывод", "Что запомнить")]
    HOOK = ("наполни", -5, 135)          # «наполни» и последнее «перелей»: в большой яме остаётся четыре ведра
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n08", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("слов мало", "badge:3", "СЛОВ МАЛО", "", 0, (255, 255, 255)),
            ("ровно один смысл", "badge:1", "СМЫСЛ — ОДИН", "", 0, (255, 255, 255)),
            ("порядок записи", "badge:1-2-3", "ПОРЯДОК СТРОГИЙ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЧЕТЫРЕ ВЕДРА", "БЕЗ ЛИНЕЙКИ!"],
        # Сцена занимает весь широкий кадр: у крючка подпись в одну строку у самого верха и кадр без обрезки.
        "hook_text_wide": ["ЧЕТЫРЕ ВЕДРА БЕЗ ЛИНЕЙКИ!"],
        "hook_text_y": 0.03,
        "hook_say": "Наполни! Перелей! В большой яме — ровно четыре ведра!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ТРИ СЛОВА — И ГОТОВО!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, на каком языке говорят с машиной. Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["КАК ОТМЕРИТЬ", "ЧЕТЫРЕ ВЕДРА?"], "b": ["ЧЕТЫРЕ ВЕДРА", "БЕЗ ЛИНЕЙКИ!"],
                   "sticker": "ЯЗЫК ДЛЯ МАШИНЫ", "sticker_a": (0.5, 0.5), "sticker_b": (0.5, 0.5),
                   "sticker_shorts": (0.5, 0.45)},
        # Превью без листинга: A — задача, в большой яме пять вёдер; B — итог, в большой яме четыре.
        "thumb_a_at": ("задача", 0.9), "thumb_a_crop": (640, 470, 1.25),
        "thumb_b_at": ("итог", 0.6), "thumb_b_crop": (640, 470, 1.25),
        "yt_title": "На каком языке говорят с машиной? Четыре ведра без линейки | Мур-Глитч",
        "yt_alt": ["Три слова — и машина поняла: перелей, вылей, наполни",
                   "Как отмерить четыре ведра, если ямы на пять и на три?"],
        "yt_about": [
            "В большой яме пять вёдер воды, малая — на три ведра. Нужно оставить в большой ровно четыре, а меток "
            "на стенках нет. «Отлей немного» — так говорят люди, но машина такой команды не поймёт: немного — "
            "это сколько? Тим и Кир в игре «Мур-Глитч» записывают решение на языке из трёх слов: «перелей», "
            "«вылей» и «наполни». У каждого слова ровно один смысл, а порядок слов строгий — и пять строк "
            "программы отмеряют четыре ведра. А потом — настоящий исполнитель игры, заводной котик: ленту "
            "с перепутанными словами он не понимает, а ту же ленту по правилам выполняет.",
            "Вода в ролике настоящая: ведро воды в игре — это ровно одна клетка. Переливаем её мы, за кадром, "
            "по ведру за раз; листинг, стрелки и числа мы нарисовали. Перепутанную ленту в пульт котика тоже "
            "поставили мы: окно пульта такую набрать не даст, «конец» оно ставит само. «Не понимаю» отвечает "
            "игра, а правильную ленту Тим набирает в окне, как игрок.",
        ],
        "yt_remember": ["машине алгоритм записывают на особом языке;",
                        "слов в нём мало, и у каждого ровно один смысл;",
                        "порядок записи строгий: переставил слова — машина не поймёт;",
                        "такие языки называют языками программирования."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "язык программирования",
                    "формальный язык", "исполнитель Водолей", "задача о переливании", "алгоритм", "заводной котик",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #программирование",
        "yt_home": "Попробуй дома: две банки — на пять стаканов и на три — и кран с водой. Тремя командами — "
                   "«наполни», «вылей», «перелей» — отмерь ровно один стакан. А потом запиши своё решение "
                   "по строчкам, как программу. А в игре собери пульт заводного котика: почему «конец» окно "
                   "ставит само, как только поставишь «повтори»?",
        "yt_shorts": "Четыре ведра без линейки! Язык из трёх слов",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        wells, sizes, FLOOR = spot["wells"], cls.SIZES, cls.FLOOR
        dirt, air, water = T["DIRT"], T["AIR"], T["WATER"]
        level = {"А": sizes["А"], "Б": 0}
        text = {"pour": "перелей {} в {}", "empty": "вылей {}", "fill": "наполни {}"}
        program = [text[move[0]].format(*move[1:]) for move in cls.MOVES]

        def cell(name, bucket):
            """Клетка ведра номер bucket в яме name; счёт вёдер — от дна, с единицы."""
            return [wells[name], FLOOR + sizes[name] - bucket]

        def labels():
            """Подписи над ямами: имя ямы и сколько в ней вёдер."""
            return [{"at": [wells[name] + 0.5, FLOOR - 0.25], "text": f"{name}: {level[name]}"} for name in wells]

        def levels():
            """Сколько вёдер в ямах по карте тайлов."""
            left, right = min(wells.values()), max(wells.values())
            ack = tim.act([{"setup": {"probe": [left, FLOOR, right, FLOOR + max(sizes.values()) - 1]}, "dur": 0},
                           {"wait": 0.05}])
            rows = (ack.get("probe") or {}).get("rows") or []
            return {name: sum(1 for row in rows if int(row[x - left]) == water) for name, x in wells.items()}

        def expect(name, pair):
            """Сверка с игрой: в ямах столько вёдер, сколько названо в реплике."""
            found = levels()
            S.note(f"{name}: в ямах по карте", found, "по программе", dict(level))
            if found != level or (level["А"], level["Б"]) != tuple(pair):
                raise RuntimeError(f"{name}: в ямах {found}, а должно быть {pair}")

        def listing(lines, **more):
            """Листинг под полом: тот же номер — те же место и ширина, меняются только строки."""
            entry = {"id": "p", "at": list(spot["code"]), "lang": "plain", "scale": spot["scale"], "cols": 13,
                     "lines": lines, "line": 0, "error": 0}
            entry.update(more)
            return {"code": [entry]}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def arrow(move):
            """Стрелка команды: «перелей» — дугой из ямы в яму, «наполни» — сверху в яму, «вылей» — из ямы вверх."""
            top, sky = FLOOR - 1.0, FLOOR - 3.5
            x = wells[move[1]] + 0.5
            if move[0] == "pour":
                x2 = wells[move[2]] + 0.5
                pts = [[x, top], [(x + x2) / 2.0, top - 1.1], [x2, top]]
            else:
                pts = [[x, sky], [x, top]] if move[0] == "fill" else [[x, top], [x, sky]]
            return {"lines": [{"id": "flow", "kind": "arrow", "pts": pts, "color": "#6FC3FF", "flow": 3, "grow": 0.2}]}

        def command(number, second, times=None, pace=0.3):
            """Шаги реплики для строки программы number с секунды second: полоса листинга, стрелка и вёдра
            по одному — в секунды times или через pace. Возвращает шаги и секунду, когда команда выполнена."""
            move = cls.MOVES[number - 1]
            first = move[1]
            if move[0] == "pour":
                count = min(level[first], sizes[move[2]] - level[move[2]])
            else:
                count = sizes[first] - level[first] if move[0] == "fill" else level[first]
            if count <= 0:
                raise RuntimeError(f"строка {number}: команде нечего делать")
            head = bar(number)
            head.update(arrow(move))
            steps, clock = [(second, head, 0)], second + 0.35
            for index in range(count):
                if times:
                    clock = max(clock, times[min(index, len(times) - 1)])
                cells = []
                if move[0] != "fill":
                    cells.append(cell(first, level[first]) + [air])
                    level[first] -= 1
                if move[0] != "empty":
                    target = first if move[0] == "fill" else move[2]
                    level[target] += 1
                    cells.append(cell(target, level[target]) + [water])
                steps.append((clock, {"set": cells, "tags": labels()}, 0))
                clock += pace
            steps.append((clock + 0.1, {"lines": [{"id": "flow", "remove": True}]}, 0))
            return steps, clock + 0.15

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Под полом — ровная земля, в ней две ямы; в большой с самого начала пять вёдер воды.
        dig = [[x, FLOOR + depth, air] for name, x in wells.items() for depth in range(sizes[name])]
        pool = [cell("А", bucket) + [water] for bucket in range(1, level["А"] + 1)]
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]}}, {"wait": 0.3},
                 {"setup": {"fill": [350, FLOOR + 1, 381, FLOOR + 8, dirt]}}, {"wait": 0.3},
                 {"setup": {"set": dig}}, {"wait": 0.3},
                 {"setup": {"set": pool, "tags": labels()}}, {"wait": 0.8}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        expect("старт", (5, 0))
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Задача: оставить в большой яме четыре ведра. Слова человека машине не годятся.
        S.say(tim, "t01", pause=0.3)
        S.say(tim, "t02", pause=0.3)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "задача", ack)               # кадр превью A — через 0,9 с: ямы и вода, листинга ещё нет
        tim.act([{"wait": 1.2}])
        S.say(tim, "k01", pause=0.3, mid=[(at_phrase(S, "k01", "Отлей немного", -0.1), listing(cls.PLAN), 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "язык", ack)
        S.say(tim, "n01", pause=0.3, mid=[(0.3, bar(0, error=1), 0)])
        S.say(tim, "k02", pause=0.3)
        # Словарь языка: сначала одно слово, на «слов мало» — все три; потом полоса проходит по ним.
        words_at = at_phrase(S, "n02", "Ей нужен язык", -0.1)
        all_at = max(words_at + 1.0, at_phrase(S, "n02", "слов мало", -0.1))
        sweep = max(all_at + 0.9, at_phrase(S, "n02", "ровно один смысл", -0.1))
        steps = [(words_at, listing(cls.WORDS[:1]), 0), (all_at, listing(cls.WORDS), 0), (sweep, bar(1), 0),
                 (sweep + 0.4, bar(2), 0), (sweep + 0.8, bar(3), 0), (sweep + 1.3, bar(0), 0)]
        S.say(tim, "n02", pause=0.3, mid=steps)

        # 2. Три слова языка — по строкам программы. Вёдра идут по словам реплики.
        key = "n03"
        steps = [(0.15, listing(program, nums=True), 0)]
        first, done = command(1, max(1.0, at_phrase(S, key, "«Перелей»", -0.1)),
                              times=[at_phrase(S, key, "лить из одной"), at_phrase(S, key, "пока первая"),
                                     at_phrase(S, key, "или вторая", 0.5)])
        S.say(tim, key, pause=0.3, mid=steps + first)
        expect("перелей", (2, 3))
        second, done = command(2, 0.15, pace=0.35)
        S.say(tim, "n04", pause=0.3, mid=second)
        expect("вылей", (2, 0))
        key = "n05"
        third, done = command(3, 0.2, pace=0.45)
        fill_at = max(done + 0.3, at_phrase(S, key, "«Наполни»", -0.1))
        fourth, done = command(4, fill_at, pace=0.3)
        ack = S.say(tim, key, pause=0.3, mid=third + fourth)
        frame_mark("наполни", ack, fill_at)      # отсюда крючок: «наполни» и последнее «перелей»
        expect("наполни", (5, 2))
        key = "n06"
        last, done = command(5, 0.3, times=[at_phrase(S, key, "в малую входит", 0.3)])
        four = {"glow": [{"id": "four", "cells": [cell("А", bucket) for bucket in range(1, level["А"] + 1)],
                          "t": 0.5, "to": 0.05, "sec": 0.3}]}
        four.update(bar(0))
        last.append((max(done + 0.4, at_phrase(S, key, "ровно четыре", -0.1)), four, 0))
        S.say(tim, key, pause=0.3, mid=last)
        expect("четыре ведра", (4, 3))
        if len(four["glow"][0]["cells"]) != 4:
            raise RuntimeError("в большой яме подсвечено не четыре ведра")
        S.say(tim, "k03", pause=0.3)

        # 3. Порядок слов строгий: переставленные слова машина не понимает. Вода при этом не меняется.
        ack = tim.act([{"setup": {"glow": False}, "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "порядок", ack)
        key = "n07"
        swap = {"code": [{"id": "p", "set": [[len(program), cls.WRONG]], "line": len(program)}]}
        S.say(tim, key, pause=0.3, mid=[(at_phrase(S, key, "Напишем", -0.1), swap, 0)])
        S.say(tim, "k04", pause=0.3, mid=[(0.2, bar(len(program), error=len(program)), 0)])
        expect("строгий порядок", (4, 3))
        # Листинг убран: кадр превью B — итог, в большой яме четыре ведра, через 0,6 с.
        ack = tim.act([{"setup": {"code": False}, "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "итог", ack)
        tim.act([{"wait": 1.2}])

        # 4. Живой пример: строгий язык у настоящего исполнителя игры — заводного котика. Перестройка (вырезано):
        # ямы засыпаны, подписи убраны, камера поднимается к полу; режиссёр ставит пульт с перепутанной лентой.
        # Окном такую ленту не набрать — «конец» окно ставит само, — она приходит готовой, как из файла мира
        # (docs/clockwork.md, «Не понимаю»). Ленту по правилам Тим набирает в окне сам.
        import robotics_episodes as ROB
        live = cls.LIVE
        pult_x, start = cls.PULT, cls.PULT + 1
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "перестройка", ack)
        holes = [[x, FLOOR + depth] for name, x in wells.items() for depth in range(sizes[name])]
        grass = EP.tile(tim, (min(wells.values()) - 1, FLOOR))
        # Ямы засыпаются в два приёма: сначала вода уходит, потом возвращается земля — блок, поставленный прямо
        # в воду, вытеснил бы её наверх.
        tim.act([{"setup": {"tags": [], "glow": False, "lines": [{"id": "flow", "remove": True}],
                            "set": [[x, y, air] for x, y in holes]}, "dur": 0}, {"wait": 0.3},
                 {"setup": {"set": [[x, y, grass if y == FLOOR else dirt] for x, y in holes]}}, {"wait": 0.3},
                 # Кусты у пульта рисуются поверх построек: в кадре их нет (мир не меняется).
                 {"setup": {"hide": {"plants": [pult_x - 3, start + 3]}}},
                 {"setup": {"teleport": [[TIM] + PD.stand(live["tim"]), [KIR] + PD.stand(live["kir"])]}},
                 {"wait": 0.3},
                 {"setup": {"build": [[pult_x, G, "Clockwork", 0]]}}, {"wait": 0.3},
                 {"setup": {"machine_set": [[pult_x, G, {"slow": True}]]}}, {"wait": 0.2},
                 {"setup": {"machine_set": [[pult_x, G, {"tape": cls.MIXED}]]}}, {"wait": 0.3}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, live["cam_y"]), zoom=cls.ZOOM, smooth=0)
        rows = PD.probe(tim, [start, G - 1, start + 2, G + 1])
        if any(int(tile) != air for row in rows[:2] for tile in row) or any(int(tile) == air for tile in rows[2]):
            raise RuntimeError(f"дорожка котика занята или без пола: {rows}")
        pult = ROB.Pult(S, tim, (pult_x, G), cls.CENTER, portrait)
        pult.near_x, pult.aside_x = pult_x - 1, pult_x - 2
        first = pult.state()
        S.note("котик: пульт", pult_x, "котик", first.get("cat"), "смотрит", first.get("face"), "лента",
               first.get("tape"))
        if first.get("cat") != [start, G] or int(first.get("face", 0)) != 1:
            raise RuntimeError(f"заводной котик стоит в {first.get('cat')} лицом {first.get('face')}")

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт секунды нужных слов и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def tape_board(words, **more):
            """Табло «лента словами» у верха кадра, по середине площадки."""
            width = 30
            left = cls.CENTER - len(words) * width / 32.0
            entry = {"id": "tape", "at": [left, live["tape_y"]], "cell": [width, 12], "title": "лента",
                     "cells": [words], "grow": 0.4}
            entry.update(more)
            return {"board": [{"id": "tape", "remove": True}, entry]}

        ack = tim.act([{"wait": 0.6}])
        S.mark(tim, "котик", ack)
        tim.act([{"wait": 0.5}])
        key = "n09"
        S.say(tim, key, pause=0.3, mid=[(at_phrase(S, key, "Ленту ему", -0.1), tape_board(cls.MIXED_WORDS), 0),
                                        (at_phrase(S, key, "перепутаны", -0.1),
                                         {"board": [{"id": "tape", "mark": [[0, 0]]}]}, 0)])

        # «Пуск» с перепутанной лентой: котик не трогается с места, над ним — ответ игры.
        refusal = {}

        def try_mixed():
            pult.press("run", 0.2)
            pult.window(False)
            refusal.update(pult.state())

        key = "t03"
        speak(key, [(max(0.3, at_phrase(S, key, "пробуем", -0.4)), lambda: pult.window(True, squeeze=True)),
                    (at_phrase(S, key, "Пуск", -0.1), try_mixed)], pause=0.0)
        tim.act([{"goto": [pult.aside_x, G], "max": 3}, {"face": 1}])
        cur = int(refusal.get("cur", 0))
        cur = cur if 0 <= cur < len(cls.MIXED_WORDS) else 0
        S.note("перепутанная лента: состояние", refusal.get("state"), "почему", refusal.get("why"), "клетка",
               refusal.get("cur"), "котик", refusal.get("cat"))
        if refusal.get("cat") != [start, G] or "конец" not in str(refusal.get("why", "")) or int(refusal.get("state", 1)) == 1:
            raise RuntimeError(f"перепутанную ленту котик должен был не понять: {refusal}")
        ack = tim.act([{"setup": {"board": [{"id": "tape", "mark": [[0, cur]], "ink": [[0, cur, "#D8483E"]]}]},
                        "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "не понимаю", ack)
        tim.act([{"wait": 1.3}])
        S.say(tim, "k05", pause=0.3)

        # Лента по правилам: Тим стирает прежнюю и набирает «повтори 2 · шаг» — «конец» окно ставит само.
        def launch():
            typed = pult.state()
            S.note("лента в окне", typed.get("tape"), "числа повторов", typed.get("reps"))
            if list(typed.get("reps") or []) != [2] or str(typed.get("tape", "")).count(",") != 2:
                S.note("ленту поставил режиссёр")
                tim.act([{"setup": {"machine_set": [[pult_x, G, {"tape": cls.RIGHT}]]}, "dur": 0}, {"wait": 0.2}])
            pult.press("run", 0.2)
            pult.window(False)
            tim.act([{"setup": tape_board(cls.RIGHT_WORDS), "dur": 0}])

        pult.window(True, squeeze=True)
        key = "t04"
        speak(key, [(max(0.1, at_phrase(S, key, "Набираю", -0.1)), lambda: pult.press("clear", 0.25)),
                    (at_phrase(S, key, "повтори", -0.15), lambda: pult.press("cmd:8", 0.2)),
                    (at_phrase(S, key, "шаг", -0.15), lambda: pult.press("cmd:1", 0.2)),
                    (at_phrase(S, key, "Пуск", -0.1), launch)], pause=0.0)
        tim.act([{"goto": [pult.aside_x, G], "max": 3}, {"face": 1}])
        shown = None
        for _turn in range(200):
            ack = tim.act([{"setup": {"mprobe": [pult_x, G, pult_x, G]}, "dur": 0}, {"wait": 0.1}])
            now = next((m for m in ack.get("mprobe") or [] if m.get("kind") == "Clockwork"), {})
            cur = int(now.get("cur", -1))
            if cur != shown and 0 <= cur < len(cls.RIGHT_WORDS):
                tim.act([{"setup": {"board": [{"id": "tape", "mark": [[0, cur]]}]}, "dur": 0}])
                shown = cur
            if int(now.get("state", 0)) != 1 and _turn > 4:
                break
        done = pult.state()
        S.note("лента по правилам: котик", done.get("cat"), "состояние", done.get("state"), "почему", done.get("why"))
        if done.get("cat") != [start + 2, G] or int(done.get("state", 0)) != 2:
            raise RuntimeError(f"лента по правилам выполнилась не так: {done}")
        tim.act([{"setup": {"board": [{"id": "tape", "mark": []}]}, "dur": 0}, {"wait": 0.8}])

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n08", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i24"] = I24


# ------------------------------------------------------------------ I36. ИЗ ЧЕГО СОСТОИТ ПРОГРАММА
class I36:
    """Из чего состоит программа на Паскале: она собирается по частям, как дом. Строка program — вывеска,
    раздел var — кладовая: на каждое имя режиссёр ставит сундук; между begin и end — работа. Потом программу
    запускают: полоса идёт по строкам, в сундуки «a» и «b» ложатся три и четыре яблока, в «s» — их сумма,
    на экране появляется ответ. Без точки с запятой программа не запускается: строка подчёркнута красным.
    Команды программы выполняет режиссёр шагами самой реплики; сколько яблок в сундуках, он после запуска
    читает из игры. Рисунок съёмки — листинг, экран и ярлыки."""

    SERIES = "informatics"
    TITLE = ("Из чего состоит программа?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ПРОГРАММА —", "КАК ДОМ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Широкий кадр: слева листинг и под ним котики — их облачка проходят ниже листинга; справа сундуки
    # переменных, над ними экран. Вертикальный кадр уже: листинг стоит ниже заголовка обложки Shorts
    # и правее облачков, экран — под ним; котики стоят ближе, сундуки — вплотную к ним.
    WIDE = {"kir": 359, "tim": 362, "chests": (367, 369, 371), "code": (356.3, 32.3), "screen": (367.0, 34.3)}
    TALL = {"kir": 360, "tim": 362, "chests": (365, 367, 369), "code": (364.05, 32.0), "screen": (364.9, 37.1)}
    NAMES = ("a", "b", "s")
    VALUES = (3, 4)                      # что кладут в «a» и «b»; в «s» ложится их сумма
    PROGRAM = ["program summa;", "var a, b, s: integer;", "begin", "  a := 3;", "  b := 4;", "  s := a + b;",
               "  writeln(s)", "end."]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, сегодня пишем настоящую программу — на языке Паскаль!"),
        "k01": ("k", "Настоящую? А с чего она начинается?"),
        "n01": ("n", "С вывески. Слово «program» и имя — сразу видно, что это за программа."),
        "n02": ("n", "Дальше — кладовая. После слова «var» перечисляют переменные, и для каждой в памяти ставят "
                     "сундук."),
        "k02": ("k", "Три имени — три сундука! А слово «integer»?"),
        "t02": ("t", "Это тип: в таких сундуках лежат целые числа."),
        "n03": ("n", "А между словами «begin» и «end» — сама работа: команды, одна за другой."),
        "n04": ("n", "Запускаем! В «a» кладём три, в «b» — четыре, в «s» — их сумму. И пишем ответ на экран."),
        "k03": ("k", "Семь! Она посчитала сама!"),
        "n05": ("n", "Команды разделяет точка с запятой. Сотрём одну."),
        "k04": ("k", "Ой! Без точки с запятой программа не запускается!"),
        "t03": ("t", "Ставим на место. И не забудь точку после «end» — это конец программы."),
        "n06": ("n", "Запомни. Программа на Паскале — это название, раздел переменных и команды между «begin» "
                     "и «end». Команды разделяет точка с запятой."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "С вывески. Слово «програм» и имя — сразу видно, что это за программа.",
        "n02": "Дальше — кладовая. После слова «вар» перечисляют переменные, и для каждой в памяти ставят сундук.",
        "k02": "Три имени — три сундука! А слово «интеджер»?",
        "n03": "А между словами «бегин» и «энд» — сама работа: команды, одна за другой.",
        "n04": "Запускаем! В «а» кладём три, в «бэ» — четыре, в «эс» — их сумму. И пишем ответ на экран.",
        "t03": "Ставим на место. И не забудь точку после «энд» — это конец программы.",
        "n06": "Запомни. Программа на Паскале — это название, раздел переменных и команды между «бегин» и «энд». "
               "Команды разделяет точка с запятой.",
    }
    CUT = [("старт", 0, "дом", 0, {"hold": 2.5}), ("дом", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Первая программа на Паскале"), ("дом", "Вывеска, кладовая и работа"),
                ("запуск", "Запускаем программу"), ("ошибка", "Точка с запятой"), ("вывод", "Что запомнить")]
    HOOK = ("запуск", 20, 135)           # программа идёт по строкам: в сундуках три, четыре и семь, на экране ответ
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("название", "badge:1", "PROGRAM — НАЗВАНИЕ", "", 0, (255, 255, 255)),
            ("раздел переменных", "badge:2", "VAR — ПЕРЕМЕННЫЕ", "", 0, (255, 255, 255)),
            ("команды между", "badge:3", "BEGIN-END — КОМАНДЫ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ПРОГРАММА —", "КАК ДОМ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ПРОГРАММА — КАК ДОМ!"],
        "hook_text_y": 0.03,
        "hook_say": "Вывеска, кладовая, работа — и программа считает сама!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПЕРВАЯ ПРОГРАММА!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, из чего состоит программа. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ПРОГРАММА", "ПОСЧИТАЛА САМА!"], "b": ["ТРИ ИМЕНИ —", "ТРИ СУНДУКА!"],
                   "sticker": "ПАСКАЛЬ", "sticker_a": (0.5, 0.5), "sticker_b": (0.5, 0.5),
                   "sticker_shorts": (0.5, 0.63)},
        # Превью режутся ниже листинга: A — программа выполнена, в сундуках три, четыре и семь;
        # B — раздел var: три пустых сундука с именами.
        "thumb_a_at": ("ответ", 0.5), "thumb_a_crop": (880, 454, 1.6),
        "thumb_b_at": ("сундуки", 0.5), "thumb_b_crop": (880, 454, 1.6),
        "yt_title": "Из чего состоит программа? Первая программа на Паскале | Мур-Глитч",
        "yt_alt": ["Программа — как дом: вывеска, кладовая и работа",
                   "Program, var, begin, end: как устроена программа на Паскале"],
        "yt_about": [
            "Тим и Кир в игре «Мур-Глитч» пишут первую настоящую программу — на языке Паскаль. Она устроена, "
            "как дом: строка program — вывеска с названием, раздел var — кладовая, где для каждой переменной "
            "готов сундук, а между словами begin и end идёт работа — команды, одна за другой. Котики запускают "
            "программу, и она сама считает сумму. А потом стирают одну точку с запятой — и программа "
            "перестаёт запускаться.",
            "Сундуки и яблоки в ролике настоящие. Программу игра не исполняет: команды выполняем мы, за кадром, "
            "строка за строкой. Листинг и экран мы нарисовали.",
        ],
        "yt_remember": ["программа на Паскале начинается с названия: слово program и имя;",
                        "в разделе var перечисляют переменные и их тип;",
                        "команды стоят между словами begin и end;",
                        "команды разделяет точка с запятой, а в конце программы ставят точку."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "первая программа", "структура программы", "program var begin end", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: перепиши программу из ролика на листок и поменяй числа — пусть в «a» лежит "
                   "десять, а в «b» — пять. Что появится на экране? А что изменится, если вместо плюса "
                   "поставить минус?",
        "yt_shorts": "Программа — как дом! Первая программа на Паскале",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        chests = dict(zip(cls.NAMES, spot["chests"]))
        apple = I["APPLE"]
        gold = "#FFD86E"
        values = {"a": cls.VALUES[0], "b": cls.VALUES[1], "s": sum(cls.VALUES)}
        scene = {"built": [], "held": {}}

        def labels():
            """Подписи: имя переменной под полом у каждого сундука; у сундука со значением — ярлык с числом."""
            tags = [{"at": [chests[name] + 0.5, 42.75], "text": name, "color": gold} for name in scene["built"]]
            tags += [{"at": [chests[name] + 0.5, G], "items": [apple], "count": count}
                     for name, count in scene["held"].items()]
            return tags

        def chest(name):
            """Шаг реплики: для переменной name в памяти ставят сундук."""
            scene["built"].append(name)
            return {"build": [[chests[name], G, "Chest"]], "tags": labels()}

        def assign(name, line):
            """Шаг реплики: полоса на строке line, в сундук name положено его значение."""
            scene["held"][name] = values[name]
            return {"code": [{"id": "p", "line": line}], "stock": [[chests[name], G, apple, values[name]]],
                    "tags": labels()}

        def emptied():
            """Шаг реплики: программа запускается заново — сундуки пусты, экран чист."""
            scene["held"] = {}
            return {"unstock": [[chests[name], G, apple, 0] for name in cls.NAMES], "tags": labels(),
                    "code": [{"id": "p", "line": 0, "screen": False}]}

        def found():
            """Сколько яблок в сундуках по игре."""
            xs = sorted(chests.values())
            seen = EP.machines(tim, [xs[0], G, xs[-1], G])
            return {name: int(((seen.get((x, G)) or {}).get("items") or {}).get(str(apple), 0))
                    for name, x in chests.items() if name in scene["built"]}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def run_steps(clock, pace):
            """Шаги реплики: программа идёт по строкам с секунды clock; на последней строке — ответ на экране."""
            steps = []
            for line, name in ((4, "a"), (5, "b"), (6, "s")):
                steps.append((clock, assign(name, line), 0))
                clock += pace
            steps.append((clock, bar(7, screen=[], type=str(values["s"])), 0))
            steps.append((clock + pace, bar(8), 0))
            steps.append((clock + pace + 0.6, bar(0), 0))
            return steps, clock + pace + 0.6

        EP.prepare(tim, kir)
        kir.act([{"goto": [spot["kir"], G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Программа собирается по частям: вывеска, кладовая, работа.
        S.say(tim, "t01", pause=0.3)
        S.say(tim, "k01", pause=0.3)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "дом", ack)
        code = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 21, "lines": cls.PROGRAM,
                "line": 0, "show": 1, "screen_cols": 17}
        if spot["screen"]:
            code["screen_at"] = list(spot["screen"])
        shown = at_phrase(S, "n01", "Слово", -0.2)
        steps = [(shown, {"code": [code]}, 0), (max(shown + 1.2, at_phrase(S, "n01", "и имя", -0.1)), bar(1), 0)]
        S.say(tim, "n01", pause=0.3, mid=steps)
        key = "n02"
        first = max(1.6, at_phrase(S, key, "перечисляют", -0.1))
        steps = [(0.1, bar(2, show=2), 0)]
        steps += [(first + 0.55 * index, chest(name), 0) for index, name in enumerate(cls.NAMES)]
        steps.append((first + 0.55 * len(cls.NAMES) + 0.6, bar(0), 0))
        S.say(tim, key, pause=0.3, mid=steps)
        empty = found()
        S.note("раздел var: сундуки по игре", empty)
        if empty != {name: 0 for name in cls.NAMES}:
            raise RuntimeError(f"сундуки переменных: {empty}, а должны стоять три пустых")
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "сундуки", ack)              # кадр превью B — через 0,5 с: три пустых сундука с именами
        tim.act([{"wait": 0.8}])
        S.say(tim, "k02", pause=0.3)
        S.say(tim, "t02", pause=0.3)
        key = "n03"
        opened = at_phrase(S, key, "между", -0.1)
        steps = [(opened + 0.25 * index, {"code": [{"id": "p", "show": 3 + index}]}, 0) for index in range(6)]
        clock = max(steps[-1][0] + 0.2, at_phrase(S, key, "«begin»"))
        steps.append((clock, bar(3), 0))
        clock = max(clock + 0.6, at_phrase(S, key, "«end»"))
        steps.append((clock, bar(8), 0))
        clock = max(clock + 0.8, at_phrase(S, key, "команды", -0.1))
        steps += [(clock + 0.4 * index, bar(4 + index), 0) for index in range(4)]
        steps.append((clock + 2.0, bar(0), 0))
        S.say(tim, key, pause=0.3, mid=steps)

        # 2. Запуск: полоса идёт по строкам, в сундуки ложатся значения, на экране — ответ.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "запуск", ack)
        key = "n04"
        steps, done = run_steps(max(0.8, at_phrase(S, key, "кладём три", -0.2)),
                                max(0.9, (S.dur[key] - at_phrase(S, key, "кладём три")) / 4.2))
        S.say(tim, key, pause=0.3, mid=steps)
        held = found()
        S.note("после запуска в сундуках", held)
        if held != values or held["s"] != 7:
            raise RuntimeError(f"после запуска в сундуках {held}, а в репликах три, четыре и семь")
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "ответ", ack)                # кадр превью A — через 0,5 с: три, четыре и семь, облачков нет
        tim.act([{"wait": 0.8}])
        S.say(tim, "k03", pause=0.3)

        # 3. Точка с запятой: без неё программа не запускается.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "ошибка", ack)
        key = "n05"
        erase = {"code": [{"id": "p", "set": [[5, "  b := 4"]], "line": 5}]}
        S.say(tim, key, pause=0.3, mid=[(at_phrase(S, key, "Сотрём", -0.1), erase, 0)])
        broken = emptied()
        broken["code"] = [{"id": "p", "line": 5, "error": 5, "screen": [], "type": "ошибка в строке 5"}]
        S.say(tim, "k04", pause=0.3, mid=[(0.2, broken, 0)])
        if any(found().values()):
            raise RuntimeError(f"программа с ошибкой не запускалась, а в сундуках {found()}")
        key = "t03"
        fixed = emptied()
        fixed["code"] = [{"id": "p", "set": [[5, "  b := 4;"]], "line": 0, "error": 0, "screen": False}]
        steps = [(at_phrase(S, key, "Ставим", 0.3), fixed, 0)]
        again, done = run_steps(steps[-1][0] + 0.7, 0.55)
        steps += again[:-1] + [(max(done, at_phrase(S, key, "точку после", 0.2)), bar(8), 0)]
        S.say(tim, key, pause=0.4, mid=steps)
        held = found()
        S.note("после исправления в сундуках", held)
        if held != values:
            raise RuntimeError(f"после исправления в сундуках {held}")

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i36"] = I36


# ------------------------------------------------------------------ I37. ТИПЫ ДАННЫХ
class I37:
    """Зачем числу тип: тип говорит, что можно положить в переменную и что с ней можно делать. В разделе var
    пять переменных пяти типов — и пять сундуков подряд: имя подписано под полом, над сундуком — пример
    значения. В сундуке типа integer лежат настоящие яблоки, пять штук; у остальных значение — подпись.
    Потом три ошибки: в целый сундук кладут два с половиной, число складывают со строкой, в сундук кладут
    слишком большое число. Строка подчёркнута красным, сундуки подсвечены, на экране ошибка, а в сундуке
    по-прежнему пять яблок — это режиссёр читает из игры. В сундук типа real два с половиной ложится без
    спора. Рисунок съёмки — листинг, экран, подписи и подсветка."""

    SERIES = "informatics"
    TITLE = ("Зачем числу тип?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("НЕ ТОТ", "СУНДУК!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Сундуки стоят вплотную, правее облачков; подписи значений над ними — в два яруса, чтобы не слипались.
    # В широком кадре листинг слева, котики под ним, экран — над сундуками. В вертикальном листинг стоит
    # ниже заголовка обложки Shorts и правее облачков, экран — под ним.
    WIDE = {"kir": 359, "tim": 361, "first": 366, "code": (356.3, 32.3), "screen": (366.0, 34.3)}
    TALL = {"kir": 360, "tim": 362, "first": 366, "code": (364.05, 32.0), "screen": (364.9, 37.1)}
    VARS = (("n", "integer", "5"), ("x", "real", "2.5"), ("c", "char", "'К'"), ("s", "string", "'Кир'"),
            ("f", "boolean", "true"))
    APPLES = 5                           # в сундуке «n» яблоки настоящие; столько же написано на ярлыке
    TESTS = ("  n := 2.5", "  n := n + s", "  n := 99999999999", "  x := 2.5")
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, у каждой переменной в Паскале есть тип. Он записан в разделе var."),
        "n01": ("n", "Тип говорит, что можно положить в сундук. В «integer» — только целые числа: пять яблок."),
        "n02": ("n", "В «real» — числа с дробной частью. В «char» — один знак. В «string» — целую строку. "
                     "А в «boolean» — только «да» или «нет»."),
        "k01": ("k", "Пять типов — пять разных сундуков! А если перепутать?"),
        "n03": ("n", "Попробуем положить в целый сундук два с половиной."),
        "k02": ("k", "Половинка яблока сюда не лезет! Ошибка!"),
        "n04": ("n", "А сложить число и строку? Пять плюс «Кир» — так нельзя, снова ошибка."),
        "t02": ("t", "И у типа есть границы: слишком большое число в сундук не войдёт."),
        "n05": ("n", "А вот в сундук «real» два с половиной ложится без спора."),
        "k03": ("k", "Каждому значению — свой сундук!"),
        "n06": ("n", "Запомни. Тип говорит, что лежит в переменной: целое число, дробное, знак, строка "
                     "или «да — нет». И что с ней можно делать."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "t01": "Кир, у каждой переменной в Паскале есть тип. Он записан в разделе вар.",
        "n01": "Тип говорит, что можно положить в сундук. В «интеджер» — только целые числа: пять яблок.",
        "n02": "В «реал» — числа с дробной частью. В «чар» — один знак. В «стринг» — целую строку. "
               "А в «булеан» — только «да» или «нет».",
        "n05": "А вот в сундук «реал» два с половиной ложится без спора.",
    }
    CUT = [("старт", 0, "типы", 0, {"hold": 2.5}), ("типы", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Пять типов — пять сундуков"), ("ошибки", "Не тот сундук: три ошибки"),
                ("вывод", "Что запомнить")]
    HOOK = ("половинка", -50, 135)       # два с половиной не лезет в целый сундук: ошибка
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("что лежит", "badge:5", "ТИП — ЧТО ЛЕЖИТ", "", 0, (255, 255, 255)),
            ("целое число", "badge:2.5", "ЧИСЛО, ЗНАК, СТРОКА", "", 0, (255, 255, 255)),
            ("можно делать", "bolt", "И ЧТО С НИМ ДЕЛАТЬ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["НЕ ТОТ", "СУНДУК!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["НЕ ТОТ СУНДУК!"],
        "hook_text_y": 0.03,
        "hook_say": "Половинка яблока сюда не лезет! Не тот сундук!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "КАЖДОМУ — СВОЙ СУНДУК!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, зачем переменной тип. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["НЕ ТОТ", "СУНДУК!"], "b": ["ПЯТЬ ТИПОВ —", "ПЯТЬ СУНДУКОВ!"],
                   "sticker": "ТИПЫ ДАННЫХ", "sticker_a": (0.5, 0.44), "sticker_b": (0.5, 0.44),
                   "sticker_shorts": (0.5, 0.63)},
        # Превью режутся ниже листинга: A — ошибка, сундук «n» красный; B — пять сундуков со значениями.
        "thumb_a_at": ("половинка", 0.6), "thumb_a_crop": (827, 472, 1.8),
        "thumb_b_at": ("пять", 0.5), "thumb_b_crop": (827, 472, 1.8),
        "yt_title": "Зачем числу тип? Типы данных в Паскале | Мур-Глитч",
        "yt_alt": ["Не тот сундук: что такое типы данных",
                   "Integer, real, char, string, boolean — пять типов и пять сундуков"],
        "yt_about": [
            "У каждой переменной в Паскале есть тип: он говорит, что в ней лежит и что с ней можно делать. "
            "Тим и Кир в игре «Мур-Глитч» ставят пять сундуков для пяти типов: целые числа, числа с дробной "
            "частью, один знак, строка и «да — нет». А потом путают сундуки: кладут в целый сундук два "
            "с половиной, складывают число со строкой и берут слишком большое число. Каждый раз программа "
            "отвечает ошибкой.",
            "Сундуки и яблоки в ролике настоящие. Программу игра не исполняет: листинг, экран с ошибками "
            "и подписи значений мы нарисовали. Границы целого типа зависят от версии Паскаля, поэтому "
            "число в ролике взято с запасом.",
        ],
        "yt_remember": ["тип говорит, что лежит в переменной;",
                        "integer — целые числа, real — числа с дробной частью;",
                        "char — один знак, string — строка, boolean — «да» или «нет»;",
                        "от типа зависит, что с переменной можно делать: не то значение — ошибка."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "типы данных", "integer real char string boolean", "переменная", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: подбери тип для каждого значения — твой возраст, рост в метрах, первая буква "
                   "имени, название любимой игры и ответ на вопрос «уроки сделаны?».",
        "yt_shorts": "Не тот сундук! Зачем переменной тип",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        chests = {name: spot["first"] + index for index, (name, _kind, _value) in enumerate(cls.VARS)}
        apple = I["APPLE"]
        gold = "#FFD86E"
        scene = {"built": []}
        program = [("var " if index == 0 else "    ") + f"{name}: {kind};"
                   for index, (name, kind, _value) in enumerate(cls.VARS)] + ["begin", cls.TESTS[0], "end."]
        test = len(program) - 1                       # номер строки с проверяемой командой

        def labels():
            """Подписи: имя переменной под полом; над сундуком — пример значения, в два яруса через один.
            У сундука «n» значение — ярлык с настоящими яблоками."""
            tags = []
            for index, (name, _kind, value) in enumerate(cls.VARS):
                if name not in scene["built"]:
                    continue
                x = chests[name] + 0.5
                tags.append({"at": [x, 42.75], "text": name, "color": gold})
                if index == 0:
                    tags.append({"at": [x, G], "items": [apple], "count": cls.APPLES})
                else:
                    tags.append({"at": [x, G - 0.2 - 0.7 * (index % 2)], "text": value})
            return tags

        def typed(index):
            """Шаг реплики: строка раздела var показана, полоса на ней; в кадре встаёт сундук со значением."""
            name = cls.VARS[index][0]
            scene["built"].append(name)
            return {"code": [{"id": "p", "show": index + 1, "line": index + 1}],
                    "build": [[chests[name], G, "Chest"]], "tags": labels()}

        def apples():
            """Сколько яблок в сундуке «n» по игре."""
            seen = EP.machines(tim, [chests["n"], G, chests["n"], G])
            return int(((seen.get((chests["n"], G)) or {}).get("items") or {}).get(str(apple), 0))

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def wrong(names, message):
            """Шаг реплики: команда не выполнена — строка подчёркнута, сундуки names красные, на экране ошибка."""
            step = bar(test, error=test, screen=[], type=message)
            step["glow"] = [{"id": name, "rect": [chests[name], G, chests[name], G], "t": 0.5, "to": 1.0, "sec": 0.3,
                             "pulse": True} for name in names]
            return step

        def attempt(number):
            """Шаг реплики: в программе новая проверяемая команда, прежняя ошибка убрана."""
            return {"code": [{"id": "p", "set": [[test, cls.TESTS[number]]], "line": test, "error": 0, "screen": False}],
                    "glow": False}

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        EP.prepare(tim, kir)
        kir.act([{"goto": [spot["kir"], G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Пять типов — пять сундуков: строка раздела var, сундук и пример значения.
        code = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 21, "lines": program,
                "line": 0, "show": 0, "screen_cols": 17}
        if spot["screen"]:
            code["screen_at"] = list(spot["screen"])
        S.say(tim, "t01", pause=0.3, mid=[(at_phrase(S, "t01", "Он записан", -0.2), {"code": [code]}, 0)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "типы", ack)
        first = at_phrase(S, "n01", "В «integer»", -0.1)
        fill = {"stock": [[chests["n"], G, apple, cls.APPLES]]}
        S.say(tim, "n01", pause=0.3, mid=[(first, typed(0), 0), (first + 0.15, fill, 0)])
        key = "n02"
        steps = [(at_phrase(S, key, phrase, -0.1), typed(index + 1), 0)
                 for index, phrase in enumerate(("В «real»", "В «char»", "В «string»", "А в «boolean»"))]
        steps.append((steps[-1][0] + 1.6, bar(0), 0))
        S.say(tim, key, pause=0.3, mid=steps)
        held = apples()
        S.note("пять сундуков; яблок в сундуке n по игре", held)
        if held != cls.APPLES or len(scene["built"]) != len(cls.VARS):
            raise RuntimeError(f"в сундуке n {held} яблок, сундуков {len(scene['built'])}")
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "пять", ack)                 # кадр превью B — через 0,5 с: пять сундуков со значениями
        tim.act([{"wait": 0.8}])
        S.say(tim, "k01", pause=0.3)

        # 2. Три ошибки: не то значение, не та операция, слишком большое число. В сундуке «n» всё те же яблоки.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "ошибки", ack)
        key = "n03"
        opened = {"code": [{"id": "p", "show": len(program), "line": test}]}
        fail_at = max(1.6, at_phrase(S, key, "два с половиной", 0.3))
        ack = S.say(tim, key, pause=0.3, mid=[(0.2, opened, 0), (fail_at, wrong(["n"], "нужно целое число"), 0)])
        frame_mark("половинка", ack, fail_at)    # отсюда крючок и кадр превью A: сундук «n» красный
        S.say(tim, "k02", pause=0.3)
        key = "n04"
        steps = [(0.2, attempt(1), 0),
                 (max(1.6, at_phrase(S, key, "так нельзя", -0.1)), wrong(["n", "s"], "число + строка?!"), 0)]
        S.say(tim, key, pause=0.3, mid=steps)
        key = "t02"
        steps = [(at_phrase(S, key, "слишком большое", -0.2), attempt(2), 0)]
        steps.append((steps[-1][0] + 1.3, wrong(["n"], "число велико"), 0))
        S.say(tim, key, pause=0.3, mid=steps)
        held = apples()
        S.note("после трёх ошибок яблок в сундуке n", held)
        if held != cls.APPLES:
            raise RuntimeError(f"после ошибок в сундуке n {held} яблок, а команды не выполнялись")
        key = "n05"
        done = bar(0, screen=[], type="готово")
        done["glow"] = [{"id": "x", "rect": [chests["x"], G, chests["x"], G], "t": 0.5, "to": 0.05, "sec": 0.3}]
        fits_at = max(1.4, at_phrase(S, key, "ложится", -0.1))
        S.say(tim, key, pause=0.3, mid=[(0.2, attempt(3), 0), (fits_at, done, 0)])
        S.say(tim, "k03", pause=0.4)

        # 3. Вывод.
        ack = tim.act([{"setup": {"glow": False}, "dur": 0}, {"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i37"] = I37


# ------------------------------------------------------------------ I38. ПРИСВАИВАНИЕ: СПРАВА СЧИТАЙ — СЛЕВА КЛАДИ
class I38:
    """Что делает знак «двоеточие и равно»: присваивание сначала вычисляет то, что справа, потом кладёт
    результат в переменную слева. Три сундука — «a», «b» и «s», листинг из трёх строк. Тим играет процессор:
    на третьей строке он встаёт между сундуками, «берёт копии» — в его облачке растёт расчёт «10 + 5 = 15»,
    — идёт к сундуку «s» и кладёт результат. Потом вопрос зрителю: что станет с «a» после «a := a + b»? Справа
    стоит старое значение, слева ложится новое. Яблоки в сундуки кладёт режиссёр, Тим ходит сам; что лежит
    в сундуках, режиссёр после каждой команды читает из игры. Рисунок съёмки — листинг, экран и подписи."""

    SERIES = "informatics"
    TITLE = ("Что делает знак «двоеточие и равно»?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("СПРАВА СЧИТАЙ —", "СЛЕВА КЛАДИ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    KIR_X, TIM_X = 360, 370              # Кир — слева, его облачко не достаёт до сундуков; Тим ждёт справа
    CHESTS = {"a": 365, "b": 367, "s": 369}
    BETWEEN = {"ab": 366, "bs": 368}     # где встаёт процессор: между сундуками, ярлыки он не закрывает
    # В вертикальном кадре листинг стоит ниже заголовка обложки Shorts; облачка проходят под ним.
    CODE_WIDE, CODE_TALL = (361.7, 32.3), (361.7, 32.0)
    PROGRAM = ["a := 10;", "b := 5;", "s := a + b;"]
    QUESTION = ["a := a + b;", "writeln(a);"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, сегодня я — процессор! Выполню присваивание по шагам."),
        "k01": ("k", "Двоеточие и равно… Это значит «положить»?"),
        "n01": ("n", "Да. Слева от знака — куда положить, справа — что. Первая строка: в «a» кладём десять. "
                     "Вторая: в «b» — пять."),
        "n02": ("n", "Третья строка. Сначала процессор считает то, что справа: берёт копию из «a», копию из «b» "
                     "и складывает."),
        "n03": ("n", "И только потом кладёт результат слева — в «s». Изменился один сундук."),
        "k02": ("k", "Пятнадцать! А в «a» и «b» ничего не пропало!"),
        "n04": ("n", "Проверь себя. Что станет с «a» после команды «a присвоить a плюс b»?"),
        "k03": ("k", "Справа: десять плюс пять — пятнадцать. Кладём в «a»!"),
        "n05": ("n", "Верно. Справа стояло старое значение, слева легло новое: в «a» теперь пятнадцать."),
        "n06": ("n", "Запомни. Присваивание сначала вычисляет то, что справа, а потом кладёт результат "
                     "в переменную слева. Меняется только она."),
    }
    TTS_TEXT = {   # имена переменных в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Да. Слева от знака — куда положить, справа — что. Первая строка: в «а» кладём десять. "
               "Вторая: в «бэ» — пять.",
        "n02": "Третья строка. Сначала процессор считает то, что справа: берёт копию из «а», копию из «бэ» "
               "и складывает.",
        "n03": "И только потом кладёт результат слева — в «эс». Изменился один сундук.",
        "k02": "Пятнадцать! А в «а» и «бэ» ничего не пропало!",
        "n04": "Проверь себя. Что станет с «а» после команды «а присвоить а плюс бэ»?",
        "k03": "Справа: десять плюс пять — пятнадцать. Кладём в «а»!",
        "n05": "Верно. Справа стояло старое значение, слева легло новое: в «а» теперь пятнадцать.",
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "k03": ["Кладём"],
        "n01": [("куда положить", "слева — куда положить", "k"), ("кладём десять", "в «a» — десять!", "k"),
                ("Вторая", "")],
        "n04": [("после команды", "что станет с «a»?", "k")],
    }
    CUT = [("старт", 0, "третья", 0, {"hold": 2.5}), ("третья", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Знак «двоеточие и равно»"), ("третья", "Справа считай — слева клади"),
                ("проверь", "Проверь себя"), ("вывод", "Что запомнить")]
    HOOK = ("кладёт", -80, 135)          # процессор несёт результат к сундуку «s» и кладёт пятнадцать
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("то, что справа", "badge:1", "СНАЧАЛА — СПРАВА", "", 0, (255, 255, 255)),
            ("кладёт результат", "badge:2", "ПОТОМ — СЛЕВА", "", 0, (255, 255, 255)),
            ("Меняется только", "badge::=", "МЕНЯЕТСЯ ОДНА", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["СПРАВА СЧИТАЙ —", "СЛЕВА КЛАДИ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["СПРАВА СЧИТАЙ — СЛЕВА КЛАДИ!"],
        "hook_text_y": 0.03,
        "hook_say": "Сначала посчитай — потом клади! Пятнадцать!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "СПРАВА СЧИТАЙ — СЛЕВА КЛАДИ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как работает присваивание. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["СПРАВА СЧИТАЙ —", "СЛЕВА КЛАДИ!"], "b": ["СТАРОЕ СПРАВА,", "НОВОЕ СЛЕВА!"],
                   "sticker": "a := a + b", "sticker_a": (0.5, 0.5), "sticker_b": (0.5, 0.5),
                   "sticker_shorts": (0.5, 0.56)},
        # Превью режутся ниже листинга: A — в «s» только что легло пятнадцать; B — после «a := a + b».
        "thumb_a_at": ("кладёт", 1.3), "thumb_a_crop": (765, 454, 1.6),
        "thumb_b_at": ("итог", 0.8), "thumb_b_crop": (765, 454, 1.6),
        "yt_title": "Что делает знак «двоеточие и равно»? Присваивание в Паскале | Мур-Глитч",
        "yt_alt": ["Справа считай — слева клади: как работает присваивание",
                   "Тим играет процессор: что происходит в команде a := a + b"],
        "yt_about": [
            "Знак «двоеточие и равно» в Паскале — это команда присваивания. Тим в игре «Мур-Глитч» играет "
            "процессор и выполняет её по шагам: сначала считает то, что стоит справа от знака, и только потом "
            "кладёт результат в переменную слева. Меняется при этом один сундук — остальные остаются как были. "
            "А в конце — вопрос на проверку: что станет с «a» после команды «a := a + b»?",
            "Сундуки и яблоки в ролике настоящие, Тим ходит между ними сам. Яблоки в сундуки кладём мы, "
            "за кадром; листинг и подпись расчёта мы нарисовали.",
        ],
        "yt_remember": ["знак := — это команда «положить», а не «равно»;",
                        "сначала вычисляется то, что справа от знака;",
                        "потом результат кладётся в переменную слева;",
                        "меняется только эта переменная, остальные остаются как были."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "присваивание", "оператор присваивания", "переменная", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: в «a» лежит два, в «b» — три. Выполни по шагам три команды: «a := a + b», "
                   "«b := a + b», «a := a + b». Что окажется в «a» и в «b»?",
        "yt_shorts": "Справа считай — слева клади! Как работает присваивание",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        chests = cls.CHESTS
        apple = I["APPLE"]
        gold = "#FFD86E"
        cx, cy = cls.CODE_TALL if portrait else cls.CODE_WIDE
        scene = {"held": {}}

        def show():
            """Прочитать сундуки и обновить кадр: имена под полом и ярлыки с числом яблок у сундуков, куда уже
            что-то клали."""
            xs = sorted(chests.values())
            found = EP.machines(tim, [xs[0], G, xs[-1], G])
            for name in scene["held"]:
                scene["held"][name] = int(((found.get((chests[name], G)) or {}).get("items") or {}).get(str(apple), 0))
            tags = [{"at": [x + 0.5, 42.75], "text": name, "color": gold} for name, x in chests.items()]
            tags += [{"at": [chests[name] + 0.5, G], "items": [apple], "count": count}
                     for name, count in scene["held"].items()]
            tim.act([{"setup": {"tags": tags}, "dur": 0}])
            return dict(scene["held"])

        def assign(name, count, line):
            """Команда присваивания: полоса на строке line, прежнее содержимое сундука убрано, новое положено."""
            x = chests[name]
            steps = [{"setup": {"code": [{"id": "p", "line": line}], "unstock": [[x, G, apple, 0]]}, "dur": 0},
                     {"wait": 0.05}, {"setup": {"stock": [[x, G, apple, count]]}, "dur": 0}, {"wait": 0.15}]
            tim.act(steps)
            scene["held"][name] = count
            show()
            if scene["held"][name] != count:
                raise RuntimeError(f"в сундуке «{name}» {scene['held'][name]} яблок, а по команде — {count}")

        def stand(x, face):
            """Процессор идёт в клетку x и поворачивается к сундуку."""
            tim.act([{"goto": [x, G], "max": 5}, {"face": face}, {"wait": 0.1}])

        def calc(text, face=None):
            """Расчёт в облачке процессора (без голоса); face — повернуться к сундуку, из которого берётся
            копия. Пустой текст убирает облачко."""
            steps = [{"face": face}, {"wait": 0.05}] if face is not None else []
            bubble = {"who": TIM, "text": text, "t": 8.0} if text else {"who": TIM, "text": " ", "t": 0.03}
            tim.act(steps + [{"setup": {"say": bubble}, "dur": 0}])

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт секунды нужных слов и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            for phrase, shift, action in steps:
                until(at_phrase(S, key, phrase, shift))
                action()
            until(S.dur[key] + pause)

        def listing(lines):
            return {"code": [{"id": "p", "at": [cx, cy], "lang": "pascal", "scale": 2, "cols": 11, "lines": lines,
                              "line": 0}]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]}}, {"wait": 0.3},
                 {"setup": {"build": [[x, G, "Chest"] for x in chests.values()]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        show()
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Первые две строки: слева — куда положить, справа — что.
        S.say(tim, "t01", pause=0.3, mid=[(at_phrase(S, "t01", "присваивание", -0.3), listing(cls.PROGRAM), 0)])
        S.say(tim, "k01", pause=0.3)
        def target(name, line):
            """«Куда положить»: полоса на строке, сундук слева от знака подсвечен."""
            where = {"id": "to", "rect": [chests[name], G, chests[name], G], "t": 0.5, "to": 0.1, "sec": 0.3}
            tim.act([{"setup": {"code": [{"id": "p", "line": line}], "glow": [where]}, "dur": 0}])

        def stored(name, count, line):
            calc("")
            tim.act([{"setup": {"glow": False}, "dur": 0}])
            assign(name, count, line)

        speak("n01", [("куда положить", -0.2, lambda: target("a", 1)), ("справа — что", 0.0, lambda: calc("10")),
                      ("Первая строка", 0.6, lambda: stored("a", 10, 1)),
                      ("Вторая", 0.0, lambda: (target("b", 2), calc("5"))),
                      ("в «b»", 0.2, lambda: stored("b", 5, 2))])
        if scene["held"] != {"a": 10, "b": 5}:
            raise RuntimeError(f"после двух строк в сундуках {scene['held']}, а в реплике десять и пять")

        # 2. Третья строка: процессор сначала считает то, что справа, потом кладёт результат слева.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "третья", ack)
        between, last = cls.BETWEEN["ab"], cls.BETWEEN["bs"]
        speak("n02", [("Третья строка", 0.0, lambda: tim.act([{"setup": {"code": [{"id": "p", "line": 3}]}, "dur": 0}])),
                      ("считает то, что справа", 0.0, lambda: stand(between, -1)),
                      ("берёт копию из «a»", 0.2, lambda: calc(str(scene["held"]["a"]), -1)),
                      ("копию из «b»", 0.2, lambda: calc(f"{scene['held']['a']} + {scene['held']['b']}", 1)),
                      ("складывает", 0.2, lambda: calc(f"{scene['held']['a']} + {scene['held']['b']} = "
                                                       f"{scene['held']['a'] + scene['held']['b']}"))])
        total = scene["held"]["a"] + scene["held"]["b"]

        def put():
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, "кладёт", ack)           # отсюда крючок и кадр превью A: в «s» ложится пятнадцать
            calc("")
            assign("s", total, 3)

        speak("n03", [("кладёт результат", -0.3, lambda: stand(last, 1)), ("в «s»", 0.1, put)], pause=0.6)
        S.note("после трёх строк в сундуках", dict(scene["held"]))
        if scene["held"] != {"a": 10, "b": 5, "s": 15}:
            raise RuntimeError(f"после трёх строк в сундуках {scene['held']}, а в репликах десять, пять и пятнадцать")
        S.say(tim, "k02", pause=0.3)

        # 3. Проверь себя: «a := a + b» — справа старое значение, слева новое.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверь", ack)
        question = {"code": [{"id": "p", "lines": cls.QUESTION, "line": 1}]}
        speak("n04", [("после команды", -0.2, lambda: tim.act([{"setup": question, "dur": 0}]))], pause=0.5)
        new = scene["held"]["a"] + scene["held"]["b"]
        speak("k03", [("Справа", 0.0, lambda: stand(between, -1)),
                      ("десять", 0.1, lambda: calc(str(scene["held"]["a"]), -1)),
                      ("плюс пять", 0.1, lambda: calc(f"{scene['held']['a']} + {scene['held']['b']}", 1)),
                      ("пятнадцать", 0.1, lambda: calc(f"{scene['held']['a']} + {scene['held']['b']} = {new}")),
                      ("Кладём", 0.2, lambda: (calc("", -1), assign("a", new, 1)))])
        S.note("после «a := a + b» в сундуках", dict(scene["held"]))
        if scene["held"] != {"a": 15, "b": 5, "s": 15}:
            raise RuntimeError(f"после «a := a + b» в сундуках {scene['held']}")
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "итог", ack)                 # кадр превью B — через 0,8 с: в «a» пятнадцать, облачка нет
        tim.act([{"wait": 0.9}])
        printed = {"code": [{"id": "p", "line": 2, "screen": [], "type": str(scene["held"]["a"])}]}
        speak("n05", [("Справа стояло", 0.2, lambda: stand(cls.TIM_X, -1)),
                      ("теперь пятнадцать", -0.3, lambda: tim.act([{"setup": printed, "dur": 0}]))], pause=0.4)

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i38"] = I38


# ------------------------------------------------------------------ I39. ВЫВОД: WRITE И WRITELN
class I39:
    """Как программа говорит с человеком: команды write и writeln. Программа считает забор и место для круглой
    клумбы радиусом три шага и четыре раза выводит ответ. С write два числа слипаются в одну строку; writeln
    разводит их по строкам; подписи в кавычках объясняют, где что; формат вывода обрезает длинный хвост.
    Экран стоит у пола, как монитор, — справа от котиков; программу после каждой правки запускают заново:
    полоса идёт по строкам, на экране печатается ответ. Числа на экран режиссёр берёт из расчёта по формулам
    программы. Рисунок съёмки — листинг и экран; в игре в этой серии ничего не меняется."""

    SERIES = "informatics"
    TITLE = ("Как программа говорит с человеком?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЦИФРЫ", "СЛИПЛИСЬ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Широкий кадр: листинг слева, котики под ним, экран — справа у пола, как монитор. Вертикальный: листинг
    # ниже заголовка обложки Shorts, экран — под ним, правее облачков.
    WIDE = {"kir": 359, "tim": 361, "code": (356.0, 32.3), "screen": (366.5, 40.3)}
    TALL = {"kir": 360.5, "tim": 362, "code": (361.0, 31.7), "screen": (364.9, 36.8)}
    RADIUS = 3
    HEAD = ["var r, c, s: real;", "begin", "  r := 3;", "  c := 2 * pi * r;", "  s := pi * r * r;"]
    OUTPUT = (("  write(c);", "  write(s)"),
              ("  writeln(c);", "  writeln(s)"),
              ("  writeln('забор: ', c);", "  writeln('место: ', s)"),
              ("  writeln('забор: ', c:5:2);", "  writeln('место: ', s:5:2)"))
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, у нас круглая клумба. Программа посчитает ей забор и место."),
        "n01": ("n", "Радиус клумбы — три шага. Программа считает длину забора и площадь, а команда «write» "
                     "пишет ответ на экран."),
        "k01": ("k", "Ой! Все цифры слиплись в одну строку!"),
        "n02": ("n", "«Write» пишет и остаётся в той же строке. А «writeln» после себя переходит на новую."),
        "k02": ("k", "Два числа… А какое из них забор?"),
        "n03": ("n", "Добавим подписи. Текст в кавычках программа выводит как есть."),
        "k03": ("k", "Теперь понятно! Только хвост у чисел длинный."),
        "n04": ("n", "Хвост обрезает формат вывода: после двоеточий — сколько места дать числу и сколько знаков "
                     "оставить после запятой."),
        "t02": ("t", "Девятнадцать шагов забора хватит! Вот это ответ по-человечески."),
        "n05": ("n", "Запомни. «Write» выводит на экран текст и числа, «writeln» ещё и переходит на новую строку. "
                     "С подписями ответ понятен человеку."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Радиус клумбы — три шага. Программа считает длину забора и площадь, а команда «райт» "
               "пишет ответ на экран.",
        "n02": "«Райт» пишет и остаётся в той же строке. А «райт лайн» после себя переходит на новую.",
        "n05": "Запомни. «Райт» выводит на экран текст и числа, «райт лайн» ещё и переходит на новую строку. "
               "С подписями ответ понятен человеку.",
    }
    CUT = [("старт", 0, "слиплись", 0, {"hold": 2.5}), ("слиплись", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Программа считает забор"), ("слиплись", "Write и writeln"),
                ("подписи", "Подписи и формат вывода"), ("вывод", "Что запомнить")]
    HOOK = ("слиплись", -80, 135)        # на экране два числа слиплись в одну строку
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("выводит на экран", "badge:>_", "WRITE — НА ЭКРАН", "", 0, (255, 255, 255)),
            ("новую строку", "badge:ln", "WRITELN — И СТРОКА", "", 0, (255, 255, 255)),
            ("С подписями", "bulb", "С ПОДПИСЬЮ ПОНЯТНО", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЦИФРЫ", "СЛИПЛИСЬ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ЦИФРЫ СЛИПЛИСЬ!"],
        "hook_text_y": 0.03,
        "hook_say": "Ой! Все цифры слиплись в одну строку!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ОТВЕТ ПО-ЧЕЛОВЕЧЕСКИ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как программа говорит с человеком. Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ЦИФРЫ", "СЛИПЛИСЬ!"], "b": ["ОТВЕТ", "ПО-ЧЕЛОВЕЧЕСКИ!"],
                   "sticker": "WRITELN", "sticker_a": (0.5, 0.46), "sticker_b": (0.5, 0.46),
                   "sticker_shorts": (0.5, 0.66)},
        # Превью — экран крупно: A — два числа слиплись в одну строку; B — ответ с подписями и форматом.
        "thumb_a_at": ("слиплись", 0.3), "thumb_a_crop": (880, 512, 1.9),
        "thumb_b_at": ("понятно", 0.5), "thumb_b_crop": (880, 512, 1.9),
        "yt_title": "Как программа говорит с человеком? Write и writeln | Мур-Глитч",
        "yt_alt": ["Цифры слиплись! Чем writeln отличается от write",
                   "Вывод на экран в Паскале: подписи и формат"],
        "yt_about": [
            "Программа посчитала забор и место для круглой клумбы — и вывела ответ на экран. Но цифры слиплись "
            "в одну строку! Тим и Кир в игре «Мур-Глитч» чинят вывод шаг за шагом: меняют write на writeln, "
            "добавляют подписи в кавычках и обрезают длинный хвост цифр форматом. Теперь ответ понятен человеку.",
            "В этой серии всё в кадре нарисовано: программу игра не исполняет, листинг и экран рисуем мы. "
            "Числа на экране посчитаны по формулам программы. Как выглядит число без формата, зависит "
            "от версии Паскаля — у нас хвост укорочен, чтобы строка поместилась на экран.",
        ],
        "yt_remember": ["write выводит на экран текст и числа и остаётся в той же строке;",
                        "writeln после вывода переходит на новую строку;",
                        "текст в кавычках выводится как есть — так делают подписи;",
                        "формат вывода обрезает лишние знаки после запятой."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "write writeln", "вывод данных", "формат вывода", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: что появится на экране после трёх команд — write('кот'), writeln('ик') "
                   "и write('мяу')? Нарисуй экран на листке.",
        "yt_shorts": "Цифры слиплись! Write и writeln",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        import math
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        fence, room = 2 * math.pi * cls.RADIUS, math.pi * cls.RADIUS ** 2
        long = (f"{fence:.5f}", f"{room:.5f}")        # число без формата: хвост укорочен до пяти знаков
        short = (f"{fence:.2f}", f"{room:.2f}")
        screens = (([], {"screen": [long[0]]}, {"screen": [long[0] + long[1]]}),
                   ([], {"screen": [], "type": long[0]}, {"type": long[1]}),
                   ([], {"screen": [], "type": "забор: " + long[0]}, {"type": "место: " + long[1]}),
                   ([], {"screen": [], "type": "забор: " + short[0]}, {"type": "место: " + short[1]}))
        first = len(cls.HEAD) + 1                     # номер строки с первой командой вывода

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def launch(clock, version, pace=0.32):
            """Шаги реплики: запуск программы с секунды clock — полоса идёт по строкам, на экране печатается
            ответ версии version. Возвращает шаги и секунды, когда выведены первое и второе число."""
            steps = [(clock, bar(3, screen=False), 0), (clock + pace, bar(4), 0), (clock + 2 * pace, bar(5), 0)]
            one, two = clock + 3 * pace, clock + 3 * pace + 0.9
            steps += [(one, bar(first, **screens[version][1]), 0), (two, bar(first + 1, **screens[version][2]), 0),
                      (two + 0.9, bar(0), 0)]
            return steps, one, two

        def rewrite(version):
            """Шаг реплики: две строки вывода заменены на строки версии version, экран очищен."""
            lines = cls.OUTPUT[version]
            return {"code": [{"id": "p", "set": [[first, lines[0]], [first + 1, lines[1]]], "line": first,
                              "screen": False}]}

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        if (short[0], short[1]) != ("18.85", "28.27"):
            raise RuntimeError(f"забор {short[0]}, место {short[1]}: в реплике Тима — девятнадцать шагов")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Программа считает забор и место; write выводит оба числа в одну строку — они слипаются.
        code = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 28,
                "lines": cls.HEAD + list(cls.OUTPUT[0]) + ["end."], "line": 0, "screen_cols": 18,
                "screen_at": list(spot["screen"])}
        S.say(tim, "t01", pause=0.3, mid=[(at_phrase(S, "t01", "Программа", -0.2), {"code": [code]}, 0)])
        key = "n01"
        steps = [(0.4, bar(3), 0), (at_phrase(S, key, "длину забора", -0.1), bar(4), 0),
                 (at_phrase(S, key, "площадь", -0.1), bar(5), 0)]
        one = max(steps[-1][0] + 0.7, at_phrase(S, key, "«write»", 0.1))
        two = one + 1.0
        steps += [(one, bar(first, **screens[0][1]), 0), (two, bar(first + 1, **screens[0][2]), 0),
                  (two + 0.8, bar(0), 0)]
        ack = S.say(tim, key, pause=0.3, mid=steps)
        frame_mark("слиплись", ack, two)         # отсюда крючок и кадр превью A: числа слиплись в одну строку
        S.say(tim, "k01", pause=0.3)

        # 2. Writeln разводит числа по строкам.
        key = "n02"
        steps = [(max(1.2, at_phrase(S, key, "«writeln»", -0.2)), rewrite(1), 0)]
        again, one, two = launch(steps[-1][0] + 1.0, 1)
        S.say(tim, key, pause=0.3, mid=steps + again)
        S.say(tim, "k02", pause=0.3)

        # 3. Подписи и формат вывода.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "подписи", ack)
        key = "n03"
        steps = [(0.3, rewrite(2), 0)]
        again, one, two = launch(max(1.4, at_phrase(S, key, "Текст в кавычках", -0.1)), 2)
        S.say(tim, key, pause=0.3, mid=steps + again)
        S.say(tim, "k03", pause=0.3)
        key = "n04"
        steps = [(0.3, rewrite(3), 0)]
        again, one, two = launch(max(1.6, at_phrase(S, key, "сколько места", -0.1)), 3)
        ack = S.say(tim, key, pause=0.3, mid=steps + again)
        frame_mark("понятно", ack, two + 0.9)    # кадр превью B — через 0,5 с: ответ с подписями и форматом
        tim.act([{"wait": 0.7}])
        S.say(tim, "t02", pause=0.4)

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i39"] = I39


# ------------------------------------------------------------------ I40. ВВОД: READLN И ПОДСКАЗКА
class I40:
    """Как программа задаёт вопросы: команда readln. Программа считает забор для круглой клумбы, но радиус
    теперь спрашивает: строка «r := 3» меняется на readln. Кир идёт к экрану и запускает программу — на экране
    мигает курсор, программа ждёт, а Кир думает, что она сломалась. Он вводит два: число ложится в ячейку «r»
    на табло памяти, программа считает и выводит ответ. Со второго запуска вводят десять — те же строки дают
    другой ответ. Потом перед вводом появляется подсказка «радиус:», и понятно, чего программа ждёт. Экран
    стоит у пола, как монитор; Кир идёт к нему сам. Ввод и вывод печатает режиссёр, числа берёт из расчёта
    по формуле программы и после каждого запуска сверяет экран и табло. Рисунок съёмки — листинг, экран
    и табло памяти."""

    SERIES = "informatics"
    TITLE = ("Как программа задаёт вопросы?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ПРОГРАММА", "ЖДЁТ ОТВЕТА!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Экран стоит у пола справа, как монитор; desk — клетка перед ним, куда Кир подходит вводить числа.
    # Листинг — слева вверху, в вертикальном кадре — ниже заголовка обложки Shorts. Табло памяти в широком
    # кадре стоит справа от листинга, в вертикальном — над экраном, правее облачков.
    WIDE = {"tim": 359, "kir": 361, "desk": 365, "code": (356.0, 32.3), "screen": (366.5, 40.3), "cols": 18,
            "memory": (367.2, 34.2)}
    TALL = {"tim": 360.5, "kir": 362, "desk": 364, "code": (361.0, 32.0), "screen": (365.6, 40.3), "cols": 13,
            "memory": (368.3, 38.6)}
    INPUTS = (2, 10, 3)
    FIXED = "  r := 3;"                  # так радиус был записан раньше — прямо в тексте программы
    PROGRAM = ["var r, c: real;", "begin", "  readln(r);", "  c := 2 * pi * r;", "  writeln('забор: ', c:5:2)", "end."]
    PROMPT = "радиус: "
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, новая клумба — и радиус другой. Неужели переписывать программу?"),
        "n01": ("n", "Не нужно. Пусть программа сама спросит радиус — командой «readln»."),
        "k01": ("k", "Запускаю… Она молчит! Сломалась?"),
        "t02": ("t", "Она тебя ждёт! Видишь, курсор мигает? Введи радиус."),
        "n02": ("n", "«Readln» ждёт, пока человек введёт число, и кладёт его в переменную. Дальше программа "
                     "считает и выводит ответ."),
        "k02": ("k", "Ответила! А если клумба будет большая?"),
        "n03": ("n", "Запускаем снова и вводим десять. Текст программы тот же, а ответ другой."),
        "k03": ("k", "Одна программа — для любых клумб! А как гость поймёт, чего она ждёт?"),
        "n04": ("n", "Для этого перед вводом выводят подсказку."),
        "n05": ("n", "Теперь программа сама говорит, чего ждёт. Вводим три — и получаем ответ."),
        "t03": ("t", "Вот теперь она и спрашивает, и отвечает!"),
        "n06": ("n", "Запомни. «Readln» ждёт, пока человек введёт значение, и кладёт его в переменную. "
                     "А подсказка перед вводом объясняет, чего ждёт программа."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Не нужно. Пусть программа сама спросит радиус — командой «рид лайн».",
        "n02": "«Рид лайн» ждёт, пока человек введёт число, и кладёт его в переменную. Дальше программа "
               "считает и выводит ответ.",
        "n06": "Запомни. «Рид лайн» ждёт, пока человек введёт значение, и кладёт его в переменную. "
               "А подсказка перед вводом объясняет, чего ждёт программа.",
    }
    CUT = [("старт", 0, "ждёт", 0, {"hold": 2.5}), ("ждёт", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Новая клумба — та же программа?"), ("ждёт", "Программа ждёт ответа"),
                ("снова", "Те же строки — другие числа"), ("подсказка", "Подсказка перед вводом"),
                ("вывод", "Что запомнить")]
    HOOK = ("запуск2", 2, 150)           # второй запуск: экран пуст, курсор мигает, Кир вводит десять — и ответ
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("ждёт, пока", "badge:_", "READLN ЖДЁТ ВВОДА", "", 0, (255, 255, 255)),
            ("кладёт его", "badge:r", "КЛАДЁТ В ПЕРЕМЕННУЮ", "", 0, (255, 255, 255)),
            ("объясняет", "ask", "ПОДСКАЗКА ОБЪЯСНЯЕТ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ПРОГРАММА", "ЖДЁТ ОТВЕТА!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ПРОГРАММА ЖДЁТ ОТВЕТА!"],
        "hook_text_y": 0.03,
        "hook_say": "Она молчит! А, это она меня ждёт!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "СПРАШИВАЕТ И ОТВЕЧАЕТ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как программа задаёт вопросы. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ПРОГРАММА", "ЖДЁТ ОТВЕТА!"], "b": ["ОДНА ПРОГРАММА —", "ЛЮБЫЕ ЧИСЛА!"],
                   "sticker": "READLN", "sticker_a": (0.5, 0.52), "sticker_b": (0.5, 0.52),
                   "sticker_shorts": (0.33, 0.62)},
        # Превью — экран крупно, ниже листинга: A — подсказка напечатана, курсор ждёт ввода; B — второй
        # запуск, введено десять. Кир стоит у экрана: кадр взят так, чтобы он и его ник целиком ушли
        # за котика-наклейку.
        "thumb_a_at": ("ждёт3", 0.5), "thumb_a_crop": (909, 475, 1.9),
        "thumb_b_at": ("десять", 1.2), "thumb_b_crop": (909, 475, 1.9),
        "yt_title": "Как программа задаёт вопросы? Команда readln | Мур-Глитч",
        "yt_alt": ["Программа ждёт ответа: как работает readln",
                   "Одна программа — любые числа: ввод с клавиатуры в Паскале"],
        "yt_about": [
            "Программа считает забор для круглой клумбы, но радиус теперь спрашивает у человека. Кир запускает "
            "её — а она молчит: на экране мигает курсор. Тим объясняет: программа ждёт ввода. Котики в игре "
            "«Мур-Глитч» вводят разные числа и получают разные ответы — текст программы при этом тот же. "
            "А чтобы было понятно, чего программа ждёт, перед вводом ставят подсказку.",
            "К экрану Кир подходит сам. Программу игра не исполняет: листинг, экран и табло памяти рисуем мы, "
            "ввод и ответ печатаем тоже мы. Числа на экране посчитаны по формуле программы.",
        ],
        "yt_remember": ["readln ждёт, пока человек введёт значение;",
                        "введённое значение ложится в переменную;",
                        "одна программа годится для любых чисел;",
                        "подсказка перед вводом объясняет, чего ждёт программа."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "readln", "ввод данных", "ввод с клавиатуры", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: придумай программу-собеседника из трёх строк. Что она спросит, что ты "
                   "введёшь и что она ответит? Запиши подсказку, ввод и вывод так, как они появятся на экране.",
        "yt_shorts": "Программа молчит? Она ждёт ответа! Команда readln",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        import math
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        scene = {"read": 3, "prompt": ""}             # номер строки с readln и подсказка, уже напечатанная на экране

        def answer(radius):
            return f"{2 * math.pi * radius:.2f}"

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def cell(row, text):
            """Ячейка табло памяти: строка 0 — «r», строка 1 — «c»."""
            return {"board": [{"id": "m", "set": [[row, 0, text]]}]}

        def launch(clock, memory=None):
            """Шаги реплики: запуск с секунды clock — экран и память чистые, полоса идёт к readln; если есть
            подсказка, сначала печатается она. memory — своя команда для табло (первый запуск его ставит).
            Возвращает шаги и секунду, с которой мигает курсор."""
            read = scene["read"]
            clean = memory or {"board": [{"id": "m", "set": [[0, 0, ""], [1, 0, ""]]}]}
            reset = dict(bar(1, screen=[], cursor=False), **clean)
            if scene["prompt"]:
                return [(clock, reset, 0), (clock + 0.3, bar(read - 1, type=scene["prompt"]), 0),
                        (clock + 0.9, bar(read, cursor=True), 0)], clock + 0.9
            return [(clock, reset, 0), (clock + 0.3, bar(read, cursor=True), 0)], clock + 0.3

        def entered(radius, typed, stored, counted, printed):
            """Шаги реплики: Кир вводит radius (над ним — число, на экране оно другим цветом), число ложится
            в ячейку «r», программа считает «c» и выводит ответ. Аргументы — секунды каждого шага."""
            read, text = scene["read"], str(radius)
            key = dict(bar(read, input=text, cursor=False), say={"who": KIR, "text": text, "t": 1.0})
            return [(typed, key, 0), (stored, cell(0, text), 0),
                    (counted, dict(bar(read + 1), **cell(1, answer(radius))), 0),
                    (printed, bar(read + 2, type="забор: " + answer(radius)), 0), (printed + 1.0, bar(0), 0)]

        def expect(name, radius):
            """Сверка с кадром: на экране — ввод и ответ по формуле программы, на табло — «r» и «c»."""
            ack = tim.act([{"wait": 0.05}])
            film = (ack.get("status") or {}).get("film") or {}
            lines = ((film.get("codes") or {}).get("p") or {}).get("screen")
            cells = ((film.get("boards") or {}).get("m") or {}).get("cells")
            S.note(f"{name}: экран", lines, "память", cells)
            if lines != [scene["prompt"] + str(radius), "забор: " + answer(radius)]:
                raise RuntimeError(f"{name}: на экране {lines}")
            if cells != [[str(radius)], [answer(radius)]]:
                raise RuntimeError(f"{name}: на табло памяти {cells}")

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги (ходьба Кира)."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            for second, action in steps:
                until(second)
                action()
            until(S.dur[key] + pause)

        first, second, third = cls.INPUTS
        if (answer(first), answer(second), answer(third)) != ("12.57", "62.83", "18.85"):
            raise RuntimeError("ответы программы не те, что в описании серии")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Число в тексте программы меняют на readln. Кир идёт к экрану, запускает — программа ждёт.
        fixed = cls.PROGRAM[:2] + [cls.FIXED] + cls.PROGRAM[3:]
        code = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 28, "lines": fixed,
                "line": 0, "screen_cols": spot["cols"], "screen_at": list(spot["screen"])}
        S.say(tim, "t01", pause=0.3, mid=[(at_phrase(S, "t01", "переписывать", -0.3), {"code": [code]}, 0)])
        asks = {"code": [{"id": "p", "set": [[3, cls.PROGRAM[2]]]}]}
        S.say(tim, "n01", pause=0.3, mid=[(at_phrase(S, "n01", "сама спросит", 0.0), bar(3), 0),
                                          (at_phrase(S, "n01", "«readln»", -0.1), asks, 0),
                                          (S.dur["n01"] + 0.1, bar(0), 0)])
        board = {"board": [{"id": "m", "at": list(spot["memory"]), "cell": [34, 12], "title": "память",
                            "side": ["r", "c"], "cells": [[""], [""]], "tone": "screen"}]}

        def start():
            """Кир подходит к экрану и запускает программу: полоса встаёт на readln, курсор мигает."""
            kir.soft([{"goto": [spot["desk"], G], "max": 6}, {"face": 1}])
            steps, waits = launch(0.0, board)
            acts = []
            clock = 0.0
            for at, setup, _dur in steps:
                if at > clock:
                    acts.append({"wait": at - clock})
                    clock = at
                acts.append({"setup": setup, "dur": 0})
            ack = tim.act(acts + [{"wait": 0.05}])
            frame_mark("ждёт", ack, waits)       # программа запущена и ждёт ввода

        speak("k01", [(0.0, start), (at_phrase(S, "k01", "Сломалась", 0.2), lambda: kir.soft([{"face": -1}]))])
        speak("t02", [(at_phrase(S, "t02", "Введи", 0.0), lambda: kir.soft([{"face": 1}]))])
        key = "n02"
        typed = at_phrase(S, key, "введёт число", 0.2)
        stored = max(typed + 0.6, at_phrase(S, key, "кладёт", 0.1))
        counted = max(stored + 0.5, at_phrase(S, key, "считает", 0.0))
        printed = max(counted + 0.5, at_phrase(S, key, "выводит", 0.0))
        ack = S.say(tim, key, pause=0.3, mid=entered(first, typed, stored, counted, printed))
        frame_mark("ввод", ack, typed)
        expect("первый ввод", first)
        S.say(tim, "k02", pause=0.6)

        # 2. Тот же текст программы — другое число и другой ответ.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "снова", ack)
        key = "n03"
        steps, waits = launch(0.6)
        typed = max(waits + 1.0, at_phrase(S, key, "вводим десять", 0.3))
        ack = S.say(tim, key, pause=0.3, mid=steps + entered(second, typed, typed + 0.6, typed + 1.1, typed + 1.6))
        frame_mark("запуск2", ack, 0.6)          # отсюда крючок: пустой экран, курсор, ввод — и ответ
        frame_mark("десять", ack, typed + 1.6)   # кадр превью B — через 1,2 с: введено десять, ответ на экране
        expect("второй ввод", second)
        S.say(tim, "k03", pause=0.3)

        # 3. Подсказка перед вводом: понятно, чего программа ждёт.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "подсказка", ack)
        prompted = cls.PROGRAM[:2] + [""] + cls.PROGRAM[2:]
        hint = {"code": [{"id": "p", "lines": prompted, "set": [[3, f"  write('{cls.PROMPT}');"]], "line": 0}]}
        S.say(tim, "n04", pause=0.3, mid=[(at_phrase(S, "n04", "подсказку", -0.4), hint, 0)])
        scene["read"], scene["prompt"] = 4, cls.PROMPT
        key = "n05"
        steps, waits = launch(0.2)
        typed = max(waits + 1.4, at_phrase(S, key, "Вводим три", 0.3))
        ack = S.say(tim, key, pause=0.3, mid=steps + entered(third, typed, typed + 0.6, typed + 1.1, typed + 1.6))
        frame_mark("ждёт3", ack, waits)          # кадр превью A — через 0,5 с: подсказка и курсор
        frame_mark("спросила", ack, typed + 1.6)
        expect("ввод с подсказкой", third)
        tim.act([{"wait": 0.4}])
        S.say(tim, "t03", pause=0.4, mid=[(at_phrase(S, "t03", "спрашивает", -0.1), bar(scene["read"] - 1), 0),
                                          (at_phrase(S, "t03", "отвечает", -0.1), bar(scene["read"] + 2), 0),
                                          (S.dur["t03"] + 0.2, bar(0), 0)])

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i40"] = I40


# ------------------------------------------------------------------ I41. ГОТОВЫЕ ФУНКЦИИ
class I41:
    """Что язык умеет считать сам: готовые функции. Кир прыгнул на два и семь десятых метра и стоит на линейке
    под полом — между отметками «2» и «3». Round округляет до ближайшего целого: Кир шагает к тройке. Int
    отбрасывает дробный хвост: Кир идёт к двойке. Frac оставляет один хвост: отрезок от двойки до флажка «2.7».
    Потом квадрат и корень: sqr складывает из снежных блоков квадрат четыре на четыре, sqrt находит его сторону.
    И random: шесть клеток с номерами, загорается случайная, Кир бежит к ней. Значения переменных показывает
    табло памяти под листингом. Кир ходит сам; блоки ставит режиссёр и считает их по карте тайлов; случайные
    числа выбраны заранее. Рисунок съёмки — листинг, табло, подписи отметок и подсветка клеток."""

    SERIES = "informatics"
    TITLE = ("Что язык умеет считать сам?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ТРИ СПОСОБА", "ОТРЕЗАТЬ ХВОСТ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Листинг — слева вверху, табло памяти — полоской под ним: всё выше облачков. two — клетка отметки «2»
    # (метр на линейке — четыре клетки), rest — где Кир ждёт, пока строят квадрат, square — левый столбец
    # квадрата (правее стоит куст: он рисуется поверх блоков), dice — клетка с номером один.
    WIDE = {"tim": 359, "code": (356.0, 32.3), "memory": (356.1, 36.3), "two": 363, "rest": 361, "square": 365,
            "dice": 363}
    TALL = {"tim": 360.5, "code": (360.6, 32.0), "memory": (360.7, 36.0), "two": 362, "rest": 362, "square": 365,
            "dice": 363}
    MARKS = (2, 3, 4)                    # целые отметки линейки
    JUMP = 2.7                           # длина прыжка, метров
    METRE = 4                            # клеток в метре на линейке
    SIDE = 4                             # сторона квадрата, блоков
    ROLLS = (4, 1, 5)                    # «случайные» числа выбраны заранее: оба дубля одинаковые
    TAIL = ["x := 2.7;", "a := round(x);", "b := int(x);", "c := frac(x);"]
    POWER = ["s := sqr(4);", "a := sqrt(s);"]
    CHANCE = ["k := random(6) + 1;"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир прыгнул на два и семь десятых метра. Что записать — два или три?"),
        "k01": ("k", "Пиши три! Почти три же!"),
        "n01": ("n", "Смотря как спросить. В Паскале есть готовые функции — они считают сами."),
        "n02": ("n", "Функция «round» округляет до ближайшего целого. До тройки ближе — получается три."),
        "n03": ("n", "«Int» отбрасывает дробный хвост. Целых метров только два."),
        "n04": ("n", "А «frac» оставляет один хвост: ноль целых семь десятых."),
        "k02": ("k", "Одно число — три ответа! Мне нравится «round»."),
        "n05": ("n", "Есть и другие. «Sqr» возводит в квадрат: четыре на четыре — шестнадцать блоков."),
        "n06": ("n", "«Sqrt» идёт обратно — извлекает корень: у квадрата из шестнадцати блоков сторона четыре."),
        "t02": ("t", "Туда и обратно: из четырёх — шестнадцать, из шестнадцати — четыре!"),
        "n07": ("n", "А «random» выдаёт случайное число."),
        "k03": ("k", "Как кубик?"),
        "n08": ("n", "Да. Здесь — от одного до шести. Бросаем!"),
        "k04": ("k", "Четыре! Теперь один! Пять! Не угадаешь!"),
        "n09": ("n", "Запомни: в языке есть готовые функции. Одни разбирают дробное число, другие считают "
                     "квадрат и корень, а третьи выдают случайное число."),
    }
    TTS_TEXT = {   # имена функций в кадре стоят латиницей, а голос читает их по-русски
        "n02": "Функция «раунд» округляет до ближайшего целого. До тройки ближе — получается три.",
        "n03": "«Инт» отбрасывает дробный хвост. Целых метров только два.",
        "n04": "А «фрак» оставляет один хвост: ноль целых семь десятых.",
        "k02": "Одно число — три ответа! Мне нравится «раунд».",
        "n05": "Есть и другие. «Эс кью эр» возводит в квадрат: четыре на четыре — шестнадцать блоков.",
        "n06": "«Эс кью эр тэ» идёт обратно — извлекает корень: у квадрата из шестнадцати блоков сторона четыре.",
        "n07": "А «рандом» выдаёт случайное число.",
    }
    BEATS = {      # под длинной репликой кадр не стоит: реплики котиков идут по частям, а под рассказом —
        # заметки котиков: (слова реплики или секунда, текст облачка[, кто — "k", по умолчанию Тим])
        "t02": ["из шестнадцати"],
        "n08": [(0.8, "случайное — от 1 до 6!")],
    }
    CUT = [("старт", 0, "функции", 0, {"hold": 2.5}), ("функции", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Два или три?"), ("функции", "Round, int и frac"), ("квадрат", "Квадрат и корень"),
                ("случай", "Случайное число"), ("вывод", "Что запомнить")]
    HOOK = ("целая", -50, 150)           # на табло уже три; Кир идёт от тройки к двойке — и в памяти два
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n09", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Одни", "badge:2.7", "ROUND, INT, FRAC", "", 0, (255, 255, 255)),
            ("другие", "badge:16", "SQR И SQRT", "", 0, (255, 255, 255)),
            ("а третьи", "ask", "RANDOM — СЛУЧАЙ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ТРИ СПОСОБА", "ОТРЕЗАТЬ ХВОСТ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ТРИ СПОСОБА ОТРЕЗАТЬ ХВОСТ!"],
        "hook_text_y": 0.03,
        "hook_say": "Два и семь десятых — это два или три?",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ФУНКЦИИ СЧИТАЮТ САМИ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, какие функции уже есть в языке. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ТРИ СПОСОБА", "ОТРЕЗАТЬ ХВОСТ!"], "b": ["2,7 — ЭТО", "ДВА ИЛИ ТРИ?"],
                   "sticker": "ROUND, INT, FRAC", "sticker_a": (0.6, 0.6), "sticker_b": (0.4, 0.6),
                   "sticker_shorts": (0.5, 0.6)},
        # Превью — линейка под полом крупно, ниже табло памяти: A — отрезок «0.7» от двойки до флажка,
        # Кир стоит на двойке; B — Кир шагнул к тройке. Наклейка — сбоку от Кира.
        "thumb_a_at": ("хвост", 4.3), "thumb_a_crop": (640, 512, 1.9),
        "thumb_b_at": ("округлил", 1.5), "thumb_b_crop": (640, 512, 1.9),
        "yt_title": "Что язык умеет считать сам? Round, int, frac, sqr, sqrt и random | Мур-Глитч",
        "yt_alt": ["Два и семь десятых — это два или три? Готовые функции Паскаля",
                   "Три способа отрезать хвост: round, int и frac"],
        "yt_about": [
            "Кир прыгнул на два и семь десятых метра. Что записать — два или три? Смотря какую функцию "
            "спросить. Round округляет до ближайшего целого, int отбрасывает дробный хвост, а frac оставляет "
            "только его. Котики в игре «Мур-Глитч» проверяют это на линейке, потом складывают из блоков "
            "квадрат — так работают sqr и sqrt — и ловят случайное число, которое выдаёт random.",
            "Кир ходит по линейке сам, блоки квадрата — настоящие, их ставим мы и считаем по карте игры. "
            "Программу игра не исполняет: листинг и табло памяти мы нарисовали, а «случайные» числа выбрали "
            "заранее. Int возвращает целую часть как дробное число — 2.0; на табло оно записано короче.",
        ],
        "yt_remember": ["round округляет до ближайшего целого;",
                        "int отбрасывает дробную часть, frac оставляет только её;",
                        "sqr возводит в квадрат, sqrt извлекает квадратный корень;",
                        "random выдаёт случайное число; ещё есть abs — модуль числа."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "round int frac", "sqr sqrt", "random", "стандартные функции", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: возьми число 7,5. Что дадут round, int и frac? А число 9,2? Проверь себя "
                   "на линейке: отметь число и посмотри, какая целая отметка ближе.",
        "yt_shorts": "2,7 — это два или три? Round, int и frac",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        import math
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        gold, sky = "#FFD86E", "#8CD3FF"
        snow, air = T["SNOW"], T["AIR"]
        two, left, first = spot["two"], spot["square"], spot["dice"]
        flag = two + 0.5 + (cls.JUMP - 2) * cls.METRE          # где на линейке стоит флажок «2.7», клетки
        whole, tail = math.trunc(cls.JUMP), cls.JUMP - math.trunc(cls.JUMP)
        scene = {"board": ""}

        def mark(number):
            """Клетка отметки number на линейке."""
            return two + (number - 2) * cls.METRE

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def memory(names, values, lines):
            """Табло памяти под листингом в lines строк: имена в шапке, значения в строке. Прежнее табло
            убирается; под коротким листингом табло стоит выше."""
            gone = [{"id": scene["board"], "remove": True}] if scene["board"] else []
            scene["board"] = "m" + str(len(names)) + names[0]
            x, y = spot["memory"]
            return {"board": gone + [{"id": scene["board"], "at": [x, y - (len(cls.TAIL) - lines) * 9.0 / 16.0],
                                      "cell": [26, 12], "title": "память", "head": list(names),
                                      "cells": [list(values)], "tone": "screen"}]}

        def put(column, text):
            return {"board": [{"id": scene["board"], "set": [[0, column, text]]}]}

        def stored():
            """Строка значений на табло памяти — по игре."""
            ack = tim.act([{"wait": 0.05}])
            film = (ack.get("status") or {}).get("film") or {}
            return (((film.get("boards") or {}).get(scene["board"]) or {}).get("cells") or [[]])[0]

        def where(cat):
            return int(cat.status()["player"]["pos"][0] // 16)

        def lit(cell, level=0.9):
            """Подсветка пола под отметкой линейки или под клеткой с номером."""
            return {"glow": [{"id": "spot", "rect": [cell, G + 1, cell, G + 1], "t": 0.5, "to": level, "sec": 0.3,
                              "pulse": True}]}

        def ruler(*more):
            """Подписи линейки под полом: целые отметки и флажок прыжка; more — подписи сверх них."""
            tags = [{"at": [mark(n) + 0.5, 42.75], "text": str(n), "color": gold} for n in cls.MARKS]
            tags.append({"at": [flag, 42.75], "text": str(cls.JUMP), "color": sky})
            return {"tags": tags + list(more)}

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги (ходьба Кира)."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            for second, action in steps:
                until(second)
                action()
            until(S.dur[key] + pause)

        def walk(cell, name, **setup):
            """Кир идёт в клетку cell; метка name ставится в начале пути; setup — что показать, когда дошёл."""
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)
            kir.soft([{"goto": [cell, G], "max": 6}, {"face": 1}])
            if where(kir) != cell:
                raise RuntimeError(f"{name}: Кир в столбце {where(kir)}, а шёл в {cell}")
            if setup:
                tim.act([{"setup": setup, "dur": 0}])

        if (round(cls.JUMP), whole, f"{tail:.1f}") != (3, 2, "0.7"):
            raise RuntimeError("round, int и frac от длины прыжка не те, что в репликах")
        if (cls.SIDE ** 2, math.isqrt(cls.SIDE ** 2)) != (16, 4):
            raise RuntimeError("квадрат и корень не те, что в репликах")
        if any(not 1 <= roll <= 6 for roll in cls.ROLLS) or cls.ROLLS != (4, 1, 5):
            raise RuntimeError("случайные числа не те, что в реплике Кира")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(flag), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(flag - 0.5)]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        tim.act([{"setup": ruler(), "dur": 0}])
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Два и семь десятых: round, int и frac. Кир — указатель на линейке.
        S.say(tim, "t01", pause=0.3)
        S.say(tim, "k01", pause=0.3)
        listing = {"code": [{"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 20,
                             "lines": cls.TAIL, "line": 1}]}
        listing.update(memory(["x", "a", "b", "c"], [str(cls.JUMP), "", "", ""], len(cls.TAIL)))
        key = "n01"
        shown = at_phrase(S, key, "готовые функции", -0.2)
        ack = S.say(tim, key, pause=0.3, mid=[(shown, listing, 0)])
        frame_mark("функции", ack, shown)
        key = "n02"
        speak(key, [(at_phrase(S, key, "округляет", -0.2), lambda: tim.act([{"setup": bar(2), "dur": 0}])),
                    (at_phrase(S, key, "До тройки", -0.1),
                     lambda: walk(mark(3), "округлил", **dict(put(1, str(round(cls.JUMP))), **lit(mark(3)))))])
        key = "n03"
        speak(key, [(at_phrase(S, key, "отбрасывает", -0.3), lambda: tim.act([{"setup": bar(3), "dur": 0}])),
                    (at_phrase(S, key, "Целых", -0.3),
                     lambda: walk(mark(2), "целая", **dict(put(2, str(whole)), **lit(mark(2)))))])
        key = "n04"
        piece = {"lines": [{"id": "tail", "kind": "arrow", "pts": [[mark(2) + 0.5, 42.2], [flag, 42.2]],
                            "color": sky, "flow": 3, "grow": 0.4}]}
        piece.update(ruler({"at": [(mark(2) + 0.5 + flag) / 2.0, 41.85], "text": f"{tail:.1f}", "color": sky}))
        cut = at_phrase(S, key, "оставляет", -0.2)
        # Хвост Кир «называет» облачком без голоса: в вертикальном кадре без него картинка замирала.
        named = dict(put(3, f"{tail:.1f}"), say={"who": KIR, "text": f"{tail:.1f}", "t": 1.4})
        ack = S.say(tim, key, pause=0.3, mid=[(cut, dict(bar(4), **piece), 0),
                                              (max(cut + 0.8, at_phrase(S, key, "ноль целых", 0.2)), named, 0),
                                              (S.dur[key] + 0.1, bar(0), 0)])
        frame_mark("хвост", ack, cut)            # кадр превью A — через 4,3 с: отрезок «0.7», облачка уже нет
        values = stored()
        S.note("после round, int и frac на табло", values, "Кир в столбце", where(kir))
        if values != [str(cls.JUMP), "3", "2", "0.7"] or where(kir) != mark(2):
            raise RuntimeError(f"после трёх функций на табло {values}, Кир в столбце {where(kir)}")
        S.say(tim, "k02", pause=0.3)

        # 2. Квадрат и корень: из блоков складывается квадрат, у квадрата находится сторона.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "квадрат", ack)
        rows = [G - index for index in range(cls.SIDE)]

        def cleared():
            """Линейка убрана, листинг и табло — для квадрата; Кир отходит, чтобы не заслонять стройку."""
            fresh = {"tags": [], "glow": False, "lines": [{"id": "tail", "remove": True}]}
            fresh.update({"code": [{"id": "p", "lines": cls.POWER, "line": 0}]})
            fresh.update(memory(["s", "a"], ["", ""], len(cls.POWER)))
            tim.act([{"setup": fresh, "dur": 0}])
            kir.soft([{"goto": [spot["rest"], G], "max": 6}, {"face": 1}])

        def built():
            """Квадрат растёт рядами снизу вверх; клетки через одну подкрашены, чтобы блоки было видно."""
            steps = []
            for index, row in enumerate(rows):
                tiles = [[left + column, row, snow] for column in range(cls.SIDE)]
                dark = [[left + column, y] for y in rows[:index + 1] for column in range(cls.SIDE)
                        if (column + y) % 2 == 0]
                steps += [{"setup": {"set": tiles, "glow": [{"id": "grid", "cells": dark, "t": 0.14}]}, "dur": 0},
                          {"wait": 0.3}]
            tim.act(steps)

        def counted():
            """Блоки квадрата — по карте тайлов: сколько их и какой длины нижний ряд."""
            grid = PD.probe(tim, [left, rows[-1], left + cls.SIDE - 1, rows[0]])
            total = sum(1 for line in grid for tile in line if int(tile) == snow)
            side = sum(1 for tile in grid[-1] if int(tile) == snow) if grid else 0
            return total, side

        label = {"at": [left + cls.SIDE / 2.0, rows[-1] - 0.35], "text": f"{cls.SIDE} × {cls.SIDE} = {cls.SIDE ** 2}",
                 "color": gold}

        def tally():
            """Сверка с игрой и подпись: сколько блоков в квадрате — столько ложится в «s»."""
            total, side = counted()
            S.note("в квадрате блоков", total, "в нижнем ряду", side)
            if (total, side) != (cls.SIDE ** 2, cls.SIDE):
                raise RuntimeError(f"в квадрате {total} блоков, в нижнем ряду {side}")
            tim.act([{"setup": dict(put(0, str(total)), tags=[label]), "dur": 0}])

        key = "n05"
        speak(key, [(0.2, cleared),
                    (at_phrase(S, key, "«Sqr»", -0.1), lambda: tim.act([{"setup": bar(1), "dur": 0}])),
                    (at_phrase(S, key, "четыре на четыре", 0.0), built),
                    (at_phrase(S, key, "шестнадцать", 0.0), tally)])
        key = "n06"
        whole_square = [left, rows[-1], left + cls.SIDE - 1, G]
        asked = {"tags": [label, {"at": [left + cls.SIDE / 2.0, 42.75], "text": "сторона ?", "color": gold}]}
        ripple = {"glow": [{"id": "count", "rect": whole_square, "t": 0.5,
                            "spread": {"from": [left, G], "speed": 8, "to": 0.8}}]}
        found = {"glow": [{"id": "count", "cells": []},
                          {"id": "side", "rect": [left, G, left + cls.SIDE - 1, G], "t": 0.5, "to": 0.95, "sec": 0.4,
                           "pulse": True}],
                 "tags": [label, {"at": [left + cls.SIDE / 2.0, 42.75], "text": f"сторона {cls.SIDE}", "color": gold}]}
        found.update(put(1, str(math.isqrt(cls.SIDE ** 2))))
        root_at = max(0.8, at_phrase(S, key, "извлекает корень", 0.0))
        blocks_at = max(root_at + 1.0, at_phrase(S, key, "из шестнадцати", -0.1))
        side_at = max(blocks_at + 1.2, at_phrase(S, key, "сторона", 0.2))
        S.say(tim, key, pause=0.3, mid=[(0.0, bar(2), 0), (root_at, asked, 0), (blocks_at, ripple, 0),
                                        (side_at, found, 0), (max(side_at + 0.8, S.dur[key] + 0.1), bar(0), 0)])
        values = stored()
        S.note("после sqr и sqrt на табло", values)
        if values != ["16", "4"]:
            raise RuntimeError(f"после квадрата и корня на табло {values}")
        S.say(tim, "t02", pause=0.3)

        # 3. Random: шесть клеток, загорается случайная, Кир бежит к ней.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "случай", ack)
        # Поле кубика — полоска табло на земле под полом: шесть клеток с номерами. Выпавшая клетка — в рамке.
        strip = {"board": [{"id": "d", "at": [first, G + 1.06], "cell": [16, 14], "font": 10,
                            "cells": [[str(number) for number in range(1, 7)]]}]}

        def table():
            """Квадрат убран; в листинге — одна строка, в памяти — одна переменная."""
            fresh = {"set": [[left + column, row, air] for row in rows for column in range(cls.SIDE)],
                     "glow": False, "tags": []}
            fresh.update({"code": [{"id": "p", "lines": cls.CHANCE, "line": 0}]})
            fresh.update(memory(["k"], [""], len(cls.CHANCE)))
            tim.act([{"setup": fresh, "dur": 0}])

        def sweep():
            """«От одного до шести»: подсветка пробегает по всем клеткам полоски."""
            steps = []
            for column in range(6):
                steps += [{"setup": {"board": [{"id": "d", "col": column}]}, "dur": 0}, {"wait": 0.12}]
            tim.act(steps + [{"setup": {"board": [{"id": "d", "col": None}]}, "dur": 0}])

        def roll(number, name):
            """Строка выполняется ещё раз: в «k» новое число, его клетка — в рамке, Кир бежит к ней."""
            cell = first + number - 1
            again = dict(bar(1))
            again["board"] = put(0, str(number))["board"] + [{"id": "d", "col": number - 1,
                                                              "mark": [[0, number - 1]]}]
            tim.act([{"setup": bar(0), "dur": 0}, {"wait": 0.1}, {"setup": again, "dur": 0}])
            walk(cell, name)

        key = "n07"
        speak(key, [(0.2, table),
                    (at_phrase(S, key, "«random»", 0.1), lambda: tim.act([{"setup": bar(1), "dur": 0}])),
                    (at_phrase(S, key, "случайное", -0.1), lambda: tim.act([{"setup": strip, "dur": 0}]))])
        S.say(tim, "k03", pause=0.2)
        key = "n08"
        speak(key, [(at_phrase(S, key, "от одного", -0.1), sweep),
                    (at_phrase(S, key, "Бросаем", -0.2), lambda: roll(cls.ROLLS[0], "бросок"))])
        key = "k04"
        speak(key, [(at_phrase(S, key, "Теперь", -0.5), lambda: roll(cls.ROLLS[1], "бросок2")),
                    (at_phrase(S, key, "Пять", -0.9), lambda: roll(cls.ROLLS[2], "бросок3"))], pause=0.5)
        values = stored()
        S.note("после трёх бросков на табло", values, "Кир в столбце", where(kir))
        if values != [str(cls.ROLLS[-1])] or where(kir) != first + cls.ROLLS[-1] - 1:
            raise RuntimeError(f"после бросков на табло {values}, Кир в столбце {where(kir)}")

        # 4. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n09", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i41"] = I41


# ------------------------------------------------------------------ I42. DIV И MOD: ЧИСЛО НА ЦИФРЫ
class I42:
    """Как разобрать число на цифры: операции div и mod. Число 352 стоит на табло разрядов, под ним три сундука —
    «a», «b» и «c»: сотни, десятки и единицы. Программа из шести строк: остаток от деления на десять — последняя
    цифра, она ложится яблоками в сундук единиц; деление нацело на десять её отрезает — цифра на табло
    перечёркнута. Так же достают десятки и сотни, потом цифры складывают, и writeln печатает сумму. Те же строки
    разбирают второе число — 907: в сундуке десятков пусто. Яблоки кладёт режиссёр и после каждого числа читает
    сундуки из игры: что лежит в сундуках, то и складывается. Рисунок съёмки — листинг, экран, табло и подписи."""

    SERIES = "informatics"
    TITLE = ("Как разобрать число на цифры?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЧИСЛО РАЗОБРАЛИ", "НА ЦИФРЫ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Листинг — слева вверху, экран — под ним. В широком кадре табло разрядов стоит над сундуками: каждая
    # цифра — над своим сундуком; у сундуков стоит Тим, Кир — слева (на превью ник Кира не должен
    # выглядывать из-за котика-наклейки). В вертикальном табло стоит справа от листинга, сундуки — теснее.
    WIDE = {"tim": 361, "kir": 359, "code": (356.0, 32.2), "chests": (363, 366, 369), "board": (362.0, 35.0),
            "cell": 48, "head": ["сотни", "десятки", "единицы"]}
    TALL = {"tim": 360.5, "kir": 362, "code": (360.6, 32.0), "chests": (364, 366, 368), "board": (366.6, 33.3),
            "cell": 22, "head": ["сот.", "дес.", "ед."]}
    NAMES = ("a", "b", "c")              # сундуки слева направо: сотни, десятки, единицы
    NUMBERS = (352, 907)
    PROGRAM = ["c := x mod 10;", "x := x div 10;", "b := x mod 10;", "a := x div 10;", "s := a + b + c;", "writeln(s)"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, сложи цифры числа триста пятьдесят два!"),
        "t01": ("t", "Три, пять и два — десять! А как это сделает программа?"),
        "n01": ("n", "Ей помогут две операции: «mod» — остаток от деления и «div» — деление нацело."),
        "n02": ("n", "Остаток от деления на десять — это последняя цифра. Двойка — в единицы."),
        "n03": ("n", "А деление нацело на десять её отрезает. Остаётся тридцать пять."),
        "k02": ("k", "Отрезали последнюю цифру — и снова то же самое!"),
        "n04": ("n", "Верно. Остаток — пятёрка: это десятки. А тройка, что осталась, — сотни."),
        "n05": ("n", "Осталось сложить цифры: три плюс пять плюс два — десять."),
        "t02": ("t", "Число разобрали на цифры! А с другим числом получится?"),
        "n06": ("n", "Те же строки разберут любое трёхзначное число. Девятьсот семь: семь, ноль и девять — "
                     "в сумме шестнадцать."),
        "n07": ("n", "Запомни. «Mod» десять даёт последнюю цифру числа, а «div» десять её отрезает. "
                     "Так число разбирают на цифры."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Ей помогут две операции: «мод» — остаток от деления и «див» — деление нацело.",
        "n07": "Запомни. «Мод» десять даёт последнюю цифру числа, а «див» десять её отрезает. "
               "Так число разбирают на цифры.",
    }
    CUT = [("старт", 0, "операции", 0, {"hold": 2.5}), ("операции", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Сумма цифр числа"), ("операции", "Div и mod"), ("другое", "Другое число"),
                ("вывод", "Что запомнить")]
    HOOK = ("разбор", -8, 150)           # второе число: цифры одна за другой ложатся в сундуки, на экране сумма
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n07", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("даёт последнюю", "badge:mod", "MOD 10 — ЦИФРА", "", 0, (255, 255, 255)),
            ("её отрезает", "badge:div", "DIV 10 — ОТРЕЗАТЬ", "", 0, (255, 255, 255)),
            ("разбирают", "bulb", "ЧИСЛО — НА ЦИФРЫ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЧИСЛО РАЗОБРАЛИ", "НА ЦИФРЫ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ЧИСЛО РАЗОБРАЛИ НА ЦИФРЫ!"],
        "hook_text_y": 0.03,
        "hook_say": "Отрежь последнюю цифру!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ЧИСЛО РАЗОБРАЛИ НА ЦИФРЫ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как программа разбирает число на цифры. Ставь лайк и подписывайся "
                     "на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ЧИСЛО РАЗОБРАЛИ", "НА ЦИФРЫ!"], "b": ["ОТРЕЖЬ", "ПОСЛЕДНЮЮ ЦИФРУ!"],
                   "sticker": "DIV И MOD", "sticker_a": (0.5, 0.95), "sticker_b": (0.5, 0.95),
                   "sticker_shorts": (0.5, 0.62)},
        # Превью — три сундука крупно, ниже табло и экрана: A — в сундуках три, пять и два; B — второе
        # число, девять, ноль и семь. Наклейка — под именами сундуков.
        "thumb_a_at": ("итог", 0.8), "thumb_a_crop": (702, 514, 1.75),
        "thumb_b_at": ("итог2", 0.4), "thumb_b_crop": (702, 514, 1.75),
        "yt_title": "Как разобрать число на цифры? Div и mod | Мур-Глитч",
        "yt_alt": ["Отрежь последнюю цифру! Операции div и mod",
                   "Сумма цифр числа: как это считает программа"],
        "yt_about": [
            "Сложить цифры числа 352 в уме легко: три, пять и два — десять. А как это сделает программа? "
            "Ей нужны две операции. Mod — остаток от деления: остаток от деления на десять — это последняя "
            "цифра числа. Div — деление нацело: оно эту цифру отрезает. Котики в игре «Мур-Глитч» разбирают "
            "число по шагам: цифры ложатся яблоками в три сундука — сотни, десятки и единицы.",
            "Сундуки и яблоки в ролике настоящие. Яблоки в сундуки кладём мы, за кадром, и после каждого "
            "числа считаем их по игре: складывается то, что лежит в сундуках. Листинг, экран и табло "
            "с числом мы нарисовали.",
        ],
        "yt_remember": ["mod — остаток от деления, div — деление нацело;",
                        "x mod 10 — последняя цифра числа;",
                        "x div 10 — число без последней цифры;",
                        "повторяя эти два шага, число разбирают на цифры."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "div mod", "сумма цифр числа", "целочисленное деление", "остаток от деления",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: разбери на цифры число 648 — запиши, что окажется в «c», в «x», в «b» и в «a» "
                   "после каждой строки. А что получится, если число четырёхзначное?",
        "yt_shorts": "Отрежь последнюю цифру! Div и mod",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        chests = dict(zip(cls.NAMES, spot["chests"]))
        apple = I["APPLE"]
        gold = "#FFD86E"
        scene = {"held": {}}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def digits(number):
            return [int(sign) for sign in f"{number:03d}"]

        def table(number):
            """Табло разрядов: число по цифрам, без рамок и крестов."""
            return {"board": [{"id": "x", "at": list(spot["board"]), "cell": [spot["cell"], 18], "font": 14,
                               "title": "x", "head": spot["head"], "cells": [[str(d) for d in digits(number)]],
                               "mark": [], "cross": [], "dim": []}]}

        def pointed(column, cut=()):
            """Рамка на цифре column; cut — столбцы уже отрезанных цифр: они перечёркнуты и бледные."""
            frame = [[0, column]] if column is not None else []
            return {"board": [{"id": "x", "mark": frame, "cross": list(cut), "dim": [[0, c] for c in cut]}]}

        def show():
            """Прочитать сундуки и обновить подписи: имена под полом, над сундуком — яблоко с числом, если
            в переменную уже что-то положили."""
            xs = sorted(chests.values())
            found = EP.machines(tim, [xs[0], G, xs[-1], G])
            for name in scene["held"]:
                scene["held"][name] = int(((found.get((chests[name], G)) or {}).get("items") or {}).get(str(apple), 0))
            tags = [{"at": [x + 0.5, 42.75], "text": name, "color": gold} for name, x in chests.items()]
            tags += [{"at": [chests[name] + 0.5, G], "items": [apple], "count": count}
                     for name, count in scene["held"].items()]
            tim.act([{"setup": {"tags": tags}, "dur": 0}])
            return dict(scene["held"])

        def assign(name, count):
            """В сундук name ложится count яблок; сколько легло — читается из игры."""
            if count:
                tim.act([{"setup": {"stock": [[chests[name], G, apple, count]]}, "dur": 0}, {"wait": 0.15}])
            scene["held"][name] = count
            show()
            if scene["held"][name] != count:
                raise RuntimeError(f"в сундуке «{name}» {scene['held'][name]} яблок, а по программе — {count}")

        def emptied():
            """Новый запуск: сундуки пусты, экран чист."""
            scene["held"] = {}
            tim.act([{"setup": {"unstock": [[x, G, apple, 0] for x in chests.values()]}, "dur": 0}, {"wait": 0.1},
                     {"setup": bar(0, screen=False), "dur": 0}])
            show()

        def act(setup):
            tim.act([{"setup": setup, "dur": 0}])

        def thought(text):
            """Расчёт в облачке Тима (без голоса) — как часть команды. Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def calc(text):
            act(thought(text))

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last = 0.0
            for second, action in steps:
                last = max(last + 0.25, second)
                until(last)
                action()
            until(S.dur[key] + pause)

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def total(number):
            """Сверка после разбора числа: в сундуках — его цифры; сумма считается по сундукам."""
            held = show()
            want = dict(zip(cls.NAMES, digits(number)))
            S.note(f"число {number}: в сундуках", held)
            if held != want:
                raise RuntimeError(f"число {number}: в сундуках {held}, а цифры — {want}")
            return sum(held.values())

        first, second = cls.NUMBERS
        if (digits(first), sum(digits(first)), digits(second), sum(digits(second))) != ([3, 5, 2], 10, [9, 0, 7], 16):
            raise RuntimeError("цифры и суммы чисел не те, что в репликах")
        if (first % 10, first // 10, first // 10 % 10, first // 100) != (2, 35, 5, 3):
            raise RuntimeError("шаги разбора первого числа не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.3},
                 {"setup": {"build": [[x, G, "Chest"] for x in chests.values()]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        toward = 1 if spot["tim"] < spot["kir"] else -1          # котики смотрят друг на друга
        EP.both(lambda: tim.act([{"face": toward}]), lambda: kir.act([{"face": -toward}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        show()
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Число на табло разрядов; в уме цифры сложить легко — а как это сделает программа?
        key = "k01"
        S.say(tim, key, pause=0.3, mid=[(at_phrase(S, key, "числа", -0.2), table(first), 0)])
        S.say(tim, "t01", pause=0.3)
        code = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 16, "lines": cls.PROGRAM,
                "line": 0}
        key = "n01"
        shown = at_phrase(S, key, "две операции", -0.2)
        ack = S.say(tim, key, pause=0.3, mid=[(shown, {"code": [code]}, 0),
                                              (at_phrase(S, key, "«mod»", 0.0), bar(1), 0),
                                              (at_phrase(S, key, "«div»", 0.0), bar(2), 0),
                                              (S.dur[key] + 0.1, bar(0), 0)])
        frame_mark("операции", ack, shown)

        # 2. Последняя цифра — остаток от деления на десять; деление нацело её отрезает.
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        key = "n02"
        speak(key, [(0.3, lambda: act(dict(bar(1), **thought(f"{first} mod 10")))),
                    (at_phrase(S, key, "последняя цифра", -0.4),
                     lambda: act(dict(pointed(2), **thought(f"{first} mod 10 = {first % 10}")))),
                    (at_phrase(S, key, "Двойка", 0.0), lambda: (calc(""), assign("c", first % 10)))])
        key = "n03"
        speak(key, [(0.2, lambda: act(dict(bar(2), **pointed(None), **thought(f"{first} div 10")))),
                    (at_phrase(S, key, "отрезает", -0.3),
                     lambda: (marked("отрезал"),
                              act(dict(pointed(None, cut=[2]), **thought(f"{first} div 10 = {first // 10}"))))),
                    (S.dur[key] + 0.1, lambda: calc(""))])
        S.say(tim, "k02", pause=0.3)
        key = "n04"
        speak(key, [(at_phrase(S, key, "Остаток", 0.0), lambda: act(dict(bar(3), **pointed(1, cut=[2])))),
                    (at_phrase(S, key, "пятёрка", 0.2), lambda: assign("b", first // 10 % 10)),
                    (at_phrase(S, key, "А тройка", 0.0), lambda: act(dict(bar(4), **pointed(0, cut=[2])))),
                    (at_phrase(S, key, "сотни", -0.2), lambda: assign("a", first // 100))])

        # 3. Цифры складываются; сумма — по тому, что лежит в сундуках.
        result = total(first)
        if result != sum(digits(first)):
            raise RuntimeError(f"сумма по сундукам {result}")
        held = dict(scene["held"])
        key = "n05"
        speak(key, [(at_phrase(S, key, "сложить", -0.2), lambda: act(dict(bar(5), **pointed(None, cut=[2])))),
                    (at_phrase(S, key, "три плюс", 0.0), lambda: calc(f"{held['a']} + {held['b']} + {held['c']}")),
                    (at_phrase(S, key, "десять", -0.1),
                     lambda: (calc(f"{held['a']} + {held['b']} + {held['c']} = {result}"),
                              act(bar(6, screen=[], type=str(result)))))], pause=0.5)
        marked("итог")                           # кадр превью A — через 0,8 с: в сундуках три, пять и два
        calc("")
        tim.act([{"setup": bar(0), "dur": 0}, {"wait": 0.9}])

        # 4. Те же строки — другое число.
        marked("другое")
        asked = {"board": [{"id": "x", "cells": [["?", "?", "?"]], "mark": [], "cross": [], "dim": []}]}
        key = "t02"
        S.say(tim, key, pause=0.3, mid=[(at_phrase(S, key, "А с другим", 0.0), dict(bar(0, screen=False), **asked), 0)])
        again = cls.NUMBERS[1]
        key = "n06"

        def reset():
            emptied()
            act(table(again))

        def sweep():
            """«Те же строки»: полоса проходит по всем строкам листинга."""
            steps = []
            for number in range(1, len(cls.PROGRAM) + 1):
                steps += [{"setup": bar(number), "dur": 0}, {"wait": 0.2}]
            tim.act(steps + [{"setup": bar(0), "dur": 0}])

        def first_digit():
            marked("разбор")                     # отсюда крючок: три цифры ложатся в сундуки, на экране сумма
            act(dict(bar(1), **pointed(2)))
            assign("c", again % 10)

        def summed():
            """Сумма печатается сразу за последней цифрой; кадр превью B — пока над Тимом нет облачка."""
            act(dict(bar(6, screen=[], type=str(sum(digits(again)))), **pointed(None, cut=[2])))
            marked("итог2")                      # кадр превью B — через 0,4 с: в сундуках девять, ноль и семь
            tim.act([{"wait": 0.7}])

        speak(key, [(0.3, reset), (0.9, sweep),
                    (at_phrase(S, key, "Девятьсот семь", 0.3), first_digit),
                    (at_phrase(S, key, "семь, ноль", 0.4),
                     lambda: (act(dict(bar(3), **pointed(1, cut=[2]))), assign("b", again // 10 % 10))),
                    (at_phrase(S, key, "и девять", 0.0),
                     lambda: (act(dict(bar(4), **pointed(0, cut=[2]))), assign("a", again // 100))),
                    (0.0, summed),
                    (at_phrase(S, key, "в сумме", 0.1),
                     lambda: calc(" + ".join(str(d) for d in digits(again)) + f" = {sum(digits(again))}"))],
              pause=0.4)
        result = total(again)
        ack = tim.act([{"wait": 0.05}])
        lines = ((((ack.get("status") or {}).get("film") or {}).get("codes") or {}).get("p") or {}).get("screen")
        S.note("второе число: сумма по сундукам", result, "на экране", lines)
        if result != sum(digits(again)) or lines != [str(result)]:
            raise RuntimeError(f"второе число: сумма по сундукам {result}, на экране {lines}")
        calc("")
        tim.act([{"setup": bar(0), "dur": 0}])

        # 5. Вывод.
        marked("вывод")
        S.say(tim, "n07", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i42"] = I42


# ------------------------------------------------------------------ I43. КОД СИМВОЛА: ORD И CHR
class I43:
    """Какой номер у буквы: у каждого символа есть числовой код. Таблица кодов: у «A» — 65, у «B» — 66 и дальше
    по порядку. Функция ord называет код буквы, chr по коду возвращает букву; код плюс один — следующая буква.
    На этом Кир строит шифр: слово «KOT» по буквам превращается в коды, к каждому прибавляется единица — выходит
    «LPU»; Тим идёт по той же записке снизу вверх и читает слово. В конце — буква в памяти: восемь настоящих
    ламп, горят «64» и «1» — это 65, буква «A». Лампы стоят на лучах, рычаги ставит режиссёр и сверяет с игрой,
    какие лампы горят. Таблица, записка, листинг и табло памяти — рисунок съёмки; коды считает режиссёр."""

    SERIES = "informatics"
    TITLE = ("Какой номер у буквы?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("У БУКВЫ", "ЕСТЬ НОМЕР!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Таблица кодов, записка и листинг стоят выше облачков. В широком кадре листинг слева, таблица справа;
    # в вертикальном таблица сверху, листинг под ней. desk — куда Кир отходит писать записку, lamps — левый
    # столбец стенда из восьми ламп.
    WIDE = {"tim": 359, "kir": 361, "desk": 365, "code": (356.0, 32.3), "memory": (356.1, 35.2),
            "table": (366.0, 34.6), "note": (367.3, 34.1), "lamps": 364}
    TALL = {"tim": 360.5, "kir": 362, "desk": 364, "code": (360.2, 34.4), "memory": (367.9, 35.4),
            "table": (362.4, 33.2), "note": (363.6, 33.0), "lamps": 363}
    LETTERS = "ABCDE"                    # буквы таблицы кодов
    WORD = "KOT"                         # слово записки: латинские буквы, которые читаются и по-русски
    PROGRAM = ["k := ord('A');", "c := chr(k + 1);"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, компьютер хранит только числа. А как же он хранит буквы?"),
        "t01": ("t", "Тоже числами! У каждой буквы есть свой номер — код."),
        "n01": ("n", "Вот таблица кодов. У буквы «A» код шестьдесят пять, у «B» — шестьдесят шесть, и дальше "
                     "по порядку."),
        "k02": ("k", "Буква «A» — это шестьдесят пять?!"),
        "n02": ("n", "Да. Функция «ord» называет код буквы, а функция «chr» по коду возвращает букву."),
        "n03": ("n", "Код плюс один — это следующая буква. На этом можно построить шифр."),
        "k03": ("k", "Шифр? Тогда я напишу Тиму секретную записку!"),
        "n04": ("n", "Кир берёт слово, превращает буквы в коды и к каждому прибавляет единицу. "
                     "Получается абракадабра."),
        "t02": ("t", "«LPU»? Отнимаю от кодов единицу… Это же «KOT»!"),
        "n05": ("n", "А в памяти код буквы лежит как любое число — нулями и единицами. Горят шестьдесят четыре "
                     "и один: это шестьдесят пять, буква «A»."),
        "n06": ("n", "Запомни. У каждого символа есть числовой код. «Ord» называет код символа, "
                     "а «chr» по коду возвращает символ."),
    }
    TTS_TEXT = {   # латинские буквы и имена функций в кадре стоят как есть, а голос читает их по-русски
        "n01": "Вот таблица кодов. У буквы «а» код шестьдесят пять, у «бэ» — шестьдесят шесть, и дальше "
               "по порядку.",
        "k02": "Буква «а» — это шестьдесят пять?!",
        "n02": "Да. Функция «орд» называет код буквы, а функция «чар» по коду возвращает букву.",
        "t02": "«Эл пэ у»? Отнимаю от кодов единицу… Это же «кот»!",
        "n05": "А в памяти код буквы лежит как любое число — нулями и единицами. Горят шестьдесят четыре "
               "и один: это шестьдесят пять, буква «а».",
        "n06": "Запомни. У каждого символа есть числовой код. «Орд» называет код символа, "
               "а «чар» по коду возвращает символ.",
    }
    CUT = [("старт", 0, "таблица", 0, {"hold": 2.5}), ("таблица", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Как компьютер хранит буквы?"), ("таблица", "Код буквы"), ("функции", "Ord и chr"),
                ("шифр", "Секретная записка"), ("память", "Буква в памяти"), ("вывод", "Что запомнить")]
    HOOK = ("вопрос", -12, 150)          # таблица кодов готова, Кир переспрашивает: «A» — это 65?!
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("У каждого", "badge:65", "У СИМВОЛА ЕСТЬ КОД", "", 0, (255, 255, 255)),
            ("«Ord»", "badge:A", "ORD — КОД БУКВЫ", "", 0, (255, 255, 255)),
            ("а «chr»", "badge:66", "CHR — БУКВА ПО КОДУ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["У БУКВЫ", "ЕСТЬ НОМЕР!"],
        # Листинг и таблица стоят у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["У БУКВЫ ЕСТЬ НОМЕР!"],
        "hook_text_y": 0.03,
        "hook_say": "Буква «а» — это шестьдесят пять?!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "У БУКВЫ ЕСТЬ НОМЕР!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как компьютер хранит буквы. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["У БУКВЫ", "ЕСТЬ НОМЕР!"], "b": ["БУКВА «A» —", "ЭТО 65?!"],
                   "sticker": "A = 65", "sticker_a": (0.5, 0.96), "sticker_b": (0.5, 0.96),
                   "sticker_shorts": (0.5, 0.38)},
        # Превью — восемь ламп крупно: горят «64» и «1», это код буквы «A».
        "thumb_a_at": ("лампы", 1.0), "thumb_a_crop": (796, 440, 1.45),
        "thumb_b_at": ("лампы", 1.0), "thumb_b_crop": (796, 440, 1.45),
        "yt_title": "Какой номер у буквы? Коды символов, ord и chr | Мур-Глитч",
        "yt_alt": ["Буква «A» — это 65?! Как компьютер хранит буквы",
                   "Секретная записка из кодов: функции ord и chr"],
        "yt_about": [
            "Компьютер хранит только числа — а буквы? Тоже числами: у каждого символа есть свой код. У буквы "
            "«A» это 65, у «B» — 66, и дальше по порядку. Функция ord называет код буквы, а chr по коду "
            "возвращает букву. Котики в игре «Мур-Глитч» строят на этом шифр: Кир прибавляет к кодам единицу "
            "и пишет Тиму секретную записку, а Тим отнимает единицу и читает её.",
            "Восемь ламп в конце ролика настоящие: они стоят на лучах, и горят те, что дают в сумме 65. "
            "Рычаги под огоньками ставим мы. Таблицу кодов, записку и листинг мы нарисовали. Коды в ролике — "
            "для латинских букв: у русских букв код зависит от кодировки.",
        ],
        "yt_remember": ["у каждого символа есть числовой код;",
                        "ord называет код символа, chr по коду возвращает символ;",
                        "коды букв идут подряд: код плюс один — следующая буква;",
                        "в памяти код лежит как любое число — нулями и единицами."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "ord chr", "код символа", "кодировка", "шифр Цезаря", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: зашифруй слово «MAMA» — прибавь к коду каждой буквы единицу. Код буквы «M» — 77. "
                   "А потом дай записку другу, пусть расшифрует.",
        "yt_shorts": "Буква «A» — это 65?! Коды символов",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        gold = "#FFD86E"
        codes = [ord(letter) for letter in cls.LETTERS]
        word = [ord(letter) for letter in cls.WORD]
        secret = "".join(chr(code + 1) for code in word)
        bits = [int(sign) for sign in f"{ord('A'):08b}"]
        weights = [2 ** (7 - index) for index in range(8)]
        columns = [spot["lamps"] + index for index in range(8)]

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Расчёт в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def cells(board):
            """Клетки табло board — по игре."""
            ack = tim.act([{"wait": 0.05}])
            film = (ack.get("status") or {}).get("film") or {}
            return ((film.get("boards") or {}).get(board) or {}).get("cells")

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги (ходьба Кира)."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last = 0.0
            for second, action in steps:
                last = max(last + 0.25, second)
                until(last)
                action()
            until(S.dur[key] + pause)

        if (codes[:2], chr(codes[0] + 1), secret, bits) != ([65, 66], "B", "LPU", [0, 1, 0, 0, 0, 0, 0, 1]):
            raise RuntimeError("коды, шифр и биты не те, что в репликах")
        if sum(weight for weight, bit in zip(weights, bits) if bit) != ord("A"):
            raise RuntimeError("веса горящих ламп не дают код буквы")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Таблица кодов: у каждой буквы свой номер, номера идут подряд.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.3)
        table = {"board": [{"id": "t", "at": list(spot["table"]), "cell": [22 if not portrait else 20, 12],
                            "title": "коды букв", "head": list(cls.LETTERS), "cells": [[""] * len(codes)]}]}

        def code_at(index):
            return {"board": [{"id": "t", "set": [[0, index, str(codes[index])]]}]}

        key = "n01"
        shown = 0.3
        first = max(shown + 0.8, at_phrase(S, key, "шестьдесят пять", 0.0))
        second = max(first + 0.8, at_phrase(S, key, "шестьдесят шесть", 0.0))
        rest = max(second + 0.8, at_phrase(S, key, "и дальше", 0.0))
        # Тим показывает лапой: в его облачке — та же пара, что встаёт в таблице. Облачко каждый раз новое.
        pairs = [f"«{letter}» — это {code}" for letter, code in zip(cls.LETTERS, codes)]
        ack = S.say(tim, key, pause=0.3, mid=[(shown, table, 0), (first, dict(code_at(0), **calc(pairs[0])), 0),
                                              (second - 0.35, calc(""), 0),
                                              (second, dict(code_at(1), **calc(pairs[1])), 0),
                                              (rest, dict(code_at(2), **calc("")), 0)]
                    + [(rest + 0.35 * index, code_at(2 + index), 0) for index in range(1, len(codes) - 2)])
        frame_mark("таблица", ack, shown)        # таблица появилась: отсюда основная часть после заставки
        got = cells("t")
        S.note("таблица кодов", got)
        if got != [[str(code) for code in codes]]:
            raise RuntimeError(f"в таблице кодов {got}")
        ack = S.say(tim, "k02", pause=0.3)
        frame_mark("вопрос", ack, 0.0)           # отсюда крючок: Кир переспрашивает над готовой таблицей

        # 2. Ord и chr: буква — код, код — буква; код плюс один — следующая буква.
        marked("функции")
        listing = {"code": [{"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 18,
                             "lines": cls.PROGRAM, "line": 0}],
                   "board": [{"id": "m", "at": list(spot["memory"]), "cell": [30 if not portrait else 24, 12],
                              "title": "память", "head": ["k", "c"], "cells": [["", ""]], "tone": "screen"},
                             {"id": "t", "mark": [[0, 0]]}]}
        key = "n02"
        opened = at_phrase(S, key, "Функция", -0.1)
        asked = max(opened + 0.6, at_phrase(S, key, "«ord»", 0.0))
        named = max(asked + 0.8, at_phrase(S, key, "называет", 0.3))
        back = max(named + 1.0, at_phrase(S, key, "а функция", 0.2))
        # Что вернула каждая функция — в облачке Тима; облачко каждый раз новое.
        first_letter = cls.LETTERS[0]
        to_code = dict(bar(1), **calc(f"ord('{first_letter}') = {codes[0]}"))
        to_letter = dict(bar(2), **calc(f"chr({codes[0]}) = '{first_letter}'"))
        S.say(tim, key, pause=0.3, mid=[(opened, listing, 0), (asked, to_code, 0),
                                        (named, {"board": [{"id": "m", "set": [[0, 0, str(codes[0])]]}]}, 0),
                                        (back - 0.35, calc(""), 0), (back, to_letter, 0),
                                        (back + 1.9, calc(""), 0)])
        key = "n03"
        following = chr(codes[0] + 1)
        plus = calc(f"{codes[0]} + 1 = {codes[0] + 1}")
        next_letter = dict(calc(f"{codes[0] + 1} — это «{following}»"),
                           board=[{"id": "m", "set": [[0, 1, f"'{following}'"]]}, {"id": "t", "mark": [[0, 1]]}])
        letter_at = max(1.2, at_phrase(S, key, "следующая", -0.2))
        S.say(tim, key, pause=0.3, mid=[(0.2, plus, 0), (letter_at, next_letter, 0),
                                        (max(letter_at + 1.2, at_phrase(S, key, "На этом", 0.0)),
                                         dict(bar(0), **calc("")), 0)])
        got = cells("m")
        S.note("память после ord и chr", got)
        if got != [[str(codes[0]), "'B'"]]:
            raise RuntimeError(f"после ord и chr в памяти {got}")

        # 3. Шифр: буквы — в коды, к кодам — единицу, коды — снова в буквы. Тим идёт по записке обратно.
        marked("шифр")
        side = ["слово", "коды", "плюс 1", "шифр"]
        rows = [list(cls.WORD), [str(code) for code in word], [str(code + 1) for code in word], list(secret)]

        def note(count):
            """Записка: первые count строк; новая строка проявляется под прежними."""
            return {"board": [{"id": "n", "at": list(spot["note"]), "cell": [24, 12], "title": "записка",
                               "side": side[:count], "cells": rows[:count], "row": count - 1}]}

        def away():
            """Таблица, листинг и память убраны; Кир отходит писать записку."""
            act({"code": False, "board": [{"id": "t", "remove": True}, {"id": "m", "remove": True}]})
            kir.soft([{"goto": [spot["desk"], G], "max": 6}, {"face": 1}])

        speak("k03", [(at_phrase(S, "k03", "Тогда", -0.2), away)])
        key = "n04"
        steps, clock = [], 0.0
        for count, (phrase, shift) in enumerate((("берёт слово", 0.0), ("в коды", -0.3), ("прибавляет", -0.1),
                                                 ("абракадабра", -0.3)), 1):
            clock = max(clock + 0.5, at_phrase(S, key, phrase, shift))       # строки — строго по порядку
            steps.append((clock, note(count), 0))
        S.say(tim, key, pause=0.3, mid=steps)
        got = cells("n")
        S.note("записка", got)
        if got != rows or "".join(got[-1]) != secret:
            raise RuntimeError(f"в записке {got}")
        # Записка «отправлена»: Тим видит только шифр — строки над ним бледные; он проходит их снизу вверх.
        hidden = [[row, column] for row in range(3) for column in range(len(word))]
        key = "t02"

        def reveal(row):
            dim = [[r, c] for r in range(row) for c in range(len(word))]
            return lambda: act({"board": [{"id": "n", "row": row, "dim": dim}]})

        kir.soft([{"face": -1}])
        act({"board": [{"id": "n", "row": 3, "dim": hidden}]})
        speak(key, [(at_phrase(S, key, "Отнимаю", -0.1), reveal(2)), (at_phrase(S, key, "единицу", 0.0), reveal(1)),
                    (at_phrase(S, key, "Это же", 0.1), reveal(0))], pause=0.5)
        if "".join(chr(ord(letter) - 1) for letter in secret) != cls.WORD:
            raise RuntimeError("шифр не читается обратно")

        # 4. Буква в памяти: восемь ламп, горят те, чьи веса дают код.
        marked("память")
        top = G - 4
        build, levers, lamps = bit_stand(columns, top=top)
        under = [{"at": [x + 0.5, top + 3.8], "text": str(weight), "color": gold}
                 for x, weight in zip(columns, weights)]
        stand = {"board": [{"id": "n", "remove": True}], "build": build, "tags": under}
        switch = {"machine_set": [[lever[0], lever[1], {"on": bool(bit)}] for lever, bit in zip(levers, bits)]}
        ones = [index for index, bit in enumerate(bits) if bit]
        summed = " + ".join(str(weights[index]) for index in ones)
        answer = {"tags": under + [{"at": [columns[0] + 4.0, top - 0.35],
                                    "text": f"{summed} = {ord('A')} — буква A", "color": gold}]}

        def shine(count):
            """Столбцы первых count горящих ламп подсвечены: их веса складываются."""
            return {"glow": [{"id": f"w{index}", "rect": [columns[index], top, columns[index], top + 2], "t": 0.5,
                              "to": 0.85, "sec": 0.3, "pulse": True} for index in ones[:count]]}

        def home():
            kir.soft([{"goto": [int(spot["kir"]), G], "max": 6}, {"face": 1}])
            act(stand)

        def summed_up():
            act(dict(answer, **calc("")))
            marked("лампы")                      # кадр превью — через секунду: горят «64» и «1», сумма — 65

        def adding(count):
            """Подсвечены столбцы первых count горящих ламп, их веса складываются в облачке Тима."""
            return lambda: act(dict(shine(count), **calc(" + ".join(str(weights[index]) for index in ones[:count]))))

        key = "n05"
        speak(key, [(0.2, home), (max(2.0, at_phrase(S, key, "нулями", -0.2)), lambda: act(switch)),
                    (at_phrase(S, key, "шестьдесят четыре", 0.0), adding(1)),
                    (at_phrase(S, key, "и один", 0.0), adding(2)),
                    (at_phrase(S, key, "это шестьдесят пять", 0.0), summed_up)], pause=0.3)
        ack = tim.act([{"wait": 0.3}])
        glow = [int(lit(ack, lamp)) for lamp in lamps]
        total = sum(weight for weight, on in zip(weights, glow) if on)
        S.note("лампы слева направо", glow, "сумма весов", total)
        if glow != bits or total != ord("A"):
            raise RuntimeError(f"лампы {glow}, сумма весов {total}, а код буквы — {ord('A')}")

        # 5. Вывод.
        marked("вывод")
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i43"] = I43


# ------------------------------------------------------------------ I44. ЛОГИЧЕСКИЙ ТИП: TRUE И FALSE
class I44:
    """Может ли программа ответить «да» или «нет»: логический тип. В сундуке «n» семь вишен; вишни встают парами,
    одна остаётся без пары. Программа проверяет чётность так же: остаток от деления на два сравнивает с нулём,
    и результат сравнения — false — ложится в переменную «ans» типа boolean; лампа «ans» не горит. Кир кладёт
    восьмую вишню — ответ true, лампа горит. Вторая задача — три доски: есть ли среди них две одинаковые?
    Три сравнения соединены словом or; у досок 4, 4 и 6 ответ true, у досок 4, 5 и 6 — false. Лампа стоит
    на луче: рычаг под огоньком ставит режиссёр по ответу и сверяет, горит ли лампа. Число вишен он читает
    из сундука, длины досок — по карте тайлов. Рисунок съёмки — листинг, табло, подписи и вишни парами."""

    SERIES = "informatics"
    TITLE = ("Может ли программа ответить «да» или «нет»?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ПРОГРАММА", "ГОВОРИТ ДА!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Листинг — слева вверху, табло — под ним. grid — левый столбец вишен, lamp — столбец и верхний ряд стенда
    # лампы (в вертикальном кадре он на ряд выше: у правого края куст рисуется поверх нижнего ряда),
    # planks — левый край досок.
    WIDE = {"tim": 359, "kir": 361, "chest": 363, "grid": 365, "lamp": (372, G - 3), "code": (356.0, 32.3),
            "planks": 363}
    TALL = {"tim": 360.5, "kir": 362, "chest": 363, "grid": 365, "lamp": (370, G - 4), "code": (360.6, 32.0),
            "planks": 363}
    CHERRIES = 7
    PLANKS = {"a": 4, "b": 4, "c": 6}    # длины досок; во второй раз доска «b» на клетку длиннее
    PARITY = ["n := 7;", "ans := n mod 2 = 0;"]
    KIND = "var ans: boolean;"
    EQUAL = ["ans := (a = b) or (a = c)", "    or (b = c);"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, у меня семь вишен. Семь — это чётное число?"),
        "t01": ("t", "Проверим! Ставь вишни парами."),
        "k02": ("k", "Одна осталась без пары!"),
        "n01": ("n", "Значит, семь — нечётное. Программа проверяет так же: делит число на два и смотрит "
                     "на остаток."),
        "n02": ("n", "Остаток — один, а не ноль. Сравнение отвечает «нет» — в Паскале это false."),
        "n03": ("n", "Такой ответ хранит переменная типа boolean: в ней лежит либо true, либо false."),
        "k03": ("k", "А если добавить ещё одну вишню?"),
        "t02": ("t", "Восемь вишен. Чётное? Правда! Лампа горит!"),
        "n04": ("n", "Ответы можно соединять. Есть ли среди трёх досок две одинаковые?"),
        "n05": ("n", "Три сравнения соединяет слово «or» — «или»: хватит одной правды. Первые две доски равны, "
                     "и ответ — true."),
        "k04": ("k", "А если доски — четыре, пять и шесть?"),
        "n06": ("n", "Теперь все три сравнения ложны, и ответ — false."),
        "n07": ("n", "Запомни. Логическая переменная хранит true или false. В неё кладут результат сравнения, "
                     "а ответы соединяют словами and, or и not."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n02": "Остаток — один, а не ноль. Сравнение отвечает «нет» — в Паскале это «фолс».",
        "n03": "Такой ответ хранит переменная типа «булеан»: в ней лежит либо «тру», либо «фолс».",
        "n05": "Три сравнения соединяет слово «ор» — «или»: хватит одной правды. Первые две доски равны, "
               "и ответ — «тру».",
        "n06": "Теперь все три сравнения ложны, и ответ — «фолс».",
        "n07": "Запомни. Логическая переменная хранит «тру» или «фолс». В неё кладут результат сравнения, "
               "а ответы соединяют словами «энд», «ор» и «нот».",
    }
    CUT = [("старт", 0, "проверка", 0, {"hold": 2.5}), ("проверка", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Чётное ли число вишен?"), ("проверка", "Сравнение отвечает да или нет"),
                ("восьмая", "Восемь вишен"), ("доски", "Три доски и слово or"), ("вывод", "Что запомнить")]
    HOOK = ("правда", -75, 150)          # восьмая вишня встала в пару — ответ true, лампа загорается
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n07", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("хранит", "badge:?", "TRUE ИЛИ FALSE", "", 0, (255, 255, 255)),
            ("кладут", "badge:=", "ОТВЕТ СРАВНЕНИЯ", "", 0, (255, 255, 255)),
            ("соединяют", "badge:or", "AND, OR И NOT", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ПРОГРАММА", "ГОВОРИТ ДА!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ПРОГРАММА ГОВОРИТ ДА!"],
        "hook_text_y": 0.03,
        "hook_say": "Чётное? — Правда!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПРОГРАММА ГОВОРИТ ДА!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как программа отвечает «да» и «нет». Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ПРОГРАММА", "ГОВОРИТ ДА!"], "b": ["ЧЁТНОЕ", "ИЛИ НЕТ?"],
                   "sticker": "TRUE / FALSE", "sticker_a": (0.5, 0.96), "sticker_b": (0.5, 0.96),
                   "sticker_shorts": (0.5, 0.62), "lines_y_a": 0.13, "lines_y_b": 0.13},
        # Превью — вишни парами и лампа: A — восемь вишен, лампа горит; B — семь вишен, одна без пары.
        "thumb_a_at": ("лампа", 0.6), "thumb_a_crop": (858, 487, 1.55),
        "thumb_b_at": ("проверка", -1.0), "thumb_b_crop": (858, 487, 1.55),
        "yt_title": "Может ли программа ответить «да» или «нет»? Тип boolean | Мур-Глитч",
        "yt_alt": ["Программа говорит да! Логический тип: true и false",
                   "Чётное или нет? Как программа отвечает на вопросы"],
        "yt_about": [
            "У Кира семь вишен — чётное это число или нет? Вишни встают парами, и одна остаётся без пары. "
            "Программа проверяет так же: делит число на два и сравнивает остаток с нулём. Ответ сравнения — "
            "«да» или «нет», в Паскале это true и false; хранит его переменная типа boolean. Котики в игре "
            "«Мур-Глитч» зажигают этим ответом лампу, а потом соединяют три сравнения словом or.",
            "Вишни в сундуке, доски и лампа в ролике настоящие: число вишен и длины досок мы читаем из игры. "
            "Лампа стоит на луче; рычаг под огоньком ставим мы — по ответу программы. Листинг, табло "
            "и вишни парами мы нарисовали.",
        ],
        "yt_remember": ["логическая переменная (boolean) хранит true или false;",
                        "ей можно присвоить результат сравнения;",
                        "n mod 2 = 0 — проверка, чётное ли число;",
                        "ответы соединяют словами and, or и not."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "boolean", "true false", "логический тип", "чётное число", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: запиши сравнение, которое отвечает true, когда число делится на три. "
                   "А какое сравнение ответит true, только если все три доски одинаковые?",
        "yt_shorts": "Программа говорит да! True и false",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        cherry, log, air = I["CHERRY"], T["LOG"], T["AIR"]
        gold, yes, no = "#FFD86E", "#8EE07A", "#FF8A7A"
        chest, grid, left = spot["chest"], spot["grid"], spot["planks"]
        lamp_x, lamp_top = spot["lamp"]
        code_x, code_y = spot["code"]
        build, levers, lamps = bit_stand([lamp_x], top=lamp_top)
        lever, lamp = levers[0], lamps[0]
        plank_rows = {"a": G - 2, "b": G - 1, "c": G}
        scene = {"held": None, "shown": 0, "planks": {}}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Расчёт в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def word(value):
            return "true" if value else "false"

        def tags():
            """Все подписи кадра: имя и число вишен у сундука, вишни парами, имя лампы, длины досок."""
            out = [{"at": [lamp_x + 0.5, lamp_top + 3.8], "text": "ans", "color": gold}]
            if scene["held"] is not None:
                out += [{"at": [chest + 0.5, 42.75], "text": "n", "color": gold},
                        {"at": [chest + 0.5, G], "items": [cherry], "count": scene["held"]}]
            for index in range(scene["shown"]):
                column, level = divmod(index, 2)
                out.append({"at": [grid + column + 0.5, G + 1 - 1.1 * level], "items": [cherry]})
            for name, length in scene["planks"].items():
                out.append({"at": [left + length + 1.2, plank_rows[name] + 0.75], "text": f"{name} = {length}",
                            "color": gold})
            return {"tags": out}

        def counted():
            """Сколько вишен в сундуке — по игре."""
            found = EP.machines(tim, [chest, G, chest, G])
            scene["held"] = int(((found.get((chest, G)) or {}).get("items") or {}).get(str(cherry), 0))
            return scene["held"]

        def answer(value, name):
            """Ответ — в лампу: рычаг под огоньком ставится по ответу; горит ли лампа, читается из игры."""
            ack = tim.act([{"setup": {"machine_set": [[lever[0], lever[1], {"on": bool(value)}]]}, "dur": 0},
                           {"wait": 0.35}])
            S.note(f"{name}: ответ", word(value), "лампа горит", lit(ack, lamp))
            if lit(ack, lamp) != bool(value):
                raise RuntimeError(f"{name}: ответ {word(value)}, а лампа {'горит' if lit(ack, lamp) else 'не горит'}")

        def measured():
            """Длины досок — по карте тайлов."""
            rows = PD.probe(tim, [left, G - 2, left + 7, G])
            return {name: sum(1 for tile in rows[index] if int(tile) == log) for index, name in enumerate("abc")}

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last = 0.0
            for second, action in steps:
                last = max(last + 0.25, second)
                until(last)
                action()
            until(S.dur[key] + pause)

        if cls.CHERRIES % 2 != 1 or (cls.CHERRIES + 1) % 2 != 0:
            raise RuntimeError("семь должно быть нечётным, восемь — чётным")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        S.note("тайлы у куста", PD.probe(tim, [368, G - 1, 372, G]))
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.3},
                 {"setup": {"build": [[chest, G, "Chest"]] + build}}, {"wait": 0.4},
                 {"setup": {"stock": [[chest, G, cherry, cls.CHERRIES]]}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        if counted() != cls.CHERRIES:
            raise RuntimeError(f"в сундуке {scene['held']} вишен, а нужно {cls.CHERRIES}")
        act(tags())
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Семь вишен встают парами: одна остаётся без пары.
        S.say(tim, "k01", pause=0.3)
        key = "t01"
        begin = at_phrase(S, key, "Ставь", 0.0)

        def pairs(count):
            scene["shown"] = count
            return tags()

        steps = [(begin + 0.45 * index, pairs(2 * (index + 1)), 0) for index in range(cls.CHERRIES // 2)]
        S.say(tim, key, pause=0.3, mid=steps)
        gap = grid + cls.CHERRIES // 2           # столбец вишни без пары: мигает пустое место над ней
        lone = {"glow": [{"id": "lone", "rect": [gap, G - 1, gap, G - 1], "t": 0.5, "to": 0.95, "sec": 0.3,
                          "pulse": True}]}
        S.say(tim, "k02", pause=0.3, mid=[(0.0, dict(pairs(cls.CHERRIES), **lone), 0)])

        # 2. Программа проверяет так же: остаток от деления на два сравнивает с нулём.
        held = scene["held"]
        code = {"id": "p", "at": [code_x, code_y], "lang": "pascal", "scale": 1, "cols": 26,
                "lines": [f"n := {held};", cls.PARITY[1]], "line": 1}
        memory = {"id": "m", "at": [code_x + 0.1, code_y + 2.9], "cell": [34, 12], "title": "память",
                  "head": ["n", "ans"], "cells": [[str(held), ""]], "tone": "screen"}
        key = "n01"
        shown = at_phrase(S, key, "Программа", -0.2)
        ack = S.say(tim, key, pause=0.3, mid=[(shown, {"code": [code], "board": [memory]}, 0),
                                              (at_phrase(S, key, "делит", -0.1), bar(2), 0),
                                              (at_phrase(S, key, "остаток", -0.3),
                                               calc(f"{held} mod 2 = {held % 2}"), 0)])
        frame_mark("проверка", ack, shown)       # кадр превью B — за секунду до метки: семь вишен, одна без пары
        key = "n02"
        verdict = dict(calc(f"{held % 2} = 0 — {'да' if held % 2 == 0 else 'нет'}"))
        stored = {"board": [{"id": "m", "set": [[0, 1, word(held % 2 == 0)]]}]}
        S.say(tim, key, pause=0.3, mid=[(at_phrase(S, key, "Сравнение", -0.2), verdict, 0),
                                        (at_phrase(S, key, "false", -0.3), dict(stored, **calc("")), 0)])
        answer(held % 2 == 0, "семь вишен")
        key = "n03"
        typed = {"code": [{"id": "p", "lines": [""] + [f"n := {held};", cls.PARITY[1]], "set": [[1, cls.KIND]],
                           "line": 0}],
                 "board": [{"id": "m", "at": [code_x + 0.1, code_y + 2.9 + 9.0 / 16.0]}]}
        typed_at = at_phrase(S, key, "переменная", -0.2)
        kind_at = max(typed_at + 1.0, at_phrase(S, key, "boolean", 0.0))
        on_at = max(kind_at + 1.0, at_phrase(S, key, "либо true", 0.0))
        off_at = max(on_at + 1.0, at_phrase(S, key, "либо false", 0.0))

        def lamp_shows(value):
            """Лампа показывает значение: рычаг под огоньком ставится в том же шаге, что и облачко Тима."""
            shown_as = "true — горит" if value else "false — не горит"
            return dict(calc(shown_as), machine_set=[[lever[0], lever[1], {"on": value}]])

        S.say(tim, key, pause=0.3, mid=[(typed_at, typed, 0), (kind_at, calc("boolean: true или false"), 0),
                                        (on_at, lamp_shows(True), 0), (off_at, lamp_shows(False), 0),
                                        (max(off_at + 1.2, S.dur[key] + 0.1), calc(""), 0)])
        answer(held % 2 == 0, "семь вишен, после показа лампы")

        # 3. Восьмая вишня: пара сложилась — ответ true, лампа горит.
        marked("восьмая")

        def eighth():
            """Кир подходит к сундуку, в сундук ложится ещё одна вишня; сколько их стало — читается из игры."""
            kir.soft([{"goto": [chest - 1, G], "max": 6}, {"face": 1}])
            tim.act([{"setup": {"stock": [[chest, G, cherry, 1]]}, "dur": 0}, {"wait": 0.2}])
            if counted() != cls.CHERRIES + 1:
                raise RuntimeError(f"в сундуке {scene['held']} вишен, а должно стать {cls.CHERRIES + 1}")
            scene["shown"] = scene["held"]
            fresh = dict(tags(), glow=[{"id": "lone", "cells": []}])
            fresh.update({"code": [{"id": "p", "set": [[2, f"n := {scene['held']};"]], "line": 2}],
                          "board": [{"id": "m", "set": [[0, 0, str(scene["held"])], [0, 1, ""]]}]})
            act(fresh)

        speak("k03", [(at_phrase(S, "k03", "добавить", 0.0), eighth)])
        held = scene["held"]
        key = "t02"

        def truth():
            marked("правда")                     # отсюда крючок: ответ true, лампа загорается
            verdict = calc(f"{held % 2} = 0 — {'да' if held % 2 == 0 else 'нет'}")
            act(dict({"board": [{"id": "m", "set": [[0, 1, word(held % 2 == 0)]]}]}, **verdict))
            answer(held % 2 == 0, "восемь вишен")

        # Ответ сравнения стоит в облачке до конца реплики и уходит перед кадром превью: в вертикальном кадре
        # Кир от сундука не отходит, и без этого кадр замирал бы до самых досок.
        speak(key, [(at_phrase(S, key, "Чётное", -0.2),
                     lambda: act(dict(bar(3), **calc(f"{held} mod 2 = {held % 2}")))),
                    (at_phrase(S, key, "Правда", -0.1), truth),
                    (S.dur[key] - 0.2, lambda: act(calc("")))], pause=0.5)
        if held % 2 != 0:
            raise RuntimeError("после восьмой вишни число должно быть чётным")
        kir.soft([{"goto": [int(spot["kir"]), G], "max": 6}, {"face": 1}])
        marked("лампа")                          # кадр превью A — через 0,6 с: восемь вишен, лампа горит
        tim.act([{"wait": 1.0}])

        # 4. Три доски: есть ли среди них две одинаковые? Три сравнения соединены словом or.
        marked("доски")
        table = {"id": "q", "at": [code_x + 2.0, code_y + 1.65], "cell": [40, 12],
                 "side": ["a = b", "a = c", "b = c", "ans"], "cells": [[""], [""], [""], [""]], "tone": "screen"}

        def cleared():
            """Вишни, сундук и память убраны; лампа гаснет; в листинге — сравнения досок."""
            scene.update(held=None, shown=0)
            fresh = dict(tags(), unstock=[[chest, G, cherry, 0]], glow=False)
            fresh.update({"code": [{"id": "p", "lines": cls.EQUAL, "line": 0}],
                          "board": [{"id": "m", "remove": True}, table],
                          "machine_set": [[lever[0], lever[1], {"on": False}]]})
            tim.act([{"setup": fresh, "dur": 0}, {"wait": 0.1}, {"setup": {"unbuild": [[chest, G]]}, "dur": 0}])
            kir.soft([{"goto": [int(spot["kir"]), G], "max": 6}, {"face": 1}])

        def plank(name):
            """Доска name ложится на место; её длина читается с карты тайлов и встаёт в подпись."""
            row, length = plank_rows[name], cls.PLANKS[name]
            tiles = [[left + index, row, log] for index in range(length)]
            tim.act([{"setup": {"set": tiles}, "dur": 0}, {"wait": 0.1}])
            scene["planks"][name] = measured()[name]
            act(tags())

        key = "n04"
        speak(key, [(0.2, cleared), (at_phrase(S, key, "среди трёх", -0.6), lambda: plank("c")),
                    (at_phrase(S, key, "трёх досок", -0.1), lambda: plank("b")),
                    (at_phrase(S, key, "две одинаковые", -0.3), lambda: plank("a"))])

        def compared(name, at):
            """Шаги реплики: три сравнения по длинам досок из игры и их «или»; лампа — по ответу."""
            sizes = scene["planks"]
            results = [sizes["a"] == sizes["b"], sizes["a"] == sizes["c"], sizes["b"] == sizes["c"]]
            steps = []
            for index, value in enumerate(results):
                fill = {"board": [{"id": "q", "set": [[index, 0, word(value)]], "row": index,
                                   "ink": [[row, 0, yes if results[row] else no] for row in range(index + 1)]}]}
                steps.append((at[0] + 0.5 * index, dict(bar(1 if index < 2 else 2), **fill), 0))
            total = any(results)
            paint = [[row, 0, yes if value else no] for row, value in enumerate(results + [total])]
            sum_up = {"board": [{"id": "q", "set": [[3, 0, word(total)]], "row": 3, "ink": paint}],
                      "machine_set": [[lever[0], lever[1], {"on": total}]], "glow": False}
            sum_up.update(calc(""))
            steps.append((max(at[0] + 1.6, at[1]), dict(bar(0), **sum_up), 0))
            S.note(f"{name}: доски", dict(sizes), "сравнения", results, "ответ", total)
            return steps, total

        key = "n05"
        steps, total = compared("первые доски",
                                (at_phrase(S, key, "соединяет", 0.0), at_phrase(S, key, "и ответ", 0.2)))
        sizes = scene["planks"]
        same = {"glow": [{"id": name, "rect": [left, plank_rows[name], left + sizes[name] - 1, plank_rows[name]],
                          "t": 0.5, "to": 0.9, "sec": 0.3, "pulse": True} for name in "ab"],
                "board": [{"id": "q", "row": 0}]}
        last = steps.pop()                       # ответ и лампа — после подсказки про равные доски
        hint_at = max(steps[-1][0] + 0.9, at_phrase(S, key, "хватит", 0.0))
        equal_at = max(hint_at + 1.0, at_phrase(S, key, "Первые две", 0.3))
        steps += [(hint_at, same, 0), (equal_at, calc(f"{sizes['a']} = {sizes['b']} — да"), 0),
                  (max(equal_at + 0.8, last[0]), last[1], 0)]
        S.say(tim, key, pause=0.2, mid=steps)
        if scene["planks"] != cls.PLANKS or total is not True:
            raise RuntimeError(f"доски {scene['planks']}, ответ {total}")
        answer(total, "доски 4, 4 и 6")
        tim.act([{"wait": 0.5}])

        def longer():
            """Доска «b» становится на клетку длиннее: одинаковых досок больше нет."""
            tim.act([{"setup": {"set": [[left + cls.PLANKS["b"], plank_rows["b"], log]]}, "dur": 0}, {"wait": 0.1}])
            scene["planks"].update(measured())
            act(dict(tags(), board=[{"id": "q", "set": [[row, 0, ""] for row in range(4)], "row": None}]))

        speak("k04", [(at_phrase(S, "k04", "пять", -0.2), longer)])
        key = "n06"
        steps, total = compared("вторые доски", (0.2, at_phrase(S, key, "и ответ", 0.2)))
        S.say(tim, key, pause=0.2, mid=steps)
        if total is not False or sorted(scene["planks"].values()) != [4, 5, 6]:
            raise RuntimeError(f"доски {scene['planks']}, ответ {total}")
        answer(total, "доски 4, 5 и 6")
        tim.act([{"wait": 0.6}])

        # 5. Вывод.
        marked("вывод")
        S.say(tim, "n07", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i44"] = I44


# ------------------------------------------------------------------ I48. ЦИКЛ WHILE: ДЕЛИМ ВЫЧИТАНИЕМ
class I48:
    """Как разделить, не умея делить: цикл while. В сундуке «a» двадцать три яблока; справа — пять сундуков
    для пирогов. Пока в «a» не меньше пяти яблок, повторяются две команды: отнять пять и посчитать круг.
    Яблоки переходят в сундуки по пять: четыре круга, в остатке три. Потом два вопроса Кира: если яблок сразу
    три, цикл не делает ни одного круга — проверка стоит перед командами; если стереть строку с вычитанием,
    условие не меняется и цикл крутится без конца. Яблоки перекладывает режиссёр, а что лежит в сундуках,
    после каждой команды читает из игры: «a» и «q» на табло — это яблоки в первом сундуке и число полных
    сундуков справа. В вечном цикле сундуки не меняются: счётчик растёт только на табло. Рисунок съёмки —
    листинг, табло памяти, подписи и облачко проверки у Тима."""

    SERIES = "informatics"
    TITLE = ("Как разделить, не умея делить?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ДЕЛИМ", "ВЫЧИТАНИЕМ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Листинг — слева вверху, табло памяти — справа от него. source — сундук «a», Кир стоит между ним
    # и сундуками пирогов (plates — первый из пяти) и поворачивается то к одному, то к другим.
    WIDE = {"tim": 359, "source": 362, "kir": 363, "plates": 364, "code": (356.0, 32.3), "memory": (362.6, 34.6)}
    TALL = {"tim": 360.5, "source": 362, "kir": 363, "plates": 364, "code": (360.6, 32.0), "memory": (367.0, 33.3)}
    APPLES = 23
    SHARE = 5
    PLATES = 5
    PROGRAM = ["q := 0;", "while a >= 5 do", "begin", "  a := a - 5;", "  q := q + 1", "end;"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, тут двадцать три яблока. На сколько пирогов по пять их хватит?"),
        "t01": ("t", "Делить не умею. Зато могу отнимать по пять, пока хватает!"),
        "n01": ("n", "Так работает цикл «while» — «пока». Пока в сундуке не меньше пяти яблок, повторяются "
                     "две команды: отнять пять и посчитать круг."),
        "n02": ("n", "Проверили условие, отняли пять, посчитали — первый круг."),
        "n03": ("n", "Второй круг."),             # у каждого круга своя реплика: слово звучит в начале круга
        "n04": ("n", "Третий."),
        "n05": ("n", "Четвёртый."),
        "n06": ("n", "Осталось три яблока. Три меньше пяти: условие ложно, и цикл закончился. Четыре пирога "
                     "и три яблока в остатке."),
        "k02": ("k", "Разделили — и ни разу не делили! А если яблок сразу три?"),
        "n07": ("n", "Проверка стоит перед командами. Условие ложно с самого начала — и цикл не делает "
                     "ни одного круга."),
        "k03": ("k", "А если стереть строку, где отнимают?"),
        "n08": ("n", "Тогда яблоки не убывают, условие всегда истинно, и цикл крутится без конца. "
                     "Это вечный цикл."),
        "t02": ("t", "Стой! Выключай!"),
        "n09": ("n", "Запомни. Цикл «while» повторяет команды, пока условие истинно. Проверка стоит перед "
                     "командами, а команды должны менять то, что проверяется."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Так работает цикл «вайл» — «пока». Пока в сундуке не меньше пяти яблок, повторяются "
               "две команды: отнять пять и посчитать круг.",
        "n09": "Запомни. Цикл «вайл» повторяет команды, пока условие истинно. Проверка стоит перед "
               "командами, а команды должны менять то, что проверяется.",
    }
    CUT = [("старт", 0, "цикл", 0, {"hold": 2.5}), ("цикл", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Двадцать три яблока по пять"), ("цикл", "Цикл while"), ("ноль", "Ни одного круга"),
                ("вечный", "Вечный цикл"), ("вывод", "Что запомнить")]
    HOOK = ("круг2", -12, 150)           # второй, третий и четвёртый круг: яблоки по пять уходят в сундуки
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n09", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("повторяет", "badge:?", "ПОКА УСЛОВИЕ ВЕРНО", "", 0, (255, 255, 255)),
            ("Проверка стоит", "badge:1", "ПРОВЕРКА — СНАЧАЛА", "", 0, (255, 255, 255)),
            ("должны менять", "bolt", "МЕНЯЙ УСЛОВИЕ!", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ДЕЛИМ", "ВЫЧИТАНИЕМ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ДЕЛИМ ВЫЧИТАНИЕМ!"],
        "hook_text_y": 0.03,
        "hook_say": "Отнимай, пока хватает!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ОТНИМАЙ, ПОКА ХВАТАЕТ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как работает цикл «пока». Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ДЕЛИМ", "ВЫЧИТАНИЕМ!"], "b": ["ОТНИМАЙ,", "ПОКА ХВАТАЕТ!"],
                   "sticker": "WHILE", "sticker_a": (0.5, 0.96), "sticker_b": (0.5, 0.96),
                   "sticker_shorts": (0.5, 0.62)},
        # Превью — сундуки крупно, ниже листинга: A — четыре сундука по пять и три яблока в остатке;
        # B — середина счёта, два круга из четырёх.
        "thumb_a_at": ("остаток", 0.6), "thumb_a_crop": (640, 495, 1.6),
        "thumb_b_at": ("круг3", -0.3), "thumb_b_crop": (640, 495, 1.6),
        "yt_title": "Как разделить, не умея делить? Цикл while | Мур-Глитч",
        "yt_alt": ["Делим вычитанием: как работает цикл while",
                   "Отнимай, пока хватает! Цикл «пока» в Паскале"],
        "yt_about": [
            "Двадцать три яблока, на пирог нужно пять. На сколько пирогов хватит? Тим делить не умеет — зато "
            "умеет отнимать по пять, пока хватает. Так работает цикл while: пока условие истинно, команды "
            "повторяются. Котики в игре «Мур-Глитч» проходят четыре круга и получают остаток, а потом "
            "проверяют два случая: когда цикл не делает ни одного круга и когда он не останавливается никогда.",
            "Сундуки и яблоки в ролике настоящие. Яблоки по пять перекладываем мы, за кадром, и после каждой "
            "команды считаем их по игре: числа на табло — это то, что лежит в сундуках. В вечном цикле "
            "яблоки не трогаем: там счётчик растёт только на табло. Листинг и табло мы нарисовали.",
        ],
        "yt_remember": ["while повторяет команды, пока условие истинно;",
                        "проверка стоит перед командами: кругов может не быть вовсе;",
                        "команды в цикле должны менять то, что проверяется;",
                        "иначе получится вечный цикл."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "цикл while", "цикл пока", "цикл с предусловием", "вечный цикл", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: раздели вычитанием тридцать на семь. Сколько кругов сделает цикл и что "
                   "останется? Считай круги на пальцах.",
        "yt_shorts": "Делим вычитанием! Цикл while",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        apple = I["APPLE"]
        gold = "#FFD86E"
        source = spot["source"]
        plates = [spot["plates"] + index for index in range(cls.PLATES)]
        scene = {"a": 0, "q": 0, "full": [], "spin": 0}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Проверка условия в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def check(value):
            fits = value >= cls.SHARE
            return dict(bar(2), **calc(f"{value} >= {cls.SHARE} — {'да' if fits else 'нет'}")), fits

        def show(board=True, hold=0.0):
            """Прочитать сундуки и обновить кадр: яблоки в «a», сундуки пирогов, а на табло — «a» и «q».
            «q» — число сундуков справа, где лежит ровно порция. hold — пауза после шага, в том же батче."""
            found = EP.machines(tim, [source, G, plates[-1], G])

            def held(x):
                return int(((found.get((x, G)) or {}).get("items") or {}).get(str(apple), 0))

            scene["a"] = held(source)
            scene["full"] = [held(x) for x in plates]
            scene["q"] = sum(1 for count in scene["full"] if count == cls.SHARE)
            tags = [{"at": [source + 0.5, 42.75], "text": "a", "color": gold},
                    {"at": [source + 0.5, G], "items": [apple], "count": scene["a"]}]
            tags += [{"at": [x + 0.5, 42.75], "text": str(index + 1), "color": gold} for index, x in enumerate(plates)]
            tags += [{"at": [x + 0.5, G], "items": [apple], "count": count}
                     for x, count in zip(plates, scene["full"]) if count]
            setup = {"tags": tags}
            if board:
                setup["board"] = [{"id": "m", "set": [[0, 0, str(scene["a"])], [0, 1, str(scene["q"])]]}]
            tim.act([{"setup": setup, "dur": 0}] + ([{"wait": hold}] if hold else []))

        def minus(hold=0.0):
            """Первая команда круга: отнять порцию из «a» (Кир поворачивается к сундуку). Облачко проверки ещё
            стоит: оно успевает дописаться. После команды сундуки читаются из игры."""
            before = scene["a"]
            kir.soft([{"face": -1}])
            tim.act([{"setup": dict(bar(4), unstock=[[source, G, apple, cls.SHARE]]), "dur": 0}, {"wait": 0.1}])
            show(hold=hold)
            if scene["a"] != before - cls.SHARE:
                raise RuntimeError(f"в «a» {scene['a']} яблок, а после вычитания должно быть {before - cls.SHARE}")

        def count(hold=0.0):
            """Вторая команда круга: порция ложится в очередной сундук — круг посчитан. Сундуки читаются из игры."""
            index = scene["q"]
            kir.soft([{"face": 1}])
            tim.act([{"setup": dict(bar(5), stock=[[plates[index], G, apple, cls.SHARE]], **calc("")), "dur": 0},
                     {"wait": 0.1}])
            show(hold=hold)
            if scene["q"] != index + 1:
                raise RuntimeError(f"полных сундуков {scene['q']}, а кругов прошло {index + 1}")

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last = 0.0
            for second, action in steps:
                last = max(last + 0.25, second)
                until(last)
                action()
            until(S.dur[key] + pause)

        laps, rest = divmod(cls.APPLES, cls.SHARE)
        if (laps, rest) != (4, 3) or laps >= cls.PLATES:
            raise RuntimeError("двадцать три на пять — четыре круга и три в остатке, пятый сундук остаётся пустым")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.3},
                 {"setup": {"build": [[x, G, "Chest"] for x in [source] + plates]}}, {"wait": 0.4},
                 {"setup": {"stock": [[source, G, apple, cls.APPLES]]}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        show(board=False)
        if scene["a"] != cls.APPLES:
            raise RuntimeError(f"в сундуке «a» {scene['a']} яблок, а нужно {cls.APPLES}")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Двадцать три яблока по пять: делить не будем — будем отнимать, пока хватает.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.3)
        listing = {"code": [{"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 17,
                             "lines": cls.PROGRAM, "line": 0}],
                   "board": [{"id": "m", "at": list(spot["memory"]), "cell": [30, 12], "title": "память",
                              "head": ["a", "q"], "cells": [[str(scene["a"]), ""]], "tone": "screen"}]}
        key = "n01"
        shown = 0.3
        check_at = max(shown + 0.4, at_phrase(S, key, "Пока в сундуке", 0.0))
        clear_at = max(check_at + 0.8, at_phrase(S, key, "повторяются", -0.2))
        body_at = max(clear_at + 0.4, at_phrase(S, key, "две команды", 0.0))
        minus_at = max(body_at + 0.4, at_phrase(S, key, "отнять пять", -0.1))
        count_at = max(minus_at + 0.4, at_phrase(S, key, "посчитать", -0.1))
        # Тим читает листинг вслух про себя: что значит условие и что такое круг. Облачко каждый раз новое.
        reading = dict(bar(2), **calc(f"a >= {cls.SHARE} — не меньше пяти"))
        ack = S.say(tim, key, pause=0.3, mid=[(shown, listing, 0), (check_at, reading, 0), (clear_at, calc(""), 0),
                                              (body_at, calc("две команды — один круг"), 0),
                                              (minus_at, bar(4), 0), (count_at, bar(5), 0),
                                              (max(count_at + 0.6, S.dur[key] + 0.1),
                                               dict(bar(1), **calc("")), 0)])
        frame_mark("цикл", ack, shown)
        act({"board": [{"id": "m", "set": [[0, 1, "0"]]}]})

        # 2. Четыре круга: проверка — отнять — посчитать. Первый круг идёт по словам диктора; у остальных своя
        #    короткая реплика, и слово «третий» звучит в начале третьего круга, а не раньше.
        def looked(hold=0.0):
            setup, fits = check(scene["a"])
            tim.act([{"setup": setup, "dur": 0}] + ([{"wait": hold}] if hold else []))
            return fits

        def begun(name, hold=0.0):
            marked(name)
            if not looked(hold):
                raise RuntimeError(f"{name}: яблок {scene['a']}, а круг должен был начаться")

        def round_(name):
            begun(name, hold=0.5)                # облачко проверки успевает дописаться
            minus(hold=0.12)
            count(hold=0.12)

        key = "n02"
        speak(key, [(0.1, lambda: begun("круг1")), (at_phrase(S, key, "отняли", -0.1), minus),
                    (at_phrase(S, key, "посчитали", -0.1), count)])
        for number, key in ((2, "n03"), (3, "n04"), (4, "n05")):
            speak(key, [(0.0, lambda number=number: round_(f"круг{number}"))], pause=0.1)
        key = "n06"

        def stopped():
            if looked():
                raise RuntimeError(f"яблок {scene['a']}: цикл должен был закончиться")

        def result():
            """Сундуки пирогов подсвечены, а в облачке Тима — то же деление школьной записью (числа — по игре)."""
            pies = {"id": "pies", "rect": [plates[0], G, plates[laps - 1], G], "t": 0.5, "to": 0.85, "sec": 0.3,
                    "pulse": True}
            divided = f"{cls.APPLES} : {cls.SHARE} = {scene['q']}, остаток {scene['a']}"
            act(dict({"glow": [pies]}, **calc(divided)))

        speak(key, [(at_phrase(S, key, "Три меньше", -0.2), stopped),
                    (at_phrase(S, key, "цикл закончился", -0.1), lambda: act(dict(bar(6), **calc("")))),
                    (at_phrase(S, key, "Четыре пирога", 0.0), result),
                    (at_phrase(S, key, "и три", 0.0),
                     lambda: act({"glow": [{"id": "pies", "cells": []},
                                           {"id": "rest", "rect": [source, G, source, G], "t": 0.5, "to": 0.15,
                                            "sec": 0.3, "pulse": True}]})),
                    (S.dur[key] - 0.1, lambda: act(calc("")))], pause=0.4)     # к кадру превью облачка нет
        S.note("после цикла: в «a»", scene["a"], "полных сундуков", scene["q"], "сундуки", scene["full"])
        if (scene["q"], scene["a"]) != (laps, rest):
            raise RuntimeError(f"после цикла кругов {scene['q']}, в остатке {scene['a']}")
        act({"glow": False, **bar(0)})
        marked("остаток")                        # кадр превью A — через 0,6 с: четыре сундука по пять и три яблока
        tim.act([{"wait": 0.9}])

        # 3. Яблок сразу три: проверка стоит перед командами — ни одного круга.
        marked("ноль")
        kir.soft([{"face": -1}])

        def emptied():
            """Сундуки пирогов пусты, в «a» остались три яблока: с них программа начнёт заново."""
            tim.act([{"setup": {"unstock": [[x, G, apple, 0] for x in plates]}, "dur": 0}, {"wait": 0.1}])
            show()

        speak("k02", [(at_phrase(S, "k02", "А если", 0.0), emptied)])
        key = "n07"
        speak(key, [(0.2, lambda: act(bar(1))), (at_phrase(S, key, "Условие ложно", -0.3), stopped),
                    (at_phrase(S, key, "ни одного", -0.2), lambda: act(dict(bar(6), **calc(""))))], pause=0.4)
        if (scene["q"], scene["a"]) != (0, rest):
            raise RuntimeError(f"цикл без кругов: кругов {scene['q']}, в «a» {scene['a']}")
        act(bar(0))

        # 4. Строка с вычитанием стёрта: условие не меняется — цикл не останавливается.
        marked("вечный")
        key = "k03"

        def erased():
            """В «a» снова двадцать три яблока; строка «a := a - 5» стёрта."""
            tim.act([{"setup": {"stock": [[source, G, apple, cls.APPLES - scene["a"]]]}, "dur": 0}, {"wait": 0.1}])
            show()
            act({"code": [{"id": "p", "set": [[4, ""]], "line": 0}]})

        speak(key, [(at_phrase(S, key, "стереть", 0.0), erased)])
        if scene["a"] != cls.APPLES:
            raise RuntimeError(f"в «a» {scene['a']} яблок, а нужно снова {cls.APPLES}")
        key = "n08"
        yes = f"{scene['a']} >= {cls.SHARE} — "
        if not check(scene["a"])[1]:
            raise RuntimeError(f"яблок {scene['a']}: условие вечного цикла должно быть истинным")

        def spin(turns, pace, note=None):
            """Вечный цикл: проверка всегда «да», счётчик растёт только на табло — сундуки не меняются.
            Облачко проверки ставится один раз на серию кругов: если ставить его каждый круг, текст не успевает
            дописаться и мигает. Без note облачко не трогается — в нём слова Тима."""
            steps = []
            for turn in range(turns):
                scene["spin"] += 1
                counted = {"board": [{"id": "m", "set": [[0, 1, str(scene["spin"])]]}]}
                looked_at = dict(bar(2), **calc(note)) if note and turn == 0 else bar(2)
                steps += [{"setup": looked_at, "dur": 0}, {"wait": pace},
                          {"setup": dict(bar(5), **counted), "dur": 0}, {"wait": pace}]
            tim.act(steps)

        def heated():
            """Сундук «a» мигает: яблоки в нём не убывают. Цикл идёт дальше."""
            act({"glow": [{"id": "same", "rect": [source, G, source, G], "t": 0.5, "to": 0.95, "sec": 0.3,
                           "pulse": True}]})
            spin(2, 0.4, yes + "опять да")

        speak(key, [(0.1, lambda: spin(2, 0.4, yes + "да")), (at_phrase(S, key, "условие всегда", -0.2), heated),
                    (at_phrase(S, key, "крутится", -0.2), lambda: spin(4, 0.22, yes + "и снова да")),
                    (at_phrase(S, key, "Это вечный", 0.0), lambda: spin(3, 0.2, "да, да, да…"))], pause=0.1)
        speak("t02", [(0.0, lambda: spin(3, 0.18)),
                      (at_phrase(S, "t02", "Выключай", 0.2), lambda: act(dict(bar(0), glow=False)))], pause=0.5)
        show(board=False)
        S.note("после вечного цикла: в «a»", scene["a"], "сундуки", scene["full"])
        if scene["a"] != cls.APPLES or any(scene["full"]):
            raise RuntimeError("в вечном цикле сундуки не должны были измениться")

        # 5. Вывод.
        marked("вывод")
        S.say(tim, "n09", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i48"] = I48


# ------------------------------------------------------------------ I49. ЦИКЛ REPEAT: НА КАКОЙ ДЕНЬ
class I49:
    """На какой день получится: цикл repeat. Перед Киром каменная стена в шесть блоков. В первый день он
    прокапывает один блок, каждый следующий день — на блок больше. Цикл repeat прибавляет день, копает и только
    потом проверяет, пройдена ли стена: день первый — один блок, второй — три, третий — шесть, выход. Потом
    рядом встаёт та же программа с while: у неё проверка в начале, а у repeat — в конце, поэтому repeat делает
    хотя бы один круг, даже если стены нет. Блоки стены убирает режиссёр, Кир идёт в тоннель сам; длину
    тоннеля после каждого дня режиссёр читает с карты тайлов — это и есть «s» на табло. Рисунок съёмки —
    листинги, табло памяти, номера блоков под полом, подпись дня и облачко проверки у Тима. Задача
    из плана про десятую часть заменена: дробные блоки в игре не выкопать."""

    SERIES = "informatics"
    TITLE = ("На какой день получится?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("КАЖДЫЙ ДЕНЬ", "ЧУТЬ БОЛЬШЕ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # wall — левый столбец стены (она в шесть блоков, тоннель — в два ряда: котику нужно два ряда высоты).
    # Листинг repeat — слева вверху, табло памяти — справа от него; листинг while встаёт ещё правее
    # (в вертикальном кадре — на место табло памяти). note — табло «стены нет» под вторым листингом:
    # координата — левый край клеток, подписи строк стоят ещё левее.
    # screen — экран листинга в широком кадре: справа от листинга, над табло памяти. Под листингом он
    # попадал бы в кадр превью чёрным углом.
    WIDE = {"tim": 359, "kir": 361, "wall": 363, "code": (356.0, 32.3), "memory": (362.6, 34.6),
            "second": (366.8, 32.3), "note": (369.2, 37.25), "screen": (362.6, 32.3)}
    TALL = {"tim": 360.5, "kir": 362, "wall": 363, "code": (360.0, 32.0), "memory": (366.2, 33.3),
            "second": (365.6, 32.0), "note": (367.5, 36.8)}
    THICK = 6
    REPEAT = ["d := 0; s := 0;", "repeat", "  d := d + 1;", "  s := s + d", "until s >= 6;", "writeln(d)"]
    WHILE = ["d := 0; s := 0;", "while s < 6 do", "begin", "  d := d + 1;", "  s := s + d", "end;", "writeln(d)"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, за стеной выход! Сегодня копаю блок, завтра — два, потом — три."),
        "t01": ("t", "Стена — шесть блоков. На какой день пройдёшь? Посчитаем циклом!"),
        "n01": ("n", "Цикл «repeat» повторяет команды до тех пор, пока условие не станет истинным: прибавить "
                     "день, прокопать блоки — и проверить."),
        "n02": ("n", "День первый: один блок. Мало."),      # у каждого дня своя реплика: слова идут с делом
        "n03": ("n", "День второй: ещё два, всего три. Мало."),
        "n04": ("n", "День третий: ещё три."),
        "n05": ("n", "Шесть из шести: условие истинно, и цикл закончился. Ответ — на третий день."),
        "k02": ("k", "Прошёл! А циклом «while» так можно?"),
        "n06": ("n", "Можно. Только у «while» проверка стоит в начале, а у «repeat» — в конце."),
        "t02": ("t", "Значит, «repeat» хоть раз да копнёт — даже если стены нет!"),
        "n07": ("n", "Запомни. Цикл «repeat» повторяет команды, пока условие не станет истинным. Проверка "
                     "стоит после команд, поэтому один круг будет всегда."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Цикл «рипит» повторяет команды до тех пор, пока условие не станет истинным: прибавить "
               "день, прокопать блоки — и проверить.",
        "k02": "Прошёл! А циклом «вайл» так можно?",
        "n06": "Можно. Только у «вайл» проверка стоит в начале, а у «рипит» — в конце.",
        "t02": "Значит, «рипит» хоть раз да копнёт — даже если стены нет!",
        "n07": "Запомни. Цикл «рипит» повторяет команды, пока условие не станет истинным. Проверка "
               "стоит после команд, поэтому один круг будет всегда.",
    }
    CUT = [("старт", 0, "цикл", 0, {"hold": 2.5}), ("цикл", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Стена в шесть блоков"), ("цикл", "Цикл repeat"), ("день1", "Три дня"),
                ("сравнение", "Repeat и while"), ("вывод", "Что запомнить")]
    HOOK = ("день2", -10, 150)           # второй день и начало третьего: Кир копает всё дальше
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n07", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("повторяет", "badge:?", "ДО ТЕХ ПОР, ПОКА НЕ", "", 0, (255, 255, 255)),
            ("Проверка", "badge:2", "ПРОВЕРКА — В КОНЦЕ", "", 0, (255, 255, 255)),
            ("один круг", "badge:1", "ОДИН КРУГ — ВСЕГДА", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["КАЖДЫЙ ДЕНЬ", "ЧУТЬ БОЛЬШЕ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["КАЖДЫЙ ДЕНЬ ЧУТЬ БОЛЬШЕ!"],
        "hook_text_y": 0.03,
        "hook_say": "Сегодня блок, завтра два… А когда пройду стену?",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "НА ТРЕТИЙ ДЕНЬ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как работает цикл «рипит». Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["КАЖДЫЙ ДЕНЬ", "ЧУТЬ БОЛЬШЕ!"], "b": ["НА КАКОЙ ДЕНЬ", "ПОЛУЧИТСЯ?"],
                   "sticker": "REPEAT", "sticker_a": (0.5, 0.96), "sticker_b": (0.5, 0.96),
                   "sticker_shorts": (0.5, 0.56), "lines_y_a": 0.13, "lines_y_b": 0.13},
        # Превью — стена и тоннель крупно, ниже листинга: A — середина пути, Кир в тоннеле; B — стена пройдена.
        "thumb_a_at": ("день3", 0.45), "thumb_a_crop": (733, 495, 1.6),
        "thumb_b_at": ("выход", 0.8), "thumb_b_crop": (733, 495, 1.6),
        "yt_title": "На какой день получится? Цикл repeat | Мур-Глитч",
        "yt_alt": ["Каждый день чуть больше: как работает цикл repeat",
                   "Repeat и while: чем отличаются два цикла"],
        "yt_about": [
            "Перед Киром стена в шесть блоков. В первый день он прокапывает один блок, а каждый следующий "
            "день — на блок больше. На какой день он пройдёт стену? Считает цикл repeat: прибавить день, "
            "прокопать блоки — и только потом проверить, не пора ли остановиться. Котики в игре «Мур-Глитч» "
            "проходят цикл по шагам и сравнивают его с циклом while.",
            "Стена в ролике настоящая, Кир идёт в тоннель сам. Блоки стены убираем мы, за кадром, а длину "
            "тоннеля после каждого дня считаем по карте игры: число «s» на табло — это она. Листинги и табло "
            "мы нарисовали.",
        ],
        "yt_remember": ["repeat повторяет команды до тех пор, пока условие не станет истинным;",
                        "проверка стоит после команд;",
                        "поэтому один круг цикл сделает всегда;",
                        "у while проверка в начале: кругов может не быть вовсе."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "цикл repeat", "repeat until", "цикл с постусловием", "цикл while", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: стена — десять блоков, правило то же: день — блок, потом на блок больше. "
                   "На какой день Кир её пройдёт? Запиши по дням, сколько блоков прокопано всего.",
        "yt_shorts": "Каждый день чуть больше! Цикл repeat",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        stone, air = T["STONE"], T["AIR"]
        gold = "#FFD86E"
        wall = spot["wall"]
        scene = {"d": 0, "s": 0}
        # Номера блоков — подписи под полом: по ним видно, сколько прокопано.
        numbers = [{"at": [wall + index + 0.5, 42.75], "text": str(index + 1), "color": gold}
                   for index in range(cls.THICK)]

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Проверка условия в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def put(column, value):
            return {"board": [{"id": "m", "set": [[0, column, str(value)]]}]}

        def tunnel():
            """Длина тоннеля по карте тайлов: сколько столбцов стены открыто в оба ряда."""
            rows = PD.probe(tim, [wall, G - 1, wall + cls.THICK - 1, G])
            return sum(1 for upper, lower in zip(rows[0], rows[1]) if int(upper) == air and int(lower) == air)

        def checked():
            """Проверка «s >= 6» в облачке Тима; возвращает, истинно ли условие."""
            done = scene["s"] >= cls.THICK
            act(dict(bar(5), **calc(f"{scene['s']} >= {cls.THICK} — {'да' if done else 'нет'}")))
            return done

        def day(pace):
            """Один круг цикла: прибавить день, прокопать столько блоков, какой сегодня день, — и проверить.
            Кир идёт в тоннель за каждым убранным блоком; длина тоннеля читается с карты."""
            scene["d"] += 1
            label = {"at": [wall + cls.THICK / 2.0, G - 2.35], "text": f"день {scene['d']}", "color": gold}
            act(dict(bar(3), tags=numbers + [label], **put(0, scene["d"]), **calc("")))
            tim.act([{"wait": pace}])
            act(bar(4))
            for _block in range(scene["d"]):
                x = wall + scene["s"]
                tim.act([{"setup": {"set": [[x, G - 1, air], [x, G, air]]}, "dur": 0}, {"wait": 0.1}])
                scene["s"] += 1
                kir.soft([{"goto": [x, G], "max": 3}, {"face": 1}])
            if tunnel() != scene["s"]:
                raise RuntimeError(f"день {scene['d']}: тоннель {tunnel()} блоков, а по программе — {scene['s']}")
            act(put(1, scene["s"]))
            tim.act([{"wait": pace}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last = 0.0
            for second, action in steps:
                last = max(last + 0.25, second)
                until(last)
                action()
            until(S.dur[key] + pause)

        if (1 + 2 + 3, cls.THICK) != (6, 6):
            raise RuntimeError("стена должна кончиться ровно на третий день")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        bricks = [[wall + column, row, stone] for column in range(cls.THICK) for row in (G - 2, G - 1, G)]
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.3},
                 {"setup": {"set": bricks}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        if tunnel() != 0:
            raise RuntimeError("стена должна быть целой")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Стена в шесть блоков; каждый день — на блок больше. На какой день Кир её пройдёт?
        S.say(tim, "k01", pause=0.3)
        program = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 16,
                   "lines": cls.REPEAT, "line": 0}
        if "screen" in spot:
            program.update(screen_at=list(spot["screen"]), screen_cols=8)
        listing = {"code": [program],
                   "board": [{"id": "m", "at": list(spot["memory"]), "cell": [30, 12], "title": "память",
                              "head": ["d", "s"], "cells": [["0", "0"]], "tone": "screen"}]}
        def opened():
            act(listing)
            marked("цикл")

        key = "t01"
        speak(key, [(at_phrase(S, key, "шесть блоков", -0.1), lambda: act({"tags": numbers})),
                    (at_phrase(S, key, "Посчитаем", -0.1), opened)])
        key = "n01"
        loop_at = max(0.8, at_phrase(S, key, "повторяет", -0.1))
        until_at = max(loop_at + 0.6, at_phrase(S, key, "до тех пор", -0.2))
        plus_at = max(until_at + 1.2, at_phrase(S, key, "прибавить", -0.1))
        dig_at = max(plus_at + 0.5, at_phrase(S, key, "прокопать", -0.1))
        test_at = max(dig_at + 0.5, at_phrase(S, key, "и проверить", 0.0))

        def to_wall():
            """На словах «прокопать блоки» Кир подходит к стене."""
            act(bar(4))
            kir.soft([{"goto": [wall - 1, G], "max": 4}, {"face": 1}])

        # Тим читает листинг про себя: что значит until и что лежит в переменных. Облачко каждый раз новое.
        speak(key, [(loop_at, lambda: act(bar(2))),
                    (until_at, lambda: act(dict(bar(5), **calc("until — до тех пор, пока не…")))),
                    (plus_at - 0.7, lambda: act(calc(""))),
                    (plus_at - 0.2, lambda: act(dict(bar(3), **calc("d — день, s — блоки")))),
                    (dig_at, to_wall), (test_at, lambda: act(dict(bar(5), **calc(""))))])

        # 2. Три дня: прибавить день, прокопать, проверить. У каждого дня своя реплика.
        def dug(name, pace):
            marked(name)
            day(pace)

        def not_yet():
            if checked():
                raise RuntimeError(f"тоннель {scene['s']} блоков: цикл не должен был закончиться")

        key = "n02"
        speak(key, [(0.1, lambda: dug("день1", 0.35)), (at_phrase(S, key, "Мало", -0.1), not_yet)])
        key = "n03"
        speak(key, [(0.0, lambda: dug("день2", 0.2)), (at_phrase(S, key, "Мало", -0.1), not_yet)])
        speak("n04", [(0.0, lambda: dug("день3", 0.2))], pause=0.2)
        key = "n05"

        def finished():
            if not checked():
                raise RuntimeError(f"тоннель {scene['s']} блоков: цикл должен был закончиться")

        def answered():
            act(dict(bar(6, screen=[], type=str(scene["d"])), **calc("")))
            kir.soft([{"goto": [wall + cls.THICK, G], "max": 4}, {"face": -1}])
            marked("выход")                      # кадр превью B — через 0,8 с: стена пройдена, Кир снаружи

        speak(key, [(0.2, finished), (at_phrase(S, key, "цикл закончился", -0.1), lambda: act(calc(""))),
                    (at_phrase(S, key, "Ответ", -0.2), answered)], pause=0.5)
        S.note("после цикла: дней", scene["d"], "тоннель по карте", tunnel())
        if (scene["d"], tunnel()) != (3, cls.THICK):
            raise RuntimeError(f"после цикла дней {scene['d']}, тоннель {tunnel()}")
        act(bar(0))
        S.say(tim, "k02", pause=0.3)

        # 3. Та же программа с while: проверка в начале. Repeat делает хотя бы один круг.
        marked("сравнение")
        second = {"code": [{"id": "w", "at": list(spot["second"]), "lang": "pascal", "scale": 1, "cols": 16,
                            "lines": cls.WHILE, "line": 2}]}
        if portrait:
            second["board"] = [{"id": "m", "remove": True}]
        key = "n06"
        top_at = max(0.6, at_phrase(S, key, "у «while»", -0.2))
        end_at = max(top_at + 1.6, at_phrase(S, key, "а у «repeat»", 0.0))
        S.say(tim, key, pause=0.3, mid=[(top_at, dict(second, tags=[], **calc("while: проверка — в начале")), 0),
                                        (end_at - 0.35, calc(""), 0),
                                        (end_at, dict(bar(5), **calc("repeat: проверка — в конце")), 0),
                                        (max(end_at + 1.4, S.dur[key] - 0.1), calc(""), 0)])

        def note(count):
            """Табло «если стены нет»: первые count строк; вторая строка встаёт под первой."""
            return {"board": [{"id": "n", "at": list(spot["note"]), "cell": [40, 12], "title": "если стены нет",
                               "side": ["repeat", "while"][:count], "cells": [["1 круг"], ["0 кругов"]][:count],
                               "tone": "screen"}]}

        key = "t02"
        once_at = at_phrase(S, key, "хоть раз", -0.2)
        none_at = max(once_at + 1.0, at_phrase(S, key, "даже если", 0.0))
        both = {"code": [{"id": "p", "line": 5}, {"id": "w", "line": 2}]}
        S.say(tim, key, pause=0.4, mid=[(once_at, dict(bar(4), **note(1)), 0), (none_at, dict(both, **note(2)), 0)])

        # 4. Вывод.
        marked("вывод")
        S.say(tim, "n07", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i49"] = I49


# ------------------------------------------------------------------ I50. ЦИКЛ FOR: ДЕСЯТЬ УДВОЕНИЙ
class I50:
    """Как из одного гриба сделать тысячу: цикл for. В сундуке «x» один гриб; программа десять раз подряд
    удваивает их число. Счётчик «i» на табло идёт сам, от одного до десяти; грибы в сундуке настоящие —
    после каждого круга режиссёр читает из игры, сколько их стало: 2, 4, 8 … 1024. Пока грибов не больше
    шестнадцати, рядом с сундуком они стоят значками; дальше остаётся число. Потом та же программа считает
    другую степень: тройка и четыре круга — восемьдесят один. Грибы докладывает режиссёр. Рисунок съёмки —
    листинг, табло памяти, значки, число над сундуком и облачко с расчётом Тима. «Гриб» в кадре — красная
    шляпка гриба: они лежат стопками по девяносто девять, и тысяча входит в один сундук. В плане серии были
    рыбки, но рыбки в игре — деньги; яблоки тоже не подошли: в стопке их тридцать, в сундук входит 720."""

    SERIES = "informatics"
    TITLE = ("Как из одного гриба сделать тысячу?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ДЕСЯТЬ УДВОЕНИЙ —", "ТЫСЯЧА!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Листинг — слева вверху, табло памяти — справа от него. chest — сундук «x»; значки грибов стоят сеткой
    # правее него: grid — левый столбец, cols — сколько значков в ряду.
    WIDE = {"tim": 359, "kir": 361, "chest": 363, "grid": 365, "cols": 8, "code": (356.0, 32.3),
            "memory": (363.2, 34.6), "cell": 30}
    TALL = {"tim": 360.5, "kir": 362, "chest": 363, "grid": 365, "cols": 4, "code": (360.6, 32.0),
            "memory": (367.6, 33.3), "cell": 26}
    ICONS = 16                           # до стольких грибов они стоят значками
    FIRST = (2, 10)                      # основание и число повторов
    SECOND = (3, 4)
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, у меня один гриб. А если его удваивать — много выйдет?"),
        "t01": ("t", "Проверим! Удвоим десять раз подряд — круги посчитает цикл."),
        "n01": ("n", "Когда число повторов известно заранее, берут цикл «for». Счётчик «i» сам идёт от одного "
                     "до десяти."),
        "n02": ("n", "Первый круг — два гриба. Второй — четыре. Третий — восемь. Четвёртый — шестнадцать."),
        "n03": ("n", "Дальше — быстрее: тридцать два, шестьдесят четыре, сто двадцать восемь…"),
        "n04": ("n", "И десятый круг: тысяча двадцать четыре!"),      # звучит, когда идёт десятый круг
        "k02": ("k", "Из одного гриба — тысяча двадцать четыре?! Вот это урожай!"),
        "n05": ("n", "Та же программа считает и другое. Меняем двойку на тройку, а десять кругов — на четыре."),
        "n06": ("n", "Четыре круга — и выходит восемьдесят одно!"),
        "t02": ("t", "Счётчик сам считал круги — я ни разу не сбился!"),
        "n07": ("n", "Запомни. Цикл «for» повторяет команду заданное число раз. Счётчик меняется сам — "
                     "от первого значения до последнего."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Когда число повторов известно заранее, берут цикл «фор». Счётчик «и» сам идёт от одного "
               "до десяти.",
        "n07": "Запомни. Цикл «фор» повторяет команду заданное число раз. Счётчик меняется сам — "
               "от первого значения до последнего.",
    }
    CUT = [("старт", 0, "цикл", 0, {"hold": 2.5}), ("цикл", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Один гриб и десять удвоений"), ("цикл", "Цикл for"), ("быстрее", "До тысячи"),
                ("степень", "Другая степень"), ("вывод", "Что запомнить")]
    HOOK = ("быстрее", 10, 150)          # счётчик бежит сам: 32, 64, 128 … 1024
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n07", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("повторяет", "badge:10", "ЗАДАННОЕ ЧИСЛО РАЗ", "", 0, (255, 255, 255)),
            ("Счётчик", "badge:i", "СЧЁТЧИК ИДЁТ САМ", "", 0, (255, 255, 255)),
            ("от первого", "bulb", "ОТ И ДО — ЗАРАНЕЕ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ДЕСЯТЬ УДВОЕНИЙ —", "ТЫСЯЧА!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ДЕСЯТЬ УДВОЕНИЙ — ТЫСЯЧА!"],
        "hook_text_y": 0.03,
        "hook_say": "Из одного гриба — тысяча двадцать четыре!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ДЕСЯТЬ УДВОЕНИЙ — ТЫСЯЧА!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как работает цикл «фор». Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Обложка Shorts берёт строки «a»: первая строка там не длиннее второй, иначе крупная вторая строка
        # наезжает на мелкую первую.
        "thumbs": {"a": ["ОДИН ГРИБ —", "СТАНЕТ ТЫСЯЧА!"], "b": ["ДЕСЯТЬ УДВОЕНИЙ —", "ТЫСЯЧА!"],
                   "sticker": "FOR", "sticker_a": (0.5, 0.96), "sticker_b": (0.5, 0.96),
                   "sticker_shorts": (0.5, 0.56), "lines_y_a": 0.13, "lines_y_b": 0.13},
        # Превью — сундук и грибы крупно, ниже листинга: A — шестнадцать грибов значками; B — в сундуке 1024.
        "thumb_a_at": ("быстрее", -0.4), "thumb_a_crop": (700, 495, 1.6),
        "thumb_b_at": ("тысяча", 0.8), "thumb_b_crop": (700, 495, 1.6),
        "yt_title": "Как из одного гриба сделать тысячу? Цикл for | Мур-Глитч",
        "yt_alt": ["Десять удвоений — тысяча! Как работает цикл for",
                   "Счётчик идёт сам: цикл for в Паскале"],
        "yt_about": [
            "У Кира один гриб. Что будет, если удвоить его десять раз подряд? Считает цикл for: он повторяет "
            "команду заданное число раз, а счётчик кругов меняет сам. Котики в игре «Мур-Глитч» смотрят, как "
            "растёт число грибов в сундуке — два, четыре, восемь… — и на десятом круге получают тысячу "
            "двадцать четыре. А потом та же программа считает другую степень.",
            "Грибы в сундуке настоящие — это красные шляпки из грибного леса: после каждого круга мы читаем "
            "из игры, сколько их стало. Докладываем грибы мы, за кадром. Листинг, табло и значки грибов "
            "мы нарисовали.",
        ],
        "yt_remember": ["for повторяет команду заданное число раз;",
                        "счётчик цикла меняется сам — от первого значения до последнего;",
                        "десять удвоений превращают единицу в 1024;",
                        "меняя числа в программе, считают любую степень."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "цикл for", "цикл с параметром", "степень числа", "удвоение", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: сложи лист бумаги пополам, ещё раз и ещё. Сколько слоёв будет после пяти "
                   "сгибов? А после десяти — если бы лист столько раз согнулся?",
        "yt_shorts": "Десять удвоений — тысяча! Цикл for",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def program(cls, base, laps):
        return ["x := 1;", f"for i := 1 to {laps} do", f"  x := x * {base};", "writeln(x)"]

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        cap = I["MUSH_CAP"]              # шляпки грибов лежат по 99 в стопке: в сундук входит и тысяча
        gold = "#FFD86E"
        chest, grid, cols = spot["chest"], spot["grid"], spot["cols"]
        scene = {"x": 0}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Расчёт в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def held():
            """Сколько грибов в сундуке — по игре."""
            found = EP.machines(tim, [chest, G, chest, G])
            scene["x"] = int(((found.get((chest, G)) or {}).get("items") or {}).get(str(cap), 0))
            return scene["x"]

        def tags():
            """Имя сундука, число грибов над ним и значки: пока грибов немного, каждый стоит значком."""
            count = scene["x"]
            out = [{"at": [chest + 0.5, 42.75], "text": "x", "color": gold},
                   {"at": [chest + 0.5, G], "items": [cap]},
                   {"at": [chest + 0.5, G - 1.25], "text": str(count), "color": gold}]
            if count <= cls.ICONS:
                for index in range(count):
                    row, column = divmod(index, cols)
                    out.append({"at": [grid + column + 0.5, G + 1 - 1.1 * row], "items": [cap]})
            return {"tags": out}

        def lap(number, base, pace):
            """Один круг: счётчик встаёт на number, число грибов умножается на base — их докладывает режиссёр,
            а сколько стало, читается из игры. Само умножение — в облачке Тима: с ним сверяется сундук.
            Шаги круга идут одним батчем: каждый лишний батч — это кадры простоя, и круги отстают от слов."""
            before = scene["x"]
            times = calc(f"{before} * {base} = {before * base}")
            tim.act([{"setup": dict(bar(2), board=[{"id": "m", "set": [[0, 0, str(number)]]}]), "dur": 0},
                     {"wait": pace},
                     {"setup": dict(bar(3), stock=[[chest, G, cap, before * (base - 1)]], **times), "dur": 0},
                     {"wait": 0.1}])
            if held() != before * base:
                raise RuntimeError(f"круг {number}: в сундуке {scene['x']} грибов, а должно быть {before * base}")
            tim.act([{"setup": dict(tags(), board=[{"id": "m", "set": [[0, 1, str(scene["x"])]]}]), "dur": 0},
                     {"wait": pace}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last = 0.0
            for second, action in steps:
                last = max(last + 0.25, second)
                until(last)
                action()
            until(S.dur[key] + pause)

        base, laps = cls.FIRST
        if (base ** laps, cls.SECOND[0] ** cls.SECOND[1]) != (1024, 81):
            raise RuntimeError("степени не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]}}, {"wait": 0.3},
                 {"setup": {"build": [[chest, G, "Chest"]]}}, {"wait": 0.4},
                 {"setup": {"stock": [[chest, G, cap, 1]]}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        if held() != 1:
            raise RuntimeError(f"в сундуке {scene['x']} грибов, а нужен один")
        act(tags())
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Один гриб и десять удвоений: круги считает цикл.
        S.say(tim, "k01", pause=0.3)
        program = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 20,
                   "lines": cls.program(base, laps), "line": 1}
        memory = {"id": "m", "at": list(spot["memory"]), "cell": [spot["cell"], 12], "title": "память",
                  "head": ["i", "x"], "cells": [["", str(scene["x"])]], "tone": "screen", "col": 0}

        def opened():
            """Листинг встаёт на словах Тима «круги посчитает цикл»: его облачко не висит в неподвижном кадре."""
            act({"code": [program]})
            marked("цикл")

        key = "t01"
        speak(key, [(at_phrase(S, key, "круги посчитает", -0.1), opened)])
        key = "n01"
        known_at = max(0.8, at_phrase(S, key, "известно", 0.0))
        loop_at = max(known_at + 1.2, at_phrase(S, key, "цикл «for»", -0.1))
        count_at = max(loop_at + 0.8, at_phrase(S, key, "Счётчик", 0.0))
        steps = [(known_at, calc(f"повторов — {laps}"), 0), (loop_at - 0.35, calc(""), 0), (loop_at, bar(2), 0)]
        # Счётчик «идёт сам»: табло памяти встаёт на слове «счётчик», а в облачке Тима числа выстраиваются
        # в ряд. Короткое облачко «i = 1» в вертикальном кадре слишком мало, чтобы кадр считался живым.
        ticks = ["i = 1", "i = 1, 2", "i = 1, 2, 3", f"i = 1, 2, 3 … {laps}"]
        for index, text in enumerate(ticks):
            shown_tick = dict(calc(text), board=[memory]) if index == 0 else calc(text)
            steps.append((count_at + 0.85 * index, shown_tick, 0))
        steps.append((max(count_at + 0.85 * len(ticks), S.dur[key] + 0.1),
                      dict(calc(""), board=[{"id": "m", "col": None}]), 0))
        S.say(tim, key, pause=0.3, mid=steps)
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))

        # 2. Первые четыре круга — по словам; грибы стоят значками.
        key = "n02"
        speak(key, [(0.1, lambda: lap(1, base, 0.3)), (at_phrase(S, key, "Второй", -0.2), lambda: lap(2, base, 0.3)),
                    (at_phrase(S, key, "Третий", -0.2), lambda: lap(3, base, 0.3)),
                    (at_phrase(S, key, "Четвёртый", -0.2), lambda: lap(4, base, 0.3)),
                    (S.dur[key] - 0.5, lambda: act(calc("")))])
        tim.act([{"wait": 0.8}])                 # облачко ушло: кадр превью A — за 0,4 с до метки «быстрее»
        if scene["x"] != base ** 4:
            raise RuntimeError(f"после четырёх кругов в сундуке {scene['x']}")

        # 3. Остальные шесть — быстро: значков уже не хватает, остаётся число.
        marked("быстрее")
        def fast(first, last):
            """Круги с first по last подряд."""
            for number in range(first, last + 1):
                lap(number, base, 0.22)

        def tenth():
            fast(laps, laps)
            act(dict(bar(4, screen=[], type=str(scene["x"])), **calc("")))
            marked("тысяча")                     # кадр превью B — через 0,8 с: в сундуке 1024 гриба

        speak("n03", [(0.1, lambda: fast(5, laps - 1))], pause=0.1)
        speak("n04", [(0.0, tenth)], pause=0.6)
        S.note("после десяти удвоений в сундуке", scene["x"])
        if scene["x"] != base ** laps:
            raise RuntimeError(f"после десяти кругов в сундуке {scene['x']}, а два в десятой — {base ** laps}")
        act(bar(0))
        S.say(tim, "k02", pause=0.3)

        # 4. Та же программа — другая степень: тройка и четыре круга.
        marked("степень")
        base, laps = cls.SECOND
        lines = cls.program(base, laps)
        key = "n05"

        def reset():
            """В сундуке снова один гриб; табло и экран чисты."""
            tim.act([{"setup": {"unstock": [[chest, G, cap, scene["x"] - 1]]}, "dur": 0}, {"wait": 0.1}])
            if held() != 1:
                raise RuntimeError(f"в сундуке {scene['x']} грибов, а нужен снова один")
            fresh = dict(tags(), board=[{"id": "m", "set": [[0, 0, ""], [0, 1, "1"]]}])
            fresh.update({"code": [{"id": "p", "line": 1, "screen": False}]})
            act(fresh)

        def retyped(number, note):
            """Строка number листинга меняется на новую; что изменилось — в облачке Тима."""
            change = {"code": [{"id": "p", "set": [[number, lines[number - 1]]], "line": number}]}
            return lambda: act(dict(change, **calc(note)))

        def first_laps():
            for number in range(1, laps):
                lap(number, base, 0.25)

        def last_lap():
            lap(laps, base, 0.25)
            act(dict(bar(4, screen=[], type=str(scene["x"])), **calc("")))

        speak(key, [(0.2, reset),
                    (at_phrase(S, key, "двойку на тройку", -0.1), retyped(3, f"x * {base} — втрое больше")),
                    (at_phrase(S, key, "на четыре", -0.5), lambda: act(calc(""))),
                    (at_phrase(S, key, "на четыре", -0.1), retyped(2, f"кругов — {laps}")),
                    (S.dur[key] + 0.1, first_laps)], pause=0.1)
        speak("n06", [(0.0, last_lap)], pause=0.4)
        S.note("после четырёх утроений в сундуке", scene["x"])
        if scene["x"] != base ** laps:
            raise RuntimeError(f"после четырёх кругов в сундуке {scene['x']}, а три в четвёртой — {base ** laps}")
        act(bar(0))
        S.say(tim, "t02", pause=0.4)

        # 5. Вывод.
        marked("вывод")
        S.say(tim, "n07", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i50"] = I50


# ------------------------------------------------------------------ I51. КАКОЙ ЦИКЛ ВЫБРАТЬ
class I51:
    """Какой цикл выбрать: одна задача и два цикла. Кир несёт яблоки корзинами и называет, сколько в каждой;
    ноль значит «всё». Сколько будет корзин, заранее неизвестно, поэтому for не годится. Программа с repeat
    читает число и прибавляет его, пока не придёт ноль: три, пять, два, ноль — в сундуке десять яблок.
    Рядом встаёт та же программа с while: проверка у неё в начале, первое число читают до цикла; Кир
    называет те же корзины ещё раз — и снова десять. Яблоки в сундук кладёт режиссёр и после каждой корзины
    читает из игры, сколько их стало; на экранах под листингами — ввод и ответ. В плане серии считали рыбу
    и делили улов на крупный и мелкий: рыбы в игре предметом нет, а развилка увела бы серию от циклов.
    Рисунок съёмки — листинги, экраны, подписи и облачко с мыслями Тима."""

    SERIES = "informatics"
    TITLE = ("Какой цикл выбрать?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ДВА ПУТИ —", "ОДИН ОТВЕТ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Листинг repeat — слева вверху, листинг while — правее. Экраны в широком кадре стоят справа от своих
    # листингов (screen, screen2): под листингом экран попадал бы в кадр превью чёрным углом. В вертикальном
    # кадре экраны — под листингами. Сундук «s» стоит между котиками: Кир — справа от него (на превью он виден
    # целиком, вместе с ником); kir0 — откуда он подходит к сундуку.
    WIDE = {"tim": 359, "chest": 362, "kir": 364, "kir0": 367, "code": (356.0, 32.3), "screen": (361.6, 32.3),
            "second": (364.9, 32.3), "screen2": (370.6, 32.3)}
    TALL = {"tim": 360.5, "chest": 362, "kir": 364, "kir0": 366, "code": (360.0, 32.0), "second": (365.6, 32.0)}
    BASKETS = (3, 5, 2, 0)               # сколько яблок в корзинах; ноль — корзины кончились
    REPEAT = ["s := 0;", "repeat", "  readln(k);", "  s := s + k", "until k = 0;", "writeln(s)"]
    WHILE = ["s := 0;", "readln(k);", "while k <> 0 do", "begin", "  s := s + k;", "  readln(k)", "end;",
             "writeln(s)"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, я несу яблоки корзинами. А сколько будет корзин — не знаю!"),
        "t01": ("t", "Называй, сколько в каждой. Скажешь «ноль» — значит, всё!"),
        "n01": ("n", "Число повторов неизвестно, и цикл «for» тут не годится. Берём «repeat»: читать число "
                     "и прибавлять, пока не придёт ноль."),
        "k02": ("k", "Три! Пять! Два! Ноль!"),
        "n02": ("n", "Ноль — и цикл остановился. Всего десять яблок."),
        "n03": ("n", "Ту же задачу решает «while». У него проверка в начале, поэтому первое число читают "
                     "до цикла."),
        "t02": ("t", "Кир, называй корзины ещё раз!"),
        "k03": ("k", "Три! Пять! Два! И ноль!"),
        "n04": ("n", "И снова десять."),
        "t03": ("t", "Два пути — один ответ!"),
        "n05": ("n", "Запомни. Число повторов известно заранее — бери «for». Неизвестно — «while» или «repeat»: "
                     "у первого проверка в начале, у второго — в конце."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Число повторов неизвестно, и цикл «фор» тут не годится. Берём «рипит»: читать число "
               "и прибавлять, пока не придёт ноль.",
        "n03": "Ту же задачу решает «вайл». У него проверка в начале, поэтому первое число читают "
               "до цикла.",
        "n05": "Запомни. Число повторов известно заранее — бери «фор». Неизвестно — «вайл» или «рипит»: "
               "у первого проверка в начале, у второго — в конце.",
    }
    CUT = [("старт", 0, "цикл", 0, {"hold": 2.5}), ("цикл", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Сколько будет корзин?"), ("цикл", "Считаем циклом repeat"),
                ("второй", "Та же задача с while"), ("вывод", "Что запомнить")]
    HOOK = ("корзины", -6, 150)          # Кир называет корзины: три, пять, два — и ноль останавливает цикл
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("известно заранее", "badge:for", "FOR — ЗНАЕМ СКОЛЬКО", "", 0, (255, 255, 255)),
            ("у первого", "badge:1", "WHILE — ПРОВЕРКА ДО", "", 0, (255, 255, 255)),
            ("у второго", "badge:2", "REPEAT — ПОСЛЕ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ДВА ПУТИ —", "ОДИН ОТВЕТ!"],
        # Листинг стоит у верха кадра: у широкого крючка подпись в одну строку и кадр без обрезки.
        "hook_text_wide": ["ДВА ПУТИ — ОДИН ОТВЕТ!"],
        "hook_text_y": 0.03,
        "hook_say": "Ноль — значит, стоп!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ДВА ПУТИ — ОДИН ОТВЕТ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, какой цикл когда выбирать. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ДВА ПУТИ —", "ОДИН ОТВЕТ!"], "b": ["НОЛЬ —", "ЗНАЧИТ, СТОП!"],
                   "sticker": "FOR, WHILE, REPEAT", "sticker_a": (0.5, 0.96), "sticker_b": (0.5, 0.96),
                   "sticker_shorts": (0.5, 0.62), "lines_y_a": 0.13, "lines_y_b": 0.13},
        # Превью — сундук и Кир крупно, ниже листингов: в сундуке десять яблок. Кадры без облачков:
        # A — сразу после ответа, B — перед вторым листингом.
        "thumb_a_at": ("десять", 1.2), "thumb_a_crop": (640, 495, 1.6),
        "thumb_b_at": ("второй", -0.3), "thumb_b_crop": (640, 495, 1.6),
        "yt_title": "Какой цикл выбрать? For, while и repeat | Мур-Глитч",
        "yt_alt": ["Два пути — один ответ: repeat и while решают одну задачу",
                   "Три цикла Паскаля: когда какой брать"],
        "yt_about": [
            "Кир несёт яблоки корзинами и сам не знает, сколько их будет. Он называет, сколько яблок "
            "в каждой корзине, а когда корзины кончатся — говорит «ноль». Как посчитать все яблоки? Цикл for "
            "не годится: число повторов неизвестно. Котики в игре «Мур-Глитч» решают задачу двумя циклами — "
            "repeat и while — и получают один и тот же ответ.",
            "Яблоки в сундуке настоящие: после каждой корзины мы читаем из игры, сколько их стало. Кладём "
            "яблоки мы, за кадром. Листинги и экраны мы нарисовали.",
        ],
        "yt_remember": ["число повторов известно заранее — цикл for;",
                        "неизвестно — while или repeat;",
                        "у while проверка в начале, у repeat — в конце;",
                        "одну задачу можно решить разными циклами."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "циклы", "for while repeat", "выбор цикла", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: какой цикл взять, чтобы десять раз хлопнуть в ладоши? А чтобы хлопать, пока "
                   "не устанешь? Объясни, почему.",
        "yt_shorts": "Два пути — один ответ! Какой цикл выбрать",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        apple = I["APPLE"]
        gold = "#FFD86E"
        chest = spot["chest"]
        total = sum(cls.BASKETS)
        scene = {"s": 0}

        def line(listing, number, **more):
            return {"code": [dict({"id": listing, "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Мысль Тима в облачке (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def held():
            """Сколько яблок в сундуке — по игре."""
            found = EP.machines(tim, [chest, G, chest, G])
            scene["s"] = int(((found.get((chest, G)) or {}).get("items") or {}).get(str(apple), 0))
            return scene["s"]

        def tags():
            out = [{"at": [chest + 0.5, 42.75], "text": "s", "color": gold}]
            if scene["s"]:
                out.append({"at": [chest + 0.5, G], "items": [apple], "count": scene["s"]})
            return {"tags": out}

        def basket(listing, rows, index):
            """Корзина index: число встаёт на экран листинга listing, яблоки ложатся в сундук. rows — номера
            строк «прочитать» и «прибавить» в этом листинге. Шаги идут одним батчем: корзины не должны
            отставать от слов Кира."""
            count = cls.BASKETS[index]
            before = scene["s"]
            steps = [{"setup": line(listing, rows[0], input=(" " if index else "") + str(count)), "dur": 0}]
            if count:
                steps += [{"wait": 0.15},
                          {"setup": dict(line(listing, rows[1]), stock=[[chest, G, apple, count]]), "dur": 0}]
            tim.act(steps + [{"wait": 0.1}])
            if held() != before + count:
                raise RuntimeError(f"корзина {index + 1}: в сундуке {scene['s']} яблок, а должно быть {before + count}")
            act(tags())

        def screen_of(listing):
            ack = tim.act([{"wait": 0.05}])
            film = (ack.get("status") or {}).get("film") or {}
            return ((film.get("codes") or {}).get(listing) or {}).get("screen")

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def frame_mark(name, ack, second):
            """Метка посреди реплики: её кадр считается от начала реплики."""
            S.mark(tim, name, {"start_frame": ack["start_frame"] + int(round(second * 30.0))})

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last = 0.0
            for second, action in steps:
                last = max(last + 0.25, second)
                until(last)
                action()
            until(S.dur[key] + pause)

        if total != 10 or cls.BASKETS[-1] != 0 or 0 in cls.BASKETS[:-1]:
            raise RuntimeError("корзины должны дать десять яблок, а ноль — стоять последним")
        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir0"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir0"])]}}, {"wait": 0.3},
                 {"setup": {"build": [[chest, G, "Chest"]]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        if held() != 0:
            raise RuntimeError("сундук должен быть пуст")
        act(tags())
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Сколько будет корзин — неизвестно: for не годится, берём repeat.
        S.say(tim, "k01", pause=0.3)

        def come():
            """Кир подходит к сундуку: сейчас будет называть корзины."""
            kir.soft([{"goto": [int(spot["kir"]), G], "max": 6}, {"face": -1}])

        speak("t01", [(at_phrase(S, "t01", "Скажешь", -0.2), come)])

        def program(name, at, lines, screen):
            """Листинг name; в широком кадре его экран стоит справа от него."""
            code = {"id": name, "at": list(spot[at]), "lang": "pascal", "scale": 1, "cols": 16, "lines": lines,
                    "line": 0}
            if screen in spot:
                code.update(screen_at=list(spot[screen]), screen_cols=8)
            return {"code": [code]}

        first = program("p", "code", cls.REPEAT, "screen")
        key = "n01"
        doubt_at = max(0.6, at_phrase(S, key, "цикл «for»", -0.5))
        shown = max(doubt_at + 1.5, at_phrase(S, key, "Берём", -0.3))
        read_at = max(shown + 0.8, at_phrase(S, key, "читать число", -0.1))
        add_at = max(read_at + 0.6, at_phrase(S, key, "и прибавлять", 0.0))
        stop_at = max(add_at + 0.6, at_phrase(S, key, "пока не придёт", 0.0))
        # Тим примеряет for — и не знает, что написать после «to»; потом читает листинг: что лежит в переменных.
        ack = S.say(tim, key, pause=0.3, mid=[(doubt_at, calc("for i := 1 to ??? do"), 0),
                                              (shown - 0.35, calc(""), 0), (shown, first, 0),
                                              (read_at, dict(line("p", 3), **calc("k — корзина, s — всего")), 0),
                                              (add_at, line("p", 4), 0), (stop_at, line("p", 5), 0),
                                              (stop_at + 0.6, calc(""), 0)])
        frame_mark("цикл", ack, shown)
        act(line("p", 2, screen=[], cursor=True))

        # 2. Кир называет корзины: три, пять, два — и ноль останавливает цикл.
        key = "k02"
        words = ("Три", "Пять", "Два", "Ноль")

        def named(index):
            def step():
                if index == 0:
                    marked("корзины")            # отсюда крючок: корзины одна за другой, ноль — стоп
                basket("p", (3, 4), index)
            return step

        speak(key, [(at_phrase(S, key, word, 0.0), named(index)) for index, word in enumerate(words)], pause=0.2)
        key = "n02"

        def answered():
            act(line("p", 6, type=str(scene["s"]), cursor=False))
            marked("десять")                     # кадр превью A — через 1,2 с: в сундуке десять яблок

        speak(key, [(0.1, lambda: act(dict(line("p", 5), **calc("k = 0 — стоп!")))),
                    (at_phrase(S, key, "Всего", -0.5), lambda: act(calc(""))),
                    (at_phrase(S, key, "Всего", -0.2), answered)], pause=0.5)
        lines = screen_of("p")
        S.note("repeat: в сундуке", scene["s"], "на экране", lines)
        if scene["s"] != total or lines != [" ".join(str(count) for count in cls.BASKETS), str(total)]:
            raise RuntimeError(f"repeat: в сундуке {scene['s']}, на экране {lines}")
        act(line("p", 0))

        # 3. Та же задача с while: проверка в начале, первое число читают до цикла. Ответ тот же.
        marked("второй")
        second = program("w", "second", cls.WHILE, "screen2")
        key = "n03"
        test_at = max(1.6, at_phrase(S, key, "проверка в начале", -0.2))
        first_at = max(test_at + 1.6, at_phrase(S, key, "первое число", -0.1))
        S.say(tim, key, pause=0.3, mid=[(0.4, second, 0),
                                        (test_at, dict(line("w", 3), **calc("проверка — в начале")), 0),
                                        (first_at - 0.35, calc(""), 0),
                                        (first_at, dict(line("w", 2), **calc("первое число — до цикла")), 0),
                                        (max(first_at + 1.6, S.dur[key] - 0.2), calc(""), 0)])

        def emptied():
            """Сундук пуст, экран второго листинга ждёт ввода."""
            tim.act([{"setup": {"unstock": [[chest, G, apple, 0]]}, "dur": 0}, {"wait": 0.1}])
            if held() != 0:
                raise RuntimeError("сундук должен опустеть перед вторым счётом")
            act(dict(tags(), **line("w", 2, screen=[], cursor=True)))

        def again(index):
            return lambda: basket("w", (2 if index == 0 else 6, 5), index)

        speak("t02", [(0.1, emptied)])
        key = "k03"
        speak(key, [(at_phrase(S, key, word, 0.0), again(index))
                    for index, word in enumerate(("Три", "Пять", "Два", "И ноль"))], pause=0.2)
        speak("n04", [(0.1, lambda: act(line("w", 8, type=str(scene["s"]), cursor=False)))], pause=0.4)
        lines = screen_of("w")
        S.note("while: в сундуке", scene["s"], "на экране", lines)
        if scene["s"] != total or lines != [" ".join(str(count) for count in cls.BASKETS), str(total)]:
            raise RuntimeError(f"while: в сундуке {scene['s']}, на экране {lines}")
        act({"code": [{"id": "p", "line": 6}, {"id": "w", "line": 8}]})
        S.say(tim, "t03", pause=0.5)

        # 4. Вывод.
        marked("вывод")
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i51"] = I51


# ------------------------------------------------------------------ I45. УСЛОВНЫЙ ОПЕРАТОР: IF — THEN — ELSE
class I45:
    """Как программа выбирает: условный оператор. Под полом — линейка с номерами клеток от одного до девяти,
    клетки с четвёртой по седьмую — мост из брёвен над водой. Программа читает, на какой клетке стоит Кир,
    и проверяет условие: если клетка на мосту, работает команда после then, иначе — после else. Кир шагает
    влево — и ответ меняется. Тот же выбор рисует блок-схема: огонёк шага идёт из ромба по стрелке «да»
    или «нет». Потом развилка без else: программа ищет самое большое из трёх чисел — яблок в трёх сундуках.
    Клетку Кира и края моста режиссёр читает из игры (мост — брёвна на карте тайлов), яблоки — из сундуков.
    Рисунок съёмки — листинг, блок-схема, табло памяти, экран, подписи и облачко проверки у Тима."""

    SERIES = "informatics"
    TITLE = ("Как программа выбирает?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЕСЛИ — ТО,", "ИНАЧЕ — ДРУГОЕ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # base — клетка перед первой отметкой линейки: отметка n стоит в клетке base + n. Листинг — слева вверху,
    # экран — под ним. Блок-схема в широком кадре стоит справа от листинга, в вертикальном — над ним: рядом
    # они не помещаются. flow — точка, от которой отсчитаны блоки схемы развилки, branch — схемы без else.
    # chests — клетка первого из трёх сундуков (они стоят через одну), memory — табло «m» справа от листинга
    # (над табло — его заголовок: под листингом он спрятался бы за ним).
    WIDE = {"tim": 359, "base": 361, "code": (356.0, 32.3), "flow": (370.2, 33.0), "branch": (368.4, 33.3),
            "chests": 364, "memory": (363.6, 34.0)}
    TALL = {"tim": 360.5, "base": 361, "code": (360.0, 32.0), "flow": (365.8, 26.9), "branch": (363.9, 27.4),
            "chests": 364, "memory": (367.5, 33.7)}
    MARKS = 9
    BRIDGE = (4, 7)                      # мост — с четвёртой клетки по седьмую
    START = 2                            # где Кир стоит в начале: рядом с Тимом, до моста
    STANDS = (5, 3, 6)                   # куда он встаёт: на мост, мимо моста и снова на мост
    APPLES = (4, 7, 5)                   # яблок в сундуках a, b и c
    CHOICE = ["readln(x);", "if (x >= 4) and (x <= 7)", "  then writeln('на мосту')", "  else writeln('мимо')"]
    LARGEST = ["m := a;", "if b > m then m := b;", "if c > m then m := c;", "writeln(m)"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, как программа решает, что ответить? Она же не думает!"),
        "t01": ("t", "Она проверяет условие. Встань на мост — спросим у неё, где ты."),
        "n01": ("n", "В программе есть развилка — условный оператор. Если условие истинно, выполняется команда "
                     "после «then», иначе — команда после «else»."),
        "n02": ("n", "Кир стоит на пятёрке. Пять — между четырьмя и семью: условие истинно. Ответ — «на мосту»."),
        "k02": ("k", "А если шагнуть влево?"),
        "n03": ("n", "Теперь Кир на тройке. Три меньше четырёх: условие ложно — и сработала ветка «else». "
                     "Поэтому ответ — «мимо»."),
        "n04": ("n", "Тот же выбор рисуют блок-схемой. Ромб — это условие, у него два выхода: «да» и «нет»."),
        "t02": ("t", "Кир, вернись на мост — огонёк пойдёт по другой стрелке!"),
        "n05": ("n", "Шестёрка — на мосту: огонёк идёт по стрелке «да»."),
        "n06": ("n", "Бывает развилка без «else». Если условие ложно, программа просто идёт дальше. "
                     "Так ищут самое большое число."),
        "n07": ("n", "В «m» — первое число, четыре. Семь больше четырёх — запоминаем семь. Пять не больше семи — "
                     "идём дальше. Самое большое — семь."),
        "n08": ("n", "Запомни. Условный оператор выбирает одну из двух веток: «then» — если условие истинно, "
                     "«else» — если ложно. Без «else» при ложном условии программа идёт дальше."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "В программе есть развилка — условный оператор. Если условие истинно, выполняется команда "
               "после «зэн», иначе — команда после «элс».",
        "n03": "Теперь Кир на тройке. Три меньше четырёх: условие ложно — и сработала ветка «элс». "
               "Поэтому ответ — «мимо».",
        "n06": "Бывает развилка без «элс». Если условие ложно, программа просто идёт дальше. "
               "Так ищут самое большое число.",
        "n07": "В «эм» — первое число, четыре. Семь больше четырёх — запоминаем семь. Пять не больше семи — "
               "идём дальше. Самое большое — семь.",
        "n08": "Запомни. Условный оператор выбирает одну из двух веток: «зэн» — если условие истинно, "
               "«элс» — если ложно. Без «элс» при ложном условии программа идёт дальше.",
    }
    CUT = [("старт", 0, "развилка", 0, {"hold": 2.5}), ("развилка", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Как программа решает?"), ("развилка", "Если — то — иначе"), ("шаг", "Шаг влево"),
                ("схема", "Блок-схема развилки"), ("неполная", "Развилка без else"), ("вывод", "Что запомнить")]
    HOOK = ("шаг", -6, 150)              # Кир шагает влево — и программа отвечает уже не «на мосту», а «мимо»
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n08", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("выбирает", "badge:?", "ОДНА ИЗ ДВУХ ВЕТОК", "", 0, (255, 255, 255)),
            ("«then»", "badge:1", "THEN — ЕСЛИ ДА", "", 0, (255, 255, 255)),
            ("«else» — если", "badge:0", "ELSE — ЕСЛИ НЕТ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЕСЛИ — ТО,", "ИНАЧЕ — ДРУГОЕ!"],
        # У верха широкого кадра — листинг и экран: подпись крючка в одну строку стоит под ними, над облачками.
        "hook_text_wide": ["ЕСЛИ — ТО, ИНАЧЕ — ДРУГОЕ!"],
        "hook_text_y": 0.42,
        "hook_say": "Шаг влево — и ответ другой!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ЕСЛИ — ТО, ИНАЧЕ — ДРУГОЕ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как программа выбирает. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Наклейка стоит сбоку от Кира: внизу кадра превью — номера клеток.
        "thumbs": {"a": ["ЕСЛИ — ТО,", "ИНАЧЕ — ДРУГОЕ!"], "b": ["ШАГ ВЛЕВО —", "И ОТВЕТ ДРУГОЙ!"],
                   "sticker": "IF — ELSE", "sticker_a": (0.32, 0.6), "sticker_b": (0.68, 0.6),
                   "sticker_shorts": (0.5, 0.56), "lines_y_a": 0.13, "lines_y_b": 0.13},
        # Превью — мост и линейка крупно, ниже листинга и экрана: A — Кир на мосту, B — Кир мимо моста.
        "thumb_a_at": ("мост", 1.0), "thumb_a_crop": (640, 502, 1.65),
        "thumb_b_at": ("мимо", 1.0), "thumb_b_crop": (640, 502, 1.65),
        "yt_title": "Как программа выбирает? Условный оператор if | Мур-Глитч",
        "yt_alt": ["Если — то, иначе — другое! Как работает оператор if",
                   "Шаг влево — и ответ другой: развилка в программе"],
        "yt_about": [
            "Программа не думает — как же она решает, что ответить? Она проверяет условие. Если условие "
            "истинно, выполняется команда после then, иначе — команда после else. Котики в игре «Мур-Глитч» "
            "проверяют это на мосту: программа отвечает, стоит ли Кир на мосту, а он шагает то на мост, "
            "то мимо. Тот же выбор рисуют блок-схемой — и разбирают развилку без else.",
            "Мост в ролике настоящий — брёвна над водой: его края и клетку, на которой стоит Кир, мы читаем "
            "из игры, и ответ программы зависит от них. Яблоки в сундуках тоже настоящие. Листинг, "
            "блок-схему, экран и подписи мы нарисовали.",
        ],
        "yt_remember": ["условный оператор выбирает одну из двух веток;",
                        "then — если условие истинно, else — если ложно;",
                        "на блок-схеме условие — ромб с выходами «да» и «нет»;",
                        "без else при ложном условии программа идёт дальше."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "if then else", "условный оператор", "ветвление", "блок-схема", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: придумай условие для светофора. Если горит зелёный — иди, иначе — стой. "
                   "А что будет, если ветку «иначе» убрать?",
        "yt_shorts": "Если — то, иначе — другое! Оператор if",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        apple, log, water = I["APPLE"], T["LOG"], T["WATER"]
        gold, sky = "#FFD86E", "#8CEBFF"
        base = spot["base"]
        first, last = cls.BRIDGE
        span = [base + number for number in range(first, last + 1)]
        chests = {name: spot["chests"] + 2 * index for index, name in enumerate("abc")}
        scene = {"was": [], "held": {}, "m": None}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Проверка условия в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def where():
            """Номер клетки линейки, на которой стоит Кир, — по игре."""
            return int(kir.status()["player"]["pos"][0] // 16) - base

        def bridge():
            """Края моста по карте тайлов: первая и последняя клетка пола из брёвен."""
            row = PD.probe(tim, [base + 1, G + 1, base + cls.MARKS, G + 1])[0]
            planks = [index + 1 for index, tile in enumerate(row) if int(tile) == log]
            if not planks or planks != list(range(planks[0], planks[-1] + 1)):
                raise RuntimeError(f"мост на карте — клетки {planks}, а нужен один сплошной")
            return planks[0], planks[-1]

        def ruler():
            """Номера клеток под полом; клетки моста — другим цветом."""
            return {"tags": [{"at": [base + number + 0.5, 42.75], "text": str(number),
                              "color": sky if first <= number <= last else gold}
                             for number in range(1, cls.MARKS + 1)]}

        def lit(number):
            """Пол под клеткой number подсвечен: отсюда программа берёт «x»."""
            return {"glow": [{"id": "x", "rect": [base + number, G + 1, base + number, G + 1], "t": 0.5, "to": 0.9,
                              "sec": 0.3, "pulse": True}]}

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def walk(number):
            """Кир идёт на клетку number; где он встал, читается из игры."""
            kir.soft([{"goto": [base + number, G], "max": 6}, {"face": -1}])
            if where() != number:
                raise RuntimeError(f"Кир на клетке {where()}, а шёл на {number}")

        def asked():
            """Программа читает «x»: это номер клетки под Киром. Экран чист, число печатается как ввод."""
            x = where()
            tim.act([{"setup": dict(bar(1, screen=[], cursor=True), **lit(x)), "dur": 0}, {"wait": 0.25},
                     {"setup": bar(1, input=str(x), cursor=False), "dur": 0}])
            return x

        def answer(x):
            """Что ответит программа: условие считается по краям моста с карты тайлов."""
            low, high = bridge()
            return low <= x <= high, "на мосту" if low <= x <= high else "мимо"

        def screen():
            ack = tim.act([{"wait": 0.05}])
            film = (ack.get("status") or {}).get("film") or {}
            return ((film.get("codes") or {}).get("p") or {}).get("screen")

        def chart_walk(name, path):
            return {"flow": [{"id": name, "walk": path, "speed": 4, "pause": 0.3}]}

        if not (first <= cls.STANDS[0] <= last and cls.STANDS[1] < first and first <= cls.STANDS[2] <= last):
            raise RuntimeError("Кир должен встать на мост, мимо моста и снова на мост")
        if (cls.STANDS, cls.BRIDGE) != ((5, 3, 6), (4, 7)) or cls.APPLES != (4, 7, 5):
            raise RuntimeError("клетки и яблоки не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [base + cls.START, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        scene["was"] = PD.probe(tim, [span[0], G + 1, span[-1], G + 2])      # что лежало на месте моста и воды
        planks = [[x, G + 1, log] for x in span] + [[x, G + 2, water] for x in span]
        stands = [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(base + cls.START)]
        tim.act([{"setup": {"teleport": stands}}, {"wait": 0.3}, {"setup": {"set": planks}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        act(ruler())
        S.note("мост на карте", bridge(), "Кир на клетке", where())
        if bridge() != cls.BRIDGE or where() != cls.START:
            raise RuntimeError(f"мост {bridge()}, Кир на клетке {where()}")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Как программа решает, что ответить: условие и две ветки. Кир встаёт на мост.
        S.say(tim, "k01", pause=0.3)
        key = "t01"
        speak(key, [(at_phrase(S, key, "Встань", -0.1), lambda: walk(cls.STANDS[0]))])
        listing = {"code": [{"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 26,
                             "lines": cls.CHOICE, "line": 0, "screen_cols": 12}]}

        def opened():
            act(listing)
            marked("развилка")

        key = "n01"
        if_at = max(1.2, at_phrase(S, key, "Если условие", -0.1))
        then_at = max(if_at + 1.6, at_phrase(S, key, "после «then»", -0.2))
        else_at = max(then_at + 0.8, at_phrase(S, key, "иначе", 0.0))
        # Тим читает листинг про себя: что значат слова if, then и else. Облачко каждый раз новое.
        speak(key, [(0.3, opened), (if_at, lambda: act(dict(bar(2), **calc("if — это «если»")))),
                    (then_at - 0.35, lambda: act(calc(""))),
                    (then_at, lambda: act(dict(bar(3), **calc("then — то, else — иначе")))),
                    (else_at, lambda: act(bar(4))), (S.dur[key] - 0.2, lambda: act(dict(bar(0), **calc(""))))])

        # 2. Кир на пятёрке: условие истинно — работает ветка then.
        key = "n02"
        box = {}

        def read():
            box["x"] = asked()
            box["fits"], box["text"] = answer(box["x"])

        def compare(branch):
            """Сравнения — в облачке Тима; потом он называет ветку."""
            x = box["x"]
            if box["fits"]:
                text = f"{x} >= {first} и {x} <= {last}"
            else:
                text = f"{x} >= {first} — нет" if x < first else f"{x} <= {last} — нет"
            act(dict(bar(2), **calc(text)))
            verdict = "да — ветка then" if box["fits"] else "нет — ветка else"
            return lambda: tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3},
                                    {"setup": dict(bar(branch), **calc(verdict)), "dur": 0}])

        def printed(name):
            """Ответ печатается на экране; облачко убрано — через секунду кадр превью."""
            act(dict(bar(3 if box["fits"] else 4, type=box["text"]), **calc("")))
            marked(name)

        named = {}
        speak(key, [(0.2, read),
                    (at_phrase(S, key, "Пять — между", -0.2), lambda: named.update(branch=compare(3))),
                    (at_phrase(S, key, "условие истинно", -0.1), lambda: named["branch"]()),
                    (at_phrase(S, key, "Ответ", -0.3), lambda: printed("мост"))], pause=0.5)
        S.note("Кир на клетке", box["x"], "мост", bridge(), "экран", screen())
        if (box["x"], box["fits"], screen()) != (cls.STANDS[0], True, [str(cls.STANDS[0]), "на мосту"]):
            raise RuntimeError(f"на мосту: x = {box['x']}, экран {screen()}")

        # 3. Шаг влево — и ответ другой: программа запущена заново и печатает «мимо». Почему — объясняет рассказчица.
        marked("шаг")
        act({"glow": False, **bar(0)})

        def stepped():
            """Кир шагнул: программа читает его клетку, проверяет условие и печатает ответ — без остановок."""
            walk(cls.STANDS[1])
            read()
            tim.act([{"wait": 0.4}, {"setup": bar(2), "dur": 0}, {"wait": 0.5},
                     {"setup": bar(3 if box["fits"] else 4, type=box["text"]), "dur": 0}])

        def explained(name):
            """Ответ уже на экране: облачко убрано, полоса стоит на сработавшей ветке — через секунду кадр превью."""
            act(dict(bar(3 if box["fits"] else 4), **calc("")))
            marked(name)

        key = "k02"
        speak(key, [(at_phrase(S, key, "шагнуть", -0.2), stepped)])
        key = "n03"
        speak(key, [(at_phrase(S, key, "Три меньше", -0.2), lambda: named.update(branch=compare(4))),
                    (at_phrase(S, key, "условие ложно", -0.1), lambda: named["branch"]()),
                    (at_phrase(S, key, "Поэтому", -0.3), lambda: explained("мимо"))], pause=0.5)
        S.note("Кир на клетке", box["x"], "экран", screen())
        if (box["x"], box["fits"], screen()) != (cls.STANDS[1], False, [str(cls.STANDS[1]), "мимо"]):
            raise RuntimeError(f"мимо моста: x = {box['x']}, экран {screen()}")

        # 4. Тот же выбор — блок-схемой: ромб и два выхода. Огонёк идёт по стрелке «нет», потом по стрелке «да».
        marked("схема")
        shapes = [{"id": "in", "kind": "io", "text": "ввод x", "at": [0, 0]},
                  {"id": "q", "kind": "if", "text": f"x от {first}\nдо {last}?", "at": [0, 1.9]},
                  {"id": "yes", "kind": "io", "text": "на мосту", "at": [-2.6, 3.8]},
                  {"id": "no", "kind": "io", "text": "мимо", "at": [2.6, 3.8]}]
        arrows = [["in", "q"], ["q", "yes", "да"], ["q", "no", "нет"]]

        def chart(count, **more):
            """Схема развилки из первых count блоков: она растёт вслед за словами рассказчицы."""
            names = [shape["id"] for shape in shapes[:count]]
            links = [arrow for arrow in arrows if arrow[0] in names and arrow[1] in names]
            entry = {"id": "f", "at": list(spot["flow"]), "nodes": shapes[:count], "links": links}
            return {"flow": [dict(entry, **more)]}

        def route():
            return ["in", "q", "yes" if box["fits"] else "no"]

        key = "n04"
        rhombus_at = at_phrase(S, key, "Ромб", -0.1)
        exits_at = max(rhombus_at + 1.0, at_phrase(S, key, "два выхода", 0.0))
        speak(key, [(0.3, lambda: act(dict(chart(1, grow=0.4), glow=False, **bar(0)))),
                    (rhombus_at, lambda: act(chart(2, active="q"))),
                    (exits_at, lambda: act(chart(4, active="q"))),
                    (max(exits_at + 0.8, at_phrase(S, key, "«да»", 0.0)), lambda: act(chart_walk("f", route())))],
              pause=0.4)
        key = "t02"
        speak(key, [(at_phrase(S, key, "вернись", -0.1), lambda: walk(cls.STANDS[2]))])
        key = "n05"

        def again():
            read()
            x = box["x"]
            act(dict(bar(2), **chart_walk("f", route()), **calc(f"{x} >= {first} и {x} <= {last}")))

        speak(key, [(0.1, again), (at_phrase(S, key, "по стрелке", 0.2), lambda: printed("да"))], pause=0.5)
        S.note("Кир на клетке", box["x"], "экран", screen())
        if (box["x"], box["fits"], screen()) != (cls.STANDS[2], True, [str(cls.STANDS[2]), "на мосту"]):
            raise RuntimeError(f"снова на мосту: x = {box['x']}, экран {screen()}")

        # 5. Развилка без else: при ложном условии программа идёт дальше. Самое большое из трёх чисел.
        marked("неполная")
        branch = {"id": "g", "at": list(spot["branch"]), "grow": 0.8,
                  "links": [["q", "set", "да"], ["set", "next"], ["q", "next", "нет"]]}

        def blocks(question, command):
            return [{"id": "q", "kind": "if", "text": question, "at": [0, 0.5]},
                    {"id": "set", "kind": "op", "text": command, "at": [2.9, 2.0]},
                    {"id": "next", "kind": "op", "text": "дальше", "at": [0, 3.5]}]

        def no_else():
            """Мост, линейка и схема развилки убраны; строка else стёрта; рядом — схема развилки без else."""
            back = [[x, G + 1 + row, int(scene["was"][row][index])]
                    for row in range(2) for index, x in enumerate(span)]
            charts = [{"id": "f", "remove": True}, dict(branch, nodes=blocks("условие?", "команда"))]
            tim.act([{"setup": {"set": back, "tags": [], "glow": False, "flow": charts,
                                "code": [{"id": "p", "set": [[4, ""]], "line": 0, "screen": False}]}, "dur": 0},
                     {"wait": 0.1}])

        def onward():
            """Условие ложно: огонёк идёт по стрелке «нет» мимо команды. Кир уходит с места будущих сундуков."""
            act(dict(chart_walk("g", ["q", "next"]), **calc("нет — идём дальше")))
            kir.soft([{"goto": [base + 1, G], "max": 6}, {"face": 1}])

        def largest():
            """Три сундука с яблоками; в листинге — программа, которая ищет самое большое число."""
            spots = list(chests.values())
            tim.act([{"setup": {"build": [[x, G, "Chest"] for x in spots]}, "dur": 0}, {"wait": 0.2},
                     {"setup": {"stock": [[x, G, apple, count] for x, count in zip(spots, cls.APPLES)]}, "dur": 0},
                     {"wait": 0.2}])
            found = EP.machines(tim, [spots[0], G, spots[-1], G])
            for name, x in chests.items():
                scene["held"][name] = int(((found.get((x, G)) or {}).get("items") or {}).get(str(apple), 0))
            tags = [{"at": [x + 0.5, 42.75], "text": name, "color": gold} for name, x in chests.items()]
            tags += [{"at": [x + 0.5, G], "items": [apple], "count": scene["held"][name]} for name, x in chests.items()]
            act({"tags": tags, "code": [{"id": "p", "lines": cls.LARGEST, "cols": 21, "line": 0}],
                 "board": [{"id": "m", "at": list(spot["memory"]), "cell": [30, 12], "title": "память",
                            "head": ["m"], "cells": [[""]], "tone": "screen"}]})

        key = "n06"
        speak(key, [(0.2, no_else),
                    (at_phrase(S, key, "Если условие ложно", 0.0), onward),
                    (at_phrase(S, key, "Так ищут", -0.55), lambda: act(calc(""))),
                    (at_phrase(S, key, "Так ищут", -0.2), largest)])
        if tuple(scene["held"][name] for name in "abc") != cls.APPLES:
            raise RuntimeError(f"в сундуках {scene['held']}, а нужно {cls.APPLES}")
        key = "n07"

        def shine(name):
            x = chests[name]
            return {"glow": [{"id": "max", "rect": [x, G, x, G], "t": 0.5, "to": 0.9, "sec": 0.3, "pulse": True}]}

        def taken():
            """m := a: в «m» ложится число из первого сундука."""
            scene["m"] = scene["held"]["a"]
            act(dict(bar(1), board=[{"id": "m", "set": [[0, 0, str(scene["m"])]]}], **shine("a"),
                     **calc(f"m := a: в m — {scene['m']}")))

        def compared(name, number):
            """Развилка без else для сундука name: больше — запоминаем, не больше — идём дальше."""
            value, known = scene["held"][name], scene["m"]
            bigger = value > known
            verdict = "да, запомним" if bigger else "нет, дальше"
            path = ["q", "set", "next"] if bigger else ["q", "next"]
            asked_chart = dict(branch, nodes=blocks(f"{name} > m?", f"m := {name}"), grow=0.0, walk=path, speed=3,
                               pause=0.3)
            act({"flow": [asked_chart], **bar(number), **shine(name), **calc(f"{value} > {known} — {verdict}")})
            if bigger:
                scene["m"] = value
                tim.act([{"wait": 1.1}, {"setup": {"board": [{"id": "m", "set": [[0, 0, str(value)]]}]}, "dur": 0}])

        def shown():
            best = max(scene["held"], key=lambda name: scene["held"][name])
            act(dict(bar(4, screen=[], type=str(scene["m"])), **shine(best), **calc("")))

        speak(key, [(0.2, taken), (at_phrase(S, key, "Семь больше", -0.55), lambda: act(calc(""))),
                    (at_phrase(S, key, "Семь больше", -0.2), lambda: compared("b", 2)),
                    (at_phrase(S, key, "Пять не больше", -0.55), lambda: act(calc(""))),
                    (at_phrase(S, key, "Пять не больше", -0.2), lambda: compared("c", 3)),
                    (at_phrase(S, key, "Самое большое", -0.2), shown)], pause=0.6)
        S.note("сундуки", dict(scene["held"]), "самое большое", scene["m"], "экран", screen())
        if scene["m"] != max(cls.APPLES) or screen() != [str(max(cls.APPLES))]:
            raise RuntimeError(f"самое большое — {scene['m']}, на экране {screen()}")

        # 6. Вывод.
        marked("вывод")
        S.say(tim, "n08", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i45"] = I45


# ------------------------------------------------------------------ I46. СОСТАВНОЙ ОПЕРАТОР: BEGIN … END
class I46:
    """Как сделать несколько дел в одной ветке: составной оператор. Программа Кира — «если ночь, закрой дверь
    и зажги фонарь». Без begin и end вторая команда в развилку не входит: фонарь горит и днём. Рядом настоящая
    схема из двух лучей: дверцу на луче днём держит открытой датчик «день», фонарь — лампа над дверцей. В схеме
    та же ошибка: луч идёт в лампу мимо датчика. Тим сам ставит перед лампой датчик и переключает его на «ночь»
    (ПКМ) — днём лампа гаснет. Ночь наступает ускоренно (time_lapse): дверь закрывается, лампа загорается.
    Значение «night» режиссёр читает с датчика двери, лампу и дверь — из игры. Рисунок съёмки — листинг, экран,
    табло «night», подписи и облачко Тима."""

    SERIES = "informatics"
    TITLE = ("Как сделать несколько дел в одной ветке?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ФОНАРЬ", "ГОРИТ ДНЁМ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # Кир стоит слева (в широком кадре — не левее 359: его облачко у края кадра не прижимается, а режется),
    # Тим — ближе к схеме: датчик он ставит сам (reach — откуда: ПКМ достаёт на 5,6 клетки).
    # Схема — в рядах котиков и ниже облачков: облачко её не закрывает. memory — табло «night» справа
    # от листинга: под листингом — экран.
    WIDE = {"kir": 359, "tim": 361, "reach": 363, "code": (356.0, 32.3), "memory": (365.4, 33.6)}
    TALL = {"kir": 360.5, "tim": 362, "reach": 364, "code": (360.0, 32.0), "memory": (369.0, 33.3)}
    EMB, SEN, HUT, WALL = 365, 366, 368, 369      # огоньки, датчики, дверца с лампой над ней, стена за ними
    DUSK = 3.0                           # за сколько секунд наступает ночь
    KIRS = ["if night then", "  writeln('закрой дверь');", "  writeln('зажги фонарь')"]
    FIXED = ["if night then", "begin", "  writeln('закрой дверь');", "  writeln('зажги фонарь')", "end"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, смотри: фонарь горит днём! Я же написал: если ночь!"),
        "t01": ("t", "Давай посмотрим, как компьютер читает твою программу."),
        "n01": ("n", "Сейчас день: условие ложно. Команду после «then» программа пропускает. А вторая команда "
                     "в развилку не входит — она выполняется всегда."),
        "n02": ("n", "После «then» можно поставить только одну команду. Чтобы в ветку вошли обе, их заключают "
                     "между словами «begin» и «end». Это составной оператор."),
        "t02": ("t", "А в схеме поставлю перед фонарём датчик ночи."),
        "n03": ("n", "Теперь днём программа пропускает обе команды: экран пуст, фонарь не горит."),
        "k02": ("k", "А что будет ночью?"),
        "n04": ("n", "Наступает ночь — условие истинно. Теперь программа выполняет обе команды, одну за другой."),
        "k03": ("k", "Дверь закрыта, фонарь горит. Спокойной ночи!"),
        "n05": ("n", "Запомни. После «then» и после «else» можно поставить только одну команду. Несколько команд "
                     "объединяют словами «begin» и «end» — получается составной оператор."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Сейчас день: условие ложно. Команду после «зэн» программа пропускает. А вторая команда "
               "в развилку не входит — она выполняется всегда.",
        "n02": "После «зэн» можно поставить только одну команду. Чтобы в ветку вошли обе, их заключают "
               "между словами «бегин» и «энд». Это составной оператор.",
        "n05": "Запомни. После «зэн» и после «элс» можно поставить только одну команду. Несколько команд "
               "объединяют словами «бегин» и «энд» — получается составной оператор.",
    }
    CUT = [("старт", 0, "листинг", 0, {"hold": 2.5}), ("листинг", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Фонарь горит днём"), ("листинг", "Как идёт программа"), ("правило", "Слова begin и end"),
                ("чиним", "Чиним схему"), ("вечер", "Наступает ночь"), ("вывод", "Что запомнить")]
    HOOK = ("датчик", -3, 150)           # фонарь горит днём; Тим ставит перед ним датчик ночи — и фонарь гаснет
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("только одну", "badge:1", "ПОСЛЕ THEN — ОДНА КОМАНДА", "", 0, (255, 255, 255)),
            ("объединяют", "badge:+", "НЕСКОЛЬКО — В BEGIN … END", "", 0, (255, 255, 255)),
            ("составной оператор", "badge:!", "ЭТО СОСТАВНОЙ ОПЕРАТОР", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ФОНАРЬ", "ГОРИТ ДНЁМ!"],
        # У верха широкого кадра — листинг: подпись крючка в одну строку стоит под ним, над облачками.
        "hook_text_wide": ["ФОНАРЬ ГОРИТ ДНЁМ!"],
        "hook_text_y": 0.36,
        "hook_say": "Я же написал: если ночь!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ФОНАРЬ ГОРИТ НОЧЬЮ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, зачем нужны слова «бегин» и «энд». Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Наклейка — справа от домика, на фоне стены: слева от неё огоньки, датчики, дверь и лампа.
        "thumbs": {"a": ["ФОНАРЬ", "ГОРИТ ДНЁМ!"], "b": ["ДВА ДЕЛА —", "ОДНА ВЕТКА!"],
                   "sticker": "BEGIN…END", "sticker_a": (0.71, 0.51), "sticker_b": (0.71, 0.51),
                   "sticker_shorts": (0.5, 0.6), "lines_y_a": 0.13, "lines_y_b": 0.13},
        # Превью — схема крупно, ниже листинга и правее экрана: A — день, лампа горит (ошибка); B — ночь.
        "thumb_a_at": ("старт", 0.5), "thumb_a_crop": (848, 470, 1.5),
        "thumb_b_at": ("ночь", 1.0), "thumb_b_crop": (848, 470, 1.5),
        "yt_title": "Зачем нужны begin и end? Составной оператор | Мур-Глитч",
        "yt_alt": ["Фонарь горит днём! Как сделать несколько дел в одной ветке",
                   "Два дела — одна ветка: слова begin и end в Паскале"],
        "yt_about": [
            "Кир написал программу: если ночь — закрой дверь и зажги фонарь. Но фонарь горит и днём! "
            "После then можно поставить только одну команду, и вторая в развилку не попала. Чтобы в ветку "
            "вошли обе, их заключают между словами begin и end — получается составной оператор. Котики "
            "в игре «Мур-Глитч» читают программу строка за строкой и чинят схему.",
            "Схема в ролике настоящая: огоньки, датчики дня и ночи, дверь на луче и лампа. Ночь наступает "
            "ускоренно, дверь закрывается сама, лампа загорается сама. Значение «night» мы читаем с датчика. "
            "Листинг, экран и подписи мы нарисовали: сама программа схемой не управляет.",
        ],
        "yt_remember": ["после then и после else можно поставить только одну команду;",
                        "несколько команд заключают между словами begin и end;",
                        "begin … end вместе с командами — составной оператор;",
                        "отступы помогают читать программу, но компьютер на них не смотрит."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "begin end", "составной оператор", "условный оператор", "ветвление",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: запиши правило «если идёт дождь — возьми зонт и надень сапоги». "
                   "Какие команды нужно заключить между begin и end? Что будет, если про них забыть?",
        "yt_shorts": "Фонарь горит днём! Зачем нужны begin и end",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        log, door_tile = T["LOG"], T["LIGHT_DOOR"]
        EMB, SEN, HUT, WALL = cls.EMB, cls.SEN, cls.HUT, cls.WALL
        top, low = G - 1, G                          # ряд луча лампы и ряд луча дверцы
        lamp, day_sensor, night_sensor = (HUT, top), (SEN, low), (SEN, top)
        gold, sky = "#FFD86E", "#8CEBFF"
        home = int(spot["tim"])
        seen = {}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Что Тим читает в листинге — в его облачке (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def state():
            """Что сейчас в игре: ночь ли (датчик «день» у двери луч не пропускает), горит ли лампа,
            открыта ли дверь."""
            ack = tim.act([{"setup": {"probe": [HUT, low, HUT, low]}, "dur": 0}, {"wait": 0.05}])
            rows = (ack.get("probe") or {}).get("rows") or []
            opened = bool(rows) and int(rows[0][0]) == T["LIGHT_DOOR_OPEN"]
            return {"night": not lit(ack, day_sensor), "lamp": lit(ack, lamp), "door": opened}

        def expect(name, **want):
            """Сверка с игрой: ночь, лампа и дверь — такие, как сказано в реплике."""
            seen.update(state())
            S.note(name, dict(seen))
            wrong = {key: seen[key] for key, value in want.items() if seen[key] != value}
            if wrong:
                raise RuntimeError(f"{name}: в игре {seen}, а нужно {want}")

        def memory():
            return {"board": [{"id": "m", "set": [[0, 0, "true" if seen["night"] else "false"]]}]}

        def condition():
            """Строка if: значение night — с датчика двери. Оно ложится на табло, ответ — в облачко Тима."""
            seen.update(state())
            act(dict(bar(1), **memory(), **calc("ночь? — да, ночь!" if seen["night"] else "ночь? — нет, день")))

        def shine(cell):
            return {"glow": [{"id": "it", "rect": [cell[0], cell[1], cell[0], cell[1]], "t": 0.5, "to": 0.9,
                              "sec": 0.3, "pulse": True}]}

        def names(night_label):
            """Подписи схемы: фонарь над лампой, дверь и датчик «день» под полом, датчик «ночь» над своим датчиком."""
            tags = [{"at": [HUT + 0.5, top - 0.4], "text": "фонарь", "color": gold},
                    {"at": [HUT + 0.5, 42.75], "text": "дверь", "color": gold},
                    {"at": [SEN + 0.5, 42.75], "text": "день", "color": sky}]
            if night_label:
                tags.append({"at": [SEN + 0.5, top - 0.4], "text": "ночь", "color": sky})
            return {"tags": tags}

        EP.prepare(tim, kir)
        kir.act([{"goto": [int(spot["kir"]), G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Будка: дверца на луче, над ней лампа-фонарь, за ними стена из брёвен — луч дальше не идёт.
        hut = [[WALL, top, log], [WALL, low, log], [HUT, low, door_tile]]
        build = [[EMB, low, "Ember", 0, GREEN], [SEN, low, "Sensor", 0], [EMB, top, "Ember", 0, GREEN],
                 [HUT, top, "SignalLamp"]]
        stands = [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]
        tim.act([{"setup": {"teleport": stands, "give": [[TIM, I["SENSOR"], 1]], "set": hut}}, {"wait": 0.3},
                 {"setup": {"build": build}},
                 {"setup": {"machine_set": [[EMB, low, {"coal": 8}], [EMB, top, {"coal": 8}]]}}, {"wait": 0.8}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        act(names(False))
        expect("старт: день, лампа горит мимо датчика, дверь открыта", night=False, lamp=True, door=True)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Фонарь горит днём, хотя в программе — «если ночь»: на этих словах Кира встаёт листинг его программы.
        # Смотрим, как компьютер её читает: рядом появляется табло переменной night.
        listing = {"code": [{"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 26,
                             "lines": cls.KIRS, "line": 0, "screen_cols": 12}]}
        memory_board = {"board": [{"id": "m", "at": list(spot["memory"]), "cell": [30, 12], "head": ["night"],
                                   "cells": [[""]], "tone": "screen"}]}

        def opened():
            act(memory_board)
            marked("листинг")

        key = "k01"
        speak(key, [(at_phrase(S, key, "Я же написал", -0.1), lambda: act(listing))])
        key = "t01"
        speak(key, [(at_phrase(S, key, "как компьютер", -0.2), opened)])

        # 2. День: условие ложно, команда после then пропущена, а вторая команда — вне развилки.
        key = "n01"

        def outside():
            """Третья строка встаёт без отступа: в развилку она не входит, как бы её ни сдвинул Кир."""
            real = {"code": [{"id": "p", "set": [[3, cls.KIRS[2].strip()]], "line": 3}]}
            act(dict(real, **calc("она — вне развилки")))

        def always():
            """Команда печатается на экране; лампа в игре и правда горит."""
            act(dict(bar(3, screen=[], type="зажги фонарь"), **shine(lamp), **calc("")))

        skip_at = at_phrase(S, key, "Команду после", -0.1)
        out_at = max(skip_at + 1.2, at_phrase(S, key, "А вторая", -0.1))
        always_at = max(out_at + 1.2, at_phrase(S, key, "она выполняется", -0.1))
        speak(key, [(0.3, condition),
                    (skip_at - 0.35, lambda: act(calc(""))),
                    (skip_at, lambda: act(dict(bar(2), **calc("эту — пропускаем")))),
                    (out_at - 0.35, lambda: act(calc(""))),
                    (out_at, outside),
                    (always_at, always),
                    (S.dur[key] - 0.1, lambda: act({"glow": False}))], pause=0.4)
        expect("программа Кира днём", night=False, lamp=True, door=True)

        # 3. После then — только одна команда. Две команды заключают между begin и end: составной оператор.
        marked("правило")
        key = "n02"
        roomy = [cls.FIXED[0], "", cls.FIXED[2], cls.FIXED[3], ""]
        begin_at = at_phrase(S, key, "«begin»", -0.2)
        end_at = max(begin_at + 0.5, at_phrase(S, key, "«end»", -0.2))
        whole_at = max(end_at + 1.2, at_phrase(S, key, "Это составной", -0.1))

        def word(number, **more):
            """Слово begin или end встаёт на своё место в листинге."""
            return dict({"code": [{"id": "p", "set": [[number, cls.FIXED[number - 1]]], "line": number}]}, **more)

        def whole():
            """Полоса пробегает от begin до end: четыре строки — одна команда."""
            tim.act([{"setup": dict(bar(2), **calc("составной оператор")), "dur": 0}, {"wait": 0.25},
                     {"setup": bar(3), "dur": 0}, {"wait": 0.25}, {"setup": bar(4), "dur": 0}, {"wait": 0.25},
                     {"setup": bar(5), "dur": 0}])

        speak(key, [(0.3, lambda: act(dict(bar(2), **calc("после then — одна команда")))),
                    (at_phrase(S, key, "Чтобы", -0.4), lambda: act(dict(bar(0), **calc("")))),
                    (at_phrase(S, key, "их заключают", -0.1),
                     lambda: act({"code": [{"id": "p", "lines": roomy, "line": 0, "screen": False}]})),
                    (begin_at, lambda: act(word(2, **calc("begin — начало, end — конец")))),
                    (end_at, lambda: act(word(5))),
                    (whole_at - 0.45, lambda: act(calc(""))),
                    (whole_at, whole),
                    (S.dur[key] - 0.2, lambda: act(dict(bar(0), **calc(""))))], pause=0.3)

        # 4. В схеме — та же правка: перед лампой встаёт датчик «ночь». Тим ставит и переключает его сам —
        # молча: облачко над ним закрыло бы подпись датчика.
        marked("чиним")
        S.say(tim, "t02", pause=0.3)
        marked("датчик")

        def fixed():
            tim.act([{"goto": [spot["reach"], G], "max": 6}, {"face": 1}])
            if not EP.place(S, tim, night_sensor, I["SENSOR"], turns=1):
                S.note("датчик поставил режиссёр")
                tim.act([{"setup": {"build": [[SEN, top, "Sensor", 0]]}}, {"wait": 0.2}])
            mode = (EP.machines(tim, (SEN, top, SEN, top)).get(night_sensor) or {}).get("dir")
            if mode != 1:
                S.note("датчик переключил режиссёр, было", mode)
                tim.act([{"setup": {"build": [[SEN, top, "Sensor", 1]]}}, {"wait": 0.3}])
            tim.act([{"setup": names(True), "dur": 0}, {"goto": [home, G], "max": 6}, {"face": -1}, {"wait": 0.2}])

        fixed()
        expect("датчик «ночь» перед лампой, день", night=False, lamp=False, door=True)

        # 5. Днём программа с begin и end пропускает обе команды.
        key = "n03"

        def skipped():
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3},
                     {"setup": dict(bar(0), **calc("обе — пропускаем")), "dur": 0}])

        speak(key, [(0.3, condition),
                    (at_phrase(S, key, "пропускает", -0.4), skipped),
                    (at_phrase(S, key, "экран пуст", -0.1), lambda: act(bar(0, screen=[]))),
                    (at_phrase(S, key, "фонарь не горит", -0.1), lambda: act(dict(shine(lamp), **calc(""))))],
              pause=0.4)
        if seen["night"] or seen["lamp"]:
            raise RuntimeError(f"днём после правки: {seen}")

        # 6. Ночь: условие истинно — выполняются обе команды. Дверь закрывается, лампа загорается сами.
        marked("вечер")
        act({"glow": False})
        S.say(tim, "k02", pause=0.1)
        key = "n04"

        def dusk():
            """Темнеет; как только датчики сработали — программа идёт по строкам: условие, обе команды, end."""
            ack = tim.act([{"setup": {"time_lapse": {"to": 0.72, "sec": cls.DUSK}}, "dur": 0}, {"wait": 0.1}])
            first = ack["end_frame"]
            while not lit(ack, lamp) and (ack["end_frame"] - first) / 30.0 < cls.DUSK + 4.0:
                ack = tim.act([{"wait": 0.1}])
            S.note("ночь: лампа зажглась через", round((ack["end_frame"] - first) / 30.0, 1))
            seen.update(state())
            tim.act([{"setup": dict(bar(1), **memory(), **calc("ночь? — да, ночь!")), "dur": 0}, {"wait": 0.7},
                     {"setup": bar(3, type="закрой дверь"), "dur": 0}, {"wait": 0.7},
                     {"setup": bar(4, type="зажги фонарь"), "dur": 0}, {"wait": 0.7},
                     {"setup": dict(bar(5), **calc("")), "dur": 0}])
            marked("ночь")                         # кадр превью: ночь, дверь закрыта, лампа горит, облачков нет

        speak(key, [(0.1, dusk)], pause=0.5)
        expect("ночь", night=True, lamp=True, door=False)
        ack = tim.act([{"wait": 0.05}])
        film = (ack.get("status") or {}).get("film") or {}
        typed = ((film.get("codes") or {}).get("p") or {}).get("screen")
        S.note("экран ночью", typed)
        if typed != ["закрой дверь", "зажги фонарь"]:
            raise RuntimeError(f"на экране {typed}")
        S.say(tim, "k03", pause=0.4)

        # 7. Вывод.
        act(bar(0))
        marked("вывод")
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i46"] = I46


# ------------------------------------------------------------------ I47. ВЛОЖЕННЫЕ РАЗВИЛКИ
class I47:
    """Что делать, если дорог больше двух: одна развилка внутри другой. «Термометр котиков» — линейка под полом
    от минус трёх до трёх: слева от нуля пол снежный, справа — песок. Программа читает, на какой клетке стоит
    Кир, и отвечает: «мороз», «ноль» или «тепло» — три ответа, значит, две развилки, вторая стоит в ветке else
    первой. Блок-схема с двумя ромбами: огонёк шага идёт по стрелкам «да» и «нет». Вторая запись — три проверки
    подряд: ответ тот же, но проверок всегда три. Третья — программа Кира: else стоит под первым if, а относится
    к ближайшему — и в мороз программа отвечает «тепло». Клетку Кира и пол под ним режиссёр читает из игры
    (снег и песок — тайлы карты), ответ считается по клетке. Рисунок съёмки — листинг, блок-схема, экран,
    подписи и облачко проверки у Тима."""

    SERIES = "informatics"
    TITLE = ("Что делать, если дорог больше двух?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ТРИ ДОРОГИ —", "ДВЕ РАЗВИЛКИ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    # zero — клетка нуля линейки: отметка t стоит в клетке zero + t. Листинг — слева вверху, экран под ним —
    # в одну строку. Блок-схема вытянута в ряд: в широком кадре она справа от листинга, в вертикальном — над ним.
    # flow — середина первого ромба.
    WIDE = {"tim": 359, "zero": 365, "code": (356.0, 32.3), "flow": (365.9, 33.4)}
    TALL = {"tim": 360.5, "zero": 365, "code": (360.0, 32.8), "flow": (362.2, 29.6)}
    SPAN = 3                             # линейка — от минус трёх до трёх
    START = -3                           # где Кир стоит в начале: рядом с Тимом
    STANDS = (-2, 3, 0, -2)              # мороз, тепло, ноль — и снова мороз, для программы Кира
    NESTED = ["readln(t);", "if t < 0", "  then write('мороз')", "  else if t = 0", "    then write('ноль')",
              "    else write('тепло')"]
    THREE = ["readln(t);", "if t < 0 then write('мороз');", "if t = 0 then write('ноль');",
             "if t > 0 then write('тепло')"]
    KIRS = ["readln(t);", "if t <= 0 then", "  if t = 0", "    then write('ноль')", "else write('тепло')"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, у развилки две дороги. А у термометра три ответа!"),
        "t01": ("t", "Значит, развилок будет две — одна внутри другой. Встань на минус два!"),
        "n01": ("n", "Первая развилка спрашивает: температура меньше нуля? Если да — ответ «мороз». Если нет — "
                     "в ветке «else» стоит вторая развилка: ноль это или тепло."),
        "n02": ("n", "Кир на минус двух: меньше нуля — да. Ответ «мороз», вторая развилка не понадобилась."),
        "k02": ("k", "А если не то и не другое?"),
        "n03": ("n", "Плюс три. Меньше нуля — нет. Равно нулю — тоже нет. Остаётся третья дорога — «тепло»."),
        "n04": ("n", "То же можно записать тремя проверками подряд. Кир встал на ноль: ответ верный, "
                     "но проверок всегда три."),
        "k03": ("k", "А я напишу по-своему!"),
        "t02": ("t", "Проверь её на морозе!"),
        "k04": ("k", "Тепло?! Тут же мороз!"),
        "n05": ("n", "Кир писал «else» для первого «if». Но «else» всегда относится к ближайшему «if» — "
                     "здесь ко второму. Минус два меньше нуля, но не ноль — вот и вышло «тепло»."),
        "n06": ("n", "Запомни. Когда дорог больше двух, одну развилку вкладывают в другую. Слово «else» "
                     "относится к ближайшему «if». А одну и ту же задачу можно записать по-разному."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n01": "Первая развилка спрашивает: температура меньше нуля? Если да — ответ «мороз». Если нет — "
               "в ветке «элс» стоит вторая развилка: ноль это или тепло.",
        "n05": "Кир писал «элс» для первого «иф». Но «элс» всегда относится к ближайшему «иф» — "
               "здесь ко второму. Минус два меньше нуля, но не ноль — вот и вышло «тепло».",
        "n06": "Запомни. Когда дорог больше двух, одну развилку вкладывают в другую. Слово «элс» "
               "относится к ближайшему «иф». А одну и ту же задачу можно записать по-разному.",
    }
    CUT = [("старт", 0, "вложенные", 0, {"hold": 2.5}), ("вложенные", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Три ответа"), ("вложенные", "Развилка в развилке"), ("другое", "Не то и не другое"),
                ("подряд", "Три проверки подряд"), ("своя", "Чьё это else?"), ("вывод", "Что запомнить")]
    HOOK = ("мороз", -3, 150)            # Кир встаёт на минус два, а его программа отвечает «тепло»
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("вкладывают", "badge:2", "ТРИ ДОРОГИ — ДВЕ РАЗВИЛКИ", "", 0, (255, 255, 255)),
            ("относится", "badge:!", "ELSE — К БЛИЖАЙШЕМУ IF", "", 0, (255, 216, 110)),
            ("одну и ту же", "badge:=", "ЗАПИСАТЬ МОЖНО ПО-РАЗНОМУ", "", 0, (255, 255, 255))]}),
    ]
    PACK = {
        "hook_text": ["«ТЕПЛО» —", "В МОРОЗ?!"],
        # У верха широкого кадра — листинг и экран: подпись крючка в одну строку стоит под ними, над облачками.
        "hook_text_wide": ["«ТЕПЛО» — В МОРОЗ?!"],
        "hook_text_y": 0.425,
        "hook_say": "Тепло?! Тут же мороз!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ТРИ ДОРОГИ — ДВЕ РАЗВИЛКИ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как программа выбирает из трёх дорог. Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Наклейка стоит сбоку от Кира: внизу кадра превью — линейка.
        "thumbs": {"a": ["«ТЕПЛО» —", "В МОРОЗ?!"], "b": ["ТРИ ДОРОГИ —", "ДВЕ РАЗВИЛКИ!"],
                   "sticker": "ELSE IF", "sticker_a": (0.62, 0.6), "sticker_b": (0.42, 0.6),
                   "sticker_shorts": (0.5, 0.6), "lines_y_a": 0.13, "lines_y_b": 0.13},
        # Превью — линейка крупно, ниже листинга и экрана: A — Кир на минус двух, а ответ «тепло» (в этом кадре
        # нет блок-схемы: на обложке Shorts заголовок встал бы поверх неё); B — Кир на плюс трёх.
        "thumb_a_at": ("жара", 0.9), "thumb_a_crop": (640, 502, 1.65),
        "thumb_b_at": ("тепло", 1.0), "thumb_b_crop": (640, 502, 1.65),
        "yt_title": "Что делать, если дорог больше двух? Вложенные развилки | Мур-Глитч",
        "yt_alt": ["Три дороги — две развилки! Как вложить один if в другой",
                   "«Тепло» — в мороз?! Чьё это else"],
        "yt_about": [
            "У развилки две дороги. А если ответов три: мороз, ноль или тепло? Тогда одну развилку "
            "вкладывают в другую. Котики в игре «Мур-Глитч» ходят по линейке-термометру, а программа "
            "отвечает, что под лапами. Ту же задачу записывают тремя проверками подряд. А потом Кир "
            "пишет программу по-своему — и в мороз она отвечает «тепло»: слово else относится "
            "к ближайшему if.",
            "Линейка в ролике настоящая: слева от нуля пол снежный, справа — песок. Клетку, на которой "
            "стоит Кир, мы читаем из игры, и ответ программы зависит от неё. Листинг, блок-схему, экран "
            "и подписи мы нарисовали.",
        ],
        "yt_remember": ["когда вариантов больше двух, одну развилку вкладывают в другую;",
                        "слово else относится к ближайшему if;",
                        "одну задачу можно записать по-разному: вложенными развилками или проверками подряд;",
                        "у проверок подряд выполняются все условия, даже когда ответ уже найден."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "Паскаль", "Pascal",
                    "if else", "вложенные ветвления", "условный оператор", "блок-схема",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #Паскаль",
        "yt_home": "Попробуй дома: придумай правило для оценки за контрольную — «отлично», «хорошо» или "
                   "«надо подучить». Сколько развилок понадобится? А сколько проверок подряд?",
        "yt_shorts": "«Тепло» — в мороз?! Чьё это else",
        "yt_playlist": "Информатика с котиками: первые программы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        snow, sand = T["SNOW"], T["SAND"]
        zero, reach = spot["zero"], cls.SPAN
        cold, plain, warm = "#8CEBFF", "#FFFFFF", "#FFB36B"
        box, scene = {}, {"was": []}

        def bar(number, **more):
            return {"code": [dict({"id": "p", "line": number}, **more)]}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Проверка условия в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def think(text, **setup):
            """Новое облачко Тима — после короткой паузы без облачка: смена текста на месте в кадре почти не видна."""
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}, {"setup": dict(setup, **calc(text)), "dur": 0}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def where():
            """Отметка линейки, на которой стоит Кир, — по игре."""
            return int(kir.status()["player"]["pos"][0] // 16) - zero

        def walk(mark):
            """Кир идёт на отметку mark; где он встал, читается из игры."""
            kir.soft([{"goto": [zero + mark, G], "max": 6}, {"face": -1}])
            if where() != mark:
                raise RuntimeError(f"Кир на отметке {where()}, а шёл на {mark}")

        def read():
            """Программа читает «t»: это отметка под Киром. Пол под ним — снег при минусе, песок при плюсе."""
            t = where()
            floor = EP.tile(tim, (zero + t, G + 1))
            if (floor == snow) != (t < 0) or (floor == sand) != (t > 0):
                raise RuntimeError(f"на отметке {t} под лапами тайл {floor}")
            box["t"] = t
            return t

        def lit_cell(t):
            """Пол под отметкой t подсвечен: отсюда программа берёт «t»."""
            return {"glow": [{"id": "t", "rect": [zero + t, G + 1, zero + t, G + 1], "t": 0.5, "to": 0.9,
                              "sec": 0.3, "pulse": True}]}

        def ruler():
            """Числа линейки под полом: минус — голубые, ноль — белый, плюс — оранжевые."""
            return {"tags": [{"at": [zero + t + 0.5, 42.75], "text": str(t),
                              "color": cold if t < 0 else warm if t > 0 else plain}
                             for t in range(-reach, reach + 1)]}

        def answer(t):
            """Что отвечают вложенные развилки и три проверки подряд."""
            return "мороз" if t < 0 else "ноль" if t == 0 else "тепло"

        def kirs_answer(t):
            """Что отвечает программа Кира, как её читает компьютер: else — пара ближайшего if, второго."""
            if t <= 0:
                return "ноль" if t == 0 else "тепло"
            return None

        def screen():
            ack = tim.act([{"wait": 0.05}])
            film = (ack.get("status") or {}).get("film") or {}
            return ((film.get("codes") or {}).get("p") or {}).get("screen")

        # Блок-схема: два ромба в ряд, стрелки «нет» идут вправо, «да» — вниз, к ответам.
        shapes = {"q1": {"id": "q1", "kind": "if", "text": "t < 0?", "at": [0, 0], "size": [2.6, 1.375]},
                  "frost": {"id": "frost", "kind": "io", "text": "мороз", "at": [0, 2.0], "size": [2.2, 0.875]},
                  "q2": {"id": "q2", "kind": "if", "text": "t = 0?", "at": [3.5, 0], "size": [2.6, 1.375]},
                  "zero": {"id": "zero", "kind": "io", "text": "ноль", "at": [3.5, 2.0], "size": [2.2, 0.875]},
                  "warm": {"id": "warm", "kind": "io", "text": "тепло", "at": [6.8, 0], "size": [2.2, 0.875]}}
        arrows = [["q1", "frost", "да"], ["q1", "q2", "нет"], ["q2", "zero", "да"], ["q2", "warm", "нет"]]
        whole = ["q1", "frost", "q2", "zero", "warm"]

        def chart(names, **more):
            """Схема из блоков names: она растёт вслед за словами рассказчицы."""
            links = [arrow for arrow in arrows if arrow[0] in names and arrow[1] in names]
            entry = {"id": "f", "at": list(spot["flow"]), "nodes": [shapes[name] for name in names], "links": links}
            return {"flow": [dict(entry, **more)]}

        def step(path):
            return {"flow": [{"id": "f", "walk": path, "speed": 4, "pause": 0.3}]}

        if tuple(answer(t) for t in cls.STANDS[:3]) != ("мороз", "тепло", "ноль") or cls.STANDS[3] >= 0:
            raise RuntimeError("отметки не те, что в репликах")
        if (cls.STANDS, kirs_answer(cls.STANDS[3])) != ((-2, 3, 0, -2), "тепло"):
            raise RuntimeError("отметки не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [zero + cls.START, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        floor = [[zero + t, G + 1, snow if t < 0 else sand] for t in range(-reach, reach + 1) if t != 0]
        stands = [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(zero + cls.START)]
        tim.act([{"setup": {"teleport": stands}}, {"wait": 0.3}, {"setup": {"set": floor}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        act(ruler())
        S.note("Кир на отметке", read())
        if box["t"] != cls.START:
            raise RuntimeError(f"Кир на отметке {box['t']}")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Три ответа — две развилки: вторая стоит в ветке else первой. Кир встаёт на минус два.
        S.say(tim, "k01", pause=0.3)
        key = "t01"
        speak(key, [(at_phrase(S, key, "Встань", -0.1), lambda: walk(cls.STANDS[0]))])
        listing = {"code": [{"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 1, "cols": 23,
                             "lines": cls.NESTED, "line": 0, "screen_cols": 8}]}

        def opened():
            act(listing)
            marked("вложенные")

        key = "n01"
        first_at = at_phrase(S, key, "температура", -0.1)
        yes_at = max(first_at + 1.0, at_phrase(S, key, "Если да", -0.1))
        no_at = max(yes_at + 1.0, at_phrase(S, key, "Если нет", -0.1))
        second_at = max(no_at + 1.0, at_phrase(S, key, "вторая развилка", -0.1))
        three_at = max(second_at + 0.9, at_phrase(S, key, "ноль это", -0.1))
        speak(key, [(0.3, opened),
                    (first_at, lambda: act(dict(bar(2), **chart(["q1"], active="q1", grow=0.3)))),
                    (yes_at, lambda: act(dict(bar(3), **chart(["q1", "frost"], active="frost")))),
                    (no_at, lambda: act(dict(bar(4), **chart(["q1", "frost", "q2"], active="q2")))),
                    (second_at, lambda: act(dict(bar(4), **chart(whole, active="q2")))),
                    (three_at, lambda: act(dict(bar(0), **chart(whole, active=""),
                                                **calc("три ответа — две развилки")))),
                    (S.dur[key] - 0.2, lambda: act(calc("")))], pause=0.4)

        # 2. Минус два: хватило первой развилки. Плюс три: «нет», снова «нет» — и третья дорога.
        def asked(note=True):
            """Программа читает «t»: клетка под Киром подсвечена, экран чист."""
            t = read()
            more = calc(f"t = {t}: меньше нуля?") if note else {}
            act(dict(bar(1, screen=[]), **lit_cell(t), **more))

        def first_check():
            t = box["t"]
            think(f"{t} < 0 — {'да' if t < 0 else 'нет'}", **bar(2), **step(["q1", "frost" if t < 0 else "q2"]))

        def second_check():
            t = box["t"]
            think(f"{t} = 0 — {'да' if t == 0 else 'нет'}", **bar(4), **step(["q2", "zero" if t == 0 else "warm"]))

        def printed(name):
            """Ответ печатается на экране; облачко убрано — через секунду кадр превью."""
            text = answer(box["t"])
            act(dict(bar({"мороз": 3, "ноль": 5, "тепло": 6}[text], type=text), **calc("")))
            marked(name)

        key = "n02"
        speak(key, [(0.2, asked),
                    (at_phrase(S, key, "меньше нуля", -0.2), first_check),
                    (at_phrase(S, key, "Ответ", -0.2), lambda: printed("холод")),
                    (at_phrase(S, key, "вторая развилка", 0.0), lambda: act(calc("вторая не нужна"))),
                    (S.dur[key] - 0.2, lambda: act(calc("")))], pause=0.3)
        S.note("Кир на отметке", box["t"], "экран", screen())
        if (box["t"], screen()) != (cls.STANDS[0], ["мороз"]):
            raise RuntimeError(f"мороз: t = {box['t']}, экран {screen()}")
        marked("другое")
        key = "k02"
        speak(key, [(at_phrase(S, key, "не то", 0.3), lambda: walk(cls.STANDS[1]))], pause=0.2)
        key = "n03"
        speak(key, [(0.2, lambda: asked(note=False)),
                    (at_phrase(S, key, "Меньше нуля", 0.0), first_check),
                    (at_phrase(S, key, "Равно нулю", -0.1), second_check),
                    (at_phrase(S, key, "«тепло»", -0.3), lambda: printed("тепло"))], pause=0.3)
        S.note("Кир на отметке", box["t"], "экран", screen())
        if (box["t"], screen()) != (cls.STANDS[1], ["тепло"]):
            raise RuntimeError(f"тепло: t = {box['t']}, экран {screen()}")

        # 3. Та же задача — тремя проверками подряд. Кир на нуле: ответ тот же, а проверок всегда три.
        marked("подряд")
        key = "n04"

        def rewritten():
            act({"flow": [{"id": "f", "remove": True}], "glow": False,
                 "code": [{"id": "p", "lines": cls.THREE, "cols": 28, "line": 0, "screen": False}]})

        def three():
            """Кир встаёт на ноль — и программа делает три проверки, каждая со своим номером в облачке."""
            walk(cls.STANDS[2])
            t = read()
            act(dict(bar(1), **lit_cell(t)))
            checks = [(2, t < 0, f"{t} < 0"), (3, t == 0, f"{t} = 0"), (4, t > 0, f"{t} > 0")]
            for number, (line, holds, text) in enumerate(checks, 1):
                more = {"screen": [], "type": answer(t)} if holds else {}
                think(f"{number}: {text} — {'да' if holds else 'нет'}", **bar(line, **more))
                tim.act([{"wait": 0.55}])
            box["checks"] = len(checks)

        speak(key, [(0.2, rewritten),
                    (at_phrase(S, key, "Кир встал", -0.9), three),
                    (S.dur[key] - 0.1, lambda: act(dict(bar(0), **calc(""))))], pause=0.4)
        S.note("Кир на отметке", box["t"], "проверок", box["checks"], "экран", screen())
        if (box["t"], box["checks"], screen()) != (cls.STANDS[2], 3, ["ноль"]):
            raise RuntimeError(f"ноль: t = {box['t']}, экран {screen()}")

        # 4. Программа Кира: else стоит под первым if, а относится к ближайшему. В мороз она отвечает «тепло».
        marked("своя")
        key = "k03"

        def own():
            act({"glow": False, "code": [{"id": "p", "lines": cls.KIRS, "cols": 23, "line": 0, "screen": False}]})

        speak(key, [(at_phrase(S, key, "по-своему", -0.3), own)], pause=0.2)
        marked("мороз")
        key = "t02"

        def frost():
            """Кир встаёт на минус два; программа идёт по строкам без остановок и печатает ответ."""
            walk(cls.STANDS[3])
            t = read()
            box["said"] = kirs_answer(t)
            tim.act([{"setup": dict(bar(1), **lit_cell(t)), "dur": 0}, {"wait": 0.35},
                     {"setup": bar(2), "dur": 0}, {"wait": 0.35}, {"setup": bar(3), "dur": 0}, {"wait": 0.35},
                     {"setup": bar(5, screen=[], type=box["said"]), "dur": 0}])
            marked("жара")                      # кадр превью: Кир на снегу, на экране «тепло», облачков нет

        speak(key, [(at_phrase(S, key, "на морозе", -0.2), frost)], pause=0.0)
        tim.act([{"wait": 1.1}])
        S.note("Кир на отметке", box["t"], "его программа отвечает", box["said"], "экран", screen())
        if (box["t"], box["said"], screen()) != (cls.STANDS[3], "тепло", ["тепло"]):
            raise RuntimeError(f"программа Кира: t = {box['t']}, экран {screen()}")
        S.say(tim, "k04", pause=0.3)
        key = "n05"
        t = box["t"]
        nearest_at = at_phrase(S, key, "Но «else»", 0.0)
        here_at = max(nearest_at + 1.6, at_phrase(S, key, "здесь ко второму", -0.1))
        run_at = max(here_at + 1.2, at_phrase(S, key, "Минус два", -0.1))
        zero_at = max(run_at + 1.0, at_phrase(S, key, "но не ноль", -0.1))
        out_at = max(zero_at + 1.0, at_phrase(S, key, "вот и вышло", -0.1))
        real = {"code": [{"id": "p", "set": [[5, "  " + cls.KIRS[4]]], "line": 5}]}
        speak(key, [(0.3, lambda: act(dict(bar(5), **calc("else — чьё оно?")))),
                    (nearest_at - 0.4, lambda: act(calc(""))),
                    (nearest_at, lambda: act(dict(real, **calc("else — к ближайшему if")))),
                    (here_at - 0.35, lambda: act(calc(""))),
                    (here_at, lambda: act(dict(bar(3), **calc("здесь — ко второму")))),
                    (run_at - 0.35, lambda: act(calc(""))),
                    (run_at, lambda: act(dict(bar(2), **calc(f"{t} <= 0 — да")))),
                    (zero_at, lambda: think(f"{t} = 0 — нет", **bar(3))),
                    (out_at, lambda: act(dict(bar(5), **calc(""))))], pause=0.5)

        # 5. Вывод.
        act({"glow": False, **bar(0)})
        marked("вывод")
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i47"] = I47


# ------------------------------------------------------------------ I23. БЛОК-СХЕМА
class I23:
    """Как нарисовать алгоритм: блок-схема. Тот же алгоритм с досками, что в I22, — отрезай от длинной короткую,
    пока не сравняются, — но рисунком. Блоки встают по одному: овал — начало и конец, ромб — вопрос с двумя
    выходами, прямоугольник — действие; стрелка назад — повторение. Потом по стрелкам идёт огонёк шага, а доски
    режутся: шесть и четыре, два и четыре, два и два — «да», конец. Доски — два ряда настоящих блоков; их длины
    режиссёр читает с карты тайлов, и путь огонька считается по ним. В конце — настоящая развилка игры: датчик
    «день» пропускает луч в лампу, а ночью (она наступает ускоренно) — нет. Рисунок съёмки — блок-схемы, листинг
    в начале, подсветка куска доски, подписи и облачко проверки у Тима."""

    SERIES = "informatics"
    TITLE = ("Как нарисовать алгоритм?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("АЛГОРИТМ", "МОЖНО НАРИСОВАТЬ!")
    CENTER = 365.5
    CAM_Y = 37.5                         # кадр на треть клетки выше обычного: над схемой — место подписи крючка
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    X0 = 361                             # левый край обеих досок
    KIR_X, TIM_X = X0 - 1, X0 + 9        # Кир слева, Тим справа; облачка проходят над досками
    LOW, TOP = G, G - 1                  # ряды досок: нижняя лежит на полу, верхняя — на ней
    PAIR = (6, 4)                        # длины досок, нижняя и верхняя: общая мерка — две клетки
    EMB, SEN, LAMP = 364, 365, 367       # настоящая развилка: огонёк, датчик «день», лампа — в ряду пола
    DUSK = 3.0                           # за сколько секунд наступает ночь
    # Блок-схема: в широком кадре — в ряд, под подписью крючка и над облачками; в вертикальном — столбиком,
    # над листингом. flow — середина ромба (в столбике — середина овала «начало»), small — ромб малой схемы
    # датчика. code — листинг трёх строк: он стоит в начале, пока схемы ещё нет.
    WIDE = {"code": (361.2, 33.0), "flow": (365.9, 34.4), "small": (363.0, 34.4)}
    TALL = {"code": (361.2, 28.6), "flow": (364.5, 27.0), "small": (362.3, 28.3)}
    PROGRAM = ["сравни доски", "от длинной отрежь короткую", "повтори, пока не равны"]
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, алгоритм словами я запомнил. А нарисовать его можно?"),
        "t01": ("t", "Можно! Каждому шагу — свой блок, а порядок покажут стрелки."),
        "n01": ("n", "Овал — это начало и конец. Ромб — вопрос, у него два выхода: «да» и «нет». "
                     "Прямоугольник — действие."),
        "k02": ("k", "А эта стрелка идёт назад!"),
        "t02": ("t", "Это повторение: пока доски не равны, режем снова."),
        "n02": ("n", "Идём по стрелкам. Шесть и четыре: равны? Нет — режем. Два и четыре: равны? Опять нет — "
                     "режем. Два и два: равны? Да — конец!"),
        "k03": ("k", "Ромб спрашивает — стрелки отвечают!"),
        "n03": ("n", "Круг из стрелок на схеме видно сразу. А в тексте повторение надо искать по словам."),
        "n04": ("n", "Развилки есть и в самой игре. Датчик дня — настоящий ромб: днём он пропускает луч, "
                     "и лампа горит. А ночью — нет."),
        "k04": ("k", "Лампа погасла: огонёк ушёл по стрелке «нет»!"),
        "n05": ("n", "Запомни. Блок-схема — это рисунок алгоритма. Овал — начало и конец, прямоугольник — "
                     "действие, ромб — вопрос с двумя выходами. Стрелки показывают порядок."),
    }
    CUT = [("старт", 0, "схема", 0, {"hold": 2.5}), ("схема", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Алгоритм словами"), ("схема", "Овал, ромб, прямоугольник"),
                ("идём", "Идём по стрелкам"), ("петля", "Круг из стрелок"), ("датчик", "Развилка в игре"),
                ("вывод", "Что запомнить")]
    HOOK = ("готово", -132, 150)         # второй кусок отрезан, доски равны — огонёк уходит по стрелке «да»
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("Овал", "badge:()", "ОВАЛ — НАЧАЛО И КОНЕЦ", "", 0, (255, 255, 255)),
            ("прямоугольник", "badge:[]", "ПРЯМОУГОЛЬНИК — ДЕЙСТВИЕ", "", 0, (255, 255, 255)),
            ("ромб", "badge:<>", "РОМБ — ВОПРОС: ДА ИЛИ НЕТ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["АЛГОРИТМ", "МОЖНО НАРИСОВАТЬ!"],
        # В широком кадре схема стоит под подписью в одну строку; в вертикальном она занимает верх кадра,
        # и подпись в две строки опущена под неё.
        "hook_text_wide": ["АЛГОРИТМ МОЖНО НАРИСОВАТЬ!"],
        "hook_text_y": 0.03,
        "hook_text_y_portrait": 0.45,
        "hook_say": "Ромб спрашивает — стрелки отвечают!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "АЛГОРИТМ НАРИСОВАН!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как нарисовать алгоритм. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью — схема крупно: заголовок в одну строку стоит над ней, доски и котики остаются ниже кадра.
        "thumbs": {"a": ["АЛГОРИТМ МОЖНО НАРИСОВАТЬ!"], "b": ["ДАТЧИК — ТОЖЕ РОМБ!"],
                   "shorts": ["АЛГОРИТМ", "МОЖНО НАРИСОВАТЬ!"],
                   "sticker": "БЛОК-СХЕМА", "sticker_a": (0.5, 0.88), "sticker_b": (0.5, 0.88),
                   "sticker_shorts": (0.5, 0.62), "lines_y_a": 0.10, "lines_y_b": 0.10, "lines_y_shorts": 0.40},
        "thumb_a_at": ("готово", 1.0), "thumb_a_crop": (640, 240, 1.5),
        "thumb_b_at": ("день", 0.3), "thumb_b_crop": (640, 240, 1.5),
        "yt_title": "Как нарисовать алгоритм? Блок-схема | Мур-Глитч",
        "yt_alt": ["Алгоритм можно нарисовать! Овал, ромб и прямоугольник",
                   "Ромб спрашивает — стрелки отвечают: что такое блок-схема"],
        "yt_about": [
            "Алгоритм можно записать словами, а можно нарисовать. Блок-схема — это рисунок алгоритма: овал — "
            "начало и конец, прямоугольник — действие, ромб — вопрос с двумя выходами, а стрелки показывают "
            "порядок. Котики в игре «Мур-Глитч» рисуют алгоритм Евклида — тот самый, с досками, — и идут "
            "по стрелкам: огонёк шага доходит до ромба, и доски режутся, пока не сравняются.",
            "Доски в ролике — настоящие блоки игры: их длины мы читаем из игры, и путь огонька зависит от них. "
            "Датчик дня, луч и лампа тоже настоящие, ночь наступает ускоренно. Блок-схемы, листинг и подписи "
            "мы нарисовали.",
        ],
        "yt_remember": ["блок-схема — рисунок алгоритма;",
                        "овал — начало и конец, прямоугольник — действие;",
                        "ромб — вопрос с двумя выходами: «да» и «нет»;",
                        "стрелки показывают порядок, а круг из стрелок — повторение."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "блок-схема", "алгоритм",
                    "алгоритм Евклида", "ромб овал прямоугольник", "ветвление", "цикл",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: нарисуй блок-схему утра. Начало — проснулся. Ромб — «сегодня в школу?». "
                   "Что будет на стрелке «да», а что — на стрелке «нет»?",
        "yt_shorts": "Алгоритм можно нарисовать! Блок-схема",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        X0, LOW, TOP = cls.X0, cls.LOW, cls.TOP
        EMB, SEN, LAMP = cls.EMB, cls.SEN, cls.LAMP
        log, air = T["LOG"], T["AIR"]
        gold, sky = "#FFD86E", "#8CEBFF"
        scene = {"pair": [0, 0], "trace": []}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Проверка в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def think(text, **setup):
            """Новое облачко Тима — после короткой паузы без облачка: смена текста на месте в кадре почти не видна."""
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}, {"setup": dict(setup, **calc(text)), "dur": 0}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def lengths():
            """Длины досок по карте тайлов: нижняя и верхняя."""
            ack = tim.act([{"setup": {"probe": [X0, TOP, X0 + 8, LOW]}, "dur": 0}, {"wait": 0.05}])
            rows = (ack.get("probe") or {}).get("rows") or [[], []]
            count = [sum(1 for tile in row if int(tile) == log) for row in rows]
            return count[1], count[0]

        def labels():
            """Подписи: длина — на первом блоке каждой доски; под полом — пары длин по шагам."""
            low, top = scene["pair"]
            tags = [{"at": [X0 + 0.5, LOW + 0.72], "text": str(low)}, {"at": [X0 + 0.5, TOP + 0.72], "text": str(top)},
                    {"at": [cls.CENTER, 42.75], "text": " → ".join(scene["trace"]), "color": gold}]
            return {"tags": tags}

        def piece():
            """Кусок на конце длинной доски длиной с короткую: (ряд, первая клетка, последняя клетка)."""
            low, top = scene["pair"]
            row, long, short = (LOW, low, top) if low > top else (TOP, top, low)
            return row, X0 + long - short, X0 + long - 1

        # Блок-схема. Блоки и стрелки одни и те же, расставлены по-разному: в широком кадре — в ряд,
        # в вертикальном — столбиком (там обратная стрелка сама обходит блоки слева).
        action = {"id": "cut", "kind": "op", "text": "от длинной\nотрежь короткую", "size": [4.75, 1.125]}
        if portrait:
            shapes = {"start": {"id": "start", "kind": "start", "text": "начало", "at": [0, 0]},
                      "q": {"id": "q", "kind": "if", "text": "равны?", "at": [0, 1.55]},
                      "end": {"id": "end", "kind": "end", "text": "конец", "at": [3.9, 1.55]},
                      "cut": dict(action, at=[0, 3.55])}
            back = ["cut", "q"]
        else:
            shapes = {"start": {"id": "start", "kind": "start", "text": "начало", "at": [-4.6, 0]},
                      "q": {"id": "q", "kind": "if", "text": "равны?", "at": [0, 0]},
                      "end": {"id": "end", "kind": "end", "text": "конец", "at": [3.9, 0]},
                      "cut": dict(action, at=[0, 2.0])}
            # Обратная стрелка обходит действие слева и вливается в стрелку от «начала» перед ромбом.
            back = {"from": "cut", "to": "q", "out": "left", "in": "left", "via": [[-2.7, 2.0], [-2.7, 0]]}
        arrows = [["start", "q"], ["q", "end", "да"], ["q", "cut", "нет"], back]

        def ends(arrow):
            return (arrow["from"], arrow["to"]) if isinstance(arrow, dict) else (arrow[0], arrow[1])

        def chart(names, loop=True, **more):
            """Схема из блоков names: она растёт вслед за словами. loop — нарисована ли обратная стрелка."""
            links = [arrow for arrow in arrows if all(name in names for name in ends(arrow))
                     and (loop or arrow is not back)]
            entry = {"id": "f", "at": list(spot["flow"]), "nodes": [shapes[name] for name in names], "links": links}
            return {"flow": [dict(entry, **more)]}

        def step(path, speed=4):
            return {"flow": [{"id": "f", "walk": path, "speed": speed, "pause": 0.3}]}

        if cls.PAIR != (6, 4):
            raise RuntimeError("длины досок не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        low, top = cls.PAIR
        cells = [[X0 + k, LOW, log if k < low else air] for k in range(9)]
        cells += [[X0 + k, TOP, log if k < top else air] for k in range(9)]
        scene["pair"], scene["trace"] = [low, top], [f"{low} и {top}"]
        stands = [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]
        tim.act([{"setup": {"teleport": stands}}, {"wait": 0.3}, {"setup": dict({"set": cells}, **labels())},
                 {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        S.note("старт: доски по карте", list(lengths()))
        if lengths() != cls.PAIR:
            raise RuntimeError(f"доски {lengths()}, а нужны {cls.PAIR}")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Алгоритм словами Кир помнит: три строки стоят над площадкой. А теперь — рисунком.
        listing = {"code": [{"id": "p", "at": list(spot["code"]), "lang": "plain", "scale": 1, "cols": 26,
                             "lines": cls.PROGRAM, "line": 0}]}
        key = "k01"
        speak(key, [(at_phrase(S, key, "словами", -0.2), lambda: act(listing))])
        key = "t01"

        def first_block():
            """Листинг уходит, на его месте встаёт первый блок схемы."""
            act(dict({"code": False}, **chart(["start"], active="start", grow=0.3)))
            marked("схема")

        speak(key, [(at_phrase(S, key, "свой блок", -0.2), first_block)])

        # 2. Овал, ромб, прямоугольник: блоки встают по словам рассказчицы.
        key = "n01"
        oval_at = 0.2
        romb_at = max(oval_at + 1.2, at_phrase(S, key, "Ромб", -0.1))
        exits_at = max(romb_at + 1.0, at_phrase(S, key, "два выхода", -0.1))
        box_at = max(exits_at + 1.0, at_phrase(S, key, "Прямоугольник", -0.1))
        speak(key, [(oval_at, lambda: act(chart(["start", "end"], active="end"))),
                    (romb_at, lambda: act(chart(["start", "end", "q"], active="q"))),
                    (exits_at, lambda: act(calc("два выхода: «да» и «нет»"))),
                    (box_at - 0.35, lambda: act(calc(""))),
                    (box_at, lambda: act(chart(["start", "end", "q", "cut"], loop=False, active="cut")))],
              pause=0.3)
        key = "k02"
        speak(key, [(0.1, lambda: act(chart(["start", "end", "q", "cut"], active="")))], pause=0.2)
        S.say(tim, "t02", pause=0.3)

        # 3. Идём по стрелкам: огонёк шага доходит до ромба, доски сравниваются и режутся, пока не равны.
        marked("идём")
        key = "n02"

        def compared(want_equal):
            """Ромб: длины досок — с карты тайлов; сравнение — в облачке Тима."""
            found = lengths()
            if list(found) != scene["pair"] or (found[0] == found[1]) != want_equal:
                raise RuntimeError(f"доски {found}, по шагам {scene['pair']}")
            text = f"{found[0]} и {found[1]} — равны!" if want_equal else f"{found[0]} и {found[1]} — не равны"
            think(text, flow=[{"id": "f", "active": "q"}])

        def cut():
            """Стрелка «нет»: кусок на конце длинной доски краснеет и отрезается; огонёк возвращается к ромбу."""
            row, first, last = piece()
            red = {"id": "piece", "rect": [first, row, last, row], "t": 0.5, "to": 1.0, "sec": 0.3, "pulse": True}
            low, top = scene["pair"]
            scene["pair"] = [low - top, top] if row == LOW else [low, top - low]
            scene["trace"].append(f"{scene['pair'][0]} и {scene['pair'][1]}")
            gone = {"set": [[x, row, air] for x in range(first, last + 1)], "glow": False}
            gone.update(labels())
            gone.update(step(["cut", "q"], speed=8))
            gone.update(calc(""))
            tim.act([{"setup": dict(step(["q", "cut"]), glow=[red]), "dur": 0}, {"wait": 0.7},
                     {"setup": gone, "dur": 0}])

        def done():
            """Стрелка «да»: огонёк уходит в «конец». Облачко убрано — через секунду кадр превью."""
            act(dict(step(["q", "end"]), **calc("")))
            tim.act([{"wait": 0.6}])
            marked("готово")

        speak(key, [(0.2, lambda: act(step(["start", "q"]))),
                    (at_phrase(S, key, "Шесть и четыре", -0.1), lambda: compared(False)),
                    (at_phrase(S, key, "Нет — режем", -0.1), cut),
                    (at_phrase(S, key, "Два и четыре", -0.1), lambda: compared(False)),
                    (at_phrase(S, key, "Опять нет", -0.1), cut),
                    (at_phrase(S, key, "Два и два", -0.1), lambda: compared(True)),
                    (at_phrase(S, key, "Да — конец", -0.1), done)], pause=1.2)
        S.note("доски по карте", list(lengths()), "по шагам", " → ".join(scene["trace"]))
        if lengths() != (2, 2) or scene["trace"] != ["6 и 4", "2 и 4", "2 и 2"]:
            raise RuntimeError(f"доски {lengths()}, шаги {scene['trace']}")
        S.say(tim, "k03", pause=0.3)

        # 4. Круг из стрелок — повторение: на схеме его видно сразу.
        marked("петля")
        key = "n03"
        speak(key, [(0.2, lambda: act(dict(step(["q", "cut", "q", "cut", "q"], speed=6),
                                           **calc("круг из стрелок — повторение")))),
                    (at_phrase(S, key, "А в тексте", -0.4), lambda: act(calc(""))),
                    (at_phrase(S, key, "А в тексте", 0.0), lambda: act(calc("в тексте: «повтори, пока не равны»"))),
                    (S.dur[key] - 0.1, lambda: act(calc("")))], pause=0.3)

        # 5. Настоящая развилка игры: датчик «день». Днём луч проходит — лампа горит; ночью — нет.
        marked("датчик")
        key = "n04"
        lamp, sensor = (LAMP, LOW), (SEN, LOW)
        small = {"id": "s", "at": list(spot["small"]),
                 "nodes": [{"id": "q", "kind": "if", "text": "день?", "at": [0, 0]},
                           {"id": "on", "kind": "io", "text": "лампа горит", "at": [4.3, 0]},
                           {"id": "off", "kind": "io", "text": "темно", "at": [0, 2.1]}],
                 "links": [["q", "on", "да"], ["q", "off", "нет"]]}
        # Подписи: датчик — над собой (под полом он лёг бы на подпись лампы), лампа — под полом.
        names = [{"at": [SEN + 0.5, LOW - 0.4], "text": "датчик дня", "color": sky},
                 {"at": [LAMP + 0.5, 42.75], "text": "лампа", "color": gold}]

        def stand():
            """Схема алгоритма уходит; у досок встают огонёк, датчик и лампа, над ними — малая схема."""
            tim.act([{"setup": {"flow": [{"id": "f", "remove": True}, dict(small, grow=0.4)], "tags": names,
                                "build": [[EMB, LOW, "Ember", 0, GREEN], [SEN, LOW, "Sensor", 0],
                                          [LAMP, LOW, "SignalLamp"]]}, "dur": 0},
                     {"setup": {"machine_set": [[EMB, LOW, {"coal": 8}]]}, "dur": 0}, {"wait": 0.5}])

        def day():
            """Днём датчик пропускает луч: огонёк схемы идёт по стрелке «да»."""
            ack = tim.act([{"wait": 0.05}])
            S.note("день: датчик и лампа", lit(ack, sensor), lit(ack, lamp))
            if not (lit(ack, sensor) and lit(ack, lamp)):
                raise RuntimeError("днём лампа за датчиком «день» не горит")
            act(dict({"flow": [{"id": "s", "walk": ["q", "on"], "speed": 4, "pause": 0.3}]}, **calc("")))
            tim.act([{"wait": 0.7}])
            marked("день")                         # кадр превью: малая схема, огонёк на «лампа горит»

        def night():
            """Темнеет; как только лампа погасла — огонёк схемы идёт по стрелке «нет»."""
            dusk = dict({"time_lapse": {"to": 0.72, "sec": cls.DUSK}}, **calc("темнеет — что скажет ромб?"))
            ack = tim.act([{"setup": dusk, "dur": 0}, {"wait": 0.1}])
            first = ack["end_frame"]
            # Предел — с запасом: на репетиции кадры идут вдвое быстрее игрового времени.
            while lit(ack, lamp) and (ack["end_frame"] - first) / 30.0 < cls.DUSK * 3.0 + 6.0:
                ack = tim.act([{"wait": 0.1}])
            S.note("ночь: лампа погасла через", round((ack["end_frame"] - first) / 30.0, 1),
                   "датчик и лампа", lit(ack, sensor), lit(ack, lamp))
            if lit(ack, sensor) or lit(ack, lamp):
                raise RuntimeError("ночью лампа за датчиком «день» горит")
            act(dict({"flow": [{"id": "s", "walk": ["q", "off"], "speed": 4, "pause": 0.3}]}, **calc("")))

        speak(key, [(0.2, stand),
                    (at_phrase(S, key, "настоящий ромб", -0.1), lambda: act(calc("датчик — это ромб"))),
                    (at_phrase(S, key, "днём он", -0.1), day),
                    (at_phrase(S, key, "А ночью", -2.0), night)], pause=0.3)
        S.say(tim, "k04", pause=0.4)

        # 6. Вывод.
        marked("вывод")
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i23"] = I23


# ------------------------------------------------------------------ I29. ЛИНЕЙНЫЙ АЛГОРИТМ
class I29:
    """Что будет, если переставить команды: линейный алгоритм. Ряд на полу — настоящая механика: огонёк, кнопка
    и цепочка «пианино — задержка — пианино — задержка — пианино»; за каждой задержкой оставлена пустая клетка,
    в ней виден луч. Тим жмёт кнопку, луч идёт по ряду, и каждое пианино мяукает своей нотой в свой черёд:
    до, ми, соль. Что и в каком порядке прозвучало, режиссёр читает из игры (нота и счётчик plays каждого
    пианино) — по ним заполняется табло «играет». Кир идёт к пианино и перестраивает два из них друг в друга
    (ПКМ, как игрок): ноты те же, порядок другой — и песенка другая. Блок-схема повторяет ряд: огонёк шага
    идёт по блокам, пока луч идёт по клеткам. Во второй части то же с числами: три команды по порядку дают
    десять, а с переставленными второй и третьей — семь; значения режиссёр считает по строкам листинга.
    Рисунок съёмки — блок-схема, оба табло, листинг, подписи нот и облачко счёта у Тима."""

    SERIES = "informatics"
    TITLE = ("Что будет, если переставить команды?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЛУЧ ИГРАЕТ", "ПО НОТАМ!")
    CENTER = 365.5
    CAM_Y = 37.5                         # кадр на треть клетки выше обычного: над схемой — место подписи крючка
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    TIM_X = 361                          # котики стоят у начала ряда: Тим достаёт до кнопки клавишей E
    EMB, BTN = 362, 363                  # огонёк светит вправо, кнопка пропускает луч на две секунды
    PIANOS = (364, 367, 370)             # за каждой задержкой — пустая клетка: в ней виден луч
    DELAYS = (365, 368)
    END = 371                            # бревно за последним пианино гасит луч
    TUNER_X = 369                        # отсюда Кир достаёт до обоих пианино, которые перестраивает
    TUNE = (0, 2, 4)                     # ноты пианино в начале: до, ми, соль
    SWAP = (1, 2)                        # какие два пианино Кир перестраивает друг в друга
    PAUSE = 3                            # настройка задержек: полсекунды
    NOTES = ("ДО", "РЕ", "МИ", "ФА", "СОЛЬ", "ЛЯ", "СИ", "ДО")       # как в игре (MeowPiano.NOTES)
    STEPS = (("set", 2), ("add", 3), ("mul", 2))                     # программа второй части
    # flow — середина первого блока схемы, step — шаг между блоками (в широком кадре они стоят в ряд,
    # в вертикальном — столбиком), rest — сколько огонёк шага стоит на блоке: за четыре перехода он проходит
    # схему за ту же секунду, что луч — ряд. heard — табло прозвучавших нот, code и table — листинг и табло
    # значений второй части.
    # kir — где стоит Кир: в широком кадре на клетку левее, там котики не заслоняют друг друга.
    WIDE = {"kir": 359, "flow": (359.1, 34.5), "step": 3.2, "rest": 0.15, "heard": (363.65, 36.0),
            "code": (357.9, 32.6), "table": (368.2, 34.0)}
    TALL = {"kir": 360, "flow": (365.5, 26.8), "step": 1.375, "rest": 0.2, "heard": (363.65, 33.6),
            "code": (361.7, 28.0), "table": (363.85, 34.2)}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, зачем тут пианино? И часики между ними!"),
        "t01": ("t", "Это песенка! Жму кнопку, и луч играет по нотам."),
        "n01": ("n", "Луч бежит по ряду слева направо, и каждая клетка для него — команда. Пианино — «мяукни», "
                     "часики — «подожди». Команды выполняются одна за другой, каждая — ровно один раз. "
                     "Такой алгоритм называют линейным."),
        "t02": ("t", "Смотри на схему!"),
        "k02": ("k", "А если поменять две ноты местами?"),
        "t03": ("t", "Меняй! Послушаем, что теперь сыграет луч."),
        "k03": ("k", "Ой! Песенка сломалась!"),
        "n02": ("n", "Команды остались те же, но порядок другой — и результат другой. В линейном алгоритме "
                     "порядок — часть смысла."),
        "n03": ("n", "С числами то же самое. Кладём в переменную двойку. Прибавляем три — получаем пять. "
                     "Умножаем на два — выходит десять."),
        "n04": ("n", "А теперь поменяем местами вторую и третью команды. Двойку умножаем на два — четыре. "
                     "Прибавляем три — семь. Было десять, а стало семь!"),
        "n05": ("n", "Запомни. В линейном алгоритме команды выполняются по порядку, одна за другой, и каждая — "
                     "ровно один раз. Переставишь команды — получишь другой результат."),
    }
    # Звук игры втрое громче обычного: мяу-пианино здесь — главное, а в записи оно тише голосов.
    CUT = [("старт", 0, "линейный", 0, {"hold": 2.5, "game_vol": 2.4}),
           ("линейный", 0, "конец", 0, {"fade_out": 1.5, "game_vol": 2.4})]
    CHAPTERS = [("старт", "Песенка из пианино"), ("линейный", "Команды по порядку"),
                ("меняем", "Меняем ноты местами"), ("числа", "То же с числами"), ("вывод", "Что запомнить")]
    HOOK = ("сломалась", -12, 150)       # Тим жмёт кнопку — и переставленные ноты звучат в другом порядке
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("по порядку", "badge:>>", "КОМАНДЫ — ПО ПОРЯДКУ", "", 0, (255, 255, 255)),
            ("ровно один раз", "badge:1", "КАЖДАЯ — ОДИН РАЗ", "", 0, (255, 255, 255)),
            ("Переставишь", "badge:!", "ПЕРЕСТАВИЛ — ИТОГ ДРУГОЙ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЛУЧ ИГРАЕТ", "ПО НОТАМ!"],
        # В широком кадре схема стоит под подписью в одну строку; в вертикальном схема и табло занимают
        # верх кадра, и подпись в две строки опущена под них.
        "hook_text_wide": ["ЛУЧ ИГРАЕТ ПО НОТАМ!"],
        "hook_text_y": 0.03,
        "hook_text_y_portrait": 0.49,
        "hook_say": "Я поменял две ноты местами — и песня сломалась!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПОРЯДОК ВАЖЕН!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, почему команды нельзя переставлять как попало. Ставь лайк и подписывайся "
                     "на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью — ряд с лучом крупно, ниже схемы: вверху табло прозвучавших нот и наклейка, заголовок —
        # под ними, на месте облачков. Наклейки котиков закрывают края кадра — слева под ними сами котики.
        "thumbs": {"a": ["ЛУЧ ИГРАЕТ ПО НОТАМ!"], "b": ["ПЕРЕСТАВИЛ — И СЛОМАЛ!"],
                   "shorts": ["ЛУЧ ИГРАЕТ", "ПО НОТАМ!"],
                   "sticker": "ПО ПОРЯДКУ", "sticker_a": (0.84, 0.1), "sticker_b": (0.84, 0.13),
                   "sticker_shorts": (0.5, 0.7), "lines_y_a": 0.24, "lines_y_b": 0.34, "lines_y_shorts": 0.55},
        "thumb_a_at": ("играет", 1.8), "thumb_a_crop": (740, 480, 1.5),
        "thumb_b_at": ("сломалась", 1.8), "thumb_b_crop": (740, 480, 1.5),
        "thumb_shorts_at": ("сломалась", 1.8),
        "yt_title": "Что будет, если переставить команды? Линейный алгоритм | Мур-Глитч",
        "yt_alt": ["Луч играет по нотам! Линейный алгоритм на мяу-пианино",
                   "Переставил команды — и песня сломалась: почему порядок важен"],
        "yt_about": [
            "В линейном алгоритме команды выполняются по порядку, одна за другой, и каждая — ровно один раз. "
            "Котики в игре «Мур-Глитч» собирают песенку из мяу-пианино: луч бежит по ряду, и каждая клетка "
            "для него — команда. Стоит поменять две ноты местами — и песенка уже другая. С числами "
            "то же самое: три команды по порядку дают десять, а переставленные — семь.",
            "Пианино, часики-задержки, кнопка и луч в ролике настоящие: какая нота и в каком порядке "
            "прозвучала, мы читаем из игры. Блок-схему, табло, листинг и подписи мы нарисовали.",
        ],
        "yt_remember": ["в линейном алгоритме команды идут одна за другой;",
                        "каждая команда выполняется ровно один раз;",
                        "на блок-схеме это цепочка блоков без развилок;",
                        "переставишь команды — получишь другой результат."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "линейный алгоритм", "алгоритм",
                    "порядок команд", "блок-схема", "присваивание", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: запиши по шагам, как ты завариваешь чай. А теперь поменяй два шага местами — "
                   "сначала налей воду, а потом поставь чашку. Что получится?",
        "yt_shorts": "Луч играет по нотам! Линейный алгоритм",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        EMB, BTN, END = cls.EMB, cls.BTN, cls.END
        pianos, delays = list(cls.PIANOS), list(cls.DELAYS)
        rect = [pianos[0], G, pianos[-1], G]
        gold = "#FFD86E"
        blocks = ["n1", "w1", "n2", "w2", "n3"]
        scene = {"a": None, "trace": {0: [], 1: []}}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Счёт в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def think(text, **setup):
            """Новое облачко Тима — после короткой паузы без облачка: смена текста на месте в кадре почти не видна."""
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}, {"setup": dict(setup, **calc(text)), "dur": 0}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def seen():
            """Пианино по игре: постройки ряда в ответе на mprobe (мгновенный шаг — кадров простоя нет)."""
            return tim.act([{"setup": {"mprobe": rect}, "dur": 0}, {"wait": 0.05}])

        def tuned():
            """Ноты пианино слева направо (по настройке каждого) и сколько раз каждое прозвучало."""
            ack = seen()
            notes = [cls.NOTES[int(probed(ack, (x, G), "dir")) % len(cls.NOTES)] for x in pianos]
            return notes, [int(probed(ack, (x, G), "plays")) for x in pianos]

        def names(notes, sung=()):
            """Под каждым пианино — его нота; над теми, что прозвучали (sung — их номера), — «мяу!»."""
            def middle(index):
                """Середина подписи пианино: в вертикальном кадре последнее стоит у края, подпись сдвинута."""
                return pianos[index] + (0.3 if portrait and index == len(pianos) - 1 else 0.5)

            tags = [{"at": [middle(index), 42.75], "text": note, "color": gold} for index, note in enumerate(notes)]
            tags += [{"at": [middle(index), 40.45], "text": "мяу!", "color": "#FFFFFF"} for index in sung]
            return {"tags": tags}

        def chart(count, notes, **more):
            """Схема из первых count блоков: «мяу» с нотой своего пианино, между ними паузы. Размер блоков
            задан: перестроенные ноты не сдвигают стрелки."""
            texts = [f"мяу {notes[0]}", "пауза", f"мяу {notes[1]}", "пауза", f"мяу {notes[2]}"]
            nodes = []
            for index in range(count):
                shift = index * spot["step"]
                nodes.append({"id": blocks[index], "kind": "op", "text": texts[index],
                              "at": [0, shift] if portrait else [shift, 0],
                              "size": [2.75 if index % 2 == 0 else 2.0, 0.875]})
            links = [[blocks[index], blocks[index + 1]] for index in range(count - 1)]
            return {"flow": [dict({"id": "f", "at": list(spot["flow"]), "nodes": nodes, "links": links}, **more)]}

        def stroll(speed, rest):
            """Огонёк шага идёт по всем блокам схемы."""
            return {"flow": [{"id": "f", "walk": blocks, "speed": speed, "pause": rest}]}

        def heard(rows, side):
            """Табло прозвучавших нот: строка — одно нажатие кнопки."""
            return {"board": [{"id": "s", "at": list(spot["heard"]), "cell": [30, 12], "side": side, "cells": rows,
                               "tone": "screen"}]}

        def shown(name):
            """Что сейчас стоит в клетках табло name — из статуса съёмки."""
            film = (tim.act([{"wait": 0.05}]).get("status") or {}).get("film") or {}
            return ((film.get("boards") or {}).get(name) or {}).get("cells")

        def play(name, line, light=False, before=None):
            """Тим жмёт кнопку клавишей E — луч идёт по ряду. Какое пианино прозвучало, видно по счётчикам игры:
            нота ложится в строку line табло в том порядке, в каком прозвучала, над пианино встаёт «мяу!».
            light — огонёк шага идёт по схеме вместе с лучом; before — что поставить в кадр в миг нажатия.
            Батчей до нажатия два: каждый лишний — это кадры простоя. Возвращает ноты по порядку звучания."""
            ack = seen()
            first = ack["end_frame"]
            # Луч прошлого нажатия должен погаснуть: пианино звучит, только когда луч зажигается заново.
            while any(probed(ack, (x, G), "lit") for x in pianos) and (ack["end_frame"] - first) / 30.0 < 12.0:
                ack = tim.act([{"setup": {"mprobe": rect}, "dur": 0}, {"wait": 0.1}])
            if any(probed(ack, (x, G), "lit") for x in pianos):
                raise RuntimeError("луч прошлого нажатия не погас")
            notes = [cls.NOTES[int(probed(ack, (x, G), "dir")) % len(cls.NOTES)] for x in pianos]
            was = [int(probed(ack, (x, G), "plays")) for x in pianos]
            steps = [{"setup": dict(before or {}, **calc("")), "dur": 0}, {"use": [BTN, G], "key": 69}]
            if light:
                steps.append({"setup": stroll(7, spot["rest"]), "dur": 0})
            ack = tim.act(steps + [{"wait": 0.05}])
            S.mark(tim, name, ack)
            first, order = ack["end_frame"], []
            # Предел — с запасом: на репетиции кадры идут вдвое быстрее игрового времени.
            while len(order) < len(pianos) and (ack["end_frame"] - first) / 30.0 < 8.0:
                ack = tim.act([{"setup": {"mprobe": rect}, "dur": 0}, {"wait": 0.08}])
                fresh = [index for index, x in enumerate(pianos)
                         if index not in order and int(probed(ack, (x, G), "plays") or 0) > was[index]]
                if fresh:
                    cells = [[line, len(order) + place, notes[index]] for place, index in enumerate(fresh)]
                    order += fresh
                    act(dict({"board": [{"id": "s", "set": cells}]}, **names(notes, order)))
            now = [int(probed(ack, (x, G), "plays") or 0) for x in pianos]
            rose = [new - old for old, new in zip(was, now)]
            S.note(name + ": прозвучали", [notes[index] for index in order], "счётчики пианино", was, now)
            if order != [0, 1, 2] or rose != [1, 1, 1]:
                raise RuntimeError(f"{name}: пианино прозвучали в порядке {order}, счётчики выросли на {rose}")
            return [notes[index] for index in order]

        def retune():
            """Кир идёт к пианино и перестраивает два из них друг в друга: ПКМ — следующая нота по кругу, как
            у игрока. Щелчок клиента по сети может потеряться, поэтому после каждой серии щелчков ноты читаются
            из игры, и Кир дощёлкивает остаток."""
            i, j = cls.SWAP
            goal = {i: cls.TUNE[j], j: cls.TUNE[i]}
            want = [cls.NOTES[note] for note in cls.TUNE]
            want[i], want[j] = want[j], want[i]
            kir.soft([{"goto": [cls.TUNER_X, G], "max": 8}, {"face": -1}])
            clicks = 0
            for _try in range(5):
                ack = seen()
                left = {index: (note - int(probed(ack, (pianos[index], G), "dir"))) % len(cls.NOTES)
                        for index, note in goal.items()}
                if not any(left.values()):
                    break
                steps = []
                for index, count in left.items():
                    steps += [{"turn": [pianos[index], G], "n": 1}, {"wait": 0.08}] * count
                clicks += sum(left.values())
                kir.soft(steps)
                tim.act([{"wait": 0.2}])
            notes = tuned()[0]
            S.note("Кир перестроил пианино: щелчков", clicks, "ноты", notes)
            if notes != want:
                raise RuntimeError(f"после перестройки ноты {notes}, а нужны {want}")
            return notes

        if (cls.TUNE, cls.SWAP, cls.STEPS) != ((0, 2, 4), (1, 2), (("set", 2), ("add", 3), ("mul", 2))):
            raise RuntimeError("ноты и числа не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [spot["kir"], G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        hide_bush(tim)
        build = [[EMB, G, "Ember", 0, GREEN], [BTN, G, "Button"]]
        build += [[x, G, "Piano", note] for x, note in zip(pianos, cls.TUNE)]
        build += [[x, G, "Delay", cls.PAUSE] for x in delays]
        stands = [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(spot["kir"])]
        tim.act([{"setup": {"teleport": stands}}, {"wait": 0.3},
                 {"setup": {"set": [[END, G, T["LOG"]]], "build": build}},
                 {"setup": {"machine_set": [[EMB, G, {"coal": 8}]]}}, {"wait": 0.5}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        found = EP.machines(tim, [EMB, G, pianos[-1], G])
        kinds = [(found.get((x, G)) or {}).get("kind", "") for x in range(EMB, pianos[-1] + 1)]
        waits = [int((found.get((x, G)) or {}).get("dir", -1)) for x in delays]
        notes, counts = tuned()
        tiles = PD.probe(tim, [EMB, G, END, G])[0]
        gaps = [int(tiles[x + 1 - EMB]) for x in delays]            # клетки за задержками: в них виден луч
        S.note("старт: ряд", kinds, "ноты", notes, "задержки", waits, "счётчики", counts,
               "клетки за задержками", gaps, "за рядом", int(tiles[-1]))
        if kinds != ["Ember", "Button", "Piano", "Delay", "", "Piano", "Delay", "", "Piano"]:
            raise RuntimeError(f"ряд собран не так: {kinds}")
        if waits != [cls.PAUSE] * 2 or gaps != [T["AIR"]] * 2 or int(tiles[-1]) != T["LOG"]:
            raise RuntimeError(f"задержки {waits}, клетки за ними {gaps}, за рядом {tiles[-1]}")
        if notes != ["ДО", "МИ", "СОЛЬ"] or counts != [0, 0, 0]:
            raise RuntimeError(f"ноты {notes}, счётчики {counts}")
        act(names(notes))
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Песенка: Тим жмёт кнопку, луч идёт по ряду — до, ми, соль. Ноты в табло — по счётчикам пианино.
        S.say(tim, "k01", pause=0.3)
        # Под длинной репликой Тима кадр не стоит: посреди неё встаёт табло для нот.
        key = "t01"
        speak(key, [(max(2.3, at_phrase(S, key, "Жму кнопку", 0.3)),
                     lambda: act(heard([["", "", ""]], ["играет"])))], pause=0.3)
        first = play("играет", 0)
        if first != ["ДО", "МИ", "СОЛЬ"]:
            raise RuntimeError(f"прозвучало {first}, а в репликах до, ми, соль")
        tim.act([{"wait": 1.0}, {"setup": names(notes), "dur": 0}])

        # 2. Каждая клетка — команда: блоки схемы встают по словам, потом по ним проходит огонёк шага.
        marked("линейный")
        key = "n01"
        cell_at = max(1.2, at_phrase(S, key, "каждая клетка", -0.2))
        piano_at = max(cell_at + 2.1, at_phrase(S, key, "Пианино", -0.1))
        clock_at = max(piano_at + 1.0, at_phrase(S, key, "часики", -0.1))
        order_at = max(clock_at + 1.2, at_phrase(S, key, "Команды выполняются", 0.0))
        once_at = max(order_at + 1.6, at_phrase(S, key, "ровно один раз", -0.1))
        name_at = max(once_at + 1.4, at_phrase(S, key, "Такой алгоритм", 0.0))

        def told(text, **more):
            """Заметка Тима к словам рассказчицы; more — что в этот миг происходит со схемой."""
            return lambda: act(dict(calc(text), **more))

        speak(key, [(0.3, lambda: act(chart(1, notes, active="n1", grow=0.3))),
                    (cell_at, lambda: act(chart(2, notes, active="w1"))),
                    (cell_at + 0.5, lambda: act(chart(3, notes, active="n2"))),
                    (cell_at + 1.0, lambda: act(chart(4, notes, active="w2"))),
                    (cell_at + 1.5, lambda: act(chart(5, notes, active="n3"))),
                    (piano_at, told("пианино — «мяукни»", flow=[{"id": "f", "active": "n1"}])),
                    (clock_at - 0.35, told("")),
                    (clock_at, told("часики — «подожди»", flow=[{"id": "f", "active": "w1"}])),
                    (order_at - 0.35, told("")),
                    (order_at, told("по порядку, одна за другой", **stroll(4, 0.3))),
                    (once_at - 0.35, told("")),
                    (once_at, told("каждая — ровно один раз")),
                    (name_at - 0.35, told("")),
                    (name_at, told("это линейный алгоритм")),
                    (S.dur[key] - 0.1, told(""))], pause=0.3)

        # 3. Схема и ряд — одно и то же: кнопка нажата ещё раз, огонёк шага идёт по блокам вместе с лучом.
        S.say(tim, "t02", pause=0.2)
        again = play("схема", 0, light=True,
                     before={"board": [{"id": "s", "set": [[0, column, ""] for column in range(3)]}]})
        if again != first:
            raise RuntimeError(f"во второй раз прозвучало {again}")
        tim.act([{"wait": 1.0}, {"setup": names(notes), "dur": 0}])

        # 4. Кир меняет две ноты местами: команды те же, порядок другой. Подписи и схема — по нотам из игры.
        marked("меняем")
        S.say(tim, "k02", pause=0.2)
        tuning = {}

        def swap_notes():
            """Кир у пианино: после его щелчков подписи, схема и табло встают по нотам из игры; он идёт назад."""
            tuning["notes"] = retune()
            fresh = tuning["notes"]
            act(dict(names(fresh), **chart(5, fresh, active=""), **heard([first, ["", "", ""]], ["было", "стало"])))
            kir.soft([{"goto": [spot["kir"], G], "max": 8}, {"face": 1}])

        speak("t03", [(0.2, swap_notes)], pause=0.3)
        notes = tuning["notes"]
        tim.act([{"wait": 0.4}])
        second = play("сломалась", 1)
        tim.act([{"wait": 0.3}])
        S.say(tim, "k03", pause=0.3)
        S.note("было", first, "стало", second, "табло", shown("s"))
        if second != ["ДО", "СОЛЬ", "МИ"] or shown("s") != [first, second]:
            raise RuntimeError(f"после перестройки прозвучало {second}, на табло {shown('s')}")

        # 5. Порядок — часть смысла: на табло в рамках ноты, которые поменялись местами.
        key = "n02"
        moved = [[line, column] for line in range(2) for column in range(3) if first[column] != second[column]]
        other_at = max(1.2, at_phrase(S, key, "но порядок", 0.0))
        sense_at = max(other_at + 2.0, at_phrase(S, key, "В линейном", 0.0))
        same = dict(calc("ноты те же: до, ми, соль"), board=[{"id": "s", "mark": moved}], **names(notes))
        speak(key, [(0.3, lambda: act(same)),
                    (other_at - 0.35, lambda: act(calc(""))),
                    (other_at, lambda: act(calc("порядок другой — песня другая"))),
                    (sense_at - 0.35, lambda: act(calc(""))),
                    (sense_at, lambda: act(calc("порядок — часть смысла"))),
                    (S.dur[key] - 0.2, lambda: act(calc("")))], pause=0.3)

        # 6. То же с числами: три команды по порядку. Значение после каждой считается по строке листинга.
        marked("числа")
        text = {"set": "a := {};", "add": "a := a + {};", "mul": "a := a * {};"}
        straight, mixed = [0, 1, 2], [0, 2, 1]

        def program(order):
            return [text[cls.STEPS[index][0]].format(cls.STEPS[index][1]) for index in order]

        def table(rows, side, **more):
            """Табло значений: столбец — шаг программы, строка — порядок команд."""
            entry = {"id": "v", "at": list(spot["table"]), "cell": [26, 12], "title": "чему равно a",
                     "head": ["шаг 1", "шаг 2", "шаг 3"], "side": side, "cells": rows, "tone": "screen"}
            return {"board": [dict(entry, **more)]}

        def step(order, number, line):
            """Шаг number программы в порядке order: полоса встаёт на строку, значение ложится в строку line
            табло. Счёт — в облачке Тима."""
            kind, value = cls.STEPS[order[number]]
            old = scene["a"]
            new = {"set": value, "add": (old or 0) + value, "mul": (old or 0) * value}[kind]
            scene["a"] = new
            scene["trace"][line].append(new)
            note = {"set": f"кладём в a число {value}", "add": f"{old} + {value} = {new} — в a теперь {new}",
                    "mul": f"{old} × {value} = {new} — в a теперь {new}"}[kind]
            think(note, code=[{"id": "p", "line": number + 1}],
                  board=[{"id": "v", "set": [[line, number, str(new)]]}])

        def opened():
            """Схема и табло нот уходят; на их месте — листинг и табло значений."""
            listing = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": 2, "cols": 11,
                       "lines": program(straight), "line": 0}
            boards = [{"id": "s", "remove": True}] + table([["", "", ""]], ["a"])["board"]
            act({"flow": [{"id": "f", "remove": True}], "code": [listing], "board": boards})

        key = "n03"
        speak(key, [(0.2, opened),
                    (at_phrase(S, key, "Кладём", -0.3), lambda: step(straight, 0, 0)),
                    (at_phrase(S, key, "Прибавляем", -0.3), lambda: step(straight, 1, 0)),
                    (at_phrase(S, key, "Умножаем", -0.3), lambda: step(straight, 2, 0))], pause=0.5)
        was = scene["a"]
        S.note("по порядку", program(straight), "итог", was, "табло", shown("v"))
        if was != 10:
            raise RuntimeError(f"по порядку вышло {was}, а в реплике десять")
        marked("десять")

        # 7. Вторая и третья команды меняются местами — и вместо десяти выходит семь.
        key = "n04"

        def swapped():
            """Строки листинга меняются местами (они вспыхивают), в табло — вторая строка для нового порядка."""
            scene["a"] = None
            lines = program(mixed)
            act(dict(calc(""), code=[{"id": "p", "set": [[2, lines[1]], [3, lines[2]]], "line": 0}],
                     board=table([scene["trace"][0], ["", "", ""]], ["было", "стало"])["board"]))

        def compared():
            think(f"было {was}, а стало {scene['a']}!", code=[{"id": "p", "line": 0}],
                  board=[{"id": "v", "mark": [[0, 2], [1, 2]]}])

        two_at = at_phrase(S, key, "Двойку", 0.0)
        speak(key, [(at_phrase(S, key, "поменяем", -0.2), swapped),
                    (two_at - 1.1, lambda: step(mixed, 0, 1)),
                    (two_at + 0.1, lambda: step(mixed, 1, 1)),
                    (at_phrase(S, key, "Прибавляем", -0.3), lambda: step(mixed, 2, 1)),
                    (at_phrase(S, key, "Было десять", -0.3), compared)], pause=0.6)
        now = scene["a"]
        want = [[str(value) for value in scene["trace"][line]] for line in range(2)]
        S.note("переставили", program(mixed), "итог", now, "по шагам", scene["trace"], "табло", shown("v"))
        if now != 7 or scene["trace"] != {0: [2, 5, 10], 1: [2, 4, 7]} or shown("v") != want:
            raise RuntimeError(f"после перестановки вышло {now}, шаги {scene['trace']}, на табло {shown('v')}")

        # 8. Вывод.
        marked("вывод")
        act(calc(""))
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i29"] = I29


# ------------------------------------------------------------------ I30. ДЕЛЕНИЕ НАЦЕЛО И ОСТАТОК
class I30:
    """Как разложить яблоки поровну: деление нацело и остаток. В сундуке лежит семнадцать яблок; Кир носит их
    в сундуки-корзины по пять. Яблоки настоящие: из сундука они попадают в рюкзак Кира, из рюкзака — в корзину
    (перекладывает режиссёр в миг, когда Кир подошёл), а сколько лежит в сундуке и в корзинах, читается из игры
    (mprobe → items) после каждой ходки. По этим числам идут ярлыки и табло, по ним же решается, хватит ли
    яблок на следующую корзину: три корзины полные, в сундуке два яблока — на четвёртую не хватает. Строки
    листинга выполняет режиссёр (div и mod — как в Паскале), и ответы сверяются с тем, что вышло в игре.
    Во второй части те же два действия решают другую задачу: сто тридцать минут — это два часа и десять
    минут. Рисунок съёмки — листинг, табло, ярлыки с числом, подписи под полом и облачко счёта у Тима."""

    SERIES = "informatics"
    TITLE = ("Как разложить яблоки поровну?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ТРИ КОРЗИНЫ", "И ДВА ЛИШНИХ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    TIM_X, KIR_X = 360, 363              # Тим слева, Кир — между сундуком и первой корзиной
    SOURCE = 362                         # сундук с яблоками
    BASKETS = (364, 366, 368, 370)       # сундуки-корзины стоят через клетку; четвёртая останется пустой
    APPLES, SIZE = 17, 5                 # сколько яблок и по сколько в корзину
    MINUTES, HOUR = 130, 60              # вторая задача: сколько часов и минут в ста тридцати минутах
    SHARE = ["k := {} div {};", "r := {} mod {};"]
    CLOCK = ["h := {} div {};", "m := {} mod {};"]
    # count — табло счёта ходок; code — листинг из двух строк (в широком кадре вдвое крупнее обычного,
    # в вертикальном — в полтора раза: иначе он шире кадра), memory — табло ответов: правее листинга,
    # в вертикальном кадре — под ним.
    WIDE = {"count": (362.75, 35.3), "code": (356.0, 32.8), "scale": 2, "memory": (368.3, 34.2)}
    TALL = {"count": (362.75, 33.0), "code": (361.45, 30.0), "scale": 1.5, "memory": (363.25, 34.3)}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, у меня семнадцать яблок. Как их разложить?"),
        "t01": ("t", "Клади по пять в корзину — и считай корзины!"),
        "n01": ("n", "Пять яблок — в первую корзину: осталось двенадцать. Ещё пять — во вторую: осталось семь. "
                     "Ещё пять — в третью. А двух яблок на четвёртую корзину не хватит."),
        "k02": ("k", "Три полные корзины — и два яблока лишние!"),
        "n02": ("n", "У деления нацело два ответа. Сколько раз пять помещается в семнадцати? Три раза — "
                     "это частное. А два яблока остались — это остаток."),
        "k03": ("k", "А сто тридцать минут — это сколько часов?"),
        "n03": ("n", "В часе шестьдесят минут. Сколько раз шестьдесят помещается в ста тридцати? Два раза — "
                     "это два часа. А в остатке — десять минут."),
        "t02": ("t", "Те же два действия!"),
        "n04": ("n", "Запомни. Деление нацело отвечает, сколько раз одно число помещается в другом. Остаток — "
                     "это то, что не поместилось. В программах их записывают словами div и mod."),
    }
    TTS_TEXT = {   # слова Паскаля в кадре стоят латиницей, а голос читает их по-русски
        "n04": "Запомни. Деление нацело отвечает, сколько раз одно число помещается в другом. Остаток — "
               "это то, что не поместилось. В программах их записывают словами «див» и «мод».",
    }
    CUT = [("старт", 0, "три", 0, {"hold": 2.5}), ("три", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Семнадцать яблок"), ("три", "Три корзины и два лишних"),
                ("деление", "Частное и остаток"), ("время", "Минуты и часы"), ("вывод", "Что запомнить")]
    HOOK = ("третья", -9, 150)           # третья ходка: в сундуке осталось два яблока — на корзину не хватает
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n04", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("сколько раз", "badge:3", "17 DIV 5 — ТРИ РАЗА", "", 0, (255, 255, 255)),
            ("Остаток", "badge:2", "17 MOD 5 — ДВА ЛИШНИХ", "", 0, (255, 255, 255)),
            ("записывают", "badge::=", "В ПРОГРАММЕ — DIV И MOD", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ТРИ КОРЗИНЫ", "И ДВА ЛИШНИХ!"],
        # У верха широкого кадра стоит табло счёта: подпись крючка в одну строку помещается над ним.
        "hook_text_wide": ["ТРИ КОРЗИНЫ И ДВА ЛИШНИХ!"],
        "hook_text_y": 0.03,
        "hook_say": "Два яблока лишние! Куда их девать?",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ДЕЛИМ С ОСТАТКОМ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, что такое деление нацело и остаток. Ставь лайк и подписывайся на канал "
                     "Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью — сундуки с яблоками крупно, ниже табло: три корзины по пять и два яблока в сундуке.
        "thumbs": {"a": ["ТРИ КОРЗИНЫ", "И ДВА ЛИШНИХ!"], "b": ["СЕМНАДЦАТЬ", "НА ПЯТЬ НЕ ДЕЛИТСЯ?"],
                   "sticker": "17 : 5 = 3 (ост. 2)", "sticker_a": (0.5, 0.42), "sticker_b": (0.5, 0.42),
                   "sticker_shorts": (0.5, 0.55), "lines_y_a": 0.1, "lines_y_b": 0.1, "lines_y_shorts": 0.12},
        "thumb_a_at": ("три", -0.3), "thumb_a_crop": (662, 495, 1.6),
        "thumb_b_at": ("старт", 1.0), "thumb_b_crop": (662, 495, 1.6),
        "yt_title": "Как разложить яблоки поровну? Деление нацело и остаток | Мур-Глитч",
        "yt_alt": ["Три корзины и два лишних! Что такое div и mod",
                   "Сколько часов в ста тридцати минутах? Деление нацело и остаток"],
        "yt_about": [
            "У деления нацело два ответа: сколько раз одно число помещается в другом и что осталось. Котики "
            "в игре «Мур-Глитч» раскладывают семнадцать яблок по корзинам на пять штук: выходит три полные "
            "корзины и два яблока в остатке. В программах эти действия записывают словами div и mod — "
            "и те же два действия превращают сто тридцать минут в два часа и десять минут.",
            "Яблоки в ролике настоящие: сколько их лежит в сундуке и в корзинах, мы читаем из игры после "
            "каждой ходки. Раскладывает яблоки из сундука в сундук режиссёр — в миг, когда Кир подошёл. "
            "Листинг, табло и подписи мы нарисовали.",
        ],
        "yt_remember": ["деление нацело отвечает, сколько раз одно число помещается в другом;",
                        "остаток — то, что не поместилось;",
                        "в программах их записывают словами div и mod;",
                        "так минуты переводят в часы: делят нацело на шестьдесят."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "деление нацело", "остаток",
                    "div mod", "деление с остатком", "часы и минуты", "линейный алгоритм",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: найди остаток от деления числа 352 на десять. А числа 2026? Что это "
                   "за цифра в записи числа?",
        "yt_shorts": "Три корзины и два лишних! Деление нацело и остаток",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        SOURCE, baskets, size = cls.SOURCE, list(cls.BASKETS), cls.SIZE
        apple = I["APPLE"]
        gold, sky = "#FFD86E", "#8CEBFF"
        rect = [SOURCE, G, baskets[-1], G]
        scene = {"left": None, "held": [], "memory": {}, "lines": []}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Счёт в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def think(text, **setup):
            """Новое облачко Тима — после короткой паузы без облачка: смена текста на месте в кадре почти не видна."""
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}, {"setup": dict(setup, **calc(text)), "dur": 0}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def counted(ack):
            """Яблоки в сундуке и в корзинах — из ответа на mprobe."""
            def held(x):
                return int((probed(ack, (x, G), "items") or {}).get(str(apple), 0))

            scene["left"], scene["held"] = held(SOURCE), [held(x) for x in baskets]
            return scene["left"], scene["held"]

        def full():
            """Сколько корзин полны."""
            return sum(1 for count in scene["held"] if count == size)

        def labels():
            """Ярлыки с числом яблок над сундуками и подписи под полом."""
            tags = [{"at": [SOURCE + 0.5, G], "items": [apple], "count": scene["left"]}]
            tags += [{"at": [x + 0.5, G], "items": [apple], "count": count} for x, count in zip(baskets, scene["held"])]
            tags += [{"at": [SOURCE + 0.5, 42.75], "text": "яблоки", "color": gold}]
            tags += [{"at": [x + 0.5, 42.75], "text": str(index + 1), "color": sky} for index, x in enumerate(baskets)]
            return {"tags": tags}

        def moved(setup):
            """Режиссёр перекладывает яблоки, и тем же батчем числа читаются из игры; ярлыки и табло — по ним."""
            ack = tim.act([{"setup": setup, "dur": 0}, {"wait": 0.05}, {"setup": {"mprobe": rect}, "dur": 0},
                           {"wait": 0.05}])
            counted(ack)
            act(dict(labels(), board=[{"id": "c", "set": [[0, 0, str(scene["left"])], [0, 1, str(full())]]}]))

        def trip(index):
            """Ходка: Кир берёт из сундука пять яблок и несёт в корзину index. Хватит ли на корзину, решает
            число яблок в сундуке — оно прочитано из игры."""
            if scene["left"] < size:
                raise RuntimeError(f"в сундуке {scene['left']} яблок — на корзину не хватает")
            kir.soft([{"goto": [SOURCE, G], "max": 6}])
            moved({"unstock": [[SOURCE, G, apple, size]], "give": [[KIR, apple, size]]})
            kir.soft([{"select": apple}, {"goto": [baskets[index], G], "max": 6}])
            S.note("ходка", index + 1, "в лапах у Кира", EP.inv_count(kir, apple), "в сундуке", scene["left"])
            moved({"clear_inv": KIR, "stock": [[baskets[index], G, apple, size]]})

        def parsed(line):
            """Строка листинга «имя := выражение;»: имя, выражение и оно же с числами из памяти вместо имён."""
            name, expression = [part.strip() for part in line.rstrip(";").split(":=")]
            shown = " ".join(str(scene["memory"].get(token, token)) for token in expression.split())
            return name, expression, shown

        def run_line(line, note=None):
            """Строка листинга выполняется над памятью; div и mod — как в Паскале. Возвращает имя, значение
            и запись счёта для облачка."""
            name, expression, shown = parsed(line)
            code = expression.replace("div", "//").replace("mod", "%")
            value = eval(code, {"__builtins__": {}}, dict(scene["memory"]))
            scene["memory"][name] = value
            if shown == str(value):
                return name, value, f"кладём в {name} число {value}"
            return name, value, f"{shown} = {value} — {note or 'это ' + name}"

        if (cls.APPLES, cls.SIZE, cls.MINUTES, cls.HOUR) != (17, 5, 130, 60):
            raise RuntimeError("числа не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        hide_bush(tim)
        stands = [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]
        tim.act([{"setup": {"teleport": stands, "clear_inv": True}}, {"wait": 0.3},
                 {"setup": {"build": [[x, G, "Chest"] for x in [SOURCE] + baskets]}}, {"wait": 0.2},
                 {"setup": {"stock": [[SOURCE, G, apple, cls.APPLES]]}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        counted(tim.act([{"setup": {"mprobe": rect}, "dur": 0}, {"wait": 0.05}]))
        S.note("старт: яблок в сундуке", scene["left"], "в корзинах", scene["held"])
        if (scene["left"], scene["held"]) != (cls.APPLES, [0] * len(baskets)):
            raise RuntimeError(f"в сундуке {scene['left']} яблок, в корзинах {scene['held']}")
        act(labels())
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Семнадцать яблок по пять в корзину: три ходки, и на четвёртую корзину не хватает.
        S.say(tim, "k01", pause=0.3)
        key = "t01"
        tally = {"board": [{"id": "c", "at": list(spot["count"]), "cell": [44, 12],
                            "title": f"{cls.APPLES} яблок по {size}", "head": ["в сундуке", "корзин"],
                            "cells": [[str(scene["left"]), str(full())]], "tone": "screen"}]}
        speak(key, [(at_phrase(S, key, "считай", -0.2), lambda: act(tally))])
        key = "n01"

        def verdict():
            """На четвёртую корзину не хватает: в сундуке яблок меньше, чем нужно на корзину."""
            left = scene["left"]
            if left >= size or full() != len(baskets) - 1:
                raise RuntimeError(f"в сундуке {left} яблок, полных корзин {full()}")
            kir.soft([{"goto": [SOURCE + 1, G], "max": 6}, {"face": -1}])
            act(dict(calc(f"{left} меньше {size} — не хватает"), board=[{"id": "c", "mark": [[0, 0]]}]))

        speak(key, [(0.1, lambda: trip(0)),
                    (at_phrase(S, key, "Ещё пять — во вторую", -0.3), lambda: trip(1)),
                    (at_phrase(S, key, "Ещё пять — в третью", -0.3), lambda: (marked("третья"), trip(2))),
                    (at_phrase(S, key, "А двух", -0.2), verdict)], pause=0.2)
        S.note("разложили: в сундуке", scene["left"], "в корзинах", scene["held"], "полных", full())
        if (scene["left"], scene["held"]) != (2, [5, 5, 5, 0]):
            raise RuntimeError(f"в сундуке {scene['left']}, в корзинах {scene['held']}, а в репликах два и три по пять")
        tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.9}])
        marked("три")                              # за треть секунды до метки — кадр превью: облачков нет
        S.say(tim, "k02", pause=0.3)

        # 2. Два ответа деления: частное и остаток. Строки листинга считает режиссёр и сверяет с игрой.
        marked("деление")
        key = "n02"

        def memory(title, head):
            """Табло ответов: слева — сколько раз поместилось, справа — что осталось."""
            return {"id": "m", "at": list(spot["memory"]), "cell": [36, 12], "title": title, "head": head,
                    "cells": [["", ""]], "tone": "screen"}

        def opened():
            """Табло счёта уходит; встают листинг из двух строк и табло ответов."""
            listing = {"id": "p", "at": list(spot["code"]), "lang": "pascal", "scale": spot["scale"], "cols": 16,
                       "lines": scene["lines"], "line": 0}
            boards = [{"id": "c", "remove": True}, memory(f"{cls.APPLES} : {size}", ["частное", "остаток"])]
            act({"code": [listing], "board": boards})

        def asked(number, text):
            """Вопрос строки number: полоса встаёт на неё, в облачке Тима — что надо сосчитать."""
            think(text, code=[{"id": "p", "line": number + 1}])

        def answer(number, note, cells=()):
            """Строка number листинга: ответ ложится в табло, а сундуки, о которых речь, подсвечены."""
            _name, value, text = run_line(scene["lines"][number], note)
            more = {"glow": [{"id": "x", "cells": [[x, G] for x in cells], "t": 0.5, "to": 0.9, "sec": 0.3,
                              "pulse": True}]} if cells else {}
            think(text, code=[{"id": "p", "line": number + 1}],
                  board=[{"id": "m", "set": [[0, number, str(value)]]}], **more)
            return value

        got = {}
        scene["lines"] = [line.format(cls.APPLES, size) for line in cls.SHARE]
        filled = [x for x, count in zip(baskets, scene["held"]) if count]
        often_at = max(1.2, at_phrase(S, key, "Сколько раз", -0.3))
        speak(key, [(0.2, opened),
                    (often_at, lambda: asked(0, f"сколько раз {size} в {cls.APPLES}?")),
                    (max(often_at + 1.6, at_phrase(S, key, "Три раза", -0.3)),
                     lambda: got.update(k=answer(0, "частное", filled))),
                    (at_phrase(S, key, "А два яблока", -0.3),
                     lambda: got.update(r=answer(1, "остаток", [SOURCE])))], pause=0.5)
        S.note("листинг", scene["lines"], "ответы", got, "в игре: корзин", full(), "в сундуке", scene["left"])
        if (got.get("k"), got.get("r")) != (full(), scene["left"]):
            raise RuntimeError(f"по листингу {got}, а в игре корзин {full()} и в сундуке {scene['left']}")
        tim.act([{"setup": dict(calc(""), glow=False), "dur": 0}, {"wait": 0.3}])

        # 3. Те же два действия — другая задача: сто тридцать минут — это сколько часов и минут.
        marked("время")
        S.say(tim, "k03", pause=0.3)
        scene["memory"] = {}
        scene["lines"] = [line.format(cls.MINUTES, cls.HOUR) for line in cls.CLOCK]
        key = "n03"

        def reopened():
            """В листинге — те же два действия с другими числами; табло ответов — часы и минуты."""
            act({"code": [{"id": "p", "lines": scene["lines"], "line": 0}],
                 "board": [memory(f"{cls.MINUTES} минут", ["часы", "минуты"])]})

        often_at = max(1.5, at_phrase(S, key, "Сколько раз", -0.3))
        speak(key, [(0.2, reopened),
                    (often_at, lambda: asked(0, f"сколько раз {cls.HOUR} в {cls.MINUTES}?")),
                    (max(often_at + 1.6, at_phrase(S, key, "Два раза", -0.3)),
                     lambda: got.update(h=answer(0, "часы"))),
                    (at_phrase(S, key, "А в остатке", -0.3), lambda: got.update(m=answer(1, "минуты")))],
              pause=0.5)
        S.note("листинг", scene["lines"], "ответы", {name: got.get(name) for name in "hm"})
        if (got.get("h"), got.get("m")) != (2, 10) or got["h"] * cls.HOUR + got["m"] != cls.MINUTES:
            raise RuntimeError(f"по листингу {got}, а в реплике два часа и десять минут")
        tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}])
        S.say(tim, "t02", pause=0.3)

        # 4. Вывод.
        marked("вывод")
        act({"code": [{"id": "p", "line": 0}]})
        S.say(tim, "n04", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i30"] = I30


# ------------------------------------------------------------------ I31. ВЕТВЛЕНИЕ
class I31:
    """Как алгоритм выбирает дорогу: ветвление. Первая сцена — полная развилка на настоящей механике. Луч
    огонька идёт через датчик «день» в дверь на луче, дальше зеркало поворачивает его вниз, в бок заслонки
    «НЕ». Днём датчик луч пропускает: дверь открыта, заслонка закрыта, и второй луч до лампы не доходит —
    фонарь не горит. Ночью (она наступает ускоренно) первого луча нет: дверь закрывается, заслонка
    открывается, и второй огонёк зажигает лампу. Условие одно, ветки две; рядом блок-схема с тем же выбором,
    огонёк шага уходит по стрелке «да» или «нет» — по тому, что показывает датчик в игре. Вторая сцена —
    неполное ветвление: плитка и мяу-пианино. Кир встаёт на плитку — луч проходит, пианино мяукает; сошёл —
    ничего не происходит. Между сценами площадку перестраивает режиссёр (вырезано). Что открыто, что горит
    и сколько раз прозвучало пианино, читается из игры. Рисунок съёмки — блок-схемы, подписи и облачко Тима."""

    SERIES = "informatics"
    TITLE = ("Как алгоритм выбирает дорогу?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ДНЁМ ДВЕРЬ,", "НОЧЬЮ ФОНАРЬ!")
    CENTER = 365.5
    CAM_Y = 37.5                         # кадр на треть клетки выше обычного: над схемой — место подписи крючка
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    TIM_X, KIR_X = 361, 364              # Тим слева от полки, Кир — между полкой и дверью
    SHELF = (362, 363)                   # полка из брёвен: на ней огонёк и датчик «день», луч идёт над полом
    DOOR = 365                           # дверь на луче в две клетки
    SUN, GATE, LAMP = 366, 367, 369      # за дверью на полу: второй огонёк, заслонка «НЕ» и лампа-фонарь;
    #                                      над заслонкой — зеркало: оно поворачивает первый луч вниз, ей в бок
    FAR = 370                            # куда Кир проходит через дверь
    DUSK = 3.0                           # за сколько секунд наступает ночь
    BELL = {"ember": 369, "plate": 367, "piano": 365, "end": 363, "guest": 370}   # вторая сцена: луч идёт влево
    NOTE = 4                             # нота пианино-звонка: соль
    # fork — середина ромба схемы развилки, bell — ромба схемы звонка. В широком кадре блоки стоят в ряд,
    # в вертикальном ветки уходят вниз.
    WIDE = {"fork": (365.5, 34.4), "bell": (361.4, 34.4)}
    TALL = {"fork": (365.5, 28.0), "bell": (364.2, 27.5)}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, а дверь сама решает, когда открыться?"),
        "t01": ("t", "За неё решает датчик: сейчас день?"),
        "n01": ("n", "Это ветвление. Алгоритм проверяет условие и выбирает одну из двух веток. Сейчас день — "
                     "условие верно: луч проходит датчик, и дверь открыта."),
        "k02": ("k", "А ночью?"),
        "n02": ("n", "Ночью условие неверно. Луча нет — дверь закрыта. Зато открылась заслонка, и горит фонарь: "
                     "это вторая ветка — «иначе»."),
        "t02": ("t", "Одно условие — и две дороги!"),
        "n03": ("n", "Бывает ветвление и без «иначе». Вот плитка-звонок: если на ней гость — пианино мяукнет."),
        "k03": ("k", "Мяу! Это я пришёл!"),
        "n04": ("n", "А если гостя нет — ничего не происходит. Это неполное ветвление."),
        "n05": ("n", "Запомни. Ветвление — это развилка: если условие верно, выполняется одна ветка, иначе — "
                     "другая. В неполном ветвлении второй ветки нет."),
    }
    # Между сценами площадку перестраивает режиссёр — этот кусок вырезан. Звук игры громче обычного:
    # мяу-пианино в записи тише голосов.
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5, "game_vol": 2.4}),
           ("звонок", 0, "конец", 0, {"fade_out": 1.5, "game_vol": 2.4})]
    CHAPTERS = [("старт", "Дверь решает сама?"), ("ветвление", "Условие и две ветки"),
                ("сумерки", "Ночью — фонарь"), ("звонок", "Ветвление без «иначе»"), ("вывод", "Что запомнить")]
    HOOK = ("сумерки", -9, 150)          # темнеет: дверь закрывается, а фонарь загорается сам
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("если условие", "badge:?", "УСЛОВИЕ ВЕРНО — ОДНА ВЕТКА", "", 0, (255, 255, 255)),
            ("иначе", "badge:<>", "ИНАЧЕ — ДРУГАЯ", "", 0, (255, 255, 255)),
            ("В неполном", "badge:1", "БЕЗ «ИНАЧЕ» — НЕПОЛНОЕ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ДНЁМ ДВЕРЬ,", "НОЧЬЮ ФОНАРЬ!"],
        # В широком кадре схема стоит под подписью в одну строку; в вертикальном схема занимает верх кадра,
        # и подпись в две строки опущена под неё.
        "hook_text_wide": ["ДНЁМ ДВЕРЬ, НОЧЬЮ ФОНАРЬ!"],
        "hook_text_y": 0.03,
        "hook_text_y_portrait": 0.32,
        "hook_say": "Она сама решает, что делать!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ЕСЛИ — ИНАЧЕ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как алгоритм выбирает дорогу. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью — дверь, заслонка и лампа крупно, ниже схемы: A — день, дверь открыта; B — ночь, горит фонарь.
        # Кадр сдвинут вправо: наклейки котиков закрывают края, а лампа стоит у правого.
        "thumbs": {"a": ["ДНЁМ ДВЕРЬ,", "НОЧЬЮ ФОНАРЬ!"], "b": ["ОНА РЕШАЕТ", "САМА!"],
                   "shorts": ["ДНЁМ ДВЕРЬ,", "НОЧЬЮ ФОНАРЬ!"],
                   "sticker": "ЕСЛИ — ИНАЧЕ", "sticker_a": (0.5, 0.47), "sticker_b": (0.5, 0.47),
                   "sticker_shorts": (0.5, 0.62), "lines_y_a": 0.1, "lines_y_b": 0.1, "lines_y_shorts": 0.38},
        "thumb_a_at": ("день", -0.3), "thumb_a_crop": (671, 486, 1.54),
        "thumb_b_at": ("ночь", 0.7), "thumb_b_crop": (671, 486, 1.54),
        "thumb_shorts_at": ("ночь", 0.7),
        "yt_title": "Как алгоритм выбирает дорогу? Ветвление | Мур-Глитч",
        "yt_alt": ["Днём дверь, ночью фонарь! Что такое ветвление",
                   "Она решает сама: условие, две ветки и ветвление без «иначе»"],
        "yt_about": [
            "Ветвление — это развилка в алгоритме: если условие верно, выполняется одна ветка, иначе — другая. "
            "Котики в игре «Мур-Глитч» собирают такую развилку из луча: датчик дня проверяет условие, и днём "
            "открыта дверь, а ночью вместо неё горит фонарь. А потом строят звонок из плитки и мяу-пианино — "
            "ветвление без «иначе»: гость пришёл — мяу, гостя нет — тишина.",
            "Датчик, дверь на луче, заслонка, лампа, плитка и пианино в ролике настоящие: что открыто и что "
            "горит, мы читаем из игры. Ночь наступает ускоренно, между двумя сценами площадку перестроили. "
            "Блок-схемы и подписи мы нарисовали.",
        ],
        "yt_remember": ["ветвление — развилка в алгоритме;",
                        "если условие верно, выполняется одна ветка, иначе — другая;",
                        "на блок-схеме условие — ромб с выходами «да» и «нет»;",
                        "в неполном ветвлении второй ветки нет."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "ветвление", "алгоритм",
                    "если иначе", "условие", "блок-схема", "неполное ветвление", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: придумай ветвление для утра. Условие — «идёт дождь?». Что ты сделаешь, если "
                   "да, и что — если нет?",
        "yt_shorts": "Днём дверь, ночью фонарь! Что такое ветвление",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        log, air, door_tile, open_tile = T["LOG"], T["AIR"], T["LIGHT_DOOR"], T["LIGHT_DOOR_OPEN"]
        top, low = G - 1, G                          # ряд луча (над полом) и ряд пола
        DOOR = cls.DOOR
        ember, sensor = (cls.SHELF[0], top), (cls.SHELF[1], top)
        mirror, sun, gate, lamp = (cls.GATE, top), (cls.SUN, low), (cls.GATE, low), (cls.LAMP, low)
        parts = (ember, sensor, mirror, sun, gate, lamp)
        yellow = 3                                   # цвет луча фонаря (Beams.Y)
        gold, sky = "#FFD86E", "#8CEBFF"
        seen = {}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Заметка в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def think(text, **setup):
            """Новое облачко Тима — после короткой паузы без облачка: смена текста на месте в кадре почти не видна."""
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}, {"setup": dict(setup, **calc(text)), "dur": 0}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def state(wait=0.05):
            """Что сейчас в игре: пропускает ли датчик луч, открыты ли дверь и заслонка, горит ли лампа."""
            look = {"probe": [DOOR, top, DOOR, low], "mprobe": [gate[0], low, gate[0], low]}
            ack = tim.act([{"setup": look, "dur": 0}, {"wait": wait}])
            tiles = [int(row[0]) for row in (ack.get("probe") or {}).get("rows") or []]
            return {"day": lit(ack, sensor), "door": tiles == [open_tile] * 2, "shut": tiles == [door_tile] * 2,
                    "gate": bool(probed(ack, gate, "open")), "lamp": lit(ack, lamp), "frame": ack["end_frame"]}

        def expect(name, **want):
            """Сверка с игрой: датчик, дверь, заслонка и лампа — такие, как сказано в реплике."""
            seen.update(state())
            S.note(name, {key: value for key, value in seen.items() if key != "frame"})
            wrong = {key: seen[key] for key, value in want.items() if seen[key] != value}
            if wrong:
                raise RuntimeError(f"{name}: в игре {seen}, а нужно {want}")

        def names():
            """Подписи первой сцены под полом: датчик, дверь, режим заслонки и фонарь."""
            return {"tags": [{"at": [sensor[0] + 0.5, 42.75], "text": "день", "color": sky},
                             {"at": [DOOR + 0.5, 42.75], "text": "дверь", "color": gold},
                             {"at": [gate[0] + 0.5, 42.75], "text": "НЕ", "color": "#FFFFFF"},
                             {"at": [lamp[0] + 0.5, 42.75], "text": "фонарь", "color": gold}]}

        def fork(count, **more):
            """Схема полной развилки из первых count блоков: ромб и две ветки. В широком кадре ветки стоят
            по бокам от ромба, в вертикальном — уходят от него вниз."""
            side, drop = (2.8, 1.9) if portrait else (4.7, 0)
            shapes = [{"id": "q", "kind": "if", "text": "день?", "at": [0, 0]},
                      {"id": "yes", "kind": "op", "text": "открыть дверь", "at": [side, drop]},
                      {"id": "no", "kind": "op", "text": "зажечь фонарь", "at": [-side, drop]}]
            links = [["q", "yes", "да"], ["q", "no", "нет"]] if count > 1 else []
            entry = {"id": "f", "at": list(spot["fork"]), "nodes": shapes[:count], "links": links}
            return {"flow": [dict(entry, **more)]}

        def bell(count, **more):
            """Схема звонка: у ромба одна ветка с действием, стрелка «нет» идёт мимо него."""
            if portrait:
                places = [[0, 0], [2.6, 1.6], [0, 3.2]]
                past = ["q", "next", "нет"]
            else:
                places = [[0, 0], [4.4, 0], [8.6, 0]]
                past = {"from": "q", "to": "next", "text": "нет", "out": "bottom", "in": "bottom",
                        "via": [[0, 1.5], [8.6, 1.5]]}
            texts = [("q", "if", "гость?"), ("ring", "op", "мяукнуть"), ("next", "op", "дальше")]
            shapes = [{"id": name, "kind": kind, "text": text, "at": place}
                      for (name, kind, text), place in zip(texts, places)]
            links = [["q", "ring", "да"], ["ring", "next"], past] if count > 1 else []
            entry = {"id": "b", "at": list(spot["bell"]), "nodes": shapes[:count], "links": links}
            return {"flow": [dict(entry, **more)]}

        def stroll(chart, path):
            return {"flow": [{"id": chart, "walk": path, "speed": 4, "pause": 0.3}]}

        EP.prepare(tim, kir)
        kir.act([{"goto": [cls.KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        # Первый луч идёт над полом: огонёк и датчик стоят на полке, зеркало («\») поворачивает луч вниз,
        # в бок заслонки. Второй луч — по полу: огонёк, заслонка (ось вдоль луча, режим «НЕ») и лампа.
        tiles = [[x, low, log] for x in cls.SHELF] + [[DOOR, top, door_tile], [DOOR, low, door_tile]]
        build = [[ember[0], top, "Ember", 0, GREEN], [sensor[0], top, "Sensor", 0], [mirror[0], top, "Mirror", 1],
                 [sun[0], low, "Ember", 0, yellow], [gate[0], low, "Shutter", 0], [lamp[0], low, "SignalLamp"]]
        stands = [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(cls.KIR_X)]
        tim.act([{"setup": {"teleport": stands, "set": tiles}}, {"wait": 0.3}, {"setup": {"build": build}},
                 {"setup": {"machine_set": [[ember[0], top, {"coal": 8}], [sun[0], low, {"coal": 8}]]}},
                 {"wait": 0.8}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        found = EP.machines(tim, [ember[0], top, lamp[0], low])
        kinds = [(found.get(cell) or {}).get("kind") for cell in parts]
        S.note("старт: постройки", kinds, "зеркало", (found.get(mirror) or {}).get("dir"),
               "заслонка: ось и режим", (found.get(gate) or {}).get("dir"), (found.get(gate) or {}).get("mode"))
        if kinds != ["Ember", "Sensor", "Mirror", "Ember", "Shutter", "SignalLamp"]:
            raise RuntimeError(f"схема собрана не так: {kinds}")
        act(names())
        expect("старт: день, дверь открыта, фонарь не горит", day=True, door=True, gate=False, lamp=False)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Дверь не решает сама: за неё проверяет условие датчик.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.3)

        # 2. Ветвление: условие и две ветки. Днём условие верно — огонёк схемы уходит по стрелке «да»,
        # а Кир проходит в открытую дверь.
        marked("ветвление")
        key = "n01"

        def day():
            """День: что показывает датчик, читается из игры — по нему огонёк схемы выбирает стрелку."""
            seen.update(state())
            if not (seen["day"] and seen["door"]):
                raise RuntimeError(f"днём: {seen}")
            act(dict(stroll("f", ["q", "yes"]), **calc("день? — да!")))

        def through():
            """Кир проходит в открытую дверь и встаёт за лампой."""
            kir.soft([{"goto": [cls.FAR, G], "max": 8}, {"face": -1}])
            at = int(kir.status()["player"]["pos"][0] // 16)
            S.note("Кир прошёл в дверь и стоит в клетке", at)
            if at != cls.FAR:
                raise RuntimeError(f"Кир в клетке {at}, а шёл в {cls.FAR}")

        two_at = max(1.6, at_phrase(S, key, "одну из двух", -0.2))
        day_at = max(two_at + 1.5, at_phrase(S, key, "Сейчас день", -0.1))
        speak(key, [(0.3, lambda: act(fork(1, active="q", grow=0.3))),
                    (two_at, lambda: act(fork(3, active="q"))),
                    (day_at, day),
                    (max(day_at + 1.4, at_phrase(S, key, "луч проходит", -0.2)), through)], pause=0.3)
        expect("день: Кир за дверью", day=True, door=True, gate=False, lamp=False)
        tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.9}])
        marked("день")                             # за треть секунды до метки — кадр превью: облачков нет

        # 3. Ночь: условие неверно — работает вторая ветка. Дверь закрывается и лампа загорается сами.
        S.say(tim, "k02", pause=0.2)
        marked("сумерки")
        key = "n02"

        def night():
            """Темнеет; как только лампа зажглась — огонёк схемы идёт по стрелке «нет»."""
            dusk = dict({"time_lapse": {"to": 0.72, "sec": cls.DUSK}}, **calc("темнеет…"))
            first = tim.act([{"setup": dusk, "dur": 0}, {"wait": 1.8}, {"setup": calc(""), "dur": 0}])["end_frame"]
            now = state(0.1)
            # Предел — с запасом: на репетиции кадры идут вдвое быстрее игрового времени.
            while not now["lamp"] and (now["frame"] - first) / 30.0 < cls.DUSK * 3.0 + 6.0:
                now = state(0.1)
            seen.update(now)
            S.note("ночь: лампа зажглась через", round(1.8 + (now["frame"] - first) / 30.0, 1), "с после заката")
            act(stroll("f", ["q", "no"]))
            marked("ночь")                         # кадр превью — через 0,7 с: ночь, горит фонарь, облачков нет
            tim.act([{"wait": 1.0}, {"setup": calc("день? — нет, ночь!"), "dur": 0}])

        else_at = at_phrase(S, key, "это вторая", -0.1)
        speak(key, [(0.1, night),
                    (else_at - 0.35, lambda: act(calc(""))),
                    (else_at, lambda: act(calc("вторая ветка — «иначе»")))], pause=0.3)
        expect("ночь: дверь закрыта, заслонка открыта, фонарь горит", day=False, shut=True, gate=True, lamp=True)
        tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}])
        S.say(tim, "t02", pause=0.5)

        # Перестройка (вырезано): снова день; вместо двери и фонаря — звонок из плитки и пианино, луч идёт влево.
        marked("перестройка")
        plate, piano = (cls.BELL["plate"], low), (cls.BELL["piano"], low)
        source, end, guest = cls.BELL["ember"], cls.BELL["end"], cls.BELL["guest"]
        gone = [[x, low, air] for x in cls.SHELF] + [[DOOR, top, air], [DOOR, low, air]]
        tim.act([{"setup": {"tags": [], "flow": [{"id": "f", "remove": True}], "time": 0.30, "freeze": True}, "dur": 0},
                 {"setup": {"unbuild": [list(cell) for cell in parts]}}, {"wait": 0.2},
                 {"setup": {"set": gone + [[end, low, log]]}}, {"wait": 0.2},
                 {"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(guest)]}}, {"wait": 0.2},
                 {"setup": {"build": [[source, low, "Ember", 2, GREEN], [plate[0], low, "Plate"],
                                      [piano[0], low, "Piano", cls.NOTE]]}},
                 {"setup": {"machine_set": [[source, low, {"coal": 8}]]}}, {"wait": 0.6}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        rect = [piano[0], low, source, low]

        def heard(wait=0.05):
            """Плитка и пианино по игре: нажата ли плитка и сколько раз прозвучало пианино."""
            ack = tim.act([{"setup": {"mprobe": rect}, "dur": 0}, {"wait": wait}])
            return {"pressed": lit(ack, plate), "plays": int(probed(ack, piano, "plays") or 0),
                    "frame": ack["end_frame"]}

        found = EP.machines(tim, rect)
        kinds = [(found.get((x, low)) or {}).get("kind") for x in (source, plate[0], piano[0])]
        quiet = heard()
        S.note("звонок: постройки", kinds, "плитка нажата", quiet["pressed"], "пианино прозвучало", quiet["plays"],
               "за пианино бревно", EP.tile(tim, (end, low)) == log)
        if kinds != ["Ember", "Plate", "Piano"] or quiet["pressed"] or quiet["plays"] != 0:
            raise RuntimeError(f"звонок собран не так: {kinds}, {quiet}")
        labels = [{"at": [plate[0] + 0.5, 42.75], "text": "плитка", "color": sky}]
        act({"tags": labels})
        ack = tim.act([{"wait": 0.8}])
        S.mark(tim, "звонок", ack)

        # 4. Ветвление без «иначе»: гость на плитке — пианино мяукает.
        key = "n03"
        speak(key, [(0.3, lambda: act(bell(1, active="q", grow=0.3))),
                    (at_phrase(S, key, "если на ней", -0.2), lambda: act(bell(3, active="q")))], pause=0.1)
        kir.soft([{"goto": [plate[0], G], "max": 6}, {"face": -1}])
        now = heard(0.1)
        first = now["frame"]
        while now["plays"] == quiet["plays"] and (now["frame"] - first) / 30.0 < 8.0:
            now = heard(0.1)
        S.note("гость на плитке: плитка нажата", now["pressed"], "пианино прозвучало", now["plays"])
        if not now["pressed"] or now["plays"] != quiet["plays"] + 1:
            raise RuntimeError(f"гость на плитке, а пианино прозвучало {now['plays']} раз")
        sung = labels + [{"at": [piano[0] + 0.5, low - 0.55], "text": "мяу!", "color": "#FFFFFF"}]
        act(dict(stroll("b", ["q", "ring", "next"]), tags=sung))
        marked("гость")
        tim.act([{"wait": 0.9}])
        S.say(tim, "k03", pause=0.2)

        # 5. Гостя нет — ничего не происходит: огонёк схемы идёт мимо действия.
        kir.soft([{"goto": [guest, G], "max": 6}, {"face": -1}])
        key = "n04"

        def nobody():
            """Кир сошёл с плитки: она отпущена, пианино молчит — так показывает игра."""
            now = heard()
            S.note("гостя нет: плитка нажата", now["pressed"], "пианино прозвучало", now["plays"])
            if now["pressed"] or now["plays"] != quiet["plays"] + 1:
                raise RuntimeError(f"гостя нет, а плитка нажата или пианино прозвучало снова: {now}")
            act(dict(stroll("b", ["q", "next"]), tags=labels, **calc("гость? — нет")))

        half_at = at_phrase(S, key, "Это неполное", -0.1)
        speak(key, [(0.2, nobody),
                    (half_at - 0.35, lambda: act(calc(""))),
                    (half_at, lambda: act(calc("неполное ветвление")))], pause=0.4)

        # 6. Вывод.
        marked("вывод")
        act(calc(""))
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i31"] = I31


# ------------------------------------------------------------------ I32. СЛОЖНЫЙ ВЫБОР ИЗ ПРОСТЫХ РАЗВИЛОК
class I32:
    """Как найти самый полный сундук из трёх: сложный выбор собирают из простых развилок. Первая сцена — три
    сундука с грибами. Кир идёт от сундука к сундуку и сравнивает по одному: лучший — первый; во втором больше?
    в третьем больше? Сколько грибов в каждом сундуке, режиссёр читает из игры (mprobe → items), сравнения
    считаются по этим числам, и по ним же огонёк шага идёт по блок-схеме с двумя ромбами подряд. Вторая сцена —
    условие из двух частей на настоящей механике: луч огонька идёт к двери через датчик «день» и нажимную
    плитку. Дверь открыта, только когда сейчас день И на плитке гость: днём без гостя она закрыта, с гостем —
    открыта, ночью (она наступает ускоренно) закрыта и с гостем. Каждый случай ложится строкой в табло — по
    тому, что показывают датчик, плитка и дверь в игре. Между сценами площадку перестраивает режиссёр
    (вырезано). Рисунок съёмки — блок-схемы, табло, ярлыки с числом, подписи и облачко Тима."""

    SERIES = "informatics"
    TITLE = ("Как найти самый полный сундук из трёх?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ГДЕ БОЛЬШЕ", "ГРИБОВ?")
    CENTER = 365.5
    CAM_Y = 37.5                         # кадр на треть клетки выше обычного: над схемой — место подписи крючка
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    TIM_X = 361
    CHESTS = (364, 366, 368)             # сундуки стоят через клетку: Кир встаёт слева от каждого
    HELD = (6, 3, 8)                     # сколько грибов в сундуках
    # Вторая сцена: огонёк, датчик «день», плитка и дверь в две клетки стоят через клетку — в просветах виден луч.
    GATE = {"ember": 362, "sensor": 364, "plate": 366, "door": 368, "wall": 370}
    DUSK = 3.0                           # за сколько секунд наступает ночь
    # pick — первый блок схемы выбора (в широком кадре блоки стоят в ряд, в вертикальном — столбиком);
    # both — ромб схемы условия «и», table — табло случаев; kir — где Кир стоит в начале второй сцены.
    WIDE = {"pick": (358.25, 34.5), "both": (359.6, 34.6), "table": (368.2, 34.2), "kir": 359}
    TALL = {"pick": (363.85, 26.6), "both": (363.0, 27.2), "table": (362.1, 30.6), "kir": 360}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, в каком сундуке больше всего грибов?"),
        "t01": ("t", "Сравнивай по одному, а лучший запоминай!"),
        "n01": ("n", "Сначала лучший — первый: в нём шесть грибов. Во втором три. Три больше шести? Нет — лучший "
                     "прежний. В третьем восемь. Восемь больше шести? Да — теперь лучший третий."),
        "k02": ("k", "Самый полный — третий!"),
        "n02": ("n", "Две развилки подряд — и выбор из трёх готов. Так сложный выбор собирают из простых "
                     "развилок."),
        "t02": ("t", "А условия соединяют словом «и»!"),
        "n03": ("n", "Дверь открывается, если сейчас день и на плитке гость. День есть, а гостя нет — "
                     "дверь закрыта."),
        "k03": ("k", "Я пришёл — и дверь открылась!"),
        "n04": ("n", "А ночью гость на месте, но дня нет — и дверь закрыта. Условие с «и» верно, только когда "
                     "верны обе части."),
        "n05": ("n", "Запомни. Сложный выбор собирают из простых развилок — подряд или одна в другой. "
                     "А условия соединяют словами «и» и «или»."),
    }
    # Между сценами площадку перестраивает режиссёр — этот кусок вырезан.
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("дверь", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Три сундука с грибами"), ("выбор", "Сравниваем по одному"),
                ("две", "Две развилки подряд"), ("дверь", "Условие со словом «и»"), ("вывод", "Что запомнить")]
    HOOK = ("да", -45, 150)              # в третьем сундуке больше — ярлык «лучший» переходит к нему
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("из простых", "badge:<>", "СЛОЖНЫЙ ВЫБОР — ИЗ ПРОСТЫХ", "", 0, (255, 255, 255)),
            ("подряд", "badge:2", "РАЗВИЛКИ — ПОДРЯД", "", 0, (255, 255, 255)),
            ("соединяют", "badge:&", "УСЛОВИЯ — «И», «ИЛИ»", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ГДЕ БОЛЬШЕ", "ГРИБОВ?"],
        # В широком кадре схема стоит под подписью в одну строку; в вертикальном схема занимает верх кадра,
        # и подпись в две строки опущена под неё.
        "hook_text_wide": ["ГДЕ БОЛЬШЕ ГРИБОВ?"],
        "hook_text_y": 0.03,
        "hook_text_y_portrait": 0.495,
        "hook_say": "Сравнивай по одному!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "СРАВНИВАЙ ПО ОДНОМУ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как собрать сложный выбор из простых развилок. Ставь лайк и подписывайся "
                     "на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью — сундуки и дверь крупно, ниже схемы и табло: A — лучший сундук найден, B — гость на плитке,
        # дверь открыта. У кадра A наклейка стоит под сундуками: над ними — ярлык «лучший».
        "thumbs": {"a": ["ГДЕ БОЛЬШЕ", "ГРИБОВ?"], "b": ["ДЕНЬ И ГОСТЬ —", "ДВЕРЬ ОТКРЫТА!"],
                   "sticker": "ПО ОДНОМУ!", "sticker_a": (0.5, 0.93), "sticker_b": (0.5, 0.5),
                   "sticker_shorts": (0.5, 0.655), "lines_y_a": 0.06, "lines_y_b": 0.08, "lines_y_shorts": 0.52},
        "thumb_a_at": ("третий", -0.3), "thumb_a_crop": (702, 540, 2.0),
        "thumb_b_at": ("гость", 1.0), "thumb_b_crop": (671, 514, 1.75),
        "yt_title": "Как найти самый полный сундук из трёх? Сложный выбор из развилок | Мур-Глитч",
        "yt_alt": ["Где больше грибов? Две развилки подряд и условие «и»",
                   "Сравнивай по одному: как алгоритм выбирает из трёх"],
        "yt_about": [
            "Выбрать из трёх алгоритм сразу не умеет — зато умеет сравнить два числа. Котики в игре «Мур-Глитч» "
            "ищут самый полный сундук с грибами: запоминают лучший и сравнивают с ним остальные по одному. "
            "Получаются две развилки подряд. А потом собирают дверь, которая открывается, только когда "
            "сейчас день и на плитке стоит гость, — условие из двух частей со словом «и».",
            "Грибы в сундуках настоящие: сколько их, мы читаем из игры, и сравнения считаются по этим числам. "
            "Датчик дня, плитка и дверь на луче тоже настоящие; ночь наступает ускоренно, между сценами "
            "площадку перестроили. Блок-схемы, табло и подписи мы нарисовали.",
        ],
        "yt_remember": ["сложный выбор собирают из простых развилок;",
                        "чтобы выбрать из трёх, сравнивают по одному и запоминают лучший;",
                        "условия соединяют словами «и», «или»;",
                        "условие с «и» верно, только когда верны обе части."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "ветвление", "алгоритм",
                    "наибольшее из трёх", "составное условие", "логическое и", "блок-схема",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: возьми три карандаша и найди самый длинный, сравнивая только по два. "
                   "Сколько сравнений понадобилось? А если карандашей четыре?",
        "yt_shorts": "Где больше грибов? Сравнивай по одному!",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        chests = list(cls.CHESTS)
        mushroom, log, air = I["MUSHROOM"], T["LOG"], T["AIR"]
        door_tile, open_tile = T["LIGHT_DOOR"], T["LIGHT_DOOR_OPEN"]
        top, low = G - 1, G
        gold, sky = "#FFD86E", "#8CEBFF"
        ordinal = ["первый", "второй", "третий"]
        scene = {"held": [], "best": None}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Счёт в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def think(text, **setup):
            """Новое облачко Тима — после короткой паузы без облачка: смена текста на месте в кадре почти не видна."""
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}, {"setup": dict(setup, **calc(text)), "dur": 0}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def counted():
            """Сколько грибов в каждом сундуке — из игры."""
            ack = tim.act([{"setup": {"mprobe": [chests[0], G, chests[-1], G]}, "dur": 0}, {"wait": 0.05}])
            scene["held"] = [int((probed(ack, (x, G), "items") or {}).get(str(mushroom), 0)) for x in chests]
            return scene["held"]

        def labels():
            """Ярлыки с числом грибов, номера сундуков под полом и ярлык «лучший» над лучшим сундуком."""
            held = zip(chests, scene["held"])
            tags = [{"at": [x + 0.5, G], "items": [mushroom], "count": count} for x, count in held]
            tags += [{"at": [x + 0.5, 42.75], "text": str(index + 1), "color": sky} for index, x in enumerate(chests)]
            more = {}
            if scene["best"] is not None:
                x = chests[scene["best"]]
                tags.append({"at": [x + 0.5, 39.95], "text": "лучший", "color": gold})
                more["glow"] = [{"id": "best", "cells": [[x, G]], "t": 0.5, "to": 0.9, "sec": 0.3, "pulse": True}]
            return dict({"tags": tags}, **more)

        def pick(**more):
            """Схема выбора: лучший — первый, потом две развилки подряд. В широком кадре главная линия идёт
            слева направо, действия веток «да» стоят под ней; в вертикальном — сверху вниз, действия справа."""
            if portrait:
                places = {"start": [0, 0], "q2": [0, 1.75], "set2": [3.3, 3.5], "q3": [0, 4.75], "set3": [3.3, 6.5],
                          "end": [0, 7.6]}
            else:
                places = {"start": [0, 0], "q2": [4.6, 0], "set2": [7.5, 2.0], "q3": [10.4, 0], "set3": [13.3, 2.0],
                          "end": [15.2, 0]}
            texts = {"start": ("op", "лучший — 1-й"), "q2": ("if", "во 2-м\nбольше?"), "set2": ("op", "лучший — 2-й"),
                     "q3": ("if", "в 3-м\nбольше?"), "set3": ("op", "лучший — 3-й"), "end": ("end", "готово")}
            shapes = [{"id": name, "kind": kind, "text": text, "at": places[name]}
                      for name, (kind, text) in texts.items()]
            if portrait:
                links = [["start", "q2"], ["q2", "q3", "нет"], ["q2", "set2", "да"], ["set2", "q3"],
                         ["q3", "end", "нет"], ["q3", "set3", "да"], ["set3", "end"]]
            else:
                def down(asked, action):
                    return {"from": asked, "to": action, "text": "да", "out": "bottom", "in": "left"}

                def back(action, onward):
                    """Из действия ветки «да» — вверх на главную линию и по ней в следующий блок."""
                    return {"from": action, "to": onward, "out": "top", "in": "left", "via": [[places[action][0], 0]]}

                links = [["start", "q2"], ["q2", "q3", "нет"], down("q2", "set2"), back("set2", "q3"),
                         ["q3", "end", "нет"], down("q3", "set3"), back("set3", "end")]
            entry = {"id": "f", "at": list(spot["pick"]), "nodes": shapes, "links": links}
            return {"flow": [dict(entry, **more)]}

        def stroll(chart, path):
            return {"flow": [{"id": chart, "walk": path, "speed": 5, "pause": 0.3}]}

        def beside(index):
            """Кир встаёт слева от сундука index; где он встал, читается из игры."""
            kir.soft([{"goto": [chests[index] - 1, G], "max": 6}, {"face": 1}])
            at = int(kir.status()["player"]["pos"][0] // 16)
            if at != chests[index] - 1:
                raise RuntimeError(f"Кир в клетке {at}, а шёл к сундуку {index + 1}")

        def compared(index):
            """Развилка для сундука index: больше, чем в лучшем, — лучший теперь он. Числа — из игры."""
            held = counted()
            value, best = held[index], held[scene["best"]]
            bigger = value > best
            asked, action = f"q{index + 1}", f"set{index + 1}"
            onward = "end" if index == len(chests) - 1 else f"q{index + 2}"
            path = [asked, action, onward] if bigger else [asked, onward]
            verdict = "да!" if bigger else "нет"
            act(dict(stroll("f", path), **calc(f"{value} больше {best}? — {verdict}")))
            return bigger

        def crowned(index):
            """Ярлык «лучший» переходит к сундуку index."""
            scene["best"] = index
            act(labels())

        if cls.HELD != (6, 3, 8):
            raise RuntimeError("числа грибов не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [chests[0] - 1, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        stands = [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(chests[0] - 1)]
        tim.act([{"setup": {"teleport": stands}}, {"wait": 0.3},
                 {"setup": {"build": [[x, G, "Chest"] for x in chests]}}, {"wait": 0.2},
                 {"setup": {"stock": [[x, G, mushroom, count] for x, count in zip(chests, cls.HELD)]}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        S.note("старт: грибов в сундуках", counted())
        if tuple(scene["held"]) != cls.HELD:
            raise RuntimeError(f"в сундуках {scene['held']}, а нужно {cls.HELD}")
        act(labels())
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Выбрать из трёх: сравнивать по одному и запоминать лучший. Схема встаёт на словах Тима.
        S.say(tim, "k01", pause=0.3)
        key = "t01"

        def drawn():
            act(pick(grow=0.8))
            marked("выбор")

        speak(key, [(at_phrase(S, key, "а лучший", -0.2), drawn)])

        # 2. Две развилки подряд: огонёк шага идёт по схеме, Кир — от сундука к сундуку.
        key = "n01"
        went = {}

        def first():
            crowned(0)
            act({"flow": [{"id": "f", "active": "start"}]})

        def second():
            beside(1)
            act(stroll("f", ["start", "q2"]))

        def third():
            act(calc(""))
            beside(2)

        def last():
            marked("да")
            went["third"] = compared(2)

        speak(key, [(0.2, first),
                    (at_phrase(S, key, "Во втором", -0.3), second),
                    (at_phrase(S, key, "Три больше", -0.2), lambda: went.update(second=compared(1))),
                    (at_phrase(S, key, "В третьем", -0.4), third),
                    (at_phrase(S, key, "Восемь больше", -0.2), last),
                    (at_phrase(S, key, "теперь лучший", -0.1), lambda: crowned(2))], pause=0.3)
        S.note("сравнения: во втором больше", went.get("second"), "в третьем больше", went.get("third"),
               "лучший", ordinal[scene["best"]], "грибов", scene["held"])
        if (went.get("second"), went.get("third"), scene["best"]) != (False, True, 2):
            raise RuntimeError(f"сравнения {went}, лучший {scene['best']}, а в реплике — нет, да и третий")
        tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.9}])
        marked("третий")                           # за треть секунды до метки — кадр превью: облачков нет
        S.say(tim, "k02", pause=0.3)

        marked("две")
        key = "n02"
        build_at = max(2.2, at_phrase(S, key, "Так сложный", 0.0))
        speak(key, [(0.3, lambda: act(dict({"flow": [{"id": "f", "active": "q2"}]}, **calc("развилка первая…")))),
                    (1.3, lambda: act({"flow": [{"id": "f", "active": "q3"}]})),
                    (1.6, lambda: think("…и развилка вторая")),
                    (build_at - 0.1, lambda: think("сложный выбор — из простых"))], pause=0.4)

        # Перестройка (вырезано): вместо сундуков — огонёк, датчик «день», плитка и дверь на луче.
        marked("перестройка")
        gate = cls.GATE
        ember, sensor, plate, door, wall = [gate[name] for name in ("ember", "sensor", "plate", "door", "wall")]
        walls = [[door, top, door_tile], [door, low, door_tile], [wall, top, log], [wall, low, log]]
        tim.act([{"setup": dict(calc(""), tags=[], glow=False, flow=[{"id": "f", "remove": True}]), "dur": 0},
                 {"setup": {"unstock": [[x, G, mushroom, 0] for x in chests]}},
                 {"setup": {"unbuild": [[x, G] for x in chests]}}, {"wait": 0.2},
                 {"setup": {"teleport": [[TIM] + PD.stand(cls.TIM_X), [KIR] + PD.stand(spot["kir"])], "set": walls}},
                 {"wait": 0.2},
                 {"setup": {"build": [[ember, low, "Ember", 0, GREEN], [sensor, low, "Sensor", 0],
                                      [plate, low, "Plate"]]}},
                 {"setup": {"machine_set": [[ember, low, {"coal": 8}]]}}, {"wait": 0.6}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        cases = []

        def state(wait=0.05):
            """Что сейчас в игре: день ли (датчик пропускает луч), стоит ли гость на плитке, открыта ли дверь."""
            ack = tim.act([{"setup": {"probe": [door, top, door, low]}, "dur": 0}, {"wait": wait}])
            tiles = [int(row[0]) for row in (ack.get("probe") or {}).get("rows") or []]
            return {"day": lit(ack, (sensor, low)), "guest": lit(ack, (plate, low)), "door": tiles == [open_tile] * 2,
                    "shut": tiles == [door_tile] * 2, "frame": ack["end_frame"]}

        def case(name, **want):
            """Случай сверяется с игрой и ложится строкой в табло: день, гость, дверь."""
            now = state()
            S.note(name, {key: value for key, value in now.items() if key != "frame"})
            wrong = {key: now[key] for key, value in want.items() if now[key] != value}
            if wrong:
                raise RuntimeError(f"{name}: в игре {now}, а нужно {want}")
            cases.append(["да" if now["day"] else "нет", "да" if now["guest"] else "нет",
                          "открыта" if now["door"] else "закрыта"])
            return {"board": [{"id": "t", "at": list(spot["table"]), "cell": [38, 12], "title": "день и гость",
                               "head": ["день", "гость", "дверь"], "cells": [list(row) for row in cases],
                               "row": len(cases) - 1, "tone": "screen"}]}

        def both(count, **more):
            """Схема условия из двух частей: ромб и одна ветка."""
            shapes = [{"id": "q", "kind": "if", "text": "день и\nгость?", "at": [0, 0]},
                      {"id": "open", "kind": "op", "text": "открыть дверь", "at": [5.0, 0]}]
            links = [["q", "open", "да"]] if count > 1 else []
            entry = {"id": "g", "at": list(spot["both"]), "nodes": shapes[:count], "links": links}
            return {"flow": [dict(entry, **more)]}

        names = [{"at": [sensor + 0.5, 42.75], "text": "день", "color": sky},
                 {"at": [plate + 0.5, 42.75], "text": "плитка", "color": sky},
                 {"at": [door + 0.5, 42.75], "text": "дверь", "color": gold}]
        found = EP.machines(tim, [ember, low, plate, low])
        kinds = [(found.get((x, low)) or {}).get("kind") for x in (ember, sensor, plate)]
        S.note("дверь: постройки", kinds, "стена за дверью", EP.tile(tim, (wall, low)) == log)
        if kinds != ["Ember", "Sensor", "Plate"]:
            raise RuntimeError(f"схема двери собрана не так: {kinds}")
        act({"tags": names})
        ack = tim.act([{"wait": 0.8}])
        S.mark(tim, "дверь", ack)

        # 3. Условие из двух частей: день есть, гостя нет — дверь закрыта.
        S.say(tim, "t02", pause=0.3)
        key = "n03"
        speak(key, [(0.3, lambda: act(both(1, active="q", grow=0.3))),
                    (at_phrase(S, key, "если сейчас", -0.2), lambda: act(both(2, active="q"))),
                    (at_phrase(S, key, "День есть", -0.2),
                     lambda: act(case("день без гостя", day=True, guest=False, shut=True)))], pause=0.2)

        # 4. Гость встал на плитку: день и гость — дверь открылась.
        kir.soft([{"goto": [plate, G], "max": 8}, {"face": 1}])
        now = state(0.1)
        first_frame = now["frame"]
        while not now["door"] and (now["frame"] - first_frame) / 30.0 < 8.0:
            now = state(0.1)
        act(dict(case("день и гость", day=True, guest=True, door=True), **stroll("g", ["q", "open"])))
        marked("гость")                            # кадр превью — через секунду: гость на плитке, дверь открыта
        tim.act([{"wait": 1.3}])
        S.say(tim, "k03", pause=0.3)

        # 5. Ночью гость на месте, а дня нет: одной части мало — дверь закрыта.
        marked("ночь")
        key = "n04"

        def night():
            """Темнеет; как только дверь закрылась — случай ложится в табло."""
            ack = tim.act([{"setup": {"time_lapse": {"to": 0.72, "sec": cls.DUSK}}, "dur": 0}, {"wait": 0.1}])
            first = ack["end_frame"]
            now = state(0.1)
            # Предел — с запасом: на репетиции кадры идут вдвое быстрее игрового времени.
            while not now["shut"] and (now["frame"] - first) / 30.0 < cls.DUSK * 10.0 + 10.0:
                now = state(0.1)
            S.note("ночь: дверь закрылась через", round((now["frame"] - first) / 30.0, 1), "с после заката")
            act(dict(case("ночь с гостем", day=False, guest=True, shut=True), flow=[{"id": "g", "active": "q"}]))

        parts_at = at_phrase(S, key, "Условие с", -0.1)
        speak(key, [(0.1, night),
                    (parts_at, lambda: act(calc("нужны обе части: день и гость"))),
                    (parts_at + 2.2, lambda: act(dict(calc(""), flow=[{"id": "g", "active": ""}])))], pause=0.4)
        S.note("табло случаев", cases)
        if cases != [["да", "нет", "закрыта"], ["да", "да", "открыта"], ["нет", "да", "закрыта"]]:
            raise RuntimeError(f"случаи {cases}")

        # 6. Вывод.
        marked("вывод")
        act(calc(""))
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i32"] = I32


# ------------------------------------------------------------------ I33. ЦИКЛ «ПОКА»
class I33:
    """Сколько шагов до стены: цикл «пока» на настоящем исполнителе — заводном котике (docs/clockwork.md).
    Тим набирает в окне пульта ленту «пока · шаг · покрась · конец», жмёт «пуск», и котик идёт по коридору
    сам: перед каждым шагом он смотрит, свободно ли впереди, и красит пол под собой цветом пульта. Какую клетку
    ленты он выполняет, где стоит и какие клетки покрасил, режиссёр читает из игры, и по этому огонёк шага идёт
    по блок-схеме с петлёй, растёт счётчик шагов, а в облачке Тима — ответ проверки. Три коридора подряд: в три
    клетки, в семь (лента та же, шагов больше) и стена сразу — действие не выполняется ни разу. Между
    коридорами Тим жмёт «на место» — котик возвращается к пульту, краска стирается, — а стену переставляет
    режиссёр. Пульт ставит режиссёр. Рисунок съёмки — блок-схема, счётчик, лента словами и облачко Тима."""

    SERIES = "informatics"
    TITLE = ("Сколько шагов до стены?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ИДИ, ПОКА", "СВОБОДНО!")
    CENTER = 364.5                       # середина вертикального кадра: в нём и пульт, и стена длинного коридора
    WIDE_AT = 365.5                      # середина широкого кадра
    CAM_Y = 37.5                         # кадр на треть клетки выше обычного: над схемой — место подписи крючка
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    PULT = 360                           # пульт заводного котика: котик стоит справа от него и смотрит в коридор
    START = 361                          # клетка котика у пульта — отсюда он начинает каждый коридор
    WALLS = (365, 369, 362)              # где стоит стена в трёх коридорах: три клетки, семь и ни одной
    TAPE = [9, 1, 13, 12]                # пока · шаг · покрась · конец (ClockworkConsole.Cmd)
    TAPE_TEXT = "пока, шаг, покрась, конец"
    # tim — где Тим набирает ленту (оттуда он достаёт до пульта клавишей E), aside — куда он отходит, пока котик
    # идёт (иначе голова закрывает ленту над пультом), kir — где стоит Кир; flow — середина ромба схемы (в
    # вертикальном — овала «начало»): в широком кадре блоки стоят в ряд, в вертикальном — столбиком; count —
    # счётчик шагов; tape — табло «лента словами» (середина и верх).
    WIDE = {"tim": 359, "aside": 358, "kir": 356, "flow": (365.9, 34.3), "count": (372.5, 34.6),
            "tape": (357.1, 32.9), "tape_col": True}
    TALL = {"tim": 359, "aside": 358, "kir": 357, "flow": (364.5, 27.0), "count": (364.4, 33.1),
            "tape": (364.5, 34.9), "tape_col": False}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, сколько шагов заводному котику до стены?"),
        "t01": ("t", "Считать не нужно. Пусть идёт, пока впереди свободно!"),
        "t02": ("t", "Набираю ленту: «пока», а внутри — «шаг» и «покрась»."),
        "n01": ("n", "Это цикл «пока». Перед каждым шагом — проверка условия: впереди свободно? Если да — шаг, "
                     "покрасить клетку и вернуться к проверке."),
        "n02": ("n", "Впереди свободно — шаг. Снова свободно — ещё шаг. И ещё один. А теперь впереди стена: "
                     "условие неверно — и цикл закончился."),
        "k02": ("k", "Три шага — и стена!"),
        "t03": ("t", "А теперь коридор длиннее! Котика — на место, и снова пуск."),
        "n03": ("n", "Лента та же, а шагов уже семь. Сколько раз повторять, цикл узнаёт по дороге."),
        "k03": ("k", "А если стена сразу?"),
        "n04": ("n", "Проверка — и сразу «нет». Действие не выполнилось ни разу."),
        "n05": ("n", "Запомни. Цикл «пока» повторяет действие, пока условие верно. Проверка стоит перед "
                     "действием, поэтому повторов может не быть совсем."),
    }
    CUT = [("старт", 0, "лента", 0, {"hold": 2.5}), ("лента", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Сколько шагов до стены?"), ("лента", "Лента для котика"),
                ("цикл", "Проверка перед каждым шагом"), ("три", "Коридор в три клетки"),
                ("семь", "Коридор в семь клеток"), ("сразу", "Стена сразу"), ("вывод", "Что запомнить")]
    HOOK = ("семь", -6, 150)             # длинный коридор: котик шагает и красит, пока впереди свободно
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("повторяет", "badge:<>", "ПОКА ВЕРНО — ПОВТОРЯЙ", "", 0, (255, 255, 255)),
            ("Проверка стоит", "badge:1", "СНАЧАЛА — ПРОВЕРКА", "", 0, (255, 255, 255)),
            ("повторов может", "badge:0", "МОЖЕТ, И НИ РАЗУ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ИДИ, ПОКА", "СВОБОДНО!"],
        # В широком кадре схема стоит под подписью в одну строку; в вертикальном схема занимает верх кадра,
        # и подпись в две строки опущена под неё.
        "hook_text_wide": ["ИДИ, ПОКА СВОБОДНО!"],
        "hook_text_y": 0.03,
        "hook_text_y_portrait": 0.44,
        "hook_say": "А если стена сразу? Тогда ни шагу!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "ПОКА СВОБОДНО — ИДИ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как работает цикл «пока». Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью — коридор крупно, ниже схемы: A — клетки покрашены, котик у стены; B — стена сразу. Кадр
        # сдвинут к котику: наклейки котиков закрывают края.
        "thumbs": {"a": ["ИДИ, ПОКА", "СВОБОДНО!"], "b": ["СТЕНА СРАЗУ —", "НИ ШАГУ!"],
                   "sticker": "ЦИКЛ «ПОКА»", "sticker_a": (0.5, 0.45), "sticker_b": (0.5, 0.45),
                   "sticker_shorts": (0.5, 0.66), "lines_y_a": 0.06, "lines_y_b": 0.06, "lines_y_shorts": 0.5},
        "thumb_a_at": ("дошёл", 0.6), "thumb_a_crop": (802, 540, 2.0),
        "thumb_b_at": ("ноль", -0.3), "thumb_b_crop": (450, 540, 2.0),
        "yt_title": "Сколько шагов до стены? Цикл «пока» | Мур-Глитч",
        "yt_alt": ["Иди, пока свободно! Как работает цикл «пока»",
                   "А если стена сразу? Цикл, который может не сделать ни шага"],
        "yt_about": [
            "Сколько шагов до стены, если не знаешь длину коридора? Считать не нужно: иди, пока впереди "
            "свободно. Это цикл «пока»: перед каждым шагом — проверка условия. Заводной котик в игре "
            "«Мур-Глитч» с одной и той же лентой проходит коридор в три клетки и в семь и красит пол за собой. "
            "А если стена стоит сразу, действие не выполняется ни разу.",
            "Котик в ролике настоящий: ленту «пока — шаг, покрась» Тим набирает в окне пульта, и котик сам "
            "проверяет, свободно ли впереди, шагает и красит. Между коридорами стену переставляем мы. Блок-схему, "
            "счётчик и подписи мы нарисовали, а огонёк на схеме идёт за тем, что делает котик.",
        ],
        "yt_remember": ["цикл «пока» повторяет действие, пока условие верно;",
                        "проверка стоит перед действием;",
                        "сколько будет повторов, заранее неизвестно;",
                        "если условие неверно сразу, действие не выполнится ни разу."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "цикл пока", "цикл", "алгоритм",
                    "цикл с предусловием", "блок-схема", "исполнитель", "заводной котик",
                    "программирование для детей", "как думает компьютер", "научпоп для детей", "почемучка",
                    "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: поиграй в исполнителя. Команда — «пока впереди свободно, шагни». Сколько "
                   "шагов выйдет от дивана до стены? А в игре собери пульт, набери «пока — шаг, покрась» "
                   "и проверь коридоры разной длины.",
        "yt_shorts": "Иди, пока свободно! Цикл «пока»",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        import robotics_episodes as ROB
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        START, PULT = cls.START, cls.PULT
        stone, air = T["STONE"], T["AIR"]
        last = max(cls.WALLS) - 1
        scene = {"wall": None, "said": ""}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Проверка в облачке Тима (без голоса). Пустой текст убирает облачко. Тот же текст заново не
            ставится: облачко проявляется по буквам, и на каждом круге оно начиналось бы сначала."""
            if text == scene["said"]:
                return {}
            scene["said"] = text
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        # Блок-схема цикла: в широком кадре блоки стоят в ряд, в вертикальном — столбиком (там обратная
        # стрелка сама обходит блоки слева).
        if portrait:
            shapes = {"start": {"id": "start", "kind": "start", "text": "начало", "at": [0, 0]},
                      "q": {"id": "q", "kind": "if", "text": "впереди\nсвободно?", "at": [0, 1.75]},
                      "end": {"id": "end", "kind": "end", "text": "конец", "at": [4.1, 1.75]},
                      "go": {"id": "go", "kind": "op", "text": "шаг и покрась", "at": [0, 4.0]}}
            back = ["go", "q"]
        else:
            shapes = {"start": {"id": "start", "kind": "start", "text": "начало", "at": [-4.6, 0]},
                      "q": {"id": "q", "kind": "if", "text": "впереди\nсвободно?", "at": [0, 0]},
                      "end": {"id": "end", "kind": "end", "text": "конец", "at": [4.6, 0]},
                      "go": {"id": "go", "kind": "op", "text": "шаг и покрась", "at": [0, 2.2]}}
            # Обратная стрелка обходит действие слева и вливается в стрелку от «начала» перед ромбом.
            back = {"from": "go", "to": "q", "out": "left", "in": "left", "via": [[-2.9, 2.2], [-2.9, 0]]}
        arrows = [["start", "q"], ["q", "end", "нет"], ["q", "go", "да"], back]

        def ends(arrow):
            return (arrow["from"], arrow["to"]) if isinstance(arrow, dict) else (arrow[0], arrow[1])

        def chart(names, loop=True, **more):
            """Схема из блоков names: она растёт вслед за словами. loop — нарисована ли обратная стрелка."""
            links = [arrow for arrow in arrows if all(name in names for name in ends(arrow))
                     and (loop or arrow is not back)]
            entry = {"id": "f", "at": list(spot["flow"]), "nodes": [shapes[name] for name in names], "links": links}
            return {"flow": [dict(entry, **more)]}

        def stroll(path, speed=6, rest=0.2):
            return {"flow": [{"id": "f", "walk": path, "speed": speed, "pause": rest}]}

        def count(steps):
            return {"board": [{"id": "n", "set": [[0, 0, str(steps)]]}]}

        def tape_board():
            """Табло «лента словами»: клетки ленты столбиком, рамка — та, что выполняет котик. В широком кадре
            оно стоит слева от блок-схемы (её панель рисуется поверх табло), в вертикальном — под счётчиком."""
            words = ["пока", "шаг", "покрась", "конец"]
            width = 30
            rows = [[word] for word in words] if spot["tape_col"] else [words]
            per_row = 1 if spot["tape_col"] else len(words)
            left = spot["tape"][0] - per_row * width / 32.0
            return {"board": [{"id": "tape", "remove": True},
                              {"id": "tape", "at": [left, spot["tape"][1]], "cell": [width, 12], "title": "лента",
                               "cells": rows, "grow": 0.4}]}

        def tape_mark(cur):
            if cur < 0:
                return {"board": [{"id": "tape", "mark": []}]}
            return {"board": [{"id": "tape", "mark": [[cur, 0] if spot["tape_col"] else [0, cur]]}]}

        def run_corridor(voice, steps_wanted, name, mark):
            """Тим жмёт «пуск» (окно уже открыто), котик идёт по коридору сам. Пока он идёт, режиссёр читает
            пульт раз в 0,1 с: какую клетку ленты выполняет котик и где он стоит. По этому — рамка на ленте,
            огонёк схемы, ответ проверки в облачке Тима и счётчик шагов. voice — реплика рассказчицы с пуска."""
            pult.press("run", 0.2)
            pult.window(False)
            marked(mark)             # метка — когда окно уже закрыто: с неё глава и крючок
            S.say(tim, voice, pause=0.0, block=False)
            tim.act([{"goto": [spot["aside"], G], "max": 3}, {"face": 1}])
            shown_cur, steps, went = None, 0, False
            for _turn in range(400):
                ack = tim.act([{"setup": {"mprobe": [PULT, G, PULT, G]}, "dur": 0}, {"wait": 0.1}])
                now = next((m for m in ack.get("mprobe") or [] if m.get("kind") == "Clockwork"), {})
                cur = int(now.get("cur", -1))
                cat_x = (now.get("cat") or [START, G])[0]
                setup = {}
                if cur != shown_cur and 0 <= cur < 4:
                    setup.update(tape_mark(cur))
                    if cur == 1:        # «шаг»: проверка ответила «да» — огонёк из ромба в действие
                        setup.update(stroll(["go", "q", "go"] if went else ["start", "q", "go"], speed=10, rest=0.05))
                        setup.update(calc("впереди свободно? — да"))
                        went = True
                    shown_cur = cur
                if cat_x - START != steps:
                    steps = cat_x - START
                    setup.update(count(steps))
                if setup:
                    act(setup)
                if int(now.get("state", 0)) != 1 and _turn > 4:
                    break
            final = pult.state()
            act(dict(tape_mark(-1), **stroll(["go", "q", "end"] if went else ["start", "q", "end"]),
                     **calc("впереди стена — нет!")))
            painted = [cell[0] for cell in (final.get("paint") or [])]
            cat_x = (final.get("cat") or [START, G])[0]
            S.note(name, "шагов", cat_x - START, "покрашены", painted, "состояние", final.get("state"),
                   "стена в клетке", scene["wall"], "лента", final.get("tape"))
            cells = list(range(START + 1, START + steps_wanted + 1))
            if cat_x != START + steps_wanted or painted != cells or int(final.get("state", 0)) != 2:
                raise RuntimeError(f"{name}: котик в клетке {cat_x}, покрашены {painted}, а нужно {cells}")
            if scene["wall"] != START + steps_wanted + 1:
                raise RuntimeError(f"{name}: стена в клетке {scene['wall']}")
            return final

        def move_wall(index):
            """Стену переставляет режиссёр: прежняя пропадает, новая встаёт на своё место."""
            wall = cls.WALLS[index]
            cells = [[scene["wall"], y, air] for y in (G - 1, G)] + [[wall, y, stone] for y in (G - 1, G)]
            tim.act([{"setup": {"set": cells}, "dur": 0}, {"wait": 0.1}])
            scene["wall"] = wall

        def again(index, slow_off=False):
            """Тим открывает окно, жмёт «на место» — котик у пульта, краска стёрта — и закрывает окно; стена
            встаёт на новое место у всех на глазах. slow_off — выключить «медленно»: длинный коридор котик
            проходит в обычном такте. В вертикальном кадре окно закрывает кадр целиком — оно открыто недолго."""
            pult.window(True, squeeze=True)
            pult.press("home", 0.4)
            home = pult.state()
            if (home.get("cat") or [0])[0] != START or home.get("paint"):
                raise RuntimeError(f"«на место»: котик в {home.get('cat')}, краска {home.get('paint')}")
            if slow_off:
                pult.press("slow", 0.3)
            pult.window(False)
            move_wall(index)
            act(dict(calc(""), **count(0), flow=[{"id": "f", "active": "start"}]))

        if cls.WALLS != (365, 369, 362) or START != PULT + 1:
            raise RuntimeError("коридоры не те, что в репликах: три клетки, семь и ни одной")
        EP.prepare(tim, kir)
        hide_vine(S, tim)
        # Куст у пульта рисуется поверх построек и закрыл бы пульт: в кадре его нет (мир не меняется).
        tim.act([{"setup": {"hide": {"plants": [PULT - 3, PULT + 1]}}}])
        floor = PD.probe(tim, [PULT, G + 1, last, G + 1])[0]
        if any(int(tile) == air for tile in floor):
            raise RuntimeError(f"под коридором дыра: {floor}")
        first = cls.WALLS[0]
        stands = [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]
        tim.act([{"setup": {"teleport": stands, "set": [[first, y, stone] for y in (G - 1, G)]}}, {"wait": 0.3},
                 {"setup": {"build": [[PULT, G, "Clockwork", 0]]}}, {"wait": 0.3},
                 {"setup": {"machine_set": [[PULT, G, {"slow": True}]]}}, {"wait": 0.4}])
        scene["wall"] = first
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.WIDE_AT) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER if portrait else cls.WIDE_AT, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        pult = ROB.Pult(S, tim, (PULT, G), cls.CENTER, portrait)
        pult.near_x, pult.aside_x = spot["tim"], spot["aside"]
        first_state = pult.state()
        S.note("старт: пульт", PULT, "котик", first_state.get("cat"), "смотрит", first_state.get("face"),
               "стена в клетке", first)
        if first_state.get("cat") != [START, G] or int(first_state.get("face", 0)) != 1:
            raise RuntimeError(f"котик стоит в {first_state.get('cat')} лицом {first_state.get('face')}")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Сколько шагов до стены? Считать не нужно: пусть котик идёт, пока впереди свободно.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.2)

        # 2. Лента: Тим набирает её в окне пульта, как игрок. Что встало на ленту, сверяется с игрой.
        marked("лента")
        pult.window(True, squeeze=True)

        speak("t02", [(at_phrase(S, "t02", word, -0.15), lambda name=name: pult.press(name, 0.2))
                      for word, name in (("«пока»", "cmd:9"), ("«шаг»", "cmd:1"), ("«покрась»", "cmd:13"))],
              pause=0.2)
        got = str(pult.state().get("tape", ""))
        if got != cls.TAPE_TEXT:
            S.note("ленту поставил режиссёр: в окне набралось", got)
            tim.act([{"setup": {"machine_set": [[PULT, G, {"tape": cls.TAPE}]]}, "dur": 0}, {"wait": 0.2}])
        pult.window(False)
        tim.act([{"goto": [spot["aside"], G], "max": 3}, {"face": 1}])

        # 3. Цикл «пока»: проверка перед каждым шагом. Схема растёт вслед за словами, лента — над площадкой.
        marked("цикл")
        key = "n01"
        counter = {"board": [{"id": "n", "at": list(spot["count"]), "cell": [36, 14], "font": 10,
                              "head": ["шагов"], "cells": [["0"]], "tone": "screen"}]}
        ask_at = max(1.5, at_phrase(S, key, "проверка условия", -0.2))
        yes_at = max(ask_at + 1.6, at_phrase(S, key, "Если да", -0.1))
        back_at = max(yes_at + 1.4, at_phrase(S, key, "вернуться", -0.2))
        speak(key, [(0.3, lambda: act(dict(chart(["start"], active="start", grow=0.3), **tape_board()))),
                    (ask_at, lambda: act(chart(["start", "q"], active="q"))),
                    (yes_at, lambda: act(chart(["start", "q", "go"], loop=False, active="go"))),
                    (back_at, lambda: act(dict(chart(["start", "q", "go", "end"], active="start"), **counter,
                                               **calc("и снова — к проверке"))))], pause=0.3)
        act(calc(""))

        # 4. Коридор в три клетки: три круга — и проверка отвечает «нет».
        pult.window(True)
        run_corridor("n02", 3, "коридор в три клетки", "три")
        ROB.after(S, tim, "n02", extra=0.3)
        act(calc(f"цикл закончился: шагов — 3"))
        S.say(tim, "k02", pause=0.3)
        act(calc(""))

        # 5. Коридор в семь клеток: лента та же, шагов больше. Котик идёт в обычном такте.
        speak("t03", [(0.1, lambda: again(1, slow_off=True)),
                      (at_phrase(S, "t03", "и снова пуск", -0.2), lambda: pult.window(True, squeeze=True))], pause=0.1)
        run_corridor("n03", 7, "коридор в семь клеток", "семь")
        ROB.after(S, tim, "n03", extra=0.3)
        tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}])
        marked("дошёл")                            # кадр превью — через 0,6 с: семь клеток покрашены, облачков нет
        tim.act([{"wait": 1.0}])

        # 6. Стена сразу: проверка отвечает «нет» с первого раза — действие не выполняется ни разу.
        speak("k03", [(0.1, lambda: again(2))], pause=0.1)
        pult.window(True, squeeze=True)
        run_corridor("n04", 0, "стена сразу", "сразу")
        ROB.after(S, tim, "n04", extra=0.3)
        tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.9}])
        marked("ноль")                             # за треть секунды до метки — кадр превью: облачков нет

        # 7. Вывод.
        marked("вывод")
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i33"] = I33


# ------------------------------------------------------------------ I35. ЦИКЛ СО СЧЁТЧИКОМ
class I35:
    """Как повторить ровно пять раз: цикл со счётчиком. Первая сцена — забор на настоящем исполнителе:
    заводной котик (docs/clockwork.md) ставит столбы по ленте «повтори 5 · поставь · вверх · вниз · конец».
    Брёвна лежат в сундуке у пульта; котик ставит столб, перелезает через него и спрыгивает — столбы встают
    через клетку. Ленту Тим набирает в окне пульта, как игрок. Какую клетку ленты выполняет котик и сколько
    столбов уже стоит, режиссёр читает из игры: по этому огонёк шага идёт по блок-схеме, растёт счётчик на
    табло, и рассказчица считает столбы, когда они встают. Вторая сцена — счётчик из настоящей механики:
    луч идёт через нажимную плитку в две защёлки подряд и в салютницу. Каждая защёлка делит импульсы пополам,
    и салют взлетает на каждый четвёртый шаг на плитку. Кир встаёт на плитку четыре раза; включены ли
    защёлки и горит ли луч в салютнице, читается из игры. Пульт и сундук ставит режиссёр; между сценами
    площадку перестраивает он же (вырезано) и включает первую защёлку, чтобы счёт начался с нуля. Рисунок
    съёмки — блок-схема, табло, лента словами и облачко Тима."""

    SERIES = "informatics"
    TITLE = ("Как повторить ровно пять раз?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("РОВНО ПЯТЬ —", "НИ СТОЛБОМ БОЛЬШЕ!")
    CENTER = 365.2                       # середина вертикального кадра: пульт слева, пятый столб справа
    WIDE_AT = 365.5                      # середина широкого кадра
    CAM_Y = 37.5                         # кадр на треть клетки выше обычного: над схемой — место подписи крючка
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    PULT = 360                           # пульт заводного котика: котик стоит справа и смотрит на будущий забор
    CHEST = 359                          # сундук у пульта, с другой стороны от котика: в нём пять брёвен
    START = 361                          # клетка котика у пульта
    POSTS = (362, 364, 366, 368, 370)    # столбы встают через клетку: поставь, вверх, вниз
    TAPE = [8 + 16 * 5, 14, 4, 5, 12]    # повтори 5 · поставь · вверх · вниз · конец (ClockworkConsole.Cmd)
    TAPE_WORDS = ["повтори 5", "поставь", "вверх", "вниз", "конец"]
    # Вторая сцена: огонёк и плитка, дальше две защёлки и салютница через клетку — в просветах виден луч.
    # rest — куда Кир сходит с плитки.
    RING = {"ember": 361, "plate": 362, "rest": 363, "first": 364, "second": 366, "launcher": 368}
    GUESTS = 4                           # на каком госте взлетает салют
    # tim — где Тим набирает ленту (до пульта он достаёт клавишей E), aside — куда отходит, пока котик идёт
    # (голова не закрывает ленту над пультом), kir — где стоит Кир; flow — середина ромба схемы (в
    # вертикальном — первого блока): в широком кадре блоки стоят в два ряда, в вертикальном — столбиком;
    # count — счётчик (в широком — справа от схемы: её панель рисуется поверх табло), tape — лента словами
    # (в широком — столбиком слева от схемы), guests — табло гостей второй сцены.
    WIDE = {"tim": 358, "aside": 357, "kir": 356, "flow": (366.6, 34.3), "count": (373.6, 34.7),
            "tape": (356.9, 32.9), "tape_col": True, "guests": (359.2, 34.6)}
    TALL = {"tim": 358, "aside": 357, "kir": 356, "flow": (364.3, 27.0), "count": (364.4, 34.0),
            "tape": (365.2, 35.7), "tape_col": False, "guests": (361.0, 30.0)}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Кир, нам нужен забор: ровно пять столбов!"),
        "k01": ("k", "Пусть котик ставит! А как он не собьётся со счёта?"),
        "n01": ("n", "Заведём счётчик. Сначала в нём единица. Пока счётчик не больше пяти, ставим столб "
                     "и прибавляем к счётчику один."),
        "t02": ("t", "Лента: «повтори пять», а внутри — «поставь», «вверх», «вниз»."),
        "n02a": ("n", "Первый столб."),
        "n02b": ("n", "Второй."),
        "n02c": ("n", "Третий."),
        "n02d": ("n", "Четвёртый."),
        "n02e": ("n", "Пятый."),
        "n02f": ("n", "В счётчике шесть: шесть больше пяти — и цикл закончился."),
        "k02": ("k", "Ровно пять — ни столбом больше!"),
        "t03": ("t", "А этот счётчик считает гостей сам!"),
        "n03": ("n", "Плитка, две защёлки и салютница. Каждый шаг на плитку — один импульс. Первый гость — "
                     "тихо. Второй — тихо. Третий — тихо. А четвёртому — салют!"),
        "k03": ("k", "Я четвёртый — и мне салют!"),
        "n04": ("n", "Запомни. Когда число повторов известно заранее, заводят счётчик. С каждым кругом он "
                     "растёт на единицу, а на последнем числе цикл заканчивается."),
    }
    # Между сценами площадку перестраивает режиссёр — этот кусок вырезан.
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("гости", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Ровно пять столбов"), ("счётчик", "Цикл со счётчиком"), ("лента", "Лента для котика"),
                ("забор", "Котик ставит забор"), ("гости", "Счётчик из защёлок"), ("вывод", "Что запомнить")]
    HOOK = ("четвёртый", -75, 150)       # четвёртый шаг на плитку — и салютница стреляет
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n04", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("известно заранее", "badge:5", "ЧИСЛО ПОВТОРОВ ИЗВЕСТНО", "", 0, (255, 255, 255)),
            ("С каждым кругом", "badge:+1", "КАЖДЫЙ КРУГ — ПЛЮС ОДИН", "", 0, (255, 255, 255)),
            ("на последнем", "badge:!", "ПОСЛЕДНЕЕ ЧИСЛО — СТОП", "", 0, (255, 216, 110))]}),
    ]

    PACK = {
        "hook_text": ["КАЖДОМУ ЧЕТВЁРТОМУ —", "САЛЮТ!"],
        # В широком кадре табло стоит под подписью в одну строку; в вертикальном табло стоит у верха кадра,
        # и подпись в две строки опущена под него.
        "hook_text_wide": ["КАЖДОМУ ЧЕТВЁРТОМУ — САЛЮТ!"],
        "hook_text_y": 0.03,
        "hook_text_y_portrait": 0.3,
        "hook_say": "Счётчик сказал: четыре. Салют!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "РОВНО ПЯТЬ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как повторить действие ровно столько раз, сколько нужно. Ставь лайк "
                     "и подписывайся на канал Кирборг — впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью: A — пять столбов (схема к этому мигу убрана, кадр широкий — столбы стоят между наклейками
        # котиков); B — салют четвёртому гостю: вверху табло и вспышка, заголовок — под ними.
        "thumbs": {"a": ["РОВНО ПЯТЬ —", "НИ СТОЛБОМ БОЛЬШЕ!"], "b": ["КАЖДОМУ ЧЕТВЁРТОМУ —", "САЛЮТ!"],
                   "shorts": ["РОВНО ПЯТЬ —", "НИ СТОЛБОМ БОЛЬШЕ!"],
                   "sticker": "СЧЁТЧИК", "sticker_a": (0.5, 0.45), "sticker_b": (0.5, 0.63),
                   "sticker_shorts": (0.5, 0.62), "lines_y_a": 0.06, "lines_y_b": 0.34, "lines_y_shorts": 0.3},
        "thumb_a_at": ("пять", -0.3), "thumb_a_crop": (704, 455, 1.36),
        "thumb_b_at": ("четвёртый", 1.0), "thumb_b_crop": (671, 420, 1.2),
        "yt_title": "Как повторить ровно пять раз? Цикл со счётчиком | Мур-Глитч",
        "yt_alt": ["Ровно пять — ни столбом больше! Что такое цикл со счётчиком",
                   "Каждому четвёртому — салют: счётчик из защёлок"],
        "yt_about": [
            "Как сделать что-то ровно пять раз и не сбиться? Завести счётчик: с каждым кругом он растёт "
            "на единицу, а на последнем числе цикл заканчивается. Заводной котик в игре «Мур-Глитч» ставит "
            "забор из пяти столбов по ленте «повтори 5». А потом котики собирают счётчик из настоящих "
            "деталей: плитка, две защёлки и салютница считают гостей сами — салют взлетает каждому четвёртому.",
            "Котик в ролике настоящий: ленту «повтори 5 — поставь, вверх, вниз» Тим набирает в окне пульта, "
            "и котик сам ставит столбы из брёвен в сундуке. Плитка, защёлки и салютница тоже настоящие: что "
            "включено, мы читаем из игры. Между сценами площадку перестроили. Блок-схему, табло и подписи мы "
            "нарисовали, а числа на них — из игры.",
        ],
        "yt_remember": ["число повторов известно заранее — нужен цикл со счётчиком;",
                        "с каждым кругом счётчик растёт на единицу;",
                        "на последнем числе цикл заканчивается;",
                        "считать умеет и схема: защёлка делит импульсы пополам."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "цикл со счётчиком", "цикл",
                    "счётчик", "цикл с параметром", "алгоритм", "блок-схема", "заводной котик",
                    "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: сделай ровно семь приседаний, считая вслух. Что в этом цикле счётчик, "
                   "а что — действие? А в игре собери пульт, положи в сундук у пульта брёвна и набери "
                   "«повтори 5 — поставь, вверх, вниз».",
        "yt_shorts": "Каждому четвёртому — салют! Цикл со счётчиком",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        import robotics_episodes as ROB
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        START, PULT, CHEST, posts = cls.START, cls.PULT, cls.CHEST, list(cls.POSTS)
        log, air = T["LOG"], T["AIR"]
        sky = "#8CEBFF"
        scene = {"i": 1, "said": ""}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Счёт в облачке Тима (без голоса). Пустой текст убирает облачко. Тот же текст заново не ставится:
            облачко проявляется по буквам и начиналось бы сначала."""
            if text == scene["said"]:
                return {}
            scene["said"] = text
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        # Блок-схема цикла со счётчиком. В широком кадре главная линия идёт слева направо, тело цикла стоит
        # под ней; в вертикальном — столбиком, обратная стрелка обходит блоки слева.
        if portrait:
            places = {"start": [0, 0], "q": [0, 1.6], "end": [3.7, 1.6], "put": [0, 3.5], "inc": [0, 5.0]}
            back = {"from": "inc", "to": "q", "out": "left", "in": "left", "via": [[-2.9, 5.0], [-2.9, 1.6]]}
        else:
            places = {"start": [-6.6, 0], "q": [0, 0], "end": [4.4, 0], "put": [0, 2.1], "inc": [-4.3, 2.1]}
            back = {"from": "inc", "to": "q", "out": "top", "in": "left", "via": [[-4.3, 0]]}
        texts = {"start": ("op", "i := 1"), "q": ("if", "i <= 5?"), "end": ("end", "конец"),
                 "put": ("op", "поставь столб"), "inc": ("op", "i := i + 1")}
        shapes = {name: {"id": name, "kind": kind, "text": text, "at": places[name]}
                  for name, (kind, text) in texts.items()}
        arrows = [["start", "q"], ["q", "end", "нет"], ["q", "put", "да"], ["put", "inc"], back]

        def ends(arrow):
            return (arrow["from"], arrow["to"]) if isinstance(arrow, dict) else (arrow[0], arrow[1])

        def chart(names, **more):
            """Схема из блоков names: она растёт вслед за словами."""
            links = [arrow for arrow in arrows if all(name in names for name in ends(arrow))]
            entry = {"id": "f", "at": list(spot["flow"]), "nodes": [shapes[name] for name in names], "links": links}
            return {"flow": [dict(entry, **more)]}

        def stroll(path, speed=7, rest=0.15):
            return {"flow": [{"id": "f", "walk": path, "speed": speed, "pause": rest}]}

        def counter(**more):
            entry = {"id": "n", "at": list(spot["count"]), "cell": [30, 14], "font": 10, "head": ["i"],
                     "cells": [[str(scene["i"])]], "tone": "screen"}
            return {"board": [dict(entry, **more)]}

        def tape_board():
            """Табло «лента словами»: клетки ленты, рамка — та, что выполняет котик. В широком кадре — столбиком
            слева от схемы (её панель рисуется поверх табло), в вертикальном — строкой под счётчиком."""
            words = cls.TAPE_WORDS
            width = 30 if spot["tape_col"] else 27
            rows = [[word] for word in words] if spot["tape_col"] else [words]
            per_row = 1 if spot["tape_col"] else len(words)
            left = spot["tape"][0] - per_row * width / 32.0
            return {"board": [{"id": "tape", "remove": True},
                              {"id": "tape", "at": [left, spot["tape"][1]], "cell": [width, 12], "title": "лента",
                               "cells": rows, "grow": 0.4}]}

        def tape_mark(cur):
            if cur < 0:
                return {"board": [{"id": "tape", "mark": []}]}
            return {"board": [{"id": "tape", "mark": [[cur, 0] if spot["tape_col"] else [0, cur]]}]}

        def standing(row=None):
            """Сколько столбов стоит и где — по карте тайлов (row — ряд тайлов из пробы того же батча)."""
            if row is None:
                ack = tim.act([{"setup": {"probe": [posts[0], G, posts[-1], G]}, "dur": 0}, {"wait": 0.05}])
                row = ((ack.get("probe") or {}).get("rows") or [[]])[0]
            return [posts[0] + index for index, tile in enumerate(row) if int(tile) == log]

        def logs_in_chest():
            ack = tim.act([{"setup": {"mprobe": [CHEST, G, CHEST, G]}, "dur": 0}, {"wait": 0.05}])
            chest = next((m for m in ack.get("mprobe") or [] if list(m.get("cell") or []) == [CHEST, G]), {})
            return int(((chest.get("items") or {}).get(str(I["LOG"]))) or 0)

        if len(posts) != 5 or cls.GUESTS != 4 or posts != [START + 1 + 2 * k for k in range(5)]:
            raise RuntimeError("числа не те, что в репликах")
        EP.prepare(tim, kir)
        hide_vine(S, tim)
        hide_bush(tim)                              # куст у дома закрыл бы пятый столб
        # Куст у пульта рисуется поверх построек и закрыл бы пульт: в кадре его нет (мир не меняется).
        tim.act([{"setup": {"hide": {"plants": [CHEST - 3, PULT + 1]}}}])
        stands = [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(spot["kir"])]
        tim.act([{"setup": {"teleport": stands, "clear_inv": True}}, {"wait": 0.3},
                 {"setup": {"build": [[PULT, G, "Clockwork", 0], [CHEST, G, "Chest"]]}}, {"wait": 0.3},
                 {"setup": {"stock": [[CHEST, G, I["LOG"], len(posts)]],
                            "machine_set": [[PULT, G, {"slow": True}]]}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.WIDE_AT) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER if portrait else cls.WIDE_AT, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        pult = ROB.Pult(S, tim, (PULT, G), cls.CENTER, portrait)
        pult.near_x, pult.aside_x = spot["tim"], spot["aside"]
        first_state = pult.state()
        row = PD.probe(tim, [posts[0], G, posts[-1] + 1, G])[0]
        S.note("старт: пульт", PULT, "котик", first_state.get("cat"), "смотрит", first_state.get("face"),
               "место забора", sorted(set(int(tile) for tile in row)), "брёвен в сундуке", logs_in_chest())
        if first_state.get("cat") != [START, G] or int(first_state.get("face", 0)) != 1:
            raise RuntimeError(f"котик стоит в {first_state.get('cat')} лицом {first_state.get('face')}")
        if any(int(tile) != air for tile in row) or logs_in_chest() != len(posts):
            raise RuntimeError(f"место забора занято: {row}, или брёвен в сундуке не пять")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Ровно пять столбов: как не сбиться со счёта?
        S.say(tim, "t01", pause=0.3)
        S.say(tim, "k01", pause=0.3)

        # 2. Счётчик: схема цикла растёт вслед за словами.
        marked("счётчик")
        key = "n01"
        one_at = max(1.3, at_phrase(S, key, "Сначала", -0.1))
        while_at = max(one_at + 1.5, at_phrase(S, key, "Пока счётчик", -0.1))
        put_at = max(while_at + 1.5, at_phrase(S, key, "ставим столб", -0.2))
        plus_at = max(put_at + 1.0, at_phrase(S, key, "прибавляем", -0.2))
        speak(key, [(0.3, lambda: act(counter(grow=0.3))),
                    (one_at, lambda: act(chart(["start"], active="start", grow=0.3))),
                    (while_at, lambda: act(chart(["start", "q", "end"], active="q"))),
                    (put_at, lambda: act(chart(["start", "q", "end", "put"], active="put"))),
                    (plus_at, lambda: act(chart(["start", "q", "end", "put", "inc"], active="inc")))], pause=0.3)

        # 3. Лента: Тим набирает её в окне пульта, как игрок; «повтори» встаёт вместе с «конец», число кругов —
        # щелчками по его клетке (2 → 3 → 4 → 5). Что встало на ленту, сверяется с игрой.
        marked("лента")
        pult.window(True, squeeze=True)

        def five():
            for _press in range(3):
                pult.press("slot:0", 0.25)

        key = "t02"
        speak(key, [(at_phrase(S, key, "«повтори", -0.15), lambda: pult.press("cmd:8", 0.2)),
                    (at_phrase(S, key, "пять", -0.1), five),
                    (at_phrase(S, key, "«поставь»", -0.15), lambda: pult.press("cmd:14", 0.2)),
                    (at_phrase(S, key, "«вверх»", -0.15), lambda: pult.press("cmd:4", 0.2)),
                    (at_phrase(S, key, "«вниз»", -0.15), lambda: pult.press("cmd:5", 0.2))], pause=0.2)
        typed = pult.state()
        S.note("лента в окне", typed.get("tape"), "числа повторов", typed.get("reps"))
        if list(typed.get("reps") or []) != [5] or str(typed.get("tape", "")).count(",") != 4:
            S.note("ленту поставил режиссёр")
            tim.act([{"setup": {"machine_set": [[PULT, G, {"tape": cls.TAPE}]]}, "dur": 0}, {"wait": 0.2}])
        pult.window(False)
        tim.act([{"goto": [spot["aside"], G], "max": 3}, {"face": 1}, {"setup": tape_board(), "dur": 0}])

        # 4. Забор: пульт — «пуск», котик ставит столбы сам. Пока он идёт, режиссёр читает пульт и ряд столбов
        # раз в 0,1 с: рамка на ленте и огонёк схемы идут за клеткой, которую выполняет котик; встал новый
        # столб — рассказчица называет его; на «вниз» круг кончается — счётчик растёт. Кончилась лента —
        # проверка отвечает «нет».
        pult.window(True)
        pult.press("run", 0.2)
        pult.window(False)
        marked("забор")
        tim.act([{"goto": [spot["aside"], G], "max": 3}, {"face": 1}])
        count_words = ["n02a", "n02b", "n02c", "n02d", "n02e"]
        shown_cur, went, built, said = None, False, [], 0
        for _turn in range(600):
            ack = tim.act([{"setup": {"mprobe": [PULT, G, PULT, G], "probe": [posts[0], G, posts[-1], G]}, "dur": 0},
                           {"wait": 0.1}])
            now = next((m for m in ack.get("mprobe") or [] if m.get("kind") == "Clockwork"), {})
            cur = int(now.get("cur", -1))
            row = ((ack.get("probe") or {}).get("rows") or [[]])[0]
            built = standing(row)
            setup = {}
            if cur != shown_cur and 0 <= cur < len(cls.TAPE_WORDS):
                setup.update(tape_mark(cur))
                if cur == 1:                         # «поставь»: проверка ответила «да» — огонёк в тело цикла
                    setup.update(stroll(["inc", "q", "put"] if went else ["start", "q", "put"], speed=9, rest=0.1))
                    setup.update(calc(f"{scene['i']} не больше 5 — да"))
                    went = True
                elif cur == 3:                       # «вниз»: круг кончается — счётчик плюс один
                    scene["i"] += 1
                    setup.update(stroll(["put", "inc"], speed=9, rest=0.1))
                    setup.update({"board": [{"id": "n", "set": [[0, 0, str(scene["i"])]]}]})
                shown_cur = cur
            if setup:
                act(setup)
            if len(built) > said and said < len(count_words):
                S.say(tim, count_words[said], pause=0.0, block=False)
                said += 1
            if int(now.get("state", 0)) != 1 and _turn > 4:
                break
        act(dict(tape_mark(-1), **stroll(["inc", "q", "end"]), **calc(f"{scene['i']} больше 5 — стоп!")))
        ROB.after(S, tim, count_words[said - 1], extra=0.2)
        # Итог в облачке Тима: встаёт под «и цикл закончился» и уходит с концом реплики — оба шага идут через
        # say, и режиссёр знает, когда облачка в кадре уже нет (кадр превью).
        S.say(tim, "n02f", pause=0.2, mid=[(max(0.4, at_phrase(S, "n02f", "и цикл закончился", -0.3)),
                                             calc(f"цикл закончился: столбов — {len(standing())}"), 0),
                                            (max(0.8, S.dur["n02f"] - 0.05), calc(""), 0)])
        final = pult.state()
        fence = standing()
        S.note("забор: столбы в клетках", fence, "счётчик", scene["i"], "котик", final.get("cat"),
               "состояние", final.get("state"), "отказ", final.get("why"), "брёвен в сундуке", logs_in_chest())
        if fence != posts or scene["i"] != 6 or int(final.get("state", 0)) != 2 or logs_in_chest() != 0:
            raise RuntimeError(f"забор: столбы {fence}, счётчик {scene['i']}, пульт {final}")
        # Для кадра превью схема, счётчик и лента убраны: в кадре остаётся забор.
        tim.act([{"setup": dict(calc(""), flow=[{"id": "f", "remove": True}],
                                board=[{"id": "n", "remove": True}, {"id": "tape", "remove": True}]),
                  "dur": 0}, {"wait": 0.9}])
        marked("пять")                             # за треть секунды до метки — кадр превью: облачков нет
        S.say(tim, "k02", pause=0.5)

        # Перестройка (вырезано): вместо забора — огонёк, плитка, две защёлки и салютница. Защёлки режиссёр
        # включает заранее: с такого положения салют взлетает на четвёртый шаг на плитку.
        marked("перестройка")
        ring = cls.RING
        ember, plate, first, second, launcher = [(ring[name], G) for name in
                                                 ("ember", "plate", "first", "second", "launcher")]
        rest = ring["rest"]
        parts = [first, second, launcher]
        tim.act([{"setup": dict(calc(""), set=[[x, G, air] for x in posts]), "dur": 0}, {"wait": 0.2},
                 {"setup": {"unbuild": [[cls.PULT, G], [cls.CHEST, G]]}}, {"wait": 0.2},
                 {"setup": {"teleport": [[TIM] + PD.stand(spot["tim"]), [KIR] + PD.stand(rest)], "clear_inv": True}},
                 {"wait": 0.2},
                 {"setup": {"build": [[ember[0], G, "Ember", 0, GREEN], [plate[0], G, "Plate"],
                                      [first[0], G, "Latch"], [second[0], G, "Latch"],
                                      [launcher[0], G, "Launcher"]]}},
                 {"setup": {"machine_set": [[ember[0], G, {"coal": 8}]]}}, {"wait": 0.6},
                 # Включена первая защёлка — её луч сам щёлкает вторую, и салютница стреляет ещё за кадром.
                 {"setup": {"machine_set": [[first[0], G, {"on": True, "color": GREEN, "out_dir": 0}]]}},
                 {"wait": 1.5}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        rect = [plate[0], G, launcher[0], G]

        def state(wait=0.05):
            """Что сейчас в игре: нажата ли плитка, включены ли защёлки, горит ли луч в салютнице."""
            ack = tim.act([{"setup": {"mprobe": rect}, "dur": 0}, {"wait": wait}])
            return {"plate": lit(ack, plate), "first": bool(probed(ack, first, "on")),
                    "second": bool(probed(ack, second, "on")), "fire": bool(probed(ack, launcher, "lit")),
                    "frame": ack["end_frame"]}

        def bits(now):
            return [now["first"], now["second"], now["fire"]]

        found = EP.machines(tim, rect)
        kinds = [(found.get(cell) or {}).get("kind") for cell in [plate] + parts]
        ready = state()
        S.note("счётчик гостей: постройки", kinds, "защёлки и салютница", bits(ready), "плитка", ready["plate"])
        if kinds != ["Plate", "Latch", "Latch", "Launcher"] or bits(ready) != [True, True, True] or ready["plate"]:
            raise RuntimeError(f"счётчик гостей собран не так: {kinds}, {ready}")
        names = [{"at": [plate[0] + 0.5, 42.75], "text": "плитка", "color": sky},
                 {"at": [launcher[0] + 0.5, 42.75], "text": "салют", "color": "#FFD86E"}]
        tally = {"board": [{"id": "g", "at": list(spot["guests"]), "cell": [30, 14], "font": 10, "title": "гость №",
                            "cells": [["", "", "", ""]], "tone": "screen"}]}
        act({"tags": names})
        ack = tim.act([{"wait": 0.8}])
        S.mark(tim, "гости", ack)

        # 4. Счётчик из защёлок: каждый шаг на плитку — импульс; четвёртому гостю — салют.
        S.say(tim, "t03", pause=0.3)
        key = "n03"
        seen = []

        def guest(number):
            """Гость number: Кир встаёт на плитку и сходит с неё — одним батчем, под счёт рассказчицы. Что
            стало с защёлками и салютницей, читается из игры тем же батчем, каким номер гостя ложится в табло."""
            kir.soft([{"goto": [plate[0], G], "max": 3}, {"wait": 0.4}, {"goto": [rest, G], "max": 3},
                      {"face": -1}])
            shown = {"board": [{"id": "g", "set": [[0, number - 1, str(number)]], "col": number - 1}]}
            ack = tim.act([{"setup": dict(shown, mprobe=rect), "dur": 0}, {"wait": 0.05}])
            seen.append([bool(probed(ack, first, "on")), bool(probed(ack, second, "on")),
                         bool(probed(ack, launcher, "lit"))])

        def last():
            marked("четвёртый")
            guest(4)

        speak(key, [(0.3, lambda: act(tally)),
                    (at_phrase(S, key, "Первый гость", -0.3), lambda: guest(1)),
                    (at_phrase(S, key, "Второй", -0.3), lambda: guest(2)),
                    (at_phrase(S, key, "Третий", -0.3), lambda: guest(3)),
                    (at_phrase(S, key, "А четвёртому", -0.3), last)], pause=0.4)
        S.note("гости: защёлки и салютница после каждого", seen)
        want = [[False, True, True], [True, False, False], [False, False, False], [True, True, True]]
        if seen != want:
            raise RuntimeError(f"счётчик гостей: {seen}, а нужно {want}")
        S.say(tim, "k03", pause=0.4)

        # 5. Вывод.
        marked("вывод")
        S.say(tim, "n04", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i35"] = I35


# ------------------------------------------------------------------ I34. ЦИКЛ «ДО»
class I34:
    """Когда пора остановиться: цикл «до» — сначала действие, потом проверка. Первая сцена — настоящая
    рыбалка. У берега пруда стоит удочка; Кир закидывает её клавишей E, как игрок, и тянет той же клавишей.
    В первый раз он дёргает слишком рано — леска смотана, рыбки нет; дальше ждёт, пока клюнет, и тянет
    вовремя. Клюёт ли, смотана ли леска и сколько рыб в пруду, режиссёр читает из игры (mprobe удочки);
    поймана ли рыбка, решает число рыб в пруду — по нему огонёк шага идёт из ромба «поймал?» назад
    к действию или к концу. Сколько забросов понадобится, заранее не знает никто: поклёвка в игре случайна.
    Вторая сцена — тот же цикл в коридоре со стеной сразу: действие стоит до проверки, и Кир упирается
    в стену — цикл «пока» сюда подошёл бы лучше. Пруд и коридор готовит режиссёр (рыб в пруд выпускает он),
    между сценами перестройка вырезана. Рисунок съёмки — блок-схема и облачко Тима."""

    SERIES = "informatics"
    TITLE = ("Когда пора остановиться?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("ЛОВИ, ПОКА", "НЕ КЛЮНЕТ!")
    CENTER = 365.5
    CAM_Y = 37.5                         # кадр на треть клетки выше обычного: над схемой — место подписи крючка
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    KIR_X, ROD, TIM_X = 361, 362, 369    # Кир у удочки на левом берегу, Тим — на правом
    POND = (363, 368, 4)                 # пруд: столбцы с первого по последний и глубина; 24 клетки воды
    FISH = 12                            # столько рыб выпущено в пруд: больше он не держит
    WALL = 365                           # вторая сцена: стена сразу справа от Кира
    # flow — блок действия схемы (в вертикальном кадре — овал «начало»): в широком кадре блоки стоят в ряд,
    # в вертикальном — столбиком.
    WIDE = {"flow": (362.2, 34.4)}
    TALL = {"flow": (365.5, 27.0)}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "k01": ("k", "Тим, как поймать рыбку?"),
        "t01": ("t", "Закинь удочку, потяни — и проверь!"),
        "n01": ("n", "Это цикл «до». Сначала действие, потом проверка: закинь удочку и тяни. Поймал? "
                     "Если нет — закидывай снова."),
        "k02": ("k", "Ой, рано дёрнул!"),
        "n02": ("n", "Проверка отвечает «нет» — и цикл возвращается к действию. Теперь Кир ждёт, "
                     "пока поплавок нырнёт."),
        "k03": ("k", "Поймал!"),
        "n03": ("n", "Проверка отвечает «да» — цикл закончился. Сколько раз закидывать, заранее неизвестно. "
                     "Но хотя бы раз — обязательно: не закинешь удочку — не поймаешь."),
        "t02": ("t", "А в коридоре такой цикл подведёт!"),
        "n04": ("n", "Стена стоит сразу. Но цикл «до» сначала шагает — и только потом проверяет."),
        "k04": ("k", "Ой! Стена!"),
        "n05": ("n", "Запомни. В цикле «до» проверка стоит после действия, поэтому действие выполняется "
                     "хотя бы один раз. А в цикле «пока» проверка стоит перед действием."),
    }
    # Между сценами площадку перестраивает режиссёр — этот кусок вырезан.
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("коридор", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Как поймать рыбку?"), ("цикл", "Сначала действие, потом проверка"),
                ("рано", "Не поймал — снова"), ("клюёт", "Поймал!"), ("коридор", "Цикл «до» в коридоре"),
                ("вывод", "Что запомнить")]
    HOOK = ("клюёт", -45, 150)           # поплавок ныряет — Кир тянет, и рыбка вылетает из воды
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n05", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("проверка стоит после", "badge:<>", "ПРОВЕРКА — ПОСЛЕ ДЕЙСТВИЯ", "", 0, (255, 255, 255)),
            ("хотя бы", "badge:1", "ХОТЯ БЫ ОДИН РАЗ", "", 0, (255, 255, 255)),
            ("А в цикле", "badge:?", "В «ПОКА» ПРОВЕРКА — ДО", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ЛОВИ, ПОКА", "НЕ КЛЮНЕТ!"],
        # В широком кадре схема стоит под подписью в одну строку; в вертикальном схема занимает верх кадра,
        # и подпись в две строки опущена под неё.
        "hook_text_wide": ["ЛОВИ, ПОКА НЕ КЛЮНЕТ!"],
        "hook_text_y": 0.03,
        "hook_text_y_portrait": 0.4,
        "hook_say": "Сначала закинь — потом проверяй!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "СНАЧАЛА ДЕЛАЙ — ПОТОМ ПРОВЕРЯЙ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как работает цикл «до». Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью — пруд и удочка крупно, ниже схемы: A — клюёт, B — леска закинута.
        "thumbs": {"a": ["ЛОВИ, ПОКА", "НЕ КЛЮНЕТ!"], "b": ["СНАЧАЛА ЗАКИНЬ —", "ПОТОМ ПРОВЕРЯЙ!"],
                   "sticker": "ЦИКЛ «ДО»", "sticker_a": (0.5, 0.45), "sticker_b": (0.5, 0.33),
                   "sticker_shorts": (0.5, 0.66), "lines_y_a": 0.06, "lines_y_b": 0.06, "lines_y_shorts": 0.5},
        "thumb_a_at": ("клюёт", 0.25), "thumb_a_crop": (614, 540, 2.0),
        "thumb_b_at": ("рано", 0.3), "thumb_b_crop": (614, 540, 2.0),
        "yt_title": "Когда пора остановиться? Цикл «до» | Мур-Глитч",
        "yt_alt": ["Лови, пока не клюнет! Как работает цикл «до»",
                   "Сначала закинь — потом проверяй: цикл с проверкой в конце"],
        "yt_about": [
            "Сколько раз закидывать удочку, чтобы поймать рыбку? Заранее не знает никто — но хотя бы один раз "
            "закинуть придётся. Это цикл «до»: сначала действие, потом проверка. Котики в игре «Мур-Глитч» "
            "рыбачат по-настоящему: Кир закидывает удочку и тянет, а поймал или нет — решает проверка. "
            "А потом тот же цикл попадает в коридор со стеной — и становится ясно, чем он отличается "
            "от цикла «пока».",
            "Рыбалка в ролике настоящая: Кир закидывает и тянет сам, как игрок, а клюёт ли и сколько рыб "
            "в пруду, мы читаем из игры. Пруд выкопали и заселили для съёмки, между сценами площадку "
            "перестроили. Блок-схему и подписи мы нарисовали.",
        ],
        "yt_remember": ["в цикле «до» сначала действие, потом проверка;",
                        "действие выполняется хотя бы один раз;",
                        "сколько будет повторов, заранее неизвестно;",
                        "в цикле «пока» проверка стоит перед действием."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "цикл до", "цикл",
                    "цикл с постусловием", "алгоритм", "блок-схема", "рыбалка", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: бросай кубик, пока не выпадет шестёрка. Сколько бросков вышло? Можно ли "
                   "узнать это заранее? А обойтись совсем без бросков?",
        "yt_shorts": "Лови, пока не клюнет! Цикл «до»",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        KIR_X, ROD, TIM_X = cls.KIR_X, cls.ROD, cls.TIM_X
        left, right, depth = cls.POND
        water, stone, air = T["WATER"], T["STONE"], T["AIR"]
        pit = [left, G + 1, right, G + depth]
        scene = {"casts": 0, "caught": False, "fish": 0, "frame": 0}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Заметка в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        # Блок-схема цикла «до»: действие стоит перед ромбом, стрелка «нет» возвращается к действию.
        # В широком кадре блоки стоят в ряд, в вертикальном — столбиком.
        if portrait:
            places = {"start": [0, 0], "do": [0, 1.5], "q": [0, 3.3], "end": [0, 5.2]}
            back = {"from": "q", "to": "do", "text": "нет", "out": "left", "in": "left",
                    "via": [[-2.9, 3.3], [-2.9, 1.5]]}
        else:
            places = {"start": [-4.4, 0], "do": [0, 0], "q": [4.8, 0], "end": [9.2, 0]}
            back = {"from": "q", "to": "do", "text": "нет", "out": "bottom", "in": "bottom",
                    "via": [[4.8, 1.6], [0, 1.6]]}
        arrows = [["start", "do"], ["do", "q"], ["q", "end", "да"], back]

        def ends(arrow):
            return (arrow["from"], arrow["to"]) if isinstance(arrow, dict) else (arrow[0], arrow[1])

        def chart(names, action, asked, loop=True, **more):
            """Схема из блоков names; action и asked — что написано в действии и в ромбе. loop — нарисована
            ли стрелка «нет»."""
            texts = {"start": ("start", "начало"), "do": ("op", action), "q": ("if", asked), "end": ("end", "конец")}
            nodes = [{"id": name, "kind": texts[name][0], "text": texts[name][1], "at": places[name]} for name in names]
            links = [arrow for arrow in arrows if all(name in names for name in ends(arrow))
                     and (loop or arrow is not back)]
            entry = {"id": "f", "at": list(spot["flow"]), "nodes": nodes, "links": links}
            return {"flow": [dict(entry, **more)]}

        def fishing(names, **more):
            return chart(names, "закинь и тяни", "поймал?", **more)

        def stroll(path, speed=6, rest=0.2):
            return {"flow": [{"id": "f", "walk": path, "speed": speed, "pause": rest}]}

        def rod(wait=0.05):
            """Удочка по игре: заброс (0 — леска смотана, 1 — поплавок на воде, 2 — клюёт) и рыб в пруду."""
            ack = tim.act([{"setup": {"mprobe": [ROD, G, ROD, G]}, "dur": 0}, {"wait": wait}])
            return {"cast": int(probed(ack, (ROD, G), "cast") or 0), "fish": int(probed(ack, (ROD, G), "fish_n") or 0),
                    "cap": int(probed(ack, (ROD, G), "fish_cap") or 0), "frame": ack["end_frame"]}

        def wait_cast(want, limit):
            """Ждём, пока заброс станет want; возвращает состояние удочки. limit — запас в секундах кадров:
            на репетиции кадры идут быстрее игрового времени."""
            now = rod(0.1)
            first = now["frame"]
            while now["cast"] != want and (now["frame"] - first) / 30.0 < limit:
                now = rod(0.1)
            return now

        def press():
            """Кир нажимает E у удочки: закинуть, а когда она закинута — тянуть."""
            kir.soft([{"use": [ROD, G], "key": 69}])

        def throw():
            """Действие цикла, первая половина: Кир закидывает удочку."""
            before = rod()
            if before["cast"] != 0:
                raise RuntimeError(f"удочка уже закинута: {before}")
            scene.update(casts=scene["casts"] + 1, fish=before["fish"])
            press()
            now = wait_cast(1, 6.0)
            if now["cast"] != 1:
                raise RuntimeError(f"заброс {scene['casts']}: удочка не закинута, {now}")

        def reel(patient):
            """Вторая половина: Кир тянет. patient — ждёт ли он, пока клюнет; нетерпеливый дёргает через
            секунду, и леска возвращается пустой. Поймана ли рыбка, решает число рыб в пруду."""
            if patient:
                bite = wait_cast(2, 60.0)
                if bite["cast"] != 2:
                    raise RuntimeError(f"заброс {scene['casts']}: не клюнуло, {bite}")
                # Поклёвка длится две с половиной секунды: метка и пауза — одним батчем, иначе Кир опоздает.
                # Облачко «ждём» уходит в тот же миг: ждать больше нечего, а кадр превью остаётся чистым.
                S.mark(tim, "клюёт", tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.4}]))
            else:
                # Клюёт не раньше чем через две с лишним секунды после заброса: Кир дёргает раньше.
                S.mark(tim, "рано", tim.act([{"wait": 0.6}]))
            press()
            after = wait_cast(0, 8.0)
            scene.update(caught=after["fish"] == scene["fish"] - 1, frame=after["frame"])
            S.note("заброс", scene["casts"], "ждал поклёвки", patient, "рыб в пруду было", scene["fish"],
                   "стало", after["fish"], "поймал", scene["caught"])
            if after["cast"] != 0 or after["fish"] not in (scene["fish"], scene["fish"] - 1):
                raise RuntimeError(f"заброс {scene['casts']}: удочка {after}")
            return scene["caught"]

        def cast(patient):
            """Один круг цикла целиком: закинул и потянул. Возвращает, поймана ли рыбка."""
            throw()
            return reel(patient)

        EP.prepare(tim, kir)
        kir.act([{"goto": [KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        ground = PD.probe(tim, pit)                 # что лежало на месте пруда: вернётся перед второй сценой
        stands = [[TIM] + PD.stand(TIM_X), [KIR] + PD.stand(KIR_X)]
        tim.act([{"setup": {"teleport": stands, "clear_inv": True}}, {"wait": 0.3},
                 {"setup": {"fill": pit + [water], "relief": [[left, right, G + depth + 1]]}}, {"wait": 0.3},
                 {"setup": {"build": [[ROD, G, "Rod"]]}}, {"wait": 0.3}])
        ack = tim.act([{"setup": {"pond": [[left, G + 1, cls.FISH]]}}, {"wait": 2.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        pond = ((ack.get("probe") or {}).get("pond") or [[]])[0]
        ready = rod()
        S.note("старт: пруд (рыб, предел, клеток воды)", pond, "удочка", {k: ready[k] for k in ("cast", "fish", "cap")})
        if pond != [cls.FISH, cls.FISH, (right - left + 1) * depth] or (ready["cast"], ready["fish"]) != (0, cls.FISH):
            raise RuntimeError(f"пруд {pond}, удочка {ready}")
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Как поймать рыбку: закинь, потяни — и проверь.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.3)

        # 2. Цикл «до»: сначала действие, потом проверка. Схема растёт вслед за словами.
        marked("цикл")
        key = "n01"
        whole = ["start", "do", "q", "end"]
        do_at = max(1.5, at_phrase(S, key, "Сначала действие", -0.1))
        ask_at = max(do_at + 1.2, at_phrase(S, key, "потом проверка", -0.1))
        throw_at = max(ask_at + 1.2, at_phrase(S, key, "закинь удочку", -0.1))
        got_at = max(throw_at + 1.2, at_phrase(S, key, "Поймал?", -0.1))
        no_at = max(got_at + 1.2, at_phrase(S, key, "Если нет", -0.1))
        # Под длинной репликой кадр не стоит: на каждой фразе меняется подсвеченный блок и облачко Тима.
        speak(key, [(0.3, lambda: act(fishing(["start"], active="start", grow=0.3))),
                    (do_at, lambda: act(fishing(["start", "do"], active="do"))),
                    (ask_at, lambda: act(fishing(whole, loop=False, active="q"))),
                    (throw_at, lambda: act(dict(fishing(whole, loop=False, active="do"),
                                                **calc("действие: закинь и тяни")))),
                    (got_at, lambda: act(dict(fishing(whole, loop=False, active="q"),
                                              **calc("проверка: поймал?")))),
                    (no_at, lambda: act(dict(fishing(whole, active="do"), **calc("нет — закидывай снова"))))],
              pause=0.3)

        # 3. Первый заброс: Кир дёргает слишком рано — рыбки нет, проверка отвечает «нет».
        act(dict(stroll(["start", "do"], speed=8, rest=0.1), **calc("")))
        first = cast(False)
        if first:
            raise RuntimeError("рыбка поймана с первого раза, а Кир дёрнул рано")
        act(dict(stroll(["do", "q"]), **calc("поймал? — нет")))
        S.say(tim, "k02", pause=0.3)

        # 4. Цикл возвращается к действию. Кир закидывает снова и ждёт, пока клюнет; не поймал — ещё круг.
        key = "n02"

        def again():
            """Кир закидывает удочку во второй раз — на словах о том, что теперь он ждёт."""
            throw()
            act(calc("ждём: поплавок нырнёт — тяни!"))

        def patient():
            """Кир ждёт поклёвки и тянет; не поймал — ещё круг. Ждать конца реплики нельзя: клюёт через
            две-четыре секунды после заброса, а поклёвка длится две с половиной."""
            caught = reel(True)
            while not caught:
                act(dict(stroll(["do", "q", "do"]), **calc("поймал? — нет, ещё раз")))
                if scene["casts"] >= 5:
                    raise RuntimeError("рыбка не ловится: пять забросов")
                caught = cast(True)
            act(dict(stroll(["do", "q", "end"]), **calc(f"поймал? — да! Забросов: {scene['casts']}")))

        cast_at = at_phrase(S, key, "Теперь Кир", -0.4)
        speak(key, [(0.2, lambda: act(dict(stroll(["q", "do"]), **calc("")))),
                    (at_phrase(S, key, "и цикл возвращается", 0.0), lambda: act(calc("назад — к действию!"))),
                    (cast_at, again), (cast_at + 0.3, patient)], pause=0.0)
        if scene["casts"] != 2 and not S.quick:
            raise RuntimeError(f"забросов {scene['casts']}, а дубль рассчитан на два")
        # «Поймал!» звучит не раньше, чем рыбка вылетит из воды: 0,8 с после рывка.
        since = (tim.act([{"wait": 0.05}])["end_frame"] - scene["frame"]) / 30.0
        if since < 0.8:
            tim.act([{"wait": 0.8 - since}])
        S.say(tim, "k03", pause=0.3)

        # 5. Проверка ответила «да». Сколько кругов будет, заранее неизвестно, но один — обязательно.
        key = "n03"
        once_at = max(3.0, at_phrase(S, key, "Но хотя бы", -0.1))
        speak(key, [(0.3, lambda: act(calc(""))),
                    (at_phrase(S, key, "Сколько раз", -0.1), lambda: act(calc("сколько раз? Заранее не узнать"))),
                    (once_at - 0.35, lambda: act(calc(""))),
                    (once_at, lambda: act(dict(calc("но один раз — обязательно"), flow=[{"id": "f", "active": "do"}]))),
                    (S.dur[key] - 0.2, lambda: act(calc("")))], pause=0.4)

        # Перестройка (вырезано): пруд засыпан, удочки нет; Кир стоит в коридоре, стена — сразу справа от него.
        marked("перестройка")
        wall = cls.WALL
        earth = [[left + column, G + 1 + row, int(tile)] for row, line in enumerate(ground)
                 for column, tile in enumerate(line)]
        # Сначала вода уходит (тайл «воздух» осушает клетку), потом возвращается земля: блок, поставленный
        # прямо в воду, вытеснил бы её наверх — и в коридоре стояли бы лужи.
        tim.act([{"setup": dict(calc(""), flow=[{"id": "f", "remove": True}]), "dur": 0},
                 {"setup": {"unbuild": [[ROD, G]], "fill": pit + [air]}}, {"wait": 0.3},
                 {"setup": {"set": earth + [[wall, y, stone] for y in (G - 1, G)], "relief": [[left, right, G + 1]]}},
                 {"wait": 0.3},
                 {"setup": {"teleport": [[TIM] + PD.stand(TIM_X), [KIR] + PD.stand(wall - 1)]}}, {"wait": 0.4}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": 1}]))
        after = PD.probe(tim, pit)
        if after != ground:
            raise RuntimeError("пруд не засыпан: тайлы не те, что были")

        def where(ack=None):
            status = (ack or {}).get("status") or kir.status()
            return int(status["player"]["pos"][0] // 16)

        def walking(names, **more):
            return chart(names, "шагни вправо", "стена?", **more)

        S.note("коридор: Кир в клетке", where(), "стена в клетке", wall)
        act(walking(["start", "do", "q", "end"], active="start"))
        ack = tim.act([{"wait": 0.8}])
        S.mark(tim, "коридор", ack)

        # 6. Тот же цикл в коридоре: стена стоит сразу, но действие идёт до проверки — и Кир упирается в стену.
        S.say(tim, "t02", pause=0.3)
        key = "n04"

        def bump():
            """Действие до проверки: Кир шагает в стену и остаётся на месте — так показывает игра."""
            act(stroll(["start", "do"], speed=8, rest=0.1))
            # Клавиша «вправо», а не goto: искать обход и запрыгивать на стену Кир не должен.
            at = where(kir.soft([{"keys": {"68": True}, "dur": 0.6}, {"face": 1}, {"wait": 0.1}]))
            S.note("шаг в стену: Кир в клетке", at)
            if at != wall - 1:
                raise RuntimeError(f"Кир прошёл сквозь стену: клетка {at}")
            act(dict(stroll(["do", "q", "end"]), **calc("шаг — в стену!")))

        speak(key, [(at_phrase(S, key, "сначала шагает", -0.2), bump)], pause=0.2)
        S.say(tim, "k04", pause=0.3)

        # 7. Вывод.
        marked("вывод")
        act(calc(""))
        S.say(tim, "n05", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i34"] = I34


# ------------------------------------------------------------------ I21. АВТОМАТ
class I21:
    """Можно ли выиграть не думая: если для задачи есть алгоритм, его можно поручить машине. Первая сцена —
    игра «Последнее яблоко». В сундуке семь яблок, за ход берут одно или два, побеждает тот, кто взял
    последнее. Ходы Кира заданы, Тим считает свой ход по правилу: оставить в сундуке число, которое делится
    на три. Яблоки настоящие: режиссёр перекладывает их из сундука в рюкзак того, кто ходит, а сколько
    осталось, читает из игры. Вторая сцена — автомат из настоящей механики. Две кнопки стоят на двух лучах:
    белый луч коллектора за кнопкой «взял одно» призма делит на цветные, и они включают оба раздатчика
    у сундука; луч огонька за кнопкой «взял два» включает один. Огонёк белым не бывает, поэтому первый луч
    даёт коллектор. Кир берёт яблоки и жмёт кнопку сам, клавишей E; автомат выбрасывает свои
    яблоки из того же сундука, и они летят в рюкзак Тима, который стоит рядом и не смотрит. Сколько выдал
    каждый раздатчик и сколько осталось в сундуке, читается из игры. Между сценами площадку перестраивает
    режиссёр (вырезано). Рисунок съёмки — табло, ярлыки и облачко Тима."""

    SERIES = "informatics"
    TITLE = ("Можно ли выиграть не думая?", "Мур-Глитч · информатика с котиками")
    TITLE_BIG = ("АВТОМАТ", "НЕ ПРОИГРЫВАЕТ!")
    CENTER = 365.5
    CAM_Y = 37.8
    ZOOM = 3.9                           # широкий кадр — 20 клеток; в вертикальном PD.cam держит зум 3
    APPLES = 7                           # первая игра: Тим ходит первым
    KIR_TAKES = (1, 2)                   # ходы Кира в обеих играх
    CHEST, TIM_X, KIR_X = 365, 363, 367  # первая игра: сундук между котиками, до него — клетка
    # Автомат: пульт на подставке (коллектор над огоньком и две кнопки), Кир между пультом и сундуком, над
    # сундуком раздатчик и призма, справа от сундука второй раздатчик, над ним зеркало. Тим стоит за автоматом.
    # Коллектору нужно открытое небо: над столбцами 358–361 висит островок, там он не светит.
    PANEL, BUTTONS, STAND, BOX, OUT, TIM_AWAY = 363, 364, 365, 366, 367, 369
    STOCK = 6                            # вторая игра: Кир ходит первым, и число делится на три
    # board — левый верхний угол клеток табло.
    WIDE = {"game": (361.4, 34.9), "auto": (361.75, 34.9)}
    TALL = {"game": (361.4, 29.0), "auto": (361.75, 29.0)}
    MUSIC = "snow"
    LINES = {      # реплики котиков — не длиннее 70 знаков
        "t01": ("t", "Сыграем в «Последнее яблоко»?"),
        "k01": ("k", "Давай! А как играть?"),
        "n01": ("n", "В сундуке семь яблок. За ход берут одно или два. Кто взял последнее — тот победил."),
        "n02": ("n", "Тим берёт одно — осталось шесть. Кир — одно: осталось пять. Тим — два: осталось три. "
                     "Кир — два: осталось одно. И последнее яблоко забирает Тим!"),
        "k02": ("k", "Как ты это делаешь?!"),
        "n03": ("n", "У Тима есть секрет — алгоритм. После его хода в сундуке остаётся число, которое делится "
                     "на три: шесть, три, ноль. Кир берёт одно — Тим берёт два. Кир берёт два — Тим берёт одно. "
                     "Вместе — всегда три."),
        "t02": ("t", "Тут и думать не надо!"),
        "n04": ("n", "А раз думать не надо, эту работу можно поручить машине."),
        "t03": ("t", "Играй с автоматом. А я отвернусь!"),
        "n05": ("n", "У автомата две кнопки. Кнопка «взял одно» включает оба раздатчика, кнопка «взял два» — "
                     "только один."),
        "n06": ("n", "В сундуке шесть яблок, Кир ходит первым. Берёт одно — автомат выдаёт два. Берёт два — "
                     "и автомат выдаёт последнее яблоко!"),
        "k03": ("k", "Опять последнее яблоко не моё!"),
        "n07": ("n", "Запомни. Если для задачи есть алгоритм, думать уже не нужно: его можно поручить машине. "
                     "Так появляются автоматы."),
    }
    # Между сценами площадку перестраивает режиссёр — этот кусок вырезан.
    CUT = [("старт", 0, "перестройка", 0, {"hold": 2.5}), ("автомат", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Игра «Последнее яблоко»"), ("игра", "Кто возьмёт последнее?"),
                ("секрет", "Секрет Тима"), ("автомат", "Играет автомат"), ("вывод", "Что запомнить")]
    HOOK = ("последнее", -45, 150)       # Кир берёт два, жмёт кнопку — и автомат выбрасывает последнее яблоко
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n07", 0.0, None, {"rows": [      # строки — по словам реплики, длина — по голосу
            ("есть алгоритм", "badge:1", "ЕСТЬ АЛГОРИТМ", "", 0, (255, 255, 255)),
            ("думать уже", "badge:2", "ДУМАТЬ НЕ НУЖНО", "", 0, (255, 255, 255)),
            ("поручить машине", "badge:3", "ЕГО ВЫПОЛНИТ МАШИНА", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["АВТОМАТ", "НЕ ПРОИГРЫВАЕТ!"],
        # В широком кадре табло стоит под подписью в одну строку; в вертикальном табло стоит у верха кадра,
        # и подпись в две строки опущена под него.
        "hook_text_wide": ["АВТОМАТ НЕ ПРОИГРЫВАЕТ!"],
        "hook_text_y": 0.03,
        "hook_text_y_portrait": 0.3,
        "hook_say": "Опять последнее яблоко не моё!",
        "hook_crop": (640, 360, 1.0),
        "hook_crop_portrait": (540, 960, 1.0),
        "thumb_portrait": (540, 960, 1.0),
        "shorts_cats": False,
        "outro_title": "АВТОМАТ НЕ ПРОИГРЫВАЕТ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, откуда берутся автоматы. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые серии о том, как думает компьютер!",
        "cats": ("tim_stand", "kira_stand"),
        # Превью: A — автомат отвечает на ход, яблоки летят; B — игра у сундука.
        "thumbs": {"a": ["АВТОМАТ", "НЕ ПРОИГРЫВАЕТ!"], "b": ["КТО ВОЗЬМЁТ", "ПОСЛЕДНЕЕ?"],
                   "sticker": "АЛГОРИТМ", "sticker_a": (0.36, 0.93), "sticker_b": (0.5, 0.45),
                   "sticker_shorts": (0.5, 0.62), "lines_y_a": 0.06, "lines_y_b": 0.06, "lines_y_shorts": 0.3},
        # Метка «ответ» стоит на батче, в котором режиссёр увидел, что автомат выдал яблоки; сами яблоки
        # летят на долю секунды раньше, в широком и в вертикальном дубле — в разные кадры.
        "thumb_a_at": ("ответ", -0.15), "thumb_a_crop": (621, 463, 1.4),
        "thumb_shorts_at": ("ответ", -0.05),
        "thumb_b_at": ("игра", 3.0), "thumb_b_crop": (640, 470, 1.5),
        "yt_title": "Можно ли выиграть не думая? Алгоритм и автомат | Мур-Глитч",
        "yt_alt": ["Автомат не проигрывает! Как алгоритм превращается в машину",
                   "Игра «Последнее яблоко»: секрет, с которым не проиграть"],
        "yt_about": [
            "В сундуке лежат яблоки. За ход можно взять одно или два, а побеждает тот, кто взял последнее. "
            "Тим выигрывает раз за разом — у него есть секрет: оставлять сопернику число, которое делится "
            "на три. Это алгоритм, и думать с ним уже не нужно. А раз не нужно думать, его можно поручить "
            "машине: котики в игре «Мур-Глитч» собирают автомат из кнопок, призмы и раздатчиков, и он "
            "обыгрывает Кира сам.",
            "Автомат настоящий: Кир жмёт кнопки сам, лучи включают раздатчики, а те выбрасывают яблоки "
            "из сундука. Сколько яблок осталось и сколько выдал автомат, мы читаем из игры. Яблоки котиков "
            "из сундука в рюкзак перекладывали мы, ходы Кира выбраны заранее, между сценами площадку "
            "перестроили. Табло и подписи мы нарисовали.",
        ],
        "yt_remember": ["алгоритм — точный порядок действий, который ведёт к цели;",
                        "с алгоритмом не нужно думать — нужно только выполнять;",
                        "поэтому алгоритм можно поручить машине;",
                        "машина, которая выполняет алгоритм сама, — автомат."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "информатика для детей", "алгоритм", "автомат",
                    "исполнитель", "игра ним", "выигрышная стратегия", "программирование для детей",
                    "как думает компьютер", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #информатикадлядетей #алгоритм",
        "yt_home": "Попробуй дома: положи десять пуговиц и сыграй с кем-нибудь по тем же правилам. Сколько "
                   "пуговиц надо взять первым ходом, чтобы потом всегда оставлять число, которое делится на три?",
        "yt_shorts": "Автомат не проигрывает! Алгоритм и машина",
        "yt_playlist": "Информатика с котиками: алгоритмы",
    }

    @classmethod
    def run(cls, S, tim, kir):
        portrait = tim.portrait_center is not None
        spot = cls.TALL if portrait else cls.WIDE
        CHEST, TIM_X, KIR_X = cls.CHEST, cls.TIM_X, cls.KIR_X
        apple = I["APPLE"]
        log = T["LOG"]
        gold, sky = "#FFD86E", "#8CEBFF"
        under = 43.3                               # нижний край ярлыка под полом
        scene = {"left": 0, "have": {TIM: 0, KIR: 0}, "moves": []}

        def act(setup):
            return tim.act([{"setup": setup, "dur": 0}])

        def calc(text):
            """Счёт в облачке Тима (без голоса). Пустой текст убирает облачко."""
            return {"say": {"who": TIM, "text": text, "t": 6.0} if text else {"who": TIM, "text": " ", "t": 0.03}}

        def think(text, **setup):
            """Новое облачко Тима — после короткой паузы без облачка: смена текста на месте почти не видна."""
            tim.act([{"setup": calc(""), "dur": 0}, {"wait": 0.3}, {"setup": dict(setup, **calc(text)), "dur": 0}])

        def marked(name):
            ack = tim.act([{"wait": 0.05}])
            S.mark(tim, name, ack)

        def speak(key, steps, pause=0.3):
            """Реплика идёт, а режиссёр по кадрам ждёт нужную секунду и выполняет шаги."""
            begin = S.say(tim, key, pause=0.0, block=False)["start_frame"]

            def until(second):
                now = tim.act([{"wait": 0.05}])["end_frame"]
                rest = second - (now - begin) / 30.0
                if rest > 0.03:
                    tim.act([{"wait": rest}])

            last_at = 0.0
            for second, action in steps:
                last_at = max(last_at + 0.25, second)
                until(last_at)
                action()
            until(S.dur[key] + pause)

        def held(ack, cell):
            """Сколько яблок в сундуке cell — из ответа на mprobe."""
            return int((probed(ack, cell, "items") or {}).get(str(apple), 0))

        # ---------------------------------------------------------------- первая игра: Тим против Кира
        def labels():
            """Ярлыки с числом яблок: над сундуком — сколько осталось, под котиками — сколько у каждого."""
            return {"tags": [{"at": [CHEST + 0.5, G], "items": [apple], "count": scene["left"]},
                             {"at": [TIM_X + 0.5, under], "items": [apple], "count": scene["have"][TIM]},
                             {"at": [KIR_X + 0.5, under], "items": [apple], "count": scene["have"][KIR]}]}

        def move(nick, count):
            """Ход: режиссёр перекладывает count яблок из сундука в рюкзак того, кто ходит; сколько осталось,
            читается из игры тем же батчем, и число ложится в табло."""
            index = len(scene["moves"])
            ack = tim.act([{"setup": {"unstock": [[CHEST, G, apple, count]], "give": [[nick, apple, count]]}, "dur": 0},
                           {"wait": 0.05}, {"setup": {"mprobe": [CHEST, G, CHEST, G]}, "dur": 0}, {"wait": 0.05}])
            scene["left"] = held(ack, (CHEST, G))
            scene["have"][nick] += count
            scene["moves"].append((nick, count, scene["left"]))
            flash = {"glow": [{"id": "x", "cells": [[CHEST, G]], "t": 0.5, "to": 0.9, "sec": 0.3, "pulse": True}]}
            act(dict(labels(), board=[{"id": "g", "set": [[0, index, str(scene["left"])]], "col": index}], **flash))

        def tim_move():
            """Ход Тима по его правилу: оставить в сундуке число, которое делится на три."""
            take = scene["left"] % 3
            if take == 0:
                raise RuntimeError(f"в сундуке {scene['left']} яблок — правило Тима хода не даёт")
            move(TIM, take)

        if (cls.APPLES, cls.KIR_TAKES, cls.STOCK) != (7, (1, 2), 6):
            raise RuntimeError("числа не те, что в репликах")
        EP.prepare(tim, kir)
        kir.act([{"goto": [KIR_X, G], "max": 22}, {"wait": 0.3}])
        hide_vine(S, tim)
        hide_bush(tim)
        stands = [[TIM] + PD.stand(TIM_X), [KIR] + PD.stand(KIR_X)]
        tim.act([{"setup": {"teleport": stands, "clear_inv": True}}, {"wait": 0.3},
                 {"setup": {"build": [[CHEST, G, "Chest"]]}}, {"wait": 0.2},
                 {"setup": {"stock": [[CHEST, G, apple, cls.APPLES]]}}, {"wait": 0.4}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, cls.CAM_Y), zoom=cls.ZOOM, smooth=0)
        ack = tim.act([{"setup": {"mprobe": [CHEST, G, CHEST, G]}, "dur": 0}, {"wait": 0.05}])
        scene["left"] = held(ack, (CHEST, G))
        S.note("старт: яблок в сундуке", scene["left"], "у Тима", EP.inv_count(tim, apple),
               "у Кира", EP.inv_count(kir, apple))
        if scene["left"] != cls.APPLES:
            raise RuntimeError(f"в сундуке {scene['left']} яблок, а нужно {cls.APPLES}")
        act(labels())
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)
        tim.act([{"wait": 0.7}])

        # 1. Правила: одно или два яблока за ход, побеждает тот, кто взял последнее.
        S.say(tim, "t01", pause=0.3)
        S.say(tim, "k01", pause=0.3)
        key = "n01"
        speak(key, [(at_phrase(S, key, "За ход", -0.1), lambda: act(calc("за ход — 1 или 2 яблока"))),
                    (at_phrase(S, key, "Кто взял", -0.3), lambda: think("взял последнее — победил!"))], pause=0.3)

        # 2. Игра: ходы Кира заданы, Тим считает свой ход по правилу; остаток после хода — из игры.
        marked("игра")
        key = "n02"
        owners = ["Тим", "Кир", "Тим", "Кир", "Тим"]
        strip = {"board": [{"id": "g", "at": list(spot["game"]), "cell": [26, 14], "font": 10,
                            "title": "осталось в сундуке", "head": owners, "cells": [[""] * len(owners)],
                            "tone": "screen"}]}
        first, second = cls.KIR_TAKES
        speak(key, [(0.1, lambda: (act(dict(strip, **calc(""))), tim_move())),
                    (at_phrase(S, key, "Кир — одно", -0.2), lambda: move(KIR, first)),
                    (at_phrase(S, key, "Тим — два", -0.2), tim_move),
                    (at_phrase(S, key, "Кир — два", -0.2), lambda: move(KIR, second)),
                    (at_phrase(S, key, "И последнее", -0.1), tim_move)], pause=0.3)
        bags = {TIM: EP.inv_count(tim, apple), KIR: EP.inv_count(kir, apple)}
        S.note("игра: ходы (кто, взял, осталось)", scene["moves"], "в рюкзаках", bags)
        if [left for _nick, _count, left in scene["moves"]] != [6, 5, 3, 1, 0] or bags != scene["have"] \
                or scene["moves"][-1][0] != TIM:
            raise RuntimeError(f"игра пошла не по репликам: {scene['moves']}, рюкзаки {bags}")
        tim.act([{"setup": dict(glow=False, board=[{"id": "g", "col": -1}]), "dur": 0}, {"wait": 0.3}])
        S.say(tim, "k02", pause=0.3)

        # 3. Секрет Тима: после его хода остаток делится на три; вместе с ходом Кира уходит три яблока.
        marked("секрет")
        key = "n03"
        mine = [index for index, (nick, _count, _left) in enumerate(scene["moves"]) if nick == TIM]
        yours = [index for index in range(len(scene["moves"])) if index not in mine]
        after_at = max(1.6, at_phrase(S, key, "После его хода", -0.1))
        left_at = max(after_at + 1.6, at_phrase(S, key, "остаётся число", -0.1))
        named_at = max(left_at + 1.6, at_phrase(S, key, "шесть, три, ноль", -0.1))
        # Под длинной репликой кадр не стоит: облачко меняется, ходы Кира в табло гаснут, остатки отмечены.
        steps = [(0.3, lambda: act(calc("секрет Тима — алгоритм!"))),
                 (after_at, lambda: think("смотрим ходы Тима", board=[{"id": "g", "dim": [[0, c] for c in yours]}])),
                 (left_at, lambda: think("что остаётся в сундуке?"))]


        def divisible(order):
            """Ещё один остаток после хода Тима отмечен в табло (отметки ставятся списком целиком)."""
            cloud = calc("делится на три!") if order == 0 else {}
            act(dict(cloud, board=[{"id": "g", "mark": [[0, column] for column in mine[:order + 1]]}]))

        steps += [(named_at + 0.65 * order, lambda order=order: divisible(order)) for order in range(len(mine))]
        pair_at = max(named_at + 0.65 * len(mine) + 0.6, at_phrase(S, key, "Кир берёт одно", -0.2))
        swap_at = max(pair_at + 1.6, at_phrase(S, key, "Кир берёт два", -0.2))
        steps += [(pair_at, lambda: think("Кир — 1, Тим — 2: вместе 3")),
                  (swap_at, lambda: think("Кир — 2, Тим — 1: вместе 3")),
                  (max(swap_at + 1.6, at_phrase(S, key, "Вместе", -0.1)), lambda: think("вместе — всегда три!"))]
        speak(key, steps, pause=0.4)
        if any(scene["moves"][column][2] % 3 for column in mine):
            raise RuntimeError(f"после хода Тима остаток не делится на три: {scene['moves']}")
        act(calc(""))
        S.say(tim, "t02", pause=0.3)
        key = "n04"
        speak(key, [(0.4, lambda: act(calc("думать не надо…"))),
                    (at_phrase(S, key, "эту работу", 0.6), lambda: think("…поручим машине!"))], pause=0.4)

        # Перестройка (вырезано): вместо сундука — автомат. Пульт на подставке: коллектор и огонёк, перед
        # каждым кнопка; сундук с яблоками, над ним раздатчик и призма, справа раздатчик, над ним зеркало.
        # Бревно над призмой гасит её третий луч, который ушёл бы вверх.
        marked("перестройка")
        panel, buttons, stand = cls.PANEL, cls.BUTTONS, cls.STAND
        box, out, away = cls.BOX, cls.OUT, cls.TIM_AWAY
        one, two = (buttons, G - 2), (buttons, G - 1)          # кнопки «взял одно» и «взял два»
        upper, lower = (box, G - 1), (out, G)                  # раздатчики: над сундуком и справа от него
        crate = (box, G)
        logs = [[panel, G, log], [buttons, G, log], [box, G - 3, log], [out, G - 3, log]]
        parts = [[panel, G - 2, "Collector", 0], [buttons, G - 2, "Button"],
                 [panel, G - 1, "Ember", 0, GREEN], [buttons, G - 1, "Button"],
                 [box, G - 2, "Prism", 0], [out, G - 2, "Mirror", 1],
                 [box, G - 1, "Dispenser", 0], [box, G, "Chest"], [out, G, "Dispenser", 0]]
        tim.act([{"setup": dict(calc(""), board=[{"id": "g", "remove": True}], tags=[], glow=False), "dur": 0},
                 {"setup": {"unbuild": [[CHEST, G]], "clear_inv": True}}, {"wait": 0.2},
                 {"setup": {"set": logs, "build": parts}},
                 {"setup": {"machine_set": [[panel, G - 1, {"coal": 8}]]}}, {"wait": 0.6},
                 {"setup": {"stock": [[box, G, apple, cls.STOCK]],
                            "teleport": [[TIM] + PD.stand(away), [KIR] + PD.stand(stand)]}}, {"wait": 0.6}])
        EP.both(lambda: tim.act([{"face": -1}]), lambda: kir.act([{"face": -1}]))
        rect = [panel, G - 2, out, G]

        def state(wait=0.05):
            """Что сейчас в игре: яблок в сундуке, сколько выдал каждый раздатчик, горит ли на них луч."""
            ack = tim.act([{"setup": {"mprobe": rect}, "dur": 0}, {"wait": wait}])
            return {"left": held(ack, crate),
                    "given": [int(probed(ack, cell, "given") or 0) for cell in (upper, lower)],
                    "lit": [bool(probed(ack, cell, "lit")) for cell in (upper, lower)],
                    "waits": [int(probed(ack, cell, "waits") or 0) for cell in (upper, lower)],
                    "on": [bool(probed(ack, cell, "on")) for cell in (one, two)],
                    "sky": probed(ack, (panel, G - 2), "sky_open"),
                    "frame": ack["end_frame"], "ack": ack}

        def waited(ready, limit):
            """Ждём, пока состояние автомата не станет таким, как нужно; limit — запас в секундах кадров."""
            now = state(0.1)
            start = now["frame"]
            while not ready(now) and (now["frame"] - start) / 30.0 < limit:
                now = state(0.1)
            return now

        found = EP.machines(tim, rect)
        cells = (one, two, (box, G - 2), (out, G - 2), upper, crate, lower)
        kinds = [(found.get(cell) or {}).get("kind") for cell in cells]
        ready = state()
        S.note("автомат: постройки", kinds, "в сундуке", ready["left"], "выдано", ready["given"], "лучи", ready["lit"],
               "небо над коллектором", ready["sky"])
        if kinds != ["Button", "Button", "Prism", "Mirror", "Dispenser", "Chest", "Dispenser"] \
                or (ready["left"], ready["given"], ready["lit"]) != (cls.STOCK, [0, 0], [False, False]):
            raise RuntimeError(f"автомат собран не так: {kinds}, {ready}")
        if ready["sky"] is not True:
            # Над столбцами 358–361 висит островок: под ним коллектор не светит, и белого луча нет.
            raise RuntimeError("над коллектором нет неба: он не светит")
        scene.update(left=ready["left"], rounds=[])
        names = [{"at": [panel - 1.0, G - 1.5], "text": "взял 1", "color": sky},
                 {"at": [panel - 1.0, G - 0.5], "text": "взял 2", "color": gold}]

        def marks(extra=()):
            """Подписи кнопок и ярлыки: под сундуком — сколько в нём яблок, под Тимом — сколько выдал автомат."""
            given = sum(scene["given"]) if "given" in scene else 0
            return {"tags": names + [{"at": [box + 0.5, under], "items": [apple], "count": scene["left"]},
                                     {"at": [away + 0.5, under], "items": [apple], "count": given}] + list(extra)}

        act(marks())
        ack = tim.act([{"wait": 0.8}])
        S.mark(tim, "автомат", ack)

        # 4. Играет автомат: Тим отворачивается.
        key = "t03"
        speak(key, [(max(0.5, S.dur[key] - 0.5), lambda: tim.act([{"face": 1}]))], pause=0.3)

        # 5. Как устроен автомат: одна кнопка включает оба раздатчика, другая — один.
        key = "n05"

        def shown(cells, text):
            note = [{"at": [box + 1.0, G - 3.45], "text": text, "color": gold}]
            act(dict(marks(note), glow=[{"id": "x", "cells": [list(cell) for cell in cells], "t": 0.5, "to": 0.9,
                                         "sec": 0.3, "pulse": True}]))

        both_at = at_phrase(S, key, "Кнопка «взял одно»", -0.1)
        single_at = max(both_at + 3.0, at_phrase(S, key, "кнопка «взял два»", -0.1))
        speak(key, [(0.3, lambda: shown([one, two], "две кнопки")),
                    (both_at, lambda: shown([one], "кнопка «взял 1»")),
                    (both_at + 1.5, lambda: shown([one, upper, lower], "оба раздатчика")),
                    (single_at, lambda: shown([two], "кнопка «взял 2»")),
                    (single_at + 1.3, lambda: shown([two, upper], "один раздатчик"))], pause=0.3)
        act(dict(marks(), glow=False))

        # 6. Игра с автоматом: Кир берёт яблоки и жмёт кнопку, автомат отвечает сам.
        key = "n06"
        tally = {"board": [{"id": "a", "at": list(spot["auto"]), "cell": [40, 12], "title": "кто сколько взял",
                            "head": ["Кир", "автомат", "осталось"], "cells": [["", "", ""] for _ in cls.KIR_TAKES],
                            "tone": "screen"}]}

        def turn(index, take, before=None, after=None):
            """Круг игры: Кир берёт take яблок (их перекладывает режиссёр) и жмёт свою кнопку клавишей E;
            автомат отвечает сам. Сколько выдали раздатчики и сколько осталось в сундуке, читается из игры.
            before — метка на батче перед нажатием; after — на батче, в котором автомат выдал яблоки
            (они ещё летят: кадр превью)."""
            button = one if take == 1 else two
            # Импульс кнопки длится две секунды: раздатчик сработает, только когда луч зажжётся заново.
            # Предел — с запасом: на репетиции кадры идут быстрее игрового времени.
            calm = waited(lambda now: not any(now["lit"]), 12.0)
            if any(calm["lit"]):
                raise RuntimeError(f"круг {index + 1}: луч прошлого хода ещё горит, {calm}")
            kir.soft([{"face": 1}])
            ack = tim.act([{"setup": {"unstock": [[box, G, apple, take]], "give": [[KIR, apple, take]]}, "dur": 0},
                           {"wait": 0.05}, {"setup": {"mprobe": rect}, "dur": 0}, {"wait": 0.05}])
            scene["left"] = held(ack, crate)
            act(dict(marks(), glow=False, board=[{"id": "a", "set": [[index, 0, str(take)]], "row": index}]))
            ack = tim.act([{"wait": 0.05}])
            if before:
                S.mark(tim, before, ack)
            pressed_at = ack["end_frame"]
            kir.soft([{"face": -1}, {"use": list(button), "key": 69}])
            want = sum(calm["given"]) + 3 - take
            done = waited(lambda now: sum(now["given"]) >= want, 6.0)
            S.note("круг", index + 1, "кнопки", done["on"], "лучи на раздатчиках", done["lit"], "выдано", done["given"],
                   "кадров от нажатия", done["frame"] - pressed_at)
            if sum(done["given"]) < want:
                # Нажатие клиента не дошло до игры: кнопку нажимает режиссёр — и это пишется в журнал.
                S.note("кнопку нажал режиссёр", index + 1)
                pressed = [[button[0], button[1], {"hold_left": 2.0, "on": True}]]
                tim.act([{"setup": {"machine_set": pressed}, "dur": 0}])
                done = waited(lambda now: sum(now["given"]) >= want, 4.0)
            if after:
                S.mark(tim, after, done["ack"])
            reply = sum(done["given"]) - sum(calm["given"])
            scene.update(left=done["left"], given=done["given"])
            scene["rounds"].append((take, reply, done["left"], list(done["given"])))
            act(dict(marks(), board=[{"id": "a", "set": [[index, 1, str(reply)], [index, 2, str(done["left"])]],
                                      "row": index}]))
            return done

        def ready_to_play():
            """Кир поворачивается к сундуку: его ход."""
            kir.soft([{"face": 1}])
            shown([crate], "ход Кира")

        speak(key, [(0.2, lambda: act(tally)),
                    (at_phrase(S, key, "Кир ходит первым", -0.2), ready_to_play),
                    (at_phrase(S, key, "Берёт одно", -0.3), lambda: turn(0, first, after="ответ")),
                    (at_phrase(S, key, "Берёт два", -0.3), lambda: turn(1, second, before="последнее"))], pause=0.4)
        tim.act([{"wait": 0.6}])
        bags = {TIM: EP.inv_count(tim, apple), KIR: EP.inv_count(kir, apple)}
        S.note("автомат: круги (Кир взял, автомат выдал, осталось, по раздатчикам)", scene["rounds"],
               "в рюкзаках", bags)
        if [(take, reply, left) for take, reply, left, _given in scene["rounds"]] != [(1, 2, 3), (2, 1, 0)] \
                or bags != {TIM: 3, KIR: 3}:
            raise RuntimeError(f"автомат сыграл не так: {scene['rounds']}, рюкзаки {bags}")
        S.say(tim, "k03", pause=0.4)

        # 7. Вывод.
        marked("вывод")
        S.say(tim, "n07", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["i21"] = I21
