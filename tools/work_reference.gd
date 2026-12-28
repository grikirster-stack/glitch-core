extends "res://tools/play_reference.gd"
## Эталон ADR-037: хозяйство с работниками. В каждом крае — запертый двор: сад с корзинами и пеньками,
## тележки с сундуками и приёмниками, верстаки с очередью образцов, ящики заказа с носильщиками, удочки у
## пруда, посты сторожей, прилавки, копилки, огоньки и горелки, которые светят на места приказами. Над двором
## канатка: гондола возит заказанное от станции к станции. Котики собирают, рубят, возят, мастерят, носят,
## рыбачат, сторожат, просят рыбку, спят, переходят с места на место. Двор вокруг меняется: рассветает и
## темнеет, котиков нанимают, сундуки набивают и опустошают, заказы и образцы меняют, проходы закладывают,
## места ломают.
## Сам котик гладит работников, кормит и растит копилки, ставит, крутит и забирает места.
## В engine/target/work.bin — файлы, ввод и что вышло после каждого кадра. То же самое повторяет
## engine/examples/verify_work.rs.
##
##     python3 -B tools/ci_tool.py res://tools/work_reference.gd --quit-after 2

const WORK_OUTPUT := "res://engine/target/work.bin"
const WORK_SECONDS := 20
const FRUIT: Array[int] = [IDs.I.CHERRY, IDs.I.APPLE, IDs.I.FLOWER, IDs.I.COCONUT, IDs.I.MUSHROOM, IDs.I.WHEAT, IDs.I.MILK,
	IDs.I.EGG, IDs.I.LATEX, IDs.I.SEED_SPRUCE]
## Что возят тележки: и то, что приёмники берут, и то, что нет.
const FREIGHT: Array[int] = [IDs.I.COAL, IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.CRYSTAL, IDs.I.SPORE_FIBER, IDs.I.SPORE_FIBER,
	IDs.I.FLOUR, IDs.I.EGG, IDs.I.CHERRY, IDs.I.MILK, IDs.I.APPLE, IDs.I.STONE, IDs.I.COCONUT, IDs.I.PIE]
## Что делают мастера и из чего. Песок — стекло — зеркало и призма, руда — слиток — сундук: это цепочки.
const CRAFTS: Array[int] = [IDs.I.GLASS, IDs.I.GLASS, IDs.I.COPPER_INGOT, IDs.I.MIRROR, IDs.I.PRISM, IDs.I.CHEST, IDs.I.DOOR,
	IDs.I.STEEL_WALL]
const SUPPLIES: Array[int] = [IDs.I.SAND, IDs.I.SAND, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.GLASS, IDs.I.LOG,
	IDs.I.IRON_INGOT, IDs.I.COAL]
const ENDS: Array[String] = ["Chest", "Chest", "Chest", "OrderBox", "OrderBox", "Burner", "Ember", "Press", "Oven", "WormFeeder",
	"RequestBox", "Barrel"]
const WAYS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]
const PLACES: Array[String] = ["Basket", "Cart", "Bench", "Lumber", "Rod", "Guard", "Stall"]
## Лакомства ручного червя.
const FEED: Array[int] = [IDs.I.APPLE, IDs.I.CHERRY, IDs.I.COCONUT, IDs.I.MUSHROOM, IDs.I.SEED_SPRUCE, IDs.I.PIE]
const HELD: Array[int] = [IDs.I.WORK_BASKET, IDs.I.WORK_CART, IDs.I.FISH_PAIL, IDs.I.WORKBENCH, IDs.I.WORK_LUMBER, IDs.I.ORDER_BOX,
	IDs.I.GLASS, IDs.I.COAL, IDs.I.CHERRY, IDs.I.NONE]
## О работниках, копилках, червях, котёнке на крыше и стуке снизу ядро говорит само, остальные слова за него
## подбирает клиент.
## Кто сказал, видно по вызовам: эти файлы, эти функции и итог смены на рассвете.
const SPEAKERS: Array[String] = ["workplace.gd", "work_basket.gd", "work_cart.gd", "work_bench.gd", "work_rod.gd", "workers.gd",
	"fish_pail.gd", "stall.gd", "mail_pad.gd", "worm_burrow.gd", "worm_feeder.gd", "worm_raids.gd", "giant_worm.gd",
	"knock.gd", "star_echo.gd"]
const SPEAKING: Array[String] = ["_pail_put", "_pail_grow", "_farm_tell", "_critter_input", "spawn_worm_near", "kitten_heard",
	"kitten_picked", "kitten_saved", "_free_cat"]

var _workers: GDScript
var _farm_book: GDScript
var _pails: GDScript
var _panel: GDScript
var _board: GDScript
var _tr: GDScript
var _pylons: GDScript
var _pets: GDScript
var _ladder: GDScript
var _links: GDScript
var _yard := Rect2i()
var _plan := ""
var _plan_left := 0
var _mark: Node2D = null
## Записи этой секунды: что случилось в её начале, где работники в каждом кадре, что сказала игра.
var _acts: Array = []
var _spots := PackedFloat64Array()
var _words: Array = []
var _heard: Array = []


func _run() -> void:
	_seconds = WORK_SECONDS
	_prepare()
	_open_farm()
	_play_rooms(WORK_OUTPUT, "Хозяйство с работниками")


