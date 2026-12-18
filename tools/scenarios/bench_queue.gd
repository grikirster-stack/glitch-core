extends ScenarioBase
## Очередь образцов у верстака (docs/workers.md § 3, «верстак»; аудит, § 18 «Что осталось»):
## раньше мастер делал одну вещь по образцу.
##  * окно: нажал на вещь — она встала в очередь, на клетке номер; нажал ещё раз — ушла; пятую
##    очередь не берёт и говорит, как убрать; «без образца» — очередь пуста; E с вещью в лапе
##    ставит её одну, вместо очереди;
##  * без заказов мастер делает образцы по кругу, по одной вещи; припасы кончились — стоит и
##    говорит, чего не хватает первому по очереди;
##  * заказанное в ящике заказа рядом — раньше: набрал заказ — дальше по кругу, про запас;
##  * цепочка у одного мастера: очередь «зеркало, стекло» — нет стекла на зеркало, он делает
##    стекло, потом зеркало;
##  * очередь переживает сохранение и приходит клиенту записью сети; доска хозяйства её называет.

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
	# Рецепты стекла, слитка, зеркала, призмы и сундука открыты: всё это герой уже видел.
	for id in [IDs.I.SAND, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.GLASS]:
		player.inv.mark_seen(id)
	await wait(0.3)
	await _window()
	await _round()
	await _orders_first()
	await _chain()
	_idle()
	_save_and_net()
	_board()
	_cleanup()
	finish()


func _place(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = _uid
	return m


func _at(dx: int):
	return World.machines.get(Vector2i(_bx + dx, _row))


func _bench() -> WorkBench:
	return _at(8) as WorkBench


func _chest() -> Chest:
	return _at(9) as Chest


func _queue_is(bench: WorkBench, items: Array) -> bool:
	return Array(bench.queue) == items


func _fill(chest: Chest, id: int, n: int) -> void:
	Inventory.stack_into(chest.slots, id, n)


func _empty(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)


## Вещь id в лапу (ячейка 0 хотбара); IDs.I.NONE — пустая лапа.
func _hold(id: int) -> void:
	player.inv.slots[0] = ItemStack.new(id, 3) if id != IDs.I.NONE else ItemStack.new()
	player.inv.selected = 0
	player.inv.changed.emit()


## Заказ в ячейке row ящика box: n штук id (IDs.I.NONE — снять).
func _order(box: OrderBox, row: int, id: int, n: int) -> void:
	box.want_id[row] = id
	box.want_n[row] = n
	box.queue_redraw()


## Дождаться конца вещи в работе: таймер ходки — к нулю.
func _finish(place: Workplace) -> void:
	place._timer = 0.05
	await wait(0.4)


## n ходок мастера подряд: что он делал, по порядку.
func _trips(bench: WorkBench, n: int) -> Array:
	var made: Array = []
	for k in n:
		var began: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 6.0)
		if not began:
			break
		made.append(DB.item_name(bench._make_id))
		await _finish(bench)
	return made


# ------------------------------------------------------------------ ОКНО

