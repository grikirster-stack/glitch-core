extends SceneTree
## Кадры нейрона (docs/logic.md, пакет 4): «умная дверь» (огонёк → плитка → нейрон →
## дверь, сверху — огонёк и датчик «ВРАГ») и «исключающее ИЛИ» в два слоя (рычаги A и B,
## нейроны N1, N2 и N3, лампа) — docs/img/shots/neuron.png; окно нейрона —
## docs/img/shots/neuron_panel.png.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/neuron_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/neuron.png"
const OUT_PANEL: String = "res://docs/img/shots/neuron_panel.png"
const OUT_ICON: String = "res://docs/img/items/neuron.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var world: Node = null
var game: Node = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("neuron_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("neuron_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	game.set("time_of_day", 0.42)
	game.set("scenario_mode", true)
	await _frames(30)
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "FogLayer":
			n.visible = false   # иконки построек (MachineIcons) пекутся в первые кадры
	var o: Vector2i = Vector2i(world.W / 2 - 60, 14)
	for x in range(o.x - 3, o.x + 24):
		for y in range(o.y - 12, o.y + 3):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, o.y + 1, IDs.T.STONE)
		world.set_tile(x, o.y + 2, IDs.T.STONE)
	# 1. Умная дверь: огонёк → плитка → нейрон → дверь; сверху огонёк → датчик «ВРАГ».
	_put("Ember", o, 0)
	_put("Plate", o + Vector2i(2, 0), 0)
	var door_n = _put("Neuron", o + Vector2i(4, 0), 0)
	var top = _put("Ember", o + Vector2i(4, -2), 1)
	top.set_color(2)
	_put("Sensor", o + Vector2i(4, -1), 2)
	world.set_tile(o.x + 6, o.y, IDs.T.LIGHT_DOOR)
	world.set_tile(o.x + 6, o.y - 1, IDs.T.LIGHT_DOOR)
	door_n.set_weight(2, 1)
	door_n.set_weight(3, -1)
	door_n.set_threshold(1)
	door_n.lessons = 7
	door_n.mistakes = 4
	# 2. Исключающее ИЛИ в два слоя (как в сценарии neuron): угол p — левый верхний.
	var p: Vector2i = o + Vector2i(10, -9)
	for e in [[Vector2i(1, 6), 0, 1], [Vector2i(2, 8), 3, 1], [Vector2i(6, 0), 1, 4], [Vector2i(8, 2), 2, 4]]:
		_put("Ember", p + e[0], e[1]).set_color(e[2])
	var la = _put("Lever", p + Vector2i(2, 6), 0)
	_put("Lever", p + Vector2i(6, 2), 0)
	var n1 = _put("Neuron", p + Vector2i(6, 6), 1)
	var n2 = _put("Neuron", p + Vector2i(2, 2), 2)
	_put("Mirror", p + Vector2i(0, 2), 0)
	_put("Mirror", p + Vector2i(0, 9), 1)
	var n3 = _put("Neuron", p + Vector2i(6, 9), 0)
	_put("SignalLamp", p + Vector2i(8, 9), 0)
	n1.set_weight(2, 1)
	n1.set_weight(3, -1)
	n2.set_weight(0, 1)
	n2.set_weight(1, -1)
	n3.set_weight(2, 1)
	n3.set_weight(3, 1)
	la.set_on(true)
	world.beams.note_machines()
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(o + Vector2i(2, 0)) + Vector2(0.0, -4.0)
	for k in 60:
		await process_frame
	if player != null:
		player.global_position = world.cell_to_world(o + Vector2i(2, 0)) + Vector2(0.0, -4.0)
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(2.7, 2.7)
			cam.global_position = world.cell_to_world(o + Vector2i(10, -4))
			cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	await _frames(40)
	var e1: int = _save(OUT)
	# Окно нейрона двери: котик стоит на плитке — вход слева горит.
	if hud != null:
		hud.visible = true
	var e2: int = FAILED
	if ui != null:
		ui.call("open_neuron", door_n)
		await _frames(8)
		e2 = _save(OUT_PANEL)
	# Иконка предмета для docs/logic.md — снимок постройки (MachineIcons), ×6 без сглаживания.
	var tex: Texture2D = root.get_node("DB").call("item_texture", IDs.I.NEURON)
	if tex != null:
		var icon: Image = tex.get_image()
		icon.resize(icon.get_width() * 6, icon.get_height() * 6, Image.INTERPOLATE_NEAREST)
		icon.save_png(ProjectSettings.globalize_path(OUT_ICON))
	print("neuron_shot: %s (%d), %s (%d); дверь %s, N3 %s" % [OUT, e1, OUT_PANEL, e2, str(door_n.firing),
			str(n3.firing)])
	quit(0 if e1 == OK and e2 == OK else 1)


func _save(out: String) -> int:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _put(kind: String, cell: Vector2i, dir: int):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine(kind, cell):
		push_error("neuron_shot: %s не встал в %s" % [kind, str(cell)])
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
