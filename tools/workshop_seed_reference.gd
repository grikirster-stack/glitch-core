extends SceneTree
## Поле «номер мира» новой мастерской и полный круг кнопки выбора края.
## Случайный номер проверяем на месте. В запись идёт null, если нужен бросок.

const OUTPUT := "res://engine/target/workshop_seed.bin"
const INPUTS := [
	"", " ", "\r\n\t ", "\u001f",
	"0", "-0", "+0", "000000000000", " 4242 ", "\t+007\n", "000000000009",
	"99999", "100000", "2147483647", "2147483648", "4294967295", "4294967296",
	"999999999999", "+99999999999", "-99999999999", "-1", " -42 ", "+", "-",
	"++2", "+-3", "1.5", "0x10", "1e3", "1_000", "4 2", "−1", "１２３",
	"котик", "Котик", "КОТИК", " котик ", "Мур град", "Мур  град", "снег-42",
	"Ёжик", "Е\u0308жик", "АБВГДЕЁЖЗИЙК", "Mur", "mur", "猫🐾", "\u00a042\u00a0", "\u2002Мур",
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var slots: GDScript = load("res://scripts/core/creative_slots.gd")
	var biomes: GDScript = load("res://scripts/world/biomes.gd")
	var cases: Array = []
	for text: String in INPUTS:
		assert(text.length() <= 12)
		var number: Variant = slots.seed_from(text)
		if text.strip_edges().is_empty():
			if int(number) < 1 or int(number) > slots.SEED_MAX:
				printerr("Случайный номер мастерской вне диапазона: ", number)
				quit(1)
				return
			number = null
		cases.append({"text": text, "seed": number})
	var biome: String = biomes.MEADOW
	var cycle: Array = [biome]
	for _i in biomes.ORDER.size():
		biome = slots.next_biome(biome)
		cycle.append(biome)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не открыть ", OUTPUT, ": ", FileAccess.get_open_error())
		quit(1)
		return
	file.store_buffer(var_to_bytes({"cases": cases, "biomes": cycle}))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)
