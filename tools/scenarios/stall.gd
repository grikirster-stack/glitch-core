extends ScenarioBase
## Хозяйство, этап 2 (docs/workers.md § 8): прилавок с покупателями.
##  * рецепт прилавка закрыт, пока не выполнено первое задание жителя;
##  * правила Farm: звёзды по сердечкам, серия (в полтора раза и вдвое — ровно, через
##    «половинки»), план дня по звёздам, местные плоды; пирог без запаса спрашивают только
##    в Городе, в остальных краях он — товар «с полки»;
##    доход за смену — не больше 75 % обычного;
##  * покупатель приходит, ждёт с полоской терпения; товар из рюкзака отдаёт E, из сундуков
##    рядом покупатель берёт сам — сундуки считаются вместе, ближние пустеют первыми (#1281);
##  * зелёная полоска — сердечко и серия, жёлтая — только рыбки, ушёл — серия обрывается,
##    третий ушедший за день уносит сердечко;
##  * все покупатели дня пришли — прогноз на завтра, и завтра спрашивают именно это;
##  * ночью новых нет; хозяин далеко — прилавок закрыт и терпение не тает; очередь — до трёх;
##  * хозяин рядом, но не у прилавка (дальше STALL_AT_CELLS клеток): приходит только тот, чей
##    заказ лежит в сундуке, — даже если по плану он не первый; остальные ждут хозяина, никто
##    не уходит обиженным; подошёл к прилавку — пришли; товар забрали из-под носа у того, кто
##    пришёл сам, — ждёт без обид, а к ночи идёт домой;
##  * второй прилавок того же хозяина закрыт; чужой не забрать; звёзды дают работников;
##  * снял прилавок с очередью — серия заново, а план дня не начинается сначала;
##  * сохранение и запись сети читаются обратно; подсказки влезают в плашку.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	await wait(0.3)
	_recipe()
	_rules()
	await _by_hand()
	await _from_chest()
	await _late_and_gone()
	await _forecast_and_day()
	await _closed()
	await _owners()
	await _aside()
	_net_and_save()
	await _hints()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _stall() -> Stall:
	return World.machines.get(Vector2i(_bx + 6, _row)) as Stall


func _farm() -> Dictionary:
	return Farm.state(_uid)


## Следующий покупатель плана приходит сразу; ждём, пока он встанет в очередь.
func _next_customer(stall: Stall) -> Dictionary:
	var n0: int = int(_farm()["came"])
	stall._next_t = 0.05
	await wait_until(func() -> bool: return int(_farm()["came"]) > n0, 3.0)
	if stall.queue.is_empty():
		return {}
	var c: Dictionary = stall.queue[stall.queue.size() - 1]
	await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.WAIT, Balance.STALL_ARRIVE + 1.0)
	return c


func _queue_empty(stall: Stall) -> bool:
	return await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)


# ------------------------------------------------------------------ РЕЦЕПТ И ПРАВИЛА

func _recipe() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.STALL)
	var village: Array = Game.village.duplicate(true)
	Game.village = Village.fresh_state()
	ok("рецепт прилавка закрыт, пока жители героя не знают", not r.is_empty() and not DB.recipe_unlocked(r, player))
	Game.village[Village.GARDENER] = [1, 0]
	ok("первое выполненное задание жителя открывает прилавок", DB.recipe_unlocked(r, player))
	Game.village = village


