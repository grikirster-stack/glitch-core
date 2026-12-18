extends SceneTree
## Кадр «Блестящие нитки» (docs/adr/0010-atelier.md, § 7б; #1340): котик с сердечком в шесть
## мгновений. Слева — без ниток; дальше — с рубиновой ниткой через каждые 0,2 с: блик бежит по
## рисунку наискосок, вспыхивают искорки, клетки через одну светлее и темнее (пайетки). Белая
## клетка сердечка не блестит — она серебряной нитки, а куплена только рубиновая.
##
## Заодно проверка числом: в кадре с бликом красный на грудке светлее, чем у котика без ниток, —
## иначе выход с ошибкой.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/shine_threads_shot.gd -- [--out=res://…png]
## Холст проекта — 1280 × 720; в PNG идёт полоса BAND по середине кадра.

const SCALE: float = 10.0
## Полоса кадра, что идёт в PNG: сверху и снизу пусто.
const BAND: Rect2i = Rect2i(0, 140, 1280, 380)
## Мгновения кадров, с: блик проходит рисунок за долю SHINE_SWEEP_SHARE круга SHINE_PERIOD.
const TIMES: Array = [0.1, 0.3, 0.5, 0.7, 0.9]
const RUBY: int = 3

var _out: String = "res://docs/img/shots/shine_threads.png"
var _frames: int = 0
var _canvas: Node2D = null
## Центры котиков на кадре — для замера пикселей.
var _centers: Array = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("shine_threads_shot: headless не рендерит — нужен прогон с окном за экраном")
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


func _draw_strip() -> void:
	var size: Vector2 = root.get_visible_rect().size
	_canvas.draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.09, 0.14))
	var heart: PackedByteArray = Atelier.guide_cells(0)
	var look: int = Profile.DEFAULT_LOOK
	var cats: Array = [[0, 0.5, "без ниток"]]
	for t in TIMES:
		cats.append([Atelier.shine_bit(RUBY), float(t), ("%.1f с" % float(t)).replace(".", ",")])
	var step: float = size.x / float(cats.size())
	var font: Font = ThemeDB.fallback_font
	_centers.clear()
	for k in cats.size():
		var c: Array = cats[k]
		var runs: Array = Atelier.runs(heart, 0, int(c[0]))
		# Поза одна на всех (дыхание на нуле): котики разнятся только блеском.
		var lay: Dictionary = Avatar.layout(look, 1, 0.0, 0.0, 0.0, false, false)
		var center: Vector2 = Vector2(step * (float(k) + 0.5), size.y * 0.5 - 24.0)
		_centers.append(center)
		_canvas.draw_set_transform(center, 0.0, Vector2(SCALE, SCALE))
		Avatar.draw(_canvas, lay, look, {"breath": float(c[1]), "stitch": runs})
		_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var label: String = String(c[2])
		var col: Color = Color(0.75, 0.8, 0.9) if k == 0 else Color(1.0, 0.88, 0.6)
		_canvas.draw_string(font, Vector2(step * float(k), size.y * 0.5 + 140.0), label, HORIZONTAL_ALIGNMENT_CENTER, step, 24, col)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 12:
		return false
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.get_region(BAND).save_png(path)
	print("shine_threads_shot: %s (%d), %d × %d" % [path, err, BAND.size.x, BAND.size.y])
	# Замер: клетка (4, 2) сердечка — красная, на диагонали 6, где в 0,5 с идёт блик. У котика без
	# ниток она просто красная, у котика с бликом — заметно светлее.
	var plain: Color = img.get_pixelv(_cell_pixel(_centers[0], 4, 2))
	var shiny: Color = img.get_pixelv(_cell_pixel(_centers[3], 4, 2))
	print("shine_threads_shot: клетка (4, 2) — без ниток %s (яркость %.3f), с бликом %s (%.3f)" % [
			plain.to_html(false), plain.get_luminance(), shiny.to_html(false), shiny.get_luminance()])
	if shiny.get_luminance() <= plain.get_luminance() + 0.1:
		push_error("shine_threads_shot: блика не видно")
		quit(1)
		return true
	quit(0 if err == OK else 1)
	return true


## Пиксель кадра в середине клетки (x, y) холста грудки у котика с центром center.
func _cell_pixel(center: Vector2, x: int, y: int) -> Vector2i:
	var lay: Dictionary = Avatar.layout(Profile.DEFAULT_LOOK, 1, 0.0, 0.0, 0.0, false, false)
	var r: Rect2 = Atelier.run_rect(lay["torso"], 1, [x, y, 1, 4, 0, 0])
	return Vector2i(center + r.get_center() * SCALE)
