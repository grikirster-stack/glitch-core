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
## Кто что видит. Режим игры задаёт хозяин (Net.session["chat"], ChatRules.mode_for_host);
## настройка «Чат по сети» на своём устройстве (Profile.read_chat) может только урезать
## его: «только фразы» — чужой текст не показывается и свой не пишется, «выключен» —
## не видно и не слышно ничего. Любого игрока можно перестать слушать (toggle_mute).
##
## Большой сервер. Игроков больше HEAR_ALL — сообщение уходит только тем, чей герой не
## дальше HEAR_REACH от говорящего: на сорок игроков общий чат — сплошной шум, а
## рассылка каждому стоит хосту времени (как события NetPlayers._send_near).
##
## Журнал. Хост печатает в консоль каждое прошедшее сообщение так, как его увидели
## игроки (после фильтра), и отметку, сколько мест заменено: взрослый, который держит
## сервер, может прочесть, о чём говорили. Исходный текст и uid не пишутся.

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

var main: Node = null
## Последние сообщения, которые этот игрок видел: [{slot, nick, text, own}].
var history: Array = []
## Счётчик показанных сообщений (окно чата перерисовывается по нему).
var serial: int = 0
## Кого этот игрок не слушает: ник → true. Помнится, пока игра запущена: перелёт в
## другой биом (новая сессия, новая сцена) список не сбрасывает.
static var muted: Dictionary = {}
## Настройка «Чат по сети» этого устройства (ChatRules.Mode).
var own_setting: int = ChatRules.Mode.TEXT
## Замеры и проверки сценария mp_chat.
var stats: Dictionary = {}
## Игроков не больше — сообщение слышат все (HEAR_ALL; сценарий ставит 0 — «большой сервер»).
var hear_all: int = HEAR_ALL

var _active: bool = false
var _senders: Dictionary = {}     ## хост: ключ игрока → память ChatRules.new_sender()
var _hinted: bool = false         ## подсказка «как открыть чат» уже была в этой сессии
var _told: Dictionary = {}        ## хост: пир → [строка, когда] — одну и ту же строку не частим


func start(p_main: Node) -> void:
	main = p_main
	instance = self
	name = "NetChat"
	add_to_group("net_chat")
	Net.session_started.connect(_begin)
	Net.session_ended.connect(_end)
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
	stats = {"sent": 0, "refused": 0, "shown": 0, "hidden": 0, "muted": 0, "filtered": 0, "near": 0}
	own_setting = Profile.read_chat()
	Net.on(NetCodec.Msg.CHAT, _on_chat)
	for h in Game.players:
		_add_bubble(h)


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


## Почему чат сейчас не открыть ("" — открыть можно).
static func closed_reason() -> String:
	if instance == null or not instance._active or not Net.is_online():
		return "Чат есть только в игре по сети"
	if server_mode() == ChatRules.Mode.OFF:
		return ChatRules.NOTE_OFF
	if instance.own_setting == ChatRules.Mode.OFF:
		return "Чат выключен в настройках игры"
	return ""


## Почему свой текст сейчас не написать ("" — можно).
static func text_closed_reason() -> String:
	var why: String = closed_reason()
	if why != "":
		return why
	if server_mode() < ChatRules.Mode.TEXT:
		return "В этой игре говорят готовыми фразами"
	if instance.own_setting < ChatRules.Mode.TEXT:
		return "Свой текст выключен в настройках игры"
	return ""


func is_muted(nick: String) -> bool:
	return muted.has(nick)


## Перестать слушать игрока или слушать снова. true — теперь не слушаем.
func toggle_mute(nick: String) -> bool:
	if nick == "":
		return false
	if muted.has(nick):
		muted.erase(nick)
		return false
	muted[nick] = true
	return true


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
	var text_kind: bool = int(d["kind"]) == NetCodec.ChatEv.TEXT
	if Net.is_host():
		if sender != 1:
			_host_say(sender, text_kind, int(d["phrase"]), String(d["text"]))
	elif sender == 1:
		_show(int(d["slot"]), text_kind, int(d["phrase"]), String(d["text"]))


# ------------------------------------------------------------------ ХОСТ

## Сообщение игрока peer (1 — сам хост): решить, разослать, записать в журнал.
func _host_say(peer: int, text_kind: bool, phrase: int, text: String) -> void:
	if not Net.peers.has(peer):
		return
	var r: Dictionary = ChatRules.judge(_sender(peer), _now(), server_mode(), text_kind, phrase, text)
	var nick: String = String(Net.peers[peer].get("nick", "?"))
	if not bool(r["ok"]):
		stats["refused"] = int(stats["refused"]) + 1
		if String(r["why"]) != "":
			_tell(peer, String(r["why"]))
		return
	if String(r["note"]) != "":
		_tell(peer, String(r["note"]))
		if String(r["note"]).begins_with(ChatRules.NOTE_MUTED):
			print("ЧАТ: %s — свой текст отключён на %d мин (фильтр)" % [nick, ceili(ChatRules.MUTE_SEC / 60.0)])
	var slot: int = int(Net.peers[peer].get("slot", 0))
	var kind: int = NetCodec.ChatEv.TEXT if text_kind else NetCodec.ChatEv.PHRASE
	_spread(peer, NetCodec.encode_chat(kind, slot, phrase, String(r["text"])))
	stats["sent"] = int(stats["sent"]) + 1
	var mark: String = ""
	if int(r["hits"]) > 0:
		stats["filtered"] = int(stats["filtered"]) + 1
		mark = "  [фильтр: %d%s]" % [int(r["hits"]), ", личное" if bool(r["personal"]) else ""]
	print("ЧАТ: %s: %s%s" % [nick, String(r["text"]), mark])
	_show(slot, text_kind, phrase, String(r["text"]))


