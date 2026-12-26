extends SceneTree
## Эталон для ядра на Rust (ADR-037): куда попадёт палец на телефоне.
##
## В каждом мире котика ставят на землю, под землю и к постройкам, рядом с ним — тени и ниндзя, а в
## лапу дают блок, постройку, ведро или звёздочку. Палец касается точек вокруг него: рядом, за стеной
## и дальше, чем достают лапы. Настоящий TouchControls отвечает, что он копнёт или ударит
## (dig_target) и куда поставит (place_target). А GamePad — куда смотрит правый стик геймпада (aim).
## Сверяет engine/examples/verify_touch.rs.
##
##   python3 -B tools/engine_check.py touch

const OUTPUT := "res://engine/target/touch.bin"
const WORLDS := [["meadow", 31337], ["city", 31337], ["snow", 4242], ["mushroom", 12345], ["mountains", 5], ["hell", 2]]
const SPOTS := 60
const TAPS := 32
## Столько раз на каждом месте наклоняют стик.
const TILTS := 12
## Палец — не дальше стольких точек от котика: лапы достают на 89,6.
const AWAY := 130.0
const BUILDINGS: Array[String] = ["Lever", "Mirror", "Chest", "SignalLamp", "Prism", "Burner", "Sensor"]
const HELD: Array[int] = [IDs.I.NONE, IDs.I.STONE, IDs.I.LEVER, IDs.I.PLANK_WALL, IDs.I.BUCKET, IDs.I.BUCKET_WATER,
	IDs.I.FLASK, IDs.I.SHAPER, IDs.I.GONDOLA, IDs.I.NINJA_STAR, IDs.I.APPLE, IDs.I.SEED_APPLE]
## Чем станет клетка у котика: воздух, вода, лава, снег и порода.
const PATCH: Array[int] = [IDs.T.AIR, IDs.T.AIR, IDs.T.WATER, IDs.T.LAVA, IDs.T.SNOW, IDs.T.STONE, IDs.T.BEDROCK,
	IDs.T.LEAVES]
## Что нашёл палец, — порядок Goal из engine/src/world/aim.rs. Последнее — ничего.
enum Goal { CELL, FOE, PLANT, NOTHING }

var _rng := RandomNumberGenerator.new()
var _file: FileAccess
var _world: Node
var _hero: Node2D
var _touch: CanvasLayer
var _found := [0, 0, 0, 0]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = root.get_node("World")
	_world.blind = true
	root.get_node("Game").set_process(false)
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.set_process(false)
	root.get_node("Game").player = _hero
	_touch = load("res://scripts/ui/touch_controls.gd").new()
	root.add_child(_touch)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	_file = FileAccess.open(OUTPUT, FileAccess.WRITE)
	for number: int in [WORLDS.size(), SPOTS, TAPS, TILTS]:
		_file.store_16(number)
	for place: Array in WORLDS:
		_rng.seed = hash(place)
		_build(place[0], place[1])
		for spot in SPOTS:
			_stand(spot)
			for tap in TAPS:
				_tap()
			for tilt in TILTS:
				_tilt()
	var ok := _file.get_error() == OK
	_file.close()
	print("Палец: клеток %d, врагов %d, растений %d, мимо %d" % _found)
	quit(0 if ok else 1)


func _build(biome: String, seed_value: int) -> void:
	load("res://scripts/core/save.gd")._clear_world_nodes()
	_world.biome = biome
	root.get_node("Game").voyage.home_seed = seed_value
	root.get_node("Game").game_time = 0.0
	_world.generate(seed_value)
	_file.store_pascal_string(biome)
	_file.store_64(seed_value)


