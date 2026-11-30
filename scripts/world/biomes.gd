class_name Biomes
extends RefCounted
## Биомы — миры, между которыми летает котолёт (docs/rocket.md). Каждый биом — свой мир
## со своим сидом и сохранением. Здесь только данные: порядок, имена, цвета карты и
## груз, который надо накопить на складе, чтобы туда улететь.
##
## Порядок полётов — цепочка ORDER: первый перелёт всегда открыт (Снег), каждый
## следующий открывается, когда в текущем биоме выполнено TASKS_TO_OPEN заданий
## деревни. Вернуться в уже открытый биом можно всегда — за четверть груза
## (маршрут проложен, RETURN_SHARE).

const MEADOW: String = "meadow"
const SNOW: String = "snow"
const MUSHROOM: String = "mushroom"
const CITY: String = "city"
const MOUNTAINS: String = "mountains"
const HELL: String = "hell"

## Цепочка перелётов: стартовый мир Мурграда первым.
const ORDER: Array[String] = [MEADOW, SNOW, MUSHROOM, CITY, MOUNTAINS, HELL]
## Заданий деревни в текущем биоме, чтобы открылся следующий по цепочке.
const TASKS_TO_OPEN: int = 5
## Обратный (повторный) рейс в открытый биом: доля полного груза.
const RETURN_SHARE: float = 0.25

## Имя на карте кабины и на доске склада.
const NAMES: Dictionary = {
	MEADOW: "Мурград",
	SNOW: "Снег",
	MUSHROOM: "Грибной лес",
	CITY: "Город котиков",
	MOUNTAINS: "Горы",
	HELL: "Адский край",
}
## Одной строкой — что там (подсказка на карте).
const BLURBS: Dictionary = {
	MEADOW: "луга, сакуры и Мурград",
	SNOW: "снег, лёд и ёлочки, котики в шарфах",
	MUSHROOM: "грибы выше домиков и светлячки",
	CITY: "густой город и пекарня",
	MOUNTAINS: "высокие горы и пещеры с рудой",
	HELL: "лава, жар и огненные котики",
}
## Цвет кружка на карте биомов.
const COLORS: Dictionary = {
	MEADOW: Color("#7ED957"),
	SNOW: Color("#E8F4FF"),
	MUSHROOM: Color("#C78CF0"),
	CITY: Color("#F2B866"),
	MOUNTAINS: Color("#9AA4B4"),
	HELL: Color("#F0603A"),
}

## Груз склада для полёта в биом: id предмета → сколько. Список — «что пригодится
## там»: в Снег — дрова, уголь и еда, в Грибной — семечки и свет, в Адский — камень.
static func cargo_full(b: String) -> Dictionary:
	match b:
		SNOW:
			return {IDs.I.LOG: 30, IDs.I.STONE: 80, IDs.I.COAL: 20, IDs.I.COPPER_ORE: 15,
					IDs.I.IRON_ORE: 8, IDs.I.APPLE: 8, IDs.I.FLOWER: 5}
		MUSHROOM:
			return {IDs.I.LOG: 20, IDs.I.LAMP: 10, IDs.I.SPORE_FIBER: 20, IDs.I.GLASS: 10,
					IDs.I.CRYSTAL: 8, IDs.I.SEED_BUSH: 4}
		CITY:
			return {IDs.I.STONE: 100, IDs.I.GLASS: 20, IDs.I.COPPER_INGOT: 10,
					IDs.I.IRON_INGOT: 10, IDs.I.PANEL: 20, IDs.I.CHERRY: 8}
		MOUNTAINS:
			return {IDs.I.STONE: 100, IDs.I.IRON_ORE: 15, IDs.I.COAL: 25, IDs.I.LOG: 20,
					IDs.I.LAMP: 6}
		HELL:
			return {IDs.I.STONE: 120, IDs.I.CRYSTAL: 12, IDs.I.IRON_INGOT: 12,
					IDs.I.GLASS: 10, IDs.I.COCONUT: 6}
		MEADOW:
			return {IDs.I.LOG: 30, IDs.I.STONE: 60, IDs.I.COAL: 20, IDs.I.APPLE: 8}
	return {}


## Груз для рейса: в первый раз — полный список, в открытый биом — четверть (не меньше 1).
static func cargo(b: String, route_open: bool) -> Dictionary:
	var full: Dictionary = cargo_full(b)
	if not route_open:
		return full
	var out: Dictionary = {}
	for id in full:
		out[id] = maxi(1, int(ceil(float(full[id]) * RETURN_SHARE)))
	return out


## Атласный «биом» поверхности (DB.BIOMES): 0 — луг, 3 — снег, 4 — мицелий грибного леса.
static func atlas_surface(b: String) -> int:
	match b:
		SNOW:
			return 3
		MUSHROOM:
			return 4
	return 0


## Какие растения сажает генератор мира (вперемешку, с повторами — чаще).
static func plant_kinds(b: String) -> Array:
	match b:
		SNOW:
			return ["spruce", "spruce", "spruce", "bush"]
		MUSHROOM:
			return ["mushroom", "mushroom", "mushroom", "bush"]
	return ["bush", "bush", "apple", "apple", "sakura"]


## Дерево деревни и садиков в этом биоме: сакуры, яблони и пальмы заменяются
## ёлочкой в снегу и гигантским грибом в грибном лесу ("" — без замены).
static func tree_swap(b: String) -> String:
	match b:
		SNOW:
			return "spruce"
		MUSHROOM:
			return "mushroom"
	return ""


## Деревья-свечники из тайлов и пальмы у озёр — только в биомах без своих деревьев.
static func native_trees(b: String) -> bool:
	return tree_swap(b) == ""


static func name_of(b: String) -> String:
	return String(NAMES.get(b, b))


static func is_known(b: String) -> bool:
	return ORDER.has(b)


static func index_of(b: String) -> int:
	return ORDER.find(b)


## Следующий по цепочке ("" — дальше биомов нет).
static func next_of(b: String) -> String:
	var i: int = ORDER.find(b)
	if i < 0 or i + 1 >= ORDER.size():
		return ""
	return ORDER[i + 1]


## Сид мира биома: из сида стартового мира, у каждого биома свой.
static func world_seed(home_seed: int, b: String) -> int:
	if b == MEADOW:
		return home_seed
	return absi(hash("%d/%s" % [home_seed, b])) % 2000000000
