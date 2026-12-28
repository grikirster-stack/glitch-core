extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_links: созвездие миров (docs/adr/0009-living-universe.md § 8, этап К2). Два независимых
## сервера на одной машине знают друг о друге через общую папку. Хост сценария — выделенный
## сервер обычного мира («альфа», без порта). Второй сервер — отдельный процесс Godot со своим
## миром «Поляна Попрыгуна», где есть порт (рейсы там даром — так записано в файле мира теста).
##
## Клиент садится в котолёт «альфы», сервер жмёт кнопку: в общую папку ложится запись о рейсе,
## клиенту уходит TRAVEL с адресом «Поляны». Клиент переподключается и строит чужой мир по
## файлу из приветствия: свой герой этого мира (стартовый набор, без вещей из «альфы») стоит
## у дверцы котолёта порта. Потом клиент сам жмёт кнопку в порту и возвращается: в «альфе» его
## ждёт прежний герой с рюкзаком, а котолёт сел у лагеря с оплаченным «обратно».
##
## Хроника миров (Chronicle) записывает рейсы: «альфа» — кто и куда улетел и кто откуда
## вернулся; «Поляна» — кто и откуда прилетел, и клиент читает это в её хронике.
##
## Трюм котолёта (ADR-009 § 7, этап К5б): в отсеке героя клиента в «альфе» — резина. Рейс уносит
## её записью в папку созвездия, «Поляна» кладёт груз в отсек того же игрока и говорит ему; клиент
## в кабине «Поляны» забирает резину пустой лапой — она в рюкзаке его здешнего героя.

## Вещь, которой нет ни в одном стартовом наборе: по ней видно, чей это рюкзак.
const MARK: int = IDs.I.CRYSTAL
## Груз трюма: резины в стартовых наборах тоже нет.
const CARGO: int = IDs.I.RUBBER
const CARGO_N: int = 5
const FAR_ID: String = "glade"
const FAR_TITLE: String = "Поляна Попрыгуна"


func _links_dir(port: int) -> String:
	return ProjectSettings.globalize_path("user://mp_share/links_%d/" % port)


## Записан ли в хронике рейс вида kind («in» — сюда, «out» — отсюда) героя nick и мира world.
func _flight_noted(kind: String, nick: String, world: String) -> bool:
	for rec in Chronicle.list:
		for e in rec["ev"]:
			if String(e[0]) == kind and String(e[1]) == nick and String(e[2]) == world:
				return true
	return false