func _open_farm() -> void:
	_workers = load("res://scripts/world/workers.gd")
	_farm_book = load("res://scripts/world/farm.gd")
	_pails = load("res://scripts/machines/fish_pail.gd")
	_panel = load("res://scripts/ui/sample_panel.gd")
	_board = load("res://scripts/world/farm_board.gd")
	_tr = load("res://scripts/core/tr.gd")
	_pylons = load("res://scripts/machines/pylon.gd")
	_pets = load("res://scripts/world/worm_pets.gd")
	_ladder = load("res://scripts/machines/machine_plates.gd")
	_links = load("res://scripts/ui/farm_links.gd")
	_game.connect("notification", _hear)
	_game.shift_in_scenario = true


func _hear(text: String, _color: Color) -> void:
	_hear_lift(text)
	# О новой вещи рассказывает клиент.
	if get_stack().any(func(call: Dictionary) -> bool: return call["function"] == "_say_find"):
		return
	# Рассвет в Городе: какая сегодня в лавках редкость. И налёт, он приходит во двор.
	if text.begins_with("Сегодня в ") or text.begins_with("Налёт с ") or text == _threat.RAID_GNAW_LINE:
		_heard.append(text)
		return
	for call: Dictionary in get_stack():
		if String(call["source"]).get_file() in SPEAKERS or call["function"] in SPEAKING:
			_heard.append(text)
			return


# ------------------------------------------------------------------ ДВОР

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	_game.farm = {}
	_game.workers_waiting = {}
	super(seed_value, biome, true)
	_game.objective_stage = 6   # о целях свободной игры молчим: их сверяет now_reference.gd
	_game.day_number = _rng.randi_range(2, 9)
	_game.fair_rule = 2   # ярмарки соседей в ядре ещё нет, и звать на неё некуда
	_game.time_of_day = [_rng.randf_range(0.1, 0.5), 0.655, 0.035][_rng.randi_range(0, 2)]
	if _rng.randi_range(0, 1) == 0:
		_farm_book.state(0)["hearts"] = _rng.randi_range(0, 40)
	if _rng.randi_range(0, 1) == 0:
		_game.workers_waiting = {0: [[_rng.randi_range(0, 15), _game.day_number], [_rng.randi_range(0, 15), 1, 2]]}
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	for i in HELD.size():
		if HELD[i] != IDs.I.NONE:
			_hero.inv.slots[i] = ItemStack.new(HELD[i], _rng.randi_range(4, 20))
	if _rng.randi_range(0, 1) == 0:
		_hero.inv.slots[0] = ItemStack.new(IDs.I.WORK_ROD, 4)
	if _rng.randi_range(0, 1) == 0:
		_hero.inv.slots[1] = ItemStack.new(IDs.I.GUARD_POST, 4)
	if _rng.randi_range(0, 1) == 0:
		_hero.inv.slots[2] = ItemStack.new(IDs.I.STALL, 4)
	for id: int in [IDs.I.COPPER_INGOT, IDs.I.COPPER_ORE]:
		_hero.inv.slots[_hero.inv.hotbar_size + id % 9] = ItemStack.new(id, _rng.randi_range(1, 9))
	for m: Node2D in _world.machines.values():
		if m.kind == "WormFeeder" and m.supplied_day >= 0:
			m.supplied_day = _game.day_number - _rng.randi_range(0, 2)   # сундук кормит сегодня и вчера
	_pack_bag()
	return _save.encode(_save.gather())


## Что ещё котик берёт с собой.
func _pack_bag() -> void:
	pass


## Два этажа с проёмами, стенки с дверями и без, пруд. На траве — сад, вокруг него корзины, повсюду
## тележки и копилки.
func _furnish(room: Rect2i, _circuit: int) -> void:
	_yard = room
	var top := room.end.y - 4
	for x in range(room.position.x, room.end.x):
		if _rng.randi_range(0, 6) == 0:
			top = clampi(top + _rng.randi_range(-1, 1), room.end.y - 6, room.end.y - 3)
		for y in range(top, room.end.y):
			_world.set_tile(x, y, IDs.T.GRASS if y == top else IDs.T.DIRT)
	var floor_y := room.position.y + _rng.randi_range(6, 8)
	var gap := _rng.randi_range(room.position.x + 4, room.end.x - 8)
	for x in range(room.position.x + _rng.randi_range(0, 9), room.end.x - _rng.randi_range(0, 9)):
		if x < gap or x > gap + 3:
			_world.set_tile(x, floor_y, IDs.T.STONE)
	for i in 3:
		var x := _rng.randi_range(room.position.x + 3, room.end.x - 4)
		var upper := _rng.randi_range(0, 1) == 0
		var from := room.position.y if upper else floor_y
		var to := floor_y if upper else room.end.y - 3
		for y in range(from, to):
			_world.set_tile(x, y, IDs.T.GLASS)
		if _rng.randi_range(0, 2) > 0:
			_world.set_tile(x, to - 1, [IDs.T.DOOR, IDs.T.LIGHT_DOOR, IDs.T.AIR][_rng.randi_range(0, 2)])
			_world.set_tile(x, to - 2, IDs.T.AIR)
	var pond := _rng.randi_range(room.position.x + 4, room.end.x - 12)
	for x in range(pond, pond + 7):
		for y in range(room.end.y - 5, room.end.y - 2):
			_world.set_tile(x, y, IDs.T.WATER)
	_fishery.ensure()
	_fishery.add(_fishery.body_at(Vector2i(pond + 3, room.end.y - 3)), _rng.randi_range(0, 9))
	for i in 4:
		_orchard("Basket" if i < 2 else "Lumber")
	for i in 5:
		_haul()
	for i in 3:
		_shop()
	for x: int in [pond - 1, pond + 7, pond - 2]:
		_place("Rod", Vector2i(x, room.end.y - 5))
	for i in 3:
		_place("Guard", _free())
	for i in 2:
		_place("Stall", _free())
	for i in 4:
		_place("Pail", _free())
	for i in 4:
		_place(["Chest", "Chest", "OrderBox", "OrderBox"][i], _free())
	_ropeway()
	for m: Node2D in _world.machines.values():
		if m.kind in PLACES + ["Pail", "OrderBox"] and _yard.has_point(m.cell) and _rng.randi_range(0, 2) > 0:
			_order_light(m.cell)
	_staff()


