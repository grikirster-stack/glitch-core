extends SceneTree
## Кадры лазутчика соседа (docs/adr/0034-neighbor-rivalry.md, «Лазутчик»), телефон, интерфейс 150 %:
##  * docs/img/shots/farm_spy.png — ночь вражды: лазутчик Снежка бежит от копилки с рыбкой.
## С «--all» — ещё лазутчик у копилки (user://spy_work.png) и строки журнала (user://spy_book.png).
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/farm_spy_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/"
const HARD_LIMIT: float = 150.0

var _elapsed: float = 0.0
var _world: Node = null
var _player: Node2D = null
var _mid: int = 0
var _stand: int = 0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("farm_spy_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_spy_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
	_mid = int(_world.beacon_cell.x) - 48
	var row: int = int(_world.surface[_mid])
	_stand = row - 1
	for x in range(_mid - 30, _mid + 31):
		for y in range(row - 14, row):
			_world.set_tile(x, y, IDs.T.AIR)
		_world.set_tile(x, row, IDs.T.GRASS)
		for y in range(row + 1, row + 5):
			_world.set_tile(x, y, IDs.T.DIRT)
	var mid_x: float = float(_mid * int(_world.TILE))
	for plant in _world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 32.0 * float(_world.TILE):
			(plant as Node2D).visible = false
	_player = current_scene.get("player")
	_player.get("view_zoom").call("skip_intro")
	_player.set("look", Profile.DEFAULT_LOOK)
	_player.set("invuln", 1.0e9)
	_stand_at(26)
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	base.call("place_machine", "Pail", Vector2i(_mid, _stand))
	for dx in [-8, -3, 4, 9]:
		_world.set_tile(_mid + int(dx), _stand - 4, IDs.T.LIGHT_CRYSTAL)
	var pail: Node = _world.machines.get(Vector2i(_mid, _stand))
	pail.call("stamp", _player)
	pail.set("fish", 20)
	var ui: Node = root.get_node("UI")
	var hud: Node = ui.get("hud")
	ui.call("set_ui_scale", 1.5, false)
	hud.set("quiet_card", true)
	# Волна налёта этой ночи в кадр не нужна: будто она уже была.
	root.get_node("Threat").set("last_raid_day", 4)
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	# Идёт вражда со Снежком, четвёртая ночь.
	var fair: RefCounted = game.get("fair")
	fair.call("command", _player, 1)
	await _frames(10)
	game.set("day_number", 4)
	fair.set("_day", 4)
	var books: Dictionary = fair.get("_yards")
	var book: Dictionary = books[(fair.get("_members") as Dictionary).values()[0]]
	book["phase"] = 4
	book["target"] = 1
	book["focus"] = 0
	book["ready"] = true
	await _frames(420)
	game.set("time_of_day", 0.736)   # пятая часть ночи: раньше лазутчик не выходит
	var spy: Node2D = null
	for _i in 600:
		await _frames(1)
		for p in get_nodes_in_group("phantom"):
			if int(p.get("spy")) > 0:
				spy = p
		if spy != null:
			break
	if spy == null:
		push_error("farm_spy_shot: лазутчик не пришёл · час %.2f · книга %s" % [fair.get("spy").call("night_hour"), str(book)])
		quit(1)
		return
	# Дорогу к копилке в кадре не ждём: ставим его за семь клеток.
	spy.global_position = Vector2(float((_mid - 7) * int(_world.TILE)) + 8.0, spy.global_position.y)
	for _i in 1800:
		await _frames(1)
		if absf(spy.global_position.x - (pail as Node2D).global_position.x) < 26.0:
			break
	await _frames(20)
	if OS.get_cmdline_user_args().has("--all"):
		_aim()
		await _frames(3)
		_save_to("user://spy_work.png")
	_stand_at(4)
	var stolen: bool = false
	for _i in 1800:
		await _frames(1)
		if int(spy.get("loot_fish")) > 0:
			stolen = true
			break
	for _i in 600:
		await _frames(1)
		if not is_instance_valid(spy) or absf(spy.global_position.x - (pail as Node2D).global_position.x) > 60.0:
			break
	_aim()
	await _frames(3)
	var fine: bool = _save_to(OUT + "farm_spy.png")
	if OS.get_cmdline_user_args().has("--all"):
		book["spies"] = [2, 1]
		fair.call("publish")
		ui.call("open_farm_page")
		await _frames(20)
		var journal: Control = ui.get("journal")
		var lines: Array = journal.get("_farm_lines")
		for i in lines.size():
			if String((lines[i].get("row", {}) as Dictionary).get("text", "")).begins_with("Лазутчики соседа"):
				journal.set("farm_scroll", i)
		journal.call("refresh_board")
		await _frames(10)
		_save_to("user://spy_book.png")
	quit(0 if fine and stolen else 1)


func _stand_at(dx: int) -> void:
	_player.global_position = Vector2(float((_mid + dx) * int(_world.TILE)) + 8.0, float((_stand + 1) * int(_world.TILE)) - 11.0)
	_player.set("vel", Vector2.ZERO)


func _aim() -> void:
	var cam: Camera2D = _player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(4.0, 4.0)
	cam.global_position = Vector2(float((_mid + 1) * int(_world.TILE)) + 8.0, float(_stand * int(_world.TILE)) - 24.0)
	cam.reset_smoothing()


func _save_to(where: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(where)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_spy_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
