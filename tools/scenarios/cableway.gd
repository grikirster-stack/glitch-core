extends ScenarioBase
## Канатка (docs/ski.md, пакет 2). Площадка в небе: каменный пол, три опоры — A и B на
## полу, C над B на 10 клеток (лифт) с полочкой сбоку. Всё ставит и жмёт герой клавишами:
##  * рецепты опоры, троса и гондолы — видны с железным слитком;
##  * опора без троса — канат не натягивается; с тросом — сам к ближайшей опоре;
##  * E с тросом по опоре — канат к ближайшей (лифт B — C);
##  * гондола вешается ПКМ у опоры; E — сесть: через 2 с едет на дальний конец, по
##    горизонтали и вверх лифтом; E в пути не выпускает; на опоре — выход на полочку;
##  * погиб в гондоле — просыпается дома, а не снова в ней;
##  * E по опоре — позвать гондолу; луч огонька в опору — автоматика без седока;
##  * сохранение: канаты и гондола те же; снятая опора отдаёт тросы, гондола падает предметом.

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(_pick_x(), 22)
	_clear(Rect2i(_o.x - 4, 0, 44, _o.y + 4))
	for x in range(_o.x - 2, _o.x + 30):
		World.set_tile(x, _o.y, IDs.T.STONE)
	# Полочка у верхней опоры лифта.
	for x in range(_o.x + 15, _o.x + 22):
		World.set_tile(x, _o.y - 10, IDs.T.STONE)
	_empty_bag()
	await wait(0.2)
	_recipes()
	await _place_pylons()
	await _ride()
	await _wake_at_home()
	await _call_and_auto()
	await _save_load()
	await _remove_pylon()
	_crash_record()
	clear_input()
	_empty_bag()
	finish()


func _a() -> Vector2i:
	return Vector2i(_o.x + 2, _o.y - 1)


func _b() -> Vector2i:
	return Vector2i(_o.x + 14, _o.y - 1)


func _c() -> Vector2i:
	return Vector2i(_o.x + 14, _o.y - 11)


func _recipes() -> void:
	var miss: Array = []
	for id in [IDs.I.PYLON, IDs.I.CABLE, IDs.I.GONDOLA]:
		if DB.find_recipe_for(id).is_empty():
			miss.append(DB.item_name(id))
	ok("у опоры, троса и гондолы есть рецепт руками", miss.is_empty(), str(miss))
	player.inv.mark_seen(IDs.I.IRON_INGOT)
	ok("с железным слитком рецепты видны", DB.recipe_unlocked(DB.find_recipe_for(IDs.I.PYLON))
			and DB.recipe_unlocked(DB.find_recipe_for(IDs.I.GONDOLA)))


func _place_pylons() -> void:
	var cw: Cableway = World.cableway
	stand_at_cell(_a() + Vector2i(2, 0))
	_give(IDs.I.PYLON, 1)
	await _rmb(_a())
	ok("ПКМ: опора A стоит", World.machines.get(_a()) is Pylon)
	ok("без троса канат не натянут", cw.linked(_a()).is_empty())
	# B — с тросом в рюкзаке: канат сам к A.
	stand_at_cell(_b() + Vector2i(-2, 0))
	_give(IDs.I.PYLON, 1)
	player.inv.add(IDs.I.CABLE, 2)
	await _rmb(_b())
	ok("опора B с тросом в рюкзаке — канат к A натянулся сам", cw.linked(_b()).has(_a()) and cw.linked(_a()).has(_b())
			and player.inv.count_of(IDs.I.CABLE) == 1, "связи B %s, тросов %d" % [str(cw.linked(_b())), player.inv.count_of(IDs.I.CABLE)])
	# Опора, которой некуда встать мачтой, не ставится.
	World.set_tile(_o.x + 8, _o.y - 3, IDs.T.STONE)
	_give(IDs.I.PYLON, 1)
	stand_at_cell(Vector2i(_o.x + 6, _o.y - 1))
	await _rmb(Vector2i(_o.x + 8, _o.y - 1))
	ok("опоре без места под мачту — нельзя", not World.machines.has(Vector2i(_o.x + 8, _o.y - 1)))
	World.set_tile(_o.x + 8, _o.y - 3, IDs.T.AIR)
	# C — над B (лифт): ставим кодом на полочке нет места, E с тросом — канат к ближайшей (B).
	MachineBase.place_machine("Pylon", _c())
	stand_at_cell(_c() + Vector2i(2, 0))
	_give(IDs.I.CABLE, 1)
	aim(World.cell_to_world(_c()))
	await wait(0.2)
	await _press(KEY_E)
	ok("E с тросом по опоре C — канат к ближайшей (B), лифт", cw.linked(_c()).has(_b()) and cw.line_of(_a()).size() == 3,
			"линия %s" % str(cw.line_of(_a())))


