class_name SchemeBook
extends Control
## Тетрадь схем (docs/logic.md, пакет 3): готовые схемы на лучах для ребёнка — картинка
## «что куда ставить», три-четыре шага и что нужно (иконки и сколько; есть в рюкзаке —
## зелёным). Открывается N или из журнала (J → вкладка «Тетрадь схем»; на телефоне —
## кнопка J). Схема «Кодовый замок» — задание Звездочёта (Game.lock_quest).
##
## Открытая тетрадь, как журнал, забирает ввод у мира (UI.blocking()).

const W: float = 820.0
const H: float = 520.0
const LIST_X: float = 16.0
const LIST_Y: float = 64.0
const LIST_W: float = 236.0
const ROW: float = 34.0
const PAGE_X: float = 270.0
const PAGE_W: float = 534.0
const DIAG_Y: float = 96.0
const DIAG_H: float = 170.0
const CELL: float = 34.0
const ICON: float = 26.0
const C_TEXT: Color = Color(0.95, 0.9, 0.72)
const C_DIM: Color = Color(0.62, 0.65, 0.72)
const C_EDGE: Color = Color(0.75, 0.68, 0.45, 0.8)
const C_OK: Color = Color(0.55, 0.95, 0.6)
const C_MISS: Color = Color(1.0, 0.72, 0.5)

