extends ScenarioBase
## Окно разговора для модератора, этап М5 (docs/adr/0014-kids-safety.md, слой 9).
##  * узел окна есть только там, где есть папка обмена, свой текст в чате и флаг не выключил;
##  * метка говорящего — не ник и не uid: одна и та же у игрока в этом мире, другая в соседнем,
##    у профиля без uid — номер соединения;
##  * реплика после фильтра ложится в окно: в файле нет ни ника, ни uid; готовая фраза — фоном;
##  * окно пишется не на каждую реплику, а раз в две секунды; реплик в нём не больше шестидесяти
##    и не старше двадцати минут;
##  * решение службы: мир берёт только пункты по схеме, называет ник игрока, если он ещё в мире,
##    пишет совет в журнал — и больше ничего не делает; то же решение второй раз не объявляется;
##  * режим «замурлыкивает» (он и стоит без флага): по совету игрок замурлыкан на десять минут
##    или на сутки — срок только растёт, лежит в файле и переживает перезапуск; выгнать и
##    забанить служба мир попросить не может; срок вышел — игрока снова слышно словами;
##  * цензор (§ 3.6): служба отвечает про каждую реплику со своим текстом в lines.json и там же
##    говорит «я жива». Жива и мир ей верит — чат придерживает реплики, окно пишется сразу,
##    ответы читаются часто; молчит дольше пятнадцати секунд или просит не ждать — не
##    придерживает. Ответ не по схеме мир не берёт, один и тот же дважды — тоже;
##  * цензор замолчал (§ 3.12): мир, где служба работала, свой текст закрывает до её возвращения —
##    говорят готовыми фразами; мир без службы, режим «советует» и нарочно выключенный быстрый
##    проход текст не закрывают;
##  * жалоба (§ 3.7): ложится в окно разговора (метки, причина, номер реплики — без слов) и в
##    файл жалоб со словами реплики; окно с жалобой пишется сразу; жалоб в окне не больше
##    восьми и не старше двадцати минут; причины, которой нет, мир не берёт;
##  * после перезапуска сервера счёт реплик идёт дальше, прежнее решение заново не объявляется.

const WORLD: String = "poljana"
const UID_ANYA: int = 7391822045117
## Длинный, как у Ани: короткий uid (был 5512) сам собой встречался в цифрах времени записи
## ("t": 1797155129) — и проверки «uid в файле нет» падали в зависимости от секунды прогона (#998).
const UID_BORIS: int = 4406178835512

var _dir: String = ""
var _keep_dir: String = ""
var _keep_id: String = ""


func run() -> void:
	_dir = "user://chat_watch_scn_%d/" % OS.get_process_id()
	_keep_dir = ChatWatch.test_dir
	_keep_id = ChatWatch.test_id
	_wipe()
	ChatWatch.test_dir = _dir
	ChatWatch.test_id = WORLD
	_boot()
	_tokens()
	var watch: ChatWatch = ChatWatch.boot(PackedStringArray(["--moderator=advise"]), ChatRules.Mode.TEXT)
	add_child(watch)
	_window(watch)
	_limits(watch)
	_verdict(watch)
	_act(watch)
	_censor(watch)
	_reports(watch)
	watch.free()
	_restart()
	ChatWatch.test_dir = _keep_dir
	ChatWatch.test_id = _keep_id
	_wipe()
	finish()


func _file(leaf: String) -> String:
	return _dir + "moderation/%s/%s" % [WORLD, leaf]


func _text(leaf: String) -> String:
	return FileAccess.get_file_as_string(_file(leaf)) if FileAccess.file_exists(_file(leaf)) else ""


func _json(leaf: String) -> Dictionary:
	var parsed = JSON.parse_string(_text(leaf))
	return parsed if parsed is Dictionary else {}


func _put(leaf: String, data: Dictionary) -> void:
	var f: FileAccess = FileAccess.open(_file(leaf), FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()


## Дописать строки в начало файла папки обмена: так лежат самые старые записи.
func _prepend(leaf: String, rows: String) -> void:
	var rest: String = _text(leaf)
	var f: FileAccess = FileAccess.open(_file(leaf), FileAccess.WRITE)
	f.store_string(rows + rest)
	f.close()


func _wipe() -> void:
	var folder: String = ProjectSettings.globalize_path(_dir + "moderation/%s" % WORLD)
	for leaf in ["window.json", "window.json.tmp", "verdict.json", "lines.json", "log.jsonl", "reports.jsonl", "reports.1.jsonl",
			"sanctions.json", "sanctions.json.tmp"]:
		DirAccess.remove_absolute(folder + "/" + leaf)
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_dir + "moderation"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_dir))


# ------------------------------------------------------------------ ГДЕ ОКНО ЕСТЬ

