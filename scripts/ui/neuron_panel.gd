class_name NeuronPanel
extends Control
## Окно нейрона (E у нейрона; docs/logic.md, пакет 4) — перцептрон Розенблатта крупно:
##   * слева — схема: нейрон, три входа (лампа горит — по входу пришёл луч), у каждого
##     вес с кнопками − и +, носик-выход горит зелёным;
##   * справа — сумма весов горящих входов, порог с − и +, ответ «ГОРИТ / НЕ ГОРИТ»;
##   * две большие кнопки урока: «НАДО: ГОРЕТЬ» и «НАДО: НЕ ГОРЕТЬ» — правило Розенблатта:
##     ошибся — веса горящих входов и порог сдвигаются на 1; прав — ничего не меняется;
##   * уроки и ошибки, «Забыть всё».
## Кнопки — команды Neuron.command (хост сразу, клиент — InvOp.NEURON). Окно блокирует
## ввод в мир, как склад (UI.blocking()).

const W: float = 660.0
const H: float = 480.0
const C_BG: Color = Color(0.07, 0.08, 0.11, 0.96)
const C_EDGE: Color = Color(0.62, 0.52, 0.9, 0.9)
const C_TEXT: Color = Color(0.96, 0.93, 0.85)
const C_DIM: Color = Color(0.62, 0.64, 0.7)
const C_PLUS: Color = Color(0.45, 0.9, 0.5)
const C_MINUS: Color = Color(1.0, 0.45, 0.35)
const C_ZERO: Color = Color(0.7, 0.7, 0.76)
const C_LIT: Color = Color(1.0, 0.85, 0.43)
const C_FIRE: Color = Color(0.5, 0.9, 0.82)
const C_BTN: Color = Color(0.18, 0.18, 0.22)
const C_YES: Color = Color(0.22, 0.55, 0.3)
const C_NO: Color = Color(0.62, 0.22, 0.2)
## Радиус схемы: корпус, вес, лампа входа (px от центра нейрона).
const R_BODY: float = 46.0
const R_WEIGHT: float = 84.0
const R_LAMP: float = 128.0

var player = null
var neuron: Neuron = null
## Где окно: 0 — по центру, 1 — у правого края, −1 — у левого (съёмка: мир виден рядом).
var dock: int = 0
## Строка обратной связи (что сказал урок).
var note: String = ""
var _note_t: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func open(p, n: Neuron) -> void:
	player = p
	neuron = n
	note = ""
	visible = true
	queue_redraw()


func close() -> void:
	visible = false
	neuron = null


func _process(delta: float) -> void:
	if not visible:
		return
	if _note_t > 0.0:
		_note_t -= delta
		if _note_t <= 0.0:
			note = ""
	# Отошёл от нейрона или его сняли — окно само закрывается.
	if neuron == null or not is_instance_valid(neuron) or neuron.is_queued_for_deletion() \
			or player == null or not is_instance_valid(player) \
			or neuron.global_position.distance_to(player.global_position) > 90.0:
		close()
		return
	queue_redraw()


func _o() -> Vector2:
	var x: float = (size.x - W) * 0.5
	if dock > 0:
		x = size.x - W - 12.0
	elif dock < 0:
		x = 12.0
	return Vector2(x, (size.y - H) * 0.5)


func _center() -> Vector2:
	return _o() + Vector2(190.0, 230.0)


## Кнопки окна: имя → прямоугольник (сценарии и съёмка жмут их по имени).
func buttons() -> Dictionary:
	var o: Vector2 = _o()
	var out: Dictionary = {
		"close": Rect2(o + Vector2(W - 44.0, 8.0), Vector2(36.0, 36.0)),
		"t-": Rect2(o + Vector2(470.0, 150.0), Vector2(36.0, 36.0)),
		"t+": Rect2(o + Vector2(590.0, 150.0), Vector2(36.0, 36.0)),
		"yes": Rect2(o + Vector2(380.0, 262.0), Vector2(260.0, 50.0)),
		"no": Rect2(o + Vector2(380.0, 322.0), Vector2(260.0, 50.0)),
		"reset": Rect2(o + Vector2(520.0, 384.0), Vector2(120.0, 30.0)),
	}
	if neuron == null or not is_instance_valid(neuron):
		return out
	for side in neuron.input_sides():
		var n: Vector2 = Vector2(Beams.DIR[side])
		var t: Vector2 = Vector2(-n.y, n.x).abs()
		var wc: Vector2 = _center() + n * R_WEIGHT
		# Кнопки − и + по обе стороны от веса, поперёк провода.
		var off: Vector2 = t * 44.0 if t.x > 0.0 else t * 30.0
		out["w-:%d" % side] = Rect2(wc - off - Vector2(15.0, 15.0), Vector2(30.0, 30.0))
		out["w+:%d" % side] = Rect2(wc + off - Vector2(15.0, 15.0), Vector2(30.0, 30.0))
	return out


