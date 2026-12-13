extends SceneTree
## Кадр «Большой Мур и жители играют с мячиком» (docs/adr/0022-toy-ball.md, § 9): день, ровная
## поляна. Слева Большой Мур с поднятой лапой — мячик летит от него навесом к котику; справа
## житель Мурграда только что пнул второй мячик и кричит «Лови!» — docs/img/shots/ball_friends.png.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/ball_friends_shot.gd -- --seed=31337
## Ключи: --out=путь. Классы с автозагрузками в --script заранее не компилируются — сущности
## берутся через load().

const OUT: String = "res://docs/img/shots/ball_friends.png"
const HARD_LIMIT: float = 40.0
## Состояние «взмах» у жителя (BallChaser.St.SWING).
const CHASER_SWING: int = 3

var _elapsed: float = 0.0
var _out: String = OUT


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("ball_friends_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("ball_friends_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.32)
	game.set("game_time", 30.0)
	await _frames(8)
	# Ровная травяная поляна в стороне от лагеря: 40 клеток, над ней небо.
	var mid: int = int(world.beacon_cell.x) - 48
	var row: int = int(world.surface[mid])
	for x in range(mid - 20, mid + 21):
		for y in range(row - 9, row):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, row, IDs.T.GRASS)
		world.set_tile(x, row + 1, IDs.T.DIRT)
	# Деревьев и кустов на поляне нет: за ними не видно мячиков, а подсказка про дерево у
	# лап котика в кадр не идёт.
	var mid_x: float = float(mid * int(world.TILE))
	for plant in world.plants.duplicate():
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 26.0 * float(world.TILE):
			world.plants.erase(plant)
			(plant as Node).queue_free()
	var floor_y: float = float(row * int(world.TILE))
	var at: Callable = func(dx: float, h: float) -> Vector2:
		return Vector2(float(mid * int(world.TILE)) + 8.0 + dx, floor_y - h * 0.5 - 0.5)
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	player.global_position = at.call(0.0, 22.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	# Слева: Большой Мур замахнулся, мячик летит от него навесом к котику.
	var mur = load("res://scripts/entities/giant_cat.gd").create(at.call(-104.0, 42.0), 5)
	world.add_world_node(mur)
	mur.global_position = at.call(-104.0, 42.0)
	mur.set("facing", 1)
	mur.set_physics_process(false)
	var ball_script: GDScript = load("res://scripts/entities/toy_ball.gd")
	var lob = ball_script.create(at.call(-58.0, 10.0) + Vector2(0.0, -38.0), Vector2(190.0, -80.0))
	world.add_world_node(lob)
	lob.global_position = at.call(-58.0, 10.0) + Vector2(0.0, -38.0)
	lob.set("_spin", 0.9)
	lob.set_physics_process(false)
	# Справа: житель Мурграда только что пнул второй мячик — тот летит к котику.
	var cat = load("res://scripts/entities/village_cat.gd").create(2, Vector2(at.call(96.0, 22.0).x, floor_y - 11.0))
	world.add_world_node(cat)
	cat.position = Vector2(at.call(96.0, 22.0).x, floor_y - 11.0)
	cat.set("facing", -1)
	var pass_ball = ball_script.create(at.call(58.0, 10.0) + Vector2(0.0, -20.0), Vector2(-200.0, -60.0))
	world.add_world_node(pass_ball)
	pass_ball.global_position = at.call(58.0, 10.0) + Vector2(0.0, -20.0)
	pass_ball.set("_spin", 2.4)
	pass_ball.set_physics_process(false)
	# Все замерли на этом миге: лапа Мура поднята, житель в позе удара и кричит «Лови!».
	await _frames(6)
	mur.set("state", 0)
	mur.set("_bat_t", 0.2)
	mur.set("_hearts_t", 0.9)
	mur.queue_redraw()
	cat.set_process(false)
	cat.set("facing", -1)
	cat.get("chaser").set("state", CHASER_SWING)
	cat.call("say", "Лови!")
	cat.set("say_t", 6.0)
	cat.queue_redraw()
	lob.queue_redraw()
	pass_ball.queue_redraw()
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(3.0, 3.0)
		cam.global_position = at.call(0.0, 22.0) + Vector2(0.0, -34.0)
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
	print("ball_friends_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
