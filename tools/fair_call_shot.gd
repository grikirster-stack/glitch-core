extends SceneTree
## Кадры ярмарки в журнале (ADR-034, #1516):
##   docs/img/shots/fair_bot_call.png — «Хозяйство», раздел «ЯРМАРКА»: Снежок вызвал героя на вражду;
##   docs/img/shots/fair_invite.png   — «Хозяйство» до записи (--invite): подпись у «Включить ярмарку»;
##   docs/img/shots/fair_light.png    — двор работает сам (--light): +3 очка в прогнозе смены (ADR-036).
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/fair_call_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/] [--revenge] [--invite] [--light]
##
## Классы с автозагрузками в --script заранее не компилируются — игра, интерфейс и ярмарка берутся
## узлами и загруженными скриптами.

const HARD_LIMIT: float = 60.0

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots/"
var _revenge: bool = false
var _invite: bool = false
var _light: bool = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_dir = a.substr(6)
		elif a == "--revenge":
			_revenge = true
		elif a == "--invite":
			_invite = true
		elif a == "--light":
			_light = true
	if DisplayServer.get_name() == "headless":
		print("fair_call_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("fair_call_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.30)
	await _frames(8)
	var player: Node2D = current_scene.get("player")
	if player == null:
		push_error("fair_call_shot: героя нет")
		quit(1)
		return
	player.set("invuln", 1.0e9)
	player.get("view_zoom").call("skip_intro")
	if _invite:
		await _shoot_invite(ui)
		return
	var fair_script: GDScript = load("res://scripts/world/neighbor_fair.gd")
	var fair: Object = game.get("fair")
	var joined: Dictionary = fair.call("command", player, fair_script.Act.JOIN)
	if not bool(joined.get("ok", false)):
		push_error("fair_call_shot: ярмарка не завелась (%s)" % str(joined))
		quit(1)
		return
	var yards: Dictionary = fair.get("_yards")
	var me: int = int(fair.call("view", player).get("id", 0))
	yards[fair_script.ANGLER]["history"] = [18, 21, 18]
	yards[fair_script.MERCHANT]["history"] = [9, 12, 9]
	yards[me]["history"] = [18, 15, 18]
	yards[me]["ready"] = true
	if _revenge:
		yards[me]["beat"] = fair_script.ANGLER
		yards[me]["flags"] = 1
	if _light:
		yards[me]["cash"] = [5, 2, 0, 2, fair_script.LIGHT_NEED]
	else:
		fair.call("_bot_calls", int(game.get("day_number")), {me: true})
	await _frames(10)
	ui.call("open_farm_page")
	await _frames(10)
	var journal: Node = ui.get("journal")
	var lines: Array = journal.get("_farm_lines")
	for i in lines.size():
		if String(lines[i].get("kind", "")) == "head" and String(lines[i].get("title", "")).begins_with("ЯРМАРК"):
			journal.set("farm_scroll", mini(i, int(journal.call("farm_max_scroll"))))
			break
	journal.call("queue_redraw")
	await _frames(20)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_dir.path_join("fair_light.png" if _light else "fair_bot_call.png" if not _revenge else "fair_bot_revenge.png"))
	img.save_png(path)
	print("fair_call_shot: ", path)
	quit(0)


## До записи: журнал «Хозяйство» с подписью у «Включить ярмарку».
func _shoot_invite(ui: Node) -> void:
	ui.call("open_farm_page")
	await _frames(20)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_dir.path_join("fair_invite.png"))
	img.save_png(path)
	print("fair_call_shot: ", path)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
