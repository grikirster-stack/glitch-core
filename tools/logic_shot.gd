extends SceneTree
## Кадры логики на лучах (docs/logic.md), снятые в нынешних цветах лучей (#1206):
##   --scene=lock  кодовый замок: главный огонёк светит в дверь через две заслонки «ДА», над
##                 каждой — свой огонёк и рычаг (оба включены), за ними цветное стекло, дверь
##                 открыта — docs/img/shots/logic_lock.png;
##   --scene=io    входы и выходы: огонёк → котик на плитке → лампа; огонёк → нажатая кнопка →
##                 пианино; огонёк → датчик «ДЕНЬ» → лампа — полоса 1040×160,
##                 docs/img/shots/logic_io.png.
## --out=путь — снять в другой файл (проверить кадр, не трогая документацию).
##
## Классы с автозагрузками (Beams и машины) в --script не компилируются заранее — цвета луча
## и режимы здесь числами: R = 1, G = 2, B = 4; заслонка «ДА» — 1; датчик «ДЕНЬ» — 0.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/logic_shot.gd -- --scene=lock --seed=31337

const OUTS: Dictionary = {
	"lock": "res://docs/img/shots/logic_lock.png",
	"io": "res://docs/img/shots/logic_io.png",
}
const HARD_LIMIT: float = 40.0
const R: int = 1
const G: int = 2
const B: int = 4
const SHUTTER_YES: int = 1
## Полоса «входов и выходов» — как прежний кадр в docs/logic.md.
const IO_SIZE: Vector2i = Vector2i(1040, 160)

