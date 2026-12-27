class_name Universe
extends Node
## Вселенная на своём сервере (docs/rocket.md, этап 4): один процесс на биом.
##
##   godot --headless … -- --server --universe=Мурра
## поднимает Мурград на порту 24642 (Net.GAME_PORT). Остальные биомы — свои процессы на
## соседних портах (port_of: шаг PORT_STEP — Снег 24652, Грибной 24662…), каждый со своим
## миром и сохранением. Процесс биома поднимается сам, когда туда летит котолёт, и
## засыпает (сохраняется и выходит), если в нём SLEEP_AFTER секунд никого нет (а пока никто
## не вошёл — не раньше ARRIVAL_WAIT: его подняли ради того, кто в пути). Мурград — дом
## вселенной — не засыпает.
##
## Перелёт для игрока: на борту котолёта (на сервере улетают только те, кто сел) сервер
## пишет его героя (рюкзак, здоровье, вид — Save.hero_entry) в общую папку вселенной
## heroes/<uid>.bin с пометкой «куда», при надобности поднимает процесс биома и шлёт
## клиенту TRAVEL с портом: клиент переподключается к тому же адресу на новый порт
## (Voyage), а сервер биома забирает героя из папки в Net.parked — NetCoop вернёт его
## при входе по uid, у дверцы котолёта.
##
## Герой во вселенной один: где он сейчас, говорит отметка heroes/<uid>.at (place_of). Мир, из
## которого он улетел, хранит о нём запись без рюкзака (stub), а того, кто вошёл в такой мир
## напрямую, сразу отправляет туда, где герой (NetCoop._on_joined, Voyage.send_after).
##
## Общие для вселенной: открытые маршруты routes.txt (в открытый биом рейс — за четверть
## груза), история story.bin (_share_story) и «живые» процессы alive_<биом>.txt (метка
## времени раз в HEARTBEAT с).

const PORT_STEP: int = 10
const HEARTBEAT: float = 3.0
## Метка старше — процесс биома считается спящим, надо поднимать.
const ALIVE_STALE: float = 12.0
## Без игроков столько секунд — процесс биома сохраняется и выходит (не дом).
const SLEEP_AFTER: float = 900.0
## Процесс биома поднимают ради того, кто уже в пути: пока сюда никто не вошёл, он не засыпает
## раньше этого срока, каким бы коротким ни был срок сна (--universe-sleep=). Клиент пробует
## войти двадцать раз, попытка — до шести с половиной секунд (Voyage.HOP_TRIES): уснёт биом
## раньше — и герой останется в его файле мира, а игрок окажется в меню.
const ARRIVAL_WAIT: float = 150.0
const INTAKE_EVERY: float = 1.0
## Флаги сервера, которые дом передаёт процессам биомов как есть (docs/server.md).
const FORWARD_FLAGS: PackedStringArray = ["--server-stats", "--server-awake", "--chat", "--rentals", "--rent-time",
		"--patterns", "--farm-lapse", "--fair", "--no-fair"]

## Имя вселенной ("" — обычная игра). Ставит main.gd по --universe=.
static var uname: String = ""
## Порт дома вселенной (Мурград); остальные биомы — от него.
static var base_port: int = Net.GAME_PORT
## Засыпание (сценарий ставит короче --universe-sleep=).
static var sleep_after: float = SLEEP_AFTER
## Дети, которых поднял этот процесс: биом → pid (сценарий их гасит в конце).
static var spawned: Dictionary = {}
## Адрес, на котором слушают процессы биомов ("*" — все; тесты — петля).
static var bind_ip: String = "*"

var _beat_t: float = 0.0
var _intake_t: float = 0.0
var _empty_t: float = 0.0
## С запуска процесса сюда уже кто-то входил (до первого гостя сон ждёт ARRIVAL_WAIT).
var _seen_any: bool = false


func _init() -> void:
	# Пустой сервер ставит мир на паузу (ServerKeeper): метка «жив», приём прилетевших
	# героев и отсчёт до сна должны идти и на паузе.
	process_mode = Node.PROCESS_MODE_ALWAYS


