class_name ScreenPanel
extends Control
## Окно экрана (E у экрана; docs/logic.md, «Экран»): сверху — всё табло крупно, ниже — чем писать.
##   * «Буквы»: набирай на клавиатуре или тапай по знакам. Палитра — она же таблица световой
##     печати: цвет слева — первая вспышка, цвет сверху — вторая;
##   * «Точки»: выбранное место крупно, 8×8 точек — рисуй мышью или пальцем. Рисовать можно и
##     прямо на табло сверху;
##   * семь цветов, «Всё этим цветом», «Стереть всё».
## Кнопки — команды LightScreen.command (хозяин мира сразу, клиент — InvOp.NEURON). Буквы с
## клавиатуры окно берёт себе (UI._input, UI.typing), поэтому закрывают его Esc и ×, а не E.

const MIN_DESK: Vector2 = Vector2(760, 500)
const MIN_WIDE: Vector2 = Vector2(780, 440)
const MIN_TALL: Vector2 = Vector2(520, 860)
const MAX_COLS: Vector2 = Vector2(980, 600)
const MAX_TALL: Vector2 = Vector2(640, 980)
const C_BG: Color = Color(0.07, 0.08, 0.11)
const C_EDGE: Color = Color(0.45, 0.72, 0.62, 0.9)
const C_TEXT: Color = Color(0.96, 0.93, 0.85)
const C_DIM: Color = Color(0.62, 0.64, 0.7)
const C_BTN: Color = Color(0.18, 0.18, 0.22)
const C_ON: Color = Color(0.2, 0.42, 0.36)
const C_SCREEN: Color = MachineBase.C_SCREEN
const TITLE_H: float = 52.0
const ROW_H: float = 42.0
const GAP: float = 6.0
const NONE: int = -1

var player = null
## Экран, у которого открыли окно, и выбранное место табло.
var screen: LightScreen = null
var place: int = 0
var pen: int = Beams.W
var drawing: bool = false
var note: String = ""
var _note_t: float = 0.0
## Что делает протяжка по точкам: зажигает (1), гасит (0) или её нет.
var _stroke: int = NONE
var _last_dot: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func open(p, s: LightScreen) -> void:
	player = p
	screen = s
	note = ""
	_stroke = NONE
	visible = true
	_lay_key = []
	select(s.place())
	pen = s.color


func close() -> void:
	visible = false
	screen = null


func _process(delta: float) -> void:
	if not visible:
		return
	if _note_t > 0.0:
		_note_t -= delta
		if _note_t <= 0.0:
			note = ""
	if not _alive() or player == null or not is_instance_valid(player) \
			or screen.global_position.distance_to(player.global_position) > 90.0:
		close()
		return
	queue_redraw()


func _alive() -> bool:
	return screen != null and is_instance_valid(screen) and not screen.is_queued_for_deletion()


## Экран на выбранном месте.
func current() -> LightScreen:
	var g: Array = screen.group()
	place = clampi(place, 0, g.size() - 1)
	return g[place]


## Выбрать место: сюда встанет следующий знак — и с клавиатуры, и светом.
func select(i: int) -> void:
	place = clampi(i, 0, screen.group().size() - 1)
	current().command(player, LightScreen.ACT_CURSOR, 0)
	queue_redraw()


# ------------------------------------------------------------------ РАСКЛАДКА
static func min_size(room: Vector2, touch: bool) -> Vector2:
	if room.y > room.x * 1.1:
		return MIN_TALL
	return MIN_WIDE if touch else MIN_DESK


