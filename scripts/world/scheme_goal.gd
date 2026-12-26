class_name SchemeGoal
extends RefCounted
## Схема автоматики на карточке «Сейчас» (docs/workers.md § 4, docs/logic.md «Схемы хозяйства»).
##
##  * offer — двору сейчас поможет схема из тетради (SchemeAdvice): карточка называет её и причину,
##    тап открывает её страницу. Приходит в очередь построек хозяйства (FarmGoal.SCHEME), когда груз или
##    склад стоит без дела; каждую схему предлагает один раз за игру в этом мире.
##  * build — призрак схемы уже стоит: игрок сам нажал «Построить по схеме». Карточка ведёт за деталями,
##    чего не хватает — со счётом сырья на всю схему, — и к клеткам призрака. Шаг стоит
##    FarmGoal.KEEP_SEC секунд — карточка возвращается к своему делу; дело сдвинулось — ведёт снова.
##
## Игра ребёнка 23.12.2026: три удочки, корзина, копилки — и ни одного огонька за вечер. Строка ленты
## о схеме мелькала раз за игру, а призрак сам не говорит, где взять датчик.

## Дальше стольких клеток от постройки карточка сначала зовёт к ней: призрак встаёт рядом с котиком.
const NEAR: int = 24
## Деталь и сырьё карточка вспоминает в сундуке не дальше стольких клеток от призрака.
const CHEST_NEAR: int = 40
## Вес поставленного блока и готовой детали в счёте «дело сдвинулось»: деталь всегда дороже своего сырья.
const PLACED: int = 10000
const PART: int = 500

## Какую схему предлагает карточка и какие уже предлагала (ключи SchemeBook.PAGES).
static var _plan: String = ""
static var _offered: Dictionary = {}
## Призрак, к которому ведёт карточка, и его [с какого времени игры шаг стоит, сколько сделано].
static var _ghost: int = 0
static var _wait: Array = []


## Мир сменился: всё заново.
static func reset() -> void:
	_plan = ""
	_offered.clear()
	_ghost = 0
	_wait.clear()


# ------------------------------------------------------------------ ПРЕДЛОЖИТЬ

## Есть ли двору героя p что предложить: первая схема советника, о которой карточка ещё не говорила.
static func pick(p) -> bool:
	_plan = ""
	for e in SchemeAdvice.picks(p):
		var title: String = String(e["title"])
		if not bool(e["loud"]) or (e["cell"] as Vector2i).x < 0 or _offered.has(title):
			continue
		_plan = title
		_offered[title] = true
		SchemeAdvice.told[title] = true   # карточка уже сказала — ленте повторять незачем
		return true
	return false


## Карточка о предложенной схеме. {} — двору она больше не нужна.
static func offer(p) -> Dictionary:
	if _plan == "" or (GhostPlan.active != null and is_instance_valid(GhostPlan.active)):
		return {}
	for e in SchemeAdvice.picks(p):
		if String(e["title"]) != _plan:
			continue
		var cell: Vector2i = e["cell"]
		var out: Dictionary = {"item": IDs.I.NONE, "icon": IDs.I.SENSOR, "title": "Автоматика двора", "done": 0,   # i18n: таблица
				"text": Tr.s("Схема «%s»") % GhostPlan.title_shown(_plan), "at": World.cell_to_world(cell)}
		var d: Vector2i = (cell - World.world_to_cell(p.global_position)).abs()
		if maxi(d.x, d.y) > NEAR:
			out["detail"] = "%s · %s" % [Tr.s("Иди к постройке: %s") % SchemeBook.join_name(cell), String(e["why"])]
			return out
		out["scheme"] = int(e["page"])
		out["detail"] = "%s · %s" % [Tr.s("Открой схему на карточке"), String(e["why"])]
		return out
	return {}


# ------------------------------------------------------------------ СОБРАТЬ

