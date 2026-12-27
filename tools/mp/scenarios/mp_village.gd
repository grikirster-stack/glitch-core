extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_village: задания Мурграда по сети (docs/cats.md) — общие для команды.
##
## Жители есть у клиентов (мир по сиду). Клиент 0 подходит к Рыжику и держит E:
## хост принимает руду из рюкзака его прокси (INV вернётся владельцу), выдаёт
## награду и шлёт реплику лично ему; новое состояние деревни (Msg.VILLAGE) — всем:
## у клиента 1 задание Рыжика тоже сдвинулось. Жителя выбирает клиент и шлёт InvOp.TALK:
## у хоста Рыжик нарочно стоит в стороне — котики гуляют у каждого свои.

const SMITH: int = 1


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null or World.village_npcs.size() <= SMITH:
		finish()
		return
	Game.village = Village.fresh_state()
	Net.send(NetCodec.Msg.VILLAGE, var_to_bytes(Game.village))
	var smith: VillageCat = World.village_npcs[SMITH]
	smith.set_process(false)
	# Котики гуляют у каждого свои: у хоста Рыжик отошёл от дома дальше, чем дотягивается E
	# (у клиента он дома). Разговор всё равно идёт — жителя выбирает клиент (InvOp.TALK).
	smith.global_position = smith.home + Vector2(-64.0, 0.0)
	var q: Dictionary = Village.quest(SMITH, 0)
	p0.inv.add(int(q["item"]), int(q["need"]))
	# Рядом с домом Рыжика, а не на траве под ним: Мурград бывает и в небе (сид 5150).
	var stand: Vector2 = smith.home + Vector2(World.TILE, 0.0)
	ok("клиент 0 у Рыжика", await teleport_proxy(p0, stand, 6.0),
			"%.0f px" % p0.global_position.distance_to(stand))
	await barrier("ready")
	ok("хост: задание Рыжика сдано клиентом 0", await wait_until(func() -> bool:
		return int(Game.village[SMITH][0]) == 1, 6.0), str(Game.village[SMITH]))
	var r: Dictionary = Village.reward(SMITH, 0)
	ok("хост: руда списана у прокси, награда у него", p0.inv.count_of(int(q["item"])) == 0
			and p0.inv.count_of(int(r["item"])) >= int(r["count"]))
	await barrier("talked")
	await barrier("done")
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	# Рыжик у клиента тоже стоит дома: гуляя, он уходил от героя — подсказка «поговорить»
	# пропадала (флак CI).
	if World.village_npcs.size() > SMITH:
		var smith: VillageCat = World.village_npcs[SMITH]
		smith.set_process(false)
		smith.global_position = smith.home
	ok("c%d: жители Мурграда есть и у клиента" % i, World.village_npcs.size() == Village.count(),
			"%d" % World.village_npcs.size())
	await barrier("ready")
	var r: Dictionary = Village.reward(SMITH, 0)
	if i == 0:
		ok("c0: подсказка — поговорить", await wait_until(func() -> bool:
			return UI.hud.hint_text == HUD.HINT_TALK % Village.npc_name(SMITH), 4.0), UI.hud.hint_text)
		hold(KEY_E)
		await wait(0.3)
		release(KEY_E)
		ok("c0: награда Рыжика в рюкзаке (INV)", await wait_until(func() -> bool:
			return player.inv.count_of(int(r["item"])) >= int(r["count"]), 5.0))
		ok("c0: реплика Рыжика пришла лично", await wait_until(func() -> bool:
			for n in UI.hud.notes:
				if String(n.get("text", "")).begins_with(Village.npc_name(SMITH)):
					return true
			return false, 3.0))
		var smith_c: VillageCat = World.village_npcs[SMITH]
		ok("c0: реплика облачком над Рыжиком и у клиента", smith_c.say_t > 0.0 and smith_c.say_text != "",
				smith_c.say_text)
	ok("c%d: задание Рыжика сдвинулось и у клиента (Msg.VILLAGE)" % i, await wait_until(func() -> bool:
		return int(Game.village[SMITH][0]) == 1, 5.0), str(Game.village))
	await barrier("talked")
	await barrier("done")
	finish()
