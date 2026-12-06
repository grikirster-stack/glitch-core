extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_workbench (docs/workers.md § 3, этап 6 хозяйства): верстак героя клиента.
##
## Верстак считает хост. Хост ставит клиенту верстак с сундуком и даёт ему стекло. Клиент
## показывает образец — E со стеклом в лапе: у хоста образец меняется, клиент видит его по
## записи сети. Хост нанимает мастера: в сундуке пусто — клиент видит, какого припаса не
## хватает (подсказка и доска хозяйства); хост кладёт песок — мастер делает стекло, клиент
## видит счёт за смену.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "sampled", "short", "seen_short", "made", "done"]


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
