"""Сцены серии «Физика с котиками Мурры» (docs/video_physics/episodes.md).

Каждая серия — класс с LINES (реплики: ключ → (кто, текст); кто: n — рассказчица, t — Тим,
k — Кир) и run(S, tim, kir). Числа в текстах — словами: их читает синтезатор речи.
"""
import physics_director as PD

I, T, G = PD.I, PD.T, PD.G
TIM, KIR = PD.TIM, PD.KIR
COLORS = {TIM: "#9070C0", KIR: "#F2D24A"}
C_NOTE, C_HOT, C_COLD = "#FFE6A8", "#FF8A7A", "#8CD3FF"


def prepare(tim, kir, time=0.30):
    """Подготовка за кадром: день, без усталости, врагов, тумана, карточки задания и украшений."""
    tim.act([{"setup": {"time": time, "freeze": True, "rested": True, "say_colors": COLORS, "fog": False,
                        "peace": True, "clear_inv": True, "quiet_card": True, "decor": False}}, {"hud": False}])
    kir.act([{"setup": {"fog": False, "quiet_card": True}}, {"hud": False}])


def place(S, cat, cell, item, turns=0):
    """ПКМ: поставить блок и повернуть — как игрок."""
    acts = [{"place": [list(cell)], "item": item}]
    if turns:
        acts.append({"turn": list(cell), "n": turns})
    ack = cat.act(acts + [{"wait": 0.2}])
    fails = [f for m in ack.get("macro", []) for f in m.get("fail", [])]
    if fails:
        S.note("place не вышло", cat.nick, list(cell), fails)
    return not fails


def machines(tim, rect):
    ack = tim.act([{"setup": {"mprobe": list(rect)}}])
    return {tuple(m["cell"]): m for m in (ack.get("mprobe") or [])}


def tile(tim, cell):
    rows = PD.probe(tim, [cell[0], cell[1], cell[0], cell[1]])
    return int(rows[0][0]) if rows else -1


def inv_count(cat, item):
    return sum(s["n"] for s in cat.status().get("inv", {}).get("slots", []) if s["item"] == item)


def both(a, b):
    PD.CD.para(a, b)


