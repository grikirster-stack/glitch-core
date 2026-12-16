extends ScenarioBase
## Порт котолётов и созвездие миров, этап К2 (docs/adr/0009-living-universe.md § 8).
##  * файл мира: keeper.port разобран — колонка и билет; кривой порт — ошибки и замечания
##    словами; билет пустым списком — рейсы даром, без ключа — четверть обычного груза;
##  * порт в мире: площадка из плит мастерской, котолёт на ней стоит с первой секунды, рядом
##    доска склада и сундук — их не забрать; хранитель держит площадку: вынутую плиту
##    возвращает без запаса, блок над носом убирает, а подкопанный котолёт не съезжает;
##  * без созвездия порт — просто готовый котолёт: бак пуст, цель — биомы, как всегда;
##  * созвездие — общая папка с карточками миров: появился сосед — цель «мир соседа» по его
##    названию, груз — билет порта, считает доска порта; сосед уснул, обновляется или полон —
##    рейса нет, и кнопка говорит почему;
##  * билет в сундук порта → «отдать билет» → бак полон без ядра → кабина, кнопка, отсчёт,
##    полёт; котолёт порта остался на площадке, билет потрачен, герой и его рюкзак на месте;
##  * сохранение помнит порт; сохранение, записанное до порта, получает его при загрузке;
##  * мир без порта: рейс созвездия стоит четверть груза по биому соседа; прилёт — котолёт
##    садится у лагеря с полным баком и оплаченным «обратно»; обратный рейс нового «обратно»
##    не даёт, а котолёт улетает с экипажем;
##  * адреса мира назначения: из частной сети сначала «тот же узел, порт соседа», из
##    интернета — внешние адреса; кривые адреса отброшены;
##  * папка созвездия: карточка мира, рейс «в этот мир» забирается, чужой остаётся, старый
##    стирается; кадр TRAVEL с адресами проходит кодек, мусор — нет.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "port_test"
const NEAR: String = "kosmo"
const WAIT: float = 45.0

var _seed0: int = 0
var v: Voyage = null


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	v = Game.voyage
	var plain_hash: int = hash(World.tiles)
	var src: String = FileAccess.get_file_as_string(FILE)
	_file(src)
	_addresses()
	ok("обычный мир — без порта", World.port_cell.x < 0 and World.port_board.x < 0 and v.rocket_cell.x < 0)
	ok("файл мира применён", WorldPack.apply_text(src) == "" and not WorldPack.port().is_empty())
	_make()
	await wait(0.6)
	if World.port_cell.x < 0 or World.keeper_post() == null:
		ok("порт и хранитель стоят", false, "порт %s" % str(World.port_cell))
		_restore(plain_hash)
		finish()
		return
	_placed()
	_far_spot()
	_no_links()
	Links.forced = true
	Links.configure("user://links_scn_%d/" % OS.get_process_id(), "glade")
	Links.wipe()
	_folder()
	await _neighbors()
	await _keeper_holds()
	await _ticket_flight()
	_other_tickets()
	await _saving()
	_restore(plain_hash)
	await _no_port_world()
	Links.wipe()
	Links.configure("", "")
	Links.forced = false
	v.reset()
	clear_input()
	finish()


func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _restore(plain_hash: int) -> void:
	if player.house != null:
		player._leave_house()
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир без порта", not WorldPack.active() and hash(World.tiles) == plain_hash
			and World.port_cell.x < 0 and World.port_board.x < 0)


## Карточка соседнего мира в папке созвездия: как её написала бы его служба age секунд назад.
## «Свежая» карточка сценария помечена вперёд: живой сосед переписывает свою раз в три
## секунды, а тут писать её некому — проверки не должны зависеть от того, сколько секунд
## настоящего времени занял прогон (в общей пачке ходка хранителя идёт дольше двенадцати).
func _neighbor(age: float = -600.0, extra: Dictionary = {}) -> void:
	var card: Dictionary = {"id": NEAR, "name": "Космосклон", "biome": Biomes.SNOW, "port": 24652,
			"addrs": ["kosmo.example.org:31337"], "t": Time.get_unix_time_from_system() - age,
			"players": 0, "max": 8, "proto": Net.PROTO}
	card.merge(extra, true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Links.dir + "worlds"))
	var f: FileAccess = FileAccess.open(Links.dir + "worlds/%s.json" % NEAR, FileAccess.WRITE)
	f.store_string(JSON.stringify(card))
	f.close()
	Links.neighbors(true)
	v._recount()


