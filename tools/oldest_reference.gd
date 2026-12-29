extends "res://tools/load_reference.gd"
## Эталон ADR-037: самые старые миры. Файл до 0.22.1 не помнит, где стоит деревня, а в первых мирах её и нет;
## Город котиков до 0.73.0 стоял по-старому и без канатки; до ноября 2026 котики строили фабрику. Прежнего
## генератора больше нет, поэтому мир строит нынешний, а инструмент его старит: двигает руины, меняет землю у
## дорожных табличек, ломает улицы города, кладёт снятые вещи и постройки. Потом игра открывает файл сама. В
## engine/target/oldest.bin — файлы и что из них вышло. То же самое повторяет engine/examples/verify_oldest.rs.
##
##     python3 -B tools/ci_tool.py res://tools/oldest_reference.gd --quit-after 2
##
## Свои старые сохранения можно сверить так же: их пути — после «--».

const OLDEST_OUTPUT := "res://engine/target/oldest.bin"
## Когда записан мир: фабрики уже нет, она ещё есть или это самая первая версия, где не было почти ничего.
enum Era { CATS, FACTORY, FIRST }
## Край, где деревню прячет нынешний генератор, есть ли она в старом мире, раскладка города и время записи.
const WORLDS: Array = [
	["meadow", 0, true, 3, Era.CATS], ["forest", 1, true, 3, Era.FACTORY], ["snow", 2, true, 3, Era.CATS],
	["meadow", 0, false, 3, Era.FIRST], ["mushroom", 1, false, 3, Era.CATS], ["snow", 2, false, 3, Era.FACTORY],
	["city", 0, true, 1, Era.CATS], ["city", 0, true, 2, Era.CATS], ["city", 0, false, 0, Era.CATS],
	["city", 0, true, 1, Era.FACTORY], ["meadow", 1, false, 3, Era.FIRST],
]
## Разделы и поля файла версии 0.4.2.
const FIRST: Dictionary = {
	"world": ["w", "h", "tiles", "fluid", "fluid_queue", "fluid_timer", "explored", "surface", "terminals",
		"terminal_chapters", "vents", "beacon_cell", "spawn_point", "ruin_signs", "airlocks", "vents_sealed", "sky"],
	"game": ["time_of_day", "day_number", "tasks_total", "tasks_done", "wave", "game_time", "relay_active", "relay_timer",
		"stats_mined", "stats_crafted", "stats_kills", "stats_deaths", "objective_stage", "relay_speed", "relay_have",
		"research"],
	"player": ["pos", "vel", "on_ground", "facing", "hp", "inv", "selected", "hiding", "hide_timer", "hide_cd", "invuln",
		"emp_cd", "slash_cd", "noise", "regen"],
	"tech": ["unlocked", "read_chapters", "fragments"],
	"threat": ["active", "night_day", "budget", "roster", "spawn_timer", "spawned_total", "relay_seen", "pack_seq",
		"rng_state"],
	"version": [], "seed": [], "machines": [], "items": [],
}
const FIRST_MACHINE: Array[String] = ["kind", "cell", "hp", "max_hp", "progress", "work_time", "output", "slots"]
const FIRST_ITEM: Array[String] = ["id", "count", "pos", "vel", "grounded", "age", "despawn", "pickup_delay", "bag",
	"bag_owner"]
## Самая старая версия, от которой осталось настоящее сохранение.
const OLD_RELEASE := "res://tools/fixtures/saves/v0.20.0.sav"
## Что игра говорит, когда что-нибудь достроила.
const NEWS: Array[String] = ["В этот мир пришёл Мурград", "Город котиков вырос", "В городе построили канатку"]
const GONE_TILES: Array[int] = [IDs.T.AIRLOCK, IDs.T.AIRLOCK_OPEN, IDs.T.COPPER_BLOCK, IDs.T.IRON_BLOCK,
	IDs.T.CRYSTAL_BLOCK]
const GONE_KINDS: Array[String] = ["CoalGen", "Solar", "Turret", "Floodlight", "Drill", "DeepDrill", "Assembler",
	"Analyzer", "Inserter", "Smelter", "Belt", "Belt", "Belt"]
