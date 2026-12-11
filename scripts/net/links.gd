class_name Links
extends Node
## Созвездие миров (docs/adr/0009-living-universe.md § 8, этап К2): отдельные службы миров
## знают друг о друге через общую папку, и котолёт возит игроков из мира в мир.
##
##   godot --headless … -- --server=24642 --name=Мурград --links=/srv/glitch/links
##   godot --headless … -- --server=24652 --world=worlds/kosmosklon.json --links=/srv/glitch/links \
##         --link-addr=kosmo.example.org:31337
##
## Каждый мир раз в HEARTBEAT секунд пишет в папку свою карточку worlds/<имя>.json: название,
## биом, порт, внешние адреса, сколько игроков. Соседи мира — все остальные карточки папки.
## Процессы друг с другом по сети не говорят: папка — единственный канал (как у вселенной,
## Universe), поэтому новый мир появляется у соседей сам, без перезапуска их служб.
##
## Рейс котолёта (Voyage): мир отлёта пишет flights/<uid>.json — «этот игрок летит в такой-то
## мир» — и шлёт клиенту TRAVEL с адресами мира назначения. Клиент переподключается, мир
## прилёта забирает запись и ставит героя у дверцы своего котолёта.
##
## Рюкзак не летит. В каждом мире у игрока свой герой: он ждёт там, где игрок его оставил
## (парковка NetCoop), а новичку мир выдаёт свой стартовый набор. С игроком летит то, что
## лежит в его профиле: вид, навыки, рисунок из ателье и рыбки. Почему так — ADR-009 § 8.
##
## Отличие от вселенной: там один процесс поднимает остальные и герой летит с рюкзаком; тут
## службы независимы (у каждой свой мир, своя папка данных и автообновление) и только знают
## друг о друге.

const HEARTBEAT: float = 3.0
## Карточка старше — мир считается спящим: рейса туда нет.
const ALIVE_STALE: float = 12.0
const INTAKE_EVERY: float = 1.0
## Запись о рейсе старше — её уже никто не ждёт: стирается.
const FLIGHT_STALE: float = 180.0
## Соседей на доске склада не больше стольких (по алфавиту имён).
const MAX_NEIGHBORS: int = 12
const MAX_ADDRS: int = 4
const ID_MAX: int = 32
## Карточки соседей перечитываются с диска не чаще.
const CACHE_SEC: float = 2.0

## Папка созвездия ("" — созвездия нет). Ставит main.gd по --links=.
static var dir: String = ""
## Имя этого мира в созвездии: --link-id= или имя игры (--name).
static var id: String = ""
## Внешние адреса этого мира для игроков (--link-addr=узел:порт|…). Пусто — тот же узел, к
## которому игрок уже подключён, и порт этого мира.
static var addrs: PackedStringArray = PackedStringArray()
## Сценарии: созвездие работает и без выделенного сервера.
static var forced: bool = false
## Кого ждём с рейса: uid → {from, ret, t}. Игрок входит — встаёт у дверцы котолёта.
static var arrivals: Dictionary = {}
## Мир останавливается (forget): карточку больше не обновляем и рейсы не принимаем — иначе
## последний удар сердца перед выходом снова объявил бы мир живым на двенадцать секунд.
static var stopped: bool = false

static var _cache: Array = []
static var _cache_ms: int = -1000000

var _beat_t: float = 0.0
var _intake_t: float = 0.0


func _init() -> void:
	# Пустой сервер ставит мир на паузу (ServerKeeper): карточка «жив» и приём прилетевших
	# должны идти и на паузе — иначе в спящий мир нельзя было бы прилететь.
	process_mode = Node.PROCESS_MODE_ALWAYS


static func active() -> bool:
	return dir != "" and id != "" and (forced or (Net.is_host() and Net.dedicated))


## Настроить созвездие (main.gd, сценарии). Пустая папка — выключить.
static func configure(folder: String, own_id: String, own_addrs: String = "") -> void:
	dir = norm_dir(folder)
	id = slug(own_id)
	addrs = parse_addrs(own_addrs)
	stopped = false
	arrivals.clear()
	_cache = []
	_cache_ms = -1000000


