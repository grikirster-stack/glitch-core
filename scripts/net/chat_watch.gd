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
##   <папка созвездия>/moderation/<имя мира>/reports.jsonl — жалобы игроков со словами реплики
##
## В окне — реплики после фильтра слов, такие, какими их увидели игроки, и метка говорящего
## вместо ника: начало хэша от имени мира и uid. Одна и та же метка — один и тот же игрок, и
## после перезапуска сервера тоже; ника, uid и адреса по ней не узнать. Готовые фразы в окне
## есть — как фон разговора; судит служба только свой текст.
##
## Что мир делает с решением, задаёт флаг --moderator=:
##   act (по умолчанию) — обезвреживает: игрок, про которого так решила служба, «замурлыкан» —
##           десять минут или сутки его слова слышны всем мурчанием (ChatFilter.purr), готовые
##           фразы он говорит как обычно. Ему самому — одна строка, почему. Никого не выгоняют
##           и не банят: это решение человека (ADR-014, слой 6);
##   advise — только слушает: решение идёт в журнал сервера строкой «МОДЕРАТОР: совет — …» и
##           в log.jsonl, игрокам ничего не говорится;
##   off   — окна нет.
## Срок замурлыкивания мир помнит сам (sanctions.json): он переживает перезаход и перезапуск.
## Узел есть только у выделенного сервера в созвездии, где разрешён свой текст. Службы рядом
## нет — нет и решений: мир работает как без модератора.
##
## Цензор (ADR-014, § 3.6). Кроме разговора целиком служба читает каждую реплику со своим
## текстом и отвечает про неё одну — быстро, за секунду-другую:
##
##   <папка созвездия>/moderation/<имя мира>/lines.json  — ответы про реплики и «я жива» (пишет служба)
##
## Пока служба жива, чат хоста придерживает реплику до её ответа (ChatHold, не дольше
## --moderator-hold= секунд, по умолчанию три): обидная уходит всем мурчанием, и никто её не
## видит. Ответ опоздал — реплика ушла как есть, а мир правит её у тех, кто её получил
## (NetChat.line_verdict, кадр CHAT.FIX). В режиме advise реплики не придерживаются и не
## правятся: ответ цензора ложится только в журнал.
##
## Цензор замолчал (ADR-014, § 3.12, решение владельца). Мир, которому велено действовать
## (act) и где цензор включён (служба пишет lines.json и не говорит в нём «off»), без цензора
## свой текст не пускает: кончился предел подписки, модель не отвечает, службу остановили —
## игроки говорят готовыми фразами, пока цензор не вернётся (text_closed). Тому, кто пишет, —
## одна строка, почему. Цензор не включён — у службы нет ключа, быстрый проход выключен,
## службы не было никогда — мир работает как раньше: там защищает фильтр слов.

