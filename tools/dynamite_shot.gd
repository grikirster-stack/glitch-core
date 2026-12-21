extends SceneTree
## Кадры «Динамит и атомная бомба» (ADR-035, #1527; docs/adr/0035-blast.md):
##   docs/img/shots/dynamite.png      — динамит с горящим фитилём: отсчёт над зарядом, герой рядом,
##                                      слева сундук; плашка «Фитиль горит…»;
##   docs/img/shots/dynamite_boom.png — сам взрыв: вспышка, кольцо и искры, героя подбросило;
##   docs/img/shots/dynamite_hole.png — яма после взрыва: сундук и камень под ним целы, жила
##                                      кристалла торчит из стенки, на дне выбитый камень;
##   docs/img/shots/atom_cloud.png       — силуэт облака в первые секунды взрыва;
##   docs/img/shots/atom_compaction.png — оплавленный след в свободной одиночной игре.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/dynamite_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/] [--atom-only] [--atom-sequence] [--atom-water]
##
## Классы с автозагрузками в --script заранее не компилируются — мир, игра и взрыв берутся
## узлами и загруженными скриптами.

const HARD_LIMIT: float = 60.0
const TILE: int = 16

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots/"
var _atom_only: bool = false
var _atom_sequence: bool = false
var _atom_water: bool = false
var _world: Node = null
var _blast: GDScript = null
var _machines: GDScript = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_dir = a.substr(6)
		elif a == "--atom-only":
			_atom_only = true
		elif a == "--atom-sequence":
			_atom_sequence = true
		elif a == "--atom-water":
			_atom_only = true
			_atom_water = true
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
	if _atom_only:
		var captured: bool = await _atom_shot(player, hud)
		quit(0 if captured else 1)
		return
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

	fine = await _atom_shot(player, hud) and fine
	if not fine:
		push_error("dynamite_shot: на экране не то, что должно быть")
	quit(0 if fine else 1)


## Снимаем настоящий большой взрыв в ландшафте сида: без подмены радиуса или облака.
func _atom_shot(player: Node2D, hud: Node) -> bool:
	var radius: int = int(_blast.call("bomb_radius"))
	var c: Vector2i = _atom_site(radius)
	if c.x < 0:
		push_error("dynamite_shot: нет участка для широкой волны")
		return false
	if _atom_water:
		_water_chamber(c)
	_machines.place_machine("AtomBomb", c)
	var bomb: Node2D = _world.machines.get(c)
	if bomb == null:
		return false
	var x: int = c.x + radius + 4
	player.global_position = (_world.cell_to_world(Vector2i(x, _world.surface[x] - 1)) as Vector2) + Vector2(0.0, -3.0)
	player.set("vel", Vector2.ZERO)
	player.set("test_input", {"keys": {}, "mouse": Vector2.ZERO, "mouse_buttons": {}})
	hud.hide()
	_no_guests()
	var at: Vector2 = _world.cell_to_world(c)
	var cam: Camera2D = Camera2D.new()
	current_scene.add_child(cam)
	cam.global_position = at + (Vector2(-54.0, 2.0) if _atom_water else Vector2(0.0, -74.0))
	cam.zoom = Vector2.ONE * (1.65 if _atom_water else 1.7)
	cam.make_current()
	_reveal(c, 60)
	var fog_script: GDScript = load("res://scripts/ui/fog_layer.gd")
	for layer in current_scene.get_children():
		if layer.get_script() == fog_script:
			layer.hide()   # только кадр: без дальнего затемнения и обрезанных углов
	await _frames(60 if _atom_water else 15)
	var region := Rect2i(140, 46, 1000, 610)
	var before: bool = not _atom_water or await _grab("cave_before.png", region)
	var n0: int = int(_blast.get("count"))
	var why: String = bomb.call("ignite", 0, 0.5)
	if why != "":
		push_error("dynamite_shot: фитиль не зажёгся: %s" % why)
		return false
	for i in 120:
		await process_frame
		if int(_blast.get("count")) > n0:
			break
	var res: Dictionary = _blast.get("last")
	if int(_blast.get("count")) <= n0 or int(res.get("radius", 0)) != radius:
		push_error("dynamite_shot: широкого взрыва нет")
		return false
	if _atom_water:
		var sequence: bool = before
		for frame in 40:
			sequence = await _grab("cave/%03d.png" % frame, region) and sequence
			await _frames(3)
		var after: bool = await _grab("cave_after.png", region)
		var lava_at: Vector2i = _cave_lava(c)
		var detail: bool = false
		if lava_at.x >= 0:
			cam.global_position = _world.cell_to_world(lava_at) + Vector2(0.0, -42.0)
			await _frames(15)
			detail = await _grab("cave_floor.png", Rect2i(220, 160, 840, 440))
		print("dynamite_shot: пещера — уплотнено %d, перенесено %d, клеток лавы %d, образцы %.1f мс" % [
				res["compacted"], res["broken"], res["melted"], float(res["scenery_us"]) / 1000.0])
		return sequence and after and detail and int(res["broken"]) > 37 and int(res["melted"]) > 0
	var cloud: bool = true
	if _atom_sequence:
		for frame in 38:
			cloud = await _grab("wave/%03d.png" % frame, region) and cloud
			if frame == 15:
				cloud = await _grab("atom_cloud.png", region) and cloud
			await _frames(6 if frame == 15 else 7)
	else:
		await _frames(107)
		cloud = await _grab("atom_cloud.png", region)
	cam.global_position = at + Vector2(0.0, 88.0)
	cam.zoom = Vector2.ONE * 0.44
	# На общем кадре видны оба края зоны и новый рельеф после волны.
	_reveal(c + Vector2i(-radius, 0), 34)
	_reveal(c + Vector2i(radius, 0), 34)
	await _frames(60 if _atom_sequence else 212)
	var wide: bool = await _grab("atom_compaction.png", Rect2i(20, 60, 1240, 600))
	print("dynamite_shot: бомба — радиус %d, заменено %d, выбито %d, порода %.1f мс, образцы %.1f мс" % [
			radius, int(res.get("compacted", 0)), int(res.get("broken", -1)), float(res.get("terrain_us", 0)) / 1000.0,
			float(res.get("scenery_us", 0)) / 1000.0])
	return cloud and wide and int(res.get("compacted", 0)) > 50


