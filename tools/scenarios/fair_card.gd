extends ScenarioBase
## Карточка «Сейчас» зовёт на ярмарку соседей (FarmGoal.FAIR; docs/workers.md § 4, #1516). Запись игры
## ребёнка 24.12.2026: двор пять дней подряд приносил рыбки, а в ярмарку не вошёл — о ней говорила
## одна строка ленты за всю игру.
##  * двор за прошлую смену принёс три рыбки, груз стоит пять минут — «Соседи зовут на ярмарку»;
##    принёс две — не зовёт;
##  * тап открывает журнал на «Хозяйстве», где кнопка «Включить ярмарку», и больше карточка не зовёт;
##  * застоя не ждёт: минута на траве — и зовёт, на минуту; под землёй молчит; [J] открывает то же, что тап
##    (игра ребёнка 25.12.2026: груз всё время рос, и за девятнадцать дней карточка не позвала ни разу);
##  * не заинтересовала — через пять минут снова груз; раз в день и не больше трёх раз за игру,
##    после загрузки мира — тоже;
##  * участнику, в мире без ярмарки, в мире, где дворы входят сами, и в мастерской — молчит;
##  * слова влезают в карточку на шести языках, телефон и компьютер.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const TEXT: String = "Соседи зовут на ярмарку"

var _hud: HUD = null
var _uid: int = 0
var _board: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.fish_in_scenario = false
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_hud = UI.hud
	_uid = WormPets.uid_of(player)
	var time0: float = Game.game_time
	var day0: int = Game.day_number
	var farm0: Dictionary = Game.farm.duplicate(true)
	var rule0: int = Game.fair_rule
	var row: int = stand_in_corridor(2) - 1
	_board = Vector2i(World.beacon_cell.x + 3, row)
	var stood: bool = MachineBase.place_machine("Storage", _board) \
			and MachineBase.place_machine("Chest", _board + Vector2i.RIGHT)
	Game.voyage._recount()
	Game.voyage._cargo_cheer()
	Game.workers_waiting.clear()
	Game.fair_rule = Fair.Rule.OPEN
	ok("склад стоит, на ярмарке нас нет", stood and Game.fair.available() and not Game.fair.takes_part(_uid))
	_calls()
	_busy()
	_limits()
	_silent()
	_words()
	Game.fair.depart(player)
	Game.fair_rule = rule0
	Game.farm = farm0
	Game.day_number = day0
	Game.game_time = time0
	FarmGoal.reset()
	for at: Vector2i in [_board, _board + Vector2i.RIGHT]:
		remove_machine(at)
	Game.voyage._recount()
	_hud._compute_tracker()
	player.invuln = 0.0
	finish()


func _calls() -> void:
	_yard(2)
	ok("две рыбки за смену — не зовёт", not _wait_card(), _seen())
	_yard(3)
	ok("склад начат — сначала груз", not _look(), _seen())
	ok("груз стоит, двор принёс три рыбки — «Соседи зовут на ярмарку»", _wait_card(), _seen())
	ok("на карточке — что это: кто больше рыбок, и вступают насовсем",
			_hud.tracker_detail.contains("насовсем") and _hud._guide_card_action() == "Хозяйство", _seen())
	Game.game_time += FarmGoal.KEEP_SEC + 1.0
	ok("не заинтересовала — снова груз", not _look(), _seen())
	Game.day_number += 1
	_yard(3, false)
	ok("назавтра зовёт ещё раз", _wait_card(), _seen())
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	_hud._on_card_input(click)
	var journal: JournalPanel = UI.journal
	journal.refresh_board()
	ok("тап — журнал на «Хозяйстве», кнопка «Включить ярмарку» на виду", journal.visible
			and journal.page == JournalPanel.PAGE_FARM and journal._block("rivalry_toggle").has_area())
	ok("сам тап никого не записал", not Game.fair.takes_part(_uid))
	journal.close()
	ok("прочитал — на карточке снова груз", not _look(), _seen())
	Game.day_number += 1
	_yard(3, false)
	ok("и больше не зовёт", not _wait_card(), _seen())