## Папка как её понимает FileAccess: user:// и res:// — как есть, остальное — путь ОС.
## В конце всегда «/».
static func norm_dir(folder: String) -> String:
	var s: String = folder.strip_edges().replace("\\", "/")
	if s == "":
		return ""
	return s if s.ends_with("/") else s + "/"


## Имя мира для файла и адреса рейса: буквы и цифры (и кириллица), остальное — «_».
static func slug(s: String) -> String:
	var out: String = ""
	for i in s.strip_edges().length():
		var c: String = s.strip_edges()[i]
		var u: int = c.unicode_at(0)
		var alnum: bool = (u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) or (u >= 0x61 and u <= 0x7A) \
				or (u >= 0x410 and u <= 0x44F) or u == 0x401 or u == 0x451
		out += c if alnum or c == "-" else "_"
		if out.length() >= ID_MAX:
			break
	return out


# ------------------------------------------------------------------ АДРЕСА

## «узел:порт|узел:порт» или через запятую → список «узел:порт». «:порт» и просто «порт» —
## тот же узел, что у игрока сейчас. Кривое пропускается.
static func parse_addrs(s: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for part in s.replace(",", "|").split("|", false):
		var a: Array = split_addr(String(part))
		if a.is_empty():
			continue
		var line: String = "%s:%d" % [String(a[0]), int(a[1])]
		if not out.has(line) and out.size() < MAX_ADDRS:
			out.append(line)
	return out


## «узел:порт» → [узел, порт]; узел "" — «тот же, что сейчас». [] — не адрес.
static func split_addr(s: String) -> Array:
	var a: String = s.strip_edges()
	if a == "":
		return []
	var host: String = ""
	var port_s: String = a
	var colon: int = a.rfind(":")
	if colon >= 0:
		host = a.substr(0, colon)
		port_s = a.substr(colon + 1)
	if not port_s.is_valid_int():
		return []
	var port: int = int(port_s)
	if port <= 0 or port >= 65536 or host.length() > 64:
		return []
	for i in host.length():
		var u: int = host.unicode_at(i)
		var ok_char: bool = (u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) or (u >= 0x61 and u <= 0x7A) \
				or host[i] in [".", "-", "_", ":", "[", "]"]
		if not ok_char:
			return []
	return [host, port]


## Узел в «ближней» сети: петля, домашняя сеть, Tailscale и прочие частные адреса. Сосед
## такого мира почти наверняка слушает на том же узле — его пробуем первым.
static func is_near(host: String) -> bool:
	var h: String = host.strip_edges().to_lower()
	if h == "localhost" or h == "::1" or h.begins_with("fe80:") or h.begins_with("fd") and h.contains(":"):
		return true
	var parts: PackedStringArray = h.split(".")
	if parts.size() != 4:
		return false
	for p in parts:
		if not p.is_valid_int():
			return false
	var a: int = int(parts[0])
	var b: int = int(parts[1])
	return a == 10 or a == 127 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168) \
			or (a == 100 and b >= 64 and b <= 127) or (a == 169 and b == 254)


## В каком порядке клиенту пробовать адреса мира назначения: [[узел, порт], …].
## hosts — его внешние адреса из карточки, port — его порт, here — узел, к которому клиент
## подключён сейчас. Сначала адрес на том же узле; из частной сети — «тот же узел, порт
## соседа» раньше внешних адресов, из интернета — наоборот.
static func order_addrs(hosts: Array, port: int, here: String) -> Array:
	var same: Array = []
	var other: Array = []
	for h in hosts:
		var a: Array = split_addr(String(h))
		if a.is_empty():
			continue
		if String(a[0]) == "":
			a[0] = here
		if String(a[0]).to_lower() == here.to_lower():
			same.append(a)
		else:
			other.append(a)
	var local: Array = [[here, port]] if port > 0 and port < 65536 else []
	var all: Array = same.duplicate()
	if is_near(here):
		all.append_array(local)
		all.append_array(other)
	else:
		all.append_array(other)
		all.append_array(local)
	var out: Array = []
	var seen: Dictionary = {}
	for a in all:
		var key: String = "%s:%d" % [String(a[0]).to_lower(), int(a[1])]
		if not seen.has(key):
			seen[key] = true
			out.append(a)
	return out


