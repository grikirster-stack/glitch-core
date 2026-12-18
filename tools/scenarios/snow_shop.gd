extends ScenarioBase
## Лавка курорта у кузнеца Снега (#1328; ADR-020 § 6: «Лавки других краёв: прилавок в Снегу с
## тем, чего нет в Городе»; docs/ski.md, «Лавка курорта»):
##  * таблица: товар лавки курорта есть в игре, в лавках Города его нет, перепродажа — в убыток;
##    санок, лыж и сноуборда нет: их выдаёт прокат, и рыбки за него — хозяину проката;
##  * в Мурграде у кузнеца прилавка нет, у двери — обычное «в гости»;
##  * в Снегу у двери кузнеца — «в гости: Рыжик-кузнец, у него лавка»; внутри — прилавок, за ним
##    подмастерье в ушанке, ценник его не закрывает; секретик и вещи кузнеца на месте;
##  * подсказка у прилавка — товар дня, со сменой другой, по кругу;
##  * покупка списывает рыбки и кладёт вещь в рюкзак; не хватает рыбок — ничего не выдано;
##  * хост выдаёт товар лавки курорта только в доме кузнеца Снега: с улицы и у бабушки — нет;
##    городского товара кузнец не выдаёт.

const SMITH: int = 1
const ELDER: int = 0
const KIND: String = "counter_snow"


func run() -> void:
	player.invuln = 1.0e9
	var seed0: int = World.world_seed
	var day0: int = Game.day_number
	await wait(0.2)
	_table()
	await _meadow_smith()
	# Снег — от сида прогона: на CI три сида — три разных сруба кузнеца.
	make_biome(Biomes.SNOW, Biomes.world_seed(seed0, Biomes.SNOW))
	await wait(0.3)
	await _door_and_room()
	await _buy()
	await _host_side()
	Game.fish_in_scenario = false
	Game.day_number = day0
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
	var rental: Array = [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD, IDs.I.RENT_SLED, IDs.I.RENT_SKIS, IDs.I.RENT_SNOWBOARD]
	for g in list:
		var id: int = int(g[0])
		if not DB.item_defs.has(id) or int(g[1]) < 1 or int(g[2]) < 1 or int(g[1]) > DB.item_max_stack(id):
			bad.append("товар %s" % [g])
		if CityShop.deal_of(id) != [id, int(g[1]), int(g[2]), KIND]:
			bad.append("%s продают и в Городе" % DB.item_name(id))
		if rental.has(id):
			bad.append("%s — товар проката" % DB.item_name(id))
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
	ok("лавка курорта: %d товаров для склона и канатки, в Городе их нет, проката — тоже" % list.size(),
			bad.is_empty() and list.size() >= 4 and CityShop.KIND_BIOME.get(KIND, "") == Biomes.SNOW
			and CityShop.offer(KIND, 1)[0] == IDs.I.SHAPER, "; ".join(bad))


# ------------------------------------------------------------------ МУРГРАД

## В Мурграде (не Снег) у кузнеца лавки нет: у двери — обычное «в гости», внутри прилавка нет.
func _meadow_smith() -> void:
	var h: VillageHouse = World.house_of(SMITH)
	if h == null:
		ok("в Мурграде есть дом кузнеца", false)
		return
	var hint: String = await _door_hint(h)
	# Выйдешь — карта дома освобождается, поэтому всё о ней — до выхода.
	var it: HouseInterior = await _enter(h)
	var entered: bool = it != null
	var counter: Dictionary = _item_of(it, KIND) if entered else {}
	if entered:
		await _leave(it)
	ok("в Мурграде у кузнеца лавки нет: «%s»" % hint, entered and counter.is_empty()
			and HouseInterior.counters_of(h).is_empty() and hint == HUD.HINT_HOUSE_IN % Village.shown_name(SMITH),
			"вошёл %s, прилавок %s, прилавки дома %s" % [entered, counter, HouseInterior.counters_of(h)])


# ------------------------------------------------------------------ СНЕГ: ДВЕРЬ И КОМНАТА

