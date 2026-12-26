extends SceneTree
## Движение героя для ядра на Rust (ADR-037): настоящий Player идёт по миру кадр за кадром.
##
## В engine/target/hero.bin лежат карты и записи: какие клавиши держал игрок, где после этого
## кадра оказался герой, с какой скоростью, сколько у него здоровья и воздуха и что было слышно.
## Восемь карт — рельеф краёв, остальные — полосы препятствий из всего, на чём герой ходит
## по-особому, и снежные трассы, где он меняет санки на лыжи и доску. engine/examples/verify_hero.rs
## проходит их заново и сравнивает каждый кадр до бита.
## Дома, лианы и постройки убраны: уступы, лазание и посадка на них — следующие части.

const OUTPUT := "res://engine/target/hero.bin"
const TICKS := 1500
const TRACKS := 24
const PISTES := 12
const DT := 1.0 / 60.0
const SIZE := Vector2(12.0, 22.0)   # Player.SIZE
## Порядок бит — engine/src/hero.rs, Keys.
const KEYS: Array[Key] = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT]
## Что бывает в лапе у того, кто катается. По этим номерам снаряжение и записано.
const GEAR: Array[int] = [IDs.I.NONE, IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]
const FALL_DEEP := 40
const FALL_SHALLOW := 11
## Особые полосы: случайная почти не заводит героя туда, где работают эти правила.
const SPECIAL: Array[String] = ["flooded", "low_steps", "mushroom_cliffs", "buried"]
## Прогулка не заведёт героя внутрь горки и не разгонит до скорости лыж: ходы, луч копки и поиск
## свободного места спрашиваем ещё и напрямую, из случайных точек.
const QUESTION_MAPS := 10
const QUESTIONS := 3000

var _world: Node
var _track: RefCounted   # engine/tools/track.gd
var _ears: Node   # engine/tools/sound_spy.gd
var _rng := RandomNumberGenerator.new()
var _file: FileAccess


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = root.get_node("World")
	_track = load("res://engine/tools/track.gd").new(_world, _rng)
	_world.blind = true
	_ears = load("res://engine/tools/sound_spy.gd").install(self, null)
	load("res://scripts/core/profile.gd").write_jump_best(10000)   # рекорд батута — дело профиля, в ядре его нет
	_world.generate(31337)
	_world.village_houses.clear()
	_world.village_cell = Vector2i(-1, -1)
	_world.machines.clear()
	_world._liana_cells.clear()
	_world.beacon_cell = Vector2i(-1000, 0)   # под Большим деревом мягко падать, а дерева тут нет
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	_file = FileAccess.open(OUTPUT, FileAccess.WRITE)
	if _file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	var walks := biomes.size() + TRACKS + SPECIAL.size() * 2 + PISTES
	_file.store_32(walks)
	_file.store_32(TICKS)
	for i in biomes.size():
		_rng.seed = 4242 + i
		_world.biome = biomes[i]
		_world._generate_terrain(4242)
		var x := _rng.randi_range(60, 250)
		_walk(Vector2i(x, _world.surface[x] - 2), true, i % 2 == 1)
	for i in TRACKS:
		_rng.seed = 31337 + i
		var tough := i % 2 == 0
		_world.tiles = _track.build(FALL_DEEP if tough else FALL_SHALLOW)
		_walk(_track.start(), tough, i % 4 >= 2, false, i % 3 == 0)
	for i in SPECIAL.size() * 2:
		_rng.seed = 12345 + i
		_special(SPECIAL[i / 2])
		# Засыпанный герой ждёт полторы секунды и встаёт на поверхность.
		_walk(Vector2i(8, 60 if i / 2 < 3 else 67), true, i % 2 == 0, i / 2 == 2)
	for i in PISTES:
		_rng.seed = 999 + i
		_world.tiles = _track.piste()
		_walk(_track.start(), true, false, false, true)
	_file.store_32(QUESTION_MAPS)
	_file.store_32(QUESTIONS)
	for i in QUESTION_MAPS:
		_rng.seed = 777 + i
		_world.tiles = _track.build(FALL_DEEP)
		_questions()
	_file.close()
	print("Герой — %d прогулок по %d кадров, %d вопросов о клетках" % [walks, TICKS, QUESTION_MAPS * QUESTIONS])
	quit(0)


# ---------------------------------------------------------------- ОСОБЫЕ ПОЛОСЫ

