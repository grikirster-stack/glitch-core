class_name SketchNameBox
extends Control
## Как назвать набросок (docs/adr/0011-workshop.md, «Наброски», #1659): плашка посреди
## редактора карты — заголовок, строка ввода с выделенным именем «Набросок 3», «Готово» и
## «Как есть». Пишешь своё — Enter или «Готово»; Esc, «Как есть» или «Назад» на телефоне —
## имя остаётся прежним. Набросок к этому времени уже в альбоме: окно только про имя.
##
## Окно ловит нажатия на весь экран (MOUSE_FILTER_STOP), пока открыто: мир за ним не
## рисуется (UI.blocking, EditorPanel.naming), а буквы идут строке, а не клавишам
## редактора (UI.typing).

signal done(text: String)
signal cancelled

const C_PLATE: Color = HUD.C_PLATE
const C_CELL: Color = HUD.C_PLATE_HI
const C_LINE: Color = HUD.C_LINE
const C_ON: Color = HUD.C_INTERACT
const C_EDGE: Color = Color(0.75, 0.68, 0.45, 0.8)
const C_TEXT: Color = Color(0.95, 0.9, 0.72)
const C_DIM: Color = Color(0.62, 0.65, 0.72)
## Плашка: ширина и высота, px; у пальца кнопки выше.
const BOX_W: float = 440.0
const BOX_H: float = 168.0
const BOX_H_TOUCH: float = 184.0
const PAD: float = 16.0

var heading: String = ""
var line: LineEdit = null
## Кадр физики, на котором окно открыли: щелчок, который его открыл, кнопку не жмёт.
var _opened_frame: int = -100000


func _ready() -> void:
	visible = false
	line = LineEdit.new()
	line.max_length = Sketches.TITLE_MAX
	line.context_menu_enabled = false
	for state in ["normal", "focus"]:
		var box: StyleBoxFlat = StyleBoxFlat.new()
		box.bg_color = Color(0.08, 0.09, 0.12, 0.98)
		box.border_color = C_EDGE if state == "focus" else Color(C_EDGE, 0.5)
		box.set_border_width_all(2 if state == "focus" else 1)
		box.set_content_margin_all(6.0)
		line.add_theme_stylebox_override(state, box)
	line.add_theme_color_override("font_color", C_TEXT)
	line.add_theme_color_override("font_placeholder_color", C_DIM)
	line.text_submitted.connect(func(t: String) -> void: submit(t))
	add_child(line)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


## Открыть: заголовок title, в строке — имя value, оно выделено (пиши — заменится).
func open(title: String, value: String) -> void:
	heading = title
	visible = true
	_opened_frame = Engine.get_physics_frames()
	_place()
	line.placeholder_text = tr("Имя наброска")
	line.text = value
	line.grab_focus()
	line.select_all()
	queue_redraw()


func close() -> void:
	visible = false
	if line != null:
		line.release_focus()


## Записать то, что написано (Enter, «Готово»).
func submit(text: String) -> void:
	if not visible:
		return
	close()
	done.emit(text)


## Передумали (Esc, «Как есть», «Назад»): имя остаётся прежним.
func cancel() -> void:
	if not visible:
		return
	close()
	cancelled.emit()


## Плашка посреди экрана (координаты панели).
func box_rect() -> Rect2:
	var w: float = minf(BOX_W, size.x - 24.0)
	var h: float = BOX_H_TOUCH if UI.touch_on else BOX_H
	# Повыше середины: на телефоне снизу встаёт клавиатура.
	return Rect2(Vector2(floorf((size.x - w) * 0.5), floorf((size.y - h) * 0.22)), Vector2(w, h))


func _btn_h() -> float:
	return 44.0 if UI.touch_on else 34.0


## Кнопки: «Готово» справа, «Как есть» слева от неё.
func ok_rect() -> Rect2:
	var b: Rect2 = box_rect()
	var w: float = 128.0
	return Rect2(Vector2(b.end.x - PAD - w, b.end.y - PAD - _btn_h()), Vector2(w, _btn_h()))


func keep_rect() -> Rect2:
	var r: Rect2 = ok_rect()
	var w: float = 128.0
	return Rect2(Vector2(r.position.x - 10.0 - w, r.position.y), Vector2(w, r.size.y))


func _place() -> void:
	if line == null:
		return
	var b: Rect2 = box_rect()
	line.position = b.position + Vector2(PAD, 52.0)
	line.size = Vector2(b.size.x - 2.0 * PAD, 40.0 if UI.touch_on else 34.0)
	line.add_theme_font_size_override("font_size", UI.FONT["body"])


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and visible:
		_place()
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	if mb.device == InputEvent.DEVICE_ID_EMULATION and UI.open_guard(_opened_frame):
		return
	if ok_rect().has_point(mb.position):
		submit(line.text)
	elif keep_rect().has_point(mb.position):
		cancel()


func _draw() -> void:
	if not visible:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.0, 0.35))
	var b: Rect2 = box_rect()
	draw_rect(b, Color(C_PLATE, 0.98))
	draw_rect(b, C_EDGE, false, 2.0)
	var font: Font = ThemeDB.fallback_font
	draw_string(font, b.position + Vector2(PAD, 34.0), heading, HORIZONTAL_ALIGNMENT_LEFT, b.size.x - 2.0 * PAD,
			UI.FONT["body"], C_TEXT)
	for pair in [[keep_rect(), tr("Как есть"), false], [ok_rect(), tr("Готово"), true]]:
		var r: Rect2 = pair[0]
		var main: bool = bool(pair[2])
		draw_rect(r, Color(C_ON.r * 0.35, C_ON.g * 0.35, C_ON.b * 0.35, 0.95) if main else C_CELL)
		draw_rect(r, C_ON if main else Color(C_LINE, 0.3), false, 2.0 if main else 1.0)
		draw_string(font, Vector2(r.position.x, r.get_center().y + 6.0), String(pair[1]), HORIZONTAL_ALIGNMENT_CENTER,
				r.size.x, UI.FONT["body"], C_LINE)
