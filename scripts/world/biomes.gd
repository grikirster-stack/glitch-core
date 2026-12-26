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
## Ёлочный лес (#1245, docs/forest.md): густой ельник, грибы под ёлками. Последним в цепочке:
## край, вставленный в середину, оказался бы закрыт у тех, кто уже улетел дальше
## (Voyage.can_fly_to открывает следующий за самым дальним, где был игрок).
const FOREST: String = "forest"
## Костяной край (#1263, docs/bones.md): столовые горы уступами, в обрывах и пещерах — кости древних
## зверей. Последним в цепочке, за Ёлочным лесом (почему последним — у FOREST).
const BONES: String = "bones"

## Цепочка перелётов: стартовый мир Мурграда первым.
const ORDER: Array[String] = [MEADOW, SNOW, MUSHROOM, CITY, MOUNTAINS, HELL, FOREST, BONES]
## Заданий деревни в текущем биоме, чтобы открылся следующий по цепочке.
const TASKS_TO_OPEN: int = 5
## Обратный (повторный) рейс в открытый биом: доля полного груза.
const RETURN_SHARE: float = 0.25

## Имя на карте кабины и на доске склада; оно же — в книге рецептов (RecipeAlbum).
# i18n: таблица
const NAMES: Dictionary = {
	MEADOW: "Мурград",
	SNOW: "Снег",
	MUSHROOM: "Грибной лес",
	CITY: "Город котиков",
	MOUNTAINS: "Горы",
	HELL: "Адский край",
	FOREST: "Ёлочный лес",
	BONES: "Костяной край",
}
## Одной строкой — что там (подсказка на карте); переводит показ.
# i18n: таблица
# TRANSLATORS: что есть в краю — после «Там …» и «Мы здесь — …»: «луга, сакуры и Мурград»
const BLURBS: Dictionary = {
	MEADOW: "луга, сакуры и Мурград",
	SNOW: "снег, лёд и ёлочки, котики в ушанках и варежках",
	MUSHROOM: "грибы выше домиков и светлячки",
	CITY: "кварталы в четыре этажа, ратуша с часами и пекарня",
	MOUNTAINS: "высокие горы и пещеры с рудой",
	HELL: "лава, жар и огненные котики",
	FOREST: "густой ельник, мох и грибы под ёлками",
	BONES: "столовые горы уступами и древние кости в обрывах",
}
## Цвет кружка на карте биомов.
const COLORS: Dictionary = {
	MEADOW: Color("#7ED957"),
	SNOW: Color("#E8F4FF"),
	MUSHROOM: Color("#C78CF0"),
	CITY: Color("#F2B866"),
	MOUNTAINS: Color("#9AA4B4"),
	HELL: Color("#F0603A"),
	FOREST: Color("#3E8A5A"),
	BONES: Color("#E2B878"),
}
## Значок края 7×7 пикселей (с тёмным контуром — 9×9): дерево Мурграда, снежинка, гриб, домик,
## горы со снежными шапками, пламя, ель Ёлочного леса. На доске почты значок заменил цветной квадратик: по цвету
## край не узнать, название было слышно только по E (аудит декабря 2026, § 15). «#» — цвет края
## (COLORS), «+» — он же темнее, «*» — белый блик, «.» — пусто.
const MARKS: Dictionary = {
	MEADOW: ["..###..", ".#####.", "#######", ".#####.", "..###..", "...+...", "..+++.."],
	SNOW: ["...#...", ".#.#.#.", "..###..", "#######", "..###..", ".#.#.#.", "...#..."],
	MUSHROOM: ["..###..", ".#*###.", "#*#####", "#######", "..+++..", "..+++..", "..+++.."],
	CITY: ["...#...", "..###..", ".#####.", "#######", ".#+#+#.", ".#####.", ".##+##."],
	MOUNTAINS: [".......", "..*....", ".*#*...", ".###.*.", "#####*#", "#######", "#######"],
	HELL: ["...#...", "..##...", "..###.#", ".#####.", "##*####", "#**###.", ".#####."],
	FOREST: ["...#...", "..###..", ".#*###.", "..###..", ".#*###.", "#######", "...+..."],
	BONES: ["##.....", "#*#....", ".###...", "..###..", "...###.", "....#*#", ".....##"],
}
## Сторона значка края с контуром, px.
const MARK_SIDE: int = 9
const MARK_OUT: Color = Color("#2A1E24")

