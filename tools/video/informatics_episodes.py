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
    CUT = [("старт", 0, "вопрос", 0, {"hold": 2.5}), ("вопрос", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Может ли машина отличить правду"), ("ночь", "Правда — единица, ложь — ноль"),
                ("плитка", "Вторая фраза: котик на плитке"), ("вопрос", "Вопрос и просьба"),
                ("проверка", "Проверь себя"), ("вывод", "Что запомнить")]
    HOOK = ("встал", 0, 135)              # Кир шагает на плитку — лампа загорается; сошёл — гаснет
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, 12.4, {"rows": [
            (0.9, "bulb", "ВЫСКАЗЫВАНИЕ: ПРАВДА ИЛИ ЛОЖЬ", "", 0, (255, 255, 255)),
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
        flip(kir, (A, G), True)
        first = door_open()
        tim.act([{"setup": answer(2, 2, first)}])
        S.say(tim, "k02", pause=0.2)
        flip(kir, (A, G), False)
        kir.soft([{"face": 1}])
        flip(kir, (B, G), True)
        second = door_open()
        S.note("И: только первый, только второй — дверь открыта", first, second)
        tim.act([{"setup": answer(1, 2, second)}])
        S.say(tim, "k03", pause=0.2)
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
