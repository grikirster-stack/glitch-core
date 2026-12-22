extends ScenarioBase
## Ящик заказа говорит, почему он пуст, а сундук в лапе показывает, кто до него дотянется
## (ADR-007; игра ребёнка 21.12.2026: корзина в 14 клетках от ящика, окно обещало «работники рядом
## несут», ящик поставлен и снят четыре раза):
##  * корзина дальше шести клеток — ответ окна, подсказка ячейки, строка при открытии и доска
##    называют её и расстояние; ближе — прежнее «работники рядом несут и делают»;
##  * рядом и далеко никого — «ящику нужен работник»; работник есть, а в сундуках зоны пусто — «этого нет»;
##  * у далёкой корзины свой сундук в той же зоне копилки — носильщик принесёт, «далеко» не говорим;
##  * ящик и сундук в лапе: у призрака линии к местам рядом; рядом никого — рамка ближнего места,
##    которому он нужен; корзина в лапе — линия к сундуку и рамка деревьев; убрал из лапы — гаснет.

const FAR: int = 15
const FAR_TEXT: String = "корзина далеко (14 клеток, а надо до 6)"

var _row: int = 0
var _bx: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	Game.farm.clear()
	Game.workers_waiting.clear()
	await wait(0.3)
	await _far_basket()
	_plans()
	await _overlay()
	player.invuln = 0.0
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m == null:
		ok("постройка %s встала" % kind, false)
		return null
	if m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	m.set_process(false)
	return m


func _drop(cells: Array) -> void:
	for dx in cells:
		remove_machine(Vector2i(_bx + int(dx), _row))


func _board_text() -> String:
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) == "ЗАКАЗЫ":
			for r in s["rows"]:
				return String(r["text"])
	return ""


# ------------------------------------------------------------------ ПОЧЕМУ ПУСТО

func _far_basket() -> void:
	var box: OrderBox = _place("OrderBox", 1) as OrderBox
	var basket: WorkBasket = _place("Basket", FAR) as WorkBasket
	if box == null or basket == null:
		return
	World.add_planted("apple", _bx + FAR + 2, _row + 1, -1.0)
	Game._ensure_flora()
	var said: String = Tr.shown(box.set_order(0, IDs.I.APPLE))
	ok("корзина в 14 клетках — ответ окна называет её и расстояние, а не «работники рядом»",
			said == "Заказ: яблоко × %d. Пока не несут: %s." % [OrderBox.DEFAULT_COUNT, FAR_TEXT], said)
	ok("доска хозяйства — то же", _board_text().ends_with(FAR_TEXT), _board_text())
	var panel: InventoryPanel = UI.panel
	panel.open_chest(player, box)
	await wait(0.2)
	ok("открыл ящик — причина строкой внизу окна", String(panel.last_feedback) == "Пока не несут: %s." % FAR_TEXT, String(panel.last_feedback))
	var tip: Array = panel._order_tooltip(0)
	ok("и в подсказке ячейки заказа", str(tip).contains(FAR_TEXT) and not str(tip).contains("тележка рядом"), str(tip))
	panel.close()
	await wait(0.2)
	# Другой плод не собирает никто и нигде.
	said = Tr.shown(box.set_order(1, IDs.I.GLASS))
	ok("стекло никто не делает — «ящику нужен работник»", said.ends_with("Пока не несут: ящику нужен работник."), said)
	box.step(1, false)
	box.want_id[1] = IDs.I.NONE
	box.want_n[1] = 0
	# Носильщик у ящика есть, а нести нечего.
	box.carrier.worker = 1
	box.carrier.state = Workplace.St.IDLE
	box.carrier.why = Workplace.Why.NOTHING
	ok("носильщик ждёт, а яблоки — у далёкой корзины: причина та же", Tr.shown(FarmBoard.order_trouble(box, IDs.I.APPLE)) == FAR_TEXT)
	ok("а стекла нет нигде — «в сундуках хозяйства этого нет»",
			Tr.shown(FarmBoard.order_trouble(box, IDs.I.GLASS)) == "в сундуках хозяйства этого нет")
	# Свой сундук у корзины в зоне той же копилки — носильщик принесёт оттуда.
	var pail: FishPail = _place("Pail", 8) as FishPail
	var chest: Chest = _place("Chest", FAR - 1) as Chest
	if pail != null and chest != null:
		var linked: bool = pail.zone().has(chest.cell) and pail.zone().has(box.cell)
		ok("ящик и сундук у корзины — в одной зоне копилки", linked)
		ok("тогда «далеко» не говорим", not Tr.shown(FarmBoard.order_trouble(box, IDs.I.APPLE)).contains("далеко"))
		Inventory.stack_into(chest.slots, IDs.I.APPLE, 3)
		box.carrier.state = Workplace.St.WORK
		box.carrier.why = Workplace.Why.NONE
		ok("яблоки в сундуке — носильщик несёт, причины нет", FarmBoard.order_trouble(box, IDs.I.APPLE) == "")
	box.carrier.worker = 0
	box.carrier.state = Workplace.St.EMPTY
	_drop([8, FAR - 1, 1])
	# Ящик у самой корзины, работник у неё стоит.
	var near: OrderBox = _place("OrderBox", FAR - 5) as OrderBox
	basket.worker = 1
	said = Tr.shown(near.set_order(0, IDs.I.APPLE))
	ok("ящик в пяти клетках от корзины с работником — «работники рядом несут и делают»",
			said == "Заказ: яблоко × %d. Работники рядом несут и делают, пока не станет столько." % OrderBox.DEFAULT_COUNT, said)
	basket.worker = 0
	_drop([FAR - 5, FAR])


