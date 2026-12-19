extends SceneTree
## Кадр «Пирог своими лапами» (docs/cats.md): колоски (спелые, срезанные и росток), гнездо
## пыхтунов с яйцами и сторожем, печка печёт пирог, рядом сундук. Headless не рисует — окно
## за экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/pie_shot.gd -- --seed=31337 [--out=res://…png]
##     [--biome=snow] [--zoom=4] [--bakery]
## --bakery — кадр «Пекарня» (#1203): три печки пекут хлеб, яблочный пирог и печенье, перед
## каждой на траве — её выпечка; герой с мукой в лапе (docs/img/shots/bakery.png).
## --milk — кадр «Молоко и блинчики» (#1216): коровка-котик с молоком на лугу, герой с молоком в
## лапе, печка печёт блинчики, рядом стопка (docs/img/shots/milk.png).
## --flashlight — кадр «Фонарик-светлячок» (#1229): пещера глубоко под полянкой, герой с
## фонариком в лапе смотрит вправо — луч открывает туман и руду впереди
## (docs/img/shots/flashlight.png; снят с --zoom=2.5: при 4 луч длиннее кадра).
## --sea-cow — кадр «Морская корова» (#1539): пруд на полянке, коровка-котик плавает на воде
## и покачивается, вокруг рябь; слева на траве пасётся вторая, справа на берегу герой
## (docs/img/shots/sea_cow.png).

const HARD_LIMIT: float = 25.0
## Ровная полянка под кадр: столько клеток в ширину.
const GLADE: int = 22

var _elapsed: float = 0.0
var _out: String = ""
var _biome: String = ""
var _zoom: float = 4.0
var _bakery: bool = false
var _milk: bool = false
var _flashlight: bool = false
var _sea_cow: bool = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--biome="):
			_biome = a.substr(8)
		elif a.begins_with("--zoom="):
			_zoom = float(a.substr(7))
		elif a == "--bakery":
			_bakery = true
		elif a == "--milk":
			_milk = true
		elif a == "--flashlight":
			_flashlight = true
		elif a == "--sea-cow":
			_sea_cow = true
	if _out == "" and _flashlight:
		_out = "res://docs/img/shots/flashlight.png"
	if _out == "" and _sea_cow:
		_out = "res://docs/img/shots/sea_cow.png"
	if _out == "":
		_out = "res://docs/img/shots/milk.png" if _milk else ("res://docs/img/shots/bakery.png" if _bakery else "res://docs/img/shots/pie.png")
	if DisplayServer.get_name() == "headless":
		print("pie_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("pie_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	if _biome != "":
		world.set("biome", _biome)
		if world.get("tilemap"):
			world.get("tilemap").clear()
		world.call("generate", int(world.get("world_seed")))
		game.call("reset_run")
	game.set("time_of_day", 0.32)
	game.set("game_time", 200.0)
	await _frames(6)
	# Полянка в стороне от лагеря и подальше от Мурграда: ровная трава, над ней чисто,
	# прежних растений на ней нет.
	var x0: int = int(world.beacon_cell.x) + 34
	var vc: Vector2i = world.get("village_cell")
	if vc.x >= 0 and vc.x > int(world.beacon_cell.x):
		x0 = int(world.beacon_cell.x) - 34 - GLADE
	var g: int = int(world.surface[x0 + GLADE / 2])
	for x in range(x0 - 4, x0 + GLADE + 4):
		for y in range(g - 14, g):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, g, IDs.T.GRASS)
		for y in range(g + 1, g + 6):
			if world.get_tile(x, y) == IDs.T.AIR or world.get_tile(x, y) == IDs.T.WATER:
				world.set_tile(x, y, IDs.T.DIRT)
	for p in world.plants:
		var px: int = world.world_to_cell(p.global_position).x
		if px >= x0 - 6 and px <= x0 + GLADE + 6:
			p.alive = false
	if _bakery:
		await _bakery_shot(world, game, x0, g)
		return
	if _milk:
		await _milk_shot(world, game, x0, g)
		return
	if _flashlight:
		await _flashlight_shot(world, game, x0, g)
		return
	if _sea_cow:
		await _sea_cow_shot(world, game, x0, g)
		return
	# Слева направо: спелые колоски, срезанные (один колос), росток, гнездо со сторожем,
	# герой, печка с сундуком.
	var ripe = world._add_plant("wheat", x0 + 2, g)
	var cut = world._add_plant("wheat", x0 + 5, g)
	var young = world.add_planted("wheat", x0 + 8, g, float(game.game_time) - 45.0)
	var nest = world._add_plant("nest", x0 + 12, g)
	game._ensure_flora()
	game.flora[ripe.index] = 3
	game.flora[cut.index] = 1
	game.flora[young.index] = 0
	game.flora[nest.index] = 2
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var oven_cell: Vector2i = Vector2i(x0 + 18, g - 1)
	var chest_cell: Vector2i = Vector2i(x0 + 19, g - 1)
	if not mb.place_machine("Oven", oven_cell) or not mb.place_machine("Chest", chest_cell):
		push_error("pie_shot: печка или сундук не встали")
		quit(1)
		return
	var oven = world.machines[oven_cell]
	oven.stock = {IDs.I.FLOUR: 2, IDs.I.EGG: 2, IDs.I.CHERRY: 4, IDs.I.COAL: 2}
	oven._start()
	oven.job = Balance.OVEN_BAKE_TIME * 0.5
	oven.progress = 0.5
	oven.set_process(false)   # пирог в кадре так и печётся
	world.machines[chest_cell].receive_item(IDs.I.PIE, 2)
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(Vector2i(x0 + 16, g - 1))
		player.set("facing", 1)
		player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
		world.reveal_around(Vector2i(x0 + GLADE / 2, g), 40)
		_frame(player, world.cell_to_world(Vector2i(x0 + 11, g - 3)))
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	# Сторожа гнезда зовём сами: под --script (TestEnv) он сам не появляется. Герой поодаль —
	# пыхтун вылезает; ждём, пока поднимется целиком. Узел существ — по группе: имя класса
	# здесь не называем (скрипт кадра собирается раньше автозагрузок, а StrangeFolk на них
	# опирается).
	var folks: Array = get_nodes_in_group("strange_folk")
	if not folks.is_empty() and player != null:
		folks[0].call("tick_sitters", player.global_position)
	await _frames(90)
	var sitter = folks[0].call("sitter", int(nest.index)) if not folks.is_empty() else null
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("pie_shot: %s (%d) %dx%d, сторож %s, печётся %s, припасов на %d" % [path, err, img.get_width(),
			img.get_height(), "снаружи" if sitter != null and float(sitter.out) >= 1.0 else "нет", str(oven.baking),
			int(oven.sets())])
	quit(0 if err == OK and sitter != null and bool(oven.baking) else 1)


