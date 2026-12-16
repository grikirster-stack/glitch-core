extends ScenarioBase
## Заводной котик, этап 3а (ADR-008 § 3.5, docs/clockwork.md): ступеньки и лапы.
## Дорожки в небе справа от лагеря, в два столбца: пол из камня, пульт в начале, котик рядом.
##  * первые семь команд: к «шаг», «кругом», «жди» — «вверх», «вниз», «возьми», «положи»; у каждой
##    свой значок, у каждого отказа — свои слова; слова ленты в файле мира;
##  * «вверх»: на ступеньку в один блок; нет ступеньки, высоко, потолок — «не могу»;
##  * «вниз»: с уступа на пол ниже, не глубже трёх клеток; нет спуска, глубоко, стена — «не могу»;
##  * «возьми»: до четырёх вещей одного вида из сундука перед собой; «положи» — в огонёк;
##    котик идёт сквозь сундук и возвращается к пульту; второй круг — добирает остаток;
##  * приёмник не берёт (не то или полон) — груз остаётся в лапах, лента идёт дальше, в
##    следующий круг котик отдаёт; «на место» возвращает груз в сундук, из которого он взят;
##  * «не могу»: нет сундука, сундук пуст, лапы пусты, некуда положить;
##  * сундук в клетке котика тоже годится; из сундука в сундук; ящик заказа берёт заказанное;
##  * луч: пока котик идёт, новый луч он не слышит; стоит в отказе — луч пускает его снова, и
##    тот же отказ второй раз не звучит;
##  * курьер на мигалке: ходит сам, пока в сундуке есть уголь, встаёт с «сундук пуст» и идёт
##    снова, когда уголь положили;
##  * образец груза: показали котику вещь — «возьми» берёт только такие, даже если первым в
##    сундуке лежит другое; такой вещи нет — «не могу: нет такой вещи» (сундук пуст —
##    по-прежнему «сундук пуст»); образец снят — снова то, что лежит первым; в лапах уже
##    что-то есть — добирает того же; смена образца останавливает программу; курьер с образцом
##    носит из сундука, где лежит всё подряд, только своё; образец в файле мира — ключом
##    предмета, сосед мира снимает чужой образец;
##  * пульт сняли — груз на земле; сохранение и сеть помнят груз и образец; окно: все команды
##    в палитре, строка «в лапах», кнопка «берёт» и выбор образца из рюкзака.

const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const WAIT: int = ClockworkConsole.Cmd.WAIT
const UP: int = ClockworkConsole.Cmd.UP
const DOWN: int = ClockworkConsole.Cmd.DOWN
const TAKE: int = ClockworkConsole.Cmd.TAKE
const PUT: int = ClockworkConsole.Cmd.PUT
const IDLE: int = ClockworkConsole.St.IDLE
const RUN: int = ClockworkConsole.St.RUN
const DONE: int = ClockworkConsole.St.DONE
const FAIL: int = ClockworkConsole.St.FAIL
const COAL: int = IDs.I.COAL
const APPLE: int = IDs.I.APPLE
const STONE: int = IDs.I.STONE
const CARRY: int = Balance.CLOCKWORK_CARRY
const DROP: int = Balance.CLOCKWORK_DROP
## Второй столбец дорожек — на столько клеток правее первого.
const COL: int = 22
## Курьер: сундук перед котиком, огонёк в пяти клетках — туда, отдал, обратно.
const ROUND_TRIP: Array = [TAKE, STEP, STEP, STEP, STEP, PUT, TURN, STEP, STEP, STEP, STEP, TURN]

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 + 34, 6)
	clear_box(_o - Vector2i(4, 4), 48, 40)
	await wait(0.2)
	_data()
	await _up_and_back()
	await _up_refusals()
	await _down()
	await _down_refusals()
	await _carry()
	await _paw_refusals()
	await _own_cell_and_boxes()
	await _busy_and_retry()
	await _courier()
	await _dismantle()
	await _sample()
	_save_net()
	await _window()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var names: Array = Array(ClockworkConsole.CMD_NAME.slice(1))
	ok("первые семь команд котика: к «шаг», «кругом», «жди» — «вверх», «вниз», «возьми», «положи»",
			ClockworkConsole.PALETTE.size() >= 7
			and names.slice(0, 7) == ["шаг", "кругом", "жди", "вверх", "вниз", "возьми", "положи"]
			and ClockworkConsole.GLYPHS.size() == ClockworkConsole.CMD_NAME.size(), str(names))
	var glyphs: Dictionary = {}
	for c in ClockworkConsole.PALETTE:
		glyphs[str(ClockworkConsole.GLYPHS[c])] = true
	ok("у каждой команды свой значок", glyphs.size() == ClockworkConsole.PALETTE.size())
	var words: Dictionary = {}
	for i in range(1, ClockworkConsole.WHY_TEXT.size()):
		words[ClockworkConsole.WHY_TEXT[i]] = true
	ok("у каждого отказа — свои слова", ClockworkConsole.WHY_TEXT.size() == ClockworkConsole.Why.size()
			and words.size() == ClockworkConsole.Why.size() - 1 and not words.has(""), str(ClockworkConsole.WHY_TEXT))
	var m: ClockworkConsole = ClockworkConsole.new()
	m.set_tape([TAKE, STEP, UP, DOWN, PUT])
	ok("лента из новых команд читается словами", m.tape_text() == "возьми, шаг, вверх, вниз, положи", m.tape_text())
	m.free()
	var steps: String = " ".join(ItemNotes.howto(IDs.I.CLOCKWORK))
	ok("«как пользоваться» называет новые команды и сколько вещей в лапах", steps.contains("«Вверх»")
			and steps.contains("«вниз»") and steps.contains("«Возьми»") and steps.contains("«положи»")
			and steps.contains("до %d вещей" % CARRY) and not steps.contains("{"), steps)
	# Лента в файле мира — теми же словами.
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://worlds/clockwork_yard.json"))
	j["structures"][0]["legend"]["C"]["state"]["tape"] = "возьми шаг вверх вниз положи"
	var r: Dictionary = WorldPack.parse(JSON.stringify(j))
	var tape: Array = []
	for s in ((r["pack"] as Dictionary).get("structures", [{}])[0] as Dictionary).get("machines", []):
		if String(s["kind"]) == "Clockwork":
			tape = (s.get("state", {}) as Dictionary).get("tape", [])
	j["structures"][0]["legend"]["C"]["state"]["tape"] = "шаг лети"
	var errors: Array = WorldPack.parse(JSON.stringify(j))["errors"]
	ok("лента в файле мира — теми же словами; чужое слово — ошибка со списком всех команд",
			bool(r["ok"]) and tape == [TAKE, STEP, UP, DOWN, PUT] and not errors.is_empty()
			and String(errors[0]).contains("«лети»") and String(errors[0]).contains("шаг, кругом, жди, вверх, вниз, возьми, положи"),
			"%s | %s" % [str(tape), str(errors)])


