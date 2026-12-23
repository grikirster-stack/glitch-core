extends "res://tools/scenarios/fair_spy.gd"
## Световой капкан и значки вражды (docs/adr/0034-neighbor-rivalry.md, #1516).
##  * схема «Световой капкан» из тетради ловит лазутчика с обеих сторон: замок захлопнулся, пока он
##    возится, — рыбка на месте, сосед платит три рыбки, значки «Ловец лазутчиков» и «Световой капкан»;
##  * рычаг в нужный миг — тоже капкан; замок, который горел заранее, закрылся рано или мигает, — нет;
##  * касание даёт только первый значок; второй раз значок не выдаётся;
##  * журнал показывает полученные значки всегда, следующий — только во вражде;
##  * мир и сохранение значков не отнимают, кривую книгу не принимаем; шесть языков.

const Marks = preload("res://scripts/world/fair_marks.gd")
const TRAP: String = "Световой капкан"
const MID: int = 24


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	_uid = WormPets.uid_of(player)
	_day0 = Game.day_number
	Game.day_number = 12
	Game.time_of_day = 0.3
	player.invuln = 1.0e9
	_o = Vector2i(World.W / 2 - 80, 14)
	_clear_yard()
	_away()
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.fair.command(player, Fair.Act.JOIN)
	await wait(0.3)
	await _touch_mark()
	await _hand()
	await _blinks()
	await _scheme()
	await _journal()
	_file()
	_words()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _fresh() -> void:
	_feud()
	_book().erase("marks")
	Spy.rival_bank(Fair.ANGLER).fish = 20


## Копилка в середине площадки и красный огонёк; between — постройка между ними.
func _yard(between: String) -> MachineBase:
	_wipe_yard()
	_pail = put_machine("Pail", _o + Vector2i(MID, 0), 0) as FishPail
	_pail.stamp(player)
	_pail.fish = 20
	var ember: Ember = put_machine("Ember", _o + Vector2i(MID - 4, 0), 0) as Ember
	ember.add_coal(Balance.EMBER_FUEL_MAX)
	ember.set_color(Beams.R)
	return put_machine(between, _o + Vector2i(MID - 2, 0), 0)


func _wipe_yard() -> void:
	for c in World.machines.keys():
		if absi((c as Vector2i).y - _o.y) <= 6 and c.x >= _o.x - 3 and c.x <= _o.x + FLOOR_W + 3:
			if World.machines[c] is FishPail:
				(World.machines[c] as FishPail).fish = 0
			remove_machine(c)
	_clear_yard()


## Лазутчик вышел: дорогу в полминуты не ждём, ставим его в шагах steps от копилки.
func _sneaks(steps: int) -> Phantom:
	await _night()
	await _comes()
	var p: Phantom = _shadow()
	if p != null:
		p.global_position = World.cell_to_world(_pail.cell + Vector2i(steps, 0))
	return p


func _works(sec: float = 15.0) -> bool:
	return await wait_until(func() -> bool:
		return Game.fair.spy.jobs.has(_uid) and int(Game.fair.spy.jobs[_uid]["state"]) == Spy.St.WORK, sec)


func _marks() -> int:
	return int(_book().get("marks", 0))


# ------------------------------------------------------------------ ПОЙМАЛ РУКАМИ

func _touch_mark() -> void:
	_yard("Lever")
	_fresh()
	var p: Phantom = await _sneaks(-12)
	if p != null:
		stand_at_cell(World.world_to_cell(p.global_position))
	var got: bool = await wait_until(func() -> bool: return _score() == [1, 0], 3.0)
	ok("поймал касанием — значок «Ловец лазутчиков», и только он", got and _marks() == Marks.CATCH
			and note_has("Новый значок: Ловец лазутчиков"), "%d · %s" % [_marks(), _notes()])
	await _gone(8.0)


