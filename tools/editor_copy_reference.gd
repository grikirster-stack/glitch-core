extends SceneTree
## Снимаем рамки прямо с карты. Rust откроет тот же мир через обычную
## запись игры. Между записью и съёмкой нет ни одного шага симуляции.

const OUTPUT := "res://engine/target/editor_copy.bin"
const SOURCE := Vector2i(4, 8)

var _world: Node
var _sketches: GDScript
var _cases: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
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
	game.voyage.reset()
	var save: GDScript = load("res://scripts/core/save.gd")
	_sketches = load("res://scripts/core/sketches.gd")
	_layers()
	_plants()
	if not _build():
		printerr("Не удалось собрать постройки для наброска")
		quit(1)
		return
	var data := {"save": save.encode(save.gather())}
	_frames()
	data["cases"] = _cases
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


func _layers() -> void:
	_world.set_tile(0, 0, IDs.T.CRYSTAL_BLOCK)
	_world.set_tile(_world.W - 1, 0, IDs.T.GLASS)
	_world.set_tile(0, _world.H - 1, IDs.T.STONE)
	_world.set_tile(_world.W - 1, _world.H - 1, IDs.T.STONE)
	_world.set_sheath(Vector2i(4, 3), _world.SHEATH_PLANK)
	_world.set_fluid(Vector2i(5, 3), 1)
	_world.set_fluid(Vector2i(6, 3), 8)
	_world.set_sheath(Vector2i(6, 3), _world.SHEATH_HOLLOW)
	_world.set_tile(7, 3, IDs.T.LAVA)
	_world.set_lava_level(Vector2i(7, 3), 3)
	_world.set_tile(8, 3, IDs.T.STONE)
	_world.set_sheath(Vector2i(8, 3), _world.SHEATH_BACK)
	_world.set_tile(9, 3, IDs.T.TERMINAL)
	_world.terminals.append(Vector2i(9, 3))
	_world.start_cell = Vector2i(10, 3)


func _plants() -> void:
	for x in [4, 9, 14, 19, 24]:
		_world.set_tile(x, 19, IDs.T.GRASS)
	var patch := PackedByteArray()
	patch.resize(Atelier.CELLS)
	patch[0] = 4
	patch[1] = 7
	var dna := Dna.with_coat(Dna.from_patch(patch), 3)
	_world.add_planted("sakura", 4, 19, 1.0, dna, "Рыжик")
	_world.add_planted("apple", 9, 19, 1.0)
	_world.add_planted("wheat", 14, 19, 1.0)
	var dead: Node = _world.add_planted("spruce", 19, 19, 1.0)
	dead.alive = false
	_world.add_planted("cow", 24, 19, 1.0)


func _build() -> bool:
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	# Намеренно ставим не по строкам. Для копии важен порядок World.machines.
	for spec in [["Mirror", 13], ["Chest", 4], ["Clockwork", 6], ["WormFeeder", 7],
			["Basket", 9], ["Chest", 15], ["CatBed", 17], ["KeeperPost", 19],
			["Pylon", 21], ["Pylon", 29]]:
		if not base.place_machine(spec[0], Vector2i(spec[1], 8)):
			return false
	var m: Dictionary = _world.machines
	var chest: Node = m[SOURCE]
	if chest.receive_item(IDs.I.COAL, 5) != 0:
		return false
	chest.owner_uid = 17
	chest.stash = true
	var clock: Node = m[Vector2i(6, 8)]
	clock.hold_id = IDs.I.COAL
	clock.hold_n = 1
	clock.hold_from = SOURCE
	var feeder: Node = m[Vector2i(7, 8)]
	feeder.supplier = SOURCE
	feeder.supplied_day = 3
	var basket: Node = m[Vector2i(9, 8)]
	basket.owner_uid = 17
	basket.owner_nick = "Рыжик"
	basket.worker = 2
	basket.skill = 1
	var mirror: Node = m[Vector2i(13, 8)]
	mirror.dir = 3
	mirror.placed_by = 17
	mirror.raid_stopped = true
	mirror.turn_free = true
	mirror.kept = true
	mirror.hp = 42.5
	m[Vector2i(15, 8)].permanent = true
	m[Vector2i(17, 8)].permanent = true
	var a := Vector2i(21, 8)
	var b := Vector2i(29, 8)
	var cable: Node = _world.cableway
	cable.link(a, b)
	if cable.add_cabin(a) != "":
		return false
	var cab: Dictionary = cable.cabin_on_line(a)
	cab["f"] = 0.5
	cab["cargo"] = [[IDs.I.COAL, 3, 17]]
	return true


func _frame(label: String, x: int, y: int, w: int, h: int) -> void:
	var result: Dictionary = _sketches.capture(Rect2i(x, y, w, h))
	_cases.append([label, [x, y, w, h], result])


func _frames() -> void:
	_frame("empty", 1, 1, 2, 2)
	_frame("zero", 0, 0, 0, 4)
	_frame("outside", -4, 0, 4, 1)
	_frame("upper_left", -3, -2, 4, 3)
	_frame("upper_right", _world.W - 1, -3, 7, 4)
	_frame("lower_right", _world.W - 1, _world.H - 1, 3, 2)
	_frame("edge", -2, _world.H - 2, 5, 8)
	# Предел проверяется после отсечения за краем.
	_frame("limit", -1, 0, 601, 20)
	_frame("too_large", 0, 0, 601, 20)
	_frame("back", 4, 3, 1, 1)
	_frame("film", 5, 3, 1, 1)
	_frame("layers", 3, 2, 9, 3)
	_frame("terminal", 9, 3, 1, 1)
	_frame("start", 10, 3, 1, 1)
	_frame("with_source", 3, 7, 5, 2)
	_frame("without_source", 5, 7, 3, 2)
	_frame("workplace", 9, 8, 1, 1)
	_frame("turn", 13, 8, 1, 1)
	_frame("cache", 15, 8, 1, 1)
	_frame("bed", 17, 8, 1, 1)
	_frame("keeper", 19, 8, 1, 1)
	_frame("rope", 20, 7, 10, 3)
	_frame("one_end", 20, 7, 9, 3)
	# Ствол внутри, а клетка земли может быть ровно за нижней границей.
	_frame("trunk", 4, 18, 1, 1)
	_frame("ground", 4, 19, 1, 1)
	_frame("grove", 3, 17, 24, 3)
	_frame("dead", 19, 18, 1, 1)
	_frame("animal", 24, 18, 1, 1)
	var camp: Vector2i = _world.camp_chest_cell
	_frame("camp", camp.x, camp.y, 1, 1)
	_frame("all", 2, 2, 28, 18)
