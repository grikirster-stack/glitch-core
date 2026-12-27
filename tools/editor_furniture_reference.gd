extends SceneTree
## Карандаш с постройкой. Настоящий MapEditor ведёт кисть, ставит лапой
## героя и возвращает постройки с содержимым, которое было при снятии.

const OUTPUT := "res://engine/target/editor_furniture.bin"
const SEEDS := [31337, 4242, 12345]
const Y := 10
const WIDTH := 24

var _world: Node
var _ed: Node2D
var _palette: GDScript
var _save: GDScript
var _before: int
var _drops: Array
var _steps: Array = []
var _ok := true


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
	_save = load("res://scripts/core/save.gd")
	_palette = load("res://scripts/core/editor_palette.gd")
	var runs: Array = []
	for world_seed in SEEDS:
		_save._clear_world_nodes()
		_steps = []
		_record(scene, game, world_seed)
		if not _ok:
			quit(1)
			return
		runs.append({"seed": world_seed, "y": Y, "steps": _steps})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(runs))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _record(scene: Node2D, game: Node, world_seed: int) -> void:
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(world_seed)
	_before = _world.machines.size()
	_drops = _save._item_nodes()
	_ed = load("res://scripts/world/map_editor.gd").new()
	_ed._fill_quick([])
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	scene.add_child(hero)
	hero.set_physics_process(false)
	game.player = hero
	game.editing = true
	hero.set_editing(true)
	_ed.active = true
	_play()
	_ed.active = false
	game.editing = false
	game.player = null
	_ed.free()
	hero.free()


func _play() -> void:
	_step(["finish"])
	# Пополнение после установки и после возврата ластика. Повторный клик
	# по сундуку не ставит второй и не добавляет шаг в историю.
	_drag(IDs.I.CHEST, [2], 5)
	_step(["put", 2, IDs.I.COAL, 5])
	_drag(IDs.I.CHEST, [2])
	_step(["undo"])
	_step(["redo"])
	_step(["put", 2, IDs.I.STONE, 7])
	_drag(IDs.I.CHEST, [2], 1, true, "cancel")
	_drag(IDs.I.CHEST, [2], 1, true)
	_step(["undo"])
	_step(["put", 2, IDs.I.COAL, 3])
	_step(["redo"])
	_step(["undo"])
	_drag(IDs.I.CAT_BED, [4])
	_drag(IDs.I.CAT_BED, [4])
	for x in [2, 3, 4]:
		_step(["turn", x])
	# На тонкой плёнке воды в AIR ставить можно. Камень, воду, лаву
	# и зеркало ряд пропускает, не поворачивая зеркало даже на обратном пути.
	_step(["tile", 7, IDs.T.STONE])
	_step(["water", 8, 8])
	_step(["water", 6, 1])
	_step(["tile", 10, IDs.T.LAVA])
	_step(["lava", 10, 3])
	_drag(IDs.I.MIRROR, [12])
	_drag(IDs.I.CAT_BED, [5, 14, 5], 9, false, "cancel")
	_drag(IDs.I.CAT_BED, [5, 14, 14, 5], 3)
	_step(["undo"])
	for x in [7, 8, 10]:
		_drag(IDs.I.CHEST, [x])
	_step(["redo"])
	# Свежий мазок поверх зеркала поворачивает его без отдельного шага.
	# Команда поворота, напротив, отменяется. Пройдём через все диагонали.
	_drag(IDs.I.CHEST, [12])
	for i in 7:
		_step(["turn", 12])
	_step(["undo"])
	_step(["redo"])
	_drag(IDs.I.PRISM, [16])
	_drag(IDs.I.MIXER, [17])
	_drag(IDs.I.LEVER, [18])
	for x in [16, 17, 18]:
		_step(["turn", x])
	_step(["undo"])
	_step(["redo"])
	# Поворот сам завершает начатую установку. Шаги отменяются порознь.
	_step(["to", IDs.I.MIRROR, 19, 1, false, true])
	_step(["turn", 19])
	for action in ["undo", "undo", "redo", "redo"]:
		_step([action])
	_drag(IDs.I.CAT_BED, [11, 19, 11], 1, true)
	for action in ["undo", "redo", "undo"]:
		_step([action])


func _drag(item: int, xs: Array, size := 1, erase := false, end := "finish") -> void:
	for i in xs.size():
		_step(["to", item, xs[i], size, erase, i == 0])
	_step([end])


func _step(op: Array) -> void:
	var turned := false
	match op[0]:
		"to":
			_ed.quick[0] = _palette.from_pair(["item", op[1]])
			_ed.sizes[_ed.tool] = op[3]
			_ed._stroke_to(Vector2i(op[2], Y), op[4], op[5])
		"turn":
			turned = _ed.turn(Vector2i(op[1], Y))
		"put":
			var chest: Node = _world.machines.get(Vector2i(op[1], Y))
			if chest == null or chest.receive_item(op[2], op[3]) != 0:
				printerr("Не удалось наполнить сундук на шаге ", _steps.size())
				_ok = false
		"tile":
			_world.set_tile(op[1], Y, op[2])
		"water":
			_world.set_fluid(Vector2i(op[1], Y), op[2])
		"lava":
			_world.set_lava_level(Vector2i(op[1], Y), op[2])
		"finish":
			_ed._finish_stroke()
		"cancel":
			_ed._cancel_stroke()
		"undo":
			_ed.undo()
		"redo":
			_ed.redo()
	var machines: Array = []
	for x in WIDTH:
		var m: Node = _world.machines.get(Vector2i(x, Y))
		if m != null:
			machines.append(m.save_state())
	if _save._item_nodes() != _drops or _world.machines.size() != _before + machines.size():
		printerr("Добыча или постройка вне ряда на шаге ", _steps.size(), " ", op)
		_ok = false
	var i: int = Y * _world.W
	_steps.append({"op": op, "turned": turned, "machines": machines,
			"tiles": _world.tiles.slice(i, i + WIDTH), "fluid": _world.fluid.slice(i, i + WIDTH),
			"lava": _world.lava.slice(i, i + WIDTH), "undo": _ed._undo.size(), "redo": _ed._redo.size(),
			"strokes": _ed.strokes, "painted": _ed.painted, "erased": _ed.erased})
