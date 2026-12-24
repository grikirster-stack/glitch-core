extends ScenarioBase
## Заводной котик в шахте (docs/clockwork.md): команда «рой», лента «шахтёр» и страница тетради
## «Заводной шахтёр». Площадка — каменная плита в небе слева от лагеря, замер — в настоящей породе.
##  * «рой» — команда второго ряда: байт 0x20, своё слово в ленте, в файле мира и в коде карты;
##  * блок под котиком — в сундук у пульта, котик — в вырытом; под блоком пусто — он опускается на пол;
##  * «не могу»: нет сундука, сундук полон (блок на месте), коренная порода, под постройкой, в которой
##    котик стоит, под блоком лава, пол дальше поводка;
##  * лента «шахтёр» в сплошном камне: ряд за рядом до конца поводка, сундук и пульт на месте; у обрыва
##    следующий пуск уводит котика рядом ниже;
##  * страница тетради: рычаг выключен — стоит, включён — мигалка пускает его ряд за рядом;
##  * «Шахтёр зовёт»: копает — тихо; докопал и встал — датчик «ЯЩИК» у его сундука пропускает луч, пианино
##    мяукает, лампа мигает; руду забрали — тихо. У обрыва, где мигалка пустит его снова, ложного зова нет;
##    страница пристраивается к уже стоящему «Заводному шахтёру»;
##  * второй заход: герой спускается в забой, цепляясь за стенку, и не ушибается; та же страница встаёт на дно,
##    где копать нишу уже не надо, и котик роет ещё двенадцать рядов;
##  * замер: PLACES мест на глубине DEEP_MIN…DEEP_MAX — сколько клеток и руды за одну установку и
##    сколько секунд те же клетки копал бы герой. Числа — в docs/logic.md.

const DELVE: int = ClockworkConsole.Cmd.DELVE
const FAIL: int = ClockworkConsole.St.FAIL
const RUN: int = ClockworkConsole.St.RUN
const DONE: int = ClockworkConsole.St.DONE
const Why: Dictionary = ClockworkConsole.Why
const T_STONE: int = IDs.T.STONE
const AIR: int = IDs.T.AIR
const MINER: int = 3
const LEASH: int = Balance.CLOCKWORK_LEASH
const PLACES: int = 24
## Глубже котик от пульта не опускается и по пещере: поводок и падение за один такт.
const FALL: int = LEASH + ClockworkConsole.FALL_MAX
const DEEP_MIN: int = 25
const DEEP_MAX: int = 110
## Лучшая кирка (×1,8) и половина навыка копки: во столько раз герой копает быстрее простой кирки.
const BEST_PICK: float = 2.2
## Пауза между рядами: мигалка «1 с» пускает котика не сразу, как он встал.
const PAUSE: float = 1.0

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 86, 8)
	clear_box(_o - Vector2i(4, 4), 52, 34)
	await wait(0.2)
	_words()
	_delve()
	_refusals()
	_miner()
	await _book()
	clear_box(_o - Vector2i(4, 4), 52, 34)
	_waits()
	clear_box(_o - Vector2i(4, 4), 52, 34)
	await _call()
	clear_box(_o - Vector2i(4, 4), 52, 34)
	await _bottom()
	clear_box(_o - Vector2i(4, 4), 52, 34)
	_measure()
	clear_input()
	finish()


# ------------------------------------------------------------------ СЛОВА