var _elapsed: float = 0.0
var _scene: String = "lock"
var _out: String = ""
var world: Node = null
var game: Node = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			_scene = a.substr(8)
		elif a.begins_with("--out="):
			_out = a.substr(6)
	if not OUTS.has(_scene):
		print("logic_shot: --scene=lock или --scene=io")
		quit(1)
		return
	if _out == "":
		_out = String(OUTS[_scene])
	if DisplayServer.get_name() == "headless":
		print("logic_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("logic_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	game.set("time_of_day", 0.42)
	await _frames(30)   # иконки построек (MachineIcons) пекутся в первые кадры
	var o: Vector2i = Vector2i(world.W / 2 - 60, 12)
	# Небо над схемой открыто до самого верха мира, под ней — ровный грунт (на траве растут
	# кустики и кристаллы — они лезли бы в постройки).
	for x in range(o.x - 30, o.x + 46):
		for y in range(0, o.y + 1):
			world.set_tile(x, y, IDs.T.AIR)
		for y in range(o.y + 1, o.y + 9):
			world.set_tile(x, y, IDs.T.DIRT)
	var look: Vector2i
	var cat: Vector2i
	var zoom: float
	# Герой — в середине кадра: дальше его взгляда мир темнее.
	if _scene == "lock":
		look = o + Vector2i(7, -2)
		cat = o + Vector2i(5, 0)
		zoom = 3.4
		_lock(o)
	else:
		look = o + Vector2i(13, 0)
		cat = o + Vector2i(3, 0)
		zoom = 2.3
		_io(o)
	# Растения мира, стоявшие на прежнем рельефе, кадру не нужны: прячем их в полосе схемы.
	for plant in world.get("plants"):
		if is_instance_valid(plant) and absf((plant as Node2D).global_position.x / 16.0 - float(o.x + 8)) < 40.0:
			(plant as Node2D).visible = false
	world.beams.note_machines()
	# Туман неразведанного: кадр — схема целиком, без чёрного края.
	world.reveal_around(look, 34)
	for k in 40:
		await process_frame
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(cat) + Vector2(0.0, -4.0)
		# Показ двора в начале новой игры держит камеру на общем плане — обрываем его.
		var view_zoom: Node = player.get("view_zoom")
		if view_zoom != null:
			view_zoom.call("skip_intro")
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(zoom, zoom)
			cam.global_position = world.cell_to_world(look)
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	# Круг обзора героя — 16 клеток на поверхности, а схема шире: на кадре круг — на всю
	# схему, и процесс тумана молчит, иначе он каждый кадр возвращает прежний радиус.
	var fog: Node = _fog_node()
	if fog != null and player != null and fog.material is ShaderMaterial:
		fog.set_process(false)
		fog.process_mode = Node.PROCESS_MODE_DISABLED
		var fm: ShaderMaterial = fog.material
		fm.set_shader_parameter("hero", world.cell_to_world(look))
		fm.set_shader_parameter("vis_near", 760.0)
		fm.set_shader_parameter("vis_far", 800.0)
	await _frames(90)   # открытый туман проявляется не сразу
	# Кнопка держит луч две секунды: жмём перед самым кадром, чтобы пианино было на луче.
	var button = world.machines.get(o + Vector2i(12, 0))
	if _scene == "io" and button != null:
		button.press()
	await _frames(20)
	var img: Image = root.get_texture().get_image()
	if _scene == "io":
		var top_left: Vector2i = Vector2i((img.get_width() - IO_SIZE.x) / 2, img.get_height() / 2 - 104)
		img = img.get_region(Rect2i(top_left, IO_SIZE))
	var err: int = _save(img, _out)
	print("logic_shot: %s %s (%d), %dx%d" % [_scene, _out, err, img.get_width(), img.get_height()])
	quit(0 if err == OK else 1)


## Кодовый замок (docs/logic.md, «Готовые схемы»): дверь открывается, только когда включены оба
## рычага. Главный огонёк красный, управление сверху — зелёный и синий огоньки через рычаги в
## бок заслонок; красное стекло перед дверью пропускает свой цвет.
func _lock(o: Vector2i) -> void:
	_put("Ember", o, 0).set_color(R)
	for column in [[3, G], [7, B]]:
		var x: int = int(column[0])
		var shutter = _put("Shutter", o + Vector2i(x, 0), 0)
		if shutter != null:
			shutter.set_mode(SHUTTER_YES)
		_put("Ember", o + Vector2i(x, -4), 1).set_color(int(column[1]))
		var lever = _put("Lever", o + Vector2i(x, -2), 0)
		if lever != null:
			lever.set_on(true)
	var glass = _put("ColorGlass", o + Vector2i(10, 0), 0)
	if glass != null:
		glass.set_filter(R)
	world.set_tile(o.x + 13, o.y, IDs.T.LIGHT_DOOR)
	world.set_tile(o.x + 13, o.y - 1, IDs.T.LIGHT_DOOR)


## Входы и выходы (второй набор): кто-то встал на плитку, нажали кнопку, сейчас день.
func _io(o: Vector2i) -> void:
	_put("Ember", o, 0).set_color(R)
	_put("Plate", o + Vector2i(3, 0), 0)
	_put("SignalLamp", o + Vector2i(6, 0), 0)
	_put("Ember", o + Vector2i(10, 0), 0).set_color(G)
	_put("Button", o + Vector2i(12, 0), 0)
	_put("Piano", o + Vector2i(15, 0), 4)   # нота «СОЛЬ»
	# Пианино луч не держит: камень за ним, чтобы зелёный не тянулся к соседней схеме.
	world.set_tile(o.x + 17, o.y, IDs.T.STONE)
	_put("Ember", o + Vector2i(20, 0), 0).set_color(B)
	_put("Sensor", o + Vector2i(23, 0), 0)   # режим «ДЕНЬ»
	_put("SignalLamp", o + Vector2i(26, 0), 0)


## FogLayer — class_name поверх Node2D: ищем узел по скрипту (как beam_turns_shot.gd).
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
		push_error("logic_shot: %s не встал в %s" % [kind, str(cell)])
		return null
	var m = world.machines[cell]
	m.dir = dir
	m._on_turned()
	if m.has_method("add_coal"):
		m.add_coal(4)
	return m


func _frames(n: int) -> void:
	for i in n:
		await process_frame
