class_name ClockworkPanel
extends Control
## Окно пульта (E у пульта; ADR-008, docs/clockwork.md) — лента заводного котика:
##   * лента — два ряда по восемь клеток; светлая черта — курсор: туда встанет новая команда,
##     тап по клетке переставляет его и говорит, что это за команда;
##   * палитра — команды, которые котик знает: «шаг», «кругом», «вверх», «вниз», «жди», «возьми»,
##     «положи». Других он не понимает, и набрать их нечем. «Убрать» стирает клетку перед
##     курсором, «очистить» — всю ленту;
##   * блоки — второй ряд палитры: «повтори», «пока», «если» и «иначе». Блок встаёт на ленту
##     двумя клетками — заголовок и «конец», курсор — между ними: туда и ставят его команды.
##     Блок виден цветом: его клетки залиты, команды внутри подчёркнуты. Нажатие на клетку
##     «повтори», когда курсор уже стоит сразу за ней, — число кругов на единицу больше (bump);
##   * «пуск», «стоп», «на место» и «медленно» (такт вдвое длиннее);
##   * «берёт» — образец груза: кнопка открывает поверх окна вещи из рюкзака героя; тап по
##     вещи — «возьми» берёт только такие, «любое» — то, что лежит в сундуке первым. Вещь
##     остаётся у героя;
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
## Стоя команды палитры идут рядами по стольку кнопок: два ряда команд и ряд блоков.
const TALL_COLS: int = 4
## Высота кнопки палитры: стоя и лёжа.
const TALL_BTN_H: float = 60.0
const WIDE_BTN_H: float = 56.0
## Лёжа пуск, стоп, «медленно» и «на место» стоят справа от ленты в два ряда: ширина этого
## места (не меньше), зазор до ленты и доля левого столбца («пуск» и «медленно» — шире).
const RUN_W: float = 232.0
const RUN_GAP: float = 16.0
const RUN_SPLIT: float = 0.58
## Лёжа клетка ленты не выше, чем (высота окна − столько) / 2: остальное — заголовок, два ряда
## палитры, две строки состояния и подвал.
const WIDE_REST: float = 316.0
## Кнопка «берёт» в заголовке окна (лёжа): ширина. Стоя она — отдельный ряд на всю ширину.
const WANT_W: float = 190.0
## Выбор образца: вещей из рюкзака не больше стольких (и «любое» первым), клеток в ряду лёжа
## и стоя, высота клетки (значок и подпись).
const PICK_MAX: int = 15
const PICK_COLS: int = 8
const PICK_COLS_TALL: int = 4
const PICK_H: float = 96.0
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
## Последняя правка числа повторов из этого окна: [клетка, число] и сколько секунд назад. До
## ответа хоста следующий тап считает от этого числа, а не от старого на ленте.
var _bump: Array = [-1, 0]
var _bump_t: float = 9.0
## Открыт выбор образца груза (кнопка «берёт»): поверх окна — вещи из рюкзака героя.
var picking: bool = false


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
	picking = false
	visible = true
	queue_redraw()


func close() -> void:
	visible = false
	picking = false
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
	_bump_t += delta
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
## slot:0 … slot:15, команды палитры cmd:1 … cmd:7 и блоки cmd:8 … cmd:11 (номер —
## ClockworkConsole.Cmd), erase, clear, run, stop, home, slow, want (образец груза). Пока
## открыт выбор образца — ещё его клетки (pick_layout): pick:any, pick:now, pick:<ячейка рюкзака>.
## status и pick:box — не кнопки: место строки состояния и рамка выбора.
func buttons() -> Dictionary:
	_layout()
	var out: Dictionary = layout(_pr, _tall, UI.touch_on)
	if picking:
		out.merge(pick_layout(_pr, _tall, choices()))
	return out


