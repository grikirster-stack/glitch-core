extends SceneTree
## Кадр живой световой схемы на дворе Снежка (docs/adr/0034-neighbor-rivalry.md, «Соперник растёт»),
## телефон, интерфейс 150 %: docs/img/shots/farm_scheme_rival.png — герой у второй удочки.
## С «--all» — ещё тетрадь, открытая по E (user://scheme_book.png), и день без приказа (user://scheme_day.png).
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/farm_scheme_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/"
const HARD_LIMIT: float = 150.0

var _elapsed: float = 0.0
var _world: Node = null
var _player: Node2D = null
var _lake: Vector2i = Vector2i.ZERO


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("farm_scheme_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_scheme_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.3)
	game.set("help_hidden", true)
	game.set("game_time", 30.0)
	await _frames(8)
	_player = current_scene.get("player")
	_player.get("view_zoom").call("skip_intro")
	_player.set("look", Profile.DEFAULT_LOOK)
	_player.set("invuln", 1.0e9)
	var ui: Node = root.get_node("UI")
	var hud: Node = ui.get("hud")
	ui.call("set_ui_scale", 1.5, false)
	hud.set("quiet_card", true)
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	var fair: RefCounted = game.get("fair")
	fair.call("command", _player, 1)
	var sites: RefCounted = fair.get("sites")
	for step in ["grow_pond", "grow_mail", "grow_light"]:
		if not sites.call(step):
			push_error("farm_scheme_shot: Снежок не вырос — %s" % step)
			quit(1)
			return
	_lake = (sites.get("lots") as Dictionary)[1]
	var rod: Node = _world.machines.get(_lake + Vector2i(12, 0))
	_stock(12.0)
	_player.set("vel", Vector2.ZERO)
	_player.global_position = Vector2(float((_lake.x + 13) * int(_world.TILE)) + 14.0, float((_lake.y + 1) * int(_world.TILE)) - 11.0)
	await _frames(240)
	hud.call("clear_notes")
	if OS.get_cmdline_user_args().has("--all"):
		_aim()
		await _frames(3)
		_save_to("user://scheme_day.png")
	for _i in 300:
		_stock(5.0)
		await _frames(1)
		if bool(rod.call("told_stop")):
			break
	await _frames(20)
	_aim()
	await _frames(2)
	# Прицел — на датчике: на кадре подсказка «подсмотреть схему».
	var spot: Vector2 = Vector2(_lake + Vector2i(11, 0)) * float(_world.TILE) + Vector2(8.0, 8.0)
	root.warp_mouse(root.get_canvas_transform() * spot)
	await _frames(8)
	_aim()
	await _frames(3)
	var fine: bool = _save_to(OUT + "farm_scheme_rival.png")
	if OS.get_cmdline_user_args().has("--all"):
		ui.call("toggle_schemes", sites.call("scheme_at", _lake + Vector2i(11, 0)))
		await _frames(20)
		_save_to("user://scheme_book.png")
	quit(0 if fine and bool(rod.call("told_stop")) else 1)


func _stock(n: float) -> void:
	var pond: Dictionary = load("res://scripts/world/fishery.gd").call("body_at", _lake + Vector2i(4, 1))
	pond["fish"] = n


func _aim() -> void:
	var cam: Camera2D = _player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(4.0, 4.0)
	cam.global_position = Vector2(float((_lake.x + 8) * int(_world.TILE)) + 8.0, float(_lake.y * int(_world.TILE)))
	cam.reset_smoothing()


func _save_to(where: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(where)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_scheme_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
