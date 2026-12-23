extends ScenarioBase
## Заводной котик, этап 2 (ADR-008 § 3.1, docs/clockwork.md): повторы и условие.
## Дорожки в небе над лагерем: пол из камня, пульт в начале, котик рядом.
##  * пять слов блоков — «повтори», «пока», «если», «иначе», «конец»: значки, объяснения,
##    лента словами и разбор блоков (кто чей заголовок, где «иначе» и «конец», глубина);
##  * правка: заголовок встаёт вместе со своим «конец» и уходит вместе с ним; блок в блоке —
##    можно, третий внутрь — нет; «иначе» — только внутрь «если»; число кругов;
##  * «повтори N» идёт столько же тактов, сколько N команд подряд; на клетке — сколько кругов
##    осталось; блок в блоке;
##  * «пока»: до стены, до обрыва и до конца поводка — без отказа; сразу стена — ни круга;
##    пустое «пока» ждёт, пока впереди свободно, и игру не вешает;
##  * «если — иначе»: котик ходит между стеной и обрывом; «если» без «иначе»; лестница
##    «если стена — вверх, иначе — шаг»;
##  * отказ внутри блока; лента, в которой блоки не сходятся, — «Не понимаю»: котик стоит у
##    пульта, пуск отвечает, как починить;
##  * курьер с блоками: десять клеток вместо двенадцати;
##  * сохранение посреди блока, хвост net_state со счётчиками кругов, команды окна;
##  * окно: второй ряд палитры, тап по клетке «повтори» прибавляет круг, «убрать»; раскладки;
##    лента с блоками в файле мира.

const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const UP: int = ClockworkConsole.Cmd.UP
const TAKE: int = ClockworkConsole.Cmd.TAKE
const PUT: int = ClockworkConsole.Cmd.PUT
const REPEAT: int = ClockworkConsole.Cmd.REPEAT
const WHILE: int = ClockworkConsole.Cmd.WHILE
const IF: int = ClockworkConsole.Cmd.IF
const ELSE: int = ClockworkConsole.Cmd.ELSE
const END: int = ClockworkConsole.Cmd.END
const IDLE: int = ClockworkConsole.St.IDLE
const RUN: int = ClockworkConsole.St.RUN
const DONE: int = ClockworkConsole.St.DONE
const FAIL: int = ClockworkConsole.St.FAIL
const NONE: int = ClockworkConsole.Why.NONE
const OPEN: int = ClockworkConsole.Why.OPEN
const STRAY_END: int = ClockworkConsole.Why.STRAY_END
const STRAY_ELSE: int = ClockworkConsole.Why.STRAY_ELSE
const NESTED: int = ClockworkConsole.Why.NESTED
const COAL: int = IDs.I.COAL
const CARRY: int = Balance.CLOCKWORK_CARRY
const LEASH: int = Balance.CLOCKWORK_LEASH
## Второй столбец дорожек — на столько клеток правее первого.
const COL: int = 24

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 6)
	clear_box(_o - Vector2i(4, 6), 56, 62)
	await wait(0.2)
	_data()
	_words()
	_parse()
	_edit()
	await _repeat()
	await _nested()
	await _while()
	await _if_else()
	await _empty_while()
	await _refusal_in_loop()
	await _not_understood()
	await _courier()
	await _stairs()
	await _save_load()
	_net()
	await _window()
	_layouts()
	_world_file()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var names: Array = Array(ClockworkConsole.CMD_NAME.slice(REPEAT, ClockworkConsole.Cmd.END + 1))
	ok("у котика пять слов для блоков: «повтори», «пока», «если», «иначе», «конец»",
			names == ["повтори", "пока", "если", "иначе", "конец"]
			and ClockworkConsole.CMD_NAME.size() == ClockworkConsole.Cmd.size()
			and ClockworkConsole.GLYPHS.size() == ClockworkConsole.Cmd.size(), str(names))
	ok("в палитре блоков — три заголовка и «иначе»; кнопки «конец» нет: он встаёт вместе с блоком",
			ClockworkConsole.BLOCKS == [REPEAT, WHILE, IF, ELSE], str(ClockworkConsole.BLOCKS))
	var glyphs: Dictionary = {}
	var helps: Array = []
	for c in range(1, ClockworkConsole.Cmd.size()):
		glyphs[str(ClockworkConsole.GLYPHS[c])] = true
		var help: String = ClockworkConsole.cmd_help(c)
		if help == "" or help.length() > 60 or help.contains("%"):
			helps.append("%d: «%s»" % [c, help])
	ok("у каждой команды и у каждой клетки блока свой значок", glyphs.size() == ClockworkConsole.Cmd.size() - 1)
	ok("у каждой команды есть объяснение в одну строку — не длиннее 60 знаков, с числами из баланса", helps.is_empty()
			and ClockworkConsole.cmd_help(TAKE).contains("до %d вещей" % CARRY), str(helps))
	ok("байт клетки «повтори»: число кругов — в старших битах, от %d до %d" % [ClockworkConsole.REP_MIN, ClockworkConsole.REP_MAX],
			ClockworkConsole.rep(3) == (REPEAT | (3 << 4)) and ClockworkConsole.rep(1) == ClockworkConsole.rep(2)
			and ClockworkConsole.rep(99) == ClockworkConsole.rep(9) and ClockworkConsole.cell_byte(REPEAT) == ClockworkConsole.rep(2)
			and ClockworkConsole.cell_byte(STEP | 0x30) == STEP
			and ClockworkConsole.cell_byte(ClockworkConsole.byte_of(ClockworkConsole.Cmd.size())) == 0
			and ClockworkConsole.cell_byte(ClockworkConsole.Cmd.KICK) == 0x10)
	var syntax: bool = not ClockworkConsole.is_syntax(ClockworkConsole.Why.NO_SUCH)
	var words: Array = []
	for why in [OPEN, STRAY_END, STRAY_ELSE, NESTED]:
		var text: String = ClockworkConsole.WHY_TEXT[why]
		words.append(text)
		syntax = syntax and ClockworkConsole.is_syntax(why) and text.length() <= 14 \
				and String(ClockworkConsole.WHY_FIX.get(why, "")).length() > 10
	ok("ленту, в которой блоки не сходятся, котик «не понимает»: четыре причины, у каждой — короткие слова и совет",
			syntax, str(words))
	var steps: String = " ".join(ItemNotes.howto(IDs.I.CLOCKWORK))
	ok("«как пользоваться» называет блоки", steps.contains("«Повтори»") and steps.contains("«пока»") and steps.contains("«если»")
			and not steps.contains("{"), steps)