## Свободная клетка двора, чаще на полу.
func _free() -> Vector2i:
	var c := _inside(_yard.grow(1))
	while _rng.randi_range(0, 3) > 0 and _yard.has_point(c + Vector2i.DOWN) and _empty(c + Vector2i.DOWN):
		c.y += 1
	return c


func _empty(c: Vector2i) -> bool:
	return _yard.has_point(c) and _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c)


## Поставить постройку хозяйства и наполнить её.
func _place(kind: String, c: Vector2i) -> Node2D:
	if not _empty(c) or not _machines.place_machine(kind, c):
		return null
	var m: Node2D = _world.machines[c]
	if m.can_turn:
		m.dir = _rng.randi_range(0, m.turn_steps - 1)
	if kind == "RequestBox":
		m.asks = 1 << m.dir   # иначе игра поправит файл при загрузке
	m.placed_by = 0
	if "slots" in m:
		m.owner_uid = [0, 0, 0, -1, 77][_rng.randi_range(0, 4)]
		m.stash = kind == "Chest" and _rng.randi_range(0, 9) == 0
		_load_chest(m)
	if kind == "OrderBox":
		for k in _rng.randi_range(0, 4):
			var id := _wish()
			if m.row_of(id) < 0:
				m.want_id[k] = id
				m.want_n[k] = _rng.randi_range(1, 9)
	if kind == "Bench":
		var queue: Array = []
		for i in _rng.randi_range(0, 4):
			queue.append(CRAFTS[_rng.randi_range(0, CRAFTS.size() - 1)])
		m._set_queue(queue)
	if kind in PLACES + ["Pail", "Mail"]:
		m.stamp(_hero)
		m.owner_uid = [0, 0, 0, 0, 0, 0, -1, 77][_rng.randi_range(0, 7)]
		if m.owner_uid != 0:
			m.owner_nick = "Сосед" if m.owner_uid > 0 else ""
	if kind == "Pail":
		m.level = _rng.randi_range(1, 3)
		m.fish = _rng.randi_range(0, 9)
		m.mail_fish = _rng.randi_range(0, m.fish)
	if kind == "Cart" and _rng.randi_range(0, 3) == 0:
		m.only = FREIGHT[_rng.randi_range(0, FREIGHT.size() - 1)]
	_tune_target(m)
	return m


## Приёмники тележек: почти полные, пустые, с топливом другого цвета.
func _tune_target(m: Node2D) -> void:
	match m.kind:
		"Burner":
			m.add_fuel(FUEL[_rng.randi_range(0, 2)], _rng.randi_range(1, 11))
		"Ember":
			m.coal = _rng.randi_range(0, 8)
		"Press":
			m.queued = _rng.randi_range(0, 1)
			m.batch = 2 if m.queued > 0 else 0
		"WormFeeder":
			for i in [0, 1, 1, 3, 7, 8][_rng.randi_range(0, 5)]:
				m.stock.append(_feed())
			if _rng.randi_range(0, 3) == 0:
				m.fed_from(m.cell + Vector2i(_rng.randi_range(-3, 3), 0))
		"RequestBox":
			for i in _pets.CARGO.size():
				m.keeps[i] = m.KEEP_STEPS[[0, 0, 0, 1, 2, 3][_rng.randi_range(0, 5)]]
				if _rng.randi_range(0, 2) == 0:
					m.asks |= 1 << i
			_fill_box(m)
		"Oven":
			_fill_oven(m)


## Нора, а вокруг неё кормушки и ящики: рядом, на краю досягаемости и дальше. Бывает, что нор две.
func _warren(c: Vector2i) -> void:
	_burrow(c)
	for i in _rng.randi_range(0, 2):
		_place("WormFeeder", c + Vector2i(_rng.randi_range(-7, 7), _rng.randi_range(-2, 1)))
	for i in _rng.randi_range(1, 2):
		_place("RequestBox", c + Vector2i(_rng.randi_range(-7, 7), _rng.randi_range(-2, 1)))
	if _rng.randi_range(0, 1) == 0:
		_burrow(c + Vector2i([-4, -2, 2, 3, 5][_rng.randi_range(0, 4)], 0))


