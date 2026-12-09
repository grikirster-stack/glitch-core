extends ScenarioBase
## Хозяйство, этап 9 (docs/workers.md § 3): пенёк лесоруба — брёвна без лап хозяина.
##  * рецепт пенька — с рецептами остальных рабочих мест, после первого расколдованного котика;
##  * пеньку нужен сундук рядом и дерево не дальше LUMBER_REACH клеток: куст, колоски и дерево
##    за краем не в счёт; дерево-опору лианы не рубят;
##  * лесоруб рубит взрослое дерево и сажает на его месте семечко: тот же узел растения —
##    росток, список растений мира не растёт; в сундуке — брёвна, спелые плоды и, бывает,
##    лишнее семечко; счёт за смену — в брёвнах;
##  * деревья растут — лесоруб ждёт и так и говорит; выросло — рубит снова;
##  * бревно заказано в ящике заказа рядом — брёвна идут в ящик, заказ набран — дерево стоит;
##  * ночь застала лесоруба с ношей — брёвна в сундуке, а не пропали;
##  * доска хозяйства, подсказки не длиннее плашки, сохранение и запись сети.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var _tree: Plant = null
var _hidden: Array = []


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	Game.workers_waiting.clear()
	_hide_wild()
	await wait(0.3)
	_recipe()
	_setup()
	await _fell()
	await _regrow()
	await _order()
	await _night()
	_board_and_hints()
	_net_and_save()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = _uid
	return m


func _stump() -> WorkLumber:
	return World.machines.get(Vector2i(_bx + 6, _row)) as WorkLumber


func _chest() -> Chest:
	return World.machines.get(Vector2i(_bx + 5, _row)) as Chest


## Дикие растения у площадки базы в счёт не идут: роща сценария посажена заново.
func _hide_wild() -> void:
	Game._ensure_flora()
	for i in World.plants.size():
		var pl = World.plants[i]
		if is_instance_valid(pl) and bool(pl.alive) and absi(World.world_to_cell(pl.global_position).x - _bx - 8) <= 30:
			pl.alive = false
			_hidden.append(pl)


## Посадить растение вида kind у клетки dx площадки: взрослое (grown) или росток.
func _plant(kind: String, dx: int, grown: bool = true) -> Plant:
	var p: Plant = World.add_planted(kind, _bx + dx, _base, -1.0 if grown else Game.game_time)
	Game._ensure_flora()
	Game.flora[p.index] = 0
	return p


## Росток вырос: время посадки — в прошлое.
func _grow(p: Plant) -> void:
	p.born = Game.game_time - float(Plant.info(p.kind)["grow"]) - 1.0


## Довести ходку до середины (дерево срублено) или до конца (ноша в сундуке).
func _to_mid(stump: WorkLumber) -> void:
	stump._timer = stump._trip * 0.49
	await wait(0.5)


func _to_end(stump: WorkLumber) -> void:
	stump._timer = 0.05
	await wait(0.4)


# ------------------------------------------------------------------ РЕЦЕПТ

func _recipe() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.WORK_LUMBER)
	var seen: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items.erase(IDs.I.WORK_BASKET)
	player.inv.seen_items.erase(IDs.I.WORK_LUMBER)
	ok("рецепт пенька закрыт, пока герой не расколдовал котика", not r.is_empty() and not DB.recipe_unlocked(r, player))
	player.inv.mark_seen(IDs.I.WORK_BASKET)
	ok("с первым расколдованным котиком пенёк открыт: 3 бревна и 2 железных слитка, раздел «Хозяйство»",
			DB.recipe_unlocked(r, player) and int(r["in"].get(IDs.I.LOG, 0)) == 3 and int(r["in"].get(IDs.I.IRON_INGOT, 0)) == 2
			and CraftCats.of(IDs.I.WORK_LUMBER) == CraftCats.FARM, str(r.get("in")))
	ok("у предмета есть описание и шаги «как пользоваться», он ставит постройку «Lumber»",
			ItemNotes.about(IDs.I.WORK_LUMBER) != "" and ItemNotes.has_howto(IDs.I.WORK_LUMBER)
			and MachineBase.machine_item_id("Lumber") == IDs.I.WORK_LUMBER and DB.item_name(IDs.I.WORK_LUMBER) == "Пенёк лесоруба")
	var steps: String = " ".join(ItemNotes.howto(IDs.I.WORK_LUMBER))
	ok("шаги называют досягаемость лесоруба числом из баланса", steps.contains("не дальше %d клеток" % Balance.LUMBER_REACH)
			and not steps.contains("{"), steps)
	player.inv.seen_items = seen


