extends "res://tools/now_reference.gd"
## Эталон ADR-037: карточка «Сейчас» о хозяйстве. В каждом крае инструмент строит двор у лагеря: места с
## работниками и без них, сундуки рядом с ними и поодаль, копилки, свои пруды и удочки у воды, прилавок вдали
## от урожая. Кое-что помяли тени. Одни края собирают груз, в других дело стоит за поручениями или за доской
## склада. Дальше котик то слушается карточки, то делает своё: ставит и снимает постройки, чинит помятое,
## нанимает, читает терминалы, а рыбки и рыба прибывают и уходят, темнеет, приходят ниндзя, идут дни и минуты
## застоя. После каждого дела карточку спрашивают у настоящего HUD.
## Прилавок котик снимает, только когда просят, и сразу ставит снова: о том, что лежит в рюкзаке, пока урожай
## копится, новый движок говорит нарочно иначе (engine/tests/farm_goal.rs).
## В engine/target/farm_goal.bin — то же, что в now.bin. Повторяет это engine/examples/verify_farm_goal.rs.
##
##     python3 -B tools/ci_tool.py res://tools/farm_goal_reference.gd --quit-after 2

const GOAL_OUTPUT := "res://engine/target/farm_goal.bin"
## Чего просит двор и из чего он это делает.
const FARM_THINGS: Array[int] = [IDs.I.CHEST, IDs.I.FISH_PAIL, IDs.I.BUCKET, IDs.I.BUCKET_WATER, IDs.I.BUCKET_FISH, IDs.I.WORK_ROD,
	IDs.I.WORK_BASKET, IDs.I.MAIL_PAD, IDs.I.LOG, IDs.I.LOG, IDs.I.FLOWER, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.IRON_ORE,
	IDs.I.IRON_INGOT, IDs.I.SAND, IDs.I.GLASS]
const POSTS: Array[String] = ["Basket", "Basket", "Lumber", "Bench", "Cart", "Guard", "OrderBox"]
const YARD: Array[String] = ["Chest", "Chest", "Pail", "Pail", "Basket", "Lumber", "Bench", "Rod", "Rod", "Stall", "Mail"]
## Находки, которые открывают рецепты двора.
const KEYS: Array[int] = [IDs.I.LOG, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.WORK_BASKET, IDs.I.STALL]

var _workers: GDScript
var _farm_book: GDScript
## Нанимают ли в этом крае сразу и пусты ли в нём кошелёк и копилки.
var _staffed := false
var _poor := false


func _run() -> void:
	_prepare_card()
	_workers = load("res://scripts/world/workers.gd")
	_farm_book = load("res://scripts/world/farm.gd")
	_ask_worlds(GOAL_OUTPUT, "Карточка о хозяйстве", 200)


# ------------------------------------------------------------------ ДВОР

func _yard() -> void:
	_boxes.clear()
	_burners.clear()
	_game.base_mark_set = false
	_game.waters = []
	_game.waters_key = ""
	_fishery.ensure()
	_voyage.target = ""
	var board := _near(24)
	match _rng.randi_range(0, 2):
		0:
			if _place("Storage", board):
				_box(board + Vector2i(2, -1))
		1:
			# Край уже выбрали, а до доски склада дело не дошло.
			var been: Array = Array(_voyage.visited).filter(func(land: String) -> bool: return land != _world.biome)
			_voyage.target = been[_rng.randi_range(0, been.size() - 1)] if not been.is_empty() else ""
	if _rng.randi_range(0, 7) == 0:
		_voyage.rocket_cell = _voyage.find_pad(board)
		_voyage.rocket_build = 1.0
		_voyage.fuel = 1.0
	_staffed = _rng.randi_range(0, 2) > 0
	_poor = _rng.randi_range(0, 2) == 0
	for i in _rng.randi_range(0, 5):
		var c := _near(70)
		_post(POSTS[_rng.randi_range(0, POSTS.size() - 1)], c)
		if _rng.randi_range(0, 2) == 0:
			_box(c + Vector2i(_rng.randi_range(-7, 7), -_rng.randi_range(0, 2)))
	for i in _rng.randi_range(0, 2):
		_tub(_near(70))
	var fishes: bool = _rng.randi_range(0, 2) > 0
	for i in _rng.randi_range(1, 2) if fishes else 0:
		_pond()
	for lake: Array in _world.lakes:
		if fishes and _rng.randi_range(0, 1) == 0:
			_post("Rod", _ground([lake[0] - 1, lake[0] + lake[1]][_rng.randi_range(0, 1)]))
	if _staffed and _rng.randi_range(0, 1) == 0:
		_market()
	_hero.inv.seen_items = {}
	for id in KEYS:
		if _rng.randi_range(0, 1) == 0:
			_hero.inv.seen_items[id] = true


