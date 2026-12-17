extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_chest_stash (ADR-007, этап 2, #1298): замочек на сундуке героя клиента.
##
## Замочек вешает хост. Хост ставит клиенту сундук со стеклом и прилавок рядом, себе — сундук
## по соседству. Клиент открывает свой сундук по E и жмёт «Замочек»: у хоста замочек висит, и
## прилавок клиента стекла из этого сундука больше не видит; у клиента замочек пришёл записью
## сети — латунный на сундуке, заголовок окна и плашка говорят о нём. Команда на сундук хоста
## получает отказ «Замочек вешает хозяин сундука». Второе нажатие снимает замочек — прилавок
## снова видит стекло.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "locked", "foreign", "unlocked", "done"]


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
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var chest_c: Vector2i = spot + Vector2i(1, 0)
	var stall_c: Vector2i = spot + Vector2i(3, 0)
	var host_c: Vector2i = spot + Vector2i(-2, 0)
	for pair in [["Chest", chest_c], ["Stall", stall_c], ["Chest", host_c]]:
		MachineBase.place_machine(String(pair[0]), pair[1])
	var chest: Chest = World.machines.get(chest_c) as Chest
	var stall: Stall = World.machines.get(stall_c) as Stall
	var host_chest: Chest = World.machines.get(host_c) as Chest
	chest.owner_uid = WormPets.uid_of(p0)
	host_chest.owner_uid = WormPets.uid_of(player)
	stall.stamp(p0)
	chest.receive_item(IDs.I.GLASS, 4)
	ok("хост: прилавок клиента видит стекло в его сундуке", int(stall.stock().get(IDs.I.GLASS, 0)) == 4, str(stall.stock()))
	share_put("plan", {"chest": [chest_c.x, chest_c.y], "host": [host_c.x, host_c.y]})
	await barrier("plan")

	await barrier("locked", -1, 40.0)
	ok("хост: клиент нажал «Замочек» — замочек висит, прилавок стекла из этого сундука не видит",
			chest.stash and stall.stock().is_empty(), str(stall.stock()))
	await barrier("foreign", -1, 40.0)
	ok("хост: на сундук хоста клиент замочек не повесил", not host_chest.stash)
	await barrier("unlocked", -1, 40.0)
	ok("хост: второе нажатие снимает замочек — прилавок снова видит стекло", not chest.stash
			and int(stall.stock().get(IDs.I.GLASS, 0)) == 4, str(stall.stock()))
	await barrier("done", -1, 40.0)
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
	if not (plan is Dictionary) or not (plan as Dictionary).has("chest"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var chest_c: Vector2i = Vector2i(int(plan["chest"][0]), int(plan["chest"][1]))
	var host_c: Vector2i = Vector2i(int(plan["host"][0]), int(plan["host"][1]))
	var arrived: Callable = func() -> bool:
		return World.machines.get(chest_c) is Chest and World.machines.get(host_c) is Chest
	ok("c0: свой сундук и сундук хоста пришли клиенту", await wait_until(arrived, WAIT))
	var chest: Chest = World.machines.get(chest_c) as Chest
	var host_chest: Chest = World.machines.get(host_c) as Chest
	if chest == null or host_chest == null:
		await _skip(BARS.slice(1))
		finish()
		return
	var panel: InventoryPanel = UI.panel
	player.invuln = 1.0e9
	select_empty_slot()
	aim(World.cell_to_world(chest_c))
	await wait(0.3)
	ok("c0: E открывает окно своего сундука, кнопка «Замочек» есть", await _open(panel, chest) and panel._stash_rect().has_area())
	panel._click(panel._stash_rect().get_center(), false)
	var hung: bool = await wait_until(func() -> bool: return chest.stash, WAIT)
	ok("c0: замочек пришёл записью сети, окно говорит, что он значит", hung
			and panel.last_feedback == Tr.shown(Chest.STASH_ON) and panel._chest_caption().begins_with("СУНДУК · с замочком"),
			"%s | %s" % [panel.last_feedback, panel._chest_caption()])
	panel.close()
	await wait(0.2)
	aim(World.cell_to_world(chest_c))
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with(tr(HUD.HINT_STASH)), 4.0)
	ok("c0: плашка у сундука говорит о замочке", hinted, "«%s»" % UI.hud.hint_text)
	await barrier("locked")

	# --- Сундук хоста: замочек вешает хозяин.
	var reply: Array = [""]
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(host_c), "act": Chest.ACT_STASH, "arg": 1},
			func(_ok: bool, said: String) -> void:
				reply[0] = said)
	var refused: bool = await wait_until(func() -> bool: return String(reply[0]) != "", WAIT)
	ok("c0: на сундук хоста — отказ «Замочек вешает хозяин сундука»", refused
			and String(reply[0]) == Tr.shown(Chest.STASH_FOREIGN) and not host_chest.stash, String(reply[0]))
	await barrier("foreign")

	# --- Снять замочек.
	aim(World.cell_to_world(chest_c))
	await wait(0.3)
	var reopened: bool = await _open(panel, chest)
	panel._click(panel._stash_rect().get_center(), false)
	var off: bool = await wait_until(func() -> bool: return not chest.stash, WAIT)
	ok("c0: второе нажатие снимает замочек", reopened and off and panel.last_feedback == Tr.shown(Chest.STASH_OFF),
			panel.last_feedback)
	panel.close()
	clear_input()
	await barrier("unlocked")
	await barrier("done")
	finish()


## E у сундука под курсором: окно открывает хост.
func _open(panel: InventoryPanel, box: Chest) -> bool:
	hold(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return panel.visible and panel.chest == box, WAIT)
	release(KEY_E)
	await wait(0.2)
	return opened
