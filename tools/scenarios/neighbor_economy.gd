extends ScenarioBase

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const SHIFTS := 12
## Дворы игрока для замера тренировки (NeighborFair.drill_with), очков за смену: один рыбак (как у
## Снежка в начале), пруд и прилавок, три дела (зонд двора 20.12.2026: 19,3 и 22,9), два двора между
## ними и потолком и двор на потолке (три дела по шесть рыбок, по работнику на каждом —
## docs/economy.md, «Ярмарка соседей»).
const YARDS: Array = [16, 19, 23, 30, 40, 51]


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


func run() -> void:
	# Между сценариями раннер снимает набор мира. Для отдельного замера
	# с --world= возвращаем карту и длительность смены этого сервера.
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--world="):
			continue
		var error: String = WorldPack.apply_text(WorldPack.read_file(arg.trim_prefix("--world=")))
		if error != "":
			ok("прочитан файл мира", false, error)
			finish()
			return
		World.biome = WorldPack.biome()
		regen_world(int(scene.get("seed_value")))
		Game.reset_run()
		Threat.reset()
		Game.tasks_total = World.terminals.size()
		player.global_position = World.spawn_point
		print("ДВОРЫ ", WorldPack.title(), " · сид ", World.world_seed, " · секунд в смене ", Game.cycle_seconds())
		break
	_market_budget()
	_first_parcel()
	Game.rivalry_pilot = false
	if not Game.fair.command(player, Fair.Act.JOIN)["ok"]:
		ok("для соседей нашлось место", false)
		finish()
		return
	var lots: Dictionary = Game.fair.sites.lots
	# Замер роста Ириски (#1516): с --grown-shop=N она выросла с первого дня на N шагов (1 — сад, 2 —
	# ещё и заводная пекарня; FairYards.shop_level). --grown-shop без числа — сад.
	var shop: int = 0
	for arg in OS.get_cmdline_user_args():
		if arg == "--grown-shop" or arg.begins_with("--grown-shop="):
			shop = clampi(int(arg.get_slice("=", 1)) if arg.contains("=") else 1, 0, 2)
	if shop > 0:
		var grew: bool = Game.fair.sites.grow_shop() and (shop < 2 or Game.fair.sites.grow_bakery())
		ok("Ириска выросла с первого дня на %d из 2 шагов" % shop, grew and Game.fair.sites.shop_level() == shop)
	# Замер роста Снежка (#1516): с --grown-snow=N он вырос с первого дня на N шагов (1 — пруд больше,
	# 2 — ещё и почта, 3 — вторая удочка под световой схемой; FairYards.fisher_level).
	var snow: int = 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--grown-snow="):
			snow = clampi(int(arg.trim_prefix("--grown-snow=")), 0, 3)
	if snow > 0:
		var sites = Game.fair.sites
		var grown: bool = sites.grow_pond() and (snow < 2 or sites.grow_mail()) and (snow < 3 or sites.grow_light())
		ok("Снежок вырос с первого дня на %d из 3 шагов" % snow, grown and sites.fisher_level() == snow)
	var pond: Vector2i = lots[Fair.ANGLER]
	var market: Vector2i = lots[Fair.MERCHANT]
	var rod: WorkRod = World.machines[pond + Fair.Sites.ROD]
	var seller: Stall = World.machines[market + Fair.Sites.SHOP]
	var basket: WorkBasket = World.machines[market + Fair.Sites.BASKET]
	var mail: MailPad = World.machines[market + Fair.Sites.PAD]
	var box: Chest = World.machines[market + Fair.Sites.STORE]
	# Почта выросшего Снежка работает в том же прогоне, что и постройки соседей.
	var snow_extra: Array = []
	var snow_pad = World.machines.get(pond + Fair.Sites.FISHER_PAD)
	if snow_pad != null:
		snow_extra.append(snow_pad)
	# Третий шаг: вторая удочка ждёт приказа датчика — лучи пересчитываем каждую секунду прогона.
	for d in [Fair.Sites.FISHER_EMBER, Fair.Sites.FISHER_SENSOR, Fair.Sites.FISHER_ROD2]:
		if snow >= 3:
			snow_extra.append(World.machines[pond + d])
	# Пекарня Ириски: печка и датчик — раз в секунду, лучи и котик — в каждый такт логики.
	var bakery: Dictionary = {}
	if shop >= 2:
		for part in Fair.Sites.BAKERY:
			bakery[part] = World.machines[market + Fair.Sites.BAKERY[part]]
	var fruit: int = Biomes.local_item(World.biome, IDs.I.APPLE)
	# Стартовый запас — 30 штук товара этого края; первая посылка могла уже взять из него свою часть.
	var other_goods: int = 0
	for s in box.slots:
		if not s.is_empty() and int(s.id) != fruit and int(s.id) != IDs.I.COAL:
			other_goods += int(s.count)
	ok("стартовый запас — товар этого края, первая посылка взяла из него часть",
			Stall.chest_count(box, fruit) > 0 and Stall.chest_count(box, fruit) < 30 and other_goods == 0,
			"%d из 30, чужих товаров %d" % [Stall.chest_count(box, fruit), other_goods])
	ok("первая посылка Ириски уже в пути: ракета улетела накануне", bool(Mail.state(Fair.Sites.TRADER_UID)["away"]))
	var fisher: FishPail = World.machines[pond]
	var merchant: FishPail = World.machines[market]
	var caught := 0
	var sold := 0
	var shipped := 0
	var salaries := 0
	var scores := [0, 0]
	var fixed_stall := 0
	# Тренировка: в скольких окнах из трёх смен сосед «намного слабее» двора каждого уровня.
	var windows := 0
	# Ровные смены соседей (Mail.drips): очки каждой смены — для разброса.
	var series := [[], []]
	var drills := [[0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0]]
	# Первую посылку Ириска отправила накануне (Mail.set_out): первая ставка — почта, если половина её
	# оплаты набирает на бонус.
	var expected_focus := 2 if Game.fair.sites.expects_mail(Fair.FOCUS_MIN) else 1
	_dawn()
	for shift in SHIFTS:
		var snow_order: Dictionary = Mail.state(Fair.Sites.FISHER_UID)
		var start: int = fisher.fish + int(snow_order["till"])
		var order: Dictionary = Mail.state(Fair.Sites.TRADER_UID)
		var opening: int = merchant.fish + int(order["till"])
		for second in roundi(Game.cycle_seconds()):
			Game.time_of_day = Game.play_phase(float(second) / WorldPack.day_length())
			Game.game_time += 1.0
			Game._tick_flora(1.0)
			Fishery.tick(Balance.DAY_LENGTH / Balance.PLAY_CYCLE)
			rod._process(1.0)
			mail._process(1.0)
			seller._process(1.0)
			seller.seller._process(1.0)
			basket._process(1.0)
			for m in snow_extra:
				m._process(1.0)
			if snow >= 3 or shop >= 2:
				World.beams.rebuild()
			if shop >= 2:
				_bakery_second(bakery)
		var books: Array = Game.fair.save_state()["yards"]
		var lake_cash: Array = books[0]["cash"]
		var stall_cash: Array = books[1]["cash"]
		ok("ставка сделана по отправленному вчера заказу, смена %d" % (shift + 1), books[1]["focus"] == expected_focus)
		fixed_stall += Fair.points(stall_cash, 1)
		caught += int(lake_cash[0])
		sold += int(stall_cash[1])
		shipped += int(stall_cash[2])
		salaries += int(stall_cash[3])
		ok("выручка Снежка минус зарплаты равна росту казны, смена %d" % (shift + 1),
				fisher.fish + int(snow_order["till"]) - start == lake_cash[0] + lake_cash[1] + lake_cash[2] - lake_cash[3]
				and (lake_cash[3] == Balance.WORKER_PAY or (snow >= 3 and lake_cash[3] == 2 * Balance.WORKER_PAY)))
		ok("перевод из почты в копилку не удваивает выручку, смена %d" % (shift + 1),
				merchant.fish + int(order["till"]) - opening == stall_cash[1] + stall_cash[2] - stall_cash[3])
		if shift == 0:
			ok("продавец торгует уже в первую смену", stall_cash[1] > 0)
		var closing := [fisher.fish, merchant.fish, Stall.chest_count(box, fruit), basket.moved]
		var room: int = Balance.MAIL_TILL - int(order["till"])
		var expected_pay: int = int(order["waiting"]) + (int(order["due"]) if order["away"] else 0)
		# Почта соседей зачисляет на рассвете половину ждущего (Mail.drips): ставка — на эту долю.
		if Mail.drips(Fair.Sites.TRADER_UID):
			expected_pay = Mail.drip_share(expected_pay)
		expected_focus = 2 if mini(room, expected_pay) >= Fair.FOCUS_MIN else 1
		_dawn()
		var rows: Array = Game.fair.view(player)["rows"]
		var a: int = rows[0]["history"].back()
		var b: int = rows[1]["history"].back()
		ok("очки рассчитаны только по закрытой смене %d" % (shift + 1),
				a == Fair.points(lake_cash, 0) and b == Fair.points(stall_cash, books[1]["focus"]))
		scores[0] += a
		scores[1] += b
		series[0].append(a)
		series[1].append(b)
		if rows[0]["history"].size() >= Fair.WINDOW and rows[1]["history"].size() >= Fair.WINDOW:
			windows += 1
			for bot in 2:
				var history: Array = rows[bot]["history"]
				for level in YARDS.size():
					var yard: int = YARDS[level]
					if Fair.drill_with([yard, yard, yard], history.size(), Fair.best_shift(history)):
						drills[bot][level] += 1
		if shift == 1:
			ok("Ириска не начинает с пустой смены: первая посылка вернулась с оплатой на первом рассвете",
					series[1][0] > 0 and scores[1] > series[1][0], "по сменам %s" % str(series[1]))
		print("СМЕНА ", shift + 1, " ", lake_cash, " ", stall_cash, " остатки ", closing, " очки ", [a, b])
		if shop >= 2:
			var oven: Oven = bakery["oven"]
			print("  ПЕКАРНЯ испечено ", oven.made, " припасы ", oven.stock, " пирогов в ящике ",
					bakery["box"].have(Oven.item_of(oven.bake)), " плодов ", Stall.chest_count(bakery["chest"], bakery["console"].want_id),
					" угля в огоньке ", bakery["ember"].coal)
	print("ХОЗЯЙСТВА улов ", caught, " прилавок ", sold, " почта ", shipped, " зарплаты лавки ", salaries,
			" очки ", scores, " при постоянной ставке на прилавок ", fixed_stall)
	ok("планирование Ириски не уступает постоянной ставке на прилавок", scores[1] >= fixed_stall)
	print("РАЗБРОС смен · Снежок ", _spread(series[0]), " · Ириска ", _spread(series[1]))
	ok("рыбак ловит и сохраняет запас рыбы", caught > SHIFTS and Fishery.count(rod.body()) >= 2)
	ok("выручка торговки окупила обе зарплаты", sold + shipped >= salaries and salaries == 2 * SHIFTS * Balance.WORKER_PAY)
	ok("оба соседа набирают очки за работу", scores[0] > 0 and scores[1] > 0)
	# Тренировка (ADR-034): новичку соседи — соперники, двору у потолка — тренировка без флажка.
	print("ТРЕНИРОВКА окон ", windows, " · двор ", YARDS, " очков · Снежок ", drills[0], " Ириска ", drills[1])
	ok("двору с одним рыбаком оба соседа — соперники во всех окнах смен", windows > 0 and drills[0][0] == 0 and drills[1][0] == 0,
			"Снежок %d, Ириска %d из %d" % [drills[0][0], drills[1][0], windows])
	var top: int = YARDS.size() - 1
	ok("двору на потолке оба соседа — тренировка во всех окнах смен", drills[0][top] == windows and drills[1][top] == windows,
			"Снежок %d, Ириска %d из %d" % [drills[0][top], drills[1][top], windows])
	_mail_limit()
	finish()


