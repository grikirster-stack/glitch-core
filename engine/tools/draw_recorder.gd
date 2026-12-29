extends RefCounted
## Холст-запись: код рисунка из игры зовёт на нём draw_*, а команды и картинки ложатся в файл.
## По нему рисунок сверяется с ядром на Rust без экрана (ADR-037).
##
##   var Recorder := load("res://engine/tools/draw_recorder.gd")
##   var canvas = Recorder.new()
##   Recorder.open("res://scripts/core/avatar.gd").draw(canvas, ...)
##   canvas.end_list()                          # после каждого рисунка
##   canvas.save("res://engine/target/cat.bin")
##
## Свои данные, например позу, пишут в canvas.out до рисунка. Читает файл
## engine/examples/common/mod.rs.

const RECT := 0
const PICTURE := 1
const LINE := 2
const CIRCLE := 3
const TRIANGLE := 4
const BLOB := 5
const TURNED := 6
const CONE := 7

var out := StreamPeerBuffer.new()
## Не писать прямоугольники без площади: раскладка ставит такой на место части, которой не видно.
var skips_empty := false
var _commands := StreamPeerBuffer.new()
var _count := 0
var _images: Array[Image] = []
## Номер картинки по текстуре, которая её показывает.
var _numbers := {}


## Настоящий код рисунка, в котором вместо холста можно передать запись: у параметров canvas и
## ci снимается тип. swaps — замены текста сверх этого, каждая обязана найтись.
static func open(path: String, swaps := {}) -> GDScript:
	return _compile(path, _source(path), swaps)


## Пиксельный холст, который чертит в запись: его live берёт не только узел.
static func pixels() -> GDScript:
	return open("res://scripts/core/pixel_canvas.gd", {
		"var target: CanvasItem": "var target",
		"static func live(canvas: CanvasItem) -> PixelCanvas:\n\tvar pc: PixelCanvas = PixelCanvas.new()":
				"static func live(canvas):\n\tvar pc = new()",
	})


const PEN := 'const Pen := preload("res://engine/tools/draw_recorder.gd")'
## Куда рисуют узлы из open_node и open_family.
static var pen = null


## Узел, который рисует сам себя: его draw_* идут в запись Pen.pen. Константу видят и вложенные
## классы, а свою переменную скрипта — нет.
static func open_node(path: String, swaps := {}) -> GDScript:
	return _compile(path, _with_pen(_source(path)), swaps)


## Свои draw_* скрипта зовутся на записи. Pen видят и дети: константы наследуются.
static func _with_pen(source: String) -> String:
	var own := RegEx.create_from_string("(?<![\\w.])(draw_(?:rect|line|polyline|arc|circle|colored_polygon|texture"
			+ "|texture_rect|texture_rect_region|string|set_transform)\\()")
	var head := RegEx.create_from_string("(?m)^extends .*$")
	return head.sub(own.sub(source, "Pen.pen.$1", true), "$0\n" + PEN)


## В Windows Git отдаёт файлы с CRLF, а замены написаны с переводом строки как в Linux.
static func _source(path: String) -> String:
	return FileAccess.get_file_as_string(path).replace("\r\n", "\n")


## Узлы, которые наследуют друг у друга, как постройки. Копии их скриптов ложатся в FAMILY,
## и наследник находит там же своего предка. Ответ: имя файла без .gd → скрипт.
## swaps — имя файла → замены текста в нём.
const FAMILY := "res://engine/target/draw/"
## Часы вместо Time.get_ticks_msec().
static var clock := 0


