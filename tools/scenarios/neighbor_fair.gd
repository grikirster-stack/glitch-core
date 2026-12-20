extends ScenarioBase

const Fair = preload("res://scripts/world/neighbor_fair.gd")


func _act(act: int, target: int = 0) -> bool:
	return Game.fair.command(player, act, target)["ok"]


func _dawn(skipped: bool = false) -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001, skipped)


func _tap(at: Vector2, swipe: bool = false) -> void:
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = at
	mouse.pressed = true
	UI.journal._gui_input(mouse)
	if swipe:
		var drag := InputEventScreenDrag.new()
		drag.position = at
		drag.relative = Vector2(0, -36)
		UI.journal._gui_input(drag)
	mouse.pressed = false
	UI.journal._gui_input(mouse)


func _work_day() -> void:
	var lots: Dictionary = Game.fair.sites.lots
	var lake: Vector2i = lots[Fair.ANGLER]
	var market: Vector2i = lots[Fair.MERCHANT]
	var rod: WorkRod = World.machines[lake + Fair.Sites.ROD]
	var shop: Stall = World.machines[market + Fair.Sites.SHOP]
	var store: Chest = World.machines[market + Fair.Sites.STORE]
	var bank: FishPail = World.machines[lake]
	ok("два отдельных двора, защищённый настил и закрытый склад", lots.size() == 2 and World.is_protected(lake + Vector2i.DOWN)
			and NetLapse.locked(store, player) and not Blast.refusal_pack(market, 3, 0).is_empty())
	Game.time_of_day = 0.3
	ok("рыбак вышел на свой пруд", await wait_until(func() -> bool: return rod.state == Workplace.St.WORK, 4.0),
			str([rod.why, rod.worker, rod.water, bank.fish]))
	var n: int = bank.fish
	for i in 4:
		rod._start_trip()
		rod._midway()
		rod._finish_trip()
	ok("улов из пруда попал в копилку", bank.fish == n + 4, str([bank.fish, n]))
	shop._refresh()
	var basket: WorkBasket = World.machines[market + Fair.Sites.BASKET]
	var ripe: int = basket._ripe_plant()
	ok("корзина нашла свой сад", ripe >= 0 and Game.fair.sites.orchard_at(World.plants[ripe]) == Fair.MERCHANT)
	var apples: int = Stall.chest_count(store, IDs.I.APPLE)
	var order: Dictionary = shop._arrive(IDs.I.APPLE, 3, 5)
	order["st"] = Stall.Cs.WAIT
	ok("продавец отдал яблоки из сада", shop.seller_sell(order) and Stall.chest_count(store, IDs.I.APPLE) == apples - 3)


func _score_math() -> void:
	var matching: bool = true
	for fish in [0, 2, 3, 6, 12]:
		for stall in [0, 2, 3, 6, 9]:
			for mail in [0, 2, 3, 6, 9]:
				for wages in [0, 2, 3, 6, 9, 18, 20]:
					for focus in 3:
						var cash := [fish, stall, mail, wages]
						var surplus: int = mini(fish, 6) + mini(stall, 6) + mini(mail, 6) - wages
						var expected: int = 0
						if surplus > 0:
							expected = surplus * 3 + (6 if int(cash[focus]) >= 3 else 0)
						var more: int = -1
						for added in range(7):
							var income: int = int(cash[focus])
							var gain: int = mini(6, income + added) - mini(6, income)
							if surplus + gain > 0 and income + added >= 3:
								more = added
								break
						var actual: Dictionary = Fair.tally(cash, focus)
						matching = matching and actual["score"] == expected and actual["more"] == more
	ok("прогноз и подсказка проверены на 2625 сочетаниях доходов, зарплат и выбора", matching)
	var capped: Dictionary = Fair.tally([12, 2, 0, 4], 0)
	ok("лимит очков не обрезает реальный остаток", capped == {
			"gross": 14, "net": 10, "counted": 8, "bonus": 6, "score": 18, "more": 0})
	ok("убыточный зачёт, несмотря на остаток рыбок", Fair.tally([8, 0, 0, 6], 0) == {
			"gross": 8, "net": 2, "counted": 6, "bonus": 0, "score": 0, "more": -1})


func _board_has(phrase: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).contains(phrase):
				return true
	return false


