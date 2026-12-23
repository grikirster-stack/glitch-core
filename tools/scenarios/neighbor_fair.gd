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
	# Плод сада — тот, что растёт в краю (--scenario-biome): в Снегу и Горах шишки, в Грибном лесу грибы.
	var fruit: int = Biomes.local_item(World.biome, IDs.I.APPLE)
	var apples: int = Stall.chest_count(store, fruit)
	var order: Dictionary = shop._arrive(fruit, 3, 5)
	order["st"] = Stall.Cs.WAIT
	ok("продавец отдал яблоки из сада", shop.seller_sell(order) and Stall.chest_count(store, fruit) == apples - 3)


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
						# Автоматика (ADR-036): второй раз за смену — +3, но только при плюсе.
						matching = matching and Fair.points(cash + [1], focus) == expected \
								and Fair.points(cash + [2], focus) == expected + (3 if surplus > 0 else 0)
	ok("прогноз и подсказка проверены на 2625 сочетаниях доходов, зарплат и выбора", matching)
	var capped: Dictionary = Fair.tally([12, 2, 0, 4], 0)
	ok("лимит очков не обрезает реальный остаток", capped == {
			"gross": 14, "net": 10, "counted": 8, "bonus": 6, "light": 0, "score": 18, "more": 0})
	ok("убыточный зачёт, несмотря на остаток рыбок", Fair.tally([8, 0, 0, 6], 0) == {
			"gross": 8, "net": 2, "counted": 6, "bonus": 0, "light": 0, "score": 0, "more": -1})


func _rank_math() -> void:
	var windows: Array = [[], [0], [12], [60], [0, 0], [12, 18], [36, 59], [60, 60],
			[12, 18, 18], [60, 12, 12], [0, 60, 60], [60, 60, 60]]
	var matching: bool = true
	for history in windows:
		for rival in range(61):
			var before: Array = history.duplicate()
			if before.size() == 3:
				before.pop_front()
			var sum: int = 0
			for score in before:
				sum += int(score)
			var need: int = 0
			while roundi(float(sum + need) / float(before.size() + 1)) <= rival:
				need += 1
			matching = matching and Fair.shift_goal(history, rival) == need
	ok("порог обгона совпал с перебором: 12 окон и все 61 оценки соперника", matching)
	ok("падает старая смена, ничья не считается обгоном", Fair.with_shift([12, 18, 18], 26) == [18, 18, 26]
			and Fair.rating([18, 18, 25]) == 20 and Fair.shift_goal([12, 18, 18], 20) == 26)
	var cap: Array[Dictionary] = FarmBoard._fair_ranks({"id": 5, "rows": [
			_rank_entry(3, []), _rank_entry(4, [9]), _rank_entry(5, [0]), _rank_entry(6, [9])]})
	ok("разминка идёт после сыгранной нулевой смены и не занимает место", cap[0]["place"] == 1
			and cap[1]["place"] == 1 and cap[2]["id"] == 5 and cap[2]["place"] == 3
			and cap[3]["id"] == 3 and cap[3]["place"] == 0)
	# Ник соперника — как в строках налёта и вражды; номер двора — только у одинаковых ников.
	var names: Dictionary = {}
	for entry in FarmBoard._fair_ranks({"id": 5, "rows": [_rank_entry(3, [9], "Аня"), _rank_entry(4, [9], "Вера"),
			_rank_entry(6, [9], "Вера"), _rank_entry(5, [9], "Тим")]}):
		names[int(entry["id"])] = String(entry["name"])
	ok("в таблице ник соперника без номера двора, номер — только у одинаковых ников", names.get(3) == "Аня"
			and names.get(4) == "Вера #4" and names.get(6) == "Вера #6" and names.get(5) == Tr.s("Ты"), str(names))


func _rank_entry(id: int, history: Array, nick: String = "Кот") -> Dictionary:
	return {"id": id, "history": history, "nick": nick, "busy": false, "away": false,
			"bank": Vector2i(-1, -1), "last_focus": 3}


func _rank_plan() -> void:
	var matching: bool = true
	var tried: int = 0
	for pond in [0, 2, 4, 9]:
		for shop in [0, 2, 4, 9]:
			for mail in [0, 2, 4, 9]:
				for wages in [0, 2, 5, 12, 18]:
					for focus in 3:
						matching = _check_plan([pond, shop, mail, wages], focus) and matching
						matching = _check_plan([pond, shop, mail, wages, 2], focus) and matching
						tried += 18
	ok("минимум рыбок проверен полным перебором: %d запросов" % tried, matching)
	ok("с учётом потолка нужны обе линии, а предел в 60 очков не перепрыгнуть",
			Fair.catchup_plan([4, 2, 0, 2], 0, 26) == [2, 1, 0]
			and Fair.catchup_plan([6, 3, 0, 2], 0, 26) == [0, 0, 0]
			and Fair.catchup_plan([6, 6, 6, 0], 0, 61).is_empty())


func _check_plan(cash: Array, focus: int) -> bool:
	var room := [maxi(0, 6 - int(cash[0])), maxi(0, 6 - int(cash[1])), maxi(0, 6 - int(cash[2]))]
	var goals := [0, 1, 6, 8, 19, 26, 43, 60, 61]
	var best: Array = []
	best.resize(goals.size())
	best.fill(19)
	for a in range(int(room[0]) + 1):
		for b in range(int(room[1]) + 1):
			for c in range(int(room[2]) + 1):
				var score: int = Fair.points([cash[0] + a, cash[1] + b, cash[2] + c, cash[3]] + cash.slice(4), focus)
				for i in goals.size():
					if score >= int(goals[i]):
						best[i] = mini(int(best[i]), a + b + c)
	for i in goals.size():
		var plan: Array = Fair.catchup_plan(cash, focus, goals[i])
		if plan.is_empty():
			if int(best[i]) != 19:
				return false
			continue
		var after: Array = cash.duplicate()
		var size: int = 0
		for lane in 3:
			if int(plan[lane]) < 0 or int(plan[lane]) > int(room[lane]):
				return false
			after[lane] += plan[lane]
			size += int(plan[lane])
		if size != int(best[i]) or Fair.points(after, focus) < int(goals[i]):
			return false
	return true


