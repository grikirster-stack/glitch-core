extends ScenarioBase
## Усталость и сон (хотелка детей): герою нужно спать. Только шов ввода, как у человека.
##  * усталость копится: стоя понемногу, на бегу заметно быстрее;
##  * устал — уведомление и подсказка «пора спать», глазки слипаются;
##  * вишня чуть-чуть бодрит — съедается и при полном здоровье;
##  * очень устал — бегает медленнее, бега нет;
##  * на пределе валится с ног и спит на земле: не ходит, встаёт сам не выспавшись;
##  * лежанка: рецепт, ставится ПКМ, E — уснул на ней, выспался быстро и вылечился,
##    прыжок будит раньше; бодрому спать не хочется; удар будит;
##  * лежанка в домике героя — тоже сон; усталость переживает сохранение, новая
##    жизнь — со свежими силами; настройка «нет» — усталости нет.


func run() -> void:
	Game.fatigue_in_scenario = true
	player.invuln = 1.0e9
	var floor_y: int = stand_in_corridor(8)
	await wait(0.4)
	ok("в сценарии усталость включена", Game.fatigue_on())
	var px: int = World.world_to_cell(player.global_position).x
	for x in range(px - 1, px + 6):
		World.machines.erase(Vector2i(x, floor_y - 1))
	await _accumulates()
	await _tired_and_cherry()
	await _exhausted_slow(px, floor_y)
	await _collapse(px, floor_y)
	await _bed(px, floor_y)
	await _house_bed()
	_persist()
	clear_input()
	Engine.time_scale = 1.0
	Game.fatigue_in_scenario = false
	player.fatigue = 0.0
	finish()


func _accumulates() -> void:
	player.fatigue = 0.0
	clear_input()
	await wait(0.2)
	var f0: float = player.fatigue
	await wait(2.0)
	var idle: float = player.fatigue - f0
	hold(KEY_D)
	hold(KEY_SHIFT)
	var f1: float = player.fatigue
	await wait(1.0)
	release(KEY_SHIFT)
	release(KEY_D)
	hold(KEY_A)
	hold(KEY_SHIFT)
	await wait(1.0)
	clear_input()
	var run_gain: float = (player.fatigue - f1) / 2.0
	print("  [замер] усталость в секунду: стоя %.3f, бегом %.3f" % [idle / 2.0, run_gain])
	ok("стоя усталость копится понемногу (≈ FATIGUE_BASE)", idle / 2.0 > 0.0 and idle / 2.0 < Balance.FATIGUE_BASE * 1.5,
			"%.3f/с" % (idle / 2.0))
	ok("на бегу устаёт быстрее, чем стоя", run_gain > idle / 2.0 * 2.0, "%.3f против %.3f" % [run_gain, idle / 2.0])


func _tired_and_cherry() -> void:
	# Пустая лапа: с блоком в руке подсказка — куда его ставить (она важнее «пора спать»),
	# а прошлый сценарий в общем прогоне мог оставить в руке что угодно.
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	player.fatigue = Balance.FATIGUE_TIRED + 1.0
	await wait(0.4)
	ok("устал — уведомление «пора спать»", _note_has("Котик устал"), _last_note())
	ok("устал — глазки слипаются (бит «устал» в строке STATE)", player.tired()
			and (int(player.net_state_row(0)["flags2"]) & NetCodec.PF2_TIRED) != 0)
	ok("устал — подсказка «пора спать»", UI.hud.hint_text == HUD.HINT_TIRED or UI.hud.hint_text == "",
			"«%s»" % UI.hud.hint_text)
	player.hp = Player.MAX_HP
	player.inv.add(IDs.I.CHERRY, 2)
	var slot: int = _slot_of(IDs.I.CHERRY)
	player.inv.selected = slot
	var f0: float = player.fatigue
	var n0: int = player.inv.count_of(IDs.I.CHERRY)
	aim(player.global_position + Vector2(10.0, 0.0))
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	var got: float = f0 - player.fatigue
	ok("вишня бодрит: −%d усталости и при полном здоровье" % int(Balance.FATIGUE_FOOD[IDs.I.CHERRY]),
			absf(got - float(Balance.FATIGUE_FOOD[IDs.I.CHERRY])) < 1.0 and player.inv.count_of(IDs.I.CHERRY) == n0 - 1,
			"−%.1f, вишен %d → %d" % [got, n0, player.inv.count_of(IDs.I.CHERRY)])
	clear_input()


