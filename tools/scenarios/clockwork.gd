extends ScenarioBase
## Заводной котик, этапы 1 и 4 (ADR-008, docs/clockwork.md): пульт, лента, котик-исполнитель и лучи.
## Дорожки в небе над лагерем: пол из камня, пульт в начале, котик рядом.
##  * рецепт руками, раздел «Логика», описание предмета и «как пользоваться»;
##  * лента: вставить, убрать, очистить; шестнадцать клеток, не больше; чужую команду не взять;
##  * лента выполняется по порядку, по команде за такт: «шаг», «кругом», «жди»;
##  * «не могу»: стена, обрыв, поводок — команда не выполняется, программа стоит и себя не чинит;
##  * «пуск» читает ленту с первой клетки, а котик идёт оттуда, где стоит; «стоп» и «на место»;
##    правка ленты останавливает программу;
##  * «медленно» — такт вдвое длиннее; пол убрали — котик опускается на пол ниже;
##  * ПКМ — котик с другой стороны пульта; сбоку не встать — он у самого пульта;
##  * сохранение посреди программы: после загрузки она продолжается с той же клетки;
##  * по сети: хвост net_state — где котик, куда смотрит, клетка ленты, отказ и сама лента;
##    команды окна — «клетка, действие, аргумент»;
##  * окно: палитра, курсор, «убрать», «очистить», пуск закрывает окно; подсказки плашки;
##  * этап 4, лучи: луч зажёгся — «пуск» (по фронту, пустую ленту не пускает); пульт в горящем
##    луче и загруженный сами не стартуют; заводной котик нажимает плитку, а луч сквозь неё
##    заводит второй пульт.

const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const WAIT: int = ClockworkConsole.Cmd.WAIT
const IDLE: int = ClockworkConsole.St.IDLE
const RUN: int = ClockworkConsole.St.RUN
const DONE: int = ClockworkConsole.St.DONE
const FAIL: int = ClockworkConsole.St.FAIL

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 6)
	clear_box(_o - Vector2i(4, 4), 48, 56)
	await wait(0.2)
	_data()
	_tape()
	await _in_order()
	await _refusals()
	await _leash()
	await _stop_home_edit()
	await _slow_and_fall()
	_sides()
	await _beam_run()
	await _cat_on_plate()
	await _save_load()
	_net()
	await _window()
	_layouts()
	_hints()
	clear_input()
	finish()


func _data() -> void:
	var recipe: Dictionary = DB.find_recipe_for(IDs.I.CLOCKWORK)
	ok("у пульта есть рецепт руками: 2 меди, железо, стекло, кристалл", not recipe.is_empty()
			and recipe.get("in", {}) == {IDs.I.COPPER_INGOT: 2, IDs.I.IRON_INGOT: 1, IDs.I.GLASS: 1, IDs.I.CRYSTAL: 1},
			str(recipe.get("in", {})))
	ok("пульт — в разделе «Логика», у предмета есть описание и «как пользоваться»",
			CraftCats.of(IDs.I.CLOCKWORK) == CraftCats.LOGIC and ItemNotes.about(IDs.I.CLOCKWORK) != ""
			and ItemNotes.has_howto(IDs.I.CLOCKWORK))
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.CLOCKWORK)
	ok("в шагах «как пользоваться» числа подставлены из баланса", " ".join(steps).contains("0,5 с")
			and " ".join(steps).contains("%d клеток" % Balance.CLOCKWORK_LEASH) and not " ".join(steps).contains("{"),
			" | ".join(steps))
	ok("предмет ставит постройку «Clockwork»", MachineBase.machine_item_id("Clockwork") == IDs.I.CLOCKWORK)


