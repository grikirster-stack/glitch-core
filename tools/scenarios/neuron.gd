extends ScenarioBase
## Логика на лучах, пакет 4 (docs/logic.md): нейрон — перцептрон Розенблатта. Площадка
## в небе над лагерем, блоки ставит код. Входы — два рычага, каждый пропускает два луча
## (по горизонтали и по вертикали), поэтому рычаги и нейроны стоят «прямоугольником»:
##
##     рычаг A (2,6) → нейрон N1 (6,6) слева, вверх → нейрон N2 (2,2) снизу;
##     рычаг B (6,2) → N1 сверху, влево → N2 справа.
##
##  * сумма и порог: выход горит, только когда сумма весов горящих входов ≥ порога;
##    порог ≤ 0 — горит и без входов;
##  * урок по правилу Розенблатта: прав — ничего не меняется; ошибся — веса горящих входов
##    и порог сдвигаются на 1;
##  * «пускать котика, не пускать фантома» (A и не B) — выучивается, ошибок больше нет;
##  * «исключающее ИЛИ» одному нейрону не выучить — ошибки не кончаются;
##  * два слоя: N1 «A и не B», N2 «B и не A», N3 «ИЛИ» — исключающее ИЛИ работает;
##  * ПКМ поворачивает выход вместе с весами; окно: веса кнопками, урок, «Забыть всё»;
##  * сохранение и net_state: веса, порог, уроки.

var _o: Vector2i = Vector2i.ZERO
var _a: Lever = null
var _b: Lever = null
var _n1: Neuron = null
var _n2: Neuron = null


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 6)
	for y in range(_o.y - 4, _o.y + 30):
		for x in range(_o.x - 2, _o.x + 30):
			World.set_tile(x, y, IDs.T.AIR)
	await wait(0.2)
	ok("у нейрона есть рецепт руками", not DB.find_recipe_for(IDs.I.NEURON).is_empty())
	_build()
	await _sum_and_threshold()
	await _teach_rule()
	await _learn_door()
	await _learn_xor()
	await _two_layers()
	await _turn_and_panel()
	_save_and_net()
	clear_input()
	finish()


## Рычаги, огоньки и два нейрона «прямоугольником» (см. шапку).
func _build() -> void:
	_put_ember(Vector2i(1, 6), 0)
	_put_ember(Vector2i(2, 8), 3)
	_put_ember(Vector2i(6, 0), 1)
	_put_ember(Vector2i(8, 2), 2)
	_a = _put("Lever", _at(2, 6), 0) as Lever
	_b = _put("Lever", _at(6, 2), 0) as Lever
	_n1 = _put("Neuron", _at(6, 6), 1) as Neuron      # входы слева (A) и сверху (B), выход вниз
	_n2 = _put("Neuron", _at(2, 2), 2) as Neuron      # входы снизу (A) и справа (B), выход влево


func _sum_and_threshold() -> void:
	_n1.set_weight(2, 2)
	_n1.set_weight(3, -1)
	_n1.set_threshold(1)
	await _inputs(false, false)
	ok("нейрон: входы тёмные, сумма 0 < порога 1 — выход тёмный", not _n1.firing and _col(_at(6, 7)) == 0,
			"сумма %d, луч под нейроном %d" % [_n1.total(), _col(_at(6, 7))])
	await _inputs(true, false)
	ok("вход слева горит: 2 ≥ 1 — выход горит, луч идёт вниз", _n1.firing and _n1.total() == 2
			and _col(_at(6, 7)) != 0, "входы %s/%s, сумма %d" % [_n1.input_lit(2), _n1.input_lit(3), _n1.total()])
	await _inputs(true, true)
	ok("оба входа: 2 − 1 = 1 ≥ 1 — горит", _n1.firing and _n1.total() == 1, "сумма %d" % _n1.total())
	_n1.set_threshold(2)
	await _settle()
	ok("порог 2: сумма 1 — не горит", not _n1.firing and _col(_at(6, 7)) == 0)
	await _inputs(false, false)
	_n1.set_threshold(0)
	await _settle()
	ok("порог 0: горит и без входов (смещение)", _n1.firing and _col(_at(6, 7)) != 0)
	_n1.set_weight(2, 99)
	_n1.set_threshold(-99)
	ok("вес и порог не выходят за пределы", _n1.weights[2] == Neuron.W_MAX and _n1.threshold == Neuron.T_MIN)


