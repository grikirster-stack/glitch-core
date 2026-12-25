class_name SamplePanel
extends Control
## Окно образца (ADR-007, этап 0): что делать мастеру у верстака и что возить тележке — из
## списка, без вещи в лапе. Открывает его E у своего (или ничьего) верстака и тележки, когда в
## лапе не вещь, которую E поставит образцом сразу (Player._local_interaction_input).
##   * наверху — чем занят работник: строка, которую раньше говорила E; работника окно, как и
##     E, гладит (Workplace.greet);
##   * сетка вещей — значок и название, нынешний образец в светлой рамке; у верстака первая
##     клетка — «без образца», дальше всё, что хозяин умеет делать лапками; у тележки — «всё
##     подряд», вещи из сундука за ней и из рюкзака (Workplace.sample_choices);
##   * у верстака — очередь образцов (WorkBench.queue): нажал на вещь — она встала в очередь,
##     ещё раз — ушла; на клетке вещи из очереди — её номер в углу;
##   * прокрутка — колесо, ↑ ↓, кнопки ▲ ▼ справа от сетки, на телефоне — вести пальцем;
##     вещь выбирается отпусканием: палец, который листает, вещь не выбирает;
##   * внизу — что сейчас делает мастер и из чего (тележка — что возит) или ответ на выбор.
## Выбор — Workplace.pick_sample: хост и одиночная — сразу, клиент — InvOp.NEURON. Окно
## забирает ввод у мира, как окно нейрона (UI.blocking()).
##
## То же окно выбирает вещь заказа ячейки ряда ящика заказа (open_order, ADR-007): поверх окна
## ящика, которое остаётся открытым; в сетке — OrderBox.order_choices, у ячейки с заказом первой
## клеткой «убрать заказ». Выбрал — окно закрылось, заказ ставит окно ящика
## (InventoryPanel.order_from_list); закрылось окно ящика — закрывается и список.

## Наименьшая раскладка: ПК, телефон лёжа, экран стоя. Окно занимает весь экран
## (UI.place_window); шире и выше MAX_* оно не растягивается — излишек уходит в поля.
const MIN_DESK: Vector2 = Vector2(660, 480)
const MIN_WIDE: Vector2 = Vector2(720, 440)
const MIN_TALL: Vector2 = Vector2(520, 800)
const MAX_COLS: Vector2 = Vector2(940, 600)
const MAX_TALL: Vector2 = Vector2(640, 920)
## Клетка вещи: высота и наименьшая ширина, зазор между клетками, поля окна (px).
const CELL_H: float = 92.0
const CELL_MIN_W: float = 100.0
const GAP: float = 6.0
const PAD: float = 16.0
## Шапка (заголовок и строка работника) и подвал (строка образца и клавиши).
const HEAD_H: float = 96.0
const FOOT_H: float = 82.0
## Колонка прокрутки справа от сетки: ширина и высота кнопок ▲ ▼.
const BAR_W: float = 44.0
const BAR_BTN_H: float = 44.0
const LABEL_LINES: int = 2
## Дальше этого палец ушёл от точки касания — это прокрутка, а не выбор (px окна).
const DRAG_STEP: float = 10.0
## Герой отошёл от места дальше — окно закрывается само (px мира).
const REACH: float = 100.0
## Как часто окно перечитывает список, с: сундук за тележкой и рюкзак меняются.
const LIST_EVERY: float = 0.5
const C_BG: Color = Color(0.07, 0.08, 0.11, 0.97)
const C_EDGE: Color = Color(0.86, 0.64, 0.38, 0.9)
const C_TEXT: Color = Color(0.96, 0.93, 0.85)
const C_DIM: Color = Color(0.62, 0.64, 0.7)
const C_BTN: Color = Color(0.17, 0.16, 0.19)
const C_ON: Color = Color(1.0, 0.86, 0.45)
const C_NOTE: Color = Color(1.0, 0.85, 0.55)

