extends ScenarioBase
## Задачки заводного котика (ADR-008, § 3.9; этап 5): тринадцать целей в журнале (с этапа 7 — и гол).
## Дорожки в небе слева от лагеря: пол из камня, пульт в начале, котик рядом.
##  * тринадцать задачек, у каждой — название и подсказка с числом из ClockworkTasks.NEED;
##  * какие задачки решает счёт пуска — таблицей случаев (ClockworkTasks.solved_by);
##  * в проверках счёт выключен, пока сценарий его не включит; пуск гостя сетевого мира хозяину
##    не засчитывается; отказ посреди ленты ничего не решает;
##  * каждая задачка решается настоящей лентой: первая программа, туда и обратно, лестница,
##    курьер, пуск лучом, перфокарта, «повтори», «пока», «если — иначе», маляр, забор, тоннель;
##    то, чего для задачки мало (два шага, один круг, одна клетка краски), её не решает;
##  * решил — котик говорит об этом строкой; первой задачке — ещё и где лежат остальные,
##    последней — что решены все; решённая второй раз молчит;
##  * решённое лежит в профиле и читается из него заново;
##  * журнал: в карточке пульта — счёт, решённые одной строкой, у нерешённых — что попробовать;
##  * маска задачек, которой хозяин сетевого мира говорит гостю, что решил его пуск;
##  * в мастерской задачки решаются тоже.

const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const UP: int = ClockworkConsole.Cmd.UP
const DOWN: int = ClockworkConsole.Cmd.DOWN
const TAKE: int = ClockworkConsole.Cmd.TAKE
const PUT: int = ClockworkConsole.Cmd.PUT
const PAINT: int = ClockworkConsole.Cmd.PAINT
const PLACE: int = ClockworkConsole.Cmd.PLACE
const DIG: int = ClockworkConsole.Cmd.DIG
const WHILE: int = ClockworkConsole.Cmd.WHILE
const IF: int = ClockworkConsole.Cmd.IF
const ELSE: int = ClockworkConsole.Cmd.ELSE
const END: int = ClockworkConsole.Cmd.END
const DONE: int = ClockworkConsole.St.DONE
const FAIL: int = ClockworkConsole.St.FAIL
const RUN: int = ClockworkConsole.St.RUN
const T_STONE: int = IDs.T.STONE
## Второй столбец дорожек — на столько клеток правее первого.
const COL: int = 24

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 86, 6)
	clear_box(_o - Vector2i(4, 4), 52, 44)
	await wait(0.2)
	_clear_tasks()
	_data()
	_table()
	await _off_and_guest()
	await _walk()
	await _carry()
	await _blocks()
	await _deeds()
	_profile_and_journal()
	await _workshop()
	_clear_tasks()
	ClockworkTasks.in_scenario = false
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var keys: Array = ClockworkTasks.keys()
	ok("тринадцать задачек: ходить, носить, блоки, дела, мячик", keys == ["first", "there_back", "stairs", "courier", "beam", "card",
			"repeat", "while", "if_else", "paint", "fence", "tunnel", "goal"] and ClockworkTasks.total() == 13, str(keys))
	var notes: Array = []
	var titles: Dictionary = {}
	for key in keys:
		var title: String = ClockworkTasks.title_of(key)
		var hint: String = ClockworkTasks.hint_of(key)
		titles[title] = true
		if title == "" or title.length() > 20 or hint == "" or hint.length() > 80 or hint.contains("{") or not hint.ends_with("."):
			notes.append("%s: «%s» — «%s»" % [key, title, hint])
		if ClockworkTasks.NEED.has(key) and not hint.contains(str(ClockworkTasks.NEED[key])):
			notes.append("%s: в подсказке нет числа %d" % [key, int(ClockworkTasks.NEED[key])])
	ok("у каждой задачки — своё короткое название и подсказка не длиннее 80 знаков, с числом задачки",
			notes.is_empty() and titles.size() == keys.size(), str(notes))
	ok("числа задачек: 3 команды, 4 шага, 2 ступеньки, 3 круга, 5 клеток краски, 3 блока",
			ClockworkTasks.NEED == {"first": 3, "there_back": 4, "stairs": 2, "repeat": 3, "while": 3, "paint": 5, "fence": 3, "tunnel": 3},
			str(ClockworkTasks.NEED))
	ok("подсказки говорят по-русски: «4 шага», «2 ступеньки», «5 клеток», «3 блока»",
			ClockworkTasks.hint_of("there_back").begins_with("4 шага") and ClockworkTasks.hint_of("stairs").contains("на 2 ступеньки")
			and ClockworkTasks.hint_of("paint") == "Покрась 5 клеток пола за один пуск." and ClockworkTasks.hint_of("tunnel") == "Выкопай 3 блока за один пуск.")
	ok("задачки, которой нет, нет: ни названия, ни подсказки, ни записи", ClockworkTasks.title_of("fly") == ""
			and ClockworkTasks.hint_of("fly") == "" and ClockworkTasks.note("fly").is_empty())


