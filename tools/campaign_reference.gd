extends "res://tools/load_reference.gd"
## Эталон глав кампании для ядра на Rust (ADR-037): слова и приборы «Первого рейса», базы пяти глав и их
## прохождение от первой станции до звёзд. Сверяет engine/examples/verify_campaign.rs.
##
##   python3 -B tools/engine_check.py campaign

const RESULT := "res://engine/target/campaign.bin"
## Столько случайных нажатий получает каждый прибор.
const PRESSES := 400
## Все приборы, что бывают на станциях.
const DEVICES: Array[String] = ["cat", "shutter", "observe", "bearing", "read", "deck", "card", "scope", "probe", "beam",
	"beam_short", "beam_return", "glass", "signal", "crew", "fault", "order", "sled", "load", "kit", "trial", "trail",
	"guard", "stow", "deck_far", "gallery", "gallery_far"]
## Решения головоломок: номера кнопок по порядку.
const CHART := "00001001001114222332200433111333314"
const TRAIL := "00001001001114222332200433133314"
const HOLD := "00000111013223313221322013311"
const CROSSINGS := {"deck": "03", "deck_far": "0001123", "gallery": "1121123", "gallery_far": "2112111123"}

var _campaign: GDScript
var _tool: GDScript
var _story: GDScript
var _m: Node
var _log: Array
var _tiles: PackedByteArray


func _run() -> void:
	if not root.get_node("Game").voyage.is_inside_tree():
		# Котолёт ищет прежний край по дереву сцены, а игра сажает его туда в конце этого же кадра.
		_run.call_deferred()
		return
	_prepare()
	if not _open_campaign():
		quit(1)
		return
	var walks: Array = [
		_walk("postcard", "bridge", false, _postcard.bind(true)),
		_walk("postcard", "bridge", false, _postcard.bind(false)),
		_walk("post_radio", "bridge", false, _radio.bind("workshop")),
		_walk("post_radio", "light", false, _radio.bind("eaves")),
		_walk("post_cargo", "bridge", false, _cargo.bind(true)),
		_walk("post_cargo", "bridge", false, _cargo.bind(false)),
		_walk("post_launch", "bridge", false, _launch.bind(true)),
		_walk("post_snow", "bridge", false, _snow.bind(true)),
		_walk("post_snow", "light", false, _snow.bind(false)),
		_walk("post_snow", "light", true, _snow.bind(true)),
	]
	var actions := 0
	for walk: Dictionary in walks:
		actions += walk["log"].size()
	print("Главы кампании — %d прохождений, %d действий" % [walks.size(), actions])
	_finish(RESULT, {"book": _book(), "devices": _devices(), "walks": walks})


## Скрипты кампании. Глава запоминает, что сказала: ленты здесь никто не читает.
func _open_campaign() -> bool:
	_campaign = load("res://scripts/campaign/campaign.gd")
	_tool = load("res://scripts/campaign/flight_instrument.gd")
	_story = GDScript.new()
	_story.source_code = "extends \"res://scripts/campaign/first_flight.gd\"\nvar lines: Array = []\n\n" \
			+ "func say(text: String, color: Color = C_VOICE) -> void:\n\tlines.append(Tr.shown(text))\n\tsuper(text, color)\n"
	if _story.reload() != OK:
		printerr("Глава не собралась")
		return false
	return true


# ------------------------------------------------------------------ СЛОВА И ПРИБОРЫ

func _book() -> Array:
	var script: GDScript = load("res://scripts/campaign/flight_script.gd")
	var chapters: Array = range(1, 6).map(func(n: int) -> Dictionary: return script.chapter(n))
	return [chapters, script.ROUTES, load("res://scripts/campaign/first_flight.gd").INSTRUCTION, _campaign.CHAPTERS]


