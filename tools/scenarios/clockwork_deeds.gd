extends ScenarioBase
## Заводной котик, этап 3 (ADR-008 § 3.1, docs/clockwork.md): дела — «покрась», «поставь», «копай».
## Дорожки в небе слева от лагеря, в два столбца: пол из камня, пульт в начале, котик рядом,
## сундук у пульта — с другой его стороны.
##  * десять команд: пять — как ходить, пять — что делать; у новых свои значки, слова и подсказки;
##    у каждого отказа — свои слова, новые отказы — «не могу», а не «не понимаю»; слова ленты в
##    файле мира и код перфокарты понимают новые команды;
##  * «покрась»: пол под котиком — в цвет пульта; та же клетка дважды — одна запись; «пока
##    свободно — покрась, шаг» красит коридор любой длины; пульт помнит не больше
##    Balance.CLOCKWORK_PAINT клеток; «на место» и поворот пульта стирают краску, «стоп» — нет;
##    пульт сняли — краска ушла вместе с ним;
##  * «поставь»: блок из сундука у пульта — в клетку перед котиком, в сундуке на один меньше;
##    «не могу»: нет сундука, нет блоков (в сундуке), клетка занята (блок, постройка, герой),
##    далеко от пульта; образец груза — только такой блок;
##  * забор из пяти столбов лентой «повтори 5: поставь, вверх, вниз»;
##  * «копай»: блок перед котиком — в сундук у пульта; «не могу»: впереди пусто, блок не
##    копается (коренная порода, постройка, фундамент Мурграда), сундук полон — блок на месте,
##    нет сундука; тоннель лентой «повтори 3: копай, шаг»;
##  * краска и новые отказы переживают сохранение и доезжают до клиента; кривая запись краски —
##    пол чистый;
##  * окно: команды в палитре (с «пни» и «рой» их двенадцать), новые встают в ленту и говорят, что делают; лёжа и стоя
##    кнопки помещаются в окно и не налезают друг на друга, подписи влезают.

