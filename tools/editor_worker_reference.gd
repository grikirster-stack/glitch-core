extends SceneTree
## Кисть «Котик-работник». Постройки ставит герой до первого мазка.
## После каждого действия снимаем место под кистью, счётчики и историю.

const OUTPUT := "res://engine/target/editor_worker.bin"
const Y := 10
const FIRST := 10
const CART := FIRST + 1
const EXTRA := FIRST + Balance.WORKERS_PER_WORLD

var _world: Node
var _ed: Node2D
var _workers: GDScript
var _workplace: GDScript
var _steps: Array = []
var _x := FIRST


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	var game := root.get_node("Game")
	game.creative = true
	game.scenario_mode = true
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(31337)
	_workers = load("res://scripts/world/workers.gd")
	_workplace = load("res://scripts/machines/workplace.gd")
	_ed = load("res://scripts/world/map_editor.gd").new()
	_ed._fill_quick([])
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	scene.add_child(hero)
	hero.set_physics_process(false)
	game.player = hero
	game.editing = true
	hero.set_editing(true)
	_ed.active = true
	var initial := _build(hero)
	if not initial.is_empty():
		_ed.pick(load("res://scripts/core/editor_palette.gd").worker())
		_play()
	_ed.active = false
	game.editing = false
	game.player = null
	_ed.free()
	hero.free()
	if initial.is_empty() or _workers.count_world() != Balance.WORKERS_PER_WORLD:
		printerr("Не удалось заполнить рабочие места в мастерской")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes([{"seed": _world.world_seed, "biome": _world.biome, "y": Y,
			"initial": initial, "steps": _steps}]))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _build(hero: Node2D) -> Array:
	var initial := [[2, IDs.I.CHEST], [3, IDs.I.MIRROR], [4, IDs.I.ORDER_BOX], [5, IDs.I.STALL]]
	var places := [IDs.I.WORK_BASKET, IDs.I.WORK_CART, IDs.I.WORK_ROD, IDs.I.WORKBENCH,
			IDs.I.GUARD_POST, IDs.I.WORK_LUMBER]
	for i in Balance.WORKERS_PER_WORLD + 1:
		initial.append([FIRST + i, places[i] if i < places.size() else IDs.I.WORK_BASKET])
	for pair in initial:
		var cell := Vector2i(pair[0], Y)
		hero.edit_place(cell, pair[1], true)
		if not _world.machines.has(cell):
			printerr("Не встала постройка ", pair[1], " в ", cell)
			return []
	return initial


func _play() -> void:
	_step(["finish"])
	# Прилавок и ящик заказа держат помощников, но сами рабочими местами не являются.
	for x in range(1, 6):
		_click(x)
	# Удержание не сажает второго котика. Отмена мазка не отменяет отпуск.
	_step(["to", FIRST, true])
	_step(["to", CART, false])
	_step(["to", CART, false])
	_step(["finish"])
	_step(["to", FIRST, true])
	_step(["cancel"])
	# Отдельный поворот в истории. Повтор остаётся доступен и после смены работника.
	_step(["turn", CART])
	_click(CART)
	_step(["undo"])
	_click(CART)
	_step(["redo"])
	_click(CART)
	_click(FIRST)
	for x in range(CART + 1, EXTRA + 1):
		_click(x)
	# На пределе разрешён отпуск. Нанимаем на новое место и повторяем отказ на старом.
	_click(FIRST)
	_click(EXTRA)
	_click(FIRST)


func _click(x: int) -> void:
	_step(["to", x, true])
	_step(["finish"])


func _step(op: Array) -> void:
	if op.size() > 1:
		_x = op[1]
	var cell := Vector2i(_x, Y)
	var denied := ""
	match op[0]:
		"to":
			_ed._stroke_to(cell, false, op[2])
			denied = _ed._stroke.get("denied", "")
		"turn":
			_ed.turn(cell)
		"finish":
			_ed._finish_stroke()
		"cancel":
			_ed._cancel_stroke()
		"undo":
			_ed.undo()
		"redo":
			_ed.redo()
	var m: Node = _world.machines.get(cell)
	var place := m != null and is_instance_of(m, _workplace)
	var hired := place and int(m.worker) > 0
	_steps.append({"op": op, "x": _x, "denied": denied, "click": _ed.click_word(cell),
			"workers": _workers.count_world(), "undo": _ed._undo.size(), "redo": _ed._redo.size(),
			"strokes": _ed.strokes, "painted": _ed.painted, "erased": _ed.erased,
			"save": m.save_state() if m != null else {}, "state": m.state if place else -1,
			"name": m.worker_name() if hired else "", "spot": m.worker_spot()["at"] if hired else Vector2.ZERO})
