class_name ClockworkPanel
extends Control
## Окно пульта (E у пульта; ADR-008, docs/clockwork.md) — лента заводного котика:
##   * лента — два ряда по восемь клеток; светлая черта — курсор: туда встанет новая команда,
##     тап по клетке переставляет его;
##   * палитра — команды, которые котик знает: «шаг», «кругом», «вверх», «вниз», «жди», «возьми»,
##     «положи». Других он не понимает, и набрать их нечем. «Убрать» стирает клетку перед
##     курсором, «очистить» — всю ленту;
##   * «пуск», «стоп», «на место» и «медленно» (такт вдвое длиннее);
##   * строка состояния: сколько команд, какая выполняется, почему котик отказался.
## Кнопки — команды ClockworkConsole.command (хост сразу, клиент — InvOp.NEURON). «Пуск»
## закрывает окно: котика видно в мире, лента — над пультом. Окно блокирует ввод в мир,
## как склад (UI.blocking()).

## Размер окна у края экрана (dock): для съёмки, когда рядом должен быть виден мир.
const W: float = 660.0
const H: float = 480.0
## Наименьшая раскладка: ПК, телефон лёжа, экран стоя. Окно занимает весь экран
## (UI.place_window): лёжа кнопки идут рядами, стоя — столбиком.
const MIN_DESK: Vector2 = Vector2(660, 480)
const MIN_WIDE: Vector2 = Vector2(720, 440)
const MIN_TALL: Vector2 = Vector2(520, 800)
## Шире и выше окно не растягивается — излишек уходит в поля.
const MAX_COLS: Vector2 = Vector2(860, 540)
const MAX_TALL: Vector2 = Vector2(640, 900)
const PAD: float = 16.0
const GAP: float = 8.0
## Клетка ленты в окне: не крупнее стольких px, зазор между клетками.
const SLOT_MAX: float = 64.0
const SLOT_GAP: float = 6.0
## Стоя команды палитры идут рядами по стольку кнопок.
const TALL_COLS: int = 4
## Лёжа кнопка «очистить» шире кнопки команды на столько её ширин.
const CLEAR_EXTRA: float = 0.25
const C_BG: Color = Color(0.07, 0.08, 0.11, 0.96)
const C_EDGE: Color = Color(0.62, 0.52, 0.9, 0.9)
const C_TEXT: Color = Color(0.96, 0.93, 0.85)
const C_DIM: Color = Color(0.62, 0.64, 0.7)
const C_BTN: Color = Color(0.18, 0.18, 0.22)
const C_SLOT: Color = Color(0.14, 0.21, 0.23)
const C_SLOT_EMPTY: Color = Color(0.11, 0.12, 0.15)
const C_INK: Color = Color(1.0, 0.91, 0.63)
const C_CARET: Color = Color(1.0, 1.0, 1.0)
const C_NOW: Color = Color(0.89, 0.7, 0.25)
const C_FAIL: Color = Color(0.69, 0.22, 0.17)
const C_GO: Color = Color(0.22, 0.55, 0.3)
const C_STOP: Color = Color(0.62, 0.22, 0.2)
const C_ON: Color = Color(0.5, 0.9, 0.82)

var player = null
var console: ClockworkConsole = null
## Где окно: 0 — по центру, 1 — у правого края, −1 — у левого (съёмка: мир виден рядом).
var dock: int = 0
## Строка обратной связи (что ответил пульт).
var note: String = ""
var _note_t: float = 0.0
## Курсор ленты: новая команда встанет перед клеткой с этим номером (длина ленты — в конец).
var caret: int = 0
## Сколько секунд назад ленту правили из этого окна: до ответа хоста курсор не подгоняется.
var _caret_t: float = 9.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func open(p, c: ClockworkConsole) -> void:
	player = p
	console = c
	note = ""
	caret = c.tape_len()
	_caret_t = 9.0
	visible = true
	queue_redraw()


func close() -> void:
	visible = false
	console = null


func _process(delta: float) -> void:
	if not visible:
		return
	if _note_t > 0.0:
		_note_t -= delta
		if _note_t <= 0.0:
			note = ""
	# Отошёл от пульта или его сняли — окно само закрывается.
	if console == null or not is_instance_valid(console) or console.is_queued_for_deletion() \
			or player == null or not is_instance_valid(player) \
			or console.global_position.distance_to(player.global_position) > 90.0:
		close()
		return
	_caret_t += delta
	if _caret_t > 1.0:
		caret = clampi(caret, 0, console.tape_len())
	queue_redraw()


