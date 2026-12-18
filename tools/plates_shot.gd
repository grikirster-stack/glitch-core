extends SceneTree
## Кадр табличек лесенкой (стенд завода, находка 12; MachinePlates):
##   docs/img/shots/machine_plates.png — плотный ряд: пять нор с червями дома (имена лесенкой),
##   на этаже выше — верстак, ящики заказа вплотную и тележка (счёт и образцы врозь).
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/plates_shot.gd -- --seed=4242
## Ключи: --out=путь — куда записать; --full — весь экран (без ключа — ряд построек крупно, вдвое).
##
## Классы с автозагрузками в --script заранее не компилируются — мир и постройки берутся узлами,
## их поля и методы — по имени.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/machine_plates.png"
## Ступень WormBurrow.St.HOME: червь дома.
const WORM_HOME: int = 1

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("plates_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("plates_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var out: String = OUT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.30)
	game.set("game_time", 30.0)
	await _frames(10)
	# Кадр — про таблички: интерфейс поверх мира прячем целиком.
	var hud: Node = ui.get("hud")
	if hud != null and hud.get("visible") != null:
		hud.set("visible", false)
	# Площадка в восьми клетках справа от лагеря: внизу пять нор вплотную, тремя клетками выше —
	# полка: верстак, четыре ящика заказа и тележка.
	var camp: Vector2i = world.get("beacon_cell")
	var surface: PackedInt32Array = world.get("surface")
	var x0: int = camp.x + 8
	var ground: int = surface[x0]
	for x in range(x0 - 2, x0 + 14):
		for y in range(ground - 9, ground):
			world.call("set_tile", x, y, IDs.T.AIR)
		world.call("set_tile", x, ground, IDs.T.STONE)
		world.call("set_tile", x, ground - 4, IDs.T.STONE)
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var machines: Dictionary = world.get("machines")
	for k in 5:
		var c: Vector2i = Vector2i(x0 + k, ground - 1)
		if bool(base.call("place_machine", "WormBurrow", c)):
			var burrow: Node = machines.get(c)
			burrow.call("adopt", player, k + 3)
			burrow.set("state", WORM_HOME)
			burrow.set("trips", 40 * k)
	var shelf: Array = [["Bench", IDs.I.GLASS], ["OrderBox", IDs.I.GLASS], ["OrderBox", IDs.I.SAND], ["OrderBox", IDs.I.COAL],
			["OrderBox", IDs.I.LOG], ["Cart", IDs.I.COAL], ["Chest", IDs.I.NONE]]
	for k in shelf.size():
		var c: Vector2i = Vector2i(x0 + 1 + k, ground - 5)
		if not bool(base.call("place_machine", String(shelf[k][0]), c)):
			continue
		var m: Node = machines.get(c)
		if m.has_method("stamp"):
			m.call("stamp", player)
		match String(shelf[k][0]):
			"Bench":
				m.set("sample", int(shelf[k][1]))
			"Cart":
				m.set("only", int(shelf[k][1]))
			"OrderBox":
				var ids: PackedInt32Array = m.get("want_id")
				var counts: PackedInt32Array = m.get("want_n")
				ids[0] = int(shelf[k][1])
				counts[0] = [20, 30, 40, 60][(k - 1) % 4]
				m.set("want_id", ids)
				m.set("want_n", counts)
				m.call("receive_item", int(shelf[k][1]), [3, 12, 40, 9][(k - 1) % 4])
	player.set("global_position", world.call("cell_to_world", Vector2i(x0 - 3, ground - 1)))
	world.call("reveal_around", Vector2i(x0, ground - 4), 60)
	await _frames(40)
	# Ступеньки табличек — в журнал прогона: по ним видно, что раскладка та, что в кадре.
	var plates: GDScript = load("res://scripts/machines/machine_plates.gd")
	for x in range(x0, x0 + 8):
		for y in [ground - 1, ground - 5]:
			var m: Node = machines.get(Vector2i(x, y))
			if m != null and (m.call("plate_rect") as Rect2).has_area():
				print("plates_shot: %s @%d,%d — ступенька %d" % [m.get("kind"), x - x0, y - ground, int(plates.call("level", m))])
	var img: Image = root.get_texture().get_image()
	if not OS.get_cmdline_user_args().has("--full"):
		# Ряд построек — крупно: кусок экрана вокруг них, увеличенный вдвое без размытия.
		var mid: Vector2 = root.get_viewport().get_canvas_transform() * Vector2(world.call("cell_to_world", Vector2i(x0 + 4, ground - 5)))
		var size: Vector2i = Vector2i(img.get_width() / 2, img.get_height() / 2)
		var corner: Vector2i = Vector2i(clampi(int(mid.x) - size.x / 2, 0, img.get_width() - size.x),
				clampi(int(mid.y) - size.y / 2, 0, img.get_height() - size.y))
		img = img.get_region(Rect2i(corner, size))
		img.resize(size.x * 2, size.y * 2, Image.INTERPOLATE_NEAREST)
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("plates_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
