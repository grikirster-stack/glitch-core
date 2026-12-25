extends SceneTree
## Эталон воды и лавы для ядра на Rust (ADR-037). В мирах до руин роем у водоёмов,
## ставим блоки, льём и черпаем воду, встречаем её с лавой, сохраняем и загружаем.
## После каждого такта жидкостей в файл идут отпечатки клеток, уровней и очередей.
## Rust повторяет действия из файла — engine/examples/verify_fluid.rs.
##
##   python3 -B tools/ci_tool.py res://tools/fluid_reference.gd --quit-after 2

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/fluid.bin"
## Видов действий и действий в одном мире.
const KINDS := 17
const ACTIONS := KINDS * 4
const FRAME := 1.0 / 60.0
## На этом порядке деление пополам в sort_custom вырождается, и движок
## досортировывает остаток пирамидой.
const WORST_ORDER := [0, 38, 2, 36, 4, 47, 6, 38, 8, 42, 10, 37, 12, 44, 14, 35, 16, 40, 18, 20, 45, 43,
	41, 39, 1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 34, 31, 32, 29, 30, 27, 28, 25, 26, 23,
	24, 21, 22, 33]

enum Op { END, TILE, WATER, POUR, SCOOP, LIFT, LAVA, FRAMES, FULL, FILL, RELOAD }

var world: Node
var file: FileAccess
var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write() else 1)


func _write() -> bool:
	world = root.get_node("World")
	# В режиме --script этот класс обращается к автозагрузкам, поэтому грузим его здесь.
	var biomes := load("res://scripts/world/biomes.gd")
	world.blind = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	file = FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	_solid_tiles()
	_sorted_arrays()
	var ticks := 0
	var spent := 0
	for seed_value in SEEDS:
		for k in biomes.ORDER.size():
			world.biome = biomes.ORDER[k]
			world._generate_terrain(seed_value)
			rng.seed = seed_value * 8 + k
			file.store_32(seed_value)
			file.store_8(k)
			_open_sea_floor()
			world._init_fluid_from_tiles()
			world._init_lava_from_tiles()
			world.explored.resize(world.W * world.H)   # без слоя тумана мир не загружается
			world._lava_timer = 0.0
			world.lava_ticks = 0
			world.lava_hisses = 0
			world.water_boiled = 0
			_play()
			ticks += world.fluid_ticks
			spent += world.fluid_tick_us
	var ok := file.get_error() == OK
	file.close()
	print("Вода и лава — %d миров, тактов воды %d, в среднем %.0f мкс на такт" % [
			SEEDS.size() * biomes.ORDER.size(), ticks, float(spent) / float(maxi(ticks, 1))])
	return ok


func _solid_tiles() -> void:
	var db := root.get_node("DB")
	file.store_8(IDs.T.size())
	for id in IDs.T.size():
		file.store_8(int(db.tile_solid(id)))


## Порядок равных ключей после sort_custom. На него опирается ведро.
func _sorted_arrays() -> void:
	var cases: Array = [WORST_ORDER]
	rng.seed = SEEDS[0]
	for size in [1, 2, 5, 15, 16, 17, 18, 24, 28, 33, 48, 64, 100, 257, 1000]:
		for kinds in [2, 5, 1000]:
			cases.append(range(size).map(func(_i: int) -> int: return rng.randi_range(0, kinds)))
	file.store_16(cases.size())
	for keys: Array in cases:
		var order: Array = range(keys.size())
		order.sort_custom(func(a: int, b: int) -> bool: return keys[a] < keys[b])
		file.store_16(keys.size())
		for key in keys:
			file.store_16(key)
		for i in order:
			file.store_16(i)


## Под несколькими водоёмами нет дна уже при создании мира: вода висит и ждёт пересчёта.
func _open_sea_floor() -> void:
	var cells := PackedInt32Array()
	for k in 4:
		var c := _find(IDs.T.WATER)
		while world.get_tile(c.x, c.y) == IDs.T.WATER:
			c.y += 1
		for y in range(c.y, mini(c.y + 3, world.H - 4)):
			cells.append(y * world.W + c.x)
			world.set_tile_raw(c.x, y, IDs.T.AIR)
	file.store_8(cells.size())
	for i in cells:
		file.store_32(i)


