extends ScenarioBase
## Навыки котика (Skills): на что тратить рыбки. Шов ввода у героя; окно — паузой и K.
##  * K — пауза на странице навыков: рыбки, восемь навыков, цена следующего уровня;
##  * купить — рыбки из профиля, уровень в профиле и у героя сразу; до конца — «Выучено»;
##    не хватает рыбок — кнопка серая, покупка не проходит;
##  * эффекты: копка, ходьба, урон, усталость, удача в руде, перезарядка импульса;
##  * упаковка уровней для сети — туда и обратно;
##  * выучено всё, кроме «Мастера червей», — рыбки называют его и рейсы червя: раз за смену и только
##    когда рейсов прибавилось; рейсов хватает — «Рыбок хватает на навык котика!».

const PATH: String = "user://skills_scenario.cfg"
const LUCK_VEINS: int = 128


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
	_master_hint()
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
	var say: String = Tr.shown(String(Village.talk(st, 1, Inventory.new())["say"]))   # пустой рюкзак: нечего сдать
	ok("знакомый житель напоминает, чему учит (Рыжик — «Острые коготки»)",
			say.contains("Острые коготки") and say.contains("Навыки котика"), say)


func _pack() -> void:
	var d: Dictionary = {"dig": 3, "run": 1, "hp": 2, "vigor": 0, "luck": 3, "pulse": 2, "bag": 3, "worms": 3}
	var back: Dictionary = Skills.unpack(Skills.pack(d))
	d.erase("vigor")
	ok("уровни восьми навыков — туда и обратно (16 бит, u16 в сети)", back == d and Skills.pack(d) < 65536
			and Skills.LIST.size() * 2 <= 16, str(back))
	ok("цены растут с уровнем, вся прокачка — сотни рыбок", Skills.next_price({}, "dig") < Skills.next_price({"dig": 2}, "dig"))