## Нора и её жилец. Кто-то уже в рейсе и скоро вернётся, кому-то один рейс до роста или до чешуйки.
func _burrow(c: Vector2i) -> void:
	var m := _place("WormBurrow", c)
	if m == null:
		return
	m.stamp(_hero)
	m.owner_uid = [0, 0, 0, 0, 0, 0, -1, 77][_rng.randi_range(0, 7)]
	if m.owner_uid != 0:
		m.owner_nick = "Сосед" if _rng.randi_range(0, 1) == 0 else ""
	m.coat = _rng.randi_range(0, 15)
	m.decor = _rng.randi_range(0, 4)
	if _rng.randi_range(0, 4) == 0:
		return
	m.has_worm = true
	m.name_i = _rng.randi_range(0, 15)
	m.trips = [0, 1, 11, 18, 19, 23, 58, 59, 80][_rng.randi_range(0, 8)]
	m.gear = _rng.randi_range(0, m.level() - 1)
	m.boost = [0, 0, 1, 3][_rng.randi_range(0, 3)]
	m.state = _rng.randi_range(m.St.HOME, m.St.WAIT)
	m.why = [0, 0, m.Why.HUNGRY, _rng.randi_range(m.Why.NO_FEEDER, m.Why.ENOUGH)][m.state - 1]
	if m.state == m.St.AWAY:
		m.trip_layer = _rng.randi_range(0, m.gear)
		var goods: Array = _pets.CARGO.filter(func(row: Array) -> bool: return row[1] == m.trip_layer)
		m.cargo_id = goods[_rng.randi_range(0, goods.size() - 1)][0]
		m._trip = _pets.trip_time(m.trip_layer)
		m._rich = m.boost > 0
	m._timer = _rng.randf_range(0.0, 4.0)


func _feed() -> int:
	return FEED[_rng.randi_range(0, FEED.size() - 1)]


## Груз в ящике: пусто, понемногу или так, что новому некуда лечь.
func _fill_box(m: Node2D) -> void:
	var full := _rng.randi_range(0, 3) == 0
	for i in m.slots.size():
		m.slots[i] = ItemStack.new()
		if full or _rng.randi_range(0, 9) == 0:
			var id: int = _pets.CARGO[_rng.randi_range(0, _pets.CARGO.size() - 1)][0]
			m.slots[i] = ItemStack.new(id, _rng.randi_range(90, 99) if full else _rng.randi_range(1, 20))


## Что могут заказать в ящике: плод, груз, бревно или то, что делает мастер.
func _wish() -> int:
	var kinds: Array[int] = [FRUIT, FREIGHT, CRAFTS, CRAFTS, SUPPLIES][_rng.randi_range(0, 4)]
	return kinds[_rng.randi_range(0, kinds.size() - 1)]


func _load_chest(m: Node2D) -> void:
	var kinds: Array[int] = [FRUIT, FREIGHT, FREIGHT, SUPPLIES, SUPPLIES][_rng.randi_range(0, 4)]
	var full := _rng.randi_range(0, 6) == 0
	for i in m.slots.size():
		if full or _rng.randi_range(0, 7) == 0:
			m.slots[i] = ItemStack.new(kinds[_rng.randi_range(0, kinds.size() - 1)], 99 if full else _rng.randi_range(1, 12))
		else:
			m.slots[i] = ItemStack.new()


## Верстак, вокруг него сундуки, а часто и ящик, в котором ждут то, что мастер делает, второй верстак
## той же цепочки или датчик «пусто».
func _shop() -> void:
	var c := _free()
	var bench := _place("Bench", c)
	if bench == null:
		return
	for i in _rng.randi_range(1, 4):
		var kind: String = ["Chest", "Chest", "OrderBox", "OrderBox", "Bench"][_rng.randi_range(0, 4)]
		var m := _place(kind, c + Vector2i(_rng.randi_range(-6, 6), _rng.randi_range(-2, 2)))
		if kind == "OrderBox" and m != null and not bench.queue.is_empty() and m.row_of(bench.queue[0]) < 0:
			m.want_id[0] = bench.queue[0]
			m.want_n[0] = _rng.randi_range(1, 6)
	if _rng.randi_range(0, 1) == 0:
		var sensor := _place("Sensor", c + WAYS[_rng.randi_range(0, 3)])
		if sensor != null:
			sensor.dir = 5


## Канатка: две-три опоры, гондола и станции. Чаще она под лучом и ходит сама.
func _ropeway() -> void:
	var cable: Node2D = _world.cableway
	var line: Array[Vector2i] = []
	for attempt in 60:
		var c := _free()
		if line.size() == 3 or not _pylons.room_ok(c) \
				or line.any(func(other: Vector2i) -> bool: return absi(other.x - c.x) < 8) \
				or not line.is_empty() and cable.path_blocked(line.back(), c) != "" or _place("Pylon", c) == null:
			continue
		if not line.is_empty():
			cable.link(line.back(), c)
		line.append(c)
	if line.size() < 2:
		return
	cable.add_cabin(line[_rng.randi_range(0, line.size() - 1)])
	for c in line:
		_station(c)
	for i in 3:
		_order_light(line[_rng.randi_range(0, line.size() - 1)])


