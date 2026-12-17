extends SceneTree
## Кадры замочка на сундуке (ADR-007, этап 2, #1298; Chest.stash):
##  * docs/img/shots/chest_stash_world.png — два сундука у прилавка: слева с латунным замочком
##    (хозяйство его не трогает), справа обычный;
##  * docs/img/shots/chest_stash.png — окно своего сундука на ПК: кнопка «Замочек» нажата, в
##    заголовке «с замочком», курсор на кнопке — подсказка, что замочек значит.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/chest_stash_shot.gd -- --seed=31337
## Классы с автозагрузками в --script заранее не компилируются — постройки берутся через load().

const OUT_WORLD: String = "res://docs/img/shots/chest_stash_world.png"
const OUT_WINDOW: String = "res://docs/img/shots/chest_stash.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("chest_stash_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("chest_stash_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.3)
	game.set("help_hidden", true)
	game.set("game_time", 30.0)
	await _frames(8)
	# Ровная травяная площадка в стороне от лагеря.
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
	player.global_position = Vector2(float((mid - 1) * int(world.TILE)) + 8.0, float(row * int(world.TILE)) - 11.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var stand: int = row - 1
	var stash_c: Vector2i = Vector2i(mid - 3, stand)
	var plain_c: Vector2i = Vector2i(mid + 3, stand)
	var stall_c: Vector2i = Vector2i(mid + 1, stand)
	for pair in [["Chest", stash_c], ["Chest", plain_c], ["Stall", stall_c]]:
		base.place_machine(String(pair[0]), pair[1])
	var uid: int = int(player.get("net_uid")) if player.get("net_uid") != null else 0
	for c in [stash_c, plain_c, stall_c]:
		var m = world.machines.get(c)
		if m == null:
			continue
		if m.has_method("stamp"):
			m.call("stamp", player)
		elif m.get("owner_uid") != null:
			m.set("owner_uid", uid)
		m.set_process(false)
	var stash = world.machines.get(stash_c)
	var plain = world.machines.get(plain_c)
	for e in [[IDs.I.GLASS, 12], [IDs.I.IRON_INGOT, 8], [IDs.I.COAL, 20]]:
		stash.call("receive_item", int(e[0]), int(e[1]))
	plain.call("receive_item", IDs.I.SAND, 16)
	stash.call("set_stash", player, true)
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud == null:
		print("chest_stash_shot: нет HUD")
		quit(1)
		return
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		var aim: CanvasItem = hud.get(layer)
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(4.0, 4.0)
		cam.global_position = Vector2(float(mid * int(world.TILE)) + 8.0, float(stand * int(world.TILE)) - 4.0)
		cam.reset_smoothing()
	await _frames(8)
	var ok_world: bool = _save(OUT_WORLD)
	# Окно своего сундука: кнопка нажата, курсор на ней — подсказка.
	if cam != null:
		cam.zoom = Vector2(2.0, 2.0)
	ui.call("open_chest", stash)
	await _frames(6)
	var panel: Control = ui.get("panel")
	var r: Rect2 = panel.call("_stash_rect")
	panel.set("mouse_pos", r.get_center())
	panel.queue_redraw()
	await _frames(6)
	var ok_window: bool = _save(OUT_WINDOW)
	quit(0 if ok_world and ok_window else 1)


func _save(res_path: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(res_path)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("chest_stash_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
