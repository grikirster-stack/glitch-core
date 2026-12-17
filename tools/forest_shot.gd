extends SceneTree
## Кадры Ёлочного леса (#1245, docs/forest.md). Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/forest_shot.gd \
##     -- --seed=31337 --view=camp|grove [--out=res://…png] [--zoom=…] [--time=0.3]
## camp  — посадка: площадка базы, а сразу за ней встаёт ельник (как видно в игре,
##         docs/img/shots/forest_camp.png);
## grove — котик в колпачке-ёлочке среди елей у боровиков (docs/img/shots/forest_grove.png);
## squirrel — котик с шишкой в лапе у ели с белкой: белка сидит на нижней лапе и смотрит на него,
##         на ветках — сушёные грибы (docs/img/shots/forest_squirrel.png).
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 40.0
const VIEWS: Dictionary = {
	"camp": {"out": "res://docs/img/shots/forest_camp.png", "zoom": 2.0, "time": 0.32},
	"grove": {"out": "res://docs/img/shots/forest_grove.png", "zoom": 3.0, "time": 0.3},
	"squirrel": {"out": "res://docs/img/shots/forest_squirrel.png", "zoom": 4.0, "time": 0.3},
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
		print("forest_shot: нет такого кадра «%s»" % _view)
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
		print("forest_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("forest_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	world.set("biome", "forest")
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
	var firs: int = 0
	var shrooms: Array = []
	for p in world.get("plants"):
		if not is_instance_valid(p) or not bool(p.get("alive")):
			continue
		if String(p.get("kind")) == "spruce":
			firs += 1
		elif String(p.get("kind")) == "boletus":
			shrooms.append(p)
	var at: Vector2 = world.cell_to_world(camp + Vector2i(0, -8))
	if _view == "grove":
		# Ближайшие к лагерю боровики: котик стоит рядом и смотрит на них.
		var best: Node2D = null
		for s in shrooms:
			if best == null or absf((s as Node2D).global_position.x - player.global_position.x) \
					< absf(best.global_position.x - player.global_position.x):
				best = s
		if best == null:
			push_error("forest_shot: боровиков нет")
			quit(1)
			return
		player.global_position = best.global_position + Vector2(-40.0, -12.0)
		player.set("facing", 1)
		at = best.global_position + Vector2(10.0, -50.0)
	if _view == "squirrel":
		# Ближайшая к лагерю ель с белкой: котик с шишкой в лапе стоит сбоку.
		var home: Node2D = null
		for p in world.get("plants"):
			if is_instance_valid(p) and bool(p.call("has_squirrel")):
				if home == null or absf((p as Node2D).global_position.x - player.global_position.x) \
						< absf(home.global_position.x - player.global_position.x):
					home = p
		if home == null:
			push_error("forest_shot: белок нет")
			quit(1)
			return
		var side: float = -1.0 if int(home.get("index")) % 2 == 0 else 1.0
		player.global_position = home.global_position + Vector2(side * 44.0, -12.0)
		player.set("facing", -int(side))
		player.inv.add(IDs.I.SEED_SPRUCE, 3)
		for k in player.inv.hotbar_size:
			if not player.inv.slots[k].is_empty() and int(player.inv.slots[k].id) == IDs.I.SEED_SPRUCE:
				player.inv.selected = k
		at = home.global_position + Vector2(side * 18.0, -44.0)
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
	print("forest_shot: %s (%d) %dx%d, елей %d, боровиков %d" % [path, err, img.get_width(), img.get_height(),
			firs, shrooms.size()])
	quit(0 if err == OK and firs > 0 and not shrooms.is_empty() else 1)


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