## Каждый прибор жмут как придётся: какая кнопка, что он ответил и что на нём теперь видно.
func _devices() -> Array:
	_rng.seed = 31337
	return DEVICES.map(func(kind: String) -> Array:
		var state := {}
		var presses: Array = []
		var buttons: int = _tool.options(kind).size()
		for i in PRESSES:
			# К решению случай не приведёт: то и дело жмём верную последовательность.
			for button: int in _hand(kind, buttons):
				var done: bool = _tool.operate(kind, state, button)
				presses.append([button, done, state.get("note", ""), _tool.readout(kind, state)])
				if done:
					state = {}
		return [kind, _tool.options(kind), _tool.readout(kind, {}), presses])


func _hand(kind: String, buttons: int) -> Array:
	var ready: String = {"bearing": CHART, "trail": TRAIL, "stow": HOLD}.get(kind, CROSSINGS.get(kind, ""))
	if kind in ["signal", "observe"]:
		ready = "0013"
	elif kind == "scope":
		ready = "4333322556"
	if ready != "" and _rng.randi_range(0, 60) == 0:
		return Array(ready.split("")).map(func(digit: String) -> int: return int(digit))
	return [_rng.randi_range(0, buttons - 1)]


# ------------------------------------------------------------------ ГЛАВА

func _walk(id: String, cargo: String, again: bool, play: Callable) -> Dictionary:
	_save._clear_world_nodes()
	_game.reset_run()
	_threat.reset()
	_forget_mobs()
	_settle_cat()
	var biomes: GDScript = load("res://scripts/world/biomes.gd")
	var is_snow := id == "post_snow"
	_world.yard_skip = true
	_world.village_force = -1
	_world.world_seed = -1
	_world.biome = biomes.SNOW if is_snow else biomes.MEADOW
	_world.generate(biomes.world_seed(_campaign.SEED, biomes.SNOW) if is_snow else _campaign.SEED)
	_game.voyage.reset()
	_game.voyage._cargo_t = 0.0
	_game.voyage._fort_t = 0.0
	_game._waters_t = 0.0
	_world._lava_timer = 0.0
	_world.lava_ticks = 0
	_world._fluid_timer = 0.0
	_enter()
	_hero.apply_skills(Skills.unpack(0))
	_hero.global_position = _world.spawn_point
	_m = _story.new()
	_m.configure(id, _campaign.CHAPTERS.find(id) + 1)
	current_scene.add_child(_m)
	_game.mission = _m
	_m.begin()
	_m.give_kit(_hero)
	_m.cargo = cargo
	_m.replay_loadout = again
	_tiles = PackedByteArray()
	_log = []
	var start := {
		"state": _sight(),
		"start": _m.start_x,
		"spawn": _world.spawn_point,
		"hero": _hero.global_position,
		"vents": _world.vents.duplicate(),
		"places": _m.positions.duplicate(),
		"bag": _hero.inv.slots.map(func(s: RefCounted) -> Array: return [s.id, s.count]),
		"plants": _world.plants.size(),
		"words": [_words("bridge"), _words("light")],
	}
	_m.cargo = cargo
	play.call()
	var walk := {"id": id, "cargo": cargo, "again": again, "start": start, "log": _log, "outro": _m.outro(),
			"marks": _m.star_marks()}
	current_scene.remove_child(_m)
	_m.free()
	_game.mission = null
	return walk


## Слова у каждой станции с таким третьим ящиком.
func _words(cargo: String) -> Array:
	_m.cargo = cargo
	return _m.stations.keys().map(func(key: String) -> Array:
		var kind: String = _m.mechanism(key)
		var options: Array = _tool.options(kind)
		var own: String = _m.button_label(key)
		return [key, kind, _m.action_label(key), _m.station_text(key), [own] if options.size() == 1 and own != "" else options])


