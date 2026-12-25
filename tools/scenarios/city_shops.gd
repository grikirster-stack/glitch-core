extends ScenarioBase
## Лавки Города котиков продают за рыбки (#964, docs/city.md, «Лавки», ADR-020). В лавках
## стояли прилавки, но купить было нечего: «зашёл в магазин, а там только посмотреть».
##  * таблица товаров: вещи есть в игре, у каждого прилавка товар стоит в лавке своего дела;
##    банк и жилые дома не торгуют;
##  * халявы нет: товар, который берут покупатели у прилавка игрока или почта, в лавке стоит
##    не меньше двух таких цен с полной серией — перепродажа всегда в убыток;
##  * подсказка у прилавка говорит, что сегодня продают и почём; со сменой товар другой;
##  * покупка списывает рыбки и кладёт вещь в рюкзак, над прилавком висит ценник;
##  * за каждым прилавком стоит продавец (#1269), ценники под потолком его не закрывают;
##  * не хватает рыбок — ничего не выдано и сказано, сколько нужно;
##  * рюкзак полон — покупка лежит за дверью лавки, и об этом сказано;
##  * вещь выдаёт тот, у кого инвентарь героя: на улице и в жилом доме лавка не выдаёт, герою
##    клиента хост выдаёт по месту — в лавке, где такое продают;
##  * редкость (#1323, ADR-020 § 6): в смены 4, 8, 12… одна лавка по кругу кладёт вместо товара
##    дня свою редкость — ценник в золотой рамке, подсказка «купить редкость», строка рассвета
##    в Городе; телескоп и карта в кабине говорят о ней у планеты Города.

const CITY_HOME: int = 31337
## Лавка → её прилавок.
const COUNTERS: Dictionary = {"green": "counter_green", "fish": "counter_fish", "toys": "counter_toys",
		"bakery": "counter_pie"}


func run() -> void:
	player.invuln = 1.0e9
	var seed0: int = World.world_seed
	var day0: int = Game.day_number
	await wait(0.2)
	_table()
	_no_free_fish()
	make_biome(Biomes.CITY, Biomes.world_seed(CITY_HOME, Biomes.CITY))
	await wait(0.3)
	await _hints_and_days()
	await _buy()
	await _no_fish()
	await _full_bag()
	await _host_side()
	await _rare()
	Game.fish_in_scenario = false
	Game.day_number = day0
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	ok("не в Городе рассвет о редкости молчит", CityShop.dawn_line(8) == "" and CityShop.rare_kind(8) == "counter_pie",
			"«%s»" % CityShop.dawn_line(8))
	finish()


## Ближний к площади дом города с делом trade (null — нет).
func _house_of(trade: String) -> VillageHouse:
	var best: VillageHouse = null
	var best_d: float = INF
	for h in World.village_houses:
		var vh: VillageHouse = h
		if vh.trade() != trade:
			continue
		var d: float = absf(vh.floor_left.x + vh.wall_w() * 0.5 - float(World.W / 2 * World.TILE))
		if d < best_d:
			best_d = d
			best = vh
	return best


func _item_of(it: HouseInterior, kind: String) -> Dictionary:
	for x in it.items:
		if String(x["kind"]) == kind:
			return x
	return {}


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.25)


func _enter(h: VillageHouse) -> HouseInterior:
	player.global_position = h.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.25)
	await _press_e()
	return h.interior if player.house == h else null


func _leave(it: HouseInterior) -> void:
	player.global_position = it.door_spawn()
	player.vel = Vector2.ZERO
	await wait(0.25)
	await _press_e()


## Встать у вещи kind (подсказка — та, что видит игрок).
func _stand_at(it: HouseInterior, kind: String) -> String:
	var x: Dictionary = _item_of(it, kind)
	if x.is_empty():
		return ""
	player.global_position = it.item_pos(x)
	player.vel = Vector2.ZERO
	# Смена другая, а герой на том же месте: плашку — пересчитать сразу. Сама она пересчитывается
	# раз в HUD.HINT_RECHECK_SEC — столько же, сколько ждёт сценарий, и подсказка бывала вчерашней.
	UI.hud._hint_t = 0.0
	await wait(0.25)
	return UI.hud.hint_text


## Кошелёк игрока — ровно n рыбок.
func _wallet(n: int) -> void:
	Profile.spend_fish(Profile.read_fish())
	Profile.add_fish(n)


