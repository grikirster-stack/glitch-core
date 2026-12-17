extends ScenarioBase
## Носильщик у ящика заказа (ADR-007, этап 2): нехватку ящика несут из сундуков зоны копилки.
##  * место носильщика — при ящике (OrderBox.carrier), в рабочих местах мира; свободно, пока у
##    ящика есть заказ;
##  * ящик ждёт стекло: носильщик идёт к ближнему по шагам сундуку зоны копилки, где оно есть, и
##    берёт не больше нехватки и CARRIER_LOAD; ходка — по дороге: CARRIER_BASE и CARRIER_PER_CELL
##    за клетку; пока несёт — обещал ящику, больше ничего не ждут;
##  * принёс — в ящике, в сундуке меньше, счёт за смену; набрано — «заказ выполнен»; заказали
##    больше, чем есть в зоне, — «в зоне копилки этого нет»;
##  * не носит из сундука с замочком, из чужого сундука, из другого ящика заказа и из сундука за
##    краем зоны;
##  * ночь посреди ходки и снятый ящик вещь не съедают — она на земле у ящика;
##  * доска хозяйства: строка носильщика; сохранение и запись сети.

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
	await _carries()
	await _limits()
	await _sources()
	await _interrupted()
	await _board_save_net()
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
	box.queue_redraw()


## Ходка до конца: таймер — к нулю (на полпути носильщик берёт, в конце кладёт).
func _finish(place: Workplace) -> void:
	place._timer = 0.05
	await wait(0.4)


func _cleanup() -> void:
	for dx in range(2, 18):
		var m = _at(dx)
		if m is OrderBox:
			(m as OrderBox).carrier.worker = 0
		if m is Workplace:
			(m as Workplace).worker = 0
		if m != null:
			remove_machine(Vector2i(_bx + dx, _row))
	Game.workers_waiting.clear()


func _carries() -> void:
	var pail: FishPail = _place("Pail", 2) as FishPail
	var box: OrderBox = _place("OrderBox", 4) as OrderBox
	var far: Chest = _place("Chest", 12) as Chest
	_fill(far, IDs.I.GLASS, 10)
	await wait(0.2)
	var carrier: WorkCarrier = box.carrier if box != null else null
	ok("у ящика заказа — место носильщика; в рабочих местах мира оно есть", carrier != null
			and Workers.places().has(carrier) and carrier.cell == box.cell and carrier.is_owner(player))
	if carrier == null or pail == null:
		return
	ok("без заказа место закрыто — носить нечего", not carrier.open_for_hire())
	_order(box, 0, IDs.I.GLASS, 8)
	ok("заказ есть — место открыто; копилка рядом, сундук со стеклом в её зоне", carrier.open_for_hire()
			and carrier.linked_pail() == pail and pail.covers(far.cell))
	carrier.hire(player, 4)
	var went: bool = await wait_until(func() -> bool: return carrier.state == Workplace.St.WORK, 4.0)
	var road: int = carrier.path_cells()
	ok("носильщик пошёл к сундуку со стеклом: цель — сундук, ходка по дороге", went
			and carrier.trip_cells == far.cell - box.cell and road >= 8
			and absf(carrier._trip - (Balance.CARRIER_BASE + Balance.CARRIER_PER_CELL * float(road))) < 0.01,
			"цель %s, дорога %d, ходка %.1f с" % [str(carrier.trip_cells), road, carrier._trip])
	ok("пока несёт — обещал ящику: больше стекла ящик не ждёт", box.wants(IDs.I.GLASS) == 8 - Balance.CARRIER_LOAD
			and box.room(IDs.I.GLASS) == 8, "ждёт %d" % box.wants(IDs.I.GLASS))
	await _finish(carrier)
	ok("принёс %d стёкол: они в ящике, в сундуке меньше, счёт за смену" % Balance.CARRIER_LOAD,
			box.have(IDs.I.GLASS) == Balance.CARRIER_LOAD and chest_count(far, IDs.I.GLASS) == 10 - Balance.CARRIER_LOAD
			and carrier.moved == Balance.CARRIER_LOAD, "в ящике %d, в сундуке %d, за смену %d" % [box.have(IDs.I.GLASS),
			chest_count(far, IDs.I.GLASS), carrier.moved])
	await wait_until(func() -> bool: return carrier.state == Workplace.St.WORK, 4.0)
	await _finish(carrier)
	ok("вторая ходка — остаток нехватки: в ящике восемь", box.have(IDs.I.GLASS) == 8 and chest_count(far, IDs.I.GLASS) == 2,
			"в ящике %d" % box.have(IDs.I.GLASS))
	var done: bool = await wait_until(func() -> bool:
		return carrier.state == Workplace.St.IDLE and carrier.why == Workplace.Why.DONE, 4.0)
	ok("набрано — носильщик встал: «заказ выполнен»", done and carrier.why_short() == "заказ выполнен", carrier.status_line())