const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const UP: int = ClockworkConsole.Cmd.UP
const DOWN: int = ClockworkConsole.Cmd.DOWN
const PAINT: int = ClockworkConsole.Cmd.PAINT
const PLACE: int = ClockworkConsole.Cmd.PLACE
const DIG: int = ClockworkConsole.Cmd.DIG
const WHILE: int = ClockworkConsole.Cmd.WHILE
const END: int = ClockworkConsole.Cmd.END
const DONE: int = ClockworkConsole.St.DONE
const FAIL: int = ClockworkConsole.St.FAIL
const RUN: int = ClockworkConsole.St.RUN
const STONE: int = IDs.I.STONE
const APPLE: int = IDs.I.APPLE
const T_STONE: int = IDs.T.STONE
const AIR: int = IDs.T.AIR
const LEASH: int = Balance.CLOCKWORK_LEASH
## Второй столбец дорожек — на столько клеток правее первого.
const COL: int = 24

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 86, 6)
	clear_box(_o - Vector2i(4, 4), 52, 40)
	await wait(0.2)
	_data()
	await _paint_row()
	await _paint_corridor()
	_paint_memory()
	await _place_block()
	await _place_refusals()
	await _fence()
	await _dig_block()
	await _dig_refusals()
	await _tunnel()
	_save_net()
	await _window()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var names: Array = []
	for c in ClockworkConsole.PALETTE:
		names.append(ClockworkConsole.CMD_NAME[c])
	ok("котик знает двенадцать команд: пять — как ходить, шесть — что делать и «пни»",
			names == ["шаг", "кругом", "вверх", "вниз", "жди", "возьми", "положи", "покрась", "поставь", "копай", "рой", "пни"]
			and ClockworkConsole.CMD_NAME.size() == ClockworkConsole.Cmd.size() and ClockworkConsole.GLYPHS.size() == ClockworkConsole.Cmd.size() and ClockworkConsole.CMD_HELP.size() == ClockworkConsole.Cmd.size(),
			str(names))
	var glyphs: Dictionary = {}
	for c in range(1, ClockworkConsole.Cmd.size()):
		glyphs[str(ClockworkConsole.GLYPHS[c])] = true
	ok("у каждой команды и у каждого блока — свой значок", glyphs.size() == ClockworkConsole.Cmd.size() - 1 and not glyphs.has("[0, 0, 0, 0, 0]"))
	ok("новые команды — дела, а не блоки: такт занимают, «конец» им не нужен", ClockworkConsole.known(PAINT) and ClockworkConsole.known(PLACE)
			and ClockworkConsole.known(DIG) and not ClockworkConsole.is_block(PAINT) and not ClockworkConsole.is_block(PLACE) and not ClockworkConsole.is_block(DIG)
			and ClockworkConsole.cell_byte(DIG) == DIG and not ClockworkConsole.known(ClockworkConsole.Cmd.size()))
	ok("окно говорит, что делает каждая новая команда", ClockworkConsole.cmd_help(PAINT).begins_with("Покрась")
			and ClockworkConsole.cmd_help(PLACE).contains("из сундука у пульта") and ClockworkConsole.cmd_help(DIG).contains("в сундук у пульта"),
			"%s | %s | %s" % [ClockworkConsole.cmd_help(PAINT), ClockworkConsole.cmd_help(PLACE), ClockworkConsole.cmd_help(DIG)])
	var words: Dictionary = {}
	for i in range(1, ClockworkConsole.WHY_TEXT.size()):
		words[ClockworkConsole.WHY_TEXT[i]] = true
	ok("у каждого отказа — свои слова", ClockworkConsole.WHY_TEXT.size() == ClockworkConsole.Why.size() and words.size() == ClockworkConsole.Why.size() - 1,
			str(ClockworkConsole.WHY_TEXT))
	var cant: Array = [ClockworkConsole.Why.NO_BLOCK, ClockworkConsole.Why.BUSY, ClockworkConsole.Why.NOTHING, ClockworkConsole.Why.HARD, ClockworkConsole.Why.FULL]
	var all_cant: bool = true
	for w in cant:
		all_cant = all_cant and not ClockworkConsole.is_syntax(w)
	ok("новые отказы — «не могу», а «не понимаю» остаётся про блоки ленты", all_cant and ClockworkConsole.is_syntax(ClockworkConsole.Why.OPEN)
			and ClockworkConsole.is_syntax(ClockworkConsole.Why.NESTED) and not ClockworkConsole.is_syntax(ClockworkConsole.Why.NO_SUCH))
	var read: Array = ClockworkConsole.words_to_tape("шаг покрась поставь, копай")
	ok("лента из слов понимает новые команды", read[0] == [STEP, PAINT, PLACE, DIG] and String(read[1]) == "",
			str(read))
	var m: ClockworkConsole = ClockworkConsole.new()
	m.set_tape([PAINT, PLACE, DIG])
	ok("и читается словами", m.tape_text() == "покрась, поставь, копай", m.tape_text())
	m.free()
	# Лента в файле мира — теми же словами.
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://worlds/clockwork_yard.json"))
	j["structures"][0]["legend"]["C"]["state"]["tape"] = "повтори 3 покрась шаг конец поставь копай"
	var r: Dictionary = WorldPack.parse(JSON.stringify(j))
	var tape: Array = []
	for s in ((r["pack"] as Dictionary).get("structures", [{}])[0] as Dictionary).get("machines", []):
		if String(s["kind"]) == "Clockwork":
			tape = (s.get("state", {}) as Dictionary).get("tape", [])
	ok("лента в файле мира — теми же словами", bool(r["ok"]) and tape == [ClockworkConsole.rep(3), PAINT, STEP, END, PLACE, DIG],
			"%s | %s" % [str(tape), str(r.get("errors", []))])
	# Перфокарта: код туда и обратно.
	var card: Dictionary = ClockworkCards.clean({"tape": [PAINT, STEP, PLACE, DIG]})
	var back: Dictionary = ClockworkCards.decode(ClockworkCards.encode(card))
	ok("код перфокарты с новыми командами читается обратно", not card.is_empty() and back.get("tape", []) == [PAINT, STEP, PLACE, DIG],
			"%s → %s" % [ClockworkCards.encode(card), str(back.get("tape", []))])
	ok("камень ставится блоком, а блок камня копается в камень", ClockworkConsole.block_tile(STONE) == T_STONE
			and DB.tile_drop(T_STONE) == STONE and ClockworkConsole.block_tile(APPLE) < 0)
	var steps: String = " ".join(ItemNotes.howto(IDs.I.CLOCKWORK))
	ok("«как пользоваться» называет новые команды и сундук у пульта", steps.contains("«Покрась»")
			and steps.contains("«Поставь»") and steps.contains("«копай»") and steps.contains("сундук") and not steps.contains("{"),
			steps)


# ------------------------------------------------------------------ ПОКРАСЬ

