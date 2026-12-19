class_name ServerDiary
extends Node
## Дневник сессий выделенного сервера (#1481, этап 2 #1479): что делал каждый игрок, — чтобы
## владелец видел, чем дети заняты в мире, и снимал показатели тестовой аудитории
## (tools/server/diary_report.py). Игрок вошёл — ему заводится тот же PlayDiary, что у записи
## прогона; вышел (или сервер останавливается) — строка JSON в user://diary/sessions.jsonl и
## строка в журнал сервера: «ДНЕВНИК: Аня — 23:10 · больше всего — строил (40 %) …».
##
## Что в записи: ник, метка игрока (хэш uid — по ней видно, что пришёл тот же; сам uid не
## пишется), мир, когда вошёл и вышел (unix), секунды по занятиям и местам, что строил, копал,
## рубил, делал, сажал, ел, с кем говорил, что впервые взял в лапы, гибели по причинам, сколько
## прошёл, глубже всего, самое долгое занятие. Текста чата нет. Окон сервер не видит — занятия
## «в окне» у него нет. Флаг --diary=off выключает (docs/server.md, docs/privacy.md).
##
## Журнал сервера читает владелец — строки не переводятся (tools/i18n/extract.py, SKIP_FILES).

const DIR: String = "user://diary/"
const FILE: String = "sessions.jsonl"
## Файл больше этого уходит в «.old» и начинается заново.
const FILE_MAX: int = 2 * 1024 * 1024
## Сессии короче — проба обновления сервера или заглянул на миг: не пишем.
const MIN_SEC: float = 30.0
## Версия записи: сводка читает и старые.
const VERSION: int = 1

## Писать ли дневник (флаг --diary=off — нет).
var enabled: bool = true
## Название мира — в каждую запись.
var world: String = ""
## Куда писать и с какой длины сессии (сценарии подставляют свои).
var dir: String = DIR
var min_sec: float = MIN_SEC
## Часы сессий, секунды: по умолчанию настоящие — длина сессии в минутах жизни, а не мира.
## Сценарии ставят время игры: они идут быстрее часов.
var clock: Callable = Callable()
## Открытые сессии: герой → {diary, from, t0, key, who}.
var _open: Dictionary = {}
## Записано сессий за этот запуск (сценарии, журнал).
var written: int = 0


## Флаг --diary=off|on из аргументов сервера; по умолчанию дневник ведётся.
static func wanted(args: PackedStringArray) -> bool:
	for a in args:
		if a.begins_with("--diary="):
			return a.substr(8) != "off"
	return true


## Метка игрока для записи: по ней видно, что пришёл тот же, а uid из неё не достать.
static func key_of(uid: int) -> String:
	return "%08x" % (hash([uid, "diary"]) & 0xFFFFFFFF) if uid != 0 else ""


func _ready() -> void:
	if not enabled:
		set_process(false)
		return
	Game.player_joined.connect(join)
	Game.player_left.connect(leave)
	tree_exiting.connect(close_all)


func path() -> String:
	return dir.path_join(FILE)


## Герой вошёл (хост): завести ему дневник.
func join(p) -> void:
	if not enabled or p == null or not is_instance_valid(p) or _open.has(p) or not Net.is_authority():
		return
	var d: PlayDiary = PlayDiary.new()
	d.hero = p
	d.start()
	var info: Dictionary = Net.peers.get(int(p.get("peer_id")), {})
	var uid: int = int(info.get("uid", p.get("net_uid")))
	_open[p] = {"diary": d, "from": int(Time.get_unix_time_from_system()), "t0": _now(),
			"key": key_of(uid), "who": String(p.get("nick"))}
	if p.has_signal("died") and not p.died.is_connected(_on_died):
		p.died.connect(_on_died.bind(p))


func _process(_delta: float) -> void:
	for p in _open.keys():
		if not is_instance_valid(p):
			continue
		var s: Dictionary = _open[p]
		var d: PlayDiary = s["diary"]
		d.tick(_now() - float(s["t0"]), "")
		d.out.clear()   # строки событий сервер не печатает: в журнал — только итог сессии


func _on_died(p) -> void:
	if _open.has(p) and is_instance_valid(p):
		(_open[p]["diary"] as PlayDiary).died(String(p.get("death_cause")))


## Герой вышел: запись сессии в файл и строка в журнал. Итог — запись ({} — не писали).
func leave(p) -> Dictionary:
	if not _open.has(p):
		return {}
	var s: Dictionary = _open[p]
	_open.erase(p)
	var d: PlayDiary = s["diary"]
	d.stop()
	if is_instance_valid(p):
		d.tick(_now() - float(s["t0"]), "")
		if p.has_signal("died") and p.died.is_connected(_on_died):
			p.died.disconnect(_on_died)
	if d.t < min_sec:
		return {}
	var rec: Dictionary = d.record()
	rec["v"] = VERSION
	rec["who"] = String(s["who"])
	rec["key"] = String(s["key"])
	rec["world"] = world
	rec["from"] = int(s["from"])
	rec["to"] = int(Time.get_unix_time_from_system())
	_append(JSON.stringify(rec))
	written += 1
	var head: String = d.headline()
	print("ДНЕВНИК: %s — %s%s" % [String(s["who"]), PlayDiary.clock(d.t), "" if head == "" else " · " + head])
	return rec


func _now() -> float:
	return float(clock.call()) if clock.is_valid() else float(Time.get_ticks_msec()) / 1000.0


## Сервер останавливается: дописать все открытые сессии.
func close_all() -> void:
	for p in _open.keys():
		leave(p)


func _append(line: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var file_path: String = path()
	if FileAccess.file_exists(file_path):
		var old: FileAccess = FileAccess.open(file_path, FileAccess.READ)
		var size: int = old.get_length() if old != null else 0
		old = null
		if size > FILE_MAX:
			DirAccess.rename_absolute(file_path, file_path + ".old")
	var f: FileAccess = FileAccess.open(file_path, FileAccess.READ_WRITE if FileAccess.file_exists(file_path) else FileAccess.WRITE)
	if f == null:
		push_warning("ДНЕВНИК: не открыть %s" % file_path)
		return
	f.seek_end()
	f.store_line(line)
	f.close()
