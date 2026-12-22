class_name FarmGoal
extends RefCounted
## Шаг начатого хозяйства для карточки «Сейчас» (docs/workers.md): место работы стоит, а сундука
## рядом или копилки у хозяина нет — карточка ведёт к ним по шагам: руда → слиток → сделать →
## поставить. Спрашивает Voyage.card, пока доски склада ещё нет: начатое хозяйство раньше склада, до
## которого дело не дошло, но не раньше начатого склада, груза и полёта.
##
## Игра ребёнка 21.12.2026: корзина с работником Шорохом до конца вечера стояла без сундука. Медной
## руды в рюкзаке было 17 — на сундук хватает шести, — а карточка сказала об этом один раз на
## двадцать секунд и весь час звала собирать брёвна для доски склада.
##
## Один шаг карточка держит не дольше KEEP_SEC: не заинтересовал — она возвращается к складу. Дело
## сдвинулось (прибавилось руды, сделан слиток) — счёт времени заново.

## Сколько секунд игры карточка ведёт к одному шагу, если он стоит на месте.
const KEEP_SEC: float = 300.0
## Готовая вещь лежит на земле не дальше стольких клеток от героя — карточка зовёт её забрать.
const GROUND_CELLS: int = 24

## Места, которые складывают в сундук рядом: заголовок карточки и «поставь».
const CHEST_TITLES: Dictionary = {"Basket": "Корзина ждёт сундук", "Lumber": "Пенёк ждёт сундук", "Bench": "Верстак ждёт сундук"}   # i18n: таблица
const CHEST_PUT: Dictionary = {"Basket": "Поставь сундук у корзины", "Lumber": "Поставь сундук у пенька", "Bench": "Поставь сундук у верстака"}   # i18n: таблица
## Слитки, из которых делают сундук и копилку: [руда, «добудь», «сделай»].
const INGOTS: Dictionary = {
	IDs.I.COPPER_INGOT: [IDs.I.COPPER_ORE, "Добудь медную руду", "Сделай медный слиток"],   # i18n: таблица
	IDs.I.IRON_INGOT: [IDs.I.IRON_ORE, "Добудь железную руду", "Сделай железный слиток"],   # i18n: таблица
}

## Что карточка уже показывала: "клетка|вещь" → [с какого времени игры шаг стоит, сколько сделано].
static var _shown: Dictionary = {}


## Мир сменился (загрузка, новый забег): счёт времени заново.
static func reset() -> void:
	_shown.clear()


## Карточка героя p — как у Voyage.card, и ещё "item": ради чего шаг (сундук или копилка). {} —
## хозяйству хватает всего, или карточка уже показывала этот шаг KEEP_SEC секунд.
static func card(p) -> Dictionary:
	if p == null or not is_instance_valid(p) or p.get("inv") == null or Game.creative:
		return {}
	var needs: Array = _needs(p)
	# Сундук поставлен (или место снято): понадобится снова — это новый шаг, со своим временем.
	var keys: Array = needs.map(_key)
	for key in _shown.keys():
		if not keys.has(key):
			_shown.erase(key)
	# Просьба, которая уже простояла своё время, не возвращается ради другой вещи: и на сундук, и на
	# копилку нужна одна и та же медная руда.
	var stale: Array = []
	for need in needs:
		var c: Dictionary = _step(p, need)
		if c.is_empty() or stale.has(c["text"]):
			continue
		if _fresh(need, int(c["done"])):
			return c
		stale.append(c["text"])
	return {}


## Чего не хватает хозяйству героя: [{"item", "kind", "cell"}] — сначала места с работником (он
## стоит без дела), потом копилка (платить нечем), потом места, которые работника ещё ждут.
static func _needs(p) -> Array:
	var busy: Array = []
	var free: Array = []
	var hired: Workplace = null
	for m in Workers.places():
		var w: Workplace = m
		if not w.mine(p):
			continue
		if hired == null and w.worker > 0:
			hired = w
		# Сундук с замочком рядом — другое дело: его надо открыть, а не ставить второй.
		if CHEST_PUT.has(w.kind) and w.linked_chest() == null and not Workplace.stash_near(w.cell):
			(busy if w.worker > 0 else free).append({"item": IDs.I.CHEST, "kind": w.kind, "cell": w.cell})
	if hired != null and not Workers.pails().any(func(pail) -> bool: return pail.mine(p)):
		busy.append({"item": IDs.I.FISH_PAIL, "kind": hired.kind, "cell": hired.cell})
	return busy + free


