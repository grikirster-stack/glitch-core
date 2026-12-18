extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_order_box (docs/workers.md § 3, ADR-007): ящик заказа героя клиента.
##
## Заказы и ячейки считает хост. Хост ставит клиенту ящик заказа, верстак с образцом «стекло»
## и сундук с песком и даёт ему стекло. Клиент открывает ящик по E, берёт стекло в лапу и
## кладёт в ячейку ряда «что держать» — у хоста заказ, стекло остаётся у клиента; кнопкой «−»
## убавляет число. Пустой лапой — вещь из списка поверх окна ящика (#1362): заказ в последней
## ячейке у хоста, второй тап — «убрать заказ». Хост нанимает мастера: тот делает стекло под
## заказ и встаёт. Клиент видит
## над ящиком, сколько лежит (ячейки закрытого сундука ему не идут — только запись сети),
## «заказ выполнен» у мастера и раздел «Заказы» на доске хозяйства. Потом клиент кнопкой «+»
## в окне ящика запроса ставит число «сколько держать». Носильщик (ADR-007, этап 2): заказ
## вырос — хост нанимает носильщика ящика, тот идёт к сундуку зоны копилки; клиент видит его в
## пути и принесённое — записью сети ящика.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "ordered", "stepped", "made", "seen", "kept", "walking", "walk_seen", "carried", "done"]


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	Game.farm.clear()
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var box_c: Vector2i = spot + Vector2i(1, 0)
	var bench_c: Vector2i = spot + Vector2i(3, 0)
	var chest_c: Vector2i = spot + Vector2i(4, 0)
	var worm_c: Vector2i = spot + Vector2i(-2, 0)
	for pair in [["OrderBox", box_c], ["Bench", bench_c], ["Chest", chest_c], ["RequestBox", worm_c]]:
		MachineBase.place_machine(String(pair[0]), pair[1])
	var box: OrderBox = World.machines.get(box_c) as OrderBox
	var bench: WorkBench = World.machines.get(bench_c) as WorkBench
	var chest: Chest = World.machines.get(chest_c) as Chest
	var worm_box: RequestBox = World.machines.get(worm_c) as RequestBox
	box.owner_uid = WormPets.uid_of(p0)
	chest.owner_uid = WormPets.uid_of(p0)
	worm_box.owner_uid = WormPets.uid_of(p0)
	bench.stamp(p0)
	bench.sample = IDs.I.GLASS
	for s in p0.inv.slots:
		s.take(s.count)
	p0.inv.add(IDs.I.GLASS, 2)
	share_put("plan", {"box": [box_c.x, box_c.y], "bench": [bench_c.x, bench_c.y], "worm": [worm_c.x, worm_c.y]})
	await barrier("plan")

	# --- Клиент заказывает стекло образцом из лапы.
	await barrier("ordered", -1, 40.0)
	ok("хост: клиент положил стекло в ячейку ряда — заказ стекла, стекло осталось у него",
			box.target(IDs.I.GLASS) == OrderBox.DEFAULT_COUNT and p0.inv.count_of(IDs.I.GLASS) == 2 and box.is_empty(),
			"заказано %d, стекла у клиента %d" % [box.target(IDs.I.GLASS), p0.inv.count_of(IDs.I.GLASS)])
	await barrier("stepped", -1, 40.0)
	var own: int = 0
	for k in OrderBox.ROWS:
		if box.own_row(k):
			own += 1
	ok("хост: клиент дважды нажал «−» — держать 6; заказ из списка он поставил и убрал — своих заказов один",
			box.target(IDs.I.GLASS) == 6 and own == 1, "%d, своих заказов %d" % [box.target(IDs.I.GLASS), own])

	# --- Мастер делает под заказ: четыре стекла уже лежат, двух не хватает.
	Inventory.stack_into(box.slots, IDs.I.GLASS, 4)
	Inventory.stack_into(chest.slots, IDs.I.SAND, 10)
	bench.hire(p0, 0)
	for k in 2:
		await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, WAIT)
		bench._timer = 0.05
		await wait(0.4)
	var stood: bool = await wait_until(func() -> bool: return bench.why == Workplace.Why.DONE, WAIT)
	ok("хост: мастер сделал два стекла в ящик заказа и встал — заказ выполнен, песок цел", stood
			and box.have(IDs.I.GLASS) == 6 and WorkBench._count_in(chest, IDs.I.SAND) == 6 and bench.moved == 2,
			"в ящике %d, песка %d" % [box.have(IDs.I.GLASS), WorkBench._count_in(chest, IDs.I.SAND)])
	await barrier("made")
	await barrier("seen", -1, 40.0)

	# --- Число у ящика запроса.
	await barrier("kept", -1, 40.0)
	ok("хост: клиент нажал «+» в окне ящика запроса — держать до 10 каждого", worm_box.keep == 10, "%d" % worm_box.keep)

	# --- Носильщик: заказ вырос до 10, нехватку несёт из сундука зоны копилки.
	var pail_c: Vector2i = spot + Vector2i(-1, 0)
	var far_c: Vector2i = spot + Vector2i(6, 0)
	MachineBase.place_machine("Pail", pail_c)
	MachineBase.place_machine("Chest", far_c)
	var pail = World.machines.get(pail_c)
	var far: Chest = World.machines.get(far_c) as Chest
	if pail != null and pail.has_method("stamp"):
		pail.stamp(p0)
	far.owner_uid = WormPets.uid_of(p0)
	Inventory.stack_into(far.slots, IDs.I.GLASS, 8)
	bench.sample = IDs.I.NONE   # стекло под заказ теперь несут, а не делают
	box.want_n[box.row_of(IDs.I.GLASS)] = 10
	var carrier: WorkCarrier = box.carrier
	carrier.hire(p0, 3)
	var went: bool = await wait_until(func() -> bool: return carrier.state == Workplace.St.WORK, WAIT)
	ok("хост: носильщик ящика клиента пошёл к сундуку зоны копилки", went and carrier.trip_cells == far_c - box_c,
			str(carrier.trip_cells))
	share_put("carry", {"far": [far_c.x, far_c.y]})
	await barrier("walking")
	await barrier("walk_seen", -1, 40.0)
	carrier._timer = 0.05
	var brought: bool = await wait_until(func() -> bool: return box.have(IDs.I.GLASS) == 10, WAIT)
	ok("хост: носильщик принёс четыре стекла — в ящике десять", brought and carrier.moved == 4
			and WorkBench._count_in(far, IDs.I.GLASS) == 4, "в ящике %d" % box.have(IDs.I.GLASS))
	await barrier("carried")
	await barrier("done", -1, 40.0)
	Game.farm.clear()
	share_clear(["plan"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("box"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var box_c: Vector2i = Vector2i(int(plan["box"][0]), int(plan["box"][1]))
	var bench_c: Vector2i = Vector2i(int(plan["bench"][0]), int(plan["bench"][1]))
	var worm_c: Vector2i = Vector2i(int(plan["worm"][0]), int(plan["worm"][1]))
	var arrived: Callable = func() -> bool:
		return World.machines.get(box_c) is OrderBox and World.machines.get(bench_c) is WorkBench and World.machines.get(worm_c) is RequestBox
	ok("c0: ящик заказа, верстак и ящик запроса пришли клиенту", await wait_until(arrived, WAIT))
	var box: OrderBox = World.machines.get(box_c) as OrderBox
	var bench: WorkBench = World.machines.get(bench_c) as WorkBench
	var worm_box: RequestBox = World.machines.get(worm_c) as RequestBox
	if box == null or bench == null or worm_box == null:
		await _skip(BARS.slice(1))
		finish()
		return
	var panel: InventoryPanel = UI.panel
	player.invuln = 1.0e9
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.GLASS) == 2 and box.mine(player), WAIT)
	ok("c0: стекло с хоста в рюкзаке, ящик заказа — свой", got)
	select_empty_slot()
	aim(World.cell_to_world(box_c))
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — выбрать заказ"), 4.0)
	ok("c0: у пустого ящика заказа подсказка зовёт выбрать заказ", hinted, "«%s»" % UI.hud.hint_text)
	ok("c0: E открывает окно ящика заказа (CHEST с хоста)", await _open(panel, box) and panel._orders_on())

	# --- Заказ образцом из лапы: рука клиента — окно, хосту идёт номер ячейки рюкзака.
	var slot: int = -1
	for k in player.inv.size:
		if int(player.inv.slots[k].id) == IDs.I.GLASS:
			slot = k
			break
	panel._click(panel._inv_slot_rect(slot).get_center(), false)
	ok("c0: стекло в лапе (рука — окно: стопка в своей ячейке)", panel.held.id == IDs.I.GLASS and panel.held.count == 2 and slot >= 0)
	panel._click(panel._order_rect(0).get_center(), false)
	var ordered: bool = await wait_until(func() -> bool: return box.target(IDs.I.GLASS) == OrderBox.DEFAULT_COUNT, WAIT)
	ok("c0: заказ пришёл с хоста записью сети, окно говорит, что заказано", ordered
			and panel.last_feedback.begins_with("Заказ: стекло × %d" % OrderBox.DEFAULT_COUNT) and panel.held.count == 2,
			panel.last_feedback)
	panel._click(panel._inv_slot_rect(slot).get_center(), false)
	ok("c0: стекло из лапы вернулось в рюкзак", panel.held.is_empty() and player.inv.count_of(IDs.I.GLASS) == 2)
	await barrier("ordered")

	# --- Кнопка «−»: число меняет хост.
	panel._click(panel._num_rect(0).get_center(), false)
	await wait_until(func() -> bool: return box.target(IDs.I.GLASS) == 8, WAIT)
	panel._click(panel._num_rect(0).get_center(), false)
	var six: bool = await wait_until(func() -> bool: return box.target(IDs.I.GLASS) == 6, WAIT)
	ok("c0: дважды «−» — держать 6, окно повторяет ответ хоста", six and panel.last_feedback == "Заказ: стекло × 6.", panel.last_feedback)

	# --- Вещь заказа из списка (#1362): пустая лапа, тап по пустой ячейке — список поверх окна.
	# Последняя ячейка: во второй ящик может сам дописать песок — припас стекольщику рядом.
	var list_row: int = OrderBox.ROWS - 1
	panel._click(panel._order_rect(list_row).get_center(), false)
	var list: SamplePanel = UI.sample
	var pick: int = IDs.I.NONE
	for id in list.choices():
		if int(id) != IDs.I.GLASS and int(id) != IDs.I.SAND and box.row_of(int(id)) < 0 and player.inv.has_seen(int(id)):
			pick = int(id)
			break
	ok("c0: пустая лапа, пустая ячейка — список вещей поверх окна ящика, в нём то, что держал", list.over_panel()
			and panel.visible and pick != IDs.I.NONE, "%d вещей" % list.choices().size())
	var at: int = list.choices().find(pick)
	while at >= 0 and not list.cell_rect(at).has_area() and list.scroll < list.max_scroll():
		list.scroll_by(1)
	if at >= 0:
		list.click(list.cell_rect(at).get_center())
	var listed: bool = await wait_until(func() -> bool: return box.row_of(pick) == list_row and box.target(pick) == OrderBox.DEFAULT_COUNT, WAIT)
	ok("c0: выбрал вещь из списка — заказ в последней ячейке пришёл с хоста, окно ящика открыто", listed and not list.visible
			and panel.visible and panel.last_feedback.begins_with("Заказ: "), panel.last_feedback)
	panel._click(panel._order_rect(list_row).get_center(), false)
	ok("c0: второй тап по выбранной ячейке — список с «убрать заказ»", list.over_panel()
			and int(list.choices()[0]) == IDs.I.NONE)
	list.click(list.cell_rect(0).get_center())
	ok("c0: «убрать заказ» — у хоста заказ снят, стекло на месте", await wait_until(func() -> bool: return box.row_of(pick) < 0, WAIT)
			and box.target(IDs.I.GLASS) == 6 and panel.last_feedback.begins_with("Заказ снят"), panel.last_feedback)
	panel.close()
	await barrier("stepped")

	# --- Мастер сделал под заказ: клиент видит это, не открывая ящик.
	await barrier("made", -1, 40.0)
	var seen: bool = await wait_until(func() -> bool:
		return box.have(IDs.I.GLASS) == 6 and box.done() and bench.why == Workplace.Why.DONE, WAIT)
	ok("c0: сколько лежит в закрытом ящике заказа, клиент знает из записи сети: 6 из 6", seen and box.chest_hint() == "[E] — заказ · стекло 6/6",
			"%s, у мастера причина %d" % [box.chest_hint(), bench.why])
	ok("c0: мастер встал — «заказ выполнен» над ним и в подсказке верстака", bench.why_short() == "заказ выполнен"
			and bench.logic_hint() == "[E] — %s ждёт: заказ выполнен" % bench.worker_name(), bench.logic_hint())
	var row: Dictionary = _order_row("Стекло")
	ok("c0: доска хозяйства — раздел «Заказы»: стекло набрано, 6 из 6", String(row.get("text", "")) == "заказ набран"
			and String(row.get("num", "")) == "6 из 6" and int(row.get("mark", -1)) == FarmBoard.Mark.OK, str(row))
	await barrier("seen")

	# --- Число у ящика запроса: кнопка «+» в его окне.
	aim(World.cell_to_world(worm_c))
	await wait(0.3)
	var worm_open: bool = await _open(panel, worm_box)
	panel._click(panel._num_rect(1).get_center(), false)
	var kept: bool = await wait_until(func() -> bool: return worm_box.keep == 10, WAIT)
	ok("c0: «+» в окне ящика запроса — число приходит с хоста, подпись ряда его называет", worm_open and kept
			and worm_box.keep_text() == "до 10 каждого" and panel.last_feedback.contains("меньше 10"), panel.last_feedback)
	panel.close()
	clear_input()
	await barrier("kept")

	# --- Носильщик: в пути и принесённое — записью сети ящика.
	await barrier("walking")
	var carry = share_get("carry")
	var far_c: Vector2i = Vector2i(int(carry["far"][0]), int(carry["far"][1])) if carry is Dictionary else Vector2i.ZERO
	var carrier: WorkCarrier = box.carrier
	ok("c0: у ящика — носильщик, идёт к сундуку зоны копилки", await wait_until(func() -> bool:
		return carrier.worker > 0 and carrier.state == Workplace.St.WORK and carrier.trip_cells == far_c - box_c, WAIT),
			"работник %d, состояние %d, цель %s" % [carrier.worker, carrier.state, str(carrier.trip_cells)])
	await barrier("walk_seen")
	await barrier("carried")
	ok("c0: носильщик принёс — в ящике десять, у него счёт за смену", await wait_until(func() -> bool:
		return box.have(IDs.I.GLASS) == 10 and carrier.moved == 4, WAIT), "в ящике %d, принёс %d" % [box.have(IDs.I.GLASS), carrier.moved])
	await barrier("done")
	finish()


## E у сундука под курсором: окно открывает хост.
func _open(panel: InventoryPanel, chest: Chest) -> bool:
	hold(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return panel.visible and panel.chest == chest, WAIT)
	release(KEY_E)
	await wait(0.2)
	return opened


func _order_row(name: String) -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) != "ЗАКАЗЫ":
			continue
		for r in s["rows"]:
			if String(r["name"]) == name:
				return r
	return {}
