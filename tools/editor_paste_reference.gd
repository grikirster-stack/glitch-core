extends SceneTree
## Вставка набросков мастерской. Сначала сохраняем исходный мир, затем
## вызываем MapEditor.place_sketch без тиков. Образцы сняты за краем
## наблюдаемого участка, альбом живёт только в памяти этого процесса.

const OUTPUT := "res://engine/target/editor_paste.bin"
const WIDTH := 36
const HEIGHT := 28
const KEPT := Vector2i(9, 12)

var _world: Node
var _game: Node
var _ed: Node2D
var _palette: GDScript
var _sketches: GDScript
var _save: GDScript
var _album: Array = []
var _steps: Array = []
var _notes: Array = []
var _first: int
var _drops: Array
var _ok := true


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
	_save = load("res://scripts/core/save.gd")
	_palette = load("res://scripts/core/editor_palette.gd")
	_sketches = load("res://scripts/core/sketches.gd")
	if not _prepare():
		printerr("Не удалось подготовить образцы для вставки")
		quit(1)
		return
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	scene.add_child(hero)
	hero.set_physics_process(false)
	hero.global_position = _world.spawn_point
	_game.player = hero
	_first = _world.plants.size()
	_drops = _save._item_nodes()
	var mirrors: Array = []
	for s in _album:
		mirrors.append(_sketches.mirrored(s))
	var data := {"seed": _world.world_seed, "save": _save.encode(_save.gather()),
			"width": WIDTH, "height": HEIGHT, "first": _first, "sketches": _album, "mirrors": mirrors}
	# Настоящие pick и sketch_now видят эти три записи без чтения и записи профиля.
	var old_cache: Array = _sketches._cache
	var old_path: String = _sketches._cache_path
	_sketches._cache_path = _sketches.path()
	_sketches._cache = _album
	_ed = load("res://scripts/world/map_editor.gd").new()
	_ed._fill_quick([])
	_game.editing = true
	hero.set_editing(true)
	_ed.active = true
	# Как при входе в редактор. Мазок запоминает и вытесненную воду.
	_world.fluid_pushed = _ed._note_pushed
	_game.connect("notification", _hear)
	_play()
	_game.disconnect("notification", _hear)
	_world.fluid_pushed = Callable()
	_ed.active = false
	_game.editing = false
	_game.player = null
	_ed.free()
	hero.free()
	_sketches._cache = old_cache
	_sketches._cache_path = old_path
	if not _ok or _world.plants.size() == _first:
		printerr("Не удалось проверить вставку домов и растений")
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
	var base := load("res://scripts/machines/machine_base.gd")
	var plant := load("res://scripts/entities/plant.gd")
	var at := Vector2i(44, 8)
	for x in 10:
		_world.set_tile(at.x + x, at.y + 4, IDs.T.GRASS)
		_world.set_tile(at.x + x, at.y + 5, IDs.T.DIRT)
	for x in 6:
		_world.set_tile(at.x + x, at.y, IDs.T.GLASS)
	for y in range(1, 4):
		_world.set_tile(at.x, at.y + y, IDs.T.LOG)
		_world.set_tile(at.x + 5, at.y + y, IDs.T.LOG)
		for x in range(1, 5):
			_world.set_sheath(at + Vector2i(x, y), 1 if x < 3 else 2)
	_world.set_fluid(at + Vector2i(1, 3), 6)
	_world.set_fluid(at + Vector2i(3, 2), 1)
	_world.set_tile(at.x + 1, at.y + 1, IDs.T.LAVA)
	_world.set_lava_level(at + Vector2i(1, 1), 2)
	var box := at + Vector2i(2, 3)
	var mirror := at + Vector2i(4, 3)
	var lever := at + Vector2i(3, 1)
	if not base.place_machine("Chest", box) or not base.place_machine("Mirror", mirror) \
			or not base.place_machine("Lever", lever):
		return false
	if _world.machines[box].receive_item(IDs.I.COAL, 5) != 0:
		return false
	_world.machines[mirror].dir = 5
	_world.machines[lever].on = true
	var dna := Dna.from_patch(Atelier.guide_cells(0))
	_world.add_planted("apple", at.x + 7, at.y + 4, plant.BORN_GROWN, dna, "Рыжик")
	_game.note_planted()
	_world.add_planted("spruce", at.x + 9, at.y + 4, plant.BORN_GROWN)
	_game.note_planted()
	# Второй образец почти весь из воздуха. Третий захватил стволы, но не почву.
	_world.set_tile(58, 12, IDs.T.SNOW_RAMP_R)
	_world.set_sheath(Vector2i(61, 10), 3)
	for r in [Rect2i(at, Vector2i(10, 6)), Rect2i(58, 8, 7, 5), Rect2i(50, 8, 4, 4)]:
		var s: Dictionary = _sketches.capture(r)
		if s.is_empty():
			return false
		s["id"] = 101 + _album.size()
		s["title"] = ["Домик", "Горка", "Сад"][_album.size()]
		s["made"] = 1800000000
		_album.append(s)
	# Первая рамка покроет терминал, старт, рычаг и лаву.
	# Зеркало из домика совпадёт с защищённым сундуком.
	if not base.place_machine("Chest", KEPT) or not base.place_machine("Lever", Vector2i(6, 10)):
		return false
	_world.machines[KEPT].permanent = true
	_world.set_sheath(KEPT, 3)
	_world.set_tile(8, 13, IDs.T.STONE)
	_world.set_start(Vector2i(8, 12))
	_world.set_tile(11, 10, IDs.T.TERMINAL)
	_world.terminals.append(Vector2i(11, 10))
	_world.terminal_chapters[Vector2i(11, 10)] = 1
	_world.set_tile(7, 12, IDs.T.LAVA)
	_world.set_fluid(Vector2i(10, 10), 5)
	return _album[2]["plants"].size() == 2


