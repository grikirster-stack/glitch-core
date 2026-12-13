extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_toy_goal: ворота для мячика по сети (docs/adr/0022-toy-ball.md, этап 2).
##
## Всё считает хост. Хост ставит ворота в двух клетках от героя клиента и катит в них мячик:
## гол. Клиент видит ворота, счёт над ними и «ГОЛ!» — по номеру гола в записи постройки;
## строку «кто забил» хост говорит герою клиента. Потом клиент жмёт E у ворот — счёт
## обнуляет хост, клиент видит ноль.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "placed", "scored", "reset", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _goal_at(c: Vector2i) -> ToyGoal:
	return World.machines.get(c) as ToyGoal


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
	p0.invuln = 1.0e9
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	# Ворота — в двух клетках правее героя клиента, открыты вправо: мячик прикатится оттуда.
	var cell: Vector2i = spot + Vector2i(2, 0)
	var placed: bool = ToyGoal.room_ok(cell) and MachineBase.place_machine("Goal", cell)
	var goal: ToyGoal = _goal_at(cell)
	ok("хост: ворота встали рядом с героем клиента", placed and goal != null and goal.open_side() == 1)
	if goal == null:
		await _skip(BARS)
		finish()
		return
	share_put("plan", {"cell": [cell.x, cell.y]})
	await barrier("plan")
	await barrier("placed", -1, 40.0)

	# --- 1. Мячик катится в ворота спереди: гол.
	var at: Vector2 = goal.global_position + Vector2(70.0, 8.0 - ToyBall.RADIUS - 0.5)
	var ball: ToyBall = ToyBall.create(at, Vector2(-220.0, 0.0))
	World.add_world_node(ball)
	ball.global_position = at
	ball.vel = Vector2(-220.0, 0.0)
	ball.last_toucher = p0
	var scored: bool = await wait_until(func() -> bool: return goal.score == 1, 4.0)
	ok("хост: мячик влетел в ворота — гол, счёт один", scored and goal.goal_seq == 1, "счёт %d" % goal.score)
	await barrier("scored", -1, 40.0)

	# --- 2. Клиент обнуляет счёт клавишей E.
	await barrier("reset", -1, 40.0)
	ok("хост: E клиента у ворот обнулил счёт", goal.score == 0, "счёт %d" % goal.score)
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		b.queue_free()
	World.machines.erase(cell)
	goal.queue_free()
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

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
	UI.hud.clear_notes()
	var seen: bool = await wait_until(func() -> bool: return _goal_at(cell) != null, WAIT)
	var goal: ToyGoal = _goal_at(cell)
	ok("c0: ворота хоста видны клиенту, счёт ноль", seen and goal != null and goal.score == 0 and goal.open_side() == 1)
	if goal == null:
		await _skip(BARS.slice(1))
		finish()
		return
	# Первая запись постройки дошла: дальше смена номера гола — это гол, а не вход в мир.
	await wait_until(func() -> bool: return goal._seq_seen >= 0, WAIT)
	await barrier("placed")

	# --- 1. Гол у хоста: клиент видит счёт и «ГОЛ!», ему сказано, кто забил.
	var flashed: bool = await wait_until(func() -> bool: return goal._flash > 0.0, WAIT)
	ok("c0: гол — над воротами «ГОЛ!», счёт один", flashed and await wait_until(func() -> bool: return goal.score == 1, 4.0),
			"счёт %d" % goal.score)
	ok("c0: клиенту сказано, кто забил и какой счёт", await wait_until(func() -> bool: return note_has("Гол! Забил"), 4.0)
			and note_has("В этих воротах уже 1."), _notes())
	await barrier("scored")

	# --- 2. E у ворот: счёт обнуляет хост.
	await wait(Balance.GOAL_HOLD + 0.8)
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(goal.global_position)
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("Ворота · забито 1"), WAIT)
	UI.hud.clear_notes()
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	var zero: bool = await wait_until(func() -> bool: return goal.score == 0, WAIT)
	ok("c0: у ворот подсказка называет счёт; E — счёт ноль и у клиента, ему сказано", hinted and zero
			and await wait_until(func() -> bool: return note_has("Счёт этих ворот обнулён"), 4.0),
			"«%s», счёт %d | %s" % [UI.hud.hint_text, goal.score, _notes()])
	await barrier("reset")
	await barrier("done", -1, 40.0)
	finish()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
