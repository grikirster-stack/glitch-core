extends SceneTree
## Кадры писем Первой семёрки (docs/adr/0039-answer-me.md, глава 2), край «Снег»:
##  * letters_camp.png — после посадки: конверты над терминалами лагеря;
##  * letters_paper.png — терминал прочитан: листок с первым кусочком;
##  * letters_call.png — прочитаны оба терминала лагеря: карточка «Сейчас» ведёт к последнему кусочку, под землю;
##  * letters_twin.png — сложено письмо котика с двойником: листок с припиской двойника;
##  * letters_journal.png — журнал: письмо, в котором не хватает кусочка;
##  * letters_journal_twin.png — журнал: сложенное письмо с подписью и припиской двойника (самая полная страница).
##
## Headless не рисует. Окно за экраном; телефон — «--phone» и окно 1600x720, кадры с окончанием _phone:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/letters_shot.gd -- --seed=31337 [--out=папка] [--phone]

const HARD_LIMIT: float = 120.0
const SLOT: String = "letters_shot"

var _out: String = "res://docs/img/shots/"
var _phone: bool = false
var _elapsed: float = 0.0
var _game: Node = null
var _world: Node = null
var _tech: Node = null
var _ui: Node = null
var _player: Node2D = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("letters_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6).trim_suffix("/") + "/"
		elif a == "--phone":
			_phone = true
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
		push_error("letters_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	_game = root.get_node("Game")
	_world = root.get_node("World")
	_tech = root.get_node("Tech")
	_ui = root.get_node("UI")
	current_scene.set("scenario_mode", true)
	_game.set("scenario_mode", true)
	_game.set("help_hidden", true)
	_game.set("game_time", 90.0)   # подсказка клавиш первых секунд листок не закрывает
	var save: GDScript = load("res://scripts/core/save.gd")
	save.set("slot", SLOT)
	await _frames(8)
	if _phone:
		_ui.set("touch_on", true)
		_ui.call("set_ui_scale", 2.5, false)
	_player = current_scene.get("player")
	_player.get("view_zoom").call("skip_intro")
	_player.set("look", Profile.DEFAULT_LOOK)
	_player.set("invuln", 1.0e9)
	var voyage: Node = _game.get("voyage")
	voyage.call("travel", "snow")
	_game.set("time_of_day", 0.3)
	await _frames(30)
	var hud: Node = _ui.get("hud")
	hud.call("clear_notes")
	voyage.call("_landed")
	var term: Vector2i = _camp_terminal(0)
	_stand(term, 34.0)
	await _frames(70)
	var fine: bool = _save("letters_camp")
	hud.call("clear_notes")
	_player.call("_read_terminal", term)
	await _frames(50)
	fine = _save("letters_paper") and fine
	var letters: GDScript = load("res://scripts/core/seven_letters.gd")
	# Через минуту карточка зовёт к последнему кусочку (LetterGoal).
	_player.call("_read_terminal", _camp_terminal(1))
	for n in current_scene.get_children():
		if n.has_method("_next_sheet"):
			(n.get("_sheets") as Array).clear()
			n.get("paper").call("close")
	hud.call("clear_notes")
	(load("res://scripts/world/roll_call.gd") as GDScript).set("staged", true)
	(load("res://scripts/world/farm_goal.gd") as GDScript).call("reset")
	await _frames(40)
	_game.set("game_time", float(_game.get("game_time")) + 61.0)
	await _frames(50)
	fine = _save("letters_call") and fine
	(load("res://scripts/world/roll_call.gd") as GDScript).set("staged", false)
	# Письмо котика с двойником: край — по его роли.
	var role: String = String((root.get_node("Lore").get("impostor") as Dictionary)["role"])
	var twin: int = (letters.get("ROLES") as Array).find(role)
	hud.call("clear_notes")
	for part in 3:
		_tech.call("read_chapter", letters.call("page", twin, part))
	for n in current_scene.get_children():
		if n.has_method("_next_sheet"):
			n.call("_next_sheet")   # подпись
			n.call("_next_sheet")   # приписка двойника
	await _frames(40)
	fine = _save("letters_twin") and fine
	var journal: Node = _ui.get("journal")
	journal.call("open")
	journal.set("selected", int(letters.get("FIRST_PAGE")))
	journal.queue_redraw()
	await _frames(10)
	fine = _save("letters_journal") and fine
	journal.set("selected", int(letters.get("FIRST_PAGE")) + twin)
	journal.queue_redraw()
	await _frames(10)
	fine = _save("letters_journal_twin") and fine
	for b in ["meadow", "snow"]:
		save.call("remove", voyage.call("park_slot", b))
	save.call("remove", SLOT)
	quit(0 if fine else 1)


func _camp_terminal(chapter: int) -> Vector2i:
	var chapters: Dictionary = _world.get("terminal_chapters")
	for c in _world.get("terminals"):
		if int(chapters.get(c, -1)) == chapter:
			return c
	return Vector2i(-1, -1)


## Котик — на полу у терминала, камера — на нём.
func _stand(c: Vector2i, dx: float) -> void:
	_player.global_position = (_world.call("cell_to_world", c) as Vector2) + Vector2(dx, -3.0)
	_player.set("vel", Vector2.ZERO)
	(_player.get("camera") as Camera2D).reset_smoothing()


func _save(shot: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out + shot + ("_phone" if _phone else "") + ".png")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("letters_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