func _window() -> void:
	# K в игре — пауза сразу на странице навыков. Пока дерево на паузе, часы раннера
	# стоят: ждём кадрами, а не wait().
	await _press(KEY_K)
	var pm: PauseMenu = UI.pause
	ok("K — страница «Навыки котика»", pm.visible and pm.skills_box.visible, "пауза %s" % str(pm.visible))
	if not pm.visible:
		pm.show_skills(true)
	ok("на странице — рыбки и восемь навыков", pm.skills_fish.text.contains("200") and pm.skill_rows.size() == Skills.LIST.size()
			and Skills.LIST.size() == 8,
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
	# «Мастер червей»: рыбок хватает, а рейсов своих червей нет — кнопка серая, рыбки целы.
	Profile.write_shop(1000, PackedStringArray(), PATH)
	pm.refresh_skills()
	var worm_row: Dictionary = pm.skill_rows[7]
	var need: int = int(Balance.PET_MASTER_TRIPS[0])
	ok("«Мастер червей»: в строке — сколько рейсов червей нужно; без них кнопка серая",
			(worm_row["line"] as Label).text.contains("рейсов: 0 из %d" % need)
			and (worm_row["buy"] as Button).disabled, (worm_row["line"] as Label).text)
	pm.buy_skill(Skills.WORMS)
	ok("и покупка не проходит: рыбки целы", Profile.read_fish(PATH) == 1000
			and Skills.level(Skills.load_profile(), Skills.WORMS) == 0 and pm.skills_status.text.contains("рейсов"),
			pm.skills_status.text)
	Profile.write_shop(10, PackedStringArray(), PATH)
	pm.back()
	ok("«Назад» (открыто клавишей K) — закрывает паузу, мир идёт", not pm.visible and not get_tree().paused)
	await _frames(2)
	await wait(0.1)


## Игра 23.12.2026: семь навыков выучены, в кошельке 225 рыбок, а подсказка о навыках молчит.
func _master_hint() -> void:
	const ALL: Dictionary = {"dig": 3, "run": 3, "hp": 3, "vigor": 3, "luck": 3, "pulse": 3, "bag": 3}
	var price: int = Skills.next_price(ALL, Skills.WORMS)
	var need: int = Skills.next_need(ALL, Skills.WORMS)
	ok("рыбок мало — ждать нечего; рейсов хватает — навык уже можно учить", Skills.short_of_need(ALL, 0, price - 1) == ""
			and Skills.short_of_need(ALL, 0, price) == Skills.WORMS and Skills.short_of_need(ALL, need, price) == "")
	var saved: Array = [Profile.read_fish(), Profile.read_owned(), Profile.read_skills(), Game.fish_in_scenario, Game._skill_hint_day,
			Game._skill_hint_trips, Game.day_number, Game.shift_fish]
	Skills.profile_path = ""
	Profile.write_skills(Skills.pack(ALL))
	Profile.write_shop(price, PackedStringArray())
	Game.fish_in_scenario = true
	Game._skill_hint_day = -1
	Game._skill_hint_trips = -1
	var cell: Vector2i = World.world_to_cell(player.global_position)
	var home: WormBurrow = put_machine("WormBurrow", cell + Vector2i(3, 0), 0) as WormBurrow
	home.stamp(player)
	home.has_worm = true
	home.trips = 3
	var said: String = _fish_note()
	ok("рыбок хватает на «Мастер червей», рейсов мало — сказать о нём и о рейсах",
			said.contains("Рыбок хватает на «Мастер червей»! Рейсов ручного червя: 3 из %d" % need), said)
	ok("в ту же смену — молча", _fish_note() == "")
	Game.day_number += 1
	ok("новая смена, а рейсов не прибавилось — молча", _fish_note() == "")
	home.trips = 4
	ok("рейсов прибавилось — снова", _fish_note().contains("4 из %d" % need))
	Game.day_number += 1
	home.trips = need
	ok("рейсов хватает — «Рыбок хватает на навык котика!»", _fish_note().contains("Рыбок хватает на навык котика!"))
	remove_machine(cell + Vector2i(3, 0))
	Profile.write_shop(int(saved[0]), saved[1])
	Profile.write_skills(int(saved[2]))
	Game.fish_in_scenario = saved[3]
	Game._skill_hint_day = saved[4]
	Game._skill_hint_trips = saved[5]
	Game.day_number = saved[6]
	Game.shift_fish = saved[7]
	Skills.profile_path = PATH


## Пришла рыбка — что лента сказала о навыках ("" — ничего).
func _fish_note() -> String:
	UI.hud.clear_notes()
	Game.fish_local(1)
	for note in UI.hud.notes:
		if String(note["text"]).contains("Рыбок хватает"):
			return String(note["text"])
	return ""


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
	# Здоровье.
	player.hp = Player.MAX_HP
	player.apply_skills({"hp": 3})
	ok("«Крепкий котик» 3 — здоровье 145, полное осталось полным", absf(player.max_hp() - 145.0) < 0.01
			and absf(player.hp - 145.0) < 0.01, "%.0f / %.0f" % [player.hp, player.max_hp()])
	player.apply_skills({})
	ok("без навыка — снова 100", absf(player.hp - 100.0) < 0.01 and absf(player.max_hp() - 100.0) < 0.01)
	player.hp = 100.0
	_bag()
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
	_luck(cell)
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
	select_empty_slot()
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


## Рюкзак конечен в настоящей игре (Game.bag_limit): 18 ячеек, «Большой рюкзак» — +6 за уровень.
func _bag() -> void:
	var keep: Array = []
	for s in player.inv.slots:
		keep.append(ItemStack.new(s.id, s.count))
		s.id = IDs.I.NONE
		s.count = 0
	Game.bag_limit = true
	player.apply_skills({})
	ok("рюкзак без навыка — 18 ячеек", player.inv.open == Skills.BAG_BASE, str(player.inv.open))
	var kinds: Array = [IDs.I.STONE, IDs.I.CLAY, IDs.I.LOG, IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.IRON_ORE,
			IDs.I.CRYSTAL, IDs.I.SAND, IDs.I.GLASS, IDs.I.LAMP, IDs.I.FLOWER, IDs.I.APPLE, IDs.I.CHERRY,
			IDs.I.SEED_APPLE, IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT, IDs.I.PANEL, IDs.I.DOOR, IDs.I.CHEST,
			IDs.I.FIREWORK]
	var left: int = 0
	for id in kinds:
		left += player.inv.add(int(id), 1)
	ok("20 разных предметов — влезло 18, два остались (в сундук!)", left == 2 and player.inv.is_full(),
			"не влезло %d" % left)
	player.inv.swap(0, Skills.BAG_BASE)
	ok("в запертую ячейку не положить", player.inv.slots[Skills.BAG_BASE].is_empty())
	player.apply_skills({"bag": 3})
	ok("«Большой рюкзак» 3 — все 36 ячеек", player.inv.open == 36)
	ok("и оставшиеся два влезли", player.inv.add(IDs.I.SCRAP, 1) == 0 and player.inv.add(IDs.I.SPORE_FIBER, 1) == 0)
	Game.bag_limit = false
	player.apply_skills({})
	ok("в сценариях и тестах рюкзак весь", player.inv.open == 36)
	for i in keep.size():
		player.inv.slots[i] = keep[i]


func _luck(cell: Vector2i) -> void:
	# Считаем настоящую добычу: в HUD новая строка может просто вытеснить старую.
	var spawned: Array[ItemEntity] = []
	var watch: Callable = func(node: Node) -> void:
		if node is ItemEntity and (node as ItemEntity).item_id == IDs.I.COPPER_ORE:
			spawned.append(node as ItemEntity)
	scene.child_entered_tree.connect(watch)
	var levels := {"luck": 3}
	player.apply_skills(levels)
	var lucky: int = 0
	var valid_veins: int = 0
	for _i in LUCK_VEINS:
		spawned.clear()
		World.set_tile(cell.x, cell.y, IDs.T.COPPER_ORE)
		player._break_tile(cell)
		var ore: int = 0
		for drop in spawned:
			ore += drop.count
			drop.queue_free()
		if ore == 1 or ore == 2:
			valid_veins += 1
		if ore == 2:
			lucky += 1
	scene.child_entered_tree.disconnect(watch)
	ok("каждая медная жила оставила одну или две руды", valid_veins == LUCK_VEINS)
	# Шанс проверяем точно; по выборке проверяем, что бонус применяется при добыче.
	ok("«Котячья удача» 3 — иногда вторая руда (≈ 30 %)", is_equal_approx(Skills.luck(levels), 0.3)
			and lucky >= 16 and lucky <= 62, "%d из %d" % [lucky, LUCK_VEINS])