func _port_chest() -> Chest:
	return World.machines.get(World.port_board + Vector2i(1, 0)) as Chest


# ------------------------------------------------------------------ ФАЙЛ МИРА

func _file(src: String) -> void:
	var r: Dictionary = WorldPack.parse(src)
	var port: Dictionary = ((r["pack"] as Dictionary).get("keeper", {}) as Dictionary).get("port", {})
	ok("порт в файле мира разобран без ошибок и замечаний: колонка и билет из двух строк", bool(r["ok"])
			and (r["warnings"] as Array).is_empty() and int(port.get("x", 0)) == 68
			and port.get("ticket") == [[IDs.I.LOG, 6], [IDs.I.APPLE, 2]], "%s %s %s" % [str(r["errors"]), str(r["warnings"]), str(port)])
	var j: Dictionary = JSON.parse_string(src)
	var not_dict: Dictionary = j.duplicate(true)
	not_dict["keeper"]["port"] = 5
	var bad_item: Dictionary = j.duplicate(true)
	bad_item["keeper"]["port"]["ticket"] = [["МЁД", 2]]
	var bad_list: Dictionary = j.duplicate(true)
	bad_list["keeper"]["port"]["ticket"] = "LOG"
	var odd: Dictionary = j.duplicate(true)
	odd["keeper"]["port"]["fuel"] = 3
	odd["keeper"]["port"]["at"] = "тут"
	var e1: Array = WorldPack.parse(JSON.stringify(not_dict))["errors"]
	var e2: Array = WorldPack.parse(JSON.stringify(bad_item))["errors"]
	var e3: Array = WorldPack.parse(JSON.stringify(bad_list))["errors"]
	var w4: Dictionary = WorldPack.parse(JSON.stringify(odd))
	ok("кривой порт — словами: не объект, нет такого предмета, билет не списком; лишний ключ и кривая клетка — замечания",
			e1.size() == 1 and String(e1[0]).contains("keeper.port") and e2.size() == 1 and String(e2[0]).contains("МЁД")
			and e3.size() == 1 and String(e3[0]).contains("ticket") and bool(w4["ok"]) and (w4["warnings"] as Array).size() == 2
			and String(w4["warnings"][0]).contains("at") and String(w4["warnings"][1]).contains("fuel"),
			"%s | %s | %s | %s" % [str(e1), str(e2), str(e3), str(w4["warnings"])])
	var free: Dictionary = j.duplicate(true)
	free["keeper"]["port"]["ticket"] = []
	var plain: Dictionary = j.duplicate(true)
	(plain["keeper"]["port"] as Dictionary).erase("ticket")
	plain["keeper"]["port"]["at"] = [400, 40]
	plain["keeper"]["port"]["board"] = [396, 40]
	var bare: Dictionary = j.duplicate(true)
	(bare["keeper"] as Dictionary).erase("port")
	var p_free: Dictionary = WorldPack.parse(JSON.stringify(free))["pack"]["keeper"]["port"]
	var p_plain: Dictionary = WorldPack.parse(JSON.stringify(plain))["pack"]["keeper"]["port"]
	ok("билет пустым списком — рейсы даром; без ключа — билета в файле нет; точные клетки котолёта и доски; без раздела — порта нет",
			p_free.get("ticket") == [] and p_plain.get("ticket") == null and p_plain.get("at") == [400, 40]
			and p_plain.get("board") == [396, 40]
			and (WorldPack.parse(JSON.stringify(bare))["pack"]["keeper"]["port"] as Dictionary).is_empty(),
			"%s | %s" % [str(p_free), str(p_plain)])


# ------------------------------------------------------------------ АДРЕСА И КОДЕК

