extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_obsidian: обсидиан Адского края по сети (#1286).
##
## Хост поднимает мир Адского края и только потом пускает клиента. Мир клиент строит сам по сиду
## и краю из приветствия: корка обсидиана у лавы и застывшие потоки у него там же, где у хоста.
## Копку считает хост: хост ставит обсидиан у лап героя клиента, клиент его копает — у хоста
## клетка воздух и обсидиан в рюкзаке героя клиента, у клиента — то же.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "dug", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Отпечаток обсидиана: где лежит корка и потоки — во всём мире.
func _obsidian_print() -> int:
	var rows: PackedStringArray = PackedStringArray()
	for y in World.H:
		for x in World.W:
			if World.get_tile(x, y) == IDs.T.OBSIDIAN:
				rows.append("%d:%d" % [x, y])
	return hash(";".join(rows))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.HELL, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	var x0: int = World.W / 2 + 26
	var stand: Vector2 = surface_stand(x0)
	ok("клиент на месте", await teleport_proxy(p0, stand, 6.0))
	await wait(0.4)
	var feet: Vector2i = World.world_to_cell(p0.global_position)
	var cell: Vector2i = feet + Vector2i(1, 0)
	World.set_tile(cell.x, cell.y, IDs.T.OBSIDIAN)
	share_put("plan", {"print": _obsidian_print(), "cell": [cell.x, cell.y]})
	await barrier("plan")
	await barrier("dug", -1, 40.0)
	ok("хост: клиент выкопал обсидиан — клетка воздух, обсидиан у героя клиента",
			World.get_tile_v(cell) != IDs.T.OBSIDIAN and p0.inv.count_of(IDs.I.OBSIDIAN) >= 1,
			"клетка %s, обсидиана %d" % [DB.tile_name(World.get_tile_v(cell)), p0.inv.count_of(IDs.I.OBSIDIAN)])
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
	ok("c%d: мир хоста получен — Адский край" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.HELL, World.biome)
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("cell"):
		ok("c%d: план получен" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var cell: Vector2i = Vector2i(int(plan["cell"][0]), int(plan["cell"][1]))
	var seen: bool = await wait_until(func() -> bool: return World.get_tile_v(cell) == IDs.T.OBSIDIAN, WAIT)
	ok("c%d: обсидиан — там же, где у хоста" % i, _obsidian_print() == int(plan["print"]))
	for k in range(player.inv.hotbar_size - 1, -1, -1):
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(cell))
	press_mouse(MOUSE_BUTTON_LEFT)
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(cell) != IDs.T.OBSIDIAN, 14.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.OBSIDIAN) >= 1, WAIT)
	ok("c%d: обсидиан у лап — выкопал, он в рюкзаке" % i, seen and broke and got,
			"виден %s, сломан %s, обсидиана %d" % [str(seen), str(broke), player.inv.count_of(IDs.I.OBSIDIAN)])
	await barrier("dug")
	clear_input()
	await barrier("done")
	finish()
