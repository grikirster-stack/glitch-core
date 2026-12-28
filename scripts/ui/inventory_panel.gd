class_name InventoryPanel
extends Control
## Экран инвентаря: сетка предметов, крафт (ручной / плавильня / верстак) и сундуки.
##
## Рецепт, чей выход в списке чертежей, без чертежа не рисуется вовсе (#169).
## Под списком — одна строка «Чертежи: N из M». Имя следующего чертежа
## в строку не пишется: длинное имя резалось в «…».
##
## Понятность для новичка (#69):
##  * сундук и инвентарь: ЛКМ — взять/положить, ПКМ — половина/по одному,
##    Shift+ЛКМ — переложить стопку в другой контейнер, кнопки «Забрать всё»
##    и «Сложить всё»; на телефоне в том же ряду — «переложить» (тот же
##    перенос стопки, что Shift+ЛКМ: палец защёлкивает, следующий тап по ячейке
##    перекладывает), «осмотр» и «закрыть»; ячейки крупнее и листаются
##    пальцем (#310); предмет «в руке» рисуется у курсора с количеством,
##    при закрытии панели он возвращается в инвентарь (не влез — в сундук,
##    потом на землю под ноги);
##  * рецепт: по наведению — подсказка с названиями входов, «есть N / нужно M»,
##    станцией, временем и причиной недоступности словами; на телефоне то же
##    без наведения — кнопка «осмотр»; после клика —
##    вспышка строки и строка обратной связи внизу панели (уведомления HUD
##    панель закрывает).
## Счётчик деталей релея (микросхема, энергоячейка, антенна) с панели снят
## (#169): дерево данных и этот список — не язык чертежей. Прогресс сдачи
## остаётся в трекере HUD и в тексте у ядра.
## Все подписи идут через _text(): она обрезает строку с «…» по ширине шрифта
## и, если включён text_audit, записывает прямоугольник строки — сценарий
## inventory_text_fit проверяет, что ничего не вылезает за свои рамки.

## Наименьшая раскладка на ПК. Окно занимает весь экран (UI.place_window): всё, что
## шире и выше, достаётся списку рецептов.
const PANEL: Vector2 = Vector2(820, 540)
## Раскладки: ПК (мышь, экран лёжа); телефон лёжа — ниже и шире, зато крупнее; экран
## стоя — всё одной колонкой: сундук, рюкзак, рецепты.
enum Lay { DESK, WIDE, TALL }
const MIN_SIZE: Array[Vector2] = [PANEL, Vector2(860, 400), Vector2(520, 760)]
## Шире и выше окно не растягивается — излишек уходит в поля.
const MAX_SIZE: Array[Vector2] = [Vector2(1060, 820), Vector2(1100, 560), Vector2(640, 1500)]
const SLOT: int = 38
## Сетка инвентаря (#135, #161): верхний ряд — хотбар (ровно inv.hotbar_size ячеек,
## клавиши 1-0 или 1-6), ниже рюкзак рядами по 10. Шаг чуть мельче SLOT, чтобы
## 10 колонок рюкзака встали левее рецептов.
const INV_SLOT: int = 36
## Зазор между хотбаром и рюкзаком (в нём — разделитель), px.
const HOTBAR_GAP: int = 6
const CHEST_COLS: int = 8
const RECIPE_H: int = 46
## Сколько строк рецептов в наименьшем окне ПК. Сколько видно на деле — recipe_rows():
## окно на весь экран отдаёт списку всю лишнюю высоту.
const RECIPE_ROWS: int = 7
## Сколько горит вспышка строки рецепта и держится строка обратной связи, мс.
const FLASH_MS: int = 700
## Подсветка рецепта по тапу на карточку «Сделай …», мс.
const FOCUS_MS: int = 2200
const TOAST_MS: int = 4500
## Ширина всплывающей подсказки.
const TIP_W: float = 360.0
## Отступ текста в строке подсказки со значком предмета.
const TIP_ICON_PAD: float = 18.0

## Одна вкладка (#170). «Исследования» убирает D2 — её уже нет.
const TABS: Array = ["Крафт"]   # i18n: таблица — подпись вкладки переводит _draw
const STATIONS: Array = ["hand"]
## Разделы рецептов (CraftCats) появляются, когда открытых рецептов больше стольких: пока их
## мало, список виден почти целиком и выбирать не из чего.
const CATS_FROM: int = 10
## Значок раздела: высота на ПК и у пальца, ширина там же, зазор между значками. На ПК
## полоса разделов (значок и шесть px под ним) — ровно как пояснение под списком, которое она
## вытесняет: строк в списке остаётся столько же.
const CAT_DESK: float = 28.0
const CAT_TOUCH: float = 44.0
const CAT_W_DESK: float = 36.0
const CAT_W_TOUCH: float = 48.0
const CAT_GAP: float = 4.0

const C_TITLE: Color = Color(0.85, 0.93, 1.0)
const C_HEAD: Color = Color(0.7, 0.9, 1.0)
const C_TEXT: Color = Color(0.92, 0.95, 1.0)
const C_DIM: Color = Color(0.62, 0.67, 0.76)
## Строка «что это и зачем» про предмет: тёплая, чтобы не сливалась с подсказками клавиш.
const C_ABOUT: Color = Color(0.97, 0.92, 0.76)
## Куда идти за шагами «как пользоваться» (ItemNotes.HOWTO): карточка предмета в журнале.
const HOWTO_POINTER: String = "Как пользоваться — в журнале, вкладка «Находки»"   # i18n: таблица
const C_OK: Color = Color(0.45, 0.95, 0.55)
const C_BAD: Color = Color(1.0, 0.5, 0.45)
const C_WARN: Color = Color(1.0, 0.72, 0.35)
const C_CHEST: Color = Color(1.0, 0.8, 0.4)
const C_ON_GOLD: Color = Color(0.13, 0.09, 0.03)   ## тёмная подпись на жёлтой кнопке
## Своё в сундуке соседа: рамка и лапка на ячейке (ADR-009 § 21).
const C_MINE_CELL: Color = Color(0.55, 0.92, 0.6)
## Рамка рецепта, выбранного клавишами или крестовиной (pick).
const C_PICK: Color = Color(1.0, 0.86, 0.4, 0.95)

var player = null    ## Игрок (без типа — во избежание цикла зависимостей).
var chest = null     ## Открытый сундук.
## «Рука»: _hand[0] — стопка у курсора. Одиночная и хост: стопка вынута из ячейки
## (InvOps.xfer перекладывает в руку и из руки). Клиент: рука — состояние окна,
## стопка лежит в ячейке _hand_from, пока команда move её не переложит (ADR-002 § 4.2.7).
var _hand: Array = [ItemStack.new()]
var held: ItemStack:
	get:
		return _hand[0]
	set(v):
		_hand[0] = v
var station_tab: int = 0            ## одна вкладка «Крафт» (#170)
var scroll: int = 0
## Рецепт, выбранный клавишами (↑ ↓ или крестовина геймпада, docs/adr/0032-gamepad.md): номер в
## listed(), −1 — не выбран. Enter или A делает его — крафт без мыши. Рамка и подсказка
## рецепта — пока ходят клавишами (_pick_on); сдвинули мышь — снова подсказка под курсором.
var pick: int = -1
var _pick_on: bool = false
## На чём рамка клавиш и крестовины (ADR-032, § 2.10): {kind, i}. kind — «recipe» (i — номер в
## listed(), то же, что pick), «cat» (значок раздела номер i), «chest» и «inv» (ячейка i), кнопки
## сундука — «take_all», «put_all», «mark», «stash», «ask», «order», «num» (как у _hover_target).
## {} — рамки нет. Видна, пока ходят клавишами (_pick_on).
var focus: Dictionary = {}
## Выбранный раздел рецептов (CraftCats): в списке — только его рецепты. Окно его помнит, пока
## игра открыта: закрыл и открыл рюкзак — раздел тот же.
var cat: int = CraftCats.ALL
## Последняя позиция мыши в координатах панели (из _gui_input).
var mouse_pos: Vector2 = Vector2(-1, -1)
## Последнее сообщение обратной связи (крафт, перекладка); его читают сценарии.
var last_feedback: String = ""
## Аудит подписей: null — выключен; массив — каждая подпись дописывает сюда
## {text, full, rect, box, tag} (сценарий inventory_text_fit).
var text_audit = null

## Кэш списков рецептов по станциям и подписей узлов: DB.recipes после загрузки
## не меняется, а панель перерисовывается на каждое движение мыши. Ключ сверки —
## размер DB.recipes (вдруг кто-то допишет рецепт на ходу).
var _recipes_cache: Dictionary = {}     ## station -> Array
## Строки списка с тех пор, как окно открыли (аудит 2026-12, § 10): station -> рецепты в
## показанном порядке. Рецепт, который открыла новая находка, встаёт в конец, а не в середину,
## где ребёнок кликает. Открыли окно заново — порядок снова как в DB.recipes, но рецепты цели
## карточки «Сейчас» — первыми (_goals_first).
var _rows_open: Dictionary = {}
## Предметы, рецепты которых зовёт сделать карточка «Сейчас» (HUD.recipe_goals): строки с пометкой
## «цель», при открытии окна — первыми. _goals_led — с какими целями список уже показывали с начала.
var _goals: Array = []
var _goals_led: Array = []
## Разделы, что сейчас стоят над списком (пусто — разделов нет), сколько открытых рецептов в
## каждом и рецепты выбранного раздела. Собраны по списку _cats_src для раздела _cats_cat
## (_cats_shot — список был подставлен кадром): сменилось что-то из трёх — собираем заново.
var _cats: Array = []
var _cat_n: Dictionary = {}
var _listed: Array = []
var _cats_src: Array = []
var _cats_cat: int = -1
var _cats_shot: bool = false
var _seen_inv: Inventory = null
## Кадр #171 подменяет список строк. Только список: без сундука, сетки и подвала.
var _shot_rows = null
var _shot_list_only: bool = false
var _cache_size: int = -1

var _font: Font = null
var _width_cache: Dictionary = {}       ## кегль -> {строка -> ширина}
var _line_cache: Dictionary = {}        ## кегль -> {строка -> TextLine}
var _wrap_cache: Dictionary = {}        ## "кегль|ширина|строк|текст" -> строки
var _chest_title: String = ""   ## ставит open_chest: «СУНДУК», «ЯЩИК ЧЕРВЯ», «ТАЙНИК «…»»
var _toast_col: Color = C_TEXT
var _toast_until: int = 0
var _flash_rec: Dictionary = {}
var _flash_ok: bool = true
var _flash_until: int = 0
var _tag: String = ""                   ## раздел для аудита подписей
## Станки рядом и вообще в мире (обновляет _scan_stations): station -> MachineBase / bool.
var _near: Dictionary = {}
var _counts: Dictionary = {}            ## id -> сколько в инвентаре (на кадр)
var _built: Dictionary = {}
## Сенсорный тап по списку рецептов (#81): где нажали (x < 0 — нет) и сколько
## палец проехал по вертикали; _drag_acc — остаток до следующей строки прокрутки.
var _tap_at: Vector2 = Vector2(-1, -1)
var _drag_y: float = 0.0
## Телефон: «переложить» защёлкнуто — следующий тап по ячейке идёт как Shift+ЛКМ.
## Мышь Shift не теряет: защёлка читается только вместе с UI.touch_on.
var _quick_latch: bool = false
## Телефон: «осмотр» показывает подсказку без наведения. Пусто — подсказки нет.
var _inspect: Dictionary = {}
## Телефон: сколько строк сетки инвентаря уехало вверх (крупные ячейки не
## влезают все сразу левее рецептов).
var _inv_scroll: int = 0
## Ящик заказа: выбранная ячейка ряда «что держать» — её число меняют кнопки «−» и «+».
var _order_sel: int = 0
## Ящик червя: выделенный груз ряда «что носить» — его число «держать» меняют «−» и «+»
## (−1 — не выделен: тогда груз следующего рейса, ask_focus).
var _ask_sel: int = -1
## Кадр физики, на котором окно открыли: первые UI.OPEN_GUARD_FRAMES оно не принимает тапов.
var _opened_frame: int = -100000
var _drag_acc: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_process(false)
	_font = ThemeDB.fallback_font
	Game.blueprint_changed.connect(func(_n: String) -> void: _cache_size = -1)


func open(p: Player) -> void:
	_return_held()
	_quick_latch = false
	_inspect = {}
	_inv_scroll = 0
	_pick_off()
	_opened_frame = Engine.get_physics_frames()
	player = p
	chest = null
	watch_finds(p)
	_rows_fresh()
	_goals_lead()
	_skill_at = -1000000
	_sort_at = -1000000
	visible = true
	queue_redraw()


func open_chest(p: Player, c: Chest) -> void:
	_return_held()
	_quick_latch = false
	_inspect = {}
	_inv_scroll = 0
	_pick_off()
	_opened_frame = Engine.get_physics_frames()
	player = p
	chest = c
	_signs_off()
	_cargo_row = false
	_cargo_sync()
	watch_finds(p)
	_rows_fresh()
	_goals_lead()
	visible = true
	_chest_title = tr("ЯЩИК ЧЕРВЯ") if c is RequestBox else (tr("ЯЩИК ЗАКАЗА") if c is OrderBox else tr("СУНДУК"))
	if c != null and c.neighbour() != null:
		_chest_title = tr("СУНДУК СОСЕДА")
	# Ящик заказа: число меняют у выбранной ячейки ряда — сначала это первая с заказом.
	_order_sel = maxi(0, (c as OrderBox).shown_row()) if c is OrderBox else 0
	# Ящик червя: сначала выделен груз следующего рейса.
	_ask_sel = -1
	for rc in World.ruin_caches:
		if rc.get("chest") == c:
			_chest_title = tr("ТАЙНИК «%s»") % String(rc.get("name", ""))
			break
	if c is OrderBox and (c as OrderBox).mine(p):
		var why: String = _order_trouble((c as OrderBox).first_open())
		if why != "":
			_feedback(why, C_WARN)
	queue_redraw()


## «Пока не несут: корзина далеко (…)» — почему заказ ячейки k стоит (FarmBoard.order_trouble);
## "" — дело идёт или ячейка пуста.
func _order_trouble(k: int) -> String:
	if k < 0 or not _orders_on():
		return ""
	var box: OrderBox = chest
	if box.have(box.want_id[k]) >= box.want_n[k]:
		return ""
	var trouble: String = FarmBoard.order_trouble(box, box.want_id[k])
	return Tr.shown(Tr.pack("Пока не несут: %s.", [trouble])) if trouble != "" else ""


func close() -> void:
	_return_held()
	_quick_latch = false
	_inspect = {}
	_inv_scroll = 0
	_pick_off()
	if chest and Net.is_client():   # СЕТЬ (ADR-002): хост больше не шлёт этот сундук
		InvOps.send(NetCodec.InvOp.CLOSE, {"cell": InvOps.cell_of(chest)})
	visible = false
	chest = null
	_signs_off()


## Окно открыли или закрыли: рецепт клавишами не выбран — первое ↓ выберет верхнюю строку.
func _pick_off() -> void:
	pick = -1
	_pick_on = false
	focus = {}


## Открыт сундук соседа по миру (Chest.neighbour, ADR-009 § 21): положить можно, взять — только
## своё, и кнопка «Забрать всё» в его окне — «Забрать своё». null — сундук обычный или его нет.
func _neighbour() -> KeeperPost:
	if chest == null or not is_instance_valid(chest) or not (chest is Chest):
		return null
	return (chest as Chest).neighbour()


## Перед тем как герой этого экрана кладёт вещи в сундук: если это сундук соседа по миру —
## что в нём лежит сейчас (иначе null). После действия _put_note отдаст это соседу, и он
## запишет прибавку за героем (KeeperPost.note_put). У клиента счёт ведёт хост — по команде.
func _put_mark() -> Variant:
	if Net.is_client() or _neighbour() == null:
		return null
	return KeeperPost.stock_of(chest)


func _put_note(before: Variant) -> void:
	var post: KeeperPost = _neighbour()
	if before is Dictionary and post != null:
		post.note_put(player, before)


