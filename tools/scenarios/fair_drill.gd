extends ScenarioBase
## Тренировка (#1516, ADR-034 «Тренировка»): вражда с соседом, который намного слабее, флажка не даёт.
## Потолок двора на ярмарке — 51 очко за смену, выросшие Снежок и Ириска дают 22,5 и 17,5: двор,
## который их перерос, выигрывал каждую вражду, и флажок приходил раз в три смены без борьбы.
##  * двор перерос одно дело (средний счёт больше 24), и даже лучшая из трёх последних смен соседа
##    меньше трёх четвертей этого счёта (NeighborFair.drill_with) — журнал говорит об этом до
##    «Вызвать» и до «Принять», во вражде — «Это тренировка…»;
##  * тренировка идёт как вражда — начало, раунды, итог, — но флажка нет ни герою, ни соседу; в
##    ленте «Тренировка выиграна…» и «Тренировка проиграна…»;
##  * в тренировке, даже позади, кнопка — «Помириться»: сдавать нечего;
##  * сосед слабее, но не настолько, или сильнее — обычная вражда с флажком; неполное окно смен у
##    героя или у соседа и двор с одним делом — тоже; вызов самого соседа — обычная вражда;
##  * отметка — в личной таблице клиента и в файле мира; кривую из файла не берём;
##  * строки влезают в ленту и журнал телефона на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const AHEAD_BOARD: String = "%s намного слабее. Такая вражда — тренировка: флажка за неё нет."
const DRILL_BOARD: String = "Это тренировка: соперник намного слабее, флажка за неё нет."
const WON_FEED: String = "Тренировка выиграна: очки %d–%d, победы %d–%d. Флажка нет: соперник намного слабее."
const LOST_FEED: String = "Тренировка проиграна: очки %d–%d, победы %d–%d. Флажок никому."
const BEHIND_BOARD: String = "Ты позади. Сдаться или выйти из ярмарки"
## Выручка смены по очкам: удочка, прилавок, почта, зарплаты. Очки — как в журнале (Fair.points).
const PAY: Dictionary = {0: [0, 0, 0, 0], 3: [1, 0, 0, 0], 6: [2, 0, 0, 0], 18: [5, 0, 0, 1], 24: [6, 0, 0, 0],
		30: [6, 3, 0, 1], 45: [6, 6, 3, 2]}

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
	ok("очки смен в замере: 3, 6, 18, 24, 30 и 45", Fair.points(PAY[3], 0) == 3 and Fair.points(PAY[6], 0) == 6
			and Fair.points(PAY[18], 0) == 18 and Fair.points(PAY[24], 0) == 24 and Fair.points(PAY[30], 0) == 30
			and Fair.points(PAY[45], 0) == 45)
	ok("порог: лучшая смена соседа меньше трёх четвертей среднего счёта двора, окна смен полные",
			Fair.drill_with([30, 30, 30], 3, 22) and not Fair.drill_with([30, 30, 30], 3, 23)
			and not Fair.drill_with([30, 30], 3, 0) and not Fair.drill_with([30, 30, 30], 2, 0)
			and not Fair.drill_with([18, 18, 18], 3, 18) and Fair.best_shift([9, 21, 15]) == 21 and Fair.best_shift([]) == 0)
	ok("двор с одним делом (до 24 очков) под правило не попадает, даже когда у соседа три слабые смены подряд",
			Fair.DRILL_FROM == 24 and not Fair.drill_with([15, 18, 15], 3, Fair.best_shift([9, 9, 9]))
			and not Fair.drill_with([24, 24, 24], 3, 0) and Fair.drill_with([27, 27, 27], 3, Fair.best_shift([9, 9, 9]))
			and Fair.drill_with([45, 45, 45], 3, Fair.best_shift([21, 33, 21])))

	_check_drill_won()
	_check_drill_lost_and_peace()
	_check_fair_feud()
	_check_short_window()
	_check_bot_call()
	_check_book()
	_check_fit()
	Workers.local_crew = []
	Game.fair.command(player, Fair.Act.LEAVE)
	player.invuln = 0.0
	finish()


