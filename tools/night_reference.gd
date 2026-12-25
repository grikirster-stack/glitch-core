extends SceneTree
## Эталон директора ночи для ядра на Rust (ADR-037). Настоящий Threat.tick ведёт ночь на готовых
## мирах, а инструмент двигает героев, убирает тени, роет ходы, меняет базу и включает релей.
## Все события и состояние директора сверяет engine/examples/verify_night.rs.
##
##     python3 -B tools/engine_check.py night

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/night.bin"
const STEP := 1.0 / 60.0
const PARTS := 16


## Герой, которого видит директор.
class Hero:
	extends Node2D
	var server_ghost := false
	var net_linked := true
	var targetable := true

	func net_targetable() -> bool:
		return targetable


## Постройка базы. Node, а не Node2D: касание теней считает только до героя.
class Part:
	extends Node
	var kind := ""
	var cell := Vector2i.ZERO
	var on := false

	func burning() -> bool:
		return on

	func lit() -> bool:
		return on

	func fuel_units() -> int:
		return 2 if on else 0


var world: Node
var game: Node
var threat: Node
var heroes: Array[Hero] = []
var bodies: Array = []
var fresh: Array = []
var events: Array = []
var frame := 0
var rng := RandomNumberGenerator.new()
var ticks := 0
var spent := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write() else 1)


func _write() -> bool:
	world = root.get_node("World")
	game = root.get_node("Game")
	threat = root.get_node("Threat")
	# В режиме --script этот класс обращается к автозагрузкам, поэтому грузим его здесь.
	var biomes := load("res://scripts/world/biomes.gd")
	world.blind = true
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	threat.vent_warning.connect(func(cell: Vector2i) -> void:
		events.append(["warning", frame, cell, threat.pending[-1]["kind"]]))
	threat.phantom_spawned.connect(func(body: Node2D) -> void:
		bodies.append(body)
		fresh.append(body))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	_store(file, _formulas())
	var worlds := 0
	for seed_value in SEEDS:
		for biome in biomes.ORDER:
			world.biome = biome
			world.generate(seed_value)
			rng.seed = hash([seed_value, biome, "night"])
			_store(file, {"seed": seed_value, "biome": biome, "home": world.spawn_point, "night": _night(worlds)})
			worlds += 1
	var ok := file.get_error() == OK
	file.close()
	_leave()
	print("Ночь — %d миров, шагов %d, в среднем %.1f мкс на шаг" % [worlds, ticks, float(spent) / float(ticks)])
	return ok


func _store(file: FileAccess, record: Dictionary) -> void:
	var bytes := var_to_bytes(record)
	file.store_32(bytes.size())
	file.store_buffer(bytes)


# ------------------------------------------------------------------ ФОРМУЛЫ

func _formulas() -> Dictionary:
	var numbers := PackedFloat64Array()
	for night in [1, 2, 3, 6]:
		for relay in [false, true]:
			for players in [1, 2, 3, 8, 12]:
				for k in 60:
					var level: float = k * 0.25
					numbers.append(threat.night_budget_n(level, players, night, relay))
					numbers.append(threat.cap_for_n(night, relay, players, level))
					numbers.append(threat.interval_for_n(level, players))
	var rosters := PackedStringArray()
	for base in 4:
		_set_base([[0, 0, 0, 0], [3, 1, 0, 0], [2, 0, 1, 0], [4, 0, 2, 1]][base])
		for night in [1, 3, 5, 6]:
			for relay in [false, true]:
				for doppels in 2:
					for k in 24:
						rosters.append(",".join(threat.plan_roster(k * 1.75, night, relay, doppels)))
	return {"numbers": numbers, "rosters": rosters}


# ------------------------------------------------------------------ НОЧЬ

