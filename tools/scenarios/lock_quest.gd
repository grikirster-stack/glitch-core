extends ScenarioBase
## Задание Звездочёта «собери кодовый замок для обсерватории» и тетрадь схем
## (docs/logic.md, пакет 3). Замок строится в небе рядом с островком звездочёта:
##  * пока логика не открыта (горелки и зеркала в руках не было) — обычный разговор;
##  * открыта и сдать нечего — Звёздочка даёт задание, тетрадь открывается на «Кодовом замке»;
##  * нет двери — подсказка про дверь; дверь открыта огоньком без рычагов — «рычаги ни при
##    чём»; держит один рычаг — «выключатель, а не замок»;
##  * две заслонки «ДА», над каждой огонёк и рычаг, оба включены — замок принят: мигалка,
##    задержки; проверка возвращает рычаги и дверь как были;
##  * тетрадь схем: страницы, «нужно», окно забирает ввод, N открывает и закрывает.

const SG: int = Village.STARGAZER

var _saved: Dictionary = {}
var _b: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	await wait(0.3)
	if World.village_npcs.size() <= SG or not is_instance_valid(World.village_npcs[SG]):
		ok("в мире есть Звёздочка-звездочёт", false)
		finish()
		return
	var hc: Vector2i = World.world_to_cell(World.village_npcs[SG].home)
	_b = Vector2i(hc.x + 6, hc.y - 3)
	_clear_area()
	Game.lock_quest = 0
	Game.village = Village.fresh_state()
	var q: Dictionary = Village.quest(SG, 0)
	player.inv.remove_id(int(q["item"]), player.inv.count_of(int(q["item"])))
	_book()
	# 1. Логика закрыта — обычный разговор.
	var seen: Dictionary = {}
	for id in [IDs.I.BURNER, IDs.I.MIRROR, IDs.I.LEVER]:
		seen[id] = player.inv.seen_items.has(id)
		player.inv.seen_items.erase(id)
	var say: String = Game.village_talk(player, SG)
	ok("логика не открыта — Звёздочка про замок молчит", Game.lock_quest == 0 and not say.contains("кодовый замок"), say)
	player.inv.mark_seen(IDs.I.BURNER)
	# 2. Задание.
	say = Game.village_talk(player, SG)
	ok("логика открыта — задание «кодовый замок»", Game.lock_quest == 1 and say == Game.LOCK_QUEST_OFFER, say)
	UI.toggle_schemes()
	await wait(0.1)
	ok("тетрадь открылась на «Кодовом замке» со звёздочкой", UI.schemes.visible
			and UI.schemes.page == SchemeBook.quest_page() and UI.blocking())
	UI.toggle_schemes()
	ok("N ещё раз — закрыта", not UI.schemes.visible)
	# 3. Нет двери.
	say = Game.village_talk(player, SG)
	ok("нет двери — подсказка про дверь на луче", say == CodeLock.hint(CodeLock.NO_DOOR), say)
	# 4. Дверь, открытая огоньком без рычагов.
	var door: Vector2i = _b + Vector2i(6, 0)
	World.set_tile(door.x, door.y, IDs.T.LIGHT_DOOR)
	World.set_tile(door.x, door.y - 1, IDs.T.LIGHT_DOOR)
	var e0: Ember = _put("Ember", _b, 0) as Ember
	e0.add_coal(4)
	var opened: bool = await wait_until(func() -> bool: return World.get_tile(door.x, door.y) == IDs.T.LIGHT_DOOR_OPEN, 1.5)
	say = Game.village_talk(player, SG)
	ok("дверь открыта, рычагов нет — «рычаги ни при чём»", opened and say == CodeLock.hint(CodeLock.NO_KEYS), say)
	# 5. Один рычаг.
	var l0: Lever = _put("Lever", _b + Vector2i(2, 0), 0) as Lever
	l0.set_on(true)
	await _settle()
	say = Game.village_talk(player, SG)
	ok("держит один рычаг — «выключатель, а не замок»", say == CodeLock.hint(CodeLock.ONE_KEY), say)
	_remove(_b + Vector2i(2, 0))
	# 6. Настоящий замок: две заслонки «ДА», над каждой огонёк и рычаг.
	var levers: Array = []
	for x in [2, 4]:
		var s: Shutter = _put("Shutter", _b + Vector2i(x, 0), 0) as Shutter
		s.set_mode(Shutter.MODE_YES)
		var ce: Ember = _put("Ember", _b + Vector2i(x, -3), 1) as Ember
		ce.add_coal(4)
		ce.set_color(Beams.G)
		var lv: Lever = _put("Lever", _b + Vector2i(x, -2), 0) as Lever
		levers.append(lv)
	await _settle()
	await _settle()
	ok("рычаги выключены — замок заперт", World.get_tile(door.x, door.y) == IDs.T.LIGHT_DOOR,
			"тайл %d" % World.get_tile(door.x, door.y))
	(levers[0] as Lever).set_on(true)
	await _settle()
	await _settle()
	ok("один рычаг из двух — всё ещё заперт", World.get_tile(door.x, door.y) == IDs.T.LIGHT_DOOR)
	say = Game.village_talk(player, SG)
	ok("дверь закрыта — «набери свой код»", say == CodeLock.hint(CodeLock.CLOSED) and Game.lock_quest == 1, say)
	(levers[1] as Lever).set_on(true)
	opened = await wait_until(func() -> bool: return World.get_tile(door.x, door.y) == IDs.T.LIGHT_DOOR_OPEN, 1.5)
	ok("оба рычага — дверь открыта", opened)
	var bl0: int = player.inv.count_of(IDs.I.BLINKER)
	var dl0: int = player.inv.count_of(IDs.I.DELAY)
	var nr0: int = player.inv.count_of(IDs.I.NEURON)
	var chip_recipe: Dictionary = DB.find_recipe_for(IDs.I.NEURON)
	ok("рецепт чипа «Нейрон» до награды не виден", not chip_recipe.is_empty() and not DB.recipe_unlocked(chip_recipe, player))
	var res: Dictionary = CodeLock.check(hc)
	ok("проверка: два рычага-ключа", bool(res["ok"]) and int(res["keys"]) == 2, str(res))
	say = Game.village_talk(player, SG)
	ok("Звёздочка приняла замок", Game.lock_quest == 2 and say.begins_with("Замок работает"), say)
	ok("награда — мигалка, четыре задержки и чип «Нейрон»", player.inv.count_of(IDs.I.BLINKER) == bl0 + 1
			and player.inv.count_of(IDs.I.DELAY) == dl0 + 4 and player.inv.count_of(IDs.I.NEURON) == nr0 + 1)
	ok("чип побывал в руках — рецепт нейрона открыт", DB.recipe_unlocked(chip_recipe, player))
	await _settle()
	ok("проверка вернула рычаги и дверь как были", (levers[0] as Lever).on and (levers[1] as Lever).on
			and World.get_tile(door.x, door.y) == IDs.T.LIGHT_DOOR_OPEN)
	say = Game.village_talk(player, SG)
	ok("задание сдано — дальше обычный разговор", not say.begins_with("Замок работает") and Game.lock_quest == 2, say)
	# Уборка.
	for id in seen.keys():
		if bool(seen[id]):
			player.inv.seen_items[id] = true
	for m in World.machines.values().duplicate():
		if is_instance_valid(m) and _in_area(m.cell):
			_remove(m.cell)
	_restore_area()
	Game.lock_quest = 0
	Game.village = Village.fresh_state()
	await _settle()
	finish()


