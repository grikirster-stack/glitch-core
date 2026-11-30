extends ScenarioBase
## Навыки котика (Skills): на что тратить рыбки. Шов ввода у героя; окно — паузой и K.
##  * K — пауза на странице навыков: рыбки, шесть навыков, цена следующего уровня;
##  * купить — рыбки из профиля, уровень в профиле и у героя сразу; до конца — «Выучено»;
##    не хватает рыбок — кнопка серая, покупка не проходит;
##  * эффекты: копка, ходьба, урон, усталость, удача в руде, перезарядка импульса;
##  * упаковка уровней для сети — туда и обратно.

const PATH: String = "user://skills_scenario.cfg"


func run() -> void:
	player.invuln = 1.0e9
	Game.fatigue_in_scenario = true
	Skills.profile_path = PATH
	Profile.write_shop(200, PackedStringArray(), PATH)
	Profile.write_skills(0, PATH)
	player.apply_skills({})
	await wait(0.3)
	_pack()
	_teacher()
	await _window()
	await _effects()
	UI.pause.close()
	player.apply_skills({})
	Skills.profile_path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	Game.fatigue_in_scenario = false
	player.fatigue = 0.0
	clear_input()
	finish()


func _teacher() -> void:
	var st: Array = Village.fresh_state()
	st[1] = [1, 0]
	var say: String = String(Village.talk(st, 1, Inventory.new())["say"])   # пустой рюкзак: нечего сдать
	ok("знакомый житель напоминает, чему учит (Рыжик — «Острые коготки»)",
			say.contains("Острые коготки") and say.contains("Навыки котика"), say)


func _pack() -> void:
	var d: Dictionary = {"dig": 3, "run": 1, "fur": 2, "vigor": 0, "luck": 3, "pulse": 2}
	var back: Dictionary = Skills.unpack(Skills.pack(d))
	d.erase("vigor")
	ok("уровни навыков — туда и обратно (12 бит)", back == d and Skills.pack(d) < 4096, str(back))
	ok("цены растут с уровнем, вся прокачка — сотни рыбок", Skills.next_price({}, "dig") < Skills.next_price({"dig": 2}, "dig"))


func _window() -> void:
	# K в игре — пауза сразу на странице навыков. Пока дерево на паузе, часы раннера
	# стоят: ждём кадрами, а не wait().
	await _press(KEY_K)
	var pm: PauseMenu = UI.pause
	ok("K — страница «Навыки котика»", pm.visible and pm.skills_box.visible, "пауза %s" % str(pm.visible))
	if not pm.visible:
		pm.show_skills(true)
	ok("на странице — рыбки и шесть навыков", pm.skills_fish.text.contains("200") and pm.skill_rows.size() == 6,
			pm.skills_fish.text)
	var dig_row: Dictionary = pm.skill_rows[0]
	ok("у навыка — учитель и что даёт, цена на кнопке", (dig_row["line"] as Label).text.contains("Рыжик")
			and (dig_row["buy"] as Button).text.contains("20"), (dig_row["line"] as Label).text)
	pm.buy_skill("dig")
	ok("купил «Острые коготки» 1: −20 рыбок, уровень в профиле и у героя",
			Profile.read_fish(PATH) == 180 and Skills.level(Skills.load_profile(), "dig") == 1
			and Skills.level(player.skills, "dig") == 1, "рыбок %d" % Profile.read_fish(PATH))
	pm.buy_skill("dig")
	pm.buy_skill("dig")
	ok("до конца — «Выучено», кнопка серая", Skills.level(player.skills, "dig") == 3
			and (dig_row["buy"] as Button).disabled and (dig_row["buy"] as Button).text == "Выучено"
			and Profile.read_fish(PATH) == 70, "рыбок %d" % Profile.read_fish(PATH))
	Profile.write_shop(10, PackedStringArray(), PATH)
	pm.refresh_skills()
	var luck_row: Dictionary = pm.skill_rows[4]
	ok("не хватает рыбок — кнопка серая", (luck_row["buy"] as Button).disabled)
	pm.buy_skill("luck")
	ok("и покупка не проходит: рыбки и уровень те же", Profile.read_fish(PATH) == 10
			and Skills.level(Skills.load_profile(), "luck") == 0 and pm.skills_status.text.contains("Не хватает"),
			pm.skills_status.text)
	pm.back()
	ok("«Назад» (открыто клавишей K) — закрывает паузу, мир идёт", not pm.visible and not get_tree().paused)
	await _frames(2)
	await wait(0.1)


