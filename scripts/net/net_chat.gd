class_name NetChat
extends Node
## Чат по сети (docs/chat.md): готовые фразы и свой текст с фильтром. Узел живёт под
## сценой (main.gd, как NetTeam) и молчит без сессии: в одиночной игре чата нет.
##
## Как идёт сообщение. Игрок выбирает фразу или пишет текст в окне чата (ChatPanel) —
## say_phrase / say_text. Клиент шлёт хосту CHAT (канал 2) и сам ничего не показывает.
## Хост решает (ChatRules.judge): режим игры, частота, повтор, фильтр слов ChatFilter,
## «штрафы». Что прошло, хост рассылает со слотом говорящего; отправителю, если что-то
## заменили или отклонили, — личная строка с объяснением. У получателя сообщение встаёт
## облачком над героем (Bubble) и строкой «Ник: текст» в уведомлениях HUD; свой текст
## получатель фильтрует ещё раз — на случай чужого или старого хоста.
##
## Замурлыкивание. Плохие слова не наказывают, а обезвреживают (решение владельца): слово из
## списков фильтр меняет на «мяу» сразу; игрок, у которого таких слов много или про которого
## так решил модератор, какое-то время слышен только мурчанием (ChatRules, ChatFilter.purr).
## Готовые фразы он говорит как обычно.
##
## Кто что видит. Режим игры задаёт хозяин (Net.session["chat"], ChatRules.mode_for_host);
## настройка «Чат по сети» на своём устройстве (Profile.read_chat) может только урезать
## его: «только фразы» — чужой текст не показывается и свой не пишется, «выключен» —
## не видно и не слышно ничего. Любого игрока можно перестать слушать (toggle_mute) —
## навсегда: устройство помнит его метку (PlayerTag), а не ник, и узнаёт его после
## перезахода и под новым ником.
##
## Жалоба (ADR-014, § 3.7). В окне чата рядом с чужим сообщением — «жалоба» (report): кадр
## CHAT.REPORT с причиной и номером реплики уходит хосту. Хост пишет её в журнал и в файл
## рядом с окном разговора (ChatWatch.reported), тому, кто жалуется, говорит «спасибо», тому,
## на кого жалуются, — ничего. Жалоб от одного игрока — не больше трёх подряд
## (ChatRules.report). Сам игрок после жалобы обидчика не слышит.
##
## Большой сервер. Игроков больше HEAR_ALL — сообщение уходит только тем, чей герой не
## дальше HEAR_REACH от говорящего: на сорок игроков общий чат — сплошной шум, а
## рассылка каждому стоит хосту времени (как события NetPlayers._send_near).
##
## Журнал. Хост печатает в консоль каждое прошедшее сообщение так, как его увидели
## игроки (после фильтра), и отметку, сколько мест заменено: взрослый, который держит
## сервер, может прочесть, о чём говорили. Исходный текст и uid не пишутся.
##
## Модератор. У выделенного сервера в созвездии те же сообщения ложатся в окно разговора
## (ChatWatch): его читает служба, которая понимает смысл, а не слова (ADR-014, слой 9).
##
## Цензор (ADR-014, § 3.6). Пока служба жива и сервер ей верит (ChatWatch.acting), реплика со
## своим текстом ждёт её ответа (ChatHold): говорящий видит свои слова сразу, остальные — когда
## цензор ответил или вышло время (ChatWatch.wait_sec, три секунды). Обидная уходит мурчанием.
## Ответ опоздал — хост правит уже разосланную реплику кадром CHAT.FIX: по номеру реплики
## окно чата, облачко и строка HUD меняют её слова на мурчание. Готовые фразы не ждут.
## Цензор, который здесь работал, замолчал — свой текст закрыт до его возвращения
## (ChatWatch.text_closed): хост его не рассылает, а пишущему отвечает строкой NOTE_REST.
## Игрокам хост говорит об этом кадром CHAT.REST — при смене, а вошедшему, пока цензор
## отдыхает, — сразу за снимком мира (state_to): окно чата прячет строку ввода и пишет почему,
## а свой текст не уходит с устройства (text_closed_reason). Цензор вернулся — строка ввода
## снова на месте.

const C_CHAT: Color = Color(0.82, 0.93, 1.0)
const C_OWN: Color = Color(0.75, 1.0, 0.82)
const C_NOTE: Color = Color(1.0, 0.8, 0.55)
## Сколько последних сообщений помнит окно чата.
const HISTORY_MAX: int = 30
## Игроков не больше — слышат все; больше — только рядом с говорящим, px.
const HEAR_ALL: int = 8
const HEAR_REACH: float = 2400.0
## Память хоста о говоривших (частота, штрафы) — не больше стольких игроков.
const SENDERS_MAX: int = 256
## Одну и ту же строку-объяснение одному игроку — не чаще, с: на поток сообщений хост
## не отвечает потоком строк.
const TELL_EVERY: float = 1.5

## Узел этой сцены (окно чата и кнопки берут его без поиска по дереву).
static var instance: NetChat = null

## Последние сообщения, которые этот игрок видел: [{slot, nick, text, own, n, tag}]; n — номер
## реплики со своим текстом (0 — фраза или строка соседа): по нему хост её правит и по нему
## же на неё жалуются; tag — метка говорившего (PlayerTag, "" — нет).
var history: Array = []
## Счётчик показанных сообщений (окно чата перерисовывается по нему).
var serial: int = 0
## Кого этот игрок не слушает по нику: ник → true. Так не слушают соседа по миру и игрока,
## у которого нет метки. Помнится, пока игра запущена: перелёт в другой биом (новая сессия,
## новая сцена) список не сбрасывает.
static var muted: Dictionary = {}
## Кого он не слушает навсегда: метка игрока (PlayerTag) → ник, под которым его перестали
## слушать. Лежит в профиле (Profile.read_muted): выход из игры, новый ник обидчика и другой
## мир того же созвездия этого не отменяют.
static var muted_tags: Dictionary = {}
## Настройка «Чат по сети» этого устройства (ChatRules.Mode).
var own_setting: int = ChatRules.Mode.TEXT
## Одиночная игра (узла чата в ней нет): настройка «Чат по сети» для строк соседа по миру.
## −1 — читать из профиля; сценарии подставляют своё.
static var solo_setting: int = -1
## Замеры и проверки сценария mp_chat.
var stats: Dictionary = {}
## Игроков не больше — сообщение слышат все (HEAR_ALL; сценарий ставит 0 — «большой сервер»).
var hear_all: int = HEAR_ALL

