class_name EditorPanel
extends Control
## Панель редактора карты (docs/adr/0011-workshop.md, этап М5): инструменты сверху, палитра
## слева, быстрый ряд кистей снизу, карта мира справа. Видна, пока работает MapEditor; HUD
## котика на это время спрятан.
##
## Мышь и пальцы панель сама не ловит (MOUSE_FILTER_IGNORE): указатель ведёт MapEditor и
## говорит панели, что нажали (press_at), куда тянут (drag_at) и что прокрутили (wheel_at).
## Так у редактора один шов ввода — тот же, которым его водит сценарий.
##
## Раскладка считается от места на экране: на мониторе всё в один ряд, на телефоне стоя
## правая половина ряда (схемы, рюкзак, часы, «Играть») уходит во второй ряд. Палитра
## сворачивается кнопкой; на телефоне она сворачивается сама, как только выбран блок.
## Перерисовка ленивая: только когда сменился ключ видимого состояния.

## Наименьшая раскладка: лёжа и стоя. Меньше экран — панель сжимается целиком.
const MIN_WIDE: Vector2 = Vector2(920.0, 380.0)
const MIN_TALL: Vector2 = Vector2(470.0, 760.0)
const PAD: float = 6.0
const GAP: float = 4.0
## Кнопка ряда инструментов, клетка палитры, вкладка и ячейка быстрого ряда, px.
const BTN: float = 40.0
const BTN_TOUCH: float = 44.0
const CELL: float = 42.0
const TAB: float = 34.0
const TAB_COLS: int = 5
const PAL_COLS: int = 4
## Карта мира: ширина плашки; высота — по пропорции мира.
const MAP_W: float = 224.0
## Точек карты на клетку мира (карта — картинка W/2 × H/2) и столбцов за кадр.
const MAP_STEP: int = 2
const MAP_COLS_PER_FRAME: int = 16
const PLAY_W: float = 112.0
## Зазор между группами кнопок ряда.
const GROUP_GAP: float = 10.0

const C_PLATE: Color = HUD.C_PLATE
const C_CELL: Color = HUD.C_PLATE_HI
const C_LINE: Color = HUD.C_LINE
const C_ON: Color = HUD.C_INTERACT
const C_DIM: Color = Color(0.72, 0.74, 0.80)
const C_PLAY: Color = Color(0.20, 0.52, 0.30)
const C_SKY: Color = Color("#6E78A8")
const C_CAVE: Color = Color("#17131B")

## Кнопки ряда: id → что написано в подсказке (клавиша — в скобках, только для мыши).
# i18n: таблица
const TIPS: Dictionary = {
	"palette": "Палитра: показать или свернуть",
	"size-": "Кисть меньше ( [ )",
	"size+": "Кисть больше ( ] )",
	"undo": "Отменить мазок (Ctrl+Z)",
	"redo": "Вернуть мазок (Ctrl+Y)",
	"schemes": "Тетрадь схем: поставить чертёж (N)",
	"bag": "Рюкзак и все вещи — наполнить сундук (Tab)",
	"clock": "Время суток: день, ночь, идёт само (T)",
	"cat": "Пройтись котиком: проверить лапками (C)",
	"play": "Играть: обычная игра на этой карте",
	"menu": "Меню: сохранить, выйти (Esc)",
	"area_fill": "Залить рамку тем, что в палитре: блоком, постройкой, семечком (Enter)",
	"area_clear": "Очистить рамку: блоки, постройки, воду, обшивку, деревья (Delete)",
	"area_copy": "Рамку — в наброски: потом её можно поставить где угодно (Ctrl+C)",
	"area_drop": "Снять рамку (Esc)",
	"sk_flip": "Набросок зеркально (F)",
	"sk_rename": "Дать наброску другое имя",
	"sk_delete": "Убрать набросок из альбома",
}
## Плашка над рамкой области (#1524): зазор до рамки, px. Ширина кнопок — по надписи.
const AREA_GAP: float = 10.0
## Кнопки набросков под вкладкой «Наброски» (#1659): высота, px.
const SK_BTN: float = 30.0
const SK_BTN_TOUCH: float = 40.0
## «Удалить» набросок — нажать дважды за столько секунд.
const DELETE_SEC: float = 3.0

## Редактор, который панель показывает (MapEditor; без типа — как player у HUD).
var editor = null
## Открытая вкладка палитры и сдвиг её списка, рядов.
var tab: String = EditorPalette.TAB_GROUND
var scroll: int = 0
var collapsed: bool = false
## Под указателем: id кнопки ("" — нет) и кисть палитры ({} — нет).
var hot: String = ""
var hot_brush: Dictionary = {}

var _btns: Array = []          # [{id, r}]
var _plates: Array = []        # плашки под рядами кнопок
var _pal: Rect2 = Rect2()
var _tabs: Array = []          # [{id, r, icon, name}]
var _cells: Array = []         # [{b, r}] — видимые кисти вкладки
var _rows_all: int = 0
var _rows_vis: int = 0
var _quick: Array = []         # Rect2 ячеек быстрого ряда
var _quick_plate: Rect2 = Rect2()
var _map: Rect2 = Rect2()
var _lay_sig: int = 0
var _draw_sig: int = 0
## Что держит нажатие: "map" — карта (тянуть — вести камеру), "pal" — палитра (палец листает).
var _grab: String = ""
var _grab_y: float = 0.0
var _grab_acc: float = 0.0
var _grab_moved: bool = false
var _grab_cell: Dictionary = {}
var _map_img: Image = null
var _map_tex: ImageTexture = null
var _map_col: int = 0
var _map_fresh: bool = false
## Цвет блока на карте мира по его номеру: считается один раз (DB.tile_color — это match).
var _map_cols: Dictionary = {}
var _map_cols_atlas: Texture2D = null
## Как назвать набросок (#1659): окно и какой набросок называют (0 — никакой); fresh — только
## что скопирован (тогда и «Как есть» говорит, куда он лёг).
var _name_box: SketchNameBox = null
var _name_for: int = 0
var _name_fresh: bool = false
## «Удалить» нажали один раз: какой набросок и до какого времени ждём второго нажатия.
var _del_id: int = 0
var _del_until: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Наименьшая раскладка под это место на экране.
static func min_size(room: Vector2) -> Vector2:
	return MIN_TALL if room.y > room.x * 1.2 else MIN_WIDE


func show_panel(ed) -> void:
	editor = ed
	visible = true
	_lay_sig = 0
	_map_col = 0
	_map_fresh = false
	collapsed = UI.touch_on
	queue_redraw()


func hide_panel() -> void:
	visible = false
	editor = null
	_grab = ""


func _btn() -> float:
	return BTN_TOUCH if UI.touch_on else BTN


# ------------------------------------------------------------------ РАСКЛАДКА

