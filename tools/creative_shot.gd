extends SceneTree
## Кадры мастерской (docs/adr/0011-workshop.md, README): режим «креатив».
##  1. Каталог: в окне рюкзака вместо рецептов все вещи игры, над списком восемь разделов.
##  2. Полёт: часы стоят на ночи, в небе — площадка со схемой из двух горелок и зеркал, котик
##     летит рядом; в углу кнопка времени с месяцем и «Мастерская — НОЧЬ · стоит».
##  3. Схема: «Кодовый замок» из тетради поставлен целиком одной кнопкой, оба рычага
##     включены, дверь открыта; курсор на луче — плашка щупа называет луч.
## Игра запущена так же, как из меню: сессией новой мастерской. Headless не рисует — окно за
## экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/creative_shot.gd -- --seed=31337 \
##     [--out=res://…png] [--out-fly=res://…png] [--out-scheme=res://…png] [--out-hud=…png]

const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/creative_catalog.png"
var _seed: int = 31337
var _out_hud: String = ""
var _out_fly: String = "res://docs/img/shots/creative_fly.png"
var _out_scheme: String = "res://docs/img/shots/creative_scheme.png"
## Клетка, где котик стоял в начале: от неё считаются площадки второго и третьего кадров.
var _home: Vector2i = Vector2i.ZERO


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--seed="):
			_seed = int(a.substr(7))
		elif a.begins_with("--out-hud="):
			_out_hud = a.substr(10)
		elif a.begins_with("--out-fly="):
			_out_fly = a.substr(10)
		elif a.begins_with("--out-scheme="):
			_out_scheme = a.substr(13)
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
	# Мастерская из меню открывается редактором карты (этап М5); эти кадры — про котика в
	# мастерской: «пройтись котиком».
	var editor = current_scene.get("map_editor")
	if editor != null:
		editor.call("set_cat", true)
		game.call("set_clock", 0)   # часы идут сами, как в мастерской до редактора
		await _frames(10)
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
	_home = root.get_node("World").world_to_cell(player.global_position)
	var stacks: int = _stacks(player)
	var fly_ok: bool = await _fly_frame(player, game, hud, panel)
	var scheme_ok: bool = await _scheme_frame(player, hud, ui)
	quit(0 if err == OK and fly_ok and scheme_ok and cats.size() == 8 and stacks >= 3
			and int(player.inv.open) == int(player.inv.size) else 1)


## Второй кадр: остановленная ночь, площадка в небе с двумя лучами, котик летит рядом.
func _fly_frame(player: Node2D, game: Node, hud: Node, panel) -> bool:
	if _out_fly == "":
		return true
	panel.close()
	var world: Node = root.get_node("World")
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var home: Vector2i = _home
	var deck: int = home.y - 9      # ряд настила: девять клеток над лагерем
	var row: int = deck - 1         # ряд построек на нём
	var x0: int = home.x - 7
	for x in range(x0, x0 + 15):
		for y in range(deck - 12, deck):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, deck, IDs.T.ROOM_PANEL)
	# Фонари под настилом: тёплый свет на котика, иначе ночью он — тень на тёмном небе.
	for x in [x0 + 3, x0 + 7, x0 + 11]:
		world.set_tile(x, deck, IDs.T.LIGHT_CRYSTAL)
	# Красная горелка светит вправо, синяя — влево; зеркала уводят оба луча в небо.
	var red_c: Vector2i = Vector2i(x0 + 1, row)
	var blue_c: Vector2i = Vector2i(x0 + 13, row)
	var left_m: Vector2i = Vector2i(x0 + 5, row)
	var right_m: Vector2i = Vector2i(x0 + 9, row)
	for e in [["Burner", red_c], ["Burner", blue_c], ["Mirror", left_m], ["Mirror", right_m]]:
		if not mb.place_machine(String(e[0]), e[1]):
			push_error("creative_shot: не встало: %s" % String(e[0]))
			return false
	var red = world.machines[red_c]
	var blue = world.machines[blue_c]
	while int(red.dir) != 0:
		red.turn()
	while int(blue.dir) != 2:
		blue.turn()
	red.add_fuel(IDs.I.COAL, 2)
	blue.add_fuel(IDs.I.CRYSTAL, 2)
	while int(world.machines[right_m].dir) != 1:
		world.machines[right_m].turn()
	game.call("set_clock", 3)       # ночь, часы стоят
	player.call("set_flying", true)
	player.global_position = world.cell_to_world(Vector2i(x0 + 7, row - 3))
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	if hud != null:
		hud.call("clear_notes")
		hud.set("quiet_card", true)   # карточка клавиш начала игры кадр не закрывает
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.reset_smoothing()
	# Лучи встают за пару тактов схемы; ждём оба.
	var lit: bool = false
	for i in 240:
		await process_frame
		if int(world.beams.color_at(left_m + Vector2i(0, -3))) != 0 and int(world.beams.color_at(right_m + Vector2i(0, -3))) != 0:
			lit = true
			break
	await _frames(20)
	if hud != null:
		hud.call("clear_notes")   # «Свет не дотянулся» — правда, но кадр не про неё
	await _frames(3)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out_fly)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("creative_shot: %s (%d), лучи в небо %s, летит %s, часы стоят %s, сутки «%s»" % [path, err, str(lit),
			str(player.get("flying")), str(game.call("clock_stopped")), str(hud.call("day_label")) if hud != null else ""])
	return err == OK and lit and bool(player.get("flying")) and bool(game.call("clock_stopped"))


