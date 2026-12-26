extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_lumber (docs/workers.md § 3, этап 9 хозяйства): пенёк лесоруба героя клиента.
##
## Рубит хост. Хост ставит клиенту пенёк с сундуком, сажает рядом яблоню (в краю со своим деревом —
## его: ёлку, гигантский гриб) и нанимает лесоруба.
## Дерево срублено: у хоста брёвна в сундуке, а дерево — росток в том же узле списка растений.
## Клиент видит свой пенёк с работником и счёт за смену в брёвнах (подсказка, доска
## хозяйства), а яблоню — ростком: список растений пришёл ему с плодами (Msg.FLORA), новых
## растений не прибавилось.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "felled", "done"]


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
	# Дикие деревья рядом в счёт не идут: рубим то, что посадили сами.
	var guarded: Array = []
	for pl in World.plants:
		if is_instance_valid(pl) and bool(pl.alive) and not bool(pl.no_chop) \
				and absi(World.world_to_cell(pl.global_position).x - spot.x) <= Balance.LUMBER_REACH + 4:
			pl.no_chop = true
			guarded.append(pl)
	var stump_c: Vector2i = spot + Vector2i(1, 0)
	var chest_c: Vector2i = spot + Vector2i(2, 0)
	MachineBase.place_machine("Lumber", stump_c)
	MachineBase.place_machine("Chest", chest_c)
	var stump: WorkLumber = World.machines.get(stump_c) as WorkLumber
	var chest: Chest = World.machines.get(chest_c) as Chest
	stump.stamp(p0)
	var tree: Plant = World.add_planted("apple", spot.x + 4, spot.y + 1, -1.0)
	Game._ensure_flora()
	Game.flora[tree.index] = 2
	Game._send_flora()
	var info: Dictionary = Plant.info(tree.kind)
	var logs: int = int(info["logs"])
	var log_item: int = int(info.get("log_item", IDs.I.LOG))
	var fruit: int = int(info["item"])
	ok("хост: у пенька клиента есть сундук и дерево", stump.setup_problem() == "" and stump.work_why() == Workplace.Why.NONE,
			stump.setup_problem())
	await wait(0.6)
	share_put("plan", {"stump": [stump_c.x, stump_c.y], "tree": tree.index, "kind": tree.kind,
			"plants": World.plants.size(), "logs": logs})
	await barrier("plan")

	# --- Лесоруб рубит яблоню.
	stump.hire(p0, 2)
	var went: bool = await wait_until(func() -> bool: return stump.state == Workplace.St.WORK, WAIT)
	stump._timer = stump._trip * 0.49
	var down: bool = await wait_until(func() -> bool: return not tree.grown(), WAIT)
	stump._timer = 0.05
	var home: bool = await wait_until(func() -> bool: return stump.moved == logs, WAIT)
	ok("хост: лесоруб срубил дерево — брёвна и плоды в сундуке, на его месте росток", went and down and home
			and WorkBench._count_in(chest, log_item) == logs and WorkBench._count_in(chest, fruit) >= 2
			and tree.alive and tree.born >= 0.0, "%s: брёвен %d, плодов %d" % [tree.kind,
			WorkBench._count_in(chest, log_item), WorkBench._count_in(chest, fruit)])
	share_put("name", stump.worker_name())
	await barrier("felled")
	await barrier("done", -1, 40.0)
	for pl in guarded:
		if is_instance_valid(pl):
			pl.no_chop = false
	tree.alive = false
	stump.worker = 0
	Game.farm.clear()
	share_clear(["plan", "name"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("stump"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var stump_c: Vector2i = Vector2i(int(plan["stump"][0]), int(plan["stump"][1]))
	var tree_i: int = int(plan["tree"])
	ok("c0: пенёк пришёл клиенту", await wait_until(func() -> bool: return World.machines.get(stump_c) is WorkLumber, WAIT))
	var stump: WorkLumber = World.machines.get(stump_c) as WorkLumber
	if stump == null:
		await _skip(BARS.slice(1))
		finish()
		return
	var planted: bool = await wait_until(func() -> bool:
		return World.plants.size() == int(plan["plants"]) and String(World.plants[tree_i].kind) == String(plan["kind"]), WAIT)
	ok("c0: пенёк — свой, а посаженное хостом дерево есть и у клиента", stump.mine(player) and planted,
			"растений %d из %d" % [World.plants.size(), int(plan["plants"])])

	# --- Дерево срублено.
	await barrier("felled", -1, 40.0)
	var name = share_get("name")
	var tree = World.plants[tree_i] if tree_i < World.plants.size() else null
	var seen: bool = await wait_until(func() -> bool:
		return stump.worker > 0 and stump.moved == int(plan["logs"]) and tree != null and float(tree.born) >= 0.0, WAIT)
	ok("c0: у пенька лесоруб с именем, как у хоста, и счёт за смену в брёвнах", seen and stump.worker_name() == String(name)
			and stump.count_text() == "брёвен за смену %d" % int(plan["logs"]), "%s, %s" % [stump.worker_name(), stump.count_text()])
	ok("c0: дерево — росток в том же узле, список растений не вырос", tree != null and bool(tree.alive) and float(tree.born) >= 0.0
			and World.plants.size() == int(plan["plants"]) and Game.flora_at(tree_i) == 0,
			"растений %d, посажено %.1f" % [World.plants.size(), float(tree.born) if tree != null else -1.0])
	var row: Dictionary = {}
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if String(r["name"]).ends_with("· пенёк"):
				row = r
	ok("c0: доска хозяйства клиента показывает лесоруба и его брёвна", not row.is_empty()
			and int(row["icon"]) == IDs.I.WORK_LUMBER and String(row["num"]).begins_with("брёвен за смену"), str(row))
	clear_input()
	await barrier("done")
	finish()
