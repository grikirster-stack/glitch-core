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
## Новый мир — новая запись в WORLDS (и строка в docs/server.md). Класс к автозагрузкам не
## обращается: его грузят инструменты в режиме --script.

const NetScript = preload("res://scripts/autoload/net.gd")

const FORMAT: String = "glitch-servers/1"
## Миров в списке — не больше: экран меню не листается бесконечно.
const MAX_WORLDS: int = 12
const TITLE_MAX: int = 24
const ABOUT_MAX: int = 90
## Открытка: рисунок ART_W × ART_H «пикселей».
const ART_W: int = 32
const ART_H: int = 14

## Наши миры. Адрес — тот, по которому входят игроки из интернета (туннель Playit).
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
]

## Открытки миров, которых в списке пока нет: рисунок готов, адрес появится — запись встанет
## в WORLDS. Ключ — id мира.
const ART_SPARE: Dictionary = {
	"kosmosklon": [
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
		"11111111111111111111111111111111"],
}


## Свой список вместо WORLDS: текст JSON из файла флага --worlds=путь ("" — список игры).
## Так список проверяют до релиза, а чужой сервер показывает игрокам свои миры.
static var override_text: String = ""


## Миры игры: {worlds: [...], errors: [...]} — список WORLDS после проверки.
static func builtin() -> Dictionary:
	return clean(WORLDS)


## Список, который показывает меню: свой (--worlds=) или список игры.
static func current() -> Dictionary:
	return parse(override_text) if override_text != "" else builtin()


## Флаг --worlds=путь к JSON-файлу списка: {format, worlds}. Возвращает "" или что не так.
static func apply_args(args: PackedStringArray) -> String:
	for a in args:
		if a.begins_with("--worlds="):
			var path: String = a.substr(9)
			if not FileAccess.file_exists(path):
				return "нет файла списка миров: %s" % path
			var body: String = FileAccess.get_file_as_string(path)
			var res: Dictionary = parse(body)
			if (res["worlds"] as Array).is_empty():
				return "в списке миров %s нет ни одного мира: %s" % [path, ", ".join(PackedStringArray(res["errors"]))]
			override_text = body
	return ""


## Разбор списка из JSON-текста (тот же вид, что WORLDS, в обёртке {format, worlds}).
static func parse(text: String) -> Dictionary:
	var j: JSON = JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		return {"worlds": [], "errors": ["список миров — не JSON-объект"]}
	var d: Dictionary = j.data
	var errors: Array = []
	if String(d.get("format", "")) != FORMAT:
		errors.append("format: нужен «%s»" % FORMAT)
	var raw = d.get("worlds", [])
	if not (raw is Array):
		return {"worlds": [], "errors": errors + ["worlds: нужен список"]}
	var res: Dictionary = clean(raw)
	return {"worlds": res["worlds"], "errors": errors + (res["errors"] as Array)}


## Проверка записей: кривая запись пропускается, о ней — строка в errors.
static func clean(raw: Array) -> Dictionary:
	var errors: Array = []
	var worlds: Array = []
	var seen: Dictionary = {}
	for e in raw:
		if worlds.size() >= MAX_WORLDS:
			errors.append("worlds: не больше %d — лишние пропущены" % MAX_WORLDS)
			break
		if not (e is Dictionary):
			errors.append("worlds: запись — объект {id, title, addr}")
			continue
		var id: String = String(e.get("id", "")).strip_edges().to_lower()
		var title: String = String(e.get("title", "")).strip_edges().substr(0, TITLE_MAX)
		if id == "" or title == "" or not id.is_valid_identifier():
			errors.append("worlds: у записи нужны id (латиницей) и title")
			continue
		if seen.has(id):
			errors.append("worlds «%s»: такой id уже есть" % id)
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
		out["error"] = "нужен адрес «имя:порт»"
		return out
	var colon: int = s.rfind(":")
	if colon >= 0:
		var ps: String = s.substr(colon + 1)
		if not ps.is_valid_int() or int(ps) < 1 or int(ps) > 65535:
			out["error"] = "порт — число от 1 до 65535"
			return out
		out["port"] = int(ps)
		s = s.substr(0, colon)
	if s == "" or s.contains(":") or s.contains("/") or s.contains(" "):
		out["error"] = "нужно имя хоста или IPv4 без «http://» и пробелов"
		return out
	for i in s.length():
		var u: int = s.unicode_at(i)
		if not ((u >= 0x30 and u <= 0x39) or (u >= 0x61 and u <= 0x7A) or u == 0x2D or u == 0x2E):
			out["error"] = "в имени хоста — только латинские буквы, цифры, точка и дефис"
			return out
	out["ok"] = true
	out["host"] = s
	return out


## Что не так с рисунком открытки ("" — годится).
static func art_error(rows: Array) -> String:
	if rows.size() != ART_H:
		return "нужно %d рядов" % ART_H
	for y in rows.size():
		var row: String = String(rows[y]).to_lower()
		if row.length() != ART_W:
			return "в ряду %d нужно %d знаков" % [y + 1, ART_W]
		for x in row.length():
			if row[x] != "." and Atelier.HEX.find(row[x]) < 1:
				return "знак «%s» в ряду %d: точка — небо, цвет — цифра 1…f" % [row[x], y + 1]
	return ""


## Строка состояния мира на карточке по итогу пробы (ServerProbe.result): {} — ещё спрашиваем.
static func status_line(r: Dictionary) -> String:
	if r.is_empty():
		return "спрашиваю…"
	if not bool(r.get("online", false)):
		return "спит"
	var why: String = String(r.get("why", ""))
	if why != "":
		return "в сети, но " + why
	var n: int = int(r.get("n", -1))
	if n < 0:
		return "в сети"
	if n == 0:
		return "в сети · пока никого"
	return "в сети · котиков: %d" % n


## Можно ли войти в мир по итогу пробы.
static func can_join(r: Dictionary) -> bool:
	return bool(r.get("online", false)) and String(r.get("why", "")) == ""
