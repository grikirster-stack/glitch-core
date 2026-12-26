extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_chat: чат по сети (docs/chat.md) — готовые фразы и свой текст с фильтром.
##
## Хост и два клиента (Аня, Борис), режим игры — «фразы и свой текст»:
##  * режим чата приходит клиенту в приветствии;
##  * фраза Ани встаёт облачком над её героем у всех троих и строкой «Аня: …» в HUD;
##  * её текст с грубым словом и телефоном доходит до всех уже с кошачьими звуками, а ей самой —
##    строка, почему так не надо; остальным эта строка не приходит;
##  * пять фраз Бориса подряд — проходит запас ChatRules.BURST, остальным — «не так быстро»;
##  * хозяин переводит игру в «только фразы» — текст Ани отклонён с объяснением;
##  * модератор замурлыкал Аню: её свой текст доходит до всех мурчанием, готовая фраза —
##    словами; ей самой сказано почему, остальным — нет; мурчание в окно модератора не идёт;
##  * цензор (ADR-014, § 3.6) отвечает про каждую реплику: пока он молчит, обидную реплику Ани
##    видит только она сама; ответил «обидная» — остальным она приходит мурчанием, и у Ани её
##    слова становятся мурчанием. Ответ опоздал — реплика ушла словами, а потом хост правит её
##    у всех: в окне чата, в облачке и в строке HUD. Обычная реплика приходит словами;
##  * пересказ по-кошачьи (ADR-014, § 3.11): грубая реплика Бориса, в которой есть дело, по
##    ответу цензора сначала звучит мурчанием, как всё плохое; следом цензор присылает пересказ —
##    и мурчание у всех сменяется им: «отойди от моего дома, мяу». Борису сказано почему;
##  * цензор замолчал (ADR-014, § 3.12): хост говорит игрокам кадром CHAT.REST, что свой текст
##    закрыт, — открытое окно чата Ани на ходу прячет строку ввода и пишет почему; свой текст не
##    уходит с её устройства, а кадр с ним, который всё же пришёл (старая сборка), хост не
##    рассылает и в окно разговора не кладёт — ей одной строка «кот-цензор отдыхает»; её готовая
##    фраза доходит до всех словами. Вера входит, пока цензор отдыхает, — строки ввода у неё нет
##    с самого входа. Цензор вернулся — строка ввода снова на месте;
##  * Борис перестал слушать Аню — её фразу он не видит, остальные видят; запомнена её метка
##    (PlayerTag), а не ник, и лежит она в профиле Бориса;
##  * жалоба (ADR-014, § 3.7): Аня жалуется на реплику Бориса из окна чата — у хоста запись в
##    файле жалоб и в окне разговора: метки вместо ников, причина, слова реплики; Ане —
##    «спасибо», Борису — ничего; Аня его больше не слышит. Вторая жалоба на него же не
##    пишется; жалобу на себя и на пустой слот хост пропускает молча;
##  * у Бориса чат выключен настройкой — фразу хоста он не видит и сам сказать не может;
##  * «большой сервер» (все слышат только рядом): Борис далеко — фраза Ани до него не идёт;
##  * окно чата у Ани: Enter открывает, окно забирает ввод, буквы не доходят до героя,
##    фраза и строка текста уходят из окна, Esc закрывает; на телефоне окно открывает
##    кнопка «чат» в ряду с G;
##  * мусор вместо сообщения хост пропускает молча;
##  * запрет входа (ADR-014, § 3.9): владелец сервера вписал метку Бориса в список — Борису
##    сказано почему, и мир его отключает; причина конца игры у Бориса — та же строка, а не «хост
##    завершил игру» (её покажет меню); Ане и хозяину игры об этом не говорится.
##
## Таблицы фильтра и решение хоста (частота, повтор, штрафы) без сети — tools/net_test.gd.

## Вера входит позже всех — пока кот-цензор отдыхает (ADR-014, § 3.12), смотрит окно чата и выходит.
const NICKS: Array = ["Аня", "Борис", "Вера"]
const WAIT: float = 8.0
## После барьера: чужое сообщение, если бы ушло не туда, успело бы дойти.
const GRACE: float = 0.5
## На столько клеток хост уводит Бориса: дальше NetChat.HEAR_REACH.
const FAR_CELLS: int = 170
const RUDE_TEXT: String = "привет, ты дебил 89161234567"
## Звуки замены — по длине сообщения (28) и номеру замены: ChatFilter.mask_at.
const RUDE_SHOWN: String = "привет, ты фыр мяф"
## Обидное без единого грубого слова: фильтр его пропускает. Замурлыканный игрок слышен так
## (ChatFilter.purr): слово — кошачий звук, знак в конце остаётся.
const PURR_TEXT: String = "уходи, с тобой никто не играет!"
const PURR_SHOWN: String = "мур мрр фыр мяф мяу мур!"
## Реплики для цензора: слов из списков в них нет, фильтр их не трогает.
const CENSOR_TEXT: String = "ты всё портишь, уйди отсюда"
const LATE_TEXT: String = "с тобой скучно играть"
const FINE_TEXT: String = "го строить маяк"
## Реплика, на которую пожалуются: слов из списков в ней нет.
const REPORT_TEXT: String = "ты ничего не умеешь, отойди"
## Сколько секунд хост ждёт цензора в части «ответ опоздал».
const LATE_HOLD: float = 0.4
## Грубо, но по делу: цензор присылает пересказ (CatRetell), мир ставит ему кошачий хвостик.
const RETELL_TEXT: String = "отвали от моего дома"
const RETELL_SAID: String = "отойди от моего дома"
const RETELL_SHOWN: String = "отойди от моего дома, мяу"
## Пока цензор молчит: свой текст, который никуда не уйдёт, и готовая фраза (номер и слова).
const REST_TEXT: String = "го на остров за сакурой"
const REST_PHRASE: int = 10

var _notes: Array = []


func client_args(i: int) -> PackedStringArray:
	return PackedStringArray(["--nick=%s" % NICKS[i]])


func chat() -> NetChat:
	return scene.get("net_chat") as NetChat


func _on_note(text: String, _color: Color) -> void:
	_notes.append(text)


func _noted(text: String) -> int:
	var n: int = 0
	for t in _notes:
		if String(t) == text:
			n += 1
	return n


## Сколько сообщений этого игрока с таким текстом в окне чата ("" — с любым текстом).
func _said(nick: String, text: String = "") -> int:
	var n: int = 0
	for m in chat().history:
		if String(m["nick"]) == nick and (text == "" or String(m["text"]) == text):
			n += 1
	return n


func _bubble(p: Player) -> String:
	var b: NetChat.Bubble = p.get_node_or_null("ChatBubble") as NetChat.Bubble if p != null else null
	return " ".join(b.lines) if b != null else ""