func _tape() -> void:
	var m: ClockworkConsole = ClockworkConsole.new()
	ok("новая лента пуста, клеток — %d" % Balance.CLOCKWORK_TAPE, m.tape_len() == 0
			and m.tape.size() == Balance.CLOCKWORK_TAPE)
	m.insert_cmd(0, STEP)
	m.insert_cmd(1, TURN)
	m.insert_cmd(1, WAIT)
	m.insert_cmd(99, STEP)
	ok("вставка: перед клеткой, а дальше конца — в конец", m.tape_text() == "шаг, жди, кругом, шаг", m.tape_text())
	ok("команды, которой у котика нет, на ленту не поставить", not m.insert_cmd(0, ClockworkConsole.byte_of(ClockworkConsole.Cmd.size()))
			and not m.insert_cmd(0, 0) and m.tape_len() == 4)
	m.erase_cmd(1)
	ok("убрать клетку: лента смыкается", m.tape_text() == "шаг, кругом, шаг" and not m.erase_cmd(7), m.tape_text())
	for i in 20:
		m.insert_cmd(0, WAIT)
	ok("на ленте не больше %d команд" % Balance.CLOCKWORK_TAPE, m.tape_len() == Balance.CLOCKWORK_TAPE
			and not m.insert_cmd(0, STEP))
	m.clear_tape()
	ok("очистить: лента пуста", m.tape_len() == 0 and m.tape_text() == "")
	m.free()


func _in_order() -> void:
	var m: ClockworkConsole = _track(0, 8)
	ok("новый пульт: лента пуста, котик стоит рядом и смотрит вправо", m.tape_len() == 0 and m.state == IDLE
			and m.where() == Vector2i(1, 0) and m.facing() == 1 and m.cat_cell() == m.cell + Vector2i(1, 0))
	ok("пустую ленту не запустить", not m.run() and m.state == IDLE)
	m.set_tape([STEP, STEP, TURN, STEP, WAIT])
	var t0: float = now_proc()
	ok("пуск", m.run() and m.state == RUN and m.runs == 1)
	var seen: Array = await _trace(m, 8.0)
	var took: float = now_proc() - t0
	ok("лента выполняется по порядку: шаг, шаг, кругом, шаг, жди",
			seen == [[0, 2, 1], [1, 3, 1], [2, 3, -1], [3, 2, -1], [4, 2, -1]], str(seen))
	ok("готово: котик там, куда привела лента, — в двух клетках от пульта, смотрит влево", m.state == DONE
			and m.where() == Vector2i(2, 0) and m.facing() == -1 and m.steps == 5 and m.cur == -1,
			"состояние %d, клетка %s, команд %d" % [m.state, m.where(), m.steps])
	ok("команда — такт %.1f с: пять команд за 2,5–3,6 с" % Balance.CLOCKWORK_TICK, took > 2.4 and took < 3.7, "%.2f с" % took)
	ok("строка состояния: готово", m.status_text().begins_with("готово") and m.logic_hint().contains("готово"),
			m.status_text())


func _refusals() -> void:
	# Стена: блок на пути, в третьей клетке от пульта.
	var m: ClockworkConsole = _track(4, 8)
	var wall: Vector2i = m.cell + Vector2i(3, 0)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	m.set_tape([STEP, STEP, STEP, STEP])
	m.run()
	await _until_stops(m, 6.0)
	ok("стена: шаг сделан, второй — «не могу», клетка ленты и причина записаны", m.state == FAIL
			and m.why == ClockworkConsole.Why.WALL and m.cur == 1 and m.where() == Vector2i(2, 0) and m.steps == 1,
			"состояние %d, причина %d, клетка ленты %d, котик %s" % [m.state, m.why, m.cur, m.where()])
	ok("плашка и строка состояния называют причину и команду", m.logic_hint().contains("не могу — стена")
			and m.status_text().contains("команда 2") and m.status_text().contains("«шаг»"), m.status_text())
	await wait(1.2)
	ok("программа себя не чинит: котик стоит и ждёт автора", m.state == FAIL and m.where() == Vector2i(2, 0))
	World.set_tile(wall.x, wall.y, IDs.T.AIR)
	m.run()
	await _until_stops(m, 6.0)
	ok("стену убрали, «пуск»: лента — с первой клетки, котик — оттуда, где стоял", m.state == DONE
			and m.where() == Vector2i(6, 0) and m.steps == 4, "котик %s" % m.where())
	# Обрыв: пол кончается за четвёртой клеткой.
	var c: ClockworkConsole = _track(8, 4)
	c.set_tape([STEP, STEP, STEP, STEP])
	c.run()
	await _until_stops(c, 6.0)
	ok("обрыв: в пустоту котик не шагает", c.state == FAIL and c.why == ClockworkConsole.Why.CLIFF and c.cur == 2
			and c.where() == Vector2i(3, 0), "причина %d, клетка ленты %d, котик %s" % [c.why, c.cur, c.where()])
	ok("плашка: не могу — обрыв", c.logic_hint().contains("не могу — обрыв"), c.logic_hint())


