extends ScenarioBase
## Ночная вылазка к копилке соседа (docs/adr/0034-neighbor-rivalry.md, #1516).
##  * мирному, вне вражды, днём и без замка E у копилки соседа — обычное «чужая копилка»;
##  * вражда началась — на рассвете у копилки соседа встаёт замок: огонёк, мигалка, красный луч;
##  * E в три тёмные паузы — рыбки твои; одна пауза — одно нажатие; одна вылазка за ночь;
##  * E при красном — тревога и рыбка соседу; нечем платить — даром; ушёл — начинай заново;
##  * сосед учится: удача — крючком и рыбкой больше (не больше двух), тревога — меньше; пять крючков
##    дают значок «Тихие лапы»;
##  * постройки замка не крутятся, E по ним открывает тетрадь; сосед вырос — мигает быстрее;
##  * место занято — замка нет; сохранение помнит ночь и счёт; строки на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const Spy = preload("res://scripts/world/fair_spy.gd")
const LINES: Array[String] = [
	"Ночная вылазка! Копилка соседа · %s · шагов вправо: %d. Снимай рыбок, пока красный замок погас.",
	"Ночная вылазка! Копилка соседа · %s · шагов влево: %d. Снимай рыбок, пока красный замок погас.",
]

var _uid: int = 0
var _day0: int = 0
var _pail: FishPail
var _home: Vector2i


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	_uid = WormPets.uid_of(player)
	_day0 = Game.day_number
	Game.day_number = 12
	Game.time_of_day = 0.3
	player.invuln = 1.0e9
	_home = Vector2i(World.W / 2 - 80, 14)
	clear_cells(_home - Vector2i(6, 5), _home + Vector2i(6, 0))
	for x in range(_home.x - 6, _home.x + 7):
		World.set_tile(x, _home.y + 1, IDs.T.STONE)
	_pail = put_machine("Pail", _home, 0) as FishPail
	_pail.stamp(player)
	_pail.fish = 20
	select_empty_slot()
	Game.fair.command(player, Fair.Act.JOIN)
	await wait(0.3)
	await _peaceful()
	await _built()
	await _wins()
	await _caught()
	await _learns()
	await _resets()
	await _plate()
	await _schemes()
	await _faster_and_blocked()
	await _reload()
	_fits()
	_pail.fish = 0
	Game.day_number = _day0
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
	finish()


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _book() -> Dictionary:
	return Game.fair._yards[Game.fair._members[_uid]]


func _feud(rival: int) -> void:
	var y: Dictionary = _book()
	y["phase"] = Fair.Phase.PLAY
	y["target"] = rival
	y["focus"] = 0
	y["ready"] = true
	for key in ["spies", "heists", "heist_told", "wise", "marks"]:
		y.erase(key)


## Новая ночь: лазутчика соседа в ней нет — он в своём сценарии (fair_spy).
func _night(share: float = 0.2) -> void:
	Game.time_of_day = 0.3
	await wait(0.2)
	Game.day_number += 1
	Game.fair._day = Game.day_number
	_book()["spy_day"] = Game.day_number
	UI.hud.clear_notes()
	Game.time_of_day = fposmod(Balance.NIGHT_START + share * (1.0 - Balance.NIGHT_START + Balance.NIGHT_END), 1.0)


## Встать у копилки соседа и навести на неё прицел.
func _at(rival: int) -> FishPail:
	var bank: FishPail = Spy.rival_bank(rival)
	bank.fish = 14
	stand_at_cell(bank.cell + Vector2i(1, 0))
	aim(bank.global_position)
	await wait(0.2)
	return bank


func _kind(bank: FishPail) -> String:
	return String(player._target_at(bank.cell, bank.global_position).get("kind", ""))


func _tap() -> void:
	hold(KEY_E)
	await wait(0.1)
	release(KEY_E)
	await wait(0.1)


