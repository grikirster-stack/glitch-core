extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_volcano: вулкан Адского края по сети (Volcano, docs/rocket.md).
##
## По сети о вулкане ничего не шлётся: гору клиент строит сам по сиду и краю, расписание берёт из
## часов суток, камни — от номера извержения. Сверяем: гора там же, плановое извержение у обоих
## одно и то же, добыча и подъём к кратеру считаются хостом, динамит в кратере будит вулкан у обоих.

const WAIT: float = 12.0
const BARS: Array[String] = ["plan", "climbed", "erupt", "same", "cool", "blast", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Отпечаток извержения: номер, куда и когда падают камни.
func _print_of(v: Volcano) -> int:
	var rows: PackedStringArray = PackedStringArray([str(v.key)])
	for rock: Dictionary in v._rocks:
		rows.append("%d:%.3f:%s" % [int(rock["x"]), float(rock["t"]), str(rock["loot"])])
	return hash(";".join(rows))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.HELL, seed0)
	Net.session["biome"] = World.biome
	Game.day_number = 4
	# Начало дня: до гула горы — две минуты, проверки до него успеют на любой машине.
	Game.time_of_day = Game.play_phase(5.0)
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 100.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var v: Volcano = World.volcano
	if p0 == null or v == null:
		ok("герой клиента и вулкан есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	Volcano.in_scenario = true
	p0.invuln = 1.0e9
	player.invuln = 1.0e9
	Game.volcano_seen = []
	share_put("plan", {"cx": v.cx, "peak": v.peak})
	await barrier("plan")
	ok("клиент у кратера", await teleport_proxy(p0, v.rim_at(), 8.0))
	var seen: bool = await wait_until(func() -> bool: return not Game.volcano_seen.is_empty(), WAIT)
	ok("хост: подъём героя клиента засчитан", seen, str(Game.volcano_seen))
	await barrier("climbed", -1, 30.0)
	var foot: int = v.cx + (1 if v.cx < World.W / 2 else -1) * (Volcano.HALF + 12)
	await teleport_proxy(p0, surface_stand(foot), 8.0)
	Game.time_of_day = Game.play_phase(Balance.VOLCANO_AT - 6.0)
	ok("хост: извержение по часам", await wait_until(func() -> bool: return v.phase == Volcano.Phase.ERUPT, 60.0))
	share_put("erupt", {"print": _print_of(v)})
	await barrier("erupt", -1, 90.0)
	await barrier("same", -1, 30.0)
	ok("хост: гора затихла, добыча упала", await wait_until(func() -> bool: return v.phase == Volcano.Phase.COOL, 90.0)
			and v.loot_dropped == Balance.VOLCANO_LOOT.size(), "добычи %d" % v.loot_dropped)
	await barrier("cool", -1, 90.0)
	v._end()
	v._rest = 0.0
	await wait(0.5)
	Blast.detonate(Vector2i(v.cx + 4, v.peak + 1), Balance.DYNAMITE_RADIUS, false)
	await wait(0.3)
	ok("хост: динамит в кратере будит вулкан", v.by_blast and v.phase == Volcano.Phase.WARN)
	share_put("blast", {"print": _print_of(v)})
	await barrier("blast")
	await barrier("done", -1, 40.0)
	share_clear(["plan", "erupt", "blast"])
	await wait_exit([0], 20.0)
	await _home(seed0)


## Вернуть хосту обычный мир: следующий сценарий в этом процессе ждёт Мурград.
func _home(seed0: int) -> void:
	Volcano.in_scenario = false
	Net.session["biome"] = Biomes.MEADOW
	Game.day_number = 1
	Game.time_of_day = 0.3
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — Адский край" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.HELL, World.biome)
	Volcano.in_scenario = true
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	var v: Volcano = World.volcano
	if not (plan is Dictionary) or v == null:
		ok("c%d: вулкан есть" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	ok("c%d: гора там же, где у хоста" % i, v.alive and v.cx == int(plan["cx"]) and v.peak == int(plan["peak"]))
	ok("c%d: у кратера карточка больше не зовёт" % i, await wait_until(func() -> bool: return v.visited, WAIT)
			and Volcano.card().is_empty())
	await barrier("climbed")
	var began: bool = await wait_until(func() -> bool: return v.phase == Volcano.Phase.ERUPT, 90.0)
	await barrier("erupt")
	var said = share_get("erupt")
	ok("c%d: то же извержение, те же камни" % i, began and said is Dictionary and _print_of(v) == int(said["print"]))
	await barrier("same")
	ok("c%d: гора затихла и у клиента, камни упали" % i, await wait_until(func() -> bool: return v.phase == Volcano.Phase.COOL, 90.0)
			and v.landed == Balance.VOLCANO_ROCKS, "камней %d" % v.landed)
	# Клиент добычу не роняет — она приходит от хоста.
	ok("c%d: сам клиент клетки и добычу не создаёт" % i, v.loot_dropped == 0)
	v._end()
	v._rest = 0.0
	await barrier("cool")
	var woke: bool = await wait_until(func() -> bool: return v.by_blast and v.key != 0, WAIT)
	await barrier("blast")
	var boom = share_get("blast")
	ok("c%d: динамит разбудил вулкан и у клиента — тот же" % i, woke and boom is Dictionary and _print_of(v) == int(boom["print"]))
	clear_input()
	Volcano.in_scenario = false
	await barrier("done")
	finish()