func _leash() -> void:
	var m: ClockworkConsole = _track(12, 20)
	var tape: Array = []
	for i in Balance.CLOCKWORK_TAPE:
		tape.append(STEP)
	m.set_tape(tape)
	m.run()
	await _until_stops(m, 12.0)
	var far: int = Balance.CLOCKWORK_LEASH
	ok("поводок: дальше %d клеток от пульта котик не отходит" % far, m.state == FAIL
			and m.why == ClockworkConsole.Why.LEASH and m.where() == Vector2i(far, 0) and m.cur == far - 1,
			"причина %d, клетка ленты %d, котик %s" % [m.why, m.cur, m.where()])


func _stop_home_edit() -> void:
	var m: ClockworkConsole = _track(16, 10)
	m.set_tape([STEP, STEP, STEP, STEP, STEP, STEP])
	m.run()
	await wait_until(func() -> bool: return m.steps >= 2, 4.0)
	m.stop()
	var at: Vector2i = m.where()
	await wait(0.8)
	ok("стоп: программа остановилась, котик остался, где стоял", m.state == IDLE and m.where() == at
			and at == Vector2i(3, 0) and m.cur == -1, "котик %s" % at)
	m.go_home()
	ok("на место: котик у пульта и смотрит вправо", m.at_home and m.where() == Vector2i(1, 0) and m.facing() == 1)
	var ride: Array = _ride(m)
	ok("на место он едет вперёд: с каждым кадром ближе к пульту", ride.size() == 5 and ride[0] > 24.0 and ride[4] == 0.0
			and ride[1] < ride[0] and ride[2] < ride[1] and ride[3] < ride[2], str(ride))
	m.run()
	await wait_until(func() -> bool: return m.steps >= 1, 3.0)
	m.erase_cmd(0)
	ok("правка ленты останавливает программу", m.state == IDLE and m.tape_len() == 5 and m.cur == -1)
	await wait(0.8)
	ok("и котик больше не идёт", m.where() == Vector2i(2, 0), "котик %s" % m.where())


## Сколько котику осталось ехать, пока он едет: в начале пути, на четверти, на середине, на трёх четвертях, в конце.
func _ride(m: ClockworkConsole) -> Array:
	var out: Array = []
	for share in [0.0, 0.25, 0.5, 0.75, 1.0]:
		m._slide = share
		out.append(m._cat_px().distance_to(m._cat_stand()))
	return out


func _slow_and_fall() -> void:
	var m: ClockworkConsole = _track(20, 8)
	m.slow = true
	m.set_tape([STEP, STEP])
	var t0: float = now_proc()
	m.run()
	await _until_stops(m, 6.0)
	var took: float = now_proc() - t0
	ok("медленно: такт — %.0f с, две команды за 2–3,4 с" % Balance.CLOCKWORK_TICK_SLOW, took > 1.9 and took < 3.5
			and m.where() == Vector2i(3, 0), "%.2f с" % took)
	# Нижний пол — на три клетки ниже; пол под котиком убирают.
	m.slow = false
	for x in range(m.cell.x, m.cell.x + 8):
		World.set_tile(x, m.cell.y + 4, IDs.T.STONE)
	World.set_tile(m.cell.x + 3, m.cell.y + 1, IDs.T.AIR)
	m.set_tape([WAIT])
	m.run()
	await _until_stops(m, 4.0)
	ok("пол из-под котика убрали — он опустился на пол ниже", m.where() == Vector2i(3, 3) and m.state == DONE,
			"котик %s" % m.where())
	m.set_tape([STEP])
	m.run()
	await _until_stops(m, 4.0)
	ok("и идёт дальше уже по нему", m.where() == Vector2i(4, 3) and m.state == DONE, "котик %s" % m.where())