func _words() -> void:
	var m: ClockworkConsole = ClockworkConsole.new()
	m.set_tape([ClockworkConsole.rep(3), STEP, END])
	ok("лента с блоком читается словами: число кругов — после «повтори»", m.tape_text() == "повтори 3, шаг, конец", m.tape_text())
	m.set_tape("повтори 4 шаг конец, пока шаг конец, если кругом иначе шаг конец")
	ok("ленту можно записать словами — и блоки в ней сходятся",
			m.tape_text() == "повтори 4, шаг, конец, пока, шаг, конец, если, кругом, иначе, шаг, конец"
			and m.tape_check() == [NONE, -1], "%s | %s" % [m.tape_text(), str(m.tape_check())])
	var glued: Array = ClockworkConsole.words_to_tape("повтори3, шаг, конец")
	var bare: Array = ClockworkConsole.words_to_tape("Повтори шаг конец")
	ok("число можно писать слитно; без числа — два круга", glued == [[ClockworkConsole.rep(3), STEP, END], ""]
			and bare == [[ClockworkConsole.rep(2), STEP, END], ""], "%s | %s" % [str(glued), str(bare)])
	var bad: Array = []
	for pair in [["повтори 12 шаг конец", "12"], ["шаг 3", "3"], ["шаг5", "шаг5"], ["шаг лети", "лети"],
			["повтори 3 4 конец", "4"], ["повтори1 конец", "повтори1"]]:
		var got: String = String(ClockworkConsole.words_to_tape(String(pair[0]))[1])
		if got != String(pair[1]):
			bad.append("«%s» → «%s»" % [pair[0], got])
	ok("чужое слово и число не на месте — названы: «12», «3», «шаг5», «лети»", bad.is_empty(), str(bad))
	# Клавиша «E» над пультом (HUD) встаёт над лентой: ленту видно и тогда, когда герой рядом.
	m.clear_tape()
	var bare_lift: float = m.mark_lift()
	m.set_tape("повтори 3 шаг конец")
	var one_row: float = m.mark_lift()
	var strip: Rect2 = m.tape_rect()
	m.set_tape("повтори 3 шаг конец повтори 3 шаг конец кругом шаг шаг")
	ok("клавиша «E» рисуется над лентой, а не поверх неё: чем выше лента, тем выше клавиша", bare_lift == 0.0
			and one_row >= -8.0 - strip.position.y and one_row <= -8.0 - strip.position.y + 2.0 and m.mark_lift() > one_row + 4.0,
			"без ленты %.0f, ряд %.0f, два ряда %.0f" % [bare_lift, one_row, m.mark_lift()])
	m.free()


func _parse() -> void:
	# 0 повтори, 1 пока, 2 шаг, 3 конец (пока), 4 кругом, 5 конец (повтори), 6 шаг.
	var p: Dictionary = ClockworkConsole.parse(_bytes("повтори 2 пока шаг конец кругом конец шаг"))
	ok("разбор: у каждой клетки — заголовок её блока, у блока — его «конец» и блок, в который он вложен",
			int(p["why"]) == NONE and int(p["n"]) == 7 and Array(p["head"]) == [0, 1, 1, 1, 0, 0, -1]
			and Array(p["parent"]).slice(0, 2) == [-1, 0] and int(p["close"][0]) == 5 and int(p["close"][1]) == 3,
			"%s | %s | %s" % [str(p["head"]), str(p["parent"]), str(p["close"])])
	ok("разбор: глубина — сколько блоков обнимают клетку", Array(p["depth"]) == [1, 2, 2, 2, 1, 1, 0], str(p["depth"]))
	var q: Dictionary = ClockworkConsole.parse(_bytes("если кругом иначе шаг конец"))
	ok("разбор: у «если» есть «иначе» и «конец»", int(q["why"]) == NONE and int(q["mid"][0]) == 2 and int(q["close"][0]) == 4
			and Array(q["head"]) == [0, 0, 0, 0, 0], "%s | %s" % [str(q["mid"]), str(q["head"])])
	var bad: Array = []
	for row in [["повтори 2 шаг", OPEN, 0], ["шаг конец", STRAY_END, 1], ["шаг иначе", STRAY_ELSE, 1],
			["повтори 2 иначе конец", STRAY_ELSE, 1], ["если шаг иначе шаг иначе конец", STRAY_ELSE, 4],
			["повтори 2 пока если шаг конец конец конец", NESTED, 2], ["повтори 2 пока шаг", OPEN, 1],
			["повтори 2 пока шаг конец конец если конец", NONE, -1]]:
		var r: Dictionary = ClockworkConsole.parse(_bytes(String(row[0])))
		if int(r["why"]) != int(row[1]) or int(r["at"]) != int(row[2]):
			bad.append("«%s»: причина %d, клетка %d" % [row[0], int(r["why"]), int(r["at"])])
	ok("разбор находит: нет «конец», лишний «конец», «иначе» без «если» и второе «иначе», третий блок внутрь",
			bad.is_empty(), "; ".join(bad))
	# Цвет блока на ленте: клетки блока залиты, команды подчёркнуты — у вложенного своя полоска.
	var bytes: PackedByteArray = _bytes("повтори 2 пока шаг конец кругом конец шаг")
	var base: Color = Color(0.1, 0.1, 0.1)
	var inner: Array = ClockworkConsole.cell_bands(bytes, p, 2)
	var outer_cmd: Array = ClockworkConsole.cell_bands(bytes, p, 4)
	var head_in: Array = ClockworkConsole.cell_bands(bytes, p, 1)
	ok("блок виден цветом: его клетки залиты, команды подчёркнуты; у вложенного блока — своя полоска",
			ClockworkConsole.cell_fill(bytes, p, 0, base) == ClockworkConsole.BLOCK_FILL[REPEAT]
			and ClockworkConsole.cell_fill(bytes, p, 3, base) == ClockworkConsole.BLOCK_FILL[WHILE]
			and ClockworkConsole.cell_fill(bytes, p, 2, base) == base and ClockworkConsole.cell_fill(bytes, p, 6, base) == base
			and inner == [ClockworkConsole.BLOCK_BAND[REPEAT], ClockworkConsole.BLOCK_BAND[WHILE]]
			and outer_cmd[0] == ClockworkConsole.BLOCK_BAND[REPEAT] and (outer_cmd[1] as Color).a == 0.0
			and head_in[0] == ClockworkConsole.BLOCK_BAND[REPEAT] and (head_in[1] as Color).a == 0.0
			and (ClockworkConsole.cell_bands(bytes, p, 6)[0] as Color).a == 0.0
			and (ClockworkConsole.cell_bands(bytes, p, 0)[0] as Color).a == 0.0, "%s | %s | %s" % [str(inner), str(outer_cmd), str(head_in)])
	var stray: PackedByteArray = _bytes("шаг конец")
	ok("«конец» без блока — серый", ClockworkConsole.cell_fill(stray, ClockworkConsole.parse(stray), 1, base) == ClockworkConsole.C_STRAY)


