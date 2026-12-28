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
## Почта между мирами (ADR-009 § 7, этап К5): в карточке мира — чего ждёт его сосед (orders).
## Почтовая ракета другого мира берёт такой заказ и, улетая, кладёт посылку в
## parcels/<мир-получатель>/; получатель забирает её и кладёт в сундук своего соседа.
##
## Трюм котолёта (ADR-009 § 7, этап К5б): груз игрока летит своей записью в cargo/<мир прилёта>/
## и ложится в его отсек трюма там (WorldHold); не забрали — возвращается (reclaim_cargo).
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
## Посылка, которую мир-получатель не забрал за столько секунд (его служба остановлена), стирается;
## посылок в папке одного мира не больше стольких — дальше новые не шлём.
const PARCEL_STALE: float = 3.0 * 86400.0
const PARCELS_MAX: int = 64
## Имя соседа в карточке — не длиннее.
const KEEPER_NAME_MAX: int = 24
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
	for sub in ["worlds", "flights", "parcels"]:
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
	var c: Dictionary = {"id": id, "name": title(), "biome": World.biome,
			"port": int(Net.session.get("port", Net.GAME_PORT)), "addrs": Array(addrs),
			"t": Time.get_unix_time_from_system(), "players": maxi(0, Net.peers.size() - 1),
			"max": maxi(1, Net.max_players - 1), "proto": Net.PROTO,
			# У мира есть порт котолётов: прилетевших встретит готовый котолёт.
			"dock": World.port_cell.x >= 0}
	# Сосед этого мира и чего он ждёт от других миров (почта, Mail.world_order): ключ предмета и
	# сколько. Ключ, а не номер: так карточку прочтёт и сборка, где номера предметов другие.
	var post: KeeperPost = World.keeper_post()
	if post != null and is_instance_valid(post) and not post.rules().is_empty():
		c["keeper"] = post.keeper_name()
		var rows: Array = []
		for o in post.world_orders():
			rows.append([String(IDs.I.keys()[int(o[0])]), int(o[1])])
		c["orders"] = rows
		# Чего у соседа в избытке — им он расплачивается за посылки (обмен, #1078).
		var gives: Array = []
		for g in post.world_gives():
			gives.append([String(IDs.I.keys()[int(g[0])]), int(g[1])])
		if not gives.is_empty():
			c["gives"] = gives
	# Ярмарка этого мира: лучшие дворы — для таблицы созвездия у соседей (ADR-034).
	var fair: Array = Game.fair.realm_top()
	if not fair.is_empty():
		c["fair"] = fair
	return c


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
			"proto": int(v.get("proto", 0)), "dock": bool(v.get("dock", false)),
			"keeper": String(v.get("keeper", "")).strip_edges().left(KEEPER_NAME_MAX), "orders": parse_items(v.get("orders")),
			"gives": parse_items(v.get("gives")), "fair": parse_fair(v.get("fair"))}


## Лучшие дворы ярмарки из карточки (NeighborFair.realm_top): [[ник, счёт, флажки], …] — не
## больше трёх, ник не длиннее шестнадцати знаков, счёт не выше потолка смены. Кривое пропускается.
static func parse_fair(v) -> Array:
	var out: Array = []
	if not (v is Array):
		return out
	for row in v:
		if not (row is Array) or (row as Array).size() != 3 or out.size() >= Game.NeighborFair.REALM_TOP:
			continue
		if not (row[0] is String) or not (row[1] is float or row[1] is int) or not (row[2] is float or row[2] is int):
			continue
		var nick: String = String(row[0]).strip_edges().left(Game.NeighborFair.REALM_NICK)
		if nick == "":
			continue
		out.append([nick, clampi(int(row[1]), 0, Game.NeighborFair.MAX_POINTS), clampi(int(row[2]), 0, 9999)])
	return out