## Свой текст закрыт: кот-цензор отдыхает (ADR-014, § 3.12). У клиента — из кадра CHAT.REST, у
## хоста — то, что он последним разослал (ChatWatch.text_closed).
var text_rest: bool = false

var _active: bool = false
var _senders: Dictionary = {}     ## хост: ключ игрока → память ChatRules.new_sender()
var _hinted: bool = false         ## подсказка «как открыть чат» уже была в этой сессии
var _told: Dictionary = {}        ## хост: пир → [строка, когда] — одну и ту же строку не частим
var _line_n: int = 0              ## хост: номер последней реплики со своим текстом (по кругу)
## Хост: что было сказано — номер реплики → {peer, uid, nick, slot, text, wn}. По нему жалоба
## находит реплику и её автора, даже если он уже вышел. Не больше SAID_MAX последних.
var _said: Dictionary = {}
const SAID_MAX: int = 64
## Хост: реплики, которые ждут цензора или его запоздалого ответа.
var hold: ChatHold = ChatHold.new()


func start() -> void:
	instance = self
	name = "NetChat"
	add_to_group("net_chat")
	Net.session_started.connect(_begin)
	Net.session_ended.connect(_end)
	Net.peer_banned.connect(_on_banned)
	Game.player_joined.connect(_add_bubble)
	if Net.is_online():
		_begin()


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _begin() -> void:
	if _active:
		return
	_active = true
	history.clear()
	_senders.clear()
	_told.clear()
	_hinted = false
	serial = 0
	_line_n = 0
	_said.clear()
	text_rest = false
	hold = ChatHold.new()
	stats = {"sent": 0, "refused": 0, "shown": 0, "hidden": 0, "muted": 0, "filtered": 0, "near": 0,
			"held": 0, "censored": 0, "fixed": 0, "reports": 0, "reports_refused": 0}
	own_setting = Profile.read_chat()
	muted_tags = Profile.read_muted()
	Net.on(NetCodec.Msg.CHAT, _on_chat)
	for h in Game.players:
		_add_bubble(h)
	# Тетрадь мира загружена до сессии, когда режим чата ещё не был известен: её слова —
	# тоже свой текст игроков, и в игре без своего текста они заменяются (Game.set_world_schemes).
	Game.set_world_schemes(Game.world_schemes)


func _end(_reason: String = "") -> void:
	_active = false


# ------------------------------------------------------------------ ЗАПРОСЫ

## Режим чата этой игры (ChatRules.Mode): его задал хозяин.
static func server_mode() -> int:
	if not Net.is_online():
		return ChatRules.Mode.OFF
	return clampi(int(Net.session.get("chat", ChatRules.Mode.OFF)), ChatRules.Mode.OFF, ChatRules.Mode.TEXT)


## Что можно этому игроку: не больше режима игры и не больше своей настройки.
static func mode() -> int:
	if instance == null or not instance._active:
		return ChatRules.Mode.OFF
	return ChatRules.effective(server_mode(), instance.own_setting)


## Можно ли здесь показывать свой текст других игроков — в чате и в подписях схем тетради
## мира (SchemeBook.tame). В одиночной игре чужого текста нет. Хост решает режимом игры:
## то, что он раздаёт, уже должно быть без своего текста. Клиент — режимом игры и своей
## настройкой «Чат по сети» (она читается из профиля: узел чата к приходу снимка мира ещё
## может спать).
static func free_text() -> bool:
	if not Net.is_online():
		return true
	if Net.is_host():
		return server_mode() == ChatRules.Mode.TEXT
	var own: int = instance.own_setting if instance != null and instance._active else Profile.read_chat()
	return ChatRules.effective(server_mode(), own) == ChatRules.Mode.TEXT


## Почему чат сейчас не открыть ("" — открыть можно).
static func closed_reason() -> String:
	# Причины — ключи: их переводит показ (Game.notify, окно чата).
	if instance == null or not instance._active or not Net.is_online():
		return "Чат есть только в игре по сети"   # i18n: таблица
	if server_mode() == ChatRules.Mode.OFF:
		return ChatRules.NOTE_OFF
	if instance.own_setting == ChatRules.Mode.OFF:
		return "Чат выключен в настройках игры"   # i18n: таблица
	return ""


## Почему свой текст сейчас не написать ("" — можно).
static func text_closed_reason() -> String:
	var why: String = closed_reason()
	if why != "":
		return why
	if server_mode() < ChatRules.Mode.TEXT:
		return "В этой игре говорят готовыми фразами"   # i18n: таблица
	if instance.own_setting < ChatRules.Mode.TEXT:
		return "Свой текст выключен в настройках игры"   # i18n: таблица
	if resting():
		return ChatWatch.NOTE_REST
	return ""


## Свой текст закрыт, пока кот-цензор отдыхает (ADR-014, § 3.12): хост знает это сам
## (ChatWatch.text_closed), клиент — из кадра CHAT.REST.
static func resting() -> bool:
	if instance == null or not instance._active or not Net.is_online():
		return false
	return ChatWatch.text_closed() if Net.is_host() else instance.text_rest