## Страница: title, line — что делает, cells — [x, y, предмет, подпись], beams —
## [x0, y0, x1, y1, цвет Beams], steps — шаги, quest — задание Звездочёта.
const PAGES: Array = [
	{"title": "Автодверь", "line": "Нажал кнопку — дверь открыта 2 секунды.",
		"cells": [[0, 1, IDs.I.EMBER, ""], [2, 1, IDs.I.BUTTON, ""], [5, 1, IDs.I.LIGHT_DOOR, ""], [5, 0, IDs.I.LIGHT_DOOR, ""]],
		"beams": [[0, 1, 5, 1, Beams.R]],
		"steps": ["Огонёк — носиком к двери (ПКМ поворачивает).", "Между ними — кнопка.",
			"E по кнопке — луч бежит в дверь, и она открывается вся.", "Две двери друг над другом — одна створка."]},
	{"title": "Подошёл — открылось", "line": "Встал на плитку перед дверью — дверь открыта.",
		"cells": [[0, 1, IDs.I.EMBER, ""], [2, 1, IDs.I.PLATE, ""], [5, 1, IDs.I.LIGHT_DOOR, ""], [5, 0, IDs.I.LIGHT_DOOR, ""]],
		"beams": [[0, 1, 5, 1, Beams.R]],
		"steps": ["Нажимная плитка лежит на полу перед дверью.", "Огонёк светит сквозь плитку в дверь.",
			"Встал — луч прошёл, дверь открыта. Ушёл — закрылась.", "Добавь датчик «ДЕНЬ» — ночью не откроется."]},
	{"title": "Кодовый замок", "line": "Дверь открывается, только когда включены ОБА рычага.", "quest": true,
		"cells": [[0, 3, IDs.I.EMBER, ""], [2, 3, IDs.I.SHUTTER, "ДА"], [4, 3, IDs.I.SHUTTER, "ДА"],
			[7, 3, IDs.I.LIGHT_DOOR, ""], [7, 2, IDs.I.LIGHT_DOOR, ""],
			[2, 0, IDs.I.EMBER, ""], [2, 1, IDs.I.LEVER, ""], [4, 0, IDs.I.EMBER, ""], [4, 1, IDs.I.LEVER, ""]],
		"beams": [[0, 3, 7, 3, Beams.R], [2, 0, 2, 3, Beams.G], [4, 0, 4, 3, Beams.G]],
		"steps": ["Главный огонёк светит в дверь через две заслонки. E по заслонке — режим «ДА».",
			"Над каждой заслонкой — свой огонёк носиком вниз и рычаг.",
			"Включены оба рычага — луч проходит, дверь открыта. Один — закрыта.",
			"Хитрость: третья заслонка «НЕ» с рычагом-ловушкой запирает замок."]},
	{"title": "Выключатель с памятью", "line": "Нажал — дверь открыта насовсем, нажал ещё — закрыта.",
		"cells": [[0, 1, IDs.I.EMBER, ""], [2, 1, IDs.I.BUTTON, ""], [4, 1, IDs.I.LATCH, ""],
			[7, 1, IDs.I.LIGHT_DOOR, ""], [7, 0, IDs.I.LIGHT_DOOR, ""]],
		"beams": [[0, 1, 4, 1, Beams.R], [4, 1, 7, 1, Beams.R]],
		"steps": ["Огонёк → кнопка → защёлка → дверь.", "Импульс кнопки включает защёлку — она светит дальше сама.",
			"Второе нажатие выключает. Так же с плиткой: встал — свет насовсем.", "E по защёлке — переключить руками."]},
	{"title": "Мигалка", "line": "Лампа мигает сама: луч то есть, то нет.",
		"cells": [[0, 1, IDs.I.EMBER, ""], [2, 1, IDs.I.BLINKER, "1 с"], [4, 1, IDs.I.SIGNAL_LAMP, ""]],
		"beams": [[0, 1, 4, 1, Beams.G]],
		"steps": ["Огонёк → мигалка → цветная лампа.", "ПКМ по мигалке — чаще или реже: 0,2 · 0,5 · 1 · 2 с.",
			"Вместо лампы — салютница: салют каждую секунду!"]},
	{"title": "Мелодия", "line": "Пианино играют по очереди — сами, по кругу.",
		"cells": [[0, 1, IDs.I.EMBER, ""], [1, 1, IDs.I.BLINKER, "2 с"], [3, 1, IDs.I.PIANO, "ДО"], [4, 1, IDs.I.DELAY, ""],
			[5, 1, IDs.I.PIANO, "МИ"], [6, 1, IDs.I.DELAY, ""], [7, 1, IDs.I.PIANO, "СОЛЬ"], [8, 1, IDs.I.DELAY, ""],
			[9, 1, IDs.I.PIANO, "ДО"]],
		"beams": [[0, 1, 9, 1, Beams.B]],
		"steps": ["Луч идёт сквозь пианино дальше: пианино → задержка → пианино…",
			"ПКМ по пианино — нота, по задержке — пауза: 0,1 · 0,2 · 0,3 · 0,5 · 1 · 2 с.",
			"Мигалка в начале — мелодия звучит сама. Вместо неё кнопка — по нажатию.",
			"Звучит у всех по сети в один такт."]},
	{"title": "Сигнализация", "line": "Враг подошёл — «мяу!» и салют в небо.",
		"cells": [[0, 1, IDs.I.EMBER, ""], [2, 1, IDs.I.SENSOR, "ВРАГ"], [4, 1, IDs.I.PIANO, "СИ"], [6, 1, IDs.I.LAUNCHER, ""]],
		"beams": [[0, 1, 6, 1, Beams.R]],
		"steps": ["Датчик: E — режим «ВРАГ» (враг ближе 8 клеток).", "Пианино мяукает и пропускает луч дальше — в салютницу.",
			"Поставь у входа в базу — услышишь, что идут тени."]},
	{"title": "Автомат с угощением", "line": "Встал на плитку — получил яблоко.",
		"cells": [[0, 2, IDs.I.EMBER, ""], [2, 2, IDs.I.PLATE, ""], [4, 2, IDs.I.DISPENSER, "→"], [4, 1, IDs.I.CHEST, ""],
			[6, 2, IDs.I.APPLE, ""]],
		"beams": [[0, 2, 4, 2, Beams.R]],
		"steps": ["Раздатчик берёт предмет из сундука рядом и бросает вперёд (ПКМ — куда).",
			"Положи в сундук яблоки, вишни или фонари.", "Встал на плитку — одна штука. С мигалкой — раздаёт сам."]},
]

var page: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## Открыть тетрадь; p ≥ 0 — на этой странице. Пока задание Звездочёта не сдано —
## сразу на «Кодовом замке».
func open(p: int = -1) -> void:
	if p >= 0:
		page = clampi(p, 0, PAGES.size() - 1)
	elif Game.lock_quest == 1:
		page = quest_page()
	visible = true
	queue_redraw()


func close() -> void:
	visible = false


static func quest_page() -> int:
	for i in PAGES.size():
		if bool(PAGES[i].get("quest", false)):
			return i
	return 0


## Что нужно для страницы i: предмет → сколько (без яблока-«угощения»).
static func need(i: int) -> Dictionary:
	var out: Dictionary = {}
	for c in PAGES[i]["cells"]:
		var id: int = int(c[2])
		if id == IDs.I.APPLE:
			continue
		out[id] = int(out.get(id, 0)) + 1
	return out


func _panel_pos() -> Vector2:
	return Vector2((size.x - W) * 0.5, (size.y - H) * 0.5)


func _close_rect() -> Rect2:
	return Rect2(_panel_pos() + Vector2(W - 38.0, 8.0), Vector2(30.0, 30.0))


