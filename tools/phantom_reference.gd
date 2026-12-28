extends "res://tools/play_reference.gd"
## Эталон ADR-037: ночь у базы. В каждом крае инструмент ставит у лагеря горелки, маяки всех цветов
## и решётки на вентиляции, а котика — то на базе, то в пещере. Потом наступает ночь: теней выпускает
## и директор, и сам инструмент. Котик ходит, шумит, копает, бьёт теней когтями и импульсом, сирена
## и сторож у копилки их пугают, мир вокруг меняется.
## В engine/target/phantom.bin — файлы миров, ввод и что делают каждая тень и каждый ниндзя после
## каждого кадра. То же самое повторяет engine/examples/verify_phantom.rs.
##
##     python3 -B tools/ci_tool.py res://tools/phantom_reference.gd --quit-after 2

const NIGHT_OUTPUT := "res://engine/target/phantom.bin"
const WAYS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]
## Цвета маяков базы: красный, синий, жёлтый, пурпурный, голубой.
const BEACONS: Array[int] = [1, 4, 3, 5, 6]
const RUBBLE: Array[int] = [IDs.T.AIR, IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.DIRT, IDs.T.LIGHT_CRYSTAL, IDs.T.AIRLOCK_OPEN,
	IDs.T.WATER]
## Что игра говорит о ниндзя. Место в списке — бит в `_told`.
const NEWS: Array[String] = ["Пришли котики-ниндзя клана", "Чары треснули!", "В рецептах появились корзина и тележка",
	"Мяу, спасибо!", "Звёздочка воткнулась рядом!"]

## Сколько ночей и сколько секунд длится каждая.
var _nights := 8
var _length := 40


func _run() -> void:
	_prepare()
	_spend_nights(NIGHT_OUTPUT, "Ночь у базы", 5000)


## Скрипт игры с заменами в тексте. Каждая должна найтись.
func _rewrite(path: String, swaps: Array) -> GDScript:
	var script: GDScript = load(path)
	for pair: Array in swaps:
		assert(script.source_code.contains(pair[0]), pair[0])
		script.source_code = script.source_code.replace(pair[0], pair[1])
	if script.reload() != OK:
		printerr("Не собрался ", path)
		quit(1)
	return script


## Табло помнит, когда поставили рекорд. Секундомер у каждого запуска свой, а часы мира — одни. Канатка уже
## стоит, и на другой код она переходит только заново.
func _tame_scoreboard() -> void:
	var world := root.get_node("World")
	world.cableway.free()
	world.cableway = _rewrite("res://scripts/world/cableway.gd",
			[["Time.get_ticks_msec()", "int(Game.game_time * 1000.0)"]]).new()
	world.add_child(world.cableway)


func _hear(text: String, _color: Color) -> void:
	for i in NEWS.size():
		if text.contains(NEWS[i]):
			_told |= 1 << i
			return


## more — что ещё положить в выгрузку.
func _spend_nights(output: String, title: String, luck: int, more: Dictionary = {}) -> void:
	_game.connect("notification", _hear)   # так же зовут и метод узла, через точку не подключиться
	var nights: Array = []
	var frames := 0
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in _nights:
		_rng.seed = luck + i
		seed(luck + i)   # этим случаем игра подбрасывает выпавшие вещи
		var file := _build_base(SEEDS[i % SEEDS.size()], biomes[i % biomes.size()], i)
		if not _open(file):
			return
		var night := _dress(i)
		night["file"] = file
		night["skills"] = Skills.pack(_hero.skills)
		night["seconds"] = _spend_night()
		night["lived"] = var_to_bytes(_gather())
		nights.append(night)
		frames += _length * 60
	print("%s — %d миров, %d кадров, кадр %d мкс" % [title, nights.size(), frames, _spent / frames])
	_finish(output, {"nights": nights}.merged(more))


## Мир, каким он стал.
func _gather() -> Dictionary:
	return _save.gather()


