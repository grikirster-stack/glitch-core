extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_rental: прокат курорта по сети (docs/ski.md) — срок, хозяин и выручка.
##
## Хост ставит прокат и становится его хозяином. Клиент видит чужой прокат и цену, берёт
## санки за рыбки из своего кошелька: хост кладёт прокатную копию его герою (INV), шлёт
## остаток срока (Ev.RENT), а рыбки гостя отдаёт хозяину. Срок кончается у хоста — санки
## у клиента пропадают. Хозяин гибнет — прокат ничей, об этом слышит вся команда; клиент
## занимает его командой (InvOp.NEURON) и берёт снаряжение уже бесплатно.

const WAIT: float = 8.0
const BARS: Array = ["plan", "rented", "gone", "freed", "claimed", "done"]


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var me: Player = Game.local_player
	var spot: Vector2i = flat_cell()
	if p0 == null or me == null or spot.x < 0:
		ok("прокси клиента, хозяин и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	Game.rent_minutes = 10
	Game.rentals_max = 1
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var rc: Vector2i = spot + Vector2i(1, 0)
	for k in 3:
		World.set_tile(rc.x, rc.y - k, IDs.T.AIR)
	MachineBase.place_machine("SkiRental", rc)
	var m: SkiRental = World.machines.get(rc) as SkiRental
	if m == null:
		ok("прокат поставлен", false)
		await _skip(BARS)
		finish()
		return
	m.stamp(me)
	ok("хост: прокат его, второй сверх предела не поставить", m.mine(me) and not m.vacant()
			and Tr.shown(SkiRental.limit_denial()) != "", Tr.shown(SkiRental.limit_denial()))
	await wait(0.6)
	share_put("rental", [rc.x, rc.y])
	await barrier("plan")

	# --- Гость берёт санки: рыбки — хозяину.
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	await barrier("rented", -1, 40.0)
	ok("хост: у героя клиента прокатные санки и срок", p0.inv.count_of(IDs.I.RENT_SLED) == 1
			and p0.rent_seconds(IDs.I.SLED) > 500.0, "срок %.0f с" % p0.rent_seconds(IDs.I.SLED))
	ok("хост: рыбки гостя пришли хозяину", await wait_until(func() -> bool:
		return Profile.read_fish() == fish0 + SkiRental.price(IDs.I.SLED), WAIT),
			"%d → %d" % [fish0, Profile.read_fish()])
	Game.fish_in_scenario = false

	# --- Срок вышел: считает хост.
	p0.rent_left[IDs.I.SLED] = 0.3
	await barrier("gone", -1, 40.0)
	ok("хост: срок вышел — санок у героя клиента нет", p0.inv.count_of(IDs.I.RENT_SLED) == 0
			and p0.rent_seconds(IDs.I.SLED) == 0.0)

	# --- Хозяин погиб: прокат ничей.
	var home: Vector2 = me.global_position
	me.invuln = 0.0
	me.damage(1.0e6, Vector2.ZERO, "fall")
	await wait(0.3)
	ok("хост: хозяин погиб — прокат ничей", me.dead and m.vacant() and not m.mine(me))
	await barrier("freed", -1, 40.0)
	await barrier("claimed", -1, 40.0)
	ok("хост: прокат занял клиент и взял санки бесплатно", m.owner_hero() == p0 and m.mine(p0)
			and p0.inv.count_of(IDs.I.RENT_SLED) == 1)
	if me.dead:
		me.respawn_at(home)
	me.invuln = 1.0e9
	await barrier("done")
	share_clear(["rental"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var s = share_get("rental")
	if not (s is Array):
		ok("c0: место проката пришло", false)
		for b in BARS.slice(1):
			await barrier(String(b))
		finish()
		return
	var rc: Vector2i = Vector2i(int(s[0]), int(s[1]))
	ok("c0: прокат пришёл", await wait_until(func() -> bool: return World.machines.get(rc) is SkiRental, WAIT))
	var m: SkiRental = World.machines.get(rc) as SkiRental
	if m == null:
		for b in BARS.slice(1):
			await barrier(String(b))
		finish()
		return
	var price: int = SkiRental.price(IDs.I.SLED)
	ok("c0: прокат чужой, цена — рыбки, срок с хоста", await wait_until(func() -> bool:
		return not m.vacant() and not m.mine(player), WAIT) and m.price_for(player, IDs.I.SLED) == price
			and m.minutes() == 10, "«%s», %d мин" % [m.hint(), m.minutes()])

	# --- Берёт санки за свои рыбки.
	Game.fish_in_scenario = true
	Profile.add_fish(10)
	var fish0: int = Profile.read_fish()
	aim(World.cell_to_world(rc))
	var at_rental: bool = await wait_until(func() -> bool:
		return String(player.interact_target().get("kind", "")) == Player.ET_RENTAL, 3.0)
	await _press_e()
	ok("c0: взял санки — прокатная копия пришла (INV), срок пришёл (Ev.RENT)", at_rental and await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.RENT_SLED) == 1 and player.rent_seconds(IDs.I.SLED) > 500.0, WAIT),
			"санок %d, срок %.0f с" % [player.inv.count_of(IDs.I.RENT_SLED), player.rent_seconds(IDs.I.SLED)])
	ok("c0: рыбки ушли из своего кошелька", Profile.read_fish() == fish0 - price, "%d → %d" % [fish0, Profile.read_fish()])
	await _press_e()
	await wait(0.4)
	ok("c0: срок большой — второе E рыбок не берёт", Profile.read_fish() == fish0 - price and note_has("Продлить"))
	await barrier("rented", -1, 40.0)

	# --- Срок вышел у хоста.
	ok("c0: срок вышел — санки ушли, остатка нет, сказано почему", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.RENT_SLED) == 0 and player.rent_seconds(IDs.I.SLED) == 0.0, WAIT)
			and note_has("Срок проката вышел"))
	await barrier("gone", -1, 40.0)

	# --- Хозяин погиб: прокат ничей — занять.
	await barrier("freed", -1, 40.0)
	ok("c0: хозяин погиб — прокат ничей, слышит вся команда", await wait_until(func() -> bool:
		return m.vacant(), WAIT) and note_has("ничей"), "«%s»" % m.hint())
	await _press_e()
	ok("c0: E — занял прокат, он мой", await wait_until(func() -> bool: return m.mine(player), WAIT)
			and await wait_until(func() -> bool: return note_has("Прокат теперь твой"), WAIT), "«%s»" % m.hint())
	var fish1: int = Profile.read_fish()
	await _press_e()
	ok("c0: в своём прокате санки бесплатно", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.RENT_SLED) == 1, WAIT) and Profile.read_fish() == fish1,
			"рыбок %d → %d" % [fish1, Profile.read_fish()])
	Game.fish_in_scenario = false
	await barrier("claimed", -1, 40.0)
	clear_input()
	await barrier("done")
	finish()


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