func _sides() -> void:
	var y: int = _o.y + 26
	for x in range(_o.x, _o.x + 9):
		World.set_tile(x, y + 1, IDs.T.STONE)
	var m: ClockworkConsole = put_machine("Clockwork", Vector2i(_o.x + 4, y), 1) as ClockworkConsole
	ok("повёрнутый пульт: котик слева и смотрит влево", m.where() == Vector2i(-1, 0) and m.facing() == -1)
	m.set_tape([STEP])
	m.run()
	m._left = 0.0
	m._advance()
	ok("его «шаг» — влево", m.where() == Vector2i(-2, 0), "котик %s" % m.where())
	m.turn()
	ok("ПКМ: котик справа, смотрит вправо, программа остановлена", m.dir == 0 and m.where() == Vector2i(1, 0)
			and m.facing() == 1 and m.state == IDLE and m.at_home)
	World.set_tile(m.cell.x + 1, y, IDs.T.STONE)
	ok("сбоку не встать — котик у самого пульта", m.where() == Vector2i.ZERO)
	ok("и шагнуть ему некуда: стена", m.step_block(m.cell + Vector2i(1, 0)) == ClockworkConsole.Why.WALL)
	World.set_tile(m.cell.x + 1, y, IDs.T.AIR)
	ok("освободили — снова рядом", m.where() == Vector2i(1, 0))


## Этап 4: луч в пульт — «пуск». Дорожка: огонёк, рычаг, пульт; котик — справа от пульта.
func _beam_run() -> void:
	var y: int = _o.y + 46
	for x in range(_o.x, _o.x + 14):
		World.set_tile(x, y + 1, IDs.T.STONE)
	var e: Ember = put_machine("Ember", Vector2i(_o.x, y), 0) as Ember
	e.add_coal(8)
	var lv: Lever = put_machine("Lever", Vector2i(_o.x + 2, y), 0) as Lever
	var cc: Vector2i = Vector2i(_o.x + 4, y)
	var m: ClockworkConsole = put_machine("Clockwork", cc, 0) as ClockworkConsole
	m.set_tape([STEP, STEP])
	await _settle()
	ok("рычаг выключен: луча в пульте нет, котик ждёт", not m.beam_lit() and m.state == IDLE and m.runs == 0)
	lv.set_on(true)
	var started: bool = await wait_until(func() -> bool: return m.state == RUN, 1.5)
	ok("луч зажёгся — это «пуск»", started and m.beam_lit() and m.runs == 1 and m.beam_runs == 1,
			"состояние %d, пусков %d, из них по лучу %d" % [m.state, m.runs, m.beam_runs])
	await _until_stops(m, 4.0)
	ok("лента по лучу выполнена, как от кнопки: два шага", m.state == DONE and m.where() == Vector2i(3, 0),
			"состояние %d, котик %s" % [m.state, m.where()])
	await wait(0.8)
	ok("луч горит дальше — второго пуска нет", m.beam_lit() and m.state == DONE and m.runs == 1)
	lv.set_on(false)
	await _settle()
	ok("луч погас — котик стоит, где стоял", not m.beam_lit() and m.state == DONE and m.where() == Vector2i(3, 0))
	lv.set_on(true)
	started = await wait_until(func() -> bool: return m.runs == 2, 1.5)
	await _until_stops(m, 4.0)
	ok("погас и зажёгся — ещё пуск: лента с первой клетки, котик — с места", started and m.beam_runs == 2
			and m.state == DONE and m.where() == Vector2i(5, 0), "пусков %d, котик %s" % [m.runs, m.where()])
	# Пустая лента: луч её не пускает, счётчики стоят.
	lv.set_on(false)
	m.go_home()
	m.clear_tape()
	await _settle()
	lv.set_on(true)
	await _settle()
	await wait(0.5)
	ok("пустую ленту луч не пускает", m.beam_lit() and m.state == IDLE and m.runs == 2 and m.beam_runs == 2)
	# Пульт поставили в уже горящий луч: сам не стартует — как защёлка.
	remove_machine(cc)
	await _settle()
	var late: ClockworkConsole = put_machine("Clockwork", cc, 0) as ClockworkConsole
	late.set_tape([STEP])
	await _settle()
	await wait(0.6)
	ok("пульт поставили в горящий луч — сам он не стартует", late.beam_lit() and late.state == IDLE and late.runs == 0,
			"луч %s, состояние %d, пусков %d" % [late.beam_lit(), late.state, late.runs])
	# Загрузка: запись пульта читается при горящем луче — пуска нет, пока луч не зажгут заново.
	late.load_state(late.save_state())
	await _settle()
	await wait(0.6)
	ok("загруженный пульт в горящем луче — тоже", late.beam_lit() and late.state == IDLE and late.runs == 0
			and late.tape_text() == "шаг", "состояние %d, пусков %d" % [late.state, late.runs])
	lv.set_on(false)
	await _settle()
	lv.set_on(true)
	started = await wait_until(func() -> bool: return late.runs == 1, 1.5)
	await _until_stops(late, 3.0)
	ok("а новый фронт его пускает", started and late.beam_runs == 1 and late.where() == Vector2i(2, 0))
	for x in [0, 2, 4]:
		remove_machine(Vector2i(_o.x + x, y))
	await _settle()


