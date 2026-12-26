extends SceneTree
## Эталон декора для ядра на Rust (ADR-037): картинки всех видов и что растёт в каждой клетке
## восьми краёв — в новом мире и после правок клеток (scripts/world/decor.gd).
## Сверяет engine/examples/verify_decor.rs.
##
##   python3 -B tools/engine_check.py decor

const SEEDS := [31337, 4242]
const EDITS := 4000
const OUTPUT := "res://engine/target/decor.bin"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	var world: Node = root.get_node("World")
	var decor: GDScript = load("res://scripts/world/decor.gd")
	world.blind = true
	var pictures := PackedByteArray()
	for kind in decor.KINDS:
		for texture in decor.ALTS:
			pictures.append_array(decor.paint(kind, texture).get_data())
	var worlds: Array = []
	for seed_value: int in SEEDS:
		for biome: String in load("res://scripts/world/biomes.gd").ORDER:
			load("res://scripts/core/save.gd")._clear_world_nodes()
			world.biome = biome
			world.generate(seed_value)
			world.decor.build_all()
			var start: PackedByteArray = world.decor._code.duplicate()
			var edits := _edit(world, hash([seed_value, biome]))
			worlds.append({"seed": seed_value, "start": start, "edits": edits, "end": world.decor._code.duplicate()})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes({"pictures": pictures, "worlds": worlds}))
	var ok := file.get_error() == OK
	file.close()
	print("Декор — %d миров по %d правок" % [worlds.size(), EDITS])
	quit(0 if ok else 1)


## Меняет клетки рядом с декором: пол, потолок, стволы, листву и траву.
func _edit(world: Node, seed_value: int) -> PackedInt32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var grown := PackedInt32Array()
	for i in world.tiles.size():
		if world.decor._code[i] > 0:
			grown.append(i)
	var ids := [IDs.T.AIR, IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.GRASS, IDs.T.BEDROCK, IDs.T.IRON_ORE,
			IDs.T.PLANKS, IDs.T.MOSS, IDs.T.TREE, IDs.T.LEAVES, IDs.T.LEAVES]
	var edits := PackedInt32Array()
	# Дёрн срыт через клетку, а местами стоят свечники прошлых версий: ствол и шляпки над ним.
	for x in range(8, world.W - 8, 2):
		edits.append_array([x, world.surface[x], IDs.T.AIR])
	for _i in 80:
		var x := rng.randi_range(8, world.W - 9)
		var trunk := rng.randi_range(1, 4)
		for step in trunk + rng.randi_range(1, 7):
			edits.append_array([x, world.surface[x] - 1 - step, IDs.T.TREE if step < trunk else IDs.T.LEAVES])
	for _i in EDITS:
		var near := grown[rng.randi_range(0, grown.size() - 1)]
		var y: int = clampi(near / world.W + rng.randi_range(-3, 6), 0, world.H - 1)
		edits.append_array([near % world.W, y, ids[rng.randi_range(0, ids.size() - 1)]])
	for i in range(0, edits.size(), 3):
		world.set_tile(edits[i], edits[i + 1], edits[i + 2])
	return edits