## Вкладка «Журнал» — к журналу экспедиции.
func _tab_rect() -> Rect2:
	return Rect2(_panel_pos() + Vector2(W - 200.0, 8.0), Vector2(152.0, 30.0))


func _row_rect(i: int) -> Rect2:
	return Rect2(_panel_pos() + Vector2(LIST_X, LIST_Y + float(i) * ROW), Vector2(LIST_W, ROW - 4.0))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			page = maxi(0, page - 1)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			page = mini(PAGES.size() - 1, page + 1)
			queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			click(mb.position)
	elif event is InputEventMouseMotion:
		queue_redraw()


func click(pos: Vector2) -> void:
	if _close_rect().has_point(pos):
		close()
		return
	if _tab_rect().has_point(pos):
		close()
		UI.toggle_journal()
		return
	for i in PAGES.size():
		if _row_rect(i).has_point(pos):
			page = i
			queue_redraw()
			return


## Стрелки ↑↓ листают (UI передаёт клавиши, пока тетрадь открыта).
func key(code: int) -> bool:
	if code == KEY_UP or code == KEY_W:
		page = maxi(0, page - 1)
	elif code == KEY_DOWN or code == KEY_S:
		page = mini(PAGES.size() - 1, page + 1)
	else:
		return false
	queue_redraw()
	return true


func _draw() -> void:
	var o: Vector2 = _panel_pos()
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(o, Vector2(W, H)), Color(0.06, 0.07, 0.09, 0.96))
	draw_rect(Rect2(o, Vector2(W, H)), C_EDGE, false, 2.0)
	draw_string(font, o + Vector2(16, 28), "ТЕТРАДЬ СХЕМ", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"], C_TEXT)
	draw_string(font, o + Vector2(16, 50), "логика на лучах: что куда поставить", HORIZONTAL_ALIGNMENT_LEFT, -1,
			UI.FONT["small"], C_DIM)
	var tr: Rect2 = _tab_rect()
	draw_rect(tr, Color(0.12, 0.12, 0.10))
	draw_rect(tr, C_EDGE, false, 1.0)
	draw_string(font, tr.position + Vector2(0, 21), "‹ Журнал", HORIZONTAL_ALIGNMENT_CENTER, tr.size.x, UI.FONT["small"], C_TEXT)
	var cr: Rect2 = _close_rect()
	draw_rect(cr, Color(0.12, 0.12, 0.10))
	draw_rect(cr, C_EDGE, false, 1.0)
	draw_line(cr.position + Vector2(9, 9), cr.end - Vector2(9, 9), C_TEXT, 2.0)
	draw_line(Vector2(cr.end.x - 9, cr.position.y + 9), Vector2(cr.position.x + 9, cr.end.y - 9), C_TEXT, 2.0)
	_draw_list(font)
	_draw_page(o, font)
	draw_string(font, o + Vector2(16, H - 10),
			"Тап по схеме — открыть   × — закрыть" if UI.touch_on
			else "ЛКМ по схеме — открыть   ↑↓ — листать   N — закрыть   J — журнал",
			HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], Color(0.7, 0.72, 0.78, 0.9))


func _draw_list(font: Font) -> void:
	var mp: Vector2 = get_local_mouse_position()
	for i in PAGES.size():
		var r: Rect2 = _row_rect(i)
		if i == page:
			draw_rect(r, Color(0.22, 0.2, 0.12, 0.9))
		elif r.has_point(mp):
			draw_rect(r, Color(0.14, 0.14, 0.11, 0.9))
		var p: Dictionary = PAGES[i]
		var title: String = "%d. %s" % [i + 1, String(p["title"])]
		var col: Color = C_TEXT
		if bool(p.get("quest", false)) and Game.lock_quest == 1:
			title += "  ★"
			col = Color(1.0, 0.86, 0.45)
		elif bool(p.get("quest", false)) and Game.lock_quest >= 2:
			title += "  ✓"
		draw_string(font, r.position + Vector2(8, 21), title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 10, UI.FONT["small"], col)