## Метка игрока в слоте ("" — нет: хост её не дал, у профиля нет uid, слот пуст).
static func tag_of_slot(slot: int) -> String:
	for id in Net.peers:
		if int(Net.peers[id].get("slot", -1)) == slot:
			return String(Net.peers[id].get("tag", ""))
	return ""


## Метка игрока с таким ником: из списка игроков, а если он уже вышел — из его сообщений.
func tag_of_nick(nick: String) -> String:
	for id in Net.peers:
		if String(Net.peers[id].get("nick", "")) == nick:
			return String(Net.peers[id].get("tag", ""))
	for i in range(history.size() - 1, -1, -1):
		if String(history[i]["nick"]) == nick and String(history[i].get("tag", "")) != "":
			return String(history[i]["tag"])
	return ""


## Не слушаем ли этого игрока. tag — его метка (пусто — найдём по нику).
func is_muted(nick: String, tag: String = "") -> bool:
	if muted.has(nick):
		return true
	if tag == "":
		tag = tag_of_nick(nick)
	return tag != "" and muted_tags.has(tag)


## Перестать слушать игрока. С меткой — навсегда: запись ложится в профиль; без метки — по
## нику, до выхода из игры.
func mute(nick: String, tag: String = "") -> void:
	if nick == "":
		return
	if tag == "":
		tag = tag_of_nick(nick)
	if tag == "":
		muted[nick] = true
	elif not muted_tags.has(tag):
		muted_tags[tag] = nick
		Profile.write_muted(muted_tags)


## Перестать слушать игрока или слушать снова. true — теперь не слушаем.
func toggle_mute(nick: String, tag: String = "") -> bool:
	if nick == "":
		return false
	if tag == "":
		tag = tag_of_nick(nick)
	if is_muted(nick, tag):
		muted.erase(nick)
		if tag != "" and muted_tags.has(tag):
			muted_tags.erase(tag)
			Profile.write_muted(muted_tags)
		return false
	mute(nick, tag)
	return true


## Кого сейчас не слушаем — ники для строки «Не слушаешь» окна чата: те, кого не слушают по
## нику, и те из игроков этой игры, чья метка в списке (под ником, который у них сейчас).
func muted_names() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	for nick in muted:
		names.append(String(nick))
	for id in Net.peers:
		var tag: String = String(Net.peers[id].get("tag", ""))
		var nick: String = String(Net.peers[id].get("nick", ""))
		if tag != "" and muted_tags.has(tag) and nick != "" and not names.has(nick):
			names.append(nick)
	return names


# ------------------------------------------------------------------ ПОЖАЛОВАТЬСЯ

## Пожаловаться на игрока: msg — его сообщение из history, reason — ChatRules.Report. Хост
## запишет жалобу и ответит «спасибо»; этого игрока мы больше не слышим.
func report(msg: Dictionary, reason: int) -> void:
	var slot: int = int(msg.get("slot", -1))
	var nick: String = String(msg.get("nick", ""))
	if slot < 0 or nick == "" or bool(msg.get("own", false)) or ChatRules.report_key(reason) == "" or not _active:
		return
	var n: int = int(msg.get("n", 0))
	if Net.is_host():
		_host_report(1, slot, reason, n)
	else:
		Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat_report(slot, reason, n))
	var tag: String = String(msg.get("tag", ""))
	if not is_muted(nick, tag):
		mute(nick, tag)
	serial += 1                   # окно чата: его сообщение теперь «не слушаем»


# ------------------------------------------------------------------ СКАЗАТЬ

## Сказать готовую фразу номер i (ChatRules.PHRASES).
func say_phrase(i: int) -> void:
	var why: String = closed_reason()
	if why != "":
		Game.notify(why, C_NOTE)
		return
	if Net.is_host():
		_host_say(1, false, i, "")
	else:
		Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat(NetCodec.ChatEv.PHRASE, 0, i))


## Сказать свой текст. Показывает его только хост — после фильтра.
func say_text(raw: String) -> void:
	var why: String = text_closed_reason()
	if why != "":
		Game.notify(why, C_NOTE)
		return
	var txt: String = ChatFilter.tidy(raw)
	if txt == "":
		return
	if Net.is_host():
		_host_say(1, true, 0, txt)
	else:
		Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat(NetCodec.ChatEv.TEXT, 0, 0, txt))


func _on_chat(sender: int, payload: PackedByteArray) -> void:
	var d: Dictionary = NetCodec.decode_chat(payload)
	if d.is_empty():
		return
	if int(d["kind"]) == NetCodec.ChatEv.NPC:
		# Сосед по миру говорит только с хоста: от клиента такой кадр — мусор.
		if not Net.is_host() and sender == 1:
			_show_resident_frame(int(d["slot"]), int(d["phrase"]), int(d["index"]), int(d["arg"]))
		return
	if int(d["kind"]) == NetCodec.ChatEv.FIX:
		# Править реплику может только хост.
		if not Net.is_host() and sender == 1:
			_fix(int(d["slot"]), int(d["n"]), String(d["text"]))
		return
	if int(d["kind"]) == NetCodec.ChatEv.REPORT:
		# Жалобы принимает только хост.
		if Net.is_host() and sender != 1:
			_host_report(sender, int(d["slot"]), int(d["phrase"]), int(d["n"]))
		return
	if int(d["kind"]) == NetCodec.ChatEv.REST:
		# Открыт ли свой текст, решает только хост: от клиента такой кадр — мусор.
		if not Net.is_host() and sender == 1:
			_set_rest(int(d["phrase"]) != 0)
		return
	var text_kind: bool = int(d["kind"]) == NetCodec.ChatEv.TEXT
	if Net.is_host():
		if sender != 1:
			_host_say(sender, text_kind, int(d["phrase"]), String(d["text"]))
	elif sender == 1:
		_show(int(d["slot"]), text_kind, int(d["phrase"]), String(d["text"]), int(d["n"]))