## flooded — затопленный ход без воздуха, low_steps — ступеньки под низким потолком,
## mushroom_cliffs — обрывы в шестнадцать клеток на шляпки гриба, buried — ровная земля.
func _special(kind: String) -> void:
	var tiles: PackedByteArray = _world.tiles
	tiles.fill(IDs.T.AIR)
	for x: int in _world.W:
		var top := 62
		if kind == "low_steps":
			top = 62 - (x / 3) % 2
		elif kind == "mushroom_cliffs" and x % 24 >= 12:
			top = 78
		for y in range(top, _world.H):
			_track.put(tiles, x, y, IDs.T.MUSH_CAP if top == 78 and y == top else IDs.T.STONE)
		if kind == "flooded":
			for y in range(56, 62):
				_track.put(tiles, x, y, IDs.T.WATER)
			_track.put(tiles, x, 55, IDs.T.STONE)
		elif kind == "low_steps":
			_track.put(tiles, x, 58 + _rng.randi_range(0, 1), IDs.T.STONE)
		elif kind == "mushroom_cliffs" and x % 24 == 23:
			# Из ямы наверх: лесенка, по которой котик залезает на присосках.
			for y in range(62, 78):
				_track.put(tiles, x, y, IDs.T.STONE)
	_world.tiles = tiles


# ---------------------------------------------------------------- ПРОГУЛКА

## tough — здоровья с запасом: высоко падать можно, а гибель героя запускает другие правила.
## crouched — чаще зажато «вниз»: шляпка гриба тогда не подбрасывает.
## rides — в лапе санки, лыжи или доска, и он их меняет.
func _walk(cell: Vector2i, tough: bool, touch: bool, crouched: bool = false, rides: bool = false) -> void:
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	root.add_child(hero)
	hero.set_physics_process(false)
	root.get_node("Game").player = hero
	hero.global_position = _world.cell_to_world(cell)
	hero.auto_step = true
	if touch:
		hero.touch_input = {"keys": {}}
	var held := {}
	for key in KEYS:
		held[key] = false
	hero.test_input = {"keys": held, "mouse": Vector2.ZERO, "mouse_buttons": {}}
	_file.store_buffer(_world.tiles)
	_file.store_8(int(touch))
	_file.store_float(hero.global_position.x)
	_file.store_float(hero.global_position.y)
	for tick in TICKS:
		_play(held, tick, crouched)
		if hero.hp < (400.0 if tough else 60.0) or tick == 0:
			hero.hp = 1000.0 if tough else 100.0
		var bits := 0
		for i in KEYS.size():
			bits |= int(held[KEYS[i]]) << i
		if rides and (tick == 0 or _rng.randi_range(0, 90) == 0):
			var id := GEAR[_rng.randi_range(0, 3)]
			hero.inv.slots[hero.inv.selected] = ItemStack.new(id, 1) if id != IDs.I.NONE else ItemStack.new()
		_file.store_8(bits)
		_file.store_8(GEAR.find(hero.inv.selected_stack().id))
		_file.store_double(hero.hp)
		var before := [hero.ski_jumps, hero.ski_soft_landings]
		hero._physics_process(DT)
		for value: float in [hero.global_position.x, hero.global_position.y, hero.vel.x, hero.vel.y]:
			_file.store_float(value)
		_file.store_8(int(hero.on_ground) | int(hero.climbing) << 1 | int(hero.facing > 0) << 2
				| int(hero.ski_jumps > before[0]) << 3 | int(hero.ski_soft_landings > before[1]) << 4)
		_file.store_double(hero.hp)
		_file.store_double(hero.air)
		_file.store_8(GEAR.find(hero.ride_gear()))
		_file.store_double(hero.ski_trick / hero.SKI_FLIP_TIME if hero.tricking() else 0.0)
		var heard: PackedFloat64Array = _ears.take()
		_file.store_8(heard.size())
		_file.store_buffer(heard.to_byte_array())
	hero.free()


## Ввод живого игрока: чаще вправо, прыжки разной длины, бег и «вниз» — изредка.
func _play(held: Dictionary, tick: int, crouched: bool) -> void:
	if _rng.randi_range(0, 45) == 0 or tick == 20:
		var way := _rng.randi_range(0, 9)
		held[KEY_D] = way < 6
		held[KEY_A] = way >= 5 and way < 9
	for row: Array in [[KEY_SPACE, 14, 18], [KEY_W, 60, 12], [KEY_SHIFT, 150, 90], [KEY_S, 15 if crouched else 120, 60 if crouched else 15]]:
		var key: Key = row[0]
		if _rng.randi_range(0, row[2] if held[key] else row[1]) == 0:
			held[key] = not held[key]


