extends ScenarioBase
## Пару закрыл другой игрок (#1516, ADR-034 «Вражда и мир»): второму — строка в ленте. Правила хоста
## без двух процессов, как в fair_raid: настоящий герой и два гостя, Аня и Вера. У остальных событий
## вражды строка была (вызов, «принят», начало, раунд, итог, налёт), а здесь вражда или «Ждём ответ
## до рассвета» у второго молча пропадали.
##  * Вера отклонила вызов Ани — Ане «Вызов отклонён · Вера.»; сама отменила свой — Ане «Вызов
##    отменён · Вера.»; вызов без ответа до рассвета — Ане «Вызов остался без ответа · Вера.»;
##  * Вера помирилась посреди вражды — Ане «Вражда окончена миром · Вера. Флажок никому.»;
##  * Ани нет в сети — отметка в книге двора и в файле мира, клиенту она не идёт; вернулась —
##    строка один раз;
##  * Вера вышла из ярмарки посреди вражды — Ане «Вражда окончена · Вера больше не на ярмарке…»;
##  * Вера вышла с неотвеченным вызовом — Ане «Вызов отклонён», в журнале не остаётся «Мир»;
##  * мир, когда соперник ведёт, — это сдача (NeighborFair.forfeits): Вера позади 0–1 и «мирится»
##    или выходит — ей поражение, Ане победа, флажок и строка; Аня впереди и мирится сама — мир
##    без флажка; Ани нет в сети — флажок сразу, строка при возвращении; герой позади Снежка —
##    в журнале «Сдаться» и предупреждение, сдался — флажок Снежку;
##  * раунды сыграны без Ани — вернулась, и ей счёт; вражду без неё доиграли — итог с именем соперника, один раз:
##    поражение, победа с флажком, ничья побед с суммой очков, вражда со Снежком; отметка живёт в файле мира;
##  * кривую отметку из файла не берём; строки влезают в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const HOME := 7401
const ANYA := 7402
const VERA := 7403
const DECLINED := "Вызов отклонён · %s."
const CANCELLED := "Вызов отменён · %s."
const UNANSWERED := "Вызов остался без ответа · %s."
const MADE_PEACE := "Вражда окончена миром · %s. Флажок никому."
const GONE := "Вражда окончена · %s больше не на ярмарке. Флажок никому."
const GAVE_UP := "Вражда проиграна: сдача при победах %d–%d. Флажок — сопернику."
const GAVE_UP_WON := "Вражда выиграна · %s сдаётся. Флажок — тебе."
const GONE_WON := "Вражда выиграна · %s больше не на ярмарке. Флажок — тебе."
const OVER_WON := "Пока тебя не было — вражда выиграна · {who} · {score}. Флажок — тебе!"
const OVER_LOST := "Пока тебя не было — вражда проиграна · {who} · {score}. Флажок — сопернику."
const OVER_DRAW := "Пока тебя не было — вражда вничью · {who} · {score}. Флажок никому."
const ROUNDS := "Вражда · пока тебя не было: победы %d–%d. Выбери дело на завтра в журнале."
const BEHIND_BOARD := "Ты не впереди. Сдаться — значит отдать флажок сопернику. Можно ещё отыграться."


class Guest:
	extends Node2D
	var net_uid: int
	var nick: String
	var dead := false
	var server_ghost := false
	var net_role := 0
	var told: Array = []

	func _init(uid: int, label: String) -> void:
		net_uid = uid
		nick = label

	func tell(message: String, _color: Color) -> void:
		told.append(message)


var _anya: Guest
var _vera: Guest