## Что можно показать котику: «любое», показанный образец, если такой вещи в рюкзаке нет, и по
## клетке на каждый вид вещей в рюкзаке героя — сначала хотбар. Запись — {name, id, slot}:
## имя кнопки, вещь и ячейка рюкзака (у «любого» — ClockworkConsole.WANT_ANY).
func choices() -> Array:
	var out: Array = [{"name": "pick:any", "id": IDs.I.NONE, "slot": ClockworkConsole.WANT_ANY}]
	if console == null or not is_instance_valid(console) or player == null or not is_instance_valid(player) \
			or player.get("inv") == null:
		return out
	var seen: Dictionary = {}
	var items: Array = []
	for i in player.inv.slots.size():
		var st: ItemStack = player.inv.slots[i]
		if st == null or st.is_empty() or seen.has(int(st.id)) or not ClockworkConsole.can_want(int(st.id)):
			continue
		seen[int(st.id)] = true
		items.append({"name": "pick:%d" % i, "id": int(st.id), "slot": i})
	if console.want_id != IDs.I.NONE and not seen.has(console.want_id):
		out.append({"name": "pick:now", "id": console.want_id, "slot": -1})
	for e in items:
		if out.size() > PICK_MAX:
			break
		out.append(e)
	return out


## Клетки выбора образца для окна pr: имя → прямоугольник; pick:box — рамка выбора. Лёжа —
## PICK_COLS клеток в ряду, стоя — PICK_COLS_TALL.
static func pick_layout(pr: Rect2, tall: bool, picks: Array) -> Dictionary:
	var cols: int = PICK_COLS_TALL if tall else PICK_COLS
	var rows: int = maxi(1, (picks.size() + cols - 1) / cols)
	var bw: float = pr.size.x - 2.0 * PAD
	var cell_w: float = floorf((bw - 2.0 * PAD - GAP * float(cols - 1)) / float(cols))
	var bh: float = 56.0 + float(rows) * PICK_H + float(rows - 1) * GAP + PAD
	var box: Rect2 = Rect2(pr.position.x + PAD, pr.position.y + floorf((pr.size.y - bh) * 0.5), bw, bh)
	var out: Dictionary = {"pick:box": box}
	for i in picks.size():
		out[String(picks[i]["name"])] = Rect2(box.position.x + PAD + float(i % cols) * (cell_w + GAP),
				box.position.y + 56.0 + float(i / cols) * (PICK_H + GAP), cell_w, PICK_H)
	return out


