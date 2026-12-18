class_name HUD
extends Control
## Игровой интерфейс: здоровье, задачи, время суток, хотбар, миникарта, уведомления.
##
## Оптимизации (issue #7):
##  * перерисовка ленивая: каждый кадр HUD собирает «ключ» того, что видно на
##    экране (здоровье и импульс в пикселях полосок, задачи, часы, хотбар,
##    подсказка, уведомления), и перерисовывается, только если ключ сменился.
##    Анимации (мигание урона, затухание уведомлений и подсказки управления)
##    идут каждый кадр, пока живы. Часы квантуются до CLOCK_STEPS шагов за
##    сутки — солнце на дуге сдвигается на треть пикселя примерно раз в секунду.
##    ВАЖНО: всё новое, что рисует _draw(), должно попасть в ключ (_fill_key),
##    иначе на экране оно не обновится;
##  * миникарта — отдельный слой: рельеф запечён в текстуру (один
##    draw_texture вместо 320 draw_line), текстура пересобирается только при
##    изменении рельефа (сверка раз в MAP_CHECK_SEC); сам слой перерисовывается,
##    когда точка игрока сдвинулась на пиксель;
##  * туман войны на миникарте (#59) — вторая запечённая текстура поверх рельефа:
##    пиксель чёрный, пока не исследована его клетка-представитель. Правится
##    только по сигналу World.explored_changed (пиксели под новыми клетками),
##    слой карты перерисовывается лишь когда пиксель тумана реально открылся;
##  * прицел — отдельный слой из четырёх линий, перерисовывается при движении мыши;
##  * подсказки не перебирают постройки мира: смотрим только клетки вокруг
##    игрока в World.machines (словарь по клетке) — стоимость не зависит от
##    размера фабрики. Пересчёт — когда игрок сдвинулся, взял в лапу другую вещь
##    или изменилось число построек, и не реже HINT_RECHECK_SEC.
##
## Карточка «Сейчас» и обучение (ADR-001 § 4.1, § 4.3; #34, #160):
##  * карточка этапа цели (Game.objective_stage, #32): одна невыполненная цель —
##    картинка, ≤ 6 слов, счётчик. Строки собираются раз в STATE_RECHECK_SEC
##    (и сразу по Game.objective_changed / brownout_changed), в ключ — хеш текста
##    и отдельно иконка, have/need, видимость маркера;
##  * отсчёт до ночи в сумерках — целые секунды в ключе (перерисовка раз в секунду);
##  * вентиляции и решётки (#31, World.vents_sealed) на миникарте — только под
##    открытым туманом; решётки сверяются раз в MAP_CHECK_SEC, сломанная
##    (World.grate_broken) — сразу.

## Сколько шагов у часов за полные сутки (Balance.DAY_LENGTH).
const CLOCK_STEPS: int = 256
## Как часто сверять рельеф под миникартой, с.
const MAP_CHECK_SEC: float = 1.0
## Подсказку пересчитываем и без движения игрока — постройку могли поставить
## или снять прямо под ним.
const HINT_RECHECK_SEC: float = 0.25
## Радиусы подсказок — радиусы E у героя (Player.E_*): цель выбирает Player.interact_target.
## Трекер цели и обучение пересчитываются так часто, с.
const STATE_RECHECK_SEC: float = 0.25
## Прямоугольник миникарты: слева от правого края и сверху (логические px слоя UI).
const MAP_SIZE: Vector2i = Vector2i(186, 52)
const MAP_OFFSET: Vector2 = Vector2(194, 46)
## Длина ключа состояния (см. _fill_key). [46..61] — команда в сети (MP-J).
## [62] — подпись раскладки, [63..66] — карточка: иконка, have, need, маркер (#160).
## [67] — открыто ли окно (UI.blocking): подсказка управления прячется под окнами.
const KEY_LEN: int = 70

# ------------------------------------------------- ЦВЕТА (ADR-003 V6, «Споровый луг»)
## Палитра мира — DB.PAL (V1); здесь только её роли в HUD и цвета плашек концепта
## (ui_* — в DB.PAL их нет, это цвета интерфейса, а не мира).
const _PAL: Dictionary = preload("res://scripts/autoload/db.gd").PAL
const C_PLATE: Color = Color("#221A20D1")      ## тёмно-сливовая плашка (ui_bg, 82 %)
const C_PLATE_HI: Color = Color("#3A2E34")     ## ячейка хотбара, полоса суток (ui_panel)
const C_LINE: Color = Color("#EFE8D8")         ## текст и тонкие рамки (ui_line)
const C_HP: Color = Color("#E8743B")           ## здоровье — цвет скафандра по умолчанию
const C_BIO: Color = _PAL["bio"]               ## импульс, трекер цели, релей
const C_INTERACT: Color = _PAL["interact"]     ## «можно взаимодействовать» (§ 3.2)
const C_DANGER: Color = _PAL["danger"]         ## угроза: ночь, мало здоровья, вентиляции
const C_HAZARD: Color = _PAL["hazard"]         ## жёлтая разметка: мощность, обучение, солнце
const C_WARN: Color = _PAL["copper"]           ## перегруз/выключено (не угроза — не danger)
const C_FRAME: Color = _PAL["frame"]
## Миникарта: верх рельефа — лишайник, песок, порода средних пещер.
const C_MAP_TOP: Color = _PAL["s_top"]
const C_MAP_SAND: Color = _PAL["sand"]
const C_MAP_STONE: Color = _PAL["m_base"]
## Мурград на миникарте — домик видно всегда: куда идти к котикам, ребёнок знает сразу.
const C_MAP_VILLAGE: Color = _PAL["fl1"]
## Небо над рельефом. Раньше пиксели неба были прозрачными, а туман — того же цвета,
## что плашка: открытое небо выглядело как закрытое («строю в воздухе, а на карте
## воздух не открывается», плейтест, ноябрь 2026). Теперь открытое небо — сиреневое.
const C_MAP_SKY: Color = Color("#4E3F5C")
## Постройки в небе (выше рельефа генерации) — светлым, как эмаль базы.
const C_MAP_BUILT: Color = _PAL["metal"]
## Уголки-скобки опасности ночью: длина плеча и толщина, px; отступ от края.
const BRACKET_LEN: float = 22.0
const BRACKET_W: float = 3.0
const BRACKET_PAD: float = 4.0
## Рамка интерактива вокруг объекта: на сколько px шире клетки и толщина линии.
const MARK_GROW: float = 2.0
const MARK_W: float = 2.0
## Тап по клавише «E» над целью — то же, что кнопка E. Клавиша — 22 px (два миллиметра на
## телефоне): запас под палец со всех сторон, px экрана.
const USE_KEY_SLOP: float = 12.0

var player = null   ## Ссылка на игрока без статического типа (иначе цикл зависимостей).
var notes: Array = []          ## [{text, color, ttl}]
var damage_flash: float = 0.0
## Ячейка хотбара подпрыгивает, когда в неё попал предмет: видно, куда он делся.
## slot_pop[i] — секунд осталось; _slot_seen — что лежало в ячейках кадр назад.
const SLOT_POP_TIME: float = 0.24
const SLOT_POP_PX: float = 3.0
var slot_pop: PackedFloat32Array = PackedFloat32Array()
var _slot_seen: Array = []
var _slot_owner: int = 0
## Текущая подсказка внизу экрана ("" — нет). Читают сценарии.
var hint_text: String = ""
## Строка налёта (#316). Плашка показывает её, пока цель E не важнее.
var raid_line: String = ""
## Клетка, куда смотрит стрелка края и точка миникарты.
var raid_cell: Vector2i = Vector2i(-1, -1)

# ------------------------------------------- ТЕКСТЫ ПОДСКАЗОК (читают сценарии)
const HINT_TERMINAL: String = "[E] — прочитать терминал (держи)"   # i18n: таблица
const HINT_BEACON: String = "[E] — запустить ядро (удерживать 3 с)"   # i18n: таблица
const HINT_BEACON_WAIT: String = "Рано запускать — ядро на месте"   # i18n: таблица
const HINT_BEACON_ARCS: String = "Не хватает дуг — запуск по [E]"   # i18n: таблица
const HINT_BEACON_HOLD: String = "Отсчёт идёт — держитесь у ядра"   # i18n: таблица
const HINT_CHEST: String = "[E] — открыть сундук"   # i18n: таблица
## Котолёт (docs/rocket.md): доска склада и дверца котолёта.
const HINT_STORAGE: String = "[E] — склад: груз для котолёта %d/%d · [X] — забрать"   # i18n: таблица
## Доска, которую не снять (порт мира вне созвездия): без обещания «забрать».
const HINT_STORAGE_FIXED: String = "[E] — склад: груз для котолёта %d/%d"   # i18n: таблица
const HINT_PORT: String = "[E] — порт: билет на котолёт %d/%d"   # i18n: таблица
const HINT_PORT_FREE: String = "[E] — порт: куда летит котолёт"   # i18n: таблица
const HINT_ROCKET_IN: String = "[E] — сесть в котолёт"   # i18n: таблица
const TOUCH_STORAGE: String = "Забрать доску · [E] — склад"   # i18n: таблица
const HINT_CHEST_PICKUP: String = "[E] — открыть сундук · [X] — забрать"   # i18n: таблица
## Телефон: тап по плашке забирает пустой сундук, кнопка [E] открывает.
const TOUCH_CHEST_PICKUP: String = "Забрать сундук · [E] — открыть"   # i18n: таблица
## Телефон, свой сундук с вещами: кнопки «Забрать» нет, пока он не пуст, — так и говорим
## (отзыв: «на телефоне непонятно, как забрать сундук обратно»).
const TOUCH_CHEST_FULL: String = "[E] — открыть. Пустой можно забрать"   # i18n: таблица
## Сундук с замочком (Chest.stash, ADR-007, этап 2): хозяйство его не трогает — первым словом.
const HINT_STASH: String = "Сундук с замочком · [E] — открыть"   # i18n: таблица
## Котик-ниндзя рядом, а цели E нет: чем его расколдовать. На телефоне тап куда угодно
## отбивает звёздочку, пока она летит рядом (TouchControls.star_target).
const HINT_NINJA: String = "Ниндзя заколдован: ЛКМ по звёздочке отобьёт её в него"   # i18n: таблица
const TOUCH_NINJA: String = "Тап, когда летит звёздочка"   # i18n: таблица
## Звёздочка ниндзя в лапе (подобрал ту, что воткнулась): её бросают сами.
const HINT_THROW: String = "ПКМ — бросить звёздочку: в ниндзя, тень или птицу"   # i18n: таблица
## Мячик и склянка воды (#1058) бросаются так же, но говорят о себе.
const HINT_THROW_BALL: String = "ПКМ — бросить мячик"   # i18n: таблица
const TOUCH_THROW_BALL: String = "Тапни — бросить мячик"   # i18n: таблица
const HINT_THROW_FLASK: String = "ПКМ — бросить склянку: разобьётся, вода остудит лаву"   # i18n: таблица
const TOUCH_THROW_FLASK: String = "Тапни — бросить склянку: разобьётся, вода остудит лаву"   # i18n: таблица
## Склянка зелья для розыгрыша в лапе (ADR-029 § 19).
const HINT_THROW_PRANK: String = "ПКМ — бросить склянку: облить друга зельем"   # i18n: таблица
const TOUCH_THROW_PRANK: String = "Тапни — бросить склянку: облить друга зельем"   # i18n: таблица
const HINT_FLASK_FILL: String = "ПКМ по воде — набрать склянку"   # i18n: таблица
const TOUCH_FLASK_FILL: String = "Тапни воду — набрать склянку"   # i18n: таблица
const TOUCH_THROW: String = "Тапни в сторону врага — бросить звёздочку"   # i18n: таблица
## Перо ночной птицы в лапе (ADR-025): взмах — и герой птичка. Клетка под курсором ни при чём.
const HINT_FEATHER: String = "ПКМ — взмахнуть пером: полетишь птичкой"   # i18n: таблица
const TOUCH_FEATHER: String = "Тапни — взмахнуть пером: полетишь птичкой"   # i18n: таблица
## Сачок в лапе (#1210, ADR-025 § 11): ночную птицу ловят взмахом по ней.
const HINT_NET: String = "ЛКМ по ночной птице — поймать её сачком"   # i18n: таблица
const TOUCH_NET: String = "Тапни по ночной птице — поймать её сачком"   # i18n: таблица
## Фонарик-светлячок в лапе (#1229): светит вперёд, под землёй видно дальше. Клавиш нет —
## одна строка на ПК и телефон.
const HINT_FLASHLIGHT: String = "Фонарик светит вперёд: под землёй видно дальше"   # i18n: таблица
## Мышиное зелье в лапе (ADR-029): выпил — и герой мышка. Клетка под курсором ни при чём.
const HINT_POTION: String = "ПКМ — выпить зелье: побегаешь мышкой"   # i18n: таблица
const TOUCH_POTION: String = "Тапни — выпить зелье: побегаешь мышкой"   # i18n: таблица
## Уступы домов Города (ADR-026): подоконник или карниз над головой — как запрыгнуть; котик
## на уступе — как спуститься. Строки гаснут, когда игрок это уже делал (HINT_LEDGE_TIMES).
const HINT_LEDGE_UP: String = "Держи W — запрыгнуть на уступ"   # i18n: таблица
const TOUCH_LEDGE_UP: String = "Джойстик вверх — запрыгнуть на уступ"   # i18n: таблица
const HINT_LEDGE: String = "S — спрыгнуть ниже · держи W — выше"   # i18n: таблица
const TOUCH_LEDGE: String = "Джойстик вниз — спрыгнуть ниже"   # i18n: таблица
const HINT_LEDGE_TIMES: int = 3
## Герой — птичка: сколько секунд ещё лететь. Одна строка и клавиатуре, и телефону.
const HINT_BIRD: String = "Ты птичка — лети! Ещё %d с"   # i18n: таблица
## Герой — мышка: сколько секунд ещё бегать. Одна строка и клавиатуре, и телефону.
const HINT_MOUSE: String = "Ты мышка — беги! Ещё %d с"   # i18n: таблица
## Огненное зелье в лапе и саламандра в лаве (ADR-029 § 14): как пить, сколько ещё, куда плыть.
const HINT_FIRE_POTION: String = "ПКМ — выпить зелье: лава не будет жечься"   # i18n: таблица
const TOUCH_FIRE_POTION: String = "Тапни — выпить зелье: лава не будет жечься"   # i18n: таблица
const HINT_SALAMANDER: String = "Ты саламандра — лава не жжётся! Ещё %d с"   # i18n: таблица
const HINT_SALAMANDER_HOT: String = "Зелье кончилось — всплывай из лавы"   # i18n: таблица
## Ледяное зелье в лапе и пингвин в воде (ADR-029 § 15): как пить, сколько ещё, что делать.
const HINT_ICE_POTION: String = "ПКМ — выпить зелье: нырнёшь подо лёд"   # i18n: таблица
const TOUCH_ICE_POTION: String = "Тапни — выпить зелье: нырнёшь подо лёд"   # i18n: таблица
const HINT_PENGUIN: String = "Ты пингвин — под водой воздух не кончается! Ещё %d с"   # i18n: таблица
const HINT_PENGUIN_WET: String = "Зелье кончилось — всплывай, воздуха хватит"   # i18n: таблица
## Горное зелье в лапе и крот (ADR-029 § 16): как пить и сколько ещё чуять руду.
const HINT_MOUNTAIN_POTION: String = "ПКМ — выпить зелье: почуешь руду сквозь камень"   # i18n: таблица
const TOUCH_MOUNTAIN_POTION: String = "Тапни — выпить зелье: почуешь руду сквозь камень"   # i18n: таблица
const HINT_MOLE: String = "Ты крот — руда видна сквозь камень! Ещё %d с"   # i18n: таблица
## Грибное зелье в лапе и улитка (ADR-029 § 17): как пить и сколько ещё ползать.
const HINT_MUSHROOM_POTION: String = "ПКМ — выпить зелье: поползёшь по стенам и потолку"   # i18n: таблица
const TOUCH_MUSHROOM_POTION: String = "Тапни — выпить зелье: поползёшь по стенам и потолку"   # i18n: таблица
const HINT_SNAIL: String = "Ты улитка — ползи в стену и по потолку! Ещё %d с"   # i18n: таблица
## Городское зелье в лапе и мячик (ADR-029 § 18): как пить, как скакать и сколько ещё.
const HINT_CITY_POTION: String = "ПКМ — выпить зелье: поскачешь мячиком"   # i18n: таблица
const TOUCH_CITY_POTION: String = "Тапни — выпить зелье: поскачешь мячиком"   # i18n: таблица
const HINT_BALL_CAT: String = "Ты мячик — скачи! Пробел — выше, S — катиться. Ещё %d с"   # i18n: таблица
const TOUCH_BALL_CAT: String = "Ты мячик — скачи! «Прыжок» — выше, вниз — катиться. Ещё %d с"   # i18n: таблица
## Зелье кончилось, а котику тут тесно (ADR-029, этап К2): мышка ждёт простора.
const HINT_MOUSE_TIGHT: String = "Котику тут тесно: выберись на простор"   # i18n: таблица
## Ближе этого котик-ниндзя «рядом», px: чуть дальше, чем он держится от героя.
const NINJA_HINT_REACH: float = 260.0
## Плашка «Забрать» на телефоне — кнопка: место под значок слева от подписи, px.
const PICK_ICON: float = 12.0
## Сколько кусков подсказки постройки идёт хвостом кнопки «Забрать» на телефоне (touch_tail).
const TOUCH_TAIL_PARTS: int = 2
## Начало плашки «Забрать: Имя» (её собирает _touch_hint из «[X] — забрать: Имя»).
# TRANSLATORS: начало кнопки «Забрать: Зеркало» на плашке телефона — должно начинаться со слова кнопки «Забрать» (контекст «плашка»)
const PICK_NAMED: String = "Забрать: "   # i18n: таблица
## На сколько px кнопка «Забрать» ловит палец выше и ниже своей строки (pickup_plate_near).
const PICK_SLOP: float = 6.0
const HINT_BURNER_FUEL: String = "[E] — загрузить топливо в горелку"   # i18n: таблица
## Своя горелка и топливо в лапе: E — в топку, [X] — забрать. Раньше плашка в этот момент
## говорила «[E] — рубильник», хотя E загружает топливо.
const HINT_BURNER_FUEL_PICK: String = "[E] — топливо в горелку · [X] — забрать"   # i18n: таблица
## В топке другое топливо: E его заменит (Burner._swap_fuel) — и сразу видно, каким станет луч.
const HINT_BURNER_SWAP: String = "[E] — сменить топливо: будет %s луч"   # i18n: таблица
const HINT_PICKUP_TAIL: String = " · [X] — забрать"   # i18n: таблица
## Коротко: прежняя строка («рубильник горелки (вкл/выкл) · топливо в руке + [E] — топка»)
## не влезала в плашку и обрывалась на «т…». Про топливо говорит HINT_BURNER_FUEL — она
## встаёт на это место сама, едва топливо окажется в лапе.
const HINT_BURNER_SWITCH: String = "[E] — включить или выключить горелку"   # i18n: таблица
const HINT_ACCUMULATOR: String = "[E] — накопитель: копить / отдавать"   # i18n: таблица
## Явный забор: [X] на ПК, тап по этой плашке на телефоне. Не ЛКМ и не тап по миру.
const HINT_PICKUP: String = "[X] — забрать: %s"   # i18n: таблица
const HINT_PICKUP_BURNER: String = "[X] — забрать горелку · [E] — рубильник"   # i18n: таблица
## После забора предмет в руке: куда его ставить. Ставит ПКМ, не ЛКМ.
const HINT_PLACE: String = "ПКМ — поставить"   # i18n: таблица
## Курсор на свободной клетке призрака схемы: ПКМ сам возьмёт нужный блок.
const HINT_GHOST: String = "ПКМ — поставить по схеме: %s"   # i18n: таблица
const TOUCH_PICKUP_BURNER: String = "Забрать горелку"   # i18n: таблица
const TOUCH_PLACE: String = "Тапни клетку — поставить"   # i18n: таблица
const TOUCH_BURNER_FUEL: String = "Забрать · Тап — топка"   # i18n: таблица
const TOUCH_BURNER_SWITCH: String = "Забрать горелку · Тап — рубильник"   # i18n: таблица
const TOUCH_BURNER_SWAP: String = "Забрать · Тап — сменить топливо"   # i18n: таблица

## Одна строка в нижней плашке на телефоне, пока игрок не начал действовать.
## CONTROLS_TOUCH на экране больше не рисуется — три строки закрывали карточку.
## Подсказка приходит уже на языке игрока: сверяют её с переводом ключей (_touch_short).
# i18n: таблица
const TOUCH_HINTS: Dictionary = {
	HINT_TERMINAL: "[E] — прочитать терминал",
	HINT_BEACON: "[E] — запустить ядро",
	HINT_BEACON_WAIT: "Рано запускать",
	HINT_BEACON_ARCS: "Не хватает дуг",
	HINT_BEACON_HOLD: "Отсчёт идёт",
	HINT_CHEST: "[E] — открыть сундук",
	HINT_BURNER_FUEL: TOUCH_BURNER_FUEL,
	HINT_BURNER_FUEL_PICK: TOUCH_BURNER_FUEL,
	HINT_BURNER_SWITCH: TOUCH_BURNER_SWITCH,
	HINT_PICKUP_BURNER: TOUCH_PICKUP_BURNER,
	HINT_PICKUP_SIREN: TOUCH_PICKUP_SIREN,
	HINT_CHEST_PICKUP: TOUCH_CHEST_PICKUP,
	HINT_PICKUP_CORE: TOUCH_PICKUP_CORE,
	HINT_PLACE: TOUCH_PLACE,
	HINT_NINJA: TOUCH_NINJA,
	HINT_THROW: TOUCH_THROW,
	HINT_ACCUMULATOR: "[E] — накопитель",
	HINT_REPAIR: "[E] — починить",
	HINT_LOAD: "[E] — загрузить",
	HINT_SIREN: "[E] — сирену",
	HINT_LENS: "[E] — линзу",
	HINT_PHAROS: "Тап — прожектор",
	HINT_HOLE: HINT_HOLE_TOUCH,
	HINT_SPORE_BED: "[E] — волокно",
	HINT_PRESS: "Тап E — забрать панели",
	HINT_ELYTRA: "Прыжок в воздухе — элитры",
	HINT_GLIDE: "Джойстик вверх/вниз — высота · прыжок — сложить",
	HINT_SWIM: "Джойстик вверх — всплыть · вниз — нырнуть",
	HINT_LIANA: "Джойстик вверх и вниз — лезть · прыжок — слезть",
	HINT_GLIDE_FW: "«Ракета» — вверх! · джойстик — нос · прыжок — сложить",
	HINT_FW_TAKEOFF: "«Ракета» — взлететь",
	HINT_FW_SALUTE: "«Ракета» — салют!",
	HINT_BED: "Тап E — поспать на лежанке",
	HINT_FOUNTAIN: "Тап E — попить · с цветком — желание",
	HINT_FOUNTAIN_WISH: "Тап E — бросить цветок: желание",
	HINT_BED_PICKUP: TOUCH_BED_PICKUP,
	HINT_TIRED: "Котик устал — пора спать: лежанка или домик",
	HINT_SHAPE: "Тапни снег — сменить форму: горка, полублок",
	HINT_SHAPE_SNOW: "Шейпер лепит снег: тапни снежный блок",
	HINT_RIDE: "Катись с горки! Джойстик вниз — тормоз",
	HINT_RIDE_SNOW: "Санки едут по снегу — найди горку",
	HINT_CABLE: "Трос: [E] у опоры — натянуть канат",
	HINT_GONDOLA_PLACE: "Тапни опору с канатом — повесить гондолу",
	HINT_BUCKET_SCOOP: "Тапни воду — зачерпнуть ведро",
	HINT_BUCKET_POUR: "Тапни клетку — вылить воду",
	HINT_BUCKET_FISH: "Тапни свой пруд — выпустить рыбку",
	HINT_GONDOLA_IN: "[E] — сесть в гондолу",
	HINT_GONDOLA_WAIT: "Гондола едет — подожди у опоры",
	HINT_GONDOLA_OUT: "[E] — выйти · прыжок — выпрыгнуть",
	HINT_GONDOLA_RIDE: "Гондола едет… прыжок — выпрыгнуть",
}

## Слова клавиатуры и мыши в ленте — пальцу. Сообщение собирает тот, кто считает мир (в сети
## это хост, часто без экрана), а читает игрок со своего устройства — поэтому меняем при
## показе, у себя. [как написано, как сказать на телефоне]; порядок важен: длинное раньше.
# i18n: таблица
const TOUCH_NOTE_WORDS: Array = [
	["Посади семечко (ПКМ)", "Посади семечко: возьми его в лапу и тапни по траве"],
	["Ешь (ПКМ)", "Ешь: возьми в лапу и тапни"],
	["нажми пробел ещё раз — полетишь. W — вверх, S — пике",
			"нажми «прыжок» ещё раз — полетишь. Джойстик вверх — выше, вниз — пике"],
	["Пробел в воздухе", "«Прыжок» в воздухе"],
	["пробел — выпрыгнуть", "«прыжок» — выпрыгнуть"],
	["Пробел — выпрыгнуть", "«Прыжок» — выпрыгнуть"],
	["ПКМ гондолой у опоры", "тапни гондолой по опоре"],
	["ПКМ ею у опоры", "тапни ею по опоре"],
	# Клавиши в скобках и в репликах: на телефоне у каждой своя кнопка — её и называем.
	[" (F9 — загрузить)", ""],
	["(J → ", "(«журнал» → "],
	[" (J)", " — кнопка «журнал»"],
	["Открой рюкзак (Tab)", "Открой рюкзак"],
	["Импульс (Q)", "Кнопка «импульс»"],
	["клавишей X", "кнопкой «забрать»"],
	["держи W", "веди джойстик вверх"],
	# Улитка и мячик (ADR-029 § 17–18): объявление и шаги карточки в журнале.
	["держи пробел — выше, S — катится", "держи «прыжок» — выше, джойстик вниз — катится"],
	["S — отцепиться", "Джойстик вниз — отцепиться"],
	["выше, S — сесть", "выше, джойстик вниз — сесть"],
	["наведи на опору", "тапни по опоре"],
	["наведи на воду", "тапни по воде"],
	["Щёлкай по ней", "Тапай по ней"],
	["Щёлкни по зеркалу правой кнопкой мыши", "Тапни зеркало"],
	# Тетрадь схем: правой кнопки у пальца нет — постройку крутит тап в режиме «строить».
	["(ПКМ поворачивает)", "(поворачивает тап в режиме «строить»)"],
	["ПКМ по мигалке", "Тап по мигалке в режиме «строить»"],
	["ПКМ по пианино", "Тап в режиме «строить» по пианино"],
	["(ПКМ — куда)", "(куда — тап в режиме «строить»)"],
	["к двери (ПКМ)", "к двери (тап в режиме «строить»)"],
]
## То же для нижней плашки — подсказки, которые собирают сами постройки и домики.
# i18n: таблица
const TOUCH_HINT_WORDS: Array = [
	["W / S — лезть по лесенке", "Джойстик вверх и вниз — лезть по лесенке"],
	["ПКМ гондолой у опоры — повесить", "тапни гондолой по опоре"],
]

# i18n: таблица
const INTRO_LINES: Array = [
	"Джойстик — идти",
	"Тап — копать",
	"Тап по сундуку — открыть",
	"«меню» — пауза",
]
const INTRO_STEP: float = 5.0
const INTRO_TIME: float = 20.0
## Подсказка управления картинками клавиш (ADR-005 § 8.2: кнопка — картинкой, не словом):
## два ряда по четыре, только главное. [надпись на клавише, что делает]. «@L» / «@R» / «@W» —
## картинка мыши с подсвеченной левой кнопкой, правой или колесом (слово «ЛКМ» ребёнок не
## знает). Импульса здесь нет: его клавиша написана на самой полоске «ИМПУЛЬС [Q]», а вот
## как взять в лапу другую вещь, не было сказано нигде. Все клавиши — пауза, «Управление».
## Надписи и подписи переводит _shown_caps при показе.
# i18n: таблица
const CONTROLS_CAPS: Array = [
	[["A  D", "идти"], ["ПРОБЕЛ", "прыжок"], ["@L", "копать"], ["@R", "поставить"]],
	[["E", "действие"], ["TAB", "рюкзак"], ["@W", "другая вещь"], ["ESC", "пауза"]],
]
## Третий ряд той же подсказки — только в мастерской (ADR-011): полёт и кнопка времени.
# i18n: таблица
const CONTROLS_CAPS_CREATIVE: Array = [["ПРОБЕЛ ×2", "полёт"], ["W  S", "выше и ниже"], ["T", "время суток"]]


## Ряды подсказки управления для этой игры: в мастерской — с рядом про полёт и время.
static func controls_caps() -> Array:
	if not Game.creative:
		return CONTROLS_CAPS
	var out: Array = CONTROLS_CAPS.duplicate()
	out.append(CONTROLS_CAPS_CREATIVE)
	return out


## Те же ряды на языке игрока: надписи клавиш («ПРОБЕЛ» — «SPACE») и подписи.
static func _shown_caps() -> Array:
	var out: Array = []
	for row in controls_caps():
		var shown: Array = []
		for it in row:
			shown.append([Tr.s(String(it[0])), Tr.s(String(it[1]))])
		out.append(shown)
	return out
## Плашка «Новый цвет!» (ADR-005 § 13): первый раз за игру луч нового цвета — праздник
## и одна строка, что этот цвет делает. Так ребёнок сам собирает таблицу цветов § 5.
const DISC_SEC: float = 4.0
## Порядок, если в кадре сразу несколько новых: основные, потом смеси, белый.
const DISC_ORDER: Array[int] = [1, 2, 4, 3, 6, 5, 7]
# i18n: таблица
const DISC_TEXT: Dictionary = {
	1: "Маяк под красным жжёт теней",
	2: "Маяк под зелёным чинит постройки",
	4: "Маяк под синим морозит теней",
	3: "Маяк под жёлтым светит ярко — эхо уходит",
	6: "Маяк под голубым ставит купол-щит",
	5: "Маяк под пурпурным манит рой к себе",
	7: "Белый показывает руду сквозь стены",
}
## Сколько секунд забега видна подсказка управления (последние 6 — затухает).
const CONTROLS_SEC: float = 22.0
## Яма глубже прыжка (присоски скафандра, плейтест): как вылезти. Телефон — TOUCH_HINTS.
const HINT_HOLE: String = "Прижмись к стене и держи прыжок — вылезешь"   # i18n: таблица
const HINT_HOLE_TOUCH: String = "Джойстик вверх и к стене — вылезешь"   # i18n: таблица
const HINT_REPAIR: String = "Удерживай [E] с камнем или хламом"   # i18n: таблица
const HINT_LOAD: String = "[E] — загрузить в постройку"   # i18n: таблица
## Хвост подсказки: к своему действию E машины добавляется разбор.
const HINT_DISMANTLE_TAIL: String = " · удерживать [E] — разобрать"   # i18n: таблица
## Сирена (#172): не больше шести слов — ребёнок читает кнопку, не абзац.
const HINT_SIREN: String = "[E] — включить сирену"   # i18n: таблица
## Сирену и ядро тоже забирают. Раньше их строка звала только E, и на телефоне
## (там нет [X]) поставленную не туда сирену или ядро было не снять. Не длиннее
## 6 слов (сценарий siren): E — первым, это главное дело у сирены.
const HINT_PICKUP_SIREN: String = "[E] — сирена · [X] забрать"   # i18n: таблица
const TOUCH_PICKUP_SIREN: String = "Забрать сирену · [E] — сирена"   # i18n: таблица
## Ядро — только пока дуг мало: готовое к запуску ядро плашка не забирает, иначе
## тап по ней в миг запуска снял бы ядро вместо передачи.
const HINT_PICKUP_CORE: String = "Мало дуг · [X] забрать ядро"   # i18n: таблица
const TOUCH_PICKUP_CORE: String = "Забрать ядро · мало дуг"   # i18n: таблица
## По этим словам плашка узнаёт подсказку следующей дуги (Game.core_arc_hint: «Зелёная дуга: …»).
# TRANSLATORS: по этим словам плашка узнаёт подсказку дуги ядра «Зелёная дуга: луч горелки…» — переводите так же, как в той строке, с пробелами по краям (и когда «дуга» в переводе — первое слово)
const CORE_ARC_MARK: String = " дуга: "   # i18n: таблица
const HINT_LENS: String = "[E] — вставить линзу"   # i18n: таблица
## Рубильник жёлтого маяка (#311). Линза — отдельная строка HINT_LENS.
const HINT_PHAROS: String = "[E] — прожектор"   # i18n: таблица
const HINT_SPORE_BED: String = "[E] — забрать волокно"   # i18n: таблица
const HINT_PRESS: String = "[E] — забрать панели"   # i18n: таблица
## Житель Мурграда рядом (docs/cats.md).
const HINT_TALK: String = "[E] — поговорить: %s"   # i18n: таблица
const HINT_GRAVE: String = "[E] — прочитать: могилка %s"   # i18n: таблица
const HINT_GRAVE_FLOWER: String = "[E] — положить цветок: %s"   # i18n: таблица
const HINT_GIANT_PET: String = "[E] — погладить Большого Мура"   # i18n: таблица
## Мячик (ADR-022): рядом с ним E — забрать. Пинают его без клавиш: набежал — пнул.
const HINT_BALL: String = "[E] — забрать мячик"   # i18n: таблица
const HINT_BELL: String = "[E] — позвонить в колокольчик"   # i18n: таблица
const HINT_GIANT_FEED: String = "[E] — угостить Большого Мура: помириться"   # i18n: таблица
## Коротко: прежняя строка («…Возьми в руку вишню, яблоко или кокос — и E») в плашку не входила.
const HINT_GIANT_ANGRY: String = "Мур сердится! Возьми вишню, яблоко или кокос — и [E]"   # i18n: таблица
## Дикий червь рядом, лакомство в лапе (docs/worms.md): сколько сердечек уже есть.
const HINT_WORM_FEED: String = "[E] — угостить червя: сердечек %d из %d"   # i18n: таблица
## Домик: у двери снаружи — в гости (или домой), внутри — выйти.
const HINT_HOUSE_IN: String = "[E] — в гости: %s"   # i18n: таблица
## Сруб кузнеца в Снегу: у него лавка курорта (HouseInterior.snow_shop, ADR-020 § 6).
const HINT_HOUSE_SHOP: String = "[E] — в гости: %s, у него лавка"   # i18n: таблица
const HINT_HOUSE_HOME: String = "[E] — домой"   # i18n: таблица
const HINT_TOWN_HOUSE: String = "[E] — в гости к горожанину"   # i18n: таблица
const HINT_BAKERY: String = "[E] — в пекарню: испечь вишнёвый пирог"   # i18n: таблица
const HINT_HOUSE_OUT: String = "[E] — выйти из домика"   # i18n: таблица
const HINT_PLANT: String = "ПКМ — посадить семечко (трава, земля; пальма — песок)"   # i18n: таблица
const HINT_CATCH: String = "[E] — поймать %s"   # i18n: таблица
const HINT_SWIM: String = "W / пробел — плыть вверх · S — нырнуть · следи за пузырьками"   # i18n: таблица
const HINT_LIANA: String = "W / S — лезть по лиане · пробел — спрыгнуть"   # i18n: таблица
## Растения: потрясти дерево, сорвать цветы; плод в руке — съесть.
const HINT_SHAKE: String = "[E] — потрясти: %s"   # i18n: таблица
const HINT_PICK: String = "[E] — сорвать цветы"   # i18n: таблица
const HINT_RIPENING: String = "%s: плоды ещё зреют"   # i18n: таблица
## Белка на ели Ёлочного леса (#1245): шишка в лапе — угостить; без шишки — потрясти, и кто живёт.
const HINT_SQUIRREL: String = "[E] — угостить белку шишкой"   # i18n: таблица
const HINT_SQUIRREL_SHAKE: String = "[E] — потрясти ель · белка ждёт шишку"   # i18n: таблица
## Каучуковое дерево (docs/rubber.md): сок из плошки собирают, а не трясут.
const HINT_TAP: String = "[E] — собрать сок: %s"   # i18n: таблица
const HINT_SAP: String = "%s: сок ещё набегает"   # i18n: таблица
## Колоски и гнездо пыхтунов (docs/cats.md): что сделает E и чего ждать — слова вида растения.
const HINT_PLANT_PICK: String = "[E] — %s"
const HINT_PLANT_WAIT: String = "%s: %s"
const HINT_GROWING: String = "%s растёт: %d %%"   # i18n: таблица
const HINT_CHOP_TAIL: String = " · ЛКМ — срубить"   # i18n: таблица
const HINT_EAT: String = "ПКМ — съесть"   # i18n: таблица
## Горнолыжный курорт (docs/ski.md).
const HINT_SHAPE: String = "ПКМ — лепить снег: горка вправо → влево → полублок → блок"   # i18n: таблица
const HINT_SHAPE_SNOW: String = "Шейпер лепит снег: наведи на снежный блок или снег"   # i18n: таблица
const HINT_RIDE: String = "Катись с горки! A / D — толкаться · S — тормоз"   # i18n: таблица
const HINT_RIDE_SNOW: String = "Санки, лыжи и доска едут по снегу — найди снежную горку"   # i18n: таблица
## Канатка (docs/ski.md, пакет 2).
const HINT_CABLE: String = "Трос: [E] по опоре — натянуть канат к ближайшей опоре"   # i18n: таблица
const HINT_GONDOLA_PLACE: String = "ПКМ по опоре с канатом — повесить гондолу"   # i18n: таблица
## Ведро (свой пруд, docs/workers.md § 4): пустое черпает, полное льёт, с рыбкой — выпускает.
const HINT_BUCKET_SCOOP: String = "ПКМ по воде — зачерпнуть ведро"   # i18n: таблица
const HINT_BUCKET_POUR: String = "ПКМ — вылить воду в клетку"   # i18n: таблица
const HINT_BUCKET_FISH: String = "ПКМ по своему пруду — выпустить рыбку"   # i18n: таблица
const HINT_GONDOLA_IN: String = "[E] — сесть в гондолу"   # i18n: таблица
const HINT_GONDOLA_WAIT: String = "Гондола едет — подожди у опоры"   # i18n: таблица
const HINT_GONDOLA_OUT: String = "[E] — выйти · пробел — выпрыгнуть"   # i18n: таблица
const HINT_GONDOLA_RIDE: String = "Гондола едет… пробел — выпрыгнуть"   # i18n: таблица
## Элитры: в падении — как раскрыть, в полёте — как править.
const HINT_ELYTRA: String = "[Пробел] в воздухе — раскрыть элитры"   # i18n: таблица
const HINT_GLIDE: String = "[W] — вверх · [S] — пике · [Пробел] — сложить"   # i18n: таблица
## Полоса усталости на ПК: когда видна. Клиент копит её не сам — видна всегда, у хоста
## своя настройка; в одиночной — пока усталость включена (настройка, правило мира).
func rest_shown() -> bool:
	return player != null and (Net.is_client() or Game.fatigue_on())


## Полоса «УСТАЛОСТЬ»: луна, заливка (голубая → сиреневая → красная к пределу).
func _draw_rest(r: Rect2, font: Font, fs: int) -> void:
	draw_rect(r, C_PLATE)
	var frac: float = clampf(player.fatigue / Balance.FATIGUE_MAX, 0.0, 1.0)
	var col: Color = C_REST.lerp(C_REST_HI, clampf((frac - 0.4) / 0.4, 0.0, 1.0))
	if player.fatigue >= Balance.FATIGUE_EXHAUSTED:
		col = C_DANGER
	var fill: Rect2 = Rect2(r.position + Vector2(2, 2), Vector2((r.size.x - 4.0) * frac, r.size.y - 4.0))
	draw_rect(fill, Color(col, 0.75))
	draw_rect(Rect2(fill.position, Vector2(fill.size.x, 2.0)), Color(col.lightened(0.3), 0.8))
	draw_rect(r, Color(C_LINE, 0.35), false, 1.0)
	# Месяц: круг и «откушенный» круг. Под ним — тёмный кружок: на заливке полосы «откус»
	# цветом плашки превращался в тёмное пятно рядом с месяцем, и месяц переставал читаться.
	var mc: Vector2 = r.position + Vector2(12.0, r.size.y * 0.5)
	draw_circle(mc, 8.5, C_REST_BADGE)
	draw_circle(mc, 6.0, Color("#FFE9A8"))
	draw_circle(mc + Vector2(3.0, -2.0), 5.0, C_REST_BADGE)
	var label: String = tr("СОН Zz") if player.sleeping else tr("УСТАЛОСТЬ")
	_text_outlined(font, r.position + Vector2(22, 17), label, fs, Color(C_LINE, 0.95))


## Затемнение сна и надпись посередине: «Zzz… котик спит», отдых и как проснуться.
func _draw_sleep_overlay(font: Font, w: float, h: float) -> void:
	if player == null or not player.sleeping:
		return
	var k: float = clampf(player.sleep_anim, 0.0, 1.0)
	draw_rect(Rect2(0, 0, w, h), Color(0.04, 0.02, 0.10, 0.42 * k))
	var fb: int = UI.FONT["title"]
	var title: String = tr("Zzz… котик спит")
	var tw: float = _tw(title, fb)
	_text_outlined(font, Vector2((w - tw) * 0.5, h * 0.36), title, fb, Color(0.86, 0.88, 1.0))
	var rest: float = 1.0 - player.fatigue / Balance.FATIGUE_MAX
	var line: String
	if player.sleep_bed:
		var how: String = tr("прыжок") if UI.touch_on else tr("пробел")
		line = tr("Отдых %d %% · %s — проснуться") % [int(rest * 100.0), how]
	else:
		var span: float = Balance.FATIGUE_MAX - Balance.SLEEP_GROUND_WAKE
		var got: float = clampf((Balance.FATIGUE_MAX - player.fatigue) / span, 0.0, 1.0)
		line = tr("Свалился с ног… сил набирается: %d %%") % int(got * 100.0)
	var fs: int = UI.FONT["body"]
	var lw: float = _tw(line, fs)
	_text_outlined(font, Vector2((w - lw) * 0.5, h * 0.36 + 30.0), line, fs, Color(C_LINE, 0.9))


## Фонтан желаний Мурграда.
const HINT_FOUNTAIN: String = "[E] — попить из фонтана · с цветком в руке — желание"   # i18n: таблица
const HINT_FOUNTAIN_WISH: String = "[E] — бросить цветок в фонтан и загадать желание"   # i18n: таблица
## Лежанка (усталость и сон).
const HINT_BED: String = "[E] — поспать на лежанке"   # i18n: таблица
const HINT_BED_PICKUP: String = "[E] — поспать на лежанке · [X] — забрать"   # i18n: таблица
## Телефон: плашка забирает лежанку, спать — кнопка [E]. Раньше плашка у лежанки звала
## только спать, и забрать её можно было лишь отойдя на две клетки и тапнув по ней.
const TOUCH_BED_PICKUP: String = "Забрать лежанку · [E] — спать"   # i18n: таблица
const HINT_TIRED: String = "Котик устал — пора спать: лежанка [E] или домик"   # i18n: таблица
const HINT_SLEEPY: String = "Котик засыпает на ходу! Скорее на лежанку"   # i18n: таблица
## Фейерверк в рюкзаке: в полёте — рывок, на земле с элитрами — взлёт, без элитр — салют.
const HINT_GLIDE_FW: String = "[F] — фейерверк: вверх! · [W]/[S] — нос · [Пробел] — сложить"   # i18n: таблица
const HINT_FW_TAKEOFF: String = "[F] — взлететь на фейерверке"   # i18n: таблица
const HINT_FW_SALUTE: String = "[F] или ПКМ — салют!"   # i18n: таблица

## Цепочка обучения: шаги по порядку, DONE — пройдена (строка скрыта).
enum Tut { DIG, CRAFT, PLACE, TERMINAL, DONE }
## Горелка — рецепт db.gd: 4 камня и 2 глины. Шаг «копай» считает оба (раньше —
## 6 хлама от снятой ТЭЦ: ребёнок с готовым набором копал лишний хлам).
const TUT_STONE: int = 4
const TUT_CLAY: int = 2
## Номер шага на плашке «N/4».
const TUT_NUM: Dictionary = {Tut.DIG: 1, Tut.CRAFT: 2, Tut.PLACE: 3, Tut.TERMINAL: 4}

# ---------------------------------- КАРТОЧКА «СЕЙЧАС» / ОБУЧЕНИЕ (читают сценарии)
## Этап цели (1..3). Старые поля трекера больше не рисуются — их читает замер сети.
var tracker_stage: int = 1
var tracker_title: String = ""
var tracker_detail: String = ""
## Глава кампании (ADR-004): остальные задачи этапа. Карточка их не перечисляет.
var mission_lines: Array[String] = []
## Карточка «Сейчас»: одна невыполненная цель. card_text — ≤ 6 слов; card_icon —
## IDs.I или −1 (пиктограмма этапа); card_at — мировая точка или INF.
var card_text: String = ""
## Карточка зовёт сделать вещь («Сделай горелку»): тап по ней открывает рецепт.
var _card_recipe: bool = false
## Съёмка (харнесс, setup.quiet_card): карточка «Сейчас» и строка её шага над
## хотбаром не рисуются — кадр чище.
var quiet_card: bool = false
var card_have: int = 0
var card_need: int = 0
var card_icon: int = -1
var card_at: Vector2 = Vector2.INF
var _voyage_card_active: bool = false
var _voyage_counter: String = ""
## Подсказка-картинка главы 6: три смеси (R+G, G+B, R+B) под заголовком.
var card_mix: bool = false
## Маркер на экране: false — цели нет или она за кадром (тогда стрелка).
var card_mark_on: bool = false
## Камера показывает цель ещё столько секунд (клик по карточке).
var card_look_left: float = 0.0
## Цепочка новичка (C3, #317). Одна ближайшая строка, не счётчик шагов.
## guide_step — факт мира; guide_pause — почему грядка стоит.
var guide_step: int = 0
var _guide_collector_at := Vector2.INF
var _guide_work = null
var guide_line: String = ""
var guide_plate: String = ""
var guide_pause: String = ""
var _raid_note_until: float = 0.0
## Кнопки карточки. Не TouchControls: раскладка боя их не знает.
var _guide_hide: Control = null
var _guide_help: Control = null
## Куда вернуть камеру после показа цели (смещение от героя).
var _card_cam_back: Vector2 = Vector2.ZERO
## Куда держать камеру, пока идёт показ. Сглаживание каждый кадр тянет к нулю.
var _card_cam_aim: Vector2 = Vector2.ZERO
var _card_looking: bool = false
## Шаг цепочки обучения (Tut) и его строка ("" — цепочка пройдена).
var tutorial_step: int = Tut.DIG
var tutorial_text: String = ""
## Секунд до ночи (целые, вверх) в сумерках; -1 — не сумерки.
var night_countdown: int = -1
var _countdown_font: int = 18

# ---------------------------------------------- СЧЁТЧИКИ (для замеров)
## Время в _process и всех _draw слоёв HUD, мкс (tools/hud_probe.gd).
var stat_us: int = 0
var stat_frames: int = 0
## Сколько раз перерисованы слои: основной, миникарта, прицел.
var stat_redraws: int = 0
var stat_map_redraws: int = 0
var stat_map_bakes: int = 0
## Разбивка stat_us для hud_probe: миникарта (_update_map + слой) и подсказки,
## трекер, обучение, выбор генератора.
var stat_map_us: int = 0
var stat_hint_us: int = 0
## Сколько вентиляций, решёток и терминалов руин нарисовано на миникарте в последний раз.
## Терминал руины рисуется, только если его клетка уже открыта туманом.
var stat_map_vents: int = 0
var stat_map_grates: int = 0
## Рамка интерактива на экране (пустая — объекта рядом нет). Читают сценарии.
var mark_rect: Rect2i = Rect2i()
## Доля удержания, нарисованная последний раз: перерисовываем рамку, только
## когда полоса заметно изменилась (иначе — перерисовка с текстом каждый кадр).
var _mark_progress: float = -1.0

# ------------------------------------------------------------ ВНУТРЕННЕЕ
## Предпросмотр стройки: призрак блока и пунктир луча (BuildFx, в мире).
const BUILD_FX: Script = preload("res://scripts/ui/build_fx.gd")
var _build_fx: Node2D = null
## Рамки и линии хозяйства по наведению (FarmLinks, в мире; ADR-007, этап 0).
const FARM_LINKS: Script = preload("res://scripts/ui/farm_links.gd")
var _farm_links: Node2D = null
## «Новый цвет!»: найденные цвета (бит 1 << маска), что показываем и сколько ещё.
var colors_seen: int = 0
var disc_color: int = 0
var disc_t: float = 0.0
var _disc_check: float = 0.0
var _cross: Control = null
var _card_hit: Control = null   ## кликабельная карточка «Сейчас»
var _tc: Node = null   ## TouchControls (без типа — цикл зависимостей)
var _map: Control = null
var _mark: Control = null
## Рамка цели в мире (#211): CanvasLayer HUD не едет за камерой, а экранный
## прямоугольник, посчитанный в _process, отстаёт на кадр — сглаживание камеры
## пишет canvas transform после idle. Слой в мировых px двигает сам рендер.
var _world_mark: Node2D = null
## Объект, с которым можно взаимодействовать (мировые px; пустой — нет).
var _hint_target: Rect2 = Rect2()
var _map_img: Image = null
var _map_tex: ImageTexture = null
var _map_sig: PackedInt32Array = PackedInt32Array()
var _map_check_t: float = 0.0
var _map_dot: Vector2i = Vector2i(-9999, -9999)
var _map_raid: Vector2i = Vector2i(-1, -1)
var _map_rect: Rect2 = Rect2()
var _fog_img: Image = null
var _fog_tex: ImageTexture = null
var _fog_dirty: bool = false
var _fog_open: PackedByteArray = PackedByteArray()   # 1 — пиксель тумана открыт
var _mouse: Vector2 = Vector2(-1.0, -1.0)
## Клетка цели карточки и фаза мигания рамки (0/1).
var _card_cell: Vector2i = Vector2i(-9999, -9999)
var _card_blink: int = 0
## Что стрелка цели показывала в прошлый раз: шаги до цели и «под окном».
var _card_dist: int = -1
var _card_covered: bool = false
## Число на нарисованной стрелке цели (−1 — стрелки на экране нет) и её рамка в лог. px:
## сценарии проверяют, что число живое и рамка не лежит на джойстике.
var card_arrow_dist: int = -1
var card_arrow_rect: Rect2 = Rect2()
## Клетка, которую копнёт ЛКМ (рамка), и клетка под курсором, которую копать нельзя (красный
## крест), в экранных px; пустой Rect2i — нет. Рисуются слоем прицела.
var _dig_rect: Rect2i = Rect2i()
var _deny_rect: Rect2i = Rect2i()
var _key: PackedInt32Array = PackedInt32Array()
var _last_key: PackedInt32Array = PackedInt32Array()
var _note_serial: int = 0
var _animating: bool = false
var _hint_hash: int = 0
var _hint_t: float = 0.0
var _hint_pos: Vector2 = Vector2(INF, INF)
var _hint_machines: int = -1
var _hint_cell: Vector2i = Vector2i(-1, -1)   ## клетка под курсором (подсказка зависит от неё)
## Что в лапе (ячейка и вещь): взял другую вещь — подсказка о ней сразу, а не через
## HINT_RECHECK_SEC. Раньше плашка «ПКМ — выпить зелье» появлялась с запаздыванием до 0,25 с.
var _hint_held: int = -1
## Клетка рамки интерактива в мировых px (то, что рисует _world_mark).
var _mark_world: Rect2 = Rect2()
## На сколько px мира клавиша «E» поднята над рамкой: у прилавка над клеткой звёзды, серия
## и прогноз (mark_lift постройки) — плашка встаёт выше них, а не поверх.
var _hint_lift: float = 0.0
var _mark_lift: float = 0.0
## Клавиша над рамкой — та, что сработает: «E» — у цели E; «X» — курсор на своей постройке,
## до которой E не дотягивается или у которой E занята другим: её можно только забрать. Раньше
## там тоже стояла «E» — а E открывала рюкзак (#838). "" — клавиши нет: на телефоне забирает
## плашка «Забрать», и тап по рамке за нажатие E не идёт.
var _hint_key: String = "E"
## Клавиша «W» над лианой: рамка клетки над головой героя, px мира (_liana_key_rect); пустая — нет.
var _liana_key: Rect2 = Rect2()
var _mark_liana: Rect2 = Rect2()
var _mark_key: String = "E"
var _state_t: float = 0.0
var _state_hash: int = 0
var _last_game_time: float = 0.0
var _vent_sig: int = -1
## Вводное обучение на телефоне пройдено: игрок пошёл, копнул или построил,
## либо прошло INTRO_TIME. На ПК не используется.
var _intro_done: bool = false
## Цвета, которые уже горели на маяке в этом забеге (бит = маска Beams).
## Маяк держит один цвет: текущее стекло — не память. Между забегами не живёт.
var _pharos_seen: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_key.resize(KEY_LEN)
	_map = _make_layer(_draw_map_layer)
	_mark = _make_layer(_draw_mark_layer)
	_world_mark = Node2D.new()
	# Выше построек, WorldFX (20) и тумана (30): рамка должна читаться на предмете.
	_world_mark.z_index = 40
	_world_mark.draw.connect(_draw_world_mark)
	# Слой HUD (CanvasLayer) рисует в экранных px и не следует за камерой.
	# Мировой узел кладём в корень вьюпорта: его трансформ — трансформ камеры.
	get_tree().root.add_child.call_deferred(_world_mark)
	tree_exiting.connect(_drop_world_mark)
	_build_fx = BUILD_FX.new()
	get_tree().root.add_child.call_deferred(_build_fx)
	_farm_links = FARM_LINKS.new()
	get_tree().root.add_child.call_deferred(_farm_links)
	colors_seen = Profile.read_colors_seen()
	_cross = _make_layer(_draw_cross_layer)
	_card_hit = Control.new()
	_card_hit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_hit.gui_input.connect(_on_card_input)
	add_child(_card_hit)
	# «Скрыть» на карточке и «?» когда помощь погашена. Не кнопки боя.
	_guide_hide = _guide_button(tr("Скрыть"), _on_guide_hide)
	_guide_help = _guide_button("?", _on_guide_help)
	_guide_help.tooltip_text = "Подсказки по строительству мастерской"
	# Кнопка времени мастерской (ADR-011): значок рисуем сами — солнце, месяц, «стоит».
	_clock_btn = _guide_button("", _on_clock)
	_clock_btn.tooltip_text = "Время суток [T]: идёт само → утро → день → ночь"
	_clock_btn.draw.connect(_draw_clock_btn)
	# «Пройтись котиком» из редактора карты (ADR-011, этап М5): кнопка назад, в редактор.
	_edit_btn = _guide_button("", _on_edit)
	_edit_btn.tooltip_text = "Вернуться в редактор карты [C]"
	_edit_btn.draw.connect(_draw_edit_btn)
	# Колокольчик фармилки (ADR-016, § 5.2, В9а): хозяйство зовёт — значок рисуем сами.
	_bell_btn = _guide_button("", _on_bell)
	_bell_btn.draw.connect(_draw_bell_btn)
	# Значки подарков рассвета (ADR-021, #1267): ряд справа от импульса — рисуем сами.
	_gift_btn = _guide_button("", _on_gift_btn)
	_gift_btn.draw.connect(_draw_gift_btn)
	_map_img = Image.create(MAP_SIZE.x, MAP_SIZE.y, false, Image.FORMAT_RGBA8)
	_map_tex = ImageTexture.create_from_image(_map_img)
	_fog_img = Image.create(MAP_SIZE.x, MAP_SIZE.y, false, Image.FORMAT_RGBA8)
	_fog_tex = ImageTexture.create_from_image(_fog_img)
	_fog_open.resize(MAP_SIZE.x * MAP_SIZE.y)
	World.explored_changed.connect(_on_explored)
	World.explored_reset.connect(_on_explored_reset)
	_on_explored_reset()
	# Смена этапа — пересчитать карточку в этот же кадр.
	Game.objective_changed.connect(_on_state_signal)
	# Копатель сломал решётку — сверить миникарту в этот же кадр.
	World.grate_broken.connect(_on_grate_broken)


## Показать или спрятать HUD целиком. В редакторе карты (ADR-011, этап М5) котика нет —
## его полоски, хотбар, подсказки и рамка цели в мире не нужны: там своя панель (EditorPanel).
## Строки ленты при этом копятся и гаснут как обычно — их рисует панель редактора.
func set_shown(on: bool) -> void:
	visible = on
	if _world_mark != null and is_instance_valid(_world_mark):
		_world_mark.visible = on
	if on:
		_lay_sig = -1
		queue_redraw()


func _on_grate_broken(_cell: Vector2i) -> void:
	_map_check_t = 0.0


func _on_state_signal(_v = null) -> void:
	_state_t = 0.0


func _make_layer(cb: Callable) -> Control:
	var c: Control = Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.draw.connect(cb)
	add_child(c)
	return c


func _process(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	stat_frames += 1
	damage_flash = maxf(0.0, damage_flash - delta * 2.0)
	var fading: bool = false
	# Длинное оповещение, которое ещё не прочитано и не развёрнуто, ждёт своей очереди:
	# его время не идёт. У развёрнутого убывает и «сколько ещё читать».
	var feat: int = _note_featured()
	var i: int = notes.size() - 1
	while i >= 0:
		var need: float = float(notes[i].get("need", 0.0))
		if need > 0.0 and i != feat:
			i -= 1
			continue
		if need > 0.0:
			notes[i]["need"] = need - delta
			if need - delta <= 0.0:
				_note_serial += 1   # очередь сдвинулась: развёрнуто следующее
		notes[i]["ttl"] = float(notes[i]["ttl"]) - delta
		if float(notes[i]["ttl"]) <= 0.0:
			notes.remove_at(i)
		elif float(notes[i]["ttl"]) < 1.5:
			fading = true
		i -= 1
	# Скрытый HUD рисовать незачем; при показе Godot перерисует слои сам.
	if not is_visible_in_tree():
		stat_us += Time.get_ticks_usec() - t0
		return

	var th: int = Time.get_ticks_usec()
	_update_intro()
	_update_hint(delta)
	_update_state(delta)
	_update_mark()
	_update_team(delta)   # СЕТЬ (MP-J): товарищи и маячки
	stat_hint_us += Time.get_ticks_usec() - th

	# Основной слой: каждый кадр — пока идёт анимация (и ещё один кадр после неё),
	# иначе — только при смене ключа.
	if _build_fx != null:
		_build_fx.set("player", player)
	if _farm_links != null:
		_farm_links.set("player", player)
	_update_discovery(delta)
	var wave_on: bool = _wave_banner_on()
	if _wave_arrow_on() and _mark != null:
		_mark.queue_redraw()
	var popping: bool = _update_slot_pop(delta)
	if _bell_swing > 0.0:
		_bell_swing = maxf(0.0, _bell_swing - delta * 1.2)
		if _bell_btn != null:
			_bell_btn.queue_redraw()
	var anim: bool = damage_flash > 0.0 or fading or disc_t > 0.0 or wave_on or popping \
			or (Game.game_time < CONTROLS_SEC and Game.game_time > CONTROLS_SEC - 6.0)
	_fill_key()
	if anim or _animating or _key != _last_key:
		_last_key = _key.duplicate()
		queue_redraw()
	_animating = anim

	var tm: int = Time.get_ticks_usec()
	_update_map(delta)
	stat_map_us += Time.get_ticks_usec() - tm

	var mp: Vector2 = get_viewport().get_mouse_position()
	if mp != _mouse:
		_mouse = mp
		_cross.queue_redraw()
	_update_dig_aim()
	stat_us += Time.get_ticks_usec() - t0


func notify(text: String, color: Color, icon: int = 0) -> void:
	text = device_words(text)
	notes.append({"text": text, "color": color, "ttl": note_ttl(text), "icon": icon, "need": note_need(text)})
	while notes.size() > 6:
		notes.remove_at(0)
	_note_serial += 1


## Поменять слова уведомления, которое ещё на экране: хост поправил реплику чата
## (NetChat._fix). Время показа то же. true — такое уведомление было.
func replace_note(old_text: String, new_text: String) -> bool:
	old_text = device_words(old_text)
	for note in notes:
		if String(note["text"]) == old_text:
			note["text"] = device_words(new_text)
			_note_serial += 1
			return true
	return false


## Убрать все уведомления (новый забег: UI.bind).
func clear_notes() -> void:
	notes.clear()
	_note_serial += 1


## Ключ видимого состояния основного слоя. Значения квантуются до того шага,
## на котором картинка реально меняется (пиксель полоски, шаг часов).
func _fill_key() -> void:
	_key[0] = int(size.x)
	_key[1] = int(size.y)
	_key[2] = _note_serial
	_key[3] = notes.size()
	_key[4] = _hint_hash if Game.raid_phase == 0 else raid_line.hash()
	_key[5] = Game.tasks_done
	_key[6] = Game.tasks_total
	_key[7] = Game.blueprints.size()
	_key[8] = Game.day_number
	_key[9] = int(Game.time_of_day * float(CLOCK_STEPS))
	_key[10] = int(Game.daylight() * 32.0)
	_key[11] = 1 if Game.game_time < 22.0 else 0
	_key[37] = Game.phase_name().hash()
	_key[38] = _state_hash
	night_countdown = _night_countdown()
	_ensure_layout()   # #159: раскладка сменилась (размер, тач-кнопки, строки) — перерисовать
	_key[62] = _lay_sig
	_key[39] = night_countdown
	# Ячейки ключа [41..44] свободны (там был индикатор мощности): они всегда 0.
	_key[40] = 1 if _yard_intro_on() else 0   # показ двора кончился — пора подсказке управления
	_key[45] = 1 if Game.is_night() else 0    # скобки опасности и метка суток (V6)
	# Карточка «Сейчас» (#160): иконка, счётчик и виден ли маркер. Текст — в _state_hash.
	_key[63] = card_icon + (100 if card_mix else 0)
	_key[64] = card_have
	_key[65] = card_need
	_key[66] = 1 if card_mark_on else (2 if card_at != Vector2.INF else 0)
	_key[67] = 1 if UI.blocking() else 0
	_fill_team_key()   # СЕТЬ (MP-J): [46..61]
	if player == null:
		_key[12] = 0
		return
	_key[12] = 1
	var frac: float = clampf(player.hp / player.max_hp(), 0.0, 1.0)
	_key[13] = int(206.0 * frac)
	_key[14] = int(player.hp)
	# Импульс и воздух под водой (пузырьки) — в одном слоте ключа.
	_key[15] = int(148.0 * (1.0 - player.emp_cd / player.emp_max)) + 1000 * int(ceil(player.air * 2.0))
	# Усталость и сон: полоса, затемнение сна и надпись.
	_key[68] = int(player.fatigue)
	_key[69] = (1 if player.sleeping else 0) + (2 if player.sleep_bed else 0) + 4 * int(player.sleep_anim * 8.0)
	_key[16] = player.inv.selected
	for s in 10:
		var st: ItemStack = player.inv.get_slot(s)
		_key[17 + s * 2] = st.id
		_key[18 + s * 2] = st.count
		if Balance.rented(st.id):   # срок проката в ячейке тикает раз в секунду
			_key[18 + s * 2] += 1000 * ceili(float(player.call("rent_seconds", Balance.ski_base(st.id))))


# ------------------------------------------------------------ ПОДСКАЗКИ

func _update_hint(delta: float) -> void:
	_hint_t -= delta
	# Сессия кончилась (выход в меню): герой уже снят со сцены, а HUD ещё живёт кадр —
	# цели E у героя вне дерева не ищем (get_tree() пуст, mp_lobby на CI).
	if player == null or not is_instance_valid(player) or not player.is_inside_tree():
		_set_hint("")
		_hint_target = Rect2()
		return
	var pos: Vector2 = player.global_position
	var st: ItemStack = player.inv.selected_stack()
	var held: int = player.inv.selected * 65536 + (0 if st.is_empty() else st.id)
	if _hint_t > 0.0 and pos.distance_squared_to(_hint_pos) < 0.25 \
			and World.machines.size() == _hint_machines and held == _hint_held \
			and player.building_cell == _hint_cell and not bool(player.get("in_hole")):
		return
	_hint_t = HINT_RECHECK_SEC
	_hint_pos = pos
	_hint_machines = World.machines.size()
	_hint_cell = player.building_cell
	_hint_held = held
	_set_hint(_compute_hint(pos))


## Копает или строит: нижняя плашка мешает и гаснет.
func _player_acting() -> bool:
	if player == null:
		return false
	# building_cell — клетка под прицелом каждый кадр, не «строит». Стройка — удержанный
	# ПКМ (_place_cd > 0), копание — mining_progress.
	return player.mining_progress > 0.0 or player._place_cd > 0.0


## Ввод крутится первые INTRO_TIME секунд, по одной строке. Шаг его
## не гасит: иначе игрок, который сразу пошёл, вводных строк не увидит.
## Копание и стройка тоже не гасят — плашка остаётся, строка просто сменяется.
func _update_intro() -> void:
	if _intro_done or not UI.touch_on:
		return
	if Game.game_time >= INTRO_TIME:
		_intro_done = true


## Индекс вводной строки (0 на ПК и когда ввод уже погас). В ключе раскладки — чтобы
## плашка сменилась, когда строка крутится.
func _intro_index() -> int:
	if not UI.touch_on or _intro_done or Game.game_time >= INTRO_TIME:
		return 0
	if INTRO_STEP <= 0.0:
		return 0
	return int(Game.game_time / INTRO_STEP) % INTRO_LINES.size()


## Строка вводного обучения для нижней плашки или "" — ввод погас.
func _intro_line() -> String:
	if not UI.touch_on or _intro_done or Game.game_time >= INTRO_TIME:
		return ""
	return tr(String(INTRO_LINES[_intro_index()]))


## Заменить в строке слова клавиатуры и мыши словами пальца (таблица — пары «было, стало»).
static func touch_words(text: String, words: Array) -> String:
	# Строка уже на языке игрока (ADR-013, Л1г): слова клавиатуры и мыши ищем в переводе пары.
	# Строка, которая ещё русская, меняется по русской паре — как раньше.
	var shown: bool = Tr.language() != Tr.SOURCE and not _has_cyrillic(text)
	for pair in words:
		var from: String = String(pair[0])
		var to: String = String(pair[1])
		if shown:
			from = Tr.s(from)
			# Пустой замены не переводим: пустая строка в каталоге — его шапка.
			to = Tr.s(to) if to != "" else ""
		if text.contains(from):
			text = text.replace(from, to)
	return text


static var _cyrillic: RegEx = null


static func _has_cyrillic(text: String) -> bool:
	if _cyrillic == null:
		_cyrillic = RegEx.create_from_string("[А-Яа-яЁё]")   # i18n: нет
	return _cyrillic.search(text) != null


## Строка, как её прочтёт игрок за этим устройством: на телефоне — без слов клавиатуры и
## мыши. Для всего, что написано один раз, а читается на разных устройствах: лента,
## подсказка главы (её собирает хост), реплика жителя, шаги тетради схем.
static func device_words(text: String) -> String:
	return touch_words(text, TOUCH_NOTE_WORDS) if UI.touch_on else text


## Короткая строка телефона из TOUCH_HINTS. Подсказка приходит уже на языке игрока, а ключи
## таблицы русские — сверяем с их переводом. Язык меняют в настройках на ходу: тогда таблица
## переводится заново.
var _touch_lang: String = ""
var _touch_tr: Dictionary = {}


func _touch_short(text: String) -> String:
	if _touch_lang != Tr.language():
		_touch_lang = Tr.language()
		_touch_tr.clear()
		for key in TOUCH_HINTS:
			_touch_tr[tr(String(key))] = tr(String(TOUCH_HINTS[key]))
	return String(_touch_tr.get(text, ""))


## Начало шаблона до первой подстановки: по нему узнают строку, собранную из шаблона.
static func _head(template: String) -> String:
	var at: int = template.find("%")
	return template if at < 0 else template.substr(0, at)


## Кнопки мыши так, как их пишут подсказки. По ним (и по клавише [X]) телефон узнаёт строку,
## которую пальцем не выполнить.
# TRANSLATORS: кнопки мыши так, как они стоят в подсказках: «ЛКМ» — click, «ПКМ» — right click
# i18n: таблица
const MOUSE_WORDS: Array = ["ЛКМ", "ПКМ"]


## В строке слова мыши или клавиша [X]. Ищем и русское слово, и его перевод: подсказки HUD
## уже на языке игрока, а подсказки построек пока русские (ADR-013, Л1д).
static func _desktop_only(s: String) -> bool:
	if s.contains("[X]"):
		return true
	var low: String = Tr.lower(s)
	for word in MOUSE_WORDS:
		if low.contains(Tr.lower(String(word))) or low.contains(Tr.lower(Tr.s(String(word)))):
			return true
	return false


## Подсказка следующей дуги ядра (Game.core_arc_hint)? Метка CORE_ARC_MARK — слово с пробелами
## по краям; перед строкой ставим пробел, чтобы метка совпала и там, где «дуга» в переводе —
## первое слово фразы (по-индонезийски «Busur Merah: …», метка « Busur »).
static func is_core_arc_hint(text: String) -> bool:
	return (" " + text).contains(Tr.s(CORE_ARC_MARK))


## Короткая подсказка телефона. hint_text не трогаем — его читают сценарии. Подсказки HUD
## приходят уже на языке игрока (ADR-013, Л1д): шаблоны узнаём по их переводу.
func _touch_hint(text: String) -> String:
	if text == "":
		return ""
	var short: String = _touch_short(text)
	if short != "":
		return short
	text = touch_words(text, TOUCH_HINT_WORDS)
	# «[X] — забрать: Зеркало» → «Забрать: Зеркало». Плашка сама и есть кнопка.
	var pick_head: String = _head(tr(HINT_PICKUP))
	if text.begins_with(pick_head):
		return tr(PICK_NAMED) + text.substr(pick_head.length())
	# Призрак схемы: тап по нему сам ставит нужный блок.
	var ghost_head: String = _head(tr(HINT_GHOST))
	if text.begins_with(ghost_head):
		return tr("Тапни призрак: ") + text.substr(ghost_head.length())
	# Горелка с другим топливом в лапе: тап по ней меняет топливо, плашка — забор.
	if text.begins_with(_head(tr(HINT_BURNER_SWAP))):
		return tr(TOUCH_BURNER_SWAP) if text.ends_with(tr(HINT_PICKUP_TAIL)) else tr("Тап — сменить топливо")
	# Ядро без нужных дуг: на телефоне плашка — кнопка «Забрать», строка короче; какая дуга
	# следующая и как её зажечь, говорит кнопка [E] у ядра.
	if is_core_arc_hint(text):
		return tr(TOUCH_PICKUP_CORE) if text.ends_with(tr(HINT_PICKUP_TAIL)) else tr(String(TOUCH_HINTS[HINT_BEACON_ARCS]))
	# Доска склада: тап по плашке забирает, кнопка [E] открывает склад.
	if text.begins_with(_head(tr(HINT_STORAGE))):
		return tr(TOUCH_STORAGE)
	var s: String = text
	var cut: int = s.find(" · ")
	if cut >= 0:
		s = s.substr(0, cut)
	s = s.replace(" (удерживать 3 с)", "")   # i18n: нет — разбор строки, на экран не идёт
	s = s.replace(" (удерживать)", "")   # i18n: нет — разбор строки, на экран не идёт
	s = s.strip_edges()
	# Десктоп-слова на телефоне невыполнимы: из клавиш там только кнопка [E].
	# Пустая плашка честнее команды, которую нельзя нажать.
	if _desktop_only(s):
		return ""
	return s

func _set_hint(h: String) -> void:
	if h == hint_text:
		return
	hint_text = h
	_hint_hash = h.hash()


func _compute_hint(pos: Vector2) -> String:
	var h: String = _hint_for(pos)
	# Мастерская (ADR-011, этап М3): курсор на луче в пустой клетке — щуп. Он важнее подсказки
	# ближайшей постройки: указали-то не на неё. Рамка цели E при этом не рисуется.
	if Game.creative and not UI.blocking():
		var probe: String = probe_hint()
		if probe != "":
			_hint_target = Rect2()
			_hint_lift = 0.0
			return probe
	return h


## Щуп мастерской: какой луч идёт через клетку под курсором (на телефоне — под последним
## тапом). Тонкий луч огонька годится только для схем, сильный — кормит маяк, грядку и ядро:
## с виду они похожи, а схема из-за этого «не работает». "" — луча в клетке нет.
const HINT_PROBE_THIN: String = "Щуп: %s луч, тонкий — только для схем"   # i18n: таблица
const HINT_PROBE_STRONG: String = "Щуп: %s луч, сильный"   # i18n: таблица


func probe_hint() -> String:
	if player == null or World.beams == null or not player.has_method("_mouse_pos"):
		return ""
	var cell: Vector2i = World.world_to_cell(player._mouse_pos())
	var color: int = World.beams.color_at(cell) & 7
	# Клетка с постройкой говорит о себе сама (её подсказка E), щуп — про луч в воздухе.
	if color == 0 or World.machines.has(cell):
		return ""
	var name: String = Tr.lower(tr(String(Beams.NAME[color])))
	return tr(HINT_PROBE_STRONG if World.beams.strong_cells.has(cell) else HINT_PROBE_THIN) % name


## Дверь дома Города котиков: что за ней — по вывеске (VillageHouse.trade). Жилой дом — в гости.
static func town_door_hint(trade: String) -> String:
	match trade:
		"hall":
			# Пока поручение города не выполнено, дверь говорит, зачем зайти (CityBoard).
			if CityBoard.open():
				return Tr.f("[E] — в ратушу: поручение города — {ask}", {"ask": CityBoard.ask_text()})
			return Tr.s("[E] — в ратушу: зал, кабинет и часы в башне")
		"bank":
			return Tr.s("[E] — в банк: кассир пересчитает твои рыбки")
		"fish":
			return Tr.s("[E] — в рыбную лавку")
		"green":
			return Tr.s("[E] — в зелёную лавку")
		"toys":
			return Tr.s("[E] — в лавку игрушек")
	return Tr.s(HINT_TOWN_HOUSE)


func _hint_for(_pos: Vector2) -> String:
	_hint_target = Rect2()
	_hint_lift = 0.0
	_hint_key = "E"
	_liana_key = _liana_key_rect()
	if player.sleeping:
		return ""   # спит: посередине экрана своя надпись (_draw_sleep_overlay)
	# Птичка (перо ночной птицы, ADR-025): E, двери и вещи молчат — плашка считает секунды.
	if player.is_bird():
		return tr(HINT_BIRD) % ceili(player.bird_t)
	# Мышка (мышиное зелье, ADR-029): то же — лапки малы, плашка считает секунды.
	if player.is_mouse():
		if player.mouse_tight:
			return tr(HINT_MOUSE_TIGHT)
		return tr(HINT_MOUSE) % ceili(player.mouse_t)
	# Улитка (грибное зелье, ADR-029 § 17): лапок нет — плашка считает секунды.
	if player.is_snail():
		return tr(HINT_SNAIL) % ceili(player.snail_t)
	# Мячик (городское зелье, § 18): лапок нет — плашка говорит, как скакать, и считает секунды.
	if player.is_ball():
		return tr(TOUCH_BALL_CAT if UI.touch_on else HINT_BALL_CAT) % ceili(player.ball_t)
	# В гостях — своя карта домика: дверь, вещи, лесенка, хозяин.
	if player.house != null and is_instance_valid(player.house) and player.house.interior != null:
		var ih: String = player.house.interior.hint_at(player.global_position)
		if ih != "":
			return ih
		var host: Dictionary = player.interact_target()
		if not host.is_empty():
			return tr(HINT_TALK) % Village.shown_name(int(host["npc"]))
		return ""
	if Game.first_flight():
		var station: Dictionary = Game.mission.target_at(player.global_position)
		if not station.is_empty():
			_hint_target = _cell_rect(station.cell)
			return "[E] — " + String(station.label)
	# Домики Мурграда: дверь рядом — войти или выйти.
	var door = World.house_door_near(player.global_position, VillageHouse.DOOR_REACH)
	if door != null:
		if player.house == door:
			return tr(HINT_HOUSE_OUT)
		var owner: int = door.owner_index()
		if owner == VillageHouse.BAKERY:
			return tr(HINT_BAKERY)
		if owner == VillageHouse.TOWN:
			return town_door_hint(door.trade())
		if owner < 0:
			return tr(HINT_HOUSE_HOME)
		return tr(HINT_HOUSE_SHOP if HouseInterior.snow_shop(door) else HINT_HOUSE_IN) % Village.shown_name(owner)
	# Котолёт: дверца рядом — сесть.
	if Game.voyage != null and Game.voyage.rocket_door_near(player.global_position) != null:
		return tr(HINT_ROCKET_IN)
	# Курсор (на телефоне — последний тап) прямо на своей постройке: речь о ней, что бы ни
	# было вокруг. Рыбка у берега и «как плыть» раньше закрывали плашку «Забрать» у удочки,
	# до которой дотянулся из воды («на телефоне непонятно, как забрать удочку», декабрь 2026).
	var aimed_m = _aimed_pickup()
	# Рыбка или рачок рядом — поймать.
	if aimed_m == null and World.water_life != null and is_instance_valid(World.water_life):
		var ci: int = World.water_life.near(player.global_position)
		if ci >= 0:
			return tr(HINT_CATCH) % tr(World.water_life.critter_name(ci))
	# Пингвин в воде (ADR-029 § 15): сколько ещё; срок вышел — всплывать. На суше — обычные
	# подсказки: лапы у него работают.
	if aimed_m == null and player.is_penguin() and player.in_water():
		if player.penguin_wet:
			return tr(HINT_PENGUIN_WET)
		return tr(HINT_PENGUIN) % ceili(player.penguin_t)
	# Под водой — как плыть.
	if aimed_m == null and player.head_in_water():
		return tr(HINT_SWIM)
	# Саламандра в лаве: сколько ещё; срок вышел — всплывать (на берегу — обычные подсказки:
	# лапы у неё работают).
	if aimed_m == null and player.is_salamander() and player.touches_lava():
		if player.salamander_hot:
			return tr(HINT_SALAMANDER_HOT)
		return tr(HINT_SALAMANDER) % ceili(player.salamander_t)
	# Лиана рядом в воздухе — как по ней лазить. Стоя на земле — ниже, если руке нечего
	# ставить и E некуда (лиана к небесному островку свисает до самой площади).
	if not player.on_ground and World.liana_at(player.global_position):
		return tr(HINT_LIANA)
	# Элитры: в полёте — как править; в падении с элитрами в рюкзаке — как раскрыть.
	var fw: bool = player.inv.count_of(IDs.I.FIREWORK) > 0
	if player.gliding:
		return tr(HINT_GLIDE_FW if fw else HINT_GLIDE)
	if not player.on_ground and not player.climbing and player.vel.y > 80.0 and player.has_elytra():
		return tr(HINT_ELYTRA)
	# Фейерверк в руке: с элитрами — взлёт, без них — салют.
	var held: ItemStack = player.inv.selected_stack()
	if fw and not held.is_empty() and held.id == IDs.I.FIREWORK:
		return tr(HINT_FW_TAKEOFF if player.has_elytra() else HINT_FW_SALUTE)
	# Валится с ног — важнее всего, кроме самой лежанки рядом.
	if player.fatigue >= Balance.FATIGUE_EXHAUSTED and not player.sleeping:
		var tgb: Dictionary = player.interact_target()
		if String(tgb.get("kind", "")) != player.ET_BED:
			return tr(HINT_SLEEPY)
	# Предмет в руке и клетка под прицелом свободна — куда его ставить.
	var place: String = _place_hint()
	# Цель E выбирает сам герой (Player.interact_target, #116): подсказка и рамка
	# — у того объекта, который сработает по E (под курсором, иначе ближайший).
	var tg: Dictionary = player.interact_target()
	# Курсор на своей машине, а в руке предмет: E у неё ничего не делает, но [X]
	# (и плашка «Забрать» на телефоне) забирает и с полной рукой. Без этой строки
	# забор было не найти: «поставили два смесителя, а убрать не получается»
	# (плейтест, ноябрь 2026).
	if aimed_m != null and (tg.is_empty() or tg.get("cell") != player.building_cell):
		_hint_target = _cell_rect(player.building_cell)
		# E здесь не сработает (или сработает у другой вещи): над рамкой — клавиша забора.
		_hint_key = "" if UI.touch_on else "X"
		return _pickup_line(aimed_m)
	# Рядом заколдованный котик-ниндзя: чем его расколдовать — важнее, чем «поставить» и
	# «потрясти яблоню». Своя постройка, дверь и житель под E остаются важнее.
	if (tg.is_empty() or String(tg["kind"]) == player.ET_PLANT) and _ninja_near():
		_hint_target = Rect2()
		return tr(HINT_NINJA)
	if tg.is_empty():
		# Пусто вокруг, а герой в яме глубже прыжка — как вылезти (присоски).
		if place == "" and bool(player.get("in_hole")):
			return tr(HINT_HOLE)
		# Лиана до самой земли (к небесному островку, у ствола Большого дерева): стоишь у её
		# низа — W, и полез. Строка важнее «поставить»: новичок с фонарём в лапе иначе не узнавал,
		# как залезть на дерево над лагерем. Клавишу над лианой рисует _liana_key — она видна и
		# тогда, когда плашку занял терминал рядом.
		if player.under_liana():
			return tr(HINT_LIANA)
		# Уступы домов Города: пока игрок не освоился — как запрыгнуть и как спуститься.
		if place == "" and player.on_ledge and player.ledge_drops < HINT_LEDGE_TIMES:
			return tr(TOUCH_LEDGE) if UI.touch_on else tr(HINT_LEDGE)
		if place == "" and not player.on_ledge and player.ledge_lands < HINT_LEDGE_TIMES and player.under_ledge():
			return tr(TOUCH_LEDGE_UP) if UI.touch_on else tr(HINT_LEDGE_UP)
		# Крот (ADR-029 § 16): когда сказать больше нечего — сколько ещё он чует руду.
		if place == "" and player.is_mole():
			return tr(HINT_MOLE) % ceili(player.mole_t)
		if place == "" and player.tired():
			return tr(HINT_TIRED)
		return place
	# Прицел не на этой машине, а предмет уже в руке: ставить важнее чужой горелки базы.
	# Телефон, в лапе еда, а герой стоит у своей постройки, которую можно забрать: плашка там —
	# единственная кнопка «Забрать», и подсказка «съесть» её не занимает.
	var near_own = tg.get("node")
	var eat_by_own: bool = UI.touch_on and place == tr(HINT_EAT) and near_own is MachineBase and _can_show_pickup(near_own)
	# Белка на ели (#1245): шишка в лапе — это угощение, а не семечко: важнее «посадить».
	var treat_squirrel: bool = String(tg["kind"]) == player.ET_PLANT and tg.get("node") != null \
			and bool(tg["node"].call("has_squirrel")) and not held.is_empty() and held.id == IDs.I.SEED_SPRUCE
	if place != "" and not eat_by_own and not treat_squirrel and tg.get("cell") != player.building_cell \
			and String(tg["kind"]) != player.ET_GIANT and String(tg["kind"]) != player.ET_GONDOLA \
			and String(tg["kind"]) != player.ET_WORM:
		_hint_target = Rect2()
		return place
	# Виды цели — константы Player.ET_*, через экземпляр (класс Player здесь не
	# называем — цикл зависимостей).
	var kind: String = String(tg["kind"])
	if kind == player.ET_RENTAL:
		_hint_target = _cell_rect(tg["cell"])
		# Телефон: плашка «Забрать прокат» (тап — в руку), взять напрокат — кнопка [E],
		# выбрать санки, лыжи или доску — тап по прокату в режиме стройки (как поворот).
		if UI.touch_on:
			var th: String = String(tg["node"].touch_hint())
			return (tr("Забрать прокат · ") + th) if _can_show_pickup(tg["node"]) else th
		return String(tg["node"].hint())
	if kind == player.ET_GONDOLA:
		_hint_target = Rect2()
		if bool(tg.get("riding", false)):
			return tr(HINT_GONDOLA_RIDE if bool(tg.get("moving", false)) else HINT_GONDOLA_OUT)
		return tr(HINT_GONDOLA_WAIT if bool(tg.get("moving", false)) else HINT_GONDOLA_IN)
	_hint_target = _cell_rect(tg["cell"])
	var lifted = tg.get("node")
	if lifted != null and is_instance_valid(lifted) and lifted.has_method("mark_lift"):
		_hint_lift = float(lifted.mark_lift())
	if kind == player.ET_BURNER:
		return _pickup_or(burner_hint(tg["node"]), tg["node"])
	if kind == player.ET_LOGIC:
		# Телефон: плашка — кнопка «Забрать», переключает кнопка [E]. ПК: что сделает E и
		# как забрать — [X], как у остальных построек. Прежний хвост « · удерживать [E] —
		# разобрать» (28 знаков из 59, что входят в плашку) оставлял подсказке половину строки:
		# у огонька, раздатчика, заслонки она обрывалась на самом деле.
		if UI.touch_on:
			return _pickup_with(String(tg["node"].logic_hint()), tg["node"])
		return String(tg["node"].logic_hint()) + (tr(HINT_PICKUP_TAIL) if _can_show_pickup(tg["node"]) else "")
	if kind == player.ET_ACCUMULATOR:
		return _pickup_or(tr(HINT_ACCUMULATOR) + _dismantle_tail(tg["node"]), tg["node"])
	if kind == player.ET_SIREN:
		return tr(HINT_PICKUP_SIREN if _can_show_pickup(tg["node"]) else HINT_SIREN)
	if kind == player.ET_LENS:
		return tr(HINT_LENS)
	if kind == player.ET_PHAROS:
		return tr(HINT_PHAROS)
	if kind == player.ET_SPORE_BED:
		return tr(HINT_SPORE_BED)
	if kind == player.ET_PRESS:
		return tr(HINT_PRESS)
	if kind == player.ET_TERMINAL:
		return tr(HINT_TERMINAL)
	if kind == player.ET_BEACON:
		var bh: String = _beacon_hint()
		if bh == tr(HINT_BEACON_ARCS):
			# Не «мало дуг», а какая дуга следующая и как её зажечь (Game.core_arc_hint);
			# целой фразой то же говорит E у ядра.
			var step: String = Game.core_arc_hint()
			if step == "":
				return tr(HINT_PICKUP_CORE) if _can_show_pickup(tg["node"]) else bh
			return step + tr(HINT_PICKUP_TAIL) if _can_show_pickup(tg["node"]) else step
		return bh
	if kind == player.ET_CHEST:
		# Сундук хозяина, которого нет в мире (NetLapse): открыть и положить можно, взять и
		# забрать сам сундук — нет. Игрок узнаёт об этом до того, как откроет сундук.
		if tg["node"] is Chest and (tg["node"] as Chest).locked_to(player):
			return (tg["node"] as Chest).locked_hint()
		# Сундук с замочком: что работники его не трогают — раньше, чем его открыли.
		if tg["node"] is Chest and (tg["node"] as Chest).stash:
			if UI.touch_on:
				return _pickup_with(tr(HINT_STASH), tg["node"])
			return tr(HINT_STASH) + (tr(HINT_PICKUP_TAIL) if _can_show_pickup(tg["node"]) else "")
		# Ящик запроса — сундук с образцом: говорит, что носит червь и как это сменить.
		# Телефон: пустой ящик забирает плашка, открывает кнопка [E] — как у сундука.
		if tg["node"].has_method("chest_hint"):
			if UI.touch_on:
				# Пустой ящик: кнопка «Забрать» и коротко — что делает [E] и какой груз выбран.
				if _can_show_pickup(tg["node"]):
					return _pickup_with(String(tg["node"].chest_hint()), tg["node"])
				return String(tg["node"].touch_hint()) if tg["node"].has_method("touch_hint") \
						else String(tg["node"].chest_hint())
			return String(tg["node"].chest_hint()) + (tr(HINT_PICKUP_TAIL) if _can_show_pickup(tg["node"]) else "")
		if _can_show_pickup(tg["node"]):
			return tr(HINT_CHEST_PICKUP)
		# Телефон: свой сундук с вещами — кнопки «Забрать» нет, пока он не пуст; говорим об этом.
		return tr(TOUCH_CHEST_FULL if UI.touch_on and _pickup_when_empty(tg["node"]) else HINT_CHEST)
	if kind == player.ET_BED:
		return tr(HINT_BED_PICKUP if _can_show_pickup(tg["node"]) else HINT_BED)
	if UI.touch_on and (kind == player.ET_STALL or kind == player.ET_WORKPLACE) and tg["node"].has_method("touch_busy") \
			and bool(tg["node"].touch_busy()):
		# Телефон: пока постройка занята делом игрока, плашка говорит о нём, а не «Забрать».
		# У прилавка ждёт покупатель (снятый прилавок обрывает серию), удочка закинута
		# (клюёт — надо тянуть): случайный тап по плашке стоил бы серии или рыбки.
		return String(tg["node"].logic_hint())
	if kind == player.ET_NEURON or kind == player.ET_CONSOLE or kind == player.ET_PAIL or kind == player.ET_WORKPLACE \
			or kind == player.ET_STALL:
		# Нейрон: E — окно (веса и уроки); пульт: E — окно ленты; копилка: E — положить рыбки; корзина и тележка:
		# E — погладить работника; прилавок: E — отдать товар покупателю. Держать E не
		# разбирает; снять — [X] или плашкой.
		if UI.touch_on:
			return _pickup_with(String(tg["node"].logic_hint()), tg["node"])
		return String(tg["node"].logic_hint()) + (tr(HINT_PICKUP_TAIL) if _can_show_pickup(tg["node"]) else "")
	if kind == player.ET_STORAGE:
		var vg = Game.voyage
		var lines: Array = [vg.cargo_lines_done() if vg != null else 0, vg.cargo_need.size() if vg != null else 0]
		# Доска порта котолётов: это билет на готовый рейс, и забрать её нельзя.
		if vg != null and bool(vg.port_mode()) and tg["node"] is StorageBoard and (tg["node"] as StorageBoard).port.x >= 0:
			return tr(HINT_PORT_FREE) if bool(vg.ticket_free()) else tr(HINT_PORT) % lines
		return tr(HINT_STORAGE if _can_show_pickup(tg["node"]) else HINT_STORAGE_FIXED) % lines
	if kind == player.ET_CAT:
		return tr(HINT_TALK) % Village.shown_name(int(tg.get("npc", 0)))
	if kind == player.ET_FOUNTAIN:
		var fsel: ItemStack = player.inv.selected_stack()
		return tr(HINT_FOUNTAIN_WISH if not fsel.is_empty() and fsel.id == IDs.I.FLOWER else HINT_FOUNTAIN)
	if kind == player.ET_GRAVE:
		var gi: int = int(tg.get("grave", -1))
		var gnick: String = String(World.graves[gi]["nick"]) if gi >= 0 and gi < World.graves.size() else ""
		var gsel: ItemStack = player.inv.selected_stack()
		return tr(HINT_GRAVE_FLOWER if not gsel.is_empty() and gsel.id == IDs.I.FLOWER else HINT_GRAVE) % gnick
	if kind == player.ET_BALL:
		return tr(HINT_BALL)
	if kind == player.ET_BELL:
		return tr(HINT_BELL)
	if kind == player.ET_GIANT:
		var g = tg["node"]
		if not bool(g.call("angry")):
			return tr(HINT_GIANT_PET)
		var sel: ItemStack = player.inv.selected_stack()
		if not sel.is_empty() and GiantCat.FOODS.has(sel.id):
			return tr(HINT_GIANT_FEED)
		return tr(HINT_GIANT_ANGRY)
	if kind == player.ET_WORM:
		return tr(HINT_WORM_FEED) % [int(tg["node"].get("hearts")), Balance.PET_HEARTS]
	if kind == player.ET_PLANT:
		var pl = tg["node"]
		if not bool(pl.call("grown")):
			return tr(HINT_GROWING) % [tr(pl.plant_name()), int(round(float(pl.call("growth")) * 100.0))]
		var tap: bool = bool(Plant.info(String(pl.kind)).get("tap", false))
		if bool(pl.call("has_squirrel")):
			var ssel: ItemStack = player.inv.selected_stack()
			if not ssel.is_empty() and ssel.id == IDs.I.SEED_SPRUCE:
				return tr(HINT_SQUIRREL)
			if Game.flora_at(int(tg.get("plant", 0))) > 0:
				return tr(HINT_SQUIRREL_SHAKE) + tr(HINT_CHOP_TAIL)
		# Колоски и гнездо пыхтунов (docs/cats.md): свои слова; гнездо к тому же не рубят.
		var own: Dictionary = Plant.info(String(pl.kind))
		if own.has("hint"):
			var tail: String = "" if bool(own.get("fixed", false)) else tr(HINT_CHOP_TAIL)
			if Game.flora_at(int(tg.get("plant", 0))) <= 0:
				return HINT_PLANT_WAIT % [tr(pl.plant_name()), tr(String(own.get("wait", "")))] + tail
			return HINT_PLANT_PICK % tr(String(own["hint"])) + tail
		if Game.flora_at(int(tg.get("plant", 0))) <= 0:
			return tr(HINT_SAP if tap else HINT_RIPENING) % tr(pl.plant_name()) + tr(HINT_CHOP_TAIL)
		if tap:
			return tr(HINT_TAP) % tr(pl.plant_name()) + tr(HINT_CHOP_TAIL)
		return (tr(HINT_PICK) if String(pl.kind) == "bush" else tr(HINT_SHAKE) % tr(pl.plant_name())) + tr(HINT_CHOP_TAIL)
	if kind == player.ET_REPAIR:
		return tr(HINT_REPAIR)
	if kind == player.ET_LOAD:
		return tr(HINT_LOAD)
	if kind == player.ET_DISMANTLE:
		return _pickup_line(tg["node"])
	_hint_target = Rect2()
	return place


## У ядра E только запускает. Подсказка говорит, готов ли запуск, а не «разобрать».
func _beacon_hint() -> String:
	if Game.relay_active:
		return tr(HINT_BEACON_HOLD)
	var why: String = Game.core_block_text()
	if why == "":
		return tr(HINT_BEACON)
	if why.begins_with("Не хватает дуг"):   # i18n: нет — сверка со строкой Game.core_block_text
		return tr(HINT_BEACON_ARCS)
	return tr(HINT_BEACON_WAIT)


## Подсказка забора, если машину можно снять. Иначе — обычное действие E.
func _pickup_or(fallback: String, m) -> String:
	if _can_show_pickup(m):
		return _pickup_line(m)
	return fallback


## Телефон, своя постройка: плашка — кнопка «Забрать», а что сделает кнопка [E] и что с
## постройкой сейчас — хвостом: «Забрать: Копилка · [E] — положить рыбки: 19 из 30». Раньше
## плашка говорила только «Забрать: Копилка»: что кнопка [E] кладёт рыбки, открывает почту
## или гладит работника, а верстаку не хватает руды, на телефоне было не узнать (плейтест,
## декабрь 2026). Чужую или постоянную постройку забрать нельзя — там подсказка как есть.
func _pickup_with(hint: String, m) -> String:
	if not _can_show_pickup(m):
		return hint
	var tail: String = touch_tail(hint)
	return _pickup_line(m) if tail == "" else _pickup_line(m) + " · " + tail


## Подсказка постройки для хвоста кнопки «Забрать» на телефоне: до двух её кусков («… · …»),
## без слов мыши и клавиатуры, которых на телефоне нет («ПКМ — повернуть», «[X] — забрать»).
static func touch_tail(hint: String) -> String:
	var keep: PackedStringArray = PackedStringArray()
	for part in hint.split(" · ", false):
		# Подсказки построек пока русские (ADR-013): «[E] или ПКМ» ищем и в переводе, и по-русски.
		var s: String = String(part).replace(Tr.s("[E] или ПКМ"), "[E]")
		s = s.replace("[E] или ПКМ", "[E]").strip_edges()   # i18n: нет — разбор русской подсказки постройки
		if s == "" or _desktop_only(s):
			continue
		keep.append(s)
		if keep.size() >= TOUCH_TAIL_PARTS:
			break
	return " · ".join(keep)


## Свою разбираемую машину можно забрать: [X] или тап по плашке «Забрать».
func _can_show_pickup(m) -> bool:
	if m == null or not is_instance_valid(m) or bool(m.permanent):
		return false
	if m is Chest and player != null and not player._chest_empty(m):
		return false
	if m.has_method("pickup_denied") and String(m.pickup_denied()) != "":
		return false
	return true


## Сундук, который можно будет забрать, как только он опустеет (не тайник, не чужое).
func _pickup_when_empty(m) -> bool:
	if m == null or not is_instance_valid(m) or bool(m.permanent) or not (m is Chest):
		return false
	return not (m.has_method("pickup_denied") and String(m.pickup_denied()) != "")


## Есть ли рядом заколдованный котик-ниндзя. Расколдованный не в счёт: у хоста он из
## группы уже вышел, у клиента — по флагу марионетки.
func _ninja_near() -> bool:
	if player == null or not player.is_inside_tree():
		return false
	for n in player.get_tree().get_nodes_in_group("ninja"):
		if (int(n.get("flags")) & CatMob.F_FREED) != 0:
			continue
		if (n as Node2D).global_position.distance_to(player.global_position) <= NINJA_HINT_REACH:
			return true
	return false


## Своя машина под курсором, до которой дотягивается [X] (Player.REACH).
func _aimed_pickup():
	if player == null:
		return null
	var c: Vector2i = player.building_cell
	if c.x < 0:
		return null
	var m = World.machines.get(c)
	if m == null or not _can_show_pickup(m) or m.is_queued_for_deletion():
		return null
	if World.cell_to_world(c).distance_to(player.global_position) > Player.REACH:
		return null
	return m


func _pickup_line(m) -> String:
	var name: String = tr(DB.item_name(MachineBase.machine_item_id(String(m.kind))))
	if m is Burner:
		# Топливо в лапе: E — в топку (или сменить топливо), забор — хвостом.
		var fuel: String = _burner_fuel_line(m)
		if fuel == "":
			return tr(HINT_PICKUP_BURNER)
		if fuel == tr(HINT_BURNER_FUEL):
			return tr(HINT_BURNER_FUEL_PICK)
		return fuel + tr(HINT_PICKUP_TAIL)
	return tr(HINT_PICKUP) % name


## Предмет в руке ставится: куда тапнуть или кликнуть. Пустая рука — пусто.
func _place_hint() -> String:
	if player == null:
		return ""
	# Призрак схемы под курсором: что сюда встанет, что бы ни было в лапе.
	var ghost: Dictionary = GhostPlan.cell_entry(player.building_cell)
	if not ghost.is_empty() and not bool(ghost["done"]) and not bool(ghost["busy"]) \
			and World.cell_to_world(player.building_cell).distance_to(player.global_position) <= Player.REACH:
		return tr(HINT_GHOST) % tr(DB.item_name(int(ghost["item"])))
	var st: ItemStack = player.inv.selected_stack()
	if not st.is_empty() and DB.item_food(st.id) > 0.0:
		return tr(HINT_EAT)
	if not st.is_empty() and World.seed_kind(st.id) != "":
		return tr(HINT_PLANT)
	# Лепестки цветка света в лапе: нитка света в нашивку (LightThreads) — сколько лепестков
	# нужно и что сделает правая кнопка (на телефоне — тап в режиме «строить»: строку для
	# пальца подсказка даёт сама). Нитка уже вшита — подсказки нет.
	if not st.is_empty() and LightThreads.kind_of(st.id) != 0:
		return LightThreads.hint(LightThreads.kind_of(st.id), int(player.threads), player.inv.count_of(st.id), UI.touch_on)
	# Звёздочка ниндзя в лапе: бросают в сторону курсора, досягаемость ни при чём.
	if not st.is_empty() and DB.item_place(st.id) == "throw:ball":
		return tr(TOUCH_THROW_BALL) if UI.touch_on else tr(HINT_THROW_BALL)
	if not st.is_empty() and DB.item_place(st.id) == "throw:flask" and Brew.flask_potion(st.id) != 0:
		return tr(TOUCH_THROW_PRANK) if UI.touch_on else tr(HINT_THROW_PRANK)
	if not st.is_empty() and DB.item_place(st.id) == "throw:flask":
		return tr(TOUCH_THROW_FLASK) if UI.touch_on else tr(HINT_THROW_FLASK)
	if not st.is_empty() and DB.item_place(st.id).begins_with("throw:"):
		return tr(HINT_THROW)
	# Перо ночной птицы в лапе: взмахивают где угодно.
	# Мышиное зелье в лапе: пьют где угодно.
	if not st.is_empty() and DB.item_place(st.id) == "wave:mouse":
		return tr(TOUCH_POTION) if UI.touch_on else tr(HINT_POTION)
	if not st.is_empty() and DB.item_place(st.id) == "wave:salamander":
		return tr(TOUCH_FIRE_POTION) if UI.touch_on else tr(HINT_FIRE_POTION)
	if not st.is_empty() and DB.item_place(st.id) == "wave:penguin":
		return tr(TOUCH_ICE_POTION) if UI.touch_on else tr(HINT_ICE_POTION)
	if not st.is_empty() and DB.item_place(st.id) == "wave:mole":
		return tr(TOUCH_MOUNTAIN_POTION) if UI.touch_on else tr(HINT_MOUNTAIN_POTION)
	if not st.is_empty() and DB.item_place(st.id) == "wave:snail":
		return tr(TOUCH_MUSHROOM_POTION) if UI.touch_on else tr(HINT_MUSHROOM_POTION)
	if not st.is_empty() and DB.item_place(st.id) == "wave:ball":
		return tr(TOUCH_CITY_POTION) if UI.touch_on else tr(HINT_CITY_POTION)
	if not st.is_empty() and DB.item_place(st.id).begins_with("wave:"):
		return tr(TOUCH_FEATHER) if UI.touch_on else tr(HINT_FEATHER)
	# Сачок в лапе: ночную птицу ловят взмахом по ней (ЛКМ, на телефоне — тап).
	if not st.is_empty() and st.id == IDs.I.NET:
		return tr(TOUCH_NET) if UI.touch_on else tr(HINT_NET)
	# Фонарик в лапе: светит сам, делать ничего не надо — подсказка говорит, что он даёт.
	if not st.is_empty() and st.id == IDs.I.FLASHLIGHT:
		return tr(HINT_FLASHLIGHT)
	# Горнолыжный курорт (docs/ski.md): санки, лыжи, доска в руке; шейпер — по снегу.
	if not st.is_empty() and st.id == IDs.I.CABLE:
		return tr(HINT_CABLE)
	if not st.is_empty() and Balance.ski_base(st.id) != 0:
		return tr(HINT_RIDE if bool(player.call("on_snow")) or not player.on_ground else HINT_RIDE_SNOW)
	if st.is_empty() or DB.item_place(st.id) == "":
		return ""
	var cell: Vector2i = player.building_cell
	if DB.item_place(st.id).begins_with("gondola:"):
		return tr(HINT_GONDOLA_PLACE)
	if DB.item_place(st.id).begins_with("shape:"):
		return tr(HINT_SHAPE if cell.x >= 0 and bool(player.call("can_shape_at", cell)) else HINT_SHAPE_SNOW)
	if DB.item_place(st.id).begins_with("flask:"):
		return tr(TOUCH_FLASK_FILL) if UI.touch_on else tr(HINT_FLASK_FILL)
	if DB.item_place(st.id).begins_with("bucket:"):
		if st.id == IDs.I.BUCKET:
			return tr(HINT_BUCKET_SCOOP)
		return tr(HINT_BUCKET_FISH if st.id == IDs.I.BUCKET_FISH else HINT_BUCKET_POUR)
	if cell.x < 0 or not player.can_place_at(cell):
		return ""
	if World.cell_to_world(cell).distance_to(player.global_position) > Player.REACH:
		return ""
	# Телефон в режиме «копать»: тап по клетке копает, а не ставит, — «Тапни клетку —
	# поставить» тут неправда (так было в первую минуту игры: в лапе фонарь, режим «копать»).
	var tc: Node = _touch()
	if tc != null and not bool(tc.get("build_mode")):
		return ""
	return tr(HINT_PLACE)


## Хвост подсказки про разбор — только если постройку и правда можно снять.
func _dismantle_tail(m) -> String:
	if m == null or not is_instance_valid(m):
		return ""
	if bool(m.permanent):
		return ""
	# Нору с червём не разобрать — и не обещаем.
	if m.has_method("pickup_denied") and String(m.pickup_denied()) != "":
		return ""
	return tr(HINT_DISMANTLE_TAIL)


## Клетка мира как прямоугольник в мировых px (для рамки интерактива).
static func _cell_rect(c: Vector2i) -> Rect2:
	return Rect2(Vector2(c * World.TILE), Vector2(World.TILE, World.TILE))


## Подсказка у горелки: топливо в руке — топка, пустая рука — рубильник (#164).
## Хвост про разбор — только если горелку можно снять (не постройка базы).
func burner_hint(b) -> String:
	var fuel: String = _burner_fuel_line(b)
	if fuel != "":
		return fuel + _dismantle_tail(b)
	return tr(HINT_BURNER_SWITCH) + _dismantle_tail(b)


## Что E сделает с топливом в лапе у горелки b: загрузит или сменит то, что в топке
## (тогда — каким станет луч). "" — в лапе не топливо.
func _burner_fuel_line(b) -> String:
	if player == null:
		return ""
	var id: int = player.inv.selected_stack().id
	if not Balance.FUEL.has(id):
		return ""
	if b != null and is_instance_valid(b) and b.has_method("holds_other") and bool(b.holds_other(id)):
		return tr(HINT_BURNER_SWAP) % _fuel_beam(id)
	return tr(HINT_BURNER_FUEL)


## Цвет луча топлива на языке игрока, строчными: «красный» — «red».
static func _fuel_beam(item: int) -> String:
	var c: int = Burner.color_of(item)
	return Tr.lower(Tr.s(String(Beams.NAME[c]))) if c > 0 and c < Beams.NAME.size() else ""


# ------------------------------------------------ ТРЕКЕР ЦЕЛИ, ОБУЧЕНИЕ, МОЩНОСТЬ

## Раз в STATE_RECHECK_SEC: трекер, шаг обучения, «ближайший» генератор.
## Генератор под курсором проверяется каждый кадр — одной выборкой из словаря.
func _update_state(delta: float) -> void:
	# Новый забег (перезапуск сцены): время игры пошло заново — обучение тоже.
	if Game.game_time < _last_game_time:
		tutorial_step = Tut.DIG
		_raid_note_until = 0.0
		_intro_done = false
		_state_t = 0.0
		_pharos_seen = 0
		reset_calls()
	_last_game_time = Game.game_time
	_state_t -= delta
	if _state_t <= 0.0:
		_state_t = STATE_RECHECK_SEC
		_note_raid()
		_note_guide_facts()
		_note_calls()
		_compute_tracker()
		_compute_tutorial()
		_state_hash = hash([card_text, card_have, card_need, card_icon, card_at, card_mark_on,
				tutorial_text, _voyage_card_active, tracker_title, tracker_detail, Game.help_hidden])
	_update_card_look(delta)
	_update_card_mark()


## Карточка «Сейчас» (#160): одна невыполненная цель. tracker_* заполняется тем же
## смыслом — его ещё читает замер сети, на экран он не идёт. Этап 0 показываем как первый.
func _compute_tracker() -> void:
	_voyage_card_active = false
	_call_card_active = false
	if Game.in_mission():
		_compute_mission()
		return
	mission_lines = []
	if _guide_owns_card():
		tracker_title = "Световая мастерская"   # i18n: нет — строка замера, на экран не идёт
		tracker_detail = guide_plate
		_set_guide_card()
		return
	# Хозяйство только что позвало: карточка ненадолго ведёт к зовущему (_note_calls).
	if _call_card_t > 0.0 and _set_call_card(_call_card_key):
		return
	# Игрок выбрал на доске постройку без «?»: карточка ненадолго ведёт к ней (lead_to_row).
	if _lead_t > 0.0 and _set_lead_card():
		return
	# У старых миров без стартовых чертежей сохраняем начатый проект сигнала.
	# Построенный склад и в таком мире ведёт к перелёту. Правило — Game.voyage_card_always:
	# его же спрашивает лента, прежде чем объявить «Цель N/6» (Game.signal_leads).
	if not Game.relay_active and _set_voyage_card(Game.voyage_card_always()):
		return
	if Game.signal_sent and not Game.relay_active:
		_compute_after_signal()
		return
	var st: int = clampi(Game.objective_stage, 1, Game.OBJECTIVE_STAGES)
	if Game.relay_active:
		st = Game.OBJECTIVE_STAGES
	tracker_stage = st
	tracker_title = tr(String(Game.OBJECTIVE_TITLES[st]))
	var have: int = 0
	var need: int = 1
	var words: String = ""
	var icon: int = Game.objective_icon()
	match st:
		1:
			have = 0
			need = 1
			words = "Поставь горелку"   # i18n: таблица — переводит _set_card
			tracker_detail = "камень и глина · у базы"   # i18n: нет — строка замера
		2:
			have = Game.stats_ore
			need = Balance.FREE_ORE_NEED
			words = "Накопай руды"   # i18n: таблица — переводит _set_card
			tracker_detail = "руда %d/%d · камень и глина не считаются" % [have, need]   # i18n: нет — строка замера
		3:
			have = mini(Game.nights_survived, Balance.FREE_NIGHTS_NEED)
			need = Balance.FREE_NIGHTS_NEED
			words = "Переживи ночь"   # i18n: таблица — переводит _set_card
			tracker_detail = "рассвет ещё не был"   # i18n: нет — строка замера
		4:
			have = Game.core_arc_count()
			need = Game.arc_need_count()
			words = "Зажги шесть дуг"   # i18n: таблица — переводит _set_card
			var miss: String = ", ".join(Game.core_missing_names())
			# i18n: нет — строка замера
			tracker_detail = "дуги %d/%d%s · белый не считается" % [have, need,
					(" · нет " + miss) if miss != "" else ""]
		5:
			have = Game.core_arc_count()
			need = Game.arc_need_count()
			words = "Запусти ядро"   # i18n: таблица — переводит _set_card
			tracker_detail = "дуги готовы · [E] 3 с у ядра"   # i18n: нет — строка замера
		_:
			var left: int = int(ceil(Game.relay_timer))
			have = maxi(0, int(Balance.RELAY_TIME) - left)
			need = int(Balance.RELAY_TIME)
			words = "Держись у ядра"   # i18n: таблица — переводит _set_card
			tracker_detail = "до отправки сигнала %d:%02d" % [left / 60, left % 60]   # i18n: нет — строка замера
	# Следующая постройка (ADR-005 § 13): перед ночью — горелка с углём, на этапе дуг —
	# ядро и луч каждого цвета по порядку. Строка замера (tracker_detail) остаётся этапной.
	var step: Dictionary = Game.free_build_step()
	if not step.is_empty():
		_set_card(String(step["text"]), int(step.get("have", 0)), int(step.get("need", 1)),
				int(step.get("icon", -1)), step.get("at", Vector2.INF))
		return
	_set_card(words, have, need, icon, Game.objective_at())


## Глава кампании: карточка — первая невыполненная задача. Остальные не перечисляются.
func _compute_mission() -> void:
	var m = Game.mission
	tracker_stage = int(m.stage) + 1
	# Этап и задачи главы приходят от хоста русскими ключами (Mission.state): переводит показ.
	tracker_title = tr(String(m.stage_title))
	var lines: Array[String] = []
	var open: Dictionary = {}
	for g in m.goals:
		var have: int = int(g["have"])
		var need: int = int(g["need"])
		var line: String = ("[+] " if have >= need else "[ ] ") + tr(String(g["text"]))
		if need > 1:
			line += " %d/%d" % [have, need]
		lines.append(line)
		if open.is_empty() and have < need:
			open = g
	tracker_detail = lines[0] if not lines.is_empty() else ""
	mission_lines = lines.slice(1)
	if open.is_empty() and not m.goals.is_empty():
		open = m.goals[0]
	if open.is_empty():
		_set_card("", 0, 0, -1, Vector2.INF)
		return
	_set_card(String(open["text"]), int(open["have"]), int(open["need"]),
			int(open.get("icon", -1)), open.get("at", Vector2.INF))
	# Глава «Радуга»: таблица смесей — три картинки, не слова клавиш.
	card_mix = String(open.get("text", "")) == "Зажги семь дуг"   # i18n: нет — сверка с ключом главы


## После сигнала: одно дело. Непрочитанный терминал (ближайший к герою,
## иначе к лагерю) важнее цвета маяка, которого ещё не было. Нет ни того,
## ни другого — честно про рассвет: часы сами смену не сменят.
func _compute_after_signal() -> void:
	tracker_stage = Game.day_number
	var term: Vector2i = _nearest_unread_terminal()
	if term.x >= 0:
		var left: int = World.terminals.size()
		# Счётчик — как у всех карточек: прочитано / всего, не remaining/remaining.
		var total: int = Game.tasks_done + left
		tracker_title = "Смена %d · Сигнал отправлен" % Game.day_number   # i18n: нет — строка замера
		# Место не пишем: имя руины длинное, маркер и так ведёт к ближайшему.
		tracker_detail = "терминалов ещё %d" % left   # i18n: нет — строка замера
		_set_card("Прочитай терминал", Game.tasks_done, maxi(total, 1), -1,
				World.cell_to_world(term))
		return
	var color: int = _unseen_pharos_color()
	if color > 0:
		var seen_n: int = _pharos_colors_count()
		var name: String = tr(Beams.NAME[color]) if color < Beams.NAME.size() else "?"
		tracker_title = "Смена %d · Сигнал отправлен" % Game.day_number   # i18n: нет — строка замера
		tracker_detail = "цветов %d/7 · маяк держит один цвет" % seen_n   # i18n: нет — строка замера
		_set_card(tr("Зажги %s маяк") % name, seen_n, 7, IDs.I.PHAROS, _pharos_at())
		return
	if _set_call_card():
		return
	tracker_title = "Смена %d · Сигнал отправлен" % Game.day_number   # i18n: нет — строка замера
	tracker_detail = "рассвет сам не придёт"   # i18n: нет — строка замера
	_set_card("Смени день", Game.day_number, 1, -1, Vector2.INF)


## Карточка «Сейчас» ведёт к тому, кто зовёт (ADR-016, § 5.2, В9а): имя, значок, что сделать
## и стрелка у края экрана с числом шагов. Так она выглядит CALL_CARD_SEC секунд после звонка
## (key — зов, который прозвенел) и всё время, пока целей поважнее нет (key пуст — ближайший
## из зовущих). false — такого зова нет: карточка остаётся цели.
func _set_call_card(key: String = "") -> bool:
	var who: Array = call_list()
	var pick: Dictionary = {}
	var best: int = 1 << 30
	var here: Vector2i = World.world_to_cell(player.global_position) if player != null else Vector2i.ZERO
	for c in who:
		if key != "":
			if String(c["key"]) == key:
				pick = c
				break
			continue
		var cell: Vector2i = c["cell"]
		# Зов без места (копилки ещё нет) — последним: вести некуда.
		var far: int = (absi(cell.x - here.x) + absi(cell.y - here.y)) if cell.x >= 0 else (1 << 29)
		if far < best:
			best = far
			pick = c
	if pick.is_empty():
		return false
	var at: Vector2i = pick["cell"]
	_call_card_active = true
	_call_caption = String(pick["text"])
	tracker_title = "Смена %d · Хозяйство зовёт" % Game.day_number   # i18n: нет — строка замера, на экран не идёт
	tracker_detail = "%s: %s" % [String(pick["name"]), String(pick["text"])]
	# Без счёта «0 / 2»: сколько зовут, говорит колокольчик, а зов — не задание с ходом.
	_set_card(tr("Зовёт: %s") % String(pick["name"]).get_slice(" · ", 0), 0, 1, int(pick["icon"]),
			World.cell_to_world(at) if at.x >= 0 else Vector2.INF)
	return true


## always включает подготовку склада до установки первой доски.
func _set_voyage_card(always: bool) -> bool:
	var v = Game.voyage
	if v == null:
		return false
	var c: Dictionary = v.card(always)
	if c.is_empty():
		return false
	_voyage_card_active = true
	_voyage_counter = String(c.get("counter", ""))
	var title: String = String(c.get("title", ""))
	tracker_title = tr(title) if title != "" else tr("Котолёт")
	tracker_detail = String(c.get("detail", ""))
	_set_card(String(c["text"]), int(c.get("have", 0)), int(c.get("need", 1)), int(c.get("icon", -1)),
			c.get("at", Vector2.INF))
	return true


## Ближайший непрочитанный терминал. Прочитанные уже вычеркнуты из World.terminals.
## Героя нет — ближайший к лагерю. Нет ни одного — клетка (−1, −1).
func _nearest_unread_terminal() -> Vector2i:
	if World.terminals.is_empty():
		return Vector2i(-1, -1)
	var origin: Vector2 = World.cell_to_world(World.beacon_cell)
	if player != null and is_instance_valid(player):
		origin = player.global_position
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = INF
	for t in World.terminals:
		var d: float = World.cell_to_world(t).distance_squared_to(origin)
		if d < best_d:
			best_d = d
			best = t
	return best


## Цвета, которые уже горели на маяке в этом забеге (маска: бит = маска Beams).
## Текущее стекло дописывается в память: погас — цвет не забывается.
## Тёмное стекло (color == 0) в память не идёт.
func _pharos_colors_seen() -> int:
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or String(m.get("kind")) != "Pharos":
			continue
		if not bool(m.get("active")):
			continue
		var c: int = int(m.get("color")) & 7
		if c > 0:
			_pharos_seen |= 1 << c
	return _pharos_seen


## Сколько разных цветов уже было на маяках. Для счётчика карточки, не маска.
func _pharos_colors_count() -> int:
	var mask: int = _pharos_colors_seen()
	var n: int = 0
	while mask != 0:
		n += mask & 1
		mask >>= 1
	return n


## Первый цвет маяка, которого ещё не было: красный, зелёный, синий, потом смеси.
## 0 — все семь уже были (или маяка нет, тогда цвет не к чему вести).
func _unseen_pharos_color() -> int:
	var seen: int = _pharos_colors_seen()
	if seen == 0 and not _pharos_exists():
		return 0
	for c in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M, Beams.W]:
		if (seen & (1 << c)) == 0:
			return c
	return 0


func _pharos_exists() -> bool:
	for m in World.machines.values():
		if m != null and is_instance_valid(m) and String(m.get("kind")) == "Pharos":
			return true
	return false


## Куда вести маркер цвета: к ближайшему маяку, иначе к ядру, иначе никуда.
func _pharos_at() -> Vector2:
	var origin: Vector2 = World.cell_to_world(World.beacon_cell)
	if player != null and is_instance_valid(player):
		origin = player.global_position
	var best: Vector2 = Vector2.INF
	var best_d: float = INF
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or String(m.get("kind")) != "Pharos":
			continue
		var p: Vector2 = m.global_position
		var d: float = p.distance_squared_to(origin)
		if d < best_d:
			best_d = d
			best = p
	if best != Vector2.INF:
		return best
	if Game.core_placed():
		return World.cell_to_world(Game.core_cell)
	return Vector2.INF


func _guide_owns_card() -> bool:
	return not Game.help_hidden and _workshop_available()


func _workshop_available() -> bool:
	if Game.creative or Game.in_mission() or Game.relay_active or guide_line == "":
		return false
	var v := Game.voyage
	return v == null or (not v.fueling and v.countdown < 0.0 and v.flight < 0.0)


## Плашка шага важнее пустого прицела, только пока игрок сам смотрит в мир.
## Чужой код, который выставил hint_text = "" или задание терминала и сразу
## читает плашку, ждёт свою строку: этап, вводные, пустой десктоп.
func _guide_plate_wins(hint: String) -> bool:
	if not _guide_owns_card() or guide_plate == "":
		return false
	if hint != hint_text:
		return false
	if hint == "" or hint == tr(HINT_TERMINAL):
		return true
	# Под лианой на земле: новая игра начинается под лианой Большого дерева, и строка «как лезть»
	# закрывала бы шаг всё время, пока котик стоит на месте. Над лианой своя метка (клавиша «W»,
	# на телефоне — стрелка), плашка остаётся шагу. На самой лиане строка про лиану важнее.
	return hint == tr(HINT_LIANA) and player != null and player.on_ground


## Снять итог налёта, пока фаза 3. Threat строку и урон потом стирает сам.
func _note_raid() -> void:
	if Game.raid_phase != 3:
		return
	var line: String = raid_line.strip_edges()
	if line == "":
		return
	var next: String = _raid_next_line()
	Game.raid_note = line if next == "" else "%s. %s" % [line, next]
	_raid_note_until = Game.game_time + 8.0


## Один следующий проект и одна альтернатива. Не модалка: дерево не стоит.
func _raid_next_line() -> String:
	if Game.raid_damage == "section":
		return tr("Дальше: дождись суток. Или закрой вторую дверь.")
	if Game.raid_damage == "device":
		return tr("Дальше: чини камнем. Или поставь запасную горелку.")
	if _guide_bed() == null:
		return tr("Дальше: поставь грядку. Или закрой комнату.")
	return tr("Дальше: закрой комнату дверью. Или поставь сундук у выхода.")


## Факты мира, которые шаг не откатывают. Волокно и луч запоминаем сразу.
func _note_guide_facts() -> void:
	# Клиент сети ещё без снимка: tiles пуст, а W уже 640. Чтение тайла
	# падает за границей массива и роняет «без ошибок скрипта».
	if World.tiles.size() < World.W * World.H:
		return
	var bed = _guide_bed()
	# Рабочая грядка — та, что под лучом или уже дала волокно. Ближний лагерный
	# сундук шаг не закрывает: сундук ищем у выхода этой грядки.
	var work = null
	var work_d: int = 999
	var anchor: Vector2i = Game.base_mark_cell()
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or String(m.get("kind")) != "SporeBed":
			continue
		if not bool(m.get("lit")) and int(m.get("made")) <= 0 and int(m.get("tray")) <= 0:
			continue
		var c: Vector2i = m.cell if m.get("cell") != null else World.world_to_cell(m.global_position)
		var d: int = absi(c.x - anchor.x) + absi(c.y - anchor.y)
		if d < work_d:
			work_d = d
			work = m
	if work != null:
		bed = work
		_guide_work = work
	elif _guide_work != null and not is_instance_valid(_guide_work):
		_guide_work = null
	if bed != null and bool(bed.get("lit")):
		Game.guide_lit = true
	if bed != null and (int(bed.get("made")) > int(bed.get("tray"))
			or (Net.is_client() and player != null and player.inv.count_of(IDs.I.SPORE_FIBER) > 0)):
		Game.guide_fiber = true
	# Волокно в рюкзаке само шаг не закрывает: его могли принести с другой грядки.
	# Считаем только то, что эта грядка уже выпустила.
	var step: int = _guide_fact_step()
	if step > Game.guide_latch:
		Game.guide_latch = step
	# Ремонт — отдельный шаг, защёлку не уменьшает.
	if Game.raid_damage != "" and Game.guide_latch >= 8:
		step = 9
	_fill_guide(step)


## Ближайший несделанный шаг по фактам, не по счётчику. Ремонт не откатывает защёлку.
func _guide_fact_step() -> int:
	var anchor: Vector2i = Game.base_mark_cell()
	if Game.guide_latch <= 1 and not _guide_has_frame(anchor):
		return 1
	if Game.guide_latch <= 2 and not _guide_has_door(anchor):
		return 2
	var bed = _guide_bed()
	if bed == null:
		return 3
	if not Game.guide_lit and not bool(bed.get("lit")):
		return 4
	if not Game.guide_fiber:
		return 5
	var work = _guide_work if _guide_work != null and is_instance_valid(_guide_work) else bed
	if Game.guide_latch <= 6 and not _guide_chest_at_out(work):
		return 6
	if Game.guide_latch <= 7 and not _guide_room_closed(work):
		return 7
	return 8


func _fill_guide(step: int) -> void:
	guide_step = step
	guide_pause = ""
	var touch: bool = UI.touch_on
	var place: String = tr("тап") if touch else tr("ПКМ")
	var take: String = tr("тап [E]") if touch else "[E]"
	# guide_line — ключ: карточку переводит _set_card; guide_plate — уже на языке игрока.
	match step:
		1:
			guide_line = "Поставь панель у лагеря"   # i18n: таблица
			guide_plate = tr("Выбери панель для стены · %s у лагеря") % place
		2:
			guide_line = "Поставь дверь"   # i18n: таблица
			guide_plate = tr("Выбери дверь · %s рядом с панелью") % place
		3:
			guide_line = "Поставь грядку"   # i18n: таблица
			guide_plate = tr("Выбери грядку · %s у стены") % place
			if player != null and player.inv.count_of(IDs.I.SPORE_BED) == 0:
				guide_line = "Сделай споровую грядку"   # i18n: таблица
				guide_plate = tr("Открой рецепт на карточке")
		4:
			_guide_first_beam()
		5:
			var bed = _guide_bed()
			guide_line = "Забери волокно" if bed != null and int(bed.tray) > 0 else "Дождись первого волокна"   # i18n: таблица
			guide_plate = tr("Забери волокно: %s у грядки") % take
			if bed != null and int(bed.tray) == 0:
				guide_plate = tr("Грядка растёт под белым лучом")
			guide_pause = _guide_pause_line()
			if guide_pause != "":
				guide_plate = guide_pause
		6:
			guide_line = "Поставь сундук у выхода"   # i18n: таблица
			guide_plate = tr("Поставь сундук у выхода грядки")
			guide_pause = _guide_pause_line()
			if guide_pause != "":
				guide_plate = guide_pause
		7:
			guide_line = "Закрой комнату дверью"   # i18n: таблица
			guide_plate = tr("Закрой комнату дверью: панели и дверь")
		_:
			guide_line = ""
			guide_plate = ""
	# Поломка после шага — ремонт, защёлку не уменьшаем.
	if step == 9:
		guide_line = "Почини после налёта"   # i18n: таблица
		if Game.raid_damage == "section":
			guide_plate = tr("Почини участок: дождись суток")
		else:
			guide_plate = tr("Почини: камень или хлам на устройство")


func _set_guide_card() -> void:
	var at: Vector2 = _guide_at()
	var icon: int = IDs.I.PANEL
	match guide_step:
		3, 5:
			icon = IDs.I.SPORE_BED
		4:
			icon = IDs.I.COLLECTOR
		6:
			icon = IDs.I.CHEST
		2, 7:
			icon = IDs.I.DOOR
	_set_card(guide_line, 0, 1, icon, at)


## До первого волокна подсказываем, как провести прямой луч к грядке.
func _guide_first_beam() -> void:
	_guide_collector_at = Vector2.INF
	guide_line = "Подведи белый луч"   # i18n: таблица
	guide_pause = _guide_pause_line()
	guide_plate = guide_pause
	if guide_pause != tr(SporeBed.ST_DARK):
		return
	var bed: SporeBed = _guide_bed()
	var collector: Collector = null
	var nearest := Balance.BEAM_LEN_WHITE + 1
	for machine in World.machines.values():
		if not is_instance_valid(machine) or not machine is Collector: continue
		var offset: Vector2i = machine.cell - bed.cell
		var distance := absi(offset.x) + absi(offset.y)
		if distance < nearest:
			nearest = distance
			collector = machine
	if collector == null:
		if player != null and player.inv.count_of(IDs.I.COLLECTOR) > 0:
			guide_line = "Поставь коллектор у грядки"   # i18n: таблица
			guide_plate = tr("На уровне грядки, под открытым небом")
		elif Game.has_blueprint(IDs.I.COLLECTOR):
			guide_line = "Сделай коллектор"   # i18n: таблица
			guide_plate = tr("Открой рецепт на карточке")
		return
	_guide_collector_at = collector.global_position
	if collector.raid_stopped:
		guide_line = "Почини коллектор"   # i18n: таблица
		guide_plate = tr(MachineBase.REPAIR_AFTER_RAID)
	elif not collector.sky_open:
		guide_line = "Открой небо над коллектором"   # i18n: таблица
		guide_plate = tr("Убери крышу над коллектором")
	else:
		var delta_cell := bed.cell - collector.cell
		if delta_cell.x != 0 and delta_cell.y != 0:
			guide_line = "Поставь коллектор на уровне грядки"   # i18n: таблица
			guide_plate = tr("Оставь прямой проход для луча")
		elif delta_cell.sign() != Beams.DIR[collector.dir]:
			guide_line = "Поверни коллектор к грядке"   # i18n: таблица
			guide_plate = tr("«Строить» · тап по коллектору") if UI.touch_on else tr("Правая кнопка мыши по коллектору")
		else:
			guide_plate = tr("Проверь путь от коллектора до грядки")


## Куда вести «Показать»: к устройству шага, не к выдуманной клетке.
func _guide_at() -> Vector2:
	var anchor: Vector2i = Game.base_mark_cell()
	if guide_step == 1:
		return World.cell_to_world(anchor)
	if guide_step == 4 and _guide_collector_at != Vector2.INF:
		return _guide_collector_at
	if guide_step >= 4 and guide_step <= 6:
		var bed = _guide_bed()
		if bed != null:
			return bed.global_position
	if guide_step == 2:
		var door := _guide_nearest_tile(anchor, IDs.T.DOOR)
		if door.x < 0:
			door = _guide_nearest_tile(anchor, IDs.T.DOOR_OPEN)
		if door.x >= 0:
			return World.cell_to_world(door)
	var panel: Vector2i = _guide_nearest_tile(anchor, IDs.T.ROOM_PANEL)
	if panel.x >= 0:
		return World.cell_to_world(panel)
	return World.cell_to_world(anchor)


## Грядка у метки базы. Нет метки — у капсулы. Дальняя грядка шаг не закрывает.
func _guide_bed():
	var anchor: Vector2i = Game.base_mark_cell()
	var best = null
	var best_d: int = 48
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or String(m.get("kind")) != "SporeBed":
			continue
		var c: Vector2i = World.world_to_cell(m.global_position)
		var d: int = absi(c.x - anchor.x) + absi(c.y - anchor.y)
		if d < best_d:
			best_d = d
			best = m
	return best


func _guide_has_frame(anchor: Vector2i) -> bool:
	return _guide_nearest_tile(anchor, IDs.T.ROOM_PANEL).x >= 0


func _guide_has_door(anchor: Vector2i) -> bool:
	if _guide_nearest_tile(anchor, IDs.T.DOOR).x >= 0:
		return true
	return _guide_nearest_tile(anchor, IDs.T.DOOR_OPEN).x >= 0


func _guide_nearest_tile(anchor: Vector2i, id: int) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: int = 36
	var tiles := World.tiles
	if tiles.size() != World.W * World.H:
		return best
	var x0 := maxi(0, anchor.x - 18)
	var x1 := mini(World.W, anchor.x + 19)
	for y in range(maxi(0, anchor.y - 18), mini(World.H, anchor.y + 19)):
		var row := y * World.W
		for x in range(x0, x1):
			if tiles[row + x] != id:
				continue
			var d := absi(x - anchor.x) + absi(y - anchor.y)
			if d < best_d:
				best_d = d
				best = Vector2i(x, y)
	return best


## Сундук стоит у стороны выдачи грядки, не где угодно у лагеря.
func _guide_chest_at_out(bed) -> bool:
	if bed == null or not bed.has_method("out_dir"):
		return false
	var out: Vector2i = bed.out_dir()
	# Ключ машины — клетка постановки, не центр спрайта: он на границе тайла.
	var cell: Vector2i = bed.cell + out if bed.get("cell") != null else World.world_to_cell(bed.global_position) + out
	var m = World.machines.get(cell)
	return m != null and is_instance_valid(m) and String(m.get("kind")) == "Chest"


## Комната: дверь и панели вокруг грядки, не одна панель в стороне.
func _guide_room_closed(bed) -> bool:
	if bed == null:
		return false
	var c: Vector2i = World.world_to_cell(bed.global_position)
	var panels: int = 0
	var door: bool = false
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var n: Vector2i = c + Vector2i(dx, dy)
			var id: int = World.get_tile_v(n)
			if id == IDs.T.ROOM_PANEL:
				panels += 1
			elif id == IDs.T.DOOR:
				door = true
	return door and panels >= 6


## Почему грядка стоит. Координаты — только из Beams.break_points, reason wall.
func _guide_pause_line() -> String:
	var bed = _guide_work if _guide_work != null and is_instance_valid(_guide_work) else _guide_bed()
	if bed == null:
		return ""
	if bed.raid_stopped:
		return tr(MachineBase.REPAIR_AFTER_RAID)
	if int(bed.get("tray")) >= Balance.SPORE_BED_TRAY:
		return tr("Выход полон — забери")
	if bool(bed.get("lit")):
		return ""
	if Game.is_night():
		return tr("Ночь: свет гаснет")
	var wall: Vector2i = _guide_white_wall(bed)
	if wall.x >= 0:
		return tr("Луч перекрыт: стена (%d, %d)") % [wall.x, wall.y]
	return tr(SporeBed.ST_DARK)


## Белая стена на луче к этой грядке. Нет честной клетки — (-1, -1), не выдумка.
func _guide_white_wall(bed) -> Vector2i:
	if World.beams == null:
		return Vector2i(-1, -1)
	var bed_c: Vector2i = World.world_to_cell(bed.global_position)
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: int = World.W + World.H
	for p in World.beams.break_points:
		if str(p.get("reason", "")) != "wall":
			continue
		if (int(p.get("color", 0)) & 7) != 7:
			continue
		var cell: Vector2i = p.get("cell", Vector2i(-1, -1))
		if not World.in_bounds(cell.x, cell.y):
			continue
		if not World.is_solid_cell(cell) and World.get_tile_v(cell) != IDs.T.ROOM_PANEL:
			continue
		var offset := bed_c - cell
		var d := maxi(absi(offset.x), absi(offset.y))
		if d >= best_d:
			continue
		var reach: Dictionary = p.get("reach", {})
		for dir in reach:
			if offset == Beams.DIR[int(dir)] * d and d <= int(reach[dir]):
				best_d = d
				best = cell
				break
	return best


## «Скрыть» на правом краю карточки, «?» рядом, когда помощь погашена.
## Оба в нижней трети на телефоне. В BUTTONS боя их нет.
func _lay_guide_buttons(L: Dictionary, card: Rect2) -> void:
	if _guide_hide == null:
		return
	var show_hide: bool = _guide_owns_card()
	_guide_hide.visible = show_hide
	_guide_hide.mouse_filter = Control.MOUSE_FILTER_STOP if show_hide else Control.MOUSE_FILTER_IGNORE
	if show_hide:
		var button := _guide_hide as Button
		button.text = "×" if UI.touch_on else tr("Скрыть")
		button.tooltip_text = "Скрыть подсказки"
		var bs := button.get_combined_minimum_size()
		var br := Rect2(card.end - bs, bs)
		_guide_hide.position = br.position
		_guide_hide.size = br.size
		L["guide_hide"] = br
	var show_help: bool = Game.help_hidden and _workshop_available()
	_place_help_button(L, show_help, card)


func _lay_guide_help_band(L: Dictionary, band: float) -> void:
	if not Game.help_hidden or not _workshop_available():
		if _guide_help != null:
			_guide_help.visible = false
		return
	var h: float = size.y
	var y: float = maxf(band, h - 36.0)
	var r: Rect2 = Rect2(size.x - 36.0, y, 28.0, 28.0)
	if L.has("hotbar"):
		var hb: Rect2 = L["hotbar"]
		r.position = Vector2(hb.end.x + 4.0, hb.position.y)
		if r.end.x > size.x - 2.0:
			r.position.x = hb.position.x - r.size.x - 4.0
	_place_help_button(L, true, r)


## Кнопка «?» у цели (помощь погашена): сторона и зазор до полосы цели, логические px.
const HELP_W: float = 28.0
const HELP_GAP: float = 4.0


func _place_help_button(L: Dictionary, on: bool, near: Rect2) -> void:
	if _guide_help == null:
		return
	_guide_help.visible = on
	_guide_help.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	if not on:
		return
	var r: Rect2 = Rect2(near.end.x + HELP_GAP, near.position.y, HELP_W, minf(HELP_W, near.size.y))
	if r.end.x > size.x - 2.0:
		r.position.x = maxf(2.0, near.position.x - r.size.x - HELP_GAP)
	_guide_help.position = r.position
	_guide_help.size = r.size
	L["guide_help"] = r


func _hide_guide_hide() -> void:
	if _guide_hide != null:
		_guide_hide.visible = false
		_guide_hide.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _place_guide_help_alone() -> void:
	if _guide_help == null:
		return
	if not Game.help_hidden or not _workshop_available():
		_guide_help.visible = false
		return
	if _lay.has("guide_help"):
		var r: Rect2 = _lay["guide_help"]
		_guide_help.visible = true
		_guide_help.mouse_filter = Control.MOUSE_FILTER_STOP
		_guide_help.position = r.position
		_guide_help.size = r.size


func _place_guide_buttons(card: Rect2) -> void:
	_lay_guide_buttons(_lay, card)


func _guide_button(label: String, cb: Callable) -> Button:
	var b: Button = Button.new()
	b.text = label
	# Кнопка на плашке с рамкой: плоский серый «?» без фона на мире терялся, и было не понять,
	# что это кнопка, которая возвращает подсказки.
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = C_PLATE
	box.border_color = Color(C_INTERACT, 0.8)
	box.set_border_width_all(1)
	box.content_margin_left = 6.0
	box.content_margin_right = 6.0
	for state in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, box)
	b.add_theme_color_override("font_color", C_INTERACT)
	b.add_theme_color_override("font_hover_color", C_LINE)
	b.add_theme_font_size_override("font_size", UI.FONT["body"] if label == "?" else UI.FONT["small"])
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.visible = false
	b.pressed.connect(cb)
	add_child(b)
	return b


func _on_guide_hide() -> void:
	Game.help_hidden = true
	_state_t = 0.0


func _on_guide_help() -> void:
	Game.help_hidden = false
	_state_t = 0.0


## Карточка «Сейчас» молчит: съёмка без неё или мастерская (ADR-011) — там заданий нет,
## игрок сам решает, что строить.
func _cards_off() -> bool:
	return quiet_card or Game.creative


## Записать карточку. Текст длиннее 6 слов режется — полный текст глав правит G*.
## text — русский ключ (из таблиц игры и глав) или строка, уже собранная на языке игрока:
## переводит здесь, при показе (ADR-013, Л1д). Ключ «Сделай …» — карточка рецепта.
# i18n: таблицы _set_card
func _set_card(text: String, have: int, need: int, icon: int, at: Vector2) -> void:
	card_mix = false
	_card_recipe = text.begins_with("Сделай")   # i18n: нет — сверка с ключом карточки
	if Game.creative:
		# Мастерская: ни текста, ни счёта, ни стрелки «до брёвен 29 шагов» у края экрана.
		card_text = ""
		card_have = 0
		card_need = 0
		card_icon = -1
		card_at = Vector2.INF
		return
	card_text = "" if _cards_off() else _card_words(tr(text), CARD_WORDS)
	card_have = maxi(0, have)
	card_need = maxi(0, need)
	card_icon = icon
	card_at = at if at is Vector2 else Vector2.INF


## Подсказка этапа. На тач длинная десктопная строка не влезает в плашку.
func _mission_help() -> String:
	var raw: String = String(Game.mission.hint)
	if UI.touch_on and raw.contains("забери и поставь"):   # i18n: нет — сверка с ключом
		return tr("Забери горелку и поставь на метку")
	return _one_hint(device_words(tr(raw)))


## Шаг обучения: самый дальний выполненный признак (вперёд — сразу, назад — никогда).
## В главе кампании вместо цепочки — подсказка этапа (Mission.hint).
func _compute_tutorial() -> void:
	if Game.in_mission():
		tutorial_text = _mission_help()
		return
	if tutorial_step == Tut.DONE:
		tutorial_text = ""
		return
	var lvl: int = Tut.DIG
	var clay: int = 0
	var stone: int = 0
	if player != null:
		clay = player.inv.count_of(IDs.I.CLAY)
		stone = player.inv.count_of(IDs.I.STONE)
	# Питания нет (#170): камень и глина → крафт горелки → поставить → терминал.
	# Цепочку закрывает прочитанный терминал (tasks_done), а не этап 1:
	# горелка ставится раньше, и шаг «держи E» должен успеть показаться.
	if Game.tasks_done > 0 or Game.objective_stage >= 4:
		lvl = Tut.DONE
	elif player != null and _burner_near():
		lvl = Tut.TERMINAL
	elif player != null and player.inv.count_of(IDs.I.BURNER) > 0:
		lvl = Tut.PLACE
	elif clay >= TUT_CLAY and stone >= TUT_STONE:
		lvl = Tut.CRAFT
	tutorial_step = maxi(tutorial_step, lvl)
	var bagged: bool = player != null and player.inv.count_of(IDs.I.BURNER) > 0 and not player.inv.in_hotbar(IDs.I.BURNER)
	tutorial_text = tutorial_line(tutorial_step, stone, clay, bagged)


## Строка шага обучения для этого устройства ("" — обучение пройдено): на телефоне — про
## палец и кнопки слоя, на компьютере — про клавиши. stone и clay — сколько уже накопано;
## bagged — горелка сделана, но лежит в рюкзаке, а не в хотбаре.
func tutorial_line(step: int, stone: int, clay: int, bagged: bool = false) -> String:
	var n: int = int(TUT_NUM.get(step, 4))
	match step:
		Tut.DIG:
			return tr("%d/4 Копай: %s — камень %d/%d, глина %d/%d") % [n,
					tr("тап") if UI.touch_on else tr("ЛКМ"), mini(stone, TUT_STONE), TUT_STONE,
					mini(clay, TUT_CLAY), TUT_CLAY]
		Tut.CRAFT:
			# Раньше «Крафт: I»: на телефоне клавиши I нет, а на компьютере карточка начала
			# игры и «Управление» называют Tab.
			return (tr("%d/4 Крафт: «рюкзак» — «Горелка»") if UI.touch_on else tr("%d/4 Крафт: Tab — «Горелка»")) % n
		Tut.PLACE:
			if bagged:
				# Хотбар был занят — горелка легла в рюкзак. «Выбери в хотбаре» тут обман: внизу
				# экрана её нет, и ребёнок не знает, где искать.
				return (tr("%d/4 Горелка в рюкзаке: тапни её, потом хотбар") if UI.touch_on
						else tr("%d/4 Горелка в рюкзаке: переложи её в хотбар")) % n
			return (tr("%d/4 Горелка: выбери в хотбаре, тап у базы") if UI.touch_on else tr("%d/4 Горелка: ПКМ — у базы")) % n
		Tut.TERMINAL:
			return tr("%d/4 Терминал: держи [E]") % n
	return ""


## Первые n слов, без обрезки «…». Пустая строка остаётся пустой.
static func _card_words(text: String, n: int) -> String:
	var parts: PackedStringArray = text.split(" ", false)
	if parts.size() <= n:
		return " ".join(parts)
	var cut: PackedStringArray = PackedStringArray()
	for i in n:
		cut.append(parts[i])
	return " ".join(cut)


## Подсказка этапа — одна фраза: до первого «·», без склейки клавиш.
static func _one_hint(text: String) -> String:
	var i: int = text.find("·")
	if i < 0:
		return text.strip_edges()
	return text.substr(0, i).strip_edges()


## Маркер цели: на экране — мигающая рамка, за краем — стрелка.
func _update_card_mark() -> void:
	var on: bool = false
	var cell: Vector2i = Vector2i(-9999, -9999)
	if card_at != Vector2.INF and player != null and player.camera != null:
		cell = World.world_to_cell(card_at)
		var sr: Rect2 = get_viewport().get_canvas_transform() * World.cell_rect(cell)
		var vis: Rect2 = get_viewport().get_visible_rect().grow(-8.0)
		on = vis.encloses(sr)
	var blink: int = int(Game.game_time * 4.0) % 2
	# Стрелка у края экрана: число на ней — шаги до цели. Слой стрелки перерисовывался только
	# при смене цели, и число застывало, пока герой шёл. Теперь — на каждой новой клетке,
	# а под открытым окном (рюкзак, дневник, пауза) стрелка прячется.
	var dist: int = _card_distance()
	var covered: bool = UI.blocking()
	var arrow_stale: bool = not on and (dist != _card_dist or covered != _card_covered)
	_card_dist = dist
	_card_covered = covered
	if on != card_mark_on or cell != _card_cell or (on and blink != _card_blink):
		card_mark_on = on
		_card_cell = cell
		_card_blink = blink
		# Рамка цели — в мире, стрелка — на слое HUD. Оба слоя, чтобы не осталась
		# стрелка, когда цель вошла в кадр, и наоборот.
		_redraw_world_mark()
		if _mark != null:
			_mark.queue_redraw()
	elif arrow_stale and _mark != null:
		_mark.queue_redraw()


## Шагов до цели карточки по клеткам (по горизонтали и вертикали); −1 — цели нет.
func _card_distance() -> int:
	if card_at == Vector2.INF or player == null:
		return -1
	var cell: Vector2i = World.world_to_cell(card_at)
	var here: Vector2i = World.world_to_cell(player.global_position)
	return absi(cell.x - here.x) + absi(cell.y - here.y)


## Клик или тап по карточке: камера на 2 с уезжает к цели и возвращается.
## Герой, мир и сейв не двигаются — только смещение камеры.
func _on_card_input(event: InputEvent) -> void:
	var pressed: bool = false
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		pressed = mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT
	elif event is InputEventScreenTouch:
		pressed = (event as InputEventScreenTouch).pressed
	if not pressed:
		return
	# «Сделай горелку / зеркало / смеситель»: тап открывает рюкзак на нужном рецепте.
	if _card_recipe and card_icon > 0 and player != null:
		_card_hit.accept_event()
		UI.open_craft(card_icon)
		return
	if card_at == Vector2.INF or player == null or player.camera == null:
		return
	_card_hit.accept_event()
	var cam: Camera2D = player.camera
	if not _card_looking:
		_card_cam_back = cam.position
	_card_looking = true
	card_look_left = CARD_LOOK_SEC
	_card_cam_aim = card_at - player.global_position
	# Сглаживание включено и каждый кадр тянет смещение к нулю. Показ держит цель,
	# пока не кончится; reset_smoothing здесь оставил бы камеру на цели навсегда.
	var smooth: bool = cam.position_smoothing_enabled
	cam.position_smoothing_enabled = false
	cam.position = _card_cam_aim
	cam.position_smoothing_enabled = smooth


## Сценарий кончился посреди показа: камера и флаги не должны утечь в следующий.
## Иначе guide_touch оставляет смещение, а guide_show принимает его за «до».
func cancel_card_look() -> void:
	_card_looking = false
	card_look_left = 0.0
	_card_cam_back = Vector2.ZERO
	_card_cam_aim = Vector2.ZERO
	if player != null and is_instance_valid(player) and player.camera != null:
		var cam: Camera2D = player.camera
		var smooth: bool = cam.position_smoothing_enabled
		cam.position_smoothing_enabled = false
		cam.position = Vector2.ZERO
		cam.position_smoothing_enabled = smooth


## Показ цели кончился — камера встаёт обратно на героя.
func _update_card_look(delta: float) -> void:
	if not _card_looking:
		return
	if player == null or not is_instance_valid(player) or player.camera == null:
		_card_looking = false
		card_look_left = 0.0
		return
	var cam: Camera2D = player.camera
	card_look_left -= delta
	if card_look_left > 0.0:
		# Сглаживание за кадр стирает смещение. Держим цель, пока показ не кончился.
		var hold: bool = cam.position_smoothing_enabled
		cam.position_smoothing_enabled = false
		cam.position = _card_cam_aim
		cam.position_smoothing_enabled = hold
		return
	_card_looking = false
	card_look_left = 0.0
	# Без reset_smoothing: он запоминает текущий кадр и дотягивает к нулю.
	var back: bool = cam.position_smoothing_enabled
	cam.position_smoothing_enabled = false
	cam.position = _card_cam_back
	cam.position_smoothing_enabled = back


## Горелка рядом с героем — шаг «поставить» пройден. Питания больше нет (#170).
func _burner_near() -> bool:
	if player == null:
		return false
	var pc: Vector2i = World.world_to_cell(player.global_position)
	for dy in range(-3, 4):
		for dx in range(-8, 9):
			var m = World.machines.get(pc + Vector2i(dx, dy))
			if m != null and m.kind == "Burner":
				return true
	return false


## Целых секунд до ночи (вверх) в сумерках, иначе -1.
func _night_countdown() -> int:
	# В мастерской ночь ничем не грозит: отсчёта «до ночи» там нет.
	if not Game.is_dusk() or Game.creative:
		return -1
	return int(ceil((Balance.NIGHT_START - Game.time_of_day) * Balance.DAY_LENGTH))


## Подпись отсчёта. На телефоне короче: полная строка на body не влезает
## в щель 512 лог. px между стиком и боем, и секунды пропадали (#310).
func _countdown_label() -> String:
	if UI.touch_on:
		return tr("НОЧЬ %d с") % night_countdown
	return tr("НОЧЬ ЧЕРЕЗ %d с") % night_countdown


# ------------------------------------------------------------ МИНИКАРТА

## Прямоугольник миникарты. На ПК — правый верх. На телефоне — из раскладки
## (ужатая карта в нижней трети) или пусто, если в треть не влезла.
func _map_rect_now() -> Rect2:
	if UI.touch_on:
		_ensure_layout()
		return _lay.get("map", Rect2())
	return Rect2(size.x - MAP_OFFSET.x, MAP_OFFSET.y, MAP_SIZE.x, MAP_SIZE.y)


## Пиксели миникарты (py * MAP_SIZE.x + px), под которыми в небе стоит постройка.
var _built_px: Dictionary = {}


func _update_map(delta: float) -> void:
	_map_check_t -= delta
	if _map_check_t <= 0.0:
		_map_check_t = MAP_CHECK_SEC
		if _bake_map_if_changed():
			_map.queue_redraw()
		elif _apply_sky_changes():
			_map_tex.update(_map_img)
			_map.queue_redraw()
		# Решётки ставит/снимает игрок (#31), копатель их ломает — сверка раз в
		# MAP_CHECK_SEC по ~15 вентиляциям.
		var vs: int = _vents_signature()
		if vs != _vent_sig:
			_vent_sig = vs
			_map.queue_redraw()
	if _fog_dirty:
		_fog_dirty = false
		_fog_tex.update(_fog_img)
		_map.queue_redraw()
	var r: Rect2 = _map_rect_now()
	if r != _map_rect:
		_map_rect = r
		_map.queue_redraw()
	if player == null:
		return
	var pc: Vector2i = World.world_to_cell(player.global_position)
	var dot: Vector2i = Vector2i(int(float(pc.x * MAP_SIZE.x) / float(World.W)),
			int(float(pc.y * MAP_SIZE.y) / float(World.H)))
	if dot != _map_dot:
		_map_dot = dot
		_map.queue_redraw()
	if raid_cell != _map_raid:
		_map_raid = raid_cell
		_map.queue_redraw()


## Сверить рельеф с запечённым и при отличии перерисовать текстуру.
## Одна сверка — MAP_SIZE.x чтений тайлов; запекание — столько же fill_rect.
func _bake_map_if_changed() -> bool:
	if World.surface.is_empty():
		return false
	var sig: PackedInt32Array = PackedInt32Array()
	sig.resize(MAP_SIZE.x * 2)
	for px in MAP_SIZE.x:
		var x: int = mini(World.W - 1, int(float(px) * float(World.W) / float(MAP_SIZE.x)))
		var top: int = World.surface[x]
		sig[px * 2] = top
		sig[px * 2 + 1] = World.get_tile(x, top)
	if sig == _map_sig:
		return false
	_map_sig = sig
	stat_map_bakes += 1
	_map_img.fill(Color(0, 0, 0, 0))
	var sy: float = float(MAP_SIZE.y) / float(World.H)
	for px in MAP_SIZE.x:
		var c: Color = C_MAP_TOP
		var tid: int = sig[px * 2 + 1]
		if tid == IDs.T.SAND:
			c = C_MAP_SAND
		elif tid == IDs.T.STONE:
			c = C_MAP_STONE
		var y0: int = clampi(int(float(sig[px * 2]) * sy), 0, MAP_SIZE.y - 1)
		if y0 > 0:
			_map_img.fill_rect(Rect2i(px, 0, 1, y0), C_MAP_SKY)
		_map_img.fill_rect(Rect2i(px, y0, 1, MAP_SIZE.y - y0), c)
	_apply_sky_changes()
	for fi in _built_px:
		_paint_sky_px(int(fi) % MAP_SIZE.x, int(fi) / MAP_SIZE.x, true)
	_map_tex.update(_map_img)
	return true


## Разобрать World.sky_changes: пиксели над изменившимися клетками неба. true — что-то
## перерисовано. Список переполнился — пересобрать небо целиком.
func _apply_sky_changes() -> bool:
	var ch: PackedInt32Array = World.sky_changes
	if ch.is_empty():
		return false
	if ch.size() >= World.SKY_CHANGES_MAX:
		_scan_sky_built()
		World.sky_changes.clear()
		return true
	var ww: int = World.W
	var done: Dictionary = {}
	for idx in ch:
		var px: int = (idx % ww) * MAP_SIZE.x / ww
		var py: int = (idx / ww) * MAP_SIZE.y / World.H
		var fi: int = py * MAP_SIZE.x + px
		if done.has(fi):
			continue
		done[fi] = true
		var built: bool = _sky_px_built(px, py)
		if built:
			_built_px[fi] = true
		else:
			_built_px.erase(fi)
		_paint_sky_px(px, py, built)
	World.sky_changes.clear()
	return true


## Есть ли в клетках под пикселем миникарты твёрдая постройка выше рельефа.
## Листва — нет: кроны деревьев на карте были бы рябью.
func _sky_px_built(px: int, py: int) -> bool:
	# Клетки пикселя — ровно те, что прямое отображение (c · MAP / мир) кладёт в этот
	# пиксель: обратное деление с отбрасыванием теряло крайний ряд.
	var x0: int = (px * World.W + MAP_SIZE.x - 1) / MAP_SIZE.x
	var x1: int = ((px + 1) * World.W + MAP_SIZE.x - 1) / MAP_SIZE.x
	var y0: int = (py * World.H + MAP_SIZE.y - 1) / MAP_SIZE.y
	var y1: int = ((py + 1) * World.H + MAP_SIZE.y - 1) / MAP_SIZE.y
	for x in range(x0, mini(x1, World.surface.size())):
		var top: int = World.surface[x]
		for y in range(y0, mini(y1, top)):
			var t: int = World.get_tile(x, y)
			if t != IDs.T.LEAVES and DB.tile_solid(t):
				return true
	return false


## Пиксель неба: постройка или небо. Пиксели рельефа (ниже его верха) не трогаем.
func _paint_sky_px(px: int, py: int, built: bool) -> void:
	if World.surface.is_empty():
		return
	var x: int = mini(World.W - 1, int(float(px) * float(World.W) / float(MAP_SIZE.x)))
	var y0: int = clampi(int(float(World.surface[x]) * float(MAP_SIZE.y) / float(World.H)), 0, MAP_SIZE.y - 1)
	if py >= y0:
		return
	_map_img.set_pixel(px, py, C_MAP_BUILT if built else C_MAP_SKY)


## Новый мир или загрузка: найти все постройки в небе заново (одна проверка на
## пиксель неба — около двух тысяч пикселей).
func _scan_sky_built() -> void:
	_built_px.clear()
	if World.surface.is_empty():
		return
	for px in MAP_SIZE.x:
		var x: int = mini(World.W - 1, int(float(px) * float(World.W) / float(MAP_SIZE.x)))
		var y0: int = clampi(int(float(World.surface[x]) * float(MAP_SIZE.y) / float(World.H)), 0, MAP_SIZE.y - 1)
		for py in y0:
			if _sky_px_built(px, py):
				_built_px[py * MAP_SIZE.x + px] = true


## Терминалы руин, которые видны на миникарте: только под открытым туманом. Отдельной
## функцией — её зовут и слой карты, и автотест. Сам слой вне _draw звать нельзя: движок
## пишет ошибку на каждый вызов рисования (так в логе --test набегало 17 строк шума).
func map_ruin_terminals() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for t in World.terminals:
		if int(World.terminal_chapters.get(t, -1)) < Lore.BASE_TERMINALS:
			continue
		if map_explored_at(t):
			out.append(t)
	return out


func _draw_map_layer() -> void:
	var t0: int = Time.get_ticks_usec()
	stat_map_redraws += 1
	if World.surface.is_empty():
		return
	var r: Rect2 = _map_rect
	var c: Control = _map
	if r.size.x < 1.0:
		return
	c.draw_rect(r, C_PLATE)
	# ПК: r == MAP_SIZE, rect совпадает с draw_texture. Тач: текстура вписана.
	# Нативный размер (ПК, 186×52) — draw_texture: тест миникарты зовёт слой вне
	# _draw, а draw_texture_rect там падает. Ужатая карта телефона — только в _draw.
	# В мастерской (ADR-011) тумана войны нет — и миникарта открыта целиком.
	var fog: bool = not Game.creative
	if r.size == Vector2(MAP_SIZE):
		c.draw_texture(_map_tex, r.position)
		if fog:
			c.draw_texture(_fog_tex, r.position)
	else:
		c.draw_texture_rect(_map_tex, r, false)
		if fog:
			c.draw_texture_rect(_fog_tex, r, false)
	c.draw_rect(r, Color(C_LINE, 0.25), false, 1.0)
	var sx: float = r.size.x / float(World.W)
	var sy: float = r.size.y / float(World.H)
	# Терминалы руин — только под открытым туманом. Иначе разрез миникарты
	# (сталь комнаты под травой) ведёт к плюшке, как точки на карте.
	var ruin_terms: Array[Vector2i] = map_ruin_terminals()
	for t in ruin_terms:
		var tp: Vector2 = (r.position + Vector2((float(t.x) + 0.5) * sx, (float(t.y) + 0.5) * sy)).floor()
		c.draw_rect(Rect2(tp - Vector2(1, 1), Vector2(3, 3)), C_BIO)
	# Значок деревни — только когда её место открыто: иначе миникарта подсказывает
	# спрятанный Мурград (docs/hidden_village.md) раньше, чем ребёнок его нашёл.
	if village_on_map():
		var vp: Vector2 = (r.position + Vector2((float(World.village_cell.x) + 0.5) * sx,
				(float(World.village_cell.y) - 1.0) * sy)).floor()
		c.draw_rect(Rect2(vp - Vector2(2, 1), Vector2(5, 3)), C_MAP_VILLAGE)
		c.draw_rect(Rect2(vp - Vector2(1, 2), Vector2(3, 1)), C_MAP_VILLAGE)
	# Вентиляции и решётки (#31) — только под открытым туманом.
	var nv: int = 0
	var ng: int = 0
	for v in World.vents:
		if not map_explored_at(v):
			continue
		var vp: Vector2 = (r.position + Vector2((float(v.x) + 0.5) * sx, (float(v.y) + 0.5) * sy)).floor()
		if WorldFX.is_vent_sealed(v):
			ng += 1
			c.draw_rect(Rect2(vp - Vector2(2, 2), Vector2(5, 5)), C_FRAME)
			c.draw_rect(Rect2(vp - Vector2(2, 0), Vector2(5, 1)), C_PLATE_HI)
		else:
			# Открытая вентиляция — отсюда лезут фантомы: цвет угрозы.
			nv += 1
			c.draw_rect(Rect2(vp - Vector2(2, 2), Vector2(5, 5)), C_DANGER)
	_draw_raid_map_dot(c)
	stat_map_vents = nv
	stat_map_grates = ng
	# Активное ядро (нет ядра — точка не рисуется: лагерь и так виден рельефом).
	if Game.core_placed():
		var bp: Vector2 = r.position + Vector2(Game.core_cell.x * sx, Game.core_cell.y * sy)
		c.draw_rect(Rect2(bp - Vector2(3, 3), Vector2(6, 6)), C_BIO)
	# Маячки товарищей (MP-J, § 4.7): только по правилу — рядом или в зоне питания.
	for i in range(0, _team_dots.size(), 3):
		var tp: Vector2 = r.position + Vector2(_team_dots[i], _team_dots[i + 1])
		c.draw_rect(Rect2(tp - Vector2(2, 2), Vector2(5, 5)), C_PLATE)
		c.draw_rect(Rect2(tp - Vector2(1, 1), Vector2(3, 3)), Avatar.tag_color(_team_dots[i + 2]))
	# Игрок — квадрат цвета скафандра в светлой рамке
	if player:
		var pp: Vector2 = r.position + Vector2(_map_dot)
		c.draw_rect(Rect2(pp - Vector2(3, 3), Vector2(6, 6)), C_LINE)
		c.draw_rect(Rect2(pp - Vector2(2, 2), Vector2(4, 4)), C_HP)
	c.draw_string(ThemeDB.fallback_font, r.position + Vector2(4, 15), tr("КАРТА"),
			HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], Color(C_LINE, 0.6))
	var dt: int = Time.get_ticks_usec() - t0
	stat_us += dt
	stat_map_us += dt


## Подпись состава вентиляций: число и какие запечатаны (битами по порядку).
func _vents_signature() -> int:
	var sig: int = World.vents.size()
	for i in World.vents.size():
		if WorldFX.is_vent_sealed(World.vents[i]):
			sig = sig * 31 + i + 1
	return sig


# ------------------------------------------------------------ ТУМАН НА МИНИКАРТЕ (#59)

## Клетка мира, по которой решается, открыт ли пиксель миникарты (центр пикселя).
func _map_cell(px: int, py: int) -> Vector2i:
	return Vector2i(mini(World.W - 1, int((float(px) + 0.5) * float(World.W) / float(MAP_SIZE.x))),
			mini(World.H - 1, int((float(py) + 0.5) * float(World.H) / float(MAP_SIZE.y))))


## Карта исследования заменена: всё чёрное, потом открываем по ней (после
## загрузки #37 — полный проход по пикселям, при новом мире карта ещё пуста).
func _on_explored_reset() -> void:
	_fog_img.fill(Color(C_PLATE, 1.0))   # туман — та же сливовая плашка, непрозрачная
	_fog_open.fill(0)
	_fog_dirty = true
	# Новый мир или загрузка: постройки в небе — заново, рельеф пересоберётся.
	World.sky_changes.clear()
	_scan_sky_built()
	_map_sig = PackedInt32Array()
	# И зовы хозяйства — заново: те, с которыми мир пришёл, колокольчик считает молча.
	reset_calls()
	if World.explore_cells == 0:
		return
	for py in MAP_SIZE.y:
		# Ряд пикселей, под которым ни одной открытой клетки, — одна нативная проверка.
		var row: int = _map_cell(0, py).y * World.W
		if not World.explored.slice(row, row + World.W).has(1):
			continue
		for px in MAP_SIZE.x:
			_open_fog_px(px, py)


## Открылись клетки: смотрим только пиксели миникарты под новыми клетками.
func _on_explored(_rect: Rect2i) -> void:
	var ww: int = World.W
	var hh: int = World.H
	var mw: int = MAP_SIZE.x
	var mh: int = MAP_SIZE.y
	var last: int = -1
	for idx in World.explore_new:
		var px: int = (idx % ww) * mw / ww
		var py: int = (idx / ww) * mh / hh
		var fi: int = py * mw + px
		if fi == last or _fog_open[fi] != 0:
			continue
		last = fi
		_open_fog_px(px, py)


func _open_fog_px(px: int, py: int) -> void:
	if World.is_explored(_map_cell(px, py)):
		_fog_open[py * MAP_SIZE.x + px] = 1
		_fog_img.set_pixel(px, py, Color(0, 0, 0, 0))
		_fog_dirty = true


## Значок Мурграда на миникарте: деревня есть и её место уже открыто (туман снят над
## улицей). До того — ни точки: спрятанный Мурград ищут по табличкам и мурчанию.
func village_on_map() -> bool:
	if World.village_cell.x < 0:
		return false
	return World.is_explored(World.village_cell + Vector2i(0, -2)) \
			or World.is_explored(World.village_cell + Vector2i(-20, -2)) \
			or World.is_explored(World.village_cell + Vector2i(20, -2))


## Открыт ли туман миникарты над клеткой мира (для сценария fog_reveal).
func map_explored_at(c: Vector2i) -> bool:
	var px: int = clampi(c.x * MAP_SIZE.x / World.W, 0, MAP_SIZE.x - 1)
	var py: int = clampi(c.y * MAP_SIZE.y / World.H, 0, MAP_SIZE.y - 1)
	return _fog_open[py * MAP_SIZE.x + px] != 0


## Клавиша «W» над лианой: герой стоит на земле под лианой, которая висит до самой земли
## (у ствола Большого дерева, к небесному островку). Своя метка, не рамка E: у лагеря рядом с
## лианой стоит терминал, и рамка с плашкой заняты им. На телефоне вместо буквы — стрелка
## вверх: там лезут джойстиком. Пустая рамка — метки нет.
func _liana_key_rect() -> Rect2:
	if player == null or player.sleeping or player.house != null or not player.under_liana():
		return Rect2()
	return _cell_rect(World.world_to_cell(player.global_position) + Vector2i(0, -2))


## Нарисована ли метка над лианой (для сценария).
func liana_key_visible() -> bool:
	return _mark_liana.size != Vector2.ZERO


## Что нарисовано на метке над лианой: «W», на телефоне — «↑» (стрелка), "" — метки нет.
func liana_key() -> String:
	if not liana_key_visible():
		return ""
	return LIANA_ARROW if UI.touch_on else "W"


## Метка над лианой на телефоне: стрелка вверх (рисуется, шрифту её знать не надо).
const LIANA_ARROW: String = "↑"   # i18n: нет


# ------------------------------------------------------------ РАМКА ИНТЕРАКТИВА
## ADR-003 § 3.2: рамка цвета `interact` вокруг объекта, с которым сработает E,
## и клавиша «E» над ним. Рисуется в мировых px (_world_mark): камера, тряска
## и зум двигают её вместе с клеткой. Экранный кэш в _process отставал на кадр
## (#211) — сглаживание камеры пишет canvas transform после idle. mark_rect
## остаётся для сценариев: экранный прямоугольник клетки, пересчитанный в _draw.

func _update_mark() -> void:
	var pr: float = _interact_progress()
	var changed: bool = _hint_target != _mark_world or _hint_lift != _mark_lift or _hint_key != _mark_key \
			or _liana_key != _mark_liana
	if changed:
		_mark_world = _hint_target
		_mark_lift = _hint_lift
		_mark_key = _hint_key
		_mark_liana = _liana_key
		_mark_progress = pr
		_redraw_world_mark()
	elif absf(pr - _mark_progress) > 0.03:
		# Плашка «E» наполняется при удержании (разбор постройки): слой
		# перерисовываем, только когда полоса изменилась заметно — перерисовка
		# каждый кадр (с текстом!) съедала бы кадр хоста.
		_mark_progress = pr
		if _mark_world.size != Vector2.ZERO:
			_redraw_world_mark()


## Есть ли рамка интерактива. Не mark_rect: тот пишется в _draw и в _process ещё пуст.
func mark_visible() -> bool:
	return _mark_world.size != Vector2.ZERO


## Какая клавиша нарисована над рамкой: «E», «X» (только забрать) или "" — клавиши нет.
func mark_key() -> String:
	return _mark_key if mark_visible() else ""


## Точка мира внутри клетки рамки. Допуск — клетка: центр машины на середине,
## а клетка рисуется от угла.
func mark_on_world(world_pos: Vector2) -> bool:
	if _mark_world.size == Vector2.ZERO:
		return false
	return _mark_world.grow(float(World.TILE)).has_point(world_pos)


## Точка мира — на клавише «E» над целью (с запасом под палец): тап по ней на телефоне — то
## же, что кнопка E (TouchControls._use_tap). Дети из Roblox жмут на сам значок.
func use_key_at(world_pos: Vector2) -> bool:
	if _mark_world.size == Vector2.ZERO or _mark_key != "E":
		return false
	var zoom: float = get_viewport().get_canvas_transform().get_scale().x
	if zoom < 0.01:
		zoom = 1.0
	var r: Rect2 = _mark_world.grow(MARK_GROW / zoom)
	var box: float = 22.0 / zoom
	var key: Rect2 = Rect2(r.get_center().x - box * 0.5, r.position.y - 6.0 / zoom - box - _mark_lift, box, box)
	return key.grow(USE_KEY_SLOP / zoom).has_point(world_pos)


## Экранный прямоугольник рамки при текущей камере (не кэш прошлого кадра).
func mark_live_rect() -> Rect2:
	if _mark_world.size == Vector2.ZERO:
		return Rect2()
	return get_viewport().get_canvas_transform() * _mark_world


## На сколько экранных px рамка уехала от клетки предмета при текущей камере.
## Клетка мировая, поэтому цифра — 0: сдвиг камеры двигает рамку вместе с ней.
## До #211 кэш _process отставал от сглаживания (на прыжке — 7 px).
func mark_screen_lag() -> float:
	if _mark_world.size == Vector2.ZERO or player == null:
		return -1.0
	var cell: Vector2i = World.world_to_cell(_mark_world.get_center())
	var live: Rect2 = mark_live_rect()
	var expect: Rect2 = get_viewport().get_canvas_transform() * World.cell_rect(cell)
	return live.position.distance_to(expect.position)


## Экранный прямоугольник рамки. Считается в _draw мирового слоя — там canvas
## transform уже тот, которым рисуется кадр. Из _process его читать нельзя:
## сглаживание камеры пишет трансформ после idle (#211).
func _sync_mark_rect() -> void:
	if _mark_world.size == Vector2.ZERO:
		mark_rect = Rect2i()
		return
	var sr: Rect2 = get_viewport().get_canvas_transform() * _mark_world
	mark_rect = Rect2i(sr.position.round(), sr.size.round())


func _drop_world_mark() -> void:
	if _world_mark != null and is_instance_valid(_world_mark):
		_world_mark.queue_free()
	_world_mark = null
	if _build_fx != null and is_instance_valid(_build_fx):
		_build_fx.queue_free()
	_build_fx = null
	if _farm_links != null and is_instance_valid(_farm_links):
		_farm_links.queue_free()
	_farm_links = null


func _redraw_world_mark() -> void:
	if _world_mark != null and is_instance_valid(_world_mark):
		_world_mark.queue_redraw()


## Материал мирового слоя подсказок (Emission, all_emit): рамка интерактива, клавиша «E» и
## рамка цели ночью остаются яркими — CanvasModulate мира их не гасит.
func set_mark_material(m: Material) -> void:
	if _world_mark != null and is_instance_valid(_world_mark):
		_world_mark.material = m


## Доля удержания E (0..1): разбор постройки или чтение терминала.
func _interact_progress() -> float:
	if player == null:
		return 0.0
	return clampf(float(player.task_progress), 0.0, 1.0)


## Стрелка цели карточки — экранная, её слой по-прежнему в HUD.
## stat_mark_redraws считает мировую рамку (_draw_world_mark), не стрелку.
func _draw_mark_layer() -> void:
	var t0: int = Time.get_ticks_usec()
	_draw_card_arrow()
	_draw_raid_arrow()
	_draw_wave_arrow()
	stat_us += Time.get_ticks_usec() - t0


## Рамка интерактива и мигающая рамка цели карточки — в мировых px.
## Толщина линий делится на зум: на экране она та же, что была у слоя HUD.

## Стрелка налёта у края экрана. Клетка в кадре — стрелки нет.
func _draw_raid_arrow() -> void:
	if _mark == null or raid_cell.x < 0 or player == null or player.camera == null:
		return
	var world: Vector2 = World.cell_to_world(raid_cell)
	var xf: Transform2D = get_viewport().get_canvas_transform()
	var sp: Vector2 = xf * world
	var vis: Rect2 = get_viewport().get_visible_rect().grow(-18.0)
	if vis.has_point(sp):
		return
	var mid: Vector2 = vis.get_center()
	var dir: Vector2 = (sp - mid).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	var edge: Vector2 = _raid_edge(mid, dir, vis)
	_mark.draw_colored_polygon(PackedVector2Array([
		edge + dir * 10.0,
		edge + dir.rotated(2.4) * 8.0,
		edge + dir.rotated(-2.4) * 8.0,
	]), C_DANGER)


func _raid_edge(mid: Vector2, dir: Vector2, vis: Rect2) -> Vector2:
	var tx: float = 9999.0
	if absf(dir.x) > 0.001:
		var bound: float = vis.end.x if dir.x > 0.0 else vis.position.x
		tx = (bound - mid.x) / dir.x
	var ty: float = 9999.0
	if absf(dir.y) > 0.001:
		var boundy: float = vis.end.y if dir.y > 0.0 else vis.position.y
		ty = (boundy - mid.y) / dir.y
	var t: float = minf(tx if tx > 0.0 else 9999.0, ty if ty > 0.0 else 9999.0)
	return mid + dir * t


func _draw_raid_map_dot(c: CanvasItem) -> void:
	if raid_cell.x < 0:
		return
	var r: Rect2 = _map_rect_now()
	var px: float = r.position.x + float(raid_cell.x) * r.size.x / float(World.W)
	var py: float = r.position.y + float(raid_cell.y) * r.size.y / float(World.H)
	c.draw_rect(Rect2(Vector2(px, py) - Vector2(2, 2), Vector2(5, 5)), C_DANGER)

func _draw_world_mark() -> void:
	var t0: int = Time.get_ticks_usec()
	_sync_mark_rect()
	var zoom: float = get_viewport().get_canvas_transform().get_scale().x
	if zoom < 0.01:
		zoom = 1.0
	var w: float = MARK_W / zoom
	if _mark_world.size != Vector2.ZERO:
		var r: Rect2 = _mark_world.grow(MARK_GROW / zoom)
		_world_mark.draw_rect(Rect2(r.position, Vector2(r.size.x, w)), C_INTERACT)
		_world_mark.draw_rect(Rect2(r.position.x, r.end.y - w, r.size.x, w), C_INTERACT)
		_world_mark.draw_rect(Rect2(r.position, Vector2(w, r.size.y)), C_INTERACT)
		_world_mark.draw_rect(Rect2(r.end.x - w, r.position.y, w, r.size.y), C_INTERACT)
		# Клавиша, которая сработает («E» или «X»): сливовая плашка с жёлтой кромкой над
		# объектом. Нет клавиши (телефон, постройку только забирают) — одна рамка.
		if _mark_key != "":
			var box: float = 22.0 / zoom
			var gap: float = 6.0 / zoom
			var k: Rect2 = Rect2(r.get_center().x - box * 0.5, r.position.y - gap - box - _mark_lift, box, box)
			_world_mark.draw_rect(k, C_PLATE)
			_world_mark.draw_rect(Rect2(k.position, Vector2(k.size.x, 2.0 / zoom)), C_INTERACT)
			var fs: int = UI.FONT["body"]
			_world_mark.draw_set_transform(k.position, 0.0, Vector2.ONE / zoom)
			_world_mark.draw_string(ThemeDB.fallback_font, Vector2(0, 18), _mark_key,
					HORIZONTAL_ALIGNMENT_CENTER, 22.0, fs, C_INTERACT)
			_world_mark.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			var pr: float = _interact_progress()
			if pr > 0.0:
				_world_mark.draw_rect(Rect2(k.position + Vector2(1.0, k.size.y - 4.0) / zoom,
						Vector2((22.0 - 2.0) * pr, 3.0) / zoom), C_BIO)
	if _mark_liana.size != Vector2.ZERO:
		_draw_key_cap(_mark_liana.get_center().x, _mark_liana.end.y, liana_key(), zoom)
	_draw_card_frame(w, zoom)
	stat_us += Time.get_ticks_usec() - t0


## Плашка клавиши над точкой мира (x — середина, bottom — низ плашки): как у «E» над рамкой.
## LIANA_ARROW — не буква, а стрелка вверх: рисуется, от шрифта не зависит.
func _draw_key_cap(x: float, bottom: float, key: String, zoom: float) -> void:
	var box: float = 22.0 / zoom
	var k: Rect2 = Rect2(x - box * 0.5, bottom - box, box, box)
	_world_mark.draw_rect(k, C_PLATE)
	_world_mark.draw_rect(Rect2(k.position, Vector2(k.size.x, 2.0 / zoom)), C_INTERACT)
	_world_mark.draw_set_transform(k.position, 0.0, Vector2.ONE / zoom)
	if key == LIANA_ARROW:
		_world_mark.draw_colored_polygon(PackedVector2Array([Vector2(11.0, 5.0), Vector2(17.0, 12.0),
				Vector2(5.0, 12.0)]), C_INTERACT)
		_world_mark.draw_rect(Rect2(9.0, 12.0, 4.0, 6.0), C_INTERACT)
	else:
		_world_mark.draw_string(ThemeDB.fallback_font, Vector2(0, 18), key,
				HORIZONTAL_ALIGNMENT_CENTER, 22.0, UI.FONT["body"], C_INTERACT)
	_world_mark.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Мигающая рамка цели карточки на клетке мира. Видимость решает _update_card_mark.
func _draw_card_frame(w: float, zoom: float) -> void:
	if not card_mark_on or card_at == Vector2.INF:
		return
	if int(Game.game_time * 4.0) % 2 != 0:
		return
	var cell: Vector2i = World.world_to_cell(card_at)
	var r: Rect2 = World.cell_rect(cell).grow(MARK_GROW / zoom)
	_world_mark.draw_rect(Rect2(r.position, Vector2(r.size.x, w)), C_INTERACT)
	_world_mark.draw_rect(Rect2(r.position.x, r.end.y - w, r.size.x, w), C_INTERACT)
	_world_mark.draw_rect(Rect2(r.position, Vector2(w, r.size.y)), C_INTERACT)
	_world_mark.draw_rect(Rect2(r.end.x - w, r.position.y, w, r.size.y), C_INTERACT)


# ------------------------------------------------------------ ПРИЦЕЛ

## Рамка цели копки и красный крест «сюда нельзя» (копка по лучу). На телефоне цель
## обводит TouchControls, поэтому здесь — только для мыши.
func _update_dig_aim() -> void:
	var dig: Rect2i = Rect2i()
	var deny: Rect2i = Rect2i()
	if player != null and not UI.touch_on:
		var xf: Transform2D = get_viewport().get_canvas_transform()
		if player.dig_cell.x >= 0:
			dig = _cell_screen_rect(xf, player.dig_cell)
		if player.dig_denied_t > 0.0 and player.dig_denied_cell.x >= 0:
			deny = _cell_screen_rect(xf, player.dig_denied_cell)
	if dig != _dig_rect or deny != _deny_rect:
		_dig_rect = dig
		_deny_rect = deny
		_cross.queue_redraw()


static func _cell_screen_rect(xf: Transform2D, c: Vector2i) -> Rect2i:
	var sr: Rect2 = xf * World.cell_rect(c)
	return Rect2i(sr.position.round(), sr.size.round())


func _draw_cross_layer() -> void:
	# Курсор и рамки — в px холста; слой рисует в логических, размер прицела не растёт с коэффициентом.
	var k: float = 1.0 / UI.ui_scale
	if _dig_rect.size != Vector2i.ZERO:
		var r: Rect2 = Rect2(Vector2(_dig_rect.position) * k, Vector2(_dig_rect.size) * k).grow(-1.0 * k)
		var w: float = 2.0 * k
		_cross.draw_rect(Rect2(r.position, Vector2(r.size.x, w)), C_HAZARD)
		_cross.draw_rect(Rect2(r.position.x, r.end.y - w, r.size.x, w), C_HAZARD)
		_cross.draw_rect(Rect2(r.position, Vector2(w, r.size.y)), C_HAZARD)
		_cross.draw_rect(Rect2(r.end.x - w, r.position.y, w, r.size.y), C_HAZARD)
	if _deny_rect.size != Vector2i.ZERO:
		var q: Rect2 = Rect2(Vector2(_deny_rect.position) * k, Vector2(_deny_rect.size) * k).grow(-3.0 * k)
		_cross.draw_line(q.position, q.end, C_DANGER, 3.0 * k)
		_cross.draw_line(Vector2(q.end.x, q.position.y), Vector2(q.position.x, q.end.y), C_DANGER, 3.0 * k)
	var mp: Vector2 = _mouse * k
	var cross: Color = Color(C_LINE, 0.75)
	_cross.draw_line(mp - Vector2(7, 0) * k, mp - Vector2(3, 0) * k, cross, 1.5 * k)
	_cross.draw_line(mp + Vector2(3, 0) * k, mp + Vector2(7, 0) * k, cross, 1.5 * k)
	_cross.draw_line(mp - Vector2(0, 7) * k, mp - Vector2(0, 3) * k, cross, 1.5 * k)
	_cross.draw_line(mp + Vector2(0, 3) * k, mp + Vector2(0, 7) * k, cross, 1.5 * k)


# ------------------------------------------------------------ РАСКЛАДКА (#159)
## Всё на экране считается в логических px слоя UI (size = холст / UI.ui_scale) одной
## функцией _compute_layout(): её же читают _draw и тест (layout_rects). Блоки сверху вниз:
## слева — здоровье, импульс, статус (трекер, обучение); справа — сутки, миникарта, команда;
## снизу по центру — хотбар, над ним подсказка и уведомления. Всё, что не помещается
## (низкие экраны при больших коэффициентах), отбрасывается строками по приоритету, а не
## налезает на соседей. На телефоне блоки обходят кнопки TouchControls.

## Карточка «Сейчас» (#160): левый верх, под полосами здоровья. Высота 64.
## Слов в заголовке — не больше 6.
const CARD_X: float = 14.0
const CARD_Y: float = 54.0
const CARD_H: float = 64.0
const CARD_ICON: float = 48.0
const CARD_WORDS: int = 6
## Телефон: карточка ниже и уже по шрифту — иначе на 2.5 она занимает треть HUD.
const CARD_H_TOUCH: float = 48.0
const CARD_ICON_TOUCH: float = 32.0
## Зазор нижней плашки над хотбаром. На ПК — 4 (скриншоты README); на телефоне — 10.
## Ландшафт телефона теснее: между верхом нижней трети и хотбаром ~54 лог. px,
## и 10+24+10+24 не влезают. Там зазор 6, строка плашки 20, цель остаётся 22.
const HINT_GAP: float = 4.0
const HINT_GAP_TOUCH: float = 10.0
const HINT_GAP_LAND: float = 6.0
## Высота строки нижней плашки. Портрет — ROW_H (24). Ландшафт — 20, иначе
## цель и подсказка не умещаются в нижней трети над хотбаром.
const HINT_H_LAND: float = 20.0
## Низ хотбара на телефоне ближе к краю: 12 px мира по центру. На ПК HOTBAR_BOTTOM не трогаем.
const HOTBAR_BOTTOM_TOUCH: float = 20.0
## Ландшафт телефона: хотбар у самого края, чтобы над плашкой влезла карточка.
const HOTBAR_BOTTOM_LAND: float = 4.0
## Карточка телефона одной строкой: иконка 16, кегль small, этап и счётчик в той же строке.
## Высота 22–24 лог. px. Если строка не влезает — сначала режем поля и иконку, не текст.
const CARD_H_TOUCH_LINE: float = 24.0
const CARD_H_TOUCH_MIN: float = 22.0
const CARD_ICON_LINE: float = 16.0
const CARD_ICON_LINE_MIN: float = 12.0
const CARD_LINE_PAD: float = 8.0
const CARD_LINE_PAD_MIN: float = 2.0
## Ниже FONT.small полоса не обещает: только если щель между захватами
## уже шести слов. Текст не режем, «…» нет.
const CARD_FONT_LINE_MIN: int = 10
## Телефон: карточка цели, плашка и хотбар — в нижней трети, центр — игровое поле.
## Доля высоты, с которой блок может начинаться (position.y ≥ size.y * 2/3 − 0.5).
const TOUCH_BAND: float = 2.0 / 3.0
## Телефон: верхняя полоса (отзыв: «не видно здоровье, усталость, цели, оповещения и
## миникарту»). Слева здоровье, усталость и импульс, под ними — оповещения; справа —
## миникарта и сутки. Низ полосы — не ниже TOUCH_TOP высоты; центр с героем свободен.
const TOUCH_TOP: float = 0.42
## Блоки, которым на телефоне место в верхней полосе (остальные — в нижней трети).
const TOUCH_TOP_IDS: Array = ["hp", "emp", "rest", "gifts", "map", "day", "notes"]
const HP_W_TOP: float = 120.0
const REST_W_TOP: float = 112.0
const MAP_SIZE_TOP: Vector2 = Vector2(150, 42)
## Уведомлений в верхней полосе — не больше стольких строк.
const TOP_NOTES_MAX: int = 2
## Длинное оповещение на телефоне: шаг строк мелкого кегля и ширина блока — доля экрана
## и потолок, px. В три строки по 17 px оно умещается под здоровьем в верхней полосе.
const NOTE_ROW_SMALL: float = 17.0
const TOP_NOTE_WIDE: float = 0.62
const TOP_NOTE_WIDE_MAX: float = 420.0
## Полосы здоровья и импульса на телефоне уже: в нижней трети рядом с карточкой.
const HP_W_TOUCH: float = 96.0
## Миникарта на телефоне уже и ниже: 186×52 в нижней трети не помещается.
const MAP_SIZE_TOUCH: Vector2i = Vector2i(96, 28)
## Отступ миникарты от правого края на телефоне, px.
const MAP_RIGHT_TOUCH: float = 8.0
## Клик по карточке показывает цель столько секунд, потом камера возвращается.
const CARD_LOOK_SEC: float = 2.0
## Стрелка у края экрана: сторона квадрата и отступ от края, px.
const CARD_ARROW: float = 28.0
const CARD_ARROW_PAD: float = 36.0
## Значок цели в рамке стрелки, px, и сколько раз рамку можно отодвинуть на 8 px от
## джойстика и кнопок телефона (24 × 8 = 192 px — шире захвата джойстика).
const CARD_ARROW_ICON: float = 18.0
const CARD_ARROW_NUDGES: int = 24

## Поля экрана и шаг строк текста (FONT.body + плашка), px.
const PAD: float = 8.0
const ROW_H: float = 24.0
## Ширина полос здоровья и импульса, высота здоровья и импульса.
const HP_W: float = 160.0
const HP_H: float = 24.0
## Полоса усталости справа от здоровья (ПК): луна и заливка.
const REST_W: float = 118.0
const C_REST: Color = Color("#8EA6FF")
const C_REST_HI: Color = Color("#B07CFF")
## Кружок под месяцем: цвет плашки без прозрачности.
const C_REST_BADGE: Color = Color("#221A20")
const EMP_H: float = 16.0
## Ширина полосы суток.
const STRIP_W: float = 112.0
## Ячейка хотбара: не больше SLOT_MAX, на телефоне (6 ячеек) — не меньше SLOT_TOUCH
## и не больше SLOT_TOUCH_MAX. Число ячеек — inv.hotbar_size, не константа (#161).
const SLOT_MAX: float = 46.0
## Потолок ячеек в пакете и в ключе HUD: рисуется hotbar_size, ключ держит все 10.
const SLOT_COUNT: int = 10
## На 6 ячейках шаг = min(42 × 10 / hotbar_size, 64) — ячейка крупнее 42 px (#161).
const SLOT_TOUCH: float = 42.0
const SLOT_TOUCH_MAX: float = 64.0
## Портрет: полоса над рядом боя, минимальный шаг 82 (ячейка 78 + зазор 4). 78 лог. px при 250 %
## на 1080×2400 ≈ 9.95 мм — пол MIN_MM. Уже 36 номер слота не рисуется (_draw_hotbar).
const SLOT_PORTRAIT: float = 82.0
const SLOT_DIGIT_MIN: float = 36.0
## Кегль цифры слота и счётчика стака. Плашка подсказки не крупнее него.
const SLOT_FONT: int = 14
## Низ хотбара над краем холста, px.
const HOTBAR_BOTTOM: float = 32.0

var _lay: Dictionary = {}
var _lay_sig: int = -1
## Портрет: сколько ячеек в ряду. 0 — обычная однострочная раскладка.
var _portrait_cols: int = 0

## Прямоугольники блоков HUD в логических px — для теста «ничего не наезжает»: здоровье, импульс,
## строки статуса (каждая — своя плашка), сутки, отсчёт до ночи, миникарта, команда, хотбар,
## подсказка, уведомления. Нет блока на экране — нет и его прямоугольника.
func layout_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	out.assign(layout_named().values())
	return out


## То же с именами блоков: «status0», «status1»… — строки статуса.
func layout_named() -> Dictionary:
	_ensure_layout()
	var out: Dictionary = {}
	for k in LAYOUT_RECTS:
		if k == "status":
			var rows: Array = _lay["rows"]
			for i in rows.size():
				out["status%d" % i] = Rect2(PAD, float(rows[i]["y"]), float(rows[i]["w"]) + 20.0, ROW_H)
		elif _lay.has(k):
			out[k] = _lay[k]
	return out


## Раскладка по имени блока (для сценариев): Rect2 или пустой Rect2.
func layout_rect(key: String) -> Rect2:
	_ensure_layout()
	return _lay.get(key, Rect2())


## Блок раскладки на экране, px холста. Касания приходят в px холста, а не слоя UI
## (как hotbar_slot_rect). Пустого блока нет — пустой Rect2.
func layout_screen_rect(key: String) -> Rect2:
	var r: Rect2 = layout_rect(key)
	if r.size == Vector2.ZERO:
		return Rect2()
	return Rect2(r.position * UI.ui_scale, r.size * UI.ui_scale)


## Палец лёг на нарисованную панель HUD, а не на мир. Карточка «Сейчас» кликабельна
## только мышью (_card_hit), сам HUD мышь пропускает (MOUSE_FILTER_IGNORE) — тап
## TouchControls иначе читает как мир и копает или ставит клетку под панелью.
func covers_screen(pos: Vector2) -> bool:
	_ensure_layout()
	var point := pos / UI.ui_scale
	for key in ["card", "hp", "emp", "rest", "day", "countdown", "map", "team", "hint", "notes", "status", "clock", "edit",
			"bell", "gifts"]:
		var r: Rect2 = _lay.get(key, Rect2())
		if r.has_point(point):
			return true
	return false


const LAYOUT_RECTS: Array = ["hp", "emp", "rest", "gifts", "card", "status", "day", "countdown", "map", "team", "hotbar",
		"hint", "notes"]


func _ensure_layout() -> void:
	var sig: int = _layout_sig()
	if sig != _lay_sig or _lay.is_empty():
		_lay_sig = sig
		_lay = _compute_layout()


## Сколько ячеек в инвентаре (#161). Героя ещё нет — 10, как у Inventory по умолчанию.
## Не читает раскладку: её ширина считается от этого числа, иначе портрет сужает
## сам себя на каждом кадре.
func _hotbar_count() -> int:
	if player == null or player.inv == null:
		return SLOT_COUNT
	return clampi(player.inv.hotbar_size, 1, SLOT_COUNT)


## Сколько ячеек рисуется и тапается. На портрете — все, в два ряда, ничего не прячем:
## набор кладёт дверь и волокно в слоты 5 и 6, без них цепочка на телефоне не идёт.
func _hotbar_shown() -> int:
	return _hotbar_count()


## Подпись входов раскладки: размер, коэффициент, строки, число уведомлений, состав команды,
## положение кнопок тач-управления, размер хотбара.
func _layout_sig() -> int:
	var tc: Node = _touch()
	var tsig: int = 0
	if tc != null:
		tsig = hash([tc.btn_center, tc.stick_center, tc.stick_radius])
	return hash([size, UI.ui_scale, _state_hash, _hint_hash, _note_serial, notes.size(),
			team_mates.size(), night_countdown, Game.day_number, Game.phase_name(), tsig,
			player != null, _hotbar_count(), card_text, card_have, card_need, Game.signal_sent,
			1 if UI.touch_on else 0, 1 if _intro_done else 0, _intro_index(),
			1 if _player_acting() else 0, rest_shown(), Game.creative, Game.clock_mode, MapEditor.waiting(),
			calls, _gift_sig()])


## Узел TouchControls, если сенсорное управление включено (иначе null).
func _touch() -> Node:
	if not UI.touch_on:
		return null
	if _tc == null or not is_instance_valid(_tc):
		_tc = get_tree().get_first_node_in_group("touch_controls")
	return _tc


## Кнопки и джойстик TouchControls в логических px: id -> Rect2 (пусто — без тач-управления).
func _touch_rects() -> Dictionary:
	var out: Dictionary = {}
	var tc: Node = _touch()
	if tc == null:
		return out
	var k: float = 1.0 / UI.ui_scale
	for id in tc.btn_center:
		var c: Vector2 = tc.btn_center[id]
		var r: float = float(tc.btn_radius[id])
		out[id] = Rect2((c - Vector2(r, r)) * k, Vector2(r, r) * 2.0 * k)
	var sr: float = float(tc.stick_radius)
	out["stick"] = Rect2((tc.stick_center - Vector2(sr, sr)) * k, Vector2(sr, sr) * 2.0 * k)
	return out


## Круги захвата пальца (BTN_GRAB / STICK_GRAB), не видимые круги. Блок HUD,
## пересекающий захват, забирает тап у кнопки.
## Верх захвата стика и нижнего ряда боя (прыжок, бег, E, копать), логические px.
## Меню и Q/V/G сюда не входят: они выше и полосу хотбара не задают.
func _combat_grab_top(h: float) -> float:
	var top: float = h
	var tc: Node = _touch()
	if tc == null:
		return top
	var k: float = 1.0 / UI.ui_scale
	for id in ["jump", "run", "e", "build"]:
		if not tc.btn_center.has(id) or not tc._shown(id, false):
			continue
		var c: Vector2 = tc.btn_center[id] * k
		var rad: float = float(tc.btn_radius[id]) * TouchControls.BTN_GRAB * k
		top = minf(top, c.y - rad)
	top = minf(top, tc.stick_center.y * k - float(tc.stick_radius) * TouchControls.STICK_GRAB * k)
	return top


func _grab_circles() -> Array:
	var out: Array = []
	var tc: Node = _touch()
	if tc == null:
		return out
	var k: float = 1.0 / UI.ui_scale
	for id in tc.btn_center:
		if not tc._shown(id, false):
			continue
		out.append({"c": tc.btn_center[id] * k, "r": float(tc.btn_radius[id]) * TouchControls.BTN_GRAB * k})
	out.append({"c": tc.stick_center * k, "r": float(tc.stick_radius) * TouchControls.STICK_GRAB * k})
	return out


func _hits_grab(r: Rect2, grabs: Array) -> bool:
	for g in grabs:
		var c: Vector2 = g["c"]
		var closest := Vector2(clampf(c.x, r.position.x, r.end.x), clampf(c.y, r.position.y, r.end.y))
		if c.distance_to(closest) < float(g["r"]) - 0.01:
			return true
	return false


## Самый низкий y в [band, top], на котором полоса ширины need свободна от захватов.
## Возвращает x и y; не влезла — пустой Rect2.
## Любой свободный отрезок ширины need на высоте [band, top]: между двумя
## захватами, не только у края. _grab_free_slot режет полосу с одной стороны
## и середину между стиком и Q не видит.
func _grab_gap_slot(grabs: Array, band: float, top: float, need: float, hgt: float) -> Rect2:
	var w: float = size.x
	var y: float = top - hgt
	while y + 0.5 >= band:
		var cuts: Array = []
		for g in grabs:
			var c: Vector2 = g["c"]
			var rad: float = float(g["r"])
			var dy: float = 0.0
			if c.y < y:
				dy = y - c.y
			elif c.y > y + hgt:
				dy = c.y - (y + hgt)
			if dy >= rad:
				continue
			var dx: float = sqrt(rad * rad - dy * dy)
			cuts.append(Vector2(c.x - dx, c.x + dx))
		cuts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var cursor: float = PAD
		var best_x: float = -1.0
		var best_w: float = -1.0
		for cut in cuts:
			var span: float = cut.x - cursor
			if span > best_w:
				best_w = span
				best_x = cursor
			cursor = maxf(cursor, cut.y)
		var tail: float = w - PAD - cursor
		if tail > best_w:
			best_w = tail
			best_x = cursor
		if best_w + 0.5 >= need:
			var x: float = clampf((w - need) * 0.5, best_x, best_x + best_w - need)
			return Rect2(x, y, need, hgt)
		y -= 1.0
	return Rect2()



## Ряд плашки на фиксированной высоте: центр хотбара, иначе любой промежуток
## между захватами той же высоты. Пустой — на этой высоте щели нет.
func _hint_row(grabs: Array, y: float, need: float, hgt: float, prefer_x: float) -> Rect2:
	var w: float = size.x
	var cx: float = clampf(prefer_x - need * 0.5, PAD, maxf(PAD, w - PAD - need))
	var centered: Rect2 = Rect2(cx, y, need, hgt)
	if not _hits_grab(centered, grabs):
		return centered
	var gap_r: Rect2 = _grab_gap_slot(grabs, y, y + hgt, need, hgt)
	if gap_r.has_area():
		return Rect2(gap_r.position.x, y, need, hgt)
	return Rect2()


## Ширина строки шрифтом fs (в логических px).
func _tw(text: String, fs: int) -> float:
	return ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


## Строка, обрезанная с «…» до ширины max_w.
func _fit_text(text: String, fs: int, max_w: float) -> String:
	if _tw(text, fs) <= max_w:
		return text
	var lo: int = 0
	var hi: int = text.length()
	while lo < hi:
		var mid: int = (lo + hi + 1) / 2
		if _tw(text.left(mid).strip_edges(false, true) + "…", fs) <= max_w:
			lo = mid
		else:
			hi = mid - 1
	return text.left(lo).strip_edges(false, true) + "…"


## Текст по словам в строки шириной max_w, не больше max_lines (последняя — с «…»).
func _wrap_text(text: String, fs: int, max_w: float, max_lines: int) -> Array:
	var out: Array = []
	if max_lines <= 1 or _tw(text, fs) <= max_w:
		out.append(_fit_text(text, fs, max_w))
		return out
	var words: PackedStringArray = text.split(" ", false)
	var cur: String = ""
	var wi: int = 0
	while wi < words.size():
		var probe: String = words[wi] if cur == "" else cur + " " + words[wi]
		if _tw(probe, fs) <= max_w or cur == "":
			cur = probe
			wi += 1
			continue
		# Тире строку не начинает: на новую строку уходит и слово перед ним
		# («…по пути. E» / «— выйти» читалось как обрыв).
		var carry: String = ""
		var cut: int = cur.rfind(" ")
		if words[wi] in ["—", "–"] and cut > 0:
			carry = cur.substr(cut + 1)
			cur = cur.substr(0, cut)
		out.append(cur)
		cur = carry
		if out.size() == max_lines - 1:
			break
	var rest: String = cur
	if wi < words.size():
		rest = " ".join(words.slice(wi)) if rest == "" else rest + " " + " ".join(words.slice(wi))
	if rest != "":
		out.append(_fit_text(rest, fs, max_w))
	return out


func day_label() -> String:
	# Время суток — ключ Game.phase_name(): переводим при показе.
	var s: String = tr("Смена %d — %s") % [Game.day_number, tr(Game.phase_name())]
	if Game.creative:
		s = tr("Мастерская — %s") % tr(Game.phase_name())   # смены там не в счёт: видно режим и время суток
		if Game.clock_stopped():
			s += tr(" · стоит")   # кнопка времени: часы стоят на этом времени суток
	if Game.signal_sent:
		s += tr(" · Сигнал отправлен")
	# В своём мире сервера первым идёт его название: между мирами созвездия игрок летает и
	# должен видеть, в каком он сейчас («Резиновый лес», а не край «Грибной лес»). Мастерская
	# строит холсты на тех же файлах — там название не нужно.
	if not Game.creative and WorldPack.active() and WorldPack.title() != "":
		s = "%s · %s" % [WorldPack.title(), s]
	elif World.biome != Biomes.MEADOW:
		# Котолёт: в другом биоме — его имя первым (Мурград не пишем — дом).
		s = "%s · %s" % [tr(Biomes.name_of(World.biome)), s]
	return s


## Правый столбец (миникарта, плашка команды) кончается на этой высоте при ширине w и n
## товарищах: под ним тач-раскладка ставит кнопки (TouchControls._layout).
static func right_column_bottom(w: float, n: int) -> float:
	if n > 0:
		return team_plate_rect(w, n).end.y
	return MAP_OFFSET.y + MAP_SIZE.y


## Высота блока суток (подпись смены и полоса времени), логические px.
const DAY_H: float = 34.0


## Телефон: низ правого верхнего угла — миникарта MAP_SIZE_TOP и блок суток под ней
## (_place_touch_strip), логические px. Выше него кнопки меню не поднимаются
## (TouchControls._layout): так они не садятся на карту и сутки.
static func touch_strip_bottom() -> float:
	return PAD + MAP_SIZE_TOP.y + 2.0 + DAY_H


## Текст нижней плашки. Сценарии читают его, не склейку hint_text и tutorial_text.
func plate_text() -> String:
	return _plate_text()


## Плашка, как она нарисована: на телефоне строку сжимает щель между стиком и кнопками
## («Забрать: Копилка · [E] — …» рисуется как «Забрать · [E] — …», _touch_plate_fit), на ПК
## длинную обрезает «…». Пусто — плашки на экране нет.
func plate_shown() -> String:
	_ensure_layout()
	return String(_lay.get("hint_text", "")) if _lay.has("hint") else ""


## Текст нижней плашки. На ПК — hint_text как есть (пустой, если цели нет).
## На телефоне плашка не пустая в играбельном состоянии, одна строка без переноса:
##   1. контекстная подсказка действия (_touch_hint);
##   2. вводная строка — по одной, первые INTRO_TIME секунд (раньше туториала);
##   3. шаг обучения (tutorial_text), одна строка;
##   4. короткая подсказка этапа сигнала (_touch_stage_help) — пока карточку не ведёт котолёт:
##      у него своя строка (tracker_detail), и она важнее вводных и обучения.
## Копание и стройка плашку не прячут: подсказка нужна и во время действия.
func _plate_text() -> String:
	# Строка налёта жива, только пока фаза не пустая. Иначе чужой сценарий
	# видит «Налёт…» вместо подсказки этапа. Пока налёт идёт, она важнее
	# подсказки «поставить»: иначе сторона и цель не доходят до плашки.
	var raid_show: String = ""
	if Game.raid_phase != 0:
		raid_show = raid_line
	elif raid_line != "":
		# Фаза пустая, а строка осталась от прошлого забега: плашка не должна
		# подменять обучение. Стираем здесь, reset_run не всегда зовут.
		raid_line = ""
		raid_cell = Vector2i(-1, -1)
	if raid_show != "":
		return raid_show
	# После налёта — итог и один следующий проект. Пока фаза не 0, строка налёта
	# выше: её равенство проверяют сценарии налёта.
	if Game.raid_phase == 0 and Game.raid_note != "" and Game.game_time < _raid_note_until:
		return Game.raid_note
	if not UI.touch_on:
		# Чужое действие под прицелом важнее шага. Пустой прицел — шаг цепочки.
		if _guide_plate_wins(hint_text):
			return guide_plate
		if hint_text == "" and _voyage_card_active and not _cards_off():
			return tracker_detail
		return hint_text
	var short: String = _touch_hint(hint_text)
	if short != "" and not _guide_plate_wins(hint_text):
		return short
	# Шаг цепочки важнее вводных строк: иначе всё время ввода (INTRO_TIME) телефон не видит действие.
	if _guide_owns_card() and guide_plate != "":
		return guide_plate
	if _voyage_card_active and not _cards_off():
		return tracker_detail
	var intro: String = _intro_line()
	if intro != "":
		return intro
	var tut: String = _touch_tutorial()
	if tut != "":
		return tut
	return _touch_stage_help()


## Шаг обучения — одна короткая строка без переносов. Пусто, пока идёт ввод
## (его отдаёт _plate_text раньше) или цепочка пройдена.
func _touch_tutorial() -> String:
	var t: String = tutorial_text.strip_edges()
	if t == "":
		return ""
	var cut: int = t.find("\n")
	if cut >= 0:
		t = t.substr(0, cut)
	return t.strip_edges()


## Что сжимать второй раз, когда щель оказалась уже: у кнопки «Забрать: Имя · хвост» — саму
## плашку (в уже сжатой «Забрать · хвост» имени нет, а в узкой щели нужно «Забрать: Имя»),
## у остальных — уже сжатую строку, как раньше.
func _refit_src(plate: String, fitted: String) -> String:
	return plate if plate.begins_with(tr(PICK_NAMED)) else fitted


## Строка плашки, которая влезает в max_w без «…». Сначала как есть. Если не
## влезла — хвост с глаголом, иначе короткая подсказка цели. Фрагмент без
## действия («Руда в камне») не возвращаем и плашку не прячем.
func _touch_plate_fit(text: String, fs: int, max_w: float) -> String:
	var line: String = text.strip_edges()
	if line == "":
		return ""
	# Строка шага котолёта собрана из частей через « · », главное — первым: «заправка 35% —
	# пауза! · крепость 150 — Хрустальная цитадель». Не влезла — отбрасываем части справа.
	if _voyage_plate(line) and max_w > 8.0 and _tw(line, fs) > max_w + 0.5:
		var head: String = line
		var cut: int = head.rfind(" · ")
		while cut > 0:
			head = head.substr(0, cut)
			if _tw(head, fs) <= max_w + 0.5:
				return head
			cut = head.rfind(" · ")
	# «Забрать: Копилка · [E] — положить рыбки: 19 из 30»: имя постройки игрок видит и так
	# (рамка у клетки), поэтому им жертвуем первым — «Забрать · [E] — положить рыбки…». Не
	# влезло и так — остаётся «Забрать: Копилка», как раньше.
	var named: bool = line.begins_with(tr(PICK_NAMED))
	var pick: String = _pick_word()
	var dot: int = line.find(" · ") if line.begins_with(pick) else -1
	if named and dot > 0:
		var brief: String = pick + line.substr(dot)
		if max_w <= 8.0 or _tw(brief, fs) <= max_w + 0.5:
			return brief
	elif max_w <= 8.0 or _tw(line, fs) <= max_w + 0.5:
		return line
	# Кнопка «Забрать …»: хвост после « · » — про другую кнопку ([E]), им и жертвуем; в
	# совсем узкой щели (экран стоя, два ряда хотбара) остаётся одно слово. Раньше такая
	# щель подменяла подпись кнопки подсказкой этапа («Стой у ядра,»), а тап по ней
	# всё равно забирал постройку.
	if line.begins_with(pick):
		if dot > 0 and _tw(line.substr(0, dot), fs) <= max_w + 0.5:
			return line.substr(0, dot)
		return pick
	# Хвост после разделителя — только если в нём действие. Голову «Руда в камне»
	# не возвращаем: это описание без глагола, игрок не знает, что нажать.
	for sep in [" — ", " · ", ": "]:
		var cut: int = line.find(sep)
		if cut <= 0:
			continue
		var tail: String = line.substr(cut + sep.length()).strip_edges()
		if _touch_has_action(tail) and _tw(tail, fs) <= max_w + 0.5:
			return tail
	var stage: String = _touch_goal_help()
	if stage != "" and stage != line and _tw(stage, fs) <= max_w + 0.5:
		return stage
	var parts: PackedStringArray = line.split(" ", false)
	while parts.size() > 1:
		parts.resize(parts.size() - 1)
		var joined: String = " ".join(parts)
		if _touch_has_action(joined) and _tw(joined, fs) <= max_w + 0.5:
			return joined
	if stage != "":
		return stage
	return line


## Слова действия: по ним плашка телефона отличает строку «что нажать» от описания предмета.
# TRANSLATORS: корни глаголов действия в подсказках телефона — пишите строчными так, как эти слова стоят в переведённых подсказках («dig», «tap», «hold»…)
# i18n: таблица
const ACTION_WORDS: Array = ["копай", "тап", "держи", "стой", "пережди", "крафт", "луч", "иди", "меню"]


## Слово кнопки «Забрать» на плашке телефона. Все строки этой кнопки начинаются с него — и в
## переводе тоже (сценарий i18n_hud): по нему плашку узнают как кнопку.
func _pick_word() -> String:
	return tr("Забрать", "плашка")


## Есть ли в строке действие, а не только описание предмета. Строка — на языке игрока или
## ещё русская (подсказки построек): ищем и слово, и его перевод.
func _touch_has_action(text: String) -> bool:
	var low: String = Tr.lower(text)
	for verb in ACTION_WORDS:
		if low.contains(String(verb)) or low.contains(Tr.lower(tr(String(verb)))):
			return true
	return false


## Котолёт ведёт карточку, и она на экране (не съёмка без карточки и не мастерская).
func _voyage_leads() -> bool:
	return _voyage_card_active and not _cards_off() and card_text != ""


## Плашка сейчас — строка шага котолёта (tracker_detail под его карточкой) или её начало,
## уже сокращённое по частям: щель под плашку меряют до трёх раз, каждый раз уже.
func _voyage_plate(line: String) -> bool:
	if not _voyage_leads():
		return false
	var detail: String = tracker_detail.strip_edges()
	return line == detail or detail.begins_with(line + " · ")


## Короткая подсказка цели, когда своя строка в плашку не влезла. Пока карточку ведёт котолёт,
## это его шаг — те же слова, что на карточке. Подсказка этапа сигнала под карточкой котолёта
## звала к другому делу: «Держи [E] у ядра» под «Защищай котолёт!» запускало сигнал — второе
## удержание посреди последней ночи (#781).
func _touch_goal_help() -> String:
	return card_text if _voyage_leads() else _touch_stage_help()


## Короткая подсказка этапа сигнала, когда нет ни действия, ни ввода, ни шага обучения.
## Свободная игра — этапы 1–6; глава — подсказка этапа, иначе та же формула.
## Тексты сверены с _compute_tracker / Game.OBJECTIVE_TITLES, не с догадкой.
func _touch_stage_help() -> String:
	if Game.in_mission() and Game.mission != null:
		var mh: String = _mission_help()
		if mh != "":
			return mh
	var st: int = clampi(Game.objective_stage, 1, Game.OBJECTIVE_STAGES)
	if Game.relay_active:
		st = Game.OBJECTIVE_STAGES
	# Короткие строки с глаголом: живой ландшафтный слот ~250 лог. px при кегле 14.
	# Длинный текст подгонка срезала до описания без действия.
	match st:
		1:
			return tr("Крафт: «рюкзак», тап у базы")
		2:
			return tr("Копай тапом по земле")
		3:
			return tr("Пережди ночь у базы")
		4:
			return tr("Луч в ядро — не белый")
		5:
			return tr("Держи [E] у ядра")
		_:
			return tr("Стой у ядра, держи сигнал")


## Высота карточки, сторона иконки и кегли заголовка и счётчика. На ПК — как было.
func _card_h() -> float:
	return CARD_H_TOUCH if UI.touch_on else CARD_H


func _card_icon() -> float:
	return CARD_ICON_TOUCH if UI.touch_on else CARD_ICON


func _card_title_font() -> int:
	return UI.FONT["body"] if UI.touch_on else UI.FONT["title"]


func _card_sub_font() -> int:
	return UI.FONT["small"] if UI.touch_on else UI.FONT["body"]


func _compute_layout() -> Dictionary:
	var L: Dictionary = _layout_blocks()
	_place_clock(L)
	return L


## Кнопка времени мастерской (ADR-011, этап М2) на мониторе: квадрат слева от строки суток.
## На телефоне её нет — там круглая кнопка «время» в ряду «импульса» (TouchControls).
const CLOCK_W: float = 28.0
var _clock_btn: Button = null


func _place_clock(L: Dictionary) -> void:
	for pair in [[_clock_btn, "clock"], [_edit_btn, "edit"], [_bell_btn, "bell"], [_gift_btn, "gifts"]]:
		var btn: Button = pair[0]
		if btn == null:
			continue
		var on: bool = L.has(String(pair[1]))
		btn.visible = on
		btn.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
		if on:
			var r: Rect2 = L[String(pair[1])]
			btn.position = r.position
			btn.size = r.size
			btn.queue_redraw()
	if _gift_btn != null and _gift_btn.visible:
		_gift_btn.tooltip_text = gift_tooltip()


# ------------------------------------------------------------ ПОДАРКИ РАССВЕТА (ADR-021, #1267)
## Значки подарков героя (Perks) справа от импульса: что с котиком и сколько рассветов каждому
## осталось — раньше это было видно только на странице паузы. Подарок ждёт выбора — золотая
## коробочка с «!». Монитор: подсказка мыши — что даёт каждый, клик — страница подарков (как
## P); телефон: тот же ряд в верхней полосе, тап — та же страница. Подарков нет и ничего не
## ждёт, мастерская, глава, мир без подарков (PauseMenu.gift_hero) — ряда нет.
var _gift_btn: Button = null
const GIFT_ICON: float = 16.0
## Значок, цифра срока и зазор до следующего значка.
const GIFT_STEP: float = 28.0
const GIFT_PAD: float = 3.0
## Ряд на 4 px выше полосы импульса и стоит по её середине: значку 16 px нужна рамка.
const GIFT_H: float = 20.0
const GIFT_TIP: String = "Клик или [P] — подарки рассвета"   # i18n: таблица


## Сколько значков в ряду: подарки героя и коробочка, если подарок ждёт (0 — ряда нет).
func _gift_count() -> int:
	if player == null or not is_instance_valid(player) or UI.pause == null or UI.pause.gift_hero() == null:
		return 0
	return Perks.count(int(player.perks)) + (1 if bool(player.gift_pending) else 0)


## Ширина ряда подарков, лог. px (0 — ряда нет).
func _gift_w() -> float:
	var n: int = _gift_count()
	return 0.0 if n == 0 else GIFT_PAD * 2.0 + GIFT_STEP * float(n) - 3.0


## Ряд подарков у полосы импульса emp — по её середине, справа через зазор gap.
func _gift_rect(emp: Rect2, gap: float) -> Rect2:
	var gw: float = _gift_w()
	if gw <= 0.0:
		return Rect2()
	return Rect2(emp.end.x + gap, emp.position.y + (emp.size.y - GIFT_H) * 0.5, gw, GIFT_H)


## Подпись ряда для раскладки: подарки, «ждёт» и рассветы героя (по ним считаются сроки).
func _gift_sig() -> int:
	if _gift_count() == 0:
		return 0
	return Perks.pack(int(player.perks), bool(player.gift_pending)) | (int(player.gift_dawns) << 16)


## Подсказка мыши у ряда: строки страницы паузы — что даёт подарок и сколько ему осталось.
func gift_tooltip() -> String:
	if _gift_count() == 0:
		return ""
	var lines: PackedStringArray = PackedStringArray()
	for i in Perks.taken(int(player.perks)):
		lines.append(PauseMenu.gift_row_text(i, int(player.gift_left(i))))
	if bool(player.gift_pending):
		lines.append(UI.gift_line())
	else:
		lines.append(tr(GIFT_TIP))
	return "\n".join(lines)


func _on_gift_btn() -> void:
	if UI.pause != null:
		UI.pause.show_gift(true)


## Значки: картинка подарка и рассветы до его ухода (последний — цветом предупреждения),
## в конце — коробочка, если подарок ждёт выбора.
func _draw_gift_btn() -> void:
	var b: Button = _gift_btn
	if _gift_count() == 0:
		return
	var font: Font = get_theme_default_font()
	var fs: int = UI.FONT["small"]
	var top: float = floorf((b.size.y - GIFT_ICON) * 0.5)
	var base: float = b.size.y - 5.0
	var x: float = GIFT_PAD
	for i in Perks.taken(int(player.perks)):
		var tex: Texture2D = DB.item_texture(Perks.icon_of(i))
		if tex != null:
			b.draw_texture_rect(tex, Rect2(x, top, GIFT_ICON, GIFT_ICON), false)
		var left: int = int(player.gift_left(i))
		if left > 0:
			_text_outlined_on(b, font, Vector2(x + GIFT_ICON + 1.0, base), str(left), fs, C_HAZARD if left == 1 else C_LINE)
		x += GIFT_STEP
	if bool(player.gift_pending):
		_draw_gift_box(b, Vector2(x, top))
		_text_outlined_on(b, font, Vector2(x + GIFT_ICON + 1.0, base), "!", fs, Player.GIFT_COLOR)


## Коробочка подарка 16 × 16 пикселями, как значки хотбара: крышка, лента и бант.
func _draw_gift_box(c: CanvasItem, at: Vector2) -> void:
	var gold: Color = Player.GIFT_COLOR
	var ribbon: Color = Color("#E0503C")
	c.draw_rect(Rect2(at + Vector2(2.0, 7.0), Vector2(12.0, 8.0)), gold.darkened(0.15))
	c.draw_rect(Rect2(at + Vector2(1.0, 4.0), Vector2(14.0, 4.0)), gold)
	c.draw_rect(Rect2(at + Vector2(7.0, 4.0), Vector2(2.0, 11.0)), ribbon)
	c.draw_rect(Rect2(at + Vector2(4.0, 1.0), Vector2(3.0, 3.0)), ribbon)
	c.draw_rect(Rect2(at + Vector2(9.0, 1.0), Vector2(3.0, 3.0)), ribbon)


# ------------------------------------------------------------ ЗОВ ФАРМИЛКИ (ADR-016, В9а)
## Хозяйство зовёт: где-то нужна лапа хозяина — червь голоден, ящик полон, копилка пуста,
## сундук полон, у заводного котика встала лента. Кто зовёт, считает доска хозяйства
## (FarmBoard: строки «?»); журнал перечитывает её и закрытым. Здесь — то, что видно отовсюду:
## колокольчик со счётчиком на мониторе (на телефоне счётчик стоит на кнопке журнала,
## TouchControls) и один звонок на новый зов. Зов не гаснет сам и ничего не стоит, если на
## него не прийти; убрали причину — пропал.
var _bell_btn: Button = null
## Сколько зовут сейчас.
var calls: int = 0
## Сколько раз прозвенел колокольчик (сценарии).
var call_rings: int = 0
## Зовы, о которых колокольчик уже сказал: ключ зова → сколько секунд его нет на доске (0 —
## зовёт сейчас). Тот же зов второй раз не звенит, пока его причину не убрали.
var _call_keys: Dictionary = {}
## Столько секунд после входа в мир зовы считаются молча: те, с которыми мир загрузился,
## показывает счётчик (и карточка «С возвращением!»), звонить о них разом незачем.
var _call_mute: float = CALL_MUTE
var _ring_t: float = 0.0
## Колокольчик качается после звонка: 1 → 0.
var _bell_swing: float = 0.0
## Не чаще одного звонка в столько секунд: пять зовов разом — один звонок.
const RING_GAP: float = 6.0
## Зовущий ближе стольких клеток звонка не даёт: он на виду.
const RING_NEAR: int = 14
## Пропавший зов помним ещё столько секунд. Причину убрали — и через минуту она вернулась
## (червь съел лакомство, сходил в рейс и снова голоден): это новый зов, он звенит. А зов,
## который мигает, — один и тот же: заводной котик на мигалке упирается в стену, идёт заново и
## упирается снова; рыбак кладёт рыбку в копилку, работник тут же берёт её за смену.
const CALL_FORGET: float = 30.0
## Тишина после входа в мир: журнал перечитывает хозяйство раз в две секунды, постройки
## вспоминают, чего им не хватает, на первых своих тактах.
const CALL_MUTE: float = 6.0
## После звонка карточка «Сейчас» столько секунд ведёт к зовущему: кто, что сделать и стрелка
## у края экрана с числом шагов. Потом возвращается к цели: зов — не задание.
const CALL_CARD_SEC: float = 20.0
var _call_card_t: float = 0.0
## Зов, который прозвенел последним (ключ): к нему и ведёт карточка.
var _call_card_key: String = ""
## Карточка сейчас о зове (_set_call_card): на телефоне строка без номера этапа, на мониторе
## под заголовком — что сделать (_call_caption).
var _call_card_active: bool = false
var _call_caption: String = ""
## Дорога к постройке, которую игрок выбрал на доске хозяйства (lead_to_row): строка без «?»
## тоже ведёт — CALL_CARD_SEC секунд. {"name", "cell"} — по ним карточка каждый раз находит
## строку на свежей доске: что с постройкой сейчас, а не на момент тапа.
var _lead_t: float = 0.0
var _lead_row: Dictionary = {}


## Показывать ли зов: в мастерской хозяйства нет, в главе кампании и в первом полёте — не до него.
func bell_wanted() -> bool:
	return not Game.creative and not Game.in_mission() and player != null


## Кто зовёт сейчас: строки «?» доски хозяйства — [{"key", "name", "text", "icon", "cell"}].
func call_list() -> Array:
	var journal = UI.journal
	if journal == null or not is_instance_valid(journal) or not bell_wanted():
		return []
	return journal.board.get("calls", [])


## Раз в STATE_RECHECK_SEC: счётчик и звонок. Звенит новый зов — тот, которого не было, — и
## только когда зовущий не на виду у героя.
func _note_calls() -> void:
	_ring_t = maxf(0.0, _ring_t - STATE_RECHECK_SEC)
	_call_card_t = maxf(0.0, _call_card_t - STATE_RECHECK_SEC)
	_lead_t = maxf(0.0, _lead_t - STATE_RECHECK_SEC)
	var quiet: bool = _call_mute > 0.0
	_call_mute = maxf(0.0, _call_mute - STATE_RECHECK_SEC)
	var list: Array = call_list()
	if list.size() != calls and _bell_btn != null:
		_bell_btn.tooltip_text = tr("Хозяйство зовёт: %d. Клик или [J] — журнал, страница «Хозяйство»") % list.size()
	calls = list.size()
	if list.is_empty() and _call_keys.is_empty():
		return
	var keys: Dictionary = {}
	# Кто прозвенит: новый зов не на виду у героя; из нескольких разом — ближний.
	var ring: String = ""
	var ring_far: int = 1 << 30
	var here: Vector2i = World.world_to_cell(player.global_position) if player != null else Vector2i.ZERO
	for c in list:
		var key: String = String(c["key"])
		keys[key] = 0.0
		if _call_keys.has(key) or quiet:
			continue
		var cell: Vector2i = c["cell"]
		var d: Vector2i = cell - here
		var far: int = maxi(absi(d.x), absi(d.y)) if cell.x >= 0 else (1 << 29)
		if far >= RING_NEAR and far < ring_far:
			ring = key
			ring_far = far
	# Зова на доске нет: помним его ещё CALL_FORGET секунд — вернётся раньше, значит, тот же.
	for key in _call_keys:
		if keys.has(key):
			continue
		var gone: float = float(_call_keys[key]) + STATE_RECHECK_SEC
		if gone < CALL_FORGET:
			keys[key] = gone
	_call_keys = keys
	if ring != "" and _ring_t <= 0.0:
		_ring_t = RING_GAP
		call_rings += 1
		_bell_swing = 1.0
		_call_card_t = CALL_CARD_SEC
		_call_card_key = ring
		Sfx.play("gondola_bell", -9.0, 1.25)


## Игрок сам попросил дорогу — тапнул по строке «?» в журнале: карточка «Сейчас» ведёт к этому
## зову CALL_CARD_SEC секунд, как после звонка. false — такого зова уже нет или карточка занята
## подсказками световой мастерской.
func lead_to_call(key: String) -> bool:
	if _guide_owns_card():
		return false
	for c in call_list():
		if String(c["key"]) == key:
			_call_card_t = CALL_CARD_SEC
			_call_card_key = key
			_lead_t = 0.0
			_state_t = 0.0
			return true
	return false


## Игрок тапнул по строке доски без «?» (работает, ждёт своего часа, спит): карточка «Сейчас»
## CALL_CARD_SEC секунд ведёт к этой постройке — «Дорога: …», что с ней сейчас и стрелка с
## шагами (раньше дорогу показывали только строки «?»: «работает» искали по карте сами).
## false — у строки нет места или карточка занята подсказками световой мастерской.
func lead_to_row(row: Dictionary) -> bool:
	var cell: Vector2i = row.get("cell", Vector2i(-1, -1))
	if _guide_owns_card() or cell.x < 0:
		return false
	_lead_row = {"name": String(row.get("name", "")), "cell": cell}
	_lead_t = CALL_CARD_SEC
	_call_card_t = 0.0
	_state_t = 0.0
	return true


## Строка доски хозяйства, к которой ведёт дорога (_lead_row), — свежая: что с постройкой
## сейчас. Подпись строки могла смениться (работник ушёл на другое место, заказ набран, росток
## раскрылся) — тогда первая строка той же постройки. {} — постройки на доске больше нет (сняли).
func _lead_board_row() -> Dictionary:
	var journal = UI.journal
	if journal == null or not is_instance_valid(journal) or not bell_wanted():
		return {}
	var same_place: Dictionary = {}
	for s in journal.board.get("sections", []):
		for r in s["rows"]:
			if r.get("cell") != _lead_row.get("cell"):
				continue
			if String(r["name"]) == String(_lead_row.get("name", "")):
				return r
			if same_place.is_empty():
				same_place = r
	return same_place


## Карточка «Сейчас» ведёт к постройке, выбранной на доске (lead_to_row): имя, значок, что с ней
## и стрелка у края экрана с числом шагов. false — постройки на доске уже нет: карточка — цели.
func _set_lead_card() -> bool:
	var row: Dictionary = _lead_board_row()
	if row.is_empty():
		_lead_t = 0.0
		return false
	var at: Vector2i = row["cell"]
	_call_card_active = true
	_call_caption = String(row["text"])
	tracker_title = "Смена %d · Хозяйство: дорога" % Game.day_number   # i18n: нет — строка замера, на экран не идёт
	tracker_detail = "%s: %s" % [String(row["name"]), String(row["text"])]
	_set_card(tr("Дорога: %s") % FarmBoard.place_title(row), 0, 1, int(row["icon"]), World.cell_to_world(at))
	return true


## Мир сменился (загрузка, новый забег): счёт зовов — заново и первые секунды молча.
func reset_calls() -> void:
	_call_keys = {}
	_call_mute = CALL_MUTE
	calls = 0
	_ring_t = 0.0
	_call_card_t = 0.0
	_call_card_key = ""
	_lead_t = 0.0
	_lead_row = {}


func _on_bell() -> void:
	UI.open_farm_page()


## Значок кнопки: колокольчик и число зовущих. После звонка он качается.
func _draw_bell_btn() -> void:
	var b: Button = _bell_btn
	var ink: Color = Color("#FFB24A")
	var o: Vector2 = b.size * 0.5 + Vector2(-3.0 + roundf(sin(_bell_swing * 18.0) * 2.0 * _bell_swing), -1.0)
	# Купол, юбка, язычок и ушко — пикселями, как значки хотбара.
	b.draw_rect(Rect2(o + Vector2(-1.0, -9.0), Vector2(2.0, 2.0)), ink)
	b.draw_rect(Rect2(o + Vector2(-3.0, -7.0), Vector2(6.0, 2.0)), ink)
	b.draw_rect(Rect2(o + Vector2(-4.0, -5.0), Vector2(8.0, 7.0)), ink)
	b.draw_rect(Rect2(o + Vector2(-6.0, 2.0), Vector2(12.0, 2.0)), ink)
	b.draw_rect(Rect2(o + Vector2(-1.0, 5.0), Vector2(2.0, 2.0)), ink)
	b.draw_rect(Rect2(o + Vector2(-2.0, -4.0), Vector2(1.0, 4.0)), Color(1.0, 0.95, 0.8))
	var font: Font = get_theme_default_font()
	b.draw_string(font, Vector2(b.size.x - 11.0, b.size.y - 5.0), str(mini(calls, 9)), HORIZONTAL_ALIGNMENT_LEFT, -1,
			UI.FONT["small"], C_LINE)


## Кнопка «редактор» на мониторе: котик гуляет по карте мастерской («пройтись котиком»,
## MapEditor.cat_mode) — она возвращает редактор. На телефоне — круглая кнопка TouchControls.
var _edit_btn: Button = null


func _on_edit() -> void:
	if MapEditor.waiting():
		MapEditor.instance.set_cat(false)


## Значок кнопки «редактор»: карандаш.
func _draw_edit_btn() -> void:
	var b: Button = _edit_btn
	var o: Vector2 = b.size * 0.5
	b.draw_colored_polygon(PackedVector2Array([o + Vector2(-8.0, 8.0), o + Vector2(-6.5, 2.5), o + Vector2(3.5, -7.5),
			o + Vector2(7.5, -3.5), o + Vector2(-2.5, 6.5)]), C_INTERACT)
	b.draw_line(o + Vector2(1.0, -5.0), o + Vector2(5.0, -1.0), C_PLATE, 1.5)


func _on_clock() -> void:
	var said: String = Game.cycle_clock()
	if said != "":
		Game.notify(said, Color(1.0, 0.9, 0.6))
	_state_t = 0.0


## Значок на кнопке времени: ночью — месяц, иначе солнце; часы стоят — под ним полоска.
func _draw_clock_btn() -> void:
	var b: Button = _clock_btn
	var o: Vector2 = b.size * 0.5 + Vector2(0.0, -1.0 if Game.clock_stopped() else 0.0)
	var ink: Color = C_INTERACT
	if Game.is_night():
		b.draw_circle(o, 7.0, ink)
		b.draw_circle(o + Vector2(3.5, -3.0), 6.5, C_PLATE)
	else:
		b.draw_circle(o, 4.5, ink)
		for i in 8:
			var ray: Vector2 = Vector2.RIGHT.rotated(TAU * float(i) / 8.0)
			b.draw_line(o + ray * 6.5, o + ray * 9.5, ink, 1.5)
	if Game.clock_stopped():
		b.draw_rect(Rect2(o + Vector2(-8.0, 10.0), Vector2(16.0, 2.0)), ink)


func _layout_blocks() -> Dictionary:
	var L: Dictionary = {}
	var w: float = size.x
	var h: float = size.y
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var tb: Dictionary = _touch_rects()
	var touch: bool = UI.touch_on
	var portrait: bool = UI.touch_portrait(size)
	# На ПК верх экрана — здоровье, импульс, сутки, карта. На телефоне эти блоки
	# кладёт _place_touch_top: верх и центр — игровое поле, HUD только в нижней трети.
	if not touch:
		if player:
			L["hp"] = Rect2(PAD, 8.0, HP_W, HP_H)
			L["emp"] = Rect2(PAD, 8.0 + HP_H + 4.0, HP_W, EMP_H)
			if rest_shown():
				L["rest"] = Rect2(PAD + HP_W + 6.0, 8.0, REST_W, HP_H)
			# Подарки рассвета — справа от импульса, под усталостью (#1267).
			var gifts: Rect2 = _gift_rect(L["emp"], 6.0)
			if gifts.has_area():
				L["gifts"] = gifts
		var dw: float = maxf(_tw(day_label(), fs), STRIP_W)
		L["day"] = Rect2(w - PAD - dw, 6.0, dw, 34.0)
		if Game.creative:
			# Мастерская: кнопка времени — слева от строки суток, которой она правит.
			L["clock"] = Rect2(w - PAD - dw - 8.0 - CLOCK_W, 6.0, CLOCK_W, CLOCK_W)
			if MapEditor.waiting():
				# Котик гуляет по карте из редактора: левее часов — кнопка «редактор».
				L["edit"] = Rect2(w - PAD - dw - 8.0 - 2.0 * CLOCK_W - 6.0, 6.0, CLOCK_W, CLOCK_W)
		elif calls > 0 and bell_wanted():
			# Хозяйство зовёт: колокольчик на том же месте (в мастерской хозяйства нет).
			L["bell"] = Rect2(w - PAD - dw - 8.0 - CLOCK_W, 6.0, CLOCK_W, CLOCK_W)
		if night_countdown >= 0:
			var cw: float = _tw(_countdown_label(), fb) + 24.0
			L["countdown"] = Rect2((w - cw) * 0.5, 8.0, cw, 26.0)
		L["map"] = Rect2(w - MAP_OFFSET.x, MAP_OFFSET.y, MAP_SIZE.x, MAP_SIZE.y)
	var n_team: int = team_mates.size()
	if n_team > 0 and not touch:
		L["team"] = team_plate_rect(w, n_team)
	var right_bottom: float = right_column_bottom(w, n_team)
	# ---- Низ: хотбар по центру свободной полосы между джойстиком и кнопками справа.
	# Портрет: щели между стиком и E нет — хотбар полосой над рядом боя,
	# целиком выше захватов. Кнопки не двигаем. Ландшафт остаётся в щели:
	# захват стика там доходит до ~59 % высоты, треть — только 96 px.
	var lo: float = 0.0
	var hi: float = w
	var n_slots: int = _hotbar_count()
	var slot: float = SLOT_MAX
	var hb_w: float = 0.0
	var hx: float = 0.0
	var hy: float = 0.0
	var hint_max: float = minf(w - 2.0 * PAD, 600.0)
	var band: float = h * TOUCH_BAND
	if portrait:
		# Щели между стиком и E нет: ячейка там сжималась до 27 px (3.4 мм).
		# Шесть ячеек по 78 на 432 не влезают в один ряд (сжатие давало 66, прятание
		# уносило дверь и волокно). Второй ряд — только когда все слоты не влезают
		# в один при ячейке 82. На 512 шесть ещё влезают: лишний ряд съедает плашку.
		# Кнопки не двигаем. Ландшафт — ниже, в щели, без второго ряда.
		var tc: Node = _touch()
		var insets: Vector4 = tc._layout_insets / UI.ui_scale if tc != null else Vector4.ZERO
		var fit: float = w - insets.x - insets.z - 2.0 * PAD
		var cols: int = n_slots
		var one_w: float = SLOT_PORTRAIT * float(n_slots) - 4.0
		if one_w > fit + 0.5:
			cols = mini(n_slots, 5)
			while cols > 1 and SLOT_PORTRAIT * float(cols) - 4.0 > fit + 0.5:
				cols -= 1
		_portrait_cols = cols
		var rows_n: int = int(ceil(float(n_slots) / float(cols)))
		# На невысоком DPI шесть ячеек занимали всего 38 % ширины портрета.
		slot = SLOT_PORTRAIT
		if rows_n == 1:
			slot = maxf(slot, floorf((0.76 * fit + 4.0) / float(cols)))
		hb_w = slot * float(cols) - 4.0
		hx = insets.x + PAD + maxf(0.0, (fit - hb_w) * 0.5)
		var cell_h: float = slot - 4.0
		# Низ полосы — у верхнего захвата стика и нижнего ряда боя
		# (прыжок, бег, E, копать). Меню сверху и Q/V/G в захват не входят:
		# иначе полоса уезжает к верхней трети.
		var grab_top: float = _combat_grab_top(h)
		var block_h: float = cell_h * float(rows_n) + 4.0 * float(rows_n - 1)
		hy = grab_top - block_h
		# При крупном интерфейсе двум рядам всё ещё нужны цель и подсказка над ними.
		band = minf(band, hy - CARD_H_TOUCH_LINE - ROW_H - 2.0 * HINT_GAP_TOUCH)
		lo = PAD
		hi = w - PAD
		hint_max = hi - lo
	else:
		_portrait_cols = 0
		if tb.has("stick") and tb.has("e"):
			lo = (tb["stick"] as Rect2).end.x + PAD
			hi = (tb["e"] as Rect2).position.x - PAD
			# «копать»/«строить» — слева от E и крупнее: полоса кончается у неё, не у E.
			if tb.has("build"):
				hi = minf(hi, (tb["build"] as Rect2).position.x - PAD)
		var slot_cap: float = SLOT_MAX
		# 6 ячеек — крупнее: min(42 × 10 / n, 64). На телефоне потолок 42: 64 px
		# на 2.5 съедает полосу мира.
		if n_slots < SLOT_COUNT:
			slot_cap = minf(SLOT_TOUCH * float(SLOT_COUNT) / float(n_slots), SLOT_TOUCH_MAX)
			if touch:
				slot_cap = SLOT_TOUCH
		slot = clampf(floorf((hi - lo) / float(n_slots)), 16.0, slot_cap)
		hb_w = slot * float(n_slots) - 4.0
		hx = clampf(w * 0.5 - hb_w * 0.5, lo, maxf(lo, hi - hb_w))
		var bottom: float = HOTBAR_BOTTOM_LAND if touch else HOTBAR_BOTTOM
		hy = h - bottom - (slot - 4.0)
		# На телефоне хотбар остаётся у нижнего края (HOTBAR_BOTTOM_LAND, 4 px).
		# Ряд боя его не поднимает: поднятие сажало полосу на героя и выносило
		# её из нижней трети. На ПК tb пуст — HOTBAR_BOTTOM не меняется.
		hint_max = minf(minf(w - 2.0 * PAD, 600.0), hi - lo)
	L["slot"] = slot
	var hb_h: float = slot - 4.0
	if _portrait_cols > 0:
		var rows_n: int = int(ceil(float(n_slots) / float(_portrait_cols)))
		hb_h = (slot - 4.0) * float(rows_n) + 4.0 * float(rows_n - 1)
	L["hotbar"] = Rect2(hx, hy, hb_w, hb_h)
	# Ландшафт: захват стика шире видимого круга и задевает хотбар у нижнего
	# края. Сужаем по X, высоту не трогаем. Портрет уже выше всех захватов —
	# сужение по X снова зажало бы ячейку до 27 px, его нет.
	if touch and not portrait:
		var hb_grabs: Array = _grab_circles()
		if _hits_grab(L["hotbar"], hb_grabs):
			var shrunk: Rect2 = _shrink_off_grabs(L["hotbar"], hb_grabs)
			if shrunk.size.x >= 48.0:
				L["hotbar"] = shrunk
				hx = shrunk.position.x
				hb_w = shrunk.size.x
	var stack_top: float = hy
	var gap: float = HINT_GAP_TOUCH if touch else HINT_GAP
	var hint_h: float = ROW_H
	# Ландшафт: 54 лог. px между верхом нижней трети и хотбаром. Цель 22 + зазор 6
	# + строка 20 + зазор 6 = 54. Портрет не сжимаем: там 24/10 и хотбар 78.
	if touch and not portrait:
		gap = HINT_GAP_LAND
		hint_h = HINT_H_LAND
	# Телефон: цель раньше плашки. На узком ландшафте единственная широкая щель —
	# у границы нижней трети, выше стика. Плашка, севшая туда первой, прятала этап.
	# Но вводной строке нужен свой ряд: иначе цель занимает щель над хотбаром и
	# плашка пересекает карточку. Резерв — высота строки и зазор, не сама плашка.
	if touch and _plate_text() != "":
		stack_top -= hint_h + gap
	if touch:
		_place_touch_strip(L, tb)
		_place_touch_top(L, tb, band, portrait, stack_top)
		if L.has("card"):
			stack_top = minf(stack_top, (L["card"] as Rect2).position.y)
	var plate: String = _plate_text()
	if plate != "":
		var hfont: int = fb
		var ht: String = plate
		if touch:
			# Кегль плашки не крупнее цифр ячеек хотбара. Ширина = текст + поля,
			# не на весь экран. Не влезла в щель — короче текст, плашку не прячем.
			hfont = _slot_font()
			var hpad: float = 0.0 if portrait else 16.0
			if plate.begins_with(_pick_word()):
				hpad += PICK_ICON   # у кнопки «Забрать» слева значок
			ht = _touch_plate_fit(plate, hfont, hint_max - hpad)
		else:
			ht = _fit_text(plate, fb, hint_max - 16.0)
		if ht != "":
			L["hint_text"] = ht
			L["hint_font"] = hfont
			# Поля по 8 с обеих сторон. Ширина — по нарисованной строке, не шире экрана.
			# Кнопке «Забрать» на телефоне — ещё место под значок.
			var side: float = 16.0 + (PICK_ICON if touch and ht.begins_with(_pick_word()) else 0.0)
			var hw: float = minf(_tw(ht, hfont) + side, w - 2.0 * PAD)
			var grabs: Array = _grab_circles()
			var slot_r: Rect2 = Rect2()
			var hint_ceiling: float = stack_top
			if L.has("card"):
				hint_ceiling = minf(hint_ceiling, (L["card"] as Rect2).position.y - gap)
			if portrait:
				var hx0: float = clampf(hx + hb_w * 0.5 - hw * 0.5, PAD, maxf(PAD, w - PAD - hw))
				# hy — верх верхнего ряда. Плашка над ним, не между рядами:
				# иначе она закрывает слоты 0–4, и дверь с волокном не выбрать.
				# Два ряда на 432 поднимают хотбар к границе трети: щели в 34 px
				# (строка 24 + зазор 10) нет. Зазоры сжимаем до 4, плашку не прячем.
				slot_r = _portrait_hint_slot(L, hx0, hy, hw, hint_h, gap, band)
				if slot_r.has_area() and slot_r.size.x + 0.5 < hw:
					hw = slot_r.size.x
					var shorter: String = _touch_plate_fit(_refit_src(plate, ht), hfont, maxf(48.0, hw - side))
					if shorter != "":
						ht = shorter
						L["hint_text"] = ht
				# Отсчёт ставится до плашки и не знает, что карточка уехала к границе
				# трети. На 432 он остаётся на 640 и задевает карточку. Сдвигаем в её
				# ряд, справа, не пересекая плашку.
				if L.has("countdown") and L.has("card"):
					var cd_now: Rect2 = L["countdown"]
					var card_now: Rect2 = L["card"]
					if cd_now.intersects(card_now) or (slot_r.has_area() and cd_now.intersects(slot_r)):
						var moved_cd: Rect2 = _countdown_on_card_row(card_now, cd_now)
						if moved_cd.has_area() and not moved_cd.intersects(card_now) and not (slot_r.has_area() and moved_cd.intersects(slot_r)):
							L["countdown"] = moved_cd
							_countdown_font = UI.FONT["small"]
			elif not grabs.is_empty():
				# Прямо над хотбаром, в нижней трети. Свободный поиск сажал плашку
				# в щель у границы трети и вытеснял цель — здесь ряд фиксирован.
				var y_hint: float = hy - gap - hint_h
				if y_hint + 0.5 >= h * TOUCH_BAND:
					slot_r = _hint_row(grabs, y_hint, hw, hint_h, hx + hb_w * 0.5)
					if not slot_r.has_area():
						var shorter: String = _touch_plate_fit(_refit_src(plate, ht), hfont, maxf(48.0, hw * 0.55))
						if shorter != "" and _tw(shorter, hfont) + side + 0.5 < hw:
							hw = _tw(shorter, hfont) + side
							ht = shorter
							slot_r = _hint_row(grabs, y_hint, hw, hint_h, hx + hb_w * 0.5)
				if slot_r.has_area():
					L["hint_text"] = ht
			else:
				var h_lo: float = maxf(PAD, lo)
				var h_hi: float = hi
				var hcx: float = clampf(hx + hb_w * 0.5 - hw * 0.5, h_lo, maxf(h_lo, minf(w - PAD, h_hi) - hw))
				slot_r = Rect2(hcx, hy - gap - hint_h, hw, hint_h)
			if slot_r.has_area() and not _hits_grab(slot_r, grabs):
				L["hint"] = slot_r
				L["hint_pick"] = touch and String(L["hint_text"]).begins_with(_pick_word())
				stack_top = minf(stack_top, slot_r.position.y)
	if touch:
		if not L.has("card"):
			_lay_guide_help_band(L, band)
		_drop_grab_hits(L)
		return L
	# ---- Слева: карточка «Сейчас» (x=14, y=54), под ней — одна строка подсказки
	# этапа. Мощность и старый трекер на экран не идут (#160).
	var rows: Array = _status_rows()
	var card_y: float = CARD_Y
	var card_x: float = CARD_X
	if L.has("emp"):
		card_y = maxf(card_y, (L["emp"] as Rect2).end.y + 6.0)
	var y0: float = card_y
	if player and card_text != "":
		var cap: float = (L["map"] as Rect2).position.x - card_x - 8.0
		var ch: float = _card_h()
		var cw: float = minf(_card_width(), maxf(96.0, cap))
		L["card"] = Rect2(card_x, card_y, cw, ch)
		_fit_card_title(L, cw)
		_lay_guide_buttons(L, L["card"])
		y0 = card_y + ch + 4.0
	elif Game.help_hidden and _workshop_available():
		_place_help_button(L, true, Rect2(CARD_X, CARD_Y, 28.0, 28.0))
	# На телефоне между низом верхнего стека и верхом нижней плашки — не меньше
	# 40 логических px мира. На ПК зазор прежний (4).
	var s_limit: float = stack_top - (40.0 if UI.touch_on else 4.0)
	if not notes.is_empty():
		s_limit -= ROW_H
	if tb.has("build"):
		s_limit = minf(s_limit, (tb["build"] as Rect2).position.y - 4.0)
	var blockers: Array = [L["map"]]
	if L.has("team"):
		blockers.append(L["team"])
	blockers.append_array(tb.values())
	var s_bottom: float = _status_place(rows, y0, s_limit, blockers)
	L["rows"] = rows
	if not rows.is_empty():
		var sw: float = 0.0
		for r in rows:
			sw = maxf(sw, float(r["w"]))
		L["status"] = Rect2(PAD, y0, sw + 20.0, s_bottom - y0)
	# ---- Уведомления: над подсказкой и нижним рядом кнопок, под статусом и правым столбцом.
	# Два варианта: у правого края (под миникартой и колонкой кнопок) и левее колонки кнопок
	# (на низких экранах) — берём тот, куда влезает больше строк. Джойстик и «копать» обходятся.
	var n_bottom: float = stack_top - 4.0
	var rows_end: float = s_bottom if not rows.is_empty() else (CARD_Y + _card_h() if L.has("card") else 0.0)
	for id in tb:
		if id == "e" or id == "run" or id == "jump" or id == "build":
			n_bottom = minf(n_bottom, (tb[id] as Rect2).position.y - 4.0)
	var top_a: float = maxf(right_bottom, rows_end) + 4.0
	var top_b: float = rows_end + 4.0
	var x_b: float = w - PAD
	for id in tb:
		var b: Rect2 = tb[id]
		if id == "e" or id == "run" or id == "jump" or id == "stick" or id == "build":
			continue
		if b.position.y < n_bottom:
			if b.end.x > w - PAD - 240.0:
				top_a = maxf(top_a, b.end.y + 4.0)
			if b.end.y > top_b:
				x_b = minf(x_b, b.position.x - PAD)
	if x_b > (L["map"] as Rect2).position.x - PAD:
		top_b = maxf(top_b, right_bottom + 4.0)
	var n_right: float = w - PAD
	var n_top: float = top_a
	var n_left: float = PAD
	var best_fit: int = -1
	for opt in [[w - PAD, top_a], [x_b, top_b]]:
		var xr: float = opt[0]
		var tp: float = opt[1]
		var xl: float = PAD
		for id in ["stick", "build"]:
			if tb.has(id):
				var lb: Rect2 = tb[id]
				if lb.end.y > tp and lb.position.y < n_bottom:
					xl = maxf(xl, lb.end.x + PAD)
		var ft: int = int(floorf((n_bottom - tp) / ROW_H)) if xr - xl >= 120.0 else 0
		if ft > best_fit:
			best_fit = ft
			n_right = xr
			n_top = tp
			n_left = xl
	# Строки снизу вверх: одно оповещение — целиком (до NOTE_ROWS_FULL строк), остальные —
	# по строке (_note_lines). Раньше длинные подсказки для детей (каждая седьмая в игре
	# длиннее 62 знаков) обрывались «…». src — номер оповещения у строки.
	var room: int = maxi(best_fit, 0)
	var max_w: float = minf(n_right - n_left, 620.0)
	var feed: Dictionary = _note_lines(fb, max_w, room, NOTE_ROWS_FULL)
	var lines: Array = feed["lines"]
	var nw: float = float(feed["w"])
	if not lines.is_empty():
		L["notes"] = Rect2(n_right - nw, n_bottom - float(lines.size()) * ROW_H, nw, float(lines.size()) * ROW_H)
		L["note_lines"] = lines
		L["note_src"] = feed["src"]
	return L





## Плашка портрета над верхним рядом хотбара. На 432 два ряда поднимают хотбар
## к границе трети: щели в 34 px (строка 24 + зазор 10) нет. Зазоры сжимаем до 4,
## карточку поднимаем к границе трети. Отсчёт, севший в эту щель, уходит в ряд
## карточки. Плашку не прячем: пустой прямоугольник делает «Забрать» нетапабельной.
func _portrait_hint_slot(L: Dictionary, hx0: float, hy: float, hw: float, hint_h: float, gap: float, band: float) -> Rect2:
	var gap_use: float = gap
	var h_use: float = hint_h
	var y: float = hy - gap_use - h_use
	var card: Rect2 = L["card"] if L.has("card") else Rect2()
	if card.has_area() and y + 0.5 < card.end.y + gap_use:
		gap_use = 4.0
		y = hy - gap_use - h_use
		var lifted: float = y - gap_use - card.size.y
		if lifted + 0.5 >= band:
			card.position.y = lifted
			_commit_card(L, card)
		elif card.position.y + 0.5 > band:
			card.position.y = band
			_commit_card(L, card)
	# Отсчёт ставится раньше и не знает нового ряда карточки. На 432 он на 640,
	# карточка на 643.7 — пересечение 3.7 px. Уводим секунды в её ряд, справа.
	if L.has("countdown") and card.has_area():
		var cd_early: Rect2 = L["countdown"]
		# Общая граница — не пересечение: иначе 512 сдвигает отсчёт на полосу суток.
		var overlaps: bool = cd_early.position.x < card.end.x - 0.5 and cd_early.end.x > card.position.x + 0.5 			and cd_early.position.y < card.end.y - 0.5 and cd_early.end.y > card.position.y + 0.5
		if overlaps:
			var beside_early: Rect2 = _countdown_on_card_row(card, cd_early)
			if beside_early.has_area():
				# Карточка могла сузиться, чтобы справа остался зазор 6.
				if card.end.x + 5.0 > beside_early.position.x:
					card.size.x = beside_early.position.x - 6.0 - card.position.x
				_commit_card(L, card)
				L["countdown"] = beside_early
				_countdown_font = UI.FONT["small"]
	if card.has_area() and y + 0.5 < card.end.y + 4.0:
		# Карточка и отсчёт делят ряд у границы трети, плашка — щель над хотбаром.
		var share: float = band
		if L.has("countdown"):
			var cd0: Rect2 = L["countdown"]
			if cd0.intersects(Rect2(PAD, share, size.x - 2.0 * PAD, card.size.y)) or cd0.end.y > share + card.size.y + 0.5:
				var moved: Rect2 = _countdown_on_card_row(card, cd0)
				if moved.has_area():
					L["countdown"] = moved
					_countdown_font = UI.FONT["small"]
		card.position.y = share
		_commit_card(L, card)
		y = card.end.y + 4.0
		var room: float = hy - 4.0 - y
		if room + 0.5 < h_use:
			h_use = maxf(18.0, room)
		if y + h_use > hy - 4.0 + 0.5:
			y = hy - 4.0 - h_use
	if y + 0.5 < band:
		y = band
	var slot_r: Rect2 = Rect2(hx0, y, hw, h_use)
	if card.has_area() and slot_r.intersects(L["card"]):
		var below: float = (L["card"] as Rect2).end.y + 4.0
		if below + h_use <= hy - 4.0 + 0.5:
			slot_r.position.y = below
			slot_r.size.y = minf(h_use, hy - 4.0 - below)
	if slot_r.position.y + 0.5 < band or slot_r.end.y > hy - 4.0 + 0.5 or slot_r.intersects(L["hotbar"]):
		return Rect2()
	if L.has("card") and slot_r.intersects(L["card"]):
		return Rect2()
	if L.has("countdown") and slot_r.intersects(L["countdown"]):
		var cd: Rect2 = L["countdown"]
		var beside: Rect2 = _countdown_on_card_row(L["card"] if L.has("card") else Rect2(PAD, band, 48.0, 22.0), cd)
		if beside.has_area() and not beside.intersects(slot_r):
			L["countdown"] = beside
			_countdown_font = UI.FONT["small"]
		else:
			var left: float = cd.position.x - 4.0 - slot_r.position.x
			var right: float = slot_r.end.x - (cd.end.x + 4.0)
			if left >= 48.0 and left >= right:
				slot_r.size.x = left
			elif right >= 48.0:
				slot_r.position.x = cd.end.x + 4.0
				slot_r.size.x = right
	if slot_r.size.y + 0.5 < 16.0 or slot_r.size.x + 0.5 < 48.0:
		return Rect2()
	return slot_r


## Карточка сдвинулась — подпись и кнопки этапа едут вместе с ней.
func _commit_card(L: Dictionary, card: Rect2) -> void:
	L["card"] = card
	_fit_card_title(L, card.size.x)
	_lay_guide_buttons(L, card)


## Отсчёт в ряду карточки, справа от неё. На 432 кармана сбоку хотбара нет.
func _countdown_on_card_row(card: Rect2, cd: Rect2) -> Rect2:
	if not card.has_area():
		return Rect2()
	var need: float = cd.size.x
	# Зазор 6, не 4: Rect2.intersects считает общую границу пересечением.
	var x0: float = card.end.x + 6.0
	if x0 + need > size.x - PAD + 0.5:
		x0 = size.x - PAD - need
	if x0 < card.end.x + 6.0:
		var shrink: float = x0 - 6.0 - card.position.x
		if shrink + 0.5 >= 48.0:
			card.size.x = shrink
		else:
			return Rect2()
	var cr: Rect2 = Rect2(x0, card.position.y, need, card.size.y)
	if cr.end.x > size.x - PAD + 0.5 or cr.position.x < card.end.x + 5.0:
		return Rect2()
	if _hits_grab(cr, _grab_circles()):
		return Rect2()
	return cr


## Миникарта телефона: 96×28, в нижней трети, не на кнопках и не на захватах.
## Сначала правый край, не влезла — карман над рядом боя. Кнопки не двигаем.
func _touch_map_rect(tb: Dictionary, band: float, h: float, occupied: Array = []) -> Rect2:
	var w: float = size.x
	var mw: float = float(MAP_SIZE_TOUCH.x)
	var mh: float = float(MAP_SIZE_TOUCH.y)
	var candidates: Array = []
	candidates.append(Rect2(w - MAP_RIGHT_TOUCH - mw, maxf(band + CARD_H_TOUCH_LINE + 4.0, h - HOTBAR_BOTTOM_TOUCH - mh - 6.0), mw, mh))
	var row_top: float = h
	var row_left: float = w
	for id in ["build", "e", "run", "jump"]:
		if tb.has(id):
			var br: Rect2 = tb[id]
			row_top = minf(row_top, br.position.y)
			row_left = minf(row_left, br.position.x)
	if row_top < h:
		candidates.append(Rect2(maxf(row_left, w - MAP_RIGHT_TOUCH - mw), row_top - mh - 4.0, mw, mh))
	var grabs: Array = _grab_circles()
	for c in candidates:
		var cr: Rect2 = c
		if cr.position.y + 0.5 < band:
			continue
		if cr.end.y > h + 0.5 or cr.end.x > w - MAP_RIGHT_TOUCH + 0.5 or cr.position.x < 0.0:
			continue
		if _hits(cr, tb.values()) or _hits(cr, occupied) or _hits_grab(cr, grabs):
			continue
		return cr
	return Rect2()


## Полоса цели телефона. Всегда, пока card_text не пуст: 22–24 px над плашкой
## (если она есть) иначе над хотбаром, зазор HINT_GAP_TOUCH, y ≥ band.
## Текст не режется. Не влезла — меньше поля и иконка. Захват сдвигает по X.
## Пересечения с плашкой, хотбаром, HP, импульсом, силуэтом и захватом нет:
## если на выбранной высоте X занят — берём свободный промежуток той же полосы.
func _place_touch_card(L: Dictionary, band: float, hint_top: float) -> Rect2:
	var portrait: bool = size.y > size.x * 1.2
	var line: String = _card_line_text()
	if line == "":
		return Rect2()
	# «×» помощника стоит внутри полосы справа: его ширину — в нужную ширину, иначе
	# цель режется «…» при свободном месте.
	var guide_w: float = 0.0
	if _guide_owns_card() and _guide_hide != null:
		guide_w = (_guide_hide as Button).get_combined_minimum_size().x
	# Кнопка «?» (помощь погашена) встаёт сразу за полосой (_place_help_button). Её место —
	# тоже в нужную ширину: иначе полоса занимала всю щель между захватами, а «?» садилась
	# на кнопку справа («меню», «копать», «чат»). В конце полоса это место отдаёт.
	var help_w: float = 0.0
	if _guide_help != null and Game.help_hidden and _workshop_available():
		help_w = HELP_GAP + HELP_W
	guide_w += help_w
	var w: float = size.x
	var line_h: float = CARD_H_TOUCH_LINE
	var card_gap: float = HINT_GAP_LAND if not portrait else HINT_GAP_TOUCH
	var top: float = hint_top - card_gap
	if top - line_h + 0.5 < band:
		line_h = CARD_H_TOUCH_MIN
	var y0: float = top - line_h
	if y0 + 0.5 < band:
		y0 = band
	var floor_y: float = size.y - line_h
	if L.has("hotbar"):
		var hb_gap: float = card_gap if portrait else HINT_GAP_TOUCH
		# Верх блока — верхний ряд. Карточка не садится на слоты второго ряда.
		floor_y = minf(floor_y, (L["hotbar"] as Rect2).position.y - hb_gap - line_h)
		# Два ряда поднимают хотбар, и низ свободной полосы попадает в захват боя.
		# Карточка там перехватывает тап по верхнему ряду. Потолок — над захватом.
		if portrait:
			var grab_top: float = _combat_grab_top(size.y)
			floor_y = minf(floor_y, grab_top - hb_gap - line_h)
	# Ландшафт с плашкой: единственный ряд цели — над ней, у границы трети.
	# Поиск снизу вверх сажает цель на хотбар или прячет. Ряд фиксируем.
	if not portrait and hint_top + 0.5 < (L["hotbar"] as Rect2).position.y if L.has("hotbar") else false:
		floor_y = minf(floor_y, maxf(band, hint_top - card_gap - line_h))
	# Плашка ещё не стоит, но ввод её потребует: оставляем под целью ряд и зазор,
	# иначе полоса садится на единственную широкую щель и ввод пропадает.
	# Выше границы трети не поднимаем — цель должна остаться в нижней трети.
	var grabs: Array = _grab_circles()
	if help_w > 0.0:
		# «?» выше строки цели: кнопка не сжимается ниже своего шрифта (HELP_W против
		# 22–24 px строки). На эту разницу захваты для поиска щели крупнее — и «?» мимо них.
		var extra: float = HELP_W - CARD_H_TOUCH_MIN
		grabs = grabs.map(func(g: Dictionary) -> Dictionary: return {"c": g["c"], "r": float(g["r"]) + extra})
	var fs: int = UI.FONT["small"]
	var pad: float = CARD_LINE_PAD
	var icon: float = CARD_ICON_LINE
	var text_w: float = (_tw(line, fs) + guide_w)
	var need: float = pad + icon + pad + text_w + pad
	# Сумерки: справа остаётся полоса отсчёта (#310). Иначе карточка на 200–250 %
	# занимает всю ширину ряда, и «НОЧЬ ЧЕРЕЗ» пропадает. Кегль цели не трогаем —
	# режем поля и иконку, как и без резерва.
	var cd_reserve: float = 0.0
	var cd_keep: bool = false
	if night_countdown >= 0 and not L.has("countdown"):
		# body, если влезает; иначе small — тот же кегль, которым рисуется запасной
		# отсчёт. Резерв не сбрасываем: на 288 лог. px щели над целью нет.
		cd_reserve = _tw(_countdown_label(), UI.FONT["body"]) + 12.0
		if cd_reserve + 48.0 > w:
			cd_reserve = _tw(_countdown_label(), UI.FONT["small"]) + 8.0
		cd_keep = true
	# Плашка ещё не стоит. Если под целью останется ряд и зазор, а строка цели
	# всё ещё влезает выше — оставляем этот ряд плашке. Иначе цель как была.
	if not L.has("hint") and _plate_text() != "" and L.has("hotbar"):
		var plate_w: float = _tw(_plate_text(), _slot_font()) + (0.0 if portrait else 16.0)
		var plate_gap: float = HINT_GAP_LAND if not portrait else HINT_GAP_TOUCH
		var plate_h: float = HINT_H_LAND if not portrait else ROW_H
		var plate_top: float = (L["hotbar"] as Rect2).position.y - plate_gap
		# Ландшафт: ряд плашки фиксирован над хотбаром. Не ищем щель выше —
		# иначе цель отдаёт плашке верх трети и сама вытесняется.
		var plate_slot: Rect2 = Rect2()
		if not portrait:
			plate_slot = _grab_gap_slot(grabs, plate_top - plate_h, plate_top, plate_w, plate_h)
		else:
			plate_slot = _grab_gap_slot(grabs, band, plate_top, plate_w, plate_h)
		var card_h: float = CARD_H_TOUCH_MIN if plate_slot.position.y - plate_gap - CARD_H_TOUCH_LINE + 0.5 < band else CARD_H_TOUCH_LINE
		if plate_slot.has_area() and plate_slot.position.y + 0.5 >= band + plate_gap + card_h:
			var raised: float = maxf(band, plate_slot.position.y - plate_gap - card_h)
			if _card_x_gap(raised, card_h, need, [], grabs, 0.0, w).size.x + 0.5 >= need:
				floor_y = minf(floor_y, raised)
				line_h = card_h
	# Сначала ряд, куда строка влезает целиком при FONT.small, иконке 16 и полях 8.
	# Нет такого — режем поля и иконку. Всё ещё нет (стик и Q на 512 лог. px
	# оставляют 349, строка 381) — кегль, не текст и не «…».
	var picked: Rect2 = _card_pick_reserved(line_h, need, band, floor_y, L, grabs, cd_reserve)
	while not picked.has_area() and pad > CARD_LINE_PAD_MIN + 0.01:
		pad = maxf(CARD_LINE_PAD_MIN, pad - 2.0)
		need = pad + icon + pad + text_w + pad
		picked = _card_pick_reserved(line_h, need, band, floor_y, L, grabs, cd_reserve)
	while not picked.has_area() and icon > CARD_ICON_LINE_MIN + 0.01:
		icon = maxf(CARD_ICON_LINE_MIN, icon - 2.0)
		need = pad + icon + pad + text_w + pad
		picked = _card_pick_reserved(line_h, need, band, floor_y, L, grabs, cd_reserve)
	while not picked.has_area() and icon > 0.5:
		icon = 0.0
		pad = 0.0
		need = text_w
		picked = _card_pick_reserved(line_h, need, band, floor_y, L, grabs, cd_reserve)
	while not picked.has_area() and fs > CARD_FONT_LINE_MIN:
		fs -= 1
		text_w = (_tw(line, fs) + guide_w)
		need = text_w
		picked = _card_pick_reserved(line_h, need, band, floor_y, L, grabs, cd_reserve)
	if not picked.has_area() and cd_reserve > 0.0 and not cd_keep:
		cd_reserve = 0.0
		picked = _card_pick_row(line_h, need, band, floor_y, L, grabs)
	if not picked.has_area() and cd_keep and cd_reserve > 0.0:
		# Щель над целью короче строки отсчёта. Секунды садятся в этот же ряд:
		# справа остаётся cd_reserve, цель ужимается до остатка. Не поднимаем
		# хотбар и не выходим из нижней трети.
		var yb: float = floor_y
		var forced: Rect2 = Rect2()
		while yb + 0.5 >= band and not forced.has_area():
			if not _card_row_blocked(yb, line_h, L):
				var gap: Rect2 = _card_x_gap(yb, line_h, 48.0 + cd_reserve, [], grabs, 0.0, w)
				if gap.size.x + 0.5 >= 48.0 + cd_reserve:
					var cw: float = gap.size.x - cd_reserve
					forced = Rect2(gap.position.x, yb, cw, line_h)
			yb -= 1.0
		if forced.has_area():
			picked = forced
			while fs > CARD_FONT_LINE_MIN and (_tw(line, fs) + guide_w) > picked.size.x + 0.5:
				fs -= 1
			text_w = (_tw(line, fs) + guide_w)
			pad = 0.0
			icon = 0.0
	if not picked.has_area():
		# Полосу не стираем: самый широкий ряд, даже если строка чуть шире.
		var best: Rect2 = Rect2()
		var yb: float = band
		while yb <= floor_y + 0.5:
			if not _card_row_blocked(yb, line_h, L):
				var avoid: Array = [L["countdown"]] if L.has("countdown") else []
				var gap: Rect2 = _card_x_gap(yb, line_h, need, avoid, grabs, 0.0, w)
				if gap.size.x > best.size.x:
					best = gap
			yb += 1.0
		picked = best if best.has_area() else Rect2(0.0, y0, w, line_h)
		while fs > CARD_FONT_LINE_MIN and (_tw(line, fs) + guide_w) > picked.size.x + 0.5:
			fs -= 1
		text_w = (_tw(line, fs) + guide_w)
	var cr: Rect2 = picked
	if cr.size.x > text_w + 0.5 and pad <= 0.5 and icon <= 0.5:
		var room: float = cr.size.x - text_w
		if room + 0.5 >= CARD_ICON_LINE_MIN + 3.0 * CARD_LINE_PAD_MIN:
			icon = CARD_ICON_LINE_MIN
			pad = CARD_LINE_PAD_MIN
		elif room + 0.5 >= 3.0 * CARD_LINE_PAD_MIN:
			pad = minf(CARD_LINE_PAD_MIN, floor(room / 3.0))
	if cr.position.y + 0.5 < band:
		cr.position.y = band
	if cr.size.y + 0.5 < CARD_H_TOUCH_MIN:
		cr.size.y = CARD_H_TOUCH_MIN
	elif cr.size.y > CARD_H_TOUCH_LINE + 0.5:
		cr.size.y = CARD_H_TOUCH_LINE
	# Рамка не шире щели: рост задевает захват. Текст уже вписан кеглем.
	if cr.size.x > picked.size.x:
		cr.size.x = picked.size.x
	# Правый край найденной щели — кнопке «?»: она встанет за полосой, мимо захватов.
	if help_w > 0.0 and cr.size.x - help_w >= 48.0:
		cr.size.x -= help_w
	L["card_icon_px"] = icon
	L["card_pad"] = pad
	L["card_font"] = fs
	return cr


## Ряд в [band, floor], куда строка ширины need влезает между захватами,
## не на плашку и не на хотбар. Сначала запрошенная высота, потом выше неё.
## Как _card_pick_row, но справа оставляет reserve под отсчёт ночи.
func _card_pick_reserved(line_h: float, need: float, band: float, floor_y: float, L: Dictionary, grabs: Array, reserve: float) -> Rect2:
	if reserve <= 0.5:
		return _card_pick_row(line_h, need, band, floor_y, L, grabs)
	var y: float = floor_y
	while y + 0.5 >= band:
		if not _card_row_blocked(y, line_h, L):
			var avoid: Array = [L["countdown"]] if L.has("countdown") else []
			var gap: Rect2 = _card_x_gap(y, line_h, need + reserve, avoid, grabs, 0.0, size.x)
			if gap.size.x + 0.5 >= need + reserve:
				var room: float = gap.size.x - reserve
				var cw: float = minf(need, room)
				var cx: float = clampf(gap.position.x, gap.position.x, gap.end.x - reserve - cw)
				var cr: Rect2 = Rect2(cx, y, cw, line_h)
				if not _card_blocked(cr, [], grabs):
					return cr
		y -= 1.0
	return Rect2()


func _card_pick_row(line_h: float, need: float, band: float, floor_y: float, L: Dictionary, grabs: Array) -> Rect2:
	# Снизу вверх: самый нижний свободный ряд. Верхний (граница трети) оставляем
	# плашке ввода — иначе она пропадает, а цель садится в её щель.
	var y: float = floor_y
	while y + 0.5 >= band:
		if not _card_row_blocked(y, line_h, L):
			var avoid: Array = [L["countdown"]] if L.has("countdown") else []
			var gap: Rect2 = _card_x_gap(y, line_h, need, avoid, grabs, 0.0, size.x)
			if gap.size.x + 0.5 >= need:
				var cw: float = minf(need, gap.size.x)
				var cx: float = clampf((size.x - cw) * 0.5, gap.position.x, gap.end.x - cw)
				var cr: Rect2 = Rect2(cx, y, cw, line_h)
				if not _card_blocked(cr, [], grabs):
					return cr
				return Rect2(gap.position.x, y, cw, line_h)
		y -= 1.0
	return Rect2()


## Высота занята плашкой или хотбаром: туда полосу не опускаем.
func _card_row_blocked(y: float, line_h: float, L: Dictionary) -> bool:
	var row: Rect2 = Rect2(0.0, y, size.x, line_h)
	if L.has("hint") and row.intersects(L["hint"]):
		return true
	if L.has("hotbar") and row.intersects(L["hotbar"]):
		return true
	return false


func _card_blocked(r: Rect2, avoid: Array, grabs: Array) -> bool:
	return _hits(r, avoid) or _hits_grab(r, grabs)


## Свободный по X промежуток на высоте полосы: не задевает hint, хотбар, кнопки,
## силуэт и круги захвата. Пустой — промежутка шириной хотя бы 48 нет.
func _card_x_gap(y: float, line_h: float, _need: float, avoid: Array, grabs: Array, lo: float, hi: float) -> Rect2:
	var cuts: Array = []
	for b in avoid:
		var br: Rect2 = b
		if br.end.y <= y + 0.5 or br.position.y >= y + line_h - 0.5:
			continue
		if br.end.x <= lo or br.position.x >= hi:
			continue
		cuts.append([maxf(lo, br.position.x), minf(hi, br.end.x)])
	for g in grabs:
		var c: Vector2 = g["c"]
		var rad: float = float(g["r"])
		var dy: float = 0.0
		if c.y < y:
			dy = y - c.y
		elif c.y > y + line_h:
			dy = c.y - (y + line_h)
		if dy >= rad:
			continue
		var dx: float = sqrt(rad * rad - dy * dy)
		cuts.append([maxf(lo, c.x - dx), minf(hi, c.x + dx)])
	cuts.sort_custom(func(a, b): return a[0] < b[0])
	var best_x: float = lo
	var best_w: float = 0.0
	var cursor: float = lo
	for cut in cuts:
		if cut[0] - cursor > best_w:
			best_w = cut[0] - cursor
			best_x = cursor
		cursor = maxf(cursor, cut[1])
	if hi - cursor > best_w:
		best_w = hi - cursor
		best_x = cursor
	# Порог 48 отбрасывал единственную щель шире строки: на 512 лог. px она 393,
	# а строка 381. Узкий промежуток отсечёт вызывающий по need, не этот порог.
	if best_w <= 0.5:
		return Rect2()
	return Rect2(best_x, y, best_w, line_h)


## Строка полосы: «этап/всего  цель», при need > 1 ещё «  есть / нужно».
## 0 / 1 не пишем. Свободная игра — clampi(objective_stage, 1, 6); глава — stage главы.
func _card_line_text() -> String:
	if card_text == "":
		return ""
	if _guide_owns_card():
		# На телефоне действие обозначено значком, чтобы оставить место для цели.
		return card_text if UI.touch_on else _guide_card_action() + " · " + card_text
	if _voyage_card_active:
		return "%s  %s" % [card_text, _voyage_progress()] if card_need > 1 else card_text
	if _call_card_active:
		# Зов — не этап: «6/6» перед ним ни о чём не говорит.
		return card_text
	var st: int = 1
	var total: int = Game.OBJECTIVE_STAGES
	if Game.in_mission() and Game.mission != null:
		st = int(Game.mission.stage) + 1
		total = maxi(1, int(Game.mission.stages_total()))
	else:
		st = clampi(Game.objective_stage, 1, Game.OBJECTIVE_STAGES)
		if Game.relay_active:
			st = Game.OBJECTIVE_STAGES
	var line: String = "%d/%d  %s" % [st, total, card_text]
	if card_need > 1:
		line += "  %d / %d" % [card_have, card_need]
	return line


func _place_touch_top(L: Dictionary, tb: Dictionary, band: float, portrait: bool, stack_top: float) -> void:
	var w: float = size.x
	var h: float = size.y
	var fs: int = UI.FONT["small"]
	var taken: Array = []
	for id in tb:
		taken.append(tb[id])
	var hint_top: float = stack_top
	if L.has("hint"):
		hint_top = (L["hint"] as Rect2).position.y
	var ceiling: float = hint_top - HINT_GAP_TOUCH
	# Два ряда хотбара поднимают плашку к захвату боя, и щель над ней пропадает.
	# Отсчёт может сесть между верхом хотбара и захватом: тап по хотбару важнее,
	# но секунды не должны пропадать.
	if L.has("hotbar"):
		# Верх хотбара на границе трети — щель над ним вне нижней трети.
		# Тогда отсчёт идёт в карман сбоку полосы, не над ней.
		var hb_top: float = (L["hotbar"] as Rect2).position.y
		if hb_top - 2.0 > band + 18.0:
			ceiling = maxf(ceiling, hb_top - 2.0)
	# Плашка команды на телефоне скрыта: team_plate_rect — якорь кнопок меню
	# (TouchControls._layout). Сдвинуть её в нижнюю треть — сдвинуть I/J/паузу.
	var room: float = ceiling - band
	var y: float = band
	# Отсчёт до цели (#310): иначе карточка занимает всю ширину ряда, и резерв
	# справа уже некуда деть. Секунды не должны ждать, пока цель сядет.
	if night_countdown >= 0:
		var hotbar: Rect2 = L.get("hotbar", Rect2())
		var early: Rect2 = _place_touch_countdown(w, h * TOUCH_BAND, ceiling, tb.values(), hotbar)
		# В тесном портрете без кармана сбоку отсчёт поднимается в ряд цели.
		if not early.has_area() and band < h * TOUCH_BAND:
			early = _place_touch_countdown(w, band, ceiling, tb.values(), hotbar)
		if early.has_area():
			L["countdown"] = early
			taken.append(early)
	# Цель всегда на экране, пока есть текст: полоса 22–24 px над плашкой
	# (если она есть) иначе над хотбаром, зазор HINT_GAP_TOUCH, внутри нижней
	# трети. Не влезла по ширине — режем поля и иконку, не текст. Захват
	# сдвигает полосу по X, не стирает её.
	if player and card_text != "":
		var card_r: Rect2 = _place_touch_card(L, band, hint_top)
		if card_r.has_area():
			if L.has("countdown") and card_r.intersects(L["countdown"]):
				var cd0: Rect2 = L["countdown"]
				if card_r.end.x > cd0.position.x and card_r.position.x < cd0.position.x:
					card_r.size.x = cd0.position.x - 4.0 - card_r.position.x
			if card_r.size.x >= 48.0:
				L["card_line"] = true
				L["card"] = card_r
				_fit_card_title(L, card_r.size.x)
				_lay_guide_buttons(L, card_r)
				taken.append(card_r)
			if card_r.position.y <= band + 0.5:
				y = card_r.end.y + 4.0
				room = ceiling - y
	# Карта после карточки: карточка важнее, карта берёт оставшийся карман.
	# Карта — ужатая 96×28, в нижней трети, не на кнопках. Сначала правый край,
	# не влезла — карман над рядом боя (кнопки не двигаем). 186×52 сюда не лезет.
	var map_r: Rect2 = Rect2() if L.has("map") else _touch_map_rect(tb, band, h, [L.get("hint", Rect2()), L.get("hotbar", Rect2()), L.get("card", Rect2())])
	if map_r.has_area():
		L["map"] = map_r
		taken.append(map_r)
	# Ландшафт: полоса HP 4 px сразу под хотбаром. Ниже края — скрыта.
	if not portrait and player and L.has("hotbar") and not L.has("hp"):
		var hb: Rect2 = L["hotbar"]
		var strip: Rect2 = Rect2(hb.position.x, hb.end.y, hb.size.x, 4.0)
		if strip.end.y <= h + 0.5 and strip.position.y + 0.5 >= band and not _hits(strip, taken):
			L["hp"] = strip
			taken.append(strip)
	# Здоровье и импульс — узкие полосы слева, под карточкой или вместо неё.
	if not L.has("hp") and player and room + 0.5 >= HP_H + 4.0 + EMP_H:
		var hp: Rect2 = Rect2(PAD, y, HP_W_TOUCH, HP_H)
		var emp: Rect2 = Rect2(PAD, y + HP_H + 4.0, HP_W_TOUCH, EMP_H)
		if emp.end.y <= ceiling + 0.5 and not _hits(hp, taken) and not _hits(emp, taken):
			L["hp"] = hp
			L["emp"] = emp
			taken.append(hp)
			taken.append(emp)
			y = emp.end.y + 4.0
			room = ceiling - y
	# Строка этапа — под здоровьем, если осталась высота строки.
	var rows: Array = _status_rows()
	L["rows"] = []
	if not rows.is_empty() and room + 0.5 >= ROW_H:
		var s_bottom: float = _status_place(rows, y, ceiling, taken)
		if not rows.is_empty():
			var sw: float = 0.0
			for r in rows:
				sw = maxf(sw, float(r["w"]))
			var sr: Rect2 = Rect2(PAD, y, sw + 20.0, s_bottom - y)
			if sr.position.y + 0.5 >= band and not _hits(sr, taken):
				L["rows"] = rows
				L["status"] = sr
				taken.append(sr)
				y = sr.end.y + 4.0
				room = ceiling - y
	# Сутки — справа, над картой, если полоса 34 px влезает.
	var dw: float = maxf(_tw(day_label(), fs), STRIP_W)
	if room + 0.5 >= 34.0 and not L.has("day"):
		var dx: float = w - PAD - dw
		if L.has("map"):
			dx = minf(dx, (L["map"] as Rect2).position.x - 8.0 - dw)
		var dr: Rect2 = Rect2(maxf(PAD, dx), y, dw, 34.0)
		if dr.end.x <= w - PAD + 0.5 and dr.end.y <= ceiling + 0.5 and not _hits(dr, taken):
			# Полоса суток в ряду карточки. Если её низ задевает ряд плашки,
			# заметке между ними не остаётся строки — сажаем полосу в ряд карточки.
			if L.has("card") and dr.end.y + 4.0 > (L["card"] as Rect2).end.y + 4.0:
				dr.position.y = (L["card"] as Rect2).position.y
				dr.size.y = (L["card"] as Rect2).size.y
			if dr.end.y <= ceiling + 0.5 and not _hits(dr, taken):
				L["day"] = dr
				taken.append(dr)
				y = maxf(y, dr.end.y + 4.0)
	if night_countdown >= 0 and not L.has("countdown"):
		# Закреплён (#310). Сначала щель над карточкой. На 250 % портрета ряда
		# над ней нет — тогда справа в её ряду, куда остался cd_reserve.
		# Плашку в блокеры не кладём: она на всю ширину хотбара.
		var cd_block: Array = []
		for id in ["map", "hp", "emp", "day", "status"]:
			if L.has(id):
				cd_block.append(L[id])
		cd_block.append_array(tb.values())
		var cd: Rect2 = Rect2()
		if L.has("card"):
			cd = _place_touch_countdown(w, band, (L["card"] as Rect2).position.y - 2.0, cd_block, L.get("hotbar", Rect2()))
			if not cd.has_area():
				cd = _countdown_beside_card(L["card"], cd_block)
		if not cd.has_area():
			if L.has("card"):
				cd_block.append(L["card"])
			cd = _place_touch_countdown(w, band, ceiling, cd_block, L.get("hotbar", Rect2()))
		if cd.has_area():
			L["countdown"] = cd
			taken.append(cd)
	# Уведомления — над плашкой, в свободной полосе нижней трети. Не влезли — скрыты.
	# Плашка ставится после этого вызова. Без резерва строка уведомления садится
	# в её ряд (150 %, холст 1280×2844) и пересекает «hint».
	# Резерв — только строка плашки, не вся полоса до хотбара: на 512 над
	# карточкой есть 49 px, и заметка должна сесть туда, не закрывая плашку.
	var hint_gap: float = HINT_GAP_LAND if not portrait else HINT_GAP_TOUCH
	var hint_row: float = HINT_H_LAND if not portrait else ROW_H
	if _plate_text() != "" and L.has("hotbar") and not L.has("hint"):
		var hb_top: float = (L["hotbar"] as Rect2).position.y
		var ry: float = hb_top - hint_gap - hint_row
		if L.has("card"):
			var card_end: float = (L["card"] as Rect2).end.y
			if card_end + hint_gap + 0.5 > ry:
				ry = card_end + hint_gap
		var reserved: Rect2 = Rect2(PAD, ry, w - 2.0 * PAD, hint_row)
		if reserved.position.y + 0.5 >= band and reserved.end.y <= hb_top - 4.0 + 0.5:
			taken.append(reserved)
			# ceiling выше посчитан от старого верха плашки (зазор 10 над хотбаром).
			# На 512 карточка поднята, и этот потолок ниже ряда плашки: заметке
			# остаётся 0 px. Потолок — верх зарезервированной строки.
			# Потолок — верх строки плашки, не низ карточки. Иначе зазор 4
			# съедает карман, и строке заметки (24) остаётся 6 px.
			ceiling = reserved.position.y
	_place_touch_notes(L, tb, taken, band, ceiling)


## Телефон: верхняя полоса. Слева — здоровье, рядом усталость, под ними импульс и
## оповещения (до TOP_NOTES_MAX строк, по левому краю); справа — миникарта и под ней
## сутки. Всё — над TOUCH_TOP высоты, мимо кнопок и их захватов: центр с героем и
## нижняя треть с хотбаром и целью — как были.
func _place_touch_strip(L: Dictionary, tb: Dictionary) -> void:
	if player == null:
		return
	var w: float = size.x
	var limit: float = size.y * TOUCH_TOP
	var fs: int = UI.FONT["small"]
	var fb: int = UI.FONT["body"]
	var grabs: Array = _grab_circles()
	var taken: Array = tb.values()
	var free := func(r: Rect2) -> bool:
		return r.end.y <= limit + 0.5 and r.position.x >= -0.5 and r.end.x <= w + 0.5 \
				and not _hits(r, taken) and not _hits_grab(r, grabs)
	var y: float = PAD
	var left_bottom: float = y
	var hp: Rect2 = Rect2(PAD, y, HP_W_TOP, HP_H)
	var emp: Rect2 = Rect2(PAD, y + HP_H + 3.0, HP_W_TOP, EMP_H)
	if free.call(hp) and free.call(emp):
		L["hp"] = hp
		L["emp"] = emp
		taken.append(hp)
		taken.append(emp)
		left_bottom = emp.end.y
		# Пузырьки воздуха рисуются под импульсом — оставляем им ряд.
		left_bottom += 14.0
		if rest_shown():
			var rest: Rect2 = Rect2(hp.end.x + 4.0, y, REST_W_TOP, HP_H)
			if free.call(rest):
				L["rest"] = rest
				taken.append(rest)
		# Подарки рассвета — справа от импульса, под усталостью (#1267); не влезли — их
		# видно на странице подарка (меню).
		var gifts: Rect2 = _gift_rect(emp, 4.0)
		if gifts.has_area() and free.call(gifts):
			L["gifts"] = gifts
			taken.append(gifts)
	var map_r: Rect2 = Rect2(w - PAD - MAP_SIZE_TOP.x, y, MAP_SIZE_TOP.x, MAP_SIZE_TOP.y)
	if free.call(map_r):
		L["map"] = map_r
		taken.append(map_r)
		var dw: float = maxf(_tw(day_label(), fs), STRIP_W)
		var dr: Rect2 = Rect2(w - PAD - dw, map_r.end.y + 2.0, dw, DAY_H)   # низ — touch_strip_bottom()
		if not free.call(dr):
			dr = Rect2(map_r.position.x - 8.0 - dw, y, dw, DAY_H)
		if free.call(dr):
			L["day"] = dr
			taken.append(dr)
	# Оповещения — под здоровьем, по левому краю, свежее снизу.
	if notes.is_empty():
		return
	# Свежее оповещение важно прочитать целиком. Влезает в две строки основным кеглем — так
	# и рисуем. Не влезает — берём мелкий (FONT.small: на телефоне при 250 % это 3,2 мм),
	# блок шире и до трёх строк. Раньше длинная подсказка обрывалась «…» на середине.
	# «Свежее» — то, что сейчас развёрнуто (_note_featured): в пачке из нескольких длинных
	# оповещений они разворачиваются по очереди, старшее первым.
	var newest: Dictionary = notes[_note_featured()]
	var newest_pad: float = 22.0 if int(newest.get("icon", 0)) > 0 else 0.0
	var max_w: float = minf(w * 0.42, 320.0)
	var nf: int = fb
	var row: float = ROW_H
	var own_max: int = 2
	if _wrap_text(String(newest["text"]), fb, max_w - newest_pad, own_max + 1).size() > own_max:
		nf = fs
		row = NOTE_ROW_SMALL
		own_max = 3
		max_w = minf(w * TOP_NOTE_WIDE, TOP_NOTE_WIDE_MAX)
	var cnt: int = mini(notes.size() + own_max - 1, TOP_NOTES_MAX + own_max - 1)
	while cnt > 0:
		var nr0: Rect2 = Rect2(PAD, left_bottom + 4.0, max_w, float(cnt) * row)
		if free.call(nr0):
			break
		cnt -= 1
	if cnt <= 0:
		return
	# Строки снизу вверх: одно оповещение — целиком (до own_max строк), остальные — по
	# строке. src — номер оповещения у строки (цвет, иконка, затухание).
	var feed: Dictionary = _note_lines(nf, max_w, cnt, own_max)
	var lines: Array = feed["lines"]
	var nw: float = float(feed["wp"])
	L["notes"] = Rect2(PAD, left_bottom + 4.0, nw, float(lines.size()) * row)
	L["note_lines"] = lines
	L["note_src"] = feed["src"]
	L["notes_left"] = true
	L["note_font"] = nf
	L["note_row"] = row


## Справа от карточки, в её ряду. Выше и ниже ряда на 250 % портрета щели нет.
func _countdown_beside_card(card: Rect2, taken: Array) -> Rect2:
	var fb: int = UI.FONT["small"]
	var need: float = _tw(_countdown_label(), fb) + 8.0
	var x0: float = card.end.x + 4.0
	if x0 + need > size.x - PAD + 0.5:
		x0 = size.x - PAD - need
	if x0 < card.end.x + 2.0:
		return Rect2()
	var cr: Rect2 = Rect2(x0, card.position.y, need, card.size.y)
	if cr.end.x > size.x + 0.5 or _hits(cr, taken):
		return Rect2()
	if _hits_grab(cr, _grab_circles()):
		var shrunk: Rect2 = _shrink_off_grabs(cr, _grab_circles())
		if shrunk.size.x + 0.5 < need or shrunk.size.y + 0.5 < card.size.y:
			return Rect2()
		cr = shrunk
	_countdown_font = fb
	return cr


## Отсчёт до ночи в нижней трети, всегда, пока сумерки. Ширина по кеглю body —
## им же строка и рисуется. Сначала центр у границы трети, не влез — любая щель
## между захватами. Пустой только если щели нет вовсе.
func _place_touch_countdown(w: float, band: float, ceiling: float, taken: Array, hotbar: Rect2 = Rect2()) -> Rect2:
	var fb: int = UI.FONT["body"]
	# Плашка рисует строку по центру на всю ширину прямоугольника. Поля 8 px
	# хватает обводке. Кегль body. На 288 лог. px (портрет 250 %) body не
	# влезает рядом с целью — тогда small, не прячем секунды.
	var need: float = _tw(_countdown_label(), fb) + 8.0
	var wide: Rect2 = _countdown_slot(w, band, ceiling, taken, need, hotbar)
	if wide.has_area():
		_countdown_font = fb
		return wide
	fb = UI.FONT["small"]
	need = _tw(_countdown_label(), fb) + 8.0
	_countdown_font = fb
	return _countdown_slot(w, band, ceiling, taken, need, hotbar)


func _countdown_slot(w: float, band: float, ceiling: float, taken: Array, need: float, hotbar: Rect2 = Rect2()) -> Rect2:
	# 26 px — запас над body 18. На 250 % между границей трети и плашкой
	# остаётся ~24 px: строка всё ещё читается, полосу не прячем.
	var hgt: float = 22.0
	var top: float = minf(ceiling, size.y)
	if top - band + 0.5 < hgt:
		hgt = maxf(18.0, top - band)
	var grabs: Array = _grab_circles()
	var y0: float = band
	var x0: float = clampf((w - need) * 0.5, PAD, maxf(PAD, w - PAD - need))
	var centered: Rect2 = Rect2(x0, y0, need, hgt)
	if not _hits(centered, taken) and not _hits_grab(centered, grabs) and centered.end.y <= top + 0.5:
		return centered
	var y: float = top - hgt
	while y + 0.5 >= band:
		var gap: Rect2 = _grab_gap_slot(grabs, y, y + hgt, need, hgt)
		if gap.has_area():
			var cr: Rect2 = Rect2(gap.position.x, y, need, hgt)
			if not _hits(cr, taken) and cr.end.y <= top + 0.5 and cr.position.y + 0.5 >= band:
				return cr
		y -= 2.0
	# Два ряда по 78 на 720×1280 садятся на границу трети: щели над ними
	# в нижней трети нет. Полоса узкая — карман слева или справа, на высоте
	# рядов, не на захвате и не на ячейках.
	return _countdown_beside_hotbar(band, need, hgt, taken, grabs, hotbar)





## Карман сбоку двухрядного хотбара, внутри нижней трети. Пустой — кармана нет.
func _countdown_beside_hotbar(band: float, need: float, hgt: float, taken: Array, grabs: Array, hotbar: Rect2) -> Rect2:
	if _portrait_cols <= 0 or not hotbar.has_area():
		return Rect2()
	var hb: Rect2 = hotbar
	var y: float = hb.position.y
	if y + 0.5 < band:
		y = band
	if y + hgt > hb.end.y + 0.5 or y + hgt > size.y + 0.5:
		return Rect2()
	var spots: Array = [
		Rect2(PAD, y, hb.position.x - PAD - 4.0, hgt),
		Rect2(hb.end.x + 4.0, y, size.x - PAD - (hb.end.x + 4.0), hgt),
	]
	for spot in spots:
		var pocket: Rect2 = spot
		if pocket.size.x + 0.5 < need:
			continue
		var cr: Rect2 = Rect2(pocket.position.x, pocket.position.y, need, hgt)
		if pocket.position.x > hb.end.x:
			cr.position.x = pocket.end.x - need
		if cr.position.y + 0.5 < band or cr.end.y > size.y + 0.5:
			continue
		if _hits(cr, taken) or _hits_grab(cr, grabs) or cr.intersects(hb):
			continue
		return cr
	return Rect2()


## Блок, чей прямоугольник пересекает захват кнопки, не рисуем: тап ушёл бы в кнопку.
func _drop_grab_hits(L: Dictionary) -> void:
	var grabs: Array = _grab_circles()
	if grabs.is_empty():
		return
	var drop: Array = []
	# Отсчёт закреплён: _place_touch_countdown уже увёл его от захватов.
	for id in ["hint", "map", "hp", "emp", "day", "status", "notes"]:
		if L.has(id) and _hits_grab(L[id], grabs):
			drop.append(id)
	# Полосу цели не стираем: _place_touch_card уже сдвинула её по X.
	# Хотбар уже сужен до захватов выше. Здесь его не прячем: без него нет
	# нижней полосы, и тест «хотбар у нижнего края» падает.
	for id in drop:
		L.erase(id)
	if "status" in drop:
		L["rows"] = []


## Сузить прямоугольник по X, пока он не выйдет из кругов захвата. Высоту не трогаем.
func _shrink_off_grabs(r: Rect2, grabs: Array) -> Rect2:
	var lo: float = r.position.x
	var hi: float = r.end.x
	for g in grabs:
		var c: Vector2 = g["c"]
		var rad: float = float(g["r"])
		var dy: float = 0.0
		if c.y < r.position.y:
			dy = r.position.y - c.y
		elif c.y > r.end.y:
			dy = c.y - r.end.y
		if dy >= rad:
			continue
		var dx: float = sqrt(rad * rad - dy * dy)
		if c.x < (lo + hi) * 0.5:
			lo = maxf(lo, c.x + dx)
		else:
			hi = minf(hi, c.x - dx)
	if hi - lo < 48.0:
		return Rect2()
	return Rect2(lo, r.position.y, hi - lo, r.size.y)


func _hits(r: Rect2, taken: Array) -> bool:
	for b in taken:
		if (b as Rect2).intersects(r):
			return true
	return false


## Уведомления телефона: одна-две строки над плашкой, не на кнопках и не выше нижней трети.
func _place_touch_notes(L: Dictionary, tb: Dictionary, taken: Array, band: float, ceiling: float) -> void:
	if notes.is_empty() or L.has("notes"):
		return
	var w: float = size.x
	var fb: int = UI.FONT["body"]
	var top: float = band
	for b in taken:
		var br: Rect2 = b
		# Ряд плашки зарезервирован и лежит в taken. Кнопка, которая только
		# задевает его (захват у границы), не должна вытолкнуть заметку ниже
		# потолка: иначе строке остаётся отрицательная высота и она пропадает.
		if br.position.y + 0.5 >= ceiling - ROW_H:
			continue
		if br.end.y > top and br.position.y < ceiling:
			top = maxf(top, br.end.y + 4.0)
	var n_bottom: float = ceiling
	var left: float = PAD
	var right: float = w - PAD
	for id in tb:
		var br2: Rect2 = tb[id]
		if br2.end.y > top and br2.position.y < n_bottom:
			if br2.position.x < w * 0.5:
				left = maxf(left, br2.end.x + PAD)
			else:
				right = minf(right, br2.position.x - PAD)
	if right - left < 120.0 or n_bottom - top < ROW_H:
		return
	var fit: int = int(floorf((n_bottom - top) / ROW_H))
	var cnt: int = clampi(mini(notes.size(), fit), 0, notes.size())
	var nw: float = 0.0
	var lines: Array = []
	for i in cnt:
		var nt: Dictionary = notes[notes.size() - 1 - i]
		var pad: float = 22.0 if int(nt.get("icon", 0)) > 0 else 0.0
		var txt: String = _fit_text(String(nt["text"]), fb, minf(right - left, 620.0) - pad)
		lines.append(txt)
		nw = maxf(nw, _tw(txt, fb))
	if cnt > 0:
		var nr: Rect2 = Rect2(right - nw, n_bottom - float(cnt) * ROW_H, nw, float(cnt) * ROW_H)
		if nr.position.y + 0.5 >= band and not _hits(nr, taken):
			L["notes"] = nr
			L["note_lines"] = lines




## Строки под карточкой: {text, kind, prio, color, w}. prio — порядок отбрасывания при
## нехватке места (больше — раньше). На экране — только подсказка этапа (в главе)
## и шаг обучения. Трекер, мощность и список задач карточка не дублирует (#160).
func _status_rows() -> Array:
	var rows: Array = []
	if tutorial_text != "" and Game.in_mission():
		rows.append({"text": tutorial_text, "kind": "tutorial", "prio": 1,
				"color": C_HAZARD.lerp(C_LINE, 0.35), "full": tutorial_text,
				"wide": UI.touch_on})
	return rows


## Ширина полосы нагрузки в строке мощности (с зазором), px.
const STATUS_BAR_W: float = 128.0


## Расставить строки от y0 вниз. Строка обрезается «…» до свободной ширины между левым краем
## и ближайшим блоком справа на её высоте (blockers: миникарта, плашка команды, тач-кнопки);
## места нет — строка отбрасывается. Не влезает до limit — отбрасываются самые «дальние»
## по prio. Возвращает низ блока.
func _status_place(rows: Array, y0: float, limit: float, blockers: Array) -> float:
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var y: float = y0
	while true:
		y = y0
		var kept: Array = []
		for r in rows:
			var bar: float = STATUS_BAR_W if r["kind"] == "power" else 0.0
			var avail: float = size.x - 2.0 * PAD - 20.0
			# Обучение на телефоне — на всю ширину под карточкой: карта кончается выше.
			var wide: bool = bool(r.get("wide", false))
			for b in blockers:
				if wide:
					continue
				var br: Rect2 = b
				if br.position.x > PAD + 40.0 and br.position.y < y + ROW_H and br.end.y > y:
					avail = minf(avail, br.position.x - 2.0 * PAD - 20.0)
			if avail - bar < 96.0:
				continue   # справа кнопка вплотную: строка не поместится
			# Длинная подсказка обучения на телефоне: если в body не влезает, берём small —
			# текст этапа обязан читаться целиком, а не обрываться «…».
			var fsize: int = fb
			var fit: String = _fit_text(String(r["full"]), fsize, avail - bar)
			if fit.ends_with("…"):
				if wide:
					fsize = fs
					fit = _fit_text(String(r["full"]), fsize, avail - bar)
				# На телефоне «…» нет: не влезла целиком — строка скрыта, не обрезана.
				if UI.touch_on and fit.ends_with("…"):
					continue
			r["text"] = fit
			r["font"] = fsize
			r["w"] = _tw(fit, fsize) + bar
			r["y"] = y
			y += ROW_H
			kept.append(r)
		rows.assign(kept)
		if rows.is_empty() or y <= limit:
			break
		var worst: int = 0
		for i in rows.size():
			if int(rows[i]["prio"]) >= int(rows[worst]["prio"]):
				worst = i
		rows.remove_at(worst)
	return y


# ------------------------------------------------------------ ОСНОВНОЙ СЛОЙ

func _draw() -> void:
	var t0: int = Time.get_ticks_usec()
	stat_redraws += 1
	_ensure_layout()
	var w: float = size.x
	var h: float = size.y
	var font: Font = ThemeDB.fallback_font
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]

	if damage_flash > 0.0:
		draw_rect(Rect2(0, 0, w, h), Color(C_DANGER, damage_flash * 0.25))
	_draw_sleep_overlay(font, w, h)

	# ---- Здоровье ------------------------------------------------------------
	if player:
		if _lay.has("hp"):
			var hp_rect: Rect2 = _lay["hp"]
			draw_rect(hp_rect, C_PLATE)
			var frac: float = clampf(player.hp / player.max_hp(), 0.0, 1.0)
			# Здоровье — цвет скафандра; мало здоровья — цвет угрозы.
			var hp_col: Color = C_HP if frac > 0.35 else C_DANGER
			var hp_fill: Rect2 = Rect2(hp_rect.position + Vector2(2, 2), Vector2((hp_rect.size.x - 4) * frac, hp_rect.size.y - 4))
			draw_rect(hp_fill, hp_col)
			draw_rect(Rect2(hp_fill.position, Vector2(hp_fill.size.x, 2)), hp_col.lightened(0.3))
			draw_rect(hp_rect, Color(C_LINE, 0.35), false, 1.0)
			if hp_rect.size.y >= 16.0:
				_text_outlined(font, hp_rect.position + Vector2(8, 19), "%d" % int(player.hp), fb, Color(C_LINE, 0.95))

		# Индикатор заряда импульса: подпись — на самой полосе.
		if _lay.has("emp"):
			var emp_rect: Rect2 = _lay["emp"]
			draw_rect(emp_rect, C_PLATE)
			var ef: float = 1.0 - player.emp_cd / player.emp_max
			draw_rect(Rect2(emp_rect.position + Vector2(1, 1), Vector2((emp_rect.size.x - 2) * ef, emp_rect.size.y - 2)),
					Color(C_BIO, 0.55))
			_text_outlined(font, emp_rect.position + Vector2(6, 13), tr("ИМПУЛЬС [Q]") if not UI.touch_on else tr("ИМПУЛЬС"), fs, Color(C_LINE, 0.95))
			# Воздух под водой: ряд пузырьков (есть — светлые, кончились — пустые кружки).
			# Пузырьков всегда десять: с подарком «Рыбий хвост» каждый — на вдвое больше воздуха.
			if player.air < player.max_air() - 0.01:
				var bub: int = int(ceil(player.air * Player.MAX_AIR / player.max_air()))
				for k in int(Player.MAX_AIR):
					var bc: Vector2 = emp_rect.position + Vector2(8.0 + float(k) * 14.0, emp_rect.size.y + 10.0)
					draw_circle(bc, 5.0, Color(C_PLATE, 0.85))
					if k < bub:
						draw_circle(bc, 4.0, Color(0.62, 0.86, 1.0))
						draw_rect(Rect2(bc + Vector2(-2.0, -2.0), Vector2(2.0, 2.0)), Color.WHITE)
					else:
						draw_arc(bc, 4.0, 0.0, TAU, 12, Color(0.62, 0.86, 1.0, 0.5), 1.0)

		if _lay.has("rest"):
			_draw_rest(_lay["rest"], font, fs)

		# Карточка «Сейчас» и одна строка подсказки (#160)
		_draw_card(font)
		_draw_status_block(font)

	# ---- Время суток ---------------------------------------------------------
	# Полоса суток с квадратной меткой (ADR-003): днём метка жёлтая, ночью —
	# цвет угрозы. Метку ставим по квантованному времени — ровно тому, что в
	# ключе перерисовки. night — на уровне функции: скобки в конце _draw
	# читают ту же переменную и когда блока суток в раскладке нет.
	# В мастерской (ADR-011) ночь — просто темнота: ни цвета угрозы, ни скобок по краям.
	var night: bool = Game.is_night() and not Game.creative
	var dl: float = Game.daylight()
	if _lay.has("day"):
		var day: Rect2 = _lay["day"]
		# На ПК day.y = 6: полоса на 30, метка на 26, текст на 21 — те же пиксели.
		var strip: Rect2 = Rect2(day.end.x - STRIP_W, day.position.y + 24.0, STRIP_W, 4)
		draw_rect(strip.grow(1.0), C_PLATE)
		draw_rect(strip, C_PLATE_HI)
		var tq: float = float(int(Game.time_of_day * float(CLOCK_STEPS))) / float(CLOCK_STEPS)
		var mx: float = roundf(strip.position.x + tq * strip.size.x)
		var sun: Color = C_DANGER if night else C_PLATE_HI.lerp(C_HAZARD, 0.35 + 0.65 * dl)
		draw_rect(Rect2(mx - 4, day.position.y + 20.0, 8, 12), C_PLATE)
		draw_rect(Rect2(mx - 3, day.position.y + 21.0, 6, 10), sun)
		_text_outlined(font, Vector2(day.end.x - _tw(day_label(), fs), day.position.y + 15.0), day_label(), fs,
				C_DANGER.lerp(C_LINE, 0.35) if night else C_LINE)

	# ---- Отсчёт до ночи (сумерки, § 4.1) -----------------------------------
	if _lay.has("countdown"):
		var cr: Rect2 = _lay["countdown"]
		draw_rect(cr, C_PLATE)
		draw_rect(cr, Color(C_DANGER, 0.7), false, 1.0)
		# Последние 5 с — ярче, мигает раз в секунду (ключ — целые секунды).
		var hot: bool = night_countdown <= 5 and night_countdown % 2 == 1
		var cd_fs: int = _countdown_font if UI.touch_on else fb
		var cd_y: float = cr.position.y + minf(float(cd_fs) + 1.0, cr.size.y - 2.0)
		draw_string(font, Vector2(cr.position.x, cd_y), _countdown_label(),
				HORIZONTAL_ALIGNMENT_CENTER, cr.size.x, cd_fs,
				C_DANGER.lerp(C_LINE, 0.6) if hot else C_DANGER.lerp(C_LINE, 0.25))

	# ---- Команда в сети: товарищи и перекличка (MP-J) ---------------------
	_draw_team(font, w)

	# ---- Уведомления --------------------------------------------------------
	if _lay.has("notes"):
		var nr: Rect2 = _lay["notes"]
		var lines: Array = _lay["note_lines"]
		# Телефон, длинное оповещение: мелкий кегль и свой шаг строк (_place_touch_strip).
		var nf: int = int(_lay.get("note_font", fb))
		var row: float = float(_lay.get("note_row", ROW_H))
		var y: float = nr.end.y - (6.0 if row >= ROW_H else 4.0)
		var src: Array = _lay.get("note_src", [])
		for i in lines.size():
			var ni: int = int(src[i]) if i < src.size() else notes.size() - 1 - i
			if ni < 0 or ni >= notes.size():
				continue
			var n: Dictionary = notes[ni]
			var a: float = clampf(float(n["ttl"]) / 1.5, 0.0, 1.0)
			var tw: float = _tw(String(lines[i]), nf)
			var icon_id: int = int(n.get("icon", 0))
			var pad: float = 22.0 if icon_id > 0 else 0.0
			# Телефон, верхняя полоса: по левому краю (иконка, потом текст).
			var tx: float = nr.position.x + pad if bool(_lay.get("notes_left", false)) else nr.end.x - tw
			# У оповещения в две строки иконка одна — у верхней (строки идут снизу вверх).
			var top_line: bool = i + 1 >= lines.size() or i + 1 >= src.size() or int(src[i + 1]) != ni
			if icon_id > 0 and top_line:
				var tex: ImageTexture = DB.item_texture(icon_id)
				if tex:
					draw_texture_rect(tex, Rect2(tx - 20.0, y - 14.0, 16.0, 16.0), false,
							Color(1, 1, 1, a))
			_text_outlined(font, Vector2(tx, y), String(lines[i]), nf,
					Color(n["color"].r, n["color"].g, n["color"].b, a))
			y -= row

	# ---- «Новый цвет!» --------------------------------------------------------
	if disc_t > 0.0 and disc_color > 0:
		_draw_discovery(font, w)

	# ---- Волна главы: «ВОЛНА 2 ИЗ 3» ------------------------------------------
	if _wave_banner_on():
		_draw_wave_banner(font, w)

	# ---- Хотбар --------------------------------------------------------------
	if player:
		_draw_hotbar(font)

	# ---- Подсказки -----------------------------------------------------------
	# Под открытым окном подсказка не нужна: край рюкзака резал её строку пополам.
	if _lay.has("hint") and not UI.blocking():
		var hr: Rect2 = _lay["hint"]
		var hf: int = int(_lay.get("hint_font", fb))
		var pick: bool = bool(_lay.get("hint_pick", false))
		draw_rect(hr, C_PLATE)
		var tx: float = 8.0
		if pick:
			# Телефон: плашка «Забрать» — кнопка, и выглядит как кнопка (отзыв: «непонятно,
			# как забрать сундук обратно»): рамка выбранной ячейки и значок «поднять».
			draw_rect(hr.grow(-2.0), Color(C_PLATE_HI, 0.6))
			draw_rect(hr, C_INTERACT, false, 2.0)
			var ic: Vector2 = Vector2(hr.position.x + 7.0, hr.position.y + floorf((hr.size.y - 8.0) * 0.5))
			draw_rect(Rect2(ic + Vector2(3.0, 0.0), Vector2(1.0, 1.0)), C_INTERACT)
			draw_rect(Rect2(ic + Vector2(2.0, 1.0), Vector2(3.0, 1.0)), C_INTERACT)
			draw_rect(Rect2(ic + Vector2(1.0, 2.0), Vector2(5.0, 1.0)), C_INTERACT)
			draw_rect(Rect2(ic + Vector2(2.0, 3.0), Vector2(3.0, 3.0)), C_INTERACT)
			draw_rect(Rect2(ic + Vector2(0.0, 7.0), Vector2(7.0, 1.0)), C_INTERACT)
			tx += PICK_ICON
		# ПК: базовая линия на 18, как раньше. Телефон — по ascent выбранного кегля.
		var hy: float = 18.0 if not UI.touch_on else 6.0 + font.get_ascent(hf)
		# Узкая плашка (16–18 на 432): базовая линия не должна вылезти из рамки.
		if UI.touch_on and hy > hr.size.y - 1.0:
			hy = maxf(font.get_ascent(hf), hr.size.y - 2.0)
		var label: String = String(_lay["hint_text"])
		var dot: int = label.find(" · ") if pick else -1
		if dot > 0:
			# Кнопка — слова «Забрать …»; хвост (что делает [E], что с постройкой) — светлым,
			# как обычный текст: видно, где кнопка, а где подсказка.
			var head: String = label.substr(0, dot)
			draw_string(font, hr.position + Vector2(tx, hy), head, HORIZONTAL_ALIGNMENT_LEFT, -1, hf, Color(C_INTERACT, 0.95))
			tx += font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, hf).x
			draw_string(font, hr.position + Vector2(tx, hy), label.substr(dot), HORIZONTAL_ALIGNMENT_LEFT, -1, hf,
					Color(C_LINE, 0.9))
		else:
			draw_string(font, hr.position + Vector2(tx, hy), label, HORIZONTAL_ALIGNMENT_LEFT, -1, hf, Color(C_INTERACT, 0.95))

	# ---- Подсказка управления (затухает) ------------------------------------
	# На телефоне три строки CONTROLS_TOUCH закрывали карточку и мир: ввод —
	# одна строка в нижней плашке (_intro_line). На ПК — клавиши картинками, под окнами,
	# паузой и баннером «Новый цвет!» не видна.
	if Game.game_time < CONTROLS_SEC and not UI.touch_on and not UI.blocking() and disc_t <= 0.0 and not quiet_card \
			and _controls_wanted() and not _yard_intro_on():
		_draw_controls(font, w, clampf((CONTROLS_SEC - Game.game_time) / 6.0, 0.0, 1.0))

	# ---- Ночь: уголки-скобки опасности по краям (ADR-003 § 3.2) ------------
	# Опасность кодируется не только цветом: скобки видны и при дальтонизме.
	if night:
		_draw_brackets(w, h)
	stat_us += Time.get_ticks_usec() - t0


## Идёт показ двора в начале новой игры (ViewZoom.intro): подсказка управления ждёт. Сначала
## — дом целиком, потом — кнопки: плашка в середине экрана закрывала бы крону Большого дерева.
func _yard_intro_on() -> bool:
	return player != null and player.view_zoom != null and player.view_zoom.intro_on()


## Нужна ли подсказка управления. В «Первом рейсе» — только в первой главе: дальше ребёнок
## клавиши уже знает, а плашка 22 секунды закрывала середину экрана в начале каждой главы.
func _controls_wanted() -> bool:
	return not (Game.first_flight() and int(Game.mission.chapter) > 1)


## Подсказка управления на ПК: два ряда «клавиш» с подписью. Под ними — плашка: на
## светлом небе текст без неё не читается. Телефон — одна строка в нижней плашке.
func _draw_controls(font: Font, w: float, ta: float) -> void:
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var cy: float = size.y * 0.27
	const CAP_H: float = 26.0
	const ROW_GAP: float = 36.0
	const ITEM_GAP: float = 22.0
	var widths: Array = []
	var block_w: float = 0.0
	var caps: Array = _shown_caps()
	for row in caps:
		var rw: float = 0.0
		for it in row:
			rw += _cap_w(String(it[0]), fs) + 8.0 + _tw(String(it[1]), fb) + ITEM_GAP
		rw -= ITEM_GAP
		widths.append(rw)
		block_w = maxf(block_w, rw)
	var top: float = cy - CAP_H + 2.0
	draw_rect(Rect2((w - block_w) * 0.5 - 14.0, top - 10.0, block_w + 28.0,
			ROW_GAP * float(caps.size()) + 10.0), Color(C_PLATE, C_PLATE.a * ta))
	for r in caps.size():
		var x: float = (w - float(widths[r])) * 0.5
		var y: float = top + float(r) * ROW_GAP
		for it in caps[r]:
			var cap: String = String(it[0])
			var cap_w: float = _cap_w(cap, fs)
			if cap.begins_with("@"):
				_draw_mouse_icon(Rect2(x, y - 1.0, cap_w, CAP_H + 2.0), cap.substr(1), ta)
			else:
				var cap_r: Rect2 = Rect2(x, y, cap_w, CAP_H)
				draw_rect(cap_r, Color(C_PLATE_HI, ta))
				draw_rect(Rect2(cap_r.position.x, cap_r.end.y - 3.0, cap_w, 3.0), Color(0, 0, 0, 0.35 * ta))
				draw_rect(cap_r, Color(C_HAZARD, 0.85 * ta), false, 1.5)
				draw_string(font, Vector2(x + 7.0, y + 18.0), cap, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
						Color(C_LINE, ta))
			x += cap_w + 8.0
			_text_outlined(font, Vector2(x, y + 19.0), String(it[1]), fb, Color(C_LINE, ta))
			x += _tw(String(it[1]), fb) + ITEM_GAP


## Плашка волны главы (Mission.announce, ADR-005 § 9.1): видна до banner_until.
func _wave_banner_on() -> bool:
	var m = Game.mission
	return m != null and is_instance_valid(m) and String(m.get("banner")) != "" \
			and float(m.get("banner_until")) > Game.game_time


## Стрелка к месту, откуда идёт волна: чуть дольше плашки.
func _wave_arrow_on() -> bool:
	var m = Game.mission
	if m == null or not is_instance_valid(m):
		return false
	var at = m.get("warn_at")
	return at is Vector2 and at != Vector2.INF and float(m.get("warn_until")) > Game.game_time


## «ВОЛНА 2 ИЗ 3» крупно по центру и строка пса под ней. Плашка — на треть экрана
## ниже «Новый цвет!», чтобы не наезжать на неё; на телефоне шрифт тот же.
func _draw_wave_banner(font: Font, w: float) -> void:
	var m = Game.mission
	var left: float = float(m.banner_until) - Game.game_time
	var a: float = clampf(minf(left / 0.4, (3.0 - left) / 0.15), 0.0, 1.0)
	var ft: int = int(round(float(UI.FONT["title"]) * 1.4))
	var fb: int = UI.FONT["body"]
	var title: String = tr(String(m.banner))
	var sub: String = _fit_text(tr(String(m.banner_sub)), fb, w - 2.0 * PAD - 24.0)
	var bw: float = minf(maxf(_tw(title, ft), _tw(sub, fb)) + 48.0, w - 2.0 * PAD)
	var y: float = size.y * 0.33
	var bh: float = float(ft) + float(fb) + 28.0
	var r: Rect2 = Rect2((w - bw) * 0.5, y - float(ft) - 6.0, bw, bh)
	var pulse: float = 0.75 + 0.25 * sin(Game.game_time * 10.0)
	draw_rect(r, Color(C_PLATE, 0.9 * a))
	draw_rect(r, Color(C_DANGER, pulse * a), false, 2.0)
	_text_outlined(font, Vector2((w - _tw(title, ft)) * 0.5, y), title, ft, Color(C_DANGER, a))
	if sub != "":
		_text_outlined(font, Vector2((w - _tw(sub, fb)) * 0.5, y + float(fb) + 10.0), sub, fb, Color(C_LINE, a))


## Стрелка волны на слое меток: за краем — у края экрана, в кадре — над местом выхода.
func _draw_wave_arrow() -> void:
	if _mark == null or not _wave_arrow_on() or player == null or player.camera == null:
		return
	var at: Vector2 = Game.mission.warn_at
	var sp: Vector2 = get_viewport().get_canvas_transform() * at
	var vis: Rect2 = get_viewport().get_visible_rect().grow(-24.0)
	var pulse: float = 1.0 + 0.25 * sin(Game.game_time * 10.0)
	var col: Color = C_DANGER
	if vis.has_point(sp):
		# В кадре: стрелка вниз над местом выхода.
		var tip: Vector2 = sp + Vector2(0.0, -14.0)
		_mark.draw_colored_polygon(PackedVector2Array([
			tip, tip + Vector2(-10.0, -14.0) * pulse, tip + Vector2(10.0, -14.0) * pulse]), col)
		return
	var mid: Vector2 = vis.get_center()
	var dir: Vector2 = (sp - mid).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	var edge: Vector2 = _raid_edge(mid, dir, vis)
	_mark.draw_colored_polygon(PackedVector2Array([
		edge + dir * 16.0 * pulse,
		edge + dir.rotated(2.4) * 13.0 * pulse,
		edge + dir.rotated(-2.4) * 13.0 * pulse,
	]), col)


## Раз в 0,5 с: какие цвета сейчас горят в лучах мира. Новый за всю игру — плашка,
## звук и кольцо у героя; запоминается в профиле. Одна плашка за раз.
func _update_discovery(delta: float) -> void:
	if disc_t > 0.0:
		disc_t = maxf(0.0, disc_t - delta)
	_disc_check -= delta
	if _disc_check > 0.0 or player == null or World.beams == null:
		return
	_disc_check = 0.5
	if disc_t > 0.5:
		return
	# «Первый рейс»: праздник цвета — только в главе про шесть дуг. В главе про почту
	# плашка «Маяк под красным жжёт теней» выскакивала посреди задачи с зеркалами, и цвет
	# считался найденным ещё до того, как он что-то значил.
	if Game.first_flight() and int(Game.mission.chapter) != 4:
		return
	# Мастерская профиль не трогает: «найденные цвета» копятся в нём — там их не открывают,
	# и плашка «Маяк под красным жжёт теней» схему не закрывает.
	if Game.creative:
		return
	var present: int = 0
	# Только сильные лучи: тонкий луч огонька маяк не кормит — «под красным жжёт» был бы враньём.
	var cells: Dictionary = World.beams.strong_cells
	for k in cells:
		var v: int = int(cells[k]) & 7
		if v > 0:
			present |= 1 << v
	var fresh: int = present & ~colors_seen
	if fresh == 0:
		return
	for c in DISC_ORDER:
		if fresh & (1 << c):
			show_discovery(c)
			return


## Показать плашку цвета c (маска Beams) и запомнить его найденным.
func show_discovery(c: int) -> void:
	colors_seen |= 1 << c
	Profile.write_colors_seen(colors_seen)
	disc_color = c
	disc_t = DISC_SEC
	Sfx.play("power", -6.0)
	if player != null and is_instance_valid(player):
		UI.flash_ring(player.global_position, Beams.COLOR[c])


## Сколько секунд висит уведомление: NOTE_TTL и ещё секунда на каждые NOTE_TTL_CHARS знаков
## сверх NOTE_TTL_FREE, но не дольше NOTE_TTL_MAX. Длинную подсказку (гондола, фонтан,
## усталость — до сотни знаков) ребёнок за пять секунд дочитать не успевает.
const NOTE_TTL: float = 5.0
const NOTE_TTL_FREE: int = 36
const NOTE_TTL_CHARS: float = 12.0
const NOTE_TTL_MAX: float = 10.0


static func note_ttl(text: String) -> float:
	return clampf(NOTE_TTL + float(text.length() - NOTE_TTL_FREE) / NOTE_TTL_CHARS, NOTE_TTL, NOTE_TTL_MAX)


# ------------------------------------------------- ЛЕНТА: ДЛИННЫЕ ОПОВЕЩЕНИЯ ПО ОЧЕРЕДИ
## Развёрнуто (целиком, в несколько строк) всегда одно оповещение, остальные — по строке.
## Раньше развёрнутым было самое свежее, и пачка из нескольких длинных строк — первая встреча
## с червём, первый расколдованный котик — обрывалась «…» на всех, кроме последней: слова
## «возьми в лапу яблоко…» и «поставь корзину — следующий котик останется» игрок не видел
## (плейтест, декабрь 2026). Теперь длинные оповещения разворачиваются по очереди, старшее
## первым, и пока длинное ждёт своей очереди, его время не идёт.

## Оповещение длиннее стольких знаков в одну строку не влезает — ему нужна своя очередь.
const NOTE_LONG: int = 56
## Сколько знаков в секунду читает ребёнок: столько времени длинное оповещение развёрнуто.
const NOTE_READ_CPS: float = 22.0
const NOTE_READ_MIN: float = 2.5
const NOTE_READ_MAX: float = 7.0
## Строк у развёрнутого оповещения на ПК (на телефоне — own_max в _place_touch_strip).
const NOTE_ROWS_FULL: int = 3
## Строк у каждого из остальных оповещений ленты: одна, хвост — «…».
const NOTE_ROWS_REST: int = 1


## Сколько секунд оповещению нужно побыть развёрнутым (0 — короткое, читается и строкой).
static func note_need(text: String) -> float:
	if text.length() <= NOTE_LONG:
		return 0.0
	return clampf(float(text.length()) / NOTE_READ_CPS, NOTE_READ_MIN, NOTE_READ_MAX)


## Номер оповещения, которое сейчас развёрнуто: самое старое длинное, которое ещё не успели
## прочитать, иначе самое свежее. −1 — лента пуста.
func _note_featured() -> int:
	for i in notes.size():
		if float(notes[i].get("need", 0.0)) > 0.0:
			return i
	return notes.size() - 1


## Строки ленты снизу вверх (свежие внизу): {"lines", "src" — номер оповещения у строки,
## "w" — ширина самой длинной строки, "wp" — она же с местом под иконку}. Развёрнутое
## оповещение получает до full_rows строк, остальные — по одной, свежие первыми, пока
## хватает rows строк.
func _note_lines(font_size: int, max_w: float, rows: int, full_rows: int) -> Dictionary:
	var out: Dictionary = {"lines": [], "src": [], "w": 0.0, "wp": 0.0}
	if notes.is_empty() or rows <= 0:
		return out
	var feat: int = _note_featured()
	var parts_of: Dictionary = {}
	var budget: int = rows
	var feat_pad: float = 22.0 if int(notes[feat].get("icon", 0)) > 0 else 0.0
	parts_of[feat] = _wrap_text(String(notes[feat]["text"]), font_size, max_w - feat_pad, mini(full_rows, budget))
	budget -= (parts_of[feat] as Array).size()
	var k: int = notes.size() - 1
	while budget > 0 and k >= 0:
		if k != feat:
			var pad: float = 22.0 if int(notes[k].get("icon", 0)) > 0 else 0.0
			parts_of[k] = _wrap_text(String(notes[k]["text"]), font_size, max_w - pad, NOTE_ROWS_REST)
			budget -= NOTE_ROWS_REST
		k -= 1
	for ni in range(notes.size() - 1, -1, -1):
		if not parts_of.has(ni):
			continue
		var parts: Array = (parts_of[ni] as Array).duplicate()
		parts.reverse()
		var icon_pad: float = 22.0 if int(notes[ni].get("icon", 0)) > 0 else 0.0
		for part in parts:
			(out["lines"] as Array).append(part)
			(out["src"] as Array).append(ni)
			var tw: float = _tw(String(part), font_size)
			out["w"] = maxf(float(out["w"]), tw)
			out["wp"] = maxf(float(out["wp"]), tw + icon_pad)
	return out


## Сколько цветов уже найдено (из семи).
func colors_found() -> int:
	var n: int = 0
	for c in range(1, 8):
		if colors_seen & (1 << c):
			n += 1
	return n


## Плашка «НОВЫЙ ЦВЕТ: …»: квадрат цвета, что он делает, «найдено N из 7».
func _draw_discovery(font: Font, w: float) -> void:
	var a: float = clampf(minf(disc_t, DISC_SEC - disc_t) / 0.3, 0.0, 1.0)
	var ft: int = UI.FONT["title"]
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var title: String = tr("НОВЫЙ ЦВЕТ: ") + Tr.upper(tr(String(Beams.NAME[disc_color])))
	var line: String = tr(String(DISC_TEXT.get(disc_color, "")))
	var count: String = tr("Цветов найдено: %d из 7") % colors_found()
	var tw: float = maxf(_tw(title, ft), maxf(_tw(line, fb), _tw(count, fs)))
	var bw: float = minf(tw + 80.0, w - 2.0 * PAD)
	var r: Rect2 = Rect2((w - bw) * 0.5, size.y * 0.2, bw, 92.0)
	var col: Color = Beams.COLOR[disc_color]
	draw_rect(r, Color(C_PLATE, 0.92 * a))
	draw_rect(r, Color(col, 0.9 * a), false, 2.0)
	var sw: Rect2 = Rect2(r.position + Vector2(14, 18), Vector2(40, 40))
	draw_rect(sw, Color(col, a))
	draw_rect(sw, Color(C_LINE, 0.8 * a), false, 1.0)
	# Знаки цвета (ColorMarks): в квадрате — бусина этого цвета вчетверо крупнее, та же, что
	# на луче. Здесь ребёнок и узнаёт, какой знак у цвета: имя цвета — рядом.
	if ColorMarks.enabled():
		ColorMarks.draw(self, sw.grow(-4.0), disc_color, Color(col, a))
	var tx: float = r.position.x + 68.0
	var maxw: float = r.size.x - 80.0
	_text_outlined(font, Vector2(tx, r.position.y + 32), _fit_text(title, ft, maxw), ft, Color(col.lightened(0.35), a))
	_text_outlined(font, Vector2(tx, r.position.y + 58), _fit_text(line, fb, maxw), fb, Color(C_LINE, a))
	_text_outlined(font, Vector2(tx, r.position.y + 80), _fit_text(count, fs, maxw), fs, Color(C_LINE, 0.75 * a))


## Ширина «клавиши» подсказки: текст с полями или картинка мыши.
func _cap_w(cap: String, fs: int) -> float:
	return 20.0 if cap.begins_with("@") else _tw(cap, fs) + 14.0


## Мышь квадратами (ADR-003: всё квадратное): корпус, две кнопки, нужная — жёлтая.
## which: "L" — левая кнопка, "R" — правая, "W" — колесо между ними.
func _draw_mouse_icon(r: Rect2, which: String, ta: float) -> void:
	draw_rect(r, Color(C_PLATE_HI, ta))
	draw_rect(r, Color(C_LINE, 0.9 * ta), false, 1.5)
	var half: float = floorf(r.size.x * 0.5)
	var btn_h: float = floorf(r.size.y * 0.42)
	if which != "W":
		var btn: Rect2 = Rect2(r.position + Vector2(0.0 if which == "L" else half, 0.0), Vector2(half, btn_h))
		draw_rect(btn.grow(-1.5), Color(C_HAZARD, ta))
	draw_line(Vector2(r.position.x + half, r.position.y), Vector2(r.position.x + half, r.position.y + btn_h),
			Color(C_LINE, 0.9 * ta), 1.5)
	draw_line(Vector2(r.position.x, r.position.y + btn_h), Vector2(r.end.x, r.position.y + btn_h),
			Color(C_LINE, 0.9 * ta), 1.5)
	if which == "W":
		# Колесо: жёлтый столбик поверх черты между кнопками.
		var wheel: Rect2 = Rect2(r.position.x + half - 3.0, r.position.y + 2.0, 6.0, btn_h - 3.0)
		draw_rect(wheel, Color(C_HAZARD, ta))
		draw_rect(wheel, Color(C_LINE, 0.9 * ta), false, 1.0)


func _card_width() -> float:
	var ft: int = _card_title_font()
	var fb: int = _card_sub_font()
	var tw: float = _tw(card_text, ft)
	if _voyage_card_active and not UI.touch_on:
		tw = maxf(tw, _tw(_voyage_caption(), fb))
	if _call_card_active and not UI.touch_on:
		tw = maxf(tw, _tw(_call_caption, fb))
	if card_need > 1:
		tw = maxf(tw, _tw("%d / %d" % [card_have, card_need], fb))
	if card_mix:
		tw = maxf(tw, 2.0 * MIX_STEP_MARKS + 28.0 if ColorMarks.enabled() else 92.0)
	if not UI.touch_on:
		return CARD_ICON + 16.0 + tw + 12.0
	return 8.0 + _card_icon() + 12.0 + tw + 12.0


func _voyage_caption() -> String:
	if card_need > 1:
		return "%s · %s" % [_voyage_progress(), tracker_title]
	return tracker_title


func _voyage_progress() -> String:
	return ("%s %d/%d" % [_voyage_counter, card_have, card_need]).strip_edges()


func _guide_card_action() -> String:
	return tr("Рецепт") if _card_recipe else tr("Показать")


## Заголовок и счётчик, вписанные в карточку: title → body → «…». На телефоне счётчик
## тоже подгоняется. Рисует _draw_card, читает тест. inner — ширина текста внутри рамки.
func _fit_card_title(L: Dictionary, cw: float) -> void:
	var pad: float = float(L.get("card_pad", CARD_LINE_PAD))
	var icon: float = float(L.get("card_icon_px", CARD_ICON_LINE))
	var inner: float = cw - pad - icon - pad - pad if L.get("card_line", false) else _card_inner(cw)
	var ft: int = _card_title_font()
	var title: String = card_text
	if L.get("card_line", false):
		# Кегль уже подобрал _place_touch_card под щель между захватами.
		var picked: int = int(L.get("card_font", UI.FONT["small"]))
		ft = picked if picked > 0 else UI.FONT["small"]
		title = _card_line_text()
		if _guide_owns_card():
			inner = maxf(1.0, inner - _guide_hide.get_combined_minimum_size().x)
			title = _fit_text(title, ft, inner)
	elif _fit_text(title, ft, inner).ends_with("…"):
		var smaller: int = UI.FONT["body"]
		if smaller < ft:
			ft = smaller
		title = _fit_text(title, ft, inner)
	else:
		title = _fit_text(title, ft, inner)
	L["card_title"] = title
	L["card_font"] = ft
	L["card_inner"] = inner
	if card_need > 1 and not L.get("card_line", false):
		var sf: int = _card_sub_font()
		L["card_counter"] = "%d / %d" % [card_have, card_need]
		L["card_sub_font"] = sf


## Ширина текста внутри карточки: слева поле и иконка, справа поле. На ПК зазор после
## иконки 8 (как раньше), на телефоне 12.
func _card_inner(cw: float) -> float:
	if UI.touch_on:
		return cw - 8.0 - _card_icon() - 12.0 - 12.0
	return cw - 8.0 - CARD_ICON - 8.0 - 12.0


## Карточка «Сейчас»: плашка 64 px, картинка 48×48, ≤ 6 слов, счётчик если need > 1.
func _draw_card(font: Font) -> void:
	if not _lay.has("card") or card_text == "":
		if _card_hit != null:
			_card_hit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hide_guide_hide()
		_place_guide_help_alone()
		return
	var r: Rect2 = _lay["card"]
	if _card_hit != null:
		_card_hit.mouse_filter = Control.MOUSE_FILTER_STOP
		_card_hit.position = r.position
		_card_hit.size = r.size
	_place_guide_buttons(r)
	draw_rect(r, C_PLATE)
	draw_rect(r, Color(C_LINE, 0.35), false, 1.0)
	var touch: bool = UI.touch_on
	var line: bool = bool(_lay.get("card_line", false))
	var isz: float = float(_lay.get("card_icon_px", CARD_ICON_LINE)) if line else _card_icon()
	var icon_pad: float = float(_lay.get("card_pad", CARD_LINE_PAD)) if line else 8.0
	var icon_r: Rect2
	var tx: float = r.position.x + icon_pad
	if isz > 0.5:
		if touch:
			var iy: float = r.position.y + (r.size.y - isz) * 0.5
			icon_r = Rect2(Vector2(r.position.x + icon_pad, iy), Vector2(isz, isz))
		else:
			icon_r = Rect2(r.position + Vector2(8.0, 8.0), Vector2(CARD_ICON, CARD_ICON))
		draw_rect(icon_r, C_PLATE_HI)
		if card_icon >= 0:
			var tex: ImageTexture = DB.item_texture(card_icon)
			if tex:
				draw_texture_rect(tex, icon_r.grow(-4.0), false)
		else:
			_draw_stage_glyph(icon_r, tracker_stage)
		tx = icon_r.end.x + (float(_lay.get("card_pad", CARD_LINE_PAD)) if line else (12.0 if touch else 8.0))
	var ft: int = int(_lay.get("card_font", _card_title_font()))
	var title: String = String(_lay.get("card_title", card_text))
	if line:
		var ascent: float = font.get_ascent(ft)
		var base: float = r.position.y + (r.size.y - float(ft)) * 0.5 + ascent
		# Этап, цель и счётчик — одна строка, одна базовая линия. «…» нет.
		_text_outlined(font, Vector2(tx, base), title, ft, C_LINE)
	else:
		# ПК: те же координаты, что были до телефона. Текст уже вписан, длинная цель не лезет на карту.
		_text_outlined(font, Vector2(tx, r.position.y + 8.0 + float(ft)), title, ft, C_LINE)
		if _guide_owns_card():
			_text_outlined(font, Vector2(tx, r.end.y - 5.0), _guide_card_action(), UI.FONT["small"], C_BIO)
		elif card_mix:
			_draw_mix_row(Vector2(tx, r.position.y + 8.0 + float(ft) + 6.0))
		elif _voyage_card_active or _call_card_active:
			var sf := _card_sub_font()
			_text_outlined(font, Vector2(tx, r.end.y - 5.0), _fit_text(_call_caption if _call_card_active
					else _voyage_caption(), sf, r.end.x - tx - 8.0), sf, C_BIO)
		elif card_need > 1:
			var sf2: int = int(_lay.get("card_sub_font", UI.FONT["body"]))
			var counter2: String = String(_lay.get("card_counter", "%d / %d" % [card_have, card_need]))
			_text_outlined(font, Vector2(tx, r.position.y + 8.0 + float(ft) + 4.0 + float(sf2)),
					counter2, sf2, C_BIO.lerp(C_LINE, 0.25))
		elif Game.first_flight():
			var fs := _card_sub_font()
			_text_outlined(font, Vector2(tx, r.end.y - 5.0), _fit_text(tr("«журнал» — путевой журнал") if UI.touch_on
					else tr("J — путевой журнал"), fs, r.end.x - tx - 8.0), fs, C_BIO)


## Три смеси на карточке: R+G, G+B, R+B. Квадраты, без букв и клавиш. Со знаками цвета
## (ColorMarks) — бусины 8×8: «− | +», «| ⁘ I», «− ⁘ H» — видно, что знак смеси — сумма знаков.
func _draw_mix_row(at: Vector2) -> void:
	var pairs: Array = [[Beams.R, Beams.G], [Beams.G, Beams.B], [Beams.R, Beams.B]]
	var marks: bool = ColorMarks.enabled()
	var side: float = float(ColorMarks.SIZE) if marks else 6.0
	var x: float = at.x
	for pair in pairs:
		var trio: Array = [int(pair[0]), int(pair[1]), int(pair[0]) | int(pair[1])]
		for k in 3:
			var cell: Rect2 = Rect2(x + float(k) * (side + 2.0), at.y, side, side)
			if marks:
				ColorMarks.draw(self, cell, int(trio[k]), Beams.COLOR[int(trio[k])])
			else:
				draw_rect(cell, Beams.COLOR[int(trio[k])])
		x += MIX_STEP_MARKS if marks else 30.0


## Шаг троек ряда смесей со знаками цвета: тройка бусин — 28 px, между тройками 8 px.
const MIX_STEP_MARKS: float = 36.0


## Пиктограмма этапа, когда у цели нет предмета: куб с дугами, молния — квадратами.
func _draw_stage_glyph(r: Rect2, stage: int) -> void:
	var c: Color = C_BIO.lerp(C_LINE, 0.2)
	var s: float = 6.0
	var o: Vector2 = r.position + (r.size - Vector2(s * 3.0, s * 3.0)) * 0.5
	if stage <= 1:
		# Антенна: мачта и перекладина.
		draw_rect(Rect2(o + Vector2(s, 0.0), Vector2(s, s * 3.0)), c)
		draw_rect(Rect2(o + Vector2(0.0, s), Vector2(s * 3.0, s)), c)
	elif stage == 2:
		# Жила: тёмный квадрат и яркая сердцевина.
		draw_rect(Rect2(o + Vector2(0.0, s), Vector2(s * 3.0, s)), c)
		draw_rect(Rect2(o + Vector2(s, 0.0), Vector2(s, s * 3.0)), c)
		draw_rect(Rect2(o + Vector2(s, s), Vector2(s, s)), C_LINE)
	elif stage == 3:
		# Луна: дуга из двух квадратов.
		draw_rect(Rect2(o + Vector2(s, 0.0), Vector2(s, s * 3.0)), c)
		draw_rect(Rect2(o + Vector2(s * 2.0, s), Vector2(s, s)), c)
	else:
		# Молния: три ступени.
		draw_rect(Rect2(o + Vector2(s, 0.0), Vector2(s * 2.0, s)), c)
		draw_rect(Rect2(o + Vector2(s, s), Vector2(s, s)), c)
		draw_rect(Rect2(o + Vector2(0.0, s * 2.0), Vector2(s * 2.0, s)), c)


## Стрелка-квадрат у края экрана и расстояние в клетках. Рамка на клетке цели —
## в мировом слое (_draw_card_frame): экранный прямоугольник отставал от камеры.
func _draw_card_arrow() -> void:
	card_arrow_dist = -1
	card_arrow_rect = Rect2()
	if card_at == Vector2.INF or player == null or card_mark_on or UI.blocking():
		return
	var inv_s: float = 1.0 / UI.ui_scale
	var xf: Transform2D = get_viewport().get_canvas_transform()
	var vis: Rect2 = get_viewport().get_visible_rect()
	var center: Vector2 = vis.get_center()
	var target: Vector2 = xf * card_at
	var dir: Vector2 = target - center
	if dir.length_squared() < 1.0:
		return
	dir = dir.normalized()
	var half: Vector2 = vis.size * 0.5 - Vector2(CARD_ARROW_PAD, CARD_ARROW_PAD) * UI.ui_scale
	var scale: float = INF
	if absf(dir.x) > 0.001:
		scale = minf(scale, half.x / absf(dir.x))
	if absf(dir.y) > 0.001:
		scale = minf(scale, half.y / absf(dir.y))
	var tip: Vector2 = (center + dir * scale) * inv_s
	var box: float = CARD_ARROW
	var dist: int = _card_distance()
	var label: String = "%d" % dist
	var fs: int = UI.FONT["body"]
	# Значок цели рядом с числом: «до брёвен 29 шагов», а не просто «29» в рамке.
	var tex: ImageTexture = DB.item_texture(card_icon) if card_icon >= 0 else null
	var num_w: float = maxf(box, _tw(label, fs) + 8.0)
	var bw: float = num_w + (CARD_ARROW_ICON + 6.0 if tex != null else 0.0)
	var br: Rect2 = Rect2(tip - Vector2(bw, box) * 0.5, Vector2(bw, box))
	br.position.x = clampf(br.position.x, PAD, maxf(PAD, size.x - PAD - bw))
	# Телефон: рамка не ложится на джойстик и кнопки — отодвигаем её от края к центру экрана.
	if UI.touch_on:
		var grabs: Array = _grab_circles()
		var step: int = 0
		while step < CARD_ARROW_NUDGES and _hits_grab(br.grow(4.0), grabs):
			br.position -= dir * 8.0
			step += 1
	_mark.draw_rect(br, C_PLATE)
	_mark.draw_rect(br, C_INTERACT, false, 2.0)
	# Носик стрелки — маленький квадрат со стороны цели.
	var nose: Vector2 = Vector2(dir.x * (bw * 0.5 + 1.5), dir.y * (box * 0.5 + 1.5))
	_mark.draw_rect(Rect2(br.get_center() + nose - Vector2(4, 4), Vector2(8, 8)), C_INTERACT)
	var tx: float = br.position.x
	if tex != null:
		_mark.draw_texture_rect(tex, Rect2(br.position.x + 5.0, br.position.y + (box - CARD_ARROW_ICON) * 0.5,
				CARD_ARROW_ICON, CARD_ARROW_ICON), false)
		tx += CARD_ARROW_ICON + 6.0
	_mark.draw_string(ThemeDB.fallback_font, Vector2(tx, br.position.y + 20.0), label,
			HORIZONTAL_ALIGNMENT_CENTER, num_w, fs, C_LINE)
	card_arrow_dist = dist
	card_arrow_rect = br


## Блок под карточкой: одна строка подсказки (что не влезло — уже отброшено).
func _draw_status_block(font: Font) -> void:
	var rows: Array = _lay["rows"]
	var fb: int = UI.FONT["body"]
	var x: float = PAD
	var bar_y0: float = -1.0
	var bar_y1: float = 0.0
	for r in rows:
		var y: float = float(r["y"])
		var kind: String = String(r["kind"])
		if kind == "title" or kind == "detail":
			if bar_y0 < 0.0:
				bar_y0 = y
			bar_y1 = y + ROW_H
		var tx: float = x + 10.0
		var fsize: int = int(r.get("font", fb))
		_text_on_plate(font, Vector2(tx, y + 19.0), String(r["text"]), fsize, r["color"])
	if bar_y0 >= 0.0:
		draw_rect(Rect2(x, bar_y0, 4, bar_y1 - bar_y0), C_BIO)


## Тёмная подложка строк блока под здоровьем: днём жёлтый и белый текст терялся на
## светлом небе. Прямоугольник по ширине строки (квадратно, ADR-003) и тёмный контур букв.
const C_TEXT_BACK: Color = Color("#221A20B8")   ## та же сливовая плашка, что C_PLATE, прозрачнее


func _text_on_plate(font: Font, pos: Vector2, text: String, fsize: int, col: Color) -> void:
	if text == "":
		return
	var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	draw_rect(Rect2(pos.x - 5.0, pos.y - float(fsize) - 1.0, w + 10.0, float(fsize) + 6.0), C_TEXT_BACK)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 3, Color(0.0, 0.0, 0.0, 0.85))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


## Текст без плашки, с тёмным контуром (на светлом небе и тёмной шахте одинаково читается).
func _text_outlined(font: Font, pos: Vector2, text: String, fsize: int, col: Color) -> void:
	_text_outlined_on(self, font, pos, text, fsize, col)


## То же на другом узле (кнопки HUD рисуют себя сами).
func _text_outlined_on(c: CanvasItem, font: Font, pos: Vector2, text: String, fsize: int, col: Color) -> void:
	c.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 3,
			Color(0.0, 0.0, 0.0, 0.85 * col.a))
	c.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


## Ячейка хотбара i в логических px слоя UI (то, что рисует HUD).
## i за пределом hotbar_size — пустой прямоугольник: тап мимо хотбара ничего не выбирает.
func hotbar_slot_logical(i: int) -> Rect2:
	_ensure_layout()
	if i < 0 or i >= _hotbar_shown():
		return Rect2()
	var hb: Rect2 = _lay["hotbar"]
	var slot: float = float(_lay["slot"])
	var col: int = i
	var row: int = 0
	if _portrait_cols > 0:
		col = i % _portrait_cols
		row = int(i / _portrait_cols)
	return Rect2(hb.position.x + float(col) * slot,
			hb.position.y + float(row) * slot, slot - 4.0, slot - 4.0)


## Ячейка хотбара i на экране, px холста. Ею же попадает тап по хотбару
## (TouchControls, #81): касания приходят в px холста, а не слоя UI.
func hotbar_slot_rect(i: int) -> Rect2:
	var r: Rect2 = hotbar_slot_logical(i)
	return Rect2(r.position * UI.ui_scale, r.size * UI.ui_scale)


## Тап по плашке «Забрать» в нижней трети. Обычная подсказка тапом машину не снимает.
func pickup_plate_at(pos: Vector2) -> bool:
	if not UI.touch_on or not _plate_is_pickup():
		return false
	var r: Rect2 = layout_screen_rect("hint")
	return r.size != Vector2.ZERO and r.has_point(pos)


## Тап в зазор над или под кнопкой «Забрать» — тоже она. Строка плашки на телефоне лёжа —
## 20 px: под пальцем это два миллиметра, промахнуться легче, чем попасть. Зазоры до карточки
## цели и до хотбара (по 6 px) ничьи; саму карточку, хотбар и кнопки TouchControls проверяет
## раньше — у них тап не отбираем.
func pickup_plate_near(pos: Vector2) -> bool:
	if not UI.touch_on or not _plate_is_pickup():
		return false
	var r: Rect2 = layout_screen_rect("hint")
	if r.size == Vector2.ZERO:
		return false
	var slop: float = PICK_SLOP * UI.ui_scale
	return r.grow_individual(0.0, slop, 0.0, slop).has_point(pos)


func _plate_is_pickup() -> bool:
	var t: String = _plate_text()
	return t.begins_with(_pick_word())


## Весь хотбар на экране, px холста. Клик по нему не должен копать мир.
func hotbar_screen_rect() -> Rect2:
	_ensure_layout()
	if not _lay.has("hotbar"):
		return Rect2()
	var r: Rect2 = _lay["hotbar"]
	return Rect2(r.position * UI.ui_scale, r.size * UI.ui_scale)


func _slot_font() -> int:
	return SLOT_FONT


func _draw_hotbar(font: Font) -> void:
	var fs: int = _slot_font()
	if _portrait_cols > 0:
		fs = maxi(fs, roundi(float(fs) * float(_lay["slot"]) / SLOT_PORTRAIT))
	for i in _hotbar_shown():
		var r: Rect2 = hotbar_slot_logical(i)
		var sel: bool = (player.inv.selected == i)
		draw_rect(r, C_PLATE)
		draw_rect(r.grow(-2.0), Color(C_PLATE_HI, 0.6))
		# Выбранный слот — та же рамка `interact`, что вокруг объектов (§ 3.2).
		if sel:
			draw_rect(r, C_INTERACT, false, 2.0)
		else:
			draw_rect(r, Color(C_LINE, 0.22), false, 1.0)
		var st: ItemStack = player.inv.get_slot(i)
		# Только что попавший предмет подпрыгивает, ячейка на миг светлеет.
		var pop: float = Motion.pop(1.0 - slot_pop[i] / SLOT_POP_TIME) if i < slot_pop.size() and slot_pop[i] > 0.0 else 0.0
		if pop > 0.0:
			draw_rect(r.grow(-2.0), Color(C_INTERACT, 0.3 * pop))
		if not st.is_empty():
			var tex: ImageTexture = DB.item_texture(st.id)
			if tex:
				var isz: float = roundf(r.size.x * 0.66)
				draw_texture_rect(tex, Rect2(r.position + (r.size - Vector2(isz, isz)) * 0.5
						- Vector2(0.0, Motion.px(SLOT_POP_PX * pop)), Vector2(isz, isz)), false)
			if st.dna != 0:   # семечко помнит дерево (#955): значок в углу, номер ячейки — слева
				Dna.draw_mark(self, r, st.dna, maxf(1.0, roundf(r.size.x / 24.0)))
			if st.count > 1:
				_text_outlined(font, Vector2(r.end.x - _tw(str(st.count), fs) - 3.0, r.end.y - 4.0), str(st.count), fs,
						Color(C_LINE, 0.95))
			# Прокатное (docs/ski.md): остаток срока внизу ячейки, последняя минута — красным.
			if Balance.rented(st.id):
				var rent_sec: float = float(player.call("rent_seconds", Balance.ski_base(st.id)))
				if rent_sec > 0.0:
					var clock: String = SkiRental.clock(rent_sec)
					_text_outlined(font, Vector2(r.end.x - _tw(clock, fs) - 3.0, r.end.y - 4.0), clock, fs,
							Color("#FF8A6E") if rent_sec <= Balance.RENT_WARN else Color("#FFD86E"))
		if r.size.x >= SLOT_DIGIT_MIN:   # в узкой ячейке номер налез бы на значок
			draw_string(font, r.position + Vector2(3, fs - 1), str((i + 1) % 10),
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(C_INTERACT, 0.8) if sel else Color(C_LINE, 0.45))


## Что прибавилось в хотбаре с прошлого кадра — та ячейка подпрыгивает. true — прыжок идёт.
## Смена героя (новая сцена, сценарий) подскоков не даёт: сравнивать не с чем.
func _update_slot_pop(delta: float) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var n: int = int(player.inv.hotbar_size)
	var fresh: bool = _slot_owner != player.get_instance_id() or _slot_seen.size() != n
	if fresh:
		_slot_owner = player.get_instance_id()
		_slot_seen.resize(n)
		slot_pop.resize(n)
		slot_pop.fill(0.0)
	var active: bool = false
	for i in n:
		var st: ItemStack = player.inv.get_slot(i)
		var now: Vector2i = Vector2i(st.id, st.count) if not st.is_empty() else Vector2i(-1, 0)
		if not fresh:
			var was: Vector2i = _slot_seen[i]
			if now.y > 0 and (now.x != was.x or now.y > was.y):
				slot_pop[i] = SLOT_POP_TIME
		_slot_seen[i] = now
		if slot_pop[i] > 0.0:
			slot_pop[i] = maxf(0.0, slot_pop[i] - delta)
			active = true
	return active


## Уголки-скобки опасности в четырёх углах экрана (ночь). Квадратные L-плечи.
func _draw_brackets(w: float, h: float) -> void:
	var l: float = BRACKET_LEN
	var t: float = BRACKET_W
	var p: float = BRACKET_PAD
	for cx in 2:
		for cy in 2:
			var x: float = p if cx == 0 else w - p - l
			var y: float = p if cy == 0 else h - p - l
			var vx: float = p if cx == 0 else w - p - t
			var hy: float = p if cy == 0 else h - p - t
			draw_rect(Rect2(x, hy, l, t), C_DANGER)
			draw_rect(Rect2(vx, y, t, l), C_DANGER)


# ------------------------------------------------------------ СЕТЬ: КОМАНДА (ADR-002 § 4.7–4.8, MP-J #95)
## Список товарищей под миникартой (ник цветом скафандра, здоровье, огонёк
## переклички, «погиб»), строка переклички и маячки товарищей на миникарте.
## Маячок живого товарища виден всегда — так решено (правило «не дальше 20 клеток или в зоне
## питания» ушло вместе с питанием, #170: зона питания была везде); двойника на карте
## нет никогда — он не герой. Состав и маячки — раз в
## STATE_RECHECK_SEC; в ключ — число товарищей, счётчик событий NetTeam, секунды
## переклички, подпись ников и по товарищу hp, флаги, вид. Без товарищей (одиночная
## игра) раздел не работает, ключ [46..61] — нули.

const TEAM_MAX: int = 3            ## товарищей на HUD (4 игрока — хост и 3 клиента)
const TEAM_ROW_H: float = 20.0
const TEAM_HEAD_H: float = 20.0

## Товарищи на HUD и чьи маячки сейчас на миникарте (Player без типа). Читают сценарии.
var team_mates: Array = []
var team_beacons: Array = []
## Сколько товарищей не влезло в плашку: на сервере игроков бывает сорок (аудит 2026-12, § 11).
## Шапка плашки говорит «+N».
var team_more: int = 0
## false — раздел выключен (замер «до» в mp_doppel).
var team_on: bool = true
var _team: Node = null              ## NetTeam (без типа — цикл зависимостей)
var _team_t: float = 0.0
var _team_nick_sig: int = 0
var _team_dots: PackedInt32Array = PackedInt32Array()       ## x, y (px миникарты), look
var _team_dots_new: PackedInt32Array = PackedInt32Array()


## Товарищи для плашки: n ближайших к точке here (на сервере игроков бывает сорок, а нужны
## те, кто рядом), в том порядке, в каком они в списке игроков: строки не прыгают, пока
## товарищи ходят рядом. Меньше n — все.
static func nearest_mates(mates: Array, here: Vector2, n: int) -> Array:
	if mates.size() <= n:
		return mates.duplicate()
	var by_dist: Array = mates.duplicate()
	by_dist.sort_custom(func(a, b) -> bool:
		return (a as Node2D).global_position.distance_squared_to(here) < (b as Node2D).global_position.distance_squared_to(here))
	var keep: Array = by_dist.slice(0, n)
	return mates.filter(func(h) -> bool: return keep.has(h))


## Есть ли маячок этого товарища на миникарте: живой товарищ — есть (для сценариев).
func team_beacon_rule(h) -> bool:
	return h != null and is_instance_valid(h) and not h.dead and player != null


func _update_team(delta: float) -> void:
	# Сосед по миру (KeeperPost) — точка на миникарте, как у товарища: видно, что тут кто-то есть
	# и где его искать. В плашку команды он не входит — и в одиночной игре точка есть.
	var post: KeeperPost = World.keeper_post()
	var resident: bool = post != null and is_instance_valid(post) and not post.rules().is_empty()
	var alone: bool = Game.players.size() <= 1
	if (alone and not resident) or not team_on:
		team_more = 0
		if not team_mates.is_empty() or not _team_dots.is_empty():
			team_mates.clear()
			team_beacons.clear()
			_team_dots.resize(0)
			_map.queue_redraw()
		return
	_team_t -= delta
	if _team_t > 0.0:
		return
	_team_t = STATE_RECHECK_SEC
	if _team == null or not is_instance_valid(_team):
		_team = get_tree().get_first_node_in_group("net_team")
	team_mates.clear()
	team_beacons.clear()
	_team_nick_sig = 0
	_team_dots_new.resize(0)
	if resident:
		var kc: Vector2i = World.world_to_cell(post.keeper_world_pos())
		_team_dots_new.append(int(float(kc.x * MAP_SIZE.x) / float(World.W)))
		_team_dots_new.append(int(float(kc.y * MAP_SIZE.y) / float(World.H)))
		_team_dots_new.append(KeeperRules.look(post.rules()))
	var mates: Array = []
	for h in Game.players:
		if alone or h == player or not is_instance_valid(h):
			continue
		mates.append(h)
		if not team_beacon_rule(h):
			continue
		team_beacons.append(h)
		var c: Vector2i = World.world_to_cell(h.global_position)
		_team_dots_new.append(int(float(c.x * MAP_SIZE.x) / float(World.W)))
		_team_dots_new.append(int(float(c.y * MAP_SIZE.y) / float(World.H)))
		_team_dots_new.append(int(h.look))
	var here: Vector2 = player.global_position if player != null and is_instance_valid(player) else Vector2.ZERO
	for h in nearest_mates(mates, here, TEAM_MAX):
		team_mates.append(h)
		_team_nick_sig = (_team_nick_sig * 31 + String(h.nick).hash()) & 0x7fffffff
	team_more = mates.size() - team_mates.size()
	_team_nick_sig = (_team_nick_sig * 31 + team_more) & 0x7fffffff
	if _team_dots_new != _team_dots:
		_team_dots = _team_dots_new.duplicate()
		_map.queue_redraw()


func _fill_team_key() -> void:
	var n: int = team_mates.size()
	var tm: Node = _team if n > 0 and _team != null and is_instance_valid(_team) else null
	_key[46] = n
	_key[47] = int(tm.serial) if tm != null else 0
	_key[48] = ceili(float(tm.window_left)) if tm != null else 0
	_key[49] = _team_nick_sig if n > 0 else 0
	for i in TEAM_MAX:
		var b: int = 50 + i * 4
		var m = team_mates[i] if i < n else null
		if m == null or not is_instance_valid(m):
			_key[b] = 0
			_key[b + 1] = 0
			_key[b + 2] = 0
			_key[b + 3] = 0
			continue
		_key[b] = int(m.hp)
		_key[b + 1] = (1 if m.dead else 0) | (2 if m.rollcall_t > 0.0 else 0)
		_key[b + 2] = int(m.look)
		_key[b + 3] = m.get_instance_id() & 0x7fffffff


## Рамка плашки команды при ширине экрана w и n товарищах (её обходит и сенсорная
## раскладка, TouchControls._layout).
static func team_plate_rect(w: float, n: int) -> Rect2:
	return Rect2(w - MAP_OFFSET.x, MAP_OFFSET.y + MAP_SIZE.y + 6.0, MAP_SIZE.x,
			TEAM_HEAD_H + TEAM_ROW_H * n + 2.0)


## Плашка команды под миникартой. Всё, что здесь рисуется, — в ключе [46..61].
func _draw_team(font: Font, w: float) -> void:
	var n: int = team_mates.size()
	if n == 0:
		return
	var plate: Rect2 = _lay.get("team", Rect2()) if UI.touch_on else team_plate_rect(w, n)
	if plate.size.y < 1.0:
		return
	var x: float = plate.position.x
	var y: float = plate.position.y
	var win: int = _key[48]
	draw_rect(plate, C_PLATE)
	var fs: int = UI.FONT["small"]
	var head: String = tr("КОМАНДА") if win <= 0 else tr("ПЕРЕКЛИЧКА %d с · [G] — ответить") % win
	# Товарищей больше, чем строк: «+N» — столько ещё в игре (плашка показывает ближайших).
	if team_more > 0:
		head = "%s +%d" % [head, team_more]
	head = _fit_text(head, fs, plate.size.x - 8.0)
	draw_string(font, Vector2(x + 4, y + 15), head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
			C_BIO if win > 0 else Color(C_LINE, 0.6))
	y += TEAM_HEAD_H
	for i in n:
		var m = team_mates[i]
		if not is_instance_valid(m):
			continue
		var ry: float = y + float(i) * TEAM_ROW_H
		var col: Color = Avatar.tag_color(int(m.look))
		draw_rect(Rect2(x + 4, ry + 5, 10, 10), C_LINE)
		draw_rect(Rect2(x + 5, ry + 6, 8, 8), col)
		draw_string(font, Vector2(x + 18, ry + 15), _fit_text(String(m.nick), fs, 76.0), HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
				col.lightened(0.55))
		if m.dead:
			draw_string(font, Vector2(x + 98, ry + 15), tr("спит"), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_DANGER)
		else:
			var bar: Rect2 = Rect2(x + 98, ry + 8, 60, 5)
			# Доля от своего максимума: с навыком «Крепкий котик» здоровья до 145, и при
			# делении на 100 полоска товарища стояла полной, пока он не терял треть.
			var top: float = float(m.max_hp()) if m.has_method("max_hp") else Player.MAX_HP
			var f: float = clampf(float(m.hp) / maxf(top, 1.0), 0.0, 1.0)
			draw_rect(bar, C_PLATE_HI)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)), C_HP if f > 0.35 else C_DANGER)
		# Огонёк переклички: зелёный — ответил, красный — идёт перекличка без ответа.
		if not m.dead and float(m.rollcall_t) > 0.0:
			draw_rect(Rect2(x + 168, ry + 6, 8, 8), Avatar.ROLLCALL_GREEN)
		elif not m.dead and win > 0:
			draw_rect(Rect2(x + 168, ry + 6, 8, 8), Avatar.ROLLCALL_RED)
