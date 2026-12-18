extends ScenarioBase
## Нехватка мастера — тоже заказ (ADR-007, этап 3; docs/workers.md § 3): у мастера рядом заказ в
## ящике, а припаса не хватает — ящик сам дописывает строку на припас (OrderBox.derive).
##  * призма по заказу 2, стекла нет: в ящике встаёт строка «стекло 6» — автоматическая; табличка
##    и датчик «ЯЩИК» по-прежнему смотрят на заказ хозяина;
##  * стекольщик у того же ящика делает стекло по этой строке и кладёт в ящик, а не в сундук
##    («сначала ящики хозяина»); мастер призм делает две; заказ набран — строка ушла, стекольщик
##    снова работает про запас, как раньше;
##  * второе звено: стекольщику самому не хватает песка — строка «песок» тоже встаёт;
##  * припас, который лежит у мастера в другом сундуке рядом, в строку не идёт;
##  * строки хозяина главнее: своя строка на ту же вещь снимает автоматическую, «−» и «+» делают
##    её своей, свободных ячеек нет — новой строки нет;
##  * носильщик несёт припас по автоматической строке из сундука зоны копилки;
##  * доска хозяйства: «Стекло для мастера»; сохранение без автоматических строк; запись сети
##    несёт бит NET_AUTO; хозяйство на бумаге пересчитывает строки (OrderBox.derive_all).

var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	Game.workers_waiting.clear()
	await wait(0.3)
	await _prism_chain()
	_cleanup()
	await _second_link()
	_cleanup()
	await _owner_first()
	_cleanup()
	await _carrier_brings()
	_cleanup()
	_save_and_net()
	_cleanup()
	player.invuln = 0.0
	clear_input()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = _uid
	return m


func _at(dx: int):
	return World.machines.get(Vector2i(_bx + dx, _row))


func _fill(chest: Chest, id: int, n: int) -> void:
	Inventory.stack_into(chest.slots, id, n)


func _order(box: OrderBox, row: int, id: int, n: int) -> void:
	box.want_id[row] = id
	box.want_n[row] = n
	box.auto_row[row] = 0
	box.queue_redraw()


## Ячейка ряда, где стоит автоматическая строка на вещь id (−1 — такой строки нет).
func _auto_row(box: OrderBox, id: int) -> int:
	var k: int = box.row_of(id)
	return k if box.auto_at(k) else -1


func _finish(place: Workplace) -> void:
	place._timer = 0.05
	await wait(0.4)


func _cleanup() -> void:
	for dx in range(-2, 22):
		var m = _at(dx)
		if m is OrderBox:
			(m as OrderBox).carrier.worker = 0
		if m is Workplace:
			(m as Workplace).worker = 0
		if m != null:
			remove_machine(Vector2i(_bx + dx, _row))
	Game.workers_waiting.clear()


func _section(title: String) -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) == title:
			return s
	return {}


func _row_in(section: Dictionary, name: String) -> Dictionary:
	for r in section.get("rows", []):
		if String(r["name"]) == name:
			return r
	return {}


# ------------------------------------------------------------------ ПРИЗМА ТЯНЕТ СТЕКЛО

