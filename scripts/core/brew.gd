class_name Brew
extends RefCounted
## Секретный рецепт мира (ADR-029): что варит котёл (Cauldron).
##
## У каждого мира свой рецепт «Мышиного зелья» — три разных дара края из его кладовой. Кладовая
## (larder) — то, что в этом краю растёт и лежит в земле: цветок, колосок, яйцо пыхтунов, уголь
## и плоды местных деревьев. Рецепт задают сид мира и край: у хоста и у клиента он один и тот
## же без пересылки, а у друга в его мире — свой («а у меня в мире…»).
##
## Котёл судит варку счётом: сколько из положенных даров входят в рецепт (hits). Все три —
## рецепт найден. Порядок не важен; один и тот же дар дважды в котёл не кладут.
##
## Какое зелье выходит, решает край (этап К3, ADR-029 § 14–18, § 21–22): у Адского края своё —
## «Огненное», у Снега — «Ледяное», у Гор — «Горное», у Грибного леса — «Грибное», у Города
## котиков — «Городское», у Ёлочного леса — «Лесное», у Костяного края — «Песчаное», на лугу —
## «Мышиное» (potion_of).
##
## Привезённые дары (Т1, #908; ADR-029 § 23): зелье края, который уже в книге рецептов котика,
## варится в любом котле — из даров того края, по рецепту края этой вселенной (land_recipe).
##
## От автозагрузок класс не зависит: сид, край и свои растения мира сервера передаёт тот, кто
## зовёт.

const SALT: int = 0x42524557   # «BREW»
## Старая книжка с рецептом (этап К4): у кого из жителей Мурграда она стоит на полке. Номера
## жителей (Village.NPCS): Бабушка Мурлыка, Рыжик, Уголёк, Звёздочка, Зелёнчик — не садовница
## (3): она называет свой дар сама.
const BOOK_OWNERS: Array = [0, 1, 2, 4, 5]
const BOOK_SALT: int = 0x424F4F4B   # «BOOK»
## Даров в рецепте — и в котле.
const PARTS: int = 3
## Меньше даров в кладовой не бывает: иначе рецепт угадывался бы с первой-второй варки.
const LARDER_MIN: int = 5
## Что растёт в каждом краю (генератор сажает кусты, колоски и гнёзда везде): растение → дар.
const COMMON: Array = [["bush", IDs.I.FLOWER], ["wheat", IDs.I.WHEAT], ["nest", IDs.I.EGG]]
## Плоды деревьев: в кладовую идут те, что растут в этом краю.
const FRUITS: Array = [["apple", IDs.I.APPLE], ["sakura", IDs.I.CHERRY], ["spruce", IDs.I.SEED_SPRUCE],
		["mushroom", IDs.I.MUSHROOM], ["palm", IDs.I.COCONUT], ["boletus", IDs.I.MUSHROOM]]
## Что лежит в земле любого края. Уголь — в кладовой всегда; остальным она добирается до
## LARDER_MIN в своём мире сервера, где растений мало.
const SPARE: Array = [IDs.I.COAL, IDs.I.CLAY, IDs.I.SAND, IDs.I.STONE]


## Кладовая края по растениям, которые сажает его генератор (kinds). own — список растений
## своего мира сервера: там кусты, колоски и гнёзда растут, только если названы.
static func larder_of(kinds: Array, own: bool = false) -> Array:
	var out: Array = []
	for row in COMMON:
		if not own or kinds.has(String(row[0])):
			out.append(int(row[1]))
	out.append(int(SPARE[0]))
	for row in FRUITS:
		if kinds.has(String(row[0])) and not out.has(int(row[1])):
			out.append(int(row[1]))
	for id in SPARE:
		if out.size() >= LARDER_MIN:
			break
		if not out.has(int(id)):
			out.append(int(id))
	return out


## Своё зелье края: что варит котёл по рецепту мира в краю biome.
const POTIONS: Dictionary = {Biomes.HELL: IDs.I.FIRE_POTION, Biomes.SNOW: IDs.I.ICE_POTION,
		Biomes.MOUNTAINS: IDs.I.MOUNTAIN_POTION, Biomes.MUSHROOM: IDs.I.MUSHROOM_POTION,
		Biomes.CITY: IDs.I.CITY_POTION, Biomes.FOREST: IDs.I.FOREST_POTION, Biomes.BONES: IDs.I.SAND_POTION}


static func potion_of(biome: String) -> int:
	return int(POTIONS.get(biome, IDs.I.MOUSE_POTION))


## Это зелье какого-нибудь края (мышиное или своё зелье края).
static func is_potion(id: int) -> bool:
	return id == IDs.I.MOUSE_POTION or POTIONS.values().has(id)


## Склянки зелий для розыгрыша (ADR-029 § 19): зелье края, перелитое в пустую склянку, — по
## порядку краёв. Номер в этом списке плюс один — байт склянки в строке Msg.MOBS (0 — вода).
const FLASK_POTIONS: Array = [IDs.I.MOUSE_POTION, IDs.I.FIRE_POTION, IDs.I.ICE_POTION, IDs.I.MOUNTAIN_POTION,
		IDs.I.MUSHROOM_POTION, IDs.I.CITY_POTION, IDs.I.FOREST_POTION, IDs.I.SAND_POTION]
