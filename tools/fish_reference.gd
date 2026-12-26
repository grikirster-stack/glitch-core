extends "res://tools/work_reference.gd"
## Эталон ADR-037: рыбалка. В каждом крае — берег: озеро мира или лужа двора, рядом свой пруд, у воды
## удочки, копилки и сундуки с плодами. Котик ловит лапками рыбок и рачков, закидывает удочку и тянет,
## когда клюёт, носит вёдрами воду и мальков, кормит рыбу, ставит и забирает удочки. Воду то черпают, то
## заваливают камнем, рыба кончается и подрастает, на удочки приходят работники.
## В engine/target/fish.bin — файлы, ввод, что вышло после каждого кадра и таблица правил запаса. То же
## самое повторяет engine/examples/verify_fish.rs.
##
##     python3 -B tools/ci_tool.py res://tools/fish_reference.gd --quit-after 2

const FISH_OUTPUT := "res://engine/target/fish.bin"
const FISH_SECONDS := 40
const TACKLE: Array[int] = [IDs.I.BUCKET, IDs.I.BUCKET_WATER, IDs.I.BUCKET_FISH, IDs.I.APPLE, IDs.I.SEED_SPRUCE, IDs.I.WORK_ROD,
	IDs.I.FISH_PAIL, IDs.I.STONE, IDs.I.NONE, IDs.I.NONE]
const POURS: Array[int] = [0, 1, 1, 2, 2, 2]
const TREATS: Array[int] = [IDs.I.APPLE, IDs.I.CHERRY, IDs.I.COCONUT, IDs.I.MUSHROOM, IDs.I.SEED_SPRUCE]
const PLANS: Array[String] = ["catch", "catch", "cast", "cast", "cast", "feed", "bucket", "bucket", "build", "take", "swim"]
## Что говорит ведро с рыбкой: остальное о вёдрах подбирает клиент.
const RELEASED: Array[String] = ["Рыбка выпущена", "В этом водоёме", "Пруда тут нет"]
## Свои пруды бывают такими: в большом рыбак ловит рыбку за четверть минуты.
const PONDS: Array[Vector2i] = [Vector2i(6, 3), Vector2i(12, 4), Vector2i(12, 4)]

## Озеро: левый край, ширина, уровень, глубина. Свой пруд — прямоугольник воды слева от него.
var _lake: Array = []
var _pond := Rect2i()


func _run() -> void:
	_seconds = FISH_SECONDS
	_prepare()
	_open_farm()
	_play_rooms(FISH_OUTPUT, "Рыбалка")


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for start: String in RELEASED:
		if text.begins_with(start):
			_heard.append(text)


func _finish(path: String, data: Dictionary) -> void:
	data["rules"] = _rules()
	super(path, data)


## Правила запаса: рыбы и случай, сколько ловит рыбак и через сколько клюнет, и сколько вёдер не хватает.
func _rules() -> Dictionary:
	var trips := PackedFloat64Array()
	for i in 400:
		var fish := _rng.randf_range(0.0, 26.0)
		var luck := _rng.randf()
		trips.append_array([fish, luck, _fishery.worker_trip(fish), _fishery.bite_time(fish, luck)])
	var buckets := PackedInt32Array()
	for cap in Balance.FISH_POND_CAP + 6:
		buckets.append(_fishery.buckets_short(cap))
	return {"trips": trips, "buckets": buckets}


# ------------------------------------------------------------------ БЕРЕГ

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	_game.farm = {}
	_game.workers_waiting = {}
	_game.waters = []
	_game.waters_key = ""
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_game.time_of_day = [_rng.randf_range(0.1, 0.5), 0.6, 0.035][_rng.randi_range(0, 2)]
	_game.day_number = _rng.randi_range(2, 9)
	_game.game_time = _rng.randf_range(300.0, 9000.0)
	var lakes: Array = _world.lakes
	# В Адском краю озёр нет: там только свой пруд у лагеря. На лугу последняя — лужа двора.
	_lake = lakes[[0, lakes.size() - 1][_rng.randi_range(0, 1)]] if not lakes.is_empty() \
			else [_world.beacon_cell.x + 9, 0, _world.beacon_cell.y + 1, 0]
	_shore()
	_hero.global_position = _world.cell_to_world(Vector2i(_lake[0] - 3, _lake[2] - 2))
	_hero.vel = Vector2.ZERO
	_hero.hp = 90.0
	_hero.invuln = 0.0
	_hero.perks = 0
	for i in _hero.inv.slots.size():
		var known: bool = i < TACKLE.size() and TACKLE[i] != IDs.I.NONE
		_hero.inv.slots[i] = ItemStack.new(TACKLE[i], _rng.randi_range(3, 9)) if known else ItemStack.new()
	return _save.encode(_save.gather())


