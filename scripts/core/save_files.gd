class_name SaveFiles
extends RefCounted
## Сохранения как файлы: слоты на диске, байты файла, список для меню, названия, файл мира для
## друга, избранное. Ни мира, ни героя, ни построек здесь нет — поэтому меню показывает список
## сохранений, не собирая скрипты самой игры (быстрый старт, #1516).
## Собирает забег в словарь и кладёт словарь обратно в мир Save — наследник этого класса: Save.slot,
## Save.decode и всё остальное отсюда видно и через него. Меню и прочее, что живёт до игры, зовёт
## SaveFiles напрямую — одно упоминание Save тянет за собой весь мир.
##
## Чужую игру запись не стирает (#749): новая игра уводит прежнюю из своего слота в
## названный (keep_previous). Прошлое мира — рассветы и «как было при входе» — хранит
## SaveHistory: к записи можно вернуться из меню «Загрузить» → «Автосохранения».
##
## Файл: «GCSV», версия формата (u32), размер несжатых данных (u32), дальше
## var_to_bytes(словарь), сжатый ZSTD. Объекты в словарь не попадают:
## bytes_to_var их и не декодирует — чужой файл не выполнит код.

## Версия формата. Поднимать, когда старый файл уже нельзя прочитать как есть.
## 2 — сетевая игра (ADR-002 § 4.9, MP-I #94): у хоста ещё session и players по uid;
## раздел player остался, поэтому версия 1 читается как раньше (одиночная).
## Фабрика снята внутри версии 2 (#170): конверсия по предметам и типам машин,
## номер тогда не поднимали — иначе сломалась бы проверка «версия 2».
## 3 — обшивка (#312): x и y по u16. В версии 2 они были по байту, мир 640×180
## это режет (300 → 44). Старый файл читаем старым шагом, новый из тех байтов — нет.
const VERSION: int = 3
const MAGIC: String = "GCSV"
const HEADER_SIZE: int = 12

## Основной слот: сюда пишет игра без названия (F5, «Сохранить и выйти в меню»).
const DEFAULT_SLOT: String = "1"
## Слот клавиш F5/F9. Сценарии и тесты подменяют его, чтобы не трогать сохранение игрока.
static var slot: String = DEFAULT_SLOT
## Название текущей игры ("" — без названия): пишется в файл и читается из него.
## «Сохранить как…» (save_as) кладёт игру в свой слот — см. раздел «Названия и обмен».
static var title: String = ""
## Слот, в который эта игра ещё не писала ("" — пишем в свой): там может лежать другая
## игра. Первая запись сначала уводит её в названный слот (_claim), а не стирает.
static var _unclaimed: String = ""
## Название мира, который keep_previous только что увёл из-под новой игры ("" — не
## уводил). Читает и гасит UI: игроку говорят, где теперь его прежний мир.
static var kept_title: String = ""
## Последняя операция: сколько байт было до сжатия и почему не вышло ("" — вышло).
static var last_raw_size: int = 0
static var last_error: String = ""


## Файл слота. В тестовом прогоне (TestEnv, #132) — с суффиксом процесса:
## save_<слот>~t<pid>.sav — параллельные прогоны не делят файлы, сохранения игрока
## тесты не трогают.
static func path_for(s: String) -> String:
	return "user://save_%s%s.sav" % [s, TestEnv.suffix()]


static func exists(s: String = slot) -> bool:
	return FileAccess.file_exists(path_for(s))


# ------------------------------------------------------------------ ФАЙЛ

## Словарь → байты файла (заголовок + сжатые данные).
static func encode(d: Dictionary) -> PackedByteArray:
	var raw: PackedByteArray = var_to_bytes(d)
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out: PackedByteArray = MAGIC.to_ascii_buffer()
	out.resize(HEADER_SIZE)
	out.encode_u32(4, VERSION)
	out.encode_u32(8, raw.size())
	out.append_array(packed)
	last_raw_size = raw.size()
	return out


