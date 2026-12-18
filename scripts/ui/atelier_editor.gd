class_name AtelierEditor
extends Control
## Редактор рисунка ателье (docs/adr/0010-atelier.md): холст грудки по клеткам и палитра. Второй
## холст — шапка 8 × 4 над головой котика (ADR-010, А4, § 7д): set_hat_mode переключает, какой из
## них на экране; cells — всегда тот, что вышивают сейчас.
## Стоит на экране меню «Ателье». Мышь: левая кнопка — вышить клетку выбранным цветом (можно
## вести, не отпуская), правая — распороть. Палец — то же, что левая кнопка; распороть —
## «ластик» в палитре. Рисунок пишется в профиль в конце мазка, а не на каждой клетке:
## профиль — файл, а палец ведут по десятку клеток в секунду.
##
## Нитки и цену катушки считает Atelier; редактор только спрашивает его и говорит, почему
## клетка не вышилась (last_note). О перемене — сигнал changed: меню обновляет счёт ниток и
## котика в превью. Сигнал идёт, когда что-то изменилось, а не на каждое движение мыши.

signal changed

## Клетка холста и образец цвета, логические px: под палец на телефоне (меню там крупнее).
## Холст по высоте — как колонка с котиком и кнопками справа от него: страница не растёт.
const CELL: float = 54.0
const SWATCH: float = 52.0
const SWATCH_GAP: float = 6.0
const PALETTE_COLS: int = 4
## Зазор между холстом и палитрой.
const GAP: float = 20.0
const C_CLOTH: Color = Color(0.13, 0.15, 0.2)
const C_GRID: Color = Color(1, 1, 1, 0.12)
const C_EDGE: Color = Color(0.35, 0.55, 0.75, 0.8)
const C_PICK: Color = Color(1.0, 0.9, 0.5)
## Точка канвы — такая доля клетки.
const GUIDE_DOT: float = 0.3
## Искорка нитки света: крестик на образце цвета, который светится, и блик на клетке, вышитой им.
const C_SPARK: Color = Color(1.0, 1.0, 0.92, 0.95)
const SPARK: float = 4.0
## Высота кнопки инструмента под палитрой, как у кнопок меню.
const TOOL_H: float = 52.0
# Подсказки: надпись переводит их сама (docs/adr/0013-localization.md).
const HINT_MOUSE: String = "Правая кнопка мыши — распороть клетку."   # i18n: таблица
const HINT_TOUCH: String = "Крестик — ластик: распороть клетку."   # i18n: таблица
const HAT_NOTE: String = "Шапка сидит на голове котика, между ушками. Она одна на все наряды, нитки — общие."   # i18n: таблица

var cells: PackedByteArray = Atelier.blank()
## Вышивают шапку (ADR-010, А4): cells — холст шапки, а рисунок грудки ждёт в _other. Иначе
## наоборот: в _other — шапка.
var hat_mode: bool = false
var _other: PackedByteArray = Atelier.hat_blank()
## Выбранный цвет палитры: 0 — ластик.
var color: int = 4
## Файл профиля ("" — профиль игрока; тесты дают свой).
var profile_path: String = ""
## Почему последняя клетка не вышилась ("" — вышилась).
var last_note: String = ""
## Сколько ниток у этого рисунка: подарок и катушки минус те, что держат другие наряды
## (Atelier.threads_here). Читается из профиля при открытии, после покупки и смены наряда
## (refresh_threads), а не на каждую клетку.
var threads_total: int = Atelier.GIFT
## Нитки света котика (маска Atelier.light_bit, из профиля): цвета, что светятся, помечены
## искоркой — и в палитре, и на холсте. Вшивают их в мире, за лепестки (LightThreads).
var light: int = 0:
	set(v):
		light = v
		_lit = Atelier.lit_colors(v)
		_refresh_labels()
		queue_redraw()
var _lit: int = 0
## Блестящие нитки котика (маска Atelier.shine_bit, из профиля): цвета, что блестят, помечены
## бликом — две косые чёрточки в левом нижнем углу образца и клетки. Покупают их тут же, в ателье.
var shine: int = 0:
	set(v):
		shine = Atelier.shine_clean(v)
		_shiny = Atelier.shiny_colors(shine)
		_refresh_labels()
		queue_redraw()