func run() -> void:
	var initial_role: int = Net.role
	var initial_uid: int = player.net_uid
	var initial_players: Array = Game.players
	var initial_day: int = Game.day_number
	var initial_time: float = Game.time_of_day
	_anya = Guest.new(ANYA, "Аня")
	_vera = Guest.new(VERA, "Вера")
	Net.role = Net.Role.HOST
	Game.players = [player, _anya, _vera]
	player.net_uid = HOME
	var joined: bool = _act(player, Fair.Act.JOIN) and _act(_anya, Fair.Act.JOIN) and _act(_vera, Fair.Act.JOIN)
	ok("три двора записались на ярмарку", joined)
	if joined:
		_check_calls()
		_check_peace()
		_check_absent()
		_check_order()
		_check_leave()
		_check_forfeit()
		_check_ended_without()
		_check_forfeit_to_bot()
		_check_book()
		_check_feed()
	Net.role = initial_role
	player.net_uid = initial_uid
	Game.players = initial_players
	Game.day_number = initial_day
	Game.time_of_day = initial_time
	Game.fair = Fair.new()
	_anya.free()
	_vera.free()
	finish()


## Вызов: отклонён, отменён, остался без ответа.
func _check_calls() -> void:
	var a: int = _id(_anya)
	var v: int = _id(_vera)
	_fresh_shift()
	ok("Аня вызвала Веру", _act(_anya, Fair.Act.INVITE, v) and _phase(_anya) == Fair.Phase.SENT
			and _phase(_vera) == Fair.Phase.OFFER)
	_anya.told.clear()
	_vera.told.clear()
	ok("Вера отклонила — Ане строка «Вызов отклонён · Вера.», вражды и «Мира» нет", _act(_vera, Fair.Act.PEACE, a)
			and _heard(_anya, DECLINED, "Вера") == 1 and _anya.told.size() == 1 and _vera.told.is_empty()
			and _phase(_anya) == Fair.Phase.FREE and _result(_anya) == Fair.Result.NONE, _all(_anya))

	_fresh_shift()
	ok("Вера вызвала Аню", _act(_vera, Fair.Act.INVITE, a) and _phase(_anya) == Fair.Phase.OFFER)
	_anya.told.clear()
	_vera.told.clear()
	ok("Вера отменила свой вызов — Ане строка «Вызов отменён · Вера.»", _act(_vera, Fair.Act.PEACE, a)
			and _heard(_anya, CANCELLED, "Вера") == 1 and _anya.told.size() == 1 and _vera.told.is_empty()
			and _phase(_anya) == Fair.Phase.FREE and _result(_anya) == Fair.Result.NONE, _all(_anya))

	_fresh_shift()
	ok("Аня снова вызвала Веру", _act(_anya, Fair.Act.INVITE, v))
	_anya.told.clear()
	_vera.told.clear()
	_dawn()
	ok("ответа до рассвета нет — Ане строка «Вызов остался без ответа · Вера.», Вере её нет",
			_heard(_anya, UNANSWERED, "Вера") == 1 and _heard(_vera, UNANSWERED, "Вера") == 0
			and _heard(_vera, UNANSWERED, "Аня") == 0 and _phase(_anya) == Fair.Phase.FREE, _all(_anya))
	ok("вызов соседа без ответа строки не даёт: звал не игрок", _bot_call_expires())


## Сосед зовёт сам (called), герой молчит до рассвета: строки «без ответа» нет ни у кого.
func _bot_call_expires() -> bool:
	var y: Dictionary = Game.fair._yards[_id(_anya)]
	Fair._offer(y, Fair.ANGLER, Fair.Phase.OFFER)
	y["called"] = true
	_anya.told.clear()
	_dawn()
	return _phase(_anya) == Fair.Phase.FREE and _heard_part(_anya, "без ответа") == 0