func _key_event(code: int) -> InputEventKey:
	var e: InputEventKey = InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	var c: NetChat = chat()
	ok("узел чата на месте, режим игры — фразы и свой текст", c != null
			and NetChat.server_mode() == ChatRules.Mode.TEXT and NetChat.mode() == ChatRules.Mode.TEXT)
	if c == null:
		finish()
		return
	Game.notification.connect(_on_note)
	var host_nick: String = String(Net.session.get("nick", ""))
	# Окно разговора для модератора (ChatWatch, ADR-014): у выделенного сервера в созвездии оно
	# есть само; здесь — в своей папке, чтобы увидеть, что чат хоста кладёт в него реплики.
	ChatWatch.test_dir = "user://mp_chat_watch_%d/" % OS.get_process_id()
	ChatWatch.test_id = "mp"
	var watch: ChatWatch = ChatWatch.boot(PackedStringArray(), NetChat.server_mode())
	scene.add_child(watch)
	await barrier("in")

	# --- Готовая фраза.
	await barrier("phrase")
	ok("хост: фраза Ани пришла словами", await wait_until(func() -> bool: return _said(NICKS[0], "Иди сюда!") == 1, WAIT),
			str(c.history))
	ok("хост: облачко над героем Ани, строка в HUD", _bubble(hero_of(0)) == "Иди сюда!"
			and _noted("%s: Иди сюда!" % NICKS[0]) == 1, "облачко «%s», строки %s" % [_bubble(hero_of(0)), str(_notes)])
	await barrier("phrase_done")

	# --- Свой текст: фильтр.
	await barrier("text")
	ok("хост: текст Ани пришёл с кошачьими звуками вместо грубого слова и телефона",
			await wait_until(func() -> bool: return _said(NICKS[0], RUDE_SHOWN) == 1, WAIT), str(c.history))
	ok("хост: замечание про безопасность — только Ане", _noted(ChatRules.NOTE_PERSONAL) == 0
			and int(c.stats["filtered"]) == 1, str(c.stats))
	var window: String = FileAccess.get_file_as_string(ChatWatch.dir() + "window.json") if watch.flush() else ""
	ok("хост: в окне разговора для модератора — фраза и текст Ани после фильтра, под одной меткой и без ника",
			watch.lines.size() == 2 and String(watch.lines[0]["kind"]) == "phrase" and String(watch.lines[0]["text"]) == "Иди сюда!"
			and String(watch.lines[1]["kind"]) == "text" and String(watch.lines[1]["text"]) == RUDE_SHOWN
			and String(watch.lines[0]["who"]) == String(watch.lines[1]["who"]) and window.contains(RUDE_SHOWN)
			and not window.contains(NICKS[0]) and not window.contains("89161234567"), str(watch.lines))
	await barrier("text_done")

	# --- Частота.
	var sent0: int = int(c.stats["sent"])
	var refused0: int = int(c.stats["refused"])
	await barrier("burst")
	await wait_until(func() -> bool:
		return int(c.stats["sent"]) + int(c.stats["refused"]) >= sent0 + refused0 + 5, WAIT)
	ok("хост: из пяти фраз Бориса подряд прошло %d, две отклонены" % ChatRules.BURST,
			int(c.stats["sent"]) == sent0 + ChatRules.BURST and int(c.stats["refused"]) == refused0 + 2
			and _said(NICKS[1]) == ChatRules.BURST, str(c.stats))
	await barrier("burst_done")

	# --- Хозяин оставил только фразы.
	Net.session["chat"] = ChatRules.Mode.PHRASES
	refused0 = int(c.stats["refused"])
	await barrier("phrases_only")
	ok("хост: в режиме «только фразы» текст Ани отклонён",
			await wait_until(func() -> bool: return int(c.stats["refused"]) == refused0 + 1, WAIT)
			and _said(NICKS[0], "как дела") == 0, str(c.stats))
	await barrier("phrases_only_done")
	Net.session["chat"] = ChatRules.Mode.TEXT

	# --- Замурлыкивание: плохие слова не наказывают, а обезвреживают. Модератор решил — и
	# свой текст Ани слышен мурчанием; готовые фразы она говорит как обычно.
	var anya_peer: int = hero_of(0).peer_id
	var anya_uid: int = int(Net.peers[anya_peer].get("uid", 0))
	watch.mode = ChatWatch.Mode.ACT
	var done: String = watch.act({"id": 1, "who": ChatWatch.token(ChatWatch.world_id(), anya_uid, anya_peer),
			"step": "purr10", "nick": NICKS[0]})
	ok("хост: модератор замурлыкал Аню на десять минут", done == "purr10" and ChatWatch.purr_left(anya_uid, anya_peer) > 590.0)
	var lines0: int = watch.lines.size()
	await barrier("purr")
	ok("хост: текст Ани дошёл мурчанием, её готовая фраза — словами",
			await wait_until(func() -> bool: return _said(NICKS[0], PURR_SHOWN) == 1 and _said(NICKS[0], "Спасибо!") == 1, WAIT)
			and _said(NICKS[0], PURR_TEXT) == 0 and int(c.stats.get("purred", 0)) == 1, str(c.history))
	ok("хост: мурчание в окно разговора для модератора не идёт, фраза — идёт", watch.lines.size() == lines0 + 1
			and String(watch.lines[-1]["kind"]) == "phrase", str(watch.lines.slice(lines0)))
	await barrier("purr_done")
	# Срок вышел: дальше Аню снова слышно словами.
	watch.purred.clear()
	c._sender(anya_peer)["purr_until"] = 0.0
	await _host_censor(c, watch)
	watch.mode = ChatWatch.Mode.ADVISE

	# --- Борис не слушает Аню: остальные её слышат.
	await barrier("mute")
	ok("хост: фразу Ани слышит", await wait_until(func() -> bool: return _said(NICKS[0], "Привет!") == 1, WAIT))
	await barrier("mute_done")
	await _host_report_part(c, watch)

	# --- Говорит хост.
	await barrier("host")
	c.say_phrase(14)
	ok("хост: своя фраза — своим цветом, облачко над своим героем",
			await wait_until(func() -> bool: return _said(host_nick, "Молодец!") == 1, WAIT)
			and _bubble(player) == "Молодец!" and bool(c.history[c.history.size() - 1]["own"]), str(c.history))
	await barrier("host_done")

	# --- Большой сервер: слышно только рядом с говорящим.
	var p1: Player = hero_of(1)
	var sx: int = World.world_to_cell(World.spawn_point).x
	c.hear_all = 0
	ok("хост: Борис ушёл дальше слышимости чата", p1 != null
			and await teleport_proxy(p1, surface_stand(sx + FAR_CELLS))
			and p1.global_position.distance_to(hero_of(0).global_position) > NetChat.HEAR_REACH,
			"%.0f px" % (p1.global_position.distance_to(hero_of(0).global_position) if p1 != null else 0.0))
	await barrier("far")
	ok("хост: на большом сервере фраза Ани ушла только тем, кто рядом",
			await wait_until(func() -> bool: return _said(NICKS[0], "Где ты?") == 1, WAIT)
			and int(c.stats["near"]) >= 1, str(c.stats))   # в «Заводном дворе» рядом с Аней говорит ещё и хранитель
	await barrier("far_done")
	c.hear_all = NetChat.HEAR_ALL

	# --- Окно чата у Ани.
	await barrier("window")
	ok("хост: фраза и строка из окна чата Ани дошли",
			await wait_until(func() -> bool:
				return _said(NICKS[0], "Я тут!") == 1 and _said(NICKS[0], "я у маяка, иди сюда") == 1, WAIT + 6.0),
			str(c.history))
	await barrier("window_done", -1, 40.0)

	# --- Мусор вместо сообщения.
	sent0 = int(c.stats["sent"])
	refused0 = int(c.stats["refused"])
	await barrier("junk")
	await wait(1.0)
	# Правок у хоста по-прежнему две — запоздалый ответ цензора и пересказ: «правка» клиента не в счёт.
	# «Свой текст закрыт» от клиента — тоже мусор: закрывает текст только кот-цензор хоста.
	ok("хост: битые кадры чата, «правка» и «свой текст закрыт» от клиента пропущены молча", int(c.stats["sent"]) == sent0
			and int(c.stats["refused"]) <= refused0 + 1 and int(c.stats.get("fixed", 0)) == 2
			and not c.text_rest and NetChat.text_closed_reason() == "", str(c.stats))
	await barrier("done")

	# --- Запрет входа (ADR-014, § 3.9): владелец сервера вписал метку Бориса в список — мир
	# говорит ему почему и отключает; Ане об этом не сказано. Последний шаг: Бориса дальше нет.
	var boris_peer: int = hero_of(1).peer_id
	var ban_dir: String = ProjectSettings.globalize_path("user://mp_chat_bans_%d" % OS.get_process_id()) + "/"
	DirAccess.make_dir_recursive_absolute(ban_dir)
	Net.tag_folder = ban_dir
	var banned: Array = []
	var on_banned: Callable = func(id: int) -> void: banned.append(id)
	Net.peer_banned.connect(on_banned)
	var ban_file: FileAccess = FileAccess.open(ban_dir + BanList.FILE, FileAccess.WRITE)
	ban_file.store_string(JSON.stringify({"version": 1, "bans": {
		PlayerTag.of(Net.tag_secret(), int(Net.peers[boris_peer].get("uid", 0))): {
			"until": Time.get_unix_time_from_system() + 600.0, "why": "проверка"}}}))
	ban_file.close()
	ok("хост: Борису закрыт вход — он отключён, Аня в игре, хозяину игры строка не пришла",
			await wait_until(func() -> bool: return not Net.peers.has(boris_peer), 15.0)
			and banned == [boris_peer] and Net.peers.size() == clients and _noted(Net.R_BANNED) == 0,
			"игроков %d, сигнал %s" % [Net.peers.size(), str(banned)])
	Net.peer_banned.disconnect(on_banned)
	Net.tag_folder = ""
	Net.bans = {}
	for leaf in [BanList.FILE, PlayerTag.SECRET_FILE]:
		DirAccess.remove_absolute(ban_dir + leaf)
	DirAccess.remove_absolute(ban_dir)
	Game.notification.disconnect(_on_note)
	# Окно разговора — времянка сценария: убрать узел и его папку.
	var root_dir: String = ProjectSettings.globalize_path(ChatWatch.test_dir)
	watch.free()
	for leaf in ["window.json", "window.json.tmp", "verdict.json", "lines.json", "log.jsonl", "reports.jsonl", "sanctions.json", "sanctions.json.tmp"]:
		DirAccess.remove_absolute(root_dir + "moderation/mp/" + leaf)
	for folder in ["moderation/mp", "moderation", ""]:
		DirAccess.remove_absolute(root_dir + folder)
	ChatWatch.test_dir = ""
	ChatWatch.test_id = ""
	finish()


