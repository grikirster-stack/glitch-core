extends SceneTree
## Подарки фонтана желаний (VillageFountain.wish_gift): что крылатая кошка дарит за цветок в разных
## мирах, днях и краях. Запуск: python3 -B tools/engine_check.py fountain

const OUTPUT := "res://engine/target/fountain.bin"
const SEEDS := [31337, 4242, 12345, -5, 9007199254740993]
const DAYS := 40


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fountain: GDScript = load("res://scripts/entities/village_fountain.gd")
	var biomes: GDScript = load("res://scripts/world/biomes.gd")
	# Котика узнают по нику, а без ника — по номеру.
	var cats := [1, 2, 3, hash("Мурзик"), hash("Пушок"), hash("cat")]
	var wishes := []
	for seed_value: int in SEEDS:
		for day in range(1, DAYS + 1):
			for who: int in cats:
				var biome: String = biomes.ORDER[wishes.size() % biomes.ORDER.size()]
				var gift: Array = fountain.wish_gift(seed_value, day, who, biome)
				wishes.append([seed_value, day, who, biome, gift[0], gift[1]])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не открыть ", OUTPUT, ": ", FileAccess.get_open_error())
		quit(1)
		return
	file.store_buffer(var_to_bytes(wishes))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)
