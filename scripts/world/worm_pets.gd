class_name WormPets
extends RefCounted
## Ручной червь (docs/worms.md): правила, общие для дикого червя, норы, кормушки и ящика
## запроса. Состояние живёт в постройках (нора хранит червя) — отдельного списка червей
## у мира нет: сохранение и сеть идут общим путём машин.
##
## Петля: дикого червя три раза угостить из лапы → он заселяется в свободную нору героя →
## в ящике червя выбран образец → червь съедает лакомство из кормушки, уходит в рейс и
## приносит груз в ящик. Нет еды — спит в норе; ящик полон — ждёт.
##
## Рост: червь растёт рейсами (PET_LEVEL_TRIPS) и носит больше. Мастерство: навык
## «Мастер червей» разрешает второго, третьего и до пяти червей. Глубина: Каменный зуб и
## Кристальный бур открывают железо, кристаллы и серу. Чешуйку червь приносит каждый
## PET_SCALE_EVERY-й рейс. Ночью к незащищённому ящику приходит дикий червь (WormRaids).

## Лакомства: плоды всех краёв — и шишка: в Снегу и Горах растут только ёлочки, без неё
## червя там было бы нечем кормить.
const TREATS: Array = [IDs.I.APPLE, IDs.I.CHERRY, IDs.I.COCONUT, IDs.I.MUSHROOM, IDs.I.SEED_SPRUCE]
## Те же лакомства словами — в подсказки («возьми в лапу …»); переводит тот, кто вставляет.
# TRANSLATORS: лакомства червя после «возьми в лапу»: «Возьми в лапу яблоко, вишню, кокос, гриб или шишку — и E»
const TREATS_TEXT: String = "яблоко, вишню, кокос, гриб или шишку"   # i18n: таблица
## Слои рейса: 0 — верхний, 1 — средние пещеры (Каменный зуб), 2 — глубина (Кристальный бур).
const GEAR_ITEMS: Array = [IDs.I.NONE, IDs.I.WORM_TOOTH, IDs.I.WORM_DRILL]
## Что червь носит: [предмет, слой, штук на первом, втором и третьем уровне червя]. Порядок —
## порядок выбора образца в ящике червя (ПКМ). Только дописывать в конец: номер ходит по сети.
const CARGO: Array = [
	[IDs.I.COAL, 0, 4, 5, 6],
	[IDs.I.COPPER_ORE, 0, 3, 4, 5],
	[IDs.I.STONE, 0, 6, 8, 9],
	[IDs.I.CLAY, 0, 10, 13, 15],
	[IDs.I.SAND, 0, 8, 11, 12],
	[IDs.I.IRON_ORE, 1, 3, 4, 5],
	[IDs.I.CRYSTAL, 2, 2, 2, 3],
	# Сера (docs/rubber.md) лежит глубже всех: её достаёт тот же бур, что и кристаллы. Она
	# дороже кристалла (шахта длиннее): больше трёх за рейс — и червь копает за героя больше
	# половины дня (ревизия экономики, «Червь: польза за смену»).
	[IDs.I.SULFUR, 2, 2, 2, 3],
]
## Имена: номер имени ходит по сети и лежит в сохранении — только дописывать в конец. Имя
## переводит показ (worm_name). Какое достанется новому червю — free_name.
# i18n: таблица
# TRANSLATORS: клички ручных червей: по смыслу, где выходит милое имя, иначе как есть
const NAMES: Array = ["Буся", "Шнурок", "Бублик", "Пончик", "Макарон", "Шуршик", "Копуша", "Крендель",
		"Усик", "Ириска", "Лапша", "Жужа", "Тянучка", "Кексик", "Пружинка", "Мармелад"]
## Украшения норы по порядку (по чешуйке за каждое); переводит показ.
# i18n: таблица
# TRANSLATORS: украшения норы червя: «Нора украшена: фонарик (2 из 4)»
const DECOR: Array = ["цветы у входа", "фонарик", "флажок", "табличка с сердечком"]
## Первое слово о приручении — когда рядом впервые появился червь. Две короткие строки, а не
## одна длинная: прежняя (с любимым лакомством — под двести знаков) не влезала в оповещение
## и обрывалась на «…» ровно там, где сказано, что делать (плейтест, декабрь 2026).
## Целой строкой, а не склейкой с TREATS_TEXT: переводчику — одна фраза.
const TIP_TAME: String = "Червя можно приручить! Возьми в лапу яблоко, вишню, кокос, гриб или шишку и трижды угости его: E."   # i18n: таблица
const TIP_RECIPES: String = "Новые рецепты: нора, кормушка и ящик червя. Другу нужна нора — без неё он не останется."   # i18n: таблица


