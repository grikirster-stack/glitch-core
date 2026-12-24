extends SceneTree
## Кадры советов тетради схем (docs/logic.md, «Схемы хозяйства»):
##  * docs/img/shots/scheme_advice.png — тетрадь открылась на совете: «Сейчас пригодится», почему и
##    где взять первый блок;
##  * docs/img/shots/scheme_advice_ghost.png — призрак «Пруд дышит» встал к стоящей удочке.
## Ключи: --out=папка — кадры туда; --phone — телефон; --ui-scale=1.5 — размер интерфейса;
## --all — ещё и страницы остальных советов.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/scheme_advice_shot.gd -- --seed=31337

const HARD_LIMIT: float = 120.0
const TITLES: Array[String] = ["Копилка под замком", "Копилка полна", "Заказ зовёт", "Заводной подвоз",
		"Соперник впереди", "Заводной шахтёр", "Ночная смена"]
const SCENE_CROP: Rect2i = Rect2i(60, 130, 1000, 440)

var _elapsed: float = 0.0
var _world: Node = null
var _out: String = "res://docs/img/shots/"


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("scheme_advice_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("scheme_advice_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var phone: bool = false
	var ui_scale: float = 0.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6).trim_suffix("/") + "/"
		elif a.begins_with("--ui-scale="):
			ui_scale = float(a.substr(11))
		elif a == "--phone":
			phone = true
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.36)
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
	for x in range(mid + 1, mid + 9):
		for y in [row, row + 1]:
			_world.set_tile(x, y, IDs.T.AIR)
			_world.set_fluid(Vector2i(x, y), _world.FLUID_MAX)
	var edge: float = 32.0 * float(_world.TILE)
	for plant in _world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - float(mid * int(_world.TILE))) < edge:
			(plant as Node2D).visible = false
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	player.set("vel", Vector2.ZERO)
	player.global_position = Vector2(float((mid - 6) * int(_world.TILE)) + 8.0, float(row * int(_world.TILE)) - 11.0)
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var rod: Vector2i = Vector2i(mid, row - 1)
	base.call("place_machine", "Rod", rod)
	var m: Node = _world.machines.get(rod)
	m.call("stamp", player)
	m.call("take_worker", 0, int(game.get("day_number")), rod)
	m.call("_look")
	(m.call("body") as Dictionary)["fish"] = float(m.get("fish_cap")) * 0.25
	m.call("_look")
	if ui_scale > 0.0:
		ui.call("set_ui_scale", ui_scale, false)
	if phone:
		ui.set("touch_on", true)
	var hud: Node = ui.get("hud")
	var cam: Camera2D = player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(4.4, 4.4)
	cam.global_position = _world.cell_to_world(rod) + Vector2(4.0, -6.0)
	cam.reset_smoothing()
	await _frames(60)
	hud.call("clear_notes")
	ui.call("toggle_schemes")
	await _frames(12)
	var fine: bool = _save("scheme_advice.png")
	var book: Node = ui.get("schemes")
	if OS.get_cmdline_user_args().has("--all"):
		for i in TITLES.size():
			var page: int = int((load("res://scripts/world/scheme_advice.gd") as GDScript).call("page_of", TITLES[i]))
			book.set("page", page)
			book.set("advice", [{"title": TITLES[i], "page": page, "cell": rod, "loud": true,
					"why": tr("Из копилки унесли рыбок: %d. Замок отдаст меньше.") % 5}])
			book.call("queue_redraw")
			await _frames(4)
			fine = _save("scheme_advice_%d.png" % i) and fine
		book.set("page", (load("res://scripts/world/scheme_advice.gd") as GDScript).call("page_of", "Пруд дышит"))
		book.set("advice", (load("res://scripts/world/scheme_advice.gd") as GDScript).call("picks", player))
	book.call("press", "build")
	await _frames(20)
	hud.call("clear_notes")
	hud.visible = false
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	await _frames(4)
	fine = _save("scheme_advice_ghost.png", SCENE_CROP if not phone else Rect2i()) and fine
	quit(0 if fine else 1)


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