func _limits() -> void:
	var box: OrderBox = _at(4) as OrderBox
	var far: Chest = _at(12) as Chest
	var carrier: WorkCarrier = box.carrier
	_order(box, 0, IDs.I.GLASS, 12)
	await wait_until(func() -> bool: return carrier.state == Workplace.St.WORK, 4.0)
	await _finish(carrier)
	ok("заказали двенадцать — принёс последние два из сундука", box.have(IDs.I.GLASS) == 10 and chest_count(far, IDs.I.GLASS) == 0)
	var short: bool = await wait_until(func() -> bool:
		return carrier.state == Workplace.St.IDLE and carrier.why == Workplace.Why.NOTHING, 4.0)
	ok("стекла в зоне больше нет — «в зоне копилки этого нет»", short
			and carrier.status_line().contains("в зоне копилки этого нет"), carrier.status_line())


func _sources() -> void:
	var box: OrderBox = _at(4) as OrderBox
	var carrier: WorkCarrier = box.carrier
	var stash: Chest = _place("Chest", 6) as Chest
	stash.stash = true
	_fill(stash, IDs.I.GLASS, 5)
	var foreign: Chest = _place("Chest", 7) as Chest
	foreign.owner_uid = _uid + 7
	_fill(foreign, IDs.I.GLASS, 5)
	var other_box: OrderBox = _place("OrderBox", 8) as OrderBox
	_fill(other_box, IDs.I.GLASS, 5)
	var beyond: Chest = _place("Chest", 16) as Chest
	_fill(beyond, IDs.I.GLASS, 5)
	carrier._plan_frame = -1000
	await wait(1.5)
	ok("сундук с замочком, чужой сундук, другой ящик заказа и сундук за краем зоны — не источники",
			carrier.state == Workplace.St.IDLE and carrier.why == Workplace.Why.NOTHING and box.have(IDs.I.GLASS) == 10
			and chest_count(stash, IDs.I.GLASS) == 5 and chest_count(foreign, IDs.I.GLASS) == 5
			and chest_count(other_box, IDs.I.GLASS) == 5 and chest_count(beyond, IDs.I.GLASS) == 5
			and not carrier.linked_pail().covers(beyond.cell), "состояние %d, причина %d" % [carrier.state, carrier.why])
	# Свой обычный сундук рядом — источник: ближний по шагам.
	var near: Chest = _place("Chest", 9) as Chest
	_fill(near, IDs.I.GLASS, 1)
	var went: bool = await wait_until(func() -> bool: return carrier.state == Workplace.St.WORK, 4.0)
	ok("свой сундук в зоне — носильщик идёт к нему", went and carrier.trip_cells == near.cell - box.cell, str(carrier.trip_cells))
	await _finish(carrier)
	ok("принёс одно — сколько было", box.have(IDs.I.GLASS) == 11 and chest_count(near, IDs.I.GLASS) == 0)
	for dx in [6, 7, 8, 9, 16]:
		remove_machine(Vector2i(_bx + dx, _row))