## «Помириться» посреди вражды.
func _check_peace() -> void:
	var a: int = _id(_anya)
	_feud()
	ok("вражда Ани и Веры идёт", _phase(_anya) == Fair.Phase.PLAY and _phase(_vera) == Fair.Phase.PLAY)
	_anya.told.clear()
	_vera.told.clear()
	ok("Вера помирилась — Ане строка «Вражда окончена миром · Вера. Флажок никому.»", _act(_vera, Fair.Act.PEACE, a)
			and _heard(_anya, MADE_PEACE, "Вера") == 1 and _anya.told.size() == 1 and _vera.told.is_empty(), _all(_anya))
	ok("у обеих «Мир», флажков нет, обе свободны", _result(_anya) == Fair.Result.PEACE and _result(_vera) == Fair.Result.PEACE
			and _phase(_anya) == Fair.Phase.FREE and int(Game.fair.view(_anya)["flags"]) == 0
			and int(Game.fair.view(_vera)["flags"]) == 0)


## Второго нет в сети: отметка в книге двора, строка — когда вернётся.
func _check_absent() -> void:
	var a: int = _id(_anya)
	_feud()
	Game.fair.disconnect_hero(_anya)
	Game.players.erase(_anya)
	_anya.told.clear()
	ok("Ани нет в сети, Вера помирилась — Ане пока ничего, отметка в книге двора", _act(_vera, Fair.Act.PEACE, a)
			and _anya.told.is_empty() and Game.fair._yards[a].get("peace_news") == "Вера"
			and Game.fair._yards[a].get("peace_left") == false)
	var view: Dictionary = Game.fair.view(_anya)
	ok("клиенту отметка не идёт: в личной таблице её нет, итог — «Мир»", not view.has("peace_news")
			and not view.has("peace_left") and int(view["result"]) == Fair.Result.PEACE)
	var game: Dictionary = Save.decode(Save.encode({"game": {"network_fair": Game.fair.save_state()}}))["game"]
	Game.fair.restore(game["network_fair"])
	ok("отметка пережила запись и загрузку мира", Game.fair._yards.has(a) and Game.fair._yards[a].get("peace_news") == "Вера")
	Game.players.append(_anya)
	Game.fair.reconnect(_anya)
	Game.fair.reconnect(_anya)
	ok("Аня вернулась — строка о мире один раз, второй вход её не повторяет", _heard(_anya, MADE_PEACE, "Вера") == 1
			and _anya.told.size() == 1 and not Game.fair._yards[a].has("peace_news")
			and not Game.fair._yards[a].has("peace_left"), _all(_anya))


## Вернувшемуся две строки — в порядке событий. Вражды сейчас нет: налёт её начал, мир закончил —
## сначала о налёте. Вражда идёт: её начал налёт, а мир был со старым соперником — сначала о мире.
func _check_order() -> void:
	var a: int = _id(_anya)
	var y: Dictionary = Game.fair._yards[a]
	y["peace_news"] = "Вера"
	y["raid_news"] = true
	y["raider"] = "Вера"
	y["taken"] = 2
	_anya.told.clear()
	Game.fair.reconnect(_anya)
	var calm: bool = _anya.told.size() == 2 and Tr.shown(String(_anya.told[0])).begins_with("Пока тебя не было — налёт · Вера") \
			and _heard(_anya, MADE_PEACE, "Вера") == 1 and Tr.shown(String(_anya.told[1])) == Tr.s(MADE_PEACE) % "Вера"
	ok("вражды нет — вернувшейся сначала строка о налёте, потом о мире", calm, _all(_anya))
	_feud()
	y = Game.fair._yards[a]
	y["peace_news"] = "Боря"
	y["raid_news"] = true
	_anya.told.clear()
	Game.fair.reconnect(_anya)
	var feud: bool = _anya.told.size() == 2 and Tr.shown(String(_anya.told[0])) == Tr.s(MADE_PEACE) % "Боря" \
			and Tr.shown(String(_anya.told[1])).contains("Идёт вражда")
	ok("вражда идёт — сначала строка о мире со старым соперником, потом о налёте, который начал новую", feud, _all(_anya))
	y["raider"] = ""
	y["taken"] = 0
	_act(_vera, Fair.Act.PEACE, a)


