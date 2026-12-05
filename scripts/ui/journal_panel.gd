class_name JournalPanel
extends Control
## Журнал (клавиша J; ADR-001, § 4.9): дневник Первой семёрки — котиков, которые
## первыми пришли на луг: кто есть кто, главы дневника, записки из шкатулок теней и
## полученные чертежи (#169). Вкладка «Тетрадь схем» — готовые схемы на лучах
## (SchemeBook, docs/logic.md).
##
## Тексты — из `Lore` (детерминированы сидом мира), что прочитано и найдено —
## из `Tech` (`read_chapters`, `fragments`). Неоткрытая глава видна строкой «▒▒▒».
## Котик с двойником в списке ничем не выделен: кто это — рассказывают главы.
## Чертёж — иконка предмета и короткое имя (DB.item_name), без рецепта и
## без строки «N из M». Список берётся из Game.blueprints.
##
## Окно занимает весь экран (UI.place_window). Пять блоков — главы, текст главы, записки,
## чертежи, кто есть кто — раскладываются под экран: лёжа тремя колонками, стоя — одной.
##
## Вторая страница — «Находки» (кнопка в шапке): сетка всех предметов игры и карточка
## выбранного. Что побывало в рюкзаке героя — с иконкой, именем, строкой «что это и зачем»,
## «где взять» и «нужен для» (ItemNotes); остальное — тёмный силуэт, «???» и подсказка, где
## искать. Так у ребёнка есть и справочник, и коллекция: «найдено 24 из 86».
## Открытая панель блокирует ввод в мир так же, как инвентарь (`UI.blocking()`).

## Наименьшая раскладка: ПК, телефон лёжа (ниже — зато крупнее), экран стоя.
const MIN_DESK: Vector2 = Vector2(880, 500)
const MIN_WIDE: Vector2 = Vector2(880, 400)
const MIN_TALL: Vector2 = Vector2(520, 800)
## Шире и выше окно не растягивается — излишек уходит в поля.
const MAX_COLS: Vector2 = Vector2(1200, 760)
const MAX_TALL: Vector2 = Vector2(640, 1400)
## Сколько строк главы помещается в наименьшем окне (длину глав под это держит lore_test).
const CHAPTER_LINES: int = 7
## Заглушка вместо названия непрочитанной главы.
const LOCKED: String = "▒▒▒"
const CREW_ROW: float = 22.0
## Ширина клички с позывным в списке; правее — роль (до 8 букв).
const CREW_NAME_W: float = 174.0
## Высота заголовка блока («ГЛАВЫ», «ЗАПИСКИ»…).
const HEAD: float = 22.0
## Колонки раскладки лёжа: слева главы, справа чертежи, текст — посередине.
const COL_LEFT: float = 250.0
const COL_RIGHT: float = 240.0
const COL_GAP: float = 22.0
## Чертёж в списке: иконка и короткое имя.
const BP_ICON: float = 28.0
const BP_ROW: float = 36.0
const BP_ROW_MIN: float = 30.0
## Записка занимает до двух-трёх строк.
const NOTE_H: float = 38.0

const C_HEAD: Color = Color(0.85, 0.8, 0.6)
const C_GOLD: Color = Color(0.95, 0.9, 0.72)
const C_FRAME: Color = Color(0.75, 0.68, 0.45, 0.8)

## Страницы журнала: дневник Первой семёрки и «Находки» — все предметы, что уже побывали
## в рюкзаке, со строкой «что это и зачем» и «где взять» (ItemNotes).
const PAGE_DIARY: String = "diary"
const PAGE_FINDS: String = "finds"
## Клетка сетки находок: у пальца крупнее.
const FIND_CELL: float = 44.0
const FIND_CELL_TOUCH: float = 54.0
## Иконка в карточке предмета: 16 px × 3.
const FIND_ICON: float = 48.0

## Какая страница открыта. Журнал помнит её до конца игры.
var page: String = PAGE_DIARY
## Выбранный предмет «Находок» (id) или -1 — первый найденный.
var finds_sel: int = -1
## На сколько рядов сетка находок пролистана.
var finds_scroll: int = 0
var _cell: float = FIND_CELL
var _cols: int = 1
var _grid_rows: int = 1

## Выбранная глава (номер 0..8) или -1 — ничего не прочитано.
var selected: int = -1
## Сдвиг списка записок (колесо мыши; палец — над записками и текстом).
var frag_scroll: int = 0
## Сдвиг списка чертежей (колесо и палец над ним), когда все не помещаются.
var bp_scroll: int = 0
## Остаток сенсорной прокрутки до следующей строки, px (#81).
var _drag_acc: float = 0.0
## Кадр физики, на котором окно открыли (UI.open_guard).
var _opened_frame: int = -100000

