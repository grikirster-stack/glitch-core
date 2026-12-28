extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_universe: вселенная на своём сервере (docs/rocket.md, этап 4). Хост — выделенный
## сервер Мурграда в режиме вселенной. Клиент садится в котолёт, хост жмёт кнопку: в
## полёте сервер пишет героя в общую папку, поднимает процесс «Снега» (отдельный Godot,
## порт +10) и шлёт клиенту TRAVEL с портом. Клиент переподключается, строит мир «Снега»
## и берёт снимок; рюкзак — тот же (герой из папки вселенной), котолёт — у лагеря. В пути
## экран полёта называет «Снег», а не мир отлёта.
##
## Герой во вселенной один (#779):
##  * дом хранит об улетевшем запись без рюкзака и места, с пометкой, куда он улетел; в файле
##    мира дома рюкзака тоже нет; где герой, знает вся вселенная (heroes/<uid>.at);
##  * процесс «Снега» засыпает — сохраняется и выходит: герой с рюкзаком лежит в его файле мира;
##  * клиент входит в дом напрямую: дом не даёт ему ни рюкзака, ни стартового набора, будит
##    «Снег» и отправляет клиента следом; экран полёта говорит почему. Клиент оказывается в
##    «Снеге» с тем же рюкзаком — одним, а не двумя, — у дверцы котолёта, где вышел;
##  * что вошедший успел подобрать в доме, пока ждал отправки, остаётся в доме на земле, а
##    запись о нём в доме — прежняя, без рюкзака.
##
## История у вселенной тоже одна (ADR-039, правило 8; Universe._share_story): глава, прочитанная дома, и
## роща за озером видны клиенту в «Снегу», а кусочек письма, найденный там, ложится в журнал дома. Кого дома
## уже слышали на сигнал, к тем карточка и в «Снегу» не зовёт.

const MARK: int = IDs.I.LAMP
## Что вошедший напрямую «подобрал» в доме, пока ждал отправки следом.
const FOUND: int = IDs.I.CLAY
const SLOT: String = "mp_test_universe"
## Процесс «Снега» без игроков засыпает через столько секунд — меньше флаг --universe-sleep=
## не берёт. Пока в «Снег» никто не вошёл, он ждёт дольше (Universe.ARRIVAL_WAIT): клиент,
## ради которого его подняли, подключается не сразу.
const SLEEP_SEC: float = 5.0
## Вход клиента: процесс игры на занятой машине поднимается до сорока секунд.
const JOIN_WAIT: float = 100.0
## Путь клиента до сервера «Снега»: тот в эту минуту только поднимается. Клиент пробует войти
## двадцать раз (Voyage.HOP_TRIES), попытка — до шести с половиной секунд.
const HOP_WAIT: float = 120.0
const VISIT_FLAG: String = "--mpu-visit="
const BAG_FLAG: String = "--mpu-bag="
## Общая часть имён файлов мира «Снега» у прогонов этого сценария (Save.net_auto_slot).
const FILE_MARK: String = "mp_Тест_mpu"
const STALE_SEC: int = 3600
## Что дома уже прочитали и назвали до перелёта.
const CHAPTER: int = 3
const SONG: Dictionary = {"fallen": true, "awake": true, "color": 4, "beats": 2, "worked": 6, "words": [
		{"shape": 1, "color": 1, "notes": [1, 4]}]}
const HEARD: int = 5

## Хост: [меток, вещей всего] в рюкзаке клиента перед рейсом. Второму запуску клиента идёт
## флагом: файлы обмена он ищет по порту своей сессии, а она у него уже на сервере «Снега».
var _bag: Array = [0, 0]
## Хост: каким дом увидел вошедшего напрямую — {items, transit}.
var _guest: Dictionary = {}
## Клиент: что говорил экран полёта, пока клиент переподключался к серверу «Снега».
var _hop_line: String = ""


func client_args(i: int) -> PackedStringArray:
	var a: PackedStringArray = super(i)
	a.append("%s%d" % [VISIT_FLAG, int(_launches.get(i, 1)) - 1])
	a.append("%s%d,%d" % [BAG_FLAG, int(_bag[0]), int(_bag[1])])
	return a


## Клиент: который это его вход (0 — первый).
static func visit() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(VISIT_FLAG):
			return int(a.substr(VISIT_FLAG.length()))
	return 0


