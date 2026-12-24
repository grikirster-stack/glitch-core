extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_farm_board (docs/workers.md § 8, этап 5): доска хозяйства героя клиента.
##
## Хозяйство считает хост. Доску клиент собирает из своих построек (их состояние приходит
## хвостом net_state), а книгу рыбок ему шлёт хост (Msg.FARM). Хост ставит клиенту корзину с
## работником и копилку, себе — корзину; пишет в книгу клиента продажу, улов и зарплату.
## Клиент видит на доске своего работника и копилку (корзины хоста нет), долю простоя работника
## (#1285), книгу смены и склад своих сундуков (#1292: сумму шлёт хост вслед за книгой); на
## новой смене сегодняшнее у него становится вчерашним, а доля простоя считается заново. У хоста
## на доске — только своя корзина.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "seen", "next", "rolled", "done"]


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
	var basket_c: Vector2i = spot + Vector2i(1, 0)
	var pail_c: Vector2i = spot + Vector2i(2, 0)
	var host_c: Vector2i = spot + Vector2i(4, 0)
	var chest_c: Vector2i = spot + Vector2i(-2, 0)
	for pair in [["Basket", basket_c], ["Pail", pail_c], ["Basket", host_c], ["Chest", chest_c]]:
		MachineBase.place_machine(String(pair[0]), pair[1])
	# Склад клиента (#1292): его сундук с углём — что внутри, клиенту не идёт, а сумму шлёт хост.
	var store: Chest = World.machines.get(chest_c) as Chest
	if store != null:
		store.owner_uid = WormPets.uid_of(p0)
		store.receive_item(IDs.I.COAL, 30)
	var basket: WorkBasket = World.machines.get(basket_c) as WorkBasket
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	var mine: WorkBasket = World.machines.get(host_c) as WorkBasket
	basket.stamp(p0)
	pail.stamp(p0)
	mine.stamp(Game.local_player)
	basket.hire(p0, 0)
	# Доля простоя (#1285): смена давно идёт, без дела — 40 %. Счёт растёт и дальше, но на
	# десятках секунд доля не сдвинется.
	basket._shift_day = Game.day_number
	basket._awake_s = 10000.0
	basket._idle_s = 4000.0
	pail.put(5)
	# Книга клиента: продажа, улов и зарплата (работник берёт рыбку из копилки).
	Farm.note(uid, "stall", 3)
	Farm.note(uid, "fish", 2)
	basket.paid_day = -1
	basket._try_pay()
	var led: Dictionary = Farm.ledger(uid, Game.day_number)
	ok("хост: в книге клиента продажа, улов и зарплата", led["now"] == [3, 0, 2, Balance.WORKER_PAY, 0] and pail.fish == 4,
			str(led))
	var own: Dictionary = FarmBoard.build(Game.local_player)
	var own_rows: Array = _rows(own, "РАБОТНИКИ")
	ok("хост: на своей доске — только своя корзина, без работника клиента", own_rows.size() == 1
			and String(own_rows[0]["name"]) == "Корзина" and _rows(own, "КОПИЛКИ").is_empty(), str(own_rows))
	share_put("plan", {"basket": [basket_c.x, basket_c.y], "pail": [pail_c.x, pail_c.y], "who": basket.worker_name(),
			"now": led["now"]})
	await barrier("plan")
	await barrier("seen", -1, 40.0)

	# --- Новая смена: сегодняшнее становится вчерашним.
	Game.day_number += 1
	Farm.note(uid, "mail", 4)
	await barrier("next")
	await barrier("rolled", -1, 40.0)
	await barrier("done")
	Game.farm.clear()
	share_clear(["plan"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _rows(board: Dictionary, title: String) -> Array:
	for s in board["sections"]:
		if String(s["title"]) == title:
			return s["rows"]
	return []


## Строки работников без строки «Учёба» под ними: у неё нет места в мире.
func _workers(board: Dictionary) -> Array:
	return _rows(board, "РАБОТНИКИ").filter(func(row: Dictionary) -> bool: return (row["cell"] as Vector2i).x >= 0)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("basket"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var basket_c: Vector2i = Vector2i(int(plan["basket"][0]), int(plan["basket"][1]))
	var pail_c: Vector2i = Vector2i(int(plan["pail"][0]), int(plan["pail"][1]))
	var who: String = String(plan["who"])
	var came: bool = await wait_until(func() -> bool:
		var b = World.machines.get(basket_c)
		var p = World.machines.get(pail_c)
		return b is WorkBasket and p is FishPail and (b as WorkBasket).worker > 0 and (p as FishPail).fish == 4, WAIT)
	ok("c0: корзина с работником и копилка пришли клиенту", came)
	var board: Dictionary = FarmBoard.build(player)
	var rows: Array = _workers(board)
	ok("c0: на доске — свой работник, корзины хоста нет", rows.size() == 1 and String(rows[0]["name"]) == "%s · корзина" % who
			and not bool(board["empty"]), str(rows))
	# Доля простоя (#1285) считается у хоста и приходит байтом записи сети места.
	var idle_seen: bool = await wait_until(func() -> bool:
		var b = World.machines.get(basket_c)
		return b is WorkBasket and (b as WorkBasket).idle_share() == 40, WAIT)
	var idle_rows: Array = _workers(FarmBoard.build(player))
	ok("c0: доля простоя пришла от хоста — в числе строки работника", idle_seen and idle_rows.size() == 1
			and String(idle_rows[0]["num"]).ends_with("без дела 40 %"), str(idle_rows))
	# Свои постройки рядом с героем — в зоне интереса: строки свежие, пояснения про бледные нет.
	ok("c0: свои постройки рядом — строки не бледные (аудит § 16)", int(board.get("far", -1)) == 0
			and not rows.is_empty() and not bool(rows[0].get("far", true)), "вдали %d" % int(board.get("far", -1)))
	var pails: Array = _rows(board, "КОПИЛКИ")
	ok("c0: своя копилка — сколько рыбок и на сколько смен", pails.size() == 1
			and String(pails[0]["text"]) == "4 рыбки, на 4 смены", str(pails))
	# Книга рыбок приходит от хоста (раз в две секунды при изменении).
	var want: Array = plan["now"]
	var got: bool = await wait_until(func() -> bool: return _same(Game.farm_led["now"], want), WAIT)
	ok("c0: книга рыбок пришла от хоста", got and int(Game.farm_led["day"]) == Game.day_number, str(Game.farm_led))
	# Склад (#1292): содержимое сундука клиенту не идёт, а сумму по своим сундукам шлёт хост.
	var stocked: bool = await wait_until(func() -> bool:
		var stock_rows: Array = Game.farm_stock.get("rows", [])
		return not stock_rows.is_empty() and int(stock_rows[0][0]) == IDs.I.COAL and int(stock_rows[0][1]) == 30, WAIT)
	var store_rows: Array = _rows(FarmBoard.build(player), "СКЛАД")
	ok("c0: склад пришёл от хоста — на доске «Уголь», 30, строка не бледная", stocked and store_rows.size() == 1
			and String(store_rows[0]["num"]) == "30" and not bool(store_rows[0].get("far", true)), str(store_rows))
	UI.journal.open()
	UI.journal.show_page(JournalPanel.PAGE_FARM)
	var text: String = ""
	for s in UI.journal.board["summary"]:
		text += String(s[0]) + "\n"
	ok("c0: страница «Хозяйство»: книга смены в итоге", UI.journal.page == JournalPanel.PAGE_FARM
			and text.contains("Сегодня: +5 рыбок: прилавок 3, рыбалка 2 · зарплата −%d" % Balance.WORKER_PAY), text)
	await barrier("seen")

	# --- Новая смена.
	await barrier("next", -1, 40.0)
	var rolled: bool = await wait_until(func() -> bool:
		return _same(Game.farm_led["was"], want) and int(Game.farm_led["now"][Farm.LED_MAIL]) == 4, WAIT)
	ok("c0: новая смена — сегодняшнее стало вчерашним, почта привезла рыбки", rolled, str(Game.farm_led))
	var fresh: bool = await wait_until(func() -> bool:
		var b = World.machines.get(basket_c)
		return b is WorkBasket and (b as WorkBasket).idle_share() == -1, WAIT)
	ok("c0: новая смена — доля простоя считается заново, первые секунды её нет", fresh)
	UI.journal.close()
	await barrier("rolled")
	await barrier("done")
	finish()


func _same(a, b) -> bool:
	if not (a is Array) or not (b is Array) or (a as Array).size() != (b as Array).size():
		return false
	for i in (a as Array).size():
		if int(a[i]) != int(b[i]):
			return false
	return true