func _prism_chain() -> void:
	var glazier: WorkBench = _place("Bench", 4) as WorkBench
	var shelf: Chest = _place("Chest", 6) as Chest
	var prismer: WorkBench = _place("Bench", 8) as WorkBench
	var box: OrderBox = _place("OrderBox", 10) as OrderBox
	if glazier == null or shelf == null or prismer == null or box == null:
		ok("стенд «стекло — призма» собран", false)
		return
	_fill(shelf, IDs.I.SAND, 20)
	glazier.sample = IDs.I.GLASS
	prismer.sample = IDs.I.PRISM
	ok("оба мастера берут из сундука и из ящика: ящик рядом с обоими", glazier.chests().has(box) and prismer.chests().has(box)
			and glazier.chests().has(shelf) and prismer.chests().has(shelf))
	box.derive()
	ok("без заказа ящик ничего сам не дописывает", box.order_count() == 0)
	_order(box, 0, IDs.I.PRISM, 2)
	box.derive()
	var k: int = _auto_row(box, IDs.I.GLASS)
	ok("заказ призм: ящик сам дописал строку «стекло 6» — на две призмы по три стекла", k >= 0 and box.want_n[k] == 6
			and box.own_count() == 1 and box.order_count() == 2, "строка %d, число %d" % [k, box.want_n[k] if k >= 0 else -1])
	ok("табличка над ящиком — заказ хозяина, а не автоматическая строка", box.shown_row() == 0 and not box.done())
	ok("стекольщик видит стекло заказанным: делает по заказу, а не про запас", glazier.order_left(IDs.I.GLASS) == 6,
			"по заказу ещё %d" % glazier.order_left(IDs.I.GLASS))
	glazier.hire(player, 3)
	for i in 6:
		var started: bool = await wait_until(func() -> bool: return glazier.state == Workplace.St.WORK, 4.0)
		if not started:
			break
		await _finish(glazier)
	var stood: bool = await wait_until(func() -> bool:
		return glazier.state == Workplace.St.IDLE and glazier.why == Workplace.Why.DONE, 4.0)
	ok("стекольщик сделал шесть стёкол и встал — все в ящике, в сундуке ни одного: сначала ящик хозяина",
			stood and box.have(IDs.I.GLASS) == 6 and chest_count(shelf, IDs.I.GLASS) == 0 and chest_count(shelf, IDs.I.SAND) == 8,
			"в ящике %d, в сундуке стекла %d, песка %d, %s" % [box.have(IDs.I.GLASS), chest_count(shelf, IDs.I.GLASS),
			chest_count(shelf, IDs.I.SAND), glazier.status_line()])
	prismer.hire(player, 4)
	for i in 2:
		var went: bool = await wait_until(func() -> bool: return prismer.state == Workplace.St.WORK, 4.0)
		if not went:
			break
		await _finish(prismer)
	box.derive()
	ok("две призмы в ящике, стекло ушло на них; заказ набран — автоматическая строка ушла сама",
			box.have(IDs.I.PRISM) == 2 and box.have(IDs.I.GLASS) == 0 and _auto_row(box, IDs.I.GLASS) < 0 and box.done(),
			"призм %d, стекла %d, строк %d" % [box.have(IDs.I.PRISM), box.have(IDs.I.GLASS), box.order_count()])
	var back: bool = await wait_until(func() -> bool: return glazier.state == Workplace.St.WORK, 4.0)
	if back:
		await _finish(glazier)
	ok("заказа на стекло больше нет — стекольщик работает про запас, как раньше: стекло в сундуке",
			back and glazier.order_left(IDs.I.GLASS) == -1 and chest_count(shelf, IDs.I.GLASS) >= 1,
			"стекла в сундуке %d" % chest_count(shelf, IDs.I.GLASS))


# ------------------------------------------------------------------ ВТОРОЕ ЗВЕНО И «ДРУГОЙ СУНДУК»

