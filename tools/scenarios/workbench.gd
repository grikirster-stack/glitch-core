extends ScenarioBase
## Хозяйство, этап 6 (docs/workers.md § 3): верстак — котик-мастер делает вещь по образцу.
##  * рецепт верстака — с рецептами остальных рабочих мест, после первого расколдованного;
##  * образец: E с вещью в лапе (из списка в окне — сценарий sample_list); годится только то,
##    что хозяин умеет делать лапками (закрытый чертёж и сырьё — нет); чужому образец не сменить;
##  * мастер берёт припасы из сундука рядом, через BENCH_EVERY секунд кладёт туда же готовое;
##    счёт за смену растёт на число вещей;
##  * ждёт и говорит почему: нет образца, нет сундука, не хватает припаса (какого именно),
##    сундук полон;
##  * два верстака у одного сундука работают цепочкой: руда → слитки → зеркало;
##  * снятый посреди работы верстак и выход из игры припасы не съедают;
##  * доска хозяйства: «делает: стекло», нехватка — «?», и он не гаснет, когда мастер ушёл на
##    другое место; подсказки не длиннее плашки;
##  * сохранение и запись сети.

var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	await wait(0.3)
	_recipe()
	await _sample()
	await _work()
	await _waits()
	await _chain()
	await _interrupted()
	_board_and_hints()
	_net_and_save()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _bench() -> WorkBench:
	return World.machines.get(Vector2i(_bx + 4, _row)) as WorkBench


func _chest() -> Chest:
	return World.machines.get(Vector2i(_bx + 5, _row)) as Chest


func _count(chest: Chest, id: int) -> int:
	return WorkBench._count_in(chest, id)


func _empty(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)


## В лапу героя — одна вещь id (IDs.I.NONE — пустая лапа). seen — вещь «побывала в рюкзаке»
## (так открываются рецепты): закрытую показываем, не открывая.
func _hold(id: int, seen: bool = true) -> void:
	player.inv.selected = 0
	player.inv.slots[0] = ItemStack.new(id, 1) if id != IDs.I.NONE else ItemStack.new()
	if seen and id != IDs.I.NONE:
		player.inv.mark_seen(id)


## Дождаться конца вещи в работе: таймер ходки — к нулю.
func _finish(bench: WorkBench) -> void:
	bench._timer = 0.05
	await wait(0.4)


# ------------------------------------------------------------------ РЕЦЕПТ

func _recipe() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.WORKBENCH)
	var seen: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items.erase(IDs.I.WORK_BASKET)
	player.inv.seen_items.erase(IDs.I.WORKBENCH)
	ok("рецепт верстака закрыт, пока герой не расколдовал котика", not r.is_empty() and not DB.recipe_unlocked(r, player))
	player.inv.mark_seen(IDs.I.WORK_BASKET)
	ok("с первым расколдованным котиком верстак открыт: 4 бревна и 2 железных слитка", DB.recipe_unlocked(r, player)
			and int(r["in"].get(IDs.I.LOG, 0)) == 4 and int(r["in"].get(IDs.I.IRON_INGOT, 0)) == 2, str(r["in"]))
	player.inv.seen_items = seen


# ------------------------------------------------------------------ ОБРАЗЕЦ