func run() -> void:
	Game.rivalry_pilot = false
	var uid: int = WormPets.uid_of(player)
	var journal: JournalPanel = UI.journal
	ok("без согласия учёта нет", Game.fair.view(player).is_empty() and not Game.save_state().has("neighbor_fair"))
	ok("сверх шести рыбок удочки не дают преимущества", Fair.points([6, 0, 0, 1], 0) == Fair.points([99, 0, 0, 1], 0))
	ok("разные дела выгоднее, убыточный двор не получает бонуса", Fair.points([4, 4, 3, 3], 1) == 30
			and Fair.points([3, 0, 0, 3], 0) == 0)
	ok("на равных решает выбор дела, одинаковые дают ничью", Fair.compare(15, 15, 0, 1) == 1
			and Fair.compare(15, 15, 2, 1) == -1 and Fair.compare(15, 15, 2, 0) == 1
			and Fair.compare(15, 15, 0, 0) == 0 and Fair.compare(0, 0, 0, 1) == 0)
	_score_math()
	var first_world: Dictionary = Save.gather().duplicate(true)
	var first_day: int = Game.day_number
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	_tap(journal._block("rivalry_toggle").get_center())
	var me: Dictionary = Game.fair.view(player)
	ok("из журнала записались вместе с двумя соседями", me.get("rows", []).size() == 3 and not me.get("ready", true))
	if me.is_empty():
		journal.close()
		finish()
		return

	ok("в разминке видна выручка, но нет прогноза и сетевого переключателя", _board_has("Разминка до рассвета")
			and not _board_has("Прогноз:") and not _board_has("По согласию обеих сторон")
			and not _act(Fair.Act.RAID_MODE, 1))
	var focus_at := Vector2.INF
	for p in journal.farm_placed():
		var rect: Rect2 = p["rect"]
		if journal.farm_row_at(rect.get_center()).get("action", {}).get("act") == Fair.Act.FOCUS:
			focus_at = rect.get_center()
			ok("достаточно места для касания", rect.size.y >= 44)
	if focus_at != Vector2.INF:
		_tap(focus_at)
		_tap(focus_at, true)
	ok("тап поменял специализацию один раз, смахивание не засчитано", Game.fair.view(player)["next"] == 1)
	journal.show_page(JournalPanel.PAGE_DIARY)
	journal.close()
	player.inv.add(IDs.I.WHEAT, 6)
	var wheat: int = player.inv.count_of(IDs.I.WHEAT)
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	ok("один честный обмен", _act(Fair.Act.TRADE) and not _act(Fair.Act.TRADE)
			and player.inv.count_of(IDs.I.WHEAT) == wheat - 2 and player.inv.count_of(IDs.I.APPLE) == apples + 1)
	ok("выход и вход не обновляют обмен", _act(Fair.Act.LEAVE) and _act(Fair.Act.JOIN) and not _act(Fair.Act.TRADE))
	ok("самому себе вызов не отправить", not _act(Fair.Act.INVITE, Game.fair.view(player)["id"]))
	ok("сосед ждёт подтверждения", _act(Fair.Act.INVITE, 1) and not _act(Fair.Act.ACCEPT, 2)
			and _act(Fair.Act.ACCEPT, 1))
	Game.fair.record(uid, "fish", 5)
	_dawn()
	ok("разминка не идёт в зачёт, во вражде нет обмена", Game.fair.view(player)["history"].is_empty() and not _act(Fair.Act.TRADE))
	await _work_day()
	Farm.note(uid, "fish", 7)
	ok("ручной улов проходит мимо ярмарки", Game.fair.view(player)["cash"][0] == 0)
	var st: Dictionary = Mail.state(uid)
	st["away"] = true
	st["due"] = 6
	st["till"] = Balance.MAIL_TILL - 3
	st["day"] = Game.day_number - 1
	Mail.dawn(uid, Game.day_number, [])
	Mail.dawn(uid, Game.day_number, [])
	ok("почта учитывает место в кассе ровно один раз", Game.fair.view(player)["cash"][2] == 3)
	Game.fair.record(uid, "fish", 6)
	Game.fair.record(uid, "stall", 4)
	Farm.note(uid, "pay", 2)

	ok("журнал: выплачено 11 рыбок после зарплат, прогноз 39 очков", _board_has("Остаток: +11")
			and _board_has("Прогноз: 39 очк.") and _board_has("в зачёт 13 из 13"))
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	var before: Dictionary = Game.fair.view(player)
	ok("мир с дворами загрузился", Save.apply(saved) and Game.fair.sites.lots.size() == 2)
	ok("оба адреса остались на карте", Game.fair.sites.lots == saved["game"]["fair_sites"])
	ok("после загрузки сохраняются выплаты, вражда и соседи", Game.fair.view(player) == before)
	_dawn()
	me = Game.fair.view(player)
	ok("первая победа, ботам начислены очки", me.get("history") == [39] and me["wins"] == 1
			and me["rows"][0]["history"][0] > 0 and me["rows"][1]["history"][0] > 0, str(me))
	Game.fair.dawn(Game.day_number)
	_dawn(true)
	ok("повторный и пропущенный рассвет не меняют счёт", Game.fair.view(player).get("history") == [39])
	Game.fair.record(uid, "fish", 6)
	Game.fair.record(uid, "mail", 6)
	_dawn()
	me = Game.fair.view(player)
	ok("победа 2–0, флажок и открытый обмен", me.get("result") == Fair.Result.WON and me["flags"] == 1 and _act(Fair.Act.TRADE))
	ok("со вторым ботом можно помириться", _act(Fair.Act.INVITE, 2) and _act(Fair.Act.ACCEPT, 2)
			and _act(Fair.Act.PEACE, 2) and not _act(Fair.Act.INVITE, 2))
	_dawn()
	_dawn()
	ok("в таблице только последние три смены", Game.fair.view(player).get("history") == [42, 0, 0])
	ok("вызов истекает на рассвете", _act(Fair.Act.INVITE, 1))
	_dawn()
	ok("просроченный ответ не действует и не записывает мир", not _act(Fair.Act.ACCEPT, 1)
			and Game.fair.view(player)["result"] == Fair.Result.NONE)
	var corrupt := Fair.new()
	corrupt.restore({"yards": [1, 2, 3], "day": Game.day_number, "stock": 1.0, "apples": 0, "shipment": 0})
	ok("испорченные данные не зачисляют игрока", corrupt.view(player).is_empty())
	var old: Dictionary = Game.fair.save_state()
	for yard in old["yards"]:
		yard.erase("raid_mode")
	first_world["game"]["neighbor_fair"] = {"yards": old["yards"], "day": first_day,
			"traded": false, "invited": true, "stock": 6.0, "apples": 2, "shipment": 1}
	ok("в старой одиночной ярмарке появились дворы и сохранился флаг", Save.apply(first_world)
			and Game.fair.sites.lots.size() == 2 and Game.fair.view(player).get("flags") == 1
			and Game.fair.view(player).get("raid_mode") == Fair.RaidMode.SAFE)
	_act(Fair.Act.LEAVE)
	finish()