static func active() -> bool:
	return uname != "" and Net.is_host()


## Папка вселенной: user://universe_<имя>/ (в имени — буквы и цифры).
static func dir() -> String:
	var s: String = ""
	for i in uname.length():
		var c: String = uname[i]
		var u: int = c.unicode_at(0)
		var alnum: bool = (u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) \
				or (u >= 0x61 and u <= 0x7A) or (u >= 0x410 and u <= 0x44F) or u == 0x401 or u == 0x451
		s += c if alnum else "_"
	return "user://universe_%s/" % s


static func port_of(b: String) -> int:
	return base_port + PORT_STEP * maxi(0, Biomes.index_of(b))


static func _ensure_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir() + "heroes"))


# ------------------------------------------------------------------ ЖИВЫЕ ПРОЦЕССЫ

static func is_alive(b: String) -> bool:
	var path: String = dir() + "alive_%s.txt" % b
	if not FileAccess.file_exists(path):
		return false
	var t: float = float(FileAccess.get_file_as_string(path).strip_edges())
	return Time.get_unix_time_from_system() - t < ALIVE_STALE


static func _beat(b: String) -> void:
	_ensure_dir()
	var f: FileAccess = FileAccess.open(dir() + "alive_%s.txt" % b, FileAccess.WRITE)
	if f != null:
		f.store_string("%.1f" % Time.get_unix_time_from_system())
		f.close()


## Процесс биома b выходит сам (остановка сервера, ServerKeeper): снять метку «жив»,
## чтобы следующий котолёт поднял его заново, не дожидаясь, пока метка устареет.
static func forget(b: String) -> void:
	_unbeat(b)


static func _unbeat(b: String) -> void:
	var d: DirAccess = DirAccess.open(dir())
	if d != null and d.file_exists("alive_%s.txt" % b):
		d.remove("alive_%s.txt" % b)


