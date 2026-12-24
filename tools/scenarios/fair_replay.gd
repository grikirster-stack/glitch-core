extends ScenarioBase
## «В счёт идёт первый раз» (ADR-034, «Ярмарка — правило мира»; FairFirst). Проигранный раунд ярмарки
## нельзя переиграть загрузкой прошлого рассвета.
##  * проиграл смену, загрузил вчерашний рассвет, сыграл лучше — счёт, раунд и вражда прежние;
##  * и сыграл хуже — тоже прежние: загрузка не отнимает;
##  * о том, что смена уже сыграна, говорят сразу после загрузки, на рассвете и в журнале; советов
##    «до обгона» и прогноза в такую смену нет;
##  * смена, до рассвета не доигранная, в память не попала: загрузил и сыграл — считается;
##  * следующая, ещё не сыгранная смена считается как обычно, и её помним тоже;
##  * другой мир, карта из мастерской и игра без разрешения сценария памяти не видят;
##  * мусор в профиле не ломает рассвет, старые смены и миры забываются;
##  * строки влезают в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const First = preload("res://scripts/world/fair_first.gd")
const Board = preload("res://scripts/world/farm_board.gd")
const SLOT: String = "scn_fair_replay"
const LOAD_LINE: String = "Ярмарка · эта смена уже была сыграна. В счёт пойдёт первый итог: %d очк."
const DAWN_LINE: String = "Ярмарка · эта смена уже была сыграна. В счёт — первый итог: %d очк."
const BOARD_LINE: String = "Эта смена уже была сыграна. В счёт пойдёт первый итог: %d очк. Сегодня можно спокойно строить."

var _uid: int = 0


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	Game.fair_rule = Fair.Rule.FAIR
	_uid = WormPets.uid_of(player)
	First.in_scenario = true
	await wait(0.1)
	_check_lines()
	ok("площадка: двор в ярмарке, вражда со Снежком началась", _start_feud(), str(_view()))
	_unfinished()
	_lost_then_better()
	_lost_then_worse()
	_next_shift()
	_flags_and_worlds()
	_trash()
	_limits()
	First.in_scenario = false
	DirAccess.remove_absolute(Save.path_for(SLOT))
	finish()


func _view() -> Dictionary:
	return Game.fair.view(player)


func _dawn(mine: int, snow: int) -> void:
	Game.fair.record(_uid, "fish", mine)
	Game.fair.record(Fair.Sites.FISHER_UID, "fish", snow)
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _start_feud() -> bool:
	if not Game.fair.command(player, Fair.Act.JOIN)["ok"]:
		return false
	for i in 3:
		_dawn(6, 6)
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_dawn(6, 6)
	return int(_view()["phase"]) == Fair.Phase.PLAY and int(_view()["rounds"]) == 0


func _said(part: String) -> int:
	return note_texts().filter(func(text: String) -> bool: return text.contains(part)).size()


## Загрузка, как по F9: лента остаётся только от неё.
func _load() -> bool:
	UI.hud.clear_notes()
	var good: bool = Save.load_game(SLOT)
	Game.fair.tell_first_run()
	return good


func _result(y: Dictionary) -> Array:
	return [y["history"], y["rounds"], y["wins"], y["losses"], y["phase"], y["last_focus"], y.get("sum")]


## Текст раздела ярмарки в журнале.
func _board() -> String:
	return str(Board.build(player))


# ------------------------------------------------------------------ СМЕНА НЕ ДОИГРАНА

func _unfinished() -> void:
	ok("рассвет сохранён", Save.save_game(SLOT))
	Game.fair.record(_uid, "fish", 1)
	ok("смену не доиграли и загрузили: она считается как обычно, строки нет", _load()
			and Game.fair.first_run() == First.NONE and _said("уже была сыграна") == 0
			and not _view().has("first_run"), " | ".join(note_texts()))


# ------------------------------------------------------------------ ПРОИГРАЛ И ЗАГРУЗИЛ

var _lost: Array = []


func _lost_then_better() -> void:
	_dawn(1, 6)
	var y: Dictionary = _view().duplicate(true)
	_lost = _result(y)
	ok("первый раз: раунд проигран", int(y["losses"]) == 1 and int(y["wins"]) == 0
			and int(y["history"].back()) == Fair.points([1, 0, 0, 0], 0), str(y))
	var first: int = y["history"].back()
	ok("загрузил вчерашний рассвет: сразу сказано, что смена уже сыграна", _load() and Game.fair.first_run() == first
			and int(_view()["rounds"]) == 0 and _said(LOAD_LINE % first) == 1, " | ".join(note_texts()))
	var text: String = _board()
	ok("в журнале первый итог вместо прогноза и советов", text.contains(BOARD_LINE % first)
			and not text.contains("Прогноз:") and not text.contains("Ориентир раунда") and not text.contains("До обгона"), text.left(600))
	Game.fair.record(_uid, "fish", 6)
	ok("обошёл соперника днём: «ты впереди» не обещаем", _said("ты впереди") == 0, " | ".join(note_texts()))
	_dawn(0, 1)
	ok("сыграл лучше: счёт, раунд и вражда — как в первый раз", _result(_view()) == _lost,
			"%s, было %s" % [str(_result(_view())), str(_lost)])
	ok("на рассвете сказано, почему", _said(DAWN_LINE % first) == 1, " | ".join(note_texts()))