## Третий кадр: схема из тетради поставлена целиком, работает, щуп называет луч.
func _scheme_frame(player: Node2D, hud: Node, ui: Node) -> bool:
	if _out_scheme == "":
		return true
	var world: Node = root.get_node("World")
	var ghost_plan: GDScript = load("res://scripts/world/ghost_plan.gd")
	var deck: int = _home.y - 9
	var x0: int = _home.x + 14      # правее площадки второго кадра
	for x in range(x0, x0 + 15):
		for y in range(deck - 12, deck):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, deck, IDs.T.ROOM_PANEL)
	for x in [x0 + 2, x0 + 7, x0 + 12]:
		world.set_tile(x, deck, IDs.T.LIGHT_CRYSTAL)
	player.call("set_flying", false)
	player.global_position = world.cell_to_world(Vector2i(x0 + 1, deck - 1)) + Vector2(0.0, -3.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	if hud != null:
		hud.call("clear_notes")
	await _frames(20)
	# Как игрок: тетрадь (N), страница «Кодовый замок», кнопка «Поставить схему».
	var book = ui.get("schemes")
	book.open(2)
	await _frames(2)
	book.press("build")
	await _frames(4)
	var plan = ghost_plan.get("active")
	if plan == null or int(plan.pending()) != 0:
		push_error("creative_shot: схема не встала целиком")
		return false
	var anchor: Vector2i = plan.cells[0]["c"]   # главный огонёк: нижний ряд, левая клетка
	for dx in [2, 4]:
		var lever = world.machines.get(anchor + Vector2i(dx, -2))
		if lever != null:
			lever.set_on(true)
	world.beams.mark_dirty()
	var door: Vector2i = anchor + Vector2i(7, 0)
	var opened: bool = false
	for i in 240:
		await process_frame
		if int(world.get_tile(door.x, door.y)) == IDs.T.LIGHT_DOOR_OPEN:
			opened = true
			break
	# Курсор — на зелёном луче между рычагом и заслонкой: плашка щупа.
	player.set("test_input", {"mouse": world.cell_to_world(anchor + Vector2i(2, -1))})
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.reset_smoothing()
	await _frames(30)
	var probe: String = str(hud.get("hint_text")) if hud != null else ""
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out_scheme)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("creative_shot: %s (%d), дверь открыта %s, плашка «%s»" % [path, err, str(opened), probe])
	return err == OK and opened and probe.begins_with("Щуп")


func _stacks(player) -> int:
	var n: int = 0
	for s in player.inv.slots:
		if not s.is_empty():
			n += 1
	return n


func _frames(n: int) -> void:
	for i in n:
		await process_frame
