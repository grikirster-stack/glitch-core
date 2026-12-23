extends SceneTree
## Кадры экрана (docs/logic.md, «Экран»): табло 10×3 ночью — docs/img/shots/screen_board.png;
## окно — docs/img/shots/screen_panel.png. С параметром --all — ещё окно в точках, на телефоне
## лёжа и стоя (в .work/shots, посмотреть глазами).
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/screen_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/screen_board.png"
const OUT_PANEL: String = "res://docs/img/shots/screen_panel.png"
const HARD_LIMIT: float = 60.0
const LINES: Array[String] = ["ПРИВЕТ МИР", "HELLO 2027"]
const LINE_COLORS: Array = [[3, 3, 3, 3, 3, 3, 3, 6, 6, 6], [2, 2, 2, 2, 2, 2, 5, 5, 5, 5]]
## Рисунки 8×8: котик, сердечко, рыбка, гриб, звезда — строки точек и цвет.
const PICS: Array = [
	[[0x81, 0xC3, 0xFF, 0xDB, 0xFF, 0xE7, 0x7E, 0x3C], 3], [[0x66, 0xFF, 0xFF, 0xFF, 0x7E, 0x3C, 0x18, 0], 1],
	[[0, 0x39, 0x7B, 0xDF, 0xFF, 0x7B, 0x39, 0], 6], [[0x3C, 0x7E, 0xDB, 0xFF, 0x18, 0x18, 0x3C, 0], 5],
	[[0x18, 0x18, 0xFF, 0x7E, 0x3C, 0x7E, 0x66, 0], 7],
]

var _elapsed: float = 0.0
var world: Node = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("screen_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("screen_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("scenario_mode", true)
	await _frames(30)
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer":
			n.visible = false
	var o: Vector2i = Vector2i(world.W / 2 - 60, 14)
	for x in range(o.x - 6, o.x + 20):
		for y in range(o.y - 10, o.y + 3):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, o.y + 1, IDs.T.STONE)
		world.set_tile(x, o.y + 2, IDs.T.STONE)
	var script: GDScript = load("res://scripts/machines/light_screen.gd")
	var first: Node = null
	for y in 3:
		for x in 10:
			var s = _put("Screen", o + Vector2i(x, y - 4))
			first = s if first == null else first
			if y < 2:
				s.set_dots(script.call("glyph", script.call("index_of", LINES[y][x])))
				s.set_color(LINE_COLORS[y][x])
			else:
				s.set_dots(PackedByteArray(PICS[x % 5][0]))
				s.set_color(PICS[x % 5][1])
	var player: Node2D = current_scene.get("player")
	player.global_position = world.cell_to_world(o + Vector2i(-5, 0)) + Vector2(0.0, -4.0)
	await _frames(60)
	player.global_position = world.cell_to_world(o + Vector2i(-5, 0)) + Vector2(0.0, -4.0)
	# Своя камера: у котика зум и границы ставит он сам, каждый кадр.
	var cam: Camera2D = Camera2D.new()
	current_scene.add_child(cam)
	cam.zoom = Vector2(6.5, 6.5)
	cam.global_position = world.cell_to_world(o + Vector2i(5, -2)) - Vector2(8.0, 6.0)
	cam.make_current()
	var ui: Node = root.get_node("UI")
	var hud: Node = ui.get("hud")
	player.get("inv").selected = 9   # пустая лапа: без призрака постройки
	hud.set("notes", [])
	hud.visible = false
	game.set("time_of_day", 0.95)
	await _frames(40)
	var e1: int = _save(OUT)
	hud.visible = true
	player.global_position = world.cell_to_world(o + Vector2i(2, 0)) + Vector2(0.0, -4.0)
	player.get("camera").make_current()
	await _frames(4)
	ui.call("open_neuron", first)
	var w = ui.get("screen")
	w.select(7)
	await _frames(8)
	var e2: int = _save(OUT_PANEL)
	print("LIVE screen_shot: %d %d" % [e1, e2])
	if OS.get_cmdline_user_args().has("--all"):
		w.press("dots")
		w.select(20)
		await _frames(8)
		_save("res://.work/shots/screen_dots.png")
		for view in [["wide", Vector2i(1170, 540)], ["tall", Vector2i(540, 1170)]]:
			ui.call("set_touch", true) if ui.has_method("set_touch") else ui.set("touch_on", true)
			root.content_scale_size = view[1]
			root.size = view[1]
			w.press("letters")
			await _frames(20)
			_save("res://.work/shots/screen_%s.png" % view[0])
			print("LIVE ", view[0], " окно ", w.visible, " ", w._pr)
	quit(0 if e1 == OK and e2 == OK else 1)


func _save(out: String) -> int:
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return root.get_texture().get_image().save_png(path)


func _put(kind: String, cell: Vector2i):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	if not mb.place_machine(kind, cell):
		push_error("screen_shot: %s не встал в %s" % [kind, str(cell)])
		return null
	return world.machines[cell]


func _frames(n: int) -> void:
	for i in n:
		await process_frame