func _window() -> void:
	var bench: WorkBench = _place("Bench", 8) as WorkBench
	_place("Chest", 9)
	var panel: SamplePanel = UI.sample
	UI.open_sample(bench)
	await wait(0.2)
	ok("окно образца открыто", panel.visible and panel.place == bench)
	panel.pick(IDs.I.GLASS)
	ok("нажал на стекло — образец стекло, как раньше: один образец — без номера", _queue_is(bench, [IDs.I.GLASS])
			and bench.sample == IDs.I.GLASS and panel.note.contains("песок × 2") and panel.rank_of(IDs.I.GLASS) == 0, panel.note)
	panel.pick(IDs.I.COPPER_INGOT)
	ok("нажал на медный слиток — он в очереди вторым, на клетках номера 1 и 2; делает пока стекло",
			_queue_is(bench, [IDs.I.GLASS, IDs.I.COPPER_INGOT]) and panel.rank_of(IDs.I.COPPER_INGOT) == 2
			and panel.rank_of(IDs.I.GLASS) == 1 and bench.sample == IDs.I.GLASS and panel.note.contains("под номером 2"), panel.note)
	ok("строка внизу — очередь и что сейчас", panel.now_line() == "Очередь: стекло, медный слиток. Сейчас: стекло.",
			panel.now_line())
	ok("подсказка клавиш — «в очередь или из неё»", panel.keys_line().contains("в очередь или из неё"), panel.keys_line())
	panel.pick(IDs.I.GLASS)
	ok("стекло ещё раз — ушло из очереди, образец — слиток", _queue_is(bench, [IDs.I.COPPER_INGOT])
			and bench.sample == IDs.I.COPPER_INGOT and panel.note.contains("Из очереди убрано: стекло")
			and panel.rank_of(IDs.I.GLASS) == 0, panel.note)
	for id in [IDs.I.GLASS, IDs.I.MIRROR, IDs.I.PRISM]:
		panel.pick(id)
	ok("в очереди четыре вещи", bench.queue.size() == WorkBench.QUEUE, str(bench.queue))
	panel.pick(IDs.I.CHEST)
	ok("пятую не ставит — говорит, как убрать", bench.queue.size() == WorkBench.QUEUE and not bench.queue.has(IDs.I.CHEST)
			and panel.note.contains("уже 4 вещи"), panel.note)
	panel.pick(IDs.I.NONE)
	ok("«без образца» — очередь пуста, мастер ждёт", bench.queue.is_empty() and bench.sample == IDs.I.NONE
			and panel.note.contains("Очередь пуста"), panel.note)
	panel.close()
	# E с вещью в лапе — она одна, вместо очереди (как раньше: образец сразу).
	bench.sample = IDs.I.MIRROR
	bench.set_sample_by(player, IDs.I.PRISM)
	_hold(IDs.I.GLASS)
	ok("стекло в лапе — E поставит его сразу, окно не откроется", bench.quick_sample(player) and not SamplePanel.wants(bench, player))
	UI.hud.notes = []
	bench.interact(player)
	ok("E со стеклом в лапе — очередь из одного стекла, «вместо очереди»", _queue_is(bench, [IDs.I.GLASS])
			and note_has("вместо очереди"), str(bench.queue))
	_hold(IDs.I.NONE)


# ------------------------------------------------------------------ ПО КРУГУ

func _round() -> void:
	var bench: WorkBench = _bench()
	var chest: Chest = _chest()
	_fill(chest, IDs.I.SAND, 4)
	_fill(chest, IDs.I.COPPER_ORE, 4)
	bench.sample = IDs.I.GLASS
	bench.set_sample_by(player, IDs.I.COPPER_INGOT)
	bench.hire(player, 0)
	var made: Array = await _trips(bench, 4)
	var glass: String = DB.item_name(IDs.I.GLASS)
	var ingot: String = DB.item_name(IDs.I.COPPER_INGOT)
	ok("без заказов — по кругу, по одной вещи: стекло, слиток, стекло, слиток", made == [glass, ingot, glass, ingot]
			and chest_count(chest, IDs.I.GLASS) == 2 and chest_count(chest, IDs.I.COPPER_INGOT) == 2, str(made))
	var stood: bool = await wait_until(func() -> bool:
		return bench.state == Workplace.St.IDLE and bench.why == Workplace.Why.NOTHING, 4.0)
	ok("припасы кончились — стоит и говорит о первом по очереди: стеклу не хватает песка", stood
			and bench.sample == IDs.I.GLASS and bench.missing == IDs.I.SAND, bench.status_line())


# ------------------------------------------------------------------ ЗАКАЗ РАНЬШЕ

func _orders_first() -> void:
	var bench: WorkBench = _bench()
	var chest: Chest = _chest()
	_empty(chest)
	var box: OrderBox = _place("OrderBox", 5) as OrderBox
	_order(box, 0, IDs.I.COPPER_INGOT, 2)
	_fill(chest, IDs.I.SAND, 4)
	_fill(chest, IDs.I.COPPER_ORE, 4)
	ok("слиток заказан в ящике рядом — мастер видит заказ", bench.orders_left(IDs.I.COPPER_INGOT) == 2
			and bench.orders_left(IDs.I.GLASS) == -1)
	var made: Array = await _trips(bench, 3)
	var glass: String = DB.item_name(IDs.I.GLASS)
	var ingot: String = DB.item_name(IDs.I.COPPER_INGOT)
	ok("заказанное — раньше: два слитка в ящик заказа, потом стекло про запас", made == [ingot, ingot, glass]
			and box.have(IDs.I.COPPER_INGOT) == 2 and chest_count(chest, IDs.I.GLASS) == 1, str(made))
	ok("заказ набран, а стекло — без заказа: мастер не «выполнил заказ», а работает дальше", not bench.order_done())
	_order(box, 0, IDs.I.NONE, 0)
	_empty(box)