func _edit() -> void:
	var m: ClockworkConsole = ClockworkConsole.new()
	ok("заголовок блока встаёт на ленту вместе со своим «конец»", m.add_cmd(0, REPEAT) == "" and m.tape_text() == "повтори 2, конец",
			m.tape_text())
	m.add_cmd(1, STEP)
	var inner: String = m.add_cmd(2, WHILE)
	ok("команды встают между заголовком и «конец»; блок в блоке — можно", inner == ""
			and m.tape_text() == "повтори 2, шаг, пока, конец, конец" and m.blocks_at(3) == [0, 2] and m.blocks_at(2) == [0]
			and m.blocks_at(5).is_empty(), "%s | %s" % [m.tape_text(), str(m.blocks_at(3))])
	var deep: String = m.add_cmd(3, IF)
	ok("третий блок внутрь — нельзя: лента прежняя, пульт говорит почему", deep == ClockworkConsole.WHY_FIX[NESTED]
			and m.tape_len() == 5, deep)
	ok("«конец» отдельно не ставят; «иначе» вне «если» — тоже", m.add_cmd(1, END) != ""
			and m.add_cmd(1, ELSE) == ClockworkConsole.WHY_FIX[STRAY_ELSE] and m.add_cmd(5, ELSE) != "" and m.tape_len() == 5)
	ok("число кругов: от %d до %d, и только у «повтори»" % [ClockworkConsole.REP_MIN, ClockworkConsole.REP_MAX],
			m.set_num(0, 7) and m.reps_at(0) == 7 and not m.set_num(0, 1) and not m.set_num(0, 10) and not m.set_num(1, 3)
			and m.tape_text() == "повтори 7, шаг, пока, конец, конец", m.tape_text())
	ok("«убрать» заголовок: уходит и его «конец», команды блока остаются", m.erase_list(2) == [2, 3] and m.erase_cmd(2)
			and m.tape_text() == "повтори 7, шаг, конец", m.tape_text())
	ok("«убрать» «конец»: уходит весь блок, команда остаётся", m.erase_list(2) == [0, 2] and m.erase_cmd(2)
			and m.tape_text() == "шаг", m.tape_text())
	m.clear_tape()
	m.add_cmd(0, IF)
	m.add_cmd(1, TURN)
	var first: String = m.add_cmd(2, ELSE)
	var second: String = m.add_cmd(3, ELSE)
	m.add_cmd(3, STEP)
	ok("«иначе» встаёт внутрь «если» — и только одно", first == "" and second == ClockworkConsole.WHY_FIX[STRAY_ELSE]
			and m.tape_text() == "если, кругом, иначе, шаг, конец", "%s | %s" % [m.tape_text(), second])
	ok("«убрать» «иначе»: уходит только оно", m.erase_list(2) == [2] and m.erase_list(0) == [0, 2, 4] and m.erase_cmd(2)
			and m.tape_text() == "если, кругом, шаг, конец", m.tape_text())
	ok("«убрать» «если» с «иначе»: уходят все три клетки блока", m.add_cmd(2, ELSE) == "" and m.erase_cmd(0)
			and m.tape_text() == "кругом, шаг", m.tape_text())
	m.clear_tape()
	for i in Balance.CLOCKWORK_TAPE - 1:
		m.insert_cmd(0, STEP)
	var no_room: String = m.add_cmd(0, WHILE)
	ok("блоку нужны две клетки: на ленте с одной свободной он не встаёт", no_room.contains("две клетки")
			and m.tape_len() == Balance.CLOCKWORK_TAPE - 1 and m.add_cmd(0, STEP) == "" and m.add_cmd(0, STEP).contains("Лента полна"),
			no_room)
	m.free()


# ------------------------------------------------------------------ ПОВТОРЫ

func _repeat() -> void:
	var plain: ClockworkConsole = _track(0, 8)
	plain.set_tape([STEP, STEP, STEP])
	var t0: float = now_proc()
	plain.run()
	await _until_stops(plain, 5.0)
	var took_plain: float = now_proc() - t0
	var m: ClockworkConsole = _track(4, 8)
	m.set_tape("повтори 3 шаг конец")
	t0 = now_proc()
	ok("пуск ленты с блоком", m.run() and m.state == RUN and m.runs == 1)
	var seen: Array = await _trace(m, 6.0)
	var took: float = now_proc() - t0
	ok("«повтори 3, шаг, конец»: три шага, на клетке «повтори» — сколько кругов осталось: 3, 2, 1",
			seen == [[1, 2, 3], [1, 3, 2], [1, 4, 1]], str(seen))
	ok("готово: котик в трёх клетках от места, команд выполнено три; на клетке снова число блока", m.state == DONE
			and m.where() == Vector2i(4, 0) and m.steps == 3 and m.cur == -1 and m.reps_shown(0) == 3,
			"состояние %d, клетка %s, команд %d" % [m.state, m.where(), m.steps])
	ok("клетки блока такта не занимают: «повтори 3, шаг» идёт столько же, сколько «шаг, шаг, шаг»",
			absf(took - took_plain) < 0.25 and took > 1.4, "%.2f с и %.2f с" % [took, took_plain])
	ok("строка состояния: готово", m.status_text() == "готово: лента пройдена до конца", m.status_text())


func _nested() -> void:
	var m: ClockworkConsole = _track(8, 8)
	m.set_tape("повтори 2 повтори 3 шаг конец кругом конец")
	m.run()
	var both: bool = await wait_until(func() -> bool: return m.steps >= 1, 3.0)
	ok("блок в блоке: котик идёт по вложенному — у клетки шага два заголовка «повтори»", both and m.rep_heads(m.cur) == [0, 1]
			and m.reps_shown(0) == 2 and m.reps_shown(1) == 3, "%s, кругов %d и %d" % [str(m.rep_heads(m.cur)), m.reps_shown(0), m.reps_shown(1)])
	await _until_stops(m, 8.0)
	ok("«повтори 2: повтори 3: шаг; кругом»: туда три шага, обратно три — котик на месте, лицом как был", m.state == DONE
			and m.where() == Vector2i(1, 0) and m.facing() == 1 and m.steps == 8,
			"состояние %d, клетка %s, сторона %d, команд %d" % [m.state, m.where(), m.facing(), m.steps])


