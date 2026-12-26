extends "res://tools/load_reference.gd"
## Эталон ADR-037: игрок в живом мире. В каждом крае инструмент строит в небе запертую комнату —
## холмы, руда, пруд, двери, схемы на лучах, — ставит туда котика, пишет файл и открывает его.
## Дальше котик кадр за кадром бегает, копает, строит, крутит и забирает постройки, рубит, трясёт
## и сажает растения, черпает воду и подбирает вещи, а мир живёт.
## В engine/target/play.bin — файлы, ввод и что вышло после каждого кадра. То же самое повторяет
## engine/examples/verify_play.rs.
##
##     python3 -B tools/ci_tool.py res://tools/play_reference.gd --quit-after 2

const PLAY_OUTPUT := "res://engine/target/play.bin"
const PLAY_SECONDS := 24
const ROOM := Vector2i(58, 21)
## Порядок бит — engine/examples/verify_play.rs.
const KEYS: Array[Key] = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT]
const SOFT: Array[int] = [IDs.T.DIRT, IDs.T.SAND, IDs.T.GRASS, IDs.T.LEAVES, IDs.T.STONE, IDs.T.COAL_ORE, IDs.T.COPPER_ORE]
const POCKETS: Array[int] = [IDs.I.BUCKET, IDs.I.BUCKET_WATER, IDs.I.APPLE, IDs.I.STONE, IDs.I.GLASS, IDs.I.LOG, IDs.I.LAMP,
	IDs.I.SHEATH, IDs.I.PLANK_WALL, IDs.I.DOOR]
const GROVE: Array[String] = ["sakura", "apple", "bush", "rubber", "wheat", "palm", "spruce", "mushroom", "nest", "cow", "boletus"]

var _held := {}
var _buttons := {}
var _aim := Vector2.ZERO
var _drag := Vector2.ZERO
var _aim_left := 0
var _works := false


func _run() -> void:
	_prepare()
	var rooms: Array = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in biomes.size():
		_rng.seed = 7000 + i
		seed(7000 + i)   # этим случаем игра подбрасывает выпавшие вещи
		var file := _build_room(SEEDS[i % SEEDS.size()], biomes[i])
		if not _open(file):
			return
		var patch := _dress(i)
		rooms.append({
			"file": file,
			"skills": Skills.pack(_hero.skills),
			"patch": patch,
			"look": _hero.look,
			"nick": _hero.nick,
			"seconds": _play(),
			"lived": var_to_bytes(_save.gather()),
		})
	print("Игрок в живом мире — %d комнат по %d кадров, кадр %d мкс" % [rooms.size(), PLAY_SECONDS * 60,
			_spent / (rooms.size() * PLAY_SECONDS * 60)])
	_finish(PLAY_OUTPUT, {"rooms": rooms})


# ------------------------------------------------------------------ КОМНАТА

func _build_room(seed_value: int, biome: String) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.time_of_day = _rng.randf()
	_game.day_number = 1
	_game.game_time = _rng.randf_range(300.0, 9000.0)
	var room := Rect2i(_free_sky(), ROOM)
	for y in range(room.position.y, room.end.y):
		for x in range(room.position.x, room.end.x):
			_world.set_tile(x, y, IDs.T.AIR if room.grow(-1).has_point(Vector2i(x, y)) else IDs.T.BEDROCK)
	_furnish(room.grow(-1))
	_plant_room(room.grow(-1))
	for i in 14:
		var stack := ItemStack.new(POCKETS[_rng.randi_range(0, POCKETS.size() - 1)], _rng.randi_range(1, 30))
		var e: Node2D = _items.drop(stack.id, stack.count, _world.cell_to_world(_inside(room)))
		e.despawn = _rng.randf() < 0.7
		e.age = [0.0, _rng.randf_range(280.0, 299.0)][_rng.randi_range(0, 1)]
	_hero.global_position = _world.cell_to_world(_inside(room))
	_hero.vel = Vector2.ZERO
	_hero.hp = 90.0
	_hero.invuln = 0.0
	_hero.perks = _rng.randi() & 0xFF
	for i in _hero.inv.slots.size():
		var id: int = POCKETS[_rng.randi_range(0, POCKETS.size() - 1)]
		if _rng.randi_range(0, 2) == 0:
			id = _machines.machine_item_id(CIRCUIT[_rng.randi_range(0, CIRCUIT.size() - 1)])
		_hero.inv.slots[i] = ItemStack.new(id, _rng.randi_range(1, 60)) if _rng.randi_range(0, 3) > 0 else ItemStack.new()
		if _rng.randi_range(0, 2) == 0:
			id = SEEDS_OF[_rng.randi_range(0, SEEDS_OF.size() - 1)]
			var dna: int = load("res://scripts/entities/plant.gd").seed_memory(id, _dna()) if _rng.randi_range(0, 1) == 0 else 0
			_hero.inv.slots[i] = ItemStack.new(id, _rng.randi_range(1, 30), dna)
	_hero.inv.slots[_hero.inv.hotbar_size] = ItemStack.new(IDs.I.CLAW_PICK_CRYSTAL, 1)
	return _save.encode(_save.gather())