# ------------------------------------------------------------------ СТУПЕНЬКИ

func _up_and_back() -> void:
	# Пол в три клетки, дальше — ступенька в блок и верхний пол.
	var m: ClockworkConsole = _track(0, 0, 3)
	for x in range(m.cell.x + 3, m.cell.x + 7):
		World.set_tile(x, m.cell.y, IDs.T.STONE)
	m.set_tape([STEP, UP, STEP])
	m.run()
	await _until_stops(m, 5.0)
	ok("«вверх»: котик поднялся на ступеньку в один блок и идёт дальше по верхнему полу", m.state == DONE
			and m.where() == Vector2i(4, -1) and m.steps == 3, "состояние %d, котик %s" % [m.state, m.where()])
	m.set_tape([TURN, STEP, DOWN, STEP])
	m.run()
	await _until_stops(m, 5.0)
	ok("обратно — «вниз»: с верхнего пола на нижний, и к пульту", m.state == DONE and m.where() == Vector2i(1, 0)
			and m.facing() == -1, "состояние %d, причина %d, котик %s" % [m.state, m.why, m.where()])


func _up_refusals() -> void:
	var m: ClockworkConsole = _track(0, 5, 7)
	m.set_tape([STEP, UP])
	m.run()
	await _until_stops(m, 4.0)
	ok("«вверх» на ровном месте: «не могу: нет ступеньки», клетка ленты и причина записаны", m.state == FAIL
			and m.why == ClockworkConsole.Why.NO_STEP and m.cur == 1 and m.where() == Vector2i(2, 0)
			and m.refusal_text() == "Не могу: нет ступеньки" and m.status_text().contains("«вверх»"),
			"причина %d, клетка ленты %d, котик %s, «%s»" % [m.why, m.cur, m.where(), m.status_text()])
	# Стена в два блока перед котиком.
	var wall: Vector2i = m.cell + Vector2i(3, 0)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	World.set_tile(wall.x, wall.y - 1, IDs.T.STONE)
	m.set_tape([UP])
	m.run()
	await _until_stops(m, 3.0)
	ok("стена в два блока: «высоко»", m.state == FAIL and m.why == ClockworkConsole.Why.HIGH and m.where() == Vector2i(2, 0),
			"причина %d, котик %s" % [m.why, m.where()])
	# Ступенька в блок, но над головой котика блок.
	World.set_tile(wall.x, wall.y - 1, IDs.T.AIR)
	World.set_tile(m.cell.x + 2, m.cell.y - 1, IDs.T.STONE)
	m.run()
	await _until_stops(m, 3.0)
	ok("над котиком блок: «потолок»", m.state == FAIL and m.why == ClockworkConsole.Why.CEIL and m.where() == Vector2i(2, 0),
			"причина %d, котик %s" % [m.why, m.where()])
	World.set_tile(m.cell.x + 2, m.cell.y - 1, IDs.T.AIR)
	m.run()
	await _until_stops(m, 3.0)
	ok("потолок убрали — котик на ступеньке", m.state == DONE and m.where() == Vector2i(3, -1), "котик %s" % m.where())


func _down() -> void:
	# Верхний пол в три клетки, дальше пол на DROP клеток ниже.
	var m: ClockworkConsole = _track(0, 10, 3)
	for x in range(m.cell.x + 3, m.cell.x + 8):
		World.set_tile(x, m.cell.y + 1 + DROP, IDs.T.STONE)
	m.set_tape([STEP, DOWN, STEP])
	m.run()
	await _until_stops(m, 5.0)
	ok("«вниз»: с уступа — на пол тремя клетками ниже, и дальше по нему", m.state == DONE
			and m.where() == Vector2i(4, DROP) and m.steps == 3, "состояние %d, причина %d, котик %s" % [m.state, m.why, m.where()])


func _down_refusals() -> void:
	# Нижний пол — на DROP + 1 клеток ниже: глубже, чем котик спрыгивает.
	var m: ClockworkConsole = _track(0, 17, 3)
	for x in range(m.cell.x + 3, m.cell.x + 8):
		World.set_tile(x, m.cell.y + 2 + DROP, IDs.T.STONE)
	m.set_tape([STEP, DOWN])
	m.run()
	await _until_stops(m, 4.0)
	ok("пол четырьмя клетками ниже: «глубоко», котик остался на краю", m.state == FAIL
			and m.why == ClockworkConsole.Why.DEEP and m.cur == 1 and m.where() == Vector2i(2, 0)
			and m.logic_hint().contains("не могу — глубоко"), "причина %d, котик %s" % [m.why, m.where()])
	m.set_tape([DOWN])
	World.set_tile(m.cell.x + 3, m.cell.y + 1, IDs.T.STONE)
	m.run()
	await _until_stops(m, 3.0)
	ok("впереди ровно: «нет спуска»", m.state == FAIL and m.why == ClockworkConsole.Why.NO_DROP and m.where() == Vector2i(2, 0),
			"причина %d" % m.why)
	World.set_tile(m.cell.x + 3, m.cell.y, IDs.T.STONE)
	m.run()
	await _until_stops(m, 3.0)
	ok("впереди стена: «стена»", m.state == FAIL and m.why == ClockworkConsole.Why.WALL, "причина %d" % m.why)


# ------------------------------------------------------------------ ЛАПЫ