## Байты файла → словарь ({} — файл не наш или повреждён, last_error — почему).
static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < HEADER_SIZE or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		last_error = "это не файл сохранения"   # i18n: таблица
		return {}
	var ver: int = bytes.decode_u32(4)
	if ver > VERSION:
		last_error = Tr.s("файл новее игры (версия %d)") % ver
		return {}
	var raw_size: int = bytes.decode_u32(8)
	var raw: PackedByteArray = bytes.slice(HEADER_SIZE).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		last_error = "файл повреждён"   # i18n: таблица
		return {}
	var v = bytes_to_var(raw)
	if not (v is Dictionary):
		last_error = "файл повреждён"   # i18n: таблица
		return {}
	return v


## Какой мир лежит в слоте s — не загружая его: {"seed": сид, "village_mode": где деревня
## (World.V_*; −1 — файл старше записи о ней)}. {} — слота нет или файл не читается. Хост,
## который сразу поднимет мир из этого слота, строит мир этого сида — и apply() не строит его
## второй раз (main._boot_save_world). Причину последней ошибки не трогает.
static func peek_world(s: String) -> Dictionary:
	var path: String = path_for(s)
	if not FileAccess.file_exists(path):
		return {}
	var err0: String = last_error
	var d: Dictionary = decode(FileAccess.get_file_as_bytes(path))
	last_error = err0
	if d.is_empty() or not d.has("seed"):
		return {}
	var wd = d.get("world", {})
	return {"seed": int(d["seed"]), "village_mode": int((wd as Dictionary).get("village_mode", -1)) if wd is Dictionary else -1}


## Эта игра впервые пишет в слот s — свой основной или мир биома при нём, — а в основном
## лежит другая игра (новая игра после безымянной; сетевое сохранение, открытое в
## одиночной): прежний мир уходит в названный слот, а не стирается.
static func _claim(s: String) -> void:
	if _unclaimed == "" or (s != _unclaimed and not s.begins_with(_unclaimed + "@")):
		return
	var mine: String = _unclaimed
	_unclaimed = ""
	var kept: String = keep_previous(mine)
	if kept != "":
		# Игроку называют мир так, как он подписан в «Загрузить». У мира, который звался сам
		# (мир дня прошлого захода, enter_named), название лежит в файле и переехало с ним.
		kept_title = String(slot_info(kept)["title"])


## Байты — в файл слота: через временный файл и переименование.
static func _write_slot(s: String, bytes: PackedByteArray) -> bool:
	var path: String = path_for(s)
	var tmp: String = path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		last_error = Tr.s("не открыть %s: %s") % [tmp, error_string(FileAccess.get_open_error())]
		return false
	f.store_buffer(bytes)
	f.close()
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		last_error = "нет доступа к user://"   # i18n: таблица
		return false
	# Прежний файл заранее не стираем: rename подменяет его сам (в Linux — одним шагом),
	# и обрыв питания между «стёр» и «переименовал» не оставляет сервер без сохранения.
	if dir.rename(tmp.get_file(), path.get_file()) != OK:
		last_error = Tr.s("не переименовать %s") % tmp
		return false
	return true


# ------------------------------------------------------------------ МИРЫ БИОМОВ И УБОРКА
## Мир, из которого улетели, ждёт в слоте «<слот>@<биом>» (Voyage.park_slot). В списке
## «Загрузить» такие слоты не видны: это часть одной игры, а не отдельные забеги.

## Прочитать мир биома из слота. {} — нет файла, битый или от другой игры (сид дома).
static func read_park(s: String, home_seed: int) -> Dictionary:
	if not FileAccess.file_exists(path_for(s)):
		return {}
	var d: Dictionary = decode(FileAccess.get_file_as_bytes(path_for(s)))
	if d.is_empty():
		return {}
	var v = d.get("voyage", {})
	if not (v is Dictionary) or int(v.get("home_seed", -1)) != home_seed:
		return {}
	return d


