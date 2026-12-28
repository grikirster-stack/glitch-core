extends SceneTree
## Ящик червя без норы и сети. После каждой команды пишем ответ игроку,
## запись ящика, показания датчиков и расчёт нескольких возможных рейсов.
## python -B tools/engine_check.py request_box

const OUTPUT := "res://engine/target/request_box.bin"
const CELL := Vector2i(16, 8)

var _machine: GDScript
var _sensor: GDScript
var _words: GDScript
var _cargo: Array
var _box: Node2D
var _steps: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_machine = load("res://scripts/machines/request_box.gd")
	_sensor = load("res://scripts/machines/beam_sensor.gd")
	_words = load("res://scripts/core/tr.gd")
	_cargo = load("res://scripts/world/worm_pets.gd").CARGO
	_step(["open"])
	var empty: Dictionary = _box.save_state()
	_selection()
	_step(["load", empty])
	_stock()
	_step(["load", empty])
	_overflow()
	_old_files(empty)
	_box.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_steps))
	var ok := file.get_error() == OK
	file.close()
	print("Ящик червя — %d действий" % _steps.size())
	quit(0 if ok else 1)


func _selection() -> void:
	# Нельзя убрать единственный груз. Для трёх последних нужны зуб или бур.
	for i in _cargo.size() + 1:
		_step(["ask", i])
	_step(["current", IDs.I.CLAY])
	for i in 6:
		_step(["advance"])
	_step(["ask", _box.dir])
	_step(["ask", 2])
	# Поворот заменяет весь набор одним образцом, даже если нужен бур.
	for i in _cargo.size():
		_step(["turn"])
	_step(["keep", _cargo.size(), true])
	for up in [true, false]:
		for i in _machine.KEEP_STEPS.size():
			_step(["keep", 0, up])


func _stock() -> void:
	_step(["ask", 1])
	_step(["keep", 1, true])
	_step(["keep", 0, true])
	_step(["keep", 0, true])
	_step(["put", IDs.I.COPPER_ORE, 6])
	_step(["put", IDs.I.COAL, 19])
	_step(["put", IDs.I.COPPER_ORE, 4])
	_step(["put", IDs.I.COAL, 1])
	_step(["load", _box.save_state()])
	# Стоит снять один предел, и «полон» снова смотрит на пустые ячейки.
	_step(["keep", 1, false])
	_step(["keep", 2, true])
	_step(["ask", 2])
	_step(["put", IDs.I.STONE, 12])
	_step(["advance"])
	_step(["ask", 1])


func _overflow() -> void:
	var stack: int = root.get_node("DB").item_max_stack(IDs.I.STONE)
	# Свободных ячеек нет, но в последнюю стопку ещё вмещаются два камня.
	for i in _box.CAP - 1:
		_step(["put", IDs.I.STONE, stack])
	_step(["put", IDs.I.STONE, stack - 2])
	_step(["keep", 0, true])
	_step(["put", IDs.I.COAL, 4])
	_step(["put", IDs.I.STONE, 6])
	_step(["put", IDs.I.STONE, 1])
	_step(["load", _box.save_state()])


func _old_files(empty: Dictionary) -> void:
	var old := empty.duplicate(true)
	old.erase("asks")
	old["dir"] = 4
	_step(["load", old])
	var single := old.duplicate(true)
	single["keep"] = 40
	single["asks"] = 0
	_step(["load", single])
	_step(["keep", 4, true])
	# Короткий массив дополняется прежним общим числом. Отдельные числа
	# при чтении округляются вниз до деления лесенки.
	var mixed := old.duplicate(true)
	mixed.merge({"dir": 7, "asks": 0x204, "keep": 17, "keeps": [-1, 13, 39, 300]}, true)
	_step(["load", mixed])
	_step(["load", _box.save_state()])
	_step(["advance"])
	_step(["ask", 2])
	_step(["ask", 5])


func _step(op: Array) -> void:
	var note := ""
	var left := 0
	match op[0]:
		"open", "load":
			if _box != null:
				_box.free()
			_box = _machine.new()
			_box.cell = CELL
			root.add_child(_box)
			if op[0] == "load":
				_box.load_state(op[1])
		"ask":
			note = _words.shown(_box.net_cmd(null, _machine.ACT_ASK, op[1]))
		"keep":
			var arg: int = _machine.keep_arg(op[1], op[2])
			note = _words.shown(_box.net_cmd(null, _machine.ACT_KEEP, arg))
		"turn":
			_box.turn()
			note = Tr.shown(_box.turned_note(null)[0])
		"current":
			_box.set_current(op[1])
		"advance":
			_box.advance()
		"put":
			left = _box.put(op[1], op[2])
	var probes: Array = []
	for cargo: Array in _cargo:
		probes.append(_probe(cargo[0], cargo[2], 0))
	for coming in [0, 4, 5]:
		probes.append(_probe(IDs.I.COPPER_ORE, 6, coming))
	probes.append(_probe(IDs.I.COPPER_ORE, 12, 0))
	probes.append(_probe(IDs.I.STONE, 2, 0))
	_steps.append({"op": op, "save": _box.save_state(), "note": note, "left": left,
			"wanted": _box.wanted(), "ids": _box.ask_ids(), "names": _box.asks_text(),
			"keep": _box.keep_text(), "hint": _box.chest_hint(), "touch": _box.touch_hint(),
			"missing": _box.missing_gear(), "low": _box.sense_low(), "full": _sensor.full_box(_box),
			"bare": _box.is_bare(), "probes": probes})


func _probe(id: int, amount: int, coming: int) -> Array:
	return [id, _box.count_of(id), amount, coming, _box.has_room(id, amount), _box.load_under_keep(id, amount, coming)]