## Предмет «в руке» не пропадает: обратно в инвентарь, не влез — в открытый
## сундук, и уж совсем никак — на землю под ноги (подберётся, когда будет место).
func _return_held() -> void:
	if Net.is_client():   # СЕТЬ (ADR-002): рука клиента — окно, стопка не покидала ячейку
		_net_drop_hand()
		return
	var had: bool = not held.is_empty()
	var before: Variant = _put_mark()
	InvOps.return_hand(player, chest, _hand)
	_put_note(before)
	if had:
		InvOps.chest_changed(chest)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		mouse_pos = mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			scroll = maxi(0, scroll - 1)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			scroll = mini(scroll + 1, _max_scroll())
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			# Окно только что открыли пальцем: второй тап туда же — не клик по рецепту.
			if mb.device == InputEvent.DEVICE_ID_EMULATION and UI.open_guard(_opened_frame):
				return
			# Тап пальцем по рецептам ждёт отпускания: палец мог начать листать (#81).
			if mb.device == InputEvent.DEVICE_ID_EMULATION and _list_rect().has_point(mb.position):
				_tap_at = mb.position
				_drag_y = 0.0
				return
			# Позиция события — уже в координатах панели (она на весь экран), как и
			# все прямоугольники. Раньше здесь вычиталось начало панели, и клик
			# мышью попадал на ~(230, 125) px левее-выше нарисованного (#69).
			_click(mb.position, false, mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_LEFT and _tap_at.x >= 0.0:
			if absf(_drag_y) < RECIPE_H * 0.5:
				_click(_tap_at, false)
			_tap_at = Vector2(-1, -1)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_click(mb.position, true, mb.shift_pressed)
	elif event is InputEventMouseMotion:
		mouse_pos = (event as InputEventMouseMotion).position
		_pick_on = false   # мышь в деле — рамка выбора клавишами гаснет, подсказка под курсором
		queue_redraw()
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event
		if _touch_grid() and _inv_grid_rect().has_point(drag.position):
			_drag_acc += drag.relative.y
			while _drag_acc >= TOUCH_CELL:
				_drag_acc -= TOUCH_CELL
				_inv_scroll = maxi(0, _inv_scroll - 1)
			while _drag_acc <= -TOUCH_CELL:
				_drag_acc += TOUCH_CELL
				_inv_scroll = mini(_inv_scroll + 1, _inv_max_scroll())
			queue_redraw()
			return
		# Палец листает список рецептов, как колесо: RECIPE_H px — строка (#81).
		var dy: float = drag.relative.y
		_drag_y += dy
		_drag_acc += dy
		while _drag_acc >= RECIPE_H:
			_drag_acc -= RECIPE_H
			scroll = maxi(0, scroll - 1)
		while _drag_acc <= -RECIPE_H:
			_drag_acc += RECIPE_H
			scroll = mini(scroll + 1, _max_scroll())
		queue_redraw()


## Сетка инвентаря на телефоне: тут палец листает крупные ячейки.
func _inv_grid_rect() -> Rect2:
	if not _touch_grid():
		return Rect2()
	return Rect2(_panel_pos() + Vector2(12, _inv_y()),
			Vector2(TOUCH_COLS * TOUCH_CELL + 8, _touch_vis_rows() * TOUCH_CELL + 8))


## Список рецептов: тут палец листает (#81).
func _list_rect() -> Rect2:
	return Rect2(_panel_pos() + Vector2(_rec_x(), _rec_y() - 12.0),
			Vector2(_rec_w(), recipe_rows() * RECIPE_H + 12))


## Вспышка строки и строка обратной связи гаснут сами; когда обе погасли,
## _process выключается.
func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	# Вспышка (0.7 с) гаснет плавно — каждый кадр; строка обратной связи
	# просто держится и исчезает одной перерисовкой.
	if now <= _flash_until + 50:
		queue_redraw()
	if now > _toast_until and now > _flash_until + 50:
		queue_redraw()
		set_process(false)


# ---------------------------------------------------------------- ГЕОМЕТРИЯ
# Рисование и клик берут прямоугольники отсюда, иначе ячейки кликаются
# не там, где нарисованы. Все числа — от левого верхнего угла окна (_panel_pos).

## Раскладка под место room (px холста): стоя — колонкой, лёжа — по устройству.
static func lay_for(room: Vector2, touch: bool) -> int:
	if room.y > room.x * 1.1:
		return Lay.TALL
	return Lay.WIDE if touch else Lay.DESK


## Наименьший размер окна для места room: по нему UI подбирает коэффициент.
static func min_size(room: Vector2, touch: bool) -> Vector2:
	return MIN_SIZE[lay_for(room, touch)]


var _sync_size: Vector2 = Vector2(-1, -1)
var _sync_scale: float = 0.0
var _sync_touch: bool = false
var _lay: int = Lay.DESK
var _pr: Rect2 = Rect2(Vector2.ZERO, PANEL)


## Раскладка и прямоугольник окна под нынешний экран. Считается заново, только когда
## сменились размер, коэффициент или способ управления.
func _sync() -> void:
	var s: float = scale.x * UI.ui_scale
	if size == _sync_size and is_equal_approx(s, _sync_scale) and UI.touch_on == _sync_touch:
		return
	_sync_size = size
	_sync_scale = s
	_sync_touch = UI.touch_on
	_lay = lay_for(UI.window_room().size, UI.touch_on)
	_pr = UI.window_rect(self, MAX_SIZE[_lay])
	_pr.size = _pr.size.max(MIN_SIZE[_lay])


func lay() -> int:
	_sync()
	return _lay


func _panel_pos() -> Vector2:
	_sync()
	return _pr.position


func _panel_size() -> Vector2:
	_sync()
	return _pr.size


func _tab_rect(i: int) -> Rect2:
	return Rect2(_panel_pos() + Vector2(16 + i * 170, 38), Vector2(164, 30))


# ---- Сундук

## Шаг сетки сундука: на ПК — на 2 px крупнее ячейки рюкзака (SLOT в наименьшем окне),
## у пальца и стоя — крупная ячейка.
func _chest_cell() -> int:
	return _cell() + 2 if lay() == Lay.DESK else TOUCH_CELL


## Ширина сетки сундука без последнего зазора: по ней равняются кнопки и подсказка.
func _chest_w() -> float:
	return float(CHEST_COLS * _chest_cell() - 4)


## Левый край сундука: на телефоне лёжа он занимает правую колонку, рюкзак — левую.
func _chest_x() -> float:
	return _rec_x() if lay() == Lay.WIDE else 16.0


## ПК: вкладка одна и не рисуется — её полосу (36 px под заголовком) занимают колонки.
func _desk_up() -> float:
	return 0.0 if TABS.size() > 1 else 36.0


## Верх сетки сундука (подпись — на 8 px выше).
func _chest_grid_y() -> float:
	return 100.0 - _desk_up() if lay() == Lay.DESK else 76.0


func _chest_end_y() -> float:
	return _chest_grid_y() + ceilf(float(Chest.CAP) / float(CHEST_COLS)) * float(_chest_cell())


func _chest_slot_rect(i: int) -> Rect2:
	var c: int = _chest_cell()
	return Rect2(_panel_pos() + Vector2(_chest_x() + (i % CHEST_COLS) * c,
			_chest_grid_y() + int(i / CHEST_COLS) * c), Vector2(c - 4, c - 4))


## Кнопка k сундука (0 «Забрать», 1 «Сложить», 2 «переложить»). ПК — под сеткой в ряд,
## 22 px: сценарий inventory_transfer бьёт в центр прежнего прямоугольника.
## Телефон и экран стоя — столбик справа от сетки, во всю её высоту.
func _chest_btn_rect(k: int) -> Rect2:
	var o: Vector2 = _panel_pos()
	if lay() != Lay.DESK:
		var bx: float = _chest_x() + CHEST_COLS * TOUCH_CELL + 8.0
		return Rect2(o + Vector2(bx, _chest_grid_y() + k * 50.0), Vector2(_panel_size().x - bx - 16.0, 44))
	var w: float = floorf((_chest_w() - 6.0) * 0.5)
	return Rect2(o + Vector2(16.0 + k * (w + 6.0), _chest_end_y()), Vector2(w, 22))


func _take_all_rect() -> Rect2:
	return _chest_btn_rect(0)


func _put_all_rect() -> Rect2:
	return _chest_btn_rect(1)


## «Сделать меткой базы». ПК: под «Забрать/Сложить», 22 px, мышь попадает в центр.
## Телефон лёжа — в шапке окна, левее «осмотра»: под сундуком остаётся место рецептам.
## Стоя — отдельной строкой под сеткой. Пустой прямоугольник — клик не ловит. У своего
## сундука на ПК и стоя правый конец строки отдан кнопке замочка (_stash_rect).
func _mark_rect() -> Rect2:
	var r: Rect2 = _mark_full()   # ниже строки «Груз на склад», если она есть
	if not r.has_area() or _signs_on():
		return Rect2()   # на этом месте — три значка замка
	if lay() == Lay.WIDE:
		return r.grow_individual(-(_lock_w() + STASH_GAP), 0.0, 0.0, 0.0) if _lock_shown() else r
	var taken: float = (_stash_w() + STASH_GAP if _stash_shown() else 0.0) + (_lock_w() + STASH_GAP if _lock_shown() else 0.0)
	return Rect2(r.position, Vector2(r.size.x - taken, r.size.y))


## Строка метки базы целиком — до того, как от неё отрезана кнопка замочка.
func _mark_full() -> Rect2:
	if chest == null:
		return Rect2()
	var o: Vector2 = _panel_pos()
	match lay():
		Lay.WIDE:
			return Rect2(o + Vector2(_panel_size().x - 272.0 - MARK_W, 6), Vector2(MARK_W, 44))
		Lay.TALL:
			# Ящику червя и ящику заказа метка базы ни к чему: на её месте — их ряд.
			if _row_on():
				return Rect2()
			return Rect2(o + Vector2(16, _chest_end_y() + 8.0 + _cargo_h()), Vector2(_panel_size().x - 32.0, 44.0 if UI.touch_on else 30.0))
	if _row_on():
		return Rect2()
	# Под «Забрать/Сложить». Сетка инвентаря ниже.
	return Rect2(o + Vector2(16, _chest_end_y() + 26.0 + _cargo_h()), Vector2(_chest_w(), 22))


# ---- «Груз на склад»: недостающий груз котолёта уезжает на склад прямо из своего сундука
# Игра ребёнка 24.12.2026: в окне сундука — треть вечера, хозяйство в ста клетках от доски склада, а склад
# за 85 минут остался 0 из 7.

## Строка кнопки есть. Появилась — остаётся до закрытия сундука: после нажатия она бледнеет, а не исчезает,
## иначе метка базы прыгнула бы под второй щелчок.
var _cargo_row: bool = false


## Груз, который уехал бы из открытого сундука и рюкзака; "" — нечего.
func _cargo_list() -> String:
	var v: Voyage = Game.voyage
	if v == null or not (chest is Chest) or not v.cargo_source(chest as Chest, player):
		return ""
	return v.cargo_words([chest])


func _cargo_sync() -> void:
	if chest != null and not _cargo_row and _cargo_list() != "":
		_cargo_row = true


## Сколько места строка отнимает под сеткой сундука.
func _cargo_h() -> float:
	if chest == null or not _cargo_row:
		return 0.0
	return 26.0 if lay() == Lay.DESK else (52.0 if UI.touch_on else 38.0)


## Кнопка «Груз на склад»: ПК — под «Забрать/Сложить», телефон — под сеткой во всю ширину.
func _cargo_rect() -> Rect2:
	if _cargo_h() <= 0.0:
		return Rect2()
	var o: Vector2 = _panel_pos()
	if lay() == Lay.DESK:
		return Rect2(o + Vector2(16, _chest_end_y() + 26.0), Vector2(_chest_w(), 22))
	return Rect2(o + Vector2(_chest_x(), _chest_end_y() + 8.0),
			Vector2(_panel_size().x - _chest_x() - 16.0, _cargo_h() - 8.0))


## Подпись: с грузом, если он влезает в кнопку.
func _cargo_label() -> String:
	var said: String = tr("Груз на склад")
	var list: String = _cargo_list()
	return _btn_label(_cargo_rect(), said + " · " + list, said) if list != "" else said


## Нажатие. Хост и одиночная игра отправляют сами, клиент шлёт команду — ответ придёт уведомлением.
func send_cargo() -> void:
	if _cargo_list() == "":
		_feedback(tr("Всё нужное складу отсюда уже уехало."), C_WARN)
		return
	var said: String = Game.voyage.put_cargo(player, true)
	if said != "":
		_feedback(Tr.shown(said), C_OK)


## Ширина кнопки метки базы в шапке окна телефона.
const MARK_W: float = 230.0


# ---- Замочек своего сундука (Chest.stash, ADR-007, этап 2)

## Ширина кнопки замочка: на ПК и стоя — с подписью, в шапке телефона лёжа — квадрат со значком.
const STASH_W_DESK: float = 104.0
const STASH_W_TALL: float = 150.0
const STASH_W_WIDE: float = 44.0
const STASH_GAP: float = 6.0


## Кнопка замочка есть: открыт обычный свой сундук, на который замочек вешают (Chest.stash_pack).
## У чужого, у ящиков, у сундука лагеря и тайника кнопки нет — на её месте строка метки целиком.
func _stash_shown() -> bool:
	return chest != null and chest is Chest and (chest as Chest).stash_pack(player) == ""


func _stash_w() -> float:
	match lay():
		Lay.WIDE:
			return STASH_W_WIDE
		Lay.TALL:
			return STASH_W_TALL
	return STASH_W_DESK


## Кнопка замочка: на ПК и стоя — правый конец строки метки базы, на телефоне лёжа — квадрат в
## шапке левее метки. Пустой прямоугольник — кнопки нет.
func _stash_rect() -> Rect2:
	if not _stash_shown() or _signs_on():
		return Rect2()
	var r: Rect2 = _mark_full()
	if not r.has_area():
		return Rect2()
	if lay() == Lay.WIDE:
		return Rect2(r.position - Vector2(STASH_GAP + STASH_W_WIDE, 0.0), Vector2(STASH_W_WIDE, r.size.y))
	var w: float = _stash_w()
	return Rect2(Vector2(r.end.x - w, r.position.y), Vector2(w, r.size.y))


# ---- Замок со значками (Chest.lock, LockSigns; ADR-018 § 3.5, решение владельца 25.12.2026)
# Гость перед запертым сундуком видит на месте метки базы три значка и кнопку «Открыть». Хозяину тот же ряд
# открывает кнопка «Значки».

const LOCK_W_DESK: float = 78.0
const LOCK_W_TALL: float = 104.0
const SIGN_GAP: float = 4.0

## Значки, набранные в ряду.
var _signs: Array = [0, 0, 0]
## Хозяин открыл ряд, чтобы поставить или сменить значки.
var _lock_edit: bool = false
## Гость: номера замков, которые уже не подошли, — пока окно открыто.
var _sign_no: Dictionary = {}
## До какого времени (мс) ждёт кнопка «Открыть»: хост пробует значки не чаще NetLapse.TRY_MS.
var _sign_wait: int = 0


func _signs_off() -> void:
	_signs = [0, 0, 0]
	_lock_edit = false
	_sign_no = {}
	_sign_wait = 0


## Сундук под замком, и этому игроку его ещё угадывать.
func _sign_guest() -> bool:
	return chest is Chest and is_instance_valid(chest) and (chest as Chest).sign_lock() and _chest_locked()


## Ряд значков стоит на месте метки базы.
func _signs_on() -> bool:
	return _sign_guest() or (_lock_edit and _lock_shown())


## Кнопка «Значки» есть: свой обычный сундук в мире выделенного сервера.
func _lock_shown() -> bool:
	return chest is Chest and is_instance_valid(chest) and (chest as Chest).lock_pack(player) == ""


func _lock_w() -> float:
	match lay():
		Lay.WIDE:
			return STASH_W_WIDE
		Lay.TALL:
			return LOCK_W_TALL
	return LOCK_W_DESK


## Кнопка «Значки»: левее замочка. На телефоне лёжа — квадрат там, где начиналась метка базы.
func _lock_rect() -> Rect2:
	if not _lock_shown() or _signs_on():
		return Rect2()
	var r: Rect2 = _mark_full()
	if not r.has_area():
		return Rect2()
	if lay() == Lay.WIDE:
		return Rect2(r.position, Vector2(_lock_w(), r.size.y))
	var right: float = r.end.x - (_stash_w() + STASH_GAP if _stash_shown() else 0.0)
	return Rect2(Vector2(right - _lock_w(), r.position.y), Vector2(_lock_w(), r.size.y))


## Ряд значков целиком: строка метки базы, а на телефоне лёжа — вместе с квадратом замочка слева от неё.
func _signs_row() -> Rect2:
	if not _signs_on():
		return Rect2()
	var r: Rect2 = _mark_full()
	return r.grow_individual(STASH_W_WIDE + STASH_GAP, 0.0, 0.0, 0.0) if r.has_area() and lay() == Lay.WIDE else r


func _sign_rect(i: int) -> Rect2:
	var r: Rect2 = _signs_row()
	if not r.has_area() or i < 0 or i >= LockSigns.PLACES:
		return Rect2()
	var w: float = maxf(34.0, r.size.y)
	return Rect2(r.position + Vector2(float(i) * (w + SIGN_GAP), 0.0), Vector2(w, r.size.y))


## Хозяин передумал: ряд закрыть, замок не трогать.
func _sign_back_rect() -> Rect2:
	var r: Rect2 = _signs_row()
	if not r.has_area() or _sign_guest():
		return Rect2()
	var w: float = maxf(26.0, r.size.y)
	return Rect2(Vector2(r.end.x - w, r.position.y), Vector2(w, r.size.y))


## Кнопка ряда: у гостя «Открыть», у хозяина «Запереть» или «Снять».
func _sign_go_rect() -> Rect2:
	var r: Rect2 = _signs_row()
	if not r.has_area():
		return Rect2()
	var from: float = _sign_rect(LockSigns.PLACES - 1).end.x + STASH_GAP
	var to: float = r.end.x if _sign_guest() else _sign_back_rect().position.x - STASH_GAP
	return Rect2(from, r.position.y, maxf(0.0, to - from), r.size.y)


## Номер замка на открытом сундуке, если этот игрок вправе его знать (0 — замка нет или номер неизвестен).
func _lock_code() -> int:
	return int(NetLapse.lock_of(chest, player).get("code", 0)) if chest is Chest else 0


## Можно ли нажать кнопку ряда: гостю — если такие значки ещё не пробовали и замок уже не щёлкает.
func _sign_ready() -> bool:
	return not _sign_guest() or (not _sign_no.has(LockSigns.code_of(_signs)) and Time.get_ticks_msec() >= _sign_wait)


func _sign_go_label() -> String:
	if _sign_guest():
		return tr("Уже было") if _sign_no.has(LockSigns.code_of(_signs)) else tr("Открыть", "замок сундука")
	return _btn_label(_sign_go_rect(), tr("Снять замок"), tr("Снять", "замок сундука")) if _lock_code() == LockSigns.code_of(_signs) \
			else tr("Запереть")


func _draw_signs() -> void:
	for i in LockSigns.PLACES:
		var r: Rect2 = _sign_rect(i)
		var mark: int = int(_signs[i])
		draw_rect(r, Color(0.14, 0.26, 0.34) if r.has_point(mouse_pos) else Color(0.08, 0.10, 0.14))
		draw_rect(r, Color(LockSigns.COLORS[mark], 0.7), false, 1.0)
		_draw_sign(mark, r)
	_button(_sign_go_rect(), _sign_go_label(), _sign_ready())
	if _sign_back_rect().has_area():
		_button(_sign_back_rect(), "×", true)
	if not _sign_ready() and Time.get_ticks_msec() < _sign_wait:
		queue_redraw()   # кнопка оживёт сама


## Значок посередине клетки r, целым увеличением.
func _draw_sign(mark: int, r: Rect2) -> void:
	var k: float = maxf(1.0, floorf((minf(r.size.x, r.size.y) - 4.0) / float(LockSigns.SIZE)))
	var side: float = float(LockSigns.SIZE) * k
	LockSigns.draw(self, mark, (r.position + (r.size - Vector2(side, side)) * 0.5).round(), k, LockSigns.COLORS[mark])


## Кнопка хозяина: замок висит — его три значка, нет — слово «Значки» (на телефоне лёжа три точки).
func _draw_signs_button(r: Rect2) -> void:
	var code: int = _lock_code()
	var hot: bool = r.has_point(mouse_pos)
	draw_rect(r, C_ASK_ON if code > 0 else (Color(0.14, 0.26, 0.34) if hot else Color(0.11, 0.18, 0.24)))
	draw_rect(r, Color(Chest.C_STASH, 0.95) if code > 0 else Color(0.45, 0.8, 1.0, 0.7), false, 1.0)
	var label: String = tr("Значки")
	if code == 0 and _w(label, UI.FONT["small"]) <= r.size.x - 8.0:
		var base_y: float = 16.0 if r.size.y < 30.0 else floorf(r.size.y * 0.5 + float(UI.FONT["small"]) * 0.35)
		_text(r.position + Vector2(4, base_y), label, r.size.x - 8.0, UI.FONT["small"], C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, r)
		return
	var step: float = float(LockSigns.SIZE) + 2.0
	var at: Vector2 = (r.get_center() - Vector2(step * 1.5 - 1.0, float(LockSigns.SIZE) * 0.5)).round()
	for i in LockSigns.PLACES:
		if code > 0:
			var mark: int = int(LockSigns.signs_of(code)[i])
			LockSigns.draw(self, mark, at + Vector2(float(i) * step, 0.0), 1.0, LockSigns.COLORS[mark])
		else:
			draw_rect(Rect2(at + Vector2(float(i) * step + 3.0, 3.0), Vector2(5, 5)), Color(0.72, 0.77, 0.86))


## Хозяин открыл или закрыл ряд. Замок висит — набраны его значки, нет — первые попавшиеся.
func toggle_signs() -> void:
	if not _lock_shown():
		return
	_lock_edit = not _lock_edit
	var code: int = _lock_code()
	if _lock_edit:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		_signs = LockSigns.signs_of(code if code > 0 else LockSigns.random(rng))
	Sfx.play("pickup", -16.0, 1.1)


## Следующий значок на месте i (back — предыдущий).
func turn_sign(i: int, back: bool = false) -> void:
	_signs[i] = posmod(int(_signs[i]) + (-1 if back else 1), LockSigns.SIGNS)
	Sfx.play("pickup", -18.0, 0.95 + 0.12 * float(int(_signs[i])))


## Кнопка ряда. Хост и одиночная игра решают сами, клиент шлёт команду окна (InvOp.NEURON).
func press_signs() -> void:
	if not _signs_on() or not _sign_ready():
		return
	var box: Chest = chest
	var code: int = LockSigns.code_of(_signs)
	if _sign_guest():
		_sign_wait = Time.get_ticks_msec() + NetLapse.TRY_MS + 100
		if Net.is_client():
			InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(box.cell), "act": Chest.ACT_TRY, "arg": code},
					func(_ok: bool, said: String) -> void: _sign_said(box, code, said))
			return
		_sign_said(box, code, box.try_lock(player, code))
		return
	var want: int = 0 if code == _lock_code() else code
	var fine: String = Chest.LOCK_ON if want > 0 else Chest.LOCK_OFF
	_lock_edit = false
	if Net.is_client():
		_row_send(Chest.ACT_LOCK, want, fine)
		return
	_row_said(box.set_lock(player, want), fine)


## Что вышло из попытки: подошло — сундук открыт, нет — эти значки больше не пробуем.
func _sign_said(box: Chest, code: int, said: String) -> void:
	if said == "" or chest != box:
		return
	if _row_good(said, Chest.LOCK_WRONG):
		_sign_no[code] = true
	var right: bool = _row_good(said, Chest.LOCK_RIGHT)
	if right:
		Sfx.play("coin", -8.0)
	else:
		Sfx.play("power", -14.0, 0.7)
	_feedback(Tr.shown(said), C_OK if right else C_WARN)
	queue_redraw()


func _sign_tip(kind: String, i: int) -> Array:
	var out: Array = []
	match kind:
		"sign":
			out.append(_line(Tr.s(String(LockSigns.NAMES[int(_signs[i])])), C_TEXT))
			out.append(_line(tr("Нажми — следующий значок"), C_HEAD))
		"sign_go":
			if _sign_guest():
				out.append(_line(Tr.f("Три места, на каждом один из четырёх значков: всего {n} варианта. Ошибка ничего не стоит.",
						{"n": LockSigns.CODES}), C_TEXT))
				out.append(_line(Tr.f("Проверено: {n}", {"n": _sign_no.size()}), C_DIM))
		"lock":
			var code: int = _lock_code()
			if code == 0:
				out.append(_line(tr("Сейчас сундук открыт всем. Поставь три значка — откроет его тот, кто их угадает."), C_TEXT))
				return out
			out.append(_line(Tr.f("Замок: {signs}. Скажи эти слова другу — или пусть угадывает.", {"signs": LockSigns.words(code)}), C_TEXT))
			var who: Array = NetLapse.lock_of(chest, player).get("who", [])
			if not who.is_empty():
				out.append(_line(Tr.f("Угадали: {who}. Сменишь значки — угадывать заново.", {"who": ", ".join(who)}), C_WARN))
	return out


# ---- Ящик червя: что носить червю

## Открыт ящик червя: под его ячейками — ряд «что носить» (RequestBox.asks).
func _asks_on() -> bool:
	return chest != null and chest is RequestBox


## Шаг ряда «что носить»: у пальца — крупная ячейка, с мышью — поменьше.
func _ask_step() -> float:
	return float(TOUCH_CELL) if UI.touch_on or lay() != Lay.DESK else 34.0


## Верх ячеек ряда (в окне): под сеткой сундука и кнопками, подпись ряда — на 6 px выше.
func _asks_y() -> float:
	match lay():
		Lay.WIDE:
			return _chest_end_y() + 24.0
		Lay.TALL:
			return _chest_end_y() + 28.0
	return _chest_end_y() + 44.0


func _asks_end_y() -> float:
	return _asks_y() + _ask_step()


## Ячейка вида груза k (WormPets.CARGO). Пустая — ящик червя не открыт.
func _ask_rect(k: int) -> Rect2:
	if not _asks_on():
		return Rect2()
	var c: float = _ask_step()
	return Rect2(_panel_pos() + Vector2(_chest_x() + float(k) * c, _asks_y()), Vector2(c - 4.0, c - 4.0))


# ---- Ящик заказа: что держать и сколько

## Открыт ящик заказа: под его ячейками — ряд «что держать» (OrderBox).
func _orders_on() -> bool:
	return chest != null and chest is OrderBox


## Под ячейками сундука есть ряд: «что носить» у ящика червя или «что держать» у ящика заказа.
func _row_on() -> bool:
	return _asks_on() or _orders_on()


## Ячейка заказа k (OrderBox.ROWS). Пустая — ящик заказа не открыт. Стоит там же, где ячейки
## груза у ящика червя.
func _order_rect(k: int) -> Rect2:
	if not _orders_on() or k < 0 or k >= OrderBox.ROWS:
		return Rect2()
	var c: float = _ask_step()
	return Rect2(_panel_pos() + Vector2(_chest_x() + float(k) * c, _asks_y()), Vector2(c - 4.0, c - 4.0))


## Кнопки числа у ряда: k = 0 — «−», 1 — «+». У ящика заказа — число выбранной ячейки, у
## ящика червя — сколько держать каждого груза. ПК: сразу за восемью ячейками ряда. У
## пальца и стоя: под столбиком кнопок сундука, на всю его ширину пополам.
func _num_rect(k: int) -> Rect2:
	if not _row_on():
		return Rect2()
	var o: Vector2 = _panel_pos()
	var h: float = _ask_step() - 4.0
	if lay() == Lay.DESK:
		var x: float = _chest_x() + float(WormPets.CARGO.size()) * _ask_step() + 6.0
		return Rect2(o + Vector2(x + float(k) * (NUM_W_DESK + 4.0), _asks_y()), Vector2(NUM_W_DESK, h))
	var bx: float = _chest_x() + CHEST_COLS * TOUCH_CELL + 8.0
	var w: float = floorf((_panel_size().x - bx - 16.0 - 4.0) * 0.5)
	return Rect2(o + Vector2(bx + float(k) * (w + 4.0), _asks_y()), Vector2(w, h))


## Ширина кнопки числа на ПК.
const NUM_W_DESK: float = 30.0


## Место между ячейками заказа и кнопками числа: что выбрано и сколько уже лежит.
func _order_info_rect() -> Rect2:
	if not _orders_on():
		return Rect2()
	var c: float = _ask_step()
	var x0: float = _chest_x() + float(OrderBox.ROWS) * c + 4.0
	var x1: float = _chest_x() + float(WormPets.CARGO.size()) * c - 4.0
	return Rect2(_panel_pos() + Vector2(x0, _asks_y()), Vector2(x1 - x0, c - 4.0))


## Низ блока сундука: ниже него — рюкзак (стоя) или рецепты (телефон лёжа).
func _chest_block_end() -> float:
	if chest == null:
		return _chest_grid_y() - 8.0
	if _row_on() and lay() != Lay.DESK:
		return _asks_end_y()
	if lay() == Lay.TALL:
		return _mark_full().end.y - _panel_pos().y
	return _chest_end_y() + _cargo_h()


## «Переложить»: тот же перенос стопки, что Shift+ЛКМ. Только у пальца и только при
## открытом сундуке — с мышью жест остаётся Shift+ЛКМ.
func _move_rect() -> Rect2:
	if not UI.touch_on or chest == null:
		return Rect2()
	return _chest_btn_rect(2)


## «Осмотр» — только у пальца, в шапке окна справа: с мышью подсказка по наведению, и
## прямоугольник пуст, клик его не ловит.
func _inspect_rect() -> Rect2:
	if not UI.touch_on:
		return Rect2()
	return Rect2(_panel_pos() + Vector2(_panel_size().x - 264.0, 6), Vector2(130, 44))


## «Закрыть»: у пальца — словом рядом с «осмотр», с мышью — «✕» в углу, как в журнале и
## тетради (сундук в мастерской открывают щелчком — щелчком же и закрывают). I / Esc — тоже.
func _close_rect() -> Rect2:
	if not UI.touch_on:
		return Rect2(_panel_pos() + Vector2(_panel_size().x - 12.0 - CLOSE_DESK, 5.0), Vector2(CLOSE_DESK, CLOSE_DESK))
	return Rect2(_panel_pos() + Vector2(_panel_size().x - 126.0, 6), Vector2(110, 44))


const CLOSE_DESK: float = 26.0


# ---- Навыки за рыбки
# Игра ребёнка 23.12.2026: за вечер 221 рыбка и ни одного нового навыка — страница навыков живёт в паузе,
# а её за час не открыли ни разу; рюкзак был открыт почти семь минут.

const SKILL_BTN_W: float = 330.0
const SKILL_BTN_DESK: float = 30.0
const SKILL_BTN_TOUCH: float = 44.0
## Уже — в шапке низкого окна кнопка занимает место заголовка.
const SKILL_BTN_MIN: float = 130.0
## Как часто открытое окно перечитывает кошелёк, мс: профиль — файл, а кадров много.
const SKILL_AGE_MS: int = 500

var _skill_at: int = -1000000
var _skill_fish: int = 0
var _skill_ready: bool = false
var _skill_left: bool = false


## Учат ли навыкам из этого окна: не в мастерской и не в главе, и герою есть чему учиться.
func skills_on() -> bool:
	if player == null or chest != null or Game.creative or Game.in_mission() or not UI.pause.can_pause():
		return false
	var now: int = Time.get_ticks_msec()
	if now - _skill_at >= SKILL_AGE_MS:
		_skill_at = now
		var have: Dictionary = Skills.load_profile()
		_skill_fish = Profile.read_fish(Skills.profile_path)
		var cheap: int = Skills.cheapest_next(have, WormPets.trips_of(player))
		_skill_ready = cheap > 0 and _skill_fish >= cheap
		_skill_left = false
		for s in Skills.LIST:
			if Skills.next_price(have, String(s["id"])) > 0:
				_skill_left = true
	return _skill_left


## Ряд под кнопки «Навыки» и «Разложить»: под сеткой рюкзака; стоя — справа от дуг; в низком окне
## телефона — в шапке (две кнопки там встают вместо заголовка).
func _bag_row() -> Rect2:
	var at: Vector2 = _panel_pos()
	var room: Vector2 = _panel_size()
	match lay():
		Lay.TALL:
			return Rect2(at + Vector2(290.0, room.y - 94.0), Vector2(room.x - 306.0, SKILL_BTN_TOUCH))
		Lay.WIDE:
			var y: float = _inv_end_y() + 8.0
			if y + SKILL_BTN_TOUCH <= room.y - 30.0:
				return Rect2(at + Vector2(16.0, y), Vector2(TOUCH_COLS * TOUCH_CELL - 4.0, SKILL_BTN_TOUCH))
			var x: float = 26.0 + _w(tr("РЮКЗАК И КРАФТ"), UI.FONT["body"])
			if _rec_x() - 10.0 - x < (SKILL_BTN_MIN if not (sort_on() and skills_on()) else SKILL_BTN_MIN * 2.0):
				x = 16.0   # длинное слово в низком окне — кнопка встаёт вместо заголовка
			return Rect2(at + Vector2(x, 6.0), Vector2(maxf(0.0, _rec_x() - 10.0 - x), SKILL_BTN_TOUCH))
	# Две кнопки — во всю сетку: «Разложить» под правым краем, стрелка вниз из любой колонки её находит.
	var grid: float = float(_cell() * Inventory.HOTBAR_MAX) - 4.0
	return Rect2(at + Vector2(16.0, _inv_end_y() + 8.0),
			Vector2(maxf(SKILL_BTN_W, grid) if sort_on() else SKILL_BTN_W, SKILL_BTN_DESK))


func _skills_rect() -> Rect2:
	if not skills_on():
		return Rect2()
	var row: Rect2 = _bag_row()
	if sort_on():
		row.size.x = maxf(0.0, row.size.x - _sort_w(row) - BAG_BTN_GAP)
	return row


## Подпись кнопки — самая полная из тех, что входят.
func _skills_label(r: Rect2) -> String:
	var star: String = "★ " if _skill_ready else ""
	for label in [Skills.menu_button_text(_skill_fish), Skills.menu_label()]:
		if _w(star + String(label), UI.FONT["small"]) <= r.size.x - 8.0:
			return star + String(label)
	return "★ %d" % _skill_fish


func _draw_skills() -> void:
	var r: Rect2 = _skills_rect()
	if not r.has_area():
		return
	_tag = "skills"
	_button(r, _skills_label(r), true)
	if _skill_ready:
		draw_rect(r, C_PICK, false, 2.0)


# ---- «Разложить» по сундукам рядом
# Та же игра: 43 открытия сундука, большинство на несколько секунд — донести найденное и закрыть.

const BAG_BTN_GAP: float = 8.0
const SORT_BTN_MIN: float = 96.0

var _sort_at: int = -1000000
var _sort_near: bool = false


## Есть ли куда раскладывать: открыт один рюкзак, а рядом свой сундук или ящик заказа.
func sort_on() -> bool:
	if player == null or chest != null or Game.creative:
		return false
	var now: int = Time.get_ticks_msec()
	if now - _sort_at >= SKILL_AGE_MS:
		_sort_at = now
		_sort_near = not InvOps.sort_homes(player).is_empty()
	return _sort_near


## Ширина кнопки: подпись целиком, но не больше половины ряда рядом с навыками.
func _sort_w(row: Rect2) -> float:
	var need: float = maxf(SORT_BTN_MIN, _w(tr("Разложить"), UI.FONT["small"]) + 20.0)
	return minf(need, floorf((row.size.x - BAG_BTN_GAP) * 0.5)) if skills_on() else row.size.x


func _sort_rect() -> Rect2:
	if not sort_on():
		return Rect2()
	var row: Rect2 = _bag_row()
	var w: float = _sort_w(row)
	return Rect2(row.end.x - w, row.position.y, w, row.size.y)


## Лежит ли в рюкзаке (не в хотбаре) хоть что-то: без этого кнопка бледная.
func _bag_full() -> bool:
	for i in range(player.inv.hotbar_size, player.inv.size):
		var s: ItemStack = player.inv.slots[i]
		if not s.is_empty() and not Balance.rented(s.id):
			return true
	return false


func _draw_sort() -> void:
	var r: Rect2 = _sort_rect()
	if not r.has_area():
		return
	_tag = "sort"
	_button(r, tr("Разложить"), _bag_full())


## Вещи рюкзака — по своим сундукам рядом (InvOps.sort_bag). Стопка из лапы сначала в рюкзак.
func sort_bag() -> int:
	if player == null or chest != null:
		return 0
	_return_held()
	if Net.is_client():   # СЕТЬ (ADR-002): команду выполняет хост
		InvOps.send(NetCodec.InvOp.PUT_ALL, {"cell": NetCodec.CELL_NONE}, _on_net_op.bind(-12.0))
		return 0
	return _op_feedback(InvOps.sort_bag(player), -12.0)


## Страница навыков поверх окна; «Назад» вернёт в рюкзак. id — на каком навыке встать.
func open_skills(id: String = "") -> void:
	UI.pause.show_skills(true, id, true)


func _draw_cross(r: Rect2) -> void:
	var over: bool = r.has_point(mouse_pos)
	draw_rect(r, Color(0.16, 0.24, 0.34) if over else Color(0.10, 0.12, 0.16))
	draw_rect(r, Color(0.4, 0.8, 1.0, 0.9) if over else Color(1, 1, 1, 0.2), false, 1.0)
	var at: Vector2 = r.get_center()
	draw_line(at - Vector2(6, 6), at + Vector2(6, 6), C_TITLE, 2.0)
	draw_line(at + Vector2(6, -6), at + Vector2(-6, 6), C_TITLE, 2.0)