## Этап 4: заводной котик нажимает плитку. Дорожка: пульт, огонёк, плитка, второй пульт. Первый
## котик едет на плитку сквозь огонёк (постройка ему не стена), луч проходит плитку и заводит
## второй пульт: «один робот дал сигнал другому».
func _cat_on_plate() -> void:
	var y: int = _o.y + 49
	for x in range(_o.x, _o.x + 14):
		World.set_tile(x, y + 1, IDs.T.STONE)
	var a: ClockworkConsole = put_machine("Clockwork", Vector2i(_o.x, y), 0) as ClockworkConsole
	var e: Ember = put_machine("Ember", Vector2i(_o.x + 2, y), 0) as Ember
	e.add_coal(8)
	var pc: Vector2i = Vector2i(_o.x + 4, y)
	var pl: PressurePlate = put_machine("Plate", pc, 0) as PressurePlate
	var b: ClockworkConsole = put_machine("Clockwork", Vector2i(_o.x + 7, y), 0) as ClockworkConsole
	a.set_tape([STEP, STEP, STEP, WAIT, WAIT, TURN, STEP])
	b.set_tape([STEP, STEP])
	await _settle()
	await wait(0.3)
	ok("на плитке никого: она отпущена, второй пульт без луча", not pl.on and not b.beam_lit() and b.state == IDLE)
	a.run()
	var pressed: bool = await wait_until(func() -> bool: return pl.on, 4.0)
	ok("заводной котик встал на плитку — она нажата", pressed and a.cat_cell() == pc,
			"плитка %s, котик %s" % [pl.on, a.cat_cell()])
	var woke: bool = await wait_until(func() -> bool: return b.beam_runs == 1, 2.0)
	ok("луч прошёл плитку и завёл второй пульт", woke and World.beams.color_at(pc + Vector2i(1, 0)) != 0,
			"пусков по лучу %d, цвет за плиткой %d" % [b.beam_runs, World.beams.color_at(pc + Vector2i(1, 0))])
	await _until_stops(a, 6.0)
	var released: bool = await wait_until(func() -> bool: return not pl.on, 2.0)
	ok("котик уехал с плитки — она отпущена", released and a.state == DONE and a.cat_cell() == pc + Vector2i(-1, 0),
			"плитка %s, котик %s" % [pl.on, a.cat_cell()])
	await _until_stops(b, 4.0)
	ok("второй котик проехал свою ленту — и один раз", b.state == DONE and b.where() == Vector2i(3, 0) and b.runs == 1,
			"состояние %d, котик %s, пусков %d" % [b.state, b.where(), b.runs])
	for x in [0, 2, 4, 7]:
		remove_machine(Vector2i(_o.x + x, y))
	await _settle()


