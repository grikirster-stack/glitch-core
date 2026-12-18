extends ScenarioBase
## Мастер у станции канатки видит заказ другой станции (docs/workers.md § 3, «Грузовая гондола»).
## Площадка в небе: опоры A и B на каменном полу, между ними 18 клеток. У A — сундук станции;
## левее — верстак мастера стекла и ещё один сундук, ближе к верстаку, но не у опоры: в нём
## песок. У B — ящик заказа. Раньше мастер заказа у B не видел: делал стекло про запас, пока есть
## песок, и клал его в ближний сундук, откуда гондола не берёт.
##  * дальний заказ «стекло 3» у B: мастер делает три стекла и встаёт — «заказ выполнен», песок
##    цел; стекло — в сундуке станции, а не в ближнем сундуке; пока стучит — вещь обещана ящику у B;
##  * стекло в кабинке — уже в пути: мастер не доделывает, пока гондола везёт;
##  * из ящика у B взяли два — мастер доделал два и снова встал;
##  * заказ рядом с верстаком главнее дальнего: сначала — в ящик рядом, потом — в сундук станции;
##  * заказа нет — мастер работает, как раньше: про запас, в ближний сундук.

const SAND0: int = 20

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	Game.farm.clear()
	Game.workers_waiting.clear()
	_o = Vector2i(_pick_x(), 22)
	_clear(Rect2i(_o.x - 6, 0, 40, _o.y + 4))
	for x in range(_o.x - 4, _o.x + 31):
		World.set_tile(x, _o.y, IDs.T.STONE)
	stand_at_cell(Vector2i(_o.x - 3, _o.y - 1))
	_build()
	await wait(0.2)
	await _far_order()
	await _cabin_carries()
	await _refill()
	await _near_first()
	await _no_order()
	clear_input()
	finish()


func _a() -> Vector2i:
	return Vector2i(_o.x + 8, _o.y - 1)


func _b() -> Vector2i:
	return Vector2i(_o.x + 26, _o.y - 1)


## Сундук станции A: две клетки от опоры, четыре — от верстака.
func _station() -> Chest:
	return World.machines.get(Vector2i(_o.x + 6, _o.y - 1)) as Chest


## Сундук с песком: клетка от верстака, семь — от опоры A (станции у него нет).
func _near() -> Chest:
	return World.machines.get(Vector2i(_o.x + 1, _o.y - 1)) as Chest


func _bench() -> WorkBench:
	return World.machines.get(Vector2i(_o.x + 2, _o.y - 1)) as WorkBench


func _box() -> OrderBox:
	return World.machines.get(_b() + Vector2i(2, 0)) as OrderBox


func _cab() -> Dictionary:
	return World.cableway.cabin_on_line(_a())


func _build() -> void:
	var cw: Cableway = World.cableway
	put_machine("Pylon", _a(), 0)
	put_machine("Pylon", _b(), 0)
	cw.link(_a(), _b())
	ok("линия A — B и гондола у A", cw.line_of(_a()).size() == 2 and cw.add_cabin(_a()) == "", str(cw.line_of(_a())))
	put_machine("Chest", Vector2i(_o.x + 6, _o.y - 1), 0)
	put_machine("Chest", Vector2i(_o.x + 1, _o.y - 1), 0)
	put_machine("OrderBox", _b() + Vector2i(2, 0), 0)
	var bench: WorkBench = put_machine("Bench", Vector2i(_o.x + 2, _o.y - 1), 0) as WorkBench
	bench.stamp(player)
	bench.sample = IDs.I.GLASS
	Inventory.stack_into(_near().slots, IDs.I.SAND, SAND0)
	var mine: Array = bench.chests()
	ok("сундук станции A — у опоры и у верстака; сундук с песком — у верстака, не у опоры; ящик заказа — у B",
			Cableway.stores_at(_a()) == [_station()] and cw.station_near(_near().cell).x < 0
			and Cableway.order_boxes_at(_b()) == [_box()] and mine == [_near(), _station()],
			"у A %s, у верстака %s" % [str(Cableway.stores_at(_a())), str(mine)])


# ------------------------------------------------------------------ ДАЛЬНИЙ ЗАКАЗ

