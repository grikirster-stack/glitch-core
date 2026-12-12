extends SceneTree
## Кадр «Нитки света» (docs/light-flower.md, ADR-018 § 4.9, #942): ночь, пять котиков в ряд.
## Слева направо: герой игрока с красной ниткой (сердечко горит, белая клетка — нет); его
## близнец без ниток (рисунок потемнел вместе с котиком); котик с жёлтой ниткой (звезда); с
## голубой (рыбка); с радужной — весь рисунок переливается.
##
## Заодно проверка глазами и числом: Godot рисует цвет ярче единицы, а ночь (CanvasModulate)
## умножает его обратно — клетка нитки выходит в своём цвете. Скрипт сам меряет пиксель
## светящейся клетки и такой же клетки без нитки и выходит с ошибкой, если они не различаются.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/light_threads_shot.gd \
##     -- --seed=31337 [--day] [--out=res://…png]
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 30.0
const ZOOM: float = 4.0
## Котики стоят через столько клеток.
const STEP: int = 3

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/light_threads.png"
var _day: bool = false
var _t: float = 0.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--day":
			_day = true
	if DisplayServer.get_name() == "headless":
		print("light_threads_shot: headless не рендерит — нужен прогон с окном за экраном")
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
	_t += delta
	if _elapsed > HARD_LIMIT:
		push_error("light_threads_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _bits(kinds: Array) -> int:
	var mask: int = 0
	for k in kinds:
		mask |= Atelier.light_bit(int(k))
	return mask


## Котик-манекен в мире: тот же Avatar.draw, что у героя, с рисунком cells и нитками light.
func _cat(at: Vector2, look: int, cells: PackedByteArray, light: int, game: Node, sky: GDScript) -> Node2D:
	var cat: Node2D = Node2D.new()
	cat.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	cat.z_index = 5
	cat.global_position = at
	var runs: Array = Atelier.runs(cells, light)
	cat.draw.connect(func() -> void:
		var lay: Dictionary = Avatar.layout(look, 1, 0.0, _t, 0.0, false, false)
		Avatar.draw(cat, lay, look, {"breath": _t, "stitch": runs, "amb": sky.ambient(float(game.call("daylight")))}))
	current_scene.add_child(cat)
	return cat


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var sky: GDScript = load("res://scripts/ui/sky_backdrop.gd")
	game.set("time_of_day", 0.30 if _day else 0.88)
	game.set("game_time", 40.0)
	await _frames(8)
	# Полоса травы на лугу за лагерем, по другую сторону от Мурграда: в кадре — луг и небо.
	var surface = world.get("surface")
	var village: Vector2i = world.get("village_cell")
	var side: int = -1 if village.x > int(world.beacon_cell.x) else 1
	var x0: int = int(world.beacon_cell.x) + side * 70 - (20 if side < 0 else 0)
	var top: int = int(world.get("H"))
	for x in range(x0 - 10, x0 + 30):
		top = mini(top, int(surface[x]))
	for x in range(x0 - 10, x0 + 30):
		for y in range(0, top):
			if world.in_bounds(x, y):
				world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, top, IDs.T.GRASS)
		for y in range(top + 1, int(surface[x]) + 1):
			world.set_tile(x, y, IDs.T.DIRT)
	for p in world.get("plants"):
		if is_instance_valid(p) and absf((p as Node2D).global_position.x - float((x0 + 10) * 16)) < 24.0 * 16.0:
			(p as Node2D).visible = false
	var origin: Vector2i = Vector2i(x0 + 2, top - 1)
	world.reveal_around(origin + Vector2i(6, 0), 24)
	# Нашивки — схемы ателье: сердечко (красный и белый), звезда (жёлтый), рыбка (голубой и
	# чёрный), цветок (розовый, жёлтый, зелёный), радуга.
	var heart: PackedByteArray = Atelier.guide_cells(0)
	var feet: Vector2 = Vector2(8.0, 16.0 - Avatar.SIZE.y * 0.5)
	var player: Node2D = current_scene.get("player")
	if player == null:
		push_error("light_threads_shot: героя нет")
		quit(1)
		return
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	player.global_position = world.cell_to_world(origin) + Vector2(0.0, -3.0)
	player.set("facing", 1)
	player.set("threads", _bits([1]))
	player.call("set_chest", heart, _bits([1]))
	var inv: Object = player.get("inv")
	for k in int(inv.get("hotbar_size")):
		if inv.slots[k].is_empty():
			inv.set("selected", k)
			break
	player.set("test_input", {"keys": {}, "mouse": Vector2(-4000.0, -4000.0), "mouse_buttons": {}})
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var spots: Array = []
	var row: Array = [
		[heart, 0],                              # без ниток: рисунок темнеет вместе с котиком
		[Atelier.guide_cells(1), _bits([3])],    # жёлтая: звезда
		[Atelier.guide_cells(3), _bits([6])],    # голубая: рыбка
		[Atelier.guide_cells(5), _bits([8])],    # радужная: радуга переливается
	]
	for k in row.size():
		var cell: Vector2i = origin + Vector2i((k + 1) * STEP, 0)
		var at: Vector2 = Vector2(float(cell.x * 16), float(cell.y * 16)) + feet
		spots.append(at)
		# Сосед без ниток — близнец героя: тот же котик и то же сердечко, разница только в нитке.
		# Остальные — разные котики, все с рюкзачком: ремень сумки лёг бы поперёк рисунка.
		_cat(at, Profile.DEFAULT_LOOK if k == 0 else Avatar.random_cat_look(rng) & 0x0FFF, row[k][0], int(row[k][1]), game, sky)
	var vz = player.get("view_zoom")
	if vz != null:
		vz.call("skip_intro")
		vz.set("target", ZOOM)
		vz.set("current", ZOOM)
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(ZOOM, ZOOM)
		cam.global_position = world.cell_to_world(origin + Vector2i(6, 0)) + Vector2(8.0, -20.0)
		cam.reset_smoothing()
	for c in current_scene.get_children():
		var sc = c.get_script()
		if sc != null and String(sc.resource_path).ends_with("fog_layer.gd"):
			c.visible = false
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(40)
	var img: Image = root.get_texture().get_image()
	# Замер: клетка (2, 1) сердечка — красная. У героя (красная нитка) она в своём цвете, у
	# соседа без ниток — затемнена ночью. Центр кадра — центр камеры.
	var center: Vector2 = cam.get_screen_center_position() if cam != null else Vector2.ZERO
	var half: Vector2 = Vector2(img.get_width(), img.get_height()) * 0.5
	var lay: Dictionary = Avatar.layout(Profile.DEFAULT_LOOK, 1, 0.0, 0.0, 0.0, false, false)
	var cell_rect: Rect2 = Atelier.run_rect(lay["torso"], 1, [2, 2, 1, 4])
	var lit_at: Vector2 = (player.global_position + cell_rect.get_center() - center) * ZOOM + half
	var dark_at: Vector2 = (Vector2(spots[0]) + cell_rect.get_center() - center) * ZOOM + half
	var lit: Color = img.get_pixelv(Vector2i(lit_at.round()))
	var dark: Color = img.get_pixelv(Vector2i(dark_at.round()))
	var want: Color = Atelier.PALETTE[4]
	var amb: Color = sky.ambient(float(game.call("daylight")))
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	# В кадр — полоса с котиками: от неба над ушками до травы.
	var ground: int = roundi((float((origin.y + 1) * 16) - center.y) * ZOOM + half.y)
	var y0: int = clampi(ground - int(44.0 * ZOOM), 0, img.get_height() - 8)
	var y1: int = clampi(ground + int(10.0 * ZOOM), y0 + 8, img.get_height())
	var x_left: int = clampi(roundi((player.global_position.x - 26.0 - center.x) * ZOOM + half.x), 0, img.get_width() - 8)
	var x_right: int = clampi(roundi((Vector2(spots[spots.size() - 1]).x + 26.0 - center.x) * ZOOM + half.x), x_left + 8,
			img.get_width())
	var err: int = img.get_region(Rect2i(x_left, y0, x_right - x_left, y1 - y0)).save_png(path)
	print("light_threads_shot: %s (%d); ночь ×(%.2f, %.2f, %.2f); клетка нитки %s, без нитки %s, цвет палитры %s" % [
			path, err, amb.r, amb.g, amb.b, lit.to_html(false), dark.to_html(false), want.to_html(false)])
	# Клетка нитки — в своём цвете (свечение дышит: чуть светлее), без нитки — затемнена, как мир.
	var lit_ok: bool = absf(lit.r - want.r) < 0.08 and lit.g >= want.g - 0.04 and lit.g < want.g + 0.2
	var dark_ok: bool = _day or (absf(dark.r - want.r * amb.r) < 0.06 and dark.r < lit.r - 0.4)
	if not lit_ok or not dark_ok:
		push_error("light_threads_shot: цвета не те — нитка %s, без нитки %s" % [lit.to_html(false), dark.to_html(false)])
	quit(0 if err == OK and lit_ok and dark_ok else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