static func open_family(paths: Array, swaps := {}) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FAMILY))
	var files := {}
	var sources := {}
	for path: String in paths:
		var file := path.get_file().get_basename()
		sources[file] = _source(path)
		var name := RegEx.create_from_string("(?m)^class_name (\\w+)").search(sources[file])
		files[name.get_string(1)] = file
	var parent := RegEx.create_from_string("(?m)^extends (\\w+)")
	var brush := RegEx.create_from_string("(\\bdraw\\w*\\()self\\b")
	var itself := RegEx.create_from_string("\\bself\\b(?!\\.)")
	for file: String in sources:
		var source := _swapped(file, sources[file], swaps.get(file, {}))
		# Вместо себя узел отдаёт рисунку запись. В остальных местах типы чужих параметров
		# ждут настоящую постройку, а копия ею не числится.
		source = itself.sub(brush.sub(source, "$1Pen.pen", true), "Pen.me(self)", true)
		source = source.replace("Time.get_ticks_msec()", "Pen.clock").replace("PixelCanvas.can_draw()", "true")
		for name: String in files:
			source = source.replace(name + ".draw_", 'preload("%s%s.gd").draw_' % [FAMILY, files[name]])
		var base := parent.search(source).get_string(1)
		source = _with_pen(source)
		if files.has(base):
			source = parent.sub(source.replace(PEN, ""), 'extends "%s%s.gd"' % [FAMILY, files[base]])
		var copy := FileAccess.open(FAMILY + file + ".gd", FileAccess.WRITE)
		copy.store_string(source)
		copy.close()
	for file: String in sources:
		sources[file] = load(FAMILY + file + ".gd")
	return sources


static func me(node: Object) -> Variant:
	return node


static func _compile(path: String, source: String, swaps: Dictionary) -> GDScript:
	var script := GDScript.new()
	script.source_code = _swapped(path, source, swaps)
	var error := script.reload()
	assert(error == OK, "Не собрался " + path)
	return script


static func _swapped(path: String, source: String, swaps: Dictionary) -> String:
	for old: String in swaps:
		assert(source.contains(old), "В %s нет «%s»" % [path, old])
		source = source.replace(old, swaps[old])
	var typed := RegEx.create_from_string("\\b(canvas|ci): (?:CanvasItem|Node2D)")
	source = typed.sub(source, "$1", true)
	return RegEx.create_from_string("(?m)^class_name .*$").sub(source, "")


func draw_rect(rect: Rect2, color: Color, filled := true, width := -1.0, antialiased := false) -> void:
	assert(not antialiased, "Сглаженную рамку запись ещё не умеет")
	if skips_empty and not rect.has_area():
		return
	if not filled:
		# Линия идёт по самому краю и в углах не темнее: четыре полосы без наложения.
		var outer := rect.grow(width * 0.5)
		var inner := rect.grow(-width * 0.5)
		for side: Rect2 in [Rect2(outer.position, Vector2(outer.size.x, width)),
				Rect2(outer.position.x, inner.end.y, outer.size.x, width),
				Rect2(outer.position.x, inner.position.y, width, inner.size.y),
				Rect2(inner.end.x, inner.position.y, width, inner.size.y)]:
			draw_rect(side, color)
		return
	if _turn != Transform2D.IDENTITY:
		_fan([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)], color)
		return
	_commands.put_u8(RECT)
	_rect(_moved(rect))
	_color(color)
	_count += 1


func draw_texture(texture: Texture2D, position: Vector2, modulate := Color.WHITE) -> void:
	var whole := Rect2(Vector2.ZERO, texture.get_size())
	draw_texture_rect_region(texture, Rect2(position, whole.size), whole, modulate)


func draw_texture_rect_region(texture: Texture2D, rect: Rect2, src_rect: Rect2, modulate := Color.WHITE) -> void:
	if _turn != Transform2D.IDENTITY:
		_commands.put_u8(TURNED)
		_commands.put_u16(_number(texture))
		for corner: Vector2 in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
			_point(_turn * corner)
		_rect(src_rect)
		_color(modulate)
		_count += 1
		return
	_commands.put_u8(PICTURE)
	_commands.put_u16(_number(texture))
	_rect(_moved(rect))
	_rect(src_rect)
	_color(modulate)
	_count += 1


func draw_texture_rect(texture: Texture2D, rect: Rect2, tile: bool, modulate := Color.WHITE) -> void:
	assert(not tile, "Плитку запись ещё не умеет")
	draw_texture_rect_region(texture, rect, Rect2(Vector2.ZERO, texture.get_size()), modulate)


