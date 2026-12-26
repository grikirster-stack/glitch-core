extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_rubber: резина по сети (docs/rubber.md).
##
## Ход героя клиента считает он сам — и отскок от резины тоже; урон считает хост. Хост
## строит в небе два батута (один слой и три) и ставит клиента в воздух над первым, в тридцати
## клетках. Клиент падает и отскакивает у себя; прокси на хосте видит только пакеты ввода:
## падал камнем — и уже летит вверх над резиной. Падение засчитано по правилам резины
## (Player._tick_fall): урон смягчён, а не снят и не полный. Потом клиент раскачивается на
## батуте в три слоя: отскок быстрее предельной скорости падения, а хост позиции не
## отбрасывает и здоровье не трогает.
##
## Звук и брызги отскока: свой отскок каждый слышит сам. Отскок героя клиента его прокси
## пересказывает хосту и остальным (Player._rubber_echo), а владельцу обратно не шлёт; отскок
## своего героя хоста клиент получает событием — «бойнг» и брызги (NetCodec.Fx.RUBBER).
##
## Правее батутов — комната: пол каменный, над его началом резиновый потолок, в конце
## резиновая стена. Второй клиент стоит в ней с самого начала и слушает: отскок товарища от
## батута, от потолка и от стены приходит ему событием, брызги летят от резины. От стены и
## потолка отскок хост узнаёт по пакетам ввода (Player._tick_rubber_echo); разворот лапами у
## самой стены — не отскок, его хост не пересказывает.

const R: int = 34          ## ряд батутов и пол комнаты
const DROP: int = 30       ## клеток падения
const HOST_DROP: int = 8   ## с такой высоты на батут падает свой герой хоста
## После отскока: событие хоста, если бы он вернул его владельцу, успело бы дойти.
const GRACE: float = 0.6
const ROOM: int = 20       ## комната — на столько клеток правее первого батута
const ROOM_W: int = 11     ## от начала пола до резиновой стены, клеток
const CEIL_UP: int = 4     ## резиновый потолок — на столько рядов выше пола: над головой 26 px
## Разворот лапами за столько px до стены: котик тормозит за 9 px и стены не касается.
const TURN_GAP: float = 24.0
## Барьеры после «built»: клиент без плана проходит их молча.
const LATER: Array = ["fell", "pump", "pumped", "host_jump", "host_jumped", "room", "turned", "ceil", "walled", "done"]


