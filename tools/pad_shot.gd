extends SceneTree
## Кадры геймпада (docs/adr/0032-gamepad.md): начало забега с геймпадом — вводная подсказка
## кнопками, правый стик целится в землю вверху справа (крестик и рамка копки) →
## docs/img/shots/gamepad.png; пауза → «Управление» с таблицей геймпада →
## docs/img/shots/gamepad_controls.png; рюкзак, крестовина выбрала рецепт (крафт без мыши, #1422) →
## docs/img/shots/craft_keys.png; сундук: стопка взята кнопкой A и несётся рамкой к ячейке рюкзака
## (§ 2.10) → docs/img/shots/pad_cells.png. Геймпад не нужен: стик и кнопки — события
## Input.parse_input_event, как в сценарии game_pad.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/pad_shot.gd -- --seed=31337
##
## Классы с автозагрузками (GamePad, PauseMenu) в --script не компилируются заранее — через load.

const HARD_LIMIT: float = 120.0
const GAME_SHOT: String = "res://docs/img/shots/gamepad.png"
const PAGE_SHOT: String = "res://docs/img/shots/gamepad_controls.png"
const CRAFT_SHOT: String = "res://docs/img/shots/craft_keys.png"
const CELLS_SHOT: String = "res://docs/img/shots/pad_cells.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("pad_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("pad_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var world: Node = root.get_node("World")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.42)
	game.set("scenario_mode", true)
	# Камера в начале забега 4 с подъезжает к котику (ViewZoom, INTRO_HOLD + INTRO_TIME), и
	# вводной подсказки в это время нет: ждём подъезд, подсказка ещё горит (до 22 с игры).
	await _frames(300)
	var player: Node2D = current_scene.get("player") as Node2D
	if player == null:
		push_error("pad_shot: героя нет")
		quit(1)
		return
	# Земля вверху справа: правый стик показывает на неё — рамка копки и крестик.
	var target: Vector2i = world.call("world_to_cell", player.global_position + Vector2(44.0, -22.0))
	world.call("set_tile", target.x, target.y, IDs.T.DIRT)
	_axis(JOY_AXIS_RIGHT_X, 0.82)
	_axis(JOY_AXIS_RIGHT_Y, -0.42)
	await _frames(20)
	if not await _save(GAME_SHOT):
		return
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	_axis(JOY_AXIS_RIGHT_Y, 0.0)
	var pause: Node = ui.get("pause")
	pause.call("open")
	pause.call("show_controls")
	await _frames(10)
	if not await _save(PAGE_SHOT):
		return
	pause.call("close")
	await _frames(5)
	# Крафт без мыши (#1422): рюкзак кнопкой Y, крестовина вниз — выбран рецепт, рядом его подсказка.
	_button(JOY_BUTTON_Y)
	await _frames(5)
	for i in 3:
		_button(JOY_BUTTON_DPAD_DOWN)
	await _frames(10)
	if not await _save(CRAFT_SHOT):
		return
	ui.get("panel").call("close")
	await _frames(3)
	# Рюкзак и сундук без мыши (§ 2.10): сундук рядом; ← — рамка на первой ячейке сундука, A — стопка
	# угля в лапе, ↓ — к ячейке рюкзака: стопка у рамки, строка под окном — что делают кнопки.
	var cell: Vector2i = world.call("world_to_cell", player.global_position) + Vector2i(2, 0)
	world.call("set_tile", cell.x, cell.y, IDs.T.AIR)
	if not load("res://scripts/machines/machine_base.gd").call("place_machine", "Chest", cell):
		push_error("pad_shot: сундук не встал")
		quit(1)
		return
	var chest: Node = world.get("machines")[cell]
	var stack: GDScript = load("res://scripts/core/item_stack.gd")
	var slots: Array = chest.get("slots")
	slots[0] = stack.new(IDs.I.COAL, 20)
	slots[1] = stack.new(IDs.I.COPPER_INGOT, 6)
	slots[2] = stack.new(IDs.I.GLASS, 3)
	ui.call("open_chest", chest)
	await _frames(5)
	_button(JOY_BUTTON_DPAD_LEFT)
	_button(JOY_BUTTON_A)
	for i in 5:
		_button(JOY_BUTTON_DPAD_DOWN)
	await _frames(10)
	if not await _save(CELLS_SHOT):
		return
	ui.get("panel").call("close")
	load("res://scripts/core/game_pad.gd").call("reset")
	quit(0)


## Нажать и отпустить кнопку геймпада 0.
func _button(button: int) -> void:
	for down in [true, false]:
		var ev: InputEventJoypadButton = InputEventJoypadButton.new()
		ev.device = 0
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


func _axis(axis: int, value: float) -> void:
	var ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	ev.device = 0
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _save(path: String) -> bool:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_error("pad_shot: пустой кадр")
		quit(1)
		return false
	var err: int = img.save_png(ProjectSettings.globalize_path(path))
	print("pad_shot: кадр %dx%d → %s (код %d)" % [img.get_width(), img.get_height(), path, err])
	if err != OK:
		quit(1)
		return false
	return true


func _frames(n: int) -> void:
	for i in n:
		await process_frame