func run_host() -> void:
	Chronicle.reset()
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 20.0))
	var port: int = int(Net.session.get("port", 0))
	var far_port: int = port + 300
	Links.configure(_links_dir(port), "alpha")
	Links.wipe()
	ok("созвездие включено (выделенный сервер)", Links.active() and Net.dedicated)
	var v: Voyage = Game.voyage
	await wait(0.6)
	ok("соседей нет — сервер живёт одним краем: облёт планеты", v.planet_locked() and not v.links_mode())
	var pid: int = _start_far_server(port, far_port)
	ok("сервер соседнего мира запущен", pid > 0)
	var seen: bool = await wait_until(func() -> bool:
		var c: Dictionary = Links.neighbor(FAR_ID, true)
		return not c.is_empty() and Links.why_not(c) == "", 60.0)
	var card: Dictionary = Links.neighbor(FAR_ID, true)
	ok("сосед появился в общей папке: название его мира, порт, порт котолётов", seen and String(card.get("name", "")) == FAR_TITLE
			and int(card.get("port", 0)) == far_port and bool(card.get("dock", false)), str(card))
	await wait(0.6)
	ok("теперь котолёт летает в мир соседа", v.links_mode() and not v.planet_locked()
			and v.target_biome() == Voyage.LINK + FAR_ID, v.target_biome())
	var p0: Player = hero_of(0)
	var nick0: String = String(p0.nick)
	p0.inv.add(MARK, 7)
	# Трюм: резина уже в отсеке героя клиента (класть её ящиком проверяет mp_world_hold).
	var uid0: int = WorldHold.key_of(p0)
	v.hold.receive(uid0, [[CARGO, CARGO_N]])
	v.hold.news.clear()
	# Котолёт «альфы» сразу готов: билет в трюме, бак полон (их проверяет сценарий port).
	v.rocket_cell = v.find_pad(World.world_to_cell(World.spawn_point) + Vector2i(14, 0))
	v.rocket_build = 1.0
	v.loaded_for = Voyage.LINK + FAR_ID
	v.fuel = 1.0
	v._sync_rocket_node()
	ok("котолёт стоит", v.rocket != null)
	# Справа от котолёта — камень в рост героя: в мире там стена, а в кабине — проход к кнопке.
	for dy in [0, 1]:
		World.set_tile(v.rocket_cell.x + 3, v.rocket_cell.y - dy, IDs.T.STONE)
	var door: Vector2 = v.rocket.door_pos() + Vector2(0.0, 4.0)
	ok("клиент у дверцы", await teleport_proxy(p0, door, 6.0))
	share_put("far_port", far_port)
	await barrier("rocket")
	ok("клиент сел — на борту 1", await wait_until(func() -> bool: return v.aboard_n == 1, 8.0), "%d" % v.aboard_n)
	# В кабине клиент отошёл к красной кнопке: у кабины своя карта, в мире это — справа от
	# котолёта, сквозь камень. Хост не возвращает его к дверце: в кабине «не в стене» не сверяют.
	ok("клиент прошёл по кабине к кнопке — стена снаружи ему не мешает", await wait_until(func() -> bool:
		return p0.global_position.x > door.x + 60.0, 8.0), "%.0f" % (p0.global_position.x - door.x))
	ok("летят те, кто сел: кнопка стартует", v.request_launch(null) == "" and v.countdown > 0.0, Tr.shown(v.launch_block()))
	v.countdown = 0.5
	ok("клиент ушёл с сервера «альфы»", await wait_until(func() -> bool: return Net.peers.size() <= 1, 20.0))
	ok("остальным сказали, куда он летит, а не «выходит из игры»", note_has("%s летит в мир «%s»." % [nick0, FAR_TITLE])
			and not note_has("выходит из игры"), str(note_texts()))
	ok("груз клиента улетел с ним: отсек в «альфе» пуст", v.hold.list_of(uid0).is_empty(), str(v.hold.list_of(uid0)))
	ok("хроника «альфы»: рейс в мир «%s» — с ником улетевшего" % FAR_TITLE, nick0 != "" and _flight_noted("out", nick0, FAR_TITLE),
			str(Chronicle.list))
	ok("котолёт без порта улетел с экипажем; герой клиента остался ждать в «альфе» с рюкзаком", v.rocket_cell.x < 0
			and Net.parked.has(client_uid(0)) and _parked_count(client_uid(0), MARK) == 7, "в парковке %d" % Net.parked.size())
	var parked_at: Vector2 = ((Net.parked.get(client_uid(0), {}) as Dictionary).get("state", {}) as Dictionary).get("pos", Vector2.ZERO)
	ok("ждёт он у дверцы, а не там, где в мире приходится кресло у кнопки", parked_at.distance_to(door) < 2.0,
			"%s, дверца %s" % [str(parked_at), str(door)])
	# Клиент гостит на «Поляне» и возвращается сам: кнопку там жмёт он.
	var back: bool = await wait_until(func() -> bool: return Net.peers.size() >= 2 and hero_of(0) != null, 120.0)
	ok("клиент вернулся рейсом из «Поляны»", back)
	if back:
		ok("котолёт сел у лагеря: бак полон, в трюме оплаченное «обратно»", await wait_until(func() -> bool:
			return v.rocket_cell.x >= 0 and v.rocket != null, 10.0) and is_equal_approx(v.fuel, 1.0)
				and v.loaded_for == Voyage.LINK + FAR_ID and v.free_leg, "трюм «%s»" % v.loaded_for)
		var hero: Player = hero_of(0)
		ok("его герой — прежний, с рюкзаком, и стоит у дверцы котолёта", hero.inv.count_of(MARK) == 7 and v.rocket != null
				and hero.global_position.distance_to(v.rocket.door_pos()) < 80.0, "меток %d" % hero.inv.count_of(MARK))
		ok("хроника «альфы»: и рейс из мира «%s» — он же вернулся" % FAR_TITLE, _flight_noted("in", nick0, FAR_TITLE),
				str(Chronicle.list))
		ok("о прилёте сказали одной строкой — гостем из соседнего мира", note_has("Гость из мира «%s»: %s!" % [FAR_TITLE, nick0])
				and not note_has("%s входит в игру." % nick0), str(note_texts()))
	ok("клиент закончил дома", await wait_exit([0], 60.0))
	if pid > 0:
		OS.kill(pid)
	share_clear(["far_port"])
	Links.wipe()
	Links.configure("", "")
	# Хост живёт дальше для следующих сценариев: котолёт и цели — с нуля.
	v.reset()
	finish()