## Наименьший размер окна для места room (px холста): по нему UI подбирает коэффициент.
static func min_size(room: Vector2, touch: bool) -> Vector2:
	if room.y > room.x * 1.1:
		return MIN_TALL
	return MIN_WIDE if touch else MIN_DESK


## Раскладка: окно (координаты слоя) и стоя ли экран.
var _pr: Rect2 = Rect2(Vector2.ZERO, MIN_DESK)
var _tall: bool = false
var _lay_key: Array = []


func _layout() -> void:
	var key: Array = [size, scale.x * UI.ui_scale, UI.touch_on, dock]
	if key == _lay_key:
		return
	_lay_key = key
	var room: Vector2 = UI.window_room().size
	_tall = room.y > room.x * 1.1
	if dock != 0:
		# Съёмка: окно у края, рядом виден мир.
		_pr = Rect2(Vector2(size.x - W - 12.0 if dock > 0 else 12.0, (size.y - H) * 0.5), Vector2(W, H))
		_tall = false
	else:
		_pr = UI.window_rect(self, MAX_TALL if _tall else MAX_COLS)
		_pr.size = _pr.size.max(min_size(room, UI.touch_on))


func _panel_pos() -> Vector2:
	_layout()
	return _pr.position


func _panel_size() -> Vector2:
	_layout()
	return _pr.size


## Кнопки окна: имя → прямоугольник (сценарии и съёмка жмут их по имени): close, клетки ленты
## slot:0 … slot:15, команды палитры cmd:1 … cmd:7 (номер — ClockworkConsole.Cmd), erase, clear,
## run, stop, home, slow.
## status — не кнопка: место строки состояния.
func buttons() -> Dictionary:
	_layout()
	return layout(_pr, _tall, UI.touch_on)


## Раскладка окна pr: лёжа кнопки идут рядами, стоя (tall) — столбиком; touch — крестик крупнее.
static func layout(pr: Rect2, tall: bool, touch: bool) -> Dictionary:
	var o: Vector2 = pr.position
	var pw: float = pr.size.x
	var ph: float = pr.size.y
	var x0: float = o.x + PAD
	var cw: float = pw - 2.0 * PAD
	var close_size: Vector2 = Vector2(48.0, 44.0) if touch else Vector2(36.0, 36.0)
	var out: Dictionary = {"close": Rect2(o + Vector2(pw - 12.0 - close_size.x, 7.0), close_size)}
	var per_row: int = ClockworkConsole.TAPE_ROW
	var slot: float = floorf(minf(SLOT_MAX, (cw - SLOT_GAP * float(per_row - 1)) / float(per_row)))
	if not tall:
		slot = minf(slot, floorf((ph - 330.0) * 0.5))
	var tx: float = x0 + floorf((cw - slot * float(per_row) - SLOT_GAP * float(per_row - 1)) * 0.5)
	var y: float = o.y + 58.0
	for i in Balance.CLOCKWORK_TAPE:
		out["slot:%d" % i] = Rect2(tx + float(i % per_row) * (slot + SLOT_GAP),
				y + float(i / per_row) * (slot + SLOT_GAP), slot, slot)
	var tape_rows: int = (Balance.CLOCKWORK_TAPE + per_row - 1) / per_row
	y += float(tape_rows) * slot + float(tape_rows - 1) * SLOT_GAP + 14.0
	var cmds: Array[int] = ClockworkConsole.PALETTE
	if tall:
		# Стоя: команды в два ряда (как ходить — и что делать), под ними «убрать» и «очистить»,
		# ниже — столбик пуска.
		var bw: float = floorf((cw - GAP * float(TALL_COLS - 1)) / float(TALL_COLS))
		for k in cmds.size():
			out["cmd:%d" % cmds[k]] = Rect2(x0 + float(k % TALL_COLS) * (bw + GAP),
					y + float(k / TALL_COLS) * (72.0 + GAP), bw, 72.0)
		y += float((cmds.size() + TALL_COLS - 1) / TALL_COLS) * (72.0 + GAP)
		var half: float = floorf((cw - GAP) * 0.5)
		out["erase"] = Rect2(x0, y, half, 52.0)
		out["clear"] = Rect2(x0 + half + GAP, y, half, 52.0)
		y += 52.0 + 16.0
		out["run"] = Rect2(x0, y, cw, 64.0)
		y += 64.0 + GAP
		out["stop"] = Rect2(x0, y, half, 56.0)
		out["home"] = Rect2(x0 + half + GAP, y, half, 56.0)
		y += 56.0 + GAP
		out["slow"] = Rect2(x0, y, cw, 48.0)
		y += 48.0 + 14.0
	else:
		# Лёжа: ряд команд с «убрать» и «очистить», под ним ряд пуска. «Очистить» — слово
		# длиннее, кнопка шире: в ряду девять кнопок, и каждой подписи нужно место.
		var n: int = cmds.size() + 2
		var bw: float = floorf((cw - GAP * float(n - 1)) / (float(n) + CLEAR_EXTRA))
		for k in cmds.size():
			out["cmd:%d" % cmds[k]] = Rect2(x0 + float(k) * (bw + GAP), y, bw, 64.0)
		var ex: float = x0 + float(cmds.size()) * (bw + GAP)
		out["erase"] = Rect2(ex, y, bw, 64.0)
		out["clear"] = Rect2(ex + bw + GAP, y, x0 + cw - (ex + bw + GAP), 64.0)
		y += 64.0 + GAP + 2.0
		var qw: float = floorf((cw - GAP * 3.0) / 4.0)
		var k2: int = 0
		for name in ["run", "stop", "home", "slow"]:
			out[name] = Rect2(x0 + float(k2) * (qw + GAP), y, qw, 52.0)
			k2 += 1
		y += 52.0 + 12.0
	out["status"] = Rect2(x0, y, cw, o.y + ph - 50.0 - y)
	return out


