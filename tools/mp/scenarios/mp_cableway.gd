extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_cableway: канатка по сети (docs/ski.md, пакет 2).
##
## Хост строит в небе каменный пол, опоры A и B с канатом и гондолой у A, и опору C
## правее B без каната. Клиент стоит у A и жмёт E — сел (решает сам, бит IF_RIDE во
## вводе): хост видит седока и через 2 с отправляет гондолу (Msg.CABLE). У клиента
## гондола едет сама, герой — в ней; хост принимает его позиции. На B клиент выходит
## (E). Потом с тросом в руке жмёт E у опоры B — канат B — C натягивает прокси на хосте,
## связь приходит клиенту.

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
	for x in range(x0 - 2, x0 + 30):
		for y in World.H:
			if World.is_solid_cell(Vector2i(x, y)):
				top = mini(top, y)
				break
	var f: int = maxi(8, top - 12)
	for y in range(f - 6, f):
		for x in range(x0 - 2, x0 + 28):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(x0 - 2, x0 + 28):
		World.set_tile(x, f, IDs.T.STONE)
	var a: Vector2i = Vector2i(x0, f - 1)
	var b: Vector2i = Vector2i(x0 + 12, f - 1)
	var c: Vector2i = Vector2i(x0 + 20, f - 1)
	for pc in [a, b, c]:
		MachineBase.place_machine("Pylon", pc)
	var cw: Cableway = World.cableway
	cw.link(a, b)
	ok("хост: гондола у опоры A", cw.add_cabin(a) == "")
	p0.inv.add(IDs.I.CABLE, 1)
	await wait(0.4)
	ok("клиент у опоры A", await teleport_proxy(p0, cw.seat(cw.cabins[0]) + Vector2(0.0, -1.0)))
	share_put("cable", [a.x, a.y, b.x, b.y, c.x, c.y])
	var rej0: int = int(np()._st[p0.peer_id]["rej"])
	await barrier("built")
	ok("хост: клиент сел — седок виден (IF_RIDE)", await wait_until(func() -> bool:
		return cw.riders(cw.cabins[0]) == 1, 5.0))
	ok("хост: гондола с седоком поехала сама", await wait_until(func() -> bool:
		return int(cw.cabins[0]["st"]) == Cableway.ST_GO, 4.0))
	ok("хост: доехала до B", await wait_until(func() -> bool:
		return cw.cabin_stop(cw.cabins[0]) == b and int(cw.cabins[0]["st"]) == Cableway.ST_STOP, 8.0))
	ok("хост: прокси приехал в гондоле к B", p0.global_position.distance_to(cw.seat(cw.cabins[0])) < 24.0,
			"до сиденья %.0f px" % p0.global_position.distance_to(cw.seat(cw.cabins[0])))
	await barrier("arrived")
	ok("хост: клиент вышел — седока нет", await wait_until(func() -> bool:
		return cw.riders(cw.cabins[0]) == 0 and not p0.net_ride, 4.0))
	ok("хост: позиции в гондоле не отброшены (≤ 1)", int(np()._st[p0.peer_id]["rej"]) - rej0 <= 1,
			"отброшено %d" % (int(np()._st[p0.peer_id]["rej"]) - rej0))
	await barrier("out")
	ok("хост: E с тросом у опоры B — канат B — C (прокси)", await wait_until(func() -> bool:
		return cw.linked(b).has(c), 5.0), str(cw.linked(b)))
	ok("хост: трос клиента потрачен", p0.inv.count_of(IDs.I.CABLE) == 0)
	await barrier("tied")
	await barrier("done")
	share_clear(["cable"])
	finish()


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("built")
	var s = share_get("cable")
	if not (s is Array):
		ok("c0: план канатки пришёл", false)
		for name in ["arrived", "out", "tied", "done"]:
			await barrier(name)
		finish()
		return
	var a: Vector2i = Vector2i(int(s[0]), int(s[1]))
	var b: Vector2i = Vector2i(int(s[2]), int(s[3]))
	var c: Vector2i = Vector2i(int(s[4]), int(s[5]))
	var cw: Cableway = World.cableway
	ok("c0: канат и гондола пришли (Msg.CABLE)", await wait_until(func() -> bool:
		return cw.linked(a).has(b) and cw.cabins.size() == 1, 5.0))
	_select_empty()
	await wait(0.3)
	await _press(KEY_E)
	ok("c0: E у кабинки — сел", player.riding >= 0)
	ok("c0: гондола поехала (решение хоста пришло)", await wait_until(func() -> bool:
		return int(cw.cabins[0]["st"]) == Cableway.ST_GO, 5.0))
	var moved: Dictionary = {"max": 0.0}
	var arrived: bool = await wait_until(func() -> bool: return _track(moved, cw) and cw.cabin_stop(cw.cabins[0]) == b \
			and int(cw.cabins[0]["st"]) == Cableway.ST_STOP, 8.0)
	ok("c0: доехал до B в гондоле", arrived and player.global_position.distance_to(cw.seat(cw.cabins[0])) < 2.0,
			"до сиденья %.1f" % player.global_position.distance_to(cw.seat(cw.cabins[0])))
	ok("c0: в пути — рядом с сиденьем (не отстаёт)", float(moved["max"]) < 3.0, "отставание %.1f px" % float(moved["max"]))
	await barrier("arrived")
	await _press(KEY_E)
	await wait(0.4)
	ok("c0: E на опоре — вышел и стоит", player.riding < 0 and player.on_ground)
	await barrier("out")
	ok("c0: трос в рюкзаке (INV)", await wait_until(func() -> bool: return player.inv.count_of(IDs.I.CABLE) == 1, 4.0))
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].id == IDs.I.CABLE:
			player.inv.selected = k
	# Отойти от кабинки к опоре B: E у гондолы — «сесть», а не канат.
	player.global_position = World.cell_to_world(b) + Vector2(22.0, -3.5)
	player.vel = Vector2.ZERO
	await wait(0.5)
	aim(World.cell_to_world(b))
	await wait(0.2)
	await _press(KEY_E)
	ok("c0: канат B — C пришёл и клиенту", await wait_until(func() -> bool: return cw.linked(b).has(c), 5.0),
			str(cw.linked(b)))
	clear_input()
	await barrier("tied")
	await barrier("done")
	finish()


func _select_empty() -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func _press(code: int) -> void:
	hold(code)
	await wait(0.15)
	release(code)
	await wait(0.15)


func _track(d: Dictionary, cw: Cableway) -> bool:
	if player.riding >= 0 and not cw.cabins.is_empty():
		d["max"] = maxf(float(d["max"]), player.global_position.distance_to(cw.seat(cw.cabins[0])))
	return true
