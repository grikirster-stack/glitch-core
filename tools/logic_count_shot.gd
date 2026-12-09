extends SceneTree
## Кадр логики, набор 5 (docs/logic.md): счётчики — разряды числа. Луч идёт справа налево,
## поэтому число читается как обычно, старший разряд слева: «сотни ← десятки ← единицы ←
## кнопка ← огонёк». Три ряда: десятичное 109, двоичное 101 с лампой за старшим разрядом
## (котик на плитке — пятый гость),
## шестнадцатеричное 2F — docs/img/shots/logic_count.png.
##
## Классы с автозагрузками (Beams и машины) в --script не компилируются заранее —
## цвета луча здесь числами: R = 1, G = 2, B = 4.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/logic_count_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/logic_count.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var world: Node = null
var game: Node = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("logic_count_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("logic_count_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
	# 1. Десятичное число: сотни ← десятки ← единицы ← кнопка ← огонёк. На табло 109.
	_put("Ember", o + Vector2i(12, 0), 2)
	_put("Button", o + Vector2i(10, 0), 0)
	_row(o + Vector2i(8, 0), 0, [9, 0, 1])
	# 2. Три двоичных разряда и лампа за старшим. На табло 100; котик встанет на плитку —
	# пятый гость, 101.
	var r2: Vector2i = o + Vector2i(0, 4)
	_put("Ember", r2 + Vector2i(12, 0), 2).set_color(2)   # зелёный
	_put("Plate", r2 + Vector2i(10, 0), 0)
	_row(r2 + Vector2i(8, 0), 1, [0, 0, 1])
	_put("SignalLamp", r2 + Vector2i(2, 0), 0)
	# 3. Шестнадцать цифр: после девятки идут буквы. На табло 2F. Рычаг включён с самого
	# начала: луч горит, а счёт стоит — считается только фронт.
	var r3: Vector2i = o + Vector2i(0, 8)
	_put("Ember", r3 + Vector2i(12, 0), 2).set_color(4)   # синий
	_put("Lever", r3 + Vector2i(10, 0), 0).set_on(true)
	_row(r3 + Vector2i(8, 0), 3, [15, 2])
	world.beams.note_machines()
	for k in 40:
		await process_frame
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(r2 + Vector2i(10, 0)) + Vector2(0.0, -4.0)
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(3.4, 3.4)
			cam.global_position = world.cell_to_world(o + Vector2i(7, 4))
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	await _frames(50)
	var e1: int = _save(OUT)
	print("logic_count_shot: %s (%d)" % [OUT, e1])
	quit(0 if e1 == OK else 1)


## Счётчики через клетку, от младшего разряда влево; dir — настройка основания.
func _row(first: Vector2i, dir: int, digits: Array) -> void:
	for i in digits.size():
		var m = _put("Counter", first + Vector2i(-2 * i, 0), dir)
		if m != null:
			m.set("value", int(digits[i]))
			m.queue_redraw()


func _save(out: String) -> int:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _put(kind: String, cell: Vector2i, dir: int):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine(kind, cell):
		push_error("logic_count_shot: %s не встал в %s" % [kind, str(cell)])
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