func _words() -> void:
	ok("«рой» — команда второго ряда: номер 17, байт клетки 0x20", DELVE == 17 and ClockworkConsole.byte_of(DELVE) == 0x20
			and ClockworkConsole.cmd_of(0x20) == DELVE and ClockworkConsole.cell_byte(0x20) == 0x20 and ClockworkConsole.known(DELVE)
			and not ClockworkConsole.is_block(DELVE) and ClockworkConsole.PALETTE.has(DELVE))
	var read: Array = ClockworkConsole.words_to_tape("рой, шаг")
	var m: ClockworkConsole = ClockworkConsole.new()
	m.set_tape("рой, шаг")
	ok("лента словами читается туда и обратно", read == [[0x20, ClockworkConsole.Cmd.STEP], ""] and m.tape_text() == "рой, шаг",
			"%s · %s" % [str(read), m.tape_text()])
	m.clear_tape()
	var op: Array = ClockworkConsole.insert_op(0, DELVE)
	var said: String = m.net_cmd(null, op[0], op[1])
	ok("окно ставит на ленту «рой», а не «шаг»", said == "" and m.tape_text() == "рой", "%s «%s»" % [m.tape_text(), said])
	m.clear_tape()
	ok("готовая лента «шахтёр» входит целиком и сходится", m.set_starter(MINER) and m.starter() == MINER and m.tape_len() == 8
			and m.tape_check()[0] == Why.NONE, m.tape_text())
	var card: Dictionary = ClockworkCards.clean({"tape": Array(m.tape).slice(0, 8)})
	var back: Dictionary = ClockworkCards.decode(ClockworkCards.encode(card))
	ok("код карты её помнит", back.get("tape", []) == card.get("tape", [0]) and (back.get("tape", []) as Array).has(0x20), str(back))
	m.free()
	ok("окно говорит, куда уходит блок", ClockworkConsole.cmd_help(DELVE).contains("под котиком")
			and ClockworkConsole.cmd_help(DELVE).contains("в сундук"), ClockworkConsole.cmd_help(DELVE))


# ------------------------------------------------------------------ КОМАНДА

func _delve() -> void:
	var m: ClockworkConsole = _pad(0, 6, 5)
	var box: Chest = _supply(m)
	_play(m, "рой, рой")
	ok("«рой»: два блока под котиком — в сундуке, котик двумя клетками ниже", m.state == DONE and m.cat == Vector2i(1, 2)
			and chest_count(box, IDs.I.STONE) == 2 and World.get_tile_v(m.cell + Vector2i(1, 1)) == AIR
			and World.get_tile_v(m.cell + Vector2i(1, 3)) == T_STONE and int(m.run_stats.get("digs", 0)) == 2, _state(m, box))
	# Под третьим блоком — пещера в пять клеток.
	clear_cells(m.cell + Vector2i(1, 4), m.cell + Vector2i(1, 8))
	World.set_tile(m.cell.x + 1, m.cell.y + 9, T_STONE)
	_play(m, "рой")
	ok("под блоком пещера — котик опускается на её пол", m.state == DONE and m.cat == Vector2i(1, 8)
			and chest_count(box, IDs.I.STONE) == 3, _state(m, box))
	_off(m, box)


func _refusals() -> void:
	var m: ClockworkConsole = _pad(0, 6, 4)
	_play(m, "рой")
	ok("нет сундука — «не могу», блок на месте", _failed(m, Why.NO_BOX) and World.get_tile_v(m.cell + Vector2i(1, 1)) == T_STONE, _state(m))
	var box: Chest = _supply(m)
	for s in box.slots:
		s.id = IDs.I.APPLE
		s.count = 99
	_play(m, "рой")
	ok("сундук полон — «не могу», блок на месте", _failed(m, Why.FULL) and World.get_tile_v(m.cell + Vector2i(1, 1)) == T_STONE, _state(m))
	for s in box.slots:
		s.id = IDs.I.NONE
		s.count = 0
	_play(m, "кругом, шаг, рой")
	ok("под пультом пол не уходит", _failed(m, Why.HARD) and World.get_tile_v(m.cell + Vector2i(0, 1)) == T_STONE, _state(m))
	World.set_tile(m.cell.x + 1, m.cell.y + 1, IDs.T.BEDROCK)
	_play(m, "рой")
	ok("коренную породу не роет", _failed(m, Why.HARD) and m.cat == Vector2i(1, 0), _state(m))
	World.set_tile(m.cell.x + 1, m.cell.y + 1, T_STONE)
	World.set_tile(m.cell.x + 1, m.cell.y + 2, IDs.T.LAVA)
	_play(m, "рой")
	ok("под блоком лава — «обрыв», блок на месте", _failed(m, Why.CLIFF) and World.get_tile_v(m.cell + Vector2i(1, 1)) == T_STONE, _state(m))
	# Под блоком — колодец без пола до конца поводка.
	clear_cells(m.cell + Vector2i(1, 2), m.cell + Vector2i(1, LEASH + 2))
	_play(m, "рой")
	ok("пол дальше поводка — «далеко от пульта», блок на месте", _failed(m, Why.LEASH)
			and World.get_tile_v(m.cell + Vector2i(1, 1)) == T_STONE, _state(m))
	_off(m, box)