## Груз склада для полёта в биом: id предмета → сколько. Список — «что пригодится
## там»: в Снег — дрова, уголь и еда, в Грибной — семечки и свет, в Адский — камень, в
## Ёлочный лес — фонари (под ёлками темно), железо и стекло.
## Цена растёт по цепочке (docs/economy.md): ~7,4 → 7,7 → 8,7 → 9,9 → 10,8 → 12,2 мин копки.
static func cargo_full(b: String) -> Dictionary:
	match b:
		SNOW:
			return {IDs.I.LOG: 30, IDs.I.STONE: 80, IDs.I.COAL: 20, IDs.I.COPPER_ORE: 15,
					IDs.I.IRON_ORE: 8, IDs.I.APPLE: 8, IDs.I.FLOWER: 5}
		MUSHROOM:
			return {IDs.I.LOG: 30, IDs.I.LAMP: 14, IDs.I.SPORE_FIBER: 24, IDs.I.GLASS: 16,
					IDs.I.CRYSTAL: 14, IDs.I.IRON_INGOT: 8, IDs.I.SEED_BUSH: 4}
		CITY:
			return {IDs.I.STONE: 100, IDs.I.GLASS: 20, IDs.I.COPPER_INGOT: 10,
					IDs.I.IRON_INGOT: 10, IDs.I.PANEL: 20, IDs.I.CHERRY: 8}
		MOUNTAINS:
			return {IDs.I.STONE: 120, IDs.I.IRON_ORE: 20, IDs.I.COAL: 25, IDs.I.LOG: 20,
					IDs.I.LAMP: 8, IDs.I.COCONUT: 4}   # кокосы в горы — там пальм нет
		HELL:
			return {IDs.I.STONE: 140, IDs.I.CRYSTAL: 16, IDs.I.IRON_INGOT: 14,
					IDs.I.GLASS: 14, IDs.I.COCONUT: 6}
		FOREST:
			return {IDs.I.STONE: 100, IDs.I.LAMP: 12, IDs.I.IRON_INGOT: 18, IDs.I.GLASS: 14,
					IDs.I.COAL: 24, IDs.I.CRYSTAL: 10}
		BONES:
			# Брёвна — в краю без деревьев; фонари — в пещеры за костями; железо — на кирки и
			# подпорки раскопа; кристаллы — на лампы раскопщиков; еда в дорогу. Последний край
			# цепочки — груз дороже прошлого (docs/economy.md § 3).
			return {IDs.I.LOG: 60, IDs.I.LAMP: 16, IDs.I.IRON_INGOT: 28, IDs.I.GLASS: 16,
					IDs.I.COAL: 36, IDs.I.CRYSTAL: 10, IDs.I.APPLE: 10}
		MEADOW:
			return {IDs.I.LOG: 30, IDs.I.STONE: 60, IDs.I.COAL: 20, IDs.I.APPLE: 8}
	return {}


## Груз для рейса: в первый раз — полный список, в открытый биом — четверть (не меньше 1).
## Собирают его в мире, откуда летят (from, по умолчанию — текущий): плод, который там
## не растёт, заменяется местным (local_item).
static func cargo(b: String, route_open: bool, from: String = "") -> Dictionary:
	var here: String = from if from != "" else World.biome
	var full: Dictionary = {}
	for id0 in cargo_full(b):
		var lid: int = local_item(here, int(id0))
		full[lid] = int(full.get(lid, 0)) + int(cargo_full(b)[id0])
	if not route_open:
		return full
	var out: Dictionary = {}
	for id in full:
		out[id] = maxi(1, int(ceil(float(full[id]) * RETURN_SHARE)))
	return out