func _round_math() -> void:
	var matching: bool = true
	var tried: int = 0
	for pond in [0, 2, 4, 9]:
		for shop in [0, 2, 4, 9]:
			for mail in [0, 2, 4, 9]:
				for wages in [0, 2, 6, 18]:
					for focus in 3:
						for lane_mask in range(Fair.ALL_LANES + 1):
							matching = _check_round_plan([pond, shop, mail, wages], focus, lane_mask) and matching
							matching = _check_round_plan([pond, shop, mail, wages, 2], focus, lane_mask) and matching
							tried += 96
	ok("планы победы и удержания совпали с перебором по всем наборам дел: %d запросов" % tried, matching)
	var cash := [4, 2, 0, 2]
	ok("пруд экономит рыбку против прилавка, но не против почты",
			Fair.round_plan(cash, 0, 21, 1) == {"added": [1, 0, 0], "tie": true}
			and Fair.round_plan(cash, 0, 21, 2) == {"added": [2, 0, 0], "tie": false}
			and cash == [4, 2, 0, 2])
	ok("победа по очкам предпочтительнее за ту же цену; нулевой день надо обыграть",
			Fair.round_plan([6, 6, 6, 1], 0, 56, 1) == {"added": [0, 0, 0], "tie": false}
			and Fair.round_plan([0, 0, 0, 0], 0, 0, 1) == {"added": [1, 0, 0], "tie": false})
	ok("ничья без своего бонуса или прежнего бонуса соперника не выигрывает раунд",
			Fair.round_plan([2, 6, 6, 0], 0, 42, 1) == {"added": [1, 0, 0], "tie": false}
			and Fair.round_plan([6, 6, 6, 0], 0, 60, 3)["added"].is_empty())
	ok("бонус уже выплаченного пруда действует даже без новых уловов, но не появляется из ничего",
			Fair.round_plan(cash, 0, 21, 1, Fair.STALL_LANE) == {"added": [0, 1, 0], "tie": true}
			and Fair.round_plan([2, 2, 0, 1], 0, 12, 1, Fair.STALL_LANE) == {"added": [0, 2, 0], "tie": false})
	ok("удержание экономит рыбку, но равные очки с проигрышем бонуса не удержат раунд",
			Fair.round_plan(cash, 0, 21, 0, Fair.ALL_LANES, true)["added"] == [1, 0, 0]
			and Fair.round_plan(cash, 0, 21, 0)["added"] == [2, 0, 0]
			and Fair.round_plan(cash, 0, 21, 2, Fair.ALL_LANES, true)["added"] == [2, 0, 0])
	ok("на равной ставке потолок можно удержать; ноль и ноль дают ничью без дохода",
			Fair.round_plan([6, 6, 6, 0], 0, 60, 0, 0, true)["added"] == [0, 0, 0]
			and Fair.round_plan([6, 6, 6, 0], 0, 60, 2, Fair.ALL_LANES, true)["added"].is_empty()
			and Fair.round_plan([0, 0, 0, 0], 0, 0, 0, 0, true)["added"] == [0, 0, 0])

	var mail_mix := [4, 2, 0, 2]
	ok("одна заработанная рыбка почты сокращает новый план с трёх рыбок продавца до двух",
			Fair.round_plan_with_mail(mail_mix, 0, 24, 2, Fair.STALL_LANE, false, 0)["added"] == [0, 3, 0]
			and Fair.round_plan_with_mail(mail_mix, 0, 24, 2, Fair.STALL_LANE, false, 1)
			== {"added": [0, 2, 0], "tie": false, "mail": 1} and mail_mix == [4, 2, 0, 2])
	ok("из остатка засчитывается только место до потолка, лишний сбор не рекомендуем",
			Fair.round_plan_with_mail([6, 6, 5, 0], 0, 57, 2, 0, false, 20)
			== {"added": [0, 0, 0], "tie": false, "mail": 1}
			and not Fair.round_plan_with_mail([6, 6, 6, 0], 0, 60, 2, 0, false, 20).has("mail")
			and not Fair.round_plan_with_mail([6, 6, 5, 0], 0, 54, 2, 0, false, 20).has("mail"))
	ok("почта может удержать победу ничьей, но не обещает победу в равном раунде",
			Fair.round_plan_with_mail(mail_mix, 0, 21, 0, 0, true, 1)
			== {"added": [0, 0, 0], "tie": false, "mail": 1}
			and Fair.round_plan_with_mail(mail_mix, 0, 21, 0, 0, false, 1)["added"].is_empty())


func _check_round_plan(cash: Array, focus: int, lane_mask: int) -> bool:
	var room := [maxi(0, 6 - int(cash[0])), maxi(0, 6 - int(cash[1])), maxi(0, 6 - int(cash[2]))]
	for lane in 3:
		if not (lane_mask & (1 << lane)):
			room[lane] = 0
	var unreachable: int = 19
	var cheapest := PackedInt32Array()
	cheapest.resize(Fair.MAX_POINTS + 1)
	cheapest.fill(unreachable)
	var with_bonus: PackedInt32Array = cheapest.duplicate()
	var without_bonus: PackedInt32Array = cheapest.duplicate()
	for a in range(int(room[0]) + 1):
		for b in range(int(room[1]) + 1):
			for c in range(int(room[2]) + 1):
				var payouts: Array = [cash[0] + a, cash[1] + b, cash[2] + c]
				var surplus: int = mini(6, payouts[0]) + mini(6, payouts[1]) + mini(6, payouts[2]) - int(cash[3])
				var bonus: bool = surplus > 0 and int(payouts[focus]) >= 3
				var score: int = 3 * maxi(0, surplus) + (6 if bonus else 0) + (3 if surplus > 0 and cash.size() > 4 else 0)
				cheapest[score] = mini(cheapest[score], a + b + c)
				if bonus:
					with_bonus[score] = mini(with_bonus[score], a + b + c)
				else:
					without_bonus[score] = mini(without_bonus[score], a + b + c)
	for score in range(Fair.MAX_POINTS - 1, -1, -1):
		cheapest[score] = mini(cheapest[score], cheapest[score + 1])
	for rival_score in [0, 9, 15, 21, 45, 60]:
		var strict_cost: int = cheapest[rival_score + 1]
		for rival_focus in 4:
			var can_tie: bool = rival_score > 0 and [1, 2, 0][focus] == rival_focus
			var tie_cost: int = with_bonus[rival_score] if can_tie else unreachable
			var hold_cost: int = without_bonus[rival_score]
			if rival_focus == 3 or rival_focus == focus:
				hold_cost = mini(hold_cost, with_bonus[rival_score])
			for draw_enough in [false, true]:
				var best: int = mini(strict_cost, tie_cost)
				if draw_enough:
					best = mini(best, hold_cost)
				var actual: Dictionary = Fair.round_plan(cash, focus, rival_score, rival_focus, lane_mask, draw_enough)
				if not draw_enough and actual["tie"] != (tie_cost < strict_cost):
					return false
				var plan: Array = actual["added"]
				if plan.is_empty():
					if best != unreachable:
						return false
					continue
				var total: int = 0
				var after: Array = cash.duplicate()
				for lane in 3:
					if int(plan[lane]) < 0 or int(plan[lane]) > int(room[lane]):
						return false
					after[lane] += plan[lane]
					total += plan[lane]
				var scored: Dictionary = Fair.tally(after, focus)
				var lane: int = focus if int(scored["bonus"]) > 0 else 3
				var result: int = Fair.compare(scored["score"], rival_score, lane, rival_focus)
				if total != best or result < (0 if draw_enough else 1):
					return false
				if actual["tie"] != (result == 1 and int(scored["score"]) == rival_score):
					return false
	return true


func _rank_journal(journal: JournalPanel, uid: int) -> void:
	var saved: Dictionary = Game.fair.save_state()
	var fixture: Dictionary = saved.duplicate(true)
	for yard in fixture["yards"]:
		var id: int = yard["id"]
		yard["history"] = [20, 20] if id == Fair.ANGLER else [0] if id == Fair.MERCHANT else [12, 18, 18]
		yard["cash"] = [0, 0, 0, 0]
		yard["focus"] = 0
	Game.fair.restore(fixture)
	Game.fair.record(uid, "fish", 4)
	Game.fair.record(uid, "stall", 2)
	Farm.note(uid, "pay", 2)
	ok("видно своё второе место и две линии для обгона", _board_has("Ты · Место 2")
			and _board_has("До обгона ещё рыбки: Пруд +2, Прилавок +1."))
	_rank_phone(journal)
	Game.fair.record(uid, "fish", 2)
	Game.fair.record(uid, "stall", 1)
	ok("выплаты обновили прогноз, но ещё не место", _board_has("Ты · Место 2")
			and _board_has("Сейчас хватит для обгона: 21 очк."))
	_dawn()
	ok("только рассвет меняет место и снимает подсказку об обгоне", _board_has("Ты · Место 1")
			and Game.fair.view(player)["history"] == [18, 18, 27] and not _board_has("До обгона ещё рыбки:"))
	# Новый день нужен и для дальнейшей проверки старого сейва.
	saved["day"] = Game.day_number
	Game.fair.restore(saved)


func _rank_phone(journal: JournalPanel) -> void:
	var missing: PackedStringArray = _phone_hints(journal, func() -> Array:
		return ["%s +2, %s +1" % [Tr.s("Пруд"), Tr.s("Прилавок")]])
	ok("рыбки для обгона целиком видны на телефоне при 150 %: шесть языков, два положения",
			missing.is_empty(), ", ".join(missing))