func run_host() -> void:
	ok("хост + клиенты вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		finish()
		return
	Game.time_of_day = 0.3
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 34, 20, World.W - 60)
	var xr: int = x0 + ROOM
	for y in range(0, R + 6):
		for x in range(x0 - 4, xr + ROOM_W + 4):
			World.set_tile(x, y, IDs.T.AIR)
	for k in 3:
		World.set_tile(x0 + k, R, IDs.T.RUBBER)
		for n in 3:
			World.set_tile(x0 + 9 + k, R + n, IDs.T.RUBBER)
	# Комната: пол — камень, потолок над его началом и стена в конце — резина.
	for x in range(xr - 1, xr + ROOM_W + 1):
		World.set_tile(x, R, IDs.T.STONE)
	for x in range(xr + 1, xr + 5):
		World.set_tile(x, R - CEIL_UP, IDs.T.RUBBER)
	for y in range(R - 8, R):
		World.set_tile(xr + ROOM_W, y, IDs.T.RUBBER)
	share_put("rubber", [x0, R, xr])
	await wait(0.5)
	var top: float = float(R * World.TILE)
	# Слушатели — клиенты 1… — стоят в комнате с самого начала.
	for i in range(1, clients):
		var o: Player = hero_of(i)
		var placed: bool = false
		if o != null:
			placed = await _put(o, Vector2(float(xr * World.TILE) + 8.0, top - 11.5))
		ok("c%d стоит в комнате и слушает" % i, placed)
	p0.invuln = 0.0
	p0.hp = p0.max_hp()
	p0.last_fall_damage = 0.0
	# 1. Падение с тридцати клеток на один слой.
	ok("клиент в воздухе над батутом", await _put(p0, Vector2(float((x0 + 1) * World.TILE) + 8.0,
			top - float(DROP * World.TILE) - 12.0)))
	await barrier("built")
	var hurt: bool = await wait_until(func() -> bool: return p0.last_fall_damage > 0.0 or p0.dead, 10.0)
	# Урон клетки падения: в своём мире автор его убавляет («Резиновый лес», WorldPack.fall_damage).
	var tile: float = Balance.FALL_DMG_PER_TILE * WorldPack.fall_damage()
	var soft: float = (float(DROP) - float(Balance.RUBBER_SAFE_TILES[0])) * tile * Balance.RUBBER_FALL_K
	var hard: float = (float(DROP) - Balance.FALL_SAFE_TILES) * tile
	# Пакет ввода приходит 30 раз в секунду: начало падения хост видит с опозданием до клетки.
	ok("хост: прокси клиента отскочил от резины — падение засчитано и смягчено", hurt and not p0.dead
			and p0.last_fall_damage <= soft + 0.01 and p0.last_fall_damage >= soft - 2.0 * tile * Balance.RUBBER_FALL_K
			and p0.last_fall_damage < hard * 0.5 and p0.bounce_chain >= 1,
			"урон %.0f (на камень было бы %.0f), клеток %.1f, отскоков %d" % [p0.last_fall_damage, hard, p0.last_fall_tiles,
			p0.bounce_chain])
	ok("хост: отскок героя клиента слышен и виден остальным (пересказ прокси)", p0.rubber_echoes >= 1,
			"пересказано %d" % p0.rubber_echoes)
	var hp1: float = p0.hp
	await barrier("fell", -1, 20.0)
	ok("хост: дальше батут не ушибает", p0.hp >= hp1 - 0.01, "здоровье %.0f → %.0f" % [hp1, p0.hp])
	# 2. Раскачка на трёх слоях.
	var rej0: int = int(np()._st[p0.peer_id]["rej"])
	ok("клиент на батуте в три слоя", await _put(p0, Vector2(float((x0 + 10) * World.TILE) + 8.0, top - 11.5)))
	var hp2: float = p0.hp
	var st: Dictionary = {"top": top}
	await barrier("pump")
	var t0: float = now()
	while now() - t0 < 8.0:
		st["top"] = minf(float(st["top"]), p0.global_position.y)
		await wait(0.05)
	await barrier("pumped", -1, 20.0)
	var tiles: float = (top - 11.0 - float(st["top"])) / float(World.TILE)
	ok("хост: прокси клиента подлетает на батуте выше пятнадцати клеток", tiles >= 15.0, "%.1f клетки" % tiles)
	ok("хост: позиции на батуте не отбрасываются (≤ 1)", int(np()._st[p0.peer_id]["rej"]) - rej0 <= 1,
			"отброшено %d" % (int(np()._st[p0.peer_id]["rej"]) - rej0))
	ok("хост: раскачка не ушибает", p0.hp >= hp2 - 0.01 and not p0.dead, "здоровье %.0f → %.0f" % [hp2, p0.hp])
	# 3. Свой герой хоста падает на первый батут: клиент рядом слышит «бойнг» и видит брызги.
	await barrier("host_jump")
	player.invuln = 1.0e9
	player.last_bounce = 0.0
	player.global_position = Vector2(float((x0 + 1) * World.TILE) + 8.0, top - float(HOST_DROP * World.TILE) - 12.0)
	player.vel = Vector2.ZERO
	var mine: bool = await wait_until(func() -> bool: return player.last_bounce > 0.0, 8.0)
	ok("хост: свой котик отскочил от батута", mine, "отскок %.0f px/с" % player.last_bounce)
	await barrier("host_jumped", -1, 20.0)
	# 4. Резиновые потолок и стена: отскок героя клиента от них прокси тоже пересказывает, а
	# разворот лапами у стены — нет (Player._tick_rubber_echo).
	ok("хост: батуты — не стена и не потолок: таких пересказов не было",
			p0.rubber_echo_walls == 0 and p0.rubber_echo_ceils == 0,
			"от стены %d, от потолка %d" % [p0.rubber_echo_walls, p0.rubber_echo_ceils])
	var stand: Vector2 = Vector2(float((xr + 2) * World.TILE) + 8.0, top - 11.5)
	ok("клиент в комнате под резиновым потолком", await _put(p0, stand))
	await barrier("room")
	await barrier("turned", -1, 20.0)
	ok("хост: разворот лапами у резиновой стены не пересказан", p0.rubber_echo_walls == 0,
			"пересказано %d" % p0.rubber_echo_walls)
	ok("клиент снова под потолком", await _put(p0, stand))
	await barrier("ceil")
	await barrier("walled", -1, 20.0)
	ok("хост: отскок героя клиента от резинового потолка пересказан — один раз", p0.rubber_echo_ceils == 1,
			"пересказано %d" % p0.rubber_echo_ceils)
	ok("хост: отскок героя клиента от резиновой стены пересказан — один раз", p0.rubber_echo_walls == 1,
			"пересказано %d" % p0.rubber_echo_walls)
	await barrier("done")
	share_clear(["rubber"])
	finish()


