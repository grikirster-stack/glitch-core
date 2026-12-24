extends "res://tools/scenarios/fair_light_trap.gd"
## Заводной котик в ночной вражде (docs/adr/0034-neighbor-rivalry.md, #1516).
##  * мирному и днём копилка соседа для него заперта, а сам он встаёт перед ней, как у стены;
##  * готовая лента «лазутчик» снимает рыбок у Снежка и у Ириски с любой свободной стороны, в медленный
##    замок и в быстрый; рыбки — герою, значок «Железные лапы»;
##  * «возьми» при красном — отказ без откупа, третий за ночь закрывает вылазку, и перезапуск игры
##    новых попыток не даёт; герой ушёл — заперто;
##  * сторож на ходу ловит лазутчика, стоящий котик — нет;
##  * схемы «Заводной сторож» и «Заводной лазутчик» строятся по призраку уже с лентой и работают;
##  * журнал вражды даёт по одному совету и не длиннее прежнего; новые строки — на шести языках.

const HEIST_TAPE: int = 2
const GUARD_TAPE: int = 1
const FAST_TAPE: String = "пока, шаг, конец, повтори 5, возьми, повтори 3, жди, конец, конец"
const ROWS_MAX: int = 32

var _built: Array[Vector2i] = []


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
	for id in [Fair.ANGLER, Fair.MERCHANT]:
		Game.fair.sites.build_lock(id)
	await _shut()
	await _wins()
	await _reds()
	await _fast()
	await _guard()
	await _schemes()
	await _short_journal()
	_words()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Пульт за краем двора соседа: side −1 — слева, 1 — справа; far — клеток до копилки.
func _console(rival: int, side: int, far: int, tape) -> ClockworkConsole:
	var bank: Vector2i = Game.fair.sites.lots[rival]
	for d in range(13, far + 1):
		var c: Vector2i = bank + Vector2i(side * d, 1)
		if World.get_tile_v(c) == IDs.T.AIR:
			World.set_tile(c.x, c.y, IDs.T.STONE)
			_built.append(c)
	var con: ClockworkConsole = put_machine("Clockwork", bank + Vector2i(side * far, 0), 0 if side < 0 else 2) as ClockworkConsole
	if tape is int:
		con.set_starter(tape)
	else:
		con.set_tape(tape)
	return con


func _take_away(con: ClockworkConsole) -> void:
	remove_machine(con.cell)
	for c in _built:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	_built.clear()


## Ночь вражды с соседом: лазутчик этой ночью уже был, герой — у пульта.
func _raid(rival: int, con: ClockworkConsole, war: bool = true) -> FishPail:
	Game.time_of_day = 0.3
	await wait(0.2)
	Game.day_number += 1
	Game.fair._day = Game.day_number
	if war:
		_feud(rival)
		for key in ["heists", "wise", "marks"]:
			_book().erase(key)
	_book()["spy_day"] = Game.day_number
	_book()["heist_told"] = true
	con.go_home()
	var bank: FishPail = Spy.rival_bank(rival)
	bank.fish = 14
	stand_at_cell(con.cell)
	UI.hud.clear_notes()
	Game.time_of_day = Balance.NIGHT_START + 0.05
	await wait(0.3)
	return bank


## Завести котика так, чтобы первое «возьми» пришлось на середину красной (red) или тёмной паузы.
func _wind(con: ClockworkConsole, bank: FishPail, red: bool) -> void:
	var gap: int = absi(bank.cell.x - con.cat_cell().x) - 1
	var eta: float = ClockworkConsole.START_DELAY + float(gap) * con.tick_time()
	await wait_until(func() -> bool: return not bank.locked, 6.0)
	await wait_until(func() -> bool: return bank.locked, 6.0)
	var began: float = now()
	await wait_until(func() -> bool: return not bank.locked, 6.0)
	var half: float = now() - began
	# Сейчас начало тёмной: середина тёмной — через полпаузы, красной — через полторы.
	await wait(fposmod(half * (1.5 if red else 0.5) - eta, half * 2.0))
	con.run()


func _stops(con: ClockworkConsole, sec: float = 40.0) -> bool:
	return await wait_until(func() -> bool: return con.state != ClockworkConsole.St.RUN, sec)


