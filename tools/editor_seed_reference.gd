extends SceneTree
## Сеятель мастерской. Один редактор и одна последовательность случайных чисел
## на все проходы, включая отменённые. Между командами мир не тикает.

const OUTPUT := "res://engine/target/editor_seed.bin"
const WIDTH := 36
const HEIGHT := 28

var _game: Node
var _world: Node
var _ed: Node2D
var _palette: GDScript
var _first: int
var _steps: Array = []
var _note := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_game = root.get_node("Game")
	_game.creative = true
	_game.scenario_mode = true
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(31337)
	_game.voyage.reset()
	_game.voyage.home_seed = _world.world_seed
	if not _prepare():
		printerr("Не удалось подготовить грядки сеятеля")
		quit(1)
		return
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	scene.add_child(hero)
	hero.set_physics_process(false)
	hero.global_position = _world.spawn_point
	hero.nick = "Рыжик"
	hero.look = 3
	hero.set_chest(Atelier.guide_cells(0))
	_game.player = hero
	_first = _world.plants.size()
	var save: GDScript = load("res://scripts/core/save.gd")
	var dna := Dna.with_coat(hero.dna, Avatar.resolve(hero.look, Profile.Look.COLOR))
	var data := {"seed": _world.world_seed, "save": save.encode(save.gather()),
			"nick": hero.nick, "dna": dna, "width": WIDTH, "height": HEIGHT, "first": _first}
	_palette = load("res://scripts/core/editor_palette.gd")
	var editor: GDScript = load("res://scripts/world/map_editor.gd")
	_ed = editor.new()
	scene.add_child(_ed)  # Настоящий _ready задаёт сид сеятеля и быстрый ряд.
	_game.editing = true
	hero.set_editing(true)
	_ed.set_tool(editor.Tool.SEED)
	_ed.active = true
	_game.connect("notification", _hear)
	var played := _play()
	_game.disconnect("notification", _hear)
	_ed.active = false
	_game.editing = false
	_game.player = null
	_ed.free()
	hero.free()
	if not played or dna == Dna.NONE:
		printerr("Не удалось проверить посев руды и деревьев")
		quit(1)
		return
	data["steps"] = _steps
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(data))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _prepare() -> bool:
	# Камень до угла карты, справа чередуются четыре породы.
	var hosts := [IDs.T.STONE, IDs.T.DIRT, IDs.T.SAND, IDs.T.SANDSTONE]
	for y in 13:
		for x in 27:
			_world.set_tile(x, y, IDs.T.STONE if x < 13 else hosts[x % hosts.size()])
	_world.set_tile(7, 7, IDs.T.AIR)
	_world.set_tile(5, 6, IDs.T.GLASS)
	_world.set_tile(21, 1, IDs.T.IRON_ORE)
	_world.set_tile(19, 6, IDs.T.TERMINAL)
	_world.terminals.append(Vector2i(19, 6))
	_world.terminal_chapters[Vector2i(19, 6)] = 1
	# Два яруса. Над частью почвы тесно, одно место занял сундук.
	for x in range(2, 34):
		_world.set_tile(x, 18, IDs.T.GRASS)
		_world.set_tile(x, 24, IDs.T.DIRT)
	_world.set_tile(10, 15, IDs.T.STONE)
	_world.set_tile(11, 18, IDs.T.STONE)
	var base := load("res://scripts/machines/machine_base.gd")
	return base.place_machine("Chest", Vector2i(24, 23))


