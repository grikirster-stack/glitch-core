extends ScenarioBase
## Лавка разведчика Уголька в Мурграде (#1877; ADR-020 § 9; docs/city.md, «Лавка дома»):
##  * таблица: товар есть в игре, больше его нигде не продают, перепродажа — в убыток, цена — не
##    больше половины дохода смены;
##  * комната: в норах разных миров прилавок встаёт всегда, помощник стоит за ним, ценник его не
##    закрывает, а карта, рюкзак, лежанка и секретик разведчика остаются на месте;
##  * у двери — «в гости: Уголёк-разведчик, у него лавка» — целиком на всех языках;
##  * товар дня — по кругу; покупка списывает рыбки и кладёт вещь в рюкзак; мало рыбок — ничего;
##  * вещь выдают только в этом доме: с улицы и у кузнеца — нет;
##  * строка рассвета зовёт в лавку, когда рыбок хватает, и молчит, когда их мало, и в других краях.

const SCOUT: int = 2
const SMITH: int = 1
const KIND: String = "counter_home"
## Сколько миров смотрим: сад и двор у норы в каждом свои.
const WORLDS: int = 3
## Дороже половины дохода смены (около 19 рыбок, docs/economy.md) мелочь для двора не стоит.
const TOP_PRICE: int = 9


func run() -> void:
	player.invuln = 1.0e9
	var seed0: int = World.world_seed
	var day0: int = Game.day_number
	await wait(0.2)
	_table()
	await _door()
	await _days_and_buy()
	await _host_side()
	await _dawn()
	Game.fish_in_scenario = false
	Game.day_number = day0
	await _rooms(seed0)
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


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


## Подсказка у двери дома h — та, что видит игрок.
func _door_hint(h: VillageHouse) -> String:
	player.global_position = h.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	UI.hud._hint_t = 0.0
	await wait(0.3)
	return UI.hud.hint_text


## Встать у вещи kind; плашку — пересчитать сразу (смена другая, а место то же).
func _stand_at(it: HouseInterior, kind: String) -> String:
	var x: Dictionary = _item_of(it, kind)
	if x.is_empty():
		return ""
	player.global_position = it.item_pos(x)
	player.vel = Vector2.ZERO
	UI.hud._hint_t = 0.0
	await wait(0.25)
	return UI.hud.hint_text


func _wallet(n: int) -> void:
	Profile.spend_fish(Profile.read_fish())
	Profile.add_fish(n)


# ------------------------------------------------------------------ ТАБЛИЦА

func _table() -> void:
	var bad: Array = []
	var list: Array = CityShop.GOODS.get(KIND, [])
	for g in list:
		var id: int = int(g[0])
		if not DB.item_defs.has(id) or int(g[1]) < 1 or int(g[1]) > DB.item_max_stack(id):
			bad.append("товар %s" % [g])
		if int(g[2]) < 1 or int(g[2]) > TOP_PRICE:
			bad.append("%s за %d рыбок" % [DB.item_name(id), int(g[2])])
		if CityShop.deal_of(id) != [id, int(g[1]), int(g[2]), KIND]:
			bad.append("%s продают и в другой лавке" % DB.item_name(id))
		# Перепродать — в убыток: покупатели у прилавка (серия ×2) и почта (самый высокий спрос).
		var best: float = 0.0
		for f in Farm.GOODS:
			if int(f[0]) == id:
				best = maxf(best, float(f[2]) * 2.0 / float(f[1]))
		for biome in Mail.GOODS:
			for m in Mail.GOODS[biome]:
				if int(m[0]) == id:
					best = maxf(best, float(m[2]) * Balance.MAIL_DEMAND_MAX / float(m[1]))
		if best > 0.0 and float(g[2]) / float(g[1]) < best * float(CityShop.RESALE_MARKUP):
			bad.append("%s перепродают с выгодой" % DB.item_name(id))
	ok("лавка разведчика: %d товаров, в других лавках их нет, перепродажа — в убыток" % list.size(),
			bad.is_empty() and list.size() >= 5 and CityShop.KIND_BIOME.get(KIND, "") == Biomes.MEADOW, "; ".join(bad))


# ------------------------------------------------------------------ ДВЕРЬ

func _door() -> void:
	var h: VillageHouse = World.house_of(SCOUT)
	if h == null:
		ok("в Мурграде есть дом разведчика", false)
		return
	var hint: String = await _door_hint(h)
	ok("у двери разведчика: «%s»" % hint, hint == HUD.HINT_HOUSE_SHOP % Village.shown_name(SCOUT)
			and HouseInterior.counters_of(h) == [KIND])
	var long: Array = []
	for lang in Tr.languages():
		Tr.set_language(String(lang), false)
		var said: String = tr(HUD.HINT_HOUSE_SHOP) % Village.shown_name(SCOUT)
		if said == "" or UI.hud._fit_text(said, UI.FONT["body"], 584.0) != said:
			long.append("%s: «%s»" % [lang, said])
	Tr.set_language(Tr.SOURCE, false)
	ok("подсказка у двери разведчика входит в плашку на всех языках (%d)" % Tr.languages().size(), long.is_empty(),
			"; ".join(long))


# ------------------------------------------------------------------ ТОВАР ДНЯ И ПОКУПКА