# ------------------------------------------------------------------ ПОКА

func _while() -> void:
	# Стена в шестой клетке от пульта.
	var m: ClockworkConsole = _track(12, 10)
	World.set_tile(m.cell.x + 6, m.cell.y, IDs.T.STONE)
	m.set_tape("пока шаг конец")
	m.run()
	await _until_stops(m, 6.0)
	ok("«пока, шаг, конец»: котик дошёл до стены и встал — без отказа", m.state == DONE and m.why == NONE
			and m.where() == Vector2i(5, 0) and m.steps == 4, "состояние %d, причина %d, клетка %s, шагов %d" % [m.state, m.why, m.where(), m.steps])
	ok("глаз котика: у стены впереди не свободно", not m.ahead_free())
	# Та же лента, а стена сразу перед котиком: ни одного круга.
	m.set_tape("пока шаг конец кругом")
	m.run()
	await _until_stops(m, 4.0)
	ok("впереди сразу стена: ни одного круга, лента идёт дальше", m.state == DONE and m.where() == Vector2i(5, 0)
			and m.facing() == -1 and m.steps == 1, "клетка %s, сторона %d, команд %d" % [m.where(), m.facing(), m.steps])
	# Обрыв: пол кончается за шестой клеткой.
	var edge: ClockworkConsole = _track(16, 6)
	edge.set_tape("пока шаг конец")
	edge.run()
	# Поводок: пол длиннее, чем пульт достаёт.
	var far: ClockworkConsole = _track(20, LEASH + 4)
	far.set_tape("пока шаг конец")
	far.run()
	await _until_stops(edge, 6.0)
	ok("обрыв — тоже «не свободно»: котик встал на краю, без отказа", edge.state == DONE and edge.where() == Vector2i(5, 0)
			and not edge.ahead_free(), "состояние %d, причина %d, клетка %s" % [edge.state, edge.why, edge.where()])
	await _until_stops(far, 10.0)
	ok("поводок кончился — «не свободно»: котик встал в %d клетках от пульта, без отказа" % LEASH, far.state == DONE
			and far.where() == Vector2i(LEASH, 0) and far.steps == LEASH - 1,
			"состояние %d, причина %d, клетка %s" % [far.state, far.why, far.where()])


func _empty_while() -> void:
	# «Пока» внутри «повтори», а впереди сразу стена: блоки такта не занимают и тут — три
	# «кругом» идут подряд, как без блоков («кругом» дважды — и снова стена).
	var spin: ClockworkConsole = _track(24, 3, COL)
	World.set_tile(spin.cell.x + 2, spin.cell.y, IDs.T.STONE)
	spin.set_tape("повтори 3 пока шаг конец кругом кругом конец")
	var t0: float = now_proc()
	spin.run()
	await _until_stops(spin, 6.0)
	var took: float = now_proc() - t0
	ok("«пока» внутри «повтори» у стены: шесть «кругом» за шесть тактов — блоки такта не занимают", spin.state == DONE
			and spin.steps == 6 and spin.where() == Vector2i(1, 0) and took > 2.9 and took < 3.6,
			"состояние %d, команд %d, %.2f с" % [spin.state, spin.steps, took])
	var m: ClockworkConsole = _track(24, 8)
	m.set_tape("пока конец кругом")
	m.run()
	await wait(1.6)
	ok("пустое «пока»: котик ждёт, пока впереди свободно, — программа идёт, игра не висит", m.state == RUN and m.steps == 0
			and m.where() == Vector2i(1, 0) and m.facing() == 1, "состояние %d, команд %d" % [m.state, m.steps])
	World.set_tile(m.cell.x + 2, m.cell.y, IDs.T.STONE)
	await _until_stops(m, 3.0)
	ok("перед котиком встала стена — «пока» кончилось, лента пошла дальше", m.state == DONE and m.facing() == -1
			and m.steps == 1, "состояние %d, сторона %d, команд %d" % [m.state, m.facing(), m.steps])


# ------------------------------------------------------------------ ЕСЛИ

func _if_else() -> void:
	# Коридор: слева за пультом — обрыв, справа в четвёртой клетке — стена.
	var m: ClockworkConsole = _track(28, 8)
	World.set_tile(m.cell.x + 4, m.cell.y, IDs.T.STONE)
	m.set_tape("повтори 6 если кругом иначе шаг конец конец")
	m.run()
	await _until_stops(m, 6.0)
	ok("«если стена — кругом, иначе — шаг» шесть раз: до стены, поворот и назад к пульту", m.state == DONE
			and m.where() == Vector2i(0, 0) and m.facing() == -1 and m.steps == 6,
			"состояние %d, причина %d, клетка %s, сторона %d" % [m.state, m.why, m.where(), m.facing()])
	# Котик у обрыва лицом к нему: «если» без «иначе».
	m.set_tape("если кругом конец шаг")
	m.run()
	await _until_stops(m, 4.0)
	ok("«если» без «иначе»: у обрыва — «кругом», потом шаг", m.state == DONE and m.where() == Vector2i(1, 0)
			and m.facing() == 1 and m.steps == 2, "клетка %s, сторона %d, команд %d" % [m.where(), m.facing(), m.steps])
	m.run()
	await _until_stops(m, 4.0)
	ok("впереди свободно — команды «если» пропущены, сделан только шаг", m.state == DONE and m.where() == Vector2i(2, 0)
			and m.facing() == 1 and m.steps == 1, "клетка %s, команд %d" % [m.where(), m.steps])


func _stairs() -> void:
	# Пол, ступенька, пол, ступенька: «если стена — вверх, иначе — шаг».
	var m: ClockworkConsole = _track(34, 4)
	for x in range(m.cell.x + 4, m.cell.x + 7):
		World.set_tile(x, m.cell.y, IDs.T.STONE)
	for x in range(m.cell.x + 7, m.cell.x + 10):
		World.set_tile(x, m.cell.y - 1, IDs.T.STONE)
	m.set_tape("повтори 6 если вверх иначе шаг конец конец")
	m.run()
	await _until_stops(m, 6.0)
	ok("лестница по одной ленте: ровно — шаг, ступенька — вверх; котик поднялся на две ступеньки", m.state == DONE
			and m.where() == Vector2i(7, -2) and m.steps == 6, "состояние %d, причина %d, клетка %s" % [m.state, m.why, m.where()])


