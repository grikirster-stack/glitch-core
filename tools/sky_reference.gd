extends SceneTree
## Эталон неба для ядра на Rust (ADR-037): силуэты далей, задняя стена, цвета и солнце
## SkyBackdrop во всех краях, под своим небом Космосклона и в случайные часы, цвета, которые светятся
## ночью (Emission).
## Сверяет engine/examples/verify_sky.rs.
##
##   python3 -B tools/engine_check.py sky

const OUTPUT := "res://engine/target/sky.bin"
const HOURS := 200
const SIZES: Array[Vector2] = [Vector2(640, 360), Vector2(533, 300), Vector2(300, 650)]
## Что шейдер получает от SkyBackdrop, в том же порядке, что Hour на Rust.
const COLORS := ["sky_top", "sky_hor", "far1", "far_alt", "far2", "mid1", "mid2"]
const WALLS := ["wall0", "wall0d", "wall1", "wall1d", "wall2", "wall2d"]

var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var backdrop: GDScript = load("res://scripts/ui/sky_backdrop.gd")
	world.blind = true
	world.generate(31337)
	var lands: Array = []
	var pack: GDScript = load("res://scripts/world/world_pack.gd")
	var resort := FileAccess.get_file_as_string("res://worlds/kosmosklon.json")
	var skies: Array = load("res://scripts/world/biomes.gd").ORDER.map(func(biome: String) -> Array: return [biome, ""])
	for case: Array in skies + [["snow", resort]]:
		var biome: String = case[0]
		pack.apply_text(case[1])
		_rng.seed = hash(biome)
		world.biome = biome
		var sky = backdrop.new()
		root.add_child(sky)
		var walls := PackedFloat32Array()
		for name: String in WALLS:
			walls.append_array(_floats(sky._mat.get_shader_parameter(name)))
		var hours: Array = []
		for i in HOURS:
			hours.append(_hour(sky, game))
		lands.append({"far": sky._bake_far(biome).get_data(), "middle": sky._bake_mid(biome).get_data(),
				"walls": walls, "hours": hours, "biome": biome, "pack": pack.text})
		sky.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	var glow := PackedFloat32Array()
	for color: Color in load("res://scripts/ui/emission.gd").glow_colors():
		glow.append_array([color.r, color.g, color.b])
	file.store_buffer(var_to_bytes({"glow": glow, "lands": lands}))
	var ok := file.get_error() == OK
	file.close()
	print("Небо — %d видов по %d часов" % [lands.size(), HOURS])
	quit(0 if ok else 1)


## Время суток, кадр и всё, что небо отдало шейдеру.
func _hour(sky, game: Node) -> Array:
	game.time_of_day = _rng.randf()
	var size: Vector2 = SIZES[_rng.randi_range(0, SIZES.size() - 1)]
	sky._view.size = size
	sky._zoom = 1.0
	sky._key = PackedInt32Array()
	sky._update_phase()
	var sent := PackedFloat32Array()
	for name: String in ["phase", "amb"] + COLORS + ["sun", "sun_a", "night_t"]:
		sent.append_array(_floats(sky._mat.get_shader_parameter(name)))
	return [game.time_of_day, Vector2i(size), sent]


func _floats(value: Variant) -> PackedFloat32Array:
	if value is Vector3:
		return [value.x, value.y, value.z]
	if value is Vector2:
		return [value.x, value.y]
	return [value]
