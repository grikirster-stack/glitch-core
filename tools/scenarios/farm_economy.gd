extends ScenarioBase
## Хозяйство: экономика большого предприятия (вопросы плейтеста, #602; владелец, декабрь 2026:
## «продолжаем улучшать геймплей и экономику»).
##  * спрос прилавка: каждый второй покупатель дня просит то, что лежит в сундуках у прилавка
##    и чего хватит на заказ; остальные — как раньше; тот же день и тот же запас — тот же
##    план; товар не по звёздам в счёт не идёт; прилавок считает запас сам — и для плана дня,
##    и для прогноза на завтра; в прогнозе чаще просимое — выше, поровну — в порядке плана;
##  * тележка: E с вещью из сундука за ней в лапе — образец груза, тележка возит только её; та
##    же вещь ещё раз — всё подряд; с чем попало в лапе E и подсказка обычные; подсказка
##    говорит, что сделает E; чужую тележку не перенастроить; образец в сохранении и сети;
##  * пределы: WORKERS_PER_HERO работников и ещё по одному за каждую звезду прилавка со второй;
##  * подписи над работниками на телефоне крупнее.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	Game.workers_waiting.clear()
	await wait(0.3)
	_plan_from_stock()
	_forecast_order()
	await _stall_stock()
	await _cart_sample()
	_limits()
	_labels()
	_cleanup()
	finish()


func _at(dx: int) -> Vector2i:
	return Vector2i(_bx + dx, _row)