func _draw_page(o: Vector2, font: Font) -> void:
	var p: Dictionary = PAGES[page]
	var x: float = o.x + PAGE_X
	draw_line(Vector2(x - 10, o.y + 60), Vector2(x - 10, o.y + H - 26), Color(1, 1, 1, 0.1), 1.0)
	draw_string(font, Vector2(x, o.y + 76), String(p["title"]), HORIZONTAL_ALIGNMENT_LEFT, PAGE_W, UI.FONT["body"], C_TEXT)
	var line: String = String(p["line"])
	if bool(p.get("quest", false)) and Game.lock_quest == 1:
		line = "★ Задание Звездочёта: собери у обсерватории. " + line
	draw_string(font, Vector2(x, o.y + 94), line, HORIZONTAL_ALIGNMENT_LEFT, PAGE_W, UI.FONT["small"], C_DIM)
	var box: Rect2 = Rect2(Vector2(x, o.y + DIAG_Y + 8.0), Vector2(PAGE_W, DIAG_H))
	draw_rect(box, Color(0.10, 0.12, 0.16))
	draw_rect(box, Color(1, 1, 1, 0.08), false, 1.0)
	_draw_diagram(box, p, font)
	var y: float = box.end.y + 22.0
	var n: int = 1
	var fs: int = UI.FONT["small"]
	for st in p["steps"]:
		# Шаг в две строки, если не влез: перенос по словам, а не обрезка.
		var text: String = String(st)
		var h: float = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, PAGE_W - 22, fs).y
		draw_string(font, Vector2(x, y), "%d." % n, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.86, 0.45))
		draw_multiline_string(font, Vector2(x + 22, y), text, HORIZONTAL_ALIGNMENT_LEFT, PAGE_W - 22, fs, 2, C_TEXT)
		y += maxf(20.0, h) + 4.0
		n += 1
	_draw_need(Vector2(x, o.y + H - 62.0), font)


## Клетки схемы по центру рамки: лучи линиями цвета, поверх — иконки построек.
func _draw_diagram(box: Rect2, p: Dictionary, font: Font) -> void:
	var cols: int = 1
	var rows: int = 1
	for c in p["cells"]:
		cols = maxi(cols, int(c[0]) + 1)
		rows = maxi(rows, int(c[1]) + 1)
	var org: Vector2 = box.position + (box.size - Vector2(float(cols), float(rows)) * CELL) * 0.5
	for gy in rows:
		for gx in cols:
			draw_rect(Rect2(org + Vector2(gx, gy) * CELL, Vector2(CELL, CELL)), Color(1, 1, 1, 0.03), false, 1.0)
	for b in p["beams"]:
		var a: Vector2 = org + (Vector2(float(b[0]), float(b[1])) + Vector2(0.5, 0.5)) * CELL
		var z: Vector2 = org + (Vector2(float(b[2]), float(b[3])) + Vector2(0.5, 0.5)) * CELL
		var col: Color = Beams.COLOR[int(b[4]) & 7]
		draw_line(a, z, Color(col, 0.35), 6.0)
		draw_line(a, z, col, 2.0)
	for c in p["cells"]:
		var at: Vector2 = org + Vector2(float(c[0]), float(c[1])) * CELL
		var r: Rect2 = Rect2(at + Vector2(CELL - ICON, CELL - ICON) * 0.5, Vector2(ICON, ICON))
		draw_rect(r.grow(2.0), Color(0.06, 0.07, 0.09, 0.9))
		var tex: Texture2D = DB.item_texture(int(c[2]))
		if tex != null:
			draw_texture_rect(tex, r, false)
		var tag: String = String(c[3])
		if tag != "":
			draw_string(font, Vector2(at.x - 8.0, at.y + CELL + 12.0), tag, HORIZONTAL_ALIGNMENT_CENTER, CELL + 16.0,
					UI.FONT["small"], Color(1.0, 0.86, 0.45))


## «Нужно:» — иконки и сколько; хватает в рюкзаке — зелёным.
func _draw_need(at: Vector2, font: Font) -> void:
	draw_string(font, at + Vector2(0, 20), "Нужно:", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], C_DIM)
	var x: float = at.x + 64.0
	var inv = UI.player.inv if UI.player != null and is_instance_valid(UI.player) else null
	var nd: Dictionary = need(page)
	for id in nd.keys():
		var tex: Texture2D = DB.item_texture(int(id))
		var r: Rect2 = Rect2(Vector2(x, at.y + 2.0), Vector2(24, 24))
		if tex != null:
			draw_texture_rect(tex, r, false)
		var have: int = inv.count_of(int(id)) if inv != null else 0
		var enough: bool = have >= int(nd[id])
		draw_string(font, Vector2(x + 26.0, at.y + 20.0), "×%d" % int(nd[id]), HORIZONTAL_ALIGNMENT_LEFT, -1,
				UI.FONT["small"], C_OK if enough else C_MISS)
		x += 62.0
		if x > at.x + PAGE_W - 40.0:
			break
