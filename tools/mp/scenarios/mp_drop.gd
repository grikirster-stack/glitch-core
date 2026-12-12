extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_drop: выброшенное не возвращается — по сети (#948).
##
## Подбор считает хост. Клиент 0 стоит лицом к стенке и бросает камень (Q над ячейкой
## рюкзака): камень падает у его ног. Проверки:
##  * хост: вещь помнит бросившего; он стоит рядом — вещь лежит, в рюкзак не возвращается;
##  * клиент 0: вещь у его ног на экране не пропадает (её марионетка «на глаз» не
##    притягивается — признак «выброшена» в записи сети) и ему сказано, как взять обратно;
##  * клиент 1 подошёл — взял сразу: бросок по-прежнему «другу в лапы»;
##  * клиент 0 бросил ещё камень, отошёл дальше десяти клеток и вернулся — подобрал.

const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "thrown", "held", "given", "again", "back", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Камни на земле: у хоста — предметы, у клиента — их марионетки.
func _stones() -> Array:
	var out: Array = []
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if is_instance_valid(e) and not e.is_queued_for_deletion() and int(e.item_id) == IDs.I.STONE and e.bag.is_empty():
			out.append(e)
	return out


func _stone() -> ItemEntity:
	var all: Array = _stones()
	return all[0] if not all.is_empty() else null


func _lying() -> bool:
	var e: ItemEntity = _stone()
	return e != null and e.grounded and not e.magnet


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	var spot: Vector2i = flat_cell()
	if p0 == null or p1 == null or spot.x < 0:
		ok("прокси клиентов и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	for e in _stones():
		e.queue_free()
	for h in [p0, p1]:
		h.invuln = 1.0e9
		for s in h.inv.slots:
			s.take(s.count)
		h.inv.changed.emit()
	p0.inv.add(IDs.I.STONE, 3)
	# Стенка в двух клетках справа от героя: бросок упирается в неё, вещь падает у ног.
	for dy in 4:
		World.set_tile(spot.x + 2, spot.y - dy, IDs.T.STONE)
	var here: Vector2 = World.cell_to_world(spot)
	var far: Vector2 = surface_stand(spot.x - Balance.DROP_LEAVE_CELLS - 12)
	player.global_position = surface_stand(spot.x - Balance.DROP_LEAVE_CELLS - 20)
	player.vel = Vector2.ZERO
	ok("клиент 0 у стенки", await teleport_proxy(p0, here, 6.0))
	ok("клиент 1 в стороне", await teleport_proxy(p1, far, 6.0))
	await barrier("plan")

	# --- 1. Клиент 0 бросает камень в стенку: лежит у ног и не возвращается.
	await barrier("thrown", -1, 40.0)
	ok("хост: камень клиента 0 лежит на земле", await wait_until(func() -> bool: return _lying(), WAIT))
	var thrown: ItemEntity = _stone()
	var near: float = thrown.global_position.distance_to(p0.global_position) if thrown != null else -1.0
	ok("хост: вещь упала у ног бросившего и помнит его, товарищу она не чужая", thrown != null
			and near < ItemEntity.MAGNET_DIST and thrown.held_from(p0) and not thrown.held_from(p1),
			"до вещи %.0f px" % near)
	await wait(Balance.DROP_PICKUP_DELAY + 2.5)
	ok("хост: бросивший стоит рядом — вещь лежит, в рюкзак не вернулась", _lying()
			and p0.inv.count_of(IDs.I.STONE) == 2, "камней у клиента 0: %d" % p0.inv.count_of(IDs.I.STONE))
	await barrier("held", -1, 40.0)

	# --- 2. Товарищ подошёл — взял сразу.
	ok("клиент 1 у вещи", await teleport_proxy(p1, here + Vector2(-20.0, 0.0), 6.0))
	ok("хост: товарищ подошёл к выброшенному — взял сразу", await wait_until(func() -> bool:
		return p1.inv.count_of(IDs.I.STONE) == 1 and _stones().is_empty(), WAIT),
			"камней у клиента 1: %d, на земле %d" % [p1.inv.count_of(IDs.I.STONE), _stones().size()])
	ok("клиент 1 снова в стороне", await teleport_proxy(p1, far, 6.0))
	await barrier("given", -1, 40.0)

	# --- 3. Клиент 0 бросает ещё; отошёл дальше десяти клеток и вернулся — подобрал.
	await barrier("again", -1, 40.0)
	ok("хост: второй камень клиента 0 лежит", await wait_until(func() -> bool: return _lying(), WAIT)
			and p0.inv.count_of(IDs.I.STONE) == 1)
	ok("клиент 0 отошёл дальше десяти клеток", await teleport_proxy(p0,
			surface_stand(spot.x - Balance.DROP_LEAVE_CELLS - 4), 6.0))
	await wait(0.4)
	ok("хост: бросивший отошёл — вещь снова берёт любой, лежит на месте", _stone() != null
			and _stone().dropped_by == 0 and p0.inv.count_of(IDs.I.STONE) == 1)
	ok("клиент 0 вернулся", await teleport_proxy(p0, here, 6.0))
	ok("хост: вернулся — подобрал", await wait_until(func() -> bool:
		return p0.inv.count_of(IDs.I.STONE) == 2 and _stones().is_empty(), WAIT),
			"камней у клиента 0: %d" % p0.inv.count_of(IDs.I.STONE))
	await barrier("back", -1, 40.0)
	await barrier("done", -1, 40.0)
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

## Клавиша Q над ячейкой рюкзака с камнем (InventoryPanel.drop_slot): бросает хост.
func _drop_stone() -> bool:
	var panel: InventoryPanel = UI.panel
	if not panel.visible:
		UI.toggle_inventory()
		await wait(0.2)
	var ci: int = -1
	for k in player.inv.size:
		if player.inv.slots[k].id == IDs.I.STONE and not player.inv.slots[k].is_empty():
			ci = k
			break
	if ci < 0:
		return false
	var have: int = player.inv.count_of(IDs.I.STONE)
	var asked: int = panel.drop_slot("inv", ci, 1)
	await wait_until(func() -> bool: return InvOps.pending_count() == 0, WAIT)
	var gone: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.STONE) == have - 1, WAIT)
	panel.close()
	return asked == 1 and gone