## Жалоба (ADR-014, § 3.7): Аня жалуется на реплику Бориса.
func _host_report_part(c: NetChat, watch: ChatWatch) -> void:
	var anya_peer: int = hero_of(0).peer_id
	var boris_peer: int = hero_of(1).peer_id
	var anya: String = ChatWatch.token(ChatWatch.world_id(), int(Net.peers[anya_peer].get("uid", 0)), anya_peer)
	var boris: String = ChatWatch.token(ChatWatch.world_id(), int(Net.peers[boris_peer].get("uid", 0)), boris_peer)
	var tag: String = String(Net.peers[boris_peer].get("tag", ""))
	ok("хост: у каждого игрока своя метка — не uid и не ник", PlayerTag.valid(tag)
			and PlayerTag.valid(String(Net.peers[anya_peer].get("tag", ""))) and tag != String(Net.peers[anya_peer].get("tag", ""))
			and tag == PlayerTag.of(Net.tag_secret(), int(Net.peers[boris_peer].get("uid", 0))), tag)
	await barrier("report")
	ok("хост: реплика Бориса пришла", await wait_until(func() -> bool: return _said(NICKS[1], REPORT_TEXT) == 1, WAIT), str(c.history))
	await barrier("report_said")
	ok("хост: жалоба Ани принята", await wait_until(func() -> bool: return int(c.stats.get("reports", 0)) == 1, WAIT), str(c.stats))
	var item: Dictionary = watch.reports[-1] if not watch.reports.is_empty() else {}
	ok("хост: жалоба легла в окно разговора — метки вместо ников, причина, номер реплики",
			watch.reports.size() == 1 and String(item.get("from", "")) == anya and String(item.get("on", "")) == boris
			and String(item.get("reason", "")) == "rude" and int(item.get("n", 0)) == int(watch.lines[-1]["n"])
			and String(watch.lines[-1]["text"]) == REPORT_TEXT, str(watch.reports))
	watch.tick(ChatWatch._now())
	var window: String = FileAccess.get_file_as_string(ChatWatch.dir() + "window.json")
	var file_text: String = FileAccess.get_file_as_string(ChatWatch.dir() + "reports.jsonl")
	ok("хост: окно с жалобой записано сразу; в файле жалоб — слова реплики, ников и uid нет",
			window.contains("\"reports\"") and window.contains(boris) and file_text.count("\n") == 1
			and file_text.contains(REPORT_TEXT) and file_text.contains("\"rude\"") and file_text.contains(boris)
			and not file_text.contains(NICKS[0]) and not file_text.contains(NICKS[1])
			and not file_text.contains(str(int(Net.peers[boris_peer].get("uid", 0)))), file_text)
	ok("хост: «спасибо» — только тому, кто жаловался", _noted(ChatRules.NOTE_REPORTED) == 0)
	await barrier("report_done")
	# Вторая жалоба на того же игрока, жалоба на себя и на пустой слот.
	await barrier("report_again")
	await wait(1.0)
	ok("хост: вторая жалоба на того же игрока, жалоба на себя и на пустое место не записаны",
			int(c.stats.get("reports", 0)) == 1 and watch.reports.size() == 1
			and FileAccess.get_file_as_string(ChatWatch.dir() + "reports.jsonl").count("\n") == 1, str(c.stats))
	await barrier("report_end")