## Снятые вещи, от которых остаётся что-то одно. Из остальных на земле вышло бы несколько кучек, а куда
## подпрыгнет новая, в игре решает случай.
const GONE_PLAIN: Array[int] = [IDs.I.SOLAR, IDs.I.TURRET, IDs.I.FLOODLIGHT, IDs.I.DRILL, IDs.I.DEEP_DRILL,
	IDs.I.ASSEMBLER, IDs.I.ANALYZER, IDs.I.INSERTER, IDs.I.BELT, IDs.I.SMELTER, IDs.I.IRON_PLATE, IDs.I.COPPER_PLATE,
	IDs.I.COPPER_BLOCK, IDs.I.IRON_BLOCK, IDs.I.CRYSTAL_BLOCK]
const GONE_MIXED: Array[int] = [IDs.I.COAL_GEN, IDs.I.STEEL_PLATE, IDs.I.CIRCUIT, IDs.I.POWER_CELL, IDs.I.RELAY_ANTENNA,
	IDs.I.AIRLOCK]

var _said: Array[String] = []
## Раскладка города, которую пишет этот мир, и когда его пишут.
var _layout := 3
var _era := Era.CATS


func _run() -> void:
	_prepare()
	_game.connect("notification", func(text: String, _color: Color) -> void: _said.append(text))
	var files: Array = []
	for path in OS.get_cmdline_user_args():
		files.append(FileAccess.get_file_as_bytes(path))
	var own: int = files.size()
	if own == 0:
		files = WORLDS.map(_old_world)
		files.append(FileAccess.get_file_as_bytes(OLD_RELEASE))
		own = 1
	var cases: Array = []
	for i in files.size():
		_said.clear()
		_game.reset_run()   # чего в файле нет, игра оставляет от прошлого мира
		if not _open(files[i]):
			return
		var case := _describe(files[i])
		case["signs"] = "\n".join(_all_signs())
		case["said"] = "\n".join(_said.filter(func(text: String) -> bool:
				return NEWS.any(func(news: String) -> bool: return text.begins_with(news))))
		# В старом файле многих полей ещё нет: игра дописывает их нулями, а ядро молчит.
		case["whole"] = i < files.size() - own and WORLDS[i][4] == Era.CATS
		case["save"] = var_to_bytes(_save.gather())
		case["lit"] = _lit()
		cases.append(case)
		print("%d: %s, деревня %d %s. %s" % [i, _world.biome, _world.village_mode, _world.village_cell, case["said"]])
	_finish(OLDEST_OUTPUT, {"worlds": cases})


## Таблички руин с их тайниками и дорожные таблички.
func _all_signs() -> PackedStringArray:
	var out := PackedStringArray()
	for rc: Dictionary in _world.ruin_caches:
		var sign: Node2D = rc["sign"]
		out.append("ruin %s, %s" % [_cell(_world.world_to_cell(sign.position)) if sign.visible else "-", _cell(rc["cell"])])
	for sign: Node2D in _world.village_signs:
		if sign.visible or (is_instance_valid(_world.volcano) and _world.volcano.sign_node == sign):
			out.append("sign %s %s" % [_cell(_world.world_to_cell(sign.position)), sign.title])
	return out


# ------------------------------------------------------------------ СТАРЫЙ МИР

func _old_world(world: Array) -> PackedByteArray:
	_layout = world[3]
	_era = world[4]
	_world.biome = world[0]
	_world.village_force = -1
	var seed_value: int = 1000
	while true:
		_world.world_seed = seed_value
		if _world._pick_village_mode() == world[1]:
			break
		seed_value += 1
	# Мурград тогда всегда стоял на траве: сдвиг выбирает его и там, где нынешний генератор прячет деревню.
	_world.village_skip = not world[2]
	var data: Dictionary = _save.decode(_live(seed_value, world[0], [-1, 1, 0][world[1]]))
	_world.village_skip = false
	var layers: Dictionary = data["world"]
	layers.erase("village_mode")
	layers.erase("village_way")
	layers.erase("ski_arches")
	if _layout > 1:
		layers["city"] = _layout
	else:
		layers.erase("city")
	if _era != Era.CATS:
		_age_things(data)
	if _era == Era.FIRST:
		_strip(data)
	return _save.encode(data)


func _before_writing() -> void:
	_move_ruins()
	for side: int in [-1, 1]:
		for k in 9:
			_dig(_world.W / 2 + side * (24 + 36 * k))
	for i in 40:
		var c := _somewhere()
		if _world.get_tile_v(c) != IDs.T.BEDROCK and not _world.machines.has(c):
			_put(c, GONE_TILES[_rng.randi_range(0, GONE_TILES.size() - 1)])
	if _world.biome == "city" and _layout < 3:
		_old_town()


func _put(c: Vector2i, id: int) -> void:
	_world.set_tile(c.x, c.y, id)


