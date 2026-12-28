extends ScenarioBase
## Таблички построек лесенкой (стенд завода, docs/playtest-farm-factory-2026-12.md, находка 12:
## «в плотном заводе имена пяти червей и счётчики ящиков стоят в одной строке»; MachinePlates):
##  * одинокий ящик заказа — табличка на своём месте;
##  * ящики вплотную — лесенка: второй над первым, третий над вторым, четвёртый уже не задевает
##    первого и встаёт на место; поднятые таблички не задевают ничьих;
##  * образец верстака и счёт ящика рядом — врозь; тележка с образцом — тоже;
##  * пять нор вплотную, черви дома — имена врозь; червь ушёл в рейс — его имени нет, и сосед
##    опускается;
##  * сосед слева снял заказ — табличка опускается на место;
##  * клавиша «E» встаёт над поднятой табличкой;
##  * облачко помятой налётом постройки — в той же лесенке и ни имени, ни счёта не закрывает;
##  * значок постройки в рюкзаке и на панели — без таблички.

var _row: int = 0
var _bx: int = 0
var _placed: Array = []
var _fish_was: bool = false


func run() -> void:
	_fish_was = Game.fish_in_scenario
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_row = stand_in_corridor(1) - 6
	_bx = World.beacon_cell.x - 14
	clear_box(Vector2i(_bx - 1, _row - 4), 34, 6)
	await wait(0.3)
	_boxes()
	_bench_and_cart()
	_floors()
	_burrows()
	_icon()
	_cleanup()
	finish()


func _place(kind: String, dx: int, dy: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row + dy), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	if m != null:
		_placed.append(m)
	return m


func _box(dx: int, id: int, n: int) -> OrderBox:
	var box: OrderBox = _place("OrderBox", dx) as OrderBox
	if box != null:
		box.set_process(false)   # без мастеров рядом: ящик не дописывает строки сам
		box.want_id[0] = id
		box.want_n[0] = n
	return box


## Поднятая табличка постройки m в px мира.
func _lifted(m: MachineBase) -> Rect2:
	var r: Rect2 = m.plate_now()
	return Rect2(r.position + m.global_position - Vector2(0.0, MachinePlates.lift(m)), r.size)


## Пары построек, чьи поднятые таблички задевают друг друга.
func _overlaps(list: Array) -> Array:
	var out: Array = []
	for i in list.size():
		for j in range(i + 1, list.size()):
			var a: MachineBase = list[i]
			var b: MachineBase = list[j]
			if not a.plate_now().has_area() or not b.plate_now().has_area():
				continue
			if _lifted(a).intersects(_lifted(b)):
				out.append("%s@%d ↔ %s@%d" % [a.kind, a.cell.x - _bx, b.kind, b.cell.x - _bx])
	return out


func _levels(list: Array) -> Array:
	var out: Array = []
	for m in list:
		out.append(MachinePlates.level(m))
	return out


# ------------------------------------------------------------------ ЯЩИКИ ЗАКАЗА

func _boxes() -> void:
	var lone: OrderBox = _box(0, IDs.I.COAL, 30)
	ok("одинокий ящик заказа — табличка на своём месте", lone != null and lone.plate_rect().has_area()
			and MachinePlates.level(lone) == 0 and lone.mark_lift() == 15.0, str(lone.plate_rect() if lone != null else Rect2()))
	var row: Array = []
	for k in 4:
		row.append(_box(4 + k, [IDs.I.LOG, IDs.I.STONE, IDs.I.GLASS, IDs.I.SAND][k], 30))
	var lv: Array = _levels(row)
	ok("четыре ящика вплотную — лесенка 0, 1, 2, а четвёртый первого не задевает и встаёт на место",
			lv == [0, 1, 2, 0], "уровни %s, ширина таблички %.0f px" % [str(lv), (row[0] as OrderBox).plate_rect().size.x])
	ok("поднятые таблички ящиков не задевают ничьих", _overlaps(row + [lone]).is_empty(), str(_overlaps(row + [lone])))
	ok("клавиша «E» — над поднятой табличкой", (row[2] as OrderBox).mark_lift() == 15.0 + 2.0 * MachinePlates.step((row[2] as OrderBox).plate_rect()),
			"%.0f" % (row[2] as OrderBox).mark_lift())
	# Сосед слева снял заказ — его таблички нет, второй опускается на место, третий — на ступеньку.
	(row[0] as OrderBox).want_id[0] = IDs.I.NONE
	await_frame()
	ok("сосед слева снял заказ — таблички опускаются: второй на место, третий и четвёртый над ним", _levels(row).slice(1) == [0, 1, 2]
			and not (row[0] as OrderBox).plate_rect().has_area(), str(_levels(row)))
	(row[0] as OrderBox).want_id[0] = IDs.I.LOG
	await_frame()
	# Ящик через клетку: таблички шире клетки — всё равно лесенкой.
	var gap: OrderBox = _box(10, IDs.I.APPLE, 120)
	var gap2: OrderBox = _box(12, IDs.I.CHERRY, 120)
	ok("ящики через клетку с широкими табличками — тоже врозь", _overlaps([gap, gap2]).is_empty()
			and MachinePlates.level(gap2) != MachinePlates.level(gap), str(_levels([gap, gap2])))
	# Двух помяли тени: их облачка — в той же лесенке, счёт соседей виден.
	for m: OrderBox in [row[1], row[2]]:
		m.raid_stop()
	await_frame()
	ok("помятые ящики — под облачками, и счёт соседей виден", (row[1] as OrderBox).plate_now() == MachineBase.MEND_PLATE
			and _overlaps(row).is_empty(), "уровни %s: %s" % [str(_levels(row)), str(_overlaps(row))])
	for m: OrderBox in [row[1], row[2]]:
		m.raid_restart()
	await_frame()