enum Mode { OFF, ADVISE, ACT }
const MODE_KEYS: PackedStringArray = ["off", "advise", "act"]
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
	"none": "ничего не делать", "remind": "напомнить про личное", "warn": "сказать, что так не надо",
	"purr10": "замурлыкать на 10 минут", "purr_day": "замурлыкать на сутки",
}
## Причины жалобы словами журнала (ChatRules.REPORT_KEYS).
# i18n: нет
const REPORT_NAMES: Dictionary = {
	"rude": "грубит", "personal": "выспрашивает личное", "scare": "пугает", "other": "другое",
}
## Жалоб в окне разговора — не больше стольких последних.
const REPORTS_MAX: int = 8
## Файл жалоб длиннее — прежний уходит в reports.1.jsonl (в нём текст детского чата).
const REPORTS_BYTES: int = 1 << 20
## Сколько мир хранит то, что пишет сам: жалобы (в них слова детей) и журнал того, что он
## сделал по решениям службы (docs/privacy.md). Старше — стирает: при запуске и дальше раз в
## сутки. Служба-модератор делает то же со своим журналом и с жалобами — но она стоит не на
## каждом сервере.
const KEEP_SEC: float = 30.0 * 86400.0
const PRUNE_SEC: float = 86400.0
## На сколько секунд замурлыкивает ступень.
const PURR_SEC: Dictionary = {"purr10": 600.0, "purr_day": 86400.0}
# Что мир говорит игроку (режим act). Строки без подстановок: их целиком переводит игра
# получателя (docs/adr/0013-localization.md).
const NOTE_WARN: String = "Так говорить в игре не надо: котики тут дружат"   # i18n: таблица
const NOTE_PURR_10: String = "Так говорить в игре нельзя. Десять минут твои слова будут мурчанием"   # i18n: таблица
const NOTE_PURR_DAY: String = "Так говорить в игре нельзя. До завтра твои слова будут мурчанием"   # i18n: таблица
## Цензор замурлыкал одну реплику: что сказать тому, кто её написал.
const NOTE_LINE: String = "Эти слова прозвучали мурчанием: так говорить в игре не надо"   # i18n: таблица
const NOTE_LINE_SELF: String = "Эти слова прозвучали мурчанием: не рассказывай о себе в чате"   # i18n: таблица
## Реплику цензор пересказал по-кошачьи (CatRetell): дело осталось, грубость ушла.
const NOTE_RETOLD: String = "Кот-цензор пересказал твои слова мягче: грубить в игре не надо"   # i18n: таблица
## Владелец сервера снял срок замурлыкивания (constellation.py pardon).
const NOTE_PARDON: String = "Твои слова снова слышны как обычно"   # i18n: таблица
## Цензор молчит — свой текст закрыт (text_closed): что сказать тому, кто его написал.
const NOTE_REST: String = "Кот-цензор отдыхает. Пока говори готовыми фразами"   # i18n: таблица

## Как часто читать ответы цензора, пока их ждёт хоть одна реплика, с.
const LINE_POLL_SEC: float = 0.2
## Служба не подавала голоса дольше — цензора нет: реплики не придерживаются.
const ALIVE_SEC: float = 15.0
## Сколько секунд мир ждёт ответа про реплику (дольше ChatHold.FIX_SEC смысла нет).
const LINE_WAIT_SEC: float = 100.0
## Придержать реплику можно не дольше, с (флаг --moderator-hold=).
const HOLD_MAX: float = 8.0

## Узел этого сервера (null — модератора нет): чат зовёт heard() без поиска по дереву.
static var instance: ChatWatch = null
## Сценарии: папка обмена и имя мира без созвездия ("" — по созвездию).
static var test_dir: String = ""
static var test_id: String = ""

var mode: int = Mode.ACT
## Сколько секунд чат придерживает реплику, пока ждёт цензора (--moderator-hold=).
var hold_sec: float = ChatHold.HOLD_SEC
## Когда служба в последний раз подала голос (секунды Unix; 0 — ни разу) и просит ли она
## придерживать реплики: при сбое модели или исчерпанном пределе — нет.
var censor_alive: float = 0.0
var censor_hold: bool = false
## Цензор здесь включён: в папке мира лежит lines.json службы, и в нём нет «off» (так служба
## говорит, что у неё нет ключа или быстрый проход выключен). Такой мир цензора ждёт — и без
## него свой текст закрывает (text_closed). Файла нет — службы не было: защищает фильтр слов.
var censor_known: bool = false
## Почему цензор молчит — словами службы, для журнала сервера ("" — не сказано).
var censor_why: String = ""
## Реплики, про которые ждём ответа цензора: номер в окне → когда сказана (секунды Unix).
var line_wait: Dictionary = {}
## Грубые реплики, которые цензор ещё может пересказать по-кошачьи (CatRetell): номер в окне →
## когда пришёл ответ «грубая». Пересказ — второй шаг службы: он приходит следом.
var retell_wait: Dictionary = {}
## Столько секунд мир ждёт пересказ после ответа «грубая»: дольше реплику уже прочли мурчанием.
const RETELL_WAIT_SEC: float = 12.0
## Ответы цензора про реплики, которые мир получил: [{n, bad, category, who}].
var line_advice: Array = []
## Жалобы игроков (ADR-014, § 3.7): [{t, from, on, reason, n}] — метки вместо ников, n — номер
## реплики в окне (0 — жалоба на игрока). Лежат в окне: служба по жалобе читает его сразу.
var reports: Array = []
## Реплики окна: [{n, t, who, kind, text}], по возрастанию n.
var lines: Array = []
## Номер последней реплики и номер записи окна на диск.
var serial: int = 0
var seq: int = 0
## Советы модератора, которые мир получил: [{id, who, category, confidence, why, step, owner, nick}].
var advice: Array = []
## Кто замурлыкан: метка игрока → до какого времени (секунды Unix). Лежит и в sanctions.json.
## Файл главнее памяти: владелец сервера снимает срок, убирая запись из файла
## (constellation.py pardon), — мир перечитывает его вместе с решениями службы.
var purred: Dictionary = {}
## Метка игрока в мире (token) → его метка для запрета входа (PlayerTag): по ней владелец
## сервера закрывает вход (BanList), и она одна во всех мирах созвездия. Идёт в запись жалобы
## и в журнал решений — в окно разговора и к модели не попадает.
var ban_tags: Dictionary = {}
const BAN_TAGS_MAX: int = 256