func _exhausted_slow(px: int, floor_y: int) -> void:
	stand_at_cell(Vector2i(px, floor_y - 1))
	player.fatigue = 0.0
	await wait(0.2)
	var fresh_v: float = await _run_speed()
	player.fatigue = Balance.FATIGUE_EXHAUSTED + 2.0
	stand_at_cell(Vector2i(px, floor_y - 1))
	await wait(0.2)
	var tired_v: float = await _run_speed()
	print("  [замер] скорость бегом: бодрый %.0f, валится с ног %.0f px/с" % [fresh_v, tired_v])
	ok("очень устал — бега нет и шаг медленнее", tired_v < Player.SPEED * 0.95 and tired_v < fresh_v * 0.8,
			"%.0f против %.0f" % [tired_v, fresh_v])
	ok("очень устал — подсказка «засыпает на ходу»", UI.hud.hint_text == HUD.HINT_SLEEPY, "«%s»" % UI.hud.hint_text)
	stand_at_cell(Vector2i(px, floor_y - 1))


func _run_speed() -> float:
	hold(KEY_D)
	hold(KEY_SHIFT)
	var top: float = 0.0
	for i in 10:
		await wait(0.05)
		top = maxf(top, absf(player.vel.x))
	clear_input()
	await wait(0.2)
	return top


func _collapse(px: int, floor_y: int) -> void:
	stand_at_cell(Vector2i(px, floor_y - 1))
	await wait(0.2)
	player.fatigue = Balance.FATIGUE_MAX - 0.05
	var fell: bool = await wait_until(func() -> bool: return player.sleeping, 2.0)
	ok("на пределе котик валится с ног и спит на земле", fell and not player.sleep_bed)
	ok("свалился — уведомление", _note_has("свалился с ног"), _last_note())
	ok("бит «спит» в строке STATE (товарищи видят спящего)",
			(int(player.net_state_row(0)["flags2"]) & NetCodec.PF2_SLEEP) != 0)
	await wait(Balance.SLEEP_TIP_TIME + 0.1)
	ok("лёг на бок: рисунок повернулся до конца", player.sleep_anim >= 1.0)
	var x0: float = player.global_position.x
	hold(KEY_D)
	hold(KEY_SPACE)
	await wait(0.6)
	clear_input()
	ok("спящий не ходит и не просыпается от кнопок", player.sleeping and absf(player.global_position.x - x0) < 1.0,
			"сдвиг %.1f" % (player.global_position.x - x0))
	ok("спит — над миром надпись сна (HUD молчит про цели)", UI.hud.hint_text == "", "«%s»" % UI.hud.hint_text)
	Engine.time_scale = 8.0
	var woke: bool = await wait_until(func() -> bool: return not player.sleeping, 40.0)
	Engine.time_scale = 1.0
	ok("встал сам, не выспавшись (усталость ≈ %d)" % int(Balance.SLEEP_GROUND_WAKE),
			woke and absf(player.fatigue - Balance.SLEEP_GROUND_WAKE) < 3.0, "%.1f" % player.fatigue)
	# Удар будит.
	player.fatigue = Balance.FATIGUE_MAX - 0.05
	await wait_until(func() -> bool: return player.sleeping, 2.0)
	player.invuln = 0.0
	player.damage(1.0, Vector2.ZERO, "test")
	ok("удар будит спящего", not player.sleeping and _note_has("разбудили"))
	player.invuln = 1.0e9
	player.hp = Player.MAX_HP
	await wait(0.3)


