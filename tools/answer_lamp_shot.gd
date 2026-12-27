extends SceneTree
## Кадры схемы «Отзовись!» (docs/home-yard.md, «Снизу видят и свет»):
##  * docs/img/shots/answer_lamp.png — вечер: лампа мигнула «коротко, коротко, длинно», и свет снизу
##    толкается прямо под ней;
##  * с ключом --all — ещё и страница тетради с советом (answer_lamp_page.png).
## Ключи: --out=папка — кадры туда; --phone — телефон.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/answer_lamp_shot.gd -- --seed=31337

const HARD_LIMIT: float = 120.0
const SCENE_CROP: Rect2i = Rect2i(0, 50, 1280, 640)

var _elapsed: float = 0.0
var _world: Node = null
var _out: String = "res://docs/img/shots/"


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("answer_lamp_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("answer_lamp_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
	var knock_script: GDScript = load("res://scripts/world/knock.gd")
	var advice: GDScript = load("res://scripts/world/scheme_advice.gd")
	var plan: GDScript = load("res://scripts/world/ghost_plan.gd")
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	game.set("time_of_day", 0.45)
	game.set("help_hidden", true)
	await _frames(8)
	var mid: int = int(_world.beacon_cell.x) - 48
	var row: int = int(_world.surface[mid])
	for x in range(mid - 30, mid + 31):
		for y in range(row - 14, row):
			_world.set_tile(x, y, IDs.T.AIR)
		_world.set_tile(x, row, IDs.T.GRASS)
		for y in range(row + 1, row + 9):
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
	player.global_position = Vector2(float((mid - 7) * int(_world.TILE)) + 8.0, float(row * int(_world.TILE)) - 11.0)
	if OS.get_cmdline_user_args().has("--phone"):
		ui.set("touch_on", true)
	# Страница тетради — по призраку, как у игрока; в огоньки — уголь на ночь.
	var o: Vector2i = Vector2i(mid - 4, row - 1)
	var page: int = int(advice.call("page_of", "Отзовись!"))
	var ghost: Object = plan.call("start", (load("res://scripts/ui/scheme_book.gd") as GDScript).get_script_constant_map()["PAGES"][page], o)
	for e in (ghost.get("cells") as Array).duplicate():
		base.call("place_machine", String(e["kind"]), e["c"])
	for x in [0, 9]:
		_world.machines[o + Vector2i(x, 0)].call("add_coal", 8)
	var lamp: Node = _world.machines[o + Vector2i(4, 0)]
	lamp.set("placed_by", 0)
	# Первый вечер давно был, и сегодня колокольчик уже звонил.
	knock_script.set("staged", true)
	var knock: Object = game.get("knock")
	knock.set("state", 4)
	knock.set("rang", int(game.get("day_number")))
	var hud: Node = ui.get("hud")
	var cam: Camera2D = player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(3.6, 3.6)
	cam.global_position = _world.cell_to_world(Vector2i(mid - 1, row)) + Vector2(0.0, 38.0)
	cam.reset_smoothing()
	await _frames(60)
	var fine: bool = true
	if all:
		hud.call("clear_notes")
		ui.call("toggle_schemes")
		await _frames(6)
		var book: Node = ui.get("schemes")
		book.set("page", page)
		book.call("queue_redraw")
		await _frames(6)
		fine = _save("answer_lamp_page.png") and fine
		ui.call("toggle_schemes")
		await _frames(6)
	hud.call("clear_notes")
	hud.visible = false
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	game.set("time_of_day", 0.64)
	# Третий, длинный удар снизу — свет под лампой ярче всего.
	var fx: GDScript = load("res://scripts/entities/knock_fx.gd")
	while fx.get("live") == null or int(fx.get("live").get("struck")) < 3:
		game.set("time_of_day", 0.64)
		await process_frame
	await _frames(9)
	hud.visible = false
	fine = _save("answer_lamp.png", SCENE_CROP) and fine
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
