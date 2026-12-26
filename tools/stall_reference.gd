extends "res://tools/work_reference.gd"
## Эталон ADR-037: прилавок. В каждом крае — запертый двор со ступеньками, ямами и водой, в нём прилавки,
## сундуки с товаром, копилки, сад с корзинами, и работники, которые встают за стойку. Покупатели приходят,
## ждут, забирают заказ сами, у продавца и из лап котика, уходят ни с чем. Темнеет и рассветает, на
## прилавок светит приказ, товар кладут и забирают, а котик то стоит у стойки, то работает рядом, то уходит
## дальше, чем прилавок его видит.
## В engine/target/stall.bin — то же, что в work.bin. Повторяет это engine/examples/verify_stall.rs.
##
##     python3 -B tools/ci_tool.py res://tools/stall_reference.gd --quit-after 2

const STALL_OUTPUT := "res://engine/target/stall.bin"
const STALL_SECONDS := 40
## На сколько клеток котик отходит от прилавка: у стойки, «рядом», на краю и вне досягаемости.
const STEPS: Array[int] = [1, 1, 2, 3, 4, 8, 10, 11, 25, 39, 41, 48]


func _run() -> void:
	_seconds = STALL_SECONDS
	_prepare()
	_open_farm()
	_play_rooms(STALL_OUTPUT, "Прилавок")


# ------------------------------------------------------------------ ДВОР

## Прилавки у левой стены: с другого конца двора до них больше сорока клеток.
func _furnish(room: Rect2i, _circuit: int) -> void:
	_yard = room
	var top := room.end.y - 5
	for x in range(room.position.x, room.end.x):
		if _rng.randi_range(0, 4) == 0:
			top = clampi(top + [-2, -1, -1, 1, 1, 2][_rng.randi_range(0, 5)], room.end.y - 8, room.end.y - 2)
		for y in range(top, room.end.y):
			_world.set_tile(x, y, IDs.T.GRASS if y == top else IDs.T.DIRT)
		if _rng.randi_range(0, 11) == 0:
			_world.set_tile(x, top, [IDs.T.WATER, IDs.T.LAVA, IDs.T.AIR][_rng.randi_range(0, 2)])
		elif _rng.randi_range(0, 23) == 0:
			for y in range(top - _rng.randi_range(1, 3), top):
				_world.set_tile(x, y, [IDs.T.STONE, IDs.T.DOOR][_rng.randi_range(0, 1)])
	_fishery.ensure()
	for i in _rng.randi_range(1, 3):
		_market()
	for i in _rng.randi_range(1, 3):
		_orchard("Basket")
	for i in _rng.randi_range(0, 2):
		_shop()
	for i in 3:
		_place("Pail", _free())
	for i in 4:
		_place("Chest", _free())
	for m: Node2D in _world.machines.values():
		if m.kind == "Stall" and _yard.has_point(m.cell) and _rng.randi_range(0, 1) == 0:
			_order_light(m.cell)
	_staff()
	for m: Node2D in _world.machines.values():
		if m.kind == "Stall" and m.owner_uid == 0 and _rng.randi_range(0, 1) == 0:
			_game.farm[0] = _household(m.cell)


## Прилавок, рядом сундуки с товаром, иногда датчик «пусто» и почта, у которой копят груз.
func _market() -> void:
	var c := Vector2i(_yard.position.x + _rng.randi_range(2, 14), _yard.end.y - _rng.randi_range(4, 10))
	while _yard.has_point(c + Vector2i.DOWN) and _empty(c + Vector2i.DOWN):
		c.y += 1
	if _place("Stall", c) == null:
		return
	for i in _rng.randi_range(0, 3):
		var chest := _place("Chest", c + Vector2i(_rng.randi_range(-7, 7), _rng.randi_range(-3, 1)))
		if chest != null and _rng.randi_range(0, 2) > 0:
			_fill_shelf(chest)
	if _rng.randi_range(0, 2) == 0:
		_place("Pail", c + Vector2i(_rng.randi_range(-4, 4), 0))
	if _rng.randi_range(0, 1) == 0:
		var sensor := _place("Sensor", c + WAYS[_rng.randi_range(0, 3)])
		if sensor != null:
			sensor.dir = 5
	if _rng.randi_range(0, 3) == 0:
		var pad := _place("Mail", _free())
		if pad != null:
			pad.owner_uid = 0