var _dirty: bool = false
var _flushed: float = -1.0e9
var _polled: float = -1.0e9
var _seen: int = -1          ## номер последнего прочитанного решения службы
var _lines_polled: float = -1.0e9
var _report_new: bool = false   ## пришла жалоба: окно пишется сразу
var _closed_said: int = -1      ## что журнал сервера знает про свой текст: 1 — закрыт, 0 — открыт, −1 — ничего
var _pruned: float = -1.0e9     ## когда (по часам tick) в последний раз стирали старые записи


# ------------------------------------------------------------------ ЗАПУСК

## Режим по флагу --moderator=off|advise|act; без флага — «действует»: защищает цензор, а не
## запреты (решение владельца, ADR-014, § 3.5). Непонятное значение — «советует»: осторожнее.
static func mode_from(args: PackedStringArray) -> int:
	for a in args:
		if a.begins_with("--moderator="):
			var m: int = MODE_KEYS.find(a.substr(12).strip_edges().to_lower())
			return m if m >= 0 else Mode.ADVISE
	return Mode.ACT


## Сколько секунд придерживать реплику: флаг --moderator-hold= (0 — не придерживать, только
## править задним числом); без флага — ChatHold.HOLD_SEC.
static func hold_from(args: PackedStringArray) -> float:
	for a in args:
		if a.begins_with("--moderator-hold="):
			var raw: String = a.substr(17).strip_edges()
			return clampf(raw.to_float(), 0.0, HOLD_MAX) if raw.is_valid_float() else ChatHold.HOLD_SEC
	return ChatHold.HOLD_SEC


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
	watch.hold_sec = hold_from(args)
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
	var saved_reports = old.get("reports", [])
	if saved_reports is Array:
		for item in saved_reports:
			if item is Dictionary and now - float(item.get("t", 0.0)) < WINDOW_SEC and REPORT_NAMES.has(String(item.get("reason", ""))):
				reports.append({"t": float(item.get("t", 0.0)), "from": String(item.get("from", "")),
						"on": String(item.get("on", "")), "reason": String(item.get("reason", "")), "n": int(item.get("n", 0))})
	_seen = int(_read(dir() + "verdict.json").get("id", 0))
	poll_lines()                 # жива ли служба — знать до первой реплики
	var saved = _read(dir() + "sanctions.json").get("purr", {})
	if saved is Dictionary:
		for who in saved:
			if (saved[who] is float or saved[who] is int) and float(saved[who]) > now:
				purred[String(who)] = float(saved[who])


# ------------------------------------------------------------------ РЕПЛИКИ

## Чат хоста пропустил сообщение игрока: text — оно после фильтра слов. Возвращает номер
## реплики в окне (0 — окна нет): по нему придёт ответ цензора.
static func heard(uid: int, peer: int, text_kind: bool, text: String) -> int:
	if instance != null and is_instance_valid(instance):
		return instance.add_line(uid, peer, text_kind, text)
	return 0


