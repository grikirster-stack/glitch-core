extends SceneTree
## Кадры заводного котика (ADR-008, docs/clockwork.md):
##   * docs/img/shots/clockwork.png — три пульта: котик идёт по ленте (выполняемая клетка в
##     рамке), котик упёрся в стену («Не могу: стена», клетка ленты красная), повёрнутый пульт с
##     длинной лентой в два ряда;
##   * docs/img/shots/clockwork_panel.png — окно пульта: лента, курсор, палитра, пуск.
## С ключом --phone — ещё и окно на телефоне лёжа с отказом котика, в .work/shots/ (в репозиторий не идёт).
##
## Классы с автозагрузками (машины) в --script не компилируются заранее — команды ленты здесь
## числами: 1 — шаг, 2 — кругом, 3 — жди; состояния: 1 — идёт, 3 — отказ.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/clockwork_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/clockwork.png"
const OUT_PANEL: String = "res://docs/img/shots/clockwork_panel.png"
const OUT_PHONE: String = "res://.work/shots/clockwork_panel_%s.png"
const HARD_LIMIT: float = 60.0
const STEP: int = 1
const TURN: int = 2
const WAIT: int = 3

var _elapsed: float = 0.0
var world: Node = null
var game: Node = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("clockwork_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("clockwork_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	game.set("time_of_day", 0.42)
	await _frames(30)   # иконки построек (MachineIcons) пекутся в первые кадры
	var o: Vector2i = Vector2i(world.W / 2 - 60, 10)
	for x in range(o.x - 4, o.x + 22):
		for y in range(o.y - 4, o.y + 12):
			world.set_tile(x, y, IDs.T.AIR)
	for x in range(o.x - 4, o.x + 22):
		world.set_tile(x, o.y + 1, IDs.T.STONE)
		world.set_tile(x, o.y + 5, IDs.T.STONE)
		world.set_tile(x, o.y + 9, IDs.T.STONE)
	# 1. Котик идёт: вторая команда из пяти.
	var walk = _put(o + Vector2i(4, 0), 0, [STEP, STEP, TURN, STEP, WAIT])
	_pose(walk, Vector2i(3, 0), 1, 1, 0, 1)
	# 2. Котик упёрся в стену: «не могу».
	var r2: Vector2i = o + Vector2i(4, 4)
	world.set_tile(r2.x + 3, r2.y, IDs.T.STONE)
	world.set_tile(r2.x + 3, r2.y - 1, IDs.T.STONE)
	var stuck = _put(r2, 0, [STEP, STEP, STEP, STEP])
	_pose(stuck, Vector2i(2, 0), 1, 3, 1, 1)
	# 3. Пульт повёрнут: котик слева, лента длинная — в два ряда.
	var long = _put(o + Vector2i(10, 8), 1, [STEP, STEP, STEP, TURN, WAIT, STEP, STEP, TURN, WAIT, STEP, STEP, STEP])
	await _frames(20)
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(o + Vector2i(1, 4)) + Vector2(0.0, -4.0)
		# Пустая лапа: призрак постройки у курсора в кадр не попадает.
		var inv = player.get("inv")
		for i in inv.hotbar_size:
			if inv.slots[i].is_empty():
				inv.selected = i
				break
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(3.4, 3.4)
			cam.global_position = world.cell_to_world(o + Vector2i(8, 4))
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	await _frames(50)
	var e1: int = _save(OUT)
	print("clockwork_shot: %s (%d)" % [OUT, e1])
	# Окно пульта: лента из семи команд, курсор после третьей.
	var e2: int = FAILED
	if ui != null and player != null and long != null:
		long.call("set_tape", [STEP, STEP, TURN, STEP, STEP, TURN, WAIT])
		player.global_position = world.cell_to_world(long.cell) + Vector2(0.0, -4.0)
		await _frames(4)
		ui.call("open_clockwork", long)
		var panel: Node = ui.get("clockwork")
		panel.call("set_caret", 3)
		await _frames(20)
		e2 = _save(OUT_PANEL)
		print("clockwork_shot: %s (%d)" % [OUT_PANEL, e2])
		if OS.get_cmdline_user_args().has("--phone"):
			long.set("state", 3)
			long.set("why", 1)
			long.set("cur", 3)
			ui.set("touch_on", true)
			await _frames(20)
			print("clockwork_shot: лёжа (%d)" % _save(OUT_PHONE % "wide"))
	quit(0 if e1 == OK and e2 == OK else 1)


## Поставить котика как посреди программы: клетка (смещение от пульта), сторона, состояние,
## причина отказа и клетка ленты. Такт заморожен: кадр не уезжает.
func _pose(m, at: Vector2i, face: int, state: int, why: int, cur: int) -> void:
	if m == null:
		return
	m.set("at_home", false)
	m.set("cat", at)
	m.set("face", face)
	m.set("state", state)
	m.set("why", why)
	m.set("cur", cur)
	m.set("_left", 1.0e6)
	m.queue_redraw()


func _save(out: String) -> int:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _put(cell: Vector2i, dir: int, tape: Array):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine("Clockwork", cell):
		push_error("clockwork_shot: пульт не встал в %s" % str(cell))
		return null
	var m = world.machines[cell]
	m.dir = dir
	m._on_turned()
	m.call("set_tape", tape)
	return m


func _frames(n: int) -> void:
	for i in n:
		await process_frame
