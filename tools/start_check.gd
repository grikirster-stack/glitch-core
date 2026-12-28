extends StartTree
## Лёгкий старт (docs/adr/0040-light-start.md, #1516) по-настоящему: меню на экране раньше, чем
## собралась остальная игра. Сценарии и --test меню не открывают и этого не видят: у них игра
## полная с первой секунды.
##
##   godot --headless --path . --script res://tools/start_check.gd
##
## Проверяет: меню встаёт на лёгких автозагрузках; язык сменили, пока игра догружается, — меню
## собирается заново, догрузка идёт дальше; «Новый мир» нажали раньше, чем игра проснулась, —
## меню накрыто «Игра просыпается…», второе нажатие и «Назад» ничего не делают, дела на экране ожидания
## идут по порядку и ни разу не назад, котик тем временем просыпается; а потом мир
## строится тем номером, что ввели, и время в нём идёт; кадров, пока игра догружается, меньше,
## а потом столько же, сколько было; сохранить и выйти, окно обмена, «Продолжить»; игру закрыли
## посреди догрузки. Сеть из такого меню — сценарий mp_lobby.
##
## Классов и автозагрузок игры здесь не упоминать, как и в StartTree: они собрались бы до меню.

const SEED: int = 31337
## Столько секунд ждём одного события, прежде чем бросить проверку.
const WAIT_SEC: float = 150.0

var checks: int = 0
var fails: int = 0
## Когда игра проснулась, мс от запуска процесса.
var awake_ms: int = 0
## Предел кадров (Engine.max_fps) до догрузки, посреди неё, под накидкой и в игре.
var fps_seen: Array[int] = []


func _initialize() -> void:
	super()
	_run()


func _run() -> void:
	print("== Лёгкий старт ==")
	var light: bool = Late.light()
	for title in Late.LIGHT:
		light = light and _script_of(title) == Late.LIGHT[title]
	_ok("первой встаёт сцена меню, автозагрузки — лёгкие", light and current_scene.scene_file_path == MENU_SCENE)
	fps_seen.append(Engine.max_fps)
	await process_frame
	await _check_language()
	await _check_early_play()
	await _check_return()
	_check_closing()
	print("ИТОГ: проверок %d, провалов %d" % [checks, fails])
	quit(1 if fails > 0 else 0)


# ------------------------------------------------------------------------------ язык

func _check_language() -> void:
	await _until(func() -> bool: return Late.stage == Late.Stage.LOADING)
	var old_menu: int = current_scene.get_instance_id()
	var was: String = TranslationServer.get_locale()
	current_scene._on_language_pressed()
	await _until(func() -> bool: return current_scene != null and current_scene.get_instance_id() != old_menu)
	_ok("язык сменили, пока игра догружается: меню собрано заново, на «Настройках», догрузка идёт",
			TranslationServer.get_locale() != was and current_scene.current_screen == "settings"
			and Late.stage == Late.Stage.LOADING, "%s → %s" % [was, TranslationServer.get_locale()])
	fps_seen.append(Engine.max_fps)


# ------------------------------------------------------------------------- «Новый мир» сразу

func _check_early_play() -> void:
	var menu: Node = current_scene
	menu.show_screen("free")
	menu.seed_edit.text = str(SEED)
	menu.single_button.grab_focus()
	menu.single_button.pressed.emit()
	var cover: Control = menu.wait_cover
	_ok("«Новый мир» раньше, чем игра проснулась: меню накрыто, фокус у накидки, сессии ещё нет",
			cover != null and cover.is_visible_in_tree() and cover.has_focus() and _net().session.is_empty())
	for action in ["ui_down", "ui_right", "ui_focus_next", "ui_accept"]:
		var key: InputEventAction = InputEventAction.new()
		key.action = action
		key.pressed = true
		root.push_input(key)
	menu.single_button.pressed.emit()
	menu.go_back()
	_ok("под накидкой ничего не нажать: стрелки, Tab, второе нажатие и «Назад» — без толку",
			menu.wait_cover == cover and cover.has_focus() and menu.current_screen == "free")
	fps_seen.append(Engine.max_fps)
	await _watch_cover(cover)
	awake_ms = Time.get_ticks_msec()
	if not await _until(_in_game):
		_ok("игра проснулась, мир построен", false, "стадия %d" % Late.stage)
		return
	var full: bool = Late.awake()
	for title in Late.LIGHT:
		full = full and _script_of(title) == Late.LIGHT[title].replace("_light", "").replace("asleep", title.to_lower())
	_ok("игра проснулась: у автозагрузок полные скрипты", full)
	fps_seen.append(Engine.max_fps)
	_ok("пока игра догружается, меню рисуется реже, под накидкой — ещё реже, в игре — как было",
			fps_seen == [fps_seen[0], Late.LOADING_FPS, Late.COVER_FPS, fps_seen[0]], str(fps_seen))
	var game: Node = root.get_node("Game")
	_ok("мир построен тем номером, что ввели; пауза меню снята, HUD на экране",
			root.get_node("World").world_seed == SEED and not paused and root.get_node("UI").visible,
			"мир %d" % root.get_node("World").world_seed)
	var from: float = game.game_time
	await _until(func() -> bool: return game.game_time > from + 2.0)
	_ok("время идёт, котик жив", game.game_time > from + 2.0 and game.player.hp > 0.0, "%.1f с" % game.game_time)


