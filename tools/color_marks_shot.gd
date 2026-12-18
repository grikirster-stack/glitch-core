extends SceneTree
## Кадры знаков цвета (docs/adr/0030-color-marks.md, ColorMarks):
##   --scene=rows    семь лучей рядами: коллектор → цветное стекло → луч; основы, смеси и белый —
##                   docs/img/shots/color_marks.png;
##   --scene=plaque  плашка «НОВЫЙ ЦВЕТ: ЖЁЛТЫЙ» со знаком в квадрате — полоса 680×140,
##                   docs/img/shots/color_marks_plaque.png;
##   --scene=lamps   те же семь рядов, но луч каждого бьёт в цветную лампу, а выше — включённая
##                   жёлтым защёлка светит в лампу: знаки на лампах и в окошке защёлки (#1399) —
##                   docs/img/shots/color_marks_lamps.png.
## --night — ночью: коллектор молчит, поэтому три ряда горелок (уголь, медь, кристалл) — штрих
## бусины светится, как линия луча, docs/img/shots/color_marks_night.png; --out=путь — снять в
## другой файл. Профиль игрока не трогаем: знаки включаются в процессе (ColorMarks.set_on).
##
## Классы с автозагрузками (Beams, ColorMarks, машины) в --script не компилируются заранее —
## цвета луча здесь числами: R = 1, G = 2, B = 4, смеси — их ИЛИ.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/color_marks_shot.gd -- --scene=rows --seed=31337

const OUTS: Dictionary = {
	"rows": "res://docs/img/shots/color_marks.png",
	"plaque": "res://docs/img/shots/color_marks_plaque.png",
	"lamps": "res://docs/img/shots/color_marks_lamps.png",
}
## Сцена lamps: лампа — в стольких клетках правее коллектора ряда.
const LAMP_AT: int = 7
const NIGHT_OUT: String = "res://docs/img/shots/color_marks_night.png"
const HARD_LIMIT: float = 90.0
## Ряды сверху вниз: основы, смеси, белый (маски Beams).
const ROWS: Array[int] = [1, 2, 4, 3, 5, 6, 7]
const WHITE: int = 7
const PLAQUE_SIZE: Vector2i = Vector2i(680, 140)