func run_client(i: int) -> void:
	await barrier("in")
	await barrier("plan", -1, 40.0)
	if i == 0:
		# Лицом к стенке.
		hold(KEY_D)
		await wait(0.06)
		release(KEY_D)
		await wait(0.3)
		ok("c0: камни пришли в рюкзак", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.STONE) == 3, WAIT), "%d" % player.inv.count_of(IDs.I.STONE))
		ok("c0: Q над ячейкой — камень брошен", await _drop_stone())
		ok("c0: сказано, как взять обратно", UI.panel.last_feedback == InvOps.drop_text(IDs.I.STONE, 1),
				"«%s»" % UI.panel.last_feedback)
	await barrier("thrown", -1, 40.0)
	if i == 0:
		var seen: bool = await wait_until(func() -> bool: return _lying(), WAIT)
		var hidden: bool = false
		var t0: float = now()
		while now() - t0 < Balance.DROP_PICKUP_DELAY + 2.0:
			var e: ItemEntity = _stone()
			if e == null or not e.visible or e.magnet:
				hidden = true
			await wait(0.05)
		var e2: ItemEntity = _stone()
		ok("c0: выброшенное лежит у ног и с экрана не пропадает — марионетка к герою не летит", seen and not hidden
				and e2 != null and e2.dropped_by == ItemEntity.DROPPED_ANY
				and e2.global_position.distance_to(player.global_position) < ItemEntity.MAGNET_DIST
				and player.inv.count_of(IDs.I.STONE) == 2,
				"пропадала %s, до вещи %.0f px" % [str(hidden),
				e2.global_position.distance_to(player.global_position) if e2 != null else -1.0])
	await barrier("held", -1, 40.0)
	if i == 1:
		ok("c1: подошёл к выброшенному товарищем — камень в рюкзаке", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.STONE) == 1, WAIT + 6.0), "%d" % player.inv.count_of(IDs.I.STONE))
	await barrier("given", -1, 40.0)
	if i == 0:
		ok("c0: второй камень брошен", await _drop_stone())
	await barrier("again", -1, 40.0)
	if i == 0:
		ok("c0: отошёл и вернулся — камень снова в рюкзаке", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.STONE) == 2, WAIT + 20.0), "%d" % player.inv.count_of(IDs.I.STONE))
	await barrier("back", -1, 60.0)
	await barrier("done", -1, 40.0)
	finish()
