extends "res://tools/work_reference.gd"
## Эталон ADR-037: «Пока тебя не было». Двор тот же, что в work_reference.gd, а в нём ещё саженцы, бочки и ростки
## света под горелками: у одних топлива мало, другим уголь дают сундук вплотную или тележка, в третий луч
## подмешан коллектор. В норах живут черви, кормушки у них пустые, полные и с сундуком, из которого их
## кормили при хозяине. Файл мира полежал от одиннадцати минут до четырёх часов, и настоящий `Away.welcome`
## даёт миру прожить это время. Одни края ждали котика в своём слоте, пока он был в другом.
## В engine/target/away.bin — файлы, что пауза обещала до ухода, что игра сказала по возвращении, каким стал мир
## и сколько руды отросло за следующие секунды. То же самое повторяет engine/examples/verify_away.rs.
##
##     python3 -B tools/ci_tool.py res://tools/away_reference.gd --quit-after 2

const AWAY_OUTPUT := "res://engine/target/away.bin"
const NOW := 1_798_000_000
const YARDS := 3
## Столько кадров мир живёт после загрузки: за это время руда отрастает.
const FRAMES := 180

## Срубить дерево и решить о семечке своим случаем. За стволом в ноше идут семечко, если выпало, и плоды.
const FELL := """

static var dice := RandomNumberGenerator.new()


func _fell(i: int) -> Array:
	var info: Dictionary = Game._plant_info(i)
	var fruits := int(Game.flora_at(i) > 0)
	var got: Array = Game.plant_fell(i)
	if got.is_empty():
		return got
	var trunk: int = 1 + info.get("extra", []).size()
	if got.size() - trunk > fruits:
		got.remove_at(trunk)
	if dice.randf() < float(info.get("seed2", 0.0)):
		got.insert(trunk, [int(info["seed"]), 1])
	return got
"""

var _away: GDScript
var _lumber: GDScript
var _buds := 0


func _run() -> void:
	_prepare()
	_open_farm()
	_away = load("res://scripts/core/away.gd")
	_away.now_override = NOW
	# Выпадет ли лесорубу второе семечко, решает общий случай игры, а у ядра он свой. Бросаем заново, как ядро.
	_lumber = load("res://scripts/machines/work_lumber.gd")
	_lumber.source_code = _lumber.source_code.replace("_carry = Game.plant_fell(_plant_i)", "_carry = _fell(_plant_i)") + FELL
	if _lumber.reload() != OK:
		printerr("Пенёк не собрался")
		quit(1)
		return
	var cases: Array = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in biomes.size() * YARDS:
		_rng.seed = 9000 + i
		seed(9000 + i)
		_threat._rng.seed = 9000 + i
		var file := _build_room(SEEDS[(i / biomes.size() + i) % SEEDS.size()], biomes[i % biomes.size()], true)
		if not _open(file):
			return
		cases.append(_leave(file, i))
	print("Пока тебя не было — %d дворов, ростков света %d, отдых в среднем %d мс" % [cases.size(), _buds,
			_spent / cases.size() / 1000])
	_finish(AWAY_OUTPUT, {"cases": cases})


# ------------------------------------------------------------------ ДВОР

func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	if _rng.randi_range(0, 2) > 0:
		_mine()
	for m: Node2D in _world.machines.values():
		if m.kind == "Pail" and _rng.randi_range(0, 1) == 0:
			m.fish = _rng.randi_range(10, 60)
	for i in 3:
		_place("Barrel", _free())
	for i in 5:
		_greenhouse()
	for i in 6:
		_seedling()
	for i in 4:
		_warren(_free())
	for m: Node2D in _world.machines.values():
		if m.kind == "WormFeeder" and _rng.randi_range(0, 1) == 0:
			_supply(m)


## Сундук с лакомствами, из которого кормушку наполнял раздатчик. Иногда его уже убрали.
func _supply(feeder: Node2D) -> void:
	var c: Vector2i = feeder.cell + Vector2i(_rng.randi_range(-4, 4), _rng.randi_range(-2, 2))
	feeder.fed_from(c)
	if _rng.randi_range(0, 5) == 0:
		return
	var chest := _place("Chest", c)
	if chest != null and _rng.randi_range(0, 5) > 0:
		chest.slots[_rng.randi_range(0, 23)] = ItemStack.new(_feed(), _rng.randi_range(1, 30))
		chest.slots[_rng.randi_range(0, 23)] = ItemStack.new(_feed(), _rng.randi_range(1, 30))


