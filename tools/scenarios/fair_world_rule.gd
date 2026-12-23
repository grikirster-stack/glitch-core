extends ScenarioBase
## Ярмарка — правило мира (ADR-034, «Ярмарка — правило мира»; просьба хозяина 23.12.2026: решать на старте,
## а не посреди игры — иначе готовятся без счёта, а проигрывая, выключают).
##  * правило берут из меню или из флагов сервера; у загрузки и старых файлов его нет — «каждый сам»;
##  * мир с ярмаркой: двор входит сам на рассвете после трёх рыбок, и эта смена уже полная;
##  * участнику выйти нельзя: команда отклонена, кнопки в журнале нет, счёт цел; полный выход — не лазейка;
##  * мир без ярмарки: ни записи, ни строки, ни кнопки в журнале, ни таблицы;
##  * гибель ночью смену не отменяет, а пустой сервер её не закрывает;
##  * мир при 1–1 — сдача с флажком сопернику; до первого раунда и впереди — мир;
##  * сходил в налёт — запретить налёты можно только через рассвет;
##  * мест нет — место уступает двор, хозяина которого нет дольше всех; вражда и игроки в сети остаются;
##  * правило переживает сохранение и перелёт в другой край; кривое значение из файла — «каждый сам».

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const JOINED: String = "Твой двор зарабатывает сам и вошёл в ярмарку! Соседи и очки — в журнале (J → «Хозяйство»)."
const DENIED: String = "Ярмарка — насовсем: выйти и начать счёт заново нельзя."
const BOUND: String = "Был налёт — теперь очередь соседа. Запретить налёты можно через рассвет."

var _uid: int = 0


func run() -> void:
	Game.rivalry_pilot = false
	Game.shift_in_scenario = true
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	_rules()
	_no_fair()
	_auto_join()
	_no_exit()
	_death_counts()
	_peace_is_surrender()
	_raid_bound()
	_rooms()
	_keeps()
	_fits()
	_clear()
	Game.fair_rule = Fair.Rule.OPEN
	Game.shift_in_scenario = false
	player.invuln = 0.0
	finish()


func _rules() -> void:
	var none: PackedStringArray = []
	ok("меню: «да» — мир с ярмаркой, «нет» — без неё", Fair.rule_from({"fair": true}, none) == Fair.Rule.FAIR
			and Fair.rule_from({"fair": false}, none) == Fair.Rule.NONE)
	ok("загрузка и сессия без слова о ярмарке — каждый решает сам", Fair.rule_from({}, none) == Fair.Rule.OPEN
			and Fair.rule_from({"load": "мир", "fair": true}, none) == Fair.Rule.OPEN and Fair.rule_from({"fair": 1}, none) == Fair.Rule.OPEN)
	ok("флаги сервера: --fair и --no-fair; оба сразу — без ярмарки", Fair.rule_from({}, ["--fair"]) == Fair.Rule.FAIR
			and Fair.rule_from({}, ["--no-fair"]) == Fair.Rule.NONE and Fair.rule_from({}, ["--fair", "--no-fair"]) == Fair.Rule.NONE)
	ok("из файла — только известные правила", Fair.clean_rule(null) == Fair.Rule.OPEN and Fair.clean_rule(7) == Fair.Rule.OPEN
			and Fair.clean_rule("2") == Fair.Rule.OPEN and Fair.clean_rule(Fair.Rule.NONE) == Fair.Rule.NONE)


## Мир без ярмарки: ни команды, ни строки на рассвете, ни кнопки.
func _no_fair() -> void:
	_clear()
	Game.fair_rule = Fair.Rule.NONE
	ok("мир без ярмарки: записаться нельзя", not Game.fair.command(player, Fair.Act.JOIN)["ok"] and not Game.fair.has_members())
	ok("двор зарабатывает сам — о ярмарке ни слова", _shift([["fish", 5]]) == "" and Game.fair.view(player).is_empty())
	var journal: JournalPanel = _journal()
	ok("в записи прогона о ярмарке ни слова", PlaytestLog.fair_words(player) == "")
	ok("в журнале ни кнопки, ни подписи, ни таблицы", not journal._block("rivalry_toggle").has_area()
			and not journal._block("rivalry_invite").has_area() and not journal.board.has("rivalry_enabled")
			and not journal.board.has("rivalry"))
	journal.close()


