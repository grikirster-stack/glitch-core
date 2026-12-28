class_name WorldList
extends RefCounted
## «Наши миры» (docs/server.md): миры, записанные в игре заранее, — чтобы ребёнок выбирал мир
## по названию и картинке, а не набирал адрес. Владелец, 10.12.2026: «все наши миры прописать
## заранее в игре, только чтоб там были не только айпишники, но и названия с картинкой, ну и
## статус — онлайн или нет».
##
## Список — WORLDS ниже (тот же вид у JSON-текста, parse):
##   {"id": "murgrad", "title": "Мурград", "about": "Дом: городок котиков",
##    "addr": "имя.tun.ply.gg:51164", "biome": "meadow", "art": ["ряды рисунка…"]}
## addr — адрес для игроков: имя хоста или IPv4 и порт. art — открытка мира: ART_H рядов по
## ART_W знаков, точка — небо, иначе цифра палитры ателье 1…f (Atelier.PALETTE); рисунка нет —
## открытка рисуется по биому. Жив ли мир, сколько в нём игроков и та ли у него версия, меню
## узнаёт пробой (ServerProbe).
##
## Новый мир — новая запись в WORLDS (и строка в docs/server.md). Сборка для магазина берёт
## миры из файла канала (раздел «Файл канала» ниже), WORLDS ей — запасной список. Класс к
## автозагрузкам не обращается: его грузят инструменты в режиме --script.

const NetScript = preload("res://scripts/autoload/net.gd")

const FORMAT: String = "glitch-servers/1"
## Миров в списке — не больше: экран меню не листается бесконечно.
const MAX_WORLDS: int = 12
const TITLE_MAX: int = 24
const ABOUT_MAX: int = 90
## Открытка: рисунок ART_W × ART_H «пикселей».
const ART_W: int = 32
const ART_H: int = 14

## Наши миры — созвездие сервера (docs/constellation.md). Адрес — тот, по которому входят
## игроки из интернета (туннель Playit); у каждого мира свой. Название и подпись переводит
## карточка мира (WorldCard) там, где их рисует.
# i18n: таблица
const WORLDS: Array = [
	{"id": "murgrad", "title": "Мурград", "about": "Дом: городок котиков, хозяйство и котолёт",
		"addr": "woody-vie.tun.ply.gg:51164", "biome": "meadow", "art": [
			"................................",
			".........................66.....",
			"........................6666....",
			"......4.................6666....",
			".....444..........c......66.....",
			"....44444........ccc............",
			"...4444444......ccccc.....888...",
			"..444444444....ccccccc...84888..",
			"..fffffffff....1111111...88848..",
			"..faafffaaf5.5.1a111a1....888...",
			"..fffeeffff525.111e111.....e....",
			"..fffeeffff5555111e111.....e....",
			"77777777777777777777777777777777",
			"88888888888888888888888888888888"]},
	{"id": "kosmosklon", "title": "Космосклон", "about": "Снежный курорт: канатка, трамплин и рекорды",
		"addr": "woody-departing.tun.ply.gg:29350", "biome": "snow", "art": [
			".......6............6...........",
			"...333......6.............11....",
			".6.3..33333...............11..6.",
			"...3....8..33333.......6........",
			"...3...888....3.3333............",
			"aaaaa...e....4a4....33333.......",
			"11111aaaaa...444..54..8..333....",
			"1111111111aaaa....5..888...3....",
			"11111111111111aaabbb..e....3....",
			"1111111111111111111aaaa....3....",
			"11111111111111111111111aaaaa....",
			"1111111111111111111111111111aaaa",
			"11111111111111111111111111111111",
			"11111111111111111111111111111111"]},
	{"id": "rubber_forest", "title": "Резиновый лес", "about": "Грибной лес: батуты и резиновая горка",
		"addr": "lr-spinning.tun.ply.gg:59807", "biome": "mushroom", "art": [
			"................................",
			"..............................9.",
			".............9..................",
			"....4444444.......5..5..9.......",
			"...441444144......5555..........",
			"..44444144444.....5225...9......",
			"..41444444414.....5555..........",
			"......fff.....9....55......cc9c.",
			"......fff.................cc9ccc",
			"......fff......3........3...ff..",
			"......fff......3........3...ff..",
			"......fff......3222222223...ff..",
			"dddddddddddddddddddddddddddddddd",
			"cccccccccccccccccccccccccccccccc"]},
	{"id": "clockwork_yard", "title": "Заводной двор", "about": "Горы: заводные котики, салют и шарманка",
		"addr": "lr-embroidered.tun.ply.gg:59819", "biome": "mountains", "art": [
			"................................",
			"......................6.........",
			"....................d...5.......",
			"......................1.........",
			".....1.............6.....d......",
			"....111..............5.6..1.....",
			"...33333..............d..111....",
			"..3333333......1..1.....33333...",
			".333333333..9f61111...63333333..",
			"33333333344.ff61212..4443333333.",
			"333333333443ff.1111..44433333333",
			"33333333555555555555555553333333",
			"88888888888888888888888888888888",
			"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"]},
]