## Дождаться начала красной (on) или тёмной паузы замка.
func _until(bank: FishPail, red: bool) -> bool:
	await wait_until(func() -> bool: return bank.locked != red, 5.0)
	var came: bool = await wait_until(func() -> bool: return bank.locked == red, 5.0)
	if red:
		await wait(Balance.HEIST_GRACE + 0.1)
	return came


func _n() -> int:
	return int((Game.fair.heist.runs.get(_uid, {}) as Dictionary).get("n", 0))


func _notes() -> String:
	return " | ".join(PackedStringArray(note_texts()))


# ------------------------------------------------------------------ КОГДА НЕЛЬЗЯ

func _peaceful() -> void:
	await _night()
	var bank: FishPail = await _at(Fair.ANGLER)
	ok("мирному копилка соседа — просто чужая", _kind(bank) == Player.ET_PAIL and not note_has("вылазка"), _notes())
	var before: int = World.machines.size()
	_feud(Fair.ANGLER)
	ok("вражда, а замка ещё нет — вылазки нет", _kind(bank) == Player.ET_PAIL and World.machines.size() == before)
	_book()["phase"] = Fair.Phase.FREE
	_book()["target"] = 0


func _built() -> void:
	Game.time_of_day = 0.3
	var y: Dictionary = _book()
	Fair._offer(y, Fair.ANGLER, Fair.Phase.READY)
	ok("замок ставит только начало вражды", not Game.fair.sites.has_lock(Fair.ANGLER))
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)
	var bank: FishPail = Spy.rival_bank(Fair.ANGLER)
	ok("вражда началась — Снежок запер копилку, Ириска — нет", int(y["phase"]) == Fair.Phase.PLAY
			and Game.fair.sites.has_lock(Fair.ANGLER) and not Game.fair.sites.has_lock(Fair.MERCHANT))
	Game.fair.sites.build_lock(Fair.MERCHANT)
	ok("Ириска тоже умеет", Game.fair.sites.has_lock(Fair.MERCHANT))
	for id in [Fair.ANGLER, Fair.MERCHANT]:
		var blinks: bool = await _until(Spy.rival_bank(id), true) and await _until(Spy.rival_bank(id), false)
		ok("красный замок %d мигает" % id, blinks)
	await _at(Fair.ANGLER)
	ok("днём вылазки нет", _kind(bank) == Player.ET_PAIL)
	stand_at_cell(_home + Vector2i(1, 0))
	bank.fish = 14
	await _night(0.1)
	var told: bool = await wait_until(func() -> bool: return note_has("Ночная вылазка"), 4.0)
	var side: String = "вправо" if bank.cell.x > _home.x else "влево"
	ok("ночью сказано, где копилка соседа", told and note_has(side), _notes())
	await _night(0.1)
	await wait(1.5)
	ok("второй раз за вражду не зовём", not note_has("Ночная вылазка"))


# ------------------------------------------------------------------ ВЫЛАЗКА

func _wins() -> void:
	for rival in [Fair.ANGLER, Fair.MERCHANT]:
		_feud(rival)
		await _night()
		var bank: FishPail = await _at(rival)
		ok("ночью вражды E — снять рыбку · %d" % rival, player.interact_target().get("kind", "") == Player.ET_HEIST
				and player.use_target(bank.global_position).get("kind", "") == Player.ET_HEIST, str(player.interact_target()))
		await _until(bank, true)
		var red_hint: String = UI.hud._hint_for(player.global_position)
		await _until(bank, false)
		var dark_hint: String = UI.hud._hint_for(player.global_position)
		ok("подсказка мигает вместе с замком", red_hint == HUD.HINT_HEIST_RED and dark_hint == HUD.HINT_HEIST, "%s / %s" % [red_hint, dark_hint])
		await _tap()
		ok("первое нажатие засчитано", _n() == 1 and note_has("1 из 3"), _notes())
		await _tap()
		ok("одна тёмная пауза — одно нажатие", _n() == 1 and note_has("Подожди, пока замок"), "%d · %s" % [_n(), _notes()])
		await _until(bank, false)
		await _tap()
		ok("второе", _n() == 2)
		await _until(bank, false)
		bank.fish = 14
		Game.fish_in_scenario = true
		var purse: int = Game.shift_fish
		var score: Array = _book()["cash"].duplicate()
		await _tap()
		var got: int = Game.shift_fish - purse
		Game.fish_in_scenario = false
		ok("третье — рыбки героя", got == Balance.HEIST_FISH and bank.fish <= 14 - Balance.HEIST_FISH + 1
				and _book()["heists"] == [1, 0] and note_has("удалась"), "%d · %d · %s" % [got, bank.fish, _notes()])
		ok("очков ярмарки за это нет", _book()["cash"] == score)
		ok("второй вылазки за ночь нет", _kind(bank) == Player.ET_PAIL)


