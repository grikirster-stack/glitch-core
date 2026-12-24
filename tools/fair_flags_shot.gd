extends SceneTree
## Кадры «Флажки в мире» и «Соперник растёт» (ADR-034, #1516):
##   docs/img/shots/fair_flags_sign.png — вывеска двора Снежка: на верхней рейке флажки его побед
##                                        во враждах с игроками;
##   docs/img/shots/fair_flags_pail.png — копилка игрока: над ней флажки его побед, правее — флаг
##                                        хозяйства (наряд ателье);
##   docs/img/shots/fair_shop_grown.png — двор Ириски, когда она выросла («Соперник растёт»): у
##                                        корзины вишня и цветочный куст;
##   docs/img/shots/fair_shop_bakery.png — второй рост Ириски: «Заводная пекарня» на левом краю
##                                        настила, котик несёт плоды в печку.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/fair_flags_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/] [--sign=3] [--pail=2]
##
## Классы с автозагрузками в --script заранее не компилируются — мир, игра и ярмарка берутся
## узлами и загруженными скриптами.

const HARD_LIMIT: float = 90.0

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots/"
var _sign_flags: int = 3
var _pail_flags: int = 2
var _world: Node = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_dir = a.substr(6)
		elif a.begins_with("--sign="):
			_sign_flags = int(a.substr(7))
		elif a.begins_with("--pail="):
			_pail_flags = int(a.substr(7))
	if DisplayServer.get_name() == "headless":
		print("fair_flags_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("fair_flags_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.30)
	game.set("game_time", 40.0)
	await _frames(8)
	var player: Node2D = current_scene.get("player")
	if player == null:
		push_error("fair_flags_shot: героя нет")
		quit(1)
		return
	player.set("invuln", 1.0e9)
	var fair_script: GDScript = load("res://scripts/world/neighbor_fair.gd")
	var fair: Object = game.get("fair")
	var joined: Dictionary = fair.call("command", player, fair_script.Act.JOIN)
	var lots: Dictionary = fair.get("sites").get("lots")
	if not bool(joined.get("ok", false)) or lots.size() != 2:
		push_error("fair_flags_shot: ярмарка не завелась (%s)" % str(joined))
		quit(1)
		return
	var yards: Dictionary = fair.get("_yards")
	var me: int = int(fair.call("view", player).get("id", 0))
	yards[fair_script.ANGLER]["flags"] = _sign_flags
	yards[me]["flags"] = _pail_flags
	# Флаг хозяйства на копилке игрока: наряд ателье — три полосы.
	var workers: GDScript = load("res://scripts/world/workers.gd")
	workers.set("local_crew", [[0, 0, 8, 3], [0, 1, 8, 3], [0, 2, 8, 11], [0, 3, 8, 11], [0, 4, 8, 3], [0, 5, 8, 3], [0, 6, 8, 11]])
	var hud: Node = ui.get("hud")
	for n in get_nodes_in_group("cat_mob") + get_nodes_in_group("bird") + get_nodes_in_group("phantom"):
		if is_instance_valid(n):
			n.queue_free()
	# Без тумана войны и затемнения вне круга обзора: кадр о вывеске и копилке.
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer":
			n.visible = false
	var fine: bool = true

	# --- Вывеска Снежка: герой стоит у копилки его двора.
	var lake: Vector2i = lots[fair_script.ANGLER]
	_reveal(lake, 24)
	player.global_position = _world.cell_to_world(lake + Vector2i(-2, 0)) + Vector2(0.0, -3.0)
	player.set("facing", 1)
	hud.set("notes", [])
	await _frames(40)
	var bank: Node2D = _world.machines.get(lake)
	print("fair_flags_shot: у вывески флажков %d" % int(bank.get("wins")))
	fine = fine and int(bank.get("wins")) == _sign_flags
	var at: Vector2 = root.get_canvas_transform() * bank.global_position
	fine = await _grab("fair_flags_sign.png", Rect2i(int(at.x) - 210, int(at.y) - 200, 340, 240)) and fine

	# --- Копилка игрока на ровном месте у лагеря.
	var machines: GDScript = load("res://scripts/machines/machine_base.gd")
	var spot: Vector2i = _flat(int(_world.get("beacon_cell").x) + 40)
	machines.place_machine("Pail", spot)
	var pail: Node2D = _world.machines[spot]
	# Хозяин — герой, но без вспышки зоны (stamp своим героем показывает зону на пять секунд).
	var members: Dictionary = fair.get("_members")
	pail.set("owner_uid", int(members.keys()[0]))
	pail.set("owner_nick", String(player.get("nick")))
	pail.call("put", 14)
	_reveal(spot, 16)
	player.global_position = _world.cell_to_world(spot + Vector2i(-3, 0)) + Vector2(0.0, -3.0)
	await _frames(40)
	print("fair_flags_shot: над копилкой флажков %d" % int(pail.get("wins")))
	fine = fine and int(pail.get("wins")) == _pail_flags
	at = root.get_canvas_transform() * pail.global_position
	fine = await _grab("fair_flags_pail.png", Rect2i(int(at.x) - 110, int(at.y) - 90, 170, 120), 2) and fine

	# --- Двор Ириски после роста: сад у корзины, герой в стороне — без окна почты и подсказок.
	var market: Vector2i = lots[fair_script.MERCHANT]
	var grown: bool = bool(fair.get("sites").call("grow_shop"))
	_reveal(market, 24)
	player.global_position = _world.cell_to_world(market + Vector2i(13, 0)) + Vector2(0.0, -3.0)
	await _frames(40)
	print("fair_flags_shot: сад Ириски посажен — %s" % grown)
	fine = fine and grown
	at = root.get_canvas_transform() * _world.machines[market].global_position
	fine = await _grab("fair_shop_grown.png", Rect2i(int(at.x) - 260, int(at.y) - 170, 520, 210)) and fine

	# --- Второй рост: пекарня. Плоды в сундуке, котик в дороге.
	var yard: GDScript = load("res://scripts/world/fair_yards.gd")
	var workplace: GDScript = load("res://scripts/machines/workplace.gd")
	workplace.stow(_world.machines[market + yard.STORE], int(yard._pie_fruit()), yard.BAKERY_SPARE + yard.BAKERY_FRUIT)
	var baked: bool = bool(fair.get("sites").call("grow_bakery"))
	print("fair_flags_shot: пекарня Ириски построена — %s" % baked)
	fine = fine and baked
	for step in 15:
		player.global_position = _world.cell_to_world(market + Vector2i(3, 0)) + Vector2(0.0, -3.0)
		player.set("velocity", Vector2.ZERO)
		await _frames(10)
	at = root.get_canvas_transform() * _world.machines[market].global_position
	fine = await _grab("fair_shop_bakery.png", Rect2i(int(at.x) - 400, int(at.y) - 215, 680, 255)) and fine
	quit(0 if fine else 1)