func _gui_input(event: InputEvent) -> void:
	var pos: Vector2 = UI.press_pos(event)
	if pos != Vector2.INF:
		click(pos)
		accept_event()


## Клик или тап по окну (сценарии зовут напрямую). По клетке ленты: левая половина —
## курсор перед ней, правая — после.
func click(pos: Vector2) -> void:
	var bs: Dictionary = buttons()
	for name in bs:
		var r: Rect2 = bs[name]
		if not r.has_point(pos):
			continue
		if String(name).begins_with("slot:"):
			var i: int = int(String(name).substr(5))
			set_caret(i if pos.x < r.get_center().x else i + 1)
		elif name != "status":
			press(String(name))
		return


## Поставить курсор перед клеткой at (не дальше конца ленты).
func set_caret(at: int) -> void:
	if console == null or not is_instance_valid(console):
		return
	caret = clampi(at, 0, console.tape_len())
	_caret_t = 9.0
	queue_redraw()


## Кнопка по имени: close, slot:i (курсор после клетки i), cmd:N, erase, clear, run, stop,
## home, slow.
func press(name: String) -> void:
	if name == "close":
		close()
		return
	if console == null or not is_instance_valid(console):
		return
	var cb: Callable = func(said: String) -> void:
		_say(said)
	if name.begins_with("slot:"):
		set_caret(int(name.substr(5)) + 1)
		return
	if name.begins_with("cmd:"):
		if console.tape_len() >= console.tape.size() and _caret_t > 1.0:
			_say("Лента полна: на ней %d команд." % console.tape.size())
			return
		console.command(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(caret, int(name.substr(4))), cb)
		caret = mini(caret + 1, console.tape.size())
		_caret_t = 0.0
		Sfx.play("pickup", -14.0, 1.2)
		queue_redraw()
		return
	match name:
		"erase":
			if console.tape_len() > 0 or _caret_t <= 1.0:
				var at: int = maxi(0, caret - 1)
				console.command(player, ClockworkConsole.ACT_ERASE, at, cb)
				caret = at
				_caret_t = 0.0
				Sfx.play("pickup", -14.0, 0.9)
		"clear":
			console.command(player, ClockworkConsole.ACT_CLEAR, 0, cb)
			caret = 0
			_caret_t = 0.0
			Sfx.play("pickup", -12.0, 0.7)
		"run":
			var target: ClockworkConsole = console
			console.command(player, ClockworkConsole.ACT_RUN, 0, func(said: String) -> void:
				_say(said)
				# Котик пошёл — окно закрывается: его видно в мире. У края экрана (съёмка) остаётся.
				if said == "" and dock == 0 and console == target:
					close())
			Sfx.play("pickup", -10.0, 1.35)
		"stop":
			console.command(player, ClockworkConsole.ACT_STOP, 0, cb)
			Sfx.play("pickup", -12.0, 0.85)
		"home":
			console.command(player, ClockworkConsole.ACT_HOME, 0, cb)
			Sfx.play("pickup", -12.0, 1.0)
		"slow":
			console.command(player, ClockworkConsole.ACT_SLOW, 0 if console.slow else 1, cb)
			Sfx.play("pickup", -14.0, 1.1)
	queue_redraw()