var _shiny: int = 0
## Схема для вышивки (Atelier.guide_cells): канва из точек поверх холста. Пусто — без схемы.
var guide: PackedByteArray = PackedByteArray():
	set(v):
		guide = v
		queue_redraw()
## Рисуют пальцем: подсказка про ластик вместо правой кнопки мыши.
var touch: bool = false:
	set(v):
		touch = v
		_refresh_labels()
var _stroke: int = 0      ## кнопка мыши, которой ведут мазок (0 — мазка нет)
var _last_cell: int = -1  ## последняя клетка мазка: от неё тянется линия к следующей
var _dirty: bool = false
var _color_label: Label
var _hint_label: Label
## Под холстом шапки — где она сидит (шапка ниже холста грудки: место есть).
var _hat_label: Label


func _init() -> void:
	custom_minimum_size = size_needed()
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	# Под палитрой — как зовут выбранный цвет и чем распарывают: место там свободно.
	var under: Rect2 = notes_rect()
	_color_label = _note_label(Color(0.9, 0.93, 1.0), 17)
	_color_label.position = under.position
	_color_label.size = Vector2(under.size.x, 24.0)
	_hint_label = _note_label(Color(0.62, 0.68, 0.8), 15)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.position = under.position + Vector2(0.0, 28.0)
	_hint_label.size = Vector2(under.size.x, under.size.y - 28.0)
	_hat_label = _note_label(Color(0.75, 0.82, 0.95), 17)
	_hat_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hat_label.position = Vector2(0.0, float(Atelier.HAT_H) * CELL + 18.0)
	_hat_label.size = Vector2(float(Atelier.W) * CELL, size_needed().y - _hat_label.position.y)
	_hat_label.text = HAT_NOTE
	_hat_label.visible = false
	_refresh_labels()


func _note_label(col: Color, font_size: int) -> Label:
	var l: Label = Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	add_child(l)
	return l


func _refresh_labels() -> void:
	if _color_label == null:
		return
	_color_label.text = tr("Ластик") if color == 0 else tr("Цвет: %s") % tr(Atelier.PALETTE_NAMES[color])
	if color != 0 and glows(color):
		_color_label.text += tr(" · светится")
	if color != 0 and shines(color):
		_color_label.text += tr(" · блестит")
	_hint_label.text = HINT_TOUCH if touch else HINT_MOUSE


## Светится ли цвет палитры k у этого котика: вшита его нитка света — или радужная.
func glows(k: int) -> bool:
	return k > 0 and ((_lit >> k) & 1) != 0


## Блестит ли цвет палитры k у этого котика: куплена его блестящая нитка.
func shines(k: int) -> bool:
	return k > 0 and ((_shiny >> k) & 1) != 0


static func palette_size() -> Vector2:
	var rows: int = int(ceil(float(Atelier.PALETTE.size()) / float(PALETTE_COLS)))
	return Vector2(float(PALETTE_COLS) * SWATCH + float(PALETTE_COLS - 1) * SWATCH_GAP,
			float(rows) * SWATCH + float(rows - 1) * SWATCH_GAP)


static func size_needed() -> Vector2:
	var palette: Vector2 = palette_size()
	return Vector2(float(Atelier.W) * CELL + GAP + palette.x, maxf(float(Atelier.H) * CELL, palette.y))


## Место под палитрой: подписи цвета и подсказки, ниже — кнопка инструмента (tool_rect).
func notes_rect() -> Rect2:
	var palette: Vector2 = palette_size()
	var x0: float = float(Atelier.W) * CELL + GAP
	return Rect2(x0, palette.y + 12.0, palette.x, maxf(0.0, size_needed().y - palette.y - 12.0))


## Кнопка инструмента под палитрой, у нижнего края холста («Схема»): во всю ширину палитры.
func tool_rect() -> Rect2:
	var under: Rect2 = notes_rect()
	return Rect2(under.position.x, under.end.y - TOOL_H, under.size.x, TOOL_H)


## Поставить кнопку инструмента на её место. Кнопку делает меню — в своём стиле.
func add_tool(b: Button) -> void:
	var r: Rect2 = tool_rect()
	b.custom_minimum_size = Vector2.ZERO
	b.clip_text = true
	add_child(b)
	b.position = r.position
	b.size = r.size
	# Подсказке — место над кнопкой.
	_hint_label.size = Vector2(_hint_label.size.x, maxf(0.0, r.position.y - _hint_label.position.y - 4.0))