## Росток света и горелка напротив, а бывает, и тележка с углём или коллектор на том же луче.
func _greenhouse() -> void:
	var way := WAYS[_rng.randi_range(0, 3)]
	var far := _rng.randi_range(2, 5)
	var c := _free()
	for k in range(0, far + 1):
		if not _empty(c + way * k):
			return
	var bud := _place("LightBud", c)
	if bud == null:
		return
	_buds += 1
	bud.grow = [0.0, 0.0, _rng.randf_range(0.0, 0.9)][_rng.randi_range(0, 2)]
	bud.share[1 << _rng.randi_range(0, 2)] = bud.grow
	bud.owner_uid = 0
	var lamp := _place("Burner", c + way * far)
	if lamp == null:
		return
	lamp.dir = (WAYS.find(way) + 2) % 4
	lamp.fuel.clear()
	lamp.burn_left = 0.0
	if _rng.randi_range(0, 3) > 0:
		lamp.add_fuel(FUEL[_rng.randi_range(0, 2)], [_rng.randi_range(1, 3), 12][_rng.randi_range(0, 1)])
		lamp.add_fuel(FUEL[_rng.randi_range(0, 2)], _rng.randi_range(1, 4))
	lamp.enabled = _rng.randi_range(0, 7) > 0
	var side := Vector2i(way.y, way.x)
	match _rng.randi_range(0, 3):
		0:
			var box := _place("Chest", c + way * far + side)
			if box != null:
				box.owner_uid = 0
				box.slots[0] = ItemStack.new(FUEL[_rng.randi_range(0, 2)], _rng.randi_range(1, 30))
		1:
			_place("Collector", c + side * 2)
		2:
			var cart := _place("Cart", c + way * (far + 2))
			if cart != null:
				cart.dir = (WAYS.find(way) + 2) % 4
				cart.owner_uid = 0
				var box := _place("Chest", c + way * (far + 3))
				if box != null:
					box.owner_uid = 0
					box.stash = false
					box.slots[0] = ItemStack.new(FUEL[_rng.randi_range(0, 2)], _rng.randi_range(4, 40))


## Росток дерева, посаженный давно, только что или в первые минуты игры.
func _seedling() -> void:
	var x := _rng.randi_range(_yard.position.x + 2, _yard.end.x - 3)
	var y := _yard.end.y - 7
	while y < _yard.end.y - 1 and not _world.is_solid_cell(Vector2i(x, y)):
		y += 1
	if _empty(Vector2i(x, y - 1)):
		var born: float = maxf(0.0, _game.game_time - _rng.randf_range(0.0, 400.0))
		_world.add_planted(GROVE[_rng.randi_range(0, GROVE.size() - 1)], x, y, born, 0, "")


# ------------------------------------------------------------------ КОТИК УШЁЛ И ВЕРНУЛСЯ

func _leave(file: PackedByteArray, number: int) -> Dictionary:
	var flew: bool = number % 4 == 3
	var rest: int = [660, 1500, 4000, 14000][_rng.randi_range(0, 3)] if not flew else [301, 301, 950, 2500][_rng.randi_range(0, 3)]
	var case := {"file": file, "skills": Skills.pack(_hero.skills), "rest": rest, "flew": flew, "promise": _away.preview()}
	_lumber.dice.seed = _world.world_seed ^ _bits(_game.game_time).to_int()   # как у ядра сразу после загрузки
	_heard = []
	var before: Array = _save._item_nodes()
	var start := Time.get_ticks_usec()
	_away.welcome(NOW - rest, flew)
	_spent += Time.get_ticks_usec() - start
	var tosses := PackedFloat64Array()
	for e: Node2D in _save._item_nodes():
		if not before.has(e):
			tosses.append_array([e.vel.x, e.vel.y, e.count])
	var got: Dictionary = _away.got
	case.merge({
		"tosses": tosses,
		"numbers": _numbers_of(got),
		"goods": _pairs(got["farm"].get("goods", {})),
		"ripe": _pairs(got["ripe"]),
		"worms": got["farm"].get("worms", []).map(func(w: Dictionary) -> Array:
			return [w["name"], w["trips"], int(w["grew"]), w["why"]]),
		"report": _away.report.duplicate(true),
		"news": _away.farm_lines(got["farm"], got["dawns"]) + _away.light_lines(got["light"]) + _away.world_lines(got),
		"timers": _game._flora_t.duplicate(),
		"save": var_to_bytes(_save.gather()),
		"later": _away.preview(),
	})
	# Руда отрастает уже в игре. Иногда её перебивает рассвет.
	_world._lava_timer = 0.0
	_world.lava_ticks = 0
	var said: Array = []
	for frame in FRAMES:
		_frame()
		var grown: Dictionary = _world.take_rest_regrow()
		if not grown.is_empty():
			said.append([frame, _away.ore_line(grown)])
	case["ore"] = said
	case["tiles"] = _world.tiles.duplicate()
	case["dawns"] = _world.ore_regrow_dawns
	return case


func _numbers_of(got: Dictionary) -> Array:
	var farm: Dictionary = got["farm"]
	var light: Dictionary = got["light"]
	return [got["grown"], got["water"], got["fish"], got["dawns"], int(got["ore"]), farm.get("crew", 0), farm.get("shifts", 0),
			farm.get("idle", 0), farm.get("pay", 0), farm.get("caught", 0), int(farm.get("full", false)), int(farm.get("pail_full", false)),
			int(farm.get("done", false)), farm.get("short", 0), light.get("opened", 0), light.get("starved", 0),
			light.get("growing", 0), farm.get("worm_trips", 0)]


func _pairs(counts: Dictionary) -> Array:
	var ids: Array = counts.keys()
	ids.sort()
	return ids.map(func(id: int) -> Array: return [id, counts[id]])
