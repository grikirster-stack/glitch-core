extends ScenarioBase
## Снежок растёт третий раз (#1516, ADR-034 «Соперник растёт», ADR-036): вторая удочка и живая световая
## схема «Пруд дышит» на его дворе.
##  * на месте схемы камень — не строит и камень не трогает; убрали — строит, всем строка, в журнале «свет»;
##  * огонёк, датчик «ПУСТО», удочка и дощечка — двор Снежка: забрать и копать нельзя;
##  * рыбы меньше половины — вторая удочка стоит, подросла — ловит; первая ловит всегда;
##  * два приказа датчика за смену — Снежку те же +3 очка за автоматику, что игроку; игроку строки нет;
##  * E у датчика и огонька открывает тетрадь на этой схеме, а режим и цвет чужого не меняет; тап в
##    режиме «строить» — тоже; у своего датчика E по-прежнему меняет режим;
##  * уголь огоньку Снежок покупает из копилки; после загрузки мира схема работает дальше;
##  * подсказка и подпись переведены на шесть языков.

const Fair = preload("res://scripts/world/neighbor_fair.gd")

var _lake: Vector2i = Vector2i.ZERO
var _rod: WorkRod = null
var _sensor: BeamSensor = null
var _ember: Ember = null


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	var sites = Game.fair.sites
	if sites.lots.is_empty():
		finish()
		return
	_lake = sites.lots[Fair.ANGLER]
	ok("до почты схемы нет: сразу её не поставить", not sites.grow_light() and sites.grow_pond() and not sites.grow_light()
			and sites.grow_mail() and sites.fisher_level() == 2)
	_dawn()
	var block: Vector2i = _lake + Fair.Sites.FISHER_EMBER
	World.set_tile(block.x, block.y, IDs.T.STONE)
	var count: int = World.machines.size()
	UI.hud.clear_notes()
	_beaten()
	ok("на месте огонька камень — Снежок не строит и камень не трогает", sites.fisher_level() == 2
			and World.machines.size() == count and World.get_tile_v(block) == IDs.T.STONE
			and World.get_tile_v(_lake + Fair.Sites.FISHER_STEP) == IDs.T.AIR and not note_has("нанял второго рыбака"))
	World.set_tile(block.x, block.y, IDs.T.AIR)
	_beaten()
	_find()
	ok("камень убрали — вторая удочка, датчик «ПУСТО» и огонёк носиком к датчику", sites.fisher_level() == 3 and _rod != null
			and _sensor != null and _ember != null and _sensor.dir == BeamSensor.MODE_LOW and _ember.dir == 0
			and _ember.color == Beams.R and _ember.coal > 0 and _rod.worker > 0)
	if _rod == null or _sensor == null or _ember == null:
		finish()
		return
	ok("участнику сказано, в журнале — «свет»", note_has("нанял второго рыбака") and _board_has("свет"))
	var kept: bool = true
	for m in [_rod, _sensor, _ember]:
		kept = kept and bool(m.permanent) and World.is_protected(m.cell)
	ok("схема и дощечка — двор Снежка: забрать и копать нельзя", kept and World.is_protected(_lake + Fair.Sites.FISHER_STEP)
			and _rod.owner_uid == Fair.Sites.FISHER_UID and _sensor.placed_by == Fair.Sites.FISHER_UID)
	ok("работник второй удочки — в хозяйстве Снежка, копилка достаёт", _rod.linked_pail() == World.machines.get(_lake))
	await _breathes()
	await _peek()
	_coal()
	await _reload()
	_words()
	UI.hud.clear_notes()
	Game.fair.command(player, Fair.Act.LEAVE)
	player.invuln = 0.0
	finish()


func _find() -> void:
	_rod = World.machines.get(_lake + Fair.Sites.FISHER_ROD2) as WorkRod
	_sensor = World.machines.get(_lake + Fair.Sites.FISHER_SENSOR) as BeamSensor
	_ember = World.machines.get(_lake + Fair.Sites.FISHER_EMBER) as Ember


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)
	Game.time_of_day = 0.3


## Снежок проиграл вражду — растёт на ближайшем рассвете.
func _beaten() -> void:
	Game.fair._yards[Fair.ANGLER]["beaten"] = true
	_dawn()


func _board_has(part: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if (String(row["name"]) + " " + String(row["text"])).contains(part):
				return true
	return false


func _runs() -> int:
	return Fair.light_runs(Game.fair._yards[Fair.ANGLER]["cash"])


## Рыбы стало n — ждём, пока вторая удочка получит (или снимет) приказ «стой».
func _stock(n: float, stop: bool) -> bool:
	var pond: Dictionary = Fishery.body_at(_lake + Fair.Sites.POND)
	return await wait_until(func() -> bool:
		pond["fish"] = n
		return _rod.told_stop() == stop, 6.0)


func _breathes() -> void:
	var first: WorkRod = World.machines.get(_lake + Fair.Sites.ROD)
	await _stock(14.0, false)
	await wait(float(BeamSensor.TRIP_TICKS) / 60.0 + 0.5)
	Game.fair._yards[Fair.ANGLER]["cash"] = [6, 0, 0, 1]
	UI.hud.clear_notes()
	var plain: int = Fair.points([6, 0, 0, 1], 0)
	ok("рыбы меньше половины — вторая удочка ждёт, первая ловит", await _stock(5.0, true) and not first.told_stop())
	var once: int = _runs()
	ok("рыба подросла — рыбак снова ловит", await _stock(13.0, false))
	var cash: Array = Game.fair._yards[Fair.ANGLER]["cash"]
	ok("датчик сработал дважды — Снежку те же очки за автоматику, что игроку", once == 1 and _runs() == Fair.LIGHT_NEED
			and Fair.light_points(cash) == Fair.LIGHT_POINTS and Fair.points(cash, 0) >= plain + Fair.LIGHT_POINTS,
			"раз %d, потом %d, очки %d при %d без света" % [once, _runs(), Fair.points(cash, 0), plain])
	ok("игроку о чужой автоматике ни строки, его счёт не тронут", not note_has("двор работает сам")
			and Fair.light_runs(Game.fair.view(player)["cash"]) == 0)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.1)