## Клиент второго входа: [меток, вещей всего] в рюкзаке перед рейсом.
static func bag_flag() -> Array:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(BAG_FLAG):
			var parts: PackedStringArray = a.substr(BAG_FLAG.length()).split(",")
			if parts.size() == 2:
				return [int(parts[0]), int(parts[1])]
	return [0, 0]


## Сколько вещей в рюкзаке (все стопки).
static func _total(inv: Inventory) -> int:
	var n: int = 0
	for s in inv.slots:
		if s != null and not s.is_empty():
			n += s.count
	return n


## Сколько предмета id в записи Player.save_state() (−1 — записи нет).
static func _count_in(state, id: int) -> int:
	if not (state is Dictionary):
		return -1
	var n: int = 0
	for e in (state as Dictionary).get("inv", []):
		if e is Array and int(e[0]) == id:
			n += int(e[1])
	return n


## Сколько предмета id лежит на земле.
static func _on_ground(id: int) -> int:
	var n: int = 0
	for e in Save._item_nodes():
		if (e as ItemEntity).item_id == id:
			n += (e as ItemEntity).count
	return n


## Последний запуск клиента i закончился (MpRunner.child_done смотрит на первый).
func _last_done(i: int) -> bool:
	var done: bool = false
	for c in mp().children:
		if int(c["i"]) == i:
			done = bool(c["done"])
	return done


## Убрать файлы мира «Снега» этого прогона — и те, что остались от прогонов, которых уже нет.
## Процесс «Снега» — настоящий сервер: свои файлы он пишет как игра, без метки теста, и
## TestEnv их не убирает.
static func _sweep_files(slot: String) -> void:
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return
	var now: int = int(Time.get_unix_time_from_system())
	for f in dir.get_files():
		if not f.contains(FILE_MARK):
			continue
		if f.contains(slot) or now - int(FileAccess.get_modified_time("user://" + f)) > STALE_SEC:
			dir.remove(f)


