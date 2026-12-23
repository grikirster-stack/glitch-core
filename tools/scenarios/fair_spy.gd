extends ScenarioBase
## Лазутчик соседа (docs/adr/0034-neighbor-rivalry.md, #1516).
##  * мирному, вне вражды, в тихую ночь, при бедной копилке и без ночной опасности не приходит;
##  * идёт вражда — раз за ночь крадётся к копилке, уносит одну рыбку и уносит её соседу;
##  * коснулся, импульс, сторож — пойман: рыбка на месте, сосед откупается из своей копилки;
##  * замок и схема «Копилка под замком» оставляют его ни с чем; глухие стены — не приходит вовсе;
##  * героя не бьёт, ночного бюджета не тратит; мир и сохранение возвращают рыбку;
##  * новые строки переведены и влезают в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const Spy = preload("res://scripts/world/fair_spy.gd")
const FLOOR_W: int = 46
const BANK: int = 38
const LINES: Array[String] = [
	"Лазутчик соседа крадётся к твоей копилке · %s. Коснись его, пока не скрылся!",
	"Лазутчик скрылся с рыбкой · %s. Поможет красный луч, сторож или сирена.",
	"Замок выручил: лазутчик ушёл ни с чем · %s.",
	"Лазутчик ушёл ни с чем · %s.",
	"Лазутчик пойман · %s. Твои рыбки на месте.",
]

var _o: Vector2i = Vector2i.ZERO
var _uid: int = 0
var _day0: int = 0
var _pail: FishPail


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	_uid = WormPets.uid_of(player)
	_day0 = Game.day_number
	Game.day_number = 12
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 80, 14)
	_clear_yard()
	_away()
	Game.workers_waiting.clear()
	Game.farm.clear()
	await wait(0.3)
	_pail = put_machine("Pail", _o + Vector2i(BANK, 0), 0) as FishPail
	_pail.stamp(player)
	_pail.fish = 20
	await _peaceful()
	Game.fair.command(player, Fair.Act.JOIN)
	await wait(0.3)
	await _quiet()
	await _steals()
	await _touched()
	await _chased()
	await _locked()
	await _walled()
	await _peace_and_save()
	_fits()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _clear_yard() -> void:
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR if y <= _o.y else IDs.T.STONE)
			World.set_fluid(Vector2i(x, y), 0)


## Герой у правого края площадки: до копилки семь клеток, до лазутчика — далеко.
func _away() -> void:
	stand_at_cell(_o + Vector2i(FLOOR_W + 1, 0))


func _book() -> Dictionary:
	return Game.fair._yards[Game.fair._members[_uid]]


func _feud(rival: int = Fair.ANGLER) -> void:
	var y: Dictionary = _book()
	y["phase"] = Fair.Phase.PLAY
	y["target"] = rival
	y["focus"] = 0
	y["ready"] = true
	y.erase("spies")


func _spies() -> Array:
	return get_tree().get_nodes_in_group("phantom").filter(func(p) -> bool: return p.alive and p.spy > 0)


func _shadow() -> Phantom:
	var all: Array = _spies()
	return all[0] if not all.is_empty() else null


## Новая ночь: день сменился, часы — в той части ночи, когда лазутчик выходит.
func _night(share: float = 0.2) -> void:
	Game.time_of_day = 0.3
	await wait(0.3)
	Game.day_number += 1
	Game.fair._day = Game.day_number   # смену ярмарка здесь не закрывает: раунд не нужен
	_away()
	UI.hud.clear_notes()
	Game.time_of_day = fposmod(Balance.NIGHT_START + share * (1.0 - Balance.NIGHT_START + Balance.NIGHT_END), 1.0)


func _comes(sec: float = 3.0) -> bool:
	return await wait_until(func() -> bool: return not _spies().is_empty(), sec)


func _gone(sec: float = 25.0) -> bool:
	return await wait_until(func() -> bool: return _spies().is_empty() and Game.fair.spy.jobs.is_empty(), sec)


func _notes() -> String:
	return " | ".join(PackedStringArray(note_texts()))


func _score() -> Array:
	return _book().get("spies", [0, 0])


# ------------------------------------------------------------------ КОГДА НЕ ПРИХОДИТ