## Экран ожидания, пока игра собирается: следы лапок только прибавляются, слова — о первом несделанном деле,
## огонёк летает, котик просыпается.
func _watch_cover(cover: Control) -> void:
	var steps: Array = Late.STEPS.values()
	var most: int = 0
	var fair: bool = true
	var moved: int = 0
	var spark: Vector2 = Vector2.INF
	var wake: float = 0.0
	while not Late.awake() and is_instance_valid(cover):
		var now: int = int(cover.done)
		fair = fair and now >= most and (now == steps.size() or steps.has(cover.words.text))
		most = now
		wake = cover.cat.wake
		if cover.cat.spark.round() != spark:
			spark = cover.cat.spark.round()
			moved += 1
		await process_frame
	_ok("экран ожидания: дела прибавляются по одному, слова — о том, что делается сейчас", fair and most >= steps.size() - 1,
			"сделано %d из %d" % [most, steps.size()])
	_ok("котик на нём просыпается, а огонёк не стоит на месте", wake > 0.5 and moved > 5,
			"проснулся на %.2f, огонёк двинулся %d раз" % [wake, moved])


# ------------------------------------------------------------------- в меню и снова в игру

func _check_return() -> void:
	root.get_node("UI").pause.open()
	root.get_node("UI").pause.exit_pressed()
	await _until(func() -> bool: return current_scene != null and current_scene.scene_file_path == MENU_SCENE)
	await process_frame
	var menu: Node = current_scene
	_ok("сохранили и вышли: меню на месте, «Продолжить» есть, ждать больше нечего",
			menu.continue_button.visible and menu.wait_cover == null and paused and not root.get_node("UI").visible)
	menu._receive_friend_copy()
	_ok("окно «Принять от друга» открылось, «Назад» его закрыл",
			is_instance_valid(menu.friend_window) and menu.close_friend_panel() and not menu.close_friend_panel())
	menu.continue_run()
	await _until(_in_game)
	_ok("«Продолжить» — в тот же мир", _in_game() and root.get_node("World").world_seed == SEED and not paused)


# ------------------------------------------------------------------------- закрыли на полпути

## Настоящий запуск игры, без --script: главный цикл — из project.godot. Закрыли через десяток
## кадров — рабочий поток ещё собирает скрипты. Журнал берём из файла, а не из вывода: на Windows
## вывод приходит в другой кодировке.
func _check_closing() -> void:
	var log_file: String = ProjectSettings.globalize_path("user://closing_%d.log" % OS.get_process_id())
	var from: int = Time.get_ticks_msec()
	OS.execute(OS.get_executable_path(), PackedStringArray(["--headless", "--path",
			ProjectSettings.globalize_path("res://"), "--log-file", log_file, "--quit-after", "10"]))
	var took: int = Time.get_ticks_msec() - from
	var text: String = FileAccess.get_file_as_string(log_file)
	DirAccess.remove_absolute(log_file)
	var shown: bool = text.contains("МЕНЮ: первый кадр")
	_ok("запуск без флагов открывает меню", shown, "" if shown else text)
	_ok("закрыли, пока игра догружалась, — вышла без ошибок и сразу, не дожидаясь сборки",
			not text.contains("ERROR") and not text.contains("игра догружена") and took * 3 < awake_ms * 2,
			"вышла через %d мс от запуска, вся игра догружается за %d мс" % [took, awake_ms])


# --------------------------------------------------------------------------------- общее

func _in_game() -> bool:
	return current_scene != null and current_scene.scene_file_path == GAME_SCENE \
			and is_instance_valid(root.get_node("Game").player)


func _net() -> Node:
	return root.get_node("Net")


func _script_of(title: String) -> String:
	return (root.get_node(title).get_script() as Script).resource_path


func _until(done: Callable) -> bool:
	var end: int = Time.get_ticks_msec() + int(WAIT_SEC * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _ok(label: String, good: bool, extra: String = "") -> void:
	checks += 1
	if not good:
		fails += 1
	print("  %s %s %s" % ["OK  " if good else "FAIL", label, extra])
