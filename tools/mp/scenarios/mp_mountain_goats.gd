extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_mountain_goats: Горы по сети (#1297) — кристаллы на вершинах и козы-котики у клиента.
##
## Хост поднимает мир Гор и только потом пускает клиента. Мир клиент строит сам по сиду и краю из
## приветствия: вершины с друзами кристаллов у него те же, что у хоста, и козы-котики рождаются на
## тех же уступах (живность у каждого своя, по сети не ездит, но место рождения — от вершин и сида).
## Копку считает хост: клиент копает кристалл друзы — у хоста клетка воздух и кристалл у героя
## клиента, у клиента — то же.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "dug", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _goat_spots() -> Array:
	var out: Array = []
	if World.mountain_goats != null:
		for g in World.mountain_goats.goats:
			out.append([int(g["home"]), int(Vector2(g["pos"]).x), int(Vector2(g["pos"]).y)])
	return out


func _peaks() -> Array:
	var out: Array = []
	for p in World.peak_cells:
		out.append([p.x, p.y])
	return out


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.MOUNTAINS, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	var goats0: Array = _goat_spots()
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null or World.peak_cells.is_empty():
		ok("прокси клиента есть, вершины с друзами есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	# Клиент — у шпиля первой вершины: шпиль кристалла рядом, на уровне лап.
	var peak: Vector2i = World.peak_cells[0]
	var spire: Vector2i = Vector2i(peak.x, peak.y - 1)
	var stand_x: int = peak.x - 1
	var stand: Vector2 = Vector2(float(stand_x * World.TILE) + 8.0, float(peak.y * World.TILE) - 12.0)
	ok("клиент на вершине", await teleport_proxy(p0, stand, 6.0))
	await wait(0.4)
	share_put("plan", {"peaks": _peaks(), "goats": goats0, "cell": [spire.x, spire.y]})
	await barrier("plan")
	await barrier("dug", -1, 40.0)
	ok("хост: клиент выкопал кристалл друзы — клетка воздух, кристалл у героя клиента",
			World.get_tile_v(spire) != IDs.T.CRYSTAL_ORE and p0.inv.count_of(IDs.I.CRYSTAL) >= 1,
			"клетка %s, кристаллов %d" % [DB.tile_name(World.get_tile_v(spire)), p0.inv.count_of(IDs.I.CRYSTAL)])
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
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

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — Горы" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.MOUNTAINS, World.biome)
	var goats0: Array = _goat_spots()
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("cell"):
		ok("c%d: план получен" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	ok("c%d: вершины с друзами — те же, что у хоста, козы рождаются на тех же уступах" % i,
			_peaks() == plan["peaks"] and goats0 == plan["goats"] and not goats0.is_empty(),
			"%s / %s" % [str(_peaks()), str(plan["peaks"])])
	var cell: Vector2i = Vector2i(int(plan["cell"][0]), int(plan["cell"][1]))
	var seen: bool = await wait_until(func() -> bool: return World.get_tile_v(cell) == IDs.T.CRYSTAL_ORE, WAIT)
	for k in range(player.inv.hotbar_size - 1, -1, -1):
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(cell))
	press_mouse(MOUSE_BUTTON_LEFT)
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(cell) != IDs.T.CRYSTAL_ORE, 12.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.CRYSTAL) >= 1, WAIT)
	ok("c%d: шпиль друзы — выкопал, кристалл в рюкзаке" % i, seen and broke and got,
			"виден %s, сломан %s, кристаллов %d" % [str(seen), str(broke), player.inv.count_of(IDs.I.CRYSTAL)])
	await barrier("dug")
	clear_input()
	await barrier("done")
	finish()
