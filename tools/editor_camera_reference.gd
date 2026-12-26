extends SceneTree
## Камера мастерской (ADR-037). Ввод и координаты считает MapEditor. Без героя
## редактор сам закрылся бы в _sync, а размер экрана здесь задаёт сценарий.

const OUTPUT := "res://engine/target/editor_camera.bin"
const SEEDS := [31337, 4242, 12345]
const SIZES := [Vector2(1280, 720), Vector2(1920, 864), Vector2(864, 1920)]
const EDITOR := """extends "res://scripts/world/map_editor.gd"
var frame_size: Vector2
func _sync() -> void:
	pass
func view_size() -> Vector2:
	return frame_size
"""

var _game: Node
var _ed: Node2D
var _script := GDScript.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_game = root.get_node("Game")
	_game.creative = true
	_script.source_code = EDITOR
	if _script.reload() != OK or root.get_node("UI").blocking():
		printerr("Редактор не готов к вводу")
		quit(1)
		return
	var cases: Array = []
	var rng := RandomNumberGenerator.new()
	for seed_value in SEEDS:
		rng.seed = seed_value
		for i in SIZES.size():
			var home := Vector2(rng.randf_range(4200, 6100), rng.randf_range(1300, 1500))
			var size: Vector2 = SIZES[i]
			var at := Vector2(rng.randf_range(8, size.x - 8), rng.randf_range(8, size.y - 8))
			var ops := _actions(home, size, SIZES[(i + 1) % SIZES.size()], at)
			# В первый раз останавливаются только идущие часы. Из файла берётся и неполный вид.
			for start in [[0, {}], [3, {}], [0, {"x": 874.25, "zoom": 2.125}],
					[1, {"x": -50.0, "y": 3600.0, "zoom": 0.01}], [2, {"y": 2879.5, "zoom": 12.0}]]:
				cases.append(_case(seed_value, home, size, start[0], start[1], ops, at))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(cases))
	var ok := file.get_error() == OK
	file.close()
	print("Камера редактора — %d случаев в %s" % [cases.size(), OUTPUT])
	quit(0 if ok else 1)


func _actions(home: Vector2, size: Vector2, other: Vector2, at: Vector2) -> Array:
	var mid := size * 0.5
	var a := mid - Vector2(60, 10)
	var b := mid + Vector2(60, 10)
	var far := mid - Vector2(190, 31)
	var ops := [
		["open"], _tick(0.1, Vector2.RIGHT), _tick(0.1, Vector2(-1, 1), true),
		_tick(0.2, Vector2.UP, true, true), _tick(0.2, Vector2.UP),
		["zoom", 2.5, at], _tick(0.016), _tick(0.033, Vector2.RIGHT, false, true),
		["zoom", -1.25, mid], _tick(0.012), _tick(0.05, Vector2(1, -1), true),
		["zoom", 40.0], _tick(0.03), ["jump", home], _tick(0.02), _tick(1.0),
		["zoom", -40.0, at], _tick(0.01), ["size", other], _tick(0.02),
		["restore"], ["size", size], ["jump", home], ["zoom", 3.75, at],
	]
	# Доводка до точного совпадения с целью.
	for i in 36:
		ops.append(_tick(1.0 / 60.0))
	ops.append_array([
		["jump", home], ["zoom", 4.0, at], _tick(0.01), ["drag", Vector2(91.5, -46.25)],
		_tick(0.02), ["zoom", -2.0], ["pan", Vector2(-2.75, 1.125)], _tick(0.03),
		["zoom", 1.0], ["pinch", a, b], ["move", far, b], ["move", far, far + Vector2.ONE],
		["move", a, far + Vector2.ONE], ["lift"], _tick(0.016),
		["pinch", mid, mid], ["move", mid, b], ["lift"], ["restore"],
		["jump", Vector2(-500, 5000)], _tick(0.5, Vector2(-1, 1), true),
		["jump", Vector2(12000, -40)], _tick(0.25, Vector2(1, -1)),
		["zoom", -90.0], _tick(1.0), _tick(8.0, Vector2(-1, 1), true), ["restore"],
	])
	return ops


func _tick(dt: float, dir := Vector2.ZERO, fast := false, ctrl := false) -> Array:
	return ["tick", dt, dir, fast, ctrl]


func _case(seed_value: int, home: Vector2, size: Vector2, clock: int, saved: Dictionary,
		ops: Array, screen: Vector2) -> Dictionary:
	_game.set_clock(clock)
	_game.editor_state = saved.duplicate()
	_ed = _script.new()
	_ed.frame_size = size
	root.add_child(_ed)
	_ed.active = true
	var steps: Array = []
	for op: Array in ops:
		_apply(op, home)
		var point: Vector2 = _ed.screen_to_world(screen)
		steps.append({"op": op, "center": _ed.cam_pos, "zoom": _ed.zoom, "target": _ed.zoom_target,
				"size": _ed.view_size(), "clock": _game.clock_mode, "rect": _ed.view_rect(),
				"screen": screen, "world": point, "back": _ed.world_to_screen(point)})
	_ed.active = false
	_ed.free()
	return {"seed": seed_value, "home": home, "size": size, "saved": saved, "clock": clock, "steps": steps}


func _apply(op: Array, home: Vector2) -> void:
	match op[0]:
		"open", "restore":
			if op[0] == "restore":
				_game.editor_state = _ed.state()
			_ed._restore(home)
			_ed._apply_camera()
		"tick":
			var dir: Vector2 = op[2]
			_ed.test_input = {"keys": {KEY_A: dir.x < 0, KEY_D: dir.x > 0, KEY_UP: dir.y < 0,
					KEY_DOWN: dir.y > 0, KEY_SHIFT: op[3], KEY_CTRL: op[4]}}
			_ed._process(op[1])
		"zoom":
			if op.size() == 3:
				_ed.zoom_by(op[1], op[2])
			else:
				_ed.zoom_by(op[1])
		"jump":
			_ed.jump_to(op[1])
		"size":
			_ed.frame_size = op[1]
		"drag":
			var button := InputEventMouseButton.new()
			button.button_index = MOUSE_BUTTON_MIDDLE
			button.position = Vector2(350, 240)
			button.pressed = true
			_ed._input(button)
			var motion := InputEventMouseMotion.new()
			motion.relative = op[1]
			motion.position = button.position + motion.relative
			_ed._input(motion)
			button.position = motion.position
			button.pressed = false
			_ed._input(button)
		"pan":
			var pan := InputEventPanGesture.new()
			pan.delta = op[1]
			_ed._input(pan)
		"pinch", "lift":
			for i in 2:
				var touch := InputEventScreenTouch.new()
				touch.index = i
				touch.pressed = op[0] == "pinch"
				touch.position = op[i + 1] if touch.pressed else _ed._fingers[i]["pos"]
				_ed._input(touch)
		"move":
			# Каждому шагу соответствует одно событие сдвига одного из пальцев.
			for i in 2:
				if op[i + 1] != _ed._fingers[i]["pos"]:
					var drag := InputEventScreenDrag.new()
					drag.index = i
					drag.position = op[i + 1]
					_ed._input(drag)
