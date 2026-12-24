extends ScenarioBase
## Ярмарка, пока хозяин в другом краю (ADR-034, «Ярмарка и котолёт»; NeighborFair.catch_up).
##  * смена, начатая дома, закрывается и без хозяина: раунд вражды сыгран — от проигрыша не улететь;
##  * следующие смены, за которые двор ничего не заработал, не в счёт: вражда и счёт ждут хозяина;
##  * рыбак ловил на бумаге — двор берёт очки сам, вражда идёт и кончается; соседи приносят обычное;
##  * вне вражды смена без улова нулём в счёт не пишется;
##  * на все пропущенные смены — одна строка о счёте и одна о вражде, а не по строке за рассвет;
##  * вернулся, сохранился до рассвета, загрузился — двор, счёт и вражда на месте; книга старого
##    файла, отставшая от мира, — тоже, а книга из будущего и мусор — нет;
##  * рейс короче смены хозяйству ничего не считает, рейс в смену — считает;
##  * дворы Снежка и Ириски в «пока тебя не было» не попадают;
##  * и пауза их работников своими не обещает;
##  * обе строки влезают в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const SLOT: String = "scn_fair_away"
const SCORE_LINE: String = "Ярмарка · пока тебя не было: смен в зачёт — %d, очки — %s."
const FEUD_LINE: String = "Вражда · пока тебя не было: победы %d–%d. Выбери дело на завтра в журнале."
## Клетки вправо от маяка: копилка, удочка, пруд.
const PAIL_DX: int = 2
const ROD_DX: int = 5
const POND_DX: int = 6
const POND_W: int = 6

var _uid: int = 0


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	Game.fair_rule = Fair.Rule.FAIR
	_uid = WormPets.uid_of(player)
	await wait(0.1)   # перелёт двигает узлы — не из первого же такта сценария
	_check_lines()
	ok("площадка: двор в ярмарке, вражда со Снежком началась", _start_feud(), str(_view()))
	await _lost_round()
	_saved_before_dawn()
	await _fisher_plays()
	await _nothing_earned()
	_short_trip()
	Away.now_override = -1
	finish()


func _view() -> Dictionary:
	return Game.fair.view(player)


## Рассвет дома: мой улов и улов Снежка за смену.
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


## Улететь, прожить в другом краю dawns рассветов и вернуться; дома прошло seconds. Строки ленты
## остаются только от возвращения.
func _fly(dawns: int, seconds: int) -> void:
	await wait(0.1)
	Away.now_override = -1
	var left: int = Away.now()
	var out: bool = Game.voyage.travel(Biomes.SNOW)
	for i in dawns:
		Game.day_number += 1
		Game.fair.dawn(Game.day_number)
	await wait(0.1)
	UI.hud.clear_notes()
	Away.now_override = left + seconds
	var back: bool = Game.voyage.travel(Biomes.MEADOW)
	if not (out and back):
		ok("рейс туда и обратно", false, "туда %s, обратно %s" % [out, back])


func _said(part: String) -> int:
	return note_texts().filter(func(text: String) -> bool: return text.contains(part)).size()


# ------------------------------------------------------------------ СМЕНА, НАЧАТАЯ ДОМА

func _lost_round() -> void:
	Game.fair.record(_uid, "fish", 1)
	Game.fair.record(Fair.Sites.FISHER_UID, "fish", 6)
	await _fly(3, 100)
	var y: Dictionary = _view()
	ok("улетел со смены, которую проигрывал: раунд сыгран и проигран", int(y["rounds"]) == 1
			and int(y["losses"]) == 1 and int(y["wins"]) == 0, str(y))
	ok("в счёт пошла одна смена из трёх: две другие двор ничего не заработал, вражда ждёт", y["history"].size() == 3
			and int(y["history"][2]) == Fair.points([1, 0, 0, 0], 0) and int(y["history"][1]) == Fair.points([6, 0, 0, 0], 0)
			and int(y["phase"]) == Fair.Phase.PLAY, str(y["history"]))
	ok("книга ярмарки догнала мир", Game.fair._day == Game.day_number)
	ok("в ленте одна строка о счёте и одна о вражде", _said("Ярмарка · ") == 1 and _said("Вражда · ") == 1
			and _said("смен в зачёт — 1") == 1 and _said("победы 0–1") == 1, " | ".join(note_texts()))


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saved_before_dawn() -> void:
	var was: Dictionary = _view().duplicate(true)
	var good: bool = Save.save_game(SLOT) and Save.load_game(SLOT)
	ok("вернулся, сохранился до рассвета и загрузился: двор, счёт и вражда на месте", good and _same(was), str(_view()))
	var state: Dictionary = Game.fair.save_state()
	var old: Dictionary = state.duplicate(true)
	old["day"] = Game.day_number - 1
	Game.fair = Fair.new()
	Game.fair.restore(old)
	ok("книга старого файла, отставшая от мира на смену, читается", _same(was), str(_view()))
	for bad in [Game.day_number + 1, null, "пять"]:
		var broken: Dictionary = state.duplicate(true)
		broken["day"] = bad
		Game.fair = Fair.new()
		Game.fair.restore(broken)
		ok("книга с днём «%s» не читается" % str(bad), not _joined())
	Game.fair = Fair.new()
	Game.fair.restore(state)
	DirAccess.remove_absolute(Save.path_for(SLOT))


func _joined() -> bool:
	return Game.fair._members.has(_uid)