func _rules() -> void:
	var stars: Array = []
	for h in [0, 3, 4, 12, 24, 40, 999]:
		stars.append(Farm.stars(int(h)))
	ok("звёзды по сердечкам: 4, 12, 24 и 40", stars == [1, 1, 2, 3, 4, 5, 5] and Farm.hearts_to_next(5) == 7
			and Farm.hearts_to_next(40) == 0, str(stars))
	ok("серия: с %d — в полтора раза, с %d — вдвое" % [Balance.STALL_STREAK[0], Balance.STALL_STREAK[1]],
			Farm.mult_halves(2) == 2 and Farm.mult_halves(3) == 3 and Farm.mult_halves(5) == 3 and Farm.mult_halves(6) == 4
			and Farm.mult_text(0) == "" and Farm.mult_text(3) == "×1,5" and Farm.mult_text(9) == "×2")
	# План дня: цены по звёздам, тот же сид — тот же план, один товар — не больше двух раз.
	var sums: Array = []
	var fair: bool = true
	for s in range(1, Farm.STARS_MAX + 1):
		var plan: Array = Farm.make_plan(1234 + s, s, Biomes.MEADOW)
		var again: Array = Farm.make_plan(1234 + s, s, Biomes.MEADOW)
		var sum: int = 0
		var seen: Dictionary = {}
		for g in plan:
			sum += int(g[2])
			seen[int(g[0])] = int(seen.get(int(g[0]), 0)) + 1
			if int(seen[int(g[0])]) > 2:
				fair = false
		sums.append(sum)
		if plan != again or plan.size() != Balance.STALL_DAY:
			fair = false
	ok("план дня — %d покупателя, доход по звёздам 4, 5, 6, 7 и 7 рыбок" % Balance.STALL_DAY, fair and sums == [4, 5, 6, 7, 7],
			str(sums))
	var income: float = 19.0
	ok("с серией вдвое — не больше 75 % обычного дохода (19 рыбок)", float(int(sums[4]) * 2) <= income * 0.75,
			"%d" % (int(sums[4]) * 2))
	# Товары: новичку — только сырьё; плод — местный; пирог — в Городе.
	var first: Array = Farm.goods(Biomes.MEADOW, 1)
	var cheap: bool = true
	for g in first:
		if int(g[2]) != 1:
			cheap = false
	var snow: Array = Farm.goods(Biomes.SNOW, 5).map(func(g) -> int: return int(g[0]))
	var city: Array = Farm.goods(Biomes.CITY, 5).map(func(g) -> int: return int(g[0]))
	ok("новичка просят только о простом, по рыбке за заказ", cheap and first.size() >= 5, "%d" % first.size())
	ok("в снегу вместо яблок и вишен — местный плод", not snow.has(IDs.I.APPLE) and not snow.has(IDs.I.CHERRY)
			and snow.has(IDs.I.SEED_SPRUCE), str(snow))
	# Пирог пекут в любом краю (своя печка), но спрашивают без запаса только в Городе: там
	# пекарня. В остальных краях он — товар «с полки».
	var pie_asked: Dictionary = {}
	for b in [Biomes.SNOW, Biomes.MEADOW, Biomes.CITY]:
		for s in 40:
			for o in Farm.make_plan(700 + s, Farm.STARS_MAX, String(b)):
				if int(o[0]) == IDs.I.PIE:
					pie_asked[b] = int(pie_asked.get(b, 0)) + 1
	ok("пирог без запаса спрашивают только в Городе, в других краях он — «с полки»", snow.has(IDs.I.PIE)
			and city.has(IDs.I.PIE) and Farm.shelf_only(IDs.I.PIE, Biomes.SNOW) and Farm.shelf_only(IDs.I.PIE, Biomes.MEADOW)
			and not Farm.shelf_only(IDs.I.PIE, Biomes.CITY) and not pie_asked.has(Biomes.SNOW)
			and not pie_asked.has(Biomes.MEADOW) and int(pie_asked.get(Biomes.CITY, 0)) > 0, str(pie_asked))
	# Серия платит ровно в полтора раза: половинка рыбки не теряется.
	var st: Dictionary = _farm()
	st["streak"] = 3
	var a: Dictionary = Farm.sale(_uid, 1, true)
	var b: Dictionary = Farm.sale(_uid, 1, true)
	ok("серия в полтора раза: два заказа по рыбке — три рыбки", int(a["pay"]) + int(b["pay"]) == 3 and int(st["half"]) == 0,
			"%d + %d" % [int(a["pay"]), int(b["pay"])])
	st["streak"] = 6
	ok("серия вдвое: заказ за 2 рыбки — 4", int(Farm.sale(_uid, 2, false)["pay"]) == 4 and int(st["streak"]) == 6)
	var seller_a: Dictionary = Farm.sale(_uid, 1, true, true)
	var seller_b: Dictionary = Farm.sale(_uid, 1, true, true)
	ok("продавец сохраняет серию и половинки, личная продажа сохраняет двойную цену",
			int(seller_a["pay"]) + int(seller_b["pay"]) == 3 and int(st["half"]) == 0
			and int(st["streak"]) == 8 and int(Farm.sale(_uid, 2, false)["pay"]) == 4
			and Farm.mult_text(8, true) == "×1,5" and Farm.mult_text(8) == "×2")
	# Ушедшие: серия обрывается, третий за день уносит сердечко.
	st["hearts"] = 5
	st["left"] = 0
	var lost: Array = []
	for k in Balance.STALL_LEFT_PENALTY:
		lost.append(bool(Farm.walked_away(_uid)["heart"]))
	ok("ушёл — серия обрывается; третий ушедший за день уносит сердечко", int(st["streak"]) == 0
			and lost == [false, false, true] and int(st["hearts"]) == 4, str(lost))
	ok("покупатели — шестнадцать разных котиков", Farm.NAMES.size() == 16 and Farm.look_of(0) != Farm.look_of(1)
			and Avatar.is_cat(Farm.look_of(7)))
	Game.farm.clear()


# ------------------------------------------------------------------ ПРИЛАВОК