# ------------------------------------------------------------------ ЛАКОМСТВА

## Плод, которым кормят из кормушки и приручают.
static func is_treat(id: int) -> bool:
	return TREATS.has(id)


## Что берёт кормушка: плоды и пирог (после пирога червь носит больше и сторожит ящик).
static func is_feed(id: int) -> bool:
	return TREATS.has(id) or id == IDs.I.PIE


## Любимое лакомство червя края (BiomeStyle.WORMS, «treat»): даёт сразу два сердечка.
static func favorite(style: Dictionary) -> int:
	return int(style.get("treat", IDs.I.NONE))


## Чем можно угостить дикого червя: всё, что берёт кормушка, и любимое лакомство червя
## этого края (огненному — уголёк). style пустой — червь этого мира.
static func is_bait(id: int, style: Dictionary = {}) -> bool:
	if id == IDs.I.NONE:
		return false
	var st: Dictionary = style if not style.is_empty() else BiomeStyle.worm(World.biome)
	return is_feed(id) or id == favorite(st)


# ------------------------------------------------------------------ ЧЕРВЬ

static func worm_name(i: int) -> String:
	return Tr.s(String(NAMES[posmod(i, NAMES.size())]))


## Кличка словом для Tr.pack: её переведёт тот, кому строку покажут.
static func worm_word(i: int) -> String:
	return Tr.word(String(NAMES[posmod(i, NAMES.size())]))


## Номер имени новому червю: по seed, но не тот, что уже носит червь этого хозяина. Последними
## достаются имена чужих червей этого мира и те, что в игре есть у кого-то ещё (name_known).
## Приручённые раньше остаются при своих.
static func free_name(hero, seed: int) -> int:
	var own: Array = []
	var others: Array = []
	for b in burrows():
		if b.has_worm:
			(own if b.mine(hero) else others).append(b.name_i)
	var n: int = NAMES.size()
	for with_known in [false, true]:
		for k in n:
			var i: int = posmod(seed + k, n)
			if not own.has(i) and (with_known or not (others.has(i) or name_known(i))):
				return i
	return posmod(seed, n)


## Так зовут не только червя: Ириска — соперница и таскает рыбку из копилки, Пончик и Кексик
## приходят на работу, а Пончик ещё и хранит Мурград (ADR-039, правило 10).
static func name_known(i: int) -> bool:
	var name: String = String(NAMES[posmod(i, NAMES.size())])
	return Workers.NAMES.has(name) or Phantom.SPY_NAMES.has(name)


## Уровень червя по числу рейсов: 1, 2 (PET_LEVEL_TRIPS[0]) или 3 (PET_LEVEL_TRIPS[1]).
static func level_of(trips: int) -> int:
	var lv: int = 1
	for need in Balance.PET_LEVEL_TRIPS:
		if trips >= int(need):
			lv += 1
	return lv


## Сколько рейсов до следующего уровня (0 — червь взрослый).
static func trips_to_grow(trips: int) -> int:
	for need in Balance.PET_LEVEL_TRIPS:
		if trips < int(need):
			return int(need) - trips
	return 0


static func _cargo_row(id: int) -> Array:
	for c in CARGO:
		if int(c[0]) == id:
			return c
	return []


## Сколько предмета id приносит за рейс червь уровня lv (0 — не носит).
static func cargo_count(id: int, lv: int = 1) -> int:
	var row: Array = _cargo_row(id)
	return int(row[1 + clampi(lv, 1, 3)]) if not row.is_empty() else 0


## Слой, из которого червь носит предмет id (-1 — не носит).
static func layer_of(id: int) -> int:
	var row: Array = _cargo_row(id)
	return int(row[1]) if not row.is_empty() else -1


## Рейс в слой layer, с.
static func trip_time(layer: int) -> float:
	return float(Balance.PET_TRIPS[clampi(layer, 0, Balance.PET_TRIPS.size() - 1)])


