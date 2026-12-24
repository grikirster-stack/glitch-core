extends ScenarioBase
## Ириска растёт второй раз (#1516, ADR-034 «Соперник растёт», ADR-036): «Заводная пекарня» на её дворе.
##  * до сада пекарню не построить; на её месте камень — не строит и камень не трогает; убрали — строит,
##    участнику строка, в журнале «пекарня»;
##  * сундук, пульт, печка, ящик заказа, датчик, мигалка и огонёк — двор Ириски: забрать нельзя;
##  * пирогов в ящике мало — луч пускает котика, он несёт плоды в печку, пироги ложатся в ящик, набрались —
##    луч гаснет; прилавок видит пироги в ящике;
##  * два рейса котика за смену — Ириске те же +3 очка за автоматику, что игроку; игроку строки нет;
##  * E у любой постройки схемы открывает тетрадь на «Заводной пекарне»; ленту, заказ и режимы не меняют
##    ни E, ни команда клиента, ни призрак схемы, наложенный на её двор; свой пульт — как прежде;
##  * на рассвете: лишние плоды — в пекарню, мука, яйца и уголь — за рыбок из копилки; рыбок в обрез —
##    не покупает; после загрузки мира пекарня работает; дальше Ириска не растёт;
##  * строки переведены на шесть языков и влезают в ленту.

const Fair = preload("res://scripts/world/neighbor_fair.gd")

var _market: Vector2i = Vector2i.ZERO
## Постройки пекарни: имя в FairYards.BAKERY → узел.
var _parts: Dictionary = {}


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
	_market = sites.lots[Fair.MERCHANT]
	ok("до сада пекарню не построить", not sites.grow_bakery() and sites.shop_level() == 0 and sites.grow_shop()
			and sites.shop_level() == 1)
	_dawn()
	var block: Vector2i = _market + Fair.Sites.BAKERY["sensor"]
	World.set_tile(block.x, block.y, IDs.T.STONE)
	var count: int = World.machines.size()
	UI.hud.clear_notes()
	_beaten()
	ok("на месте датчика камень — Ириска не строит и камень не трогает", sites.shop_level() == 1
			and World.machines.size() == count and World.get_tile_v(block) == IDs.T.STONE and not note_has("завела пекарню"))
	World.set_tile(block.x, block.y, IDs.T.AIR)
	_beaten()
	ok("камень убрали — пекарня встала", sites.shop_level() == 2 and _find())
	if _parts.is_empty():
		finish()
		return
	ok("участнику сказано, в журнале — «пекарня»", note_has("завела пекарню") and _board_has("пекарня"))
	var kept: bool = true
	for m in _parts.values():
		kept = kept and bool(m.permanent) and World.is_protected(m.cell) and m.placed_by == Fair.Sites.TRADER_UID
	ok("все семь построек — двор Ириски: забрать нельзя", kept and _parts.size() == 7)
	await _bakes()
	await _peek()
	_supplies()
	await _reload()
	_words()
	UI.hud.clear_notes()
	Game.fair.depart(player)
	player.invuln = 0.0
	finish()


func _find() -> bool:
	_parts = {}
	for part in Fair.Sites.BAKERY:
		var m = World.machines.get(_market + Fair.Sites.BAKERY[part])
		if m == null or not is_instance_valid(m):
			_parts = {}
			return false
		_parts[part] = m
	return true


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)
	Game.time_of_day = 0.3


## Ириска проиграла вражду — растёт на ближайшем рассвете.
func _beaten() -> void:
	Game.fair._yards[Fair.MERCHANT]["beaten"] = true
	_dawn()