# ------------------------------------------------------------------ ОТКАЗЫ

func _refusal_in_loop() -> void:
	var m: ClockworkConsole = _track(38, 4)
	m.set_tape("повтори 5 шаг конец")
	m.run()
	await _until_stops(m, 5.0)
	ok("отказ внутри блока: два шага сделаны, третий — «не могу: обрыв»; на клетке «повтори» — осталось три круга",
			m.state == FAIL and m.why == ClockworkConsole.Why.CLIFF and m.cur == 1 and m.where() == Vector2i(3, 0)
			and m.steps == 2 and m.reps_shown(0) == 3 and m.refusal_text() == "Не могу: обрыв",
			"состояние %d, причина %d, клетка ленты %d, котик %s, кругов %d" % [m.state, m.why, m.cur, m.where(), m.reps_shown(0)])
	ok("строка состояния называет причину и команду", m.status_text() == "не могу: обрыв (команда 2 — «шаг»)", m.status_text())


func _not_understood() -> void:
	var m: ClockworkConsole = _track(42, 6)
	m.set_tape("повтори 3 шаг")
	var started: bool = m.run()
	ok("блок без «конец»: пуск не удался — котик стоит у пульта и говорит «Не понимаю»", not started and m.state == FAIL
			and m.why == OPEN and m.cur == 0 and m.at_home and m.runs == 0 and m.refusal_text() == "Не понимаю: нет «конец»",
			"состояние %d, причина %d, клетка %d, «%s»" % [m.state, m.why, m.cur, m.refusal_text()])
	var cloud: Rect2 = Workers.label_box(m.refusal_at(), m.refusal_text(), "")
	ok("облачко котика у пульта висит над лентой, а клавиша «E» — над облачком", cloud.end.y <= m.tape_rect().position.y
			and m.mark_lift() >= -8.0 - cloud.position.y, "облачко %s, лента %s, подъём %.0f" % [cloud, m.tape_rect(), m.mark_lift()])
	ok("плашка и строка состояния: «не понимаю», а не «не могу»",
			m.logic_hint() == "Пульт: не понимаю ленту · [E] — поправить"
			and m.status_text() == "не понимаю: нет «конец» (команда 1 — «повтори»)", "%s | %s" % [m.logic_hint(), m.status_text()])
	var said: String = m.net_cmd(player, ClockworkConsole.ACT_RUN, 0)
	ok("кнопка «пуск» отвечает, как починить ленту", said.begins_with("Не понимаю: нет «конец».") and said.contains("поставь его"), said)
	# Луч пускает такого котика снова и снова — тот же отказ второй раз не звучит.
	m.anim = 0.0
	var again: bool = m.run(true)
	var quiet: bool = not again and m.anim == 0.0 and m.state == FAIL
	m.run()
	ok("луч в пульт с такой лентой: тот же отказ звучит один раз, «пуск» игрока — снова", quiet and m.anim > 0.0)
	var bad: Array = []
	for row in [["шаг конец", STRAY_END, 1, "Не понимаю: лишний «конец»"], ["шаг иначе", STRAY_ELSE, 1, "Не понимаю: нет «если»"],
			["повтори 2 пока если шаг конец конец конец", NESTED, 2, "Не понимаю: много блоков"]]:
		m.set_tape(String(row[0]))
		if m.run() or m.state != FAIL or m.why != int(row[1]) or m.cur != int(row[2]) or m.refusal_text() != String(row[3]):
			bad.append("«%s»: состояние %d, причина %d, клетка %d, «%s»" % [row[0], m.state, m.why, m.cur, m.refusal_text()])
	ok("лишний «конец», «иначе» без «если», третий блок внутрь — у каждого свои слова и своя клетка", bad.is_empty(), "; ".join(bad))
	m.set_tape("повтори 3 шаг конец")
	ok("ленту поправили — пуск удался", m.state == IDLE and m.run() and m.state == RUN and m.runs == 1)
	await _until_stops(m, 5.0)
	ok("и котик прошёл три клетки", m.state == DONE and m.where() == Vector2i(4, 0))
	# Лента из сохранения, в которой блоки не сходятся: котик встаёт на первом же такте.
	var st: Dictionary = m.save_state()
	st["tape"] = [ClockworkConsole.rep(2), STEP]
	st["run"] = RUN
	st["pc"] = 1
	st["left"] = 0.0
	m.load_state(st)
	await _until_stops(m, 3.0)
	ok("кривая лента из сохранения: котик её не понимает и встаёт, а игра цела", m.state == FAIL and m.why == OPEN and m.cur == 0,
			"состояние %d, причина %d, клетка %d" % [m.state, m.why, m.cur])


# ------------------------------------------------------------------ КУРЬЕР

