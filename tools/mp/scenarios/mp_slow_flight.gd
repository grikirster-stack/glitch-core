extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_slow_flight: перелёт, когда у кого-то слабое устройство (docs/rocket.md, «Сервер и биомы»). Новый край каждый
## строит у себя сам, и кадр в это время стоит: на ПК — секунды, на телефоне — дольше самого полёта. Нашёл это
## сквозной прогон сюжета вдвоём (mp_story) на загруженном ПК.
##  * хозяин строит край FREEZE_SEC — друг ждёт среди звёзд: строка называет «Снег», посадка одна и уже в «Снегу», а
##    «Связь с хостом прерывается…» в ленте нет. Раньше друг садился в прежнем краю, а связь рвалась; снимок края
##    стирал полёт, и звёзды начинались заново — с чужим названием: «Летим в «Мурград»…»;
##  * друг строит край FREEZE_SEC — хозяин уже сел, но его ждёт: никто не вышел, снимок края отдан, мир у друга живой.
##    Раньше посадка хозяина возвращала обычный таймаут (3–8 с), и друга выбрасывало из игры;
##  * все на месте — через Net.JOIN_GRACE_MS связь снова обычная: настоящий обрыв замечают, как всегда;
##  * котолёт улетел без котика (вселенная) — экрана полёта у того, кто остался, нет, и о посадке ему не говорят.