## Взять рисунок и нитки из профиля path.
func load_profile(path: String = "") -> void:
	profile_path = path
	hat_mode = false
	cells = Atelier.read(path)
	_other = Atelier.read_hat(path)
	if _hat_label != null:
		_hat_label.visible = false
	light = Atelier.read_light(path)
	shine = Atelier.read_shine(path)
	_dirty = false
	_stroke = 0
	_last_cell = -1
	last_note = ""
	refresh_threads()
	queue_redraw()


## Перечитать число ниток (после покупки катушки, смены наряда и холста).
func refresh_threads() -> void:
	threads_total = Atelier.hat_threads_here(profile_path) if hat_mode else Atelier.threads_here(profile_path)


## Рисунок грудки и шапка — какой холст ни на экране.
func chest_now() -> PackedByteArray:
	return _other if hat_mode else cells


func hat_now() -> PackedByteArray:
	return cells if hat_mode else _other


## Холст на экране: шапка (on) или грудка. Вышитое на прежнем — в профиль, схема снята.
func set_hat_mode(on: bool) -> void:
	if on == hat_mode:
		return
	_stroke = 0
	_last_cell = -1
	commit()
	var keep: PackedByteArray = cells
	cells = _other
	_other = keep
	hat_mode = on
	guide = PackedByteArray()
	last_note = ""
	if _hat_label != null:
		_hat_label.visible = on
	refresh_threads()
	queue_redraw()
	changed.emit()


## Ширина и высота холста на экране, клеток.
func cols() -> int:
	return Atelier.HAT_W if hat_mode else Atelier.W


func rows() -> int:
	return Atelier.HAT_H if hat_mode else Atelier.H


## Надеть наряд k (Atelier.wear): рисунок этого записан в его ячейку, на холсте — рисунок k. Шапка
## одна на все наряды: вышивают её — меняется только рисунок грудки, что ждёт за ней.
func wear(k: int) -> void:
	_stroke = 0
	_last_cell = -1
	commit()
	_dirty = false
	if hat_mode:
		_other = Atelier.wear(k, _other, profile_path)
	else:
		cells = Atelier.wear(k, cells, profile_path)
	last_note = ""
	refresh_threads()
	queue_redraw()
	changed.emit()


func grid_rect() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(float(cols()) * CELL, float(rows()) * CELL))


func cell_rect(i: int) -> Rect2:
	return Rect2(Vector2(float(i % cols()) * CELL, float(i / cols()) * CELL), Vector2(CELL, CELL))


## Образец цвета k палитры (0 — ластик).
func swatch_rect(k: int) -> Rect2:
	var x0: float = float(Atelier.W) * CELL + GAP
	return Rect2(Vector2(x0 + float(k % PALETTE_COLS) * (SWATCH + SWATCH_GAP), float(k / PALETTE_COLS) * (SWATCH + SWATCH_GAP)),
			Vector2(SWATCH, SWATCH))


## Клетка холста под точкой (−1 — мимо).
func cell_at(pos: Vector2) -> int:
	if not grid_rect().has_point(pos):
		return -1
	return clampi(int(pos.y / CELL), 0, rows() - 1) * cols() + clampi(int(pos.x / CELL), 0, cols() - 1)


## Образец палитры под точкой (−1 — мимо).
func swatch_at(pos: Vector2) -> int:
	for k in Atelier.PALETTE.size():
		if swatch_rect(k).has_point(pos):
			return k
	return -1


func select(k: int) -> void:
	color = clampi(k, 0, Atelier.PALETTE.size() - 1)
	_refresh_labels()
	queue_redraw()
	changed.emit()


## Вышить клетку i цветом c. "" — готово, иначе почему нет.
func paint_cell(i: int, c: int) -> String:
	var before: int = int(cells[i]) if i >= 0 and i < cells.size() else -1
	var note_before: String = last_note
	last_note = Atelier.paint_with(cells, i, c, threads_total)
	var painted: bool = last_note == "" and before != c
	if painted:
		_dirty = true
	if painted or last_note != note_before:
		queue_redraw()
		changed.emit()
	return last_note


## Записать рисунок в профиль, если он менялся (конец мазка, уход с экрана).
func commit() -> void:
	if not _dirty:
		return
	_dirty = false
	if hat_mode:
		Atelier.write_hat(cells, profile_path)
	else:
		Atelier.write(cells, profile_path)