func _teach_rule() -> void:
	_n1.reset_learning()
	await _inputs(true, false)
	ok("«Забыть всё»: веса 0, порог 1, не горит", _n1.weights[2] == 0 and _n1.weights[3] == 0
			and _n1.threshold == Neuron.T_START and not _n1.firing)
	_n1.teach(false)
	ok("прав — урок без изменений", _n1.lessons == 1 and _n1.mistakes == 0 and _n1.weights[2] == 0
			and _n1.threshold == 1, _n1.last_note)
	_n1.teach(true)
	ok("ошибся (надо гореть) — вес горящего входа +1, порог −1, и сразу горит", _n1.mistakes == 1
			and _n1.weights[2] == 1 and _n1.weights[3] == 0 and _n1.threshold == 0 and _n1.firing, _n1.last_note)
	await _inputs(false, false)
	_n1.teach(false)
	ok("входы тёмные, горел зря — веса не трогает, порог +1", _n1.weights[2] == 1 and _n1.threshold == 1
			and not _n1.firing, _n1.last_note)


## «Котик у двери» (A) и «рядом фантом» (B): открыть, только если A и не B.
func _learn_door() -> void:
	_n1.reset_learning()
	var last: int = -1
	for epoch in 8:
		var m0: int = _n1.mistakes
		for ab in [[true, false], [false, false], [true, true], [false, true]]:
			await _inputs(ab[0], ab[1])
			_n1.teach(ab[0] and not ab[1])
		last = _n1.mistakes - m0
		if last == 0:
			break
	ok("«котик да, фантом нет» выучен: последний круг без ошибок", last == 0,
			"веса A %d, B %d, порог %d, ошибок %d" % [_n1.weights[2], _n1.weights[3], _n1.threshold, _n1.mistakes])
	var right: bool = true
	for ab in [[true, false], [false, false], [true, true], [false, true]]:
		await _inputs(ab[0], ab[1])
		right = right and _n1.firing == (ab[0] and not ab[1])
	ok("выученный нейрон отвечает верно на всё", right)


func _learn_xor() -> void:
	_n1.reset_learning()
	var errs: Array = []
	for epoch in 10:
		var m0: int = _n1.mistakes
		for ab in [[false, false], [true, false], [false, true], [true, true]]:
			await _inputs(ab[0], ab[1])
			_n1.teach(ab[0] != ab[1])
		errs.append(_n1.mistakes - m0)
	ok("«исключающее ИЛИ» одному нейрону не выучить: ошибки в каждом из последних кругов",
			int(errs[-1]) > 0 and int(errs[-2]) > 0 and int(errs[-3]) > 0, str(errs))


## Второй слой: N1 = A и не B, N2 = B и не A, N3 = N1 или N2.
func _two_layers() -> void:
	_n1.reset_learning()
	_n1.set_weight(2, 1)
	_n1.set_weight(3, -1)
	_n2.set_weight(0, 1)          # справа — B
	_n2.set_weight(1, -1)         # снизу — A
	# Выход N2 влево → зеркало вниз → зеркало вправо → N3 слева; выход N1 вниз → N3 сверху.
	_put("Mirror", _at(0, 2), 0)      # «/»: влево → вниз
	_put("Mirror", _at(0, 9), 1)      # «\»: вниз → вправо
	var n3: Neuron = _put("Neuron", _at(6, 9), 0) as Neuron
	n3.set_weight(2, 1)
	n3.set_weight(3, 1)
	n3.set_threshold(1)
	var table: Array = []
	var right: bool = true
	for ab in [[false, false], [true, false], [false, true], [true, true]]:
		await _inputs(ab[0], ab[1], 0.6)
		var lit: bool = _col(_at(7, 9)) != 0
		table.append("%d%d→%d" % [int(ab[0]), int(ab[1]), int(lit)])
		right = right and lit == (ab[0] != ab[1]) and n3.firing == lit
	ok("два слоя (три нейрона) — исключающее ИЛИ работает", right, " ".join(table))
	for c in [_at(0, 2), _at(0, 9), _at(6, 9)]:
		_remove(c)