func _by_hand() -> void:
	var stall: Stall = _place("Stall", 6) as Stall
	await wait(0.7)
	ok("прилавок поставлен: хозяин — герой, открыт, план на день составлен", stall != null and stall.is_owner(player)
			and stall.why == Stall.Why.OPEN and (_farm()["plan"] as Array).size() == Balance.STALL_DAY
			and int(_farm()["day"]) == Game.day_number, "why %d" % stall.why)
	ok("без сундука прилавок зовёт его поставить", stall.logic_hint().contains("сундук") and stall.status_line().contains("сундук"),
			stall.logic_hint())
	var c: Dictionary = await _next_customer(stall)
	ok("пришёл первый покупатель: ждёт с полным терпением, хозяину сказано, что просят", not c.is_empty()
			and int(c["st"]) == Stall.Cs.WAIT and float(c["full"]) >= float(Balance.STALL_PATIENCE[0])
			and float(c["full"]) <= float(Balance.STALL_PATIENCE[1]) and note_has("У прилавка"),
			str(c))
	ok("очередь встала слева: там свободно", stall.side == -1)
	player.inv.remove_id(int(c["id"]), player.inv.count_of(int(c["id"])))
	ok("товара нет — подсказка и строка говорят, что просят", stall.logic_hint() == "[E] — просят: %s" % Farm.order_text(
			int(c["id"]), int(c["n"])) and stall.status_line().contains(Farm.customer_name(int(c["who"]))), stall.logic_hint())
	player.inv.add(int(c["id"]), int(c["n"]) + 1)
	ok("товар в рюкзаке — подсказка «отдать»", stall.logic_hint() == "[E] — отдать: %s" % Farm.order_text(int(c["id"]), int(c["n"])),
			stall.logic_hint())
	player.global_position = World.cell_to_world(Vector2i(_bx + 5, _row))
	player.vel = Vector2.ZERO
	aim(stall.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	ok("цель E у прилавка — прилавок", String(tg.get("kind", "")) == Player.ET_STALL and tg.get("node") == stall,
			String(tg.get("kind", "")))
	hold(KEY_E)
	await wait(0.25)
	ok("E отдаёт товар из рюкзака: покупатель доволен, сердечко и серия", int(c["st"]) == Stall.Cs.HAPPY
			and player.inv.count_of(int(c["id"])) == 1 and int(_farm()["hearts"]) == 1 and int(_farm()["streak"]) == 1
			and int(c["pay"]) == int(c["price"]) and note_has("Первая покупка"), "st %d, рыбок %d" % [int(c["st"]), int(c["pay"])])
	await wait(Player.DISMANTLE_HOLD + 0.4)
	release(KEY_E)
	ok("удержание E прилавок не снимает", _stall() == stall)
	player.inv.remove_id(int(c["id"]), 1)
	ok("довольный покупатель уходит — очередь пуста", await _queue_empty(stall))
	aim(player.global_position + Vector2(0.0, -60.0))


func _from_chest() -> void:
	var stall: Stall = _stall()
	var chest: Chest = _place("Chest", 7) as Chest
	# Второй сундук — на клетку дальше от прилавка. Заказ разложен по двум так, что ни в одном
	# его не хватает: прилавок считает товар во всех сундуках рядом вместе, как ракета (#1281).
	var far: Chest = _place("Chest", 8) as Chest
	var next: Array = (_farm()["plan"] as Array)[int(_farm()["came"])]
	var id: int = int(next[0])
	var n: int = int(next[1])
	chest.receive_item(id, n - 2)
	far.receive_item(id, 4)
	ok("заказ разложен по двум сундукам: ни в одном не хватает, вместе — с запасом", n > 4
			and int(stall.stock().get(id, 0)) == n + 2, "просят %d, в сундуках %d" % [n, int(stall.stock().get(id, 0))])
	var notes0: int = UI.hud.notes.size()
	var c: Dictionary = await _next_customer(stall)
	var sold: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY, Balance.STALL_SERVE + 2.0)
	ok("товар в сундуках рядом — покупатель берёт сам из обоих, ближний пустеет первым, и платит", sold
			and chest_count(chest, id) == 0 and chest_count(far, id) == 2
			and int(_farm()["hearts"]) == 2 and int(_farm()["streak"]) == 2,
			"в ближнем %d, в дальнем %d" % [chest_count(chest, id), chest_count(far, id)])
	var told: bool = false
	for i in range(notes0, UI.hud.notes.size()):
		if String(UI.hud.notes[i].get("text", "")).contains("У прилавка"):
			told = true
	ok("товар был в сундуках — хозяина не дёргают строкой «у прилавка»", not told)
	chest_take_all(chest)
	remove_machine(far.cell)
	await _queue_empty(stall)


func chest_take_all(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)


func _late_and_gone() -> void:
	var stall: Stall = _stall()
	var chest: Chest = World.machines.get(Vector2i(_bx + 7, _row)) as Chest
	# Жёлтая полоска: рыбки есть, сердечка и серии нет.
	var c: Dictionary = await _next_customer(stall)
	c["left"] = float(c["full"]) * 0.3
	chest.receive_item(int(c["id"]), int(c["n"]))
	var sold: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.OK, 3.0)
	ok("жёлтая полоска: рыбки есть, сердечка и серии нет", sold and int(c["pay"]) == int(c["price"])
			and int(_farm()["hearts"]) == 2 and int(_farm()["streak"]) == 2 and note_has("заждался"),
			"сердечек %d, серия %d" % [int(_farm()["hearts"]), int(_farm()["streak"])])
	await _queue_empty(stall)
	# Не дождался: уходит, серия обрывается.
	var d: Dictionary = await _next_customer(stall)
	d["left"] = 0.15
	var gone: bool = await wait_until(func() -> bool: return int(d["st"]) == Stall.Cs.SAD, 2.0)
	ok("терпение кончилось — покупатель уходит, серия обрывается", gone and int(_farm()["streak"]) == 0
			and int(_farm()["left"]) == 1 and int(_farm()["hearts"]) == 2 and note_has("ушёл без покупки"))
	await _queue_empty(stall)


