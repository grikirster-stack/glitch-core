class_name CityShop
extends RefCounted
## Лавки Города котиков продают за рыбки (docs/city.md, «Лавки»; ADR-020).
##
## На прилавке лежит «товар дня»: что именно — решает номер смены, завтра там другое.
## E у прилавка — купить. Рыбки — из кошелька игрока (они в профиле, Profile), вещь кладёт
## тот, у кого инвентарь героя: в одиночной игре и у хоста — сразу, герою клиента — хост по
## InvOp.RENT, как в прокате курорта (отказ — рыбки назад, Player.shop_buy).
##
## Лавки рыбки только берут: это сток (ADR-016, этап В5), новых рыбок они не создают.
##
## Раз в RARE_EVERY смен одна лавка выкладывает вместо товара дня редкость (RARE, #1323) — повод
## заглянуть в город; из других краёв о ней говорят телескоп Звёздочки и карта в кабине котолёта
## (rare_line), в самом Городе — строка рассвета (dawn_line).
##
## Лавки других краёв (#1328): в Снегу у кузнеца Рыжика — лавка курорта ("counter_snow"). Устроена
## так же, только стоит в срубе жителя (HouseInterior.counters_of) и труд её товара — по Снегу.
## Дома, в Мурграде, — лавка разведчика Уголька ("counter_home", #1877): рыбкам есть куда деться и
## до первого полёта; на рассвете о ней говорит home_line.
##
## Цена (ADR-020): не меньше трёх цен труда в товаре (рыбка — около 15 секунд труда,
## docs/economy.md, § 1) и не меньше двух цен, которые за тот же товар дают покупатели у
## прилавка игрока с полной серией (Farm.GOODS, множитель ×2). Купить в лавке и перепродать
## у себя — всегда в убыток. Правило сверяет сценарий city_shops.

## Сколько рыбка «стоит» труда, с (docs/economy.md, § 1).
const FISH_SECONDS: float = 15.0
## Во сколько раз лавка дороже труда и во сколько — дороже прилавка игрока с полной серией.
const LABOR_MARKUP: float = 3.0
const RESALE_MARKUP: int = 2