# ------------------------------------------------------------------ ШАХТЁР

func _miner() -> void:
	var m: ClockworkConsole = _pad(18, 26, LEASH + 3, 12)
	var box: Chest = _supply(m)
	m.set_starter(MINER)
	var got: Dictionary = _work(m)
	var digs: int = int(got["digs"])
	ok("«шахтёр» в сплошном камне: %d рядов — до конца поводка" % LEASH, m.state == FAIL and m.why == Why.LEASH
			and m.cat.y == LEASH and int(got["runs"]) >= LEASH, _state(m, box))
	# Ряд — девять клеток и та, в которую котик опустился.
	ok("в ряду девять клеток вбок и одна вниз, всё — в сундуке", digs == LEASH * 10 and chest_count(box, IDs.I.STONE) == digs,
			"выкопано %d, в сундуке %d" % [digs, chest_count(box, IDs.I.STONE)])
	ok("сундук и пульт стоят, где стояли", World.machines.get(m.cell) == m and World.machines.get(box.cell) == box)
	_off(m, box)
	# Пещера на пути ряда: котик встал у обрыва — следующий пуск уводит его рядом ниже.
	m = _pad(18, 26, LEASH + 3, 12)
	box = _supply(m)
	m.set_starter(MINER)
	clear_cells(m.cell + Vector2i(-4, 1), m.cell + Vector2i(-4, 2))
	_run_out(m)
	var stuck: bool = _failed(m, Why.CLIFF) or _failed(m, Why.NOTHING)
	var at: Vector2i = m.cat
	_run_out(m)
	ok("упёрся в пещеру — следующим пуском копает рядом ниже и в другую сторону", stuck and at.y == 1 and m.cat.y == 2
			and m.cat.x > at.x and m.state == DONE, "%s → %s" % [str(at), _state(m, box)])
	_off(m, box)


# ------------------------------------------------------------------ СТРАНИЦА

func _book() -> void:
	var at: Vector2i = _o + Vector2i(12, 2)
	_rock(at, 9)
	stand_at_cell(at + Vector2i(0, 1))
	await _build("Заводной шахтёр", at)
	var m: ClockworkConsole = World.machines.get(at + Vector2i(3, 1)) as ClockworkConsole
	var lever = World.machines.get(at + Vector2i(1, 0))
	var box: Chest = World.machines.get(at + Vector2i(4, 1)) as Chest
	ok("схема встала: пульт с лентой «шахтёр», сундук, рычаг", m != null and lever != null and box != null and m.starter() == MINER,
			"пульт %s · рычаг %s · сундук %s · лента %d" % [m != null, lever != null, box != null, m.starter() if m != null else -2])
	if m == null or lever == null or box == null:
		return
	if m.beam_lit() or m.runs > 0:
		lever.interact(player)
	await wait(1.5)
	m.go_home()
	var before: int = m.runs
	var had: int = chest_count(box, IDs.I.STONE)
	await wait(3.0)
	ok("рычаг выключен — котик стоит", m.runs == before and m.state != RUN)
	lever.interact(player)
	var dug: bool = await wait_until(func() -> bool: return chest_count(box, IDs.I.STONE) >= had + 25, 60.0)
	ok("рычаг включён — мигалка пускает котика ряд за рядом", dug and ((m.runs - before) & 0xFF) >= 3 and m.cat.y >= 3,
			"в сундуке +%d, пусков %d, котик %s" % [chest_count(box, IDs.I.STONE) - had, m.runs - before, str(m.cat)])
	ok("у рычага, где стоит герой, пол цел", World.get_tile_v(at + Vector2i(0, 2)) == T_STONE and World.get_tile_v(at + Vector2i(1, 2)) == T_STONE)
	lever.interact(player)