# ---- Рюкзак

## Крупная ячейка телефона: 48 логических px, 6 колонок. ПК остаётся на INV_SLOT.
const TOUCH_CELL: int = 48
const TOUCH_COLS: int = 6


## Телефон лёжа: рюкзак — ровная сетка в 6 колонок, которую листает палец. На ПК и стоя
## сетка другая: ряд хотбара и ряды рюкзака по 10.
func _touch_grid() -> bool:
	return lay() == Lay.WIDE


func _touch_rows() -> int:
	if not _touch_grid() or player == null:
		return 0
	return int(ceil(float(player.inv.size) / float(TOUCH_COLS)))


## Сколько строк крупной сетки видно: всё место от подписи до нижней строки окна.
## Сундук теперь рядом, а не сверху, поэтому рюкзак виден целиком и с ним.
func _touch_vis_rows() -> int:
	var room: float = _panel_size().y - (_inv_y() + 6.0) - 36.0
	return maxi(1, mini(_touch_rows(), int(floor(room / float(TOUCH_CELL)))))


func _inv_max_scroll() -> int:
	return maxi(0, _touch_rows() - _touch_vis_rows())


## Шаг сетки рюкзака. ПК: от INV_SLOT в наименьшем окне до DESK_CELL_MAX в широком —
## рецептам при этом остаётся не меньше DESK_REC_MIN. У пальца и стоя — крупная ячейка.
## Окно 16:9 широкое, но невысокое: с открытым ящиком червя (под сундуком ещё ряд «что
## носить») нижний ряд рюкзака на крупном шаге наезжал на строку дуг. Шаг уступает по одному
## px, пока сетка не встанет над ней (_desk_fit).
func _cell() -> int:
	if lay() != Lay.DESK:
		return TOUCH_CELL
	if _cell_try > 0:
		return _cell_try
	var mode: int = 0 if chest == null else (2 if _row_on() else (3 if _cargo_row else 1))
	var slots: int = player.inv.size if player != null and player.inv != null else 0
	if _panel_size() == _cell_for and mode == _cell_mode and slots == _cell_slots:
		return _cell_val
	var c: int = clampi(int(floor((_panel_size().x - 36.0 - DESK_REC_MIN) / float(Inventory.HOTBAR_MAX))), INV_SLOT, DESK_CELL_MAX)
	while c > INV_SLOT and not _desk_fit(c):
		c -= 1
	_cell_for = _panel_size()
	_cell_mode = mode
	_cell_slots = slots
	_cell_val = c
	return c


const DESK_CELL_MAX: int = 44
const DESK_REC_MIN: float = 440.0
## Зазор между нижним рядом рюкзака и строкой дуг на ПК.
const GOAL_GAP: float = 4.0

## Шаг, который примеряет _desk_fit (0 — не примеряет), и то, для чего шаг уже подобран:
## размер окна, что открыто (ничего, сундук, ящик червя) и сколько ячеек у героя.
var _cell_try: int = 0
var _cell_for: Vector2 = Vector2(-1, -1)
var _cell_mode: int = -1
var _cell_slots: int = -1
var _cell_val: int = INV_SLOT


## ПК, сундук открыт: встаёт ли рюкзак на шаге c над строкой дуг. Считает той же раскладкой,
## что рисует окно, — с шагом c вместо нынешнего.
func _desk_fit(c: int) -> bool:
	if chest == null:
		return true
	_cell_try = c
	var end_y: float = _inv_end_y() - 4.0
	_cell_try = 0
	return end_y <= _goal_y() - float(UI.FONT["small"]) - GOAL_GAP


## Базовая линия строки дуг в окне (ПК и экран стоя): над строкой обратной связи.
func _goal_y() -> float:
	return _panel_size().y - (48.0 if chest != null else 44.0)


## Верх сетки инвентаря игрока (подпись «ВЫ» — на 6 px выше, ячейки — на 6 ниже).
## ПК: место сундука над ней есть всегда — без сундука там подсказка, как его открыть.
## Телефон лёжа: сразу под шапкой. Стоя: под шапкой или под блоком сундука.
func _inv_y() -> float:
	match lay():
		Lay.WIDE:
			return 70.0
		Lay.TALL:
			return 70.0 if chest == null else _chest_block_end() + 26.0
	# ПК. Сундук открыт: «ВЫ» — под кнопкой метки (у ящика червя — под рядом «что
	# носить»), на 6 px выше сетки. Закрыт — под подсказкой про сундук (она 158 px от 78).
	if _row_on():
		return _asks_end_y() + 26.0
	if chest != null:
		return _mark_full().end.y - _panel_pos().y + 30.0
	return 258.0 - _desk_up()


## Низ сетки рюкзака.
func _inv_end_y() -> float:
	if _touch_grid():
		return _inv_y() + 8.0 + float(_touch_vis_rows() * TOUCH_CELL)
	var n: int = player.inv.size if player != null and player.inv != null else Inventory.HOTBAR_MAX
	var rows: int = 1 + int(ceil(float(maxi(0, n - _hotbar_cols())) / float(Inventory.HOTBAR_MAX)))
	return _inv_y() + 6.0 + float(rows * _cell() + HOTBAR_GAP)


## Колонок в верхнем ряду — ровно хотбар; рюкзак всегда по 10 (#161).
func _hotbar_cols() -> int:
	if player == null or player.inv == null:
		return Inventory.HOTBAR_MAX
	return clampi(player.inv.hotbar_size, 1, Inventory.HOTBAR_MAX)


## Ячейка i инвентаря: верхний ряд — хотбар (hotbar_size ячеек), рюкзак ниже на HOTBAR_GAP
## рядами по 10. Индекс слота не меняется: ячейки 6…9 при хотбаре 6 — уже рюкзак.
func _inv_slot_rect(i: int) -> Rect2:
	if _touch_grid():
		var col_t: int = i % TOUCH_COLS
		var row_t: int = int(i / TOUCH_COLS) - _inv_scroll
		var y_t: float = _inv_y() + 6 + row_t * TOUCH_CELL
		return Rect2(_panel_pos() + Vector2(16 + col_t * TOUCH_CELL, y_t),
				Vector2(TOUCH_CELL - 4, TOUCH_CELL - 4))
	var cols: int = _hotbar_cols()
	var cell: int = _cell()
	var row: int = 0
	var col: int = i
	if i >= cols:
		var k: int = i - cols
		row = 1 + int(k / Inventory.HOTBAR_MAX)
		col = k % Inventory.HOTBAR_MAX
	var y: float = _inv_y() + 6 + row * cell + (HOTBAR_GAP if row > 0 else 0)
	return Rect2(_panel_pos() + Vector2(16 + col * cell, y), Vector2(cell - 4, cell - 4))


## Видимая ячейка телефона: прокрученные за край строки не ловят тап.
func _inv_slot_hit(i: int) -> bool:
	if not _touch_grid():
		return true
	var row_t: int = int(i / TOUCH_COLS) - _inv_scroll
	return row_t >= 0 and row_t < _touch_vis_rows()


# ---- Рецепты

## Левый край колонки рецептов.
func _rec_x() -> float:
	match lay():
		Lay.WIDE:
			return 16.0 + TOUCH_COLS * TOUCH_CELL + 24.0
		Lay.TALL:
			return 16.0
	return 20.0 + float(Inventory.HOTBAR_MAX * _cell())


## Ширина колонки рецептов: всё, что осталось до правого края окна.
func _rec_w() -> float:
	return _panel_size().x - _rec_x() - 16.0


## Верх первой строки рецептов (заголовок списка и полоса разделов — над ней).
func _rec_y() -> float:
	return _rec_top() + _cat_band()


## Где начинался бы список без полосы разделов: от этой линии считаются и его шапка, и
## сама полоса.
func _rec_top() -> float:
	match lay():
		Lay.WIDE:
			return 76.0 if chest == null else _chest_block_end() + 36.0
		Lay.TALL:
			return _inv_end_y() + 40.0
	# ПК: без полосы вкладок список начинается выше и в нём на строку больше.
	return 116.0 - _desk_up() - (10.0 if TABS.size() <= 1 else 0.0)


## Место под строками рецептов: подписи списка и нижние строки окна.
func _rec_foot() -> float:
	match lay():
		Lay.WIDE:
			return 48.0
		Lay.TALL:
			return 100.0
	# ПК с разделами: пояснение под списком («Руками сразу и без станка…») уступает место
	# полосе разделов — строк в списке остаётся столько же.
	return 102.0 - (34.0 if cats_on() else 0.0)


## Сколько строк рецептов видно: всё место между заголовком списка и подписями под ним.
## На ПК в наименьшем окне — RECIPE_ROWS. Телефон лёжа с открытым сундуком: под сундуком
## не помещается и двух строк — список скрыт, там строка-подсказка.
func recipe_rows() -> int:
	var n: int = int(floor((_panel_size().y - _rec_y() - _rec_foot()) / float(RECIPE_H)))
	if lay() == Lay.WIDE and chest != null and n < 2:
		return 0
	return maxi(1, n)


## Строка рецепта row (0…recipe_rows()-1) на экране.
func _recipe_row_rect(row: int) -> Rect2:
	return Rect2(_panel_pos() + Vector2(_rec_x(), _rec_y() + row * RECIPE_H), Vector2(_rec_w(), RECIPE_H - 6))


# ---- Разделы рецептов

## Разделы и рецепты выбранного — заново, только когда сменился список рецептов или раздел.
func _cats_sync() -> void:
	var all: Array = _recipes(String(STATIONS[station_tab]))
	var shot: bool = _shot_rows is Array
	# Список рецептов — один и тот же массив, пока герою не открылось новое (_check_cache).
	if is_same(all, _cats_src) and cat == _cats_cat and shot == _cats_shot:
		return
	_cat_n = {CraftCats.ALL: all.size()}
	for r in all:
		var c: int = _cat_of(r)
		_cat_n[c] = int(_cat_n.get(c, 0)) + 1
	# Рецепт, показанный и в другом разделе (CraftCats.ALSO: сундук в «Хозяйстве»), считается и
	# там — но раздела не создаёт: значок встаёт по своим рецептам раздела, как раньше.
	for r in all:
		for extra in _also_of(r):
			if _cat_n.has(int(extra)):
				_cat_n[int(extra)] = int(_cat_n[int(extra)]) + 1
	_cats = []
	if not shot and all.size() > CATS_FROM:
		for c in CraftCats.COUNT:
			if int(_cat_n.get(c, 0)) > 0:
				_cats.append(c)
		# «Сырьё» бывает только в каталоге мастерской: у рецептов такого раздела нет.
		if int(_cat_n.get(CraftCats.RAW, 0)) > 0:
			_cats.append(CraftCats.RAW)
		# «Всё» и один раздел — выбирать не из чего.
		if _cats.size() < 3:
			_cats = []
	# Раздел, которого среди показанных нет, выбрать нельзя. Разделов нет вовсе (рецептов
	# мало, кадр подставил свой список) — выбранный помним: listed() отдаёт тогда все.
	if not _cats.is_empty() and not _cats.has(cat):
		cat = CraftCats.ALL
	_listed = all
	if cat != CraftCats.ALL:
		_listed = []
		for r in all:
			if _cat_of(r) == cat or _also_of(r).has(cat):
				_listed.append(r)
	_cats_src = all
	_cats_cat = cat
	_cats_shot = shot


## Раздел строки списка: у рецепта — по предмету, у строки каталога мастерской — свой.
static func _cat_of(rec: Dictionary) -> int:
	return int(rec["cat"]) if rec.has("cat") else CraftCats.of(int(rec["out"]))


## Разделы, где строка показана ещё (CraftCats.ALSO): у рецепта и у строки каталога — по предмету.
static func _also_of(rec: Dictionary) -> Array:
	return CraftCats.also_of(int(rec["out"]))


## Есть ли над списком разделы: рецептов больше CATS_FROM, они хотя бы в двух разделах, и
## полосе есть место (_cats_fit).
func cats_on() -> bool:
	_cats_sync()
	return not _cats.is_empty() and _cats_fit()


## Телефон лёжа с открытым сундуком: списку под сундуком едва хватает места. Полоса
## разделов встаёт над ним, только если после неё останутся хотя бы две строки, — иначе
## разделы спрятали бы сам список (recipe_rows). Нет полосы — в списке все рецепты, а
## выбранный раздел окно помнит до закрытия сундука.
func _cats_fit() -> bool:
	if lay() != Lay.WIDE or chest == null:
		return true
	return _panel_size().y - _rec_top() - _rec_foot() - float(RECIPE_H) >= 2.0 * float(RECIPE_H)


## Разделы над списком по порядку: «Всё» и те, где открыт хоть один рецепт.
func cat_list() -> Array:
	return _cats.duplicate() if cats_on() else []


## Рецепты в списке на экране: все или выбранного раздела.
func listed() -> Array:
	return _listed if cats_on() else _cats_src


## Выбрать раздел: список — с начала. Ходят клавишами — выбран его первый рецепт: Enter или A
## сделает его сразу.
func set_cat(c: int) -> void:
	cat = c
	scroll = 0
	_cats_sync()
	pick = 0 if _pick_on and not listed().is_empty() else -1
	if String(focus.get("kind", "")) == "recipe":
		focus = {"kind": "recipe", "i": pick} if pick >= 0 else {}
	queue_redraw()


## Клавиши открытого окна (UI._input; крестовина геймпада приходит сюда же стрелками, A — Enter):
## стрелки ведут рамку (_focus_step) — по ячейкам сундука и рюкзака, кнопкам сундука, значкам
## разделов и строкам рецептов, куда нажали; Enter — то, на чём рамка, как клик (рецепт —
## сделать), Shift+Enter — переложить стопку (Shift+клик); PgUp и PgDn — соседний раздел. Раньше
## без мыши можно было только сделать рецепт, а вещь из сундука взять было нечем (ADR-032,
## § 2.10). true — клавиша окна, дальше её не отдавать.
func key(code: int) -> bool:
	match code:
		KEY_LEFT:
			return _focus_step(Vector2i.LEFT)
		KEY_RIGHT:
			return _focus_step(Vector2i.RIGHT)
		KEY_UP:
			return _focus_step(Vector2i.UP)
		KEY_DOWN:
			return _focus_step(Vector2i.DOWN)
		KEY_PAGEUP, KEY_PAGEDOWN:
			return _cat_step(-1 if code == KEY_PAGEUP else 1)
		KEY_ENTER, KEY_KP_ENTER:
			return _focus_press(false, Input.is_key_pressed(KEY_SHIFT))
	return false


## Выбор рецепта на step строк. Ничего не выбрано (или список сменился) — выбрана верхняя
## видимая строка. Список листается так, чтобы выбранная строка была видна.
func _pick_step(step: int) -> bool:
	var n: int = listed().size()
	var rows: int = recipe_rows()
	if n == 0 or rows <= 0:
		return false
	_pick_on = true
	var first: int = mini(scroll, _max_scroll())
	if pick < 0 or pick >= n:
		pick = first
	else:
		pick = clampi(pick + step, 0, n - 1)
	if pick < first:
		scroll = pick
	elif pick >= first + rows:
		scroll = pick - rows + 1
	scroll = clampi(scroll, 0, _max_scroll())
	focus = {"kind": "recipe", "i": pick}
	queue_redraw()
	return true


## Enter или A: сделать выбранный рецепт — то же, что клик по его строке (нехватка — строка
## «чего не хватает»). Ничего не выбрано — сначала выбор, без крафта.
func _pick_craft() -> bool:
	var list: Array = listed()
	if list.is_empty() or recipe_rows() <= 0:
		return false
	if pick < 0 or pick >= list.size():
		return _pick_step(0)
	_pick_on = true
	focus = {"kind": "recipe", "i": pick}
	_craft(list[pick])
	queue_redraw()
	return true


## Выбранный клавишами рецепт сейчас на экране (рамка, подсказка): {} — нет.
func picked_recipe() -> Dictionary:
	var list: Array = listed()
	if _focus_kind() != "recipe" or pick < 0 or pick >= list.size():
		return {}
	return list[pick]


# ---------------------------------------------------------------- РАМКА КЛАВИШ И КРЕСТОВИНЫ
# ADR-032, § 2.10: без мыши — рамка. Стрелки и крестовина ведут её туда, куда нажали; A и Enter —
# как клик, X — как правый клик (половина, «положить 1»), Y и Shift+Enter — как Shift+клик
# (переложить стопку в сундук или рюкзак). Сдвинули мышь — рамка гаснет (_gui_input).

## Вид того, на чём рамка; "" — рамки нет (мышь, окно только открыли).
func _focus_kind() -> String:
	return String(focus.get("kind", "")) if _pick_on else ""


## Рамка на ячейке сундука или рюкзака.
func focus_on_cell() -> bool:
	var kind: String = _focus_kind()
	return kind == "inv" or kind == "chest"


## Где на экране то, на что указывает f ({kind, i}). Пустой прямоугольник — этого сейчас нет:
## строка рецепта уехала из видимых, сундук закрыли, разделов не стало.
func _focus_rect(f: Dictionary) -> Rect2:
	var kind: String = String(f.get("kind", ""))
	var i: int = int(f.get("i", -1))
	var r: Rect2 = Rect2()
	match kind:
		"recipe":
			var first: int = mini(scroll, _max_scroll())
			if i >= first and i < first + recipe_rows() and i < listed().size():
				r = _recipe_row_rect(i - first)
		"cat":
			if cats_on() and recipe_rows() > 0 and i >= 0 and i < _cats.size():
				r = _cat_rect(i)
		"inv":
			if player != null and i >= 0 and i < player.inv.size and _inv_slot_hit(i):
				r = _inv_slot_rect(i)
		"skills":
			r = _skills_rect()
		"sort":
			r = _sort_rect()
		_:
			if chest == null:
				return Rect2()
			match kind:
				"chest":
					r = _chest_slot_rect(i) if i >= 0 and i < Chest.CAP else Rect2()
				"take_all":
					r = _take_all_rect()
				"put_all":
					r = _put_all_rect()
				"mark":
					r = _mark_rect()
				"stash":
					r = _stash_rect()
				"lock":
					r = _lock_rect()
				"sign":
					r = _sign_rect(i)
				"sign_go":
					r = _sign_go_rect()
				"sign_back":
					r = _sign_back_rect()
				"cargo":
					r = _cargo_rect()
				"ask":
					r = _ask_rect(i) if _asks_on() and i >= 0 and i < WormPets.CARGO.size() else Rect2()
				"order":
					r = _order_rect(i) if _orders_on() and i >= 0 and i < OrderBox.ROWS else Rect2()
				"num":
					r = _num_rect(i) if _row_on() and i >= 0 and i < 2 else Rect2()
	if not r.has_area() or not _pr.encloses(r):
		return Rect2()
	return r


## Всё, на что сейчас встаёт рамка: [{kind, i, rect}].
func _focus_targets() -> Array:
	var cand: Array = []
	if chest:
		for i in Chest.CAP:
			cand.append({"kind": "chest", "i": i})
		for kind in ["take_all", "put_all", "cargo", "mark", "lock", "stash"]:
			cand.append({"kind": kind, "i": 0})
		for k in LockSigns.PLACES:
			cand.append({"kind": "sign", "i": k})
		for kind in ["sign_go", "sign_back"]:
			cand.append({"kind": kind, "i": 0})
		for k in WormPets.CARGO.size():
			cand.append({"kind": "ask", "i": k})
		for k in OrderBox.ROWS:
			cand.append({"kind": "order", "i": k})
		for k in 2:
			cand.append({"kind": "num", "i": k})
	if player != null:
		for i in player.inv.size:
			cand.append({"kind": "inv", "i": i})
		cand.append({"kind": "skills", "i": 0})
		cand.append({"kind": "sort", "i": 0})
	for k in _cats.size():
		cand.append({"kind": "cat", "i": k})
	var first: int = mini(scroll, _max_scroll())
	for i in range(first, mini(listed().size(), first + recipe_rows())):
		cand.append({"kind": "recipe", "i": i})
	var out: Array = []
	for t in cand:
		var r: Rect2 = _focus_rect(t)
		if r.has_area():
			t["rect"] = r
			out.append(t)
	return out


## Поставить рамку на t. Значок раздела под рамкой — сразу выбранный раздел (как вкладка).
func _focus_set(t: Dictionary) -> void:
	_pick_on = true
	var kind: String = String(t["kind"])
	var i: int = int(t["i"])
	if kind == "cat" and i < _cats.size() and int(_cats[i]) != cat:
		set_cat(int(_cats[i]))
	if kind == "recipe":
		pick = i
	focus = {"kind": kind, "i": i}
	queue_redraw()


## Первое нажатие стрелки: ↑ ↓ → — к рецептам (верхняя видимая строка или та, по которой
## щёлкнули), ← — к ячейкам: открытого сундука, иначе к выбранной ячейке хотбара.
func _focus_start(dir: Vector2i) -> bool:
	if player == null:
		return false
	if dir.x >= 0 and not listed().is_empty() and recipe_rows() > 0:
		return _pick_step(dir.y)
	for t in [{"kind": "chest", "i": 0}, {"kind": "inv", "i": player.inv.selected}, {"kind": "inv", "i": 0}]:
		if (String(t["kind"]) != "chest" or chest != null) and _focus_rect(t).has_area():
			_focus_set(t)
			return true
	return false


## Рамка на шаг по стрелке: к ближайшему, что лежит в ту сторону. Мимо оси — вдвое дороже, так что
## по сетке ячеек рамка идёт по ряду и столбцу. По рецептам вверх и вниз — строка за строкой, и
## список листается за рамкой; с верхней строки ↑ — к значку выбранного раздела. За краем окна
## рамка стоит. true — стрелка окна (котик её не слышит).
func _focus_step(dir: Vector2i) -> bool:
	if player == null:
		return false
	var from: Rect2 = _focus_rect(focus) if _pick_on else Rect2()
	if not from.has_area():
		return _focus_start(dir)
	var kind: String = String(focus.get("kind", ""))
	var at: int = int(focus.get("i", -1))
	if kind == "recipe" and dir.y != 0 and (dir.y > 0 or at > 0):
		if dir.y > 0 and at >= listed().size() - 1:
			return true
		return _pick_step(dir.y)
	var best: Dictionary = {}
	var best_score: float = INF
	for t in _focus_targets():
		if String(t["kind"]) == kind and int(t["i"]) == at:
			continue
		if kind == "recipe" and dir.y < 0 and String(t["kind"]) != "cat":
			continue   # над списком — только полоса разделов, не сундук через всё окно
		var r: Rect2 = t["rect"]
		var d: Vector2 = r.get_center() - from.get_center()
		# Только то, что за краем рамки в эту сторону: значки разделов вровень с верхним рядом
		# сундука — не «выше» его, хотя их середина на пару точек выше.
		var c: Vector2 = r.get_center()
		if (dir.x > 0 and c.x <= from.end.x) or (dir.x < 0 and c.x >= from.position.x) \
				or (dir.y > 0 and c.y <= from.end.y) or (dir.y < 0 and c.y >= from.position.y):
			continue
		var gap: float = 0.0
		var side: float = 0.0
		var off: float = 0.0
		if dir.x != 0:
			gap = (r.position.x - from.end.x) if dir.x > 0 else (from.position.x - r.end.x)
			side = maxf(from.position.y, r.position.y) - minf(from.end.y, r.end.y)
			off = absf(d.y)
		else:
			gap = (r.position.y - from.end.y) if dir.y > 0 else (from.position.y - r.end.y)
			side = maxf(from.position.x, r.position.x) - minf(from.end.x, r.end.x)
			off = absf(d.x)
			# Список рецептов стоит сбоку: ↓ из правой колонки рюкзака — ниже по рюкзаку, а не в него.
			if String(t["kind"]) == "recipe" and kind != "cat" and side > 0.0:
				continue
		var score: float = maxf(gap, 0.0) + maxf(side, 0.0) * 2.0 + off * 0.01
		if score < best_score:
			best_score = score
			best = t
	if best.is_empty():
		return true
	if String(best["kind"]) == "cat" and kind != "cat" and _cats.has(cat):
		best = {"kind": "cat", "i": _cats.find(cat)}   # в полосу разделов — на выбранный
	_focus_set(best)
	return true


## A или Enter (right — X, правый клик; shift — Y или Shift+Enter, Shift+клик): то, на чём рамка,
## как клик мышью в его середину. Без рамки и на рецепте — сделать рецепт (_pick_craft). Правый и
## Shift-клик — только по ячейкам. true — нажатие окна.
func _focus_press(right: bool = false, shift: bool = false) -> bool:
	var kind: String = _focus_kind()
	var r: Rect2 = _focus_rect(focus) if kind != "" else Rect2()
	if kind == "" or kind == "recipe" or not r.has_area():
		return false if right or shift else _pick_craft()
	if kind == "cat":
		if right or shift:
			return false
		_focus_set(focus)
		return true
	if (right or shift) and not focus_on_cell():
		return false
	_click(r.get_center(), right, shift)
	queue_redraw()
	return true


## Кнопка геймпада в окне (UI._pad_button): пока рамка на ячейке, X — половина стопки (со стопкой
## в лапе — положить одну), Y — переложить стопку в сундук или рюкзак, как Shift+клик (со стопкой
## в лапе — ничего: окно от Y не закрывается и стопка не падает); LB и RB — соседний раздел
## рецептов. Рамка не на ячейке — X и Y прежние: закрыть окно, рюкзак. true — кнопка окна.
func pad_button(pad: int) -> bool:
	match pad:
		JOY_BUTTON_X:
			return focus_on_cell() and _focus_press(true, false)
		JOY_BUTTON_Y:
			if not focus_on_cell():
				return false
			if held.is_empty():
				_focus_press(false, true)
			return true
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			return _cat_step(-1 if pad == JOY_BUTTON_LEFT_SHOULDER else 1)
	return false


## Соседний раздел рецептов по кругу (LB и RB, PgUp и PgDn). Рамки не было — встаёт на первый
## рецепт раздела: A сделает его сразу; рамка на значке раздела — едет с ним. true — раздел сменился.
func _cat_step(step: int) -> bool:
	var cats: Array = cat_list()
	if cats.size() < 2:
		return false
	var was: String = _focus_kind()
	if was == "":
		_pick_on = true
		focus = {"kind": "recipe", "i": 0}
	set_cat(int(cats[posmod(maxi(0, cats.find(cat)) + step, cats.size())]))
	if was == "cat":
		focus = {"kind": "cat", "i": _cats.find(cat)}
	return true


## Рамка на ячейке, кнопке или значке раздела (рецепт рамку рисует сам, _draw_recipe).
func _draw_focus() -> void:
	var kind: String = _focus_kind()
	if kind == "" or kind == "recipe":
		return
	var r: Rect2 = _focus_rect(focus)
	if not r.has_area():
		return
	_tag = "focus"
	draw_rect(r.grow(2.0), C_PICK, false, 2.0)