## Открытки миров, которых в списке пока нет: мир появится на сервере — сосед назовёт его
## (learn), и карточка сразу будет с рисунком. Адрес станет постоянным — запись встанет в
## WORLDS. Ключ — id мира.
const ART_SPARE: Dictionary = {
	"star_garden": [
		"cccccc1ccccccccccc6ccccccccccccc",
		"cc999ccccccc1cccccccccfccccfcc1c",
		"ca999accccccccccccccccffffffcccc",
		"cc999ccc6ccccccc1cccccf2ff2fcccc",
		"ccccccccccccccccccccccffffffc6cc",
		"ccc1cccccccccccccccccccffffccccc",
		"ccccccc5cccccc1cccccccccccc1cccc",
		"ccccccc3cccccccccc5fcccdddcccccc",
		"ccccccc3cccccccccc55ccdddddccccc",
		"cccddddddddaaaaaadddddddedddcccc",
		"ccccc3333333bbbb33333333333ccccc",
		"cccccccc3333333333333333cccccccc",
		"c1cccccccccc33333333cccccccc6ccc",
		"ccccccccccccccc33ccccccccccccccc"],
}

## Что в каком краю — пара слов для карточки мира без своей строки. Своя таблица, а не
## Biomes.BLURBS: этот класс грузят и без автозагрузок, а Biomes смотрит на World.
# i18n: таблица
const BIOME_ABOUT: Dictionary = {
	"meadow": "луга, сакуры и Мурград",
	"snow": "снег, лёд и ёлочки",
	"mushroom": "грибы выше домиков и светлячки",
	"city": "кварталы в четыре этажа, ратуша с часами и пекарня",
	"mountains": "высокие горы и пещеры с рудой",
	"hell": "лава, жар и огненные котики",
	"forest": "густой ельник, мох и грибы под ёлками",
	"bones": "столовые горы уступами и древние кости в обрывах",
}
## Пара слов о мире, который меню узнало от сервера (learn): ключ — id мира. Нет — строка
## по биому (BIOME_ABOUT).
# i18n: таблица
const ABOUT_SPARE: Dictionary = {
	"star_garden": "Сад среди планет: прыжки до звёзд, бассейны и Мур-Луна",
}
## Где лежат миры, о которых рассказал сервер из списка игры: открытки видны сразу при
## следующем запуске, ещё до ответа сервера.
const LEARNED_FILE: String = "user://worlds_seen.json"


## Свой список вместо WORLDS: текст JSON из файла флага --worlds=путь ("" — список игры).
## Так список проверяют до релиза, а чужой сервер показывает игрокам свои миры.
static var override_text: String = ""


## Миры игры: {worlds: [...], errors: [...]} — список WORLDS после проверки.
static func builtin() -> Dictionary:
	return clean(WORLDS)


## Список, который показывает меню: свой (--worlds=), из файла канала или список игры — и
## соседи, которых назвали эти миры.
static func current() -> Dictionary:
	if override_text != "":
		return parse(override_text)
	_load_learned()
	return clean(roots() + learned)


# ------------------------------------------------------------------ ФАЙЛ КАНАЛА
## Сборка для магазина берёт миры из файла канала (docs/adr/0015-release-channels.md, этап
## В4): сменился туннель — меню узнаёт новый адрес без новой сборки, а её магазин проверяет
## днями. Список WORLDS остаётся запасным: файла нет, он не читается или миров в нём нет.
##
## Запись в файле — как в WORLDS. У мира, знакомого сборке, хватает id и addr: название,
## подпись, край и открытка берутся из WORLDS; у нового мира нужно ещё title. Что есть в
## файле, то и в меню: мира, которого файл не называет, в списке нет. Сборка с GitHub файл
## не читает — её список обновляет новый релиз.