# ------------------------------------------------------------------ ХОСТ

## Сообщение игрока peer (1 — сам хост): решить, разослать, записать в журнал.
func _host_say(peer: int, text_kind: bool, phrase: int, text: String) -> void:
	if not Net.peers.has(peer):
		return
	# Цензор был и замолчал (предел подписки, модель не отвечает): свой текст закрыт, пока он не
	# вернётся, — говорят готовыми фразами (ChatWatch.text_closed, ADR-014, § 3.12). Реплика
	# никуда не идёт: ни игрокам, ни в окно разговора, ни в счёт частоты.
	if text_kind and ChatWatch.text_closed():
		stats["rested"] = int(stats.get("rested", 0)) + 1
		_tell(peer, ChatWatch.NOTE_REST)
		return
	var st: Dictionary = _sender(peer)
	var uid: int = int(Net.peers[peer].get("uid", 0))
	# Замурлыкан модератором (ChatWatch): срок помнит мир — он переживает и перезаход игрока.
	var purr_left: float = ChatWatch.purr_left(uid, peer)
	if purr_left > 0.0:
		ChatRules.purr(st, _now() + purr_left)
	var r: Dictionary = ChatRules.judge(st, _now(), server_mode(), text_kind, phrase, text)
	var nick: String = String(Net.peers[peer].get("nick", "?"))
	if not bool(r["ok"]):
		stats["refused"] = int(stats["refused"]) + 1
		if String(r["why"]) != "":
			_tell(peer, String(r["why"]))
		return
	if String(r["note"]) != "":
		_tell(peer, String(r["note"]))
		if String(r["note"]) == ChatRules.NOTE_PURR_START:
			print("ЧАТ: %s — замурлыкан на %d мин (фильтр): его слова слышны мурчанием" % [nick, ceili(ChatRules.PURR_SEC / 60.0)])
	var slot: int = int(Net.peers[peer].get("slot", 0))
	var body: String = String(r["text"])
	var mark: String = ""
	if bool(r["purred"]):
		stats["purred"] = int(stats.get("purred", 0)) + 1
		mark = "  [замурлыкан]"   # i18n: нет — журнал сервера
	elif int(r["hits"]) > 0:
		stats["filtered"] = int(stats["filtered"]) + 1
		mark = "  [фильтр: %d%s]" % [int(r["hits"]), ", личное" if bool(r["personal"]) else ""]   # i18n: нет
	# То же — в окно разговора для модератора (ChatWatch): после фильтра и без ника. Мурчание
	# замурлыканного в окно не идёт: судить в нём нечего.
	var wn: int = 0
	if not bool(r["purred"]):
		wn = ChatWatch.heard(uid, peer, text_kind, body)
	if not text_kind:
		_deliver(peer, slot, false, phrase, body, 0, mark)
		# Готовую фразу слышит и сосед по миру (KeeperPost): на «Привет!» он ответит, как
		# ответил бы игрок. Свой текст игроков до него не доходит.
		var post: KeeperPost = World.keeper_post()
		var hero: Player = _hero_of(peer)
		if post != null and is_instance_valid(post) and hero != null:
			post.hear(hero, phrase)
		return
	_line_n = _line_n % NetCodec.CHAT_N_MAX + 1
	_said[_line_n] = {"peer": peer, "uid": uid, "nick": nick, "slot": slot, "text": body, "wn": wn}
	while _said.size() > SAID_MAX:
		_said.erase(_said.keys()[0])
	if wn > 0 and ChatWatch.acting():
		# Реплику прочтёт цензор. Придержать её до ответа — или, если ждать не велено,
		# разослать и помнить: ответ придёт — поправим.
		var wait: float = ChatWatch.wait_sec()
		hold.add(_line_n, wn, _sender_key(peer), peer, slot, body, _now(), wait, {"mark": mark})
		if wait > 0.0:
			stats["held"] = int(stats.get("held", 0)) + 1
			_echo(peer, slot, body, _line_n)       # говорящий видит свои слова сразу
		_run_hold()
		return
	_deliver(peer, slot, true, 0, body, _line_n, mark)


## Разослать сообщение игрока и записать его в журнал таким, каким его увидели игроки.
## skip_sender — говорящий свои слова уже видел: реплика ждала цензора.
func _deliver(peer: int, slot: int, text_kind: bool, phrase: int, text: String, n: int, mark: String,
		skip_sender: bool = false) -> void:
	var kind: int = NetCodec.ChatEv.TEXT if text_kind else NetCodec.ChatEv.PHRASE
	_spread(peer, NetCodec.encode_chat(kind, slot, phrase, text, n), peer if skip_sender else 0)
	stats["sent"] = int(stats["sent"]) + 1
	print("ЧАТ: %s: %s%s" % [_nick_of(peer), text, mark])
	if not (skip_sender and peer == 1):
		_show(slot, text_kind, phrase, text, n)


func _nick_of(peer: int) -> String:
	return String(Net.peers[peer].get("nick", "?")) if Net.peers.has(peer) else "?"


# ------------------------------------------------------------------ ХОСТ: ЖАЛОБА