## Что видно в главе прямо сейчас.
func _sight() -> Dictionary:
	var is_running: bool = _m.result == _m.Result.RUNNING
	var goals: Array = []
	if is_running:
		var tasks: Array = _m.book.episodes[_m.stage].tasks
		for i in tasks.size():
			var count: Vector2i = _m._count(tasks[i])
			var row: Array = _m._stages[_m.stage]["goals"][i]
			var have: int = count.y if _m._latched.has(i) else clampi(count.x, 0, count.y)
			goals.append([row[0], have, count.y, row[2], _m._point(tasks[i])])
	var near: Dictionary = _m.target_at(_hero.global_position)
	var rocket: Vector2i = _game.voyage.rocket_cell
	var state := {
		"stage": _m.stage,
		"found": _m.found.keys(),
		"open": _m.stations.keys().filter(func(key: String) -> bool: return _m.available(key)),
		"hint": Tr.shown(_m.live_hint()) if is_running else "",
		"goals": goals,
		"near": [near["key"], near["label"], near["pos"]] if not near.is_empty() else [],
		"party": _m.runners.duplicate(),
		"brake": _m.brake,
		"cargo": _m.cargo,
		"raid": _m.raid_step,
		"trial": _m.trial_live,
		"won": not is_running,
		"lines": _m.lines.duplicate(),
		"clock": "%s %s" % [_bits(_game.time_of_day), _bits(_game.game_time)],
		"rocket": [rocket, _bits(_game.voyage.fuel), _game.voyage.fueling] if rocket.x >= 0 else [],
		"arcs": _game.core_arcs,
		"machines": "\n".join(_world.machines.values().map(_machine)),
		"foes": get_nodes_in_group("phantom").map(func(p: Node2D) -> Vector2: return p.global_position),
		"ninjas": _mobs("NINJA").map(func(n: Node2D) -> Vector2: return n.global_position),
	}
	if is_running:
		# Глава сверяет задачи четыре раза в секунду, а журнал здесь смотрят в любую минуту.
		_m.goals = goals.map(func(goal: Array) -> Dictionary: return {"text": goal[0], "have": goal[1], "need": goal[2]})
		_m.hint = _m.live_hint()
		state["log"] = _journal()
	if _world.tiles != _tiles:
		_tiles = _world.tiles.duplicate()
		state["tiles"] = _tiles
	return state


func _machine(m: Node) -> String:
	var stock: Array = []
	if m.kind == "Burner":
		stock = m.fuel
	elif m.kind == "Chest":
		stock = m.slots.filter(func(s: RefCounted) -> bool: return not s.is_empty()) \
				.map(func(s: RefCounted) -> Array: return [s.id, s.count])
	return "%s %s %d %s %s [%s]" % [m.kind, _cell(m.cell), m.dir if "dir" in m else 0, m.permanent, m.turn_free,
			" ".join(stock.map(func(row: Array) -> String: return "%d×%d" % [row[0], row[1]]))]


## Путевой журнал, каким его показывает окно.
func _journal() -> Array:
	var opened: String = _m.opened
	_m.opened = "@journal"
	_m.desk.refresh()
	_m.opened = opened
	return [_m.desk.heading.text, _m.desk.body.text, _m.desk.status.text]


# ------------------------------------------------------------------ ДЕЙСТВИЯ

func _do(action: Array) -> void:
	_m.lines.clear()
	match action[0]:
		"go":
			_hero.global_position = action[1]
		"press":
			var rev: int = _m.station_version(action[1])
			_m.operate(_hero, action[1], action[2], rev, _m.stage)
			var state: Dictionary = _m.controls.get(action[1], {})
			var kind: String = _m.mechanism(action[1])
			action.append_array([rev, _m.station_version(action[1]) > rev, state.get("note", ""), _tool.readout(kind, state)])
		"stale":
			_m.operate(_hero, action[1], action[2], action[3], action[4])
		"frames":
			for frame in action[1]:
				_frame()
				_m._process(FRAME)
		"tile":
			_world.set_tile(action[1].x, action[1].y, action[2])
		"mirror":
			_machines.place_machine("Mirror", action[1])
		"turn":
			_world.machines[action[1]].turn()
		"take":
			_hero.inv.remove_id(action[1], action[2])
		"give":
			_hero.inv.add(action[1], action[2])
		"arc":
			_game.core_feed(action[1])
		"kill":
			for p: Node2D in get_nodes_in_group("phantom"):
				p.queue_free()
		"fly":
			_game.voyage.set_aboard(_hero, true)
			var why: String = _game.voyage.request_launch(_hero)
			if why != "":
				printerr("Котолёт не взлетел: ", why)
				_broken = true
		"file":
			_m.active_run = true
			_m._checkpoint()
			action.append(FileAccess.get_file_as_bytes(_m._checkpoint_path()))
			_m.active_run = false
	_log.append([action, _sight()])