func _board_has(part: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if (String(row["name"]) + " " + String(row["text"])).contains(part):
				return true
	return false


func _pie() -> int:
	return Oven.item_of(_parts["oven"].bake)


func _pies() -> int:
	return _parts["box"].have(_pie())


func _empty(boxes: Array) -> void:
	for box in boxes:
		for i in box.slots.size():
			box.slots[i] = ItemStack.new()


## Пекарня с припасами на число пирогов заказа; ящик пуст.
func _stock() -> void:
	var console: ClockworkConsole = _parts["console"]
	var chest: Chest = _parts["chest"]
	_empty([_parts["box"], chest])
	Workplace.stow(chest, console.want_id, Fair.Sites.BAKERY_FRUIT)
	_parts["oven"].stock = {IDs.I.FLOUR: 4, IDs.I.EGG: 4, IDs.I.COAL: 4}
	_parts["ember"].coal = 4


func _bakes() -> void:
	_stock()
	Game.fair._yards[Fair.MERCHANT]["cash"] = [0, 5, 0, 2]
	UI.hud.clear_notes()
	var oven: Oven = _parts["oven"]
	var made: int = oven.made
	var console: ClockworkConsole = _parts["console"]
	ok("в ящике пусто — луч завёл котика", await wait_until(func() -> bool: return console.beam_runs > 0, 8.0), _state())
	var full: bool = await wait_until(func() -> bool: return _pies() >= Fair.Sites.BAKERY_PIES, 60.0)
	ok("котик отнёс плоды в печку, четыре пирога легли в ящик", full and oven.made - made == Fair.Sites.BAKERY_PIES, _state())
	var dark: bool = await wait_until(func() -> bool: return not _parts["box"].sense_low() and not console.beam_lit(), 6.0)
	await wait(2.5)
	ok("заказ набран — датчик погас, луч до пульта не доходит", dark and not console.beam_lit(), _state())
	var cash: Array = Game.fair._yards[Fair.MERCHANT]["cash"]
	# Пока котик работал, прилавок торговал: сравниваем ту же книгу без рейсов.
	var plain: int = Fair.points(cash.slice(0, 4), 1)
	ok("два рейса по лучу — Ириске те же очки за автоматику, что игроку", Fair.light_runs(cash) == Fair.LIGHT_NEED
			and Fair.points(cash, 1) == plain + Fair.LIGHT_POINTS, "рейсов %d, очки %d при %d без света" % [
			Fair.light_runs(cash), Fair.points(cash, 1), plain])
	ok("игроку о чужой автоматике ни строки, его счёт не тронут", not note_has("двор работает сам")
			and Fair.light_runs(Game.fair.view(player)["cash"]) == 0)
	var stall: Stall = World.machines[_market + Fair.Sites.SHOP]
	ok("прилавок видит пироги в ящике", stall._stores().has(_parts["box"])
			and Stall.chest_count(_parts["box"], _pie()) >= Fair.Sites.BAKERY_PIES)


func _state() -> String:
	var console: ClockworkConsole = _parts["console"]
	return "пуск %d, состояние %d, причина «%s», клетка %s, печка %s, испечено %d, в ящике %d, датчик %s, луч у пульта %s" % [
			console.beam_runs, console.state, ClockworkConsole.WHY_TEXT[console.why], str(console.where()), str(_parts["oven"].stock),
			_parts["oven"].made, _pies(), str(_parts["sensor"].get("on")), str(console.beam_lit())]


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.1)


## Всё, что чужая лапа могла бы переставить.
func _look() -> Array:
	return [_parts["console"].tape_text(), _parts["console"].want_id, _parts["console"].dir, _parts["box"].want_id,
			_parts["box"].want_n, _parts["sensor"].dir, _parts["blinker"].dir, _parts["ember"].color, _parts["ember"].dir,
			_parts["oven"].bake]


func _peek() -> void:
	var page: int = Game.fair.sites.scheme_at(_parts["console"].cell)
	ok("пекарня знает свою страницу тетради, сундук и пустая клетка — нет", page >= 0
			and String(SchemeBook.PAGES[page]["title"]) == Fair.Sites.BAKERY_SCHEME
			and Game.fair.sites.scheme_at(_parts["chest"].cell) == -1 and Game.fair.sites.scheme_at(_market + Vector2i(-9, 0)) == -1)
	select_empty_slot()
	var pad: MailPad = World.machines.get(_market + Fair.Sites.PAD)
	stand_at_cell(_market + Fair.Sites.PAD)
	var board_close: bool = pad._board_shown()
	stand_at_cell(_market + Vector2i(-9, 0))
	ok("доска заказов Ириски видна только вплотную и пекарню не закрывает", board_close and not pad._board_shown(),
			"заказов %d" % pad.orders.size())
	await wait(0.3)
	var look: Array = _look()
	var wrong: PackedStringArray = []
	for part in ["console", "oven", "box", "sensor", "blinker", "ember"]:
		var m: MachineBase = _parts[part]
		if part == "ember" or part == "blinker":
			player.global_position = m.global_position + Vector2(-20.0, 0.0)
		else:
			stand_at_cell(_market + Vector2i(-9, 0))
		aim(m.global_position)
		await wait(0.1)
		var tg: Dictionary = player.interact_target()
		if tg.get("kind", "") != Player.ET_SCHEME or tg.get("node") != m:
			wrong.append("%s: цель %s" % [part, str(tg.get("kind", "—"))])
			continue
		await _press_e()
		if not UI.schemes.visible or UI.schemes.page != page:
			wrong.append("%s: тетрадь не на той странице" % part)
		UI.schemes.close()
		await wait(0.1)
	ok("E у каждой постройки — тетрадь на «Заводной пекарне»", wrong.is_empty(), " | ".join(wrong))
	ok("E ничего у Ириски не поменяла", _look() == look, str(_look()))
	# Команда окна (так её шлёт клиент) и призрак схемы поверх чужого двора.
	stand_at_cell(_market + Vector2i(-9, 0))
	var idx: int = NetCodec.cell_idx(_parts["console"].cell)
	var ops: InvOps = InvOps.new()
	add_child(ops)
	var res: Dictionary = ops._exec(player, 1, NetCodec.InvOp.NEURON, {"cell": idx, "act": ClockworkConsole.ACT_CLEAR, "arg": 0})
	ok("команда «стереть ленту» чужому пульту — отказ", not bool(res["ok"]) and _look() == look, str(res))
	for part in _parts:
		GhostPlan.configure(_parts[part], 3, 1)
	ops._exec(player, 1, NetCodec.InvOp.SETUP, {"cell": NetCodec.cell_idx(_parts["ember"].cell), "dir": 2, "mode": Beams.R})
	ops.queue_free()
	ok("призрак схемы, наложенный на чужой двор, его не перенастраивает", _look() == look, str(_look()))
	# Свои пульт и печка — прежние.
	var own_cell: Vector2i = _market + Vector2i(-15, 0)
	var own: ClockworkConsole = put_machine("Clockwork", own_cell, 0) as ClockworkConsole
	GhostPlan.configure(own, 1, 0)
	ok("свой пульт — своё окно, и призрак его настраивает", own != null and own.starter() == 0
			and player._target_at(own_cell, own.global_position).get("kind", "") == Player.ET_CONSOLE)
	remove_machine(own_cell)
	aim(player.global_position + Vector2(200.0, 0.0))