## Поставить героя клиента в точку (можно в воздух): ждём, пока клиент примет поправку.
func _put(p: Player, pos: Vector2) -> bool:
	p.global_position = pos
	p.vel = Vector2.ZERO
	await wait(0.1)
	return await wait_until(func() -> bool:
		var st: Dictionary = np()._st.get(p.peer_id, {})
		return not st.is_empty() and not bool(st["corr"]), 4.0)


func run_client(i: int) -> void:
	if i > 0:
		await _listen(i)
		return
	await barrier("in")
	await barrier("built")
	var s = share_get("rubber")
	if not (s is Array):
		ok("c0: план батутов пришёл", false)
		for b in LATER:
			await barrier(b, -1, 20.0)
		finish()
		return
	var x0: int = int(s[0])
	var r: int = int(s[1])
	var xr: int = int(s[2])
	ok("c0: батуты пришли (тайлы резины)", await wait_until(func() -> bool:
		return World.get_tile(x0 + 1, r) == IDs.T.RUBBER and World.get_tile(x0 + 10, r + 2) == IDs.T.RUBBER, 5.0))
	UI.net_events.clear()
	var bounced: bool = await wait_until(func() -> bool: return player.last_bounce > 0.0, 10.0)
	ok("c0: свой котик упал на резину и отскочил", bounced and player.rubber_under(Player.RUBBER_PROXY_REACH) == 1,
			"отскок %.0f px/с" % player.last_bounce)
	ok("c0: здоровье пришло с хоста — урон смягчён, котик жив", await wait_until(func() -> bool:
		return player.hp < player.max_hp() - 30.0 * WorldPack.fall_damage() and player.hp > 20.0, 5.0) and not player.dead, "здоровье %.0f" % player.hp)
	hold(KEY_S)
	await wait_until(func() -> bool: return player.on_ground, 6.0)
	release(KEY_S)
	await wait(GRACE)
	var back: int = _rubber_events()
	ok("c0: свой отскок хост обратно не прислал — ни «бойнга», ни брызг", back == 0, "событий %d" % back)
	await barrier("fell", -1, 20.0)
	await barrier("pump")
	await wait_until(func() -> bool: return player.on_ground and player.rubber_under() == 3, 4.0)
	var best: Dictionary = {"v": 0.0}
	hold(KEY_SPACE)
	var t0: float = now()
	while now() - t0 < 7.0:
		best["v"] = maxf(float(best["v"]), player.last_bounce)
		await wait(0.05)
	release(KEY_SPACE)
	ok("c0: раскачался до потолка трёх слоёв", is_equal_approx(float(best["v"]), float(Balance.RUBBER_BOUNCE_MAX[2])),
			"лучший отскок %.0f px/с" % float(best["v"]))
	hold(KEY_S)
	await wait_until(func() -> bool: return player.on_ground and player.bounce_chain == 0, 8.0)
	release(KEY_S)
	clear_input()
	await barrier("pumped", -1, 20.0)
	UI.net_events.clear()
	await barrier("host_jump")
	var spot: Vector2 = Vector2(float((x0 + 1) * World.TILE) + 8.0, float(r * World.TILE))
	var heard: bool = await wait_until(func() -> bool:
		return events_near(NetCodec.Ev.SOUND, "sound", "boing", spot, 64.0) > 0 \
				and events_near(NetCodec.Ev.FX, "kind", NetCodec.Fx.RUBBER, spot, 64.0) > 0, 8.0)
	ok("c0: отскок котика хоста рядом — «бойнг» и брызги пришли событием", heard, "событий резины %d" % _rubber_events())
	await barrier("host_jumped", -1, 20.0)
	# 4. Комната: разворот у резиновой стены, прыжок в резиновый потолок, разбег в стену.
	await barrier("room")
	ok("c0: комната пришла — резиновые потолок и стена", await wait_until(func() -> bool:
		return World.get_tile(xr + 2, r - CEIL_UP) == IDs.T.RUBBER and World.get_tile(xr + ROOM_W, r - 2) == IDs.T.RUBBER, 5.0))
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	UI.net_events.clear()
	var room: Vector2 = Vector2(float(xr * World.TILE) + float(ROOM_W * World.TILE) * 0.5, float((r - 2) * World.TILE))
	var wall_x: float = float((xr + ROOM_W) * World.TILE)
	var walls0: int = player.wall_bounces
	# Разбег к стене и разворот лапами за TURN_GAP px до неё — не отскок.
	hold(KEY_D)
	var near: bool = await wait_until(func() -> bool:
		return player.global_position.x + player.body.x * 0.5 >= wall_x - TURN_GAP, 4.0)
	release(KEY_D)
	hold(KEY_A)
	await wait(0.5)
	release(KEY_A)
	await wait(GRACE)
	ok("c0: разбежался к резиновой стене и развернулся лапами, не коснувшись её", near and player.wall_bounces == walls0,
			"отскоков %d" % (player.wall_bounces - walls0))
	await barrier("turned", -1, 20.0)
	await barrier("ceil")
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	player.last_ceil_bounce = 0.0
	hold(KEY_SPACE)
	var hit_ceil: bool = await wait_until(func() -> bool: return player.last_ceil_bounce > 0.0, 3.0)
	release(KEY_SPACE)
	ok("c0: прыгнул в резиновый потолок — отбило вниз", hit_ceil, "%.0f px/с" % player.last_ceil_bounce)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	hold(KEY_D)
	var hit_wall: bool = await wait_until(func() -> bool: return player.wall_bounces > walls0, 4.0)
	release(KEY_D)
	await wait(GRACE)
	ok("c0: разбежался в резиновую стену — отбросило, один раз", hit_wall and player.wall_bounces == walls0 + 1,
			"%.0f px/с, отскоков %d" % [player.last_wall_bounce, player.wall_bounces - walls0])
	var echoed: int = _rubber_events(room, 120.0)
	ok("c0: свои отскоки от потолка и стены хост обратно не прислал", echoed == 0, "событий %d" % echoed)
	await barrier("walled", -1, 20.0)
	await barrier("done")
	finish()


