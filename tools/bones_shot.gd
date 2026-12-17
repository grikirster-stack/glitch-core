extends SceneTree
## Кадры Костяного края (#1263, docs/bones.md). Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/bones_shot.gd \
##     -- --seed=31337 --view=camp|cliff [--out=res://…png] [--zoom=…] [--time=0.3]
## camp  — посадка: площадка базы среди уступов столовых гор, пыльное небо, в далях — столовые
##         горы и рёбра великана (docs/img/shots/bones_camp.png);
## cliff — обрыв уступа рядом с лагерем: в песчанике — окаменелые кости, котик в очках от песка
##         рядом (docs/img/shots/bones_cliff.png);
## murosaur — пещера мурозавра (#1263, этап 2): котик у черепа скелета, у стен — старые фонари
##         (docs/img/shots/bones_murosaur.png);
## ribs  — рёбра-примета над пещерой мурозавра торчат из земли, котик рядом
##         (docs/img/shots/bones_ribs.png).
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 40.0
const VIEWS: Dictionary = {
	"camp": {"out": "res://docs/img/shots/bones_camp.png", "zoom": 2.0, "time": 0.32},
	"cliff": {"out": "res://docs/img/shots/bones_cliff.png", "zoom": 3.0, "time": 0.3},
	"murosaur": {"out": "res://docs/img/shots/bones_murosaur.png", "zoom": 2.6, "time": 0.3},
	"ribs": {"out": "res://docs/img/shots/bones_ribs.png", "zoom": 2.6, "time": 0.32},
}

var _elapsed: float = 0.0
var _view: String = "camp"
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
		print("bones_shot: нет такого кадра «%s»" % _view)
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
		print("bones_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("bones_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	world.set("biome", "bones")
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
	var camp: Vector2i = world.get("beacon_cell")
	var w: int = int(world.get("W"))
	var surf: PackedInt32Array = world.get("surface")
	var fossils: int = 0
	var best: Vector2i = Vector2i(-1, -1)
	for x in range(8, w - 8):
		for y in range(int(surf[x]), int(surf[x]) + 8):
			if int(world.call("get_tile", x, y)) == IDs.T.FOSSIL:
				fossils += 1
				# В обрыве уступа: соседняя клетка сбоку — открытый воздух над землёй соседнего
				# столбца (уступ ниже), а не пещера.
				var open: bool = (int(world.call("get_tile", x - 1, y)) == IDs.T.AIR and y < int(surf[x - 1])) \
						or (int(world.call("get_tile", x + 1, y)) == IDs.T.AIR and y < int(surf[x + 1]))
				if open and (best.x < 0 or absi(x - camp.x) < absi(best.x - camp.x)):
					best = Vector2i(x, y)
	var at: Vector2 = world.cell_to_world(camp + Vector2i(0, -8))
	if _view == "cliff":
		if best.x < 0:
			push_error("bones_shot: костей в обрывах нет")
			quit(1)
			return
		var side: int = 1 if int(world.call("get_tile", best.x + 1, best.y)) == IDs.T.AIR and best.y < int(surf[best.x + 1]) else -1
		var stand_x: int = best.x + side * 2
		player.global_position = Vector2(float(stand_x * 16) + 8.0, float(int(surf[stand_x]) * 16) - 12.0)
		player.set("facing", -side)
		at = world.cell_to_world(best) + Vector2(float(side) * 24.0, -24.0)
	elif _view == "murosaur" or _view == "ribs":
		var rect: Rect2i = world.get("murosaur_rect")
		if rect.size.x <= 0:
			push_error("bones_shot: пещеры мурозавра в этом мире нет")
			quit(1)
			return
		if _view == "murosaur":
			var spot: Vector2 = world.call("murosaur_spot")
			player.global_position = spot + Vector2(-190.0, -12.0)
			player.set("facing", 1)
			at = spot + Vector2(-20.0, -60.0)
		else:
			var mark: Vector2 = world.get("murosaur_mark_at")
			var sx: int = int(mark.x / 16.0) - 7
			player.global_position = Vector2(float(sx * 16) + 8.0, float(int(surf[sx]) * 16) - 12.0)
			player.set("facing", 1)
			at = mark + Vector2(-30.0, -50.0)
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
	print("bones_shot: %s (%d) %dx%d, костей у поверхности %d, в обрыве %s" % [path, err, img.get_width(),
			img.get_height(), fossils, str(best)])
	quit(0 if err == OK and fossils > 0 else 1)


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
