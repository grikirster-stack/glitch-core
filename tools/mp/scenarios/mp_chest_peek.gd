extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_chest_peek: клиент видит, что лежит в его сундуке, не открывая окно, и раскладывает рюкзак.
##
## Содержимое закрытого сундука знает только хост. Он шлёт его клиенту, пока тот стоит рядом
## (InvOps._push_peeks), и только когда оно сменилось. Чужой сундук плашкой не говорит. «Разложить»
## в рюкзаке клиента выполняет хост: вещь уходит в сундук, где такая уже лежит, хотбар цел.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "seen", "more", "fresh", "sorted", "done"]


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
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var chest_c: Vector2i = spot + Vector2i(1, 0)
	var host_c: Vector2i = spot + Vector2i(-2, 0)
	for c in [chest_c, host_c]:
		MachineBase.place_machine("Chest", c)
	var chest: Chest = World.machines.get(chest_c) as Chest
	var host_chest: Chest = World.machines.get(host_c) as Chest
	chest.owner_uid = WormPets.uid_of(p0)
	host_chest.owner_uid = WormPets.uid_of(player)
	host_chest.receive_item(IDs.I.COAL, 3)
	chest.receive_item(IDs.I.GLASS, 4)
	var hot: int = p0.inv.hotbar_size
	for i in range(hot, p0.inv.size):   # стартовые вещи рюкзака не путают счёт
		p0.inv.slots[i] = ItemStack.new()
	p0.inv.slots[hot] = ItemStack.new(IDs.I.GLASS, 6)
	p0.inv.slots[0] = ItemStack.new(IDs.I.GLASS, 2)
	p0.inv.changed.emit()
	# Самый неудачный миг: что внутри, сказано раньше, чем сам сундук ушёл клиенту.
	InvOps.inst._push_peeks()
	share_put("plan", {"chest": [chest_c.x, chest_c.y], "host": [host_c.x, host_c.y]})
	await barrier("plan")
	await barrier("seen", -1, 40.0)
	chest.receive_item(IDs.I.SAND, 9)
	await barrier("more")
	await barrier("fresh", -1, 40.0)
	await barrier("sorted", -1, 40.0)
	ok("хост: стекло рюкзака легло к стеклу, хотбар клиента цел", int(chest.peek_for(p0)[0][1]) == 10
			and p0.inv.slots[hot].is_empty() and p0.inv.slots[0].count == 2, str(chest.peek_for(p0)))
	ok("хост: в свой сундук ничего чужого не легло", host_chest.peek_for(player) == [[IDs.I.COAL, 3]])
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("chest"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var chest_c: Vector2i = Vector2i(int(plan["chest"][0]), int(plan["chest"][1]))
	var host_c: Vector2i = Vector2i(int(plan["host"][0]), int(plan["host"][1]))
	var arrived: Callable = func() -> bool:
		return World.machines.get(chest_c) is Chest and World.machines.get(host_c) is Chest
	ok("c0: оба сундука пришли клиенту", await wait_until(arrived, WAIT))
	var chest: Chest = World.machines.get(chest_c) as Chest
	var host_chest: Chest = World.machines.get(host_c) as Chest
	if chest == null or host_chest == null:
		await _skip(BARS.slice(1))
		finish()
		return
	player.invuln = 1.0e9
	var told: bool = await wait_until(func() -> bool: return chest.peek_for(player) == [[IDs.I.GLASS, 4]], WAIT)
	ok("c0: стоит рядом — знает, что в закрытом сундуке", told and UI.panel.chest == null, str(chest.peek_for(player)))
	select_empty_slot()
	aim(World.cell_to_world(chest_c))
	var shown: bool = await wait_until(func() -> bool: return UI.hud._mark_peek == [[IDs.I.GLASS, 4]], WAIT)
	ok("c0: плашка над сундуком это говорит, окно не открыто", shown and not UI.panel.visible, str(UI.hud._mark_peek))
	await barrier("seen")
	await barrier("more")
	var fresh: bool = await wait_until(func() -> bool: return chest.peek_for(player) == [[IDs.I.SAND, 9], [IDs.I.GLASS, 4]], WAIT)
	ok("c0: хост доложил песок — плашка сменилась сама", fresh, str(chest.peek_for(player)))
	await barrier("fresh")
	var panel: InventoryPanel = UI.panel
	var hot: int = player.inv.hotbar_size
	var loaded: bool = await wait_until(func() -> bool: return player.inv.slots[hot].count == 6, WAIT)
	panel.open(player)
	ok("c0: в рюкзаке кнопка «Разложить»", loaded and panel._sort_rect().has_area())
	panel._click(panel._sort_rect().get_center(), false)
	var moved: bool = await wait_until(func() -> bool:
		return player.inv.slots[hot].is_empty() and chest.peek_for(player) == [[IDs.I.GLASS, 10], [IDs.I.SAND, 9]], WAIT)
	ok("c0: рюкзак пуст, сундук пополнился, хотбар цел, итог сказан", moved and player.inv.slots[0].count == 2
			and panel.last_feedback.contains("6"), "%s | %s" % [str(chest.peek_for(player)), panel.last_feedback])
	panel.close()
	clear_input()
	await barrier("sorted")
	await barrier("done")
	finish()