func _supplies() -> void:
	var sites = Game.fair.sites
	var bank: FishPail = World.machines.get(_market)
	var store: Chest = World.machines.get(_market + Fair.Sites.STORE)
	var fruit: int = _parts["console"].want_id
	_empty([_parts["chest"], _parts["box"], store])
	Workplace.stow(store, fruit, Fair.Sites.BAKERY_SPARE + 5)
	Workplace.stow(store, IDs.I.COAL, Balance.MAIL_FUEL)
	Workplace.stow(_parts["chest"], _pie(), 2)
	_parts["oven"].stock = {}
	_parts["ember"].coal = 4
	bank.fish = 10
	sites.upkeep()
	ok("лишние плоды — в пекарню, запас лавки цел; пироги из сундука — в ящик", Stall.chest_count(_parts["chest"], fruit) == 5
			and Stall.chest_count(store, fruit) == Fair.Sites.BAKERY_SPARE and _pies() == 2
			and Stall.chest_count(_parts["chest"], _pie()) == 0)
	ok("мешок муки, яиц и угля — за рыбок из копилки Ириски", int(_parts["oven"].stock.get(IDs.I.FLOUR, 0)) == Fair.Sites.BAKERY_BAG
			and int(_parts["oven"].stock.get(IDs.I.EGG, 0)) == Fair.Sites.BAKERY_BAG and bank.fish == 10 - Fair.Sites.BAKERY_BAG_PRICE,
			"рыбок %d, припасы %s" % [bank.fish, str(_parts["oven"].stock)])
	sites.upkeep()
	ok("припасы есть — второй мешок не покупает", bank.fish == 10 - Fair.Sites.BAKERY_BAG_PRICE)
	_parts["ember"].coal = 0
	sites.upkeep()
	ok("уголь огоньку — за рыбку", _parts["ember"].coal > 0 and bank.fish == 9 - Fair.Sites.BAKERY_BAG_PRICE)
	_parts["ember"].coal = 0
	_parts["oven"].stock = {}
	bank.fish = 3
	sites.upkeep()
	ok("рыбок в обрез — на зарплаты: ни мешка, ни угля", bank.fish == 3 and _parts["ember"].coal == 0
			and _parts["oven"].stock.is_empty())
	bank.fish = 10


func _reload() -> void:
	_stock()
	var look: Array = _look()
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("мир с пекарней загрузился", Save.apply(saved) and Game.fair.sites.shop_level() == 2 and _find())
	if _parts.is_empty():
		return
	Game.time_of_day = 0.3
	var kept: bool = true
	for m in _parts.values():
		kept = kept and bool(m.permanent) and m.placed_by == Fair.Sites.TRADER_UID
	ok("после загрузки лента, заказ и режимы те же", _look() == look and kept, str(_look()))
	ok("и пекарня печёт дальше", await wait_until(func() -> bool: return _pies() > 0, 30.0), _state())
	var count: int = World.machines.size()
	_beaten()
	ok("дальше Ириска не растёт", World.machines.size() == count and Game.fair.sites.shop_level() == 2)


func _words() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var grown: String = Tr.shown(Tr.word(Fair.TRADER_GROWS[1]))
		for line in [tr(HUD.HINT_SCHEME) % tr(Fair.Sites.BAKERY_SCHEME), Tr.s(" (бот, торговля, пекарня)"), grown]:
			if (lang != "ru" and has_cyrillic(line)) or line.contains("%s"):
				bad.append("%s: %s" % [lang, line])
		if not fits_feed(grown):
			bad.append("%s: не влезает" % lang)
	Tr.set_language(language, false)
	ok("строки переведены и влезают на шести языках", bad.is_empty(), " | ".join(bad))