func _take(c: Vector2i) -> void:
	var m: Node = _world.machines.get(c)
	if m != null:
		_world.machines.erase(c)
		m.free()


func _hoard(c: Vector2i) -> void:
	_take(c)
	_put(c, IDs.T.AIR)
	_build("Chest", c)
	_world.machines[c].permanent = true


## Мастерские тогда стояли чуть иначе: табличка попала бы в стену, сундук — в другом углу, терминала нет, а
## одна вся в другом месте.
func _move_ruins() -> void:
	for rc: Dictionary in _world.ruin_caches:
		var sign: Vector2i = rc["sign_cell"]
		var chest: Vector2i = rc["cell"]
		var desk := Vector2i(int(rc["cx"]) + int(rc["half"]) - 1, int(rc["floor"]) - 1)
		match int(rc["index"]):
			0:
				_put(sign, IDs.T.STONE)
			1:
				_put(sign, IDs.T.STONE)
				_put(desk, IDs.T.AIR)
			2:
				_take(chest)
				_hoard(chest + Vector2i(-1, 0))
			3:
				_take(chest)
				_put(sign, IDs.T.STONE)
				_put(sign + Vector2i.UP, IDs.T.STONE)
				var chapter: int = _world.terminal_chapters[desk]
				_world.terminal_chapters.erase(desk)
				_world.terminals.erase(desk)
				_put(desk, IDs.T.AIR)
				desk = Vector2i(clampi(desk.x + 45, 20, _world.W - 20), clampi(desk.y - 4, 60, _world.H - 12))
				for x in range(desk.x - 10, desk.x + 2):
					_put(Vector2i(x, desk.y + 1), IDs.T.STEEL)
					for y in range(desk.y - 3, desk.y + 1):
						_take(Vector2i(x, y))
						_put(Vector2i(x, y), IDs.T.STONE if x == desk.x - 10 else IDs.T.AIR)
				_put(desk, IDs.T.TERMINAL)
				_put(desk + Vector2i(-9, 0), IDs.T.SCRAP_ORE)
				_hoard(desk + Vector2i(-5, 0))
				_world.terminal_chapters[desk] = chapter
				_world.terminals.append(desk)
			4:
				_take(chest)


## Земля в этом столбце раньше была другой высоты: табличка окажется в породе или в воздухе.
func _dig(x: int) -> void:
	var kind: int = _rng.randi_range(0, 3)
	var tall: int = _rng.randi_range(1, 24)
	for cx in range(x - 1, x + 2):
		if cx < 2 or cx > _world.W - 3 or kind == 0:
			continue
		var g: int = _world.surface[cx]
		for k in tall:
			var c := Vector2i(cx, g - 1 - k if kind == 1 else g + k)
			if c.y > 1 and c.y < _world.H - 6 and not _world.machines.has(c):
				_put(c, IDs.T.STONE if kind == 1 else IDs.T.WATER if kind == 3 and k < 2 else IDs.T.AIR)


## Город прежней раскладки. На месте кварталов — холмы, деревья, постройки игрока и фонари прежней улицы.
## Канатки над ним ещё нет; в одном мире её место свободно, в другом что-нибудь мешает.
func _old_town() -> void:
	var plan: Dictionary = _world.city_cable
	if not plan.is_empty():
		for c: Vector2i in plan["pylons"] + [plan["lever"], plan["ember"]]:
			_take(c)
		_world.cableway.set_state({})
	if _layout < 2:
		for x in _world.W:
			if _world._city_cols[x] != 0 and _rng.randi_range(0, 4) > 0:
				_old_column(x)
	if plan.is_empty() or _era != Era.CATS:
		return
	var pylons: Array = plan["pylons"]
	for k in pylons.size() - 1:
		var a: Vector2i = pylons[k]
		var b: Vector2i = pylons[k + 1]
		for x in range(mini(a.x, b.x) - 1, maxi(a.x, b.x) + 2):
			for y in range(mini(a.y, b.y) - 3, maxi(a.y, b.y) + 1):
				_take(Vector2i(x, y))
				_put(Vector2i(x, y), IDs.T.AIR)
	for c: Vector2i in [plan["lever"], plan["ember"]]:
		_take(c)
		_put(c, IDs.T.AIR)