func _carry() -> void:
	var m: ClockworkConsole = _track(COL, 0, 10)
	var box: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	Workplace.stow(box, COAL, 6)
	Workplace.stow(box, APPLE, 3)
	var e: Ember = _receiver(m.cell + Vector2i(6, 0))
	ok("сундук с углём и яблоками — перед котиком, огонёк без угля — в пяти клетках", chest_count(box, COAL) == 6
			and chest_count(box, APPLE) == 3 and e.coal == 0 and m.hold_n == 0 and m.hold_text() == "")
	m.set_tape(ROUND_TRIP)
	m.run()
	var took: bool = await wait_until(func() -> bool: return m.steps >= 1, 3.0)
	ok("«возьми»: в лапах %d вещи одного вида — те, что в сундуке первыми" % CARRY, took and m.hold_id == COAL
			and m.hold_n == CARRY and chest_count(box, COAL) == 6 - CARRY and chest_count(box, APPLE) == 3
			and m.hold_text() == "%s × %d" % [DB.item_name(COAL).to_lower(), CARRY],
			"в лапах %d × %d, в сундуке угля %d, «%s»" % [m.hold_id, m.hold_n, chest_count(box, COAL), m.hold_text()])
	var gave: bool = await wait_until(func() -> bool: return e.coal == CARRY, 5.0)
	ok("«положи»: котик прошёл сквозь сундук, дошёл до огонька и отдал уголь", gave and m.hold_n == 0
			and m.hold_id == IDs.I.NONE and m.where() == Vector2i(5, 0), "угля в огоньке %d, котик %s" % [e.coal, m.where()])
	await _until_stops(m, 6.0)
	ok("и вернулся к пульту — туда же и лицом в ту же сторону", m.state == DONE and m.where() == m.home()
			and m.facing() == m.home_face() and m.steps == ROUND_TRIP.size(), "котик %s, сторона %d" % [m.where(), m.facing()])
	m.run()
	await _until_stops(m, 9.0)
	ok("второй круг: в сундуке оставалось два угля — их и принёс", m.state == DONE and e.coal == 6
			and chest_count(box, COAL) == 0 and m.hold_n == 0, "угля в огоньке %d, в сундуке %d" % [e.coal, chest_count(box, COAL)])
	# Третий круг: в сундуке только яблоки. Огоньку они не нужны — котик несёт их обратно.
	m.run()
	await _until_stops(m, 9.0)
	ok("приёмнику это не нужно — не отказ: лента пройдена, яблоки остались в лапах", m.state == DONE
			and m.hold_id == APPLE and m.hold_n == 3 and chest_count(box, APPLE) == 0 and e.coal == 6 and m.where() == m.home(),
			"состояние %d, причина %d, в лапах %d × %d" % [m.state, m.why, m.hold_id, m.hold_n])
	m.go_home()
	ok("«на место»: груз вернулся в сундук, из которого взят", m.hold_n == 0 and chest_count(box, APPLE) == 3 and m.at_home,
			"в лапах %d, яблок в сундуке %d" % [m.hold_n, chest_count(box, APPLE)])
	# Полный огонёк: уголь остаётся в лапах, а когда место появилось — котик отдаёт.
	_empty(box)
	Workplace.stow(box, COAL, 4)
	e.add_coal(Balance.EMBER_FUEL_MAX)
	m.run()
	await _until_stops(m, 9.0)
	ok("приёмник полон — не отказ: котик вернулся с углём", m.state == DONE and m.hold_id == COAL and m.hold_n == CARRY
			and e.coal == Balance.EMBER_FUEL_MAX and m.where() == m.home(), "в лапах %d, в огоньке %d" % [m.hold_n, e.coal])
	e.coal = Balance.EMBER_FUEL_MAX - 3
	m.run()
	await _until_stops(m, 9.0)
	ok("в следующий круг отдаёт, сколько влезло: три угля — в огонёк, один — в лапах", m.state == DONE
			and e.coal == Balance.EMBER_FUEL_MAX and m.hold_n == 1 and chest_count(box, COAL) == 0,
			"в лапах %d, в огоньке %d, в сундуке %d" % [m.hold_n, e.coal, chest_count(box, COAL)])
	m.go_home()


func _paw_refusals() -> void:
	var m: ClockworkConsole = _track(COL, 4, 8)
	m.set_tape([TAKE])
	m.run()
	await _until_stops(m, 3.0)
	ok("сундука рядом нет: «не могу: нет сундука», котик у пульта", m.state == FAIL and m.why == ClockworkConsole.Why.NO_BOX
			and m.cur == 0 and m.where() == m.home() and m.refusal_text() == "Не могу: нет сундука", "причина %d" % m.why)
	var spec: Dictionary = {"kind": "Clockwork", "dir": 0}
	var broken: bool = not KeeperRules.machine_ok(m, spec)
	var box: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	m.run()
	await _until_stops(m, 3.0)
	ok("сундук пуст: «не могу: сундук пуст»", m.state == FAIL and m.why == ClockworkConsole.Why.EMPTY and m.hold_n == 0
			and m.logic_hint().contains("не могу — сундук пуст"), "причина %d, «%s»" % [m.why, m.logic_hint()])
	ok("для соседа, который держит такую штуку, «нет сундука» — поломка, а «сундук пуст» у пульта — нет: курьер ждёт груза",
			broken and KeeperRules.machine_ok(m, spec))
	m.set_tape([PUT])
	m.run()
	await _until_stops(m, 3.0)
	ok("класть нечего: «не могу: лапы пусты»", m.state == FAIL and m.why == ClockworkConsole.Why.BARE, "причина %d" % m.why)
	# Взял, отвернулся от сундука — класть некуда: позади только сам пульт.
	Workplace.stow(box, APPLE, 2)
	m.set_tape([TAKE, TURN, PUT])
	m.run()
	await _until_stops(m, 4.0)
	ok("класть некуда: «не могу: некуда положить», груз остался в лапах", m.state == FAIL
			and m.why == ClockworkConsole.Why.NOWHERE and m.cur == 2 and m.hold_id == APPLE and m.hold_n == 2
			and chest_count(box, APPLE) == 0, "причина %d, в лапах %d" % [m.why, m.hold_n])
	m.go_home()
	ok("«на место» после отказа: яблоки снова в сундуке, программа сброшена", m.state == IDLE and m.hold_n == 0
			and chest_count(box, APPLE) == 2)


func _own_cell_and_boxes() -> void:
	var m: ClockworkConsole = _track(COL, 8, 8)
	var a: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	var b: Chest = put_machine("Chest", m.cell + Vector2i(4, 0), 0) as Chest
	Workplace.stow(a, STONE, 5)
	# Шаг — в клетку сундука; перед котиком пусто, но сундук в его клетке тоже годится.
	m.set_tape([STEP, TAKE, STEP, PUT])
	m.run()
	await _until_stops(m, 5.0)
	ok("сундук в клетке, где стоит котик, годится; из сундука в сундук — %d вещи" % CARRY, m.state == DONE
			and chest_count(a, STONE) == 5 - CARRY and chest_count(b, STONE) == CARRY and m.hold_n == 0
			and m.where() == Vector2i(3, 0), "причина %d, в первом %d, во втором %d" % [m.why, chest_count(a, STONE), chest_count(b, STONE)])
	# Ящик заказа берёт только заказанное и не больше числа: лишнее остаётся в лапах.
	m.go_home()
	_empty(a)
	Workplace.stow(a, STONE, 4)
	var ob: OrderBox = put_machine("OrderBox", m.cell + Vector2i(4, 0), 0) as OrderBox
	var set_note: String = ob.set_order(0, STONE)
	ob.want_n[0] = 3
	m.run()
	await _until_stops(m, 5.0)
	ok("ящик заказа: заказано три — три и взял, четвёртая вещь осталась в лапах", Tr.shown(set_note).begins_with("Заказ:") and m.state == DONE
			and ob.have(STONE) == 3 and m.hold_id == STONE and m.hold_n == 1, "ответ «%s», в ящике %d, в лапах %d" % [set_note,
			ob.have(STONE), m.hold_n])
	m.go_home()
	ok("«на место»: лишнее — обратно в свой сундук", chest_count(a, STONE) == 1 and m.hold_n == 0)


