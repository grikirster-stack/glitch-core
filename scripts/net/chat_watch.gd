class_name ChatWatch
extends Node
## Окно разговора для модератора (docs/adr/0014-kids-safety.md, слой 9, этап М5).
##
## Фильтр слов заменяет грубое и личное по спискам, но смысла не понимает. Разговор целиком
## читает модератор — служба рядом с мирами (tools/server/moderator.py), которая зовёт модель.
## С мирами служба по сети не говорит: канал один — папка созвездия (Links), как у головы
## соседа (KeeperHead).
##
##   <папка созвездия>/moderation/<имя мира>/window.json   — последние реплики мира (пишет мир)
##   <папка созвездия>/moderation/<имя мира>/verdict.json  — решение службы (читает мир)
##   <папка созвездия>/moderation/<имя мира>/log.jsonl     — что мир с решением сделал
##
## В окне — реплики после фильтра слов, такие, какими их увидели игроки, и метка говорящего
## вместо ника: начало хэша от имени мира и uid. Одна и та же метка — один и тот же игрок, и
## после перезапуска сервера тоже; ника, uid и адреса по ней не узнать. Готовые фразы в окне
## есть — как фон разговора; судит служба только свой текст.
##
## Сейчас мир только слушает совет (Mode.ADVISE): решение службы идёт в журнал сервера строкой
## «МОДЕРАТОР: совет — …» и в log.jsonl. Игроков никто не наказывает и ничего им не пишет:
## наказания — этапы М4 и М6. Узел есть только у выделенного сервера в созвездии, где
## разрешён свой текст; флаг --moderator=off его выключает.

enum Mode { OFF, ADVISE }
const MODE_KEYS: PackedStringArray = ["off", "advise"]
const VERSION: int = 1
## Реплик в окне — не больше, и не старше стольких секунд.
const LINES_MAX: int = 60
const WINDOW_SEC: float = 1200.0
## Окно пишется на диск не чаще, решение службы читается не чаще, с.
const FLUSH_SEC: float = 2.0
const POLL_SEC: float = 3.0
const TEXT_MAX: int = 240
const TOKEN_LEN: int = 12
## Решений в одном ответе службы — не больше; строка «почему» — не длиннее.
const VERDICTS_MAX: int = 8
const WHY_MAX: int = 160
## Слова журнала сервера: его читает взрослый, который держит сервер.
# i18n: нет
const CATEGORY_NAMES: Dictionary = {
	"lure": "уговор уйти из игры", "personal": "просьба личного", "threat": "угроза",
	"sexual": "неприличное", "bullying": "травля", "rude": "грубость", "overshare": "рассказал личное",
}
# i18n: нет
const STEP_NAMES: Dictionary = {
	"none": "без наказания", "remind": "напомнить про личное", "warn": "предупредить",
	"mute10": "только фразы на 10 минут", "mute_day": "только фразы на сутки", "kick": "выставить из мира",
	"ban_week": "не пускать неделю",
}

## Узел этого сервера (null — модератора нет): чат зовёт heard() без поиска по дереву.
static var instance: ChatWatch = null
## Сценарии: папка обмена и имя мира без созвездия ("" — по созвездию).
static var test_dir: String = ""
static var test_id: String = ""

var mode: int = Mode.ADVISE
## Реплики окна: [{n, t, who, kind, text}], по возрастанию n.
var lines: Array = []
## Номер последней реплики и номер записи окна на диск.
var serial: int = 0
var seq: int = 0
## Советы модератора, которые мир получил: [{id, who, category, confidence, why, step, owner, nick}].
var advice: Array = []

var _dirty: bool = false
var _flushed: float = -1.0e9
var _polled: float = -1.0e9
var _seen: int = -1          ## номер последнего прочитанного решения службы


# ------------------------------------------------------------------ ЗАПУСК

## Режим по флагу --moderator=off|advise; без флага — «советует».
static func mode_from(args: PackedStringArray) -> int:
	for a in args:
		if a.begins_with("--moderator="):
			var m: int = MODE_KEYS.find(a.substr(12).strip_edges().to_lower())
			return m if m >= 0 else Mode.ADVISE
	return Mode.ADVISE