func _gui_input(event: InputEvent) -> void:
	var pos: Vector2 = Vector2.INF
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		pos = (event as InputEventMouseButton).position
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		pos = (event as InputEventScreenTouch).position
	if pos != Vector2.INF:
		click(pos)
		accept_event()


## Клик или тап по окну (сценарии зовут напрямую).
func click(pos: Vector2) -> void:
	var bs: Dictionary = buttons()
	for name in bs:
		if (bs[name] as Rect2).has_point(pos):
			press(String(name))
			return


## Кнопка по имени: close, yes, no, reset, t-, t+, w-:грань, w+:грань.
func press(name: String) -> void:
	if name == "close":
		close()
		return
	if neuron == null or not is_instance_valid(neuron):
		return
	var cb: Callable = func(said: String) -> void:
		_say(said)
	match name:
		"yes", "no":
			neuron.command(player, Neuron.ACT_TEACH, 1 if name == "yes" else 0, cb)
			Sfx.play("pickup", -10.0, 1.35 if name == "yes" else 0.85)
		"reset":
			neuron.command(player, Neuron.ACT_RESET, 0, cb)
			Sfx.play("pickup", -12.0, 0.7)
		"t-", "t+":
			var t: int = clampi(neuron.threshold + (1 if name == "t+" else -1), Neuron.T_MIN, Neuron.T_MAX)
			neuron.command(player, Neuron.ACT_THRESHOLD, t - Neuron.T_MIN, cb)
			Sfx.play("pickup", -14.0, 1.1)
		_:
			if name.begins_with("w-:") or name.begins_with("w+:"):
				var side: int = int(name.substr(3))
				var w: int = neuron.weights[side] + (1 if name.begins_with("w+") else -1)
				neuron.command(player, Neuron.ACT_WEIGHT, Neuron.weight_arg(side, w), cb)
				Sfx.play("pickup", -14.0, 1.2)
	queue_redraw()


func _say(s: String) -> void:
	if s == "":
		return
	note = s
	_note_t = 6.0
	queue_redraw()


static func signed(v: int) -> String:
	if v > 0:
		return "+%d" % v
	if v < 0:
		return "−%d" % -v
	return "0"


func _draw() -> void:
	if neuron == null or not is_instance_valid(neuron):
		return
	var o: Vector2 = _o()
	var font: Font = ThemeDB.fallback_font
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var ft: int = UI.FONT["title"]
	var bs: Dictionary = buttons()
	draw_rect(Rect2(o, Vector2(W, H)), C_BG)
	draw_rect(Rect2(o, Vector2(W, H)), C_EDGE, false, 2.0)
	draw_string(font, o + Vector2(16, 32), "НЕЙРОН — перцептрон Розенблатта", HORIZONTAL_ALIGNMENT_LEFT, -1,
			ft - 6, C_TEXT)
	var cr: Rect2 = bs["close"]
	draw_rect(cr, Color(0.16, 0.14, 0.12))
	draw_rect(cr, C_EDGE, false, 1.0)
	draw_line(cr.position + Vector2(10, 10), cr.end - Vector2(10, 10), C_TEXT, 3.0)
	draw_line(Vector2(cr.end.x - 10, cr.position.y + 10), Vector2(cr.position.x + 10, cr.end.y - 10), C_TEXT, 3.0)
	_draw_diagram(font, fb, fs, bs)
	_draw_sum(font, fb, fs, ft, bs)
	var hint: String = "Ошибся нейрон? Нажми, как было надо: веса горящих входов и порог сдвинутся на 1."
	draw_string(font, Vector2(o.x + 16.0, o.y + H - 34.0), note if note != "" else hint,
			HORIZONTAL_ALIGNMENT_LEFT, W - 32.0, fs, Color(1.0, 0.85, 0.55) if note != "" else C_DIM)
	draw_string(font, o + Vector2(16, H - 10), "Тап по кнопкам   × — закрыть" if UI.touch_on
			else "ЛКМ по кнопкам   E/ESC — закрыть", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_DIM)