func _table() -> void:
	var cases: Array = [
		[{"cmds": 2}, []],
		[{"cmds": 3}, ["first"]],
		[{"cmds": 4, "moves": 4, "back": false}, ["first"]],
		[{"cmds": 5, "moves": 4, "back": true}, ["first", "there_back"]],
		[{"cmds": 3, "moves": 3, "back": true}, ["first"]],
		[{"cmds": 2, "moves": 2, "ups": 2}, ["stairs"]],
		[{"cmds": 1, "moves": 1, "ups": 1}, []],
		[{"cmds": 2, "carried": 0}, []],
		[{"cmds": 2, "carried": 4}, ["courier"]],
		[{"cmds": 1, "beam": true}, ["beam"]],
		[{"cmds": 0, "beam": true}, []],
		[{"cmds": 3, "rounds": 3}, ["first", "repeat"]],
		[{"cmds": 2, "rounds": 2}, []],
		[{"cmds": 0, "rounds": 3}, []],
		[{"cmds": 3, "whiles": 3}, ["first", "while"]],
		[{"cmds": 0, "whiles": 40}, []],
		[{"cmds": 2, "if_yes": 1, "if_no": 1}, ["if_else"]],
		[{"cmds": 2, "if_yes": 2}, []],
		[{"cmds": 2, "if_no": 2}, []],
		[{"cmds": 9, "paints": 4}, ["first"]],
		[{"cmds": 9, "paints": 5}, ["first", "paint"]],
		[{"cmds": 2, "places": 2, "digs": 2}, []],
		[{"cmds": 6, "places": 3, "digs": 3}, ["first", "fence", "tunnel"]],
		[{}, []],
	]
	var bad: Array = []
	for c in cases:
		var got: Array = ClockworkTasks.solved_by(c[0])
		if got != c[1]:
			bad.append("%s → %s, ждали %s" % [str(c[0]), str(got), str(c[1])])
	ok("таблица из %d случаев: какие задачки решает счёт пуска — и чего для задачки мало" % cases.size(), bad.is_empty(), str(bad))
	# Гостю сетевого мира решённое едет маской: бит — номер задачки на странице.
	var mask: int = ClockworkTasks.mask_of(["first", "paint", "tunnel", "fly"])
	ok("маска задачек для сети: бит — номер задачки; туда и обратно; чужой ключ и биты за тринадцатой задачкой — мимо",
			mask == 0x0A01 and ClockworkTasks.keys_of(mask) == ["first", "paint", "tunnel"]
			and ClockworkTasks.keys_of(0xE000).is_empty() and ClockworkTasks.keys_of(0xFFFF) == ClockworkTasks.keys()
			and ClockworkTasks.mask_of([]) == 0 and ClockworkTasks.mask_of(ClockworkTasks.keys()) == 0x1FFF,
			"0x%04X → %s" % [mask, str(ClockworkTasks.keys_of(mask))])


# ------------------------------------------------------------------ КТО РЕШАЕТ

