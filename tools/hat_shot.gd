extends SceneTree
## Кадр «Шапка ателье» (docs/adr/0010-atelier.md, А4, § 7д): котики в шапках из схем — корона, бантик,
## колпак, цветочек, — и котик Снега, у которого своя шапка вместо ушанки края (ушки видны). Под
## каждым — подпись. Котик с короной смотрит вправо, с цветочком — влево: шапка поворачивается с ним.
##
## Заодно проверка числом: в середине клетки короны — её жёлтый, а у котика Снега там, где была бы
## ушанка, — цвет шапки, а не мех; иначе выход с ошибкой.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/hat_shot.gd -- [--out=res://…png]
## Холст проекта — 1280 × 720; в PNG идёт полоса BAND по середине кадра.

const SCALE: float = 10.0
const BAND: Rect2i = Rect2i(0, 120, 1280, 420)

var _out: String = "res://docs/img/shots/atelier_hat.png"
var _frames: int = 0
var _canvas: Node2D = null
## Центры котиков на кадре и куда они смотрят — для замера пикселей.
var _centers: Array = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("hat_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	# Подсказки и плашки автозагрузок (UI) в кадре не нужны.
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
	_canvas.draw.connect(_draw_strip)
	root.add_child(_canvas)


## Котики кадра: [схема шапки, куда смотрит, одёжка края, подпись].
func _cats() -> Array:
	var snow: Dictionary = {"hat": "ushanka", "paws": "mittens", "feet": "valenki"}
	return [[0, 1, {}, Atelier.HAT_GUIDES[0]["name"]], [1, 1, {}, Atelier.HAT_GUIDES[1]["name"]],
			[2, 1, {}, Atelier.HAT_GUIDES[2]["name"]], [3, -1, {}, Atelier.HAT_GUIDES[3]["name"]],
			[0, 1, snow, "Снег: вместо ушанки"]]


func _draw_strip() -> void:
	var size: Vector2 = root.get_visible_rect().size
	_canvas.draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.09, 0.14))
	var look: int = Profile.DEFAULT_LOOK
	var cats: Array = _cats()
	var step: float = size.x / float(cats.size())
	var font: Font = ThemeDB.fallback_font
	_centers.clear()
	for k in cats.size():
		var c: Array = cats[k]
		var f: int = int(c[1])
		var runs: Array = Atelier.hat_runs(Atelier.hat_guide_cells(int(c[0])))
		var lay: Dictionary = Avatar.layout(look, f, 0.0, 0.0, 0.0, false, false)
		var center: Vector2 = Vector2(step * (float(k) + 0.5), size.y * 0.5 - 10.0)
		_centers.append([center, f])
		_canvas.draw_set_transform(center, 0.0, Vector2(SCALE, SCALE))
		Avatar.draw(_canvas, lay, look, {"breath": 0.0, "hat_stitch": runs, "outfit": c[2]})
		_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_canvas.draw_string(font, Vector2(step * float(k), size.y * 0.5 + 160.0), String(c[3]), HORIZONTAL_ALIGNMENT_CENTER,
				step, 22, Color(1.0, 0.88, 0.6))


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 12:
		return false
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.get_region(BAND).save_png(path)
	print("hat_shot: %s (%d), %d × %d" % [path, err, BAND.size.x, BAND.size.y])
	# Замер: клетка (3, 2) короны — жёлтая. У первого котика и у котика Снега она жёлтая: своя шапка
	# нарисована, а ушанка края — нет (её мех на этом месте был бы коричневым).
	var gold: Color = Atelier.PALETTE[6]
	var plain: Color = img.get_pixelv(_hat_pixel(_centers[0], 3, 2))
	var snow: Color = img.get_pixelv(_hat_pixel(_centers[4], 3, 2))
	print("hat_shot: клетка (3, 2) короны — %s, у котика Снега %s, жёлтый палитры %s" % [
			plain.to_html(false), snow.to_html(false), gold.to_html(false)])
	if not _near(plain, gold) or not _near(snow, gold):
		push_error("hat_shot: шапка не там или под ушанкой")
		quit(1)
		return true
	quit(0 if err == OK else 1)
	return true


func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.04 and absf(a.g - b.g) < 0.04 and absf(a.b - b.b) < 0.04


## Пиксель кадра в середине клетки (x, y) холста шапки у котика c = [центр, куда смотрит].
func _hat_pixel(c: Array, x: int, y: int) -> Vector2i:
	var f: int = int(c[1])
	var lay: Dictionary = Avatar.layout(Profile.DEFAULT_LOOK, f, 0.0, 0.0, 0.0, false, false)
	var hy: float = (lay["helmet"] as Rect2).position.y
	var r: Rect2 = Atelier.hat_rects(hy, f, [[x, y, 1, 6, 0, 0]])[0]
	return Vector2i((c[0] as Vector2) + r.get_center() * SCALE)