var player = null
var place: Workplace = null
## Ящик заказа и ячейка его ряда, для которой окно выбирает вещь (null — окно места работника).
var order_box: OrderBox = null
var order_row: int = -1
## Первая видимая строка сетки.
var scroll: int = 0
## Ответ на выбор (на языке игрока) и сколько ему ещё висеть, с.
var note: String = ""
var _note_t: float = 0.0
## Вещи окна (Workplace.sample_choices) и когда перечитать их.
var _list: Array = []
var _list_t: float = 0.0
var _opened_frame: int = -1000
## Нажатие на сетку: где, ушёл ли палец дальше DRAG_STEP и сколько прокрутки накопил.
var _press_at: Vector2 = Vector2.INF
var _dragged: bool = false
var _drag_acc: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## Открыть ли окно по E (Player._local_interaction_input): верстак или тележка — свои или
## ничьи, а в лапе не вещь, которую E поставит образцом сразу (Workplace.quick_sample).
static func wants(m, hero) -> bool:
	if m == null or not is_instance_valid(m) or not (m is Workplace):
		return false
	var w: Workplace = m
	if not w.takes_sample() or (w.owner_uid >= 0 and not w.mine(hero)):
		return false
	return not w.quick_sample(hero)


func open(p, m: Workplace) -> void:
	player = p
	place = m
	order_box = null
	order_row = -1
	note = ""
	_note_t = 0.0
	scroll = 0
	_opened_frame = Engine.get_physics_frames()
	_press_at = Vector2.INF
	_lay_key = []
	visible = true
	_refresh()
	show_current()
	# E у места гладила работника — окно, открытое той же E, гладит тоже.
	m.greet(p)
	queue_redraw()


## Вещь заказа ячейки row ящика box — из списка, поверх окна ящика (UI.open_order_list).
func open_order(p, box: OrderBox, row: int) -> void:
	player = p
	place = null
	order_box = box
	order_row = row
	note = ""
	_note_t = 0.0
	scroll = 0
	_opened_frame = Engine.get_physics_frames()
	_press_at = Vector2.INF
	_lay_key = []
	visible = true
	_refresh()
	show_current()
	queue_redraw()


func close() -> void:
	visible = false
	place = null
	order_box = null
	order_row = -1
	_press_at = Vector2.INF


## Окно открыто поверх окна ящика заказа (выбор вещи заказа).
func over_panel() -> bool:
	return visible and order_box != null


## Вещи окна: номера по порядку, IDs.I.NONE — «без образца» у верстака, «всё подряд» у тележки.
func choices() -> Array:
	return _list


func _refresh() -> void:
	_list_t = LIST_EVERY
	if _box_ok():
		_list = order_box.order_choices(player, order_row)
	else:
		_list = place.sample_choices(player) if place != null and is_instance_valid(place) else []
	scroll = clampi(scroll, 0, max_scroll())


func _now() -> int:
	if _box_ok():
		return order_box.want_id[order_row]
	return place.sample_now() if place != null and is_instance_valid(place) else IDs.I.NONE


func _bench() -> bool:
	return place is WorkBench


## Номер вещи id в очереди образцов верстака (0 — не в очереди или образец один: тогда окно
## такое же, как до очереди; у тележки и ящика очереди нет).
func rank_of(id: int) -> int:
	if order_box != null or place == null or not is_instance_valid(place) or not (place is WorkBench):
		return 0
	var bench: WorkBench = place
	return bench.sample_rank(id) if bench.queue.size() > 1 else 0


func _box_ok() -> bool:
	return order_box != null and is_instance_valid(order_box) and order_row >= 0 and order_row < OrderBox.ROWS


## Пролистать так, чтобы нынешний образец был виден.
func show_current() -> void:
	_layout()
	var i: int = _list.find(_now())
	if i < 0:
		return
	var row: int = i / _cols
	if row < scroll:
		scroll = row
	elif row >= scroll + _rows_vis:
		scroll = row - _rows_vis + 1
	scroll = clampi(scroll, 0, max_scroll())


func _process(delta: float) -> void:
	if not visible:
		return
	if _note_t > 0.0:
		_note_t -= delta
		if _note_t <= 0.0:
			note = ""
	# Список вещи заказа живёт, пока открыто окно этого ящика: закрыли его (E, Esc, отошёл,
	# ящик сняли) — список закрывается следом.
	if order_box != null:
		if not _box_ok() or order_box.is_queued_for_deletion() or player == null or not is_instance_valid(player) \
				or UI.panel == null or not UI.panel.visible or UI.panel.chest != order_box:
			close()
			return
	# Отошёл, место сняли или оно стало чужим — окно само закрывается.
	elif place == null or not is_instance_valid(place) or place.is_queued_for_deletion() \
			or player == null or not is_instance_valid(player) \
			or place.global_position.distance_to(player.global_position) > REACH \
			or (place.owner_uid >= 0 and not place.mine(player)):
		close()
		return
	_list_t -= delta
	if _list_t <= 0.0:
		_refresh()
	queue_redraw()