func _say(s: String) -> void:
	if s == "":
		return
	note = s
	_note_t = 6.0
	queue_redraw()


## Что с программой — строкой окна: с заглавной буквы и с подсказкой, что делать дальше.
func status_line() -> String:
	if console == null or not is_instance_valid(console):
		return ""
	var s: String = console.status_text()
	s = s.substr(0, 1).to_upper() + s.substr(1)
	# Что у котика в лапах: «на место» вернёт это в сундук.
	var held: String = console.hold_text()
	var tail: String = (" В лапах: %s." % held) if held != "" else ""
	match console.state:
		ClockworkConsole.St.FAIL:
			return s + ". Котик остановился: поправь ленту и нажми «пуск»." + tail
		ClockworkConsole.St.DONE:
			return s + ". «Пуск» — ещё раз с того места, где котик стоит." + tail
		ClockworkConsole.St.RUN:
			return s + "." + tail
	if console.tape_len() == 0:
		return s + ". Нажимай команды — они встают в ленту по порядку." + tail
	return s + ". «Пуск» — котик выполнит их по порядку." + tail


func _draw() -> void:
	if console == null or not is_instance_valid(console):
		return
	var bs: Dictionary = buttons()
	var o: Vector2 = _pr.position
	var pw: float = _pr.size.x
	var ph: float = _pr.size.y
	var font: Font = ThemeDB.fallback_font
	var fb: int = UI.FONT["body"]
	var fs: int = UI.FONT["small"]
	var ft: int = UI.FONT["title"]
	if dock == 0:
		# Окно на весь экран: мир за ним гаснет. У края (съёмка) мир рядом остаётся ярким.
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
	draw_rect(_pr, Color(C_BG, 1.0) if dock == 0 else C_BG)
	draw_rect(_pr, C_EDGE, false, 2.0)
	var cr: Rect2 = bs["close"]
	draw_string(font, o + Vector2(PAD, 34.0), "ПУЛЬТ — лента заводного котика", HORIZONTAL_ALIGNMENT_LEFT,
			cr.position.x - o.x - 28.0, ft - 6, C_TEXT)
	draw_rect(cr, Color(0.16, 0.14, 0.12))
	draw_rect(cr, C_EDGE, false, 1.0)
	var cc: Vector2 = cr.get_center()
	draw_line(cc - Vector2(8, 8), cc + Vector2(8, 8), C_TEXT, 3.0)
	draw_line(cc + Vector2(8, -8), cc + Vector2(-8, 8), C_TEXT, 3.0)
	_draw_tape(bs)
	_draw_buttons(bs, font, fb, fs)
	# Состояние — до двух строк (стоя — до трёх), красным — отказ.
	var sr: Rect2 = bs["status"]
	var lines: int = clampi(int(sr.size.y / font.get_height(fb)), 1, 3)
	draw_multiline_string(font, Vector2(sr.position.x, sr.position.y + float(fb)), status_line(), HORIZONTAL_ALIGNMENT_LEFT,
			sr.size.x, fb, lines, Color(1.0, 0.55, 0.45) if console.state == ClockworkConsole.St.FAIL else C_TEXT)
	if note != "":
		draw_string(font, o + Vector2(PAD, ph - 34.0), note, HORIZONTAL_ALIGNMENT_LEFT, pw - 2.0 * PAD, fs,
				Color(1.0, 0.85, 0.55))
	draw_string(font, o + Vector2(PAD, ph - 10.0), "Тап по кнопкам   × — закрыть" if UI.touch_on
			else "ЛКМ по кнопкам   E/ESC — закрыть", HORIZONTAL_ALIGNMENT_LEFT, pw - 2.0 * PAD, fs, C_DIM)


