class_name Neuron
extends MachineBase
## Нейрон (docs/logic.md, пакет 4) — перцептрон Розенблатта (1958) на лучах.
##
## Три грани — входы, четвёртая (носик, ПКМ — повернуть) — выход. У каждого входа свой
## ВЕС: целое число от W_MIN до W_MAX. Плюс — вход «за», минус — «против», ноль — нейрон
## его не слушает. Нейрон складывает веса горящих входов и сравнивает с ПОРОГОМ:
##     сумма ≥ порога — выход горит (тонкий зелёный луч, как у огонька), иначе — нет.
## Порог может быть и меньше нуля: тогда нейрон горит, даже когда все входы тёмные.
##
## Учится на ошибках — правило Розенблатта. E у нейрона — окно (NeuronPanel): видно
## входы, веса, сумму и порог. Кнопки «НАДО: ГОРЕТЬ» и «НАДО: НЕ ГОРЕТЬ» — урок:
##   * нейрон ответил верно — ничего не меняется;
##   * должен был гореть, а не горел — веса горящих входов +1, порог −1;
##   * горел, а не должен был — веса горящих входов −1, порог +1.
## Если задачу можно решить одним нейроном, после нескольких уроков ошибки кончаются
## (теорема о сходимости перцептрона). «Исключающее ИЛИ» одному нейрону не по силам —
## нужен второй слой: выходы двух нейронов — входы третьего.
##
## Считает каждый у себя по тактам логики (Beams.clock), как задержка: вход — прошлое
## перестроение луча. Веса, порог и счётчики — у хоста (net_state); клиент меняет их
## командой InvOp.NEURON (net_cmd), окно у клиента — своё.

const W_MIN: int = -5
const W_MAX: int = 5
const T_MIN: int = -5
const T_MAX: int = 9
const T_START: int = 1

## Команды окна (InvOp.NEURON: act, arg).
const ACT_TEACH: int = 1        ## arg: 1 — «надо: горит», 0 — «надо: не горит»
const ACT_WEIGHT: int = 2       ## arg: грань << 4 | (вес − W_MIN)
const ACT_THRESHOLD: int = 3    ## arg: порог − T_MIN
const ACT_RESET: int = 4        ## веса 0, порог T_START, счётчики 0

## Имена граней (индекс — Beams.DIR: 0 справа, 1 снизу, 2 слева, 3 сверху).
const SIDE_NAME: Array[String] = ["справа", "снизу", "слева", "сверху"]   # i18n: таблица

## Веса по граням мира (как Beams.DIR). Вес грани-выхода не используется.
var weights: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
var threshold: int = T_START
## Выход горит (по входам прошлого такта).
var firing: bool = false
## Уроки и ошибки (окно и ролик показывают, как нейрон учится).
var lessons: int = 0
var mistakes: int = 0
## Что сказал последний урок (окно).
var last_note: String = ""
## Горящие грани (бит грани) прошлого перестроения и текущего прохода.
var _in: int = 0
var _in_now: int = 0


func _init() -> void:
	kind = "Neuron"
	z_index = 3
	beam_passer = true
	beam_logic = true
	can_turn = true
	turn_steps = 4


# ------------------------------------------------------------------ ЛУЧ
func beam_reset_inputs() -> void:
	_in = _in_now
	_in_now = 0


## Луч гаснет в корпусе: грань, в которую он вошёл, — горящий вход. В носик — не вход.
func beam_pass(in_dir: int, color: int) -> Array:
	var d: int = in_dir & 7
	if d >= 4 or (color & 7) == 0:
		return []
	var side: int = (d + 2) % 4
	if side != dir:
		_in_now |= 1 << side
	return []


func logic_step(_tick: int) -> void:
	_update_output()


func _update_output() -> void:
	var f: bool = total() >= threshold
	if f != firing:
		firing = f
		if World.beams != null:
			World.beams.mark_dirty()
	queue_redraw()


func beam_emit() -> Array:
	if not firing:
		return []
	return [[dir & 3, Beams.G, Balance.BEAM_LEN_EMBER, true]]


## Грани-входы по кругу: от грани за носиком по часовой (как их рисует окно).
func input_sides() -> Array[int]:
	var out: Array[int] = []
	for k in [2, 3, 1]:
		out.append((dir + k) % 4)
	return out


## Горит ли вход на грани side (по прошлому перестроению).
func input_lit(side: int) -> bool:
	return side != dir and (_in & (1 << side)) != 0


## Сумма весов горящих входов.
func total() -> int:
	var s: int = 0
	for side in input_sides():
		if input_lit(side):
			s += weights[side]
	return s