## Уровни считаются заново в каждом кадре: сменился кадр — новые таблички в счёте.
func await_frame() -> void:
	MachinePlates._frame = -1


# ------------------------------------------------------------------ ВЕРСТАК И ТЕЛЕЖКА

func _bench_and_cart() -> void:
	var bench: WorkBench = _place("Bench", 15) as WorkBench
	var box: OrderBox = _box(16, IDs.I.GLASS, 20)
	if bench == null or box == null:
		ok("верстак и ящик встали", false)
		return
	bench.set_process(false)
	bench.sample = IDs.I.GLASS
	await_frame()
	ok("образец верстака и счёт ящика рядом — врозь: ящик над образцом", MachinePlates.level(bench) == 0
			and MachinePlates.level(box) == 1 and _overlaps([bench, box]).is_empty(), str(_levels([bench, box])))
	ok("клавиша «E» верстака — над его табличкой", bench.mark_lift() == 14.0)
	var cart: WorkCart = _place("Cart", 18) as WorkCart
	if cart == null:
		ok("тележка встала", false)
		return
	cart.set_process(false)
	cart.only = IDs.I.COAL
	var box2: OrderBox = _box(19, IDs.I.COAL, 40)
	await_frame()
	ok("тележка с образцом и ящик рядом — врозь", cart.plate_rect().has_area() and _overlaps([cart, box2]).is_empty()
			and MachinePlates.level(box2) == 1, str(_levels([cart, box2])))
	cart.only = IDs.I.NONE
	await_frame()
	ok("у тележки без образца таблички нет — ящик на месте", not cart.plate_rect().has_area() and MachinePlates.level(box2) == 0)


# ------------------------------------------------------------------ ЭТАЖОМ ВЫШЕ

## Три ящика вплотную, а над третьим, тремя клетками выше, — верстак с образцом. Третьему ящику
## подняться на вторую ступеньку значит закрыть край верстака; лечь на табличку первого ящика —
## хуже: её не прочтёт никто.
func _floors() -> void:
	var lower: Array = []
	for k in 3:
		lower.append(_box(28 + k, [IDs.I.COAL, IDs.I.LOG, IDs.I.STONE][k], 30))
	var bench: WorkBench = _place("Bench", 30, -3) as WorkBench
	if bench == null or lower.has(null):
		ok("ящики и верстак этажом выше встали", false)
		return
	bench.set_process(false)
	bench.sample = IDs.I.GLASS
	await_frame()
	ok("этажом выше верстак: таблички ящиков не ложатся ни друг на друга, ни на его табличку",
			_overlaps(lower + [bench]).is_empty() and MachinePlates.level(bench) == 0, "уровни %s" % str(_levels(lower)))
	for m in lower + [bench]:
		remove_machine((m as MachineBase).cell)
		_placed.erase(m)
	await_frame()


# ------------------------------------------------------------------ НОРЫ ЧЕРВЕЙ

func _burrows() -> void:
	var holes: Array = []
	for k in 5:
		var b: WormBurrow = _place("WormBurrow", 22 + k) as WormBurrow
		if b == null:
			ok("нора встала", false)
			return
		b.set_process(false)
		b.adopt(player, k)
		b.state = WormBurrow.St.HOME
		holes.append(b)
	await_frame()
	var names: Array = []
	for b in holes:
		names.append((b as WormBurrow).worm_name())
	var lv: Array = _levels(holes)
	ok("пять нор вплотную, черви дома: имена %s — врозь, лесенкой %s" % [", ".join(names), str(lv)],
			_overlaps(holes).is_empty() and lv[0] == 0 and lv[1] > 0, str(_overlaps(holes)))
	# Второй червь ушёл в рейс: его имени нет — третий может опуститься.
	(holes[1] as WormBurrow).state = WormBurrow.St.AWAY
	await_frame()
	ok("червь ушёл в рейс — его имени нет, соседи врозь и ниже", not (holes[1] as WormBurrow).plate_rect().has_area()
			and _overlaps(holes).is_empty() and MachinePlates.level(holes[2]) <= int(lv[2]), str(_levels(holes)))


# ------------------------------------------------------------------ ЗНАЧОК

func _icon() -> void:
	var icon: OrderBox = MachineBase.create("OrderBox") as OrderBox
	icon.set_meta("icon", true)
	icon.want_id[0] = IDs.I.COAL
	icon.want_n[0] = 5
	ok("значок ящика в рюкзаке — без таблички", not icon.plate_rect().has_area())
	icon.free()


func _cleanup() -> void:
	for m in _placed:
		if m != null and is_instance_valid(m):
			if m is WormBurrow:
				(m as WormBurrow).has_worm = false
			remove_machine((m as MachineBase).cell)
	Game.fish_in_scenario = _fish_was