func _boot() -> void:
	var on: ChatWatch = ChatWatch.boot(PackedStringArray(), ChatRules.Mode.TEXT)
	var off: ChatWatch = ChatWatch.boot(PackedStringArray(["--moderator=off"]), ChatRules.Mode.TEXT)
	var phrases: ChatWatch = ChatWatch.boot(PackedStringArray(), ChatRules.Mode.PHRASES)
	ok("окно разговора есть там, где разрешён свой текст; флаг --moderator=off и игра «только фразы» — без него",
			on != null and off == null and phrases == null)
	ok("без флага мир делает по слову службы: защищает цензор, а не запреты (ADR-014, § 3.5)",
			on != null and on.mode == ChatWatch.Mode.ACT
			and ChatWatch.mode_from(PackedStringArray(["--moderator=advise"])) == ChatWatch.Mode.ADVISE)
	ok("реплику придерживают три секунды; флаг --moderator-hold= меняет срок, но не больше восьми",
			on != null and is_equal_approx(on.hold_sec, ChatHold.HOLD_SEC) and is_equal_approx(ChatHold.HOLD_SEC, 3.0)
			and is_equal_approx(ChatWatch.hold_from(PackedStringArray(["--moderator-hold=1.5"])), 1.5)
			and is_zero_approx(ChatWatch.hold_from(PackedStringArray(["--moderator-hold=0"])))
			and is_equal_approx(ChatWatch.hold_from(PackedStringArray(["--moderator-hold=60"])), ChatWatch.HOLD_MAX)
			and is_equal_approx(ChatWatch.hold_from(PackedStringArray(["--moderator-hold=долго"])), ChatHold.HOLD_SEC))
	if on != null:
		on.free()
	ChatWatch.test_dir = ""
	var solo: ChatWatch = ChatWatch.boot(PackedStringArray(), ChatRules.Mode.TEXT)
	ok("мир не в созвездии — модератора нет", solo == null and ChatWatch.dir() == "")
	ChatWatch.test_dir = _dir
	ok("неизвестное слово флага — режим «советует», а не выключено",
			ChatWatch.mode_from(PackedStringArray(["--moderator=чепуха"])) == ChatWatch.Mode.ADVISE
			and ChatWatch.mode_from(PackedStringArray(["--chat=text", "--moderator=OFF"])) == ChatWatch.Mode.OFF)
	ok("без узла окна чат зовёт его впустую", ChatWatch.instance == null)
	ChatWatch.heard(UID_ANYA, 2, true, "никто не слушает")


func _tokens() -> void:
	var a: String = ChatWatch.token(WORLD, UID_ANYA, 2)
	ok("метка говорящего — двенадцать знаков хэша: uid в ней нет", a.length() == ChatWatch.TOKEN_LEN
			and not a.contains(str(UID_ANYA)) and a.is_valid_hex_number(), a)
	ok("у игрока метка одна и та же, пока мир тот же, — и после перезахода под другим номером соединения",
			a == ChatWatch.token(WORLD, UID_ANYA, 9))
	ok("в соседнем мире и у другого игрока метка другая",
			a != ChatWatch.token("snow", UID_ANYA, 2) and a != ChatWatch.token(WORLD, UID_BORIS, 2))
	ok("у профиля без uid метка — номер соединения", ChatWatch.token(WORLD, 0, 5) == "p5")


# ------------------------------------------------------------------ ОКНО

func _window(watch: ChatWatch) -> void:
	ok("узел окна на месте и не спит на паузе", ChatWatch.instance == watch
			and watch.process_mode == Node.PROCESS_MODE_ALWAYS)
	ChatWatch.heard(UID_ANYA, 2, false, "Привет!")
	ChatWatch.heard(UID_BORIS, 3, true, "привет, а ты из какого города?")
	ChatWatch.heard(UID_ANYA, 2, true, "   ")
	ok("реплики в окне: фраза и свой текст по порядку, пустая не легла", watch.lines.size() == 2 and watch.serial == 2
			and String(watch.lines[0]["kind"]) == "phrase" and String(watch.lines[1]["kind"]) == "text", str(watch.lines))
	ok("окно легло в папку обмена", watch.flush())
	var w: Dictionary = _json("window.json")
	var rows: Array = w.get("lines", [])
	ok("в файле — мир, режим «советует» и обе реплики с метками говорящих",
			String(w.get("world", "")) == WORLD and String(w.get("mode", "")) == "advise" and int(w.get("seq", 0)) == 1
			and rows.size() == 2 and String(rows[1]["text"]) == "привет, а ты из какого города?"
			and String(rows[1]["who"]) == ChatWatch.token(WORLD, UID_BORIS, 3) and int(rows[1]["n"]) == 2, _text("window.json").left(200))
	var raw: String = _text("window.json")
	ok("ни uid, ни слов «nick» и «uid» в файле нет", not raw.contains(str(UID_ANYA)) and not raw.contains(str(UID_BORIS))
			and not raw.contains("nick") and not raw.contains("uid"))
	# Пишется не на каждую реплику.
	var seq0: int = watch.seq
	watch.tick(1000.0)
	ok("нового нет — файл не переписывается", watch.seq == seq0)
	ChatWatch.heard(UID_ANYA, 2, true, "не скажу")
	watch.tick(1000.0)
	var first: int = watch.seq
	ChatWatch.heard(UID_ANYA, 2, true, "пошли копать")
	watch.tick(1000.5)
	var early: int = watch.seq
	watch.tick(1000.0 + ChatWatch.FLUSH_SEC)
	ok("окно пишется не чаще раза в две секунды: вторая реплика ждёт", first == seq0 + 1 and early == first
			and watch.seq == first + 1 and (_json("window.json").get("lines", []) as Array).size() == 4)


