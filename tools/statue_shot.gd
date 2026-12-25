extends SceneTree
## Кадр памятника самому себе (CatStatue, #1872): ровная площадка, все четыре ступени — бронза, серебро,
## золото, радуга — и котик рядом. docs/img/shots/statue.png
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/statue_shot.gd -- --seed=31337
## Ключи: --out=путь — куда записать; --night — ночью: золото и радуга светят.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/statue.png"
## Памятники — в стольких клетках друг от друга.
const STEP: int = 4

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("statue_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("statue_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	var out: String = OUT
	var night: bool = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a == "--night":
			night = true
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.85 if night else 0.3)
	game.set("game_time", 30.0)
	await _frames(10)
	var tile: int = int(world.TILE)
	var mid: int = int(world.beacon_cell.x) - 48
	var row: int = int(world.surface[mid])
	for x in range(mid - 20, mid + 21):
		for y in range(row - 12, row):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, row, IDs.T.GRASS)
		world.set_tile(x, row + 1, IDs.T.DIRT)
	var mid_x: float = float(mid * tile)
	for plant in world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 26.0 * float(tile):
			(plant as Node2D).visible = false
	var floor_y: float = float(row * tile)
	player.global_position = Vector2(float((mid + 5) * tile), floor_y - 11.5)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	for k in 4:
		var c: Vector2i = Vector2i(mid - 9 + k * STEP, row - 1)
		if not mb.place_machine("Statue", c):
			push_error("statue_shot: памятник не встал")
			quit(1)
			return
		var m = world.machines[c]
		m.stamp(player)
		m.dir = 0
		m.level = k + 1
		m._dress()
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(4.0, 4.0)
		cam.global_position = Vector2(mid_x - 28.0, floor_y - 34.0)
		cam.reset_smoothing()
	await _frames(40)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("statue_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
