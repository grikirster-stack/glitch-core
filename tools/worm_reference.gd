extends "res://tools/work_reference.gd"
## Эталон ADR-037: ручные черви. В каждом крае — запертый двор с норами, кормушками и ящиками червя.
## Лакомства кладёт котик, возит тележка и бросает раздатчик, а бывает, что плоды по дороге забирает
## сундук. Черви уходят в рейсы и растут, голодают, ждут снаряжения и места в ящике, шипят на копателей.
## Котик гладит их, одевает, украшает норы чешуйками, переселяет червей и меняет груз в ящиках.
## В engine/target/worm.bin — то же, что в work.bin, а ещё числа нор и кормушек каждого кадра и слова о них.
## Повторяет это engine/examples/verify_worm.rs.
##
##     python3 -B tools/ci_tool.py res://tools/worm_reference.gd --quit-after 2

const WORM_OUTPUT := "res://engine/target/worm.bin"
const WORM_SECONDS := 40
## Что у котика под лапой: лакомства, снаряжение, чешуйки и сами постройки.
const POUCH: Array[int] = [IDs.I.WORM_BURROW, IDs.I.WORM_FEEDER, IDs.I.REQUEST_BOX, IDs.I.WORM_TOOTH, IDs.I.WORM_DRILL,
	IDs.I.WORM_SCALE, IDs.I.PIE, IDs.I.APPLE, IDs.I.SEED_SPRUCE, IDs.I.NONE]
const HOMES: Array[String] = ["WormBurrow", "WormFeeder"]

var _burrows: GDScript
## Числа нор и кормушек в каждом кадре этой секунды.
var _homes := PackedFloat64Array()


func _run() -> void:
	_seconds = WORM_SECONDS
	_prepare()
	_open_farm()
	_burrows = load("res://scripts/machines/worm_burrow.gd")
	_play_rooms(WORM_OUTPUT, "Ручные черви")


func _open(file: PackedByteArray) -> bool:
	_burrows._scare_told.clear()   # о копателе игра говорит раз в смену и помнит это от мира к миру
	return super(file)


func _pack_bag() -> void:
	for i in POUCH.size():
		_hero.inv.slots[i] = ItemStack.new(POUCH[i], _rng.randi_range(1, 20)) if POUCH[i] != IDs.I.NONE else ItemStack.new()


# ------------------------------------------------------------------ ДВОР

func _furnish(room: Rect2i, _circuit: int) -> void:
	_yard = room
	var top := room.end.y - 4
	for x in range(room.position.x, room.end.x):
		if _rng.randi_range(0, 7) == 0:
			top = clampi(top + _rng.randi_range(-1, 1), room.end.y - 6, room.end.y - 3)
		for y in range(top, room.end.y):
			_world.set_tile(x, y, IDs.T.GRASS if y == top else IDs.T.DIRT)
	var floor_y := room.position.y + _rng.randi_range(6, 8)
	for x in range(room.position.x + _rng.randi_range(0, 9), room.end.x - _rng.randi_range(0, 9)):
		if x % 17 > 2:
			_world.set_tile(x, floor_y, IDs.T.STONE)
	for i in 5:
		_warren(_ground_spot())
	for i in 2:
		_tosser()
	for i in 3:
		_fruit_cart()
	for i in 2:
		_place("Pail", _free())
	_staff()


## Свободная клетка на полу.
func _ground_spot() -> Vector2i:
	var c := _free()
	while _empty(c + Vector2i.DOWN):
		c.y += 1
	return c


## Раздатчик бросает лакомства под ноги кормушке, пока мигает луч.
func _tosser() -> void:
	var c := _ground_spot()
	var side: int = [1, -1][_rng.randi_range(0, 1)]
	var tosser := _place("Dispenser", c)
	if tosser == null:
		return
	tosser.dir = 0 if side > 0 else 2
	var chest := _place("Chest", c + Vector2i.UP)
	if chest != null:
		chest.owner_uid = 0
		_fill_fruit(chest)
	if _place("Blinker", c - Vector2i(side, 0)) != null:
		var lamp := _place("Burner", c - Vector2i(side * 2, 0))
		if lamp != null:
			lamp.dir = tosser.dir
			lamp.color = 1
			lamp.burn_left = 4000.0
	_place("WormFeeder", c + Vector2i(side * _rng.randi_range(2, 4), 0))