## Строка под окном, когда играют геймпадом: что делают кнопки там, где сейчас рамка.
func _pad_parts() -> Array:
	match _focus_kind():
		"inv", "chest":
			return [tr("A — взять/положить"), tr("X — половина"), tr("Y — переложить"), tr("B — закрыть")]
		"recipe":
			return [tr("A — сделать"), tr("LB RB — раздел"), tr("B — закрыть")]
		"":
			return [tr("крестовина — ячейка или рецепт"), tr("A — сделать"), tr("LB RB — раздел"), tr("B — закрыть")]
	return [tr("A — нажать"), tr("крестовина — дальше"), tr("B — закрыть")]


## Телефон лёжа без сундука: разделы стоят в шапке окна, слева от «осмотр», и строк у списка
## не отнимают. Иначе — полосой над списком.
func _cats_in_head() -> bool:
	return lay() == Lay.WIDE and chest == null


## Высота полосы разделов над списком (0 — разделов нет или они в шапке окна). У пальца
## она ровно в строку рецепта: список теряет одну строку, не больше.
func _cat_band() -> float:
	if not cats_on() or _cats_in_head():
		return 0.0
	return CAT_DESK + 6.0 if lay() == Lay.DESK else float(RECIPE_H)


## Значок раздела номер k среди показанных (cat_list).
func _cat_rect(k: int) -> Rect2:
	var n: int = maxi(1, _cats.size())
	if _cats_in_head():
		# Место — от колонки рецептов до кнопки «осмотр»: на узком экране значки уже.
		var room: float = _panel_size().x - 264.0 - 12.0 - _rec_x()
		var w: float = clampf(floorf((room - CAT_GAP * float(n - 1)) / float(n)), 30.0, CAT_W_TOUCH)
		return Rect2(_panel_pos() + Vector2(_rec_x() + float(k) * (w + CAT_GAP), 6.0), Vector2(w, CAT_TOUCH))
	var desk: bool = lay() == Lay.DESK
	var size_k: Vector2 = Vector2(CAT_W_DESK, CAT_DESK) if desk else Vector2(CAT_W_TOUCH, CAT_TOUCH)
	# В мастерской разделов восемь: значки сжимаются, чтобы полоса не вышла за колонку списка.
	size_k.x = minf(size_k.x, floorf((_rec_w() - CAT_GAP * float(n - 1)) / float(n)))
	# Полоса — между подписями списка и его первой строкой.
	var y: float = _rec_y() - _cat_band() - (2.0 if desk else 6.0)
	return Rect2(_panel_pos() + Vector2(_rec_x() + float(k) * (size_k.x + CAT_GAP), y), size_k)


# ---------------------------------------------------------------- ПОДПИСИ

## Нарисовать строку от базовой линии pos. Строки держим уже разложенными
## (TextLine): у шрифта свой кэш раскладки всего на несколько десятков строк,
## а у панели их за кадр больше — без своего кэша каждая строка
## раскладывалась бы заново на каждом движении мыши.
func _str(pos: Vector2, text: String, fs: int, col: Color) -> void:
	var by_fs = _line_cache.get(fs)
	if by_fs == null:
		by_fs = {}
		_line_cache[fs] = by_fs
	var tl: TextLine = by_fs.get(text)
	if tl == null:
		if by_fs.size() > 1500:
			by_fs.clear()
		tl = TextLine.new()
		tl.add_string(text, _font, fs)
		by_fs[text] = tl
	tl.draw(get_canvas_item(), Vector2(pos.x, pos.y - tl.get_line_ascent()), col)


## Ширина строки кеглем fs. Панель перерисовывается на каждое движение мыши,
## а набор строк почти не меняется — ширины и переносы кэшируются (иначе
## замер panel_probe вырастал втрое).
func _w(text: String, fs: int) -> float:
	var by_fs = _width_cache.get(fs)
	if by_fs == null:
		by_fs = {}
		_width_cache[fs] = by_fs
	var w = by_fs.get(text)
	if w != null:
		return w
	if by_fs.size() > 2000:
		by_fs.clear()
	var v: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	by_fs[text] = v
	return v


## Строка, обрезанная с «…» до ширины max_w.
func _fit(text: String, max_w: float, fs: int) -> String:
	if max_w <= 0.0 or _w(text, fs) <= max_w:
		return text
	var lo: int = 0
	var hi: int = text.length()
	while lo < hi:
		var mid: int = (lo + hi + 1) / 2
		if _w(text.left(mid).strip_edges(false, true) + "…", fs) <= max_w:
			lo = mid
		else:
			hi = mid - 1
	return text.left(lo).strip_edges(false, true) + "…"


## Разбить текст на строки не шире max_w (по словам). max_lines > 0 — лишнее
## сворачивается в последнюю строку с «…».
func _wrap(text: String, max_w: float, fs: int, max_lines: int = 0) -> PackedStringArray:
	var key: String = "%d|%d|%d|%s" % [fs, int(max_w), max_lines, text]
	if _wrap_cache.has(key):
		return _wrap_cache[key]
	if _wrap_cache.size() > 500:
		_wrap_cache.clear()
	var out: PackedStringArray = PackedStringArray()
	var line: String = ""
	for word in text.split(" ", false):
		var cand: String = word if line == "" else line + " " + word
		if line != "" and _w(cand, fs) > max_w:
			out.append(line)
			line = word
		else:
			line = cand
	if line != "":
		out.append(line)
	if max_lines > 0 and out.size() > max_lines:
		var rest: String = " ".join(out.slice(max_lines - 1))
		out = out.slice(0, max_lines - 1)
		out.append(_fit(rest, max_w, fs))
	_wrap_cache[key] = out
	return out


## Подпись в одну строку не шире max_w (длиннее — обрезается с «…»).
## box — рамка, в которую подпись обязана влезть (для аудита); пустая —
## сама строка шириной max_w. Возвращает ширину нарисованного.
func _text(pos: Vector2, text: String, max_w: float, fs: int, col: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, box: Rect2 = Rect2()) -> float:
	var s: String = text
	var w: float = _w(text, fs)
	if max_w > 0.0 and w > max_w:
		s = _fit(text, max_w, fs)
		w = _w(s, fs)
	var x: float = pos.x
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		x = pos.x + max_w - w
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		x = pos.x + (max_w - w) * 0.5
	_str(Vector2(x, pos.y), s, fs, col)
	if text_audit != null:
		# «Чернила» строки: от верха заглавных до хвостиков букв.
		var ink: Rect2 = Rect2(x, pos.y - float(fs) * 0.72, w, float(fs) * 0.92)
		var b: Rect2 = box
		if not b.has_area():
			b = Rect2(pos.x, ink.position.y, max_w, ink.size.y)
		text_audit.append({"text": s, "full": text, "rect": ink, "box": b, "tag": _tag})
	return w


func _icon(id: int, r: Rect2, mod: Color = Color(1, 1, 1, 1)) -> void:
	var tex: ImageTexture = DB.item_texture(id)
	if tex:
		draw_texture_rect(tex, r, false, mod)


# ---------------------------------------------------------------- РИСОВАНИЕ

func _draw() -> void:
	if player == null:
		return
	if _font == null:
		_font = ThemeDB.fallback_font
	if not _hand_from.is_empty():   # СЕТЬ (ADR-002): рука клиента против свежего содержимого
		_net_check_hand()
	if text_audit != null:
		text_audit.clear()     ## аудит — только последний кадр
	_count_inventory()
	_cargo_sync()   # у клиента содержимое сундука приходит уже в открытое окно
	var origin: Vector2 = _panel_pos()
	# Окно на весь экран: мир за ним гаснет, чтобы узкие поля по краям не отвлекали.
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, Color(0.06, 0.07, 0.10, 1.0))
	draw_rect(_pr, Color(0.35, 0.55, 0.75, 0.8), false, 2.0)
	_scan_stations()
	_tag = "panel"
	if not _skills_rect().has_point(origin + Vector2(20.0, 30.0)) \
			and not _sort_rect().has_point(origin + Vector2(20.0, 30.0)):
		_text(origin + Vector2(16, 26.0 if _lay == Lay.DESK else 34.0), tr("РЮКЗАК И КРАФТ"), 360, UI.FONT["body"], C_TITLE)
	if UI.touch_on:
		# Стопка в руке: осматривать нечем — на этом месте «бросить» (другу в лапы).
		if held.is_empty():
			_button(_inspect_rect(), tr("осмотр"), not _inspect.is_empty())
		else:
			_button(_inspect_rect(), tr("бросить"), true)
		_button(_close_rect(), tr("закрыть"), true)
	else:
		_draw_cross(_close_rect())

	# ---- Вкладки -------------------------------------------------------------
	# Одна вкладка («Крафт») не рисуется: выбирать нечего, а на телефоне она
	# налезала на «осмотр» и подпись «ВЫ» (отзыв: «артефакты в инвентаре»).
	_tag = "tabs"
	for i in (TABS.size() if TABS.size() > 1 else 0):
		var r: Rect2 = _tab_rect(i)
		var active: bool = (station_tab == i)
		draw_rect(r, Color(0.16, 0.24, 0.34) if active else Color(0.10, 0.12, 0.16))
		draw_rect(r, Color(0.4, 0.8, 1.0, 0.9) if active else Color(1, 1, 1, 0.2), false, 1.0)
		_text(r.position + Vector2(10, 20), tr(String(TABS[i])), r.size.x - 30, UI.FONT["small"],
				Color(1, 1, 1) if active else Color(0.7, 0.75, 0.85), HORIZONTAL_ALIGNMENT_LEFT, r)
	if not _shot_list_only:
		_draw_chest(origin)
		_draw_inventory(origin)
		_draw_skills()
		_draw_sort()

	# ---- Рецепты -------------------------------------------------------------
	_draw_recipes(origin.x + _rec_x(), origin)

	if not _shot_list_only:
		_draw_bottom(origin)
	_draw_focus()
	_draw_held()
	_draw_tooltip()
	_tag = ""


## Подпись кнопки метки. Чужой и капсульный сундук говорят, почему нельзя.
func _mark_label() -> String:
	if _mark_here():
		return tr("Это метка базы")
	if _mark_camp():
		return tr("Сундук лагеря меткой не становится")
	if _neighbour() != null:
		return tr("Сундук соседа меткой не становится")
	if _mark_foreign():
		return tr("Чужой — метку ставит хозяин")
	return tr("Сделать меткой базы")


## Подпись кнопки метки, какой она входит в кнопку. В шапке окна телефона лёжа (MARK_W) причина
## целиком не помещается и обрывалась: «Сундук соседа меткой не ста…». Там — её короткая форма,
## а полная остаётся подсказкой по тапу (_tip, «mark»).
func _mark_shown() -> String:
	var full: String = _mark_label()
	if _mark_camp() or _neighbour() != null:
		return _btn_label(_mark_rect(), full, tr("Меткой не станет"))
	if _mark_foreign() and not _mark_here():
		return _btn_label(_mark_rect(), full, tr("Метку ставит хозяин"))
	return _btn_label(_mark_rect(), full, tr("Метка базы"))


## Подпись label кнопки r — или короткая short, если полная в кнопку не входит: обрезанная с
## «…» подпись хуже короткой.
func _btn_label(r: Rect2, label: String, short: String) -> String:
	return label if not r.has_area() or _w(label, UI.FONT["small"]) <= r.size.x - 8.0 else short


## Кнопка жива только у своего сундука, который ещё не метка.
func _mark_enabled() -> bool:
	return chest != null and not _mark_here() and not _mark_foreign() and not _mark_camp() and _neighbour() == null


func _mark_here() -> bool:
	if chest == null or not Game.has_method("base_mark_cell"):
		return false
	return Game.get("base_mark_set") == true and Game.base_mark_cell() == chest.cell


func _mark_camp() -> bool:
	return chest != null and chest.cell == World.camp_chest_cell


func _mark_foreign() -> bool:
	if chest == null:
		return false
	var uid: int = int(player.net_uid) if player != null and player.get("net_uid") != null else 0
	if chest is Chest:
		return not (chest as Chest).owned_by(uid)
	var owner: int = int(chest.get("owner_uid"))
	return owner >= 0 and owner != uid


## Хвосты заголовка своего сундука: как забрать его с собой. На телефоне иначе не узнать,
## почему у сундука с вещами нет кнопки «Забрать» (отзыв владельца, декабрь 2026).
const CHEST_TAILS: PackedStringArray = [" · пустой можно забрать с собой", " · пустой можно забрать"]   # i18n: таблица
## Хвосты заголовка сундука с замочком (Chest.stash): что замочек значит — первым, раньше хвоста
## про забор.
const STASH_TAILS: PackedStringArray = [" · с замочком: хозяйство его не трогает", " · с замочком"]   # i18n: таблица
## Хвосты своего сундука в мире сервера: под замком со значками и без замка.
const LOCK_TAILS: PackedStringArray = [" · под замком со значками", " · под замком"]   # i18n: таблица
const OPEN_TAILS: PackedStringArray = [" · открыт всем: поставь значки", " · открыт всем"]   # i18n: таблица


## Заголовок над сеткой сундука. Своему сундуку и ящику червя (не тайнику руины, не
## сундуку лагеря и не чужому) — с хвостом про забор, если хвост влезает в строку.
func _chest_caption() -> String:
	if _chest_locked():
		if _font == null:
			_font = ThemeDB.fallback_font
		var tails: Array = [tr(" · заперт: хозяина нет в мире"), tr(" · заперт")]
		if not (chest as Chest).owner_away():
			tails = [tr(" · заперт: чужой сундук"), tr(" · заперт")]   # хозяин в мире — сундук всё равно чужой (Ф1)
		if _neighbour() != null:
			tails = [tr(" · положить можно, взять — только своё"), tr(" · взять — только своё")]
		elif _sign_guest():
			tails = [tr(" · замок: угадай три значка"), tr(" · замок")]
		for tail in tails:
			if _w(_chest_title + String(tail), UI.FONT["small"]) <= maxf(300.0, _chest_w()):
				return _chest_title + String(tail)
		return _chest_title
	var hung_tails: PackedStringArray = []
	if chest is Chest and (chest as Chest).stash:
		hung_tails = STASH_TAILS
	elif _lock_shown():
		hung_tails = LOCK_TAILS if (chest as Chest).sign_lock() else OPEN_TAILS
	if not hung_tails.is_empty():
		if _font == null:
			_font = ThemeDB.fallback_font
		for tail in hung_tails:
			var hung: String = tr(String(tail))
			if _w(_chest_title + hung, UI.FONT["small"]) <= maxf(300.0, _chest_w()):
				return _chest_title + hung
		return _chest_title
	if chest == null or not (chest is Chest) or bool(chest.permanent) or _mark_camp() or _mark_foreign() \
			or String((chest as Chest).pickup_denied()) != "":
		return _chest_title
	if _font == null:
		_font = ThemeDB.fallback_font
	var room: float = maxf(300.0, _chest_w())
	for tail in CHEST_TAILS:
		var said: String = tr(String(tail))
		if _w(_chest_title + said, UI.FONT["small"]) <= room:
			return _chest_title + said
	return _chest_title


func _draw_chest(origin: Vector2) -> void:
	_tag = "chest"
	if chest == null and _lay != Lay.DESK:
		return   # телефон и экран стоя: подсказка про сундук — в нижней строке, место — рюкзаку
	if chest == null:
		# Место сундука: подсказка, как его открыть.
		var up: float = _desk_up()
		var box: Rect2 = Rect2(origin + Vector2(16, 78 - up), Vector2(_chest_w(), 158))
		var tw: float = box.size.x - 24.0
		draw_rect(box, Color(0.08, 0.09, 0.12, 0.6))
		draw_rect(box, Color(1, 1, 1, 0.08), false, 1.0)
		_text(origin + Vector2(28, 108 - up), tr("СУНДУК НЕ ОТКРЫТ"), tw, UI.FONT["small"], Color(C_CHEST, 0.7),
				HORIZONTAL_ALIGNMENT_LEFT, box)
		var y: float = 132.0 - up
		var hint: String = tr("Подойди к сундуку или тайнику руины и нажми E — его ячейки появятся здесь. ")
		hint += tr("«переложить» переносит стопку.") if UI.touch_on else tr("Shift+ЛКМ перекладывает стопку между сундуком и рюкзаком.")
		for line in _wrap(hint, tw, UI.FONT["small"], 5):
			_text(origin + Vector2(28, y), line, tw, UI.FONT["small"], C_DIM, HORIZONTAL_ALIGNMENT_LEFT, box)
			y += 18.0
		return
	_text(origin + Vector2(_chest_x(), _chest_grid_y() - 8.0), _chest_caption(), maxf(300.0, _chest_w()),
			UI.FONT["small"], C_CHEST)
	var locked: bool = _chest_locked()
	var mine_marks: Array = chest_mine_marks()
	for i in Chest.CAP:
		var shown: ItemStack = _shown(chest.slots, NetCodec.Box.CHEST, i)
		_draw_slot(_chest_slot_rect(i), shown, false)
		# Запертый сундук (чужой: хозяин в мире или нет): вещи видно, но взять нельзя — на них замочек.
		# Пустые ячейки без него: положить можно. В сундуке соседа то, что числится за героем, —
		# с лапкой, а не с замком: это вернёт «Забрать своё».
		if locked and not shown.is_empty():
			if int(mine_marks[i]) > 0:
				_draw_cell_mine(_chest_slot_rect(i), int(mine_marks[i]), int(mine_marks[i]) < shown.count)
			else:
				_draw_cell_lock(_chest_slot_rect(i))
	var has_chest: bool = false
	for s in chest.slots:
		if not s.is_empty():
			has_chest = true
			break
	var has_pack: bool = false
	for i in range(player.inv.hotbar_size, player.inv.size):
		if not player.inv.slots[i].is_empty():
			has_pack = true
			break
	var short: bool = _lay != Lay.DESK
	# Сундук соседа: взять из него можно только своё — кнопка так и называется и работает.
	var mine: bool = _neighbour() != null
	var take_label: String = tr("Забрать") if short else tr("Забрать всё")
	if mine:
		# «Своё» — только там, где полная подпись в кнопку не входит: на телефоне лёжа кнопка
		# широкая, и «Забрать своё» ребёнку понятнее одного слова.
		take_label = _btn_label(_take_all_rect(), tr("Забрать своё"), tr("Своё"))
	_button(_take_all_rect(), take_label, has_chest and (mine or not locked))
	_button(_put_all_rect(), tr("Сложить") if short else tr("Сложить всё"), has_pack)
	if _mark_rect().has_area():
		_button(_mark_rect(), _mark_shown(), _mark_enabled())
	if _cargo_rect().has_area():
		_draw_cargo(_cargo_rect())
	if _stash_rect().has_area():
		_draw_stash(_stash_rect())
	if _lock_rect().has_area():
		_draw_signs_button(_lock_rect())
	if _signs_on():
		_draw_signs()
	if UI.touch_on:
		_button(_move_rect(), tr("переложить"), _quick_latch)
	if _asks_on():
		_draw_asks(origin)
	elif _orders_on():
		_draw_orders(origin)


## Кнопка «Груз на склад»: жёлтая, когда отсюда закрывается целая строка груза, — сюда и привела карточка
## «Отправь груз на склад». Игра ребёнка 25.12.2026: карточка звала семь раз за вечер, сундук он открыл
## два десятка раз, а синей кнопки среди таких же не заметил.
func _draw_cargo(r: Rect2) -> void:
	var live: bool = _cargo_list() != ""
	if not live or not Game.voyage.cargo_closes(chest as Chest):
		_button(r, _cargo_label(), live)
		return
	draw_rect(r, C_CHEST.lightened(0.25) if r.has_point(mouse_pos) else C_CHEST)
	draw_rect(r, C_TEXT, false, 1.0)
	var fs: int = UI.FONT["small"]
	var base_y: float = 16.0 if r.size.y < 30.0 else floorf(r.size.y * 0.5 + float(fs) * 0.35)
	_text(r.position + Vector2(4, base_y), _cargo_label(), r.size.x - 8, fs, C_ON_GOLD, HORIZONTAL_ALIGNMENT_CENTER, r)


## Кнопка замочка: значок замка — закрытый латунный, когда замочек висит, открытый серый — когда
## нет; на ПК и стоя рядом подпись. Висит — кнопка и рамка тёплые, как выбранная ячейка ряда.
func _draw_stash(r: Rect2) -> void:
	var on: bool = (chest as Chest).stash
	var hot: bool = r.has_point(mouse_pos)
	var fill: Color = C_ASK_ON if on else (Color(0.14, 0.26, 0.34) if hot else Color(0.11, 0.18, 0.24))
	draw_rect(r, fill)
	draw_rect(r, Color(Chest.C_STASH, 0.95) if on else Color(0.45, 0.8, 1.0, 0.7), false, 1.0)
	var col: Color = Chest.C_STASH if on else Color(0.72, 0.77, 0.86)
	var label: String = tr("Замочек") if r.size.x > STASH_W_WIDE + 1.0 else ""
	var fs: int = UI.FONT["small"]
	var gap: float = 6.0 if label != "" else 0.0
	var text_w: float = minf(_w(label, fs), r.size.x - STASH_ICON.x - gap - 12.0) if label != "" else 0.0
	var x0: float = r.position.x + floorf((r.size.x - STASH_ICON.x - gap - text_w) * 0.5)
	var top: float = r.position.y + floorf((r.size.y - STASH_ICON.y) * 0.5) + 1.0
	_draw_stash_icon(Vector2(x0, top), on, col)
	if label != "":
		var base_y: float = 16.0 if r.size.y < 30.0 else floorf(r.size.y * 0.5 + float(fs) * 0.35)
		_text(Vector2(x0 + STASH_ICON.x + gap, r.position.y + base_y), label, text_w + 1.0, fs, C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, r)


## Значок замка на кнопке (STASH_ICON, at — левый верхний угол): корпус с замочной скважиной и
## дужка — закрытая (on) или поднятая, с отпущенным левым концом.
const STASH_ICON: Vector2 = Vector2(12, 14)


func _draw_stash_icon(at: Vector2, on: bool, col: Color) -> void:
	var c: Vector2 = at.round()
	draw_rect(Rect2(c + Vector2(0, 6), Vector2(12, 8)), col)
	draw_rect(Rect2(c + Vector2(5, 8), Vector2(2, 3)), Color(0.08, 0.08, 0.1))
	if on:
		draw_rect(Rect2(c + Vector2(2, 0), Vector2(8, 2)), col)
		draw_rect(Rect2(c + Vector2(2, 2), Vector2(2, 4)), col)
		draw_rect(Rect2(c + Vector2(8, 2), Vector2(2, 4)), col)
	else:
		draw_rect(Rect2(c + Vector2(2, -3), Vector2(8, 2)), col)
		draw_rect(Rect2(c + Vector2(2, -1), Vector2(2, 3)), col)
		draw_rect(Rect2(c + Vector2(8, -1), Vector2(2, 7)), col)


## Начало ответа ящика, когда всё получилось (_row_said): ящик червя — «Червь носит…»,
## ящик заказа — «Заказ…». Ответ — на языке игрока, поэтому сверяем и с переводом.
const OK_ASK: String = "Червь носит"   # i18n: таблица
const OK_ORDER: String = "Заказ"   # i18n: таблица
## Подпись ряда «что носить» ящика червя: за тире — выделенный груз и сколько его держать.
# TRANSLATORS: подпись ряда в окне ящика червя: «ЧТО НОСИТЬ ЧЕРВЮ — уголь: до 20» или «… — песок: без предела»
const ASKS_CAPTION: String = "ЧТО НОСИТЬ ЧЕРВЮ — %s: %s"   # i18n: таблица
## Подпись ряда «что держать» ящика заказа.
const ORDERS_CAPTION: String = "ЧТО ДЕРЖАТЬ — вещь из рюкзака и число"   # i18n: таблица
const C_ASK_ON: Color = Color(0.20, 0.17, 0.08, 0.96)
const C_ASK_OFF: Color = Color(0.08, 0.09, 0.12, 0.92)
## Автоматическая строка ящика заказа (припас для мастера рядом, OrderBox.derive): ячейка
## голубоватая, число — голубое: строку дописал ящик, а не хозяин.
const C_AUTO_ON: Color = Color(0.07, 0.15, 0.21, 0.96)
const C_AUTO: Color = Color(0.56, 0.84, 1.0)


## Ряд «что носить»: все виды груза червя. Выбранные — в золотой рамке с галочкой; тот, за
## которым пойдёт следующий рейс, помечен уголком; у груза с числом «держать» оно в левом нижнем
## углу. Выделенный груз — в белой рамке: его число меняют «−» и «+», подпись ряда называет его.
## Груз, на который червю не хватает снаряжения, — тусклый, с замочком: тап по нему говорит,
## что для него нужно.
func _draw_asks(origin: Vector2) -> void:
	_tag = "chest"
	var box: RequestBox = chest
	# Ящик хозяина, которого нет в мире: что он выбрал — видно, поменять нельзя. Ряд притушен,
	# кнопки числа выключены.
	var shut: bool = _chest_locked()
	var focus: int = ask_focus()
	var keep: int = box.keep_of(focus)
	_text(origin + Vector2(_chest_x(), _asks_y() - 6.0), tr(ASKS_CAPTION) % [Tr.lower(Tr.s(DB.item_name(int(WormPets.CARGO[focus][0])))),
			box.keep_text(focus)], maxf(300.0, _chest_w()), UI.FONT["small"], C_CHEST)
	_button(_num_rect(0), "−", keep > 0 and not shut)
	_button(_num_rect(1), "+", keep < RequestBox.KEEP_STEPS[RequestBox.KEEP_STEPS.size() - 1] and not shut)
	for k in WormPets.CARGO.size():
		var r: Rect2 = _ask_rect(k)
		var on: bool = box.asked(k)
		var locked: bool = not on and box.gear_missing_for(k) > 0
		draw_rect(r, C_ASK_ON if on else C_ASK_OFF)
		_icon(int(WormPets.CARGO[k][0]), r.grow(-4.0), Color(1, 1, 1, 0.35) if locked else Color(1, 1, 1, 1.0 if on else 0.8))
		if locked:
			_draw_lock(r)
		elif shut:
			draw_rect(r.grow(-1.0), Color(0.03, 0.04, 0.07, 0.42))
		draw_rect(r, C_CHEST if on else Color(1, 1, 1, 0.16), false, 2.0 if on else 1.0)
		if on:
			# Галочка в правом нижнем углу.
			var c: Vector2 = (r.end - Vector2(11.0, 10.0)).round()
			draw_rect(Rect2(c, Vector2(9.0, 8.0)), Color(0.05, 0.06, 0.08, 0.85))
			draw_rect(Rect2(c + Vector2(1, 4), Vector2(2, 2)), C_OK)
			draw_rect(Rect2(c + Vector2(3, 5), Vector2(2, 2)), C_OK)
			draw_rect(Rect2(c + Vector2(5, 3), Vector2(2, 2)), C_OK)
			draw_rect(Rect2(c + Vector2(6, 1), Vector2(2, 2)), C_OK)
			if box.ask_count() > 1 and k == posmod(box.dir, WormPets.CARGO.size()):
				# Следующий рейс — за этим грузом: уголок слева сверху.
				draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(6, 2)), C_CHEST)
				draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(2, 6)), C_CHEST)
			if box.keep_of(k) > 0:
				# Сколько держать — в левом нижнем углу, как счёт стопки.
				var num: String = str(box.keep_of(k))
				var nw: float = _w(num, UI.FONT["small"])
				draw_rect(Rect2(r.position.x + 2.0, r.end.y - 14.0, nw + 3.0, 13.0), Color(0.05, 0.06, 0.08, 0.85))
				_str(Vector2(r.position.x + 3.0, r.end.y - 3.0), num, UI.FONT["small"], C_TEXT)
			if k == focus:
				# Выделенный груз: его число меняют «−» и «+».
				draw_rect(r.grow(1.0), Color(1.0, 1.0, 1.0, 0.9), false, 2.0)