func _sample() -> void:
	var bench: WorkBench = _place("Bench", 4) as WorkBench
	_place("Chest", 5)
	await wait(0.3)
	ok("верстак поставлен: хозяин — герой, образца нет", bench != null and bench.is_owner(player)
			and bench.sample == IDs.I.NONE and bench.worker == 0)
	_hold(IDs.I.NONE)
	ok("пустая лапа: подсказка зовёт выбрать образец", bench.logic_hint() == "[E] — выбрать образец",
			bench.logic_hint())
	# Сырьё лапками не делается — не образец.
	for id in [IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT, IDs.I.MIRROR]:
		player.inv.mark_seen(id)
	_hold(IDs.I.SAND)
	bench.interact(player)
	ok("песок — не образец: сказано, каким он бывает", bench.sample == IDs.I.NONE and note_has("на верстаке не сделать"))
	# Закрытый чертёж — тоже нет.
	var locked: int = IDs.I.NONE
	for r in DB.recipes:
		if String(r.get("station", "hand")) == "hand" and not DB.recipe_unlocked(r, player):
			locked = int(r["out"])
			break
	if locked != IDs.I.NONE:
		_hold(locked, false)
		bench.interact(player)
	ok("вещь с закрытым рецептом — не образец", locked != IDs.I.NONE and bench.sample == IDs.I.NONE
			and WorkBench.recipe_for(locked, player).is_empty(), DB.item_name(locked))
	# Стекло — образец (песок герой уже видел: рецепт стекла открыт).
	_hold(IDs.I.GLASS)
	ok("стекло в лапе: подсказка называет образец", bench.logic_hint() == "[E] — образец: стекло", bench.logic_hint())
	var glass0: int = player.inv.count_of(IDs.I.GLASS)
	bench.interact(player)
	ok("E со стеклом в лапе — образец стекло; сказано, что нужно; само стекло не тратится", bench.sample == IDs.I.GLASS
			and note_has("Образец — Стекло") and note_has("песок × 2") and player.inv.count_of(IDs.I.GLASS) == glass0,
			"стекла %d → %d" % [glass0, player.inv.count_of(IDs.I.GLASS)])
	ok("состав словами: один припас и несколько", WorkBench.needs_text(WorkBench.recipe_for(IDs.I.GLASS, null)) == "песок × 2"
			and WorkBench.needs_text(WorkBench.recipe_for(IDs.I.MIRROR, null)) == "медный слиток × 2 и стекло",
			WorkBench.needs_text(WorkBench.recipe_for(IDs.I.MIRROR, null)))
	# Свободный верстак с образцом говорит заранее, чего мастеру не хватит; припасы на месте —
	# ждёт котика-ниндзя (работников у хозяина ещё нет).
	var free_hint: String = bench.logic_hint()
	var chest_near: Chest = bench.linked_chest()
	var sand0: int = chest_count(chest_near, IDs.I.SAND) if chest_near != null else -1
	ok("свободный верстак с образцом говорит, чего мастеру не хватит", free_hint == "[E] — образец: стекло"
			or free_hint == ("Верстаку не хватает: песок" if sand0 < 2 else "Верстак ждёт котика-ниндзя"),
			"%s (песка рядом %d)" % [free_hint, sand0])
	# Чужому образец не сменить.
	bench.owner_uid = _uid + 77
	_hold(IDs.I.MIRROR)
	bench.interact(player)
	var kept: bool = bench.sample == IDs.I.GLASS
	bench.owner_uid = _uid
	ok("чужой верстак образец не меняет", kept)
	_hold(IDs.I.NONE)


# ------------------------------------------------------------------ РАБОТА

func _work() -> void:
	var bench: WorkBench = _bench()
	var chest: Chest = _chest()
	bench.hire(player, 0)
	var who: String = bench.worker_name()
	var short: bool = await wait_until(func() -> bool: return bench.why == Workplace.Why.NOTHING, 4.0)
	ok("в сундуке пусто: мастер ждёт и называет припас", short and bench.missing == IDs.I.SAND
			and bench.status_line().contains("не хватает — песок") and bench.logic_hint() == "Мастеру не хватает: песок",
			"%s | %s" % [bench.status_line(), bench.logic_hint()])
	chest.receive_item(IDs.I.SAND, 5)
	var went: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 4.0)
	ok("песок в сундуке: мастер взял два и принялся за стекло", went and _count(chest, IDs.I.SAND) == 3
			and _count(chest, IDs.I.GLASS) == 0 and bench.missing == IDs.I.NONE, "песка %d" % _count(chest, IDs.I.SAND))
	ok("одна вещь — %.0f секунд" % Balance.BENCH_EVERY, is_equal_approx(bench._trip, Balance.BENCH_EVERY))
	await _finish(bench)
	ok("готовое стекло — в том же сундуке, счёт за смену — 1", _count(chest, IDs.I.GLASS) == 1 and bench.moved == 1,
			"стекла %d, за смену %d" % [_count(chest, IDs.I.GLASS), bench.moved])
	var again: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 4.0)
	await _finish(bench)
	var out: bool = await wait_until(func() -> bool: return bench.why == Workplace.Why.NOTHING, 4.0)
	ok("второе стекло сделано; песчинки на третье не хватает — мастер ждёт", again and out
			and _count(chest, IDs.I.GLASS) == 2 and _count(chest, IDs.I.SAND) == 1 and bench.moved == 2,
			"стекла %d, песка %d" % [_count(chest, IDs.I.GLASS), _count(chest, IDs.I.SAND)])
	ok("строка по E: кто, что делает и из чего", bench.status_line().contains(who))


