extends ScenarioBase
## Телефон: слой кнопок не рисуется заново на каждом движении пальца. Каждый круг и дуга — свой
## буфер в видеопамяти, и пока ребёнок шёл или копал, кадр на слабой графике удваивался.
##  * джойстик ходит под пальцем — кнопки не перерисованы, ручка стоит точно под ним;
##  * палец на мире — кнопки не перерисованы;
##  * нажали кнопку и отпустили — вид сменился, слой перерисован.
## Касания идут настоящим путём — Input.parse_input_event.

const FRAMES: int = 40

var tc: TouchControls = null


func run() -> void:
	clear_input()
	tc = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("есть сенсорное управление", false)
		finish()
		return
	var invuln0: float = player.invuln
	var build0: bool = tc.build_mode
	player.invuln = 1.0e9
	stand_in_corridor(2)
	select_empty_slot()
	tc.set_enabled(true)
	tc.build_mode = false
	await _frames(20)
	await _stick()
	await _world()
	await _button()
	tc.build_mode = build0
	tc.set_enabled(false)
	player.invuln = invuln0
	finish()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _touch(pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = get_viewport().get_final_transform() * pos
	e.pressed = pressed
	Input.parse_input_event(e)


func _stick() -> void:
	_touch(tc.stick_center, true)
	await _frames(3)
	var before: int = tc.pad_paints
	var seen: Dictionary[Vector2, bool] = {}
	var worst: float = 0.0
	for i in FRAMES:
		var e := InputEventScreenDrag.new()
		e.index = 0
		e.position = get_viewport().get_final_transform() * (tc.stick_center
				+ Vector2(sin(float(i) * 0.5) * 0.2, 0.1) * tc.stick_radius)
		Input.parse_input_event(e)
		await _frames(2)
		seen[tc.stick_vec] = true
		var place: Vector2 = tc.stick_center + tc.stick_vec * (tc.stick_radius
				- TouchControls.KNOB_R * tc.stick_radius / TouchControls.STICK_R * 0.5)
		worst = maxf(worst, tc._knob.position.distance_to(place))
	ok("джойстик ходит — кнопки не рисуются заново", seen.size() > 5 and tc.pad_paints - before <= 1,
			"положений %d, перерисовок %d" % [seen.size(), tc.pad_paints - before])
	ok("ручка стоит под пальцем", worst < 0.6, "наибольший промах %.2f px" % worst)
	_touch(tc.stick_center, false)
	await _frames(3)


func _world() -> void:
	# Точка мира, свободная от кнопок и джойстика: палец лёг и держится.
	tc._world_finger = 7
	await _frames(3)
	var before: int = tc.pad_paints
	await _frames(FRAMES)
	ok("палец на мире — кнопки не рисуются заново", tc.pad_paints - before <= 1,
			"перерисовок %d" % (tc.pad_paints - before))
	tc._world_finger = -1
	await _frames(3)


func _button() -> void:
	var before: int = tc.pad_paints
	_touch(tc.btn_center["jump"], true)
	await _frames(4)
	var pressed: int = tc.pad_paints - before
	_touch(tc.btn_center["jump"], false)
	await _frames(20)
	ok("нажатая и отпущенная кнопка меняет вид", pressed >= 1 and tc.pad_paints - before > pressed,
			"после нажатия %d, после отпускания %d" % [pressed, tc.pad_paints - before])