func _parked_count(uid: int, item: int) -> int:
	var n: int = 0
	var st = (Net.parked.get(uid, {}) as Dictionary).get("state", {})
	if st is Dictionary:
		for e in st.get("inv", []):
			if e is Array and e.size() >= 2 and int(e[0]) == item:
				n += int(e[1])
	return n


## Сервер соседнего мира: отдельный процесс со своим файлом мира. Файл — «Поляна Попрыгуна»
## с бесплатным билетом: у новичка в стартовом наборе нет шести брёвен на настоящий.
func _start_far_server(port: int, far_port: int) -> int:
	var j = JSON.parse_string(FileAccess.get_file_as_string("res://worlds/keeper_glade.json"))
	if not (j is Dictionary):
		return -1
	j["keeper"]["port"]["ticket"] = []
	var world_path: String = ProjectSettings.globalize_path("user://mp_share/links_world_%d.json" % port)
	DirAccess.make_dir_recursive_absolute(world_path.get_base_dir())
	var f: FileAccess = FileAccess.open(world_path, FileAccess.WRITE)
	if f == null:
		return -1
	f.store_string(JSON.stringify(j))
	f.close()
	var args: PackedStringArray = PackedStringArray()
	if not OS.has_feature("template"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--headless", "--", "--server=%d" % far_port, "--mp-bind=%s" % MpRunner.LOOPBACK, "--no-upnp",
			"--new-world", "--seed=%d" % int(scene.get("seed_value")), "--name=Поляна %d" % far_port,
			"--world=%s" % world_path, "--links=%s" % _links_dir(port), "--link-id=%s" % FAR_ID, "--server-stats=0"])
	return OS.create_process(OS.get_executable_path(), args)


