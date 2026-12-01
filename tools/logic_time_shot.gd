extends SceneTree
## Кадры логики, пакет 3 (docs/logic.md): мелодия «мигалка → пианино → задержка → …»,
## выключатель с памятью «кнопка → защёлка → дверь», автомат «плитка → раздатчик» —
## docs/img/shots/logic_time.png; тетрадь схем на «Кодовом замке» —
## docs/img/shots/scheme_book.png.
##
## Классы с автозагрузками (Beams и машины) в --script не компилируются заранее —
## цвета луча здесь числами: R = 1, G = 2, B = 4.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/logic_time_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/logic_time.png"
const OUT_BOOK: String = "res://docs/img/shots/scheme_book.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var world: Node = null
var game: Node = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("logic_time_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("logic_time_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	game.set("time_of_day", 0.42)
	await _frames(30)   # иконки построек (MachineIcons) пекутся в первые кадры
	var o: Vector2i = Vector2i(world.W / 2 - 60, 10)
	for x in range(o.x - 3, o.x + 20):
		for y in range(o.y - 3, o.y + 12):
			world.set_tile(x, y, IDs.T.AIR)
	for x in range(o.x - 3, o.x + 20):
		world.set_tile(x, o.y + 1, IDs.T.STONE)
		world.set_tile(x, o.y + 5, IDs.T.STONE)
		world.set_tile(x, o.y + 9, IDs.T.STONE)
	# 1. Мелодия по кругу: огонёк → мигалка 2 с → ДО → задержка → МИ → задержка → СОЛЬ.
	_put("Ember", o, 0).set_color(4)   # синий
	_put("Blinker", o + Vector2i(1, 0), 3)
	_put("Piano", o + Vector2i(3, 0), 0)
	_put("Delay", o + Vector2i(5, 0), 2)
	_put("Piano", o + Vector2i(7, 0), 2)
	_put("Delay", o + Vector2i(9, 0), 2)
	_put("Piano", o + Vector2i(11, 0), 4)
	# 2. Выключатель с памятью: огонёк → кнопка → защёлка → дверь.
	var r2: Vector2i = o + Vector2i(0, 4)
	_put("Ember", r2, 0)
	_put("Button", r2 + Vector2i(2, 0), 0)
	var lt = _put("Latch", r2 + Vector2i(5, 0), 0)
	world.set_tile(r2.x + 9, r2.y, IDs.T.LIGHT_DOOR)
	world.set_tile(r2.x + 9, r2.y - 1, IDs.T.LIGHT_DOOR)
	lt.set_state(true, 1, 0)   # красный, вправо
	# 3. Автомат: огонёк → плитка → раздатчик, сундук с яблоками над ним.
	var r3: Vector2i = o + Vector2i(0, 8)
	_put("Ember", r3, 0).set_color(2)   # зелёный
	_put("Plate", r3 + Vector2i(3, 0), 0)
	_put("Dispenser", r3 + Vector2i(6, 0), 0)
	var ch = _put("Chest", r3 + Vector2i(6, -1), 0)
	ch.receive_item(IDs.I.APPLE, 6)
	world.beams.note_machines()
	for k in 40:
		await process_frame
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(r3 + Vector2i(3, 0)) + Vector2(0.0, -4.0)
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(3.4, 3.4)
			cam.global_position = world.cell_to_world(o + Vector2i(6, 4))
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	await _frames(50)
	var e1: int = _save(OUT)
	# Тетрадь схем на «Кодовом замке».
	if hud != null:
		hud.visible = true
	var book = ui.get("schemes") if ui != null else null
	var e2: int = FAILED
	if book != null:
		book.open(2)
		await _frames(6)
		e2 = _save(OUT_BOOK)
	print("logic_time_shot: %s (%d), %s (%d), защёлка %s" % [OUT, e1, OUT_BOOK, e2, str(lt.on)])
	quit(0 if e1 == OK and e2 == OK else 1)


func _save(out: String) -> int:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _put(kind: String, cell: Vector2i, dir: int):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine(kind, cell):
		push_error("logic_time_shot: %s не встал в %s" % [kind, str(cell)])
		return null
	var m = world.machines[cell]
	m.dir = dir
	m._on_turned()
	if m.has_method("add_coal"):
		m.add_coal(4)
	return m


func _frames(n: int) -> void:
	for i in n:
		await process_frame