## Следующее действие ради вещи need["item"] по рюкзаку героя. "done" — сколько уже сделано: растёт —
## дело идёт.
static func _step(p, need: Dictionary) -> Dictionary:
	var item: int = need["item"]
	var chest: bool = item == IDs.I.CHEST
	var at: Vector2 = World.cell_to_world(need["cell"])
	var title: String = CHEST_TITLES[need["kind"]] if chest else "Работники ждут копилку"   # i18n: таблица
	var out: Dictionary = {"item": item, "icon": item, "title": title}
	if p.inv.count_of(item) > 0:
		return out.merged({"text": CHEST_PUT[need["kind"]] if chest else "Поставь копилку у работника", "at": at, "done": 1000,   # i18n: таблица
				"detail": Tr.s("Сундук — не дальше %d клеток от места работы") % Balance.WORK_CHEST_CELLS if chest
				else Tr.s("Поставь копилку рядом с местом работы и положи рыбки")})
	# Рюкзак полон — сделанное падает под ноги: забрать его, а не плавить на второй сундук.
	var lost: ItemEntity = ItemEntity.near(p, item, GROUND_CELLS)
	if lost != null:
		return out.merged({"text": "Освободи место в рюкзаке" if p.inv.is_full() else "Подбери вещь с земли",   # i18n: таблица
				"at": lost.global_position, "done": 900, "detail": Tr.s("Готовое лежит на земле — забери его")})
	var inputs: Dictionary = DB.find_recipe_for(item).get("in", {})
	var done: int = 0
	var step: Dictionary = {}
	for id in inputs:
		var want: int = int(inputs[id])
		var have: int = p.inv.count_of(int(id))
		if not INGOTS.has(id):
			return {}   # рецепт сменился: шаги к новому сырью ещё не описаны
		var ore_id: int = INGOTS[id][0]
		var per: int = maxi(1, int((DB.find_recipe_for(int(id)).get("in", {}) as Dictionary).get(ore_id, 2)))
		var ore: int = p.inv.count_of(ore_id)
		var ore_need: int = maxi(0, want - have) * per
		# Слиток дороже своей руды на единицу: переплавил — тоже шаг вперёд.
		done += mini(have, want) * (per + 1) + mini(ore, ore_need)
		if have >= want or not step.is_empty():
			continue
		if ore < per:
			step = {"text": INGOTS[id][1], "have": ore, "need": ore_need, "icon": ore_id,
					"detail": Tr.s("Из руды — слитки, из слитков — сундук") if chest else Tr.s("Из руды — слитки, из слитков — копилка")}
		else:
			step = {"text": INGOTS[id][2], "have": have, "need": want, "icon": int(id),
					"detail": Tr.s("Открой рецепт на карточке")}
	if step.is_empty():
		if not DB.recipe_unlocked(DB.find_recipe_for(item), p):
			return {}
		step = {"text": "Сделай сундук" if chest else "Сделай копилку", "detail": Tr.s("Открой рецепт на карточке")}   # i18n: таблица
	step["done"] = done
	return out.merged(step, true)


static func _key(need: Dictionary) -> String:
	return "%s|%d" % [need["cell"], need["item"]]


## Держать ли шаг на карточке: он стоит на месте меньше KEEP_SEC секунд игры.
static func _fresh(need: Dictionary, done: int) -> bool:
	var key: String = _key(need)
	var was: Array = _shown.get(key, [])
	if was.is_empty() or done > int(was[1]) or Game.game_time < float(was[0]):
		_shown[key] = [Game.game_time, done]
		return true
	was[1] = done   # слитки ушли на другое: новая руда после этого — снова шаг вперёд
	return Game.game_time - float(was[0]) < KEEP_SEC