const FLASKS: Dictionary = {IDs.I.MOUSE_POTION: IDs.I.FLASK_MOUSE, IDs.I.FIRE_POTION: IDs.I.FLASK_FIRE,
		IDs.I.ICE_POTION: IDs.I.FLASK_ICE, IDs.I.MOUNTAIN_POTION: IDs.I.FLASK_MOUNTAIN,
		IDs.I.MUSHROOM_POTION: IDs.I.FLASK_MUSHROOM, IDs.I.CITY_POTION: IDs.I.FLASK_CITY,
		IDs.I.FOREST_POTION: IDs.I.FLASK_FOREST, IDs.I.SAND_POTION: IDs.I.FLASK_SAND}


## Склянка с зельем potion (0 — у этого зелья склянки нет).
static func flask_of(potion: int) -> int:
	return int(FLASKS.get(potion, 0))


## Какое зелье в склянке flask (0 — это не склянка зелья: пустая или с водой).
static func flask_potion(flask: int) -> int:
	for potion in FLASKS:
		if int(FLASKS[potion]) == flask:
			return int(potion)
	return 0


## Кладовая края biome. own_kinds — растения своего мира сервера (WorldPack.plant_kinds()),
## пусто — обычный мир.
static func larder(biome: String, own_kinds: Array = []) -> Array:
	if own_kinds.is_empty():
		return larder_of(Biomes.plant_kinds(biome))
	return larder_of(own_kinds, true)


## Все дары всех краёв по порядку: общие (цветок, колосок, яйцо), плоды деревьев и то, что лежит в
## земле. Любая кладовая — из этого списка (larder_of). Котёл шлёт по сети номера даров: сначала
## своей кладовой, за ней — остальные из этого списка (Cauldron.net_pool, Т1).
static func all_gifts() -> Array:
	var out: Array = []
	for row in COMMON:
		out.append(int(row[1]))
	for row in FRUITS:
		if not out.has(int(row[1])):
			out.append(int(row[1]))
	for id in SPARE:
		if not out.has(int(id)):
			out.append(int(id))
	return out


## Края котолёта (Biomes.ORDER), в обычной кладовой которых есть дар id.
static func lands_with(id: int) -> Array:
	var out: Array = []
	for b in Biomes.ORDER:
		if larder(String(b)).has(id):
			out.append(String(b))
	return out


## Рецепт края biome в этой вселенной (Т1): сид мира края — от сида стартового мира, как у котолёта
## (Biomes.world_seed); кладовая — обычная для края. Его варит любой котёл тому, у кого край в книге
## рецептов (Cauldron.foreign_potion). Свой мир сервера с другими растениями здесь не угадать —
## в нём рецепт свой (world_recipe котла).
static func land_recipe(home_seed: int, biome: String) -> Array:
	return recipe(Biomes.world_seed(home_seed, biome), biome)


## Рецепт мира: PARTS разных даров из кладовой края. Первый — тот, что называет садовница.
static func recipe(world_seed: int, biome: String, own_kinds: Array = []) -> Array:
	var pool: Array = larder(biome, own_kinds)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _mix(world_seed, biome)
	for i in range(pool.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var kept: int = pool[i]
		pool[i] = pool[j]
		pool[j] = kept
	return pool.slice(0, PARTS)


## У кого из жителей стоит книжка с рецептом мира (номер в Village.NPCS): по сиду и краю, как и
## сам рецепт, — у хоста и у клиента один и тот же. Книжка называет второй дар рецепта.
static func book_owner(world_seed: int, biome: String) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _mix(world_seed, biome) ^ BOOK_SALT
	return int(BOOK_OWNERS[rng.randi_range(0, BOOK_OWNERS.size() - 1)])


## Сколько даров из котла pot входят в рецепт (каждый дар считается один раз).
static func hits(recipe_ids: Array, pot: Array) -> int:
	var seen: Array = []
	for id in pot:
		if recipe_ids.has(int(id)) and not seen.has(int(id)):
			seen.append(int(id))
	return seen.size()


## Рецепт ли это: в котле ровно те дары, что в рецепте.
static func is_recipe(recipe_ids: Array, pot: Array) -> bool:
	return pot.size() == recipe_ids.size() and hits(recipe_ids, pot) == recipe_ids.size()


## Сколько разных варок возможно в краю с кладовой из n даров: сочетания из n по PARTS.
static func combos(n: int) -> int:
	var out: int = 1
	for i in PARTS:
		out = out * (n - i) / (i + 1)
	return maxi(out, 0)


static func _mix(world_seed: int, biome: String) -> int:
	var h: int = (world_seed * 73856093) ^ (int(biome.hash()) * 19349663) ^ SALT
	return h & 0x7FFFFFFFFFFFFFFF
