extends ScenarioBase
## Рекорд двора, строка лидеру и начало вражды (#1516, ADR-034 «Рекорд двора»). Зонд вражды в
## одиночной игре: лидеру журнал ничего не говорил, своего рекорда у двора не было, а о начале
## вражды на рассвете лента молчала.
##  * рекорд — лучший средний счёт за три полные смены: две смены и одна смена-всплеск его не ставят;
##  * первый рекорд ставится молча, побитый — строка в ленте «было N» вместо строки о смене, в раунде
##    вражды — рядом с его итогом; слабая смена его не трогает;
##  * рекорд — в своей строке таблицы журнала и в файле мира; выше потолка смены из файла не берём;
##  * выше никого нет — лидеру строка про рекорд и флажок; кто-то впереди — прежнее «До обгона…»;
##    без счёта, в вызове и после вызова за эту смену строки нет;
##  * рассвет после согласия — «Вражда началась · Снежок…», в раундах строка не повторяется;
##  * «Выйти и сбросить» стирает и рекорд; строки влезают в ленту и журнал телефона на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const RECORD_FEED: String = "Ярмарка · новый рекорд двора: %d очк. в среднем за три смены. Было %d."
const START_FEED: String = "Вражда началась · %s. Первый раунд — сегодняшняя смена: сравним очки на рассвете."
const LEAD_BOARD: String = "Выше тебя никого нет. Рекорд двора — %d очк.: побей его или вызови соседа. За победу во вражде дают флажок."
const LEAD_NEW_BOARD: String = "Выше тебя никого нет. Вызови соседа: за победу во вражде дают флажок."
const RECORD_ROW: String = "%s · рекорд %d"
## Выручка смены по очкам: удочка, прилавок, почта, зарплаты. Очки — как в журнале (Fair.points):
## 15 — четыре рыбки с пруда и зарплата, 30 — шесть с пруда и три с прилавка, 45 — все три дела.
const PAY: Dictionary = {0: [0, 0, 0, 0], 15: [4, 0, 0, 1], 18: [5, 0, 0, 1], 24: [6, 0, 0, 0], 30: [6, 3, 0, 1], 45: [6, 6, 3, 2]}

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
	ok("очки смен в замере: 15, 18, 30 и 45", Fair.points(PAY[15], 0) == 15 and Fair.points(PAY[18], 0) == 18
			and Fair.points(PAY[30], 0) == 30 and Fair.points(PAY[45], 0) == 45)

	_fixture([], [18, 18, 18])
	_shift(15, 18)
	_shift(15, 18)
	ok("две смены — рекорда ещё нет", _best() == 0 and not _own_row().contains("рекорд"), _own_row())
	UI.hud.clear_notes()
	_shift(15, 18)
	ok("три смены по 15 — рекорд двора 15, в своей строке таблицы", _best() == 15
			and _own_row().ends_with(RECORD_ROW % ["последняя 15", 15]), _own_row())
	ok("первый рекорд ставится молча", not note_has("рекорд двора"))
	_shift(18, 18)
	ok("смена на 18 — средний 16: рекорд побит, в ленте «было 15» вместо строки о смене", _best() == 16
			and note_has(RECORD_FEED % [16, 15]) and not note_has("за смену 18 очк."), " | ".join(note_texts()))
	UI.hud.clear_notes()
	_shift(0, 18)
	ok("слабая смена рекорд не трогает: в ленте обычная строка о смене", _best() == 16 and _own_row().contains("рекорд 16")
			and not note_has("рекорд двора") and note_has("0 очк. за смену"), _own_row())
	_fixture([], [18, 18, 18])
	_shift(45, 18)
	ok("одна смена на 45 — ещё не рекорд: нужны три", _best() == 0 and int(Game.fair.view(player)["history"].back()) == 45)

	_fixture([15, 15], [18, 18])
	_shift(15, 18)
	ok("впереди Снежок, одного пруда на обгон мало — строка об этом, строки лидера нет",
			_board_has("Своими делами за одну смену не обогнать") and not _board_has("Выше тебя никого нет"))
	Game.fair.record(_uid, "stall", 1)
	ok("рыбки есть и с прилавка — «До обгона…», строки лидера нет", _board_has("До обгона") and not _board_has("Выше тебя никого нет"))
	_fixture([30, 30], [18, 18])
	_shift(30, 18)
	ok("выше никого нет — лидеру строка: рекорд и флажок", _board_has(LEAD_BOARD % 30) and not _board_has("До обгона"))
	_phone_fit(LEAD_BOARD, 30)
	_fixture([18, 18], [18, 18])
	_shift(18, 18)
	ok("общее первое место — выше тоже никого", _board_has(LEAD_BOARD % 18))
	_fixture([30], [18])
	_shift(30, 18)
	ok("окно не полное — лидеру строка без рекорда", _best() == 0 and _board_has(LEAD_NEW_BOARD))
	_fixture([0, 0], [0, 0])
	_shift(0, 0)
	ok("без очков строки лидера нет", not _board_has("Выше тебя никого нет"))

	# Снежок с 24 очками — соперник двору с 30: с лучшей сменой меньше трёх четвертей счёта героя
	# вражда была бы тренировкой без флажка (NeighborFair.drill_with, сценарий fair_drill).
	_fixture([30, 30], [24, 24])
	_shift(30, 24)
	ok("вызвал Снежка — строки лидера нет", Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)["ok"]
			and not _board_has("Выше тебя никого нет"))
	ok("отменил — вызвать сегодня больше нельзя, строки нет", Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)["ok"]
			and not _board_has("Выше тебя никого нет"))
	_shift(30, 24)
	ok("на рассвете строка лидера вернулась", _board_has(LEAD_BOARD % 30))

	ok("вызвал и подтвердил: вражда с рассвета", Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)["ok"]
			and Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)["ok"] and _phase() == Fair.Phase.READY)
	UI.hud.clear_notes()
	_shift(30, 24)
	ok("рассвет после согласия — «Вражда началась · Снежок…»", _phase() == Fair.Phase.PLAY
			and note_has(START_FEED % "Снежок"), " | ".join(note_texts()))
	UI.hud.clear_notes()
	_shift(30, 24)
	ok("в раунде строка не повторяется", not note_has("Вражда началась") and note_has("Вражда · очки 30–24"),
			" | ".join(note_texts()))
	UI.hud.clear_notes()
	_shift(45, 24)
	ok("вражда выиграна; рекорд побит в раунде — строка о нём рядом с итогом вражды", int(Game.fair.view(player)["flags"]) == 1
			and _best() == 35 and note_has(RECORD_FEED % [35, 30]) and note_has("Вражда выиграна!"), " | ".join(note_texts()))

	var world: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("рекорд — в файле мира: после загрузки тот же", Save.apply(world) and _best() == 35 and _own_row().contains("рекорд 35"),
			_own_row())
	var broken: Dictionary = Game.fair.save_state()
	for yard in broken["yards"]:
		if int(yard["id"]) == _own:
			yard["best"] = Fair.MAX_POINTS + 1
	Game.fair.restore(broken)
	ok("рекорд выше потолка смены из файла не берём", _best() == 35, str(_best()))

	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var lines: Array = [Tr.pack(RECORD_FEED, [Fair.MAX_POINTS, Fair.MAX_POINTS - 1]), Tr.pack(START_FEED, ["WWWWWWWWWWWWWWWW"])]
		for bot in ["Снежок", "Ириска"]:
			lines.append(Tr.pack(START_FEED, [Tr.word(bot)]))
		for line in lines:
			var shown: String = Tr.shown(line)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
		for board_line in [Tr.s(LEAD_BOARD) % 30, Tr.s(LEAD_NEW_BOARD), Tr.s(RECORD_ROW) % ["", 30]]:
			if lang != "ru" and has_cyrillic(board_line):
				wide.append("%s: %s" % [lang, board_line])
	Tr.set_language(language, false)
	ok("строки рекорда и начала вражды влезают в ленту и переведены на шести языках", wide.is_empty(), " | ".join(wide))

	Game.fair.command(player, Fair.Act.LEAVE)
	ok("«Выйти и сбросить» стирает и рекорд", Game.fair.command(player, Fair.Act.JOIN)["ok"] and _best() == 0)
	Game.fair.command(player, Fair.Act.LEAVE)
	player.invuln = 0.0
	finish()


