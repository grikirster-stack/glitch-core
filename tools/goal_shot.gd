extends SceneTree
## Кадр ворот для мячика (docs/adr/0022-toy-ball.md, этап 2; docs/rubber.md): ровное поле, двое
## ворот друг напротив друга, котик бьёт по мячику; в правых воротах только что гол — над ними
## «ГОЛ!» и салют, над левыми — счёт. docs/img/shots/toy_goal.png
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/goal_shot.gd -- --seed=31337
## Ключи: --out=путь — куда записать.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/toy_goal.png"
## Ворота стоят в стольких клетках от середины поля.
const HALF: int = 9

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("goal_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("goal_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	var out: String = OUT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.3)
	game.set("game_time", 30.0)
	await _frames(10)
	# Ровное травяное поле в стороне от лагеря; деревья поля в кадр не идут.
	var tile: int = int(world.TILE)
	var mid: int = int(world.beacon_cell.x) - 48
	var row: int = int(world.surface[mid])
	for x in range(mid - 20, mid + 21):
		for y in range(row - 10, row):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, row, IDs.T.GRASS)
		world.set_tile(x, row + 1, IDs.T.DIRT)
	var mid_x: float = float(mid * tile)
	for plant in world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 26.0 * float(tile):
			(plant as Node2D).visible = false
	var floor_y: float = float(row * tile)
	# Двое ворот друг напротив друга: левые открыты вправо, правые — влево.
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var left_c: Vector2i = Vector2i(mid - HALF, row - 1)
	var right_c: Vector2i = Vector2i(mid + HALF, row - 1)
	var left_ok: bool = mb.place_machine("Goal", left_c)
	var right_ok: bool = mb.place_machine("Goal", right_c)
	if not left_ok or not right_ok:
		push_error("goal_shot: ворота не встали (%s, %s): клетки %d и %d, постройки %s и %s" % [str(left_ok), str(right_ok),
				int(world.get_tile_v(left_c)), int(world.get_tile_v(right_c)), str(world.machines.has(left_c)),
				str(world.machines.has(right_c))])
		quit(1)
		return
	var left = world.machines[left_c]
	var right = world.machines[right_c]
	right.turn()
	left.set("score", 1)
	right.set("score", 2)
	right.set("goal_seq", 2)
	# Котик бьёт по мячику у середины поля; второй мячик только что влетел в правые ворота.
	player.global_position = Vector2(float((mid - 2) * tile) + 8.0, floor_y - 11.5)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	var ball_class: GDScript = load("res://scripts/entities/toy_ball.gd")
	var flying: Node2D = ball_class.call("create", player.global_position + Vector2(44.0, -30.0), Vector2(170.0, -60.0))
	world.call("add_world_node", flying)
	flying.global_position = player.global_position + Vector2(44.0, -30.0)
	flying.set_physics_process(false)
	var scored: Node2D = ball_class.call("create", right.global_position + Vector2(2.0, 3.0), Vector2.ZERO)
	world.call("add_world_node", scored)
	scored.global_position = right.global_position + Vector2(2.0, 3.0)
	scored.set_physics_process(false)
	left.set_physics_process(false)
	right.set_physics_process(false)
	right.call("_celebrate")
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(3.0, 3.0)
		cam.global_position = Vector2(mid_x + 8.0, floor_y - 44.0)
		cam.reset_smoothing()
	# Салют успевает раскрыться, «ГОЛ!» ещё висит.
	await _frames(14)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("goal_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