func _caught() -> void:
	_feud(Fair.ANGLER)
	_pail.fish = 20
	await _night()
	var bank: FishPail = await _at(Fair.ANGLER)
	await _until(bank, true)
	bank.fish = 10
	await _tap()
	ok("нажал при красном — тревога, рыбка соседу", _pail.fish == 20 - Balance.HEIST_FINE and bank.fish >= 10 + Balance.HEIST_FINE
			and _book()["heists"] == [0, 1] and note_has("заметили"), "%d · %d · %s" % [_pail.fish, bank.fish, _notes()])
	ok("и этой ночью всё", _kind(bank) == Player.ET_PAIL)
	_pail.fish = 2
	await _night()
	bank = await _at(Fair.ANGLER)
	await _until(bank, true)
	await _tap()
	ok("рыбок в обрез — тревога даром", _pail.fish == 2 and note_has("Приходи следующей ночью"), _notes())
	_pail.fish = 20
	# Луч только что вспыхнул: нажатие, которое опоздало по сети, — ещё не тревога.
	await _night()
	bank = await _at(Fair.ANGLER)
	await wait_until(func() -> bool: return not bank.locked, 5.0)
	await wait_until(func() -> bool: return bank.locked, 5.0)
	Game.fair.heist.press(player, bank)
	ok("первые доли секунды красного прощаем", _n() == 1 and not note_has("заметили"), _notes())
	# У соседа только на зарплаты: ночь не потрачена.
	await _until(bank, false)
	bank.fish = 3
	await _tap()
	ok("у соседа рыбок в обрез — так и сказано, ночь не потрачена", note_has("только зарплаты") and bank.fish <= 4
			and _kind(bank) == Player.ET_HEIST, _notes())


## Сосед учится: крючков и рыбок больше с каждой удачей, а тревога делает замок проще.
func _learns() -> void:
	_feud(Fair.ANGLER)
	_pail.fish = 20
	for step in Balance.HEIST_WISE + 1:
		var hooks: int = Balance.HEIST_NEED + step
		await _night()
		var bank: FishPail = await _at(Fair.ANGLER)
		var known: bool = Fair.Heist.hooks(_book()) == hooks and Fair.Heist.prize(_book()) == Balance.HEIST_FISH + step
		for i in hooks - 1:
			await _until(bank, false)
			await _tap()
		var before: int = _n()
		bank.fish = 14
		await _until(bank, false)
		Game.fish_in_scenario = true
		var purse: int = Game.shift_fish
		await _tap()
		var got: int = Game.shift_fish - purse
		Game.fish_in_scenario = false
		var last: bool = step == Balance.HEIST_WISE
		ok("крючков %d — рыбок %d" % [hooks, hooks - 1], known and before == hooks - 1 and got == Balance.HEIST_FISH + step,
				"%s · %d · %d · %s" % [known, before, got, _notes()])
		ok("после удачи — %s" % ("значок «Тихие лапы», крючков больше некуда" if last else "сосед поумнел"),
				int(_book()["wise"]) == mini(step + 1, Balance.HEIST_WISE) and note_has("Тихие лапы" if last else "поумнел")
				and (int(_book().get("marks", 0)) == Fair.Heist.Marks.PAWS) == last, _notes())
	await _night()
	var again: FishPail = await _at(Fair.ANGLER)
	await _until(again, true)
	await _tap()
	ok("попался — на замке крючком меньше, значок остался", int(_book()["wise"]) == Balance.HEIST_WISE - 1
			and int(_book()["marks"]) == Fair.Heist.Marks.PAWS, str(_book().get("wise")))


