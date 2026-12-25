extends ScenarioBase
## Четыре мира на серверах (worlds/*.json, docs/constellation.md): в каждом есть чем заняться, и всё
## это сосед достраивает сам из одного своего запаса.
##  * файлы: без замечаний; у каждого — ёлка с огнями и площадка с мячом, постройки никуда не
##    сдвинуты, запас покрывает всю библиотеку;
##  * сосед достраивает библиотеку до конца, смена за сменой, и ничего не просит;
##  * уголь кончился — огоньки ждут, а стройка идёт; зритель посреди площадки её не держит;
##  * мяч: площадка готова, рядом герой — сосед выкатывает мяч; унесли — следующий завтра;
##  * попал в кольцо, забил гол — над площадкой салют;
##  * в навес у порта и в беседку входят: стены — занавески из гирлянд;
##  * рисунок на экране сосед не стирает;
##  * сохранение помнит, что из запаса не влезло и где мяч уже выкатывали; клиенту это не идёт;
##  * высота земли из файла (ground) держит постройку на месте, а для чужого рельефа не берётся.

const DIR: String = "res://worlds/"
const WORLDS: Dictionary = {"murgrad.json": 3591017301, "kosmosklon.json": 31337,
		"rubber_forest.json": 1, "clockwork_yard.json": 2}
const NOON: float = 0.3
const FAST: float = 8.0

var _post: KeeperPost = null


func run() -> void:
	player.invuln = 1.0e9
	var seed0: int = World.world_seed
	var plain_hash: int = hash(World.tiles)
	var day0: int = Game.day_number
	var biome0: String = World.biome
	for file in WORLDS:
		_open(String(file), int(WORLDS[file]))
		await wait(0.4)
		_post = World.keeper_post()
		if _post == null:
			ok("%s: пост соседа стоит" % file, false)
			continue
		_checked(String(file))
		if file == "clockwork_yard.json":
			_no_coal()
		await _library(String(file))
		match String(file):
			"murgrad.json":
				await _walk_in("Навес у порта")
				await _hoop("Баскетбольная площадка")
				await _goal("Футбольное поле")
				await _picture("Навес у порта")
				_memory()
			"kosmosklon.json":
				_ground()
			"rubber_forest.json":
				await _walk_in("Беседка")
			"clockwork_yard.json":
				_post.chest().receive_item(IDs.I.COAL, 40)
				await _hoop("Баскетбол с салютом")
				await _goal("Футбольное поле с салютом")
				await _picture("Рисовальная стена")
	Engine.time_scale = 1.0
	_clear_balls()
	WorldPack.clear()
	World.biome = biome0
	_make(seed0)
	Game.day_number = day0
	ok("файлы сняты — мир прежний", not WorldPack.active() and hash(World.tiles) == plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ МИР

## Мир из файла; сосед работает быстро (темп и ноша), остальное — как на сервере.
func _open(file: String, sd: int) -> void:
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + file))
	j["keeper"]["pace"] = 4.0
	j["keeper"]["carry"] = 24
	var err: String = WorldPack.apply_text(JSON.stringify(j))
	ok("%s: файл мира применён" % file, err == "" and WorldPack.has_keeper(), err)
	World.biome = WorldPack.biome()
	_make(sd)