func _addresses() -> void:
	ok("адреса из флага: узел с портом, «тот же узел» одним портом; кривое отброшено, не больше четырёх",
			Links.parse_addrs("kosmo.example.org:31337| 24652 ,узел:порт,:7000,a:1,b:2,c:3") == PackedStringArray([
			"kosmo.example.org:31337", ":24652", ":7000", "a:1"])
			and Links.split_addr("x.y:70000").is_empty() and Links.split_addr("кот.рф:5").is_empty()
			and Links.split_addr("10.0.0.5:24652") == ["10.0.0.5", 24652], str(Links.parse_addrs("kosmo.example.org:31337| 24652 ,узел:порт,:7000,a:1,b:2,c:3")))
	var hosts: Array = ["kosmo.example.org:31337"]
	ok("из частной сети (Tailscale, дом, петля) — сначала тот же узел с портом соседа, потом внешний адрес",
			Links.order_addrs(hosts, 24652, "100.67.76.38") == [["100.67.76.38", 24652], ["kosmo.example.org", 31337]]
			and Links.order_addrs(hosts, 24652, "127.0.0.1")[0] == ["127.0.0.1", 24652]
			and Links.order_addrs(hosts, 24652, "192.168.1.20")[0] == ["192.168.1.20", 24652],
			str(Links.order_addrs(hosts, 24652, "100.67.76.38")))
	ok("из интернета — сначала внешний адрес соседа; адрес на том же узле — первым; повторы убраны",
			Links.order_addrs(hosts, 24652, "home.playit.gg") == [["kosmo.example.org", 31337], ["home.playit.gg", 24652]]
			and Links.order_addrs(["a.example.org:1", "home.playit.gg:2222"], 24652, "home.playit.gg")[0] == ["home.playit.gg", 2222]
			and Links.order_addrs([":24652"], 24652, "10.0.0.5") == [["10.0.0.5", 24652]]
			and Links.order_addrs([], 0, "10.0.0.5").is_empty(), str(Links.order_addrs(hosts, 24652, "home.playit.gg")))
	ok("имя мира в созвездии — буквы и цифры: пробелы и знаки заменены, длинное обрезано",
			Links.slug("Мурград 2 / дом") == "Мурград_2___дом" and Links.slug("kosmo-klon") == "kosmo-klon"
			and Links.slug("x".repeat(80)).length() == Links.ID_MAX and Links.slug("  ") == "")
	var wire: PackedByteArray = NetCodec.encode_travel(0, Biomes.SNOW, 24652, hosts, "Космосклон")
	var back: Dictionary = NetCodec.decode_travel(wire)
	var junk: PackedByteArray = var_to_bytes({"seed": 0, "biome": "snow", "world": "Мир", "hosts": [5]})
	var long_host: PackedByteArray = var_to_bytes({"seed": 0, "biome": "snow", "world": "Мир", "hosts": ["x".repeat(200)]})
	ok("кадр TRAVEL с адресами соседнего мира проходит кодек; адрес-число и слишком длинный адрес — кадр отброшен; прежний кадр биома цел",
			back.get("hosts") == hosts and String(back.get("world", "")) == "Космосклон" and int(back.get("port", 0)) == 24652
			and NetCodec.decode_travel(junk).is_empty() and NetCodec.decode_travel(long_host).is_empty()
			and not NetCodec.decode_travel(NetCodec.encode_travel(31337, Biomes.SNOW)).has("hosts"), str(back))


# ------------------------------------------------------------------ ПОРТ В МИРЕ