func _resets() -> void:
	_feud(Fair.ANGLER)
	await _night()
	var bank: FishPail = await _at(Fair.ANGLER)
	await _until(bank, false)
	await _tap()
	var one: int = _n()
	stand_at_cell(bank.cell + Vector2i(8, -1))
	await wait(0.2)
	ok("отошёл — начинай заново", one == 1 and _n() == 0)
	await _at(Fair.ANGLER)
	await _until(bank, false)
	await _tap()
	one = _n()
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)
	await wait(0.2)
	ok("помирились — копилка снова просто чужая", one == 1 and _n() == 0 and _kind(bank) == Player.ET_PAIL)


## Ночью вылазки бывает и налёт: его строка стоит на той же плашке и не должна закрыть «замри».
func _plate() -> void:
	_feud(Fair.ANGLER)
	await _night()
	var bank: FishPail = await _at(Fair.ANGLER)
	var touch0: bool = UI.touch_on
	var phase0: int = Game.raid_phase
	var line0: String = UI.hud.raid_line
	for red in [true, false]:
		await _until(bank, red)
		for touch in [false, true]:
			UI.touch_on = touch
			UI.hud._set_hint(UI.hud._hint_for(player.global_position))
			Game.raid_phase = 1
			UI.hud.raid_line = "Налёт с запада, цель — база"
			var plate: String = UI.hud.plate_text()
			var want: String = "замри" if red else "снять рыбку"
			UI.hud._set_hint("")
			var away: String = UI.hud.plate_text()
			Game.raid_phase = phase0
			UI.hud.raid_line = line0
			ok("налёт не закрывает подсказку вылазки, а без неё на месте", plate.contains(want) and away.contains("Налёт"),
					"%s · %s / %s" % ["телефон" if touch else "ПК", plate, away])
	UI.touch_on = touch0
	await wait(0.1)


# ------------------------------------------------------------------ ЗАМОК

func _schemes() -> void:
	for id in [Fair.ANGLER, Fair.MERCHANT]:
		var at: Vector2i = Game.fair.sites.lots[id]
		for part in ["ember", "blinker"]:
			var c: Vector2i = at + Fair.Sites.LOCKS[id][part]
			var m: MachineBase = World.machines[c]
			var was: Array = [m.dir, m.get("color")]
			stand_at_cell(at + Vector2i(1, 0) if id == Fair.MERCHANT else c)
			aim(m.global_position)
			await wait(0.15)
			await _tap()
			var title: String = String(SchemeBook.PAGES[UI.schemes.page]["title"])
			ok("%s замка %d: E открывает тетрадь, постройка не тронута" % [part, id], UI.schemes.visible
					and title == (Fair.Sites.LOCK_SCHEME if part == "ember" else Fair.Sites.BLINK_SCHEME)
					and was == [m.dir, m.get("color")] and m.permanent, title)
			UI.schemes.close()
			await wait(0.1)


