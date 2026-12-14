extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_lava_quench (#1035, #1031; docs/adr/0001-core-loop.md, § 4.11): ведро воды на лаву у
## героя клиента.
##
## Воду и лаву считает хост. Хост делает у клиента каменную чашу с лавой и кладёт ему два
## ведра воды. Клиент наводит полное ведро на саму лаву и жмёт ПКМ: у хоста четыре клетки
## лавы застыли в ряд, вода ушла паром вся, ведро героя пустое. Клиенту приходят те же клетки —
## и у него они шипят и парят сами (World.lava_hiss из тех же клеток, новых сообщений нет);
## подсказку про пар получает он, а не хост.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "poured", "done"]
## Чаша: столько клеток лавы в ширину, две в глубину; левый край — в двух клетках от героя.
const POOL: int = 6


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
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	# Каменная чаша справа от героя, в ней лава POOL × 2.
	var x0: int = spot.x + 2
	for x in range(x0 - 1, x0 + POOL + 1):
		for y in range(spot.y + 1, spot.y + 4):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(x0, x0 + POOL):
		for y in [spot.y + 1, spot.y + 2]:
			World.set_tile(x, y, IDs.T.LAVA)
	p0.inv.remove_id(IDs.I.BUCKET, p0.inv.count_of(IDs.I.BUCKET))
	p0.inv.remove_id(IDs.I.BUCKET_WATER, p0.inv.count_of(IDs.I.BUCKET_WATER))
	p0.inv.add(IDs.I.BUCKET_WATER, 2)
	p0.remove_meta("quench_taught")
	await wait(0.6)
	var lava_cell: Vector2i = Vector2i(x0 + 1, spot.y + 1)
	share_put("plan", {"lava": [lava_cell.x, lava_cell.y], "x0": x0})
	await barrier("plan")

	var boiled: int = World.water_boiled
	var hisses: int = World.lava_hisses
	var told: int = _notes("уходит паром")
	await barrier("poured", -1, 40.0)
	var stone: int = _top_stone(x0, spot.y + 1)
	var most: int = World.FLUID_MAX / Balance.LAVA_QUENCH_WATER
	ok("хост: ведро клиента остудило четыре клетки лавы в ряд", stone == most and World.lava_hisses == hisses + most,
			"камня %d, шипений %d" % [stone, World.lava_hisses - hisses])
	ok("хост: вода ушла паром вся, ведро героя клиента пустое", World.water_boiled - boiled == World.FLUID_MAX
			and _wet(x0, spot.y) == 0 and p0.inv.count_of(IDs.I.BUCKET_WATER) == 1 and p0.inv.count_of(IDs.I.BUCKET) == 1,
			"паром %d, воды у чаши %d" % [World.water_boiled - boiled, _wet(x0, spot.y)])
	ok("хост: подсказка про пар — клиенту, а не хосту", _notes("уходит паром") == told)
	await barrier("done")
	share_clear(["plan"])
	finish()


## Сколько клеток верхнего ряда чаши — камень.
func _top_stone(x0: int, y: int) -> int:
	var n: int = 0
	for x in range(x0, x0 + POOL):
		if World.get_tile(x, y) == IDs.T.STONE:
			n += 1
	return n


## Порций воды над чашей и вокруг неё.
func _wet(x0: int, y: int) -> int:
	var n: int = 0
	for x in range(x0 - 3, x0 + POOL + 3):
		for dy in range(-3, 1):
			n += World.fluid_level(Vector2i(x, y + dy))
	return n


## Сколько строк HUD содержат part.
func _notes(part: String) -> int:
	var n: int = 0
	for note in UI.hud.notes:
		if String(note.get("text", "")).contains(part):
			n += 1
	return n


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("lava"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var lava_cell: Vector2i = Vector2i(int(plan["lava"][0]), int(plan["lava"][1]))
	var x0: int = int(plan["x0"])
	var ready: bool = await wait_until(func() -> bool:
		return World.get_tile_v(lava_cell) == IDs.T.LAVA and player.inv.count_of(IDs.I.BUCKET_WATER) == 2, WAIT)
	ok("c0: лава чаши и два ведра воды пришли клиенту", ready, "вёдер воды %d" % player.inv.count_of(IDs.I.BUCKET_WATER))
	var fx: WorldFX = UI.world_fx
	var hisses: int = World.lava_hisses
	var heard: int = World.lava_hiss_heard
	var steams: int = fx.stat_lava_steams if fx != null else 0

	# --- Полное ведро — на саму лаву.
	_select(IDs.I.BUCKET_WATER)
	aim(World.cell_to_world(lava_cell))
	var hint: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == HUD.HINT_BUCKET_POUR, 3.0)
	ok("c0: полное ведро достаёт до самой лавы", hint and player.can_bucket_at(lava_cell), "«%s»" % UI.hud.hint_text)
	await _rmb()
	var poured: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.BUCKET_WATER) == 1 and player.inv.count_of(IDs.I.BUCKET) == 1, WAIT)
	var most: int = World.FLUID_MAX / Balance.LAVA_QUENCH_WATER
	var cooled: bool = await wait_until(func() -> bool: return _top_stone(x0, lava_cell.y) == most, WAIT)
	ok("c0: ПКМ — ведро пустое (INV), четыре клетки лавы стали камнем и у клиента", poured and cooled,
			"камня %d" % _top_stone(x0, lava_cell.y))
	await wait(0.3)
	ok("c0: клетки пришли от хоста — и зашипели у клиента сами: пар поднялся", World.lava_hisses == hisses + most
			and World.lava_hiss_heard > heard and fx != null and fx.stat_lava_steams > steams,
			"шипений %d, вслух %d, пар %d → %d" % [World.lava_hisses - hisses, World.lava_hiss_heard - heard, steams,
			fx.stat_lava_steams if fx != null else -1])
	var told: bool = await wait_until(func() -> bool: return note_has("уходит паром"), WAIT)
	ok("c0: клиенту сказано, что вода остудила лаву и ушла паром", told)
	await barrier("poured")
	clear_input()
	await barrier("done")
	finish()


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if not player.inv.slots[k].is_empty() and player.inv.slots[k].id == id:
			player.inv.selected = k
			return


func _rmb() -> void:
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