## Котик со своей нашивкой, окрасом и ником: их запомнит дерево, которое он посадит.
func _dress(number: int) -> String:
	var cells := PackedByteArray()
	var threads: int = _rng.randi_range(1, 15)
	for i in Atelier.CELLS:
		cells.append(_rng.randi_range(1, threads) if _rng.randi_range(0, 2) == 0 and number % 4 > 0 else 0)
	_hero.set_chest(cells)
	_hero.look = _rng.randi_range(0, 0xFFFF)
	_hero.nick = NICKS[number % NICKS.size()]
	return Atelier.encode(cells)


## Растения комнаты — взрослые, юные, ростки — и немного травы, чтобы было куда сажать.
func _plant_room(room: Rect2i) -> void:
	for x in range(room.position.x, room.end.x):
		var y := room.position.y + 1
		while y < room.end.y - 1 and not _world.is_solid_cell(Vector2i(x, y)):
			y += 1
		if _world.get_tile(x, y - 1) != IDs.T.AIR or _world.machines.has(Vector2i(x, y - 1)):
			continue
		if _rng.randi_range(0, 2) > 0:
			_world.set_tile(x, y, [IDs.T.GRASS, IDs.T.DIRT, IDs.T.MOSS, IDs.T.SAND][_rng.randi_range(0, 3)])
		if _rng.randi_range(0, 3) == 0:
			var kind := GROVE[_rng.randi_range(0, GROVE.size() - 1)]
			var born: float = -2.0 if _rng.randi_range(0, 1) == 0 else _game.game_time - _rng.randf_range(0.0, 260.0)
			_world.add_planted(kind, x, y, born, _dna() if _rng.randi_range(0, 1) == 0 else 0, NICKS[_rng.randi_range(0, 2)])
	_game._ensure_flora()
	for i in _game.flora.size():
		_game.flora[i] = _rng.randi_range(0, _game.flora[i])


## Место под комнату, где генератор ничего не построил и не подвесил.
func _free_sky() -> Vector2i:
	while true:
		var at := Vector2i(_rng.randi_range(6, _world.W - ROOM.x - 6), 2)
		var room := Rect2i(at, ROOM).grow(3)
		var free := true
		for y in range(0, room.end.y):
			for x in range(room.position.x, room.end.x):
				free = free and _world.get_tile(x, y) == IDs.T.AIR and not _world.machines.has(Vector2i(x, y))
		for l: Vector3i in _world.lianas:
			free = free and not room.intersects(Rect2i(l.x, l.y, 1, l.z))
		if free:
			return at
	return Vector2i.ZERO


func _inside(room: Rect2i) -> Vector2i:
	while true:
		var c := room.position + Vector2i(_rng.randi_range(2, room.size.x - 3), _rng.randi_range(2, room.size.y - 3))
		if _world.get_tile_v(c) == IDs.T.AIR and _world.get_tile(c.x, c.y - 1) == IDs.T.AIR and not _world.machines.has(c):
			return c
	return Vector2i.ZERO