func _phone_hints(journal: JournalPanel, captions: Callable, allow_routes: bool = false) -> PackedStringArray:
	var previous_language: String = Tr.language()
	var previous_touch: bool = UI.touch_on
	var previous_canvas: Vector2 = UI.force_canvas
	var previous_scale: float = UI.ui_scale
	var previous_page: String = journal.page
	var failures: PackedStringArray = []
	UI.touch_on = true
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for screen in [Vector2(1600, 720), Vector2(720, 1600)]:
		UI.force_canvas = screen
		UI.ui_scale = 1.5
		for language in Tr.languages():
			Tr.set_language(language, false)
			journal.refresh_board()
			for caption in captions.call():
				if not _hint_fits(journal, caption, allow_routes):
					failures.append("%s, %s: %s" % [str(screen), language, caption])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.show_page(previous_page)
	journal.close()
	return failures


func _fair_dawn() -> void:
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _round_journal(journal: JournalPanel, uid: int) -> void:
	var saved: Dictionary = Game.fair.save_state()
	var fixture: Dictionary = saved.duplicate(true)
	fixture["invited"] = []
	for yard in fixture["yards"]:
		var id: int = yard["id"]
		yard["history"] = [] if id == Fair.ANGLER else [33] if id == Fair.MERCHANT else [12]
		yard["cash"] = [0, 0, 0, 0]
		yard["focus"] = 1 if id == Fair.ANGLER else 0
		yard["next"] = yard["focus"]
		yard["ready"] = id != Fair.ANGLER
	Game.fair.restore(fixture)
	ok("до старта дуэли в журнале только время начала", _act(Fair.Act.INVITE, Fair.ANGLER)
			and _act(Fair.Act.ACCEPT, Fair.ANGLER) and _board_has("раунд начнётся на рассвете")
			and not _board_has("Ориентир раунда:"))
	_fair_dawn()
	ok("без прошлой смены соперника журнал не выдаёт ноль за его результат",
			_board_has("Ориентир появится после первой сыгранной смены соперника.")
			and not _board_has("Ориентир раунда:") and not _board_has("До обгона ещё рыбки:"))
	var snow: int = Fair.Sites.FISHER_UID
	Game.fair.record(snow, "stall", 5)
	Game.fair.record(uid, "fish", 4)
	Farm.note(uid, "pay", 1)
	_fair_dawn()
	Game.fair.record(uid, "fish", 4)
	Game.fair.record(uid, "stall", 2)
	Farm.note(uid, "pay", 2)
	ok("после поражения в раунде виден путь отыграться: одна рыбка и бонус пруда",
			_board_has("победы 0–1") and _board_has("Ориентир раунда: 21 очк.")
			and _board_has("Для раунда ещё рыбки: Пруд +1.") and _board_has("решит бонус дела «Пруд»")
			and _board_has("Пока это цель на бумаге:") and not _board_has("До обгона ещё рыбки:") and not _board_has("за смену не обогнать"))
	var missing: PackedStringArray = _phone_hints(journal, func() -> Array:
		return [Tr.s("Ориентир раунда: %d очк. соперника в прошлую смену.") % 21,
				Tr.s("Для раунда ещё рыбки: %s. При тех же зарплатах.") % ("%s +1" % Tr.s("Пруд")),
				Tr.s("При равных очках решит бонус дела «%s», если у соперника останется прежнее дело и бонус.") % Tr.s("Пруд")])
	ok("ориентир и условие раунда помещаются на телефоне при 150 % на шести языках",
			missing.is_empty(), ", ".join(missing))
	Game.fair.record(snow, "stall", 5)
	ok("текущая выручка соперника не меняет подсказку", _board_has("Ориентир раунда: 21 очк.")
			and _board_has("Для раунда ещё рыбки: Пруд +1."))
	Game.fair.record(uid, "fish", 1)
	ok("прогноз обновился, раунд ещё не засчитан", _board_has("Сейчас хватит, если соперник повторит")
			and _board_has("победы 0–1"))
	_fair_dawn()
	ok("при счёте 21–21 бонус пруда сравнял победы", _board_has("победы 1–1")
			and Game.fair.view(player)["history"].back() == 21)
	ok("при счёте 1–1 последняя победа даст флажок", _board_has("Решающая смена: победа в раунде принесёт флажок."))
	Game.fair.record(snow, "stall", 5)
	_fair_dawn()
	ok("поражение завершает только дуэль, снова есть торговля и ориентир рейтинга",
			Game.fair.view(player)["result"] == Fair.Result.LOST and _board_has("Поражение · победы 1–2")
			and not _board_has("Ориентир раунда:") and _board_has("Своими делами за одну смену не обогнать") and _act(Fair.Act.TRADE))
	# Прилавка и почты у двора нет — их рыбок журнал не обещает. Пришли с них рыбки — дела свои.
	Game.fair.record(uid, "stall", 1)
	Game.fair.record(uid, "mail", 1)
	ok("рыбки пришли и с прилавка, и с почты — «До обгона» считает все три дела", _board_has("До обгона ещё рыбки:")
			and not _board_has("Своими делами за одну смену не обогнать"))
	saved["day"] = Game.day_number
	Game.fair.restore(saved)


