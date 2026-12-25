extends ScenarioBase
## Запись прогона в сетевой игре (#1514). Ребёнок зашёл клиентом на сервер — а в записи было
## 14 строк «впервые в лапах» в 0:00 и 31 «простой» подряд без единого «снова играет»:
##  * первый пакет инвентаря после входа (NetPlayers._on_inv) помечает виденное молча — это весь
##    забег героя, а не находки; следующий пакет с новым предметом — находка, сигнал идёт;
##  * прыжок часов (у клиента часы подтягиваются к хосту каждым пакетом) не взводит простой
##    заново: без нажатий простой один;
##  * окно игры в фоне — строкой, простой там не копится, возвращение — сколько было в фоне;
##  * в шапке записи — сеть: клиент чьего сервера и своя ли это сеть, хост — какой игры;
##  * настройку «Запись прогона» слушает только игра с окном: у сервера игрока нет.

var _log: PlaytestLog = null


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_log = playtest_log()
	scene.add_child(_log)
	await wait(0.3)
	_header()
	_windowless()
	await _first_inv()
	await _clock_jumps()
	await _background()
	var path: String = _log.path
	_log.queue_free()
	await wait(0.3)
	var text: String = FileAccess.get_file_as_string(path)
	ok("в итоге — сколько окно было в фоне", text.contains("окно в фоне 1 раз ("), text.substr(text.find("Итог:"), 160))
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_basename() + "_map.png")
	Engine.time_scale = 1.0
	finish()


func _text() -> String:
	return FileAccess.get_file_as_string(_log.path) if _log != null else ""


## Шапка: клиент и хост словами. Роль меняется на миг, без кадра между — игра её не заметит.
func _header() -> void:
	var role0: int = Net.role
	var session0: Dictionary = Net.session
	Net.role = Net.Role.CLIENT
	Net.session = {"host_ip": "192.168.1.62", "port": 24642, "session_name": "Поляна"}
	var lan: String = PlaytestLog.net_words()
	Net.session = {"host_ip": "147.185.221.217", "port": 29350, "session_name": "Поляна"}
	var far: String = PlaytestLog.net_words()
	Net.role = Net.Role.HOST
	var host: String = PlaytestLog.net_words()
	Net.role = role0
	Net.session = session0
	ok("шапка клиента: чей сервер и своя ли сеть, без адреса",
			lan == "сеть: клиент — сервер «Поляна», в своей сети" and far.ends_with("через интернет")
			and not far.contains("147.") and host == "сеть: хост «Поляна»", "%s / %s / %s" % [lan, far, host])
	ok("одиночная игра — про сеть ни слова", PlaytestLog.net_words() == "" and not _text().contains("сеть:"))
	ok("своя сеть: 10.*, 172.16–31.*, 192.168.*, петля", PlaytestLog.local_address("10.0.0.5")
			and PlaytestLog.local_address("172.20.1.1") and not PlaytestLog.local_address("172.40.1.1")
			and PlaytestLog.local_address("127.0.0.1") and not PlaytestLog.local_address("woody-departing.tun.ply.gg"))


## Настройка в профиле включена: игра с окном пишет, сервер без окна — нет.
func _windowless() -> void:
	var was: bool = Profile.read_playtest()
	Profile.write_playtest(true)
	var played: bool = PlaytestLog.wanted(false)
	var served: bool = PlaytestLog.wanted(true)
	Profile.write_playtest(was)
	ok("настройка включена: игра пишет запись, сервер без окна — нет", played and not served, "%s, %s" % [played, served])


## Пакет инвентаря клиента, как его шлёт хост: слоты героя и весь список виденного.
func _inv_packet(seen: Array) -> PackedByteArray:
	var slots: Array = []
	for s in player.inv.slots:
		slots.append([s.id, s.count])
	return NetCodec.encode_inv(slots, player.inv.selected, seen)


func _first_inv() -> void:
	var seen0: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items = {}
	var fired: Array = []
	var count_signal := func(id: int) -> void:
		fired.append(id)
	player.inv.item_first_seen.connect(count_signal)
	var np: NetPlayers = NetPlayers.new()
	np.main = scene
	var known: Array = [IDs.I.STONE, IDs.I.CLAY, IDs.I.COPPER_ORE, IDs.I.IRON_INGOT]
	np._on_inv(1, _inv_packet(known))
	await wait(0.3)
	ok("первый пакет после входа — молча: виденное помечено, сигналов нет",
			fired.is_empty() and known.all(func(id: int) -> bool: return player.inv.seen_items.has(id)), str(fired))
	np._on_inv(1, _inv_packet(known + [IDs.I.CRYSTAL]))
	await wait(0.3)
	ok("следующий пакет с новым предметом — находка: сигнал о нём одном", fired == [IDs.I.CRYSTAL], str(fired))
	var text: String = _text()
	ok("в записи «впервые в лапах» — только новый предмет",
			text.contains("впервые в лапах: %s" % DB.item_name(IDs.I.CRYSTAL))
			and not text.contains("впервые в лапах: %s" % DB.item_name(IDs.I.STONE))
			and not text.contains("впервые в лапах: %s" % DB.item_name(IDs.I.IRON_INGOT)))
	player.inv.item_first_seen.disconnect(count_signal)
	np.free()
	player.inv.seen_items = seen0


## Простой без нажатий — один, сколько бы раз часы ни прыгали (ввод сценария — шов, не Input).
func _clock_jumps() -> void:
	var idles0: int = _log.idles
	Engine.time_scale = 8.0
	await wait_until(func() -> bool: return _log.idles > idles0, 30.0)
	ok("простой ≥ 20 с записан", _log.idles == idles0 + 1, str(_log.idles - idles0))
	# Часы клиента: пакет хоста ставит их чуть назад, иногда — далеко вперёд.
	for k in 12:
		Game.game_time -= 0.15
		await wait(0.25)
	Game.game_time += 40.0
	await wait(0.25)
	var t0: float = _log._now()
	await wait_until(func() -> bool: return _log._now() - t0 > 25.0, 30.0)
	Engine.time_scale = 1.0
	ok("прыжки часов без нажатий — простой один, а не новый за каждым прыжком", _log.idles == idles0 + 1,
			"простоев %d" % (_log.idles - idles0))
	ok("в записи — ни одного «снова играет»: нажатий не было", not _text().contains("снова играет"))


## Окно в фоне: строка, простой не копится, возвращение — сколько было в фоне.
func _background() -> void:
	_log.went_away()
	_log.went_away()
	var idles0: int = _log.idles
	Engine.time_scale = 8.0
	var t0: float = _log._now()
	await wait_until(func() -> bool: return _log._now() - t0 > 31.0, 60.0)   # предел с запасом: часы игры и физики расходятся
	ok("окно в фоне: простой не копится", _log.idles == idles0, str(_log.idles - idles0))
	_log.came_back()
	await wait_until(func() -> bool: return _log.idles > idles0, 30.0)
	Engine.time_scale = 1.0
	var text: String = _text()
	ok("в записи: ушло в фон один раз и вернулось — сколько было в фоне",
			text.count("окно игры в фоне") == 1 and text.contains("окно игры снова перед глазами — было в фоне 0:3"),
			text.substr(maxi(0, text.length() - 400)))
	ok("после возвращения простой считается заново", _log.idles == idles0 + 1, str(_log.idles - idles0))
