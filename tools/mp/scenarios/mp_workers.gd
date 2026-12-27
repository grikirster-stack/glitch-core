extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_workers (docs/workers.md, этап 1): хозяйство у героя клиента.
##
## На сервере все игроки — клиенты: рабочие места, работники и копилка — их, считает хост.
## Хост ставит клиенту копилку, сундук, тележку и второй сундук, кладёт уголь; котик-ниндзя,
## расколдованный клиентом, остаётся у тележки. Клиент видит свою тележку с работником (имя, счёт за
## смену, подсказка); E открывает окно груза (ADR-007, этап 0): наверху — чем занят работник, и
## хост его гладит — сердечко клиенту приходит записью сети. Новая смена: работник ждёт рыбку — клиент по E
## кладёт рыбки в копилку, у хоста они в копилке, работник берёт одну и снова возит. Клиент учит
## работника строкой доски хозяйства: два тапа подряд — одна звезда, её видно и клиенту. Той же доской
## он устраивает праздник двора (YardFeast): два тапа — один праздник.
## Чужую копилку клиенту не открыть. Сундук, который наполнила тележка, клиент не открывал —
## его ячеек у клиента нет, но по слову хоста он «с вещами»: кнопки «Забрать» у него не будет.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "hired", "petted", "rest", "paid", "school", "feast", "own", "foreign", "done"]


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
	Game.workers_waiting.clear()
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var pail_c: Vector2i = spot + Vector2i(-1, 0)
	var src_c: Vector2i = spot + Vector2i(1, 0)
	var cart_c: Vector2i = spot + Vector2i(2, 0)
	var dst_c: Vector2i = spot + Vector2i(5, 0)
	MachineBase.place_machine("Pail", pail_c)
	MachineBase.place_machine("Chest", src_c)
	MachineBase.place_machine("Cart", cart_c)
	MachineBase.place_machine("Chest", dst_c)
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	var src: Chest = World.machines.get(src_c) as Chest
	var cart: WorkCart = World.machines.get(cart_c) as WorkCart
	var dst: Chest = World.machines.get(dst_c) as Chest
	pail.stamp(p0)
	cart.stamp(p0)
	src.receive_item(IDs.I.COAL, 2 * Balance.CART_LOAD)
	await wait(0.6)
	share_put("plan", {"pail": [pail_c.x, pail_c.y], "cart": [cart_c.x, cart_c.y], "dst": [dst_c.x, dst_c.y]})
	await barrier("plan")

	# --- Расколдованный котик остаётся у тележки клиента и возит уголь.
	# Ниндзя днём сам исчезает в дымке — расколдовываем сразу, как появился.
	var ninja: NinjaCat = NinjaCat.create(World.cell_to_world(spot + Vector2i(4, 0)), 5)
	World.add_world_node(ninja)
	ninja._free_cat(p0)
	ok("хост: расколдованный клиентом котик остался работать у его тележки", cart.worker > 0 and cart.is_owner(p0)
			and Workers.count_of(p0) == 1, "работников %d" % Workers.count_of(p0))
	ok("хост: первая ходка — %d угля в сундуке впереди" % Balance.CART_LOAD, await wait_until(func() -> bool:
		return _coal(dst) >= Balance.CART_LOAD, WAIT), "%d" % _coal(dst))
	share_put("name", cart.worker_name())
	await barrier("hired")
	# Клиент смотрит на счёт за смену и гладит работника: новую смену начинаем после.
	await barrier("petted", -1, 60.0)

	# --- Новая смена: без рыбки работник сидит. Клиент кладёт рыбки в копилку.
	Game.day_number += 1
	ok("хост: новая смена без рыбки — работник ждёт", await wait_until(func() -> bool:
		return cart.state == Workplace.St.REST, Balance.WORKER_PAY_CHECK + 8.0), cart.status_line())
	await barrier("rest")
	ok("хост: E клиента положило рыбки в копилку, работник взял одну", await wait_until(func() -> bool:
		return cart.paid_day == Game.day_number and pail.fish == Balance.PAIL_STEP - Balance.WORKER_PAY,
		WAIT + Balance.WORKER_PAY_CHECK), "в копилке %d, оплачена смена %d" % [pail.fish, cart.paid_day])
	src.receive_item(IDs.I.COAL, Balance.CART_LOAD)
	ok("хост: с рыбкой работник снова возит", await wait_until(func() -> bool:
		return cart.state == Workplace.St.WORK, WAIT), cart.status_line())
	await barrier("paid")

	# --- Учёба: рыбок в копилке хватает на звезду и на рассвет, учит клиент со своей доски.
	pail.fish += Balance.WORKER_SKILL_PRICE[0]
	var before: int = pail.fish
	share_put("school", before)
	await barrier("school", -1, 40.0)
	ok("хост: два тапа клиента — одна звезда за %d рыбок" % Balance.WORKER_SKILL_PRICE[0], cart.skill == 1
			and pail.fish == before - Balance.WORKER_SKILL_PRICE[0], "звёзд %d, рыбок %d из %d" % [cart.skill, pail.fish, before])

	# --- Праздник двора: тоже со своей доски, рыбка на рассвет остаётся.
	pail.fish += Balance.YARD_FEAST_PRICE
	var rich: int = pail.fish
	var uid: int = WormPets.uid_of(p0)
	share_put("feast", rich)
	await barrier("feast", -1, 40.0)
	ok("хост: два тапа клиента — один праздник за %d рыбок" % Balance.YARD_FEAST_PRICE, YardFeast.held(uid) == 1
			and pail.fish == rich - Balance.YARD_FEAST_PRICE, "праздников %d, рыбок %d из %d" % [YardFeast.held(uid), pail.fish, rich])

	# --- Свою копилку клиент снимает [X]: хост спрашивает про его героя, а не про своего
	# (раньше отвечал «это копилка котика …» самому хозяину).
	var spare_c: Vector2i = spot + Vector2i(-2, 0)
	MachineBase.place_machine("Pail", spare_c)
	(World.machines.get(spare_c) as FishPail).stamp(p0)
	share_put("spare", [spare_c.x, spare_c.y])
	await barrier("own", -1, 40.0)
	ok("хост: клиент снял свою копилку — она у него в рюкзаке", not (World.machines.get(spare_c) is FishPail)
			and p0.inv.count_of(IDs.I.FISH_PAIL) == 1, "ведёрок %d" % p0.inv.count_of(IDs.I.FISH_PAIL))

	# --- Чужую копилку клиенту не открыть.
	var fish0: int = pail.fish
	pail.owner_uid = WormPets.uid_of(p0) + 7
	pail.owner_nick = "Мурка"
	await barrier("foreign")
	await wait(0.6)
	ok("хост: в чужую копилку рыбки клиента не легли", pail.fish == fish0, "%d" % pail.fish)
	await barrier("done")
	share_clear(["plan", "name", "school", "feast", "spare"])
	finish()