func _peaceful() -> void:
	await _night()
	ok("не участник ярмарки лазутчика не видит", not await _comes())


func _quiet() -> void:
	await _night()
	ok("участник без вражды — тоже", not await _comes())
	_feud()
	await _night(0.02)
	ok("в сумерках рано: первые тени — без лазутчика", not await _comes(2.0))
	Game.time_of_day = 0.3
	_pail.fish = 2
	await _night()
	ok("бедную копилку не трогает", not await _comes())
	_pail.fish = 20
	var day: int = Game.day_number
	Game.day_number = 0
	await _night()
	ok("первая, тихая ночь — без лазутчика", Threat.quiet_night(1, Game.relay_active) and not await _comes())
	Game.day_number = day


# ------------------------------------------------------------------ ВЫЛАЗКА

func _steals() -> void:
	var home: FishPail = Spy.rival_bank(Fair.ANGLER)
	ok("у Снежка есть своя копилка", home != null)
	if home == null:
		return
	home.fish = 20
	_feud()
	player.invuln = 0.0
	var hp0: float = player.hp
	var budget0: int = Threat.units_alive()
	await _night()
	ok("идёт вражда — лазутчик пришёл", await _comes())
	var p: Phantom = _shadow()
	if p == null:
		return
	var steps: int = absi(World.world_to_cell(p.global_position).x - _pail.cell.x)
	ok("вышел поодаль с земли, под именем соседа, и о нём сказано", steps >= 12 and World.world_to_cell(p.global_position).y == _pail.cell.y and p.display_name == "Снежок"
			and note_has("крадётся к твоей копилке"), "%d клеток · %s" % [steps, _notes()])
	ok("в бюджете ночи и в преследователях его нет", Threat.units_alive() == budget0 and Threat.pursuers_of(player) == 0
			and not p.grudge(5.0, player.global_position))
	var t0: float = now()
	var took: bool = await wait_until(func() -> bool: return _pail.fish < 20, 40.0)
	var spent: float = now() - t0
	ok("унёс одну рыбку, и времени помешать хватало", took and _pail.fish == 19 and p.loot_fish == 1 and spent >= 10.0
			and spent <= 30.0, "%.1f с" % spent)
	ok("о краже сказано", note_has("стащил рыбку"), _notes())
	await wait_until(func() -> bool: return float(Game.fair.spy.jobs[_uid]["t"]) <= 0.1, 20.0)
	var paid: int = _in_a_tick(home, 20, 0.2)
	ok("скрылся — рыбка у Снежка, счёт записан", paid == 1 and await _gone() and _pail.fish == 19 and _score() == [0, 1],
			"%d · %d · %s" % [_pail.fish, paid, str(_score())])
	ok("сказано, чем защититься", note_has("красный луч, сторож или сирена"), _notes())
	ok("героя не ударил", player.hp >= hp0)
	ok("второй раз за ночь не приходит", not await _comes())
	player.invuln = 1.0e9


## Один шаг лазутчика при has рыбках в копилке соседа: сколько в ней прибавилось. Соседи торгуют
## и сами, поэтому считаем в том же такте: за время вылазки в копилку падает и своя выручка.
func _in_a_tick(home: FishPail, has: int, delta: float = 0.0) -> int:
	home.fish = has
	Game.fair.spy.tick(delta)
	return home.fish - has


