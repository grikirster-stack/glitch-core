class_name SaveHistory
extends RefCounted
## История мира (#749): копии игры рядом с её основным файлом. По ним мир возвращают назад:
## меню «Загрузить» → «Автосохранения».
##
## Запись истории — тот же файл мира, что уходит другу (SaveFiles.pack_bundle: основной слот и миры
## биомов, куда летал котолёт), только лежит в папке игры: user://auto_<слот>.<ключ>.gcpk.
## Мир возвращается целиком. Вернуть один основной файл, а миры биомов оставить из «будущего»,
## значило бы раздвоить вещи, которые герой возил с собой.
## Ключ — вид записи и смена:
##   d<смена> — рассвет этой смены (автосохранение одиночной игры, UI._on_dawn_save);
##   e<смена> — каким мир был, когда в него вошли из меню (одна на мир);
##   u<смена> — что лежало в слоте перед возвратом к записи (одна на мир): возврат отменяется.
## Рассветы прореживаются (thin): RECENT последних подряд и ещё SPARSE из тех, чья смена
## делится на STEP. Смена идёт четыре минуты: «пять последних» кончались бы через двадцать
## минут, а ошибку замечают позже.
## Сетевая игра и выделенный сервер истории не ведут: мир вселенной пишут процессы биомов.
## В списке сохранений записей нет (SaveFiles.slots смотрит только save_*.sav). Тестовый прогон
## (TestEnv) видит и пишет только файлы своего процесса.

const PREFIX: String = "auto_"
const EXT: String = "gcpk"
const DAWN: String = "d"
const ENTRY: String = "e"
const UNDO: String = "u"
## Сколько последних рассветов хранить подряд.
const RECENT: int = 3
## Из рассветов постарше остаются те, чья смена делится на STEP, — SPARSE самых свежих.
const STEP: int = 5
const SPARSE: int = 3


## Файл записи. В тестовом прогоне — с суффиксом процесса, как у слотов (SaveFiles.path_for).
static func path_for(slot: String, key: String) -> String:
	return "user://%s%s.%s%s.%s" % [PREFIX, slot, key, TestEnv.suffix(), EXT]


## Ключ записи вида kind на смену day.
static func key_for(kind: String, day: int) -> String:
	return "%s%d" % [kind, maxi(day, 0)]


## Вид записи по ключу ("" — это не ключ).
static func kind_of(key: String) -> String:
	var kind: String = key.left(1)
	var tail: String = key.substr(1)
	if not [DAWN, ENTRY, UNDO].has(kind) or not tail.is_valid_int() or tail != str(int(tail)) or int(tail) < 0:
		return ""
	return kind


## Смена записи по ключу.
static func day_of(key: String) -> int:
	return int(key.substr(1)) if kind_of(key) != "" else 0


## Ключи записей слота, без порядка. Читается только каталог — меню зовёт на каждый выбор.
static func keys(slot: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null or slot == "":
		return out
	var head: String = "%s%s." % [PREFIX, slot]
	var tail: String = "%s.%s" % [TestEnv.suffix(), EXT]
	for f in dir.get_files():
		if f.begins_with(head) and f.ends_with(tail):
			# Чужой тестовый файл у игрока даёт «ключ» с меткой процесса — kind_of его не знает.
			var key: String = f.substr(head.length(), f.length() - head.length() - tail.length())
			if kind_of(key) != "":
				out.append(key)
	return out


static func count(slot: String) -> int:
	return keys(slot).size()


## Запись целиком: {ok, error, slot, key, kind, day, time, main, parks}. time — когда было
## записано это состояние мира (unix): у рассвета — сам рассвет, у «входа» и «до возврата» —
## время файла, с которого снята копия.
static func read(slot: String, key: String) -> Dictionary:
	var out: Dictionary = {"ok": false, "error": "", "slot": slot, "key": key, "kind": kind_of(key),
			"day": day_of(key), "time": 0, "main": PackedByteArray(), "parks": {}}
	var path: String = path_for(slot, key)
	if out["kind"] == "" or not FileAccess.file_exists(path):
		out["error"] = "записи нет"   # i18n: таблица — причину переводит меню
		return out
	out["time"] = int(FileAccess.get_modified_time(path))
	var body: Dictionary = SaveFiles.unpack_bundle(FileAccess.get_file_as_bytes(path))
	if body.has("error"):
		out["error"] = String(body["error"])
		return out
	out["main"] = body["main"]
	out["parks"] = body["parks"]
	if int(body.get("at", 0)) > 0:
		out["time"] = int(body["at"])
	out["ok"] = true
	return out


## Записи слота для меню, новые сверху: {copy: true, slot, key, kind, day, time, ok, error,
## seed, title}. Каждая читается и распаковывается — зовётся для одного выбранного мира.
static func list(slot: String) -> Array:
	var out: Array = []
	for key in keys(slot):
		var e: Dictionary = read(slot, key)
		var info: Dictionary = {"copy": true, "slot": slot, "key": key, "kind": e["kind"], "day": e["day"],
				"time": e["time"], "ok": false, "error": String(e["error"]), "seed": 0, "title": ""}
		if bool(e["ok"]):
			var world: Dictionary = SaveFiles.peek(e["main"])
			info["ok"] = bool(world["ok"])
			info["error"] = String(world["error"])
			if bool(world["ok"]):
				info["seed"] = int(world["seed"])
				info["title"] = String(world["title"])
				info["day"] = int(world["day"])
		out.append(info)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if int(a["time"]) != int(b["time"]):
				return int(a["time"]) > int(b["time"])
			if int(a["day"]) != int(b["day"]):
				return int(a["day"]) > int(b["day"])
			return String(a["key"]) < String(b["key"]))
	return out