## Миры из файла канала в виде WORLDS (с названием и открыткой из сборки); пусто — их нет.
static var channel: Array = []
## Те же записи, как они пришли в файле (только поля CHANNEL_KEYS): их помнит устройство —
## после обновления игры к ним приложатся названия и открытки новой сборки.
static var channel_raw: Array = []
static var _channel_ready: bool = false
## Где устройство помнит миры из файла канала: карточки с последними адресами видны при
## запуске сразу, до ответа сети.
const CHANNEL_FILE: String = "user://worlds_channel.json"
const CHANNEL_KEYS: PackedStringArray = ["id", "addr", "title", "about", "biome", "art"]


## Миры, с которых начинается список меню: из файла канала, а нет его — записанные в игре.
## Им меню верит, когда они называют соседей (learn).
static func roots() -> Array:
	return channel if not channel.is_empty() else WORLDS


## Запись мира из сборки по id ({} — сборка такого мира не знает).
static func builtin_world(world_id: String) -> Dictionary:
	for w in WORLDS:
		if String(w["id"]) == world_id:
			return w
	return {}


## Список worlds файла канала → {worlds: записи в виде WORLDS, raw: что запомнить, errors}.
## Кривая запись пропускается, о ней — строка в errors.
static func read_channel(raw) -> Dictionary:
	var worlds: Array = []
	var kept: Array = []
	var errors: Array = []
	if not (raw is Array):
		return {"worlds": worlds, "raw": kept, "errors": ["worlds: нужен список"]}   # i18n: нет
	var seen: Dictionary = {}
	for e in raw:
		if worlds.size() >= MAX_WORLDS:
			errors.append("worlds: не больше %d — лишние пропущены" % MAX_WORLDS)   # i18n: нет
			break
		if not (e is Dictionary):
			errors.append("worlds: запись — объект {id, addr}")   # i18n: нет
			continue
		var id: String = String(e.get("id", "")).strip_edges().to_lower()
		if seen.has(id):
			errors.append("worlds «%s»: такой id уже есть" % id)   # i18n: нет
			continue
		var base: Dictionary = builtin_world(id)
		var biome: String = String(e.get("biome", base.get("biome", "meadow"))).substr(0, 24)
		# Слова из файла видит ребёнок: грубое и телефон заменяются, как в названии чужой игры.
		# Слова из сборки — как есть.
		var title: String = _shown(String(e.get("title", "")), TITLE_MAX) if e.has("title") else String(base.get("title", ""))
		var about: String = _shown(String(e.get("about", "")), ABOUT_MAX) if e.has("about") \
				else String(base.get("about", about_for(id, biome)))
		var art = e.get("art", base.get("art", ART_SPARE.get(id, [])))
		var one: Dictionary = {"id": id, "title": title, "about": about, "addr": String(e.get("addr", "")),
				"biome": biome, "art": art if art is Array else []}
		var res: Dictionary = clean([one])
		errors.append_array(res["errors"])
		if (res["worlds"] as Array).is_empty():
			continue
		one["art"] = res["worlds"][0]["art"]     # кривой рисунок — открытка по биому
		seen[id] = true
		worlds.append(one)
		var slim: Dictionary = {}
		for k in CHANNEL_KEYS:
			if e.has(k):
				slim[k] = e[k]
		kept.append(slim)
	return {"worlds": worlds, "raw": kept, "errors": errors}


static func _shown(text: String, limit: int) -> String:
	return String(ChatFilter.clean(text.strip_edges(), limit)["text"])


## Файл канала назвал миры: raw — его список worlds (пусто или не список — миров в файле нет,
## меню возвращается к списку сборки). Устройство список запоминает. true — список меню
## изменился (карточки надо перестроить). Со своим списком (--worlds=) файл канала не нужен.
static func set_channel(raw) -> bool:
	if override_text != "":
		return false
	_channel_ready = true
	var res: Dictionary = read_channel(raw)
	if JSON.stringify(res["worlds"]) == JSON.stringify(channel):
		return false
	channel = res["worlds"]
	channel_raw = res["raw"]
	_save_channel()
	_trim_learned()
	return true