func _fill_fruit(chest: Node2D) -> void:
	for i in chest.slots.size():
		chest.slots[i] = ItemStack.new()
	for i in _rng.randi_range(1, 6):
		chest.slots[_rng.randi_range(0, chest.slots.size() - 1)] = ItemStack.new(_feed(), _rng.randi_range(1, 12))


## Тележка с плодами едет к кормушке. Иногда перед кормушкой стоит сундук и забирает их себе.
func _fruit_cart() -> void:
	var c := _ground_spot()
	var cart := _place("Cart", c)
	if cart == null:
		return
	cart.owner_uid = 0
	cart.only = [IDs.I.NONE, IDs.I.NONE, IDs.I.APPLE, IDs.I.COAL][_rng.randi_range(0, 3)]
	var way := WAYS[cart.dir]
	var chest := _place("Chest", c - way)
	if chest != null:
		chest.owner_uid = 0
		_fill_fruit(chest)
	var far := _rng.randi_range(2, 7)
	if _rng.randi_range(0, 1) == 0:
		_place(["Chest", "RequestBox", "OrderBox"][_rng.randi_range(0, 2)], c + way * _rng.randi_range(1, far - 1))
	_place("WormFeeder", c + way * far)
	_burrow(c + way * far + Vector2i(_rng.randi_range(-3, 3), 0))
	_place("Pail", c + Vector2i(_rng.randi_range(-3, 3), 0))


# ------------------------------------------------------------------ СМЕНА

func _call_shades() -> Array:
	super()
	_homes = PackedFloat64Array()
	if _rng.randi_range(0, 3) == 0 and get_nodes_in_group("phantom").size() < 6:
		var number := _pick(["WormBurrow"])
		for attempt in 40 if number >= 0 else 0:
			var at: Vector2i = _world.machines.values()[number].cell + Vector2i(_rng.randi_range(-8, 8), _rng.randi_range(-3, 2))
			if _stands(at):
				var kind := "burrower" if _rng.randi_range(0, 3) > 0 else SHADES[_rng.randi_range(0, 4)]
				_threat.telegraph(at, kind, _threat._seek_opts(kind, {}))
				return ["call", at, SHADES.find(kind)]
	return []


func _happen() -> Array:
	var all: Array = _world.machines.values()
	var home := _pick(["WormBurrow"])
	var feeder := _pick(["WormFeeder"])
	var box := _pick(["RequestBox"])
	match _rng.randi_range(0, 27):
		0, 1, 2, 3, 4, 5, 6:
			if home >= 0 and all[home].has_worm:
				all[home]._timer = _rng.randf_range(0.0, 1.2)
				return ["worm", home, all[home]._timer]
		7, 8:
			if feeder >= 0:
				var stock: Array = range([0, 0, 1, 2, 8][_rng.randi_range(0, 4)]).map(func(_i: int) -> int: return _feed())
				all[feeder].stock = PackedInt32Array(stock)
				return ["treats", feeder, stock]
		9:
			if box >= 0:
				_fill_box(all[box])
				return ["chest", box, all[box].slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])]
		10, 11:
			if box >= 0:
				var kind := _rng.randi_range(0, _pets.CARGO.size() - 1)
				return ["ask", box, kind, _tr.shown(all[box].net_cmd(_hero, all[box].ACT_ASK, kind))]
		12:
			if box >= 0:
				var kind := _rng.randi_range(0, _pets.CARGO.size() - 1)
				var more := _rng.randi_range(0, 2) > 0
				return ["keep", box, kind, more, _tr.shown(all[box].net_cmd(_hero, all[box].ACT_KEEP, all[box].keep_arg(kind, more)))]
		13, 14, 15:
			if feeder >= 0:
				return _drop_treat(all[feeder].cell)
		16:
			var slot := _rng.randi_range(0, 8)
			var id: int = ([IDs.I.WORM_TOOTH, IDs.I.WORM_DRILL, IDs.I.WORM_SCALE] + FEED)[_rng.randi_range(0, 8)]
			_hero.inv.slots[slot] = ItemStack.new(id, _rng.randi_range(1, 12))
			return ["bag", slot, id, _hero.inv.slots[slot].count]
		17:
			var number := _pick(["WormFeeder", "RequestBox", "WormBurrow"])
			if number >= 0 and _rng.randi_range(0, 2) == 0 and not (all[number].kind == "WormBurrow" and all[number].has_worm):
				return ["break", number, _break(all[number])]
		18:
			var chest := _pick(["Chest"])
			if chest >= 0:
				_fill_fruit(all[chest])
				return ["chest", chest, all[chest].slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])]
		19, 20, 21, 22, 23, 24:
			var number := _pick(["WormBurrow", "WormBurrow", "WormFeeder", "RequestBox"])
			if number >= 0:
				return _stand_by(all[number])
		_:
			return super()
	return []