## Лежащий в мире предмет id (null — такого нет).
func _ground(id: int) -> ItemEntity:
	var found: Array = []
	_collect(get_tree().root, found)
	for e in found:
		if int(e.item_id) == id:
			return e
	return null


func _collect(node: Node, out: Array) -> void:
	if node is ItemEntity:
		if not node.is_queued_for_deletion():
			out.append(node)
		return
	for c in node.get_children():
		_collect(c, out)


# ------------------------------------------------------------------ ТАБЛИЦА

func _table() -> void:
	var bad: Array = []
	var seen: Dictionary = {}
	for kind in CityShop.GOODS:
		var where: Array = []
		for trade in HouseInterior.TRADE_ITEMS:
			if (HouseInterior.TRADE_ITEMS[trade] as Array).has(kind):
				where.append(trade)
		# Лавки других краёв стоят не в городских домах, а у жителей: курорт — у кузнеца Снега (сценарий
		# snow_shop), лавка разведчика — в Мурграде (home_shop).
		var home: String = CityShop.KIND_BIOME.get(kind, "")
		if home != "":
			if not where.is_empty() or (HouseInterior.HOME_SHOPS.get(home, ["", ""]) as Array)[1] != kind:
				bad.append("%s стоит в %s" % [kind, where])
		elif where.size() != 1 or where[0] == "bank" or where[0] == "home" or where[0] == "hall":
			bad.append("%s стоит в %s" % [kind, where])
		for g in CityShop.GOODS[kind]:
			var id: int = int(g[0])
			if not DB.item_defs.has(id) or int(g[1]) < 1 or int(g[2]) < 1 or int(g[1]) > DB.item_max_stack(id):
				bad.append("%s: товар %s" % [kind, g])
			if seen.has(id):
				bad.append("%s продают дважды: %s и %s" % [DB.item_name(id), seen[id], kind])
			seen[id] = kind
			if CityShop.deal_of(id) != [id, int(g[1]), int(g[2]), String(kind)]:
				bad.append("%s: сделка по предмету не та" % DB.item_name(id))
	# Редкости (#1323): у каждой лавки из круга своя, её нет ни в одной очереди товара дня.
	for kind in CityShop.RARE_ORDER:
		if not CityShop.GOODS.has(kind) or not CityShop.RARE.has(kind) or not CityShop.RARE_WHERE.has(kind):
			bad.append("%s: нет редкости или очереди" % kind)
			continue
		var r: Array = CityShop.RARE[kind]
		var rid: int = int(r[0])
		if not DB.item_defs.has(rid) or int(r[1]) < 1 or int(r[2]) < 1 or int(r[1]) > DB.item_max_stack(rid):
			bad.append("%s: редкость %s" % [kind, r])
		if seen.has(rid):
			bad.append("редкость %s и так продают: %s" % [DB.item_name(rid), seen[rid]])
		seen[rid] = kind
		if CityShop.deal_of(rid) != [rid, int(r[1]), int(r[2]), String(kind)]:
			bad.append("%s: сделка по редкости не та" % DB.item_name(rid))
	ok("таблица лавок: товары есть в игре, каждый прилавок — в лавке своего дела, предмет продают в одном месте",
			bad.is_empty() and seen.size() >= 16 and CityShop.RARE.size() == CityShop.RARE_ORDER.size(),
			"%d товаров; %s" % [seen.size(), "; ".join(bad)])
	ok("банк, сейф, аквариум и полки не торгуют; чужого предмета лавки не выдают", not CityShop.sells("teller")
			and not CityShop.sells("safe") and not CityShop.sells("aquarium") and not CityShop.sells("shelf")
			and CityShop.offer("teller", 1).is_empty() and CityShop.deal_of(IDs.I.ELYTRA).is_empty()
			and CityShop.deal_of(IDs.I.SLED).is_empty())


