extends ScenarioBase
## Отклик на действие: у события есть контакт, отклик и затухание (Motion).
##
##  * кривые Motion: перелёт заходит за 1, посадка — один отскок за ноль; при «Меньше
##    глитча и мерцания» перелётов и отскоков нет;
##  * постройка, поставленная ПКМ, «садится»: рисунок сдвинут вверх и за SEAT_TIME
##    приходит в ноль, клетка и global_position те же, из-под неё летит крошка;
##  * удар по постройке — короткая дрожь рисунка; в спокойном режиме дрожи нет;
##  * подобранный предмет разгоняется к герою, ячейка хотбара подпрыгивает и успокаивается;
##  * облачко реплики вырастает за GROW и дальше не меняется;
##  * звёзды итога главы звенят по одной, на пике подскока;
##  * вес удара: взмах попал — игра на HITSTOP_SEC замирает и идёт дальше сама; ускоренные
##    сценарием часы удар не трогает;
##  * упреждение камеры: на бегу камера смотрит вперёд, встал — возвращается на героя; при «Меньше
##    глитча и мерцания» упреждения нет.


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	_curves()
	await _seat()
	await _shake()
	await _pickup()
	await _bubble()
	await _stars()
	await _hitstop()
	await _lead()
	finish()


func _curves() -> void:
	var calm0: bool = GlitchFx.calm
	GlitchFx.calm = false
	var over: float = 0.0
	var under: float = 0.0
	for i in 21:
		var t: float = float(i) / 20.0
		over = maxf(over, Motion.back(t))
		under = minf(under, Motion.settle(t))
	ok("перелёт: от 0 к 1 с заходом за край", is_zero_approx(Motion.back(0.0))
			and is_equal_approx(Motion.back(1.0), 1.0) and over > 1.02, "пик %.3f" % over)
	ok("посадка: от 1 к 0 с одним отскоком", is_equal_approx(Motion.settle(0.0), 1.0)
			and is_zero_approx(Motion.settle(1.0)) and under < -0.05, "дно %.3f" % under)
	ok("подскок: 0 → 1 → 0", is_zero_approx(Motion.pop(0.0)) and absf(Motion.pop(1.0)) < 0.001
			and Motion.pop(0.33) > 0.95)
	GlitchFx.calm = true
	over = 0.0
	under = 0.0
	for i in 21:
		var t: float = float(i) / 20.0
		over = maxf(over, Motion.back(t))
		under = minf(under, Motion.settle(t))
	ok("спокойный режим: без перелёта и отскока", over <= 1.0 and under >= 0.0,
			"пик %.3f, дно %.3f" % [over, under])
	GlitchFx.calm = calm0