## Груз растёт, хозяин занят — приглашение приходит всё равно.
func _busy() -> void:
	var here: Vector2 = player.global_position
	_yard(3)
	_look()
	Game.game_time += FarmGoal.EARLY_WAIT - 5.0
	ok("меньше минуты — груз", not _look(), _seen())
	var x: int = World.world_to_cell(here).x
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] + FarmGoal.EARLY_DEEP + 2))
	Game.game_time += 10.0
	ok("под землёй не отвлекает", not _look(), _seen())
	player.global_position = World.cell_to_world(Vector2i(x, World.surface[x] - 1))
	var night: float = Game.time_of_day
	Game.time_of_day = 0.9
	ok("ночью — тоже", Game.is_night() and not _look(), _seen())
	Game.time_of_day = night
	ok("наверху — зовёт, застоя не ждёт", _look(), _seen())
	ok("под названием — что нажать", _hud._voyage_caption().contains("[J]"), _hud._voyage_caption())
	Game.game_time += FarmGoal.EARLY_SEC + 1.0
	ok("через минуту — снова груз", not _look(), _seen())
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	ok("в тот же день больше не отвлекает", not _look() and Farm.state(_uid)["fair_cards"] == 1, _seen())
	Game.day_number += 1
	_yard(3, false)
	_look()
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	ok("назавтра зовёт снова", _look(), _seen())
	UI.toggle_journal()
	ok("[J] — журнал сразу на «Хозяйстве»", UI.journal.visible and UI.journal.page == JournalPanel.PAGE_FARM)
	UI.journal.close()
	ok("прочитал — снова груз", not _look(), _seen())
	player.global_position = here


func _limits() -> void:
	_yard(5)
	var times: int = 0
	for i in 6:
		if _wait_card():
			times += 1
		Game.game_time += FarmGoal.KEEP_SEC + 1.0
		_look()
		ok("в тот же день второй раз — нет", not _wait_card(), _seen())
		Game.day_number += 1
		_yard(5, false)
	ok("не больше трёх раз за игру", times == FarmGoal.FAIR_TIMES, str(times))
	var saved: Dictionary = Farm.clean(Farm.state(_uid))
	ok("счёт приглашений — в файле мира", saved["fair_cards"] == FarmGoal.FAIR_TIMES and saved["fair_card_day"] > 0, str(saved))
	ok("старый файл и мусор — ноль", Farm.clean({})["fair_cards"] == 0
			and Farm.clean({"fair_cards": "три", "fair_card_day": -5})["fair_cards"] == 0
			and Farm.clean({"fair_card_day": -5})["fair_card_day"] == 0)


func _silent() -> void:
	_yard(5)
	Game.fair_rule = Fair.Rule.NONE
	ok("мир без ярмарки — молчит", not _wait_card(), _seen())
	Game.fair_rule = Fair.Rule.FAIR
	ok("мир, где двор войдёт сам, — молчит", not _wait_card(), _seen())
	Game.fair_rule = Fair.Rule.OPEN
	Game.creative = true
	ok("в мастерской — молчит", FarmGoal._pick(player) != FarmGoal.FAIR)
	Game.creative = false
	ok("условия вернулись — зовёт", _wait_card(), _seen())
	ok("вступил — карточка сразу о своём", Game.fair.command(player, Fair.Act.JOIN)["ok"] and not _look(), _seen())
	Game.day_number += 1
	_yard(5, false)
	ok("участнику — молчит", not _wait_card(), _seen())
	Game.fair.depart(player)


func _words() -> void:
	var language: String = Tr.language()
	var bad: PackedStringArray = []
	var step: Dictionary = FarmGoal._first_step(player, FarmGoal.FAIR)
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		step = FarmGoal._first_step(player, FarmGoal.FAIR)
		for line: String in [Tr.s(String(step["text"])), Tr.s(String(step["title"])), String(step["detail"])]:
			if lang != "ru" and has_cyrillic(line):
				bad.append("%s: %s" % [lang, line])
	Tr.set_language(language, false)
	ok("слова — на шести языках", bad.is_empty(), " | ".join(bad))


## Двор, который за прошлую смену принёс fish рыбок; fresh — о ярмарке ему ещё не говорили.
func _yard(fish: int, fresh: bool = true) -> void:
	if fresh:
		Game.farm[_uid] = Farm.fresh()
	Farm.state(_uid)["led"] = Farm.led_fresh()
	Farm.ledger(_uid, Game.day_number)
	Farm.note(_uid, "fish", fish)
	Game.day_number += 1
	FarmGoal.reset()


## Простоял груз — и очередь хозяйства дошла до ярмарки.
func _wait_card() -> bool:
	FarmGoal.reset()
	_look()
	Game.game_time += FarmGoal.KEEP_SEC + 1.0
	FarmGoal._offer_turn = FarmGoal.START.find(FarmGoal.FAIR)
	return _look()


func _look() -> bool:
	_hud._compute_tracker()
	return _hud.card_text == TEXT


func _seen() -> String:
	return "%s · %s · %s" % [_hud.card_text, _hud.tracker_title, _hud.tracker_detail]
