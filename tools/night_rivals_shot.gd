extends SceneTree
## Кадр «Тени и ниндзя не дружат» (docs/adr/0024-night-rivals.md, docs/cats.md): ночь, слева
## ниндзя бросил звёздочку, а на её пути тень; справа Большой Мур шипит «ШШШ!», и тени бегут
## от него. Котик стоит рядом с Муром — docs/img/shots/night_rivals.png.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/night_rivals_shot.gd -- --seed=31337
## Ключи: --out=путь. Классы с автозагрузками в --script заранее не компилируются — сущности
## берутся через load().

const OUT: String = "res://docs/img/shots/night_rivals.png"
const HARD_LIMIT: float = 40.0
## Состояние ниндзя «замах» (NinjaCat.St.WINDUP): на лапке блестит звёздочка.
const NINJA_WINDUP: int = 1

var _elapsed: float = 0.0
var _out: String = OUT


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("night_rivals_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("night_rivals_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.80)
	game.set("game_time", 30.0)
	await _frames(8)
	# Ровная травяная площадка в стороне от лагеря: 34 клетки, над ней небо.
	var mid: int = int(world.beacon_cell.x) - 48
	var row: int = int(world.surface[mid])
	for x in range(mid - 20, mid + 21):
		for y in range(row - 9, row):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, row, IDs.T.GRASS)
		world.set_tile(x, row + 1, IDs.T.DIRT)
	# Деревья и кусты площадки в кадр не идут: за ними не видно, кто куда бежит.
	var mid_x: float = float(mid * int(world.TILE))
	for plant in world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 26.0 * float(world.TILE):
			(plant as Node2D).visible = false
	# Гирлянды над площадкой: ночью без света не видно, кто на кого шипит.
	for dx in [-13, -9, -5, -1, 3, 7, 11]:
		world.set_tile(mid + dx, row - 5, IDs.T.GARLAND)
	var floor_y: float = float(row * int(world.TILE))
	var at: Callable = func(dx: int, h: float) -> Vector2:
		return Vector2(float((mid + dx) * int(world.TILE)) + 8.0, floor_y - h * 0.5 - 0.5)
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	player.global_position = at.call(0, 22.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	# Справа: Большой Мур шипит, тени бегут от него.
	var mur = load("res://scripts/entities/giant_cat.gd").create(at.call(3, 42.0), 5)
	world.add_world_node(mur)
	mur.global_position = at.call(3, 42.0)
	mur.set("facing", 1)
	mur.set_physics_process(false)
	var ph_script: GDScript = load("res://scripts/entities/phantom.gd")
	var runners: Array = []
	for spec in [["echo", 8], ["shade", 11]]:
		var shade = ph_script.create(String(spec[0]))
		shade.player = player
		current_scene.add_child(shade)
		shade.global_position = at.call(int(spec[1]), 22.0)
		shade.force_flee(10.0, mur.global_position)
		shade.facing = 1
		shade.set_physics_process(false)
		runners.append(shade)
	# Слева: ниндзя замахнулся, звёздочка в полёте, на её пути тень.
	var ninja = load("res://scripts/entities/ninja_cat.gd").create(at.call(-12, 22.0), 7)
	world.add_world_node(ninja)
	ninja.global_position = at.call(-12, 22.0)
	ninja.set("facing", 1)
	ninja.set_physics_process(false)
	var blocker = ph_script.create("echo")
	blocker.player = player
	current_scene.add_child(blocker)
	blocker.global_position = at.call(-6, 22.0)
	blocker.facing = -1
	blocker.set_physics_process(false)
	var star = load("res://scripts/entities/shuriken.gd").create(at.call(-8, 22.0) + Vector2(4.0, -2.0),
			Vector2(float(Balance.SHURIKEN_SPEED), 0.0), ninja)
	world.add_world_node(star)
	star.global_position = at.call(-8, 22.0) + Vector2(4.0, -2.0)
	star.set_physics_process(false)
	# Все замерли на этом миге: никто никуда не уходит, «ШШШ!» висит над Муром.
	await _frames(6)
	ninja.set("state", NINJA_WINDUP)
	ninja.set("on_ground", true)
	ninja.queue_redraw()
	mur.set("state", 0)
	mur.set("_hiss_t", 1.6)
	mur.queue_redraw()
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(3.0, 3.0)
		cam.global_position = at.call(0, 22.0) + Vector2(0.0, -34.0)
		cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		# Прицел мыши и строки ленты в кадр не идут.
		for layer in ["_cross", "_build_fx"]:
			var aim: CanvasItem = hud.get(layer)
			if aim != null:
				aim.visible = false
		hud.call("clear_notes")
	await _frames(8)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("night_rivals_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