## Сундуки и верстаки у опоры, а в ящиках заказа — то, что лежит в сундуках двора или что в нём мастерят.
func _station(c: Vector2i) -> void:
	for i in _rng.randi_range(3, 5):
		var kind: String = ["Chest", "Chest", "Chest", "OrderBox", "OrderBox", "Bench", "RequestBox"][_rng.randi_range(0, 6)]
		var m := _place(kind, c + Vector2i(_rng.randi_range(-6, 6), _rng.randi_range(-2, 3)))
		if kind != "OrderBox" or m == null:
			continue
		var goods: Array = []
		for other: Node2D in _world.machines.values():
			if other.kind == "Bench":
				goods.append_array(other.queue)
			elif other.kind == "Chest" and _yard.has_point(other.cell):
				goods.append_array(other.slots.map(func(s: ItemStack) -> int: return s.id))
		goods = goods.filter(func(id: int) -> bool: return id != IDs.I.NONE)
		for row in _rng.randi_range(1, 4):
			var id: int = goods[_rng.randi_range(0, goods.size() - 1)] if not goods.is_empty() else _wish()
			if m.row_of(id) < 0:
				m.want_id[row] = id
				m.want_n[row] = _rng.randi_range(1, 20)


## Три-пять растений, корзина или пенёк не дальше восьми клеток от них и сундук недалеко.
func _orchard(kind_of_place: String) -> void:
	var x := _rng.randi_range(_yard.position.x + 2, _yard.end.x - 12)
	for i in _rng.randi_range(3, 5):
		x += _rng.randi_range(1, 3)
		var y := _yard.end.y - 7
		while y < _yard.end.y - 1 and not _world.is_solid_cell(Vector2i(x, y)):
			y += 1
		if _empty(Vector2i(x, y - 1)):
			var kind := GROVE[_rng.randi_range(0, GROVE.size() - 1)]
			var born: float = -2.0 if _rng.randi_range(0, 3) > 0 else _game.game_time - _rng.randf_range(0.0, 260.0)
			_world.add_planted(kind, x, y, born, 0, "")
	var at := Vector2i(x - _rng.randi_range(0, 7), _yard.end.y - _rng.randi_range(4, 9))
	if _place(kind_of_place, at) == null:
		return
	if _rng.randi_range(0, 1) == 0:
		_place("Lumber" if kind_of_place == "Basket" else "Basket", at + Vector2i(_rng.randi_range(-4, 4), 0))
	for i in _rng.randi_range(0, 2):
		_place(["Chest", "Chest", "OrderBox"][_rng.randi_range(0, 2)], at + Vector2i(_rng.randi_range(-6, 6), _rng.randi_range(-2, 2)))


## Тележка: сундук за спиной и приёмники на прямой перед ней.
func _haul() -> void:
	var c := _free()
	var cart := _place("Cart", c)
	if cart == null:
		return
	var way := WAYS[cart.dir]
	if _rng.randi_range(0, 7) > 0:
		_place("Chest", c - way)
	var k := 0
	for i in _rng.randi_range(0, 3):
		k += _rng.randi_range(1, 5)
		_place((["Basket", "Pail"] + ENDS)[_rng.randi_range(0, ENDS.size() + 1)], c + way * k)


## Луч-приказ: огонёк шлёт тонкий, горелка — сильный. Иногда между ними рычаг.
func _order_light(c: Vector2i) -> void:
	var way := WAYS[_rng.randi_range(0, 3)]
	var far := _rng.randi_range(2, 6)
	for k in range(1, far + 1):
		if not _empty(c + way * k):
			return
	var strong := _rng.randi_range(0, 1) == 0
	var lamp := _place("Burner" if strong else "Ember", c + way * far)
	if lamp == null:
		return
	lamp.dir = (WAYS.find(way) + 2) % 4
	lamp.color = [1, 2, 7, 7, 4][_rng.randi_range(0, 4)] if strong else [1, 2, 4][_rng.randi_range(0, 2)]
	lamp.burn_left = 4000.0
	if not strong:
		lamp.coal = 8
	if far > 2 and _rng.randi_range(0, 1) == 0:
		var lever := _place("Lever", c + way)
		if lever != null:
			lever.set_on(_rng.randi_range(0, 1) == 0)


## Рабочее место постройки: у ящика заказа и прилавка его держат они сами. `null` — его тут нет.
func _post(building: Node2D) -> Node2D:
	if building.kind == "OrderBox":
		building.carrier.follow_box()
		return building.carrier
	if building.kind == "Stall":
		building.seller.follow_stall()
		return building.seller
	return building if building.kind in PLACES else null


## Часть мест уже с работниками: разная выучка, кто-то ещё не получил рыбку, у кого-то груз на руках.
func _staff() -> void:
	for building: Node2D in _world.machines.values():
		var m := _post(building)
		if m == null or _rng.randi_range(0, 2) == 0:
			continue
		m.worker = _rng.randi_range(1, 16)
		m.skill = [0, 0, 1, 2, 3][_rng.randi_range(0, 4)]
		m.paid_day = _rng.randi_range(0, 9)
		m.moved = _rng.randi_range(0, 30)
		m.moved_day = _rng.randi_range(1, 9)
		m.night_day = _rng.randi_range(-1, 9)
		if m.kind == "Cart" and _rng.randi_range(0, 2) == 0:
			m._carry_id = FREIGHT[_rng.randi_range(0, FREIGHT.size() - 1)]
			m._carry_n = _rng.randi_range(1, 4)
		elif m.kind == "Rod" and _rng.randi_range(0, 3) == 0:
			m._carry = 1


