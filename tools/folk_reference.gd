extends "res://tools/load_reference.gd"
## Эталон ADR-037: жители Мурграда и горожане. Котик бродит среди них днём и ночью, роет под ними
## ямы и ставит на улицу блоки, приносит то, о чём просят, и показывает звездочёту замки на лучах.
## В engine/target/folk.bin — файлы миров и случаи: что сделано, где все были кадр за кадром
## и что житель ответил. То же самое повторяет engine/examples/verify_folk.rs.
##
##     python3 -B tools/ci_tool.py res://tools/folk_reference.gd --quit-after 2

const FOLK_OUTPUT := "res://engine/target/folk.bin"
const CASES := 120
const LOCKS := 7
const GARDENER := 3
const STARGAZER := 4
## Кузнец и Зелёнчик уже сказали, что думают о сигнале: бит — номер жителя.
const CHEERED := 1 << 1 | 1 << 5
## Метки над жителем по порядку `Mark` ядра.
const MARKS: Array[String] = ["!", "?", "..."]
const HOURS: Array[float] = [0.3, 0.3, 0.3, 0.5, 0.66, 0.8, 0.95]
## Об этих вещах житель вспоминает: по ним видно, что котик знает котёл или логику.
const LESSONS: Array[int] = [IDs.I.CAULDRON, IDs.I.BURNER, IDs.I.MIRROR, IDs.I.FISH_PAIL, IDs.I.LOG]
const NEWS: Array[String] = ["дарит росток света", "Жители теперь знают тебя"]

var _village: GDScript
## Куда смотрит звездочёт, когда ему показывают замок.
var _locks: Array = []
## Житель, с которым говорят чаще других.
var _friend := 0
var _told: Array = []
var _frames := 0


func _run() -> void:
	_prepare()
	_village = load("res://scripts/world/village.gd")
	_game.connect("notification", _hear)
	var lands: Array = load("res://scripts/world/biomes.gd").ORDER
	var places: Array = range(lands.size()).map(func(i: int) -> Array: return [lands[i], SEEDS[i % SEEDS.size()], ""])
	places += [["city", SEEDS[1], ""], ["city", SEEDS[2], ""]]   # горожане живут только в Городе
	var garden := FileAccess.get_file_as_string("res://worlds/star_garden.json")
	places += [["meadow", SEEDS[0], garden], ["meadow", SEEDS[1], garden]]   # а здесь у жителей свои имена и просьбы
	var worlds: Array = []
	for i in places.size():
		var error: String = load("res://scripts/world/world_pack.gd").apply_text(places[i][2])
		if error != "":
			printerr("Файл мира не применился: ", error)
			quit(1)
			return
		var world := _street(i, places[i][0], places[i][1])
		if world.is_empty():
			return
		worlds.append(world)
	load("res://scripts/world/world_pack.gd").clear()
	print("Жители и горожане — %d миров по %d случаев, кадров %d, кадр %d мкс" % [worlds.size(), CASES, _frames, _spent / _frames])
	_finish(FOLK_OUTPUT, {"worlds": worlds})


func _hear(text: String, _color: Color) -> void:
	for i in NEWS.size():
		if text.contains(NEWS[i]):
			_told.append(i)


# ------------------------------------------------------------------ МИР

func _street(number: int, biome: String, seed_value: int) -> Dictionary:
	_rng.seed = 6000 + number
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_game.time_of_day = 0.3
	_game.day_number = 1 + number
	_game.game_time = 500.0
	_game.lock_quest = number % 3
	_game.brew_state = 0
	# В каждом втором мире сигнал уже ушёл к звёздам, и кое-кто из жителей успел порадоваться.
	_game.signal_sent = number % 2 == 1
	_game.signal_told = CHEERED if number % 4 == 3 else 0
	_threat.reset()
	_threat._rng.seed = 6000 + number
	_locks = range(LOCKS).map(func(i: int) -> Vector2i: return _lock(Vector2i(50 + 80 * i, 8)))
	_hero.inv.seen_items = {}
	var data: Dictionary = _save.gather()
	if number % 4 > 0:
		data["game"]["village"] = _favors()
	var file: PackedByteArray = _save.encode(data)
	if not _open(file):
		return {}
	# Огоньки загораются и открывают двери за несколько первых кадров.
	_world._lava_timer = 0.0
	_world.lava_ticks = 0
	_ears.forget()
	var world := {"file": file, "skills": Skills.pack(_hero.skills), "newcomers": _newcomers()}
	for frame in 5:
		_frame()
	world["cases"] = range(CASES).map(func(_i: int) -> Dictionary: return _case())
	world["lived"] = var_to_bytes(_save.gather())
	return world


