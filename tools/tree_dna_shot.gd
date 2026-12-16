extends SceneTree
## Кадр «Дерево берёт ДНК посадившего» (#950): на полянке — обычная яблоня и деревья, посаженные
## котиками с разными нашивками: листва, цветки и стать — по ДНК; рядом ростки тех же цветов
## и куст. Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/tree_dna_shot.gd -- --seed=31337
##     [--out=res://…png] [--biome=snow] [--zoom=2] [--set=1] [--shift=50]
##     [--by] [--stand=11] [--look=14] [--phone] [--coats]
## --set=1 — другой набор нашивок (проверка глазами: деревья разных котиков разные);
## --biome=snow — ёлочки, --biome=mushroom — гигантские грибы;
## --by — деревья и ростки посажены котиками с никами (#1067): у растения рядом с героем —
## табличка «посадил котик …»; --stand — в какой клетке полянки стоит герой, --look — на
## какую клетку смотрит камера; --phone — подписи мира как на телефоне (в полтора раза крупнее);
## --coats — ген окраса (#955): пять яблонь с одной нашивкой (сердечко), посаженные котиками
## разного окраса — без гена, Снежок, Уголёк, Рыжик, Лаванда: кора — от шерсти.
## --cross — семечко помнит дерево (#955, ADR-019 § 4.6): яблоня-сердечко и яблоня-рыбка, между
## ними три помеси (семечко сердечка посадил котик с рыбкой — у каждой клетки своя помесь); в
## хотбаре — семечко с памятью, со значком в углу ячейки. HUD виден, кадр — целиком.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 40.0
## Ровная полянка под кадр: столько клеток в ширину.
const GLADE: int = 44

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/tree_dna.png"
var _biome: String = ""
var _zoom: float = 2.0
var _set: int = 0
## На сколько клеток дальше от лагеря ставить полянку: ближе стоят руины и норы.
var _shift: int = 50
## Растения подписаны никами посадивших (#1067).
var _by: bool = false
## Клетка полянки, где стоит герой, и клетка, на которую смотрит камера.
var _stand: int = 6
var _look: int = 20
## Подписи мира — как на телефоне.
var _phone: bool = false
## Ген окраса: одна нашивка, разные окрасы посадивших.
var _coats: bool = false
## Помеси: родители и их дети, семечко с памятью в хотбаре.
var _cross: bool = false
## Окрасы посадивших в режиме --coats (номера Avatar.CAT_COATS; −1 — ДНК без гена окраса).
const COATS: Array = [-1, 5, 3, 2, 9]
## Кто сажал: по нику на нашивку.
const NICKS: Array = ["Аня", "Борис", "Вера", "Гоша", "Даша"]


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--biome="):
			_biome = a.substr(8)
		elif a.begins_with("--zoom="):
			_zoom = float(a.substr(7))
		elif a.begins_with("--set="):
			_set = int(a.substr(6))
		elif a.begins_with("--shift="):
			_shift = int(a.substr(8))
		elif a == "--by":
			_by = true
		elif a.begins_with("--stand="):
			_stand = int(a.substr(8))
		elif a.begins_with("--look="):
			_look = int(a.substr(7))
		elif a == "--phone":
			_phone = true
		elif a == "--coats":
			_coats = true
		elif a == "--cross":
			_cross = true
	if DisplayServer.get_name() == "headless":
		print("tree_dna_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("tree_dna_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


## Нашивка по строкам (как схемы ателье): точка — пусто, иначе цифра палитры.
func _patch(rows: Array) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(Atelier.CELLS)
	for y in mini(rows.size(), Atelier.H):
		var row: String = String(rows[y])
		for x in mini(row.length(), Atelier.W):
			var v: int = Atelier.HEX.find(row[x])
			if v > 0:
				out[y * Atelier.W + x] = v
	return out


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
	game.set("game_time", 600.0)
	await _frames(6)
	var x0: int = int(world.beacon_cell.x) + 34 + _shift
	var vc: Vector2i = world.get("village_cell")
	if vc.x >= 0 and vc.x > int(world.beacon_cell.x):
		x0 = int(world.beacon_cell.x) - 34 - GLADE - _shift
	var g: int = int(world.surface[x0 + GLADE / 2])
	for x in range(x0 - 6, x0 + GLADE + 6):
		for y in range(g - 16, g):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, g, IDs.T.GRASS)
		for y in range(g + 1, g + 6):
			if world.get_tile(x, y) == IDs.T.AIR or world.get_tile(x, y) == IDs.T.WATER:
				world.set_tile(x, y, IDs.T.DIRT)
	for p in world.plants:
		var px: int = world.world_to_cell(p.global_position).x
		if px >= x0 - 8 and px <= x0 + GLADE + 8:
			p.alive = false
	# Нашивки котиков: схемы ателье и свои рисунки.
	var patches: Array = [
		Atelier.guide_cells(0),                                   # сердечко: красный и белый
		Atelier.guide_cells(3),                                   # рыбка: голубой и чёрный
		Atelier.guide_cells(1),                                   # звезда: жёлтый
		Atelier.guide_cells(2),                                   # цветок: розовый, жёлтый, зелёный
		_patch(["cc......", "cc......", "cc......", "........", "........", "........", "........"]),   # фиолетовый уголок слева
	]
	if _set == 1:
		patches = [
			Atelier.guide_cells(5),                               # радуга
			Atelier.guide_cells(7),                               # котик: оранжевый
			_patch(["11111111", "11111111", "11111111", "11111111", "11111111", "11111111", "11111111"]),   # белый во весь холст
			_patch(["......99", "......99", "......99", "......99", "......99", "......99", "......99"]),   # бирюзовая полоса справа
			_patch(["2.2.2.2.", ".2.2.2.2", "2.2.2.2.", ".2.2.2.2", "2.2.2.2.", ".2.2.2.2", "2.2.2.2."]),   # чёрная шашечка
		]
	var grow: Dictionary = {"sakura": 240.0, "apple": 200.0, "rubber": 240.0, "spruce": 240.0, "mushroom": 200.0,
			"bush": 90.0, "palm": 260.0}
	var kinds: Array = ["apple", "sakura", "apple", "rubber", "sakura"]
	if _biome == "snow":
		kinds = ["spruce", "spruce", "spruce", "spruce", "spruce"]
	elif _biome == "mushroom":
		kinds = ["mushroom", "mushroom", "mushroom", "mushroom", "mushroom"]
	if _coats:
		kinds = ["apple", "apple", "apple", "apple", "apple"]
		patches = [patches[0], patches[0], patches[0], patches[0], patches[0]]
	var made: Array = []
	# Слева — обычное дерево, для сравнения.
	made.append(world.add_planted(String(kinds[0]), x0 + 3, g, -2.0, 0))
	if _cross:
		# Родители по краям, помеси между ними: семечко сердечка посадил котик с рыбкой.
		var mom: int = Dna.from_patch(patches[0])
		var dad: int = Dna.from_patch(patches[1])
		made.append(world.add_planted("apple", x0 + 9, g, -2.0, mom))
		for k in 3:
			var x: int = x0 + 15 + k * 6
			made.append(world.add_planted("apple", x, g, -2.0, Dna.cross(mom, dad, hash([x, g - 1]))))
		made.append(world.add_planted("apple", x0 + 33, g, -2.0, dad))
	for k in (0 if _cross else kinds.size()):
		var dna: int = Dna.from_patch(patches[k])
		if _coats:
			dna = Dna.with_coat(dna, int(COATS[k]))
		made.append(world.add_planted(String(kinds[k]), x0 + 9 + k * 6, g, -2.0, dna, _nick(k)))
	# Между деревьями и справа — ростки двух котиков (треть и две трети роста) и куст.
	var d0: int = Dna.from_patch(patches[0])
	var d1: int = Dna.from_patch(patches[1])
	var young: Array = [] if _cross else [
		world.add_planted("apple", x0 + 12, g, float(game.game_time) - 0.3 * float(grow["apple"]), d0, _nick(0)),
		world.add_planted("sakura", x0 + 18, g, float(game.game_time) - 0.7 * float(grow["sakura"]), d1, _nick(1)),
	]
	var bush = world.add_planted("bush", x0 + 39 if _cross else x0 + 37, g, -2.0, d0, _nick(0))
	game._ensure_flora()
	for p in made:
		game.flora[p.index] = int(p.call("info", String(p.kind))["max"])
	game.flora[bush.index] = 3
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(Vector2i(x0 + _stand, g - 1))
		player.set("facing", 1)
		player.set("look", Profile.DEFAULT_LOOK)
		player.call("set_chest", patches[0])
		# Лапа пустая, курсор — за кадром: рамки прицела в кадре нет.
		var inv: Object = player.get("inv")
		if _cross:
			# В хотбаре — семечко сердечка с памятью и обычное семечко яблони рядом.
			var stack_script: Script = load("res://scripts/core/item_stack.gd")
			inv.slots[2] = stack_script.new(int(IDs.I.SEED_APPLE), 3, Dna.from_patch(patches[0]))
			inv.slots[3] = stack_script.new(int(IDs.I.SEED_APPLE), 5)
		for k in int(inv.get("hotbar_size")):
			if inv.slots[k].is_empty():
				inv.set("selected", k)
				break
		player.set("test_input", {"keys": {}, "mouse": Vector2(-4000.0, -4000.0), "mouse_buttons": {}})
		world.reveal_around(Vector2i(x0 + GLADE / 2, g), 60)
		var cam: Camera2D = player.get("camera")
		if cam != null:
			# Показ двора в начале игры сам ведёт зум — обрываем; зум кадра в профиль не пишем
			# (ViewZoom.zoom_to записал бы).
			var vz: Node = player.get("view_zoom")
			vz.call("skip_intro")
			vz.set("target", _zoom)
			vz.set("current", _zoom)
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(_zoom, _zoom)
			cam.global_position = world.cell_to_world(Vector2i(x0 + _look, g - 7))
			cam.reset_smoothing()
	# Туман войны затемняет всё дальше обзора героя: в кадре полянка целиком на свету.
	for c in current_scene.get_children():
		var sc = c.get_script()
		if sc != null and String(sc.resource_path).ends_with("fog_layer.gd"):
			c.visible = false
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = _cross   # помеси: в кадре и хотбар — семечко со значком памяти
		hud.set("notes", [])
	if _phone and ui != null:
		ui.set("touch_on", true)
	await _frames(120)
	var img: Image = root.get_texture().get_image()
	# В кадр — полоса полянки: от макушек деревьев до травы (землю под ней не показываем).
	var cam2: Camera2D = player.get("camera") if player != null else null
	if cam2 != null and not _cross:
		var ground: int = roundi((float(g * 16) - cam2.get_screen_center_position().y) * _zoom + float(img.get_height()) * 0.5)
		var y0: int = clampi(ground - int(125.0 * _zoom), 0, img.get_height() - 8)
		var y1: int = clampi(ground + int(12.0 * _zoom), y0 + 8, img.get_height())
		img = img.get_region(Rect2i(0, y0, img.get_width(), y1 - y0))
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	var codes: PackedStringArray = PackedStringArray()
	for p in made:
		codes.append("%s:%d" % [String(p.kind), int(p.dna)])
	print("tree_dna_shot: %s (%d) %dx%d; деревья %s; ростков %d" % [path, err, img.get_width(), img.get_height(),
			", ".join(codes), young.size()])
	quit(0 if err == OK else 1)


## Ник посадившего дерево с нашивкой k ("" — подписи не просили).
func _nick(k: int) -> String:
	return String(NICKS[k % NICKS.size()]) if _by else ""


func _frames(n: int) -> void:
	for i in n:
		await process_frame