## Те же имена, что дома (SONG), и остальные до семи, а в новом мире — семечко.
static func _grown() -> Dictionary:
	var song: StarEchoSong = StarEchoSong.new()
	song.load_state(SONG.merged({"worked": StarEchoSong.ALL_WORK}, true), false)
	for mask in range(1, 8):
		if song.shape_for(mask) < 0:
			song.learn(song.next_shape(), mask, StarEchoSong.compose(mask, song.color, 2))
	song.plant(song.color)
	return song.save_state()


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, JOIN_WAIT))
	ok("прокси клиента с вводом", await wait_proxies(clients, 20.0))
	if hero_of(0) == null:
		# Клиент не поднялся за отведённое время: без его героя проверять нечего.
		finish()
		return
	var port: int = int(Net.session.get("port", 0))
	Universe.uname = "mpu%d" % port
	Universe.base_port = port
	Universe.bind_ip = "127.0.0.1"
	Universe.sleep_after = SLEEP_SEC
	Universe.wipe()
	# Имя игры — своё у прогона: по нему процесс «Снега» зовёт файл своего мира, и общий на все
	# прогоны файл достался бы следующему прогону вместе с героем.
	var title_was: String = String(Net.session.get("session_name", ""))
	Net.session["session_name"] = "Тест mpu%d" % port
	var snow_slot: String = Save.net_auto_slot("%s · %s" % [String(Net.session["session_name"]),
			Biomes.name_of(Biomes.SNOW)])
	var snow_file: String = "user://save_%s.sav" % snow_slot
	_sweep_files(snow_slot)
	ok("вселенная включена (выделенный сервер)", Universe.active() and Net.dedicated)
	var v: Voyage = Game.voyage
	var uid: int = client_uid(0)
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
	_bag = [p0.inv.count_of(MARK), _total(p0.inv)]
	share_put("bag", _bag)
	Tech.read_chapter(CHAPTER)
	Game.star_song.load_state(SONG, false)
	Game.signal_heard = HEARD
	ok("история дома — глава, роща и кого слышали — в общей папке", await wait_until(func() -> bool:
		var told: Dictionary = Universe.story()
		return (told.get("pages", []) as Array).has(CHAPTER) and told.get("song", {}) == Game.star_song.save_state() \
				and int(told.get("heard", 0)) == HEARD, 5.0),
			str(Universe.story()))
	await barrier("rocket")
	ok("клиент сел — на борту 1", await wait_until(func() -> bool: return v.aboard_n == 1, 8.0), "%d" % v.aboard_n)
	ok("на сервере улетают те, кто сел: кнопка стартует", v.request_launch(null) == "" and v.countdown > 0.0)
	v.countdown = 0.5
	ok("процесс «Снега» поднят", await wait_until(func() -> bool: return Universe.is_alive(Biomes.SNOW), 15.0))
	ok("маршрут в «Снег» открыт во вселенной", Universe.routes().has(Biomes.SNOW))
	ok("клиент ушёл с сервера Мурграда", await wait_until(func() -> bool: return Net.peers.size() <= 1, 15.0))
	ok("дома сказали, что Аня летит в «Снег», а не «выходит из игры»", notes_with("Аня летит в «Снег».") == 1
			and notes_with("выходит из игры") == 0, str(notes))
	ok("котолёт улетел из Мурграда", v.rocket_cell.x < 0)
	ok("клиент закончил в «Снеге»", await wait_exit([0], HOP_WAIT + 30.0))

	# --- История: в «Снегу» нашли кусочек письма — он и в журнале дома.
	var tale: Dictionary = Universe.story()
	tale["pages"] = (tale.get("pages", []) as Array) + [SevenLetters.page(0, 0)]
	Universe.keep_story(tale)
	ok("кусочек письма, найденный в «Снегу», — и в журнале дома", await wait_until(func() -> bool:
		return Tech.letter_parts(0) == 1, 5.0), str(Tech.read_chapters))
	# Семечко нового мира (ADR-039, глава 5) посадили в другом краю — оно и дома; а файл без него дома его не отнимет.
	var song: Dictionary = _grown()
	tale = Universe.story()
	tale["song"] = song
	Universe.keep_story(tale)
	ok("цветок, посаженный в другом краю, — и дома", await wait_until(func() -> bool:
		return Game.star_song.gift == int(song["gift"]), 5.0), str(Game.star_song.save_state()))
	tale = Universe.story()
	(tale["song"] as Dictionary).erase("gift")
	Universe.keep_story(tale)
	ok("в файле цветка нет, а дома есть — он и в файле", await wait_until(func() -> bool:
		return Universe.story().get("song", {}).get("gift", 0) == song["gift"], 5.0) and Game.star_song.gift == int(song["gift"]),
			str(Universe.story().get("song")))
	var kept_at: int = _story_writes()
	await wait(2.5)
	ok("рассказали всё — файл истории больше не переписывают", _story_writes() == kept_at, "%d и %d" % [kept_at, _story_writes()])

	# --- Герой во вселенной один (#779): дом копию улетевшего не хранит.
	var kept: Dictionary = Net.parked.get(uid, {})
	ok("дом: об улетевшем — запись без рюкзака и места, с пометкой «улетел в Снег»", not kept.is_empty()
			and not kept.has("state") and String(kept.get("flown", "")) == Biomes.SNOW
			and String(kept.get("nick", "")) == "Аня", str(kept.keys()))
	ok("вселенная знает, где герой", Universe.place_of(uid) == Biomes.SNOW and Universe.elsewhere(uid) == Biomes.SNOW,
			Universe.place_of(uid))
	Save.remove(SLOT)
	ok("хост записал мир дома", Save.save_game(SLOT), Save.last_error)
	var in_file = (Save.decode(FileAccess.get_file_as_bytes(Save.path_for(SLOT))).get("players", {}) as Dictionary).get(uid)
	ok("файл мира дома: об улетевшем — та же запись без рюкзака", in_file is Dictionary
			and not (in_file as Dictionary).has("state") and String((in_file as Dictionary).get("flown", "")) == Biomes.SNOW)
	Save.remove(SLOT)

	# --- Процесс «Снега» засыпает: никого нет — сохранился и вышел. Герой — в его файле мира.
	var pid: int = int(Universe.spawned.get(Biomes.SNOW, -1))
	ok("процесс «Снега» уснул: метки «жив» нет, процесс вышел", await wait_until(func() -> bool:
		return not Universe.is_alive(Biomes.SNOW) and not OS.is_process_running(pid), SLEEP_SEC + 40.0))
	var asleep = (Save.decode(FileAccess.get_file_as_bytes(snow_file)).get("players", {}) as Dictionary).get(uid) \
			if FileAccess.file_exists(snow_file) else null
	ok("«Снег» спит: герой с рюкзаком — в файле его мира", asleep is Dictionary
			and _count_in((asleep as Dictionary).get("state"), MARK) == int(_bag[0]),
			"меток %d из %d" % [_count_in((asleep as Dictionary).get("state"), MARK) if asleep is Dictionary else -1, int(_bag[0])])

	# --- Клиент входит в дом напрямую: рюкзака ему дом не даёт, будит «Снег» и шлёт следом.
	notes.clear()
	Game.player_joined.connect(_on_guest)
	relaunch(0)
	var came: bool = await wait_until(func() -> bool: return not _guest.is_empty(), JOIN_WAIT)
	Game.player_joined.disconnect(_on_guest)
	ok("клиент вошёл в дом напрямую", came)
	ok("дом: вошедшему — ни рюкзака, ни стартового набора; он ждёт отправки следом", int(_guest.get("items", -1)) == 0
			and bool(_guest.get("transit", false)), str(_guest))
	ok("дом будит «Снег»: процесс поднят заново", await wait_until(func() -> bool:
		var again: int = int(Universe.spawned.get(Biomes.SNOW, -1))
		return again > 0 and again != pid and Universe.is_alive(Biomes.SNOW), 20.0))
	ok("клиент ушёл из дома следом за героем", await wait_until(func() -> bool: return Net.peers.size() <= 1, 30.0))
	ok("о том, кто здесь и не играл, дома не говорят ни «входит», ни «выходит»", notes_with("из игры") == 0
			and notes_with("в игру") == 0, str(notes))
	ok("дом: что гость подобрал, пока ждал, осталось на земле", await wait_until(func() -> bool:
		return _on_ground(FOUND) == 2, 3.0), "на земле %d" % _on_ground(FOUND))
	kept = Net.parked.get(uid, {})
	ok("дом: запись об улетевшем прежняя — без рюкзака, одна на игрока", Net.parked.size() == 1 and not kept.has("state")
			and String(kept.get("flown", "")) == Biomes.SNOW, "%d: %s" % [Net.parked.size(), str(kept.keys())])
	ok("клиент закончил в «Снеге»", await wait_until(func() -> bool: return _last_done(0), HOP_WAIT + 30.0))

	# «Снег» без гостя уснёт сам через SLEEP_SEC; ждать незачем — гасим его сразу.
	var woke: int = int(Universe.spawned.get(Biomes.SNOW, -1))
	if woke > 0 and OS.is_process_running(woke):
		OS.kill(woke)
		await wait_until(func() -> bool: return not OS.is_process_running(woke), 5.0)
	for e in Save._item_nodes():
		if (e as ItemEntity).item_id == FOUND:
			e.queue_free()
	share_clear(["bag"])
	Universe.wipe()
	Universe.uname = ""
	Universe.sleep_after = Universe.SLEEP_AFTER
	Universe.spawned.clear()
	Net.session["session_name"] = title_was
	_sweep_files(snow_slot)
	# Хост живёт дальше для следующих сценариев: котолёт и маршруты — с нуля.
	v.reset()
	Tech.reset()
	Game.star_song.load_state({}, false)
	Game.signal_heard = 0
	finish()


