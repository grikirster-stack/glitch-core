extends ScenarioBase
## Заводной котик, этап 7 (ADR-008; задача #1130): команда «пни» и задачка «Гол программой».
##  * данные: «пни» — шестнадцатая команда, первая во втором ряду: байт 0x10, слово, значок,
##    объяснение с числом клеток из баланса; лента словами «шаг пни» и обратно; вставка из окна —
##    своим действием ACT_INSERT_X; команды за последней на ленту не ставятся;
##  * мячика перед котиком нет — «не могу: нет мячика», лента стоит на «пни»;
##  * «пни»: мячик в клетке перед котиком летит туда, куда котик смотрит, и ложится примерно в
##    Balance.CLOCKWORK_KICK_CELLS клетках; бил котик (last_toucher — пульт), а не герой; мячик
##    за спиной котик не бьёт;
##  * «шаг, пни» к воротам: гол, «Гол! Удар — заводной котик…», задачка «Гол программой» решена —
##    тому, кто пустил котика;
##  * лента с «пни» переживает сохранение пульта, доезжает до клиента и ложится на перфокарту и в
##    её код.
## Зал вырезан в камне под землёй: ни рельефа, ни деревьев.

const KICK: int = ClockworkConsole.Cmd.KICK
const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const RUN: int = ClockworkConsole.St.RUN
const DONE: int = ClockworkConsole.St.DONE
const FAIL: int = ClockworkConsole.St.FAIL
const HALL_W: int = 44
const HALL_H: int = 8

var _x0: int = 0
var _floor: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 120
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	ClockworkTasks.in_scenario = true
	_clear_tasks()
	_data()
	await _no_ball()
	await _kick_ahead()
	await _goal()
	_keep()
	_clear_tasks()
	ClockworkTasks.in_scenario = false
	_cleanup()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	ok("«пни» — команда второго ряда: байт 0x10, слово, значок, место в палитре",
			KICK == 16 and ClockworkConsole.known(KICK) and not ClockworkConsole.is_block(KICK)
			and ClockworkConsole.byte_of(KICK) == 0x10 and ClockworkConsole.cmd_of(0x10) == KICK
			and ClockworkConsole.cell_byte(KICK) == 0x10 and ClockworkConsole.CMD_NAME[KICK] == "пни"
			and ClockworkConsole.GLYPHS.size() == ClockworkConsole.Cmd.size() and ClockworkConsole.PALETTE.has(KICK))
	ok("объяснение называет, куда ляжет мячик: %d клеток из баланса" % Balance.CLOCKWORK_KICK_CELLS,
			ClockworkConsole.cmd_help(KICK).begins_with("Пни — ")
			and ClockworkConsole.cmd_help(KICK).contains("%d клетках" % Balance.CLOCKWORK_KICK_CELLS), ClockworkConsole.cmd_help(KICK))
	var read: Array = ClockworkConsole.words_to_tape("шаг пни, повтори 2 пни конец")
	ok("лента словами понимает «пни»: «шаг пни, повтори 2 пни конец»", String(read[1]) == ""
			and read[0] == [STEP, 0x10, ClockworkConsole.rep(2), 0x10, ClockworkConsole.Cmd.END]
			and ClockworkConsole.cell_text(0x10) == "пни", str(read))
	ok("вставка «пни» из окна — своим действием: в четыре бита аргумента её номер не входит",
			ClockworkConsole.insert_op(3, KICK) == [ClockworkConsole.ACT_INSERT_X, 0x30]
			and ClockworkConsole.insert_op(3, STEP) == [ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(3, STEP)])
	var m: ClockworkConsole = ClockworkConsole.new()
	m.net_cmd(player, ClockworkConsole.ACT_INSERT_X, 0x00)
	m.net_cmd(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(0, STEP))
	var no_next: String = m.net_cmd(player, ClockworkConsole.ACT_INSERT_X, 0x21)
	ok("окно ставит «пни» командой ACT_INSERT_X; команды за последней на ленту не встают",
			m.tape_text() == "шаг, пни" and no_next == ClockworkConsole.SAY_UNKNOWN
			and not m.insert_cmd(0, ClockworkConsole.byte_of(ClockworkConsole.Cmd.size())),
			"%s | %s" % [m.tape_text(), no_next])
	m.free()


