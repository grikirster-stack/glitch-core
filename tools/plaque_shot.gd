extends SceneTree
## Кадр «Табличка помощников» (docs/adr/0009-living-universe.md, К6, § 24): «Резиновый лес», первая
## постройка библиотеки соседа — «Большой батут» — готова, на её стене слева внизу табличка
## «Помогали строить: Кира, Тим, Мурка» (`docs/img/shots/keeper_plaque.png`). HUD спрятан.
## Заодно проверка: у поста одна табличка, её строка та, что ждали; иначе код возврата 1.
## Профиль у прогона свой (TestEnv). Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/plaque_shot.gd -- [--out=…]
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами, а
## WorldPack и KeeperRules — через load().

const HARD_LIMIT: float = 40.0
const ZOOM: float = 4.0
const FILE: String = "res://worlds/rubber_forest.json"
const NAMES: Array = ["Кира", "Тим", "Мурка"]

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/keeper_plaque.png"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("plaque_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("plaque_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var pack: GDScript = load("res://scripts/world/world_pack.gd")
	await _frames(10)
	if String(pack.call("apply_text", FileAccess.get_file_as_string(FILE))) != "":
		push_error("plaque_shot: файл мира не применился")
		quit(1)
		return
	var tilemap = world.get("tilemap")
	if tilemap != null:
		tilemap.clear()
	world.set("biome", pack.call("biome"))
	world.call("generate", int(world.get("world_seed")))
	game.set("time_of_day", 0.3)
	await _frames(10)
	var post: Node2D = world.call("keeper_post")
	var player: Node2D = current_scene.get("player")
	if post == null or player == null:
		push_error("plaque_shot: нет поста соседа или героя")
		quit(1)
		return
	# Первая постройка библиотеки готова: её клетки — по эталону, табличка — с ником помощников.
	var lib: Array = (pack.call("keeper") as Dictionary).get("library", [])
	var rules: GDScript = load("res://scripts/world/keeper_rules.gd")
	var cells: Dictionary = rules.call("structure_cells", String(lib[0]))
	for c in cells:
		if cells[c] is int:
			world.call("set_tile", (c as Vector2i).x, (c as Vector2i).y, int(cells[c]))
	post.set("lib_n", 1)
	post.set("lib_busy", false)
	post.set("plaques", {String(lib[0]): NAMES})
	post.queue_redraw()
	var spots: Array = post.call("plaque_spots")
	var at: Vector2 = spots[0][0] if not spots.is_empty() else player.global_position
	player.set("invuln", 1.0e9)
	player.set("test_input", {"keys": {}, "mouse": Vector2(-4000.0, -4000.0), "mouse_buttons": {}})
	player.global_position = at + Vector2(-40.0, -40.0)
	var vz = player.get("view_zoom")
	if vz != null:
		vz.call("skip_intro")
		vz.set("target", ZOOM)
		vz.set("current", ZOOM)
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(ZOOM, ZOOM)
		cam.global_position = at + Vector2(60.0, -24.0)
		cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(60)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	var text: String = String(spots[0][1]) if not spots.is_empty() else ""
	print("plaque_shot: %s (%d), табличек %d, «%s»" % [path, err, spots.size(), text])
	if spots.size() != 1 or text != "Помогали строить: Кира, Тим, Мурка":
		push_error("plaque_shot: табличка не та")
		quit(1)
		return
	quit(0 if err == OK else 1)