## Ряд «что держать» ящика заказа: ячейки заказов (значок вещи и число), между ними и
## кнопками числа — что выбрано и сколько уже лежит. Выбранная ячейка — в золотой рамке:
## её число меняют «−» и «+».
func _draw_orders(origin: Vector2) -> void:
	_tag = "chest"
	var box: OrderBox = chest
	_text(origin + Vector2(_chest_x(), _asks_y() - 6.0), tr(ORDERS_CAPTION), maxf(300.0, _chest_w()), UI.FONT["small"], C_CHEST)
	# Ящик хозяина, которого нет в мире: заказы видно, поменять нельзя — ряд притушен.
	var shut: bool = _chest_locked()
	var sel: int = clampi(_order_sel, 0, OrderBox.ROWS - 1)
	for k in OrderBox.ROWS:
		var r: Rect2 = _order_rect(k)
		var id: int = box.want_id[k]
		var on: bool = id != IDs.I.NONE
		var auto: bool = box.auto_at(k)
		draw_rect(r, (C_AUTO_ON if auto else C_ASK_ON) if on else C_ASK_OFF)
		if on:
			_icon(id, r.grow(-4.0))
			# Число заказа — в правом нижнем углу, как счёт стопки; у автоматической строки — голубое.
			var num: String = str(box.want_n[k])
			var nw: float = _w(num, UI.FONT["small"])
			draw_rect(Rect2(r.end.x - nw - 4.0, r.end.y - 14.0, nw + 3.0, 13.0), Color(0.05, 0.06, 0.08, 0.85))
			_str(Vector2(r.end.x - nw - 2.0, r.end.y - 3.0), num, UI.FONT["small"],
					C_OK if box.have(id) >= box.want_n[k] else (C_AUTO if auto else C_TEXT))
		else:
			# Пустая ячейка: плюсик — сюда кладут образец.
			var c: Vector2 = r.get_center().round()
			draw_rect(Rect2(c + Vector2(-4, -1), Vector2(8, 2)), Color(1, 1, 1, 0.28))
			draw_rect(Rect2(c + Vector2(-1, -4), Vector2(2, 8)), Color(1, 1, 1, 0.28))
		var picked: bool = k == sel and on
		draw_rect(r, C_CHEST if picked else Color(1, 1, 1, 0.45 if r.has_point(mouse_pos) and not shut else 0.16), false,
				2.0 if picked else 1.0)
		if shut:
			draw_rect(r.grow(-1.0), Color(0.03, 0.04, 0.07, 0.42))
	var info: Rect2 = _order_info_rect()
	var sel_id: int = box.want_id[sel]
	if sel_id != IDs.I.NONE:
		var lying: int = box.have(sel_id)
		var auto_sel: bool = box.auto_at(sel)
		_text(info.position + Vector2(0.0, floorf(info.size.y * 0.5) - 3.0), Tr.s(DB.item_name(sel_id)), info.size.x, UI.FONT["small"],
				C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, info)
		var have_line: String = (tr("мастеру: %d из %d") if auto_sel else tr("есть %d из %d")) % [lying, box.want_n[sel]]
		_text(info.position + Vector2(0.0, floorf(info.size.y * 0.5) + 12.0), have_line,
				info.size.x, UI.FONT["small"], C_OK if lying >= box.want_n[sel] else (C_AUTO if auto_sel else C_DIM),
				HORIZONTAL_ALIGNMENT_LEFT, info)
	else:
		var y: float = floorf(info.size.y * 0.5) - 3.0
		# Запертый ящик: образец положить нельзя — и подсказка про это молчит.
		for line in _wrap(tr("Заказы хозяина: менять нельзя") if shut else tr("Нажми на ячейку — выбери вещь"), info.size.x,
				UI.FONT["small"], 2):
			_text(info.position + Vector2(0.0, y), line, info.size.x, UI.FONT["small"], C_DIM, HORIZONTAL_ALIGNMENT_LEFT, info)
			y += 15.0
	_button(_num_rect(0), "−", sel_id != IDs.I.NONE and not shut)
	_button(_num_rect(1), "+", sel_id != IDs.I.NONE and box.want_n[sel] < OrderBox.MAX_COUNT and not shut)


## Запертая ячейка («Большой рюкзак»): тёмная, с замочком. Что там лежит (старое
## сохранение) — видно сквозь затемнение, забрать можно.
func _draw_lock(r: Rect2) -> void:
	draw_rect(r, Color(0.02, 0.02, 0.04, 0.62))
	var c: Vector2 = (r.get_center() - Vector2(4, 4)).round()
	var lock: Color = Color(0.62, 0.66, 0.74, 0.85)
	draw_rect(Rect2(c + Vector2(2, 0), Vector2(4, 1)), lock)
	draw_rect(Rect2(c + Vector2(1, 1), Vector2(1, 3)), lock)
	draw_rect(Rect2(c + Vector2(6, 1), Vector2(1, 3)), lock)
	draw_rect(Rect2(c + Vector2(0, 4), Vector2(8, 5)), lock)
	draw_rect(Rect2(c + Vector2(3, 6), Vector2(2, 2)), Color(0.08, 0.08, 0.1))


## Сколько в каждой ячейке открытого сундука соседа числится за героем этого экрана: массив
## Chest.CAP чисел (0 — ячейка соседа). Своё раскладывается по ячейкам с этим предметом по
## порядку. У хоста и в одиночной игре счёт — KeeperPost.mine_of, у клиента — хвост кадра CHEST.
func chest_mine_marks() -> Array:
	var out: Array = []
	out.resize(Chest.CAP)
	out.fill(0)
	var post: KeeperPost = _neighbour()
	if post == null:
		return out
	var left: Dictionary = ((chest as Chest).client_mine if Net.is_client() else post.mine_of(player)).duplicate()
	for i in mini(Chest.CAP, chest.slots.size()):
		var s: ItemStack = chest.slots[i]
		if s.is_empty():
			continue
		var n: int = mini(int(left.get(s.id, 0)), s.count)
		if n > 0:
			out[i] = n
			left[s.id] = int(left[s.id]) - n
	return out


## Ячейка сундука соседа, где лежит своё: зелёная рамка и лапка в углу; своего в стопке только
## часть — рядом с лапкой число: сколько из стопки твоё.
func _draw_cell_mine(r: Rect2, n: int, part: bool) -> void:
	draw_rect(r.grow(-1.0), C_MINE_CELL, false, 2.0)
	var c: Vector2 = (r.position + Vector2(3, 3)).round()
	draw_rect(Rect2(c + Vector2(-1, -1), Vector2(11, 10)), Color(0.05, 0.08, 0.06, 0.85))
	draw_rect(Rect2(c + Vector2(2, 4), Vector2(5, 4)), C_MINE_CELL)
	for p in [Vector2(0, 2), Vector2(3, 0), Vector2(6, 0), Vector2(8, 2)]:
		draw_rect(Rect2(c + p, Vector2(2, 2)), C_MINE_CELL)
	if part:
		_text(r.position + Vector2(14.0, 12.0), str(n), r.size.x - 14.0, UI.FONT["small"], C_MINE_CELL, HORIZONTAL_ALIGNMENT_LEFT, r)


## Замочек на ячейке запертого сундука: вещь видна, но притушена, в углу — стальной замок.
func _draw_cell_lock(r: Rect2) -> void:
	draw_rect(r.grow(-1.0), Color(0.03, 0.04, 0.07, 0.42))
	var c: Vector2 = (r.position + Vector2(3, 3)).round()
	var steel: Color = Chest.C_LOCKED
	draw_rect(Rect2(c + Vector2(-1, -1), Vector2(10, 11)), Color(0.05, 0.06, 0.09, 0.85))
	draw_rect(Rect2(c + Vector2(2, 0), Vector2(4, 1)), steel)
	draw_rect(Rect2(c + Vector2(1, 1), Vector2(1, 3)), steel)
	draw_rect(Rect2(c + Vector2(6, 1), Vector2(1, 3)), steel)
	draw_rect(Rect2(c + Vector2(0, 4), Vector2(8, 5)), steel)
	draw_rect(Rect2(c + Vector2(3, 6), Vector2(2, 2)), Color(0.08, 0.08, 0.1))


## Открытый сундук заперт для этого игрока: это сундук другого игрока на выделенном сервере —
## хозяин в мире или нет (NetLapse, ADR-018 § 3.5; Ф1 эпика #1516). Положить можно, взять — нет.
## Клиент знает это из записи сети сундука — окно говорит о замке сразу, а не отказом хоста после
## нажатия.
func _chest_locked() -> bool:
	return chest != null and chest is Chest and (chest as Chest).locked_to(player)


## Что окно говорит о запертом сундуке одной строкой: чей он и что с ним можно; срок близко —
## через сколько дней он станет общим.
func _locked_line() -> String:
	return (chest as Chest).locked_line() if _chest_locked() else ""


## Отказ взять из запертого сундука: строка обратной связи, команда хосту не уходит.
func _refuse_locked() -> void:
	_feedback(_locked_line(), C_WARN, {}, false)


## Настройки открытого ящика (что носить червю, сколько держать, заказы) менять нельзя: ящик
## заперт — он чужой (Chest.settings_denied). Ряд нарисован выключенным; нажали —
## окно говорит почему, команда хосту не уходит. true — отказано.
func _refuse_settings() -> bool:
	if not _chest_locked():
		return false
	Sfx.play("power", -14.0, 0.7)
	_feedback((chest as Chest).settings_denied(player), C_WARN, {}, false)
	return true


func _button(r: Rect2, label: String, enabled: bool) -> void:
	var hot: bool = enabled and r.has_point(mouse_pos)
	draw_rect(r, Color(0.14, 0.26, 0.34) if hot else (Color(0.11, 0.18, 0.24) if enabled else Color(0.10, 0.11, 0.14)))
	draw_rect(r, Color(0.45, 0.8, 1.0, 0.7) if enabled else Color(1, 1, 1, 0.12), false, 1.0)
	# Крупная кнопка телефона (48) — подпись посередине по высоте, не прижата к верху.
	var base_y: float = 16.0 if r.size.y < 30.0 else floorf(r.size.y * 0.5 + float(UI.FONT["small"]) * 0.35)
	_text(r.position + Vector2(4, base_y), label, r.size.x - 8, UI.FONT["small"], C_TEXT if enabled else Color(0.5, 0.53, 0.6),
			HORIZONTAL_ALIGNMENT_CENTER, r)


func _draw_inventory(origin: Vector2) -> void:
	_tag = "inv"
	var inv_y: float = _inv_y()
	if _touch_grid():
		_inv_scroll = clampi(_inv_scroll, 0, _inv_max_scroll())
		var scrolls: bool = _inv_max_scroll() > 0
		var label: String = tr("ВЫ · верхний ряд — хотбар")
		if scrolls:
			label = tr("ВЫ · ряды %d–%d из %d · листай ▲▼") % [_inv_scroll + 1, _inv_scroll + _touch_vis_rows(), _touch_rows()]
		_text(origin + Vector2(16, inv_y - 6), label, TOUCH_COLS * TOUCH_CELL, UI.FONT["small"], C_HEAD)
		var clip: Rect2 = _inv_grid_rect()
		draw_rect(clip, Color(1, 1, 1, 0.04), false, 1.0)
		for i in player.inv.size:
			if not _inv_slot_hit(i):
				continue
			var rt: Rect2 = _inv_slot_rect(i)
			_draw_slot(rt, _shown(player.inv.slots, NetCodec.Box.INV, i), i < player.inv.hotbar_size)
			if not player.inv.is_open(i):
				_draw_lock(rt)
			if i < player.inv.hotbar_size:
				_str(rt.position + Vector2(3, 11), str((i + 1) % 10), UI.FONT["small"], Color(0.75, 0.88, 1.0, 0.55))
		# Хотбар (первые hotbar_size ячеек — ровно верхний ряд при 6 колонках) отделён чертой.
		var hb_row: int = int(ceil(float(player.inv.hotbar_size) / float(TOUCH_COLS))) - _inv_scroll
		if hb_row > 0 and hb_row < _touch_vis_rows():
			var ly: float = floorf(inv_y + 6 + hb_row * TOUCH_CELL - 2.0) + 0.5
			draw_line(Vector2(clip.position.x + 2, ly), Vector2(clip.end.x - 2, ly), Color(0.5, 0.8, 1.0, 0.45), 1.0)
		return
	var cols: int = _hotbar_cols()
	var keys: String = "1-0" if cols >= Inventory.HOTBAR_MAX else "1-%d" % cols
	var w: float = _text(origin + Vector2(16, inv_y - 6), tr("ВЫ"), 40, UI.FONT["small"], C_HEAD)
	var hint_x: float = 16.0 + w + 8.0
	var grid_w: float = float(Inventory.HOTBAR_MAX * _cell())
	_text(origin + Vector2(hint_x, inv_y - 6), tr("верхний ряд — хотбар") if UI.touch_on else tr("верхний ряд — хотбар (%s)") % keys,
			grid_w - hint_x, UI.FONT["small"], C_DIM)
	# Разделитель хотбар | рюкзак — посередине зазора между рядами, по ширине рюкзака (10).
	var a: Rect2 = _inv_slot_rect(0)
	var b: Rect2 = _inv_slot_rect(cols + Inventory.HOTBAR_MAX - 1)
	var ly: float = floorf((a.end.y + b.position.y) * 0.5) + 0.5
	draw_line(Vector2(a.position.x, ly), Vector2(b.end.x, ly), Color(0.5, 0.8, 1.0, 0.25), 1.0)
	for i in player.inv.size:
		var r: Rect2 = _inv_slot_rect(i)
		_draw_slot(r, _shown(player.inv.slots, NetCodec.Box.INV, i), i < player.inv.hotbar_size)
		if not player.inv.is_open(i):
			_draw_lock(r)
		if i < player.inv.hotbar_size:
			# Клавиша ячейки хотбара — как на HUD: 1…9, 0.
			_str(r.position + Vector2(3, 11), str((i + 1) % 10), UI.FONT["small"], Color(0.75, 0.88, 1.0, 0.55))


func _draw_recipes(rx: float, origin: Vector2) -> void:
	_tag = "recipes"
	var station: String = String(STATIONS[station_tab])
	var rw: float = _rec_w()
	var top: float = origin.y + _rec_y()
	# Подписи списка стоят над полосой разделов (если она есть), строки — под ней.
	var head: float = top - _cat_band()
	var st: Array = _station_line(station)
	if recipe_rows() == 0:
		# Телефон лёжа, сундук открыт, а под ним не помещается и двух строк.
		_text(Vector2(rx, head - 12.0), tr("Чтобы мастерить, закрой сундук и открой рюкзак."), rw, UI.FONT["small"], C_DIM)
		return
	# Выбран раздел — шапка называет его: значок без подписи понятен не каждому.
	var picked: String = " · %s" % CraftCats.name_of(cat) if cats_on() and cat != CraftCats.ALL else ""
	if _lay == Lay.DESK:
		# С разделами пояснение под списком уступило место их полосе: что слиток — это две
		# руды, договаривает шапка.
		var plain: String = tr(" — руками, сразу в рюкзак%s") % (tr(". Слиток — две руды.") if cats_on() else "")
		if Game.creative:
			plain = tr(" — все вещи игры, даром")
		_text(Vector2(rx, head - 26.0), "%s%s" % [_list_title(), picked if picked != "" else plain], rw, UI.FONT["small"], C_HEAD)
		_text(Vector2(rx, head - 8.0), String(st[0]), rw, UI.FONT["small"], st[1])
	else:
		# Телефон и экран стоя: заголовок и подсказка — одной строкой, место — строкам.
		var hw: float = _text(Vector2(rx, head - 12.0), "%s%s" % [_list_title(), picked], rw, UI.FONT["small"], C_HEAD)
		_text(Vector2(rx + hw + 10.0, head - 12.0), String(st[0]), rw - hw - 10.0, UI.FONT["small"], st[1])
	_draw_cats()
	_tag = "recipes"

	var recipes: Array = listed()
	var rows: int = recipe_rows()
	var first: int = mini(scroll, _max_scroll())
	var last: int = mini(recipes.size(), first + rows)
	for i in range(first, last):
		_draw_recipe(_recipe_row_rect(i - first), recipes[i], _focus_kind() == "recipe" and i == pick)
	if recipes.is_empty():
		# Пустой список ребёнку непонятен: рецепт открывается первым подбором (#171).
		var ey: float = _recipe_row_rect(0).position.y + 22.0
		var empty_note: String = tr("Пока пусто. Накопай камень и глину — тут появится рецепт горелки. Каждая новая находка открывает новый рецепт.")
		for line in _wrap(empty_note, rw, UI.FONT["body"], 4):
			_text(Vector2(rx, ey), line, rw, UI.FONT["body"], Color(C_DIM, 0.95))
			ey += 24
	_tag = "recipes"
	# Базовая линия строки — ниже рамки последнего рецепта на высоту букв: при +6 «Чертежи»
	# наезжали на его нижний край, едва рецептов набиралось на весь список.
	var y: float = _foot_y()
	var range_text: String = ""
	if recipes.size() > rows:
		range_text = tr("%d–%d из %d · %s") % [first + 1, last, recipes.size(),
				tr("листай пальцем") if UI.touch_on else (tr("крестовина — листать") if GamePad.active else tr("колесо мыши — листать"))]
	if _lay == Lay.WIDE:
		# Одна строка под списком: слева чертежи и счёт строк, справа дуги ядра.
		var both: String = _blueprint_line()
		if range_text != "":
			both = tr("%s · %d–%d из %d ▲▼") % [both, first + 1, last, recipes.size()]
		_text(Vector2(rx, y), both, rw - GOAL_W - 12.0, UI.FONT["small"], Color(0.45, 0.95, 1.0))
		return
	# Иконку следующего чертежа не рисуем: она была чужим предметом рядом со строкой.
	var bw: float = _text(Vector2(rx, y), _blueprint_line(), rw, UI.FONT["small"], Color(0.45, 0.95, 1.0))
	if range_text != "" and _lay == Lay.DESK and cats_on():
		# ПК с разделами: под списком одна строка. Вторая стояла бы вплотную к строке
		# обратной связи — длинное «Не хватает: …» ложилось на счёт строк.
		_text(Vector2(rx + bw + 14.0, y), range_text, rw - bw - 14.0, UI.FONT["small"], C_DIM)
	elif range_text != "":
		y += 16
		_text(Vector2(rx, y), range_text, rw, UI.FONT["small"], C_DIM)
	if _shot_list_only or _lay == Lay.TALL or cats_on():
		return
	# Пояснение вкладки: станков больше нет (#170). С разделами его место занято их полосой.
	var info: String = tr("Руками сразу и без станка. Слиток — две руды.")
	var ly: float = y + 18
	for line in _wrap(info, rw, UI.FONT["small"], 2):
		_text(Vector2(rx, ly), line, rw, UI.FONT["small"], Color(C_DIM, 0.85))
		ly += 16


## Базовая линия первой строки под списком рецептов (экранный y). Стоя список длинный:
## рецептов бывает меньше, чем строк, и подпись идёт сразу за последним.
func _foot_y() -> float:
	var rows: int = recipe_rows()
	if _lay == Lay.TALL:
		rows = clampi(listed().size(), 3, rows)
	return _panel_pos().y + _rec_y() + rows * RECIPE_H + 14.0


## Разделы рецептов: «Всё» словом, остальные — значком предмета из раздела. Выбранный — как
## нажатая вкладка.
func _draw_cats() -> void:
	if not cats_on():
		return
	_tag = "cats"
	for k in _cats.size():
		var c: int = int(_cats[k])
		var r: Rect2 = _cat_rect(k)
		var on: bool = c == cat
		draw_rect(r, Color(0.16, 0.24, 0.34) if on else Color(0.10, 0.12, 0.16))
		if not on and not UI.touch_on and r.has_point(mouse_pos) and held.is_empty():
			draw_rect(r, Color(1, 1, 1, 0.06))
		draw_rect(r, Color(0.4, 0.8, 1.0, 0.9) if on else Color(1, 1, 1, 0.2), false, 1.0)
		if c == CraftCats.ALL:
			var word: String = CraftCats.name_of(c)
			var ww: float = _w(word, UI.FONT["small"])
			var tint: Color = Color(1, 1, 1) if on else Color(0.7, 0.75, 0.85)
			if ww <= r.size.x - 4.0:
				_text(Vector2(r.get_center().x - ww * 0.5, r.get_center().y + 5.0), word, r.size.x - 4.0, UI.FONT["small"],
						tint, HORIZONTAL_ALIGNMENT_LEFT, r)
			else:
				# Слово шире значка (португальское «Tudo» в полосе по 36 точек) — четыре клетки:
				# «всё сразу». Имя раздела есть справа от значков и в шапке списка.
				var cell: float = floorf((minf(r.size.x, r.size.y) - 12.0) * 0.5)
				var at: Vector2 = (r.get_center() - Vector2(cell + 1.0, cell + 1.0)).floor()
				for q in 4:
					draw_rect(Rect2(at + Vector2(float(q % 2), float(q / 2)) * (cell + 2.0), Vector2(cell, cell)), tint)
		else:
			var side: float = minf(r.size.x, r.size.y) - 8.0
			_icon(CraftCats.icon_of(c), Rect2(r.get_center() - Vector2(side, side) * 0.5, Vector2(side, side)),
					Color(1, 1, 1, 1.0) if on else Color(1, 1, 1, 0.8))
	# Справа от значков — что выбрано и сколько там рецептов (под курсором — что под ним):
	# значок без слова понятен не сразу. Не влезло — не рисуем, слово есть в шапке списка.
	var last: Rect2 = _cat_rect(_cats.size() - 1)
	var named: int = cat
	if not UI.touch_on:
		for k in _cats.size():
			if _cat_rect(k).has_point(mouse_pos):
				named = int(_cats[k])
	var n: int = int(_cat_n.get(named, 0))
	var label: String = "%s · %d" % [CraftCats.name_of(named), n]
	var room: float = _panel_pos().x + (_panel_size().x - 264.0 - 12.0 if _cats_in_head() else _rec_x() + _rec_w()) - last.end.x - 10.0
	if _w(label, UI.FONT["small"]) <= room:
		_text(Vector2(last.end.x + 10.0, last.get_center().y + 5.0), label, room, UI.FONT["small"],
				C_HEAD if named == cat else C_DIM)


## Строка состояния под заголовком рецептов: [текст, цвет].
func _station_line(_station: String) -> Array:
	if Game.creative:
		if UI.touch_on:
			return [tr("тап — стопка твоя") if _lay != Lay.DESK else tr("Тап по вещи — стопка в рюкзак."), C_DIM]
		return [tr("клик — стопка твоя") if _lay != Lay.DESK else tr("Наведи — что это. Клик — стопка в рюкзак."), C_DIM]
	if UI.touch_on:
		return [tr("тап — сделать") if _lay != Lay.DESK else tr("Тап по рецепту — сделать."), C_DIM]
	# Без мыши (ADR-032, § 2.9): чем выбрать рецепт и чем его сделать — кнопками, которыми играют.
	if GamePad.active:
		return [tr("крестовина — рецепт, A — сделать") if _lay != Lay.DESK else tr("Крестовина — выбрать рецепт. A — сделать."), C_DIM]
	if _pick_on:
		return [tr("↑ ↓ — рецепт, Enter — сделать") if _lay != Lay.DESK else tr("↑ ↓ — выбрать рецепт. Enter — сделать."), C_DIM]
	return [tr("наведи — что нужно, клик — сделать") if _lay != Lay.DESK else tr("Наведи — что нужно. Клик — сделать."), C_DIM]


## Ширина блока «дуги и кот» от начала подписи до конца полоски заряда.
const GOAL_W: float = 260.0

## Дуги ядра под рецептами: горящая — цветом, тёмная — серым квадратом.
## В свободной игре белого квадрата нет (#212): он не зажигается и в счётчик не входит.
func _draw_goal(origin: Vector2) -> void:
	if Game.in_mission() or Game.creative:
		return   # в главе своя цель; в мастерской целей нет — ни дуг, ни заряда кота
	# ПК и экран стоя: слева над строкой обратной связи. ПК, сундук открыт: сетка
	# кончается на 438, дуги на 492, выше тоста (513).
	var y: float = origin.y + _goal_y()
	var x0: float = origin.x
	if _lay == Lay.WIDE:
		# Телефон лёжа: слева внизу — строка обратной связи и подсказка, дуги им мешали
		# (налезали друг на друга). Дуги — справа, в строке под списком рецептов.
		y = _foot_y()
		x0 = origin.x + _panel_size().x - 16.0 - GOAL_W
	var need: int = Game.arc_need()
	var lit: int = Game.core_arcs & need
	var label: String = tr("Дуги %d/%d") % [Game.core_arc_count(), Game.arc_need_count()]
	_text(Vector2(x0 + 16.0, y), label, 80.0, UI.FONT["small"], Color(C_DIM, 0.9))
	var drawn: int = 0
	for i in Game.CORE_ARC_COLOR.size():
		if (need & (1 << i)) == 0:
			continue
		var col: Color = Color(0.35, 0.37, 0.40)
		if (lit & (1 << i)) != 0:
			col = Beams.COLOR[Game.CORE_ARC_COLOR[i]]
		draw_rect(Rect2(x0 + 96.0 + float(drawn) * 14.0, y - 10.0, 10.0, 10.0), col)
		drawn += 1
	_draw_cat_chip(Vector2(x0, origin.y), y)