func _seat() -> void:
	var base: int = stand_in_corridor(2)
	var cell: Vector2i = Vector2i(World.beacon_cell.x + 5, base - 1)
	remove_machine(cell)
	World.set_tile(cell.x, cell.y, IDs.T.AIR)
	player.inv.add(IDs.I.BURNER, 1)
	player.inv.selected = slot_of(IDs.I.BURNER)
	var fx: WorldFX = UI.world_fx
	# Крошки прошлых сценариев прогона гаснут, пока ставим горелку, и сбивают счёт (5 → 4):
	# считаем с пустого.
	if fx != null:
		fx.chips.clear()
	var chips0: int = fx.chips.size() if fx != null else 0
	aim(World.cell_to_world(cell))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var m: MachineBase = null
	var first: Vector2 = Vector2.ZERO
	var t0: float = now()
	while now() - t0 < 1.0:
		await get_tree().process_frame
		m = World.machines.get(cell) as MachineBase
		if m != null:
			first = m.draw_offset()
			break
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("горелка поставлена ПКМ", m != null and m.kind == "Burner", str(cell))
	if m == null:
		return
	ok("посадка началась: рисунок приподнят", m.seat_left > 0.0 and first.y <= -3.0, str(first))
	ok("сдвиг подключён к отрисовке постройки", m.draw.is_connected(m._apply_draw_offset))
	ok("крошка из-под постройки", fx != null and fx.chips.size() > chips0,
			"частиц %d → %d" % [chips0, fx.chips.size() if fx != null else -1])
	var rest: Vector2 = World.cell_to_world(cell)
	var whole: bool = true
	var lowest: float = 0.0
	t0 = now_proc()
	while m.seat_left > 0.0 and now_proc() - t0 < 2.0:
		var o: Vector2 = m.draw_offset()
		whole = whole and is_equal_approx(o.y, roundf(o.y))
		lowest = maxf(lowest, o.y)
		await get_tree().process_frame
	ok("посадка кончилась: рисунок на месте", m.seat_left <= 0.0 and m.draw_offset() == Vector2.ZERO,
			str(m.draw_offset()))
	ok("сдвиг — целыми пикселями, с отскоком вниз не больше 1 px", whole and lowest <= 1.0, "ниже на %.0f" % lowest)
	ok("клетка и место постройки не менялись", m.cell == cell and m.global_position.is_equal_approx(rest),
			str(m.global_position))
	remove_machine(cell)


func _shake() -> void:
	var base: int = stand_in_corridor(2)
	var cell: Vector2i = Vector2i(World.beacon_cell.x + 5, base - 1)
	var m: MachineBase = put_machine("Burner", cell, 0)
	if m == null:
		return
	await wait(0.1)
	var calm0: bool = GlitchFx.calm
	GlitchFx.calm = false
	m.raid_stop()
	var moved: bool = false
	var t0: float = now_proc()
	while m.anim > 0.0 and now_proc() - t0 < 2.0:
		moved = moved or m.draw_offset().x != 0.0
		await get_tree().process_frame
	ok("удар: рисунок вздрогнул и встал на место", moved and m.draw_offset() == Vector2.ZERO)
	GlitchFx.calm = true
	m.raid_restart()
	var still: bool = true
	t0 = now_proc()
	while m.anim > 0.0 and now_proc() - t0 < 2.0:
		still = still and m.draw_offset().x == 0.0
		await get_tree().process_frame
	ok("спокойный режим: дрожи нет", still)
	GlitchFx.calm = calm0
	remove_machine(cell)


func _pickup() -> void:
	var base: int = stand_in_corridor()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	await wait(0.3)
	var hud: HUD = UI.hud
	var pos: Vector2 = player.global_position + Vector2(52.0, -6.0)
	var e: ItemEntity = ItemEntity.drop(IDs.I.SCRAP, 1, pos)
	e.vel = Vector2.ZERO
	var steps: Array = []
	var prev: Vector2 = e.global_position
	var t0: float = now()
	while is_instance_valid(e) and not e.is_queued_for_deletion() and now() - t0 < 4.0:
		await get_tree().physics_frame
		if is_instance_valid(e) and e.magnet:
			steps.append(e.global_position.distance_to(prev))
		if is_instance_valid(e):
			prev = e.global_position
	ok("предмет подобран", player.inv.count_of(IDs.I.SCRAP) == 1, "шагов притяжения %d" % steps.size())
	var faster: bool = steps.size() >= 4 and float(steps[steps.size() - 2]) > float(steps[0]) * 1.3
	ok("притяжение разгоняется", faster, "первый шаг %.1f px, предпоследний %.1f px" % [
			float(steps[0]) if not steps.is_empty() else -1.0,
			float(steps[steps.size() - 2]) if steps.size() >= 2 else -1.0])
	var slot: int = slot_of(IDs.I.SCRAP)
	var popped: bool = await wait_until(func() -> bool:
		return slot >= 0 and slot < hud.slot_pop.size() and hud.slot_pop[slot] > 0.0, 0.5)
	ok("ячейка хотбара подпрыгнула", popped, "ячейка %d" % slot)
	var calmed: bool = await wait_until(func() -> bool:
		return slot >= 0 and slot < hud.slot_pop.size() and hud.slot_pop[slot] <= 0.0, 1.0)
	ok("и успокоилась", calmed)
	var before: float = hud.slot_pop[slot] if slot >= 0 and slot < hud.slot_pop.size() else -1.0
	player.inv.selected = (slot + 1) % int(player.inv.hotbar_size)
	await wait(0.2)
	ok("смена выбранной ячейки подскока не даёт", slot >= 0 and hud.slot_pop[slot] == before)
	if base < 0:
		return


