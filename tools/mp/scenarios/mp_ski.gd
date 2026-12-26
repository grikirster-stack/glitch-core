extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_ski: горнолыжный курорт по сети (docs/ski.md).
##
## Хост строит в небе снежную гору: плато, спуск из горок ◣ и выкат. Кладёт клиенту
## санки и шейпер (INV) и ставит его на плато. Клиент толкается и едет вниз сам — его
## герой считает горки у себя (World.move_hero по тайлам из сети), хост сверяет позиции
## по поверхности горок и не отбрасывает их. Потом клиент шейпером (ПКМ — у прокси на
## хосте) лепит горку из снежного блока: тайл меняет хост, клиенту приходит дельта.

const N: int = 8


func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		finish()
		return
	Game.time_of_day = 0.3
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 30, 20, World.W - 60)
	var top: int = World.H
	for x in range(x0 - 2, x0 + 40):
		for y in World.H:
			if World.is_solid_cell(Vector2i(x, y)):
				top = mini(top, y)
				break
	var r: int = maxi(4, top - 22)
	for y in range(r - 4, r + N + 2):
		for x in range(x0 - 2, x0 + 36):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(x0, x0 + 5):
		World.set_tile(x, r, IDs.T.SNOW)
	for i in N:
		World.set_tile(x0 + 5 + i, r + i, IDs.T.SNOW_RAMP_L)
	for x in range(x0 + 5 + N, x0 + 34):
		World.set_tile(x, r + N, IDs.T.SNOW)
	p0.inv.add(IDs.I.SLED, 1)
	p0.inv.add(IDs.I.SHAPER, 1)
	await wait(0.4)
	ok("клиент на плато", await teleport_proxy(p0, Vector2(float((x0 + 2) * World.TILE) + 8.0,
			float(r * World.TILE) - Player.SIZE.y * 0.5 - 1.0)))
	share_put("ski", [x0, r])
	var rej0: int = int(np()._st[p0.peer_id]["rej"])
	await barrier("built")
	await barrier("slid", -1, 15.0)
	ok("хост: прокси клиента съехал с горки", p0.global_position.x > float((x0 + 5 + N) * World.TILE),
			"x %.0f, низ горки %d" % [p0.global_position.x, (x0 + 5 + N) * World.TILE])
	ok("хост: позиции на горках не отбрасываются (≤ 1)", int(np()._st[p0.peer_id]["rej"]) - rej0 <= 1,
			"отброшено %d" % (int(np()._st[p0.peer_id]["rej"]) - rej0))
	await barrier("shape", -1, 10.0)
	var c: Vector2i = Vector2i(int(share_get("shape_x")), r + N)
	ok("хост: шейпер клиента слепил горку", World.get_tile_v(c) == IDs.T.SNOW_RAMP_R,
			"клетка %s: %d" % [str(c), World.get_tile_v(c)])
	await barrier("done")
	share_clear(["ski", "shape_x"])
	finish()


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("built")
	var s = share_get("ski")
	if not (s is Array):
		ok("c0: план горы пришёл", false)
		await barrier("slid", -1, 15.0)
		await barrier("shape", -1, 10.0)
		await barrier("done")
		finish()
		return
	var x0: int = int(s[0])
	var r: int = int(s[1])
	ok("c0: санки и шейпер пришли (INV)", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.SLED) == 1 and player.inv.count_of(IDs.I.SHAPER) == 1, 6.0))
	ok("c0: гора пришла (тайлы горок)", await wait_until(func() -> bool:
		return World.get_tile(x0 + 5, r) == IDs.T.SNOW_RAMP_L and World.get_tile(x0 + 5 + N, r + N) == IDs.T.SNOW, 5.0))
	_select(IDs.I.SLED)
	await wait_until(func() -> bool: return player.on_ground and player.on_snow(), 3.0)
	# Толкаемся, пока санки не перевалят край: на медленном раннере за 0,8 с они вставали на самом ребре.
	hold(KEY_D)
	await wait_until(func() -> bool: return player.global_position.x > float((x0 + 6) * World.TILE), 4.0)
	release(KEY_D)
	var st: Dictionary = {"max": 0.0}
	var down: bool = await wait_until(func() -> bool: return _track(st) and player.global_position.x > float((x0 + 7 + N) * World.TILE), 8.0)
	ok("c0: санки сами разогнались с горки (быстрее бега)", down and float(st["max"]) > Player.SPRINT_SPEED,
			"скорость %.0f, x %.0f" % [float(st["max"]), player.global_position.x])
	hold(KEY_S)
	await wait_until(func() -> bool: return absf(player.vel.x) < 5.0, 3.0)
	release(KEY_S)
	await wait(0.4)
	await barrier("slid", -1, 15.0)
	_select(IDs.I.SHAPER)
	var c: Vector2i = World.world_to_cell(player.global_position) + Vector2i(3, 0)
	c.y = r + N
	share_put("shape_x", c.x)
	aim(World.cell_to_world(c))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c0: горка из шейпера пришла и клиенту (дельта тайла)", await wait_until(func() -> bool:
		return World.get_tile_v(c) == IDs.T.SNOW_RAMP_R, 4.0), "клетка %d" % World.get_tile_v(c))
	clear_input()
	await barrier("shape", -1, 10.0)
	await barrier("done")
	finish()


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].id == id:
			player.inv.selected = k
			return


func _track(d: Dictionary) -> bool:
	d["max"] = maxf(float(d["max"]), absf(player.vel.x))
	return true
