extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_fireworks: фейерверки по сети.
##
## Хост кладёт клиенту 0 элитры и ракеты, клиенту 1 — только ракеты. Клиент 0 в небе
## раскрывает крылья и жмёт F (бит 16 маски ввода): рывок считает он сам — поднимается,
## ракету тратит прокси на хосте (INV у клиента тоже уменьшается), у клиента 1
## марионетка клиента 0 летит со следом (PF2_BOOST). Клиент 1 без элитр жмёт F — салют:
## хост тратит ракету и рассылает Fx.FIREWORK, ракета взлетает у всех.

const RISE_TILES: float = 8.0


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	if p0 == null or p1 == null:
		finish()
		return
	var sx: int = clampi(World.world_to_cell(World.spawn_point).x + 30, 20, World.W - 60)
	player.global_position = surface_stand(sx - 4)
	player.vel = Vector2.ZERO
	ok("клиент 0 переставлен", await teleport_proxy(p0, surface_stand(sx)))
	ok("клиент 1 переставлен", await teleport_proxy(p1, surface_stand(sx + 4)))
	p0.inv.add(IDs.I.ELYTRA, 1)
	p0.inv.add(IDs.I.FIREWORK, 3)
	p1.inv.add(IDs.I.FIREWORK, 2)
	var sky: Vector2 = _sky_point(sx)
	share_put("sky", [sky.x, sky.y])
	await barrier("kit")
	p0.global_position = sky
	p0.vel = Vector2.ZERO
	ok("клиент 0 поднят в небо (поправка принята)", await wait_until(func() -> bool:
		var st: Dictionary = np()._st.get(p0.peer_id, {})
		return not st.is_empty() and not bool(st["corr"]), 4.0))
	ok("хост: прокси клиента 0 планирует", await wait_until(func() -> bool: return p0.gliding, 6.0))
	var rej0: int = int(np()._st[p0.peer_id]["rej"])
	await barrier("gliding")
	ok("хост: прокси клиента 0 на фейерверке (след)", await wait_until(func() -> bool:
		return p0.boosting(), 4.0))
	ok("хост: ракету клиента 0 потратил прокси (3 → 2)", await wait_until(func() -> bool:
		return p0.inv.count_of(IDs.I.FIREWORK) == 2, 4.0), "%d" % p0.inv.count_of(IDs.I.FIREWORK))
	await barrier("boosted", -1, 12.0)
	ok("хост: позиции рывка не отбрасываются проверкой скорости (≤ 1)",
			int(np()._st[p0.peer_id]["rej"]) - rej0 <= 1,
			"отброшено %d" % (int(np()._st[p0.peer_id]["rej"]) - rej0))
	var launches: int = UI.fireworks.stat_launches
	await barrier("salute")
	ok("хост: салют клиента 1 — ракета потрачена (2 → 1)", await wait_until(func() -> bool:
		return p1.inv.count_of(IDs.I.FIREWORK) == 1, 4.0), "%d" % p1.inv.count_of(IDs.I.FIREWORK))
	ok("хост: ракета салюта взлетела и у хоста", UI.fireworks.stat_launches > launches)
	ok("хост: клиент 1 без элитр не взлетел", not p1.gliding)
	await barrier("saluted", -1, 10.0)
	await barrier("done")
	share_clear(["sky"])
	finish()


## Точка в небе над столбцом x: на 30 клеток выше первой твёрдой клетки рядом.
func _sky_point(x: int) -> Vector2:
	var top: int = World.H
	for cx in range(x - 2, x + 40):
		for y in World.H:
			if World.is_solid_cell(Vector2i(clampi(cx, 0, World.W - 1), y)):
				top = mini(top, y)
				break
	return Vector2(float(x * World.TILE) + 8.0, float(maxi(3, top - 30) * World.TILE))


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	ok("c%d: ракеты пришли в рюкзак (INV)" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FIREWORK) > 0, 6.0))
	await barrier("kit")
	if i == 0:
		var s = share_get("sky")
		var sky: Vector2 = Vector2(float(s[0]), float(s[1])) if s is Array else Vector2.ZERO
		ok("c0: хост поднял героя в небо", await wait_until(func() -> bool:
			return player.global_position.distance_to(sky) < 80.0, 6.0))
		hold(KEY_D)
		await wait(0.2)
		hold(KEY_SPACE)
		await wait(0.08)
		release(KEY_SPACE)
		ok("c0: крылья раскрыты", await wait_until(func() -> bool: return player.gliding, 1.0))
	await barrier("gliding")
	if i == 0:
		var y0: float = player.global_position.y
		var top: float = y0
		hold(KEY_W)
		hold(KEY_F)
		await wait(0.12)
		release(KEY_F)
		ok("c0: F — рывок у себя сразу, не ждёт хоста", player.boosting())
		for k in 36:
			await wait(0.05)
			top = minf(top, player.global_position.y)
		release(KEY_W)
		var rise: float = (y0 - top) / float(World.TILE)
		ok("c0: фейерверк поднял героя (≥ %.0f клеток)" % RISE_TILES, rise >= RISE_TILES, "%.1f" % rise)
		ok("c0: в рюкзаке на одну ракету меньше (INV с хоста)", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.FIREWORK) == 2, 3.0), "%d" % player.inv.count_of(IDs.I.FIREWORK))
	else:
		var pup: Player = hero_of(0)
		ok("c1: марионетка клиента 0 летит на фейерверке (PF2_BOOST)", await wait_until(func() -> bool:
			return pup != null and pup.boosting(), 4.0))
	await barrier("boosted", -1, 12.0)
	if i == 0:
		clear_input()
	var launches: int = UI.fireworks.stat_launches
	await barrier("salute")
	if i == 1:
		hold(KEY_F)
		await wait(0.12)
		release(KEY_F)
		ok("c1: без элитр F — не взлёт", not player.gliding)
	ok("c%d: ракета салюта взлетела и здесь (Fx.FIREWORK)" % i, await wait_until(func() -> bool:
		return UI.fireworks.stat_launches > launches, 4.0))
	if i == 1:
		ok("c1: в рюкзаке одна ракета", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.FIREWORK) == 1, 3.0), "%d" % player.inv.count_of(IDs.I.FIREWORK))
	await barrier("saluted", -1, 10.0)
	await barrier("done")
	finish()