func _second_link() -> void:
	var glazier: WorkBench = _place("Bench", 4) as WorkBench
	var shelf: Chest = _place("Chest", 6) as Chest
	var prismer: WorkBench = _place("Bench", 8) as WorkBench
	var box: OrderBox = _place("OrderBox", 10) as OrderBox
	glazier.sample = IDs.I.GLASS
	prismer.sample = IDs.I.PRISM
	_order(box, 0, IDs.I.PRISM, 1)
	box.derive()
	var glass: int = _auto_row(box, IDs.I.GLASS)
	var sand: int = _auto_row(box, IDs.I.SAND)
	ok("второе звено: стеклу не хватает песка — ящик дописал и «песок 6»", glass >= 0 and box.want_n[glass] == 3
			and sand >= 0 and box.want_n[sand] == 6, "стекло %d, песок %d" % [box.want_n[glass] if glass >= 0 else -1,
			box.want_n[sand] if sand >= 0 else -1])
	_fill(shelf, IDs.I.GLASS, 2)
	box.derive()
	glass = _auto_row(box, IDs.I.GLASS)
	sand = _auto_row(box, IDs.I.SAND)
	ok("два стекла уже лежат у мастера в сундуке рядом — ящик заказывает одно, песка — на одно стекло",
			glass >= 0 and box.want_n[glass] == 1 and sand >= 0 and box.want_n[sand] == 2,
			"стекло %d, песок %d" % [box.want_n[glass] if glass >= 0 else -1, box.want_n[sand] if sand >= 0 else -1])
	_fill(shelf, IDs.I.GLASS, 1)
	box.derive()
	ok("стекла хватает — строк больше нет", _auto_row(box, IDs.I.GLASS) < 0 and _auto_row(box, IDs.I.SAND) < 0
			and box.order_count() == 1)
	var sensor_done: bool = box.done()
	_fill(box, IDs.I.PRISM, 1)
	ok("датчик «ЯЩИК» смотрит на заказ хозяина: призма лежит — ящик полон", not sensor_done and box.done())
	# Хозяйство на бумаге пересчитывает строки само.
	Stall.chest_take(box, IDs.I.PRISM, 1)
	Stall.chest_take(shelf, IDs.I.GLASS, 3)
	OrderBox.derive_all([box])
	ok("хозяйство на бумаге: OrderBox.derive_all дописывает те же строки", _auto_row(box, IDs.I.GLASS) >= 0
			and _auto_row(box, IDs.I.SAND) >= 0)


# ------------------------------------------------------------------ СТРОКИ ХОЗЯИНА ГЛАВНЕЕ

func _owner_first() -> void:
	var glazier: WorkBench = _place("Bench", 4) as WorkBench
	var prismer: WorkBench = _place("Bench", 8) as WorkBench
	var box: OrderBox = _place("OrderBox", 10) as OrderBox
	glazier.sample = IDs.I.GLASS
	prismer.sample = IDs.I.PRISM
	_order(box, 0, IDs.I.PRISM, 2)
	box.derive()
	var k: int = _auto_row(box, IDs.I.GLASS)
	ok("автоматическая строка «стекло» встала", k >= 0)
	if k < 0:
		return
	var said: String = box.set_order(3 if k != 3 else 2, IDs.I.GLASS)
	box.derive()
	var own: int = box.row_of(IDs.I.GLASS)
	ok("хозяин заказал стекло сам — автоматическая строка ушла, осталась его", own >= 0 and box.own_row(own)
			and _auto_row(box, IDs.I.GLASS) < 0 and box.want_n[own] == OrderBox.DEFAULT_COUNT, Tr.shown(said))
	for i in 12:
		if box.row_of(IDs.I.GLASS) < 0:
			break
		box.step(own, false)
	box.derive()
	k = _auto_row(box, IDs.I.GLASS)
	ok("свою строку хозяин снял — ящик снова дописал свою", box.own_count() == 1 and k >= 0 and box.want_n[k] == 6)
	box.step(k, true)
	ok("«+» на автоматической строке делает её своей", box.own_row(k) and box.want_n[k] == 8 and _auto_row(box, IDs.I.GLASS) < 0,
			"число %d" % box.want_n[k])
	box.derive()
	ok("своя строка держится: ящик её не трогает", box.own_row(k) and box.want_n[k] == 8)
	# Все ячейки заняты заказами хозяина — дописать некуда.
	_order(box, 0, IDs.I.PRISM, 2)
	_order(box, 1, IDs.I.COAL, 4)
	_order(box, 2, IDs.I.LOG, 4)
	_order(box, 3, IDs.I.APPLE, 4)
	box.derive()
	ok("свободных ячеек нет — новой строки нет", box.own_count() == 4 and box.order_count() == 4
			and box.row_of(IDs.I.GLASS) < 0)


# ------------------------------------------------------------------ НОСИЛЬЩИК

