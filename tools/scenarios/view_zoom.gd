extends ScenarioBase
## Зум камеры (ViewZoom): Ctrl + колесо мыши и + / − — настоящими событиями через
## Input.parse_input_event, как у человека.
##
## Проверяем: старт с DEFAULT (профиль теста пуст); Ctrl + колесо вверх — ближе, вниз —
## дальше, доводка плавная (не скачком), герой остаётся в центре кадра; + и − тоже шагают;
## пределы MIN и MAX держатся; средняя кнопка — сброс; при открытом инвентаре колесо
## зум не трогает (там оно листает); зум уходит в профиль через SAVE_DELAY.
##
## Колесо без Ctrl листает предметы хотбара, как в Minecraft (docs/kids-controls.md): вниз —
## следующая ячейка, вверх — прежняя, по кругу; зум при этом стоит. С настройкой «Колесо
## мыши: зум» — наоборот. При открытом рюкзаке колесо ячейку не меняет.

var vz: ViewZoom = null


func run() -> void:
	clear_input()
	stand_in_corridor()
	await wait(0.4)
	vz = player.view_zoom
	ok("у своего героя есть зум", vz != null and vz.camera == player.camera)
	if vz == null:
		finish()
		return
	ok("старт — зум по умолчанию", is_equal_approx(vz.current, ViewZoom.DEFAULT)
			and is_equal_approx(player.camera.zoom.x, ViewZoom.DEFAULT), "%.2f" % player.camera.zoom.x)

	await _slots()

	# ---- Ctrl + колесо: плавно ближе, герой в центре ------------------------------
	_wheel(MOUSE_BUTTON_WHEEL_UP, true)
	await get_tree().process_frame
	await get_tree().process_frame
	var mid: float = player.camera.zoom.x
	var want: float = ViewZoom.DEFAULT * ViewZoom.STEP
	ok("Ctrl + колесо вверх — цель ближе на шаг", is_equal_approx(vz.target, want), "%.3f" % vz.target)
	ok("зум доводится плавно, не скачком", mid > ViewZoom.DEFAULT and mid < want, "%.3f" % mid)
	await wait(0.5)
	ok("доводка дошла до цели", is_equal_approx(player.camera.zoom.x, want), "%.3f" % player.camera.zoom.x)
	player.camera.reset_smoothing()
	await get_tree().process_frame
	var center: Vector2 = get_viewport().get_canvas_transform().affine_inverse() \
			* (get_viewport().get_visible_rect().size * 0.5)
	ok("герой в центре кадра", center.distance_to(player.global_position) < 24.0,
			"%.1f px" % center.distance_to(player.global_position))

	_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	await wait(0.5)
	ok("Ctrl + колесо вниз — дальше", is_equal_approx(vz.current, ViewZoom.DEFAULT / ViewZoom.STEP),
			"%.3f" % vz.current)

	# ---- Клавиши и пределы ---------------------------------------------------------
	_key(KEY_EQUAL)
	await wait(0.5)
	ok("+ — ближе", is_equal_approx(vz.current, ViewZoom.DEFAULT), "%.3f" % vz.current)
	_key(KEY_MINUS)
	await wait(0.5)
	ok("− — дальше", is_equal_approx(vz.current, ViewZoom.DEFAULT / ViewZoom.STEP), "%.3f" % vz.current)
	for i in 12:
		_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	await wait(0.6)
	ok("дальше MIN не уходит", is_equal_approx(vz.current, ViewZoom.MIN), "%.3f" % vz.current)
	for i in 12:
		_key(KEY_KP_ADD)
	await wait(0.6)
	ok("ближе MAX не уходит", is_equal_approx(vz.current, ViewZoom.MAX), "%.3f" % vz.current)
	_wheel(MOUSE_BUTTON_MIDDLE)
	await wait(0.6)
	ok("средняя кнопка — сброс", is_equal_approx(vz.current, ViewZoom.DEFAULT), "%.3f" % vz.current)

	# ---- Инвентарь открыт — колесо не зумит ------------------------------------------
	UI.toggle_inventory()
	await wait(0.2)
	var slot_open: int = player.inv.selected
	_wheel(MOUSE_BUTTON_WHEEL_UP, true)
	_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	_key(KEY_EQUAL)
	await wait(0.3)
	ok("при открытом инвентаре зум стоит", UI.blocking() and is_equal_approx(vz.target, ViewZoom.DEFAULT),
			"%.3f" % vz.target)
	ok("при открытом инвентаре колесо ячейку не меняет", player.inv.selected == slot_open, "%d" % player.inv.selected)
	UI.toggle_inventory()
	await wait(0.2)

	# ---- Профиль ------------------------------------------------------------------
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	await wait(ViewZoom.SAVE_DELAY * 0.5)
	ok("до SAVE_DELAY в профиль не пишется", Profile.read_zoom() != vz.target, "%.3f" % Profile.read_zoom())
	await wait(ViewZoom.SAVE_DELAY + 0.3)
	ok("зум ушёл в профиль", is_equal_approx(Profile.read_zoom(), vz.target), "%.3f" % Profile.read_zoom())

	# Следующие сценарии процесса — с зумом по умолчанию.
	vz.set_now(ViewZoom.DEFAULT)
	await _portrait_framing()
	vz.set_now(ViewZoom.DEFAULT)
	Profile.write_zoom(ViewZoom.DEFAULT)
	finish()