## Наименьший размер окна для места room (px холста): по нему UI подбирает коэффициент.
static func min_size(room: Vector2, touch: bool) -> Vector2:
	if room.y > room.x * 1.1:
		return MIN_TALL
	return MIN_WIDE if touch else MIN_DESK


# ------------------------------------------------------------------ РАСКЛАДКА

## Окно, сетка, колонка прокрутки (координаты окна); столбцы и видимые строки сетки.
var _pr: Rect2 = Rect2(Vector2.ZERO, MIN_DESK)
var _grid: Rect2 = Rect2()
var _bar: Rect2 = Rect2()
var _cols: int = 5
var _rows_vis: int = 3
var _cell_w: float = CELL_MIN_W
var _lay_key: Array = []


func _layout() -> void:
	var key: Array = [size, scale.x * UI.ui_scale, UI.touch_on]
	if key == _lay_key:
		return
	_lay_key = key
	var room: Vector2 = UI.window_room().size
	var tall: bool = room.y > room.x * 1.1
	_pr = UI.window_rect(self, MAX_TALL if tall else MAX_COLS)
	_pr.size = _pr.size.max(min_size(room, UI.touch_on))
	var o: Vector2 = _pr.position
	var top: float = o.y + HEAD_H
	var bottom: float = o.y + _pr.size.y - FOOT_H
	var gw: float = _pr.size.x - 2.0 * PAD - BAR_W - GAP
	_cols = clampi(int(floor((gw + GAP) / (CELL_MIN_W + GAP))), 3, 9)
	_cell_w = floorf((gw - GAP * float(_cols - 1)) / float(_cols))
	_rows_vis = maxi(1, int(floor((bottom - top + GAP) / (CELL_H + GAP))))
	var gh: float = float(_rows_vis) * (CELL_H + GAP) - GAP
	_grid = Rect2(o.x + PAD, top, float(_cols) * (_cell_w + GAP) - GAP, gh)
	_bar = Rect2(o.x + _pr.size.x - PAD - BAR_W, top, BAR_W, gh)


## Столбцов и видимых строк сетки сейчас (сценарии).
func grid_size() -> Vector2i:
	_layout()
	return Vector2i(_cols, _rows_vis)


func window_rect() -> Rect2:
	_layout()
	return _pr


func rows_total() -> int:
	_layout()
	return maxi(1, (_list.size() + _cols - 1) / _cols)


func max_scroll() -> int:
	return maxi(0, rows_total() - _rows_vis)


## Клетка вещи номер i списка (Rect2() — она не на экране).
func cell_rect(i: int) -> Rect2:
	_layout()
	if i < 0 or i >= _list.size():
		return Rect2()
	var row: int = i / _cols - scroll
	if row < 0 or row >= _rows_vis:
		return Rect2()
	var col: int = i % _cols
	return Rect2(_grid.position.x + float(col) * (_cell_w + GAP), _grid.position.y + float(row) * (CELL_H + GAP),
			_cell_w, CELL_H)


## Кнопки окна: имя → прямоугольник (сценарии и съёмка жмут их по имени): close, up, down и
## видимые клетки pick:<номер в списке>.
func buttons() -> Dictionary:
	_layout()
	var o: Vector2 = _pr.position
	var close_size: Vector2 = Vector2(48.0, 44.0) if UI.touch_on else Vector2(36.0, 36.0)
	var out: Dictionary = {
		"close": Rect2(o + Vector2(_pr.size.x - 12.0 - close_size.x, 7.0), close_size),
		"up": Rect2(_bar.position, Vector2(BAR_W, BAR_BTN_H)),
		"down": Rect2(Vector2(_bar.position.x, _bar.end.y - BAR_BTN_H), Vector2(BAR_W, BAR_BTN_H)),
	}
	for i in range(scroll * _cols, mini(_list.size(), (scroll + _rows_vis) * _cols)):
		out["pick:%d" % i] = cell_rect(i)
	return out