## Значок кота и полоска заряда — справа от дуг, в блоке цели.
func _draw_cat_chip(origin: Vector2, y: float) -> void:
	var x: float = origin.x + 204.0
	var body: Color = Color(0.55, 0.56, 0.58)
	if Game.cat_state == Game.CatState.OUT:
		body = Color(0.85, 0.7, 1.0)
	draw_rect(Rect2(x + 2.0, y - 8.0, 8.0, 6.0), body)
	draw_rect(Rect2(x + 2.0, y - 11.0, 3.0, 3.0), body)
	draw_rect(Rect2(x + 7.0, y - 11.0, 3.0, 3.0), body)
	var frac: float = clampf(Game.cat_charge / Balance.CAT_RECHARGE, 0.0, 1.0)
	var bar: Rect2 = Rect2(x + 16.0, y - 8.0, 40.0, 6.0)
	draw_rect(bar, Color(0.16, 0.18, 0.22))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)),
			Color(0.45, 0.95, 0.55) if frac >= 1.0 else Color(1.0, 0.72, 0.35))


func _draw_bottom(origin: Vector2) -> void:
	_tag = "bottom"
	var now: int = Time.get_ticks_msec()
	var pw: float = _panel_size().x
	var ph: float = _panel_size().y
	var toast: bool = now < _toast_until and last_feedback != ""
	# Телефон лёжа: внизу одна строка — обратная связь, а когда её нет — подсказка.
	var one_line: bool = _lay == Lay.WIDE
	if toast:
		_text(origin + Vector2(16, ph - (12.0 if one_line else 27.0)), last_feedback, pw - 32, UI.FONT["small"], _toast_col)
	_draw_goal(origin)
	if toast and one_line:
		return
	var parts: Array = []
	if not held.is_empty() and UI.touch_on:
		# Палец: ни ЛКМ, ни ПКМ — только тап.
		parts = [tr("В руке: %s ×%d") % [Tr.s(DB.item_name(held.id)), held.count], tr("тап по ячейке — положить"),
				tr("бросить — на землю или другу в лапы"), tr("закроешь — вернётся в рюкзак")]
	elif not held.is_empty() and GamePad.active:
		# Стопка в лапе с геймпада (ADR-032, § 2.10): кладут кнопками, мышью нечем.
		parts = [tr("В руке: %s ×%d") % [Tr.s(DB.item_name(held.id)), held.count], tr("A — положить"),
				tr("X — положить 1"), tr("закроешь панель — вернётся в рюкзак")]
	elif not held.is_empty() and _focus_kind() != "":
		parts = [tr("В руке: %s ×%d") % [Tr.s(DB.item_name(held.id)), held.count], tr("Enter — положить"),
				tr("закроешь панель — вернётся в рюкзак")]
	elif not held.is_empty():
		parts = [tr("В руке: %s ×%d") % [Tr.s(DB.item_name(held.id)), held.count], tr("ЛКМ по ячейке — положить"),
				tr("ПКМ — положить 1"), tr("Q или клик мимо окна — бросить"), tr("закроешь панель — вернётся в рюкзак")]
	elif UI.touch_on:
		parts = [tr("осмотр — что это"), tr("переложить — стопка") if chest else tr("тап — взять")]
		# Подсказки, которые раньше стояли под сеткой: теперь сетка занимает всю высоту.
		if chest == null and player.inv.open < player.inv.size:
			parts.append(tr("замочки — навык «Большой рюкзак»"))
		elif chest == null:
			parts.append(tr("сундук: подойди и нажми E"))
		parts.append(tr("закрыть — убрать панель"))
	elif GamePad.active:
		# Геймпад (ADR-032): мышью перекладывать нечем — строка о том, что делают кнопки там, где рамка.
		parts = _pad_parts()
	elif focus_on_cell():
		# Рамка стрелками на ячейке: чем взять и чем переложить без мыши.
		parts = [tr("Enter — взять/положить"), tr("Shift+Enter — переложить"), tr("E / Esc — закрыть")]
	else:
		parts = [tr("ЛКМ — взять/положить"), tr("ПКМ — половина")]
		parts.append(tr("Shift+ЛКМ — переложить в сундук/рюкзак") if chest else tr("Shift+ЛКМ — хотбар/рюкзак"))
		parts.append_array([tr("E / Esc — закрыть"), tr("наведи — подсказка")])
	if _neighbour() != null and held.is_empty():
		parts.push_front(tr("сундук соседа: положить можно, взять — только своё"))
	elif _chest_locked() and held.is_empty():
		var soon: String = NetLapse.soon_short((chest as Chest).days_to_free())
		parts.push_front((tr("угадай три значка — и сундук откроется") if _sign_guest() else tr("сундук заперт: положить можно, взять — нет")) \
				+ ("" if soon == "" else "  ·  " + soon))
	# Части по важности: что не влезает целиком — пропускаем, не обрезаем.
	var line: String = ""
	for p in parts:
		var cand: String = String(p) if line == "" else line + "  ·  " + String(p)
		if _w(cand, UI.FONT["small"]) <= pw - 32:
			line = cand
	_text(origin + Vector2(16, ph - (12.0 if one_line else 8.0)), line, pw - 32, UI.FONT["small"],
			Color(0.95, 0.9, 0.6, 0.95) if not held.is_empty() else Color(0.72, 0.77, 0.87, 0.95))


## Предмет «в руке» — у курсора: иконка в рамке и количество. Ходят клавишами или крестовиной —
## у рамки: курсор тогда спрятан или стоит где придётся.
func _draw_held() -> void:
	var at: Vector2 = mouse_pos
	var fr: Rect2 = _focus_rect(focus) if _focus_kind() != "" else Rect2()
	if fr.has_area():
		at = fr.end - Vector2(10.0, 10.0)
	if held.is_empty() or at.x < 0.0:
		return
	_tag = "held"
	var r: Rect2 = Rect2(at + Vector2(-6, -6), Vector2(32, 32))
	draw_rect(r, Color(0.1, 0.12, 0.16, 0.85))
	draw_rect(r, Color(1.0, 0.9, 0.5, 0.9), false, 1.0)
	_icon(held.id, r.grow(-4))
	var s: String = str(held.count)
	var w: float = _w(s, UI.FONT["small"])
	var p: Vector2 = Vector2(r.end.x - w - 1, r.end.y - 2)
	draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], 3, Color(0, 0, 0, 0.9))
	_str(p, s, UI.FONT["small"], Color(1, 1, 1))


## Сколько чего в инвентаре — один проход за кадр (иначе count_of по 36
## ячейкам зовётся на каждый вход каждого рецепта и каждую деталь цели).
func _count_inventory() -> void:
	_counts.clear()
	for st in player.inv.slots:
		if not st.is_empty():
			_counts[st.id] = int(_counts.get(st.id, 0)) + st.count


func _have(id: int) -> int:
	return int(_counts.get(id, 0))


## Станков нет (#170): рядом ничего не ищем.
func _scan_stations() -> void:
	_near = {}
	_built = {}


func _draw_slot(r: Rect2, stack: ItemStack, hotbar: bool) -> void:
	draw_rect(r, Color(0.13, 0.15, 0.19, 0.95))
	var hot: bool = r.has_point(mouse_pos)
	draw_rect(r, Color(1, 1, 1, 0.45) if hot else Color(1, 1, 1, 0.18), false, 1.0)
	if hotbar:
		draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color(0.5, 0.8, 1.0, 0.4))
	if stack.is_empty():
		return
	# Иконка по центру ячейки: 24 px в ячейке ПК (34 или 32 px), 32 px — в крупной (44 px).
	var isz: Vector2 = Vector2(32, 32) if r.size.x >= 40.0 else Vector2(SLOT - 14, SLOT - 14)
	_icon(stack.id, Rect2((r.position + (r.size - isz) * 0.5).floor(), isz))
	if stack.dna != 0:
		Dna.draw_mark(self, r, stack.dna, 2.0 if r.size.x >= 40.0 else 1.0)   # семечко помнит дерево (#955)
	if stack.count > 1:
		var s: String = str(stack.count)
		var w: float = _w(s, UI.FONT["small"])
		var p: Vector2 = Vector2(r.end.x - w - 2, r.end.y - 3)
		_str(p, s, UI.FONT["small"], Color(1, 1, 1, 0.95))


## picked — строку выбрали клавишами (pick): жёлтая рамка, у готового рецепта справа — чем его
## сделать («Enter — сделать», с геймпадом «A — сделать»).
func _draw_recipe(r: Rect2, rec: Dictionary, picked: bool = false) -> void:
	_tag = "recipe"
	var out_id: int = int(rec["out"])
	var code: String = _recipe_code(rec)
	var can: bool = code == "ok"
	draw_rect(r, Color(0.09, 0.11, 0.14, 0.9))
	if (r.has_point(mouse_pos) and held.is_empty() and not _pick_on) or picked:
		draw_rect(r, Color(1, 1, 1, 0.05))
	draw_rect(r, Color(0.4, 0.9, 0.5, 0.7) if can else Color(1, 1, 1, 0.15), false, 1.0)
	# Цель карточки «Сейчас»: тёплая полоска у значка, рамка и слово справа.
	var goal: bool = _goals.has(out_id) and not bool(rec.get("free", false))
	if goal:
		draw_rect(r, Color(C_CHEST, 0.10))
		draw_rect(r, Color(C_CHEST, 0.8), false, 1.0)
		draw_rect(Rect2(r.position, Vector2(3.0, r.size.y)), C_CHEST)
	if picked:
		draw_rect(r.grow(2.0), C_PICK, false, 2.0)
	# Вспышка после клика: зелёная — получилось, красная — нет.
	var now: int = Time.get_ticks_msec()
	if now < _flash_until and _flash_rec == rec:
		var a: float = minf(1.0, float(_flash_until - now) / float(FLASH_MS))
		var fc: Color = C_OK if _flash_ok else C_BAD
		draw_rect(r, Color(fc, 0.30 * a))
		draw_rect(r, Color(fc, 0.9 * a), false, 2.0)
	var dim: Color = Color(1, 1, 1, 1)
	_icon(out_id, Rect2(r.position + Vector2(6, 6), Vector2(28, 28)), dim)
	# Ярлык состояния справа.
	var tag: String = ""
	var tag_col: Color = C_OK
	match code:
		"missing":
			tag = tr("не хватает")
			tag_col = C_BAD
		"far", "none":
			tag = tr("станок далеко") if code == "far" else tr("нет станка")
			tag_col = C_WARN
		"ok":
			if picked:
				tag = tr("A — сделать") if GamePad.active else tr("Enter — сделать")
	# Чего не хватает, у строки цели говорят красные входы — слово справа отдано цели.
	if goal and (code == "missing" or tag == ""):
		tag = tr("цель")
		tag_col = C_CHEST
	var tw: float = 0.0
	if tag != "":
		tw = minf(_w(tag, UI.FONT["small"]), 170.0)
		_text(Vector2(r.end.x - tw - 8, r.position.y + 17), tag, tw, UI.FONT["small"], tag_col, HORIZONTAL_ALIGNMENT_LEFT, r)
	var name_col: Color = Color(0.95, 0.97, 1.0) if can else Color(0.72, 0.75, 0.82)
	var title: String = Tr.s(String(rec["name"])) if String(rec["name"]) != "" else Tr.s(DB.item_name(out_id))
	if int(rec["amount"]) > 1:
		title += " ×%d" % int(rec["amount"])
	_text(r.position + Vector2(42, 17), title, r.size.x - 42 - tw - 18, UI.FONT["small"], name_col, HORIZONTAL_ALIGNMENT_LEFT, r)
	if bool(rec.get("free", false)):
		# Каталог мастерской: входов нет — вместо них, что даст тап.
		_text(r.position + Vector2(42, 34), tr("стопка в рюкзак — даром"), r.size.x - 48, UI.FONT["small"], C_DIM,
				HORIZONTAL_ALIGNMENT_LEFT, r)
		return
	# Входы — иконка и короткое имя. Счёт «есть/нужно» остаётся в подсказке.
	var ins: Array = rec["in"].keys()
	var gx: float = r.position.x + 42
	for id in ins:
		var need: int = int(rec["in"][id])
		var have: int = _have(id)
		var col: Color = C_OK if have >= need else C_BAD
		_icon(id, Rect2(Vector2(gx, r.position.y + 23), Vector2(14, 14)), dim)
		gx += 16
		var count: String = " ×%d" % need if need > 1 else ""
		var left_n: int = ins.size() - ins.find(id)
		var room: float = maxf(8.0, (r.end.x - 6.0 - gx) / float(maxi(left_n, 1)) - 8.0)
		# Имя целиком — когда оно влезает; иначе короткое: «Перо ночной ×12» вместо «Перо ночной
		# птицы ×12» читается обрывком, а места в строке с одним входом хватает.
		var label: String = Tr.s(DB.item_name(id)) + count
		if _w(label, UI.FONT["small"]) > room:
			label = _short_name(id) + count
		gx += _text(Vector2(gx, r.position.y + 34), label, room, UI.FONT["small"], col, HORIZONTAL_ALIGNMENT_LEFT, r) + 8


# ---------------------------------------------------------------- ПОДСКАЗКИ

## Что под курсором: {kind, i | rec | id}; пусто — ничего.
func _hover_target() -> Dictionary:
	var p: Vector2 = mouse_pos
	if player == null or not Rect2(_panel_pos(), _panel_size()).has_point(p):
		return {}
	if chest:
		for i in Chest.CAP:
			if _chest_slot_rect(i).has_point(p):
				return {"kind": "chest", "i": i}
		if _take_all_rect().has_point(p):
			return {"kind": "take_all"}
		if _put_all_rect().has_point(p):
			return {"kind": "put_all"}
		if _mark_rect().has_point(p):
			return {"kind": "mark"}
		if _stash_rect().has_point(p):
			return {"kind": "stash"}
		if _lock_rect().has_point(p):
			return {"kind": "lock"}
		for k in LockSigns.PLACES:
			if _sign_rect(k).has_point(p):
				return {"kind": "sign", "i": k}
		if _sign_go_rect().has_point(p):
			return {"kind": "sign_go"}
		if _cargo_rect().has_point(p):
			return {"kind": "cargo"}
		if _move_rect().has_point(p):
			return {"kind": "move"}
		if _asks_on():
			for k in WormPets.CARGO.size():
				if _ask_rect(k).has_point(p):
					return {"kind": "ask", "i": k}
		if _orders_on():
			for k in OrderBox.ROWS:
				if _order_rect(k).has_point(p):
					return {"kind": "order", "i": k}
		if _row_on():
			for k in 2:
				if _num_rect(k).has_point(p):
					return {"kind": "num", "i": k}
	if _inspect_rect().has_point(p):
		return {"kind": "inspect"}
	if _close_rect().has_point(p):
		return {"kind": "close"}
	if _skills_rect().has_point(p):
		return {"kind": "skills"}
	if _sort_rect().has_point(p):
		return {"kind": "sort"}
	for i in player.inv.size:
		if _inv_slot_hit(i) and _inv_slot_rect(i).has_point(p):
			return {"kind": "inv", "i": i}
	for i in (TABS.size() if TABS.size() > 1 else 0):
		if _tab_rect(i).has_point(p):
			return {"kind": "tab", "i": i}
	# Подсказка раздела — только под мышью: у пальца «курсор» остаётся на значке после тапа,
	# и подсказка закрывала бы шапку списка; имя раздела там и так написано рядом.
	if cats_on() and recipe_rows() > 0 and not UI.touch_on:
		for k in _cats.size():
			if _cat_rect(k).has_point(p):
				return {"kind": "cat", "i": int(_cats[k])}
	var recipes: Array = listed()
	var first: int = mini(scroll, _max_scroll())
	for i in range(first, mini(recipes.size(), first + recipe_rows())):
		if _recipe_row_rect(i - first).has_point(p):
			return {"kind": "recipe", "rec": recipes[i]}
	return {}


## Строки подсказки для цели под курсором: [{t, c, icon}].
func _tooltip_for(t: Dictionary) -> Array:
	var out: Array = []
	if player == null:
		return out
	_count_inventory()
	match String(t.get("kind", "")):
		"chest", "inv":
			if not held.is_empty():
				return out
			var from_chest: bool = String(t["kind"]) == "chest"
			var s: ItemStack = chest.slots[int(t["i"])] if from_chest else player.inv.slots[int(t["i"])]
			if s.is_empty():
				if not from_chest and not player.inv.is_open(int(t["i"])) and skills_on():
					out.append(_line(tr("Заперто. Ещё %d ячеек откроет навык «Большой рюкзак»: %s.") % [Skills.BAG_STEP,
							CityShop.price_text(Skills.next_price(Skills.load_profile(), Skills.BAG))], C_TEXT))
					out.append(_line(tr("Клик — к навыкам"), C_HEAD))
				return out
			# Что за вещь — на языке игрока, как и заметка о ней (ItemNotes, ADR-013, этап Л2б).
			# Строки управления ниже зовут кнопки окна («осмотр») — они переводятся вместе с окном.
			out.append(_line("%s ×%d" % [Tr.s(DB.item_name(s.id)), s.count], C_TEXT, s.id))
			if s.dna != 0:
				# Семечко помнит дерево (ADR-019 § 4.6): что вырастет, если его посадить.
				out.append(_line(Tr.f("Помнит дерево, с которого упало, — цвета: {colors}. Посадишь — вырастет помесь этого дерева и тебя.",
						{"colors": Dna.words(s.dna)}), C_OK))
			out.append_array(_about_lines(s.id))
			var mine_here: int = int(chest_mine_marks()[int(t["i"])]) if from_chest else 0
			if from_chest and mine_here > 0:
				# Сундук соседа, а в ячейке — своё: как его вернуть.
				out.append(_line(Tr.f("Твоё: {n} шт. Вернёт кнопка «Забрать своё».", {"n": mine_here}), C_MINE_CELL))
			elif from_chest and _chest_locked():
				# Запертый сундук: «как взять» не говорим — взять нельзя; говорим почему.
				out.append(_line(_locked_line(), C_WARN))
			elif UI.touch_on:
				# На телефоне нет ни Shift, ни кнопок мыши: раньше осмотр показывал их и там.
				out.append(_line(tr("Без «осмотра»: тап — взять в лапу, тап по другой ячейке — положить"), C_DIM))
			else:
				if from_chest:
					out.append(_line(tr("Shift+ЛКМ — забрать стопку в рюкзак"), C_HEAD))
				elif chest:
					out.append(_line(tr("Shift+ЛКМ — положить стопку в сундук"), C_HEAD))
				elif int(t["i"]) < player.inv.hotbar_size:
					out.append(_line(tr("Shift+ЛКМ — убрать из хотбара в рюкзак"), C_HEAD))
				else:
					out.append(_line(tr("Shift+ЛКМ — переложить в хотбар"), C_HEAD))
				out.append(_line(tr("ЛКМ — взять в руку, ПКМ — взять половину"), C_DIM))
				out.append(_line(tr("Q — бросить одну штуку вперёд: на землю или другу в лапы"), C_DIM))
		"ask":
			out = _ask_tooltip(int(t["i"]))
		"order":
			out = _order_tooltip(int(t["i"]))
		"num":
			out = _num_tooltip(int(t["i"]) == 1)
		"take_all":
			if _neighbour() != null:
				out.append(_line(tr("Забрать своё: положенное тобой, пока сосед не пустил это в дело, и твои блоки, которые он снял со своих построек."),
						C_TEXT))
			elif _chest_locked():
				out.append(_line(_locked_line(), C_WARN))
			else:
				out.append(_line(tr("Переложить всё из сундука в рюкзак (что влезет)."), C_TEXT))
		"put_all":
			out.append(_line(tr("Переложить весь рюкзак в сундук. Хотбар (верхний ряд) остаётся при тебе."), C_TEXT))
		"mark":
			# Причина целиком — там, где на кнопке её короткая форма (шапка окна телефона).
			if _mark_shown() != _mark_label():
				out.append(_line(_mark_label(), C_TEXT))
		"stash":
			if chest is Chest and (chest as Chest).stash:
				out.append(_line(tr("Замочек висит: работники, прилавок и ракета этот сундук не трогают — ни берут, ни кладут."), C_TEXT))
				out.append(_line(tr("Клик — снять замочек"), C_HEAD))
			else:
				out.append(_line(tr("Повесить замочек: работники, прилавок и ракета перестанут брать из этого сундука и класть в него. Запас останется твоим."), C_TEXT))
				out.append(_line(tr("Раздатчик, тележка и горелка вплотную берут, как раньше."), C_DIM))
		"lock", "sign", "sign_go":
			out = _sign_tip(String(t["kind"]), int(t.get("i", 0)))
		"cargo":
			var list: String = _cargo_list()
			out.append(_line(Tr.f("Недостающий груз котолёта уедет на склад сам: {list}.", {"list": list}) if list != ""
					else tr("Всё нужное складу отсюда уже уехало."), C_TEXT))
			out.append(_line(tr("Берёт из сундука и рюкзака ровно столько, сколько не хватает. Лишнее останется."), C_DIM))
		"move":
			out.append(_line(tr("Тап по ячейке переложит стопку: из сундука в рюкзак или обратно. Ещё раз — отмена."), C_TEXT))
		"inspect":
			if not held.is_empty():
				out.append(_line(tr("Бросить стопку из лапы вперёд. Друг подберёт сразу, а ты — когда отойдёшь и вернёшься."), C_TEXT))
			else:
				out.append(_line(tr("Тап по ячейке или рецепту покажет, что это и хватает ли. Ещё раз — спрятать."), C_TEXT))
		"skills":
			out.append(_line(tr("Чему котик научится за рыбки: копать и бегать быстрее, носить больше, реже уставать."), C_TEXT))
		"sort":
			out.append(_line(tr("Вещи рюкзака уйдут в свои сундуки рядом: туда, где такие уже лежат, и в ящик заказа."), C_TEXT))
			out.append(_line(tr("Хотбар остаётся в лапах."), C_DIM))
		"close":
			out.append(_line(tr("Закрыть рюкзак. Предмет в руке вернётся в ячейку."), C_TEXT))
		"tab":
			out.append(_line(tr("Всё делается лапками: без станка, сразу в рюкзак."), C_TEXT))
		"cat":
			var c: int = int(t["i"])
			var n: int = int(_cat_n.get(c, 0))
			var things: String = Tr.n(n, ["вещь", "вещи", "вещей"]) if Game.creative else Tr.n(n, ["рецепт", "рецепта", "рецептов"])
			out.append(_line("%s: %d %s" % [CraftCats.name_of(c), n, things], C_TEXT, CraftCats.icon_of(c)))
			out.append(_line(tr("Все вещи игры подряд") if Game.creative and c == CraftCats.ALL else CraftCats.about_of(c), C_DIM))
		"recipe":
			out = _recipe_tooltip(t["rec"])
	return out


## Строка подсказки. pad — отступ строки без значка: продолжение строки со значком встаёт
## под её текстом (TIP_ICON_PAD).
func _line(t: String, c: Color, icon: int = IDs.I.NONE, pad: float = 0.0) -> Dictionary:
	return {"t": t, "c": c, "icon": icon, "pad": pad}


## Подсказка ячейки «что носить»: груз, сколько червь принесёт за рейс — или чего ему не
## хватает, — и что сделает нажатие.
func _ask_tooltip(k: int) -> Array:
	var out: Array = []
	if not _asks_on() or k < 0 or k >= WormPets.CARGO.size():
		return out
	var box: RequestBox = chest
	var id: int = int(WormPets.CARGO[k][0])
	out.append(_line(Tr.s(DB.item_name(id)), C_TEXT, id))
	var need: int = box.gear_missing_for(k)
	var home: WormBurrow = WormPets.burrow_of(box)
	if need > 0:
		out.append(_line(tr("Нужен %s: надень на червя (E у норы)") % Tr.lower(Tr.s(WormPets.gear_name(need))), C_WARN))
	elif home != null and home.has_worm:
		out.append(_line(tr("%s принесёт за рейс %d") % [home.worm_name(), home.load_of(id, false)], C_ABOUT))
	else:
		out.append(_line(tr("Червь из норы рядом будет носить это сюда"), C_ABOUT))
	var act: String = tr("Тап") if UI.touch_on else tr("Клик")
	if box.asked(k):
		out.append(_line(tr("Держать: %s") % box.keep_text(k), C_TEXT))
		if k == ask_focus():
			out.append(_line(tr("Выбрано. %s — снять%s") % [act, "" if box.ask_count() > 1 else tr(" (один груз остаётся всегда)")], C_HEAD))
		else:
			out.append(_line(tr("%s — выделить: «−» и «+» меняют его число") % act, C_HEAD))
	elif need == 0:
		out.append(_line(tr("%s — пусть носит и это. Выбрано несколько — носит по очереди") % act, C_HEAD))
	return out


## Подсказка ячейки заказа: что заказано и сколько уже лежит — или как заказать.
func _order_tooltip(k: int) -> Array:
	var out: Array = []
	if not _orders_on() or k < 0 or k >= OrderBox.ROWS:
		return out
	var box: OrderBox = chest
	var id: int = box.want_id[k]
	var act: String = tr("Тап") if UI.touch_on else tr("Клик")
	if id == IDs.I.NONE:
		out.append(_line(tr("Пустая ячейка заказа"), C_TEXT))
		out.append(_line(tr("Возьми вещь из рюкзака и положи сюда: это образец. Вещь останется у тебя"), C_ABOUT))
		if held.is_empty():
			out.append(_line(tr("%s — выбрать вещь из списка") % act, C_HEAD))
		return out
	out.append(_line(tr("%s: есть %d из %d") % [Tr.s(DB.item_name(id)), box.have(id), box.want_n[k]], C_TEXT, id))
	if box.auto_at(k):
		out.append(_line(tr("Строку дописал сам ящик: мастеру рядом не хватает этого на заказ"), C_ABOUT))
		out.append(_line(tr("«−» и «+» сделают строку твоей"), C_HEAD))
		return out
	var why: String = _order_trouble(k)
	if why != "":
		out.append(_line(why, C_WARN))
	else:
		out.append(_line(tr("Мастер, корзина и тележка рядом несут и делают, пока не станет столько"), C_ABOUT))
	if held.is_empty():
		# Выбранная ячейка: тап открывает список — сменить вещь или убрать заказ.
		out.append(_line((tr("%s — сменить вещь или убрать заказ") if k == _order_sel
				else tr("%s — выбрать; «−» и «+» меняют число")) % act, C_HEAD))
	elif held.id != id:
		out.append(_line(tr("%s — заказать вместо этого: %s") % [act, Tr.lower(Tr.s(DB.item_name(held.id)))], C_HEAD))
	return out