## Раскладка окна pr: стоя (tall) кнопки идут столбиком, лёжа лента стоит слева, пуск — справа
## от неё, под ними — два ряда палитры; touch — крестик крупнее.
static func layout(pr: Rect2, tall: bool, touch: bool) -> Dictionary:
	var o: Vector2 = pr.position
	var pw: float = pr.size.x
	var ph: float = pr.size.y
	var x0: float = o.x + PAD
	var cw: float = pw - 2.0 * PAD
	var close_size: Vector2 = Vector2(48.0, 44.0) if touch else Vector2(36.0, 36.0)
	var out: Dictionary = {"close": Rect2(o + Vector2(pw - 12.0 - close_size.x, 7.0), close_size)}
	var per_row: int = ClockworkConsole.TAPE_ROW
	var tape_rows: int = (Balance.CLOCKWORK_TAPE + per_row - 1) / per_row
	var gaps: float = SLOT_GAP * float(per_row - 1)
	var cmds: Array[int] = ClockworkConsole.PALETTE
	var blocks: Array[int] = ClockworkConsole.BLOCKS
	var y: float = o.y + 58.0
	if tall:
		# Стоя: лента посередине; команды в два ряда (как ходить — и что делать), блоки —
		# третьим; под ними «убрать» и «очистить», «берёт», пуск и ряд «стоп — на место — медленно».
		var slot: float = floorf(minf(SLOT_MAX, (cw - gaps) / float(per_row)))
		var tx: float = x0 + floorf((cw - slot * float(per_row) - gaps) * 0.5)
		for i in Balance.CLOCKWORK_TAPE:
			out["slot:%d" % i] = Rect2(tx + float(i % per_row) * (slot + SLOT_GAP),
					y + float(i / per_row) * (slot + SLOT_GAP), slot, slot)
		y += float(tape_rows) * slot + float(tape_rows - 1) * SLOT_GAP + 14.0
		var bw: float = floorf((cw - GAP * float(TALL_COLS - 1)) / float(TALL_COLS))
		for k in cmds.size():
			out["cmd:%d" % cmds[k]] = Rect2(x0 + float(k % TALL_COLS) * (bw + GAP),
					y + float(k / TALL_COLS) * (TALL_BTN_H + GAP), bw, TALL_BTN_H)
		y += float((cmds.size() + TALL_COLS - 1) / TALL_COLS) * (TALL_BTN_H + GAP)
		for k in blocks.size():
			out["cmd:%d" % blocks[k]] = Rect2(x0 + float(k % TALL_COLS) * (bw + GAP),
					y + float(k / TALL_COLS) * (TALL_BTN_H + GAP), bw, TALL_BTN_H)
		y += float((blocks.size() + TALL_COLS - 1) / TALL_COLS) * (TALL_BTN_H + GAP)
		var half: float = floorf((cw - GAP) * 0.5)
		out["erase"] = Rect2(x0, y, half, 48.0)
		out["clear"] = Rect2(x0 + half + GAP, y, half, 48.0)
		y += 48.0 + GAP
		out["want"] = Rect2(x0, y, cw, 48.0)
		y += 48.0 + 12.0
		out["run"] = Rect2(x0, y, cw, 56.0)
		y += 56.0 + GAP
		var third: float = floorf((cw - GAP * 2.0) / 3.0)
		out["stop"] = Rect2(x0, y, third, 48.0)
		out["home"] = Rect2(x0 + third + GAP, y, third, 48.0)
		out["slow"] = Rect2(x0 + 2.0 * (third + GAP), y, x0 + cw - (x0 + 2.0 * (third + GAP)), 48.0)
		y += 48.0 + 14.0
	else:
		# Лёжа «берёт» стоит в заголовке, слева от крестика: рядам кнопок высота не лишняя.
		out["want"] = Rect2(o + Vector2(pw - 12.0 - close_size.x - 12.0 - WANT_W, 7.0), Vector2(WANT_W, close_size.y))
		# Лента — слева; справа от неё, вровень с её рядами, — «пуск» и «стоп», «медленно» и
		# «на место».
		var slot: float = floorf(minf(SLOT_MAX, (cw - RUN_W - RUN_GAP - gaps) / float(per_row)))
		slot = minf(slot, floorf((ph - WIDE_REST) * 0.5))
		for i in Balance.CLOCKWORK_TAPE:
			out["slot:%d" % i] = Rect2(x0 + float(i % per_row) * (slot + SLOT_GAP),
					y + float(i / per_row) * (slot + SLOT_GAP), slot, slot)
		var rx: float = x0 + slot * float(per_row) + gaps + RUN_GAP
		var rw: float = x0 + cw - rx
		var wide: float = floorf((rw - GAP) * RUN_SPLIT)
		var low: float = y + slot + SLOT_GAP
		out["run"] = Rect2(rx, y, wide, slot)
		out["stop"] = Rect2(rx + wide + GAP, y, rw - wide - GAP, slot)
		out["slow"] = Rect2(rx, low, wide, slot)
		out["home"] = Rect2(rx + wide + GAP, low, rw - wide - GAP, slot)
		y += float(tape_rows) * slot + float(tape_rows - 1) * SLOT_GAP + 14.0
		# Два ряда палитры по семь мест: команды, а под ними — блоки и, через место, «убрать»
		# и «очистить».
		var cols: int = cmds.size()
		var bw: float = floorf((cw - GAP * float(cols - 1)) / float(cols))
		for k in cmds.size():
			out["cmd:%d" % cmds[k]] = Rect2(x0 + float(k) * (bw + GAP), y, bw, WIDE_BTN_H)
		y += WIDE_BTN_H + GAP
		for k in blocks.size():
			out["cmd:%d" % blocks[k]] = Rect2(x0 + float(k) * (bw + GAP), y, bw, WIDE_BTN_H)
		var ex: float = x0 + float(cols - 2) * (bw + GAP)
		out["erase"] = Rect2(ex, y, bw, WIDE_BTN_H)
		out["clear"] = Rect2(ex + bw + GAP, y, bw, WIDE_BTN_H)
		y += WIDE_BTN_H + 12.0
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
	if picking:
		# Выбор образца открыт: тап по вещи — показать её котику, мимо рамки — закрыть выбор.
		for name in bs:
			if String(name).begins_with("pick:") and name != "pick:box" and (bs[name] as Rect2).has_point(pos):
				press(String(name))
				return
		if not (bs["pick:box"] as Rect2).has_point(pos):
			picking = false
			queue_redraw()
		return
	for name in bs:
		var r: Rect2 = bs[name]
		if not r.has_point(pos):
			continue
		if String(name).begins_with("slot:"):
			var i: int = int(String(name).substr(5))
			if pos.x < r.get_center().x:
				set_caret(i)
				_explain(i)
			else:
				press(String(name))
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