## Двор убран с ярмарки (NeighborFair.depart): посреди вражды и с неотвеченным вызовом. Кнопки выхода
## у игрока нет — так уходит давно не заходивший (_make_room).
func _check_leave() -> void:
	_feud()
	_anya.told.clear()
	ok("Вера вышла из ярмарки посреди вражды — Ане строка «…Вера больше не на ярмарке. Флажок никому.»",
			_leave(_vera) and _heard(_anya, GONE, "Вера") == 1 and _anya.told.size() == 1
			and _phase(_anya) == Fair.Phase.FREE and _result(_anya) == Fair.Result.PEACE
			and Game.fair.view(_vera).is_empty(), _all(_anya))

	ok("Вера записалась снова", _act(_vera, Fair.Act.JOIN))
	_fresh_shift()
	ok("Аня вызвала Веру", _act(_anya, Fair.Act.INVITE, _id(_vera)) and _result(_anya) == Fair.Result.NONE)
	_anya.told.clear()
	ok("Вера вышла, не ответив, — Ане «Вызов отклонён · Вера.», а не «Мир · победы 0–0»",
			_leave(_vera) and _heard(_anya, DECLINED, "Вера") == 1 and _anya.told.size() == 1
			and _phase(_anya) == Fair.Phase.FREE and _result(_anya) == Fair.Result.NONE, _all(_anya))

	ok("Вера записалась ещё раз", _act(_vera, Fair.Act.JOIN))
	_fresh_shift()
	ok("Вера вызвала Аню", _act(_vera, Fair.Act.INVITE, _id(_anya)))
	_anya.told.clear()
	ok("Вера вышла со своим вызовом — Ане «Вызов отменён · Вера.»", _leave(_vera)
			and _heard(_anya, CANCELLED, "Вера") == 1 and _result(_anya) == Fair.Result.NONE, _all(_anya))
	ok("Вера вернулась на ярмарку", _act(_vera, Fair.Act.JOIN))

	# Вражда с соседом: сказать некому — строк игрокам нет.
	_fresh_shift()
	_anya.told.clear()
	_vera.told.clear()
	ok("мир со Снежком и выход из вражды с ним других игроков не тревожат", _act(_anya, Fair.Act.INVITE, Fair.ANGLER)
			and _act(_anya, Fair.Act.ACCEPT, Fair.ANGLER) and _act(_anya, Fair.Act.PEACE, Fair.ANGLER)
			and _vera.told.is_empty() and _heard_part(_anya, "Вражда окончена") == 0, _all(_vera))