## Вспомнить миры файла канала с прошлого запуска. Зовёт сборка для магазина — до первого
## показа списка.
static func load_channel() -> void:
	if _channel_ready:
		return
	_channel_ready = true
	var path: String = channel_path()
	if not FileAccess.file_exists(path):
		return
	var j: JSON = JSON.new()
	if j.parse(FileAccess.get_file_as_string(path)) != OK or not (j.data is Dictionary):
		return
	var res: Dictionary = read_channel((j.data as Dictionary).get("worlds", []))
	channel = res["worlds"]
	channel_raw = res["raw"]


## Файл запомненных миров канала: в тестовом прогоне — свой у процесса (TestEnv).
static func channel_path() -> String:
	return TestEnv.file(CHANNEL_FILE) if TestEnv.active() else CHANNEL_FILE


static func _save_channel() -> void:
	var path: String = channel_path()
	if channel_raw.is_empty():
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"format": FORMAT, "worlds": channel_raw}))
		f.close()


## Забыть миры файла канала (проверки). keep_file — только из памяти, как при новом
## запуске игры: файл на устройстве остаётся.
static func forget_channel(keep_file: bool = false) -> void:
	channel = []
	channel_raw = []
	_channel_ready = false
	if not keep_file and FileAccess.file_exists(channel_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(channel_path()))


# ------------------------------------------------------------------ СОСЕДИ ПО СОЗВЕЗДИЮ
## Сервер из списка игры рассказывает о соседних мирах (ответ на пробу, поле links:
## Links.public_list). Меню показывает их такими же карточками: новый мир на сервере не ждёт
## новой сборки игры. Верим только своим мирам (roots: файл канала или WORLDS): сосед соседа
## в список не попадает. Свой мир от рассказа соседа не меняется: его адрес — тот, что в
## списке.

## Миры, о которых рассказали серверы: записи как в WORLDS и «from» — id мира, от кого узнали.
static var learned: Array = []
static var _learned_ready: bool = false


## Можно ли верить рассказу этого мира о соседях: он свой — из файла канала или из сборки.
static func is_root(world_id: String) -> bool:
	for w in roots():
		if String(w["id"]) == world_id:
			return true
	return false


## Соседи из ответа на пробу: [{id, title, biome, addr}] — только годные записи, не больше
## MAX_WORLDS.
static func clean_links(raw) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for e in raw:
		if out.size() >= MAX_WORLDS or not (e is Dictionary):
			continue
		var id: String = String(e.get("id", "")).strip_edges().to_lower()
		var title: String = String(e.get("name", e.get("title", ""))).strip_edges().substr(0, TITLE_MAX)
		var addr: Dictionary = split_addr(String(e.get("addr", "")))
		if id == "" or not id.is_valid_identifier() or title == "" or not bool(addr["ok"]):
			continue
		# Название пишет владелец сервера, а видит ребёнок: грубое слово и телефон заменяются.
		out.append({"id": id, "title": NetScript.shown_name(title), "biome": String(e.get("biome", "meadow")).substr(0, 24),
				"addr": "%s:%d" % [String(addr["host"]), int(addr["port"])]})
	return out


## Мир root_id (из WORLDS) назвал своих соседей — links (clean_links). Список узнанного от
## него заменяется целиком: мир, которого сервер больше не называет, из меню уходит. true —
## список меню изменился (карточки надо перестроить).
static func learn(root_id: String, links: Array) -> bool:
	if override_text != "" or not is_root(root_id):
		return false
	_load_learned()
	var known: Dictionary = {}
	for w in roots():
		known[String(w["id"])] = true
	var fresh: Array = []
	for e in learned:
		if String(e.get("from", "")) != root_id:
			fresh.append(e)
			known[String(e["id"])] = true
	for l in links:
		var id: String = String(l["id"])
		if known.has(id) or roots().size() + fresh.size() >= MAX_WORLDS:
			continue
		known[id] = true
		fresh.append({"id": id, "title": String(l["title"]), "addr": String(l["addr"]),
				"biome": String(l["biome"]), "about": about_for(id, String(l["biome"])),
				"art": ART_SPARE.get(id, []), "from": root_id})
	if _same_worlds(fresh, learned):
		return false
	learned = fresh
	_save_learned()
	return true