## Игрок отстаёт на три очка. У него есть прилавок, но рыбу с пруда больше не достать.
func _round_routes(journal: JournalPanel, uid: int) -> void:
	var saved: Dictionary = Game.fair.save_state()
	var saved_farm: Dictionary = Farm.state(uid).duplicate(true)
	var fixture: Dictionary = saved.duplicate(true)
	for yard in fixture["yards"]:
		if int(yard["id"]) == Fair.ANGLER:
			yard["history"] = [21]
			yard["last_focus"] = 2
			yard["focus"] = 2
			yard["ready"] = true
			yard["cash"] = [0, 0, 5, 0]
		elif int(yard["id"]) > Fair.MERCHANT:
			yard["phase"] = Fair.Phase.PLAY
			yard["target"] = Fair.ANGLER
			yard["ready"] = true
			yard["focus"] = 0
			yard["rounds"] = 0
			yard["wins"] = 0
			yard["losses"] = 0
			yard["result"] = Fair.Result.NONE
			yard["cash"] = [4, 2, 0, 2]
	Game.fair.restore(fixture)
	var cell: Vector2i = World.beacon_cell + Vector2i(10, -2)
	var shop: Stall = put_machine("Stall", cell, 0) as Stall
	var box: Chest = put_machine("Chest", cell + Vector2i.RIGHT, 0) as Chest
	var rod: WorkRod = put_machine("Rod", cell + Vector2i(-2, 0), 0) as WorkRod
	var pad: MailPad = put_machine("Mail", cell + Vector2i(3, 0), 0) as MailPad
	var bank: FishPail = put_machine("Pail", cell + Vector2i.LEFT, 0) as FishPail
	if shop == null or box == null or rod == null or pad == null or bank == null:
		Game.fair.restore(saved)
		return
	Game.farm[uid] = Farm.fresh()
	bank.stamp(player)
	shop.stamp(player)
	rod.stamp(player)
	pad.stamp(player)
	shop.why = Stall.Why.OPEN
	pad.why = MailPad.Why.READY
	var old_time: float = Game.time_of_day
	Game.time_of_day = 0.35
	shop.has_chest = false
	ok("без сундука и продавца прилавок не выдаётся за доступный источник очков",
			_board_has("Пока это цель на бумаге:")
			and _board_has("Поставь сундук у прилавка. Продажи из лап не считаются."))
	shop.has_chest = true
	ok("с сундуком прилавок даёт очки и без продавца: покупатель берёт товар сам",
			_board_has("Для раунда ещё рыбки: Прилавок +2.") and not _board_has("Пока это цель на бумаге:"))
	shop.has_chest = false
	_check_pond_plan(rod, bank, shop)
	# Один оплаченный котик может перейти с пустого пруда в лавку — второго нанимать не надо.
	rod.hire(player, 1)
	ok("учтён оплаченный работник, который может прийти на соседний прилавок",
			_board_has("Для раунда ещё рыбки: Прилавок +2.") and not _board_has("Пока это цель на бумаге:"))
	rod.dismiss()
	shop.seller.hire(player, 0)
	shop.seller.paid_day = Game.day_number - 1
	var wage_tip: String = "Положи рыбок в копилку на смену."
	var help_hidden: bool = Game.help_hidden
	Game.help_hidden = true
	ok("вчерашний продавец ещё не даёт новую выручку, тап ведёт к копилке для зарплаты",
			_board_has("Пока это цель на бумаге:") and _tap_fair_route(journal, wage_tip, bank.cell))
	ok("до выплаты журнал сохраняет 18 очков", _board_has("Прогноз: 18 очк.") and Farm.wages_on(uid, Game.day_number) == 0)
	bank.put(Balance.WORKER_PAY)
	shop.seller._try_pay()
	var shop_tip: String = "В раунд идут продажи из сундука. Проверь товар у прилавка."
	var missing: PackedStringArray = _phone_hints(journal, func() -> Array:
		return ["%s +3" % Tr.s("Прилавок")])
	ok("одна зарплата дала рабочий путь через прилавок: теперь нужны три рыбки вместо двух",
			bank.fish == 0 and Farm.wages_on(uid, Game.day_number) == Balance.WORKER_PAY and _board_has("Прогноз: 15 очк.")
			and _board_has("Для раунда ещё рыбки: Прилавок +3.") and not _board_has("Пока это цель на бумаге:"))
	ok("новый план помещается на телефоне в шести языках", missing.is_empty(), ", ".join(missing))
	ok("нажатие на совет ведёт к настоящему прилавку", _tap_fair_route(journal, shop_tip, cell))
	_check_client_seller(shop)
	Game.help_hidden = help_hidden
	Game.time_of_day = Balance.NIGHT_START + 0.01
	ok("даже с прошлого оплаченного состояния на ночь новая выручка не планируется",
			_board_has("Пока это цель на бумаге:") and _board_has("До рассвета рыбак и продавец спят."))
	Game.time_of_day = 0.35
	shop.why = Stall.Why.DONE
	ok("без покупателей и улова осталась только цель на бумаге", _board_has("Пока это цель на бумаге:")
			and _board_has("Для раунда ещё рыбки: Пруд +2, Прилавок +1."))
	# По умолчанию сценарии не начисляют рыбки в кошелёк профиля.
	var fish_in_scenario: bool = Game.fish_in_scenario
	Game.fish_in_scenario = true
	var wallet: int = Game.wallet()
	Workplace.stow(box, IDs.I.APPLE, 1)
	var hand: Dictionary = shop._arrive(IDs.I.APPLE, 1, 2)
	if player.inv.count_of(IDs.I.APPLE) == 0:
		player.inv.add(IDs.I.APPLE, 1)
	shop.interact(player)
	ok("сделка из лап оплачена, но в зачёт не попала", int(hand["pay"]) == 2
			and Game.wallet() == wallet + 2 and Game.fair.view(player)["cash"][1] == 2)
	var order: Dictionary = shop._arrive(IDs.I.APPLE, 1, 3)
	ok("последний покупатель в очереди всё ещё может дать очки", _board_has("Для раунда ещё рыбки: Прилавок +3."))
	order["st"] = Stall.Cs.WAIT
	shop.seller._start_trip()
	shop.seller._finish_trip()
	Game.fish_in_scenario = fish_in_scenario
	var result: Dictionary = Game.fair.view(player)
	ok("выплата продавца дала 24 очка вместо 15, но раунд не закрыт", int(order["pay"]) == 3
			and bank.fish == 3 and result["cash"][1] == 5 and _board_has("Прогноз: 24 очк.")
			and _board_has("Сейчас хватит, если соперник повторит") and result["rounds"] == 0,
			str([order["pay"], result["cash"], result["rounds"]]))
	_fair_dawn()
	result = Game.fair.view(player)
	ok("выручка с прилавка выиграла раунд 24–21 только на рассвете", result["wins"] == 1
			and result["rounds"] == 1 and result["history"].back() == 24 and _board_has("Ориентир раунда: 21 очк."))
	# Пруд и прилавок уже упёрлись в зачётный потолок. Почта может перевесить тай-брейк.
	fixture["day"] = Game.day_number
	for yard in fixture["yards"]:
		if int(yard["id"]) == Fair.ANGLER:
			yard["history"] = [42]
			yard["cash"] = [6, 0, 6, 0]
		elif int(yard["id"]) > Fair.MERCHANT:
			yard["cash"] = [6, 6, 0, 0]
	Game.fair.restore(fixture)
	Game.farm[uid] = Farm.fresh()
	var mail: Dictionary = Mail.state(uid)
	mail["day"] = Game.day_number - 1
	mail["away"] = true
	mail["due"] = 1
	mail["till"] = Balance.MAIL_TILL
	mail["barter_waiting"] = 2
	var mail_tip: String = "Новые посылки оплатят не в эту смену."
	var pickup_tip: String = "Забери рыбок из ящика: до 1 за вернувшиеся рейсы пойдут в зачёт."
	ok("рейс в пути и доплата другого мира не появляются в доступной выручке",
			_board_has("Пока это цель на бумаге:") and _board_has("Для раунда ещё рыбки: Почта +1.")
			and _board_has(mail_tip) and not _board_has(pickup_tip) and not Game.fair.view(player).has("mail_waiting"))
	missing = _phone_hints(journal, func() -> Array:
		return [Tr.s("Пока это цель на бумаге: доступной выручки не хватает."), "%s +1" % Tr.s("Почта", "farm_mail")])
	ok("предел доступной выручки виден на телефоне на шести языках", missing.is_empty(), ", ".join(missing))
	Game.time_of_day = Balance.NIGHT_START + 0.01
	var arrival: Dictionary = Mail.dawn(uid, Game.day_number, [box])
	ok("даже ночью журнал ведёт за вернувшейся почтой, до выдачи остаются 42 очка",
			int(arrival["back"]) == 1 and int(arrival["waiting"]) == 1 and _board_has(pickup_tip)
			and _board_has("После выдачи рыбок хватит, если соперник повторит очки и бонус.")
			and _board_has("Прогноз: 42 очк.") and Game.fair.view(player)["cash"][2] == 0
			and not _board_has("Пока это цель на бумаге:"))
	pad.why = MailPad.Why.SPARE
	ok("нерабочая площадка не даёт маршрута за отложенной оплатой", not _board_has(pickup_tip)
			and _board_has("Пока это цель на бумаге:"))
	pad.why = MailPad.Why.READY
	missing = _phone_hints(journal, func() -> Array:
		return [Tr.s("Забери рыбок из ящика: до %d за вернувшиеся рейсы пойдут в зачёт.") % 1,
				Tr.s("После выдачи рыбок хватит, если соперник повторит очки и бонус.")], true)
	ok("новый маршрут и условие видны на телефоне при 150 % в двух положениях на шести языках",
			missing.is_empty(), ", ".join(missing))
	Game.help_hidden = true
	ok("тап по почтовому совету ведёт к своей ракете", _tap_fair_route(journal, pickup_tip, pad.cell))
	Game.help_hidden = help_hidden
	var conserved: int = int(mail["till"]) + int(mail["waiting"]) + int(mail["barter_waiting"])
	pad.interact(player)
	ok("сбор освободил ящик: зачислен рейс, доплата хранится отдельно от счёта, раунд ещё не закрыт",
			conserved == Balance.MAIL_TILL + int(mail["till"]) and int(mail["till"]) == 3
			and Game.fair.view(player)["cash"][2] == 1 and Game.fair.view(player)["rounds"] == 0
			and _board_has("Прогноз: 45 очк.") and _board_has("Сейчас хватит, если соперник повторит")
			and not _board_has(pickup_tip))
	pad.interact(player)
	ok("повторный сбор не удваивает зачёт", int(mail["till"]) == 0 and Game.fair.view(player)["cash"][2] == 1)
	_fair_dawn()
	result = Game.fair.view(player)
	ok("на рассвете вернувшаяся оплата принесла победу 45–42 без новых продаж или улова",
			result["wins"] == 1 and result["rounds"] == 1 and result["history"].back() == 45)
	saved["day"] = Game.day_number
	Game.fair.restore(saved)
	Game.farm[uid] = saved_farm
	for machine in [shop, box, rod, pad, bank]:
		remove_machine(machine.cell)
	Game.time_of_day = old_time


