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


## «Выйти и сбросить»: посреди вражды и с неотвеченным вызовом.
func _check_leave() -> void:
	_feud()
	_anya.told.clear()
	ok("Вера вышла из ярмарки посреди вражды — Ане строка «…Вера больше не на ярмарке. Флажок никому.»",
			_act(_vera, Fair.Act.LEAVE) and _heard(_anya, GONE, "Вера") == 1 and _anya.told.size() == 1
			and _phase(_anya) == Fair.Phase.FREE and _result(_anya) == Fair.Result.PEACE
			and Game.fair.view(_vera).is_empty(), _all(_anya))

	ok("Вера записалась снова", _act(_vera, Fair.Act.JOIN))
	_fresh_shift()
	ok("Аня вызвала Веру", _act(_anya, Fair.Act.INVITE, _id(_vera)) and _result(_anya) == Fair.Result.NONE)
	_anya.told.clear()
	ok("Вера вышла, не ответив, — Ане «Вызов отклонён · Вера.», а не «Мир · победы 0–0»",
			_act(_vera, Fair.Act.LEAVE) and _heard(_anya, DECLINED, "Вера") == 1 and _anya.told.size() == 1
			and _phase(_anya) == Fair.Phase.FREE and _result(_anya) == Fair.Result.NONE, _all(_anya))

	ok("Вера записалась ещё раз", _act(_vera, Fair.Act.JOIN))
	_fresh_shift()
	ok("Вера вызвала Аню", _act(_vera, Fair.Act.INVITE, _id(_anya)))
	_anya.told.clear()
	ok("Вера вышла со своим вызовом — Ане «Вызов отменён · Вера.»", _act(_vera, Fair.Act.LEAVE)
			and _heard(_anya, CANCELLED, "Вера") == 1 and _result(_anya) == Fair.Result.NONE, _all(_anya))
	ok("Вера вернулась на ярмарку", _act(_vera, Fair.Act.JOIN))

	# Вражда с соседом: сказать некому — строк игрокам нет.
	_fresh_shift()
	_anya.told.clear()
	_vera.told.clear()
	ok("мир со Снежком и выход из вражды с ним других игроков не тревожат", _act(_anya, Fair.Act.INVITE, Fair.ANGLER)
			and _act(_anya, Fair.Act.ACCEPT, Fair.ANGLER) and _act(_anya, Fair.Act.PEACE, Fair.ANGLER)
			and _vera.told.is_empty() and _heard_part(_anya, "Вражда окончена") == 0, _all(_vera))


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
	ok("кривую отметку из файла не берём, верную и её отсутствие — берём", Fair._valid(y) and Fair._valid(good)
			and not Fair._valid(long_nick) and not Fair._valid(not_text) and not Fair._valid(not_flag))


func _check_feed() -> void:
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [DECLINED, CANCELLED, UNANSWERED, MADE_PEACE, GONE]:
			var shown: String = Tr.shown(Tr.pack(line, ["W".repeat(16)]))
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("пять строк с ником в 16 знаков влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))


## Аня вызывает, Вера принимает, рассвет начинает вражду.
func _feud() -> void:
	_fresh_shift()
	_act(_anya, Fair.Act.INVITE, _id(_vera))
	_act(_vera, Fair.Act.ACCEPT, _id(_anya))
	_dawn()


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