func _state(con: ClockworkConsole, bank: FishPail) -> String:
	return "состояние %d · причина «%s» · котик %+d · рыбок %d · %s" % [con.state, ClockworkConsole.WHY_TEXT[con.why],
			con.cat_cell().x - bank.cell.x, bank.fish, _notes()]


# ------------------------------------------------------------------ ВЫЛАЗКА КОТИКА

func _shut() -> void:
	var con: ClockworkConsole = _console(Fair.ANGLER, -1, 15, HEIST_TAPE)
	_book()["phase"] = Fair.Phase.FREE
	_book()["target"] = 0
	var bank: FishPail = await _raid(Fair.ANGLER, con, false)
	con.run()
	await _stops(con)
	ok("мирному копилка соседа заперта, котик стоит перед ней", con.why == ClockworkConsole.Why.SHUT
			and con.cat_cell() == bank.cell - Vector2i(1, 0) and note_texts().is_empty(), _state(con, bank))
	bank = await _raid(Fair.ANGLER, con)
	Game.time_of_day = 0.3
	con.run()
	await _stops(con)
	ok("днём вражды — тоже", con.why == ClockworkConsole.Why.SHUT, _state(con, bank))
	bank = await _raid(Fair.ANGLER, con)
	stand_at_cell(con.cell - Vector2i(24, 0))
	con.run()
	await _stops(con)
	ok("хозяин котика далеко — заперто, тревоги нет", con.why == ClockworkConsole.Why.SHUT and not _book().has("heists"), _state(con, bank))
	_take_away(con)


func _wins() -> void:
	for pair in [[Fair.ANGLER, -1, 13], [Fair.ANGLER, -1, 18], [Fair.MERCHANT, -1, 15], [Fair.MERCHANT, 1, 15]]:
		var label: String = "сосед %d, сторона %+d, клеток %d" % pair
		var con: ClockworkConsole = _console(pair[0], pair[1], pair[2], HEIST_TAPE)
		var bank: FishPail = await _raid(pair[0], con)
		await _wind(con, bank, false)
		await wait_until(func() -> bool: return note_has("2 из 3") or con.state != ClockworkConsole.St.RUN, 30.0)
		bank.fish = 14
		Game.fish_in_scenario = true
		var purse: int = Game.shift_fish
		await _stops(con)
		var got: int = Game.shift_fish - purse
		Game.fish_in_scenario = false
		ok("котик обчистил копилку · " + label, got == Balance.HEIST_FISH and con.state == ClockworkConsole.St.DONE
				and _book().get("heists") == [1, 0] and _marks() == Marks.TOY and note_has("Железные лапы"),
				"%d · %s" % [got, _state(con, bank)])
		ok("вторая вылазка за ночь — заперто · " + label, await _again(con))
		_take_away(con)


func _again(con: ClockworkConsole) -> bool:
	con.run()
	await _stops(con)
	return con.why == ClockworkConsole.Why.SHUT


func _reds() -> void:
	var con: ClockworkConsole = _console(Fair.ANGLER, -1, 15, HEIST_TAPE)
	var bank: FishPail = await _raid(Fair.ANGLER, con)
	_book()["wise"] = 1
	for left in [2, 1, 0]:
		UI.hud.clear_notes()
		await _wind(con, bank, true)
		await _stops(con)
		var said: bool = note_has("разбудил соседа") if left == 0 else note_has("попыток: %d" % left)
		ok("красный замок — отказ, попыток осталось %d" % left, con.why == ClockworkConsole.Why.RED and said, _state(con, bank))
		# Перезапуск игры посреди ночи новых попыток не даёт: счёт — в книге двора.
		Game.fair.restore(Game.fair.save_state().duplicate(true))
	ok("третий раз — ночь закрыта, замок проще, откупа нет", _book().get("heists") == [0, 1] and int(_book()["wise"]) == 0
			and not note_has("Из твоей копилки"), _notes())
	ok("и до утра заперто", await _again(con))
	var odd: PackedStringArray = []
	for reds in ["x", [1], [1, -1], [1, 2, 3], [1.5, 1]]:
		var bad: Dictionary = _book().duplicate(true)
		bad["toy_reds"] = reds
		if Fair._valid(bad):
			odd.append(str(reds))
	ok("кривой счёт попыток в файле не принимаем", Fair._valid(_book()) and odd.is_empty(), ", ".join(odd))
	# Поправился после первой тревоги: котик уже у копилки, хватает верного мига.
	bank = await _raid(Fair.ANGLER, con)
	await _wind(con, bank, true)
	await _stops(con)
	await _wind(con, bank, false)
	await _stops(con)
	ok("спугнул раз, со второго — удача", _book().get("heists") == [1, 0], _state(con, bank))
	_take_away(con)


