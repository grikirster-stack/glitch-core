extends SceneTree
## Сверка тумана войны по ADR-037. На каждом шаге записываем сигнал для миникарты,
## новые клетки в порядке открытия и счётчики. В конце — вся карта исследования.

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/exploration.bin"

var world: Node
var changed: Array[Rect2i] = []
var beam_key: Vector3i


class Hero extends RefCounted:
	var global_position: Vector2
	var facing: int
	var perks: int

	func holds_flashlight() -> bool:
		return true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write_maps() else 1)


func _write_maps() -> bool:
	world = root.get_node("World")
	world.blind = true
	world.explored_changed.connect(_on_changed)
	var biomes := load("res://scripts/world/biomes.gd")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	for seed_value in SEEDS:
		for biome in biomes.ORDER:
			world.biome = biome
			world._generate_terrain(seed_value)
			file.store_32(seed_value)
			file.store_pascal_string(biome)
			if not _write_route(file):
				printerr("Ошибка сверки тумана на сиде %d, биом %s" % [seed_value, biome])
				file.close()
				return false
			file.store_buffer(world.explored)
	var ok := file.get_error() == OK
	file.close()
	print("Туман войны — %d карт в %s" % [SEEDS.size() * biomes.ORDER.size(), OUTPUT])
	return ok


func _write_route(file: FileAccess) -> bool:
	# Чистая карта без стартового круга, двора и деревни.
	world.explored.resize(world.W * world.H)
	world.explored.fill(0)
	world.explore_cells = 0
	world.explore_calls = 0
	beam_key = Vector3i(-9999, -9999, 0)
	var top := Vector2i(137, world.surface[137] + 3)
	var cave := Vector2i(431, world.surface[431] + 4)
	var deep := Vector2i(227, world.surface[227] + 42)
	var beacon := Vector2i(509, 121)
	var route := [
		["beam", top, 1],
		["circle", top, Perks.B_EYES],
		["circle", top, 0],
		["circle", top + Vector2i.RIGHT, 0],
		["circle", cave, 0],
		["beam", cave, -1],
		["beam", cave, 1],
		["beam", cave, 1],
		["circle", deep, Perks.B_SPRING],
		["circle", deep, Perks.B_SPRING | Perks.B_EYES],
		["beam", deep, 0],
		["beam", deep, -1],
		["beam", Vector2i(world.W - 4, world.H - 2), 1],
		["circle", Vector2i(world.W - 1, world.H - 1), 0],
		["circle", Vector2i.ZERO, 0],
		["beam", Vector2i(2, 110), -1],
		["list", beacon, 0],
		["list", beacon, 0],
	]
	file.store_32(route.size())
	for step in route:
		if not _write_step(file, step[0], step[1], step[2]):
			printerr("Несогласованные данные открытия клеток на шаге ", step)
			return false
	return world.explore_cells == world.explored.count(1)


func _on_changed(rect: Rect2i) -> void:
	changed.append(rect)


func _write_step(file: FileAccess, op: String, c: Vector2i, arg: int) -> bool:
	changed.clear()
	# На поверхности beam_tick не вызывает reveal_cone и оставляет прошлый список.
	world.explore_new.clear()
	var before: int = world.explore_cells
	var hero := Hero.new()
	hero.global_position = world.cell_to_world(c)
	var radius := 0
	var count: int
	match op:
		"circle":
			hero.perks = arg
			radius = world.explore_radius_of(hero, c)
			count = world.reveal_around(c, radius)
		"beam":
			hero.facing = arg
			beam_key = world.beam_tick(hero, c, beam_key)
			count = world.explore_cells - before
		"list":
			count = world.reveal_cells([
				c, c + Vector2i(2, 1), c, Vector2i(-1, 0), Vector2i(world.W, world.H), c + Vector2i(-1, 2),
			])
		_:
			return false
	if count != world.explore_new.size() or before + count != world.explore_cells:
		return false
	if changed.size() != int(count > 0):
		return false
	var rect := Rect2i() if changed.is_empty() else changed[0]
	file.store_pascal_string(op)
	for value in [c.x, c.y, arg, radius, beam_key.z, count, world.explore_cells,
			rect.position.x, rect.position.y, rect.size.x, rect.size.y]:
		file.store_32(value)
	for index in world.explore_new:
		file.store_32(index)
	return true
