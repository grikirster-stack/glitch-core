extends "res://tools/play_reference.gd"
## Эталон ADR-037: ночь у базы. В каждом крае инструмент ставит у лагеря горелки, маяки всех цветов
## и решётки на вентиляции, а котика — то на базе, то в пещере. Потом наступает ночь: теней выпускает
## и директор, и сам инструмент. Котик ходит, шумит, копает, бьёт теней когтями и импульсом, сирена
## их пугает, мир вокруг меняется.
## В engine/target/phantom.bin — файлы миров, ввод и что делает каждая тень после каждого кадра.
## То же самое повторяет engine/examples/verify_phantom.rs.
##
##     python3 -B tools/ci_tool.py res://tools/phantom_reference.gd --quit-after 2

const NIGHT_OUTPUT := "res://engine/target/phantom.bin"
const NIGHT_SECONDS := 40
## Порядок видов — `Shadow::ALL` ядра.
const SHADES: Array[String] = ["echo", "swarm", "shade", "burrower", "doppel"]
const WAYS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]
## Цвета маяков базы: красный, синий, жёлтый, пурпурный, голубой.
const BEACONS: Array[int] = [1, 4, 3, 5, 6]
const RUBBLE: Array[int] = [IDs.T.AIR, IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.DIRT, IDs.T.LIGHT_CRYSTAL, IDs.T.AIRLOCK_OPEN,
	IDs.T.WATER]


func _run() -> void:
	_prepare()
	var nights: Array = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in biomes.size():
		_rng.seed = 5000 + i
		seed(5000 + i)   # этим случаем игра подбрасывает выпавшие вещи
		var file := _build_base(SEEDS[i % SEEDS.size()], biomes[i], i)
		if not _open(file):
			return
		var night := _dress(i)
		night["file"] = file
		night["skills"] = Skills.pack(_hero.skills)
		night["seconds"] = _spend_night()
		night["lived"] = var_to_bytes(_save.gather())
		nights.append(night)
	print("Ночь у базы — %d миров по %d кадров, кадр %d мкс" % [nights.size(), NIGHT_SECONDS * 60,
			_spent / (nights.size() * NIGHT_SECONDS * 60)])
	_finish(NIGHT_OUTPUT, {"nights": nights})


# ------------------------------------------------------------------ БАЗА

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_threat.reset()
	_threat._rng.seed = _rng.randi()
	_game.day_number = [3, 4, 6, 8, 2, 5, 7, 9][number]
	_game.time_of_day = _rng.randf_range(0.655, 0.8)
	if number == 0:
		_game.time_of_day = 0.65   # ещё сумерки: тени выйдут через пять секунд, а вентиляции уже гудят
	_game.game_time = _rng.randf_range(300.0, 9000.0)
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
	for vent: Vector2i in _world.vents:
		if _rng.randi_range(0, 5) == 0:
			_world.set_tile(vent.x, vent.y, IDs.T.VENT_GRATE)
	_hero.global_position = _world.cell_to_world(Vector2i(left + 16, floor_y - 1))
	if number % 2 == 1:
		_hero.global_position = _world.cell_to_world(_cave())
	_hero.vel = Vector2.ZERO
	_hero.hp = 90.0
	_hero.invuln = 0.0
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.slots[0] = ItemStack.new(IDs.I.CLAW_PICK_IRON, 1)
	_hero.inv.selected = 0
	return _save.encode(_save.gather())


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


## Место в пещере, недалеко от вентиляции.
func _cave() -> Vector2i:
	for attempt in 4000:
		var vent: Vector2i = _world.vents[_rng.randi_range(0, _world.vents.size() - 1)]
		var c := vent + Vector2i(_rng.randi_range(-24, 24), _rng.randi_range(-12, 12))
		if _stands(c):
			return c
	return _world.vents[0]


## Пусто, а под ногами пол.
func _stands(c: Vector2i) -> bool:
	return _world.in_bounds(c.x, c.y) and _world.get_tile_v(c) == IDs.T.AIR and _world.get_tile(c.x, c.y - 1) == IDs.T.AIR \
			and _world.is_solid_cell(c + Vector2i.DOWN)


# ------------------------------------------------------------------ НОЧЬ

