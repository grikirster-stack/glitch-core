extends SceneTree
## Копка и стройка для ядра на Rust (ADR-037): настоящий Player работает лапами кадр за кадром.
##
## В engine/target/paws.bin лежат карты, рюкзаки и кадры: клавиши, курсор и кнопки мыши, а после
## кадра — где герой, что он копает, что выпало, почему отказано, и отпечатки рюкзака и мира.
## engine/examples/verify_paws.rs повторяет работу и сравнивает каждый кадр. Врагов, растений и
## настоящих построек на картах нет, клетки под постройками заняты пустышками.

const OUTPUT := "res://engine/target/paws.bin"
const MAPS := 24
const WORKSHOP_SEEDS := [31337, 4242, 12345, 31338, 4243, 12346, 31339, 4244]
const STAND := Vector2i(8, 42)
const TICKS := 1200
const DT := 1.0 / 60.0
## Порядок бит — engine/examples/verify_paws.rs.
const KEYS: Array[Key] = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT]
## Что лежит в хотбаре: вода, снег с обшивкой, еда. Остальное — любые блоки.
const WATER: Array[int] = [IDs.I.BUCKET, IDs.I.BUCKET_WATER, IDs.I.FLASK]
const SNOW: Array[int] = [IDs.I.SHAPER, IDs.I.SNOW, IDs.I.SHEATH, IDs.I.PLANK_WALL, IDs.I.BARK_HOLLOW]
const FOOD: Array[int] = [IDs.I.APPLE, IDs.I.CHERRY, IDs.I.PIE]
const SOFT: Array[int] = [IDs.T.DIRT, IDs.T.SAND, IDs.T.GRASS, IDs.T.SNOW, IDs.T.LEAVES]
const DRIFT: Array[int] = [IDs.T.SNOW, IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF]
## Отказы словами игры — по порядку Refusal из engine/src/paws.rs.
const REFUSALS: Array = [["Далеко"], ["Занято"], ["Пересекается с героем"],
		["Это фундамент Мурграда — копать нельзя, а то домики и котики повиснут!",
		"Этот свечник держит лиану к островку звездочёта — его не рубят!"],
		["Здесь хозяйство соседа по ярмарке."],
		["Решётку ставят на вентиляцию."],
		["Шейпер лепит только снег: снежный блок, горку, полублок (снег копают в краю «Снег»)"],
		["Ведром черпают воду: наведи на воду.", "Склянку наполняют водой: наведи на воду."],
		["Лаву ведром не зачерпнуть: горячо! Её остужает вода — вылей на лаву полное ведро.",
		"Лаву в склянку не набрать: горячо! Набери воды — и брось склянку на лаву."],
		["Воды тут на донышке — ведро не набрать.", "Воды тут на донышке — склянку не набрать."],
		["Сюда воду не вылить: клетка занята."], ["Котик сыт — здоровье полное"]]

var _world: Node
var _game: Node
var _db: Node
var _track: RefCounted   # engine/tools/track.gd
var _blocks: Array[int] = []
var _drop_script: GDScript
var _said := PackedByteArray()
var _rng := RandomNumberGenerator.new()
var _file: FileAccess
## Куда смотрит курсор: точка мира, её сдвиг за кадр и сколько кадров осталось.
var _aim := Vector2.ZERO
var _drag := Vector2.ZERO
var _aim_left := 0
var _works := false
var _spent := 0   # микросекунд на кадры героя


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = root.get_node("World")
	_game = root.get_node("Game")
	_track = load("res://engine/tools/track.gd").new(_world, _rng)
	_drop_script = load("res://scripts/entities/item_entity.gd")
	_game.connect("notification", _heard)
	_db = root.get_node("DB")
	for id: int in _db.item_defs:
		var place: String = _db.item_place(id)
		# Шлюз сам открывается перед героем — это уже оборона.
		if (place.begins_with("tile:") and id != IDs.I.AIRLOCK) or place.begins_with("sheath:"):
			_blocks.append(id)
	_world.blind = true
	_world.generate(31337)
	_world.village_houses.clear()
	_world.village_cell = Vector2i(-1, -1)
	_world.plants.clear()
	_world.terminals.clear()
	_world._liana_cells.clear()
	_world.explored.clear()
	_world.beacon_cell = Vector2i(-1000, 0)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	_file = FileAccess.open(OUTPUT, FileAccess.WRITE)
	if _file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	var total := MAPS + WORKSHOP_SEEDS.size()
	_file.store_32(total)
	_file.store_32(TICKS)
	for map in total:
		if map == MAPS:
			_game.creative = true
		_rng.seed = 31337 + map if map < MAPS else WORKSHOP_SEEDS[map - MAPS]
		_world.biome = load("res://scripts/world/biomes.gd").ORDER[map % 8]
		_file.store_8(map % 8)
		_file.store_8(int(_game.creative))
		_build(DRIFT if map % 4 == 2 else SOFT)
		_work(map)
	_file.store_64(_spent)
	_file.close()
	print("Лапы — %d карт по %d кадров: выкопано %d, поставлено %d, кадр героя %d мкс" % [
			total, TICKS, _game.stats_mined, _game.day_placed, _spent / (total * TICKS)])
	quit(0)