## Купить в лавке и перепродать — в убыток: покупатели у прилавка игрока (Farm.GOODS, серия
## ×2) и почта (Mail.GOODS, спрос до MAIL_DEMAND_MAX) дают за штуку самое большее вдвое меньше.
func _no_free_fish() -> void:
	var bad: Array = []
	var checked: int = 0
	for kind in CityShop.GOODS:
		var rows: Array = (CityShop.GOODS[kind] as Array).duplicate()
		if CityShop.RARE.has(kind):
			rows.append(CityShop.RARE[kind])
		for g in rows:
			var id: int = int(g[0])
			var unit: float = float(g[2]) / float(g[1])
			var best: float = 0.0
			for f in Farm.GOODS:
				if int(f[0]) == id:
					best = maxf(best, float(f[2]) * 2.0 / float(f[1]))
			for biome in Mail.GOODS:
				for m in Mail.GOODS[biome]:
					if int(m[0]) == id:
						best = maxf(best, float(m[2]) * Balance.MAIL_DEMAND_MAX / float(m[1]))
			if best > 0.0:
				checked += 1
				if unit < best * float(CityShop.RESALE_MARKUP):
					bad.append("%s: в лавке %.2f за штуку, перепродажа до %.2f" % [DB.item_name(id), unit, best])
	ok("халявы нет: всё, что берут покупатели и почта, в лавке вдвое дороже их лучшей цены", bad.is_empty() and checked >= 1,
			"сверено %d; %s" % [checked, "; ".join(bad)])
	var pie: Array = CityShop.deal_of(IDs.I.PIE)
	ok("пирог в пекарне — 5 рыбок: покупатели дают за него не больше двух", not pie.is_empty() and int(pie[2]) == 5
			and int(pie[1]) == 1, str(pie))


# ------------------------------------------------------------------ ПОДСКАЗКА И ТОВАР ДНЯ

func _hints_and_days() -> void:
	var wrong: Array = []
	var sellers_bad: Array = []
	for trade in COUNTERS:
		var h: VillageHouse = World.bakery if trade == "bakery" else _house_of(String(trade))
		if h == null:
			wrong.append("нет лавки «%s»" % trade)
			continue
		var it: HouseInterior = await _enter(h)
		if it == null:
			wrong.append("не вошёл в «%s»" % trade)
			continue
		var kind: String = String(COUNTERS[trade])
		sellers_bad.append_array(_seller_check(it, kind, String(trade)))
		var list: Array = CityShop.GOODS[kind]
		for day in [1, 2, list.size() + 1]:
			Game.day_number = int(day)
			var deal: Array = CityShop.offer(kind, int(day))
			var want: String = "[E] — купить: %s за %s" % [CityShop.ware_text(int(deal[0]), int(deal[1])),
					CityShop.price_text(int(deal[2]))]
			var hint: String = await _stand_at(it, kind)
			if hint != want or deal != list[(int(day) - 1) % list.size()]:
				wrong.append("%s, день %d: «%s», ждали «%s»" % [trade, int(day), hint, want])
		await _leave(it)
	ok("у прилавка подсказка — товар дня и цена; со сменой товар другой, по кругу", wrong.is_empty(), "; ".join(wrong))
	ok("за каждым прилавком стоит продавец; ценники под потолком его не закрывают, ценник прилавка — над прилавком",
			sellers_bad.is_empty(), "; ".join(sellers_bad))
	var green: Array = CityShop.GOODS["counter_green"]
	ok("в зелёной лавке шесть семян по очереди, в первую смену — шишка: в Городе ёлочки не растут", green.size() == 6
			and CityShop.offer("counter_green", 1)[0] == IDs.I.SEED_SPRUCE and CityShop.offer("counter_green", 7)[0] == IDs.I.SEED_SPRUCE
			and CityShop.offer("counter_green", 2)[0] != IDs.I.SEED_SPRUCE)
	ok("подсказка склоняет рыбок: за 1 рыбку, за 2 рыбки, за 5 рыбок", CityShop.price_text(1) == "1 рыбку"
			and CityShop.price_text(2) == "2 рыбки" and CityShop.price_text(5) == "5 рыбок", CityShop.price_text(1))


