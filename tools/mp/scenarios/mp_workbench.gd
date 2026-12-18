extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_workbench (docs/workers.md § 3, этап 6 хозяйства): верстак героя клиента.
##
## Верстак считает хост. Хост ставит клиенту верстак с сундуком и даёт ему стекло. Клиент
## показывает образец — E со стеклом в лапе: у хоста образец меняется, клиент видит его по
## записи сети. Окно образца (ADR-007, этап 0): E с пустой лапой открывает его у клиента,
## «без образца» и стекло из списка ставит хост (InvOp.NEURON), ответ — в окне клиента; призма
## из списка встаёт в очередь образцов вторым номером (очередь приходит клиенту записью сети),
## ещё раз — уходит.
## Хост нанимает мастера: в сундуке пусто — клиент видит, какого припаса не
## хватает (подсказка и доска хозяйства); хост кладёт песок — мастер делает стекло, клиент
## видит счёт за смену.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "sampled", "unsampled", "window", "short", "seen_short", "made", "done"]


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
	var bench_c: Vector2i = spot + Vector2i(1, 0)
	var chest_c: Vector2i = spot + Vector2i(2, 0)
	MachineBase.place_machine("Bench", bench_c)
	MachineBase.place_machine("Chest", chest_c)
	var bench: WorkBench = World.machines.get(bench_c) as WorkBench
	var chest: Chest = World.machines.get(chest_c) as Chest
	bench.stamp(p0)
	for id in [IDs.I.SAND, IDs.I.GLASS]:
		p0.inv.mark_seen(id)
	for s in p0.inv.slots:
		s.take(s.count)
	p0.inv.add(IDs.I.GLASS, 1)
	share_put("plan", {"bench": [bench_c.x, bench_c.y]})
	await barrier("plan")

	# --- Клиент показывает образец.
	await barrier("sampled", -1, 40.0)
	ok("хост: E клиента со стеклом в лапе — образец стекло, стекло осталось у него", bench.sample == IDs.I.GLASS
			and p0.inv.count_of(IDs.I.GLASS) == 1, DB.item_name(bench.sample))

	# --- Окно образца у клиента: выбор ставит хост.
	await barrier("unsampled", -1, 40.0)
	ok("хост: «без образца» из окна клиента — образец снят", bench.sample == IDs.I.NONE, DB.item_name(bench.sample))
	await barrier("window", -1, 40.0)
	ok("хост: стекло из окна клиента — образец снова стекло, призма побыла в очереди и ушла", bench.sample == IDs.I.GLASS
			and Array(bench.queue) == [IDs.I.GLASS], "%s, очередь %s" % [DB.item_name(bench.sample), str(bench.queue)])

	# --- Мастер без припасов.
	bench.hire(p0, 0)
	var short: bool = await wait_until(func() -> bool: return bench.why == Workplace.Why.NOTHING, WAIT)
	ok("хост: мастеру не хватает песка", short and bench.missing == IDs.I.SAND)
	await barrier("short")
	await barrier("seen_short", -1, 40.0)

	# --- Песок в сундуке: мастер делает стекло.
	chest.receive_item(IDs.I.SAND, 2)
	var went: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, WAIT)
	bench._timer = 0.05
	var made: bool = await wait_until(func() -> bool: return bench.moved == 1, WAIT)
	ok("хост: мастер сделал стекло из песка клиента", went and made and WorkBench._count_in(chest, IDs.I.GLASS) == 1
			and WorkBench._count_in(chest, IDs.I.SAND) == 0)
	await barrier("made")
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
	if not (plan is Dictionary) or not (plan as Dictionary).has("bench"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var bench_c: Vector2i = Vector2i(int(plan["bench"][0]), int(plan["bench"][1]))
	ok("c0: верстак пришёл клиенту", await wait_until(func() -> bool: return World.machines.get(bench_c) is WorkBench, WAIT))
	var bench: WorkBench = World.machines.get(bench_c) as WorkBench
	if bench == null:
		await _skip(BARS.slice(1))
		finish()
		return
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.GLASS) == 1 and bench.mine(player), WAIT)
	for k in player.inv.hotbar_size:
		if int(player.inv.slots[k].id) == IDs.I.GLASS:
			player.inv.selected = k
	aim(World.cell_to_world(bench_c))
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — образец: стекло"), 4.0)
	ok("c0: стекло в лапе у своего верстака — подсказка зовёт показать образец", got and hinted, "«%s»" % UI.hud.hint_text)
	await _press_e()
	var sampled: bool = await wait_until(func() -> bool: return bench.sample == IDs.I.GLASS, WAIT)
	ok("c0: образец пришёл с хоста, хозяину сказано, что нужно", sampled and note_has("Образец — Стекло")
			and note_has("песок × 2"))
	await barrier("sampled")

	# --- Окно образца: E с пустой лапой, «без образца», потом стекло из списка.
	select_empty_slot()
	aim(World.cell_to_world(bench_c))
	await wait(0.3)
	var panel: SamplePanel = UI.sample
	await _press_e()
	ok("c0: E с пустой лапой у своего верстака — окно образца", await wait_until(func() -> bool:
		return panel.visible and panel.place == bench, WAIT))
	panel.click(panel.cell_rect(0).get_center())
	var cleared: bool = await wait_until(func() -> bool:
		return bench.sample == IDs.I.NONE and panel.note.contains("Образец снят"), WAIT)
	ok("c0: «без образца» — хост снял образец, ответ в окне клиента", cleared, panel.note)
	await barrier("unsampled")
	var gi: int = panel.choices().find(IDs.I.GLASS)
	panel.scroll = 0
	while gi >= 0 and not panel.cell_rect(gi).has_area() and panel.scroll < panel.max_scroll():
		panel.scroll_by(1)
	if gi >= 0:
		panel.click(panel.cell_rect(gi).get_center())
	var back: bool = await wait_until(func() -> bool:
		return bench.sample == IDs.I.GLASS and panel.note.contains("песок × 2"), WAIT)
	ok("c0: стекло из списка — образец снова стекло, сказано, что нужно мастеру", gi > 0 and back, panel.note)
	# Очередь образцов: призма встаёт вторым номером, ещё раз — уходит.
	var pi: int = panel.choices().find(IDs.I.PRISM)
	panel.scroll = 0
	while pi >= 0 and not panel.cell_rect(pi).has_area() and panel.scroll < panel.max_scroll():
		panel.scroll_by(1)
	if pi >= 0:
		panel.click(panel.cell_rect(pi).get_center())
	var queued: bool = await wait_until(func() -> bool:
		return Array(bench.queue) == [IDs.I.GLASS, IDs.I.PRISM] and panel.rank_of(IDs.I.PRISM) == 2 \
				and panel.note.contains("под номером 2"), WAIT)
	ok("c0: призма из списка — в очереди вторым номером: очередь пришла записью сети, номер на клетке", pi > 0 and queued,
			"%s | %s" % [str(bench.queue), panel.note])
	if pi >= 0:
		panel.click(panel.cell_rect(pi).get_center())
	var unqueued: bool = await wait_until(func() -> bool:
		return Array(bench.queue) == [IDs.I.GLASS] and panel.note.contains("Из очереди убрано"), WAIT)
	ok("c0: призма ещё раз — ушла из очереди", unqueued, "%s | %s" % [str(bench.queue), panel.note])
	key_event(KEY_ESCAPE)
	await wait(0.15)
	var esc_up: InputEventKey = InputEventKey.new()
	esc_up.keycode = KEY_ESCAPE
	esc_up.pressed = false
	Input.parse_input_event(esc_up)
	await wait(0.1)
	ok("c0: Esc закрывает окно", not panel.visible)
	await barrier("window")

	# --- Мастеру не хватает песка.
	await barrier("short", -1, 40.0)
	var short: bool = await wait_until(func() -> bool:
		return bench.worker > 0 and bench.why == Workplace.Why.NOTHING and bench.missing == IDs.I.SAND, WAIT)
	var hint_short: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("Мастеру не хватает: песок"), 4.0)
	var row: Dictionary = _bench_row()
	ok("c0: мастер ждёт песок — подсказка и доска хозяйства говорят, чего не хватает", short and hint_short
			and String(row.get("text", "")) == "ждёт: не хватает — песок" and int(row.get("mark", -1)) == FarmBoard.Mark.ASK,
			"«%s» | %s" % [UI.hud.hint_text, str(row)])
	await barrier("seen_short")

	# --- Стекло сделано.
	await barrier("made", -1, 40.0)
	var counted: bool = await wait_until(func() -> bool: return bench.moved == 1, WAIT)
	ok("c0: мастер сделал стекло — счёт за смену виден клиенту", counted and String(_bench_row().get("num", "")) == "за смену 1",
			str(_bench_row()))
	clear_input()
	await barrier("done")
	finish()


func _bench_row() -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) != "РАБОТНИКИ":
			continue
		for r in s["rows"]:
			if String(r["name"]).ends_with("· верстак"):
				return r
	return {}


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