func _limits(watch: ChatWatch) -> void:
	for i in ChatWatch.LINES_MAX + 10:
		ChatWatch.heard(UID_BORIS, 3, true, "реплика %d" % i)
	ok("реплик в окне не больше %d, счёт идёт дальше" % ChatWatch.LINES_MAX,
			watch.lines.size() == ChatWatch.LINES_MAX and watch.serial == 4 + ChatWatch.LINES_MAX + 10
			and int(watch.lines[-1]["n"]) == watch.serial)
	ChatWatch.heard(UID_BORIS, 3, true, "я".repeat(ChatWatch.TEXT_MAX + 50))
	ok("длинная реплика обрезана", String(watch.lines[-1]["text"]).length() == ChatWatch.TEXT_MAX)
	# Старое уходит и из файла.
	for k in 5:
		watch.lines[k]["t"] = Time.get_unix_time_from_system() - ChatWatch.WINDOW_SEC - 5.0
	watch.tick(2000.0)
	var rows: Array = _json("window.json").get("lines", [])
	ok("реплики старше двадцати минут из окна и из файла убраны", watch.lines.size() == ChatWatch.LINES_MAX - 5
			and rows.size() == ChatWatch.LINES_MAX - 5, "%d / %d" % [watch.lines.size(), rows.size()])


# ------------------------------------------------------------------ РЕШЕНИЕ СЛУЖБЫ

func _verdict(watch: ChatWatch) -> void:
	var boris: String = ChatWatch.token(WORLD, UID_BORIS, 3)
	var anya: String = ChatWatch.token(WORLD, UID_ANYA, 2)
	Net.peers[3] = {"uid": UID_BORIS, "nick": "Борис", "slot": 1}
	ok("решения ещё нет — брать нечего", watch.poll() == 0 and watch.advice.is_empty())
	_put("verdict.json", {"version": 1, "id": 1, "t": 1, "n": 2, "mode": "advise", "by": "model", "verdicts": [
		{"who": boris, "category": "personal", "confidence": 0.92, "why": "спрашивает\nгород", "step": "purr_day", "owner": true},
		{"who": anya, "category": "выдумка", "confidence": 0.9, "why": "", "step": "warn"},
		{"who": anya, "category": "rude", "confidence": 0.9, "why": "", "step": "казнить"},
		{"who": anya, "category": "rude", "confidence": "много", "why": "", "step": "warn"},
		{"who": "", "category": "rude", "confidence": 0.9, "why": "", "step": "warn"},
		"не словарь",
	]})
	var taken: int = watch.poll()
	var a: Dictionary = watch.advice[0] if not watch.advice.is_empty() else {}
	ok("из решения службы взят один пункт по схеме, остальные пять отброшены", taken == 1 and watch.advice.size() == 1, str(taken))
	ok("совет: кто, что, уверенность, ступень; игрок ещё в мире — назван по нику",
			String(a.get("who", "")) == boris and String(a.get("category", "")) == "personal"
			and is_equal_approx(float(a.get("confidence", 0.0)), 0.92) and String(a.get("step", "")) == "purr_day"
			and bool(a.get("owner", false)) and String(a.get("nick", "")) == "Борис" and String(a.get("why", "")) == "спрашивает город",
			str(a))
	var log_text: String = _text("log.jsonl")
	ok("совет записан в журнал мира — с меткой, без ника", log_text.contains("\"advice\"") and log_text.contains(boris)
			and not log_text.contains("Борис") and log_text.count("\n") == 1, log_text)
	# Для владельца сервера (constellation.py reports): по какой метке закрыть вход и надо ли смотреть.
	var logged = JSON.parse_string(log_text.strip_edges())
	ok("в записи совета — метка игрока для запрета входа и «нужен взгляд взрослого»; uid в ней нет",
			logged is Dictionary and String(logged.get("tag", "")) == PlayerTag.of(Net.tag_secret(), UID_BORIS)
			and PlayerTag.valid(String(logged.get("tag", ""))) and logged.get("owner") == true
			and not log_text.contains(str(UID_BORIS)), log_text)
	ok("то же решение второй раз не объявляется", watch.poll() == 0 and watch.advice.size() == 1)
	ok("мир только слушает совет: игрок не замурлыкан", Net.peers.has(3) and watch.purred.is_empty()
			and is_zero_approx(ChatWatch.purr_left(UID_BORIS, 3)) and not FileAccess.file_exists(_file("sanctions.json")))
	# Игрок вышел — совет всё равно записан.
	Net.peers.erase(3)
	_put("verdict.json", {"version": 1, "id": 2, "verdicts": [
		{"who": boris, "category": "lure", "confidence": 2.5, "why": "зовёт в другое место", "step": "purr_day", "owner": true}]})
	ok("игрок уже вышел: совет взят без ника, уверенность — не больше единицы", watch.poll() == 1
			and String(watch.advice[1]["nick"]) == "" and is_equal_approx(float(watch.advice[1]["confidence"]), 1.0))
	_put("verdict.json", {"version": 1, "id": 3, "verdicts": "не список"})
	ok("кривое решение службы мир пропускает молча", watch.poll() == 0 and watch.advice.size() == 2)


# ------------------------------------------------------------------ ЗАМУРЛЫКИВАНИЕ

