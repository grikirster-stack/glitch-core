extends ScenarioBase
## Геймпад на ПК (docs/adr/0032-gamepad.md, GamePad).
##  * A и B геймпада — кнопки меню (ui_accept, ui_cancel); подсказки с клавишами — с кнопками
##    геймпада: «[E]» → «[X]», «[Пробел]» → «[A]», «ПКМ» → «LT»; клавиши без кнопки остаются;
##  * чем играют: кнопка или стик — геймпад, заметный сдвиг мыши или клик — нет, клавиша — фокус;
##  * герой — настоящими нажатиями (Input.parse_input_event): левый стик и крестовина ведут,
##    мёртвая зона молчит, стик вверх — W, A — прыжок, нажатый левый стик — бег до остановки,
##    курки — кнопки мыши;
##  * прицел — правый стик: отпущен — клетка перед котиком, наклон — дальше, не дальше
##    досягаемости; RT копает то, куда показал стик; крестик HUD — у прицела;
##  * помощь прицелу: с RT тень в конусе берётся целиком — удар попадает;
##  * окна: Y — рюкзак, крестовина в рюкзаке ведёт рамку, RB — раздел, котик стоит; B закрывает и
##    импульсом до отпускания не бьёт, X закрывает как E, Back — журнал, LB и RB — соседняя ячейка;
##  * пауза: Start открывает, «Управление» — таблица геймпада, B — назад, A на «Продолжить» —
##    играть; B на пунктах закрывает паузу и импульсом не бьёт; Start — закрыть;
##  * фокус меню — первая доступная кнопка, поля ввода и скрытые мимо.

const AXES: Array[int] = [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y,
		JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]


func run() -> void:
	player.invuln = 1.0e9
	clear_input()   # шов сценария пуст: герой читает Input, а значит и геймпад
	GamePad.reset()
	_release_pad()
	stand_in_corridor(6)
	_logic()
	_device()
	await wait(0.3)
	await _hero()
	await _aim_and_dig()
	await _assist()
	await _windows()
	_pause()   # пауза одиночной игры останавливает дерево: здесь без await
	_focus()
	_release_pad()
	GamePad.reset()
	player.invuln = 0.0
	finish()


# ------------------------------------------------------------------ ВВОД

## Кнопка геймпада 0: Input.parse_input_event доходит и до Input.is_joy_button_pressed, и до UI._input.
func _button(button: int, down: bool) -> void:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.device = 0
	ev.button_index = button
	ev.pressed = down
	ev.pressure = 1.0 if down else 0.0
	Input.parse_input_event(ev)
	# Событие копится до следующего кадра; разбираем сразу — и при паузе дерева тоже.
	Input.flush_buffered_events()


func _tap(button: int) -> void:
	_button(button, true)
	_button(button, false)


func _axis(axis: int, value: float) -> void:
	var ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	ev.device = 0
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _release_pad() -> void:
	for b in GamePad.BUTTONS:
		_button(b, false)
	for a in AXES:
		_axis(a, 0.0)


# ------------------------------------------------------------------ ЛОГИКА

func _has_button(action: String, button: int) -> bool:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == button:
			return true
	return false