## Игрок sender жалуется на игрока в слоте slot: причина reason (ChatRules.Report), n — номер
## его реплики (0 — жалоба на игрока, а не на реплику). Жалоба ложится в журнал сервера и в
## файл мира (ChatWatch.reported); тому, кто жалуется, — «спасибо», тому, на кого, — ничего.
func _host_report(sender: int, slot: int, reason: int, n: int) -> void:
	var why: String = ChatRules.report_key(reason)
	if why == "" or not Net.peers.has(sender) or server_mode() <= ChatRules.Mode.OFF:
		return
	# Реплика с таким номером от этого игрока: по ней автор находится и после его выхода.
	var line: Dictionary = _said.get(n, {}) if n > 0 else {}
	if not line.is_empty() and int(line["slot"]) != slot:
		line = {}
	var on_peer: int = int(line["peer"]) if not line.is_empty() else NetTeam._peer_of_slot(slot)
	var on: Dictionary = Net.peers.get(on_peer, {})
	var on_uid: int = int(line["uid"]) if not line.is_empty() else int(on.get("uid", 0))
	var on_nick: String = String(line["nick"]) if not line.is_empty() else String(on.get("nick", ""))
	if on_peer == 0 or on_peer == sender or on_nick == "" or (Net.dedicated and on_peer == 1):
		return               # некого, сам на себя или на сам сервер — молча
	var r: Dictionary = ChatRules.report(_sender(sender), _now(), "u%d" % on_uid if on_uid != 0 else "p%d" % on_peer)
	_tell(sender, String(r["note"]))
	if not bool(r["ok"]):
		stats["reports_refused"] = int(stats.get("reports_refused", 0)) + 1
	if not bool(r["fresh"]):
		return
	stats["reports"] = int(stats.get("reports", 0)) + 1
	var said: String = String(line.get("text", ""))
	print("ЖАЛОБА: %s жалуется на игрока %s — %s%s" % [_nick_of(sender), on_nick, String(ChatWatch.REPORT_NAMES[why]),
			": «%s»" % said if said != "" else ""])
	ChatWatch.reported(int(Net.peers[sender].get("uid", 0)), sender, on_uid, on_peer, why, int(line.get("wn", 0)), said)


# ------------------------------------------------------------------ ХОСТ: ЦЕНЗОР

func _process(_delta: float) -> void:
	if not _active or not Net.is_host():
		return
	if not hold.lines.is_empty():
		_run_hold()
	# Кот-цензор замолчал или вернулся: игрокам — кадр CHAT.REST, окну чата хоста — новый вид.
	var resting_now: bool = ChatWatch.text_closed()
	if resting_now != text_rest:
		_set_rest(resting_now)
		Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat_rest(resting_now))


## Свой текст закрыт или открыт: окно чата перерисуется (serial).
func _set_rest(closed: bool) -> void:
	if text_rest == closed:
		return
	text_rest = closed
	serial += 1


## Хост: вошедшему игроку — что свой текст закрыт, если кот-цензор сейчас отдыхает. Зовёт
## NetWorld.send_snapshot сразу за снимком мира: к этому времени сцена игры у клиента построена
## и его чат слушает кадры (из лобби меню он входит раньше, чем строит мир). Открытый текст —
## как у новенького и так, кадр не нужен.
static func state_to(peer: int) -> void:
	if instance == null or not instance._active or not Net.is_host() or not instance.text_rest:
		return
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat_rest(true), peer)


## Цензор ответил про реплику с номером окна wn (ChatWatch): bad — её надо замурлыкать или,
## если есть проверенный пересказ say (CatRetell), показать пересказом.
static func line_verdict(wn: int, bad: bool, why: String = "", say: String = "") -> void:
	if instance != null and is_instance_valid(instance) and instance._active and instance.hold.resolve(wn, bad, why, say):
		instance._run_hold()


## Цензор пересказал реплику с номером окна wn уже после ответа «плохая» (ChatWatch): say —
## проверенный пересказ. Реплика к этому времени звучит мурчанием — у всех оно сменится
## пересказом.
static func line_retold(wn: int, say: String) -> void:
	if instance != null and is_instance_valid(instance) and instance._active and say != "":
		instance._retold(wn, say)


func _retold(wn: int, say: String) -> void:
	if hold.retell(wn, say):
		return                           # ещё в очереди: уйдёт сразу пересказом
	for n in _said:
		var line: Dictionary = _said[n]
		if int(line.get("wn", 0)) != wn:
			continue
		var peer: int = int(line["peer"])
		_send_fix(0, int(line["slot"]), int(n), say)
		stats["retold"] = int(stats.get("retold", 0)) + 1
		print("ЧАТ: пересказ — %s: %s" % [String(line["nick"]), say])
		if Net.peers.has(peer) and int(Net.peers[peer].get("uid", 0)) == int(line["uid"]):
			_tell(peer, ChatWatch.NOTE_RETOLD)
		return


## Разослать реплики, которые дождались цензора или своего срока, и поправить разосланные.
func _run_hold() -> void:
	for a in hold.step(_now()):
		var e: Dictionary = a["line"]
		var bad: bool = bool(a["bad"])
		var peer: int = int(e["peer"])
		var slot: int = int(e["slot"])
		var n: int = int(e["n"])
		# Плохая реплика звучит пересказом по-кошачьи, а нет его — мурчанием целиком.
		var retold: bool = bad and String(e.get("say", "")) != ""
		var text: String = String(e["text"])
		if bad:
			text = String(e["say"]) if retold else ChatFilter.purr(text)
		var mark: String = String(e.get("mark", ""))
		if bad:
			mark = "  [цензор: %s%s]" % [String(ChatWatch.CATEGORY_NAMES.get(e["why"], "нарушение")),   # i18n: нет — журнал
					", пересказ" if retold else ""]   # i18n: нет
		if int(a["do"]) == ChatHold.Do.RELEASE:
			var echoed: bool = bool(e["echoed"])
			_deliver(peer, slot, true, 0, text, n, mark, echoed)
			if bad and echoed:
				_send_fix(peer, slot, n, text)     # говорящий видел свои слова — теперь слышит, как все
		else:
			# Ответ опоздал: реплика уже у игроков. Правим её у всех, кто её получил.
			_send_fix(0, slot, n, text)
			print("ЧАТ: правка — %s: %s%s" % [_nick_of(peer), text, mark])
		if bad:
			_censored(peer, String(e["why"]), retold)