## Лакомство падает у кормушки: под неё, рядом или чуть дальше, чем она достаёт.
func _drop_treat(c: Vector2i) -> Array:
	var at: Vector2 = _world.cell_to_world(c + Vector2i(_rng.randi_range(-2, 2), 0))
	var id := _feed()
	var count := _rng.randi_range(1, 9)
	var e: Node2D = _items.drop(id, count, at)
	return ["drop", id, count, at, e.vel]


func _stand_by(m: Node2D) -> Array:
	var c: Vector2i = m.cell + Vector2i(_rng.randi_range(-2, 2), -_rng.randi_range(0, 1))
	var at: Vector2 = _world.cell_to_world(c) + Vector2(0.0, -3.5)
	if not _yard.has_point(c) or _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_mark = m
	return ["stand", at]


func _note_frame() -> void:
	super()
	for m: Node2D in _world.machines.values():
		if m.kind == "WormBurrow":
			_homes.append_array([m.owner_uid, m.coat, m.decor, m._pet_t, m._hiss_t, m._call_t, m._scare_cd])
			_homes.append_array([m.state, m.why, m.name_i, m.trips, m.gear, m.boost, m.cargo_id, m._timer, m._trip, m.trip_layer,
					m._load_cap] if m.has_worm else [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
		elif m.kind == "WormFeeder":
			var stock := 0
			for id: int in m.stock:
				stock = (stock * 31 + id) % 1_000_003
			var fed: bool = m.supplied_day >= 0
			_homes.append_array([stock, m._pick_t] + ([m.supplier.x, m.supplier.y, m.supplied_day] if fed else [0, 0, -1]))


func _noted() -> Dictionary:
	return super().merged({"homes": _homes, "pets": _pet_words()})


## Что игра говорит о каждой норе и кормушке: подсказка, строка о черве и почему пуста кормушка.
func _pet_words() -> Array:
	var ui: Node = root.get_node("UI")
	ui.player = _hero
	var out: Array = []
	for m: Node2D in _world.machines.values():
		if m.kind == "WormBurrow":
			out.append([m.logic_hint(), m.status_line() if m.has_worm else "", _tr.shown(m.bypass_word())])
		elif m.kind == "WormFeeder":
			out.append([m.logic_hint()])
	ui.player = null
	return out


## Табличек с кличками здесь нет: их ширину решает шрифт, а в клиенте он свой.
func _plates() -> PackedFloat64Array:
	var homes: Array = _world.machines.values().filter(func(m: Node2D) -> bool: return m.kind == "WormBurrow")
	for m: Node2D in homes:
		m.set_meta("icon", true)
	var out := super()
	for m: Node2D in homes:
		m.remove_meta("icon")
	return out


# ------------------------------------------------------------------ КОТИК

func _decide() -> void:
	super()
	if _plan == "turn" and is_instance_valid(_mark) and _mark.kind == "RequestBox":
		_buttons[MOUSE_BUTTON_RIGHT] = _plan_left % 12 < 3


func _is_visit() -> bool:
	_hero.building_cell = _hero._aim_cell(_aim)
	var target: Dictionary = _hero.interact_target()
	return target.get("kind", "") == "logic" and target["node"].kind in HOMES or super()
