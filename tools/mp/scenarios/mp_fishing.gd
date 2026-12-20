extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_fishing (docs/workers.md § 4, этап 3 хозяйства): рыбалка героя клиента.
##
## Запас рыбы в водоёме считает хост. Хост копает у клиента пруд, выпускает в него рыбу и
## ставит на берегу удочку. Клиент видит запас в подсказке, закидывает по E, а когда клюёт —
## по E тянет: рыбка приходит в его кошелёк, запас у всех на одну меньше. Рано нажал — леска
## смотана. Рыбка лапками (команда InvOp.FISH) — из того же запаса дикого озера: берёт хост.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "cast", "bite", "caught", "early", "hand", "done"]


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
	Game.waters_key = ""
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	# Пруд 4×2 справа от героя, удочка — на берегу между ними.
	var rod_c: Vector2i = spot + Vector2i(1, 0)
	for x in range(spot.x + 2, spot.x + 6):
		for y in [spot.y + 1, spot.y + 2]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
	MachineBase.place_machine("Rod", rod_c)
	var rod: WorkRod = World.machines.get(rod_c) as WorkRod
	rod.stamp(p0)
	await wait(0.5)
	var pond: Dictionary = Fishery.body_at(Vector2i(spot.x + 2, spot.y + 1))
	Fishery.add(pond, 4)
	rod._look()
	# Проверяем эту же удочку и запас, пока хозяин пруда в игре.
	Fishery.claim(pond, WormPets.uid_of(player))
	rod.interact(p0)
	rod._midway()
	ok("пруд хоста закрыт и для гостя, и для работника его удочки",
			rod.cast == WorkRod.Cast.IDLE and rod.work_why() == Workplace.Why.LOCKED
			and rod._carry == 0 and Fishery.count(pond) == 4)
	pond["owner"] = -1
	ok("хост: пруд у удочки клиента — 8 клеток воды, 4 рыбы", int(pond.get("cells", 0)) == 8 and rod.fish_n == 4
			and rod.fish_cap == 4 and rod.water == Vector2i(1, 1), str(pond))
	share_put("plan", {"rod": [rod_c.x, rod_c.y]})
	await barrier("plan")

	# --- Клиент закидывает; хост торопит поклёвку.
	await barrier("cast", -1, 40.0)
	ok("хост: E клиента закинуло удочку", rod.cast == WorkRod.Cast.CAST, "заброс %d" % rod.cast)
	rod._cast_t = 0.05
	var bite: bool = await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.BITE, 3.0)
	rod._cast_t = 30.0
	ok("хост: клюёт", bite)
	await barrier("bite")
	await barrier("caught", -1, 40.0)
	ok("хост: клиент вытянул рыбку — в пруду три, леска смотана", rod.cast == WorkRod.Cast.IDLE and Fishery.count(pond) == 3,
			"рыб %d, заброс %d" % [Fishery.count(pond), rod.cast])
	await barrier("early", -1, 40.0)
	ok("хост: ранний рывок рыбу не тратит", Fishery.count(pond) == 3 and rod.cast == WorkRod.Cast.IDLE)

	# --- Рыбка лапками в диком озере: запас — у хоста.
	var lake_ok: bool = not World.lakes.is_empty()
	share_put("lake", lake_ok)
	var before: int = 0
	if lake_ok:
		var l: Array = World.lakes[0]
		ok("хост: клиент у дикого озера", await teleport_proxy(p0, World.cell_to_world(Vector2i(int(l[0]) - 1, int(l[2]) - 1))))
		before = Fishery.count(Fishery.wild(0))
	await barrier("hand", -1, 40.0)
	if lake_ok:
		ok("хост: рыбка лапками взята из запаса озера", Fishery.count(Fishery.wild(0)) == before - 1,
				"%d → %d" % [before, Fishery.count(Fishery.wild(0))])
	await barrier("done")
	share_clear(["plan", "lake"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("rod"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var rod_c: Vector2i = Vector2i(int(plan["rod"][0]), int(plan["rod"][1]))
	ok("c0: удочка пришла клиенту", await wait_until(func() -> bool: return World.machines.get(rod_c) is WorkRod, WAIT))
	var rod: WorkRod = World.machines.get(rod_c) as WorkRod
	if rod == null:
		await _skip(BARS.slice(1))
		finish()
		return
	var seen: bool = await wait_until(func() -> bool: return rod.fish_n == 4 and rod.fish_cap == 4 and rod.water == Vector2i(1, 1), WAIT)
	ok("c0: запас пруда и место поплавка пришли с хоста, подсказка зовёт закинуть", seen
			and rod.logic_hint() == "[E] — закинуть удочку: рыбы 4 из 4", "«%s»" % rod.logic_hint())
	ok("c0: вода пруда пришла клиенту", await wait_until(func() -> bool:
		return World.get_tile_v(rod_c + Vector2i(1, 1)) == IDs.T.WATER, WAIT))
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(rod_c))
	var at_rod: bool = await wait_until(func() -> bool:
		return String(player.interact_target().get("kind", "")) == Player.ET_WORKPLACE, 3.0)
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	await _press_e()
	var cast: bool = await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.CAST, WAIT)
	ok("c0: E закинуло удочку — поплавок на воде, сказано ждать", at_rod and cast and note_has("Удочка заброшена")
			and rod.logic_hint().begins_with("Жди"), "«%s»" % rod.logic_hint())
	await barrier("cast")
	await barrier("bite", -1, 40.0)
	var bite: bool = await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.BITE, WAIT)
	# Подсказка HUD пересчитывается не каждый кадр: ждём, пока она догонит.
	var pull: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — клюёт!"), 3.0)
	ok("c0: клюёт — видно клиенту, подсказка зовёт тянуть", bite and pull, "«%s»" % UI.hud.hint_text)
	await _press_e()
	var caught: bool = await wait_until(func() -> bool: return Profile.read_fish() == fish0 + 1 and rod.fish_n == 3, WAIT)
	ok("c0: вытянул — рыбка в своём кошельке, в пруду три, виден всплеск", caught and note_has("Рыбка поймана"),
			"рыбок %d → %d, рыб %d" % [fish0, Profile.read_fish(), rod.fish_n])
	await barrier("caught")
	# Рано: закинул и сразу дёрнул.
	await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.IDLE, WAIT)
	await _press_e()
	await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.CAST, WAIT)
	await _press_e()
	var early: bool = await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.IDLE and note_has("Рано!"), WAIT)
	ok("c0: дёрнул раньше поклёвки — леска смотана, рыбок не прибавилось", early and Profile.read_fish() == fish0 + 1)
	await barrier("early")

	# --- Лапками: живность своя, запас — общий.
	var lake_ok: bool = bool(await _shared("lake"))
	if lake_ok and World.water_life != null and is_instance_valid(World.water_life):
		await wait(0.6)
		var wl: WaterLife = World.water_life
		var fi: int = -1
		for i in wl.critters.size():
			if int(wl.critters[i]["lake"]) == 0 and float(wl.critters[i]["gone"]) <= 0.0:
				fi = i
				break
		var f1: int = Profile.read_fish()
		var said: String = wl.catch(fi, player) if fi >= 0 else "нет живности"
		var got: bool = await wait_until(func() -> bool: return Profile.read_fish() == f1 + 1, WAIT)
		ok("c0: рыбка лапками — ответ хоста: рыбка в кошельке, живность ушла, сказано, сколько осталось", said == "" and got
				and fi >= 0 and float(wl.critters[fi]["gone"]) > 0.0 and note_has("В озере осталось"),
				"«%s», рыбок %d → %d" % [said, f1, Profile.read_fish()])
	else:
		ok("c0: диких озёр в этом мире нет — лапками ловить негде", true)
	Game.fish_in_scenario = false
	await barrier("hand")
	clear_input()
	await barrier("done")
	finish()


## Значение общего ключа: ждём, пока хост его положит.
func _shared(key: String):
	await wait_until(func() -> bool: return share_get(key) != null, WAIT)
	return share_get(key)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