## Товары: вещь на карте дома (HouseInterior) → [[предмет, сколько, цена в рыбках], …].
## Порядок — очередь товаров дня: день 1 — первый, день 2 — второй, дальше по кругу.
const GOODS: Dictionary = {
	# Зелёная лавка: семена, в том числе чужих краёв — в Городе не растут ни ёлочки, ни грибы.
	"counter_green": [[IDs.I.SEED_SPRUCE, 1, 2], [IDs.I.SEED_APPLE, 1, 1], [IDs.I.SPORE, 1, 2],
			[IDs.I.SEED_SAKURA, 1, 2], [IDs.I.SEED_PALM, 1, 2], [IDs.I.SEED_RUBBER, 1, 3]],
	"crates": [[IDs.I.WHEAT, 3, 2]],
	# Рыбная лавка: всё для рыбалки.
	"counter_fish": [[IDs.I.WORK_ROD, 1, 4], [IDs.I.BUCKET, 1, 4], [IDs.I.RAIN_BARREL, 1, 6]],
	# Лавка игрушек. Мячик (ADR-022) — тот самый, что лежит на её прилавке.
	"counter_toys": [[IDs.I.FIREWORK, 2, 2], [IDs.I.PIANO, 1, 4], [IDs.I.GARLAND, 1, 4], [IDs.I.MUSH_CAP, 2, 2],
			[IDs.I.BALL, 1, 3], [IDs.I.GOAL, 1, 5]],
	# Пекарня: пирог дороже, чем испечь самому, и больше чем вдвое дороже, чем дают за него
	# покупатели у прилавка игрока (до двух рыбок с полной серией). По очереди с ним — хлеб,
	# яблочный пирог и горсть печенья (#1203): то, что печёт и своя печка.
	"counter_pie": [[IDs.I.PIE, 1, 5], [IDs.I.BREAD, 1, 4], [IDs.I.APPLE_PIE, 1, 5], [IDs.I.COOKIE, 3, 5]],
	# Лавка других краёв (ADR-020 § 6, #1328): в Снегу у кузнеца Рыжика — лавка курорта. То, что
	# нужно для своего склона и канатки и чего в лавках Города нет. Санок, лыж и сноуборда нет
	# нарочно: их выдаёт прокат, рыбки за него — хозяину проката.
	"counter_snow": [[IDs.I.SHAPER, 1, 4], [IDs.I.PYLON, 1, 5], [IDs.I.CABLE, 2, 5], [IDs.I.GONDOLA, 1, 7],
			[IDs.I.SCOREBOARD, 1, 7]],
	# Лавка разведчика (ADR-020 § 9, #1877): у Уголька в Мурграде — то, что он «принёс из похода»:
	# игры для двора, свет и защита. Ничего из этого нет в других лавках.
	"counter_home": [[IDs.I.BASKETBALL, 1, 3], [IDs.I.HOOP, 1, 3], [IDs.I.FLASHLIGHT, 1, 4], [IDs.I.CAT_BED, 1, 3],
			[IDs.I.FLOWER_LAMP, 1, 3], [IDs.I.SIREN, 1, 6], [IDs.I.PHAROS, 1, 7]],
}
## Край лавки: где считать труд её товара (ревизия экономики) — у лавок Города свой Город,
## у лавки курорта — Снег, у лавки разведчика — Мурград. Нет в списке — Город.
const KIND_BIOME: Dictionary = {"counter_snow": Biomes.SNOW, "counter_home": Biomes.MEADOW}
## Лавка разведчика: её прилавок — и цвет строки рассвета о ней (home_line).
const HOME_COUNTER: String = "counter_home"
const HOME_COLOR: Color = Color(0.62, 0.92, 0.74)

## Редкий товар (ADR-020 § 6, #1323): в смены 4, 8, 12… одна лавка — по кругу RARE_ORDER —
## кладёт на прилавок вместо товара дня свою редкость: [предмет, сколько, цена в рыбках]. Того, что
## в её очереди, среди редкостей нет. Цена — по тем же правилам, что у товара дня: труд и
## перепродажу сверяют сценарий city_shops и ревизия экономики.
const RARE_EVERY: int = 4
const RARE_ORDER: Array = ["counter_toys", "counter_pie", "counter_green", "counter_fish"]
const RARE: Dictionary = {
	# Салютница: луч зажёгся — в небо летит салют, фейерверки не тратит.
	"counter_toys": [IDs.I.LAUNCHER, 1, 6],
	# Блинчики — стопка из трёх, как из печки с молоком.
	"counter_pie": [IDs.I.PANCAKE, 3, 5],
	# Росток света: растёт только под лучом и берёт его цвет.
	"counter_green": [IDs.I.LIGHT_BUD, 1, 5],
	# Сачок: ночную птицу — живой в птичий альбом.
	"counter_fish": [IDs.I.NET, 1, 4],
}
## Где редкость — для строк «Сегодня в лавке игрушек редкость…».
# i18n: таблица
const RARE_WHERE: Dictionary = {
	"counter_toys": "в лавке игрушек",
	"counter_pie": "в пекарне",
	"counter_green": "в зелёной лавке",
	"counter_fish": "в рыбной лавке",
}
## Цвет строк о редкости и рамки её ценника.
const RARE_COLOR: Color = Color(1.0, 0.84, 0.36)


## Товар дня у вещи kind в смену day: [предмет, сколько, цена]. [] — вещь не торгует. В её
## редкую смену — редкость (RARE).
static func offer(kind: String, day: int) -> Array:
	if is_rare(kind, day):
		return RARE[kind]
	var list: Array = GOODS.get(kind, [])
	if list.is_empty():
		return []
	return list[posmod(day - 1, list.size())]


