extends SceneTree
## Кадры «хозяйство слушает свет» (docs/adr/0036-farm-light.md):
##  * docs/img/shots/farm_light.png — день: рыбы мало, датчик «ПУСТО» пустил красный луч — удочка
##    ждёт; заказ не набран — зелёный луч зовёт мастера к верстаку;
##  * docs/img/shots/farm_light_night.png — ночь: накопитель светит белым, мастер работает,
##    а рыбак спит;
##  * docs/img/shots/farm_light_clockwork.png — заводной котик возит в ящик заказа по мигалке, а прилавок
##    под красным лучом закрыт, пока его заказ не набран;
##  * docs/img/shots/farm_light_book.png — телефон, интерфейс 150 %: страница «Пруд дышит» в тетради.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/farm_light_shot.gd -- --seed=31337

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
		print("farm_light_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_light_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _put(kind: String, dx: int, dir: int = 0, dy: int = 0) -> Node:
	var c: Vector2i = Vector2i(_mid + dx, _stand + dy)
	_base.call("place_machine", kind, c)
	var m: Node = _world.machines.get(c)
	if m == null:
		push_error("farm_light_shot: не встало %s" % kind)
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
	for x in range(_mid - 52, _mid + 27):
		for y in range(row - 14, row):
			_world.set_tile(x, y, IDs.T.AIR)
		_world.set_tile(x, row, IDs.T.GRASS)
		for y in range(row + 1, row + 5):
			_world.set_tile(x, y, IDs.T.DIRT)
	var mid_x: float = float(_mid * int(_world.TILE))
	for plant in _world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 54.0 * float(_world.TILE):
			(plant as Node2D).visible = false
	_player = current_scene.get("player")
	_player.get("view_zoom").call("skip_intro")
	_player.set("look", Profile.DEFAULT_LOOK)
	_player.set("invuln", 1.0e9)
	_player.global_position = Vector2(float((_mid - 1) * int(_world.TILE)) + 8.0, float(row * int(_world.TILE)) - 11.0)
	_player.set("vel", Vector2.ZERO)
	_base = load("res://scripts/machines/machine_base.gd")
	# Пруд, удочка, датчик «ПУСТО» и красный огонёк.
	for x in range(_mid - 17, _mid - 9):
		for y in [row, row + 1]:
			_world.set_tile(x, y, IDs.T.AIR)
			_world.set_fluid(Vector2i(x, y), _world.FLUID_MAX)
	var rod: Node = _put("Rod", -9)
	_put("Sensor", -8, 5)
	var red: Node = _put("Ember", -5, 2)
	red.call("add_coal", 4)
	red.call("set_color", 1)
	var pail: Node = _put("Pail", -3)
	pail.set("fish", 20)
	# Заказ, датчик под ним, зелёный огонёк и верстак.
	var green: Node = _put("Ember", 1)
	green.call("add_coal", 4)
	green.call("set_color", 2)
	_put("Sensor", 3, 5)
	var box: Node = _put("OrderBox", 3, 0, -1)
	var bench: Node = _put("Bench", 5)
	var chest: Node = _put("Chest", 6)
	chest.call("receive_item", IDs.I.SAND, 40)
	box.call("set_order", 0, IDs.I.GLASS)
	bench.set("sample", IDs.I.GLASS)
	# Ночная смена: коллектор, накопитель, верстак.
	(_put("Pail", 17) as Node).set("fish", 10)
	_put("Collector", 10)
	var acc: Node = _put("Accumulator", 12)
	acc.set("color", 7)
	acc.set("stored", 100.0)
	var night_bench: Node = _put("Bench", 14)
	var night_chest: Node = _put("Chest", 15)
	night_chest.call("receive_item", IDs.I.SAND, 40)
	night_bench.set("sample", IDs.I.GLASS)
	rod.call("_look")
	var pond: Dictionary = rod.call("body")
	pond["fish"] = 3.0
	rod.call("_look")
	rod.call("hire", _player, 3)
	bench.call("hire", _player, 4)
	night_bench.call("hire", _player, 5)
	var ui: Node = root.get_node("UI")
	var hud: Node = ui.get("hud")
	ui.call("set_ui_scale", 1.5, false)
	hud.call("clear_notes")
	hud.visible = false
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	var cam: Camera2D = _player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(3.0, 3.0)
	cam.global_position = Vector2(float((_mid - 2) * int(_world.TILE)) + 8.0, float(_stand * int(_world.TILE)) - 20.0)
	cam.reset_smoothing()
	await _frames(240)
	pond["fish"] = 3.0
	await _frames(20)
	print("день: удочка %s, верстак %s" % [rod.call("status_line"), bench.call("status_line")])
	var fine: bool = bool(rod.call("told_stop")) and bool(bench.call("told_call"))
	fine = _save("farm_light.png") and fine
	game.set("time_of_day", Balance.NIGHT_START + 0.04)
	cam.global_position = Vector2(float((_mid + 8) * int(_world.TILE)) + 8.0, float(_stand * int(_world.TILE)) - 20.0)
	cam.reset_smoothing()
	await _frames(420)
	hud.call("clear_notes")
	await _frames(10)
	print("ночь: верстак %s, другой %s (состояние %s)" % [night_bench.call("status_line"), bench.call("status_line"), bench.get("state")])
	fine = bool(night_bench.call("night_on")) and fine
	fine = _save("farm_light_night.png") and fine
	game.set("time_of_day", 0.3)
	fine = await _clockwork(cam) and fine
	hud.call("clear_notes")
	hud.visible = true
	var book: Node = null
	ui.call("toggle_schemes")
	await _frames(20)
	book = ui.get("schemes")
	if book != null and book.get("page") != null:
		var pages: Array = book.call("pages")
		for i in pages.size():
			if String(pages[i]["s"]["title"]) == "Пруд дышит":
				ui.call("toggle_schemes", i)
		book.queue_redraw()
		await _frames(10)
		fine = _save("farm_light_book.png") and fine
	quit(0 if fine else 1)


## «Сначала заказ» и «Заводной подвоз» рядом: слева прилавок закрыт, справа котик везёт в ящик.
func _clockwork(cam: Camera2D) -> bool:
	var red: Node = _put("Ember", -45)
	red.call("add_coal", 4)
	red.call("set_color", 1)
	_put("Sensor", -43, 5)
	var keep: Node = _put("OrderBox", -43, 0, -1)
	keep.call("set_order", 0, IDs.I.GLASS)
	var stall: Node = _put("Stall", -41)
	var green: Node = _put("Ember", -37, 0, -1)
	green.call("add_coal", 4)
	green.call("set_color", 2)
	_put("Blinker", -36, 2, -1)
	_put("Sensor", -35, 5, -1)
	_put("Mirror", -34, 1, -1)
	var box: Node = _put("OrderBox", -35)
	box.call("set_order", 0, IDs.I.LOG)
	var con: Node = _put("Clockwork", -34)
	con.call("set_starter", 0)
	var chest: Node = _put("Chest", -32)
	chest.call("receive_item", IDs.I.LOG, 60)
	_player.global_position = Vector2(float((_mid - 39) * int(_world.TILE)) + 8.0, float((_stand + 1) * int(_world.TILE)) - 11.0)
	_player.set("vel", Vector2.ZERO)
	cam.global_position = Vector2(float((_mid - 38) * int(_world.TILE)) + 8.0, float(_stand * int(_world.TILE)) - 20.0)
	cam.zoom = Vector2(4.0, 4.0)
	cam.reset_smoothing()
	var got: int = 0
	for _i in 60:
		await _frames(20)
		got = int(box.call("have", IDs.I.LOG))
		if got >= 8 and int(con.get("hold_n")) > 0:
			break
	print("заводной подвоз: в ящике %d; прилавок: причина %d" % [got, int(stall.get("why"))])
	return _save("farm_light_clockwork.png") and got > 0 and int(stall.get("why")) == 6


func _save(file: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(OUT + file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_light_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