## Снаряжение слоя layer: предмет (NONE — не нужно) и имя.
static func gear_item(layer: int) -> int:
	return int(GEAR_ITEMS[clampi(layer, 0, GEAR_ITEMS.size() - 1)])


static func gear_name(layer: int) -> String:
	return Tr.s(DB.item_name(gear_item(layer))) if layer > 0 else ""


## Снаряжение слоя словом для Tr.pack (lower — со строчной буквы посреди фразы).
static func gear_word(layer: int, lower: bool = false) -> String:
	return Tr.word(DB.item_name(gear_item(layer)), lower) if layer > 0 else ""


## Слой, который открывает предмет снаряжения (0 — это не снаряжение).
static func gear_layer(id: int) -> int:
	var k: int = GEAR_ITEMS.find(id)
	return k if k > 0 else 0


# ------------------------------------------------------------------ ХОЗЯИН

## Ключ хозяина: uid профиля героя (одиночная игра — 0), как у сундука.
static func uid_of(hero) -> int:
	if hero == null or not is_instance_valid(hero) or hero.get("net_uid") == null:
		return 0
	return int(hero.get("net_uid"))


## Герой этого компьютера (одиночная игра или сам хост), не прокси клиента.
static func is_local(hero) -> bool:
	return hero != null and is_instance_valid(hero) and hero == Game.local_player


## Сколько червей может держать герой: навык «Мастер червей» (1, 2, 3 или 5).
static func limit(hero) -> int:
	var skills = hero.get("skills") if hero != null and is_instance_valid(hero) else null
	var lv: int = Skills.level(skills, Skills.WORMS) if skills is Dictionary else 0
	return int(Balance.PET_LIMITS[clampi(lv, 0, Balance.PET_LIMITS.size() - 1)])


## Все норы мира.
static func burrows() -> Array:
	var out: Array = []
	for m in World.machines.values():
		if m is WormBurrow and is_instance_valid(m) and not m.is_queued_for_deletion():
			out.append(m)
	return out


## Норы с червями героя.
static func homes_of(hero) -> Array:
	var out: Array = []
	if hero == null or not is_instance_valid(hero):
		return out
	for b in burrows():
		if b.has_worm and b.mine(hero):
			out.append(b)
	return out


## Нора, где живёт червь героя (null — червя нет); из нескольких — ближайшая к at.
static func home_of(hero, at: Vector2 = Vector2.INF) -> WormBurrow:
	var best: WormBurrow = null
	var best_d: float = INF
	for b in homes_of(hero):
		var d: float = (b as Node2D).global_position.distance_to(at) if at.is_finite() else 0.0
		if best == null or d < best_d:
			best = b
			best_d = d
	return best


## Сколько ручных червей у героя в этом мире.
static func owned(hero) -> int:
	return homes_of(hero).size()


## Рейсов всех червей героя в этом мире — мерка для навыка «Мастер червей».
static func trips_of(hero) -> int:
	var n: int = 0
	for b in homes_of(hero):
		n += int(b.trips)
	return n


## Свободная нора героя: своя или ничья (поставлена не игроком).
static func free_burrow(hero) -> WormBurrow:
	var spare: WormBurrow = null
	for b in burrows():
		if b.has_worm:
			continue
		if b.owner_uid < 0:
			if spare == null:
				spare = b
		elif b.is_owner(hero):
			return b
	return spare


## В мире уже предел ручных червей (сервер на 40 игроков).
static func world_full() -> bool:
	var n: int = 0
	for b in burrows():
		if b.has_worm:
			n += 1
	return n >= Balance.PET_WORLD_MAX


## Герой впервые встретил червя: слово о приручении и рецепты построек (один раз).
static func introduce(hero) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var inv = hero.get("inv")
	if inv == null or not inv.has_method("mark_seen") or not bool(inv.call("mark_seen", IDs.I.WORM_BURROW)):
		return
	if hero.has_method("tell"):
		var st: Dictionary = BiomeStyle.worm(World.biome)
		var fav: int = favorite(st)
		var tame: String = TIP_TAME
		if fav != IDs.I.NONE:
			tame = Tr.join([Tr.word(TIP_TAME), Tr.pack(" Любимое — %s: два сердечка сразу.", [Tr.word(DB.item_name(fav), true)])], "")
		hero.tell(tame, Color(1.0, 0.85, 0.9))
		hero.tell(TIP_RECIPES, Color(0.75, 1.0, 0.7))


