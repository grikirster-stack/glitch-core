extends SceneTree
## Кадр грузовой гондолы (docs/workers.md § 3, docs/ski.md): шахта и лифт. Внизу — сундук с
## рудой и ящик запроса червя, наверху — ящик заказа «железная руда» и огонёк, чей луч в опору
## включает автоматику. Гондола едет вверх с грузом: над ней табличка — значок и «24». Кадр
## снят в настоящей игре: заказ, погрузка и ход считает она сама. Headless не рисует — окно за
## экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/cable_cargo_shot.gd -- --seed=31337 [--out=res://…png] [--zoom=3]

const HARD_LIMIT: float = 40.0
## Глубина шахты: от земли до пола нижней станции, клеток.
const DEPTH: int = 8
const ORDER: int = 30
const HAVE: int = 6

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/cargo_gondola.png"
var _zoom: float = 3.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--zoom="):
			_zoom = float(a.substr(7))
	if DisplayServer.get_name() == "headless":
		print("cable_cargo_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("cable_cargo_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.32)
	game.set("scenario_mode", true)   # без фантомов и птиц в кадре
	await _frames(6)
	# Площадка в стороне от лагеря и подальше от Мурграда: ровная трава, под ней — порода.
	var x0: int = int(world.beacon_cell.x) + 34
	var vc: Vector2i = world.get("village_cell")
	if vc.x >= 0 and vc.x > int(world.beacon_cell.x):
		x0 = int(world.beacon_cell.x) - 34 - 20
	var g: int = int(world.surface[x0 + 6])
	for x in range(x0 - 10, x0 + 26):
		for y in range(g - 14, g):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, g, IDs.T.GRASS)
		for y in range(g + 1, g + DEPTH + 6):
			world.set_tile(x, y, IDs.T.STONE if y > g + 2 else IDs.T.DIRT)
	for p in world.plants:
		var px: int = world.world_to_cell(p.global_position).x
		if px >= x0 - 12 and px <= x0 + 28:
			p.alive = false
	# Шахта в одну клетку и комната внизу; в стенах комнаты — фонари.
	var sx: int = x0 + 6
	var floor_y: int = g + DEPTH
	for y in range(g, floor_y):
		world.set_tile(sx, y, IDs.T.AIR)
	for x in range(sx - 4, sx + 5):
		for y in range(floor_y - 3, floor_y):
			world.set_tile(x, y, IDs.T.AIR)
	world.set_tile(sx - 5, floor_y - 2, IDs.T.LIGHT_CRYSTAL)
	world.set_tile(sx + 5, floor_y - 2, IDs.T.LIGHT_CRYSTAL)
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var down: Vector2i = Vector2i(sx, floor_y - 1)
	var up: Vector2i = Vector2i(sx, g - 1)
	var chest_c: Vector2i = down + Vector2i(-2, 0)
	var worm_c: Vector2i = down + Vector2i(2, 0)
	var ember_c: Vector2i = up + Vector2i(3, 0)
	var box_c: Vector2i = up + Vector2i(4, 0)
	for e in [["Pylon", down], ["Pylon", up], ["Chest", chest_c], ["RequestBox", worm_c], ["Ember", ember_c], ["OrderBox", box_c]]:
		if not mb.place_machine(String(e[0]), e[1]):
			push_error("cable_cargo_shot: не встало: %s" % String(e[0]))
			quit(1)
			return
	var cw = world.get("cableway")
	var why: String = String(cw.can_link(down, up))
	if why != "":
		push_error("cable_cargo_shot: канат не натянуть: %s" % why)
		quit(1)
		return
	cw.link(down, up)
	cw.add_cabin(down)
	world.machines[chest_c].receive_item(IDs.I.IRON_ORE, 60)
	world.machines[chest_c].receive_item(IDs.I.COAL, 20)
	world.machines[worm_c].receive_item(IDs.I.IRON_ORE, 12)
	var box = world.machines[box_c]
	box.want_id[0] = IDs.I.IRON_ORE
	box.want_n[0] = ORDER
	box.receive_item(IDs.I.IRON_ORE, HAVE)
	# Огонёк светит в верхнюю опору: подбираем сторону, с которой луч в неё попадает.
	var em = world.machines[ember_c]
	em.add_coal(2)
	var lit: bool = false
	for d in 4:
		em.dir = d
		em._on_turned()
		world.beams.mark_dirty()
		await _frames(8)
		if bool(world.machines[up].lit):
			lit = true
			break
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(up + Vector2i(7, 0))
		player.set("facing", -1)
		player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
		player.set("invuln", 1.0e9)
		# Пустые лапы: иначе под курсором висит призрак фонаря из стартового рюкзака.
		for i in player.inv.slots.size():
			player.inv.slots[i] = ItemStack.new()
		world.reveal_around(Vector2i(sx, g + DEPTH / 2), 40)
		# Кадр шире обзора героя (16 клеток): затемнение «вне обзора» в кадр не берём.
		for n in current_scene.get_children():
			if n.get_script() != null and n.get_script().get_global_name() == "FogLayer":
				n.visible = false
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(_zoom, _zoom)
			cam.global_position = world.cell_to_world(Vector2i(sx + 1, g + 2))
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	# Ждём, пока гондола сама возьмёт груз и окажется на середине шахты.
	var mid: float = float((g + DEPTH / 2) * int(world.TILE))
	var caught: bool = false
	for i in 900:
		await process_frame
		var cab: Dictionary = cw.cabin_on_line(down)
		if int(cab["st"]) == cw.ST_GO and cw.cargo_count(cab) > 0 and absf(cw.cabin_floor(cab).y - mid) < 6.0:
			caught = true
			break
	await process_frame
	var cargo: int = int(cw.cargo_count(cw.cabin_on_line(down)))
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	# Довозим: наверху заказ набран.
	for i in 600:
		await process_frame
		if int(box.have(IDs.I.IRON_ORE)) >= ORDER:
			break
	print("cable_cargo_shot: %s (%d) %dx%d, луч в опору %s, в пути груз %d, наверху %d/%d" % [path, err,
			img.get_width(), img.get_height(), str(lit), cargo, int(box.have(IDs.I.IRON_ORE)), ORDER])
	quit(0 if err == OK and lit and caught and cargo == ORDER - HAVE and int(box.have(IDs.I.IRON_ORE)) == ORDER else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