## Игроку, чью реплику цензор замурлыкал или пересказал (retold): одна строка — почему.
## Реплика идёт в счёт сообщений с запрещённым (ChatRules): четыре за пять минут — пять минут
## мурчания; пересказанная — тоже: грубость в ней была.
func _censored(peer: int, why: String, retold: bool = false) -> void:
	stats["censored"] = int(stats.get("censored", 0)) + 1
	if retold:
		stats["retold"] = int(stats.get("retold", 0)) + 1
	if not Net.peers.has(peer):
		return
	if ChatRules.strike(_sender(peer), _now()):
		_tell(peer, ChatRules.NOTE_PURR_START)
		print("ЧАТ: %s — замурлыкан на %d мин (цензор): его слова слышны мурчанием" % [_nick_of(peer), ceili(ChatRules.PURR_SEC / 60.0)])
	else:
		_tell(peer, ChatWatch.line_note(why, retold))


## Говорящий видит свои слова сразу, пока остальные ждут цензора.
func _echo(peer: int, slot: int, text: String, n: int) -> void:
	if peer == 1:
		_show(slot, true, 0, text, n)
	else:
		Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat(NetCodec.ChatEv.TEXT, slot, 0, text, n), peer)


## «Реплика n игрока slot теперь звучит так» — игроку to (0 — всем).
func _send_fix(to: int, slot: int, n: int, text: String) -> void:
	var payload: PackedByteArray = NetCodec.encode_chat(NetCodec.ChatEv.FIX, slot, 0, text, n)
	if to == 0:
		Net.send(NetCodec.Msg.CHAT, payload)
		_fix(slot, n, text)
	elif to == 1:
		_fix(slot, n, text)
	else:
		Net.send(NetCodec.Msg.CHAT, payload, to)


## Память о говорившем. Ключ — uid (выйти и войти, чтобы сбросить штраф, не выйдет);
## у профиля без uid — номер соединения.
func _sender_key(peer: int) -> String:
	var uid: int = int(Net.peers.get(peer, {}).get("uid", 0))
	return "u%d" % uid if uid != 0 else "p%d" % peer


func _sender(peer: int) -> Dictionary:
	var key: String = _sender_key(peer)
	if not _senders.has(key):
		if _senders.size() >= SENDERS_MAX:
			_senders.erase(_senders.keys()[0])
		_senders[key] = ChatRules.new_sender()
	return _senders[key]


## Владелец сервера закрыл игроку вход (Net.peer_banned, BanList): перед отключением ему
## сказано почему — и там, где чат выключен. Остальным игрокам об этом не говорится.
func _on_banned(peer: int) -> void:
	if not Net.is_host() or not Net.peers.has(peer):
		return
	var hero: Player = _hero_of(peer)
	NetPlayers.send_notify(peer, hero.global_position if hero != null else Vector2.ZERO, Net.R_BANNED, C_NOTE)


## Личная строка игроку от модератора (ChatWatch): видит её только он.
static func tell_peer(peer: int, text: String) -> void:
	if instance != null and is_instance_valid(instance) and instance._active and Net.peers.has(peer):
		instance._tell(peer, text)


## Личная строка говорящему: почему отклонено или что заменено.
func _tell(peer: int, text: String) -> void:
	var last: Array = _told.get(peer, ["", -1.0e9])
	if String(last[0]) == text and _now() - float(last[1]) < TELL_EVERY:
		return
	_told[peer] = [text, _now()]
	if peer == 1:
		if not Net.no_view:
			Game.notify(text, C_NOTE)
		return
	var hero: Player = _hero_of(peer)
	NetPlayers.send_notify(peer, hero.global_position if hero != null else Vector2.ZERO, text, C_NOTE)


## Разослать сообщение: в небольшой игре — всем, на большом сервере — тем, кто рядом
## с говорящим (и самому говорящему; погибший смотрит чужими глазами — ему тоже).
## skip — кому не слать: говорящий, который свои слова уже видел (реплика ждала цензора).
func _spread(peer: int, payload: PackedByteArray, skip: int = 0) -> void:
	var clients: int = 0
	var near: PackedInt32Array = PackedInt32Array()
	var speaker: Player = _hero_of(peer)
	for h in Game.players:
		var p: Player = h as Player
		if p == null or not is_instance_valid(p) or p.net_role != Player.NetRole.PROXY:
			continue
		clients += 1
		if speaker == null or p == speaker or p.dead or speaker.server_ghost \
				or p.global_position.distance_to(speaker.global_position) <= HEAR_REACH:
			near.append(p.peer_id)
	if clients <= hear_all or near.size() == clients:
		if skip == 0:
			Net.send(NetCodec.Msg.CHAT, payload)
			return
		for id in Net.peers:
			if int(id) != 1 and int(id) != skip:
				Net.send(NetCodec.Msg.CHAT, payload, int(id))
		return
	stats["near"] = int(stats["near"]) + 1
	for id in near:
		if id != skip:
			Net.send(NetCodec.Msg.CHAT, payload, id)


## То же для говорящего без героя-игрока (сосед по миру, KeeperPost): at — где он стоит.
## Правило одно с игроками: в небольшой игре слышат все, на большом сервере — кто рядом.
func _spread_at(at: Vector2, payload: PackedByteArray) -> void:
	var clients: int = 0
	var near: PackedInt32Array = PackedInt32Array()
	for h in Game.players:
		var p: Player = h as Player
		if p == null or not is_instance_valid(p) or p.net_role != Player.NetRole.PROXY:
			continue
		clients += 1
		if p.dead or p.global_position.distance_to(at) <= HEAR_REACH:
			near.append(p.peer_id)
	if clients <= hear_all or near.size() == clients:
		Net.send(NetCodec.Msg.CHAT, payload)
		return
	stats["near"] = int(stats.get("near", 0)) + 1
	for id in near:
		Net.send(NetCodec.Msg.CHAT, payload, id)


