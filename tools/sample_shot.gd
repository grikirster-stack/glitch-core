extends SceneTree
## Кадры окна образца (ADR-007, этап 0, #1309; SamplePanel):
##  * docs/img/shots/sample_bench.png — окно верстака на ПК: «без образца» и всё, что котик
##    умеет делать лапками; только что выбрано стекло — оно в рамке, внизу сказано, что нужно
##    мастеру;
##  * docs/img/shots/sample_cart.png — окно тележки: «всё подряд», вещи из сундука за ней и из
##    рюкзака; тележка возит только уголь;
##  * с флагом --order — docs/img/shots/order_list.png: окно ящика заказа (стекло 2/6), поверх
##    него — список вещей для второй ячейки ряда (#1362);
##  * с флагом --queue — docs/img/shots/sample_queue.png: окно верстака с очередью образцов —
##    зеркало, потом стекло: номера на клетках, внизу ответ на выбор.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/sample_shot.gd -- --seed=31337
## Классы с автозагрузками в --script заранее не компилируются — постройки берутся через load().

const OUT_BENCH: String = "res://docs/img/shots/sample_bench.png"
const OUT_CART: String = "res://docs/img/shots/sample_cart.png"
const OUT_ORDER: String = "res://docs/img/shots/order_list.png"
const OUT_QUEUE: String = "res://docs/img/shots/sample_queue.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("sample_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("sample_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var db: Node = root.get_node("DB")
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
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	player.set("vel", Vector2.ZERO)
	# Середина игры: котик видел сырьё — рецептов «лапками» открыто много.
	var inv = player.get("inv")
	for r in db.get("recipes"):
		for k in (r.get("in", {}) as Dictionary).keys():
			inv.call("mark_seen", int(k))
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var stand: int = row - 1
	var bench_c: Vector2i = Vector2i(mid - 4, stand)
	var src_c: Vector2i = Vector2i(mid + 2, stand)
	var cart_c: Vector2i = Vector2i(mid + 3, stand)
	for pair in [["Bench", bench_c], ["Chest", bench_c + Vector2i(1, 0)], ["Chest", src_c], ["Cart", cart_c],
			["Chest", cart_c + Vector2i(3, 0)]]:
		base.place_machine(String(pair[0]), pair[1])
	for c in [bench_c, bench_c + Vector2i(1, 0), src_c, cart_c, cart_c + Vector2i(3, 0)]:
		var m = world.machines.get(c)
		if m != null and m.has_method("stamp"):
			m.call("stamp", player)
	var src = world.machines.get(src_c)
	for e in [[IDs.I.COAL, 20], [IDs.I.LOG, 12], [IDs.I.GLASS, 6], [IDs.I.SAND, 16]]:
		src.call("receive_item", int(e[0]), int(e[1]))
	world.machines.get(bench_c + Vector2i(1, 0)).call("receive_item", IDs.I.SAND, 10)
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud == null:
		print("sample_shot: нет HUD")
		quit(1)
		return
	hud.call("clear_notes")
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(2.0, 2.0)
		cam.reset_smoothing()
	if OS.get_cmdline_user_args().has("--order"):
		quit(0 if await _order_shot(world, ui, player, base, mid, row) else 1)
		return
	if OS.get_cmdline_user_args().has("--queue"):
		quit(0 if await _queue_shot(world, ui, player, bench_c, row) else 1)
		return
	# Окно верстака: выбрали стекло.
	player.global_position = Vector2(float((bench_c.x - 1) * int(world.TILE)) + 8.0, float(row * int(world.TILE)) - 11.0)
	player.set("facing", 1)
	var bench = world.machines.get(bench_c)
	ui.call("open_sample", bench)
	await _frames(4)
	var panel: Control = ui.get("sample")
	panel.call("pick", IDs.I.GLASS)
	panel.call("show_current")
	await _frames(6)
	var ok_bench: bool = _save(OUT_BENCH)
	panel.call("close")
	# Окно тележки: возит только уголь.
	player.global_position = Vector2(float((cart_c.x + 1) * int(world.TILE)) + 8.0, float(row * int(world.TILE)) - 11.0)
	player.set("facing", -1)
	var cart = world.machines.get(cart_c)
	cart.call("set_sample_by", player, IDs.I.COAL)
	await _frames(4)
	ui.call("open_sample", cart)
	await _frames(6)
	var ok_cart: bool = _save(OUT_CART)
	var bench_ok: bool = int(bench.get("sample")) == IDs.I.GLASS and int(cart.get("only")) == IDs.I.COAL
	print("sample_shot: образец верстака %d, груз тележки %d" % [int(bench.get("sample")), int(cart.get("only"))])
	quit(0 if ok_bench and ok_cart and bench_ok else 1)


## Окно верстака с очередью образцов: зеркало, потом стекло — номера на клетках.
func _queue_shot(world: Node, ui: Node, player: Node2D, bench_c: Vector2i, row: int) -> bool:
	player.global_position = Vector2(float((bench_c.x - 1) * int(world.TILE)) + 8.0, float(row * int(world.TILE)) - 11.0)
	player.set("facing", 1)
	var bench = world.machines.get(bench_c)
	ui.call("open_sample", bench)
	await _frames(4)
	var panel: Control = ui.get("sample")
	panel.call("pick", IDs.I.MIRROR)
	panel.call("pick", IDs.I.GLASS)
	panel.call("show_current")
	await _frames(6)
	var queue: Array = Array(bench.get("queue"))
	print("sample_shot: очередь верстака %s" % str(queue))
	return queue == [IDs.I.MIRROR, IDs.I.GLASS] and _save(OUT_QUEUE)


## Окно ящика заказа: в первой ячейке стекло 2/6, поверх окна — список вещей для второй.
func _order_shot(world: Node, ui: Node, player: Node2D, base: GDScript, mid: int, row: int) -> bool:
	var box_c: Vector2i = Vector2i(mid + 10, row - 1)
	base.place_machine("OrderBox", box_c)
	var box = world.machines.get(box_c)
	if box == null:
		print("sample_shot: ящик заказа не встал")
		return false
	box.set("owner_uid", int(load("res://scripts/world/worm_pets.gd").call("uid_of", player)))
	box.call("set_order", 0, IDs.I.GLASS)
	box.call("step", 0, false)
	box.call("step", 0, false)
	box.call("receive_item", IDs.I.GLASS, 2)
	player.global_position = Vector2(float((box_c.x - 1) * int(world.TILE)) + 8.0, float(row * int(world.TILE)) - 11.0)
	player.set("facing", 1)
	await _frames(4)
	ui.call("open_chest", box)
	await _frames(4)
	ui.call("open_order_list", box, 1)
	await _frames(8)
	var list: Control = ui.get("sample")
	var shown: bool = bool(list.call("over_panel"))
	print("sample_shot: список поверх окна ящика — %s, вещей %d" % [str(shown), (list.call("choices") as Array).size()])
	return shown and _save(OUT_ORDER)


func _save(res_path: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(res_path)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("sample_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