## Порода под нишей схемы, чей верхний левый угол — at: rows рядов.
func _rock(at: Vector2i, rows: int) -> void:
	for y in range(at.y + 2, at.y + rows):
		for x in range(at.x - 8, at.x + 16):
			World.set_tile(x, y, T_STONE)


## Страница title целиком: верхний левый угол — at. Призрак ставится по нижнему ряду схемы.
func _build(title: String, at: Vector2i) -> void:
	var page: Dictionary = {}
	for one in SchemeBook.PAGES:
		if String(one["title"]) == title:
			page = one
	ok("страница «%s» цела" % title, not SchemeBook.clean(page).is_empty())
	Game.creative = true
	var plan: GhostPlan = GhostPlan.start(page, at + Vector2i(0, 1))
	plan.build_all()
	await wait(0.8)
	Game.creative = false
	if is_instance_valid(plan):
		plan.queue_free()
	GhostPlan.active = null


# ------------------------------------------------------------------ ШАХТЁР ЗОВЁТ

## Когда сундук шахтёра — «пора забрать», а когда нет.
func _waits() -> void:
	var m: ClockworkConsole = _pad(18, 26, 4, 12)
	var box: Chest = _supply(m)
	m.set_tape("рой, рой")
	_run_out(m)
	m._process(ClockworkConsole.ORE_CALL - 1.0)
	var early: bool = box.sense_full()
	m._process(1.5)
	ok("лента кончилась, руда лежит: через пять секунд сундук зовёт, раньше — нет", not early and box.sense_full(), _state(m, box))
	box.slots[0].id = IDs.I.NONE
	box.slots[0].count = 0
	ok("руду забрали — сундук молчит", chest_count(box, IDs.I.STONE) == 0 and not box.sense_full())
	box.receive_item(IDs.I.STONE, 5)
	m.go_home()
	m._process(ClockworkConsole.ORE_CALL + 1.0)
	ok("котик у пульта — не зовёт", not box.sense_full(), _state(m, box))
	m.set_tape("шаг")
	_run_out(m)
	m._process(ClockworkConsole.ORE_CALL + 1.0)
	ok("лента не копает — сундук как сундук", not box.sense_full(), _state(m, box))
	_off(m, box)
	# Обрыв: мигалка «2 с» пускает котика через четыре секунды, и он уходит рядом ниже.
	m = _pad(18, 26, LEASH + 3, 12)
	box = _supply(m)
	m.set_starter(MINER)
	clear_cells(m.cell + Vector2i(-4, 1), m.cell + Vector2i(-4, 2))
	_run_out(m)
	var stuck: bool = m.state == FAIL
	var calls: int = 0
	for k in 40:
		m._process(0.1)
		calls += int(box.sense_full())
	_beam_front(m)
	var went: bool = m.state == RUN
	for k in 40:
		m._process(0.1)
		calls += int(box.sense_full())
	ok("встал у обрыва и пошёл дальше — ложного зова нет", stuck and went and calls == 0, "зовов %d, %s" % [calls, _state(m, box)])
	# Конец поводка: мигалка пускает его снова и снова, а он всё там же — зовёт.
	_work(m)
	for k in 8:
		_beam_front(m)
		for j in 10:
			m._process(0.1)
	ok("конец поводка под мигалкой — зовёт", m.state == FAIL and m.why == Why.LEASH and box.sense_full(), _state(m, box))
	_off(m, box)


## Луч зажёгся в пульте (фронт), как от мигалки.
func _beam_front(m: ClockworkConsole) -> void:
	m._primed = true
	m._beam_prev = false
	m._beam = true
	m.logic_step(0)
	m._beam = false