func _forecast_and_day() -> void:
	var stall: Stall = _stall()
	await wait(0.7)
	ok("все покупатели дня пришли — на сегодня всё", int(_farm()["came"]) == Balance.STALL_DAY and stall.why == Stall.Why.DONE,
			"пришло %d" % int(_farm()["came"]))
	var fc: Array = stall.forecast.duplicate()
	ok("вечером — прогноз: до трёх товаров на завтра, в подсказке и по E", fc.size() >= 1 and fc.size() <= 3
			and stall.logic_hint() == "[E] — что спросят завтра" and stall.status_line().contains("Завтра спросят: ")
			and stall.status_line().contains(DB.item_name(int(fc[0]))), stall.status_line())
	var next: Array = (_farm()["next"] as Array).duplicate(true)
	stall._next_t = 0.0
	await wait(1.2)
	ok("сверх плана дня никто не приходит", stall.queue.is_empty() and int(_farm()["came"]) == Balance.STALL_DAY)
	Game.day_number += 1
	await wait(0.7)
	ok("новая смена: спрашивают то, что обещал прогноз, счёт дня — с нуля", _farm()["plan"] == next
			and Farm.top_items(_farm()["plan"]) == fc and int(_farm()["came"]) == 0 and int(_farm()["left"]) == 0
			and stall.why == Stall.Why.OPEN and stall.forecast.is_empty(), str(_farm()["plan"]))
	ok("сердечки и серия живут дальше", int(_farm()["hearts"]) == 2)


func _closed() -> void:
	var stall: Stall = _stall()
	# Ночь: новых покупателей нет, прогноз виден.
	Game.time_of_day = 0.8
	await wait(0.7)
	stall._next_t = 0.0
	await wait(1.2)
	ok("ночью прилавок спит: никто не приходит", stall.why == Stall.Why.NIGHT and stall.queue.is_empty()
			and int(_farm()["came"]) == 0 and stall.status_line().contains("спит до утра"), stall.status_line())
	stall._next_t = 999.0
	Game.time_of_day = 0.2
	await wait(0.7)
	# Очередь — не больше трёх.
	var plan: Array = _farm()["plan"]
	for k in Balance.STALL_QUEUE:
		stall._arrive(int(plan[0][0]), int(plan[0][1]), int(plan[0][2]))
	stall._next_t = 0.0
	await wait(1.0)
	ok("очередь — не больше %d: четвёртый ждёт своего часа" % Balance.STALL_QUEUE, stall.queue.size() == Balance.STALL_QUEUE
			and int(_farm()["came"]) == 0, "в очереди %d" % stall.queue.size())
	var who: Dictionary = {}
	for c in stall.queue:
		who[int(c["who"])] = true
	ok("в очереди — разные котики, места — друг за другом", who.size() == Balance.STALL_QUEUE
			and Stall.place_px(1) - Stall.place_px(0) >= 26.0)
	# Хозяин далеко: прилавок закрыт, терпение не тает.
	await wait(Balance.STALL_ARRIVE)
	var home: Vector2 = player.global_position
	player.global_position = home + Vector2(float((Balance.STALL_REACH + 12) * World.TILE), 0.0)
	await wait(0.7)
	var left0: float = float(stall.queue[0]["left"])
	await wait(1.0)
	ok("хозяин дальше %d клеток — прилавок закрыт, терпение очереди не тает" % Balance.STALL_REACH,
			stall.why == Stall.Why.FAR and is_equal_approx(float(stall.queue[0]["left"]), left0)
			and stall.status_line().contains("просит"), "why %d" % stall.why)
	player.global_position = home
	player.vel = Vector2.ZERO
	await wait(0.7)
	var left1: float = float(stall.queue[0]["left"])
	await wait(0.6)
	ok("вернулся — прилавок открыт, терпение снова тает", stall.why == Stall.Why.OPEN and float(stall.queue[0]["left"]) < left1)
	stall._next_t = 999.0
	# Снял прилавок с очередью: серия заново, день не начинается сначала.
	_farm()["streak"] = 5
	_farm()["came"] = 2
	stall.dismantle()
	await wait(0.2)
	ok("снял прилавок с очередью — серия начинается заново", int(_farm()["streak"]) == 0 and _stall() == null)
	var again: Stall = _place("Stall", 6) as Stall
	await wait(0.7)
	ok("поставил заново — день не начинается сначала, сердечки при хозяине", again.queue.is_empty() and int(_farm()["came"]) == 2
			and int(_farm()["hearts"]) == 2 and again.hearts == 2 and again.why == Stall.Why.OPEN, "пришло %d" % int(_farm()["came"]))
	ok("первый покупатель нового прилавка — не сразу", again._next_t >= float(Balance.STALL_FIRST[0]) - 1.0, "%.1f" % again._next_t)
	again._next_t = 999.0