func _effects() -> void:
	var floor_y: int = stand_in_corridor(8)
	await wait(0.3)
	var pc: Vector2i = World.world_to_cell(player.global_position)
	# Копка: тот же камень, с «Острыми коготками» 3 — быстрее в 1,45 раза.
	var cell: Vector2i = Vector2i(pc.x + 1, floor_y)
	World.set_tile(cell.x, cell.y, IDs.T.STONE)
	var slow: float = await _dig_for(cell, {})
	World.set_tile(cell.x, cell.y, IDs.T.STONE)
	var fast: float = await _dig_for(cell, {"dig": 3})
	print("  [замер] копка за 0,3 с: без навыка %.3f, с коготками 3 — %.3f" % [slow, fast])
	ok("«Острые коготки» 3 — копка быстрее ≈ на 45 %", fast > slow * 1.3 and fast < slow * 1.6,
			"%.3f против %.3f" % [fast, slow])
	World.set_tile(cell.x, cell.y, IDs.T.STONE)
	# Ходьба.
	var v0: float = await _walk_speed({})
	var v3: float = await _walk_speed({"run": 3})
	ok("«Быстрые лапки» 3 — шаг быстрее ≈ на 18 %", v3 > v0 * 1.12 and v3 < v0 * 1.25, "%.0f против %.0f" % [v3, v0])
	# Урон.
	player.apply_skills({"fur": 3})
	player.invuln = 0.0
	player.hp = 100.0
	player.damage(20.0, Vector2.ZERO, "test")
	ok("«Тёплая шубка» 3 — урон меньше на 30 %", absf(player.hp - 86.0) < 0.5, "%.1f" % player.hp)
	player.invuln = 1.0e9
	player.hp = 100.0
	# Усталость.
	player.apply_skills({})
	player.fatigue = 0.0
	await wait(1.5)
	var f0: float = player.fatigue
	player.apply_skills({"vigor": 3})
	player.fatigue = 0.0
	await wait(1.5)
	var f3: float = player.fatigue
	ok("«Бодрый котик» 3 — усталость медленнее ≈ на 45 %", f3 < f0 * 0.7 and f3 > 0.0, "%.3f против %.3f" % [f3, f0])
	# Удача: 30 медных жил — хоть одна вторая руда.
	player.apply_skills({"luck": 3})
	var lucky: int = 0
	for i in 30:
		World.set_tile(cell.x, cell.y, IDs.T.COPPER_ORE)
		var n0: int = _note_count("Котячья удача")
		player.call("_break_tile", cell)
		if _note_count("Котячья удача") > n0:
			lucky += 1
	print("  [замер] удача 30 %%: вторая руда в %d жилах из 30" % lucky)
	ok("«Котячья удача» 3 — иногда вторая руда (≈ 30 %)", lucky >= 3 and lucky <= 18, "%d из 30" % lucky)
	World.set_tile(cell.x, cell.y, IDs.T.AIR)
	# Импульс.
	player.apply_skills({"pulse": 3})
	player.emp_cd = 0.0
	player.call("_empulse")
	ok("«Заряд Зелёнчика» 3 — перезарядка Q 4,4 с вместо 8", absf(player.emp_cd - 8.0 * 0.55) < 0.05
			and absf(player.emp_max - 4.4) < 0.05, "%.2f" % player.emp_cd)
	player.emp_cd = 0.0
	player.apply_skills({})


func _dig_for(cell: Vector2i, sk: Dictionary) -> float:
	player.apply_skills(sk)
	player.mining_progress = 0.0
	player.fatigue = 0.0
	_select_empty()
	aim(World.cell_to_world(cell))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.3)
	var p: float = player.mining_progress
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	return p


func _walk_speed(sk: Dictionary) -> float:
	player.apply_skills(sk)
	player.fatigue = 0.0
	stand_in_corridor(4)
	await wait(0.2)
	hold(KEY_D)
	var top: float = 0.0
	for i in 8:
		await wait(0.05)
		top = maxf(top, absf(player.vel.x))
	clear_input()
	await wait(0.2)
	return top


## Нажать и отпустить клавишу настоящим событием ввода (как в pause_menu).
func _press(code: int) -> void:
	for pressed in [true, false]:
		var ev: InputEventKey = InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await get_tree().process_frame
		await get_tree().process_frame


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _select_empty() -> void:
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			return


func _note_count(part: String) -> int:
	var n: int = 0
	for x in UI.hud.notes:
		if String(x.get("text", "")).contains(part):
			n += 1
	return n