var _pr: Rect2 = Rect2(Vector2.ZERO, MIN_DESK)
## Табло, кнопки и поле (палитра или точки).
var _view: Rect2 = Rect2()
var _tools: Rect2 = Rect2()
var _pad: Rect2 = Rect2()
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
	var a: Vector2 = _pr.position + Vector2(14.0, TITLE_H)
	# Подсказка внизу: стоя — в две строки.
	var b: Vector2 = _pr.end - Vector2(14.0, 58.0 if tall else 34.0)
	var tools_h: float = 4.0 * ROW_H + 3.0 * GAP
	if tall:
		_view = Rect2(a, Vector2(b.x - a.x, 150.0))
		_tools = Rect2(a.x, _view.end.y + 10.0, b.x - a.x, tools_h)
		var side: float = floorf(minf(b.x - a.x, b.y - _tools.end.y - 10.0))
		_pad = Rect2(a.x + floorf((b.x - a.x - side) * 0.5), _tools.end.y + 10.0, side, side)
	else:
		var side: float = floorf(minf(b.y - a.y, (b.x - a.x) * 0.52))
		_pad = Rect2(b.x - side, a.y, side, side)
		var w: float = _pad.position.x - a.x - 14.0
		_tools = Rect2(a.x, b.y - tools_h, w, tools_h)
		_view = Rect2(a.x, a.y, w, _tools.position.y - a.y - 10.0)


func _panel_pos() -> Vector2:
	_layout()
	return _pr.position


func _panel_size() -> Vector2:
	_layout()
	return _pr.size


## Кнопки окна: имя → прямоугольник (сценарии и съёмка жмут их по имени). «k<номер>» — знак
## палитры.
func buttons() -> Dictionary:
	_layout()
	var x: float = _tools.position.x
	var y: float = _tools.position.y
	var w: float = _tools.size.x
	var half: float = floorf((w - GAP) * 0.5)
	var step: float = ROW_H + GAP
	var out: Dictionary = {
		"close": Rect2(Vector2(_pr.end.x - 60.0, _pr.position.y + 5.0), Vector2(48.0, 42.0)),
		"letters": Rect2(x, y, half, ROW_H),
		"dots": Rect2(x + half + GAP, y, half, ROW_H),
	}
	var cw: float = floorf((w - 6.0 * GAP) / 7.0)
	for i in 7:
		out["c%d" % (i + 1)] = Rect2(x + float(i) * (cw + GAP), y + step, cw, ROW_H)
	out["all"] = Rect2(x, y + 2.0 * step, half, ROW_H)
	out["clear"] = Rect2(x + half + GAP, y + 2.0 * step, half, ROW_H)
	out["abc"] = Rect2(x, y + 3.0 * step, half, ROW_H)
	out["back"] = Rect2(x + half + GAP, y + 3.0 * step, half, ROW_H)
	if not drawing:
		var c: float = _key_size()
		for i in 49:
			out["k%d" % i] = Rect2(_pad.position + Vector2(i % 7 + 1, i / 7 + 1) * c, Vector2(c, c)).grow(-2.0)
	return out


## Клетка палитры: 7×7 знаков, слева и сверху — кружки вспышек.
func _key_size() -> float:
	return floorf(_pad.size.x / 8.0)


## Большие точки выбранного места.
func _dot_size() -> float:
	return floorf(_pad.size.x / float(LightScreen.SIZE))


## Табло на окне: угол первой клетки, сторона клетки и клетка мира этого угла. Не влезло —
## показываем кусок вокруг выбранного места.
func _board() -> Dictionary:
	_layout()
	var lo: Vector2i = screen.cell
	var hi: Vector2i = screen.cell
	for s in screen.group():
		lo = Vector2i(mini(lo.x, s.cell.x), mini(lo.y, s.cell.y))
		hi = Vector2i(maxi(hi.x, s.cell.x), maxi(hi.y, s.cell.y))
	var n: Vector2 = Vector2(hi - lo) + Vector2.ONE
	var c: float = clampf(floorf(minf(_view.size.x / n.x, _view.size.y / n.y) / 8.0) * 8.0, 16.0, 96.0)
	var org: Vector2 = _view.position + (_view.size - n * c) * 0.5
	var me: Vector2 = (Vector2(current().cell - lo) + Vector2(0.5, 0.5)) * c
	for axis in 2:
		if n[axis] * c > _view.size[axis]:
			org[axis] = _view.position[axis] + clampf(_view.size[axis] * 0.5 - me[axis], _view.size[axis] - n[axis] * c, 0.0)
	return {"org": org.floor(), "c": c, "lo": lo}