func _interrupted() -> void:
	var box: OrderBox = _at(4) as OrderBox
	var carrier: WorkCarrier = box.carrier
	var far: Chest = _at(12) as Chest
	_fill(far, IDs.I.GLASS, 6)
	_order(box, 0, IDs.I.GLASS, 14)
	await wait_until(func() -> bool: return carrier.state == Workplace.St.WORK, 4.0)
	# На полпути: взял три стекла — и тут ночь.
	carrier._timer = carrier._trip * 0.4
	await wait(0.3)
	ok("на полпути взял нехватку — три стекла", carrier._carry_n == 3 and chest_count(far, IDs.I.GLASS) == 3,
			"в лапах %d" % carrier._carry_n)
	var ground0: int = _ground_count(IDs.I.GLASS)
	Game.time_of_day = Balance.NIGHT_START + 0.02
	var slept: bool = await wait_until(func() -> bool: return carrier.state == Workplace.St.SLEEP, 3.0)
	ok("ночь посреди ходки: носильщик спит, стекло — на земле у ящика, обещание снято", slept
			and _ground_count(IDs.I.GLASS) == ground0 + 3 and box.wants(IDs.I.GLASS) == box.room(IDs.I.GLASS),
			"на земле %d → %d" % [ground0, _ground_count(IDs.I.GLASS)])
	Game.time_of_day = 0.2
	_clear_ground()
	await wait(0.3)


func _board_save_net() -> void:
	var box: OrderBox = _at(4) as OrderBox
	var carrier: WorkCarrier = box.carrier
	var row: Dictionary = {}
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if String(r["name"]).ends_with("· ящик заказа"):
				row = r
	ok("доска хозяйства: строка носильщика у ящика заказа", not row.is_empty(), str(row))
	var d: Dictionary = box.save_state()
	var twin: OrderBox = MachineBase.create("OrderBox") as OrderBox
	twin.load_state(d)
	ok("сохранение: носильщик и счёт за смену — с ящиком", twin.carrier.worker == carrier.worker
			and twin.carrier.moved == carrier.moved and twin.want_id[0] == IDs.I.GLASS)
	twin.free()
	var pack: PackedByteArray = box.net_state()
	var net: OrderBox = MachineBase.create("OrderBox") as OrderBox
	var used: int = net.apply_net_state(pack)
	ok("запись сети: заказ и носильщик в хвосте ящика (%d Б)" % WorkCarrier.NET_CARRIER, used == pack.size()
			and net.carrier.worker == carrier.worker and net.carrier.moved == mini(carrier.moved, 255)
			and net.carrier.state == carrier.state, "прочитано %d из %d" % [used, pack.size()])
	net.free()
	# Сняли ящик посреди ходки: что в лапах — на земле, работник ждёт новое место.
	var far: Chest = _at(12) as Chest
	_fill(far, IDs.I.GLASS, 4)
	carrier._plan_frame = -1000
	await wait_until(func() -> bool: return carrier.state == Workplace.St.WORK, 4.0)
	carrier._timer = carrier._trip * 0.4
	await wait(0.3)
	var held: int = carrier._carry_n
	var ground0: int = _ground_count(IDs.I.GLASS)
	var name_i: int = carrier.worker - 1
	box.destroy()
	await wait(0.3)
	ok("ящик сняли посреди ходки — стекло из лап на земле, работник ждёт новое место", held > 0
			and _ground_count(IDs.I.GLASS) >= ground0 + held, "в лапах было %d, на земле %d → %d (котик %d)" % [held,
			ground0, _ground_count(IDs.I.GLASS), name_i])
	_clear_ground()


func _ground_count(id: int) -> int:
	var n: int = 0
	var found: Array = []
	_collect(get_tree().root, found)
	for e in found:
		if int(e.item_id) == id:
			n += int(e.count)
	return n


func _clear_ground() -> void:
	var found: Array = []
	_collect(get_tree().root, found)
	for e in found:
		e.queue_free()


func _collect(node: Node, out: Array) -> void:
	if node is ItemEntity:
		if not node.is_queued_for_deletion():
			out.append(node)
		return
	for c in node.get_children():
		_collect(c, out)
