extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_guest_lines: гость видит те же строки, что хозяин игры (ADR-002, § 4.2.3; ADR-039).
##
## Линия сигнала — дело общее, а говорил о ней только хост: дуги, «ЯДРО ЗАПУЩЕНО», счёт, «СИГНАЛ УШЁЛ»,
## радужный кот и ночные птицы. На выделенном сервере своего героя у хоста нет, и этих строк не видел
## никто. Личные советы — дорога в Мурград и схема для двора — каждый процесс считает своему герою сам.
##  * шесть дуг, запуск, «осталось 30 с», «сигнал ушёл», кот, птицы — у гостя по одному разу и у хоста;
##  * дорога в Мурград и «Слышно мурчание» — гостю, пока он не нашёл деревню;
##  * совет «Копилка полна» — гостю о его копилке, хозяину о ней не говорят.

const WAIT: float = 8.0
const LINES: Array[String] = ["Красная дуга зажглась (1/6)", "Пурпурная дуга зажглась (6/6)", "ЯДРО ЗАПУЩЕНО",
		"Сигнал: осталось 30 с", "СИГНАЛ УШЁЛ", "Радужный кот вышел", "Прилетели ночные птицы"]


func _missing() -> String:
	var out: PackedStringArray = []
	for line in LINES:
		if notes_with(line) != 1:
			out.append("%s ×%d" % [line, notes_with(line)])
	return ", ".join(out)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	player.invuln = 1.0e9
	Game.game_time = 20.0   # о Мурграде говорят с двенадцатой секунды игры
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	var p0: Player = hero_of(0)
	if p0 != null:
		p0.invuln = 1.0e9
	await barrier("in")
	# --- Линия сигнала: дуги, запуск, счёт, сигнал, кот.
	var cell: Vector2i = World.beacon_cell + Vector2i(2, 0)
	World.set_tile(cell.x, cell.y, IDs.T.AIR)
	ok("ядро поставлено", MachineBase.place_machine("RainbowCore", cell) and Game.core_cell == cell)
	player.global_position = World.cell_to_world(cell) + Vector2(24.0, 5.0)
	player.vel = Vector2.ZERO
	for c in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		Game.core_feed(c)
	ok("шесть дуг — ядро запущено", Game.try_finish(player) and Game.relay_active)
	Game.relay_timer = 30.2
	await wait_until(func() -> bool: return notes_with("осталось 30 с") > 0, WAIT)
	Game.relay_timer = 0.1
	ok("сигнал ушёл", await wait_until(func() -> bool: return Game.signal_sent and not Game.relay_active, WAIT))
	Game.time_of_day = Balance.NIGHT_START + 0.01
	var cat: RainbowCat = Game.cat_hatch_at(player.global_position + Vector2(48.0, -24.0))
	var birds: Array = Game.spawn_bird_flock(7)
	ok("хост: все строки — по одному разу", cat != null and not birds.is_empty() and _missing() == "", _missing())
	await barrier("signal", -1, 40.0)
	for b in birds:
		if is_instance_valid(b):
			(b as Node).queue_free()
	if cat != null and is_instance_valid(cat):
		cat.queue_free()
	Game.time_of_day = 0.3
	# --- Советы гостю: дорога в Мурград и его копилка.
	if p0 != null and World.village_mode == World.V_SURFACE:
		var side: int = 1 if World.village_cell.x < World.beacon_cell.x else -1
		await teleport_proxy(p0, surface_stand(World.village_cell.x + side * 45))
	share_put("village", World.village_mode == World.V_SURFACE)
	var at: Vector2i = flat_cell()
	var pail: FishPail = put_machine("Pail", at, 0) as FishPail
	pail.stamp(p0)
	pail.put(pail.room())
	ok("хост: копилка гостя полна", pail.sense_full())
	notes.clear()
	await barrier("near")
	await barrier("advice", -1, 40.0)
	ok("хост: о чужой копилке ему не говорят", notes_with("Копилка полна") == 0, str(notes))
	remove_machine(at)
	share_clear(["village"])
	Game.signal_sent = false
	Game.signal_sends = 0
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	# Дорогу в Мурград свободная игра подсказывает сразу; сценарию она мешала бы — на миг выключаем его.
	notes.clear()
	Game.scenario_mode = false
	Game._village_hinted = false
	await wait_until(func() -> bool: return Game._village_hinted, 5.0)
	Game.scenario_mode = true
	var way: String = Tr.shown(Game.village_hint_text(player.global_position))
	ok("c%d: вошёл — сказали, где Мурград" % i, way == "" or notes.has(way), "«%s» · %s" % [way, str(notes)])
	await barrier("in")
	await wait_until(func() -> bool: return _missing() == "", 30.0)
	ok("c%d: дуги, запуск, счёт, «сигнал ушёл», кот и птицы — у гостя те же строки, по одному разу" % i, _missing() == "",
			_missing())
	await barrier("signal")
	Game.village_warmth = 0
	Game.warmth_in_scenario = true
	await barrier("near")
	if share_get("village") == true:
		ok("c%d: Мурград рядом — «Слышно мурчание»" % i, await wait_until(func() -> bool:
			return notes_with("мурчание") > 0 or Game.village_warmth >= 3, WAIT), "ступень %d, %s" % [Game.village_warmth, str(notes)])
	Game.warmth_in_scenario = false
	# Совет о дворе: держится HOLD секунд — ждать их незачем.
	SchemeAdvice.reset()
	SchemeAdvice.in_scenario = true
	SchemeAdvice._gap_t = 0.0
	var full: bool = await wait_until(func() -> bool: return not SchemeAdvice.picks(player).is_empty(), WAIT)
	SchemeAdvice._look_t = 0.0
	await wait(0.3)
	SchemeAdvice._hold_t = SchemeAdvice.HOLD
	SchemeAdvice._look_t = 0.0
	ok("c%d: совет о своей копилке — в ленте гостя" % i, full and await wait_until(func() -> bool:
		return notes_with("Копилка полна") == 1, WAIT), str(notes.slice(-3)))
	SchemeAdvice.in_scenario = false
	await barrier("advice")
	finish()