func _night(k: int) -> Dictionary:
	threat.reset()
	_clear_bodies()
	var seed_value := rng.randi()
	threat._rng.seed = seed_value
	threat._pack_seq = 0
	game.day_number = [3, 1, 4, 6, 2, 9, 5, 7][k % 8]
	game.signal_sent = k % 3 == 2
	game.relay_active = false
	world.vents_sealed.clear()
	_set_heroes([1, 1, 2, 1, 3][k % 5])
	var parts := []
	for i in PARTS:
		var part := _change(i)
		game.time_of_day = 0.4 if i == PARTS - 2 else 0.9
		# Налёты сверяются отдельно: этой ночью он уже был.
		threat.last_raid_day = game.day_number
		part["dark"] = game.is_night()
		part["day"] = game.day_number
		part["relay"] = game.relay_active
		part["heroes"] = _hero_rows()
		part["base"] = PackedInt32Array([threat.burners_lit(), threat.pharos_lit(), threat.accumulators(),
				int(threat._fuel_stored())])
		var steps: int = rng.randi_range(60, 1000)
		part["steps"] = steps
		part["events"] = _play(steps)
		part["state"] = _state()
		parts.append(part)
	return {"rng": seed_value, "signal": game.signal_sent, "players": heroes.size(), "parts": parts}


func _play(steps: int) -> Array:
	events = []
	var start := Time.get_ticks_usec()
	for i in steps:
		frame = i
		var recalls: int = threat.wave_recalls
		var breaths: int = threat.union_log.size()
		var was: bool = threat.active
		var due: int = int(threat._wave_recall_due)
		threat.tick(STEP)
		# На границе ночи игра обнуляет свои счётчики, остаётся только обещанный отзыв.
		var same: bool = threat.active == was
		var retreats: int = threat.wave_recalls - recalls if same else due
		if retreats > 0:
			events.append(["retreat", i, retreats])
		if same and threat.union_log.size() != breaths:
			events.append(["breath", i])
		for body in fresh:
			events.append(["arrival", i, body.kind, body.global_position, body.pack_id,
					body.approach_t if body.seek_los else 0.0])
		fresh.clear()
	spent += Time.get_ticks_usec() - start
	ticks += steps
	return events


func _state() -> Dictionary:
	var pending := []
	for exit in threat.pending:
		pending.append([exit["cell"], exit["kind"], exit["t"]])
	return {
		"active": threat.active, "day": threat.night_day, "roster": ",".join(threat.roster),
		"numbers": PackedFloat64Array([threat.budget, threat.spawn_timer, threat._wave_clock, threat._swarm_touch]),
		"sent": threat._wave_out, "pending": pending, "rng": threat._rng.state, "bodies": bodies.size(),
	}


# ------------------------------------------------------------------ ЧТО ДЕЛАЕТ ИГРОК

## Правка перед очередным куском ночи. Она уже применена к игре, Rust повторит её по записи.
func _change(i: int) -> Dictionary:
	var part := {}
	if i == 0 or rng.randf() < 0.3:
		_set_base([rng.randi_range(0, 4), rng.randi_range(0, 2), rng.randi_range(0, 3), rng.randi_range(0, 1)])
	if i == PARTS / 2 and rng.randf() < 0.5:
		game.relay_active = true
	if i == PARTS - 1:   # Вторая ночь после дневного куска.
		game.day_number += 1
		game.relay_active = false
	if i > 0 and rng.randf() < 0.5:
		_move_heroes()
	if rng.randf() < 0.6:
		part["killed"] = _kill()
	if rng.randf() < 0.4 and not bodies.is_empty():   # Тень добралась до героя и стоит рядом.
		var at: int = rng.randi_range(0, bodies.size() - 1)
		bodies[at].player = heroes[rng.randi_range(0, heroes.size() - 1)]
		bodies[at].global_position = bodies[at].player.global_position \
				+ Vector2(rng.randf_range(-130.0, 130.0), rng.randf_range(-40.0, 0.0))
		part["came"] = [at, heroes.find(bodies[at].player), bodies[at].global_position]
	if rng.randf() < 0.4:
		part["tiles"] = _dig()
	if rng.randf() < 0.3:
		var vent: Vector2i = world.vents[rng.randi_range(0, world.vents.size() - 1)]
		if world.vents_sealed.has(vent):
			world.vents_sealed.erase(vent)
		else:
			world.vents_sealed[vent] = 40.0
		part["grate"] = vent
	return part