## Те же показания пруда, что приходят в журнал после _look или снимка хоста.
func _check_pond_plan(rod: WorkRod, bank: FishPail, shop: Stall) -> void:
	var old: Array = [rod.water, rod.fish_n, rod.fish_cap]
	var shop_status: int = shop.why
	rod.water = Vector2i.LEFT
	rod.fish_n = 6
	rod.fish_cap = 12
	ok("полный пруд без рыбака — ещё не выручка раунда",
			_board_has("Пока это цель на бумаге:") and _board_has("Расколдуй котика, чтобы он рыбачил сам."))
	rod.hire(player, 1)
	bank.put(bank.room())
	ok("при полной копилке можно сменить дело: продавец отдаст выручку в кошелёк",
			_board_has("Для раунда ещё рыбки: Прилавок +2.") and not _board_has("Пока это цель на бумаге:"))
	shop.why = Stall.Why.DONE
	ok("если покупатели кончились, журнал ведёт освободить копилку для улова",
			_board_has("Пока это цель на бумаге:") and _board_has("Освободи место в копилке для улова."))
	bank.take(bank.fish)
	ok("после освобождения копилки доступен тот же пруд без затрат на вторую удочку",
			_board_has("Для раунда ещё рыбки: Пруд +2.") and not _board_has("Пока это цель на бумаге:")
			and _board_has("Дождись улова рыбака: ручная ловля не в зачёт."))
	rod.dismiss()
	rod.water = old[0]
	rod.fish_n = old[1]
	rod.fish_cap = old[2]
	shop.why = shop_status


## У клиента нет даты последней зарплаты места: работает по зеркалу продавца, не по его paid_day.
func _check_client_seller(shop: Stall) -> void:
	var state: int = shop.seller.state
	var reason: int = shop.seller.why
	var active: PackedByteArray = shop.net_state()
	shop.seller.state = Workplace.St.REST
	shop.seller.why = Workplace.Why.NO_PAY
	var resting: PackedByteArray = shop.net_state()
	shop.seller.state = state
	shop.seller.why = reason
	var own: Dictionary = NetCodec.decode_fair(NetCodec.encode_fair(Game.fair.view(player)))
	var rival: Dictionary = FarmBoard._fair_ranks(own).filter(
			func(row: Dictionary) -> bool: return row["id"] == own["target"])[0]
	var labels: Array = ["Пруд", "Прилавок", "Почта"]
	var client_shop := Stall.new()
	client_shop.cell = shop.cell
	var role: int = Net.role
	Net.role = Net.Role.CLIENT
	client_shop.apply_net_state(active)
	var working: Array = FarmBoard._fair_round_hint(own, rival, labels, [], client_shop, null)
	client_shop.apply_net_state(resting)
	var waiting: Array = FarmBoard._fair_round_hint(own, rival, labels, [], client_shop, null)
	Net.role = role
	client_shop.free()
	ok("снимок хоста: работающий продавец даёт путь, а ожидающий зарплату — только теорию",
			working.any(func(row: Dictionary) -> bool: return String(row["text"]).contains("Прилавок +3."))
			and not working.any(func(row: Dictionary) -> bool: return String(row["text"]).begins_with("Пока это цель на бумаге:"))
			and waiting.any(func(row: Dictionary) -> bool: return String(row["text"]).begins_with("Пока это цель на бумаге:")))


## После двух раундов 1–0. Проверяем цель журнала вместе с настоящим зачётом зарплаты и почты.
func _deciding_round(journal: JournalPanel, uid: int) -> void:
	var saved: Dictionary = Game.fair.save_state()
	var saved_farm: Dictionary = Farm.state(uid).duplicate(true)
	var fixture: Dictionary = saved.duplicate(true)
	var ours: Dictionary = {}
	for yard in fixture["yards"]:
		if int(yard["id"]) == Fair.ANGLER:
			yard["focus"] = 0
			yard["last_focus"] = 0
			yard["history"] = [18, 21]
			yard["ready"] = true
			yard["cash"] = [5, 0, 0, 0]
		elif int(yard["id"]) == int(fixture["members"][uid]):
			ours = yard
	ours.merge({"focus": 0, "history": [24, 21], "ready": true, "cash": [4, 2, 0, 2],
			"phase": Fair.Phase.PLAY, "target": Fair.ANGLER, "rounds": 2,
			"wins": 1, "losses": 0, "result": Fair.Result.NONE}, true)
	Game.fair.restore(fixture)
	var cell: Vector2i = World.beacon_cell + Vector2i(10, -2)
	var shop: Stall = put_machine("Stall", cell, 0) as Stall
	if shop == null:
		Game.fair.restore(saved)
		return
	shop.stamp(player)
	shop.why = Stall.Why.OPEN
	shop.seller.hire(player, 0)
	ok("в последней смене при 1–0 для флажка нужна одна рыбка вместо двух",
			_board_has("Решающая смена: ничьей хватит для победы во вражде.")
			and _board_has("Чтобы не проиграть раунд: Прилавок +1.") and not _board_has("Для раунда ещё рыбки:"))
	var missing: PackedStringArray = _phone_hints(journal, func() -> Array:
		return [Tr.s("Решающая смена: ничьей хватит для победы во вражде."),
				Tr.s("Чтобы не проиграть раунд: %s. При тех же зарплатах и бонусе соперника.") % ("%s +1" % Tr.s("Прилавок"))])
	ok("цель решающей смены видна целиком на телефоне при 150 % на шести языках",
			missing.is_empty(), ", ".join(missing))
	Farm.note(uid, "pay", 1)
	ok("ещё одна зарплата повышает цель с одной до двух рыбок", _board_has("Прогноз: 15 очк.")
			and _board_has("Чтобы не проиграть раунд: Прилавок +2."))
	var mail: Dictionary = Mail.state(uid)
	mail["waiting"] = 2
	mail["till"] = Balance.MAIL_TILL
	Mail.settle_till(uid, mail)
	ok("почтовый долг в полном ящике ещё не удерживает счёт", _board_has("Чтобы не проиграть раунд: Прилавок +2."))
	mail["till"] -= 2
	Mail.settle_till(uid, mail)
	Mail.settle_till(uid, mail)
	var result: Dictionary = Game.fair.view(player)
	var flags: int = result["flags"]
	ok("две зачисленные рыбки почты покрывают цель ровно один раз, флажка ещё нет", result["cash"][2] == 2
			and result["rounds"] == 2 and _board_has("Рыбок уже хватит, если соперник повторит очки и бонус."))
	_fair_dawn()
	result = Game.fair.view(player)
	ok("ничья 21–21 завершила вражду победой 1–0 и флажком", result["result"] == Fair.Result.WON
			and result["history"].back() == 21 and result["wins"] == 1 and result["losses"] == 0 and result["flags"] == flags + 1)
	# При отставании ничьи в раунде недостаточно, а победа сравняет только вражду.
	fixture["day"] = Game.day_number
	ours["wins"] = 0
	ours["losses"] = 1
	ours["history"] = [15, 21]
	Game.fair.restore(fixture)
	# Подготовленные данные содержат уже выплаченную зарплату текущей смены.
	shop.seller.paid_day = Game.day_number
	ok("при 0–1 нужны две рыбки: победа в раунде даст ничью во вражде",
			_board_has("Решающая смена: победа в раунде даст ничью во вражде.")
			and _board_has("Для раунда ещё рыбки: Прилавок +2.") and not _board_has("Чтобы не проиграть раунд:"))
	Game.fair.record(uid, "stall", 2)
	_fair_dawn()
	result = Game.fair.view(player)
	ok("выигрыш 24–21 при отставании сравнял вражду без флажка", result["result"] == Fair.Result.DRAW
			and result["wins"] == 1 and result["losses"] == 1 and result["flags"] == flags)
	saved["day"] = Game.day_number
	Game.fair.restore(saved)
	Game.farm[uid] = saved_farm
	remove_machine(cell)


