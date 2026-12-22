extends ScenarioBase
## Телефон: кнопка E достаётся той постройке, про которую говорят плашка и рамка. Без пальцев
## прицел стоял на курсоре, эмулированном из последнего касания (в том числе по джойстику), а под
## нажатой E — в точке экрана, где палец последний раз трогал мир. Копнул, подошёл к хозяйству —
## плашка звала ближний рычаг, а щёлкал соседний.
##  * тронул мир, подошёл джойстиком к двум рычагам — цель без пальцев и под E одна, ближний;
##  * точка касания осталась в мире, а не поехала по экрану за героем;
##  * тапнул по соседнему рычагу — E снова его, хотя другой ближе;
##  * настоящая мышь забирает прицел себе, касание экрана возвращает его пальцу.
## Касания идут настоящим путём — Input.parse_input_event, вместе с эмуляцией мыши.

const NEAR_DX: int = 1     ## ближний рычаг — от места героя, клеток
const SIDE_DX: int = -2    ## соседний — с другой стороны, тоже в радиусе E
const WALK: int = 8        ## сколько клеток до места, где палец трогал мир

var tc: TouchControls = null
var _row: int = 0
var _bx: int = 0


func run() -> void:
	clear_input()
	tc = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("есть сенсорное управление", false)
		finish()
		return
	var build0: bool = tc.build_mode
	var time0: float = Game.time_of_day
	var invuln0: float = player.invuln
	var smooth0: bool = player.camera.position_smoothing_enabled
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	player.camera.position_smoothing_enabled = false
	tc.set_enabled(true)
	tc.build_mode = false
	_row = stand_in_corridor(2) - 1
	_bx = World.beacon_cell.x + 14
	select_empty_slot()
	var near: MachineBase = put_machine("Lever", Vector2i(_bx + NEAR_DX, _row), 0)
	var side: MachineBase = put_machine("Lever", Vector2i(_bx + SIDE_DX, _row), 0)
	ok("два рычага встали", near != null and side != null)
	if near != null and side != null:
		await _walk_up(near, side)
		await _tap_lever(near, side)
		await _real_mouse_takes()
	tc.build_mode = build0
	tc.set_enabled(false)
	player.camera.position_smoothing_enabled = smooth0
	player.invuln = invuln0
	Game.time_of_day = time0
	finish()


func _stand(dx: int) -> void:
	player.global_position = Vector2(float((_bx + dx) * World.TILE) + 8.0, float((_row + 1) * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	player.camera.reset_smoothing()
	player.camera.force_update_scroll()


func _screen(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = index
	e.position = get_viewport().get_final_transform() * pos
	e.pressed = pressed
	Input.parse_input_event(e)


func _tap(pos: Vector2) -> void:
	_touch(0, pos, true)
	await wait(0.1)
	_touch(0, pos, false)
	await wait(0.2)


func _target() -> Vector2i:
	return player.interact_target().get("cell", Vector2i(-1, -1))


## Нажать кнопку E пальцем и вернуть цель, какой она была под нажатой кнопкой.
func _press_e() -> Vector2i:
	_touch(0, tc.btn_center["e"], true)
	await wait(0.15)
	var held: Vector2i = _target()
	_touch(0, tc.btn_center["e"], false)
	await wait(0.2)
	return held


## Палец тронул пустую клетку сбоку от героя, герой ушёл к рычагам: на экране та же точка лежит
## уже на соседнем рычаге.
func _walk_up(near: MachineBase, side: MachineBase) -> void:
	_stand(-WALK)
	await wait(0.4)
	var spot: Vector2 = World.cell_to_world(Vector2i(_bx - WALK + SIDE_DX, _row))
	var finger: Vector2 = _screen(spot)
	ok("палец ложится на мир, а не на кнопку", tc.control_at(finger) == "", tc.control_at(finger))
	await _tap(finger)
	_stand(0)
	await wait(0.3)
	# Дошёл джойстиком: последним палец трогал его, а не мир.
	await _tap(tc.stick_center)
	var under: Vector2i = World.world_to_cell(tc.world_point(finger))
	ok("на экране та точка теперь на соседнем рычаге", under == side.cell, "%s, рычаг %s" % [str(under), str(side.cell)])
	var plate: Vector2i = _target()
	ok("подошёл — плашка про ближний рычаг", plate == near.cell, "%s, ближний %s" % [str(plate), str(near.cell)])
	var at: Vector2 = player.touch_input.get("mouse", Vector2.INF)
	ok("прицел остался в мире, где палец его тронул", at.distance_to(spot) < 6.0, "%s, палец был на %s" % [str(at), str(spot)])
	var near0: bool = near.get("on")
	var side0: bool = side.get("on")
	var held: Vector2i = await _press_e()
	ok("нажал E — цель та же, что звала плашка", held == plate, "плашка %s, под E %s" % [str(plate), str(held)])
	ok("щёлкнул ближний рычаг, соседний — нет", bool(near.get("on")) != near0 and bool(side.get("on")) == side0,
			"ближний %s → %s, соседний %s → %s" % [near0, near.get("on"), side0, side.get("on")])
	ok("отпустил E — цель не прыгнула", _target() == plate, str(_target()))


## Показал пальцем на соседний рычаг — он и остаётся целью, хотя другой ближе.
func _tap_lever(near: MachineBase, side: MachineBase) -> void:
	var side0: bool = side.get("on")
	var near0: bool = near.get("on")
	await _tap(_screen(side.global_position))
	ok("тап по соседнему рычагу щёлкнул его", bool(side.get("on")) != side0)
	ok("плашка — про него", _target() == side.cell, str(_target()))
	var held: Vector2i = await _press_e()
	ok("E — снова он, ближний не тронут", held == side.cell and bool(side.get("on")) == side0
			and bool(near.get("on")) == near0, "под E %s" % str(held))


## Планшет с мышью: мышь двинули — прицел её; коснулись экрана — снова пальца.
func _real_mouse_takes() -> void:
	ok("без мыши прицел держит палец", player.touch_input.has("mouse"))
	var e: InputEventMouseMotion = InputEventMouseMotion.new()
	e.position = get_viewport().get_final_transform() * _screen(player.global_position + Vector2(0.0, -40.0))
	e.relative = Vector2(3.0, 0.0)
	Input.parse_input_event(e)
	# Прицел на тапнутом рычаге мышь не снимает (_use_aim) — отходим от него.
	_stand(-WALK)
	await wait(0.2)
	ok("двинули настоящую мышь — прицел у курсора", not player.touch_input.has("mouse"),
			str(player.touch_input.get("mouse")))
	await _tap(tc.stick_center)
	ok("коснулись экрана — прицел снова у пальца", player.touch_input.has("mouse"))