func _owners() -> void:
	var stall: Stall = _stall()
	# Второй прилавок того же хозяина закрыт; сняли первый — работает второй.
	var spare: Stall = _place("Stall", 10) as Stall
	await wait(0.7)
	ok("второй прилавок того же хозяина закрыт", spare.why == Stall.Why.SPARE and stall.why == Stall.Why.OPEN
			and spare.logic_hint().contains("закрыт") and spare.status_line().contains("один"), spare.logic_hint())
	remove_machine(spare.cell)
	# Звёзды: сердечко до звезды — строка герою; звёзды дают работников.
	_farm()["hearts"] = int(Farm.STAR_HEARTS[1]) - 1
	_farm()["sold"] = 5
	var c: Dictionary = stall._arrive(IDs.I.COAL, 5, 1)
	player.inv.add(IDs.I.COAL, 5)
	stall.interact(player)
	ok("сердечек хватило — прилавок получил вторую звезду, герою сказано, что открылось", int(c["st"]) == Stall.Cs.HAPPY
			and Farm.stars(int(_farm()["hearts"])) == 2 and note_has("получил звезду 2 из 5") and stall.stars_line().contains("Звёзд 2 из 5"),
			stall.stars_line())
	_farm()["streak"] = int(Balance.STALL_STREAK[0]) - 1
	var d: Dictionary = stall._arrive(IDs.I.COAL, 5, 1)
	player.inv.add(IDs.I.COAL, 5)
	stall.interact(player)
	ok("третий довольный подряд — серия: рыбок в полтора раза больше", int(d["st"]) == Stall.Cs.HAPPY and note_has("Серия 3!")
			and stall.streak == 3 and stall.stars_line().contains("в полтора раза"), stall.stars_line())
	var limits: Array = []
	for h in [0, int(Farm.STAR_HEARTS[2]), int(Farm.STAR_HEARTS[4])]:
		_farm()["hearts"] = int(h)
		limits.append(Workers.limit_of(player))
	ok("каждая звезда со второй — ещё один работник: на третьей — плюс два, на пятой — плюс четыре",
			limits == [Balance.WORKERS_PER_HERO, Balance.WORKERS_PER_HERO + 2, Balance.WORKERS_PER_HERO + 4]
			and Tr.shown(Workers._note_limit(player)).contains("%d работников" % (Balance.WORKERS_PER_HERO + 4)), str(limits))
	_farm()["hearts"] = 2
	ok("предел работников говорит, какая звезда откроет следующего", Tr.shown(Workers._note_limit(player)).contains("вторая звезда"),
			Tr.shown(Workers._note_limit(player)))
	await _queue_empty(stall)
	# Чужой прилавок: не забрать; хозяина нет в игре — закрыт.
	stall.owner_uid = _uid + 7
	stall.owner_nick = "Мурзик"
	await wait(0.7)
	ok("чужой прилавок не забрать; хозяина нет рядом — закрыт", Tr.shown(stall.pickup_denied_for(player)).contains("Мурзик")
			and not stall.mine(player) and stall.why == Stall.Why.FAR and stall.logic_hint().contains("хозяин далеко"),
			stall.logic_hint())
	stall.owner_uid = _uid
	var nobody: Stall = MachineBase.create("Stall") as Stall
	ok("ничей прилавок так и говорит", nobody.why == Stall.Why.NOBODY and nobody.logic_hint().contains("ничей"))
	nobody.free()
	await wait(0.7)
	# Чужая копилка и рабочее место спрашивают про того, кто снимает, а не про героя хоста.
	var pail: FishPail = MachineBase.create("Pail") as FishPail
	pail.owner_uid = _uid + 7
	ok("копилка: хозяину снять можно, чужому — нет (спрашивают про снимающего)", pail.pickup_denied_for(player) != ""
			and pail.pickup_denied() != "")
	pail.owner_uid = _uid
	ok("свою копилку снять можно", pail.pickup_denied_for(player) == "")
	pail.free()


# ------------------------------------------------------------------ ХОЗЯИН НЕ У ПРИЛАВКА

## Место в STALL_AT_CELLS + 1 клетке от прилавка: рядом (прилавок открыт), но уже не «у прилавка».
func _aside_pos() -> Vector2:
	var x: int = _bx + 6 + Balance.STALL_AT_CELLS + 1
	# За площадкой базы (bx + 17) пол не обязан быть ровным: стелем его сами.
	if not World.is_solid_cell(Vector2i(x, _base)):
		World.set_tile(x, _base, IDs.T.STONE)
	for y in [_row, _row - 1]:
		World.set_tile(x, y, IDs.T.AIR)
	return Vector2(float(x * World.TILE) + 8.0, float(_base * World.TILE) - 11.0)


func _stand(at: Vector2) -> void:
	player.global_position = at
	player.vel = Vector2.ZERO
	await wait(0.7)


## Сколько строк ленты содержат part.
func _notes_with(part: String) -> int:
	var n: int = 0
	for note in UI.hud.notes:
		if String(note.get("text", "")).contains(part):
			n += 1
	return n