## Дольше обычного таймаута (Net.PEER_TIMEOUT_MAX_MS) и короче терпеливого (Net.PATIENT_MIN_MS).
const FREEZE_SEC: float = 12.0
const LINK_NOTE: String = "Связь с хостом прерывается…"


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var left: Array = []
	var on_left: Callable = func(id: int, _info: Dictionary) -> void: left.append(id)
	ok("хозяин и друг в одном мире", await wait_players(2, 45.0) and await wait_proxies(1, 20.0))
	var peer: int = peer_of_uid(client_uid(0))
	ok("вход позади, связь обычная", await wait_until(func() -> bool:
		return not Net.is_joining(peer), Net.JOIN_GRACE_MS / 1000.0 + 5.0))
	Net.peer_left.connect(on_left)
	var v: Voyage = Game.voyage
	var home: int = World.world_seed
	player.invuln = 1.0e9
	await barrier("ready", -1, 60.0)

	# --- Слабое устройство у хозяина. Груз, дуги и красную кнопку проверяет mp_rocket.
	v._start_flight()
	await wait_until(func() -> bool: return v.flight >= 1.5, 10.0)
	OS.delay_msec(int(FREEZE_SEC * 1000.0))
	ok("хозяин строил «Снег» %d с и прилетел" % int(FREEZE_SEC), await wait_until(func() -> bool:
		return v.biome == Biomes.SNOW and v.flight < 0.0, 60.0))
	await barrier("snow", -1, 60.0)
	ok("друг его дождался и долетел", left.is_empty() and Net.peers.has(peer) and Game.net_world.synced.has(peer),
			"ушли: %s" % str(left))
	ok("все на месте — связь снова обычная", await wait_until(func() -> bool:
		return not Net.is_joining(peer), Net.JOIN_GRACE_MS / 1000.0 + 5.0))
	await barrier("back", -1, 60.0)

	# --- Слабое устройство у друга.
	v.target = Biomes.MEADOW
	v._start_flight()
	ok("хозяин уже дома", await wait_until(func() -> bool: return v.biome == Biomes.MEADOW and v.flight < 0.0, 60.0)
			and World.world_seed == home)
	ok("друг ещё строит мир — хозяин его ждёт", Net.peers.has(peer) and Net.is_joining(peer), "ушли: %s" % str(left))
	await barrier("home", -1, 60.0)
	ok("друг строил мир %d с — и он в игре, снимок края у него" % int(FREEZE_SEC), left.is_empty() and Net.peers.has(peer)
			and Game.net_world.synced.has(peer), "ушли: %s" % str(left))
	var cell: Vector2i = v.rocket_cell + Vector2i(4, -1)
	World.set_tile(cell.x, cell.y, IDs.T.STONE)
	share_put("tile", cell)
	await barrier("tile", -1, 30.0)
	Net.peer_left.disconnect(on_left)
	await barrier("done", -1, 30.0)
	await wait_exit([0], 15.0)
	v.reset()
	Tech.reset()
	Game.time_of_day = 0.3
	for b in Biomes.ORDER:
		Save.remove(v.park_slot(b))
	Save.remove(v.main_slot())
	share_clear(["tile"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var v: Voyage = Game.voyage
	player.invuln = 1.0e9
	await _stays_home(i)
	await barrier("ready", -1, 60.0)
	notes.clear()

	# --- Хозяин строит край долго: ждём среди звёзд.
	ok("c%d: летим" % i, await wait_until(func() -> bool: return v.flight >= 0.0, 10.0))
	var way: Dictionary = {"last": 0.0, "again": 0, "early": false, "lines": []}
	var came: bool = await wait_until(func() -> bool:
		way["early"] = bool(way["early"]) or (World.biome != Biomes.SNOW and v.flight < 0.0)
		if v.flight >= 0.0:
			way["again"] = int(way["again"]) + int(v.flight < float(way["last"]) - 0.5)
			way["last"] = v.flight
			var line: String = v.flight_line(v.flight)
			if not (way["lines"] as Array).has(line):
				(way["lines"] as Array).append(line)
		return World.biome == Biomes.SNOW and not v._await_snapshot and v.flight < 0.0, 60.0)
	# Кто оставил письмо, решает сид мира: «оставила» или «оставил».
	ok("c%d: дождался хозяина среди звёзд — посадка одна, в «Снегу», и про письмо сказали" % i, came and not bool(way["early"])
			and notes_with("Посадка!") == 1 and notes_with("Посадка! Это «Снег»") == 1 and notes_with("тебе письмо!") == 1,
			"рано: %s | %s" % [way["early"], str(notes)])
	ok("c%d: полёт один, и экран всю дорогу называл «Снег»" % i, int(way["again"]) == 0
			and not (way["lines"] as Array).any(func(line: String) -> bool: return line.contains("«") and not line.contains("«Снег»")),
			"заново %d, %s" % [way["again"], str(way["lines"])])
	ok("c%d: хозяин молчал — «%s» в ленте нет" % [i, LINK_NOTE], notes_with(LINK_NOTE) == 0, str(notes))
	if not came:
		finish()
		return
	await barrier("snow", -1, 60.0)
	await barrier("back", -1, 60.0)

	# --- Долго строит друг: хозяин уже сел.
	ok("c%d: узнал, что летим домой" % i, await wait_until(func() -> bool: return World.biome == Biomes.MEADOW, 40.0))
	OS.delay_msec(int(FREEZE_SEC * 1000.0))
	ok("c%d: строил мир %d с — и долетел" % [i, int(FREEZE_SEC)], await wait_until(func() -> bool:
		return Net.is_client() and v.biome == Biomes.MEADOW and not v._await_snapshot and v.flight < 0.0, 40.0),
			"в сети %s, ждёт снимок %s" % [Net.is_client(), v._await_snapshot])
	if not Net.is_client():
		finish()
		return
	ok("c%d: стоит у котолёта" % i, v.rocket != null and player.global_position.distance_to(v.rocket.door_pos()) < 60.0)
	await barrier("home", -1, 60.0)
	await barrier("tile", -1, 60.0)
	var cell = share_get("tile")
	ok("c%d: мир живой — блок хозяина виден" % i, cell is Vector2i and await wait_until(func() -> bool:
		return World.get_tile_v(cell) == IDs.T.STONE, 6.0))
	await barrier("done")
	finish()


## Вселенная: на борту друзья, а этот котик остался. Кадр котолёта — такой, какой прислал бы её сервер.
func _stays_home(i: int) -> void:
	var v: Voyage = Game.voyage
	await wait_until(func() -> bool: return Game.net_world.is_joined, 25.0)
	notes.clear()
	v.apply_state(v.state_dict().merged({"fl": true, "lk": false}, true))
	var started: bool = v.flight >= 0.0
	var stars: bool = v.sees_flight() or UI.flight.in_flight()
	v.apply_state(v.state_dict().merged({"fl": false}, true))
	var over: bool = await wait_until(func() -> bool: return v.flight < 0.0, 12.0)
	ok("c%d: котолёт улетел без котика — звёзд вместо двора нет, о посадке не говорят" % i, started and not stars and over
			and notes_with("Посадка!") == 0, "полёт %s, звёзды %s, кончился %s | %s" % [started, stars, over, str(notes)])