## Положить запись: основной файл слота и миры биомов, как они лежат на диске, под ключом
## вида kind и смены day. Запись с тем же ключом заменяется. main — байты основного файла,
## если они на руках (только что записаны): тогда файл не перечитывается. false — слота
## нет или файл не записать (SaveFiles.last_error не трогаем: рассвет сам уже записан).
static func keep(slot: String, kind: String, day: int, main: PackedByteArray = PackedByteArray()) -> bool:
	var key: String = key_for(kind, day)
	if kind_of(key) == "" or slot == "":
		return false
	var at: int = int(Time.get_unix_time_from_system())
	if main.is_empty():
		var main_path: String = SaveFiles.path_for(slot)
		if not FileAccess.file_exists(main_path):
			return false
		main = FileAccess.get_file_as_bytes(main_path)
		at = int(FileAccess.get_modified_time(main_path))
	if main.is_empty():
		return false
	var parks: Dictionary = {}
	for b in SaveFiles.park_biomes(slot):
		parks[b] = FileAccess.get_file_as_bytes(SaveFiles.path_for("%s@%s" % [slot, b]))
	var bytes: PackedByteArray = SaveFiles.pack_bundle("", main, parks, {"at": at, "day": maxi(day, 0), "kind": kind})
	return _write(path_for(slot, key), bytes)


## Рассвет смены day: запись и уборка лишних рассветов. main — байты, которые рассвет
## только что записал в слот (Save.write_game): перечитывать их с диска — долго.
static func keep_dawn(slot: String, day: int, main: PackedByteArray = PackedByteArray()) -> bool:
	if not keep(slot, DAWN, day, main):
		return false
	thin(slot)
	return true


## Мир открывают из меню: запомнить, каким он лежал. Запись «вход» одна на мир: прежняя
## убирается. Если такое же состояние в истории уже есть (вошли сразу после рассвета или
## вернулись к записи), новая не нужна; а если это сама запись «вход» — она и остаётся.
## true — запись положена.
static func keep_entry(slot: String, day: int) -> bool:
	var main: PackedByteArray = _slot_bytes(slot)
	if main.is_empty():
		return false
	for key in keys(slot):
		if kind_of(key) == ENTRY:
			var e: Dictionary = read(slot, key)
			if bool(e["ok"]) and e["main"] == main:
				return false
	_drop_kind(slot, ENTRY)
	if has_state(slot, main):
		return false
	return keep(slot, ENTRY, day)


## Есть ли в истории слота запись с таким основным файлом (байт в байт).
static func has_state(slot: String, main: PackedByteArray) -> bool:
	for key in keys(slot):
		var e: Dictionary = read(slot, key)
		if bool(e["ok"]) and e["main"] == main:
			return true
	return false


