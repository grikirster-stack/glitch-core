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
##    клиента хост выдаёт по месту — в лавке, где такое продают.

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
	Game.fish_in_scenario = false
	Game.day_number = day0
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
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
		if where.size() != 1 or where[0] == "bank" or where[0] == "home" or where[0] == "hall":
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
	ok("таблица лавок: товары есть в игре, каждый прилавок — в лавке своего дела, предмет продают в одном месте",
			bad.is_empty() and seen.size() >= 12, "%d товаров; %s" % [seen.size(), "; ".join(bad)])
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
		for g in CityShop.GOODS[kind]:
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
				wrong.append("%s, смена %d: «%s», ждали «%s»" % [trade, int(day), hint, want])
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
