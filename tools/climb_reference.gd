extends SceneTree
## Эталон для ядра на Rust (ADR-037): настоящий Player лезет по лианам, карнизам и крышам.
##
## В каждом мире котика ставят у дома или у лианы, и он прыгает, цепляется, висит, спрыгивает,
## идёт по скатам, а то и засыпает на карнизе. С санками, лыжами и доской он едет по снежным
## крышам. На пути лиан стоят блоки, у части лиан срублено дерево. В записи — клавиши и где котик
## оказался после каждого кадра.
## Сверяет engine/examples/verify_climb.rs.
##
##   python3 -B tools/engine_check.py climb

const OUTPUT := "res://engine/target/climb.bin"
const WORLDS := [["meadow", 31337], ["city", 31337], ["meadow", 12], ["snow", 3], ["mushroom", 7], ["mountains", 5],
	["forest", 31337], ["hell", 2], ["bones", 3], ["snow", 31337]]
const STARTS := 48
const TICKS := 160
const DT := 1.0 / 60.0
## Что у котика в лапе. По этим номерам снаряжение и записано.
const GEAR: Array[int] = [IDs.I.NONE, IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]
## Порядок бит — engine/src/hero.rs, Keys.
const KEYS: Array[Key] = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT]
## Клавиша, раз в сколько кадров её нажимают и раз в сколько отпускают.
const HABITS := [[KEY_A, 70, 25], [KEY_D, 70, 25], [KEY_W, 22, 40], [KEY_S, 50, 16], [KEY_SPACE, 60, 8], [KEY_SHIFT, 150, 60]]

var _rng := RandomNumberGenerator.new()
var _file: FileAccess
var _world: Node
var _ears: Node   # engine/tools/sound_spy.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = root.get_node("World")
	_world.blind = true
	_ears = load("res://engine/tools/sound_spy.gd").install(self, null)
	root.get_node("Game").set_process(false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	_file = FileAccess.open(OUTPUT, FileAccess.WRITE)
	for number: int in [WORLDS.size(), STARTS, TICKS]:
		_file.store_16(number)
	for place: Array in WORLDS:
		_rng.seed = hash(place)
		_build(place[0], place[1])
		for start in STARTS:
			_climb(_spot(start), start % 3 == 2)
	var ok := _file.get_error() == OK
	_file.close()
	print("Котик лазал %d кадров" % (WORLDS.size() * STARTS * TICKS))
	quit(0 if ok else 1)


## Мир, а поверх него — блоки на пути лиан и срубленные деревья.
func _build(biome: String, seed_value: int) -> void:
	load("res://scripts/core/save.gd")._clear_world_nodes()
	_world.biome = biome
	root.get_node("Game").voyage.home_seed = seed_value
	_world.generate(seed_value)
	# Рекордов здесь не ставят: фанфары табло — дело мира, их сверяет tools/ski_reference.gd.
	_world.cableway.rec_jump = [INF, ""]
	_world.cableway.rec_speed = [99999, ""]
	_file.store_pascal_string(biome)
	_file.store_64(seed_value)
	var felled := PackedInt32Array()
	for i: int in _world._liana_anchor:
		if _rng.randi_range(0, 3) == 0:
			_world._liana_anchor[i].alive = false
			felled.append(i)
	_file.store_16(felled.size())
	for i in felled:
		_file.store_16(i)
	var blocks := []
	for l: Vector3i in _world.lianas:
		if _rng.randi_range(0, 4) == 0:
			var tile: int = [IDs.T.PLANKS, IDs.T.AIRLOCK_OPEN, IDs.T.WATER, IDs.T.LEAVES][_rng.randi_range(0, 3)]
			blocks.append([l.x, l.y + _rng.randi_range(-1, l.z), tile])
	_file.store_16(blocks.size())
	for block: Array in blocks:
		_world.set_tile(block[0], block[1], block[2])
		_file.store_16(block[0])
		_file.store_16(block[1])
		_file.store_8(block[2])


## У уступа дома, у земли рядом с домом или у лианы.
func _spot(start: int) -> Vector2:
	if start % 2 == 0 and not _world.lianas.is_empty():
		var l: Vector3i = _world.lianas[_rng.randi_range(0, _world.lianas.size() - 1)]
		if start % 4 == 0:
			# Лианы деревни и двора — последние в списке.
			l = _world.lianas[_rng.randi_range(maxi(0, _world.lianas.size() - 9), _world.lianas.size() - 1)]
		return Vector2(l.x * 16 + 8, l.y * 16) + Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-20.0, l.z * 16.0 + 8.0))
	var house: Node2D = _world.village_houses[_rng.randi_range(0, _world.village_houses.size() - 1)]
	var lines: Array = house.ledges()
	if start % 4 == 1 or _world.biome == "snow":
		# Скаты: ходьба по ним — отдельное правило, а по снежным ещё и едут.
		var slopes := lines.filter(func(l: PackedVector2Array) -> bool: return _world.ledge_sloped(l))
		lines = lines if slopes.is_empty() else slopes
	var line: PackedVector2Array = lines[_rng.randi_range(0, lines.size() - 1)]
	var x := _rng.randf_range(line[0].x - 12.0, line[line.size() - 1].x + 12.0)
	var feet: float = house.line_y(line, x) - _rng.randf_range(-40.0, 30.0)
	return Vector2(x, minf(feet, house.floor_left.y) - 11.5)


