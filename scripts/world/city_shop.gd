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
## Порядок — очередь товаров дня: смена 1 — первый, смена 2 — второй, дальше по кругу.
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
	# покупатели у прилавка игрока (до двух рыбок с полной серией).
	"counter_pie": [[IDs.I.PIE, 1, 5]],
}


## Товар дня у вещи kind в смену day: [предмет, сколько, цена]. [] — вещь не торгует.
static func offer(kind: String, day: int) -> Array:
	var list: Array = GOODS.get(kind, [])
	if list.is_empty():
		return []
	return list[posmod(day - 1, list.size())]


## Вещь торгует (у неё есть очередь товаров).
static func sells(kind: String) -> bool:
	return GOODS.has(kind)


## Сделка по предмету id — в любой день: [предмет, сколько, цена, вещь]. [] — лавки такого
## не продают. Хост сверяет покупку клиента по ней: какой сегодня товар дня, клиент решил сам.
static func deal_of(id: int) -> Array:
	for kind in GOODS:
		for g in GOODS[kind]:
			if int(g[0]) == id:
				return [id, int(g[1]), int(g[2]), String(kind)]
	return []


## «шишка», «колосок ×3» — товар словами для подсказки и строки о покупке.
static func ware_text(id: int, n: int) -> String:
	var name: String = Tr.s(DB.item_name(id)).to_lower()
	return name if n <= 1 else "%s ×%d" % [name, n]


## «за 2 рыбки»: число и слово в винительном падеже.
static func price_text(price: int) -> String:
	return "%d %s" % [price, Tr.n(price, ["рыбку", "рыбки", "рыбок"])]


## Дом Города котиков, в лавке которого стоит герой p и где продают предмет id (null — нет).
## Свой герой — по дому, в который вошёл; герой клиента у хоста — по месту: карта дома лежит у
## двери (HouseInterior.may_cover). Соседние дома стоят стена к стене, поэтому хост ищет среди
## всех домов, чья карта накрывает героя, тот, где такой товар есть.
static func shop_of(p, id: int) -> VillageHouse:
	var deal: Array = deal_of(id)
	if deal.is_empty() or p == null or not is_instance_valid(p):
		return null
	var own = p.get("house")
	if own is VillageHouse:
		return own if _has_counter(own, String(deal[3])) else null
	if not bool(p.get("net_inside")):
		return null
	for h in World.village_houses:
		if not is_instance_valid(h):
			continue
		var vh: VillageHouse = h
		if _has_counter(vh, String(deal[3])) and HouseInterior.may_cover(vh.door_pos(), p.global_position,
				HouseInterior.reach_up(vh)):
			return vh
	return null


## В доме h стоит вещь kind (по его делу: HouseInterior.TRADE_ITEMS).
static func _has_counter(h: VillageHouse, kind: String) -> bool:
	return (HouseInterior.TRADE_ITEMS.get(h.trade(), []) as Array).has(kind)


## Выдать покупку герою p (одиночная, хост; герою клиента — по InvOp.RENT). Рыбки он уже
## отдал из своего кошелька. Итог: {"ok": выдано, "text": что сказать}. Отказ — рыбки вернутся.
## Не влезло в рюкзак — остаток ложится за дверь лавки, на улицу, и об этом сказано.
static func hand_out(p, id: int) -> Dictionary:
	var deal: Array = deal_of(id)
	if deal.is_empty():
		return {"ok": false, "text": Tr.s("В лавке такого нет")}
	var shop: VillageHouse = shop_of(p, id)
	if shop == null:
		return {"ok": false, "text": Tr.s("Лавка далеко: покупают у прилавка")}
	var inv: Inventory = p.get("inv")
	var left: int = inv.add(id, int(deal[1]))
	if left > 0:
		ItemEntity.drop(id, left, shop.door_pos())
		return {"ok": true, "text": Tr.s("Рюкзак полон: покупка лежит за дверью лавки")}
	return {"ok": true, "text": ""}