## Строки «предмет — сколько» из карточки или посылки: [[номер предмета, сколько], …]. Ключ
## предмета — имя из IDs.I; чужой ключ, свой блок мира (у каждого мира свой) и снятый предмет
## пропускаются, число — 1…255, строк не больше Mail.WORLD_ASKS. Для посылки (any) годится любой
## действующий предмет, для заказа — только то, что можно просить почтой.
static func parse_items(v, any: bool = false) -> Array:
	var out: Array = []
	if not (v is Array):
		return out
	var keys: Array = IDs.I.keys()
	for row in v:
		if not (row is Array) or (row as Array).size() != 2 or out.size() >= Mail.WORLD_ASKS:
			continue
		var item: int = keys.find(String(row[0]))
		if item <= IDs.I.NONE or (item >= IDs.I.CUSTOM_0 and item <= IDs.I.CUSTOM_7) or DB.item_legacy(item):
			continue
		if not any and Mail.world_good(item).is_empty():
			continue
		out.append([item, clampi(int(row[1]), 1, 255)])
	return out


## Почему в мир с такой карточкой сейчас нельзя ("" — можно): спит, другая версия, мест нет.
static func why_not(c: Dictionary, riders: int = 1) -> String:
	if Time.get_unix_time_from_system() - float(c.get("t", 0.0)) >= ALIVE_STALE:
		return "спит"   # i18n: таблица — слово уходит в кадре ROCKET, переводит показ (доска склада, «Наши миры»)
	if int(c.get("proto", 0)) != Net.PROTO:
		return "обновляется"   # i18n: таблица
	if int(c.get("players", 0)) + maxi(1, riders) > int(c.get("max", 1)):
		return "мест нет"   # i18n: таблица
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


## Чего ждут соседи других миров (почта, Mail.world_order): [{id, item, n}] — из живых карточек
## той же версии. Спящий мир посылку заберёт позже, но заказ от него на доску не идёт: что ему
## нужно, мог уже привезти кто-то другой.
static func offers() -> Array:
	var out: Array = []
	if not active():
		return out
	var now: float = Time.get_unix_time_from_system()
	for c in neighbors():
		if now - float(c["t"]) >= ALIVE_STALE or int(c["proto"]) != Net.PROTO:
			continue
		for o in c.get("orders", []):
			out.append({"id": String(c["id"]), "item": int(o[0]), "n": int(o[1])})
	return out


## Чего в избытке у соседа живого мира world_id той же версии (обмен, #1078): [[предмет,
## сколько сверх его запаса], …]; [] — ничего или мир спит.
static func gives_of(world_id: String) -> Array:
	var c: Dictionary = neighbor(world_id)
	if c.is_empty() or Time.get_unix_time_from_system() - float(c["t"]) >= ALIVE_STALE or int(c["proto"]) != Net.PROTO:
		return []
	return (c.get("gives", []) as Array).duplicate(true)


## Соседи для доски склада и кадра ROCKET: [{id, name, biome, why, keeper, orders}] (why "" —
## летать можно; keeper и orders — сосед того мира и чего он ждёт: книга миров, ADR-009 § 7).
static func brief() -> Array:
	var out: Array = []
	for c in neighbors():
		out.append({"id": String(c["id"]), "name": String(c["name"]), "biome": String(c["biome"]),
				"why": why_not(c), "keeper": String(c.get("keeper", "")), "orders": (c.get("orders", []) as Array).duplicate(true)})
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


# ------------------------------------------------------------------ ПОСЫЛКИ ПОЧТЫ

