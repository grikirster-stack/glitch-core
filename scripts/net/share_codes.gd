class_name ShareCodes
extends Node
## Код друга по сети (ADR-033, второй этап; docs/share-codes.md): короткий код вместо файла и
## длинного текста. Узел живёт, пока открыто окно обмена, и сам ничего не спрашивает: запрос —
## только после нажатия или когда ребёнок снова открыл работу, для которой уже просил код.
## Уходит очищенная копия FriendShare: ника, номера профиля и названия в ней нет.

## Адрес службы. Пусто — кодов в игре нет, и окно обмена работает как без них. Включает владелец
## (docs/share-codes.md, «Как включить»): сначала служба, проверяющий и политика данных.
const SERVICE: String = ""
## Своя служба для проверки: --share-url=http://127.0.0.1:8787.
const FLAG: String = "--share-url="
const ALPHABET: String = "CDFGHJKLMNPQRTVWXYZ234679"
const CODE_LEN: int = 8
## Те же буквы кириллицей: ребёнок набирает код, не переключив раскладку.
const CYRILLIC: Dictionary = {"С": "C", "Н": "H", "К": "K", "М": "M", "Р": "P", "Т": "T", "Х": "X", "У": "Y"}   # i18n: нет
const TIMEOUT: float = 20.0
const FIELD: String = "codes"
## Сколько просьб о коде помнит профиль: старые вытесняются, у службы они кончаются сами.
const KEPT: int = 24
## Картинка предпросмотра от службы — не больше этой стороны, точек.
const PICTURE_MAX: int = 1024

## Подмены для проверок: адрес и «сеть» (путь, заголовки, тело) → {"http": код, "data": байты}.
static var service_override: String = ""
static var transport: Callable = Callable()


static func service() -> String:
	var url: String = service_override if service_override != "" else SERVICE
	for a in OS.get_cmdline_user_args():
		if a.begins_with(FLAG):
			url = a.substr(FLAG.length())
	url = url.trim_suffix("/")
	return url if url.begins_with("https://") or url.begins_with("http://127.0.0.1:") else ""


static func enabled() -> bool:
	return service() != ""


## Код как набрали → восемь знаков или "": регистр, пробелы, дефисы и «МУР» не важны.
static func read_code(text: String) -> String:
	if text.length() > 40:
		return ""
	var code: String = ""
	for ch in text.to_upper():   # i18n: регистр
		if ch in " -–—_.\t\r\n":
			continue
		code += String(CYRILLIC.get(ch, ch))
	if code.length() == CODE_LEN + 3 and (code.begins_with("MUR") or code.begins_with("MYP")):
		code = code.substr(3)
	if code.length() != CODE_LEN:
		return ""
	for ch in code:
		if not ALPHABET.contains(ch):
			return ""
	return code


static func show_code(code: String) -> String:
	return "MUR-%s-%s" % [code.substr(0, 4), code.substr(4)]


## День, до которого живёт код, по часам устройства: «01.01».
static func day_text(unix: int) -> String:
	var zone: int = int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(unix + zone)
	return "%02d.%02d" % [int(d["day"]), int(d["month"])]


static func _token() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


# ------------------------------------------------------------------ СВОИ ПРОСЬБЫ

static func _records(path: String) -> Array:
	var cfg := ConfigFile.new()
	if Profile.fetch(cfg, path) != OK:
		return []
	var v: Variant = cfg.get_value("friend_share", FIELD, [])
	return v if v is Array else []


## Просьба о коде для этой работы: {digest, op, key, state, code, until} или {}.
static func record_of(payload: Dictionary, path: String) -> Dictionary:
	var digest: String = FriendShare._key(payload)
	for r in _records(path):
		if r is Dictionary and r.get("digest") == digest:
			return r
	return {}


