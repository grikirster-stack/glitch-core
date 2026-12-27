extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_dedicated: выделенный сервер (--server, docs/server.md). У хоста нет своего
## героя: его запись в списке игроков — «Сервер» с видом Net.SERVER_LOOK. Клиенты его
## марионетку не заводят, фантомы его не выбирают, место он не занимает; клиенты
## видят друг друга, как обычно.
##
## Директор теней считает от игрока (#778): раньше в четырёх местах он брал героя хоста —
## невидимого «сервера» над серединой мира. Эхо «подходило» к точке над лагерем, проверка
## пути звала A* с клеткой вне мира (ошибка в журнале на каждое эхо), а награду за отбитый
## налёт не получал никто.
##
## Проба (меню «Наши миры»): клиент спрашивает свой сервер по игровому порту — тот отвечает,
## сколько на нём игроков (без записи «сервера») и идёт ли игра; игроком проба не становится.
##
## Сервер одного края: котолёт летает только над своей планетой (docs/server.md).
## Клиент 0 садится в кабину, клиент 1 остаётся на земле; кнопка стартует без него.
## Экипаж видит звёзды и получает рыбок, оставшийся — взлёт и посадку; мир, сид и
## площадка те же, бак и трюм после облёта пусты.
##
## До писем Первой семёрки отсюда не долететь, поэтому письмо залетает в окно на облёте
## (Tech.lap_letter, ADR-039): строка — всем, листок по кусочкам — экипажу; пока писем нет,
## перекличка зовёт не в другие края, а в облёт.


const Fair = preload("res://scripts/world/neighbor_fair.gd")

# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	var me: Dictionary = Net.peers.get(1, {})
	ok("в списке игроков хост — «Сервер» с особым видом", String(me.get("nick", "")) == Net.SERVER_NICK
			and int(me.get("look", 0)) == Net.SERVER_LOOK, str(me))
	ok("сервер место не занимает: мест на одно больше", Net.max_players == Balance.MP_MAX_PLAYERS + 1,
			"%d" % Net.max_players)
	var ghost: Player = scene.get("player") as Player
	await wait(0.3)
	ok("свой герой хоста — невидимый «сервер», не цель фантомам", ghost != null and ghost.server_ghost
			and not ghost.visible and not ghost.net_targetable())
	ok("фантом выбирает героя клиента, а не сервер", Threat.spawn_hero() != ghost and Threat.spawn_hero() != null)
	# «Сервер» не герой и для счёта: требование ядра и бюджет ночи — по числу игроков.
	ok("героев и игроков на связи — по числу клиентов, без «сервера»", Game.hero_count() == clients
			and Threat.players_online() == clients, "%d / %d" % [Game.hero_count(), Threat.players_online()])
	ok("строка «сервера» в пакет состояния не идёт", _state_rows() == clients, "%d" % _state_rows())
	_host_threat(ghost)
	await barrier("in")
	if not _at_port():
		await _host_lap()
	_host_fair(ghost)
	await barrier("fair")
	await barrier("done")
	finish()


func _host_fair(ghost: Player) -> void:
	var a: Player = hero_of(0)
	var b: Player = hero_of(1)
	ok("невидимый сервер не участвует в ярмарке", not Game.fair.command(ghost, Fair.Act.JOIN)["ok"])
	var entered: bool = Game.fair.command(a, Fair.Act.JOIN)["ok"] and Game.fair.command(b, Fair.Act.JOIN)["ok"]
	ok("два клиента записались в одном мире", entered)
	if not entered:
		return
	var mine: int = Game.fair.view(a)["id"]
	var other: int = Game.fair.view(b)["id"]
	ok("клиенты выбрали разные дела и приняли вызов", Game.fair.command(a, Fair.Act.FOCUS, 1)["ok"]
			and Game.fair.command(b, Fair.Act.FOCUS, 2)["ok"] and Game.fair.command(a, Fair.Act.INVITE, other)["ok"]
			and Game.fair.command(b, Fair.Act.ACCEPT, mine)["ok"])
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))["game"]
	var loaded := Fair.new()
	loaded.sites.restore(saved["fair_sites"])
	loaded.restore(saved["network_fair"])
	ok("в сохранении два игрока и две фермы, серверу нет личной таблицы",
			loaded.view(a).get("target") == other and loaded.view(b).get("target") == mine
			and loaded.view(a).get("next") == 1 and loaded.view(b).get("next") == 2
			and loaded.sites.lots.size() == 2 and loaded.view_for_peer(1).is_empty())


