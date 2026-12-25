extends SceneTree
## Движение героя для ядра на Rust (ADR-037): настоящий Player идёт по миру кадр за кадром.
##
## В engine/target/hero.bin лежат карты и записи: какие клавиши держал игрок, где после этого
## кадра оказался герой, с какой скоростью, сколько у него здоровья и воздуха. Восемь карт —
## рельеф краёв, остальные — полосы препятствий из всего, на чём герой ходит по-особому.
## engine/examples/verify_hero.rs проходит их заново и сравнивает каждый кадр до бита.
## Дома, лианы и постройки убраны: уступы, лазание и посадка на них — следующие части.

const OUTPUT := "res://engine/target/hero.bin"
const TICKS := 1500
const TRACKS := 24
const DT := 1.0 / 60.0
const SIZE := Vector2(12.0, 22.0)   # Player.SIZE
## Порядок бит — engine/src/hero.rs, Keys.
const KEYS: Array[Key] = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT]
## Из чего сложены полосы. Чаще всего — обычный камень.
const FLOORS: Array[int] = [IDs.T.STONE, IDs.T.STONE, IDs.T.GRASS, IDs.T.ICE, IDs.T.MUSH_CAP, IDs.T.RUBBER, IDs.T.SNOW,
		IDs.T.SNOW_HALF]
const FALL_DEEP := 40
const FALL_SHALLOW := 11
## Особые полосы: случайная почти не заводит героя туда, где работают эти правила.
const SPECIAL: Array[String] = ["flooded", "low_steps", "mushroom_cliffs", "buried"]
## Прогулка не заведёт героя внутрь горки и не разгонит до скорости лыж: ходы, луч копки и поиск
## свободного места спрашиваем ещё и напрямую, из случайных точек.
const QUESTION_MAPS := 10
const QUESTIONS := 3000

var _world: Node
var _rng := RandomNumberGenerator.new()
var _file: FileAccess


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = root.get_node("World")
	_world.blind = true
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
	var walks := biomes.size() + TRACKS + SPECIAL.size() * 2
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
		_track(FALL_DEEP if tough else FALL_SHALLOW)
		var start := Vector2i(8, 0)
		while not _world.is_solid_cell(start + Vector2i(0, 2)):
			start.y += 1
		_walk(start, tough, i % 4 >= 2)
	for i in SPECIAL.size() * 2:
		_rng.seed = 12345 + i
		_special(SPECIAL[i / 2])
		# Засыпанный герой ждёт полторы секунды и встаёт на поверхность.
		_walk(Vector2i(8, 60 if i / 2 < 3 else 67), true, i % 2 == 0, i / 2 == 2)
	_file.store_32(QUESTION_MAPS)
	_file.store_32(QUESTIONS)
	for i in QUESTION_MAPS:
		_rng.seed = 777 + i
		_track(FALL_DEEP)
		_questions()
	_file.close()
	print("Герой — %d прогулок по %d кадров, %d вопросов о клетках" % [walks, TICKS, QUESTION_MAPS * QUESTIONS])
	quit(0)


# ---------------------------------------------------------------- ПОЛОСА ПРЕПЯТСТВИЙ