## Почтовая ракета этого мира увезла в мир dest посылку: items — [[предмет, сколько], …], nick —
## чья ракета. back — заказ с обменом (#1078): {uid, item, n, fish} — чем сосед того мира
## расплатится с хозяином ракеты (send_back). false — не вышло: созвездия нет, папка получателя
## переполнена (его служба давно не забирает посылки) или нет прав на папку.
static func send_parcel(dest: String, nick: String, items: Array, back: Dictionary = {}) -> bool:
	var to: String = slug(dest)
	if dir == "" or id == "" or to == "" or to == id or items.is_empty():
		return false
	var folder: String = dir + "parcels/%s/" % to
	DirAccess.make_dir_recursive_absolute(_os(folder))
	var d: DirAccess = DirAccess.open(folder)
	if d == null or d.get_files().size() >= PARCELS_MAX:
		return false
	var rows: Array = []
	var keys: Array = IDs.I.keys()
	for e in items:
		if int(e[0]) > IDs.I.NONE and int(e[0]) < keys.size() and int(e[1]) > 0:
			rows.append([String(keys[int(e[0])]), clampi(int(e[1]), 1, 255)])
	if rows.is_empty():
		return false
	var fn: String = "%s-%d-%d.json" % [id, Time.get_ticks_usec(), randi() % 1000000]
	var f: FileAccess = FileAccess.open(folder + fn, FileAccess.WRITE)
	if f == null:
		return false
	var body: Dictionary = {"from": id, "name": title(), "nick": nick.strip_edges().left(Chronicle.NICK_MAX),
			"items": rows, "t": Time.get_unix_time_from_system()}
	var bitem: int = int(back.get("item", IDs.I.NONE))
	if int(back.get("uid", -1)) >= 0 and bitem > IDs.I.NONE and bitem < keys.size():
		body["back"] = {"uid": int(back["uid"]), "item": String(keys[bitem]), "n": clampi(int(back.get("n", 0)), 0, 255),
				"fish": clampi(int(back.get("fish", 0)), 0, Balance.MAIL_TILL)}
	f.store_string(JSON.stringify(body))
	f.close()
	return true


## Сосед этого мира расплатился за посылку из мира dest (обмен, #1078): items — его излишек
## ([[предмет, сколько]] или пусто), fish — рыбки вместо него. Посылка адресована игроку uid того
## мира: там она ляжет в его почтовый ящик (Mail.receive_back). false — не вышло.
static func send_back(dest: String, uid: int, items: Array, fish: int) -> bool:
	var to: String = slug(dest)
	if dir == "" or id == "" or to == "" or to == id or uid < 0 or (items.is_empty() and fish <= 0):
		return false
	var folder: String = dir + "parcels/%s/" % to
	DirAccess.make_dir_recursive_absolute(_os(folder))
	var d: DirAccess = DirAccess.open(folder)
	if d == null or d.get_files().size() >= PARCELS_MAX:
		return false
	var rows: Array = []
	var keys: Array = IDs.I.keys()
	for e in items:
		if int(e[0]) > IDs.I.NONE and int(e[0]) < keys.size() and int(e[1]) > 0:
			rows.append([String(keys[int(e[0])]), clampi(int(e[1]), 1, 255)])
	var fn: String = "%s-back-%d-%d.json" % [id, Time.get_ticks_usec(), randi() % 1000000]
	var f: FileAccess = FileAccess.open(folder + fn, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"from": id, "name": title(), "to_uid": uid, "items": rows,
			"fish": clampi(fish, 0, Balance.MAIL_TILL), "t": Time.get_unix_time_from_system()}))
	f.close()
	return true