## Снежок вырос — замок вдвое чаще: семь «жди» идут не в такт ему всегда, три — как раз.
func _fast() -> void:
	var sites = Game.fair.sites
	sites.grow_pond()
	sites.grow_mail()
	sites.build_lock(Fair.ANGLER)
	var con: ClockworkConsole = _console(Fair.ANGLER, -1, 15, FAST_TAPE)
	var bank: FishPail = await _raid(Fair.ANGLER, con)
	await _wind(con, bank, false)
	await _stops(con)
	ok("быстрый замок: три «жди» — и рыбки твои", sites.fisher_level() >= 2 and _book().get("heists") == [1, 0], _state(con, bank))
	_take_away(con)


# ------------------------------------------------------------------ СТОРОЖ

func _guard() -> void:
	_wipe_yard()
	_pail = put_machine("Pail", _o + Vector2i(MID, 0), 0) as FishPail
	_pail.stamp(player)
	_pail.fish = 20
	var con: ClockworkConsole = put_machine("Clockwork", _o + Vector2i(MID - 3, 0), 0) as ClockworkConsole
	con.set_starter(GUARD_TAPE)
	_fresh()
	await _sneaks(-10)
	var stole: bool = await wait_until(func() -> bool: return _pail.fish < 20, 30.0)
	ok("стоящий котик лазутчика не ловит", stole and _score()[0] == 0, "%s · %s" % [_score(), _notes()])
	await _gone()
	for steps in [-10, 10]:
		_fresh()
		_pail.fish = 20
		await _sneaks(steps)
		con.run()
		Game.fish_in_scenario = true
		var purse: int = Game.shift_fish
		var got: bool = await wait_until(func() -> bool: return _score() == [1, 0], 25.0)
		var paid: int = Game.shift_fish - purse
		Game.fish_in_scenario = false
		ok("сторож на ходу поймал · %+d" % steps, got and _pail.fish == 20 and paid == Balance.SPY_RANSOM and _marks() == Marks.CATCH
				and note_has("Заводной котик поймал"), "%s · %d · %d · %s" % [_score(), _pail.fish, paid, _notes()])
		await _gone(8.0)
		con.stop()
	_wipe_yard()


# ------------------------------------------------------------------ СХЕМЫ

func _page(title: String) -> Dictionary:
	for one in SchemeBook.PAGES:
		if String(one["title"]) == title:
			return one
	return {}


func _raise(page: Dictionary, at: Vector2i) -> void:
	Game.creative = true
	var plan: GhostPlan = GhostPlan.start(page, at)
	plan.build_all()
	await wait(0.8)
	Game.creative = false
	if is_instance_valid(plan):
		plan.queue_free()
	GhostPlan.active = null