## Пол с перепадами до deep клеток, сверху — потолки, стенки, бассейны, лава и горки.
func _track(deep: int) -> void:
	var tiles: PackedByteArray = _world.tiles
	tiles.fill(IDs.T.AIR)
	var top := 66
	var x := 0
	while x < _world.W:
		var length := _rng.randi_range(3, 14)
		var ground: int = FLOORS[_rng.randi_range(0, FLOORS.size() - 1)]
		var layers := _rng.randi_range(1, 4)
		var pool := _rng.randi_range(0, 9)
		for k in range(x, mini(x + length, _world.W)):
			for y in range(top, _world.H):
				tiles[y * _world.W + k] = ground if y < top + layers and (ground != IDs.T.SNOW_HALF or y == top) else IDs.T.STONE
			# Бассейн или лава между бортиками.
			if pool < 3 and k > x and k < x + length - 1:
				for y in range(top, top + 2 + layers * 2):
					tiles[y * _world.W + k] = IDs.T.LAVA if pool == 0 else IDs.T.WATER
		if pool >= 3:
			_obstacle(tiles, x, length, top)
		x += length
		if _rng.randi_range(0, 2) == 0:
			top = _ramp(tiles, x, top)
			x += 8
		else:
			top = clampi(top + _rng.randi_range(-3, 3), 66 - deep / 2, 66 + deep)
			if _rng.randi_range(0, 7) == 0:
				top = 66 + _rng.randi_range(-deep / 2, deep)
	_world.tiles = tiles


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
			_put(tiles, x, y, IDs.T.MUSH_CAP if top == 78 and y == top else IDs.T.STONE)
		if kind == "flooded":
			for y in range(56, 62):
				_put(tiles, x, y, IDs.T.WATER)
			_put(tiles, x, 55, IDs.T.STONE)
		elif kind == "low_steps":
			_put(tiles, x, 58 + _rng.randi_range(0, 1), IDs.T.STONE)
		elif kind == "mushroom_cliffs" and x % 24 == 23:
			# Из ямы наверх: лесенка, по которой котик залезает на присосках.
			for y in range(62, 78):
				_put(tiles, x, y, IDs.T.STONE)
	_world.tiles = tiles


## Стенка, ступенька, потолок, колодец из резины или открытая дверь.
func _obstacle(tiles: PackedByteArray, x: int, length: int, top: int) -> void:
	var at := x + _rng.randi_range(0, length - 1)
	var tile: int = [IDs.T.STONE, IDs.T.RUBBER, IDs.T.STONE, IDs.T.ICE][_rng.randi_range(0, 3)]
	match _rng.randi_range(0, 5):
		0:
			for y in _rng.randi_range(1, 7):
				_put(tiles, at, top - 1 - y, tile)
		1:
			_put(tiles, at, top - 1, tile)
		2:
			for k in length:
				_put(tiles, x + k, top - _rng.randi_range(2, 5), tile)
		3:
			for y in range(2, 14):
				_put(tiles, at, top - y, IDs.T.RUBBER)
				_put(tiles, at + 3, top - y, IDs.T.RUBBER)
		4:
			_put(tiles, at, top - 1, IDs.T.DOOR_OPEN)
			_put(tiles, at, top - 3, IDs.T.SNOW_HALF)


## Горка вверх или вниз из снега, иногда с полублоком на стыке. Возвращает новую высоту.
func _ramp(tiles: PackedByteArray, x: int, top: int) -> int:
	var up := _rng.randi_range(0, 1) == 1 and top > 40
	for k in 8:
		var y := top - 1 - k if up else top + k
		for row in range(y + 1, _world.H):
			_put(tiles, x + k, row, IDs.T.SNOW if row < y + 3 else IDs.T.STONE)
		_put(tiles, x + k, y, IDs.T.SNOW_RAMP_R if up else IDs.T.SNOW_RAMP_L)
		if _rng.randi_range(0, 9) == 0:
			_put(tiles, x + k, y, IDs.T.SNOW_HALF)
	return top - 8 if up else top + 8


func _put(tiles: PackedByteArray, x: int, y: int, tile: int) -> void:
	if x >= 0 and x < _world.W and y >= 0 and y < _world.H:
		tiles[y * _world.W + x] = tile


# ---------------------------------------------------------------- ПРОГУЛКА

## tough — здоровья с запасом: высоко падать можно, а гибель героя запускает другие правила.
## crouched — чаще зажато «вниз»: шляпка гриба тогда не подбрасывает.
func _walk(cell: Vector2i, tough: bool, touch: bool, crouched: bool = false) -> void:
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
		_file.store_8(bits)
		_file.store_double(hero.hp)
		hero._physics_process(DT)
		for value: float in [hero.global_position.x, hero.global_position.y, hero.vel.x, hero.vel.y]:
			_file.store_float(value)
		_file.store_8(int(hero.on_ground) | int(hero.climbing) << 1 | int(hero.facing > 0) << 2)
		_file.store_double(hero.hp)
		_file.store_double(hero.air)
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
		_put(tiles, at.x, at.y, [IDs.T.AIRLOCK_OPEN, IDs.T.TREE, IDs.T.FOLIAGE][n % 3])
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