func _ride() -> void:
	var cw: Cableway = World.cableway
	stand_at_cell(_a() + Vector2i(1, 0))
	_give(IDs.I.GONDOLA, 1)
	await _rmb(_a())
	var cab: Dictionary = cw.cabin_on_line(_a())
	ok("ПКМ гондолой у опоры — гондола на канате", not cab.is_empty() and cw.cabin_stop(cab) == _a()
			and player.inv.count_of(IDs.I.GONDOLA) == 0)
	_empty_bag()
	# Гондола стоит у опоры, котик — в двух клетках, E пришёлся на опору: садится сразу.
	# Раньше опора отвечала «гондола уже здесь — E у кабинки» (плейтест башни).
	stand_at_cell(_a() + Vector2i(2, 0))
	aim(World.cell_to_world(_a()))
	await wait(0.2)
	await _press(KEY_E)
	ok("E по опоре, у которой стоит гондола, — котик сел", player.riding >= 0,
			"до сиденья %.0f px" % player.global_position.distance_to(cw.seat(cab)))
	await _press(KEY_E)
	ok("и вышел обратно: гондола ещё стоит", player.riding < 0)
	aim(Vector2(-10000, -10000))
	stand_at_cell(_a())
	await wait(0.2)
	await _press(KEY_E)
	ok("E у кабинки — котик сел", player.riding >= 0)
	var hp0: float = player.hp
	player.invuln = 0.0
	var left: bool = await wait_until(func() -> bool: return int(cw.cabin_by_id(player.riding).get("st", 0)) == Cableway.ST_GO, 3.5)
	ok("с седоком гондола сама поехала", left)
	await wait(1.0)
	await _press(KEY_E)
	ok("E в пути не выпускает", player.riding >= 0)
	# Раньше ракета раскрывала крылья прямо в кабинке, и пламя за спиной горело до самого выхода.
	var salutes: int = UI.fireworks.stat_launches
	player.inv.add(IDs.I.ELYTRA, 1)
	player.inv.add(IDs.I.FIREWORK, 1)
	await _press(KEY_F)
	ok("ракета в гондоле — салют, крылья сложены", UI.fireworks.stat_launches == salutes + 1 and not player.gliding,
			"салютов %d, полёт %s" % [UI.fireworks.stat_launches - salutes, player.gliding])
	player.inv.remove_id(IDs.I.ELYTRA, 1)
	# B стоит на полу — остановка по пути (можно выйти), потом едет дальше сама.
	var halted: bool = await wait_until(func() -> bool:
		var c3: Dictionary = cw.cabin_by_id(player.riding)
		return cw.cabin_stop(c3) == _b() and int(c3["st"]) == Cableway.ST_STOP, 4.0)
	ok("по пути — остановка у опоры на площадке (B)", halted, "гондола %s" % str(cw.cabin_by_id(player.riding)))
	var up: bool = await wait_until(func() -> bool:
		return cw.cabin_stop(cw.cabin_by_id(player.riding)) == _c() and int(cw.cabin_by_id(player.riding)["st"]) == Cableway.ST_STOP, 9.0)
	ok("доехала по канату и лифтом вверх до опоры C", up, "гондола %s" % str(cw.cabin_by_id(player.riding)))
	ok("котик ехал в кабинке (рядом с сиденьем)", player.global_position.distance_to(cw.seat(cw.cabin_by_id(player.riding))) < 2.0)
	await _press(KEY_E)
	await wait(0.6)
	ok("E на опоре — вышел на полочку", player.riding < 0 and player.on_ground
			and absf(player.foot_point().y - float((_o.y - 10) * World.TILE)) < 1.5,
			"ступни %.1f, полочка %d" % [player.foot_point().y, (_o.y - 10) * World.TILE])
	ok("без урона", player.hp >= hp0 - 0.01)
	# Шагнул с полочки в шахту, где стоит гондола, — оказался в ней, а не пролетел сквозь
	# кабинку на дно (плейтест, декабрь 2026: наверху она стоит вровень с полом).
	var top: Dictionary = cw.cabin_on_line(_c())
	await wait(Player.RIDE_CATCH_AFTER + 0.2)
	player.global_position = cw.seat(top) + Vector2(0.0, -8.0)
	player.vel = Vector2(0.0, Player.RIDE_CATCH_FALL + 20.0)
	player.on_ground = false
	var caught: bool = await wait_until(func() -> bool: return player.riding >= 0, 1.0)
	ok("шагнул в шахту, где стоит гондола, — оказался в ней, а не пролетел насквозь", caught and cw.cabin_stop(top) == _c()
			and player.hp >= hp0 - 0.01, "в гондоле %d" % player.riding)
	await _press(KEY_E)
	await wait(0.6)
	ok("и вышел обратно на полочку", player.riding < 0 and player.on_ground
			and absf(player.foot_point().y - float((_o.y - 10) * World.TILE)) < 1.5, "ступни %.1f" % player.foot_point().y)
	player.invuln = 1.0e9