## Подойти к станции и нажать кнопки по порядку.
func _tap(key: String, buttons: String = "0") -> void:
	_do(["go", _m.action_point(key)])
	for digit in buttons:
		_do(["press", key, int(digit)])


## Довести до дела прибор с лучом или переход.
func _solve(key: String) -> void:
	var kind: String = _m.mechanism(key)
	if CROSSINGS.has(kind):
		_tap(key, CROSSINGS[kind])
		return
	for mask in 16:
		if _tool.trace(kind, mask).back() == _tool.outlet(kind):
			var buttons := ""
			for bit in 4:
				if mask & (1 << bit):
					buttons += str(bit)
			_tap(key, buttons + "4")
			return


func _frames(count: int) -> void:
	_do(["frames", count])


# ------------------------------------------------------------------ ПРОХОЖДЕНИЕ

func _postcard(by_creek: bool) -> void:
	_do(["go", _m.pos("table") + Vector2(200.0, 0.0)])
	_do(["press", "table", 0])
	_do(["go", _m.pos("table") + Vector2(30.0, 0.0)])
	_do(["stale", "table", 0, 5, 0])
	_do(["stale", "table", 0, 0, 1])
	_tap("table")
	_do(["press", "table", 0])
	_tap("shutter")
	_tap("puddle", "1113")
	_do(["file"])
	_tap("puddle", "0013")
	_frames(20)
	_tap("creek" if by_creek else "roof", CHART)
	_frames(20)
	if by_creek:
		_solve("loft")
	else:
		_tap("vine")
	_tap("card", "101")
	_do(["file"])
	_tap("scope", "64333322556")


func _radio(yard: String) -> void:
	_tap("ryzh")
	_tap("probe", "1012")
	_frames(3)
	_tap("glass", "021")
	_frames(20)
	_do(["file"])
	# Зеркало котик делает в рюкзаке: этим занят эталон рюкзака.
	_do(["take", IDs.I.GLASS, 1])
	_do(["give", IDs.I.MIRROR, 1])
	_frames(2)
	for key: String in ["receive", yard]:
		var corner: Vector2i = _m.positions[key]
		_do(["go", _m.pos(key) + Vector2(40.0, 0.0)])
		if key == "receive":
			_do(["take", IDs.I.MIRROR, 1])
			_do(["mirror", corner])
		for cell: Vector2i in [corner, corner + Vector2i(0, -2)]:
			while _world.machines[cell].dir != 0:
				_do(["turn", cell])
			_frames(20)
	_frames(20)
	_tap("call", "0013")
	_tap("crew", "210")
	_tap("fault", "01")
	_tap("manifest")


## Привести сани к станции: котик идёт чуть впереди.
func _tow(key: String) -> void:
	for step in 400:
		var sled: Vector2 = _m.runners[0]
		if absf(_m.pos(key).x - sled.x) < 24.0:
			return
		_do(["go", _m._surface_pos(move_toward(sled.x, _m.pos(key).x, 60.0 if step % 9 > 0 else 180.0))])
		_frames(12)