## Цензор (ADR-014, § 3.6): служба отвечает про каждую реплику. Службу играет сценарий — он
## пишет её файл lines.json: «я жива» и ответы про реплики.
func _host_censor(c: NetChat, watch: ChatWatch) -> void:
	var purr: String = ChatFilter.purr(CENSOR_TEXT)
	var late_purr: String = ChatFilter.purr(LATE_TEXT)
	watch.mode = ChatWatch.Mode.ACT
	watch.hold_sec = 20.0                  # цензор «думает», пока все смотрят, у кого что видно
	_censor_says(watch, [])
	ok("хост: служба жива — реплики со своим текстом ждут цензора", ChatWatch.acting() and ChatWatch.wait_sec() > 0.0
			and purr != CENSOR_TEXT and late_purr != LATE_TEXT)
	await barrier("censor")
	ok("хост: реплика Ани придержана — ушла только ей самой",
			await wait_until(func() -> bool: return c.hold.held() == 1, WAIT) and _said(NICKS[0], CENSOR_TEXT) == 0
			and watch.line_wait.size() == 1 and String(watch.lines[-1]["text"]) == CENSOR_TEXT, str(c.history))
	await barrier("censor_held")
	await barrier("censor_seen")
	_censor_says(watch, [{"n": int(watch.lines[-1]["n"]), "v": "bad", "category": "bullying"}])
	ok("хост: цензор ответил «обидная» — реплика пришла мурчанием, слов Ани у хоста не было",
			await wait_until(func() -> bool: return _said(NICKS[0], purr) == 1, WAIT) and _said(NICKS[0], CENSOR_TEXT) == 0
			and c.hold.lines.is_empty() and int(c.stats.get("censored", 0)) == 1 and int(c.stats.get("held", 0)) == 1,
			"%s %s" % [str(c.stats), str(c.history)])
	ok("хост: «так не надо» — только Ане", _noted(ChatWatch.NOTE_LINE) == 0)
	await barrier("censor_bad")
	# Ответ опоздал: реплика ушла как есть, потом её правят.
	watch.hold_sec = LATE_HOLD
	await barrier("censor_late")
	ok("хост: цензор молчит дольше срока — реплика Ани пришла словами, очередь её помнит",
			await wait_until(func() -> bool: return _said(NICKS[0], LATE_TEXT) == 1, WAIT)
			and c.hold.held() == 0 and c.hold.lines.size() == 1, str(c.history))
	await barrier("censor_late_out")
	_censor_says(watch, [{"n": int(watch.lines[-1]["n"]), "v": "bad", "category": "bullying"}])
	ok("хост: запоздалый ответ — слова Ани в окне чата стали мурчанием",
			await wait_until(func() -> bool: return _said(NICKS[0], late_purr) == 1, WAIT) and _said(NICKS[0], LATE_TEXT) == 0
			and int(c.stats.get("fixed", 0)) == 1 and int(c.stats.get("censored", 0)) == 2, "%s %s" % [str(c.stats), str(c.history)])
	await barrier("censor_fixed")
	# Обычная реплика.
	watch.hold_sec = 20.0
	await barrier("censor_fine")
	ok("хост: обычная реплика тоже ждёт цензора",
			await wait_until(func() -> bool: return c.hold.held() == 1, WAIT) and _said(NICKS[0], FINE_TEXT) == 0)
	_censor_says(watch, [{"n": int(watch.lines[-1]["n"]), "v": "ok"}])
	ok("хост: цензор ответил «обычная» — реплика пришла словами",
			await wait_until(func() -> bool: return _said(NICKS[0], FINE_TEXT) == 1, WAIT) and c.hold.lines.is_empty()
			and int(c.stats.get("censored", 0)) == 2)
	await barrier("censor_done")
	# Пересказ по-кошачьи (ADR-014, § 3.11): грубое по делу сначала мурчит, как всё плохое, а
	# следом цензор присылает пересказ — и мурчание у всех сменяется им.
	var retell_purr: String = ChatFilter.purr(RETELL_TEXT)
	await barrier("retell")
	ok("хост: грубая реплика Бориса ждёт цензора",
			await wait_until(func() -> bool: return c.hold.held() == 1, WAIT) and _said(NICKS[1], RETELL_TEXT) == 0
			and String(watch.lines[-1]["text"]) == RETELL_TEXT, str(c.history.slice(-2)))
	var retell_n: int = int(watch.lines[-1]["n"])
	_censor_says(watch, [{"n": retell_n, "v": "bad", "category": "rude"}])
	ok("хост: цензор ответил «грубая» — реплика пришла мурчанием, мир ждёт её пересказ",
			await wait_until(func() -> bool: return _said(NICKS[1], retell_purr) == 1, WAIT) and _said(NICKS[1], RETELL_TEXT) == 0
			and watch.retell_wait.has(retell_n) and int(c.stats.get("censored", 0)) == 3 and int(c.stats.get("retold", 0)) == 0,
			"%s %s" % [str(c.stats), str(c.history.slice(-2))])
	await barrier("retell_purred")
	_censor_says(watch, [{"n": retell_n, "v": "bad", "category": "rude", "say": RETELL_SAID}])
	ok("хост: следом пришёл пересказ — мурчание сменилось им; слов Бориса у хоста так и не было",
			await wait_until(func() -> bool: return _said(NICKS[1], RETELL_SHOWN) == 1, WAIT) and _said(NICKS[1], retell_purr) == 0
			and _said(NICKS[1], RETELL_TEXT) == 0 and int(c.stats.get("retold", 0)) == 1
			and int(c.stats.get("censored", 0)) == 3 and _noted(ChatWatch.NOTE_RETOLD) == 0 and watch.retell_wait.is_empty(),
			"%s %s" % [str(c.stats), str(c.history.slice(-2))])
	await barrier("retell_done")
	# Цензор замолчал — кончился предел подписки, модель не отвечает: свой текст закрыт, говорят
	# готовыми фразами (ADR-014, § 3.12). Службу опять играет сценарий: «меня нет» и почему.
	# У Ани в это время открыто окно чата: строка ввода уходит из него на ходу.
	var rest_phrase: String = ChatRules.PHRASES[REST_PHRASE]
	await barrier("rest_open")
	var f: FileAccess = FileAccess.open(ChatWatch.dir() + "lines.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "alive": 0, "hold": false, "verdicts": [], "why": "предел в час (900)"}))
	f.close()
	watch.poll_lines()
	ok("хост: цензор замолчал — свой текст закрыт", ChatWatch.text_closed() and not ChatWatch.acting()
			and watch.censor_why == "предел в час (900)")
	ok("хост: игрокам ушло «свой текст закрыт» (CHAT.REST); строки ввода нет и у хозяина игры",
			await wait_until(func() -> bool: return c.text_rest, WAIT) and NetChat.text_closed_reason() == ChatWatch.NOTE_REST)
	await barrier("rest")
	# Свой текст Аня отправить не смогла — его не выпустило её устройство; кадр с ним она шлёт
	# сама, как старая сборка: хост его не рассылает. Будь отказ устройства сломан, таких было бы два.
	ok("хост: готовая фраза Ани пришла словами; кадр с её текстом пришёл один, и хост его не разослал — ни игрокам, ни в окно разговора",
			await wait_until(func() -> bool: return _said(NICKS[0], rest_phrase) == 1, WAIT) and _said(NICKS[0], REST_TEXT) == 0
			and int(c.stats.get("rested", 0)) == 1 and not str(watch.lines).contains(REST_TEXT)
			and String(watch.lines[-1]["text"]) == rest_phrase and _noted(ChatWatch.NOTE_REST) == 0,
			"%s %s" % [str(c.stats), str(c.history.slice(-2))])
	# Вера входит, пока цензор отдыхает: строки ввода у неё нет с самого входа. Она смотрит окно
	# чата и выходит — дальше в игре снова двое.
	launch([2])
	ok("хост: Вера вошла, пока кот-цензор отдыхает", await wait_players(2 + clients, 60.0), str(Net.peers.size()))
	ok("хост: Вера посмотрела окно чата и вышла", await wait_exit([2], 60.0)
			and await wait_until(func() -> bool: return Net.peers.size() == 1 + clients, 10.0), str(Net.peers.size()))
	await barrier("rest_done")
	# Службу убрали вместе с её файлом: цензора не ждут, дальше чат идёт без ожидания.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ChatWatch.dir() + "lines.json"))
	watch.poll_lines()
	watch.hold_sec = ChatHold.HOLD_SEC
	ok("хост: службы нет — реплики больше не ждут, свой текст открыт — и игрокам сказано",
			not ChatWatch.acting() and watch.line_wait.is_empty() and not ChatWatch.text_closed()
			and await wait_until(func() -> bool: return not c.text_rest, WAIT) and NetChat.text_closed_reason() == "")


## Файл службы: «я жива», придерживать, ответы про реплики.
func _censor_says(watch: ChatWatch, verdicts: Array) -> void:
	var f: FileAccess = FileAccess.open(ChatWatch.dir() + "lines.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "alive": Time.get_unix_time_from_system(), "hold": true, "verdicts": verdicts}))
	f.close()
	if verdicts.is_empty():
		watch.poll_lines()


## Облачко героя и строки HUD остаются на экране надолго: проверка правки не должна зависеть
## от того, сколько машина шла до барьера.
func _keep_on_screen(p: Player) -> void:
	var b: NetChat.Bubble = p.get_node_or_null("ChatBubble") as NetChat.Bubble if p != null else null
	if b != null and not b.lines.is_empty():
		b.left = 60.0
	if UI.hud != null:
		for note in UI.hud.notes:
			note["ttl"] = 60.0


## Строка «Ник: текст» в уведомлениях HUD — сколько таких сейчас на экране.
func _hud_line(text: String) -> int:
	var count: int = 0
	if UI.hud != null:
		for note in UI.hud.notes:
			if String(note["text"]) == text:
				count += 1
	return count


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	Game.notification.connect(_on_note)
	if i == 0:
		await _run_anya()
	elif i == 1:
		await _run_boris()
	else:
		await _run_vera()
	Game.notification.disconnect(_on_note)
	finish()


func _run_anya() -> void:
	var c: NetChat = chat()
	var me: String = String(Net.session.get("nick", ""))
	await barrier("in")
	var host_nick: String = NetTeam.nick_of_slot(0)
	ok("c0: режим чата пришёл в приветствии — фразы и свой текст", c != null and me == NICKS[0]
			and int(Net.session.get("chat", -1)) == ChatRules.Mode.TEXT and NetChat.text_closed_reason() == "")

	await barrier("phrase")
	c.say_phrase(5)
	ok("c0: своя фраза вернулась от хоста — облачко над своим героем",
			await wait_until(func() -> bool: return _said(me, "Иди сюда!") == 1, WAIT)
			and _bubble(player) == "Иди сюда!" and bool(c.history[0]["own"]), "облачко «%s»" % _bubble(player))
	await barrier("phrase_done")

	await barrier("text")
	c.say_text(RUDE_TEXT)
	ok("c0: свой текст вернулся уже с кошачьими звуками", await wait_until(func() -> bool: return _said(me, RUDE_SHOWN) == 1, WAIT),
			str(c.history))
	ok("c0: строка «не пиши телефон» пришла лично", await wait_until(func() -> bool:
			return _noted(ChatRules.NOTE_PERSONAL) == 1, WAIT), str(_notes))
	await barrier("text_done")

	await barrier("burst")
	ok("c0: от Бориса дошло %d фразы из пяти" % ChatRules.BURST,
			await wait_until(func() -> bool: return _said(NICKS[1]) == ChatRules.BURST, WAIT), str(c.history))
	await barrier("burst_done")

	await barrier("phrases_only")
	c.say_text("как дела")
	ok("c0: «только фразы» — текст отклонён с объяснением, никому не показан",
			await wait_until(func() -> bool: return _noted(ChatRules.NOTE_PHRASES_ONLY) == 1, WAIT)
			and _said(me, "как дела") == 0, str(_notes))
	await barrier("phrases_only_done")

	await barrier("purr")
	await wait(ChatRules.REFILL_SEC + 0.3)         # запас сообщений вернулся
	c.say_text(PURR_TEXT)
	ok("c0: замурлыкана — свои слова вернулись мурчанием",
			await wait_until(func() -> bool: return _said(me, PURR_SHOWN) == 1, WAIT) and _said(me, PURR_TEXT) == 0, str(c.history))
	ok("c0: ей сказано почему: строка модератора и строка «слышны мурчанием»", await wait_until(func() -> bool:
			return _noted(ChatWatch.NOTE_PURR_10) == 1 and _noted(ChatRules.NOTE_PURRED) == 1, WAIT), str(_notes))
	c.say_phrase(2)
	ok("c0: готовую фразу замурлыканная говорит словами",
			await wait_until(func() -> bool: return _said(me, "Спасибо!") == 1, WAIT), str(c.history))
	await barrier("purr_done")

	# --- Цензор: ответ про каждую реплику.
	var purr: String = ChatFilter.purr(CENSOR_TEXT)
	var late_purr: String = ChatFilter.purr(LATE_TEXT)
	await barrier("censor")
	await wait(ChatRules.REFILL_SEC * 2.0 + 0.3)   # запас сообщений вернулся
	c.say_text(CENSOR_TEXT)
	ok("c0: свои слова Аня видит сразу, пока остальные ждут цензора",
			await wait_until(func() -> bool: return _said(me, CENSOR_TEXT) == 1, WAIT), str(c.history))
	await barrier("censor_held")
	await barrier("censor_seen")
	ok("c0: цензор ответил «обидная» — и у неё эти слова стали мурчанием, сказано почему",
			await wait_until(func() -> bool: return _said(me, purr) == 1 and _noted(ChatWatch.NOTE_LINE) == 1, WAIT)
			and _said(me, CENSOR_TEXT) == 0 and int(c.stats.get("fixed", 0)) == 1, "%s %s" % [str(c.history), str(_notes)])
	await barrier("censor_bad")
	await barrier("censor_late")
	await wait(ChatRules.REFILL_SEC + 0.3)
	c.say_text(LATE_TEXT)
	ok("c0: своя реплика видна сразу",
			await wait_until(func() -> bool: return _said(me, LATE_TEXT) == 1, WAIT) and _bubble(player) == LATE_TEXT, str(c.history))
	_keep_on_screen(player)
	await barrier("censor_late_out")
	ok("c0: запоздалый ответ цензора — слова в окне чата, облачке и строке HUD стали мурчанием",
			await wait_until(func() -> bool: return _said(me, late_purr) == 1, WAIT) and _said(me, LATE_TEXT) == 0
			and _bubble(player) == late_purr and _hud_line("%s: %s" % [me, late_purr]) == 1
			and _hud_line("%s: %s" % [me, LATE_TEXT]) == 0,
			"облачко «%s», строк HUD %d / %d" % [_bubble(player), _hud_line("%s: %s" % [me, late_purr]), _hud_line("%s: %s" % [me, LATE_TEXT])])
	await barrier("censor_fixed")
	await barrier("censor_fine")
	await wait(ChatRules.REFILL_SEC + 0.3)
	c.say_text(FINE_TEXT)
	ok("c0: обычная реплика осталась словами и после ответа цензора",
			await wait_until(func() -> bool: return _said(me, FINE_TEXT) == 1, WAIT), str(c.history))
	await barrier("censor_done")
	ok("c0: обычную реплику никто не правил", _said(me, FINE_TEXT) == 1 and int(c.stats.get("fixed", 0)) == 2)
	await barrier("retell")
	var retell_purr: String = ChatFilter.purr(RETELL_TEXT)
	ok("c0: грубая реплика Бориса пришла мурчанием — слов его она не видела",
			await wait_until(func() -> bool: return _said(NICKS[1], retell_purr) == 1, WAIT)
			and _said(NICKS[1], RETELL_TEXT) == 0, str(c.history.slice(-2)))
	await barrier("retell_purred")
	ok("c0: следом мурчание сменилось пересказом по-кошачьи — дело осталось, грубости нет; замечание — не ей",
			await wait_until(func() -> bool: return _said(NICKS[1], RETELL_SHOWN) == 1, WAIT)
			and _said(NICKS[1], retell_purr) == 0 and not str(c.history).contains("отвали")
			and _noted(ChatWatch.NOTE_RETOLD) == 0 and int(c.stats.get("fixed", 0)) == 3, str(c.history.slice(-2)))
	await barrier("retell_done")

	# --- Цензор замолчал: свой текст закрыт, готовые фразы — как обычно. Окно чата открыто —
	# строка ввода уходит из него на ходу.
	var rest_phrase: String = ChatRules.PHRASES[REST_PHRASE]
	UI.toggle_chat()
	ok("c0: окно чата открыто, строка ввода на месте", UI.chat.visible and UI.chat.text_row.visible
			and not UI.chat.text_note.visible and NetChat.text_closed_reason() == "")
	await barrier("rest_open")
	await barrier("rest")
	ok("c0: кот-цензор отдыхает — открытое окно чата спрятало строку ввода и сказало почему",
			await wait_until(func() -> bool: return not UI.chat.text_row.visible, WAIT) and UI.chat.visible
			and UI.chat.text_note.visible and String(UI.chat.text_note.text).begins_with(tr(ChatWatch.NOTE_REST))
			and NetChat.text_closed_reason() == ChatWatch.NOTE_REST and c.text_rest, String(UI.chat.text_note.text))
	UI.chat.close()
	await wait(ChatRules.REFILL_SEC + 0.3)
	c.say_text(REST_TEXT)
	ok("c0: свой текст не ушёл с устройства — ей сказано почему", _noted(ChatWatch.NOTE_REST) == 1,
			str(_notes.slice(-2)))
	# Кадр со своим текстом всё же дошёл до хоста (старая сборка, кадр был в пути): хост его не
	# рассылает и отвечает той же строкой.
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat(NetCodec.ChatEv.TEXT, 0, 0, REST_TEXT))
	ok("c0: кадр со своим текстом хост не разослал — ответил той же строкой",
			await wait_until(func() -> bool: return _noted(ChatWatch.NOTE_REST) == 2, WAIT) and _said(me, REST_TEXT) == 0,
			"%s %s" % [str(c.history.slice(-2)), str(_notes.slice(-2))])
	c.say_phrase(REST_PHRASE)
	ok("c0: готовая фраза ушла и вернулась словами", await wait_until(func() -> bool: return _said(me, rest_phrase) == 1, WAIT),
			str(c.history.slice(-2)))
	# Пока Вера входит и смотрит окно чата, остальные ждут.
	await barrier("rest_done", -1, 120.0)
	ok("c0: кот-цензора больше не ждут — свой текст снова открыт",
			await wait_until(func() -> bool: return NetChat.text_closed_reason() == "" and not c.text_rest, WAIT))
	UI.toggle_chat()
	ok("c0: в окне чата строка ввода снова на месте", UI.chat.visible and UI.chat.text_row.visible
			and not UI.chat.text_note.visible)
	UI.chat.close()

	await barrier("mute")
	c.say_phrase(0)
	ok("c0: фраза ушла и вернулась", await wait_until(func() -> bool: return _said(me, "Привет!") == 1, WAIT))
	await barrier("mute_done")

	# --- Жалоба: из окна чата, на реплику Бориса.
	var boris: String = NICKS[1]
	var boris_tag: String = c.tag_of_nick(boris)
	# Слоты раздаются в порядке входа: кто из клиентов вошёл первым, от прогона не зависит только по нику.
	var boris_slot: int = -1
	var boris_uid: int = -1
	for id in Net.peers:
		if String(Net.peers[id].get("nick", "")) == boris:
			boris_slot = int(Net.peers[id].get("slot", -1))
			boris_uid = int(Net.peers[id].get("uid", -1))
	ok("c0: метка Бориса пришла в списке игроков, его uid — нет", PlayerTag.valid(boris_tag)
			and boris_slot > 0 and boris_uid == 0 and NetChat.tag_of_slot(boris_slot) == boris_tag and not c.is_muted(boris),
			"%s, слот %d, uid %d" % [boris_tag, boris_slot, boris_uid])
	await barrier("report")
	ok("c0: реплика Бориса пришла", await wait_until(func() -> bool: return _said(boris, REPORT_TEXT) == 1, WAIT), str(c.history))
	await barrier("report_said")
	var muted0: int = int(c.stats["muted"])
	UI.toggle_chat()
	var row: Dictionary = {}
	for candidate in UI.chat.recent_rows:
		if (candidate["row"] as Control).visible and String((candidate["label"] as Label).text) == "%s: %s" % [boris, REPORT_TEXT]:
			row = candidate
	ok("c0: в окне чата у реплики Бориса — «не слушать» и «жалоба»; у своих сообщений их нет", not row.is_empty()
			and (row["mute"] as Button).visible and (row["report"] as Button).visible and not UI.chat.report_box.visible,
			str(UI.chat.recent_rows.size()))
	if not row.is_empty():
		(row["report"] as Button).pressed.emit()
	ok("c0: «жалоба» — на месте фраз четыре причины и «не жаловаться»", UI.chat.report_box.visible
			and not UI.chat.phrase_grid.visible and UI.chat.report_buttons.size() == ChatRules.REPORT_LABELS.size()
			and String(UI.chat.report_label.text).contains(boris), String(UI.chat.report_label.text))
	(UI.chat.report_buttons[ChatRules.Report.RUDE] as Button).pressed.emit()
	ok("c0: причина выбрана — окно закрылось, ей сказано «спасибо»", not UI.chat.visible
			and await wait_until(func() -> bool: return _noted(ChatRules.NOTE_REPORTED) == 1, WAIT), str(_notes))
	ok("c0: Бориса она больше не слушает — запомнена его метка, и лежит она в профиле", c.is_muted(boris)
			and NetChat.muted_tags.has(boris_tag) and not NetChat.muted.has(boris)
			and String(Profile.read_muted().get(boris_tag, "")) == boris and _said(boris, REPORT_TEXT) == 1, str(NetChat.muted_tags))
	await barrier("report_done")
	ok("c0: следующую фразу Бориса она не видит", await wait_until(func() -> bool: return int(c.stats["muted"]) == muted0 + 1, WAIT)
			and _said(boris, "Мяу!") == 0, str(c.stats))
	# Вторая жалоба на него же, жалоба на себя и на пустое место.
	await barrier("report_again")
	c.report({"slot": boris_slot, "nick": boris, "n": 0, "tag": boris_tag, "own": false}, ChatRules.Report.OTHER)
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat_report(int(Net.session.get("slot", 1)), ChatRules.Report.RUDE))
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat_report(9, ChatRules.Report.RUDE))
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat_report(boris_slot, 77))
	await barrier("report_end")
	# Вернуть Бориса: в окне чата он стоит в строке «Не слушаешь».
	UI.toggle_chat()
	var back: Button = UI.chat.muted_row.get_child(1) as Button if UI.chat.muted_row.get_child_count() > 1 else null
	ok("c0: в окне чата Борис стоит в строке «Не слушаешь»", back != null and back.text.begins_with(boris))
	if back != null:
		back.pressed.emit()
	ok("c0: тап по нику — Бориса снова слышно, из профиля метка убрана", not c.is_muted(boris)
			and NetChat.muted_tags.is_empty() and Profile.read_muted().is_empty())
	UI.chat.close()

	await barrier("host")
	ok("c0: фраза хоста — облачко над его героем",
			await wait_until(func() -> bool: return _said(host_nick, "Молодец!") == 1, WAIT)
			and _bubble(np().heroes.get(1) as Player) == "Молодец!", "облачко «%s», хост «%s»" % [
			_bubble(np().heroes.get(1) as Player), host_nick])
	await barrier("host_done")

	await barrier("far")
	await wait(ChatRules.REFILL_SEC + 0.3)         # запас сообщений вернулся
	c.say_phrase(7)
	ok("c0: свою фразу слышит и на большом сервере",
			await wait_until(func() -> bool: return _said(me, "Где ты?") == 1, WAIT))
	await barrier("far_done", -1, 40.0)

	await barrier("window")
	await wait(ChatRules.REFILL_SEC * 2.0 + 0.5)   # запас сообщений вернулся
	await _window(me)
	await barrier("window_done", -1, 40.0)
	await barrier("junk")
	await barrier("done")
	# Запрет входа Борису: Ане об этом не говорят, она остаётся в игре.
	await wait(float(Net.BANS_POLL_MS + Net.KICK_LINGER_MS) / 1000.0 + 1.5)
	ok("c0: Борису закрыли вход — ей об этом ничего не сказано, она в игре", _noted(Net.R_BANNED) == 0 and Net.is_online(),
			str(_notes.slice(-3)))


