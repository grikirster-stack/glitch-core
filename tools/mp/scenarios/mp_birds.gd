extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_birds: элитры и ночные птицы по сети.
##
## Хост ночью выпускает стаю — у обоих клиентов марионетки птиц (Msg.BIRDS) рядом
## с хостовыми. Хост кладёт клиенту 0 элитры — они приходят в его INV. Клиент 0
## в небе вторым прыжком раскрывает крылья: прокси у хоста планирует (IF_GLIDE),
## позиции не отбрасываются (скорость полёта ≤ проверки position_ok), у клиента 1
## марионетка клиента 0 с крыльями (PF2_GLIDE). Клиент 1 взмахом сбивает птицу —
## с неё падают элитры ему в рюкзак. Днём стая улетает и у клиентов.

## Рядом: позиция марионетки птицы против хостовой (интерполяция и задержка), px.
const BIRD_NEAR: float = 64.0


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	if p0 == null or p1 == null:
		finish()
		return
	var sx: int = clampi(World.world_to_cell(World.spawn_point).x + 30, 20, World.W - 60)
	player.global_position = surface_stand(sx - 4)
	player.vel = Vector2.ZERO
	ok("клиент 0 переставлен", await teleport_proxy(p0, surface_stand(sx)))
	ok("клиент 1 переставлен", await teleport_proxy(p1, surface_stand(sx + 4)))

	# --- Стая ночью.
	Game.time_of_day = Balance.NIGHT_START + 0.02
	var flock: Array = Game.spawn_bird_flock(777)
	ok("хост: стая прилетела", flock.size() >= Balance.BIRD_FLOCK_MIN, "%d" % flock.size())
	await wait(1.0)
	var at: Dictionary = {}
	for b in flock:
		if is_instance_valid(b):
			at[str(b.net_id)] = [b.global_position.x, b.global_position.y]
	share_put("birds", at)
	await barrier("birds")

	# --- Элитры клиенту 0 и полёт. В небо — поправкой хоста; клиент раскрывает
	# крылья сам, как только оказался там (до барьера он успел бы упасть).
	p0.inv.add(IDs.I.ELYTRA, 1)
	var sky: Vector2 = _sky_point(sx)
	share_put("sky", [sky.x, sky.y])
	await barrier("elytra")
	p0.global_position = sky
	p0.vel = Vector2.ZERO
	ok("клиент 0 поднят в небо (поправка принята)", await wait_until(func() -> bool:
		var st: Dictionary = np()._st.get(p0.peer_id, {})
		return not st.is_empty() and not bool(st["corr"]), 4.0))
	var rej0: int = int(np()._st[p0.peer_id]["rej"])
	ok("хост: прокси клиента 0 планирует (флаг ввода)",
			await wait_until(func() -> bool: return p0.gliding, 6.0))
	await barrier("gliding")
	await wait(1.0)
	# Одна отбраковка на CI бывает и без полёта (пакет на стыке поправки); полёт
	# быстрее проверки скорости давал бы их каждый кадр.
	ok("хост: позиции полёта не отбрасываются проверкой скорости (≤ 1)",
			int(np()._st[p0.peer_id]["rej"]) - rej0 <= 1,
			"отброшено %d" % (int(np()._st[p0.peer_id]["rej"]) - rej0))
	await barrier("glided")

	# --- Клиент 1 сбивает птицу.
	var target: Bird = null
	for b in flock:
		if is_instance_valid(b) and b.alive:
			target = b
			break
	ok("хост: живая птица для удара есть", target != null)
	if target != null:
		target.set_physics_process(false)
		target.rng.seed = _seed_drop()
		target.global_position = p1.global_position + Vector2(30.0, -14.0)
		share_put("aim", [target.global_position.x, target.global_position.y])
	await barrier("aim")
	if target != null:
		# В лямбду — номер объекта: сбитую птицу освобождают, а освобождённый захват
		# движок подменяет на null с ошибкой в логе.
		var target_id: int = target.get_instance_id()
		ok("хост: взмах клиента 1 сбил птицу", await wait_until(func() -> bool:
			var bird: Object = instance_from_id(target_id)
			return bird == null or not bird.alive, 6.0))
	await barrier("hit")

	# --- Птица в полёте (не замершая, как выше): клиент 1 бьёт по своей марионетке, а она
	# отстаёт от хостовой на пинг и сглаживание — хост сверяет и с путём птицы (Bird.hit_test).
	player.global_position = surface_stand(clampi(sx + 40, 20, World.W - 20))
	player.vel = Vector2.ZERO
	var flyer: Bird = null
	for b in flock:
		if is_instance_valid(b) and b.alive:
			flyer = b
			break
	ok("хост: птица для удара в полёте есть", flyer != null)
	if flyer != null:
		flyer.set("_orbit_r", 40.0)
		flyer.set("_alt", 2.0)
		flyer.set("_swoop_in", 999.0)
		flyer.state = Bird.St.CIRCLE
		flyer.global_position = p1.global_position + Vector2(-40.0, -40.0)
		share_put("flyer", flyer.net_id)
	await barrier("flyer")
	if flyer != null:
		var flyer_id: int = flyer.get_instance_id()
		ok("хост: взмах клиента 1 сбил птицу в полёте", await wait_until(func() -> bool:
			var bird: Object = instance_from_id(flyer_id)
			return bird == null or not bird.alive, 12.0))
	await barrier("flown", -1, 16.0)

	# --- Рассвет: стая улетает.
	Game.time_of_day = 0.3
	await barrier("dawn", -1, 25.0)
	await barrier("done")
	share_clear(["birds", "aim", "sky", "flyer"])
	finish()