## Карточка о своём призраке. {} — его нет, он собран или стоит без дела слишком долго.
static func build(p) -> Dictionary:
	var g: GhostPlan = GhostPlan.active
	if g == null or not is_instance_valid(g) or g.pending() == 0 or Game.creative \
			or p == null or not is_instance_valid(p) or p.get("inv") == null:
		return {}
	if g.get_instance_id() != _ghost:
		_ghost = g.get_instance_id()
		_wait.clear()
	var lack: Dictionary = _lack(g, p.inv)
	var wants: Dictionary = _wants(p, lack)
	if FarmGoal._stands(_wait, _done(g, lack, wants["raws"])):
		return {}
	var out: Dictionary = {"item": IDs.I.NONE, "title": Tr.s("Схема «%s»") % GhostPlan.title_shown(g.title),
			"have": g.cells.size() - g.pending(), "need": g.cells.size(), "counter": Tr.s("Блоки")}
	var spot: Dictionary = _spot(g, p, lack.is_empty())
	if not spot.is_empty():
		var c: Vector2i = spot["c"]
		var item: int = int(spot["item"])
		if g._blocked(spot):
			return out.merged({"text": "Освободи место для схемы", "icon": item, "at": World.cell_to_world(c),   # i18n: таблица
					"detail": Tr.s("Убери то, что стоит в красной клетке")})
		return out.merged({"text": "Нажми на призрак", "icon": item, "at": World.cell_to_world(c),   # i18n: таблица
				"detail": Tr.s("Сюда встанет: %s") % Tr.s(DB.item_name(item))})
	return _part(g, p, lack, wants, out)


## Клетка призрака, куда пора ставить: деталь для неё в рюкзаке, а котик рядом или всё уже собрано (ready).
## Свободные раньше занятых, ближние раньше дальних.
static func _spot(g: GhostPlan, p, ready: bool) -> Dictionary:
	var here: Vector2i = World.world_to_cell(p.global_position)
	var best: Dictionary = {}
	var best_far: int = 1 << 30
	for e in g.cells:
		if bool(e["done"]) or p.inv.count_of(int(e["item"])) == 0:
			continue
		var d: Vector2i = ((e["c"] as Vector2i) - here).abs()
		var far: int = maxi(d.x, d.y)
		if far > NEAR and not ready:
			continue
		if g._blocked(e):
			far += 1000
		if far < best_far:
			best = e
			best_far = far
	return best


## Каких деталей не хватает: предмет → сколько.
static func _lack(g: GhostPlan, inv) -> Dictionary:
	var need: Dictionary = {}
	for e in g.cells:
		if not bool(e["done"]):
			need[int(e["item"])] = int(need.get(int(e["item"]), 0)) + 1
	var out: Dictionary = {}
	for id in need:
		var left: int = int(need[id]) - int(inv.count_of(id))
		if left > 0:
			out[id] = left
	return out


## Сколько сделано: блоки, детали в рюкзаке, а недостающее сырьё (raws) — со знаком минус.
static func _done(g: GhostPlan, lack: Dictionary, raws: Dictionary) -> int:
	var short: int = 0
	for id in lack:
		short += int(lack[id])
	var n: int = (g.cells.size() - g.pending()) * PLACED + maxi(0, g.pending() - short) * PART
	for raw in raws:
		n -= int(raws[raw]["need"]) - int(raws[raw]["have"])
	return n


## Чего не хватает на детали lack: "all" — всё, чего нет в рюкзаке, от деталей к сырью (предмет → для какой
## детали), "raws" — само сырьё: {id — деталь, raw, have, need} со счётом на все детали сразу, чтобы за
## медью спускаться один раз. Закрытый рецепт сырья не просит.
static func _wants(p, lack: Dictionary) -> Dictionary:
	var out: Dictionary = {"all": {}, "raws": {}}
	var bag: Dictionary = {}
	for id in lack:
		out["all"][int(id)] = int(id)
	for id in lack:
		_expand(p, int(id), int(lack[id]), int(id), 0, bag, out)
	return out


static func _expand(p, id: int, left: int, part: int, depth: int, bag: Dictionary, out: Dictionary) -> void:
	var recipe: Dictionary = {} if OreGoal.is_ore(id) or depth > Voyage.MAKE_DEPTH else ItemNotes.recipe_of(id)
	if recipe.is_empty():
		if out["raws"].has(id):
			out["raws"][id]["need"] = int(out["raws"][id]["need"]) + left
		else:
			var have: int = p.inv.count_of(id)
			out["raws"][id] = {"id": part, "raw": id, "have": have, "need": have + left}
		return
	# Рецепт слитка или стекла откроет само сырьё, а закрытая деталь ждёт другой находки (_part).
	if depth == 0 and not DB.recipe_unlocked(recipe, p):
		return
	var times: int = ceili(float(left) / float(maxi(1, int(recipe["amount"]))))
	for input in recipe["in"]:
		var item: int = int(input)
		var need: int = int(recipe["in"][input]) * times
		var free: int = int(bag.get(item, p.inv.count_of(item)))
		bag[item] = maxi(0, free - need)
		if need > free:
			out["all"].get_or_add(item, part)
			_expand(p, item, need - free, part, depth + 1, bag, out)