func _save_load() -> void:
	var m: ClockworkConsole = _track(30, 10)
	m.slow = true
	m.set_tape([STEP, STEP, TURN, STEP, STEP, STEP])
	m.run()
	await wait_until(func() -> bool: return m.steps >= 3, 6.0)
	var st: Dictionary = m.save_state()
	ok("сохранение посреди программы: лента, клетка, котик", st.get("tape") == [STEP, STEP, TURN, STEP, STEP, STEP]
			and int(st.get("run", -1)) == RUN and int(st.get("pc", -1)) == 3 and st.get("cat") == Vector2i(3, 0)
			and int(st.get("face", 0)) == -1 and bool(st.get("slow")), str(st))
	var bytes: PackedByteArray = var_to_bytes(st)
	ok("запись — из простых типов: кодируется без объектов", not bytes.is_empty() and bytes_to_var(bytes) == st)
	# Вторая дорожка такая же: пульт на ней принимает запись и продолжает.
	var copy: ClockworkConsole = _track(34, 10)
	copy.load_state(st)
	ok("загрузка: та же лента, программа идёт с той же клетки", copy.tape_text() == m.tape_text() and copy.state == RUN
			and copy.pc == 3 and copy.where() == Vector2i(3, 0) and copy.facing() == -1 and copy.slow,
			"клетка ленты %d, котик %s" % [copy.pc, copy.where()])
	await _until_stops(copy, 8.0)
	await _until_stops(m, 8.0)
	ok("после загрузки программа доходит до конца — туда же, куда и без неё", copy.state == DONE
			and copy.where() == m.where() and copy.where() == Vector2i(0, 0) and copy.facing() == m.facing(),
			"копия %s, образец %s" % [copy.where(), m.where()])
	var old: ClockworkConsole = ClockworkConsole.new()
	old.load_state({"kind": "Clockwork", "cell": Vector2i.ZERO, "dir": 0})
	ok("запись без ленты — пульт с пустой лентой, котик на месте", old.tape_len() == 0 and old.state == IDLE and old.at_home)
	old.free()


func _net() -> void:
	var m: ClockworkConsole = _track(38, 8)
	m.set_tape([STEP, TURN, WAIT])
	m.run()
	m._left = 0.0
	m._advance()
	m._advance()
	m._refuse(ClockworkConsole.Why.CLIFF)
	m.slow = true
	var twin: ClockworkConsole = ClockworkConsole.new()
	var pack: PackedByteArray = m.net_state()
	var used: int = twin.apply_net_state(pack)
	ok("net_state: хвост — %d байт и байт краски, прочитан целиком" % (ClockworkConsole.NET_TAIL + Balance.CLOCKWORK_TAPE),
			used == pack.size() and pack.size() == MachineBase.NET_BASE_BYTES + ClockworkConsole.NET_TAIL + Balance.CLOCKWORK_TAPE + 1,
			"%d из %d" % [used, pack.size()])
	ok("до клиента доезжают котик, сторона, клетка ленты, отказ и лента", twin.where() == Vector2i(2, 0)
			and twin.facing() == -1 and twin.state == FAIL and twin.why == ClockworkConsole.Why.CLIFF and twin.cur == m.cur
			and twin.tape_text() == "шаг, кругом, жди" and twin.slow and not twin.at_home and twin.steps == m.steps,
			"котик %s, сторона %d, состояние %d, причина %d, клетка %d, лента «%s»" % [twin.where(), twin.facing(),
			twin.state, twin.why, twin.cur, twin.tape_text()])
	ok("короткий пакет не читается", twin.apply_net_state(pack.slice(0, pack.size() - 1)) == -1)
	twin.free()
	var arg: int = ClockworkConsole.insert_arg(15, WAIT)
	var args: PackedByteArray = NetCodec.encode_inv_args(NetCodec.InvOp.NEURON,
			{"cell": 77, "act": ClockworkConsole.ACT_INSERT, "arg": arg})
	var back: Dictionary = NetCodec.decode_inv_args(NetCodec.InvOp.NEURON, args)
	ok("команда окна «клетка ленты — команда» помещается в байт аргумента InvOp.NEURON", arg <= 255
			and int(back.get("act", -1)) == ClockworkConsole.ACT_INSERT and int(back.get("arg", -1)) == arg)
	m.net_cmd(player, ClockworkConsole.ACT_CLEAR, 0)
	m.net_cmd(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(0, STEP))
	m.net_cmd(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(0, TURN))
	m.net_cmd(player, ClockworkConsole.ACT_ERASE, 1)
	m.net_cmd(player, ClockworkConsole.ACT_SLOW, 0)
	ok("команды окна у хоста: вставить, убрать, медленно", m.tape_text() == "кругом" and not m.slow, m.tape_text())
	m.net_cmd(player, ClockworkConsole.ACT_HOME, 0)
	var said: String = m.net_cmd(player, ClockworkConsole.ACT_RUN, 0)
	ok("пуск, стоп и «на место» командами окна", said == "" and m.state == RUN)
	m.net_cmd(player, ClockworkConsole.ACT_STOP, 0)
	m.net_cmd(player, ClockworkConsole.ACT_CLEAR, 0)
	ok("пустая лента: пуск отвечает словами", m.state == IDLE
			and m.net_cmd(player, ClockworkConsole.ACT_RUN, 0).contains("Лента пуста"))