# ------------------------------------------------------------------ НАБЕГ

## Что бережёт ящик червя от дикого червя: "light" — свет у ящика, "wall" — его не
## обойти: со всех четырёх сторон порода, которую червь этого края не грызёт (Каменному
## в Горах камень не преграда — нужна сталь), "guard" — червь из норы рядом сыт пирогом.
## "" — ящик беззащитен.
static func box_guard(box: RequestBox) -> String:
	var st: Dictionary = BiomeStyle.worm(World.biome)
	if GiantWorm.scary_light(box.cell, st) > Balance.WORM_LIGHT_FEAR:
		return "light"
	var walled: bool = true
	for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var c: Vector2i = box.cell + o
		if World.machines.has(c):
			continue   # постройку червь не грызёт и не обходит
		if not World.is_solid_cell(c) or GiantWorm.passable_for(c, st):
			walled = false
			break
	if walled:
		return "wall"
	for b in burrows():
		if b.has_worm and b.boost > 0 and b.linked_box() == box:
			return "guard"
	return ""


## Что сказать хозяину, когда дикий червь ушёл ни с чем: guard — что его остановило.
static func raid_saved_text(guard: String, who: String) -> String:
	match guard:
		"light":
			return Tr.pack("%s подкрался к ящику червя, но испугался света и уполз. Фонарь бережёт груз!", [who])
		"wall":
			return Tr.pack("%s не смог прогрызть стену вокруг ящика червя и уполз.", [who])
		"guard":
			return Tr.pack("%s подкрался к ящику червя, но твой червь его прогнал!", [who])
	return Tr.pack("%s уполз от ящика червя.", [who])


## Сказать хозяину червя, который носит в этот ящик (если он в игре).
static func tell_box_owner(box: RequestBox, text: String, color: Color) -> void:
	var b: WormBurrow = burrow_of(box)
	var h: Node2D = b.owner_hero() if b != null else null
	if h != null and h.has_method("tell"):
		h.tell(text, color)


## Дикий червь дожевал: половина каждой стопки съедена (нечётная — в его пользу), ящик
## опрокинут — он сам и остаток лежат на земле и не пропадают со временем. Возвращает,
## сколько штук съедено.
static func raid_eat(box: RequestBox) -> int:
	var eaten: int = 0
	var at: Vector2 = box.global_position + Vector2(0.0, -4.0)
	var k: int = 0
	for s in box.slots:
		if s.is_empty():
			continue
		var bite: int = ceili(float(s.count) * 0.5)
		eaten += bite
		var left: int = s.count - bite
		if left > 0:
			ItemEntity.drop(s.id, left, at + Vector2(float(k % 5 - 2) * 4.0, 0.0)).keep()
			k += 1
		s.take(s.count)
	var item: int = box.dismantle()
	if item != IDs.I.NONE:
		ItemEntity.drop(item, 1, at).keep()
	return eaten


## Что несут в ящик box черви в рейсе, кроме червя норы me: {предмет: сколько штук в пути}.
## Нора носит в ящик не дальше PET_LINK_CELLS клеток — соседей ищем в клетках вокруг ящика, а
## не среди всех построек мира: спрашивают раз в секунду у каждой норы, что ждёт рейса.
static func inbound(box: RequestBox, me: WormBurrow) -> Dictionary:
	var out: Dictionary = {}
	if box == null:
		return out
	var r: int = Balance.PET_LINK_CELLS
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var home: WormBurrow = World.machines.get(box.cell + Vector2i(dx, dy)) as WormBurrow
			if home == null or home == me or not is_instance_valid(home) or home.is_queued_for_deletion():
				continue
			if not home.has_worm or home.state != WormBurrow.St.AWAY or home.cargo_id == IDs.I.NONE \
					or home.linked_box() != box:
				continue
			out[home.cargo_id] = int(out.get(home.cargo_id, 0)) + home.coming()
	return out


## Нора с червём, которая носит в этот ящик (null — в него никто не носит).
static func burrow_of(box: RequestBox) -> WormBurrow:
	for b in burrows():
		if b.has_worm and b.linked_box() == box:
			return b
	return null