# ------------------------------------------------------------------ ВВОД

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			scroll_by(-1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		accept_event()
		if mb.pressed:
			if mb.device == InputEvent.DEVICE_ID_EMULATION and UI.open_guard(_opened_frame):
				return
			_layout()
			# Кнопки — по нажатию; клетка сетки — по отпусканию, если палец не листал.
			if _grid.has_point(mb.position):
				_press_at = mb.position
				_dragged = false
				_drag_acc = 0.0
			else:
				click(mb.position)
		else:
			if _press_at != Vector2.INF and not _dragged:
				click(mb.position)
			_press_at = Vector2.INF
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		_drag(sd.relative.y, sd.position)
		accept_event()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		# Касание приходит и событием экрана, и мышью-эмуляцией: листаем один раз.
		if mm.device != InputEvent.DEVICE_ID_EMULATION and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_drag(mm.relative.y, mm.position)


## Палец (или зажатая ЛКМ) ведёт по сетке: строка за строкой, как в тетради схем.
func _drag(dy: float, pos: Vector2) -> void:
	if _press_at == Vector2.INF:
		return
	if pos.distance_to(_press_at) > DRAG_STEP:
		_dragged = true
	_drag_acc += dy
	var step_h: float = CELL_H + GAP
	while absf(_drag_acc) >= step_h:
		var step: int = -1 if _drag_acc > 0.0 else 1
		_drag_acc += step_h * float(step)
		scroll = clampi(scroll + step, 0, max_scroll())
	queue_redraw()


## Клик или тап по окну (сценарии зовут напрямую).
func click(pos: Vector2) -> void:
	var bs: Dictionary = buttons()
	for name in bs:
		if (bs[name] as Rect2).has_point(pos):
			press(String(name))
			return


## Кнопка по имени: close, up, down, pick:<номер в списке>.
func press(name: String) -> void:
	match name:
		"close":
			close()
			return
		"up", "down":
			scroll_by(-1 if name == "up" else 1)
			Sfx.play("pickup", -16.0, 1.1)
			return
	if name.begins_with("pick:"):
		var i: int = int(name.substr(5))
		if i >= 0 and i < _list.size():
			pick(int(_list[i]))


## Клавиши окна (UI._input): ↑ ↓ — строка, Page Up / Page Down — экран. true — клавиша окна.
func key(code: int) -> bool:
	match code:
		KEY_UP:
			scroll_by(-1)
		KEY_DOWN:
			scroll_by(1)
		KEY_PAGEUP:
			scroll_by(-_rows_vis)
		KEY_PAGEDOWN:
			scroll_by(_rows_vis)
		_:
			return false
	return true


func scroll_by(n: int) -> void:
	scroll = clampi(scroll + n, 0, max_scroll())
	queue_redraw()


## Выбрать образец id (IDs.I.NONE — «без образца» / «всё подряд»). В списке вещи заказа —
## вещь заказа ячейки (IDs.I.NONE — убрать заказ): её ставит окно ящика, список закрывается.
func pick(id: int) -> void:
	if order_box != null:
		var row: int = order_row
		var ok_box: bool = _box_ok()
		close()
		if ok_box and UI.panel != null and UI.panel.visible:
			UI.panel.order_from_list(row, id)
		return
	if place == null or not is_instance_valid(place):
		return
	place.pick_sample(player, id, func(said: String) -> void:
		_say(said))
	Sfx.play("pickup", -12.0, 1.25)
	queue_redraw()


func _say(s: String) -> void:
	if s == "":
		return
	note = s
	_note_t = 6.0
	queue_redraw()


# ------------------------------------------------------------------ СТРОКИ

func title() -> String:
	if order_box != null:
		return tr("ЯЩИК ЗАКАЗА — что держать")
	return tr("ВЕРСТАК — что делать мастеру") if _bench() else tr("ТЕЛЕЖКА — что возить")


## Подпись клетки: название вещи; IDs.I.NONE — «без образца», «всё подряд» или «убрать заказ».
func label_of(id: int) -> String:
	if id == IDs.I.NONE:
		if order_box != null:
			return tr("убрать заказ")
		return tr("без образца") if _bench() else tr("всё подряд")
	return Tr.lower(tr(DB.item_name(id)))


## Строка под заголовком: чем занят работник; в списке вещи заказа — что заказано в ящике.
func status_line() -> String:
	if order_box != null:
		return order_box.orders_line() if _box_ok() else ""
	return place.status_line() if place != null and is_instance_valid(place) else ""


## Что сейчас: делает мастер и из чего, возит тележка; что заказано в этой ячейке.
func now_line() -> String:
	var id: int = _now()
	if order_box != null:
		if id == IDs.I.NONE:
			return tr("Ячейка пуста: выбери вещь — закажется %d, число поменяешь «−» и «+».") % OrderBox.DEFAULT_COUNT
		return tr("В ячейке: %s × %d. Выбери другую вещь или убери заказ.") % [Tr.lower(tr(DB.item_name(id))),
				order_box.want_n[order_row]]
	if _bench():
		if id == IDs.I.NONE:
			return tr("Образца нет: мастер ждёт. Выбери, что ему делать.")
		var q: PackedInt32Array = (place as WorkBench).queue
		if q.size() > 1:
			var names: PackedStringArray = PackedStringArray()
			for v in q:
				names.append(Tr.lower(tr(DB.item_name(v))))
			return tr("Очередь: %s. Сейчас: %s.") % [", ".join(names), Tr.lower(tr(DB.item_name(id)))]
		var r: Dictionary = WorkBench.recipe_for(id, null)
		if r.is_empty():
			return tr("Сейчас: %s") % Tr.lower(tr(DB.item_name(id)))
		return tr("Сейчас: %s — из: %s") % [Tr.lower(tr(DB.item_name(id))), WorkBench.needs_text(r)]
	if id == IDs.I.NONE:
		return tr("Сейчас тележка возит всё подряд.")
	return tr("Сейчас тележка возит только: %s.") % Tr.lower(tr(DB.item_name(id)))


func keys_line() -> String:
	if _bench() and order_box == null:
		return tr("Тап — в очередь или из неё   веди пальцем — листать   × — закрыть") if UI.touch_on \
				else tr("ЛКМ — в очередь или из неё   колесо, ↑ ↓ — листать   E / Esc — закрыть")
	return tr("Тап — выбрать   веди пальцем — листать   × — закрыть") if UI.touch_on \
			else tr("ЛКМ — выбрать   колесо, ↑ ↓ — листать   E / Esc — закрыть")


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if not _box_ok() and (place == null or not is_instance_valid(place)):
		return
	_layout()
	var o: Vector2 = _pr.position
	var font: Font = ThemeDB.fallback_font
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var ft: int = UI.FONT["title"]
	var bs: Dictionary = buttons()
	var pw: float = _pr.size.x
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, C_BG)
	draw_rect(_pr, C_EDGE, false, 2.0)
	var cr: Rect2 = bs["close"]
	draw_string(font, o + Vector2(PAD, 34.0), title(), HORIZONTAL_ALIGNMENT_LEFT, cr.position.x - o.x - PAD - 12.0,
			ft - 6, C_TEXT)
	draw_rect(cr, Color(0.16, 0.14, 0.12))
	draw_rect(cr, C_EDGE, false, 1.0)
	var cc: Vector2 = cr.get_center()
	draw_line(cc - Vector2(8, 8), cc + Vector2(8, 8), C_TEXT, 3.0)
	draw_line(cc + Vector2(8, -8), cc + Vector2(-8, 8), C_TEXT, 3.0)
	# Чем занят работник — до двух строк мелким кеглем.
	draw_multiline_string(font, Vector2(o.x + PAD, o.y + 52.0 + font.get_ascent(fs)), status_line(),
			HORIZONTAL_ALIGNMENT_LEFT, pw - 2.0 * PAD, fs, 2, C_DIM)
	var now: int = _now()
	for i in range(scroll * _cols, mini(_list.size(), (scroll + _rows_vis) * _cols)):
		_draw_cell(cell_rect(i), int(_list[i]), int(_list[i]) == now, font, fs, rank_of(int(_list[i])))
	_draw_bar(bs)
	# Подвал: ответ на выбор (до двух строк) или что сейчас; ниже — клавиши.
	var foot: float = _pr.end.y - FOOT_H + 10.0
	if note != "":
		draw_multiline_string(font, Vector2(o.x + PAD, foot + font.get_ascent(fs)), note, HORIZONTAL_ALIGNMENT_LEFT,
				pw - 2.0 * PAD, fs, 2, C_NOTE)
	else:
		draw_string(font, Vector2(o.x + PAD, foot + font.get_ascent(fb)), now_line(), HORIZONTAL_ALIGNMENT_LEFT,
				pw - 2.0 * PAD, fb, C_TEXT)
	draw_string(font, Vector2(o.x + PAD, _pr.end.y - 12.0), keys_line(), HORIZONTAL_ALIGNMENT_LEFT, pw - 2.0 * PAD, fs, C_DIM)


