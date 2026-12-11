extends SceneTree
## Кадр карточки «С возвращением!» (docs/come-back.md): игрока не было час — мир рос.
##   docs/img/shots/come_back.png — карточка поверх лагеря под Большим деревом.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/away_shot.gd -- --seed=4242
## Ключи: --out=путь — куда записать; --touch — раскладка телефона; --pause — вместо карточки
## обычная пауза со строкой «Пока тебя нет, мир не замрёт…».
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/come_back.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("away_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("away_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var out: String = OUT
	var pause_only: bool = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a == "--pause":
			pause_only = true
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.30)
	game.set("game_time", 30.0)
	await _frames(10)
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	# Перед уходом: саженец у лагеря, обобранные деревья, пустая бочка под небом, выкопанный уголь.
	var camp: Vector2i = world.get("beacon_cell")
	var surface: PackedInt32Array = world.get("surface")
	for dx in range(18, 60):
		var x: int = camp.x + dx
		if String(world.call("plant_denial", "apple", Vector2i(x, surface[x] - 1))) == "":
			world.call("add_planted", "apple", x, surface[x], float(game.get("game_time")))
			game.call("note_planted")
			break
	game.call("_ensure_flora")
	var flora: Array = game.get("flora")
	for i in flora.size():
		flora[i] = 0
	world.call("reveal_around", Vector2i(camp.x, camp.y - 8), 80)
	var spot: Vector2i = camp + Vector2i(8, 0)
	world.call("set_tile", spot.x, spot.y, IDs.T.AIR)
	load("res://scripts/machines/machine_base.gd").call("place_machine", "Barrel", spot)
	var tiles: PackedByteArray = world.get("tiles")
	var w: int = int(world.get("W"))
	var dug: int = 0
	for idx in tiles.size():
		if dug >= 60:
			break
		if tiles[idx] == IDs.T.COAL_ORE:
			world.call("set_tile", idx % w, int(idx / w), IDs.T.STONE)
			dug += 1
	await _frames(6)
	if pause_only:
		ui.get("pause").call("open")
	else:
		var away: GDScript = load("res://scripts/core/away.gd")
		var stamp: int = 1_800_000_000
		away.set("now_override", stamp + 3600)
		var report: Array = away.call("welcome", stamp)
		ui.get("pause").call("show_away", report)
	await _frames(12)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("away_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
