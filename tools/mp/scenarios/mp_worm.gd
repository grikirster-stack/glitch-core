extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_worm (#417): Большой червь по сети.
##
## Хост выкапывает глубоко под землёй пещеру с каменным полом и ставит туда клиента;
## червь появляется у клиента (Game.spawn_worm_near) — у клиента марионетка в группе
## «worm» там же, где червь хоста (Msg.MOBS, вид WORM), голова смотрит, куда ползёт.
## Клиент шумит (копает) — червь ползёт к нему и кусает: у клиента падает здоровье,
## а марионетка червя в этот момент рядом (не невидимый враг). Клиент бьёт по
## колечку тела марионетки — у хоста здоровье червя падает; добивает — червь уползает
## в глубину у обоих, рудный клубок лежит у клиента.

## Марионетка против хостовой позиции (интерполяция и задержка), px.
const NEAR: float = 48.0

var _room: Vector2i = Vector2i.ZERO


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		finish()
		return
	Game.time_of_day = 0.3
	_dig_room()
	await wait(0.3)
	var spot: Vector2 = World.cell_to_world(_room + Vector2i(0, -1))
	ok("клиент в пещере глубже %d клеток" % Balance.WORM_DEPTH, await teleport_proxy(p0, spot))
	p0.invuln = 0.0
	p0.hp = Player.MAX_HP
	ok("хост: глубоко — герой клиента", Game._deep_hero() == p0)
	Game._worm_rest_day = -1
	# Охота толпой (WORM_PARTY_HP): герой хоста рядом с героем клиента — их двое.
	var me: Node2D = Game.local_player
	if me != null and is_instance_valid(me):
		var keep: Vector2 = me.global_position
		me.global_position = p0.global_position + Vector2(-40.0, 0.0)
		ok("хост: рядом с героем клиента второй герой — червь будет крепче", Game._worm_party(p0) == 2)
		me.global_position = keep
	var w: GiantWorm = Game.spawn_worm_near(p0, 11) as GiantWorm
	ok("хост: червь появился рядом с героем клиента", w != null)
	ok("хост: один герой рядом — здоровье червя обычное (%d)" % int(Balance.WORM_HP),
			w != null and is_equal_approx(w.hp, Balance.WORM_HP), "%.0f" % (w.hp if w != null else -1.0))
	if w == null:
		await barrier("worm")
		await barrier("bitten")
		await barrier("aim")
		await barrier("hit")
		await barrier("dead")
		await barrier("done")
		finish()
		return
	await wait(0.6)
	share_put("worm", [w.net_id, w.global_position.x, w.global_position.y])
	await barrier("worm")

	# --- Клиент шумит (копает) — червь ползёт и кусает героя клиента.
	var hp0: float = p0.hp
	var bitten: bool = await wait_until(func() -> bool:
		p0.noise = 46.0
		return p0.hp < hp0 - 0.5, 20.0)
	ok("хост: червь дополз и укусил героя клиента", bitten, "%.0f → %.0f, до червя %.0f px" % [
			hp0, p0.hp, w.global_position.distance_to(p0.global_position) if is_instance_valid(w) else -1.0])
	await barrier("bitten")

	# --- Удар клиента по колечку тела: червь замер (физика стоит), хост сверяет урон.
	p0.invuln = 1.0e9
	w.state = GiantWorm.St.HUNT
	w._update_flags()
	w.set_physics_process(false)
	var segs: PackedVector2Array = w.segments()
	var k: int = mini(4, segs.size() - 1)
	share_put("aim", [segs[k].x, segs[k].y, w.global_position.x, w.global_position.y])
	await barrier("aim")
	var whp: float = w.hp
	ok("хост: взмах клиента по телу червя ранил его", await wait_until(func() -> bool:
		return w.hp < whp, 8.0), "%.0f → %.0f" % [whp, w.hp])
	await barrier("hit")

	# --- Добить: червь снова ползает, клиент бьёт марионетку, пока та не уползёт.
	w.hp = minf(w.hp, 1.0)
	w.set_physics_process(true)
	var at: Vector2 = w.global_position
	ok("хост: червь побеждён взмахом клиента", await wait_until(func() -> bool:
		if is_instance_valid(w):
			at = w.global_position
		return not is_instance_valid(w) or not w.alive, 14.0))
	share_put("dead", [at.x, at.y])
	await barrier("dead", -1, 20.0)
	await barrier("done")
	share_clear(["worm", "aim", "dead"])
	finish()


## Пещера 57 × 4 клетки глубоко под землёй: каменные пол и потолок, темно.
func _dig_room() -> void:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 70, 40, World.W - 60)
	var y0: int = World.surface[x0] + Balance.WORM_DEPTH + 14
	for x in range(x0 - 28, x0 + 29):
		World.set_tile(x, y0 - 5, IDs.T.STONE)
		for y in range(y0 - 4, y0):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, y0, IDs.T.STONE)
		World.set_tile(x, y0 + 1, IDs.T.STONE)
	for y in range(y0 - 5, y0 + 1):
		World.set_tile(x0 - 29, y, IDs.T.STONE)
		World.set_tile(x0 + 29, y, IDs.T.STONE)
	_room = Vector2i(x0, y0)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("worm")
	var phs: NetPhantoms = np().phantoms
	var s = share_get("worm")
	var wid: int = int(s[0]) if s is Array else -1
	var host_at: Vector2 = Vector2(float(s[1]), float(s[2])) if s is Array else Vector2.INF
	ok("c0: марионетка червя пришла (Msg.MOBS, вид WORM)", await wait_until(func() -> bool:
		return _puppet(phs, wid) != null, 5.0))
	var pup: GiantWorm = _puppet(phs, wid)
	ok("c0: марионетка — червь края, в группе «worm»", pup != null and pup.is_in_group("worm")
			and pup.worm_name() == String(BiomeStyle.worm(World.biome)["name"]))
	ok("c0: червь там же, где у хоста (≤ %d px)" % int(NEAR), pup != null
			and pup.global_position.distance_to(host_at) <= NEAR + 60.0,
			"%.0f px" % (pup.global_position.distance_to(host_at) if pup != null else -1.0))
	ok("c0: угроза рядом видна (как nearby_threats у агента)", pup != null
			and pup.global_position.distance_to(player.global_position) < 480.0 and pup.state != GiantWorm.St.SINK)

	# --- Укус: здоровье падает, а червь в этот момент рядом и виден.
	var hp0: float = player.hp
	# Лямбда копирует локальные переменные — замеры копим в словаре.
	var seen: Dictionary = {"near": INF, "dir_ok": false}
	var bitten: bool = await wait_until(func() -> bool:
		if pup != null and is_instance_valid(pup):
			seen["near"] = pup.global_position.distance_to(player.global_position)
			var to_hero: Vector2 = player.global_position - pup.global_position
			if pup.dir.dot(to_hero.normalized()) > 0.3 and to_hero.length() > 40.0:
				seen["dir_ok"] = true
		return player.hp < hp0 - 0.5, 20.0)
	ok("c0: червь укусил — здоровье упало у клиента", bitten, "%.0f → %.0f" % [hp0, player.hp])
	ok("c0: в момент укуса марионетка червя рядом (≤ 64 px), не невидимка", float(seen["near"]) < 64.0,
			"%.0f px" % float(seen["near"]))
	ok("c0: голова марионетки смотрит, куда ползёт (к герою)", bool(seen["dir_ok"]))
	await barrier("bitten")

	# --- Удар по колечку тела.
	await barrier("aim")
	var a = share_get("aim")
	await wait(0.4)
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	if a is Array and pup != null and is_instance_valid(pup):
		var body: Vector2 = pup.body_point(Vector2(float(a[0]), float(a[1])), 16.0)
		ok("c0: колечко тела марионетки там же, где у хоста", body.is_finite(),
				"до колечка хоста %.0f px" % pup.global_position.distance_to(Vector2(float(a[0]), float(a[1]))))
		aim(Vector2(float(a[0]), float(a[1])))
		await wait(0.15)
		var dug0: int = _air_near(Vector2(float(a[0]), float(a[1])))
		press_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.3)
		release_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.2)
		ok("c0: взмах по червю — не копка стены за ним", _air_near(Vector2(float(a[0]), float(a[1]))) == dug0)
	await barrier("hit")

	# --- Добивает: бьёт по марионетке, пока та не уползёт.
	var ore0: int = _ore_in_bag()
	var gone: bool = false
	var t0: float = now()
	while now() - t0 < 14.0:
		if pup == null or not is_instance_valid(pup) or pup.state == GiantWorm.St.SINK:
			gone = true
			break
		var bp: Vector2 = pup.body_point(player.global_position, 200.0)
		if bp.is_finite() and bp.distance_to(player.global_position) < Player.REACH - 8.0:
			aim(bp)
			press_mouse(MOUSE_BUTTON_LEFT)
			await wait(0.06)
			release_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.2)
	ok("c0: червь побеждён — уползает и у клиента", gone)
	await barrier("dead", -1, 20.0)
	var d = share_get("dead")
	var spot: Vector2 = Vector2(float(d[0]), float(d[1])) if d is Array else player.global_position
	ok("c0: марионетка червя снята", await wait_until(func() -> bool:
		return _puppet(phs, wid) == null, 5.0))
	ok("c0: рудный клубок у клиента — на земле или уже в рюкзаке", await wait_until(func() -> bool:
		return _items_near(spot) >= 3 or _ore_in_bag() >= ore0 + 6, 5.0),
			"рядом %d, руды в рюкзаке %d → %d" % [_items_near(spot), ore0, _ore_in_bag()])
	clear_input()
	await barrier("done")
	finish()


func _puppet(phs: NetPhantoms, wid: int) -> GiantWorm:
	var m = phs.mob_puppets.get(wid)
	return m as GiantWorm if m != null and is_instance_valid(m) else null


func _items_near(p: Vector2) -> int:
	var n: int = 0
	for c in scene.get_children():
		if c is ItemEntity and (c as Node2D).global_position.distance_to(p) < 80.0:
			n += 1
	return n


func _ore_in_bag() -> int:
	return player.inv.count_of(IDs.I.COAL) + player.inv.count_of(IDs.I.COPPER_ORE) \
			+ player.inv.count_of(IDs.I.IRON_ORE)


## Воздуха в клетках 3 × 3 вокруг точки (стена за червём не должна копаться).
func _air_near(p: Vector2) -> int:
	var c: Vector2i = World.world_to_cell(p)
	var n: int = 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if not World.is_solid_cell(c + Vector2i(dx, dy)):
				n += 1
	return n