func _off_and_guest() -> void:
	var m: ClockworkConsole = _track(0, 0, 8)
	m.set_tape([STEP, STEP, STEP])
	ClockworkTasks.in_scenario = false
	m.run()
	await _until_stops(m, 4.0)
	ok("в проверках счёт задачек выключен, пока сценарий его не включит", m.state == DONE and ClockworkTasks.count() == 0
			and not ClockworkTasks.live())
	ClockworkTasks.in_scenario = true
	m.go_home()
	# Гость сетевого мира жмёт «пуск» в своём окне: программу считает хозяин, а задачка — не его.
	var guest: Node = Node.new()
	var said: String = m.net_cmd(guest, ClockworkConsole.ACT_RUN, 0)
	await _until_stops(m, 4.0)
	guest.free()
	ok("пуск гостя сетевого мира хозяину не засчитывается", said == "" and m.state == DONE and ClockworkTasks.count() == 0,
			"состояние %d, решено %d" % [m.state, ClockworkTasks.count()])
	# Отказ: три шага прошли, четвёртый — в стену. Лента до конца не пройдена.
	m.go_home()
	World.set_tile(m.cell.x + 5, m.cell.y, T_STONE)
	m.set_tape([STEP, STEP, STEP, STEP])
	m.command(player, ClockworkConsole.ACT_RUN, 0)
	await _until_stops(m, 5.0)
	ok("отказ посреди ленты ничего не решает: три шага прошли, четвёртый — в стену", m.state == FAIL
			and m.why == ClockworkConsole.Why.WALL and int(m.run_stats.get("moves", 0)) == 3 and ClockworkTasks.count() == 0,
			"состояние %d, шагов %d, решено %d" % [m.state, int(m.run_stats.get("moves", 0)), ClockworkTasks.count()])
	m.go_home()


# ------------------------------------------------------------------ ХОДИТЬ

func _walk() -> void:
	var m: ClockworkConsole = _track(0, 3, 8)
	m.set_tape([STEP, STEP])
	m.run()
	await _until_stops(m, 3.0)
	ok("две команды — ещё не программа", m.state == DONE and ClockworkTasks.count() == 0)
	m.go_home()
	UI.hud.notes.clear()
	m.set_tape([STEP, STEP, STEP])
	m.command(player, ClockworkConsole.ACT_RUN, 0)
	await _until_stops(m, 4.0)
	ok("«Первая программа»: три команды пройдены до конца — задачка решена, котик говорит об этом и о том, где остальные",
			ClockworkTasks.has("first") and ClockworkTasks.count() == 1
			and note_has("Задачка котика решена: «Первая программа». Решено 1 из 13.")
			and note_has("Остальные задачки — в журнале: «Находки», карточка пульта."), _notes())
	UI.hud.notes.clear()
	m.go_home()
	m.run()
	await _until_stops(m, 4.0)
	ok("решённая задачка второй раз молчит", m.state == DONE and ClockworkTasks.count() == 1 and not note_has("Задачка"), _notes())
	# Четыре шага в одну сторону — не «туда и обратно».
	m.go_home()
	m.set_tape([STEP, STEP, STEP, STEP])
	m.run()
	await _until_stops(m, 5.0)
	var one_way: bool = m.state == DONE and not ClockworkTasks.has("there_back")
	m.go_home()
	m.set_tape([STEP, STEP, TURN, STEP, STEP])
	m.run()
	await _until_stops(m, 5.0)
	ok("«Туда и обратно»: четыре шага в одну сторону — нет; два туда, «кругом», два обратно — да", one_way
			and ClockworkTasks.has("there_back") and bool(m.run_stats.get("from") == m.cat)
			and note_has("«Туда и обратно». Решено 2 из 13."), "%s | %s" % [str(m.run_stats), _notes()])
	m.go_home()
	# Лестница: две ступеньки подряд.
	var s: ClockworkConsole = _track(0, 7, 8)
	World.set_tile(s.cell.x + 2, s.cell.y, T_STONE)
	World.set_tile(s.cell.x + 3, s.cell.y, T_STONE)
	World.set_tile(s.cell.x + 3, s.cell.y - 1, T_STONE)
	s.set_tape([UP])
	s.run()
	await _until_stops(s, 3.0)
	var one_step: bool = s.state == DONE and not ClockworkTasks.has("stairs")
	s.go_home()
	s.set_tape([UP, UP])
	s.run()
	await _until_stops(s, 3.0)
	ok("«Лестница»: одна ступенька — нет, две за один пуск — да", one_step and ClockworkTasks.has("stairs")
			and s.where() == Vector2i(3, -2) and ClockworkTasks.count() == 3, "котик %s, решено %d" % [s.where(), ClockworkTasks.count()])
	s.go_home()


# ------------------------------------------------------------------ НОСИТЬ