## Директор теней на сервере считает от игрока, а не от невидимого героя хоста (#778):
## тень выходит у клиента — её цель и точка подхода у него же; путь до клетки над миром
## A* не ищет; награду за отбитый налёт получает игрок.
func _host_threat(ghost: Player) -> void:
	var crew: Array = [hero_of(0), hero_of(1)]
	var at: Vector2 = (crew[1] as Player).global_position + Vector2(96.0, 0.0)
	# Клиенты стоят рядом: кто из двоих «ближний», решает директор — важно, что это игрок.
	var lead: Player = Threat.hero_near(at) as Player
	ok("герой у точки выхода тени — клиент, не «сервер»; у точки «сервера» — тоже клиент", crew.has(lead)
			and crew.has(Threat.hero_near(ghost.global_position)))
	var ghost_cell: Vector2i = World.world_to_cell(ghost.global_position)
	var floor_cell: Vector2i = World.world_to_cell((crew[1] as Player).global_position)
	ok("«сервер» висит над миром: путь к его клетке не ищем — ошибки A* в журнале нет", not World.in_bounds(ghost_cell.x, ghost_cell.y)
			and not Threat._echo_stands(floor_cell, ghost_cell), str(ghost_cell))
	if lead == null:
		return
	var made: Array = Threat.spawn_phantom("echo", at, {"seek": true, "harmless": true})
	var echo: Phantom = made[0] if not made.is_empty() else null
	ok("эхо вышло у клиента: его цель и точка подхода — клиент, а не точка над лагерем", echo != null
			and echo.player == lead and echo.approach_at.distance_to(lead.global_position) < 4.0 and echo.approach_t > 0.0
			and echo.approach_at.y > 0.0, "подход к %s" % (str(echo.approach_at) if echo != null else "—"))
	if echo != null:
		echo.alive = false
		echo.queue_free()
	# Клиенты стоят рядом, и чей ближе к середине клетки, решают доли шага: награда — одному из двоих.
	var scrap_of := func(hero: Player) -> int: return hero.inv.count_of(IDs.I.SCRAP)
	var scrap0: Array = crew.map(scrap_of)
	var ghost0: int = scrap_of.call(ghost)
	var keep: Array = [Game.raid_phase, Game.raid_active, Game.raid_remain, Game.raid_reward_id, Game.raid_number, Game.raid_target]
	Game.raid_number = Game.raid_reward_id + 1
	Game.raid_target = World.world_to_cell(lead.global_position)
	Threat._raid_finish(true)
	var scrap1: Array = crew.map(scrap_of)
	var got: Array = [scrap1[0] - scrap0[0], scrap1[1] - scrap0[1]]
	ok("награда за отбитый налёт — игроку у цели, а не «серверу»", got.max() == Balance.RAID_SCRAP and got.min() == 0
			and scrap_of.call(ghost) == ghost0, "лома %s → %s" % [str(scrap0), str(scrap1)])
	for i in crew.size():
		(crew[i] as Player).inv.remove_id(IDs.I.SCRAP, got[i])
	Game.raid_phase = keep[0]
	Game.raid_active = keep[1]
	Game.raid_remain = keep[2]
	Game.raid_reward_id = keep[3]
	Game.raid_number = keep[4]
	Game.raid_target = keep[5]
	if UI.hud != null:
		UI.hud.raid_line = ""


## В наших мирах котолёт стоит в порту хранителя, и своего у лагеря не строят: облёта там нет.
func _at_port() -> bool:
	return World.port_cell.x >= 0