var _elapsed: float = 0.0
var _scene: String = "rows"
var _out: String = ""
var _night: bool = false
var world: Node = null
var game: Node = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			_scene = a.substr(8)
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--night":
			_night = true
	if not OUTS.has(_scene):
		print("color_marks_shot: --scene=rows, --scene=plaque или --scene=lamps")
		quit(1)
		return
	if _out == "":
		_out = NIGHT_OUT if _night else String(OUTS[_scene])
	if DisplayServer.get_name() == "headless":
		print("color_marks_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("color_marks_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	load("res://scripts/ui/color_marks.gd").set_on(true)
	game.set("time_of_day", 0.42)
	await _frames(30)
	var o: Vector2i = Vector2i(world.W / 2 - 60, 16)
	# Небо над рядами открыто до верха мира (коллектору нужно небо), под ними — ровный грунт.
	for x in range(o.x - 20, o.x + 50):
		for y in range(0, o.y + 1):
			world.set_tile(x, y, IDs.T.AIR)
		for y in range(o.y + 1, o.y + 9):
			world.set_tile(x, y, IDs.T.DIRT)
	var top: int = o.y - 13
	if _night:
		# Горелка: уголь — красный, медная руда — зелёный, кристалл — синий (Burner.color_of).
		var fuels: Array = [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.CRYSTAL]
		for k in fuels.size():
			var burner = _put("Burner", Vector2i(o.x, top + 4 + 3 * k), 0)
			if burner != null:
				burner.add_fuel(int(fuels[k]), 4)
	else:
		for k in ROWS.size():
			var y: int = top + 2 * k
			var mask: int = ROWS[k]
			_put("Collector", Vector2i(o.x, y), 0)
			if mask != WHITE:
				var glass = _put("ColorGlass", Vector2i(o.x + 1, y), 0)
				if glass != null:
					glass.set_filter(mask)
			if _scene == "lamps":
				_put("SignalLamp", Vector2i(o.x + LAMP_AT, y), 0)
		if _scene == "lamps":
			# Защёлка, включённая жёлтым (красный и зелёный), светит в лампу: знак «+» у обеих.
			var row: int = top - 2   # над красным рядом: под нижним рядом уже грунт
			var latch = _put("Latch", Vector2i(o.x + 1, row), 0)
			_put("SignalLamp", Vector2i(o.x + LAMP_AT, row), 0)
			if latch != null:
				latch.set_state(true, 3, 0)
	for plant in world.get("plants"):
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x / 16.0 - float(o.x + 14)) < 40.0:
			(plant as Node2D).visible = false
	world.beams.note_machines()
	var lamps: bool = _scene == "lamps"
	var look: Vector2i = Vector2i(o.x + (4 if lamps else 14), top + (5 if lamps else 6))
	world.reveal_around(look, 34)
	for k in 40:
		await process_frame
	if _night:
		game.set("time_of_day", 0.95)
	var player: Node2D = current_scene.get("player")
	if player != null:
		# Котик — справа, под концами лучей: слева ряды начинаются с коллекторов и стёкол.
		player.global_position = world.cell_to_world(Vector2i(o.x + 24, o.y)) + Vector2(0.0, -4.0)
		# Лапа пустая: иначе под курсором мыши висит призрак постройки из хотбара (фонарь).
		var inv = player.get("inv")
		if inv != null:
			for i in int(inv.hotbar_size):
				if inv.slots[i].is_empty():
					inv.selected = i
					break
		var view_zoom: Node = player.get("view_zoom")
		if view_zoom != null:
			view_zoom.call("skip_intro")
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(2.8, 2.8) if lamps else Vector2(2.6, 2.6)
			cam.global_position = world.cell_to_world(look)
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("notes", [])
		# Ряды — без HUD и его рамки цели в мире (set_shown прячет и её).
		hud.call("set_shown", _scene == "plaque")
	var fog: Node = _fog_node()
	if fog != null and player != null and fog.material is ShaderMaterial:
		fog.set_process(false)
		fog.process_mode = Node.PROCESS_MODE_DISABLED
		var fm: ShaderMaterial = fog.material
		fm.set_shader_parameter("hero", world.cell_to_world(look))
		fm.set_shader_parameter("vis_near", 760.0)
		fm.set_shader_parameter("vis_far", 800.0)
	await _frames(90)
	if _scene == "plaque" and hud != null:
		# Плашку показываем без записи в профиль (show_discovery пишет «найденные цвета»).
		hud.set("disc_color", 3)
		hud.set("disc_t", 2.0)
		hud.set_process(false)
		hud.queue_redraw()
	await _frames(10)
	var img: Image = root.get_texture().get_image()
	if _scene == "plaque":
		var at: Vector2i = Vector2i((img.get_width() - PLAQUE_SIZE.x) / 2, int(img.get_height() * 0.2) - 24)
		img = img.get_region(Rect2i(at, PLAQUE_SIZE))
	var err: int = _save(img, _out)
	print("color_marks_shot: %s %s (%d), %dx%d" % [_scene, _out, err, img.get_width(), img.get_height()])
	quit(0 if err == OK else 1)


## FogLayer — class_name поверх Node2D: ищем узел по скрипту (как logic_shot.gd).
func _fog_node() -> Node:
	for n in current_scene.get_children():
		var sc: Script = n.get_script()
		if sc != null and str(sc.resource_path).ends_with("fog_layer.gd"):
			return n
	return null


func _save(img: Image, out: String) -> int:
	var path: String = ProjectSettings.globalize_path(out) if out.begins_with("res://") else out
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _put(kind: String, cell: Vector2i, dir: int):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine(kind, cell):
		push_error("color_marks_shot: %s не встал в %s" % [kind, str(cell)])
		return null
	var m = world.machines[cell]
	m.dir = dir
	m._on_turned()
	return m


func _frames(n: int) -> void:
	for i in n:
		await process_frame