func _touched() -> void:
	var home: FishPail = Spy.rival_bank(Fair.MERCHANT)
	home.fish = 20
	_pail.fish = 20
	_feud(Fair.MERCHANT)
	await _night()
	await _comes()
	var p: Phantom = _shadow()
	ok("от Ириски — её лазутчик", p != null and p.display_name == "Ириска" and p.spy == Fair.MERCHANT)
	if p == null:
		return
	await wait_until(func() -> bool: return _pail.fish < 20, 40.0)
	ok("рыбка у него в лапах", p.loot_fish == 1 and _pail.fish == 19)
	Game.fish_in_scenario = true
	var purse: int = Game.shift_fish
	stand_at_cell(World.world_to_cell(p.global_position))
	var paid: int = _in_a_tick(home, 20)
	await wait(0.1)
	ok("коснулся с добычей — рыбка снова в копилке, сосед откупился", _score() == [1, 0] and _pail.fish == 20
			and paid == -Balance.SPY_RANSOM and note_has("откупается"), "%d · %d · %s" % [_pail.fish, paid, _notes()])
	var now_purse: int = Game.shift_fish
	Game.fish_in_scenario = false
	ok("выкуп — в кошельке героя", now_purse == purse + Balance.SPY_RANSOM, "%d → %d" % [purse, now_purse])
	ok("убежал и растаял, угля не оставил", await _gone(6.0))
	# Сосед на мели: откупаться нечем, но рыбка всё равно на месте.
	await _night()
	await _comes()
	p = _shadow()
	if p != null:
		stand_at_cell(World.world_to_cell(p.global_position))
	paid = _in_a_tick(home, 0)
	ok("у соседа пусто — пойман без выкупа", await wait_until(func() -> bool: return note_has("Твои рыбки на месте"), 2.0)
			and paid == 0 and _pail.fish == 20, _notes())
	await _gone(6.0)


## Прогнать можно и издалека: импульс, сторож, сирена, клякса — всё, что гонит теней.
func _chased() -> void:
	Spy.rival_bank(Fair.MERCHANT).fish = 20
	var ways: Dictionary = {}
	for way in ["pulse", "slash", "guard", "siren"]:
		_feud(Fair.MERCHANT)
		_pail.fish = 20
		var made: MachineBase = null
		if way == "guard":
			made = put_machine("Guard", _pail.cell + Vector2i(-2, 0), 0)
		await _night()
		if made != null:
			made.set("time_left", 1000.0)
		await _comes()
		var p: Phantom = _shadow()
		if p == null:
			ways[way] = "не пришёл"
			continue
		match way:
			"pulse":
				stand_at_cell(World.world_to_cell(p.global_position) + Vector2i(5, 0))
				player._empulse()
			"slash":
				p.take_damage(10.0, p.global_position + Vector2(30.0, 0.0))
			"guard":
				p.force_flee(Balance.GUARD_FLEE, made.global_position)
			"siren":
				await wait_until(func() -> bool: return _pail.fish < 20, 40.0)
				p.force_flee(Balance.SIREN_TIME, _pail.global_position)
		await wait(0.2)
		ways[way] = "ok" if _score() == [1, 0] and _pail.fish == 20 else "%s, в копилке %d" % [str(_score()), _pail.fish]
		await _gone(8.0)
		if made != null:
			remove_machine(made.cell)
	ok("импульс, взмах, сторож и сирена ловят лазутчика", ways.values().all(func(v) -> bool: return v == "ok"), str(ways))


# ------------------------------------------------------------------ АВТОМАТИКА

func _locked() -> void:
	_feud()
	_pail.fish = 20
	var ember: Ember = put_machine("Ember", _pail.cell + Vector2i(3, 0), 2) as Ember
	ember.add_coal(Balance.EMBER_FUEL_MAX)
	ember.set_color(Beams.R)
	var shut: bool = await wait_until(func() -> bool: return _pail.locked, 3.0)
	await _night()
	var came: bool = await _comes()
	var left: bool = await wait_until(func() -> bool: return note_has("Замок выручил"), 40.0)
	ok("под замком лазутчик уходит ни с чем", shut and came and left and _pail.fish == 20 and _score() == [0, 0],
			"%s %s · %s" % [shut, came, _notes()])
	await _gone()
	remove_machine(ember.cell)
	# Живая схема: датчик врага сам запирает копилку, когда лазутчик рядом, — луч не горит всю ночь.
	var pail_was: Vector2i = _pail.cell
	_pail.fish = 0
	remove_machine(pail_was)
	var page: Dictionary = {}
	for one in SchemeBook.PAGES:
		if String(one["title"]) == "Копилка под замком":
			page = one
	Game.creative = true
	var plan: GhostPlan = GhostPlan.start(page, _o + Vector2i(BANK - 6, 0))
	if plan != null:
		plan.build_all()
	await wait(0.8)
	Game.creative = false
	if is_instance_valid(plan):
		plan.queue_free()
	GhostPlan.active = null
	_pail = null
	for c in World.machines:
		if absi((c as Vector2i).y - _o.y) <= 6 and absi((c as Vector2i).x - _o.x - BANK) < 14 and World.machines[c] is FishPail:
			_pail = World.machines[c]
	ok("схема «Копилка под замком» встала", _pail != null)
	if _pail != null:
		_pail.stamp(player)
		_pail.fish = 20
		_feud()
		await _night()
		var open: bool = not _pail.locked
		came = await _comes()
		left = await wait_until(func() -> bool: return note_has("Замок выручил"), 40.0)
		ok("датчик врага увидел лазутчика и запер копилку", open and came and left and _pail.fish == 20,
				"%s %s · %s" % [open, came, _notes()])
		await _gone()
	for c in World.machines.keys():
		if absi((c as Vector2i).y - _o.y) <= 6 and absi((c as Vector2i).x - _o.x - 23) <= 28:
			if World.machines[c] is FishPail:
				(World.machines[c] as FishPail).fish = 0
			remove_machine(c)
	_clear_yard()
	_pail = put_machine("Pail", pail_was, 0) as FishPail
	_pail.stamp(player)
	_pail.fish = 20


