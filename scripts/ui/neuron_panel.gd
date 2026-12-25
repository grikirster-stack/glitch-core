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

## Размер окна у края экрана (dock): для съёмки, когда рядом должен быть виден мир.
const W: float = 660.0
const H: float = 480.0
## Наименьшая раскладка: ПК, телефон лёжа, экран стоя. Окно занимает весь экран
## (UI.place_window): лёжа — схема слева, счёт и уроки справа; стоя — схема над ними.
const MIN_DESK: Vector2 = Vector2(660, 480)
const MIN_WIDE: Vector2 = Vector2(720, 440)
const MIN_TALL: Vector2 = Vector2(520, 800)
## Шире и выше окно не растягивается — излишек уходит в поля.
const MAX_COLS: Vector2 = Vector2(940, 560)
const MAX_TALL: Vector2 = Vector2(640, 900)
## Колонка счёта и уроков: ширина и высота, под которую написаны её отступы.
const COL_W: float = 260.0
const COL_H: float = 372.0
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
## Зазор между подписью бокового входа и кнопками его веса (px).
const NAME_GAP: float = 6.0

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


## Наименьший размер окна для места room (px холста): по нему UI подбирает коэффициент.
static func min_size(room: Vector2, touch: bool) -> Vector2:
	if room.y > room.x * 1.1:
		return MIN_TALL
	return MIN_WIDE if touch else MIN_DESK


## Раскладка: окно, место схемы и колонка счёта (координаты окна).
var _pr: Rect2 = Rect2(Vector2.ZERO, MIN_DESK)
var _diag: Rect2 = Rect2()
var _col: Rect2 = Rect2()
var _lay_key: Array = []


func _layout() -> void:
	var key: Array = [size, scale.x * UI.ui_scale, UI.touch_on, dock]
	if key == _lay_key:
		return
	_lay_key = key
	var room: Vector2 = UI.window_room().size
	var tall: bool = room.y > room.x * 1.1
	if dock != 0:
		# Съёмка: прежнее окно у края, рядом виден мир.
		_pr = Rect2(Vector2(size.x - W - 12.0 if dock > 0 else 12.0, (size.y - H) * 0.5), Vector2(W, H))
		tall = false
	else:
		_pr = UI.window_rect(self, MAX_TALL if tall else MAX_COLS)
		_pr.size = _pr.size.max(min_size(room, UI.touch_on))
	var o: Vector2 = _pr.position
	var top: float = o.y + 56.0
	var bottom: float = o.y + _pr.size.y - 52.0
	if tall:
		var dh: float = minf(340.0, (bottom - top) * 0.46)
		_diag = Rect2(o.x + 16.0, top, _pr.size.x - 32.0, dh)
		_col = Rect2(o.x + floorf((_pr.size.x - COL_W) * 0.5), top + dh + 10.0, COL_W, bottom - top - dh - 10.0)
	else:
		_col = Rect2(o.x + _pr.size.x - 20.0 - COL_W, top, COL_W, bottom - top)
		_diag = Rect2(o.x + 16.0, top - 6.0, _col.position.x - 20.0 - (o.x + 16.0), bottom - top + 6.0)


func _o() -> Vector2:
	_layout()
	return _pr.position


func _panel_pos() -> Vector2:
	return _o()


func _panel_size() -> Vector2:
	_layout()
	return _pr.size


func _center() -> Vector2:
	_layout()
	return (_diag.get_center() + Vector2(0.0, 6.0)).floor()


## Отступ в колонке счёта: числа написаны под высоту COL_H, в низком окне сжимаются.
func _cy(v: float) -> float:
	return _col.position.y + floorf(v * minf(1.0, _col.size.y / COL_H))