func _logic() -> void:
	ok("A геймпада — «нажать» в меню (ui_accept), B — «отмена» (ui_cancel)",
			_has_button("ui_accept", JOY_BUTTON_A) and _has_button("ui_cancel", JOY_BUTTON_B))
	ok("подсказка с кнопками: «[E] — открыть» → «[X] — открыть», «[Пробел]» → «[A]», «[X]» → «[R3]»",
			GamePad.relabel("[E] — открыть") == "[X] — открыть"
			and GamePad.relabel("[Пробел] в воздухе — раскрыть элитры") == "[A] в воздухе — раскрыть элитры"
			and GamePad.relabel("[X] — забрать") == "[R3] — забрать", GamePad.relabel("[E] — открыть"))
	ok("клавиша без кнопки — как была: «[F] — фейерверк»; без скобок — тоже кнопкой: «E — открыть» → «X — открыть»",
			GamePad.relabel("[F] — фейерверк") == "[F] — фейерверк" and GamePad.relabel("E — открыть") == "X — открыть")
	ok("кнопки мыши — курками: «ПКМ — поставить» → «LT — поставить», «Ешь (ПКМ)» → «Ешь (LT)», «ЛКМ» → «RT»; перевод — без учёта регистра",
			GamePad.relabel("ПКМ — поставить") == "LT — поставить" and GamePad.relabel("Ешь (ПКМ)") == "Ешь (LT)"
			and GamePad.relabel(" · ЛКМ — срубить") == " · RT — срубить"
			and GamePad._swap_word("Right click — place · eat (right click)", "right click", "LT") == "LT — place · eat (LT)",
			GamePad.relabel("ПКМ — поставить"))
	ok("плашка над рамкой: «E» → «X», «X» → «R3»; крестовина — стрелки окон",
			GamePad.cap("E") == "X" and GamePad.cap("X") == "R3" and GamePad.arrow_of(JOY_BUTTON_DPAD_LEFT) == KEY_LEFT
			and GamePad.arrow_of(JOY_BUTTON_DPAD_DOWN) == KEY_DOWN and GamePad.arrow_of(JOY_BUTTON_A) == KEY_NONE)
	var down: InputEventJoypadButton = InputEventJoypadButton.new()
	down.button_index = JOY_BUTTON_Y
	down.pressed = true
	var up: InputEventJoypadButton = InputEventJoypadButton.new()
	up.button_index = JOY_BUTTON_Y
	ok("нажатие кнопки — её номер, отпускание и клавиша — −1", GamePad.button_of(down) == JOY_BUTTON_Y
			and GamePad.button_of(up) == -1 and GamePad.button_of(InputEventKey.new()) == -1)
	var rows: Array = ControlsHelp.pad_rows()
	var keys: String = ""
	for row in rows:
		keys += String(row[0]) + " | "
	var named: bool = true
	for label in ["Левый стик", "крестовина", "A", "Нажать левый стик", "Правый стик", "RT", "LT", "X",
			"Нажать правый стик", "LB", "RB", "Y", "B", "Back", "Start"]:
		named = named and keys.contains(label)
	ok("справка «Управление» для геймпада: каждая кнопка, которую слушает игра, названа", named
			and rows.size() == ControlsHelp.PAD.size(), keys)
	var creative: String = str(ControlsHelp.pad_rows(true))
	ok("в мастерской: полёт — «A дважды», у B — только «назад»", creative.contains("A дважды")
			and creative.contains(ControlsHelp.PAD_B_CREATIVE) and not creative.contains("импульс"))
	ok("зачин страницы для геймпада — свой", ControlsHelp.lead(false, false, true) == ControlsHelp.LEAD_PAD
			and ControlsHelp.lead(true, false, true) == ControlsHelp.LEAD_TOUCH)


func _device() -> void:
	GamePad.reset()
	var rev0: int = GamePad.rev
	var press: InputEventJoypadButton = InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_A
	press.pressed = true
	GamePad.note(press)
	var by_button: bool = GamePad.active and GamePad.nav and GamePad.rev != rev0
	var jitter: InputEventMouseMotion = InputEventMouseMotion.new()
	jitter.relative = Vector2(1.0, 1.0)
	GamePad.note(jitter)
	var after_jitter: bool = GamePad.active
	var move: InputEventMouseMotion = InputEventMouseMotion.new()
	move.relative = Vector2(12.0, 0.0)
	GamePad.note(move)
	ok("кнопка — играют геймпадом; дрожь мыши — всё ещё он; мышь сдвинули — уже нет, фокус меню остаётся",
			by_button and after_jitter and not GamePad.active and GamePad.nav)
	var drift: InputEventJoypadMotion = InputEventJoypadMotion.new()
	drift.axis = JOY_AXIS_LEFT_X
	drift.axis_value = 0.1
	GamePad.note(drift)
	var after_drift: bool = GamePad.active
	drift.axis_value = 0.9
	GamePad.note(drift)
	var after_stick: bool = GamePad.active
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	GamePad.note(click)
	var after_click: bool = GamePad.active or GamePad.nav
	var key: InputEventKey = InputEventKey.new()
	key.keycode = KEY_DOWN
	key.pressed = true
	GamePad.note(key)
	ok("стик в мёртвой зоне — не в счёт, наклон — геймпад; клик — ни геймпада, ни фокуса; клавиша — фокус",
			not after_drift and after_stick and not after_click and GamePad.nav and not GamePad.active)
	GamePad.reset()


# ------------------------------------------------------------------ ГЕРОЙ