func _courier() -> void:
	var m: ClockworkConsole = _track(46, 10)
	var box: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	Workplace.stow(box, COAL, 6)
	var e: Ember = put_machine("Ember", m.cell + Vector2i(6, 0), 0) as Ember
	e.burn_left = Balance.EMBER_COAL_SECONDS
	m.set_tape("возьми повтори 4 шаг конец положи кругом повтори 4 шаг конец кругом")
	ok("курьер с блоками: десять клеток ленты вместо двенадцати", m.tape_len() == 10 and m.tape_check() == [NONE, -1],
			"%d клеток" % m.tape_len())
	m.run()
	await _until_stops(m, 9.0)
	ok("взял уголь, отнёс в огонёк и вернулся к пульту лицом к сундуку", m.state == DONE and e.coal == CARRY
			and chest_count(box, COAL) == 6 - CARRY and m.hold_n == 0 and m.where() == m.home() and m.facing() == m.home_face()
			and m.steps == 12, "состояние %d, причина %d, угля в огоньке %d, котик %s, команд %d" % [m.state, m.why, e.coal,
			m.where(), m.steps])


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func _save_load() -> void:
	var m: ClockworkConsole = _track(50, 10)
	m.slow = true
	m.set_tape("повтори 4 шаг конец кругом")
	m.run()
	await wait_until(func() -> bool: return m.steps >= 2, 5.0)
	var st: Dictionary = m.save_state()
	var reps = st.get("reps", [])
	ok("сохранение посреди блока помнит, сколько кругов осталось", reps is Array and (reps as Array).size() == 4
			and int(reps[0]) == 3 and st.get("tape") == [ClockworkConsole.rep(4), STEP, END, TURN] and int(st.get("pc", -1)) == 2,
			str(st))
	ok("запись — из простых типов: кодируется без объектов", bytes_to_var(var_to_bytes(st)) == st)
	var copy: ClockworkConsole = _track(50, 10, COL)
	copy.load_state(st)
	ok("загрузка: та же лента, тот же круг", copy.tape_text() == "повтори 4, шаг, конец, кругом" and copy.state == RUN
			and copy.reps_shown(0) == 3 and copy.where() == Vector2i(3, 0), "кругов %d, котик %s" % [copy.reps_shown(0), copy.where()])
	await _until_stops(copy, 8.0)
	await _until_stops(m, 8.0)
	ok("после загрузки блок доходит до конца — туда же, куда и без неё", copy.state == DONE and m.state == DONE
			and copy.where() == m.where() and copy.where() == Vector2i(5, 0) and copy.facing() == -1,
			"копия %s, образец %s" % [copy.where(), m.where()])
	ok("готовая программа счётчиков в запись не кладёт", not m.save_state().has("reps"))
	var odd: ClockworkConsole = ClockworkConsole.new()
	odd.load_state({"kind": "Clockwork", "cell": Vector2i.ZERO, "dir": 0, "tape": [REPEAT, STEP, END, 0x30, STEP | 0x50],
			"run": RUN, "reps": [99, 7, 7]})
	ok("кривая запись: «повтори» без числа — два круга, клетка без команды выброшена, счётчик — в пределах",
			odd.tape_text() == "повтори 2, шаг, конец, шаг" and int(odd._reps[0]) == ClockworkConsole.REP_MAX
			and int(odd._reps[1]) == 0, "%s | %s" % [odd.tape_text(), str(odd._reps)])
	odd.free()


func _net() -> void:
	var m: ClockworkConsole = _track(54, 10)
	m.set_tape("повтори 3 повтори 2 шаг конец конец")
	m.run()
	m._left = 0.0
	m._advance()
	var twin: ClockworkConsole = ClockworkConsole.new()
	var pack: PackedByteArray = m.net_state()
	var used: int = twin.apply_net_state(pack)
	ok("net_state: хвост — %d байт и байт краски, прочитан целиком" % (ClockworkConsole.NET_TAIL + Balance.CLOCKWORK_TAPE),
			used == pack.size() and ClockworkConsole.NET_TAIL == 13
			and pack.size() == MachineBase.NET_BASE_BYTES + ClockworkConsole.NET_TAIL + Balance.CLOCKWORK_TAPE + 1,
			"%d из %d" % [used, pack.size()])
	ok("до клиента доезжают лента с блоками и счётчики кругов", twin.tape_text() == "повтори 3, повтори 2, шаг, конец, конец"
			and twin.state == RUN and twin.cur == 2 and twin.reps_shown(0) == 3 and twin.reps_shown(1) == 2,
			"«%s», кругов %d и %d" % [twin.tape_text(), twin.reps_shown(0), twin.reps_shown(1)])
	m._advance()
	m._advance()
	twin.apply_net_state(m.net_state())
	ok("внутренний блок прошёл и начат заново: у клиента на клетках 2 и 2", m.reps_shown(0) == 2 and m.reps_shown(1) == 2
			and twin.reps_shown(0) == 2 and twin.reps_shown(1) == 2 and twin.where() == Vector2i(4, 0),
			"хост %d и %d, клиент %d и %d" % [m.reps_shown(0), m.reps_shown(1), twin.reps_shown(0), twin.reps_shown(1)])
	m.stop()
	twin.apply_net_state(m.net_state())
	ok("стоп: на клетках снова числа блоков", twin.reps_shown(0) == 3 and twin.reps_shown(1) == 2 and twin.state == IDLE)
	twin.free()
	# Команды окна у хоста.
	m.net_cmd(player, ClockworkConsole.ACT_CLEAR, 0)
	var put: String = m.net_cmd(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(0, REPEAT))
	m.net_cmd(player, ClockworkConsole.ACT_NUM, ClockworkConsole.insert_arg(0, 7))
	m.net_cmd(player, ClockworkConsole.ACT_NUM, ClockworkConsole.insert_arg(0, 1))
	m.net_cmd(player, ClockworkConsole.ACT_NUM, ClockworkConsole.insert_arg(1, 5))
	var stray: String = m.net_cmd(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(1, ELSE))
	ok("команды окна у хоста: блок встаёт парой, число кругов — от %d до %d, «иначе» вне «если» — отказ словами" % [
			ClockworkConsole.REP_MIN, ClockworkConsole.REP_MAX], put == "" and m.tape_text() == "повтори 7, конец"
			and stray == ClockworkConsole.WHY_FIX[STRAY_ELSE], "%s | %s" % [m.tape_text(), stray])
	m.net_cmd(player, ClockworkConsole.ACT_ERASE, 1)
	var arg: int = ClockworkConsole.insert_arg(15, ClockworkConsole.REP_MAX)
	var back: Dictionary = NetCodec.decode_inv_args(NetCodec.InvOp.NEURON, NetCodec.encode_inv_args(NetCodec.InvOp.NEURON,
			{"cell": 77, "act": ClockworkConsole.ACT_NUM, "arg": arg}))
	ok("«убрать» по «конец» снимает блок; команда «клетка — число» помещается в байт аргумента", m.tape_len() == 0 and arg <= 255
			and int(back.get("act", -1)) == ClockworkConsole.ACT_NUM and int(back.get("arg", -1)) == arg, m.tape_text())


# ------------------------------------------------------------------ ОКНО