## Двор с 30 очками против Снежка с 18: тренировка от вызова до итога.
func _check_drill_won() -> void:
	_fixture([30, 30], [18, 18])
	_shift(30, 18)
	ok("лучшая смена Снежка — 18 против 30 у героя: журнал говорит об этом до «Вызвать»", _board_has(AHEAD_BOARD % "Снежок")
			and _action_name(Fair.Act.INVITE, Fair.ANGLER) == "Вызвать")
	ok("у Ириски без сыгранных смен такой строки нет", not _board_has(AHEAD_BOARD % "Ириска"))
	ok("вызвал — отметка тренировки стоит сразу, журнал повторяет её у «Принять»",
			Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)["ok"] and _drill()
			and _board_has(AHEAD_BOARD % "Снежок") and _action_name(Fair.Act.ACCEPT, Fair.ANGLER) == "Принять")
	ok("подтвердил — в журнале «Это тренировка…»", Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)["ok"]
			and _phase() == Fair.Phase.READY and _drill() and _board_has(DRILL_BOARD))
	UI.hud.clear_notes()
	_shift(30, 18)
	ok("на рассвете она начинается как вражда", _phase() == Fair.Phase.PLAY and note_has("Вражда началась · Снежок")
			and _board_has(DRILL_BOARD))
	_shift(30, 18)
	UI.hud.clear_notes()
	_shift(30, 18)
	ok("две победы — «Тренировка выиграна…», флажка нет ни у героя, ни у Снежка", _flags() == 0 and _snow_flags() == 0
			and int(Game.fair.view(player)["result"]) == Fair.Result.WON and note_has(WON_FEED % [30, 18, 2, 0])
			and not note_has("Флажок — тебе"), " | ".join(note_texts()))
	ok("после итога отметки нет, герой свободен", not _drill() and _phase() == Fair.Phase.FREE and not _board_has(DRILL_BOARD))


## Тренировку можно и проиграть — флажка Снежку за неё тоже нет; позади в тренировке мир остаётся миром.
func _check_drill_lost_and_peace() -> void:
	_fixture([30, 30], [18, 18])
	_shift(30, 18)
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_shift(30, 18)
	_shift(0, 18)
	ok("позади 0–1 в тренировке — кнопка «Помириться», предупреждения о сдаче нет",
			int(Game.fair.view(player)["losses"]) == 1 and _drill() and not Fair.forfeits(Game.fair.view(player))
			and _action_name(Fair.Act.PEACE, Fair.ANGLER) == "Помириться" and not _board_has(BEHIND_BOARD),
			_action_name(Fair.Act.PEACE, Fair.ANGLER))
	UI.hud.clear_notes()
	_shift(0, 18)
	ok("проиграл тренировку — «Тренировка проиграна…», флажка нет и у Снежка", _snow_flags() == 0 and _flags() == 0
			and int(Game.fair.view(player)["result"]) == Fair.Result.LOST and note_has(LOST_FEED % [0, 18, 0, 2])
			and not note_has("Флажок — сопернику"), " | ".join(note_texts()))

	_fixture([30, 30], [18, 18])
	_shift(30, 18)
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_shift(30, 18)
	_shift(0, 18)
	ok("мир в тренировке при 0–1 — это мир: поражения и флажков нет", Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)["ok"]
			and int(Game.fair.view(player)["result"]) == Fair.Result.PEACE and _snow_flags() == 0 and not _drill())


## Сосед слабее, но не настолько, — обычная вражда: флажок победителю.
func _check_fair_feud() -> void:
	_fixture([30, 30], [24, 24])
	_shift(30, 24)
	ok("Снежок с 24 очками против 30 — соперник: строки о тренировке нет", not _board_has(AHEAD_BOARD % "Снежок"))
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	ok("вызвал — отметки нет", not _drill() and not _board_has(AHEAD_BOARD % "Снежок"))
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_shift(30, 24)
	_shift(30, 24)
	UI.hud.clear_notes()
	_shift(30, 24)
	ok("выиграл обычную вражду — флажок герою", _flags() == 1 and note_has("Вражда выиграна!") and note_has("Флажок — тебе"),
			" | ".join(note_texts()))

	_fixture([18, 18], [30, 30])
	_shift(18, 30)
	ok("Снежок сильнее героя — тоже не тренировка", not _board_has(AHEAD_BOARD % "Снежок")
			and Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)["ok"] and not _drill())
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_shift(18, 30)
	_shift(18, 30)
	_shift(18, 30)
	ok("проиграл сильному Снежку — флажок Снежку, как раньше", _snow_flags() == 1 and _flags() == 0)


## По одной-двум сменам о силе не судим: окно смен неполное — вражда обычная.
func _check_short_window() -> void:
	_fixture([30], [18])
	_shift(30, 18)
	ok("у обоих по две смены — строки о тренировке нет, отметки нет", not _board_has(AHEAD_BOARD % "Снежок")
			and Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)["ok"] and not _drill())
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)


