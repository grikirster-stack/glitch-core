extends SceneTree
## Кадры пера ночной птицы (docs/adr/0025-bird-feather.md):
##   docs/img/shots/bird_feather.png       — ночь, котик-птичка летит над лугом, рядом ночные птицы;
##   docs/img/shots/bird_feather_fall.png  — перо погасло: котик опускается на пёрышке (--fall).
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/feather_shot.gd -- --seed=4242 [--fall]
## Ключи: --out=путь — куда записать.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 90.0
const OUT: String = "res://docs/img/shots/bird_feather.png"
const OUT_FALL: String = "res://docs/img/shots/bird_feather_fall.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("feather_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("feather_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	var fall: bool = false
	var out: String = ""
	for a in OS.get_cmdline_user_args():
		if a == "--fall":
			fall = true
		elif a.begins_with("--out="):
			out = a.substr(6)
	if out == "":
		out = OUT_FALL if fall else OUT
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	# Птичка — ночью: видно, что перья светятся. Пёрышко — днём: видно котика и перо в лапе.
	game.set("time_of_day", 0.3 if fall else 0.74)
	game.set("game_time", 30.0)
	await _frames(10)
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	var at: Vector2 = player.global_position
	if fall:
		player.global_position = _free_spot(world, at + Vector2(-120.0, -72.0))
		player.set("vel", Vector2.ZERO)
		player.set("on_ground", false)
		player.set("feather_fall", true)
		await _frames(8)
	else:
		player.call("bird_begin")
		player.global_position = _free_spot(world, at + Vector2(-60.0, -88.0))
		player.set("vel", Vector2.ZERO)
		# Две настоящие ночные птицы рядом: стоят на месте, чтобы кадр не зависел от их полёта.
		var bird_class: GDScript = load("res://scripts/entities/bird.gd")
		var spots: Array = [Vector2(-92.0, -112.0), Vector2(128.0, -96.0)]
		for k in spots.size():
			var where: Vector2 = at + (spots[k] as Vector2)
			var bird: Node2D = bird_class.call("create", where, 7 + k)
			world.call("add_world_node", bird)
			bird.global_position = where
			bird.set_physics_process(false)
			bird.set("facing", 1 if k == 0 else -1)
		await _frames(24)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("feather_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


## Свободное место у точки around: вокруг героя две клетки воздуха во все стороны. Ствол
## Большого дерева и домик на нём — твёрдые: в них котика не ставим.
func _free_spot(world: Node, around: Vector2) -> Vector2:
	for step in 24:
		for side in [-1.0, 1.0]:
			var p: Vector2 = around + Vector2(side * 16.0 * float(step), 0.0)
			if not bool(world.call("rect_solid", Rect2(p - Vector2(24.0, 32.0), Vector2(48.0, 64.0)))):
				return p
	return around


func _frames(n: int) -> void:
	for i in n:
		await process_frame