## Ярмарка из записи при входе: у героя и Снежка — эти смены, Ириска без очков; все свободны, рекорда
## нет, выручка смены пуста. Соседи в этом сценарии сами не зовут: у героя передышка (calm).
func _fixture(mine: Array, snow: Array) -> void:
	var fixture: Dictionary = _saved.duplicate(true)
	fixture["invited"] = []
	fixture["day"] = Game.day_number
	for yard in fixture["yards"]:
		var id: int = yard["id"]
		yard["history"] = (snow if id == Fair.ANGLER else [] if id == Fair.MERCHANT else mine).duplicate()
		yard["cash"] = [0, 0, 0, 0]
		yard["ready"] = true
		yard["phase"] = Fair.Phase.FREE
		yard["target"] = 0
		yard["rounds"] = 0
		yard["wins"] = 0
		yard["losses"] = 0
		yard["result"] = Fair.Result.NONE
		yard["flags"] = 0
		yard.erase("best")
		yard.erase("called")
		yard.erase("beat")
		yard["calm"] = Game.day_number + 1000
	Game.fair.restore(fixture)


## Смена с выручкой на mine и snow очков (PAY) — и рассвет. Ириска без выручки.
func _shift(mine: int, snow: int) -> void:
	for row in [[_uid, mine], [Fair.Sites.FISHER_UID, snow]]:
		var cash: Array = PAY[row[1]]
		for lane in 4:
			if int(cash[lane]) > 0:
				Game.fair.record(row[0], Fair.LANES[lane], int(cash[lane]))
	# Передышка героя держится и после вражды (NeighborFair._finish ставит её заново).
	Game.fair._yards[_own]["calm"] = Game.day_number + 1000
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _best() -> int:
	return int(Game.fair.view(player).get("best", 0))


func _phase() -> int:
	return int(Game.fair.view(player)["phase"])


## Своя строка таблицы журнала: «Ты · Место 1 · …».
func _own_row() -> String:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).begins_with(Tr.s("Ты") + " · "):
				return String(row["text"])
	return ""


func _board_has(phrase: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).contains(phrase):
				return true
	return false


## Строка лидера целиком видна в журнале на телефоне при 150 %: шесть языков, лёжа и стоя.
func _phone_fit(template: String, best: int) -> void:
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
			if not _hint_fits(journal, Tr.s(template) % best):
				missing.append("%s, %s" % [str(screen), language])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.close()
	ok("строка лидера видна в журнале телефона при 150 % на шести языках", missing.is_empty(), ", ".join(missing))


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
