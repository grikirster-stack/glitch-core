extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_dig_under (#421): второй игрок копает клетку прямо под собой.
##
## Хост ставит клиента на ровную землю (под ногами глина или лишайник, ниже — твёрдое).
## Клиент наводит курсор на клетку под лапами и держит ЛКМ 3,5 с — как в харнессе
## tools/llm_play.gd. Проверки: у хоста клетка стала воздухом, прокси клиента опустился
## на клетку; у клиента клетка тоже воздух (дельта мира) и свой герой стоит ниже.

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		finish()
		return
	Game.time_of_day = 0.3
	var sx: int = World.world_to_cell(World.spawn_point).x
	var spot: Vector2 = Vector2.INF
	var under: Vector2i = Vector2i(-1, -1)
	for k in 60:
		var x: int = sx + 30 + k * 2
		var s: Vector2 = surface_stand(x)
		var c: Vector2i = World.world_to_cell(s + Vector2(0.0, Player.SIZE.y * 0.5 + 2.0))
		var t: int = World.get_tile_v(c)
		# Постройки хранителя в наших мирах копать нельзя (World.is_protected).
		if (t == IDs.T.DIRT or t == IDs.T.GRASS) and World.is_solid_cell(c + Vector2i(0, 1)) and not World.is_protected(c) \
				and World.get_tile_v(c + Vector2i(-1, -1)) == IDs.T.AIR and World.get_tile_v(c + Vector2i(1, -1)) == IDs.T.AIR:
			spot = s
			under = c
			break
	ok("нашлась ровная земля с твёрдым под ней", under.x >= 0, str(under))
	if under.x < 0:
		share_put("dig", [])
		await barrier("plan")
		await barrier("dug", -1, 15.0)
		await barrier("done")
		finish()
		return
	player.global_position = surface_stand(sx - 30)
	ok("клиент на месте", await teleport_proxy(p0, spot))
	await wait(0.6)
	var y0: float = p0.global_position.y
	share_put("dig", [under.x, under.y])
	await barrier("plan")
	ok("хост: прокси копает клетку под собой", await wait_until(func() -> bool:
		return p0.mining_cell == under and p0.mining_progress > 0.0, 4.0),
			"копка %s (%.2f), клетка %s" % [str(p0.mining_cell), p0.mining_progress, str(under)])
	ok("хост: клетка под клиентом сломана", await wait_until(func() -> bool:
		return World.get_tile_v(under) == IDs.T.AIR, 6.0), DB.tile_name(World.get_tile_v(under)))
	ok("хост: прокси опустился на клетку", await wait_until(func() -> bool:
		return p0.global_position.y > y0 + 12.0 and p0.on_ground, 4.0),
			"y %.1f → %.1f" % [y0, p0.global_position.y])
	await barrier("dug", -1, 15.0)
	await barrier("done")
	share_clear(["dig"])
	finish()


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var s = share_get("dig")
	if not (s is Array) or s.size() < 2:
		ok("c0: план копки пришёл", false)
		await barrier("dug", -1, 15.0)
		await barrier("done")
		finish()
		return
	var under: Vector2i = Vector2i(int(s[0]), int(s[1]))
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	var y0: float = player.global_position.y
	aim(World.cell_to_world(under))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(3.5)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("c0: клетка под котом — воздух и у клиента", await wait_until(func() -> bool:
		return World.get_tile_v(under) == IDs.T.AIR, 3.0), DB.tile_name(World.get_tile_v(under)))
	ok("c0: свой кот опустился", await wait_until(func() -> bool:
		return player.global_position.y > y0 + 12.0, 3.0), "y %.1f → %.1f" % [y0, player.global_position.y])
	clear_input()
	await barrier("dug", -1, 15.0)
	await barrier("done")
	finish()