## Каменная пещера с сухими плечами по бокам и отдельной чашей. Готовим только для кадра.
func _water_chamber(c: Vector2i) -> void:
	var extent := Vector2i(22, 15)
	for dx in range(-extent.x, extent.x + 1):
		for dy in range(-extent.y, extent.y + 1):
			var tid: int = IDs.T.STONE if dy > 4 else IDs.T.DIRT
			if absi(dx) < 21 and dy >= -6 - absi(dx) % 3 and dy < (2 if absi(dx) < 9 else 1):
				tid = IDs.T.AIR
			# Верх и боковые стенки непроницаемы, до самой воды пролом не доходит.
			if dx >= -20 and dx <= -13 and dy >= 2 and dy <= 8:
				tid = IDs.T.WATER
			if dy >= 2 and (dx == -11 or dx == 11):
				tid = IDs.T.OBSIDIAN
			_world.set_tile(c.x + dx, c.y + dy, tid)


func _cave_lava(c: Vector2i) -> Vector2i:
	# Находим доступную лаву именно в заготовленной пещере, не в соседнем биоме.
	for dy in range(1, 17):
		for dx in range(-10, 11):
			var at: Vector2i = c + Vector2i(dx, dy)
			if _world.get_tile_v(at) == IDs.T.LAVA and _world.get_tile_v(at + Vector2i.UP) == IDs.T.AIR:
				return at
	return Vector2i(-1, -1)


func _atom_site(radius: int) -> Vector2i:
	var w: int = int(_world.W)
	var mid: int = w / 2
	for side in [1, -1]:
		for distance in range(radius + 28, mid - radius - 14, 3):
			var x: int = mid + distance * side
			var y: int = int(_world.surface[x]) - 1
			if _atom_water:
				y = mini(y + 35, int(_world.H) - 14)
			var c := Vector2i(x, y)
			if String(_blast.call("refusal_pack", c, radius, 0)) == "" and (_atom_water or not _world.is_solid_cell(c)) \
					and not _world.machines.has(c):
				return c
	return Vector2i(-1, -1)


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