func _bubble() -> void:
	var lines: PackedStringArray = SpeechBubble.wrap("Привет, сосед! Пойдём строить мостик?", 22, 4)
	ok("реплика разложена по строкам", lines.size() == 2, str(lines))
	var cat: VillageCat = null
	for n in get_tree().get_nodes_in_group("village_cat"):
		cat = n as VillageCat
		if cat != null:
			break
	if cat == null:
		ok("житель для реплики найден", false)
		return
	cat.say("Мяу! Проверка облачка.")
	var grow0: float = (VillageCat.SAY_TIME - cat.say_t) / SpeechBubble.GROW
	await wait(SpeechBubble.GROW + 0.1)
	var grow1: float = (VillageCat.SAY_TIME - cat.say_t) / SpeechBubble.GROW
	ok("облачко растёт от хвостика и вырастает за GROW", grow0 < 0.2 and grow1 >= 1.0,
			"доля роста %.2f → %.2f" % [grow0, grow1])
	cat.say_t = 0.0


func _stars() -> void:
	var es: EndScreen = scene.get("end_screen")
	if es == null:
		ok("экран итога есть", false)
		return
	es.show_mission("ГЛАВА 1 ПРОЙДЕНА", "проверка звёзд", "текст", Color.WHITE, [], false)
	es.stars = 2
	es.star_marks = [true, false, true]
	ok("до первой звезды — тишина", es.stars_rung == 0)
	await wait_until(func() -> bool: return es.stars_rung >= 1, 2.0)
	ok("первая звезда отзвенела на пике подскока", es.stars_rung >= 1
			and es.t >= EndScreen.STAR_FIRST + EndScreen.STAR_GROW * 0.5 - 0.02, "t = %.2f" % es.t)
	await wait_until(func() -> bool: return es.stars_rung >= 3, 3.0)
	ok("все три звезды пройдены по очереди", es.stars_rung == 3
			and es.t >= EndScreen.STAR_FIRST + EndScreen.STAR_STEP * 2.0, "t = %.2f" % es.t)
	es.hide_end()


## Вес удара (аудит 2026-12, § 4): взмах попал — Game.hit_stop останавливает часы на
## Player.HITSTOP_SEC, и они идут дальше сами (таймер дерева по часам стены). Часы, ускоренные
## сценарием, удар не трогает; без разрешения сценария — тоже.
func _hitstop() -> void:
	Game.feel_in_scenario = true
	var foe: Node = spawn_phantom_at(player.global_position + Vector2(24.0, -8.0))
	await wait(0.1)
	if foe == null:
		ok("тень для удара есть", false)
		Game.feel_in_scenario = false
		return
	player.slash_cd = 0.0
	var t0: int = Time.get_ticks_usec()
	player._hit_phantom(foe, (foe as Node2D).global_position)
	ok("удар взмахом: игра замерла", Engine.time_scale == 0.0, "часы ×%.1f" % Engine.time_scale)
	var frames: int = 0
	while Engine.time_scale == 0.0 and Time.get_ticks_usec() - t0 < 500000:
		await get_tree().process_frame
		frames += 1
	var held_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	# Таймер идёт по времени кадров без масштаба: сколько это кадров, решает их частота (в
	# headless кадры короче, чем в окне).
	print("  ЗАМЕР: удар держит игру %d кадр(а), %.0f мс по часам стены (задано %.0f мс)" % [
			frames, held_ms, Player.HITSTOP_SEC * 1000.0])
	ok("часы пошли сами, не позже чем через четверть секунды", Engine.time_scale == 1.0 and frames >= 1
			and held_ms < 250.0, "кадров %d, %.0f мс" % [frames, held_ms])
	Engine.time_scale = 2.0
	player.slash_cd = 0.0
	if is_instance_valid(foe):
		player._hit_phantom(foe, (foe as Node2D).global_position)
	ok("ускоренные сценарием часы удар не трогает", Engine.time_scale == 2.0)
	Engine.time_scale = 1.0
	Game.feel_in_scenario = false
	player.slash_cd = 0.0
	if is_instance_valid(foe):
		player._hit_phantom(foe, (foe as Node2D).global_position)
	ok("без разрешения сценария часы не замирают", Engine.time_scale == 1.0)
	if is_instance_valid(foe):
		foe.queue_free()
	await wait(0.1)