func _coal(chest: Chest) -> int:
	var n: int = 0
	for s in chest.slots:
		if s.id == IDs.I.COAL:
			n += s.count
	return n


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("cart"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var pail_c: Vector2i = Vector2i(int(plan["pail"][0]), int(plan["pail"][1]))
	var cart_c: Vector2i = Vector2i(int(plan["cart"][0]), int(plan["cart"][1]))
	ok("c0: копилка и тележка пришли клиенту", await wait_until(func() -> bool:
		return World.machines.get(pail_c) is FishPail and World.machines.get(cart_c) is WorkCart, WAIT))
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	var cart: WorkCart = World.machines.get(cart_c) as WorkCart
	if pail == null or cart == null:
		await _skip(BARS.slice(1))
		finish()
		return
	# Где ночи спокойные, ниндзя нет: работник приходит сам, и подсказка о нём другая.
	var waits: String = "Тележка ждёт работника" if Workers.come_alone() else "Тележка ждёт котика-ниндзя"
	ok("c0: свободная тележка и копилка — свои (метка хозяина)", cart.mine(player) and pail.mine(player)
			and cart.logic_hint().begins_with(waits), cart.logic_hint())

	# --- Работник: имя, счёт, подсказка, погладить.
	await barrier("hired", -1, 40.0)
	var name = share_get("name")
	ok("c0: у тележки работник с тем же именем, что у хоста", await wait_until(func() -> bool:
		return cart.worker > 0 and cart.worker_name() == String(name), WAIT), "%s / %s" % [cart.worker_name(), str(name)])
	ok("c0: хозяину сказано — остался работать", note_has("остался работать"))
	ok("c0: рецепты корзины, тележки и копилки открылись и у клиента", await wait_until(func() -> bool:
		return DB.recipe_unlocked(DB.find_recipe_for(IDs.I.WORK_CART), player), WAIT))
	ok("c0: счёт за смену виден клиенту", await wait_until(func() -> bool:
		return cart.moved >= Balance.CART_LOAD, WAIT), "%d" % cart.moved)
	# Сундук впереди наполнила тележка на хосте. Клиент его не открывал: содержимое ему не
	# шло (InvOps шлёт только открытый сундук), а пуст ли он — хост говорит в net_state.
	var dst: Chest = World.machines.get(Vector2i(int(plan["dst"][0]), int(plan["dst"][1]))) as Chest
	var filled: bool = dst != null and await wait_until(func() -> bool: return not dst.is_empty(), WAIT)
	ok("c0: неоткрытый сундук с углём — у клиента «с вещами» по слову хоста, хотя его ячейки пусты", filled
			and _coal(dst) == 0 and dst.net_fill == Chest.FILL_SOME and not UI.hud._can_show_pickup(dst),
			"угля в ячейках клиента %d, net_fill %d" % [_coal(dst) if dst != null else -1, dst.net_fill if dst != null else -1])
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(cart_c))
	var at_cart: bool = await wait_until(func() -> bool:
		return String(player.interact_target().get("kind", "")) == Player.ET_WORKPLACE, 3.0)
	var named: bool = await wait_until(func() -> bool:
		return String(UI.hud.hint_text).begins_with("[E] — %s" % String(name)), 3.0)
	ok("c0: цель E — рабочее место, подсказка называет работника", at_cart and named, "«%s»" % UI.hud.hint_text)
	await _press_e()
	var panel: SamplePanel = UI.sample
	ok("c0: E у своей тележки — окно груза, наверху — чем занят работник", await wait_until(func() -> bool:
		return panel.visible and panel.place == cart and cart.status_line().contains("За смену"), WAIT),
			cart.status_line())
	ok("c0: окно открылось — хост погладил работника, сердечко пришло записью сети", await wait_until(func() -> bool:
		return cart._pet_t > 0.0, WAIT))
	panel.close()
	await wait(0.2)
	await barrier("petted")

	# --- Новая смена: работник ждёт рыбку, клиент кладёт рыбки в копилку.
	await barrier("rest", -1, 40.0)
	ok("c0: работник ждёт рыбку — видно и сказано хозяину", await wait_until(func() -> bool:
		return cart.state == Workplace.St.REST, WAIT) and note_has("ждёт рыбку"), cart.logic_hint())
	aim(World.cell_to_world(pail_c))
	var at_pail: bool = await wait_until(func() -> bool:
		return String(player.interact_target().get("kind", "")) == Player.ET_PAIL, 3.0)
	var offered: bool = await wait_until(func() -> bool:
		return String(UI.hud.hint_text).contains("положить рыбки"), 3.0)
	ok("c0: цель E — копилка, подсказка — положить рыбки", at_pail and offered, "«%s»" % UI.hud.hint_text)
	await _press_e()
	ok("c0: рыбки легли — сказано, на сколько смен хватит", note_has("В копилку: %s" % FishPail.fishes(Balance.PAIL_STEP))
			and note_has("хватит на %s" % FishPail.shifts(int(Balance.PAIL_STEP / Balance.WORKER_PAY))))
	await barrier("paid", -1, 40.0)
	ok("c0: в копилке рыбок на одну меньше, работник снова возит", await wait_until(func() -> bool:
		return pail.fish == Balance.PAIL_STEP - Balance.WORKER_PAY and cart.state != Workplace.St.REST, WAIT),
			"в копилке %d, %s" % [pail.fish, cart.logic_hint()])

	# --- Учёба со своей доски хозяйства.
	await wait_until(func() -> bool: return int(share_get("school") if share_get("school") != null else 0) > 0, WAIT)
	var offer: Dictionary = {}
	await wait_until(func() -> bool:
		offer.merge(_school_action(), true)
		return offer.has("teach"), WAIT)
	ok("c0: на доске — строка «Научить» с его работником", offer.get("teach", -1) == Workers.school_arg(cart), str(offer))
	for tap in 2:
		UI.journal._fair_action(offer)
	ok("c0: котик выучился — звезда пришла записью сети, хозяину сказано", await wait_until(func() -> bool:
		return cart.skill == 1 and note_has("выучился"), WAIT), "звёзд %d" % cart.skill)
	await wait(0.6)
	ok("c0: второй тап вторую звезду не купил", cart.skill == 1 and cart.tag_name().ends_with(" ★"), cart.tag_name())
	await barrier("school")

	# --- Праздник двора со своей доски.
	await wait_until(func() -> bool: return int(share_get("feast") if share_get("feast") != null else 0) > 0, WAIT)
	var party: Dictionary = {}
	await wait_until(func() -> bool:
		party.merge(YardFeast.board_row(_mine()).get("action", {}), true)
		return party.has("feast"), WAIT)
	ok("c0: рыбок хватает — на доске строка «Устроить праздник двора»", party.has("feast"), str(party))
	UI.hud.clear_notes()
	for tap in 2:
		UI.journal._fair_action(party)
	ok("c0: праздник удался — сказано хозяину", await wait_until(func() -> bool: return note_has("Праздников уже: 1"), WAIT))
	ok("c0: второй тап за смену — отказ словами", await wait_until(func() -> bool: return note_has("сегодня уже был"), WAIT))
	await barrier("feast")

	# --- Свою вторую копилку: [X] забирает. Хост ставит её и пишет клетку в файл обмена уже
	# после барьера «paid», а пакет «проходи» уходит клиенту сразу: быстрый клиент читал файл
	# раньше, чем хост его записал, получал пустоту и двадцать секунд ждал копилку в клетке
	# (−1, −1). Файла ждём, как ждём саму копилку.
	await wait_until(func() -> bool: return share_get("spare") is Array, WAIT)
	var spare = share_get("spare")
	var spare_c: Vector2i = Vector2i(int(spare[0]), int(spare[1])) if spare is Array else Vector2i(-1, -1)
	var came: bool = await wait_until(func() -> bool: return World.machines.get(spare_c) is FishPail, WAIT)
	var had: int = player.inv.count_of(IDs.I.FISH_PAIL)
	aim(World.cell_to_world(spare_c))
	hold(KEY_X)
	var picked: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FISH_PAIL) == had + 1, WAIT)
	release(KEY_X)
	ok("c0: своя копилка снимается [X] и возвращается в рюкзак", came and picked,
			"%d → %d" % [had, player.inv.count_of(IDs.I.FISH_PAIL)])
	await barrier("own")

	# --- Чужая копилка.
	ok("c0: копилка стала чужой — видно по метке", await wait_until(func() -> bool: return not pail.mine(player), WAIT))
	# Наводим на неё: площадка бывает у самого жителя (сид 2026), а без прицела E рядом с ним — ему.
	aim(World.cell_to_world(pail_c))
	await wait(0.1)
	await _press_e()
	ok("c0: чужую копилку не открыть", note_has("Это копилка"))
	await barrier("foreign")
	clear_input()
	await barrier("done")
	finish()


## Действие строки «Научить» с доски хозяйства клиента ({} — строки нет или рыбок мало).
func _school_action() -> Dictionary:
	return FarmBoard._school(_mine()).get("action", {})


func _mine() -> Array:
	return Workers.places().filter(func(w) -> bool: return (w as Workplace).mine(player))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