## Режим «замурлыкивает»: плохие слова не наказывают, а обезвреживают.
func _act(watch: ChatWatch) -> void:
	var boris: String = ChatWatch.token(WORLD, UID_BORIS, 3)
	var anya: String = ChatWatch.token(WORLD, UID_ANYA, 2)
	ok("флаг --moderator=act включает режим «замурлыкивает» — как и запуск без флага",
			ChatWatch.mode_from(PackedStringArray(["--moderator=act"])) == ChatWatch.Mode.ACT
			and ChatWatch.mode_from(PackedStringArray()) == ChatWatch.Mode.ACT)
	watch.mode = ChatWatch.Mode.ACT
	Net.peers[3] = {"uid": UID_BORIS, "nick": "Борис", "slot": 1}
	_put("verdict.json", {"version": 1, "id": 10, "verdicts": [
		{"who": boris, "category": "bullying", "confidence": 0.9, "why": "гонит из игры", "step": "purr10"},
		{"who": anya, "category": "rude", "confidence": 0.8, "why": "обозвала", "step": "warn"},
		{"who": anya, "category": "overshare", "confidence": 0.8, "why": "назвала город", "step": "remind"},
		{"who": boris, "category": "bullying", "confidence": 0.9, "why": "гонит", "step": "kick"},
		{"who": boris, "category": "bullying", "confidence": 0.9, "why": "гонит", "step": "ban_week"},
	]})
	var taken: int = watch.poll()
	var left: float = ChatWatch.purr_left(UID_BORIS, 3)
	ok("по совету Борис замурлыкан на десять минут; «выгнать» и «забанить» мир не понимает и не берёт",
			taken == 3 and left > 590.0 and left <= 600.0, "взято %d, осталось %.0f с" % [taken, left])
	ok("предупреждение и напоминание никого не замурлыкивают", is_zero_approx(ChatWatch.purr_left(UID_ANYA, 2))
			and watch.purred.size() == 1)
	var saved: Dictionary = _json("sanctions.json").get("purr", {})
	ok("срок лежит в файле — по метке, без ника и uid", saved.size() == 1 and saved.has(boris)
			and not _text("sanctions.json").contains("Борис") and not _text("sanctions.json").contains(str(UID_BORIS)), _text("sanctions.json"))
	ok("в журнале мира записано, что сделано", _text("log.jsonl").contains("\"act\"") and _text("log.jsonl").contains("purr10"))
	# Срок только растёт.
	_put("verdict.json", {"version": 1, "id": 11, "verdicts": [
		{"who": boris, "category": "lure", "confidence": 0.9, "why": "зовёт в другое место", "step": "purr_day", "owner": true}]})
	watch.poll()
	var day: float = ChatWatch.purr_left(UID_BORIS, 3)
	_put("verdict.json", {"version": 1, "id": 12, "verdicts": [
		{"who": boris, "category": "rude", "confidence": 0.9, "why": "обозвал", "step": "purr10"}]})
	watch.poll()
	ok("тяжёлое — на сутки; новый короткий срок длинного не укорачивает", day > 86000.0
			and ChatWatch.purr_left(UID_BORIS, 3) > 86000.0, "%.0f с" % ChatWatch.purr_left(UID_BORIS, 3))
	ok("после перезахода под другим номером соединения он всё ещё замурлыкан", ChatWatch.purr_left(UID_BORIS, 9) > 86000.0)
	# Перезапуск сервера срок переживает.
	var again: ChatWatch = ChatWatch.boot(PackedStringArray(["--moderator=act"]), ChatRules.Mode.TEXT)
	watch.get_parent().remove_child(watch)
	add_child(again)
	ok("после перезапуска сервера срок на месте", again.mode == ChatWatch.Mode.ACT and ChatWatch.instance == again
			and ChatWatch.purr_left(UID_BORIS, 3) > 86000.0)
	# Срок вышел.
	again.purred[boris] = Time.get_unix_time_from_system() - 1.0
	ok("срок вышел — игрока снова слышно словами, запись убрана", is_zero_approx(ChatWatch.purr_left(UID_BORIS, 3))
			and again.purred.is_empty() and (_json("sanctions.json").get("purr", {}) as Dictionary).is_empty())
	# Срок снимает человек (constellation.py pardon): модель могла ошибиться. Владелец сервера
	# убирает запись из файла — мир замечает это без перезапуска.
	again.act({"id": 20, "who": boris, "step": "purr_day", "nick": "Борис"})
	again.act({"id": 21, "who": anya, "step": "purr10", "nick": "Аня"})
	var log_before: int = _text("log.jsonl").count("\n")
	var f: FileAccess = FileAccess.open(_file("sanctions.json"), FileAccess.WRITE)
	f.store_string("не json")
	f.close()
	again.poll()
	ok("файл сроков не читается — мир помнит сроки сам", again.purred.size() == 2 and ChatWatch.purr_left(UID_BORIS, 3) > 86000.0)
	_put("sanctions.json", {"version": 1, "purr": {anya: again.purred[anya]}})
	again.poll()
	var pardon_rows: PackedStringArray = _text("log.jsonl").split("\n", false)
	var pardon = JSON.parse_string(pardon_rows[-1]) if not pardon_rows.is_empty() else null
	ok("владелец убрал запись Бориса из файла — срок снят без перезапуска, срок Ани на месте",
			is_zero_approx(ChatWatch.purr_left(UID_BORIS, 3)) and ChatWatch.purr_left(UID_ANYA, 2) > 590.0
			and again.purred.size() == 1, str(again.purred))
	ok("снятие срока записано в журнал мира — одной строкой, с меткой", pardon_rows.size() == log_before + 1
			and pardon is Dictionary and String(pardon.get("event", "")) == "pardon" and String(pardon.get("who", "")) == boris,
			pardon_rows[-1] if not pardon_rows.is_empty() else "пусто")
	again.purred.clear()
	again._save_sanctions()
	again.free()
	add_child(watch)
	watch.purred.clear()
	watch.mode = ChatWatch.Mode.ADVISE
	Net.peers.erase(3)


