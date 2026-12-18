extends ScenarioBase
## Подсказки HUD (issue #7): HUD больше не перебирает все постройки мира, но
## подсказка горелки (топка / рубильник, #164) / «открыть сундук» по-прежнему
## появляется сразу, как герой подошёл, и пропадает сразу, как отошёл.
##
## В коридоре базы ставим горелку и сундук, вокруг — ещё 200 построек вдали.
## Герой идёт вправо мимо обеих построек и обратно; каждый кадр сверяем
## подсказку HUD с ожидаемой по расстоянию. Допуск — 2 кадра (HUD и сценарий
## обновляются в разном порядке внутри кадра). ТЭЦ снята (#170).
##
## Клавиша над рамкой (#838): курсор на своей постройке дальше, чем достаёт E, но ближе, чем
## [X], — подсказка «[X] — забрать» и клавиша «X», а не «E»: E тут открыла бы рюкзак. Подошёл —
## снова «E». На телефоне клавиши X нет: рамка без клавиши, тап по ней — не E.

const DIST: float = 40.0
const HINT_CHEST: String = HUD.HINT_CHEST
const MAX_LAG_FRAMES: int = 2


func run() -> void:
	var base: int = stand_in_corridor(4)   # bx+5: дальше 56 px от релея
	clear_input()
	# «Курсор» — далеко от героя. Иначе подсказка «ПКМ — поставить» (вещь в лапе, клетка под мышью
	# рядом) зависит от того, где мышь оставил прошлый сценарий: hotbar_rows тапает по экрану, а тап
	# двигает и мышь — после него проверка «вдали подсказки нет» падала. Здесь проверяют подсказки
	# построек, а не стройку.
	aim(Vector2(-10000.0, -10000.0))
	var bx: int = World.beacon_cell.x
	var hud: HUD = UI.hud
	var gen_cell: Vector2i = Vector2i(bx + 9, base - 1)
	var chest_cell: Vector2i = Vector2i(bx + 14, base - 1)
	var placed: bool = MachineBase.place_machine("Burner", gen_cell) \
			and MachineBase.place_machine("Chest", chest_cell)
	ok("горелка и сундук поставлены", placed)
	# Большая фабрика вдали: подсказки не должны от неё зависеть.
	var far: int = 0
	for i in 400:
		if far >= 200:
			break
		var c: Vector2i = Vector2i(20 + i % 40, 4 + i / 40)
		World.set_tile(c.x, c.y, IDs.T.AIR)
		if MachineBase.place_machine("Chest" if i % 2 == 0 else "Burner", c):
			far += 1
	ok("вдали поставлено 200 построек", far == 200, "%d" % far)
	if not placed:
		finish()
		return
	var gen: Node2D = World.machines[gen_cell]
	var chest: Node2D = World.machines[chest_cell]
	# В сундуке вещь: полный сундук открывается по E (пустой — цель разбора).
	(chest as Chest).receive_item(IDs.I.STONE, 1)
	# Первый кадр после 200 построек бывает длиннее 0.3 с — ждём и кадры HUD,
	# а не только время, иначе проверка успевает раньше первого _process HUD.
	var fr0: int = hud.stat_frames
	await wait(0.3)
	await wait_until(func() -> bool: return hud.stat_frames >= fr0 + 3, 3.0)
	ok("вдали от построек подсказки горелки/сундука нет", hud.hint_text == _want(gen, chest),
			"«%s»" % hud.hint_text)

	# Туда: вправо до сундука.
	var stats: Dictionary = {"lag": 0, "max_lag": 0, "seen": {}, "mark_ok": 0, "mark_bad": 0}
	hold(KEY_D)
	var right_x: float = chest.global_position.x + DIST + 4.0
	await _walk(stats, gen, chest, func() -> bool: return player.global_position.x > right_x, 6.0)
	release_all()
	# Обратно: влево мимо сундука и горелки.
	hold(KEY_A)
	var left_x: float = gen.global_position.x - DIST - 4.0
	await _walk(stats, gen, chest, func() -> bool: return player.global_position.x < left_x, 6.0)
	release_all()
	await wait(0.1)

	var seen: Dictionary = stats["seen"]
	var hint_gen: String = HUD.HINT_PICKUP_BURNER
	ok("подсказка горелки появлялась у горелки", seen.has(hint_gen), "«%s»" % hint_gen)
	ok("подсказка сундука появлялась у сундука", seen.has(HINT_CHEST))
	ok("подсказка появляется и пропадает сразу", int(stats["max_lag"]) <= MAX_LAG_FRAMES,
			"наибольшее отставание %d кадр(а)" % int(stats["max_lag"]))
	# ADR-003 V6: рамка интерактива — вокруг горелки/сундука, пока горит их подсказка,
	# и нет рамки, когда подсказки нет.
	ok("рамка интерактива — вокруг горелки/сундука и только при подсказке",
			int(stats["mark_ok"]) > 0 and int(stats["mark_bad"]) == 0,
			"верно %d кадров, неверно %d" % [int(stats["mark_ok"]), int(stats["mark_bad"])])
	ok("отошёл — подсказки горелки/сундука нет", hud.hint_text == _want(gen, chest)
			and hud.hint_text != hint_gen and hud.hint_text != HINT_CHEST, "«%s»" % hud.hint_text)
	await _key_over_mark(hud, base)
	finish()