func _climb(at: Vector2, touch: bool) -> void:
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	root.add_child(hero)
	hero.set_physics_process(false)
	root.get_node("Game").player = hero
	hero.global_position = at
	hero.auto_step = true
	_ears.hero = hero
	_ears.forget()
	if touch:
		hero.touch_input = {"keys": {}}
	var held := {}
	for key in KEYS:
		held[key] = _rng.randi_range(0, 3) == 0
	hero.test_input = {"keys": held, "mouse": Vector2.ZERO, "mouse_buttons": {}}
	var gear := GEAR[_rng.randi_range(0, 3)]
	if gear != IDs.I.NONE:
		hero.inv.slots[hero.inv.selected] = ItemStack.new(gear, 1)
	_file.store_8(int(touch))
	_file.store_8(GEAR.find(gear))
	_file.store_float(at.x)
	_file.store_float(at.y)
	for tick in TICKS:
		for habit: Array in HABITS:
			if _rng.randi_range(0, habit[2] if held[habit[0]] else habit[1]) == 0:
				held[habit[0]] = not held[habit[0]]
		if hero.hp < 400.0:
			hero.hp = 1000.0
		# Иногда котик засыпает прямо на карнизе: спящего уступ держит, но по-своему.
		if hero.sleeping and _rng.randi_range(0, 40) == 0:
			hero.wake_up(false)
		elif hero.on_ledge and not hero.sleeping and _rng.randi_range(0, 60) == 0:
			hero._begin_sleep(false)
		hero.fatigue = 50.0 if hero.sleeping else 0.0
		var bits := int(hero.sleeping) << KEYS.size()
		for i in KEYS.size():
			bits |= int(held[KEYS[i]]) << i
		_file.store_8(bits)
		_file.store_double(hero.hp)
		hero._physics_process(DT)
		for value: float in [hero.global_position.x, hero.global_position.y, hero.vel.x, hero.vel.y]:
			_file.store_float(value)
		_file.store_8(int(hero.on_ground) | int(hero.climbing) << 1 | int(hero.facing > 0) << 2 | int(hero.on_liana()) << 3
				| int(hero.on_ledge) << 4 | int(hero.on_slope) << 5 | int(hero._slope_snow) << 6 | int(hero.ride_gear() != 0) << 7)
		_file.store_double(hero.hp)
		var heard: PackedFloat64Array = _ears.take()
		_file.store_8(heard.size())
		_file.store_buffer(heard.to_byte_array())
	hero.free()