## Мир, когда соперник ведёт, — это сдача (NeighborFair.forfeits): игрок против игрока.
func _check_forfeit() -> void:
	_lead(_anya, _vera)
	var a: int = _id(_anya)
	ok("после раунда Аня ведёт 1–0: Вере мир — это сдача, Ане — по-прежнему мир", Fair.forfeits(Game.fair.view(_vera))
			and not Fair.forfeits(Game.fair.view(_anya)) and int(Game.fair.view(_vera)["losses"]) == 1
			and int(Game.fair.view(_anya)["wins"]) == 1)
	var flags: int = _flags(_anya)
	_anya.told.clear()
	_vera.told.clear()
	ok("Вера сдалась — ей поражение и строка, Ане победа, флажок и строка", _act(_vera, Fair.Act.PEACE, a)
			and _result(_vera) == Fair.Result.LOST and _result(_anya) == Fair.Result.WON
			and _flags(_anya) == flags + 1 and _flags(_vera) == 0 and _phase(_anya) == Fair.Phase.FREE
			and _vera.told.size() == 1 and Tr.shown(String(_vera.told[0])) == Tr.s(GAVE_UP) % [0, 1]
			and _anya.told.size() == 1 and _heard(_anya, GAVE_UP_WON, "Вера") == 1, _all(_anya) + " || " + _all(_vera))

	_lead(_anya, _vera)
	flags = _flags(_anya)
	_vera.told.clear()
	ok("Аня ведёт и мирится сама — мир без флажка, как раньше", _act(_anya, Fair.Act.PEACE, _id(_vera))
			and _result(_anya) == Fair.Result.PEACE and _result(_vera) == Fair.Result.PEACE and _flags(_anya) == flags
			and _flags(_vera) == 0 and _heard(_vera, MADE_PEACE, "Аня") == 1 and _vera.told.size() == 1, _all(_vera))

	_lead(_anya, _vera)
	flags = _flags(_anya)
	_anya.told.clear()
	ok("Вера вышла из ярмарки при 0–1 — тоже сдача: Ане победа, флажок и строка", _leave(_vera)
			and _result(_anya) == Fair.Result.WON and _flags(_anya) == flags + 1 and _anya.told.size() == 1
			and _heard(_anya, GONE_WON, "Вера") == 1, _all(_anya))
	ok("Вера записалась снова", _act(_vera, Fair.Act.JOIN))

	_lead(_anya, _vera)
	flags = _flags(_anya)
	Game.fair.disconnect_hero(_anya)
	Game.players.erase(_anya)
	_anya.told.clear()
	var book: Dictionary = Game.fair._yards[a]
	ok("Ани нет в сети, Вера сдалась — флажок у Ани сразу, отметка в книге двора, клиенту не идёт",
			_act(_vera, Fair.Act.PEACE, a) and _anya.told.is_empty() and book.get("peace_news") == "Вера"
			and book.get("peace_won") == true and int(book["flags"]) == flags + 1
			and not Game.fair.view(_anya).has("peace_won") and _result(_anya) == Fair.Result.WON)
	Game.players.append(_anya)
	Game.fair.reconnect(_anya)
	Game.fair.reconnect(_anya)
	ok("Аня вернулась — строка о победе один раз", _heard(_anya, GAVE_UP_WON, "Вера") == 1 and _anya.told.size() == 1
			and not Game.fair._yards[a].has("peace_won") and not Game.fair._yards[a].has("peace_news"), _all(_anya))