## Раскладка: прямоугольник окна и блоков (экранные координаты окна).
var _pr: Rect2 = Rect2(Vector2.ZERO, MIN_DESK)
var _tall: bool = false
var _blk: Dictionary = {}
var _row_ch: float = 24.0
var _bp_row: float = BP_ROW
var _bp_cols: int = 1
var _bp_rows: int = 0
var _lay_key: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## Наименьший размер окна для места room (px холста): по нему UI подбирает коэффициент.
static func min_size(room: Vector2, touch: bool) -> Vector2:
	if room.y > room.x * 1.1:
		return MIN_TALL
	return MIN_WIDE if touch else MIN_DESK


## Открыть журнал на последней прочитанной главе.
func open() -> void:
	selected = -1
	if not Tech.read_chapters.is_empty():
		selected = int(Tech.read_chapters[Tech.read_chapters.size() - 1])
	frag_scroll = 0
	bp_scroll = 0
	_opened_frame = Engine.get_physics_frames()
	visible = true
	queue_redraw()


func close() -> void:
	visible = false


## Строка главы в списке: название, если глава прочитана, иначе «▒▒▒».
func chapter_label(i: int) -> String:
	if Tech.is_chapter_read(i):
		return "%d. %s" % [i + 1, Lore.chapter_title(i)]
	return "%d. %s" % [i + 1, LOCKED]


# ---------------------------------------------------------------- РАСКЛАДКА

## Разложить блоки под нынешний экран. Считается заново, когда сменились размер окна,
## способ управления, выбранная глава или число чертежей.
func _layout() -> void:
	var key: Array = [size, scale.x * UI.ui_scale, UI.touch_on, selected, Game.blueprints.size(), page, finds_sel]
	if key == _lay_key:
		return
	_lay_key = key
	var touch: bool = UI.touch_on
	var room: Vector2 = UI.window_room().size
	_tall = room.y > room.x * 1.1
	_pr = UI.window_rect(self, MAX_TALL if _tall else MAX_COLS)
	_pr.size = _pr.size.max(min_size(room, touch))
	var o: Vector2 = _pr.position
	var top: float = o.y + (58.0 if touch else 46.0)
	var bottom: float = o.y + _pr.size.y - 28.0
	if page == PAGE_FINDS:
		_layout_finds(top, bottom)
		return
	_row_ch = 32.0 if touch else 24.0
	var ch_h: float = HEAD + Lore.chapter_count() * _row_ch
	var crew_h: float = HEAD + Lore.crew.size() * CREW_ROW
	_blk = {}
	if _tall:
		# Одной колонкой: главы, текст, записки, чертежи в два столбца, кто есть кто.
		var x: float = o.x + 16.0
		var w: float = _pr.size.x - 32.0
		_bp_cols = 2
		var bp_h: float = HEAD + maxf(1.0, ceilf(Game.blueprints.size() / 2.0)) * BP_ROW
		_blk["chapters"] = Rect2(x, top, w, ch_h)
		var y: float = top + ch_h + 14.0
		var text_h: float = minf(_text_need(w), 46.0 + 14.0 * _line_h())
		_blk["text"] = Rect2(x, y, w, text_h)
		y += text_h + 14.0
		# Записки получают всё, что осталось между текстом и нижними блоками.
		var tail: float = bp_h + 14.0 + crew_h
		var notes_h: float = clampf(bottom - y - tail - 14.0, HEAD + NOTE_H, HEAD + 6.0 * NOTE_H)
		_blk["notes"] = Rect2(x, y, w, notes_h)
		y += notes_h + 14.0
		_blk["bp"] = Rect2(x, y, w, minf(bp_h, maxf(HEAD + BP_ROW, bottom - y - crew_h - 14.0)))
		y += float((_blk["bp"] as Rect2).size.y) + 14.0
		if y + crew_h <= bottom + 1.0:
			_blk["crew"] = Rect2(x, y, w, crew_h)
	else:
		_bp_cols = 1
		var h: float = bottom - top
		# Низкое окно телефона: боковые колонки уже — тексту главы нужно больше строк.
		var roomy: bool = h >= crew_h + 10.0 + ch_h
		var c1: float = COL_LEFT if roomy else COL_LEFT - 22.0
		var c3: float = COL_RIGHT if roomy else COL_RIGHT - 12.0
		var col1: Rect2 = Rect2(o.x + 16.0, top, c1, h)
		var col3: Rect2 = Rect2(o.x + _pr.size.x - 16.0 - c3, top, c3, h)
		var x2: float = col1.end.x + COL_GAP
		var col2: Rect2 = Rect2(x2, top, col3.position.x - COL_GAP - x2, h)
		if roomy:
			# Высоты хватает (ПК): слева кто есть кто и главы, справа — все чертежи.
			_blk["crew"] = Rect2(col1.position, Vector2(c1, crew_h))
			_blk["chapters"] = Rect2(col1.position + Vector2(0, crew_h + 10.0), Vector2(c1, ch_h))
			_blk["bp"] = col3
		else:
			# Главы — вся левая колонка, справа кто есть кто и чертежи.
			_blk["chapters"] = Rect2(col1.position, Vector2(c1, ch_h))
			_blk["crew"] = Rect2(col3.position, Vector2(c3, crew_h))
			_blk["bp"] = Rect2(col3.position + Vector2(0, crew_h + 10.0), Vector2(c3, h - crew_h - 10.0))
		# Текст главы — целиком, сколько ему нужно; записки — всё, что осталось под ним.
		var text_h2: float = minf(_text_need(col2.size.x), h)
		_blk["text"] = Rect2(col2.position, Vector2(col2.size.x, text_h2))
		_blk["notes"] = Rect2(col2.position + Vector2(0, text_h2 + 12.0), Vector2(col2.size.x, maxf(0.0, h - text_h2 - 12.0)))
	# Чертежи: строка пониже, если так помещаются все; иначе список листается.
	var bp: Rect2 = _blk["bp"]
	var n: int = int(ceil(float(Game.blueprints.size()) / float(_bp_cols)))
	_bp_row = BP_ROW
	if n > 0 and HEAD + n * BP_ROW > bp.size.y:
		_bp_row = clampf(floorf((bp.size.y - HEAD) / float(n)), BP_ROW_MIN, BP_ROW)
	_bp_rows = maxi(1, int(floor((bp.size.y - HEAD) / _bp_row)))
	if n > _bp_rows:
		_bp_rows = maxi(1, int(floor((bp.size.y - HEAD - 18.0) / _bp_row)))   # строка «ещё N»
	bp_scroll = clampi(bp_scroll, 0, _bp_max_scroll())


