extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_forest: Ёлочный лес по сети (#1245, docs/forest.md).
##
## Хост поднимает мир Ёлочного леса и только потом пускает клиента. Мир клиент строит сам по
## сиду и краю из приветствия: список растений у него тот же, что у хоста, — с частоколом елей
## и боровиками; ели у него без снега (вид по краю), в воздухе хвоя. Грибы считает хост: E
## клиента у боровиков — у хоста грибы в рюкзаке героя клиента, грибное место пустое и у клиента
## (Msg.FLORA), строка о грибах — у клиента. Белку тоже угощает хост: шишка в лапе героя клиента —
## подсказка «угостить белку» у клиента, E — у хоста шишка ушла, гриб из запасов белки пришёл.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "picked", "sq_plan", "fed", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Отпечаток списка растений: вид и клетка каждого по порядку.
func _plants_print() -> int:
	var rows: PackedStringArray = PackedStringArray()
	for p in World.plants:
		var c: Vector2i = World.world_to_cell(p.global_position)
		rows.append("%s:%d:%d" % [String(p.kind), c.x, c.y])
	return hash(";".join(rows))


func _count(kind: String) -> int:
	var n: int = 0
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == kind:
			n += 1
	return n


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.FOREST, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Plant = null
	var mid: float = float(World.W / 2 * World.TILE)
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == "boletus" and Game.flora_at(p.index) > 0:
			if spot == null or absf(p.global_position.x - mid) < absf(spot.global_position.x - mid):
				spot = p
	if p0 == null or spot == null:
		ok("прокси клиента и боровики с грибами есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	var stand: Vector2 = surface_stand(World.world_to_cell(spot.global_position).x - 1)
	ok("клиент у боровиков", await teleport_proxy(p0, stand, 6.0), str(p0.global_position.distance_to(stand)))
	share_put("plan", {"i": spot.index, "n": World.plants.size(), "print": _plants_print(),
			"firs": _count("spruce"), "shrooms": _count("boletus")})
	await barrier("plan")
	await barrier("picked", -1, 40.0)
	var max_n: int = int(Plant.info("boletus")["max"])
	ok("хост: E клиента собрал грибы — они в рюкзаке героя клиента, место пустое", Game.flora_at(spot.index) == 0
			and p0.inv.count_of(IDs.I.MUSHROOM) == max_n, "грибов у клиента %d" % p0.inv.count_of(IDs.I.MUSHROOM))
	# Белка: ближайшая к грибному месту ель с белкой, у героя клиента — шишка.
	var home: Plant = null
	for p in World.plants:
		if is_instance_valid(p) and bool(p.has_squirrel()):
			if home == null or absf(p.global_position.x - spot.global_position.x) < absf(home.global_position.x - spot.global_position.x):
				home = p
	if home == null:
		ok("ель с белкой есть", false)
		await _skip(["sq_plan", "fed", "done"])
		await _home(seed0)
		return
	Game.squirrel_fed.clear()
	# С той стороны ели, откуда до неё ближе. На сиде 2718 слева земля на клетку ниже, и у клиента
	# E по ели не доставал: подсказка «посадить семечко» вместо «угостить белку». На сиде 2026 склон с обеих
	# сторон — тогда вплотную к стволу, как подошёл бы ребёнок.
	var fir_x: int = World.world_to_cell(home.global_position).x
	var sq_stand: Vector2 = surface_stand(fir_x - 2)
	for dx: int in [2, -1, 1]:
		var other: Vector2 = surface_stand(fir_x + dx)
		if sq_stand.distance_to(home.reach_point()) > Plant.REACH - 6.0 \
				and other.distance_to(home.reach_point()) < sq_stand.distance_to(home.reach_point()):
			sq_stand = other
	ok("клиент у ели с белкой", await teleport_proxy(p0, sq_stand, 6.0))
	p0.inv.add(IDs.I.SEED_SPRUCE, 1)
	share_put("squirrel", {"i": home.index})
	await barrier("sq_plan")
	await barrier("fed", -1, 40.0)
	ok("хост: клиент угостил белку — шишка ушла, гриб из запасов белки у героя клиента",
			p0.inv.count_of(IDs.I.SEED_SPRUCE) == 0 and p0.inv.count_of(IDs.I.MUSHROOM) == max_n + Balance.SQUIRREL_GIFT
			and Game.squirrel_fed.has(home.index), "шишек %d, грибов %d" % [p0.inv.count_of(IDs.I.SEED_SPRUCE),
			p0.inv.count_of(IDs.I.MUSHROOM)])
	await barrier("done", -1, 40.0)
	share_clear(["plan", "squirrel"])
	await wait_exit([0], 20.0)
	await _home(seed0)


## Вернуть хосту обычный мир: следующий сценарий в этом процессе ждёт Мурград.
func _home(seed0: int) -> void:
	Net.session["biome"] = Biomes.MEADOW
	Game.time_of_day = 0.3
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


func _select_empty() -> void:
	for k in range(player.inv.hotbar_size - 1, -1, -1):
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — Ёлочный лес" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.FOREST, World.biome)
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("i"):
		ok("c%d: план получен" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var idx: int = int(plan["i"])
	ok("c%d: растения те же, что у хоста, — ели и боровики" % i, World.plants.size() == int(plan["n"])
			and _plants_print() == int(plan["print"]) and _count("spruce") == int(plan["firs"])
			and _count("boletus") == int(plan["shrooms"]) and int(plan["firs"]) >= 40,
			"растений %d / %d, елей %d" % [World.plants.size(), int(plan["n"]), _count("spruce")])
	var fir: Plant = null
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == "spruce":
			fir = p
			break
	ok("c%d: ели у клиента — без снега, в воздухе хвоя" % i, fir != null
			and PixelFlora.FIR_SHAPES.has(String(fir.variant())) and SnowFx.mode_of(World.biome) == "needles")
	var spot: Plant = World.plants[idx] if idx >= 0 and idx < World.plants.size() else null
	if spot == null or String(spot.kind) != "boletus":
		ok("c%d: боровики из плана есть" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var there: bool = await wait_until(func() -> bool:
		return player.global_position.distance_to(spot.global_position) < 40.0, WAIT)
	_select_empty()
	aim(spot.reach_point())
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == "[E] — собрать грибы", 4.0)
	ok("c%d: у боровиков подсказка — собрать грибы" % i, there and hinted, "«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	await _press_e()
	var max_n: int = int(Plant.info("boletus")["max"])
	var got: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.MUSHROOM) == max_n and Game.flora_at(idx) == 0, WAIT)
	ok("c%d: грибы в рюкзаке, грибное место пустое и у клиента, строка — у него" % i, got
			and note_has("просят в деревне"), "грибов %d, на месте %d" % [player.inv.count_of(IDs.I.MUSHROOM),
			Game.flora_at(idx)])
	await barrier("picked")
	await barrier("sq_plan")
	var sq = share_get("squirrel")
	var home: Plant = null
	if sq is Dictionary and int(sq.get("i", -1)) >= 0 and int(sq["i"]) < World.plants.size():
		home = World.plants[int(sq["i"])]
	var cone: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.SEED_SPRUCE) == 1, WAIT)
	var near_fir: bool = home != null and await wait_until(func() -> bool:
		return player.global_position.distance_to(home.global_position) < 48.0, WAIT)
	for k in player.inv.hotbar_size:
		if not player.inv.slots[k].is_empty() and int(player.inv.slots[k].id) == IDs.I.SEED_SPRUCE:
			player.inv.selected = k
	if home != null:
		aim(home.reach_point())
	var sq_hint: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == "[E] — угостить белку шишкой", 4.0)
	ok("c%d: у ели белка, у клиента её видно; шишка в лапе — подсказка «угостить белку»" % i, home != null
			and bool(home.has_squirrel()) and cone and near_fir and sq_hint, "«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	await _press_e()
	var fed: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.MUSHROOM) == max_n + Balance.SQUIRREL_GIFT and player.inv.count_of(IDs.I.SEED_SPRUCE) == 0, WAIT)
	ok("c%d: белка взяла шишку — гриб у клиента, строка о белке у него" % i, fed and note_has("Белка взяла шишку"),
			"грибов %d" % player.inv.count_of(IDs.I.MUSHROOM))
	await barrier("fed")
	clear_input()
	await barrier("done")
	finish()
