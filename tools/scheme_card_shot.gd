extends SceneTree
## Кадры карточки «Сейчас», которая ведёт к схеме автоматики (SchemeGoal; docs/workers.md § 4):
##  * docs/img/shots/scheme_card.png — груз стоит, рыбы в пруду мало: «Схема «Пруд дышит»»;
##  * docs/img/shots/scheme_card_part.png — призрак поставлен: каких деталей и сырья не хватает;
##  * scheme_card_put.png (в документах его нет) — деталь в рюкзаке: «Нажми на призрак».
## Ключи: --out=папка — кадры туда; --phone — телефон; --ui-scale=1.5 — размер интерфейса.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/scheme_card_shot.gd -- --seed=31337

const HARD_LIMIT: float = 120.0

var _elapsed: float = 0.0
var _world: Node = null
var _out: String = "res://docs/img/shots/"


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("scheme_card_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("scheme_card_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
	base.call("place_machine", "Storage", Vector2i(mid - 14, row - 1))
	base.call("place_machine", "Chest", Vector2i(mid - 13, row - 1))
	base.call("place_machine", "Pail", Vector2i(mid - 10, row - 1))
	(_world.machines.get(Vector2i(mid - 10, row - 1)) as Object).call("stamp", player)
	(game.get("voyage") as Object).call("_recount")
	(player.get("inv") as Object).call("mark_seen", IDs.I.FISH_PAIL)
	var hud: Node = ui.get("hud")
	var cam: Camera2D = player.get("camera")
	cam.position_smoothing_enabled = false
	await _frames(30)
	hud.call("_compute_tracker")
	game.set("game_time", float(game.get("game_time")) + 301.0)
	hud.call("_compute_tracker")
	var fine: bool = await _card(hud, "scheme_card.png")
	var book: Node = ui.get("schemes")
	ui.call("toggle_schemes", int(hud.get("_card_scheme")))
	await _frames(4)
	book.call("press", "build")
	await _frames(10)
	fine = await _card(hud, "scheme_card_part.png") and fine
	(player.get("inv") as Object).call("add", IDs.I.EMBER, 1)
	fine = await _card(hud, "scheme_card_put.png") and fine
	quit(0 if fine else 1)


func _card(hud: Node, file: String) -> bool:
	hud.call("clear_notes")
	hud.call("_compute_tracker")
	await _frames(20)
	hud.call("clear_notes")
	await _frames(4)
	print("%s | %s | %s" % [hud.get("card_text"), hud.get("tracker_title"), hud.get("tracker_detail")])
	return _save(file)


func _save(file: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out + file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path) == OK


func _frames(n: int) -> void:
	for i in n:
		await process_frame