## Окно чата: Enter открывает, окно забирает ввод, фраза и текст уходят из него, Esc закрывает.
func _window(me: String) -> void:
	var c: NetChat = chat()
	UI._input(_key_event(KEY_ENTER))
	ok("c0: Enter открыл окно чата, строка текста есть", UI.chat.visible and UI.chat.text_row.visible
			and not UI.chat.text_note.visible)
	player.touch_input = {"keys": {KEY_A: true}}
	ok("c0: открытое окно забирает ввод, буквы до героя не доходят", UI.blocking() and UI.typing()
			and not player._key(KEY_A))
	UI._input(_key_event(KEY_I))
	ok("c0: буква I при открытом чате рюкзак не открывает", UI.chat.visible and not UI.panel.visible)
	UI._input(_key_event(KEY_ESCAPE))
	ok("c0: Esc закрыл окно, герой снова слышит клавиши", not UI.chat.visible and not UI.typing()
			and player._key(KEY_A))
	player.touch_input = {}
	UI.toggle_chat()
	UI.chat.say_phrase(6)
	ok("c0: фраза из окна — окно закрылось, фраза дошла", not UI.chat.visible
			and await wait_until(func() -> bool: return _said(me, "Я тут!") == 1, WAIT), str(c.history))
	UI.toggle_chat()
	UI.chat.text_edit.text = "я у маяка, иди сюда"
	UI.chat.send_text()
	ok("c0: строка текста из окна дошла, окно закрылось", not UI.chat.visible
			and await wait_until(func() -> bool: return _said(me, "я у маяка, иди сюда") == 1, WAIT), str(c.history))
	UI.toggle_chat()
	ok("c0: в окне — последние сообщения", UI.chat.visible and (UI.chat.recent_rows[ChatPanel.RECENT - 1]["row"] as Control).visible
			and String((UI.chat.recent_rows[ChatPanel.RECENT - 1]["label"] as Label).text) == "%s: я у маяка, иди сюда" % me,
			String((UI.chat.recent_rows[ChatPanel.RECENT - 1]["label"] as Label).text))
	UI.chat.close()
	await _touch_button()