## Мир с ярмаркой: три рыбки за смену — двор в таблице, и начатая смена уже в счёт.
func _auto_join() -> void:
	_clear()
	Game.fair_rule = Fair.Rule.FAIR
	var journal: JournalPanel = _journal()
	ok("до трёх рыбок в журнале — «войдёт сам» и «Вступить сейчас»", journal._block("rivalry_toggle").has_area()
			and JournalPanel.fair_invite() == Tr.s(JournalPanel.FAIR_SOON))
	journal.close()
	ok("смена без выручки и с двумя рыбками — в ярмарку не зовёт", _shift([]) == "" and _shift([["fish", 2]]) == ""
			and Game.fair.view(player).is_empty())
	ok("запись прогона: двор ещё не вошёл", PlaytestLog.fair_words(player) == "ярмарка: двор в неё ещё не вошёл")
	ok("двор сам принёс три рыбки — вошёл в ярмарку, строка на рассвете", _shift([["fish", 3], ["pay", 1]]) == JOINED
			and Game.fair.has_members())
	var me: Dictionary = Game.fair.view(player)
	ok("разминки нет: эта же смена полная — и у соседей", me.get("ready") == true and me.get("rows", []).size() == 3
			and Game.fair._yards.values().all(func(y: Dictionary) -> bool: return y["ready"]), str(me.get("ready")))
	Game.fair.record(_uid, "fish", 3)
	_dawn()
	ok("первая же смена в счёте", (Game.fair.view(player)["history"] as Array).size() == 1
			and int(Game.fair.view(player)["history"][0]) > 0, str(Game.fair.view(player).get("history")))
	ok("запись прогона: очки, место и флажки", PlaytestLog.fair_words(player).begins_with(
			"ярмарка: очков за последнюю смену %d, место " % int(Game.fair.view(player)["history"].back())),
			PlaytestLog.fair_words(player))
	ok("второй раз строки о входе нет", _shift([["fish", 4]]) == "")


## Участник не выходит: счёт, рекорд и вражда остаются.
func _no_exit() -> void:
	var before: Array = (Game.fair.view(player)["history"] as Array).duplicate()
	var answer: Dictionary = Game.fair.command(player, Fair.Act.LEAVE)
	ok("выйти и начать заново нельзя — и сказано почему", not answer["ok"] and Tr.shown(answer["text"]) == DENIED
			and Game.fair.view(player).get("history") == before, Tr.shown(answer["text"]))
	var journal: JournalPanel = _journal()
	ok("у участника кнопки ярмарки в журнале нет", journal.board["rivalry_enabled"] and not journal._block("rivalry_toggle").has_area()
			and not journal._block("rivalry_invite").has_area())
	journal.close()


## Погиб ночью — рассвет приходит сразу, но смена сыграна. Сервер без игроков смену не закрывает.
func _death_counts() -> void:
	var n: int = Game.fair._yards[_own_id()]["history"].size()
	_dawn(true, true)
	ok("гибель ночью смену не отменяет", Game.fair._yards[_own_id()]["history"].size() == mini(Fair.WINDOW, n + 1),
			"%d → %d" % [n, Game.fair._yards[_own_id()]["history"].size()])
	n = Game.fair._yards[_own_id()]["history"].size()
	_dawn(true, false)
	ok("игроков не было — смена не в счёт", Game.fair._yards[_own_id()]["history"].size() == n)


func _peace_is_surrender() -> void:
	var y: Dictionary = {"phase": Fair.Phase.PLAY, "rounds": 2, "wins": 1, "losses": 1}
	ok("при 1–1 «мир» — сдача", Fair.forfeits(y))
	y["rounds"] = 0
	y["wins"] = 0
	y["losses"] = 0
	ok("до первого раунда — мир без флажка", not Fair.forfeits(y))
	y["rounds"] = 1
	ok("раунд вничью сыгран — уже сдача", Fair.forfeits(y))
	y["wins"] = 1
	ok("впереди — мир без флажка", not Fair.forfeits(y))
	y["wins"] = 0
	y["drill"] = true
	ok("в тренировке сдавать нечего", not Fair.forfeits(y))


## Унёс рыбок и сразу запретил налёты — двор был недосягаем. Теперь — через рассвет. Саму команду
## (она только у сервера) проверяет сетевой сценарий mp_neighbor_fair.
func _raid_bound() -> void:
	var y: Dictionary = Game.fair._yards[_own_id()]
	var on: int = Fair.RaidMode.ON
	ok("в налёт не ходил — запретить их можно", not Fair.raid_bound(y) and _has_action(y, on))
	y["raid_own"] = Game.day_number
	ok("после своего налёта — нельзя, журнал говорит это вместо кнопки", Fair.raid_bound(y) and not _has_action(y, on))
	_dawn()
	ok("в следующую смену — ещё нет: у соседа есть ночь на ответ", Fair.raid_bound(y))
	_dawn()
	ok("через рассвет — можно", not Fair.raid_bound(y) and _has_action(y, on))