## «Находки»: сетка предметов и карточка выбранного. Лёжа — сетка слева, карточка справа;
## стоя — сетка сверху, карточка под ней. Сетка листается рядами, если все не помещаются.
func _layout_finds(top: float, bottom: float) -> void:
	var o: Vector2 = _pr.position
	var n: int = ItemNotes.collection().size()
	_cell = FIND_CELL_TOUCH if UI.touch_on else FIND_CELL
	_blk = {}
	var x: float = o.x + 16.0
	var w: float = _pr.size.x - 32.0
	var h: float = bottom - top
	if _tall:
		_cols = maxi(1, int(floor(w / _cell)))
		var need: int = int(ceil(float(n) / float(_cols)))
		_grid_rows = clampi(int(floor(h * 0.56 / _cell)), 1, need)
		_blk["grid"] = Rect2(x, top, float(_cols) * _cell, float(_grid_rows) * _cell)
		var cy: float = top + float(_grid_rows) * _cell + 26.0
		_blk["card"] = Rect2(x, cy, w, maxf(0.0, bottom - cy))
	else:
		var grid_w: float = floorf(w * 0.56)
		_cols = maxi(1, int(floor(grid_w / _cell)))
		var need2: int = int(ceil(float(n) / float(_cols)))
		# Под сеткой — строка «ещё N — листай», когда ряды не помещаются.
		_grid_rows = maxi(1, int(floor(h / _cell)))
		if need2 > _grid_rows:
			_grid_rows = maxi(1, int(floor((h - 20.0) / _cell)))
		_grid_rows = mini(_grid_rows, need2)
		_blk["grid"] = Rect2(x, top, float(_cols) * _cell, float(_grid_rows) * _cell)
		var cx: float = x + float(_cols) * _cell + COL_GAP
		_blk["card"] = Rect2(cx, top, o.x + _pr.size.x - 16.0 - cx, h)
	finds_scroll = clampi(finds_scroll, 0, _finds_max_scroll())


## Рюкзак героя, по которому видно, что уже найдено (null — героя нет).
func _finds_inv():
	var p = UI.player
	return p.inv if p != null and is_instance_valid(p) else null


## Побывал ли предмет в рюкзаке.
func find_seen(id: int) -> bool:
	var inv = _finds_inv()
	return inv != null and bool(inv.has_seen(id))


## Сколько предметов найдено.
func finds_count() -> int:
	var n: int = 0
	for id in ItemNotes.collection():
		if find_seen(int(id)):
			n += 1
	return n


## Предмет, который показывает карточка: выбранный, иначе первый найденный, иначе первый.
func find_shown() -> int:
	var all: Array = ItemNotes.collection()
	if all.has(finds_sel):
		return finds_sel
	for id in all:
		if find_seen(int(id)):
			return int(id)
	return int(all[0]) if not all.is_empty() else -1


func _finds_max_scroll() -> int:
	var need: int = int(ceil(float(ItemNotes.collection().size()) / float(maxi(1, _cols))))
	return maxi(0, need - _grid_rows)


## Клетка сетки для предмета с номером k в списке находок; пролистана за край — пустая.
func find_rect(k: int) -> Rect2:
	var g: Rect2 = _block("grid")
	var row: int = int(k / _cols) - finds_scroll
	if row < 0 or row >= _grid_rows:
		return Rect2()
	return Rect2(g.position + Vector2(float(k % _cols) * _cell, float(row) * _cell), Vector2(_cell - 4.0, _cell - 4.0))


