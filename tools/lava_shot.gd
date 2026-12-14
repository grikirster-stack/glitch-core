extends SceneTree
## Кадр «пар у лавы» (#1031; docs/adr/0001-core-loop.md, § 4.11): котик мостит лавовое озеро
## в пещере камнем — каждый блок, поставленный в лаву, шипит и пускает пар.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/lava_shot.gd -- --seed=31337 [--out=путь]
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/lava_steam.png"
const ZOOM: float = 3.0
## Пещера: полуширина и высота зала в клетках; озеро — LAKE клеток в ширину, две в глубину.
const HALF: int = 12
const TALL: int = 6
const LAKE: int = 8
## Столько блоков моста ставится в лаву, и столько кадров между ними: первый клуб уже
## всплыл, последний только родился.
const BRIDGE: int = 3
const STEP_FRAMES: int = 12

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("lava_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("lava_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
	var ids: Dictionary = load("res://scripts/core/ids.gd").T
	current_scene.set("scenario_mode", true)
	game.set("scenario_mode", true)
	game.set("time_of_day", 0.42)
	game.set("game_time", 30.0)
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	var hud: Node = ui.get("hud")
	if hud != null:
		hud.set("notes", [])
		hud.visible = false   # в кадре — мир: карточка цели и подсказки закрыли бы пар
	await _frames(10)
	# Зал в камне глубоко под землёй: ни воды, ни деревьев, ни жил — только камень и лава.
	var w: int = int(world.get("W"))
	var surface = world.get("surface")
	var cx: int = w / 2 + 60
	var row: int = int(surface[cx]) + 28
	for x in range(cx - HALF - 6, cx + HALF + 7):
		for y in range(row - TALL - 7, row + 9):
			world.call("set_tile", x, y, ids["STONE"])
	for x in range(cx - HALF, cx + HALF + 1):
		# Свод неровный: зал похож на пещеру, а не на коробку.
		var roof: int = TALL + int(round(1.3 * sin(float(x - cx) * 0.62)))
		for y in range(row - roof, row):
			world.call("set_tile", x, y, ids["AIR"])
	var lake0: int = cx - 2
	for x in range(lake0, lake0 + LAKE):
		for y in range(row, row + 2):
			world.call("set_tile", x, y, ids["LAVA"])
	world.call("reveal_around", Vector2i(cx, row - 2), 30)
	# Котик на берегу, лицом к озеру.
	player.global_position = world.call("cell_to_world", Vector2i(lake0 - 2, row - 1)) + Vector2(0.0, -3.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(ZOOM, ZOOM)
		var vz: Node = player.get("view_zoom")
		if vz != null:
			vz.set("current", ZOOM)
			vz.set("target", ZOOM)
		cam.global_position = world.call("cell_to_world", Vector2i(cx + 1, row - 2))
		cam.reset_smoothing()
	await _frames(50)
	# Мост: блок за блоком в лаву — каждая клетка шипит и парит.
	var hisses0: int = int(world.get("lava_hisses"))
	for k in BRIDGE:
		world.call("set_tile", lake0 + k, row, ids["STONE"])
		await _frames(STEP_FRAMES)
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	var fx: Node = ui.get("world_fx")
	print("lava_shot: %s (%d), застыло клеток %d, клубов пара в кадре %d" % [out, err,
			int(world.get("lava_hisses")) - hisses0, (fx.get("steams") as Array).size() if fx != null else -1])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