func _heard(text: String, _color: Color) -> void:
	for code in REFUSALS.size():
		if REFUSALS[code].has(text):
			_said.append(code)


# ---------------------------------------------------------------- КАРТА

## Полоса препятствий, а в ней — руда, двери, деревья, обшивка, вентиляция и занятые клетки.
func _build(soft: Array[int]) -> void:
	var tiles: PackedByteArray = _track.build(11)
	var sheath := PackedByteArray()
	sheath.resize(tiles.size())
	_world.tiles = tiles
	for n in 12000:
		var at := _ground(_rng.randi_range(0, 9))
		var id: int = soft[_rng.randi_range(0, soft.size() - 1)] if n % 3 > 0 else _rng.randi_range(1, IDs.TILE_COUNT - 1)
		# Открытую дверь на луче без луча закрыла бы система лучей.
		_track.put(tiles, at.x, at.y, id if id != IDs.T.LIGHT_DOOR_OPEN else IDs.T.LIGHT_DOOR)
	for n in 60:
		_tree(tiles)
		_well(tiles)
	_world.tiles = tiles
	for n in 4000:
		var at := _ground(_rng.randi_range(-6, 4))
		sheath[at.y * _world.W + at.x] = _rng.randi_range(0, 3)
	_world.sheath = sheath
	_world.machines.clear()
	_world.vents.clear()
	for n in 500:
		_world.machines[_ground(_rng.randi_range(-4, 3))] = null
		_world.vents.append(_ground(_rng.randi_range(-3, 1)))
	_world.protected_rects.clear()
	for n in 12:
		_world.protected_rects.append(Rect2i(_ground(-2), Vector2i(6, 6)))
	if _game.creative:
		# В начале мастерской — опора в воздухе и четыре защищённых блока в ряд.
		_track.put(tiles, STAND.x, STAND.y + 1, IDs.T.STONE)
		for dx in range(2, 6):
			_track.put(tiles, STAND.x + dx, STAND.y, IDs.T.COPPER_ORE)
		_world.protected_rects.append(Rect2i(STAND.x + 2, STAND.y, 4, 1))
		_world.tiles = tiles
	_world._init_fluid_from_tiles()
	_world._init_lava_from_tiles()
	_world._fluid_timer = 0.0
	_world._lava_timer = 0.0
	_world.lava_ticks = 0   # от чётности такта зависит, в какую сторону лава ползёт первой
	_file.store_buffer(tiles)
	_file.store_buffer(sheath)
	for cells: Array in [_world.machines.keys(), _world.vents]:
		_file.store_32(cells.size())
		for at: Vector2i in cells:
			_file.store_32(at.y * _world.W + at.x)
	_file.store_32(_world.protected_rects.size())
	for area: Rect2i in _world.protected_rects:
		for value: int in [area.position.x, area.position.y, area.end.x, area.end.y]:
			_file.store_32(value)


## Клетка в случайном столбце на depth рядов глубже верхнего блока.
func _ground(depth: int) -> Vector2i:
	var at := Vector2i(_rng.randi_range(0, _world.W - 1), 20)
	while at.y < _world.H - 1 and not _world.is_solid_cell(at):
		at.y += 1
	return Vector2i(at.x, clampi(at.y + depth, 0, _world.H - 1))


## Яма с водой или лавой, рядом с которой есть где стоять.
func _well(tiles: PackedByteArray) -> void:
	var corner := _ground(0)
	var liquid: int = IDs.T.WATER if _rng.randi_range(0, 2) > 0 else IDs.T.LAVA
	for x in _rng.randi_range(2, 4):
		for y in 3:
			_track.put(tiles, corner.x + x, corner.y + y, liquid)


## Свечник: стебель, на нём шляпка. Изредка висит в воздухе.
func _tree(tiles: PackedByteArray) -> void:
	var root_cell := _ground(-1 if _rng.randi_range(0, 7) > 0 else -3)
	var height := _rng.randi_range(3, 8)
	for y in height:
		_track.put(tiles, root_cell.x, root_cell.y - y, IDs.T.TREE)
	for y in range(height, height + 3):
		for x in range(-2, 3):
			_track.put(tiles, root_cell.x + x, root_cell.y - y, IDs.T.LEAVES)


# ---------------------------------------------------------------- РАБОТА

