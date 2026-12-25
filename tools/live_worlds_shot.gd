extends SceneTree
## Кадры новых построек четырёх миров созвездия (docs/constellation.md, «Чем заняться в мирах»):
## мир из worlds/<мир>.json, библиотека соседа достроена до конца, в огоньках уголь, HUD спрятан.
## Каждый кадр — «мир|постройка|время суток|масштаб|имя файла». Заодно проверка: каждая постройка
## на месте и все её машины встали; иначе код возврата 1.
## Профиль у прогона свой (TestEnv). Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/live_worlds_shot.gd -- [--out=папка]
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами, а
## WorldPack и KeeperRules — через load().

const HARD_LIMIT: float = 240.0
const DAY: float = 0.3
const NIGHT: float = 0.8
const SEEDS: Dictionary = {"murgrad": 3591017301, "kosmosklon": 31337, "rubber_forest": 1, "clockwork_yard": 2}
const SHOTS: Array = [
	["murgrad", "Навес у порта", NIGHT, 4.0, "live_shelter"],
	["murgrad", "Ёлка с огнями", NIGHT, 3.0, "live_tree"],
	["murgrad", "Баскетбольная площадка", NIGHT, 3.0, "live_basketball"],
	["kosmosklon", "Ледовый каток", NIGHT, 3.0, "live_rink"],
	["rubber_forest", "Прыгучий баскетбол", NIGHT, 3.0, "live_bouncy"],
	["clockwork_yard", "Рисовальная стена", NIGHT, 4.0, "live_wall"],
]

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots"
var _bad: int = 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_dir = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("live_worlds_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("live_worlds_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	await _frames(10)
	var opened: String = ""
	for s in SHOTS:
		if opened != String(s[0]):
			opened = String(s[0])
			await _open(opened)
		await _shot(s)
	quit(0 if _bad == 0 else 1)


## Мир из файла, библиотека соседа построена: блоки и машины — по эталону.
func _open(id: String) -> void:
	var world: Node = root.get_node("World")
	var pack: GDScript = load("res://scripts/world/world_pack.gd")
	if String(pack.call("apply_text", FileAccess.get_file_as_string("res://worlds/%s.json" % id))) != "":
		_fail("файл мира %s не применился" % id)
		return
	var tilemap = world.get("tilemap")
	if tilemap != null:
		tilemap.clear()
	world.set("biome", pack.call("biome"))
	world.call("generate", int(SEEDS[id]))
	await _frames(5)
	var rules: GDScript = load("res://scripts/world/keeper_rules.gd")
	var lib: Array = (pack.call("keeper") as Dictionary).get("library", [])
	for rec in world.get("pack_structures"):
		var cells: Dictionary = rules.call("structure_cells", String(rec["name"]))
		for c in cells:
			if cells[c] is int:
				world.call("set_tile", (c as Vector2i).x, (c as Vector2i).y, int(cells[c]))
		for c in cells:
			if cells[c] is Dictionary and not world.call("pack_machine_put", c, cells[c], true) \
					and not (world.get("machines") as Dictionary).has(c):
				_fail("%s, «%s»: машина на %s не встала" % [id, rec["name"], c])
		for c in cells:
			var m: Node = (world.get("machines") as Dictionary).get(c)
			if m != null and String(m.get("kind")) == "Ember":
				m.call("receive_item", int((load("res://scripts/core/ids.gd") as GDScript).get("I")["COAL"]), 5)
	var post: Node = world.call("keeper_post")
	post.set("lib_n", lib.size())
	post.set("lib_busy", false)
	post.set_process(false)


func _shot(s: Array) -> void:
	var world: Node = root.get_node("World")
	var rect: Rect2i = Rect2i()
	for rec in world.get("pack_structures"):
		if String(rec["name"]) == String(s[1]) and bool(rec["ok"]):
			rect = rec["rect"]
	if rect.size.x == 0:
		_fail("%s: нет постройки «%s»" % [s[0], s[1]])
		return
	root.get_node("Game").set("time_of_day", float(s[2]))
	var player: Node2D = current_scene.get("player")
	player.set("invuln", 1.0e9)
	player.set("test_input", {"keys": {}, "mouse": Vector2(-4000.0, -4000.0), "mouse_buttons": {}})
	player.global_position = world.call("cell_to_world", Vector2i(rect.get_center().x + 2, rect.end.y - 3))
	var vz = player.get("view_zoom")
	if vz != null:
		vz.call("skip_intro")
		vz.set("target", float(s[3]))
		vz.set("current", float(s[3]))
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(float(s[3]), float(s[3]))
		cam.global_position = world.call("cell_to_world", rect.get_center())
		cam.reset_smoothing()
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(150)
	var path: String = ProjectSettings.globalize_path(_dir.path_join(String(s[4]) + ".png"))
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if root.get_texture().get_image().save_png(path) != OK:
		_fail("кадр не записан: %s" % path)
	print("live_worlds_shot: %s — «%s» → %s" % [s[0], s[1], path])


func _fail(text: String) -> void:
	_bad += 1
	push_error("live_worlds_shot: " + text)