# ------------------------------------------------------------------ НЕТ МЯЧИКА

func _no_ball() -> void:
	_clear_balls()
	var m: ClockworkConsole = _console(4, 0)
	m.set_tape("пни")
	m.run()
	await _until_stops(m, 3.0)
	ok("мячика перед котиком нет — «не могу: нет мячика», лента стоит на «пни»", m.state == FAIL
			and m.why == ClockworkConsole.Why.NO_BALL and m.cur == 0 and m.refusal_text().contains("нет мячика"),
			"состояние %d, причина %d, «%s»" % [m.state, m.why, m.refusal_text()])
	remove_machine(m.cell)


# ------------------------------------------------------------------ ПИНОК

func _kick_ahead() -> void:
	_clear_balls()
	var m: ClockworkConsole = _console(4, 0)
	var start: Vector2 = _cell_px(m.cat_cell().x + 1)
	var ball: ToyBall = _ball_at(start)
	await wait(0.3)
	m.set_tape("пни")
	m.run()
	await _until_stops(m, 3.0)
	var flew: bool = await wait_until(func() -> bool: return ball.resting() and ball.global_position.x > start.x + 16.0, 6.0)
	var cells: float = (ball.global_position.x - start.x) / float(World.TILE)
	ok("«пни»: мячик перед котиком полетел вправо и лёг примерно в %d клетках" % Balance.CLOCKWORK_KICK_CELLS,
			m.state == DONE and flew and cells >= float(Balance.CLOCKWORK_KICK_CELLS) - 1.5
			and cells <= float(Balance.CLOCKWORK_KICK_CELLS) + 1.5, "лёг через %.1f клетки" % cells)
	ok("бил котик, а не герой: мячик запомнил пульт", ball.last_toucher == m and int(m.run_stats.get("kicks", 0)) == 1)
	# Котик ушёл на две клетки от пульта; мячик кладём у него за спиной — бить нечего.
	_clear_balls()
	m.go_home()
	m.set_tape("шаг шаг")
	m.run()
	await _until_stops(m, 3.0)
	var behind: Vector2 = _cell_px(m.cat_cell().x - 1)
	var back_ball: ToyBall = _ball_at(behind)
	await wait(0.3)
	m.set_tape("пни")
	m.run()
	await _until_stops(m, 3.0)
	ok("мячик за спиной котик не бьёт: «нет мячика»", m.state == FAIL and m.why == ClockworkConsole.Why.NO_BALL
			and back_ball.last_toucher == null, "состояние %d, причина %d" % [m.state, m.why])
	# «Кругом, пни» — и он летит влево.
	m.set_tape("кругом пни")
	m.run()
	await _until_stops(m, 3.0)
	var left: bool = await wait_until(func() -> bool: return back_ball.resting() and back_ball.global_position.x < behind.x - 16.0, 6.0)
	ok("«кругом, пни»: мячик летит туда, куда котик смотрит, — влево", m.state == DONE and left and back_ball.last_toucher == m,
			"мячик сдвинулся на %.0f px" % (back_ball.global_position.x - behind.x))
	remove_machine(m.cell)
	_clear_balls()


# ------------------------------------------------------------------ ГОЛ