func _window() -> void:
	var m: ClockworkConsole = _track(4, 10, COL)
	stand_at_cell(m.cell)
	await wait(0.2)
	UI.open_clockwork(m)
	var w: ClockworkPanel = UI.clockwork
	var bs: Dictionary = w.buttons()
	ok("в окне — ряд блоков: «повтори», «пока», «если», «иначе»; кнопки «конец» нет", w.visible and bs.has("cmd:%d" % REPEAT)
			and bs.has("cmd:%d" % WHILE) and bs.has("cmd:%d" % IF) and bs.has("cmd:%d" % ELSE) and not bs.has("cmd:%d" % END),
			str(bs.keys()))
	w.press("cmd:%d" % REPEAT)
	ok("«повтори» встаёт двумя клетками, курсор — между ними; окно объясняет команду", m.tape_text() == "повтори 2, конец"
			and w.caret == 1 and w.note == ClockworkConsole.cmd_help(REPEAT), "%s | курсор %d | %s" % [m.tape_text(), w.caret, w.note])
	ok("строка состояния: сколько кругов и как это поменять", w.status_line().contains("Повторов — 2")
			and w.status_line().contains("нажми на клетку «повтори» ещё раз"), w.status_line())
	w.press("cmd:%d" % STEP)
	ok("команда встала внутрь блока; окно объясняет и её", m.tape_text() == "повтори 2, шаг, конец" and w.caret == 2
			and w.note == ClockworkConsole.cmd_help(STEP), "%s | %s" % [m.tape_text(), w.note])
	var head: Rect2 = bs["slot:0"]
	var right: Vector2 = Vector2(head.end.x - 4.0, head.get_center().y)
	w.click(right)
	ok("тап по клетке «повтори» ставит курсор сразу за ней и говорит, что это за команда", w.caret == 1 and m.reps_at(0) == 2
			and w.note == ClockworkConsole.cmd_help(REPEAT), "курсор %d, кругов %d, «%s»" % [w.caret, m.reps_at(0), w.note])
	w.click(right)
	ok("ещё тап — на круг больше", m.reps_at(0) == 3 and w.note.contains("Повторов — 3")
			and m.tape_text() == "повтори 3, шаг, конец" and w.caret == 1, "%s | %s" % [m.tape_text(), w.note])
	for i in 7:
		w.click(right)
	ok("после девяти кругов — снова два", m.reps_at(0) == 2, "кругов %d" % m.reps_at(0))
	w.click(right)
	w.click(Vector2(head.position.x + 4.0, head.get_center().y))
	ok("тап по левой половине клетки — курсор перед ней, число прежнее", w.caret == 0 and m.reps_at(0) == 3)
	w.press("cmd:%d" % ELSE)
	ok("«иначе» вне «если» не встаёт: лента и курсор прежние, окно говорит почему", m.tape_len() == 3 and w.caret == 0
			and w.note == ClockworkConsole.WHY_FIX[STRAY_ELSE], "%s | курсор %d | %s" % [m.tape_text(), w.caret, w.note])
	w.press("slot:1")
	w.press("cmd:%d" % WHILE)
	ok("блок в блоке: «пока» встал внутрь «повтори»", m.tape_text() == "повтори 3, шаг, пока, конец, конец" and w.caret == 3,
			"%s | курсор %d" % [m.tape_text(), w.caret])
	w.press("cmd:%d" % IF)
	ok("третий блок внутрь не встаёт: окно говорит почему", m.tape_len() == 5 and w.caret == 3
			and w.note == ClockworkConsole.WHY_FIX[NESTED], "%s | курсор %d | %s" % [m.tape_text(), w.caret, w.note])
	w.press("erase")
	ok("«убрать» заголовок блока: ушёл и его «конец»", m.tape_text() == "повтори 3, шаг, конец" and w.caret == 2,
			"%s | курсор %d" % [m.tape_text(), w.caret])
	w.press("slot:2")
	w.press("erase")
	ok("«убрать» «конец»: ушёл весь блок, команда осталась, курсор — за ней", m.tape_text() == "шаг" and w.caret == 1,
			"%s | курсор %d" % [m.tape_text(), w.caret])
	w.press("clear")
	w.press("cmd:%d" % WHILE)
	w.press("cmd:%d" % STEP)
	w.press("run")
	ok("пуск ленты с блоком из окна: программа пошла, окно закрылось", m.tape_text() == "пока, шаг, конец" and m.state == RUN
			and not w.visible, "%s | состояние %d" % [m.tape_text(), m.state])
	await _until_stops(m, 8.0)
	ok("котик дошёл до края дорожки и встал без отказа", m.state == DONE and m.where() == Vector2i(9, 0),
			"состояние %d, причина %d, клетка %s" % [m.state, m.why, m.where()])
	# Лента, которую котик не понял (такую окном не собрать — она из файла мира).
	m.set_tape("шаг конец")
	UI.open_clockwork(m)
	w.press("run")
	ok("лента, в которой блоки не сходятся: окно остаётся и говорит, как её починить", w.visible and m.state == FAIL
			and w.note.begins_with("Не понимаю: лишний «конец».") and w.status_line().begins_with("Не понимаю: лишний «конец» (команда 2 — «конец»)")
			and w.status_line().contains("убери его"), "%s | %s" % [w.note, w.status_line()])
	w.press("slot:1")
	w.press("erase")
	ok("лишний «конец» убрали — лента снова понятна", m.tape_text() == "шаг" and m.state == IDLE and m.tape_check() == [NONE, -1])
	w.press("close")