func _carrier_brings() -> void:
	_place("Pail", 2)
	var mirror: WorkBench = _place("Bench", 4) as WorkBench
	var box: OrderBox = _place("OrderBox", 5) as OrderBox
	var far: Chest = _place("Chest", 12) as Chest
	_fill(far, IDs.I.COPPER_INGOT, 4)
	_fill(far, IDs.I.GLASS, 2)
	mirror.sample = IDs.I.MIRROR
	_order(box, 0, IDs.I.MIRROR, 1)
	box.derive()
	ok("зеркалу не хватает слитков и стекла: две автоматические строки", _auto_row(box, IDs.I.COPPER_INGOT) >= 0
			and _auto_row(box, IDs.I.GLASS) >= 0 and not mirror.stores().has(far))
	var row: Dictionary = _row_in(_section("ЗАКАЗЫ"), "Медный слиток для мастера")
	ok("на доске хозяйства — «Медный слиток для мастера»; рядом его никто не делает — ящику нужен работник",
			not row.is_empty() and String(row.get("num", "")) == "0 из 2"
			and String(row.get("text", "")) == "не хватает 2 — ящику нужен работник", str(row))
	box.carrier.hire(player, 2)
	var trips: int = 0
	for i in 3:
		var went: bool = await wait_until(func() -> bool: return box.carrier.state == Workplace.St.WORK, 6.0)
		if not went:
			break
		trips += 1
		await _finish(box.carrier)
		box.derive()
	# Принесённое мастер может сразу пустить в дело (работник, отходивший ходку, сам идёт туда, где
	# дело заждалось), поэтому считаем по дальнему сундуку: из него ушли ровно два слитка и стекло.
	ok("носильщик принёс по автоматическим строкам два слитка и стекло из дальнего сундука зоны копилки", trips >= 2
			and chest_count(far, IDs.I.COPPER_INGOT) == 2 and chest_count(far, IDs.I.GLASS) == 1,
			"ходок %d, в сундуке слитков %d, стекла %d" % [trips, chest_count(far, IDs.I.COPPER_INGOT), chest_count(far, IDs.I.GLASS)])
	if mirror.worker <= 0:
		mirror.hire(player, 3)
	# Работник мог уже идти к верстаку с места носильщика (St.COME) или стучать — дорогу и работу
	# сокращаем, как ходку: проверяем, что зеркало сделано из принесённого, а не сколько идти.
	var made: bool = await wait_until(func() -> bool:
		if mirror.state == Workplace.St.WORK or mirror.state == Workplace.St.COME:
			mirror._timer = minf(mirror._timer, 0.05)
		return box.have(IDs.I.MIRROR) >= 1, 20.0)
	box.derive()
	ok("мастер сделал зеркало из принесённого; заказ набран — строки ушли", made and box.have(IDs.I.MIRROR) == 1
			and box.order_count() == 1 and box.done(), "зеркал %d, строк %d" % [box.have(IDs.I.MIRROR), box.order_count()])


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func _save_and_net() -> void:
	var prismer: WorkBench = _place("Bench", 8) as WorkBench
	var box: OrderBox = _place("OrderBox", 10) as OrderBox
	prismer.sample = IDs.I.PRISM
	_order(box, 0, IDs.I.PRISM, 2)
	box.derive()
	var k: int = _auto_row(box, IDs.I.GLASS)
	var d: Dictionary = box.save_state()
	var rows: Array = d.get("orders", [])
	ok("в сохранение идёт только заказ хозяина", rows.size() == 1 and int(rows[0][1]) == IDs.I.PRISM, str(rows))
	var copy: OrderBox = OrderBox.new()
	copy.load_state(d)
	ok("после загрузки автоматических строк нет — их допишет ящик", copy.order_count() == 1 and copy.own_count() == 1)
	var b: PackedByteArray = box.net_state()
	var client: OrderBox = OrderBox.new()
	var used: int = client.apply_net_state(b)
	ok("запись сети: строка хозяина и автоматическая (бит NET_AUTO), числа те же", used == b.size() and k >= 0
			and client.own_row(0) and client.want_n[0] == 2 and client.auto_at(k) and client.want_id[k] == IDs.I.GLASS
			and client.want_n[k] == 6, "прочитано %d из %d" % [used, b.size()])
	copy.free()
	client.free()