func _hand() -> void:
	var lever: Lever = _yard("Lever") as Lever
	_fresh()
	await wait(0.4)
	await _sneaks(-12)
	var there: bool = await _works()
	Game.fish_in_scenario = true
	var purse: int = Game.shift_fish
	lever.set_on(true)
	var got: bool = await wait_until(func() -> bool: return _score() == [1, 0], 3.0)
	var paid: int = Game.shift_fish - purse
	Game.fish_in_scenario = false
	ok("рычаг у него за спиной — капкан: рыбка на месте, выкуп три", there and got and _pail.fish == 20
			and paid == Balance.SPY_TRAP_RANSOM and note_has("капкан захлопнулся"), "%s %s · %d · %s" % [there, got, paid, _notes()])
	ok("два значка сразу", _marks() == Marks.CATCH | Marks.LIGHT and note_has("Новый значок: Световой капкан"),
			"%d · %s" % [_marks(), _notes()])
	await _gone(8.0)
	# Второй раз значок не выдаётся, а капкан работает; соседу нечем платить — ловит даром.
	lever.set_on(false)
	_book().erase("spies")
	await _sneaks(-12)
	await _works()
	Spy.rival_bank(Fair.ANGLER).fish = 0
	lever.set_on(true)
	got = await wait_until(func() -> bool: return _score() == [1, 0], 3.0)
	ok("второй раз — без значка, у соседа пусто — без выкупа", got and not note_has("Новый значок")
			and note_has("Твои рыбки на месте") and _pail.fish == 20, _notes())
	await _gone(8.0)
	# Замок закрылся, пока лазутчик ещё в дороге: не поверил и ушёл.
	lever.set_on(false)
	_fresh()
	await _sneaks(-14)
	await wait(0.5)
	lever.set_on(true)
	var left: bool = await wait_until(func() -> bool: return note_has("Замок выручил"), 40.0)
	ok("замок закрылся рано — выручил, но не поймал", left and _score() == [0, 0] and _marks() == 0 and _pail.fish == 20, _notes())
	await _gone()


func _blinks() -> void:
	_yard("Blinker")
	_fresh()
	await wait(0.4)
	var red: bool = await wait_until(func() -> bool: return _pail.locked, 6.0)
	var dark: bool = await wait_until(func() -> bool: return not _pail.locked, 6.0)
	await _sneaks(-10)
	await _works()
	await _gone(40.0)
	ok("мигающий замок — не капкан", red and dark and _score()[0] == 0 and _marks() == 0, "%s · %s" % [str(_score()), _notes()])


# ------------------------------------------------------------------ СХЕМА

func _scheme() -> void:
	_wipe_yard()
	var page: Dictionary = {}
	for one in SchemeBook.PAGES:
		if String(one["title"]) == TRAP:
			page = one
	ok("страница «%s» в тетради" % TRAP, not SchemeBook.clean(page).is_empty())
	Game.creative = true
	var plan: GhostPlan = GhostPlan.start(page, _o + Vector2i(MID - 6, 0))
	if plan != null:
		plan.build_all()
	await wait(0.8)
	Game.creative = false
	if is_instance_valid(plan):
		plan.queue_free()
	GhostPlan.active = null
	_pail = null
	for c in World.machines:
		if absi((c as Vector2i).y - _o.y) <= 6 and absi((c as Vector2i).x - _o.x - MID) < 14 and World.machines[c] is FishPail:
			_pail = World.machines[c]
	ok("схема встала", _pail != null)
	if _pail == null:
		return
	_pail.stamp(player)
	await wait(5.0)
	ok("никого нет — копилка открыта", not _pail.locked)
	for steps in [-14, 14]:
		_fresh()
		_pail.fish = 20
		await _sneaks(steps)
		var there: bool = await _works()
		var got: bool = await wait_until(func() -> bool: return _score() == [1, 0], 8.0)
		ok("капкан поймал лазутчика %s" % ("слева" if steps < 0 else "справа"), there and got and _pail.fish == 20
				and _marks() == Marks.CATCH | Marks.LIGHT, "%s %s · %d · %s" % [there, got, _pail.fish, _notes()])
		await _gone(8.0)
		ok("убежал — копилка снова открыта", await wait_until(func() -> bool: return not _pail.locked, 8.0))