func _placed() -> void:
	var c: Vector2i = World.port_cell
	var board: StorageBoard = World.machines.get(World.port_board) as StorageBoard
	var box: Chest = _port_chest()
	var pad_ok: bool = true
	for dx in [-1, 0, 1]:
		pad_ok = pad_ok and World.get_tile(c.x + dx, c.y + 1) == World.PORT_FLOOR
		for dy in range(0, Rocket.H_TILES + Voyage.SKY_NEED):
			pad_ok = pad_ok and World.get_tile(c.x + dx, c.y - dy) == IDs.T.AIR
	ok("площадка порта: плиты мастерской под котолётом (как пол лагеря) и чистое небо над ним", pad_ok
			and World.PORT_FLOOR == IDs.T.STEEL and KeeperRules.item_for(World.PORT_FLOOR) == IDs.I.NONE, str(c))
	ok("котолёт на площадке стоит сразу: собран, небо над ним есть", v.rocket_cell == c and v.rocket != null
			and v.rocket_build >= 1.0 and v.sky_clear() and v.port_here(), "котолёт %s" % str(v.rocket_cell))
	ok("рядом доска склада и сундук порта; их не забрать", board != null and box != null and board.port == c
			and board.permanent and box.permanent and board.pickup_denied() != "" and absi(board.cell.x - c.x) <= 7
			and board.dismantle() == IDs.I.NONE, "доска %s" % str(World.port_board))
	var bp: Dictionary = World.keeper_post().blueprint()
	ok("хранитель держит площадку: пол, место корпуса и небо над носом — в его эталоне; доска и сундук — нет",
			int(bp.get(Vector2i(c.x, c.y + 1), -1)) == World.PORT_FLOOR and int(bp.get(Vector2i(c.x + 1, c.y - 3), -1)) == IDs.T.AIR
			and int(bp.get(Vector2i(c.x - 1, c.y - Rocket.H_TILES - Voyage.SKY_NEED + 1), -1)) == IDs.T.AIR
			and not bp.has(World.port_board) and not bp.has(World.port_board + Vector2i(1, 0)))
	var stats: Dictionary = PackReport.port_stats()
	ok("отчёт о мире (--pack-check) называет порт: где котолёт, есть ли доска, какой билет", bool(stats.get("placed", false))
			and bool(stats.get("board", false)) and stats.get("ticket") == [["LOG", 6], ["APPLE", 2]]
			and stats.get("rocket") == [c.x - World.W / 2, c.y], str(stats))


## Место у keeper.port.x занято шире сотни колонок (деревня встаёт по сиду, рядом лагерь и
## постройки) — порт ищет ровное сухое место дальше, а не остаётся без места (#1143).
func _far_spot() -> void:
	var want: int = World.port_cell.x
	World.pack_structures.append({"name": "занято", "ok": true, "rect": Rect2i(want - 120, 0, 240, 1), "why": ""})
	var spot: Vector2i = World._port_spot({"x": want - World.W / 2}, true)
	World.pack_structures.pop_back()
	ok("у keeper.port.x занято на 120 колонок в обе стороны — порт встаёт за занятым, а не пропадает",
			spot.x >= 0 and absi(spot.x - want) > 120, "клетка %s, хотел %d" % [str(spot), want])


func _no_links() -> void:
	ok("без созвездия порт — готовый котолёт: бак пуст, цель — «Снег», груз обычный", not v.links_mode() and not v.port_mode()
			and v.target_biome() == Biomes.SNOW and v.cargo_need == Biomes.cargo(Biomes.SNOW, false) and v.fuel < 1.0
			and Tr.shown(v.launch_block()).contains("Трюм пуст"), "%s · %s" % [v.target_biome(), Tr.shown(v.launch_block())])


# ------------------------------------------------------------------ ПАПКА СОЗВЕЗДИЯ