# ------------------------------------------------------------------ ЛУЧ

## Дорожка: огонёк, рычаг, пульт, котик, сундук. Пока котик идёт, новый луч он не слышит; в
## отказе — слышит и сразу пробует первую команду снова.
func _busy_and_retry() -> void:
	var y: int = _o.y + 25
	for x in range(_o.x, _o.x + 14):
		World.set_tile(x, y + 1, IDs.T.STONE)
	var e: Ember = put_machine("Ember", Vector2i(_o.x, y), 0) as Ember
	e.add_coal(8)
	var lv: Lever = put_machine("Lever", Vector2i(_o.x + 2, y), 0) as Lever
	var m: ClockworkConsole = put_machine("Clockwork", Vector2i(_o.x + 4, y), 0) as ClockworkConsole
	m.set_tape([STEP, STEP, STEP, STEP])
	await _settle()
	lv.set_on(true)
	var started: bool = await wait_until(func() -> bool: return m.state == RUN and m.steps >= 1, 2.0)
	lv.set_on(false)
	await _settle()
	lv.set_on(true)
	await _settle()
	ok("пока котик идёт по ленте, новый луч он не слышит: пуск один", started and m.runs == 1 and m.beam_runs == 1
			and m.state == RUN, "пусков %d, состояние %d" % [m.runs, m.state])
	await _until_stops(m, 5.0)
	ok("и лента пройдена целиком: четыре шага", m.state == DONE and m.where() == Vector2i(5, 0) and m.steps == 4,
			"котик %s, команд %d" % [m.where(), m.steps])
	lv.set_on(false)
	await _settle()
	# Отказ у пульта: сундук перед котиком пуст.
	m.go_home()
	var box: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	m.set_tape([TAKE, STEP])
	lv.set_on(true)
	var failed: bool = await wait_until(func() -> bool: return m.state == FAIL, 2.0)
	ok("луч, сундук пуст: «не могу: сундук пуст»", failed and m.why == ClockworkConsole.Why.EMPTY and m.runs == 2)
	await wait(0.7)
	lv.set_on(false)
	await _settle()
	lv.set_on(true)
	var again: bool = await wait_until(func() -> bool: return m.runs == 3, 2.0)
	ok("стоит в отказе — луч пускает его снова; сундук всё ещё пуст — тот же отказ, и звучит он один раз", again
			and m.state == FAIL and m.why == ClockworkConsole.Why.EMPTY and m.anim < 0.95,
			"пусков %d, состояние %d, вспышка %.2f" % [m.runs, m.state, m.anim])
	lv.set_on(false)
	await _settle()
	Workplace.stow(box, COAL, 2)
	lv.set_on(true)
	await wait_until(func() -> bool: return m.runs == 4, 2.0)
	await _until_stops(m, 4.0)
	ok("в сундук положили уголь — следующий луч, и котик пошёл", m.state == DONE and m.hold_id == COAL and m.hold_n == 2
			and m.where() == Vector2i(2, 0), "состояние %d, в лапах %d, котик %s" % [m.state, m.hold_n, m.where()])
	m.go_home()
	for x in [0, 2, 4, 6]:
		remove_machine(Vector2i(_o.x + x, y))
	await _settle()


## Курьер на мигалке: огонёк, мигалка, пульт, котик, сундук с углём — и огонёк-приёмник.
## Котик ходит сам: мигалка чаще его круга, но ленту не сбивает.
func _courier() -> void:
	var y: int = _o.y + 12
	var x0: int = _o.x + COL
	for x in range(x0, x0 + 14):
		World.set_tile(x, y + 1, IDs.T.STONE)
	var src: Ember = put_machine("Ember", Vector2i(x0, y), 0) as Ember
	src.add_coal(8)
	put_machine("Blinker", Vector2i(x0 + 1, y), 1)
	var m: ClockworkConsole = put_machine("Clockwork", Vector2i(x0 + 2, y), 0) as ClockworkConsole
	var box: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	var e: Ember = _receiver(m.cell + Vector2i(6, 0))
	Workplace.stow(box, COAL, 6)
	m.set_tape(ROUND_TRIP)
	await _settle()
	var first: bool = await wait_until(func() -> bool: return e.coal == CARRY, 12.0)
	ok("мигалка пустила котика: первый круг — четыре угля в огоньке", first and m.beam_runs >= 1,
			"угля %d, пусков по лучу %d" % [e.coal, m.beam_runs])
	var second: bool = await wait_until(func() -> bool: return e.coal == 6, 14.0)
	ok("мигалка мигает чаще, чем идёт круг, но ленту не сбивает: второй круг — ещё два", second
			and chest_count(box, COAL) == 0, "угля %d, пусков %d" % [e.coal, m.runs])
	var waits: bool = await wait_until(func() -> bool: return m.state == FAIL, 10.0)
	ok("уголь кончился: котик стоит у пульта и говорит «сундук пуст»", waits and m.why == ClockworkConsole.Why.EMPTY
			and m.where() == m.home() and m.hold_n == 0, "состояние %d, причина %d, котик %s" % [m.state, m.why, m.where()])
	Workplace.stow(box, COAL, 2)
	var third: bool = await wait_until(func() -> bool: return e.coal == 8, 12.0)
	ok("положили уголь — котик сам пошёл снова", third, "угля %d" % e.coal)
	await _until_stops(m, 6.0)
	for dx in [0, 1, 2, 4, 8]:
		remove_machine(Vector2i(x0 + dx, y))
	await _settle()


