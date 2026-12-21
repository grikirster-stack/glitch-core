extends ScenarioBase
## Сосед вызывает сам (#1516, ADR-034 «Вражда и мир»): раньше вражда начиналась только кнопкой
## игрока, и в одиночной игре её могло не случиться вовсе — боты ждали, пока их вызовут.
##  * пока у героя нет трёх закрытых смен, бот не зовёт, даже вровень;
##  * три смены вровень со Снежком — на рассвете Снежок зовёт: строка в ленте, в журнале
##    «Снежок вызывает тебя на вражду.», «Принять» и «Отклонить»; вызов ничего не запирает;
##  * отказ: вражды и флажков нет; две смены передышки, на третьей зовёт снова;
##  * далеко впереди — не зовёт; ушедшему из сети — не приходит;
##  * зовёт тот, чей счёт ближе, при равной разнице — сильнейший;
##  * свой вызов заменяет вызов соседа; принятый вызов — обычная вражда;
##  * выиграл вражду у Снежка — после передышки он зовёт на реванш;
##  * открытый вызов — в файле мира; строки влезают в ленту и в журнал телефона на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const CALL_FEED: String = "%s вызывает тебя на вражду! Ответь в журнале хозяйства до рассвета."
const REVENGE_FEED: String = "Реванш! %s снова вызывает тебя на вражду. Ответь в журнале хозяйства до рассвета."
const CALL_BOARD: String = "%s вызывает тебя на вражду."
const REVENGE_BOARD: String = "Реванш! %s снова вызывает тебя на вражду."
## Выручка смены по очкам: удочка, прилавок, почта, зарплаты. Очки — как в журнале (Fair.points):
## 18 — пять рыбок с пруда и зарплата, 30 — ещё три с прилавка; у Ириски 9 и 12 — прилавок.
const PAY: Dictionary = {0: [0, 0, 0, 0], 12: [3, 0, 0, 1], 15: [4, 0, 0, 1], 18: [5, 0, 0, 1],
		30: [6, 3, 0, 1], 9: [0, 3, 0, 2], 99: [0, 4, 0, 2]}

var _uid: int = 0
var _own: int = 0
var _saved: Dictionary = {}


