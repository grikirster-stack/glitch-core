extends SceneTree
## Кадры «нехватка мастера — тоже заказ» (ADR-007, этап 3, § 3.7; #1331, OrderBox.derive):
##  * docs/img/shots/order_auto_world.png — стекольщик и мастер призм у одного ящика заказа:
##    хозяин заказал две призмы, ящик сам дописал «стекло 6», стекольщик делает стекло;
##  * docs/img/shots/order_auto.png — окно того же ящика на ПК: ряд «что держать» — призма 2 и
##    голубая строка «стекло 6», выбрана она: «мастеру: 2 из 6», курсор на ячейке —
##    подсказка «Строку дописал сам ящик…».
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/order_auto_shot.gd -- --seed=31337
## Классы с автозагрузками в --script заранее не компилируются — постройки берутся через load().

const OUT_WORLD: String = "res://docs/img/shots/order_auto_world.png"
const OUT_WINDOW: String = "res://docs/img/shots/order_auto.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("order_auto_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("order_auto_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
	player.global_position = Vector2(float((mid - 6) * int(world.TILE)) + 8.0, float(row * int(world.TILE)) - 11.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var stand: int = row - 1
	var glazier_c: Vector2i = Vector2i(mid - 3, stand)
	var chest_c: Vector2i = Vector2i(mid - 1, stand)
	var prism_c: Vector2i = Vector2i(mid + 2, stand)
	var box_c: Vector2i = Vector2i(mid + 4, stand)
	for pair in [["Bench", glazier_c], ["Chest", chest_c], ["Bench", prism_c], ["OrderBox", box_c]]:
		base.place_machine(String(pair[0]), pair[1])
	var uid: int = int(player.get("net_uid")) if player.get("net_uid") != null else 0
	for c in [glazier_c, chest_c, prism_c, box_c]:
		var m = world.machines.get(c)
		if m == null:
			continue
		if m.has_method("stamp"):
			m.call("stamp", player)
		elif m.get("owner_uid") != null:
			m.set("owner_uid", uid)
	var glazier = world.machines.get(glazier_c)
	var chest = world.machines.get(chest_c)
	var prismer = world.machines.get(prism_c)
	var box = world.machines.get(box_c)
	if glazier == null or chest == null or prismer == null or box == null:
		print("order_auto_shot: постройки не встали")
		quit(1)
		return
	chest.call("receive_item", IDs.I.SAND, 12)
	glazier.set("sample", IDs.I.GLASS)
	prismer.set("sample", IDs.I.PRISM)
	box.call("set_order", 0, IDs.I.PRISM)
	for i in 6:
		box.call("step", 0, false)   # 10 → 8 → 6 → 5 → 4 → 3 → 2
	box.call("derive")
	# Два стекла уже в ящике: стекольщик сделал их по автоматической строке и стучит над третьим.
	var glass_row: int = int(box.call("row_of", IDs.I.GLASS))
	if glass_row >= 0:
		box.call("put", IDs.I.GLASS, 2)
	glazier.call("hire", player, 3)
	prismer.call("hire", player, 4)
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud == null:
		print("order_auto_shot: нет HUD")
		quit(1)
		return
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		var aim: CanvasItem = hud.get(layer)
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	# Карточка обучения и подсказки в этом кадре не нужны: HUD целиком спрятан, подписи мест — в мире.
	hud.set("tutorial_text", "")
	hud.set("hint_text", "")
	hud.set("card_text", "")
	hud.set("card_need", 0)
	hud.visible = false
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(4.0, 4.0)
		cam.global_position = Vector2(float(mid * int(world.TILE)) + 8.0, float(stand * int(world.TILE)) - 6.0)
		cam.reset_smoothing()
	# Секунда с лишним: мастера спросили, есть ли дело, — стекольщик стучит, мастер призм ждёт стекла.
	await _frames(100)
	var ok_world: bool = _save(OUT_WORLD)
	# Окно ящика: выбрана автоматическая строка, курсор на её ячейке — подсказка.
	if cam != null:
		cam.zoom = Vector2(2.0, 2.0)
	ui.call("open_chest", box)
	await _frames(6)
	var panel: Control = ui.get("panel")
	glass_row = int(box.call("row_of", IDs.I.GLASS))
	if glass_row >= 0:
		panel.set("_order_sel", glass_row)
		var r: Rect2 = panel.call("_order_rect", glass_row)
		panel.set("mouse_pos", r.get_center())
	panel.queue_redraw()
	await _frames(6)
	var ok_window: bool = _save(OUT_WINDOW)
	print("order_auto_shot: строка стекла %d, автоматическая %s" % [glass_row, str(box.call("auto_at", glass_row))])
	quit(0 if ok_world and ok_window and glass_row >= 0 else 1)


func _save(res_path: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(res_path)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("order_auto_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