# ------------------------------------------------------------------ ЧТО НУЖНО ПЕНЬКУ

func _setup() -> void:
	var stump: WorkLumber = _place("Lumber", 6) as WorkLumber
	ok("пенёк поставлен: хозяин — герой, работника нет", stump != null and stump.is_owner(player) and stump.worker == 0
			and stump.joins_pool())
	ok("без сундука пенёк говорит, что его надо поставить", stump.setup_problem() == "поставь сундук рядом"
			and stump.work_why() == Workplace.Why.NO_CHEST and stump.logic_hint() == "Пенёк: поставь сундук рядом", stump.logic_hint())
	_place("Chest", 5)
	ok("сундук есть, деревьев нет — «рядом нет деревьев»", stump.setup_problem() == "рядом нет деревьев"
			and stump.logic_hint() == "Пенёк: рядом нет деревьев", stump.logic_hint())
	var bush: Plant = _plant("bush", 3)
	var wheat: Plant = _plant("wheat", 9)
	var far: Plant = _plant("apple", 6 + Balance.LUMBER_REACH + 2)
	ok("куст и колоски — не деревья; яблоня дальше %d клеток — не рядом" % Balance.LUMBER_REACH,
			stump.setup_problem() == "рядом нет деревьев" and not Game.plant_fellable(bush.index)
			and not Game.plant_fellable(wheat.index) and Game.plant_fellable(far.index) and stump._tree() < 0)
	wheat.alive = false
	_tree = _plant("apple", 9)
	ok("взрослая яблоня в трёх клетках — дело есть", stump.setup_problem() == "" and stump.work_why() == Workplace.Why.NONE
			and stump._tree() == _tree.index)
	ok("свободный пенёк ждёт котика-ниндзя (работников у хозяина ещё нет)", stump.logic_hint() == "Пенёк ждёт котика-ниндзя",
			stump.logic_hint())
	# Дерево, которое держит лиану, не рубит и лесоруб.
	_tree.no_chop = true
	var guarded: bool = not Game.plant_fellable(_tree.index) and stump._tree() < 0 and Game.plant_fell(_tree.index).is_empty()
	_tree.no_chop = false
	ok("дерево-опору лианы лесоруб не рубит", guarded)
	# Росток — дерево, но рубить его рано: дело появится, когда вырастет.
	_tree.born = Game.game_time
	ok("росток рубить рано: пеньку всего хватает, а дела пока нет", stump.setup_problem() == ""
			and stump.work_why() == Workplace.Why.NOTHING and Game.plant_fell(_tree.index).is_empty())
	_tree.born = -1.0
	far.alive = false
	bush.alive = false


# ------------------------------------------------------------------ РУБКА

func _fell() -> void:
	var stump: WorkLumber = _stump()
	var chest: Chest = _chest()
	var plants0: int = World.plants.size()
	Game.flora[_tree.index] = 3
	stump.hire(player, 4)
	var who: String = stump.worker_name()
	var went: bool = await wait_until(func() -> bool: return stump.state == Workplace.St.WORK, 4.0)
	ok("лесоруб пошёл к яблоне: дерево — %.0f секунд" % Balance.LUMBER_EVERY, went and stump.trip_cells == Vector2i(3, 0)
			and is_equal_approx(stump._trip, Balance.LUMBER_EVERY), "%s, %.1f с" % [str(stump.trip_cells), stump._trip])
	ok("за работой он говорит, чем занят", stump.state_text() == "рубит дерево" and stump.status_line().contains(who),
			stump.state_text())
	await _to_mid(stump)
	ok("дерево срублено — на его месте росток: тот же узел, список растений не вырос", _tree.alive and not _tree.grown()
			and _tree.born >= 0.0 and World.plants.size() == plants0 and Game.flora[_tree.index] == 0
			and chest_count(chest, IDs.I.LOG) == 0, "рост %.2f, растений %d" % [_tree.growth(), World.plants.size()])
	var spec: Array = World.plant_specs()[_tree.index]
	ok("в списке растений мира (сохранение и сеть) — живой росток с временем посадки", String(spec[0]) == "apple"
			and float(spec[3]) >= 0.0 and bool(spec[4]), str(spec))
	await _to_end(stump)
	var logs: int = int(Plant.info("apple")["logs"])
	var seeds: int = chest_count(chest, IDs.I.SEED_APPLE)
	ok("в сундуке — %d бревна, три спелых яблока и не больше одного лишнего семечка" % logs,
			chest_count(chest, IDs.I.LOG) == logs and chest_count(chest, IDs.I.APPLE) == 3 and seeds >= 0 and seeds <= 1,
			"брёвен %d, яблок %d, семечек %d" % [chest_count(chest, IDs.I.LOG), chest_count(chest, IDs.I.APPLE), seeds])
	ok("счёт за смену — в брёвнах", stump.moved == logs and stump.count_text() == "брёвен за смену %d" % logs, stump.count_text())
	var waits: bool = await wait_until(func() -> bool:
		return stump.state == Workplace.St.IDLE and stump.why == Workplace.Why.NOTHING, 4.0)
	ok("взрослых деревьев больше нет — лесоруб ждёт: «деревья растут»", waits and stump.why_short() == "деревья растут"
			and stump.status_line().contains("деревья ещё растут") and stump.logic_hint().contains("деревья ещё растут"),
			stump.status_line())