# ------------------------------------------------------------------ ЖУРНАЛ, ФАЙЛ, СЛОВА

func _rows() -> String:
	Game.fair.publish()
	UI.open_farm_page()
	await wait(0.3)
	var said: PackedStringArray = []
	for one in UI.journal._farm_lines:
		said.append(String((one.get("row", {}) as Dictionary).get("text", "")))
	UI.journal.close()
	await wait(0.1)
	return "\n".join(said)


func _journal() -> void:
	_fresh()
	var none: String = await _rows()
	ok("вражда идёт — журнал зовёт за первым значком и учит касанию", none.contains("Ещё можно открыть: Ловец лазутчиков")
			and none.contains("Коснись его") and none.contains("Крючков на замке соседа — 3, рыбок за вылазку — 2")
			and not none.contains("Значки вражды"), none.right(700))
	_book()["marks"] = Marks.CATCH
	var one: String = await _rows()
	ok("первый есть — следующий капкан, и сказано про схему", one.contains("Значки вражды · Ловец лазутчиков.")
			and one.contains("Схема «Световой капкан»") and one.contains("Ещё можно открыть: Световой капкан"), one.right(700))
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)
	await wait(0.2)
	var calm: String = await _rows()
	ok("после мира значки на месте, а за новым не зовут", calm.contains("Значки вражды · Ловец лазутчиков.")
			and not calm.contains("Ещё можно открыть: Световой"), calm.right(700))
	_book().erase("marks")
	calm = await _rows()
	ok("мирному без значков — ни слова", not calm.contains("Значки вражды") and not calm.contains("капкан"), calm.right(700))


func _file() -> void:
	var y: Dictionary = _book()
	y["marks"] = Marks.ALL
	y["wise"] = Balance.HEIST_WISE
	var raw: Dictionary = Game.fair.save_state().duplicate(true)
	Game.fair.restore(raw)
	ok("значки и уроки соседа — в файле", _marks() == Marks.ALL and int(_book().get("wise", 0)) == Balance.HEIST_WISE)
	var odd: PackedStringArray = []
	for pair in [["marks", Marks.ALL + 1], ["marks", -1], ["marks", "x"], ["wise", Balance.HEIST_WISE + 1], ["wise", -1], ["wise", 1.5]]:
		var bad: Dictionary = _book().duplicate(true)
		bad[pair[0]] = pair[1]
		if Fair._valid(bad):
			odd.append(str(pair))
	ok("кривые значки и уроки не принимаем", Fair._valid(_book()) and odd.is_empty(), ", ".join(odd))
	_book().erase("marks")
	_book().erase("wise")


func _words() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var said: Array = []
		for who in ["Снежок", "Ириска"]:
			said.append(Tr.pack("Световой капкан захлопнулся! %s откупается: тебе %s.", [Tr.word(who), FishPail.fishes_word(3)]))
			said.append(Tr.pack("Световой капкан захлопнулся · %s. Твои рыбки на месте.", [Tr.word(who)]))
		for mark in Marks.ORDER:
			said.append(Tr.pack("Новый значок: %s!", [Tr.word(Marks.NAMES[mark])]))
		for one in said:
			var shown: String = Tr.shown(one)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
		var all: PackedStringArray = Marks.lines({"marks": Marks.ALL}, true)
		for mark in Marks.ORDER:
			all.append_array(Marks.lines({"marks": Marks.ALL & ~mark}, true))
		all.append(Tr.s("А захлопнешь замок, пока он возится у копилки, — поймаешь! Схема «Световой капкан» — в тетради схем."))
		for line in all:
			if lang != "ru" and has_cyrillic(line):
				bad.append("%s: %s" % [lang, line])
	Tr.set_language(language, false)
	ok("строки капкана и значков переведены и влезают в ленту на шести языках", bad.is_empty(), " | ".join(bad))


func _cleanup() -> void:
	_wipe_yard()
	_pail = null
	super._cleanup()