func _play() -> void:
	_frames(12)
	for step in ACTIONS:
		_act(step % KINDS)
		# Время от времени даём жидкостям успокоиться.
		_frames(120 if step % 10 == 9 else rng.randi_range(0, 20))
		if step == ACTIONS / 2:
			_full()
	if world.biome == "meadow":
		_sealed_tank()
	_full()
	file.store_8(Op.END)
	for value in [world.fluid_ticks, world.fluid_steps, world.fluid_scan_cells,
			world.lava_ticks, world.lava_hisses, world.water_boiled]:
		file.store_32(value)
	file.store_64(world.fluid_tick_us)


func _act(kind: int) -> void:
	var water := _find(IDs.T.WATER)
	var lava := _find(IDs.T.LAVA)
	var deep := Vector2i(rng.randi_range(30, world.W - 30), 137)
	match kind:
		0:   # Копаем рядом с водой.
			_dig(water + Vector2i(rng.randi_range(-3, 3), rng.randi_range(0, 4)))
		1:   # Шахта из-под водоёма, вода уходит вниз.
			for y in rng.randi_range(3, 9):
				_dig(water + Vector2i(0, y))
				_dig(water + Vector2i(1, y))
		2:   # Блок в воду.
			_tile(water, IDs.T.STONE)
		3:   # Воды в ведре больше, чем влезает в клетку.
			_bucket(Op.POUR, _above_ground(), rng.randi_range(1, 24))
		4:
			_bucket(Op.SCOOP, water, rng.randi_range(1, 24))
		5:
			_water(water + Vector2i(rng.randi_range(-2, 2), -1), rng.randi_range(0, 8))
		6:   # Взрыв поднимает воду и кладёт её на дно.
			_lift(water)
		7:   # Лаве открыли путь.
			_dig(lava + Vector2i(rng.randi_range(-2, 2), rng.randi_range(0, 2)))
		8:   # Вода на лаву.
			_dig(lava + Vector2i(0, -1))
			_bucket(Op.POUR, lava + Vector2i(0, -1), rng.randi_range(1, 30))
		9:
			var level := rng.randi_range(0, 5)
			_place(Op.LAVA, lava)
			file.store_8(level)
			world.set_lava_level(lava, level)
		10:   # Лава у воды и в воздухе над землёй.
			_tile(water + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1)), IDs.T.LAVA)
			_tile(_above_ground(), IDs.T.LAVA)
		11:
			_tile(_above_ground(), IDs.T.WATER)
		12:   # Широкий котлован под водоёмом: длинная гладь и берега.
			for x in rng.randi_range(6, 24):
				for y in range(1, 4):
					_dig(water + Vector2i(x, y))
		13:   # Проходимый, но не водяной тайл, и стена вровень с водой.
			_tile(water, IDs.T.TREE)
			_tile(_find(IDs.T.WATER), IDs.T.DIRT)
		14:   # Столб лавы в камне. Клетки над водой и под ней равноправны.
			var half: int = [2, 3, 12][rng.randi_range(0, 2)]
			_fill(Rect2i(deep.x - 3, deep.y - half - 2, 7, 2 * half + 5), IDs.T.STONE)
			_fill(Rect2i(deep.x, deep.y - half, rng.randi_range(1, 2), 2 * half + 1), IDs.T.LAVA)
			_dig(deep + Vector2i(-1, 0))
			_bucket(Op.POUR, deep + Vector2i(-1, 0), 8)
		15:   # Ход лавы уходит вниз и возвращается в свой ряд в двух клетках от воды.
			_fill(Rect2i(deep.x - 2, deep.y - 2, 7, 27), IDs.T.STONE)
			_fill(Rect2i(deep.x, deep.y, 1, 23), IDs.T.LAVA)
			_fill(Rect2i(deep.x + 1, deep.y + 22, 1, 1), IDs.T.LAVA)
			_fill(Rect2i(deep.x + 2, deep.y, 1, 23), IDs.T.LAVA)
			_dig(deep + Vector2i(0, -1))
			_bucket(Op.POUR, deep + Vector2i(0, -1), 8)
		16:   # Мир сохранили и открыли снова. Второй раз — старый файл без очереди.
			_reload(false)
			_frames(rng.randi_range(1, 20))
			_bucket(Op.POUR, water + Vector2i(0, -1), 16)
			_frames(3)
			_reload(true)