func _regrow() -> void:
	var stump: WorkLumber = _stump()
	var chest: Chest = _chest()
	var logs: int = int(Plant.info("apple")["logs"])
	var plants0: int = World.plants.size()
	_grow(_tree)
	var went: bool = await wait_until(func() -> bool: return stump.state == Workplace.St.WORK, 4.0)
	await _to_mid(stump)
	await _to_end(stump)
	ok("росток вырос — лесоруб срубил его снова: брёвен вдвое больше, растений столько же", went
			and chest_count(chest, IDs.I.LOG) == logs * 2 and World.plants.size() == plants0 and not _tree.grown()
			and stump.moved == logs * 2, "брёвен %d" % chest_count(chest, IDs.I.LOG))
	# Дерево срубил герой, пока лесоруб шёл к нему: лесоруб возвращается с пустыми лапами.
	_grow(_tree)
	await wait_until(func() -> bool: return stump.state == Workplace.St.WORK, 4.0)
	Game.chop_plant(player, _tree.index)
	await _to_mid(stump)
	await _to_end(stump)
	ok("дерево успел срубить герой — лесоруб вернулся ни с чем и не считает брёвна, которых не нёс",
			chest_count(chest, IDs.I.LOG) == logs * 2 and stump.moved == logs * 2 and not _tree.alive,
			"брёвен %d, за смену %d" % [chest_count(chest, IDs.I.LOG), stump.moved])
	for e in get_tree().get_nodes_in_group("item"):
		if is_instance_valid(e) and absf(e.global_position.x - _tree.global_position.x) < 40.0:
			e.queue_free()
	_tree = _plant("sakura", 9, false)


# ------------------------------------------------------------------ ЯЩИК ЗАКАЗА

func _order() -> void:
	var stump: WorkLumber = _stump()
	var chest: Chest = _chest()
	var box: OrderBox = _place("OrderBox", 4) as OrderBox
	var logs: int = int(Plant.info("sakura")["logs"])
	box.want_id[0] = IDs.I.LOG
	box.want_n[0] = logs
	var in_chest: int = chest_count(chest, IDs.I.LOG)
	_grow(_tree)
	Game.flora[_tree.index] = 0
	await wait_until(func() -> bool: return stump.state == Workplace.St.WORK, 4.0)
	await _to_mid(stump)
	await _to_end(stump)
	ok("бревно заказано в ящике рядом — брёвна идут в него, а не в сундук", box.have(IDs.I.LOG) == logs
			and chest_count(chest, IDs.I.LOG) == in_chest, "в ящике %d, в сундуке %d" % [box.have(IDs.I.LOG), chest_count(chest, IDs.I.LOG)])
	_grow(_tree)
	var done: bool = await wait_until(func() -> bool:
		return stump.state == Workplace.St.IDLE and stump.why == Workplace.Why.DONE, 4.0)
	await wait(1.5)
	ok("заказ набран — лесоруб встал, взрослое дерево стоит", done and _tree.grown() and stump.why_short() == "заказ выполнен"
			and stump.work_why() == Workplace.Why.DONE and stump.status_line().contains("заказ выполнен"), stump.status_line())
	box.slots[0].take(1)
	var again: bool = await wait_until(func() -> bool: return stump.state == Workplace.St.WORK, 4.0)
	ok("из ящика взяли бревно — лесоруб снова за делом", again)
	await _to_mid(stump)
	await _to_end(stump)
	ok("в ящик легло столько, сколько не хватало; остальное — в сундук", box.have(IDs.I.LOG) == logs
			and chest_count(chest, IDs.I.LOG) == in_chest + logs - 1,
			"в ящике %d, в сундуке %d" % [box.have(IDs.I.LOG), chest_count(chest, IDs.I.LOG)])
	box.want_n[0] = 99