## Прямоугольник места i на табло окна.
func cell_rect(i: int) -> Rect2:
	var b: Dictionary = _board()
	var s: LightScreen = screen.group()[i]
	return Rect2(b["org"] + Vector2(s.cell - b["lo"]) * float(b["c"]), Vector2.ONE * float(b["c"]))


## Место и точка под pos: [место, номер точки]; [] — мимо. С поля «Точки» и прямо с табло.
func dot_at(pos: Vector2) -> Array:
	_layout()
	if drawing and _pad.has_point(pos):
		var d: Vector2i = Vector2i((pos - _pad.position) / _dot_size())
		return [place, d.y * 8 + d.x] if d.x < 8 and d.y < 8 else []
	if not _view.has_point(pos):
		return []
	for i in screen.group().size():
		var r: Rect2 = cell_rect(i)
		if r.has_point(pos):
			var d: Vector2i = Vector2i((pos - r.position) / r.size.x * 8.0)
			return [i, clampi(d.y, 0, 7) * 8 + clampi(d.x, 0, 7)]
	return []


# ------------------------------------------------------------------ НАЖАТИЯ
func _gui_input(event: InputEvent) -> void:
	var pos: Vector2 = UI.press_pos(event)
	if pos != Vector2.INF:
		click(pos)
		accept_event()
	elif _stroke != NONE and ((event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT != 0) \
			or event is InputEventScreenDrag):
		drag(event.position)
		accept_event()
	elif (event is InputEventMouseButton or event is InputEventScreenTouch) and not event.pressed:
		_stroke = NONE


## Клик или тап по окну (сценарии зовут напрямую).
func click(pos: Vector2) -> void:
	_stroke = NONE
	if not _alive():
		return
	var bs: Dictionary = buttons()
	for name in bs:
		if (bs[name] as Rect2).has_point(pos):
			press(String(name))
			return
	var d: Array = dot_at(pos)
	if d.is_empty():
		return
	if not drawing:
		select(int(d[0]))
		return
	if int(d[0]) != place:
		select(int(d[0]))
	_stroke = 0 if current().has_dot(int(d[1])) else 1
	_last_dot = []
	_put_dot(d)


## Протяжка по точкам: зажигает или гасит то же, что первая точка.
func drag(pos: Vector2) -> void:
	if not _alive() or _stroke == NONE:
		return
	var d: Array = dot_at(pos)
	if not d.is_empty() and d != _last_dot:
		_put_dot(d)


func _put_dot(d: Array) -> void:
	_last_dot = d
	var s: LightScreen = screen.group()[int(d[0])]
	if s.has_dot(int(d[1])) == (_stroke == 1):
		return
	_paint(s)
	s.command(player, LightScreen.ACT_DOT, int(d[1]) | (64 if _stroke == 1 else 0), _say)
	queue_redraw()


func _paint(s: LightScreen) -> void:
	if s.color != pen:
		s.command(player, LightScreen.ACT_COLOR, pen, _say)


## Знак номер i (LightScreen.CHARS) — на выбранное место, выбор едет дальше.
func put(i: int) -> void:
	if i < 0 or not _alive():
		return
	var s: LightScreen = current()
	_paint(s)
	s.command(player, LightScreen.ACT_CHAR, i, _say)
	if place < screen.group().size() - 1:
		place += 1
	Sfx.play("pickup", -16.0, 1.2)
	queue_redraw()


