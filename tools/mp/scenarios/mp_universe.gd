extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_universe: вселенная на своём сервере (docs/rocket.md, этап 4). Хост — выделенный
## сервер Мурграда в режиме вселенной. Клиент садится в котолёт, хост жмёт кнопку: в
## полёте сервер пишет героя в общую папку, поднимает процесс «Снега» (отдельный Godot,
## порт +10) и шлёт клиенту TRAVEL с портом. Клиент переподключается, строит мир «Снега»
## и берёт снимок; рюкзак — тот же (герой из папки вселенной), котолёт — у лагеря.

const MARK: int = IDs.I.LAMP


func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 20.0))
	var port: int = int(Net.session.get("port", 0))
	Universe.uname = "mpu%d" % port
	Universe.base_port = port
	Universe.bind_ip = "127.0.0.1"
	Universe.sleep_after = 60.0
	Universe.wipe()
	ok("вселенная включена (выделенный сервер)", Universe.active() and Net.dedicated)
	var v: Voyage = Game.voyage
	var p0: Player = hero_of(0)
	p0.inv.add(MARK, 7)
	# Котолёт сразу готов: груз в трюме, бак полон (их проверяют сценарии rocket и mp_rocket).
	v.rocket_cell = v.find_pad(World.world_to_cell(World.spawn_point) + Vector2i(14, 0))
	v.rocket_build = 1.0
	v.loaded_for = Biomes.SNOW
	v.fuel = 1.0
	v._sync_rocket_node()
	ok("котолёт стоит", v.rocket != null)
	ok("клиент у дверцы", await teleport_proxy(p0, v.rocket.door_pos() + Vector2(0.0, 4.0), 6.0))
	share_put("marks", p0.inv.count_of(MARK))
	await barrier("rocket")
	ok("клиент сел — на борту 1", await wait_until(func() -> bool: return v.aboard_n == 1, 8.0), "%d" % v.aboard_n)
	ok("на сервере улетают те, кто сел: кнопка стартует", v.request_launch(null) == "" and v.countdown > 0.0)
	v.countdown = 0.5
	ok("процесс «Снега» поднят", await wait_until(func() -> bool: return Universe.is_alive(Biomes.SNOW), 15.0))
	ok("маршрут в «Снег» открыт во вселенной", Universe.routes().has(Biomes.SNOW))
	ok("клиент ушёл с сервера Мурграда", await wait_until(func() -> bool: return Net.peers.size() <= 1, 15.0))
	ok("котолёт улетел из Мурграда", v.rocket_cell.x < 0)
	ok("клиент закончил в «Снеге»", await wait_exit([0], 90.0))
	var pid: int = int(Universe.spawned.get(Biomes.SNOW, -1))
	if pid > 0:
		OS.kill(pid)
	share_clear(["marks"])
	Universe.wipe()
	Universe.uname = ""
	# Хост живёт дальше для следующих сценариев: котолёт и маршруты — с нуля.
	v.reset()
	finish()


func _on_snow_server(home_port: int) -> bool:
	return Net.is_client() and int(Net.session.get("port", 0)) == home_port + Universe.PORT_STEP \
			and World.biome == Biomes.SNOW


func run_client(i: int) -> void:
	var v: Voyage = Game.voyage
	player.invuln = 1.0e9
	await barrier("rocket")
	var marks = share_get("marks")
	ok("c%d: метка в рюкзаке до полёта" % i, await wait_until(func() -> bool:
		return marks != null and player.inv.count_of(MARK) == int(marks), 5.0), str(marks))
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	ok("c%d: в кабине" % i, await wait_until(func() -> bool: return player.house is Rocket, 4.0))
	var home_port: int = int(Net.session.get("port", 0))
	ok("c%d: полёт" % i, await wait_until(func() -> bool: return v.flight >= 0.0, 15.0))
	var hopped: bool = await wait_until(func() -> bool:
		return _on_snow_server(home_port), 45.0)
	ok("c%d: переподключился к серверу «Снега» (порт +10)" % i, hopped,
			"%s %s" % [str(Net.session.get("port", 0)), World.biome])
	ok("c%d: снимок мира «Снега»" % i, await wait_until(func() -> bool: return not v._await_snapshot, 30.0))
	ok("c%d: рюкзак тот же (герой из папки вселенной)" % i, await wait_until(func() -> bool:
		return marks != null and player.inv.count_of(MARK) == int(marks), 10.0), "%d" % player.inv.count_of(MARK))
	ok("c%d: котолёт сел у лагеря «Снега»" % i, await wait_until(func() -> bool:
		return v.rocket_cell.x >= 0 and v.rocket != null, 10.0))
	ok("c%d: герой у дверцы" % i, v.rocket != null and await wait_until(func() -> bool:
		return player.global_position.distance_to(v.rocket.door_pos()) < 60.0, 8.0))
	finish()