func _dismantle() -> void:
	var m: ClockworkConsole = _track(COL, 20, 8)
	var box: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	Workplace.stow(box, APPLE, 3)
	m.set_tape([TAKE])
	m.run()
	await _until_stops(m, 3.0)
	var before: int = _items_of(APPLE)
	var got: int = m.dismantle()
	await wait(0.2)
	ok("пульт сняли с грузом в лапах — груз вернулся в сундук, ничего не пропало", got == IDs.I.CLOCKWORK
			and chest_count(box, APPLE) + _items_of(APPLE) - before == 3, "в сундуке %d, на земле %d" % [chest_count(box, APPLE),
			_items_of(APPLE) - before])
	# Сундука уже нет — груз ложится на землю у пульта.
	var c: ClockworkConsole = _track(COL, 24, 8)
	var box2: Chest = put_machine("Chest", c.cell + Vector2i(2, 0), 0) as Chest
	Workplace.stow(box2, APPLE, 2)
	c.set_tape([TAKE])
	c.run()
	await _until_stops(c, 3.0)
	remove_machine(box2.cell)
	var lying: int = _items_of(APPLE)
	c.go_home()
	await wait(0.2)
	ok("сундука уже нет: «на место» кладёт груз на землю у пульта", c.hold_n == 0 and _items_of(APPLE) - lying == 2,
			"на земле %d" % (_items_of(APPLE) - lying))


# ------------------------------------------------------------------ ОБРАЗЕЦ ГРУЗА

func _sample() -> void:
	var m: ClockworkConsole = _track(COL, 28, 10)
	var box: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	Workplace.stow(box, APPLE, 3)
	Workplace.stow(box, COAL, 6)
	var e: Ember = _receiver(m.cell + Vector2i(6, 0))
	ok("образец не показан: табличек у ленты нет, слов об образце — тоже", m.want_id == IDs.I.NONE and m.want_text() == ""
			and m.want_rect().size == Vector2.ZERO)
	m.set_tape([TAKE])
	var set_ok: bool = m.set_want(COAL)
	m.run()
	await _until_stops(m, 3.0)
	ok("показали уголь: первыми в сундуке лежат яблоки, но «возьми» берёт уголь — %d штуки" % CARRY, set_ok
			and m.state == DONE and m.hold_id == COAL and m.hold_n == CARRY and chest_count(box, APPLE) == 3
			and chest_count(box, COAL) == 6 - CARRY and m.want_text() == DB.item_name(COAL).to_lower(),
			"в лапах %d × %d, яблок %d, угля %d" % [m.hold_id, m.hold_n, chest_count(box, APPLE), chest_count(box, COAL)])
	var plate: Rect2 = m.want_rect()
	var strip: Rect2 = m.tape_rect()
	ok("образец виден у ленты над пультом: табличка слева от неё", plate.size.x >= ClockworkConsole.WANT_PX
			and plate.end.x <= strip.position.x and is_equal_approx(plate.position.y, strip.position.y), "%s | %s" % [plate, strip])
	m.go_home()
	# Такой вещи в сундуке нет — отказ свой, не «сундук пуст».
	var changed: bool = m.set_want(STONE)
	m.run()
	await _until_stops(m, 3.0)
	var spec: Dictionary = {"kind": "Clockwork", "dir": 0}
	ok("показали камень, а его в сундуке нет: «не могу: нет такой вещи», котик у пульта и ничего не взял", changed
			and m.state == FAIL and m.why == ClockworkConsole.Why.NO_SUCH and m.hold_n == 0 and m.where() == m.home()
			and m.refusal_text() == "Не могу: нет такой вещи" and chest_count(box, APPLE) == 3 and chest_count(box, COAL) == 6,
			"причина %d, «%s»" % [m.why, m.refusal_text()])
	ok("для соседа мира это не поломка: курьер ждёт свой груз у пульта", KeeperRules.machine_ok(m, spec))
	var apples: int = chest_count(box, APPLE)
	_empty(box)
	m.run()
	await _until_stops(m, 3.0)
	ok("сундук пуст вовсе — «сундук пуст», как без образца", m.state == FAIL and m.why == ClockworkConsole.Why.EMPTY,
			"причина %d" % m.why)
	Workplace.stow(box, APPLE, apples)
	Workplace.stow(box, COAL, 6)
	# Образец сняли — снова то, что лежит первым.
	var cleared: bool = m.set_want(IDs.I.NONE)
	m.run()
	await _until_stops(m, 3.0)
	ok("образец сняли: «возьми» снова берёт то, что лежит первым, — яблоки", cleared and m.state == DONE
			and m.hold_id == APPLE and m.hold_n == 3 and chest_count(box, COAL) == 6 and m.want_rect().size == Vector2.ZERO,
			"в лапах %d × %d" % [m.hold_id, m.hold_n])
	# В лапах уже яблоки: показали уголь — котик добирает то, что несёт; образец ждёт пустых лап.
	Workplace.stow(box, APPLE, 1)
	m.stop()
	m.set_want(COAL)
	m.run()
	await _until_stops(m, 3.0)
	ok("в лапах уже яблоки: «возьми» добирает их, а не образец", m.state == DONE and m.hold_id == APPLE
			and m.hold_n == CARRY and chest_count(box, COAL) == 6, "в лапах %d × %d" % [m.hold_id, m.hold_n])
	m.go_home()
	# Смена образца — правка программы: она останавливается. Тот же образец и негодная вещь — не правка.
	m.set_tape([WAIT, WAIT, WAIT, WAIT])
	m.run()
	await wait(0.6)
	var ran: bool = m.state == RUN
	var again: bool = m.set_want(COAL)
	var still: bool = m.state == RUN
	var rented: bool = m.set_want(IDs.I.RENT_SKIS)
	var swapped: bool = m.set_want(APPLE)
	ok("показать тот же образец или прокатную вещь — ничего не меняет; новый образец останавливает программу",
			ran and not again and still and not rented and swapped and m.state == IDLE and m.want_id == APPLE,
			"шла %s, тот же %s, прокат %s, новый %s, состояние %d" % [ran, again, rented, swapped, m.state])
	# Курьер с образцом: в сундуке всё подряд, а в огонёк едет только уголь.
	_empty(box)
	Workplace.stow(box, APPLE, 3)
	Workplace.stow(box, COAL, 6)
	m.set_want(COAL)
	m.set_tape(ROUND_TRIP)
	m.run()
	await _until_stops(m, 9.0)
	m.run()
	await _until_stops(m, 9.0)
	ok("курьер с образцом: два круга — шесть углей в огоньке, яблоки в сундуке не тронуты", m.state == DONE
			and e.coal == 6 and chest_count(box, COAL) == 0 and chest_count(box, APPLE) == 3 and m.hold_n == 0,
			"угля в огоньке %d, в сундуке угля %d, яблок %d" % [e.coal, chest_count(box, COAL), chest_count(box, APPLE)])
	m.run()
	await _until_stops(m, 4.0)
	ok("уголь кончился, яблоки остались: котик ждёт у пульта — «нет такой вещи»", m.state == FAIL
			and m.why == ClockworkConsole.Why.NO_SUCH and m.where() == m.home() and KeeperRules.machine_ok(m, spec),
			"причина %d, котик %s" % [m.why, m.where()])
	# Команда окна: образец — вещь из ячейки рюкзака героя; вещь остаётся у него.
	var coal_before: int = player.inv.count_of(COAL)
	player.inv.add(COAL, 5)
	player.inv.add(IDs.I.RENT_SKIS, 1)
	var coal_slot: int = _slot_of(COAL)
	var skis_slot: int = _slot_of(IDs.I.RENT_SKIS)
	var empty_slot: int = _slot_of(IDs.I.NONE)
	m.set_want(IDs.I.NONE)
	var said: String = m.net_cmd(player, ClockworkConsole.ACT_WANT, coal_slot)
	ok("команда окна «образец»: вещь из ячейки рюкзака — образец, сама она остаётся у героя", coal_slot >= 0
			and m.want_id == COAL and Tr.shown(said) == "Котик берёт только: %s." % DB.item_name(COAL).to_lower()
			and player.inv.count_of(COAL) == coal_before + 5, "«%s», ячейка %d" % [said, coal_slot])
	var no_rent: String = m.net_cmd(player, ClockworkConsole.ACT_WANT, skis_slot)
	var no_item: String = m.net_cmd(player, ClockworkConsole.ACT_WANT, empty_slot)
	var far_slot: String = m.net_cmd(player, ClockworkConsole.ACT_WANT, 200)
	ok("прокатную вещь и пустую ячейку котику не показать — образец прежний", m.want_id == COAL
			and no_rent == "Такую вещь котику не показать." and no_item == "В этой ячейке рюкзака пусто."
			and far_slot == "В этой ячейке рюкзака пусто.", "%s | %s | %s" % [no_rent, no_item, far_slot])
	var any: String = m.net_cmd(player, ClockworkConsole.ACT_WANT, ClockworkConsole.WANT_ANY)
	ok("«любое» снимает образец", m.want_id == IDs.I.NONE and any == "Котик берёт то, что лежит в сундуке первым.", any)
	player.inv.remove_id(COAL, 5)
	player.inv.remove_id(IDs.I.RENT_SKIS, 1)
	# Файл мира: образец — ключом предмета; пульту без него записано «образца нет».
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://worlds/clockwork_yard.json"))
	j["structures"][0]["legend"]["C"]["state"]["want"] = "COAL"
	var with_want: Dictionary = WorldPack.parse(JSON.stringify(j))
	var wanted: int = -1
	for s in ((with_want["pack"] as Dictionary).get("structures", [{}])[0] as Dictionary).get("machines", []):
		if String(s["kind"]) == "Clockwork":
			wanted = int((s.get("state", {}) as Dictionary).get("want", -1))
	j["structures"][0]["legend"]["C"]["state"]["want"] = "НЕТ_ТАКОГО"
	var bad: Array = WorldPack.parse(JSON.stringify(j))["errors"]
	j["structures"][0]["legend"]["C"]["state"].erase("want")
	var plain: Dictionary = WorldPack.parse(JSON.stringify(j))
	var default_want: int = -1
	var plain_spec: Dictionary = {}
	for s2 in ((plain["pack"] as Dictionary).get("structures", [{}])[0] as Dictionary).get("machines", []):
		if String(s2["kind"]) == "Clockwork":
			plain_spec = s2
			default_want = int((s2.get("state", {}) as Dictionary).get("want", -1))
	ok("файл мира: образец — ключом предмета; чужой ключ — ошибка словами; пульту без образца записано «образца нет»",
			bool(with_want["ok"]) and wanted == COAL and not bad.is_empty() and String(bad[0]).contains("образец груза")
			and String(bad[0]).contains("«НЕТ_ТАКОГО»") and bool(plain["ok"]) and default_want == IDs.I.NONE,
			"%d | %s | %d" % [wanted, str(bad), default_want])
	# Сосед мира держит свой пульт без образца: игрок показал котику вещь — сосед её снимет.
	var kept: ClockworkConsole = _track(COL, 32, 8)
	World.pack_machine_apply(kept, plain_spec)
	var same_before: bool = World.pack_machine_same(kept, plain_spec)
	kept.set_want(APPLE)
	var differs: bool = not World.pack_machine_same(kept, plain_spec) and not KeeperRules.machine_ok(kept, plain_spec)
	World.pack_machine_apply(kept, plain_spec)
	ok("пульт соседа мира: чужой образец — «перенастроили», сосед возвращает как в файле", same_before and differs
			and kept.want_id == IDs.I.NONE and World.pack_machine_same(kept, plain_spec),
			"до %s, после чужого образца отличается %s, образец %d" % [same_before, differs, kept.want_id])