## Забрать посылки, пришедшие в этот мир: [{from, name, nick, items}]; файлы стираются. Посылку,
## которую не прочесть (её как раз пишут), оставляем до следующего раза; совсем старые — стираем.
static func take_parcels() -> Array:
	var out: Array = []
	if dir == "" or id == "":
		return out
	var folder: String = dir + "parcels/%s/" % id
	var d: DirAccess = DirAccess.open(folder)
	if d == null:
		return out
	var now: float = Time.get_unix_time_from_system()
	for fn in d.get_files():
		if not fn.ends_with(".json"):
			continue
		var v = _json(FileAccess.get_file_as_string(folder + fn))
		if not (v is Dictionary):
			if now - float(FileAccess.get_modified_time(folder + fn)) > PARCEL_STALE:
				d.remove(fn)
			continue
		d.remove(fn)
		if now - float(v.get("t", 0.0)) > PARCEL_STALE:
			continue
		var items: Array = parse_items(v.get("items"), true)
		var from: String = slug(String(v.get("from", "")))
		var nm: String = String(v.get("name", "")).strip_edges().left(40)
		var p: Dictionary = {"from": from, "name": nm if nm != "" else from, "nick": String(v.get("nick", "")).strip_edges(),
				"items": items}
		# Расплата соседа другого мира хозяину почты (обмен, #1078): излишек или рыбки.
		if v.has("to_uid"):
			p["to_uid"] = int(v["to_uid"])
			p["fish"] = clampi(int(v.get("fish", 0)), 0, Balance.MAIL_TILL)
			if items.is_empty() and int(p["fish"]) <= 0:
				continue
			out.append(p)
			continue
		if items.is_empty():
			continue
		var back = v.get("back")
		if back is Dictionary:
			var bitem: Array = parse_items([[back.get("item", ""), maxi(1, int(back.get("n", 0)))]])
			if int(back.get("uid", -1)) >= 0 and not bitem.is_empty():
				p["back"] = {"uid": int(back["uid"]), "item": int(bitem[0][0]), "n": int(bitem[0][1]),
						"fish": clampi(int(back.get("fish", 0)), 0, Balance.MAIL_TILL)}
		out.append(p)
	return out


## Посылки, пришедшие в этот мир, — соседу (KeeperPost.receive_parcel). Соседа в мире нет — их
## некому принять: в журнал, и всё (заказов от такого мира и не бывает). Принял — мир сразу
## записывается: файл посылки уже стёрт, и упади служба до рассвета, посылка пропала бы.
## Заказ был с обменом (#1078) — сосед тут же расплачивается (KeeperPost.send_back). Расплата
## соседа другого мира (to_uid) — в почтовый ящик игрока этого мира (Mail.receive_back).
static func deliver_parcels() -> void:
	var got: int = 0
	for p in take_parcels():
		if p.has("to_uid"):
			Mail.receive_back(int(p["to_uid"]), String(p["name"]), p["items"], int(p["fish"]))
			got += 1
			print("СОЗВЕЗДИЕ: расплата из мира «%s» — в почтовый ящик игрока %d" % [String(p["name"]), int(p["to_uid"])])
			continue
		var post: KeeperPost = World.keeper_post()
		if post != null and is_instance_valid(post) and not post.rules().is_empty():
			post.receive_parcel(String(p["name"]), String(p["nick"]), p["items"])
			if p.has("back"):
				post.send_back(String(p["from"]), String(p["name"]), p["back"])
			got += 1
			print("СОЗВЕЗДИЕ: посылка почтой из мира «%s» — соседу" % String(p["name"]))
		else:
			print("СОЗВЕЗДИЕ: посылка почтой из мира «%s» — принять некому" % String(p["name"]))
			# Заказ был с обменом, а расплатиться излишком некому — хозяину той почты уходят рыбки.
			if p.has("back"):
				send_back(String(p["from"]), int(p["back"]["uid"]), [], int(p["back"]["fish"]))
	if got > 0:
		save_world("посылка почтой пришла")   # i18n: нет — повод для журнала сервера


# ------------------------------------------------------------------ ТРЮМ КОТОЛЁТА (этап К5б)
# Груз игрока летит своей записью: cargo/<мир прилёта>/<uid>+<мир отлёта>+<время>.json —
# {uid, from, name, nick, items, t}. Пишется через «.part» и переименование: читатель не застанет
# файл недописанным. Забирает запись тот, кто первым её «застолбил» — переименовал в
# «….json.<мир>.take» (мир прилёта) или «….json.<мир>.back» (возврат в мир отлёта): одну запись
# двоим не взять. Застолбленная стирается, когда груз лёг в трюм и мир записан; упала служба
# раньше — своя застолбленная запись подберётся при следующем запуске.