func _portrait_framing() -> void:
	var window := get_window()
	var base := window.content_scale_size
	var aspect := window.content_scale_aspect
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	var was_enabled: bool = tc.enabled
	tc.set_enabled(true)
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_size = Vector2i(720, 1280)
	await get_tree().process_frame
	for zoom in [ViewZoom.DEFAULT, ViewZoom.MAX]:
		vz.set_now(zoom)
		player.camera.reset_smoothing()
		player.camera.force_update_scroll()
		var canvas := get_viewport().get_visible_rect().size
		var hero := player.get_global_transform_with_canvas().origin
		ok("портрет: герой на 40 %% высоты при зуме %.1f" % zoom,
				canvas.y > canvas.x and absf(hero.y / canvas.y - 0.4) < 0.015,
				"y %.1f из %.1f" % [hero.y, canvas.y])
	window.content_scale_size = base
	window.content_scale_aspect = aspect
	await get_tree().process_frame
	await get_tree().process_frame
	ok("поворот в ландшафт возвращает камеру к герою", vz.position.is_zero_approx())
	tc.set_enabled(was_enabled)


## Колесо без Ctrl — предметы хотбара: вниз — следующая ячейка, вверх — прежняя, по кругу.
func _slots() -> void:
	var n: int = player.inv.hotbar_size
	player.inv.selected = 0
	_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await wait(0.1)
	ok("колесо вниз — следующая ячейка хотбара, зум стоит", player.inv.selected == 1
			and is_equal_approx(vz.target, ViewZoom.DEFAULT), "ячейка %d, зум %.2f" % [player.inv.selected, vz.target])
	_wheel(MOUSE_BUTTON_WHEEL_UP)
	_wheel(MOUSE_BUTTON_WHEEL_UP)
	await wait(0.1)
	ok("колесо вверх с первой ячейки — последняя: по кругу", player.inv.selected == n - 1, "%d из %d" % [player.inv.selected, n])
	_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await wait(0.1)
	ok("и обратно на первую", player.inv.selected == 0, "%d" % player.inv.selected)
	# Трекпад крутит долями щелчка: ячейка меняется, когда набрался целый.
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, false, 0.4)
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, false, 0.4)
	await wait(0.1)
	var part: int = player.inv.selected
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, false, 0.4)
	await wait(0.1)
	ok("прокрутка долями (трекпад): ячейка меняется на целом шаге", part == 0 and player.inv.selected == 1,
			"%d → %d" % [part, player.inv.selected])
	vz._slot_acc = 0.0
	# Настройка «Колесо мыши: зум» — как было раньше: колесо — зум, Ctrl + колесо — предметы.
	vz.wheel_zoom = true
	player.inv.selected = 0
	_wheel(MOUSE_BUTTON_WHEEL_UP)
	await wait(0.5)
	var zoomed: bool = is_equal_approx(vz.target, ViewZoom.DEFAULT * ViewZoom.STEP) and player.inv.selected == 0
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	await wait(0.1)
	ok("настройка «Колесо мыши: зум»: колесо — зум, Ctrl + колесо — предметы", zoomed and player.inv.selected == 1,
			"зум %.2f, ячейка %d" % [vz.target, player.inv.selected])
	vz.wheel_zoom = false
	player.inv.selected = 0
	vz.set_now(ViewZoom.DEFAULT)
	await wait(0.1)


func _wheel(button: int, ctrl: bool = false, factor: float = 1.0) -> void:
	for pressed in [true, false]:
		var e: InputEventMouseButton = InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.factor = factor
		e.ctrl_pressed = ctrl
		e.position = get_viewport().get_visible_rect().size * 0.5
		Input.parse_input_event(e)


func _key(code: int) -> void:
	for pressed in [true, false]:
		var e: InputEventKey = InputEventKey.new()
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