func _goal() -> void:
	_clear_balls()
	var gx: int = _x0 + 8
	MachineBase.place_machine("Goal", Vector2i(gx, _floor - 1))
	var goal: ToyGoal = World.machines.get(Vector2i(gx, _floor - 1)) as ToyGoal
	# Пульт правее ворот, котик у него слева и смотрит влево, на ворота (они открыты вправо).
	var m: ClockworkConsole = _console(gx - _x0 + 7, 2)
	ok("ворота и пульт стоят: котик смотрит на ворота", goal != null and goal.open_side() == 1 and m.facing() == -1
			and m.cat_cell().x == gx + 6)
	if goal == null:
		return
	# Мячик — в клетке, куда котик шагнёт лицом: пинок уносит его сквозь створ ворот.
	var ball: ToyBall = _ball_at(_cell_px(gx + 4))
	# Герой — правее пульта: про гол слышит, мячику на пути не мешает.
	player.global_position = Vector2(float((gx + 12) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait(0.3)
	UI.hud.clear_notes()
	m.set_tape("шаг пни")
	m.run()
	var scored: bool = await wait_until(func() -> bool: return goal.score == 1, 6.0)
	ok("«шаг, пни» к воротам — гол: счёт один", scored and m.state == DONE, "счёт %d, мячик %s" % [goal.score, ball.global_position])
	ok("ворота говорят, кто забил: «Гол! Удар — заводной котик…»",
			note_has("Гол! Удар — заводной котик. В этих воротах уже 1."), _notes())
	ok("задачка «Гол программой» решена тому, кто пустил котика",
			ClockworkTasks.has("goal") and note_has("Задачка котика решена: «Гол программой»."), _notes())
	remove_machine(m.cell)
	remove_machine(goal.cell)
	_clear_balls()


# ------------------------------------------------------------------ ЛЕНТА ЖИВЁТ

func _keep() -> void:
	var m: ClockworkConsole = _console(4, 0)
	m.set_tape("шаг пни кругом пни")
	var st: Dictionary = m.save_state()
	var copy: ClockworkConsole = ClockworkConsole.new()
	copy.load_state(st)
	var twin: ClockworkConsole = ClockworkConsole.new()
	twin.cell = m.cell
	twin.apply_net_state(m.net_state())
	var card: Dictionary = ClockworkCards.of_console(m, "Тим")
	var back: Dictionary = ClockworkCards.decode(ClockworkCards.encode(card))
	ok("лента с «пни» переживает сохранение, доезжает до клиента и ложится на перфокарту и в её код",
			copy.tape_text() == "шаг, пни, кругом, пни" and twin.tape_text() == copy.tape_text()
			and ClockworkCards.text(card) == "шаг, пни, кругом, пни" and ClockworkCards.text(back) == "шаг, пни, кругом, пни",
			"%s | %s | %s" % [copy.tape_text(), twin.tape_text(), ClockworkCards.text(back)])
	copy.free()
	twin.free()
	remove_machine(m.cell)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Пульт в столбце col зала (от левой стены) на полу; d — поворот: 0 — котик справа и смотрит
## вправо, 2 — слева и смотрит влево.
func _console(col: int, d: int) -> ClockworkConsole:
	return put_machine("Clockwork", Vector2i(_x0 + col, _floor - 1), d) as ClockworkConsole


## Середина клетки пола x: там лежит мячик.
func _cell_px(x: int) -> Vector2:
	return Vector2(float(x * World.TILE) + 8.0, float(_floor * World.TILE) - ToyBall.RADIUS - 0.5)


func _ball_at(at: Vector2) -> ToyBall:
	var ball: ToyBall = ToyBall.create(at, Vector2.ZERO)
	World.add_world_node(ball)
	ball.global_position = at
	ball.vel = Vector2.ZERO
	return ball


func _clear_balls() -> void:
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		b.queue_free()


func _until_stops(m: ClockworkConsole, timeout: float) -> void:
	await wait_until(func() -> bool: return m.state != RUN, timeout)


func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _cleanup() -> void:
	_clear_balls()
	for c in World.machines.keys():
		if c.x >= _x0 and c.x < _x0 + HALL_W and c.y <= _floor and c.y >= _floor - HALL_H:
			remove_machine(c)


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
