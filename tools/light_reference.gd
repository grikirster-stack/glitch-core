extends SceneTree
## Эталон света для ядра на Rust (ADR-037). Спрашиваем у игры, сколько света в клетках готового
## мира, потом меняем клетки, зажигаем и гасим машины и после каждого действия спрашиваем снова.
## Rust повторяет действия и сверяет ответы до бита — engine/examples/verify_light.rs.
##
##     python3 -B tools/engine_check.py light

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/light.bin"
const STEPS := 400
## Карту света снимаем с каждой седьмой клетки, так попадают все столбцы и ряды.
const STRIDE := 7
## Луч, терминал, фонарь, ровно чанк, чуть больше чанка, маяк и маяк с линзой.
const RADII := [10.0, 24.0, 40.0, 64.0, 106.0, 128.0, 128.5, 166.0, 286.0]
const POWERS := [0.25, 0.3, 0.7, 1.0, 1.5, 2.0, 4.0]
## Где спрашиваем после действия, клетки от его места.
const AROUND := [Vector2i(0, 0), Vector2i(3, 0), Vector2i(0, -4), Vector2i(-6, 5), Vector2i(9, 2)]

var world: Node
var rng := RandomNumberGenerator.new()
var glowing := PackedInt32Array()
var asked := 0
var spent := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write() else 1)


func _write() -> bool:
	world = root.get_node("World")
	var db := root.get_node("DB")
	# В режиме --script этот класс обращается к автозагрузкам, поэтому грузим его здесь.
	var biomes := load("res://scripts/world/biomes.gd")
	world.blind = true
	for id in IDs.T.size():
		if db.tile_light(id) > 0.0:
			glowing.append(id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	for seed_value in SEEDS:
		for biome in biomes.ORDER:
			world.biome = biome
			world.generate(seed_value)
			rng.seed = hash([seed_value, biome])
			var bytes := var_to_bytes({
				"seed": seed_value, "biome": biome,
				"start": _map(), "steps": _steps(), "end": _map(),
			})
			file.store_32(bytes.size())
			file.store_buffer(bytes)
	var ok := file.get_error() == OK
	file.close()
	print("Свет — %d миров, в среднем %.2f мкс на клетку карты" % [
			SEEDS.size() * biomes.ORDER.size(), float(spent) / float(asked)])
	return ok


func _map() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var start := Time.get_ticks_usec()
	for i in range(0, world.W * world.H, STRIDE):
		out.append(world.light_at(Vector2i(i % world.W, i / world.W)))
	spent += Time.get_ticks_usec() - start
	asked += out.size()
	return out


func _steps() -> Array:
	var steps := []
	var machines := []
	for k in STEPS:
		var c := _cell()
		var step := {}
		match rng.randi_range(0, 9):
			0, 1, 2, 3, 4, 5:
				# Меняем клетку так же, как World.set_tile, но без воды и лавы вокруг.
				var id: int = rng.randi_range(0, IDs.T.size() - 1)
				if rng.randf() < 0.6:
					id = glowing[rng.randi_range(0, glowing.size() - 1)]
				world.set_tile_raw(c.x, c.y, id)
				world._update_lights_around(c.x, c.y)
				step = {"tile": id}
			6, 7, 8:
				var at: Vector2 = world.cell_to_world(c)
				if rng.randf() < 0.5:
					at += Vector2(rng.randf_range(-8.0, 7.9), rng.randf_range(-8.0, 7.9))
				var radius: float = RADII[rng.randi_range(0, RADII.size() - 1)]
				var power: float = POWERS[rng.randi_range(0, POWERS.size() - 1)]
				machines.append(world.add_light_source(at, radius, power))
				step = {"add": PackedFloat64Array([at.x, at.y, radius, power])}
			9:
				if machines.is_empty():
					continue
				# Одну ручку иногда гасим дважды, второй раз ничего не случается.
				var i: int = rng.randi_range(0, machines.size() - 1)
				world.remove_light_source(machines[i])
				step = {"remove": i}
				c = world.world_to_cell(machines[i]["pos"])
		step["cell"] = c
		step["light"] = _answers(c)
		step["count"] = world.lights.size()
		if k % 8 == 0:
			var frame := Rect2(rng.randf_range(-200.0, 10240.0), rng.randf_range(-200.0, 2880.0),
					rng.randf_range(1.0, 900.0), rng.randf_range(1.0, 600.0))
			step["frame"] = PackedFloat64Array([frame.position.x, frame.position.y, frame.end.x, frame.end.y])
			step["near"] = _near(frame)
		steps.append(step)
	return steps


## Половина действий — у светящихся клеток, чтобы источники накладывались и гасли.
func _cell() -> Vector2i:
	var lit: Array = world._light_cells.keys()
	var c := Vector2i(rng.randi_range(0, world.W - 1), rng.randi_range(0, world.H - 1))
	if rng.randf() < 0.5 and not lit.is_empty():
		c = lit[rng.randi_range(0, lit.size() - 1)] + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2))
	elif rng.randf() < 0.1:
		c.x = [0, world.W - 1][rng.randi_range(0, 1)]
	return Vector2i(clampi(c.x, 0, world.W - 1), clampi(c.y, 0, world.H - 1))


func _answers(c: Vector2i) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for offset in AROUND:
		out.append(world.light_at(c + offset))
	for id in glowing:
		out.append(world.tile_light_near(c, id))
	return out


func _near(frame: Rect2) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for light in world.get_lights_near(frame):
		out.append_array(PackedFloat64Array([light["pos"].x, light["pos"].y, light["radius"], light["power"]]))
	return out