## Клетка вещи: значок, под ним название (до LABEL_LINES строк); нынешний образец — в светлой
## рамке, вещь из очереди верстака — в рамке потоньше и с номером в углу (rank, 0 — не в очереди).
func _draw_cell(r: Rect2, id: int, now: bool, font: Font, fs: int, rank: int = 0) -> void:
	if not r.has_area():
		return
	draw_rect(r, C_BTN)
	if now:
		draw_rect(r, C_ON, false, 3.0)
	elif rank > 0:
		draw_rect(r, C_ON * Color(1, 1, 1, 0.7), false, 2.0)
	else:
		draw_rect(r, C_EDGE * Color(1, 1, 1, 0.55), false, 1.0)
	if rank > 0:
		var badge: Rect2 = Rect2(r.position + Vector2(4.0, 4.0), Vector2(20.0, 20.0))
		draw_rect(badge, C_ON)
		draw_string(font, Vector2(badge.position.x, badge.position.y + (badge.size.y + font.get_ascent(fs) - font.get_descent(fs)) * 0.5),
				str(rank), HORIZONTAL_ALIGNMENT_CENTER, badge.size.x, fs, C_BG)
	var label: String = label_of(id)
	var line: float = font.get_height(fs)
	var lines: int = clampi(int(round(font.get_multiline_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 6.0, fs).y
			/ line)), 1, LABEL_LINES)
	var icon: float = minf(40.0, r.size.y - float(LABEL_LINES) * line - 14.0)
	var at: Vector2 = Vector2(floorf(r.get_center().x - icon * 0.5), r.position.y + 7.0)
	if id == IDs.I.NONE:
		if _bench() or order_box != null:
			# «Без образца» и «убрать заказ»: пустая рамка, перечёркнутая наискось.
			var box: Rect2 = Rect2(at, Vector2(icon, icon)).grow(-4.0)
			draw_rect(box, C_DIM, false, 2.0)
			draw_line(box.position + Vector2(box.size.x, 0.0), box.position + Vector2(0.0, box.size.y), C_DIM, 2.0)
		else:
			# «Всё подряд»: три разные вещи разом.
			var third: float = floorf(icon / 3.0)
			draw_rect(Rect2(at.x, at.y + icon - third, third, third), Color("#3A3340"))
			draw_rect(Rect2(at.x + third + 1.0, at.y + third, third, third), Color("#C89260"))
			draw_rect(Rect2(at.x + 2.0 * third + 2.0, at.y + icon - third, third, third), Color("#E0483E"))
	else:
		var tex: Texture2D = DB.item_texture(id)
		if tex != null:
			draw_texture_rect(tex, Rect2(at, Vector2(icon, icon)), false)
	var top: float = at.y + icon + 4.0 + (line * 0.5 if lines == 1 else 0.0)
	draw_multiline_string(font, Vector2(r.position.x + 3.0, top + font.get_ascent(fs)), label, HORIZONTAL_ALIGNMENT_CENTER,
			r.size.x - 6.0, fs, LABEL_LINES, C_ON if now else C_TEXT)