## Местный плод мира: где нет сакур, яблонь и пальм (снег, грибы — tree_swap), задания
## и груз просят то, что там растёт: шишки в снегу, грибы в грибном лесу. Свой мир
## сервера, где эти деревья есть (WorldPack plants.kinds), — без замены.
const LOCAL_FRUIT: Dictionary = {SNOW: IDs.I.SEED_SPRUCE, MUSHROOM: IDs.I.MUSHROOM,
		MOUNTAINS: IDs.I.SEED_SPRUCE, HELL: IDs.I.MUSHROOM, FOREST: IDs.I.SEED_SPRUCE, BONES: IDs.I.COCONUT}
const FRUIT_PLANT: Dictionary = {IDs.I.CHERRY: "sakura", IDs.I.APPLE: "apple", IDs.I.COCONUT: "palm"}
## Свой список растений мира сервера (plants.kinds): его ставит WorldPack, когда применяет файл
## мира, и убирает, когда снимает. Пусто — растёт то, что положено краю. Сам Biomes файлов мира не
## читает: он нужен и меню, а разбор файла мира тянет за собой всю игру (#1516).
static var own_plants: Array = []


static func local_item(b: String, id: int) -> int:
	if not LOCAL_FRUIT.has(b) or not FRUIT_PLANT.has(id):
		return id
	if own_plants.has(String(FRUIT_PLANT[id])):
		return id
	return int(LOCAL_FRUIT[b])


## Атласный «биом» поверхности (DB.BIOMES): 0 — луг, 3 — снег, 4 — мицелий грибного леса,
## 6 — лесная подстилка Ёлочного леса (мох и хвоя), 7 — сухая земля Костяного края.
static func atlas_surface(b: String) -> int:
	match b:
		SNOW:
			return 3
		MUSHROOM:
			return 4
		FOREST:
			return 6
		BONES:
			return 7
		HELL:
			return 2   # красная порода глубин — и на поверхности: выжженная земля
	return 0


## Какие растения сажает генератор мира (вперемешку, с повторами — чаще).
static func plant_kinds(b: String) -> Array:
	match b:
		SNOW:
			return ["spruce", "spruce", "spruce", "bush"]
		MUSHROOM:
			return ["mushroom", "mushroom", "mushroom", "bush"]
		MOUNTAINS:
			return ["spruce", "spruce", "bush", "apple"]
		HELL:
			return ["mushroom", "bush"]
		CITY:
			return ["sakura", "apple", "bush", "bush"]
		FOREST:
			return ["spruce", "spruce", "boletus", "bush"]   # частокол ёлок — World._place_forest
		BONES:
			return ["bush", "bush", "bush", "palm"]   # сухие кусты, редкие пальмы
	return ["bush", "bush", "apple", "apple", "sakura"]


## Дерево деревни и садиков в этом биоме: сакуры, яблони и пальмы заменяются
## ёлочкой в снегу, горах и Ёлочном лесу, пальмой в Костяном краю, гигантским грибом в грибном лесу
## и в Адском краю
## («огненные грибы»; "" — без замены).
static func tree_swap(b: String) -> String:
	match b:
		SNOW, MOUNTAINS, FOREST:
			return "spruce"
		MUSHROOM, HELL:
			return "mushroom"
		BONES:
			return "palm"
	return ""