func add_line(uid: int, peer: int, text_kind: bool, text: String) -> int:
	var body: String = text.strip_edges().left(TEXT_MAX)
	if body == "":
		return 0
	serial += 1
	var unix: float = Time.get_unix_time_from_system()
	lines.append({"n": serial, "t": unix, "who": _known(uid, peer),
			"kind": "text" if text_kind else "phrase", "text": body})
	while lines.size() > LINES_MAX:
		lines.remove_at(0)
	_dirty = true
	if text_kind and censor_on():
		line_wait[serial] = unix     # про эту реплику ответит цензор: окно пишем сразу
	return serial


## Чат хоста принял жалобу: кто (uid и соединение), на кого, причина (ChatRules.REPORT_KEYS),
## номер реплики в окне (0 — жалоба на игрока) и её слова после фильтра.
static func reported(from_uid: int, from_peer: int, on_uid: int, on_peer: int, reason: String, n: int, text: String) -> void:
	if instance != null and is_instance_valid(instance):
		instance.add_report(from_uid, from_peer, on_uid, on_peer, reason, n, text)


## Жалоба — в окно разговора (без слов: они там уже есть) и в файл жалоб мира, со словами.
## Ников и uid нет и тут: метки.
func add_report(from_uid: int, from_peer: int, on_uid: int, on_peer: int, reason: String, n: int, text: String) -> void:
	if not REPORT_NAMES.has(reason):
		return
	var item: Dictionary = {"t": Time.get_unix_time_from_system(), "from": _known(from_uid, from_peer),
			"on": _known(on_uid, on_peer), "reason": reason, "n": n}
	reports.append(item)
	while reports.size() > REPORTS_MAX:
		reports.remove_at(0)
	_dirty = true
	_report_new = true
	var record: Dictionary = item.duplicate()
	record["t"] = int(item["t"])
	record["text"] = text.strip_edges().left(TEXT_MAX)
	# Для владельца сервера: метка, по которой этому игроку закрывают вход (в окне её нет).
	record["tag"] = String(ban_tags.get(String(item["on"]), ""))
	var path: String = dir() + "reports.jsonl"
	if FileAccess.file_exists(path):
		var old: FileAccess = FileAccess.open(path, FileAccess.READ)
		var big: bool = old != null and old.get_length() > REPORTS_BYTES
		if old != null:
			old.close()
		if big:
			DirAccess.remove_absolute(_os(dir() + "reports.1.jsonl"))
			DirAccess.rename_absolute(_os(path), _os(dir() + "reports.1.jsonl"))
	_append(path, record)


## Убрать из файлов, которые пишет мир, записи старше KEEP_SEC: жалобы и журнал решений.
## Возвращает, сколько записей убрано.
func prune_old() -> int:
	if dir() == "":
		return 0
	var dropped: int = 0
	var now: float = Time.get_unix_time_from_system()
	for leaf in ["reports.jsonl", "reports.1.jsonl", "log.jsonl"]:
		var path: String = dir() + leaf
		if not FileAccess.file_exists(path):
			continue
		var kept: PackedStringArray = PackedStringArray()
		var rows: PackedStringArray = FileAccess.get_file_as_string(path).split("\n", false)
		var json: JSON = JSON.new()
		for row in rows:
			# Строка не читается — хранить её незачем. Разбор — без строки об ошибке в журнале.
			if json.parse(row) == OK and json.data is Dictionary \
					and now - float((json.data as Dictionary).get("t", 0.0)) < KEEP_SEC:
				kept.append(row)
		if kept.size() == rows.size():
			continue
		dropped += rows.size() - kept.size()
		if kept.is_empty():
			DirAccess.remove_absolute(_os(path))
		else:
			_write(path, "\n".join(kept) + "\n")
	return dropped


## Служба рядом и недавно подавала голос.
func censor_on() -> bool:
	return censor_alive > 0.0 and Time.get_unix_time_from_system() - censor_alive < ALIVE_SEC


## Правит ли этот сервер реплики по слову цензора: режим act и живая служба. Чат хоста
## спрашивает перед каждой репликой со своим текстом.
static func acting() -> bool:
	return instance != null and is_instance_valid(instance) and instance.mode == Mode.ACT and instance.censor_on()