# ------------------------------------------------------------------ КАРТОЧКИ МИРОВ

static func _ensure_dirs() -> void:
	for sub in ["worlds", "flights"]:
		DirAccess.make_dir_recursive_absolute(_os(dir + sub))


## Путь ОС для make_dir_recursive_absolute (user:// он не понимает).
static func _os(path: String) -> String:
	return ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path


## Название мира для игроков: название своего мира сервера, иначе имя игры.
static func title() -> String:
	if WorldPack.active() and WorldPack.title() != "":
		return WorldPack.title()
	var s: String = String(Net.session.get("session_name", ""))
	return s if s != "" else id


## Карточка этого мира.
static func card() -> Dictionary:
	return {"id": id, "name": title(), "biome": World.biome,
			"port": int(Net.session.get("port", Net.GAME_PORT)), "addrs": Array(addrs),
			"t": Time.get_unix_time_from_system(), "players": maxi(0, Net.peers.size() - 1),
			"max": maxi(1, Net.max_players - 1), "proto": Net.PROTO,
			# У мира есть порт котолётов: прилетевших встретит готовый котолёт.
			"dock": World.port_cell.x >= 0}


## Записать карточку этого мира. false — не вышло (нет прав на папку).
static func write_card(asleep: bool = false) -> bool:
	if dir == "" or id == "":
		return false
	_ensure_dirs()
	var f: FileAccess = FileAccess.open(dir + "worlds/%s.json" % id, FileAccess.WRITE)
	if f == null:
		return false
	var c: Dictionary = card()
	if asleep:
		c["t"] = 0.0
	f.store_string(JSON.stringify(c))
	f.close()
	return true


## Мир выходит сам (остановка сервера): карточка остаётся, но «спящей» — соседи сразу видят,
## что рейса нет, а мир с доски склада не пропадает (иначе на время перезапуска единственного
## соседа сервер снова жил бы одним краем и летал вокруг планеты). Убрать мир из созвездия
## насовсем — стереть его карточку из папки.
static func forget() -> void:
	stopped = true
	write_card(true)


## Карточка с этим именем в папке уже есть, свежая и не наша: {} — нет, имя свободно.
## Два мира с одним именем затирали бы карточки друг друга раз в три секунды.
static func name_taken() -> Dictionary:
	if dir == "" or id == "":
		return {}
	var path: String = dir + "worlds/%s.json" % id
	if not FileAccess.file_exists(path):
		return {}
	var c: Dictionary = parse_card(FileAccess.get_file_as_string(path), id)
	if c.is_empty() or Time.get_unix_time_from_system() - float(c["t"]) >= ALIVE_STALE:
		return {}
	return c if int(c["port"]) != int(Net.session.get("port", Net.GAME_PORT)) else {}


## Текст файла папки → значение (null — не JSON). Файл могут как раз переписывать: кривой
## текст тут — обычное дело, а не ошибка, поэтому без JSON.parse_string (он пишет в журнал).
static func _json(text: String):
	var j: JSON = JSON.new()
	return j.data if j.parse(text) == OK else null


## Карточка из текста файла: {} — не карточка. file_id — имя файла без расширения.
static func parse_card(text: String, file_id: String) -> Dictionary:
	var v = _json(text)
	if not (v is Dictionary):
		return {}
	var cid: String = slug(String(v.get("id", "")))
	if cid == "" or cid != file_id:
		return {}
	var b: String = String(v.get("biome", Biomes.MEADOW))
	var hosts: Array = []
	if v.get("addrs") is Array:
		for a in v["addrs"]:
			if not split_addr(String(a)).is_empty() and hosts.size() < MAX_ADDRS:
				hosts.append(String(a))
	var nm: String = String(v.get("name", "")).strip_edges().left(40)
	return {"id": cid, "name": nm if nm != "" else cid, "biome": b if Biomes.is_known(b) else Biomes.MEADOW,
			"port": clampi(int(v.get("port", 0)), 0, 65535), "addrs": hosts, "t": float(v.get("t", 0.0)),
			"players": maxi(0, int(v.get("players", 0))), "max": maxi(1, int(v.get("max", 1))),
			"proto": int(v.get("proto", 0)), "dock": bool(v.get("dock", false))}


