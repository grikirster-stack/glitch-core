extends SceneTree
## Эталон разведки и тумана войны для ядра на Rust (ADR-037): что открыто в начале новой игры,
## что открывает герой кругом, фонариком и с макушки Большого дерева и как туман расступается
## вокруг него и дома (World._explore_tick, FogLayer). Сверяет engine/examples/verify_fog.rs.
##
##   python3 -B tools/engine_check.py fog

const SEEDS := [31337, 4242]
const STEPS := 400
## Карту записываем раз в столько шагов, число открытых клеток — каждый шаг.
const MAP_EVERY := 100
## На этом шаге Большое дерево исчезает.
const FELLED := 300
const OUTPUT := "res://engine/target/fog.bin"

var _world: Node
var _hero: Node2D
var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# В режиме --script эти классы обращаются к автозагрузкам, поэтому грузим их здесь.
	_world = root.get_node("World")
	_world.blind = true
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.set_physics_process(false)
	root.get_node("Game").player = _hero
	var save: GDScript = load("res://scripts/core/save.gd")
	var worlds: Array = []
	for seed_value: int in SEEDS:
		for biome: String in load("res://scripts/world/biomes.gd").ORDER:
			_rng.seed = hash([seed_value, biome])
			save._clear_world_nodes()
			_world.biome = biome
			_world.generate(seed_value)
			worlds.append({"seed": seed_value, "start": _world.explored.duplicate(), "walk": _walk()})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(worlds))
	var ok := file.get_error() == OK
	file.close()
	print("Туман — %d миров по %d шагов" % [worlds.size(), STEPS])
	quit(0 if ok else 1)


func _walk() -> Dictionary:
	var fog: Node2D = load("res://scripts/ui/fog_layer.gd").new()
	root.add_child(fog)
	_hero.inv.slots[0] = ItemStack.new(IDs.I.FLASHLIGHT, 1)
	_hero.inv.slots[1] = ItemStack.new()
	var steps := PackedFloat64Array()
	var maps: Array = []
	var felled := PackedInt32Array()
	for i in STEPS:
		if i == FELLED and _world.yard_stands():
			felled = load("res://scripts/world/home_yard.gd").drawing_cells(_world.beacon_cell, _world.W, _world.H)
			for cell in felled:
				_world.set_tile(cell % _world.W, cell / _world.W, IDs.T.AIR)
		_move()
		var seconds := _rng.randf_range(0.005, 0.05)
		_world._explore_tick()
		# Дом туман проверяет раз в полсекунды, радиус — когда герой сдвинулся. Здесь — каждый шаг.
		fog._home_wait = 0
		fog._hero = Vector2(INF, INF)
		fog._process(seconds)
		var home: Rect2 = fog.home_rect()
		steps.append_array([_hero.global_position.x, _hero.global_position.y, _hero.facing, _hero.inv.selected, _hero.perks,
				seconds, _world.explore_cells, fog._radius, fog.beam().x,
				home.position.x, home.position.y, home.end.x, home.end.y])
		if (i + 1) % MAP_EVERY == 0:
			maps.append(_world.explored.duplicate())
	fog.free()
	return {"steps": steps, "maps": maps, "felled": felled}


## Герой то идёт, то оказывается в другом месте: в глубине, у поверхности, на макушке дерева.
func _move() -> void:
	var at: Vector2 = _hero.global_position
	var x := _rng.randf_range(0.0, _world.W * 16.0 - 1.0)
	match _rng.randi_range(0, 11):
		0:
			at = Vector2(x, _rng.randf_range(0.0, _world.H * 16.0 - 1.0))
		1:
			at = Vector2(x, _world.surface[int(x) / 16] * 16.0 + _rng.randf_range(-80.0, 120.0))
		2:
			var camp: Vector2i = _world.beacon_cell
			at = Vector2(camp + Vector2i(_rng.randi_range(-4, 2), _rng.randi_range(-17, -14))) * 16.0 + Vector2(8, 8)
		_:
			at += Vector2(_rng.randf_range(-40.0, 40.0), _rng.randf_range(-24.0, 24.0))
	_hero.global_position = at.clamp(Vector2.ZERO, Vector2(_world.W * 16 - 1, _world.H * 16 - 1))
	_hero.facing = [-1, 1][_rng.randi_range(0, 1)]
	if _rng.randf() < 0.1:
		_hero.inv.selected = _rng.randi_range(0, 1)
	if _rng.randf() < 0.05:
		_hero.perks = _rng.randi() & 0xFF