## Что за команда в клетке i ленты — строкой окна.
func _explain(i: int) -> void:
	if console != null and is_instance_valid(console) and i >= 0 and i < console.tape_len():
		_say(ClockworkConsole.cmd_help(console.cmd_at(i)))


## Число кругов блока «повтори» в клетке i — на единицу больше; после наибольшего — снова
## наименьшее.
func bump(i: int) -> void:
	if console == null or not is_instance_valid(console) or console.cmd_at(i) != ClockworkConsole.Cmd.REPEAT:
		return
	var n: int = (int(_bump[1]) if int(_bump[0]) == i and _bump_t < 1.0 else console.reps_at(i)) + 1
	if n > ClockworkConsole.REP_MAX:
		n = ClockworkConsole.REP_MIN
	_bump = [i, n]
	_bump_t = 0.0
	_say("Повторов — %d. Нажми на клетку ещё раз — станет больше." % n)
	console.command(player, ClockworkConsole.ACT_NUM, ClockworkConsole.insert_arg(i, n), func(said: String) -> void:
		_say(said))
	Sfx.play("pickup", -14.0, 0.9 + 0.06 * float(n))
	queue_redraw()


## Кнопка по имени: close, slot:i (курсор после клетки i; он уже там, а в клетке «повтори» —
## число кругов на единицу больше), cmd:N, erase, clear, run, stop, home, slow, want (открыть
## и закрыть выбор образца), pick:any, pick:<ячейка рюкзака>.
func press(name: String) -> void:
	if name == "close":
		close()
		return
	if console == null or not is_instance_valid(console):
		return
	var cb: Callable = func(said: String) -> void:
		_say(said)
	if name == "want":
		picking = not picking
		Sfx.play("pickup", -14.0, 1.1)
		queue_redraw()
		return
	if name.begins_with("pick:"):
		# Образец груза: вещь из ячейки рюкзака (она остаётся у героя) или «любое».
		picking = false
		if name == "pick:any":
			console.command(player, ClockworkConsole.ACT_WANT, ClockworkConsole.WANT_ANY, cb)
		elif name.substr(5).is_valid_int():
			console.command(player, ClockworkConsole.ACT_WANT, int(name.substr(5)), cb)
		Sfx.play("pickup", -12.0, 1.25)
		queue_redraw()
		return
	if name.begins_with("slot:"):
		var i: int = int(name.substr(5))
		if caret == i + 1 and console.cmd_at(i) == ClockworkConsole.Cmd.REPEAT:
			bump(i)
		else:
			set_caret(i + 1)
			_explain(i)
		return
	if name.begins_with("cmd:"):
		var c: int = int(name.substr(4))
		# Лента у клиента сразу после своей правки отстаёт от хоста: тогда решает хост.
		var fresh: bool = Net.is_authority() or _caret_t > 1.0
		var no: String = console.can_add(caret, c) if fresh else ""
		if no != "":
			_say(no)
			return
		var was: int = caret
		_say(ClockworkConsole.cmd_help(c))
		caret = mini(caret + 1, console.tape.size())
		_caret_t = 0.0
		console.command(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(was, c), func(said: String) -> void:
			_say(said)
			# Хост команду не поставил — курсор возвращается.
			if said != "":
				caret = was)
		Sfx.play("pickup", -14.0, 1.2)
		queue_redraw()
		return
	match name:
		"erase":
			if console.tape_len() > 0 or _caret_t <= 1.0:
				var at: int = maxi(0, caret - 1)
				# Заголовок блока и его «конец» уходят вместе: курсор — туда, где была клетка.
				var before: int = 0
				for g in console.erase_list(at):
					if int(g) < at:
						before += 1
				console.command(player, ClockworkConsole.ACT_ERASE, at, cb)
				caret = at - before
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
	# Что берёт «возьми» (образец груза) и что у котика в лапах: «на место» вернёт это в сундук.
	var wants: String = console.want_text()
	var held: String = console.hold_text()
	var tail: String = (" Берёт только: %s." % wants) if wants != "" else ""
	if held != "":
		tail += " В лапах: %s." % held
	match console.state:
		ClockworkConsole.St.FAIL:
			# Блоки ленты не сходятся (лента из файла мира): как её починить.
			if ClockworkConsole.is_syntax(console.why):
				return s + ". " + String(ClockworkConsole.WHY_FIX.get(console.why, "Поправь ленту.")) + tail
			return s + ". Котик остановился: поправь ленту и нажми «пуск»." + tail
		ClockworkConsole.St.DONE:
			return s + ". «Пуск» — ещё раз с того места, где котик стоит." + tail
		ClockworkConsole.St.RUN:
			return s + "." + tail
	if console.tape_len() == 0:
		return s + ". Нажимай команды — они встают в ленту по порядку." + tail
	# Курсор стоит сразу за «повтори»: сколько кругов и как это число поменять.
	if caret > 0 and console.cmd_at(caret - 1) == ClockworkConsole.Cmd.REPEAT:
		return s + ". Повторов — %d: нажми на клетку «повтори» ещё раз — станет больше." % console.reps_at(caret - 1) + tail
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
	# Лёжа заголовок делит строку с кнопкой «берёт»: ему — место до неё.
	var title_end: float = cr.position.x if _tall else (bs["want"] as Rect2).position.x
	draw_string(font, o + Vector2(PAD, 34.0), "ПУЛЬТ — лента заводного котика", HORIZONTAL_ALIGNMENT_LEFT,
			title_end - o.x - 28.0, ft - 6, C_TEXT)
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
	if picking:
		_draw_picker(bs, font, fb, fs)