func _play() -> void:
	_step(["open"])
	for c in [Vector2i(-8, 12), Vector2i(_world.W + 8, 12), Vector2i(10, -1), Vector2i(10, _world.H + 8)]:
		_step(["paste", 0, c, false])
	_step(["paste", 0, Vector2i(10, 14), false])
	_step(["put", Vector2i(7, 12), IDs.I.STONE, 7])
	_step(["undo"])
	_step(["redo"])
	_step(["paste", 0, Vector2i(24, 14), true])
	_step(["put", Vector2i(26, 12), IDs.I.COAL, 3])
	_step(["undo"])
	_step(["redo"])
	# Воздух удаляет постройки и дерево. Повтор без изменений не добавляет шаг.
	_step(["paste", 1, Vector2i(23, 13), false])
	_step(["paste", 1, Vector2i(23, 13), false])
	_step(["undo"])
	# Саду без земли некуда встать. Повтор доступен и после отказа.
	_step(["paste", 2, Vector2i(10, 22), false])
	_step(["redo"])
	_step(["paste", 0, Vector2i(10, 23), true])
	_step(["paste", 0, Vector2i(10, 23), false])
	_step(["undo"])
	_step(["redo"])
	# Слева и сверху часть рамки остаётся за миром.
	_step(["paste", 0, Vector2i(-1, 23), false])
	_step(["paste", 0, Vector2i(24, 2), true])
	_step(["paste", 0, Vector2i(31, 0), false])
	_step(["undo"])
	_step(["redo"])


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _step(op: Array) -> void:
	var n := 0
	_notes = []
	match op[0]:
		"paste":
			_ed.pick(_palette.sketch(_album[op[1]]["id"]))
			_ed.sketch_flip = op[3]
			_notes.clear()   # Подсказка при выборе кисти не относится к самой вставке.
			n = _ed.place_sketch(op[2])
		"put":
			var box: Node = _world.machines.get(op[1])
			if box == null or box.kind != "Chest" or box.receive_item(op[2], op[3]) != 0:
				printerr("Не удалось наполнить сундук на шаге ", _steps.size())
				_ok = false
		"undo":
			_ed.undo()
		"redo":
			_ed.redo()
	var machines: Array = []
	var terminals: Array = []
	for y in HEIGHT:
		for x in WIDTH:
			var c := Vector2i(x, y)
			var m: Node = _world.machines.get(c)
			if m != null:
				machines.append(m.save_state())
			if c in _world.terminals:
				terminals.append(c)
	var plants: Array = []
	for i in range(_first, _world.plants.size()):
		var p: Node2D = _world.plants[i]
		var g: Vector2i = _world.world_to_cell(p.home_pos)
		plants.append([p.kind, g.x, g.y, p.born, p.alive, _game.flora[i], p.dna, p.by])
	if _save._item_nodes() != _drops:
		printerr("После вставки выпали вещи на шаге ", _steps.size())
		_ok = false
	_steps.append({"op": op, "n": n, "notes": _notes, "start": _world.start_cell,
			"tiles": _crop(_world.tiles), "fluid": _crop(_world.fluid),
			"lava": _crop(_world.lava), "sheath": _crop(_world.sheath),
			"machines": machines, "plants": plants, "terminals": terminals,
			"undo": _ed._undo.size(), "redo": _ed._redo.size(), "strokes": _ed.strokes,
			"painted": _ed.painted, "erased": _ed.erased, "placed": _ed.sketches_placed})


func _crop(layer: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	for y in HEIGHT:
		var i: int = y * _world.W
		data.append_array(layer.slice(i, i + WIDTH))
	return data