func _plant_room(_room: Rect2i, _gap: int) -> void:
	_game._ensure_flora()
	for i in _game.flora.size():
		_game.flora[i] = _rng.randi_range(0, _game.flora[i])


# ------------------------------------------------------------------ СМЕНА

func _call_shades() -> Array:
	_acts = []
	_spots = PackedFloat64Array()
	_words = []
	for i in 2:
		var act := _happen()
		if not act.is_empty():
			_acts.append(act)
	_ears.take()
	_heard = []
	return []


func _pick(kinds: Array) -> int:
	var found: Array = []
	var all: Array = _world.machines.values()
	for i in all.size():
		if all[i].kind in kinds and _yard.has_point(all[i].cell):
			found.append(i)
	return found[_rng.randi_range(0, found.size() - 1)] if not found.is_empty() else -1


## Что случилось во дворе в начале секунды.
func _happen() -> Array:
	var all: Array = _world.machines.values()
	match _rng.randi_range(0, 25):
		0:
			if _rng.randi_range(0, 2) == 0:
				_game.time_of_day = [0.6595, 0.0395, 0.2, 0.9][_rng.randi_range(0, 3)]
				return ["clock", _game.time_of_day]
		1:
			var at: Vector2 = _world.cell_to_world(_free())
			_workers.hire(_hero, at)
			return ["hire", at]
		2, 3, 4:
			var c := _free()
			if _rng.randi_range(0, 1) == 0:
				c = _yard.position + Vector2i(_rng.randi_range(0, _yard.size.x - 1), _rng.randi_range(0, _yard.size.y - 4))
			if not _world.machines.has(c) and _world.world_to_cell(_hero.global_position).distance_to(c) > 2.0:
				var id: int = [IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.DOOR, IDs.T.WATER][_rng.randi_range(0, 4)]
				_world.set_tile(c.x, c.y, id)
				return ["tile", c.x, c.y, id]
		5, 6, 7:
			var number := _pick(["Chest", "OrderBox"])
			if number >= 0:
				if _rng.randi_range(0, 2) == 0:
					for i in all[number].slots.size():
						all[number].slots[i] = ItemStack.new()
				else:
					_load_chest(all[number])
				return ["chest", number, all[number].slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])]
		8, 9, 10, 11, 12:
			var near: Array = range(_world.plants.size()).filter(func(i: int) -> bool:
				return _yard.has_point(_world.world_to_cell(_world.plants[i].global_position) + Vector2i.UP))
			if not near.is_empty():
				var i: int = near[_rng.randi_range(0, near.size() - 1)]
				var info: Dictionary = _game._plant_info(i)
				_game.flora[i] = _rng.randi_range(0, info["max"]) if _world.plants[i].alive else 0
				return ["fruit", i, _game.flora[i]]
		13:
			var number := _pick(["Lever"])
			if number >= 0:
				all[number].set_on(not all[number].on)
				return ["press", number]
		14:
			var number := _pick(PLACES + PLACES + ["Pail", "Chest", "OrderBox", "Pylon"])
			if number >= 0 and _rng.randi_range(0, 2) == 0:
				return ["break", number, _break(all[number])]
		20, 21, 22:
			var number := _pick(["Bench"])
			if number >= 0:
				var choices: Array = all[number].sample_choices(_hero)
				var id: int = choices[_rng.randi_range(0, choices.size() - 1)] if _rng.randi_range(0, 2) == 0 \
						else CRAFTS[_rng.randi_range(0, CRAFTS.size() - 1)]
				return ["sample", number, id, _tr.shown(all[number].set_sample_by(_hero, id)), choices]
		23, 24, 25:
			var number := _pick(["OrderBox"])
			if number >= 0:
				return _reorder(number, all[number])
		_:
			# К месту, где есть что делать: пешком котик дошёл бы не скоро.
			var number := _pick(PLACES + ["Pail", "Pylon"])
			if number >= 0:
				var c: Vector2i = all[number].cell + Vector2i(_rng.randi_range(-1, 1), _rng.randi_range(-1, 1))
				var at: Vector2 = _world.cell_to_world(c) + Vector2(0.0, -3.5)
				if not _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
					_hero.global_position = at
					_hero.vel = Vector2.ZERO
					_mark = all[number]
					return ["stand", at]
	return []


## Поменять заказ: число, вещь или убрать его вовсе.
func _reorder(number: int, box: Node2D) -> Array:
	var row := _rng.randi_range(0, 3)
	if _rng.randi_range(0, 2) == 0:
		var more := _rng.randi_range(0, 1) == 0
		return ["step", number, row, more, _tr.shown(box.step(row, more))]
	var choices: Array = box.order_choices(_hero, row)
	var id: int = choices[_rng.randi_range(0, choices.size() - 1)]
	if _rng.randi_range(0, 1) == 0:
		id = _wish()
	return ["order", number, row, id, _tr.shown(box.drop_order(row) if id == IDs.I.NONE else box.set_order(row, id)), choices]