## Ани нет в сети, а смены на сервере идут: раунды и конец вражды — без неё. Вернулась — строка один раз.
func _check_ended_without() -> void:
	var a: int = _id(_anya)
	_feud()
	_gone()
	_shift_of(_vera)
	_back_twice()
	ok("раунд сыгран без Ани — вернулась, и ей счёт, один раз", _phase(_anya) == Fair.Phase.PLAY and _anya.told.size() == 1
			and Tr.shown(String(_anya.told[0])) == Tr.s(ROUNDS) % [0, 1], _all(_anya))
	_gone()
	_back_twice()
	ok("вышла и вернулась в ту же смену — рассказывать нечего", _anya.told.is_empty(), _all(_anya))

	_gone()
	_shift_of(_vera)
	var book: Dictionary = Game.fair._yards[a]
	ok("вторую победу Вера взяла без Ани — вражда кончилась, Ане пока ничего, отметка в книге двора, клиенту она не идёт",
			_phase(_anya) == Fair.Phase.FREE and _result(_anya) == Fair.Result.LOST and _anya.told.is_empty() and book.has("over")
			and book.get("over_by") == "Вера" and not Game.fair.view(_anya).has("over") and not Game.fair.view(_anya).has("over_by"),
			str(book.get("over")))
	var game: Dictionary = Save.decode(Save.encode({"game": {"network_fair": Game.fair.save_state()}}))["game"]
	Game.fair.restore(game["network_fair"])
	_back_twice()
	ok("мир записали и подняли, Аня вернулась — «вражда проиграна · Вера · победы 0–2», один раз", _anya.told.size() == 1
			and _told_over(OVER_LOST, "Вера", "победы 0–2") and not Game.fair._yards[a].has("over"), _all(_anya))

	# Игру закрыли при Ане: она не уходила, а назавтра без неё сыграли смену.
	_feud()
	var evening: Dictionary = Game.fair.save_state().duplicate(true)
	Game.players.erase(_anya)
	_anya.told.clear()
	Game.fair.restore(evening)
	_shift_of(_vera)
	_back_twice()
	ok("игру закрыли при ней, назавтра смену сыграли без неё — вернулась, и ей счёт", _anya.told.size() == 1
			and Tr.shown(String(_anya.told[0])) == Tr.s(ROUNDS) % [0, 1], _all(_anya))
	_act(_vera, Fair.Act.PEACE, a)

	_feud()
	_gone()
	var flags: int = _flags(_anya)
	_shift_of(_anya)
	_shift_of(_anya)
	_back_twice()
	ok("двор Ани выиграл без неё — флажок её, и она о нём узнала", _flags(_anya) == flags + 1 and _anya.told.size() == 1
			and _told_over(OVER_WON, "Вера", "победы 2–0"), _all(_anya))

	_feud()
	_gone()
	_shift_of(_anya, 6)
	_shift_of(_vera)
	_dawn()
	_back_twice()
	ok("побед поровну — в строке и сумма очков, которая решила", _result(_anya) == Fair.Result.WON and _anya.told.size() == 1
			and _told_over(OVER_WON, "Вера", "победы 1–1, по сумме очков 21–15"), _all(_anya))

	_feud()
	_gone()
	for i in 3:
		_dawn()
	_back_twice()
	ok("три пустых раунда — ничья, и о ней сказано", _result(_anya) == Fair.Result.DRAW and _anya.told.size() == 1
			and _told_over(OVER_DRAW, "Вера", "победы 0–0"), _all(_anya))

	_fresh_shift()
	_act(_anya, Fair.Act.INVITE, Fair.ANGLER)
	_act(_anya, Fair.Act.ACCEPT, Fair.ANGLER)
	_dawn()
	var drill: bool = Game.fair._yards[a].get("drill", false)
	_gone()
	for i in 2:
		Game.fair.record(Fair.Sites.FISHER_UID, "fish", 5)
		Game.fair.record(Fair.Sites.FISHER_UID, "pay", 1)
		_dawn()
	_back_twice()
	ok("вражда со Снежком кончилась без неё — соседа тоже зовут по имени", not drill and _anya.told.size() == 1
			and _told_over(OVER_LOST, "Снежок", "победы 0–2"), _all(_anya))


func _gone() -> void:
	Game.fair.disconnect_hero(_anya)
	Game.players.erase(_anya)
	_anya.told.clear()


func _back_twice() -> void:
	Game.players.append(_anya)
	Game.fair.reconnect(_anya)
	Game.fair.reconnect(_anya)


## Смена, которую взяла who: рыбок fish и одна зарплата.
func _shift_of(who: Guest, fish: int = 4) -> void:
	Game.fair.record(who.net_uid, "fish", fish)
	Game.fair.record(who.net_uid, "pay", 1)
	_dawn()


func _told_over(line: String, who: String, score: String) -> bool:
	return Tr.shown(String(_anya.told[-1])) == Tr.f(line, {"who": who, "score": score})