## Свой текст сейчас закрыт: этот сервер цензору верит (act), цензор здесь включён, а сейчас
## молчит — исчерпан предел, модель не отвечает, служба остановлена. Игроки говорят готовыми
## фразами (ADR-014, § 3.12). Чат хоста спрашивает перед каждой репликой со своим текстом.
static func text_closed() -> bool:
	return instance != null and is_instance_valid(instance) and instance.censor_resting()


func censor_resting() -> bool:
	return mode == Mode.ACT and censor_known and not censor_on()


## Сколько секунд придержать реплику до ответа цензора (0 — не придерживать).
static func wait_sec() -> float:
	if not acting() or not instance.censor_hold:
		return 0.0
	return instance.hold_sec


## Метка говорящего в окне: начало хэша от имени мира и uid. У профиля без uid — номер
## соединения: такая метка живёт, пока игрок не вышел.
static func token(world: String, uid: int, peer: int) -> String:
	if uid == 0:
		return "p%d" % peer
	return ("%s:%d" % [world, uid]).sha256_text().left(TOKEN_LEN)


## Метка игрока в этом мире; заодно мир запоминает его метку для запрета входа (ban_tags).
## У профиля без uid её нет: закрыть вход такому игроку нельзя.
func _known(uid: int, peer: int) -> String:
	var who: String = token(world_id(), uid, peer)
	if uid != 0 and not ban_tags.has(who):
		var tag: String = PlayerTag.of(Net.tag_secret(), uid)
		if tag != "":
			if ban_tags.size() >= BAN_TAGS_MAX:
				ban_tags.erase(ban_tags.keys()[0])
			ban_tags[who] = tag
	return who


## Раз в кадр: записать окно, если в нём новое, и прочитать решение службы. Пока хоть одна
## реплика ждёт цензора, окно пишется сразу, а ответы читаются часто: её держит чат.
func tick(now: float) -> void:
	if not lines.is_empty() and Time.get_unix_time_from_system() - float(lines[0]["t"]) >= WINDOW_SEC:
		_dirty = true        # старые реплики пора убрать и из файла
	var urgent: bool = not line_wait.is_empty() or not retell_wait.is_empty()
	if _dirty and (urgent or _report_new or now - _flushed >= FLUSH_SEC):
		flush()
		_flushed = now
	if now - _polled >= POLL_SEC:
		_polled = now
		poll()
	if now - _lines_polled >= (LINE_POLL_SEC if urgent else POLL_SEC):
		_lines_polled = now
		poll_lines()
	if now - _pruned >= PRUNE_SEC:
		_pruned = now
		prune_old()


## Записать окно на диск. false — папка не пишется.
func flush() -> bool:
	var unix: float = Time.get_unix_time_from_system()
	while not lines.is_empty() and unix - float(lines[0]["t"]) >= WINDOW_SEC:
		lines.remove_at(0)
	while not reports.is_empty() and unix - float(reports[0]["t"]) >= WINDOW_SEC:
		reports.remove_at(0)
	seq += 1
	_dirty = false
	_report_new = false
	return _write(dir() + "window.json", JSON.stringify({
		"version": VERSION, "world": world_id(), "seq": seq, "t": int(unix),
		"mode": MODE_KEYS[mode], "lines": lines, "reports": reports,
	}, "\t"))


# ------------------------------------------------------------------ РЕШЕНИЕ СЛУЖБЫ

## Прочитать решение службы; новое — объявить в журнале сервера. Возвращает, сколько советов взято.
func poll() -> int:
	_reload_sanctions()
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
		if mode == Mode.ACT:
			act(a)
	return taken


