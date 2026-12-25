extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_cargo_buy: груз котолёта за рыбки по сети (CargoBuy, StoragePanel; docs/rocket.md, «Докупить груз»; #1875).
##
## Рыбки живут в профиле игрока — у клиента, склад — у хоста. Клиент жмёт цену у строки, платит из своего
## кошелька и шлёт хосту заказ (InvOp.NEURON, ACT_BUY); хост считает недостающее сам и кладёт в сундук.
## Проверки:
##  * рыбок у клиента меньше на цену, строка собрана в сундуке хоста, кошелёк хоста не тронут;
##  * посылка одна на мир за смену: вторую клиент даже не оплачивает;
##  * груз на складе вырос, пока заказ шёл, — цена другая: хост отказал, рыбки вернулись.

const WAIT: float = 8.0
const BARS: Array[String] = ["cb_plan", "cb_bought", "cb_again", "cb_late", "cb_done"]
const WALLET: int = 150
## Что покупает клиент и что пробует купить второй раз.
const FIRST: int = IDs.I.STONE
const SECOND: int = IDs.I.COAL


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _in(chest: Chest, id: int) -> int:
	var n: int = 0
	for s in chest.slots:
		if s.id == id:
			n += s.count
	return n


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var v: Voyage = Game.voyage
	var guest: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	var box: Vector2i = spot + Vector2i(1, 0)
	if guest == null or spot.x < 0 or not MachineBase.place_machine("Storage", spot) or not MachineBase.place_machine("Chest", box):
		ok("хост: доска склада и сундук", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	guest.invuln = 1.0e9
	var chest: Chest = World.machines.get(box) as Chest
	for id in v.cargo_need:
		guest.inv.remove_id(int(id), guest.inv.count_of(int(id)))
	ok("хост: клиент у доски склада", await teleport_proxy(guest, World.cell_to_world(spot), 6.0))
	v.bought_day = -1
	v._recount()
	var purse: int = Profile.read_fish()
	await barrier("cb_plan")

	await barrier("cb_bought", -1, 40.0)
	ok("хост: строка в сундуке склада, кошелёк хоста цел", _in(chest, FIRST) == int(v.cargo_need[FIRST])
			and Profile.read_fish() == purse and v.bought_day == Game.day_number, "%d из %d" % [_in(chest, FIRST), int(v.cargo_need[FIRST])])
	await barrier("cb_again", -1, 40.0)
	ok("хост: второй посылки не было", _in(chest, SECOND) == 0, str(_in(chest, SECOND)))

	# Снова можно, но у клиента копия склада устарела: заплатит не ту цену.
	v.bought_day = -1
	await barrier("cb_late", -1, 40.0)
	ok("хост: чужая цена — ничего не выдал", _in(chest, SECOND) == 0 and v.bought_day == -1, str(_in(chest, SECOND)))
	await barrier("cb_done", -1, 30.0)
	for c in [box, spot]:
		var m = World.machines.get(c)
		if m != null and is_instance_valid(m):
			m.dismantle()
	v.reset_world()
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("cb_plan")
	var v: Voyage = Game.voyage
	player.invuln = 1.0e9
	Game.fish_in_scenario = true
	Profile.spend_fish(Profile.read_fish())
	Profile.add_fish(WALLET)
	var ready: bool = await wait_until(func() -> bool:
		return CargoBuy.cost(v, FIRST, player.inv) == CargoBuy.price(FIRST, int(v.cargo_need.get(FIRST, 0))) and CargoBuy.open_here(v), WAIT)
	UI.storage.open(player)
	var sum: int = CargoBuy.cost(v, FIRST, player.inv)
	ok("c%d: у строки груза есть цена" % i, ready and sum > 0, "%d, доска %s" % [sum, v.board_cell])
	UI.storage.click(UI.storage.buy_rect(FIRST).get_center())
	ok("c%d: первое нажатие только спрашивает" % i, Game.wallet() == WALLET, UI.storage.note)
	UI.storage.click(UI.storage.buy_rect(FIRST).get_center())
	ok("c%d: строка собрана, рыбок меньше на цену" % i, await wait_until(func() -> bool:
		return int(v.cargo_have.get(FIRST, 0)) == int(v.cargo_need[FIRST]), WAIT) and Game.wallet() == WALLET - sum,
			"цена %d, рыбок %d, %s" % [sum, Game.wallet(), v.cargo_have])
	ok("c%d: окно говорит, что пришло" % i, await wait_until(func() -> bool:
		return UI.storage.note.begins_with("Посылка пришла на склад"), WAIT), UI.storage.note)
	ok("c%d: посылка смены видна клиенту" % i, await wait_until(func() -> bool:
		return CargoBuy.spent_today(v), WAIT), "%d / %d" % [v.bought_day, Game.day_number])
	await barrier("cb_bought")

	UI.storage.click(UI.storage.buy_rect(SECOND).get_center())
	UI.storage.click(UI.storage.buy_rect(SECOND).get_center())
	await wait(0.5)
	ok("c%d: вторая посылка за смену — отказ до оплаты" % i, Game.wallet() == WALLET - sum
			and UI.storage.note.contains("после рассвета"), UI.storage.note)
	await barrier("cb_again")

	ok("c%d: хост снова разрешил" % i, await wait_until(func() -> bool: return not CargoBuy.spent_today(v), WAIT))
	# Клиент платит по неверной копии склада: думает, что половина угля уже есть, — у хоста его нет.
	var half: int = int(v.cargo_need[SECOND]) / 2
	v.cargo_have[SECOND] = half
	var before: int = Game.wallet()
	var said: Array = [""]
	player.cargo_buy(SECOND, func(text: String) -> void: said[0] = text)
	var paid: int = before - Game.wallet()
	ok("c%d: цена не сошлась — рыбки вернулись" % i, await wait_until(func() -> bool:
		return String(said[0]).begins_with("Посылка не вышла"), WAIT) and paid > 0 and Game.wallet() == before,
			"платил %d, рыбок %d, «%s»" % [paid, Game.wallet(), said[0]])
	await barrier("cb_late")
	UI.storage.close()
	Game.fish_in_scenario = false
	await barrier("cb_done")
	finish()