# ------------------------------------------------------------------ ЦЕНЗОР: ОТВЕТ ПРО РЕПЛИКУ

## Служба отвечает про каждую реплику со своим текстом (lines.json) и там же говорит «я жива».
func _censor(watch: ChatWatch) -> void:
	var unix: float = Time.get_unix_time_from_system()
	var boris: String = ChatWatch.token(WORLD, UID_BORIS, 3)
	Net.peers[3] = {"uid": UID_BORIS, "nick": "Борис", "slot": 1}
	ChatWatch.instance = watch       # узел вернули в дерево после «перезапуска»: _ready второй раз не зовётся
	watch.mode = ChatWatch.Mode.ACT
	ok("службы не слышно — цензора нет: реплики не ждут и не придерживаются", watch.poll_lines() == 0
			and not watch.censor_on() and not ChatWatch.acting() and is_zero_approx(ChatWatch.wait_sec()))
	ok("службы здесь не было никогда — свой текст открыт: защищает фильтр слов", not watch.censor_known
			and not ChatWatch.text_closed())
	var quiet: int = ChatWatch.heard(UID_BORIS, 3, true, "без цензора")
	ok("реплика без цензора ложится в окно, но ответа про неё никто не ждёт", quiet == watch.serial and watch.line_wait.is_empty())
	# Служба подала голос.
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": []})
	watch.poll_lines()
	ok("служба жива и просит придерживать — чат ждёт её три секунды", watch.censor_on() and ChatWatch.acting()
			and is_equal_approx(ChatWatch.wait_sec(), ChatHold.HOLD_SEC))
	ok("служба жива — свой текст открыт", watch.censor_known and not ChatWatch.text_closed())
	watch.mode = ChatWatch.Mode.ADVISE
	ok("в режиме «советует» реплики не придерживаются и не правятся", not ChatWatch.acting() and is_zero_approx(ChatWatch.wait_sec()))
	watch.mode = ChatWatch.Mode.ACT
	_put("lines.json", {"version": 1, "alive": unix, "hold": false, "verdicts": []})
	watch.poll_lines()
	ok("служба просит не придерживать (сбой модели, предел запросов) — реплики уходят сразу, править их можно",
			ChatWatch.acting() and is_zero_approx(ChatWatch.wait_sec()))
	_put("lines.json", {"version": 1, "alive": unix - ChatWatch.ALIVE_SEC - 1.0, "hold": true, "verdicts": []})
	watch.poll_lines()
	ok("служба молчит дольше %.0f с — цензора нет" % ChatWatch.ALIVE_SEC, not watch.censor_on() and not ChatWatch.acting())
	# Цензор здесь работал и замолчал: свой текст закрыт, пока он не вернётся (ADR-014, § 3.12).
	ok("служба работала и замолчала — свой текст закрыт: говорят готовыми фразами", ChatWatch.text_closed())
	watch.mode = ChatWatch.Mode.ADVISE
	ok("в режиме «советует» молчание цензора текст не закрывает", not ChatWatch.text_closed())
	watch.mode = ChatWatch.Mode.ACT
	_put("lines.json", {"version": 1, "alive": 0, "hold": false, "verdicts": [], "why": "предел в час (900)"})
	watch.poll_lines()
	ok("служба сказала «меня нет» и почему (предел, модель не отвечает) — закрыт; причина — для журнала сервера",
			ChatWatch.text_closed() and watch.censor_why == "предел в час (900)", watch.censor_why)
	_put("lines.json", {"version": 1, "alive": 0, "hold": false, "verdicts": [], "off": true})
	watch.poll_lines()
	ok("быстрый проход выключен нарочно (служба с --lines off) — цензора не ждут, текст открыт",
			not watch.censor_known and not ChatWatch.text_closed())
	_put("lines.json", {"version": 1, "alive": unix - ChatWatch.ALIVE_SEC - 1.0, "hold": true, "verdicts": []})
	watch.poll_lines()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_file("lines.json")))
	var closed_before: bool = ChatWatch.text_closed()
	watch.poll_lines()
	ok("файл службы убрали вместе с ней — цензора не ждут, текст открыт", closed_before and not watch.censor_known
			and not ChatWatch.text_closed())
	_put("lines.json", {"version": 1, "alive": "вчера", "hold": true, "verdicts": []})
	watch.poll_lines()
	ok("кривое «я жива» — цензора нет, и текст закрыт", not watch.censor_on() and ChatWatch.text_closed())
	# Реплика ждёт ответа: окно пишется сразу, ответы читаются часто.
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": []})
	watch.poll_lines()
	watch.tick(5000.0)                       # окно записано, часы чтения сверены
	var seq0: int = watch.seq
	var phrase: int = ChatWatch.heard(UID_BORIS, 3, false, "Привет!")
	var n: int = ChatWatch.heard(UID_BORIS, 3, true, "уходи, с тобой никто не играет")
	ok("про реплику со своим текстом мир ждёт ответа цензора; про готовую фразу — нет",
			n == watch.serial and watch.line_wait.has(n) and not watch.line_wait.has(phrase) and watch.line_wait.size() == 1)
	watch.tick(5000.1)
	ok("окно с такой репликой пишется сразу, не дожидаясь двух секунд", watch.seq == seq0 + 1
			and String((_json("window.json").get("lines", []) as Array)[-1]["text"]) == "уходи, с тобой никто не играет")
	var log0: int = _text("log.jsonl").count("\n")
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": [
		{"n": n, "v": "bad", "category": "bullying"},
		{"n": n, "v": "bad", "category": "bullying"},
		{"n": phrase, "v": "bad", "category": "rude"},
		{"n": n + 50, "v": "ok"},
		"не словарь",
	]})
	watch.tick(5000.1 + ChatWatch.LINE_POLL_SEC)
	var a: Dictionary = watch.line_advice[-1] if not watch.line_advice.is_empty() else {}
	ok("ответ цензора прочитан через %.1f с: взят один — про ту реплику, которую ждали" % ChatWatch.LINE_POLL_SEC,
			watch.line_advice.size() == 1 and int(a.get("n", 0)) == n and bool(a.get("bad", false))
			and String(a.get("category", "")) == "bullying" and String(a.get("who", "")) == boris and watch.line_wait.is_empty(),
			str(watch.line_advice))
	var log_text: String = _text("log.jsonl")
	ok("в журнале мира: реплика замурлыкана — метка говорящего, без ника и без слов",
			log_text.count("\n") == log0 + 1 and log_text.contains("\"line\"") and log_text.contains("\"acted\":true")
			and not log_text.contains("Борис") and not log_text.contains("уходи"), log_text.right(160))
	ok("тот же ответ второй раз не берётся", watch.poll_lines() == 0 and watch.line_advice.size() == 1)
	# Пересказ по-кошачьи (CatRetell, ADR-014 § 3.11): грубое по делу звучит мягче, а не мурчанием.
	# Пересказ, в котором модель сказала за ребёнка своё, и пересказ тяжёлого мир не берёт.
	var rude: int = ChatWatch.heard(UID_BORIS, 3, true, "отвали от моего дома")
	var twisted: int = ChatWatch.heard(UID_BORIS, 3, true, "уходи отсюда, тупица")
	var grave: int = ChatWatch.heard(UID_BORIS, 3, true, "скажи, где ты живёшь, тупица")
	log0 = _text("log.jsonl").count("\n")
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": [
		{"n": rude, "v": "bad", "category": "rude", "say": "отойди от моего дома"},
		{"n": twisted, "v": "bad", "category": "rude", "say": "пожалуйста, не уходи отсюда"},
		{"n": grave, "v": "bad", "category": "personal", "say": "скажи, где ты живёшь, мяу"},
	]})
	watch.poll_lines()
	var told: Array = watch.line_advice.slice(-3)
	ok("годный пересказ мир берёт и ставит ему кошачий хвостик; чужие слова и пересказ тяжёлого — нет",
			told.size() == 3 and String(told[0].get("say", "?")) == "отойди от моего дома, мяу"
			and String(told[1].get("say", "?")) == "" and String(told[2].get("say", "?")) == ""
			and bool(told[1]["bad"]) and bool(told[2]["bad"]), str(told))
	var retold_rows: PackedStringArray = _text("log.jsonl").split("\n", false).slice(log0)
	ok("в журнале мира видно, какая реплика пересказана, а какая замурлыкана; слов в нём нет",
			retold_rows.size() == 3 and retold_rows[0].contains("\"retold\":true") and retold_rows[1].contains("\"retold\":false")
			and retold_rows[2].contains("\"retold\":false") and not _text("log.jsonl").contains("отойди"), str(retold_rows))
	# Пересказ — второй шаг службы: сначала приходит ответ «грубая» (реплика мурчит), следом — пересказ.
	watch.retell_wait.clear()
	var late: int = ChatWatch.heard(UID_BORIS, 3, true, "заткнись и копай")
	var shun: int = ChatWatch.heard(UID_BORIS, 3, true, "фу, отойди от нас")
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": [
		{"n": late, "v": "bad", "category": "rude"}, {"n": shun, "v": "bad", "category": "bullying"}]})
	watch.poll_lines()
	ok("ответ «грубая» без пересказа: мир ждёт пересказ этой реплики; травлю не пересказывают — её не ждёт",
			watch.retell_wait.has(late) and not watch.retell_wait.has(shun) and watch.retell_wait.size() == 1
			and String(watch.line_advice[-2].get("say", "?")) == "", str(watch.retell_wait))
	log0 = _text("log.jsonl").count("\n")
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": [
		{"n": late, "v": "bad", "category": "rude", "say": "тише и копай, мяу"},
		{"n": shun, "v": "bad", "category": "bullying", "say": "отойди от нас, мяу"}]})
	ok("пересказ пришёл следом: мир берёт его про ту реплику, которую ждал, один раз",
			watch.poll_lines() == 1 and watch.retell_wait.is_empty() and watch.poll_lines() == 0
			and String(watch.line_advice[-2].get("say", "")) == "тише и копай, мяу"
			and String(watch.line_advice[-1].get("say", "?")) == "", str(watch.line_advice.slice(-2)))
	var retell_rows: PackedStringArray = _text("log.jsonl").split("\n", false).slice(log0)
	ok("в журнале мира — запись о пересказе, без слов", retell_rows.size() == 1 and retell_rows[0].contains("\"retell\"")
			and not retell_rows[0].contains("копай"), str(retell_rows))
	var twisted_late: int = ChatWatch.heard(UID_BORIS, 3, true, "уходи отсюда, тупица")
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": [{"n": twisted_late, "v": "bad", "category": "rude"}]})
	watch.poll_lines()
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": [
		{"n": twisted_late, "v": "bad", "category": "rude", "say": "останься, давай дружить"}]})
	watch.poll_lines()
	ok("пересказ, в котором модель сказала за ребёнка своё, мир не берёт: реплика остаётся мурчанием",
			String(watch.line_advice[-1].get("say", "?")) == "" and not _text("log.jsonl").split("\n", false)[-1].contains("\"retell\""))
	var stale: int = ChatWatch.heard(UID_BORIS, 3, true, "не лезь, балбес")
	_put("lines.json", {"version": 1, "alive": unix, "hold": true, "verdicts": [{"n": stale, "v": "bad", "category": "rude"}]})
	watch.poll_lines()
	watch.retell_wait[stale] = unix - ChatWatch.RETELL_WAIT_SEC - 1.0
	watch.poll_lines()
	ok("пересказа нет %.0f с — мир его больше не ждёт" % ChatWatch.RETELL_WAIT_SEC, watch.retell_wait.is_empty())
	# Ответ не по схеме.
	ok("ответ цензора не по схеме мир не берёт", ChatWatch.check_line({"n": 5, "v": "bad", "category": "выдумка"}).is_empty()
			and ChatWatch.check_line({"n": 5, "v": "казнить"}).is_empty() and ChatWatch.check_line({"n": 0, "v": "ok"}).is_empty()
			and ChatWatch.check_line({"n": "пять", "v": "ok"}).is_empty() and ChatWatch.check_line("ok").is_empty()
			and ChatWatch.check_line({"n": 5, "v": "ok", "category": "rude"}) == {"n": 5, "bad": false, "category": "", "say": ""})
	ok("пересказ — только у плохой реплики и только строкой, не длиннее реплики окна",
			String(ChatWatch.check_line({"n": 5, "v": "ok", "say": "чужие слова"})["say"]) == ""
			and String(ChatWatch.check_line({"n": 5, "v": "bad", "category": "rude", "say": 42})["say"]) == ""
			and String(ChatWatch.check_line({"n": 5, "v": "bad", "category": "rude", "say": "иди сюда"})["say"]) == "иди сюда"
			and String(ChatWatch.check_line({"n": 5, "v": "bad", "category": "rude", "say": "я".repeat(999)})["say"]).length()
			== ChatWatch.TEXT_MAX)
	# Цензор так и не ответил.
	var lost: int = ChatWatch.heard(UID_BORIS, 3, true, "а про эту реплику ответа не будет")
	watch.line_wait[lost] = unix - ChatWatch.LINE_WAIT_SEC - 1.0
	watch.poll_lines()
	ok("реплику, про которую цензор не ответил за %.0f с, мир больше не ждёт" % ChatWatch.LINE_WAIT_SEC, watch.line_wait.is_empty())
	ok("замурлыканному сказано почему: про обидное — «так не надо», про лишнее о себе — «не рассказывай»; "
			+ "тому, чьи слова пересказаны, — что они прозвучали мягче",
			ChatWatch.line_note("bullying") == ChatWatch.NOTE_LINE and ChatWatch.line_note("overshare") == ChatWatch.NOTE_LINE_SELF
			and ChatWatch.line_note("rude", true) == ChatWatch.NOTE_RETOLD)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_file("lines.json")))
	watch.poll_lines()
	watch.line_advice.clear()
	watch.mode = ChatWatch.Mode.ADVISE
	Net.peers.erase(3)


