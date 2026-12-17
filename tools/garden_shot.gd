extends SceneTree
## Кадр грибного сада (#1300): садовница Грибного леса посадила споры — у её дома выросли
## гигантские грибы. Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/garden_shot.gd \
##     -- --seed=31337 [--view=garden|sprouts] [--out=res://…png] [--zoom=…] [--time=0.3]
## garden  — сад вырос (docs/img/shots/mushroom_garden.png);
## sprouts — только посажен: ростки (docs/img/shots/mushroom_sprouts.png).
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 40.0
const VIEWS: Dictionary = {
	"garden": {"out": "res://docs/img/shots/mushroom_garden.png", "zoom": 2.2, "time": 0.3},
	"sprouts": {"out": "res://docs/img/shots/mushroom_sprouts.png", "zoom": 2.6, "time": 0.3},
}

var _elapsed: float = 0.0
var _view: String = "garden"
var _out: String = ""
var _zoom: float = 0.0
var _time: float = -1.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view="):
			_view = a.substr(7)
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--zoom="):
			_zoom = float(a.substr(7))
		elif a.begins_with("--time="):
			_time = float(a.substr(7))
	if not VIEWS.has(_view):
		print("garden_shot: нет такого кадра «%s»" % _view)
		quit(1)
		return
	var spec: Dictionary = VIEWS[_view]
	if _out == "":
		_out = String(spec["out"])
	if _zoom <= 0.0:
		_zoom = float(spec["zoom"])
	if _time < 0.0:
		_time = float(spec["time"])
	if DisplayServer.get_name() == "headless":
		print("garden_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("garden_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	world.set("biome", "mushroom")
	if world.get("tilemap"):
		world.get("tilemap").clear()
	world.call("generate", int(world.get("world_seed")))
	game.call("reset_run")
	game.set("time_of_day", _time)
	game.set("game_time", 300.0)
	await _frames(6)
	var player: Node2D = current_scene.get("player")
	if player == null:
		quit(1)
		return
	player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
	var plants0: int = (world.get("plants") as Array).size()
	var n: int = int(game.call("plant_garden", 3, "mushroom"))
	var plants: Array = world.get("plants")
	var xs: Array = []
	for k in range(plants0, plants.size()):
		var p: Node2D = plants[k]
		if _view == "garden":
			p.set("born", -10000.0)   # сад уже вырос
		xs.append(p.global_position.x)
	if xs.is_empty():
		push_error("garden_shot: сад не посажен")
		quit(1)
		return
	var cx: float = 0.0
	for x in xs:
		cx += float(x)
	cx /= float(xs.size())
	var gy: float = (plants[plants.size() - 1] as Node2D).global_position.y
	player.global_position = Vector2(cx - 70.0, gy - 12.0)
	player.set("facing", 1)
	var at: Vector2 = Vector2(cx, gy - 50.0)
	var best: Vector2i = Vector2i(int(cx / 16.0), int(gy / 16.0))
	var best_n: int = n
	world.call("reveal_around", world.world_to_cell(at), 60)
	_frame(player, at)
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(90)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("garden_shot: %s (%d) %dx%d, сад у %s, ростков %d" % [path, err, img.get_width(), img.get_height(), str(best), best_n])
	quit(0 if err == OK else 1)


## Камера героя смотрит на at с зумом _zoom; показ двора новой игры пропускаем (как pie_shot).
func _frame(player: Node2D, at: Vector2) -> void:
	var vz: Node = player.get("view_zoom")
	if vz != null:
		vz.call("skip_intro")
		vz.set("target", _zoom)
		vz.set("current", _zoom)
		vz.call("_apply")
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(_zoom, _zoom)
		cam.global_position = at
		cam.reset_smoothing()


func _frames(n: int) -> void:
	for i in n:
		await process_frame