func _window() -> void:
	var m: ClockworkConsole = _track(42, 8)
	stand_at_cell(m.cell)
	select_empty_slot()
	aim(World.cell_to_world(m.cell))
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	ok("E у пульта — окно ленты, а не разбор", tg.get("kind") == Player.ET_CONSOLE and tg.get("node") == m,
			str(tg.get("kind")))
	UI.open_clockwork(m)
	var w: ClockworkPanel = UI.clockwork
	ok("окно пульта открывается и забирает ввод у мира", w.visible and UI.blocking())
	var bs: Dictionary = w.buttons()
	ok("в окне — шестнадцать клеток ленты, палитра из двенадцати команд и четырёх блоков, пуск, стоп и «на место»",
			bs.has("slot:0") and bs.has("slot:15") and not bs.has("slot:16") and bs.has("cmd:1") and bs.has("cmd:2")
			and bs.has("cmd:3") and bs.has("cmd:7") and bs.has("cmd:8") and bs.has("cmd:11") and not bs.has("cmd:12")
			and bs.has("cmd:13") and bs.has("cmd:15") and bs.has("cmd:16") and bs.has("cmd:17") and not bs.has("cmd:18")
			and bs.has("run") and bs.has("stop") and bs.has("home") and bs.has("slow") and bs.has("erase")
			and bs.has("clear") and bs.has("close"), str(bs.keys()))
	var inside: bool = true
	var frame: Rect2 = Rect2(w._panel_pos(), w._panel_size())
	for name in bs:
		inside = inside and frame.encloses(bs[name])
	ok("все кнопки — внутри окна", inside)
	w.press("cmd:1")
	w.press("cmd:1")
	w.press("cmd:2")
	ok("команды встают в ленту по порядку, курсор — за последней", m.tape_text() == "шаг, шаг, кругом" and w.caret == 3,
			m.tape_text())
	var first: Rect2 = bs["slot:0"]
	w.click(first.position + Vector2(3.0, first.size.y * 0.5))
	w.press("cmd:3")
	ok("тап по левой половине клетки — курсор перед ней: команда встала в начало",
			m.tape_text() == "жди, шаг, шаг, кругом" and w.caret == 1, m.tape_text())
	w.press("slot:1")
	w.press("erase")
	ok("«убрать» стирает клетку перед курсором", m.tape_text() == "жди, шаг, кругом" and w.caret == 1, m.tape_text())
	for i in 20:
		w.press("cmd:1")
	ok("лента полна — окно говорит об этом", m.tape_len() == Balance.CLOCKWORK_TAPE and w.note.contains("Лента полна"),
			w.note)
	w.press("clear")
	ok("«очистить»: лента пуста, курсор в начале", m.tape_len() == 0 and w.caret == 0)
	w.press("run")
	ok("пуск с пустой лентой: окно остаётся и говорит почему", w.visible and w.note.contains("Лента пуста")
			and m.state == IDLE, w.note)
	w.press("slow")
	ok("«медленно» включается", m.slow)
	w.press("slow")
	w.press("cmd:1")
	w.press("cmd:1")
	w.press("run")
	ok("пуск: программа пошла, окно закрылось — котика видно в мире", m.state == RUN and not w.visible and not m.slow)
	await _until_stops(m, 5.0)
	ok("котик прошёл две клетки", m.state == DONE and m.where() == Vector2i(3, 0))
	UI.open_clockwork(m)
	ok("строка состояния окна: готово и что делать дальше", w.status_line().begins_with("Готово"), w.status_line())
	w.press("run")
	UI.open_clockwork(m)
	w.press("stop")
	ok("стоп из окна", m.state == IDLE)
	w.press("home")
	ok("«на место» из окна", m.at_home and m.where() == Vector2i(1, 0))
	w.press("close")
	ok("окно закрылось", not w.visible and not UI.blocking())
	# Отошёл от пульта — окно закрывается само.
	UI.open_clockwork(m)
	stand_at_cell(m.cell + Vector2i(7, 0))
	await wait(0.3)
	ok("отошёл от пульта — окно закрылось само", not w.visible)


