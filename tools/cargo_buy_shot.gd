extends SceneTree
## Кадр окна склада с кнопками «докупить за рыбки» (CargoBuy, #1875): часть груза собрана, одна строка
## ждёт второго нажатия. docs/img/shots/cargo_buy.png
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/cargo_buy_shot.gd -- --seed=31337
## Ключи: --out=путь — куда записать; --touch — экран телефона; --done — посылка этой смены уже пришла.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/cargo_buy.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("cargo_buy_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("cargo_buy_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	var out: String = OUT
	var done: bool = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a == "--touch":
			ui.set("touch_on", true)
		elif a == "--done":
			done = true
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.3)
	game.set("game_time", 30.0)
	await _frames(10)
	var tile: int = int(world.TILE)
	var mid: int = int(world.beacon_cell.x) - 30
	var row: int = int(world.surface[mid])
	for x in range(mid - 8, mid + 9):
		for y in range(row - 10, row):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, row, IDs.T.GRASS)
	player.global_position = Vector2(float(mid * tile), float(row * tile) - 11.5)
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	mb.place_machine("Storage", Vector2i(mid + 1, row - 1))
	mb.place_machine("Chest", Vector2i(mid + 2, row - 1))
	var chest = world.machines[Vector2i(mid + 2, row - 1)]
	var bag: GDScript = load("res://scripts/core/inventory.gd")
	for pair in [[IDs.I.LOG, 30], [IDs.I.STONE, 34], [IDs.I.COAL, 9], [IDs.I.APPLE, 8]]:
		bag.stack_into(chest.slots, pair[0], pair[1])
	Profile.add_fish(64, "", game.call("fish_account"))
	var voyage = game.get("voyage")
	voyage._recount()
	if done:
		voyage.bought_day = int(game.day_number)
	var panel = ui.get("storage")
	panel.open(player)
	await _frames(5)
	panel.buy(IDs.I.STONE)
	await _frames(20)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("cargo_buy_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