## Сдача соседу: герой позади Снежка — журнал говорит об этом до нажатия, флажок достаётся Снежку.
func _check_forfeit_to_bot() -> void:
	var snow: Dictionary = Game.fair._yards[Fair.ANGLER]
	var snow_flags: int = snow["flags"]
	_fresh_shift()
	ok("герой вызвал Снежка, вражда началась", _act(player, Fair.Act.INVITE, Fair.ANGLER)
			and _act(player, Fair.Act.ACCEPT, Fair.ANGLER))
	_dawn()
	ok("до первого раунда — «Помириться», предупреждения нет", _phase(player) == Fair.Phase.PLAY
			and _action_name(Fair.Act.PEACE, Fair.ANGLER) == "Помириться" and not _board_has(BEHIND_BOARD)
			and not Fair.forfeits(Game.fair.view(player)), _action_name(Fair.Act.PEACE, Fair.ANGLER))
	Game.fair.record(Fair.Sites.FISHER_UID, "fish", 5)
	Game.fair.record(Fair.Sites.FISHER_UID, "pay", 1)
	_dawn()
	ok("Снежок ведёт 1–0 — в журнале «Сдаться» и строка, что это отдаст флажок", int(Game.fair.view(player)["losses"]) == 1
			and _action_name(Fair.Act.PEACE, Fair.ANGLER) == "Сдаться" and _board_has(BEHIND_BOARD),
			_action_name(Fair.Act.PEACE, Fair.ANGLER))
	_phone_fit(BEHIND_BOARD)
	UI.hud.clear_notes()
	ok("герой сдался Снежку — поражение, флажок Снежку, строка в ленте", _act(player, Fair.Act.PEACE, Fair.ANGLER)
			and _result(player) == Fair.Result.LOST and int(Game.fair._yards[Fair.ANGLER]["flags"]) == snow_flags + 1
			and _flags(player) == 0 and note_has(Tr.s(GAVE_UP) % [0, 1]), " | ".join(note_texts()))


## Книга двора из файла: отметка — ник не длиннее 16 знаков и да/нет.
func _check_book() -> void:
	var y: Dictionary = Game.fair._yards[_id(_anya)].duplicate(true)
	var good: Dictionary = y.duplicate(true)
	good["peace_news"] = "Вера"
	good["peace_left"] = true
	var long_nick: Dictionary = y.duplicate(true)
	long_nick["peace_news"] = "В".repeat(17)
	var not_text: Dictionary = y.duplicate(true)
	not_text["peace_news"] = 7
	var not_flag: Dictionary = y.duplicate(true)
	not_flag["peace_left"] = "да"
	var not_won: Dictionary = y.duplicate(true)
	not_won["peace_won"] = 1
	good["peace_won"] = true
	good["over"] = [Fair.Result.WON, 1, 1, 63, 54, 0]
	good["over_by"] = "Вера"
	good["gone_rounds"] = 2
	var crooked: Array = [["over", [1, 2]], ["over", "да"], ["over", [1, 1, 1, -5, 54, 0]], ["over_by", "В".repeat(17)], ["over_by", 3],
			["gone_rounds", 9], ["gone_rounds", "два"]]
	var taken: Array = crooked.filter(func(pair: Array) -> bool:
		var bad: Dictionary = y.duplicate(true)
		bad[pair[0]] = pair[1]
		return Fair._valid(bad))
	ok("кривую отметку об итоге вражды из файла не берём", taken.is_empty(), str(taken))
	ok("кривую отметку из файла не берём, верную и её отсутствие — берём", Fair._valid(y) and Fair._valid(good)
			and not Fair._valid(long_nick) and not Fair._valid(not_text) and not Fair._valid(not_flag)
			and not Fair._valid(not_won))


func _check_feed() -> void:
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var lines: Array = [Tr.shown(Tr.pack(GAVE_UP, [0, 1]))]
		for line in [DECLINED, CANCELLED, UNANSWERED, MADE_PEACE, GONE, GAVE_UP_WON, GONE_WON]:
			lines.append(Tr.shown(Tr.pack(line, ["W".repeat(16)])))
		for line in [OVER_WON, OVER_LOST, OVER_DRAW]:
			lines.append(Tr.shown(Tr.pack(line, {"who": "W".repeat(16),
					"score": Tr.pack("победы %d–%d, по сумме очков %d–%d", [1, 1, 63, 54])})))
		for shown in lines:
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строки с ником в 16 знаков влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))


## Аня вызывает, Вера принимает, рассвет начинает вражду.
func _feud() -> void:
	_fresh_shift()
	_act(_anya, Fair.Act.INVITE, _id(_vera))
	_act(_vera, Fair.Act.ACCEPT, _id(_anya))
	_dawn()