func _far_order() -> void:
	var bench: WorkBench = _bench()
	_order(_box(), 0, IDs.I.GLASS, 3)
	ok("верстак видит заказ станции B: рядом стекло никто не заказывал, а у B ждут три",
			bench.order_left(IDs.I.GLASS) == -1 and bench.orders_left(IDs.I.GLASS) == 3 and bench.orders_left(IDs.I.COAL) == -1,
			"рядом %d, всего %d" % [bench.order_left(IDs.I.GLASS), bench.orders_left(IDs.I.GLASS)])
	bench.hire(player, 0)
	var working: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 4.0)
	ok("пока мастер стучит, стекло обещано ящику у B: гондоле везти ещё два", working and _box().wants(IDs.I.GLASS) == 2
			and bench.orders_left(IDs.I.GLASS) == 2 and bench.status_line().contains("По заказу — ещё 2"),
			"ящик ждёт %d | %s" % [_box().wants(IDs.I.GLASS), bench.status_line()])
	await _finish(bench)
	for k in 2:
		await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 4.0)
		await _finish(bench)
	ok("мастер сделал три стекла — в сундук станции A, откуда их заберёт гондола, а не в ближний сундук",
			chest_count(_station(), IDs.I.GLASS) == 3 and chest_count(_near(), IDs.I.GLASS) == 0 and bench.moved == 3,
			"у опоры %d, в ближнем %d, за смену %d" % [chest_count(_station(), IDs.I.GLASS), chest_count(_near(), IDs.I.GLASS),
			bench.moved])
	var stood: bool = await wait_until(func() -> bool:
		return bench.state == Workplace.St.IDLE and bench.why == Workplace.Why.DONE, 4.0)
	ok("заказ станции B набран — мастер встал: «заказ выполнен», песок цел", stood
			and chest_count(_near(), IDs.I.SAND) == SAND0 - 6 and bench.why_short() == "заказ выполнен"
			and bench.status_line().contains("заказ выполнен") and bench.order_done(),
			"%s | песка %d" % [bench.status_line(), chest_count(_near(), IDs.I.SAND)])
	var row: Dictionary = _row_of("· верстак")
	ok("доска хозяйства: «ждёт: заказ выполнен» — без знака «?»", String(row.get("text", "")) == "ждёт: заказ выполнен"
			and int(row.get("mark", -1)) == FarmBoard.Mark.IDLE, str(row))
	await wait(3.0)
	ok("лишнего мастер не делает: стекла три, песка четырнадцать", chest_count(_station(), IDs.I.GLASS) == 3
			and chest_count(_near(), IDs.I.SAND) == SAND0 - 6 and bench.state == Workplace.St.IDLE,
			"стекла %d, песка %d" % [chest_count(_station(), IDs.I.GLASS), chest_count(_near(), IDs.I.SAND)])


func _cabin_carries() -> void:
	var cw: Cableway = World.cableway
	var bench: WorkBench = _bench()
	cw.call_to(_b())
	ok("гондолу позвали к B: она взяла у A три стекла", _cargo_of(IDs.I.GLASS) == 3 and chest_count(_station(), IDs.I.GLASS) == 0,
			"груз %s" % Cableway.cargo_text(_cab()))
	await wait(1.5)
	ok("стекло в кабинке — уже в пути: мастер не доделывает", bench.orders_left(IDs.I.GLASS) == 0
			and bench.state == Workplace.St.IDLE and bench.why == Workplace.Why.DONE and bench.moved == 3,
			"ждут %d, %s" % [bench.orders_left(IDs.I.GLASS), bench.status_line()])
	ok("доехала до B", await _arrive(_b()))
	ok("стекло легло в ящик заказа у B, мастер стоит", _box().have(IDs.I.GLASS) == 3 and Cableway.cargo_count(_cab()) == 0
			and bench.orders_left(IDs.I.GLASS) == 0 and bench.moved == 3,
			"в ящике %d, груз %s" % [_box().have(IDs.I.GLASS), Cableway.cargo_text(_cab())])


func _refill() -> void:
	var bench: WorkBench = _bench()
	Stall.chest_take(_box(), IDs.I.GLASS, 2)
	ok("из ящика у B взяли два стекла — мастер у A снова видит заказ: два", bench.orders_left(IDs.I.GLASS) == 2,
			"ждут %d" % bench.orders_left(IDs.I.GLASS))
	for k in 2:
		await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 6.0)
		await _finish(bench)
	var stood: bool = await wait_until(func() -> bool:
		return bench.state == Workplace.St.IDLE and bench.why == Workplace.Why.DONE, 4.0)
	ok("мастер доделал два — они в сундуке станции A и ждут гондолу; мастер встал", stood
			and chest_count(_station(), IDs.I.GLASS) == 2 and chest_count(_near(), IDs.I.SAND) == SAND0 - 10 and bench.moved == 5,
			"у опоры %d, песка %d, за смену %d" % [chest_count(_station(), IDs.I.GLASS), chest_count(_near(), IDs.I.SAND), bench.moved])