## Подсказка кнопок числа: у ящика заказа — число выбранной вещи, у ящика червя — сколько
## держать каждого груза.
func _num_tooltip(up: bool) -> Array:
	var out: Array = []
	if _asks_on():
		var rbox: RequestBox = chest
		var focus: int = ask_focus()
		var id: int = int(WormPets.CARGO[focus][0])
		out.append(_line(tr("%s: держать %s") % [Tr.s(DB.item_name(id)), rbox.keep_text(focus)], C_TEXT, id))
		out.append(_line(tr("Червь идёт в рейс, пока под числом есть место на целый груз. Без предела — пока ящик не полон"), C_ABOUT))
		out.append(_line(tr("У каждого груза своё число: выдели груз в ряду, и «−» и «+» меняют его"), C_ABOUT))
		out.append(_line(tr("Больше") if up else tr("Меньше; до конца — без предела"), C_HEAD))
	elif _orders_on():
		var box: OrderBox = chest
		var sel: int = clampi(_order_sel, 0, OrderBox.ROWS - 1)
		if box.want_id[sel] == IDs.I.NONE:
			out.append(_line(tr("Сначала положи в ячейку ряда вещь из рюкзака"), C_TEXT))
		else:
			out.append(_line(tr("%s: держать %d") % [Tr.s(DB.item_name(box.want_id[sel])), box.want_n[sel]], C_TEXT, box.want_id[sel]))
			out.append(_line(tr("Больше") if up else tr("Меньше; на единице — снять заказ"), C_HEAD))
	return out


## Действие для ресурса в ячейке. Сначала то, что можно сделать сейчас,
## затем рецепты, где не хватает одного вида сырья. При равенстве — новая вещь.
## Смотрим все открытые разделы, даже если на экране выбран только один.
func _ingredient_goal(id: int) -> String:
	if Game.creative or player == null or player.inv == null:
		return ""
	var best: int = 4
	var goal: String = ""
	for rec in _recipes("hand"):
		var inputs: Dictionary = rec["in"]
		if not inputs.has(id):
			continue
		var missing: int = IDs.I.NONE
		var need: int = 0
		for key in inputs:
			var short_by: int = int(inputs[key]) - _have(int(key))
			if short_by <= 0:
				continue
			if need > 0:
				need = -1
				break
			missing = int(key)
			need = short_by
		if need < 0:
			continue
		var result: int = int(rec["out"])
		var rank: int = (2 if need > 0 else 0) + (1 if player.inv.has_seen(result) else 0)
		if rank >= best:
			continue
		best = rank
		var product: String = Tr.s(DB.item_name(result))
		if need == 0:
			goal = Tr.s("Можно сделать: %s") % product
		else:
			goal = Tr.f("Для «{goal}» не хватает: {item} ×{n}",
					{"goal": product, "item": Tr.s(DB.item_name(missing)), "n": need})
		if best == 0:
			break
	return goal


## Строки «что это и зачем» и «где взять» про предмет (ItemNotes) — для подсказки ячейки.
func _about_lines(id: int) -> Array:
	var out: Array = []
	var about: String = ItemNotes.about(id)
	if about != "":
		out.append(_line(HUD.device_words(about), C_ABOUT))
	var where: String = HUD.device_words(ItemNotes.source(id))
	if where != "":
		out.append(_line(Tr.s("Где взять: %s") % where, C_DIM))
	var goal: String = _ingredient_goal(id)
	if goal != "":
		out.append(_line(goal, C_HEAD))
	# У вещей с шагами «как пользоваться» подсказка зовёт в журнал: сами шаги сюда не влезут.
	if ItemNotes.has_howto(id):
		out.append(_line(Tr.s(HOWTO_POINTER), C_DIM))
	return out


func _recipe_tooltip(rec: Dictionary) -> Array:
	var out: Array = []
	var out_id: int = int(rec["out"])
	var station: String = String(rec["station"])
	# Что выйдет, из чего и где взять — на языке игрока, как и заметки о вещах; строки «клик —
	# сделать» зовут кнопки окна и переводятся вместе с ним.
	var res: String = "%s ×%d" % [Tr.s(DB.item_name(out_id)), int(rec["amount"])]
	# Своё имя рецепта — только если оно есть: пустое давало строку «→ Лежанка ×1».
	if String(rec["name"]) != "" and String(rec["name"]) != DB.item_name(out_id):
		res = "%s → %s" % [Tr.s(String(rec["name"])), res]
	out.append(_line(res, C_TEXT, out_id))
	# Что это и зачем: раньше рецепт называл только имя и входы — «Заслонка: 2 меди и
	# стекло», а для чего она, было неизвестно, пока не сделаешь.
	var about: String = ItemNotes.about(out_id)
	if about != "":
		out.append(_line(HUD.device_words(about), C_ABOUT))
	if bool(rec.get("free", false)):
		out.append(_line(Tr.s("Мастерская: бери сколько нужно."), C_DIM))
		out.append(_line(tr("%s — стопка сразу в рюкзаке.") % (tr("Тап без «осмотра»") if UI.touch_on else tr("Клик")), C_OK))
		return out
	if _goals.has(out_id):
		out.append(_line(Tr.s("Это твоя цель сейчас."), C_CHEST))
	if player != null and player.inv != null and not player.inv.has_seen(out_id):
		var unlocks: String = ItemNotes.unlock_names(DB.recipes_opened_by(out_id, player))
		if unlocks != "":
			out.append(_line(Tr.s("Откроет: %s") % unlocks, C_HEAD))
	out.append(_line(Tr.s("Делается лапками · сразу"), C_DIM))
	var bare: Array = []     ## чего не хватает, а как добыть — сказать нечего
	for id in rec["in"].keys():
		var need: int = int(rec["in"][id])
		var have: int = _have(id)
		var col: Color = C_OK if have >= need else C_BAD
		out.append(_line(Tr.s("%s — есть %d / нужно %d") % [Tr.s(DB.item_name(id)), have, need], col, int(id)))
		if have >= need:
			continue
		# Чего не хватает — тут же, как это добыть: раньше подсказка называла нехватку, а где
		# взять слиток или цветок, надо было искать в журнале.
		var how: String = HUD.device_words(ItemNotes.how_to_get(int(id)))
		if how != "":
			out.append(_line(how, C_DIM, IDs.I.NONE, TIP_ICON_PAD))
		else:
			bare.append(Tr.s("%s (ещё %d)") % [Tr.s(DB.item_name(id)), need - have])
	# Остальные причины. Нехватку повторяем отдельной строкой, только если под входом не
	# нашлось, что сказать: красная строка входа и «как добыть» под ней её уже назвали.
	if station != "hand" and _near.get(station) == null:
		out.append(_line(_station_text(station), C_WARN))
	if not bare.is_empty():
		out.append(_line(Tr.s("Не хватает: %s.") % ", ".join(PackedStringArray(bare)), C_WARN))
	if _recipe_code(rec) == "ok":
		# Чем сделать — тем, чем играют: тап, клик, Enter (выбрали стрелками) или A (геймпад).
		var how_make: String = tr("Тап без «осмотра»") if UI.touch_on else tr("Клик")
		if not UI.touch_on and GamePad.active:
			how_make = "A"   # i18n: нет — кнопка геймпада
		elif not UI.touch_on and _pick_on:
			how_make = "Enter"   # i18n: нет — клавиша
		out.append(_line(tr("%s — сделать: результат сразу в рюкзаке.") % how_make, C_OK))
	return out


## Куда прислонить подсказку осмотра, если палец уже убран.
func _inspect_anchor() -> Vector2:
	var kind: String = String(_inspect.get("kind", ""))
	if kind == "inv" and _inspect.has("i"):
		return _inv_slot_rect(int(_inspect["i"])).get_center()
	if kind == "chest" and _inspect.has("i"):
		return _chest_slot_rect(int(_inspect["i"])).get_center()
	if kind == "ask" and _inspect.has("i"):
		return _ask_rect(int(_inspect["i"])).get_center()
	if kind == "order" and _inspect.has("i"):
		return _order_rect(int(_inspect["i"])).get_center()
	if kind == "num" and _inspect.has("i"):
		return _num_rect(int(_inspect["i"])).get_center()
	if kind == "recipe":
		return _list_rect().get_center()
	return _inspect_rect().get_center()


## Про что сейчас подсказка: вещь под курсором, а нет её — та, что выбрана «осмотром».
## У пальца «курсор» остаётся там, где был тап. Рецепт, который только что сделали, и ячейка,
## куда только что положили стопку, сами подсказку не показывают: она висела поверх соседних
## строк, пока не тапнешь в другое место. На телефоне про вещь рассказывает «осмотр»; кнопки
## и ящик червя объясняют себя по-прежнему (так же молчит значок раздела, _hover_target).
## Кнопки числа «−» и «+» жмут по нескольку раз подряд: что вышло, говорит строка внизу окна.
func _tip_target() -> Dictionary:
	# Рецепт выбран клавишами или крестовиной — подсказка про него (что нужно, чего не хватает),
	# а не про то, что под курсором: с геймпадом курсор спрятан и стоит где придётся.
	var chosen: Dictionary = picked_recipe()
	if not chosen.is_empty():
		return {"kind": "recipe", "rec": chosen, "picked": true}
	# Рамка на ячейке, кнопке или значке раздела — подсказка про то, что под рамкой (ADR-032, § 2.10).
	var fk: String = _focus_kind()
	if fk != "" and not UI.touch_on and _focus_rect(focus).has_area():
		var at: Dictionary = {"kind": fk, "focus": true}
		if fk == "cat":
			at["i"] = int(_cats[int(focus["i"])])
		elif fk in ["inv", "chest", "ask", "order", "num"]:
			at["i"] = int(focus["i"])
		return at
	var target: Dictionary = {} if GamePad.active else _hover_target()
	if UI.touch_on and String(target.get("kind", "")) in ["inv", "chest", "recipe", "num"]:
		target = {}
	if target.is_empty() and not _inspect.is_empty():
		target = _inspect
	return target


func _draw_tooltip() -> void:
	var target: Dictionary = _tip_target()
	var lines: Array = _tooltip_for(target)
	if lines.is_empty():
		return
	_tag = "tip"
	var fs_tip: int = UI.FONT["small"]
	const LH: float = 18.0
	# Раскладываем строки по ширине, считаем размер рамки.
	var rows: Array = []    ## [текст, цвет, иконка (только у первой части строки)]
	var max_w: float = 0.0
	for l in lines:
		var icon: int = int(l["icon"])
		var indent: float = TIP_ICON_PAD if icon != IDs.I.NONE else float(l.get("pad", 0.0))
		var parts: PackedStringArray = _wrap(String(l["t"]), TIP_W - 16.0 - indent, fs_tip)
		for k in parts.size():
			rows.append([parts[k], l["c"], icon if k == 0 else IDs.I.NONE, indent])
			max_w = maxf(max_w, _w(parts[k], fs_tip) + indent)
	var box_size: Vector2 = Vector2(minf(max_w + 16.0, TIP_W), rows.size() * LH + 10.0)
	var anchor: Vector2 = mouse_pos
	if anchor.x < 0.0 and not _inspect.is_empty():
		anchor = _inspect_anchor()
	var pos: Vector2 = anchor + Vector2(18, 18)
	pos.x = clampf(pos.x, 4.0, size.x - box_size.x - 4.0)
	if pos.y + box_size.y > size.y - 4.0:
		pos.y = anchor.y - box_size.y - 10.0
	pos.y = maxf(pos.y, 4.0)
	if bool(target.get("picked", false)):
		pos = _pick_tip_pos(box_size)
	elif bool(target.get("focus", false)):
		pos = _focus_tip_pos(box_size)
	var box: Rect2 = Rect2(pos, box_size)
	draw_rect(box, Color(0.04, 0.05, 0.08, 0.97))
	draw_rect(box, Color(0.45, 0.8, 1.0, 0.8), false, 1.0)
	var y: float = pos.y + 5.0 + 13.0
	for row in rows:
		var x: float = pos.x + 8.0
		if int(row[2]) != IDs.I.NONE:
			_icon(int(row[2]), Rect2(Vector2(x, y - 12.0), Vector2(14, 14)))
		_text(Vector2(x + float(row[3]), y), String(row[0]), box.size.x - 16.0 - float(row[3]), fs_tip,
				row[1], HORIZONTAL_ALIGNMENT_LEFT, box)
		y += LH
	if text_audit != null:
		text_audit.append({"text": "<подсказка>", "full": "", "rect": box, "box": Rect2(Vector2.ZERO, size), "tag": "tip_box"})   # i18n: нет


## Подсказка того, что под рамкой (ячейка, кнопка, значок раздела), — справа от него, вровень с
## верхом: сама рамка и ряд слева остаются видны. Справа места нет — слева, не влезла по высоте — выше.
func _focus_tip_pos(box_size: Vector2) -> Vector2:
	var r: Rect2 = _focus_rect(focus)
	var pos: Vector2 = Vector2(r.end.x + 8.0, r.position.y)
	if pos.x + box_size.x > size.x - 4.0:
		pos.x = maxf(4.0, r.position.x - box_size.x - 8.0)
	pos.y = clampf(pos.y, 4.0, maxf(4.0, size.y - box_size.y - 4.0))
	return pos


## Подсказка выбранного клавишами рецепта — слева от его строки, вровень с ней: строки ниже
## остаются видны, по ним дальше ходят. Слева места нет — справа.
func _pick_tip_pos(box_size: Vector2) -> Vector2:
	var row: Rect2 = _recipe_row_rect(clampi(pick - mini(scroll, _max_scroll()), 0, maxi(0, recipe_rows() - 1)))
	var pos: Vector2 = Vector2(row.position.x - box_size.x - 8.0, row.position.y)
	if pos.x < 4.0:
		pos.x = minf(row.end.x + 8.0, size.x - box_size.x - 4.0)
	pos.y = clampf(pos.y, 4.0, maxf(4.0, size.y - box_size.y - 4.0))
	return pos


# ---------------------------------------------------------------- СОСТОЯНИЕ РЕЦЕПТА

## Можно ли сделать рецепт прямо сейчас: {code, short, reason}.
## code: ok | far | none | missing. Рецепт без чертежа в список не попадает (#169).
func _recipe_status(rec: Dictionary) -> Dictionary:
	var code: String = _recipe_code(rec)
	var station: String = String(rec["station"])
	match code:
		"far", "none":
			return {"code": code, "short": tr("станок далеко") if code == "far" else tr("нет станка"),
					"reason": _station_text(station)}
		"missing":
			return {"code": code, "short": tr("не хватает"), "reason": Tr.s("Не хватает: %s.") % ", ".join(_missing(rec))}
	return {"code": "ok", "short": tr("клик — сделать") if station == "hand" else tr("клик — загрузить"), "reason": ""}


## Подсветить рецепт предмета item_id (тап по карточке «Сделай …»): список листается к
## нему, строка вспыхивает. Не хватает входа, который сам делается руками (медный слиток
## для зеркала), — подсвечивается он: сначала его.
func focus_recipe(item_id: int) -> void:
	_count_inventory()
	var list: Array = _recipes(String(STATIONS[station_tab]))
	var target: Dictionary = DB.find_recipe_for(item_id)
	if not target.is_empty() and _recipe_code(target) == "missing":
		for id in target["in"].keys():
			if _have(int(id)) >= int(target["in"][id]):
				continue
			var sub: Dictionary = DB.find_recipe_for(int(id))
			if not sub.is_empty() and list.has(sub) and _recipe_code(sub) == "ok":
				target = sub
				break
	# Рецепт не из выбранного раздела — показываем все: иначе подсвечивать было бы нечего.
	if not listed().has(target):
		set_cat(CraftCats.ALL)
	var idx: int = listed().find(target)
	if idx < 0:
		return
	scroll = clampi(idx - 1, 0, _max_scroll())
	_flash_rec = target
	_flash_ok = true
	_flash_until = Time.get_ticks_msec() + FOCUS_MS
	set_process(true)
	queue_redraw()


## Только код состояния — без строк (строка рецепта зовёт его каждый кадр).
func _recipe_code(rec: Dictionary) -> String:
	var station: String = String(rec["station"])
	if station != "hand" and _near.get(station) == null:
		return "far" if bool(_built.get(station, false)) else "none"
	for id in rec["in"].keys():
		if _have(id) < int(rec["in"][id]):
			return "missing"
	return "ok"


func _station_text(_station: String) -> String:
	return Tr.s("Крафт только руками.")


## Строка обратной связи «не хватает» с тем, как добыть первое недостающее. Одно —
## «Не хватает: Медная руда (ещё 2) — копай жилы под землёй.», несколько — «Не хватает:
## Бревно (ещё 5), Медный слиток (ещё 1). Бревно — сруби любое дерево.» ("" — хватает
## всего или сказать нечего).
func _lack_how(rec: Dictionary) -> String:
	var miss: Array = _missing(rec)
	for id in rec["in"].keys():
		if _have(id) >= int(rec["in"][id]):
			continue
		var how: String = HUD.device_words(ItemNotes.how_to_get(int(id)))
		if how == "":
			return ""
		if miss.size() == 1:
			return Tr.s("Не хватает: %s — %s.") % [String(miss[0]), how]
		return Tr.s("Не хватает: %s. %s — %s.") % [", ".join(PackedStringArray(miss)), Tr.s(DB.item_name(int(id))), how]
	return ""


## Чего не хватает: ["Медная руда (ещё 1)", …].
func _missing(rec: Dictionary) -> Array:
	var out: Array = []
	for id in rec["in"].keys():
		var short: int = int(rec["in"][id]) - _have(id)
		if short > 0:
			out.append(Tr.s("%s (ещё %d)") % [Tr.s(DB.item_name(id)), short])
	return out


## Одна строка про чертежи (#169): сколько уже есть. Имя следующего
## сюда не входит — длинное («Решётка вентиляции») резалось в «…».
func _blueprint_line() -> String:
	if Game.creative:
		return tr("Всё открыто")   # коротко: на телефоне лёжа за ней в той же строке идёт счёт строк
	return tr("Чертежи: %d из %d") % [Game.blueprints.size(), Game.blueprint_total()]


## Слово над списком: в мастерской это каталог вещей, а не рецепты.
func _list_title() -> String:
	return tr("МАСТЕРСКАЯ") if Game.creative else tr("РЕЦЕПТЫ")


# ---------------------------------------------------------------- КЭШ РЕЦЕПТОВ

func _check_cache() -> void:
	var seen_n: int = player.inv.seen_items.size() if player != null and player.inv != null else 0
	var bp_n: int = Game.blueprints.size()
	var key: int = DB.recipes.size() * 1000 + seen_n * 10 + bp_n + (50000000 if Game.creative else 0)
	# Заколдованному виден «Расколдунчик» из его породы (ADR-029 § 24).
	if player != null and player.cursed():
		key += player.cure_item * 100000000
	if _cache_size == key:
		return
	_cache_size = key
	_recipes_cache = {}


## Подписка на первое появление предмета: уведомление и сброс списка рецептов. Зовёт UI.bind, как только
## герой в мире: раньше подписывало первое открытие рюкзака, и до него «Теперь можно сделать» молчало —
## у новичка с первой рудой и после каждой загрузки.
func watch_finds(p: Player) -> void:
	if p == null or p.inv == null or p.inv == _seen_inv:
		return
	if _seen_inv != null and _seen_inv.item_first_seen.is_connected(_on_item_first_seen):
		_seen_inv.item_first_seen.disconnect(_on_item_first_seen)
	_seen_inv = p.inv
	if not _seen_inv.item_first_seen.is_connected(_on_item_first_seen):
		_seen_inv.item_first_seen.connect(_on_item_first_seen)


func _on_item_first_seen(id: int) -> void:
	_cache_size = -1
	# Стартовый набор кладут молча (main.give_starter_kit).
	if player != null and player.get("quiet_finds") == true:
		return
	var opened: Array = DB.recipes_opened_by(id, player)
	if not opened.is_empty() and not Game.creative:
		var text: String = tr("Теперь можно сделать: %s") % ItemNotes.unlock_names(opened)
		var icon: int = int(opened[0]["out"])
		if player != null and player.has_method("_notify"):
			player._notify(text, Color(0.55, 0.95, 0.7), icon)   # i18n: своему
		else:
			Game.notify(text, Color(0.55, 0.95, 0.7), icon)
	queue_redraw()


## Короткое имя входа: 2–4 слова, без «…».
func _short_name(id: int) -> String:
	var name: String = Tr.s(DB.item_name(id))
	var words: PackedStringArray = name.split(" ", false)
	if words.size() <= 2:
		return name
	return " ".join(words.slice(0, 2))


## Рецепты станции. Чертёж и подбор прячут строку целиком (#169, #171).
func _recipes(station: String) -> Array:
	if _shot_rows is Array and station == "hand":
		return _shot_rows
	_check_cache()
	if not _recipes_cache.has(station):
		var shown: Array = []
		if Game.creative and station == "hand":
			# Мастерская (ADR-011): вместо рецептов — каталог всех вещей игры, строки без входов.
			shown = Creative.catalog()
		else:
			for r in DB.recipes_for(station):
				if DB.recipe_unlocked(r, player):
					shown.append(r)
			shown = _keep_rows(station, shown)
		_recipes_cache[station] = shown
	return _recipes_cache[station]


## Строки на местах, пока окно открыто (аудит 2026-12, § 10: «список рецептов прыгает»).
## Прежние рецепты идут в том же порядке, открытые за это время — в конце: строка, по которой
## ребёнок кликает второй раз, не уезжает. fresh — открытые рецепты в порядке DB.recipes.
func _keep_rows(station: String, fresh: Array) -> Array:
	var now: Dictionary = {}
	for r in fresh:
		now[r] = true
	var rows: Array = []
	var kept: Dictionary = {}
	for r in _rows_open.get(station, []):
		if now.has(r):
			rows.append(r)
			kept[r] = true
	for r in fresh:
		if not kept.has(r):
			rows.append(r)
	if kept.is_empty():
		rows = _goals_first(rows)
	_rows_open[station] = rows
	return rows


## Окно открывают заново: список — в порядке DB.recipes, рецепты цели карточки — первыми.
func _rows_fresh() -> void:
	_rows_open.clear()
	_cache_size = -1
	_goals = _goals_now()


## Рецепты цели — в начало списка только что открытого окна. Запись игры ребёнка 21.12.2026:
## карточка звала «Сделай доску склада», всё для неё было, а рюкзак, открытый клавишей, встретил
## длинным списком, где она ничем не отличалась, — и брёвна ушли на доски.
func _goals_first(rows: Array) -> Array:
	var top: Array = []
	for id in _goals:
		for r in rows:
			if int(r["out"]) == int(id):
				top.append(r)
	if top.is_empty():
		return rows
	for r in rows:
		if not top.has(r):
			top.append(r)
	return top


## Цель сменилась с прошлого открытия окна — список с начала и там, где её рецепт виден; та же —
## прокрутка и раздел, выбранные игроком, остаются.
func _goals_lead() -> void:
	if _goals == _goals_led:
		return
	_goals_led = _goals.duplicate()
	if _goals.is_empty():
		return
	scroll = 0
	if cat != CraftCats.ALL and not CraftCats.in_cat(int(_goals[0]), cat):
		set_cat(CraftCats.ALL)


func _goals_now() -> Array:
	return [] if Game.creative or UI.hud == null else UI.hud.recipe_goals()


## HUD пересчитал карточку при открытом окне: пометка «цель» переходит на новый рецепт, а строки
## стоят, где стояли (_keep_rows).
func goals_sync() -> void:
	var now: Array = _goals_now()
	if now != _goals:
		_goals = now
		queue_redraw()


func _max_scroll() -> int:
	return maxi(0, listed().size() - maxi(1, recipe_rows()))


# ---------------------------------------------------------------- КЛИКИ

## Клик в точке pos (координаты панели). right — ПКМ, shift — с зажатым Shift.
func _click(pos: Vector2, right: bool, shift: bool = false) -> void:
	# Клик мимо окна со стопкой в руке — бросить её (правая кнопка — одну штуку). У пальца
	# окно на весь экран, полей почти нет: там бросает кнопка «бросить».
	if not held.is_empty() and not UI.touch_on and not _pr.has_point(pos):
		drop_held(1 if right else -1)
		return
	var quick: bool = shift and not right and held.is_empty()
	# Сундук
	if chest:
		for i in Chest.CAP:
			if _chest_slot_rect(i).has_point(pos):
				if _arm_inspect("chest", i, right):
					return
				if quick or _consume_latch(right):
					quick_move_chest(i)
				else:
					_click_chest(i, right)
				queue_redraw()
				return
		if _take_all_rect().has_point(pos):
			_quick_latch = false
			take_all()
			queue_redraw()
			return
		if _put_all_rect().has_point(pos):
			_quick_latch = false
			put_all()
			queue_redraw()
			return
		if _mark_rect().has_point(pos) and not right:
			_quick_latch = false
			mark_base()
			queue_redraw()
			return
		if _cargo_rect().has_point(pos) and not right:
			_quick_latch = false
			send_cargo()
			queue_redraw()
			return
		if _stash_rect().has_point(pos) and not right:
			_quick_latch = false
			toggle_stash()
			queue_redraw()
			return
		if (_lock_rect().has_point(pos) or _sign_back_rect().has_point(pos)) and not right:
			_quick_latch = false
			toggle_signs()
			queue_redraw()
			return
		for k in LockSigns.PLACES:
			if _sign_rect(k).has_point(pos):
				_quick_latch = false
				turn_sign(k, right)
				queue_redraw()
				return
		if _sign_go_rect().has_point(pos) and not right:
			_quick_latch = false
			press_signs()
			queue_redraw()
			return
		if _asks_on() and not right:
			for k in WormPets.CARGO.size():
				if _ask_rect(k).has_point(pos):
					if _arm_inspect("ask", k, right):
						return
					_quick_latch = false
					pick_ask(k)
					queue_redraw()
					return
		if _orders_on() and not right:
			for k in OrderBox.ROWS:
				if _order_rect(k).has_point(pos):
					if _arm_inspect("order", k, right):
						return
					_quick_latch = false
					pick_order(k)
					queue_redraw()
					return
		if _row_on() and not right:
			for k in 2:
				if _num_rect(k).has_point(pos):
					if _arm_inspect("num", k, right):
						return
					_quick_latch = false
					step_num(k == 1)
					queue_redraw()
					return
		if _move_rect().has_point(pos) and not right:
			_quick_latch = not _quick_latch
			queue_redraw()
			return
	if _close_rect().has_point(pos) and not right:
		close()
		return
	if _skills_rect().has_point(pos) and not right:
		open_skills()
		return
	if _sort_rect().has_point(pos) and not right:
		if not _arm_inspect("sort", 0, right):
			sort_bag()
			queue_redraw()
		return
	if _inspect_rect().has_point(pos) and not right:
		# Со стопкой в руке на месте «осмотра» стоит «бросить».
		if not held.is_empty():
			drop_held()
			# Палец остался на кнопке, а она снова «осмотр»: её подсказка сразу после броска
			# сбивала с толку. Строка внизу уже сказала, что брошено.
			mouse_pos = Vector2(-1, -1)
			return
		if _inspect.is_empty():
			_inspect = {"kind": "armed"}
		else:
			_inspect = {}
		queue_redraw()
		return
	# Инвентарь
	for i in player.inv.size:
		if _inv_slot_hit(i) and _inv_slot_rect(i).has_point(pos):
			if _arm_inspect("inv", i, right):
				return
			if quick or _consume_latch(right):
				quick_move_inv(i)
			else:
				_click_inv(i, right)
			queue_redraw()
			return
	# Разделы рецептов: тап по значку — в списке только его рецепты.
	if cats_on() and not right and recipe_rows() > 0:
		for k in _cats.size():
			if _cat_rect(k).has_point(pos):
				set_cat(int(_cats[k]))
				return
	# Рецепты: те же строки, что нарисованы (не больше recipe_rows()).
	var recipes: Array = listed()
	var first: int = mini(scroll, _max_scroll())
	for i in range(first, mini(recipes.size(), first + recipe_rows())):
		if _recipe_row_rect(i - first).has_point(pos):
			pick = i   # дальше ↑ ↓ пойдут от этой строки
			_pick_on = false
			if String(_inspect.get("kind", "")) == "armed":
				_inspect = {"kind": "recipe", "rec": recipes[i]}
			else:
				_craft(recipes[i])
			queue_redraw()
			return
	# Вкладки (одна — не рисуется и не нажимается)
	for i in (TABS.size() if TABS.size() > 1 else 0):
		if _tab_rect(i).has_point(pos):
			station_tab = i
			scroll = 0
			queue_redraw()
			return