func _spend_night() -> Array:
	_world._lava_timer = 0.0
	_world.lava_ticks = 0
	_world.village_houses.clear()   # уступы домов ядро ещё не знает, котик стоял бы на них только здесь
	for m in _world.machines.values():
		if not WORKING.has(m.kind) and m.get("_light") is Dictionary:
			_world.remove_light_source(m._light)
	for key: Key in KEYS + [KEY_X, KEY_E, KEY_Q]:
		_held[key] = false
	_buttons = {MOUSE_BUTTON_LEFT: false, MOUSE_BUTTON_RIGHT: false}
	_hero.test_input = {"keys": _held, "mouse": Vector2.ZERO, "mouse_buttons": _buttons}
	_aim_left = 0
	_shades.dice.seed = _rng.randi()
	_ears.forget()
	var out: Array = [{"dice": _shades.dice.seed}]
	for second in NIGHT_SECONDS:
		var orders: Array = []
		for i in 3:
			orders.append(_order())
		var input := PackedFloat64Array()
		var tosses := PackedFloat64Array()
		var frames := PackedFloat64Array()
		var shades := PackedFloat32Array()
		var chances := PackedInt64Array()
		var sounds: Array = []
		var hums: Array = []
		for frame in 60:
			_prowl()
			_hero.fatigue = 0.0
			if _hero.hp < 40.0:
				_hero.hp = _hero.max_hp()
			var bits := 0
			for i in KEYS.size():
				bits |= int(_held[KEYS[i]]) << i
			bits |= int(_buttons[MOUSE_BUTTON_LEFT]) << 6 | int(_held[KEY_Q]) << 7
			input.append_array([bits, _aim.x, _aim.y, _hero.hp])
			var start := Time.get_ticks_usec()
			var fresh := _whole_frame()
			_spent += Time.get_ticks_usec() - start
			for e: Node2D in fresh:
				# Останется ли от сломанной постройки предмет, решает общий случай игры. Правило сверено
				# в registry, здесь такой вещи нет ни там, ни там.
				if String(root.get_node("DB").item_place(e.item_id)).begins_with("machine:"):
					e.free()
				else:
					tosses.append_array([e.vel.x, e.vel.y, e.count])
			frames.append_array([_hero.global_position.x, _hero.global_position.y, _hero.vel.x, _hero.vel.y, _hero.hp,
					_hero.noise, _hero.slash_cd, _hero.emp_cd, _save._item_nodes().size(), _world.machines.size(),
					_game.stats_kills, _world.vents_sealed.size()])
			chances.append_array([_shades.dice.state, _threat._rng.state])
			sounds.append(_ears.take())
			hums.append(_ears.hums())
			var pack := get_nodes_in_group("phantom")
			shades.append(pack.size())
			for p: Node2D in pack:
				shades.append_array(_shade(p))
		out.append({
			"orders": orders,
			"input": input,
			"tosses": tosses,
			"frames": frames,
			"shades": shades,
			"chances": chances,
			"sounds": sounds,
			"hums": hums,
			"tiles": _world.tiles.duplicate(),
			"buildings": "\n".join(_world.machines.values().map(_building)),
			"loot": _things(),
			"hero": _hero_line(),
		})
	return out


## Тень в числах, как `Phantom::numbers` ядра.
func _shade(p: Node2D) -> Array:
	return [SHADES.find(p.kind), p.state, p.global_position.x, p.global_position.y, p.vel.x, p.vel.y, p.facing,
			int(p.on_ground), p.hp, p.stun, int(p.frozen), p.jitter, p.pack_id, p.path.size() - p.path_i, p._forced_flee,
			p.approach_t, p._touch_s, p._breath]


## Что случилось в начале секунды: пришла тень, завыла сирена, обвалился ход, открылась решётка.
func _order() -> Array:
	var pack := get_nodes_in_group("phantom")
	match _rng.randi_range(0, 9):
		0, 1:
			if pack.size() > 9:
				return []
			var c: Vector2i = _world.world_to_cell(_hero.global_position)
			for attempt in 200:
				var at := c + Vector2i(_rng.randi_range(-22, 22), _rng.randi_range(-12, 12))
				if _stands(at):
					var kind := SHADES[_rng.randi_range(0, 4)]
					_threat.telegraph(at, kind, _threat._seek_opts(kind, {}))
					return ["call", at, SHADES.find(kind)]
		2:
			if _rng.randi_range(0, 2) == 0:
				var at: Vector2 = _hero.global_position + Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-40.0, 40.0))
				var radius := _rng.randf_range(60.0, 220.0)
				var seconds := _rng.randf_range(2.0, 10.0)
				for p: Node2D in pack:
					if at.distance_squared_to(p.global_position) <= radius * radius:
						p.force_flee(seconds, at)
				return ["scare", at, radius, seconds]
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
	return []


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
