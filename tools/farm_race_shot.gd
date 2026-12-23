extends SceneTree
## Кадры датчика «ГОНКА» (docs/adr/0036-farm-light.md), телефон, интерфейс 150 %:
##  * docs/img/shots/farm_race.png — вражда, двор отстаёт: зелёный луч зовёт продавца к прилавку;
##  * docs/img/shots/farm_race_lead.png — смена обошла соперника: луч погас, строка «ты впереди»;
##  * docs/img/shots/farm_race_book.png — страница «Соперник впереди» в тетради.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/farm_race_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/"
const HARD_LIMIT: float = 120.0

var _elapsed: float = 0.0
var _world: Node = null
var _base: GDScript = null
var _player: Node2D = null
var _mid: int = 0
var _stand: int = 0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("farm_race_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_race_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _put(kind: String, dx: int, dir: int = 0, dy: int = 0) -> Node:
	var c: Vector2i = Vector2i(_mid + dx, _stand + dy)
	_base.call("place_machine", kind, c)
	var m: Node = _world.machines.get(c)
	if m == null:
		push_error("farm_race_shot: не встало %s" % kind)
		return null
	m.set("dir", dir)
	if m.has_method("stamp"):
		m.call("stamp", _player)
	elif m.get("owner_uid") != null:
		m.set("owner_uid", int(_player.get("net_uid")) if _player.get("net_uid") != null else 0)
	return m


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
	_player.global_position = Vector2(float((_mid + 9) * int(_world.TILE)) + 8.0, float(row * int(_world.TILE)) - 11.0)
	_player.set("vel", Vector2.ZERO)
	_base = load("res://scripts/machines/machine_base.gd")
	# Вражда со Снежком: в прошлой смене у него 24 очка, у двора — пока ничего.
	var fair: Object = game.get("fair")
	fair.call("command", _player, 1)
	var uid: int = (fair.get("_members") as Dictionary).keys()[0]
	var yards: Dictionary = fair.get("_yards")
	var mine: Dictionary = yards[fair.get("_members")[uid]]
	mine["ready"] = true
	mine["phase"] = 4
	mine["target"] = 1
	yards[1]["history"] = [18, 18, 24]
	# «Соперник впереди»: огонёк, датчик «ГОНКА», пианино, прилавок.
	var ember: Node = _put("Ember", -2)
	ember.call("add_coal", 4)
	ember.call("set_color", 2)
	var sensor: Node = _put("Sensor", 0, 6)
	sensor.set("placed_by", uid)
	_put("Piano", 2)
	var stall: Node = _put("Stall", 4)
	(_put("Pail", 11) as Node).set("fish", 10)
	(stall.get("seller") as Node).call("hire", _player, 3)
	var ui: Node = root.get_node("UI")
	var hud: Node = ui.get("hud")
	ui.call("set_ui_scale", 1.5, false)
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	var cam: Camera2D = _player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(4.0, 4.0)
	cam.global_position = Vector2(float((_mid + 3) * int(_world.TILE)) + 8.0, float(_stand * int(_world.TILE)) - 24.0)
	cam.reset_smoothing()
	await _frames(150)
	hud.call("clear_notes")
	await _frames(5)
	var fine: bool = bool(sensor.get("on")) and bool((stall.get("seller") as Node).call("told_call"))
	fine = _save("farm_race.png") and fine
	fair.call("record", uid, "fish", 6)
	fair.call("record", uid, "stall", 2)
	await _frames(40)
	fine = not bool(sensor.get("on")) and fine
	fine = _save("farm_race_lead.png") and fine
	hud.call("clear_notes")
	ui.call("toggle_schemes")
	await _frames(20)
	var book: Node = ui.get("schemes")
	var pages: Array = book.call("pages")
	for i in pages.size():
		if String(pages[i]["s"]["title"]) == "Соперник впереди":
			ui.call("toggle_schemes", i)
	book.queue_redraw()
	await _frames(10)
	fine = _save("farm_race_book.png") and fine
	quit(0 if fine else 1)


func _save(file: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(OUT + file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_race_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