func _draw_diagram(font: Font, fb: int, fs: int, bs: Dictionary) -> void:
	var c: Vector2 = _center()
	var fire: bool = neuron.firing
	# Выход: стрелка-аксон.
	var on: Vector2 = Vector2(Beams.DIR[neuron.dir & 3])
	var tip: Vector2 = c + on * (R_LAMP + 4.0)
	draw_line(c + on * R_BODY, tip, C_FIRE if fire else Color(0.35, 0.36, 0.42), 6.0)
	var ot: Vector2 = Vector2(-on.y, on.x)
	draw_colored_polygon(PackedVector2Array([tip + on * 14.0, tip + ot * 11.0, tip - ot * 11.0]),
			C_FIRE if fire else Color(0.35, 0.36, 0.42))
	var lab: Vector2 = c + on * (R_WEIGHT + 4.0) + ot.abs() * 18.0
	draw_string(font, lab + Vector2(-40.0, 6.0), "ВЫХОД", HORIZONTAL_ALIGNMENT_CENTER, 80, fs,
			C_FIRE if fire else C_DIM)
	# Входы.
	for side in neuron.input_sides():
		var n: Vector2 = Vector2(Beams.DIR[side])
		var lit: bool = neuron.input_lit(side)
		var w: int = neuron.weights[side]
		draw_line(c + n * R_LAMP, c + n * R_BODY, C_LIT if lit else Color(0.3, 0.3, 0.36), 4.0)
		var lamp: Vector2 = c + n * R_LAMP
		draw_circle(lamp, 13.0, Color(0.1, 0.1, 0.12))
		draw_circle(lamp, 10.0, C_LIT if lit else Color(0.24, 0.24, 0.28))
		# Подпись грани: у верхнего входа — над лампой, у остальных — под ней.
		var name_at: Vector2 = lamp + (Vector2(0.0, -20.0) if n.y < 0.0 else Vector2(0.0, 32.0))
		draw_string(font, name_at + Vector2(-40.0, 0.0), Neuron.SIDE_NAME[side], HORIZONTAL_ALIGNMENT_CENTER, 80, fs,
				C_LIT if lit else C_DIM)
		# Вес: число в рамке, кнопки − и +.
		var wc: Vector2 = c + n * R_WEIGHT
		var box: Rect2 = Rect2(wc - Vector2(24.0, 16.0), Vector2(48.0, 32.0))
		draw_rect(box, Color(0.12, 0.12, 0.15))
		var wcol: Color = C_PLUS if w > 0 else (C_MINUS if w < 0 else C_ZERO)
		draw_rect(box, wcol, false, 2.0)
		draw_string(font, box.position + Vector2(0.0, 24.0), signed(w), HORIZONTAL_ALIGNMENT_CENTER, box.size.x,
				fb + 2, wcol)
		_btn(bs["w-:%d" % side], "−", font, fb)
		_btn(bs["w+:%d" % side], "+", font, fb)
	# Корпус и тело клетки.
	var body: Rect2 = Rect2(c - Vector2(R_BODY, R_BODY), Vector2(R_BODY, R_BODY) * 2.0)
	draw_rect(body, Color(0.86, 0.82, 0.72))
	draw_rect(body, Color(0.2, 0.2, 0.24), false, 3.0)
	draw_circle(c, 28.0, Color(0.15, 0.13, 0.2))
	draw_circle(c, 24.0, C_FIRE if fire else Color(0.23, 0.18, 0.29))
	draw_string(font, c + Vector2(-30.0, 10.0), "Σ", HORIZONTAL_ALIGNMENT_CENTER, 60, fb + 10,
			Color(0.1, 0.12, 0.14) if fire else C_TEXT)