## Хозяин копает под прилавком или ушёл на другой этаж: приходят только те, чей заказ лежит в
## сундуке, остальные ждут хозяина — и никто не уходит обиженным.
func _aside() -> void:
	var stall: Stall = _stall()
	var chest: Chest = World.machines.get(Vector2i(_bx + 7, _row)) as Chest
	var keep: Dictionary = _farm().duplicate(true)
	var home: Vector2 = player.global_position
	var away: Vector2 = _aside_pos()
	var flowers: Array = [IDs.I.FLOWER, 6, 1]
	var coal: Array = [IDs.I.COAL, 5, 1]
	var logs: Array = [IDs.I.LOG, 8, 1]
	# Уголь — в двух сундуках, три и два: без хозяина за ним приходят, как за пятью в одном (#1281).
	var side: Chest = _place("Chest", 8) as Chest
	chest_take_all(chest)
	stall.queue.clear()
	stall._next_t = 999.0
	player.remove_meta("stall_wait_taught")
	UI.hud.clear_notes()
	var st: Dictionary = _farm()
	st["plan"] = [flowers.duplicate(), coal.duplicate(), coal.duplicate(), logs.duplicate()]
	st["came"] = 0
	st["left"] = 0
	st["hearts"] = 0
	st["streak"] = 0
	st["half"] = 0
	chest.receive_item(IDs.I.COAL, 3)
	side.receive_item(IDs.I.COAL, 2)
	await _stand(away)
	ok("хозяин в %d клетках от прилавка: открыто, но встречать покупателей некому" % (Balance.STALL_AT_CELLS + 1),
			stall.why == Stall.Why.OPEN and stall.owner_away and not stall.remote and not stall.waits_owner,
			"why %d, не у прилавка %s" % [stall.why, stall.owner_away])
	# Первый по плану просит цветы, которых нет: вместо него приходит второй — за углём из сундука.
	var c: Dictionary = await _next_customer(stall)
	var sold: bool = await wait_until(func() -> bool: return int(c.get("st", 0)) == Stall.Cs.HAPPY,
			Balance.STALL_SERVE + 2.0)
	ok("без хозяина приходит тот, чей заказ в сундуках, — хоть по плану он второй; берёт сам из обоих, сердечко есть",
			sold and int(c.get("id", 0)) == IDs.I.COAL and bool(c.get("solo", false))
			and chest_count(chest, IDs.I.COAL) == 0 and chest_count(side, IDs.I.COAL) == 0
			and int(st["hearts"]) == 1 and int(st["came"]) == 1, str(c))
	remove_machine(side.cell)
	ok("план дня никого не потерял: цветы, уголь и брёвна — впереди, в прежнем порядке",
			st["plan"] == [coal, flowers, coal, logs], str(st["plan"]))
	await _queue_empty(stall)
	# Остальным отдать нечего: не приходят, пока хозяин не подойдёт, — и не уходят обиженными.
	stall._next_t = 0.05
	await wait(1.8)
	var row: String = String(((FarmBoard._stall(stall)["rows"] as Array)[0] as Dictionary)["text"])
	ok("остальные не приходят и не уходят обиженными: ждут хозяина", stall.queue.is_empty() and stall.waits_owner
			and int(st["came"]) == 1 and int(st["left"]) == 0 and int(st["hearts"]) == 1,
			"пришло %d, ушло %d" % [int(st["came"]), int(st["left"])])
	var asks: String = "%s, %s" % [Farm.order_text(IDs.I.FLOWER, 6), Farm.order_text(IDs.I.COAL, 5)]
	ok("хозяину сказано, почему тихо и что просят; доска хозяйства называет, кого ждут",
			note_has("Покупатели ждут тебя у прилавка: просят %s. Положи товар в сундук" % asks)
			and row == "ждут тебя у прилавка: %s" % asks, row)
	ok("подсказка и строка прилавка говорят то же", stall.logic_hint() == "Покупатели ждут хозяина у прилавка"
			and stall.status_line().contains("ждут хозяина у прилавка"), stall.logic_hint())
	# Двое просят одно и то же — хозяину это один запас: было «просят Уголь × 5, Уголь × 5».
	var plan: Array = st["plan"]
	st["plan"] = [flowers.duplicate(), coal.duplicate(), coal.duplicate(), logs.duplicate(), flowers.duplicate()]
	var once: String = "%s, %s" % [Farm.order_text(IDs.I.COAL, 10), Farm.order_text(IDs.I.LOG, 8)]
	ok("одну вещь просят двое — в строке она одна, на двоих", Farm.rest_text(stall.owner_uid) == once
			and Tr.shown(Farm.rest_word(stall.owner_uid)) == once, Farm.rest_text(stall.owner_uid))
	st["plan"] = plan
	# Уголь снова в сундуке, а в очереди за ним уже стоят: второй такой покупатель вдвоём не придёт.
	var promised: Dictionary = stall._arrive(IDs.I.COAL, 5, 1)
	chest.receive_item(IDs.I.COAL, 5)
	ok("на пять углей двое не придут: товар, за которым уже стоят, в счёт не идёт",
			stall._stocked_from(st["plan"], int(st["came"])) < 0, "%d" % stall._stocked_from(st["plan"], int(st["came"])))
	stall.queue.erase(promised)
	chest_take_all(chest)
	# Хозяин подошёл — покупатель пришёл за цветами, как раньше.
	await _stand(home)
	var d: Dictionary = await _next_customer(stall)
	ok("хозяин у прилавка — приходят и за тем, чего в сундуке нет", not stall.owner_away and not stall.waits_owner
			and int(d.get("id", 0)) == IDs.I.FLOWER and not bool(d.get("solo", true)) and int(st["came"]) == 2, str(d))
	player.inv.add(IDs.I.FLOWER, 6)
	stall.interact(player)
	ok("отдал из рюкзака — доволен", int(d.get("st", 0)) == Stall.Cs.HAPPY and int(st["hearts"]) == 2
			and int(st["streak"]) == 2, "сердечек %d" % int(st["hearts"]))
	await _queue_empty(stall)
	# Следующему тоже отдать нечего: хозяину — короткая строка, по одной на покупателя.
	await _stand(away)
	var short: String = "У прилавка ждут тебя: просят %s, %s." % [Farm.order_text(IDs.I.COAL, 5), Farm.order_text(IDs.I.LOG, 8)]
	var called: int = _notes_with(short)
	await _stand(home)
	await _stand(away)
	ok("о следующем ждущем — короткая строка, и одна: шаг туда-сюда через границу её не повторяет",
			called == 1 and _notes_with("У прилавка ждут тебя") == 1 and stall.waits_owner,
			"строк %d, потом %d" % [called, _notes_with("У прилавка ждут тебя")])
	# Товар забрали, пока покупатель шёл к нему сам: ждёт без обид, а к ночи идёт домой.
	chest.receive_item(IDs.I.COAL, 5)
	await _stand(away)
	var n0: int = int(st["came"])
	stall._next_t = 0.05
	await wait_until(func() -> bool: return int(st["came"]) > n0, 3.0)
	var e: Dictionary = stall.queue[stall.queue.size() - 1] if not stall.queue.is_empty() else {}
	chest_take_all(chest)
	await wait(Balance.STALL_ARRIVE + 0.8)
	var left0: float = float(e.get("left", -1.0))
	await wait(1.0)
	ok("товар забрали из-под носа у того, кто пришёл сам: ждёт, терпение стоит", int(e.get("st", 0)) == Stall.Cs.WAIT
			and bool(e.get("solo", false)) and stall._held(e) and is_equal_approx(float(e.get("left", 0.0)), left0),
			"st %d, терпение %.1f → %.1f" % [int(e.get("st", 0)), left0, float(e.get("left", 0.0))])
	Game.time_of_day = 0.8
	var went: bool = await wait_until(func() -> bool: return int(e.get("st", 0)) == Stall.Cs.SAD, 2.0)
	ok("к ночи он идёт домой без обид: никто не «ушёл», сердечки и серия целы", went and int(st["left"]) == 0
			and int(st["hearts"]) == 2 and int(st["streak"]) == 2 and not note_has("ушёл без покупки"),
			"ушло %d, серия %d" % [int(st["left"]), int(st["streak"])])
	await _queue_empty(stall)
	# Как было до проверки: день, сердечки и серия — прежние, хозяин у прилавка.
	Game.time_of_day = 0.2
	chest_take_all(chest)
	stall.queue.clear()
	Game.farm[_uid] = keep
	stall._next_t = 999.0
	await _stand(home)


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _net_and_save() -> void:
	var stall: Stall = _stall()
	var c: Dictionary = stall._arrive(IDs.I.IRON_INGOT, 3, 2)
	c["st"] = Stall.Cs.WAIT
	c["left"] = float(c["full"]) * 0.5
	c["solo"] = true
	stall.streak = 6
	stall.forecast = [IDs.I.APPLE, IDs.I.COAL]
	stall.waits_owner = true
	var twin: Stall = MachineBase.create("Stall") as Stall
	var used: int = twin.apply_net_state(stall.net_state())
	var tc: Dictionary = twin.queue[0] if twin.queue.size() == 1 else {}
	ok("запись сети прилавка читается обратно: хозяин, сердечки, серия, прогноз, очередь",
			used == stall.net_state().size() and twin.owner_uid == Chest.owner_tag(stall.owner_uid) and twin.hearts == stall.hearts
			and twin.streak == 6 and twin.why == stall.why and twin.side == stall.side and twin.forecast == stall.forecast
			and twin.has_chest == stall.has_chest and twin.waits_owner and not tc.is_empty() and int(tc["id"]) == IDs.I.IRON_INGOT
			and int(tc["n"]) == 3 and int(tc["who"]) == int(c["who"]) and int(tc["st"]) == Stall.Cs.WAIT
			and absf(float(tc["left"]) - float(c["left"])) < 2.0, "прочитано %d из %d" % [used, stall.net_state().size()])
	# Клиент между пакетами сам считает терпение; тот же покупатель не прыгает на место.
	tc["x"] = 33.0
	twin._client_tick(1.0)
	var smooth: float = float(twin.queue[0]["left"])
	twin.apply_net_state(stall.net_state())
	ok("клиент считает терпение сам, а покупатель после пакета остаётся на своём месте",
			float(twin.queue[0]["left"]) == smooth and float(twin.queue[0]["x"]) == 33.0, "%.1f" % float(twin.queue[0]["left"]))
	twin.free()
	var copy: Stall = MachineBase.create("Stall") as Stall
	copy.load_state(stall.save_state())
	ok("сохранение помнит хозяина и очередь — и того, кто пришёл без хозяина", copy.owner_uid == stall.owner_uid
			and copy.queue.size() == 1 and int(copy.queue[0]["id"]) == IDs.I.IRON_INGOT and int(copy.queue[0]["price"]) == 2
			and is_equal_approx(float(copy.queue[0]["left"]), float(c["left"])) and bool(copy.queue[0]["solo"]))
	# Сохранение до правки: в строке покупателя девять чисел — он считается пришедшим при хозяине.
	var old: Dictionary = stall.save_state()
	((old["queue"] as Array)[0] as Array).resize(9)
	copy.load_state(old)
	ok("старое сохранение очереди читается: покупатель — обычный", copy.queue.size() == 1
			and not bool(copy.queue[0]["solo"]) and int(copy.queue[0]["id"]) == IDs.I.IRON_INGOT)
	copy.free()
	var saved = Game.save_state().get("farm", {})
	var back: Dictionary = Farm.clean((saved as Dictionary).get(_uid, {})) if saved is Dictionary else {}
	ok("хозяйство пишется в сохранение мира: сердечки, план дня, клетка прилавка", back.get("hearts", -1) == _farm()["hearts"]
			and back.get("plan", []) == _farm()["plan"] and back.get("cell") == stall.cell and int(back.get("day", -1)) == Game.day_number,
			str(back))
	ok("мусор в файле не ломает хозяйство", Farm.clean("нет") == Farm.fresh()
			and (Farm.clean({"plan": [[999999, 1, 1], "x"], "hearts": 1000})["plan"] as Array).is_empty()
			and int(Farm.clean({"hearts": 1000})["hearts"]) == int(Farm.STAR_HEARTS[4]))
	stall.queue.clear()
	stall.streak = int(_farm()["streak"])
	stall.waits_owner = false