func _ensure_layout() -> void:
	if editor == null:
		return
	var sel: Rect2 = editor.selection_screen_rect()
	var sig: int = hash([size, UI.touch_on, tab, scroll, collapsed, int(editor.tool), UI.safe_insets(UI.canvas()),
			Rect2i(Vector2i(sel.position), Vector2i(sel.size)), Sketches.version, EditorPalette.to_pair(editor.brush())])
	if sig == _lay_sig:
		return
	_lay_sig = sig
	_layout()


func _layout() -> void:
	_btns = []
	_plates = []
	var s: float = maxf(0.01, scale.x * UI.ui_scale)
	var ins: Vector4 = UI.safe_insets(UI.canvas()) / s
	var x0: float = ins.x + PAD
	var x1: float = size.x - ins.z - PAD
	var y: float = ins.y + PAD
	var b: float = _btn()
	# Кнопки — группами: палитра и инструменты, размер кисти, отмена — слева; окна, часы,
	# котик и «Играть» — справа. Не влезли в ряд (телефон стоя) — группы уходят во второй.
	var tools: Array = [["palette", b], ["", 6.0]]
	for i in MapEditor.TOOL_NAMES.size():
		tools.append(["tool%d" % i, b])
	var left: Array = [tools, [["size-", b * 0.8], ["size", b], ["size+", b * 0.8]], [["undo", b], ["redo", b]]]
	var right: Array = [["schemes", b], ["bag", b], ["clock", b], ["cat", b], ["", 6.0], ["play", PLAY_W], ["menu", b]]
	var rw: float = _row_width(right)
	var room: float = x1 - x0
	var row: Array = []
	var used: float = 0.0
	for g in left:
		var gw: float = _row_width(g)
		if not row.is_empty() and used + GROUP_GAP + gw > room:
			_place_row(row, x0, y, b)
			y += b + GAP + 4.0
			row = []
			used = 0.0
		if not row.is_empty():
			row.append(["", GROUP_GAP - GAP])
			used += GROUP_GAP
		row.append_array(g)
		used += gw
	if used + 2.0 * GROUP_GAP + rw > room:
		_place_row(row, x0, y, b)
		y += b + GAP + 4.0
		row = []
	if not row.is_empty():
		_place_row(row, x0, y, b)
	_place_row(right, x1 - rw, y, b)
	var top: float = y + b + PAD + 2.0
	# Быстрый ряд — снизу по центру.
	var q: float = minf(CELL, floorf((x1 - x0) / float(MapEditor.QUICK)))
	var qw: float = q * float(MapEditor.QUICK)
	var qy: float = size.y - ins.w - PAD - q
	var qx: float = floorf((size.x - qw) * 0.5)
	_quick = []
	for i in MapEditor.QUICK:
		_quick.append(Rect2(qx + q * float(i) + 1.0, qy + 1.0, q - 2.0, q - 2.0))
	_quick_plate = Rect2(qx - 3.0, qy - 3.0, qw + 6.0, q + 6.0)
	# Набросок в кисти (#1659): рядом с быстрым рядом — «⇆», зеркально. Справа не влезает — слева,
	# и там не влезает (телефон стоя) — над рядом, у правого края: слева там палитра.
	if int(editor.tool) == MapEditor.Tool.BRUSH and EditorPalette.is_sketch(editor.brush()):
		var fx: float = _quick_plate.end.x + GAP + 3.0
		var fy: float = qy + q - b
		if fx + b > x1:
			fx = _quick_plate.position.x - GAP - 3.0 - b
		if fx < x0:
			fx = x1 - b
			fy = _quick_plate.position.y - GAP - 3.0 - b
		_place_row([["sk_flip", b]], fx, fy, b)
	# Карта мира — справа под рядом кнопок.
	var mw: float = minf(MAP_W, (x1 - x0) * 0.42)
	var mh: float = floorf(mw * float(World.H) / float(World.W))
	_map = Rect2(x1 - mw, top, mw, mh)
	# Палитра — слева: вкладки сеткой, под ними кисти, внизу имя.
	_layout_palette(x0, top, qy - 3.0 - PAD)
	_layout_area_bar(s, x0, x1, top, qy, b)


## Плашка над рамкой области (#1524, #1659): «Залить», «Очистить», «В наброски», «✕». Встаёт над
## рамкой по её середине, не выходит за экран; над рамкой места нет — под ней. На палитру, карту
## мира и быстрый ряд не ложится: тап мимо них был бы «Очистить». Узко (телефон стоя) — в
## несколько рядов. Рамки нет — плашки нет.
func _layout_area_bar(s: float, x0: float, x1: float, top: float, bottom: float, b: float) -> void:
	var sel: Rect2 = editor.selection_screen_rect()
	if not sel.has_area():
		return
	var r: Rect2 = Rect2(sel.position / s, sel.size / s)
	if _pal.has_area():
		x0 = _pal.end.x + PAD
	var step: float = b + GAP + 4.0
	var rows: Array = [[]]
	var wide: float = 0.0
	for id in ["area_fill", "area_clear", "area_copy", "area_drop"]:
		var e: Array = [id, b if id == "area_drop" else _area_btn_w(id, b)]
		var row: Array = rows.back()
		if not row.is_empty() and _row_width(row + [e]) > x1 - x0:
			row = []
			rows.append(row)
		row.append(e)
		wide = maxf(wide, _row_width(row))
	var h: float = float(rows.size()) * step - GAP - 4.0
	var low: float = bottom - AREA_GAP - h
	var y: float = _area_bar_y(r, top, low, h)
	# Карта мира — справа вверху: плашка — левее неё, а не влезла — ниже.
	if y < _map.end.y + PAD and y + h > _map.position.y - PAD:
		if _map.position.x - PAD - x0 >= wide:
			x1 = _map.position.x - PAD
		else:
			y = _area_bar_y(r, _map.end.y + PAD, low, h)
	for row in rows:
		var w: float = _row_width(row)
		_place_row(row, clampf(r.get_center().x - w * 0.5, x0, maxf(x0, x1 - w)), y, b)
		y += step


## Где плашке рамки r высотой h встать по высоте: над рамкой, нет места — под ней; между top и low.
func _area_bar_y(r: Rect2, top: float, low: float, h: float) -> float:
	var y: float = r.position.y - AREA_GAP - h
	if y < top:
		y = r.end.y + AREA_GAP
	return maxf(top, minf(y, low))