## Прочитать ответы цензора про отдельные реплики (lines.json) и его «я жива». Возвращает,
## сколько ответов взято.
func poll_lines() -> int:
	var v: Dictionary = _read(dir() + "lines.json")
	var alive = v.get("alive", 0.0)
	censor_alive = float(alive) if (alive is float or alive is int) else 0.0
	censor_hold = censor_on() and v.get("hold", false) == true
	# Файл есть — служба здесь работает; файла нет — её не было (или её убрали вместе с папкой).
	# Файл, который не прочитался (служба как раз его пишет), ничего не меняет.
	if not v.is_empty():
		# «off» — цензор не включён: у службы нет ключа или быстрый проход выключили. Его не ждём.
		censor_known = v.get("off", false) != true
		censor_why = String(v["why"]).left(WHY_MAX) if v.get("why", null) is String else ""
	elif not FileAccess.file_exists(dir() + "lines.json"):
		censor_known = false
	_say_closed()
	var taken: int = 0
	var list = v.get("verdicts", [])
	var unix: float = Time.get_unix_time_from_system()
	if list is Array:
		for raw in list:
			var a: Dictionary = check_line(raw)
			if a.is_empty():
				continue
			var n: int = int(a["n"])
			if line_wait.has(n):
				line_wait.erase(n)
				taken += 1
				_line_verdict(a)
				# Грубую реплику служба следом попробует пересказать: ждём пересказ.
				if bool(a["bad"]) and String(a["say"]) == "" and CatRetell.CATEGORIES.has(String(a["category"])):
					retell_wait[n] = unix
			elif retell_wait.has(n) and String(a["say"]) != "":
				retell_wait.erase(n)
				taken += 1
				_line_retold(a)
			# иначе — не ответ или про эту реплику уже отвечено
	# Реплику, про которую цензор так и не ответил, больше не ждём; пересказ — тоже.
	for n in line_wait.keys():
		if unix - float(line_wait[n]) > LINE_WAIT_SEC:
			line_wait.erase(n)
	for n in retell_wait.keys():
		if unix - float(retell_wait[n]) > RETELL_WAIT_SEC:
			retell_wait.erase(n)
	return taken


## Журнал сервера: свой текст закрылся или открылся — одной строкой на перемену. О том, что
## он открыт с самого запуска, не пишем: это обычное дело.
func _say_closed() -> void:
	var closed: int = int(censor_resting())
	if closed == _closed_said:
		return
	if closed == 1:
		# i18n: нет — журнал сервера
		print("МОДЕРАТОР: цензор молчит%s — свой текст закрыт: игроки говорят готовыми фразами. Открыть его без цензора — флаг мира --moderator=off"
				% ((" (%s)" % censor_why) if censor_why != "" else ""))
	elif _closed_said == 1:
		# i18n: нет — журнал сервера
		print("МОДЕРАТОР: %s — свой текст открыт" % ("цензор снова читает реплики" if censor_on() else "цензора здесь больше не ждут"))
	_closed_said = closed


## Ответ цензора про одну реплику в проверенном виде: {n, bad, category, say} или {}. say —
## пересказ по-кошачьи, как его прислала служба: с репликой его сверяет _line_verdict.
static func check_line(raw) -> Dictionary:
	if not (raw is Dictionary) or not (raw.get("n", null) is float or raw.get("n", null) is int):
		return {}
	var n: int = int(raw["n"])
	var v: String = String(raw.get("v", ""))
	var category: String = String(raw.get("category", ""))
	if n <= 0 or (v != "ok" and v != "bad") or (v == "bad" and not CATEGORY_NAMES.has(category)):
		return {}
	var say: String = String(raw["say"]).left(TEXT_MAX) if v == "bad" and raw.get("say", null) is String else ""
	return {"n": n, "bad": v == "bad", "category": category if v == "bad" else "", "say": say}


