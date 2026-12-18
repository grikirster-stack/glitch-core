extends SceneTree
## Кадр «Наряд работникам» (docs/adr/0010-atelier.md, § 7в; #1350): работники хозяйства в ряд.
## Слева — в простом фартуке; дальше — с вышивкой нарядов хозяина: сердечко, звезда, котик,
## радуга. Последний повернулся влево — вышивка зеркалится вместе с ним. Фартуки разных цветов —
## по именам работников, как в игре: кайма и пояс остаются цветом фартука.
##
## Заодно проверка числом: в середине полотнища у работника с сердечком пиксель красный, у
## работника в простом фартуке — цвета фартука; иначе выход с ошибкой.
##
## Workers и NinjaCat смотрят на автозагрузки: в режиме --script они грузятся через load(), а не по имени.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/crew_shot.gd -- [--out=res://…png]

const SCALE: float = 10.0
const BAND: Rect2i = Rect2i(0, 130, 1280, 400)
## Кадров до выхода с ошибкой, если что-то не нарисовалось.
const MAX_FRAMES: int = 240

var _out: String = "res://docs/img/shots/crew_outfit.png"
var _frames: int = 0
var _canvas: Node2D = null
var _centers: Array = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("crew_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	for child in root.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = false
		elif child is CanvasItem:
			(child as CanvasItem).visible = false
		for sub in child.get_children():
			if sub is CanvasLayer:
				(sub as CanvasLayer).visible = false
	_canvas = Node2D.new()
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_canvas.draw.connect(_draw_row)
	root.add_child(_canvas)


func _draw_row() -> void:
	var workers: GDScript = load("res://scripts/world/workers.gd")
	var ninja: GDScript = load("res://scripts/entities/ninja_cat.gd")
	var size: Vector2 = root.get_visible_rect().size
	_canvas.draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.09, 0.14))
	# [номер имени (цвет фартука), схема ателье (−1 — без наряда), куда смотрит, подпись]
	var row: Array = [[0, -1, 1, "простой фартук"], [1, 0, 1, "сердечко"], [2, 1, 1, "звезда"],
			[3, 7, 1, "котик"], [4, 5, -1, "радуга, влево"]]
	var step: float = size.x / float(row.size())
	var font: Font = ThemeDB.fallback_font
	_centers.clear()
	for k in row.size():
		var w: Array = row[k]
		var crew: Array = Atelier.runs(Atelier.guide_cells(int(w[1]))) if int(w[1]) >= 0 else []
		var lay: Dictionary = Avatar.layout(workers.look(), int(w[2]), 0.0, 0.0, 0.0, false, false)
		var center: Vector2 = Vector2(step * (float(k) + 0.5), size.y * 0.5 - 30.0)
		_centers.append(center)
		_canvas.draw_set_transform(center, 0.0, Vector2(SCALE, SCALE))
		workers.draw_cat(_canvas, lay, int(w[0]), 0.0, 0.0, crew)
		ninja.draw_band(_canvas, lay, ninja.BAND, 0.0)
		_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_canvas.draw_string(font, Vector2(step * float(k), size.y * 0.5 + 150.0), String(w[3]), HORIZONTAL_ALIGNMENT_CENTER,
				step, 24, Color(0.8, 0.85, 0.95) if k == 0 else Color(1.0, 0.88, 0.6))


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames > MAX_FRAMES:
		push_error("crew_shot: кадр не нарисовался")
		quit(2)
		return true
	if _frames < 12 or _centers.size() < 2:
		return false
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.get_region(BAND).save_png(path)
	print("crew_shot: %s (%d)" % [path, err])
	# Середина полотнища фартука: клетка (4, 4) холста — у сердечка она красная.
	var plain: Color = img.get_pixelv(_cell_pixel(_centers[0], 4, 4))
	var heart: Color = img.get_pixelv(_cell_pixel(_centers[1], 4, 4))
	print("crew_shot: клетка (4, 4) — простой фартук %s, с сердечком %s" % [plain.to_html(false), heart.to_html(false)])
	if not (heart.is_equal_approx(Atelier.PALETTE[4]) or heart.r > heart.g + 0.3) or plain.is_equal_approx(heart):
		push_error("crew_shot: вышивки на фартуке не видно")
		quit(1)
		return true
	quit(0 if err == OK else 1)
	return true


func _cell_pixel(center: Vector2, x: int, y: int) -> Vector2i:
	var workers: GDScript = load("res://scripts/world/workers.gd")
	var lay: Dictionary = Avatar.layout(workers.look(), 1, 0.0, 0.0, 0.0, false, false)
	var r: Rect2 = Atelier.run_rect(lay["torso"], 1, [x, y, 1, 4, 0, 0])
	return Vector2i(center + r.get_center() * SCALE)