# ------------------------------------------------------------------ БАЗА

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_generate(seed_value, biome)
	_game.day_number = [3, 4, 6, 8, 2, 5, 7, 9][number]
	if number == 0:
		_game.time_of_day = 0.65   # ещё сумерки: тени выйдут через пять секунд, а вентиляции уже гудят
	var left: int = _world.beacon_cell.x + 6
	var floor_y: int = _world.surface[left + 16]
	for x in range(left, left + 34):
		for y in range(floor_y - 7, floor_y + 1):
			_world.set_tile(x, y, IDs.T.STONE if y == floor_y else IDs.T.AIR)
	for i in BEACONS.size():
		if _rng.randi_range(0, 3) > 0:
			_beacon(Vector2i(left + 2 + i * 6, floor_y - 1), BEACONS[i])
	for kind: String in ["Burner", "Burner", "Burner", "Accumulator", "Mirror", "Prism", "Chest"]:
		_build(kind, Vector2i(left + _rng.randi_range(0, 33), floor_y - _rng.randi_range(2, 4)))
	_bank(Vector2i(left + _rng.randi_range(1, 32), floor_y - 1))
	if number % 2 == 0:
		_watch(Vector2i(left + _rng.randi_range(1, 32), floor_y - 1))
	for i in 3:
		# Поодаль от маяков: у базы воровка до копилки не доживает.
		var x := left + 50 + i * 12 + _rng.randi_range(0, 8)
		_bank(Vector2i(x, _world.surface[x] - 1))
		if i == number % 3:
			x += _rng.randi_range(2, 5)
			_watch(Vector2i(x, _world.surface[x] - 1))
	for vent: Vector2i in _world.vents:
		if _rng.randi_range(0, 5) == 0:
			_world.set_tile(vent.x, vent.y, IDs.T.VENT_GRATE)
	_place_hero(_cave() if number % 2 == 1 else Vector2i(left + 16, floor_y - 1))
	return _save.encode(_save.gather())


## Новый мир перед самой ночью.
func _generate(seed_value: int, biome: String) -> void:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_threat.reset()
	_threat._rng.seed = _rng.randi()
	_game.time_of_day = _rng.randf_range(0.655, 0.8)
	_game.game_time = _rng.randf_range(300.0, 9000.0)


## Котик с одной кирко-лапкой.
func _place_hero(at: Vector2i) -> void:
	_hero.global_position = _world.cell_to_world(at)
	_hero.vel = Vector2.ZERO
	_hero.hp = 90.0
	_hero.invuln = 0.0
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.slots[0] = ItemStack.new(IDs.I.CLAW_PICK_IRON, 1)
	_hero.inv.selected = 0


## Горелка нужного цвета светит в маяк через клетку от неё.
func _beacon(at: Vector2i, color: int) -> void:
	_build("Pharos", at + Vector2i(3, 0))
	_build("Burner", at)
	var burner: Node = _world.machines.get(at)
	if burner == null or burner.kind != "Burner":
		return
	burner.dir = 0
	burner.enabled = true
	burner.color = color
	burner.burn_left = _rng.randf_range(20.0, 90.0)
	burner.max_hp = 100.0
	burner.hp = _rng.randf_range(10.0, 100.0)


## Копилка котика: ночью тени таскают из неё рыбок. На половину светит красный луч, это замок.
func _bank(at: Vector2i) -> void:
	_build("Pail", at)
	var pail: Node = _world.machines.get(at)
	if pail == null or pail.kind != "Pail":
		return
	pail.owner_uid = 0
	pail.fish = _rng.randi_range(1, 30)
	pail.mail_fish = 0
	if _rng.randi_range(0, 1) == 0:
		_build("Burner", at + Vector2i(-2, 0))
		var burner: Node = _world.machines.get(at + Vector2i(-2, 0))
		if burner != null and burner.kind == "Burner":
			burner.dir = 0
			burner.enabled = true
			burner.color = 1
			burner.burn_left = 90.0


## Пост сторожа: он ходит вдоль столба с фонарём и звонит, а тени рядом разбегаются. Иногда он спит без
## рыбки или пост пуст.
func _watch(at: Vector2i) -> void:
	_build("Guard", at)
	var post: Node = _world.machines.get(at)
	if post == null or post.kind != "Guard" or _rng.randi_range(0, 7) == 0:
		return
	post.owner_uid = 0
	post.worker = _rng.randi_range(1, 16)
	post.skill = _rng.randi_range(0, 3)
	post.paid_day = _game.day_number - int(_rng.randi_range(0, 7) == 0)