## Ответ цензора про реплику: в журнал, а в режиме act — чату хоста (он её придержал или
## уже разослал).
func _line_verdict(a: Dictionary) -> void:
	var n: int = int(a["n"])
	var who: String = ""
	var said: String = ""
	for line in lines:
		if int(line["n"]) == n:
			who = String(line["who"])
			said = String(line["text"])
	a["who"] = who
	# Пересказ по-кошачьи (CatRetell): годится, только если модель не сказала за ребёнка ничего
	# своего. Не годится или его нет — реплика мурчит целиком.
	a["say"] = CatRetell.fix(said, String(a.get("say", "")), String(a["category"])) if bool(a["bad"]) and said != "" else ""
	line_advice.append(a)
	while line_advice.size() > LINES_MAX:
		line_advice.remove_at(0)
	if bool(a["bad"]):
		var nick: String = nick_of(who) if who != "" else ""
		var retold: bool = String(a["say"]) != ""
		print("МОДЕРАТОР: цензор — %s: %s. %s" % [nick if nick != "" else "игрок, который уже вышел",
				String(CATEGORY_NAMES[a["category"]]),
				("Реплика пересказана." if retold else "Реплика замурлыкана.") if mode == Mode.ACT   # i18n: нет — журнал
				else ("Совет: пересказать реплику." if retold else "Совет: замурлыкать реплику.")])   # i18n: нет
		_log({"event": "line", "n": n, "who": who, "category": String(a["category"]), "acted": mode == Mode.ACT,
				"retold": retold})
	if mode == Mode.ACT:
		NetChat.line_verdict(n, bool(a["bad"]), String(a["category"]), String(a["say"]))


## Пересказ пришёл следом за ответом «грубая»: реплика уже звучит мурчанием — годный пересказ
## (CatRetell) сменит его у всех. Негодный мир не берёт: реплика остаётся мурчанием.
func _line_retold(a: Dictionary) -> void:
	var n: int = int(a["n"])
	var who: String = ""
	var said: String = ""
	for line in lines:
		if int(line["n"]) == n:
			who = String(line["who"])
			said = String(line["text"])
	var say: String = CatRetell.fix(said, String(a["say"]), String(a["category"])) if said != "" else ""
	if say == "":
		return
	for known in line_advice:
		if int(known["n"]) == n:
			known["say"] = say
	var nick: String = nick_of(who) if who != "" else ""
	print("МОДЕРАТОР: цензор — %s: %s" % [nick if nick != "" else "игрок, который уже вышел",
			"реплика пересказана." if mode == Mode.ACT else "совет: пересказать реплику."])   # i18n: нет — журнал
	_log({"event": "retell", "n": n, "who": who, "acted": mode == Mode.ACT})
	if mode == Mode.ACT:
		NetChat.line_retold(n, say)


## Что сказать игроку, чью реплику цензор замурлыкал или (retold) пересказал.
static func line_note(category: String, retold: bool = false) -> String:
	if retold:
		return NOTE_RETOLD
	return NOTE_LINE_SELF if category == "overshare" else NOTE_LINE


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
	var peer: int = peer_of(who)
	return String(Net.peers[peer].get("nick", "")) if peer != 0 else ""


## Номер соединения игрока с такой меткой (0 — его сейчас нет в мире).
func peer_of(who: String) -> int:
	for id in Net.peers:
		var info: Dictionary = Net.peers[id]
		if token(world_id(), int(info.get("uid", 0)), int(id)) == who:
			return int(id)
	return 0


# ------------------------------------------------------------------ ЗАМУРЛЫКИВАНИЕ

## Сделать по совету (режим act): напомнить, сказать «так не надо» или замурлыкать. Игрока не
## выгоняют и не банят: его слова на время становятся мурчанием. Возвращает, что сделано.
func act(a: Dictionary) -> String:
	var who: String = String(a["who"])
	var step: String = String(a["step"])
	var note: String = ""
	match step:
		"remind":
			note = ChatRules.NOTE_PERSONAL
		"warn":
			note = NOTE_WARN
		"purr10", "purr_day":
			var until: float = Time.get_unix_time_from_system() + float(PURR_SEC[step])
			purred[who] = maxf(float(purred.get(who, 0.0)), until)
			_save_sanctions()
			note = NOTE_PURR_10 if step == "purr10" else NOTE_PURR_DAY
		_:
			return ""
	var peer: int = peer_of(who)
	if peer != 0:
		NetChat.tell_peer(peer, note)
	print("МОДЕРАТОР: сделано — %s: %s" % [String(a["nick"]) if String(a["nick"]) != "" else "игрок, который уже вышел",
			String(STEP_NAMES[step])])
	_log({"event": "act", "id": int(a["id"]), "who": who, "step": step, "told": peer != 0})
	return step


