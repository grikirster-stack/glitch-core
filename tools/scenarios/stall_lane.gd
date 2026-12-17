extends ScenarioBase
## Хозяйство: покупатели прилавка идут по полу, а не сквозь стену (аудит декабря 2026, § 13:
## «Покупатели идут сквозь стены и постройки: прилавок рисует их по прямой»). Раньше места в
## очереди стояли в 24, 56 и 88 px от прилавка на высоте его клетки, подходили с 56 px дальше
## и уходили ещё на 80 px — до десяти клеток вбок, что бы там ни было.
##  * чистое поле: места прежние (24, 56 и 88 px), уходят не скрываясь;
##  * стена в пяти клетках: очередь теснее и вся по эту сторону стены, никто не стоит в камне;
##    подходят из-за стены дымком и туда же уходят;
##  * сторона очереди — где дорожка длиннее: стена в четырёх клетках слева — очередь справа;
##  * ступенька вверх и вниз на клетку: ноги на полу, ни в воздухе, ни в земле;
##  * яма рядом: дорожка кончается у края, над ямой никто не шагает, лишний ждёт за краем —
##    его заказ всё равно виден; облачка тесной очереди на разной высоте;
##  * у клиента по записи сети — та же дорожка и те же места.

## Прилавок — в клетке _bx + AT ряда героя; справа до края площадки базы — 14 клеток.
const AT: int = 3
const DT: float = 1.0 / 30.0

var _base: int = 0
var _row: int = 0
var _bx: int = 0
## Клетки площадки до правок сценария: {клетка: тайл} — вернуть после каждого случая.
var _saved: Dictionary = {}


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	for dx in range(1, 18):
		for dy in range(-2, 6):
			var c: Vector2i = Vector2i(_bx + dx, _row - dy)
			_saved[c] = World.get_tile_v(c)
	for dx in range(1, 18):
		for dy in range(1, 5):
			World.set_tile(_bx + dx, _row - dy, IDs.T.AIR)
	await wait(0.2)
	_open_field()
	_wall()
	_side()
	_steps()
	_pit()
	_client()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Прилавок без хозяина в клетке _bx + dx: сам он никого не зовёт, шаги очереди считает
## сценарий (_walk кадрами), — всё детерминировано.
func _stall(dx: int) -> Stall:
	var s: Stall = put_machine("Stall", Vector2i(_bx + dx, _row), 0) as Stall
	s.set_process(false)
	return s


## Стена из камня в столбце _bx + dx: ряд героя и два над ним.
func _wall_at(dx: int) -> void:
	for dy in range(0, 3):
		World.set_tile(_bx + dx, _row - dy, IDs.T.STONE)


## Вернуть площадку как была до случая: тайлы и постройки.
func _reset() -> void:
	for dx in range(1, 18):
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m is Stall:
			(m as Stall).queue.clear()
		if m != null:
			remove_machine(Vector2i(_bx + dx, _row))
	for c in _saved:
		var t: int = int(_saved[c])
		if (c as Vector2i).y < _row and (c as Vector2i).y >= _row - 4:
			t = IDs.T.AIR
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, t)


## Пришли n покупателей: стоят в очереди (ждут) или подходят издалека.
func _come(s: Stall, n: int, waiting: bool) -> Array:
	var out: Array = []
	for k in n:
		var c: Dictionary = s._arrive(IDs.I.APPLE, 1 + k, 1)
		if waiting:
			c["st"] = Stall.Cs.WAIT
		out.append(c)
	return out


## Прогнать шаги очереди secs секунд и собрать, где покупатель был виден не на полу.
## Ответ: {"bad": [что не так], "frames": кадров, "shown": видно (покупатель × кадр),
## "smoke": дымок (покупатель × кадр)}.
func _watch(s: Stall, secs: float) -> Dictionary:
	var bad: Array = []
	var shown: int = 0
	var smoke: int = 0
	var frames: int = roundi(secs / DT)
	for f in frames:
		s._walk(DT)
		for c in s.queue:
			var spot: Dictionary = s.customer_spot(c)
			if bool(spot["smoke"]):
				smoke += 1
			if not bool(spot["shown"]):
				continue
			shown += 1
			var why: String = _misplaced(s, spot["at"])
			if why != "" and bad.size() < 6:
				bad.append("%s при x=%.0f" % [why, float(c["x"])])
	return {"bad": bad, "frames": frames, "shown": shown, "smoke": smoke}