func _place(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _at(dx), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _farm() -> Dictionary:
	return Farm.state(_uid)


## Сколько заказов плана — на предмет id.
func _orders(plan: Array, id: int) -> int:
	var n: int = 0
	for g in plan:
		if int(g[0]) == id:
			n += 1
	return n


func _income(plan: Array) -> int:
	var n: int = 0
	for g in plan:
		n += int(g[2])
	return n


## В лапу героя — одна вещь id (IDs.I.NONE — пустая лапа).
func _hold(id: int) -> void:
	player.inv.selected = 0
	player.inv.slots[0] = ItemStack.new(id, 1) if id != IDs.I.NONE else ItemStack.new()


# ------------------------------------------------------------------ СПРОС ИЗ СУНДУКОВ

func _plan_from_stock() -> void:
	var coal: int = IDs.I.COAL
	var days: int = 24
	var twice: int = 0
	var never: int = 0
	var once: int = 0
	var same: bool = true
	var income: bool = true
	var stars_only: bool = true
	for s in days:
		var plain: Array = Farm.make_plan(500 + s, 1, Biomes.MEADOW)
		var stocked: Array = Farm.make_plan(500 + s, 1, Biomes.MEADOW, {coal: 10})
		if _orders(plain, coal) == 0:
			never += 1
		if _orders(stocked, coal) == 2:
			twice += 1
		if _orders(Farm.make_plan(500 + s, 1, Biomes.MEADOW, {coal: 5}), coal) >= 1:
			once += 1
		if stocked != Farm.make_plan(500 + s, 1, Biomes.MEADOW, {coal: 10}) or plain != Farm.make_plan(500 + s, 1, Biomes.MEADOW, {}):
			same = false
		if _income(stocked) != _income(plain) or stocked.size() != plain.size():
			income = false
		# Стекло новичку не продать: такой запас план не меняет.
		if Farm.make_plan(500 + s, 1, Biomes.MEADOW, {IDs.I.GLASS: 50}) != plain:
			stars_only = false
	ok("в сундуках уголь на два заказа — его просят двое из четырёх, в любой день", twice == days and Farm.STOCK_EVERY == 2,
			"%d из %d" % [twice, days])
	ok("без запаса уголь спрашивают не каждый день", never > 0, "дней без угля %d из %d" % [never, days])
	ok("запаса на один заказ — хотя бы один покупатель за ним придёт", once == days, "%d из %d" % [once, days])
	ok("тот же день и тот же запас — тот же план; пустой запас — план как раньше", same)
	ok("покупателей столько же, и платят они столько же: запас меняет товар, а не доход", income)
	ok("товар не по звёздам в счёт не идёт: стекло у новичка не спросят", stars_only)


## Прогноз на завтра: чаще просят — выше, поровну — как в плане. Раньше место товара искали в том
## самом массиве, который сортируется, и товары с равным числом заказов путались.
func _forecast_order() -> void:
	var wrong: PackedStringArray = []
	for mask in 16:
		var plan: Array = []
		var twice: Array = []
		var once: Array = []
		for k in 4:
			var id: int = 10 * (k + 1)
			var orders: int = 2 if mask & (1 << k) else 1
			for n in orders:
				plan.append([id, 1, 1])
			(twice if orders == 2 else once).append(id)
		var want: Array = (twice + once).slice(0, 3)
		var got: Array = Farm.top_items(plan)
		if got != want:
			wrong.append("%s вместо %s" % [str(got), str(want)])
	ok("прогноз на завтра: чаще просят — выше, поровну — в порядке плана", wrong.is_empty(),
			"не так %d из 16: %s" % [wrong.size(), "; ".join(wrong)])


func _stall_stock() -> void:
	# Сундук с углём стоит до прилавка: план первого дня составляется уже по запасу.
	var chest: Chest = _place("Chest", 5) as Chest
	Workplace.stow(chest, IDs.I.COAL, 20)
	Workplace.stow(chest, IDs.I.SAND, 30)
	var stall: Stall = _place("Stall", 4) as Stall
	stall._next_t = 999.0
	await wait(0.8)
	stall._next_t = 999.0
	ok("прилавок считает, что лежит в сундуках рядом", int(stall.stock().get(IDs.I.COAL, 0)) == 20
			and int(stall.stock().get(IDs.I.SAND, 0)) == 30, str(stall.stock()))
	ok("план дня составлен по запасу: уголь спросят двое, песок (не товар) — никто",
			_orders(_farm()["plan"], IDs.I.COAL) == 2 and _orders(_farm()["plan"], IDs.I.SAND) == 0, str(_farm()["plan"]))
	# Покупатели дня «пришли» — прилавок составляет прогноз на завтра, тоже по запасу.
	_farm()["came"] = (_farm()["plan"] as Array).size()
	await wait(0.8)
	# Чаще угля завтра не просят ничего; другой товар с двумя заказами может стоять раньше (сид 8080).
	ok("прогноз на завтра — по тому, что лежит в сундуке сейчас: уголь — среди первых", stall.why == Stall.Why.DONE
			and Farm.has_next(_uid) and _orders(_farm()["next"], IDs.I.COAL) == 2
			and stall.forecast.has(IDs.I.COAL) and _orders(_farm()["next"], int(stall.forecast[0])) == 2,
			"план %s, прогноз %s" % [str(_farm()["next"]), str(stall.forecast)])
	# План на завтра уже есть: запас дальше не пересчитывается и план не меняется.
	var next: Array = (_farm()["next"] as Array).duplicate(true)
	for s in chest.slots:
		s.take(s.count)
	await wait(0.8)
	ok("план на завтра до утра не меняется, даже если сундук опустел", _farm()["next"] == next)
	stall.queue.clear()
	stall.seller.worker = 0
	remove_machine(_at(4))
	remove_machine(_at(5))
	Game.farm.clear()


# ------------------------------------------------------------------ ОБРАЗЕЦ ТЕЛЕЖКИ

func _cart_sample() -> void:
	var src: Chest = _place("Chest", 9) as Chest
	var cart: WorkCart = _place("Cart", 10, 0) as WorkCart
	var dst: Chest = _place("Chest", 13) as Chest
	Workplace.stow(src, IDs.I.STONE, 8)
	Workplace.stow(src, IDs.I.COAL, 8)
	# С чем попало в лапе тележка ведёт себя как раньше: образец — только вещь из её сундука.
	_hold(IDs.I.LAMP)
	var plain: String = cart.logic_hint()
	cart.interact(player)
	ok("вещь, которой нет в сундуке за тележкой, — не образец: подсказка и E обычные", cart.only == IDs.I.NONE
			and plain == "Тележка ждёт котика-ниндзя · ПКМ — повернуть", plain)
	_hold(IDs.I.COAL)
	var hint: String = cart.logic_hint()
	ok("с вещью из сундука в лапе подсказка тележки говорит, что сделает E", hint == "[E] — возить только: уголь"
			and (hint + " · [X] — забрать").length() <= 60, hint)
	cart.interact(player)
	ok("E с вещью в лапе — образец груза", cart.only == IDs.I.COAL and note_has("возит только: уголь"))
	ok("та же вещь в лапе — подсказка: E снимет образец", cart.logic_hint() == "[E] — возить всё подряд", cart.logic_hint())
	_hold(IDs.I.NONE)
	cart.hire(player, 3)
	var hauled: bool = await wait_until(func() -> bool: return chest_count(dst, IDs.I.COAL) >= 8, 30.0)
	ok("тележка с образцом возит только его: уголь уехал, камень остался", hauled and chest_count(dst, IDs.I.STONE) == 0
			and chest_count(src, IDs.I.STONE) == 8, "угля %d, камня в пути %d" % [chest_count(dst, IDs.I.COAL), chest_count(dst, IDs.I.STONE)])
	await wait_until(func() -> bool: return cart.state == Workplace.St.IDLE and cart.why == Workplace.Why.NOTHING, 8.0)
	ok("образца в сундуке больше нет — «нечего везти», хотя камень лежит", cart.why == Workplace.Why.NOTHING
			and cart.why_short() == "нечего везти" and cart.work_why() == Workplace.Why.NOTHING, cart.why_short())
	ok("E пустой лапой говорит, что возит тележка", cart.status_line().contains("Возит только: уголь"), cart.status_line())
	var twin: WorkCart = MachineBase.create("Cart") as WorkCart
	var used: int = twin.apply_net_state(cart.net_state())
	var copy: WorkCart = MachineBase.create("Cart") as WorkCart
	copy.load_state(cart.save_state())
	ok("образец — в записи сети и в сохранении", used == cart.net_state().size() and twin.only == IDs.I.COAL
			and copy.only == IDs.I.COAL, "прочитано %d из %d" % [used, cart.net_state().size()])
	twin.free()
	copy.free()
	# Чужую тележку образцом не перенастроить.
	var mine_uid: int = cart.owner_uid
	cart.owner_uid = mine_uid + 7
	_hold(IDs.I.STONE)
	cart.interact(player)
	ok("чужой тележке образец не показать", cart.only == IDs.I.COAL)
	cart.owner_uid = mine_uid
	# Та же вещь ещё раз — снова всё подряд.
	_hold(IDs.I.COAL)
	cart.interact(player)
	_hold(IDs.I.NONE)
	var all: bool = await wait_until(func() -> bool: return chest_count(dst, IDs.I.STONE) >= Balance.CART_LOAD, 15.0)
	ok("та же вещь ещё раз — тележка снова возит всё подряд: камень поехал", cart.only == IDs.I.NONE and all
			and note_has("снова возит всё подряд"), "камня %d" % chest_count(dst, IDs.I.STONE))
	cart.worker = 0
	for dx in [9, 10, 13]:
		var m = World.machines.get(_at(dx))
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		remove_machine(_at(dx))


# ------------------------------------------------------------------ ПРЕДЕЛЫ И ПОДПИСИ

func _limits() -> void:
	var limits: Array = []
	for star in range(1, Farm.STARS_MAX + 1):
		_farm()["hearts"] = int(Farm.STAR_HEARTS[star - 1])
		limits.append(Workers.limit_of(player))
	var base: int = Balance.WORKERS_PER_HERO
	ok("работников — %d, и ещё по одному за каждую звезду прилавка со второй" % base,
			limits == [base, base + 1, base + 2, base + 3, base + 4] and base == 4, str(limits))
	_farm()["hearts"] = 0
	ok("строка о пределе называет звезду, которая откроет следующего", Tr.shown(Workers._note_limit(player)).contains("вторая звезда")
			and Tr.shown(Workers._note_limit(player)).contains("%d работника" % base), Tr.shown(Workers._note_limit(player)))
	_farm()["hearts"] = int(Farm.STAR_HEARTS[Farm.STARS_MAX - 1])
	ok("на пятой звезде больше открывать нечего", not Tr.shown(Workers._note_limit(player)).contains("звезда"), Tr.shown(Workers._note_limit(player)))
	var gifts: int = 0
	for star in range(2, Farm.STARS_MAX + 1):
		if String(Farm.STAR_GIFTS[star - 1]).contains("ещё один работник"):
			gifts += 1
	ok("каждая новая звезда говорит, что открыла работника", gifts == Farm.STARS_MAX - 1)
	Game.farm.clear()


func _labels() -> void:
	var was: bool = UI.touch_on
	UI.touch_on = false
	var desk: float = Workers.label_scale()
	UI.touch_on = true
	var phone: float = Workers.label_scale()
	UI.touch_on = was
	ok("подписи над работниками на телефоне крупнее в полтора раза", desk == 1.0 and phone == Balance.WORLD_LABEL_TOUCH
			and phone >= 1.5, "%.1f и %.1f" % [desk, phone])


func _cleanup() -> void:
	for dx in range(1, 18):
		var m = World.machines.get(_at(dx))
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			remove_machine(_at(dx))
	_hold(IDs.I.NONE)
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