func _turn_and_panel() -> void:
	_n1.reset_learning()
	_n1.set_weight(2, 3)
	_n1.set_weight(3, -2)
	_n1.turn()
	ok("ПКМ: выход и веса поворачиваются вместе", _n1.dir == 2 and _n1.weights[3] == 3 and _n1.weights[0] == -2,
			"dir %d, веса %s" % [_n1.dir, str(Array(_n1.weights))])
	for i in 3:
		_n1.turn()
	_n1.reset_learning()
	await _inputs(true, false)
	UI.open_neuron(_n1)
	ok("окно нейрона открывается", UI.neuron.visible and UI.blocking())
	UI.neuron.press("w+:2")
	UI.neuron.press("w+:2")
	ok("кнопка «+» у входа слева: вес 2", _n1.weights[2] == 2)
	UI.neuron.press("t+")
	UI.neuron.press("no")
	ok("кнопка урока: горел зря — вес 1, порог 3, урок записан", _n1.weights[2] == 1 and _n1.threshold == 3
			and _n1.lessons == 1 and UI.neuron.note != "", UI.neuron.note)
	var bs: Dictionary = UI.neuron.buttons()
	ok("у окна кнопки входов, порога и урока", bs.has("w-:3") and bs.has("w+:2") and not bs.has("w+:1")
			and bs.has("yes") and bs.has("no"), str(bs.keys()))
	UI.neuron.click((bs["reset"] as Rect2).get_center())
	ok("«Забыть всё» кликом", _n1.lessons == 0 and _n1.weights[2] == 0)
	UI.neuron.press("close")
	ok("окно закрылось", not UI.neuron.visible)


func _save_and_net() -> void:
	_n1.set_weight(2, 4)
	_n1.set_weight(3, -3)
	_n1.set_threshold(2)
	_n1.lessons = 300
	_n1.mistakes = 7
	var st: Dictionary = _n1.save_state()
	var copy: Neuron = Neuron.new()
	copy.load_state(st)
	ok("сохранение: веса, порог, уроки", copy.weights[2] == 4 and copy.weights[3] == -3 and copy.threshold == 2
			and copy.lessons == 300 and copy.mistakes == 7)
	var twin: Neuron = Neuron.new()
	var used: int = twin.apply_net_state(_n1.net_state())
	ok("net_state: веса, порог и уроки доезжают до клиента", used == _n1.net_state().size()
			and twin.weights[2] == 4 and twin.weights[3] == -3 and twin.threshold == 2 and twin.lessons == 300)
	copy.free()
	twin.free()
	var args: PackedByteArray = NetCodec.encode_inv_args(NetCodec.InvOp.NEURON, {"cell": 77, "act": 2, "arg": 0x2A})
	var back: Dictionary = NetCodec.decode_inv_args(NetCodec.InvOp.NEURON, args)
	ok("команда окна InvOp.NEURON кодируется", int(back.get("cell", -1)) == 77 and int(back.get("act", -1)) == 2
			and int(back.get("arg", -1)) == 0x2A)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _at(x: int, y: int) -> Vector2i:
	return _o + Vector2i(x, y)


func _put_ember(c: Vector2i, d: int) -> void:
	var e: Ember = _put("Ember", _o + c, d) as Ember
	if e != null:
		e.add_coal(4)


## Рычаги A и B и подождать, пока нейроны пересчитают выход (такт логики + луч).
func _inputs(a: bool, b: bool, t: float = 0.35) -> void:
	_a.set_on(a)
	_b.set_on(b)
	World.beams.mark_dirty()
	await wait(t)


func _put(kind: String, c: Vector2i, d: int) -> MachineBase:
	if World.machines.has(c):
		_remove(c)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	if not MachineBase.place_machine(kind, c):
		ok("поставлено: %s в %s" % [kind, c], false)
		return null
	var m: MachineBase = World.machines[c]
	m.dir = d
	m._on_turned()
	return m


func _remove(c: Vector2i) -> void:
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m):
		return
	World.machines.erase(c)
	if m.get_parent() != null:
		m.get_parent().remove_child(m)
	m.queue_free()
	World.beams.note_machines()


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.35)


func _col(c: Vector2i) -> int:
	return World.beams.color_at(c)
