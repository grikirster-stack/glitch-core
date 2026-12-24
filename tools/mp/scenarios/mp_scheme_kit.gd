extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_scheme_kit: детали схемы за рыбки по сети (SchemeKit; docs/logic.md, «Детали за рыбки»).
##
## Рыбки живут в профиле игрока — у клиента, рюкзак героя — у хоста. Клиент ставит призрак, платит из своего
## кошелька и шлёт хосту заказ (InvOp.NEURON, ACT_KIT); хост считает недостающее по копии призрака и кладёт
## детали в рюкзак героя. Проверки:
##  * рыбок у клиента стало меньше на цену, детали пришли от хоста, кошелёк хоста не тронут;
##  * всё уже есть — второй заказ ничего не стоит;
##  * призрака у хоста нет (далеко от героя) — отказ: рыбки вернулись, деталей не прибавилось.

const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "ghost", "seen", "bought", "checked", "lost", "refused", "done"]
const WALLET: int = 30


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _scheme() -> Dictionary:
	return SchemeBook.PAGES[SchemeAdvice.page_of(SchemeAdvice.LOCK)]


func _parts(p) -> Array:
	var need: Dictionary = SchemeKit.parts_of(SchemeBook.need_of(_scheme()))
	var out: Array = []
	for id in need:
		out.append(p.inv.count_of(int(id)))
	return out


func _all(p) -> bool:
	var need: Dictionary = SchemeKit.parts_of(SchemeBook.need_of(_scheme()))
	for id in need:
		if p.inv.count_of(int(id)) < int(need[id]):
			return false
	return not need.is_empty()


func _strip(p) -> void:
	for id: int in SchemeKit.PRICES:
		p.inv.remove_id(id, p.inv.count_of(id))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	GhostPlan.stop()
	GhostPlan.team_reset()
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	p0.invuln = 1.0e9
	ok("клиент на площадке", await teleport_proxy(p0, surface_stand(spot.x)))
	_strip(p0)
	share_put("plan", {"a": [spot.x, spot.y]})
	var host_fish: int = Profile.read_fish()
	var peer: int = p0.peer_id
	await barrier("plan")

	await barrier("ghost", -1, 30.0)
	ok("хост: призрак клиента дошёл", await wait_until(func() -> bool: return SchemeKit.ghost_of(p0) != null, WAIT))
	await barrier("seen")
	await barrier("bought", -1, 30.0)
	ok("хост: детали в рюкзаке героя клиента, кошелёк хоста цел", _all(p0) and Profile.read_fish() == host_fish, str(_parts(p0)))
	_strip(p0)
	await barrier("checked", -1, 30.0)

	# Призрак у хоста пропал, а у клиента ещё стоит: заказ опоздал.
	GhostPlan.peer_gone(peer)
	await barrier("lost")
	await barrier("refused", -1, 30.0)
	ok("хост: без призрака деталей не выдал", not _all(p0), str(_parts(p0)))
	await barrier("done", -1, 30.0)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	GhostPlan.stop()
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("a"):
		ok("c%d: план получен" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	player.invuln = 1.0e9
	var a: Vector2i = Vector2i(int(plan["a"][0]), int(plan["a"][1]))
	Game.fish_in_scenario = true
	Profile.spend_fish(Profile.read_fish())
	Profile.add_fish(WALLET)
	await wait(0.5)
	ok("c%d: деталей ещё нет" % i, not _all(player), str(_parts(player)))
	GhostPlan.start(_scheme(), a + Vector2i(2, -1))
	var cost: int = SchemeKit.cost(SchemeKit.parts_of(SchemeGoal._lack(GhostPlan.active, player.inv)))
	await barrier("ghost")
	await barrier("seen", -1, 30.0)
	player.scheme_kit_buy()
	ok("c%d: детали пришли от хоста, рыбок меньше на цену" % i, await wait_until(func() -> bool: return _all(player), WAIT)
			and cost > 0 and Game.wallet() == WALLET - cost, "цена %d, рыбок %d, деталей %s" % [cost, Game.wallet(), _parts(player)])
	ok("c%d: в ленте — что прислали" % i, await wait_until(func() -> bool: return note_has("Рыжик-кузнец прислал детали"), WAIT))
	player.scheme_kit_buy()
	await wait(0.5)
	ok("c%d: всё есть — второй заказ ничего не стоит" % i, Game.wallet() == WALLET - cost, str(Game.wallet()))
	await barrier("bought")
	await barrier("checked", -1, 30.0)
	await wait_until(func() -> bool: return not _all(player), WAIT)

	await barrier("lost", -1, 30.0)
	Profile.add_fish(cost)
	player.scheme_kit_buy()
	ok("c%d: призрака у хоста нет — рыбки вернулись, сказано почему" % i, await wait_until(func() -> bool:
		return note_has("Заказ не принят — рыбки вернулись"), WAIT) and Game.wallet() == WALLET, str(Game.wallet()))
	await barrier("refused")
	GhostPlan.stop()
	Game.fish_in_scenario = false
	await barrier("done")
	finish()