## Груз ждёт мир прилёта не дольше стольких секунд: мира нет в созвездии или его карточка не
## обновлялась столько же — груз возвращается в трюм мира отлёта.
const CARGO_RETURN: float = 12.0 * 3600.0
## Возвраты проверяются не чаще раза в столько секунд: чужие папки читать часто незачем.
const RECLAIM_EVERY: float = 60.0
## Записей в папке одного мира не больше: служба давно не забирает — груз не шлём.
const CARGO_MAX: int = 64
## Стопка груза: не больше стольких штук в строке записи.
const CARGO_COUNT_MAX: int = 999

var _reclaim_t: float = 0.0


## Груз игрока uid улетел в мир dest: items — [[предмет, сколько], …]. false — не вышло: созвездия
## нет, папка получателя переполнена, нет прав на папку.
static func send_cargo(dest: String, uid: int, nick: String, items: Array) -> bool:
	var to: String = slug(dest)
	if dir == "" or id == "" or to == "" or to == id or uid == 0 or items.is_empty():
		return false
	var folder: String = dir + "cargo/%s/" % to
	DirAccess.make_dir_recursive_absolute(_os(folder))
	var d: DirAccess = DirAccess.open(folder)
	if d == null or d.get_files().size() >= CARGO_MAX:
		return false
	var rows: Array = []
	var keys: Array = IDs.I.keys()
	for e in items:
		if int(e[0]) > IDs.I.NONE and int(e[0]) < keys.size() and int(e[1]) > 0:
			var row: Array = [String(keys[int(e[0])]), clampi(int(e[1]), 1, CARGO_COUNT_MAX)]
			if (e as Array).size() > 2 and int(e[2]) > 0:
				row.append(int(e[2]))   # семечко помнит дерево (#955) — память летит с ним
			rows.append(row)
	if rows.is_empty():
		return false
	# «+» в имени мира не бывает (slug): по нему возврат узнаёт свой груз, не читая файл.
	var fn: String = "%d+%s+%d.json" % [uid, id, Time.get_ticks_usec()]
	var f: FileAccess = FileAccess.open(folder + fn + ".part", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"uid": uid, "from": id, "name": title(), "nick": nick.strip_edges().left(Chronicle.NICK_MAX),
			"items": rows, "t": Time.get_unix_time_from_system()}))
	f.close()
	return d.rename(fn + ".part", fn) == OK


## Груз из файла path: {uid, from, name, nick, items, t, path} или {} — не груз (кривой текст).
static func read_cargo(path: String) -> Dictionary:
	var v = _json(FileAccess.get_file_as_string(path))
	if not (v is Dictionary) or int(v.get("uid", 0)) == 0:
		return {}
	var items: Array = []
	var keys: Array = IDs.I.keys()
	if v.get("items") is Array:
		for row in v["items"]:
			if not (row is Array) or (row as Array).size() < 2 or (row as Array).size() > 3:
				continue
			var item: int = keys.find(String(row[0]))
			if WorldHold.why_alien(item) == "":
				var memory: int = Plant.seed_memory(item, int(row[2])) if (row as Array).size() == 3 else 0
				items.append([item, clampi(int(row[1]), 1, CARGO_COUNT_MAX)] if memory == 0
						else [item, clampi(int(row[1]), 1, CARGO_COUNT_MAX), memory])
	var from: String = slug(String(v.get("from", "")))
	var nm: String = String(v.get("name", "")).strip_edges().left(40)
	return {"uid": int(v["uid"]), "from": from, "name": nm if nm != "" else from,
			"nick": String(v.get("nick", "")).strip_edges().left(Chronicle.NICK_MAX), "items": items,
			"t": float(v.get("t", 0.0)), "path": path}


## Застолбить запись: переименовать fn в папке folder с хвостом tail. "" — не вышло (её уже взял
## другой), иначе — путь застолбленной записи.
static func _claim(folder: String, fn: String, tail: String) -> String:
	var d: DirAccess = DirAccess.open(folder)
	if d == null or d.rename(fn, fn + tail) != OK:
		return ""
	return folder + fn + tail