## Место в пещере, недалеко от вентиляции.
func _cave() -> Vector2i:
	for attempt in 4000:
		var vent: Vector2i = _world.vents[_rng.randi_range(0, _world.vents.size() - 1)]
		var c := vent + Vector2i(_rng.randi_range(-24, 24), _rng.randi_range(-12, 12))
		if _stands(c):
			return c
	return _world.vents[0]


# ------------------------------------------------------------------ НОЧЬ

func _spend_night() -> Array:
	_world._lava_timer = 0.0
	_world.lava_ticks = 0
	for m in _world.machines.values():
		if not WORKING.has(m.kind) and m.get("_light") is Dictionary:
			_world.remove_light_source(m._light)
	_take_over()
	_shades.dice.seed = _rng.randi()
	var out: Array = [{"dice": _shades.dice.seed}]
	for second in _length:
		var orders: Array = []
		for i in 3:
			orders.append(_order())
		_ears.take()
		_world._hiss_from -= 1
		var input := PackedFloat64Array()
		var tosses := PackedFloat64Array()
		var frames := PackedFloat64Array()
		var shades := PackedFloat32Array()
		var chances := PackedInt64Array()
		var sounds: Array = []
		var hums: Array = []
		var ninjas := PackedFloat64Array()
		var wilds := PackedFloat64Array()
		var extras: Array = []
		for frame in 60:
			input.append_array(_steer())
			_told = 0
			var start := Time.get_ticks_usec()
			var fresh := _whole_frame()
			_spent += Time.get_ticks_usec() - start
			for e: Node2D in fresh:
				tosses.append_array([e.vel.x, e.vel.y, e.count])
			frames.append_array(_report())
			chances.append_array([_shades.dice.state, _threat._rng.state])
			sounds.append(_ears.take())
			hums.append(_ears.hums())
			shades.append_array(_all_shades())
			ninjas.append_array(_all_ninjas())
			wilds.append_array(_all_wilds())
			extras.append(_extra())
		out.append({
			"orders": orders,
			"input": input,
			"tosses": tosses,
			"frames": frames,
			"shades": shades,
			"ninjas": ninjas,
			"wilds": wilds,
			"extras": extras,
			"chances": chances,
			"sounds": sounds,
			"hums": hums,
			"tiles": _world.tiles.duplicate(),
			"buildings": "\n".join(_world.machines.values().map(_building)),
			"loot": _things(),
			"hero": _hero_line(),
		})
	return out


## Котиком теперь управляет инструмент, клавиши пока отпущены.
func _take_over() -> void:
	_held = {}
	for key: Key in KEYS + [KEY_X, KEY_E, KEY_Q, KEY_F]:
		_held[key] = false
	_buttons = {MOUSE_BUTTON_LEFT: false, MOUSE_BUTTON_RIGHT: false}
	_hero.test_input = {"keys": _held, "mouse": Vector2.ZERO, "mouse_buttons": _buttons}
	_aim_left = 0
	# Кадры физики здесь стоят, и право правой кнопки «нажать, как E» решилось бы раз на всю ночь.
	_hero._use_frame = Engine.get_physics_frames()


## Что котик нажмёт на этом кадре, что у него в лапе и сколько сил ему оставил инструмент.
func _steer() -> Array:
	_prowl()
	_spare()
	var bits := 0
	for i in KEYS.size():
		bits |= int(_held[KEYS[i]]) << i
	bits |= int(_buttons[MOUSE_BUTTON_LEFT]) << 6 | int(_held[KEY_Q]) << 7 | int(_buttons[MOUSE_BUTTON_RIGHT]) << 8 \
			| int(_held[KEY_E]) << 9 | int(_held[KEY_F]) << 10 | int(_held[KEY_X]) << 11 | int(_held.get(KEY_G, false)) << 12
	return [bits, _aim.x, _aim.y, _hero.inv.selected, _hero.hp]


## Что вышло с котиком и с миром вокруг.
func _report() -> Array:
	return [_hero.global_position.x, _hero.global_position.y, _hero.vel.x, _hero.vel.y, _hero.hp, _hero.noise,
			_hero.slash_cd, _hero.emp_cd, _save._item_nodes().size(), _world.machines.size(), _game.stats_kills,
			_world.vents_sealed.size(), _told]


## Что ещё записать о кадре. У обычной ночи — ничего, у котолёта есть бак и щит.
func _extra() -> Array:
	return []