## Продавец за прилавком kind лавки trade (#1269): стоит над прилавком, в комнате; ни один
## ценник товара дня (прилавка и ящиков рядом) его не закрывает, ценник прилавка висит над ним
## и не уходит в потолок. Пустой список — всё так.
func _seller_check(it: HouseInterior, kind: String, trade: String) -> Array:
	var bad: Array = []
	var counter: Dictionary = _item_of(it, kind)
	var seller: Rect2 = it.seller_rect(counter) if not counter.is_empty() else Rect2()
	if not seller.has_area():
		return ["%s: за прилавком никого" % trade]
	var floor_px: float = it.floor_y(int(counter["f"]))
	var span: Rect2 = Rect2(float(counter["c"]) * HouseInterior.C, floor_px - float(HouseInterior.ROOM) * HouseInterior.C,
			float(counter["w"]) * HouseInterior.C, float(HouseInterior.ROOM) * HouseInterior.C)
	if not span.encloses(seller):
		bad.append("%s: продавец %s мимо прилавка %s" % [trade, str(seller), str(span)])
	for x in it.items:
		if CityShop.offer(String(x["kind"]), Game.day_number).is_empty() or int(x["f"]) != int(counter["f"]):
			continue
		var card: Rect2 = it.ware_card(x).grow(1.0)
		if card.intersects(seller):
			bad.append("%s: ценник «%s» %s на продавце %s" % [trade, x["kind"], str(card), str(seller)])
		if card.position.y < span.position.y:
			bad.append("%s: ценник «%s» в потолке" % [trade, x["kind"]])
		if x == counter and (card.position.x < span.position.x or card.end.x > span.end.x):
			bad.append("%s: ценник прилавка %s не над прилавком %s" % [trade, str(card), str(span)])
	return bad


# ------------------------------------------------------------------ ПОКУПКА

func _buy() -> void:
	Game.fish_in_scenario = true
	Game.day_number = 1
	var shop: VillageHouse = _house_of("green")
	var it: HouseInterior = await _enter(shop)
	if it == null:
		ok("вошёл в зелёную лавку", false)
		return
	var deal: Array = CityShop.offer("counter_green", 1)
	var id: int = int(deal[0])
	_wallet(10)
	var have0: int = player.inv.count_of(id)
	await _stand_at(it, "counter_green")
	await _press_e()
	ok("E у прилавка: рыбки списаны, шишка в рюкзаке, о покупке сказано", Profile.read_fish() == 10 - int(deal[2])
			and player.inv.count_of(id) == have0 + int(deal[1]) and note_has("Куплено: шишка за 2 рыбки")
			and player.house == shop, "рыбок %d, шишек %d" % [Profile.read_fish(), player.inv.count_of(id)])
	await _press_e()
	ok("ещё раз E — ещё одна покупка", Profile.read_fish() == 10 - 2 * int(deal[2])
			and player.inv.count_of(id) == have0 + 2 * int(deal[1]), "рыбок %d" % Profile.read_fish())
	# Ящики: три колоска за одну покупку.
	var wheat: Array = CityShop.offer("crates", 1)
	var wheat0: int = player.inv.count_of(IDs.I.WHEAT)
	var fish0: int = Profile.read_fish()
	var hint: String = await _stand_at(it, "crates")
	await _press_e()
	ok("ящики продают колоски тройкой", hint == "[E] — купить: колосок ×3 за 2 рыбки"
			and player.inv.count_of(IDs.I.WHEAT) == wheat0 + 3 and Profile.read_fish() == fish0 - int(wheat[2]), "«%s»" % hint)
	# Горшки с цветами в лавке не товар: их поливают, как раньше.
	fish0 = Profile.read_fish()
	hint = await _stand_at(it, "pots")
	await _press_e()
	ok("цветы в лавке не товар: E — полить, рыбки целы", hint == "[E] — полить цветы" and Profile.read_fish() == fish0, "«%s»" % hint)
	player.inv.remove_id(id, player.inv.count_of(id) - have0)
	player.inv.remove_id(IDs.I.WHEAT, player.inv.count_of(IDs.I.WHEAT) - wheat0)
	await _leave(it)


func _no_fish() -> void:
	var shop: VillageHouse = _house_of("fish")
	var it: HouseInterior = await _enter(shop)
	if it == null:
		ok("вошёл в рыбную лавку", false)
		return
	Game.day_number = 3
	var deal: Array = CityShop.offer("counter_fish", 3)
	var id: int = int(deal[0])
	_wallet(int(deal[2]) - 1)
	var have0: int = player.inv.count_of(id)
	await _stand_at(it, "counter_fish")
	await _press_e()
	ok("не хватает рыбок: бочка не выдана, рыбки целы, сказано, сколько нужно", player.inv.count_of(id) == have0
			and Profile.read_fish() == int(deal[2]) - 1 and note_has("Не хватает рыбок: нужно %d, а у тебя %d" % [int(deal[2]),
			int(deal[2]) - 1]) and id == IDs.I.RAIN_BARREL, "рыбок %d, бочек %d" % [Profile.read_fish(), player.inv.count_of(id)])
	await _leave(it)