## Забрать грузы, прилетевшие в этот мир: [{uid, from, name, nick, items, t, path}]. Записи
## застолблены; стереть их — done_cargo, когда груз лёг в трюм и мир записан.
static func take_cargo() -> Array:
	var out: Array = []
	if dir == "" or id == "":
		return out
	var folder: String = dir + "cargo/%s/" % id
	var d: DirAccess = DirAccess.open(folder)
	if d == null:
		return out
	var tail: String = ".%s.take" % id
	var now: float = Time.get_unix_time_from_system()
	for fn in d.get_files():
		var path: String = ""
		if fn.ends_with(".json"):
			path = _claim(folder, fn, tail)
		elif fn.ends_with(tail):
			path = folder + fn   # своя запись, не дописанная до сбоя службы
		if path == "":
			continue
		var c: Dictionary = read_cargo(path)
		if c.is_empty():
			# Кривая запись: подождёт (её могли дописывать), совсем старая — прочь.
			if now - float(FileAccess.get_modified_time(path)) > CARGO_RETURN:
				DirAccess.remove_absolute(_os(path))
			continue
		out.append(c)
	return out


## Грузы этого мира, которые не забрал мир прилёта: его нет в созвездии или его карточка не
## обновлялась CARGO_RETURN секунд, а груз лежит дольше CARGO_RETURN, — вернуть в трюм мира
## отлёта. Возвращает то же, что take_cargo.
static func reclaim_cargo() -> Array:
	var out: Array = []
	if dir == "" or id == "":
		return out
	var root: DirAccess = DirAccess.open(dir + "cargo")
	if root == null:
		return out
	var now: float = Time.get_unix_time_from_system()
	var tail: String = ".%s.back" % id
	for sub in root.get_directories():
		if sub == id:
			continue
		var folder: String = dir + "cargo/%s/" % sub
		var card_path: String = dir + "worlds/%s.json" % sub
		var card: Dictionary = parse_card(FileAccess.get_file_as_string(card_path), sub) if FileAccess.file_exists(card_path) else {}
		var alive: bool = not card.is_empty() and now - float(card["t"]) < CARGO_RETURN
		var d: DirAccess = DirAccess.open(folder)
		if d == null:
			continue
		for fn in d.get_files():
			var path: String = ""
			if fn.ends_with(tail):
				path = folder + fn   # свой возврат, не дописанный до сбоя службы
			elif fn.ends_with(".json") and not alive and fn.get_slice("+", 1) == id:
				var c0: Dictionary = read_cargo(folder + fn)
				if c0.is_empty() or String(c0["from"]) != id or now - float(c0["t"]) < CARGO_RETURN:
					continue
				path = _claim(folder, fn, tail)
			if path == "":
				continue
			var c: Dictionary = read_cargo(path)
			if not c.is_empty():
				out.append(c)
	return out


## Груз лёг в трюм и мир записан — стереть застолблённые записи.
static func done_cargo(list: Array) -> void:
	for c in list:
		DirAccess.remove_absolute(_os(String(c["path"])))


## Грузы, прилетевшие в этот мир или вернувшиеся в него, — в трюм их хозяев (WorldHold.receive);
## мир сразу записывается, потом записи стираются. Хозяин в мире — ему сразу сказано.
static func deliver_cargo(with_returns: bool) -> int:
	var v = Game.voyage
	if v == null:
		return 0
	var got: Array = take_cargo()
	var back: Array = reclaim_cargo() if with_returns else []
	if got.is_empty() and back.is_empty():
		return 0
	for c in got:
		v.hold.receive(int(c["uid"]), c["items"])
		print("СОЗВЕЗДИЕ: груз из мира «%s» — в трюм игрока %d" % [String(c["name"]), int(c["uid"])])
	for c2 in back:
		v.hold.receive(int(c2["uid"]), c2["items"])
		print("СОЗВЕЗДИЕ: груз не забрали — вернулся в трюм игрока %d" % int(c2["uid"]))
	save_world("груз котолёта пришёл")   # i18n: нет — повод для журнала сервера
	done_cargo(got)
	done_cargo(back)
	for p in Game.players:
		if p != null and is_instance_valid(p) and not bool(p.get("server_ghost")):
			v.hold.tell_news(p)
	v.changed.emit()
	return got.size() + back.size()