# ------------------------------------------------------------------ ПОЧЕМУ ЖДЁТ

func _waits() -> void:
	var bench: WorkBench = _bench()
	var chest: Chest = _chest()
	# Сундук полон: готовое некуда положить — припасы мастер не трогает.
	_empty(chest)
	for s in chest.slots:
		s.id = IDs.I.STONE
		s.count = DB.item_max_stack(IDs.I.STONE)
	chest.slots[0].id = IDs.I.SAND
	chest.slots[0].count = 4
	var full: bool = await wait_until(func() -> bool: return bench.why == Workplace.Why.CHEST_FULL, 4.0)
	ok("сундук полон — мастер ждёт, песок цел", full and _count(chest, IDs.I.SAND) == 4
			and bench.status_line().contains("сундук полон"), bench.status_line())
	_empty(chest)
	# Сундука нет.
	World.machines.erase(chest.cell)
	chest.queue_free()
	var no_chest: bool = await wait_until(func() -> bool: return bench.why == Workplace.Why.NO_CHEST, 4.0)
	ok("сундука рядом нет — мастер зовёт его поставить", no_chest and bench.status_line().contains("сундук"), bench.status_line())
	_place("Chest", 5)
	# Образца нет.
	bench.sample = IDs.I.NONE
	var no_sample: bool = await wait_until(func() -> bool: return bench.why == Workplace.Why.NO_TARGET, 4.0)
	ok("образца нет — мастер ждёт, подсказка зовёт показать", no_sample
			and bench.logic_hint() == "[E] — выбрать образец" and bench.status_line().contains("образец"),
			bench.status_line())
	bench.sample = IDs.I.GLASS


# ------------------------------------------------------------------ ЦЕПОЧКА

func _chain() -> void:
	# Второй верстак у того же сундука: первый плавит слитки, второй делает из них зеркало.
	var first: WorkBench = _bench()
	var chest: Chest = _chest()
	var second: WorkBench = _place("Bench", 6) as WorkBench
	second.hire(player, 3)
	first.sample = IDs.I.COPPER_INGOT
	second.sample = IDs.I.MIRROR
	_empty(chest)
	chest.receive_item(IDs.I.COPPER_ORE, 4)
	chest.receive_item(IDs.I.GLASS, 1)
	var waits: bool = await wait_until(func() -> bool:
		return first.state == Workplace.St.WORK and second.why == Workplace.Why.NOTHING, 5.0)
	ok("цепочка: первый плавит слиток, второй ждёт слитков", waits and second.missing == IDs.I.COPPER_INGOT,
			"не хватает: %s" % DB.item_name(second.missing))
	await _finish(first)
	await wait_until(func() -> bool: return first.state == Workplace.St.WORK, 4.0)
	await _finish(first)
	var two: bool = _count(chest, IDs.I.COPPER_INGOT) == 2 or second.state == Workplace.St.WORK
	var made: bool = await wait_until(func() -> bool: return second.state == Workplace.St.WORK, 5.0)
	await _finish(second)
	ok("из руды — два слитка, из слитков и стекла — зеркало: всё в одном сундуке", two and made
			and _count(chest, IDs.I.MIRROR) == 1 and _count(chest, IDs.I.COPPER_ORE) == 0 and _count(chest, IDs.I.GLASS) == 0,
			"зеркал %d, руды %d, слитков %d" % [_count(chest, IDs.I.MIRROR), _count(chest, IDs.I.COPPER_ORE),
			_count(chest, IDs.I.COPPER_INGOT)])
	World.machines.erase(second.cell)
	second.worker = 0
	second.queue_free()
	Game.workers_waiting.erase(_uid)
	first.sample = IDs.I.GLASS