func draw_line(from: Vector2, to: Vector2, color: Color, width := -1.0, antialiased := false) -> void:
	assert(width > 0.0 and not antialiased, "Такую линию запись ещё не умеет")
	assert(_quarter == 0 and _turn == Transform2D.IDENTITY, "Повёрнутую линию запись ещё не умеет")
	_commands.put_u8(LINE)
	_point(_origin + from * _zoom)
	_point(_origin + to * _zoom)
	_commands.put_float(width * _zoom.y)
	_color(color)
	_count += 1


## Ломаная отрезками: стыков у толстой линии ядро не скругляет.
func draw_polyline(points: PackedVector2Array, color: Color, width := -1.0, antialiased := false) -> void:
	for i in points.size() - 1:
		draw_line(points[i], points[i + 1], color, width, antialiased)


## Дуга отрезками, как её чертит Godot. Углы считает тот же sin, что и ядро. Сглаживания у ядра нет.
func draw_arc(at: Vector2, radius: float, from: float, to: float, count: int, color: Color, width := -1.0,
		_antialiased := false) -> void:
	var points := PackedVector2Array()
	for i in count:
		var angle := float(i) / float(count - 1) * (to - from) + from
		points.append(at + Vector2(sin(angle + PI * 0.5), sin(angle)) * radius)
	for i in count - 1:
		draw_line(points[i], points[i + 1], color, width)


func draw_circle(at: Vector2, radius: float, color: Color, filled := true, width := -1.0, antialiased := false) -> void:
	assert(filled and width < 0.0 and not antialiased, "Кольцо запись ещё не умеет")
	assert(_quarter == 0 and _turn == Transform2D.IDENTITY and _zoom.x == _zoom.y,
			"Такой круг запись ещё не двигает")
	_commands.put_u8(CIRCLE)
	_point(_origin + at * _zoom)
	_commands.put_float(radius * _zoom.x)
	_color(color)
	_count += 1


func draw_colored_polygon(points: PackedVector2Array, color: Color) -> void:
	if points.size() == 4 and points[0].y == points[1].y and points[1].x == points[2].x \
			and points[3] == Vector2(points[0].x, points[2].y):
		draw_rect(Rect2(points[0], points[2] - points[0]), color)
		return
	if points.size() > 3:
		_fan(Array(points), color)
		return
	assert(_quarter == 0, "Такой треугольник запись ещё не поворачивает")
	_triangle(Array(points), color)


## Конус света: у первого угла цвет полный, а к двум другим он гаснет.
func draw_polygon(points: PackedVector2Array, colors: PackedColorArray) -> void:
	assert(points.size() == 3 and colors.size() == 3, "Такую заливку запись ещё не умеет")
	assert(colors[1] == Color(colors[0], 0.0) and colors[2] == colors[1], "Свет гаснет только к дальним углам")
	_commands.put_u8(CONE)
	for point in points:
		_point(_turn * (_origin + point * _zoom))
	_color(colors[0])
	_count += 1


## Многоугольник треугольниками, как его делит ядро: выпуклый — от первого угла, звезду — от начала координат.
func _fan(points: Array, color: Color) -> void:
	var size := points.size()
	var turns := range(size).map(func(i: int) -> float:
		return (points[(i + 1) % size] - points[i]).cross(points[(i + 2) % size] - points[(i + 1) % size]))
	if turns.min() >= 0.0 or turns.max() <= 0.0:
		for last in range(2, size):
			_triangle([points[0], points[last - 1], points[last]], color)
		return
	for i in size:
		var next: Vector2 = points[(i + 1) % size]
		assert(points[i].cross(next) > 0.0, "Такой многоугольник запись не умеет")
		_triangle([Vector2.ZERO, points[i], next], color)


func _triangle(corners: Array, color: Color) -> void:
	_commands.put_u8(TRIANGLE)
	for corner: Vector2 in corners:
		_point(_turn * (_origin + corner * _zoom))
	_color(color)
	_count += 1


