extends SceneTree
## Кадры «Показ в Мурграде» (docs/adr/0010-atelier.md, § 7г; #1361).
##   без флагов — герой в наряде (сердечко) у Бабушки Мурлыки: она хвалит наряд облачком, в ленте —
##   «Спасибо за показ!» (`docs/img/shots/fashion_show.png`); заодно проверка: «спасибо» в профиле
##   прибавилось, облачко — похвала жителя, иначе код возврата 1;
##   --guides — восемь нарядов мира, схема каждого края с подписью (`docs/img/shots/world_guides.png`).
## Профиль у прогона свой (TestEnv). Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/show_shot.gd -- [--guides] [--out=…]
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами, а
## FashionShow и VillageCat — через load().

const HARD_LIMIT: float = 40.0
const ZOOM: float = 4.0

var _elapsed: float = 0.0
var _out: String = ""
var _guides: bool = false
var _canvas: Node2D = null
var _drawn: bool = false
var _frames_n: int = 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--guides":
			_guides = true
	if _out == "":
		_out = "res://docs/img/shots/%s.png" % ("world_guides" if _guides else "fashion_show")
	if DisplayServer.get_name() == "headless":
		print("show_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	if _guides:
		for child in root.get_children():
			if child is CanvasLayer:
				(child as CanvasLayer).visible = false
			elif child is CanvasItem:
				(child as CanvasItem).visible = false
			for sub in child.get_children():
				if sub is CanvasLayer:
					(sub as CanvasLayer).visible = false
		_canvas = Node2D.new()
		_canvas.draw.connect(_draw_guides)
		root.add_child(_canvas)
		return
	_boot.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("show_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	if _guides:
		_frames_n += 1
		if _frames_n == 12:
			_save(root.get_texture().get_image(), Rect2i(0, 120, 1280, 480))
			quit(0)
			return true
	return false


func _save(img: Image, band: Rect2i) -> int:
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.get_region(band).save_png(path)
	print("show_shot: %s (%d)" % [path, err])
	return err


## Восемь нарядов мира в ряд по четыре: холст 8 × 7 крупно, под ним — край и имя схемы.
func _draw_guides() -> void:
	var size: Vector2 = root.get_visible_rect().size
	_canvas.draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.09, 0.14))
	var font: Font = ThemeDB.fallback_font
	var biomes: Array = Atelier.WORLD_GUIDES.keys()
	var cell: float = 18.0
	var cols: int = 4
	var step: Vector2 = Vector2(size.x / float(cols), 220.0)
	for k in biomes.size():
		var g: Dictionary = Atelier.WORLD_GUIDES[biomes[k]]
		var cells: PackedByteArray = Atelier.cells_of_guide(g)
		var col: int = k % cols
		var row: int = k / cols
		var o: Vector2 = Vector2(step.x * (float(col) + 0.5) - cell * 4.0, 150.0 + step.y * float(row))
		_canvas.draw_rect(Rect2(o - Vector2(4, 4), Vector2(cell * 8.0 + 8.0, cell * 7.0 + 8.0)), Color(0.2, 0.24, 0.32))
		_canvas.draw_rect(Rect2(o, Vector2(cell * 8.0, cell * 7.0)), Color(0.13, 0.15, 0.2))
		for i in Atelier.CELLS:
			var v: int = int(cells[i])
			if v != 0:
				_canvas.draw_rect(Rect2(o + Vector2(float(i % Atelier.W), float(i / Atelier.W)) * cell, Vector2(cell, cell)),
						Atelier.PALETTE[v])
		var label: String = "%s · %s" % [String(biomes[k]), String(g["name"])]
		_canvas.draw_string(font, Vector2(step.x * float(col), o.y + cell * 7.0 + 34.0), label, HORIZONTAL_ALIGNMENT_CENTER,
				step.x, 20, Color(1.0, 0.88, 0.6))


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.32)
	await _frames(10)
	var show: GDScript = load("res://scripts/core/fashion_show.gd")
	show.call("reset")
	var thanks0: int = int(show.call("thanks"))
	var npcs: Array = world.get("village_npcs")
	var player: Node2D = current_scene.get("player")
	if npcs.is_empty() or player == null:
		push_error("show_shot: нет Мурграда или героя")
		quit(1)
		return
	var granny: Node2D = npcs[0]
	player.set("invuln", 1.0e9)
	player.set("look", Profile.DEFAULT_LOOK)
	player.call("set_chest", Atelier.guide_cells(0))
	player.set("facing", -1)
	player.set("test_input", {"keys": {}, "mouse": Vector2(-4000.0, -4000.0), "mouse_buttons": {}})
	player.global_position = granny.global_position + Vector2(16.0, 0.0)
	var vz = player.get("view_zoom")
	if vz != null:
		vz.call("skip_intro")
		vz.set("target", ZOOM)
		vz.set("current", ZOOM)
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(ZOOM, ZOOM)
		cam.global_position = granny.global_position + Vector2(8.0, -30.0)
		cam.reset_smoothing()
	# Подсказки HUD (управление, обучение) закрыли бы облачко: в кадре — мир.
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	await _frames(70)
	var img: Image = root.get_texture().get_image()
	var said: String = String(granny.get("say_text"))
	var thanks: int = int(show.call("thanks"))
	var err: int = _save(img, Rect2i(0, 0, img.get_width(), img.get_height()))
	print("show_shot: облачко «%s», спасибо %d → %d" % [said, thanks0, thanks])
	if said == "" or thanks != thanks0 + 1:
		push_error("show_shot: житель наряд не заметил")
		quit(1)
		return
	quit(0 if err == OK else 1)