## Сломать постройку. Вернуть, куда подпрыгнуло всё, что из неё высыпалось.
func _break(m: Node2D) -> PackedFloat64Array:
	var before: Array = _save._item_nodes()
	m.destroy()
	m.free()
	var tosses := PackedFloat64Array()
	for e: Node2D in _save._item_nodes():
		if before.has(e):
			continue
		if String(root.get_node("DB").item_place(e.item_id)).begins_with("machine:"):
			e.free()   # останется ли от неё предмет, решает случай
		else:
			tosses.append_array([e.vel.x, e.vel.y, e.count])
	return tosses


func _note_frame() -> void:
	for building: Node2D in _world.machines.values():
		var m := _post(building)
		if building.kind == "Pail":
			_spots.append(building.fish + building.level * 100 + int(building.locked) * 1000 + building._robbed_now() * 10000)
		elif building.kind == "Mail":
			_spots.append_array([building.why * 1000 + int(building.away) * 500 + building.till, building._fly_t])
		elif m != null:
			var spot: Dictionary = m.worker_spot() if m.worker > 0 else {"at": Vector2.ZERO, "face": 0, "walk": false, "smoke": false,
					"climb": false}
			# Рыбак от удочки не отходит: дорогу к поплавку игра считает, но не показывает.
			if m.kind == "Rod" and m.state == m.St.WORK:
				spot = {"at": m.HOME, "face": 1, "walk": false, "smoke": false, "climb": false}
			# А продавец стоит за стойкой лицом к очереди.
			elif m.kind == "Seller" and m.worker > 0 and m.state != m.St.COME:
				spot = {"at": m.stand_at(), "face": m.stall.side, "walk": false, "smoke": false, "climb": false}
			var code: int = m.state | m.why << 3 | int(spot["face"] > 0) << 7 | int(spot["walk"]) << 8 | int(spot["smoke"]) << 9 \
					| int(spot["climb"]) << 10 | int(m._pet_t > 0.0) << 11 | m.light_cmd << 12 | m.worker << 15 | m.skill << 20
			_spots.append_array([code, m._timer, spot["at"].x * 4096.0 + spot["at"].y])
			if m.kind == "Rod":
				_spots.append_array([m.cast, m._cast_t, m._splash_t])
			elif m.kind == "Seller":
				_spots.append_array(_queue(building))
	_words.append("\n".join(_heard))
	_heard = []


## Прилавок в кадре: торгует ли, кто в очереди, где он и сколько ещё ждёт.
func _queue(stall: Node2D) -> Array:
	stall._far_at = -1.0   # что урожай далеко, игра помнит две секунды, а ядро считает заново
	var out: Array = [stall.why, stall.queue.size()]
	for c: Dictionary in stall.queue:
		var spot: Dictionary = stall.customer_spot(c)
		out.append_array([c["st"] * 100 + c["who"], c["left"], spot["at"].x * 4096.0 + spot["at"].y,
				int(spot["shown"]) + 2 * int(spot["smoke"])])
	return out


func _noted() -> Dictionary:
	return {"acts": _acts, "spots": _spots, "said": _words, "luck": _luck(), "talk": _talk(), "freight": _freight(),
			"plates": _plates(), "board": _read_board(), "links": _read_links()}


## Доска хозяйства по строкам, как `board_lines` проверки: итог, разделы и всё, что есть в каждой строке.
func _read_board() -> PackedStringArray:
	# Доска перелистывает книгу рыбок, а ядро её только читает.
	var farm: Dictionary = _game.farm.duplicate(true)
	var board: Dictionary = _board.build(_hero)
	_game.farm = farm
	var out := PackedStringArray(["звёзд %d, пусто %d" % [board["stars"], int(board["empty"])]])
	for line: Array in board["summary"]:
		out.append("%s: %s" % [line[1], line[0]])
	for section: Dictionary in board["sections"]:
		out.append("%s · %s" % [section["title"], section["note"]])
		for row: Dictionary in section["rows"]:
			var deal: Dictionary = row.get("action", {})
			var strip: Array = row.get("strip", []).map(func(mark: Array) -> String: return "%s:%d" % mark)
			out.append("  %d %d «%s» %s | %s | %s | %s | %s | %d %s %s" % [row["icon"], row["mark"], row["name"], row["text"],
					row["num"], row.get("where", ""), _board.place_title(row), _board.call_key(row), int(row.get("daily", false)),
					" ".join(deal.keys().map(func(key: String) -> String: return "%s %d" % [key, deal[key]])), " ".join(strip)])
	return out


## Рамки и стрелки к сундукам: у каждой постройки и у той, которую держали бы в лапе неподалёку от неё.
func _read_links() -> PackedStringArray:
	var out := PackedStringArray()
	var kinds: Array = _links.PLAN_KINDS
	var built: Array = _world.machines.values()
	for i in built.size():
		var at: Vector2i = built[i].cell
		out.append(_links_line(_links.links_at(at)))
		var near := at + Vector2i(i % 7 - 3, -(i % 3))
		out.append(_links_line(_links.plan_links(near, kinds[(i + built.size()) % kinds.size()], _hero)))
	return out


func _links_line(drawn: Dictionary) -> String:
	var tints := {_links.C_REACH: "reach", _links.C_TREES: "trees", _links.C_TAKE: "take", _links.C_PUT: "put"}
	var frames: Array = drawn.get("frames", []).map(func(f: Array) -> String:
		return "%d %d ± %d %s" % [f[0].x, f[0].y, f[1], tints[f[2]]])
	var lines: Array = drawn.get("lines", []).map(func(l: Array) -> String:
		return "%d %d > %d %d %s" % [l[0].x, l[0].y, l[1].x, l[1].y, tints[l[2]]])
	return "; ".join(frames + lines)