func run() -> void:
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	if Game.fair.view(player).is_empty():
		finish()
		return
	_own = Game.fair.view(player)["id"]
	_saved = Game.fair.save_state()
	ok("очки смен в замере: 18 и 30 у героя, 9 и 12 у Ириски", Fair.points(PAY[9], 1) == 9 and Fair.points(PAY[99], 1) == 12
			and Fair.points(PAY[18], 0) == 18 and Fair.points(PAY[30], 0) == 30 and Fair.points(PAY[12], 0) == 12)

	_fixture([18], [18, 18], [0, 0])
	_shift(18, 18, 0)
	ok("две смены у героя — бот не зовёт, даже вровень", _phase() == Fair.Phase.FREE and not note_has("вызывает тебя"))

	UI.hud.clear_notes()
	_shift(18, 18, 0)
	var me: Dictionary = Game.fair.view(player)
	ok("три смены вровень — Снежок зовёт на вражду", me["phase"] == Fair.Phase.OFFER and me["target"] == Fair.ANGLER
			and me.get("called", false), str([me["phase"], me["target"], me.get("called")]))
	ok("строка вызова в ленте", note_has("Снежок вызывает тебя на вражду!"))
	ok("в журнале — кто зовёт, «Принять» и «Отклонить»", _board_has(CALL_BOARD % "Снежок")
			and _action_text(Fair.Act.ACCEPT, Fair.ANGLER) != "" and _action_name(Fair.Act.PEACE, Fair.ANGLER) == "Отклонить",
			_action_name(Fair.Act.PEACE, Fair.ANGLER))
	ok("вызов соседа ничего не запирает: двор свободен для вызова и налёта", Fair._free(me)
			and Game.fair.view(player)["rows"].all(func(row: Dictionary) -> bool: return not row["busy"]))
	_phone_fit()

	ok("отказ: вражды нет, флажков нет", Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)["ok"]
			and _phase() == Fair.Phase.FREE and int(Game.fair.view(player)["flags"]) == 0
			and int(Game.fair.view(player)["result"]) == Fair.Result.NONE and not _board_has(CALL_BOARD % "Снежок"))
	UI.hud.clear_notes()
	_shift(18, 18, 0)
	_shift(18, 18, 0)
	ok("после отказа две смены передышки — не зовёт", _phase() == Fair.Phase.FREE and not note_has("вызывает тебя"))
	_shift(18, 18, 0)
	ok("на третьей — зовёт снова", _phase() == Fair.Phase.OFFER and note_has("Снежок вызывает тебя на вражду!"))

	UI.hud.clear_notes()
	_fixture([30, 30], [18, 18], [0, 0])
	_shift(30, 18, 0)
	ok("далеко впереди (30 против 18) — не зовёт", _phase() == Fair.Phase.FREE and not note_has("вызывает тебя"))

	_fixture([18, 18], [18, 18], [0, 0])
	Game.fair._absent[_own] = true
	_shift(18, 18, 0)
	Game.fair._absent.erase(_own)
	ok("ушедшему из сети вызов не приходит", _phase() == Fair.Phase.FREE)

	_fixture([12, 12], [18, 18], [9, 9])
	_shift(12, 18, 9)
	ok("зовёт тот, чей счёт ближе: Ириска (9) у героя с 12, Снежок с 18 дальше", _target() == Fair.MERCHANT
			and note_has("Ириска вызывает тебя на вражду!"), str(_target()))
	_fixture([15, 15], [18, 18], [12, 12])
	_shift(15, 18, 99)
	ok("разница равная (18 и 12 у героя с 15) — зовёт сильнейший", _target() == Fair.ANGLER, str(_target()))
	ok("свой вызов заменяет вызов соседа", Game.fair.command(player, Fair.Act.INVITE, Fair.MERCHANT)["ok"]
			and _target() == Fair.MERCHANT and not Game.fair.view(player).get("called", true)
			and _action_name(Fair.Act.PEACE, Fair.MERCHANT) == "Отменить")
	Game.fair.command(player, Fair.Act.PEACE, Fair.MERCHANT)

	_fixture([18, 18], [18, 18], [0, 0])
	_shift(18, 18, 0)
	ok("принял вызов — вражда начнётся на рассвете", Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)["ok"]
			and _phase() == Fair.Phase.READY and not Game.fair.view(player).get("called", true))
	_shift(18, 18, 0)
	ok("на рассвете — обычная вражда", _phase() == Fair.Phase.PLAY)
	_shift(30, 18, 0)
	_shift(30, 18, 0)
	ok("выиграл вражду у Снежка — флажок герою", _phase() == Fair.Phase.FREE and int(Game.fair.view(player)["flags"]) == 1)
	UI.hud.clear_notes()
	_shift(18, 18, 0)
	_shift(18, 18, 0)
	ok("сразу после вражды не зовёт", _phase() == Fair.Phase.FREE and not note_has("вызывает тебя"))
	_shift(18, 18, 0)
	ok("после передышки Снежок зовёт на реванш", _target() == Fair.ANGLER and note_has("Реванш! Снежок снова вызывает")
			and _board_has(REVENGE_BOARD % "Снежок"))

	var world: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("открытый вызов — в файле мира: после загрузки тот же, в журнале «Отклонить»", Save.apply(world)
			and _target() == Fair.ANGLER and Game.fair.view(player).get("called", false)
			and _action_name(Fair.Act.PEACE, Fair.ANGLER) == "Отклонить" and _board_has(REVENGE_BOARD % "Снежок"))

	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [CALL_FEED, REVENGE_FEED]:
			for bot in ["Снежок", "Ириска"]:
				var shown: String = Tr.shown(Tr.pack(line, [Tr.word(bot)]))
				if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
					wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строки вызова влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))
	Game.fair.command(player, Fair.Act.LEAVE)
	player.invuln = 0.0
	finish()