func _paint_row() -> void:
	var m: ClockworkConsole = _track(0, 0, 8)
	m.set_tape([PAINT, STEP, PAINT, PAINT, STEP, STEP, PAINT])
	m.run()
	await _until_stops(m, 6.0)
	ok("«покрась»: пол под котиком покрашен — там, где он красил, и только там", m.state == DONE
			and m.paint == [Vector2i(1, 0), Vector2i(2, 0), Vector2i(4, 0)] and m.painted(m.cell + Vector2i(2, 0))
			and not m.painted(m.cell + Vector2i(3, 0)) and m.steps == 7, "краска %s, состояние %d" % [str(m.paint), m.state])
	ok("у краски цвет пульта: у пульта в другой клетке — другой", ClockworkConsole.PAINT_COLORS.has(m.paint_color())
			and _color_at(m.cell + Vector2i(1, 0)) != m.paint_color(), str(m.paint_color()))
	m.stop()
	ok("«стоп» краску не трогает", m.paint.size() == 3)
	m.set_tape([PAINT, STEP, PAINT])
	m.run()
	await _until_stops(m, 4.0)
	ok("второй пуск красит дальше: прежняя краска на месте, новой клетки — одна", m.state == DONE
			and m.paint == [Vector2i(1, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(5, 0)], str(m.paint))
	m.go_home()
	ok("«на место» стирает краску: следующий пуск рисует с чистого пола", m.paint.is_empty() and m.at_home)
	m.set_tape([PAINT])
	m.run()
	await _until_stops(m, 3.0)
	var one: bool = m.paint.size() == 1
	m.turn()
	ok("поворот пульта — тоже «на место»: краски нет", one and m.paint.is_empty() and m.at_home)
	# Краска — запись пульта: пол под ней тот же блок, что и был.
	m.turn()
	m.set_tape([PAINT])
	m.run()
	await _until_stops(m, 3.0)
	ok("краска — запись пульта, а не блок: тайл пола тот же", World.get_tile_v(m.cat_cell() + Vector2i(0, 1)) == T_STONE
			and m.paint.size() == 1)
	# Пульт сняли: краска уходит вместе с ним — у нового пульта на том же месте пол чистый.
	var at: Vector2i = m.cell
	var had: int = m.paint.size()
	var got: int = m.dismantle()
	await wait(0.2)
	var again: ClockworkConsole = put_machine("Clockwork", at, 0) as ClockworkConsole
	ok("пульт сняли — краска ушла вместе с ним: новый пульт на том же месте красит с чистого пола", had == 1
			and got == IDs.I.CLOCKWORK and again != null and again.paint.is_empty() and not again.painted(at + Vector2i(1, 0))
			and not again.save_state().has("paint"), "было клеток %d, у нового %d" % [had, again.paint.size() if again != null else -1])


func _paint_corridor() -> void:
	# Коридор до стены: «пока впереди свободно — покрась, шаг», а в конце — ещё раз «покрась».
	var lens: Array = []
	for n in [3, 7, 1]:
		var m: ClockworkConsole = _track(0, 3 + lens.size() * 3, n + 2)
		var wall: Vector2i = m.cell + Vector2i(n + 1, 0)
		World.set_tile(wall.x, wall.y, T_STONE)
		m.set_tape([WHILE, PAINT, STEP, END, PAINT])
		m.run()
		await _until_stops(m, 12.0)
		lens.append(m.paint.size() if m.state == DONE and m.where() == Vector2i(n, 0) else -1)
	ok("«пока свободно — покрась, шаг»: коридор покрашен целиком, какой бы длины он ни был — три клетки, семь, одна",
			lens == [3, 7, 1], str(lens))


func _paint_memory() -> void:
	var m: ClockworkConsole = ClockworkConsole.new()
	m.at_home = false
	for i in Balance.CLOCKWORK_PAINT + 6:
		m.cat = Vector2i(i % 20 - 10, i / 20)
		m._paint()
	ok("пульт помнит не больше %d покрашенных клеток: красит дальше — стирается самая старая" % Balance.CLOCKWORK_PAINT,
			m.paint.size() == Balance.CLOCKWORK_PAINT and m.paint[0] == Vector2i(6 % 20 - 10, 0)
			and m.paint[m.paint.size() - 1] == m.cat, "%d клеток, первая %s" % [m.paint.size(), str(m.paint[0])])
	m.free()


# ------------------------------------------------------------------ ПОСТАВЬ

func _place_block() -> void:
	var m: ClockworkConsole = _track(COL, 0, 8)
	var box: Chest = _supply(m)
	Workplace.stow(box, APPLE, 2)
	Workplace.stow(box, STONE, 3)
	var front: Vector2i = m.cell + Vector2i(2, 0)
	ok("сундук у пульта — тот, что стоит к нему вплотную", m.supply() == box and m.front_cell() == front
			and World.get_tile_v(front) == AIR)
	m.set_tape([PLACE])
	m.run()
	await _until_stops(m, 3.0)
	ok("«поставь»: блок из сундука у пульта встал перед котиком, в сундуке на один меньше, яблоки не тронуты",
			m.state == DONE and World.get_tile_v(front) == T_STONE and chest_count(box, STONE) == 2
			and chest_count(box, APPLE) == 2, "состояние %d, причина %d, камня %d" % [m.state, m.why, chest_count(box, STONE)])
	m.run()
	await _until_stops(m, 3.0)
	ok("клетка уже занята блоком: «не могу: клетка занята», блок из сундука не взят", m.state == FAIL
			and m.why == ClockworkConsole.Why.BUSY and m.refusal_text() == "Не могу: клетка занята" and chest_count(box, STONE) == 2
			and m.status_text().contains("«поставь»"), "причина %d, «%s»" % [m.why, m.status_text()])
	# Поставил — и шагнуть туда уже нельзя: мир изменился.
	m.set_tape([STEP])
	m.run()
	await _until_stops(m, 3.0)
	ok("в поставленный блок котик упирается: «не могу: стена»", m.state == FAIL and m.why == ClockworkConsole.Why.WALL)
	m.go_home()


func _place_refusals() -> void:
	var m: ClockworkConsole = _track(COL, 3, LEASH + 4)
	var front: Vector2i = m.cell + Vector2i(2, 0)
	m.set_tape([PLACE])
	m.run()
	await _until_stops(m, 3.0)
	ok("у пульта нет сундука: «не могу: нет сундука»", m.state == FAIL and m.why == ClockworkConsole.Why.NO_BOX
			and World.get_tile_v(front) == AIR, "причина %d" % m.why)
	var box: Chest = _supply(m)
	m.run()
	await _until_stops(m, 3.0)
	var empty_why: int = m.why
	Workplace.stow(box, APPLE, 3)
	m.run()
	await _until_stops(m, 3.0)
	ok("сундук пуст или в нём не блоки: «не могу: нет блоков»", empty_why == ClockworkConsole.Why.NO_BLOCK
			and m.state == FAIL and m.why == ClockworkConsole.Why.NO_BLOCK and m.refusal_text() == "Не могу: нет блоков"
			and chest_count(box, APPLE) == 3, "пустой %d, с яблоками %d" % [empty_why, m.why])
	# Образец груза: только такой блок — даже если первым лежит другой.
	Workplace.stow(box, IDs.I.SAND, 2)
	Workplace.stow(box, STONE, 2)
	m.set_want(STONE)
	m.run()
	await _until_stops(m, 3.0)
	ok("показан образец — «поставь» берёт из сундука только такой блок", m.state == DONE
			and World.get_tile_v(front) == T_STONE and chest_count(box, STONE) == 1 and chest_count(box, IDs.I.SAND) == 2,
			"тайл %d, камня %d, песка %d" % [World.get_tile_v(front), chest_count(box, STONE), chest_count(box, IDs.I.SAND)])
	World.set_tile(front.x, front.y, AIR)
	m.set_want(APPLE)
	m.run()
	await _until_stops(m, 3.0)
	ok("образец — не блок: ставить нечего, «нет блоков»", m.state == FAIL and m.why == ClockworkConsole.Why.NO_BLOCK
			and World.get_tile_v(front) == AIR and chest_count(box, APPLE) == 3)
	m.set_want(IDs.I.NONE)
	# Герой в клетке: блок на голову котик не ставит.
	stand_at_cell(front)
	await wait(0.2)
	m.run()
	await _until_stops(m, 3.0)
	ok("в клетке стоит герой: «не могу: клетка занята»", m.state == FAIL and m.why == ClockworkConsole.Why.BUSY
			and World.get_tile_v(front) == AIR, "причина %d" % m.why)
	stand_at_cell(m.cell + Vector2i(-3, -3))
	await wait(0.2)
	# Постройка в клетке.
	put_machine("Chest", front, 0)
	m.run()
	await _until_stops(m, 3.0)
	ok("в клетке постройка: «не могу: клетка занята»", m.state == FAIL and m.why == ClockworkConsole.Why.BUSY)
	remove_machine(front)
	# Дальше поводка котик не ставит: с края поводка клетка перед ним — уже за ним.
	var far: Array = []
	for i in LEASH - 1:
		far.append(STEP)
	far.append(PLACE)
	m.set_tape(far)
	m.run()
	await _until_stops(m, 9.0)
	var edge_cell: Vector2i = m.cell + Vector2i(LEASH + 1, 0)
	ok("на краю поводка клетка перед котиком — уже дальше поводка: «не могу: далеко от пульта»",
			m.state == FAIL and m.why == ClockworkConsole.Why.LEASH and m.where() == Vector2i(LEASH, 0) and m.cur == LEASH - 1
			and World.get_tile_v(edge_cell) == AIR, "котик %s, состояние %d, причина %d" % [m.where(), m.state, m.why])
	m.go_home()


func _fence() -> void:
	# Пять столбов забора одной лентой: поставил, перелез, спрыгнул — и так пять раз (I35).
	var m: ClockworkConsole = _track(COL, 6, LEASH + 2)
	var box: Chest = _supply(m)
	Workplace.stow(box, STONE, 5)
	m.set_tape([ClockworkConsole.rep(5), PLACE, UP, DOWN, END])
	m.run()
	await _until_stops(m, 14.0)
	var posts: Array = []
	for x in range(1, LEASH + 2):
		if World.get_tile_v(m.cell + Vector2i(x, 0)) == T_STONE:
			posts.append(x)
	ok("забор из пяти столбов лентой «повтори 5: поставь, вверх, вниз»: столбы через клетку, сундук пуст",
			m.state == DONE and posts == [2, 4, 6, 8, 10] and chest_count(box, STONE) == 0 and m.where() == Vector2i(11, 0)
			and m.steps == 15, "столбы %s, котик %s, состояние %d, причина %d" % [str(posts), m.where(), m.state, m.why])
	m.run()
	await _until_stops(m, 4.0)
	ok("шестого столба нет: блоки кончились — «не могу: нет блоков»", m.state == FAIL
			and m.why == ClockworkConsole.Why.NO_BLOCK and m.cur == 1)
	m.go_home()


# ------------------------------------------------------------------ КОПАЙ

func _dig_block() -> void:
	var m: ClockworkConsole = _track(COL, 10, 8)
	var box: Chest = _supply(m)
	var front: Vector2i = m.cell + Vector2i(2, 0)
	World.set_tile(front.x, front.y, T_STONE)
	m.set_tape([DIG])
	m.run()
	await _until_stops(m, 3.0)
	ok("«копай»: блок перед котиком убран и лежит в сундуке у пульта", m.state == DONE
			and World.get_tile_v(front) == AIR and chest_count(box, STONE) == 1,
			"состояние %d, причина %d, камня в сундуке %d" % [m.state, m.why, chest_count(box, STONE)])
	m.run()
	await _until_stops(m, 3.0)
	ok("копать больше нечего: «не могу: впереди пусто»", m.state == FAIL and m.why == ClockworkConsole.Why.NOTHING
			and m.refusal_text() == "Не могу: впереди пусто" and chest_count(box, STONE) == 1)
	# Выкопал — и дальше можно идти: мир изменился.
	m.set_tape([STEP, STEP])
	m.run()
	await _until_stops(m, 4.0)
	ok("по выкопанной клетке котик идёт дальше", m.state == DONE and m.where() == Vector2i(3, 0))
	m.go_home()


func _dig_refusals() -> void:
	var m: ClockworkConsole = _track(COL, 13, 8)
	var front: Vector2i = m.cell + Vector2i(2, 0)
	World.set_tile(front.x, front.y, T_STONE)
	m.set_tape([DIG])
	m.run()
	await _until_stops(m, 3.0)
	ok("у пульта нет сундука: «не могу: нет сундука», блок на месте", m.state == FAIL and m.why == ClockworkConsole.Why.NO_BOX
			and World.get_tile_v(front) == T_STONE)
	var box: Chest = _supply(m)
	# Сундук полон: выкопанному некуда лечь — блок остаётся.
	for s in box.slots:
		s.id = APPLE
		s.count = DB.item_max_stack(APPLE)
	m.run()
	await _until_stops(m, 3.0)
	ok("сундук полон: «не могу: сундук полон», блок на месте — выкопанное не пропадает", m.state == FAIL
			and m.why == ClockworkConsole.Why.FULL and m.refusal_text() == "Не могу: сундук полон" and World.get_tile_v(front) == T_STONE)
	box.slots[0].take(box.slots[0].count)
	# Коренная порода не копается.
	World.set_tile(front.x, front.y, IDs.T.BEDROCK)
	m.run()
	await _until_stops(m, 3.0)
	ok("коренная порода: «не могу: блок не копается»", m.state == FAIL and m.why == ClockworkConsole.Why.HARD
			and m.refusal_text() == "Не могу: блок не копается" and World.get_tile_v(front) == IDs.T.BEDROCK)
	# Фундамент Мурграда — тоже.
	World.set_tile(front.x, front.y, T_STONE)
	World.protected_rects.append(Rect2i(front, Vector2i(1, 1)))
	m.run()
	await _until_stops(m, 3.0)
	var guarded: bool = m.state == FAIL and m.why == ClockworkConsole.Why.HARD and World.get_tile_v(front) == T_STONE
	World.protected_rects.pop_back()
	ok("фундамент Мурграда котик не копает, как и герой", guarded, "причина %d" % m.why)
	# Постройку котик не разбирает.
	World.set_tile(front.x, front.y, AIR)
	var lamp: MachineBase = put_machine("Chest", front, 0)
	m.run()
	await _until_stops(m, 3.0)
	ok("постройка перед котиком: «не могу: блок не копается», постройка цела", m.state == FAIL
			and m.why == ClockworkConsole.Why.HARD and World.machines.get(front) == lamp)
	remove_machine(front)
	m.go_home()


func _tunnel() -> void:
	# Стена в три блока: «повтори 3: копай, шаг» — тоннель, камень — в сундуке.
	var m: ClockworkConsole = _track(COL, 16, 8)
	var box: Chest = _supply(m)
	for x in [2, 3, 4]:
		World.set_tile(m.cell.x + x, m.cell.y, T_STONE)
	m.set_tape([ClockworkConsole.rep(3), DIG, STEP, END])
	m.run()
	await _until_stops(m, 8.0)
	var left: int = 0
	for x in [2, 3, 4]:
		if World.get_tile_v(m.cell + Vector2i(x, 0)) != AIR:
			left += 1
	ok("тоннель лентой «повтори 3: копай, шаг»: стены нет, три камня — в сундуке, котик прошёл насквозь",
			m.state == DONE and left == 0 and chest_count(box, STONE) == 3 and m.where() == Vector2i(4, 0),
			"осталось блоков %d, камня %d, котик %s, причина %d" % [left, chest_count(box, STONE), m.where(), m.why])
	# Построил и разобрал: блок из сундука — на место, и обратно в сундук.
	m.set_tape([PLACE, DIG])
	m.run()
	await _until_stops(m, 4.0)
	ok("поставил и выкопал: блок вернулся в сундук, клетка пуста", m.state == DONE and chest_count(box, STONE) == 3
			and World.get_tile_v(m.front_cell()) == AIR, "камня %d" % chest_count(box, STONE))
	m.go_home()


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func _save_net() -> void:
	var m: ClockworkConsole = _track(0, 14, 8)
	m.set_tape([PAINT, STEP, DIG])
	m.run()
	m.paint.assign([Vector2i(1, 0), Vector2i(2, 0), Vector2i(-3, 1)])
	m._refuse(ClockworkConsole.Why.FULL)
	var st: Dictionary = m.save_state()
	ok("сохранение помнит краску числами подряд и причину нового отказа", st.get("paint") == [1, 0, 2, 0, -3, 1]
			and int(st.get("why", -1)) == ClockworkConsole.Why.FULL, str(st.get("paint")))
	var copy: ClockworkConsole = ClockworkConsole.new()
	copy.load_state(st)
	ok("загрузка: та же краска, тот же отказ", copy.paint == m.paint and copy.why == ClockworkConsole.Why.FULL and copy.state == FAIL
			and copy.tape_text() == "покрась, шаг, копай", "%s, причина %d" % [str(copy.paint), copy.why])
	copy.load_state({"kind": "Clockwork", "cell": Vector2i.ZERO, "dir": 0, "paint": [1, 0, 2]})
	var odd: bool = copy.paint.is_empty()
	copy.load_state({"kind": "Clockwork", "cell": Vector2i.ZERO, "dir": 0, "paint": [1, 0, 1, 0, 99, 0, 0, -99, 3, 0]})
	ok("кривая запись краски: нечётное число — пол чистый; клетка дальше поводка и повтор — не в счёт", odd
			and copy.paint == [Vector2i(1, 0), Vector2i(3, 0)], str(copy.paint))
	copy.load_state({"kind": "Clockwork", "cell": Vector2i.ZERO, "dir": 0})
	ok("файл без краски (прежние версии) — пол чистый, и в сохранение она не пишется", copy.paint.is_empty()
			and not copy.save_state().has("paint"))
	copy.free()
	var twin: ClockworkConsole = ClockworkConsole.new()
	var pack: PackedByteArray = m.net_state()
	var fixed: int = MachineBase.NET_BASE_BYTES + ClockworkConsole.NET_TAIL + Balance.CLOCKWORK_TAPE + 1
	var used: int = twin.apply_net_state(pack)
	ok("net_state: за лентой — число покрашенных клеток и по два байта на клетку; до клиента доезжают краска и новый отказ",
			used == pack.size() and pack.size() == fixed + 2 * 3 and twin.paint == m.paint and twin.why == ClockworkConsole.Why.FULL
			and twin.state == FAIL and twin.tape_text() == "покрась, шаг, копай",
			"%d из %d, краска %s, причина %d" % [used, pack.size(), str(twin.paint), twin.why])
	ok("оборванный пакет клиент не читает", twin.apply_net_state(pack.slice(0, pack.size() - 1)) == -1
			and twin.apply_net_state(pack.slice(0, fixed - 1)) == -1)
	m.go_home()
	twin.apply_net_state(m.net_state())
	ok("«на место» у хоста — и у клиента пол чистый", twin.paint.is_empty() and m.net_state().size() == fixed)
	twin.free()


# ------------------------------------------------------------------ ОКНО

func _window() -> void:
	var m: ClockworkConsole = _track(0, 17, 8)
	stand_at_cell(m.cell)
	await wait(0.2)
	UI.open_clockwork(m)
	var w: ClockworkPanel = UI.clockwork
	var bs: Dictionary = w.buttons()
	var all: bool = true
	for c in ClockworkConsole.PALETTE + ClockworkConsole.BLOCKS:
		all = all and bs.has("cmd:%d" % c)
	ok("в палитре окна — все двенадцать команд и четыре блока", w.visible and all and ClockworkConsole.PALETTE.size() == 12, str(bs.keys()))
	for name in ["cmd:%d" % PAINT, "cmd:%d" % PLACE, "cmd:%d" % DIG]:
		w.press(name)
	ok("новые команды встают в ленту, как прежние, и окно говорит, что делает последняя", m.tape_text() == "покрась, поставь, копай"
			and w.caret == 3 and w.note == ClockworkConsole.cmd_help(DIG), "%s | %s" % [m.tape_text(), w.note])
	w.press("close")
	var font: Font = ThemeDB.fallback_font
	var small: int = int(UI.FONT["small"])
	var notes: Array = []
	var fits: bool = true
	for lay in [["ПК", ClockworkPanel.MIN_DESK, false, false], ["телефон лёжа", ClockworkPanel.MIN_WIDE, false, true],
			["стоя", ClockworkPanel.MIN_TALL, true, true]]:
		var pr: Rect2 = Rect2(Vector2(10.0, 10.0), lay[1])
		var lb: Dictionary = ClockworkPanel.layout(pr, bool(lay[2]), bool(lay[3]))
		var keys: Array = lb.keys()
		for a in keys.size():
			var ra: Rect2 = lb[keys[a]]
			if not pr.encloses(ra):
				fits = false
				notes.append("%s: «%s» вылезает из окна" % [lay[0], keys[a]])
			for b in range(a + 1, keys.size()):
				if ra.intersects(lb[keys[b]]):
					fits = false
					notes.append("%s: «%s» налезает на «%s»" % [lay[0], keys[a], keys[b]])
		for c in ClockworkConsole.PALETTE + ClockworkConsole.BLOCKS:
			var r: Rect2 = lb["cmd:%d" % c]
			var label: float = font.get_string_size(ClockworkConsole.CMD_NAME[c], HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
			if label > r.size.x - 4.0 or r.size.x < 60.0 or r.size.y < 48.0:
				fits = false
				notes.append("%s: кнопке «%s» тесно — %.0f × %.0f, подпись %.0f" % [lay[0], ClockworkConsole.CMD_NAME[c], r.size.x, r.size.y, label])
	ok("окно с двенадцатью командами: на ПК, на телефоне лёжа и стоя кнопки в окне, не налезают друг на друга, подписи влезают",
			fits, str(notes))
	var tall: Dictionary = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), ClockworkPanel.MIN_TALL), true, true)
	var row_move: float = (tall["cmd:%d" % STEP] as Rect2).position.y
	var row_deed: float = (tall["cmd:%d" % PAINT] as Rect2).position.y
	var row_block: float = (tall["cmd:%d" % WHILE] as Rect2).position.y
	var same_rows: bool = true
	for c in ClockworkConsole.PALETTE.slice(0, 5):
		same_rows = same_rows and (tall["cmd:%d" % c] as Rect2).position.y == row_move
	for c in ClockworkConsole.PALETTE.slice(5, 10):
		same_rows = same_rows and (tall["cmd:%d" % c] as Rect2).position.y == row_deed
	# «Рой» и «пни» открывают ряд блоков, а «иначе» делит последний ряд с «убрать» и «очистить».
	for c in ClockworkConsole.PALETTE.slice(10):
		same_rows = same_rows and (tall["cmd:%d" % c] as Rect2).position.y == row_block
	var row_last: float = (tall["cmd:%d" % ClockworkConsole.Cmd.ELSE] as Rect2).position.y
	same_rows = same_rows and row_last > row_block and (tall["erase"] as Rect2).position.y == row_last \
			and (tall["clear"] as Rect2).position.y == row_last
	var status_t: Rect2 = tall["status"]
	ok("стоя палитра — четыре ряда: как ходить, что делать, «рой», «пни» и блоки, «иначе» и правка; строке состояния остаётся три строки", same_rows
			and row_move < row_deed and row_deed < row_block and ClockworkPanel.TALL_COLS == 5
			and status_t.size.y >= 3.0 * font.get_height(int(UI.FONT["body"])), "состоянию %.0f px" % status_t.size.y)
	var wide: Dictionary = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), ClockworkPanel.MIN_DESK), false, false)
	var title_w: float = font.get_string_size("ЗАВОДНОЙ КОТИК", HORIZONTAL_ALIGNMENT_LEFT, -1, int(UI.FONT["title"]) - 6).x
	var cards_r: Rect2 = wide["cards"]
	var want_r: Rect2 = wide["want"]
	ok("лёжа «карты» и «берёт» стоят в заголовке: названию окна места хватает, кнопки не теснятся",
			title_w <= cards_r.position.x - 10.0 - 28.0 and cards_r.end.x < want_r.position.x
			and want_r.end.x <= (wide["close"] as Rect2).position.x - 8.0 and cards_r.size.x >= 100.0,
			"названию %.0f из %.0f px" % [title_w, cards_r.position.x - 10.0 - 28.0])
	var last_row: float = (wide["clear"] as Rect2).position.y
	ok("лёжа палитра — два ряда по %d мест: команды, блоки, а в конце — «убрать» и «очистить»" % ClockworkPanel.WIDE_COLS,
			(wide["cmd:%d" % STEP] as Rect2).position.y < last_row and (wide["erase"] as Rect2).position.y == last_row
			and (wide["cmd:%d" % WHILE] as Rect2).position.y == last_row and (wide["clear"] as Rect2).end.x <= 10.0 + ClockworkPanel.MIN_DESK.x - 16.0 + 0.5)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Дорожка: пол длиной n клеток в столбце col и ряду row площадки, пульт — в её первой клетке.
func _track(col: int, row: int, n: int) -> ClockworkConsole:
	var y: int = _o.y + row
	for x in range(_o.x + col, _o.x + col + n):
		World.set_tile(x, y + 1, T_STONE)
	return put_machine("Clockwork", Vector2i(_o.x + col, y), 0) as ClockworkConsole


## Сундук у пульта: вплотную, с той стороны, где котика нет.
func _supply(m: ClockworkConsole) -> Chest:
	return put_machine("Chest", m.cell + Vector2i(-1, 0), 0) as Chest


func _until_stops(m: ClockworkConsole, timeout: float) -> void:
	await wait_until(func() -> bool: return m.state != RUN, timeout)


## Цвет краски, каким красил бы пульт в клетке c.
func _color_at(c: Vector2i) -> Color:
	return ClockworkConsole.PAINT_COLORS[posmod(c.x * 7 + c.y * 13, ClockworkConsole.PAINT_COLORS.size())]