## Свои миры сменились (файл канала): соседей, названных миром, который больше не свой, и
## соседей, которые сами стали своими, меню забывает.
static func _trim_learned() -> void:
	_load_learned()
	var kept: Array = []
	for e in learned:
		if is_root(String(e.get("from", ""))) and not is_root(String(e["id"])):
			kept.append(e)
	if kept.size() == learned.size():
		return
	learned = kept
	_save_learned()


## Пара слов о мире: своя строка или что в этом краю.
static func about_for(world_id: String, biome: String) -> String:
	if ABOUT_SPARE.has(world_id):
		return String(ABOUT_SPARE[world_id])
	return String(BIOME_ABOUT.get(biome, "")).substr(0, ABOUT_MAX)


static func _same_worlds(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		for k in ["id", "title", "addr", "biome", "from"]:
			if String(a[i].get(k, "")) != String(b[i].get(k, "")):
				return false
	return true


## Файл узнанных миров: в тестовом прогоне — свой у процесса (TestEnv).
static func learned_path() -> String:
	return TestEnv.file(LEARNED_FILE) if TestEnv.active() else LEARNED_FILE


static func _load_learned() -> void:
	if _learned_ready:
		return
	_learned_ready = true
	learned = []
	var path: String = learned_path()
	if not FileAccess.file_exists(path):
		return
	var j: JSON = JSON.new()
	if j.parse(FileAccess.get_file_as_string(path)) != OK or not (j.data is Dictionary):
		return
	var raw = (j.data as Dictionary).get("worlds", [])
	if not (raw is Array):
		return
	for e in raw:
		if not (e is Dictionary) or not is_root(String(e.get("from", ""))):
			continue
		var one: Array = clean_links([e])
		if one.is_empty() or is_root(String(one[0]["id"])):
			continue
		var l: Dictionary = one[0]
		learned.append({"id": String(l["id"]), "title": String(l["title"]), "addr": String(l["addr"]),
				"biome": String(l["biome"]), "about": about_for(String(l["id"]), String(l["biome"])),
				"art": ART_SPARE.get(String(l["id"]), []), "from": String(e["from"])})


static func _save_learned() -> void:
	var rows: Array = []
	for e in learned:
		rows.append({"id": e["id"], "title": e["title"], "addr": e["addr"], "biome": e["biome"], "from": e["from"]})
	var f: FileAccess = FileAccess.open(learned_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"format": FORMAT, "worlds": rows}))
		f.close()


## Забыть узнанные миры (проверки; смена списка флагом --worlds=).
static func forget_learned() -> void:
	learned = []
	_learned_ready = true
	if FileAccess.file_exists(learned_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(learned_path()))


## Флаг --worlds=путь к JSON-файлу списка: {format, worlds}. Возвращает "" или что не так.
static func apply_args(args: PackedStringArray) -> String:
	for a in args:
		if a.begins_with("--worlds="):
			var path: String = a.substr(9)
			if not FileAccess.file_exists(path):
				return "нет файла списка миров: %s" % path   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
			var body: String = FileAccess.get_file_as_string(path)
			var res: Dictionary = parse(body)
			if (res["worlds"] as Array).is_empty():
				return "в списке миров %s нет ни одного мира: %s" % [path, ", ".join(PackedStringArray(res["errors"]))]   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
			override_text = body
	return ""


## Разбор списка из JSON-текста (тот же вид, что WORLDS, в обёртке {format, worlds}).
static func parse(text: String) -> Dictionary:
	var j: JSON = JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		return {"worlds": [], "errors": ["список миров — не JSON-объект"]}   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
	var d: Dictionary = j.data
	var errors: Array = []
	if String(d.get("format", "")) != FORMAT:
		errors.append("format: нужен «%s»" % FORMAT)   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
	var raw = d.get("worlds", [])
	if not (raw is Array):
		return {"worlds": [], "errors": errors + ["worlds: нужен список"]}   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
	var res: Dictionary = clean(raw)
	return {"worlds": res["worlds"], "errors": errors + (res["errors"] as Array)}