## Погибший в гондоле больше не седок: раньше первый же кадр после возрождения возвращал его в неё.
func _wake_at_home() -> void:
	player._ride_board(World.cableway.cabin_on_line(_c()))
	await wait(0.1)
	ok("перед гибелью котик в гондоле", player.riding >= 0)
	player.invuln = 0.0
	player.damage(1.0e6, Vector2.ZERO, "fall")
	await wait_until(func() -> bool: return not player.dead, Balance.RESPAWN_DELAY + 2.0)
	await wait(0.3)
	var home: float = player.global_position.distance_to(Game.respawn_point())
	ok("погиб в гондоле — проснулся дома, а не снова в ней", player.riding < 0 and home < 2.0 * World.TILE,
			"в гондоле %d, до дома %.0f px" % [player.riding, home])
	player.invuln = 1.0e9


func _call_and_auto() -> void:
	var cw: Cableway = World.cableway
	stand_at_cell(_a() + Vector2i(2, 0))
	_empty_bag()
	aim(World.cell_to_world(_a()))
	await wait(0.2)
	await _press(KEY_E)
	var came: bool = await wait_until(func() -> bool:
		var c2: Dictionary = cw.cabin_on_line(_a())
		return cw.cabin_stop(c2) == _a() and int(c2["st"]) == Cableway.ST_STOP, 9.0)
	ok("E по опоре — гондола приехала на зов", came)
	ok("пустая гондола без луча стоит", await _stays(2.5))
	# Луч огонька в опору B — автоматика: едет сама, без седока.
	var ember_c: Vector2i = _b() + Vector2i(-3, 0)
	MachineBase.place_machine("Ember", ember_c)
	var em: Ember = World.machines.get(ember_c) as Ember
	em.dir = 0
	em._on_turned()
	em.add_coal(2)
	World.beams.mark_dirty()
	await wait(0.2)
	ok("луч бьёт в опору — она горит", (World.machines.get(_b()) as Pylon).lit)
	var d0: int = cw.departures
	var auto: bool = await wait_until(func() -> bool: return cw.departures > d0, 4.0)
	ok("автоматика: пустая гондола поехала сама", auto)
	var back: bool = await wait_until(func() -> bool: return cw.departures >= d0 + 2, 14.0)
	ok("и вернулась обратно — ходит туда-сюда", back, "отправлений %d" % (cw.departures - d0))
	em.queue_free()
	World.machines.erase(ember_c)
	World.beams.note_machines()
	World.beams.mark_dirty()
	await wait(0.2)
	ok("луч погас — опора не горит", not (World.machines.get(_b()) as Pylon).lit)
	await wait_until(func() -> bool: return int(cw.cabin_on_line(_a())["st"]) == Cableway.ST_STOP, 10.0)
	ok("без луча доехала и стоит", await _stays(3.0))