# ------------------------------------------------------------------ T09. ИЗЛУЧЕНИЕ
class T09:
    """Как солнце греет через пустой космос. Всё — настоящая механика: коллектор светит только
    днём под открытым небом, зеркало отражает луч, камень его гасит, грядка растёт под белым."""

    TITLE = ("Как солнце греет через пустой космос", "Мур-Глитч · физика с котиками")
    A = 364                     # столбец коллектора: над ним открытое небо (карта: physics_director recon)
    CENTER = A + 2.5            # центр площадки — для вертикального кадра
    LINES = {
        "k01": ("k", "Тим, смотри: я стою на солнышке — и шёрстка тёплая! А солнце вон как далеко. Как оно до меня дотянулось?"),
        "t01": ("t", "Лучами! Сейчас покажу. Вот коллектор — он ловит солнечные лучи."),
        "n01": ("n", "От коллектора бежит белый луч, и лампа горит. Энергия прилетела от солнца через пустой космос, "
                     "где нет даже воздуха. Такой способ называют излучением."),
        "k02": ("k", "А если поставить крышу?"),
        "k03": ("k", "Ой! Погасло!"),
        "t02": ("t", "Лучи летят только по прямой. Закрыл им дорогу — и энергии нет. Поэтому в тени прохладно."),
        "t03": ("t", "Убираю крышу. А теперь поставим на пути зеркало."),
        "n02": ("n", "Блестящее зеркало луч не взяло. Оно отбросило его вверх, ко второй лампе."),
        "k04": ("k", "А камень?"),
        "n03": ("n", "Тёмный камень луч проглотил. Энергия осталась в камне, и камень от неё греется. "
                     "Поэтому в чёрной футболке на солнце жарче, чем в белой."),
        "t04": ("t", "А вместо лампы поставим грядку."),
        "n04": ("n", "Двенадцать секунд под лучом — и на грядке выросло волокно. Энергия солнца помогла растению вырасти."),
        "k05": ("k", "Моё! Спасибо, солнце!"),
        "n05": ("n", "А что будет ночью?"),
        "k06": ("k", "Солнце село — и луч пропал!"),
        "t05": ("t", "Нет лучей — нет энергии. Подождём утра."),
        "k07": ("k", "Вернулся!"),
        "n06": ("n", "Запомни: тепло от солнца приходит лучами. Им не нужны ни провода, ни воздух. "
                     "Тёмное лучи поглощает и греется, а блестящее — отражает."),
    }

    MUSIC = "snow"
    CUT = [
        ("старт", 0, "стройка", 0, {"hold": 2.5}),
        ("стройка", 0, "построили", 0, {"speed": 3.0, "label": "ускорено ×3"}),
        ("построили", 0, "растёт", 0, {}),
        ("растёт", 0, "выросло", 0, {"speed": 3.0, "label": "ускорено ×3"}),
        ("выросло", 0, "конец", 0, {"fade_out": 1.5}),
    ]
    CHAPTERS = [("старт", "Как тепло долетает от солнца"), ("крыша", "Крыша: лучи летят по прямой"),
                ("зеркало", "Зеркало отражает, камень поглощает"), ("грядка", "Грядка растёт под лучом"),
                ("ночь", "Ночь и утро"), ("вывод", "Что запомнить")]
    HOOK = ("луч вверх", -40, 125)   # метка, сдвиг в кадрах, длина в кадрах: луч поворачивает вверх
    PACK = {
        "hook_text": ["ПОЙМАЛИ", "ЛУЧ СОЛНЦА!"],
        "hook_say": "Ого! Луч повернул вверх!",
        "hook_crop": (690, 320, 1.6),          # зеркало и вторая лампа крупно (кадр 1280×720)
        "hook_crop_portrait": (540, 800, 1.25),
        "thumb_portrait": (540, 700, 1.9),     # обложка Shorts: зеркало и лампа, без котиков из кадра
        "outro_title": "СОЛНЦЕ ГРЕЕТ ЛУЧАМИ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Понравился опыт с лучом? Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые опыты котиков Мурры!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["КАК ГРЕЕТ", "СОЛНЦЕ?"], "b": ["ЛУЧ ЛЕТИТ", "ЧЕРЕЗ КОСМОС!"], "sticker": "БЕЗ ПРОВОДОВ!"},
        "yt_title": "Как солнце греет через пустой космос? Котики ловят луч | Мур-Глитч",
        "yt_alt": ["Почему в тени прохладно, а чёрная футболка греется? Опыт котиков с лучом",
                   "Тепло летит лучами: зеркало, камень и грядка под солнцем"],
        "yt_about": [
            "Солнце очень далеко, а между ним и планетой — пустота. Как же тепло до нас добирается? "
            "Тим и Кир ставят опыт прямо в игре «Мур-Глитч»: коллектор ловит солнечные лучи, и от него бежит белый луч.",
            "Котики накрывают коллектор крышей, ставят на пути луча зеркало и тёмный камень, а потом растят под "
            "лучом волокно на грядке. А ночью проверяют, что будет без солнца.",
        ],
        "yt_remember": ["тепло от солнца приходит лучами — им не нужны ни провода, ни воздух;",
                        "лучи летят по прямой: закрыл дорогу — получилась тень;",
                        "тёмное лучи поглощает и греется, блестящее — отражает;",
                        "нет солнца — нет лучей: ночью коллектор молчит."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "физика для детей", "опыты для детей", "излучение",
                    "почему солнце греет", "как солнце греет", "теплопередача", "солнечные лучи", "зеркало и луч",
                    "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #физикадлядетей #опыты",
    }
    TITLE_BIG = ("КАК СОЛНЦЕ ГРЕЕТ", "ЧЕРЕЗ ПУСТОЙ КОСМОС?")
    # Вертикаль — кроп горизонтального кадра во всю высоту. Окно едет за говорящим: ключ реплики
    # или метка → центр окна по горизонтали (px кадра 1280×720), чтобы облачка не резались.
    PAN = {"k01": 586, "t01": 422, "построили": 640, "k02": 586, "k03": 586, "t02": 477, "t03": 477,
           "зеркало": 667, "n02": 667, "k04": 830, "n03": 690, "грядка": 640, "растёт": 740, "k05": 784,
           "ночь": 700, "k06": 864, "t05": 730, "k07": 864, "вывод": 700}
    # Motion-вставки (physics_cards.py): вид, якорь ("abs" или ключ реплики), сдвиг, длина, параметры.
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("space", "n01", 3.9, 6.9, {}),
        ("summary", "n06", 0.0, 10.4, {"rows": [
            (0.4, "sun", "ТЕПЛО ОТ СОЛНЦА — ЛУЧАМИ", "без проводов и без воздуха", 2.8, (255, 255, 255)),
            (5.7, "dark", "ТЁМНОЕ ПОГЛОЩАЕТ И ГРЕЕТСЯ", "", 0, (255, 255, 255)),
            (7.9, "mirror", "БЛЕСТЯЩЕЕ ОТРАЖАЕТ", "", 0, (255, 216, 110))]}),
    ]

    @classmethod
    def run(cls, S, tim, kir):
        A = cls.A
        ROW = 39                    # луч идёт над головами котиков
        COL, LAMP1, MIR, LAMP2 = (A, ROW), (A + 5, ROW), (A + 3, ROW), (A + 3, ROW - 4)
        ROOF, ROCK = (A, ROW - 1), (A + 3, ROW - 2)
        prepare(tim, kir)
        P = PD.PORTRAIT is not None      # узкий кадр: котики стоят ближе к центру площадки
        tx = (lambda x: min(max(x, A + 1), A + 2)) if P else (lambda x: x)
        kx = (lambda x: min(max(x, A + 3), A + 4)) if P else (lambda x: x)
        # Небо над площадкой: коллектору нужен открытый столбец до верха мира.
        sky = PD.probe(tim, [A - 2, 0, A + 8, 41])
        solid = [(A - 2 + x, y) for y, row in enumerate(sky) for x, t in enumerate(row) if int(t) != T["AIR"]]
        S.note("небо над площадкой", "чисто" if not solid else solid[:12])
        tim.act([{"setup": {"give": [[TIM, I["COLLECTOR"], 1], [TIM, I["SIGNAL_LAMP"], 2], [TIM, I["MIRROR"], 1],
                                     [TIM, I["SPORE_BED"], 1], [TIM, I["STONE"], 4]],

                            "teleport": [[TIM] + PD.stand(tx(A - 2))]}}, {"wait": 0.6}])
        # Кир идёт сам: телепорт клиента хостом иногда не доходит до клиента, и его ходьба зависает.
        kir.act([{"goto": [kx(A + 1), G], "max": 12}, {"wait": 0.3}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - A) < 40]
        tim.act([{"setup": {"npc_hide": near}}])        # жители рядом — вне кадра (знак «!» отвлекает)
        S.note("спрятаны жители", near)
        both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(A + 1.0, 37.6), zoom=3.0, smooth=0)
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)

        # 1. Вопрос и коллектор.
        PD.cam(tim, at=(A + 2.5, 38.6), zoom=3.4, smooth=2.5)
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.1)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "стройка", ack)
        place(S, tim, COL, I["COLLECTOR"])
        tim.act([{"setup": {"build": [[COL[0], COL[1], "Collector", 0]]}}])      # носик вправо
        place(S, tim, LAMP1, I["SIGNAL_LAMP"])
        if not place(S, tim, LAMP2, I["SIGNAL_LAMP"]):
            tim.act([{"setup": {"build": [[LAMP2[0], LAMP2[1], "SignalLamp"]]}}])
        tim.act([{"goto": [tx(A - 1), G], "max": 8}, {"face": 1}])
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "построили", ack)
        S.note("постройки", list(machines(tim, (A - 1, 33, A + 7, 41)).values()))
        tim.act([{"setup": {"tags": [
            {"at": [A + 0.5, 42.75], "text": "коллектор", "color": C_NOTE},
            {"at": [A + 5.5, 42.75], "text": "лампа", "color": C_NOTE}]}}])
        S.say(tim, "n01", pause=0.4)
        tim.act([{"setup": {"tags": []}}])

        # 2. Крыша: камень над коллектором — луча нет.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "крыша", ack)
        S.say(tim, "k02", pause=0.1)
        if not place(S, tim, ROOF, I["STONE"]):
            tim.act([{"setup": {"set": [[ROOF[0], ROOF[1], T["STONE"]]]}}])
        tim.act([{"goto": [tx(A - 1), G], "max": 6}, {"face": 1}, {"wait": 0.6}])
        S.note("крыша стоит", tile(tim, ROOF) == T["STONE"])
        S.say(tim, "k03", pause=0.2)
        S.say(tim, "t02", pause=0.3)
        S.say(tim, "t03", pause=0.0, block=False)
        tim.act([{"dig": [list(ROOF)], "per": 4}, {"wait": 0.3}])
        if tile(tim, ROOF) != T["AIR"]:
            S.note("крышу убрал режиссёр")
            tim.act([{"setup": {"set": [[ROOF[0], ROOF[1], T["AIR"]]]}}])
        tim.act([{"goto": [tx(A - 1), G], "max": 6}, {"face": 1}, {"wait": max(0.3, S.dur["t03"] - 3.0)}])

        # 3. Зеркало отражает, камень поглощает.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "зеркало", ack)
        kir.soft([{"goto": [kx(A + 6), G], "max": 8}, {"face": -1}])
        place(S, tim, MIR, I["MIRROR"])
        ack = tim.act([{"setup": {"build": [[MIR[0], MIR[1], "Mirror", 0]]}}])    # «/»: вправо → вверх
        S.mark(tim, "луч вверх", ack)
        tim.act([{"goto": [A + 1, G], "max": 6}, {"face": 1}])
        PD.cam(tim, at=(A + 3.0, 37.2), zoom=3.4)
        tim.act([{"setup": {"tags": [
            {"at": [A + 3.5, 42.75], "text": "зеркало", "color": C_COLD},
            {"at": [A + 5.3, LAMP2[1] + 0.6], "text": "вторая лампа", "color": C_NOTE}]}}])
        S.say(tim, "n02", pause=0.4)
        tim.act([{"setup": {"tags": []}}])
        S.say(tim, "k04", pause=0.1)
        if not place(S, tim, ROCK, I["STONE"]):
            tim.act([{"setup": {"set": [[ROCK[0], ROCK[1], T["STONE"]]]}}])
        tim.act([{"goto": [A + 1, G], "max": 6}, {"face": 1}, {"wait": 0.5}])
        S.note("камень на пути луча", tile(tim, ROCK) == T["STONE"])
        tim.act([{"setup": {"tags": [{"at": [A + 5.3, ROCK[1] + 0.6], "text": "камень греется", "color": C_HOT}]}}])
        S.say(tim, "n03", pause=0.4)
        tim.act([{"setup": {"tags": []}}])

        # 4. Грядка вместо лампы. Камень, зеркало и лампа уходят за склейкой (камера на Кире).
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "грядка", ack)
        PD.cam(tim, at=(A + 5.6, 40.0), zoom=4.4, smooth=0)
        tim.act([{"setup": {"set": [[ROCK[0], ROCK[1], T["AIR"]]],
                            "unbuild": [list(MIR), list(LAMP1), list(LAMP2)]}}, {"wait": 0.1}])
        S.say(tim, "t04", pause=0.0, block=False)
        PD.cam(tim, at=(A + 3.0, 38.8), zoom=3.6, smooth=0)
        place(S, tim, LAMP1, I["SPORE_BED"])
        tim.act([{"goto": [A + 2, G], "max": 6}, {"face": 1}, {"wait": 0.4}])
        tim.act([{"setup": {"tags": [{"at": [A + 5.5, 42.75], "text": "грядка", "color": C_NOTE}]}}])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "растёт", ack)
        tim.act([{"wait": 9.0}])                                # растёт (монтаж ускорит)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "выросло", ack)
        S.say(tim, "n04", pause=0.3)
        tim.act([{"setup": {"tags": []}}])
        before = inv_count(kir, I["SPORE_FIBER"])
        kir.soft([{"goto": [A + 5, G], "max": 6}, {"use": list(LAMP1), "key": 69}, {"wait": 0.5}])
        if inv_count(kir, I["SPORE_FIBER"]) == before:   # высоко: E в прыжке
            kir.soft([{"keys": {"87": True}, "dur": 0.25}, {"use": list(LAMP1), "key": 69}, {"wait": 0.6}])
        if inv_count(kir, I["SPORE_FIBER"]) == before:   # клиент не ответил — волокно забирает Тим
            tim.act([{"goto": [A + 5, G], "max": 6}, {"use": list(LAMP1), "key": 69}, {"wait": 0.5}])
            S.note("волокно забрал Тим", inv_count(tim, I["SPORE_FIBER"]))
        S.note("волокно у Кира", inv_count(kir, I["SPORE_FIBER"]) - before,
               list(machines(tim, (A + 5, ROW, A + 5, ROW)).values()))
        S.say(tim, "k05", pause=0.3)

        # 5. Ночь: солнца нет — луча нет. Утро — вернулся.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "ночь", ack)
        PD.cam(tim, at=(A + 0.5, 37.2), zoom=2.8, smooth=2.0)
        S.say(tim, "n05", pause=0.1)
        tim.act([{"setup": {"time_lapse": {"to": 0.72, "sec": 7.0}}}, {"wait": 7.4}])
        S.say(tim, "k06", pause=0.2)
        S.say(tim, "t05", pause=0.2)
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "утро", ack)
        tim.act([{"setup": {"time_lapse": {"to": 0.12, "sec": 7.0}}}, {"wait": 7.6}])
        S.say(tim, "k07", pause=0.3)

        # 6. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        PD.cam(tim, at=(A + 1.5, 38.4), zoom=3.2, smooth=1.5)
        both(lambda: tim.act([{"goto": [tx(A + 1), G], "max": 6}, {"face": 1}]),
             lambda: kir.soft([{"goto": [kx(A + 4), G], "max": 6}, {"face": -1}]))
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EPISODES = {"t09": T09}
