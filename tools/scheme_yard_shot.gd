extends SceneTree
## Кадры схем «Горелка на ночь» и «Червь сыт» (docs/logic.md, «Схемы в хозяйстве и добыче»):
##  * docs/img/shots/scheme_yard_day.png — день: красный луч, горелка стоит; раздатчик кормит червя;
##  * docs/img/shots/scheme_yard.png — тот же двор ночью: луча нет, горелка светит сама;
##  * с ключом --all — ещё и обе страницы тетради.
## Ключи: --out=папка — кадры туда; --phone — телефон.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/scheme_yard_shot.gd -- --seed=31337

const HARD_LIMIT: float = 120.0
const SCENE_CROP: Rect2i = Rect2i(0, 110, 1280, 480)

var _elapsed: float = 0.0
var _world: Node = null
var _out: String = "res://docs/img/shots/"


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("scheme_yard_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("scheme_yard_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var all: bool = OS.get_cmdline_user_args().has("--all")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6).trim_suffix("/") + "/"
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.45)
	game.set("help_hidden", true)
	await _frames(8)
	var mid: int = int(_world.beacon_cell.x) - 48
	var row: int = int(_world.surface[mid])
	for x in range(mid - 30, mid + 31):
		for y in range(row - 14, row):
			_world.set_tile(x, y, IDs.T.AIR)
		_world.set_tile(x, row, IDs.T.GRASS)
		for y in range(row + 1, row + 6):
			_world.set_tile(x, y, IDs.T.DIRT)
	var edge: float = 32.0 * float(_world.TILE)
	for plant in _world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - float(mid * int(_world.TILE))) < edge:
			(plant as Node2D).visible = false
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	player.set("vel", Vector2.ZERO)
	player.global_position = Vector2(float((mid - 1) * int(_world.TILE)) + 8.0, float(row * int(_world.TILE)) - 11.0)
	if OS.get_cmdline_user_args().has("--phone"):
		ui.set("touch_on", true)
	var y0: int = row - 1
	var ember: Node = _put("Ember", Vector2i(mid - 10, y0))
	ember.call("set_color", 1)
	_put("Sensor", Vector2i(mid - 8, y0), 0)
	var burner: Node = _put("Burner", Vector2i(mid - 6, y0), 7)
	burner.call("receive_item", IDs.I.COAL, 8)
	var fire: Node = _put("Ember", Vector2i(mid + 1, y0))
	fire.call("set_color", 2)
	fire.call("add_coal", 8)
	_put("Blinker", Vector2i(mid + 2, y0), 2)
	_put("Dispenser", Vector2i(mid + 3, y0))
	_put("Chest", Vector2i(mid + 3, y0 - 1)).call("receive_item", IDs.I.CHERRY, 30)
	_put("WormFeeder", Vector2i(mid + 4, y0)).call("receive_item", IDs.I.CHERRY, 3)
	var home: Node = _put("WormBurrow", Vector2i(mid + 6, y0))
	var box: Node = _put("RequestBox", Vector2i(mid + 8, y0))
	box.set("asks", 1 << int(box.call("cargo_index", IDs.I.COPPER_ORE)))
	box.call("receive_item", IDs.I.COPPER_ORE, 9)
	home.call("adopt", player, 7)
	home.set("gear", 2)
	var hud: Node = ui.get("hud")
	var cam: Camera2D = player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(3.6, 3.6)
	cam.global_position = _world.cell_to_world(Vector2i(mid - 1, y0)) + Vector2(0.0, -10.0)
	cam.reset_smoothing()
	await _frames(90)
	var fine: bool = true
	if all:
		for title in ["Червь сыт", "Горелка на ночь"]:
			hud.call("clear_notes")
			ui.call("toggle_schemes")
			await _frames(6)
			var book: Node = ui.get("schemes")
			book.set("page", int((load("res://scripts/world/scheme_advice.gd") as GDScript).call("page_of", title)))
			book.call("queue_redraw")
			await _frames(6)
			fine = _save("scheme_yard_page_%d.png" % (1 if title == "Червь сыт" else 2)) and fine
			ui.call("toggle_schemes")
			await _frames(6)
	hud.call("clear_notes")
	hud.visible = false
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	await _frames(4)
	fine = _save("scheme_yard_day.png", SCENE_CROP) and fine
	game.set("time_of_day", 0.86)
	await _frames(150)
	hud.visible = false
	fine = _save("scheme_yard.png", SCENE_CROP) and fine
	quit(0 if fine else 1)


func _put(kind: String, at: Vector2i, dir: int = 0) -> Node:
	(load("res://scripts/machines/machine_base.gd") as GDScript).call("place_machine", kind, at)
	var m: Node = _world.machines.get(at)
	m.set("dir", dir)
	if m.has_method("stamp"):
		m.call("stamp", current_scene.get("player"))
	return m


func _save(file: String, crop: Rect2i = Rect2i()) -> bool:
	var img: Image = root.get_texture().get_image()
	if crop.size != Vector2i.ZERO:
		img = img.get_region(crop)
	var path: String = ProjectSettings.globalize_path(_out + file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path) == OK


func _frames(n: int) -> void:
	for i in n:
		await process_frame