func _draw_sum(font: Font, fb: int, fs: int, ft: int, bs: Dictionary) -> void:
	var o: Vector2 = _o()
	var x: float = o.x + 380.0
	var parts: Array[String] = []
	for side in neuron.input_sides():
		if neuron.input_lit(side):
			parts.append("%s %s" % [Neuron.SIDE_NAME[side], signed(neuron.weights[side])])
	var s: int = neuron.total()
	draw_string(font, Vector2(x, o.y + 76.0), "Сумма весов горящих входов:", HORIZONTAL_ALIGNMENT_LEFT, 260, fs, C_DIM)
	draw_string(font, Vector2(x, o.y + 104.0), ("  ".join(parts) if not parts.is_empty() else "все входы тёмные"),
			HORIZONTAL_ALIGNMENT_LEFT, 260, fb, C_LIT if not parts.is_empty() else C_DIM)
	draw_string(font, Vector2(x, o.y + 134.0), "Σ = %s" % signed(s), HORIZONTAL_ALIGNMENT_LEFT, 260, fb + 4, C_TEXT)
	# Порог.
	draw_string(font, Vector2(x, o.y + 175.0), "Порог:", HORIZONTAL_ALIGNMENT_LEFT, 90, fb, C_TEXT)
	_btn(bs["t-"], "−", font, fb)
	_btn(bs["t+"], "+", font, fb)
	var tr: Rect2 = Rect2(o + Vector2(512.0, 150.0), Vector2(72.0, 36.0))
	draw_rect(tr, Color(0.12, 0.12, 0.15))
	draw_rect(tr, C_EDGE, false, 2.0)
	draw_string(font, tr.position + Vector2(0.0, 27.0), signed(neuron.threshold), HORIZONTAL_ALIGNMENT_CENTER,
			tr.size.x, fb + 2, C_TEXT)
	# Ответ.
	var fire: bool = neuron.firing
	var cmp: String = "%s %s %s" % [signed(s), "≥" if s >= neuron.threshold else "<", signed(neuron.threshold)]
	draw_string(font, Vector2(x, o.y + 228.0), cmp + "  →  " + ("ГОРИТ" if fire else "НЕ ГОРИТ"),
			HORIZONTAL_ALIGNMENT_LEFT, 270, ft - 8, C_FIRE if fire else C_MINUS)
	# Урок.
	for key in ["yes", "no"]:
		var r: Rect2 = bs[key]
		draw_rect(r, C_YES if key == "yes" else C_NO)
		draw_rect(r, Color(1, 1, 1, 0.45), false, 2.0)
		draw_string(font, r.position + Vector2(0.0, 33.0), "✓ НАДО: ГОРЕТЬ" if key == "yes" else "✗ НАДО: НЕ ГОРЕТЬ",
				HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fb + 1, Color.WHITE)
	draw_string(font, Vector2(x, o.y + 396.0), "Уроков: %d" % neuron.lessons, HORIZONTAL_ALIGNMENT_LEFT, 136, fs, C_DIM)
	draw_string(font, Vector2(x, o.y + 418.0), "Ошибок: %d" % neuron.mistakes, HORIZONTAL_ALIGNMENT_LEFT, 136, fs,
			C_MINUS if neuron.mistakes > 0 else C_DIM)
	var rr: Rect2 = bs["reset"]
	draw_rect(rr, C_BTN)
	draw_rect(rr, C_EDGE, false, 1.0)
	draw_string(font, rr.position + Vector2(0.0, 21.0), "Забыть всё", HORIZONTAL_ALIGNMENT_CENTER, rr.size.x, fs, C_TEXT)


func _btn(r: Rect2, label: String, font: Font, fb: int) -> void:
	draw_rect(r, C_BTN)
	draw_rect(r, C_EDGE, false, 1.0)
	draw_string(font, r.position + Vector2(0.0, r.size.y * 0.5 + fb * 0.36), label, HORIZONTAL_ALIGNMENT_CENTER,
			r.size.x, fb + 2, C_TEXT)