## Кнопки окна: имя → прямоугольник (сценарии и съёмка жмут их по имени).
func buttons() -> Dictionary:
	_layout()
	var o: Vector2 = _pr.position
	var x: float = _col.position.x
	var bh: float = _cy(256.0) - _cy(206.0)
	var close_size: Vector2 = Vector2(48.0, 44.0) if UI.touch_on else Vector2(36.0, 36.0)
	var out: Dictionary = {
		"close": Rect2(o + Vector2(_pr.size.x - 12.0 - close_size.x, 7.0), close_size),
		"t-": Rect2(Vector2(x + 90.0, _cy(94.0)), Vector2(36.0, 36.0)),
		"t+": Rect2(Vector2(x + 210.0, _cy(94.0)), Vector2(36.0, 36.0)),
		"yes": Rect2(Vector2(x, _cy(206.0)), Vector2(COL_W, bh)),
		"no": Rect2(Vector2(x, _cy(266.0)), Vector2(COL_W, bh)),
		"reset": Rect2(Vector2(x + 140.0, _cy(330.0)), Vector2(120.0, 32.0)),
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
	var pos: Vector2 = UI.press_pos(event)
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
	var pw: float = _pr.size.x
	var ph: float = _pr.size.y
	if dock == 0:
		# Окно на весь экран: мир за ним гаснет. У края (съёмка) мир рядом остаётся ярким.
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, Color(C_BG, 1.0) if dock == 0 else C_BG)
	draw_rect(_pr, C_EDGE, false, 2.0)
	var cr: Rect2 = bs["close"]
	draw_string(font, o + Vector2(16, 34), tr("НЕЙРОН — перцептрон Розенблатта"), HORIZONTAL_ALIGNMENT_LEFT,
			cr.position.x - o.x - 28.0, ft - 6, C_TEXT)
	draw_rect(cr, Color(0.16, 0.14, 0.12))
	draw_rect(cr, C_EDGE, false, 1.0)
	var cc: Vector2 = cr.get_center()
	draw_line(cc - Vector2(8, 8), cc + Vector2(8, 8), C_TEXT, 3.0)
	draw_line(cc + Vector2(8, -8), cc + Vector2(-8, 8), C_TEXT, 3.0)
	_draw_diagram(font, fb, fs, bs)
	_draw_sum(font, fb, fs, ft, bs)
	var hint: String = tr("Ошибся нейрон? Нажми, как было надо: веса горящих входов и порог сдвинутся на 1.")
	# В узком окне (экран стоя) подсказка занимает две строки, а не обрезается.
	var said: String = note if note != "" else hint
	var lh: float = font.get_height(fs)
	var lines: int = clampi(int(ceil(font.get_multiline_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, pw - 32.0, fs).y / lh - 0.05)), 1, 2)
	draw_multiline_string(font, Vector2(o.x + 16.0, o.y + ph - 34.0 - float(lines - 1) * lh), said,
			HORIZONTAL_ALIGNMENT_LEFT, pw - 32.0, fs, lines, Color(1.0, 0.85, 0.55) if note != "" else C_DIM)
	draw_string(font, o + Vector2(16, ph - 10), tr("Тап по кнопкам   × — закрыть") if UI.touch_on
			else tr("ЛКМ по кнопкам   E / Esc — закрыть"), HORIZONTAL_ALIGNMENT_LEFT, pw - 32.0, fs, C_DIM)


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
	draw_string(font, lab + Vector2(-40.0, 6.0), tr("ВЫХОД"), HORIZONTAL_ALIGNMENT_CENTER, 80, fs,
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
		# Подпись грани: у верхнего входа — над лампой, у остальных — под ней, по центру лампы.
		# У бокового входа длинная подпись (по-английски «on the left») уходит наружу, от кнопок
		# веса: под кнопку «+» она не заезжает.
		var side_name: String = tr(Neuron.SIDE_NAME[side])
		var name_w: float = font.get_string_size(side_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var name_at: Vector2 = lamp + (Vector2(0.0, -20.0) if n.y < 0.0 else Vector2(0.0, 32.0))
		var name_x: float = name_at.x - name_w * 0.5
		var minus: Rect2 = bs["w-:%d" % side]
		var plus: Rect2 = bs["w+:%d" % side]
		if n.x < 0.0:
			name_x = minf(name_x, minf(minus.position.x, plus.position.x) - NAME_GAP - name_w)
		elif n.x > 0.0:
			name_x = maxf(name_x, maxf(minus.end.x, plus.end.x) + NAME_GAP)
		draw_string(font, Vector2(name_x, name_at.y), side_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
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
	var x: float = _col.position.x
	var parts: Array[String] = []
	for side in neuron.input_sides():
		if neuron.input_lit(side):
			parts.append("%s %s" % [tr(Neuron.SIDE_NAME[side]), signed(neuron.weights[side])])
	var s: int = neuron.total()
	draw_string(font, Vector2(x, _cy(20.0)), tr("Сумма весов горящих входов:"), HORIZONTAL_ALIGNMENT_LEFT, COL_W, fs, C_DIM)
	draw_string(font, Vector2(x, _cy(48.0)), ("  ".join(parts) if not parts.is_empty() else tr("все входы тёмные")),
			HORIZONTAL_ALIGNMENT_LEFT, COL_W, fb, C_LIT if not parts.is_empty() else C_DIM)
	draw_string(font, Vector2(x, _cy(78.0)), "Σ = %s" % signed(s), HORIZONTAL_ALIGNMENT_LEFT, COL_W, fb + 4, C_TEXT)
	# Порог.
	var tm: Rect2 = bs["t-"]
	draw_string(font, Vector2(x, tm.position.y + 25.0), tr("Порог:"), HORIZONTAL_ALIGNMENT_LEFT, 90, fb, C_TEXT)
	_btn(tm, "−", font, fb)
	_btn(bs["t+"], "+", font, fb)
	var th: Rect2 = Rect2(Vector2(x + 132.0, tm.position.y), Vector2(72.0, 36.0))
	draw_rect(th, Color(0.12, 0.12, 0.15))
	draw_rect(th, C_EDGE, false, 2.0)
	draw_string(font, th.position + Vector2(0.0, 27.0), signed(neuron.threshold), HORIZONTAL_ALIGNMENT_CENTER,
			th.size.x, fb + 2, C_TEXT)
	# Ответ.
	var fire: bool = neuron.firing
	var cmp: String = "%s %s %s" % [signed(s), "≥" if s >= neuron.threshold else "<", signed(neuron.threshold)]
	draw_string(font, Vector2(x, _cy(172.0)), cmp + "  →  " + (tr("ГОРИТ") if fire else tr("НЕ ГОРИТ")),
			HORIZONTAL_ALIGNMENT_LEFT, COL_W + 10.0, ft - 8, C_FIRE if fire else C_MINUS)
	# Урок.
	for key in ["yes", "no"]:
		var r: Rect2 = bs[key]
		draw_rect(r, C_YES if key == "yes" else C_NO)
		draw_rect(r, Color(1, 1, 1, 0.45), false, 2.0)
		draw_string(font, r.position + Vector2(0.0, floorf(r.size.y * 0.5) + 7.0), tr("✓ НАДО: ГОРЕТЬ") if key == "yes" else tr("✗ НАДО: НЕ ГОРЕТЬ"),
				HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fb + 1, Color.WHITE)
	var rr: Rect2 = bs["reset"]
	draw_string(font, Vector2(x, rr.position.y + 12.0), tr("Уроков: %d") % neuron.lessons, HORIZONTAL_ALIGNMENT_LEFT, 136, fs, C_DIM)
	draw_string(font, Vector2(x, rr.position.y + 32.0), tr("Ошибок: %d") % neuron.mistakes, HORIZONTAL_ALIGNMENT_LEFT, 136, fs,
			C_MINUS if neuron.mistakes > 0 else C_DIM)
	draw_rect(rr, C_BTN)
	draw_rect(rr, C_EDGE, false, 1.0)
	draw_string(font, rr.position + Vector2(0.0, 22.0), tr("Забыть всё"), HORIZONTAL_ALIGNMENT_CENTER, rr.size.x, fs, C_TEXT)


func _btn(r: Rect2, label: String, font: Font, fb: int) -> void:
	draw_rect(r, C_BTN)
	draw_rect(r, C_EDGE, false, 1.0)
	draw_string(font, r.position + Vector2(0.0, r.size.y * 0.5 + fb * 0.36), label, HORIZONTAL_ALIGNMENT_CENTER,
			r.size.x, fb + 2, C_TEXT)