func _peek() -> void:
	var page: int = Game.fair.sites.scheme_at(_sensor.cell)
	ok("датчик и огонёк знают свою страницу тетради, удочка и пустая клетка — нет", page >= 0
			and String(SchemeBook.PAGES[page]["title"]) == Fair.Sites.FISHER_SCHEME and Game.fair.sites.scheme_at(_ember.cell) == page
			and Game.fair.sites.scheme_at(_rod.cell) == -1 and Game.fair.sites.scheme_at(_lake) == -1)
	select_empty_slot()
	stand_at_cell(_lake + Fair.Sites.FISHER_STEP - Vector2i(0, 1))
	await wait(0.3)
	for m in [_sensor, _ember]:
		# До огонька над водой с дощечки не дотянуться: к нему герой подплывает.
		if m == _ember:
			stand_at_cell(m.cell)
			await wait(0.2)
		var look: Array = [_sensor.dir, _ember.color, _ember.dir]
		aim(m.global_position)
		await wait(0.1)
		var tg: Dictionary = player.interact_target()
		ok("%s Снежка: E — подсмотреть" % m.kind, tg.get("kind", "") == Player.ET_SCHEME and tg.get("node") == m, str(tg))
		ok("%s Снежка: тап в режиме «строить» — тоже подсмотреть" % m.kind,
				player.use_target(m.global_position).get("kind", "") == Player.ET_SCHEME)
		await _press_e()
		ok("%s Снежка: открыта тетрадь на «Пруд дышит», схема не тронута" % m.kind, UI.schemes.visible and UI.schemes.page == page
				and look == [_sensor.dir, _ember.color, _ember.dir], "страница %d из %d" % [UI.schemes.page, page])
		UI.schemes.close()
		await wait(0.1)
	# Свой датчик рядом — прежний: E меняет режим.
	var own_cell: Vector2i = _lake + Vector2i(15, 0)
	var own: BeamSensor = put_machine("Sensor", own_cell, 0) as BeamSensor
	ok("свой датчик — не чужая схема", own != null and player._target_at(own_cell, own.global_position).get("kind", "") == Player.ET_LOGIC)
	remove_machine(own_cell)
	aim(player.global_position + Vector2(200.0, 0.0))


func _coal() -> void:
	var bank: FishPail = World.machines.get(_lake)
	var store: Chest = World.machines.get(_lake + Fair.Sites.FISHER_STORE)
	Workplace.stow(store, IDs.I.COAL, Balance.MAIL_FUEL)
	_ember.coal = 0
	bank.fish = 10
	Game.fair.sites.upkeep()
	ok("уголь огоньку — за рыбку из копилки Снежка", _ember.coal > 0 and bank.fish == 9, "угля %d, рыбок %d" % [_ember.coal, bank.fish])
	_ember.coal = 0
	bank.fish = 3
	Game.fair.sites.upkeep()
	ok("рыбок в обрез — на уголь не тратит", _ember.coal == 0 and bank.fish == 3)
	_ember.add_coal(4)
	bank.fish = 10


func _reload() -> void:
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("мир со схемой Снежка загрузился", Save.apply(saved) and Game.fair.sites.fisher_level() == 3)
	_find()
	Game.time_of_day = 0.3
	if _rod == null or _sensor == null or _ember == null:
		ok("постройки схемы на месте после загрузки", false)
		return
	ok("после загрузки датчик и огонёк те же", _sensor.dir == BeamSensor.MODE_LOW and _ember.dir == 0
			and _sensor.placed_by == Fair.Sites.FISHER_UID and _sensor.permanent and _ember.permanent)
	ok("и вторая удочка снова слушается датчика", await _stock(13.0, false) and await _stock(4.0, true))
	var count: int = World.machines.size()
	_beaten()
	ok("дальше Снежок не растёт", World.machines.size() == count and Game.fair.sites.fisher_level() == 3)


func _words() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var hint: String = tr(HUD.HINT_SCHEME) % tr(Fair.Sites.FISHER_SCHEME)
		for line in [hint, Tr.s(" (бот, рыбак, почта, свет)"), Tr.shown(Tr.word(Fair.FISHER_GROWS[2]))]:
			if (lang != "ru" and has_cyrillic(line)) or line.contains("%s"):
				bad.append("%s: %s" % [lang, line])
		if not fits_feed(Tr.shown(Tr.word(Fair.FISHER_GROWS[2]))):
			bad.append("%s: не влезает" % lang)
	Tr.set_language(language, false)
	ok("строки переведены и влезают на шести языках", bad.is_empty(), " | ".join(bad))