## Кадр «Пекарня» (#1203): спелые колоски, герой с мукой в лапе и три печки — хлеб, яблочный
## пирог и печенье печётся каждый своё; перед каждой печкой лежит её выпечка.
func _bakery_shot(world: Node, game: Node, x0: int, g: int) -> void:
	var ripe = world._add_plant("wheat", x0 + 2, g)
	game._ensure_flora()
	game.flora[ripe.index] = 3
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var oven_script: GDScript = load("res://scripts/machines/oven.gd")
	var item_script: GDScript = load("res://scripts/entities/item_entity.gd")
	var bakes: Array = [oven_script.BREAD, oven_script.APPLE_PIE, oven_script.COOKIE]
	var hot: int = 0
	for k in bakes.size():
		var c: Vector2i = Vector2i(x0 + 9 + k * 3, g - 1)
		if not mb.place_machine("Oven", c):
			push_error("pie_shot: печка не встала")
			quit(1)
			return
		var oven = world.machines[c]
		oven.bake = int(bakes[k])
		oven.stock = {IDs.I.FLOUR: 4, IDs.I.EGG: 2, IDs.I.APPLE: 4, IDs.I.COCONUT: 2, IDs.I.COAL: 4}
		oven._start()
		oven.job = Balance.OVEN_BAKE_TIME * (0.3 + 0.2 * float(k))
		oven.progress = oven.job / Balance.OVEN_BAKE_TIME
		oven.set_process(false)   # в кадре так и печётся
		if bool(oven.baking) and int(oven.in_oven) == int(bakes[k]):
			hot += 1
		item_script.drop(oven_script.item_of(int(bakes[k])), oven_script.out_of(int(bakes[k])),
				world.cell_to_world(Vector2i(c.x + 1, g - 1)) + Vector2(0.0, -2.0))
	var player: Node2D = current_scene.get("player")
	if player != null:
		# Не ближе пяти клеток к выпечке: ближе её притянет к герою (ItemEntity, магнит).
		player.global_position = world.cell_to_world(Vector2i(x0 + 5, g - 1))
		player.set("facing", 1)
		player.set("look", Profile.DEFAULT_LOOK)
		player.inv.add(IDs.I.FLOUR, 3)
		for i in player.inv.hotbar_size:
			if not player.inv.slots[i].is_empty() and int(player.inv.slots[i].id) == IDs.I.FLOUR:
				player.inv.selected = i
		world.reveal_around(Vector2i(x0 + GLADE / 2, g), 40)
		_frame(player, world.cell_to_world(Vector2i(x0 + 11, g - 3)))
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(90)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("pie_shot: %s (%d) %dx%d, печётся %d из 3" % [path, err, img.get_width(), img.get_height(), hot])
	quit(0 if err == OK and hot == bakes.size() else 1)