func _old_column(x: int) -> void:
	var g: int = _world.surface[x] + _rng.randi_range(-3, 3)
	for y in range(_world.surface[x] - 8, _world.surface[x] + 5):
		var c := Vector2i(x, y)
		if not _world.machines.has(c):
			_put(c, IDs.T.AIR if y < g else IDs.T.GRASS if y == g else [IDs.T.DIRT, IDs.T.STONE][_rng.randi_range(0, 1)])
	_world.surface[x] = g
	for i in _rng.randi_range(0, 2):
		var c := Vector2i(x, g - _rng.randi_range(1, 12))
		if _world.machines.has(c):
			continue
		_put(c, [IDs.T.LIGHT_CRYSTAL, IDs.T.LIGHT_CRYSTAL, IDs.T.LIGHT_CRYSTAL, IDs.T.LOG, IDs.T.GLASS, IDs.T.TREE,
				IDs.T.LEAVES, IDs.T.DOOR][_rng.randi_range(0, 7)])
		if _rng.randi_range(0, 3) == 0:
			_world.set_sheath(c, 1)


## Снятая фабрика: постройки, вещи в рюкзаке, в сундуках, в мешках и на земле. Файл второй версии, и фон в нём
## пишет столбец одним байтом.
func _age_things(data: Dictionary) -> void:
	data["version"] = 2
	var narrow := PackedByteArray()
	var wide: PackedByteArray = data["world"]["sheath"]
	for i in range(0, wide.size(), 6):
		if wide[i + 1] == 0:
			narrow.append_array([wide[i], wide[i + 2], wide[i + 4], 0])
	data["world"]["sheath"] = narrow
	for kind in GONE_KINDS:
		data["machines"].insert(_rng.randi_range(0, data["machines"].size()), {"kind": kind, "cell": _aloft(), "hp": 100.0})
	# Вещи снятых построек лягут в ближний к лагерю сундук. Место в нём есть: иначе лишнее упало бы на землю.
	var box := _near_chest(data["machines"])
	for i in box["slots"].size():
		if i % 2 == 0:
			box["slots"][i] = [0, 0]
	for m: Dictionary in data["machines"]:
		if m["kind"] == "Chest" and m != box and _rng.randi_range(0, 5) == 0:
			m["slots"][_rng.randi_range(0, 9)] = [GONE_MIXED[_rng.randi_range(0, GONE_MIXED.size() - 1)], _rng.randi_range(1, 9)]
	var bag: Array = data["player"]["inv"]
	for i in bag.size():
		if i % 3 == 0:
			bag[i] = [0, 0]
		elif i % 3 == 1:
			bag[i] = [(GONE_MIXED + GONE_PLAIN)[_rng.randi_range(0, GONE_MIXED.size() + GONE_PLAIN.size() - 1)], _rng.randi_range(1, 9)]
	for thing: Dictionary in data["items"]:
		if thing.get("bag", []).is_empty():
			if _rng.randi_range(0, 1) == 0:
				thing["id"] = GONE_PLAIN[_rng.randi_range(0, GONE_PLAIN.size() - 1)]
				thing.erase("dna")
		else:
			thing["bag"].append([GONE_MIXED[_rng.randi_range(0, GONE_MIXED.size() - 1)], _rng.randi_range(1, 9)])
	# Цель тогда считалась от ядра: её этапы игра сдвигает.
	data["game"].erase("nights_survived")
	data["game"].erase("stats_ore")
	data["game"]["objective_stage"] = _rng.randi_range(0, 5)


## Файл самой первой версии: сундуки, фабрика и больше ничего.
func _strip(data: Dictionary) -> void:
	# Счётчика данных и пряток в вентиляции в игре больше нет.
	data["game"]["research"] = 5
	data["player"]["hide_timer"] = 0.0
	data["player"]["hide_cd"] = 0.0
	_leave(data, FIRST.keys())
	for section: String in FIRST:
		if not FIRST[section].is_empty():
			_leave(data[section], FIRST[section])
	data["machines"] = data["machines"].filter(func(m: Dictionary) -> bool:
			return m["kind"] == "Chest" or m["kind"] in GONE_KINDS)
	for m: Dictionary in data["machines"]:
		_leave(m, FIRST_MACHINE)
	for thing: Dictionary in data["items"]:
		_leave(thing, FIRST_ITEM)


func _leave(section: Dictionary, fields: Array) -> void:
	for field: String in section.keys():
		if not fields.has(field):
			section.erase(field)


func _near_chest(machines: Array) -> Dictionary:
	var best: Dictionary = {}
	var near: int = 1 << 30
	for m: Dictionary in machines:
		if m.has("slots"):
			var away: Vector2i = (m["cell"] - _world.beacon_cell).abs()
			if away.x + away.y < near:
				near = away.x + away.y
				best = m
	return best
