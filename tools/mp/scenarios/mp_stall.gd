extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_stall (docs/workers.md § 8, этап 2 хозяйства): прилавок героя клиента.
##
## На сервере все игроки — клиенты: прилавок, его очередь, серия и сердечки считает хост.
## Хост ставит клиенту прилавок с сундуком и приводит покупателя. Клиент видит очередь
## (кто, что просит, терпение), подсказку «отдать» и по E отдаёт уголь из своего рюкзака:
## у хоста покупатель доволен, сердечко — хозяйству, рыбка — в кошелёк клиента. Второй
## покупатель берёт товар из сундука сам — рыбка снова хозяину-клиенту, а брёвна — новая
## отметка в книге товаров: строка хозяину и книга на доске клиента (Msg.FARM, #1371). Клиент снимает
## свой прилавок [X] (раньше хост спрашивал про своего героя и отказывал): прилавок в его
## рюкзаке, а сердечки остаются за ним в мире.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "came", "sold", "chest", "pick", "done"]


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	Game.farm.clear()
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var uid: int = WormPets.uid_of(p0)
	var stall_c: Vector2i = spot + Vector2i(1, 0)
	var chest_c: Vector2i = spot + Vector2i(2, 0)
	MachineBase.place_machine("Stall", stall_c)
	MachineBase.place_machine("Chest", chest_c)
	var stall: Stall = World.machines.get(stall_c) as Stall
	var chest: Chest = World.machines.get(chest_c) as Chest
	stall.stamp(p0)
	await wait(0.8)
	ok("хост: прилавок клиента открыт — хозяин рядом, план на день составлен", stall.is_owner(p0)
			and stall.why == Stall.Why.OPEN and (Farm.state(uid)["plan"] as Array).size() == Balance.STALL_DAY,
			"why %d" % stall.why)
	# Своих покупателей прилавок не зовёт — их ведёт сценарий. Ставим после того, как прилавок
	# составил план дня: составляя его, он заводит часы первого покупателя заново (сид 4242:
	# на них пришёл третий покупатель, и очередь у клиента не разошлась).
	stall._next_t = 999.0
	share_put("plan", {"stall": [stall_c.x, stall_c.y]})
	await barrier("plan")

	# --- Из лап: покупатель просит уголь, он у клиента в рюкзаке.
	var coal0: int = p0.inv.count_of(IDs.I.COAL)
	p0.inv.add(IDs.I.COAL, 5)
	var c: Dictionary = stall._arrive(IDs.I.COAL, 5, 1)
	share_put("who", int(c["who"]))
	await barrier("came")
	var sold: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY, WAIT)
	ok("хост: E клиента отдало уголь из его рюкзака — покупатель доволен, сердечко хозяйству", sold
			and p0.inv.count_of(IDs.I.COAL) == coal0 and int(Farm.state(uid)["hearts"]) == 1
			and int(Farm.state(uid)["streak"]) == 1,
			"угля %d → %d, сердечек %d" % [coal0 + 5, p0.inv.count_of(IDs.I.COAL), int(Farm.state(uid)["hearts"])])
	await barrier("sold", -1, 40.0)

	# --- Из сундука: покупатель берёт сам, рыбка — хозяину-клиенту.
	chest.receive_item(IDs.I.LOG, 8)
	var d: Dictionary = stall._arrive(IDs.I.LOG, 8, 1)
	var took: bool = await wait_until(func() -> bool: return int(d["st"]) == Stall.Cs.HAPPY, WAIT)
	ok("хост: товар в сундуке рядом — покупатель взял сам", took and chest.is_empty()
			and int(Farm.state(uid)["hearts"]) == 2, "сердечек %d" % int(Farm.state(uid)["hearts"]))
	await barrier("chest", -1, 40.0)

	# --- Клиент снимает свой прилавок.
	await barrier("pick", -1, 40.0)
	var gone: bool = await wait_until(func() -> bool: return not (World.machines.get(stall_c) is Stall), WAIT)
	ok("хост: клиент снял свой прилавок — он у него в рюкзаке", gone and p0.inv.count_of(IDs.I.STALL) == 1,
			"прилавков в рюкзаке %d" % p0.inv.count_of(IDs.I.STALL))
	ok("хост: сердечки остались за хозяином в мире", int(Farm.state(uid)["hearts"]) == 2)
	await barrier("done")
	Game.farm.clear()
	share_clear(["plan", "who"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("stall"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var stall_c: Vector2i = Vector2i(int(plan["stall"][0]), int(plan["stall"][1]))
	ok("c0: прилавок пришёл клиенту", await wait_until(func() -> bool: return World.machines.get(stall_c) is Stall, WAIT))
	var stall: Stall = World.machines.get(stall_c) as Stall
	if stall == null:
		await _skip(BARS.slice(1))
		finish()
		return
	ok("c0: прилавок — свой (метка хозяина), открыт", await wait_until(func() -> bool:
		return stall.mine(player) and stall.why == Stall.Why.OPEN, WAIT), "why %d" % stall.why)

	# --- Покупатель: кто, что просит, терпение; E отдаёт уголь из рюкзака.
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	await barrier("came", -1, 40.0)
	var who = share_get("who")
	var queued: bool = await wait_until(func() -> bool:
		return stall.queue.size() == 1 and int(stall.queue[0]["who"]) == int(who), WAIT)
	ok("c0: покупатель в очереди: тот же котик, просит уголь × 5", queued and int(stall.queue[0]["id"]) == IDs.I.COAL
			and int(stall.queue[0]["n"]) == 5, str(stall.queue))
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(stall_c))
	var at_stall: bool = await wait_until(func() -> bool:
		return String(player.interact_target().get("kind", "")) == Player.ET_STALL, 3.0)
	var offered: bool = await wait_until(func() -> bool:
		return String(UI.hud.hint_text).begins_with("[E] — отдать: %s" % Farm.order_text(IDs.I.COAL, 5)), WAIT)
	ok("c0: цель E — прилавок, подсказка — отдать уголь (он в рюкзаке)", at_stall and offered, "«%s»" % UI.hud.hint_text)
	await wait_until(func() -> bool: return not stall.queue.is_empty() and int(stall.queue[0]["st"]) == Stall.Cs.WAIT, WAIT)
	var left0: float = float(stall.queue[0]["left"]) if not stall.queue.is_empty() else 0.0
	await wait(1.0)
	ok("c0: терпение покупателя тает и у клиента", not stall.queue.is_empty() and float(stall.queue[0]["left"]) < left0,
			"%.1f → %.1f" % [left0, float(stall.queue[0]["left"]) if not stall.queue.is_empty() else -1.0])
	var coal0: int = player.inv.count_of(IDs.I.COAL)
	await _press_e()
	var gave: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COAL) == coal0 - 5, WAIT)
	var happy: bool = await wait_until(func() -> bool:
		return stall.queue.size() == 1 and int(stall.queue[0]["st"]) == Stall.Cs.HAPPY and int(stall.queue[0]["pay"]) == 1, WAIT)
	ok("c0: уголь ушёл из рюкзака (INV), покупатель уходит довольным с рыбкой", gave and happy,
			"угля %d → %d, очередь %s" % [coal0, player.inv.count_of(IDs.I.COAL), str(stall.queue)])
	var paid: bool = await wait_until(func() -> bool:
		return Profile.read_fish() == fish0 + 1 and stall.hearts == 1 and stall.streak == 1, WAIT)
	ok("c0: рыбка пришла в свой кошелёк, сердечко видно на прилавке", paid,
			"рыбок %d → %d, сердечек %d" % [fish0, Profile.read_fish(), stall.hearts])
	ok("c0: хозяину сказано про первую покупку", await wait_until(func() -> bool: return note_has("Первая покупка"), WAIT))
	await barrier("sold")

	# --- Второй покупатель берёт из сундука сам: рыбка — хозяину.
	await barrier("chest", -1, 40.0)
	var paid2: bool = await wait_until(func() -> bool: return Profile.read_fish() == fish0 + 2 and stall.hearts == 2, WAIT)
	ok("c0: продажа из сундука — рыбка хозяину, второе сердечко", paid2,
			"рыбок %d → %d, сердечек %d" % [fish0, Profile.read_fish(), stall.hearts])
	# Книга товаров (#1371): брёвна проданы впервые — отметка; книга едет клиенту в Msg.FARM.
	ok("c0: брёвна проданы впервые — «Новая отметка в книге товаров»", await wait_until(func() -> bool:
		return note_has("Новая отметка в книге товаров: %s (2 из " % DB.item_name(IDs.I.LOG)), WAIT))
	var booked: bool = await wait_until(func() -> bool: return Farm.book_count(Game.farm_book)[0] == 2, WAIT)
	var book_row: Dictionary = {}
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) == "КНИГА ТОВАРОВ" and not (s["rows"] as Array).is_empty():
			book_row = s["rows"][0]
	ok("c0: книга товаров пришла с хоста — на доске клиента уголь и брёвна проданы, «2 из N»", booked
			and String(book_row.get("num", "")) == "2 из %d" % (Game.farm_book["goods"] as Array).size()
			and (book_row.get("strip", []) as Array).has([IDs.I.LOG, FarmBoard.Book.DONE]), str(book_row))
	Game.fish_in_scenario = false
	ok("c0: очередь разошлась", await wait_until(func() -> bool: return stall.queue.is_empty(), WAIT))

	# --- Снять свой прилавок: [X].
	var had: int = player.inv.count_of(IDs.I.STALL)
	ok("c0: свой прилавок можно забрать — отказа нет", stall.pickup_denied() == "" and UI.hud._can_show_pickup(stall))
	aim(World.cell_to_world(stall_c))
	hold(KEY_X)
	var back: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.STALL) == had + 1, WAIT)
	ok("c0: [X] — прилавок вернулся в рюкзак (INV)", back, "%d → %d" % [had, player.inv.count_of(IDs.I.STALL)])
	release(KEY_X)
	await barrier("pick")
	clear_input()
	await barrier("done")
	finish()


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
