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
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	_tap(journal._block("rivalry_toggle").get_center())
	var me: Dictionary = Game.fair.view(player)
	ok("из журнала записались вместе с двумя соседями", me.get("rows", []).size() == 3 and not me.get("ready", true))
	if me.is_empty():
		journal.close()
		finish()
		return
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
	var saved: Dictionary = Game.save_state()
	var before: Dictionary = Game.fair.view(player)
	Game.fair = Fair.new()
	Game.fair.restore(saved.get("neighbor_fair"))
	ok("после загрузки сохраняются выплаты, вражда и соседи", Game.fair.view(player) == before)
	_dawn()
	me = Game.fair.view(player)
	ok("первая победа, ботам начислены очки", me.get("history") == [39] and me["wins"] == 1
			and me["rows"][0]["history"][0] > 0 and me["rows"][1]["history"][0] > 0)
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
	ok("просроченный ответ не действует", not _act(Fair.Act.ACCEPT, 1))
	var corrupt := Fair.new()
	corrupt.restore({"yards": [1, 2, 3], "day": Game.day_number, "stock": 1.0, "apples": 0, "shipment": 0})
	ok("испорченные данные не зачисляют игрока", corrupt.view(player).is_empty())
	_act(Fair.Act.LEAVE)
	finish()