func _lost_then_worse() -> void:
	ok("загрузил ещё раз", _load())
	_dawn(0, 6)
	ok("сыграл хуже: счёт тоже прежний", _result(_view()) == _lost, str(_result(_view())))


# ------------------------------------------------------------------ СЛЕДУЮЩАЯ СМЕНА

func _next_shift() -> void:
	ok("следующая смена ещё не сыграна: прогноз на месте", Game.fair.first_run() == First.NONE
			and _board().contains("Прогноз:"))
	_dawn(6, 1)
	var y: Dictionary = _view().duplicate(true)
	ok("и считается как обычно: раунд выигран", int(y["wins"]) == 1 and int(y["losses"]) == 1
			and int(y["history"].back()) == Fair.points([6, 0, 0, 0], 0), str(y))
	_load()
	_dawn(6, 1)
	_dawn(0, 6)
	ok("две смены подряд после загрузки — обе с первым итогом", _result(_view()) == _result(y),
			"%s, было %s" % [str(_result(_view())), str(_result(y))])


# ------------------------------------------------------------------ КОМУ ПАМЯТЬ НЕ ПОЛОЖЕНА

func _flags_and_worlds() -> void:
	_load()
	var there: int = Game.fair.first_run()
	var run: String = Game.fish_run
	Game.fish_run = "777"
	ok("другой мир той же смены не помнит", there != First.NONE and Game.fair.first_run() == First.NONE)
	Game.fish_run = run
	Game.handmade = true
	ok("карта из мастерской — тоже", Game.fair.first_run() == First.NONE)
	Game.handmade = false
	First.in_scenario = false
	_dawn(6, 1)
	ok("памяти нет — смена считается заново", int(_view()["wins"]) == 1, str(_view()))
	First.in_scenario = true


# ------------------------------------------------------------------ МУСОР И ПРЕДЕЛЫ

func _trash() -> void:
	var path: String = Profile.default_path()
	var day: int = 0
	for bad in ["слово", {First.world_key(): 5}, {First.world_key(): {"x": 1}}, {First.world_key(): [1, 2]}]:
		_put(path, bad)
		_load()
		day = Game.day_number
		_dawn(6, 1)
		if int(_view()["wins"]) != 1 or First.recall(day + 1).size() != First.YARDS * 2:
			ok("мусор в профиле: %s" % str(bad), false, str(_view()))
	for row in [[], [1, 2, 3], [999, 0, 1, 0, 1, 0], [5, 9, 1, 0, 1, 0], ["5", 0, 1, 0, 1, 0], [First.NONE, 3, 5, 0, 5, 0]]:
		_put(path, {First.world_key(): {day + 1: row}})
		if not First.recall(day + 1).is_empty():
			ok("кривая запись смены: %s" % str(row), false)
	ok("мусор в профиле смену не ломает, кривая запись не читается", true)


func _put(path: String, value: Variant) -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, path)
	cfg.set_value(First.SECTION, First.KEY, value)
	Profile.store(cfg, path)


func _limits() -> void:
	_put(Profile.default_path(), {})
	var row: Array = [15, 0, 12, 0, 9, 1]
	for day in range(1, First.DAYS_MAX + 6):
		First.keep(day, row)
	ok("помним последние %d смен" % First.DAYS_MAX, First.recall(5).is_empty() and First.recall(6) == row
			and First.recall(First.DAYS_MAX + 5) == row)
	First.keep(6, [21, 0, 12, 0, 9, 1])
	ok("записанная смена не меняется", First.recall(6) == row)
	# Файл хранит ключи по алфавиту, а не по порядку: забытый мир — и первый, и последний по алфавиту.
	var run: String = Game.fish_run
	var wrong: PackedStringArray = []
	for order in [range(First.WORLDS_MAX + 1), range(First.WORLDS_MAX, -1, -1)]:
		_put(Profile.default_path(), {})
		for i in order:
			Game.fish_run = str(1000 + i)
			First.keep(1, row)
		for i in order:
			Game.fish_run = str(1000 + i)
			if First.recall(1).is_empty() != (i == order[0]):
				wrong.append(Game.fish_run)
	ok("помним %d последних миров, уступил место самый давний" % First.WORLDS_MAX, wrong.is_empty(), " ".join(wrong))
	# Сюда заходят снова — мир уже не самый давний.
	Game.fish_run = "1007"
	First.keep(2, row)
	Game.fish_run = "2000"
	First.keep(1, row)
	Game.fish_run = "1007"
	var kept: bool = First.recall(1) == row
	Game.fish_run = "1006"
	ok("в мир зашли снова — уступил место следующий по давности", kept and First.recall(1).is_empty())
	Game.fish_run = run


# ------------------------------------------------------------------ СТРОКИ

func _check_lines() -> void:
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [LOAD_LINE, DAWN_LINE]:
			var shown: String = Tr.shown(Tr.pack(line, [Fair.MAX_POINTS]))
			if not fits_feed(shown) or shown.contains("%") or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
		if lang != "ru" and has_cyrillic(Tr.s(BOARD_LINE)):
			wide.append("%s: журнал не переведён" % lang)
	Tr.set_language(language, false)
	ok("строки влезают в ленту и переведены на шести языках", wide.is_empty(), " | ".join(wide))
