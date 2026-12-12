extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_light_flower (docs/light-flower.md, ADR-018 § 4): цветок света у героя клиента.
##
## Рост считает хост. Хост сажает у клиента его росток (почти выросший) и светит в него
## красным лучом горелки. Клиент видит луч на ростке, рост и раскрывшийся цветок — из пакета
## сети, а не из своей трассировки; росток — его: стоит на его доске хозяйства. E у цветка —
## три красных лепестка приходят клиенту в рюкзак, цветок у обоих снова бутон.

const WAIT: float = 12.0
const BARS: Array[String] = ["plan", "grew", "picked", "done"]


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
	Game.light_blooms = 1
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	# Росток — справа вплотную к герою, горелка — ещё через две клетки, носиком к ростку.
	var bud_c: Vector2i = spot + Vector2i(1, 0)
	var burner_c: Vector2i = spot + Vector2i(4, 0)
	World.set_tile(bud_c.x, bud_c.y + 1, IDs.T.GRASS)
	ok("росток и горелка встали", LightBud.soil_denial(bud_c) == "" and MachineBase.place_machine("LightBud", bud_c)
			and MachineBase.place_machine("Burner", burner_c))
	var bud: LightBud = World.machines.get(bud_c) as LightBud
	var burner: Burner = World.machines.get(burner_c) as Burner
	bud.stamp(p0)
	bud.grow = 0.985
	bud.share[Beams.R] = 0.985
	bud.progress = bud.grow
	while burner.dir != 2:
		burner.turn()
	p0.inv.remove_id(IDs.I.PETAL_R, p0.inv.count_of(IDs.I.PETAL_R))
	share_put("plan", {"bud": [bud_c.x, bud_c.y]})
	await barrier("plan")
	burner.add_fuel(IDs.I.COAL, 2)
	var opened: bool = await wait_until(func() -> bool: return bud.bloom == Beams.R, WAIT)
	ok("хост: под красным лучом росток клиента раскрылся красным", opened, "луч %d, рост %.3f" % [bud.lit, bud.grow])
	await barrier("grew", -1, 40.0)
	await barrier("picked", -1, 40.0)
	ok("хост: клиент сорвал лепестки — они у его героя, цветок снова бутон", bud.bloom == 0 and bud.harvests == 1
			and p0.inv.count_of(IDs.I.PETAL_R) == Balance.LIGHT_BUD_PETALS, "лепестков %d" % p0.inv.count_of(IDs.I.PETAL_R))
	await barrier("done")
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
	if not (plan is Dictionary) or not (plan as Dictionary).has("bud"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var bud_c: Vector2i = Vector2i(int(plan["bud"][0]), int(plan["bud"][1]))
	var came: bool = await wait_until(func() -> bool: return World.machines.get(bud_c) is LightBud, WAIT)
	var bud: LightBud = World.machines.get(bud_c) as LightBud
	ok("c0: росток пришёл клиенту, и он — его", came and bud != null and bud.mine(player))
	if bud == null:
		await _skip(BARS.slice(1))
		finish()
		return
	var lit: bool = await wait_until(func() -> bool: return bud.lit == Beams.R or bud.bloom == Beams.R, WAIT)
	var opened: bool = await wait_until(func() -> bool: return bud.bloom == Beams.R, WAIT)
	ok("c0: луч на ростке и раскрывшийся красный цветок видны клиенту", lit and opened and bud.stage() == LightBud.STAGE_OPEN,
			"луч %d, цветок %d, рост %.3f" % [bud.lit, bud.bloom, bud.grow])
	# Росток — на доске хозяйства клиента: хозяин стоит рядом, цветок цветёт и светит.
	var row: Dictionary = {}
	var seen: bool = await wait_until(func() -> bool: return bud.seen, WAIT)
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) == "ЦВЕТЫ СВЕТА" and not (s["rows"] as Array).is_empty():
			row = s["rows"][0]
	ok("c0: цветок стоит на доске хозяйства клиента", seen and String(row.get("text", "")) == "цветёт и светит: красный", str(row))
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(bud_c))
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — сорвать лепестки: красный"), 4.0)
	ok("c0: плашка зовёт сорвать лепестки", hinted, "«%s»" % UI.hud.hint_text)
	await barrier("grew")
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	var picked: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.PETAL_R) == Balance.LIGHT_BUD_PETALS and bud.bloom == 0, WAIT)
	ok("c0: E у цветка — три красных лепестка в рюкзаке, цветок снова бутон, игроку сказано", picked and note_has("Сорвано")
			and bud.stage() == LightBud.STAGE_BUD, "лепестков %d, цветок %d" % [player.inv.count_of(IDs.I.PETAL_R), bud.bloom])
	await barrier("picked")
	clear_input()
	await barrier("done")
	finish()