## Отложить файл слота: save_<слот>.sav → save_<слот>.sav.<время>.bak. Слот освобождается,
## файл остаётся на диске (в списке сохранений не виден). Итог — новый путь или "".
static func set_aside(s: String) -> String:
	var dir: DirAccess = DirAccess.open("user://")
	var name: String = path_for(s).get_file()
	if dir == null or not dir.file_exists(name):
		return ""
	var kept: String = "%s.%d.bak" % [name, int(Time.get_unix_time_from_system())]
	if dir.rename(name, kept) != OK:
		return ""
	return ProjectSettings.globalize_path("user://" + kept)


## Удалить файл слота и историю мира при нём (тесты и сценарии убирают за собой). Миры
## биомов — отдельные слоты «<слот>@<биом>»; мир целиком удаляет delete_world.
static func remove(s: String) -> void:
	var dir: DirAccess = DirAccess.open("user://")
	if dir != null and dir.file_exists(path_for(s).get_file()):
		dir.remove(path_for(s).get_file())
	if not s.contains("@"):
		SaveHistory.clear(s)


## Слот автосохранения сетевой игры: mp_<имя игры>_auto (в имени — буквы и цифры).
static func net_auto_slot(session_name: String) -> String:
	return "mp_%s_auto" % _file_name(session_name)


## Текст для имени файла: буквы (латиница, кириллица) и цифры как есть, остальное — «_».
static func _file_name(text: String) -> String:
	var s: String = ""
	for i in text.length():
		var c: String = text[i]
		var u: int = c.unicode_at(0)
		var alnum: bool = (u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) \
				or (u >= 0x61 and u <= 0x7A) or (u >= 0x410 and u <= 0x44F) or u == 0x401 or u == 0x451
		s += c if alnum else "_"
	return s


# ------------------------------------------------------------------ СПИСОК ДЛЯ МЕНЮ (#132)
## «Загрузить» в меню (одиночная игра и «Создать игру»): какие слоты есть и что в них.
## Слоты — по файлам user://save_*.sav; в тестовом прогоне видны только файлы этого
## процесса (TestEnv), в игре тестовые файлы не видны.

## Слоты на диске, без чтения файлов (меню решает, серая ли кнопка).
static func slots() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return out
	var sfx: String = TestEnv.suffix()
	for f in dir.get_files():
		if not f.begins_with("save_") or not f.ends_with(".sav"):
			continue
		var s: String = f.substr(5, f.length() - 9)
		if sfx != "":
			if not s.ends_with(sfx):
				continue
			s = s.substr(0, s.length() - sfx.length())
		elif s.contains(TestEnv.MARK):
			continue
		# Миры биомов («1@snow») — часть игры, а не отдельное сохранение.
		if s != "" and not s.contains("@"):
			out.append(s)
	return out