func _call() -> void:
	var at: Vector2i = _o + Vector2i(12, 2)
	# Три ряда камня, под ними — коренная порода: котик докопает быстро.
	_rock(at, 5)
	for x in range(at.x - 8, at.x + 16):
		World.set_tile(x, at.y + 5, IDs.T.BEDROCK)
		World.set_tile(x, at.y + 6, IDs.T.BEDROCK)
	stand_at_cell(at + Vector2i(0, 1))
	await _build("Заводной шахтёр", at)
	var lever = World.machines.get(at + Vector2i(1, 0))
	var m: ClockworkConsole = World.machines.get(at + Vector2i(3, 1)) as ClockworkConsole
	if lever == null or m == null:
		ok("«Заводной шахтёр» встал", false)
		return
	if lever.on:
		lever.interact(player)
	# Тетрадь пристраивает новую страницу к стоящему шахтёру: не хватает датчика, пианино и лампы.
	var page: Dictionary = SchemeBook.PAGES[SchemeAdvice.page_of("Шахтёр зовёт")]
	var spot: Dictionary = GhostPlan.spot_for(player, page)
	ok("страница встаёт на готового шахтёра", spot["at"] == at + Vector2i(0, 1), "%s вместо %s" % [str(spot["at"]), str(at + Vector2i(0, 1))])
	await _build("Шахтёр зовёт", at)
	var mirror: Mirror = World.machines.get(at + Vector2i(3, 0)) as Mirror
	var sensor: BeamSensor = World.machines.get(at + Vector2i(4, 0)) as BeamSensor
	var box: Chest = World.machines.get(at + Vector2i(4, 1)) as Chest
	var piano: MeowPiano = World.machines.get(at + Vector2i(5, 0)) as MeowPiano
	var lamp: SignalLamp = World.machines.get(at + Vector2i(6, 0)) as SignalLamp
	ok("зеркало раздвоено, датчик в режиме «ЯЩИК», пианино и лампа на месте", mirror != null and mirror.half and sensor != null
			and sensor.dir == BeamSensor.MODE_BOX and box != null and piano != null and lamp != null,
			"%s %s %s %s %s" % [mirror != null and mirror.half, sensor.dir if sensor != null else -1, box, piano, lamp])
	if mirror == null or sensor == null or box == null or piano == null or lamp == null:
		return
	m.go_home()
	var quiet: int = piano.plays
	lever.interact(player)
	var ended: bool = await wait_until(func() -> bool: return m.state == FAIL and m.why == Why.HARD, 60.0)
	var dug: int = chest_count(box, IDs.I.STONE)
	ok("пока копает — тихо", ended and dug >= 20 and piano.plays == quiet and lamp.lit_color == 0,
			"камня %d, мяу %d, %s" % [dug, piano.plays - quiet, _state(m, box)])
	var rang: bool = await wait_until(func() -> bool: return piano.plays >= quiet + 3 and lamp.lit_color != 0, 14.0)
	ok("докопал и встал — пианино мяукает снова и снова, лампа горит", rang and sensor.on, "мяу %d" % (piano.plays - quiet))
	for s in box.slots:
		s.id = IDs.I.NONE
		s.count = 0
	await wait(0.6)
	var after: int = piano.plays
	await wait(5.0)
	ok("руду забрали — тихо", piano.plays == after and not sensor.on and lamp.lit_color == 0, "мяу %d" % (piano.plays - after))
	lever.interact(player)


# ------------------------------------------------------------------ НА ДНО