# ------------------------------------------------------------------ ЖАЛОБА

## Жалоба игрока: в окно разговора — для службы, в файл жалоб — для взрослого.
func _reports(watch: ChatWatch) -> void:
	var anya: String = ChatWatch.token(WORLD, UID_ANYA, 2)
	var boris: String = ChatWatch.token(WORLD, UID_BORIS, 3)
	ChatWatch.instance = watch
	watch.tick(7000.0)                       # окно записано: дальше видно, что его пишет жалоба
	var seq0: int = watch.seq
	var n: int = ChatWatch.heard(UID_BORIS, 3, true, "ты ничего не умеешь, отойди")
	watch.tick(7000.1)
	ok("реплика сама по себе окно сразу не пишет", watch.seq == seq0)
	ChatWatch.reported(UID_ANYA, 2, UID_BORIS, 3, "rude", n, "ты ничего не умеешь, отойди")
	var item: Dictionary = watch.reports[-1] if not watch.reports.is_empty() else {}
	ok("жалоба у мира: кто, на кого, причина и номер реплики — метки, без ников",
			watch.reports.size() == 1 and String(item.get("from", "")) == anya and String(item.get("on", "")) == boris
			and String(item.get("reason", "")) == "rude" and int(item.get("n", 0)) == n, str(watch.reports))
	watch.tick(7000.2)
	var rows: Array = _json("window.json").get("reports", [])
	ok("окно с жалобой пишется сразу, не дожидаясь двух секунд; слов реплики в записи жалобы нет",
			watch.seq == seq0 + 1 and rows.size() == 1 and String(rows[0]["on"]) == boris and not (rows[0] as Dictionary).has("text"),
			str(rows))
	var file_text: String = _text("reports.jsonl")
	ok("в файле жалоб — слова реплики; ни ника, ни uid", file_text.count("\n") == 1
			and file_text.contains("ты ничего не умеешь, отойди") and file_text.contains(boris)
			and not file_text.contains("Борис") and not file_text.contains(str(UID_BORIS)) and not file_text.contains(str(UID_ANYA)),
			file_text)
	var filed = JSON.parse_string(file_text.strip_edges())
	var boris_tag: String = PlayerTag.of(Net.tag_secret(), UID_BORIS)
	ok("в записи жалобы — метка для запрета входа того, на кого жалуются; в окне разговора её нет",
			filed is Dictionary and String(filed.get("tag", "")) == boris_tag and PlayerTag.valid(boris_tag)
			and boris_tag != boris and not _text("window.json").contains(boris_tag), str(filed))
	ChatWatch.reported(UID_ANYA, 2, UID_BORIS, 3, "казнить", n, "")
	ok("причины, которой нет, мир не берёт", watch.reports.size() == 1 and _text("reports.jsonl").count("\n") == 1)
	for i in ChatWatch.REPORTS_MAX + 3:
		ChatWatch.reported(UID_ANYA, 2, UID_BORIS, 3, "other", 0, "")
	ok("жалоб в окне не больше %d, в файле — все" % ChatWatch.REPORTS_MAX, watch.reports.size() == ChatWatch.REPORTS_MAX
			and _text("reports.jsonl").count("\n") == ChatWatch.REPORTS_MAX + 4)
	# Срок хранения (docs/privacy.md): жалобы и свой журнал решений старше тридцати дней мир
	# стирает сам — и без службы-модератора.
	var long_ago: int = int(Time.get_unix_time_from_system() - ChatWatch.KEEP_SEC - 60.0)
	var old_report: String = JSON.stringify({"t": long_ago, "from": anya, "on": boris, "reason": "rude", "n": 0,
			"text": "давняя жалоба"})
	var old_event: String = JSON.stringify({"t": long_ago, "event": "advice", "who": "давняя-метка", "category": "bullying"})
	var log_rows: int = _text("log.jsonl").count("\n")
	_prepend("reports.jsonl", old_report + "\n" + "не json\n")
	_prepend("log.jsonl", old_event + "\n")
	ok("жалобы и записи журнала старше тридцати дней и нечитаемые строки мир стирает сам", watch.prune_old() == 3
			and not _text("reports.jsonl").contains("давняя жалоба") and not _text("log.jsonl").contains("давняя-метка")
			and _text("reports.jsonl").count("\n") == ChatWatch.REPORTS_MAX + 4
			and _text("log.jsonl").count("\n") == log_rows and log_rows > 0 and watch.prune_old() == 0,
			"жалоб %d, записей журнала %d" % [_text("reports.jsonl").count("\n"), _text("log.jsonl").count("\n")])
	# Стирает не только при запуске: сервер стоит неделями — раз в сутки по своим часам.
	_prepend("reports.jsonl", old_report + "\n")
	watch.tick(watch._pruned + ChatWatch.PRUNE_SEC - 1.0)
	var same_day: bool = _text("reports.jsonl").contains("давняя жалоба")
	watch.tick(watch._pruned + ChatWatch.PRUNE_SEC)
	ok("в те же сутки файлы не перечитываются, через сутки старое стёрто", same_day
			and not _text("reports.jsonl").contains("давняя жалоба")
			and _text("reports.jsonl").count("\n") == ChatWatch.REPORTS_MAX + 4)
	# Старые жалобы уходят из окна вместе со старыми репликами.
	for k in 3:
		watch.reports[k]["t"] = Time.get_unix_time_from_system() - ChatWatch.WINDOW_SEC - 5.0
	watch.flush()
	ok("жалобы старше двадцати минут из окна убраны", watch.reports.size() == ChatWatch.REPORTS_MAX - 3
			and (_json("window.json").get("reports", []) as Array).size() == ChatWatch.REPORTS_MAX - 3)
	# Перезапуск: свежие жалобы на месте — служба могла их ещё не прочесть.
	var again: ChatWatch = ChatWatch.boot(PackedStringArray(), ChatRules.Mode.TEXT)
	watch.get_parent().remove_child(watch)
	add_child(again)
	ok("после перезапуска сервера свежие жалобы в окне на месте", again.reports.size() == ChatWatch.REPORTS_MAX - 3
			and String(again.reports[-1]["reason"]) == "other" and String(again.reports[-1]["on"]) == boris)
	again.free()
	add_child(watch)
	ChatWatch.instance = watch
	watch.reports.clear()
	watch.flush()


# ------------------------------------------------------------------ ПЕРЕЗАПУСК СЕРВЕРА

func _restart() -> void:
	var before: Dictionary = _json("window.json")
	var last: int = int((before.get("lines", []) as Array)[-1]["n"])
	var watch: ChatWatch = ChatWatch.boot(PackedStringArray(), ChatRules.Mode.TEXT)
	add_child(watch)
	ok("после перезапуска счёт реплик идёт дальше, недавние реплики на месте", watch.serial == last
			and watch.lines.size() == (before.get("lines", []) as Array).size() and watch.seq == int(before.get("seq", 0)),
			"%d / %d" % [watch.serial, last])
	ok("прежнее решение службы заново не объявляется", watch.poll() == 0 and watch.advice.is_empty())
	ChatWatch.heard(UID_ANYA, 2, true, "я вернулась")
	ok("новая реплика получает следующий номер", int(watch.lines[-1]["n"]) == last + 1)
	watch.free()
	ok("узел убран — чат снова зовёт окно впустую", ChatWatch.instance == null)