## Полный закрытый бак 120 × 70. Пустая клетка у крышки: из первого блока обход
## находит её на шаге 5999 из 6000, из второго не успевает, и вода пропадает.
func _sealed_tank() -> void:
	_fill(Rect2i(40, 92, 122, 72), IDs.T.STONE)
	_fill(Rect2i(41, 93, 120, 70), IDs.T.WATER)
	for block in [Vector2i(132, 99), Vector2i(103, 108)]:
		_dig(Vector2i(50, 93))
		_tile(block, IDs.T.STONE)
		_frames(15)


## Ближайшая по строкам клетка тайла после случайного места, иначе случайная клетка.
func _find(id: int) -> Vector2i:
	var from: int = rng.randi_range(0, world.W * world.H - 1)
	var i: int = world.tiles.find(id, from)
	if i < 0:
		i = world.tiles.find(id)
	if i < 0:
		i = from
	return Vector2i(i % world.W, i / world.W)


func _above_ground() -> Vector2i:
	var x: int = rng.randi_range(1, world.W - 2)
	return Vector2i(x, world.surface[x] - rng.randi_range(1, 4))


func _dig(c: Vector2i) -> void:
	if world.get_tile(c.x, c.y) != IDs.T.BEDROCK:
		_tile(c, IDs.T.AIR)


func _place(op: Op, c: Vector2i) -> void:
	file.store_8(op)
	file.store_16(c.x)
	file.store_16(c.y)


func _tile(c: Vector2i, id: int) -> void:
	if world.in_bounds(c.x, c.y):
		_place(Op.TILE, c)
		file.store_8(id)
		world.set_tile(c.x, c.y, id)


func _fill(area: Rect2i, id: int) -> void:
	_place(Op.FILL, area.position)
	file.store_8(area.size.x)
	file.store_8(area.size.y)
	file.store_8(id)
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			world.set_tile(x, y, id)


func _water(c: Vector2i, level: int) -> void:
	if world.in_bounds(c.x, c.y):
		_place(Op.WATER, c)
		file.store_8(level)
		world.set_fluid(c, level)


func _bucket(op: Op, c: Vector2i, amount: int) -> void:
	if world.in_bounds(c.x, c.y):
		_place(op, c)
		file.store_8(amount)
		file.store_8(world.pour_fluid(c, amount) if op == Op.POUR else world.scoop_fluid(c, amount))


func _lift(c: Vector2i) -> void:
	var cells: Dictionary[Vector2i, int] = {}
	var amount := 0
	for y in range(maxi(c.y - 1, 0), mini(c.y + 3, world.H)):
		for x in range(maxi(c.x - 3, 0), mini(c.x + 4, world.W)):
			var level: int = world.fluid_level(Vector2i(x, y))
			if level > 0:
				cells[Vector2i(x, y)] = level
				amount += level
	file.store_8(Op.LIFT)
	file.store_8(cells.size())
	for at in cells:
		file.store_32(at.y * world.W + at.x)
	world.lift_fluid(cells)
	for at in cells:
		if amount > 0:
			_water(at, mini(amount, 8))
			amount -= mini(amount, 8)


func _reload(forget_queue: bool) -> void:
	var state: Dictionary = world.save_state()
	if forget_queue:
		state["fluid_queue"] = PackedInt32Array()
	file.store_8(Op.RELOAD)
	file.store_8(int(forget_queue))
	file.store_double(state["fluid_timer"])
	if not world.load_state(state):
		printerr("SCRIPT ERROR: мир не загрузился из собственного сохранения")
	world._lava_timer = 0.0   # в новом запуске игры отсчёт начинается с нуля


## Кадры игры с её собственными таймерами. Отпечаток — после каждого такта жидкостей.
func _frames(count: int) -> void:
	file.store_8(Op.FRAMES)
	file.store_8(count)
	for i in count:
		var before: int = world.fluid_ticks + world.lava_ticks
		world._process(FRAME)
		var ticks: int = world.fluid_ticks + world.lava_ticks - before
		file.store_8(ticks)
		if ticks > 0:
			for data in [world.tiles, world.fluid, world.lava, world._fluid_queue, world._lava_queue]:
				file.store_32(hash(data) if not data.is_empty() else 0)


func _full() -> void:
	file.store_8(Op.FULL)
	for data in [world.tiles, world.fluid, world.lava]:
		file.store_buffer(data)
