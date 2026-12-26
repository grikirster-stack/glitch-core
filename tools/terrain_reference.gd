extends SceneTree
## Эталон ADR-037 для сборки Rust. Каждый запуск получает актуальные байты из игры.
## В файл идут только промежуточные данные проверки, клиент их не читает.

const SEEDS := [31337, 4242, 12345]
const TERRAIN_OUTPUT := "res://engine/target/terrain.bin"

var _biomes: GDScript
var _slots: GDScript
var _creative: GDScript
var _pack: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script классы игры обращаются к World только после автозагрузок.
	_biomes = load("res://scripts/world/biomes.gd")
	_slots = load("res://scripts/core/creative_slots.gd")
	_creative = load("res://scripts/core/creative.gd")
	_pack = load("res://scripts/world/world_pack.gd")
	var ok := _write_maps()
	_pack.clear()
	quit(0 if ok else 1)


func _select_canvas(world: Node, seed_value: int, biome: String, canvas: String) -> bool:
	var session: Dictionary = _slots.session(1, canvas, biome, seed_value)
	world.biome = session.get("biome", _biomes.MEADOW)
	var src: String = _creative.canvas_text(session.get("canvas", "world"), world.biome)
	var error: String = _pack.apply_text(src)
	if error != "" or _pack.active() != (canvas == "flat") or world.biome != biome:
		printerr("Не удалось выбрать холст ", canvas, " для ", biome, ": ", error)
		return false
	return true


func _write_maps() -> bool:
	var world := root.get_node("World")
	world.blind = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TERRAIN_OUTPUT.get_base_dir()))
	var file := FileAccess.open(TERRAIN_OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", TERRAIN_OUTPUT)
		return false
	var count := 0
	for seed_value in SEEDS:
		for canvas in _slots.CANVASES:
			for biome in _biomes.ORDER:
				if not _select_canvas(world, seed_value, biome, canvas):
					return false
				var rng: RandomNumberGenerator = world._generate_terrain(seed_value)
				file.store_32(seed_value)
				file.store_pascal_string(canvas)
				file.store_pascal_string(biome)
				file.store_64(rng.state)
				file.store_32(world.tree_spots.size())
				for x in world.tree_spots:
					file.store_16(x)
				for y in world.surface:
					file.store_8(y)
				file.store_buffer(world.tiles)
				count += 1
	var ok := file.get_error() == OK
	file.close()
	print("Рельеф до руин — %d карт в %s" % [count, TERRAIN_OUTPUT])
	return ok