## Шаг к недостающей детали: она или её сырьё лежит в сундуке у двора — взять; сырья хватает — сделать;
## иначе — за сырьём, что ближе к траве.
static func _part(g: GhostPlan, p, lack: Dictionary, wants: Dictionary, out: Dictionary) -> Dictionary:
	var v: Voyage = Game.voyage
	var box: Dictionary = _in_chest(g, p, wants["all"])
	if not box.is_empty():
		var item: int = int(box["item"])
		return out.merged({"text": _named("Возьми из сундука", item), "icon": item, "item": int(wants["all"][item]),   # i18n: таблица
				"at": World.cell_to_world(box["cell"]), "detail": Tr.s("Пригодится для схемы")}, true)
	var shut: int = IDs.I.NONE
	for id in lack:
		var recipe: Dictionary = ItemNotes.recipe_of(int(id))
		if recipe.is_empty() or not DB.recipe_unlocked(recipe, p):
			shut = int(id)
			continue
		var step: Dictionary = v._make_step(int(id), int(lack[id]))
		if step.has("make"):
			return _make_card(v, int(id), int(lack[id]), step, out)
	var best: Dictionary = {}
	for raw in wants["raws"]:
		if best.is_empty() or v._raw_depth(raw) < v._raw_depth(int(best["raw"])):
			best = wants["raws"][raw]
	if not best.is_empty():
		return _or_order(lack, _make_card(v, int(best["id"]), int(lack[best["id"]]), best, out), g.title)
	if shut == IDs.I.NONE:
		return {}
	var where: Array = ItemNotes.where_lines(shut, p)
	return _or_order(lack, out.merged({"text": _named("Деталь схемы", shut), "icon": shut,   # i18n: таблица
			"detail": String(where[0]) if not where.is_empty() else ""}), g.title)


## За сырьём ещё идти, а рыбок на заказ хватает (SchemeKit) — карточка говорит и об этом, и тап открывает
## страницу схемы с кнопкой «Детали за …».
static func _or_order(lack: Dictionary, card: Dictionary, title: String) -> Dictionary:
	var fish: int = SchemeKit.cost(SchemeKit.parts_of(lack))
	var page: int = SchemeBook.page_titled(title) if fish > 0 and fish <= Game.wallet() else -1
	if page < 0 or card.is_empty():
		return card
	var say: String = Tr.s("или закажи за %s") % CityShop.price_text(fish)
	card["scheme"] = page
	card["detail"] = say if String(card.get("detail", "")) == "" else "%s · %s" % [card["detail"], say]
	return card


static func _make_card(v: Voyage, id: int, left: int, step: Dictionary, out: Dictionary) -> Dictionary:
	return v._with_make(out.merged({"text": _named("Деталь схемы", id), "icon": id, "item": id}, true),   # i18n: таблица
			id, left, null, [], false, step)


static func _named(key: String, id: int) -> String:
	return "%s · %s" % [Tr.s(key), Tr.s(DB.item_name(id))]


## Что из all лежит в своём или ничьём сундуке у призрака: {item, cell}; готовая деталь раньше сырья,
## ближний сундук раньше дальнего. Груз на складе не в счёт: его собирают в котолёт. Ничей сундук —
## только найденный: тайник руины, где котик ещё не был, карточка не выдаёт (сид 777).
static func _in_chest(g: GhostPlan, p, all: Dictionary) -> Dictionary:
	var at: Vector2i = g.cells[0]["c"]
	var order: Array = all.keys()
	var store: Array = Game.voyage.store_chests()
	var best: Dictionary = {}
	var best_cost: int = 1 << 30
	for c: Vector2i in World.machines:
		var d: Vector2i = (c - at).abs()
		var far: int = maxi(d.x, d.y)
		var box := World.machines[c] as Chest
		if far > CHEST_NEAR or box == null or not is_instance_valid(box) or not box.calls_to(p) \
				or (box.owner_uid < 0 and not World.is_explored(c)):
			continue
		for s in box.slots:
			var turn: int = order.find(s.id) if s != null and s.count > 0 else -1
			if turn < 0 or turn * 1000 + far >= best_cost:
				continue
			if store.has(box) and Game.voyage.cargo_need.has(s.id):
				continue
			best = {"item": s.id, "cell": c}
			best_cost = turn * 1000 + far
	return best