func _schemes() -> void:
	var page: Dictionary = _page("Заводной сторож")
	ok("обе страницы целы", not SchemeBook.clean(page).is_empty() and not SchemeBook.clean(_page("Заводной лазутчик")).is_empty())
	for steps in [-14, 14]:
		_wipe_yard()
		var at: Vector2i = _o + Vector2i(MID - 7, 0)
		await _raise(page, at)
		_pail = World.machines.get(at + Vector2i(7, 0)) as FishPail
		var con: ClockworkConsole = World.machines.get(at + Vector2i(4, 0)) as ClockworkConsole
		ok("«Заводной сторож» встал с лентой", _pail != null and con != null and con.starter() == GUARD_TAPE)
		if _pail == null or con == null:
			return
		_pail.stamp(player)
		await wait(2.0)
		var calm: bool = con.runs == 0
		_fresh()
		_pail.fish = 20
		await _sneaks(steps)
		var got: bool = await wait_until(func() -> bool: return _score() == [1, 0], 30.0)
		ok("датчик завёл сторожа, и тот поймал лазутчика · %+d" % steps, calm and got and _pail.fish == 20
				and note_has("Заводной котик поймал"), "%s · пусков %d · %s · %s" % [calm, con.runs, _score(), _notes()])
		await _gone(8.0)
	_wipe_yard()
	# Лазутчик: схема у левого края двора Ириски, кнопку жмёт герой.
	var bank: FishPail = Spy.rival_bank(Fair.MERCHANT)
	var left: Vector2i = bank.cell - Vector2i(17, 0)
	for x in range(left.x, bank.cell.x - 12):
		if World.get_tile(x, left.y + 1) == IDs.T.AIR:
			World.set_tile(x, left.y + 1, IDs.T.STONE)
			_built.append(Vector2i(x, left.y + 1))
	await _raise(_page("Заводной лазутчик"), left)
	var toy: ClockworkConsole = World.machines.get(left + Vector2i(2, 0)) as ClockworkConsole
	var button = World.machines.get(left + Vector2i(1, 0))
	ok("«Заводной лазутчик» встал с лентой", toy != null and button != null and toy.starter() == HEIST_TAPE)
	if toy == null or button == null:
		return
	await wait(1.0)
	ok("пока кнопку не нажали — котик стоит", toy.runs == 0)
	bank = await _raid(Fair.MERCHANT, toy)
	button.interact(player)
	await wait_until(func() -> bool: return toy.runs > 0, 3.0)
	await _stops(toy)
	ok("кнопка завела котика, он дошёл до копилки", toy.runs == 1 and absi(toy.cat_cell().x - bank.cell.x) == 1, _state(toy, bank))
	remove_machine(left)
	remove_machine(left + Vector2i(1, 0))
	_take_away(toy)


# ------------------------------------------------------------------ ЖУРНАЛ И СЛОВА

func _short_journal() -> void:
	_fresh()
	# Удачная вылазка схемы выше — тоже повод сменить совет: счёт начинаем с чистого листа.
	_book().erase("heists")
	var seen: PackedStringArray = []
	for step in [[0, "Коснись его", "снимай рыбок, пока"], [Marks.CATCH, "Световой капкан", "снимай рыбок, пока"],
			[Marks.CATCH | Marks.LIGHT, "Заводной сторож", "снимай рыбок, пока"],
			[Marks.CATCH | Marks.LIGHT | Marks.TOY, "Заводной сторож", "Заводной лазутчик"]]:
		_book()["marks"] = step[0]
		var rows: String = await _rows()
		var n: int = rows.split("\n").size()
		ok("журнал вражды: значки %d — свой совет, строк %d" % [step[0], n], rows.contains(step[1]) and rows.contains(step[2]) and n <= ROWS_MAX,
				rows.right(900))
		seen.append(str(n))
	_book().erase("marks")


func _words() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var said: Array = [Tr.pack("Заводной котик снял рыбку с крючка: %d из %d.", [4, 5]),
				Tr.pack("Замок горел! Поправь ленту и пусти котика снова · попыток: %d.", [2])]
		for who in ["Снежок", "Ириска"]:
			said.append(Tr.pack("Заводной котик разбудил соседа · %s. Приходи следующей ночью.", [Tr.word(who)]))
			said.append(Tr.pack("Заводной котик поймал лазутчика! %s откупается: тебе %s.", [Tr.word(who), FishPail.fishes_word(3)]))
			said.append(Tr.pack("Заводной котик поймал лазутчика · %s. Твои рыбки на месте.", [Tr.word(who)]))
		for one in said:
			var shown: String = Tr.shown(one)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
		var all: PackedStringArray = [ClockworkConsole.why_word(ClockworkConsole.Why.RED), ClockworkConsole.why_word(ClockworkConsole.Why.SHUT)]
		for title in ["Заводной сторож", "Заводной лазутчик"]:
			var page: Dictionary = _page(title)
			all.append(Tr.s(title))
			all.append(Tr.s(page["line"]))
			for one in page["steps"]:
				all.append(Tr.s(one))
		for key in ["Лазутчика поймает и заводной котик на ходу: схема «Заводной сторож» — в тетради схем.",
				"К соседу можно послать и заводного котика: схема «Заводной лазутчик» — в тетради схем."]:
			all.append(Tr.s(key))
		for line in all:
			if lang != "ru" and has_cyrillic(line):
				bad.append("%s: %s" % [lang, line])
	Tr.set_language(language, false)
	ok("слова о заводном котике переведены и влезают в ленту на шести языках", bad.is_empty(), " | ".join(bad))