func run_client(i: int) -> void:
	var v: Voyage = Game.voyage
	player.invuln = 1.0e9
	# Хост до барьера поднимает сервер соседнего мира и ждёт его карточку до минуты: на
	# занятой машине третий процесс стартует дольше обычных тридцати секунд барьера.
	await barrier("rocket", -1, 100.0)
	var far_port: int = int(share_get("far_port")) if share_get("far_port") != null else 0
	var home_port: int = int(Net.session.get("port", 0))
	ok("c%d: метка в рюкзаке до полёта; на доске — мир соседа" % i, await wait_until(func() -> bool:
		return player.inv.count_of(MARK) == 7 and v.links_mode(), 8.0), "%d · %s" % [player.inv.count_of(MARK), str(v.links)])
	ok("c%d: цель котолёта — «%s»" % [i, FAR_TITLE], v.dest_name(v.target_biome()) == FAR_TITLE and not v.port_mode(),
			v.dest_name(v.target_biome()))
	await _board(i)
	hold(KEY_D)
	await wait(0.9)
	release(KEY_D)
	ok("c%d: полёт, экран называет мир" % i, await wait_until(func() -> bool: return v.flight >= 0.0, 15.0)
			and v.flight_line(1.0).contains(FAR_TITLE), v.flight_line(1.0))
	var hopped: bool = await wait_until(func() -> bool:
		return Net.is_client() and int(Net.session.get("port", 0)) == far_port and far_port > 0, 45.0)
	ok("c%d: переподключился к серверу соседнего мира" % i, hopped, "%s" % str(Net.session.get("port", 0)))
	ok("c%d: снимок мира получен" % i, await wait_until(func() -> bool: return not v._await_snapshot, 40.0))
	ok("c%d: это другой мир — его файл из приветствия: название, порт, хранитель" % i, WorldPack.active()
			and WorldPack.title() == FAR_TITLE and World.port_cell.x >= 0 and World.keeper_post() != null, WorldPack.title())
	ok("c%d: котолёт порта стоит на площадке; отсюда — рейс домой, билет не нужен" % i, await wait_until(func() -> bool:
		return v.rocket != null and v.rocket_cell == World.port_cell and v.port_mode() and v.links_mode(), 10.0)
			and v.cargo_need.is_empty() and is_equal_approx(v.fuel, 1.0), "%s · %s" % [str(v.rocket_cell), str(v.links)])
	ok("c%d: герой у дверцы котолёта порта" % i, v.rocket != null and await wait_until(func() -> bool:
		return player.global_position.distance_to(v.rocket.door_pos()) < 60.0, 10.0),
			"%s" % str(player.global_position))
	ok("c%d: рюкзак тут свой — стартовый набор этого мира, вещей из «альфы» нет" % i, await wait_until(func() -> bool:
		return player.inv.count_of(MARK) == 0 and player.inv.count_of(IDs.I.LAMP) > 0, 10.0),
			"меток %d, ламп %d" % [player.inv.count_of(MARK), player.inv.count_of(IDs.I.LAMP)])
	ok("c%d: посадка — экран полёта погас; игра назвала мир и сказала про рюкзак" % i, await wait_until(func() -> bool:
		return v.flight < 0.0 and not v.sees_flight(), 12.0) and note_has("Посадка! Это мир «%s»" % FAR_TITLE)
			and note_has("Рюкзак тут свой"), "полёт %.1f" % v.flight)
	ok("c%d: доска порта и соседи пришли сразу за снимком мира" % i, v.board_cell == World.port_board
			and World.port_board.x >= 0 and v.links.size() == 1, "доска %s" % str(v.board_cell))
	var me: String = String(Net.session.get("nick", ""))
	ok("c%d: хроника «Поляны» записала рейс — кто и из какого мира прилетел; клиент читает её у себя" % i, me != ""
			and await wait_until(func() -> bool: return _flight_noted("in", me, "Тест mp_links"), 15.0), str(Chronicle.list))
	ok("c%d: груз из трюма «альфы» прилетел — в отсеке здешнего трюма, сказано" % i, await wait_until(func() -> bool:
		return v.hold.mine == [[CARGO, CARGO_N]] and note_has("В трюме котолёта твой груз: 1 стопка"), 15.0), str(v.hold.mine))
	# Обратно — сам: кабина и красная кнопка. Сначала — забрать груз из трюма.
	await _board(i)
	_select_empty()
	v.hold_use(player)
	ok("c%d: в кабине «Поляны» пустой лапой — резина в рюкзаке здешнего героя, отсек пуст" % i, await wait_until(func() -> bool:
		return player.inv.count_of(CARGO) == CARGO_N and v.hold.mine.is_empty(), 10.0),
			"резины %d, отсек %s" % [player.inv.count_of(CARGO), str(v.hold.mine)])
	ok("c%d: на борту — кнопка даёт отсчёт" % i, await wait_until(func() -> bool:
		if v.countdown < 0.0 and v.flight < 0.0:
			v.request_launch(player)
		return v.countdown >= 0.0 or v.flight >= 0.0, 10.0), Tr.shown(v.launch_block()))
	var home: bool = await wait_until(func() -> bool:
		return Net.is_client() and int(Net.session.get("port", 0)) == home_port, 60.0)
	ok("c%d: вернулся на сервер «альфы»" % i, home, "%s" % str(Net.session.get("port", 0)))
	ok("c%d: снимок домашнего мира" % i, await wait_until(func() -> bool: return not v._await_snapshot, 40.0))
	ok("c%d: дома файл чужого мира снят, а рюкзак — прежний" % i, not WorldPack.active() and await wait_until(func() -> bool:
		return player.inv.count_of(MARK) == 7, 12.0), "меток %d" % player.inv.count_of(MARK))
	ok("c%d: посадка дома: полёт закончен, мир назван" % i, await wait_until(func() -> bool: return v.flight < 0.0, 12.0)
			and note_has("Посадка! Это мир «Тест mp_links»"), "полёт %.1f" % v.flight)
	ok("c%d: котолёт сел у лагеря, в трюме «обратно»" % i, await wait_until(func() -> bool:
		return v.rocket != null and v.loaded_for == Voyage.LINK + FAR_ID and v.is_loaded(), 10.0), "трюм «%s»" % v.loaded_for)
	finish()


func _select_empty() -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


## Клиент: E у дверцы — в кабину.
func _board(i: int) -> void:
	var v: Voyage = Game.voyage
	var inside: bool = false
	for attempt in 3:
		if player.house is Rocket:
			inside = true
			break
		hold(KEY_E)
		await wait(0.15)
		release(KEY_E)
		inside = await wait_until(func() -> bool: return player.house is Rocket, 3.0)
		if inside:
			break
	ok("c%d: в кабине" % i, inside and v.rocket != null)