func _full_bag() -> void:
	var shop: VillageHouse = _house_of("toys")
	var it: HouseInterior = await _enter(shop)
	if it == null:
		ok("вошёл в лавку игрушек", false)
		return
	Game.day_number = 2
	var deal: Array = CityShop.offer("counter_toys", 2)
	var id: int = int(deal[0])
	_wallet(9)
	# Рюкзак под завязку: в каждой пустой ячейке — камень.
	var filled: Array = []
	for i in mini(player.inv.open, player.inv.size):
		if player.inv.slots[i].is_empty():
			player.inv.slots[i].id = IDs.I.STONE
			player.inv.slots[i].count = DB.item_max_stack(IDs.I.STONE)
			filled.append(i)
	var full: bool = player.inv.is_full() and player.inv.count_of(id) == 0
	await _stand_at(it, "counter_toys")
	await _press_e()
	await wait(0.4)
	var lying: ItemEntity = _ground(id)
	ok("рюкзак полон: покупка лежит за дверью лавки, рыбки списаны, об этом сказано", full and lying != null
			and lying.global_position.distance_to(shop.door_pos()) < 28.0 and Profile.read_fish() == 9 - int(deal[2])
			and note_has("Рюкзак полон: покупка лежит за дверью лавки") and id == IDs.I.PIANO,
			"до двери %.0f px, рыбок %d" % [lying.global_position.distance_to(shop.door_pos()) if lying != null else -1.0,
			Profile.read_fish()])
	if lying != null:
		lying.queue_free()
	for i in filled:
		player.inv.slots[i].id = IDs.I.NONE
		player.inv.slots[i].count = 0
	player.inv.changed.emit()
	await _leave(it)


# ------------------------------------------------------------------ КТО ВЫДАЁТ

## Вещь выдаёт тот, у кого инвентарь героя (одиночная, хост). Свой герой — только в лавке,
## где такое продают; герой клиента (у хоста он «в гостях» по биту ввода) — по месту.
func _host_side() -> void:
	Game.fish_in_scenario = false
	var pie: int = IDs.I.PIE
	var rod: int = IDs.I.WORK_ROD
	var bakery: VillageHouse = World.bakery
	var home: VillageHouse = _house_of("home")
	var have0: int = player.inv.count_of(pie)
	# На улице у двери пекарни.
	player.global_position = bakery.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	var street: Dictionary = CityShop.hand_out(player, pie)
	# В жилом доме.
	var it: HouseInterior = await _enter(home)
	var at_home: Dictionary = CityShop.hand_out(player, pie) if it != null else {"ok": true}
	if it != null:
		await _leave(it)
	# В пекарне: пирог — да, удочку — нет (её продают в рыбной лавке).
	it = await _enter(bakery)
	var wrong_shop: Dictionary = CityShop.hand_out(player, rod) if it != null else {"ok": true}
	var in_shop: Dictionary = CityShop.hand_out(player, pie) if it != null else {"ok": false}
	ok("на улице и в жилом доме лавка не выдаёт, в пекарне удочку не продают, пирог — выдан", not bool(street["ok"])
			and not bool(at_home["ok"]) and not bool(wrong_shop["ok"]) and bool(in_shop["ok"])
			and player.inv.count_of(pie) == have0 + 1 and String(street["text"]) != "",
			"улица %s, дом %s, удочка %s, пирог %s" % [street, at_home, wrong_shop, in_shop])
	# Герой клиента у хоста: дом он не «открывал» — хост запоминает лавку, когда герой в неё
	# вошёл (Player.net_set_inside, #1037); в небе над городом дома нет.
	var spot: Vector2 = player.global_position
	if it != null:
		await _leave(it)
	player.global_position = spot
	player.net_set_inside(true, spot)
	var proxy: Dictionary = CityShop.hand_out(player, pie)
	player.net_set_inside(false, spot)
	player.global_position = spot + Vector2(0.0, -900.0)
	player.net_set_inside(true, player.global_position)
	var far: Dictionary = CityShop.hand_out(player, pie)
	player.net_set_inside(false, player.global_position)
	player.global_position = bakery.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	ok("герою клиента хост выдаёт по дому, в который тот вошёл: в пекарне — да, в небе над городом — нет", bool(proxy["ok"]) and not bool(far["ok"])
			and player.inv.count_of(pie) == have0 + 2, "в пекарне %s, в небе %s" % [proxy, far])
	player.inv.remove_id(pie, player.inv.count_of(pie) - have0)
	await wait(0.2)