func _hero() -> void:
	var x0: float = player.global_position.x
	_axis(JOY_AXIS_LEFT_X, 0.9)
	await wait(0.3)
	var walked: float = player.global_position.x - x0
	var d_on: bool = player._key(KEY_D) and not player._key(KEY_A)
	_axis(JOY_AXIS_LEFT_X, 0.2)
	var dead_zone: bool = not player._key(KEY_D) and not player._key(KEY_A)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	ok("левый стик вправо — котик идёт вправо (D); в мёртвой зоне — стоит", walked > 15.0 and d_on and dead_zone
			and GamePad.active, "прошёл %.0f px" % walked)
	_button(JOY_BUTTON_DPAD_LEFT, true)
	var dpad: bool = player._key(KEY_A) and not player._key(KEY_D)
	_button(JOY_BUTTON_DPAD_LEFT, false)
	_axis(JOY_AXIS_LEFT_Y, -0.7)
	var up: bool = player._key(KEY_W)
	_axis(JOY_AXIS_LEFT_Y, -0.5)
	var half: bool = player._key(KEY_W)
	_axis(JOY_AXIS_LEFT_Y, 0.8)
	var down: bool = player._key(KEY_S)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	ok("крестовина влево — A; стик вверх до упора — W, наполовину — нет; вниз — S", dpad and up and not half and down)
	await wait(0.4)
	var grounded: bool = player.on_ground
	var y0: float = player.global_position.y
	_button(JOY_BUTTON_A, true)
	await wait(0.15)
	var rose: float = y0 - player.global_position.y
	_button(JOY_BUTTON_A, false)
	ok("A — прыжок", grounded and rose > 4.0, "поднялся на %.0f px" % rose)
	await wait(0.7)
	_tap(JOY_BUTTON_LEFT_STICK)
	_axis(JOY_AXIS_LEFT_X, -0.9)
	await wait(0.15)
	var running: bool = player._key(KEY_SHIFT)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await wait(0.7)
	var stopped: bool = not player._key(KEY_SHIFT)
	ok("нажал левый стик — бежит (Shift); остановился — бег кончился", running and stopped)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	var lmb: bool = player._mouse_raw(MOUSE_BUTTON_LEFT) and not player._mouse_raw(MOUSE_BUTTON_RIGHT)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.3)
	var shallow: bool = player._mouse_raw(MOUSE_BUTTON_LEFT)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	var rmb: bool = player._mouse_raw(MOUSE_BUTTON_RIGHT)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	ok("правый курок — левая кнопка мыши, левый — правая; курок едва нажат — не в счёт", lmb and not shallow and rmb)
	await wait(0.2)