func _play() -> bool:
	var mid := Vector2i(6, 6)
	var coal: Dictionary = _palette.tile(IDs.T.COAL_ORE)
	var iron: Dictionary = _palette.tile(IDs.T.IRON_ORE)
	var copper: Dictionary = _palette.tile(IDs.T.COPPER_ORE)
	_record(["open"])
	_sow({}, mid, 7)
	_action("finish")
	# Повторный отказ за один мазок не должен выдавать новое сообщение.
	for brush in [_palette.tile(IDs.T.WATER), _palette.tile(IDs.T.LAVA), _palette.item(IDs.I.CHEST)]:
		_sow(brush, mid, 7)
		_sow(brush, mid, 7)
		_action("finish")
	_action("density")
	_action("density")
	for i in 5:
		_sow(coal, mid, 7)
	_sow(coal, mid, 7, true)
	_action("density")
	_sow(coal, mid, 7)
	_action("density")
	var ore := 0
	for i in 5:
		ore += _sow(coal, mid, 7)
	_action("finish")
	_action("undo")
	_action("redo")
	_sow(coal, mid, 7, true)
	_action("cancel")
	# Тот же блок и его снятие не расходуют случайные числа.
	_sow(iron, Vector2i(21, 1), 1)
	_sow(iron, Vector2i(21, 1), 1, true)
	_sow(_palette.tile(IDs.T.STONE), Vector2i(21, 1), 1, true)
	_action("finish")
	_sow(iron, Vector2i(20, 6), 9)
	_sow(_palette.tile(IDs.T.GRASS), Vector2i(20, 6), 5)
	_action("finish")
	_action("undo")
	_sow(copper, Vector2i.ZERO, 9)
	_sow(copper, Vector2i(-1, 0), 3)
	_action("cancel")
	_action("redo")
	_sow(copper, Vector2i.ZERO, 9)
	_action("finish")
	_action("undo")
	_action("redo")
	# Семена расходуют случайное число даже за краем карты и на камне.
	var sakura: Dictionary = _palette.seed_dna(IDs.I.SEED_SAKURA)
	var apple: Dictionary = _palette.item(IDs.I.SEED_APPLE)
	_sow(sakura, Vector2i.ZERO, 9)
	var trees := 0
	for i in 3:
		trees += _sow(sakura, Vector2i(9, 17), 9)
	_action("finish")
	_action("undo")
	_action("redo")
	var apples := 0
	for i in 3:
		apples += _sow(apple, Vector2i(9, 23), 9)
		apples += _sow(apple, Vector2i(24, 23), 9)
	_action("finish")
	# Правая кнопка с семечком стирает и стволы, и грунт, но за мазок
	# каждую клетку только раз. Отмена возвращает и плоды деревьев.
	_sow(apple, Vector2i(9, 20), 9, true)
	_sow(apple, Vector2i(9, 20), 9, true)
	_action("finish")
	_action("undo")
	_action("redo")
	_action("undo")
	_sow(sakura, Vector2i(25, 17), 9)
	_action("cancel")
	_action("redo")
	return ore > 0 and trees > 0 and apples > 0


func _hear(text: String, _color: Color) -> void:
	_note = text


func _sow(brush: Dictionary, cell: Vector2i, size: int, remove := false) -> int:
	_ed.quick[0] = brush
	_ed.sizes[_ed.tool] = size
	_note = ""
	var n: int = _ed.sow(cell, remove)
	_record(["sow", _palette.to_pair(brush), cell, size, remove], n)
	return n


func _action(op: String) -> void:
	_note = ""
	match op:
		"density": _ed.set_tool(_ed.tool)
		"finish": _ed._finish_stroke()
		"cancel": _ed._cancel_stroke()
		"undo": _ed.undo()
		"redo": _ed.redo()
	_record([op])


func _record(op: Array, n := 0) -> void:
	var tiles := PackedByteArray()
	for y in HEIGHT:
		var i: int = y * _world.W
		tiles.append_array(_world.tiles.slice(i, i + WIDTH))
	var plants: Array = []
	for i in range(_first, _world.plants.size()):
		var p: Node2D = _world.plants[i]
		var g: Vector2i = _world.world_to_cell(p.home_pos)
		plants.append([p.kind, g.x, g.y, p.born, p.alive, _game.flora[i], p.dna, p.by])
	_steps.append({"op": op, "n": n, "denied": _note if op[0] == "sow" else "",
			"note": _note if op[0] == "density" else "", "rng": _ed._rng.state,
			"density": _ed.density, "seeded": _ed.seeded, "strokes": _ed.strokes,
			"painted": _ed.painted, "erased": _ed.erased, "undo": _ed._undo.size(),
			"redo": _ed._redo.size(), "tiles": tiles, "plants": plants})