func _make(sd: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(sd)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _index(nm: String) -> int:
	for i in World.pack_structures.size():
		if String(World.pack_structures[i]["name"]) == nm:
			return i
	return -1


func _rect(nm: String) -> Rect2i:
	return World.pack_structures[_index(nm)]["rect"]


## Машины вида kind в постройке nm, слева направо.
func _of(nm: String, machine_kind: String) -> Array:
	var out: Array = []
	var rect: Rect2i = _rect(nm)
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			var m: MachineBase = World.machines.get(Vector2i(x, y)) as MachineBase
			if m != null and m.cell == Vector2i(x, y) and String(m.kind) == machine_kind:
				out.append(m)
	return out


func _checked(file: String) -> void:
	var res: Dictionary = WorldPack.parse(FileAccess.get_file_as_string(DIR + file))
	var names: Array = []
	var moved: Array = []
	var balls: int = 0
	for i in World.pack_structures.size():
		var rec: Dictionary = World.pack_structures[i]
		names.append(String(rec["name"]))
		if not bool(rec["ok"]) or String(rec["why"]) != "":
			moved.append("%s: %s" % [rec["name"], rec["why"]])
		if int(WorldPack.data["structures"][i]["ball"]) != IDs.I.NONE:
			balls += 1
	ok("%s: файл без замечаний, постройки на своих местах" % file, bool(res["ok"]) and (res["errors"] as Array).is_empty()
			and (res["warnings"] as Array).is_empty() and moved.is_empty(), "%s %s %s" % [res["errors"], res["warnings"], moved])
	ok("%s: есть ёлка с огнями и площадка с мячом, мячи в запасе" % file, names.has("Ёлка с огнями") and balls >= 1,
			"%s, площадок с мячом %d" % [str(names), balls])
	var need: Dictionary = _needed()
	var short: Array = []
	for e in WorldPack.keeper()["stock"]:
		need[int(e[0])] = int(need.get(int(e[0]), 0)) - int(e[1])
	for item in need:
		if int(need[item]) > 0:
			short.append("%s ×%d" % [DB.item_name(int(item)), int(need[item])])
	ok("%s: запаса соседа хватает на всю библиотеку" % file, short.is_empty(), "не хватает: " + ", ".join(PackedStringArray(short)))


## Сколько чего уйдёт на постройки библиотеки: предмет → штук.
func _needed() -> Dictionary:
	var out: Dictionary = {}
	var lib: Array = WorldPack.keeper()["library"]
	for s in WorldPack.data["structures"]:
		if not lib.has(String(s["name"])):
			continue
		for row in s["rows"]:
			for ch in String(row):
				var v: int = int((s["legend"] as Dictionary).get(ch, 0))
				var item: int = IDs.I.NONE
				if v <= WorldPack.MACHINE_BASE:
					item = int(s["machines"][WorldPack.MACHINE_BASE - v]["item"])
				elif v > 0:
					item = KeeperRules.cost_item(v)
				if item != IDs.I.NONE:
					out[item] = int(out.get(item, 0)) + 1
	return out


## Поломки, кроме пустых топок: уголь — не стройка.
func _faults() -> Array:
	var out: Array = []
	for f in KeeperRules.faults(_post.blueprint(), _post.cell, 9999):
		if String(f.get("fix", "")) != "fuel":
			out.append(f)
	return out


func _built() -> bool:
	return not _post.lib_busy and _post.state == KeeperPost.St.HOME and _faults().is_empty()


## Весь уголь соседа пропал: и из сундука, и из остатка запаса.
func _no_coal() -> void:
	var box: Chest = _post.chest()
	for i in box.slots.size():
		if int(box.slots[i].id) == IDs.I.COAL:
			box.slots[i] = ItemStack.new()
	_post._kit_left.erase(IDs.I.COAL)


## Дождаться cond, не дожидаясь соседа в пути: проверяется стройка, а не прогулка.
func _hurry(cond: Callable, sec: float) -> bool:
	return await wait_until(func() -> bool:
		if _post.state == KeeperPost.St.GO or _post.state == KeeperPost.St.BACK:
			_post._timer = 0.0
		elif _post.state == KeeperPost.St.FIX:
			_post._fix_t = 0.0
		else:
			_post._scan_t = 0.0
		return cond.call(), sec)


func _library(file: String) -> void:
	var lib: Array = WorldPack.keeper()["library"]
	Engine.time_scale = FAST
	Game.time_of_day = NOON
	stand_at_cell(_post.cell + Vector2i(3, 0))
	await _hurry(func() -> bool: return _post.lib_day > 0 and _faults().is_empty(), 200.0)
	var slow: Array = []
	for k in lib.size():
		Game.time_of_day = NOON
		Game.day_number += 1
		if String(lib[k]) == "Ледовый каток":
			await _watcher(k)
		var began: bool = await _hurry(func() -> bool: return _post.lib_n == k + 1, 300.0)
		var done: bool = began and await _hurry(_built, 500.0)
		if not done:
			slow.append("%s: начал %s, просит «%s», занят %d/%d, не готово %d, ближние %s, сундук %s" % [lib[k], began,
					_post.asks_text(), _post.state, _post.job, _faults().size(), str(_faults().slice(0, 4)), str(_post.own_stock())])
			break
	Engine.time_scale = 1.0
	ok("%s: сосед достроил всю библиотеку — %d построек — из своего запаса" % [file, lib.size()],
			slow.is_empty() and _post.lib_n == lib.size() and _faults().is_empty(), str(slow))


## Зритель стоит посреди будущего катка: сосед обходит его и достраивает остальное.
func _watcher(k: int) -> void:
	var rect: Rect2i = _rect("Ледовый каток")
	stand_at_cell(Vector2i(rect.get_center().x, rect.end.y - 1))
	await _hurry(func() -> bool: return _post.lib_n == k + 1, 300.0)
	var around: bool = await _hurry(func() -> bool: return _faults().size() <= 2, 900.0)
	ok("зритель посреди площадки стройку не держит: сосед обошёл его", around and _faults().size() >= 1,
			"осталось %s" % str(_faults()))
	stand_at_cell(_post.cell + Vector2i(3, 0))


# ------------------------------------------------------------------ НАВЕС, БЕСЕДКА, ЭКРАНЫ

## Котик проходит постройку насквозь: стены — занавески, внутри светло и сухо.
func _walk_in(nm: String) -> void:
	var rect: Rect2i = _rect(nm)
	stand_at_cell(Vector2i(rect.position.x + 1, rect.end.y - 2))
	await wait(0.3)
	hold(KEY_D)
	var through: bool = await wait_until(func() -> bool:
		return player.global_position.x > float((rect.end.x - 1) * World.TILE), 6.0)
	release(KEY_D)
	ok("«%s»: стены — занавески, котик входит и выходит" % nm, through,
			"постройка %s, котик %s" % [rect, player.global_position / float(World.TILE)])
	ok("«%s»: внутри печка, котёл и лежанка" % nm, _of(nm, "Oven").size() == 1 and _of(nm, "Cauldron").size() == 1
			and _of(nm, "CatBed").size() == 1)


func _picture(nm: String) -> void:
	var screens: Array = _of(nm, "LightScreen")
	if screens.is_empty():
		screens = _of(nm, "Screen")
	var screen: LightScreen = screens[0] as LightScreen if not screens.is_empty() else null
	if screen == null:
		ok("«%s»: экраны на месте" % nm, false)
		return
	var was: bool = screen.has_dot(0)
	screen.set_dot(0, not was)
	var fixed0: int = _post.fixed
	await wait(3.0)
	ok("«%s»: экранов %d; нарисовал на экране — сосед рисунок не стирает" % [nm, screens.size()],
			screen.has_dot(0) == not was and _faults().is_empty() and _post.fixed == fixed0)


# ------------------------------------------------------------------ МЯЧ И САЛЮТ

func _balls() -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			out.append(b)
	return out


func _clear_balls() -> void:
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		b.queue_free()


## Сосед выкатил мяч на площадку nm (null — нет): один раз в смену.
func _served(nm: String) -> ToyBall:
	# Мячи прошлых смен убираем; герой — на площадке.
	_clear_balls()
	Game.time_of_day = NOON
	Game.day_number += 1
	stand_at_cell(Vector2i(_rect(nm).get_center().x + 2, _rect(nm).end.y - 2))
	# Сосед мог быть в пути (носит уголь к огонькам) — мяч выкатит, как вернётся.
	await _hurry(func() -> bool: return not _balls().is_empty(), 60.0)
	var ball: ToyBall = _balls()[0] if _balls().size() == 1 else null
	var inside: bool = ball != null and _rect(nm).grow(1).has_point(World.world_to_cell(ball.global_position))
	ok("«%s»: герой на площадке — сосед выкатил мяч" % nm, inside, "мячей %d, занят %d/%d, выкатывал %s, в сундуке %s" % [
			_balls().size(), _post.state, _post.job, str(_post._ball_days), str(_post.own_stock())])
	return ball


func _hoop(nm: String) -> void:
	var ball: ToyBall = await _served(nm)
	var hoops: Array = _of(nm, "Hoop")
	var guns: Array = _of(nm, "Launcher")
	if ball == null or hoops.size() != 2 or guns.is_empty():
		ok("«%s»: два кольца и салютная пушка" % nm, false, "колец %d, пушек %d" % [hoops.size(), guns.size()])
		return
	ok("«%s»: мяч — баскетбольный" % nm, ball.basket)
	var shots0: int = (guns[0] as FireworkLauncher).shots
	var hoop: ToyHoop = hoops[0]
	# Свой мяч, а не перенесённый: перенос снизу вверх кольцо сочтёт броском из-под сетки.
	_clear_balls()
	var drop: ToyBall = ToyBall.create(hoop.ring_center() - Vector2(0.0, 20.0), Vector2.ZERO)
	drop.basket = true
	World.add_world_node(drop)
	var hit: bool = await wait_until(func() -> bool: return hoop.score >= 1, 3.0)
	var fired: bool = await wait_until(func() -> bool: return (guns[0] as FireworkLauncher).shots > shots0, 4.0)
	ok("«%s»: попал в кольцо — над площадкой салют" % nm, hit and fired, "счёт %d, салютов %d" % [hoop.score,
			(guns[0] as FireworkLauncher).shots - shots0])
	_clear_balls()
	await wait(4.0)
	ok("«%s»: мяч унесли — второй раз за смену сосед мяч не выкатывает" % nm, _balls().is_empty())


func _goal(nm: String) -> void:
	var ball: ToyBall = await _served(nm)
	var goals: Array = _of(nm, "Goal")
	var guns: Array = _of(nm, "Launcher")
	if ball == null or goals.size() != 2 or guns.is_empty():
		ok("«%s»: двое ворот и салютная пушка" % nm, false, "ворот %d, пушек %d" % [goals.size(), guns.size()])
		return
	var goal: ToyGoal = goals[0]
	var shots0: int = (guns[0] as FireworkLauncher).shots
	ball.global_position = goal.global_position + Vector2(float(goal.open_side()) * 40.0, -10.0)
	ball.vel = Vector2(-float(goal.open_side()) * 200.0, 0.0)
	var hit: bool = await wait_until(func() -> bool: return goal.score >= 1, 3.0)
	var fired: bool = await wait_until(func() -> bool: return (guns[0] as FireworkLauncher).shots > shots0, 4.0)
	ok("«%s»: забил гол — над полем салют" % nm, hit and fired and not ball.basket, "счёт %d, салютов %d" % [goal.score,
			(guns[0] as FireworkLauncher).shots - shots0])
	_clear_balls()


# ------------------------------------------------------------------ ПАМЯТЬ И ЗЕМЛЯ

func _memory() -> void:
	var left0: Dictionary = _post._kit_left.duplicate()
	_post._kit_left = {IDs.I.COAL: 5}
	var d: Dictionary = _post.save_state()
	var days: Dictionary = _post._ball_days.duplicate()
	_post._kit_left = {}
	_post._ball_days = {}
	_post.load_state(d)
	ok("сохранение помнит остаток запаса и где мяч уже выкатывали", int(_post._kit_left.get(IDs.I.COAL, 0)) == 5
			and _post._ball_days == days and days.size() == 2, "%s, %s" % [str(_post._kit_left), str(_post._ball_days)])
	_post._kit_left = left0


## Плато Космосклона записано в файле мира высотой 46: постройки стоят на нём при любом рельефе
## генератора, а в мире с другим сидом — на его собственной земле.
func _ground() -> void:
	var low: Array = []
	for rec in World.pack_structures:
		low.append((rec["rect"] as Rect2i).end.y)
	ok("Космосклон: все постройки стоят на высоте 46 — на земле записанного мира", low.count(46) == low.size(), str(low))
	var far: Dictionary = WorldPack.data["structures"][0]
	var was: int = int(far["ground"])
	far["ground"] = 150
	_make(int(WORLDS["kosmosklon.json"]))
	var end: int = (World.pack_structures[0]["rect"] as Rect2i).end.y
	ok("высота не из этого мира — постройка встаёт на землю генератора", bool(World.pack_structures[0]["ok"]) and end < 100, "низ %d" % end)
	far["ground"] = was