## Холмы с рудой, пруд с водой, лужа лавы, полки и двери в воздухе, постройки света.
func _furnish(room: Rect2i) -> void:
	var top := room.end.y - 6
	for x in range(room.position.x, room.end.x):
		if _rng.randi_range(0, 2) == 0:
			top = clampi(top + _rng.randi_range(-2, 2), room.end.y - 10, room.end.y - 3)
		for y in range(top, room.end.y):
			_world.set_tile(x, y, SOFT[_rng.randi_range(0, SOFT.size() - 1)])
	for number in 3:
		var corner := Vector2i(_rng.randi_range(room.position.x + 2, room.end.x - 8), room.end.y - 7)
		for y in range(corner.y, corner.y + 4):
			for x in range(corner.x, corner.x + 5):
				_world.set_tile(x, y, IDs.T.WATER if number > 0 else IDs.T.LAVA)
	for i in 60:
		var c := _inside(room)
		_world.set_tile(c.x, c.y, [IDs.T.GLASS, IDs.T.LOG, IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR, IDs.T.DOOR_OPEN][_rng.randi_range(0, 4)])
	for i in 40:
		_build(CIRCUIT[_rng.randi_range(0, CIRCUIT.size() - 1)], _inside(room))
	# Плитки — там, где котик ходит.
	for i in 8:
		var c := _inside(room)
		while not _world.is_solid_cell(c + Vector2i.DOWN) and c.y < room.end.y - 1:
			c.y += 1
		if _world.get_tile_v(c) == IDs.T.AIR:
			_build("Plate", c)


# ------------------------------------------------------------------ ИГРА

func _play() -> Array:
	_world._lava_timer = 0.0
	_world.lava_ticks = 0
	for m in _world.machines.values():
		if not WORKING.has(m.kind) and m.get("_light") is Dictionary:
			_world.remove_light_source(m._light)
	for key: Key in KEYS + [KEY_X]:
		_held[key] = false
	_buttons = {MOUSE_BUTTON_LEFT: false, MOUSE_BUTTON_RIGHT: false}
	_hero.test_input = {"keys": _held, "mouse": Vector2.ZERO, "mouse_buttons": _buttons}
	_aim_left = 0
	_works = false
	var out: Array = []
	for second in PLAY_SECONDS:
		var input := PackedFloat64Array()
		var tosses := PackedFloat64Array()
		var frames := PackedFloat64Array()
		for frame in 60:
			_decide()
			_hero.fatigue = 0.0
			if _hero.hp < 40.0:
				_hero.hp = _hero.max_hp()
			var picks: bool = _rng.randi_range(0, 40) == 0
			var bits := 0
			for i in KEYS.size():
				bits |= int(_held[KEYS[i]]) << i
			bits |= int(_buttons[MOUSE_BUTTON_LEFT]) << 6 | int(_buttons[MOUSE_BUTTON_RIGHT]) << 7 | int(_held[KEY_X]) << 8
			bits |= int(picks) << 9
			input.append_array([bits, _aim.x, _aim.y, _hero.inv.selected, _hero.hp])
			if picks:
				tosses.append_array(_tossed(_pick()))
			var start := Time.get_ticks_usec()
			var fresh: Array = _whole_frame()
			_spent += Time.get_ticks_usec() - start
			tosses.append_array(_tossed(fresh))
			frames.append_array([_hero.global_position.x, _hero.global_position.y, _hero.vel.x, _hero.vel.y, _hero.hp,
					_hero.air, _hero.mining_cell.x, _hero.mining_cell.y, _hero.mining_progress, _save._item_nodes().size()])
			frames.append_array(Array(_trace()))
		out.append({
			"input": input,
			"tosses": tosses,
			"frames": frames,
			"tiles": _world.tiles.duplicate(),
			"fluid": _world.fluid.duplicate(),
			"backs": _world.sheath.duplicate(),
			"buildings": "\n".join(_world.machines.values().map(_building)),
			"rays": _rays(),
			"loot": _things(),
			"hero": _hero_line(),
			"plants": _all_plants(),
		})
	return out