func _folder() -> void:
	Links.write_card()
	var mine: Dictionary = Links.parse_card(FileAccess.get_file_as_string(Links.dir + "worlds/glade.json"), "glade")
	ok("карточка мира в папке: название своего мира, биом, порт, отметка порта; чужое имя файла — не карточка",
			String(mine.get("name", "")) == "Поляна Попрыгуна" and String(mine.get("biome", "")) == Biomes.MEADOW
			and bool(mine.get("dock", false)) and int(mine.get("proto", 0)) == Net.PROTO and Links.why_not(mine) == ""
			and Links.parse_card(JSON.stringify(mine), "другой").is_empty() and Links.parse_card("{", "glade").is_empty(), str(mine))
	ok("своя карточка — не сосед: соседей пока нет, сервер жил бы одним краем", Links.neighbors(true).is_empty()
			and Links.brief().is_empty())
	Links.write_flight(777, "glade", true)
	Links.write_flight(778, "elsewhere", false)
	var old: FileAccess = FileAccess.open(Links.dir + "flights/779.json", FileAccess.WRITE)
	old.store_string(JSON.stringify({"dest": "glade", "from": NEAR, "ret": true,
			"t": Time.get_unix_time_from_system() - Links.FLIGHT_STALE - 5.0}))
	old.close()
	var took: Array = Links.take_flights()
	ok("рейс в этот мир забран, рейс в чужой мир лежит дальше, рейс, которого давно не ждут, стёрт",
			took.size() == 1 and int(took[0]["uid"]) == 777 and bool(took[0]["ret"]) and String(took[0]["from"]) == "glade"
			and not FileAccess.file_exists(Links.dir + "flights/777.json") and FileAccess.file_exists(Links.dir + "flights/778.json")
			and not FileAccess.file_exists(Links.dir + "flights/779.json") and Links.take_flights().is_empty(), str(took))
	ok("имя мира в папке свободно: своя карточка — не двойник", Links.name_taken().is_empty())
	var twin: Dictionary = mine.duplicate()
	twin["port"] = int(mine.get("port", 0)) + 10
	twin["name"] = "Двойник"
	var tf: FileAccess = FileAccess.open(Links.dir + "worlds/glade.json", FileAccess.WRITE)
	tf.store_string(JSON.stringify(twin))
	tf.close()
	ok("то же имя у живого мира на другом порту — двойник: сервер созвездие не включит",
			String(Links.name_taken().get("name", "")) == "Двойник")
	Links.forget()
	var slept: Dictionary = Links.parse_card(FileAccess.get_file_as_string(Links.dir + "worlds/glade.json"), "glade")
	ok("мир остановлен — карточка осталась, но «спит»: с доски соседей он не пропадает; сам он её больше не обновляет",
			not slept.is_empty() and Links.why_not(slept) == "спит" and String(slept.get("name", "")) == "Поляна Попрыгуна"
			and Links.name_taken().is_empty() and Links.stopped, str(slept))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Links.dir + "worlds/glade.json"))
	Links.stopped = false   # служба поднялась снова


# ------------------------------------------------------------------ СОСЕДИ

func _neighbors() -> void:
	_neighbor()
	ok("появился сосед — котолёт летит в его мир: цель, название и биом — из карточки", v.links_mode() and v.port_mode()
			and v.target_biome() == Voyage.LINK + NEAR and v.dest_name(v.target_biome()) == "Космосклон"
			and v.dest_biome(v.target_biome()) == Biomes.SNOW and v.links_text() == "«Космосклон»" and not v.planet_locked(),
			"%s %s" % [v.target_biome(), str(v.links)])
	ok("груз — билет порта, считает доска порта; в биомы Мурры отсюда рейсов нет", v.cargo_need == {IDs.I.LOG: 6, IDs.I.APPLE: 2}
			and v.board_cell == World.port_board and not v.can_fly_to(Biomes.SNOW)
			and Tr.shown(v.locked_reason(Biomes.SNOW)).contains("соседние миры") and v.cycle_target(1) == Voyage.LINK + NEAR,
			"%s · %s" % [str(v.cargo_need), Tr.shown(v.locked_reason(Biomes.SNOW))])
	var said: String = Tr.shown(v.pick_target(player, Voyage.LINK + NEAR))
	ok("выбор цели называет мир и билет", said.contains("Космосклон") and said.contains("Билет: бревно 0/6, яблоко 0/2"), said)
	await wait(0.4)
	ok("котолёт порта заправлен без ядра и «последней ночи»; без билета кнопка просит билет", is_equal_approx(v.fuel, 1.0)
			and not v.fueling and Tr.shown(v.launch_block()).contains("Нужен билет") and v.card(true).get("text", "") == "Неси билет в сундук порта",
			"%s · %s" % [Tr.shown(v.launch_block()), str(v.card(true).get("text", ""))])
	_neighbor(Links.ALIVE_STALE + 5.0)
	var asleep: String = Tr.shown(v.launch_block())
	_neighbor(-600.0, {"proto": Net.PROTO + 1})
	var updating: String = Tr.shown(v.launch_block())
	_neighbor(-600.0, {"players": 8})
	var full: String = Tr.shown(v.launch_block())
	ok("сосед уснул, обновляется или полон — рейса нет, и кнопка говорит почему", asleep.contains("спит")
			and updating.contains("обновляется") and full.contains("мест нет") and v.link_block(v.target_biome()) == "мест нет",
			"%s | %s | %s" % [asleep, updating, full])
	_neighbor()
	ok("сосед снова на связи — рейс есть", v.link_block(v.target_biome()) == "")
	var wire: Dictionary = NetCodec.decode_rocket(NetCodec.encode_rocket(v.state_dict()))
	var ln: Array = wire.get("ln", [])
	ok("в кадре ROCKET клиенту — соседи и отметка порта", ln.size() == 1 and (ln[0] as Array).slice(0, 4) == [NEAR, "Космосклон", Biomes.SNOW, ""]
			and Voyage.links_from_wire(ln)[0]["orders"] == [] and bool(wire.get("pt", false)) and not bool(wire.get("lk", true)),
			str(wire.get("ln")))
	# Меню «Наши миры» узнаёт соседей из ответа сервера на пробу: только миры с внешним адресом.
	var shown: Array = Links.public_list()
	_neighbor(-600.0, {"addrs": ["100.67.76.38:24652", ":24652"]})
	var hidden: Array = Links.public_list()
	_neighbor(-600.0, {"addrs": ["192.168.1.5:24652", "kosmo.example.org:31337"]})
	var mixed: Array = Links.public_list()
	_neighbor()
	ok("соседи для меню «Наши миры»: мир с внешним адресом — с ним; только частная сеть — не называется",
			shown == [{"id": NEAR, "name": "Космосклон", "biome": Biomes.SNOW, "addr": "kosmo.example.org:31337"}]
			and hidden.is_empty() and mixed.size() == 1 and mixed[0]["addr"] == "kosmo.example.org:31337", "%s | %s" % [str(shown), str(hidden)])