func _cargo(upper: bool) -> void:
	_tap("order", "012")
	_tap("sled")
	_tap("@sled")
	_do(["go", _m.runners[0] + Vector2(300.0, 0.0)])
	_frames(2)
	_tap("@sled")
	_do(["go", _m.runners[0] + Vector2(300.0, 0.0)])
	_frames(2)
	if upper:
		_tap("timber")
		_solve("bridge")
	else:
		_solve("drain")
		_tap("gate")
	_do(["file"])
	_tap("coal")
	_tow("coal")
	_tap("coal")
	_tap("tracks")
	_tow("lens")
	_tap("lens")
	_tow("unload")
	_tap("unload")
	_tap("kit", "20212" if upper else "12")
	_tap("kit", "02" if upper else "12")
	_tap("hull", HOLD)


func _launch(waits: bool) -> void:
	_tap("@cargo", "012")
	_tap("shield", "1012")
	_tap("west")
	_tap("east")
	_frames(20)
	var ship: Vector2i = _game.voyage.rocket_cell
	_do(["tile", ship + Vector2i(-4, 0), IDs.T.LIGHT_CRYSTAL])
	_frames(20)
	_do(["file"])
	_tap("trial")
	_do(["press", "trial", 0])
	_frames(60)
	if waits:
		_frames(1760)
	else:
		_do(["kill"])
	_frames(20)
	for color: int in [1, 3, 2, 4, 6, 5]:
		_do(["arc", color])
		_frames(4)
	_frames(20)
	for part in 19:
		_frames(300)
		if part == 7:
			_do(["file"])
	_do(["fly"])
	_frames(16 * 60 + 40)


func _snow(ridge: bool) -> void:
	_frames(2)
	_tap("crate", ("02" if _m.cargo == "bridge" else "12") if _m.replay_loadout else "0")
	_tap("pipe", "0013")
	_tap("tisha")
	_tap("prints", TRAIL)
	_tap("iva")
	_frames(20)
	_solve("cross1")
	_do(["file"])
	_solve("cross2")
	_tap("ember")
	_frames(20)
	for step in 600:
		if _m.found.has("home"):
			break
		var last: Vector2 = _m.runners[2]
		_do(["go", _m._surface_pos(move_toward(last.x, _m.pos("home").x, 90.0 if step % 11 > 0 else 260.0))])
		_frames(12)
	_frames(20)
	_do(["file"])
	_tap("stove")
	_frames(3)
	_tap("ridge" if ridge else "stair")
	_frames(20)
	_solve("beacon")
	_frames(20)
	_tap("reply", "0013")


# ------------------------------------------------------------------ КАДР

## Кадр главы: в неё никто не приходит сам, поэтому птиц, Мура, червей и ниндзя здесь нет.
func _frame() -> void:
	_look_around()
	_world._defense_tick(FRAME)
	if _world._light_door_wait > 0.0:
		_world._light_door_wait -= FRAME
		if _world._light_door_wait <= 0.0:
			_world.update_light_doors()
	var waits: float = _world._light_door_wait
	_world._light_door_wait = 0.0
	_world._beams_tick()
	_world._light_door_wait = maxf(waits, _world._light_door_wait)
	_world._fluid_timer += FRAME
	if _world._fluid_timer >= _world.FLUID_STEP:
		_world._fluid_timer = 0.0
		_world._fluid_tick()
	_game.game_time += FRAME
	_game.advance_clock(_game.clock_step(_game.time_of_day, FRAME))
	_game._tick_cat(FRAME)
	_game._tick_flora(FRAME)
	_game.voyage._process(FRAME)
	_game.scenario_mode = false
	_threat.tick(FRAME)
	_game.scenario_mode = true
	for m in _world.machines.values():
		if WORKING.has(m.kind):
			m._process(FRAME)
	if _game.voyage.rocket != null:
		_game.voyage.rocket._process(FRAME)
	for p: Node2D in get_nodes_in_group("phantom"):
		if p.is_queued_for_deletion():
			p.free()