## Защёлка «осмотр»: тап по ячейке показывает, что в ней, и стопку не берёт.
## ПКМ и мышь без защёлки по-прежнему берут. true — клик съеден осмотром.
func _arm_inspect(kind: String, index: int, right: bool) -> bool:
	if right or String(_inspect.get("kind", "")) != "armed":
		return false
	_inspect = {"kind": kind, "i": index}
	queue_redraw()
	return true


## Защёлка «переложить» на телефоне: один тап по ячейке идёт как Shift+ЛКМ.
## ПКМ и мышь без UI.touch_on защёлку не тратят.
func _consume_latch(right: bool) -> bool:
	if right or not UI.touch_on or not _quick_latch or not held.is_empty():
		return false
	_quick_latch = false
	return true


## Shift+ЛКМ по ячейке сундука: вся стопка — в инвентарь (что влезет).
func quick_move_chest(index: int) -> int:
	if chest == null:
		return 0
	if _chest_locked():
		_refuse_locked()
		return 0
	if Net.is_client():   # СЕТЬ (ADR-002): команду выполняет хост
		return _net_quick(NetCodec.Box.CHEST, index)
	var r: Dictionary = InvOps.quick_from_chest(player.inv, chest, index)
	InvOps.chest_changed(chest)
	return _op_feedback(r, -14.0)


## Shift+ЛКМ по ячейке инвентаря: с открытым сундуком — стопку в сундук,
## без сундука — из хотбара в рюкзак и обратно.
func quick_move_inv(index: int) -> int:
	if Net.is_client():   # СЕТЬ (ADR-002): команду выполняет хост
		return _net_quick(NetCodec.Box.INV, index)
	var before: Variant = _put_mark()
	var r: Dictionary = InvOps.quick_from_inv(player.inv, chest, index)
	_put_note(before)
	InvOps.chest_changed(chest)
	return _op_feedback(r, -14.0)


## «Забрать всё»: всё из сундука — в инвентарь, что влезет. Возвращает число предметов.
func take_all() -> int:
	if chest == null:
		return 0
	# Сундук соседа по миру: кнопка забирает только своё (KeeperPost.take_mine). У клиента —
	# та же команда TAKE_ALL: что отдать, решает хост.
	var post: KeeperPost = _neighbour()
	if post != null and not Net.is_client():
		var mine: Dictionary = post.take_mine(player)
		InvOps.chest_changed(chest)
		return _op_feedback(mine, -12.0)
	if post == null and _chest_locked():
		_refuse_locked()
		return 0
	if Net.is_client():   # СЕТЬ (ADR-002): команду выполняет хост
		InvOps.send(NetCodec.InvOp.TAKE_ALL, {"cell": InvOps.cell_of(chest)}, _on_net_op.bind(-12.0))
		return 0
	var r: Dictionary = InvOps.take_all(player.inv, chest)
	InvOps.chest_changed(chest)
	return _op_feedback(r, -12.0)


## «Сложить всё»: рюкзак (всё, кроме хотбара) — в сундук.
## «Сделать меткой базы». Хост переносит сам, клиент шлёт MARK. Чужой и капсульный
## кнопку не жмут: подпись уже говорит, почему нельзя.
func mark_base() -> bool:
	if chest == null or player == null:
		return false
	if not _mark_enabled():
		_feedback(_mark_label(), C_WARN)
		return false
	if player.has_method("request_base_mark"):
		return player.request_base_mark(chest)
	return false


## Кнопка «Замочек»: повесить или снять. Хост и одиночная игра меняют сами, клиент шлёт команду
## окна (InvOp.NEURON, Chest.ACT_STASH) с нужным состоянием. Что вышло — строкой обратной связи.
func toggle_stash() -> void:
	if not _stash_shown():
		return
	var box: Chest = chest
	var want: bool = not box.stash
	var fine: String = Chest.STASH_ON if want else Chest.STASH_OFF
	if Net.is_client():
		_row_send(Chest.ACT_STASH, 1 if want else 0, fine)
		return
	_row_said(box.set_stash(player, want), fine)


## Выделенный груз ряда «что носить»: тот, что выделили (_ask_sel), если он выбран; иначе — груз
## следующего рейса (или первый выбранный за ним). Его число «держать» меняют «−» и «+».
func ask_focus() -> int:
	if not _asks_on():
		return 0
	var box: RequestBox = chest
	if _ask_sel >= 0 and box.asked(_ask_sel):
		return _ask_sel
	var n: int = WormPets.CARGO.size()
	for k in n:
		var i: int = posmod(box.dir + k, n)
		if box.asked(i):
			return i
	return posmod(box.dir, n)


## Ряд «что носить»: тап по грузу k. Не выбран — выбрать (и выделить); выбран, но выделен
## другой — выделить: его число меняют «−» и «+»; выделен — снять. Так же устроен ряд ящика
## заказа: число у каждой ячейки своё (стенд завода, находка 3). Хост меняет сам, клиент шлёт
## команду (InvOp.NEURON, как у копилки). Что вышло — строкой обратной связи окна.
func pick_ask(k: int) -> void:
	if not _asks_on() or _refuse_settings():
		return
	var box: RequestBox = chest
	if box.asked(k) and k != ask_focus():
		_ask_sel = k
		var cargo: String = Tr.s(DB.item_name(int(WormPets.CARGO[k][0])))
		_feedback(tr("%s: держать %s. Число меняют «−» и «+», ещё раз — снять.") % [cargo, box.keep_text(k)], C_TEXT)
		Sfx.play("pickup", -16.0, 1.1)
		return
	# Выбрали новый груз — он и выделен; снятый или под замком (не выбрался) выделения не берёт.
	var was_on: bool = box.asked(k)
	if Net.is_client():
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(box.cell), "act": RequestBox.ACT_ASK, "arg": k},
				func(_ok: bool, said: String) -> void:
					if said != "":
						if not was_on and _row_good(said, OK_ASK):
							_ask_sel = k
						_feedback(said, C_OK if _row_good(said, OK_ASK) else C_WARN)
						queue_redraw())
		return
	var said: String = box.toggle_ask(k)
	if not was_on and box.asked(k):
		_ask_sel = k
	_row_said(said, OK_ASK)


## Что вышло из команды ряда — строкой обратной связи окна и звуком: fine — начало строки,
## которой постройка отвечает, когда всё получилось.
func _row_said(said: String, fine: String) -> void:
	# Свой ящик отвечает ключом или Tr.pack (как хост клиенту) — показываем на языке игрока.
	said = Tr.shown(said)
	if said == "":
		return
	var good: bool = _row_good(said, fine)
	if good:
		Sfx.play("pickup", -12.0)
	else:
		Sfx.play("power", -14.0, 0.7)
	_feedback(said, C_OK if good else C_WARN)


## Получилось ли: ответ начинается с fine — по-русски или в переводе (ответ уже на языке игрока:
## свой ящик — через _row_said, ящик у хоста — через InvOps).
func _row_good(said: String, fine: String) -> bool:
	return said.begins_with(fine) or said.begins_with(tr(fine))


## Клиент: команда ряда хосту (InvOp.NEURON — клетка, действие, аргумент); ответ — строкой
## обратной связи.
func _row_send(act: int, arg: int, fine: String) -> void:
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx((chest as Chest).cell), "act": act, "arg": arg},
			func(_ok: bool, said: String) -> void:
				if said != "":
					_feedback(said, C_OK if _row_good(said, fine) else C_WARN)
					queue_redraw())


## Ряд «что держать»: тап по ячейке k. С вещью в лапе — она образец заказа этой ячейки (вещь
## остаётся в лапе); с пустой лапой — ячейка выбрана: её число меняют «−» и «+». Пустая ячейка
## и второй тап по выбранной — список вещей поверх окна (UI.open_order_list, ADR-007): что
## заказать, не держа вещь в лапе; у ячейки с заказом в нём ещё «убрать заказ».
func pick_order(k: int) -> void:
	if not _orders_on() or k < 0 or k >= OrderBox.ROWS or _refuse_settings():
		return
	var box: OrderBox = chest
	if held.is_empty():
		var again: bool = _order_sel == k
		_order_sel = k
		if box.want_id[k] == IDs.I.NONE or again:
			UI.open_order_list(box, k)
			Sfx.play("pickup", -16.0, 1.1)
			queue_redraw()
			return
		if box.auto_at(k):
			_feedback(tr("%s: строку дописал сам ящик — мастеру рядом не хватает. «−» и «+» сделают её твоей.") %
					Tr.s(DB.item_name(box.want_id[k])), C_TEXT)
		else:
			_feedback(tr("%s: есть %d из %d. Число меняют «−» и «+».") % [Tr.s(DB.item_name(box.want_id[k])), box.have(box.want_id[k]),
					box.want_n[k]], C_TEXT)
		return
	_order_sel = k
	if Net.is_client():
		# Рука клиента — окно: стопка лежит в своей ячейке, хосту идёт её номер.
		if _hand_from.is_empty():
			return
		var from_box: bool = int(_hand_from[0]) == NetCodec.Box.CHEST
		_row_send(OrderBox.ACT_PICK + k, (int(_hand_from[1]) & (OrderBox.ARG_FROM_BOX - 1)) | (OrderBox.ARG_FROM_BOX if from_box else 0),
				OK_ORDER)
		return
	_row_said(box.set_order(k, held.id), OK_ORDER)


## Вещь из списка (окно образца поверх окна ящика): заказ ячейки k — вещь id, IDs.I.NONE —
## убрать заказ. Хост и одиночная — сразу, клиент — командой хосту; ответ — строкой окна.
func order_from_list(k: int, id: int) -> void:
	if not _orders_on() or k < 0 or k >= OrderBox.ROWS or _refuse_settings():
		return
	var box: OrderBox = chest
	_order_sel = k
	if Net.is_client():
		_row_send(OrderBox.list_act(k, id), OrderBox.list_arg(id), OK_ORDER)
		return
	_row_said(box.list_pick(player, k, id), OK_ORDER)
	queue_redraw()


## Кнопки «−» и «+» у ряда: у ящика заказа — число выбранной ячейки, у ящика червя —
## сколько держать каждого груза.
func step_num(up: bool) -> void:
	if _row_on() and _refuse_settings():
		return
	if _orders_on():
		var box: OrderBox = chest
		var sel: int = clampi(_order_sel, 0, OrderBox.ROWS - 1)
		if Net.is_client():
			_row_send((OrderBox.ACT_MORE if up else OrderBox.ACT_LESS) + sel, 0, OK_ORDER)
			return
		_row_said(box.step(sel, up), OK_ORDER)
	elif _asks_on():
		var rbox: RequestBox = chest
		var focus: int = ask_focus()
		if Net.is_client():
			_row_send(RequestBox.ACT_KEEP, RequestBox.keep_arg(focus, up), OK_ASK)
			return
		_row_said(rbox.step_keep(up, focus), OK_ASK)


func put_all() -> int:
	if chest == null:
		return 0
	if Net.is_client():   # СЕТЬ (ADR-002): команду выполняет хост
		InvOps.send(NetCodec.InvOp.PUT_ALL, {"cell": InvOps.cell_of(chest)}, _on_net_op.bind(-12.0))
		return 0
	var before: Variant = _put_mark()
	var r: Dictionary = InvOps.put_all(player.inv, chest)
	_put_note(before)
	InvOps.chest_changed(chest)
	return _op_feedback(r, -12.0)


# ---- Бросить вещь (docs/kids-controls.md) ----------------------------------------
## В Minecraft вещь бросают клавишей Q или кликом мимо окна, на телефоне — кнопкой. У нас
## отдать вещь другу можно было только через сундук: команда «бросить» в сети была, а нажать
## её было нечем. Теперь стопка из руки летит вперёд от героя (InvOps.drop): клик мимо окна
## (правая кнопка — одну штуку), клавиша Q, на телефоне — кнопка «бросить» в шапке.

## Бросить стопку из руки: n штук, n < 0 — всю. Возвращает, сколько брошено (у клиента
## сети — сколько попросили: бросает хост).
func drop_held(n: int = -1) -> int:
	if held.is_empty() or player == null:
		return 0
	var k: int = held.count if n < 0 else mini(n, held.count)
	if Net.is_client():   # СЕТЬ (ADR-002): рука — окно, стопка лежит в своей ячейке у хоста
		if _hand_from.is_empty():
			return 0
		var fbox: int = int(_hand_from[0])
		var fslot: int = int(_hand_from[1])
		InvOps.send(NetCodec.InvOp.DROP, {"from": fbox, "fslot": fslot, "id": held.id, "n": k,
				"cell": InvOps.cell_of(chest) if fbox == NetCodec.Box.CHEST else NetCodec.CELL_NONE},
				_on_net_op.bind(-12.0))
		_net_predict_drop(fbox, fslot, k)
		held.take(k)
		if held.is_empty():
			_hand_from = []
		queue_redraw()
		return k
	var r: Dictionary = InvOps.drop(player, _hand, 0, k)
	queue_redraw()
	return _op_feedback(r, -12.0)


## Бросить n штук прямо из ячейки (клавиша Q над ячейкой): kind — "inv" или "chest".
func drop_slot(kind: String, index: int, n: int = 1) -> int:
	if player == null or (kind == "chest" and chest == null):
		return 0
	var box: int = NetCodec.Box.CHEST if kind == "chest" else NetCodec.Box.INV
	var arr = _box_slots(box)
	if arr == null or index < 0 or index >= arr.size():
		return 0
	var s: ItemStack = arr[index]
	if s.is_empty():
		return 0
	if kind == "chest" and _chest_locked():
		_refuse_locked()
		return 0
	var k: int = mini(n, s.count)
	if Net.is_client():   # СЕТЬ (ADR-002): бросает хост
		InvOps.send(NetCodec.InvOp.DROP, {"from": box, "fslot": index, "id": s.id, "n": k,
				"cell": InvOps.cell_of(chest) if box == NetCodec.Box.CHEST else NetCodec.CELL_NONE},
				_on_net_op.bind(-12.0))
		_net_predict_drop(box, index, k)
		queue_redraw()
		return k
	var r: Dictionary = InvOps.drop(player, arr, index, k)
	if box == NetCodec.Box.CHEST:
		InvOps.chest_changed(chest)
	queue_redraw()
	return _op_feedback(r, -12.0)


## Клиент: прогноз броска — стопка в своём рюкзаке убывает сразу, а не через круг до хоста
## (иначе брошенное на миг «возвращалось» в ячейку). Хост на любую команду отвечает свежим
## рюкзаком (InvOps._on_cmd): отказ — и прогноз откатится. Сундук не трогаем: при отказе
## «сундук далеко» его содержимое хост не присылает.
func _net_predict_drop(box: int, index: int, n: int) -> void:
	if box != NetCodec.Box.INV or player == null:
		return
	var arr: Array = player.inv.slots
	if index < 0 or index >= arr.size():
		return
	(arr[index] as ItemStack).take(n)
	player.inv.changed.emit()


## Клавиша Q при открытом окне: стопка в руке — бросить её; рука пуста — одну штуку из
## ячейки под курсором (как в Minecraft). true — что-то брошено.
func drop_key() -> bool:
	if not held.is_empty():
		return drop_held() > 0
	var t: Dictionary = _hover_target()
	var kind: String = String(t.get("kind", ""))
	if kind != "inv" and kind != "chest":
		return false
	return drop_slot(kind, int(t["i"]), 1) > 0


## Итог команды InvOps ({n, text, tone}) — звук и строка обратной связи. Возвращает n.
func _op_feedback(r: Dictionary, volume_db: float) -> int:
	var n: int = int(r["n"])
	if n > 0:
		Sfx.play("pickup", volume_db)
	if String(r["text"]) != "":
		_feedback(String(r["text"]), _tone_color(int(r["tone"])))
	return n


func _tone_color(tone: int) -> Color:
	match tone:
		InvOps.Tone.OK:
			return C_OK
		InvOps.Tone.WARN:
			return C_WARN
		InvOps.Tone.BAD:
			return C_BAD
		InvOps.Tone.DIM:
			return C_DIM
		InvOps.Tone.ERR:
			return Color(1.0, 0.6, 0.4)
	return C_TEXT


func _click_inv(index: int, right: bool) -> void:
	# Запертая ячейка («Большой рюкзак»): забрать оттуда можно, положить — нет.
	if not player.inv.is_open(index) and not held.is_empty():
		_feedback(Tr.s(InvOps.LOCKED_SLOT), C_WARN, {}, false)
		return
	# Пустая рука по замочку — сразу к навыку, который его откроет.
	if not right and not player.inv.is_open(index) and player.inv.slots[index].is_empty() and skills_on():
		open_skills(Skills.BAG)
		return
	# Клиент: рука держит стопку из сундука, а в ячейке прокатное — обмен унёс бы его в сундук.
	if Net.is_client() and not _hand_from.is_empty() and int(_hand_from[0]) == NetCodec.Box.CHEST \
			and Balance.rented(player.inv.slots[index].id):
		_feedback(Tr.s(InvOps.RENT_STAYS), C_WARN, {}, false)
		return
	if Net.is_client():   # СЕТЬ (ADR-002): рука — окно, перекладывает хост
		_net_click(NetCodec.Box.INV, index, right)
		return
	_click_slot(player.inv.slots, index, right, not right)


func _click_chest(index: int, right: bool) -> void:
	if not held.is_empty() and Balance.rented(held.id):
		_feedback(Tr.s(InvOps.RENT_STAYS), C_WARN, {}, false)
		return
	# Запертый сундук: положить в пустую ячейку или к такой же стопке можно; взять и обменять
	# стопку на лежащую — нет (как решит и хост: InvOps._takes_from_locked).
	if _chest_locked():
		var there: ItemStack = chest.slots[index]
		if held.is_empty() and there.is_empty():
			return
		if held.is_empty() or (not there.is_empty() and not there.same(held.id, held.dna)):
			_refuse_locked()
			return
	if Net.is_client():   # СЕТЬ (ADR-002): рука — окно, перекладывает хост
		_net_click(NetCodec.Box.CHEST, index, right)
		return
	var before: Variant = _put_mark()
	_click_slot(chest.slots, index, right, true)
	_put_note(before)
	InvOps.chest_changed(chest)


## ЛКМ — взять стопку в руку / положить / обменять с рукой, ПКМ — взять половину /
## положить по одному. swap — другой предмет меняется с рукой (у сундука — и по ПКМ).
func _click_slot(arr: Array, index: int, right: bool, swap: bool) -> void:
	var slot: ItemStack = arr[index]
	if held.is_empty():
		if slot.is_empty():
			return
		InvOps.xfer(arr, index, _hand, 0, int(ceil(float(slot.count) * 0.5)) if right else slot.count)
		return
	var one: bool = right and (slot.is_empty() or slot.same(held.id, held.dna))
	InvOps.xfer(_hand, 0, arr, index, 1 if one else held.count, swap)


## Обратная связь: строка внизу панели (HUD с уведомлениями панель закрывает),
## вспышка строки рецепта rec и, если notify, то же сообщение в журнал HUD.
func _feedback(text: String, col: Color, rec: Dictionary = {}, ok: bool = true, notify: bool = false) -> void:
	last_feedback = HUD.touch_skill_path(text)
	_toast_col = col
	var now: int = Time.get_ticks_msec()
	_toast_until = now + TOAST_MS
	if not rec.is_empty():
		_flash_rec = rec
		_flash_ok = ok
		_flash_until = now + FLASH_MS
	if notify:
		Game.notify(text, col)
	set_process(true)
	queue_redraw()


func _craft(rec: Dictionary) -> void:
	_scan_stations()
	_count_inventory()
	var st: Dictionary = _recipe_status(rec)
	if String(st["code"]) != "ok":
		# Клик или тап по рецепту — самый короткий способ спросить «почему нельзя». Строка
		# договаривает, как добыть первое, чего не хватает, — если влезает по ширине окна.
		var why: String = String(st["reason"])
		var how: String = _lack_how(rec) if String(st["code"]) == "missing" else ""
		if how != "" and _w(how, UI.FONT["small"]) <= _panel_size().x - 32.0:
			why = how
		_feedback(why, Color(1.0, 0.6, 0.4), rec, false, true)
		return
	var station: String = String(rec["station"])
	if Net.is_client():   # СЕТЬ (ADR-002): крафт выполняет хост у прокси, итог — ответом
		InvOps.send(NetCodec.InvOp.CRAFT, {"recipe": DB.recipes.find(rec), "times": 1}, _on_net_craft.bind(rec))
		return
	var r: Dictionary = InvOps.do_craft(player, rec, _near.get(station))
	_feedback(String(r["text"]), _tone_color(int(r["tone"])), rec, true, true)
	Sfx.play("craft", -6.0)


# ------------------------------------------------- СЕТЬ (ADR-002)
## Клиент (MP-G, #91, § 4.2.7): ячейки пишет хост — панель шлёт команды InvOps и
## показывает итог. «Рука» — состояние окна: стопка лежит в своей ячейке (_hand_from),
## ячейка рисуется за вычетом руки; клик по другой ячейке — команда move. Перекладывание
## панель сразу повторяет у себя тем же InvOps.xfer (прогноз), свежий INV и CHEST хоста
## его подтверждают или откатывают (опоздали — отказ и свежее содержимое).

## Клиент: откуда стопка в руке — [Box, слот]; пусто — рука пуста.
var _hand_from: Array = []


func _net_drop_hand() -> void:
	held = ItemStack.new()
	_hand_from = []


func _box_slots(box: int):
	if box == NetCodec.Box.CHEST:
		return chest.slots if chest else null
	return player.inv.slots if player else null


## Ячейка, как её рисовать: у клиента — без стопки, что сейчас «в руке».
func _shown(arr: Array, box: int, i: int) -> ItemStack:
	var s: ItemStack = arr[i]
	if _hand_from.is_empty() or int(_hand_from[0]) != box or int(_hand_from[1]) != i:
		return s
	return ItemStack.new(s.id, s.count - held.count, s.dna) if s.count > held.count else ItemStack.new()


## Рука клиента указывает на ячейку, которую мог изменить хост (другой игрок забрал
## стопку из сундука): предмета там нет — рука пуста, стало меньше — в руке столько же.
func _net_check_hand() -> void:
	if _hand_from.is_empty() or InvOps.pending_count() > 0:
		return
	var arr = _box_slots(int(_hand_from[0]))
	var s: ItemStack = arr[int(_hand_from[1])] if arr != null else null
	if s == null or s.is_empty() or not s.same(held.id, held.dna):
		_net_drop_hand()
	elif s.count < held.count:
		held.count = s.count


func _net_click(box: int, index: int, right: bool) -> void:
	var arr = _box_slots(box)
	if arr == null:
		return
	var slot: ItemStack = arr[index]
	if held.is_empty():
		if slot.is_empty():
			return
		held = ItemStack.new(slot.id, int(ceil(float(slot.count) * 0.5)) if right else slot.count, slot.dna)
		_hand_from = [box, index]
		return
	var fbox: int = int(_hand_from[0])
	var fi: int = int(_hand_from[1])
	if fbox == box and fi == index:
		# Обратно в свою ячейку: стопка и не уходила.
		if right:
			held.take(1)
		else:
			held = ItemStack.new()
		if held.is_empty():
			_hand_from = []
		return
	var src = _box_slots(fbox)
	if src == null:
		_net_drop_hand()
		return
	var same: bool = slot.is_empty() or slot.same(held.id, held.dna)
	var swap: bool = box == NetCodec.Box.CHEST or not right
	if not same:
		if not swap:
			return
		if (src[fi] as ItemStack).count != held.count:
			_feedback(tr("Обменять можно только всю стопку: сначала положи её в пустую ячейку."), C_WARN)
			return
	var n: int = 1 if right and same else held.count
	var id: int = held.id
	var k: int = InvOps.xfer(src, fi, arr, index, n, swap)
	if k <= 0:
		return
	InvOps.send(NetCodec.InvOp.MOVE, {"from": fbox, "fslot": fi, "to": box, "tslot": index, "id": id,
			"n": n, "flags": NetCodec.MOVE_SWAP if swap and not same else 0, "cell": InvOps.cell_of(chest)},
			_on_net_move)
	if not same:
		# Обмен: в руке теперь стопка, что лежала в «куда» — она уже в ячейке руки.
		var now_src: ItemStack = src[fi]
		held = ItemStack.new(now_src.id, now_src.count, now_src.dna)
	else:
		held.take(k)
		if held.is_empty():
			_hand_from = []


## Shift+ЛКМ у клиента: стопка целиком «в другое место» — хост решает куда.
func _net_quick(box: int, index: int) -> int:
	var arr = _box_slots(box)
	if arr == null:
		return 0
	var s: ItemStack = arr[index]
	if s.is_empty():
		return 0
	InvOps.send(NetCodec.InvOp.MOVE, {"from": box, "fslot": index,
			"to": NetCodec.Box.INV if box == NetCodec.Box.CHEST or chest == null else NetCodec.Box.CHEST,
			"tslot": NetCodec.SLOT_AUTO, "id": s.id, "n": s.count, "cell": InvOps.cell_of(chest)},
			_on_net_op.bind(-14.0))
	return 0


func _on_net_op(ok: bool, text: String, volume_db: float) -> void:
	if ok:
		Sfx.play("pickup", volume_db)
	if text != "":
		_feedback(text, C_OK if ok else C_BAD)


func _on_net_move(ok: bool, text: String) -> void:
	if not ok and text != "":
		_feedback(text, C_BAD)
	_net_check_hand()
	queue_redraw()


func _on_net_craft(ok: bool, text: String, rec: Dictionary) -> void:
	_feedback(text, C_OK if ok else Color(1.0, 0.6, 0.4), rec, ok, true)
	if ok:
		Sfx.play("craft", -6.0)