## Забой кончился — его дно и есть ниша для второго захода (совет страницы «Заводной шахтёр»).
func _bottom() -> void:
	var at: Vector2i = _o + Vector2i(12, 2)
	# От прошлой проверки стоит «Шахтёр зовёт»: новый забой — с чистого места.
	for y in 2:
		for x in 7:
			remove_machine(at + Vector2i(x, y))
	_rock(at, LEASH * 2 + 4)
	stand_at_cell(at + Vector2i(0, 1))
	await _build("Заводной шахтёр", at)
	var m: ClockworkConsole = World.machines.get(at + Vector2i(3, 1)) as ClockworkConsole
	var box: Chest = World.machines.get(at + Vector2i(4, 1)) as Chest
	if m == null or box == null:
		ok("«Заводной шахтёр» встал для второго захода", false)
		return
	_work(m)
	var foot: Vector2i = m.cell + m.cat
	ok("первый забой — двенадцать клеток вниз", m.cat.y == LEASH, _state(m, box))
	_off(m, box)
	for x in 4:
		remove_machine(at + Vector2i(x, 0))
	# Спуск: котик делает шаг с края, чуть падает, прижимается к стенке и прыжком цепляется за неё снова и снова.
	var invuln: float = player.invuln
	player.invuln = 0.0
	player.last_fall_damage = 0.0
	stand_at_cell(at + Vector2i(1, 1))
	hold(KEY_D)
	await wait_until(func() -> bool: return player.global_position.x >= float((at.x + 2) * World.TILE) + 7.0, 3.0)
	release(KEY_D)
	await wait_until(func() -> bool: return World.world_to_cell(player.global_position).y >= at.y + 3, 2.0)
	hold(KEY_A)
	var t: float = 0.0
	while t < 12.0:
		hold(KEY_SPACE)
		await wait_until(func() -> bool: return player.climbing or player.on_ground, 1.0)
		release(KEY_SPACE)
		await wait(0.4)
		t += 0.5
		if player.on_ground:
			break
	clear_input()
	var hurt: float = player.last_fall_damage
	player.invuln = invuln
	var me: Vector2i = World.world_to_cell(player.global_position)
	ok("вниз по стенке — без ушибов", absi(me.y - foot.y) <= 1 and hurt == 0.0,
			"котик %s, дно %s, урон %.0f, %.1f с" % [str(me), str(foot), hurt, t])
	stand_at_cell(Vector2i(at.x + 2, foot.y))
	player.facing = 1
	var page: Dictionary = SchemeBook.PAGES[SchemeAdvice.page_of("Заводной шахтёр")]
	var spot: Dictionary = GhostPlan.spot_for(player, page)
	var busy: int = GhostPlan.fit(page, spot["at"]).x
	ok("страница встаёт на дно: нишу копать не надо", busy == 0 and (spot["at"] as Vector2i).y == foot.y,
			"угол %s, дно %s, занято %d" % [str(spot["at"]), str(foot), busy])
	var top: Vector2i = (spot["at"] as Vector2i) - Vector2i(0, 1)
	await _build("Заводной шахтёр", top)
	m = World.machines.get(top + Vector2i(3, 1)) as ClockworkConsole
	box = World.machines.get(top + Vector2i(4, 1)) as Chest
	if m == null or box == null:
		ok("на дне схема встала", false)
		return
	var got: Dictionary = _work(m)
	ok("второй заход — ещё двенадцать рядов", m.cat.y == LEASH and int(got["digs"]) >= LEASH * 9, "выкопано %d, %s" % [int(got["digs"]), _state(m, box)])
	_off(m, box)


# ------------------------------------------------------------------ ЗАМЕР

