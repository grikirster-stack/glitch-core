extends SceneTree
## Кадр «Тени и червь» (docs/adr/0024-night-rivals.md, docs/worms.md; #1316): ночь под
## гирляндами, ручной червь высунулся из норы и шипит «ШШ!», два копателя бегут от норы прочь.
## Котик стоит слева — docs/img/shots/worm_burrower.png.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/worm_burrower_shot.gd -- --seed=31337
## Ключи: --out=путь. Классы с автозагрузками в --script заранее не компилируются — сущности
## берутся через load().

const OUT: String = "res://docs/img/shots/worm_burrower.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var _out: String = OUT


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("worm_burrower_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("worm_burrower_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.80)
	game.set("game_time", 30.0)
	await _frames(8)
	# Ровная площадка в стороне от лагеря: трава сверху, под ней земля — копатели роют её.
	var mid: int = int(world.beacon_cell.x) - 48
	var row: int = int(world.surface[mid])
	for x in range(mid - 20, mid + 21):
		for y in range(row - 9, row):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, row, IDs.T.GRASS)
		world.set_tile(x, row + 1, IDs.T.DIRT)
	var mid_x: float = float(mid * int(world.TILE))
	for plant in world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 26.0 * float(world.TILE):
			(plant as Node2D).visible = false
	for dx in [-9, -5, -1, 3, 7, 11]:
		world.set_tile(mid + dx, row - 5, IDs.T.GARLAND)
	var floor_y: float = float(row * int(world.TILE))
	var at: Callable = func(dx: int, h: float) -> Vector2:
		return Vector2(float((mid + dx) * int(world.TILE)) + 8.0, floor_y - h * 0.5 - 0.5)
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	player.global_position = at.call(-3, 22.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	# Нора с червём: дома, шипит.
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var cell: Vector2i = Vector2i(mid, row - 1)
	base.place_machine("WormBurrow", cell)
	var burrow = world.machines.get(cell)
	burrow.call("adopt", player, 3)
	var ph_script: GDScript = load("res://scripts/entities/phantom.gd")
	for dx in [5, 8]:
		var digger = ph_script.create("burrower")
		digger.player = player
		current_scene.add_child(digger)
		digger.global_position = at.call(dx, 22.0)
		digger.force_flee(10.0, burrow.global_position)
		digger.facing = 1
		digger.set_physics_process(false)
	await _frames(6)
	burrow.set("_pet_t", 0.0)
	burrow.set("_hiss_t", 1.6)
	burrow.set_process(false)
	burrow.queue_redraw()
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(4.5, 4.5)
		cam.global_position = at.call(2, 22.0) + Vector2(0.0, -18.0)
		cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		# HUD в кадр не идёт: карточка задания и хотбар заслоняют ночь у норы.
		hud.call("clear_notes")
		hud.visible = false
	await _frames(8)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("worm_burrower_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
