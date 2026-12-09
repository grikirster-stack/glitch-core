extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_cable_cargo: грузовая гондола по сети (docs/workers.md § 3, «этап 11»).
##
## Груз считает хост. Хост строит в небе каменный пол, опоры A и B с канатом и гондолой у A,
## сундук клиента с углём у A и ящик заказа клиента «уголь 30» у B. Клиент стоит у B и жмёт E
## по опоре — зовёт гондолу: хост грузит в неё 24 угля из сундука клиента и отправляет. Клиент
## видит груз в кабинке (Msg.CABLE, одиннадцатый элемент записи): вместо uid хозяина ему
## приходит метка, подсказка опоры называет груз. У B груз ложится в ящик заказа — клиент
## видит «24 из 30» по записи сети. Потом клиент садится в гондолу и едет к A и обратно: она
## сама довозит остаток, в ящике 30.

const WAIT: float = 10.0
const ORDER: int = 30
const STOCK: int = 40
const BARS: Array[String] = ["plan", "called", "delivered", "at_cabin", "rode", "done"]


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	p0.invuln = 1.0e9
	# Площадка в небе, в стороне от лагеря: каменный пол, над ним пусто.
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 30, 20, World.W - 60)
	var top: int = World.H
	for x in range(x0 - 4, x0 + 22):
		for y in World.H:
			if World.is_solid_cell(Vector2i(x, y)):
				top = mini(top, y)
				break
	var f: int = maxi(8, top - 12)
	for y in range(f - 6, f):
		for x in range(x0 - 4, x0 + 22):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(x0 - 4, x0 + 22):
		World.set_tile(x, f, IDs.T.STONE)
	var a: Vector2i = Vector2i(x0, f - 1)
	var b: Vector2i = Vector2i(x0 + 12, f - 1)
	var chest_c: Vector2i = a + Vector2i(2, 0)
	var box_c: Vector2i = b + Vector2i(2, 0)
	for pair in [["Pylon", a], ["Pylon", b], ["Chest", chest_c], ["OrderBox", box_c]]:
		MachineBase.place_machine(String(pair[0]), pair[1])
	var cw: Cableway = World.cableway
	cw.link(a, b)
	ok("хост: гондола у опоры A", cw.add_cabin(a) == "")
	var chest: Chest = World.machines.get(chest_c) as Chest
	var box: OrderBox = World.machines.get(box_c) as OrderBox
	var uid: int = WormPets.uid_of(p0)
	chest.owner_uid = uid
	box.owner_uid = uid
	Inventory.stack_into(chest.slots, IDs.I.COAL, STOCK)
	box.want_id[0] = IDs.I.COAL
	box.want_n[0] = ORDER
	for s in p0.inv.slots:
		s.take(s.count)
	await wait(0.4)
	ok("клиент у опоры B", await teleport_proxy(p0, World.cell_to_world(b + Vector2i(-2, 0))))
	share_put("cargo", [a.x, a.y, b.x, b.y, box_c.x, box_c.y])
	await barrier("plan")

	# --- Клиент зовёт гондолу: она берёт у A заказанное и едет.
	var loaded: bool = await wait_until(func() -> bool:
		return Cableway.cargo_count(cw.cabins[0]) == Balance.CABIN_CARGO, 25.0)
	ok("хост: клиент позвал — гондола взяла %d угля из его сундука" % Balance.CABIN_CARGO, loaded
			and Stall.chest_count(chest, IDs.I.COAL) == STOCK - Balance.CABIN_CARGO,
			"груз %s, в сундуке %d" % [Cableway.cargo_text(cw.cabins[0]), Stall.chest_count(chest, IDs.I.COAL)])
	ok("хост: груз помнит uid хозяина заказа", loaded and uid != 0 and int(cw.cabins[0]["cargo"][0][2]) == uid)
	await barrier("called", -1, 40.0)
	var unloaded: bool = await wait_until(func() -> bool:
		var cab: Dictionary = cw.cabins[0]
		return box.have(IDs.I.COAL) == Balance.CABIN_CARGO and Cableway.cargo_count(cab) == 0 and cw.cabin_stop(cab) == b, WAIT)
	ok("хост: у B груз лёг в ящик заказа клиента, кабинка пуста", unloaded,
			"в ящике %d, груз %s" % [box.have(IDs.I.COAL), Cableway.cargo_text(cw.cabins[0])])
	await barrier("delivered", -1, 40.0)

	# --- Клиент едет к A и обратно: остаток заказа гондола довозит сама.
	ok("хост: клиент у кабинки", await teleport_proxy(p0, cw.seat(cw.cabins[0]) + Vector2(0.0, -1.0)))
	await barrier("at_cabin", -1, 40.0)
	ok("хост: клиент сел — седок виден", await wait_until(func() -> bool: return cw.riders(cw.cabins[0]) == 1, 6.0))
	ok("хост: у A гондола с седоком взяла остаток заказа", await wait_until(func() -> bool:
		return cw.cabin_stop(cw.cabins[0]) == a and Cableway.cargo_count(cw.cabins[0]) == ORDER - Balance.CABIN_CARGO, 12.0),
			"груз %s" % Cableway.cargo_text(cw.cabins[0]))
	var done: bool = await wait_until(func() -> bool:
		return box.have(IDs.I.COAL) == ORDER and Cableway.cargo_count(cw.cabins[0]) == 0, 15.0)
	ok("хост: вернулась к B — в ящике %d, из сундука ушло %d" % [ORDER, ORDER], done
			and Stall.chest_count(chest, IDs.I.COAL) == STOCK - ORDER and box.done(),
			"в ящике %d, в сундуке %d" % [box.have(IDs.I.COAL), Stall.chest_count(chest, IDs.I.COAL)])
	await barrier("rode", -1, 40.0)
	await barrier("done", -1, 40.0)
	share_clear(["cargo"])
	finish()