# ------------------------------------------------------------------ РЕДКОСТЬ

## Редкий товар (#1323, ADR-020 § 6): раз в RARE_EVERY смен одна лавка — по кругу — кладёт вместо
## товара дня свою редкость. О ней говорят подсказка у прилавка, золотой ценник, строка рассвета
## в Городе, а из других краёв — телескоп и карта в кабине котолёта у планеты Города.
func _rare() -> void:
	var plan: Dictionary = {}
	for day in [1, 2, 3, 4, 5, 7, 8, 12, 16, 20]:
		plan[day] = CityShop.rare_kind(day)
	ok("редкость — в смены 4, 8, 12, 16: игрушки, пекарня, зелёная, рыбная; в смену 20 — снова игрушки",
			plan[1] == "" and plan[2] == "" and plan[3] == "" and plan[5] == "" and plan[7] == ""
			and plan[4] == "counter_toys" and plan[8] == "counter_pie" and plan[12] == "counter_green"
			and plan[16] == "counter_fish" and plan[20] == "counter_toys"
			and CityShop.next_rare_day(1) == 4 and CityShop.next_rare_day(4) == 4 and CityShop.next_rare_day(5) == 8, str(plan))
	ok("строка о редкости: сегодня, завтра, через 3 и через 2 смены", CityShop.rare_line(4)
			== "Сегодня в Городе редкость: салютница — в лавке игрушек!"
			and CityShop.rare_line(3) == "Завтра в Городе редкость: салютница — в лавке игрушек."
			and CityShop.rare_line(1) == "Через 3 дня в Городе редкость: салютница — в лавке игрушек."
			and CityShop.rare_line(6) == "Через 2 дня в Городе редкость: блинчики ×3 — в пекарне.",
			"«%s» | «%s»" % [CityShop.rare_line(1), CityShop.rare_line(6)])
	# День 4: в лавке игрушек — салютница. Подсказка, ценник и покупка.
	Game.fish_in_scenario = true
	Game.day_number = 4
	var toys: VillageHouse = _house_of("toys")
	var it: HouseInterior = await _enter(toys)
	if it == null:
		ok("вошёл в лавку игрушек", false)
		return
	var id: int = IDs.I.LAUNCHER
	_wallet(10)
	var have0: int = player.inv.count_of(id)
	var hint: String = await _stand_at(it, "counter_toys")
	await _press_e()
	ok("день 4: «%s» — рыбки списаны, салютница в рюкзаке" % hint,
			hint == "[E] — купить редкость: салютница за 6 рыбок" and Profile.read_fish() == 4
			and player.inv.count_of(id) == have0 + 1 and note_has("Куплено: салютница за 6 рыбок"),
			"рыбок %d, салютниц %d" % [Profile.read_fish(), player.inv.count_of(id)])
	# Подсказка редкости — в плашке ПК целиком на всех языках, у каждой из четырёх лавок.
	var long: Array = []
	for lang in Tr.languages():
		Tr.set_language(String(lang), false)
		for k in CityShop.RARE_ORDER.size():
			var rare_day: int = CityShop.RARE_EVERY * (k + 1)
			var said: String = CityShop.hint(CityShop.rare_kind(rare_day), rare_day)
			if said == "" or UI.hud._fit_text(said, UI.FONT["body"], 584.0) != said:
				long.append("%s: «%s»" % [lang, said])
	Tr.set_language(Tr.SOURCE, false)
	ok("подсказка редкости входит в плашку целиком на всех языках (%d)" % Tr.languages().size(), long.is_empty()
			and Tr.languages().size() >= 6, "; ".join(long))
	var crates: Array = CityShop.offer("crates", 4)
	var fish_shop: Array = CityShop.offer("counter_fish", 4)
	ok("в редкую смену остальные прилавки — с товаром дня", crates == CityShop.GOODS["crates"][0]
			and fish_shop == CityShop.GOODS["counter_fish"][0] and not CityShop.is_rare("counter_fish", 4), "%s %s" % [crates, fish_shop])
	ok("ценник редкости — там же, над прилавком, и продавца не закрывает", _seller_check(it, "counter_toys", "toys").is_empty(),
			"; ".join(_seller_check(it, "counter_toys", "toys")))
	# День 5: снова товар дня. Редкость хост всё равно выдаёт: у хоста и клиента смена в секунду
	# рассвета может разойтись (ADR-020 § 4).
	Game.day_number = 5
	var normal: Array = CityShop.offer("counter_toys", 5)
	hint = await _stand_at(it, "counter_toys")
	var late: Dictionary = CityShop.hand_out(player, id)
	ok("день 5: «%s» — снова товар дня; редкость хост выдаёт и назавтра" % hint,
			normal == CityShop.GOODS["counter_toys"][4] and hint == "[E] — купить: %s за %s" % [
			CityShop.ware_text(int(normal[0]), int(normal[1])), CityShop.price_text(int(normal[2]))]
			and bool(late["ok"]) and player.inv.count_of(id) == have0 + 2, "%s, выдано %s" % [normal, late])
	player.inv.remove_id(id, player.inv.count_of(id) - have0)
	await _leave(it)
	# День 8: в пекарне — блинчики тройкой.
	Game.day_number = 8
	it = await _enter(World.bakery)
	hint = await _stand_at(it, "counter_pie") if it != null else ""
	ok("день 8: в пекарне «%s»" % hint, hint == "[E] — купить редкость: блинчики ×3 за 5 рыбок")
	if it != null:
		await _leave(it)
	await _rare_far()
	await _rare_dawn()