## Секунда пекарни: десять тактов логики — мигалка, луч, котик. В игре их ведёт кадр.
func _bakery_second(bakery: Dictionary) -> void:
	for part in ["ember", "sensor", "oven"]:
		bakery[part]._process(1.0)
	for k in Balance.LOGIC_HZ:
		World.beams.clock(Game.game_time - 1.0 + float(k + 1) / float(Balance.LOGIC_HZ))
		if World.beams.dirty:
			World.beams.rebuild()
		bakery["console"]._process(1.0 / float(Balance.LOGIC_HZ))


## Посылка кануна (Mail.set_out) уходит в любом мире: восемь краёв, по сорок миров в каждом. Раньше
## она ждала, что вчерашний заказ сам попадёт на плоды Ириски, и не ушла в 25 мирах из 48 (#1516).
func _first_parcel() -> void:
	const UID := 990001
	var biome: String = World.biome
	var world_seed: int = World.world_seed
	var stuck: Array = []
	var yesterday: int = 0
	for b in Biomes.ORDER:
		World.biome = b
		var fruit: int = Biomes.local_item(b, IDs.I.APPLE)
		for s in range(1, 41):
			World.world_seed = s
			var box: Chest = Chest.new()
			Workplace.stow(box, fruit, 30)
			Workplace.stow(box, IDs.I.COAL, 4)
			Game.farm.erase(UID)
			if Mail.ready(Mail.make_orders(Mail._seed(UID, 0), b, {}), box).has(true):
				yesterday += 1
			var res: Dictionary = Mail.set_out(UID, 1, box)
			var st: Dictionary = Mail.state(UID)
			if (res["sent"] as Array).is_empty() or not bool(st["away"]) or int(st["due"]) < Fair.FOCUS_MIN \
					or int(st["day"]) != 1 or (st["orders"] as Array).size() != Balance.MAIL_ORDERS \
					or Stall.chest_count(box, fruit) >= 30:
				stuck.append([b, s])
			box.free()
	Game.farm.erase(UID)
	World.biome = biome
	World.world_seed = world_seed
	ok("посылка кануна уходит в любом мире всех восьми краёв", stuck.is_empty() and yesterday < 40 * Biomes.ORDER.size(),
			"не ушла в %s; вчерашний заказ сам подошёл в %d из %d" % [str(stuck.slice(0, 5)), yesterday,
			40 * Biomes.ORDER.size()])