## Точки тела котика от ног, px: ноги, середина и голова по оси и бока на ширину тела (12 px).
## Бока у самых ног не смотрим: на ступеньке лапа задевает угол — это шаг.
const BODY: Array[Vector2] = [Vector2(0.0, -1.0), Vector2(0.0, -11.0), Vector2(0.0, -20.0),
		Vector2(-5.0, -11.0), Vector2(5.0, -11.0), Vector2(-5.0, -20.0), Vector2(5.0, -20.0)]


## Что не так с ногами покупателя at (локально у прилавка s): тело в камне или в воздухе.
## Пусто — стоит или идёт по полу. На ступеньке ноги между полами — это шаг, а не воздух.
func _misplaced(s: Stall, at: Vector2) -> String:
	var feet: Vector2 = World.cell_to_world(s.cell) + at
	for p in BODY:
		if World.is_solid_cell(World.world_to_cell(feet + p)):
			return "в камне (%+.0f, %+.0f px от ног)" % [p.x, p.y]
	var below: Vector2i = World.world_to_cell(feet + Vector2(0.0, 2.0))
	if not World.is_solid_cell(below) and not World.is_solid_cell(below + Vector2i(0, 1)):
		return "в воздухе"
	return ""


## Стоит ли покупатель ровно на полу: под ногами камень, над ними — нет.
func _on_floor(s: Stall, at: Vector2) -> bool:
	var feet: Vector2 = World.cell_to_world(s.cell) + at
	return World.is_solid_cell(World.world_to_cell(feet + Vector2(0.0, 1.0))) \
			and not World.is_solid_cell(World.world_to_cell(feet - Vector2(0.0, 1.0)))


## Прежний счёт — по прямой на высоте прилавка, места 24, 56 и 88 px: сколько кадров из трёх
## секунд подхода и ухода (покупатель × кадр) котик был бы виден в камне или в воздухе.
## Ответ — «N из M». strict — ещё и не на полу (над ступенькой вниз котик висел бы на клетку выше).
func _old_bad(s: Stall, strict: bool = false) -> String:
	var bad: int = 0
	var all: int = 0
	for rank in Stall.SLOTS:
		var goal: float = Stall.place_px(rank)
		var x: float = goal + Stall.ENTER_PX
		for f in roundi(3.0 / DT) + roundi(Balance.STALL_LEAVE / DT):
			if f < roundi(3.0 / DT):
				x = move_toward(x, goal, Stall.WALK_PX * DT)
			else:
				x += Stall.WALK_PX * DT
			all += 1
			if _misplaced(s, Vector2(x, 8.0)) != "" or (strict and not _on_floor(s, Vector2(x, 8.0))):
				bad += 1
	return "%d из %d" % [bad, all]


func _places(s: Stall) -> Array:
	var out: Array = []
	for c in s.queue:
		out.append(roundi(float(c["x"])))
	return out


# ------------------------------------------------------------------ СЛУЧАИ

## Чистое поле: всё как раньше — места 24, 56 и 88 px, уходят не скрываясь.
func _open_field() -> void:
	_wall_at(AT - 1)
	var s: Stall = _stall(AT)
	_come(s, 3, false)
	var seen: Dictionary = _watch(s, 3.0)
	ok("чистое поле: очередь справа, места прежние — 24, 56 и 88 px, дорожка не упёрлась", s.side == 1
			and _places(s) == [24, 56, 88] and not s._lane_cut and Stall.lane_cells(Stall.lane_of(s.cell, 1)) == Stall.LANE_CELLS,
			"сторона %d, места %s" % [s.side, str(_places(s))])
	ok("чистое поле: подходят по полу, никто не скрывается", (seen["bad"] as Array).is_empty() and int(seen["smoke"]) == 0,
			"%s, дымок %d" % [str(seen["bad"]), int(seen["smoke"])])
	for c in s.queue:
		c["st"] = Stall.Cs.HAPPY
	var gone: Dictionary = _watch(s, Balance.STALL_LEAVE)
	ok("чистое поле: уходят по полу и до конца видны", (gone["bad"] as Array).is_empty() and int(gone["smoke"]) == 0
			and int(gone["shown"]) == int(gone["frames"]) * 3, "%s, видно %d из %d" % [str(gone["bad"]), int(gone["shown"]),
			int(gone["frames"]) * 3])
	_reset()