# ------------------------------------------------------------------ ПОДСКАЗКИ

func _hints() -> void:
	var stall: Stall = _stall()
	var worst: Array[String] = []
	for g in Farm.GOODS:
		worst.append("[E] — отдать: %s" % Farm.order_text(int(g[0]), int(g[1])))
		worst.append("[E] — просят: %s" % Farm.order_text(int(g[0]), int(g[1])))
	for w in [Stall.Why.OPEN, Stall.Why.NIGHT, Stall.Why.DONE, Stall.Why.FAR, Stall.Why.SPARE, Stall.Why.NOBODY, Stall.Why.CLOSED]:
		var probe: Stall = MachineBase.create("Stall") as Stall
		probe.why = int(w)
		worst.append(probe.logic_hint())
		probe.has_chest = true
		worst.append(probe.logic_hint())
		probe.free()
	var asked: Stall = MachineBase.create("Stall") as Stall
	asked.why = Stall.Why.OPEN
	asked.waits_owner = true
	worst.append(asked.logic_hint())
	asked.free()
	var cut: Array[String] = []
	for h in worst:
		var full: String = h + " · [X] — забрать"
		if UI.hud._fit_text(full, UI.FONT["body"], 584.0) != full:
			cut.append(full)
	ok("подсказки прилавка (%d) влезают в плашку ПК целиком" % worst.size(), cut.is_empty(), " | ".join(cut))
	ok("описание прилавка — в подсказке предмета", ItemNotes.about(IDs.I.STALL).contains("покупатели"))
	# Телефон: пока покупатель ждёт, плашка говорит, что он просит, а не «Забрать».
	player.global_position = World.cell_to_world(Vector2i(_bx + 5, _row))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(stall.global_position)
	var touch0: bool = UI.touch_on
	UI.touch_on = true
	await wait(0.4)
	var idle: String = String(UI.hud._plate_text())
	var c: Dictionary = stall._arrive(IDs.I.IRON_INGOT, 3, 2)
	c["st"] = Stall.Cs.WAIT
	await wait(0.4)
	var busy: String = String(UI.hud._plate_text())
	UI.touch_on = touch0
	ok("телефон: у пустого прилавка плашка — «Забрать», при покупателе — что он просит", idle.begins_with("Забрать")
			and busy == "[E] — просят: %s" % Farm.order_text(IDs.I.IRON_INGOT, 3), "«%s» → «%s»" % [idle, busy])
	await wait(0.3)
	ok("компьютер: подсказка и [X] — забрать", String(UI.hud.hint_text) == busy + " · [X] — забрать", "«%s»" % UI.hud.hint_text)
	stall.queue.clear()
	aim(player.global_position + Vector2(0.0, -60.0))


func _cleanup() -> void:
	for dx in [6, 7, 10]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			if m is Stall:
				(m as Stall).queue.clear()
			if m is Chest:
				chest_take_all(m)
			remove_machine(Vector2i(_bx + dx, _row))
	Game.farm.clear()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