## Колонка прокрутки: ▲ сверху, ▼ снизу, между ними — дорожка с ползунком. Листать некуда —
## кнопка тусклая.
func _draw_bar(bs: Dictionary) -> void:
	var up: Rect2 = bs["up"]
	var down: Rect2 = bs["down"]
	var top_lim: bool = scroll <= 0
	var end_lim: bool = scroll >= max_scroll()
	for pair in [[up, top_lim, -1.0], [down, end_lim, 1.0]]:
		var r: Rect2 = pair[0]
		var col: Color = C_DIM * Color(1, 1, 1, 0.5) if bool(pair[1]) else C_TEXT
		draw_rect(r, C_BTN)
		draw_rect(r, C_EDGE * Color(1, 1, 1, 0.55), false, 1.0)
		var c: Vector2 = r.get_center()
		var d: float = float(pair[2])
		draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, 7.0 * d), c + Vector2(-9.0, -5.0 * d),
				c + Vector2(9.0, -5.0 * d)]), col)
	var track: Rect2 = Rect2(Vector2(up.position.x + floorf(BAR_W * 0.5) - 3.0, up.end.y + 6.0),
			Vector2(6.0, maxf(0.0, down.position.y - up.end.y - 12.0)))
	draw_rect(track, Color(0.2, 0.2, 0.24))
	var total: int = rows_total()
	if total > _rows_vis and track.size.y > 0.0:
		var th: float = maxf(16.0, track.size.y * float(_rows_vis) / float(total))
		var ty: float = track.position.y + (track.size.y - th) * float(scroll) / float(maxi(1, max_scroll()))
		draw_rect(Rect2(track.position.x - 2.0, ty, track.size.x + 4.0, th), C_EDGE)