# ------------------------------------------------------------------ НОЧЬ

func _night() -> void:
	var stump: WorkLumber = _stump()
	var box: OrderBox = World.machines.get(Vector2i(_bx + 4, _row)) as OrderBox
	var had: int = box.have(IDs.I.LOG)
	var logs: int = int(Plant.info("sakura")["logs"])
	_grow(_tree)
	await wait_until(func() -> bool: return stump.state == Workplace.St.WORK, 4.0)
	await _to_mid(stump)
	ok("дерево срублено, брёвна ещё в лапах", not _tree.grown() and box.have(IDs.I.LOG) == had and stump._carry.size() >= 1)
	Game.time_of_day = 0.8
	var asleep: bool = await wait_until(func() -> bool: return stump.state == Workplace.St.SLEEP, 3.0)
	ok("ночь застала лесоруба с ношей — он спит, а брёвна лежат в ящике", asleep and box.have(IDs.I.LOG) == had + logs
			and stump._carry.is_empty(), "в ящике %d" % box.have(IDs.I.LOG))
	Game.time_of_day = 0.2
	await wait_until(func() -> bool: return stump.state != Workplace.St.SLEEP, 3.0)


# ------------------------------------------------------------------ ДОСКА, ПОДСКАЗКИ, СЕТЬ

func _board_and_hints() -> void:
	var stump: WorkLumber = _stump()
	var row: Dictionary = {}
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if String(r["name"]).ends_with("· пенёк"):
				row = r
	ok("доска хозяйства: строка лесоруба со значком пенька и счётом в брёвнах", not row.is_empty()
			and int(row["icon"]) == IDs.I.WORK_LUMBER and String(row["num"]).begins_with("брёвен за смену")
			and String(row["text"]) == stump.state_text(), str(row))
	var longest: int = 0
	var lines: Array = [stump.logic_hint()]
	for w in [Workplace.Why.NOTHING, Workplace.Why.DONE, Workplace.Why.CHEST_FULL, Workplace.Why.NO_CHEST]:
		var keep_s: int = stump.state
		var keep_w: int = stump.why
		stump.state = Workplace.St.IDLE
		stump.why = w
		lines.append(stump.logic_hint())
		stump.state = keep_s
		stump.why = keep_w
	for line in lines:
		longest = maxi(longest, (String(line) + " · [X] — забрать").length())
	ok("подсказки пенька влезают в плашку вместе с «[X] — забрать»", longest <= 60, "%d знаков: %s" % [longest, str(lines)])


func _net_and_save() -> void:
	var stump: WorkLumber = _stump()
	stump.moved = 7
	var twin: WorkLumber = MachineBase.create("Lumber") as WorkLumber
	var used: int = twin.apply_net_state(stump.net_state())
	ok("запись сети пенька читается обратно", used == stump.net_state().size() and twin.worker == stump.worker
			and twin.state == stump.state and twin.moved == 7, "прочитано %d из %d" % [used, stump.net_state().size()])
	var copy: WorkLumber = MachineBase.create("Lumber") as WorkLumber
	copy.load_state(stump.save_state())
	ok("работник и счёт за смену — в сохранении", copy.worker == stump.worker and copy.moved == 7
			and copy.owner_uid == stump.owner_uid)
	twin.free()
	copy.free()


func _cleanup() -> void:
	for dx in [4, 5, 6]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m is Workplace:
			(m as Workplace).worker = 0
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		if m != null:
			remove_machine(Vector2i(_bx + dx, _row))
	for pl in _hidden:
		if is_instance_valid(pl):
			pl.alive = true
	for pl in World.plants:
		if is_instance_valid(pl) and absi(World.world_to_cell(pl.global_position).x - _bx - 8) <= 12 and float(pl.born) >= 0.0:
			pl.alive = false
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