## Кнопка по имени (buttons).
func press(name: String) -> void:
	if name == "close":
		close()
		return
	if not _alive():
		return
	match name:
		"letters", "dots":
			drawing = name == "dots"
		"all":
			current().command(player, LightScreen.ACT_COLOR, pen | 8, _say)
		"clear":
			screen.command(player, LightScreen.ACT_CLEAR, 1, _say)
			place = 0
		"abc":
			screen.command(player, LightScreen.ACT_ABC, 1 - screen.abc, _say)
		"back":
			erase()
		_:
			if name.begins_with("c"):
				pen = int(name.substr(1))
				_paint(current())
			elif name.begins_with("k"):
				put(LightScreen.CHARS.find(LightScreen.TABLES[screen.abc][int(name.substr(1))]))
				return
	Sfx.play("pickup", -14.0, 1.1)
	queue_redraw()


## Стереть: место пустое — предыдущее, как Backspace; рисуют точками — это место.
func erase() -> void:
	if not drawing and place > 0 and LightScreen.letter(current().dots).strip_edges() == "":
		place -= 1
	var s: LightScreen = current()
	s.command(player, LightScreen.ACT_CLEAR, 0, _say)
	s.command(player, LightScreen.ACT_CURSOR, 0)


## Клавиша при открытом окне: true — окно её взяло. Esc и F-клавиши — не его.
func key(event: InputEventKey) -> bool:
	if not _alive() or event.keycode == KEY_ESCAPE or event.ctrl_pressed and event.unicode < 32:
		return false
	var cell: Vector2i = current().cell
	match event.keycode:
		KEY_LEFT:
			select(place - 1)
			return true
		KEY_RIGHT:
			select(place + 1)
			return true
		KEY_UP, KEY_DOWN:
			var up: LightScreen = LightScreen.at(cell + (Vector2i.UP if event.keycode == KEY_UP else Vector2i.DOWN))
			if up != null and screen.group().has(up):
				select(up.place())
			return true
		KEY_BACKSPACE, KEY_DELETE:
			erase()
			return true
		KEY_ENTER, KEY_KP_ENTER:
			# Следующая строка табло.
			for i in range(place, screen.group().size()):
				if screen.group()[i].cell.y > cell.y:
					select(i)
					break
			return true
		KEY_TAB:
			press("letters" if drawing else "dots")
			return true
	if event.unicode < 32:
		return false
	var i: int = LightScreen.index_of(char(event.unicode))
	if i < 0:
		_say(tr("Такого знака у экрана нет — нарисуй его точками"))
	else:
		put(i)
	return true


func _say(s: String) -> void:
	if s == "":
		return
	note = s
	_note_t = 6.0
	queue_redraw()