## Маленький двор: сосед вдвое слабее, но двор не перерос одно дело — вражда обычная. Сосед зовёт сам
## только ровню (разница до трёх очков), его вызов под правило не попадает.
func _check_bot_call() -> void:
	_fixture([6, 6], [3, 3], false)
	UI.hud.clear_notes()
	_shift(6, 3, false)
	ok("счёт 6 против 3: Снежок вдвое слабее, но это не тренировка — и он зовёт сам", not Fair.drill_with([6, 6, 6], 3, 3)
			and _phase() == Fair.Phase.OFFER and Game.fair.view(player).get("called", false) and not _drill()
			and not _board_has(AHEAD_BOARD % "Снежок"), " | ".join(note_texts()))
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_shift(6, 3)
	_shift(6, 3)
	_shift(6, 3)
	ok("выиграл вражду по вызову соседа — флажок герою", _flags() == 1 and not _drill())


## Отметка — в личной таблице клиента и в файле мира; кривую из файла не берём.
func _check_book() -> void:
	_fixture([30, 30], [18, 18])
	_shift(30, 18)
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	var snapshot: Dictionary = NetCodec.decode_fair(NetCodec.encode_fair(Game.fair.view(player)))
	ok("личная таблица клиента несёт отметку и проходит проверку", snapshot.get("drill") == true and Fair._valid(snapshot))
	var world: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("отметка — в файле мира: после загрузки та же", Save.apply(world) and _drill() and _phase() == Fair.Phase.READY)
	var book: Dictionary = Game.fair._yards[_own].duplicate(true)
	var not_flag: Dictionary = book.duplicate(true)
	not_flag["drill"] = 1
	var with_player: Dictionary = book.duplicate(true)
	with_player["target"] = _own + 1
	var no_rival: Dictionary = book.duplicate(true)
	no_rival["target"] = 0
	ok("кривую отметку из файла не берём: не да/нет, вражда с игроком, вражды нет", Fair._valid(book)
			and not Fair._valid(not_flag) and not Fair._valid(with_player) and not Fair._valid(no_rival))
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)


func _check_fit() -> void:
	_fixture([30, 30], [18, 18])
	_shift(30, 18)
	_phone_fit(AHEAD_BOARD, true, "строка у «Вызвать»")
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_phone_fit(DRILL_BOARD, false, "строка «Это тренировка…»")
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [WON_FEED, LOST_FEED]:
			var shown: String = Tr.shown(Tr.pack(line, [45, 18, 2, 0]))
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("итоги тренировки влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))


## Ярмарка из записи при входе: у героя и Снежка — эти смены, Ириска без очков; все свободны, выручка
## смены пуста. calm — соседи сами не зовут (передышка у героя).
func _fixture(mine: Array, snow: Array, calm: bool = true) -> void:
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
		yard.erase("drill")
		yard["calm"] = Game.day_number + 1000 if calm else -1000
	Game.fair.restore(fixture)


## Смена с выручкой на mine и snow очков (PAY) — и рассвет. Ириска без выручки.
func _shift(mine: int, snow: int, calm: bool = true) -> void:
	for row in [[_uid, mine], [Fair.Sites.FISHER_UID, snow]]:
		var cash: Array = PAY[row[1]]
		for lane in 4:
			if int(cash[lane]) > 0:
				Game.fair.record(row[0], Fair.LANES[lane], int(cash[lane]))
	if calm:
		# Передышка героя держится и после вражды (NeighborFair._finish ставит её заново).
		Game.fair._yards[_own]["calm"] = Game.day_number + 1000
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _drill() -> bool:
	return bool(Game.fair.view(player).get("drill", false))


func _flags() -> int:
	return int(Game.fair.view(player)["flags"])


func _snow_flags() -> int:
	return int(Game.fair._yards[Fair.ANGLER]["flags"])


func _phase() -> int:
	return int(Game.fair.view(player)["phase"])


func _board_has(phrase: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).contains(phrase):
				return true
	return false


## Подпись кнопки доски с действием act и целью target; "" — кнопки нет.
func _action_name(act: int, target: int) -> String:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			var action: Dictionary = row.get("action", {})
			if int(action.get("act", -1)) == act and int(action.get("target", -1)) == target:
				return String(row.get("name", ""))
	return ""


## Строка журнала целиком видна на телефоне при 150 %: шесть языков, лёжа и стоя. named — в строке
## имя соседа (Снежок).
func _phone_fit(template: String, named: bool, what: String) -> void:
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
			var phrase: String = Tr.s(template)
			if named:
				phrase = phrase % Tr.s("Снежок")
			if not _hint_fits(journal, phrase):
				missing.append("%s, %s" % [str(screen), language])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.close()
	ok("%s целиком видна в журнале телефона при 150 %% на шести языках" % what, missing.is_empty(), ", ".join(missing))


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