# ------------------------------------------------------------------ ХРАНИТЕЛЬ ДЕРЖИТ ПЛОЩАДКУ

func _keeper_holds() -> void:
	var post: KeeperPost = World.keeper_post()
	var c: Vector2i = World.port_cell
	var dug: Vector2i = Vector2i(c.x + 1, c.y + 1)
	var roof: Vector2i = Vector2i(c.x, c.y - Rocket.H_TILES - 2)
	var stone0: int = chest_count(post.chest(), IDs.I.STONE)
	World.set_tile(dug.x, dug.y, IDs.T.AIR)
	World.set_tile(dug.x - 1, dug.y, IDs.T.AIR)
	World.set_tile(dug.x - 2, dug.y, IDs.T.AIR)
	World.set_tile(roof.x, roof.y, IDs.T.LOG)
	await wait(1.2)
	ok("площадку подкопали целиком — котолёт порта не съезжает; блок над носом закрыл небо", v.rocket_cell == c
			and not v.sky_clear() and v.launch_block().contains("небо"), "%s · %s" % [str(v.rocket_cell), v.launch_block()])
	var went: bool = await wait_until(func() -> bool: return post.state == KeeperPost.St.GO, 8.0)
	ok("хранитель заметил и пошёл в порт", went, "состояние %d" % post.state)
	var fixed: bool = await wait_until(func() -> bool:
		return (World.get_tile_v(dug) == World.PORT_FLOOR and World.get_tile(dug.x - 1, dug.y) == World.PORT_FLOOR
				and World.get_tile(dug.x - 2, dug.y) == World.PORT_FLOOR and World.get_tile_v(roof) == IDs.T.AIR), WAIT * 2.0)
	ok("плиты площадки вернул без запаса из сундука, блок над носом убрал: небо снова чистое", fixed and v.sky_clear()
			and v.rocket_cell == c and chest_count(post.chest(), IDs.I.STONE) == stone0,
			"пол %d %d %d, над носом %d" % [World.get_tile(dug.x - 2, dug.y), World.get_tile(dug.x - 1, dug.y),
			World.get_tile_v(dug), World.get_tile_v(roof)])


