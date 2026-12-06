extends ScenarioBase
## Хозяйство, этап 7 (docs/workers.md § 3): пост сторожа — ночная смена.
##  * рецепт поста — с рецептами остальных рабочих мест: 3 бревна, фонарь и медный слиток;
##  * днём сторож спит («до заката»), ночью ходит вдоль поста; на дежурстве фонарь на столбе
##    горит, как обычный фонарь, без сторожа и без рыбки — погашен;
##  * на середине обхода звонит: тени ближе GUARD_RADIUS клеток убегают от поста, дальние —
##    нет; счёт «прогнал» растёт на число теней;
##  * тени нет — счёт не растёт; без рыбки за смену сторож сидит и никого не гонит;
##  * пост слабее сирены и не купол: радиус меньше, тени бегут не весь обход;
##  * доска хозяйства: днём «спит до заката», ночью «сторожит» и «прогнал теней: N»;
##  * подсказки не длиннее плашки; запись сети и сохранение.

var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var _time0: float = 0.0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_time0 = Game.time_of_day
	Game.time_of_day = 0.3
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	await wait(0.3)
	_recipe()
	await _day()
	await _night()
	await _no_pay()
	_board_and_hints()
	_net_and_save()
	_cleanup()
	finish()


func _post() -> WorkGuard:
	return World.machines.get(Vector2i(_bx + 4, _row)) as WorkGuard


func _night_time() -> float:
	return minf(0.99, Balance.NIGHT_START + 0.05)


# ------------------------------------------------------------------ РЕЦЕПТ

func _recipe() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.GUARD_POST)
	var seen: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items.erase(IDs.I.WORK_BASKET)
	player.inv.seen_items.erase(IDs.I.GUARD_POST)
	ok("рецепт поста закрыт, пока герой не расколдовал котика", not r.is_empty() and not DB.recipe_unlocked(r, player))
	player.inv.mark_seen(IDs.I.WORK_BASKET)
	ok("с первым расколдованным пост открыт: 3 бревна, фонарь и медный слиток", DB.recipe_unlocked(r, player)
			and int(r["in"].get(IDs.I.LOG, 0)) == 3 and int(r["in"].get(IDs.I.LAMP, 0)) == 1
			and int(r["in"].get(IDs.I.COPPER_INGOT, 0)) == 1, str(r["in"]))
	player.inv.seen_items = seen
	ok("пост слабее сирены: круг меньше, тени бегут меньше, чем длится обход",
			float(Balance.GUARD_RADIUS) < Balance.SIREN_RADIUS_TILES and Balance.GUARD_FLEE < Balance.SIREN_TIME
			and Balance.GUARD_FLEE < Balance.GUARD_EVERY)


# ------------------------------------------------------------------ ДЕНЬ

func _day() -> void:
	var post: WorkGuard = put_machine("Guard", Vector2i(_bx + 4, _row), 0) as WorkGuard
	post.stamp(player)
	await wait(0.2)
	ok("свободный пост ждёт котика", post.is_owner(player) and post.worker == 0
			and post.logic_hint() == "Пост ждёт котика-ниндзя" and post.status_line().contains("место свободно"))
	post.hire(player, 0)
	var asleep: bool = await wait_until(func() -> bool: return post.state == Workplace.St.SLEEP, 3.0)
	ok("днём сторож спит до заката, фонарь на столбе погашен", asleep and post.status_line().contains("спит до заката")
			and post.logic_hint().contains("спит до заката") and post._light.is_empty() and not post.on_duty(),
			post.logic_hint())
	var tent: Node = spawn_phantom_at(post.global_position + Vector2(32.0, -8.0))
	await wait(1.0)
	ok("днём сторож никого не гонит", post.moved == 0 and post.scare() == 1)
	if tent != null and is_instance_valid(tent):
		tent.queue_free()
	await wait(0.2)


# ------------------------------------------------------------------ НОЧЬ

func _night() -> void:
	var post: WorkGuard = _post()
	Game.time_of_day = _night_time()
	var walks: bool = await wait_until(func() -> bool: return post.state == Workplace.St.WORK, 4.0)
	ok("ночью сторож выходит на обход: отходит от поста на %d клетки" % Balance.GUARD_WALK, walks
			and absi(post.trip_cells.x) == Balance.GUARD_WALK and is_equal_approx(post._trip, Balance.GUARD_EVERY),
			str(post.trip_cells))
	var first_side: int = signi(post.trip_cells.x)
	await wait(0.1)
	var lamp: float = float(DB.tile_def(IDs.T.LIGHT_CRYSTAL)["light"])
	ok("на дежурстве фонарь на столбе горит, как обычный фонарь", post.on_duty() and not post._light.is_empty()
			and is_equal_approx(float(post._light["power"]), lamp) and World.light_at(post.cell) >= 0.9,
			"свет у поста %.2f" % World.light_at(post.cell))
	# Две тени: одна в круге поста, другая за ним.
	var near: Node = spawn_phantom_at(post.global_position + Vector2(float((Balance.GUARD_RADIUS - 2) * World.TILE), -8.0))
	var far: Node = spawn_phantom_at(post.global_position + Vector2(float((Balance.GUARD_RADIUS + 4) * World.TILE), -8.0))
	await wait(0.2)
	post._timer = post._trip * 0.5 + 0.05
	var rang: bool = await wait_until(func() -> bool: return post.moved >= 1, 3.0)
	ok("звон на середине обхода: тень в круге поста убегает, счёт — 1", rang and post.moved == 1
			and near != null and int(near.get("state")) == Phantom.St.FLEE, "прогнал %d" % post.moved)
	ok("тень за кругом поста звона не слышит", far != null and is_instance_valid(far)
			and int(far.get("state")) != Phantom.St.FLEE)
	for t in [near, far]:
		if t != null and is_instance_valid(t):
			t.queue_free()
	await wait(0.2)
	# Следующий обход — в другую сторону; теней нет — счёт не растёт.
	post._timer = 0.05
	var again: bool = await wait_until(func() -> bool: return post.state == Workplace.St.WORK and post._timer > 1.0, 4.0)
	post._timer = post._trip * 0.5 + 0.05
	await wait(0.4)
	ok("следующий обход — в другую сторону; без теней счёт не растёт", again and signi(post.trip_cells.x) == -first_side
			and post.moved == 1, "%s, прогнал %d" % [str(post.trip_cells), post.moved])
	ok("строка по E: как сторожит и сколько прогнал", post.status_line().contains("звонит в колокольчик")
			and post.status_line().contains("прогнал: 1"), post.status_line())


