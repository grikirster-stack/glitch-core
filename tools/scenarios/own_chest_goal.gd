extends ScenarioBase
## Нужное уже лежит в своём сундуке — карточка ведёт к нему, а не добывать заново. Запись прогона
## ребёнка 25.12.2026: в рюкзаке 4 бревна из 6, ещё 4 — в сундуке под лапами, а карточка «Собери
## брёвна для склада» провисела десять минут и вела к дереву за 55 клеток.
##  * склад: брёвна, медь, сама доска; не хватает и с сундуком — дерево, как раньше;
##  * чужой, ничей и далёкий сундук, сундук у доски склада — туда не зовут;
##  * хозяйство: сундук для работника и сырьё на него; ведро и удочка для пруда;
##  * поручение жителя: «Возьми из сундука», а когда взял — «Отнеси жителям»;
##  * сырьё для поделки: счёт и стрелка к сундуку.

const TAKE := "Возьми из сундука · "

var _v: Voyage
var _box: Chest


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_v = Game.voyage
	var here: Vector2i = World.world_to_cell(player.global_position)
	var cell: Vector2i = Vector2i(here.x + 6, World.surface[here.x + 6] - 1)
	clear_cells(cell - Vector2i(1, 2), cell)
	var placed: bool = MachineBase.place_machine("Chest", cell)
	_box = World.machines.get(cell) as Chest
	ok("сундук стоит рядом с котиком", placed and _box != null and _v.board_cell.x < 0, str(cell))
	if _box == null:
		finish()
		return
	_box.owner_uid = WormPets.uid_of(player)
	var bag: Array = player.inv.slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])
	_empty_bag()

	_store()
	_others(here)
	_farm()
	_errand()
	_craft()

	_fill(IDs.I.NONE, 0)
	_box.dismantle()
	_box.queue_free()
	for i in bag.size():
		player.inv.slots[i].id = bag[i][0]
		player.inv.slots[i].count = bag[i][1]
	player.invuln = 0.0
	await wait(0.2)
	finish()


func _empty_bag() -> void:
	for s: ItemStack in player.inv.slots:
		s.id = IDs.I.NONE
		s.count = 0


## Доска склада: 4 бревна в рюкзаке, ещё 4 в сундуке.
func _store() -> void:
	var need: Dictionary = DB.find_recipe_for(IDs.I.STORAGE)["in"]
	var logs: int = int(need[IDs.I.LOG])
	var copper: int = int(need[IDs.I.COPPER_INGOT])
	player.inv.add(IDs.I.LOG, logs - 2)
	var card: Dictionary = _store_card()
	ok("сундук пуст — рубить дерево", String(card["text"]) == "Собери брёвна для склада", str(card))
	_fill(IDs.I.LOG, 1)
	card = _store_card()
	ok("в сундуке одно бревно из двух — всё равно рубить", String(card["text"]) == "Собери брёвна для склада", str(card))
	_fill(IDs.I.LOG, 4)
	card = _store_card()
	ok("брёвна в сундуке — «Возьми из сундука», счёт рюкзака и стрелка к сундуку", _to_box(card, IDs.I.LOG)
			and int(card["have"]) == logs - 2 and int(card["need"]) == logs and String(card["detail"]).contains("4"), str(card))
	player.inv.add(IDs.I.LOG, 2)
	_fill(IDs.I.COPPER_ORE, 40)
	card = _store_card()
	ok("медная руда в сундуке — взять её, а не копать", _to_box(card, IDs.I.COPPER_ORE), str(card))
	_fill(IDs.I.COPPER_INGOT, copper)
	card = _store_card()
	ok("слитки в сундуке — взять их", _to_box(card, IDs.I.COPPER_INGOT), str(card))
	_fill(IDs.I.STORAGE, 1)
	_empty_bag()
	card = _store_card()
	ok("готовая доска склада в сундуке — взять её", _to_box(card, IDs.I.STORAGE), str(card))
	player.inv.add(IDs.I.STORAGE, 1)
	card = _store_card()
	ok("доска в рюкзаке — поставить", String(card["text"]) == "Поставь доску склада", str(card))
	_empty_bag()


