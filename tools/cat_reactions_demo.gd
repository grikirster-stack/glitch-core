extends SceneTree
## Котик на лугу. Клавиши 1–5 или нажатие на подпись, Esc — выйти.
## godot --path . --script res://tools/cat_reactions_demo.gd -- --seed=31337
## --movie — по две секунды на каждую реакцию, затем выход.
## --pose=1 --out=res://.tools/test.png — кадр за экраном, запуск без --headless.

const ZOOM := 8.0
const HOLD := 2.0
var _movie := false
var _out := ""
var _pose := 1
var _hero
var _bar: Actions


class Actions extends Control:
	signal picked(number: int)
	const NAMES := ["Импульс Q", "Из воды", "Звёздочки", "Песенка", "Улов"]
	const TINT := [Color("#80F0DC"), Color("#91D8FF"), Color("#FFDB70"), Color("#E6B4FF"), Color("#FFB99A")]
	const INK := Color("#17213B")
	var active := 0

	func _button(i: int) -> Rect2:
		var w := minf(204.0, floorf((size.x - 72.0) / 5.0))
		var left := floorf((size.x - 5.0 * w - 40.0) * 0.5)
		return Rect2(left + i * (w + 10.0), size.y - (96.0 if i + 1 == active else 90.0), w, 56.0)

	func _draw() -> void:
		var font := get_theme_default_font()
		for i in NAMES.size():
			var b := _button(i)
			var on := i + 1 == active
			var key := Rect2(b.position + Vector2(10, 10), Vector2(36, 36))
			draw_rect(Rect2(b.position + Vector2(0, 5), b.size), Color("#10152C"))
			draw_rect(b, TINT[i] if on else Color("#25314C"))
			draw_rect(b, INK, false, 3.0)
			draw_rect(key, INK if on else TINT[i])
			draw_string(font, key.position + Vector2(0, 26), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER,
					key.size.x, 23, TINT[i] if on else INK)
			draw_string(font, b.position + Vector2(50, 36), NAMES[i], HORIZONTAL_ALIGNMENT_CENTER,
					b.size.x - 57.0, 22, INK if on else Color("#FFF6DD"))

	func _input(event: InputEvent) -> void:
		if event is InputEventKey:
			get_viewport().set_input_as_handled()
			if not event.pressed or event.echo:
				return
			if event.keycode == KEY_ESCAPE:
				get_tree().quit()
			elif event.keycode >= KEY_1 and event.keycode <= KEY_5:
				picked.emit(event.keycode - KEY_1 + 1)
			elif event.physical_keycode == KEY_Q:
				picked.emit(1)
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			get_viewport().set_input_as_handled()
			for i in NAMES.size():
				if _button(i).has_point(event.position):
					picked.emit(i + 1)
					return


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--movie":
			_movie = true
		elif arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--pose="):
			_pose = int(arg.trim_prefix("--pose="))
	if _out != "" and DisplayServer.get_name() != "headless":
		root.set_flag(Window.FLAG_NO_FOCUS, true)
		root.position = Vector2i(-10000, -10000)
	_start.call_deferred()


func _fail(reason: String) -> void:
	push_error("cat_reactions_demo: " + reason)
	quit(1)


func _start() -> void:
	var env: GDScript = load("res://scripts/core/test_env.gd")
	if not env.call("active"):
		_fail("нет изоляции TestEnv")
		return
	var headless := DisplayServer.get_name() == "headless"
	if _out != "" and (headless or _movie):
		_fail("для снимка запусти без --headless и --movie")
		return
	if _pose < 1 or _pose > Actions.NAMES.size():
		_fail("--pose от 1 до 5")
		return
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_hero = scene.get("player")
	_hero.invuln = 1.0e9
	_hero.view_zoom.skip_intro()
	_hero.view_zoom.set_process_unhandled_input(false)
	# Цифры не переключают хотбар, нажатие на подпись не копает землю.
	var keys := {}
	for key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_Q, KEY_E, KEY_A, KEY_D, KEY_W,
			KEY_S, KEY_SPACE, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
		keys[key] = false
	_hero.test_input = {"keys": keys, "mouse_buttons": {MOUSE_BUTTON_LEFT: false, MOUSE_BUTTON_RIGHT: false}}
	root.get_node("Game").set("time_of_day", 0.43)
	var ui := root.get_node("UI")
	ui.get("hud").call("set_shown", false)   # метка в мире живёт вне слоя UI
	ui.set("visible", false)
	_place(root.get_node("World"))
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	_bar = Actions.new()
	layer.add_child(_bar)
	_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bar.set_process_input(false)
	_bar.picked.connect(_play)
	for frame in 6:
		await physics_frame
	if _hero.dead or not _hero.on_ground or _hero.in_water() or _hero.transformed() \
			or _hero.riding >= 0 or _hero.ride_gear() != 0 or _hero.sleeping or _hero.tired():
		_fail("котик не встал на лугу")
		return
	if _movie:
		for i in Actions.NAMES.size():
			_play(i + 1)
			await create_timer(HOLD).timeout
	elif _out != "" or headless:
		_play(_pose)
		await create_timer(0.17).timeout
		if _out != "":
			await RenderingServer.frame_post_draw
			var path := ProjectSettings.globalize_path(_out)
			var err := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
			if err == OK:
				err = root.get_texture().get_image().save_png(path)
			if err != OK:
				_fail("не записан кадр %s (%s)" % [path, error_string(err)])
				return
	else:
		_bar.set_process_input(true)
		return
	print("cat_reactions_demo: OK")
	quit(0)


## Открытое место в настоящем мире, поодаль от дерева с домом.
func _place(world) -> void:
	var tile: int = world.TILE
	var x0: int = world.beacon_cell.x
	var at: Vector2 = world.spawn_point
	for distance in range(48, 200):
		var x := x0 - distance
		if x < 6:
			break
		var row: int = world.surface[x]
		if not _clear(world, x, row):
			continue
		at = Vector2((x + 0.5) * tile, row * tile - 11.0)
		break
	for plant in world.plants:
		if is_instance_valid(plant) and absf(plant.global_position.x - at.x) < 4.0 * tile:
			plant.visible = false
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_hero.look = 8785   # Зелёнчик из шортсов
	_hero.facing = 1
	var cam: Camera2D = _hero.camera
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2.ONE * ZOOM
	cam.position = Vector2(0, -7)
	cam.reset_smoothing()


func _clear(world, x: int, row: int) -> bool:
	for col in range(x - 3, x + 4):
		if world.get_tile(col, row) != IDs.T.GRASS:
			return false
		for y in range(row - 4, row):
			if world.get_tile(col, y) != IDs.T.AIR:
				return false
	return true


func _play(number: int) -> void:
	_bar.active = number
	_bar.queue_redraw()
	_hero.reactions.reset()
	var sfx := root.get_node("Sfx")
	match number:
		1:
			_hero.emp_cd = 0.0
			_hero._empulse()
		2:
			_hero.reactions.soak()
			sfx.call("play", "bird_splash", -5.0)
		3:
			_hero.reactions.dizzy()
			sfx.call("play", "hit", -10.0, 1.15)
		4:
			_hero.reactions.sing()
			sfx.call("play", "cat_meow", -4.0, 1.12)
		5:
			_hero.reactions.catch_fish()
			sfx.call("play", "knock_purr", -3.0)
	_hero.queue_redraw()
