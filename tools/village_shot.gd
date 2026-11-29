extends SceneTree
## Кадр Мурграда (docs/cats.md): деревня котиков днём, герой-котик среди жителей,
## Рыжик говорит облачком. Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/village_shot.gd -- --seed=31337 [--out=res://…png] [--night]

const HARD_LIMIT: float = 25.0

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/village.png"
var _night: bool = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--night":
			_night = true
	if DisplayServer.get_name() == "headless":
		print("village_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("village_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.80 if _night else 0.30)
	game.set("game_time", 30.0)
	await _frames(6)
	var vc: Vector2i = world.get("village_cell")
	if vc.x < 0:
		push_error("village_shot: деревни нет")
		quit(1)
		return
	var player: Node2D = current_scene.get("player")
	var npcs: Array = world.get("village_npcs")
	if player != null:
		player.global_position = world.cell_to_world(Vector2i(vc.x + 1, vc.y - 1))
		player.set("facing", -1)
		player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
		world.reveal_around(vc, 40)
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(3.0, 3.0)
			cam.global_position = world.cell_to_world(Vector2i(vc.x, vc.y - 5))
			cam.reset_smoothing()
	if npcs.size() > 1:
		npcs[1].say("Клац-клац! В кузне кончилась руда. Принеси: Медная руда × 8")
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("tutorial_text", "")
		hud.set("notes", [])
	await _frames(10)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("village_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