## Ярмарка из записи при входе: у героя, Снежка и Ириски — эти смены, все свободны, вызовов не было,
## передышки нет. Выручка смены пуста, все готовы закрыть смену на рассвете.
func _fixture(mine: Array, snow: Array, toffee: Array) -> void:
	var fixture: Dictionary = _saved.duplicate(true)
	fixture["invited"] = []
	fixture["day"] = Game.day_number
	for yard in fixture["yards"]:
		var id: int = yard["id"]
		yard["history"] = (snow if id == Fair.ANGLER else toffee if id == Fair.MERCHANT else mine).duplicate()
		yard["cash"] = [0, 0, 0, 0]
		yard["ready"] = true
		yard["phase"] = Fair.Phase.FREE
		yard["target"] = 0
		yard["rounds"] = 0
		yard["wins"] = 0
		yard["losses"] = 0
		yard["result"] = Fair.Result.NONE
		yard.erase("calm")
		yard.erase("called")
		yard.erase("beat")
	Game.fair.restore(fixture)


## Смена с выручкой на mine, snow и toffee очков (PAY) — и рассвет.
func _shift(mine: int, snow: int, toffee: int) -> void:
	for row in [[_uid, mine], [Fair.Sites.FISHER_UID, snow], [Fair.Sites.TRADER_UID, toffee]]:
		var cash: Array = PAY[row[1]]
		for lane in 4:
			if int(cash[lane]) > 0:
				Game.fair.record(row[0], Fair.LANES[lane], int(cash[lane]))
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _phase() -> int:
	return int(Game.fair.view(player)["phase"])


func _target() -> int:
	return int(Game.fair.view(player)["target"])


func _board_has(phrase: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).contains(phrase):
				return true
	return false


## Подпись (name) и текст строки-кнопки доски с действием act и целью target; "" — кнопки нет.
func _action_name(act: int, target: int) -> String:
	var row: Dictionary = _action_row(act, target)
	return String(row.get("name", ""))


func _action_text(act: int, target: int) -> String:
	var row: Dictionary = _action_row(act, target)
	return String(row.get("text", ""))


func _action_row(act: int, target: int) -> Dictionary:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			var action: Dictionary = row.get("action", {})
			if int(action.get("act", -1)) == act and int(action.get("target", -1)) == target:
				return row
	return {}


## Строка «… вызывает тебя на вражду.» и кнопки «Принять» и «Отклонить» целиком видны в журнале на
## телефоне при 150 %: шесть языков, лёжа и стоя.
func _phone_fit() -> void:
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
			if not _hint_fits(journal, Tr.s(CALL_BOARD) % Tr.s("Снежок")):
				missing.append("%s, %s: вызов" % [str(screen), language])
			for act in [Fair.Act.ACCEPT, Fair.Act.PEACE]:
				if not _action_fits(journal, act, Fair.ANGLER):
					missing.append("%s, %s: кнопка %d" % [str(screen), language, act])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.close()
	ok("вызов и кнопки «Принять», «Отклонить» видны в журнале телефона при 150 % на шести языках",
			missing.is_empty(), ", ".join(missing))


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


## Под подписью кнопки не больше трёх строк текста (JournalPanel._layout) — длиннее не поместится.
func _action_fits(journal: JournalPanel, act: int, target: int) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] != "row":
				continue
			var action: Dictionary = line["row"].get("action", {})
			if int(action.get("act", -1)) != act or int(action.get("target", -1)) != target:
				continue
			var rect: Rect2 = placed["rect"]
			var need: int = 0 if int(line["lines"]) <= 0 else journal._wrap_lines(FarmBoard.row_text(line["row"]),
					rect.size.x - JournalPanel.FARM_TEXT_X - 4.0)
			return need <= 3 and journal._block("rows").grow(0.5).encloses(rect)
	return false