## Почему в мир с такой карточкой сейчас нельзя ("" — можно): спит, другая версия, мест нет.
static func why_not(c: Dictionary, riders: int = 1) -> String:
	if Time.get_unix_time_from_system() - float(c.get("t", 0.0)) >= ALIVE_STALE:
		return "спит"
	if int(c.get("proto", 0)) != Net.PROTO:
		return "обновляется"
	if int(c.get("players", 0)) + maxi(1, riders) > int(c.get("max", 1)):
		return "мест нет"
	return ""


## Соседи: карточки остальных миров папки, по алфавиту имён. fresh — мимо кеша.
static func neighbors(fresh: bool = false) -> Array:
	if dir == "":
		return []
	var now: int = Time.get_ticks_msec()
	if not fresh and now - _cache_ms < int(CACHE_SEC * 1000.0):
		return _cache
	_cache_ms = now
	var prev: Dictionary = {}
	for c in _cache:
		prev[String(c["id"])] = c
	var out: Array = []
	var d: DirAccess = DirAccess.open(dir + "worlds")
	if d != null:
		var names: PackedStringArray = d.get_files()
		names.sort()
		for fn in names:
			if not fn.ends_with(".json") or fn.get_basename() == id:
				continue
			var c: Dictionary = parse_card(FileAccess.get_file_as_string(dir + "worlds/" + fn), fn.get_basename())
			# Файл как раз переписывают — на этот раз годится прежняя карточка.
			if c.is_empty() and prev.has(fn.get_basename()):
				c = prev[fn.get_basename()]
			if not c.is_empty() and out.size() < MAX_NEIGHBORS:
				out.append(c)
	_cache = out
	return out


## Соседи для меню «Наши миры» (ответ на пробу сервера, Net.server_info): [{id, name, biome,
## addr}]. Только миры с внешним адресом (--link-addr): по адресу частной сети чужой игрок не
## войдёт, а из меню входят из интернета.
static func public_list() -> Array:
	var out: Array = []
	for c in neighbors():
		for a in c["addrs"]:
			var parts: Array = split_addr(String(a))
			if parts.is_empty() or String(parts[0]) == "" or is_near(String(parts[0])):
				continue
			out.append({"id": String(c["id"]), "name": String(c["name"]), "biome": String(c["biome"]),
					"addr": "%s:%d" % [String(parts[0]), int(parts[1])]})
			break
	return out


static func neighbor(world_id: String, fresh: bool = false) -> Dictionary:
	for c in neighbors(fresh):
		if String(c["id"]) == world_id:
			return c
	return {}


## Соседи для доски склада и кадра ROCKET: [{id, name, biome, why}] (why "" — летать можно).
static func brief() -> Array:
	var out: Array = []
	for c in neighbors():
		out.append({"id": String(c["id"]), "name": String(c["name"]), "biome": String(c["biome"]),
				"why": why_not(c)})
	return out


# ------------------------------------------------------------------ РЕЙСЫ

## Игрок uid улетел в мир dest. ret — рейс оплачен «туда и обратно»: котолёт, севший там
## без порта, увезёт обратно без нового билета.
static func write_flight(uid: int, dest: String, ret: bool) -> void:
	if dir == "" or uid == 0:
		return
	_ensure_dirs()
	var f: FileAccess = FileAccess.open(dir + "flights/%d.json" % uid, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"dest": dest, "from": id, "ret": ret,
				"t": Time.get_unix_time_from_system()}))
		f.close()