func _focus_choice(journal: JournalPanel, uid: int) -> void:
	var saved: Dictionary = Game.fair.save_state()
	var fixture: Dictionary = saved.duplicate(true)
	var ours: Dictionary = {}
	for yard in fixture["yards"]:
		if int(yard["id"]) == Fair.ANGLER:
			yard.merge({"focus": 1, "next": 1, "last_focus": 1, "history": [24], "ready": true,
					"cash": [0, 6, 0, 0]}, true)
		elif int(yard["id"]) == int(fixture["members"][uid]):
			ours = yard
	ours.merge({"focus": 1, "next": 1, "last_focus": 1, "history": [24], "ready": true, "cash": [4, 3, 0, 1],
			"phase": Fair.Phase.PLAY, "target": Fair.ANGLER, "rounds": 1,
			"wins": 0, "losses": 0, "result": Fair.Result.NONE}, true)
	Game.fair.restore(fixture)
	ok("при тех же выплатах пруд выигрывает 24–24, прилавок даёт ничью, почта без бонуса",
			_action_text(Fair.Act.FOCUS, 0) == "Выбрать на завтра · 24 очк. · бонус +6 · Победа"
			and _board_has("Выбрано на завтра · 24 очк. · бонус +6 · Ничья")
			and _action_text(Fair.Act.FOCUS, 2) == "Выбрать на завтра · 18 очк. · бонус +0 · Поражение"
			and _action_text(Fair.Act.FOCUS, 1) == "")
	var missing: PackedStringArray = _phone_actions(journal, Fair.Act.FOCUS, 0)
	missing.append_array(_phone_actions(journal, Fair.Act.FOCUS, 2))
	missing.append_array(_phone_hints(journal, func() -> Array:
		return [Tr.s("Проба: тот же доход пруда и прилавка, те же зарплаты."),
				Tr.s("Для пробы берём прошлые очки и бонус соперника.")]))
	ok("обе кнопки и условия пробы видны целиком на телефоне при 150 % на шести языках",
			missing.is_empty(), ", ".join(missing))
	Game.fair.record(NetCodec.FAIR_FISHER_UID, "mail", 6)
	ok("проба не использует ещё не закрытую выручку соперника", _action_text(Fair.Act.FOCUS, 0).ends_with("Победа"))
	Game.fair.record(uid, "pay", 6)
	ok("зарплаты обнулили бонус и очки в пробе", _action_text(Fair.Act.FOCUS, 0).contains("0 очк. · бонус +0 · Поражение"))
	Game.fair.restore(fixture)
	var before: Dictionary = Game.fair.view(player)
	var pond: Rect2 = _focus_button(journal, 0)
	if pond.has_area():
		_tap(pond.get_center())
	var queued: Dictionary = Game.fair.view(player)
	ok("одно касание выбрало пруд на завтра, не меняя выручку, историю и сегодняшние очки",
			queued["next"] == 0 and queued["focus"] == 1 and queued["cash"] == before["cash"]
			and queued["history"] == before["history"] and queued["rounds"] == before["rounds"]
			and _board_has("Сегодня — Прилавок. Завтра — Пруд.") and _board_has("Прогноз: 24 очк."))
	Game.fair.restore(Game.fair.save_state())
	ok("после загрузки пруд по-прежнему на завтра, а прилавок на сегодня", Game.fair.view(player) == queued)
	_fair_dawn()
	var result: Dictionary = Game.fair.view(player)
	ok("рассвет закрыл прилавок вничью и включил пруд без старой выручки", result["focus"] == 0
			and result["last_focus"] == 1 and result["history"].back() == 24 and result["rounds"] == 2
			and result["wins"] == 0 and result["losses"] == 0 and result["cash"] == [0, 0, 0, 0]
			and not _board_has("Проба: тот же доход пруда"))
	Game.fair.record(uid, "fish", 4)
	Game.fair.record(uid, "stall", 3)
	Game.fair.record(uid, "pay", 1)
	Game.fair.record(NetCodec.FAIR_FISHER_UID, "stall", 6)
	ok("перед последним раундом проба не сулит ещё один раунд с тем же соперником",
			_board_has("Проба: тот же доход пруда") and not _board_has("Для пробы берём прошлые очки"))
	_fair_dawn()
	result = Game.fair.view(player)
	ok("та же выручка с бонусом пруда принесла флажок при 24–24", result["history"].back() == 24
			and result["result"] == Fair.Result.WON and result["last_focus"] == 0 and result["flags"] == before["flags"] + 1)
	saved["day"] = Game.day_number
	Game.fair.restore(saved)
	journal.close()


func _focus_mail_choice(journal: JournalPanel, uid: int) -> void:
	var saved: Dictionary = Game.fair.save_state()
	var saved_farm: Dictionary = Farm.state(uid).duplicate(true)
	var fixture: Dictionary = saved.duplicate(true)
	for yard in fixture["yards"]:
		if int(yard["id"]) == Fair.ANGLER:
			yard.merge({"focus": 0, "last_focus": 0, "history": [24], "ready": true, "cash": [6, 0, 0, 0]}, true)
		elif int(yard["id"]) == int(fixture["members"][uid]):
			yard.merge({"focus": 1, "next": 1, "ready": true, "cash": [0, 4, 6, 1],
					"phase": Fair.Phase.PLAY, "target": Fair.ANGLER, "rounds": 0,
					"wins": 0, "losses": 0, "result": Fair.Result.NONE}, true)
	var cell: Vector2i = World.beacon_cell + Vector2i(14, -2)
	var pad: MailPad = put_machine("Mail", cell, 0) as MailPad
	var box: Chest = put_machine("Chest", cell + Vector2i.RIGHT, 0) as Chest
	if pad == null or box == null:
		remove_machine(cell)
		remove_machine(cell + Vector2i.RIGHT)
		return
	Game.fair.restore(fixture)
	Game.farm[uid] = Farm.fresh()
	var old_time: float = Game.time_of_day
	Game.time_of_day = 0.35
	pad.stamp(player)
	pad._refresh()
	var post: Dictionary = Mail.state(uid)
	post["orders"] = [[Biomes.SNOW, IDs.I.LOG, 3, 3]]
	box.receive_item(IDs.I.LOG, 3)
	box.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	pad._refresh()
	ok("сегодняшняя почта и готовый груз на земле не приносят очков на завтра",
			_action_text(Fair.Act.FOCUS, 2) == "Выбрать на завтра · 9 очк. · бонус +0 · Поражение"
			and _board_has("Прогноз: 33 очк.") and not Game.fair.view(player).has("mail_return"))
	# Запускаем готовый груз тем же кодом площадки, что и на рассвете.
	post["day"] = Game.day_number - 1
	pad._refresh()
	var due_tip: String = "Рейс на рассвете: 3 рыбки; сейчас влезет 3."
	var clear_tip: String = "Освободи почтовый ящик до рассвета."
	var in_flight: Dictionary = Game.fair.view(player)
	ok("только после старта почта даёт пробную победу 24–24 без новых очков сегодня",
			pad.away and int(post["due"]) == 3 and in_flight.get("mail_return") == Vector2i(3, 3)
			and _action_text(Fair.Act.FOCUS, 2) == "Выбрать на завтра · 24 очк. · бонус +6 · Победа"
			and _board_has(due_tip) and in_flight["cash"] == [0, 4, 6, 1])
	_check_mail_views(in_flight)
	post["till"] = Balance.MAIL_TILL - 2
	ok("два места в ящике не дают почте бонус за три рыбки",
			_board_has("Рейс на рассвете: 3 рыбки; сейчас влезет 2.")
			and _action_text(Fair.Act.FOCUS, 2) == "Выбрать на завтра · 15 очк. · бонус +0 · Поражение")
	post["till"] = Balance.MAIL_TILL
	post["barter_waiting"] = 2
	var old_help: bool = Game.help_hidden
	Game.help_hidden = true
	ok("у полного ящика проба даёт ноль за рейс и ведёт к площадке",
			_board_has("Рейс на рассвете: 3 рыбки; сейчас влезет 0.")
			and _action_text(Fair.Act.FOCUS, 2) == "Выбрать на завтра · 9 очк. · бонус +0 · Поражение"
			and _tap_fair_route(journal, clear_tip, cell))
	Game.help_hidden = old_help
	var missing: PackedStringArray = _phone_hints(journal, func() -> Array:
		return [Tr.s("Рейс на рассвете: %s; сейчас влезет %d.") % [FishPail.fishes(3), 0],
				Tr.s("Освободи почтовый ящик до рассвета.")], true)
	ok("рейс и кнопка к ящику видны на телефоне при 150 % на шести языках", missing.is_empty(), ", ".join(missing))
	pad.interact(player)
	ok("опорожнение ящика возвращает пробный бонус, доплата не стала очками",
			int(post["till"]) == 2 and Game.fair.view(player).get("mail_return") == Vector2i(3, 3)
			and Game.fair.view(player)["cash"] == in_flight["cash"] and _board_has(due_tip) and not _board_has(clear_tip))
	var option: Rect2 = _focus_button(journal, 2)
	if option.has_area():
		_tap(option.get_center())
	ok("выбор почты не забирает плату из рейса раньше срока", Game.fair.view(player)["next"] == 2
			and Game.fair.view(player)["cash"] == in_flight["cash"])
	_fair_dawn()
	ok("прошедший срок рейса не переносит его ещё на один рассвет",
			not Game.fair.view(player).has("mail_return") and Game.fair.view(player)["cash"] == [0, 0, 0, 0])
	pad._refresh()
	pad._refresh()
	Game.fair.record(uid, "stall", 4)
	Game.fair.record(uid, "pay", 1)
	var actual: Dictionary = Game.fair.view(player)
	ok("на рассвете реальный платёж записан один раз и пробные 24 очка повторились",
			not pad.away and actual["focus"] == 2 and actual["cash"] == [0, 4, 3, 1]
			and Fair.tally(actual["cash"], actual["focus"])["score"] == 24 and not actual.has("mail_return"))
	Game.fair.record(NetCodec.FAIR_FISHER_UID, "fish", 6)
	_fair_dawn()
	actual = Game.fair.view(player)
	ok("реальная почта выиграла равный раунд против пруда, как и обещала проба",
			actual["rounds"] == 2 and actual["wins"] == 2 and actual["result"] == Fair.Result.WON
			and actual["history"].back() == 24 and actual["last_focus"] == 2)
	saved["day"] = Game.day_number
	Game.fair.restore(saved)
	Game.farm[uid] = saved_farm
	Game.time_of_day = old_time
	remove_machine(cell)
	remove_machine(cell + Vector2i.RIGHT)
	journal.close()