## Котик стоит на земле, на дне пещеры или у растения. Вокруг меняются клетки, встают постройки
## и появляются враги.
func _stand(spot: int) -> void:
	var c := Vector2i(_rng.randi_range(12, _world.W - 13), 4)
	if spot % 3 == 1 and not _world.plants.is_empty():
		var plant: Node2D = _world.plants[_rng.randi_range(0, _world.plants.size() - 1)]
		c = _world.world_to_cell(plant.global_position) + Vector2i(_rng.randi_range(-4, 4), -4)
	elif spot % 3 == 2:
		c.y = _rng.randi_range(60, _world.H - 20)
	while c.y < _world.H - 12 and (_world.is_solid_cell(c) or not _world.is_solid_cell(c + Vector2i(0, 1))):
		c.y += 1
	_hero.global_position = Vector2(c.x * 16 + _rng.randf_range(2.0, 14.0), (c.y + 1) * 16 - 11)
	_vector(_hero.global_position)
	var patches := []
	for i in _rng.randi_range(0, 10):
		var at := c + Vector2i(_rng.randi_range(-5, 5), _rng.randi_range(-5, 5))
		if not _world.machines.has(at) and _world.in_bounds(at.x, at.y):
			patches.append([at, PATCH[_rng.randi_range(0, PATCH.size() - 1)]])
	_file.store_8(patches.size())
	for patch: Array in patches:
		_world.set_tile(patch[0].x, patch[0].y, patch[1])
		_cell(patch[0])
		_file.store_8(patch[1])
	var built := []
	for i in _rng.randi_range(0, 4):
		var at := c + Vector2i(_rng.randi_range(-5, 5), _rng.randi_range(-3, 3))
		var kind := _rng.randi_range(0, BUILDINGS.size() - 1)
		if load("res://scripts/machines/machine_base.gd").place_machine(BUILDINGS[kind], at):
			built.append([kind, at])
	_file.store_8(built.size())
	for building: Array in built:
		_file.store_8(building[0])
		_cell(building[1])
	for group: String in ["phantom", "ninja"]:
		for old in get_nodes_in_group(group):
			old.free()
		var many := maxi(0, _rng.randi_range(-3, 2))
		_file.store_8(many)
		for i in many:
			var mob: Node2D = load("res://scripts/entities/cat_mob.gd").new()
			mob.add_to_group(group)
			root.add_child(mob)
			mob.global_position = _hero.global_position + _around(110.0)
			_vector(mob.global_position)


func _tap() -> void:
	var held := HELD[_rng.randi_range(0, HELD.size() - 1)]
	_hero.inv.slots[_hero.inv.selected] = ItemStack.new(held, 0 if held == IDs.I.NONE else 1)
	var tap := _hero.global_position + _around(AWAY)
	var loose := _rng.randi_range(0, 2) > 0
	_file.store_16(held)
	_vector(tap)
	_file.store_8(int(loose))
	_answer(_touch.dig_target(_hero, tap, loose))
	_answer(_touch.place_target(_hero, tap))


## Стик наклонили, а курок удара держат или нет. Кнопки и оси — настоящими событиями геймпада.
func _tilt() -> void:
	var stick := Vector2.from_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.0, 1.0)
	var strikes := _rng.randi_range(0, 1) == 1
	_hero.facing = 1 if _rng.randi_range(0, 1) == 1 else -1
	for axis: Array in [[JOY_AXIS_RIGHT_X, stick.x], [JOY_AXIS_RIGHT_Y, stick.y],
			[JOY_AXIS_TRIGGER_RIGHT, 1.0 if strikes else 0.0]]:
		var motion := InputEventJoypadMotion.new()
		motion.axis = axis[0]
		motion.axis_value = axis[1]
		Input.parse_input_event(motion)
	Input.flush_buffered_events()
	GamePad._frame = -1
	_vector(stick)
	_file.store_8(int(strikes))
	_file.store_8(int(_hero.facing > 0))
	_vector(GamePad.aim(_hero.global_position, _hero.facing))


func _around(reach: float) -> Vector2:
	return Vector2.from_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.0, reach)


func _answer(target: Dictionary) -> void:
	var goal := Goal.NOTHING if target.is_empty() else Goal.CELL
	if target.has("foe"):
		goal = Goal.FOE
	elif target.has("plant"):
		goal = Goal.PLANT
	_found[[0, 1, 2, 3][goal]] += 1
	_file.store_8(goal)
	if goal == Goal.NOTHING:
		return
	_cell(target["cell"])
	_vector(target["point"])
	if goal == Goal.PLANT:
		_file.store_16(_world.plants.find(target["plant"]))


func _cell(at: Vector2i) -> void:
	_file.store_32(at.x & 0xFFFFFFFF)
	_file.store_32(at.y & 0xFFFFFFFF)


func _vector(value: Vector2) -> void:
	_file.store_float(value.x)
	_file.store_float(value.y)