# ------------------------------------------------------------------ УРОК
## Урок по правилу Розенблатта. target — «должен гореть». Только хост (или одиночная).
## Возвращает, что сказать котику.
func teach(target: bool) -> String:
	_update_output()
	lessons += 1
	# Ответ — Tr.pack: урок даёт и герой клиента (InvOp.NEURON) — переведёт он сам; окно у
	# своего героя показывает Tr.shown (command).
	if firing == target:
		last_note = Tr.pack("Верно! Нейрон и так %s — веса не меняются.", [Tr.word("горит") if target else Tr.word("не горит")])
		queue_redraw()
		return last_note
	mistakes += 1
	var step: int = 1 if target else -1
	var lit: Array = []
	for side in input_sides():
		if input_lit(side):
			weights[side] = clampi(weights[side] + step, W_MIN, W_MAX)
			lit.append(Tr.word(SIDE_NAME[side]))
	threshold = clampi(threshold - step, T_MIN, T_MAX)
	if lit.is_empty():
		last_note = Tr.pack("Ошибка! Входы тёмные — веса не трогаем, порог %s до %d.", [
				Tr.word("ниже") if target else Tr.word("выше"), threshold])
	else:
		last_note = Tr.pack("Ошибка! Горящим входам (%s) вес %s1, порог %s1 → %d.", [Tr.join(lit),
				"+" if target else "−", "−" if target else "+", threshold])
	_changed()
	_update_output()
	return last_note


func set_weight(side: int, w: int) -> void:
	if side < 0 or side > 3:
		return
	weights[side] = clampi(w, W_MIN, W_MAX)
	_changed()


func set_threshold(t: int) -> void:
	threshold = clampi(t, T_MIN, T_MAX)
	_changed()


func reset_learning() -> void:
	weights = PackedInt32Array([0, 0, 0, 0])
	threshold = T_START
	lessons = 0
	mistakes = 0
	last_note = Tr.pack("Нейрон забыл всё: веса 0, порог %d.", [T_START])
	_changed()


func _changed() -> void:
	_update_output()
	queue_redraw()


## Команда окна у хоста (своё окно и InvOp.NEURON героя клиента). Ответ — для заметки окна.
func net_cmd(_p, act: int, arg: int) -> String:
	match act:
		ACT_TEACH:
			return teach(arg != 0)
		ACT_WEIGHT:
			var side: int = (arg >> 4) & 3
			set_weight(side, (arg & 15) + W_MIN)
			return ""
		ACT_THRESHOLD:
			set_threshold(arg + T_MIN)
			return ""
		ACT_RESET:
			reset_learning()
			return last_note
	return ""


## Команда из окна: хост и одиночная — сразу, клиент — хосту (InvOp.NEURON). cb(текст).
func command(p, act: int, arg: int, cb: Callable = Callable()) -> void:
	if Net.is_authority():
		# Ответ net_cmd — ключ или Tr.pack: окну — на языке игрока, как клиенту (InvOps).
		var said: String = Tr.shown(net_cmd(p, act, arg))
		if cb.is_valid():
			cb.call(said)
		return
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(cell), "act": act, "arg": arg},
			func(_ok: bool, reason: String) -> void:
				if cb.is_valid():
					cb.call(reason))


## Аргумент ACT_WEIGHT.
static func weight_arg(side: int, w: int) -> int:
	return ((side & 3) << 4) | (clampi(w, W_MIN, W_MAX) - W_MIN)


# ------------------------------------------------------------------ СХЕМА
## Веса и порог одним числом — «режим» нейрона в схеме тетради (GhostPlan, SchemeCode):
## четыре веса по граням мира (по 4 бита, вес − W_MIN), порог (4 бита, порог − T_MIN) и
## бит PACKED. Так схема уносит выученный нейрон: построил по призраку — он уже умеет.
const PACKED: int = 1 << 20


static func pack(w: PackedInt32Array, t: int) -> int:
	var code: int = PACKED | ((clampi(t, T_MIN, T_MAX) - T_MIN) << 16)
	for i in 4:
		code |= (clampi(w[i] if i < w.size() else 0, W_MIN, W_MAX) - W_MIN) << (4 * i)
	return code


func packed() -> int:
	return pack(weights, threshold)


## Число схемы → [веса по граням, порог]. Пусто — это не упакованный нейрон.
static func unpacked(code: int) -> Array:
	if code < PACKED or code >= (PACKED << 1):
		return []
	var w: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
	for i in 4:
		w[i] = clampi(((code >> (4 * i)) & 15) + W_MIN, W_MIN, W_MAX)
	return [w, clampi(((code >> 16) & 15) + T_MIN, T_MIN, T_MAX)]


## Принять веса и порог из схемы. false — это не упакованный нейрон.
func unpack(code: int) -> bool:
	var got: Array = unpacked(code)
	if got.is_empty():
		return false
	weights = got[0]
	threshold = int(got[1])
	_changed()
	return true


func interact(_p) -> void:
	pass


func logic_hint() -> String:
	return tr("Нейрон %s · [E] — веса · ПКМ — повернуть") % (tr("ГОРИТ") if firing else tr("не горит"))