func _check_mail_views(in_flight: Dictionary) -> void:
	var receiver := Fair.new()
	var decoded: Dictionary = NetCodec.decode_fair(NetCodec.encode_fair(in_flight))
	receiver.apply_view(decoded)
	ok("снимок ярмарки сохраняет две суммы рейса", receiver._remote.get("mail_return") == Vector2i(3, 3))
	var legacy: Dictionary = in_flight.duplicate(true)
	legacy.erase("mail_return")
	receiver.apply_view(legacy)
	ok("старый снимок без рейса принимается и сбрасывает прошлый прогноз", receiver._remote == legacy)
	var ignored: bool = true
	for wrong in [5, Vector2i(3, 4), Vector2i(3, -1), Vector2i(1000, 0)]:
		var malformed: Dictionary = in_flight.duplicate(true)
		malformed["mail_return"] = wrong
		receiver.apply_view(malformed)
		ignored = ignored and receiver._remote == legacy
	ok("несуществующий рейс из битого снимка не показывается", ignored)


func _focus_button(journal: JournalPanel, lane: int) -> Rect2:
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	journal.refresh_board()
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var rect: Rect2 = placed["rect"]
			var action: Dictionary = journal.farm_row_at(rect.get_center()).get("action", {})
			if action.get("act") == Fair.Act.FOCUS and action.get("target") == lane:
				return rect
	return Rect2()


func _tap_fair_route(journal: JournalPanel, caption: String, cell: Vector2i) -> bool:
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	journal.refresh_board()
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var rect: Rect2 = placed["rect"]
			var row: Dictionary = journal.farm_row_at(rect.get_center())
			if row.get("cell") == cell and row.get("text") == caption:
				_tap(rect.get_center())
				return not journal.visible and UI.hud._lead_row.get("cell") == cell
	journal.close()
	return false


## Честный вызов (#1516): у «Вызвать» и «Принять» видно, сколько соперник приносит за смену и
## сколько ты. Раньше Снежка можно было вызвать в первый же день, без своего хозяйства, — и
## проиграть наверняка, 0 очков против 15–18 за смену.
func _challenge_journal(journal: JournalPanel) -> void:
	var saved: Dictionary = Game.fair.save_state()
	var own: int = Game.fair.view(player)["id"]
	_challenge_fixture(saved, own, [])
	var snow: String = Tr.s("Снежок")
	ok("у вызова — сколько соперник приносит за смену, у новичка смен ещё не было",
			_action_text(Fair.Act.INVITE, Fair.ANGLER) == Tr.s("%s: %d очк. за смену, у тебя смен ещё не было") % [snow, 17],
			_action_text(Fair.Act.INVITE, Fair.ANGLER))
	ok("у соперника без сыгранной смены — только имя", _action_text(Fair.Act.INVITE, Fair.MERCHANT) == Tr.s("Ириска"),
			_action_text(Fair.Act.INVITE, Fair.MERCHANT))
	_challenge_fixture(saved, own, [6, 9])
	ok("со своими сменами — оба числа", _action_text(Fair.Act.INVITE, Fair.ANGLER)
			== Tr.s("%s: %d очк. за смену, у тебя %d") % [snow, 17, 8], _action_text(Fair.Act.INVITE, Fair.ANGLER))
	var missing: PackedStringArray = _phone_actions(journal, Fair.Act.INVITE, Fair.ANGLER)
	ok("строка вызова с числами целиком видна на телефоне при 150 %: шесть языков, два положения",
			missing.is_empty(), ", ".join(missing))
	ok("соперник сильнее — перед «Принять» числа и совет", _act(Fair.Act.INVITE, Fair.ANGLER)
			and _board_has(Tr.s("%s: %d очк. за смену, у тебя %d") % [snow, 17, 8])
			and _board_has("Пока соперник сильнее.") and _action_text(Fair.Act.ACCEPT, Fair.ANGLER) != "")
	missing = _phone_hints(journal, func() -> Array:
		return [Tr.s("%s: %d очк. за смену, у тебя %d") % [Tr.s("Снежок"), 17, 8],
				Tr.s("Пока соперник сильнее. Можно отказаться или сначала подтянуть своё хозяйство.")])
	ok("числа и совет перед «Принять» помещаются на телефоне при 150 % на шести языках", missing.is_empty(), ", ".join(missing))
	ok("отказ: вражды нет, новый вызов — со следующей смены", _act(Fair.Act.PEACE, Fair.ANGLER)
			and _action_text(Fair.Act.INVITE, Fair.ANGLER) == "" and Game.fair.view(player)["phase"] == Fair.Phase.FREE)
	_challenge_fixture(saved, own, [21, 24])
	ok("сильнее ты — числа есть, совета нет", _act(Fair.Act.INVITE, Fair.ANGLER)
			and _board_has(Tr.s("%s: %d очк. за смену, у тебя %d") % [snow, 17, 23]) and not _board_has("Пока соперник сильнее."))
	saved["day"] = Game.day_number
	Game.fair.restore(saved)