## Записать мир сейчас (автосохранение выделенного сервера, NetCoop.save_now): вещи между
## мирами ушли или пришли. Мир пишется на рассвете, а почта улетает чуть позже — упади служба
## до следующего рассвета, посылка ушла бы, а вещи вернулись бы в сундук: дубль. Вне сервера
## (одиночная игра, глава) — ничего. true — записано.
static func save_world(why: String) -> bool:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var scene: Node = tree.current_scene if tree != null else null
	var coop: NetCoop = scene.get("net_coop") as NetCoop if scene != null else null
	return coop != null and coop.save_now(why)


## Стереть папку созвездия — для тестов.
static func wipe() -> void:
	if dir == "":
		return
	for box in ["parcels", "cargo"]:
		var parcels: DirAccess = DirAccess.open(dir + box)
		if parcels != null:
			for sub in parcels.get_directories():
				var pd: DirAccess = DirAccess.open(dir + box + "/" + sub)
				if pd != null:
					for fn in pd.get_files():
						pd.remove(fn)
				DirAccess.remove_absolute(_os(dir + box + "/" + sub))
	for sub in ["worlds/", "flights/", ""]:
		var d: DirAccess = DirAccess.open(dir + sub)
		if d == null:
			continue
		for fn in d.get_files():
			d.remove(fn)
	for sub in ["worlds", "flights", "parcels", "cargo"]:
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
		deliver_parcels()
		_reclaim_t -= INTAKE_EVERY
		deliver_cargo(_reclaim_t <= 0.0)
		if _reclaim_t <= 0.0:
			_reclaim_t = RECLAIM_EVERY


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
## true — прилетел из соседнего мира, и всем уже сказано, кто и откуда.
static func greet(p) -> bool:
	if not active() or p == null or not is_instance_valid(p):
		return false
	var uid: int = int(p.get("net_uid"))
	if uid == 0:
		return false
	if not arrivals.has(uid):
		intake()
	if not arrivals.has(uid):
		_hold_news(p)
		return false
	var from: String = String(arrivals[uid]["from"])
	arrivals.erase(uid)
	var v = Game.voyage
	if v != null and v.rocket != null and is_instance_valid(v.rocket):
		p.global_position = v.rocket.door_pos() + Vector2(0.0, 4.0)
		p.vel = Vector2.ZERO
	p.invuln = maxf(float(p.invuln), 3.0)
	var c: Dictionary = neighbor(from)
	var nick: String = String(p.nick) if String(p.nick) != "" else "Котик"   # i18n: нет — имя в записи хроники: данные, как ник
	# Строку видят все в мире, у каждого свой язык: шаблон и подстановки переводит получатель
	# (Tr.pack, этап Л3б). Ник и название мира — как есть; героя без ника — слово каталога.
	var who: String = String(p.nick) if String(p.nick) != "" else Tr.word("Котик")
	NetCoop.team_notify(Tr.pack("Гость из мира «{world}»: {who}!", {"who": who, "world": String(c.get("name", from))}),
			Color(0.7, 0.95, 1.0))
	Chronicle.note("in", nick, String(c.get("name", from)))   # хроника мира: рейс сюда
	_hold_news(p)
	return true


## Вошедшему: груз в трюме ждёт его (прилетел или вернулся, пока игрока не было).
static func _hold_news(p) -> void:
	if Game.voyage != null:
		Game.voyage.hold.tell_news(p)