func _skip(bars: Array) -> void:
	for name in bars:
		await barrier(String(name))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var s = share_get("cargo")
	if not (s is Array):
		ok("c0: план площадки пришёл", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var a: Vector2i = Vector2i(int(s[0]), int(s[1]))
	var b: Vector2i = Vector2i(int(s[2]), int(s[3]))
	var box_c: Vector2i = Vector2i(int(s[4]), int(s[5]))
	var cw: Cableway = World.cableway
	var arrived: Callable = func() -> bool:
		return cw.linked(a).has(b) and cw.cabins.size() == 1 and World.machines.get(b) is Pylon and World.machines.get(box_c) is OrderBox
	ok("c0: канат, гондола, опора и ящик заказа пришли", await wait_until(arrived, WAIT))
	var box: OrderBox = World.machines.get(box_c) as OrderBox
	var pylon: Pylon = World.machines.get(b) as Pylon
	if box == null or pylon == null or cw.cabins.is_empty():
		await _skip(BARS.slice(1))
		finish()
		return
	player.invuln = 1.0e9
	_select_empty()
	var uid: int = WormPets.uid_of(player)
	ok("c0: ящик заказа — свой, заказ виден: уголь 0 из %d" % ORDER, await wait_until(func() -> bool:
		return box.mine(player) and box.target(IDs.I.COAL) == ORDER and box.have(IDs.I.COAL) == 0, WAIT),
			"заказано %d, лежит %d" % [box.target(IDs.I.COAL), box.have(IDs.I.COAL)])
	ok("c0: до зова гондола пуста, подсказка опоры — «позвать гондолу»", Cableway.cargo_count(cw.cabins[0]) == 0
			and pylon.logic_hint() == Pylon.HINT_CALL, pylon.logic_hint())

	# --- E по опоре: позвать. Грузит и отправляет хост, груз приходит в Msg.CABLE.
	aim(World.cell_to_world(b))
	await wait(0.3)
	await _press(KEY_E)
	var seen: bool = await wait_until(func() -> bool: return Cableway.cargo_count(cw.cabins[0]) == Balance.CABIN_CARGO, WAIT)
	var rows: Array = cw.cabins[0].get("cargo", [])
	ok("c0: E по опоре — гондола везёт %d угля (груз пришёл клиенту)" % Balance.CABIN_CARGO, seen and rows.size() == 1
			and int(rows[0][0]) == IDs.I.COAL, str(rows))
	ok("c0: вместо uid хозяина груза — метка, как у сундука", seen and uid != 0 and int(rows[0][2]) == Chest.owner_tag(uid),
			"пришло %s, метка %d" % [str(rows), Chest.owner_tag(uid)])
	ok("c0: подсказка опоры называет груз", pylon.logic_hint() == Pylon.hint_cargo("%s ×%d" % [DB.item_name(IDs.I.COAL).to_lower(),
			Balance.CABIN_CARGO]), pylon.logic_hint())
	await barrier("called", -1, 40.0)
	ok("c0: у B груз лёг в ящик — %d из %d по записи сети, кабинка пуста" % [Balance.CABIN_CARGO, ORDER], await wait_until(func() -> bool:
		return box.have(IDs.I.COAL) == Balance.CABIN_CARGO and Cableway.cargo_count(cw.cabins[0]) == 0, 12.0),
			"лежит %d, груз %s" % [box.have(IDs.I.COAL), Cableway.cargo_text(cw.cabins[0])])
	await barrier("delivered", -1, 40.0)

	# --- В гондоле к A и обратно: она сама берёт остаток и довозит.
	await barrier("at_cabin", -1, 40.0)
	aim(Vector2(-10000.0, -10000.0))
	await wait(0.3)
	await _press(KEY_E)
	ok("c0: E у кабинки — сел", player.riding >= 0)
	var most: Dictionary = {"n": 0}
	var filled: bool = await wait_until(func() -> bool:
		most["n"] = maxi(int(most["n"]), Cableway.cargo_count(cw.cabins[0]))
		return box.have(IDs.I.COAL) == ORDER and Cableway.cargo_count(cw.cabins[0]) == 0, 25.0)
	ok("c0: съездил к A и обратно — гондола довезла остаток: в ящике %d" % ORDER, filled
			and int(most["n"]) == ORDER - Balance.CABIN_CARGO and player.riding >= 0,
			"лежит %d, в пути видел %d, в гондоле %s" % [box.have(IDs.I.COAL), int(most["n"]), str(player.riding >= 0)])
	await _press(KEY_E)
	await wait(0.4)
	ok("c0: E на опоре — вышел", player.riding < 0)
	clear_input()
	await barrier("rode", -1, 40.0)
	await barrier("done", -1, 40.0)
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