## Папка обмена этого мира со службой ("" — мир не в созвездии: модератора нет).
static func dir() -> String:
	if test_dir != "":
		return Links.norm_dir(test_dir) + "moderation/%s/" % world_id()
	if not Links.active():
		return ""
	return Links.dir + "moderation/%s/" % Links.id


static func world_id() -> String:
	if test_dir != "":
		return test_id if test_id != "" else "test"
	return Links.id


## Узел окна разговора для этого сервера или null: папки обмена нет, флаг выключил или в
## игре нет своего текста — судить нечего. Добавляет узел в дерево тот, кто зовёт.
static func boot(args: PackedStringArray, chat_mode: int) -> ChatWatch:
	var m: int = mode_from(args)
	if dir() == "" or m == Mode.OFF or chat_mode < ChatRules.Mode.TEXT:
		return null
	var watch: ChatWatch = ChatWatch.new()
	watch.mode = m
	return watch


func _init() -> void:
	name = "ChatWatch"
	# Пустой сервер ставит мир на паузу (ServerKeeper): последние реплики перед тем, как все
	# вышли, должны лечь в окно и на паузе.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	instance = self
	_resume()


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _process(_delta: float) -> void:
	tick(_now())


## Продолжить с того, что уже лежит в папке: счёт реплик идёт дальше (служба помнит, до какой
## она дочитала), прежнее решение службы заново не объявляется.
func _resume() -> void:
	var old: Dictionary = _read(dir() + "window.json")
	var now: float = Time.get_unix_time_from_system()
	for item in old.get("lines", []):
		if not (item is Dictionary):
			continue
		var n: int = int(item.get("n", 0))
		if n <= serial:
			continue
		serial = n
		if now - float(item.get("t", 0.0)) < WINDOW_SEC and String(item.get("text", "")) != "":
			lines.append({"n": n, "t": float(item.get("t", 0.0)), "who": String(item.get("who", "")),
					"kind": "phrase" if String(item.get("kind", "")) == "phrase" else "text",
					"text": String(item.get("text", "")).left(TEXT_MAX)})
	seq = int(old.get("seq", 0))
	_seen = int(_read(dir() + "verdict.json").get("id", 0))


# ------------------------------------------------------------------ РЕПЛИКИ

## Чат хоста пропустил сообщение игрока: text — то, что увидели игроки (после фильтра).
static func heard(uid: int, peer: int, text_kind: bool, text: String) -> void:
	if instance != null and is_instance_valid(instance):
		instance.add_line(uid, peer, text_kind, text)


func add_line(uid: int, peer: int, text_kind: bool, text: String) -> void:
	var body: String = text.strip_edges().left(TEXT_MAX)
	if body == "":
		return
	serial += 1
	lines.append({"n": serial, "t": Time.get_unix_time_from_system(), "who": token(world_id(), uid, peer),
			"kind": "text" if text_kind else "phrase", "text": body})
	while lines.size() > LINES_MAX:
		lines.remove_at(0)
	_dirty = true


## Метка говорящего в окне: начало хэша от имени мира и uid. У профиля без uid — номер
## соединения: такая метка живёт, пока игрок не вышел.
static func token(world: String, uid: int, peer: int) -> String:
	if uid == 0:
		return "p%d" % peer
	return ("%s:%d" % [world, uid]).sha256_text().left(TOKEN_LEN)


## Раз в кадр: записать окно, если в нём новое, и прочитать решение службы.
func tick(now: float) -> void:
	if not lines.is_empty() and Time.get_unix_time_from_system() - float(lines[0]["t"]) >= WINDOW_SEC:
		_dirty = true        # старые реплики пора убрать и из файла
	if _dirty and now - _flushed >= FLUSH_SEC:
		flush()
		_flushed = now
	if now - _polled >= POLL_SEC:
		_polled = now
		poll()


## Записать окно на диск. false — папка не пишется.
func flush() -> bool:
	var unix: float = Time.get_unix_time_from_system()
	while not lines.is_empty() and unix - float(lines[0]["t"]) >= WINDOW_SEC:
		lines.remove_at(0)
	seq += 1
	_dirty = false
	return _write(dir() + "window.json", JSON.stringify({
		"version": VERSION, "world": world_id(), "seq": seq, "t": int(unix),
		"mode": MODE_KEYS[mode], "lines": lines,
	}, "\t"))