## Ровный берег по обе стороны озера, слева вырыт пруд. У воды удочки, на берегу хозяйство.
func _shore() -> void:
	var left: int = _lake[0]
	var level: int = _lake[2]
	var right: int = left + _lake[1]
	_pond.size = PONDS[_rng.randi_range(0, PONDS.size() - 1)]
	_pond.position = Vector2i(left - 4 - _pond.size.x, level)
	_yard = Rect2i(_pond.position.x - 5, level - 7, _pond.size.x + _lake[1] + 21, 14)
	for x in range(_yard.position.x, _yard.end.x):
		if x >= left and x < right:
			continue
		for y in range(_yard.position.y, level + 5):
			_world.set_tile(x, y, IDs.T.AIR if y < level else IDs.T.SAND if y < level + 2 else IDs.T.DIRT)
	for x in range(_pond.position.x, _pond.end.x):
		for y in range(_pond.position.y, _pond.end.y):
			_world.set_tile(x, y, IDs.T.WATER)
	_fishery.ensure()
	_fishery.add(_fishery.body_at(_pond.position), [0, 1, 2, 5, 24, 24][_rng.randi_range(0, 5)])
	for x: int in [_pond.position.x - 1, _pond.position.x - 2, _pond.end.x, _pond.end.x + 1, left - 1, right, right + 1]:
		if _rng.randi_range(0, 4) > 0:
			_place("Rod", Vector2i(x, level - 1))
	for x: int in [left - 2, _pond.position.x - 4, right + 3]:
		_place("Pail", Vector2i(x, level - 1))
	for x: int in [_pond.position.x - 3, right + 4]:
		var chest := _place("Chest", Vector2i(x, level - 1))
		if chest != null:
			chest.slots[0] = ItemStack.new(TREATS[_rng.randi_range(0, 4)], _rng.randi_range(1, 9))
	for i in 2:
		_order_light(Vector2i([left - 1, _pond.end.x][i], level - 1))
	_staff()


## Живая рыбка или рачок, до которых можно дойти. `{}` — таких нет.
func _any_critter() -> Dictionary:
	var seen: Array = _world.water_life.critters.filter(func(c: Dictionary) -> bool:
		return c["gone"] <= 0.0 and _yard.has_point(_world.world_to_cell(c["pos"])))
	return seen[_rng.randi_range(0, seen.size() - 1)] if not seen.is_empty() else {}


# ------------------------------------------------------------------ СМЕНА

## Стоит ли поплавок героя на воде: тогда от удочки его лучше не уводить.
func _is_fishing() -> bool:
	return _world.machines.values().any(func(m: Node2D) -> bool: return m.kind == "Rod" and m.cast != m.Cast.IDLE)


## Что случилось на берегу в начале секунды.
func _happen() -> Array:
	var all: Array = _world.machines.values()
	match _rng.randi_range(7 if _is_fishing() and _rng.randi_range(0, 20) > 0 else 0, 13):
		0, 1, 2, 3:
			var c := _any_critter()
			if not c.is_empty():
				var at: Vector2 = c["pos"] + Vector2(_rng.randf_range(-24.0, 24.0), _rng.randf_range(-18.0, 4.0))
				if not _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
					_hero.global_position = at
					_hero.vel = Vector2.ZERO
					_plan = "catch"
					_plan_left = _rng.randi_range(12, 40)
					return ["stand", at]
		4, 5, 6:
			var number := _pick(["Rod", "Rod", "Pail"])
			if number >= 0:
				var at: Vector2 = _world.cell_to_world(all[number].cell) + Vector2(_rng.randf_range(-20.0, 20.0), -3.5)
				if not _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
					_hero.global_position = at
					_hero.vel = Vector2.ZERO
					_mark = all[number]
					if _rng.randi_range(0, 1) == 0:
						_plan = "cast"
						_plan_left = 450
						_take_tackle()
					return ["stand", at]
		7:
			# Воду черпают, наливают, морозят и заваливают.
			var own: bool = _lake[1] == 0 or _rng.randi_range(0, 1) == 0
			var water: Rect2i = (_pond if own else Rect2i(_lake[0], _lake[2], _lake[1], _lake[3])).grow(1)
			var at := water.position + Vector2i(_rng.randi_range(0, water.size.x - 1), _rng.randi_range(0, water.size.y - 1))
			if not _world.machines.has(at) and _world.world_to_cell(_hero.global_position).distance_to(at) > 2.0:
				var id: int = [IDs.T.AIR, IDs.T.AIR, IDs.T.WATER, IDs.T.WATER, IDs.T.ICE, IDs.T.STONE][_rng.randi_range(0, 5)]
				_world.set_tile(at.x, at.y, id)
				return ["tile", at.x, at.y, id]
		8, 9:
			var number := _rng.randi_range(0, _game.waters.size() - 1)
			var e: Dictionary = _game.waters[number]
			e["fish"] = [_rng.randf_range(0.0, 3.0), _rng.randf_range(0.0, 13.0), 24.0, 24.0][_rng.randi_range(0, 3)]
			e["fed"] = [0.0, _rng.randf_range(0.0, 3.0)][_rng.randi_range(0, 1)]
			return ["stock", number, e["fish"], e["fed"]]
		10:
			# Пойманные вернутся скорее.
			var critters: Array = _world.water_life.critters
			for i in critters.size():
				if critters[i]["gone"] > 1.0:
					critters[i]["gone"] = _rng.randf_range(0.0, 1.0)
					return ["return", i, critters[i]["gone"]]
		11:
			var number := _pick(["Chest"])
			if number >= 0:
				for i in all[number].slots.size():
					var full: bool = i < _rng.randi_range(0, 3)
					all[number].slots[i] = ItemStack.new(TREATS[_rng.randi_range(0, 4)], _rng.randi_range(1, 4)) if full \
							else ItemStack.new()
				return ["chest", number, all[number].slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])]
		12:
			var at: Vector2 = _world.cell_to_world(_free())
			_workers.hire(_hero, at)
			return ["hire", at]
		13:
			var number := _pick(["Rod", "Pail", "Lever"])
			if number >= 0 and _rng.randi_range(0, 3) == 0:
				return ["break", number, _break(all[number])]
	return []