func _carry() -> void:
	var m: ClockworkConsole = _track(COL, 0, 8)
	var from: Chest = put_machine("Chest", m.cell + Vector2i(2, 0), 0) as Chest
	var to: Chest = put_machine("Chest", m.cell + Vector2i(4, 0), 0) as Chest
	Workplace.stow(from, IDs.I.APPLE, 2)
	m.set_tape([TAKE, STEP, STEP, PUT])
	m.run()
	await _until_stops(m, 5.0)
	ok("«Курьер»: взял из сундука, донёс и положил в другой", m.state == DONE and chest_count(to, IDs.I.APPLE) == 2
			and ClockworkTasks.has("courier") and int(m.run_stats.get("carried", 0)) == 2, "причина %d, %s" % [m.why, str(m.run_stats)])
	m.go_home()
	# Пуск лучом: тот же run(true), каким пульт отвечает на фронт луча.
	var b: ClockworkConsole = _track(COL, 3, 8)
	b.set_tape([TURN])
	b.run()
	await _until_stops(b, 3.0)
	var by_hand: bool = not ClockworkTasks.has("beam")
	b.run(true)
	await _until_stops(b, 3.0)
	ok("«По сигналу»: пуск кнопкой — нет, пуск лучом — да", by_hand and b.state == DONE and ClockworkTasks.has("beam")
			and bool(b.run_stats.get("beam", false)) and ClockworkTasks.count() == 5, str(b.run_stats))
	# Перфокарта: запись ленты на карту в окне пульта.
	ClockworkCards.save_mine([])
	stand_at_cell(b.cell)
	await wait(0.2)
	UI.hud.notes.clear()
	UI.open_clockwork(b)
	var w: ClockworkPanel = UI.clockwork
	var saved: bool = w.save_card("Тестер")
	ok("«Перфокарта»: лента записана на карту — задачка решена; окно говорит о карте, герою — строка о задачке",
			saved and ClockworkTasks.has("card") and w.note == "Лента записана на карту 1."
			and note_has("«Перфокарта». Решено 6 из 13."), "%s | %s" % [w.note, _notes()])
	w.press("close")
	ClockworkCards.save_mine([])


# ------------------------------------------------------------------ БЛОКИ

func _blocks() -> void:
	var m: ClockworkConsole = _track(COL, 6, 8)
	m.set_tape([ClockworkConsole.rep(3), END])
	m.run()
	await _until_stops(m, 3.0)
	var empty: bool = m.state == DONE and not ClockworkTasks.has("repeat")
	m.set_tape([ClockworkConsole.rep(2), TURN, END])
	m.run()
	await _until_stops(m, 3.0)
	var two: bool = m.state == DONE and not ClockworkTasks.has("repeat")
	m.set_tape([ClockworkConsole.rep(3), TURN, END])
	m.run()
	await _until_stops(m, 4.0)
	ok("«Три круга»: пустой блок и два круга — нет; три круга с командой — да", empty and two and ClockworkTasks.has("repeat")
			and int(m.run_stats.get("rounds", 0)) == 3, str(m.run_stats))
	m.go_home()
	# «Пока»: стена в двух шагах — один круг; стену отодвинули — три.
	var wl: ClockworkConsole = _track(COL, 9, 8)
	World.set_tile(wl.cell.x + 3, wl.cell.y, T_STONE)
	wl.set_tape([WHILE, STEP, END])
	wl.run()
	await _until_stops(wl, 3.0)
	var short: bool = wl.state == DONE and not ClockworkTasks.has("while") and int(wl.run_stats.get("whiles", 0)) == 1
	wl.go_home()
	World.set_tile(wl.cell.x + 3, wl.cell.y, IDs.T.AIR)
	World.set_tile(wl.cell.x + 5, wl.cell.y, T_STONE)
	wl.run()
	await _until_stops(wl, 4.0)
	ok("«До упора»: один круг «пока» — нет; три круга подряд до стены — да", short and ClockworkTasks.has("while")
			and wl.where() == Vector2i(4, 0), "котик %s, %s" % [wl.where(), str(wl.run_stats)])
	wl.go_home()
	# «Если — иначе»: первый круг — впереди свободно («иначе» — шаг), второй — стена («если» — кругом).
	var f: ClockworkConsole = _track(COL, 12, 8)
	World.set_tile(f.cell.x + 3, f.cell.y, T_STONE)
	f.set_tape([IF, TURN, ELSE, STEP, END])
	f.run()
	await _until_stops(f, 3.0)
	var one_branch: bool = f.state == DONE and not ClockworkTasks.has("if_else") and f.where() == Vector2i(2, 0)
	f.go_home()
	f.set_tape([ClockworkConsole.rep(2), IF, TURN, ELSE, STEP, END, END])
	f.run()
	await _until_stops(f, 4.0)
	ok("«Развилка»: одна ветка — нет; за один пуск и «иначе» (шаг), и «если» (кругом у стены) — да", one_branch
			and ClockworkTasks.has("if_else") and f.where() == Vector2i(2, 0) and f.facing() == -1 and ClockworkTasks.count() == 9,
			"котик %s, сторона %d, %s, решено %d" % [f.where(), f.facing(), str(f.run_stats), ClockworkTasks.count()])
	f.go_home()