## Память о говорившем. Ключ — uid (выйти и войти, чтобы сбросить штраф, не выйдет);
## у профиля без uid — номер соединения.
func _sender(peer: int) -> Dictionary:
	var uid: int = int(Net.peers.get(peer, {}).get("uid", 0))
	var key: String = "u%d" % uid if uid != 0 else "p%d" % peer
	if not _senders.has(key):
		if _senders.size() >= SENDERS_MAX:
			_senders.erase(_senders.keys()[0])
		_senders[key] = ChatRules.new_sender()
	return _senders[key]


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
func _spread(peer: int, payload: PackedByteArray) -> void:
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
		Net.send(NetCodec.Msg.CHAT, payload)
		return
	stats["near"] = int(stats["near"]) + 1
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


# ------------------------------------------------------------------ ПОКАЗАТЬ

## Сообщение игрока slot — у этого игрока на экране: облачко над героем и строка в HUD.
func _show(slot: int, text_kind: bool, phrase: int, text: String) -> void:
	if Net.no_view:
		return               # выделенный сервер: экрана нет, сообщение уже в журнале
	var allowed: int = mode()
	if allowed == ChatRules.Mode.OFF or (text_kind and allowed < ChatRules.Mode.TEXT):
		stats["hidden"] = int(stats["hidden"]) + 1
		return
	var nick: String = NetTeam.nick_of_slot(slot)
	if muted.has(nick):
		stats["muted"] = int(stats["muted"]) + 1
		return
	var body: String = text
	if text_kind:
		body = String(ChatFilter.clean(text)["text"])   # второй раз: хост мог быть чужим
	elif phrase >= 0 and phrase < ChatRules.PHRASES.size():
		body = ChatRules.PHRASES[phrase]
	else:
		return
	if body == "":
		return
	var own: bool = slot == int(Net.session.get("slot", -1))
	history.append({"slot": slot, "nick": nick, "text": body, "own": own})
	while history.size() > HISTORY_MAX:
		history.remove_at(0)
	serial += 1
	stats["shown"] = int(stats["shown"]) + 1
	var hero: Player = _hero_of_slot(slot)
	if hero != null:
		_add_bubble(hero)
		(hero.get_node("ChatBubble") as Bubble).say(body)
	Game.notify("%s: %s" % [nick, body], C_OWN if own else C_CHAT)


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
	Game.notify("Чат с друзьями: кнопка «чат»" if UI.touch_on else "Чат с друзьями: клавиша T или Enter", C_CHAT)


## Перенос по словам на строки не длиннее cols символов, не больше max_lines строк;
## слово длиннее строки режется, лишнее заканчивается многоточием.
static func wrap(text: String, cols: int, max_lines: int) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var line: String = ""
	for word in text.split(" ", false):
		var w: String = word
		while w.length() > cols:
			if line != "":
				out.append(line)
				line = ""
			out.append(w.substr(0, cols))
			w = w.substr(cols)
		if line == "":
			line = w
		elif line.length() + 1 + w.length() <= cols:
			line += " " + w
		else:
			out.append(line)
			line = w
	if line != "":
		out.append(line)
	if out.size() > max_lines:
		out.resize(max_lines)
		var last: String = out[max_lines - 1]
		out[max_lines - 1] = last.substr(0, mini(last.length(), cols - 1)) + "…"
	return out


# ------------------------------------------------------------------ ОБЛАЧКО НАД ГЕРОЕМ

## Облачко реплики над героем — как у жителей Мурграда (VillageCat): светлая плашка с
## хвостиком, текст 7 px. Рисунок героя не тронут; ник (NetPlayers.NickTag) остаётся
## под облачком. Перерисовывается, только пока гаснет.
class Bubble extends Node2D:
	const FONT_SIZE: int = 7
	const LINE_H: float = 8.0
	const COLS: int = 22
	const MAX_LINES: int = 4
	## Низ облачка над серединой героя, px: выше головы и ника.
	const LIFT: float = 22.0
	const FADE: float = 0.4

	var lines: PackedStringArray = PackedStringArray()
	var left: float = 0.0

	func _ready() -> void:
		z_index = 2
		set_process(false)

	## Показать реплику: чем длиннее, тем дольше висит (3–6,5 с).
	func say(text: String) -> void:
		lines = NetChat.wrap(text, COLS, MAX_LINES)
		left = clampf(2.5 + 0.06 * float(text.length()), 3.0, 6.5)
		set_process(true)
		queue_redraw()

	func _process(delta: float) -> void:
		left -= delta
		if left <= 0.0:
			lines = PackedStringArray()
			set_process(false)
			queue_redraw()
		elif left < FADE:
			queue_redraw()

	func _draw() -> void:
		var p: Node = get_parent()
		if lines.is_empty() or p == null or p.get("dead") == true:
			return
		var font: Font = ThemeDB.fallback_font
		var w: float = 0.0
		for l in lines:
			w = maxf(w, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x)
		var h: float = LINE_H * float(lines.size()) + 4.0
		var bottom: float = -Player.SIZE.y * 0.5 - LIFT
		var r: Rect2 = Rect2(-w * 0.5 - 3.0, bottom - h, w + 6.0, h)
		var a: float = clampf(left / FADE, 0.0, 1.0)
		draw_rect(r.grow(1.0), Color(0.16, 0.12, 0.16, a))
		draw_rect(r, Color(1.0, 0.97, 0.9, a))
		draw_rect(Rect2(-1.0, r.end.y, 3.0, 2.0), Color(1.0, 0.97, 0.9, a))
		for k in lines.size():
			draw_string(font, Vector2(r.position.x + 3.0, r.position.y + 2.0 + LINE_H * float(k + 1) - 1.0),
					lines[k], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(0.2, 0.14, 0.18, a))