## Кадр «Молоко и блинчики» (#1216): коровка-котик с молоком (над спиной капелька), герой с
## молоком в лапе, печка печёт блинчики, у печки — стопка блинчиков.
func _milk_shot(world: Node, game: Node, x0: int, g: int) -> void:
	var cow = world._add_plant("cow", x0 + 4, g)
	var ripe = world._add_plant("wheat", x0 + 1, g)
	game._ensure_flora()
	game.flora[cow.index] = 1
	game.flora[ripe.index] = 3
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	var oven_script: GDScript = load("res://scripts/machines/oven.gd")
	var item_script: GDScript = load("res://scripts/entities/item_entity.gd")
	var c: Vector2i = Vector2i(x0 + 14, g - 1)
	if not mb.place_machine("Oven", c):
		push_error("pie_shot: печка не встала")
		quit(1)
		return
	var oven = world.machines[c]
	oven.bake = int(oven_script.PANCAKES)
	oven.stock = {IDs.I.FLOUR: 2, IDs.I.EGG: 2, IDs.I.MILK: 2, IDs.I.COAL: 2}
	oven._start()
	oven.job = Balance.OVEN_BAKE_TIME * 0.5
	oven.progress = 0.5
	oven.set_process(false)   # в кадре так и печётся
	item_script.drop(IDs.I.PANCAKE, Balance.PANCAKE_OUT, world.cell_to_world(Vector2i(c.x + 1, g - 1)) + Vector2(0.0, -2.0))
	var player: Node2D = current_scene.get("player")
	if player != null:
		# Не ближе пяти клеток к блинчикам: ближе их притянет к герою (ItemEntity, магнит).
		player.global_position = world.cell_to_world(Vector2i(x0 + 9, g - 1))
		player.set("facing", -1)
		player.set("look", Profile.DEFAULT_LOOK)
		player.inv.add(IDs.I.MILK, 1)
		for i in player.inv.hotbar_size:
			if not player.inv.slots[i].is_empty() and int(player.inv.slots[i].id) == IDs.I.MILK:
				player.inv.selected = i
		world.reveal_around(Vector2i(x0 + GLADE / 2, g), 40)
		_frame(player, world.cell_to_world(Vector2i(x0 + 9, g - 3)))
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(90)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("pie_shot: %s (%d) %dx%d, коровка с молоком %s, печётся %s" % [path, err, img.get_width(), img.get_height(),
			str(int(game.flora[cow.index]) > 0), str(oven.baking)])
	quit(0 if err == OK and bool(oven.baking) else 1)