## Что в лапах у лесорубов: второе семечко им даёт случай.
func _luck() -> Array:
	var out: Array = []
	var all: Array = _world.machines.values()
	for i in all.size():
		if all[i].kind == "Lumber" and not all[i]._carry.is_empty():
			out.append([i, all[i]._carry.duplicate(true)])
	return out


## Что игра говорит о каждом месте и о каждом заказе.
func _talk() -> Array:
	var out: Array = []
	for building: Node2D in _world.machines.values():
		var m := _post(building)
		if building.kind == "Mail":
			out.append([_tr.cap(building.logic_hint().trim_prefix("[E] — "))])
		if m == null:
			continue
		var row: Array = [(building if building.kind == "Stall" else m).status_line(), m.why_short()]
		if building.kind == "Stall":
			row.append(_tr.cap(building.logic_hint().trim_prefix("[E] — ")))   # о клавише E говорит клиент
		if building.kind == "OrderBox":
			row.append(building.orders_line())
			for id: int in building.want_id:
				if id != IDs.I.NONE:
					row.append(_tr.shown(_board.order_trouble(building, id)))
		out.append(row)
	return out


## Что везёт каждая гондола и ждут ли груз на её линии.
func _freight() -> Array:
	var cable: Node2D = _world.cableway
	return cable.cabins.map(func(cab: Dictionary) -> Array:
		return [cable.cargo_brief(cab), cable.line_has_orders(cab["a"])])


## Таблички над постройками: рамка и на сколько точек она поднята.
func _plates() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	_ladder._frame = -1   # ступеньки игра помнит весь кадр, а кадры здесь стоят
	for m: Node2D in _world.machines.values():
		var r: Rect2 = m.plate_now()
		if r.has_area():
			out.append_array([r.position.x, r.position.y, r.size.x, _ladder.lift(m)])
	return out


# ------------------------------------------------------------------ КОТИК

func _let_go() -> void:
	pass


## Затея на полсекунды: погладить, накормить копилку, поставить, повернуть, забрать.
func _decide() -> void:
	_hero._ride_tip = false   # «Ты в гондоле!» игра говорит один раз, а нам — каждый
	_hero._void_e_prev = true   # E мимо построек открыла бы рюкзак
	_plan_left -= 1
	if _plan_left <= 0:
		_plan = ["visit", "visit", "visit", "visit", "build", "turn", "take", "rest"][_rng.randi_range(0, 7)]
		_plan_left = _rng.randi_range(20, 50)
		_hero.inv.selected = _rng.randi_range(0, _hero.inv.hotbar_size - 1)
		if _rng.randi_range(0, 2) == 0 or not is_instance_valid(_mark):
			var near: Array = _world.machines.values().filter(func(m: Node2D) -> bool:
				return m.global_position.distance_to(_hero.global_position) < 80.0)
			_mark = near[_rng.randi_range(0, near.size() - 1)] if not near.is_empty() else null
		if _mark != null:
			_aim = _mark.global_position
			if _mark.kind in PLACES and _rng.randi_range(0, 2) == 0:
				_aim += Vector2(-11.0 if _mark.kind != "Stall" else _mark.seller.stand_at().x, -8.0) \
						+ Vector2(_rng.randf_range(-9.0, 9.0), _rng.randf_range(-16.0, 16.0))
		if _plan == "build":
			_hero.inv.selected = _rng.randi_range(0, 4)
			for attempt in 20:
				_aim = _hero.global_position + Vector2(_rng.randf_range(-5.0, 5.0), _rng.randf_range(-5.0, 5.0)) * 16.0
				if _empty(_world.world_to_cell(_aim)):
					break
	var pulse: bool = _plan_left % 12 < 3
	_held[KEY_E] = _plan == "visit" and pulse and _is_visit()
	_held[KEY_X] = _plan == "take" and pulse
	_buttons[MOUSE_BUTTON_RIGHT] = _plan == "build" and pulse \
			or _plan == "turn" and pulse and is_instance_valid(_mark) and _mark.kind == "Cart"
	# Кадры физики здесь стоят, а по ним постройки узнают новое нажатие.
	for m: Node2D in _world.machines.values():
		for mark: String in ["_interact_frame", "_lamp_frame"]:
			if mark in m:
				m.set(mark, m.get(mark) - 1)
	_hero.test_input["mouse"] = _aim


## Достанется ли E месту, копилке, опоре или гондоле. У тележки без готового образца в лапе она открыла
## бы окно.
func _is_visit() -> bool:
	_hero.building_cell = _hero._aim_cell(_aim)
	if _panel.wants(_world.machines.get(_hero.building_cell), _hero):
		return false   # чуть дальше, чем достаёт E: за этот кадр котик может и дотянуться
	var target: Dictionary = _hero.interact_target()
	var kind: String = target.get("kind", "")
	return kind in ["pail", "gondola"] or kind == "logic" and target["node"].kind == "Pylon" \
			or kind == "stall" and target["node"].kind in ["Stall", "Mail"] \
			or kind == "workplace" and not _panel.wants(target["node"], _hero)