# ------------------------------------------------------------------ ВИД
func _draw() -> void:
	if not _alive():
		return
	var font: Font = ThemeDB.fallback_font
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var bs: Dictionary = buttons()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, C_BG)
	draw_rect(_pr, C_EDGE, false, 2.0)
	var cr: Rect2 = bs["close"]
	draw_string(font, _pr.position + Vector2(16, 34), tr("ЭКРАН — пиши и рисуй"), HORIZONTAL_ALIGNMENT_LEFT,
			cr.position.x - _pr.position.x - 28.0, UI.FONT["title"] - 6, C_TEXT)
	draw_rect(cr, C_BTN)
	draw_rect(cr, C_EDGE, false, 1.0)
	var cc: Vector2 = cr.get_center()
	draw_line(cc - Vector2(8, 8), cc + Vector2(8, 8), C_TEXT, 3.0)
	draw_line(cc + Vector2(8, -8), cc + Vector2(-8, 8), C_TEXT, 3.0)
	_draw_board()
	_btn(bs["letters"], tr("Буквы"), font, fb, not drawing)
	_btn(bs["dots"], tr("Точки"), font, fb, drawing)
	for i in range(1, 8):
		var r: Rect2 = bs["c%d" % i]
		draw_rect(r, C_BTN)
		draw_rect(r.grow(-7.0), Beams.COLOR[i])
		if i == pen:
			draw_rect(r, C_TEXT, false, 3.0)
	_btn(bs["all"], tr("Всё этим цветом"), font, fs, false)
	_btn(bs["clear"], tr("Стереть всё"), font, fs, false)
	var letters: String = "АБВ" if screen.abc == 0 else "ABC"   # i18n: нет — сами буквы
	_btn(bs["abc"], tr("Буквы: %s") % letters, font, fs, false)
	_btn(bs["back"], tr("Стереть"), font, fs, false)
	if drawing:
		_draw_dots()
	else:
		_draw_keys(bs)
	var hint: String = tr("Рисуй пальцем или мышью — здесь и прямо на экране сверху") if drawing \
			else tr("Печатай на клавиатуре или жми на буквы. Кружки — какими вспышками букву пишет свет")
	var lines: int = 2 if _pr.size.y > _pr.size.x * 1.1 else 1
	draw_multiline_string(font, Vector2(_pr.position.x + 16.0, _pr.end.y - 12.0 - float(lines - 1) * float(fs + 6)),
			note if note != "" else hint, HORIZONTAL_ALIGNMENT_LEFT, _pr.size.x - 32.0, fs, lines,
			Color(1.0, 0.85, 0.55) if note != "" else C_DIM)


func _draw_board() -> void:
	draw_rect(_view, Color(0.03, 0.035, 0.05))
	var g: Array = screen.group()
	for i in g.size():
		var r: Rect2 = cell_rect(i)
		if not _view.grow(1.0).encloses(r):
			continue
		draw_texture_rect(LightScreen.back(), r, false)
		LightScreen.draw_dots(self, r.position, g[i].shown(), r.size.x / 8.0, Beams.COLOR[g[i].color & 7])
	draw_rect(cell_rect(place), Color(1.0, 0.85, 0.43), false, 2.0)


func _draw_keys(bs: Dictionary) -> void:
	var c: float = _key_size()
	for i in 7:
		var dot: Vector2 = Vector2(0.5, 0.5) * c
		draw_circle(_pad.position + Vector2(0.0, float(i + 1) * c) + dot, c * 0.2, Beams.COLOR[i + 1])
		draw_circle(_pad.position + Vector2(float(i + 1) * c, 0.0) + dot, c * 0.2, Beams.COLOR[i + 1])
	var px: float = maxf(2.0, floorf((c - 10.0) / 8.0))
	for i in 49:
		var r: Rect2 = bs["k%d" % i]
		draw_rect(r, C_SCREEN)
		draw_rect(r, Color(C_EDGE, 0.35), false, 1.0)
		var g: PackedByteArray = LightScreen.glyph(LightScreen.CHARS.find(LightScreen.TABLES[screen.abc][i]))
		LightScreen.draw_dots(self, (r.get_center() - Vector2(3.5, 3.5) * px).floor(), g, px, Beams.COLOR[pen])


func _draw_dots() -> void:
	var c: float = _dot_size()
	var s: LightScreen = current()
	var d: PackedByteArray = s.shown()
	for i in 64:
		var r: Rect2 = Rect2(_pad.position + Vector2(i % 8, i / 8) * c, Vector2(c, c)).grow(-1.0)
		var on: bool = (d[i / 8] >> (7 - i % 8)) & 1 == 1
		draw_rect(r, Beams.COLOR[s.color & 7] if on else C_SCREEN.lightened(0.06))


func _btn(r: Rect2, label: String, font: Font, fsize: int, on: bool) -> void:
	draw_rect(r, C_ON if on else C_BTN)
	draw_rect(r, C_EDGE, false, 2.0 if on else 1.0)
	draw_string(font, r.position + Vector2(4.0, floorf(r.size.y * 0.5) + fsize * 0.36), label,
			HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 8.0, fsize, C_TEXT)