# ------------------------------------------------------------------ ДЕЛА

func _deeds() -> void:
	var m: ClockworkConsole = _track(0, 11, 10)
	m.set_tape([ClockworkConsole.rep(5), PAINT, END])
	m.run()
	await _until_stops(m, 5.0)
	var same: bool = m.state == DONE and not ClockworkTasks.has("paint") and m.paint.size() == 1
	m.go_home()
	m.set_tape([ClockworkConsole.rep(5), PAINT, STEP, END])
	m.run()
	await _until_stops(m, 8.0)
	ok("«Маляр»: одна клетка пять раз — нет; пять клеток за один пуск — да", same and ClockworkTasks.has("paint")
			and m.paint.size() == 5 and int(m.run_stats.get("paints", 0)) == 5, "краска %d, %s" % [m.paint.size(), str(m.run_stats)])
	m.go_home()
	# Забор: три блока из сундука у пульта.
	var f: ClockworkConsole = _track(0, 15, 12)
	var box: Chest = put_machine("Chest", f.cell + Vector2i(-1, 0), 0) as Chest
	Workplace.stow(box, IDs.I.STONE, 3)
	f.set_tape([ClockworkConsole.rep(3), PLACE, UP, DOWN, END])
	f.run()
	await _until_stops(f, 10.0)
	ok("«Забор»: три блока из сундука у пульта встали за один пуск", f.state == DONE and ClockworkTasks.has("fence")
			and chest_count(box, IDs.I.STONE) == 0 and int(f.run_stats.get("places", 0)) == 3, "причина %d, %s" % [f.why, str(f.run_stats)])
	f.go_home()
	# Гол программой (этап 7): мячик, который пнул котик, влетел в ворота — ворота зовут scored().
	# Сам пинок и ворота проверяет сценарий clockwork_kick; здесь — что задачка идёт тому, кто пустил.
	UI.hud.notes.clear()
	f.scored()
	ok("«Гол программой»: гол мячиком котика — задачка решена, котик говорит об этом", ClockworkTasks.has("goal")
			and note_has("Задачка котика решена: «Гол программой». Решено 12 из 13."), _notes())
	# Тоннель: три блока стены — в сундук. Последняя задачка: котик говорит, что решены все.
	var t: ClockworkConsole = _track(0, 19, 10)
	var tbox: Chest = put_machine("Chest", t.cell + Vector2i(-1, 0), 0) as Chest
	for x in [2, 3, 4]:
		World.set_tile(t.cell.x + x, t.cell.y, T_STONE)
	UI.hud.notes.clear()
	t.set_tape([ClockworkConsole.rep(3), DIG, STEP, END])
	t.run()
	await _until_stops(t, 8.0)
	ok("«Тоннель»: три блока выкопаны за один пуск — решены все тринадцать, и котик об этом говорит", t.state == DONE
			and ClockworkTasks.has("tunnel") and chest_count(tbox, IDs.I.STONE) == 3 and ClockworkTasks.full()
			and note_has("«Тоннель». Решено 13 из 13.") and note_has("Все задачки решены: котик слушается тебя с полуслова!"),
			"причина %d, решено %d | %s" % [t.why, ClockworkTasks.count(), _notes()])
	t.go_home()


# ------------------------------------------------------------------ ПРОФИЛЬ И ЖУРНАЛ

