"""Сезон «Магниты и ток» серии «Физика с котиками Мурры» (docs/video_physics/episodes.md, M01…M12).

Свой модуль, чтобы серии сезона не толкались в одном файле с теплом и электричеством:
physics_episodes.py импортирует его, а он кладёт свои классы в EP.EPISODES. Устройство серии —
как там: LINES, CUT, CHAPTERS, HOOK, CARDS, PACK и run(S, tim, kir).

Магнитов в игре нет: брусок магнита, его поле и стрелки сил — рисунок съёмки (film_fx.gd,
setup lines: field_bar с flip, thick и bare). Это говорится в ролике вслух.
"""
import physics_episodes as EP

PD, I, T, G = EP.PD, EP.I, EP.T, EP.G
TIM, KIR = EP.TIM, EP.KIR
C_NOTE, C_HOT, C_COLD = EP.C_NOTE, EP.C_HOT, EP.C_COLD
RED, BLUE, FIELD, PULL = "#FF8A7A", "#8CD3FF", "#A8E8F5", "#FFD86E"
BAR_Y = 40.8          # брусок лежит на столе: верх стола — граница рядов 40 и 41
MAG_THICK = 6


def magnet(mid, center, length=2.0, flip=False, bare=True, n=3, grow=None):
    """Полосовой магнит id=mid с центром в столбце center (дробный), длиной length клеток."""
    spec = {"id": mid, "kind": "field_bar", "at": [center, BAR_Y], "len": length, "n": n, "flip": flip,
            "thick": MAG_THICK + (1 if length > 2 else 0), "bare": bare, "color": FIELD}
    if grow is not None:
        spec["grow"] = grow
    return spec


def arrow(aid, x0, x1, y=40.2, color=PULL):
    """Стрелка силы над столом от x0 к x1: сплошная линия с остриём."""
    return {"id": aid, "kind": "arrow", "pts": [[x0, y], [x1, y]], "color": color}


_SHOWN = {}   # id фигур в кадре по нику камеры: убираем лишние по id, без мигания полной очистки


def _frame(tim, figures):
    """setup lines: ровно эти фигуры — новые и изменённые плюс remove для пропавших, в одном кадре."""
    ids = [f["id"] for f in figures]
    gone = [{"id": old, "remove": True} for old in _SHOWN.get(tim.nick, []) if old not in ids]
    _SHOWN[tim.nick] = ids
    return {"lines": list(figures) + gone}


def show(tim, figures, wait=0.05):
    """Ровно эти фигуры в кадре."""
    tim.act([{"setup": _frame(tim, figures)}, {"wait": wait}])


def move(tim, fixed, movers, sec, extra=(), steps=None):
    """Магниты едут одновременно: movers — [(id, x0, x1, {параметры magnet})] за sec игровых секунд;
    fixed — неподвижные фигуры кадра, extra — стрелки на время движения."""
    steps = steps or max(2, int(sec / 0.05))
    acts = []
    for k in range(steps + 1):
        figs = [magnet(mid, x0 + (x1 - x0) * k / steps, **kw) for mid, x0, x1, kw in movers]
        acts.append({"setup": _frame(tim, list(fixed) + list(extra) + figs)})
        if k:
            acts.append({"wait": sec / steps})
    tim.act(acts)


def slide(tim, fixed, mid, x0, x1, sec, extra=(), steps=None, **kw):
    """Один магнит mid едет из x0 в x1 (см. move)."""
    move(tim, fixed, [(mid, x0, x1, kw)], sec, extra, steps)


def pole_tags(*mags):
    """Буквы полюсов над концами: С (север, красный) и Ю (юг, синий). mags: (центр, длина, flip)."""
    out = []
    for c, length, flip in mags:
        left, right = c - length / 2 + 0.45, c + length / 2 - 0.45
        north, south = (right, left) if flip else (left, right)
        out += [{"at": [north, 40.05], "text": "С", "color": RED}, {"at": [south, 40.05], "text": "Ю", "color": BLUE}]
    return out