## Ярмарка из сохранения saved: у Снежка две сыгранные смены (15 и 18), у Ириски ни одной, у героя
## — history. Все свободны, вызовов этой смены не было.
func _challenge_fixture(saved: Dictionary, own: int, history: Array) -> void:
	var fixture: Dictionary = saved.duplicate(true)
	fixture["invited"] = []
	fixture["day"] = Game.day_number
	for yard in fixture["yards"]:
		var id: int = yard["id"]
		yard["history"] = [15, 18] if id == Fair.ANGLER else history.duplicate() if id == own else []
		yard["cash"] = [0, 0, 0, 0]
		yard["phase"] = Fair.Phase.FREE
		yard["target"] = 0
		yard["result"] = Fair.Result.NONE
	Game.fair.restore(fixture)


## Текст строки-кнопки доски с действием act и целью target; "" — такой кнопки нет.
func _action_text(act: int, target: int) -> String:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			var action: Dictionary = row.get("action", {})
			if int(action.get("act", -1)) == act and int(action.get("target", -1)) == target:
				return String(row["text"])
	return ""


## Строка-кнопка доски целиком видна на телефоне при 150 %: шесть языков, лёжа и стоя. Под
## именем у неё не больше трёх строк (JournalPanel._layout) — длиннее не поместится.
func _phone_actions(journal: JournalPanel, act: int, target: int) -> PackedStringArray:
	var previous_language: String = Tr.language()
	var previous_touch: bool = UI.touch_on
	var previous_canvas: Vector2 = UI.force_canvas
	var previous_scale: float = UI.ui_scale
	var previous_page: String = journal.page
	var failures: PackedStringArray = []
	UI.touch_on = true
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for screen in [Vector2(1600, 720), Vector2(720, 1600)]:
		UI.force_canvas = screen
		UI.ui_scale = 1.5
		for language in Tr.languages():
			Tr.set_language(language, false)
			journal.refresh_board()
			if not _action_fits(journal, act, target):
				failures.append("%s, %s" % [str(screen), language])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.show_page(previous_page)
	journal.close()
	return failures


func _action_fits(journal: JournalPanel, act: int, target: int) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] != "row":
				continue
			var action: Dictionary = line["row"].get("action", {})
			if int(action.get("act", -1)) != act or int(action.get("target", -1)) != target:
				continue
			var rect: Rect2 = placed["rect"]
			var need: int = 0 if int(line["lines"]) <= 0 else journal._wrap_lines(FarmBoard.row_text(line["row"]),
					rect.size.x - JournalPanel.FARM_TEXT_X - 4.0)
			return need <= 3 and journal._block("rows").grow(0.5).encloses(rect)
	return false


func _hint_fits(journal: JournalPanel, plan: String, allow_routes: bool) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			var rect: Rect2 = placed["rect"]
			if line["kind"] == "hint" and String(line["row"]["text"]).contains(plan):
				return journal._block("rows").grow(0.5).encloses(rect)
			if allow_routes and line["kind"] == "row" and String(line["row"]["text"]).contains(plan):
				var need: int = 0 if int(line["lines"]) <= 0 else journal._wrap_lines(FarmBoard.row_text(line["row"]),
						rect.size.x - JournalPanel.FARM_TEXT_X - 4.0)
				return need <= 3 and journal._block("rows").grow(0.5).encloses(rect)
	return false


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
	_rank_math()
	_rank_plan()
	_round_math()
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
	var stall_button: Rect2 = _focus_button(journal, 1)
	var mail_button: Rect2 = _focus_button(journal, 2)
	ok("в разминке оба дела доступны сразу, выбранный пруд не кнопка, пробы ещё нет",
			stall_button.size.y >= 44 and mail_button.size.y >= 44 and _action_text(Fair.Act.FOCUS, 0) == ""
			and not _board_has("Проба: тот же доход пруда"))
	if mail_button.has_area():
		_tap(mail_button.get_center(), true)
	ok("смахивание по кнопке почты не меняет завтрашнее дело", Game.fair.view(player)["next"] == 0)
	mail_button = _focus_button(journal, 2)
	if mail_button.has_area():
		_tap(mail_button.get_center())
	ok("один тап меняет пруд сразу на почту, но только на завтра", Game.fair.view(player)["next"] == 2
			and Game.fair.view(player)["focus"] == 0 and not _act(Fair.Act.FOCUS, 2) and not _act(Fair.Act.FOCUS, 3))
	journal.show_page(JournalPanel.PAGE_DIARY)
	journal.close()
	# На обмен до дуэли, после победы, после мира и в отдельной пробе поражения.
	player.inv.add(IDs.I.WHEAT, 8)
	var wheat: int = player.inv.count_of(IDs.I.WHEAT)
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	ok("один честный обмен", _act(Fair.Act.TRADE) and not _act(Fair.Act.TRADE)
			and player.inv.count_of(IDs.I.WHEAT) == wheat - 2 and player.inv.count_of(IDs.I.APPLE) == apples + 1)
	ok("выйти с ярмарки и войти заново нельзя — обмен не обновить", not _act(Fair.Act.LEAVE) and not _act(Fair.Act.JOIN)
			and not _act(Fair.Act.TRADE) and not Game.fair.view(player).is_empty())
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
	ok("почта учитывает место в кассе ровно один раз", Game.fair.view(player)["cash"][2] == 3
			and int(st["waiting"]) == 3)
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
	# У Ириски первая смена бывает и нулевой: её первую посылку берёт только подходящий заказ края
	# (FairYards.establish), в другом краю (--scenario-biome) его может не быть. Смена ей засчитана.
	ok("первая победа, ботам начислены очки", me.get("history") == [39] and me["wins"] == 1
			and me["rows"][0]["history"][0] > 0 and me["rows"][1]["history"].size() == 1, str(me))
	Game.fair.dawn(Game.day_number)
	Game.day_number += 1   # игроков в мире не было: смена не в счёт (гибель ночью — в счёт, fair_world_rule)
	Game.fair.dawn(Game.day_number, true)
	ok("повторный рассвет и рассвет без игроков не меняют счёт", Game.fair.view(player).get("history") == [39])
	st = Mail.state(uid)
	st["till"] -= 3
	Mail.settle_till(uid, st)
	Mail.settle_till(uid, st)
	ok("оставшиеся рыбки почты идут только в новую смену и только один раз",
			Game.fair.view(player)["history"] == [39] and Game.fair.view(player)["cash"][2] == 3
			and int(st["till"]) == Balance.MAIL_TILL and int(st["waiting"]) == 0)
	Game.fair.record(uid, "fish", 6)
	Game.fair.record(uid, "mail", 3)
	_dawn()
	me = Game.fair.view(player)
	ok("победа 2–0, флажок и открытый обмен", me.get("result") == Fair.Result.WON and me["flags"] == 1 and _act(Fair.Act.TRADE))
	ok("со вторым ботом можно помириться, но второй обмен за смену не открывается",
			_act(Fair.Act.INVITE, 2) and _act(Fair.Act.ACCEPT, 2) and _act(Fair.Act.PEACE, 2)
			and not _act(Fair.Act.INVITE, 2) and not _act(Fair.Act.TRADE))
	_dawn()
	var grain: int = player.inv.count_of(IDs.I.WHEAT)
	var fruit: int = player.inv.count_of(IDs.I.APPLE)
	ok("после мира в новую смену снова честный обмен", _act(Fair.Act.TRADE) and not _act(Fair.Act.TRADE)
			and player.inv.count_of(IDs.I.WHEAT) == grain - 2 and player.inv.count_of(IDs.I.APPLE) == fruit + 1)
	_dawn()
	ok("в таблице только последние три смены", Game.fair.view(player).get("history") == [42, 0, 0])
	ok("вызов истекает на рассвете", _act(Fair.Act.INVITE, 1))
	_dawn()
	ok("просроченный ответ не действует и не записывает мир", not _act(Fair.Act.ACCEPT, 1)
			and Game.fair.view(player)["result"] == Fair.Result.NONE)
	_rank_journal(journal, uid)
	_round_journal(journal, uid)
	_challenge_journal(journal)
	_round_routes(journal, uid)
	_deciding_round(journal, uid)
	_focus_choice(journal, uid)
	_focus_mail_choice(journal, uid)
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
	Game.fair.depart(player)
	finish()