func _aim_and_dig() -> void:
	var at: Vector2 = player.global_position
	var idle: Vector2 = player._mouse_pos() - at
	var front: bool = idle.is_equal_approx(Vector2(float(player.facing) * GamePad.AIM_FRONT, 0.0))
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	var far: Vector2 = player._mouse_pos() - player.global_position
	_axis(JOY_AXIS_RIGHT_X, 0.4)
	var near: Vector2 = player._mouse_pos() - player.global_position
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	var want_near: float = lerpf(GamePad.AIM_NEAR, GamePad.AIM_FAR, (0.4 - GamePad.DEAD) / (1.0 - GamePad.DEAD))
	ok("прицел — правый стик: отпущен — клетка перед котиком; до упора — край досягаемости; чуть — ближе",
			front and absf(far.x - GamePad.AIM_FAR) < 0.5 and far.length() <= Player.REACH
			and absf(near.x - want_near) < 0.5, "отпущен %s, до упора %s, 0.4 — %s" % [idle, far, near])
	# Земля справа от котика, на уровне его середины: RT со стиком вправо её копает.
	var cell: Vector2i = World.world_to_cell(player.global_position + Vector2(20.0, 0.0))
	World.set_tile(cell.x, cell.y, IDs.T.DIRT)
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await wait(0.25)
	var dig_at: Vector2i = player.dig_cell
	var aimed: bool = dig_at == cell and player.mining_progress > 0.0
	await await_frame()
	var cross: Vector2 = get_viewport().get_canvas_transform() * player._mouse_pos()
	var hud_cross: bool = UI.hud._mouse.distance_to(cross) < 4.0
	var dug: bool = await wait_until(func() -> bool: return World.get_tile_v(cell) == IDs.T.AIR, 4.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	ok("RT со стиком вправо копает землю справа; крестик HUD — там, где прицел", aimed and dug and hud_cross,
			"цель %s, земля %s, крестик %s / %s" % [dig_at, cell, UI.hud._mouse, cross])
	await wait(0.2)


func _assist() -> void:
	var foe: Node = spawn_phantom_at(player.global_position + Vector2(50.0, -6.0))
	if foe == null:
		ok("помощь прицелу: тень появилась", false)
		return
	# Тень стоит: проверяем прицел и удар, а не её бегство от света базы.
	foe.process_mode = Node.PROCESS_MODE_DISABLED
	var from: Vector2 = player.global_position
	var to_foe: Vector2 = (foe as Node2D).global_position
	var cone: bool = GamePad._assist(from, Vector2(1.0, -0.3).normalized()).is_equal_approx(to_foe)
	var away: bool = not GamePad._assist(from, Vector2(0.0, 1.0)).is_finite()
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	_axis(JOY_AXIS_RIGHT_Y, -0.3)
	var no_rt: bool = not player._mouse_pos().is_equal_approx(to_foe)
	var hp0: float = float(foe.get("hp"))
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	var with_rt: bool = player._mouse_pos().is_equal_approx(to_foe)
	await wait(0.2)
	var hit: bool = not is_instance_valid(foe) or float(foe.get("hp")) < hp0
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	_axis(JOY_AXIS_RIGHT_Y, 0.0)
	ok("помощь прицелу: тень в конусе стика — в прицеле, в стороне — нет; без RT — прицел свой",
			cone and away and no_rt)
	ok("RT со стиком в сторону тени — удар попадает", with_rt and hit)
	if is_instance_valid(foe):
		foe.process_mode = Node.PROCESS_MODE_INHERIT
		foe.take_damage(9999.0, player.global_position)
	await wait(0.3)


# ------------------------------------------------------------------ ОКНА

func _windows() -> void:
	UI.panel.close()
	UI.journal.close()
	await wait(0.1)
	_tap(JOY_BUTTON_Y)
	var bag: bool = UI.panel.visible
	var cats: int = UI.panel.cat_list().size()
	var cat0: int = UI.panel.cat
	var x0: float = player.global_position.x
	_button(JOY_BUTTON_DPAD_RIGHT, true)
	await wait(0.25)
	var framed: bool = UI.panel.listed().is_empty() or String(UI.panel.focus.get("kind", "")) == "recipe"
	var stayed: bool = absf(player.global_position.x - x0) < 2.0
	_button(JOY_BUTTON_DPAD_RIGHT, false)
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	var turned: bool = cats < 2 or UI.panel.cat != cat0
	ok("Y — рюкзак; крестовина в рюкзаке ведёт рамку, RB — соседний раздел, а котик стоит",
			bag and framed and turned and stayed, "разделов %d, сдвиг %.1f px" % [cats, player.global_position.x - x0])
	UI.panel.set_cat(cat0)   # раздел рюкзака живёт между сценариями (UI — автозагрузка): вернём
	await _craft_by_pad()
	_button(JOY_BUTTON_B, true)
	var closed: bool = not UI.panel.visible
	var muted: bool = not GamePad.pressed(KEY_Q) and not player._key(KEY_Q)
	_button(JOY_BUTTON_B, false)
	_button(JOY_BUTTON_B, true)
	var pulse: bool = GamePad.pressed(KEY_Q)
	_button(JOY_BUTTON_B, false)
	ok("B закрывает рюкзак и до отпускания импульсом не бьёт; без окна B — импульс", closed and muted and pulse)
	_tap(JOY_BUTTON_Y)
	var reopened: bool = UI.panel.visible
	_button(JOY_BUTTON_X, true)
	var by_x: bool = not UI.panel.visible and not player._key(KEY_E)
	_button(JOY_BUTTON_X, false)
	ok("X закрывает рюкзак, как E, и до отпускания «действием» не становится", reopened and by_x)
	_tap(JOY_BUTTON_BACK)
	var journal: bool = UI.journal.visible
	_tap(JOY_BUTTON_BACK)
	ok("Back — журнал и обратно", journal and not UI.journal.visible)
	var size: int = player.inv.hotbar_size
	player.inv.selected = 0
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	var right: int = player.inv.selected
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	var back: int = player.inv.selected
	_tap(JOY_BUTTON_LEFT_SHOULDER)
	var wrapped: int = player.inv.selected
	player.inv.selected = 0
	ok("RB — ячейка справа, LB — слева, по кругу", right == 1 and back == 0 and wrapped == size - 1,
			"%d, %d, %d из %d" % [right, back, wrapped, size])
	ok("с геймпадом плашки клавиш — его кнопки, вводная подсказка — стик и курки",
			HUD.cap_text("E") == "X" and String(HUD._shown_caps()[0][0][0]) == "СТИК")
	await wait(0.2)


## Крафт без мыши: крестовина выбирает рецепт медного слитка, A делает его; прыжка от A нет.
func _craft_by_pad() -> void:
	var copper: Dictionary = DB.find_recipe_for(IDs.I.COPPER_INGOT)
	player.inv.mark_seen(IDs.I.COPPER_ORE)
	player.inv.add(IDs.I.COPPER_ORE, 2)
	UI.panel._check_cache()
	UI.panel.set_cat(CraftCats.ALL)
	var guard: int = 0
	while UI.panel.picked_recipe() != copper and guard < 120:
		_tap(JOY_BUTTON_DPAD_DOWN)
		guard += 1
	var picked: bool = UI.panel.picked_recipe() == copper
	var ingots: int = player.inv.count_of(IDs.I.COPPER_INGOT)
	var y0: float = player.global_position.y
	_button(JOY_BUTTON_A, true)
	var made: bool = player.inv.count_of(IDs.I.COPPER_INGOT) == ingots + 1
	var no_jump: bool = not player._key(KEY_SPACE)
	await wait(0.15)
	_button(JOY_BUTTON_A, false)
	ok("крафт без мыши: крестовина выбирает рецепт, A делает его, котик от A не прыгает",
			picked and made and no_jump and absf(player.global_position.y - y0) < 2.0,
			"%d шагов, слитков %d → %d" % [guard, ingots, player.inv.count_of(IDs.I.COPPER_INGOT)])
	UI.panel.set_cat(CraftCats.ALL)


func _pause() -> void:
	var pm: PauseMenu = UI.pause
	_tap(JOY_BUTTON_START)
	var opened: bool = pm.visible and pm.continue_button.has_focus()
	pm.show_controls()
	var keys: String = ""
	for row in pm.control_rows:
		keys += (row[0] as Label).text + " | "
	ok("Start — пауза с фокусом на «Продолжить»; «Управление» — таблица геймпада, без колеса и клавиш",
			opened and keys.contains("Левый стик или крестовина") and not keys.contains("мыши")
			and not pm.controls_keys.visible and not pm.controls_wheel.visible
			and pm.controls_lead.text == ControlsHelp.LEAD_PAD and pm.controls_back.has_focus(), keys)
	_tap(JOY_BUTTON_B)
	var items: bool = pm.visible and not pm.controls_box.visible and pm.continue_button.has_focus()
	# Кнопка меню срабатывает на отпускании (как Enter): A отпущена — и прыгать нечем.
	_button(JOY_BUTTON_A, true)
	_button(JOY_BUTTON_A, false)
	var resumed: bool = not pm.visible and not get_tree().paused
	ok("B — назад к пунктам; A на «Продолжить» — играть", items and resumed)
	_tap(JOY_BUTTON_START)
	var again: bool = pm.visible
	_button(JOY_BUTTON_B, true)
	var b_closed: bool = not pm.visible and not get_tree().paused
	var no_pulse: bool = not GamePad.pressed(KEY_Q) and not player._key(KEY_Q)
	_button(JOY_BUTTON_B, false)
	ok("Start — пауза; B на пунктах — играть дальше, импульса от того же нажатия нет", again and b_closed and no_pulse)
	_tap(JOY_BUTTON_START)
	var third: bool = pm.visible
	_tap(JOY_BUTTON_START)
	ok("Start закрывает паузу", third and not pm.visible and not get_tree().paused)


func _focus() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	UI.add_child(box)
	box.add_child(Label.new())
	var hidden: Button = Button.new()
	hidden.visible = false
	box.add_child(hidden)
	var off: Button = Button.new()
	off.disabled = true
	box.add_child(off)
	box.add_child(LineEdit.new())
	var first: Button = Button.new()
	box.add_child(first)
	var focused: bool = GamePad.focus_first(box) and first.has_focus()
	ok("фокус меню — первая доступная кнопка: скрытая, выключенная и поле ввода мимо", focused)
	box.queue_free()
