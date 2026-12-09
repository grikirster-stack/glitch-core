extends SceneTree
## Кадр мастерской (docs/adr/0011-workshop.md, README): режим «креатив» — в окне рюкзака вместо
## рецептов каталог всех вещей игры, над списком восемь разделов, в углу «Мастерская — УТРО».
## Игра запущена так же, как из меню: сессией новой мастерской. Headless не рисует — окно за
## экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/creative_shot.gd -- --seed=31337 [--out=res://…png]

const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/creative_catalog.png"
var _seed: int = 31337
var _out_hud: String = ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--seed="):
			_seed = int(a.substr(7))
		elif a.begins_with("--out-hud="):
			_out_hud = a.substr(10)
	if DisplayServer.get_name() == "headless":
		print("creative_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _boot() -> void:
	# Как кнопка «Мастерская 1 — новая» в меню: сессия одиночной игры с номером слота.
	var net: Node = root.get_node("Net")
	var session: Dictionary = load("res://scripts/core/creative.gd").session(1)
	session["seed"] = _seed
	net.set("session", session)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("creative_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	await _frames(30)
	var player: Node2D = current_scene.get("player")
	var panel = ui.get("panel")
	if player == null or panel == null or not bool(game.get("creative")):
		push_error("creative_shot: мастерская не поднялась")
		quit(1)
		return
	player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
	var hud: Node = ui.get("hud")
	if hud != null:
		hud.call("clear_notes")
	panel.open(player)
	await _frames(4)
	# Раздел «Логика»: то, ради чего мастерская, — блоки для схем. Берём пару стопок.
	var cats: Array = panel.cat_list()
	var at: int = cats.find(3)   # CraftCats.LOGIC
	if at >= 0:
		panel._click(panel._cat_rect(at).get_center(), false)
	await _frames(2)
	for k in 3:
		panel._click(panel._recipe_row_rect(k).get_center(), false)
		await _frames(2)
	panel.mouse_pos = panel._recipe_row_rect(1).get_center()
	await _frames(12)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("creative_shot: %s (%d) %dx%d, разделов %d, строк каталога %d, в рюкзаке стопок %d, открыто ячеек %d" % [path, err,
			img.get_width(), img.get_height(), cats.size(), int(panel._recipes("hand").size()), _stacks(player), int(player.inv.open)])
	if _out_hud != "":
		# Проверочный кадр: мир и HUD мастерской без окна (в репозиторий не идёт).
		panel.close()
		await _frames(20)
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path(_out_hud))
	quit(0 if err == OK and cats.size() == 8 and _stacks(player) >= 3 and int(player.inv.open) == int(player.inv.size) else 1)


func _stacks(player) -> int:
	var n: int = 0
	for s in player.inv.slots:
		if not s.is_empty():
			n += 1
	return n


func _frames(n: int) -> void:
	for i in n:
		await process_frame