# ------------------------------------------------------------------ ЗАКАЗ РЯДОМ И БЕЗ ЗАКАЗА

func _near_first() -> void:
	var bench: WorkBench = _bench()
	var local: OrderBox = put_machine("OrderBox", Vector2i(_o.x - 1, _o.y - 1), 0) as OrderBox
	_order(local, 0, IDs.I.GLASS, 1)
	# У B лежит одно, у A ждут гондолу два: при заказе 4 гондоле везти ещё одно.
	_order(_box(), 0, IDs.I.GLASS, 4)
	ok("заказ рядом и дальний: рядом ждут одно, у B — одно сверх того, что уже у опоры A",
			bench.order_left(IDs.I.GLASS) == 1 and bench.orders_left(IDs.I.GLASS) == 2,
			"рядом %d, всего %d" % [bench.order_left(IDs.I.GLASS), bench.orders_left(IDs.I.GLASS)])
	await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 6.0)
	await _finish(bench)
	ok("первое — в ящик заказа рядом", local.have(IDs.I.GLASS) == 1 and chest_count(_station(), IDs.I.GLASS) == 2,
			"рядом %d, у опоры %d" % [local.have(IDs.I.GLASS), chest_count(_station(), IDs.I.GLASS)])
	await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 6.0)
	await _finish(bench)
	var stood: bool = await wait_until(func() -> bool:
		return bench.state == Workplace.St.IDLE and bench.why == Workplace.Why.DONE, 4.0)
	ok("второе — в сундук станции, и оба заказа набраны", stood and local.have(IDs.I.GLASS) == 1
			and chest_count(_station(), IDs.I.GLASS) == 3 and chest_count(_near(), IDs.I.SAND) == SAND0 - 14,
			"рядом %d, у опоры %d, песка %d" % [local.have(IDs.I.GLASS), chest_count(_station(), IDs.I.GLASS),
			chest_count(_near(), IDs.I.SAND)])
	_order(local, 0, IDs.I.NONE, 0)


func _no_order() -> void:
	var bench: WorkBench = _bench()
	_order(_box(), 0, IDs.I.NONE, 0)
	ok("заказов нет ни рядом, ни у B — мастер делает про запас", bench.orders_left(IDs.I.GLASS) == -1,
			"ждут %d" % bench.orders_left(IDs.I.GLASS))
	await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 6.0)
	await _finish(bench)
	ok("про запас — в ближний сундук, как раньше", chest_count(_near(), IDs.I.GLASS) == 1
			and chest_count(_station(), IDs.I.GLASS) == 3, "в ближнем %d, у опоры %d" % [chest_count(_near(), IDs.I.GLASS),
			chest_count(_station(), IDs.I.GLASS)])
	bench.sample = IDs.I.NONE


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Заказ в ячейке row ящика box: n штук id (IDs.I.NONE — снять).
func _order(box: OrderBox, row: int, id: int, n: int) -> void:
	box.want_id[row] = id
	box.want_n[row] = n
	box.queue_redraw()


## Дождаться конца вещи в работе: таймер ходки — к нулю.
func _finish(place: Workplace) -> void:
	place._timer = 0.05
	await wait(0.4)


func _row_of(name: String) -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if String(r["name"]).begins_with(name) or String(r["name"]).ends_with(name):
				return r
	return {}


## Сколько предмета id в кабинке.
func _cargo_of(id: int) -> int:
	var n: int = 0
	for row in _cab().get("cargo", []):
		if int(row[0]) == id:
			n += int(row[1])
	return n


## Гондола встала у опоры c.
func _arrive(c: Vector2i) -> bool:
	var cw: Cableway = World.cableway
	return await wait_until(func() -> bool:
		return cw.cabin_stop(_cab()) == c and int(_cab()["st"]) == Cableway.ST_STOP, 12.0)


## Площадка в небе: 44 клетки, где земля ниже всего.
func _pick_x() -> int:
	var best: int = 20
	var best_row: int = -1
	for x0 in range(10, World.W - 56, 8):
		var top: int = World.H
		for x in range(x0, x0 + 44):
			top = mini(top, int(World.surface[x]))
		if top > best_row:
			best_row = top
			best = x0
	return best + 6


func _clear(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			World.set_tile(x, y, IDs.T.AIR)
