extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_keeper: хранитель мира по сети (docs/adr/0009-living-universe.md, этап К1). Хост
## применяет worlds/keeper_glade.json — мир с уставом — и пускает клиента. Хранителя ведёт
## хост; клиенту его пост приходит постройкой, а котик — хвостом её состояния.
##  * у клиента пост хранителя и его сундук стоят там же, где у хоста;
##  * хост выбивает бревно беседки — у клиента клетка пустая, хранитель идёт к ней той же
##    дорогой, с бревном в лапах и с той же фразой; бревно встаёт — у клиента тоже;
##  * хранитель вернулся — у клиента он у поста и говорит, что порядок;
##  * клиент жмёт E у поста — ему (и только ему) хост отвечает, чем занят хранитель.
## В конце хост возвращает обычный мир.

const FILE: String = "res://worlds/keeper_glade.json"
const KEYS: Array = ["hole"]
const WAIT: float = 25.0


func _init() -> void:
	auto_launch = false


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	share_clear(KEYS)
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("хост: файл мира с уставом применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	var seed0: int = World.world_seed
	_make(seed0)
	Net.session["biome"] = World.biome
	Net.session["pack"] = WorldPack.wire()
	var post: KeeperPost = World.keeper_post()
	ok("хост: пост хранителя стоит", post != null and post.chest() != null)
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 40.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 15.0))
	await barrier("in", 1, 40.0)
	if post != null:
		await _host_fix(post)
	await barrier("done", 1, 40.0)
	await wait_exit([0], 20.0)
	share_clear(KEYS)
	Net.session["pack"] = ""
	WorldPack.clear()
	_make(seed0)
	ok("хост: обычный мир вернулся, хранителя нет", not WorldPack.active() and World.keeper_post() == null)
	finish()


func _make(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(s)


func _host_fix(post: KeeperPost) -> void:
	var hut: Rect2i = World.pack_structures[0]["rect"]
	var c: Vector2i = hut.position + Vector2i(0, 3)
	share_put("hole", {"cell": c, "post": post.cell})
	await barrier("ready", 1, 20.0)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	ok("хост: хранитель пошёл чинить", await wait_until(func() -> bool: return post.state == KeeperPost.St.GO, 8.0))
	ok("хост: бревно на месте", await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.LOG, WAIT))
	ok("хост: хранитель вернулся к посту", await wait_until(func() -> bool:
		return post.state == KeeperPost.St.HOME, WAIT))
	await barrier("fixed", 1, 40.0)
	# Клиент у поста жмёт E: герой клиента — прокси, отвечает хост.
	var p0: Player = hero_of(0)
	ok("хост: герой клиента у поста", p0 != null
			and await teleport_proxy(p0, World.cell_to_world(post.cell) + Vector2(-12.0, -3.0)))
	await barrier("talk", 1, 20.0)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: снимок получен" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0))
	ok("c%d: устав пришёл с файлом мира в приветствии" % i, WorldPack.has_keeper()
			and String(WorldPack.keeper().get("name", "")) == "Попрыгун")
	await barrier("in")
	var plan = share_get("hole")
	var post: KeeperPost = World.keeper_post()
	if not (plan is Dictionary) or post == null:
		ok("c%d: пост хранителя и план сценария на месте" % i, false, "пост %s, план %s" % [str(post), str(plan)])
		await barrier("ready")
		await barrier("fixed")
		await barrier("talk")
		await barrier("done")
		finish()
		return
	var c: Vector2i = plan["cell"]
	ok("c%d: пост хранителя и его сундук — там же, где у хоста; котик у поста" % i, post.cell == Vector2i(plan["post"])
			and post.chest() != null and post.state == KeeperPost.St.HOME and post.keeper_name() == "Попрыгун",
			"пост %s" % str(post.cell))
	ok("c%d: у клиента хранителя никто не считает — только рисуют" % i, not Net.is_authority() and post._bp.is_empty())
	await barrier("ready")
	ok("c%d: бревно беседки выбито и у клиента" % i, await wait_until(func() -> bool:
		return World.get_tile_v(c) == IDs.T.AIR, 8.0))
	var walking: bool = await wait_until(func() -> bool:
		return post.state == KeeperPost.St.GO and post.trip_cells == c - post.cell, 10.0)
	ok("c%d: хранитель идёт к поломке — та же цель, бревно в лапах, та же фраза" % i, walking
			and post.carry_tile == IDs.T.LOG and KeeperRules.phrases(WorldPack.keeper(), "fix").has(post.say_text)
			and post.say_t > 0.0, "несёт тайл %d, «%s»" % [post.carry_tile, post.say_text])
	var away: bool = await wait_until(func() -> bool:
		return post.keeper_world_pos().distance_to(post.global_position) > 40.0, 8.0)
	ok("c%d: котик у клиента идёт по дороге, а не стоит у поста" % i, away and post.path_cells() > 0,
			"дорога %d клеток" % post.path_cells())
	ok("c%d: бревно встало на место и у клиента" % i, await wait_until(func() -> bool:
		return World.get_tile_v(c) == IDs.T.LOG, WAIT))
	var home: bool = await wait_until(func() -> bool:
		return post.state == KeeperPost.St.HOME and KeeperRules.phrases(WorldPack.keeper(), "done").has(post.say_text), WAIT)
	ok("c%d: хранитель у поста и говорит, что порядок" % i, home
			and post.keeper_world_pos().distance_to(post.global_position) < 24.0, "«%s»" % post.say_text)
	await barrier("fixed")
	# E у поста: отвечает хост — лично этому игроку.
	var near: bool = await wait_until(func() -> bool:
		return player.global_position.distance_to(post.global_position) < 40.0, 6.0)
	aim(post.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	var told: bool = await wait_until(func() -> bool: return note_has("Попрыгун"), 5.0)
	ok("c%d: E у поста — хранитель отвечает, чем занят" % i, near and told and tg.get("node") == post,
			"цель E: %s" % str(tg.get("kind", "")))
	await barrier("talk")
	await barrier("done")
	finish()
