extends SceneTree
## Кадр котла и мышиного зелья (docs/adr/0029-cauldron.md):
##   docs/img/shots/cauldron.png — день у лагеря: один котёл варит (огонь, пузыри, дары сверху),
##   над вторым облачко неудачной варки с двумя искорками — два дара из трёх верные, и две
##   заклёпки на его боку горят; между котлами герой-мышка в окрасе котика, плашка считает
##   её секунды.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/cauldron_shot.gd -- --seed=31337
## Ключи: --out=путь — куда записать.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 90.0
const OUT: String = "res://docs/img/shots/cauldron.png"
## На сколько клеток правее места высадки стоит сцена.
const SIDE: int = 8

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("cauldron_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("cauldron_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
	var zoom: Node = player.get("view_zoom")
	zoom.call("skip_intro")
	# Крупный план — вдвое ближе обычного (ViewZoom.MAX). Поля ставим сами: zoom_to записал бы
	# зум в профиль игрока.
	zoom.set("target", 4.4)
	zoom.set("current", 4.4)
	zoom.call("_apply")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.3)
	game.set("game_time", 30.0)
	await _frames(10)
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	var tile: float = 16.0
	# Правее Большого дерева: на светлом небе видны и кромки котлов, и ушки мышки.
	player.global_position += Vector2(tile * float(SIDE), 0.0)
	player.set("vel", Vector2.ZERO)
	await _frames(6)
	var here: Vector2i = world.call("world_to_cell", player.global_position)
	var machines: GDScript = load("res://scripts/machines/machine_base.gd")
	var pots: Array = []
	for dx in [2, 5]:
		var c: Vector2i = Vector2i(here.x + dx, here.y)
		world.call("set_tile", c.x, c.y, 0)
		if bool(machines.call("place_machine", "Cauldron", c)):
			pots.append((world.get("machines") as Dictionary)[c])
	if pots.size() == 2:
		var boiling: Node = pots[0]
		boiling.set("pot", [IDs.I.APPLE, IDs.I.FLOWER, IDs.I.EGG])
		boiling.set("brewing", true)
		boiling.set("job", 2.4)
		var missed: Node = pots[1]
		missed.set("last", [IDs.I.CHERRY, IDs.I.WHEAT, IDs.I.COAL])
		missed.set("last_hits", 2)
		missed.set("_puff", 1.9)
		missed.set("_puff_hits", 2)
	# Герой — мышка между котлами.
	player.call("mouse_begin")
	player.global_position += Vector2(tile * 3.5 + 2.0, 0.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	await _frames(12)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("cauldron_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