static func _remember(record: Dictionary, path: String) -> bool:
	var cfg := ConfigFile.new()
	var err: Error = Profile.fetch(cfg, path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		return false
	var list: Array = []
	for r in _records(path):
		if r is Dictionary and r.get("digest") != record["digest"]:
			list.append(r)
	list.append(record)
	cfg.set_value("friend_share", FIELD, list.slice(maxi(0, list.size() - KEPT)))
	return Profile.store(cfg, path) == OK


# ------------------------------------------------------------------ ЗАПРОСЫ

## Один запрос. http 0 — связи нет.
func _ask(what: String, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	if transport.is_valid():
		return await transport.call(what, headers, body)
	var req := HTTPRequest.new()
	req.timeout = TIMEOUT
	req.max_redirects = 0
	req.body_size_limit = FriendShare.MAP_LIMIT + 1024
	req.process_mode = Node.PROCESS_MODE_ALWAYS   # меню открывается и поверх остановленной игры
	add_child(req)
	if req.request_raw(service() + "/v1/" + what, headers, HTTPClient.METHOD_POST, body) != OK:
		req.queue_free()
		return {"http": 0, "data": PackedByteArray()}
	var got: Array = await req.request_completed
	req.queue_free()
	var fine: bool = got[0] == HTTPRequest.RESULT_SUCCESS
	return {"http": int(got[1]) if fine else 0, "data": got[3] if fine else PackedByteArray()}


func _ask_json(what: String, ask: Dictionary) -> Dictionary:
	return await _ask(what, PackedStringArray(["Content-Type: application/json"]), JSON.stringify(ask).to_utf8_buffer())


static func _dict(answer: Dictionary) -> Dictionary:
	var v: Variant = JSON.parse_string((answer["data"] as PackedByteArray).get_string_from_utf8()) if answer["http"] != 0 else null
	return v if v is Dictionary else {}


## Почему не вышло: offline — связи нет, slow — слишком часто, busy — очередь полна, gone — кода
## нет, version — игра старее или новее службы, bad — остальное.
static func _why(answer: Dictionary) -> String:
	match int(answer["http"]):
		0: return "offline"
		404: return "gone"
		429: return "slow"
		503: return "busy"
	if _dict(answer).get("error") == "version":
		return "version"
	return "bad" if int(answer["http"]) < 500 else "offline"


## Попросить код. Просьба записана до отправки: оборвалась связь — повтор уйдёт с тем же номером,
## и второй работы в очереди не будет.
func share(payload: Dictionary, path: String) -> Dictionary:
	var record: Dictionary = record_of(payload, path)
	if record.get("state", "") != "new":
		record = {"digest": FriendShare._key(payload), "op": _token(), "key": _token(), "state": "new", "code": "", "until": 0}
		if not _remember(record, path):
			return {"error": "bad"}
	var answer: Dictionary = await _ask("share", PackedStringArray(["Content-Type: application/octet-stream",
			"X-Op: " + record["op"], "X-Key: " + record["key"]]), FriendShare.encode(payload))
	return _apply(record, answer, path)


## Спросить, проверили ли работу.
func refresh(record: Dictionary, path: String) -> Dictionary:
	var answer: Dictionary = await _ask_json("state", {"op": record["op"], "key": record["key"]})
	return _apply(record, answer, path)


func stop(record: Dictionary, path: String) -> Dictionary:
	var answer: Dictionary = await _ask_json("stop", {"op": record["op"], "key": record["key"]})
	return _apply(record, answer, path)


static func _apply(record: Dictionary, answer: Dictionary, path: String) -> Dictionary:
	var said: Dictionary = _dict(answer)
	var next: Dictionary = record.duplicate()
	if answer["http"] == 200 and said.get("state") in ["wait", "ok", "no", "late", "stopped"]:
		var code: String = read_code(str(said.get("code", "")))
		if said["state"] == "ok" and code == "":
			return {"error": "bad"}
		next["state"] = said["state"]
		next["code"] = code
		next["until"] = int(said.get("until", 0))
		if said["state"] == "ok" and int(said.get("left", 1)) <= 0:
			next["state"] = "gone"   # все выдачи разобраны: другу нужен новый код
			next["code"] = ""
	elif answer["http"] == 404 and record["state"] != "new":
		# Служба её уже забыла: срок вышел.
		next["state"] = "gone"
		next["code"] = ""
	else:
		return {"error": _why(answer)}
	_remember(next, path)
	return next


## Посмотреть по коду: {kind, until, picture} или {error}. Самой работы в ответе ещё нет.
func look_at(code: String) -> Dictionary:
	var answer: Dictionary = await _ask_json("look", {"code": code})
	if answer["http"] != 200:
		return {"error": _why(answer)}
	var said: Dictionary = _dict(answer)
	var packed: Variant = said.get("picture")
	if said.get("kind") not in [FriendShare.MAP, FriendShare.SCHEME, FriendShare.PATCH] or not (packed is String) \
			or not FriendShare.base64_text(packed):
		return {"error": "bad"}
	var image: Image = _picture(Marshalls.base64_to_raw(packed))
	if image == null:
		return {"error": "bad"}
	return {"kind": said["kind"], "until": int(said.get("until", 0)), "picture": image}


## PNG службы; размер читаем из заголовка раньше, чем распаковываем картинку.
static func _picture(png: PackedByteArray) -> Image:
	if png.size() < 33 or png.slice(1, 4).get_string_from_ascii() != "PNG":
		return null
	for at in [16, 20]:
		var side: int = (png[at] << 24) | (png[at + 1] << 16) | (png[at + 2] << 8) | png[at + 3]
		if side < 1 or side > PICTURE_MAX:
			return null
	var image := Image.new()
	return image if image.load_png_from_buffer(png) == OK else null


## Взять копию. op — номер этой попытки: повтор после обрыва не тратит вторую выдачу.
func take(code: String, kind: String, op: String) -> Dictionary:
	var answer: Dictionary = await _ask_json("take", {"code": code, "op": op})
	if answer["http"] != 200:
		return {"error": _why(answer)}
	var payload: Dictionary = FriendShare.decode(answer["data"])
	if payload.get("new_version", false):
		return {"error": "version"}
	return payload if payload.get("kind") == kind else {"error": "bad"}


func report(code: String) -> bool:
	var answer: Dictionary = await _ask_json("report", {"code": code, "reason": "other"})
	return answer["http"] == 200


# ------------------------------------------------------------------ ПРАВИЛА ДЛЯ СЛУЖБЫ

## Что бывает в копии: tools/server/share_rules.json. Служба на Python по этой таблице проверяет
## работу и рисует картинку. Файл пишет сценарий friend_code с флагом --write-rules, он же сверяет.
static func rules() -> Dictionary:
	var tiles: Array = []
	for id in IDs.T.size():
		tiles.append("" if FriendShare._omitted_tile(id) else _hex(DB.tile_color(id)))
	var kinds: Dictionary = {}
	for kind in GhostPlan.LOGIC_KINDS:
		var settings: Array = []
		for s in 8:
			if FriendShare._building_setting(kind, s):
				settings.append(s)
		kinds[kind] = settings
	var items: Dictionary = {}
	for id in DB.item_defs:
		if id > 0 and (id == IDs.I.LIGHT_DOOR or GhostPlan.LOGIC_KINDS.has(GhostPlan.kind_of(id))):
			items[str(id)] = _hex(DB.item_color(id))
	var palette: Array = []
	for c in Atelier.PALETTE:
		palette.append(_hex(c))
	return {
		"about": "Пишет игра: --scenario=friend_code --write-rules (ShareCodes.rules). Руками не править.",   # i18n: нет
		"map": {"w": World.W, "h": World.H, "tiles": tiles, "sky": "769cbc", "air": IDs.T.AIR, "water": IDs.T.WATER,
				"lava": IDs.T.LAVA, "fluid_max": World.FLUID_MAX, "village": World.V_DEEP, "biomes": Biomes.NAMES.keys(),
				"canvases": Array(Creative.CANVASES), "kinds": kinds, "buildings": FriendShare.MAP_MACHINES_MAX},
		"scheme": {"w": 25, "h": 17, "cells": SchemeBook.CELLS_MAX, "beams": 24, "screen": IDs.I.SCREEN, "items": items},
		"patch": {"w": Atelier.W, "h": Atelier.H, "cloth": "35415a", "palette": palette},
	}


## Цвет точки таким, каким его кладёт в картинку сама игра: Image отбрасывает дробь, to_html — нет.
static func _hex(c: Color) -> String:
	var dot := Image.create_empty(1, 1, false, Image.FORMAT_RGB8)
	dot.set_pixel(0, 0, c)
	return dot.get_data().hex_encode()