## Сколько приносит одна установка в настоящей породе: ниша в три клетки, пульт, сундук и лента
## «шахтёр». Место после замера — как было.
func _measure() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var cells: Array[int] = []
	var ores: Array[int] = []
	var time: float = 0.0
	var hero: float = 0.0
	var deep: int = 0
	var tries: int = 0
	var again: int = 0
	var rock: int = 0
	var haul: Dictionary = {IDs.I.STONE: 0, IDs.I.COAL: 0, IDs.I.COPPER_ORE: 0, IDs.I.IRON_ORE: 0, IDs.I.CRYSTAL: 0}
	while cells.size() < PLACES and tries < 20000:
		tries += 1
		var c: Vector2i = Vector2i(rng.randi_range(40, World.W - 41), rng.randi_range(12, World.H - 40))
		var depth: int = c.y - World.surface[c.x]
		if depth < DEEP_MIN or depth > DEEP_MAX or not _is_rock(c):
			continue
		var was: Dictionary = {}
		for y in range(c.y - LEASH - 2, mini(World.H, c.y + FALL * 2 + 4)):
			for x in range(c.x - LEASH * 2, c.x + LEASH * 2 + 1):
				was[Vector2i(x, y)] = World.get_tile(x, y)
		clear_cells(c + Vector2i(-1, 0), c + Vector2i(1, 0))
		var m: ClockworkConsole = put_machine("Clockwork", c, 0) as ClockworkConsole
		var box: Chest = _supply(m)
		var start: Dictionary = {}
		for k in was:
			start[k] = World.get_tile_v(k)
		m.set_starter(MINER)
		var got: Dictionary = _work(m)
		time += float(got["time"])
		var dug: int = 0
		var ore: int = 0
		for k in start:
			var t: int = start[k]
			if t == AIR or DB.is_liquid(t) or World.get_tile_v(k) == t:
				continue
			dug += 1
			hero += maxf(0.15, DB.tile_hard(t))
			if OreCensus.ORES.has(t) and t != IDs.T.SCRAP_ORE:
				ore += 1
		cells.append(dug)
		ores.append(ore)
		if m.why == Why.LEASH:
			deep += 1
		for id in haul:
			haul[id] += chest_count(box, id)
		var foot: Vector2i = m.cell + m.cat
		_off(m, box)
		var next: Vector2i = _second(foot)
		again += next.x
		rock += next.y
		for k in was:
			World.set_tile(k.x, k.y, was[k])
	var n: float = float(maxi(1, cells.size()))
	var sum_cells: int = 0
	var sum_ore: int = 0
	for i in cells.size():
		sum_cells += cells[i]
		sum_ore += ores[i]
	cells.sort()
	var line: String = "мест %d · клеток %.0f (половина мест — от %d) · руды %.1f · котик %.0f с · герой с простой киркой %.0f с · до конца поводка %d" % [
			cells.size(), sum_cells / n, cells[cells.size() / 2] if not cells.is_empty() else 0, sum_ore / n, time / n, hero / n, deep]
	print("ЗАМЕР ШАХТЁРА: ", line)
	ok("одна установка приносит от 30 клеток и 5 руды", cells.size() == PLACES and sum_cells / n >= 30.0 and sum_ore / n >= 5.0, line)
	ok("кирка в лапах героя не хуже: с лучшей и с навыком он быстрее котика", time > hero / BEST_PICK, line)
	var below: String = "руды %.1f, породы в нише %.1f клетки из 10" % [again / n, rock / n]
	print("ЗАМЕР ШАХТЁРА НА ДНЕ: ", below)
	_cargo_share(haul, n)
	ok("на дне своего забоя: ниша почти готова, руды не меньше пяти", again / n >= 5.0 and rock / n <= 3.0, below)
	ok("пещеры его не держат: почти всюду он доходит до конца поводка", deep >= roundi(PLACES * 0.8), line)


## Сколько строк груза для первого полёта закрывает одна установка: в игре ребёнка 24.12.2026 камень для
## «Снега» копился двенадцать минут, 27 → 60 из 80.
func _cargo_share(haul: Dictionary, n: float) -> void:
	var need: Dictionary = Biomes.cargo_full(Biomes.SNOW)
	var parts: PackedStringArray = []
	for id in haul:
		parts.append("%s %.1f%s" % [DB.item_name(id), haul[id] / n, " из %d" % int(need[id]) if need.has(id) else ""])
	var line: String = " · ".join(parts)
	print("ЗАМЕР ШАХТЁРА ДЛЯ ГРУЗА: ", line)
	ok("камня с одной установки — четверть груза для «Снега» и больше", haul[IDs.I.STONE] / n >= float(need[IDs.I.STONE]) * 0.25, line)


