extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_milk: молоко у коровки-котика и блинчики по сети (#1216, docs/cats.md «Пекарня»).
##
## Всё считает хост. Список растений у клиента тот же, что у хоста, — с коровками. Хост ставит
## героя клиента у коровки: E клиента у хоста доит её — молоко в рюкзаке героя клиента, у клиента
## коровка без молока (Msg.FLORA). Потом хост ставит печку и даёт муку, яйцо и уголь: молоко в лапе
## клиента — печка печёт блинчики, клиенту приходит стопка.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "milked", "oven", "baked", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Отпечаток списка растений: вид и клетка каждого по порядку.
func _plants_print() -> int:
	var rows: PackedStringArray = PackedStringArray()
	for p in World.plants:
		var c: Vector2i = World.world_to_cell(p.global_position)
		rows.append("%s:%d:%d" % [String(p.kind), c.x, c.y])
	return hash(";".join(rows))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var cow: Plant = null
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == "cow" and p.grown() and Game.flora_at(p.index) > 0:
			cow = p
			break
	if p0 == null or cow == null:
		ok("прокси клиента и коровка с молоком есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	ok("клиент у коровки", await teleport_proxy(p0, cow.global_position + Vector2(-22.0, -12.0)))
	share_put("plan", {"i": cow.index, "n": World.plants.size(), "print": _plants_print()})
	await barrier("plan")
	await barrier("milked", -1, 40.0)
	ok("хост: E клиента подоил коровку — молоко у героя клиента", Game.flora_at(cow.index) == 0
			and p0.inv.count_of(IDs.I.MILK) == 1, "молока у клиента %d" % p0.inv.count_of(IDs.I.MILK))
	# Печка и остальные припасы блинчиков.
	var spot: Vector2i = flat_cell()
	ok("клиент у места печки", spot.x >= 0 and await teleport_proxy(p0, World.cell_to_world(spot)))
	var oven_c: Vector2i = spot + Vector2i(2, 0)
	World.set_tile(oven_c.x, oven_c.y, IDs.T.AIR)
	MachineBase.place_machine("Oven", oven_c)
	var oven: Oven = World.machines.get(oven_c) as Oven
	p0.inv.add(IDs.I.FLOUR, Balance.PANCAKE_FLOUR)
	p0.inv.add(IDs.I.EGG, Balance.PANCAKE_EGGS)
	p0.inv.add(IDs.I.COAL, Balance.PANCAKE_COAL)
	share_put("oven", [oven_c.x, oven_c.y])
	await barrier("oven")
	await barrier("baked", -1, 60.0)
	ok("хост: молоко в лапе клиента — печка испекла блинчики, стопка у клиента", oven != null
			and oven.bake == Oven.PANCAKES and oven.made == 1 and p0.inv.count_of(IDs.I.PANCAKE) == Balance.PANCAKE_OUT,
			"блинчиков у клиента %d" % p0.inv.count_of(IDs.I.PANCAKE))
	await barrier("done", -1, 40.0)
	share_clear(["plan", "oven"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if int(player.inv.slots[k].id) == id and not player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func _select_empty() -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("i"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var ci: int = int(plan["i"])
	var same: bool = World.plants.size() == int(plan["n"]) and _plants_print() == int(plan["print"]) \
			and ci < World.plants.size() and String(World.plants[ci].kind) == "cow"
	ok("c0: список растений у клиента тот же, что у хоста, — с коровками", same,
			"растений %d из %d" % [World.plants.size(), int(plan["n"])])
	if not same:
		await _skip(BARS.slice(1))
		finish()
		return
	var cow: Plant = World.plants[ci]
	_select_empty()
	aim(cow.reach_point())
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == "[E] — подоить коровку", 6.0)
	UI.hud.clear_notes()
	await _press_e()
	var milked: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.MILK) == 1 and Game.flora_at(ci) == 0, WAIT)
	ok("c0: E у коровки — молоко у клиента, коровка без молока и у него", hinted and milked
			and note_has("Собрано: молоко × 1"), "«%s», молока %d" % [UI.hud.hint_text, player.inv.count_of(IDs.I.MILK)])
	await barrier("milked")
	await barrier("oven", -1, 40.0)
	var oc = share_get("oven")
	if not (oc is Array):
		ok("c0: клетка печки пришла", false)
		await _skip(["baked", "done"])
		finish()
		return
	var oven_c: Vector2i = Vector2i(int(oc[0]), int(oc[1]))
	ok("c0: печка пришла клиенту", await wait_until(func() -> bool: return World.machines.get(oven_c) is Oven, WAIT))
	var oven: Oven = World.machines.get(oven_c) as Oven
	var packed: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FLOUR) == Balance.PANCAKE_FLOUR and player.inv.count_of(IDs.I.EGG) == Balance.PANCAKE_EGGS, WAIT)
	_select(IDs.I.MILK)
	aim(World.cell_to_world(oven_c))
	var oven_hint: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — блинчики:"), 6.0)
	ok("c0: молоко в лапе — подсказка печки про блинчики", packed and oven_hint, "«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	await _press_e()
	var hot: bool = await wait_until(func() -> bool: return oven != null and oven.bake == Oven.PANCAKES, WAIT)
	var pancakes: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PANCAKE) == Balance.PANCAKE_OUT,
			Balance.OVEN_BAKE_TIME + 8.0)
	ok("c0: печка у клиента печёт блинчики, стопка — в рюкзаке клиента", hot and pancakes and note_has("Блинчики испекутся"),
			"блинчиков %d" % player.inv.count_of(IDs.I.PANCAKE))
	await barrier("baked")
	clear_input()
	await barrier("done")
	finish()