## Лента: занятые клетки со значками, выполняемая — в рамке, отказ — красным, курсор — чертой.
func _draw_tape(bs: Dictionary) -> void:
	var n: int = console.tape_len()
	for i in console.tape.size():
		var r: Rect2 = bs["slot:%d" % i]
		var failed: bool = console.state == ClockworkConsole.St.FAIL and i == console.cur
		if i >= n:
			draw_rect(r, C_SLOT_EMPTY)
			draw_rect(r, Color(C_DIM, 0.35), false, 1.0)
			continue
		draw_rect(r, C_FAIL if failed else C_SLOT)
		draw_rect(r, Color(C_DIM, 0.6), false, 1.0)
		var px: float = floorf((r.size.x - 14.0) / 5.0)
		var at: Vector2 = (r.get_center() - Vector2(px, px) * 2.5).floor()
		ClockworkConsole.draw_glyph(self, console.cmd_at(i), at, px, Color.WHITE if failed else C_INK)
		if console.state == ClockworkConsole.St.RUN and i == console.cur:
			draw_rect(r.grow(2.0), C_NOW, false, 3.0)
	# Курсор: перед клеткой caret; за последней клеткой ряда — у её правого края.
	var c: int = clampi(caret, 0, console.tape.size())
	var last: bool = c >= console.tape.size()
	var slot: Rect2 = bs["slot:%d" % (console.tape.size() - 1 if last else c)]
	var x: float = slot.end.x + 1.0 if last else slot.position.x - 4.0
	draw_rect(Rect2(x, slot.position.y - 2.0, 3.0, slot.size.y + 4.0), C_CARET)


func _draw_buttons(bs: Dictionary, font: Font, fb: int, fs: int) -> void:
	for c in ClockworkConsole.PALETTE:
		var r: Rect2 = bs["cmd:%d" % c]
		draw_rect(r, C_BTN)
		draw_rect(r, C_EDGE, false, 1.0)
		var px: float = floorf((r.size.y - float(fs) - 22.0) / 5.0)
		ClockworkConsole.draw_glyph(self, c, Vector2(floorf(r.get_center().x - px * 2.5), r.position.y + 8.0), px, C_INK)
		draw_string(font, Vector2(r.position.x, r.end.y - 8.0), ClockworkConsole.CMD_NAME[c], HORIZONTAL_ALIGNMENT_CENTER,
				r.size.x, fs, C_TEXT)
	_btn(bs["erase"], "убрать", font, fs, C_BTN)
	_btn(bs["clear"], "очистить", font, fs, C_BTN)
	var running: bool = console.state == ClockworkConsole.St.RUN
	_btn(bs["run"], "ПУСК", font, fb, C_GO, 1)
	_btn(bs["stop"], "СТОП", font, fb, C_STOP if running else C_BTN, 2)
	_btn(bs["home"], "НА МЕСТО", font, fs, C_BTN)
	_btn(bs["slow"], "МЕДЛЕННО: ДА" if console.slow else "МЕДЛЕННО: НЕТ", font, fs, C_BTN)
	if console.slow:
		draw_rect(bs["slow"], C_ON, false, 2.0)


## Кнопка с подписью; sign: 1 — треугольник «пуск» слева от слова, 2 — квадрат «стоп».
func _btn(r: Rect2, label: String, font: Font, f: int, fill: Color, sign: int = 0) -> void:
	draw_rect(r, fill)
	draw_rect(r, Color(1, 1, 1, 0.45) if sign != 0 else C_EDGE, false, 2.0 if sign != 0 else 1.0)
	var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, f).x
	var mark: float = 22.0 if sign != 0 else 0.0
	var x: float = floorf(r.get_center().x - (tw + mark) * 0.5)
	var mid: float = r.get_center().y
	if sign == 1:
		draw_colored_polygon(PackedVector2Array([Vector2(x, mid - 8.0), Vector2(x + 14.0, mid), Vector2(x, mid + 8.0)]),
				Color.WHITE)
	elif sign == 2:
		draw_rect(Rect2(x, mid - 7.0, 14.0, 14.0), Color.WHITE)
	draw_string(font, Vector2(x + mark, mid + float(f) * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, f,
			Color.WHITE if sign != 0 else C_TEXT)