func _others(here: Vector2i) -> void:
	_fill(IDs.I.LOG, 40)
	var role: Net.Role = Net.role
	var mine: int = _box.owner_uid
	_box.owner_uid = -1
	ok("ничей сундук — не зовёт", _v.own_chest(IDs.I.LOG, 2) == null)
	_box.owner_uid = mine + 777
	ok("чужой — тоже", _v.own_chest(IDs.I.LOG, 2) == null)
	_box.owner_uid = mine
	# Клиент помнит вещи с прошлого раза, а хост говорит: сундук уже пуст.
	Net.role = Net.Role.CLIENT
	_box.net_fill = Chest.FILL_EMPTY
	ok("игра по сети: сундук уже опустел — не зовёт", _v.own_chest(IDs.I.LOG, 2) == null)
	_box.net_fill = Chest.FILL_SOME
	ok("в нём что-то есть — зовёт", _v.own_chest(IDs.I.LOG, 2) == _box)
	_box.net_fill = 0
	Net.role = role
	_v.board_cell = _box.cell + Vector2i(2, 0)
	ok("сундук у доски склада — там груз, не зовёт", _v.own_chest(IDs.I.LOG, 2) == null)
	_v.board_cell = Vector2i(-1, -1)
	var at: Vector2 = player.global_position
	var side: int = 1 if here.x < World.W / 2 else -1
	player.global_position = World.cell_to_world(Vector2i(_box.cell.x + side * (Voyage.CARGO_CHEST_FAR + 5), here.y))
	ok("до сундука дальше %d клеток — не зовёт" % Voyage.CARGO_CHEST_FAR, _v.own_chest(IDs.I.LOG, 2) == null)
	player.global_position = at
	ok("вернулся — снова зовёт", _v.own_chest(IDs.I.LOG, 2) == _box)


func _farm() -> void:
	_fill(IDs.I.FISH_PAIL, 1)
	var step: Dictionary = FarmGoal._make(player, IDs.I.FISH_PAIL)
	ok("хозяйство: готовая копилка в сундуке — взять", _to_box(step, IDs.I.FISH_PAIL) and int(step["done"]) > 0, str(step))
	_fill(IDs.I.COPPER_INGOT, 20)
	step = FarmGoal._make(player, IDs.I.CHEST)
	ok("хозяйство: слитки на сундук — взять", _to_box(step, IDs.I.COPPER_INGOT) and int(step["need"]) > 0, str(step))
	_fill(IDs.I.BUCKET, 1)
	step = FarmGoal._pond_make(player, IDs.I.BUCKET, {"title": "Пруд ждёт мальков"}, 0)
	ok("пруд: ведро в сундуке — взять", _to_box(step, IDs.I.BUCKET) and String(step["title"]) == "Пруд ждёт мальков", str(step))


func _errand() -> void:
	_fill(IDs.I.FLOWER, 5)
	var ask: Dictionary = {"who": 0, "item": IDs.I.FLOWER, "left": 5, "have": 0, "ready": false}
	var card: Dictionary = _v._errand_card(ask, "Маршрут", "Поручения 0/5")
	ok("поручение: цветы в сундуке — взять, имя жителя на месте", _to_box(card, IDs.I.FLOWER) and int(card["need"]) == 5
			and String(card["detail"]).contains(Village.shown_name(0)) and String(card["title"]) == "Маршрут", str(card))
	_fill(IDs.I.FLOWER, 0)
	card = _v._errand_card(ask, "Маршрут", "Поручения 0/5")
	ok("поручение: сундук пуст — «Собери припасы»", String(card["text"]).begins_with("Собери припасы"), str(card))


## Сырьё поделки — из сундука; чего нет, то копать.
func _craft() -> void:
	var recipe: Dictionary = ItemNotes.recipe_of(IDs.I.CHEST)
	var raw: int = int((recipe["in"] as Dictionary).keys()[0])
	_fill(raw, 20)
	var step: Dictionary = _v._make_step(IDs.I.CHEST, 1)
	var card: Dictionary = _v._with_make({"text": "Собери груз", "icon": IDs.I.CHEST}, IDs.I.CHEST, 1, null, [])
	ok("поделка: сырьё в сундуке — счёт и стрелка к нему", step.get("box") == _box
			and (card["at"] as Vector2).distance_to(World.cell_to_world(_box.cell)) < 1.0
			and String(card["detail"]).contains("Лежит в твоём сундуке: 20"), str(card))
	_fill(raw, 0)
	step = _v._make_step(IDs.I.CHEST, 1)
	ok("поделка: сундук пуст — сырьё добывать", not step.has("box") and step.has("raw"), str(step))


func _store_card() -> Dictionary:
	return _v._store_item_card(IDs.I.STORAGE, Vector2.ZERO, "Котолёт")


func _to_box(card: Dictionary, item: int) -> bool:
	return String(card.get("text", "")) == TAKE + DB.item_name(item) and int(card.get("icon", 0)) == item \
			and (card.get("at", Vector2.INF) as Vector2).distance_to(World.cell_to_world(_box.cell)) < 1.0


## В сундуке — только count штук item.
func _fill(item: int, count: int) -> void:
	for s in _box.slots:
		s.id = IDs.I.NONE
		s.count = 0
	if count > 0:
		_box.slots[0].id = item
		_box.slots[0].count = count