func _market_budget() -> void:
	var fruit: int = Biomes.local_item(World.biome, IDs.I.APPLE)
	var plan_seed: int = 17
	var fruit_order: Array = [fruit, 5, 1]
	var full: Dictionary = {fruit: 15}
	var high: Array = Farm.make_plan(plan_seed, 4, World.biome, full)
	ok("четыре звезды: плоды с полной полки берут двое, богатый — двойную порцию за двойную цену",
			high.size() == 4 and high.count(fruit_order) == 1 and high.count([fruit, 10, 2]) == 1, str(high))
	ok("другие покупатели по-прежнему спрашивают дорогие товары",
			high.filter(func(order: Array) -> bool: return order[2] == 2 and order[0] != fruit).size() == 2)
	var scarce: Array = Farm.make_plan(plan_seed, 4, World.biome, {fruit: 5})
	ok("запас на один заказ не обещают второму покупателю", scarce.count(fruit_order) == 1)
	ok("прилавок только планирует — товар остаётся в сундуке", full[fruit] == 15)
	var mixed: Array = Farm.make_plan(plan_seed, 4, World.biome, {fruit: 15, IDs.I.COPPER_INGOT: 12})
	ok("полная полка подороже выигрывает у дешёвой, но не выходит за бюджет",
			mixed.count(fruit_order) == 1 and mixed.has([IDs.I.COPPER_INGOT, 4, 2]), str(mixed))