func _near(reach: int) -> Vector2i:
	return _ground(_world.beacon_cell.x + _rng.randi_range(-reach, reach))


## Рабочее место: своё, а изредка ничьё или чужое. Учёных котиков мало.
func _post(kind: String, c: Vector2i) -> Node2D:
	if not _place(kind, c):
		return null
	_hero._stamp_placed(kind, c)
	var m: Node2D = _world.machines[c]
	m.raid_stopped = (c.x + c.y) % 7 == 0   # по клетке, не жребием: лишнее число сдвинуло бы все края
	if _rng.randi_range(0, 7) == 0:
		m.owner_uid = [-1, 77][_rng.randi_range(0, 1)]
	if kind == "OrderBox":
		m.want_id[0] = IDs.I.LOG
		m.want_n[0] = _rng.randi_range(1, 9)
	if _staffed and kind != "Stall" and _rng.randi_range(0, 1) == 0:
		_staff_post(m)
	return m


func _staff_post(m: Node2D) -> void:
	var post: Node2D = m
	if m.kind == "OrderBox":
		m.carrier.follow_box()
		post = m.carrier
	post.worker = _rng.randi_range(1, 16)
	post.skill = 1 if _rng.randi_range(0, 9) == 0 else 0
	post.paid_day = _game.day_number


func _tub(c: Vector2i) -> void:
	if _place("Pail", c):
		_hero._stamp_placed("Pail", c)
		_world.machines[c].fish = _catch()


## Сколько рыбок в копилке.
func _catch() -> int:
	return _rng.randi_range(0, 1 if _poor else 40)


## Яма с водой и удочки на её берегах. Рыбы там нет, мало или вдоволь.
func _pond() -> void:
	var left: int = clampi(_world.beacon_cell.x + [-1, 1][_rng.randi_range(0, 1)] * _rng.randi_range(24, 90), 8, _world.W - 24)
	var wide: int = [4, 6, 12][_rng.randi_range(0, 2)]
	var level: int = _world.surface[left]
	for x in range(left - 3, left + wide + 3):
		level = maxi(level, _world.surface[x])
	for x in range(left - 3, left + wide + 3):
		for y in range(level - 8, level + 5):
			if not _world.machines.has(Vector2i(x, y)):
				var wet: bool = x >= left and x < left + wide and y >= level and y < level + 3
				_world.set_tile(x, y, IDs.T.WATER if wet else IDs.T.AIR if y < level else IDs.T.DIRT)
	_fishery.add(_fishery.body_at(Vector2i(left + 1, level)), [0, 0, 0, 1, 9][_rng.randi_range(0, 4)])
	for x: int in [left - 1, left - 2, left + wide]:
		if _rng.randi_range(0, 1) == 0:
			_post("Rod", Vector2i(x, level - 1))


## Прилавок, а поодаль корзина: в её сундуке копится урожай.
func _market() -> void:
	var c := _near(70)
	var side: int = [-1, 1][_rng.randi_range(0, 1)]
	var garden := _ground(c.x + side * _rng.randi_range(8, 24))
	var stall := _post("Stall", c)
	var basket := _post("Basket", garden)
	if stall == null or basket == null:
		return
	stall.owner_uid = 0
	basket.owner_uid = 0
	_staff_post(basket)
	var at := garden + Vector2i(side * _rng.randi_range(1, 5), 0)
	if _place("Chest", at):
		_boxes.append(at)
		_world.machines[at].owner_uid = 0
		_heap(_world.machines[at])
	_farm_book.state(0)["hearts"] = _rng.randi_range(0, 40)


## Набить сундук урожаем, который в этом крае покупают.
func _heap(box: Node) -> void:
	var crops: Array = _farm_book.goods(_world.biome, 5).map(func(row: Array) -> int: return row[0])
	crops = crops.filter(func(id: int) -> bool: return _farm_book.is_harvest(id))
	for k in box.slots.size():
		box.slots[k] = ItemStack.new(crops[_rng.randi_range(0, crops.size() - 1)], _rng.randi_range(10, 40)) if k < 4 else ItemStack.new()


func _parcel() -> ItemStack:
	if _rng.randi_range(0, 1) == 0:
		return super()
	var id: int = FARM_THINGS[_rng.randi_range(0, FARM_THINGS.size() - 1)]
	return ItemStack.new(id, _rng.randi_range(1, mini(root.get_node("DB").item_max_stack(id), 9)))


# ------------------------------------------------------------------ ДЕЛА

