extends ScenarioBase
## Праздник двора (docs/workers.md, § 3; YardFeast): трата рыбок, которая не кончается. Площадка в небе над
## лагерем, постройки ставит код.
##  * цена — из всех копилок, рыбки на рассвет каждому работнику остаются; мало рыбок и второй раз за
##    смену — отказ, рыбки целы; на следующую смену — снова можно;
##  * ракет с каждым праздником больше, работники радуются, соперничеству и книге рыбок — ничего;
##  * счёт праздников — в сохранении; файл без него и кривой — ноль;
##  * доска: строка-кнопка — когда есть учёный работник и рыбок хватает; тап устраивает праздник и
##    закрывает журнал, чтобы было видно салют;
##  * совет на рассвете — раз в день и пока праздника не было;
##  * работники стоят без дела, а почты нет — доска зовёт поставить почту (FarmBoard._spare_hands).
## Праздник клиента — mp_workers.

const FLOOR_W: int = 40
const PAIL_X: int = 8

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 14)
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR if y <= _o.y else IDs.T.STONE)
			World.set_fluid(Vector2i(x, y), 0)
	stand_at_cell(_o + Vector2i(PAIL_X + 2, 0))
	Game.workers_waiting.clear()
	Game.farm.clear()
	await wait(0.3)
	await _feast()
	_saves()
	await _board()
	_tip()
	_spare()
	_wipe()
	finish()


func _put(kind: String, x: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, _o + Vector2i(x, 0), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _wipe() -> void:
	for c in World.machines.keys():
		if (c as Vector2i).x >= _o.x - 3 and (c as Vector2i).x < _o.x + FLOOR_W + 3 and (c as Vector2i).y <= _o.y + 4:
			var m = World.machines[c]
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(c)
	Game.workers_waiting.clear()


func _hire(x: int, name_i: int, stars: int = 0) -> Workplace:
	var w: Workplace = _put("Basket", x) as Workplace
	w.take_worker(name_i, Game.day_number, w.cell, stars)
	w.state = Workplace.St.IDLE
	w._timer = 1000.0
	return w


func _pail(x: int, fish: int) -> FishPail:
	var p: FishPail = _put("Pail", x) as FishPail
	p.fish = fish
	return p


func _uid() -> int:
	return WormPets.uid_of(player)


func _said(res: Dictionary) -> String:
	return Tr.shown(String(res["text"]))


# ------------------------------------------------------------------ ПРАЗДНИК

func _feast() -> void:
	ok("работников нет — праздновать некому", not bool(YardFeast.hold(player)["ok"]))
	var one: Workplace = _hire(1, 9, 1)
	var two: Workplace = _hire(4, 3)
	var price: int = Balance.YARD_FEAST_PRICE
	var a: FishPail = _pail(PAIL_X, 8)
	var b: FishPail = _pail(PAIL_X + 4, price + 2 - 8 - 1)
	var poor: Dictionary = YardFeast.hold(player)
	ok("рыбок мало на праздник и рассвет — отказ, рыбки целы", not bool(poor["ok"]) and a.fish + b.fish == price + 1
			and _said(poor).contains("мало рыбок"), _said(poor))
	b.fish += 1
	var led0: Array = (Farm.ledger(_uid(), Game.day_number)["now"] as Array).duplicate()
	var got: Dictionary = YardFeast.hold(player)
	ok("праздник: плата из двух копилок, рыбка на рассвет каждому осталась", bool(got["ok"]) and a.fish + b.fish == 2
			and _said(got).contains("Праздников уже: 1"), "%s; осталось %d" % [_said(got), a.fish + b.fish])
	var glad: bool = await wait_until(func() -> bool: return one._pet_t > 0.0 and two._pet_t > 0.0, 2.0)
	ok("работники радуются", glad)
	var shot_from: int = UI.fireworks.stat_launches
	ok("ракеты взлетают одна за другой", await wait_until(func() -> bool: return UI.fireworks.stat_launches >= shot_from + 2, 3.0))
	ok("в книгу рыбок праздник не идёт", Farm.ledger(_uid(), Game.day_number)["now"] == led0)
	a.fish = 30
	var again: Dictionary = YardFeast.hold(player)
	ok("второй раз за смену — отказ, рыбки целы", not bool(again["ok"]) and a.fish == 30 and _said(again).contains("уже был"), _said(again))
	Game.day_number += 1
	ok("новая смена — снова можно", bool(YardFeast.hold(player)["ok"]) and YardFeast.held(_uid()) == 2)
	ok("ракет с каждым праздником больше, но не без конца", YardFeast.shots(1) == YardFeast.SHOTS_MIN
			and YardFeast.shots(2) == YardFeast.SHOTS_MIN + 1 and YardFeast.shots(500) == YardFeast.SHOTS_MAX)
	ok("цена и рассвет полного двора влезают в одну копилку", price + Balance.WORKERS_PER_HERO + Farm.WORKER_STARS.size() <= Balance.PAIL_CAP)
	one.owner_uid = _uid() + 7
	two.owner_uid = _uid() + 7
	Game.day_number += 1
	ok("чужой двор — не мой праздник", not bool(YardFeast.hold(player)["ok"]))
	_wipe()


func _saves() -> void:
	var kept: Dictionary = Farm.clean(Farm.state(_uid()))
	var old: Dictionary = Farm.state(_uid()).duplicate(true)
	old.erase("feasts")
	old["feast_day"] = "вчера"
	var fresh: Dictionary = Farm.clean(old)
	ok("счёт — в сохранении; файл без него и кривой — ноль", int(kept["feasts"]) == 2 and int(kept["feast_day"]) >= 0
			and int(fresh["feasts"]) == 0 and int(fresh["feast_day"]) == -1, "%s / %s" % [kept["feasts"], fresh["feasts"]])


# ------------------------------------------------------------------ ДОСКА

func _row(board: Dictionary) -> Dictionary:
	for s in board["sections"]:
		for r in s["rows"]:
			if String(r["name"]).contains("раздник двора"):
				return r
	return {}


func _board() -> void:
	Game.farm.clear()
	var w: Workplace = _hire(1, 9)
	var pail: FishPail = _pail(PAIL_X, 30)
	ok("никто не учён — сначала учёба, о празднике молчит", _row(FarmBoard.build(player)).is_empty())
	w.skill = 1
	pail.fish = Balance.YARD_FEAST_PRICE
	ok("рыбок не хватает на рассвет — строки нет", _row(FarmBoard.build(player)).is_empty())
	pail.fish = 30
	var row: Dictionary = _row(FarmBoard.build(player))
	ok("хватает — строка-кнопка с ценой", row.get("action", {}) == {"feast": 1} and String(row.get("text", "")).contains("20 рыбок"), str(row))
	var journal: JournalPanel = UI.journal
	journal.open()
	journal.page = JournalPanel.PAGE_FARM
	journal.refresh_board()
	await wait(0.2)
	var at: Vector2 = Vector2.INF
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] == "row" and (line["row"] as Dictionary).get("action", {}).has("feast"):
				at = (placed["rect"] as Rect2).get_center()
		if at != Vector2.INF:
			break
	if at != Vector2.INF:
		for pressed in [true, false]:
			var mouse: InputEventMouseButton = InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.position = at
			mouse.pressed = pressed
			journal._gui_input(mouse)
	ok("тап по ней — праздник, журнал закрыт: видно салют", at != Vector2.INF and pail.fish == 30 - Balance.YARD_FEAST_PRICE and not journal.visible,
			"рыбок %d" % pail.fish)
	var after: Dictionary = _row(FarmBoard.build(player))
	ok("сегодня уже был — строка без кнопки, со счётом", not after.has("action") and String(after.get("text", "")).contains("всего: 1"), str(after))
	journal.close()
	_wipe()


