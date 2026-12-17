extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_flashlight: фонарик-светлячок по сети (#1229, docs/cats.md «Инструменты и приспособления»).
##
## Карта (туман) у каждого своя: свой герой открывает её у себя, товарищи — кругом обзора
## (NetWorld._explore_others). Фонарик в лапе товарища открывает и его луч: на хосте — по
## выбранной ячейке прокси, у клиента — по предмету в лапе марионетки (net_held).
## Хост вырезает тоннель глубоко под землёй, ставит туда героя клиента (смотрит вправо) и своего
## (на другом конце, смотрит влево) и даёт клиенту фонарик. Клиент берёт его в лапу: луч открыл
## карту впереди и клиенту, и хосту. Потом фонарик берёт хост: луч открыл карту и хосту, и
## клиенту, у марионетки хоста фонарик в лапе.

const WAIT: float = 10.0
const TUNNEL_W: int = 60
const TUNNEL_H: int = 5
const BARS: Array[String] = ["plan", "client_lit", "host_lit", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Точка «стоит на полу» в клетке c тоннеля.
func _stand_at(c: Vector2i) -> Vector2:
	return Vector2(float(c.x * World.TILE) + 8.0, float((c.y + 1) * World.TILE) - Player.SIZE.y * 0.5 - 0.5)


func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if int(player.inv.slots[k].id) == id and not player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


## Пустая ячейка с конца: новый предмет ляжет в первую пустую — не в лапу.
func _select_empty() -> void:
	for k in range(player.inv.hotbar_size - 1, -1, -1):
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func _fog() -> FogLayer:
	for n in get_tree().root.find_children("*", "FogLayer", true, false):
		return n as FogLayer
	return null


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	p0.invuln = 1.0e9
	player.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	var x0: int = World.W / 2 + 60
	var low: int = 0
	for x in range(x0 - 2, x0 + TUNNEL_W + 2):
		low = maxi(low, World.surface[x])
	var floor_y: int = mini(low + 30, World.H - 8)
	_carve_box(x0, x0 + TUNNEL_W - 1, floor_y - TUNNEL_H, floor_y)
	var c_cell: Vector2i = Vector2i(x0 + 4, floor_y - 1)
	var h_cell: Vector2i = Vector2i(x0 + TUNNEL_W - 5, floor_y - 1)
	var c_far: Vector2i = c_cell + Vector2i(Balance.FLASHLIGHT_REACH - 1, 0)
	var h_far: Vector2i = h_cell - Vector2i(Balance.FLASHLIGHT_REACH - 1, 0)
	ok("клиент в тоннеле", await teleport_proxy(p0, _stand_at(c_cell)))
	_select_empty()
	player.global_position = _stand_at(h_cell)
	player.vel = Vector2.ZERO
	player.facing = -1
	await wait(0.3)
	ok("хост: до фонарика карта впереди обоих закрыта", not World.is_explored(c_far) and not World.is_explored(h_far))
	p0.inv.add(IDs.I.FLASHLIGHT, 1)
	share_put("plan", {"c": [c_cell.x, c_cell.y], "h": [h_cell.x, h_cell.y]})
	await barrier("plan")
	await barrier("client_lit", -1, 40.0)
	var seen: bool = await wait_until(func() -> bool: return World.is_explored(c_far), WAIT)
	ok("хост: фонарик в лапе клиента — луч открыл карту и хосту", seen and p0.holds_flashlight()
			and not World.flashlight_beam(p0).is_empty(), "открыто %s, в лапе %d" % [str(seen), p0._held_id()])
	# Теперь фонарик у хоста: смотрит влево, навстречу клиенту.
	player.inv.add(IDs.I.FLASHLIGHT, 1)
	_select(IDs.I.FLASHLIGHT)
	player.facing = -1
	var own: bool = await wait_until(func() -> bool: return World.is_explored(h_far), WAIT)
	ok("хост: свой фонарик открыл карту впереди", own and not World.flashlight_beam(player).is_empty())
	await barrier("host_lit", -1, 40.0)
	await barrier("done", -1, 40.0)
	player.inv.remove_id(IDs.I.FLASHLIGHT, player.inv.count_of(IDs.I.FLASHLIGHT))
	p0.inv.remove_id(IDs.I.FLASHLIGHT, p0.inv.count_of(IDs.I.FLASHLIGHT))
	share_clear(["plan"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	_select_empty()
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("c"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var c_cell: Vector2i = Vector2i(int(plan["c"][0]), int(plan["c"][1]))
	var h_cell: Vector2i = Vector2i(int(plan["h"][0]), int(plan["h"][1]))
	var c_far: Vector2i = c_cell + Vector2i(Balance.FLASHLIGHT_REACH - 1, 0)
	var h_far: Vector2i = h_cell - Vector2i(Balance.FLASHLIGHT_REACH - 1, 0)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FLASHLIGHT) == 1, WAIT)
	var there: bool = await wait_until(func() -> bool:
		return Vector2(World.world_to_cell(player.global_position) - c_cell).length() <= 1.5, WAIT)
	ok("c0: герой в тоннеле, фонарик в рюкзаке, карта впереди закрыта", got and there
			and not World.is_explored(c_far) and not World.is_explored(h_far), "фонарик %s, в тоннеле %s (%s, ждали %s), открыто %s / %s" % [
			str(got), str(there), str(World.world_to_cell(player.global_position)), str(c_cell),
			str(World.is_explored(c_far)), str(World.is_explored(h_far))])
	player.facing = 1
	_select(IDs.I.FLASHLIGHT)
	var lit: bool = await wait_until(func() -> bool: return World.is_explored(c_far), WAIT)
	var fog: FogLayer = _fog()
	ok("c0: фонарик в лапе — луч открыл карту впереди, туман знает про луч", lit
			and not World.flashlight_beam(player).is_empty() and (fog == null or fog.beam() == Vector2(1.0, 0.0)),
			"туман %s" % (str(fog.beam()) if fog != null else "нет"))
	await barrier("client_lit")
	var host_hero: Player = np().heroes.get(1) as Player
	var mate: bool = await wait_until(func() -> bool:
		return host_hero != null and host_hero.holds_flashlight() and World.is_explored(h_far), WAIT)
	ok("c0: у марионетки хоста фонарик в лапе — его луч открыл карту и клиенту", mate,
			"в лапе %d, открыто %s" % [host_hero._held_id() if host_hero != null else -1, str(World.is_explored(h_far))])
	await barrier("host_lit")
	_select_empty()
	clear_input()
	await barrier("done")
	finish()
