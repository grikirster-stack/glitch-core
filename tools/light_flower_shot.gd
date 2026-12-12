extends SceneTree
## Кадр цветка света (docs/light-flower.md): три стадии под лучами трёх цветов — росток под
## красным (уголь), бутон под зелёным (медная руда), раскрывшийся цветок под синим (кристалл).
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/light_flower_shot.gd \
##     -- --seed=31337 [--night] [--out=res://…png]
## --lamps — вместо грядки ряд из семи фонариков-цветков с лепестками семи цветов
## (docs/img/shots/flower_lamp.png снят с --lamps --night).

const HARD_LIMIT: float = 25.0

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/light_flower.png"
var _night: bool = false
var _lamps: bool = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--night":
			_night = true
		elif a == "--lamps":
			_lamps = true
	if DisplayServer.get_name() == "headless":
		print("light_flower_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("light_flower_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.80 if _night else 0.30)
	game.set("game_time", 40.0)
	game.set("light_blooms", 1)
	await _frames(8)
	# Грядка на лугу за лагерем: полоса травы вровень с самым высоким местом — землю только
	# досыпаем, не роем: за прокопом была бы видна тёмная стена.
	var surface = world.get("surface")
	# Подальше от лагеря и по другую сторону от Мурграда: в кадре — луг, а не дома.
	var village: Vector2i = world.get("village_cell")
	var side: int = -1 if village.x > int(world.beacon_cell.x) else 1
	var x0: int = int(world.beacon_cell.x) + side * 70 - (20 if side < 0 else 0)
	var top: int = int(world.get("H"))
	for x in range(x0 - 8, x0 + 28):
		top = mini(top, int(surface[x]))
	var origin: Vector2i = Vector2i(x0, top - 1)
	for x in range(x0 - 8, x0 + 28):
		for y in range(0, top):
			if world.in_bounds(x, y):
				world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, top, IDs.T.GRASS)
		for y in range(top + 1, int(surface[x]) + 1):
			world.set_tile(x, y, IDs.T.DIRT)
	# Растения луга на этой полосе остались бы по пояс в досыпанной земле — в кадр они не идут.
	for p in world.get("plants"):
		if is_instance_valid(p) and absf((p as Node2D).global_position.x - float((x0 + 10) * 16)) < 22.0 * 16.0:
			(p as Node2D).visible = false
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	# [топливо, цвет луча (маска Beams: красный 1, зелёный 2, синий 4), доля роста; 1 — раскрылся].
	# Класс Beams здесь не называем: в режиме --script он тянет за собой автозагрузки.
	var beds: Array = [[IDs.I.COAL, 1, 0.18], [IDs.I.COPPER_ORE, 2, 0.78], [IDs.I.CRYSTAL, 4, 1.0]]
	var buds: Array = []
	if _lamps:
		# Семь фонариков-цветков в ряд, по порядку гербария: красный, зелёный, синий, жёлтый,
		# голубой, пурпурный, белый.
		beds = []
		var order: Array = [1, 2, 4, 3, 6, 5, 7]
		for k in order.size():
			var lamp_cell: Vector2i = origin + Vector2i(1 + k * 2, 0)
			if not mb.place_machine("FlowerLamp", lamp_cell):
				push_error("light_flower_shot: фонарик не встал")
				quit(1)
				return
			world.machines[lamp_cell].put(int(order[k]))
	for k in beds.size():
		var burner_cell: Vector2i = origin + Vector2i(k * 6, 0)
		var bud_cell: Vector2i = burner_cell + Vector2i(3, 0)
		if not mb.place_machine("Burner", burner_cell) or not mb.place_machine("LightBud", bud_cell):
			push_error("light_flower_shot: постройки не встали")
			quit(1)
			return
		var burner = world.machines[burner_cell]
		burner.add_fuel(int(beds[k][0]), 4)
		var bud = world.machines[bud_cell]
		var mask: int = int(beds[k][1])
		bud.beam_receive(mask)
		if float(beds[k][2]) >= 1.0:
			bud.shine(100000.0)
			bud.seen = true
		else:
			bud.grow = float(beds[k][2])
			bud.share[mask] = bud.grow
			bud.progress = bud.grow
		buds.append(bud)
	world.beams.note_machines()
	world.beams.rebuild()
	world._apply_beam_lights()
	var mid: Vector2i = origin + Vector2i(8, 0)
	world.reveal_around(mid, 24)
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.set("look", Profile.DEFAULT_LOOK)
		# Герой — посреди грядки: всё, что дальше его взгляда, игра рисует притемнённым.
		player.global_position = world.cell_to_world(origin + Vector2i(-2 if _lamps else 10, 0)) + Vector2(8.0, -3.0)
		player.set("facing", 1)
		var inv = player.get("inv")
		if inv != null:
			inv.selected = 9
		var vz = player.get("view_zoom")
		if vz != null:
			vz.call("skip_intro")
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(4.0, 4.0)
			cam.global_position = world.cell_to_world(mid) + Vector2(8.0, -24.0)
			if _lamps:
				cam.global_position = world.cell_to_world(origin + Vector2i(7, 0)) + Vector2(8.0, -24.0)
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(30)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	var stages: Array = []
	var lit: Array = []
	for b in buds:
		stages.append(int(b.stage()))
		lit.append(int(b.lit))
	print("light_flower_shot: %s (%d) %dx%d, стадии %s, лучи %s" % [path, err, img.get_width(), img.get_height(), stages, lit])
	quit(0 if err == OK and (_lamps or (stages == [0, 1, 2] and lit == [1, 2, 4])) else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