# ------------------------------------------------------------------ ПРЕРВАННАЯ РАБОТА

func _interrupted() -> void:
	var bench: WorkBench = _bench()
	var chest: Chest = _chest()
	_empty(chest)
	chest.receive_item(IDs.I.SAND, 2)
	var went: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 5.0)
	# Сохранение посреди работы помнит взятые припасы; загрузка возвращает их в сундук.
	var saved: Dictionary = bench.save_state()
	ok("сохранение посреди работы помнит взятый песок", went and _count(chest, IDs.I.SAND) == 0
			and saved.get("taken") is Dictionary and int(saved["taken"].get(IDs.I.SAND, 0)) == 2, str(saved.get("taken")))
	bench.set_process(false)
	bench._making = 0
	bench._taken = {}
	bench.load_state(saved)
	bench.set_process(true)
	var back: bool = await wait_until(func() -> bool: return _returned(bench, chest), 4.0)
	ok("после загрузки припасы прерванной работы вернулись в сундук", back and bench.sample == IDs.I.GLASS,
			"песка %d, стекла %d" % [_count(chest, IDs.I.SAND), _count(chest, IDs.I.GLASS)])


## Припасы прерванной работы снова в сундуке (или уже стали стеклом).
func _returned(bench: WorkBench, chest: Chest) -> bool:
	return bench._taken.is_empty() and _count(chest, IDs.I.SAND) + 2 * _count(chest, IDs.I.GLASS) >= 2


# ------------------------------------------------------------------ ДОСКА И ПОДСКАЗКИ

func _board_and_hints() -> void:
	var bench: WorkBench = _bench()
	var who: String = bench.worker_name()
	bench.set_process(false)
	bench.state = Workplace.St.WORK
	bench.why = Workplace.Why.NONE
	bench.moved = 12
	var row: Dictionary = _row_of("%s · верстак" % who)
	ok("доска хозяйства: мастер — «делает: стекло», счёт за смену", not row.is_empty()
			and String(row["text"]) == "делает: стекло" and int(row["mark"]) == FarmBoard.Mark.OK
			and String(row["num"]) == "за смену 12" and int(row["icon"]) == IDs.I.WORKBENCH, str(row))
	bench.state = Workplace.St.IDLE
	bench.why = Workplace.Why.NOTHING
	bench.missing = IDs.I.SAND
	row = _row_of("%s · верстак" % who)
	ok("нехватка припаса на доске — «?»: какого именно", int(row["mark"]) == FarmBoard.Mark.ASK
			and String(row["text"]) == "ждёт: не хватает — песок", str(row))
	# Подсказки: с любым образцом и любым недостающим припасом — не длиннее плашки ПК.
	var longest: String = ""
	bench.moved = 99
	for r in DB.recipes:
		if String(r.get("station", "hand")) != "hand" or DB.item_legacy(int(r["out"])):
			continue
		bench.sample = int(r["out"])
		bench.state = Workplace.St.WORK
		bench.why = Workplace.Why.NONE
		_hold(IDs.I.NONE)
		var hints: Array = [bench.logic_hint()]
		_hold(int(r["out"]))
		bench.sample = IDs.I.NONE
		hints.append(bench.logic_hint())
		bench.sample = int(r["out"])
		bench.state = Workplace.St.IDLE
		bench.why = Workplace.Why.NOTHING
		_hold(IDs.I.NONE)
		for k in r["in"].keys():
			bench.missing = int(k)
			hints.append(bench.logic_hint())
		for h in hints:
			if String(h).length() > longest.length():
				longest = String(h)
	ok("подсказки верстака не длиннее плашки (44 знака)", longest.length() <= 44 and longest != "",
			"«%s» — %d" % [longest, longest.length()])
	bench.sample = IDs.I.GLASS
	bench.missing = IDs.I.NONE
	bench.moved = 2
	ok("клавиша «E» рисуется над табличкой образца", bench.mark_lift() > 0.0)
	# Мастер ушёл туда, где есть дело (у хозяина есть ещё работник — у второго верстака): место
	# свободно, а припасов по-прежнему нет. Затор остаётся на доске, «?» не гаснет.
	var second: WorkBench = _place("Bench", 6) as WorkBench
	second.hire(player, 3)
	second.set_process(false)
	var master: int = bench.worker
	var state0: int = bench.state
	bench.worker = 0
	bench.state = Workplace.St.EMPTY
	bench.missing = IDs.I.SAND
	row = _row_of("Верстак")
	ok("мастер ушёл на другое место — нехватка припаса остаётся на доске с «?»", second.worker > 0
			and int(row.get("mark", -1)) == FarmBoard.Mark.ASK
			and String(row.get("text", "")) == "образец — стекло: не хватает — песок"
			and int(FarmBoard.build(player)["asks"]) >= 1, str(row))
	bench.missing = IDs.I.NONE
	row = _row_of("Верстак")
	ok("припасы есть — свободный верстак ждёт работника без «?»", int(row.get("mark", -1)) == FarmBoard.Mark.IDLE
			and String(row.get("text", "")) == "образец — стекло; работник придёт сам", str(row))
	# Работников у хозяина нет вовсе: стоять некому, «?» не нужен — верстак ждёт котика-ниндзя.
	var helper: int = second.worker
	var state1: int = second.state
	second.worker = 0
	second.state = Workplace.St.EMPTY
	bench.missing = IDs.I.SAND
	row = _row_of("Верстак")
	ok("работников нет вовсе — без «?»: верстак ждёт котика-ниндзя", int(row.get("mark", -1)) == FarmBoard.Mark.IDLE
			and String(row.get("text", "")) == "образец — стекло; ждёт котика-ниндзя", str(row))
	ok("у второго верстака был работник хозяина", helper > 0 and state1 != Workplace.St.EMPTY)
	World.machines.erase(second.cell)
	second.queue_free()
	Game.workers_waiting.erase(_uid)
	bench.worker = master
	bench.state = state0
	bench.missing = IDs.I.NONE
	bench.set_process(true)