## Когда историю вселенной записали в последний раз.
static func _story_writes() -> int:
	return FileAccess.get_modified_time(Universe.dir() + "story.bin")


## Хост: клиент вошёл в дом напрямую, пока его герой в «Снеге». NetCoop свой обработчик входа
## подключил раньше — к этой минуте он уже решил, что это гость. Гость «подбирает» вещь.
func _on_guest(p) -> void:
	if not (p is Player) or int(p.net_uid) != client_uid(0):
		return
	_guest = {"items": _total(p.inv), "transit": coop()._transit.has(p)}
	p.inv.add(FOUND, 2)


# ------------------------------------------------------------------ КЛИЕНТ

func _on_snow_server(home_port: int) -> bool:
	return Net.is_client() and int(Net.session.get("port", 0)) == home_port + Universe.PORT_STEP \
			and World.biome == Biomes.SNOW


## Ждать, пока клиент окажется на сервере «Снега»; по пути запомнить строку экрана полёта.
## Процесс «Снега» в эту минуту только поднимается: на занятой машине — десятки секунд.
func _wait_hop(home_port: int, timeout: float) -> bool:
	var v: Voyage = Game.voyage
	var t0: int = Time.get_ticks_msec()
	var there: bool = await wait_until(func() -> bool:
		if not v._hop.is_empty():
			_hop_line = v.flight_line(Voyage.SWAP_AT)
		return _on_snow_server(home_port), timeout)
	print("  ЗАМЕР путь до сервера «Снега»: %.1f с" % (float(Time.get_ticks_msec() - t0) / 1000.0))
	return there


