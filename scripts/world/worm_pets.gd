class_name WormPets
extends RefCounted
## Ручной червь (docs/worms.md, этап 1): правила, общие для дикого червя, норы, кормушки
## и ящика запроса. Состояние живёт в постройках (нора хранит червя) — отдельного списка
## червей у мира нет: сохранение и сеть идут общим путём машин.
##
## Петля: дикого червя три раза угостить из лапы → он заселяется в свободную нору героя →
## в ящике запроса выбран образец → червь съедает лакомство из кормушки, уходит в рейс и
## приносит груз в ящик. Нет еды — спит в норе; ящик полон — ждёт.

## Лакомства: плоды всех краёв — и шишка: в Снегу и Горах растут только ёлочки, без неё
## червя там было бы нечем кормить. Пирог — на этап 4 (лакомства по краям).
const TREATS: Array = [IDs.I.APPLE, IDs.I.CHERRY, IDs.I.COCONUT, IDs.I.MUSHROOM, IDs.I.SEED_SPRUCE]
## Те же лакомства словами — в подсказки («возьми в лапу …»).
const TREATS_TEXT: String = "яблоко, вишню, кокос, гриб или шишку"
## Что червь носит из верхнего слоя и сколько за рейс: [предмет, штук]. Порядок — порядок
## выбора образца в ящике запроса (ПКМ). Только дописывать в конец: номер ходит по сети.
const CARGO: Array = [[IDs.I.COAL, 4], [IDs.I.COPPER_ORE, 3], [IDs.I.STONE, 6], [IDs.I.CLAY, 10], [IDs.I.SAND, 8]]
## Имена: номер имени ходит по сети и лежит в сохранении — только дописывать в конец.
const NAMES: Array = ["Буся", "Шнурок", "Бублик", "Пончик", "Макарон", "Шуршик", "Копуша", "Крендель",
		"Усик", "Ириска", "Лапша", "Жужа", "Тянучка", "Кексик", "Пружинка", "Мармелад"]
## Первое слово о приручении — когда рядом впервые появился червь.
const TIP_TAME: String = "Червя можно приручить! Возьми в лапу " + TREATS_TEXT + ", подойди и нажми E. Три угощения — и он твой друг."
const TIP_RECIPES: String = "Новые рецепты: нора, кормушка и ящик запроса — для ручного червя."


static func is_treat(id: int) -> bool:
	return TREATS.has(id)


static func worm_name(i: int) -> String:
	return String(NAMES[posmod(i, NAMES.size())])


## Сколько предмета id червь приносит за рейс (0 — не носит).
static func cargo_count(id: int) -> int:
	for c in CARGO:
		if int(c[0]) == id:
			return int(c[1])
	return 0


## Ключ хозяина: uid профиля героя (одиночная игра — 0), как у сундука.
static func uid_of(hero) -> int:
	if hero == null or not is_instance_valid(hero) or hero.get("net_uid") == null:
		return 0
	return int(hero.get("net_uid"))


## Все норы мира.
static func burrows() -> Array:
	var out: Array = []
	for m in World.machines.values():
		if m is WormBurrow and is_instance_valid(m) and not m.is_queued_for_deletion():
			out.append(m)
	return out


## Герой этого компьютера (одиночная игра или сам хост), не прокси клиента.
static func is_local(hero) -> bool:
	return hero != null and is_instance_valid(hero) and hero == Game.local_player


## Нора, где живёт червь героя (null — червя нет).
static func home_of(hero) -> WormBurrow:
	for b in burrows():
		if b.has_worm and b.is_owner(hero):
			return b
	return null


## Сколько ручных червей у героя в этом мире.
static func owned(hero) -> int:
	var n: int = 0
	for b in burrows():
		if b.has_worm and b.is_owner(hero):
			n += 1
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
		hero.tell(TIP_TAME, Color(1.0, 0.85, 0.9))
		hero.tell(TIP_RECIPES, Color(0.75, 1.0, 0.7))