func _row_of(name: String) -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) != "РАБОТНИКИ":
			continue
		for r in s["rows"]:
			if String(r["name"]) == name:
				return r
	return {}


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _net_and_save() -> void:
	var bench: WorkBench = _bench()
	bench.set_process(false)
	bench.state = Workplace.St.IDLE
	bench.why = Workplace.Why.NOTHING
	bench.missing = IDs.I.SAND
	bench._making = 0
	bench._taken = {}
	var copy: WorkBench = WorkBench.new()
	var used: int = copy.apply_net_state(bench.net_state())
	ok("запись сети: образец, нехватка, работник и счёт", used == bench.net_state().size() and copy.sample == IDs.I.GLASS
			and copy.missing == IDs.I.SAND and copy.worker == bench.worker and copy.why == Workplace.Why.NOTHING
			and copy.moved == bench.moved, "прочитано %d из %d" % [used, bench.net_state().size()])
	ok("клиент по записи сети говорит то же", copy.logic_hint() == bench.logic_hint() and copy.state_text() == bench.state_text(),
			copy.logic_hint())
	copy.free()
	var d: Dictionary = bench.save_state()
	var loaded: WorkBench = WorkBench.new()
	loaded.load_state(d)
	ok("сохранение помнит образец и работника", loaded.sample == IDs.I.GLASS and loaded.worker == bench.worker
			and loaded.owner_uid == bench.owner_uid)
	d["sample"] = IDs.I.SAND
	loaded.load_state(d)
	ok("образец без рецепта из файла не берётся", loaded.sample == IDs.I.NONE)
	loaded.free()
	bench.set_process(true)


func _cleanup() -> void:
	for dx in [4, 5, 6]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			World.machines.erase(m.cell)
			m.queue_free()
	Game.workers_waiting.erase(_uid)
	Game.farm.clear()
	_hold(IDs.I.NONE)
	Game.fish_in_scenario = true