## Как жители ладят с котиком. Кое-что игра так не записала бы.
func _favors() -> Array:
	var all: Array = range(6).map(func(_i: int) -> Array:
		return [maxi(0, _rng.randi_range(-9, 11)), maxi(0, _rng.randi_range(-3, 6))])
	match _rng.randi_range(0, 4):
		0:
			all[_rng.randi_range(0, 5)] = [-4, 2.7]
		1:
			all[_rng.randi_range(0, 5)] = [3]
		2:
			all.resize(4)
		3:
			all[_rng.randi_range(0, 5)] = "друг"
	return all


## Замок в небе: огонёк светит в дверь сквозь заслонки, их открывают свои огоньки под рычагами. Собран он
## то верно, то нет. Возвращает клетку, откуда на него посмотрит звездочёт.
func _lock(corner: Vector2i) -> Vector2i:
	for y in range(corner.y - 5, corner.y + 10):
		for x in range(corner.x - 1, corner.x + 20):
			_world.set_tile(x, y, IDs.T.AIR)
	for level: int in [0, 7] if _rng.randi_range(0, 1) == 0 else [0]:
		var at := corner + Vector2i(0, level)
		var columns: int = [1, 2, 2, 3, 4][_rng.randi_range(0, 4)]
		_part("Ember", at)
		for k in columns:
			var c := at + Vector2i(2 + 2 * k, 0)
			_part("Shutter", c)
			_part("Ember", c + Vector2i(0, -3), 1)
			_part("Lever", c + Vector2i(0, -2))
		# Дверь рядом или так далеко, как достаёт огонёк: дальний рычаг тогда в 14 клетках от неё.
		var gap: int = [0, 0, 0, 14 - 2 * columns][_rng.randi_range(0, 3)]
		var door := at + Vector2i(2 + 2 * columns + gap, 0)
		for y in 2:
			if _rng.randi_range(0, 9) > 0:
				_world.set_tile(door.x, door.y - y, IDs.T.LIGHT_DOOR)
	return corner + Vector2i(_rng.randi_range(-11, 4), _rng.randi_range(-3, 6))


func _part(kind: String, c: Vector2i, dir := 0) -> void:
	if _rng.randi_range(0, 24) == 0 or not _machines.place_machine(kind, c):
		return
	var m: Node = _world.machines[c]
	m.dir = dir
	match kind:
		"Ember":
			m.coal = 4
			m.color = 1 << _rng.randi_range(0, 2)
		"Shutter":
			m.mode = m.MODE_NOT if _rng.randi_range(0, 4) == 0 else m.MODE_YES
		"Lever":
			m.on = _rng.randi_range(0, 3) > 0
	m.load_state(m.save_state())


# ------------------------------------------------------------------ СЛУЧАИ

## Что случилось на улице и как все прожили следующие кадры.
func _case() -> Dictionary:
	_ears.take()
	_told = []
	var before := current_scene.get_child_count()
	var case := _happen()
	case["sounds"] = _ears.take()
	case["told"] = _told
	case["walk"] = _walk()
	var fallen := _fallen(before)
	case["drops"] = fallen.map(func(e: Node2D) -> Array: return [e.item_id, e.count])
	for e: Node2D in fallen:
		e.free()
	var frames := PackedFloat32Array()
	for at: Vector2 in case["walk"]:
		_hero.global_position = at
		var start := Time.get_ticks_usec()
		_move_folk()
		_spent += Time.get_ticks_usec() - start
		_frames += 1
		frames.append_array(_glance())
	case["frames"] = frames
	case["folk"] = _folk()
	return case


func _happen() -> Dictionary:
	var cat := _someone()
	match _rng.randi_range(0, 17):
		0:
			_hero.global_position = _world.cell_to_world(_somewhere())
			return {"what": "far"}
		1, 2:
			return _dig(cat)
		3:
			_game.time_of_day = HOURS[_rng.randi_range(0, HOURS.size() - 1)]
			return {"what": "hour", "time": _game.time_of_day}
		4:
			var item := LESSONS[_rng.randi_range(0, LESSONS.size() - 1)]
			_hero.inv.mark_seen(item)
			return {"what": "learn", "item": item}
		5, 6:
			return _pull()
		7, 8, 9:
			return _ask_about_lock()
		10, 11, 12, 13, 14:
			return _talk()
	_hero.global_position = cat.global_position + Vector2(_rng.randf_range(-150.0, 150.0), _rng.randf_range(-40.0, 20.0))
	return {"what": "visit"}


