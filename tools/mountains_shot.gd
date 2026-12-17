extends SceneTree
## Кадры Гор (#1297): кристаллы на вершинах и козы-котики-альпинисты. Headless не рисует — окно за
## экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/mountains_shot.gd \
##     -- --seed=31337 --view=peak|night [--out=res://…png] [--zoom=…] [--time=0.3]
## peak  — вершина с друзой кристаллов, на уступах козы-котики, котик внизу
##         (docs/img/shots/mountains_peak.png);
## night — та же вершина ночью: друза светится (docs/img/shots/mountains_night.png).
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 40.0
const VIEWS: Dictionary = {
	"peak": {"out": "res://docs/img/shots/mountains_peak.png", "zoom": 2.6, "time": 0.3},
	"night": {"out": "res://docs/img/shots/mountains_night.png", "zoom": 2.6, "time": 0.82},
}

var _elapsed: float = 0.0
var _view: String = "peak"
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
		print("mountains_shot: нет такого кадра «%s»" % _view)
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
		print("mountains_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("mountains_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	world.set("biome", "mountains")
	if world.get("tilemap"):
		world.get("tilemap").clear()
	world.call("generate", int(world.get("world_seed")))
	game.call("reset_run")
	game.set("time_of_day", _time)
	game.set("game_time", 30.0)
	await _frames(6)
	var player: Node2D = current_scene.get("player")
	if player == null:
		quit(1)
		return
	player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
	var surf: PackedInt32Array = world.get("surface")
	var peaks: Array = world.get("peak_cells")
	if peaks.is_empty():
		push_error("mountains_shot: вершин с друзами нет")
		quit(1)
		return
	# Вершина, у которой больше всего коз.
	var herd: Node = world.get("mountain_goats")
	var best: Vector2i = peaks[0]
	var best_n: int = -1
	for p in peaks:
		var n: int = 0
		if herd != null:
			for g in herd.get("goats"):
				if absi(int(g["home"]) - int(p.x)) == 0:
					n += 1
		if n > best_n:
			best_n = n
			best = p
	var stand_x: int = best.x - 9
	player.global_position = Vector2(float(stand_x * 16) + 8.0, float(int(surf[stand_x]) * 16) - 12.0)
	player.set("facing", 1)
	var at: Vector2 = world.cell_to_world(best) + Vector2(-40.0, 20.0)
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
	print("mountains_shot: %s (%d) %dx%d, вершина %s, коз у неё %d" % [path, err, img.get_width(), img.get_height(), str(best), best_n])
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