## Наименьшие раскладки окна: ПК, телефон лёжа, телефон стоя.
func _layouts() -> void:
	var line: float = ThemeDB.fallback_font.get_height(int(UI.FONT["body"]))
	for spec in [[ClockworkPanel.MIN_DESK, false, false, "ПК"], [ClockworkPanel.MIN_WIDE, false, true, "телефон лёжа"],
			[ClockworkPanel.MIN_TALL, true, true, "телефон стоя"]]:
		var pr: Rect2 = Rect2(Vector2(10.0, 10.0), spec[0])
		var bs: Dictionary = ClockworkPanel.layout(pr, bool(spec[1]), bool(spec[2]))
		var names: Array = bs.keys()
		var bad: Array = []
		for i in names.size():
			var a: Rect2 = bs[names[i]]
			if not pr.encloses(a):
				bad.append("%s за краем окна" % names[i])
			if bool(spec[2]) and names[i] != "status" and minf(a.size.x, a.size.y) < 44.0:
				bad.append("%s мельче 44 px: %s" % [names[i], a.size])
			for j in range(i + 1, names.size()):
				if a.intersects(bs[names[j]]):
					bad.append("%s лежит на %s" % [names[i], names[j]])
		if (bs["status"] as Rect2).size.y < line * 2.0:
			bad.append("строке состояния тесно: %.0f px" % (bs["status"] as Rect2).size.y)
		ok("раскладка «%s» %.0f × %.0f: кнопки в окне, не лежат друг на друге, пальцу хватает" % [spec[3],
				(spec[0] as Vector2).x, (spec[0] as Vector2).y], bad.is_empty(), "; ".join(bad.slice(0, 5)))


func _hints() -> void:
	var m: ClockworkConsole = ClockworkConsole.new()
	ok("плашка пустого пульта зовёт собрать ленту", m.logic_hint() == "Пульт: лента пуста · [E] — собрать", m.logic_hint())
	m.set_tape([STEP, STEP, TURN])
	ok("плашка: сколько команд и что E — лента и пуск", m.logic_hint() == "Пульт: команд на ленте — 3 · [E] — лента и пуск",
			m.logic_hint())
	m.free()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Дорожка: пол длиной n клеток в ряду row от начала площадки, пульт — в её первой клетке.
func _track(row: int, n: int) -> ClockworkConsole:
	var y: int = _o.y + row
	for x in range(_o.x, _o.x + n):
		World.set_tile(x, y + 1, IDs.T.STONE)
	return put_machine("Clockwork", Vector2i(_o.x, y), 0) as ClockworkConsole


## Что котик делал, пока программа шла: [клетка ленты, где стоит (по x), куда смотрит] на
## каждой новой клетке ленты.
func _trace(m: ClockworkConsole, timeout: float) -> Array:
	var out: Array = []
	var last: int = -2
	var t0: float = now_proc()
	while m.state == RUN and now_proc() - t0 < timeout:
		if m.cur != last and m.cur >= 0:
			last = m.cur
			out.append([m.cur, m.where().x, m.facing()])
		await await_frame()
	return out


func _until_stops(m: ClockworkConsole, timeout: float) -> void:
	await wait_until(func() -> bool: return m.state != RUN, timeout)


## Луч перестроен и такт логики прошёл: вход пульта и плитки — свежие.
func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.3)
