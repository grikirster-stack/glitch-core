extends SceneTree
## Кадр «Пирог своими лапами» (docs/cats.md): колоски (спелые, срезанные и росток), гнездо
## пыхтунов с яйцами и сторожем, печка печёт пирог, рядом сундук. Headless не рисует — окно
## за экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/pie_shot.gd -- --seed=31337 [--out=res://…png]
##     [--biome=snow] [--zoom=4]

const HARD_LIMIT: float = 25.0
## Ровная полянка под кадр: столько клеток в ширину.
const GLADE: int = 22

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/pie.png"
var _biome: String = ""
var _zoom: float = 4.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--biome="):
			_biome = a.substr(8)
		elif a.begins_with("--zoom="):
			_zoom = float(a.substr(7))
	if DisplayServer.get_name() == "headless":
		print("pie_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("pie_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	if _biome != "":
		world.set("biome", _biome)
		if world.get("tilemap"):
			world.get("tilemap").clear()
		world.call("generate", int(world.get("world_seed")))
		game.call("reset_run")
	game.set("time_of_day", 0.32)
	game.set("game_time", 200.0)
	await _frames(6)
	# Полянка в стороне от лагеря и подальше от Мурграда: ровная трава, над ней чисто,
	# прежних растений на ней нет.
	var x0: int = int(world.beacon_cell.x) + 34
	var vc: Vector2i = world.get("village_cell")
	if vc.x >= 0 and vc.x > int(world.beacon_cell.x):
		x0 = int(world.beacon_cell.x) - 34 - GLADE
	var g: int = int(world.surface[x0 + GLADE / 2])
	for x in range(x0 - 4, x0 + GLADE + 4):
		for y in range(g - 14, g):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, g, IDs.T.GRASS)
		for y in range(g + 1, g + 6):
			if world.get_tile(x, y) == IDs.T.AIR or world.get_tile(x, y) == IDs.T.WATER:
				world.set_tile(x, y, IDs.T.DIRT)
	for p in world.plants:
		var px: int = world.world_to_cell(p.global_position).x
		if px >= x0 - 6 and px <= x0 + GLADE + 6:
			p.alive = false
	# Слева направо: спелые колоски, срезанные (один колос), росток, гнездо со сторожем,
	# герой, печка с сундуком.
	var ripe = world._add_plant("wheat", x0 + 2, g)
	var cut = world._add_plant("wheat", x0 + 5, g)
	var young = world.add_planted("wheat", x0 + 8, g, float(game.game_time) - 45.0)
	var nest = world._add_plant("nest", x0 + 12, g)
	game._ensure_flora()
	game.flora[ripe.index] = 3
	game.flora[cut.index] = 1
	game.flora[young.index] = 0
	game.flora[nest.index] = 2
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var oven_cell: Vector2i = Vector2i(x0 + 18, g - 1)
	var chest_cell: Vector2i = Vector2i(x0 + 19, g - 1)
	if not mb.place_machine("Oven", oven_cell) or not mb.place_machine("Chest", chest_cell):
		push_error("pie_shot: печка или сундук не встали")
		quit(1)
		return
	var oven = world.machines[oven_cell]
	oven.stock = {IDs.I.FLOUR: 2, IDs.I.EGG: 2, IDs.I.CHERRY: 4, IDs.I.COAL: 2}
	oven._start()
	oven.job = Balance.OVEN_BAKE_TIME * 0.5
	oven.progress = 0.5
	oven.set_process(false)   # пирог в кадре так и печётся
	world.machines[chest_cell].receive_item(IDs.I.PIE, 2)
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(Vector2i(x0 + 16, g - 1))
		player.set("facing", 1)
		player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
		world.reveal_around(Vector2i(x0 + GLADE / 2, g), 40)
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(_zoom, _zoom)
			cam.global_position = world.cell_to_world(Vector2i(x0 + 11, g - 3))
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	# Сторожа гнезда зовём сами: под --script (TestEnv) он сам не появляется. Герой поодаль —
	# пыхтун вылезает; ждём, пока поднимется целиком. Узел существ — по группе: имя класса
	# здесь не называем (скрипт кадра собирается раньше автозагрузок, а StrangeFolk на них
	# опирается).
	var folks: Array = get_nodes_in_group("strange_folk")
	if not folks.is_empty() and player != null:
		folks[0].call("tick_sitters", player.global_position)
	await _frames(90)
	var sitter = folks[0].call("sitter", int(nest.index)) if not folks.is_empty() else null
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("pie_shot: %s (%d) %dx%d, сторож %s, печётся %s, припасов на %d" % [path, err, img.get_width(),
			img.get_height(), "снаружи" if sitter != null and float(sitter.out) >= 1.0 else "нет", str(oven.baking),
			int(oven.sets())])
	quit(0 if err == OK and sitter != null and bool(oven.baking) else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