# ------------------------------------------------------------------ СУНДУК В ЛАПЕ

func _has_line(d: Dictionary, a: Vector2i, b: Vector2i) -> bool:
	for l in d["lines"]:
		if l[0] == a and l[1] == b:
			return true
	return false


func _plans() -> void:
	var basket: WorkBasket = _place("Basket", FAR) as WorkBasket
	var at: Vector2i = Vector2i(_bx + 1, _row)
	var close: Vector2i = Vector2i(_bx + FAR - 6, _row)
	var far: Dictionary = FarmLinks.plan_links(at, "OrderBox", player)
	ok("ящик в лапе далеко от корзины — линий нет, рамка у корзины: ставь внутрь", (far["lines"] as Array).is_empty()
			and (far["frames"] as Array).size() == 2 and far["frames"][1][0] == basket.cell, str(far))
	var by: Dictionary = FarmLinks.plan_links(close, "Chest", player)
	ok("сундук в лапе в шести клетках — линия от корзины, лишней рамки нет", _has_line(by, basket.cell, close)
			and (by["frames"] as Array).size() == 1, str(by))
	var chest: Chest = _place("Chest", FAR - 2) as Chest
	ok("у корзины сундук уже есть — второй сундук к ней не зовём, ящик заказа зовём",
			(FarmLinks.plan_links(at, "Chest", player)["frames"] as Array).size() == 1
			and (FarmLinks.plan_links(at, "OrderBox", player)["frames"] as Array).size() == 2)
	remove_machine(basket.cell)
	var plan: Dictionary = FarmLinks.plan_links(Vector2i(_bx + FAR, _row), "Basket", player)
	ok("корзина в лапе — линия к сундуку и рамка деревьев", _has_line(plan, Vector2i(_bx + FAR, _row), chest.cell)
			and (plan["frames"] as Array).size() == 2, str(plan))
	_drop([FAR - 2])


func _overlay() -> void:
	var fx: Node2D = UI.hud.get("_farm_links")
	var basket: WorkBasket = _place("Basket", 6) as WorkBasket
	var cell: Vector2i = Vector2i(_bx + 3, _row)
	var slot: int = player.inv.selected
	var kept: ItemStack = player.inv.slots[slot]
	player.inv.slots[slot] = ItemStack.new(IDs.I.CHEST, 1)
	aim(World.cell_to_world(cell))
	var on: bool = await wait_until(func() -> bool: return Vector2i((fx.get("drawn") as Dictionary).get("at", Vector2i(-1, -1))) == cell, 1.5)
	ok("сундук в лапе, курсор на пустой клетке — линия корзины уже видна", on and _has_line(fx.get("drawn"), basket.cell, cell),
			str(fx.get("drawn")))
	player.inv.slots[slot] = ItemStack.new()
	var off: bool = await wait_until(func() -> bool: return (fx.get("drawn") as Dictionary).is_empty(), 1.5)
	ok("убрал сундук из лапы — линии гаснут", off)
	player.inv.slots[slot] = kept
	_drop([6])