## Товар этого края: чего-то хватит на заказ, чего-то нет.
func _fill_shelf(chest: Node2D) -> void:
	for i in chest.slots.size():
		chest.slots[i] = ItemStack.new()
	for i in _rng.randi_range(1, 7):
		var order := _ware(_rng.randi_range(1, 5))
		chest.slots[_rng.randi_range(0, chest.slots.size() - 1)] = ItemStack.new(order[0], _rng.randi_range(1, order[1] * 4))


# ------------------------------------------------------------------ СМЕНА

func _happen() -> Array:
	var number := _pick(["Stall"])
	if number < 0:
		return super()
	var stall: Node2D = _world.machines.values()[number]
	match _rng.randi_range(0, 15):
		0, 1, 2:
			return _hurry(number, stall)
		3, 4, 5, 6:
			return _walk_off(stall)
		7, 8:
			var chests: Array = load("res://scripts/machines/workplace.gd").chests_near(stall.cell)
			if not chests.is_empty():
				var chest: Node2D = chests[_rng.randi_range(0, chests.size() - 1)]
				if _rng.randi_range(0, 4) == 0:
					for i in chest.slots.size():
						chest.slots[i] = ItemStack.new()
				else:
					_fill_shelf(chest)
				return ["chest", _world.machines.values().find(chest),
						chest.slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])]
		9, 10:
			var guest: Dictionary = stall.waiting()
			if not guest.is_empty():
				var slot := _rng.randi_range(5, 30)
				var count: int = guest["n"] + _rng.randi_range(-1, 4)
				_hero.inv.slots[slot] = ItemStack.new(guest["id"], count)
				return ["bag", slot, guest["id"], count]
		11:
			_game.time_of_day = [0.62, 0.655, 0.6595, 0.0395, 0.2, 0.3][_rng.randi_range(0, 5)]
			return ["clock", _game.time_of_day]
		12:
			# Урожай, который прилавок не видит.
			var basket := _pick(["Basket"])
			if basket >= 0:
				var place: Node2D = _world.machines.values()[basket]
				var chests: Array = load("res://scripts/machines/workplace.gd").chests_near(place.cell)
				if not chests.is_empty():
					var chest: Node2D = chests.back()
					for i in chest.slots.size():
						chest.slots[i] = ItemStack.new([_ware(1)[0], IDs.I.APPLE, IDs.I.FLOWER][i % 3], _rng.randi_range(1, 40))
					return ["chest", _world.machines.values().find(chest),
							chest.slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])]
	return super()


## Следующий покупатель уже на подходе, а у того, кто в очереди, кончается терпение.
func _hurry(number: int, stall: Node2D) -> Array:
	stall._next_t = _rng.randf_range(0.0, 0.8)
	var left := -1.0
	if not stall.queue.is_empty() and _rng.randi_range(0, 2) == 0:
		left = _rng.randf_range(0.0, 1.5)
		stall.queue[0]["left"] = left
	return ["hurry", number, stall._next_t, left]


## Котик отходит от прилавка и встаёт на пол.
func _walk_off(stall: Node2D) -> Array:
	var step := STEPS[_rng.randi_range(0, STEPS.size() - 1)]
	var c: Vector2i = stall.cell + Vector2i([-1, 1, 1, 1][_rng.randi_range(0, 3)] * step, -_rng.randi_range(0, 4))
	while _yard.has_point(c + Vector2i.DOWN) and not _world.is_solid_cell(c + Vector2i.DOWN):
		c.y += 1
	var at: Vector2 = _world.cell_to_world(c) + Vector2(0.0, -3.5)
	if not _yard.has_point(c) or _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_mark = stall
	return ["stand", at]
