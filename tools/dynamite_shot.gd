extends SceneTree
## Кадры «Динамит и атомная бомба» (ADR-035, #1527; docs/adr/0035-blast.md):
##   docs/img/shots/dynamite.png      — динамит с горящим фитилём: отсчёт над зарядом, герой рядом,
##                                      слева сундук; плашка «Фитиль горит…»;
##   docs/img/shots/dynamite_boom.png — сам взрыв: вспышка, кольцо и искры, героя подбросило;
##   docs/img/shots/dynamite_hole.png — яма после взрыва: сундук и камень под ним целы, жила
##                                      кристалла торчит из стенки, на дне выбитый камень;
##   docs/img/shots/atom_crater.png   — воронка атомной бомбы: на дне светится атомное стекло,
##                                      песок слева сплавился в стекло, справа в камне — кристаллы
##                                      и обсидиан.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/dynamite_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/]
##
## Классы с автозагрузками в --script заранее не компилируются — мир, игра и взрыв берутся
## узлами и загруженными скриптами.

const HARD_LIMIT: float = 60.0
const TILE: int = 16

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots/"
var _world: Node = null
var _blast: GDScript = null
var _machines: GDScript = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_dir = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("dynamite_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("dynamite_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	_blast = load("res://scripts/world/blast.gd")
	_machines = load("res://scripts/machines/machine_base.gd")
	game.set("time_of_day", 0.30)
	game.set("game_time", 40.0)
	await _frames(8)
	var player: Node2D = current_scene.get("player")
	if player == null:
		push_error("dynamite_shot: героя нет")
		quit(1)
		return
	var hud: Node = ui.get("hud")
	var fine: bool = true

	# --- Динамит: ровная каменная площадка под небом, в стороне от лагеря и домов.
	var a: Vector2i = _site(int(_world.W) / 2 + 64, 14)
	_ground(a, 14, IDs.T.STONE)
	# Заряд — в ямке на клетку ниже земли: круг взрыва уходит в породу. Слева сундук, в породе —
	# жила кристалла (останется) и уголь (выбьет).
	var charge_c: Vector2i = a
	var chest_c: Vector2i = a + Vector2i(-3, -1)
	_world.set_tile(a.x, a.y, IDs.T.AIR)
	_world.set_tile(a.x + 1, a.y + 2, IDs.T.CRYSTAL_ORE)
	_world.set_tile(a.x + 2, a.y + 2, IDs.T.CRYSTAL_ORE)
	_world.set_tile(a.x - 1, a.y + 2, IDs.T.COAL_ORE)
	_world.set_tile(a.x - 2, a.y + 1, IDs.T.COAL_ORE)
	_machines.place_machine("Chest", chest_c)
	_machines.place_machine("Dynamite", charge_c)
	var chest: Node2D = _world.machines[chest_c]
	chest.call("receive_item", IDs.I.APPLE, 5)
	var charge: Node2D = _world.machines[charge_c]
	player.set("invuln", 0.0)
	# Лапа пустая: призрак блока из хотбара в кадр не лезет.
	var inv: Object = player.get("inv")
	for k in int(inv.get("hotbar_size")):
		if inv.slots[k].is_empty():
			inv.set("selected", k)
			break
	player.global_position = _world.cell_to_world(a + Vector2i(2, -1)) + Vector2(0.0, -3.0)
	player.set("facing", -1)
	player.set("test_input", {"keys": {}, "mouse": charge.global_position, "mouse_buttons": {}})
	_reveal(a, 16)
	_no_guests()
	hud.set("notes", [])
	await _frames(20)
	var said: String = String(charge.call("ignite", 0, -1.0))
	await _frames(50)
	var hint: String = String(hud.get("hint_text"))
	var lit: bool = bool(charge.call("lit"))
	var at: Vector2 = charge.get_global_transform_with_canvas().origin
	fine = await _grab("dynamite.png", Rect2i(int(at.x) - 120, int(at.y) - 100, 230, 150), 3) and fine
	print("dynamite_shot: фитиль %s («%s»), плашка «%s»" % [lit, said, hint])
	fine = fine and lit and said == "" and hint.begins_with("Фитиль горит")
	var hp0: float = float(player.get("hp"))
	var n0: int = int(_blast.get("count"))
	for i in 240:
		await process_frame
		if int(_blast.get("count")) > n0:
			break
	var res: Dictionary = _blast.get("last")
	# Сам взрыв: вспышка, кольцо и искры — через несколько кадров после него.
	await _frames(5)
	var boom_at: Vector2 = _screen(a)
	fine = await _grab("dynamite_boom.png", Rect2i(int(boom_at.x) - 200, int(boom_at.y) - 150, 400, 260), 2) and fine
	await _frames(100)
	# Герой — на краю ямы справа, курсор в небе: рамки и клавиши в кадре нет.
	player.global_position = _world.cell_to_world(a + Vector2i(4, -1)) + Vector2(0.0, -3.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	player.set("test_input", {"keys": {}, "mouse": player.global_position + Vector2(40.0, -120.0), "mouse_buttons": {}})
	hud.set("notes", [])
	_no_guests()
	await _frames(30)
	var hole_at: Vector2 = _screen(a + Vector2i(0, 1))
	fine = await _grab("dynamite_hole.png", Rect2i(int(hole_at.x) - 180, int(hole_at.y) - 120, 380, 230), 3) and fine
	var chest_ok: bool = _world.machines.get(chest_c) == chest and int(_world.get_tile(chest_c.x, chest_c.y + 1)) == IDs.T.STONE
	var crystal_ok: bool = int(_world.get_tile(a.x + 1, a.y + 2)) == IDs.T.CRYSTAL_ORE
	print("dynamite_shot: выбито %d, упало %s, сундук цел %s, кристалл цел %s, здоровье %.0f → %.0f" % [
			int(res.get("broken", -1)), str(res.get("dropped", {})), chest_ok, crystal_ok, hp0, float(player.get("hp"))])
	fine = fine and int(res.get("broken", 0)) > 10 and chest_ok and crystal_ok and float(player.get("hp")) == hp0

	# --- Атомная бомба: слева от неё песок, справа камень.
	var b: Vector2i = _site(a.x + 44, 18)
	_ground(b, 18, IDs.T.STONE)
	for x in range(b.x - 18, b.x - 1):
		for y in range(b.y, b.y + 14):
			_world.set_tile(x, y, IDs.T.SAND)
	var bomb_c: Vector2i = b + Vector2i(0, -1)
	_machines.place_machine("AtomBomb", bomb_c)
	var bomb: Node2D = _world.machines[bomb_c]
	player.global_position = _world.cell_to_world(b + Vector2i(16, -1)) + Vector2(0.0, -3.0)
	_reveal(b, 20)
	await _frames(10)
	n0 = int(_blast.get("count"))
	bomb.call("ignite", 0, 0.5)
	for i in 120:
		await process_frame
		if int(_blast.get("count")) > n0:
			break
	res = _blast.get("last")
	await _frames(90)
	# Герой — на краю воронки справа: она вся в кадре слева от него.
	player.global_position = _world.cell_to_world(b + Vector2i(3, 5)) + Vector2(0.0, -3.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	player.set("test_input", {"keys": {}, "mouse": player.global_position + Vector2(-60.0, -120.0), "mouse_buttons": {}})
	hud.set("notes", [])
	hud.visible = false   # карточка цели и хотбар воронку не закрывают
	_reveal(b, 20)
	_no_guests()
	await _frames(90)
	var mid: Vector2 = _screen(b + Vector2i(0, 2))
	fine = await _grab("atom_crater.png", Rect2i(int(mid.x) - 330, int(mid.y) - 200, 660, 400), 2) and fine
	print("dynamite_shot: бомба — выбито %d, стекла %d, атомного стекла %d, кристаллов %d, обсидиана %d, упало %s" % [
			int(res.get("broken", -1)), int(res.get("glass", -1)), int(res.get("trophy", -1)), int(res.get("crystals", -1)),
			int(res.get("obsidian", -1)), str(res.get("dropped", {}))])
	fine = fine and int(res.get("trophy", 0)) == 5 and int(res.get("glass", 0)) > 0 and int(res.get("crystals", 0)) > 0 \
			and (res.get("dropped", {}) as Dictionary).is_empty()
	if not fine:
		push_error("dynamite_shot: на экране не то, что должно быть")
	quit(0 if fine else 1)


## Гости кадра — Большой Мур, ниндзя, пыхтуны, птицы — уходят: кадр о взрыве.
func _no_guests() -> void:
	for group in ["cat_mob", "strange_folk", "bird", "phantom"]:
		for n in get_nodes_in_group(group):
			if is_instance_valid(n):
				n.queue_free()


## Столбец для площадки шириной 2 × half клеток, начиная с x: там, где взрывать можно. Клетка
## поверхности — первая твёрдая сверху.
func _site(from: int, half: int) -> Vector2i:
	var x: int = from
	while x < int(_world.W) - half - 6:
		var y: int = int(_world.surface[x])
		if String(_blast.call("refusal_pack", Vector2i(x, y), 7 + half, 0)) == "":
			return Vector2i(x, y)
		x += 4
	return Vector2i(from, int(_world.surface[from]))


## Ровная площадка: half клеток в обе стороны от c — небо над строкой c.y, ниже — блок tile.
func _ground(c: Vector2i, half: int, tile: int) -> void:
	for x in range(c.x - half, c.x + half + 1):
		for y in range(c.y - 24, c.y):
			if _world.machines.has(Vector2i(x, y)):
				_world.machines[Vector2i(x, y)].queue_free()
				_world.machines.erase(Vector2i(x, y))
			_world.set_tile(x, y, IDs.T.AIR)
		for y in range(c.y, c.y + 16):
			_world.set_tile(x, y, tile)
	for p in _world.plants:
		if is_instance_valid(p) and absi(int(p.global_position.x) / TILE - c.x) <= half + 2:
			p.set("alive", false)
			p.visible = false


func _reveal(c: Vector2i, r: int) -> void:
	var cells: Array = []
	for x in range(c.x - r, c.x + r + 1):
		for y in range(c.y - r, c.y + r + 1):
			cells.append(Vector2i(x, y))
	_world.reveal_cells(cells)


## Где клетка c на экране.
func _screen(c: Vector2i) -> Vector2:
	return root.get_canvas_transform() * (_world.cell_to_world(c) as Vector2)


## Кадр окна в файл name; region — вырезать эту часть (пусто — весь кадр), zoom — увеличить её
## во столько раз без сглаживания.
func _grab(name: String, region: Rect2i = Rect2i(), zoom: int = 1) -> bool:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("dynamite_shot: пустой кадр %s" % name)
		return false
	if region.has_area():
		img = img.get_region(region.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	if zoom > 1:
		img.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	var path: String = ProjectSettings.globalize_path(_dir + name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("dynamite_shot: %s (%d), %dx%d" % [path, err, img.get_width(), img.get_height()])
	return err == OK


func _frames(n: int) -> void:
	for i in n:
		await process_frame