## Облёт своей планеты: склад, груз, котолёт; на борту один из двух.
func _host_lap() -> void:
	var v: Voyage = Game.voyage
	ok("сервер одного края: цель — своя планета, другой край не выбрать", v.planet_locked()
			and v.target_biome() == v.biome and not v.can_fly_to(Biomes.SNOW)
			and Tr.shown(v.pick_target(null, Biomes.SNOW)).contains("одном краю"), Tr.shown(v.pick_target(null, Biomes.SNOW)))
	var spot: Vector2i = flat_cell()
	ok("хост: доска склада и сундук", spot.x >= 0 and MachineBase.place_machine("Storage", spot)
			and MachineBase.place_machine("Chest", spot + Vector2i(1, 0)))
	var chest: Chest = World.machines.get(spot + Vector2i(1, 0)) as Chest
	await wait(0.4)
	ok("груз облёта — четверть списка своего края", not v.cargo_need.is_empty()
			and v.cargo_need == Biomes.cargo(v.biome, true), str(v.cargo_need))
	if chest != null:
		for id in v.cargo_need:
			chest.receive_item(int(id), int(v.cargo_need[id]))
	await wait(0.4)
	ok("хост: котолёт построен", v.cargo_ready and v.build_rocket(null) == "" and v.rocket_cell.x >= 0)
	v.rocket_build = 1.0
	v.fuel = 1.0   # заправку проверяет сценарий rocket
	var pad: Vector2i = v.rocket_cell
	var world_seed: int = World.world_seed
	var here: String = World.biome
	ok("хост: клиент 0 у дверцы", await teleport_proxy(hero_of(0), v.rocket.door_pos() + Vector2(0.0, 4.0), 6.0))
	var stay: Vector2 = hero_of(1).global_position
	ok("хост: писем нет — перекличка зовёт облететь планету, а не в другие края", Tech.letters_done() == 0
			and RollCall.line(0) == RollCall.NOBODY_LAP)
	await barrier("lap_ready", -1, 40.0)
	ok("хост: на борту 1 из 2", await wait_until(func() -> bool: return v.aboard_n == 1, 8.0),
			"%d/%d" % [v.aboard_n, v.alive_n])
	await barrier("lap_aboard")
	ok("хост: кнопка стартует без того, кто остался на земле", v.request_launch(null) == "" and v.countdown > 0.0,
			Tr.shown(v.launch_block()))
	v.countdown = 1.0   # короче для теста
	ok("хост: облёт начался", await wait_until(func() -> bool: return v.flight >= 0.0, 6.0))
	ok("хост: облёт закончился", await wait_until(func() -> bool: return v.flight < 0.0, 12.0))
	ok("хост: мир, край и площадка те же — сервер никуда не улетел", World.world_seed == world_seed
			and World.biome == here and v.biome == here and v.rocket_cell == pad and v.rocket != null,
			"%d %s %s" % [World.world_seed, World.biome, str(v.rocket_cell)])
	ok("хост: бак и трюм после облёта пусты — следующий рейс собирают заново", is_zero_approx(v.fuel)
			and not v.is_loaded() and v.flights == 1, "бак %.2f, рейсов %d" % [v.fuel, v.flights])
	ok("хост: с облёта привезли письмо целиком — одно, из первого края", Tech.letter_done(0) and Tech.letters_done() == 1
			and " ".join(Chronicle.lines()).count("Сложено: «Письмо из Снега»") == 1, str(Tech.read_chapters))
	ok("хост: кто остался на земле, там и стоит", hero_of(1).global_position.distance_to(stay) < 40.0,
			"%.0f px" % hero_of(1).global_position.distance_to(stay))
	await barrier("lap_done", -1, 40.0)
	for mc in [spot, spot + Vector2i(1, 0)]:
		var m = World.machines.get(mc)
		if m != null and is_instance_valid(m):
			m.dismantle()
	v.reset()
	Tech.reset()


## Сколько строк игроков уйдёт клиентам в пакете состояния (герои без «сервера»).
func _state_rows() -> int:
	var n: int = 0
	for h in Game.players:
		if is_instance_valid(h) and not bool(h.get("server_ghost")):
			n += 1
	return n


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	await wait(0.5)
	var np = scene.get("net_players")
	var heroes: Dictionary = np.get("heroes") if np != null else {}
	ok("c%d: марионетки сервера нет" % i, not heroes.has(1), str(heroes.keys()))
	ok("c%d: видит второго клиента" % i, heroes.size() == clients - 1, "%d" % heroes.size())
	ok("c%d: героев в игре — только клиенты" % i, Game.players.size() == clients, "%d" % Game.players.size())
	if i == 1:
		await _client_probe()
	if not _at_port():
		await _client_lap(i)
	await barrier("fair")
	ok("c%d: личное дело, дуэль и оба бота без пятого двора сервера" % i, await wait_until(func() -> bool:
		var me: Dictionary = Game.fair.view(player)
		return (me.get("phase") == Fair.Phase.READY and me["next"] == i + 1 and me["target"] != me["id"]
				and me["rows"].size() == 4 and Game.fair.sites.lots.size() == 2), 8.0))
	await barrier("done")
	finish()