## Что написано на кнопке «берёт»: образец или «любое».
func want_label() -> String:
	if console == null or not is_instance_valid(console) or console.want_id == IDs.I.NONE:
		return "БЕРЁТ: ЛЮБОЕ"
	return "БЕРЁТ: %s" % console.want_text()


## Кнопка «берёт»: слово, значок образца и его название; образец показан — рамка светится.
func _draw_want(r: Rect2, font: Font, fs: int) -> void:
	var has: bool = console.want_id != IDs.I.NONE
	draw_rect(r, C_BTN)
	draw_rect(r, C_ON if has else C_EDGE, false, 2.0 if has else 1.0)
	var icon: float = minf(24.0, r.size.y - 8.0)
	var x: float = r.position.x + 10.0
	var mid: float = r.get_center().y
	if has:
		# Значок — на светлой бумажке, как табличка образца у ленты: тёмный уголь на тёмной
		# кнопке иначе не разглядеть.
		draw_rect(Rect2(x - 2.0, mid - icon * 0.5 - 2.0, icon + 4.0, icon + 4.0), ClockworkConsole.C_PAPER)
		var tex: Texture2D = DB.item_texture(console.want_id)
		if tex != null:
			draw_texture_rect(tex, Rect2(x, mid - icon * 0.5, icon, icon), false)
		x += icon + 10.0
	draw_string(font, Vector2(x, mid + float(fs) * 0.36), want_label(), HORIZONTAL_ALIGNMENT_LEFT, r.end.x - x - 8.0, fs, C_TEXT)