## Проверка записей: кривая запись пропускается, о ней — строка в errors.
static func clean(raw: Array) -> Dictionary:
	var errors: Array = []
	var worlds: Array = []
	var seen: Dictionary = {}
	for e in raw:
		if worlds.size() >= MAX_WORLDS:
			errors.append("worlds: не больше %d — лишние пропущены" % MAX_WORLDS)   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
			break
		if not (e is Dictionary):
			errors.append("worlds: запись — объект {id, title, addr}")   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
			continue
		var id: String = String(e.get("id", "")).strip_edges().to_lower()
		var title: String = String(e.get("title", "")).strip_edges().substr(0, TITLE_MAX)
		if id == "" or title == "" or not id.is_valid_identifier():
			errors.append("worlds: у записи нужны id (латиницей) и title")   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
			continue
		if seen.has(id):
			errors.append("worlds «%s»: такой id уже есть" % id)   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
			continue
		var a: Dictionary = split_addr(String(e.get("addr", "")))
		if not bool(a["ok"]):
			errors.append("worlds «%s»: addr — %s" % [id, String(a["error"])])
			continue
		var art: Array = []
		var rows = e.get("art", [])
		if rows is Array and not rows.is_empty():
			var bad: String = art_error(rows)
			if bad != "":
				errors.append("worlds «%s»: art — %s" % [id, bad])
			else:
				for r in rows:
					art.append(String(r).to_lower())
		seen[id] = true
		worlds.append({"id": id, "title": title, "about": String(e.get("about", "")).strip_edges().substr(0, ABOUT_MAX),
				"host": String(a["host"]), "port": int(a["port"]), "biome": String(e.get("biome", "meadow")),
				"art": art})
	return {"worlds": worlds, "errors": errors}


## Адрес мира: «имя:порт», «IPv4:порт» или без порта (тогда порт игры). {ok, host, port, error}.
static func split_addr(text: String) -> Dictionary:
	var out: Dictionary = {"ok": false, "host": "", "port": NetScript.GAME_PORT, "error": ""}
	var s: String = text.strip_edges().to_lower()
	if s == "":
		out["error"] = "нужен адрес «имя:порт»"   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
		return out
	var colon: int = s.rfind(":")
	if colon >= 0:
		var ps: String = s.substr(colon + 1)
		if not ps.is_valid_int() or int(ps) < 1 or int(ps) > 65535:
			out["error"] = "порт — число от 1 до 65535"   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
			return out
		out["port"] = int(ps)
		s = s.substr(0, colon)
	if s == "" or s.contains(":") or s.contains("/") or s.contains(" "):
		out["error"] = "нужно имя хоста или IPv4 без «http://» и пробелов"   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
		return out
	for i in s.length():
		var u: int = s.unicode_at(i)
		if not ((u >= 0x30 and u <= 0x39) or (u >= 0x61 and u <= 0x7A) or u == 0x2D or u == 0x2E):
			out["error"] = "в имени хоста — только латинские буквы, цифры, точка и дефис"   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
			return out
	out["ok"] = true
	out["host"] = s
	return out


## Что не так с рисунком открытки ("" — годится).
static func art_error(rows: Array) -> String:
	if rows.size() != ART_H:
		return "нужно %d рядов" % ART_H   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
	for y in rows.size():
		var row: String = String(rows[y]).to_lower()
		if row.length() != ART_W:
			return "в ряду %d нужно %d знаков" % [y + 1, ART_W]   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
		for x in row.length():
			if row[x] != "." and Atelier.HEX.find(row[x]) < 1:
				return "знак «%s» в ряду %d: точка — небо, цвет — цифра 1…f" % [row[x], y + 1]   # i18n: нет — журнал и проверка файла списка миров (для взрослого)
	return ""


## Строка состояния мира на карточке по итогу пробы (ServerProbe.result): {} — ещё спрашиваем.
static func status_line(r: Dictionary) -> String:
	if r.is_empty():
		return Tr.s("спрашиваю…")
	if ServerProbe.lost(r):
		return Tr.s("не дозвались — проверь интернет")
	if not bool(r.get("online", false)):
		return Tr.s("спит")
	var why: String = String(r.get("why", ""))
	if why != "":
		return Tr.s("в сети, но ") + Tr.s(why)
	var n: int = int(r.get("n", -1))
	if n < 0:
		return Tr.s("в сети")
	if n == 0:
		return Tr.s("в сети · пока никого")
	return Tr.s("в сети · котиков: %d") % n


## Можно ли войти в мир по итогу пробы.
static func can_join(r: Dictionary) -> bool:
	return bool(r.get("online", false)) and String(r.get("why", "")) == ""