## Ширина кнопки плашки рамки: значок и слово.
func _area_btn_w(id: String, b: float) -> float:
	var font: Font = ThemeDB.fallback_font
	var word: String = _area_word(id)
	return ceilf(b + 12.0 + font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"]).x)


func _area_word(id: String) -> String:
	match id:
		"area_fill":
			return tr("Залить", "рамка области")
		"area_clear":
			return tr("Очистить", "рамка области")
		"area_copy":
			return tr("В наброски", "рамка области")
	return ""


func _row_width(row: Array) -> float:
	var w: float = 0.0
	var n: int = 0
	for e in row:
		w += float(e[1])
		if String(e[0]) != "":
			n += 1
	return w + GAP * float(maxi(0, n - 1))


func _place_row(row: Array, x: float, y: float, h: float) -> void:
	var from: float = x
	for e in row:
		var id: String = String(e[0])
		var w: float = float(e[1])
		if id != "":
			_btns.append({"id": id, "r": Rect2(x, y, w, h)})
			x += w + GAP
		else:
			x += w
	_plates.append(Rect2(from - 3.0, y - 3.0, x - GAP - from + 6.0, h + 6.0))


func _layout_palette(x: float, top: float, bottom: float) -> void:
	_tabs = []
	_cells = []
	if collapsed:
		_pal = Rect2()
		return
	var cell: float = CELL
	var w: float = float(PAL_COLS) * cell + 2.0 * PAD
	var tabs: Array = EditorPalette.tabs()
	var tab_w: float = floorf((w - 2.0 * PAD) / float(TAB_COLS))
	var tab_rows: int = int(ceil(float(tabs.size()) / float(TAB_COLS)))
	var ty: float = top + PAD
	for i in tabs.size():
		var t: Dictionary = tabs[i]
		_tabs.append({"id": String(t["id"]), "name": String(t["name"]), "about": String(t["about"]), "icon": t["icon"],
				"r": Rect2(x + PAD + tab_w * float(i % TAB_COLS), ty + TAB * float(i / TAB_COLS), tab_w - 2.0, TAB - 2.0)})
	var gy: float = ty + TAB * float(tab_rows) + 4.0
	var name_h: float = 22.0
	var list: Array = EditorPalette.brushes(tab)
	# «Наброски» (#1659): у выбранного наброска под списком — «Имя» и «Удалить»; пустая вкладка —
	# три ряда под подсказку, как туда попасть.
	var sk: bool = tab == EditorPalette.TAB_SKETCHES
	var sk_h: float = SK_BTN_TOUCH if UI.touch_on else SK_BTN
	var acts: bool = sk and EditorPalette.is_sketch(editor.brush())
	var act_h: float = sk_h + 6.0 if acts else 0.0
	_rows_all = int(ceil(float(list.size()) / float(PAL_COLS)))
	_rows_vis = clampi(int(floorf((bottom - gy - name_h - PAD - act_h) / cell)), 1, maxi(3 if sk else 1, _rows_all))
	scroll = clampi(scroll, 0, maxi(0, _rows_all - _rows_vis))
	for k in _rows_vis * PAL_COLS:
		var i: int = k + scroll * PAL_COLS
		if i >= list.size():
			break
		_cells.append({"b": list[i], "r": Rect2(x + PAD + cell * float(k % PAL_COLS) + 1.0,
				gy + cell * float(k / PAL_COLS) + 1.0, cell - 2.0, cell - 2.0)})
	if acts:
		var ay: float = gy + cell * float(_rows_vis) + 4.0
		var bw: float = floorf((w - 2.0 * PAD - GAP) * 0.5)
		_btns.append({"id": "sk_rename", "r": Rect2(x + PAD, ay, bw, sk_h)})
		_btns.append({"id": "sk_delete", "r": Rect2(x + PAD + bw + GAP, ay, bw, sk_h)})
	_pal = Rect2(x, top, w, gy + cell * float(_rows_vis) + act_h + name_h + PAD - top)


# ------------------------------------------------------------------ УКАЗАТЕЛЬ

## Точка экрана (px холста) в координатах панели.
func _local(screen: Vector2) -> Vector2:
	return screen / maxf(0.01, scale.x * UI.ui_scale)


## Указатель лежит на панели, а не на мире.
func covers(screen: Vector2) -> bool:
	if not visible or editor == null:
		return false
	_ensure_layout()
	var p: Vector2 = _local(screen)
	for r in _plates:
		if (r as Rect2).has_point(p):
			return true
	return _pal.has_point(p) or _quick_plate.has_point(p) or _map.has_point(p)


func _button_at(p: Vector2) -> String:
	for e in _btns:
		if (e["r"] as Rect2).has_point(p):
			return String(e["id"])
	return ""


func _cell_at(p: Vector2) -> Dictionary:
	for e in _cells:
		if (e["r"] as Rect2).grow(1.0).has_point(p):
			return e["b"]
	return {}


## Нажатие (левая кнопка мыши или палец) в точке экрана. true — попало в панель.
func press_at(screen: Vector2) -> bool:
	if not covers(screen):
		return false
	var p: Vector2 = _local(screen)
	_grab = ""
	var id: String = _button_at(p)
	if id != "":
		press(id)
		return true
	if _map.has_point(p):
		_grab = "map"
		_map_jump(p)
		return true
	for i in _quick.size():
		if (_quick[i] as Rect2).grow(1.0).has_point(p):
			editor.select_quick(i)
			return true
	for t in _tabs:
		if (t["r"] as Rect2).grow(1.0).has_point(p):
			open_tab(String(t["id"]))
			return true
	if _pal.has_point(p):
		# Палец по списку: тянет — листает, отпустил на месте — берёт кисть.
		_grab = "pal"
		_grab_y = p.y
		_grab_acc = 0.0
		_grab_moved = false
		_grab_cell = _cell_at(p)
		if not UI.touch_on and not _grab_cell.is_empty():
			pick(_grab_cell)
			_grab = ""
	return true


## Указатель с нажатой кнопкой ушёл в точку экрана.
func drag_at(screen: Vector2) -> void:
	var p: Vector2 = _local(screen)
	if _grab == "map":
		_map_jump(p)
	elif _grab == "pal":
		_grab_acc += _grab_y - p.y
		_grab_y = p.y
		while absf(_grab_acc) >= CELL * 0.5:
			var step: int = 1 if _grab_acc > 0.0 else -1
			_grab_acc -= CELL * 0.5 * float(step)
			_grab_moved = true
			scroll_by(step)


func release() -> void:
	if _grab == "pal" and not _grab_moved and not _grab_cell.is_empty():
		pick(_grab_cell)
	_grab = ""


## Колесо мыши над панелью: листает палитру, над быстрым рядом — выбирает ячейку.
func wheel_at(screen: Vector2, steps: float) -> bool:
	if not covers(screen):
		return false
	var p: Vector2 = _local(screen)
	if _pal.has_point(p):
		scroll_by(-1 if steps > 0.0 else 1)
	elif _quick_plate.has_point(p):
		editor.select_quick(posmod(int(editor.quick_sel) + (-1 if steps > 0.0 else 1), MapEditor.QUICK))
	return true


func scroll_by(rows: int) -> void:
	_ensure_layout()
	scroll = clampi(scroll + rows, 0, maxi(0, _rows_all - _rows_vis))


func open_tab(id: String) -> void:
	tab = id
	scroll = 0
	collapsed = false


## Взять кисть из палитры.
func pick(b: Dictionary) -> void:
	editor.pick(b)
	if not EditorPalette.is_sketch(b):
		Game.notify(tr("Кисть: %s.") % EditorPalette.name_of(b), MapEditor.C_NOTE)   # про набросок скажет редактор
	if UI.touch_on:
		collapsed = true   # палец выбрал — палитра не закрывает карту


func _map_jump(p: Vector2) -> void:
	var k: Vector2 = ((p - _map.position) / _map.size).clamp(Vector2.ZERO, Vector2.ONE)
	editor.jump_to(Vector2(k.x * float(World.W * World.TILE), k.y * float(World.H * World.TILE)))


# ------------------------------------------------------------------ НАБРОСКИ (#1659)

## Набросок id только что лёг в альбом (MapEditor.area_copy): палитра — на вкладке «Наброски»,
## и сразу спросить имя.
func sketch_saved(id: int) -> void:
	open_tab(EditorPalette.TAB_SKETCHES)
	_lay_sig = 0
	ask_name(id, true)


## Спросить имя наброска id: в строке — нынешнее, выделено. fresh — только что скопирован.
func ask_name(id: int, fresh: bool) -> void:
	var s: Dictionary = Sketches.find(id)
	if s.is_empty():
		return
	if _name_box == null:
		_name_box = SketchNameBox.new()
		add_child(_name_box)
		_name_box.done.connect(_on_name_done)
		_name_box.cancelled.connect(_on_name_cancelled)
	_name_for = id
	_name_fresh = fresh
	_name_box.open(tr("Набросок в альбоме. Как его назвать?") if fresh else tr("Новое имя наброска"), String(s["title"]))


## Окно имени открыто: мир ждёт (UI.blocking), буквы — строке (UI.typing).
func naming() -> bool:
	return _name_box != null and _name_box.visible


## Esc и «Назад» на телефоне: имя остаётся прежним.
func cancel_name() -> void:
	if naming():
		_name_box.cancel()


## Записать имя (сценарии: как Enter в строке).
func submit_name(text: String) -> void:
	if naming():
		_name_box.submit(text)


func _on_name_done(text: String) -> void:
	var id: int = _name_for
	_name_for = 0
	Sketches.rename(id, text)
	_said_name(id)


func _on_name_cancelled() -> void:
	var id: int = _name_for
	_name_for = 0
	_said_name(id)


## Что сказать, когда имя записано или оставлено.
func _said_name(id: int) -> void:
	var s: Dictionary = Sketches.find(id)
	_lay_sig = 0
	if s.is_empty():
		return
	if _name_fresh and UI.touch_on:
		Game.notify(Tr.pack("Набросок «%s» — в палитре, во вкладке «Наброски». Тапни его и отпусти палец на карте — встанет.",
				[String(s["title"])]), MapEditor.C_NOTE)
	elif _name_fresh:
		Game.notify(Tr.pack("Набросок «%s» — в палитре, во вкладке «Наброски». Выбери его и кликни по карте — встанет.",
				[String(s["title"])]), MapEditor.C_NOTE)
	else:
		Game.notify(Tr.pack("Набросок теперь называется «%s».", [String(s["title"])]), MapEditor.C_NOTE)


## «Удалить»: первое нажатие — спросить, второе за DELETE_SEC — убрать из альбома.
func delete_sketch(id: int) -> void:
	var s: Dictionary = Sketches.find(id)
	if s.is_empty():
		return
	var now: float = float(Time.get_ticks_msec()) * 0.001
	if _del_id != id or now > _del_until:
		_del_id = id
		_del_until = now + DELETE_SEC
		Game.notify(Tr.pack("Нажми «Удалить» ещё раз — набросок «%s» уйдёт из альбома.", [String(s["title"])]), MapEditor.C_DENY)
		return
	_del_id = 0
	var title: String = String(s["title"])
	Sketches.remove(id)
	# Кисть и ячейки быстрого ряда с этим наброском — пустые.
	for i in editor.quick.size():
		if EditorPalette.is_sketch(editor.quick[i]) and int(editor.quick[i]["id"]) == id:
			editor.quick[i] = {}
	_lay_sig = 0
	Game.notify(Tr.pack("Набросок «%s» убран из альбома.", [title]), MapEditor.C_NOTE)


## Кнопка ряда по id (её же жмёт сценарий).
func press(id: String) -> void:
	if editor == null:
		return
	if id.begins_with("tool"):
		editor.set_tool(int(id.substr(4)))
		return
	match id:
		"palette":
			collapsed = not collapsed
		"size-":
			editor.step_size(-1)
		"size+", "size":
			editor.step_size(1)
		"undo":
			editor.undo()
		"redo":
			editor.redo()
		"schemes":
			UI.toggle_schemes()
		"bag":
			UI.toggle_inventory()
		"clock":
			var said: String = Game.cycle_clock()
			if said != "":
				Game.notify(said, Color(1.0, 0.9, 0.6))
		"cat":
			editor.set_cat(true)
		"play":
			editor.play()
		"menu":
			UI.toggle_pause()
		"area_fill":
			editor.area_fill()
		"area_clear":
			editor.area_clear()
		"area_copy":
			editor.area_copy()
		"area_drop":
			editor.area_drop()
		"sk_flip":
			editor.flip_sketch()
		"sk_rename":
			if EditorPalette.is_sketch(editor.brush()):
				ask_name(int(editor.brush()["id"]), false)
		"sk_delete":
			if EditorPalette.is_sketch(editor.brush()):
				delete_sketch(int(editor.brush()["id"]))


## Прямоугольник кнопки ряда на экране, px холста (сценарии и съёмка); нет кнопки — пустой.
func button_screen_rect(id: String) -> Rect2:
	_ensure_layout()
	var s: float = scale.x * UI.ui_scale
	for e in _btns:
		if String(e["id"]) == id:
			var r: Rect2 = e["r"]
			return Rect2(r.position * s, r.size * s)
	return Rect2()


## Прямоугольники панели на экране по именам: «bar0», «bar1», «palette», «quick», «map».
func screen_rects() -> Dictionary:
	_ensure_layout()
	var s: float = scale.x * UI.ui_scale
	var out: Dictionary = {}
	for i in _plates.size():
		var r: Rect2 = _plates[i]
		out["bar%d" % i] = Rect2(r.position * s, r.size * s)
	for pair in [["palette", _pal], ["quick", _quick_plate], ["map", _map]]:
		var r: Rect2 = pair[1]
		if r.has_area():
			out[String(pair[0])] = Rect2(r.position * s, r.size * s)
	return out


# ------------------------------------------------------------------ КАДР

func _process(_delta: float) -> void:
	if not visible or editor == null:
		return
	_ensure_layout()
	_tick_map()
	var p: Vector2 = _local(get_viewport().get_mouse_position())
	hot = "" if UI.touch_on or UI.blocking() else _button_at(p)
	hot_brush = {} if UI.touch_on or UI.blocking() else _cell_at(p)
	var sig: int = _signature()
	if sig != _draw_sig or _map_fresh:
		_draw_sig = sig
		_map_fresh = false
		queue_redraw()


## Ключ видимого состояния: всё, что рисует _draw.
func _signature() -> int:
	var notes: Array = []
	if UI.hud != null:
		for n in UI.hud.notes:
			notes.append([String(n["text"]), int(float(n["ttl"]) * 4.0) if float(n["ttl"]) < 1.5 else 99])
	var vr: Rect2 = editor.view_rect()
	return hash([_lay_sig, int(editor.tool), editor.sizes, int(editor.density), editor.quick, int(editor.quick_sel),
			hot, hot_brush, notes, editor.can_undo(), editor.can_redo(), editor.hover, editor.stamp.is_empty(),
			Vector2i(vr.position / 8.0), Vector2i(vr.size / 8.0), Game.clock_mode, Game.is_night(), UI.blocking(),
			_tabs.size(), _cells.size(), Sketches.version, editor.sketch_flip, naming()])


## Карта мира: по MAP_COLS_PER_FRAME столбцов за кадр, круг за треть секунды.
func _tick_map() -> void:
	var mw: int = World.W / MAP_STEP
	var mh: int = World.H / MAP_STEP
	if _map_img == null or _map_img.get_width() != mw:
		_map_img = Image.create(mw, mh, false, Image.FORMAT_RGBA8)
		_map_img.fill(C_CAVE)
		_map_tex = ImageTexture.create_from_image(_map_img)
		_map_col = 0
	if World.tiles.size() != World.W * World.H:
		return
	if _map_cols_atlas != DB.atlas_texture:   # свои блоки мира перекрашены — цвета заново
		_map_cols_atlas = DB.atlas_texture
		_map_cols.clear()
	for _i in MAP_COLS_PER_FRAME:
		var x: int = _map_col * MAP_STEP
		var top: int = World.surface[x] if x < World.surface.size() else 0
		for py in mh:
			var y: int = py * MAP_STEP
			var tid: int = World.tiles[y * World.W + x]
			var c: Color
			if tid == IDs.T.AIR:
				c = C_SKY if y < top else C_CAVE
			else:
				if not _map_cols.has(tid):
					_map_cols[tid] = DB.tile_color(tid)
				c = _map_cols[tid]
			_map_img.set_pixel(_map_col, py, c)
		_map_col += 1
		if _map_col >= mw:
			_map_col = 0
			_map_tex.update(_map_img)
			_map_fresh = true


func _draw() -> void:
	if editor == null:
		return
	_ensure_layout()
	var font: Font = ThemeDB.fallback_font
	var fs: int = UI.FONT["small"]
	for r in _plates:
		draw_rect(r, C_PLATE)
	for e in _btns:
		var bid: String = String(e["id"])
		if not bid.begins_with("area_") and not bid.begins_with("sk_"):
			_draw_button(bid, e["r"], font, fs)
	_draw_palette(font, fs)
	_draw_quick(font, fs)
	# Кнопки набросков — поверх палитры и быстрого ряда (#1659).
	for e in _btns:
		if String(e["id"]).begins_with("sk_"):
			_draw_button(String(e["id"]), e["r"], font, fs)
	_draw_map()
	# Плашка рамки области — поверх палитры и карты: рамку могли протянуть и под ними.
	for e in _btns:
		if String(e["id"]).begins_with("area_"):
			draw_rect((e["r"] as Rect2).grow(3.0), C_PLATE)
			_draw_button(String(e["id"]), e["r"], font, fs)
	_draw_notes(font)
	_draw_tip(font, fs)


func _is_on(id: String) -> bool:
	if id.begins_with("tool"):
		return int(id.substr(4)) == int(editor.tool) and editor.stamp.is_empty()
	match id:
		"palette":
			return not collapsed
		"schemes":
			return not editor.stamp.is_empty()
		"clock":
			return Game.clock_stopped()
		"sk_flip":
			return bool(editor.sketch_flip)
	return false


func _is_off(id: String) -> bool:
	return (id == "undo" and not editor.can_undo()) or (id == "redo" and not editor.can_redo()) \
			or (id == "area_fill" and not editor.can_fill())


func _draw_button(id: String, r: Rect2, font: Font, fs: int) -> void:
	var on: bool = _is_on(id)
	var off: bool = _is_off(id)
	var fill: Color = C_CELL
	if id == "play":
		fill = C_PLAY
	elif id == "size":
		fill = Color(C_CELL, 0.0)
	if id == hot and id != "size" and not off:
		fill = fill.lightened(0.14)
	if on:
		fill = Color(C_ON.r * 0.35, C_ON.g * 0.35, C_ON.b * 0.35, 0.95)
	draw_rect(r, fill)
	if id != "size":
		draw_rect(r, C_ON if on else Color(C_LINE, 0.22), false, 2.0 if on else 1.0)
	var ink: Color = Color(C_LINE, 0.35 if off else 0.95)
	var c: Vector2 = r.get_center()
	var k: float = r.size.y / BTN
	if id.begins_with("tool"):
		_glyph_tool(int(id.substr(4)), c, k, ink)
		return
	match id:
		"palette":
			for i in 4:
				draw_rect(Rect2(c + Vector2(float(i % 2) * 9.0 - 9.0, float(i / 2) * 9.0 - 9.0) * k + Vector2(1, 1),
						Vector2(7.0, 7.0) * k), ink)
		"size-":
			draw_rect(Rect2(c + Vector2(-6.0, -1.5) * k, Vector2(12.0, 3.0) * k), ink)
		"size+":
			draw_rect(Rect2(c + Vector2(-6.0, -1.5) * k, Vector2(12.0, 3.0) * k), ink)
			draw_rect(Rect2(c + Vector2(-1.5, -6.0) * k, Vector2(3.0, 12.0) * k), ink)
		"size":
			var n: int = int(editor.size())
			draw_string(font, Vector2(r.position.x, c.y + 5.0), "%d×%d" % [n, n], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, ink)
		"undo", "redo":
			# Дуга сверху и стрелка вниз на её конце: слева — «отменить», справа — «вернуть».
			var sx: float = -1.0 if id == "undo" else 1.0
			var o: Vector2 = c + Vector2(0.0, 3.0) * k
			draw_arc(o, 8.0 * k, PI * 1.05, PI * 1.95, 16, ink, 2.5 * k, true)
			var tip: Vector2 = o + Vector2(sx * 8.0, 0.0) * k
			draw_colored_polygon(PackedVector2Array([tip + Vector2(-5.5, -3.0) * k, tip + Vector2(5.5, -3.0) * k,
					tip + Vector2(0.0, 5.0) * k]), ink)
		"schemes":
			draw_rect(Rect2(c + Vector2(-9.0, -11.0) * k, Vector2(18.0, 22.0) * k), ink)
			for i in 3:
				draw_rect(Rect2(c + Vector2(-5.0, -6.0 + 6.0 * float(i)) * k, Vector2(10.0, 2.0) * k), Color(C_PLATE, 1.0))
			draw_rect(Rect2(c + Vector2(-12.0, -8.0) * k, Vector2(4.0, 2.0) * k), ink)
			draw_rect(Rect2(c + Vector2(-12.0, 4.0) * k, Vector2(4.0, 2.0) * k), ink)
		"bag":
			draw_arc(c + Vector2(0.0, -9.0) * k, 4.5 * k, PI, TAU, 10, ink, 2.5 * k, true)
			draw_rect(Rect2(c + Vector2(-10.0, -9.0) * k, Vector2(20.0, 20.0) * k), ink)
			draw_rect(Rect2(c + Vector2(-10.0, -2.5) * k, Vector2(20.0, 2.0) * k), Color(C_PLATE, 1.0))
			draw_rect(Rect2(c + Vector2(-6.0, 2.5) * k, Vector2(12.0, 6.0) * k), Color(C_PLATE, 1.0))
		"clock":
			var o: Vector2 = c + Vector2(0.0, -1.0 if Game.clock_stopped() else 0.0)
			if Game.is_night():
				draw_circle(o, 8.0 * k, ink)
				draw_circle(o + Vector2(4.0, -3.5) * k, 7.5 * k, fill if not on else Color(C_ON.r * 0.35, C_ON.g * 0.35, C_ON.b * 0.35))
			else:
				draw_circle(o, 5.0 * k, ink)
				for i in 8:
					var ray: Vector2 = Vector2.RIGHT.rotated(TAU * float(i) / 8.0)
					draw_line(o + ray * 7.5 * k, o + ray * 11.0 * k, ink, 2.0 * k)
			if Game.clock_stopped():
				draw_rect(Rect2(o + Vector2(-9.0, 12.0) * k, Vector2(18.0, 2.0) * k), ink)
		"cat":
			var o: Vector2 = c + Vector2(0.0, 2.0) * k
			draw_circle(o, 9.0 * k, ink)
			for sx in [-1.0, 1.0]:
				draw_colored_polygon(PackedVector2Array([o + Vector2(float(sx) * 9.0, -3.0) * k,
						o + Vector2(float(sx) * 8.0, -13.0) * k, o + Vector2(float(sx) * 2.0, -8.0) * k]), ink)
				draw_circle(o + Vector2(float(sx) * 3.5, -1.0) * k, 1.6 * k, Color(C_PLATE, 1.0))
			draw_rect(Rect2(o + Vector2(-1.0, 2.0) * k, Vector2(2.0, 2.0) * k), Color(C_PLATE, 1.0))
		"play":
			var t: float = 7.0 * k
			var px: float = r.position.x + 14.0
			draw_colored_polygon(PackedVector2Array([Vector2(px, c.y - t), Vector2(px + t * 1.5, c.y), Vector2(px, c.y + t)]), C_LINE)
			draw_string(font, Vector2(px + t * 1.5 + 8.0, c.y + 6.0), tr("Играть", "кнопка редактора"), HORIZONTAL_ALIGNMENT_LEFT,
					r.end.x - px - t * 1.5 - 10.0, UI.FONT["body"], C_LINE)
		"menu":
			for x in [-6.0, 2.0]:
				draw_rect(Rect2(c + Vector2(float(x), -8.0) * k, Vector2(4.0, 16.0) * k), ink)
		"area_fill":
			# Значок кисти, которой зальётся рамка, и слово.
			var icon: Rect2 = Rect2(r.position + Vector2(6.0, 6.0), Vector2(r.size.y - 12.0, r.size.y - 12.0))
			var tex: Texture2D = EditorPalette.icon_of(editor.brush())
			if tex != null:
				draw_texture_rect(tex, icon, false, Color(1, 1, 1, 0.4 if off else 1.0))
			draw_string(font, Vector2(icon.end.x + 6.0, c.y + 6.0), tr("Залить", "рамка области"), HORIZONTAL_ALIGNMENT_LEFT,
					r.end.x - icon.end.x - 10.0, UI.FONT["body"], ink)
		"area_clear":
			# Ластик и слово.
			var o: Vector2 = Vector2(r.position.x + 18.0, c.y)
			_glyph_tool(MapEditor.Tool.ERASER, o, k * 0.8, ink)
			draw_string(font, Vector2(o.x + 14.0, c.y + 6.0), tr("Очистить", "рамка области"), HORIZONTAL_ALIGNMENT_LEFT,
					r.end.x - o.x - 18.0, UI.FONT["body"], ink)
		"area_copy":
			# Альбом набросков и слово.
			var icon: Rect2 = Rect2(r.position + Vector2(6.0, 6.0), Vector2(r.size.y - 12.0, r.size.y - 12.0))
			draw_texture_rect(EditorPalette.book_icon(), icon, false)
			draw_string(font, Vector2(icon.end.x + 6.0, c.y + 6.0), _area_word(id), HORIZONTAL_ALIGNMENT_LEFT,
					r.end.x - icon.end.x - 10.0, UI.FONT["body"], ink)
		"area_drop":
			for sx in [-1.0, 1.0]:
				draw_line(c + Vector2(-7.0 * sx, -7.0) * k, c + Vector2(7.0 * sx, 7.0) * k, ink, 3.0 * k)
		"sk_flip":
			# Две стрелки навстречу и черта между ними: «⇆», зеркало.
			draw_rect(Rect2(c + Vector2(-1.0, -11.0) * k, Vector2(2.0, 22.0) * k), ink)
			for sx in [-1.0, 1.0]:
				var tip: Vector2 = c + Vector2(float(sx) * 11.0, 0.0) * k
				draw_line(c + Vector2(float(sx) * 4.0, 0.0) * k, tip, ink, 2.5 * k)
				draw_colored_polygon(PackedVector2Array([tip + Vector2(float(sx) * 2.0, 0.0) * k,
						tip + Vector2(-float(sx) * 4.0, -4.5) * k, tip + Vector2(-float(sx) * 4.0, 4.5) * k]), ink)
		"sk_rename", "sk_delete":
			var word: String = tr("Имя", "набросок") if id == "sk_rename" else tr("Удалить", "набросок")
			var armed: bool = id == "sk_delete" and _del_id != 0 and float(Time.get_ticks_msec()) * 0.001 <= _del_until
			draw_string(font, Vector2(r.position.x, c.y + 5.0), word, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs,
					MapEditor.C_DENY if armed else ink)


## Значок инструмента: кисть, ластик, область, сеятель, рука.
func _glyph_tool(t: int, c: Vector2, k: float, ink: Color) -> void:
	match t:
		MapEditor.Tool.BRUSH:
			draw_colored_polygon(PackedVector2Array([c + Vector2(-11.0, 11.0) * k, c + Vector2(-9.0, 3.0) * k,
					c + Vector2(5.0, -11.0) * k, c + Vector2(11.0, -5.0) * k, c + Vector2(-3.0, 9.0) * k]), ink)
			draw_line(c + Vector2(1.0, -7.0) * k, c + Vector2(7.0, -1.0) * k, Color(C_PLATE, 1.0), 2.0 * k)
		MapEditor.Tool.ERASER:
			draw_colored_polygon(PackedVector2Array([c + Vector2(-11.0, 3.0) * k, c + Vector2(1.0, -9.0) * k,
					c + Vector2(11.0, 1.0) * k, c + Vector2(-1.0, 13.0) * k]), ink)
			draw_line(c + Vector2(-5.0, -3.0) * k, c + Vector2(5.0, 7.0) * k, Color(C_PLATE, 1.0), 2.0 * k)
		MapEditor.Tool.AREA:
			var q: float = 10.0 * k
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var p: Vector2 = c + Vector2(float(sx), float(sy)) * q
					draw_line(p, p - Vector2(float(sx) * 7.0 * k, 0.0), ink, 2.5 * k)
					draw_line(p, p - Vector2(0.0, float(sy) * 7.0 * k), ink, 2.5 * k)
		MapEditor.Tool.SEED:
			# Зёрна: чем гуще сеет сеятель, тем их больше (редко — три, средне — шесть, густо — девять).
			var dots: Array = [Vector2(-8, -6), Vector2(8, -1), Vector2(-3, 8), Vector2(2, -9), Vector2(-9, 3), Vector2(7, 8),
					Vector2(0, -1), Vector2(-3, -10), Vector2(10, -9)]
			for i in mini(dots.size(), 3 * (int(editor.density) + 1)):
				draw_rect(Rect2(c + Vector2(dots[i]) * k - Vector2(2.0, 2.0) * k, Vector2(4.0, 4.0) * k), ink)
		MapEditor.Tool.HAND:
			draw_rect(Rect2(c + Vector2(-7.0, -1.0) * k, Vector2(15.0, 12.0) * k), ink)
			for i in 4:
				draw_rect(Rect2(c + Vector2(-7.0 + 4.0 * float(i), -11.0 + (2.0 if i == 0 or i == 3 else 0.0)) * k,
						Vector2(3.0, 11.0) * k), ink)
			draw_rect(Rect2(c + Vector2(-12.0, 1.0) * k, Vector2(5.0, 4.0) * k), ink)


func _draw_palette(font: Font, fs: int) -> void:
	if not _pal.has_area():
		return
	draw_rect(_pal, C_PLATE)
	for t in _tabs:
		var r: Rect2 = t["r"]
		var on: bool = String(t["id"]) == tab
		draw_rect(r, Color(C_ON.r * 0.35, C_ON.g * 0.35, C_ON.b * 0.35, 0.95) if on else C_CELL)
		draw_rect(r, C_ON if on else Color(C_LINE, 0.18), false, 2.0 if on else 1.0)
		var tex: Texture2D = EditorPalette.icon_of(t["icon"])
		if tex != null:
			var side: float = minf(r.size.x, r.size.y) - 8.0
			draw_texture_rect(tex, Rect2(r.get_center() - Vector2(side, side) * 0.5, Vector2(side, side)), false)
	var cur: Dictionary = editor.brush()
	for e in _cells:
		var r: Rect2 = e["r"]
		var b: Dictionary = e["b"]
		var sel: bool = EditorPalette.same(b, cur)
		draw_rect(r, C_CELL.lightened(0.12) if EditorPalette.same(b, hot_brush) else C_CELL)
		_draw_icon(b, r.grow(-4.0))
		if EditorPalette.is_dna_seed(b):
			_dna_badge(r)
		if sel:
			draw_rect(r, C_ON, false, 2.0)
	if tab == EditorPalette.TAB_SKETCHES and _cells.is_empty():
		# Пустой альбом: как туда попасть.
		var hint: String = tr("Пусто. Выдели кусок карты инструментом «Область» и нажми «В наброски» — он появится тут.")
		var top_y: float = _pal.position.y + PAD + TAB * float(ceili(float(_tabs.size()) / float(TAB_COLS))) + 10.0
		draw_multiline_string(font, Vector2(_pal.position.x + PAD, top_y + float(fs)), hint, HORIZONTAL_ALIGNMENT_LEFT,
				_pal.size.x - 2.0 * PAD, fs, 5, C_DIM)
	# Полоса прокрутки и имя: что под курсором, иначе — название вкладки.
	if _rows_all > _rows_vis and not _cells.is_empty():
		var first: Rect2 = _cells[0]["r"]
		var h: float = CELL * float(_rows_vis)
		var bar: float = h * float(_rows_vis) / float(_rows_all)
		var by: float = first.position.y + (h - bar) * float(scroll) / float(maxi(1, _rows_all - _rows_vis))
		draw_rect(Rect2(_pal.end.x - 4.0, by, 2.0, bar), Color(C_LINE, 0.4))
	var title: String = ""
	for t in _tabs:
		if String(t["id"]) == tab:
			title = String(t["name"])
	var named: Dictionary = hot_brush
	if named.is_empty() and tab == EditorPalette.TAB_SKETCHES and EditorPalette.is_sketch(cur):
		named = cur   # во вкладке набросков — имя и размер выбранного
	if not named.is_empty():
		title = EditorPalette.name_of(named)
		if EditorPalette.is_sketch(named):
			var s: Dictionary = Sketches.find(int(named["id"]))
			if not s.is_empty():
				title = "%s · %d × %d" % [String(s["title"]), int(s["w"]), int(s["h"])]
	draw_string(font, Vector2(_pal.position.x + PAD, _pal.end.y - 9.0), title, HORIZONTAL_ALIGNMENT_LEFT,
			_pal.size.x - 2.0 * PAD, fs, C_LINE if not named.is_empty() else C_DIM)


func _draw_quick(font: Font, fs: int) -> void:
	draw_rect(_quick_plate, C_PLATE)
	for i in _quick.size():
		var r: Rect2 = _quick[i]
		var b: Dictionary = editor.quick[i]
		var sel: bool = i == int(editor.quick_sel)
		draw_rect(r, C_CELL)
		if not b.is_empty():
			_draw_icon(b, r.grow(-4.0))
			if EditorPalette.is_dna_seed(b):
				_dna_badge(r)
		if not UI.touch_on:
			draw_string(font, r.position + Vector2(3.0, 13.0), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(C_LINE, 0.7))
		draw_rect(r, C_ON if sel else Color(C_LINE, 0.18), false, 2.0 if sel else 1.0)
	# Строка над рядом: чем и как рисуем, что под курсором.
	var line: String = status_line()
	var w: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var at: Vector2 = Vector2(floorf((size.x - w) * 0.5), _quick_plate.position.y - 8.0)
	draw_rect(Rect2(at + Vector2(-6.0, -15.0), Vector2(w + 12.0, 20.0)), C_PLATE)
	draw_string(font, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_LINE)


## Значок кисти в ячейке: набросок — его картинка без искажения (по середине ячейки), остальное —
## на всю ячейку.
func _draw_icon(b: Dictionary, r: Rect2) -> void:
	var tex: Texture2D = EditorPalette.icon_of(b)
	if tex == null:
		return
	if not EditorPalette.is_sketch(b) or int(b.get("id", 0)) <= 0:
		draw_texture_rect(tex, r, false)
		return
	var ts: Vector2 = Vector2(tex.get_size())
	var k: float = minf(r.size.x / maxf(1.0, ts.x), r.size.y / maxf(1.0, ts.y))
	var fit: Vector2 = ts * k
	draw_rect(r, Color(0.06, 0.07, 0.1, 0.9))
	draw_texture_rect(tex, Rect2(r.position + (r.size - fit) * 0.5, fit), false)


## Значок кисти «с твоей ДНК» (#955): квадратик главного цвета нашивки строителя в углу ячейки;
## нашивки нет — белый: дерево встанет обычным, но с подписью.
func _dna_badge(r: Rect2) -> void:
	var p = Game.player
	var dna: int = int(p.get("dna")) if p != null and is_instance_valid(p) else Dna.NONE
	var fill: Color = Dna.color(dna, 0) if dna != Dna.NONE else Color.WHITE
	var side: float = maxf(6.0, roundf(r.size.x * 0.3))
	var box: Rect2 = Rect2(r.end - Vector2(side + 3.0, side + 3.0), Vector2(side, side))
	draw_rect(box.grow(1.0), Color(0.08, 0.08, 0.1, 0.95))
	draw_rect(box, fill)
	if dna != Dna.NONE:
		draw_rect(Rect2(box.position + Vector2(side * 0.5, 0.0), Vector2(side * 0.5, side * 0.5)), Dna.color(dna, 1))


## «Кисть 3×3 · Камень · клетка 312, 47: Уголь».
func status_line() -> String:
	if editor == null:
		return ""
	var parts: PackedStringArray = PackedStringArray()
	if not editor.stamp.is_empty():
		parts.append(tr("Схема «%s»") % GhostPlan.title_shown(String(editor.stamp.get("title", GhostPlan.UNTITLED))))
	else:
		var t: int = int(editor.tool)
		var head: String = tr(MapEditor.TOOL_NAMES[t])
		var sketch: bool = t == MapEditor.Tool.BRUSH and EditorPalette.is_sketch(editor.brush())
		if t != MapEditor.Tool.HAND and t != MapEditor.Tool.AREA and not sketch:
			head += " %d×%d" % [int(editor.size()), int(editor.size())]
		if t == MapEditor.Tool.SEED:
			head += ", %s" % tr(MapEditor.DENSITY_NAMES[int(editor.density)])
		parts.append(head)
		var b: Dictionary = editor.brush()
		if t != MapEditor.Tool.ERASER and t != MapEditor.Tool.HAND:
			parts.append(EditorPalette.name_of(b) if not b.is_empty() else tr("кисть пуста"))
		if sketch:
			parts.append(tr("отпусти палец — встанет") if UI.touch_on else tr("клик — поставить, F — зеркально"))
	var c: Vector2i = editor.hover
	if c != MapEditor.NO_CELL and World.in_bounds(c.x, c.y):
		var what: String = ""
		var m = World.machines.get(c)
		if m != null and is_instance_valid(m):
			var item: int = MachineBase.machine_item_id(String(m.kind))
			what = tr(DB.item_name(item)) if item != IDs.I.NONE else String(m.kind)
		elif World.get_tile_v(c) != IDs.T.AIR:
			what = tr(DB.tile_name(World.get_tile_v(c)))
		parts.append(tr("клетка %d, %d%s") % [c.x, c.y, (": " + what) if what != "" else ""])
	return " · ".join(parts)


func _draw_map() -> void:
	if not _map.has_area() or _map_tex == null:
		return
	draw_rect(_map.grow(3.0), C_PLATE)
	draw_texture_rect(_map_tex, _map, false)
	var sx: float = _map.size.x / float(World.W)
	var sy: float = _map.size.y / float(World.H)
	for c in World.machines:
		draw_rect(Rect2(_map.position + Vector2(float(c.x) * sx, float(c.y) * sy) - Vector2(0.5, 0.5), Vector2(2.0, 2.0)),
				HUD.C_MAP_BUILT)
	var vr: Rect2 = editor.view_rect()
	var k: Vector2 = Vector2(sx, sy) / float(World.TILE)
	var fr: Rect2 = Rect2(_map.position + vr.position * k, vr.size * k).intersection(_map)
	if fr.has_area():
		draw_rect(fr, C_LINE, false, 1.0)
	draw_rect(_map, Color(C_LINE, 0.3), false, 1.0)


## Строки игры (Game.notify): в редакторе их показывает панель — HUD спрятан.
func _draw_notes(font: Font) -> void:
	if UI.hud == null or UI.blocking():
		return
	var fb: int = UI.FONT["small"]
	var notes: Array = UI.hud.notes
	var line_h: float = font.get_height(fb)
	var bottom: float = _quick_plate.position.y - 32.0
	var max_w: float = minf(size.x - 2.0 * PAD - 24.0, 620.0)
	var shown: int = 0
	for i in range(notes.size() - 1, -1, -1):
		if shown >= 3:
			break
		var n: Dictionary = notes[i]
		var text: String = String(n["text"])
		var a: float = clampf(float(n["ttl"]) / 1.5, 0.0, 1.0)
		# Длинная строка — в две-три: обрезок «Сеятель: сеет выбранный бло…» ничего не говорит.
		var box: Vector2 = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, max_w, fb, 3)
		var w: float = minf(box.x, max_w)
		var h: float = maxf(line_h, box.y)
		var at: Vector2 = Vector2(floorf((size.x - w) * 0.5), bottom - h)
		draw_rect(Rect2(at + Vector2(-6.0, -2.0), Vector2(w + 12.0, h + 4.0)), Color(C_PLATE, C_PLATE.a * a))
		var col: Color = n["color"]
		draw_multiline_string(font, at + Vector2(0.0, font.get_ascent(fb)), text, HORIZONTAL_ALIGNMENT_LEFT, max_w, fb, 3,
				Color(col.r, col.g, col.b, a))
		bottom -= h + 6.0
		shown += 1