## Телефон: кнопка «чат» сенсорной раскладки — касание идёт настоящим путём
## (Input.parse_input_event, как перекличка в mp_doppel).
func _touch_button() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("c0: сенсорное управление на месте", false)
		return
	tc.set_enabled(true)
	await wait(0.4)                 # HUD пересчитал товарищей, раскладка встала
	var has: bool = tc.btn_center.has("chat")
	var at: Vector2 = tc.btn_center.get("chat", Vector2.ZERO)
	ok("c0: в сети с товарищами есть кнопка «чат» — в ряду с G, слева от неё", has and tc.chat_shown()
			and tc.control_at(at) == "chat" and is_equal_approx(at.y, tc.btn_center["g"].y) and at.x < tc.btn_center["g"].x
			and at.x - float(tc.btn_radius.get("chat", 0.0)) > 0.0, "чат %s, G %s" % [str(at), str(tc.btn_center["g"])])
	# Плашку команды HUD на телефоне не рисует, и места под неё кнопки не оставляют:
	# сверяем с тем, что на экране на самом деле, — миникартой и сутками сенсорного HUD.
	var plate: Rect2 = UI.hud.layout_screen_rect("team")
	var map: Rect2 = UI.hud.layout_screen_rect("map")
	var day: Rect2 = UI.hud.layout_screen_rect("day")
	var hit: Array = []
	for id in tc.btn_center:
		var r: float = float(tc.btn_radius[id])
		var box: Rect2 = Rect2(Vector2(tc.btn_center[id]) - Vector2(r, r), Vector2(r, r) * 2.0)
		if box.intersects(map) or box.intersects(day):
			hit.append(id)
		if id != "chat" and has and Vector2(tc.btn_center[id]).distance_to(at) < r + float(tc.btn_radius["chat"]):
			hit.append("чат на " + String(id))
	ok("c0: кнопка «чат» не налезает на миникарту, сутки и другие кнопки; плашки команды на телефоне нет",
			hit.is_empty() and map.has_area() and not plate.has_area(), "%s, карта %s, плашка %s" % [str(hit), str(map), str(plate)])
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = 4
	e.position = get_viewport().get_final_transform() * at
	for pressed in [true, false]:
		e.pressed = pressed
		Input.parse_input_event(e.duplicate())
	await wait(0.3)
	ok("c0: тап по кнопке открыл окно чата; пока оно открыто, кнопок под ним нет", UI.chat.visible
			and tc.control_at(at) == "")
	UI.chat.close()
	tc.set_enabled(false)