func _layouts() -> void:
	var gap: float = ClockworkPanel.GAP
	var wide: Dictionary = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), ClockworkPanel.MIN_WIDE), false, true)
	var run_r: Rect2 = wide["run"]
	var slow_r: Rect2 = wide["slow"]
	var first: Rect2 = wide["slot:0"]
	ok("лёжа: лента слева, пуск и стоп — справа от неё, вровень с её рядами",
			run_r.position.x > (wide["slot:7"] as Rect2).end.x and run_r.position.y == first.position.y
			and run_r.size.y == first.size.y and slow_r.position.y == (wide["slot:8"] as Rect2).position.y
			and (wide["stop"] as Rect2).position.x > run_r.end.x and (wide["home"] as Rect2).position.x > slow_r.end.x
			and first.size.x >= 44.0, "клетка %.0f px, пуск %s" % [first.size.x, run_r])
	var step_r: Rect2 = wide["cmd:%d" % STEP]
	var rep_r: Rect2 = wide["cmd:%d" % REPEAT]
	var else_r: Rect2 = wide["cmd:%d" % ELSE]
	# Во втором ряду WIDE_COLS мест, в первом — команды до него (их больше, кнопки уже).
	var top_n: int = ClockworkConsole.PALETTE.size() + ClockworkConsole.BLOCKS.size() + 2 - ClockworkPanel.WIDE_COLS
	var last_top: Rect2 = wide["cmd:%d" % ClockworkConsole.PALETTE[top_n - 1]]
	ok("лёжа: блоки — во втором ряду палитры, за последними командами; за ними — «убрать» и «очистить»",
			rep_r.position.y > step_r.end.y and rep_r.size.y == step_r.size.y and last_top.position.y == step_r.position.y
			and else_r.position.y == rep_r.position.y and (wide["erase"] as Rect2).position.y == rep_r.position.y
			and is_equal_approx((wide["erase"] as Rect2).position.x, else_r.end.x + gap)
			and absf((wide["clear"] as Rect2).end.x - last_top.end.x) <= 8.0, "%s | %s" % [rep_r, wide["erase"]])
	var tall: Dictionary = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), ClockworkPanel.MIN_TALL), true, true)
	var rep_t: Rect2 = tall["cmd:%d" % REPEAT]
	ok("стоя: блоки — третьим рядом палитры, «иначе» — в четвёртом, рядом с «убрать» и «очистить»",
			rep_t.position.y > (tall["cmd:%d" % TAKE] as Rect2).end.y and (tall["cmd:%d" % ELSE] as Rect2).position.y > rep_t.end.y
			and (tall["erase"] as Rect2).position.y == (tall["cmd:%d" % ELSE] as Rect2).position.y and rep_t.size.x >= 88.0
			and (tall["slow"] as Rect2).position.y == (tall["stop"] as Rect2).position.y, "%s" % rep_t)
	var font: Font = ThemeDB.fallback_font
	var tight: Array = []
	for lay in [[ClockworkPanel.MIN_DESK, false, false], [ClockworkPanel.MIN_WIDE, false, true], [ClockworkPanel.MIN_TALL, true, true]]:
		var bs: Dictionary = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), lay[0]), bool(lay[1]), bool(lay[2]))
		for c in ClockworkConsole.BLOCKS:
			var label: float = font.get_string_size(ClockworkConsole.CMD_NAME[c], HORIZONTAL_ALIGNMENT_LEFT, -1, int(UI.FONT["small"])).x
			if label > (bs["cmd:%d" % c] as Rect2).size.x - 4.0:
				tight.append("%s: %.0f из %.0f" % [ClockworkConsole.CMD_NAME[c], label, (bs["cmd:%d" % c] as Rect2).size.x])
		for pair in [["home", "НА МЕСТО"], ["slow", "МЕДЛЕННО: НЕТ"]]:
			var label2: float = font.get_string_size(String(pair[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(UI.FONT["small"])).x
			if label2 > (bs[pair[0]] as Rect2).size.x - 6.0:
				tight.append("%s: %.0f из %.0f" % [pair[1], label2, (bs[pair[0]] as Rect2).size.x])
	ok("подписи кнопок блоков, «на место» и «медленно» помещаются в самых тесных окнах", tight.is_empty(), "; ".join(tight))
	# Строка окна — одна: объяснение команды не длиннее самого узкого окна.
	var room: float = ClockworkPanel.MIN_TALL.x - 2.0 * ClockworkPanel.PAD
	var long: Array = []
	for c in range(1, ClockworkConsole.Cmd.size()):
		var width: float = font.get_string_size(ClockworkConsole.cmd_help(c), HORIZONTAL_ALIGNMENT_LEFT, -1, int(UI.FONT["small"])).x
		if width > room:
			long.append("%s: %.0f из %.0f" % [ClockworkConsole.CMD_NAME[c], width, room])
	for text in ClockworkConsole.WHY_FIX.values() + ["Повторов — 9. Нажми на клетку ещё раз — станет больше."]:
		var width2: float = font.get_string_size(String(text), HORIZONTAL_ALIGNMENT_LEFT, -1, int(UI.FONT["small"])).x
		if width2 > room:
			long.append("%s: %.0f из %.0f" % [text, width2, room])
	ok("объяснения команд и отказов входят в строку окна стоя", long.is_empty(), "; ".join(long))


func _world_file() -> void:
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://worlds/clockwork_yard.json"))
	j["structures"][0]["legend"]["C"]["state"]["tape"] = "возьми повтори 3 шаг конец положи"
	var r: Dictionary = WorldPack.parse(JSON.stringify(j))
	var tape: Array = []
	for s in ((r["pack"] as Dictionary).get("structures", [{}])[0] as Dictionary).get("machines", []):
		if String(s["kind"]) == "Clockwork":
			tape = (s.get("state", {}) as Dictionary).get("tape", [])
	ok("лента с блоком в файле мира — теми же словами", bool(r["ok"]) and tape == [TAKE, ClockworkConsole.rep(3), STEP, END, PUT],
			"%s | %s" % [str(tape), str(r.get("errors", []))])
	var said: Array = []
	for pair in [["повтори 3 шаг", "нет «конец» (клетка 1)"], ["шаг конец", "лишний «конец» (клетка 2)"],
			["шаг лети", "повтори N, пока, если, иначе, конец"], ["повтори 12 шаг конец", "«12»"],
			[" ".join(PackedStringArray(_many("шаг", Balance.CLOCKWORK_TAPE + 1))), "помещается %d" % Balance.CLOCKWORK_TAPE]]:
		j["structures"][0]["legend"]["C"]["state"]["tape"] = String(pair[0])
		var errors: Array = WorldPack.parse(JSON.stringify(j))["errors"]
		if errors.is_empty() or not String(errors[0]).contains(String(pair[1])):
			said.append("«%s» → %s" % [String(pair[0]).substr(0, 24), str(errors)])
	ok("файл мира с лентой, которую котик не поймёт, не грузится: нет «конец», лишний «конец», чужое слово, число не то, лента длинна",
			said.is_empty(), "; ".join(said))
	ok("справка файла мира называет слова блоков", JSON.stringify(PackReport.reference_data()).contains("повтори 3 шаг конец"))


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Дорожка: пол длиной n клеток в ряду row и столбце col площадки, пульт — в её первой клетке.
func _track(row: int, n: int, col: int = 0) -> ClockworkConsole:
	var y: int = _o.y + row
	for x in range(_o.x + col, _o.x + col + n):
		World.set_tile(x, y + 1, IDs.T.STONE)
	return put_machine("Clockwork", Vector2i(_o.x + col, y), 0) as ClockworkConsole


func _bytes(words: String) -> PackedByteArray:
	return PackedByteArray(ClockworkConsole.words_to_tape(words)[0])


func _many(word: String, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(word)
	return out


## Что котик делал, пока программа шла: [клетка ленты, где стоит (по x), число на клетке
## «повтори» в начале ленты] на каждой выполненной команде.
func _trace(m: ClockworkConsole, timeout: float) -> Array:
	var out: Array = []
	var last: int = 0
	var t0: float = now_proc()
	while m.state == RUN and now_proc() - t0 < timeout:
		if m.steps != last:
			last = m.steps
			out.append([m.cur, m.where().x, m.reps_shown(0)])
		await await_frame()
	return out


func _until_stops(m: ClockworkConsole, timeout: float) -> void:
	await wait_until(func() -> bool: return m.state != RUN, timeout)