## Второй заход: зеркальная страница на дне забоя, в клетке foot встал котик. Ответ — руда в сундуке и сколько
## клеток породы пришлось убрать из ниши 5 на 2.
func _second(foot: Vector2i) -> Vector2i:
	var left: int = foot.x
	var rock: int = 99
	for shift in 5:
		var n: int = 0
		for y in 2:
			for x in 5:
				n += int(World.is_solid_cell(Vector2i(foot.x - shift + x, foot.y - y)))
		if n < rock:
			rock = n
			left = foot.x - shift
	clear_cells(Vector2i(left, foot.y - 1), Vector2i(left + 4, foot.y))
	var m: ClockworkConsole = put_machine("Clockwork", Vector2i(left + 1, foot.y), 0) as ClockworkConsole
	var box: Chest = _supply(m)
	m.set_starter(MINER)
	_work(m)
	var ore: int = 0
	for id in [IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.COAL, IDs.I.CRYSTAL]:
		ore += chest_count(box, id)
	_off(m, box)
	return Vector2i(ore, rock)


func _is_rock(c: Vector2i) -> bool:
	for y in range(c.y - 1, c.y + 2):
		for x in range(c.x - 1, c.x + 3):
			if not DB.tile_solid(World.get_tile(x, y)) or not Player.can_dig(Vector2i(x, y)):
				return false
	return true


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Каменная плита col…col + n толщиной deep, пульт на ней в клетке at (от её левого края).
func _pad(col: int, n: int, deep: int, at: int = 2) -> ClockworkConsole:
	clear_cells(_o + Vector2i(col - 1, -2), _o + Vector2i(col + n + 1, LEASH + 8))
	for y in range(_o.y + 1, _o.y + 1 + deep):
		for x in range(_o.x + col, _o.x + col + n):
			World.set_tile(x, y, T_STONE)
	return put_machine("Clockwork", _o + Vector2i(col + at, 0), 0) as ClockworkConsole


func _supply(m: ClockworkConsole) -> Chest:
	return put_machine("Chest", m.cell + Vector2i(-1, 0), 0) as Chest


func _off(m: ClockworkConsole, box: Chest = null) -> void:
	if box != null:
		for s in box.slots:
			s.id = IDs.I.NONE
			s.count = 0
		remove_machine(box.cell)
	remove_machine(m.cell)


## Поставить ленту и пройти её до конца или до отказа; котик — оттуда, где стоит (после отказа — от пульта).
func _play(m: ClockworkConsole, words: String) -> void:
	if m.state == FAIL:
		m.go_home()
	m.set_tape(words)
	_run_out(m)


## Один пуск лучом до остановки. Время игры не идёт: такты считаем сами. Ответ — сколько секунд он шёл.
func _run_out(m: ClockworkConsole) -> float:
	var t: float = 0.0
	m.run(true)
	while m.state == RUN and t < 60.0:
		m._process(0.1)
		t += 0.1
	return t


## Пускать котика, как мигалка, пока он копает: три пуска подряд без единой клетки — конец.
func _work(m: ClockworkConsole) -> Dictionary:
	var time: float = 0.0
	var digs: int = 0
	var runs: int = 0
	var idle: int = 0
	while idle < 3 and runs < 200:
		var t: float = _run_out(m) + PAUSE
		var n: int = int(m.run_stats.get("digs", 0))
		runs += 1
		if n > 0:
			digs += n
			time += t
			idle = 0
		else:
			idle += 1
	return {"digs": digs, "time": time, "runs": runs}


func _failed(m: ClockworkConsole, reason: int) -> bool:
	return m.state == FAIL and m.why == reason


func _state(m: ClockworkConsole, box: Chest = null) -> String:
	return "состояние %d, «%s», котик %s, камня %d" % [m.state, ClockworkConsole.WHY_TEXT[m.why], str(m.cat),
			chest_count(box, IDs.I.STONE) if box != null else 0]