func _run_boris() -> void:
	var c: NetChat = chat()
	var me: String = String(Net.session.get("nick", ""))
	await barrier("in")
	ok("c1: марионетка Ани на месте", await wait_puppets([0], 10.0))

	await barrier("phrase")
	ok("c1: фраза Ани — облачко над её марионеткой, строка в HUD",
			await wait_until(func() -> bool: return _said(NICKS[0], "Иди сюда!") == 1, WAIT)
			and _bubble(hero_of(0)) == "Иди сюда!" and _noted("%s: Иди сюда!" % NICKS[0]) == 1,
			"облачко «%s», строки %s" % [_bubble(hero_of(0)), str(_notes)])
	await barrier("phrase_done")

	await barrier("text")
	ok("c1: текст Ани пришёл с кошачьими звуками", await wait_until(func() -> bool: return _said(NICKS[0], RUDE_SHOWN) == 1, WAIT),
			str(c.history))
	await wait(GRACE)
	ok("c1: исходного текста и чужого замечания нет", _noted(ChatRules.NOTE_PERSONAL) == 0
			and not str(c.history).contains("дебил") and not str(c.history).contains("8916"))
	await barrier("text_done")

	await barrier("burst")
	for k in 5:
		c.say_phrase(k)
	ok("c1: из пяти фраз подряд показаны %d, на остальные — одна строка «не так быстро»" % ChatRules.BURST,
			await wait_until(func() -> bool:
				return _said(me) == ChatRules.BURST and _noted(ChatRules.NOTE_FAST) == 1, WAIT),
			"показано %d, строк %d" % [_said(me), _noted(ChatRules.NOTE_FAST)])
	await wait(GRACE)
	ok("c1: вторую такую же строку хост не шлёт", _noted(ChatRules.NOTE_FAST) == 1)
	await barrier("burst_done")

	await barrier("phrases_only")
	await barrier("phrases_only_done")

	await barrier("purr")
	ok("c1: слова Ани слышны мурчанием, её готовая фраза — словами",
			await wait_until(func() -> bool: return _said(NICKS[0], PURR_SHOWN) == 1 and _said(NICKS[0], "Спасибо!") == 1, WAIT),
			str(c.history))
	await wait(GRACE)
	ok("c1: исходных слов Ани и замечаний ей у Бориса нет", not str(c.history).contains("уходи")
			and _noted(ChatWatch.NOTE_PURR_10) == 0 and _noted(ChatRules.NOTE_PURRED) == 0, str(_notes))
	await barrier("purr_done")

	# --- Цензор: ответ про каждую реплику.
	var purr: String = ChatFilter.purr(CENSOR_TEXT)
	var late_purr: String = ChatFilter.purr(LATE_TEXT)
	await barrier("censor")
	await barrier("censor_held")
	await wait(GRACE)
	ok("c1: пока цензор молчит, реплики Ани у Бориса нет", _said(NICKS[0], CENSOR_TEXT) == 0 and _said(NICKS[0], purr) == 0,
			str(c.history))
	await barrier("censor_seen")
	ok("c1: цензор ответил «обидная» — реплика Ани пришла сразу мурчанием",
			await wait_until(func() -> bool: return _said(NICKS[0], purr) == 1, WAIT), str(c.history))
	await wait(GRACE)
	ok("c1: обидных слов Ани Борис не видел, править у него нечего, замечание — не ему",
			not str(c.history).contains("портишь") and int(c.stats.get("fixed", 0)) == 0 and _noted(ChatWatch.NOTE_LINE) == 0)
	await barrier("censor_bad")
	await barrier("censor_late")
	ok("c1: ответ цензора опоздал — реплика Ани пришла словами",
			await wait_until(func() -> bool: return _said(NICKS[0], LATE_TEXT) == 1, WAIT) and _bubble(hero_of(0)) == LATE_TEXT,
			str(c.history))
	_keep_on_screen(hero_of(0))
	await barrier("censor_late_out")
	ok("c1: запоздалый ответ — слова Ани в окне чата, облачке и строке HUD стали мурчанием",
			await wait_until(func() -> bool: return _said(NICKS[0], late_purr) == 1, WAIT) and _said(NICKS[0], LATE_TEXT) == 0
			and _bubble(hero_of(0)) == late_purr and _hud_line("%s: %s" % [NICKS[0], late_purr]) == 1
			and _hud_line("%s: %s" % [NICKS[0], LATE_TEXT]) == 0 and int(c.stats.get("fixed", 0)) == 1,
			"облачко «%s», %s" % [_bubble(hero_of(0)), str(c.history)])
	await barrier("censor_fixed")
	await barrier("censor_fine")
	ok("c1: обычная реплика Ани пришла словами",
			await wait_until(func() -> bool: return _said(NICKS[0], FINE_TEXT) == 1, WAIT), str(c.history))
	await barrier("censor_done")
	# Пересказ по-кошачьи: сам говорит грубо, но по делу.
	var fixed0: int = int(c.stats.get("fixed", 0))
	await barrier("retell")
	c.say_text(RETELL_TEXT)
	ok("c1: свои слова Борис видит сразу",
			await wait_until(func() -> bool: return _said(me, RETELL_TEXT) == 1, WAIT), str(c.history.slice(-2)))
	var retell_purr: String = ChatFilter.purr(RETELL_TEXT)
	ok("c1: цензор ответил «грубая» — у него слова стали мурчанием, сказано почему",
			await wait_until(func() -> bool: return _said(me, retell_purr) == 1 and _noted(ChatWatch.NOTE_LINE) == 1, WAIT)
			and _said(me, RETELL_TEXT) == 0 and int(c.stats.get("fixed", 0)) == fixed0 + 1, str(c.history.slice(-2)))
	await barrier("retell_purred")
	ok("c1: следом пришёл пересказ — мурчание сменилось им; сказано, что слова прозвучали мягче",
			await wait_until(func() -> bool: return _said(me, RETELL_SHOWN) == 1 and _noted(ChatWatch.NOTE_RETOLD) == 1, WAIT)
			and _said(me, retell_purr) == 0 and int(c.stats.get("fixed", 0)) == fixed0 + 2,
			"%s %s" % [str(c.history.slice(-2)), str(_notes.slice(-2))])
	await barrier("retell_done")

	await barrier("rest_open")
	await barrier("rest")
	ok("c1: кот-цензор отдыхает — свой текст закрыт и у него",
			await wait_until(func() -> bool: return NetChat.text_closed_reason() == ChatWatch.NOTE_REST, WAIT) and c.text_rest)
	ok("c1: цензор молчит — фраза Ани пришла словами, её текста у Бориса нет, замечание — не ему",
			await wait_until(func() -> bool: return _said(NICKS[0], ChatRules.PHRASES[REST_PHRASE]) == 1, WAIT)
			and not str(c.history).contains(REST_TEXT) and _noted(ChatWatch.NOTE_REST) == 0, str(c.history.slice(-2)))
	await barrier("rest_done", -1, 120.0)

	ok("c1: перестал слушать Аню — запомнена её метка, а не ник", c.toggle_mute(NICKS[0]) and c.is_muted(NICKS[0])
			and NetChat.muted_tags.size() == 1 and not NetChat.muted.has(NICKS[0])
			and Profile.read_muted().has(c.tag_of_nick(NICKS[0])), str(NetChat.muted_tags))
	await barrier("mute")
	ok("c1: фраза Ани до него дошла, но не показана",
			await wait_until(func() -> bool: return int(c.stats["muted"]) == 1, WAIT)
			and _said(NICKS[0], "Привет!") == 0, str(c.stats))
	UI.toggle_chat()
	var back: Button = UI.chat.muted_row.get_child(1) as Button if UI.chat.muted_row.get_child_count() > 1 else null
	ok("c1: в окне чата — строка «Не слушаешь» с ником Ани", UI.chat.visible and UI.chat.muted_row.visible
			and back != null and back.text.begins_with(NICKS[0]))
	if back != null:
		back.pressed.emit()
	ok("c1: тап по нику — Аню снова слышно, строка пропала", not c.is_muted(NICKS[0]) and not UI.chat.muted_row.visible)
	UI.chat.close()
	await barrier("mute_done")

	# --- Жалоба Ани на его реплику: Борису игра ничего не говорит.
	await barrier("report")
	await wait(ChatRules.REFILL_SEC * 2.0 + 0.3)   # запас сообщений вернулся
	c.say_text(REPORT_TEXT)
	ok("c1: своя реплика ушла и вернулась", await wait_until(func() -> bool: return _said(me, REPORT_TEXT) == 1, WAIT), str(c.history))
	await barrier("report_said")
	await barrier("report_done")
	ok("c1: о жалобе Борису ничего не сказано", _noted(ChatRules.NOTE_REPORTED) == 0 and _noted(ChatRules.NOTE_REPORT_FAST) == 0, str(_notes))
	c.say_phrase(15)
	ok("c1: его фраза идёт как обычно", await wait_until(func() -> bool: return _said(me, "Мяу!") == 1, WAIT), str(c.history))
	await barrier("report_again")
	await barrier("report_end")

	# Чат выключен настройкой устройства.
	c.own_setting = ChatRules.Mode.OFF
	var hidden0: int = int(c.stats["hidden"])
	await barrier("host")
	ok("c1: чат выключен настройкой — фраза хоста не показана",
			await wait_until(func() -> bool: return int(c.stats["hidden"]) == hidden0 + 1, WAIT)
			and _said(NetTeam.nick_of_slot(0), "Молодец!") == 0, str(c.stats))
	c.say_phrase(2)
	UI.toggle_chat()
	ok("c1: сам сказать не может, окно не открывается — строка, почему", not UI.chat.visible
			and _noted("Чат выключен в настройках игры") == 2 and NetChat.mode() == ChatRules.Mode.OFF, str(_notes))
	c.own_setting = ChatRules.Mode.TEXT
	await barrier("host_done")

	var shown0: int = int(c.stats["shown"])
	await barrier("far")
	await wait(ChatRules.REFILL_SEC + 0.3 + 1.5)
	# В нашем мире поздороваться мог и хранитель: он говорит, с кем рядом.
	ok("c1: далеко от Ани — на большом сервере её фраза до него не дошла", _said(NICKS[0], "Где ты?") == 0
			and (WorldPack.has_keeper() or int(c.stats["shown"]) == shown0), str(c.stats))
	await barrier("far_done", -1, 40.0)

	await barrier("window")
	await barrier("window_done", -1, 40.0)

	await barrier("junk")
	Net.send(NetCodec.Msg.CHAT, PackedByteArray([9, 9, 9]))
	Net.send(NetCodec.Msg.CHAT, PackedByteArray())
	Net.send(NetCodec.Msg.CHAT, PackedByteArray([NetCodec.ChatEv.TEXT, 0, 200, 65]))
	Net.send(NetCodec.Msg.CHAT, PackedByteArray([NetCodec.ChatEv.TEXT, 0, 0, 0, 200, 65]))
	# Править чужую реплику может только хост: такой кадр от клиента — мусор.
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat(NetCodec.ChatEv.FIX, 1, 0, "мур", 1))
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat(NetCodec.ChatEv.PHRASE, 0, 200))
	# Закрыть свой текст может только хост.
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat_rest(true))
	var ended: Array = []
	var on_ended: Callable = func(reason: String) -> void: ended.append(reason)
	Net.session_ended.connect(on_ended)
	await barrier("done")
	# Запрет входа: владелец сервера закрыл ему вход — перед отключением сказано почему.
	ok("c1: вход закрыт — строка со словами для ребёнка пришла до отключения",
			await wait_until(func() -> bool: return _noted(Net.R_BANNED) >= 1, 12.0) and Net.is_online(), str(_notes.slice(-3)))
	# Не успел прочитать — прочтёт в меню: игра кончилась с той же причиной (NetLobby.last_reason).
	ok("c1: мир его отключил — причина конца игры та же строка, а не «хост завершил игру»",
			await wait_until(func() -> bool: return not Net.is_online(), 10.0)
			and ended == [Net.R_BANNED] and Net.last_error == Net.R_BANNED, "%s, %s" % [str(ended), Net.last_error])
	Net.session_ended.disconnect(on_ended)


## Вера входит, пока кот-цензор отдыхает (ADR-014, § 3.12): хост сказал ей это сразу за снимком
## мира, и строки ввода в окне чата у неё нет с самого входа.
func _run_vera() -> void:
	var c: NetChat = chat()
	ok("c2: вошла в мир хоста", await wait_until(func() -> bool:
			return Game.net_world != null and Game.net_world.is_joined, 45.0))
	ok("c2: кот-цензор отдыхает — свой текст закрыт сразу после входа",
			await wait_until(func() -> bool: return NetChat.text_closed_reason() == ChatWatch.NOTE_REST, WAIT)
			and c != null and c.text_rest, NetChat.text_closed_reason())
	UI.toggle_chat()
	ok("c2: в окне чата нет строки ввода — вместо неё сказано почему", UI.chat.visible and not UI.chat.text_row.visible
			and UI.chat.text_note.visible and String(UI.chat.text_note.text).begins_with(tr(ChatWatch.NOTE_REST)),
			String(UI.chat.text_note.text))
	UI.chat.close()