# ------------------------------------------------------------------ КОТИК

## Затея на секунду-другую: поймать лапками, порыбачить, покормить, почерпать, поставить, забрать.
func _decide() -> void:
	_hero._void_e_prev = true   # E мимо построек открыла бы рюкзак
	_plan_left -= 1
	if _plan_left <= 0:
		_plan = PLANS[_rng.randi_range(0, PLANS.size() - 1)]
		_plan_left = _rng.randi_range(200, 500) if _plan == "cast" else _rng.randi_range(12, 50)
		_take_tackle()
		_held[KEY_D] = _plan == "swim" and _rng.randi_range(0, 1) == 0
		_held[KEY_A] = _plan == "swim" and not _held[KEY_D]
		_held[KEY_SPACE] = _plan == "swim" and _rng.randi_range(0, 2) == 0
	if _plan == "cast":
		_held[KEY_E] = _pulls() and _is_safe()
	else:
		_held[KEY_E] = _plan in ["catch", "feed"] and _plan_left % 12 < 3 and _is_safe()
	var pulse: bool = _plan_left % 12 < 3
	_held[KEY_X] = _plan == "take" and pulse
	_buttons[MOUSE_BUTTON_RIGHT] = _plan in ["bucket", "build"] and pulse
	for m: Node2D in _world.machines.values():
		if "_interact_frame" in m:
			m._interact_frame -= 1   # кадры физики здесь стоят, а по ним постройки узнают новое нажатие
	_hero.test_input["mouse"] = _aim


## Что взять в лапу и куда показать.
func _take_tackle() -> void:
	var busy: bool = _rng.randi_range(0, 4) == 0
	var rods: Array = _world.machines.values().filter(func(m: Node2D) -> bool:
		return m.kind == "Rod" and (busy or m.worker <= 0) and m.global_position.distance_to(_hero.global_position) < 60.0)
	_aim = _hero.global_position + Vector2(_rng.randf_range(-4.0, 4.0), _rng.randf_range(-2.0, 3.0)) * 16.0
	match _plan:
		"bucket":
			_hero.inv.selected = POURS[_rng.randi_range(0, POURS.size() - 1)]
			return
		"build":
			_hero.inv.selected = _rng.randi_range(5, 6)
			return
		"feed":
			_hero.inv.selected = _rng.randi_range(3, 4)
		_:
			_hero.inv.selected = [1, 8, 8, 9][_rng.randi_range(0, 3)]
	if not rods.is_empty():
		_aim = rods[_rng.randi_range(0, rods.size() - 1)].global_position


## Закинуть, а потом ждать и тянуть. Иногда рано, иногда поздно.
func _pulls() -> bool:
	var rod: Node2D = _world.machines.get(_world.world_to_cell(_aim))
	if rod == null or rod.kind != "Rod" or _held[KEY_E]:
		return false
	match rod.cast:
		rod.Cast.IDLE:
			return _rng.randi_range(0, 40) == 0
		rod.Cast.CAST:
			return _rng.randi_range(0, 2500) == 0
	return _rng.randi_range(0, 60) == 0


## E не откроет окна и не заговорит с жителем. Рыбка рядом отбирает её у сундука и двери.
func _is_safe() -> bool:
	_hero.building_cell = _hero._aim_cell(_aim)
	var target: Dictionary = _hero.interact_target()
	var kind: String = target.get("kind", "")
	var near: bool = _world.water_life.near(_hero.global_position, 14.0) >= 0
	return kind in ["", "pail", "dismantle"] or kind == "workplace" and not _panel.wants(target["node"], _hero) \
			or near and kind in ["chest", "door", "logic", "burner"]