## Поднять процесс биома b, если он спит. Итог — pid (−1 — уже живой или не вышло).
static func ensure_running(b: String, home_seed: int, session_name: String) -> int:
	# Дом вселенной поднимает хозяин сервера — со своим именем игры, миром и правилами. Процесс
	# биома их не знает: поднятый им «дом» взял бы другое имя, а с ним и другой файл мира.
	if b == Biomes.MEADOW or is_alive(b):
		return -1
	# Процесс, поднятый отсюда, ещё грузится: его метка «жив» могла устареть (ALIVE_STALE), а
	# второй такой же сел бы на занятый порт. Просят его дважды, когда вошедшему напрямую
	# повторяют кадр перелёта (NetCoop._transit_send) или следом летит второй котолёт.
	var was: int = int(spawned.get(b, -1))
	if was > 0 and OS.is_process_running(was):
		return -1
	var args: PackedStringArray = PackedStringArray()
	# Из редактора и голого движка — путь к проекту; собранная игра знает его сама.
	if not OS.has_feature("template"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append("--headless")
	args.append("--")
	args.append("--server=%d" % port_of(b))
	args.append("--universe=%s" % uname)
	args.append("--universe-port=%d" % base_port)
	args.append("--universe-sleep=%d" % int(sleep_after))
	args.append("--biome=%s" % b)
	args.append("--seed=%d" % Biomes.world_seed(home_seed, b))
	args.append("--home-seed=%d" % home_seed)
	args.append("--name=%s · %s" % [session_name.get_slice(" · ", 0), Biomes.name_of(b)])
	# Мест в биоме — как в доме (--max). Раньше биом поднимался с лимитом по умолчанию:
	# из дома на сорок игроков пятый прилетевший получал «мест нет», а его герой уже
	# лежал в парковке сервера биома.
	args.append("--max=%d" % maxi(1, Net.max_players - (1 if Net.dedicated else 0)))
	for a in OS.get_cmdline_user_args():
		for flag in FORWARD_FLAGS:
			if a == flag or a.begins_with(flag + "="):
				args.append(a)
	if not Net.upnp_wanted:
		args.append("--no-upnp")
	if bind_ip != "*":
		args.append("--mp-bind=%s" % bind_ip)
	if WorldPack.path != "":
		args.append("--world=%s" % ProjectSettings.globalize_path(WorldPack.path))   # тот же свой мир
	var pid: int = OS.create_process(OS.get_executable_path(), args)
	if pid > 0:
		spawned[b] = pid
		_beat(b)   # пока поднимается — не поднимать второй
	print("ВСЕЛЕННАЯ: поднимаю «%s» на порту %d (pid %d)" % [Biomes.name_of(b), port_of(b), pid])
	return pid


# ------------------------------------------------------------------ ГЕРОИ В ПУТИ

## Герой улетел в биом dest: запись для сервера того биома.
static func write_hero(uid: int, entry: Dictionary, dest: String) -> void:
	_ensure_dir()
	var f: FileAccess = FileAccess.open(dir() + "heroes/%d.bin" % uid, FileAccess.WRITE)
	if f == null:
		return
	f.store_buffer(var_to_bytes({"dest": dest, "entry": entry, "t": Time.get_unix_time_from_system()}))
	f.close()


## Где сейчас герой uid: биом, куда его унёс последний рейс ("" — он никуда не летал и живёт
## там, где вошёл). Отметку heroes/<uid>.at пишет процесс, отправивший героя (set_place), а
## читают все: мир, из которого герой улетел, его копию не хранит и вошедшего напрямую
## отправляет следом (#779).
static func place_of(uid: int) -> String:
	if uid == 0:
		return ""
	var path: String = dir() + "heroes/%d.at" % uid
	if not FileAccess.file_exists(path):
		return ""
	var b: String = FileAccess.get_file_as_string(path).strip_edges()
	return b if Biomes.is_known(b) else ""


static func set_place(uid: int, b: String) -> void:
	if uid == 0:
		return
	_ensure_dir()
	var f: FileAccess = FileAccess.open(dir() + "heroes/%d.at" % uid, FileAccess.WRITE)
	if f != null:
		f.store_string(b)
		f.close()


## Биом, в котором сейчас живёт герой uid, если это не мир этого процесса ("" — герой здесь
## или вселенной нет). Отметки нет (папку вселенной чистили) — по записи в парковке: мир помнит,
## куда герой улетел (stub).
static func elsewhere(uid: int) -> String:
	if not active() or uid == 0:
		return ""
	var at: String = place_of(uid)
	if at == "":
		var e = Net.parked.get(uid)
		if e is Dictionary:
			at = String((e as Dictionary).get("flown", ""))
	return at if at != "" and at != World.biome and Biomes.is_known(at) else ""


## Что остаётся в мире от героя, улетевшего в биом dest: ник, вид, счёт и отметка ухода — по
## ней вернувшемуся скажут, что наработало его здешнее хозяйство. Рюкзака и места в записи нет:
## герой один на всю вселенную, и живёт он там, куда улетел. Раньше мир хранил его копию — вошёл
## в дом напрямую и получил второй рюкзак (#779).
static func stub(entry: Dictionary, dest: String) -> Dictionary:
	var out: Dictionary = {"nick": String(entry.get("nick", "")), "look": int(entry.get("look", 0)),
			"stats": (entry.get("stats", {}) as Dictionary).duplicate(true) if entry.get("stats") is Dictionary else {},
			"dead": false, "flown": dest}
	if entry.get("away") is Dictionary:
		out["away"] = (entry["away"] as Dictionary).duplicate(true)
	return out


## Забрать героев, летящих в биом b: [{uid, entry}]; файлы стираются.
static func take_heroes_for(b: String) -> Array:
	var out: Array = []
	var d: DirAccess = DirAccess.open(dir() + "heroes")
	if d == null:
		return out
	for fn in d.get_files():
		if not fn.ends_with(".bin"):
			continue
		var v = bytes_to_var(FileAccess.get_file_as_bytes(dir() + "heroes/" + fn))
		if not (v is Dictionary) or String(v.get("dest", "")) != b or not (v.get("entry") is Dictionary):
			continue
		out.append({"uid": int(fn.get_basename()), "entry": v["entry"]})
		d.remove(fn)
	return out


## Стереть папку вселенной (герои в пути, живые процессы, маршруты) — для тестов.
static func wipe() -> void:
	var base: String = ProjectSettings.globalize_path(dir())
	for sub in ["heroes/", ""]:
		var d: DirAccess = DirAccess.open(base + sub)
		if d == null:
			continue
		for fn in d.get_files():
			d.remove(fn)
	DirAccess.remove_absolute(base + "heroes")
	DirAccess.remove_absolute(base)


# ------------------------------------------------------------------ МАРШРУТЫ

static func routes() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray([Biomes.MEADOW])
	var path: String = dir() + "routes.txt"
	if FileAccess.file_exists(path):
		for s in FileAccess.get_file_as_string(path).split("\n", false):
			if Biomes.is_known(s.strip_edges()) and not out.has(s.strip_edges()):
				out.append(s.strip_edges())
	return out


static func add_route(b: String) -> void:
	var r: PackedStringArray = routes()
	if r.has(b):
		return
	r.append(b)
	_ensure_dir()
	var f: FileAccess = FileAccess.open(dir() + "routes.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(r))
		f.close()


# ------------------------------------------------------------------ ИСТОРИЯ

## История у вселенной одна, как и маршруты (ADR-039, правило 8): страницы журнала — главы и кусочки писем, —
## имена за озером, сколько раз ушёл сигнал и кого на него уже слышали. {pages, song, signals, heard}; {} — ещё
## ничего не было.
static func story() -> Dictionary:
	var path: String = dir() + "story.bin"
	var v = bytes_to_var(FileAccess.get_file_as_bytes(path)) if FileAccess.file_exists(path) else null
	return v if v is Dictionary else {}


## Пишем рядом и переименовываем: соседний процесс читает файл раз в секунду и половины не увидит.
static func keep_story(d: Dictionary) -> void:
	_ensure_dir()
	var path: String = ProjectSettings.globalize_path(dir() + "story.bin")
	var f: FileAccess = FileAccess.open(path + ".%d" % OS.get_process_id(), FileAccess.WRITE)
	if f == null:
		return
	f.store_buffer(var_to_bytes(d))
	f.close()
	DirAccess.rename_absolute(path + ".%d" % OS.get_process_id(), path)


## Чужое — себе, своё — всем. Без этого письмо, сложенное в Снегу, пропадало бы из журнала дома, и на
## перекличку никто не отозвался бы. Пока в крае никого, страницы ложатся в журнал молча; при игроках — как
## от товарища рядом: строка и листок у каждого (Tech.chapter_read → InvOps).
func _share_story() -> void:
	var d: Dictionary = story()
	var pages: Array = d.get("pages", [])
	for i in pages:
		if Tech.read_chapters.has(i):
			continue
		if Net.peers.size() > 1:
			Tech.read_chapter(int(i))
		else:
			Tech.read_chapters.append(int(i))
	var signals: int = int(d.get("signals", 0))
	Game.signal_sends = maxi(Game.signal_sends, signals)
	var heard: int = int(d.get("heard", 0))
	Game.signal_heard |= heard   # кого слышали дома, к тем и отсюда карточка не зовёт (RollCall.fresh)
	var song: Dictionary = _merge_song(d.get("song", {}))
	if Tech.read_chapters.size() > pages.size() or Game.signal_sends > signals or Game.signal_heard != heard \
			or song != d.get("song", {}):
		keep_story({"pages": Tech.read_chapters.duplicate(), "signals": Game.signal_sends, "heard": Game.signal_heard,
				"song": song})


## Имена за озером только прибавляются: где их больше, там и новее. Дела двора открывают формы всем краям
## сразу. Гостя во сне каждый видит сам, поэтому сна в файле нет. Итог — что записать в общий файл.
func _merge_song(theirs: Dictionary) -> Dictionary:
	var mine: Dictionary = Game.star_song.save_state()
	mine.erase("dream")
	var best: Dictionary = (theirs if _named(theirs) >= _named(mine) else mine).duplicate(true)
	best["worked"] = int(theirs.get("worked", 0)) | int(mine.get("worked", 0))
	for key in ["fallen", "awake"]:
		best[key] = bool(theirs.get(key, false)) or bool(mine.get(key, false))
	best["gift"] = maxi(int(theirs.get("gift", 0)), int(mine.get("gift", 0)))   # цветок не теряется, где бы его ни посадили
	var whole: StarEchoSong = StarEchoSong.new()   # разбор тот же, что у сохранения: битый файл имён не даёт
	whole.load_state(best, false)
	best = whole.save_state()
	if best != mine and is_instance_valid(Game.star_echo):
		Game.star_echo.take(best.duplicate(true))
	return best


static func _named(song: Dictionary) -> int:
	return (song.get("words", []) as Array).size() + int(int(song.get("color", 0)) != 0)


# ------------------------------------------------------------------ КАДР (сервер биома)

func _process(delta: float) -> void:
	if not active():
		return
	_beat_t -= delta
	if _beat_t <= 0.0:
		_beat_t = HEARTBEAT
		_beat(World.biome)
	_intake_t -= delta
	if _intake_t <= 0.0:
		_intake_t = INTAKE_EVERY
		_intake()
		_share_story()
	# Засыпание: никого нет — сохраниться и выйти (дом вселенной не спит).
	var players: int = Net.peers.size() - 1
	if players > 0 or World.biome == Biomes.MEADOW:
		_empty_t = 0.0
		_seen_any = _seen_any or players > 0
	else:
		_empty_t += delta
		if _empty_t >= sleep_limit(sleep_after, _seen_any):
			_sleep()


## Через сколько секунд без игроков процесс биома засыпает: срок сна, а пока сюда никто не
## входил — не меньше ARRIVAL_WAIT.
static func sleep_limit(after: float, seen_any: bool) -> float:
	return after if seen_any else maxf(after, ARRIVAL_WAIT)


## Герои, прилетевшие сюда: в парковку (NetCoop вернёт по uid) — у дверцы котолёта.
func _intake() -> void:
	var v = Game.voyage
	for e in take_heroes_for(World.biome):
		if v != null and v.rocket_cell.x < 0:
			v.land_for_universe()
		var entry: Dictionary = (e["entry"] as Dictionary).duplicate(true)
		var at: Vector2 = v.rocket.door_pos() + Vector2(0.0, 4.0) if v != null and v.rocket != null else World.spawn_point
		var st = entry.get("state", {})
		if st is Dictionary:
			st["pos"] = at
			st["vel"] = Vector2.ZERO
		var uid: int = int(e["uid"])
		var online = null
		for p in Game.players:
			if is_instance_valid(p) and int(p.get("net_uid")) == uid and p != Game.player:
				online = p
		if online != null:
			NetCoop.restore_hero(online, entry)
			online.global_position = at
		else:
			# Отметка ухода из ЭТОГО мира (NetAway) остаётся от прежней записи героя: прилетевшему
			# скажут, что наработало его здешнее хозяйство. Чужая отметка с героем не летает.
			var prev = Net.parked.get(uid, {})
			entry.erase("away")
			if prev is Dictionary and (prev as Dictionary).has("away"):
				entry["away"] = prev["away"]
			Net.parked[uid] = entry
		print("ВСЕЛЕННАЯ: прилетел герой «%s» в «%s»" % [String(entry.get("nick", "?")), Biomes.name_of(World.biome)])


func _sleep() -> void:
	print("ВСЕЛЕННАЯ: в «%s» никого %d с — сохраняюсь и засыпаю" % [Biomes.name_of(World.biome), int(_empty_t)])
	var slot: String = Save.net_auto_slot(String(Net.session.get("session_name", "")))
	Save.save_game(slot)
	_unbeat(World.biome)
	set_process(false)
	get_tree().quit(0)