# ------------------------------------------------------------------ РЕШЕНИЕ СЛУЖБЫ

## Прочитать решение службы; новое — объявить в журнале сервера. Возвращает, сколько советов взято.
func poll() -> int:
	var v: Dictionary = _read(dir() + "verdict.json")
	var id: int = int(v.get("id", 0))
	if id <= _seen:
		return 0
	_seen = id
	var taken: int = 0
	var list = v.get("verdicts", [])
	if not (list is Array):
		return 0
	for raw in list:
		if taken >= VERDICTS_MAX:
			break
		var a: Dictionary = check(raw)
		if a.is_empty():
			continue
		a["id"] = id
		a["nick"] = nick_of(String(a["who"]))
		advice.append(a)
		taken += 1
		_announce(a)
	return taken


## Один пункт решения в проверенном виде ({} — это не решение: службе мир верит не на слово).
static func check(raw) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var who: String = String(raw.get("who", ""))
	var category: String = String(raw.get("category", ""))
	var step: String = String(raw.get("step", ""))
	var conf = raw.get("confidence", null)
	if who == "" or who.length() > 24 or not CATEGORY_NAMES.has(category) or not STEP_NAMES.has(step) \
			or not (conf is float or conf is int):
		return {}
	var why: String = ""
	for ch in String(raw.get("why", "")).left(WHY_MAX):
		why += " " if ch.unicode_at(0) < 32 else ch
	return {"who": who, "category": category, "confidence": clampf(float(conf), 0.0, 1.0), "why": why.strip_edges(),
			"step": step, "owner": bool(raw.get("owner", false))}


## Ник игрока с такой меткой, если он сейчас в мире ("" — вышел).
func nick_of(who: String) -> String:
	for id in Net.peers:
		var info: Dictionary = Net.peers[id]
		if token(world_id(), int(info.get("uid", 0)), int(id)) == who:
			return String(info.get("nick", ""))
	return ""


## Совет модератора — в журнал сервера и в log.jsonl. Игрокам ничего не говорится.
func _announce(a: Dictionary) -> void:
	var nick: String = String(a["nick"])
	var why: String = String(a["why"]).trim_suffix(".")
	print("МОДЕРАТОР: совет — %s: %s (уверенность %.2f).%s Ступень: %s.%s" % [
			nick if nick != "" else "игрок, который уже вышел", String(CATEGORY_NAMES[a["category"]]),
			float(a["confidence"]), " Почему: %s." % why if why != "" else "", String(STEP_NAMES[a["step"]]),
			" Нужен взгляд взрослого." if bool(a["owner"]) else ""])
	_log({"event": "advice", "id": int(a["id"]), "who": String(a["who"]), "category": String(a["category"]),
			"confidence": float(a["confidence"]), "step": String(a["step"]), "online": nick != ""})


func _log(event: Dictionary) -> void:
	var folder: String = dir()
	if folder == "":
		return
	DirAccess.make_dir_recursive_absolute(_os(folder))
	var path: String = folder + "log.jsonl"
	var f: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) \
			else FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	var line: Dictionary = {"t": int(Time.get_unix_time_from_system())}
	line.merge(event)
	f.store_line(JSON.stringify(line))
	f.close()


# ------------------------------------------------------------------ ФАЙЛЫ

static func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## Путь ОС для make_dir_recursive_absolute и rename_absolute (user:// они не понимают).
static func _os(path: String) -> String:
	return ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path


static func _read(path: String) -> Dictionary:
	if path == "" or not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## Записать файл целиком: сначала рядом, потом переименовать — служба не прочтёт половину.
static func _write(path: String, text: String) -> bool:
	DirAccess.make_dir_recursive_absolute(_os(path.get_base_dir()))
	var tmp: String = path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	if DirAccess.rename_absolute(_os(tmp), _os(path)) == OK:
		return true
	# Переименовать не вышло (файл занят читателем) — пишем прямо: читатель кривой файл пропустит.
	DirAccess.remove_absolute(_os(tmp))
	var direct: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if direct == null:
		return false
	direct.store_string(text)
	direct.close()
	return true