## Разброс очков по сменам без первых двух (двор только встаёт): [мин, макс, отклонение ×10].
func _spread(values: Array) -> Array:
	var tail: Array = values.slice(2)
	if tail.is_empty():
		return [0, 0, 0]
	var mean: float = 0.0
	for v in tail:
		mean += float(v)
	mean /= tail.size()
	var variance: float = 0.0
	for v in tail:
		variance += (float(v) - mean) * (float(v) - mean)
	return [tail.min(), tail.max(), roundi(sqrt(variance / tail.size()) * 10.0)]


func _mail_limit() -> void:
	var order: Dictionary = Mail.state(Fair.Sites.TRADER_UID)
	ok("почта соседей зачисляет на рассвете половину ждущего, с округлением вверх", Mail.drip_share(4) == 2
			and Mail.drip_share(3) == 2 and Mail.drip_share(1) == 1 and Mail.drip_share(9) == 5 and Mail.drip_share(0) == 0)
	# Почта Ириски зачисляет на рассвете половину ждущего (Mail.drips): рейс на 2·FOCUS_MIN рыбок
	# даст сегодня ровно FOCUS_MIN.
	order["away"] = true
	order["due"] = 2 * Fair.FOCUS_MIN
	order["till"] = Balance.MAIL_TILL - Fair.FOCUS_MIN + 1
	ok("в кассу не помещается нужная сумма", not Game.fair.sites.expects_mail(Fair.FOCUS_MIN))
	order["till"] -= 1
	ok("места хватает ровно на бонус почты", Game.fair.sites.expects_mail(Fair.FOCUS_MIN))
	order["away"] = false
	order["waiting"] = 0
	order["barter_waiting"] = Fair.FOCUS_MIN
	ok("одна доплата соседнего мира не меняет выбор дела", not Game.fair.sites.expects_mail(Fair.FOCUS_MIN))
	order["waiting"] = 2 * Fair.FOCUS_MIN - 2
	ok("сегодняшней половины остатка на бонус не хватает — ставка на прилавок", not Game.fair.sites.expects_mail(Fair.FOCUS_MIN))
	order["waiting"] = 2 * Fair.FOCUS_MIN - 1
	ok("остаток оплаты рейса учитывается, когда есть место", Game.fair.sites.expects_mail(Fair.FOCUS_MIN))