## Что в слоте: {slot, time (unix, изменён), ok, error, seed, home_seed, day, net, name, title,
## nicks, players, creative, daily_key, daily_done}. Файл читается целиком (распаковка); ok =
## false — не наш или битый. daily_key и daily_done — задание дня этого мира и выполнено ли оно
## (ADR-023, § 7); у файла до заданий — "" и false.
## seed — сид мира, который лежит в файле; home_seed — номер мира, с которого игра началась:
## они расходятся, когда игру записали в другом краю (котолёт). Игроку показывают home_seed:
## это тот номер, по которому мир открывается заново. creative — сохранение мастерской
## (ADR-011): хост с него не поднять.
static func slot_info(s: String) -> Dictionary:
	var path: String = path_for(s)
	var info: Dictionary = {"slot": s, "time": FileAccess.get_modified_time(path), "ok": false,
			"error": "", "seed": 0, "biome": Biomes.MEADOW, "home_seed": 0, "day": 1, "net": false, "name": "", "title": "",
			"nicks": PackedStringArray(), "players": 1, "creative": false, "daily_key": "", "daily_done": false}
	info["title"] = slot_title(s)   # пока файл не назвал себя сам (мир, отложенный новой игрой)
	var err0: String = last_error   # список не портит причину последней операции F5/F9
	last_error = "сохранения нет"   # i18n: таблица
	var d: Dictionary = decode(FileAccess.get_file_as_bytes(path)) if FileAccess.file_exists(path) else {}
	var why: String = last_error if d.is_empty() else ""
	last_error = err0
	if why == "" and int(d.get("version", 0)) <= 0:
		why = "файл повреждён"   # i18n: таблица
	if why != "":
		info["error"] = why
		return info
	info["ok"] = true
	var named: String = clean_title(String(d.get("title", "")))
	if named != "":
		info["title"] = named
	info["seed"] = int(d.get("seed", 0))
	info["biome"] = String(d.get("biome", Biomes.MEADOW))   # край мира (мастерская показывает его в меню, #1523)
	var voy = d.get("voyage", {})
	info["home_seed"] = int(voy.get("home_seed", info["seed"])) if voy is Dictionary else int(info["seed"])
	var g = d.get("game", {})
	info["day"] = int(g.get("day_number", 1)) if g is Dictionary else 1
	info["creative"] = bool(g.get("creative", false)) if g is Dictionary else false   # мастерская (ADR-011)
	info["offline_friend_map"] = bool(g.get("offline_friend_map", false)) if g is Dictionary else false
	info["daily_key"] = String(g.get("daily_key", "")) if g is Dictionary else ""
	info["daily_done"] = bool(g.get("daily_done", false)) if g is Dictionary else false
	var pl = d.get("players")
	if pl is Dictionary and not (pl as Dictionary).is_empty():
		info["net"] = true
		var nicks: PackedStringArray = PackedStringArray()
		for uid in pl:
			var e = pl[uid]
			if e is Dictionary:
				nicks.append(String(e.get("nick", "?")))
		info["nicks"] = nicks
		info["players"] = (pl as Dictionary).size()
	var ses = d.get("session", {})
	if ses is Dictionary:
		info["name"] = String(ses.get("name", ""))
	return info


## Все сохранения для меню: избранные (fav — звёздочка, set_fav) первыми, дальше новые
## сверху.
static func list_saves() -> Array:
	var out: Array = []
	var marked: PackedStringArray = favs()
	for s in slots():
		var info: Dictionary = slot_info(s)
		info["fav"] = marked.has(s)
		out.append(info)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if bool(a["fav"]) != bool(b["fav"]):
				return bool(a["fav"])
			if int(a["time"]) != int(b["time"]):
				return int(a["time"]) > int(b["time"])
			return String(a["slot"]) < String(b["slot"]))
	return out


## «Продолжить» в меню (#119): самое новое (по времени файла) читаемое одиночное
## сохранение — {} если такого нет. Файлы читаются по одному от новых, пока не найдётся
## подходящий (обычно — один: слот F5, куда пишет и «Сохранить и выйти в меню»).
static func latest_single() -> Dictionary:
	var order: Array = []
	for s in slots():
		order.append([FileAccess.get_modified_time(path_for(s)), s])
	order.sort_custom(func(a: Array, b: Array) -> bool:
			if int(a[0]) != int(b[0]):
				return int(a[0]) > int(b[0])
			return String(a[1]) < String(b[1]))
	for e in order:
		var info: Dictionary = slot_info(String(e[1]))
		if bool(info["ok"]) and not bool(info["net"]):
			return info
	return {}


# ------------------------------------------------------------------ НАЗВАНИЯ И ОБМЕН
## «Сохранить как…» (пауза): игра пишется в свой слот «s_<название>» — новая игра его не
## затрёт, в списке «Загрузить» он подписан названием. Загрузили названное — F5 и
## «Сохранить и выйти в меню» пишут в него же (enter_slot).
## Файл мира для друга (.mursave, export_bundle): основной слот и миры биомов, куда летал
## котолёт, одним файлом. import_bundle кладёт его новым названным слотом и ничего своего
## не затирает; голый файл сохранения (.sav) тоже принимает.

