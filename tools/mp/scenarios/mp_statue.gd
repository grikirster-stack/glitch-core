extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_statue: памятник самому себе по сети (CatStatue, #1872).
##
## Клиент сам ставит постамент и жмёт E: рыбки уходят из его кошелька, а отливает хост — с видом
## героя клиента. Металл не остыл — хост отказывает, рыбки возвращаются. Хост у себя видит чужой
## памятник: отлить и снять не может, трёт нос — клиент видит счёт и строку. Клиент снимает памятник —
## рыбки снова в его кошельке, постройки нет у обоих.

const WAIT: float = 10.0
const EXTRA: int = 7
const BARS: Array[String] = ["plan", "placed", "cast", "cooling", "refused", "rubbed", "seen", "taken", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b), -1, 40.0)


func _at(c: Vector2i) -> CatStatue:
	return World.machines.get(c) as CatStatue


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
	p0.invuln = 1.0e9
	var cell: Vector2i = spot + Vector2i(2, 0)
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot + Vector2i(4, 0))) and CatStatue.room_ok(cell))
	p0.inv.add(IDs.I.STATUE, 1)
	share_put("plan", {"cell": [cell.x, cell.y]})
	await barrier("plan")
	await barrier("placed", -1, 40.0)
	var m: CatStatue = _at(cell)
	ok("хост: постамент стоит и записан на клиента", m != null and m.mine(p0) and not m.mine(player) and m.level == 0)
	if m == null:
		await _skip(BARS.slice(2))
		finish()
		return
	await barrier("cast", -1, 40.0)
	ok("хост: отлита бронза с видом клиента, вложено ровно по цене", m.level == 1 and m.look == p0.look
			and m.paid == CatStatue.price_of(1), "ступень %d, вложено %d" % [m.level, m.paid])
	m._cool = 60.0
	await barrier("cooling", -1, 40.0)
	await barrier("refused", -1, 40.0)
	ok("хост: горячий металл не перелит", m.level == 1 and m.paid == CatStatue.price_of(1))
	m._cool = 0.0
	ok("хост: чужой памятник не отлить и не снять", not m.cast(player, 2, 0) and m.pickup_denied_for(player) != "" and m.level == 1)
	m.rub(player)
	ok("хост потёр нос — в счёт", m.rubs == 1)
	await barrier("rubbed", -1, 40.0)
	await barrier("seen", -1, 40.0)
	await barrier("taken", -1, 40.0)
	ok("хост: клиент снял памятник", not World.machines.has(cell) and p0.inv.count_of(IDs.I.STATUE) == 1)
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	finish()


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("cell"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var cell: Vector2i = Vector2i(int(plan["cell"][0]), int(plan["cell"][1]))
	ok("c0: постамент в рюкзаке", await wait_until(func() -> bool: return player.inv.count_of(IDs.I.STATUE) == 1, WAIT))
	var slot: int = slot_of(IDs.I.STATUE)
	if slot >= 0 and slot < player.inv.hotbar_size:
		player.inv.selected = slot
	await wait(0.3)
	aim(World.cell_to_world(cell))
	await wait(0.3)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	var stands: bool = await wait_until(func() -> bool: return _at(cell) != null and _at(cell).mine(player), WAIT)
	ok("c0: поставил сам — памятник мой", stands)
	await barrier("placed", -1, 40.0)
	if not stands:
		await _skip(BARS.slice(2))
		finish()
		return
	var m: CatStatue = _at(cell)

	# --- 1. Отлить бронзу: рыбки из кошелька клиента.
	Game.fish_in_scenario = true
	Profile.spend_fish(Game.wallet())
	Profile.add_fish(CatStatue.price_of(1) + CatStatue.price_of(2) + EXTRA)
	await _press_e(cell)
	ok("c0: E — бронза, списано ровно по цене", await wait_until(func() -> bool: return m.level == 1, WAIT)
			and Game.wallet() == CatStatue.price_of(2) + EXTRA, "ступень %d, рыбок %d" % [m.level, Game.wallet()])
	await barrier("cast", -1, 40.0)

	# --- 2. Хост держит металл горячим: отказ, рыбки назад.
	await barrier("cooling", -1, 40.0)
	UI.hud.clear_notes()
	await _press_e(cell)
	ok("c0: хост отказал — рыбки вернулись, и сказано почему", await wait_until(func() -> bool:
		return note_has("остывает"), WAIT) and Game.wallet() == CatStatue.price_of(2) + EXTRA and m.level == 1, "рыбок %d" % Game.wallet())
	UI.hud.clear_notes()
	await barrier("refused", -1, 40.0)

	# --- 3. Хост потёр нос: счёт и строка у клиента.
	await barrier("rubbed", -1, 40.0)
	ok("c0: гость потёр нос — счёт дошёл, и об этом сказано", await wait_until(func() -> bool:
		return m.rubs == 1 and note_has("трёт нос твоему памятнику"), WAIT), "счёт %d, %s" % [m.rubs, str(note_texts())])
	await barrier("seen", -1, 40.0)

	# --- 4. Снял: рыбки назад.
	select_empty_slot()
	aim(World.cell_to_world(cell))
	await wait(0.3)
	hold(KEY_X)
	await wait(0.3)
	release(KEY_X)
	ok("c0: снял — рыбки снова в кошельке, постройки нет", await wait_until(func() -> bool:
		return not World.machines.has(cell) and Game.wallet() == CatStatue.price_of(1) + CatStatue.price_of(2) + EXTRA, WAIT),
			"рыбок %d" % Game.wallet())
	await barrier("taken", -1, 40.0)
	Profile.spend_fish(Game.wallet())
	Game.fish_in_scenario = false
	await barrier("done", -1, 40.0)
	finish()


func _press_e(cell: Vector2i) -> void:
	select_empty_slot()
	aim(World.cell_to_world(cell))
	await wait(0.3)
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
