extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_mushroom_garden: грибной сад по сети (#1300).
##
## Хост поднимает мир Грибного леса и только потом пускает клиента. Клиент приносит садовнице споры
## и держит E у её дома: задание считает хост — он сажает у её дома ростки гигантских грибов, и
## новый список растений (Msg.FLORA) уходит клиенту: у клиента те же ростки там же.

const WAIT: float = 10.0
const BARS: Array[String] = ["ready", "talked", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Ростки гигантских грибов в мире: [x, y] клетки, только живые и молодые.
func _sprouts() -> Array:
	var out: Array = []
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).kind == "mushroom" and (p as Plant).alive and float((p as Plant).born) >= 0.0:
			var c: Vector2i = World.world_to_cell((p as Plant).global_position)
			out.append([c.x, c.y])
	out.sort()
	return out


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.MUSHROOM, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	Game.fish_in_scenario = false
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null or World.village_npcs.size() <= Village.GARDENER:
		ok("прокси клиента есть, садовница есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	p0.invuln = 1.0e9
	Game.village = Village.fresh_state()
	Net.send(NetCodec.Msg.VILLAGE, var_to_bytes(Game.village))
	var gardener: VillageCat = World.village_npcs[Village.GARDENER]
	gardener.set_process(false)
	gardener.global_position = gardener.home
	var q: Dictionary = Village.quest(Village.GARDENER, 0)
	p0.inv.add(int(q["item"]), int(q["need"]))
	var stand: Vector2 = surface_stand(World.world_to_cell(gardener.home).x + 1)
	ok("клиент у садовницы, в рюкзаке споры", await teleport_proxy(p0, stand, 6.0) and int(q["item"]) == IDs.I.SPORE)
	var sprouts0: int = _sprouts().size()
	await barrier("ready")
	var done: bool = await wait_until(func() -> bool: return int(Game.village[Village.GARDENER][0]) == 1, WAIT)
	ok("хост: споры сданы — у дома садовницы ростки гигантских грибов", done and _sprouts().size() >= sprouts0 + 2,
			"ростков %d → %d" % [sprouts0, _sprouts().size()])
	share_put("sprouts", _sprouts())
	await barrier("talked", -1, 40.0)
	await barrier("done", -1, 40.0)
	share_clear(["sprouts"])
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
	ok("c%d: мир хоста получен — Грибной лес" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.MUSHROOM, World.biome)
	await barrier("in")
	if World.village_npcs.size() > Village.GARDENER:
		var gardener: VillageCat = World.village_npcs[Village.GARDENER]
		gardener.set_process(false)
		gardener.global_position = gardener.home
	await barrier("ready")
	ok("c%d: подсказка — поговорить с садовницей" % i, await wait_until(func() -> bool:
		return UI.hud.hint_text == HUD.HINT_TALK % Village.npc_name(Village.GARDENER), 4.0), UI.hud.hint_text)
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	var told: bool = await wait_until(func() -> bool: return note_has("грибной сад"), WAIT)
	await barrier("talked")
	var host_sprouts = share_get("sprouts")
	var same: bool = await wait_until(func() -> bool: return host_sprouts is Array and _sprouts() == host_sprouts, WAIT)
	ok("c%d: садовница говорит про грибной сад, ростки у клиента те же, что у хоста" % i, told and same,
			"%s / %s" % [str(_sprouts()), str(host_sprouts)])
	await barrier("done")
	finish()