## Стена в пяти клетках справа: дорожка — четыре клетки. Раньше третий покупатель стоял в
## камне (88 px — середина пятой клетки), а подходили все трое сквозь стену.
func _wall() -> void:
	_wall_at(AT - 1)
	_wall_at(AT + 5)
	var s: Stall = _stall(AT)
	_come(s, 3, false)
	var old_place: String = _misplaced(s, Vector2(Stall.place_px(2), 8.0))
	var old_bad: String = _old_bad(s)
	var seen: Dictionary = _watch(s, 3.0)
	var room: float = s.lane_room()
	var places: Array = _places(s)
	var standing: bool = true
	for c in s.queue:
		var spot: Dictionary = s.customer_spot(c)
		standing = standing and bool(spot["shown"]) and _on_floor(s, spot["at"])
	ok("стена в пяти клетках: прежнее третье место (88 px) — в камне", old_place.begins_with("в камне"),
			"%s; по прямой котик был бы в камне %s кадров" % [old_place, old_bad])
	ok("стена в пяти клетках: дорожка — четыре клетки, очередь теснее, все трое на полу у стены",
			Stall.lane_cells(Stall.lane_of(s.cell, 1)) == 4 and s._lane_cut and places == [24, 45, 66] and standing
			and float(places[2]) <= room, "места %s, дорожка до %.0f px" % [str(places), room])
	ok("стена в пяти клетках: подходят из-за стены дымком, на виду — только по полу",
			(seen["bad"] as Array).is_empty() and int(seen["smoke"]) > 0, "%s, дымок %d" % [str(seen["bad"]), int(seen["smoke"])])
	for c in s.queue:
		c["st"] = Stall.Cs.OK
	var gone: Dictionary = _watch(s, Balance.STALL_LEAVE)
	var hidden: int = 0
	for c in s.queue:
		if not bool(s.customer_spot(c)["shown"]):
			hidden += 1
	ok("стена в пяти клетках: уходят за стену дымком, в камне никого не видно", (gone["bad"] as Array).is_empty()
			and int(gone["smoke"]) > 0 and hidden == 3, "%s, дымок %d, скрылись %d" % [str(gone["bad"]), int(gone["smoke"]), hidden])
	_reset()


## Сторона очереди. Слева от прилавка три клетки до стены, справа — до края площадки. По
## старому счёту (три клетки у прилавка) стороны равны и очередь вставала слева — в стену.
func _side() -> void:
	var at: int = 9
	_wall_at(at - 4)
	var s: Stall = _stall(at)
	var left: int = Stall.lane_cells(Stall.lane_of(s.cell, -1))
	var right: int = Stall.lane_cells(Stall.lane_of(s.cell, 1))
	ok("стена в четырёх клетках слева: дорожка слева — три клетки, справа — длиннее", left == 3 and right >= Stall.LANE_NEED,
			"слева %d, справа %d" % [left, right])
	_come(s, 1, true)
	ok("очередь встаёт справа, где дорожка длиннее (по старому счёту — слева, в стену)", s.side == 1, "сторона %d" % s.side)
	_reset()
	# Постройка у прилавка: при равных дорожках очередь встаёт там, где котик не заслоняет сундук.
	_wall_at(at - 7)
	_wall_at(at + 7)
	s = _stall(at)
	put_machine("Chest", Vector2i(_bx + at - 1, _row), 0)
	_come(s, 1, true)
	ok("дорожки равны, слева сундук — очередь справа", s.side == 1, "сторона %d" % s.side)
	_reset()


## Ступенька вверх и вниз на клетку: покупатель стоит на полу и идёт по нему.
func _steps() -> void:
	_wall_at(AT - 1)
	# Вверх: с клетки AT + 3 пол на клетку выше.
	for dx in range(AT + 3, 18):
		World.set_tile(_bx + dx, _row, IDs.T.STONE)
	var s: Stall = _stall(AT)
	_come(s, 3, false)
	var seen: Dictionary = _watch(s, 3.0)
	var ys: Array = []
	var standing: bool = true
	for c in s.queue:
		var spot: Dictionary = s.customer_spot(c)
		ys.append(roundi((spot["at"] as Vector2).y))
		standing = standing and bool(spot["shown"]) and _on_floor(s, spot["at"])
	var old_place: String = _misplaced(s, Vector2(Stall.place_px(1), 8.0))
	ok("ступенька вверх: прежнее второе место (56 px) — в земле", old_place.begins_with("в камне"),
			"%s; по прямой котик был бы в камне %s кадров" % [old_place, _old_bad(s)])
	ok("ступенька вверх: первый на нижнем полу, второй и третий — на верхнем, все на полу",
			ys == [8, -8, -8] and standing and not s._lane_cut, "ноги %s" % str(ys))
	ok("ступенька вверх: подходят по полу и шагают на ступеньку", (seen["bad"] as Array).is_empty(), str(seen["bad"]))
	_reset()
	# Вниз: с клетки AT + 3 пол на клетку ниже.
	_wall_at(AT - 1)
	for dx in range(AT + 3, 18):
		World.set_tile(_bx + dx, _base, IDs.T.AIR)
		World.set_tile(_bx + dx, _base + 1, IDs.T.STONE)
	s = _stall(AT)
	_come(s, 3, false)
	seen = _watch(s, 3.0)
	ys = []
	standing = true
	for c in s.queue:
		var spot: Dictionary = s.customer_spot(c)
		ys.append(roundi((spot["at"] as Vector2).y))
		standing = standing and bool(spot["shown"]) and _on_floor(s, spot["at"])
	ok("ступенька вниз: прежнее второе место (56 px) — над полом, а не на нём",
			not _on_floor(s, Vector2(Stall.place_px(1), 8.0)), "по прямой котик был бы не на полу %s кадров" % _old_bad(s, true))
	ok("ступенька вниз: второй и третий стоят на нижнем полу, не в воздухе", ys == [8, 24, 24] and standing,
			"ноги %s" % str(ys))
	ok("ступенька вниз: подходят по полу и сходят со ступеньки", (seen["bad"] as Array).is_empty(), str(seen["bad"]))
	_reset()


