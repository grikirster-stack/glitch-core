extends SceneTree
## Уроки в настоящем окне нейрона. В neuron.bin — действия и ответы после
## каждого из них, включая запись постройки с памятью лучей, как в Save.gather.
## python -B tools/engine_check.py neuron

const OUTPUT := "res://engine/target/neuron.bin"
const CELL := Vector2i(16, 8)

var _machine: GDScript
var _hero: Node2D
var _panel: Control
var _n: Node2D
var _steps: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_machine = load("res://scripts/machines/machine_base.gd")
	_panel = root.get_node("UI").neuron
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.global_position = root.get_node("World").cell_to_world(CELL)
	_open({})
	_limits()
	_lessons()
	_reload()
	_panel.close()
	_n.free()
	_hero.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_steps))
	var ok := file.get_error() == OK
	file.close()
	print("Нейрон — %d действий" % _steps.size())
	quit(0 if ok else 1)


func _open(saved: Dictionary) -> void:
	if _n != null:
		_panel.close()
		_n.free()
	_n = _machine.create("Neuron")
	_n.cell = CELL
	root.add_child(_n)
	_n.global_position = _hero.global_position
	if not saved.is_empty():
		_n.load_state(saved)
		if saved.has("beam_memory"):
			_n.recall_light(saved["beam_memory"])
	_panel.open(_hero, _n)
	_record(["open"] if saved.is_empty() else ["load", saved])


func _limits() -> void:
	_input(0)
	for key in ["no", "yes", "yes", "no"]:
		_press(key)
	_input(1 << 2)
	for i in 6:
		_press("w+:2")
	for i in 10:
		_press("t+")
	_press("yes")
	for i in 11:
		_press("w-:2")
	for i in 15:
		_press("t-")
	_press("no")
	_press("reset")


func _lessons() -> void:
	for turn in 4:
		var sides: Array = _n.input_sides()
		var buttons: Dictionary = _panel.buttons()
		for side in 4:
			for key in ["w-:%d" % side, "w+:%d" % side]:
				assert(buttons.has(key) == sides.has(side), "Лишняя или пропущенная кнопка " + key)
		for side: int in sides:
			_press("w+:%d" % side)
			_press("w-:%d" % side)
		# Включаем и луч в носик. Задача урока — первый вход горит, второй нет.
		for mask in 16:
			_input(mask)
			var yes := (mask & (1 << int(sides[0]))) != 0 and (mask & (1 << int(sides[1]))) == 0
			_press("yes" if yes else "no")
			_press("yes" if _n.firing else "no")
		_n.turn()
		_record(["turn"])
		_press("reset")


func _reload() -> void:
	_input(14)
	_press("w+:2")
	_press("yes")
	_open(_save())
	_press("no")
	var saved := _save()
	saved["weights"] = [-11, -2, 1, 23]
	saved["threshold"] = 20
	saved["lessons"] = 300
	saved["mistakes"] = -3
	_open(saved)
	_input(12)
	_press("yes")
	_press("reset")


## Урок видит прошлый проход лучей. Первым сбросом снимаем старые
## входы (после загрузки они горят и в текущем проходе), вторым — новые.
func _input(mask: int) -> void:
	_n.beam_reset_inputs()
	for side in 4:
		if mask & (1 << side):
			_n.beam_pass((side + 2) % 4, side + 1)
	_n.beam_reset_inputs()
	_n.logic_step(_steps.size())
	_record(["input", mask])


func _press(key: String) -> void:
	var buttons: Dictionary = _panel.buttons()
	assert(buttons.has(key), "Нет кнопки " + key)
	# Нужен ответ этой команды, даже если на экране ещё висит прошлый.
	_panel.note = ""
	if key == "reset":
		_panel.click((buttons[key] as Rect2).get_center())
	else:
		_panel.press(key)
	_record(["press", key], _panel.note)


func _save() -> Dictionary:
	var saved: Dictionary = _n.save_state()
	var memory: Dictionary = _n.light_memory()
	if not memory.is_empty():
		saved["beam_memory"] = memory
	return saved


func _record(op: Array, note := "") -> void:
	var mask := 0
	for side in 4:
		if _n.input_lit(side):
			mask |= 1 << side
	var beam: Array = _n.beam_emit()
	_steps.append({"op": op, "dir": _n.dir, "mask": mask, "sides": _n.input_sides(), "weights": Array(_n.weights),
			"threshold": _n.threshold, "sum": _n.total(), "firing": _n.firing, "color": 0 if beam.is_empty() else beam[0][1],
			"lessons": _n.lessons, "mistakes": _n.mistakes, "note": note, "save": _save()})