## Клавиша над рамкой — та, что сработает (#838).
func _key_over_mark(hud: HUD, base: int) -> void:
	# Свой рычаг в четырёх клетках от героя: E достаёт на 40 px, [X] — на Player.REACH.
	var here: Vector2i = Vector2i(World.beacon_cell.x + 22, base - 1)
	var lever_cell: Vector2i = here + Vector2i(4, 0)
	# Своя дорожка: коридор базы так далеко идёт не на каждом сиде.
	for x in range(here.x - 1, lever_cell.x + 2):
		World.set_tile(x, here.y - 1, IDs.T.AIR)
		World.set_tile(x, here.y, IDs.T.AIR)
		World.set_tile(x, here.y + 1, IDs.T.STONE)
	ok("рычаг поставлен", MachineBase.place_machine("Lever", lever_cell))
	stand_at_cell(here)
	select_empty_slot()
	aim(World.cell_to_world(lever_cell))
	await wait(0.4)
	var far: float = World.cell_to_world(lever_cell).distance_to(player.global_position)
	var e_target: Dictionary = player.interact_target()
	ok("курсор на своей постройке дальше, чем достаёт E: подсказка — «[X] — забрать», над рамкой — клавиша «X»",
			far > Player.E_MACHINE and far < Player.REACH and e_target.get("cell") != lever_cell
			and hud.hint_text == HUD.HINT_PICKUP % DB.item_name(IDs.I.LEVER) and hud.mark_on_world(World.cell_to_world(lever_cell))
			and hud.mark_key() == "X" and not hud.use_key_at(World.cell_to_world(lever_cell) + Vector2(0.0, -22.0)),
			"до рычага %.0f px, «%s», клавиша «%s», цель E %s" % [far, hud.hint_text, hud.mark_key(), str(e_target.get("cell"))])
	# Телефон: клавиши X нет — забирает плашка; над рамкой клавиши нет вовсе.
	UI.touch_on = true
	hud._hint_t = 0.0
	await wait(0.3)
	ok("телефон: у такой постройки рамка без клавиши — забирает плашка «Забрать»", hud.mark_visible()
			and hud.mark_key() == "", "клавиша «%s», «%s»" % [hud.mark_key(), hud.hint_text])
	UI.touch_on = false
	hud._hint_t = 0.0
	# Подошёл вплотную — E достаёт: рычаг переключается, над рамкой снова «E».
	stand_at_cell(lever_cell + Vector2i(-1, 0))
	aim(World.cell_to_world(lever_cell))
	await wait(0.4)
	var near: float = World.cell_to_world(lever_cell).distance_to(player.global_position)
	ok("подошёл вплотную — над рамкой снова «E»: теперь сработает она", near < Player.E_MACHINE and hud.mark_key() == "E"
			and player.interact_target().get("cell") == lever_cell and hud.mark_on_world(World.cell_to_world(lever_cell)),
			"до рычага %.0f px, клавиша «%s», «%s»" % [near, hud.mark_key(), hud.hint_text])


## Идти, пока не выполнится условие, сверяя подсказку каждый кадр.
func _walk(stats: Dictionary, gen: Node2D, chest: Node2D, done_cond: Callable, timeout: float) -> void:
	var hud: HUD = UI.hud
	var t0: float = now()
	while now() - t0 < timeout and not done_cond.call():
		await get_tree().process_frame
		var want: String = _want(gen, chest)
		if hud.hint_text == want:
			stats["lag"] = 0
			if want != "":
				stats["seen"][want] = true
			_check_mark(stats, want, gen, chest)
		else:
			stats["lag"] = int(stats["lag"]) + 1
			stats["max_lag"] = maxi(int(stats["max_lag"]), int(stats["lag"]))


## Рамка интерактива (V6): при подсказке горелки/сундука — вокруг этой постройки на
## экране (допуск 8 px: камера и HUD обновляются в разном порядке внутри кадра),
## без подсказки — рамки нет. Подсказку терминала не проверяем (рамка — от питания).
func _check_mark(stats: Dictionary, want: String, gen: Node2D, chest: Node2D) -> void:
	var hud: HUD = UI.hud
	var tgt: Node2D = null
	if want == HUD.HINT_PICKUP_BURNER:
		tgt = gen
	elif want == HINT_CHEST:
		tgt = chest
	if tgt != null:
		# Клетка цели в мире, не экранный кэш: canvas transform в _process
		# отстаёт от сглаженной камеры на кадр (#211).
		var good: bool = hud.mark_on_world(tgt.global_position)
		stats["mark_ok" if good else "mark_bad"] = int(stats["mark_ok" if good else "mark_bad"]) + 1
	elif want == "" and hud.mark_visible():
		stats["mark_bad"] = int(stats["mark_bad"]) + 1


## Какая подсказка должна быть сейчас — по расстояниям, по правилу цели E
## (#116): ближайший к герою объект в своём радиусе (терминал 42, релей 56,
## горелка и сундук 40). У горелки — забор ЛКМ. Курсор сценарий не наводит. Коридор базы может
## задевать терминал — тогда ждём подсказку терминала. Питания нет (#170).
func _want(gen: Node2D, chest: Node2D) -> String:
	var p: Vector2 = player.global_position
	var best: String = ""
	var best_d: float = INF
	for t in World.terminals:
		var td: float = World.cell_to_world(t).distance_to(p)
		if td < 42.0 and td < best_d:
			best_d = td
			best = HUD.HINT_TERMINAL
	var bd: float = World.cell_to_world(World.beacon_cell).distance_to(p)
	if bd < 56.0 and bd < best_d:
		best_d = bd
		best = HUD.HINT_BEACON
	var gd: float = gen.global_position.distance_to(p)
	if gd < DIST and gd < best_d:
		best_d = gd
		best = HUD.HINT_PICKUP_BURNER
	var cd: float = chest.global_position.distance_to(p)
	if cd < DIST and cd < best_d:
		best_d = cd
		best = HINT_CHEST
	return best