## Распороть всё на холсте, что на экране: нитки возвращаются, рыбки — нет.
func clear_all() -> void:
	cells = Atelier.hat_blank() if hat_mode else Atelier.blank()
	_dirty = true
	last_note = ""
	commit()
	queue_redraw()
	changed.emit()


## Нажатие в точке pos кнопкой button (MOUSE_BUTTON_LEFT или RIGHT) — как пальцем или мышью.
func press(pos: Vector2, button: int = MOUSE_BUTTON_LEFT) -> void:
	var k: int = swatch_at(pos)
	if k >= 0:
		select(k)
		return
	var i: int = cell_at(pos)
	if i < 0:
		return
	_stroke = button
	_last_cell = i
	paint_cell(i, _stroke_color())


## Палец или мышь ведут мазок через точку pos. Между двумя событиями палец успевает
## проскочить клетку-другую: от прошлой клетки к новой тянется линия, дыр в мазке нет.
func drag(pos: Vector2) -> void:
	if _stroke == 0:
		return
	var i: int = cell_at(pos)
	if i < 0:
		_last_cell = -1   # вышли за холст: вернутся — линию через весь холст не тянем
		return
	if i == _last_cell:
		return
	var c: int = _stroke_color()
	if _last_cell < 0:
		paint_cell(i, c)
	else:
		for cell in line_cells(_last_cell, i, cols()):
			paint_cell(cell, c)
	_last_cell = i


func release() -> void:
	_stroke = 0
	_last_cell = -1
	commit()


func _stroke_color() -> int:
	return 0 if _stroke == MOUSE_BUTTON_RIGHT else color


## Клетки на прямой от клетки a до клетки b, без a и с b (линия Брезенхема); w — ширина холста.
static func line_cells(a: int, b: int, w: int = Atelier.W) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	var x: int = a % w
	var y: int = a / w
	var x1: int = b % w
	var y1: int = b / w
	var dx: int = absi(x1 - x)
	var dy: int = -absi(y1 - y)
	var sx: int = 1 if x < x1 else -1
	var sy: int = 1 if y < y1 else -1
	var err: int = dx + dy
	while x != x1 or y != y1:
		var e2: int = 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy
		out.append(y * w + x)
	return out


## Точка канвы в клетке i (доля клетки GUIDE_DOT по центру).
func guide_dot(i: int) -> Rect2:
	var c: Rect2 = cell_rect(i)
	var side: float = CELL * GUIDE_DOT
	return Rect2(c.get_center() - Vector2(side, side) * 0.5, Vector2(side, side))


## Канва схемы: в клетке, которую ещё не вышили её цветом, — точка этого цвета. На пустой
## ткани точка бледная, на клетке другого цвета — яркая в тёмной рамке: её надо перекрасить.
func _draw_guide() -> void:
	if guide.size() != cells.size():
		return
	for i in cells.size():
		var want: int = int(guide[i])
		var have: int = int(cells[i])
		if want == 0 or want == have:
			continue
		var dot: Rect2 = guide_dot(i)
		var col: Color = Atelier.PALETTE[want]
		if have == 0:
			draw_rect(dot, Color(col.r, col.g, col.b, 0.62))
		else:
			draw_rect(dot.grow(2.0), Color(0.05, 0.05, 0.08))
			draw_rect(dot, col)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_RIGHT:
			return
		if mb.pressed:
			press(mb.position, mb.button_index)
		elif mb.button_index == _stroke:
			release()
		accept_event()
	elif event is InputEventMouseMotion and _stroke != 0:
		drag((event as InputEventMouseMotion).position)
		accept_event()


func _notification(what: int) -> void:
	# Палец ушёл с экрана меню, экран сменили — мазок кончился, рисунок записан.
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_EXIT_TREE:
		_stroke = 0
		_last_cell = -1
		commit()