func _door_and_room() -> void:
	var h: VillageHouse = World.house_of(SMITH)
	if h == null:
		ok("в Снегу есть дом кузнеца", false)
		return
	var hint: String = await _door_hint(h)
	ok("у двери кузнеца Снега: «%s»" % hint, hint == HUD.HINT_HOUSE_SHOP % Village.shown_name(SMITH)
			and HouseInterior.counters_of(h) == [KIND])
	var long: Array = []
	for lang in Tr.languages():
		Tr.set_language(String(lang), false)
		var said: String = tr(HUD.HINT_HOUSE_SHOP) % Village.shown_name(SMITH)
		if said == "" or UI.hud._fit_text(said, UI.FONT["body"], 584.0) != said:
			long.append("%s: «%s»" % [lang, said])
	Tr.set_language(Tr.SOURCE, false)
	ok("подсказка у двери кузнеца входит в плашку целиком на всех языках (%d)" % Tr.languages().size(), long.is_empty(),
			"; ".join(long))
	var it: HouseInterior = await _enter(h)
	if it == null:
		ok("вошёл к кузнецу Снега", false)
		return
	var counter: Dictionary = _item_of(it, KIND)
	var bad: Array = []
	if counter.is_empty() or int(counter["f"]) != 0:
		bad.append("прилавка на первом этаже нет")
	else:
		var seller: Rect2 = it.seller_rect(counter)
		var floor_px: float = it.floor_y(int(counter["f"]))
		var span: Rect2 = Rect2(float(counter["c"]) * HouseInterior.C, floor_px - float(HouseInterior.ROOM) * HouseInterior.C,
				float(counter["w"]) * HouseInterior.C, float(HouseInterior.ROOM) * HouseInterior.C)
		var card: Rect2 = it.ware_card(counter).grow(1.0)
		if not seller.has_area() or not span.encloses(seller):
			bad.append("продавец %s мимо прилавка %s" % [seller, span])
		if card.intersects(seller) or card.position.y < span.position.y:
			bad.append("ценник %s на продавце или в потолке" % card)
	for k in ["secret", "bed", "anvil"]:
		if _item_of(it, String(k)).is_empty():
			bad.append("нет «%s»" % k)
	ok("у кузнеца Снега — прилавок, за ним подмастерье, ценник над прилавком; секретик, лежанка и наковальня на месте",
			bad.is_empty(), "; ".join(bad))
	# Товар дня — по кругу: смена 1 — шейпер, 2 — опора, 3 — трос, с шестой — снова шейпер.
	var wrong: Array = []
	var list: Array = CityShop.GOODS[KIND]
	for day in [1, 2, 3, list.size() + 1]:
		Game.day_number = int(day)
		var deal: Array = CityShop.offer(KIND, int(day))
		var want: String = "[E] — купить: %s за %s" % [CityShop.ware_text(int(deal[0]), int(deal[1])),
				CityShop.price_text(int(deal[2]))]
		var said: String = await _stand_at(it, KIND)
		if said != want or deal != list[(int(day) - 1) % list.size()]:
			wrong.append("смена %d: «%s», ждали «%s»" % [int(day), said, want])
	ok("у прилавка подсказка — товар дня и цена, со сменой другой: «[E] — купить: трос ×2 за 5 рыбок»", wrong.is_empty()
			and CityShop.hint(KIND, 3) == "[E] — купить: трос ×2 за 5 рыбок", "; ".join(wrong))
	await _leave(it)


# ------------------------------------------------------------------ ПОКУПКА

func _buy() -> void:
	var h: VillageHouse = World.house_of(SMITH)
	var it: HouseInterior = await _enter(h) if h != null else null
	if it == null:
		ok("вошёл к кузнецу Снега за покупкой", false)
		return
	Game.fish_in_scenario = true
	Game.day_number = 1
	_wallet(10)
	var shaper: int = IDs.I.SHAPER
	var have0: int = player.inv.count_of(shaper)
	await _stand_at(it, KIND)
	await _press_e()
	ok("E у прилавка: 4 рыбки списаны, шейпер в рюкзаке, о покупке сказано", Profile.read_fish() == 6
			and player.inv.count_of(shaper) == have0 + 1 and note_has("Куплено: шейпер за 4 рыбки") and player.house == h,
			"рыбок %d, шейперов %d" % [Profile.read_fish(), player.inv.count_of(shaper)])
	# Смена 4: гондола за 7, а рыбок 6.
	Game.day_number = 4
	var gondola: int = IDs.I.GONDOLA
	var g0: int = player.inv.count_of(gondola)
	await _stand_at(it, KIND)
	await _press_e()
	ok("не хватает рыбок: гондола не выдана, рыбки целы, сказано, сколько нужно", player.inv.count_of(gondola) == g0
			and Profile.read_fish() == 6 and note_has("Не хватает рыбок: нужно 7, а у тебя 6"),
			"рыбок %d, гондол %d" % [Profile.read_fish(), player.inv.count_of(gondola)])
	player.inv.remove_id(shaper, player.inv.count_of(shaper) - have0)
	await _leave(it)


# ------------------------------------------------------------------ КТО ВЫДАЁТ

## Вещь выдаёт тот, у кого инвентарь героя: в доме кузнеца Снега — да; с улицы и у бабушки — нет;
## городской пирог кузнец не выдаёт.
func _host_side() -> void:
	Game.fish_in_scenario = false
	var smith: VillageHouse = World.house_of(SMITH)
	var elder: VillageHouse = World.house_of(ELDER)
	var shaper: int = IDs.I.SHAPER
	var have0: int = player.inv.count_of(shaper)
	player.global_position = smith.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	var street: Dictionary = CityShop.hand_out(player, shaper)
	var it: HouseInterior = await _enter(elder) if elder != null else null
	var at_elder: Dictionary = CityShop.hand_out(player, shaper) if it != null else {"ok": true}
	if it != null:
		await _leave(it)
	it = await _enter(smith)
	var pie: Dictionary = CityShop.hand_out(player, IDs.I.PIE) if it != null else {"ok": true}
	var in_shop: Dictionary = CityShop.hand_out(player, shaper) if it != null else {"ok": false}
	if it != null:
		await _leave(it)
	ok("с улицы и у бабушки лавка курорта не выдаёт, пирога у кузнеца нет, шейпер у кузнеца — выдан",
			not bool(street["ok"]) and not bool(at_elder["ok"]) and not bool(pie["ok"]) and bool(in_shop["ok"])
			and player.inv.count_of(shaper) == have0 + 1 and String(street["text"]) != "",
			"улица %s, бабушка %s, пирог %s, шейпер %s" % [street, at_elder, pie, in_shop])
	player.inv.remove_id(shaper, player.inv.count_of(shaper) - have0)
	await wait(0.2)