func _deed() -> Array:
	if _poor and _buy.fish > 1:
		_buy.fish = 0
		return ["purse", 0, _voyage.bought_day]
	if _hero.inv.count_of(IDs.I.STALL) > 0:
		return _put_down(IDs.I.STALL, _world.world_to_cell(_target()))
	match _rng.randi_range(0, 33):
		0, 1, 2, 3:
			return _later([20.0, 45.0, 61.0, 130.0, 310.0, 310.0, 310.0][_rng.randi_range(0, 6)])
		4:
			_game.day_number += 1
			return ["day", _game.day_number]
		5, 6:
			if not _world.beams.dirty:
				_game.time_of_day = [0.3, 0.3, 0.62, 0.62, 0.7][_rng.randi_range(0, 4)]
				return ["clock", _game.time_of_day]
		7, 8:
			return _raise()
		9, 10:
			return _remove()
		11, 12:
			if _staffed:
				return _hire(_world.cell_to_world(_near(70)))
		13, 14:
			var tubs: Array = _world.machines.values().filter(func(m: Node) -> bool: return m.kind == "Pail")
			if not tubs.is_empty():
				var tub: Node = tubs[_rng.randi_range(0, tubs.size() - 1)]
				tub.fish = _catch()
				return ["fish", tub.cell, tub.fish]
		15, 16:
			var ponds: Array = range(_game.waters.size())
			if _rng.randi_range(0, 2) > 0:
				ponds = ponds.filter(func(i: int) -> bool: return _game.waters[i]["wild"] < 0)
			if not ponds.is_empty():
				return _restock(ponds[_rng.randi_range(0, ponds.size() - 1)], [0.0, 0.0, 1.0, 3.0, 9.0][_rng.randi_range(0, 4)])
		17:
			if not _world.terminals.is_empty():
				return _read(_world.terminals[_rng.randi_range(0, _world.terminals.size() - 1)])
		18:
			_buy.fish = 0 if _poor else _rng.randi_range(0, 120)
			return ["purse", _buy.fish, _voyage.bought_day]
		19:
			if not _boxes.is_empty():
				var number: int = _rng.randi_range(0, _boxes.size() - 1)
				_heap(_world.machines[_boxes[number]])
				return ["chest", number, _world.machines[_boxes[number]].slots.map(_numbers)]
		20:
			_game.blueprints = _game.blueprint_order().duplicate()
			return ["signal", _game.objective_stage, _game.stats_ore, _game.nights_survived, _game.signal_sent, _game.relay_active,
					_game.relay_timer, Array(_game.blueprints)]
		21, 22, 23, 24, 25, 26, 27, 28:
			return _obey()
	return super()


func _later(jump: float) -> Array:
	_game.game_time += jump
	_hud._bag_t -= jump
	return ["later", jump]


## Сделать то, о чём просит карточка: так каждое дело проходит все свои шаги. За грузом и припасами котик не
## спешит: дело встанет, и карточка вспомнит о дворе.
func _obey() -> Array:
	if _hud.card_text.begins_with("Собери груз") or _hud.card_text.begins_with("Собери припасы"):
		return _later(310.0)
	var item: int = maxi(0, _hud.card_icon)
	var at := _target()
	var c: Vector2i = _world.world_to_cell(at)
	match _hud.card_text.get_slice(" ", 0):
		"Сделай":
			if item == IDs.I.STALL:
				return _later(310.0)
			var recipe: Dictionary = root.get_node("DB").find_recipe_for(item)
			for id: int in recipe["in"]:
				_hero.inv.remove_id(id, recipe["in"][id])
			_hero.inv.add(item, 1)
			return ["craft", item]
		"Собери", "Добудь", "Возьми", "Подбери":
			var short: int = maxi(1, _hud.card_need - _hud.card_have)
			_hero.inv.add(item, short)
			return ["give", [[item, short]]]
		"Поставь":
			if item == IDs.I.RAINBOW_CORE:
				_voyage.loaded_for = ""   # с грузом в трюме карточка говорит только о котолёте
				return ["rocket", _voyage.fuel, ""]
			return _put_down(item, c)
		"Неси", "Построй", "Загрузи":
			_pack()   # отнёс и собирает снова
			return ["bag", _hero.inv.slots.map(_numbers)]
		"Отнеси":
			_help()
			return ["help", _game.village.duplicate(true)]
		"Зачерпни":
			return _swap_bucket(IDs.I.BUCKET, IDs.I.BUCKET_WATER)
		"Поймай":
			return _swap_bucket(IDs.I.BUCKET_WATER, IDs.I.BUCKET_FISH)
		"Выпусти":
			for m: Node in _world.machines.values():
				for i in _game.waters.size():
					if m.kind == "Rod" and at in [_world.cell_to_world(m.cell), _world.cell_to_world(m.cell + m.water)] \
							and _game.waters[i]["cell"] == m.pond_anchor:
						_hero.inv.remove_id(IDs.I.BUCKET_FISH, 1)
						return _restock(i, _hud.card_have + 1.0)
		"Прочитай", "Найди":
			if _world.terminals.has(c):
				return _read(c)
		"Сними":
			if _world.machines.has(c):
				return _take(c)
		"Почини":
			_world.machines[c].raid_restart()
			return ["mend", c]
		"Жди":
			if not _world.beams.dirty:
				_game.time_of_day = 0.7
				return ["clock", 0.7]
		"Веди":
			_hero.global_position = at
			return ["move", at]
		"Расколдуй":
			return _hire(at)
	return ["rest"]