func _has_action(y: Dictionary, mode: int) -> bool:
	return not (FarmBoard._fair_raid_option(y, mode).get("action", {}) as Dictionary).is_empty()


## Полная ярмарка: место уступает давно ушедший, а не тот, кто во вражде или в игре.
func _rooms() -> void:
	var fair = Game.fair
	var saved: Dictionary = fair._yards.duplicate(true)
	var members: Dictionary = fair._members.duplicate()
	var absent: Dictionary = fair._absent.duplicate()
	var next: int = fair._next_id
	var busy: int = 0
	var oldest: int = 0
	while fair._yards.size() < Fair.MAX_YARDS:
		var id: int = fair._next_id
		var uid: int = 5000 + id
		fair._next_id += 1
		fair._members[uid] = id
		fair._yards[id] = Fair._yard(id, "Гость")
		fair._absent[id] = true
		fair._yards[id]["gone"] = 5
		if busy == 0:   # ушёл раньше всех, но во вражде
			busy = uid
			fair._yards[id]["gone"] = 1
			fair._yards[id]["phase"] = Fair.Phase.PLAY
			fair._yards[id]["target"] = Fair.ANGLER
		elif oldest == 0:
			oldest = uid
			fair._yards[id]["gone"] = 2
	ok("ярмарка полна — место уступил тот, кого нет дольше всех", fair._make_room() and not fair._members.has(oldest)
			and fair._members.has(busy) and fair._members.has(_uid) and fair._yards.size() == Fair.MAX_YARDS - 1)
	ok("место есть — никого не трогает", fair._make_room() and fair._yards.size() == Fair.MAX_YARDS - 1)
	fair._yards = saved
	fair._members = members
	fair._absent = absent
	fair._next_id = next


## Файл мира и перелёт.
func _keeps() -> void:
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	Game.fair_rule = Fair.Rule.OPEN
	ok("правило — в файле мира", Save.apply(saved) and Game.fair_rule == Fair.Rule.FAIR and Game.fair.has_members())
	var state: Dictionary = Game.save_state()
	state.erase("fair_rule")
	Game.load_state(state)
	ok("старый файл без правила — каждый сам, а кто в ярмарке, тот в ней", Game.fair_rule == Fair.Rule.OPEN and Game.fair.has_members())
	Game.fair_rule = Fair.Rule.NONE
	var keep: Dictionary = Game.voyage._keep_global()
	Game.fair_rule = Fair.Rule.OPEN
	Game.voyage._restore_global(keep)
	ok("в другом краю правило то же", Game.fair_rule == Fair.Rule.NONE)
	Game.fair_rule = Fair.Rule.FAIR


## Строки — на шести языках: ленту и две строки у кнопки не перерастают.
func _fits() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	var touch: bool = UI.touch_on
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [JOINED, DENIED, BOUND]:
			var shown: String = Tr.shown(Tr.word(line))
			UI.touch_on = true
			var phone: String = HUD.device_words(shown)
			UI.touch_on = false
			if not fits_feed(shown) or not fits_feed(phone) or phone.contains("(J → ") or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
	UI.touch_on = touch
	Tr.set_language(language, false)
	ok("строки влезают в ленту на шести языках", bad.is_empty(), " | ".join(bad))


func _own_id() -> int:
	return Game.fair._members[_uid]


## Двор с чистого листа.
func _clear() -> void:
	if Game.fair.has_members():
		Game.fair.depart(player)
	Game.farm[_uid] = Farm.fresh()


func _journal() -> JournalPanel:
	var journal: JournalPanel = UI.journal
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	journal.refresh_board()
	return journal


## Смена с такими записями книги рыбок и рассвет: строка о ярмарке ("" — нет её).
func _shift(notes: Array) -> String:
	for n in notes:
		Farm.note(_uid, String(n[0]), int(n[1]))
	_dawn()
	for said in Game._farm_shifts():
		if said[0] == player and Tr.shown(String(said[1])).contains("ярмарк"):
			return Tr.shown(String(said[1]))
	return ""


func _dawn(skipped: bool = false, played_on: bool = false) -> void:
	Game.day_number += 1
	Game.fair.dawn(Game.day_number, skipped, played_on)