# ------------------------------------------------------------------ БИЛЕТ И РЕЙС

func _ticket_flight() -> void:
	var box: Chest = _port_chest()
	box.receive_item(IDs.I.LOG, 6)
	box.receive_item(IDs.I.APPLE, 1)
	v._recount()
	ok("билет собран не весь — загрузить нельзя", not v.cargo_ready and Tr.shown(v.build_rocket(player)).contains("не хватает"))
	box.receive_item(IDs.I.APPLE, 3)
	v._recount()
	ok("билет в сундуке порта — «отдать билет»", v.cargo_ready and v.build_rocket(player) == "" and v.is_loaded()
			and v.loaded_for == Voyage.LINK + NEAR and chest_count(box, IDs.I.LOG) == 0 and chest_count(box, IDs.I.APPLE) == 2,
			"в сундуке брёвен %d, яблок %d" % [chest_count(box, IDs.I.LOG), chest_count(box, IDs.I.APPLE)])
	ok("на доске после «отдать билет» строки билета — «✓ в трюме», а не «0 / 6»: сундук уже пуст",
			StoragePanel.count_text(0, 6, true) == "✓ в трюме" and StoragePanel.count_text(3, 6, false) == "3 / 6"
			and StoragePanel.count_text(6, 6, false) == "✓ 6 / 6")
	ok("летят те, кто сел: пустая кабина не стартует", v.launch_block().contains("Садитесь"), v.launch_block())
	var bag_logs: int = player.inv.count_of(IDs.I.LOG)
	player._enter_house(v.rocket)
	await wait(0.3)
	ok("герой в кабине — кнопка стартует: отсчёт", player.house is Rocket and v.aboard_n == 1 and v.launch_block() == ""
			and v.request_launch(player) == "" and v.countdown > 0.0, v.launch_block())
	v.countdown = 0.3
	var flew: bool = await wait_until(func() -> bool: return v.flight >= 0.0, 4.0)
	ok("полёт: экран называет мир соседа", flew and v.flight_line(1.0) == "Летим в мир «Космосклон»…" and v.sees_flight(),
			v.flight_line(1.0))
	var landed: bool = await wait_until(func() -> bool: return v.flight < 0.0, Voyage.FLIGHT_TIME + 4.0)
	ok("рейс ушёл: котолёт порта снова на площадке, бак полон, трюм пуст — следующим нужен свой билет", landed
			and v.rocket_cell == World.port_cell and v.rocket != null and is_equal_approx(v.fuel, 1.0) and v.loaded_for == ""
			and not v.is_loaded() and v.aboard_n == 0, "котолёт %s, трюм «%s»" % [str(v.rocket_cell), v.loaded_for])
	ok("герой этого мира и его рюкзак остались тут (в соседнем мире у игрока свой герой)",
			player.inv.count_of(IDs.I.LOG) == bag_logs and DirAccess.get_files_at(Links.dir + "flights").size() == 1,
			str(DirAccess.get_files_at(Links.dir + "flights")))
	player._leave_house()
	await wait(0.2)