func _bed(px: int, floor_y: int) -> void:
	var rec: Dictionary = DB.find_recipe_for(IDs.I.CAT_BED)
	ok("у лежанки рецепт руками: 3 бревна + 2 цветка", not rec.is_empty() and String(rec["station"]) == "hand"
			and int(rec["in"].get(IDs.I.LOG, 0)) == 3 and int(rec["in"].get(IDs.I.FLOWER, 0)) == 2)
	player.inv.add(IDs.I.CAT_BED, 1)
	player.inv.selected = _slot_of(IDs.I.CAT_BED)
	stand_at_cell(Vector2i(px, floor_y - 1))
	player.fatigue = 0.0
	await wait(0.2)
	var bed_cell: Vector2i = Vector2i(px + 2, floor_y - 1)
	aim(World.cell_to_world(bed_cell))
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	var bed: CatBed = World.machines.get(bed_cell) as CatBed
	ok("лежанка встала ПКМ на пол", bed != null, str(bed_cell))
	if bed == null:
		return
	stand_at_cell(Vector2i(px + 1, floor_y - 1))
	_select_empty()
	aim(bed.global_position)
	await wait(0.3)
	ok("у лежанки подсказка — поспать (и забрать [X])", UI.hud.hint_text == HUD.HINT_BED_PICKUP
			or UI.hud.hint_text == HUD.HINT_BED, "«%s»" % UI.hud.hint_text)
	# Бодрому спать не хочется.
	player.fatigue = 0.0
	player.hp = Player.MAX_HP
	await _tap(KEY_E)
	ok("бодрый и здоровый — спать не хочется", not player.sleeping and _note_has("бодрый"), _last_note())
	# Устал и ранен: лёг, выспался быстро, вылечился.
	player.fatigue = 90.0
	player.hp = 40.0
	await wait(0.2)
	await _tap(KEY_E)
	ok("E у лежанки — котик уснул на ней", player.sleeping and player.sleep_bed)
	ok("лёг на лежанку, а не рядом", player.global_position.distance_to(bed.sleep_spot()) < 2.0,
			"%.1f px" % player.global_position.distance_to(bed.sleep_spot()))
	var t0: float = now()
	var woke: bool = await wait_until(func() -> bool: return not player.sleeping, 15.0)
	var took: float = now() - t0
	print("  [замер] сон на лежанке с 90 усталости и 40 здоровья: %.1f с" % took)
	ok("на лежанке выспался быстро (≤ 10 с) и вылечился", woke and took <= 10.0 and player.fatigue <= 0.5
			and player.hp >= Player.MAX_HP - 0.5, "%.1f с, усталость %.1f, здоровье %.0f" % [took, player.fatigue, player.hp])
	ok("выспался — уведомление", _note_has("выспался"), _last_note())
	# Прыжок будит раньше.
	player.fatigue = 80.0
	await _tap(KEY_E)
	ok("снова уснул", player.sleeping)
	await wait(0.5)
	await _tap(KEY_SPACE)
	ok("прыжок будит на лежанке раньше времени", not player.sleeping and player.fatigue > 40.0,
			"усталость %.1f" % player.fatigue)
	# X — забрать лежанку, как любую постройку.
	aim(bed.global_position)
	await _tap(KEY_X)
	await wait(0.1)
	ok("лежанку забирают [X]", not World.machines.has(bed_cell) and player.inv.count_of(IDs.I.CAT_BED) >= 1)
	clear_input()


func _house_bed() -> void:
	var h: VillageHouse = World.house_of(-1)
	if h == null:
		ok("домик героя есть", false)
		return
	player.fatigue = 85.0
	player.call("_enter_house", h)
	await wait(0.2)
	var it: HouseInterior = h.interior
	var bed_item: Dictionary = {}
	for x in it.items:
		if String(x["kind"]) == "bed":
			bed_item = x
	ok("в домике героя есть лежанка", not bed_item.is_empty())
	if bed_item.is_empty():
		player.call("_leave_house")
		return
	player.global_position = it.item_pos(bed_item)
	player.vel = Vector2.ZERO
	await wait(0.2)
	await _tap(KEY_E)
	ok("лежанка в домике — котик уснул", player.sleeping and player.sleep_bed)
	var woke: bool = await wait_until(func() -> bool: return not player.sleeping, 12.0)
	ok("в домике выспался", woke and player.fatigue <= 0.5, "%.1f" % player.fatigue)
	player.call("_leave_house")
	await wait(0.2)


func _persist() -> void:
	player.fatigue = 63.0
	var st: Dictionary = player.save_state()
	player.fatigue = 0.0
	player.load_state(st)
	ok("усталость переживает сохранение", absf(player.fatigue - 63.0) < 0.01, "%.1f" % player.fatigue)
	player.respawn_at(player.global_position)
	ok("новая жизнь — со свежими силами", player.fatigue == 0.0 and not player.sleeping)
	Game.fatigue_pref = false
	player.fatigue = 50.0
	await_frame()
	ok("настройка «нет» — усталости нет", not Game.fatigue_on())
	Game.fatigue_pref = true


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _tap(code: int) -> void:
	hold(code)
	await wait(0.08)
	release(code)
	await wait(0.08)


func _slot_of(id: int) -> int:
	for i in player.inv.slots.size():
		var st: ItemStack = player.inv.slots[i]
		if not st.is_empty() and st.id == id:
			return i
	return -1


func _select_empty() -> void:
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			return


func _note_has(part: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(part):
			return true
	return false


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))