## Открыть «Находки» на предмете id (−1 — как были) или вернуться в дневник.
func show_page(p_page: String, id: int = -1) -> void:
	page = p_page if p_page == PAGE_FINDS else PAGE_DIARY
	if page == PAGE_FINDS and id >= 0:
		finds_sel = id
		var k: int = ItemNotes.collection().find(id)
		_layout()
		if k >= 0:
			var row: int = int(k / _cols)
			if row < finds_scroll:
				finds_scroll = row
			elif row >= finds_scroll + _grid_rows:
				finds_scroll = row - _grid_rows + 1
			finds_scroll = clampi(finds_scroll, 0, _finds_max_scroll())
	queue_redraw()


func _line_h() -> float:
	return ThemeDB.fallback_font.get_height(UI.FONT["small"])


## Высота блока текста для выбранной главы при ширине w: заголовок, подпись и строки.
func _text_need(w: float) -> float:
	var lines: int = CHAPTER_LINES
	if selected >= 0:
		var hgt: float = ThemeDB.fallback_font.get_multiline_string_size(Lore.chapter(selected),
				HORIZONTAL_ALIGNMENT_LEFT, w, UI.FONT["small"]).y
		lines = maxi(3, int(ceil(hgt / _line_h() - 0.05)))
	return 46.0 + float(lines) * _line_h() + 6.0


func _panel_pos() -> Vector2:
	_layout()
	return _pr.position


func _panel_size() -> Vector2:
	_layout()
	return _pr.size


func _block(name: String) -> Rect2:
	_layout()
	return _blk.get(name, Rect2())


func _chapter_rect(i: int) -> Rect2:
	var r: Rect2 = _block("chapters")
	return Rect2(r.position + Vector2(0, HEAD + i * _row_ch), Vector2(r.size.x, _row_ch - 2.0))


func _bp_max_scroll() -> int:
	var n: int = int(ceil(float(Game.blueprints.size()) / float(_bp_cols)))
	return maxi(0, n - _bp_rows)


## Прямоугольник чертежа i (для кадра и клика-подсказки); прокручен за край — пустой.
func blueprint_rect(i: int) -> Rect2:
	var r: Rect2 = _block("bp")
	var row: int = int(i / _bp_cols) - bp_scroll
	if row < 0 or row >= _bp_rows:
		return Rect2()
	var cw: float = floorf((r.size.x - (_bp_cols - 1) * 8.0) / float(_bp_cols))
	return Rect2(r.position + Vector2((i % _bp_cols) * (cw + 8.0), HEAD + row * _bp_row), Vector2(cw, _bp_row - 4.0))


## «✕» — закрыть (на телефоне J и Esc под рукой нет). У пальца кнопки крупнее.
func _close_rect() -> Rect2:
	var s: Vector2 = Vector2(48.0, 44.0) if UI.touch_on else Vector2(30.0, 30.0)
	return Rect2(_panel_pos() + Vector2(_panel_size().x - 12.0 - s.x, 7.0), s)


## Вкладка «Тетрадь схем» (N; на телефоне — отсюда): готовые схемы на лучах.
func _schemes_rect() -> Rect2:
	var s: Vector2 = Vector2(176.0, 44.0) if UI.touch_on else Vector2(152.0, 30.0)
	return Rect2(Vector2(_close_rect().position.x - 8.0 - s.x, _close_rect().position.y), s)


## Кнопка страницы: в дневнике — «Находки», в находках — «‹ Дневник».
func _page_rect() -> Rect2:
	var s: Vector2 = Vector2(128.0, 44.0) if UI.touch_on else Vector2(112.0, 30.0)
	return Rect2(Vector2(_schemes_rect().position.x - 8.0 - s.x, _close_rect().position.y), s)


