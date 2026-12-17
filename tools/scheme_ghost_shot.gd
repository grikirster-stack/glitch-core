extends SceneTree
## Кадры тетради схем (docs/logic.md): призрак «Мелодии» наполовину построен —
## docs/img/shots/scheme_ghost.png; тетрадь на «Моей схеме» с кнопками —
## docs/img/shots/scheme_mine.png; та же страница, пока пишут своё имя схемы, —
## docs/img/shots/scheme_rename.png.
##
## Классы с автозагрузками (GhostPlan, SchemeBook) в --script заранее не компилируются —
## скрипты берутся через load(), цвета луча числами (R = 1, G = 2, B = 4).
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/scheme_ghost_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/scheme_ghost.png"
const OUT_BOOK: String = "res://docs/img/shots/scheme_mine.png"
const OUT_RENAME: String = "res://docs/img/shots/scheme_rename.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var world: Node = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("scheme_ghost_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("scheme_ghost_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.42)
	await _frames(30)
	var o: Vector2i = Vector2i(world.W / 2 - 60, 12)
	for x in range(o.x - 6, o.x + 16):
		for y in range(o.y - 6, o.y + 3):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, o.y + 1, IDs.T.STONE)
	var book = ui.get("schemes")
	var gp: GDScript = load("res://scripts/world/ghost_plan.gd")
	var mel: Dictionary = {}
	for pg in book.PAGES:
		if String(pg["title"]) == "Мелодия":
			mel = pg
	gp.start(mel, o)
	# Половина построена: огонёк, мигалка, два пианино и задержка.
	_put("Ember", o, 0)
	_put("Blinker", o + Vector2i(1, 0), 0)
	_put("Piano", o + Vector2i(3, 0), 0)
	_put("Delay", o + Vector2i(4, 0), 0)
	_put("Piano", o + Vector2i(5, 0), 0)
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(o + Vector2i(-3, 0)) + Vector2(0.0, -4.0)
		# Новая игра начинается показом двора (ViewZoom.intro): четыре секунды общий план
		# сам пишет зум камеры — для кадра его обрываем.
		var vz = player.get("view_zoom")
		if vz != null:
			vz.skip_intro()
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(4.2, 4.2)
			cam.global_position = world.cell_to_world(o + Vector2i(4, -1))
			cam.reset_smoothing()
	var hud: Node = ui.get("hud")
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	await _frames(40)
	var e1: int = _save(OUT)
	# Своя схема: запомнить построенное и открыть тетрадь на ней.
	if hud != null:
		hud.visible = true
	# Свои схемы игрока в профиле не трогаем: запомнить, снять кадр, вернуть как было.
	var profile: GDScript = load("res://scripts/core/profile.gd")
	var keep: Array = profile.read_schemes()
	profile.write_schemes([])
	if player != null:
		player.global_position = world.cell_to_world(o + Vector2i(4, 0)) + Vector2(0.0, -4.0)
	await _frames(4)
	book.capture()
	book.open(book.PAGES.size())
	await _frames(6)
	var e2: int = _save(OUT_BOOK)
	# Своё имя: нажали на название — строка ввода, имя набрано, Enter ещё не нажат.
	book.start_rename()
	book.name_edit.text = "Дверь для мамы"
	book.name_edit.caret_column = book.name_edit.text.length()
	await _frames(6)
	var e3: int = _save(OUT_RENAME)
	book.cancel_rename()
	profile.write_schemes(keep)
	print("scheme_ghost_shot: %s (%d), %s (%d), %s (%d)" % [OUT, e1, OUT_BOOK, e2, OUT_RENAME, e3])
	quit(0 if e1 == OK and e2 == OK and e3 == OK else 1)


func _save(out: String) -> int:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _put(kind: String, cell: Vector2i, dir: int):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine(kind, cell):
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