## Яма в две клетки глубиной с клетки AT + 3: дорожка кончается у края. Над ямой никто не
## шагает; кому не хватило места, ждёт за краем — его заказ виден над тем местом.
func _pit() -> void:
	_wall_at(AT - 1)
	for dx in range(AT + 3, AT + 6):
		World.set_tile(_bx + dx, _base, IDs.T.AIR)
		World.set_tile(_bx + dx, _base + 1, IDs.T.AIR)
	var s: Stall = _stall(AT)
	_come(s, 3, false)
	var old_place: String = _misplaced(s, Vector2(Stall.place_px(1), 8.0))
	ok("яма рядом: прежнее второе место (56 px) — над ямой", old_place == "в воздухе",
			"%s; по прямой котик был бы в воздухе %s кадров" % [old_place, _old_bad(s)])
	var seen: Dictionary = _watch(s, 3.0)
	for c in s.queue:
		c["st"] = Stall.Cs.WAIT
	var shown: Array = []
	var edges: Array = []
	for c in s.queue:
		var spot: Dictionary = s.customer_spot(c)
		shown.append(bool(spot["shown"]))
		edges.append(_misplaced(s, spot["edge"]))
	ok("яма рядом: дорожка — две клетки, над ямой никто не стоит и не шагает",
			Stall.lane_cells(Stall.lane_of(s.cell, 1)) == 2 and (seen["bad"] as Array).is_empty() and shown[0] == true,
			"видны %s, места %s, %s" % [str(shown), str(_places(s)), str(seen["bad"])])
	ok("яма рядом: кому не хватило места, ждёт за краем — его заказ над краем, на полу",
			shown == [true, false, false] and edges == ["", "", ""] and not bool(s.customer_spot(s.queue[2])["smoke"]),
			"видны %s, край %s" % [str(shown), str(edges)])
	ok("яма рядом: очередь тесная — облачка на разной высоте", s.queue_gap() < Stall.GAP_PX
			and s.queue_gap() >= Stall.GAP_MIN_PX, "шаг %.0f px" % s.queue_gap())
	_reset()


## Клиент: по записи сети та же сторона, а дорожку и места он считает сам по тому же миру.
func _client() -> void:
	_wall_at(AT - 1)
	_wall_at(AT + 5)
	var s: Stall = _stall(AT)
	_come(s, 2, true)
	for k in 90:
		s._walk(DT)
	var twin: Stall = MachineBase.create("Stall") as Stall
	twin.cell = s.cell
	twin.apply_net_state(s.net_state())
	for k in 90:
		twin._walk(DT)
	var same: bool = twin.side == s.side and twin.queue.size() == 2
	for k in mini(2, twin.queue.size()):
		same = same and (twin.customer_spot(twin.queue[k])["at"] as Vector2).is_equal_approx(s.customer_spot(s.queue[k])["at"])
	ok("клиент: та же сторона, та же дорожка, покупатели на тех же местах", same and twin._lane_cut
			and twin._lane.size() == s._lane.size(), "клиент %s, хост %s" % [str(_places(twin)), str(_places(s))])
	twin.free()
	_reset()


func _cleanup() -> void:
	_reset()
	for c in _saved:
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, int(_saved[c]))
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