## Слоты названных сохранений начинаются с этого.
const NAMED_PREFIX: String = "s_"
const TITLE_MAX: int = 24
const BUNDLE_MAGIC: String = "GCPK"
const BUNDLE_VERSION: int = 1
const BUNDLE_HEADER: int = 8
const BUNDLE_EXT: String = "mursave"
## Больше — не наш файл: мир с пятью биомами занимает около мегабайта.
const BUNDLE_MAX_BYTES: int = 64 * 1024 * 1024
## Название — на языке игрока в миг приёма (Tr.s): дальше это его название, как любое введённое.
const IMPORT_TITLE: String = "Мир друга"   # i18n: таблица


## Название, как его введут: без краёв, переводов строк и управляющих знаков, не длиннее TITLE_MAX.
static func clean_title(raw: String) -> String:
	var out: String = ""
	for i in raw.length():
		var u: int = raw.unicode_at(i)
		if u >= 32 and u != 127:
			out += raw[i]
	return out.strip_edges().substr(0, TITLE_MAX).strip_edges()


## Почему название не годится ("" — годится).
static func title_error(raw: String) -> String:
	var t: String = clean_title(raw)
	if t == "":
		return "введи название"   # i18n: таблица
	if _file_name(t).replace("_", "") == "":
		return "в названии нужны буквы или цифры"   # i18n: таблица
	return ""


## Слот названного сохранения: «Мой замок» → «s_Мой_замок».
static func title_slot(raw: String) -> String:
	return NAMED_PREFIX + _file_name(clean_title(raw))


## Игра начинается из слота s ("" — новая игра или сеть): названное сохранение дальше
## пишется в свой слот, всё остальное — в основной. Название придёт из файла (load_game).
static func enter_slot(s: String = "") -> void:
	if s.begins_with(NAMED_PREFIX):
		slot = s
	elif slot.begins_with(NAMED_PREFIX):
		slot = DEFAULT_SLOT
	title = ""
	# Игра пришла не из своего слота (новая; сетевое сохранение, открытое в одиночной): в
	# слоте может лежать другая игра — первая запись её не сотрёт (_claim).
	_unclaimed = "" if s == slot else slot


## Новая игра со своим названным слотом (мир дня, ADR-023): пишется в слот s под названием t
## с первого сохранения, основной слот не трогает. Лежит в слоте s другая игра — первая запись
## уведёт её в «Прежний мир», а не сотрёт (_claim).
static func enter_named(s: String, t: String) -> void:
	slot = s
	title = t
	_unclaimed = s