## Вражда leader и other, и первый раунд за leader: 15 очков против нуля — счёт 1–0.
func _lead(leader: Guest, other: Guest) -> void:
	_feud_of(leader, other)
	Game.fair.record(leader.net_uid, "fish", 4)
	Game.fair.record(leader.net_uid, "pay", 1)
	_dawn()


func _feud_of(caller: Guest, asked: Guest) -> void:
	_fresh_shift()
	_act(caller, Fair.Act.INVITE, _id(asked))
	_act(asked, Fair.Act.ACCEPT, _id(caller))
	_dawn()


func _flags(hero: Node2D) -> int:
	return int(Game.fair.view(hero).get("flags", 0))


## Подпись кнопки доски с действием act и целью target; "" — кнопки нет.
func _action_name(act: int, target: int) -> String:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			var action: Dictionary = row.get("action", {})
			if int(action.get("act", -1)) == act and int(action.get("target", -1)) == target:
				return String(row.get("name", ""))
	return ""


func _board_has(phrase: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).contains(phrase):
				return true
	return false


## Строка журнала целиком видна на телефоне при 150 %: шесть языков, лёжа и стоя.
func _phone_fit(template: String) -> void:
	var journal: JournalPanel = UI.journal
	var previous_language: String = Tr.language()
	var previous_touch: bool = UI.touch_on
	var previous_canvas: Vector2 = UI.force_canvas
	var previous_scale: float = UI.ui_scale
	var missing: PackedStringArray = []
	UI.touch_on = true
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for screen in [Vector2(1600, 720), Vector2(720, 1600)]:
		UI.force_canvas = screen
		UI.ui_scale = 1.5
		for language in Tr.languages():
			Tr.set_language(language, false)
			journal.refresh_board()
			if not _hint_fits(journal, Tr.s(template)):
				missing.append("%s, %s" % [str(screen), language])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.close()
	ok("предупреждение «Ты позади…» целиком видно в журнале телефона при 150 % на шести языках", missing.is_empty(),
			", ".join(missing))


func _hint_fits(journal: JournalPanel, phrase: String) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] == "hint" and String(line["row"]["text"]).contains(phrase):
				return journal._block("rows").grow(0.5).encloses(placed["rect"])
	return false


## Новая смена: вызывать можно раз за смену.
func _fresh_shift() -> void:
	_dawn()


## Рассвет. Соседи здесь сами не зовут (Fair._bot_calls): у каждого двора передышка — иначе при
## равном нулевом счёте их вызов менял бы состояние дворов посреди проверки.
func _dawn() -> void:
	for id in Game.fair._members.values():
		Game.fair._yards[id]["calm"] = Game.day_number + 1
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _leave(hero: Node2D) -> bool:
	Game.fair.depart(hero)
	return Game.fair.view(hero).is_empty()


func _act(hero: Node2D, act: int, target: int = 0) -> bool:
	return Game.fair.command(hero, act, target)["ok"]


func _id(hero: Node2D) -> int:
	return int(Game.fair.view(hero).get("id", 0))


func _phase(hero: Node2D) -> int:
	return int(Game.fair.view(hero)["phase"])


func _result(hero: Node2D) -> int:
	return int(Game.fair.view(hero)["result"])


## Сколько раз гостю сказана ровно эта строка про этого игрока.
func _heard(guest: Guest, template: String, nick: String) -> int:
	var n: int = 0
	for message in guest.told:
		if Tr.shown(String(message)) == Tr.s(template) % nick:
			n += 1
	return n


func _heard_part(guest: Guest, part: String) -> int:
	var n: int = 0
	for message in guest.told:
		if Tr.shown(String(message)).contains(part):
			n += 1
	return n


func _all(guest: Guest) -> String:
	var out: PackedStringArray = []
	for message in guest.told:
		out.append(Tr.shown(String(message)))
	return " | ".join(out)