func run_client(i: int) -> void:
	if visit() > 0:
		await _come_back(i)
		return
	var v: Voyage = Game.voyage
	player.invuln = 1.0e9
	await barrier("rocket")
	var bag = share_get("bag")
	ok("c%d: метка в рюкзаке до полёта" % i, await wait_until(func() -> bool:
		return bag is Array and player.inv.count_of(MARK) == int(bag[0]), 5.0), str(bag))
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	ok("c%d: в кабине" % i, await wait_until(func() -> bool: return player.house is Rocket, 4.0))
	var home_port: int = int(Net.session.get("port", 0))
	ok("c%d: полёт" % i, await wait_until(func() -> bool: return v.flight >= 0.0, 15.0))
	var hopped: bool = await _wait_hop(home_port, HOP_WAIT)
	ok("c%d: переподключился к серверу «Снега» (порт +10)" % i, hopped,
			"%s %s" % [str(Net.session.get("port", 0)), World.biome])
	ok("c%d: в пути экран полёта называет «Снег», а не мир отлёта" % i, _hop_line == "Летим в «Снег»…", _hop_line)
	ok("c%d: снимок мира «Снега»" % i, await wait_until(func() -> bool: return not v._await_snapshot, 30.0))
	ok("c%d: рюкзак тот же (герой из папки вселенной)" % i, await wait_until(func() -> bool:
		return bag is Array and player.inv.count_of(MARK) == int(bag[0]) and _total(player.inv) == int(bag[1]), 10.0),
			"меток %d, вещей %d" % [player.inv.count_of(MARK), _total(player.inv)])
	ok("c%d: глава, прочитанная дома, и роща с озером — и в «Снегу»" % i, await wait_until(func() -> bool:
		return Tech.read_chapters.has(CHAPTER) and Game.star_song.color == 4 and Game.star_song.words.size() == 1, 10.0),
			"%s, %s" % [str(Tech.read_chapters), str(Game.star_song.save_state())])
	ok("c%d: кого слышали дома, здесь тоже знают" % i, Game.signal_heard == HEARD, str(Game.signal_heard))
	ok("c%d: котолёт сел у лагеря «Снега»" % i, await wait_until(func() -> bool:
		return v.rocket_cell.x >= 0 and v.rocket != null, 10.0))
	ok("c%d: герой у дверцы" % i, v.rocket != null and await wait_until(func() -> bool:
		return player.global_position.distance_to(v.rocket.door_pos()) < 60.0, 8.0))
	finish()


## Второй вход: клиент идёт в дом напрямую, а его герой в «Снеге». Дом отправляет следом сам —
## ни котолёта, ни кнопки; процесс «Снега» спал, и клиент ждёт, пока тот поднимется.
func _come_back(i: int) -> void:
	var v: Voyage = Game.voyage
	player.invuln = 1.0e9
	var home_port: int = int(Net.parse_args(OS.get_cmdline_user_args()).get("join_port", 0))
	var bag: Array = bag_flag()
	var hopped: bool = await _wait_hop(home_port, HOP_WAIT)
	ok("c%d: вошёл в дом напрямую — оказался на сервере «Снега» (порт +10)" % i, hopped,
			"%s %s" % [str(Net.session.get("port", 0)), World.biome])
	ok("c%d: экран полёта говорит, почему вместо дома звёзды: котик живёт в «Снеге»" % i,
			_hop_line == "Твой котик в мире «Снег» — летим к нему…", _hop_line)
	ok("c%d: снимок мира «Снега»" % i, await wait_until(func() -> bool: return not v._await_snapshot, 30.0))
	ok("c%d: рюкзак один и тот же — меток и вещей столько же, сколько было перед рейсом" % i,
			await wait_until(func() -> bool:
				return player.inv.count_of(MARK) == int(bag[0]) and _total(player.inv) == int(bag[1]), 10.0),
			"меток %d из %d, вещей %d из %d" % [player.inv.count_of(MARK), int(bag[0]), _total(player.inv), int(bag[1])])
	ok("c%d: «Снег» после сна тот же: котолёт у лагеря, герой у дверцы, где вышел" % i, await wait_until(func() -> bool:
		return v.rocket != null and player.global_position.distance_to(v.rocket.door_pos()) < 60.0, 10.0))
	finish()