# ------------------------------------------------------------------ СОХРАНЕНИЕ, СЕТЬ, ОКНО

func _save_net() -> void:
	var m: ClockworkConsole = _track(0, 28, 8)
	m.set_tape([TAKE, STEP, PUT])
	m.hold_id = COAL
	m.hold_n = 3
	m.hold_from = m.cell + Vector2i(2, 0)
	m.want_id = APPLE
	m.run()
	m._refuse(ClockworkConsole.Why.NOWHERE)
	var st: Dictionary = m.save_state()
	ok("сохранение помнит груз, сундук, из которого он взят, и образец", st.get("hold") == [COAL, 3]
			and st.get("hold_from") == m.cell + Vector2i(2, 0) and int(st.get("why", -1)) == ClockworkConsole.Why.NOWHERE
			and int(st.get("want", -1)) == APPLE, str(st))
	var copy: ClockworkConsole = ClockworkConsole.new()
	copy.load_state(st)
	ok("загрузка: тот же груз, та же причина отказа, тот же образец", copy.hold_id == COAL and copy.hold_n == 3
			and copy.hold_from == m.hold_from and copy.why == ClockworkConsole.Why.NOWHERE and copy.state == FAIL
			and copy.want_id == APPLE)
	copy.load_state({"kind": "Clockwork", "cell": Vector2i.ZERO, "dir": 0, "hold": [99999, 3], "want": 99999})
	var no_item: bool = copy.hold_n == 0 and copy.want_id == IDs.I.NONE
	copy.load_state({"kind": "Clockwork", "cell": Vector2i.ZERO, "dir": 0, "hold": [COAL, 99], "why": 99,
			"want": IDs.I.RENT_SKIS})
	ok("кривая запись: чужой вещи в лапах и в образце нет, лишнее обрезано, причина — в пределах списка, прокатная вещь — не образец",
			no_item and copy.hold_n == CARRY and copy.why == ClockworkConsole.WHY_TEXT.size() - 1
			and copy.want_id == IDs.I.NONE, "в лапах %d, причина %d, образец %d" % [copy.hold_n, copy.why, copy.want_id])
	copy.load_state({"kind": "Clockwork", "cell": Vector2i.ZERO, "dir": 0})
	ok("файл без образца (прежние версии) — образца нет", copy.want_id == IDs.I.NONE and copy.save_state().get("want") == IDs.I.NONE)
	copy.free()
	var twin: ClockworkConsole = ClockworkConsole.new()
	var pack: PackedByteArray = m.net_state()
	var used: int = twin.apply_net_state(pack)
	ok("net_state: хвост — %d байт и байт краски; до клиента доезжают груз, образец и причина отказа" % (ClockworkConsole.NET_TAIL + Balance.CLOCKWORK_TAPE),
			used == pack.size() and pack.size() == MachineBase.NET_BASE_BYTES + ClockworkConsole.NET_TAIL + Balance.CLOCKWORK_TAPE + 1
			and ClockworkConsole.NET_TAIL == 13 and twin.hold_id == COAL and twin.hold_n == 3 and twin.want_id == APPLE
			and twin.why == ClockworkConsole.Why.NOWHERE and twin.state == FAIL
			and twin.tape_text() == "возьми, шаг, положи", "%d из %d, в лапах %d × %d, образец %d, причина %d" % [used, pack.size(),
			twin.hold_id, twin.hold_n, twin.want_id, twin.why])
	m.hold_n = 0
	m.hold_id = IDs.I.NONE
	m.want_id = IDs.I.NONE
	twin.apply_net_state(m.net_state())
	ok("лапы опустели, образец сняли — и у клиента тоже", twin.hold_n == 0 and twin.hold_id == IDs.I.NONE
			and twin.want_id == IDs.I.NONE)
	twin.free()
	m.stop()