## Упреждение камеры (аудит 2026-12, § 4): на бегу камера смотрит вперёд на LEAD_PX, быстрее —
## дальше, но не больше LEAD_MAX; медленно — на героя. Настоящий бег по коридору базы: камера
## уезжает вперёд по ходу и возвращается, когда герой встал. «Меньше глитча и мерцания» и
## сценарий без разрешения — без упреждения.
func _lead() -> void:
	var cam: Camera2D = player.camera
	if cam == null:
		ok("у героя есть камера", false)
		return
	Game.feel_in_scenario = true
	var v0: Vector2 = player.vel
	player.vel = Vector2(Player.SPEED, 0.0)
	var run: float = player.lead_target()
	player.vel = Vector2(-Player.SPRINT_SPEED * 1.5, 0.0)
	var fast: float = player.lead_target()
	player.vel = Vector2(Player.SPEED * Player.LEAD_FROM * 0.9, 0.0)
	var slow: float = player.lead_target()
	ok("бег — вперёд на %d px, быстрее — дальше, но не больше %d, медленно — на героя" % [int(Player.LEAD_PX),
			int(Player.LEAD_MAX)], is_equal_approx(run, Player.LEAD_PX) and is_equal_approx(fast, -Player.LEAD_MAX)
			and is_zero_approx(slow), "%.1f / %.1f / %.1f" % [run, fast, slow])
	var calm0: bool = GlitchFx.calm
	GlitchFx.calm = true
	player.vel = Vector2(Player.SPEED, 0.0)
	var calm: float = player.lead_target()
	GlitchFx.calm = calm0
	Game.feel_in_scenario = false
	var off: float = player.lead_target()
	Game.feel_in_scenario = true
	ok("«Меньше глитча и мерцания» и сценарий без разрешения — без упреждения", is_zero_approx(calm)
			and is_zero_approx(off))
	player.vel = v0
	# Настоящий бег: коридор базы ровный, постройки с него убираем.
	var base: int = stand_in_corridor(0)
	for x in range(World.beacon_cell.x + 1, World.beacon_cell.x + 18):
		remove_machine(Vector2i(x, base - 1))
	await wait(0.3)
	clear_input()
	hold(KEY_D)
	await wait(1.0)
	var ahead: float = cam.offset.x
	release(KEY_D)
	await wait(1.2)
	var back: float = cam.offset.x
	ok("на бегу камера уехала вперёд по ходу, встал — вернулась на героя", ahead >= Player.LEAD_PX * 0.75
			and absf(back) < 1.0, "на бегу %.1f px, стоя %.1f px" % [ahead, back])
	print("  ЗАМЕР: упреждение на бегу через 1 с — %.0f px, через 1,2 с после остановки — %.0f px" % [ahead, back])
	Game.feel_in_scenario = false