## Многоугольник любой формы одним контуром. В игре такого нет, там это веер треугольников.
func draw_blob(points: PackedVector2Array, color: Color) -> void:
	_commands.put_u8(BLOB)
	_commands.put_u16(points.size())
	for point in points:
		_point(_turn * point)
	_color(color)
	_count += 1


## Строк ядро пока не рисует: своего шрифта у него нет.
func draw_string(_font: Font, _at: Vector2, _text: String, _align := HORIZONTAL_ALIGNMENT_LEFT, _width := -1.0, _size := 16,
		_color := Color.WHITE) -> void:
	pass


## Сдвиг, размер и поворот следующих прямоугольников и картинок. Линии, круги и треугольники запись сдвигает и
## растягивает, но не поворачивает. На четверть оборота (1 — по часовой стрелке, −1 — против) и вверх ногами (2)
## прямоугольник остаётся прямоугольником, а на другой угол, `_turn`, ложится двумя треугольниками.
var _origin := Vector2.ZERO
var _zoom := Vector2.ONE
var _quarter := 0
var _turn := Transform2D.IDENTITY


func draw_set_transform(position: Vector2, rotation := 0.0, scale := Vector2.ONE) -> void:
	_quarter = roundi(rotation / (PI * 0.5))
	_origin = position
	_zoom = scale
	_turn = Transform2D.IDENTITY
	var straight := is_equal_approx(rotation, _quarter * PI * 0.5) and absi(_quarter) <= 2
	if straight and (_quarter == 0 or scale == Vector2.ONE):
		return
	_quarter = 0
	_origin = Vector2.ZERO
	_zoom = Vector2.ONE
	_turn = Transform2D(rotation, scale, 0.0, position)   # сначала растянуть, потом повернуть


func draw_set_transform_matrix(xf: Transform2D) -> void:
	draw_set_transform(xf.origin, xf.get_rotation(), xf.get_scale().snappedf(0.001))


## Отражённый прямоугольник остаётся прямоугольником: от левого верхнего угла, без минусов.
func _moved(rect: Rect2) -> Rect2:
	if _quarter == 0:
		return Rect2(_origin + rect.position * _zoom, rect.size * _zoom).abs()
	if absi(_quarter) == 2:
		return Rect2(_origin - rect.end, rect.size)
	var at := Vector2(-rect.end.y, rect.position.x) if _quarter > 0 else Vector2(rect.position.y, -rect.end.x)
	return Rect2(_origin + at, Vector2(rect.size.y, rect.size.x))


## Размер узла: его спрашивают рисунки, которым отдали запись вместо него.
var size := Vector2.ZERO


## Рисунок в мировых координатах: у записи нет своего места в сцене.
func to_local(point: Vector2) -> Vector2:
	return point


func end_list() -> void:
	out.put_u16(_count)
	out.put_data(_commands.data_array)
	_commands.clear()
	_count = 0


## Сначала картинки, на которые ссылаются команды, потом всё, что записано в out.
func pack() -> PackedByteArray:
	var whole := StreamPeerBuffer.new()
	whole.put_u16(_images.size())
	for image in _images:
		whole.put_u16(image.get_width())
		whole.put_u16(image.get_height())
		whole.put_data(image.get_data())
	whole.put_data(out.data_array)
	return whole.data_array


func save(path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", path)
		return false
	file.store_buffer(pack())
	return file.get_error() == OK


func _number(texture: Texture2D) -> int:
	var id := texture.get_instance_id()
	if not _numbers.has(id):
		var image := texture.get_image()
		assert(image.get_format() == Image.FORMAT_RGBA8)
		_numbers[id] = _images.size()
		_images.append(image)
	return _numbers[id]


func _rect(rect: Rect2) -> void:
	_point(rect.position)
	_point(rect.size)


func _point(point: Vector2) -> void:
	_commands.put_float(point.x)
	_commands.put_float(point.y)


func _color(color: Color) -> void:
	for value in [color.r, color.g, color.b, color.a]:
		_commands.put_float(value)
