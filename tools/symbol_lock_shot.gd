extends SceneTree
## Кадры замка со значками (#984, ADR-018 § 3.5):
##   docs/img/shots/symbol_lock.png       — гость угадывает три значка на чужом сундуке;
##   docs/img/shots/symbol_lock_owner.png — хозяин сундука: его значки и кто их угадал (--owner).
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/symbol_lock_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/] [--owner] [--phone=1.5] [--lang=en]
##
## Классы с автозагрузками в --script заранее не компилируются — всё берётся узлами и загруженными скриптами.

const HARD_LIMIT: float = 60.0
const ANNA: int = 7101
const BORIS: int = 7102

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("symbol_lock_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("symbol_lock_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _run() -> void:
	var dir: String = "res://docs/img/shots/"
	var owner: bool = false
	var ui: Node = root.get_node("UI")
	var game: Node = root.get_node("Game")
	var world: Node = root.get_node("World")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.substr(6)
		elif a == "--owner":
			owner = true
		elif a.begins_with("--phone="):
			ui.set("touch_on", true)
			ui.call("set_ui_scale", float(a.substr(8)), false)
	game.set("time_of_day", 0.3)
	game.set("game_time", 90.0)
	await _frames(8)
	var player: Node2D = current_scene.get("player")
	var lapse: GDScript = load("res://scripts/net/net_lapse.gd")
	var signs: GDScript = load("res://scripts/core/lock_signs.gd")
	lapse.forced = true
	root.get_node("Net").get("parked")[ANNA] = {"nick": "Аня", "state": {}}
	root.get_node("Net").get("parked")[BORIS] = {"nick": "Борис", "state": {}}
	var at: Vector2i = world.get("beacon_cell") + Vector2i(6, -1)
	while world.get("machines").has(at):
		at.x += 1
	load("res://scripts/machines/machine_base.gd").place_machine("Chest", at)
	var chest: Object = world.get("machines")[at]
	chest.set("owner_uid", ANNA)
	for row in [[0, 9, 24], [1, 10, 12], [2, 12, 6]]:
		chest.get("slots")[row[0]].id = row[1]
		chest.get("slots")[row[0]].count = row[2]
	chest.set("lock", signs.code_of([1, 2, 3]))
	chest.set("solved", [BORIS] if owner else [])
	player.set("net_uid", ANNA if owner else BORIS)
	var panel: Node = ui.get("panel")
	panel.call("open_chest", player, chest)
	if owner:
		panel.set("mouse_pos", panel.call("_lock_rect").get_center())
	else:
		panel.set("_signs", [1, 2, 0])
		panel.set("mouse_pos", panel.call("_sign_go_rect").get_center())
	panel.call("queue_redraw")
	await _frames(12)
	var path: String = ProjectSettings.globalize_path(dir.path_join("symbol_lock_owner.png" if owner else "symbol_lock.png"))
	root.get_texture().get_image().save_png(path)
	print("symbol_lock_shot: ", path)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
