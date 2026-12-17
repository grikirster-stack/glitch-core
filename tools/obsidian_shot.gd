extends SceneTree
## Кадры обсидиана Адского края (#1286). Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/obsidian_shot.gd \
##     -- --seed=31337 --view=flow|crust [--out=res://…png] [--zoom=…] [--time=0.3]
## flow  — застывший поток лавы у лагеря: чёрное стекло по земле, котик с обсидианом рядом
##         (docs/img/shots/obsidian_flow.png);
## crust — берег лавового моря: обсидиановая корка у лавы (docs/img/shots/obsidian_crust.png).
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 40.0
const VIEWS: Dictionary = {
	"flow": {"out": "res://docs/img/shots/obsidian_flow.png", "zoom": 3.0, "time": 0.3},
	"crust": {"out": "res://docs/img/shots/obsidian_crust.png", "zoom": 2.6, "time": 0.32},
}

var _elapsed: float = 0.0
var _view: String = "flow"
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
		print("obsidian_shot: нет такого кадра «%s»" % _view)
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
		print("obsidian_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("obsidian_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	world.set("biome", "hell")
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
	var w: int = int(world.get("W"))
	var surf: PackedInt32Array = world.get("surface")
	var mid: int = w / 2
	# Ближайшая к лагерю клетка обсидиана: у земли (поток) или у лавы на берегу (корка).
	var best: Vector2i = Vector2i(-1, -1)
	for x in range(8, w - 8):
		for y in range(int(surf[x]) - 2, int(surf[x]) + 6):
			if int(world.call("get_tile", x, y)) != IDs.T.OBSIDIAN:
				continue
			var lava_near: bool = false
			for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				lava_near = lava_near or int(world.call("get_tile", x + d.x, y + d.y)) == IDs.T.LAVA
			if (_view == "crust") != lava_near:
				continue
			if best.x < 0 or absi(x - mid) < absi(best.x - mid):
				best = Vector2i(x, y)
	if best.x < 0:
		push_error("obsidian_shot: обсидиана для кадра «%s» нет" % _view)
		quit(1)
		return
	var side: int = 1 if best.x < mid else -1
	var stand_x: int = best.x + side * 3
	player.global_position = Vector2(float(stand_x * 16) + 8.0, float(int(surf[stand_x]) * 16) - 12.0)
	player.set("facing", -side)
	var at: Vector2 = world.cell_to_world(best) + Vector2(float(side) * 20.0, -20.0)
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
	print("obsidian_shot: %s (%d) %dx%d, обсидиан в %s" % [path, err, img.get_width(), img.get_height(), str(best)])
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