func _window() -> void:
	var m: ClockworkConsole = _track(0, 31, 8)
	stand_at_cell(m.cell)
	await wait(0.2)
	UI.open_clockwork(m)
	var w: ClockworkPanel = UI.clockwork
	var bs: Dictionary = w.buttons()
	var all: bool = true
	for c in ClockworkConsole.PALETTE:
		all = all and bs.has("cmd:%d" % c)
	ok("в палитре окна — все команды котика", w.visible and all, str(bs.keys()))
	for name in ["cmd:%d" % TAKE, "cmd:%d" % STEP, "cmd:%d" % UP, "cmd:%d" % DOWN, "cmd:%d" % PUT]:
		w.press(name)
	ok("новые команды встают в ленту, как прежние", m.tape_text() == "возьми, шаг, вверх, вниз, положи" and w.caret == 5,
			m.tape_text())
	m.hold_id = COAL
	m.hold_n = 2
	ok("строка состояния окна говорит, что у котика в лапах", w.status_line().contains("В лапах: %s × 2" % DB.item_name(COAL).to_lower()),
			w.status_line())
	m.hold_n = 0
	m.hold_id = IDs.I.NONE
	ok("лапы пусты — строка об этом молчит", not w.status_line().contains("В лапах"), w.status_line())
	# Кнопка «берёт»: образец груза выбирают из рюкзака героя.
	var coal_name: String = DB.item_name(COAL).to_lower()
	var coal_was: int = player.inv.count_of(COAL)
	player.inv.add(COAL, 3)
	player.inv.add(APPLE, 2)
	player.inv.add(IDs.I.RENT_SKIS, 1)
	ok("в окне есть кнопка «берёт»; образца нет — на ней «любое»", w.buttons().has("want") and w.want_label() == "БЕРЁТ: ЛЮБОЕ"
			and not w.picking and not w.buttons().has("pick:any"), w.want_label())
	w.press("want")
	var shown: Array = []
	for e in w.choices():
		shown.append(int(e["id"]))
	var pbs: Dictionary = w.buttons()
	ok("«берёт» открывает выбор: «любое» и по клетке на каждый вид вещей из рюкзака; прокатной вещи в выборе нет",
			w.picking and shown[0] == IDs.I.NONE and shown.count(COAL) == 1 and shown.has(APPLE)
			and not shown.has(IDs.I.RENT_SKIS) and pbs.has("pick:any") and pbs.has("pick:%d" % _slot_of(COAL)), str(shown))
	w.click((pbs["pick:%d" % _slot_of(COAL)] as Rect2).get_center())
	ok("тап по углю: «возьми» берёт только уголь, выбор закрылся, уголь остался в рюкзаке", m.want_id == COAL
			and not w.picking and player.inv.count_of(COAL) == coal_was + 3 and w.want_label() == "БЕРЁТ: %s" % coal_name
			and w.status_line().contains("Берёт только: %s." % coal_name) and w.note == "Котик берёт только: %s." % coal_name,
			"%s | %s" % [w.want_label(), w.note])
	player.inv.remove_id(COAL, player.inv.count_of(COAL))
	w.press("want")
	var with_now: Array = w.choices()
	ok("показанный образец виден в выборе, даже когда такой вещи в рюкзаке уже нет", w.picking and with_now.size() >= 2
			and String(with_now[1]["name"]) == "pick:now" and int(with_now[1]["id"]) == COAL, str(with_now))
	var frame: Rect2 = w.buttons()["pick:box"]
	w.click(frame.position - Vector2(6.0, 6.0))
	ok("тап мимо рамки закрывает выбор, образец прежний", not w.picking and m.want_id == COAL)
	w.press("want")
	w.click((w.buttons()["pick:any"] as Rect2).get_center())
	ok("«любое» снимает образец: на кнопке снова «любое», строка состояния об образце молчит", m.want_id == IDs.I.NONE
			and not w.picking and w.want_label() == "БЕРЁТ: ЛЮБОЕ" and not w.status_line().contains("Берёт только"),
			"%s | %s" % [w.want_label(), w.status_line()])
	player.inv.remove_id(APPLE, 2)
	player.inv.remove_id(IDs.I.RENT_SKIS, 1)
	if coal_was > 0:
		player.inv.add(COAL, coal_was)
	w.press("close")
	# Стоя команды идут в два ряда: кнопки не мельче пальца и подписи не теснятся.
	var tall: Dictionary = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), ClockworkPanel.MIN_TALL), true, true)
	var up: Rect2 = tall["cmd:%d" % UP]
	var take: Rect2 = tall["cmd:%d" % TAKE]
	ok("стоя палитра — в два ряда по %d кнопок: как ходить — и что делать" % ClockworkPanel.TALL_COLS, take.position.y > up.position.y
			and (tall["cmd:%d" % STEP] as Rect2).position.y == up.position.y and up.size.x >= 88.0, "%s | %s" % [up, take])
	var wide: Dictionary = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), ClockworkPanel.MIN_DESK), false, false)
	var font: Font = ThemeDB.fallback_font
	var tight: Array = []
	for c in ClockworkConsole.PALETTE + ClockworkConsole.BLOCKS:
		var label: float = font.get_string_size(ClockworkConsole.CMD_NAME[c], HORIZONTAL_ALIGNMENT_LEFT, -1, int(UI.FONT["small"])).x
		if label > (wide["cmd:%d" % c] as Rect2).size.x - 4.0:
			tight.append(ClockworkConsole.CMD_NAME[c])
	for pair in [["erase", "убрать"], ["clear", "очистить"], ["home", "НА МЕСТО"], ["slow", "МЕДЛЕННО: НЕТ"]]:
		var label2: float = font.get_string_size(String(pair[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(UI.FONT["small"])).x
		if label2 > (wide[pair[0]] as Rect2).size.x - 4.0:
			tight.append(String(pair[1]))
	ok("лёжа в самом узком окне подписи кнопок помещаются: оба ряда палитры, «на место» и «медленно»", tight.is_empty(),
			str(tight))
	# «Берёт»: лёжа — в заголовке между названием и крестиком (левее неё — «карты»), стоя —
	# своим рядом.
	var title_w: float = font.get_string_size("ЗАВОДНОЙ КОТИК", HORIZONTAL_ALIGNMENT_LEFT, -1,
			int(UI.FONT["title"]) - 6).x
	var head_ok: bool = true
	var head_note: Array = []
	for lay in [[ClockworkPanel.MIN_DESK, false], [ClockworkPanel.MIN_WIDE, true]]:
		var bs2: Dictionary = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), lay[0]), false, bool(lay[1]))
		var want_r: Rect2 = bs2["want"]
		var room: float = (bs2["cards"] as Rect2).position.x - 10.0 - 28.0
		head_note.append("названию %.0f из %.0f px" % [title_w, room])
		head_ok = head_ok and want_r.end.x <= (bs2["close"] as Rect2).position.x - 8.0 and title_w <= room \
				and want_r.size.x >= 180.0 and want_r.size.y >= 36.0
	ok("лёжа «берёт» стоит в заголовке: названию окна места хватает, до крестика — зазор", head_ok, str(head_note))
	var want_t: Rect2 = tall["want"]
	var status_t: Rect2 = tall["status"]
	ok("стоя «берёт» — отдельный ряд под «убрать» и «очистить»; строке состояния остаётся три строки",
			want_t.position.y > (tall["erase"] as Rect2).end.y and (tall["run"] as Rect2).position.y > want_t.end.y
			and want_t.size.y >= 48.0 and status_t.size.y >= 3.0 * font.get_height(int(UI.FONT["body"])),
			"%s, состоянию %.0f px" % [want_t, status_t.size.y])
	# Выбор образца: шестнадцать клеток помещаются в окно при любой раскладке.
	var many: Array = []
	for i in ClockworkPanel.PICK_MAX + 1:
		many.append({"name": "pick:%d" % i, "id": COAL, "slot": i})
	var fits: bool = true
	var cells: Array = []
	for lay2 in [[ClockworkPanel.MIN_DESK, false], [ClockworkPanel.MIN_WIDE, false], [ClockworkPanel.MIN_TALL, true]]:
		var pr: Rect2 = Rect2(Vector2(10.0, 10.0), lay2[0])
		var pl: Dictionary = ClockworkPanel.pick_layout(pr, bool(lay2[1]), many)
		var frame2: Rect2 = pl["pick:box"]
		fits = fits and pr.encloses(frame2) and pl.size() == many.size() + 1
		for e2 in many:
			var cell: Rect2 = pl[String(e2["name"])]
			fits = fits and frame2.encloses(cell) and cell.size.x >= 60.0
		cells.append("%.0f × %.0f" % [(pl["pick:0"] as Rect2).size.x, (pl["pick:0"] as Rect2).size.y])
	ok("выбор образца: «любое» и %d вещей помещаются в окно лёжа и стоя, клетка не уже 60 px" % ClockworkPanel.PICK_MAX,
			fits, str(cells))


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Дорожка: пол длиной n клеток в столбце col и ряду row площадки, пульт — в её первой клетке.
func _track(col: int, row: int, n: int) -> ClockworkConsole:
	var y: int = _o.y + row
	for x in range(_o.x + col, _o.x + col + n):
		World.set_tile(x, y + 1, IDs.T.STONE)
	return put_machine("Clockwork", Vector2i(_o.x + col, y), 0) as ClockworkConsole


func _until_stops(m: ClockworkConsole, timeout: float) -> void:
	await wait_until(func() -> bool: return m.state != RUN, timeout)


## Луч перестроен и такт логики прошёл: вход пульта — свежий.
func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.3)


## Огонёк-приёмник: один уголь в нём уже горит, поэтому в тени и ночью он не берёт следующий
## из топки — и число угля в топке (coal) в проверках точное.
func _receiver(c: Vector2i) -> Ember:
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.burn_left = Balance.EMBER_COAL_SECONDS
	return e


func _empty(box: Chest) -> void:
	for s in box.slots:
		if not s.is_empty():
			s.take(s.count)


## Ячейка рюкзака героя с вещью id (IDs.I.NONE — первая пустая; −1 — нет такой).
func _slot_of(id: int) -> int:
	for i in player.inv.slots.size():
		var st: ItemStack = player.inv.slots[i]
		if id == IDs.I.NONE and (st == null or st.is_empty()):
			return i
		if id != IDs.I.NONE and st != null and not st.is_empty() and st.id == id:
			return i
	return -1


## Сколько предмета id лежит на земле.
func _items_of(id: int) -> int:
	var n: int = 0
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and c.item_id == id and not c.is_queued_for_deletion():
				n += c.count
	return n