func _work(map: int) -> void:
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	root.add_child(hero)
	hero.set_physics_process(false)
	_game.player = hero
	hero.global_position = _world.cell_to_world(_track.start())
	# Голодному герою есть зачем есть, остальным хватит здоровья на любое падение.
	var hungry := map % 4 == 3
	var tired: bool = not _game.creative and map % 5 == 4 and not hungry
	hero.skills = {"dig": map % 3 + 1}
	hero.perks = Perks.B_BELLY if map % 8 == 3 else 0
	_pack(hero.inv, map)
	var held := {}
	for key in KEYS:
		held[key] = false
	var buttons := {MOUSE_BUTTON_LEFT: false, MOUSE_BUTTON_RIGHT: false}
	hero.test_input = {"keys": held, "mouse": Vector2.ZERO, "mouse_buttons": buttons}
	_file.store_double(Skills.dig_k(hero.skills))
	_file.store_double(Perks.food_k(hero.perks))
	_file.store_8(int(tired))
	_vector(hero.global_position)
	_file.store_16(hero.inv.hotbar_size)
	_file.store_16(hero.inv.open)
	for slot: ItemStack in hero.inv.slots:
		_file.store_16(slot.id)
		_file.store_16(slot.count)
	_aim_left = 0
	for tick in TICKS:
		if _game.creative and tick < 54:
			_workshop(hero, buttons, tick)
		else:
			_play(hero, held, buttons)
		hero.fatigue = 95.0 if tired else 0.0
		if hero.hp < (75.0 if hungry else 400.0) or tick % 300 == 0:
			hero.hp = 76.0 + _rng.randf() * 20.0 if hungry else 1000.0
		_frame(hero, held, buttons)
	_file.store_32(_game.stats_mined)
	_file.store_32(_game.stats_ore)
	_file.store_32(_game.day_placed)
	for data: PackedByteArray in _layers():
		_file.store_buffer(data)
	hero.free()


## Хотбар — блоки, инструменты, еда и пустые лапы; остальной рюкзак пуст или забит до отказа.
func _pack(bag: Inventory, map: int) -> void:
	bag.set_open(36 if _game.creative else [18, 24, 36][map % 3])
	var tools: Array[int] = [_blocks, WATER, SNOW, FOOD][map % 4]
	for i in bag.slots.size():
		var id := IDs.I.NONE
		var kind := _rng.randi_range(0, 9)
		if i >= bag.hotbar_size:
			id = IDs.I.COAL if map % 8 > 3 else IDs.I.NONE
		elif kind < 6:
			id = tools[_rng.randi_range(0, tools.size() - 1)]
		elif kind < 9:
			id = _blocks[_rng.randi_range(0, _blocks.size() - 1)]
		bag.slots[i] = ItemStack.new(id, 0 if id == IDs.I.NONE else _rng.randi_range(1, 99))
	if map % 5 > 0:
		bag.slots[bag.hotbar_size] = ItemStack.new([IDs.I.CLAW_PICK, IDs.I.CLAW_PICK_IRON, IDs.I.CLAW_PICK_CRYSTAL][map % 3], 1)
	if _game.creative:
		bag.slots[0] = ItemStack.new(IDs.I.STONE, 1)
		bag.slots[1] = ItemStack.new(IDs.I.SHEATH, 1)
		bag.slots[2] = ItemStack.new()


## Удержать ЛКМ на руде, отпустить на кадр и тут же продолжить. Из одной вещи
## ставим две, снимаем фон пустой лапой и выбиваем опору, чтобы упасть на трассу.
func _workshop(hero: Node2D, buttons: Dictionary, tick: int) -> void:
	hero.inv.selected = 0 if tick < 44 else (1 if tick < 48 else 2)
	buttons[MOUSE_BUTTON_LEFT] = (tick >= 12 and tick < 38 and tick != 21) or tick in [48, 50]
	buttons[MOUSE_BUTTON_RIGHT] = tick in [40, 42, 44, 46]
	var cell := STAND + Vector2i(5, 0)
	match tick:
		40: cell = STAND + Vector2i(-2, 0)
		42: cell = STAND + Vector2i(-3, 0)
		44, 48: cell = STAND + Vector2i(2, -1)
		46: cell = STAND + Vector2i(3, -1)
		50: cell = STAND + Vector2i.DOWN
	_aim = _world.cell_to_world(cell)


