extends SceneTree
## Эталон ADR-037 для сборки Rust. Каждый запуск получает актуальные байты из игры.
## В файл идут только промежуточные данные проверки, клиент их не читает.

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/terrain.bin"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write_maps() else 1)


func _write_maps() -> bool:
	var world := root.get_node("World")
	# В режиме --script класс Biomes может обратиться к World лишь после автозагрузок.
	var biomes := load("res://scripts/world/biomes.gd")
	world.blind = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	for seed_value in SEEDS:
		for biome in biomes.ORDER:
			world.biome = biome
			var rng: RandomNumberGenerator = world._generate_terrain(seed_value)
			file.store_32(seed_value)
			file.store_pascal_string(biome)
			file.store_64(rng.state)
			file.store_32(world.tree_spots.size())
			for x in world.tree_spots:
				file.store_16(x)
			for y in world.surface:
				file.store_8(y)
			file.store_buffer(world.tiles)
	var ok := file.get_error() == OK
	file.close()
	print("Рельеф до руин — %d карт в %s" % [SEEDS.size() * biomes.ORDER.size(), OUTPUT])
	return ok