## Какие рассветы оставить. days — смены записей от новой к старой (по времени записи).
static func thinned(days: Array) -> Array:
	var kept: Array = []
	var sparse: int = 0
	for i in days.size():
		var d: int = int(days[i])
		if i < RECENT:
			kept.append(d)
		elif d % STEP == 0 and sparse < SPARSE:
			kept.append(d)
			sparse += 1
	return kept


## Убрать лишние рассветы слота (thinned). Порядок — по времени файла, а не по смене: после
## возврата назад новые рассветы моложе прежних с большей сменой, и убирать надо прежние.
## Итог — сколько записей убрано.
static func thin(slot: String) -> int:
	var dawns: Array = []
	for key in keys(slot):
		if kind_of(key) == DAWN:
			dawns.append([int(FileAccess.get_modified_time(path_for(slot, key))), day_of(key)])
	dawns.sort_custom(func(a: Array, b: Array) -> bool:
			if int(a[0]) != int(b[0]):
				return int(a[0]) > int(b[0])
			return int(a[1]) > int(b[1]))
	var days: Array = []
	for e in dawns:
		days.append(int(e[1]))
	var kept: Array = thinned(days)
	var gone: int = 0
	for d in days:
		if not kept.has(d):
			remove(slot, key_for(DAWN, int(d)))
			gone += 1
	return gone


## Вернуть мир к записи: основной файл и миры биомов слота — из неё. То, что лежало в слоте,
## перед этим остаётся записью «до возврата», если такого состояния в истории ещё нет: возврат
## можно отменить. Итог — {ok, error}.
static func restore(slot: String, key: String) -> Dictionary:
	var res: Dictionary = {"ok": false, "error": ""}
	var e: Dictionary = read(slot, key)
	if not bool(e["ok"]):
		res["error"] = String(e["error"])
		return res
	var main: PackedByteArray = e["main"]
	var why: String = SaveFiles.world_error(main)
	if why != "":
		res["error"] = why
		return res
	var now: PackedByteArray = _slot_bytes(slot)
	if not now.is_empty() and now != main and not has_state(slot, now):
		_drop_kind(slot, UNDO)
		keep(slot, UNDO, int(SaveFiles.peek(now)["day"]))
	var err0: String = SaveFiles.last_error
	if not SaveFiles._write_slot(slot, main):
		res["error"] = SaveFiles.last_error
		SaveFiles.last_error = err0
		return res
	var parks: Dictionary = e["parks"]
	for b in SaveFiles.park_biomes(slot):
		if not parks.has(b):
			SaveFiles.remove("%s@%s" % [slot, b])
	for b in parks:
		if not SaveFiles._write_slot("%s@%s" % [slot, b], parks[b]):
			res["error"] = SaveFiles.last_error
			SaveFiles.last_error = err0
			return res
	SaveFiles.last_error = err0
	res["ok"] = true
	return res


static func remove(slot: String, key: String) -> void:
	var dir: DirAccess = DirAccess.open("user://")
	var name: String = path_for(slot, key).get_file()
	if dir != null and dir.file_exists(name):
		dir.remove(name)


## Убрать всю историю слота.
static func clear(slot: String) -> void:
	for key in keys(slot):
		remove(slot, key)


## История слота from — слоту to (мир переименован). Прежняя история to убирается.
static func move(from: String, to: String) -> void:
	if from == to:
		return
	clear(to)
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return
	for key in keys(from):
		dir.rename(path_for(from, key).get_file(), path_for(to, key).get_file())


## История слота from — ещё и слоту to («Сохранить как…»: названный мир помнит своё прошлое).
static func copy(from: String, to: String) -> void:
	if from == to:
		return
	clear(to)
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return
	for key in keys(from):
		dir.copy(path_for(from, key), path_for(to, key))


static func _slot_bytes(slot: String) -> PackedByteArray:
	var path: String = SaveFiles.path_for(slot)
	return FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()


static func _drop_kind(slot: String, kind: String) -> void:
	for key in keys(slot):
		if kind_of(key) == kind:
			remove(slot, key)


## Байты — в файл: через временный и переименование, как слот (SaveFiles._write_slot).
static func _write(path: String, bytes: PackedByteArray) -> bool:
	var tmp: String = path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return false
	if dir.rename(tmp.get_file(), path.get_file()) != OK:
		dir.remove(tmp.get_file())
		return false
	return true
