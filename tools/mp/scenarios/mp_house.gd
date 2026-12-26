extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_house: в гостях по сети (#949, жалоба игроков: «когда играем по сети, видно, что игрок
## будто ходит по миру снаружи, когда он внутри помещения»).
##
## Хост и два клиента у домика кузнеца. Карта домика — вид своего героя: клиент входит сам, а
## хосту говорит об этом бит ввода (NetCodec.BIT_INSIDE). Проверки:
##  * контроль: снаружи звёздочка ниндзя ранит героя клиента 0;
##  * клиент 0 вошёл — у хоста его прокси «в гостях»: не цель, с улицы не виден, та же
##    звёздочка по тому же месту урона не наносит;
##  * у клиента 1 (он на улице) марионетка товарища спрятана;
##  * клиент 1 вошёл в тот же домик — товарищи видят друг друга поверх карты домика;
##  * клиент 0 вышел — снова цель и виден, звёздочка ранит.

const SMITH: int = 1
const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "hit_out", "inside", "seen_out", "both", "left", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


## Где стоят у двери снаружи.
func _door_spot(home: VillageHouse) -> Vector2:
	return home.door_pos() + Vector2(0.0, 5.0)


## Точка вдали от всех домиков и от котолёта порта: ни одной двери ближе 600 px. Прежде брали 900 px
## вправо от двери — в деревне там стоит соседний домик (сид 4242). INF — такой точки нет.
func _far_from_doors(door: Vector2) -> Vector2:
	var rocket: Rocket = Game.voyage.rocket if Game.voyage != null else null
	for dx in [900.0, -900.0, 1500.0, -1500.0, 2200.0, -2200.0, 3000.0, -3000.0]:
		var p: Vector2 = door + Vector2(float(dx), 0.0)
		var clear: bool = rocket == null or not is_instance_valid(rocket) or rocket.door_pos().distance_to(p) >= 600.0
		for h in World.village_houses:
			if is_instance_valid(h) and (h as VillageHouse).door_pos().distance_to(p) < 600.0:
				clear = false
		if clear:
			return p
	return Vector2.INF


## Хост: звёздочка ниндзя летит в героя p с двух клеток — по его высоте.
func _throw_at(p: Player) -> void:
	var from: Vector2 = p.global_position + Vector2(-26.0, -2.0)
	var star: Shuriken = Shuriken.create(from, Vector2(Balance.SHURIKEN_SPEED, 0.0), null)
	World.add_world_node(star)
	star.global_position = from


func _fresh(p: Player) -> void:
	p.hp = p.max_hp()
	p.invuln = 0.0


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	var home: VillageHouse = World.house_of(SMITH)
	if p0 == null or p1 == null or home == null:
		ok("прокси клиентов и домик кузнеца есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	var door: Vector2 = _door_spot(home)
	var door_x: int = World.world_to_cell(door).x
	# Хост и клиент 1 — в стороне: звёздочка летит по высоте двери и мимо них.
	player.global_position = surface_stand(door_x + 16)
	player.vel = Vector2.ZERO
	ok("клиент 0 у двери", await teleport_proxy(p0, door, 6.0))
	ok("клиент 1 в стороне", await teleport_proxy(p1, surface_stand(door_x - 16), 6.0))
	await barrier("plan")

	# --- 1. Контроль: снаружи звёздочка ранит героя клиента.
	_fresh(p0)
	var hp0: float = p0.hp
	_throw_at(p0)
	ok("хост: снаружи звёздочка ранит героя клиента 0", await wait_until(func() -> bool: return p0.hp < hp0, 3.0),
			"hp %.0f → %.0f" % [hp0, p0.hp])
	await wait(0.8)
	ok("клиент 0 снова у двери", await teleport_proxy(p0, door, 6.0))
	await barrier("hit_out")

	# --- 2. Клиент 0 вошёл: хост узнаёт по биту ввода.
	await barrier("inside", -1, 40.0)
	ok("хост: герой клиента 0 в гостях — бит ввода дошёл", await wait_until(func() -> bool: return p0.net_inside, WAIT)
			and p0.indoors())
	await wait(0.2)
	ok("хост: в гостях он не цель и с улицы не виден", not p0.net_targetable() and not p0.visible,
			"цель %s, виден %s" % [str(p0.net_targetable()), str(p0.visible)])
	_fresh(p0)
	hp0 = p0.hp
	_throw_at(p0)
	await wait(1.5)
	ok("хост: та же звёздочка по тому же месту — урона нет", is_equal_approx(p0.hp, hp0), "hp %.0f → %.0f" % [hp0, p0.hp])
	var far: Vector2 = _far_from_doors(door)
	ok("хост: слово «я в гостях» вдали от домиков не принимается", far.is_finite()
			and not NetPlayers.indoor_spot(far) and NetPlayers.indoor_spot(p0.global_position), str(far))
	await barrier("seen_out", -1, 40.0)

	# --- 3. Клиент 1 входит в тот же домик.
	ok("клиент 1 у двери", await teleport_proxy(p1, door, 6.0))
	await barrier("both", -1, 40.0)
	ok("хост: оба героя в гостях, с улицы не видны", await wait_until(func() -> bool:
		return p0.net_inside and p1.net_inside and not p0.visible and not p1.visible, WAIT))

	# --- 4. Клиент 0 вышел: снова цель.
	await barrier("left", -1, 40.0)
	ok("хост: клиент 0 вышел — снова цель и виден", await wait_until(func() -> bool:
		return not p0.net_inside and p0.net_targetable() and p0.visible, WAIT))
	_fresh(p0)
	hp0 = p0.hp
	_throw_at(p0)
	ok("хост: на улице звёздочка снова ранит", await wait_until(func() -> bool: return p0.hp < hp0, 3.0),
			"hp %.0f → %.0f" % [hp0, p0.hp])
	await barrier("done", -1, 40.0)
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var home: VillageHouse = World.house_of(SMITH)
	if home == null:
		ok("c%d: домик кузнеца есть и у клиента" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var door: Vector2 = _door_spot(home)
	await barrier("hit_out", -1, 40.0)

	# --- 2. Клиент 0 входит сам.
	if i == 0:
		await wait(0.3)
		await _press_e()
		ok("c0: E у двери — герой на карте домика", await wait_until(func() -> bool:
			return player.house == home and home.interior != null, WAIT))
	await barrier("inside", -1, 40.0)
	if i == 1:
		var pup: Player = hero_of(0)
		ok("c1: товарищ в домике, а я на улице — его марионетки на улице не видно", pup != null
				and await wait_until(func() -> bool: return pup.net_inside and not pup.visible, WAIT))
	await barrier("seen_out", -1, 40.0)

	# --- 3. Клиент 1 входит в тот же домик: товарищи видят друг друга.
	var other: Player = hero_of(1 - i)
	if i == 1:
		ok("c1: хост поставил к двери", await wait_until(func() -> bool:
			return player.global_position.distance_to(door) < 10.0, WAIT))
		await wait(0.3)
		await _press_e()
		ok("c1: E у двери — в том же домике", await wait_until(func() -> bool:
			return player.house == home and home.interior != null, WAIT))
	ok("c%d: товарищ в том же домике виден — поверх карты домика" % i, other != null
			and await wait_until(func() -> bool:
				return other.net_inside and other.visible and other.z_index > HouseInterior.Z, WAIT),
			"в гостях %s, виден %s, z %d" % [str(other.net_inside), str(other.visible), other.z_index] if other != null else "")
	await barrier("both", -1, 40.0)

	# --- 4. Клиент 0 выходит.
	if i == 0:
		await _press_e()
		ok("c0: E у двери изнутри — на улице", await wait_until(func() -> bool: return player.house == null, WAIT))
	await barrier("left", -1, 40.0)
	if i == 1 and other != null:
		ok("c1: товарищ вышел — его марионетка снова на улице", await wait_until(func() -> bool:
			return not other.net_inside and other.z_index < HouseInterior.Z, WAIT))
	await barrier("done", -1, 40.0)
	finish()
