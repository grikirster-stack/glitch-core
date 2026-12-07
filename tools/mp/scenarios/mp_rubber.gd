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

const R: int = 34          ## ряд батутов
const DROP: int = 30       ## клеток падения
const HOST_DROP: int = 8   ## с такой высоты на батут падает свой герой хоста
## После отскока: событие хоста, если бы он вернул его владельцу, успело бы дойти.
const GRACE: float = 0.6


func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		finish()
		return
	Game.time_of_day = 0.3
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 34, 20, World.W - 60)
	for y in range(0, R + 6):
		for x in range(x0 - 4, x0 + 16):
			World.set_tile(x, y, IDs.T.AIR)
	for k in 3:
		World.set_tile(x0 + k, R, IDs.T.RUBBER)
		for n in 3:
			World.set_tile(x0 + 9 + k, R + n, IDs.T.RUBBER)
	share_put("rubber", [x0, R])
	await wait(0.5)
	var top: float = float(R * World.TILE)
	p0.invuln = 0.0
	p0.hp = p0.max_hp()
	p0.last_fall_damage = 0.0
	# 1. Падение с тридцати клеток на один слой.
	ok("клиент в воздухе над батутом", await _put(p0, Vector2(float((x0 + 1) * World.TILE) + 8.0,
			top - float(DROP * World.TILE) - 12.0)))
	await barrier("built")
	var hurt: bool = await wait_until(func() -> bool: return p0.last_fall_damage > 0.0 or p0.dead, 10.0)
	var soft: float = (float(DROP) - float(Balance.RUBBER_SAFE_TILES[0])) * Balance.FALL_DMG_PER_TILE * Balance.RUBBER_FALL_K
	var hard: float = (float(DROP) - Balance.FALL_SAFE_TILES) * Balance.FALL_DMG_PER_TILE
	# Пакет ввода приходит 30 раз в секунду: начало падения хост видит с опозданием до клетки.
	ok("хост: прокси клиента отскочил от резины — падение засчитано и смягчено", hurt and not p0.dead
			and p0.last_fall_damage <= soft + 0.01 and p0.last_fall_damage >= soft - 2.0 * Balance.FALL_DMG_PER_TILE * Balance.RUBBER_FALL_K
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


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("built")
	var s = share_get("rubber")
	if not (s is Array):
		ok("c0: план батутов пришёл", false)
		await barrier("fell", -1, 20.0)
		await barrier("pump")
		await barrier("pumped", -1, 20.0)
		await barrier("host_jump")
		await barrier("host_jumped", -1, 20.0)
		await barrier("done")
		finish()
		return
	var x0: int = int(s[0])
	var r: int = int(s[1])
	ok("c0: батуты пришли (тайлы резины)", await wait_until(func() -> bool:
		return World.get_tile(x0 + 1, r) == IDs.T.RUBBER and World.get_tile(x0 + 10, r + 2) == IDs.T.RUBBER, 5.0))
	UI.net_events.clear()
	var bounced: bool = await wait_until(func() -> bool: return player.last_bounce > 0.0, 10.0)
	ok("c0: свой котик упал на резину и отскочил", bounced and player.rubber_under(Player.RUBBER_PROXY_REACH) == 1,
			"отскок %.0f px/с" % player.last_bounce)
	ok("c0: здоровье пришло с хоста — урон смягчён, котик жив", await wait_until(func() -> bool:
		return player.hp < player.max_hp() - 30.0 and player.hp > 20.0, 5.0) and not player.dead, "здоровье %.0f" % player.hp)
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
	await barrier("done")
	finish()


## Сколько событий отскока от резины (звук «бойнг» и брызги) пришло клиенту с хоста.
func _rubber_events() -> int:
	var n: int = 0
	for e in UI.net_events:
		if (int(e["type"]) == NetCodec.Ev.SOUND and e.get("sound") == "boing") \
				or (int(e["type"]) == NetCodec.Ev.FX and e.get("kind") == NetCodec.Fx.RUBBER):
			n += 1
	return n