func _faster_and_blocked() -> void:
	var sites = Game.fair.sites
	var at: Vector2i = sites.lots[Fair.ANGLER]
	var blinker: BeamBlinker = World.machines[at + Fair.Sites.LOCKS[Fair.ANGLER]["blinker"]]
	var slow: float = blinker.half_ticks()
	sites.grow_pond()
	sites.grow_mail()
	sites.build_lock(Fair.ANGLER)
	ok("Снежок вырос — замок мигает вдвое быстрее", sites.fisher_level() >= 2 and blinker.half_ticks() * 2 == slow,
			"%d · %d" % [sites.fisher_level(), blinker.half_ticks()])
	var market: Vector2i = sites.lots[Fair.MERCHANT]
	for part in ["ember", "blinker"]:
		World.machines[market + Fair.Sites.LOCKS[Fair.MERCHANT][part]].permanent = false
		remove_machine(market + Fair.Sites.LOCKS[Fair.MERCHANT][part])
	var block: Vector2i = market + Fair.Sites.LOCKS[Fair.MERCHANT]["blinker"]
	World.set_tile(block.x, block.y, IDs.T.STONE)
	var count: int = World.machines.size()
	sites.build_lock(Fair.MERCHANT)
	ok("место занято — ничего не ставит и чужого не трогает", World.machines.size() == count and World.get_tile_v(block) == IDs.T.STONE)
	World.set_tile(block.x, block.y, IDs.T.AIR)
	sites.build_lock(Fair.MERCHANT)
	ok("освободилось — поставила", sites.has_lock(Fair.MERCHANT))
	var ember: Ember = World.machines[at + Fair.Sites.LOCKS[Fair.ANGLER]["ember"]]
	var bank: FishPail = World.machines[at]
	ember.coal = 0
	bank.fish = 10
	Workplace.stow(World.machines[at + Fair.Sites.FISHER_STORE], IDs.I.COAL, Balance.MAIL_FUEL)
	sites.upkeep()
	ok("уголь огоньку замка — за рыбку соседа", ember.coal > 0 and bank.fish == 9, "%d · %d" % [ember.coal, bank.fish])
	await wait(0.1)


func _reload() -> void:
	_feud(Fair.ANGLER)
	await _night()
	var bank: FishPail = await _at(Fair.ANGLER)
	await _until(bank, true)
	await _tap()
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("мир с замком загрузился", Save.apply(saved) and Game.fair.sites.has_lock(Fair.ANGLER))
	bank = Spy.rival_bank(Fair.ANGLER)
	ok("счёт и потраченная ночь — на месте", _book().get("heists") == [0, 1] and _kind(bank) == Player.ET_PAIL)
	_pail = World.machines[_home]
	var bad: Dictionary = _book().duplicate(true)
	bad["heists"] = [1]
	ok("кривой счёт в книге не принимаем", Fair._valid(_book()) and not Fair._valid(bad))


# ------------------------------------------------------------------ СЛОВА

func _fits() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var said: Array = [Tr.word("Тише! Подожди, пока замок загорится и снова погаснет."),
				Tr.pack("Есть! %d из %d. Замок загорится — замри и жди темноты.", [2, 3])]
		for who in ["Снежок", "Ириска"]:
			for line in LINES:
				said.append(Tr.pack(line, [Tr.word(who), 128]))
			said.append(Tr.pack("Вылазка удалась! Из копилки соседа · %s — тебе %s.", [Tr.word(who), FishPail.fishes_word(2)]))
			said.append(Tr.pack("Мяу! Замок горел, и тебя заметили · %s. Из твоей копилки ушло: %s.", [Tr.word(who), FishPail.fishes_word(1)]))
			said.append(Tr.pack("Мяу! Замок горел, и тебя заметили · %s. Приходи следующей ночью.", [Tr.word(who)]))
			said.append(Tr.pack("Сосед поумнел: теперь на замке крючков — %d, зато и рыбок — %d.", [5, 4]))
			said.append(Tr.pack("В копилке соседа только зарплаты · %s. Загляни позже.", [Tr.word(who)]))
		for one in said:
			var shown: String = Tr.shown(one)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
		for key in [HUD.HINT_HEIST, HUD.HINT_HEIST_RED, "Твои вылазки · удалось %d · попался %d.",
				"А ты ночью сходи к копилке соседа и снимай рыбок, пока красный замок погас. По разу на тёмную паузу — и рыбки твои.",
				"Крючков на замке соседа — %d, рыбок за вылазку — %d. Удача прибавляет, тревога убавляет."]:
			if lang != "ru" and has_cyrillic(Tr.s(key)):
				bad.append("%s: %s" % [lang, key])
	Tr.set_language(language, false)
	ok("строки о вылазке переведены и влезают в ленту на шести языках", bad.is_empty(), " | ".join(bad))
