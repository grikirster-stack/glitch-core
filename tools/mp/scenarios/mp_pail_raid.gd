extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_pail_raid (docs/workers.md § 8): ночью тень таскает рыбки из копилки героя клиента.
##
## Кражу считает хост. Хост ставит клиенту копилку с рыбками и ночью выпускает у неё тень.
## Клиент видит, что рыбок стало меньше, над тенью — рыбку (флаг пакета фантома), слышит,
## как её прогнать, а в книге рыбок у него появляется графа «тени». Хост прогоняет тень —
## рыбки снова в копилке, клиенту сказано, запись в книге убавилась.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "stolen", "seen", "back", "done"]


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
	Game.time_of_day = minf(0.99, Balance.NIGHT_START + 0.05)
	Game.farm.clear()
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var uid: int = WormPets.uid_of(p0)
	var pail_c: Vector2i = spot + Vector2i(2, 0)
	MachineBase.place_machine("Pail", pail_c)
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	pail.stamp(p0)
	pail.put(10)
	share_put("plan", {"pail": [pail_c.x, pail_c.y]})
	await barrier("plan")

	# --- Тень у копилки клиента.
	var made: Array = Threat.spawn_phantom("shade", pail.global_position + Vector2(10.0, -4.0))
	var shade: Phantom = made[0] as Phantom if not made.is_empty() else null
	var aimed: bool = shade != null and await wait_until(func() -> bool: return shade.target_machine == pail, 4.0)
	if shade != null:
		shade._drain_t = 0.1
	var stolen: bool = shade != null and await wait_until(func() -> bool: return shade.loot_fish == 1, 4.0)
	ok("хост: тень вытащила рыбку из копилки клиента, кража — в его книге", aimed and stolen and pail.fish == 9
			and int(Farm.ledger(uid, Game.day_number)["now"][Farm.LED_LOST]) == 1, "в копилке %d" % pail.fish)
	await barrier("stolen")
	await barrier("seen", -1, 40.0)

	# --- Хост прогоняет тень (как сирена и звон сторожа): рыбка возвращается.
	if shade != null and is_instance_valid(shade):
		shade.force_flee(5.0, pail.global_position)
	ok("хост: тень бросила рыбку — она снова в копилке", pail.fish == 10
			and int(Farm.ledger(uid, Game.day_number)["now"][Farm.LED_LOST]) == 0)
	await barrier("back")
	await barrier("done", -1, 40.0)
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p):
			p.queue_free()
	Game.farm.clear()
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
	if not (plan is Dictionary) or not (plan as Dictionary).has("pail"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var pail_c: Vector2i = Vector2i(int(plan["pail"][0]), int(plan["pail"][1]))
	var came: bool = await wait_until(func() -> bool:
		var m = World.machines.get(pail_c)
		return m is FishPail and (m as FishPail).fish == 10, WAIT)
	ok("c0: своя копилка с рыбками пришла клиенту", came)
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	if pail == null:
		await _skip(BARS.slice(1))
		finish()
		return

	# --- Тень таскает рыбки.
	await barrier("stolen", -1, 40.0)
	var less: bool = await wait_until(func() -> bool: return pail.fish == 9, WAIT)
	var told: bool = await wait_until(func() -> bool: return note_has("Тень таскает рыбки из копилки"), WAIT)
	ok("c0: в копилке стало меньше, хозяину сказано, как прогнать тень", less and told)
	var carrying: bool = await wait_until(func() -> bool: return _loot_shades() == 1, WAIT)
	ok("c0: над тенью у клиента — рыбка (флаг пакета фантома)", carrying, "теней с добычей %d" % _loot_shades())
	var led: bool = await wait_until(func() -> bool: return int(Game.farm_led["now"][Farm.LED_LOST]) == 1, WAIT)
	ok("c0: в книге рыбок клиента видна потеря из копилки", led
			and FarmBoard.led_line(Game.farm_led, "now").contains("потери в копилках −1"),
			FarmBoard.led_line(Game.farm_led, "now"))
	await barrier("seen")

	# --- Тень прогнали.
	await barrier("back", -1, 40.0)
	var back: bool = await wait_until(func() -> bool: return pail.fish == 10 and _loot_shades() == 0, WAIT)
	var said: bool = await wait_until(func() -> bool: return note_has("Тень бросила рыбки"), WAIT)
	var cleared: bool = await wait_until(func() -> bool: return int(Game.farm_led["now"][Farm.LED_LOST]) == 0, WAIT)
	ok("c0: тень прогнали — рыбка снова в копилке, хозяину сказано, запись в книге убавилась", back and said and cleared,
			"в копилке %d, книга %s" % [pail.fish, str(Game.farm_led["now"])])
	await barrier("done")
	finish()


func _loot_shades() -> int:
	var n: int = 0
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p) and int(p.get("loot_fish")) > 0:
			n += 1
	return n