## Билет «даром» и билет «не задан» — на том же мире: правим применённый файл и возвращаем.
func _other_tickets() -> void:
	var port: Dictionary = WorldPack.data["keeper"]["port"]
	var own = port["ticket"]
	port["ticket"] = []
	v._recount()
	var free_ok: bool = v.ticket_free() and v.cargo_need.is_empty() and v.is_loaded() and v.launch_block().contains("Садитесь")
	port["ticket"] = null
	v._recount()
	var def_ok: bool = (not v.ticket_free() and v.cargo_need == Biomes.cargo(Biomes.SNOW, true, Biomes.MEADOW)
			and not v.cargo_need.is_empty() and not v.is_loaded())
	port["ticket"] = own
	v._recount()
	ok("билет пустым списком — рейс даром: грузить нечего, садись и лети; билет не задан — четверть груза для биома соседа",
			free_ok and def_ok and v.cargo_need == {IDs.I.LOG: 6, IDs.I.APPLE: 2}, "%s %s" % [str(free_ok), str(def_ok)])


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	var c: Vector2i = World.port_cell
	var desk: Vector2i = World.port_board
	ok("сохранение записано", Save.save_game(SLOT))
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.6)
	var board: StorageBoard = World.machines.get(World.port_board) as StorageBoard
	ok("после загрузки порт на месте: доска помнит свой котолёт, котолёт стоит", World.port_cell == c and World.port_board == desk
			and board != null and board.port == c and board.permanent and v.rocket_cell == c and v.rocket != null)
	# Сохранение мира, в котором порта ещё не было: его дописали в файл мира позже.
	remove_machine(desk)
	remove_machine(desk + Vector2i(1, 0))
	World.port_cell = Vector2i(-1, -1)
	World.port_board = Vector2i(-1, -1)
	v.rocket_cell = Vector2i(-1, -1)
	v._sync_rocket_node()
	ok("старое сохранение записано без порта", Save.save_game(SLOT))
	ok("загрузка поставила порт: он есть в файле мира", Save.load_game(SLOT) and World.port_cell == c
			and World.machines.get(World.port_board) is StorageBoard and _port_chest() != null, "порт %s" % str(World.port_cell))
	await wait(0.6)
	ok("и котолёт встал на площадку", v.rocket_cell == c and v.rocket != null and v.port_mode())
	Save.remove(SLOT)


# ------------------------------------------------------------------ МИР БЕЗ ПОРТА

func _no_port_world() -> void:
	await wait(0.4)
	_neighbor()
	ok("мир без порта в созвездии: цель — мир соседа, груз — четверть обычного для его биома, бак как всегда пуст",
			v.links_mode() and not v.port_mode() and v.rocket_cell.x < 0 and v.target_biome() == Voyage.LINK + NEAR
			and v.cargo_need == Biomes.cargo(Biomes.SNOW, true, Biomes.MEADOW) and not v.planet_locked(), str(v.cargo_need))
	v.land_for_links(NEAR, true)
	await wait(0.4)
	var near: Vector2i = World.beacon_cell
	ok("прилёт рейса: котолёт сел рядом с лагерем, не на его площадке, — бак полон, в трюме оплаченное «обратно»",
			v.rocket_cell.x >= 0 and absi(v.rocket_cell.x - near.x) <= Voyage.LINK_PAD_SEARCH
			and absi(v.rocket_cell.x - World.beacon_cell.x) >= Voyage.LINK_PAD_CAMP
			and v.rocket != null and is_equal_approx(v.fuel, 1.0)
			and v.loaded_for == Voyage.LINK + NEAR and v.free_leg and v.is_loaded() and v.sky_clear(),
			"котолёт %s, трюм «%s»" % [str(v.rocket_cell), v.loaded_for])
	var cell0: Vector2i = v.rocket_cell
	v.land_for_links(NEAR, true)
	ok("второй рейс сюда же: котолёт уже стоит — новый не садится", v.rocket_cell == cell0)
	player._enter_house(v.rocket)
	await wait(0.3)
	ok("обратный рейс — без нового билета", v.launch_block() == "" and v.request_launch(player) == "", v.launch_block())
	v.countdown = 0.3
	var gone: bool = await wait_until(func() -> bool: return v.flight >= Voyage.SWAP_AT + 0.2, Voyage.SWAP_AT + 6.0)
	ok("котолёт без порта улетает с экипажем; «обратно» потрачено", gone and v.rocket_cell.x < 0 and not v.free_leg
			and v.loaded_for == "", "котолёт %s" % str(v.rocket_cell))
	await wait_until(func() -> bool: return v.flight < 0.0, Voyage.FLIGHT_TIME + 2.0)
	if player.house != null:
		player._leave_house()
	v.land_for_links(NEAR, false)
	await wait(0.3)
	ok("рейс без «обратно» (сам был обратным): котолёт сел с полным баком, но билет нужен", v.rocket_cell.x >= 0
			and is_equal_approx(v.fuel, 1.0) and v.loaded_for == "" and not v.free_leg and not v.is_loaded()
			and v.target == Voyage.LINK + NEAR and Tr.shown(v.launch_block()).contains("Нужен билет"), Tr.shown(v.launch_block()))