func _days_and_buy() -> void:
	var h: VillageHouse = World.house_of(SCOUT)
	var it: HouseInterior = await _enter(h) if h != null else null
	if it == null:
		ok("вошёл к разведчику", false)
		return
	var wrong: Array = []
	var list: Array = CityShop.GOODS[KIND]
	for day in [1, 2, list.size(), list.size() + 1]:
		Game.day_number = int(day)
		var deal: Array = list[(int(day) - 1) % list.size()]
		var want: String = "[E] — купить: %s за %s" % [CityShop.ware_text(int(deal[0]), int(deal[1])),
				CityShop.price_text(int(deal[2]))]
		var said: String = await _stand_at(it, KIND)
		if said != want:
			wrong.append("смена %d: «%s», ждали «%s»" % [int(day), said, want])
	ok("товар дня — по кругу: «%s»" % CityShop.hint(KIND, 1), wrong.is_empty()
			and CityShop.hint(KIND, 1) == "[E] — купить: баскетбольный мяч за 3 рыбки", "; ".join(wrong))
	Game.fish_in_scenario = true
	Game.day_number = 1
	_wallet(5)
	var ball: int = IDs.I.BASKETBALL
	var have0: int = player.inv.count_of(ball)
	await _stand_at(it, KIND)
	await _press_e()
	ok("E у прилавка: 3 рыбки списаны, мяч в рюкзаке, о покупке сказано", Profile.read_fish() == 2
			and player.inv.count_of(ball) == have0 + 1 and note_has("Куплено: баскетбольный мяч за 3 рыбки"),
			"рыбок %d, мячей %d" % [Profile.read_fish(), player.inv.count_of(ball)])
	await _stand_at(it, KIND)
	await _press_e()
	ok("рыбок 2 — второй мяч не выдан, рыбки целы, сказано, сколько нужно", player.inv.count_of(ball) == have0 + 1
			and Profile.read_fish() == 2 and note_has("Не хватает рыбок: нужно 3, а у тебя 2"),
			"рыбок %d, мячей %d" % [Profile.read_fish(), player.inv.count_of(ball)])
	player.inv.remove_id(ball, player.inv.count_of(ball) - have0)
	await _leave(it)


# ------------------------------------------------------------------ КТО ВЫДАЁТ

func _host_side() -> void:
	Game.fish_in_scenario = false
	var scout: VillageHouse = World.house_of(SCOUT)
	var smith: VillageHouse = World.house_of(SMITH)
	if scout == null or smith == null:
		ok("дома разведчика и кузнеца есть", false)
		return
	var ball: int = IDs.I.BASKETBALL
	var have0: int = player.inv.count_of(ball)
	player.global_position = scout.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	var street: Dictionary = CityShop.hand_out(player, ball)
	var it: HouseInterior = await _enter(smith)
	var at_smith: Dictionary = CityShop.hand_out(player, ball) if it != null else {"ok": true}
	if it != null:
		await _leave(it)
	it = await _enter(scout)
	var shaper: Dictionary = CityShop.hand_out(player, IDs.I.SHAPER) if it != null else {"ok": true}
	var in_shop: Dictionary = CityShop.hand_out(player, ball) if it != null else {"ok": false}
	if it != null:
		await _leave(it)
	ok("с улицы и у кузнеца мяча не выдают, шейпера у разведчика нет, мяч у разведчика — выдан",
			not bool(street["ok"]) and not bool(at_smith["ok"]) and not bool(shaper["ok"]) and bool(in_shop["ok"])
			and player.inv.count_of(ball) == have0 + 1,
			"улица %s, кузнец %s, шейпер %s, мяч %s" % [street, at_smith, shaper, in_shop])
	player.inv.remove_id(ball, player.inv.count_of(ball) - have0)


# ------------------------------------------------------------------ РАССВЕТ

func _dawn() -> void:
	var want: String = "Лавка в Мурграде: сегодня баскетбольный мяч за 3 рыбки. Хозяин — %s." % Village.shown_name(SCOUT)
	ok("рассвет зовёт в лавку, когда рыбок хватает: «%s»" % CityShop.home_line(1, 3), CityShop.home_line(1, 3) == want
			and CityShop.home_line(1, 2) == "", "«%s»" % CityShop.home_line(1, 2))
	Game.fish_in_scenario = true
	_wallet(20)
	Game._dawn_notes(1)
	await wait(0.1)
	ok("строка о лавке — среди строк рассвета", note_has(want))
	Game.fish_in_scenario = false


# ------------------------------------------------------------------ КОМНАТЫ РАЗНЫХ МИРОВ

func _rooms(seed0: int) -> void:
	var bad: Array = []
	for k in WORLDS:
		make_biome(Biomes.MEADOW, seed0 + k * 7919)
		await wait(0.1)
		var h: VillageHouse = World.house_of(SCOUT)
		if h == null:
			bad.append("мир %d: дома нет" % k)
			continue
		var it: HouseInterior = h.open_interior()
		var counter: Dictionary = _item_of(it, KIND)
		if counter.is_empty() or int(counter["f"]) != 0:
			bad.append("мир %d: прилавка на первом этаже нет" % k)
		else:
			var seller: Rect2 = it.seller_rect(counter)
			var card: Rect2 = it.ware_card(counter).grow(1.0)
			if not seller.has_area() or card.intersects(seller):
				bad.append("мир %d: ценник %s на продавце %s" % [k, card, seller])
		for kind in ["secret", "bed", "map", "backpack", "shelf", "bowl"]:
			if _item_of(it, String(kind)).is_empty():
				bad.append("мир %d: нет «%s»" % [k, kind])
		h.close_interior()
	ok("в норах %d миров прилавок на месте, а карта, рюкзак, лежанка и секретик — тоже" % WORLDS, bad.is_empty(),
			"; ".join(bad))
	make_biome(Biomes.SNOW, Biomes.world_seed(seed0, Biomes.SNOW))
	await wait(0.2)
	var far: VillageHouse = World.house_of(SCOUT)
	ok("в Снегу у разведчика лавки нет, рассвет о ней молчит", (far == null or HouseInterior.counters_of(far).is_empty())
			and CityShop.home_line(1, 99) == "")