## Биомы, чьи миры ждут в слотах «<слот>@<биом>» (куда летал котолёт этой игры).
static func park_biomes(s: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return out
	var head: String = "save_%s@" % s
	var tail: String = "%s.sav" % TestEnv.suffix()
	for f in dir.get_files():
		if f.begins_with(head) and f.ends_with(tail):
			var b: String = f.substr(head.length(), f.length() - head.length() - tail.length())
			if Biomes.is_known(b):
				out.append(b)
	return out


## Имя файла мира для друга: «Мой_замок.mursave». Запись истории этого мира (copy_day —
## её смена) зовётся со сменой: «Мой_замок_день_12.mursave».
static func bundle_file_name(s: String, copy_day: int = -1) -> String:
	var info: Dictionary = slot_info(s)
	var base: String = _file_name(String(info.get("title", "")))
	var day: int = copy_day if copy_day >= 0 else int(info.get("day", 1))
	if base.replace("_", "") == "":
		# TRANSLATORS: имя файла мира для друга — без пробелов, слова через подчёркивание
		base = Tr.s("мир_%d_день_%d") % [int(info.get("seed", 0)), day]
	elif copy_day >= 0:
		# TRANSLATORS: имя файла мира для друга — без пробелов, слова через подчёркивание
		base = Tr.s("%s_день_%d") % [base, day]
	return "%s.%s" % [base, BUNDLE_EXT]


## Слот одним файлом: «GCPK», версия (u32), var_to_bytes({title, main, parks}). Пусто —
## слота нет или он не читается (last_error — почему).
static func export_bundle(s: String) -> PackedByteArray:
	var main: PackedByteArray = FileAccess.get_file_as_bytes(path_for(s)) if exists(s) else PackedByteArray()
	var d: Dictionary = decode(main)
	if d.is_empty():
		return PackedByteArray()
	var parks: Dictionary = {}
	for b in park_biomes(s):
		parks[b] = FileAccess.get_file_as_bytes(path_for("%s@%s" % [s, b]))
	last_error = ""
	return pack_bundle(clean_title(String(d.get("title", ""))), main, parks)


## Файл мира из частей: «GCPK», версия (u32), var_to_bytes({title, main, parks} и extra).
## extra — поля записи истории (SaveHistory); import_bundle их не читает.
static func pack_bundle(t: String, main: PackedByteArray, parks: Dictionary, extra: Dictionary = {}) -> PackedByteArray:
	var body: Dictionary = {"title": t, "main": main, "parks": parks}
	body.merge(extra)
	var out: PackedByteArray = BUNDLE_MAGIC.to_ascii_buffer()
	out.resize(BUNDLE_HEADER)
	out.encode_u32(4, BUNDLE_VERSION)
	out.append_array(var_to_bytes(body))
	return out


## Разобрать файл мира: {title, main, parks и прочие поля} или {error — почему нет}.
## Голый файл сохранения сюда не годится (его принимает import_bundle).
static func unpack_bundle(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() > BUNDLE_MAX_BYTES:
		return {"error": "файл слишком большой"}   # i18n: таблица
	if bytes.size() < BUNDLE_HEADER or bytes.slice(0, 4).get_string_from_ascii() != BUNDLE_MAGIC:
		return {"error": "это не файл мира"}   # i18n: таблица
	if bytes.decode_u32(4) > BUNDLE_VERSION:
		return {"error": "файл из более новой версии игры — обнови игру"}   # i18n: таблица
	var v = bytes_to_var(bytes.slice(BUNDLE_HEADER))   # объекты не декодируются
	if not (v is Dictionary) or not ((v as Dictionary).get("main") is PackedByteArray):
		return {"error": "файл повреждён"}   # i18n: таблица
	var body: Dictionary = v
	var parks: Dictionary = {}
	var p = body.get("parks", {})
	if p is Dictionary:
		for b in p:
			if Biomes.is_known(String(b)) and p[b] is PackedByteArray:
				parks[String(b)] = p[b]
	body["parks"] = parks
	body["title"] = clean_title(String(body.get("title", "")))
	body.erase("error")
	return body


## Принять файл мира: новый названный слот, свои сохранения целы. Название — из файла,
## иначе fallback (имя файла), иначе «Мир друга»; занято — «Название 2», «Название 3»…
## Итог: {ok, slot, title, error}.
static func import_bundle(bytes: PackedByteArray, fallback: String = "") -> Dictionary:
	var res: Dictionary = {"ok": false, "slot": "", "title": "", "error": ""}
	if bytes.size() > BUNDLE_MAX_BYTES:
		res["error"] = "файл слишком большой"   # i18n: таблица
		return res
	var main: PackedByteArray = bytes
	var parks: Dictionary = {}
	var t: String = ""
	if bytes.size() >= BUNDLE_HEADER and bytes.slice(0, 4).get_string_from_ascii() == BUNDLE_MAGIC:
		if bytes.decode_u32(4) > BUNDLE_VERSION:
			res["error"] = "файл из более новой версии игры — обнови игру"   # i18n: таблица
			return res
		var v = bytes_to_var(bytes.slice(BUNDLE_HEADER))   # объекты не декодируются
		if not (v is Dictionary) or not ((v as Dictionary).get("main") is PackedByteArray):
			res["error"] = "файл повреждён"   # i18n: таблица
			return res
		main = v["main"]
		t = clean_title(String(v.get("title", "")))
		var p = v.get("parks", {})
		if p is Dictionary:
			for b in p:
				if Biomes.is_known(String(b)) and p[b] is PackedByteArray:
					parks[String(b)] = p[b]
	var err0: String = last_error
	var d: Dictionary = decode(main)
	var why: String = last_error if d.is_empty() else _grid_error(d)
	last_error = err0
	if why != "":
		res["error"] = why
		return res
	for candidate in [t, String(d.get("title", "")), fallback, Tr.s(IMPORT_TITLE)]:
		t = clean_title(String(candidate))
		if title_error(t) == "":
			break
	var base: String = t
	var n: int = 1
	while exists(title_slot(t)):
		n += 1
		t = "%s %d" % [base.substr(0, TITLE_MAX - 4).strip_edges(), n]
	var s: String = title_slot(t)
	d["title"] = t   # список «Загрузить» читает название из самого файла
	if not _write_slot(s, encode(d)):
		res["error"] = last_error
		last_error = err0
		return res
	for b in parks:
		if not decode(parks[b]).is_empty():
			_write_slot("%s@%s" % [s, b], parks[b])
	last_error = err0
	res["ok"] = true
	res["slot"] = s
	res["title"] = t
	return res


static func _bytes_len(v) -> int:
	return v.size() if v is PackedByteArray else -1


## Сетка мира в файле — нашего размера? ("" — да). Та же проверка, что в apply().
static func _grid_error(d: Dictionary) -> String:
	if int(d.get("version", 0)) <= 0:
		return "файл повреждён"   # i18n: таблица
	var wd = d.get("world", {})
	var n: int = World.W * World.H
	if not (wd is Dictionary) or int(wd.get("w", 0)) != World.W or int(wd.get("h", 0)) != World.H \
			or _bytes_len(wd.get("tiles")) != n or _bytes_len(wd.get("fluid")) != n \
			or _bytes_len(wd.get("explored")) != n:
		return "сетка мира в файле повреждена"   # i18n: таблица
	return ""


## Почему эти байты — не мир, который можно положить в слот ("" — можно): файл читается и
## сетка нашего размера. last_error не трогает.
static func world_error(main: PackedByteArray) -> String:
	var err0: String = last_error
	var d: Dictionary = decode(main)
	var why: String = last_error if d.is_empty() else _grid_error(d)
	last_error = err0
	return why


## Коротко о файле мира по его байтам: {ok, error, seed, day, title}. last_error не трогает.
static func peek(bytes: PackedByteArray) -> Dictionary:
	var out: Dictionary = {"ok": false, "error": "", "seed": 0, "day": 0, "title": ""}
	var err0: String = last_error
	var d: Dictionary = decode(bytes)
	if d.is_empty() or int(d.get("version", 0)) <= 0:
		out["error"] = last_error if d.is_empty() else "файл повреждён"   # i18n: таблица
		last_error = err0
		return out
	last_error = err0
	out["ok"] = true
	out["seed"] = int(d.get("seed", 0))
	out["title"] = clean_title(String(d.get("title", "")))
	var g = d.get("game", {})
	out["day"] = int(g.get("day_number", 1)) if g is Dictionary else 1
	return out


# ------------------------------------------------------------------ СВОЙ СЛОТ И ЧУЖАЯ ИГРА (#749)
## Слот у игры один — основной или названный. Чужую игру в нём запись не стирает: мир,
## который там лежал, переезжает в названный слот «Прежний мир» со всем своим — мирами
## биомов, историей (SaveHistory) и звёздочкой — и остаётся в списке «Загрузить».

## Название мира, который новая игра увела из своего слота; занято — «Прежний мир 2». На языке
## игрока в миг переезда (Tr.s): дальше это название мира, как любое введённое.
const KEPT_TITLE: String = "Прежний мир"   # i18n: таблица


## Слот текущей игры: в одиночной — slot (F5, рассвет), у хоста сети — сохранение этой
## сетевой игры (рядом с ним её миры биомов, Voyage.park_slot).
static func run_slot() -> String:
	if Net.is_host():
		return net_auto_slot(String(Net.session.get("session_name", "")))
	return slot


## Название по слоту: «s_Прежний_мир_2» → «Прежний мир 2» ("" — слот не названный). Нужно
## миру, который увела новая игра: его файл переименован как есть и названия внутри не
## несёт. У остальных названных сохранений название лежит в самом файле.
static func slot_title(s: String) -> String:
	if not s.begins_with(NAMED_PREFIX):
		return ""
	return clean_title(s.substr(NAMED_PREFIX.length()).replace("_", " "))


## Увести мир из слота s в свободный названный слот «Прежний мир». Итог — новый слот
## ("" — слот пуст или переименовать не вышло: тогда запись ляжет поверх, как раньше).
static func keep_previous(s: String) -> String:
	if not exists(s):
		return ""
	var base: String = Tr.s(KEPT_TITLE)
	var t: String = base
	var n: int = 1
	while exists(title_slot(t)):
		n += 1
		t = "%s %d" % [base, n]
	var to: String = title_slot(t)
	return to if _move_world(s, to) else ""


## Мир из слота from — в свободный слот to: основной файл, миры биомов, история, звёздочка.
## Только переименованием: время файлов прежнее, и нечитаемый файл остаётся цел.
static func _move_world(from: String, to: String) -> bool:
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return false
	for b in park_biomes(to):   # сироты мира, который когда-то так звался
		remove("%s@%s" % [to, b])
	if dir.rename(path_for(from).get_file(), path_for(to).get_file()) != OK:
		return false
	for b in park_biomes(from):
		dir.rename(path_for("%s@%s" % [from, b]).get_file(), path_for("%s@%s" % [to, b]).get_file())
	SaveHistory.move(from, to)
	var marked: bool = is_fav(from)
	set_fav(from, false)
	set_fav(to, marked)
	return true


## Удалить мир насовсем (меню «Загрузить» → «Удалить»): основной файл, миры биомов,
## историю и звёздочку.
static func delete_world(s: String) -> void:
	for b in park_biomes(s):
		remove("%s@%s" % [s, b])
	remove(s)
	set_fav(s, false)


# ------------------------------------------------------------------ ИЗБРАННОЕ (#749)
## Звёздочка в меню «Загрузить»: избранные миры стоят в списке первыми (list_saves).
## Отметки лежат отдельным файлом — время сохранения от звёздочки не меняется.

const MARKS_PATH: String = "user://saves.cfg"


## Файл отметок; в тестовом прогоне — свой у процесса, как профиль.
static func marks_path() -> String:
	return TestEnv.file(MARKS_PATH) if TestEnv.active() else MARKS_PATH


## Слоты со звёздочкой.
static func favs() -> PackedStringArray:
	var cfg: ConfigFile = ConfigFile.new()
	if not FileAccess.file_exists(marks_path()) or cfg.load(marks_path()) != OK:
		return PackedStringArray()
	var v = cfg.get_value("saves", "fav", PackedStringArray())
	return v if v is PackedStringArray else PackedStringArray()


static func is_fav(s: String) -> bool:
	return favs().has(s)


## Поставить или снять звёздочку. Файл пишется, только если что-то изменилось.
static func set_fav(s: String, on: bool) -> void:
	var list: PackedStringArray = favs()
	if list.has(s) == on:
		return
	if on:
		list.append(s)
	else:
		list.remove_at(list.find(s))
	if list.is_empty():   # отметок не осталось — пустой файл не держим
		var dir: DirAccess = DirAccess.open("user://")
		if dir != null:
			dir.remove(marks_path().get_file())
		return
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("saves", "fav", list)
	cfg.save(marks_path())