## Генератор мира по биому (World.generate, поверх — свой мир сервера WorldPack):
##   height — средняя высота поверхности (меньше — выше над морем), hills — холмистость,
##   caves — пещеры, lava — лава в глубине, trees — свечники, ores — богатство руд,
##   peaks — выше этой строки поверхность — голая скала (горы), lava_sea — моря и озёра
##   лавы вместо воды (Адский край), houses — сколько домов в кварталах города самое
##   меньшее (Город котиков: World._place_city, docs/city.md), terraces — поверхность уступами по
##   столько клеток (Костяной край: столовые горы), sandstone — столько клеток песчаника под
##   травой вместо глины, fossils — окаменелых костей в обрывах и пещерах (1 — как задумано),
##   murosaur — пещера со скелетом мурозавра (World._place_murosaur), obsidian — доля породы у лавы,
##   застывшей обсидиановой коркой (Адский край, World._place_obsidian), peak_crystals — на скольких
##   вершинах друзы кристаллов, goats — сколько коз-котиков-альпинистов (Горы, #1297), volcano —
##   гора с лавовым озером, что извергается раз в два дня (Адский край, Volcano).
const GEN: Dictionary = {
	MOUNTAINS: {"height": 40.0, "hills": 2.6, "caves": 1.25, "trees": 0.5, "peaks": 30,
		"peak_crystals": 4, "goats": 5, "ores": {"coal": 1.4, "copper": 1.4, "iron": 1.7, "crystal": 1.3}},
	HELL: {"height": 46.0, "hills": 1.3, "caves": 1.15, "lava": 2.6, "trees": 0.0, "lava_sea": true,
		"obsidian": 0.6, "volcano": true, "ores": {"coal": 1.6, "crystal": 1.5, "iron": 1.2, "sulfur": 2.2}},   # сера — у лавы, а её тут море
	CITY: {"height": 44.0, "hills": 0.25, "caves": 0.7, "trees": 0.3, "houses": 21,
		"ores": {"copper": 1.2, "scrap": 1.6}},
	# Ёлочный лес: мягкие холмы под ельником, руды как на лугу, угля чуть больше (торф под мхом).
	FOREST: {"height": 42.0, "hills": 1.5, "caves": 0.9, "trees": 0.0,
		"ores": {"coal": 1.2}},
	# Костяной край: уступы по три клетки (запрыгнуть можно), песчаник в обрывах, пещер больше.
	BONES: {"height": 44.0, "hills": 1.8, "caves": 1.3, "trees": 0.0, "terraces": 3, "sandstone": 6,
		"fossils": 1.0, "murosaur": true, "ores": {"coal": 0.8, "iron": 1.2, "copper": 1.1}},
}


## Параметр генератора key для биома b (def — как в Мурграде).
static func gen(b: String, key: String, def):
	return (GEN.get(b, {}) as Dictionary).get(key, def)


## Множитель руды kind в биоме b (1 — как в Мурграде).
static func ore(b: String, kind: String) -> float:
	return float(((GEN.get(b, {}) as Dictionary).get("ores", {}) as Dictionary).get(kind, 1.0))


## Деревья-свечники из тайлов и пальмы у озёр — только в биомах без своих деревьев.
static func native_trees(b: String) -> bool:
	return tree_swap(b) == ""


## Растёт ли в краю каучуковое дерево (docs/rubber.md): в тёплых краях, где свои сакуры и
## яблони. В свой мир сервера с собственным списком растений — только если оно в нём названо.
static func rubber_grows(b: String) -> bool:
	return native_trees(b) and (own_plants.is_empty() or own_plants.has("rubber"))


## Нарисовать значок края b (MARKS) на холсте ci: at — левый верхний угол квадрата
## MARK_SIDE × MARK_SIDE px. У края без значка — прежний квадратик его цвета в контуре.
static func draw_mark(ci: CanvasItem, at: Vector2, b: String) -> void:
	var col: Color = COLORS.get(b, Color.WHITE)
	var pat: Array = MARKS.get(b, [])
	if pat.is_empty():
		ci.draw_rect(Rect2(at + Vector2(1.0, 1.0), Vector2(7.0, 7.0)), MARK_OUT)
		ci.draw_rect(Rect2(at + Vector2(2.0, 2.0), Vector2(5.0, 5.0)), col)
		return
	# Контур: пустые соседи закрашенных пикселей по сторонам — значок читается на любой доске.
	for y in pat.size():
		var row: String = pat[y]
		for x in row.length():
			if row[x] == ".":
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.y < 0 or q.y >= pat.size() or q.x < 0 or q.x >= row.length() or String(pat[q.y])[q.x] == ".":
					ci.draw_rect(Rect2(at + Vector2(float(q.x + 1), float(q.y + 1)), Vector2.ONE), MARK_OUT)
	var dark: Color = col.darkened(0.38)
	for y in pat.size():
		var row: String = pat[y]
		for x in row.length():
			var ch: String = row[x]
			if ch == ".":
				continue
			var c: Color = col if ch == "#" else (dark if ch == "+" else Color.WHITE)
			ci.draw_rect(Rect2(at + Vector2(float(x + 1), float(y + 1)), Vector2.ONE), c)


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