func _profile_and_journal() -> void:
	ClockworkTasks.forget()
	ok("решённое лежит в профиле: забыли прочитанное — прочитали снова все тринадцать", ClockworkTasks.count() == 13
			and Profile.read_flag(ClockworkTasks.SECTION, "tunnel"))
	var journal: JournalPanel = UI.journal
	player.inv.seen_items.erase(IDs.I.CLOCKWORK)
	ok("пульт ещё не находили — задачек в журнале нет", journal.clockwork_task_lines(IDs.I.CLOCKWORK).is_empty()
			and journal.clockwork_task_lines(IDs.I.CHEST).is_empty())
	player.inv.seen_items[IDs.I.CLOCKWORK] = true
	var lines: Array = journal.clockwork_task_lines(IDs.I.CLOCKWORK)
	ok("журнал, все решены: «13 из 13», строка о том, что решены все, и тринадцать решённых", lines.size() == 15
			and String(lines[0][0]) == "ЗАДАЧКИ КОТИКА: 13 ИЗ 13" and bool(lines[0][2]) and String(lines[1][0]).begins_with("Все задачки решены")
			and String(lines[2][0]) == "Первая программа — решена" and String(lines[13][0]) == "Тоннель — решена"
			and String(lines[14][0]) == "Гол программой — решена", str(lines.size()))
	ok("задачки — в карточке пульта на «Находках»: после «как пользоваться» и «где взять»",
			journal.find_lines(IDs.I.CLOCKWORK).any(func(l) -> bool: return String(l[0]) == "ЗАДАЧКИ КОТИКА: 13 ИЗ 13"))
	# Часть решена: решённые — одной строкой, у остальных — что попробовать.
	_clear_tasks()
	ClockworkTasks.note("first")
	ClockworkTasks.note("paint")
	lines = journal.clockwork_task_lines(IDs.I.CLOCKWORK)
	var font: Font = ThemeDB.fallback_font
	var widest: float = 0.0
	for l in lines:
		widest = maxf(widest, font.get_string_size(String(l[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(UI.FONT["body"])).x)
	ok("журнал, решены две: «2 из 13», решённые — «Первая программа — решена», у остальных — название и что попробовать",
			lines.size() == 14 and String(lines[0][0]) == "ЗАДАЧКИ КОТИКА: 2 ИЗ 13" and String(lines[1][0]) == "Первая программа — решена"
			and String(lines[2][0]) == "Туда и обратно. 4 шага за один пуск — и котик снова там, где стоял. Поможет «кругом»."
			and String(lines[10][0]) == "Маляр — решена" and String(lines[12][0]) == "Тоннель. Выкопай 3 блока за один пуск.",
			"строк %d, самая широкая %.0f px" % [lines.size(), widest])


# ------------------------------------------------------------------ МАСТЕРСКАЯ

## Мастерская рыбок, навыков и альбомов не трогает, а задачки в ней решаются: задачка — про
## программу, а не про добытые блоки (ADR-008, § 3.9).
func _workshop() -> void:
	_clear_tasks()
	var m: ClockworkConsole = _track(0, 0, 8)   # первая дорожка: пульт на ней ставится заново
	m.set_tape([STEP, TURN, STEP])
	Game.creative = true
	UI.hud.notes.clear()
	m.command(player, ClockworkConsole.ACT_RUN, 0)
	await _until_stops(m, 4.0)
	Game.creative = false
	ok("в мастерской задачки решаются тоже: три команды пройдены — «Первая программа»", m.state == DONE
			and ClockworkTasks.has("first") and ClockworkTasks.count() == 1
			and note_has("Задачка котика решена: «Первая программа». Решено 1 из 13."), "решено %d | %s" % [ClockworkTasks.count(), _notes()])
	m.go_home()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Дорожка: пол длиной n клеток в столбце col и ряду row площадки, пульт — в её первой клетке.
func _track(col: int, row: int, n: int) -> ClockworkConsole:
	var y: int = _o.y + row
	for x in range(_o.x + col, _o.x + col + n):
		World.set_tile(x, y + 1, T_STONE)
	return put_machine("Clockwork", Vector2i(_o.x + col, y), 0) as ClockworkConsole


func _until_stops(m: ClockworkConsole, timeout: float) -> void:
	await wait_until(func() -> bool: return m.state != RUN, timeout)


## Стереть решённые задачки из профиля проверок.
func _clear_tasks() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var path: String = Profile.default_path()
	if Profile.fetch(cfg, path) == OK and cfg.has_section(ClockworkTasks.SECTION):
		cfg.erase_section(ClockworkTasks.SECTION)
		Profile.store(cfg, path)
	ClockworkTasks.forget()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