func _book() -> void:
	ok("в тетради восемь схем и больше", SchemeBook.PAGES.size() >= 8, "%d" % SchemeBook.PAGES.size())
	var nd: Dictionary = SchemeBook.need(SchemeBook.quest_page())
	ok("«Кодовый замок»: два рычага, две заслонки, три огонька, дверь", int(nd.get(IDs.I.LEVER, 0)) == 2
			and int(nd.get(IDs.I.SHUTTER, 0)) == 2 and int(nd.get(IDs.I.EMBER, 0)) == 3
			and int(nd.get(IDs.I.LIGHT_DOOR, 0)) >= 1, str(nd))
	var miss: Array = []
	for i in SchemeBook.PAGES.size():
		for id in SchemeBook.need(i).keys():
			if DB.find_recipe_for(int(id)).is_empty():
				miss.append(DB.item_name(int(id)))
	ok("всё, что нужно по схемам, делается руками", miss.is_empty(), str(miss))


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _in_area(c: Vector2i) -> bool:
	return c.x >= _b.x - 1 and c.x <= _b.x + 8 and c.y >= _b.y - 5 and c.y <= _b.y + 1


func _clear_area() -> void:
	_saved.clear()
	for y in range(_b.y - 5, _b.y + 2):
		for x in range(_b.x - 1, _b.x + 9):
			if not World.in_bounds(x, y):
				continue
			_saved[Vector2i(x, y)] = World.get_tile(x, y)
			var m = World.machines.get(Vector2i(x, y))
			if m != null:
				_remove(Vector2i(x, y))
			World.set_tile(x, y, IDs.T.AIR)


func _restore_area() -> void:
	for c in _saved.keys():
		World.set_tile(c.x, c.y, int(_saved[c]))


func _put(kind: String, c: Vector2i, d: int) -> MachineBase:
	if World.machines.has(c):
		_remove(c)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	if not MachineBase.place_machine(kind, c):
		ok("поставлено: %s в %s" % [kind, c], false)
		return null
	var m: MachineBase = World.machines[c]
	m.dir = d
	m._on_turned()
	return m


func _remove(c: Vector2i) -> void:
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m):
		return
	World.machines.erase(c)
	if m.get_parent() != null:
		m.get_parent().remove_child(m)
	m.queue_free()
	World.beams.note_machines()


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.15)
