extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_chat: чат по сети (docs/chat.md) — готовые фразы и свой текст с фильтром.
##
## Хост и два клиента (Аня, Борис), режим игры — «фразы и свой текст»:
##  * режим чата приходит клиенту в приветствии;
##  * фраза Ани встаёт облачком над её героем у всех троих и строкой «Аня: …» в HUD;
##  * её текст с грубым словом и телефоном доходит до всех уже с «мяу», а ей самой —
##    строка, почему так не надо; остальным эта строка не приходит;
##  * пять фраз Бориса подряд — проходит запас ChatRules.BURST, остальным — «не так быстро»;
##  * хозяин переводит игру в «только фразы» — текст Ани отклонён с объяснением;
##  * Борис перестал слушать Аню — её фразу он не видит, остальные видят;
##  * у Бориса чат выключен настройкой — фразу хоста он не видит и сам сказать не может;
##  * окно чата у Ани: Enter открывает, окно забирает ввод, буквы не доходят до героя,
##    фраза и строка текста уходят из окна, Esc закрывает;
##  * мусор вместо сообщения хост пропускает молча.
##
## Таблицы фильтра и решение хоста (частота, повтор, штрафы) без сети — tools/net_test.gd.

const NICKS: Array = ["Аня", "Борис"]
const WAIT: float = 8.0
## После барьера: чужое сообщение, если бы ушло не туда, успело бы дойти.
const GRACE: float = 0.5
const RUDE_TEXT: String = "привет, ты дебил 89161234567"
const RUDE_SHOWN: String = "привет, ты мяу мяу"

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
	ok("хост: текст Ани пришёл с «мяу» вместо грубого слова и телефона",
			await wait_until(func() -> bool: return _said(NICKS[0], RUDE_SHOWN) == 1, WAIT), str(c.history))
	ok("хост: замечание про безопасность — только Ане", _noted(ChatRules.NOTE_PERSONAL) == 0
			and int(c.stats["filtered"]) == 1, str(c.stats))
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

	# --- Борис не слушает Аню: остальные её слышат.
	await barrier("mute")
	ok("хост: фразу Ани слышит", await wait_until(func() -> bool: return _said(NICKS[0], "Привет!") == 1, WAIT))
	await barrier("mute_done")

	# --- Говорит хост.
	await barrier("host")
	c.say_phrase(14)
	ok("хост: своя фраза — своим цветом, облачко над своим героем",
			await wait_until(func() -> bool: return _said(host_nick, "Молодец!") == 1, WAIT)
			and _bubble(player) == "Молодец!" and bool(c.history[c.history.size() - 1]["own"]), str(c.history))
	await barrier("host_done")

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
	ok("хост: битые кадры чата пропущены молча", int(c.stats["sent"]) == sent0
			and int(c.stats["refused"]) <= refused0 + 1, str(c.stats))
	await barrier("done")
	Game.notification.disconnect(_on_note)
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	Game.notification.connect(_on_note)
	if i == 0:
		await _run_anya()
	else:
		await _run_boris()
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
	ok("c0: свой текст вернулся уже с «мяу»", await wait_until(func() -> bool: return _said(me, RUDE_SHOWN) == 1, WAIT),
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

	await barrier("mute")
	c.say_phrase(0)
	ok("c0: фраза ушла и вернулась", await wait_until(func() -> bool: return _said(me, "Привет!") == 1, WAIT))
	await barrier("mute_done")

	await barrier("host")
	ok("c0: фраза хоста — облачко над его героем",
			await wait_until(func() -> bool: return _said(host_nick, "Молодец!") == 1, WAIT)
			and _bubble(np().heroes.get(1) as Player) == "Молодец!", "облачко «%s», хост «%s»" % [
			_bubble(np().heroes.get(1) as Player), host_nick])
	await barrier("host_done")

	await barrier("window")
	await wait(ChatRules.REFILL_SEC * 2.0 + 0.5)   # запас сообщений вернулся
	await _window(me)
	await barrier("window_done", -1, 40.0)
	await barrier("junk")
	await barrier("done")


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
	ok("c1: текст Ани пришёл с «мяу»", await wait_until(func() -> bool: return _said(NICKS[0], RUDE_SHOWN) == 1, WAIT),
			str(c.history))
	await wait(GRACE)
	ok("c1: исходного текста и чужого замечания нет", _noted(ChatRules.NOTE_PERSONAL) == 0
			and not str(c.history).contains("дебил") and not str(c.history).contains("8916"))
	await barrier("text_done")

	await barrier("burst")
	for k in 5:
		c.say_phrase(k)
	ok("c1: из пяти фраз подряд показаны %d, на остальные — «не так быстро»" % ChatRules.BURST,
			await wait_until(func() -> bool:
				return _said(me) == ChatRules.BURST and _noted(ChatRules.NOTE_FAST) == 2, WAIT),
			"показано %d, отказов %d" % [_said(me), _noted(ChatRules.NOTE_FAST)])
	await barrier("burst_done")

	await barrier("phrases_only")
	await barrier("phrases_only_done")

	ok("c1: перестал слушать Аню", c.toggle_mute(NICKS[0]) and c.is_muted(NICKS[0]))
	await barrier("mute")
	ok("c1: фраза Ани до него дошла, но не показана",
			await wait_until(func() -> bool: return int(c.stats["muted"]) == 1, WAIT)
			and _said(NICKS[0], "Привет!") == 0, str(c.stats))
	await barrier("mute_done")
	c.toggle_mute(NICKS[0])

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

	await barrier("window")
	await barrier("window_done", -1, 40.0)

	await barrier("junk")
	Net.send(NetCodec.Msg.CHAT, PackedByteArray([9, 9, 9]))
	Net.send(NetCodec.Msg.CHAT, PackedByteArray())
	Net.send(NetCodec.Msg.CHAT, PackedByteArray([NetCodec.ChatEv.TEXT, 0, 200, 65]))
	Net.send(NetCodec.Msg.CHAT, NetCodec.encode_chat(NetCodec.ChatEv.PHRASE, 0, 200))
	await barrier("done")