## Вещь торгует (у неё есть очередь товаров).
static func sells(kind: String) -> bool:
	return GOODS.has(kind)


## Чья редкость в смену day: вещь-прилавок из RARE_ORDER ("" — в эту смену редкости нет).
static func rare_kind(day: int) -> String:
	if day < RARE_EVERY or posmod(day, RARE_EVERY) != 0:
		return ""
	return String(RARE_ORDER[posmod(day / RARE_EVERY - 1, RARE_ORDER.size())])


## В смену day на прилавке kind лежит редкость.
static func is_rare(kind: String, day: int) -> bool:
	return kind != "" and rare_kind(day) == kind


## Ближайшая смена с редкостью — day или позже.
static func next_rare_day(day: int) -> int:
	var d: int = maxi(day, RARE_EVERY)
	return d + posmod(-d, RARE_EVERY)


## Что и где редкость смены day: {"what": «салютница», «блинчики ×3», "where": «в лавке игрушек»}.
static func _rare_words(day: int) -> Dictionary:
	var kind: String = rare_kind(day)
	var g: Array = RARE[kind]
	return {"what": ware_text(int(g[0]), int(g[1])), "where": Tr.s(String(RARE_WHERE[kind]))}


## Строка о редкости для телескопа Звёздочки и карты в кабине котолёта — у планеты Города:
## сегодня, завтра или через сколько смен, что и в какой лавке. Это повод прилететь из другого
## края: смена у всех краёв одна, она летит с героями (Voyage).
static func rare_line(day: int) -> String:
	var at: int = next_rare_day(day)
	var args: Dictionary = _rare_words(at)
	if at == day:
		return Tr.f("Сегодня в Городе редкость: {what} — {where}!", args)
	if at == day + 1:
		return Tr.f("Завтра в Городе редкость: {what} — {where}.", args)
	args["n"] = at - day
	args["days"] = Tr.n(at - day, ["день", "дня", "дней"])
	return Tr.f("Через {n} {days} в Городе редкость: {what} — {where}.", args)


## Строка рассвета в Городе котиков, когда смена редкая: «Сегодня в лавке игрушек редкость:
## салютница!». "" — смена обычная или это не Город (глава, свой мир сервера).
static func dawn_line(day: int) -> String:
	if rare_kind(day) == "" or World.biome != Biomes.CITY or Game.mission != null or WorldPack.active():
		return ""
	return Tr.f("Сегодня {where} редкость: {what}!", _rare_words(day))


## Строка рассвета дома, в Мурграде: что сегодня в лавке разведчика и почём (#1877). Говорит, только
## когда рыбок в кошельке fish хватает: это приглашение, а не реклама. "" — рыбок мало, край другой,
## глава кампании или домика разведчика нет.
static func home_line(day: int, fish: int) -> String:
	if World.biome != Biomes.MEADOW or Game.mission != null or WorldPack.active():
		return ""
	var deal: Array = offer(HOME_COUNTER, day)
	if deal.is_empty() or fish < int(deal[2]):
		return ""
	for h in World.village_houses:
		if HouseInterior.home_shop(h) == HOME_COUNTER:
			return Tr.f("Лавка в Мурграде: сегодня {what} за {price}. Хозяин — {who}.", {
				"what": ware_text(int(deal[0]), int(deal[1])), "price": price_text(int(deal[2])),
				"who": Village.shown_name(h.owner_index())})
	return ""


## Сделка по предмету id — в любой день: [предмет, сколько, цена, вещь]. [] — лавки такого
## не продают. Хост сверяет покупку клиента по ней: какой сегодня товар дня, клиент решил сам.
static func deal_of(id: int) -> Array:
	for kind in GOODS:
		for g in GOODS[kind]:
			if int(g[0]) == id:
				return [id, int(g[1]), int(g[2]), String(kind)]
	for kind in RARE:
		var r: Array = RARE[kind]
		if int(r[0]) == id:
			return [id, int(r[1]), int(r[2]), String(kind)]
	return []