## Что случилось в начале секунды: пришла тень, завыла сирена, обвалился ход, открылась решётка.
func _order() -> Array:
	var pack := get_nodes_in_group("phantom")
	for p: Node2D in pack:
		if p.loot_fish > 0 and _rng.randi_range(0, 4) == 0:
			return _spook(pack, p.global_position + Vector2(_rng.randf_range(-20.0, 20.0), 0.0))
	match _rng.randi_range(0, 9):
		0, 1:
			return [] if pack.size() > 9 else _beckon(Vector2i(22, 12))
		2:
			if _rng.randi_range(0, 2) == 0:
				return _spook(pack, _hero.global_position
						+ Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-40.0, 40.0)))
		3, 4, 5:
			var near: Vector2 = _hero.global_position
			if not pack.is_empty() and _rng.randi_range(0, 1) == 0:
				near = pack[_rng.randi_range(0, pack.size() - 1)].global_position
			var c: Vector2i = _world.world_to_cell(near) + Vector2i(_rng.randi_range(-4, 4), _rng.randi_range(-3, 3))
			if _world.in_bounds(c.x, c.y) and not _world.machines.has(c) and _world.get_tile_v(c) != IDs.T.BEDROCK:
				var id := RUBBLE[_rng.randi_range(0, RUBBLE.size() - 1)]
				_world.set_tile(c.x, c.y, id)
				return ["tile", c.x, c.y, id]
		6:
			var vent: Vector2i = _world.vents[_rng.randi_range(0, _world.vents.size() - 1)]
			var id: int = IDs.T.AIR if _world.vents_sealed.has(vent) else IDs.T.VENT_GRATE
			_world.set_tile(vent.x, vent.y, id)
			return ["tile", vent.x, vent.y, id]
		7:
			var pails: Array = _world.machines.values().filter(func(m: Node2D) -> bool: return m.kind == "Pail" and m.owner_uid == 0)
			if not pails.is_empty() and pack.size() < 9:
				return _lure(pails[_rng.randi_range(0, pails.size() - 1)].cell)
	return []


## Испуг, как от сирены: тени рядом убегают, а воровка бросает рыбок.
func _spook(pack: Array, at: Vector2) -> Array:
	var radius := _rng.randf_range(60.0, 220.0)
	var seconds := _rng.randf_range(2.0, 10.0)
	for p: Node2D in pack:
		if at.distance_squared_to(p.global_position) <= radius * radius:
			p.force_flee(seconds, at)
	return ["scare", at, radius, seconds]


## Тень выходит из пара прямо у копилки.
func _lure(pail: Vector2i) -> Array:
	var at := pail + Vector2i([-2, 2][_rng.randi_range(0, 1)], 0)
	_threat.telegraph(at, "shade", _threat._seek_opts("shade", {}))
	return ["call", at, SHADES.find("shade")]


## Котик ночью: то стоит, то ходит, бьёт тень, до которой достаёт, иногда копает и даёт импульс.
func _prowl() -> void:
	if _rng.randi_range(0, 70) == 0:
		var way := _rng.randi_range(-1, 1)
		_held[KEY_A] = way < 0
		_held[KEY_D] = way > 0
		_held[KEY_SHIFT] = _rng.randi_range(0, 2) == 0
	_held[KEY_SPACE] = _rng.randi_range(0, 60) == 0 or (_held[KEY_SPACE] and _rng.randi_range(0, 12) > 0)
	_held[KEY_Q] = _rng.randi_range(0, 500) == 0
	_aim_left -= 1
	if _aim_left <= 0:
		_aim_left = _rng.randi_range(20, 120)
		_buttons[MOUSE_BUTTON_LEFT] = _rng.randi_range(0, 3) == 0
		_aim = _hero.global_position + Vector2(_rng.randf_range(-80.0, 80.0), _rng.randf_range(-60.0, 60.0))
	if _buttons[MOUSE_BUTTON_LEFT]:
		for p: Node2D in get_nodes_in_group("phantom"):
			if p.global_position.distance_to(_hero.global_position) < 80.0:
				_aim = p.global_position + Vector2(_rng.randf_range(-22.0, 22.0), _rng.randf_range(-6.0, 6.0))
				break
	_hero.test_input["mouse"] = _aim