## Клетка над землёй в столбце около x, где пусто и справа, и слева.
func _flat(x0: int) -> Vector2i:
	for dx in range(0, 60):
		for side in [1, -1]:
			var x: int = x0 + dx * side
			var y: int = int(_world.surface[x]) - 1
			var free: bool = true
			for k in range(-2, 3):
				var c := Vector2i(x + k, y)
				if _world.is_solid_cell(c) or _world.machines.has(c) or not _world.is_solid_cell(c + Vector2i.DOWN):
					free = false
			if free:
				return Vector2i(x, y)
	return Vector2i(x0, int(_world.surface[x0]) - 1)


func _reveal(c: Vector2i, r: int) -> void:
	var cells: Array = []
	for x in range(c.x - r, c.x + r + 1):
		for y in range(c.y - r, c.y + r + 1):
			cells.append(Vector2i(x, y))
	_world.reveal_cells(cells)


## Кадр окна в файл name; region — вырезать эту часть (пусто — весь кадр), zoom — увеличить её
## во столько раз без сглаживания.
func _grab(name: String, region: Rect2i = Rect2i(), zoom: int = 1) -> bool:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("fair_flags_shot: пустой кадр %s" % name)
		return false
	if region.has_area():
		img = img.get_region(region.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	if zoom > 1:
		img.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	var path: String = ProjectSettings.globalize_path(_dir + name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("fair_flags_shot: %s (%d), %dx%d" % [path, err, img.get_width(), img.get_height()])
	return err == OK


func _frames(n: int) -> void:
	for i in n:
		await process_frame