## Забрать рейсы, летящие в этот мир: [{uid, from, ret}]; файлы стираются. Заодно стираются
## записи, которых давно никто не ждёт.
static func take_flights() -> Array:
	var out: Array = []
	if dir == "":
		return out
	var d: DirAccess = DirAccess.open(dir + "flights")
	if d == null:
		return out
	var now: float = Time.get_unix_time_from_system()
	for fn in d.get_files():
		if not fn.ends_with(".json") or not fn.get_basename().is_valid_int():
			continue
		var v = _json(FileAccess.get_file_as_string(dir + "flights/" + fn))
		if not (v is Dictionary):
			continue
		if now - float(v.get("t", 0.0)) > FLIGHT_STALE:
			d.remove(fn)
			continue
		if String(v.get("dest", "")) != id:
			continue
		out.append({"uid": int(fn.get_basename()), "from": slug(String(v.get("from", ""))),
				"ret": bool(v.get("ret", false))})
		d.remove(fn)
	return out


## Стереть папку созвездия — для тестов.
static func wipe() -> void:
	if dir == "":
		return
	for sub in ["worlds/", "flights/", ""]:
		var d: DirAccess = DirAccess.open(dir + sub)
		if d == null:
			continue
		for fn in d.get_files():
			d.remove(fn)
	for sub in ["worlds", "flights"]:
		DirAccess.remove_absolute(_os(dir + sub))
	DirAccess.remove_absolute(_os(dir).trim_suffix("/"))
	_cache = []
	_cache_ms = -1000000


# ------------------------------------------------------------------ КАДР (сервер мира)

func _process(delta: float) -> void:
	if not active() or stopped:
		return
	_beat_t -= delta
	if _beat_t <= 0.0:
		_beat_t = HEARTBEAT
		write_card()
	_intake_t -= delta
	if _intake_t <= 0.0:
		_intake_t = INTAKE_EVERY
		intake()


## Рейсы, летящие сюда: запомнить, кого ждём; если котолёта здесь нет — прилетевший садится
## (Voyage.land_for_links). Записи, которых не дождались, забываются.
static func intake() -> void:
	var now: float = Time.get_unix_time_from_system()
	for uid in arrivals.keys():
		if now - float(arrivals[uid]["t"]) > FLIGHT_STALE:
			arrivals.erase(uid)
	var v = Game.voyage
	for f in take_flights():
		arrivals[int(f["uid"])] = {"from": String(f["from"]), "ret": bool(f["ret"]), "t": now}
		var from_id: String = String(f["from"])
		if v != null:
			v.land_for_links(from_id, bool(f["ret"]))
		# В журнале — название мира, как на доске порта (нет карточки соседа — его имя в созвездии).
		print("СОЗВЕЗДИЕ: рейс из мира «%s» — ждём игрока" % (String(v.dest_name(Voyage.LINK + from_id)) if v != null else from_id))


## Герой вошёл (хост, после парковки NetCoop): прилетел котолётом — встаёт у его дверцы.
## Запись о рейсе могла лечь в папку позже, чем игрок переподключился, — смотрим её сейчас.
static func greet(p) -> void:
	if not active() or p == null or not is_instance_valid(p):
		return
	var uid: int = int(p.get("net_uid"))
	if uid == 0:
		return
	if not arrivals.has(uid):
		intake()
	if not arrivals.has(uid):
		return
	var from: String = String(arrivals[uid]["from"])
	arrivals.erase(uid)
	var v = Game.voyage
	if v != null and v.rocket != null and is_instance_valid(v.rocket):
		p.global_position = v.rocket.door_pos() + Vector2(0.0, 4.0)
		p.vel = Vector2.ZERO
	p.invuln = maxf(float(p.invuln), 3.0)
	var c: Dictionary = neighbor(from)
	var nick: String = String(p.nick) if String(p.nick) != "" else "Котик"
	NetCoop.team_notify("%s прилетел из мира «%s»!" % [nick, String(c.get("name", from))], Color(0.7, 0.95, 1.0))
	Chronicle.note("in", nick, String(c.get("name", from)))   # хроника мира: рейс сюда
