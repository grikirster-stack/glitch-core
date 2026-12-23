extends SceneTree
## Кадр ночной вылазки к копилке соседа (docs/adr/0034-neighbor-rivalry.md, «Ночная вылазка»),
## телефон, интерфейс 150 %: docs/img/shots/farm_heist.png — герой у запертой копилки Снежка.
## С «--all» — ещё тёмная пауза замка (user://heist_dark.png) двор Ириски (user://heist_shop.png)
## и кадр с кнопками телефона (user://heist_touch.png).
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/farm_heist_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/"
const HARD_LIMIT: float = 150.0

var _elapsed: float = 0.0
var _world: Node = null
var _player: Node2D = null
var _fair: RefCounted = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("farm_heist_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_heist_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("day_number", 12)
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
	_fair = game.get("fair")
	_fair.call("command", _player, 1)
	for rival in [1, 2]:
		_fair.get("sites").call("build_lock", rival)
	await _frames(30)
	game.set("time_of_day", 0.85)
	var fine: bool = await _shot(1, true, OUT + "farm_heist.png")
	if OS.get_cmdline_user_args().has("--all"):
		await _shot(1, false, "user://heist_dark.png")
		await _shot(2, true, "user://heist_shop.png")
		ui.set("touch_on", true)
		await _shot(1, true, "user://heist_touch.png")
	quit(0 if fine else 1)


## Герой у копилки соседа, вражда идёт; кадр — когда замок горит (red) или погас.
func _shot(rival: int, red: bool, where: String) -> bool:
	var book: Dictionary = (_fair.get("_yards") as Dictionary).values()[0]
	for y in (_fair.get("_yards") as Dictionary).values():
		if int(y["id"]) == int((_fair.get("_members") as Dictionary).values()[0]):
			book = y
	book["phase"] = load("res://scripts/world/neighbor_fair.gd").Phase.PLAY
	book["target"] = rival
	book["heist_told"] = true
	book["spy_day"] = 12
	var cell: Vector2i = (_fair.get("sites").get("lots") as Dictionary)[rival]
	var bank: Node2D = _world.machines.get(cell)
	bank.set("fish", 14)
	var tile: float = float(_world.TILE)
	_player.set("vel", Vector2.ZERO)
	_player.global_position = Vector2(float(cell.x + 1) * tile + 14.0, float(cell.y + 1) * tile - 11.0)
	await _frames(150)
	root.get_node("UI").get("hud").call("clear_notes")
	for want in [not red, red]:
		for _i in 600:
			if bool(bank.get("locked")) == want:
				break
			await _frames(1)
	_aim(cell)
	await _frames(2)
	root.warp_mouse(root.get_canvas_transform() * bank.global_position)
	await _frames(20)
	_aim(cell)
	await _frames(3)
	var right: bool = bool(bank.get("locked")) == red
	return _save_to(where) and right


func _aim(cell: Vector2i) -> void:
	var cam: Camera2D = _player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(5.0, 5.0)
	cam.global_position = Vector2(cell) * float(_world.TILE) + Vector2(8.0, -8.0)
	cam.reset_smoothing()


func _save_to(where: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(where)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_heist_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