## Кадр «Фонарик-светлячок» (#1229): пещера глубоко под полянкой — неровный свод, в дальней
## стене руда. Карту пещеры закрываем заново: что видно, откроют круг обзора и луч. Время —
## глубокая ночь: при тёмном амбиенте луч виден лучше всего.
func _flashlight_shot(world: Node, game: Node, x0: int, g: int) -> void:
	game.set("time_of_day", 0.03)
	var floor_y: int = g + 28
	var left: int = x0 - 2
	var right: int = x0 + 30
	for x in range(left - 1, right + 2):
		var h: int = 5 + int(round(1.5 * sin(float(x - left) * 0.55) + sin(float(x - left) * 0.21)))
		for y in range(floor_y - 12, floor_y + 2):
			var inside: bool = x >= left and x <= right and y < floor_y and y >= floor_y - h
			world.set_tile(x, y, IDs.T.AIR if inside else IDs.T.STONE)
	var ores: Array = [[IDs.T.COPPER_ORE, Vector2i(14, -7)], [IDs.T.COPPER_ORE, Vector2i(15, -7)],
			[IDs.T.CRYSTAL_ORE, Vector2i(11, 0)], [IDs.T.CRYSTAL_ORE, Vector2i(12, 0)], [IDs.T.COAL_ORE, Vector2i(9, -6)],
			[IDs.T.IRON_ORE, Vector2i(18, 0)], [IDs.T.IRON_ORE, Vector2i(19, 0)], [IDs.T.COPPER_ORE, Vector2i(31, -3)]]
	for o in ores:
		var oc: Vector2i = Vector2i(x0, floor_y) + (o[1] as Vector2i)
		if world.get_tile(oc.x, oc.y) == IDs.T.STONE:
			world.set_tile(oc.x, oc.y, int(o[0]))
	for y in range(floor_y - 30, floor_y + 20):
		for x in range(left - 30, right + 30):
			if world.in_bounds(x, y):
				world.explored[y * int(world.W) + x] = 0
	world.set("_explore_cell", Vector2i(-9999, -9999))
	world.set("_beam_key", Vector3i(-9999, -9999, 0))
	var player: Node2D = current_scene.get("player")
	if player == null:
		quit(1)
		return
	player.global_position = world.cell_to_world(Vector2i(x0 + 1, floor_y - 1))
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	player.set("look", Profile.DEFAULT_LOOK)
	player.inv.add(IDs.I.FLASHLIGHT, 1)
	for i in player.inv.hotbar_size:
		if not player.inv.slots[i].is_empty() and int(player.inv.slots[i].id) == IDs.I.FLASHLIGHT:
			player.inv.selected = i
	_frame(player, world.cell_to_world(Vector2i(x0 + 9, floor_y - 3)))
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(90)
	var beam: Dictionary = world.call("flashlight_beam", player)
	var ahead: Vector2i = world.world_to_cell(player.global_position) + Vector2i(Balance.FLASHLIGHT_REACH - 1, 0)
	var lit: bool = not beam.is_empty() and bool(world.call("is_explored", ahead))
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("pie_shot: %s (%d) %dx%d, луч %s, впереди открыто %s" % [path, err, img.get_width(), img.get_height(),
			str(not beam.is_empty()), str(lit)])
	quit(0 if err == OK and lit else 1)


## Камера героя смотрит на at с зумом _zoom. Показ двора новой игры (ViewZoom.intro) держит
## общий план и сам ведёт камеру первые секунды — его пропускаем, а зум ставим полями ViewZoom:
## zoom_to записал бы его в профиль игрока.
func _frame(player: Node2D, at: Vector2) -> void:
	var vz: Node = player.get("view_zoom")
	if vz != null:
		vz.call("skip_intro")
		vz.set("target", _zoom)
		vz.set("current", _zoom)
		vz.call("_apply")
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(_zoom, _zoom)
		cam.global_position = at
		cam.reset_smoothing()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Кадр «Морская корова» (#1539): пруд в девять клеток на полянке, коровка-котик плавает на воде
## (лапы под водой, рябь у боков), вторая пасётся на траве слева, герой — на правом берегу.
func _sea_cow_shot(world: Node, game: Node, x0: int, g: int) -> void:
	var left: int = x0 + 6
	var right: int = x0 + 14
	for x in range(left - 1, right + 2):
		for y in range(g, g + 4):
			var bank: bool = x < left or x > right or y == g + 3
			world.set_tile(x, y, (IDs.T.GRASS if y == g else IDs.T.DIRT) if bank else IDs.T.AIR)
	for x in range(left, right + 1):
		for y in range(g, g + 3):
			world.set_fluid(Vector2i(x, y), int(world.FLUID_MAX))
	var swimmer = world._add_plant("cow", x0 + 10, g)
	var grazer = world._add_plant("cow", x0 + 2, g)
	game._ensure_flora()
	game.flora[swimmer.index] = 1
	game.flora[grazer.index] = 1
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(Vector2i(x0 + 17, g - 1))
		player.set("facing", -1)
		player.set("look", Profile.DEFAULT_LOOK)
		world.reveal_around(Vector2i(x0 + GLADE / 2, g), 40)
		_frame(player, world.cell_to_world(Vector2i(x0 + 10, g - 3)))
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(90)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("pie_shot: %s (%d) %dx%d, плавает %s, на траве стоит %s" % [path, err, img.get_width(), img.get_height(),
			str(swimmer.floating), str(not grazer.floating)])
	quit(0 if err == OK and bool(swimmer.floating) and not bool(grazer.floating) else 1)