## Телескоп и карта в кабине: у планеты Города — когда и какая редкость; у других планет — как
## раньше. В кабине, когда курс уже на Город, компьютер говорит о старте.
func _rare_far() -> void:
	var v = Game.voyage
	var view: TelescopeView = UI.telescope
	if v == null or view == null:
		ok("есть котолёт и телескоп", false)
		return
	# Смотрим из Мурграда: в Городе уже были, курс — на Снег.
	var visited0: PackedStringArray = v.visited.duplicate()
	var target0: String = v.target
	var biome0: String = v.biome
	v.biome = Biomes.MEADOW
	v.visited = PackedStringArray([Biomes.MEADOW, Biomes.SNOW, Biomes.MUSHROOM, Biomes.CITY])
	v.target = Biomes.SNOW
	view.note = ""
	view.cabin = false
	Game.day_number = 6
	view.sel = Biomes.ORDER.find(Biomes.CITY)
	var city: String = view.plate_line()
	view.sel = Biomes.ORDER.find(Biomes.SNOW)
	var snow: String = view.plate_line()
	view.sel = Biomes.ORDER.find(Biomes.CITY)
	view.cabin = true
	var cabin_other: String = view.plate_line()
	v.target = Biomes.CITY
	var cabin_city: String = view.plate_line()
	ok("телескоп у планеты Города: «%s»" % city, city == "Через 2 дня в Городе редкость: блинчики ×3 — в пекарне."
			and snow == view.stargazer_line() and cabin_other == city and cabin_city == view.cabin_line()
			and v.target_biome() == Biomes.CITY, "Снег «%s», кабина «%s» / «%s», курс %s" % [snow, cabin_other, cabin_city,
			v.target_biome()])
	view.cabin = false
	v.visited = visited0
	v.target = target0
	v.biome = biome0


## Рассвет редкой смены в Городе: строка «Сегодня в пекарне редкость…»; в обычную смену — нет.
func _rare_dawn() -> void:
	Game.day_number = 7
	Game.time_of_day = Balance.NIGHT_END - 0.01
	Game.advance_clock(0.02)
	await wait(0.2)
	var rare_dawn: bool = Game.day_number == 8 and note_has("Сегодня в пекарне редкость: блинчики ×3!")
	Game.time_of_day = Balance.NIGHT_END - 0.01
	Game.advance_clock(0.02)
	await wait(0.2)
	ok("рассвет дня 8 в Городе: «Сегодня в пекарне редкость: блинчики ×3!»; в смену 9 — молчит", rare_dawn
			and Game.day_number == 9 and CityShop.dawn_line(9) == "" and CityShop.dawn_line(8) == "Сегодня в пекарне редкость: блинчики ×3!",
			"день %d, «%s»" % [Game.day_number, CityShop.dawn_line(8)])
	Game.time_of_day = 0.3