## ПКМ: веса поворачиваются вместе с нейроном — «левый» вход остаётся тем же входом.
## (Призрак схемы и сценарии ставят dir напрямую — там весов ещё нет.)
func turn() -> void:
	var w: PackedInt32Array = weights.duplicate()
	for s in 4:
		weights[(s + 1) % 4] = w[s]
	super()


func _on_turned() -> void:
	_in = 0
	_in_now = 0
	super()
	queue_redraw()


# ------------------------------------------------------------------ ВИД
const C_SOMA: Color = Color("#3B2F4A")
const C_PLUS: Color = Color("#5FD37A")
const C_MINUS: Color = Color("#E8624A")
const C_ZERO: Color = Color("#8C8A96")
const C_INPUT_ON: Color = Color("#FFD86E")


func _draw() -> void:
	# Кремовый корпус, в середине «тело клетки»: горит зелёным, когда нейрон горит.
	_draw_body(BODY, true, false)
	draw_rect(Rect2(-4.0, -4.0, 8.0, 8.0), C_FRAME)
	draw_rect(Rect2(-3.0, -3.0, 6.0, 6.0), Beams.COLOR[Beams.G] if firing else C_SOMA)
	if firing:
		draw_rect(Rect2(-1.0, -1.0, 2.0, 2.0), Color.WHITE)
	# Входы: у каждой грани — точки веса (зелёные «за», красные «против», серая — ноль),
	# горящий вход — жёлтая черта у кромки.
	for side in input_sides():
		var n: Vector2 = Vector2(Beams.DIR[side])
		var t: Vector2 = Vector2(-n.y, n.x)
		var w: int = weights[side]
		if input_lit(side):
			var e: Vector2 = n * 7.5
			draw_rect(Rect2(e - t.abs() * 3.0 - n.abs() * 0.5, t.abs() * 6.0 + n.abs()), C_INPUT_ON)
		# Точки веса — 2×2 px между «телом» и кромкой: сколько точек, такой и вес (до 3).
		var k: int = mini(absi(w), 3)
		if k == 0:
			var z: Vector2 = n * 6.0
			draw_rect(Rect2(z.x - 0.5, z.y - 0.5, 1.0, 1.0), C_ZERO)
		for i in k:
			var p: Vector2 = n * 6.0 + t * (float(i) - float(k - 1) * 0.5) * 3.0
			draw_rect(Rect2(p.x - 1.0, p.y - 1.0, 2.0, 2.0), C_PLUS if w > 0 else C_MINUS)
	# Выход — носик-«аксон»: горит цветом луча.
	var o: Vector2 = Vector2(Beams.DIR[dir & 3])
	var ot: Vector2 = Vector2(-o.y, o.x)
	var tip: Vector2 = o * 7.5
	var col: Color = Beams.COLOR[Beams.G] if firing else C_SCREEN
	draw_colored_polygon(PackedVector2Array([tip, o * 4.5 + ot * 2.5, o * 4.5 - ot * 2.5]), col)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["weights"] = Array(weights)
	d["threshold"] = threshold
	d["lessons"] = lessons
	d["mistakes"] = mistakes
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var w = d.get("weights", [])
	if w is Array and (w as Array).size() == 4:
		for i in 4:
			weights[i] = clampi(int(w[i]), W_MIN, W_MAX)
	threshold = clampi(int(d.get("threshold", threshold)), T_MIN, T_MAX)
	lessons = maxi(0, int(d.get("lessons", lessons)))
	mistakes = maxi(0, int(d.get("mistakes", mistakes)))
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


## Горящие входы и выход: нейрон решает по прошлому перестроению, без них после загрузки он
## на такт гаснет (MachineBase.light_memory).
func light_memory() -> Dictionary:
	return {"in": _in, "fire": firing} if _in != 0 or firing else {}


func recall_light(d: Dictionary) -> void:
	_in = int(d.get("in", 0)) & 15
	_in_now = _in
	firing = bool(d.get("fire", false))


## Веса (4 Б, вес − W_MIN) · порог (порог − T_MIN) · уроки u16 · ошибки u16.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	for i in 4:
		b.append((weights[i] - W_MIN) & 0xFF)
	b.append((threshold - T_MIN) & 0xFF)
	b.append(lessons & 0xFF)
	b.append((lessons >> 8) & 0xFF)
	b.append(mistakes & 0xFF)
	b.append((mistakes >> 8) & 0xFF)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 9:
		return -1
	var changed: bool = false
	for i in 4:
		var w: int = clampi(int(b[o + i]) + W_MIN, W_MIN, W_MAX)
		if w != weights[i]:
			weights[i] = w
			changed = true
	var t: int = clampi(int(b[o + 4]) + T_MIN, T_MIN, T_MAX)
	if t != threshold:
		threshold = t
		changed = true
	lessons = int(b[o + 5]) | (int(b[o + 6]) << 8)
	mistakes = int(b[o + 7]) | (int(b[o + 8]) << 8)
	if changed:
		_update_output()
	queue_redraw()
	return o + 9