## Подсказка кнопки id на языке игрока ("" — подсказки нет).
func tip_text(id: String) -> String:
	if id.begins_with("tool"):
		var t: int = int(id.substr(4))
		var text: String = "%s (%s)" % [tr(MapEditor.TOOL_NAMES[t]), MapEditor.TOOL_KEY_NAMES[t]]
		if t == MapEditor.Tool.SEED:
			text += tr(" — ещё раз: густота")
		return text
	return tr(String(TIPS.get(id, ""))) if TIPS.has(id) else ""


## Подсказка кнопки под курсором (только мышь): что делает и какой клавишей.
func _draw_tip(font: Font, fs: int) -> void:
	if hot == "" or hot == "size":
		return
	var text: String = tip_text(hot)
	if text == "":
		return
	for e in _btns:
		if String(e["id"]) != hot:
			continue
		var r: Rect2 = e["r"]
		var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 12.0
		var x: float = clampf(r.position.x, PAD, maxf(PAD, size.x - PAD - w))
		var plate: Rect2 = Rect2(x, r.end.y + 6.0, w, 22.0)
		draw_rect(plate, Color(C_PLATE, 0.96))
		draw_rect(plate, Color(C_LINE, 0.3), false, 1.0)
		draw_string(font, plate.position + Vector2(6.0, 16.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_LINE)