## Куда ведёт карточка, а не ведёт никуда — где стоит котик.
func _target() -> Vector2:
	return _hud.card_at if _hud.card_at != Vector2.INF else _hero.global_position


func _swap_bucket(from: int, to: int) -> Array:
	_hero.inv.remove_id(from, 1)
	_hero.inv.add(to, 1)
	return ["trade", from, to]


func _hire(at: Vector2) -> Array:
	_workers.hire(_hero, at)
	return ["hire", at]


func _read(c: Vector2i) -> Array:
	_world.terminals.erase(c)
	_game.tasks_done += 1
	return ["read", c, _game.tasks_done]


## Сколько рыбы станет в водоёме. Рыбка из ведра, если она была, — уже там.
func _restock(number: int, fish: float) -> Array:
	_game.waters[number]["fish"] = minf(fish, _game.waters[number]["cap"])
	return ["stock", number, _game.waters[number]["fish"], _hero.inv.count_of(IDs.I.BUCKET_FISH)]


## Котик поставил постройку: рядом с другой или где придётся.
func _raise() -> Array:
	var kind: String = YARD[_rng.randi_range(0, YARD.size() - 1)]
	var c := _near(70)
	var posts: Array = _world.machines.values().filter(func(m: Node) -> bool: return m.kind in YARD)
	if not posts.is_empty() and _rng.randi_range(0, 2) > 0:
		c = posts[_rng.randi_range(0, posts.size() - 1)].cell + Vector2i(_rng.randi_range(-7, 7), -_rng.randi_range(0, 2))
	return ["raise", kind, c, IDs.I.NONE] if _build_own(kind, c) else ["rest"]


func _build_own(kind: String, c: Vector2i) -> bool:
	if not _place(kind, c):
		return false
	_hero._stamp_placed(kind, c)
	if kind == "Stall":
		var stall: Node = _world.machines[c]
		stall._rng.seed = _bits(stall._next_t).to_int()
	return true


## Поставить вещь из рюкзака там, куда показывает карточка, или рядом.
func _put_down(item: int, at: Vector2i) -> Array:
	var kind: String = root.get_node("DB").item_place(item).trim_prefix("machine:")
	for i in 40 if kind in YARD + ["Storage"] else 0:
		var c := at + Vector2i(_rng.randi_range(-4, 4), -_rng.randi_range(0, 3))
		if _build_own(kind, c):
			_hero.inv.remove_id(item, 1)
			return ["raise", kind, c, item]
	return ["rest"]


## Котик забрал свою постройку. Прилавок остаётся, и сундуки из списка — тоже: по нему их набивают. И копилки
## с рыбками: их игра отдала бы в кошелёк того, кто снимает эталон.
func _remove() -> Array:
	var yard: Array = _world.machines.keys().filter(func(c: Vector2i) -> bool:
		var m: Node = _world.machines[c]
		var full: bool = m.kind == "Pail" and m.fish > 0
		return m.kind in YARD and m.kind != "Stall" and not _boxes.has(c) and int(m.owner_uid) == 0 and not full)
	return _take(yard[_rng.randi_range(0, yard.size() - 1)]) if not yard.is_empty() else ["rest"]


func _take(c: Vector2i) -> Array:
	var m: Node = _world.machines[c]
	var before: Array = _save._item_nodes()
	_hero._try_pickup(c)
	if m.is_queued_for_deletion():
		m.free()
	var tosses := PackedFloat64Array()
	for e: Node2D in _save._item_nodes():
		if not before.has(e):
			tosses.append_array([e.vel.x, e.vel.y, e.count])
	return ["take", c, tosses]


## Удочка смотрит на воду, а прилавок вокруг себя раз в две секунды.
func _wait_after(deed: Array) -> int:
	var looks: bool = deed[0] == "stock" or deed[0] == "raise" and deed[1] in ["Rod", "Stall"]
	return 121 if looks and _rng.randi_range(0, 1) == 0 else super(deed)


func _ask(touch: bool) -> Array:
	for m: Node in _world.machines.values():
		if m.kind == "Stall":
			m._far_at = -1.0   # об урожае вдали прилавок помнит пять секунд
	return super(touch)