func _walled() -> void:
	_feud()
	var c: Vector2i = _pail.cell
	for dx in range(-3, 4):
		for dy in range(-3, 1):
			if absi(dx) == 3 or dy == -3:
				World.set_tile(c.x + dx, c.y + dy, IDs.T.STONE)
	await _night()
	ok("копилка за глухими стенами — лазутчик не пришёл", not await _comes())
	_clear_yard()


# ------------------------------------------------------------------ МИР И ФАЙЛ

func _peace_and_save() -> void:
	_feud()
	_pail.fish = 20
	await _night()
	await _comes()
	await wait_until(func() -> bool: return _pail.fish < 20, 40.0)
	var raw: Dictionary = Game.fair.save_state()
	ok("в файле — чью рыбку держал лазутчик", raw.get("spy_held", []) == [_uid], str(raw.get("spy_held")))
	var saved: Array = Threat.save_state().get("roster", [])
	ok("в очередь ночи лазутчик не попал", saved.count("shade") <= Threat.roster.count("shade") + Threat.pending.size(), str(saved))
	Game.fair.restore(raw)
	ok("загрузился — рыбка снова в копилке, лазутчика нет", await _gone(4.0) and _pail.fish == 20, "%d" % _pail.fish)
	await wait(1.0)
	ok("и в ту же ночь второй не пришёл", _spies().is_empty() and _pail.fish == 20)
	await _night()
	await _comes()
	await wait_until(func() -> bool: return _pail.fish < 20, 40.0)
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)
	ok("помирились — рыбка вернулась, лазутчик ушёл", await _gone(4.0) and _pail.fish == 20, "%d" % _pail.fish)
	await _night()
	ok("после мира не приходит", not await _comes())


# ------------------------------------------------------------------ СЛОВА

func _fits() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var said: Array = [Tr.word("Лазутчик стащил рыбку! Догони его — он бежит медленнее тебя.")]
		for who in ["Снежок", "Ириска"]:
			for line in LINES:
				said.append(Tr.pack(line, [Tr.word(who)]))
			said.append(Tr.pack("Лазутчик пойман! %s откупается: тебе %s.", [Tr.word(who), FishPail.fishes_word(2)]))
		for one in said:
			var shown: String = Tr.shown(one)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
		for key in ["Лазутчики соседа · поймано %d · ушло с рыбкой %d.",
				"Ночью сосед шлёт лазутчика к копилке. Коснись его — и сосед откупится. Красный луч на копилке его не пустит."]:
			if lang != "ru" and has_cyrillic(Tr.s(key)):
				bad.append("%s: %s" % [lang, key])
	Tr.set_language(language, false)
	ok("строки о лазутчике переведены и влезают в ленту на шести языках", bad.is_empty(), " | ".join(bad))


func _cleanup() -> void:
	if is_instance_valid(_pail):
		_pail.fish = 0
		remove_machine(_pail.cell)
	clear_cells(_o + Vector2i(-3, -6), _o + Vector2i(FLOOR_W + 2, 4))
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.day_number = _day0
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