func _hero_of(peer: int) -> Player:
	for h in Game.players:
		var p: Player = h as Player
		if p != null and is_instance_valid(p) and p.peer_id == peer \
				and (p.net_role == Player.NetRole.PROXY or peer == Net.my_id()):
			return p
	return null


func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


# ------------------------------------------------------------------ СОСЕД ПО МИРУ

## Котик, который живёт в этом мире (KeeperPost), написал в чат — так же, как пишут игроки:
## строкой «Ник: текст», тем же, кому слышен игрок на его месте (_spread_at). Зовут хост и
## одиночная игра. at — где он стоит. case и index — случай и номер фразы файла мира (или
## KeeperPost.CASE_READY и номер готовой фразы чата), to_slot — к кому он обращается, arg —
## число к фразе (номер постройки библиотеки для «{thing}»): слов в кадре нет, клиент берёт
## их из своей копии файла мира. false — чат выключен (режим игры, а
## в одиночной — настройка устройства): строки не будет ни у кого.
static func resident_say(nick: String, body: String, at: Vector2, case: int, index: int, to_slot: int, arg: int = 0) -> bool:
	if nick == "" or body == "":
		return false
	if not Net.is_online():
		# Одиночная игра: узла чата нет и говорить больше не с кем, но сосед говорит — строкой,
		# как сказал бы игрок. Чат выключен в настройках устройства — молчит.
		if (solo_setting if solo_setting >= 0 else Profile.read_chat()) == ChatRules.Mode.OFF:
			return false
		if not muted.has(nick):
			# Готовая фраза чата (ключ) и имя соседа — на языке игрока (WorldPack.shown); nick — ключ
			# «не слушать». Фразу файла мира перевёл KeeperRules.fill.
			Game.notify("%s: %s" % [WorldPack.shown(nick), Tr.s(body)], C_CHAT)
		return true
	var chat: NetChat = instance
	if chat == null or not is_instance_valid(chat) or not chat._active or not Net.is_host() \
			or server_mode() == ChatRules.Mode.OFF:
		return false
	chat._spread_at(at, NetCodec.encode_chat_npc(to_slot, case, index, arg))
	# В журнал сервера — как любая строка чата: взрослый видит, что говорилось в игре.
	print("ЧАТ: %s: %s" % [nick, body])
	chat.stats["resident"] = int(chat.stats.get("resident", 0)) + 1
	chat._show_resident(nick, body)
	return true


## Кадр CHAT.NPC у клиента: слова — из своей копии файла мира (она пришла с приветствием).
func _show_resident_frame(to_slot: int, case: int, index: int, arg: int = 0) -> void:
	var k: Dictionary = WorldPack.keeper()
	if k.is_empty():
		return
	var body: String = ""
	if case == KeeperPost.CASE_READY:
		# Он ответил готовой фразой чата — той же, что есть у всех игроков. Фраза — ключ:
		# на язык игрока её переводит _show_resident.
		if index < 0 or index >= ChatRules.PHRASES.size():
			return
		body = ChatRules.PHRASES[index]
	else:
		if case < 0 or case >= WorldPack.KEEPER_CASES.size():
			return
		var lines: Array = KeeperRules.phrases(k, String(WorldPack.KEEPER_CASES[case]))
		if lines.is_empty():
			return
		var whom: String = "" if to_slot == NetCodec.TEAM_NO_SLOT else NetTeam.nick_of_slot(to_slot)
		# Число к фразе — номер постройки библиотеки: её название встаёт на место «{thing}».
		var lib: Array = k.get("library", [])
		var thing: String = String(lib[arg - 1]) if arg >= 1 and arg <= lib.size() else ""
		body = KeeperRules.fill(String(lines[posmod(index, lines.size())]), whom, WorldPack.shown(thing))
	stats["resident"] = int(stats.get("resident", 0)) + 1
	_show_resident(String(k.get("name", "")), body)


## Строка соседа по миру у этого игрока: в уведомлениях и в окне чата — как у любого игрока
## (там же его можно «не слушать»). Облачко над ним рисует он сам (KeeperPost).
func _show_resident(nick: String, body: String) -> void:
	if Net.no_view or nick == "" or body == "":
		return               # выделенный сервер: экрана нет, строка уже в журнале
	if mode() == ChatRules.Mode.OFF:
		stats["hidden"] = int(stats.get("hidden", 0)) + 1
		return
	if muted.has(nick):
		stats["muted"] = int(stats.get("muted", 0)) + 1
		return
	# Готовая фраза чата (ключ) — на языке игрока; фразу файла мира перевёл KeeperRules.fill.
	body = tr(body)
	# nick — ключ «не слушать» (в истории он и лежит); на экране — имя на языке игрока.
	history.append({"slot": -1, "nick": nick, "text": body, "own": false, "n": 0, "tag": ""})
	while history.size() > HISTORY_MAX:
		history.remove_at(0)
	serial += 1
	stats["shown"] = int(stats.get("shown", 0)) + 1
	Game.notify("%s: %s" % [WorldPack.shown(nick), body], C_CHAT)


# ------------------------------------------------------------------ ПОКАЗАТЬ