func _tip() -> void:
	Game.farm.clear()
	for key in ["feast_tips", "feast_tip_day"]:
		if player.has_meta(key):
			player.remove_meta(key)
	var w: Workplace = _hire(1, 9, 1)
	var pail: FishPail = _pail(PAIL_X, 0)
	var said: Array = []
	for case in ["мало", "хватает", "тот же день", "был праздник"]:
		UI.hud.clear_notes()
		w.paid_day = -1
		pail.fish = Balance.YARD_FEAST_PRICE + (3 if case == "мало" else 4)
		if case == "был праздник":
			player.set_meta("feast_tip_day", -1)
			Farm.state(_uid())["feasts"] = 1
		w._try_pay()
		said.append(note_has("Устрой праздник двора"))
	ok("совет на рассвете: рыбок с запасом, раз в день и пока праздника не было", said == [false, true, false, false], str(said))
	_wipe()


# ------------------------------------------------------------------ РАБОТНИКИ БЕЗ ДЕЛА

func _spare() -> void:
	var idle: Array = [_hire(1, 9), _hire(4, 3)]
	var stall: Stall = _put("Stall", 14) as Stall
	for w in idle:
		(w as Workplace)._shift_day = Game.day_number
		(w as Workplace)._awake_s = 100.0
		(w as Workplace)._idle_s = 70.0
	var both: String = FarmBoard._spare_hands(idle, stall, null)
	(idle[1] as Workplace)._idle_s = 40.0
	var one: String = FarmBoard._spare_hands(idle, stall, null)
	(idle[1] as Workplace)._idle_s = 70.0
	var pad: MailPad = _put("Mail", 20) as MailPad
	ok("двое без дела, а почты нет — зовёт поставить почту", both.contains("без дела: 2") and both.contains("почтовую площадку"), both)
	ok("один без дела, нет прилавка или почта уже есть — молчит", one == "" and FarmBoard._spare_hands(idle, null, null) == ""
			and pad != null and FarmBoard._spare_hands(idle, stall, pad) == "", one)