## Житель или горожанин. Тех, кто на балкончиках, меньше, поэтому к ним заходят нарочно.
func _someone() -> Node2D:
	var all: Array = _world.village_npcs + _citizens()
	var high: Array = _citizens().filter(func(cat: Node2D) -> bool: return cat.on_balcony_now())
	if not high.is_empty() and _rng.randi_range(0, 3) == 0:
		all = high
	return all[_rng.randi_range(0, all.size() - 1)]


## Куда котик идёт дальше.
func _walk() -> PackedVector2Array:
	var out := PackedVector2Array()
	var at: Vector2 = _hero.global_position
	var pace := Vector2.ZERO
	if _rng.randi_range(0, 2) > 0:
		pace = Vector2(_rng.randf_range(-3.0, 3.0), _rng.randf_range(-0.4, 0.4))
	for frame in [_rng.randi_range(1, 30), _rng.randi_range(1, 30), _rng.randi_range(30, 260)][_rng.randi_range(0, 2)]:
		out.append(at)
		at += pace
	return out


## Под котиком и рядом роют ямки или вынимают всю улицу, ставят на неё блоки, а то и чинят.
func _dig(cat: Node2D) -> Dictionary:
	var c: Vector2i = _world.world_to_cell(cat.global_position + Vector2(0.0, 12.0))
	var wide: int = [0, 1, 3, 28][_rng.randi_range(0, 3)]
	var way := _rng.randi_range(0, 3)
	var tiles := PackedInt32Array()
	for x in range(c.x - wide, c.x + wide + 1):
		for y in range(c.y - 3, c.y + 1):
			var id: int = IDs.T.STONE if y == c.y else IDs.T.AIR
			match way:
				0:
					if y < c.y or _rng.randi_range(0, 4) == 0:
						continue
					id = [IDs.T.AIR, IDs.T.AIR, IDs.T.WATER, IDs.T.GLASS][_rng.randi_range(0, 3)]
				1:
					if y < c.y:
						continue
					id = IDs.T.AIR
				2:
					if y == c.y or _rng.randi_range(0, 2) > 0:
						continue
					id = [IDs.T.STONE, IDs.T.DOOR, IDs.T.DOOR_OPEN, IDs.T.LIGHT_CRYSTAL][_rng.randi_range(0, 3)]
			if _world.in_bounds(x, y) and _world.get_tile(x, y) != IDs.T.BEDROCK:
				_world.set_tile(x, y, id)
				tiles.append_array([x, y, id])
	return {"what": "dig", "tiles": tiles}


## Переключить рычаг какого-нибудь замка.
func _pull() -> Dictionary:
	var all: Array = _world.machines.values()
	var levers: Array = range(all.size()).filter(func(i: int) -> bool: return all[i].kind == "Lever")
	var number: int = levers[_rng.randi_range(0, levers.size() - 1)]
	all[number].set_on(not all[number].on)
	for frame in 2:
		_frame()
	return {"what": "pull", "number": number}


## Звездочёт смотрит на замок с такого места, будто живёт рядом с ним.
func _ask_about_lock() -> Dictionary:
	var cat: Node2D = _world.village_npcs[STARGAZER]
	var home: Vector2 = cat.home
	var center: Vector2i = _locks[_rng.randi_range(0, LOCKS - 1)]
	cat.home = _world.cell_to_world(center)
	cat.say_t = 0.0
	_game.lock_quest = [1, 1, 1, 0][_rng.randi_range(0, 3)]
	var case := {"what": "lock", "center": center, "stage": _game.lock_quest, "bag": _pack(STARGAZER, _rng.randi_range(0, 3) > 0)}
	_hero._talk_to({"node": cat, "npc": STARGAZER})
	cat.home = home
	return _answered(case)


## Подойти к жителю и нажать E. У двери его домика она — двери.
func _talk() -> Dictionary:
	if _rng.randi_range(0, 2) == 0:
		_friend = [_rng.randi_range(0, 5), GARDENER][_rng.randi_range(0, 1)]   # у садовницы подарок и сад
	var cat: Node2D = _world.village_npcs[_friend]
	_hero.global_position = cat.global_position + Vector2(_rng.randf_range(-48.0, 48.0), _rng.randf_range(-16.0, 16.0))
	var case := {"what": "talk", "at": _hero.global_position, "bag": _pack(_friend)}
	var aim: Vector2i = _world.world_to_cell(_hero.global_position) + Vector2i(_rng.randi_range(-3, 3), _rng.randi_range(-3, 1))
	_hero.building_cell = aim
	case["aim"] = aim
	case["taps"] = _taps(cat)
	var target: Dictionary = _hero.interact_target()
	case["npc"] = int(target["npc"]) if target.get("kind", "") == "cat" else -1
	if case["npc"] >= 0:
		_hero._e_used = false
		_hero._do_interact(FRAME, true)
	return _answered(case)