## Проба (меню «Наши миры», docs/server.md): клиент спрашивает свой же сервер по игровому
## порту, как спросило бы меню, — не входя в игру второй раз.
func _client_probe() -> void:
	var probe: ServerProbe = ServerProbe.new()
	add_child(probe)
	var got: Array = [{}]
	probe.finished.connect(func(r: Dictionary) -> void: got[0] = r)
	probe.start(String(Net.session.get("host_ip", "127.0.0.1")), int(Net.session.get("port", 0)))
	var answered: bool = await wait_until(func() -> bool: return not (got[0] as Dictionary).is_empty(), 8.0)
	var r: Dictionary = got[0]
	ok("c1: проба выделенного сервера: в сети, игроков — по числу клиентов (без «сервера»), мест — без его места, игра идёт, версия та же — войти можно",
			answered and bool(r.get("online", false)) and int(r.get("n", -1)) == clients
			and int(r.get("max", -1)) == Balance.MP_MAX_PLAYERS and r.get("st") == "game" and int(r.get("day", 0)) >= 1
			and r.get("name") == String(Net.session.get("session_name", "")) and r.get("biome") == World.biome
			and int(r.get("proto", -1)) == Net.PROTO and r.get("why") == "" and WorldList.can_join(r)
			and WorldList.status_line(r) == "в сети · котиков: %d" % clients, str(r))
	await wait(1.0)
	ok("c1: проба — не игрок: список игроков прежний", Net.peers.size() == clients + 1 and Game.players.size() == clients,
			"в списке %d" % Net.peers.size())
	probe.queue_free()


## Облёт: клиент 0 летит, клиент 1 смотрит с земли.
func _client_lap(i: int) -> void:
	var v: Voyage = Game.voyage
	player.invuln = 1.0e9
	Game.fish_in_scenario = true
	await barrier("lap_ready", -1, 40.0)
	ok("c%d: котолёт стоит, кадр ROCKET говорит «облёт»" % i, await wait_until(func() -> bool:
		return v.rocket_cell.x >= 0 and v.rocket != null and v.planet_locked(), 6.0))
	var fish0: int = Profile.read_fish()
	if i == 0:
		await wait(0.3)
		hold(KEY_E)
		await wait(0.15)
		release(KEY_E)
		ok("c0: E у дверцы — в кабине", await wait_until(func() -> bool: return player.house is Rocket, 3.0))
	await barrier("lap_aboard")
	ok("c%d: полёт идёт" % i, await wait_until(func() -> bool: return v.flight >= 0.0, 10.0))
	await wait(1.0)
	if i == 0:
		ok("c0: экипаж видит звёзды", UI.flight.in_flight() and v.rides_local())
	else:
		ok("c1: остался на земле — звёзд нет, котолёт ушёл в небо", not UI.flight.in_flight()
				and v.rocket != null and v.rocket._lift() > 20.0, "подъём %.0f px" % (v.rocket._lift() if v.rocket != null else -1.0))
	ok("c%d: посадка" % i, await wait_until(func() -> bool: return v.flight < 0.0, 14.0))
	await wait(0.6)
	ok("c%d: мир тот же, котолёт на площадке" % i, World.biome == v.biome and v.rocket != null
			and is_zero_approx(v.rocket._lift()))
	if i == 0:
		ok("c0: экипажу — рыбки за облёт", await wait_until(func() -> bool:
			return Profile.read_fish() == fish0 + Voyage.LAP_FISH, 5.0), "%d → %d" % [fish0, Profile.read_fish()])
		ok("c0: после облёта — всё ещё в кабине", player.house is Rocket)
	else:
		ok("c1: рыбок за чужой облёт нет", Profile.read_fish() == fish0, "%d → %d" % [fish0, Profile.read_fish()])
	ok("c%d: письмо, которое залетело в окно, — в журнале у каждого, одной строкой" % i, await wait_until(func() -> bool:
		return Tech.letter_done(0) and note_has("в окно котолёта залетело письмо"), 5.0)
			and not note_has("кусочек") and note_has(String(Lore.letter_author(0)["name"])), str(note_texts()))
	var marks: LetterMarks = null
	for n in get_tree().current_scene.get_children():
		if n is LetterMarks:
			marks = n
	if i == 0:
		ok("c0: экипаж читает его прямо в кабине, кусочек за кусочком", marks != null and marks.paper.visible
				and marks.paper.title == "Письмо из Снега · 1/3" and marks._sheets.size() >= 3,
				"" if marks == null else "%s, в очереди %d" % [marks.paper.title, marks._sheets.size()])
	else:
		ok("c1: кто остался на земле, тому листок не мешает", marks != null and not marks.paper.visible)
	await barrier("lap_done", -1, 40.0)
	Game.fish_in_scenario = false