func _same(was: Dictionary) -> bool:
	if not _joined():
		return false
	var y: Dictionary = _view()
	for key in ["history", "phase", "rounds", "wins", "losses", "flags"]:
		if y.get(key) != was.get(key):
			return false
	return true


# ------------------------------------------------------------------ РЫБАК НА БУМАГЕ

func _fisher_plays() -> void:
	var rod: WorkRod = _build_pond()
	if rod == null:
		return
	var losses: int = int(_view()["losses"])
	await _fly(3, int(Balance.DAY_LENGTH * 3.0) + 5)
	var farm: Dictionary = Away.got.get("farm", {})
	var mine: Dictionary = farm.get("by", {}).get(_uid, {})
	ok("рыбак ловил три смены без хозяина", int(Away.got.get("dawns", 0)) == 3 and int(mine.get("caught", 0)) >= 3, str(Away.got))
	ok("в «пока тебя не было» — один работник и его улов: Снежок и Ириска — не свои", int(farm.get("crew", 0)) == 1
			and int(farm.get("caught", 0)) == int(mine.get("caught", 0)) and farm["by"].has(Fair.Sites.FISHER_UID), str(farm))
	var y: Dictionary = _view()
	ok("двор взял очки за все три смены сам", y["history"].size() == 3 and y["history"].min() > 0
			and _said("смен в зачёт — 3") == 1, "%s, %s" % [str(y["history"]), " | ".join(note_texts())])
	ok("Снежок приносил обычное — вражда проиграна 0–2 без хозяина, в ленте один её итог", losses == 1
			and int(y["phase"]) == Fair.Phase.FREE and int(y["result"]) == Fair.Result.LOST and int(y["losses"]) == 2
			and _said("Вражда проиграна") == 1 and _said("Вражда · ") == 0, str(y))


func _build_pond() -> WorkRod:
	var floor_y: int = stand_in_corridor(1)
	var x0: int = World.beacon_cell.x
	for x in range(x0 + POND_DX - 1, x0 + POND_DX + POND_W + 1):
		var wall: bool = x == x0 + POND_DX - 1 or x == x0 + POND_DX + POND_W
		for y in [floor_y, floor_y + 1]:
			World.set_tile(x, y, IDs.T.STONE if wall else IDs.T.AIR)
			if not wall:
				World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, floor_y + 2, IDs.T.STONE)
	var pail: FishPail = put_machine("Pail", Vector2i(x0 + PAIL_DX, floor_y - 1), 0) as FishPail
	var rod: WorkRod = put_machine("Rod", Vector2i(x0 + ROD_DX, floor_y - 1), 0) as WorkRod
	if pail == null or rod == null:
		return null
	pail.stamp(player)
	rod.stamp(player)
	pail.fish = 3
	rod.hire(player, 5)
	rod._look()
	var body: Dictionary = rod.body()
	body["fish"] = float(int(body.get("cap", 0)))
	ok("у маяка пруд, копилка и удочка с рыбаком", int(body.get("cap", 0)) >= 4 and rod.worker > 0, str(body))
	return rod


# ------------------------------------------------------------------ НЕ ЗАРАБОТАЛ — НЕ В СЧЁТ

func _nothing_earned() -> void:
	for m in World.machines.values():
		if m is WorkRod and is_instance_valid(m) and m.owner_uid == _uid:
			m.worker = 0
	Game.workers_waiting.clear()
	ok("свои работники ушли — пауза работы котиков не обещает, хотя у Снежка рыбак на месте",
			AwayFarm.crew_of_world().size() > 0 and AwayFarm.own_crew().is_empty()
			and not Away.preview().contains("котики"), Away.preview())
	_dawn(0, 0)
	var was: Array = _view()["history"].duplicate()
	await _fly(3, int(Balance.DAY_LENGTH * 3.0) + 5)
	ok("без вражды и без улова пропущенные смены счёт двора не трогают", _view()["history"] == was
			and _said("Ярмарка · ") == 0 and Game.fair._day == Game.day_number,
			"%s → %s, %s" % [str(was), str(_view()["history"]), " | ".join(note_texts())])


# ------------------------------------------------------------------ СКОЛЬКО ДЛИЛСЯ РЕЙС

func _short_trip() -> void:
	var stamp: int = 1_800_000_000
	Away.now_override = stamp + int(Balance.DAY_LENGTH) - 1
	Away.welcome(stamp, true)
	ok("рейс короче смены хозяйству ничего не считает", Away.got.is_empty(), str(Away.got))
	Away.now_override = stamp + int(Balance.DAY_LENGTH)
	Away.welcome(stamp, true)
	ok("рейс в смену — одна смена на бумаге", int(Away.got.get("dawns", 0)) == 1, str(Away.got))
	Away.now_override = stamp + int(Balance.DAY_LENGTH)
	Away.welcome(stamp)
	ok("вышел из игры на те же четыре минуты — по-прежнему не уходил", Away.got.is_empty(), str(Away.got))


# ------------------------------------------------------------------ СТРОКИ

func _check_lines() -> void:
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for raw in [Tr.pack(SCORE_LINE, [Fair.AWAY_SHIFTS, "99, 99, 99, 99"]), Tr.pack(FEUD_LINE, [1, 1])]:
			var shown: String = Tr.shown(raw)
			if not fits_feed(shown) or shown.contains("%") or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строки влезают в ленту и переведены на шести языках", wide.is_empty(), " | ".join(wide))
