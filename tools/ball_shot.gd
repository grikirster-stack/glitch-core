extends SceneTree
## Кадр мячика (docs/adr/0022-toy-ball.md): котик у лагеря и три мячика — летит, отскочил и лежит.
##   docs/img/shots/toy_ball.png
## --colors — мячики разных цветов (#1047): прежний и в цветах пяти нашивок рядком у котика,
##   крупно (docs/img/shots/toy_ball_colors.png).
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/ball_shot.gd -- --seed=4242
## Ключи: --out=путь — куда записать.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/toy_ball.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("ball_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("ball_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	var out: String = OUT
	var colors: bool = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a == "--colors":
			colors = true
			if out == OUT:
				out = "res://docs/img/shots/toy_ball_colors.png"
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.3)
	game.set("game_time", 30.0)
	await _frames(10)
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	var ball_class: GDScript = load("res://scripts/entities/toy_ball.gd")
	var at: Vector2 = player.global_position
	if colors:
		await _colors(player, world, ball_class, at)
		var shot: Image = root.get_texture().get_image()
		var view: Vector2i = shot.get_size()
		shot = shot.get_region(Rect2i(view.x / 2 - 90, view.y / 2 - 110, 570, 180))
		var shot_path: String = ProjectSettings.globalize_path(out)
		DirAccess.make_dir_recursive_absolute(shot_path.get_base_dir())
		var shot_err: int = shot.save_png(shot_path)
		print("ball_shot: %s (%d)" % [out, shot_err])
		quit(0 if shot_err == OK else 1)
		return
	# Три мячика справа от котика: один летит от броска, второй падает, третий лежит.
	var specs: Array = [[Vector2(26.0, -34.0), Vector2(150.0, -120.0)], [Vector2(70.0, -52.0), Vector2(60.0, 40.0)],
			[Vector2(112.0, 6.0), Vector2.ZERO]]
	for spec in specs:
		var ball: Node2D = ball_class.call("create", at + (spec[0] as Vector2), spec[1])
		world.call("add_world_node", ball)
		ball.global_position = at + (spec[0] as Vector2)
	await _frames(3)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("ball_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


## Мячики рядком справа от котика: прежний и в цветах нашивок (ToyBall.paint — главный цвет
## палитры ателье и второй): жёлтый с фиолетовым, голубой с оранжевым, синий в один цвет,
## белый с розовым, зелёный с красным. Камера — крупно.
func _colors(player: Node2D, world: Node, ball_class: GDScript, at: Vector2) -> void:
	var paints: Array = [0, 6 | (12 << 4), 10 | (5 << 4), 11, 1 | (13 << 4), 8 | (4 << 4)]
	for k in paints.size():
		var spot: Vector2 = at + Vector2(36.0 + 15.0 * float(k), 6.0)
		var ball: Node2D = ball_class.call("create", spot, Vector2.ZERO)
		ball.set("paint", int(paints[k]))
		world.call("add_world_node", ball)
		ball.global_position = spot
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(4.0, 4.0)
		cam.reset_smoothing()
	await _frames(20)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