# ---------------------------------------------------------------- ВВОД

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll_at(mb.position, -1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_at(mb.position, 1)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.device == InputEvent.DEVICE_ID_EMULATION and UI.open_guard(_opened_frame):
				return
			_click(mb.position)
	elif event is InputEventMouseMotion:
		queue_redraw()
	elif event is InputEventScreenDrag:
		# Палец листает, как колесо: 24 px — одна строка (#81).
		var drag: InputEventScreenDrag = event
		_drag_acc += drag.relative.y
		while absf(_drag_acc) >= 24.0:
			var step: int = -1 if _drag_acc > 0.0 else 1
			_drag_acc -= 24.0 * float(-step)
			_scroll_at(drag.position, step)


## Прокрутка: над чертежами — их список, в остальном окне — записки. В «Находках» — сетка.
func _scroll_at(pos: Vector2, step: int) -> void:
	if page == PAGE_FINDS:
		_layout()
		finds_scroll = clampi(finds_scroll + step, 0, _finds_max_scroll())
		queue_redraw()
		return
	if _block("bp").has_point(pos) and _bp_max_scroll() > 0:
		bp_scroll = clampi(bp_scroll + step, 0, _bp_max_scroll())
	else:
		frag_scroll = clampi(frag_scroll + step, 0, maxi(0, Tech.fragments.size() - 1))
	queue_redraw()


func _click(pos: Vector2) -> void:
	if _close_rect().has_point(pos):
		close()
		return
	if _schemes_rect().has_point(pos):
		UI.toggle_schemes()
		return
	if _page_rect().has_point(pos):
		show_page(PAGE_DIARY if page == PAGE_FINDS else PAGE_FINDS)
		return
	if page == PAGE_FINDS:
		var all: Array = ItemNotes.collection()
		for k in all.size():
			if find_rect(k).has_point(pos):
				finds_sel = int(all[k])
				queue_redraw()
				return
		return
	for i in Lore.chapter_count():
		if _chapter_rect(i).has_point(pos) and Tech.is_chapter_read(i):
			selected = i
			queue_redraw()
			return


# ---------------------------------------------------------------- РИСУНОК

func _draw() -> void:
	_layout()
	var o: Vector2 = _pr.position
	var font: Font = ThemeDB.fallback_font
	# Окно на весь экран: мир за ним гаснет, чтобы узкие поля по краям не отвлекали.
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, Color(0.06, 0.07, 0.09, 1.0))
	draw_rect(_pr, C_FRAME, false, 2.0)
	var sr: Rect2 = _schemes_rect()
	var pg: Rect2 = _page_rect()
	var finds: bool = page == PAGE_FINDS
	var title: String = "НАХОДКИ" if finds else "ДНЕВНИК %s" % Lore.CREW_NAME_GEN.to_upper()
	var title_y: float = o.y + (34.0 if UI.touch_on else 28.0)
	var title_room: float = pg.position.x - o.x - 28.0
	if font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"]).x > title_room:
		title = "ДНЕВНИК"   # узкое окно: полное название обрезалось бы о кнопку
	draw_string(font, Vector2(o.x + 16, title_y), title, HORIZONTAL_ALIGNMENT_LEFT, title_room, UI.FONT["body"], C_GOLD)
	var title_w: float = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["body"]).x
	var stats: String = "глав %d/%d · записок %d" % [Tech.read_chapters.size(), Lore.chapter_count(), Tech.fragments.size()]
	if finds:
		stats = "найдено %d из %d" % [finds_count(), ItemNotes.collection().size()]
	var stats_room: float = pg.position.x - 12.0 - (o.x + 16.0 + title_w + 16.0)
	if font.get_string_size(stats, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x <= stats_room:
		draw_string(font, Vector2(o.x + 16.0 + title_w + 16.0, title_y), stats, HORIZONTAL_ALIGNMENT_RIGHT, stats_room,
				UI.FONT["small"], Color(0.65, 0.65, 0.58))
	draw_rect(sr, Color(0.12, 0.12, 0.10))
	draw_rect(sr, C_FRAME, false, 1.0)
	draw_string(font, sr.position + Vector2(0, floorf(sr.size.y * 0.5) + 6.0), "Тетрадь схем ›", HORIZONTAL_ALIGNMENT_CENTER,
			sr.size.x, UI.FONT["small"], C_GOLD)
	draw_rect(pg, Color(0.12, 0.12, 0.10))
	draw_rect(pg, C_FRAME, false, 1.0)
	draw_string(font, pg.position + Vector2(0, floorf(pg.size.y * 0.5) + 6.0), "‹ Дневник" if finds else "Находки",
			HORIZONTAL_ALIGNMENT_CENTER, pg.size.x, UI.FONT["small"], C_GOLD)
	var cr: Rect2 = _close_rect()
	draw_rect(cr, Color(0.12, 0.12, 0.10))
	draw_rect(cr, C_FRAME, false, 1.0)
	var cc: Vector2 = cr.get_center()
	draw_line(cc - Vector2(7, 7), cc + Vector2(7, 7), C_GOLD, 2.0)
	draw_line(cc + Vector2(7, -7), cc + Vector2(-7, 7), C_GOLD, 2.0)
	if finds:
		_draw_finds(font)
		draw_string(font, o + Vector2(16, _pr.size.y - 10),
				"Тап по предмету — что это и где взять   палец — листать" if UI.touch_on
				else "ЛКМ по предмету — что это и где взять   колесо — листать   J/ESC — закрыть",
				HORIZONTAL_ALIGNMENT_LEFT, _pr.size.x - 32.0, UI.FONT["small"], Color(0.7, 0.72, 0.78, 0.9))
		return
	_draw_crew(font)
	_draw_chapters(font)
	_draw_text(font)
	_draw_blueprints(font)
	_draw_fragments(font)
	draw_string(font, o + Vector2(16, _pr.size.y - 10),
			"Тап по главе — читать   палец — листать записки   × — закрыть" if UI.touch_on
			else "ЛКМ по главе — читать   колесо — листать записки   J/ESC — закрыть",
			HORIZONTAL_ALIGNMENT_LEFT, _pr.size.x - 32.0, UI.FONT["small"], Color(0.7, 0.72, 0.78, 0.9))


# ---------------------------------------------------------------- НАХОДКИ

## Строки карточки выбранного предмета: [текст, цвет, заголовок ли]. Найденный — имя, что
## это и зачем, где взять, для чего нужен. Ненайденный — «???» и только подсказка, где
## искать: название и назначение игрок узнаёт сам.
func find_lines(id: int) -> Array:
	var out: Array = []
	if id < 0:
		return out
	var seen: bool = find_seen(id)
	out.append([DB.item_name(id) if seen else "???", C_GOLD, true])
	if seen:
		out.append([ItemNotes.about(id), Color(0.92, 0.93, 0.95), false])
	else:
		out.append(["Ещё не найдено. Подсказка — ниже.", Color(0.62, 0.65, 0.72), false])
	var where: Array = ItemNotes.where_lines(id, UI.player)
	if not where.is_empty():
		out.append(["ГДЕ ВЗЯТЬ", C_HEAD, true])
		for line in where:
			out.append([String(line), Color(0.8, 0.84, 0.9), false])
	var uses: String = ItemNotes.used_for(id) if seen else ""
	if uses != "":
		out.append(["НУЖЕН ДЛЯ", C_HEAD, true])
		out.append([uses.substr(0, 1).to_upper() + uses.substr(1), Color(0.8, 0.84, 0.9), false])
	return out


func _draw_finds(font: Font) -> void:
	var all: Array = ItemNotes.collection()
	var shown: int = find_shown()
	var mp: Vector2 = get_local_mouse_position()
	for k in all.size():
		var r: Rect2 = find_rect(k)
		if not r.has_area():
			continue
		var id: int = int(all[k])
		var seen: bool = find_seen(id)
		draw_rect(r, Color(0.13, 0.14, 0.12, 0.95) if seen else Color(0.09, 0.09, 0.1, 0.95))
		if id == shown:
			draw_rect(r, C_GOLD, false, 2.0)
		elif r.has_point(mp):
			draw_rect(r, Color(0.75, 0.68, 0.45, 0.7), false, 1.0)
		else:
			draw_rect(r, Color(0.75, 0.68, 0.45, 0.28 if seen else 0.12), false, 1.0)
		var tex: ImageTexture = DB.item_texture(id)
		if tex != null:
			# Иконка — целым множителем от 16 px: пиксели не «плывут».
			var side: float = 16.0 * maxf(1.0, floorf((r.size.x - 8.0) / 16.0))
			var ir: Rect2 = Rect2(r.position + ((r.size - Vector2(side, side)) * 0.5).floor(), Vector2(side, side))
			# Ненайденное — тёмным силуэтом: видно, что тут что-то есть, а что — узнаешь сам.
			draw_texture_rect(tex, ir, false, Color(1, 1, 1, 1) if seen else Color(0.0, 0.0, 0.0, 0.55))
	var g: Rect2 = _blk["grid"]
	if _finds_max_scroll() > 0:
		var left: int = all.size() - (finds_scroll + _grid_rows) * _cols
		var note: String = "▼ ещё %d — листай" % left if left > 0 else "▲ листай вверх"
		draw_string(font, Vector2(g.position.x, g.end.y + 14.0), note, HORIZONTAL_ALIGNMENT_LEFT, g.size.x,
				UI.FONT["small"], Color(0.6, 0.62, 0.68))
	if _tall:
		# Экран стоя: в шапке счёту места нет — он под сеткой, справа.
		draw_string(font, Vector2(g.position.x, g.end.y + 14.0), "найдено %d из %d" % [finds_count(), all.size()],
				HORIZONTAL_ALIGNMENT_RIGHT, _pr.size.x - 32.0, UI.FONT["small"], Color(0.65, 0.65, 0.58))
	# Карточка: крупная иконка и строки.
	var c: Rect2 = _blk["card"]
	if c.size.y < 40.0 or shown < 0:
		return
	var seen_now: bool = find_seen(shown)
	var tex2: ImageTexture = DB.item_texture(shown)
	draw_rect(Rect2(c.position, Vector2(FIND_ICON + 8.0, FIND_ICON + 8.0)), Color(0.13, 0.14, 0.12, 0.95))
	draw_rect(Rect2(c.position, Vector2(FIND_ICON + 8.0, FIND_ICON + 8.0)), C_FRAME, false, 1.0)
	if tex2 != null:
		draw_texture_rect(tex2, Rect2(c.position + Vector2(4.0, 4.0), Vector2(FIND_ICON, FIND_ICON)), false,
				Color(1, 1, 1, 1) if seen_now else Color(0.0, 0.0, 0.0, 0.55))
	var lh: float = _line_h()
	var lines: Array = find_lines(shown)
	# Имя — справа от иконки, остальное — под ней во всю ширину карточки.
	var name_x: float = c.position.x + FIND_ICON + 20.0
	draw_string(font, Vector2(name_x, c.position.y + 22.0), String(lines[0][0]), HORIZONTAL_ALIGNMENT_LEFT,
			c.end.x - name_x, UI.FONT["body"], lines[0][1])
	var place: String = _find_place(shown) if seen_now else ""
	if place != "":
		draw_string(font, Vector2(name_x, c.position.y + 22.0 + lh), place, HORIZONTAL_ALIGNMENT_LEFT,
				c.end.x - name_x, UI.FONT["small"], Color(0.6, 0.62, 0.68))
	for row in find_card(shown)["rows"]:
		if bool(row["head"]):
			draw_string(font, Vector2(c.position.x, float(row["y"])), String(row["text"]), HORIZONTAL_ALIGNMENT_LEFT,
					c.size.x, UI.FONT["small"], row["color"])
		else:
			draw_multiline_string(font, Vector2(c.position.x, float(row["y"])), String(row["text"]),
					HORIZONTAL_ALIGNMENT_LEFT, c.size.x, UI.FONT["small"], int(row["rows"]), row["color"])


## Раскладка карточки предмета: строки под иконкой — {y, text, rows, color, head} — и флаг
## «всё влезло» (строка, что не помещается целиком, не рисуется: обрывок хуже пропуска).
func find_card(id: int) -> Dictionary:
	_layout()
	var c: Rect2 = _blk.get("card", Rect2())
	var font: Font = ThemeDB.fallback_font
	var lh: float = _line_h()
	var lines: Array = find_lines(id)
	var rows: Array = []
	var fits: bool = true
	var y: float = c.position.y + FIND_ICON + 8.0 + 12.0 + lh
	for i in range(1, lines.size()):
		var text: String = String(lines[i][0])
		var head: bool = bool(lines[i][2])
		var n: int = 1
		if head:
			y += 6.0
		else:
			var hgt: float = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, c.size.x, UI.FONT["small"]).y
			n = maxi(1, int(ceil(hgt / lh - 0.05)))
		if y - lh + float(n) * lh > c.end.y + 2.0:
			fits = false
			break
		rows.append({"y": y, "text": text, "rows": n, "color": lines[i][1], "head": head})
		y += float(n) * lh + (0.0 if head else 2.0)
	return {"rows": rows, "fits": fits}