## Подсказка у прилавка kind в смену day: «[E] — купить: шишка за 2 рыбки», в редкую смену —
## «[E] — купить редкость: салютница за 6 рыбок». "" — вещь не торгует.
static func hint(kind: String, day: int) -> String:
	var deal: Array = offer(kind, day)
	if deal.is_empty():
		return ""
	var ware: Dictionary = {"what": ware_text(int(deal[0]), int(deal[1])), "price": price_text(int(deal[2]))}
	if is_rare(kind, day):
		return Tr.f("[E] — купить редкость: {what} за {price}", ware)
	return Tr.f("[E] — купить: {what} за {price}", ware)


## «шишка», «колосок ×3» — товар словами для подсказки и строки о покупке.
static func ware_text(id: int, n: int) -> String:
	var name: String = Tr.lower(Tr.s(DB.item_name(id)))
	return name if n <= 1 else "%s ×%d" % [name, n]


## То же для Tr.pack: название переведёт тот, кому строку покажут.
static func ware_word(id: int, n: int) -> String:
	var name: String = Tr.word(DB.item_name(id), true)
	return name if n <= 1 else Tr.join([name, " ×%d" % n], "")


## «за 2 рыбки»: число и слово в винительном падеже.
static func price_text(price: int) -> String:
	return "%d %s" % [price, Tr.n(price, ["рыбку", "рыбки", "рыбок"])]


## Дом с лавкой (Город котиков; в Снегу — кузница, в Мурграде — нора разведчика), в которой стоит герой p и где продают
## предмет id (null — нет).
## И свой герой, и герой клиента у хоста — по дому, в который вошёл (Player.guest_house: у
## прокси он запомнен на входе, #1037). Прежде хост искал дом клиента по месту — среди всех,
## чья карта накрывает героя, тот, где такой товар есть: соседние дома стоят стена к стене.
static func shop_of(p, id: int) -> VillageHouse:
	var deal: Array = deal_of(id)
	if deal.is_empty() or p == null or not is_instance_valid(p) or not p.has_method("guest_house"):
		return null
	var at = p.guest_house()
	if at is VillageHouse and _has_counter(at, String(deal[3])):
		return at
	return null


## В доме h стоит вещь kind: в Городе — по его делу (HouseInterior.TRADE_ITEMS), в других краях —
## прилавок в доме жителя (HouseInterior.HOME_SHOPS).
static func _has_counter(h: VillageHouse, kind: String) -> bool:
	return HouseInterior.counters_of(h).has(kind)


## Выдать покупку герою p (одиночная, хост; герою клиента — по InvOp.RENT). Рыбки он уже
## отдал из своего кошелька. Итог: {"ok": выдано, "text": что сказать}. Отказ — рыбки вернутся.
## Не влезло в рюкзак — остаток ложится за дверь лавки, на улицу, и об этом сказано.
static func hand_out(p, id: int) -> Dictionary:
	# Строки — ключи: герою клиента их переведёт он сам (ответ InvOp.RENT), своему — _notify.
	var deal: Array = deal_of(id)
	if deal.is_empty():
		return {"ok": false, "text": "В лавке такого нет"}   # i18n: таблица
	var shop: VillageHouse = shop_of(p, id)
	if shop == null:
		return {"ok": false, "text": "Лавка далеко: покупают у прилавка"}   # i18n: таблица
	var inv: Inventory = p.get("inv")
	var left: int = inv.add(id, int(deal[1]))
	if left > 0:
		ItemEntity.drop(id, left, shop.door_pos())
		return {"ok": true, "text": "Рюкзак полон: покупка лежит за дверью лавки"}   # i18n: таблица
	return {"ok": true, "text": ""}
