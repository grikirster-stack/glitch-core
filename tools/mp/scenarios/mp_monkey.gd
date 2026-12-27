extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_monkey: «обезьянка» по сети. Клиент жмёт что попало — клавиши, мышь, окна, постройки (те же
## случайные шаги, что у monkey_play), а хост раздаёт ему случайные вещи и носит по двору, где стоит по
## одной постройке каждого вида. После этого у хоста и клиента должны сойтись постройки, рюкзак и клетки
## двора, а окна — закрываться. Любая ошибка скрипта роняет прогон.
## mp_monkey_server — то же на выделенном сервере, и клиентов двое: так играют в четырёх мирах.
##
## Долгая проба руками: -- --mp-scenario=mp_monkey --seed=7 --fuzz-ops=2000
## В нашем мире: -- --mp-scenario=mp_monkey_server --scenario-world=worlds/murgrad.json --seed=7

const Monkey: GDScript = preload("res://tools/scenarios/monkey_play.gd")
const STEPS: int = 150
## Сколько секунд ждать, пока обе стороны сойдутся: последние записи ещё в пути.
const SETTLE: float = 15.0
const YARD_W: int = 60
const YARD_H: int = 34
## Клетки, которые живут сами (вода течёт, трава растёт): у клиента они приходят порциями.
const LIVE_TILES: Array = [IDs.T.WATER, IDs.T.LAVA]

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _steps() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fuzz-ops="):
			return int(a.get_slice("=", 1))
	return STEPS


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	var spot: Vector2i = flat_cell()
	var heroes: Array = range(clients).map(func(i: int) -> Player: return hero_of(i))
	if heroes.has(null) or spot.x < 0:
		ok("прокси клиентов и ровная площадка есть", false)
		await barrier("yard")
		await barrier("played")
		await barrier("done")
		finish()
		return
	_rng.seed = int(scene.get("seed_value")) * 7411 + 13
	player.invuln = 1.0e9
	var hands: ScenarioBase = _monkey()
	hands._yard()
	for p: Player in heroes:
		hands.player = p
		hands._new_hands()
		await teleport_proxy(p, World.cell_to_world(spot))
	_prepare(heroes)
	var steps: int = _steps()
	share_put("plan", {"steps": steps, "seed": _rng.seed})
	await barrier("yard")
	var before: Array = heroes.map(_state)
	var t0: float = now()
	while now() - t0 < 60.0 + steps * 1.5 and range(clients).any(func(i: int) -> bool: return share_get("played%d" % i) == null):
		await wait(_rng.randf_range(0.4, 1.5) / clients)
		_carry(heroes[_rng.randi_range(0, clients - 1)], hands)
	await barrier("played", -1, 60.0)
	for p: Player in heroes:
		if not is_instance_valid(p):
			continue
		p.invuln = 1.0e9
		await wait_until(func() -> bool: return not p.dead, 20.0)
		if p.house == null:
			await teleport_proxy(p, World.cell_to_world(spot))
	share_put("spot", [spot.x, spot.y])
	for i in clients:
		await _compare(i, heroes[i], before[i])
	share_put("compared", true)
	await barrier("done", -1, 60.0)
	var keys: Array = ["plan", "spot", "compared"]
	for i in clients:
		keys.append_array(["played%d" % i, "client%d" % i])
	share_clear(keys)
	hands.queue_free()
	finish()


## Мир у хоста и у клиента i: ждём, пока последние записи дойдут, и сверяем.
func _compare(i: int, hero: Player, before: Dictionary) -> void:
	if not is_instance_valid(hero):
		ok("c%d: герой клиента на месте" % i, false)
		return
	var why: Array = ["клиент не прислал"]
	var same: bool = await wait_until(func() -> bool:
		var theirs = share_get("client%d" % i)
		if not (theirs is Dictionary):
			return false
		why.assign(_differs(_state(hero), theirs))
		return why.is_empty(), SETTLE)
	ok("c%d: у хоста и клиента один мир: постройки, рюкзак, клетки двора" % i, same, "; ".join(why))
	var after: Dictionary = _state(hero)
	for part in after:
		print("  c%d %s: сверено %d, за игру сменилось %d" % [i, part, after[part].size(), _changed(before[part], after[part])])


## Хост между делом: перенести котика к случайной постройке, дать вещей, сменить время суток.
func _carry(p0: Player, hands: ScenarioBase) -> void:
	if not is_instance_valid(p0) or p0.dead or p0.house != null or p0.riding >= 0 or p0.sleeping:
		return
	var r: float = _rng.randf()
	if r < 0.6:
		var cells: Array = World.machines.keys()
		var m = World.machines[cells[_rng.randi_range(0, cells.size() - 1)]]
		if is_instance_valid(m):
			p0.global_position = m.global_position + Vector2(_rng.randf_range(-20.0, 20.0), -8.0)
			p0.vel = Vector2.ZERO
	elif r < 0.75:
		hands._new_hands()
	elif r < 0.8:
		Game.time_of_day = _rng.randf()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("yard")
	var plan = share_get("plan")
	if not (plan is Dictionary):
		ok("c%d: план получен" % i, false)
		await barrier("played")
		await barrier("done")
		finish()
		return
	var hands: ScenarioBase = _monkey()
	hands.rng.seed = int(plan["seed"]) + 1 + i
	for step in int(plan["steps"]):
		hands.trail.append("%d %s" % [step, await hands._one_step()])
		if hands.trail.size() > 12:
			hands.trail.pop_front()
		hands._look_around()
		if not Net.is_client():
			hands._mark("в игре", "связь оборвалась")
			break
	hands.release_all()
	hands.release_keys()
	hands.clear_input()
	for k in 10:
		if not UI.blocking():
			break
		await hands._key(KEY_ESCAPE)
	if UI.blocking():
		hands._mark("окно закрывается", "десять Esc не помогли: %s" % hands._windows())
	share_put("played%d" % i, true)
	await barrier("played", -1, 60.0 + int(plan["steps"]))
	await wait_until(func() -> bool: return share_get("spot") != null, 40.0)
	var t0: float = now()
	while share_get("compared") == null and now() - t0 < SETTLE * clients + 10.0:
		share_put("client%d" % i, _state(player))
		await wait(0.5)
	# Дойти до ровного пола и сохранить мир может только хост.
	var labels: Array = ["в игре"] + hands.labels.filter(func(name: String) -> bool: return name not in ["котик идёт", "сохранение цело"])
	for label in labels:
		ok("c%d: за %d шагов: %s" % [i, int(plan["steps"]), label], not hands.bad.has(label), str(hands.bad.get(label, "")))
	print("  действий по видам: %s" % str(hands.done_kinds))
	hands.queue_free()
	await barrier("done", -1, 60.0)
	finish()


# ------------------------------------------------------------------ ОБЩЕЕ

## Своё у наследника (mp_monkey_story): чьи лапы жмут и что хост готовит в мире до начала.
func _hands() -> GDScript:
	return Monkey


func _prepare(_heroes: Array) -> void:
	pass


func _monkey() -> ScenarioBase:
	var hands: ScenarioBase = _hands().new()
	hands.setup(runner, scene)
	hands.online = true
	hands.rng.seed = int(scene.get("seed_value")) * 6151 + 29
	for k in DB.item_defs.keys():
		if int(k) != IDs.I.NONE and not DB.item_legacy(int(k)):
			hands.items.append(int(k))
	hands.items.sort()
	add_child(hands)
	return hands


## Что должно совпасть: постройки по клеткам, вещи в рюкзаке, клетки двора.
func _state(hero: Player) -> Dictionary:
	var built: Dictionary = {}
	for c in World.machines:
		var m = World.machines[c]
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			built[c] = String(m.kind)
	var bag: Dictionary = {}
	for i in hero.inv.slots.size():
		var s: ItemStack = hero.inv.slots[i]
		if not s.is_empty():
			bag[i] = [s.id, s.count]
	var tiles: Dictionary = {}
	for x in range(World.beacon_cell.x - 66, World.beacon_cell.x - 66 + YARD_W):
		for y in range(World.beacon_cell.y - YARD_H, World.beacon_cell.y + 4):
			var t: int = World.get_tile(x, y)
			if t != IDs.T.AIR and not LIVE_TILES.has(t):
				tiles[Vector2i(x, y)] = t
	return {"постройки": built, "рюкзак": bag, "клетки": tiles}


func _changed(a: Dictionary, b: Dictionary) -> int:
	var n: int = 0
	for key in a.merged(b):
		if a.get(key) != b.get(key):
			n += 1
	return n


func _differs(mine: Dictionary, theirs: Dictionary) -> Array:
	var out: Array = []
	for part in mine:
		var a: Dictionary = mine[part]
		var b: Dictionary = theirs.get(part, {})
		var n: int = 0
		var first: String = ""
		var keys: Dictionary = a.merged(b)
		for key in keys:
			if a.get(key) != b.get(key):
				n += 1
				if n <= 4:
					first += " %s: хост %s, клиент %s;" % [str(key), str(a.get(key)), str(b.get(key))]
		if n > 0:
			out.append("%s — расходится %d:%s" % [part, n, first])
	return out