## Как предмет ставится — одной строкой под именем ("" — носят в лапе).
func _find_place(id: int) -> String:
	var place: String = DB.item_place(id)
	if place.begins_with("tile:"):
		return "ставится блоком"
	if place.begins_with("machine:"):
		return "ставится постройкой"
	if place.begins_with("sheath:"):
		return "ставится фоном за блоками"
	if DB.item_food(id) > 0.0:
		return "еда"
	return ""


func _head(font: Font, r: Rect2, text: String) -> void:
	draw_string(font, r.position + Vector2(0, 14), text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"], C_HEAD)


func _draw_crew(font: Font) -> void:
	if not _blk.has("crew"):
		return   # экран стоя: список не поместился под остальным
	var r: Rect2 = _blk["crew"]
	_head(font, r, "КТО ЕСТЬ КТО")
	var y: float = r.position.y + HEAD
	for c in Lore.crew:
		# Слева кличка и позывной, справа роль: в колонку влезают без наезда (полное имя с
		# фамилией и роль с позывным не влезали). Фамилия — в подписи главы.
		draw_string(font, Vector2(r.position.x, y + 15), "%s «%s»" % [String(c["name"]), String(c["callsign"])],
				HORIZONTAL_ALIGNMENT_LEFT, CREW_NAME_W, UI.FONT["small"], Color(0.9, 0.92, 0.95))
		draw_string(font, Vector2(r.position.x, y + 15), String(c["role"]),
				HORIZONTAL_ALIGNMENT_RIGHT, minf(r.size.x, 260.0), UI.FONT["small"], Color(0.6, 0.63, 0.7))
		y += CREW_ROW


func _draw_chapters(font: Font) -> void:
	_head(font, _blk["chapters"], "ГЛАВЫ")
	var mp: Vector2 = get_local_mouse_position()
	for i in Lore.chapter_count():
		var r: Rect2 = _chapter_rect(i)
		var read: bool = Tech.is_chapter_read(i)
		if i == selected:
			draw_rect(r, Color(0.22, 0.2, 0.12, 0.9))
		elif read and r.has_point(mp):
			draw_rect(r, Color(0.14, 0.14, 0.11, 0.9))
		var col: Color = Color(0.92, 0.88, 0.7) if read else Color(0.4, 0.4, 0.42)
		draw_string(font, r.position + Vector2(6, floorf(r.size.y * 0.5) + 5.0), chapter_label(i), HORIZONTAL_ALIGNMENT_LEFT,
				r.size.x - 8, UI.FONT["small"], col)


func _draw_text(font: Font) -> void:
	var r: Rect2 = _blk["text"]
	var x: float = r.position.x
	var y: float = r.position.y
	if selected < 0:
		draw_string(font, Vector2(x, y + 14), "СТРАНИЦ ПОКА НЕТ", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"], C_HEAD)
		draw_multiline_string(font, Vector2(x, y + 38),
				"Семеро котиков первыми пришли на этот луг и оставили тебе дневник. Его главы хранят терминалы: два у лагеря и семь в старых мастерских под землёй. Держи E у терминала — прочитаешь главу.",
				HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"], 5, Color(0.62, 0.65, 0.72))
		return
	draw_string(font, Vector2(x, y + 16), "Глава %d. %s" % [selected + 1, Lore.chapter_title(selected)],
			HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["body"], C_GOLD)
	var author: Dictionary = Lore.chapter_author(selected)
	var meta: String = Lore.chapter_place(selected)
	if not author.is_empty():
		meta = "%s, %s · %s" % [String(author["full"]), String(author["role"]), meta]
	draw_string(font, Vector2(x, y + 34), meta, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"], Color(0.6, 0.62, 0.68))
	# Строк — сколько помещается в блок: он посчитан под эту главу и эту ширину.
	var lines: int = maxi(1, int(floor((r.size.y - 46.0) / _line_h() + 0.05)))
	draw_multiline_string(font, Vector2(x, y + 58), Lore.chapter(selected), HORIZONTAL_ALIGNMENT_LEFT,
			r.size.x, UI.FONT["small"], lines, Color(0.85, 0.87, 0.9))


## Подпись чертежа: короткое имя предмета, без «чертёж» и без «…».
func blueprint_caption(i: int) -> String:
	if i < 0 or i >= Game.blueprints.size():
		return ""
	return Game.blueprint_label(Game.blueprints[i])


func _draw_blueprints(font: Font) -> void:
	var b: Rect2 = _blk["bp"]
	_head(font, b, "ЧЕРТЕЖИ")
	if Game.blueprints.is_empty():
		draw_multiline_string(font, b.position + Vector2(0, HEAD + 14), "Читай терминалы (держи E) — они дают чертежи.",
				HORIZONTAL_ALIGNMENT_LEFT, b.size.x, UI.FONT["small"], 3, Color(0.5, 0.52, 0.56))
		return
	var icon: float = minf(BP_ICON, _bp_row - 8.0)
	for i in Game.blueprints.size():
		var r: Rect2 = blueprint_rect(i)
		if not r.has_area():
			continue
		draw_rect(r, Color(0.12, 0.13, 0.1, 0.9))
		draw_rect(r, Color(0.75, 0.68, 0.45, 0.55), false, 1.0)
		var id: int = int(IDs.I.get(Game.blueprints[i], -1))
		var tex: ImageTexture = DB.item_texture(id) if id >= 0 else null
		if tex:
			draw_texture_rect(tex, Rect2(r.position + Vector2(4, floorf((r.size.y - icon) * 0.5)), Vector2(icon, icon)), false)
		# Имя — основным кеглем, если влезает в строку; длинное — мелким, но целиком.
		var cap: String = blueprint_caption(i)
		var room: float = r.size.x - icon - 16.0
		var fs: int = UI.FONT["body"]
		if font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			fs = UI.FONT["small"]
		draw_string(font, r.position + Vector2(icon + 12, floorf(r.size.y * 0.5) + float(fs) * 0.36), cap,
				HORIZONTAL_ALIGNMENT_LEFT, room, fs, Color(0.95, 0.93, 0.82))
	var hidden: int = Game.blueprints.size() - (bp_scroll + _bp_rows) * _bp_cols
	if _bp_max_scroll() > 0:
		var note: String = "▼ ещё %d — листай" % hidden if hidden > 0 else "▲ листай вверх"
		draw_string(font, Vector2(b.position.x, b.position.y + HEAD + _bp_rows * _bp_row + 12.0), note,
				HORIZONTAL_ALIGNMENT_LEFT, b.size.x, UI.FONT["small"], Color(0.6, 0.62, 0.68))


func _draw_fragments(font: Font) -> void:
	var r: Rect2 = _blk["notes"]
	if r.size.y < HEAD + _line_h():
		return   # глава заняла всю колонку: записки — под следующей, покороче
	var x: float = r.position.x
	draw_line(Vector2(x, r.position.y - 6.0), Vector2(r.end.x, r.position.y - 6.0), Color(1, 1, 1, 0.1), 1.0)
	_head(font, r, "ЗАПИСКИ")
	if Tech.fragments.is_empty():
		draw_multiline_string(font, Vector2(x, r.position.y + HEAD + 14), "Записок пока нет: они лежат в шкатулках теней.",
				HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"], 2, Color(0.5, 0.52, 0.56))
		return
	# Свежие — сверху; колесо и палец листают вглубь. Записка занимает столько строк,
	# сколько ей нужно при этой ширине (не больше трёх); рисуем только те, что целиком.
	var y: float = r.position.y + HEAD + 14.0
	var i: int = Tech.fragments.size() - 1 - frag_scroll
	var lh: float = _line_h()
	while i >= 0:
		var text: String = "— " + String(Tech.fragments[i])
		var hgt: float = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"]).y
		var lines: int = clampi(int(ceil(hgt / lh - 0.05)), 1, 3)
		if y - 14.0 + lines * lh > r.end.y + 2.0:
			break
		draw_multiline_string(font, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, UI.FONT["small"], lines,
				Color(0.75, 0.77, 0.8))
		y += lines * lh + 4.0
		i -= 1
