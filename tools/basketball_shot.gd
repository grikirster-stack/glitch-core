extends SceneTree
## Кадр баскетбола (docs/adr/0022-toy-ball.md, этап 7; docs/rubber.md; #1533): ровная площадка, два
## кольца друг напротив друга, котик бросает мяч дугой в правое кольцо; в левом только что
## попадание — над щитом «ПОПАЛ!» и салют, мяч падает сквозь сетку. docs/img/shots/basketball.png
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/basketball_shot.gd -- --seed=31337
## Ключи: --out=путь — куда записать.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/basketball.png"
## Кольца стоят в стольких клетках от середины площадки.
const HALF: int = 9

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("basketball_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("basketball_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	var out: String = OUT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.3)
	game.set("game_time", 30.0)
	await _frames(10)
	# Ровная травяная площадка в стороне от лагеря; деревья поля в кадр не идут.
	var tile: int = int(world.TILE)
	var mid: int = int(world.beacon_cell.x) - 48
	var row: int = int(world.surface[mid])
	for x in range(mid - 20, mid + 21):
		for y in range(row - 12, row):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, row, IDs.T.GRASS)
		world.set_tile(x, row + 1, IDs.T.DIRT)
	var mid_x: float = float(mid * tile)
	for plant in world.plants:
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x - mid_x) < 26.0 * float(tile):
			(plant as Node2D).visible = false
	var floor_y: float = float(row * tile)
	# Два кольца друг напротив друга: левое смотрит вправо, правое — влево.
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var left_c: Vector2i = Vector2i(mid - HALF, row - 1)
	var right_c: Vector2i = Vector2i(mid + HALF, row - 1)
	var left_ok: bool = mb.place_machine("Hoop", left_c)
	var right_ok: bool = mb.place_machine("Hoop", right_c)
	if not left_ok or not right_ok:
		push_error("basketball_shot: кольца не встали (%s, %s)" % [str(left_ok), str(right_ok)])
		quit(1)
		return
	var left = world.machines[left_c]
	var right = world.machines[right_c]
	right.turn()
	left.set("score", 3)
	left.set("hit_seq", 3)
	right.set("score", 2)
	# Котик бросает мяч в правое кольцо: мяч на дуге; второй мяч только что упал в левое кольцо.
	player.global_position = Vector2(float((mid - 1) * tile) + 8.0, floor_y - 11.5)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	# В лапе — ещё один мяч: плашка над хотбаром говорит, как его бросать.
	var inv = player.get("inv")
	inv.call("add", IDs.I.BASKETBALL, 2)
	var slots: Array = inv.get("slots")
	for i in slots.size():
		if int(slots[i].get("id")) == IDs.I.BASKETBALL:
			inv.set("selected", i)
			break
	var ball_class: GDScript = load("res://scripts/entities/toy_ball.gd")
	var ring: Vector2 = right.call("ring_center")
	var hand: Vector2 = player.global_position + Vector2(0.0, -6.0)
	var vel: Vector2 = ball_class.call("aimed", hand, ring)
	# Точка дуги через треть секунды после броска.
	var t: float = 0.3
	var on_arc: Vector2 = hand + vel * t + Vector2(0.0, 0.5 * 900.0 * t * t)
	var flying: Node2D = ball_class.call("create", on_arc, vel)
	flying.set("basket", true)
	world.call("add_world_node", flying)
	flying.global_position = on_arc
	flying.set_physics_process(false)
	var left_ring: Vector2 = left.call("ring_center")
	var scored: Node2D = ball_class.call("create", left_ring + Vector2(0.0, 7.0), Vector2.ZERO)
	scored.set("basket", true)
	world.call("add_world_node", scored)
	scored.global_position = left_ring + Vector2(0.0, 7.0)
	scored.set_physics_process(false)
	left.set_physics_process(false)
	right.set_physics_process(false)
	left.call("_celebrate")
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(3.0, 3.0)
		cam.global_position = Vector2(mid_x + 8.0, floor_y - 52.0)
		cam.reset_smoothing()
	# Салют успевает раскрыться, «ПОПАЛ!» ещё висит, сетка колышется.
	await _frames(14)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("basketball_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