## Сообщение игрока slot — у этого игрока на экране: облачко над героем и строка в HUD.
## n — номер реплики со своим текстом (0 — нет): по нему хост может её поправить (_fix).
func _show(slot: int, text_kind: bool, phrase: int, text: String, n: int = 0) -> void:
	if Net.no_view:
		return               # выделенный сервер: экрана нет, сообщение уже в журнале
	var allowed: int = mode()
	if allowed == ChatRules.Mode.OFF or (text_kind and allowed < ChatRules.Mode.TEXT):
		stats["hidden"] = int(stats["hidden"]) + 1
		return
	var nick: String = NetTeam.nick_of_slot(slot)
	var tag: String = tag_of_slot(slot)
	if is_muted(nick, tag):
		stats["muted"] = int(stats["muted"]) + 1
		return
	var body: String = text
	if text_kind:
		body = String(ChatFilter.clean(text)["text"])   # второй раз: хост мог быть чужим
	elif phrase >= 0 and phrase < ChatRules.PHRASES.size():
		# Готовая фраза пришла номером: каждый видит её на своём языке.
		body = tr(ChatRules.PHRASES[phrase])
	else:
		return
	if body == "":
		return
	var own: bool = slot == int(Net.session.get("slot", -1))
	history.append({"slot": slot, "nick": nick, "text": body, "own": own, "n": n if text_kind else 0, "tag": tag})
	while history.size() > HISTORY_MAX:
		history.remove_at(0)
	serial += 1
	stats["shown"] = int(stats["shown"]) + 1
	var hero: Player = _hero_of_slot(slot)
	if hero != null:
		_add_bubble(hero)
		(hero.get_node("ChatBubble") as Bubble).say(body, n if text_kind else 0)
	Game.notify("%s: %s" % [nick, body], C_OWN if own else C_CHAT)


## Хост поправил реплику n игрока slot: цензор счёл её обидной уже после того, как её
## показали. Слова меняются там, где они ещё видны: в окне чата, в облачке над героем и в
## строке HUD. Реплики нет (не дошла, игрока не слушают) — править нечего.
func _fix(slot: int, n: int, text: String) -> void:
	if Net.no_view or n <= 0:
		return
	var body: String = String(ChatFilter.clean(text)["text"])
	if body == "":
		return
	for i in range(history.size() - 1, -1, -1):
		var h: Dictionary = history[i]
		if int(h.get("n", 0)) != n or int(h["slot"]) != slot:
			continue
		var old: String = String(h["text"])
		if old == body:
			return
		h["text"] = body
		serial += 1
		stats["fixed"] = int(stats.get("fixed", 0)) + 1
		var hero: Player = _hero_of_slot(slot)
		var bubble: Bubble = hero.get_node_or_null("ChatBubble") as Bubble if hero != null else null
		if bubble != null and bubble.n == n:
			bubble.resay(body)
		if UI.hud != null:
			UI.hud.replace_note("%s: %s" % [String(h["nick"]), old], "%s: %s" % [String(h["nick"]), body])
		return


func _hero_of_slot(slot: int) -> Player:
	if slot == int(Net.session.get("slot", -1)):
		return Game.local_player as Player
	var peer: int = NetTeam._peer_of_slot(slot)
	if peer == 0:
		return null
	for h in Game.players:
		var p: Player = h as Player
		if p != null and is_instance_valid(p) and p.peer_id == peer and p != Game.local_player:
			return p
	return null


## Облачко чата на герое (свой, прокси, марионетка) — отдельным узлом-ребёнком.
func _add_bubble(h) -> void:
	var p: Node = h as Node
	if p == null or not is_instance_valid(p) or p.get_node_or_null("ChatBubble") != null:
		return
	var b: Bubble = Bubble.new()
	b.name = "ChatBubble"
	p.add_child(b)
	_hint.call_deferred()


## Как открыть чат — строкой один раз за сессию, когда рядом появился товарищ. Сценарии
## считают строки HUD сами — им подсказка не нужна.
func _hint() -> void:
	if _hinted or not _active or Game.scenario_mode or Net.no_view or Game.players.size() < 2 \
			or closed_reason() != "":
		return
	_hinted = true
	Game.notify("Чат с друзьями: кнопка «чат»" if UI.touch_on else "Чат с друзьями: клавиша T или Enter", C_CHAT)   # i18n: таблица — переводит Game.notify


# ------------------------------------------------------------------ ОБЛАЧКО НАД ГЕРОЕМ

## Облачко реплики над героем — то же, что у жителей Мурграда (SpeechBubble). Рисунок
## героя не тронут; ник (NetPlayers.NickTag) остаётся под облачком. Перерисовывается,
## только пока гаснет.
class Bubble extends Node2D:
	const COLS: int = 22
	const MAX_LINES: int = 4
	## Низ облачка над серединой героя, px: выше головы и ника.
	const LIFT: float = 22.0

	var lines: PackedStringArray = PackedStringArray()
	var left: float = 0.0
	## Сколько секунд облачко уже видно: первые SpeechBubble.GROW оно растёт.
	var age: float = 0.0
	## Номер реплики, которая сейчас в облачке (0 — фраза или пусто).
	var n: int = 0

	func _ready() -> void:
		z_index = 2
		set_process(false)

	## Показать реплику: чем длиннее, тем дольше висит (3–6,5 с). number — номер реплики со
	## своим текстом: по нему облачко узнаёт, что правят его слова.
	func say(text: String, number: int = 0) -> void:
		lines = SpeechBubble.wrap(text, COLS, MAX_LINES)
		left = clampf(2.5 + 0.06 * float(text.length()), 3.0, 6.5)
		age = 0.0
		n = number
		set_process(true)
		queue_redraw()

	## Хост поправил реплику, которая сейчас в облачке: слова другие, время то же.
	func resay(text: String) -> void:
		if lines.is_empty():
			return
		lines = SpeechBubble.wrap(text, COLS, MAX_LINES)
		queue_redraw()

	func _process(delta: float) -> void:
		left -= delta
		var growing: bool = age < SpeechBubble.GROW
		age += delta
		if left <= 0.0:
			lines = PackedStringArray()
			set_process(false)
			queue_redraw()
		elif left < SpeechBubble.FADE or growing:
			queue_redraw()

	func _draw() -> void:
		var p: Node = get_parent()
		if lines.is_empty() or p == null or p.get("dead") == true:
			return
		SpeechBubble.draw(self, lines, -Player.SIZE.y * 0.5 - LIFT, clampf(left / SpeechBubble.FADE, 0.0, 1.0),
				age / SpeechBubble.GROW)