func _draw() -> void:
	var grid: Rect2 = grid_rect()
	draw_rect(grid, C_CLOTH)
	for i in cells.size():
		var c: int = int(cells[i])
		if c != 0:
			draw_rect(cell_rect(i).grow(-1.0), Atelier.PALETTE[c])
			if glows(c):
				# В тёмной кайме: на белой клетке светлый блик иначе не виден.
				draw_rect(glint_rect(cell_rect(i)).grow(1.0), Color(0.05, 0.05, 0.08, 0.55))
				draw_rect(glint_rect(cell_rect(i)), C_SPARK)
			if shines(c):
				_draw_sheen(cell_rect(i), true)
	for k in range(1, cols()):
		draw_rect(Rect2(float(k) * CELL, 0.0, 1.0, grid.size.y), C_GRID)
	for k in range(1, rows()):
		draw_rect(Rect2(0.0, float(k) * CELL, grid.size.x, 1.0), C_GRID)
	draw_rect(grid, C_EDGE, false, 2.0)
	_draw_guide()
	var pad: float = SWATCH * 0.26
	for k in Atelier.PALETTE.size():
		var r: Rect2 = swatch_rect(k)
		if k == 0:
			# Ластик: пустая ткань с крестиком.
			draw_rect(r, C_CLOTH)
			draw_line(r.position + Vector2(pad, pad), r.end - Vector2(pad, pad), Color(1, 1, 1, 0.75), 3.0)
			draw_line(Vector2(r.end.x - pad, r.position.y + pad), Vector2(r.position.x + pad, r.end.y - pad),
					Color(1, 1, 1, 0.75), 3.0)
		else:
			draw_rect(r, Atelier.PALETTE[k])
			if glows(k):
				_draw_spark(r)
			if shines(k):
				_draw_sheen(r)
		draw_rect(r, Color(0, 0, 0, 0.5), false, 1.0)
		if k == color:
			draw_rect(r.grow(3.0), C_PICK, false, 3.0)


## Блик в правом верхнем углу вышитой клетки, что светится: один квадратик — на холсте клеток
## много, крестик на каждой рябил бы.
func glint_rect(r: Rect2) -> Rect2:
	return Rect2(r.end.x - SPARK * 2.5, r.position.y + SPARK * 1.5, SPARK, SPARK)


## Искорка в правом верхнем углу образца цвета, что светится: крестик из пяти квадратиков в
## тёмной кайме — виден и на белом, и на чёрном.
func spark_rect(r: Rect2) -> Rect2:
	return Rect2(r.end.x - SPARK * 4.0, r.position.y + SPARK, SPARK * 3.0, SPARK * 3.0)


## Блик блестящей нитки в левом нижнем углу образца: две косые чёрточки, длинная и короткая, —
## как блеск на стекле. Угол другой, чем у искорки нитки света: у цвета бывают обе. На клетке
## холста — одна короткая чёрточка (small): клеток много, двойной блик на каждой рябил бы.
func sheen_rect(r: Rect2, small: bool = false) -> Rect2:
	var side: float = SPARK * (2.0 if small else 3.5)
	return Rect2(r.position.x + SPARK, r.end.y - SPARK - side, side, side)


func _draw_sheen(r: Rect2, small: bool = false) -> void:
	var s: Rect2 = sheen_rect(r, small)
	var long_a: Vector2 = Vector2(s.position.x, s.end.y)
	var long_b: Vector2 = Vector2(s.end.x, s.position.y)
	var segs: Array = [[long_a, long_b]]
	if not small:
		var short_a: Vector2 = long_a + Vector2(SPARK * 1.6, SPARK * 0.4)
		segs.append([short_a, short_a + Vector2(SPARK * 1.2, -SPARK * 1.2)])
	for seg in segs:
		draw_line(seg[0], seg[1], Color(0.05, 0.05, 0.08, 0.6), 5.0 if not small else 4.0)
	for seg in segs:
		draw_line(seg[0], seg[1], C_SPARK, 2.5 if not small else 2.0)


func _draw_spark(r: Rect2) -> void:
	var s: Rect2 = spark_rect(r)
	var mid: Vector2 = s.position + Vector2(SPARK, SPARK)
	draw_rect(Rect2(mid.x - 1.0, s.position.y - 1.0, SPARK + 2.0, s.size.y + 2.0), Color(0.05, 0.05, 0.08, 0.7))
	draw_rect(Rect2(s.position.x - 1.0, mid.y - 1.0, s.size.x + 2.0, SPARK + 2.0), Color(0.05, 0.05, 0.08, 0.7))
	draw_rect(Rect2(mid.x, s.position.y, SPARK, s.size.y), C_SPARK)
	draw_rect(Rect2(s.position.x, mid.y, s.size.x, SPARK), C_SPARK)