func _save_load() -> void:
	var cw: Cableway = World.cableway
	var before: Dictionary = cw.state_dict()
	ok("сохранение", Save.save_game("cable_test"))
	cw.reset()
	ok("загрузка", Save.load_game("cable_test"))
	var after: Dictionary = World.cableway.state_dict()
	ok("после загрузки — те же канаты и гондола", (after["l"] as Array).size() == 2 and (after["c"] as Array).size() == 1
			and str(after["l"]) == str(before["l"]), "%s / %s" % [str(after), str(before)])
	Save.remove("cable_test")


func _remove_pylon() -> void:
	var cw: Cableway = World.cableway
	var cab: Dictionary = cw.cabin_on_line(_a())
	if not cab.is_empty() and cw.cabin_stop(cab) != _b():
		cw.call_to(_b())
		await wait_until(func() -> bool: return cw.cabin_stop(cw.cabin_on_line(_a())) == _b(), 8.0)
	stand_at_cell(_b() + Vector2i(-2, 0))
	_empty_bag()
	var items0: int = _items_of(IDs.I.CABLE) + _items_of(IDs.I.GONDOLA)
	aim(World.cell_to_world(_b()))
	await wait(0.2)
	await _press(KEY_X)
	await wait(0.3)
	ok("X — опора B снята", not World.machines.has(_b()))
	ok("её канаты сняты, гондола упала предметом", cw.links.is_empty() and cw.cabins.is_empty(),
			"связи %s, гондол %d" % [str(cw.links), cw.cabins.size()])
	var got: int = _items_of(IDs.I.CABLE) + _items_of(IDs.I.GONDOLA) + player.inv.count_of(IDs.I.CABLE) \
			+ player.inv.count_of(IDs.I.GONDOLA) - items0
	ok("тросы и гондола вернулись (2 троса + гондола)", got >= 3, "вернулось %d" % got)


## Табло: разбился в полёте — заезд «БУМ!» всё равно записан (рюкзак уже в могилке,
## санок в руке нет — раньше такой заезд терялся).
func _crash_record() -> void:
	var cw: Cableway = World.cableway
	_empty_bag()
	player._jr_from = player.global_position - Vector2(20.0 * float(World.TILE), 0.0)
	player._jr_air = 1.2
	player.dead = true
	player._tick_ski_records(1.0 / 60.0)
	player.dead = false
	var last: Array = cw.rec_last
	ok("разбился с трамплина — на табло «БУМ!» с ником и метрами", String(last[0]) == "jump" and bool(last[3])
			and absf(float(last[1]) - 20.0) < 0.2, str(last))


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Площадка в небе: 40 клеток, где земля ниже всего.
func _pick_x() -> int:
	var best: int = 20
	var best_row: int = -1
	for x0 in range(10, World.W - 50, 8):
		var top: int = World.H
		for x in range(x0, x0 + 40):
			top = mini(top, int(World.surface[x]))
		if top > best_row:
			best_row = top
			best = x0
	return best + 2


func _clear(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			World.set_tile(x, y, IDs.T.AIR)


func _empty_bag() -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.selected = 0


func _give(id: int, n: int) -> void:
	_empty_bag()
	player.inv.slots[0] = ItemStack.new(id, n)
	player.inv.selected = 0


func _rmb(c: Vector2i) -> void:
	aim(World.cell_to_world(c))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.12)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)


func _press(code: int) -> void:
	hold(code)
	await wait(0.12)
	release(code)
	await wait(0.12)


## Гондола линии A не трогается с места secs секунд.
func _stays(secs: float) -> bool:
	var cw: Cableway = World.cableway
	var d0: int = cw.departures
	await wait(secs)
	return cw.departures == d0 and int(cw.cabin_on_line(_a()).get("st", 0)) == Cableway.ST_STOP


func _items_of(id: int) -> int:
	var n: int = 0
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and c.item_id == id and not c.is_queued_for_deletion():
				n += c.count
	return n