## Правая кнопка или палец по жителю и рядом с ним: точка и номер того, с кем заговорят.
func _taps(cat: Node2D) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in 6:
		var at: Vector2 = cat.global_position + Vector2(_rng.randf_range(-30.0, 30.0), _rng.randf_range(-55.0, 25.0))
		var target: Dictionary = _hero.use_target(at, i % 2 == 0)
		out.append_array([at.x, at.y, int(target["npc"]) if target.get("kind", "") == "cat" else -1])
	return out


## Собрать рюкзак к жителю: ничего нужного (`idle`), немного, почти всё, ровно сколько просит или с
## запасом. Рюкзак то просторный, то забитый до последней ячейки.
func _pack(npc: int, idle := false) -> PackedInt32Array:
	var quest: Dictionary = _village.quest(npc, int(_game.village[npc][0]))
	var need: int = maxi(0, int(quest["need"]) - int(_game.village[npc][1]))
	var count: int = 0 if idle else [0, _rng.randi_range(1, 3), maxi(0, need - 1), need, need, need + 7][_rng.randi_range(0, 5)]
	var full := _rng.randi_range(0, 4) == 0
	var slots: Array = _hero.inv.slots
	for i in slots.size():
		slots[i] = ItemStack.new(IDs.I.GLASS, 99) if full and quest["item"] != IDs.I.GLASS else ItemStack.new()
	var parts := [count] if _rng.randi_range(0, 1) == 0 else [count / 3, count - count / 3]
	for i in parts.size():
		if parts[i] > 0:
			slots[3 + i * 9] = ItemStack.new(quest["item"], parts[i])
	_hero.inv.selected = _rng.randi_range(0, 9)
	return _bag()


func _bag() -> PackedInt32Array:
	var out := PackedInt32Array()
	for stack: ItemStack in _hero.inv.slots:
		out.append_array([stack.id if stack.count > 0 else 0, stack.count])
	return out


## Чем разговор кончился для котика и для деревни.
func _answered(case: Dictionary) -> Dictionary:
	case["hand"] = _hero.inv.selected
	case["left"] = _bag()
	case["plants"] = _all_plants()
	case["state"] = PackedInt32Array(_game.village.reduce(func(all: Array, favor: Array) -> Array: return all + favor, [])
			+ [_game.lock_quest, _game.brew_state, _game.signal_told])
	case["words"] = "\n".join(_world.village_npcs.map(func(cat: Node2D) -> String: return cat.say_text if cat.say_t > 0.0 else ""))
	return case


# ------------------------------------------------------------------ КТО ГДЕ

## Все жители, за ними горожане: где каждый и что с ним видно — куда смотрит, метка, имя, облачко, на
## улице ли он.
func _glance() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for cat: Node2D in _world.village_npcs:
		out.append_array([cat.position.x, int(cat.facing > 0) + 2 * MARKS.find(cat.marker) + 8 * int(cat.show_name)
				+ 16 * int(cat.say_t > 0.0) + 32 * int(cat.visible)])
	for cat: Node2D in _citizens():
		out.append_array([cat.position.x, int(cat.facing > 0) + 16 * int(cat.say_t > 0.0) + 32 * int(cat.visible)])
	return out


## То же подробно, с фазами шага и дыхания и словами в облачке.
func _folk() -> String:
	var lines: Array = _world.village_npcs.map(func(cat: Node2D) -> String: return _cat_line(cat, cat.say_text))
	lines += _citizens().map(func(cat: Node2D) -> String: return _cat_line(cat, " ".join(cat._say_lines)))
	return "\n".join(lines)


func _cat_line(cat: Node2D, words: String) -> String:
	var speech := "%s «%s»" % [_bits(cat.say_t), words] if cat.say_t > 0.0 else "-"
	return "%s, %d, %s %s, %s" % [_point(cat.position), cat.facing, _bits(cat.walk_anim), _bits(cat.breath), speech]


## Кто живёт на улицах: вид, место и балкончик.
func _newcomers() -> String:
	var lines: Array = _world.village_npcs.map(func(cat: Node2D) -> String: return "%d, %s" % [cat.look, _point(cat.home)])
	lines += _citizens().map(func(cat: Node2D) -> String:
		return "%d, %s %s, %s %s, %s" % [cat.look, _point(cat.position), cat.facing, _bits(cat.walk_from), _bits(cat.walk_to),
				_point(cat.balcony.position) if cat.on_balcony_now() else "-"])
	return "\n".join(lines)
