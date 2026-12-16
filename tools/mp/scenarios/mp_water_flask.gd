extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_water_flask (#1058, #967 п. 4; docs/adr/0029-cauldron.md, § 13): склянка воды у героя
## клиента — «остудить лаву издалека».
##
## Склянку считает хост: её бросает прокси героя клиента — туда, куда показывает курсор клиента.
## Хост строит у клиента каменную площадку с ванной лавы дальше лапы и кладёт ему две склянки
## воды. Клиент наводит курсор на лаву и жмёт ПКМ: у хоста склянка разбилась у лавы, две клетки
## застыли камнем, вода ушла паром, склянка ушла из рюкзака героя клиента. Клиент видит склянку
## в полёте марионеткой (строка звёздочки Msg.MOBS с флагом «склянка»), а когда строка пропала, —
## звон и брызги у себя; камень и рюкзак приходят как обычно — дельтами мира и INV.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "thrown", "done"]
## Ванна лавы: столько клеток в ширину, одна в глубину; левый край — в стольких клетках от героя
## (дальше лапы: Player.REACH — 5,6 клетки).
const LAVA_W: int = 4
const LAVA_AT: int = 6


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
	# Площадка: камень под лапами, воздух над ним, ванна лавы в LAVA_AT клетках справа.
	for x in range(spot.x - 2, spot.x + LAVA_AT + LAVA_W + 4):
		for y in range(spot.y - 6, spot.y + 1):
			World.set_tile(x, y, IDs.T.AIR)
		for y in range(spot.y + 1, spot.y + 4):
			World.set_tile(x, y, IDs.T.STONE)
	var x0: int = spot.x + LAVA_AT
	for x in range(x0, x0 + LAVA_W):
		World.set_tile(x, spot.y + 1, IDs.T.LAVA)
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	p0.inv.remove_id(IDs.I.FLASK_WATER, p0.inv.count_of(IDs.I.FLASK_WATER))
	p0.inv.add(IDs.I.FLASK_WATER, 2)
	await wait(0.6)
	var lava_cell: Vector2i = Vector2i(x0 + 1, spot.y + 1)
	share_put("plan", {"lava": [lava_cell.x, lava_cell.y], "x0": x0})
	await barrier("plan")

	var broke: int = WaterFlask.shattered
	var boiled: int = World.water_boiled
	var thrown: int = p0.flasks_thrown
	await barrier("thrown", -1, 40.0)
	var cells: int = Balance.FLASK_WATER / Balance.LAVA_QUENCH_WATER
	var at_lava: float = WaterFlask.last_at.distance_to(World.cell_to_world(lava_cell))
	ok("хост: склянку бросил прокси героя клиента — туда, куда показал клиент: разбилась у лавы",
			p0.flasks_thrown == thrown + 1 and WaterFlask.shattered == broke + 1 and at_lava < 28.0,
			"бросков %d, разбилось %d, от лавы %.0f px" % [p0.flasks_thrown - thrown, WaterFlask.shattered - broke, at_lava])
	ok("хост: %d клетки лавы камнем, вода ушла паром, склянка ушла из рюкзака героя клиента" % cells,
			_stone(x0, lava_cell.y) == cells and World.water_boiled - boiled == Balance.FLASK_WATER
			and p0.inv.count_of(IDs.I.FLASK_WATER) == 1,
			"камня %d, паром %d, склянок %d" % [_stone(x0, lava_cell.y), World.water_boiled - boiled,
			p0.inv.count_of(IDs.I.FLASK_WATER)])
	await barrier("done")
	share_clear(["plan"])
	finish()


## Сколько клеток ванны — камень.
func _stone(x0: int, y: int) -> int:
	var n: int = 0
	for x in range(x0, x0 + LAVA_W):
		if World.get_tile(x, y) == IDs.T.STONE:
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
		return World.get_tile_v(lava_cell) == IDs.T.LAVA and player.inv.count_of(IDs.I.FLASK_WATER) == 2, WAIT)
	ok("c0: ванна лавы и две склянки воды пришли клиенту", ready,
			"склянок %d" % player.inv.count_of(IDs.I.FLASK_WATER))
	var phs: NetPhantoms = np().phantoms
	var seen0: int = phs.flasks_seen_broken if phs != null else 0

	# --- Склянку — на лаву, дальше лапы.
	_select(IDs.I.FLASK_WATER)
	var target: Vector2 = World.cell_to_world(lava_cell) + Vector2(0.0, -7.0)
	aim(target)
	var hint: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == HUD.HINT_THROW_FLASK, 3.0)
	var far: float = target.distance_to(player.global_position)
	ok("c0: склянка воды в лапе — подсказка «бросить склянку»; лава дальше лапы", hint and far > Player.REACH,
			"«%s», до лавы %.0f px" % [UI.hud.hint_text, far])
	# Кнопку держим долю секунды (хост узнаёт о нажатии из пакета ввода) и всё это время следим за
	# марионеткой: склянка летит меньше секунды.
	var saw: bool = false
	var broken: bool = false
	var frames: int = Engine.physics_ticks_per_second * 4
	press_mouse(MOUSE_BUTTON_RIGHT)
	for k in frames:
		await get_tree().physics_frame
		if k == Engine.physics_ticks_per_second / 3:
			release_mouse(MOUSE_BUTTON_RIGHT)
		if phs == null:
			continue
		if not phs.flask_puppets.is_empty():
			saw = true
		if saw and phs.flasks_seen_broken > seen0 and phs.flask_puppets.is_empty():
			broken = true
			break
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c0: склянка летела у клиента марионеткой — строкой звёздочки с флагом «склянка»", saw)
	ok("c0: строка пропала — склянка разбилась и у клиента: звон и брызги, марионетки нет", broken)
	var cells: int = Balance.FLASK_WATER / Balance.LAVA_QUENCH_WATER
	var cooled: bool = await wait_until(func() -> bool: return _stone(x0, lava_cell.y) == cells, WAIT)
	var spent: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FLASK_WATER) == 1, WAIT)
	ok("c0: %d клетки лавы стали камнем и у клиента, склянка ушла из рюкзака (INV)" % cells, cooled and spent,
			"камня %d, склянок %d" % [_stone(x0, lava_cell.y), player.inv.count_of(IDs.I.FLASK_WATER)])
	await barrier("thrown")
	clear_input()
	await barrier("done")
	finish()


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if not player.inv.slots[k].is_empty() and player.inv.slots[k].id == id:
			player.inv.selected = k
			return
