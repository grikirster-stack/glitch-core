extends SceneTree
## Кадр страницы «Клавиши» (docs/adr/0031-key-remap.md, #1406): пауза → «Управление» → «Клавиши»,
## «Действие» переназначено на R, «Прыжок» — на L, а «Импульс» ждёт новую клавишу →
## docs/img/shots/key_remap.png. Раскладка — только в памяти кадра: профиль игрока не трогаем.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/keys_shot.gd -- --seed=31337 --out=res://docs/img/shots/key_remap.png
##
## Классы с автозагрузками (KeyMap, PauseMenu) в --script не компилируются заранее — через load.

const HARD_LIMIT: float = 90.0

var _elapsed: float = 0.0
var out_path: String = "res://docs/img/shots/key_remap.png"


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("keys_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.substr(6)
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
		push_error("keys_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.42)
	game.set("scenario_mode", true)
	await _frames(40)
	var key_map: GDScript = load("res://scripts/core/key_map.gd")
	key_map.call("reset")
	key_map.call("assign", 6, KEY_R)    # «Действие рядом» — на R
	key_map.call("assign", 4, KEY_L)    # «Прыжок» — на L
	var pause: Node = ui.get("pause")
	if not bool(pause.call("show_keys")):
		push_error("keys_shot: страница «Клавиши» не открылась")
		quit(1)
		return
	pause.call("wait_key", 8)            # «Импульс» ждёт новую клавишу
	await _frames(10)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_error("keys_shot: пустой кадр")
		quit(1)
		return
	var err: int = img.save_png(ProjectSettings.globalize_path(out_path))
	print("keys_shot: кадр %dx%d → %s (код %d)" % [img.get_width(), img.get_height(), out_path, err])
	key_map.call("reset")
	pause.call("close")
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