## Выбор образца поверх окна: «любое» и вещи из рюкзака героя — значок и название. Показанный
## образец — в светлой рамке.
func _draw_picker(bs: Dictionary, font: Font, fb: int, fs: int) -> void:
	draw_rect(_pr, Color(0.02, 0.03, 0.05, 0.72))
	var box: Rect2 = bs["pick:box"]
	draw_rect(box, Color(C_BG, 1.0))
	draw_rect(box, C_ON, false, 2.0)
	var picks: Array = choices()
	var title: String = "Что брать из сундука? Покажи котику вещь из рюкзака" if picks.size() > 1 \
			else "В рюкзаке пусто: показать нечего. Положи туда вещь — и покажи её котику"
	draw_string(font, box.position + Vector2(PAD, 34.0), title, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 2.0 * PAD, fb, C_TEXT)
	for e in picks:
		var r: Rect2 = bs[String(e["name"])]
		var id: int = int(e["id"])
		var now: bool = id == console.want_id
		draw_rect(r, C_BTN)
		draw_rect(r, C_ON if now else C_EDGE, false, 2.0 if now else 1.0)
		# Под значком — две строки подписи: «медный слиток» в одну не входит.
		var line: float = font.get_height(fs)
		var icon: float = minf(40.0, r.size.y - 2.0 * line - 14.0)
		var at: Vector2 = Vector2(floorf(r.get_center().x - icon * 0.5), r.position.y + 7.0)
		var label: String = "любое"
		if id == IDs.I.NONE:
			# «Любое»: три разные вещи разом — что лежит первым, то и возьмёт.
			var third: float = floorf(icon / 3.0)
			draw_rect(Rect2(at.x, at.y + icon - third, third, third), Color("#3A3340"))
			draw_rect(Rect2(at.x + third + 1.0, at.y + third, third, third), Color("#C89260"))
			draw_rect(Rect2(at.x + 2.0 * third + 2.0, at.y + icon - third, third, third), Color("#E0483E"))
		else:
			label = DB.item_name(id).to_lower()
			var tex: Texture2D = DB.item_texture(id)
			if tex != null:
				draw_texture_rect(tex, Rect2(at, Vector2(icon, icon)), false)
		var one: bool = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= r.size.x - 6.0
		var top: float = at.y + icon + 3.0 + (line * 0.5 if one else 0.0)
		draw_multiline_string(font, Vector2(r.position.x + 3.0, top + font.get_ascent(fs)), label, HORIZONTAL_ALIGNMENT_CENTER,
				r.size.x - 6.0, fs, 2, C_TEXT)