# ------------------------------------------------------------------ M01B. ДВА ПОЛЮСА (версия с полем)
class M01B:
    """Магнит: два полюса и ни одним меньше — вторая версия M01 (первая — M01 в physics_episodes.py:
    магнит из двух подсвеченных блоков). Здесь брусок нарисован, с линиями поля и плавным «щёлк/прыг»,
    в конце — проверка «что будет, если сдвинуть половинки». Настоящее: деревянный стол, стальной блок и стекло
    (котики ставят их сами и убирают киркой), медный блок (его кладёт режиссёр). Рисунок: брусок магнита, его линии
    поля и стрелки сил; «распил» — искры по команде arc."""

    TITLE = ("Магнит: два полюса", "Мур-Глитч · физика с котиками")
    TITLE_BIG = ("РАСПИЛИЛ —", "СТАЛО ДВА!")
    C = 365                      # магнит 364…366 посередине стола 361…369; Тим слева, Кир справа
    CENTER = 365.0
    TABLE = (361, 369)
    TIM_X, KIR_X = 360, 370
    MUSIC = "snow"
    LINES = {
        "k01": ("k", "Тим, смотри, что я нашёл в шахте! Палочка: один конец красный, другой синий. Что это?"),
        "t01": ("t", "Это магнит! Давай проверим, что он умеет."),
        "n01": ("n", "У магнита два конца — два полюса. Северный обычно красят красным, а южный — синим. "
                     "Вокруг магнита есть невидимое поле. Его рисуют линиями: они выходят из северного полюса "
                     "и входят в южный."),
        "n02": ("n", "В игре магнитов нет: магнит и его поле мы нарисовали. А правила, которые сейчас увидишь, — "
                     "настоящие."),
        "t02": ("t", "Кладу рядом железный блок."),
        "k02": ("k", "А я — медь и стекло."),
        "k03": ("k", "Железо прыгнуло к магниту! А медь и стекло лежат."),
        "n03": ("n", "Магнит притягивает железо. А медь и стекло — нет. Даже не каждый металл липнет к магниту."),
        "k04": ("k", "А если взять два магнита?"),
        "t03": ("t", "Подношу синий конец к красному…"),
        "k05": ("k", "Щёлк! Слиплись!"),
        "n04": ("n", "Разные полюса притягиваются."),
        "t04": ("t", "А теперь переверну. Синий к синему…"),
        "k06": ("k", "Ой, он убегает! Не хочет!"),
        "n05": ("n", "Одинаковые полюса отталкиваются. Подвинешь — а магнит сам отпрыгивает."),
        "k07": ("k", "Тогда я распилю магнит пополам! Будет отдельно красный и отдельно синий."),
        "t05": ("t", "Пили!"),
        "k08": ("k", "Что?! Опять два полюса! У каждого куска и красный, и синий!"),
        "n06": ("n", "Так всегда. Сколько магнит ни дели, у каждого кусочка будет два полюса. "
                     "Магнита с одним полюсом не бывает."),
        "n07": ("n", "Проверь себя: что будет, если сдвинуть половинки обратно?"),
        "k09": ("k", "Слипнутся! Там синий рядом с красным!"),
        "t06": ("t", "Точно. Снова один магнит."),
        "n08": ("n", "Запомни: у магнита всегда два полюса. Разные полюса притягиваются, одинаковые — "
                     "отталкиваются. А железо магнит тянет к себе."),
    }
    CUT = [("старт", 0, "полюса", 0, {"hold": 2.5}), ("полюса", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Палочка с двумя концами"), ("железо", "Что притягивает магнит"),
                ("два", "Два магнита: щёлк и прыг"), ("распил", "Распилим магнит"), ("вывод", "Что запомнить")]
    HOOK = ("распилил", -10, 125)
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n08", 0.0, 10.4, {"rows": [
            (0.4, "magnet", "У МАГНИТА ДВА ПОЛЮСА", "северный и южный", 2.0, (255, 255, 255)),
            (3.6, "attract", "РАЗНЫЕ ПРИТЯГИВАЮТСЯ", "", 0, (255, 255, 255)),
            (5.6, "repel", "ОДИНАКОВЫЕ ОТТАЛКИВАЮТСЯ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["РАСПИЛИЛ —", "СТАЛО ДВА!"],
        "hook_say": "Я хотел один полюс, а их опять два!",
        "hook_crop": (640, 450, 1.5),
        "hook_crop_portrait": (540, 1300, 1.2),
        "thumb_portrait": (540, 1240, 2.2),
        "shorts_cats": False,
        "outro_title": "У МАГНИТА ДВА ПОЛЮСА!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь секрет магнита. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые опыты котиков Мурры!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["РАСПИЛИЛ —", "СТАЛО ДВА!"], "b": ["СЕКРЕТ", "МАГНИТА"], "sticker": "С + Ю"},
        "thumb_b_shift": -9.0,
        "yt_title": "Магнит: распилили пополам — а полюсов опять два! Опыт котиков | Мур-Глитч",
        "yt_alt": ["Почему магнит притягивает железо, а медь нет? Два полюса простыми словами",
                   "Северный и южный полюс: почему магниты то липнут, то отталкиваются"],
        "yt_about": [
            "Кир нашёл в шахте странную палочку: один конец красный, другой синий. Это магнит! Тим и Кир в игре "
            "«Мур-Глитч» проверяют, что он умеет: железо прыгает к магниту, а медь и стекло лежат на месте. "
            "Два магнита то слипаются со щелчком, то отпрыгивают друг от друга.",
            "А что, если распилить магнит пополам — получится отдельно северный и отдельно южный полюс? Нет! "
            "У каждой половинки снова два полюса. Магнитов в игре нет: брусок и его поле в ролике нарисованы, "
            "а правила — настоящие.",
        ],
        "yt_remember": ["у магнита всегда два полюса — северный и южный;",
                        "разные полюса притягиваются, одинаковые — отталкиваются;",
                        "магнит тянет железо, а медь, стекло и дерево — нет;",
                        "распилишь магнит — у каждого кусочка снова два полюса."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "физика для детей", "опыты для детей", "магнит",
                    "магниты для детей", "полюса магнита", "северный и южный полюс", "почему магнит притягивает",
                    "магнитное поле", "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков",
                    "пиксельная игра"],
        "yt_hash": "#МурГлитч #физикадлядетей #магнит",
        "yt_home": "Попробуй дома: возьми магнит с холодильника и проверь, к чему он липнет — к ложке, к фольге, "
                   "к монетке, к ключу. Удивишься!",
        "yt_shorts": "Распилили магнит — а полюсов опять два!",
        "yt_playlist": "Физика с котиками: магниты и ток",
    }

    @classmethod
    def run(cls, S, tim, kir):
        C, (T0, T1), TX, KX = cls.C, cls.TABLE, cls.TIM_X, cls.KIR_X
        IRON, IRON2, COPPER, GLASS = (C - 4, 40), (C - 2, 40), (C + 2, 40), (C + 4, 40)
        IRON_T = T["STEEL_WALL"]                         # сталь — это железо; блок котики ставят сами
        EP.prepare(tim, kir)
        # Стол из брёвен, над ним пусто.
        tim.act([{"setup": {"set": [[x, 41, T["LOG"]] for x in range(T0, T1 + 1)]
                            + [[x, y, T["AIR"]] for x in range(T0 - 1, T1 + 2) for y in range(33, 41)],
                            "give": [[TIM, I["STEEL_WALL"], 1], [KIR, I["GLASS"], 1]],
                            "teleport": [[TIM] + PD.stand(TX)]}}, {"wait": 0.5}])
        kir.act([{"goto": [KX, G], "max": 16}, {"wait": 0.3}])
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - C) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(C + 0.5, 39.3), zoom=3.9, smooth=0)
        m1 = magnet("m1", C)                             # брусок 364…366 на столе — пока без линий
        show(tim, [m1])
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)

        # 1. Вопрос: что за палочка.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.3)
        # 2. Два полюса и поле: подписи концов, потом линии растут.
        ack = tim.act([{"setup": {"tags": pole_tags((C, 2.0, False))}}, {"wait": 0.05}])
        S.mark(tim, "полюса", ack)
        S.say(tim, "n01", pause=0.4, mid=[(6.0, _frame(tim, [magnet("m1", C, bare=False, grow=2.5)]))])
        S.say(tim, "n02", pause=0.4)
        tim.act([{"setup": {"tags": []}}])
        show(tim, [magnet("m1", C)])

        # 3. Что тянет магнит: котики кладут железо, медь и стекло.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "железо", ack)
        S.say(tim, "t02", pause=0.0, block=False)
        if not EP.place(S, tim, IRON, I["STEEL_WALL"]):
            tim.act([{"setup": {"set": [[IRON[0], IRON[1], IRON_T]]}}])
        tim.act([{"wait": max(0.2, S.dur["t02"] - 0.6)}])
        S.say(tim, "k02", pause=0.0, block=False)
        # Медного блока у котиков нет (это материал, не блок): медь кладёт режиссёр вместе со стеклом Кира.
        tim.act([{"setup": {"set": [[COPPER[0], COPPER[1], T["COPPER_BLOCK"]]]}}])
        if not EP.place(S, kir, GLASS, I["GLASS"]):
            tim.act([{"setup": {"set": [[GLASS[0], GLASS[1], T["GLASS"]]]}}])
        tim.act([{"wait": max(0.2, S.dur["k02"] - 0.4)}])
        S.note("на столе", {"железо": EP.tile(tim, IRON), "медь": EP.tile(tim, COPPER), "стекло": EP.tile(tim, GLASS)})
        items = [{"at": [IRON[0] + 0.5, 39.35], "text": "железо", "color": C_NOTE},
                 {"at": [COPPER[0] + 0.5, 39.35], "text": "медь", "color": C_NOTE},
                 {"at": [GLASS[0] + 0.5, 39.35], "text": "стекло", "color": C_NOTE}]
        tim.act([{"setup": dict(_frame(tim, [m1, arrow("pull", IRON[0] + 1.2, C - 1.15)]), tags=items)},
                 {"wait": 1.3}])
        ack = tim.act([{"setup": {"set": [[IRON[0], IRON[1], T["AIR"]], [IRON2[0], IRON2[1], IRON_T]],
                                  "tags": [dict(items[0], at=[IRON2[0] + 0.5, 39.35])] + items[1:],
                                  **_frame(tim, [m1])}}, {"wait": 0.05}])
        S.mark(tim, "прыгнуло", ack)
        S.say(tim, "k03", pause=0.3)
        S.say(tim, "n03", pause=0.4)
        tim.act([{"setup": {"tags": []}}])

        # 4. Два магнита. Котики убирают блоки киркой (кадр живой), второй магнит — у Кира.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "два", ack)
        S.say(tim, "k04", pause=0.0, block=False)
        # Медь убирает режиссёр: выпавший медный блок — материал, он не всегда долетает до Кира и висит в кадре.
        tim.act([{"setup": {"set": [[COPPER[0], COPPER[1], T["AIR"]]]}}])
        EP.both(lambda: tim.act([{"dig": [list(IRON2)], "per": 4}, {"face": 1}]),
                lambda: kir.soft([{"dig": [list(GLASS)], "per": 4}, {"face": -1}]))
        tim.act([{"setup": {"set": [[c[0], c[1], T["AIR"]] for c in (IRON2, COPPER, GLASS)]}}])
        A, B0 = C - 2.0, C + 3.0                         # m1: 362…364; m2 приезжает справа (367…369)
        slide(tim, [], "m1", C, A, 0.6)
        show(tim, [magnet("m1", A), magnet("m2", B0)], wait=0.4)
        S.say(tim, "t03", pause=0.0, block=False)
        tim.act([{"wait": 0.8}])
        slide(tim, [magnet("m1", A)], "m2", B0, C + 0.7, 1.0,
              extra=[arrow("a1", A - 2.3, A - 1.1), arrow("a2", B0 + 2.3, B0 + 1.1)])
        slide(tim, [magnet("m1", A)], "m2", C + 0.7, C, 0.15)          # щёлк: касаются в 364
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "слиплись", ack)
        tim.act([{"wait": max(0.2, S.dur["t03"] - 2.2)}])
        S.say(tim, "k05", pause=0.2)
        S.say(tim, "n04", pause=0.4)
        # Одинаковые полюса: m2 отъезжает, переворачивается и не подпускает к себе.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "перевернул", ack)
        S.say(tim, "t04", pause=0.0, block=False)
        slide(tim, [magnet("m1", A)], "m2", C, B0, 0.5)
        show(tim, [magnet("m1", A), magnet("m2", B0, flip=True)], wait=0.5)
        slide(tim, [magnet("m1", A)], "m2", B0, C + 1.9, 1.4, flip=True)
        slide(tim, [magnet("m1", A)], "m2", C + 1.9, B0 + 0.6, 0.35, flip=True,
              extra=[arrow("r1", A - 1.1, A - 2.6), arrow("r2", B0 + 1.7, B0 + 3.2)])
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "отпрыгнул", ack)
        tim.act([{"wait": max(0.2, S.dur["t04"] - 2.4)}])
        S.say(tim, "k06", pause=0.2)
        S.say(tim, "n05", pause=0.4)
        show(tim, [magnet("m1", A), magnet("m2", B0 + 0.6, flip=True)])

        # 5. Распил: один большой магнит, искры пилы, две половинки.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "распил", ack)
        big = magnet("big", C, length=4.0)               # 363…367
        show(tim, [big], wait=0.3)
        S.say(tim, "k07", pause=0.2)
        S.say(tim, "t05", pause=0.1)
        tim.act([{"setup": {"arc": {"from": [C, 36], "to": [C, 40], "color": "#FFE6A8", "n": 7, "gap": 0.11}}},
                 {"wait": 0.9}])
        show(tim, [magnet("h1", C - 1.0), magnet("h2", C + 1.0)], wait=0.15)
        H1, H2 = C - 1.5, C + 1.5                        # 362.5…364.5 и 365.5…367.5
        move(tim, [], [("h1", C - 1.0, H1, {}), ("h2", C + 1.0, H2, {})], 0.35)
        ack = tim.act([{"setup": {"tags": pole_tags((H1, 2.0, False), (H2, 2.0, False))}}, {"wait": 0.05}])
        S.mark(tim, "распилил", ack)
        S.say(tim, "k08", pause=0.3)
        S.say(tim, "n06", pause=0.4, mid=[(0.8, _frame(tim, [magnet("h1", H1, bare=False, grow=2.0),
                                                              magnet("h2", H2, bare=False, grow=2.0)]))])

        # 6. Проверка: предсказать, потом сдвинуть.
        ack = tim.act([{"setup": {"tags": []}}, {"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        show(tim, [magnet("h1", H1), magnet("h2", H2)])
        S.say(tim, "n07", pause=0.6)
        S.say(tim, "k09", pause=0.3)
        move(tim, [], [("h1", H1, C - 1.3, {}), ("h2", H2, C + 1.3, {})], 0.9,
             extra=[arrow("c1", H1 - 2.0, H1 - 1.0), arrow("c2", H2 + 2.0, H2 + 1.0)])
        move(tim, [], [("h1", C - 1.3, C - 1.0, {}), ("h2", C + 1.3, C + 1.0, {})], 0.12)   # щёлк
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "слиплись2", ack)
        show(tim, [magnet("big", C, length=4.0, bare=False, n=4, grow=1.5)])
        S.say(tim, "t06", pause=0.6)

        # 7. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n08", pause=1.2)
        S.note("фигуры", sorted((tim.status().get("film") or {}).get("lines", {}).keys()))
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["m01b"] = M01B


# ------------------------------------------------------------------ M08. ЭЛЕКТРОМОТОР
class M08:
    """Электромотор: ток крутит. Настоящее: канатка из двух опор, гондола и автоматика — луч огонька
    через рычаг в опору, и пустая гондола ездит сама (docs/ski.md, «Автоматика»). Рисунок: мотор
    в небе — рамка между полюсами с полукольцами (sprite frame, flip — магнит развёрнут), линии поля
    между полюсами и стрелки сил на сторонах рамки."""

    TITLE = ("Электромотор: ток крутит", "Мур-Глитч · физика с котиками")
    TITLE_BIG = ("ТОК", "КРУТИТ!")
    # Всё в одиннадцать клеток: Тим 360, огонёк 361, рычаг 362, опоры 363 и 369, Кир 370.
    TIM_X, EMBER, LEVER, P1, P2, KIR_X = 360, 361, 362, 363, 369, 370
    CENTER = 365.5
    MOTOR = (366.0, 34.6)       # центр рисунка мотора в небе над канаткой
    MUSIC = "snow"
    LINES = {
        "k01": ("k", "Тим, а кто крутит эту канатку? Ни мотора не видно, ни педалей!"),
        "t01": ("t", "Мотор есть. Огонёк, рычаг — и луч прямо в опору. Включаю!"),
        "k02": ("k", "Поехала! Гондола сама поехала!"),
        "n01": ("n", "Луч попал в опору — и гондола поехала. У котиков по проводам бежит свет, а у людей — "
                     "электрический ток. Превращает ток в движение электромотор."),
        "k03": ("k", "А что у мотора внутри?"),
        "n02": ("n", "Внутри мотора — магнит и рамка из провода. Когда по рамке идёт ток, магнит толкает её: "
                     "одну сторону вверх, а другую — вниз. И рамка поворачивается."),
        "k04": ("k", "Повернулась… А дальше? Застрянет же!"),
        "n03": ("n", "Не застрянет. На оси — два полукольца. Каждые пол-оборота они меняют направление тока в рамке, "
                     "и магнит снова толкает её в ту же сторону. Так мотор крутится без остановки."),
        "t02": ("t", "Как будто кто-то всё время вовремя щёлкает рычагом!"),
        "n04": ("n", "Проверь себя: что будет, если выключить ток?"),
        "k05": ("k", "Остановится! И гондола встанет."),
        "t03": ("t", "Выключаю…"),
        "k06": ("k", "Доехала до опоры — и стоит. Правда!"),
        "t04": ("t", "А теперь перевернём магнит и снова включим."),
        "n05": ("n", "Северный полюс теперь справа — и рамка крутится в другую сторону. "
                     "Так электросамокат умеет ехать и вперёд, и назад."),
        "k07": ("k", "Значит, мотор есть и в вентиляторе, и в стиральной машине!"),
        "n06": ("n", "Запомни: в моторе ток бежит по рамке между полюсами магнита. Магнит толкает рамку, "
                     "полукольца вовремя меняют ток — и мотор крутится. Так ток становится движением."),
    }
    CUT = [("старт", 0, "включил", 0, {"hold": 2.5}), ("включил", 0, "конец", 0, {"fade_out": 1.5})]
    CHAPTERS = [("старт", "Кто крутит канатку"), ("внутри", "Что внутри мотора"), ("полукольца", "Полукольца"),
                ("проверка", "Выключим ток"), ("наоборот", "Магнит наоборот"), ("вывод", "Что запомнить")]
    HOOK = ("поехала", -15, 125)
    CARDS = [
        ("title", "abs", 0.25, 3.6, {}),
        ("summary", "n06", 0.0, 11.4, {"rows": [
            (0.4, "magnet", "МАГНИТ ТОЛКАЕТ РАМКУ С ТОКОМ", "одну сторону вверх, другую вниз", 2.4, (255, 255, 255)),
            (4.4, "spin", "ПОЛУКОЛЬЦА МЕНЯЮТ ТОК", "каждые пол-оборота", 5.6, (255, 255, 255)),
            (7.4, "bolt", "ТОК СТАНОВИТСЯ ДВИЖЕНИЕМ", "", 0, (255, 216, 110))]}),
    ]
    PACK = {
        "hook_text": ["ТОК", "КРУТИТ!"],
        "hook_say": "Включил свет — а поехала гондола!",
        "hook_crop": (700, 420, 1.4),
        "hook_crop_portrait": (540, 1150, 1.2),
        "thumb_portrait": (560, 900, 1.6),
        "shorts_cats": False,
        "outro_title": "ТОК СТАНОВИТСЯ ДВИЖЕНИЕМ!",
        "outro_big": "ПОДПИШИСЬ!",
        "outro_say": "Теперь ты знаешь, как устроен мотор. Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые опыты котиков Мурры!",
        "cats": ("tim_stand", "kira_stand"),
        "thumbs": {"a": ["ТОК", "КРУТИТ!"], "b": ["ЧТО ВНУТРИ", "МОТОРА?"], "sticker": "МОТОР"},
        "thumb_b_shift": 38.4,                    # рамка крутится, подпись «полукольца»
        "thumb_b_crop": (650, 210, 1.7),          # мотор в небе крупно
        "yt_title": "Как работает электромотор? Луч включил — гондола поехала! | Мур-Глитч",
        "yt_alt": ["Что внутри мотора: магнит, рамка и полукольца простыми словами",
                   "Ток становится движением: опыт котиков с канаткой"],
        "yt_about": [
            "Кто крутит канатку, если не видно ни мотора, ни педалей? Тим и Кир в игре «Мур-Глитч» направляют луч "
            "огонька через рычаг в опору — и пустая гондола едет сама. В игре по проводам бежит свет, у людей — "
            "электрический ток, а превращает его в движение электромотор.",
            "Что у мотора внутри: магнит и рамка из провода. Магнит толкает рамку с током, полукольца каждые "
            "пол-оборота меняют ток — и рамка крутится без остановки. Канатка в ролике настоящая, а мотор в небе "
            "нарисован, чтобы заглянуть внутрь.",
        ],
        "yt_remember": ["в электромоторе ток бежит по рамке между полюсами магнита;",
                        "магнит толкает одну сторону рамки вверх, другую — вниз, и рамка поворачивается;",
                        "полукольца каждые пол-оборота меняют ток — и мотор крутится без остановки;",
                        "перевернёшь магнит — мотор закрутится в другую сторону."],
        "yt_tags": ["Мур-Глитч", "Мур Глитч", "котики", "физика для детей", "опыты для детей", "электромотор",
                    "как работает мотор", "электродвигатель", "магнит и ток", "что внутри мотора", "канатка",
                    "научпоп для детей", "почемучка", "KirBorgG", "игра про котиков", "пиксельная игра"],
        "yt_hash": "#МурГлитч #физикадлядетей #мотор",
        "yt_home": "Посмотри дома, где прячутся моторы: вентилятор, фен, миксер, пылесос, стиральная машина. "
                   "Включать их можно только со взрослыми!",
        "yt_shorts": "Включил свет — поехала гондола! Как работает мотор",
        "yt_playlist": "Физика с котиками: магниты и ток",
    }

    @classmethod
    def run(cls, S, tim, kir):
        MX, MY = cls.MOTOR
        portrait = tim.portrait_center is not None
        K = 2.0 if portrait else 2.6                     # масштаб рисунка мотора
        u = K / 16.0                                     # пиксель рисунка в клетках
        ROW = G
        EMBER, LEVER, P1, P2 = (cls.EMBER, ROW), (cls.LEVER, ROW), (cls.P1, ROW), (cls.P2, ROW)
        EP.prepare(tim, kir)
        tim.act([{"setup": {"give": [[TIM, I["EMBER"], 1], [TIM, I["LEVER"], 1], [TIM, I["PYLON"], 2],
                                     [TIM, I["CABLE"], 1], [TIM, I["GONDOLA"], 1]],
                            "set": [[x, y, T["AIR"]] for x in range(cls.TIM_X - 1, cls.KIR_X + 2) for y in range(30, 42)],
                            "teleport": [[TIM] + PD.stand(P2[0] + 1)]}}, {"wait": 0.6}])
        # Канатка за кадром: опоры, трос натягивается сам, гондола у левой опоры.
        if not EP.place(S, tim, P2, I["PYLON"]):
            tim.act([{"setup": {"build": [[P2[0], P2[1], "Pylon"]]}}])
        tim.act([{"setup": {"teleport": [[TIM] + PD.stand(P1[0] - 1)]}}, {"wait": 0.5}])
        if not EP.place(S, tim, P1, I["PYLON"]):
            tim.act([{"setup": {"build": [[P1[0], P1[1], "Pylon"]]}}])
        tim.act([{"wait": 0.4}])
        EP.place(S, tim, P1, I["GONDOLA"])
        EP.place(S, tim, EMBER, I["EMBER"])
        tim.act([{"setup": {"build": [[EMBER[0], EMBER[1], "Ember", 0]]}}])          # носик вправо, к опоре
        tim.act([{"setup": {"machine_set": [[EMBER[0], EMBER[1], {"coal": 8}]]}}])
        if not EP.place(S, tim, LEVER, I["LEVER"]):
            tim.act([{"setup": {"build": [[LEVER[0], LEVER[1], "Lever"]]}}])
        tim.act([{"setup": {"machine_set": [[LEVER[0], LEVER[1], {"on": False}]],
                            "teleport": [[TIM] + PD.stand(cls.TIM_X)]}}, {"wait": 0.5}])
        kir.act([{"goto": [cls.KIR_X, G], "max": 16}, {"wait": 0.3}])
        cable = tim.status().get("cable") or {}
        S.note("канатка", {"links": cable.get("links"), "cabins": cable.get("cabins")})
        near = [n["idx"] for n in tim.status().get("npcs", []) if abs(n["cell"][0] - cls.CENTER) < 45]
        tim.act([{"setup": {"npc_hide": near}}])
        EP.both(lambda: tim.act([{"face": 1}]), lambda: kir.act([{"face": -1}]))
        PD.cam(tim, at=(cls.CENTER, 38.4), zoom=3.4, smooth=0)
        tim.act([{"setup": {"tags": [{"at": [EMBER[0] + 0.5, 42.75], "text": "огонёк", "color": C_HOT},
                                     {"at": [LEVER[0] + 0.5, 43.6], "text": "рычаг", "color": C_COLD},
                                     {"at": [P1[0] + 0.5, 42.75], "text": "опора", "color": C_NOTE}]}}])
        ack = tim.act([{"wait": 1.0}])
        S.mark(tim, "старт", ack)

        def lever_on():
            return bool((tim.status().get("panel", {}).get("levers") or {}).get(f"{LEVER[0]},{LEVER[1]}"))

        def click(want):
            """Тим щёлкает рычаг (E); не дошло — рычаг ставит режиссёр."""
            tim.act([{"use": list(LEVER), "key": 69}, {"wait": 0.4}])
            if lever_on() != want:
                tim.act([{"setup": {"machine_set": [[LEVER[0], LEVER[1], {"on": want}]]}}, {"wait": 0.2}])
                S.note("рычаг поставил режиссёр", want)

        def motor(spin, flip=False, arrows=True):
            """Рисунок мотора: рамка, поле между полюсами, стрелки сил на сторонах рамки."""
            sprite = [{"id": "motor", "kind": "frame", "at": [MX, MY], "scale": K, "spin": spin, "flip": flip}]
            gap = 15 * u
            figs = [{"id": "field", "kind": "field_uniform", "rect": [MX - gap, MY - 8 * u, MX + gap, MY + 4 * u],
                     "n": 3, "dir": -1 if flip else 1, "color": FIELD, "flow": 1.2}]
            if arrows:
                side = 11 * u
                up, down = [MY + 1 * u, MY - 7 * u], [MY - 7 * u, MY + 1 * u]
                left, right = (down, up) if flip else (up, down)
                for k, dx in enumerate((0.0, 1.0 / 16.0)):    # две линии рядом — стрелка в два пикселя
                    figs += [{"id": f"fl{k}", "kind": "arrow", "color": PULL,
                              "pts": [[MX - side - 0.3 + dx, left[0]], [MX - side - 0.3 + dx, left[1]]]},
                             {"id": f"fr{k}", "kind": "arrow", "color": PULL,
                              "pts": [[MX + side + 0.3 + dx, right[0]], [MX + side + 0.3 + dx, right[1]]]}]
            return {"sprite": sprite, **_frame(tim, figs)}

        # 1. Вопрос: кто крутит канатку.
        S.say(tim, "k01", pause=0.3)
        S.say(tim, "t01", pause=0.1)
        ack = tim.act([{"setup": {"tags": []}}, {"wait": 0.05}])
        S.mark(tim, "включил", ack)
        click(True)                                      # гондола давно стоит — с автоматикой трогается сразу
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "поехала", ack)
        S.say(tim, "k02", pause=0.3)
        S.note("гондола", (tim.status().get("cable") or {}).get("cabins"))
        S.say(tim, "n01", pause=0.4)

        # 2. Что внутри: мотор в небе. Камера чуть выше — видно и мотор, и канатку.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "внутри", ack)
        S.say(tim, "k03", pause=0.2)
        PD.cam(tim, at=(cls.CENTER, 37.4), zoom=3.4, smooth=2.0)
        tim.act([{"setup": dict(motor(0.0, arrows=False),
                                tags=[{"at": [MX - 18 * u, MY - 13 * u], "text": "С", "color": RED},
                                      {"at": [MX + 18 * u, MY - 13 * u], "text": "Ю", "color": BLUE},
                                      {"at": [MX, MY + 17 * u], "text": "рамка с током", "color": C_NOTE}])},
                 {"wait": 0.5}])
        S.say(tim, "n02", pause=0.4, mid=[(4.2, motor(0.0)), (7.0, motor(0.25))])
        S.say(tim, "k04", pause=0.2)
        ack = tim.act([{"setup": {"tags": [{"at": [MX - 18 * u, MY - 13 * u], "text": "С", "color": RED},
                                           {"at": [MX + 18 * u, MY - 13 * u], "text": "Ю", "color": BLUE},
                                           {"at": [MX, MY + 17 * u], "text": "полукольца", "color": C_HOT}]}},
                       {"wait": 0.05}])
        S.mark(tim, "полукольца", ack)
        S.say(tim, "n03", pause=0.3, mid=[(3.0, motor(0.6))])
        S.say(tim, "t02", pause=0.5)

        # 3. Проверка: выключить ток.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "проверка", ack)
        S.say(tim, "n04", pause=0.6)
        S.say(tim, "k05", pause=0.2)
        S.say(tim, "t03", pause=0.0, block=False)
        click(False)
        tim.act([{"setup": motor(0.0, arrows=False)}, {"wait": 4.5}])    # гондола доезжает до опоры
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "стоит", ack)
        S.say(tim, "k06", pause=0.4)
        S.note("гондола после выключения", (tim.status().get("cable") or {}).get("cabins"))

        # 4. Магнит наоборот: рамка крутится в другую сторону.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "наоборот", ack)
        S.say(tim, "t04", pause=0.0, block=False)
        tim.act([{"setup": dict(motor(0.0, flip=True, arrows=False),
                                tags=[{"at": [MX - 18 * u, MY - 13 * u], "text": "Ю", "color": BLUE},
                                      {"at": [MX + 18 * u, MY - 13 * u], "text": "С", "color": RED}])},
                 {"wait": 1.2}])
        click(True)
        tim.act([{"setup": motor(-0.6, flip=True)}, {"wait": max(0.3, S.dur["t04"] - 1.8)}])
        S.say(tim, "n05", pause=0.4)
        S.say(tim, "k07", pause=0.4)

        # 5. Вывод.
        ack = tim.act([{"wait": 0.05}])
        S.mark(tim, "вывод", ack)
        S.say(tim, "n06", pause=1.2)
        ack = tim.act([{"wait": 0.3}])
        S.mark(tim, "конец", ack)


EP.EPISODES["m08"] = M08