# ------------------------------------------------------------------ БЕЗ РЫБКИ

func _no_pay() -> void:
	var post: WorkGuard = _post()
	post.paid_day = Game.day_number - 1
	var rests: bool = await wait_until(func() -> bool: return post.state == Workplace.St.REST, Balance.WORKER_PAY_CHECK + 2.0)
	var tent: Node = spawn_phantom_at(post.global_position + Vector2(32.0, -8.0))
	await wait(1.2)
	ok("без рыбки за смену сторож сидит, никого не гонит, фонарь погашен", rests and post.moved == 1
			and post.status_line().contains("ждёт рыбку") and post._light.is_empty(), post.status_line())
	if tent != null and is_instance_valid(tent):
		tent.queue_free()
	var pail: FishPail = put_machine("Pail", Vector2i(_bx + 3, _row), 0) as FishPail
	pail.stamp(player)
	pail.put(3)
	var back: bool = await wait_until(func() -> bool: return post.state == Workplace.St.WORK, Balance.WORKER_PAY_CHECK + 4.0)
	ok("рыбка в копилке — сторож снова на обходе", back and pail.fish == 2 and post.paid_day == Game.day_number,
			"в копилке %d" % pail.fish)


# ------------------------------------------------------------------ ДОСКА И ПОДСКАЗКИ

func _board_and_hints() -> void:
	var post: WorkGuard = _post()
	var who: String = post.worker_name()
	post.set_process(false)
	post.state = Workplace.St.WORK
	post.why = Workplace.Why.NONE
	post.moved = 3
	var row: Dictionary = _row_of("%s · пост" % who)
	ok("доска хозяйства: «сторожит», справа — сколько теней прогнал", not row.is_empty()
			and String(row["text"]) == "сторожит" and String(row["num"]) == "прогнал теней: 3"
			and int(row["mark"]) == FarmBoard.Mark.OK and int(row["icon"]) == IDs.I.GUARD_POST, str(row))
	post.state = Workplace.St.SLEEP
	row = _row_of("%s · пост" % who)
	ok("днём на доске — «спит до заката»", String(row["text"]) == "спит до заката" and int(row["mark"]) == FarmBoard.Mark.SLEEP,
			str(row))
	var longest: String = ""
	post.moved = 99
	for i in Workers.NAMES.size():
		post.worker = i + 1
		for st in [Workplace.St.WORK, Workplace.St.SLEEP, Workplace.St.REST]:
			post.state = st
			if post.logic_hint().length() > longest.length():
				longest = post.logic_hint()
	ok("подсказки поста не длиннее плашки (44 знака)", longest.length() <= 44 and longest != "",
			"«%s» — %d" % [longest, longest.length()])
	post.worker = Workers.NAMES.find(who) + 1
	post.state = Workplace.St.WORK
	post.moved = 3
	post.set_process(true)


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
	var post: WorkGuard = _post()
	post.set_process(false)
	var copy: WorkGuard = WorkGuard.new()
	var used: int = copy.apply_net_state(post.net_state())
	ok("запись сети: работник, состояние, ходка и счёт", used == post.net_state().size() and copy.worker == post.worker
			and copy.state == post.state and copy.trip_cells == post.trip_cells and copy.moved == post.moved)
	ok("клиент по записи сети говорит то же", copy.logic_hint() == post.logic_hint() and copy.count_text() == post.count_text(),
			copy.logic_hint())
	copy.free()
	var loaded: WorkGuard = WorkGuard.new()
	loaded.load_state(post.save_state())
	ok("сохранение помнит сторожа и хозяина", loaded.worker == post.worker and loaded.owner_uid == post.owner_uid
			and loaded.paid_day == post.paid_day)
	loaded.free()
	post.set_process(true)


func _cleanup() -> void:
	for dx in [3, 4]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			World.machines.erase(m.cell)
			m.queue_free()
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p):
			p.queue_free()
	Game.workers_waiting.erase(_uid)
	Game.farm.clear()
	Game.time_of_day = _time0
	Game.fish_in_scenario = true
