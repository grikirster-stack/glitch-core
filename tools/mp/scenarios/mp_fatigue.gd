extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_fatigue: усталость и сон по сети.
##
## Усталость героя клиента копит прокси на хосте и шлёт владельцу в OWN (байт отдыха,
## OF_SLEEP). Хост доводит клиента 0 до предела — прокси валится с ног: у клиента 0 свой
## герой спит и не ходит, у клиента 1 марионетка лежит (PF2_SLEEP). Отдохнул — встал у
## всех. Потом лежанка: клиент 0 жмёт E — прокси засыпает на лежанке, владелец ложится
## на неё сам (позицию ведёт он), прыжок будит.


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	Game.fatigue_in_scenario = true
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	if p0 == null or p1 == null:
		finish()
		return
	var sx: int = clampi(flat_cell().x, 20, World.W - 60)   # на суше: в озере котик с ног не валится
	player.global_position = surface_stand(sx - 6)
	player.vel = Vector2.ZERO
	ok("клиент 0 переставлен", await teleport_proxy(p0, surface_stand(sx)))
	ok("клиент 1 переставлен", await teleport_proxy(p1, surface_stand(sx + 4)))
	await wait(0.5)
	p0.fatigue = Balance.FATIGUE_MAX - 0.05
	ok("хост: прокси клиента 0 свалился с ног и спит", await wait_until(func() -> bool:
		return p0.sleeping and not p0.sleep_bed, 4.0))
	await barrier("collapse")
	await barrier("seen", -1, 12.0)
	p0.fatigue = Balance.SLEEP_GROUND_WAKE + 0.3
	ok("хост: отдохнул — прокси встал", await wait_until(func() -> bool: return not p0.sleeping, 3.0))
	await barrier("woke")
	# Лежанка рядом с клиентом 0.
	var c0: Vector2i = World.world_to_cell(p0.global_position)
	var bed_cell: Vector2i = Vector2i(c0.x + 1, c0.y)
	World.set_tile(bed_cell.x, bed_cell.y, IDs.T.AIR)
	ok("хост: лежанка поставлена", MachineBase.place_machine("CatBed", bed_cell), str(bed_cell))
	p0.fatigue = 80.0
	share_put("bed", [bed_cell.x, bed_cell.y])
	await barrier("bed")
	ok("хост: E клиента — прокси уснул на лежанке", await wait_until(func() -> bool:
		return p0.sleeping and p0.sleep_bed, 6.0))
	await barrier("slept", -1, 12.0)
	ok("хост: прыжок клиента — прокси проснулся", await wait_until(func() -> bool: return not p0.sleeping, 6.0))
	await barrier("up", -1, 12.0)
	await barrier("done")
	share_clear(["bed"])
	Game.fatigue_in_scenario = false
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	Game.fatigue_in_scenario = true
	await barrier("in")
	await barrier("collapse")
	if i == 0:
		ok("c0: свой герой спит (OF_SLEEP), усталость с хоста", await wait_until(func() -> bool:
			return player.sleeping and player.fatigue > 90.0, 4.0), "усталость %.0f" % player.fatigue)
		var x0: float = player.global_position.x
		hold(KEY_D)
		await wait(0.6)
		release(KEY_D)
		ok("c0: спящий не ходит", absf(player.global_position.x - x0) < 2.0, "сдвиг %.1f" % (player.global_position.x - x0))
	else:
		var pup: Player = hero_of(0)
		ok("c1: марионетка клиента 0 лежит и спит (PF2_SLEEP)", await wait_until(func() -> bool:
			return pup != null and pup.sleeping, 4.0))
	await barrier("seen", -1, 12.0)
	await barrier("woke")
	if i == 0:
		ok("c0: встал вместе с прокси", await wait_until(func() -> bool: return not player.sleeping, 3.0))
	else:
		var pup2: Player = hero_of(0)
		ok("c1: марионетка встала", await wait_until(func() -> bool: return pup2 != null and not pup2.sleeping, 3.0))
	await barrier("bed")
	if i == 0:
		var b = share_get("bed")
		var bed_cell: Vector2i = Vector2i(int(b[0]), int(b[1])) if b is Array else Vector2i(-1, -1)
		ok("c0: лежанка пришла с хоста", await wait_until(func() -> bool:
			return World.machines.get(bed_cell) is CatBed, 4.0))
		for k in player.inv.hotbar_size:
			if player.inv.slots[k].is_empty():
				player.inv.selected = k
				break
		var bed: CatBed = World.machines.get(bed_cell) as CatBed
		if bed != null:
			aim(bed.global_position)
			await wait(0.2)
			hold(KEY_E)
			await wait(0.15)
			release(KEY_E)
			ok("c0: уснул на лежанке и лёг на неё", await wait_until(func() -> bool:
				return player.sleeping and player.sleep_bed \
						and player.global_position.distance_to(bed.sleep_spot()) < 3.0, 4.0),
					"%.1f px" % player.global_position.distance_to(bed.sleep_spot()))
	await barrier("slept", -1, 12.0)
	if i == 0:
		await wait(0.4)
		hold(KEY_SPACE)
		await wait(0.15)
		release(KEY_SPACE)
		ok("c0: прыжок — проснулся", await wait_until(func() -> bool: return not player.sleeping, 4.0))
		clear_input()
	await barrier("up", -1, 12.0)
	await barrier("done")
	Game.fatigue_in_scenario = false
	finish()