## Живой игрок: то идёт, то стоит и работает — держит кнопку, ведёт курсор, меняет вещь в лапе.
func _play(hero: Node2D, held: Dictionary, buttons: Dictionary) -> void:
	if _rng.randi_range(0, 250 if _works else 40) == 0:
		_works = not _works
		held[KEY_D] = not _works and _rng.randi_range(0, 9) < 7
		held[KEY_A] = not _works and not held[KEY_D]
	held[KEY_SPACE] = _rng.randi_range(0, 40) == 0 or (held[KEY_SPACE] and _rng.randi_range(0, 12) > 0)
	_aim_left -= 1
	if _aim_left <= 0:
		var work := _rng.randi_range(0, 9)
		buttons[MOUSE_BUTTON_LEFT] = work < 4
		buttons[MOUSE_BUTTON_RIGHT] = work > 2
		_aim_left = _rng.randi_range(40, 140) if work < 4 else _rng.randi_range(5, 40)
		_aim = _spot(hero, work < 4)
		_drag = Vector2(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.5, 1.5)) if _rng.randi_range(0, 3) == 0 else Vector2.ZERO
	elif _rng.randi_range(0, 10) == 0:
		# Короткие нажатия: шейпер, ведро и еда работают по одному разу на нажатие.
		buttons[MOUSE_BUTTON_RIGHT] = not buttons[MOUSE_BUTTON_RIGHT]
	_aim += _drag
	if _rng.randi_range(0, 80) == 0:
		hero.inv.selected = _rng.randi_range(0, hero.inv.hotbar_size - 1)
		_aim_left = 0
	if hero.throws_in_hand():
		buttons[MOUSE_BUTTON_RIGHT] = false   # склянку воды бросают уже не лапы, а своя система


## Куда навести курсор: чаще туда, где вещь из лапы или когти сработают, изредка — куда попало.
func _spot(hero: Node2D, dig: bool) -> Vector2:
	var careless := _rng.randi_range(0, 9) == 0
	var reach := 8.0 if careless else 3.9
	var at := Vector2.ZERO
	for attempt in 60:
		at = hero.global_position + Vector2(_rng.randf_range(-reach, reach), _rng.randf_range(-reach, reach)) * 16.0
		if careless or _fits(_world.get_tile_v(_world.world_to_cell(at)), hero.inv.selected_stack().id, dig):
			break
	return at


func _fits(tile: int, item: int, dig: bool) -> bool:
	if dig:
		return _db.tile_solid(tile)
	if item == IDs.I.SHAPER:
		return _db.shape_next(tile) >= 0
	# Полное ведро льют и на сухое место, и в полный пруд, и на лаву.
	if item == IDs.I.BUCKET or item == IDs.I.FLASK or (item == IDs.I.BUCKET_WATER and _rng.randi_range(0, 9) > 0):
		return _db.is_liquid(tile)
	return not _db.tile_solid(tile)


func _frame(hero: Node2D, held: Dictionary, buttons: Dictionary) -> void:
	hero.test_input["mouse"] = _aim
	var bits := 0
	for i in KEYS.size():
		bits |= int(held[KEYS[i]]) << i
	_file.store_8(bits)
	_file.store_8(int(buttons[MOUSE_BUTTON_LEFT]) | int(buttons[MOUSE_BUTTON_RIGHT]) << 1)
	_file.store_8(hero.inv.selected)
	_vector(_aim)
	_file.store_double(hero.hp)
	_said.clear()
	var before := _world.get_child_count()
	var started := Time.get_ticks_usec()
	hero._physics_process(DT)
	_spent += Time.get_ticks_usec() - started
	_world._process(DT)
	_vector(hero.global_position)
	_file.store_double(hero.hp)
	_cell(hero.mining_cell)
	_file.store_double(hero.mining_progress)
	# Отдельно проверяем сам отказ и то, что видит игрок до исчезновения креста.
	_file.store_8(int(hero.dig_denied_t == hero.DIG_DENIED_TIME))
	_cell(hero.dig_cell)
	_cell(hero.dig_denied_cell)
	_file.store_double(hero.dig_denied_t)
	_file.store_8(_said.size())
	_file.store_buffer(_said)
	var drops: Array[Node] = []
	for i in range(before, _world.get_child_count()):
		if _world.get_child(i).get_script() == _drop_script:
			drops.append(_world.get_child(i))
	_file.store_8(drops.size())
	for drop: Node2D in drops:
		_file.store_16(drop.item_id)
		_file.store_16(drop.count)
		_vector(drop.global_position)
		drop.free()
	var bag := PackedInt32Array()
	for slot: ItemStack in hero.inv.slots:
		bag.append(slot.id)
		bag.append(slot.count)
	_file.store_32(hash(bag))
	for data: PackedByteArray in _layers():
		_file.store_32(hash(data))


func _layers() -> Array[PackedByteArray]:
	return [_world.tiles, _world.fluid, _world.lava, _world.sheath]


func _cell(value: Vector2i) -> void:
	_file.store_32(value.x & 0xFFFFFFFF)
	_file.store_32(value.y & 0xFFFFFFFF)


func _vector(value: Vector2) -> void:
	_file.store_float(value.x)
	_file.store_float(value.y)