## Сколько секунд игрок ещё замурлыкан (0 — нет): чат хоста спрашивает перед каждым сообщением.
static func purr_left(uid: int, peer: int) -> float:
	if instance == null or not is_instance_valid(instance) or instance.purred.is_empty():
		return 0.0
	var who: String = token(world_id(), uid, peer)
	if not instance.purred.has(who):
		return 0.0
	var left: float = float(instance.purred[who]) - Time.get_unix_time_from_system()
	if left <= 0.0:
		instance.purred.erase(who)
		instance._save_sanctions()
		return 0.0
	return left


func _save_sanctions() -> void:
	var now: float = Time.get_unix_time_from_system()
	for who in purred.keys():
		if float(purred[who]) <= now:
			purred.erase(who)
	_write(dir() + "sanctions.json", JSON.stringify({"version": VERSION, "purr": purred}, "\t"))


## Срок замурлыкивания снимает человек: модель могла ошибиться, а сутки мурчания — долго.
## Владелец сервера убирает запись из sanctions.json (constellation.py pardon), мир замечает
## это без перезапуска: кого в файле больше нет, тот снова говорит словами. Файл не читается —
## остаётся то, что мир помнит. Возвращает, со скольких игроков срок снят.
func _reload_sanctions() -> int:
	if purred.is_empty():
		return 0
	var saved = _read(dir() + "sanctions.json").get("purr", null)
	if not (saved is Dictionary):
		return 0
	var lifted: int = 0
	for who in purred.keys():
		if (saved as Dictionary).has(who):
			continue
		purred.erase(who)
		lifted += 1
		var peer: int = peer_of(String(who))
		if peer != 0:
			NetChat.tell_peer(peer, NOTE_PARDON)
		print("МОДЕРАТОР: срок снят владельцем сервера — %s" % (nick_of(String(who)) if peer != 0
				else "игрок, которого сейчас нет в мире"))
		_log({"event": "pardon", "who": String(who), "told": peer != 0})
	return lifted


## Совет модератора — в журнал сервера и в log.jsonl. Игрокам ничего не говорится.
func _announce(a: Dictionary) -> void:
	var nick: String = String(a["nick"])
	var why: String = String(a["why"]).trim_suffix(".")
	print("МОДЕРАТОР: совет — %s: %s (уверенность %.2f).%s Ступень: %s.%s" % [
			nick if nick != "" else "игрок, который уже вышел", String(CATEGORY_NAMES[a["category"]]),
			float(a["confidence"]), " Почему: %s." % why if why != "" else "", String(STEP_NAMES[a["step"]]),
			" Нужен взгляд взрослого." if bool(a["owner"]) else ""])
	_log({"event": "advice", "id": int(a["id"]), "who": String(a["who"]), "category": String(a["category"]),
			"confidence": float(a["confidence"]), "step": String(a["step"]), "online": nick != "",
			"owner": bool(a["owner"])})


## Запись в журнал мира. К метке игрока дописывается его метка для запрета входа, если мир
## её знает: сводка владельцу (constellation.py reports) называет её рядом с решением.
func _log(event: Dictionary) -> void:
	var line: Dictionary = {"t": int(Time.get_unix_time_from_system())}
	line.merge(event)
	var who: String = String(event.get("who", ""))
	if who != "" and ban_tags.has(who):
		line["tag"] = String(ban_tags[who])
	_append(dir() + "log.jsonl", line)


## Дописать строку JSON в конец файла папки обмена.
func _append(path: String, record: Dictionary) -> void:
	if dir() == "":
		return
	DirAccess.make_dir_recursive_absolute(_os(dir()))
	var f: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) \
			else FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(JSON.stringify(record))
	f.close()


# ------------------------------------------------------------------ ФАЙЛЫ

static func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## Путь ОС для make_dir_recursive_absolute и rename_absolute (user:// они не понимают).
static func _os(path: String) -> String:
	return ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path


## Файл папки обмена словарём ({} — файла нет или он не читается). Разбор — без строки об
## ошибке в журнале сервера: файл пишет другая программа, и застать его кривым — не событие.
static func _read(path: String) -> Dictionary:
	if path == "" or not FileAccess.file_exists(path):
		return {}
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	return json.data if json.data is Dictionary else {}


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