## Куда подпрыгнули только что выпавшие вещи и сколько их.
func _tossed(items: Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for e: Node2D in items:
		out.append_array([e.vel.x, e.vel.y, e.count])
	return out


## Клавиша E у ближайшего растения. Возвращает то, что с него упало.
func _pick() -> Array:
	var before: Array = _save._item_nodes()
	var plant: Node2D = _world.plant_near(_hero.global_position, 34.0)
	if plant != null:
		_game.plant_pick(_hero, plant.index)
	return _save._item_nodes().filter(func(e: Node2D) -> bool: return not before.has(e))


## Кадр Godot целиком: сначала физика — котик и вещи, — потом мир. Возвращает вещи, которые
## выпали в этом кадре: двигаться они начнут со следующего.
func _whole_frame() -> Array:
	var before: Array = _save._item_nodes()
	_hero._physics_process(FRAME)
	var fresh: Array = _save._item_nodes().filter(func(e: Node2D) -> bool: return not before.has(e))
	for e: Node2D in before:
		e._nap = 0   # дремота ждущих кучек берегла время GDScript, в ядре её нет
		e._physics_process(FRAME)
	for e: Node2D in before:
		if e.is_queued_for_deletion():
			e.free()
	_frame()
	return fresh


## Рубить растение рядом, иногда уводя с него курсор, или посадить семечко из лапы.
func _aim_garden(dig: bool) -> void:
	if dig:
		var grove: Array = _world.plants.filter(func(p: Node2D) -> bool:
			return p.alive and p.global_position.distance_to(_hero.global_position) < 90.0)
		if not grove.is_empty():
			_aim = grove[_rng.randi_range(0, grove.size() - 1)].global_position + Vector2(_rng.randf_range(-12.0, 12.0), -8.0)
			_drag *= 0.3
			_aim_left = 110
		return
	var kind: String = _world.seed_kind(_hero.inv.selected_stack().id)
	for attempt in 60 if kind != "" else 0:
		_aim = _hero.global_position + Vector2(_rng.randf_range(-5.0, 5.0), _rng.randf_range(-5.0, 5.0)) * 16.0
		if _world.seed_denial(kind, _world.world_to_cell(_aim)) == "":
			break


## Живой игрок: то идёт, то стоит и работает — держит кнопку, ведёт курсор, меняет вещь в лапе.
func _decide() -> void:
	if _rng.randi_range(0, 180 if _works else 50) == 0:
		_works = not _works
		_held[KEY_D] = not _works and _rng.randi_range(0, 9) < 6
		_held[KEY_A] = not _works and not _held[KEY_D]
		_held[KEY_SHIFT] = _rng.randi_range(0, 2) == 0
	_held[KEY_SPACE] = _rng.randi_range(0, 40) == 0 or (_held[KEY_SPACE] and _rng.randi_range(0, 12) > 0)
	_held[KEY_S] = _rng.randi_range(0, 90) == 0
	if _rng.randi_range(0, 80) == 0:
		_hero.inv.selected = _rng.randi_range(0, _hero.inv.hotbar_size - 1)
		_aim_left = 0
	_aim_left -= 1
	# Копать и рубить тут больше нечего — берётся за другое место.
	if _buttons[MOUSE_BUTTON_LEFT] and _hero.dig_target(_aim).x < 0 and _hero._plant_aimed(_aim) == null:
		_aim_left = mini(_aim_left, _rng.randi_range(0, 6))
	if _aim_left <= 0:
		var dig: bool = _rng.randi_range(0, 9) < 6
		_buttons[MOUSE_BUTTON_LEFT] = dig
		_buttons[MOUSE_BUTTON_RIGHT] = not dig
		_aim_left = _rng.randi_range(30, 120) if dig else _rng.randi_range(3, 20)
		_drag = Vector2(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.5, 1.5)) if _rng.randi_range(0, 3) == 0 else Vector2.ZERO
		var near: Array = _world.machines.values().filter(func(m: Node2D) -> bool:
			return m.global_position.distance_to(_hero.global_position) < 80.0)
		var machine: bool = not dig and not near.is_empty() and _rng.randi_range(0, 2) == 0
		if machine:
			_aim = near[_rng.randi_range(0, near.size() - 1)].global_position
		for attempt in 0 if machine else 40:
			_aim = _hero.global_position + Vector2(_rng.randf_range(-5.5, 5.5), _rng.randf_range(-5.5, 5.5)) * 16.0
			if (_hero.dig_target(_aim).x >= 0) if dig else (_hero.place_denial(_world.world_to_cell(_aim)) == ""):
				break
		if not machine and _rng.randi_range(0, 3) > 0:
			_aim_garden(dig)
	_aim += _drag
	# Постройку, которая не крутится, ПКМ открывает, как E, а броски — дело других систем.
	var pointed: Node = _world.machines.get(_world.world_to_cell(_aim))
	var held: ItemStack = _hero.inv.selected_stack()
	var place: String = root.get_node("DB").item_place(held.id) if not held.is_empty() else ""
	var own: bool = place.get_slice(":", 0) in ["", "tile", "sheath", "bucket", "machine"]
	if (pointed != null and not pointed.can_turn) or not own:
		_buttons[MOUSE_BUTTON_RIGHT] = false
	_held[KEY_X] = pointed != null and _rng.randi_range(0, 30) == 0
	_hero.test_input["mouse"] = _aim
