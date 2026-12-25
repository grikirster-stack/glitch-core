extends SceneTree
## Эталон поиска пути для ядра на Rust (ADR-037): World.astar.get_id_path на готовых мирах,
## между правками клеток. Равноценных дорог много, поэтому сверяется каждая клетка пути —
## engine/examples/verify_path.rs.
##
##     python3 -B tools/engine_check.py path

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/path.bin"
const QUERIES := 160

var world: Node
var rng := RandomNumberGenerator.new()
var spent := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write() else 1)


func _write() -> bool:
	world = root.get_node("World")
	# В режиме --script этот класс обращается к автозагрузкам, поэтому грузим его здесь.
	var biomes := load("res://scripts/world/biomes.gd")
	world.blind = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	var worlds := 0
	for seed_value in SEEDS:
		for biome in biomes.ORDER:
			world.biome = biome
			world.generate(seed_value)
			rng.seed = hash([seed_value, biome])
			var bytes := var_to_bytes({"seed": seed_value, "biome": biome, "queries": _queries()})
			file.store_32(bytes.size())
			file.store_buffer(bytes)
			worlds += 1
	var ok := file.get_error() == OK
	file.close()
	print("Поиск пути — %d миров, в среднем %.0f мкс на запрос" % [worlds, float(spent) / float(worlds * QUERIES)])
	return ok


func _queries() -> Array:
	var out := []
	for k in QUERIES:
		var query := {}
		if k % 4 == 3:
			query["edits"] = _edit()
		var from := _air()
		var to := from + Vector2i(rng.randi_range(-24, 24), rng.randi_range(-24, 24))
		match k % 8:
			0:   # Через полмира, часто дороги нет.
				to = _air()
			1:   # Цель в стене или за ней.
				to = Vector2i(rng.randi_range(0, world.W - 1), rng.randi_range(0, world.H - 1))
			2:   # Из стены, так начинает тень, которую засыпало.
				from = Vector2i(rng.randi_range(0, world.W - 1), rng.randi_range(0, world.H - 1))
				to = from + Vector2i(rng.randi_range(-9, 9), rng.randi_range(-9, 9))
			5:   # По небу над землёй: равноценных дорог больше всего.
				from = Vector2i(rng.randi_range(0, world.W - 1), rng.randi_range(0, 30))
				to = Vector2i(clampi(from.x + rng.randi_range(-60, 60), 0, world.W - 1), rng.randi_range(0, 40))
			6:   # Уже на месте: на воздухе и в стене.
				if k == 6:
					to = from
				elif k == 14:
					from = Vector2i(world.W / 2, world.H - 1)
					to = from
		to = Vector2i(clampi(to.x, 0, world.W - 1), clampi(to.y, 0, world.H - 1))
		var start := Time.get_ticks_usec()
		var path: Array[Vector2i] = world.astar.get_id_path(from, to)
		spent += Time.get_ticks_usec() - start
		var cells := PackedInt32Array()
		for c in path:
			cells.append(c.y * world.W + c.x)
		query["from"] = from
		query["to"] = to
		query["path"] = cells
		out.append(query)
	return out


## Игрок копает и строит: проходы открываются и закрываются.
func _edit() -> PackedInt32Array:
	var out := PackedInt32Array()
	var c := _air()
	for k in rng.randi_range(1, 40):
		var at := c + Vector2i(rng.randi_range(-6, 6), rng.randi_range(-6, 6))
		if at.x < 0 or at.y < 0 or at.x >= world.W or at.y >= world.H:
			continue
		var id: int = [IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.AIRLOCK, IDs.T.AIRLOCK_OPEN, IDs.T.DOOR_OPEN,
				IDs.T.WATER, IDs.T.SNOW_HALF][rng.randi_range(0, 7)]
		world.set_tile_raw(at.x, at.y, id)
		world._update_astar(at.x, at.y)
		out.append_array(PackedInt32Array([at.x, at.y, id]))
	return out


func _air() -> Vector2i:
	for k in 200:
		var c := Vector2i(rng.randi_range(0, world.W - 1), rng.randi_range(0, world.H - 1))
		if not world.astar.is_point_solid(c):
			return c
	return Vector2i(world.W / 2, 0)