# ------------------------------------------------------------------ ЦЕПОЧКА

func _chain() -> void:
	var bench: WorkBench = _bench()
	var chest: Chest = _chest()
	await wait_until(func() -> bool: return bench.state == Workplace.St.IDLE, 6.0)
	_empty(chest)
	bench.sample = IDs.I.MIRROR
	bench.set_sample_by(player, IDs.I.GLASS)
	_fill(chest, IDs.I.SAND, 4)
	_fill(chest, IDs.I.COPPER_INGOT, 4)
	var made: Array = await _trips(bench, 4)
	var glass: String = DB.item_name(IDs.I.GLASS)
	var mirror: String = DB.item_name(IDs.I.MIRROR)
	ok("цепочка у одного мастера: стекла на зеркало нет — делает стекло, потом зеркало", made == [glass, mirror, glass, mirror]
			and chest_count(chest, IDs.I.MIRROR) == 2 and chest_count(chest, IDs.I.GLASS) == 0
			and chest_count(chest, IDs.I.SAND) == 0 and chest_count(chest, IDs.I.COPPER_INGOT) == 0, str(made))


func _idle() -> void:
	var bench: WorkBench = _bench()
	var w: int = bench.work_why()
	ok("всё кончилось — говорит о первом по очереди: зеркалу не хватает медного слитка", w == Workplace.Why.NOTHING
			and bench.sample == IDs.I.MIRROR and bench.missing == IDs.I.COPPER_INGOT, "%s | %s" % [DB.item_name(bench.sample),
			DB.item_name(bench.missing)])


# ------------------------------------------------------------------ СОХРАНЕНИЕ, СЕТЬ, ДОСКА

func _save_and_net() -> void:
	var bench: WorkBench = _bench()
	var d: Dictionary = bench.save_state()
	var loaded: WorkBench = WorkBench.new()
	loaded.load_state(d)
	ok("очередь переживает сохранение", Array(loaded.queue) == [IDs.I.MIRROR, IDs.I.GLASS] and loaded.sample == bench.sample,
			str(loaded.queue))
	d.erase("queue")
	loaded.load_state(d)
	ok("старое сохранение (только образец) — очередь из него одного", Array(loaded.queue) == [bench.sample])
	loaded.free()
	var wire: PackedByteArray = bench.net_state()
	var view: WorkBench = WorkBench.new()
	var used: int = view.apply_net_state(wire)
	ok("запись сети несёт очередь: клиент видит её, нынешний образец и номер вещи", used == wire.size()
			and Array(view.queue) == [IDs.I.MIRROR, IDs.I.GLASS] and view.sample == bench.sample and view.sample_rank(IDs.I.GLASS) == 2,
			"прочитано %d из %d, очередь %s" % [used, wire.size(), str(view.queue)])
	view.free()


func _board() -> void:
	var bench: WorkBench = _bench()
	var master: int = bench.worker
	bench.worker = 0
	var text: String = ""
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) != "РАБОТНИКИ":
			continue
		for r in s["rows"]:
			if String(r["name"]) == "Верстак":
				text = String(r.get("text", ""))
	ok("доска хозяйства называет очередь свободного верстака: «образец — зеркало, стекло»", text.begins_with("образец — зеркало, стекло"),
			text)
	bench.worker = master


func _cleanup() -> void:
	for dx in [5, 8, 9]:
		var m = _at(dx)
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			World.machines.erase(m.cell)
			m.queue_free()
	Game.workers_waiting.erase(_uid)
	Game.farm.clear()
	_hold(IDs.I.NONE)
	Game.fish_in_scenario = true
