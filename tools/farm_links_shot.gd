extends SceneTree
## Кадр «что с чем связано» (ADR-007, этап 0, #1288; docs/workers.md): курсор на верстаке — рамка
## «рядом» (шесть клеток), голубые стрелки от сундука и ящика запроса к верстаку (отсюда мастер
## берёт), рыжая — от верстака к сундуку (сюда кладёт). Второй сундук стоит в восьми клетках, за
## рамкой: мастер его не видит — docs/img/shots/farm_links.png.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/farm_links_shot.gd -- --seed=31337
## Ключи: --out=путь. Классы с автозагрузками в --script заранее не компилируются — постройки
## берутся через load().

const OUT: String = "res://docs/img/shots/farm_links.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var _out: String = OUT


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("farm_links_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_links_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.3)
	game.set("help_hidden", true)
	game.set("game_time", 30.0)   # подсказка клавиш первых секунд в кадр не идёт
	await _frames(8)
	# Ровная травяная площадка в стороне от лагеря, над ней небо.
	var mid: int = int(world.beacon_cell.x) - 48
	var row: int = int(world.surface[mid])
	for x in range(mid - 22, mid + 23):
		for y in range(row - 11, row):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, row, IDs.T.GRASS)
		world.set_tile(x, row + 1, IDs.T.DIRT)
	var mid_x: float = float(mid * int(world.TILE))
	for plant in world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 26.0 * float(world.TILE):
			(plant as Node2D).visible = false
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	player.global_position = Vector2(float((mid - 7) * int(world.TILE)) + 8.0, float(row * int(world.TILE)) - 11.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	# Ящик запроса · верстак · сундук рядом · … · сундук в восьми клетках от верстака.
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var stand: int = row - 1
	var cells: Dictionary = {"RequestBox": Vector2i(mid - 4, stand), "Bench": Vector2i(mid - 2, stand),
			"Chest": Vector2i(mid + 1, stand)}
	for kind in cells.keys():
		base.place_machine(String(kind), cells[kind])
	var far: Vector2i = Vector2i(mid + 6, stand)
	base.place_machine("Chest", far)
	for c in cells.values() + [far]:
		var m = world.machines.get(c)
		if m != null:
			if m.has_method("stamp"):
				m.call("stamp", player)
			m.set_process(false)
	await _frames(6)
	var cam: Camera2D = player.get("camera")
	if cam != null:
		# Рамка «рядом» — тринадцать клеток: при таком зуме она целиком в кадре, и под землёй
		# тоже, — между карточкой цели наверху и хотбаром внизу.
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(2.25, 2.25)
		cam.global_position = Vector2(float((mid + 1) * int(world.TILE)) + 8.0, float(stand * int(world.TILE)) + 3.0)
		cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud == null:
		print("farm_links_shot: нет HUD")
		quit(1)
		return
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		var aim: CanvasItem = hud.get(layer)
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	# Связи верстака — как при курсоре на нём; слой больше не пересчитывает сам.
	var links: Node2D = hud.get("_farm_links")
	links.set_process(false)
	links.set("drawn", load("res://scripts/ui/farm_links.gd").links_at(cells["Bench"]))
	links.queue_redraw()
	await _frames(8)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_links_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