## Клиенты 1…: стоят в комнате и слушают отскоки товарища — от батута, потолка и стены.
func _listen(i: int) -> void:
	var tag: String = "c%d" % i
	await barrier("in")
	UI.net_events.clear()
	await barrier("built")
	var s = share_get("rubber")
	if not (s is Array):
		ok(tag + ": план батутов пришёл", false)
		for b in LATER:
			await barrier(b, -1, 20.0)
		finish()
		return
	var x0: int = int(s[0])
	var r: int = int(s[1])
	var xr: int = int(s[2])
	var tramp: Vector2 = Vector2(float((x0 + 1) * World.TILE) + 8.0, float(r * World.TILE))
	var side: Dictionary = {"tramp": -1, "ceil": -1, "wall": -1}
	await wait_until(func() -> bool:
		side["tramp"] = _echo_side(tramp, 64.0)
		return int(side["tramp"]) >= 0, 10.0)
	ok(tag + ": отскок товарища от батута — «бойнг» и брызги вверх пришли событием",
			int(side["tramp"]) == NetPlayers.rubber_side(Vector2.UP), "брызги %d" % int(side["tramp"]))
	await barrier("fell", -1, 20.0)
	await barrier("pump")
	await barrier("pumped", -1, 20.0)
	await barrier("host_jump")
	await barrier("host_jumped", -1, 20.0)
	await barrier("room")
	UI.net_events.clear()
	var ceil_spot: Vector2 = Vector2(float((xr + 2) * World.TILE) + 8.0, float((r - CEIL_UP + 1) * World.TILE))
	var wall_spot: Vector2 = Vector2(float((xr + ROOM_W) * World.TILE), float(r * World.TILE) - 11.5)
	await barrier("turned", -1, 20.0)
	var turn: int = _rubber_events(wall_spot, 64.0)
	ok(tag + ": товарищ развернулся у резиновой стены — пересказа нет", turn == 0, "событий %d" % turn)
	await barrier("ceil")
	await barrier("walled", -1, 20.0)
	await wait_until(func() -> bool:
		side["ceil"] = _echo_side(ceil_spot)
		side["wall"] = _echo_side(wall_spot)
		return int(side["ceil"]) >= 0 and int(side["wall"]) >= 0, 3.0)
	ok(tag + ": отскок товарища от резинового потолка — «бойнг» и брызги вниз пришли событием",
			int(side["ceil"]) == NetPlayers.rubber_side(Vector2.DOWN), "брызги %d" % int(side["ceil"]))
	ok(tag + ": отскок товарища от резиновой стены — «бойнг» и брызги от стены пришли событием",
			int(side["wall"]) == NetPlayers.rubber_side(Vector2(-1.0, -0.3)), "брызги %d" % int(side["wall"]))
	await barrier("done")
	finish()


## Сколько событий отскока от резины (звук «бойнг» и брызги) пришло клиенту с хоста; near —
## только не дальше d от этой точки.
func _rubber_events(near: Vector2 = Vector2.INF, d: float = 0.0) -> int:
	var n: int = 0
	for e in UI.net_events:
		if near.is_finite() and (e["pos"] as Vector2).distance_to(near) > d:
			continue
		if (int(e["type"]) == NetCodec.Ev.SOUND and e.get("sound") == "boing") \
				or (int(e["type"]) == NetCodec.Ev.FX and e.get("kind") == NetCodec.Fx.RUBBER):
			n += 1
	return n


## Пересказ отскока у точки spot: пришли и «бойнг», и брызги не дальше d. Итог — куда летят
## брызги (NetPlayers.rubber_side), −1 — пересказа нет.
func _echo_side(spot: Vector2, d: float = 48.0) -> int:
	if events_near(NetCodec.Ev.SOUND, "sound", "boing", spot, d) == 0:
		return -1
	for e in UI.net_events:
		if int(e["type"]) == NetCodec.Ev.FX and e.get("kind") == NetCodec.Fx.RUBBER \
				and (e["pos"] as Vector2).distance_to(spot) <= d:
			return int(e.get("arg", -1))
	return -1