## Точка в небе над столбцом x: на 20 клеток выше первой твёрдой клетки рядом.
func _sky_point(x: int) -> Vector2:
	var top: int = World.H
	for cx in range(x - 2, x + 40):
		for y in World.H:
			if World.is_solid_cell(Vector2i(clampi(cx, 0, World.W - 1), y)):
				top = mini(top, y)
				break
	return Vector2(float(x * World.TILE) + 8.0, float(maxi(3, top - 30) * World.TILE))


## Сид ГСЧ птицы, у которого первый бросок — элитры.
func _seed_drop() -> int:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	for s in range(1, 5000):
		r.seed = s
		if r.randf() < Balance.BIRD_DROP_ELYTRA:
			return s
	return 1


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("birds")
	var at = share_get("birds")
	var want: int = (at as Dictionary).size() if at is Dictionary else 0
	var phs: NetPhantoms = np().phantoms
	ok("c%d: марионетки всех птиц" % i, await wait_until(func() -> bool:
		return phs.bird_puppets.size() == want and want > 0, 5.0),
			"%d из %d" % [phs.bird_puppets.size(), want])
	var far: int = 0
	if at is Dictionary:
		for key in at:
			var b = phs.bird_puppets.get(int(key))
			var hp: Vector2 = Vector2(float(at[key][0]), float(at[key][1]))
			if b == null or not is_instance_valid(b) or b.global_position.distance_to(hp) > BIRD_NEAR + 180.0:
				far += 1
	ok("c%d: птицы там же, где у хоста" % i, far == 0, "далеко %d" % far)
	if i == 0:
		ok("c0: элитры пришли в рюкзак (INV)", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.ELYTRA) > 0, 4.0))
	await barrier("elytra")
	if i == 0:
		var s = share_get("sky")
		var sky: Vector2 = Vector2(float(s[0]), float(s[1])) if s is Array else Vector2.ZERO
		ok("c0: хост поднял героя в небо", await wait_until(func() -> bool:
			return player.global_position.distance_to(sky) < 80.0, 6.0))
		hold(KEY_D)
		await wait(0.2)
		hold(KEY_SPACE)
		await wait(0.08)
		release(KEY_SPACE)
		ok("c0: второй прыжок в воздухе раскрыл элитры", await wait_until(func() -> bool:
			return player.gliding, 1.0))
	await barrier("gliding")
	if i == 1:
		var pup: Player = hero_of(0)
		ok("c1: марионетка клиента 0 с раскрытыми крыльями (STATE)", await wait_until(func() -> bool:
			return pup != null and pup.gliding and pup.has_elytra(), 3.0))
	await barrier("glided")
	if i == 0:
		clear_input()
	await barrier("aim")
	if i == 1:
		var a = share_get("aim")
		var have: int = player.inv.count_of(IDs.I.ELYTRA)
		for k in player.inv.hotbar_size:
			if player.inv.slots[k].is_empty():
				player.inv.selected = k
				break
		if a is Array:
			aim(Vector2(float(a[0]), float(a[1])))
			await wait(0.2)
			press_mouse(MOUSE_BUTTON_LEFT)
			await wait(0.3)
			release_mouse(MOUSE_BUTTON_LEFT)
		ok("c1: элитры со сбитой птицы в рюкзаке", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.ELYTRA) > have, 6.0),
				"%d → %d" % [have, player.inv.count_of(IDs.I.ELYTRA)])
	await barrier("hit")
	await barrier("flyer")
	if i == 1:
		var fid = share_get("flyer")
		var hit: bool = false
		var t0: float = now()
		while fid != null and now() - t0 < 12.0:
			var pup = phs.bird_puppets.get(int(fid))
			if pup == null or not is_instance_valid(pup):
				hit = true
				break
			if pup.global_position.distance_to(player.global_position) < Player.REACH - 8.0:
				aim(pup.global_position)
				press_mouse(MOUSE_BUTTON_LEFT)
				await wait(0.06)
				release_mouse(MOUSE_BUTTON_LEFT)
			await wait(0.06)
		ok("c1: взмах по марионетке сбил птицу в полёте", hit)
	await barrier("flown", -1, 16.0)
	ok("c%d: днём птицы улетели и у клиента" % i, await wait_until(func() -> bool:
		return phs.bird_puppets.is_empty(), 20.0), "осталось %d" % phs.bird_puppets.size())
	await barrier("dawn", -1, 25.0)
	await barrier("done")
	finish()
