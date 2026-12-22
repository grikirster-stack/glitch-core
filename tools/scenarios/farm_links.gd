extends ScenarioBase
## Рамки и линии хозяйства по наведению (ADR-007, § 3.3, этап 0, #1288; FarmLinks):
##  * верстак берёт из сундука и ящика червя рядом и кладёт в сундук; сундук в восьми клетках —
##    не его; корзина кладёт в сундуки рядом (не в ящик червя), у неё ещё рамка деревьев;
##    прилавок берёт из сундуков рядом;
##  * курсор на сундуке — все, кто из него берёт и кто в него кладёт; одинокий сундук — пусто;
##  * тележка: сундук за спиной — цель впереди по прямой; нора: кормушка — ящик червя;
##  * слой связей: курсор задержался на постройке — рамка и линии; ушёл — ещё держатся и гаснут;
##    открыто окно — не рисует.

var _row: int = 0
var _bx: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	await wait(0.3)
	_farm()
	_cart_and_burrow()
	await _overlay()
	finish()


func _place(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _drop(cells: Array) -> void:
	for dx in cells:
		remove_machine(Vector2i(_bx + int(dx), _row))


## Клетки построек в списке (сундуки, ящики…).
func _cells(list: Array) -> Array:
	var out: Array = []
	for m in list:
		out.append((m as MachineBase).cell)
	return out


## Сколько линий цвета col из клетки a в клетку b.
func _lines(d: Dictionary, a: Vector2i, b: Vector2i, col: Color) -> int:
	var n: int = 0
	for l in d.get("lines", []):
		if l[0] == a and l[1] == b and l[2] == col:
			n += 1
	return n


# ------------------------------------------------------------------ ВЕРСТАК, КОРЗИНА, ПРИЛАВОК

func _farm() -> void:
	# Ящик червя · верстак · сундук A · корзина · прилавок · сундук B: от верстака до B — 8 клеток.
	var box: RequestBox = _place("RequestBox", 2) as RequestBox
	var bench: WorkBench = _place("Bench", 4) as WorkBench
	var a: Chest = _place("Chest", 6) as Chest
	var basket: WorkBasket = _place("Basket", 8) as WorkBasket
	var stall: Stall = _place("Stall", 10) as Stall
	var b: Chest = _place("Chest", 12) as Chest
	for m in [box, bench, a, basket, stall, b]:
		if m == null:
			ok("постройки встали", false)
			return
		(m as Node).set_process(false)
	var lb: Dictionary = FarmLinks.links_of(bench)
	var take: Array = _cells(lb["take"])
	var put: Array = _cells(lb["put"])
	ok("верстак берёт из сундука и ящика червя рядом, кладёт только в сундук", take.size() == 2
			and take.has(a.cell) and take.has(box.cell) and put == [a.cell], "берёт %s, кладёт %s" % [take, put])
	ok("сундук в восьми клетках — не верстака: «рядом» — шесть", not take.has(b.cell) and not put.has(b.cell)
			and int(lb["reach"]) == Balance.WORK_CHEST_CELLS and int(lb["trees"]) == 0)
	var lk: Dictionary = FarmLinks.links_of(basket)
	var kput: Array = _cells(lk["put"])
	ok("корзина кладёт в оба сундука рядом, в ящик червя — нет; у неё ещё рамка деревьев",
			(lk["take"] as Array).is_empty() and kput.size() == 2 and kput.has(a.cell) and kput.has(b.cell)
			and int(lk["trees"]) == Balance.BASKET_REACH, "кладёт %s" % [kput])
	var ls: Dictionary = FarmLinks.links_of(stall)
	var stake: Array = _cells(ls["take"])
	ok("прилавок берёт из сундуков рядом", stake.size() == 2 and stake.has(a.cell) and stake.has(b.cell)
			and (ls["put"] as Array).is_empty(), "берёт %s" % [stake])
	# Что рисуется: рамки и линии со стрелкой на конце.
	var db: Dictionary = FarmLinks.links_at(bench.cell)
	ok("у верстака — рамка «рядом» и три линии: две «берёт» к нему, одна «кладёт» к сундуку",
			(db["frames"] as Array).size() == 1 and int(db["frames"][0][1]) == Balance.WORK_CHEST_CELLS
			and (db["lines"] as Array).size() == 3 and _lines(db, a.cell, bench.cell, FarmLinks.C_TAKE) == 1
			and _lines(db, box.cell, bench.cell, FarmLinks.C_TAKE) == 1 and _lines(db, bench.cell, a.cell, FarmLinks.C_PUT) == 1,
			str(db.get("lines", [])))
	var dk: Dictionary = FarmLinks.links_at(basket.cell)
	ok("у корзины — две рамки: сундуки и деревья", (dk["frames"] as Array).size() == 2
			and int(dk["frames"][1][1]) == Balance.BASKET_REACH)
	# Курсор на сундуке: кто из него берёт и кто в него кладёт.
	var da: Dictionary = FarmLinks.links_at(a.cell)
	ok("сундук A: верстак берёт и кладёт, корзина кладёт, прилавок берёт", (da["lines"] as Array).size() == 4
			and _lines(da, a.cell, bench.cell, FarmLinks.C_TAKE) == 1 and _lines(da, bench.cell, a.cell, FarmLinks.C_PUT) == 1
			and _lines(da, basket.cell, a.cell, FarmLinks.C_PUT) == 1 and _lines(da, a.cell, stall.cell, FarmLinks.C_TAKE) == 1,
			str(da.get("lines", [])))
	var dbb: Dictionary = FarmLinks.links_at(b.cell)
	ok("сундук B: корзина кладёт, прилавок берёт, верстака нет", (dbb["lines"] as Array).size() == 2
			and _lines(dbb, basket.cell, b.cell, FarmLinks.C_PUT) == 1 and _lines(dbb, b.cell, stall.cell, FarmLinks.C_TAKE) == 1,
			str(dbb.get("lines", [])))
	ok("ящик червя: из него берёт верстак", _lines(FarmLinks.links_at(box.cell), box.cell, bench.cell, FarmLinks.C_TAKE) == 1)
	_drop([2, 4, 6, 8, 10])
	ok("одинокий сундук — рисовать нечего", FarmLinks.links_at(b.cell).is_empty())
	_drop([12])


# ------------------------------------------------------------------ ТЕЛЕЖКА И НОРА

func _cart_and_burrow() -> void:
	# Сундук · тележка (носом вправо) · пусто · сундук-цель.
	var src: Chest = _place("Chest", 3) as Chest
	var cart: WorkCart = _place("Cart", 4, 0) as WorkCart
	var dst: Chest = _place("Chest", 9) as Chest
	if src == null or cart == null or dst == null:
		ok("тележка и сундуки встали", false)
		return
	cart.set_process(false)
	var lc: Dictionary = FarmLinks.links_of(cart)
	ok("тележка: берёт из сундука за спиной, везёт в сундук впереди; рамки нет",
			_cells(lc["take"]) == [src.cell] and _cells(lc["put"]) == [dst.cell] and int(lc["reach"]) == 0
			and (FarmLinks.links_at(cart.cell)["frames"] as Array).is_empty(), str(lc))
	ok("курсор на сундуке-цели — линия от тележки в пяти клетках", _lines(FarmLinks.links_at(dst.cell), cart.cell, dst.cell,
			FarmLinks.C_PUT) == 1)
	_drop([3, 4, 9])
	# Нора: кормушка слева, ящик червя справа — оба рядом.
	var feeder: WormFeeder = _place("WormFeeder", 3) as WormFeeder
	var burrow: WormBurrow = _place("WormBurrow", 6) as WormBurrow
	var box: RequestBox = _place("RequestBox", 9) as RequestBox
	if feeder == null or burrow == null or box == null:
		ok("нора, кормушка и ящик встали", false)
		return
	burrow.set_process(false)
	var lw: Dictionary = FarmLinks.links_of(burrow)
	ok("нора: червь ест из кормушки и носит груз в ящик червя", _cells(lw["take"]) == [feeder.cell]
			and _cells(lw["put"]) == [box.cell] and int(lw["reach"]) == Balance.PET_LINK_CELLS, str(lw))
	_drop([3, 6, 9])


# ------------------------------------------------------------------ СЛОЙ НА ЭКРАНЕ

func _overlay() -> void:
	var fx: Node2D = UI.hud.get("_farm_links")
	# Курсор прошлого сценария мог стоять на этой же клетке, а связи держатся ещё LINGER секунд
	# (workers прямо перед этим сценарием): начинаем с погасшего слоя.
	aim(player.global_position + Vector2(0.0, -90.0))
	await wait(FarmLinks.LINGER + 0.2)
	var chest: Chest = _place("Chest", 6) as Chest
	var bench: WorkBench = _place("Bench", 4) as WorkBench
	if fx == null or chest == null or bench == null:
		ok("слой связей и постройки есть", false)
		return
	bench.set_process(false)
	await wait(0.2)
	aim(bench.global_position)
	await wait(0.1)
	ok("курсор только что на верстаке — связей ещё нет", (fx.get("drawn") as Dictionary).is_empty()
			and player.building_cell == bench.cell, "клетка %s" % str(player.building_cell))
	var on: bool = await wait_until(func() -> bool: return Vector2i((fx.get("drawn") as Dictionary).get("at", Vector2i(-1, -1))) == bench.cell, 1.5)
	ok("задержался — рамка и линии верстака на экране", on and ((fx.get("drawn") as Dictionary)["lines"] as Array).size() == 2,
			str(fx.get("drawn")))
	aim(player.global_position + Vector2(0.0, -90.0))
	await wait(0.6)
	ok("ушёл с верстака — связи ещё держатся", not (fx.get("drawn") as Dictionary).is_empty())
	var off: bool = await wait_until(func() -> bool: return (fx.get("drawn") as Dictionary).is_empty(), FarmLinks.LINGER + 1.5)
	ok("и гаснут", off)
	# Окно открыто — мир под ним не размечаем.
	aim(chest.global_position)
	UI.journal.open()
	await wait(0.8)
	ok("журнал открыт — связей нет", (fx.get("drawn") as Dictionary).is_empty())
	UI.journal.close()
	var back: bool = await wait_until(func() -> bool: return not (fx.get("drawn") as Dictionary).is_empty(), 1.5)
	ok("закрыл — курсор на сундуке: линии к верстаку", back and Vector2i((fx.get("drawn") as Dictionary)["at"]) == chest.cell)
	aim(player.global_position + Vector2(0.0, -90.0))
	_drop([4, 6])
	await wait(0.2)