## Лента: занятые клетки со значками, выполняемая — в рамке, отказ — красным, курсор — чертой.
## Блок виден цветом: заголовок, «иначе» и «конец» залиты, команды блока подчёркнуты полоской —
## у вложенного блока она по верху клетки. На клетке «повтори» — число кругов.
func _draw_tape(bs: Dictionary) -> void:
	var n: int = console.tape_len()
	var p: Dictionary = ClockworkConsole.parse(console.tape)
	for i in console.tape.size():
		var r: Rect2 = bs["slot:%d" % i]
		var failed: bool = console.state == ClockworkConsole.St.FAIL and i == console.cur
		if i >= n:
			draw_rect(r, C_SLOT_EMPTY)
			draw_rect(r, Color(C_DIM, 0.35), false, 1.0)
			continue
		draw_rect(r, C_FAIL if failed else ClockworkConsole.cell_fill(console.tape, p, i, C_SLOT))
		var band: float = maxf(3.0, floorf(r.size.y / 12.0))
		var bands: Array = ClockworkConsole.cell_bands(console.tape, p, i)
		if (bands[0] as Color).a > 0.0:
			draw_rect(Rect2(r.position.x, r.end.y - band, r.size.x, band), bands[0])
		if (bands[1] as Color).a > 0.0:
			draw_rect(Rect2(r.position.x, r.position.y, r.size.x, band), bands[1])
		draw_rect(r, Color(C_DIM, 0.6), false, 1.0)
		var ink: Color = Color.WHITE if failed else C_INK
		var px: float = floorf((r.size.x - 14.0) / 5.0)
		if console.cmd_at(i) == ClockworkConsole.Cmd.REPEAT:
			# «Повтори»: «×N» — сколько кругов; идёт блок — сколько их осталось.
			var unit: float = maxf(2.0, floorf((r.size.x - 8.0) / 7.0))
			ClockworkConsole.draw_times(self, console.reps_shown(i), (r.get_center() - Vector2(unit * 3.5, unit * 2.5)).floor(),
					unit, ink)
		else:
			var at: Vector2 = (r.get_center() - Vector2(px, px) * 2.5).floor()
			ClockworkConsole.draw_glyph(self, console.cmd_at(i), at, px, ink)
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
		_draw_cmd(bs["cmd:%d" % c], c, C_BTN, font, fs)
	# Кнопки блоков — цвета своего блока («иначе» — цвета «если»).
	for c in ClockworkConsole.BLOCKS:
		var kind: int = ClockworkConsole.Cmd.IF if c == ClockworkConsole.Cmd.ELSE else c
		_draw_cmd(bs["cmd:%d" % c], c, (ClockworkConsole.BLOCK_FILL[kind] as Color).darkened(0.3), font, fs)
	_btn(bs["erase"], "убрать", font, fs, C_BTN)
	_btn(bs["clear"], "очистить", font, fs, C_BTN)
	var running: bool = console.state == ClockworkConsole.St.RUN
	_btn(bs["run"], "ПУСК", font, fb, C_GO, 1)
	_btn(bs["stop"], "СТОП", font, fb, C_STOP if running else C_BTN, 2)
	_btn(bs["home"], "НА МЕСТО", font, fs, C_BTN)
	_btn(bs["slow"], "МЕДЛЕННО: ДА" if console.slow else "МЕДЛЕННО: НЕТ", font, fs, C_BTN)
	if console.slow:
		draw_rect(bs["slow"], C_ON, false, 2.0)
	_draw_want(bs["want"], font, fs)


## Кнопка палитры: значок команды c и её слово под ним.
func _draw_cmd(r: Rect2, c: int, fill: Color, font: Font, fs: int) -> void:
	draw_rect(r, fill)
	draw_rect(r, C_EDGE, false, 1.0)
	var px: float = floorf((r.size.y - float(fs) - 22.0) / 5.0)
	if c == ClockworkConsole.Cmd.REPEAT:
		# «Повтори» — «×2»: таким блок встаёт на ленту.
		ClockworkConsole.draw_times(self, ClockworkConsole.REP_MIN, Vector2(floorf(r.get_center().x - px * 3.5), r.position.y + 8.0),
				px, C_INK)
	else:
		ClockworkConsole.draw_glyph(self, c, Vector2(floorf(r.get_center().x - px * 2.5), r.position.y + 8.0), px, C_INK)
	draw_string(font, Vector2(r.position.x, r.end.y - 8.0), ClockworkConsole.CMD_NAME[c], HORIZONTAL_ALIGNMENT_CENTER,
			r.size.x, fs, C_TEXT)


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