## Горелки, маяки, накопители и топливо в чужой топке у ядра.
func _set_base(counts: Array) -> void:
	for machine in world.machines.values():
		machine.free()
	world.machines.clear()
	var x: int = world.beacon_cell.x - 20
	for group in [["Burner", counts[0]], ["Pharos", counts[1]], ["Accumulator", counts[2]]]:
		for i in group[1]:
			var part := Part.new()
			part.kind = group[0]
			# Дальше 24 клеток от ядра топливо тень не чует.
			part.cell = Vector2i(x if counts[3] == 1 else x - 40, world.beacon_cell.y)
			part.on = true
			world.machines[Vector2i(x, -50)] = part
			x += 1


func _set_heroes(count: int) -> void:
	for hero in heroes:
		hero.free()
	heroes.clear()
	for i in count:
		var hero := Hero.new()
		root.add_child(hero)
		heroes.append(hero)
	game.player = heroes[0]
	game.players = heroes.duplicate()
	_move_heroes()


## У лагеря, где угодно на траве, в глубокой пещере или над краем мира.
func _move_heroes() -> void:
	for i in heroes.size():
		var at := Vector2i(world.W / 2 + rng.randi_range(-12, 12), 0)
		at.y = world.surface[at.x] - 1
		match rng.randi_range(0, 5):
			0, 1:
				at.x = rng.randi_range(4, world.W - 5)
				at.y = world.surface[at.x] - 1
			2:
				for k in 60:
					at = Vector2i(rng.randi_range(8, world.W - 9), rng.randi_range(60, world.H - 12))
					if world.get_tile_v(at) == IDs.T.AIR:
						break
			3:
				if rng.randf() < 0.3:
					at.y = -4
		heroes[i].position = world.cell_to_world(at) + Vector2(rng.randf_range(-7.0, 7.0), rng.randf_range(-7.0, 7.0))
		heroes[i].targetable = i == 0 or rng.randf() < 0.8


func _hero_rows() -> Array:
	return heroes.map(func(hero: Hero) -> Array: return [hero.global_position, hero.targetable])


func _kill() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in rng.randi_range(0, 4):
		if bodies.is_empty():
			break
		var at: int = rng.randi_range(0, bodies.size() - 1)
		bodies[at].free()
		bodies.remove_at(at)
		out.append(at)
	return out


func _clear_bodies() -> void:
	for body in bodies:
		body.free()
	bodies.clear()


## Проход у вентиляции, у героя или где придётся закрывается или открывается.
func _dig() -> PackedInt32Array:
	var out := PackedInt32Array()
	var c: Vector2i = world.world_to_cell(heroes[0].global_position)
	if rng.randf() < 0.6:
		c = world.vents[rng.randi_range(0, world.vents.size() - 1)]
	for k in rng.randi_range(1, 60):
		var at := c + Vector2i(rng.randi_range(-5, 5), rng.randi_range(-4, 4))
		if not world.in_bounds(at.x, at.y):
			continue
		var id: int = [IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.LIGHT_CRYSTAL, IDs.T.AIRLOCK_OPEN][rng.randi_range(0, 4)]
		world.set_tile_raw(at.x, at.y, id)
		world._update_astar(at.x, at.y)
		world._update_lights_around(at.x, at.y)
		out.append_array(PackedInt32Array([at.x, at.y, id]))
	return out


## Игра должна спокойно закрыться без наших заглушек.
func _leave() -> void:
	threat.reset()
	_clear_bodies()
	_set_base([0, 0, 0, 0])
	game.player = null
	game.players = []
	for hero in heroes:
		hero.free()
	game.time_of_day = 0.4
	game.day_number = 1
	game.signal_sent = false
	game.relay_active = false