# ---------------------------------------------------------------- ВОПРОСЫ О КЛЕТКАХ

func _questions() -> void:
	var tiles: PackedByteArray = _world.tiles
	# Шлюз — стена только для тени; листва и ствол — преграда только для копки.
	for n in 900:
		var at := _spot()
		_track.put(tiles, at.x, at.y, [IDs.T.AIRLOCK_OPEN, IDs.T.TREE, IDs.T.FOLIAGE][n % 3])
	_world.tiles = tiles
	for i in tiles.size():
		_world.fluid[i] = 8 if tiles[i] == IDs.T.WATER else 0
	for n in 400:
		_world.machines[_spot()] = null
	_file.store_buffer(tiles)
	_file.store_32(_world.machines.size())
	for at: Vector2i in _world.machines:
		_file.store_32(at.y * _world.W + at.x)
	for n in QUESTIONS:
		var at := _spot()
		var from := Vector2(at * _world.TILE) + Vector2(_rng.randf(), _rng.randf()) * 16.0
		var kind := _rng.randi_range(0, 3)
		_file.store_8(kind)
		_vector(from)
		match kind:
			0:   # ход вещи или тени
				var size: Vector2 = [Vector2(8, 8), Vector2(12, 22), Vector2(26, 14), Vector2(5, 30)][_rng.randi_range(0, 3)]
				var motion := Vector2(_rng.randf_range(-9.0, 9.0), _rng.randf_range(-9.0, 9.0))
				var phantom := _rng.randi_range(0, 1) == 1
				_vector(motion)
				_vector(size)
				_file.store_8(int(phantom))
				_moved(_world.move_body(from, motion, size, phantom))
			1:   # ход героя: пешком, на лыжах, прямо из горки
				var motion := Vector2([0.0, _rng.randf_range(-3.0, 3.0), _rng.randf_range(-9.0, 9.0)][_rng.randi_range(0, 2)],
						[0.0, _rng.randf_range(-2.0, 2.0), _rng.randf_range(-9.0, 9.0)][_rng.randi_range(0, 2)])
				var grounded := _rng.randi_range(0, 1) == 1
				_vector(motion)
				_file.store_8(int(grounded))
				_moved(_world.move_hero(from, motion, SIZE, grounded))
			2:   # луч взгляда или копки
				var to := from + Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-90.0, 90.0))
				if _rng.randi_range(0, 3) == 0:
					# Ровно по диагонали: луч идёт через углы клеток.
					from = Vector2(at * _world.TILE) + Vector2(8, 8)
					to = from + Vector2([-48, -32, 32, 48][_rng.randi_range(0, 3)], [-48, -32, 32, 48][_rng.randi_range(0, 3)])
				var machines := _rng.randi_range(0, 1) == 1
				var dig := _rng.randi_range(0, 1) == 1
				_vector(from)
				_vector(to)
				_file.store_8(int(machines) | int(dig) << 1)
				var hit: Vector2i = _world.first_solid_on_ray(from, to, machines, dig)
				_file.store_32(hit.x & 0xFFFFFFFF)
				_file.store_32(hit.y & 0xFFFFFFFF)
			3:   # куда переставить героя
				_vector(_world.free_spot(from, SIZE, 6))
	_world.machines.clear()


## Клетка у поверхности; изредка — за краем карты.
func _spot() -> Vector2i:
	var x := _rng.randi_range(-2, _world.W + 1) if _rng.randi_range(0, 9) == 0 else _rng.randi_range(0, _world.W - 1)
	var y := 0
	while y < _world.H - 1 and not _world.is_solid_cell(Vector2i(x, y)) and _world.get_tile(x, y) != IDs.T.WATER:
		y += 1
	return Vector2i(x, y + _rng.randi_range(-6, 4))


func _vector(value: Vector2) -> void:
	_file.store_float(value.x)
	_file.store_float(value.y)


func _moved(result: Dictionary) -> void:
	_vector(result["position"])
	_file.store_8(int(result["hit_x"]) | int(result["hit_y"]) << 1 | int(result["on_ground"]) << 2)
