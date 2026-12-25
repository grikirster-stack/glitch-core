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
## engine/examples/common/recording.rs.

const RECT := 0
const PICTURE := 1

var out := StreamPeerBuffer.new()
var _commands := StreamPeerBuffer.new()
var _count := 0
var _images: Array[Image] = []
## Номер картинки по текстуре, которая её показывает.
var _numbers := {}


## Настоящий код рисунка, в котором вместо холста можно передать запись: у параметров canvas и
## ci снимается тип. swaps — замены текста сверх этого, каждая обязана найтись.
static func open(path: String, swaps := {}) -> GDScript:
	return _compile(path, _source(path), swaps)


## Куда рисуют узлы из open_node.
static var pen = null


## Узел, который рисует сам себя: его draw_* идут в запись Pen.pen. Константу видят и вложенные
## классы, а свою переменную скрипта — нет.
static func open_node(path: String, swaps := {}) -> GDScript:
	var source := _source(path)
	var own := RegEx.create_from_string("(?<![\\w.])(draw_(?:rect|texture|texture_rect_region)\\()")
	source = own.sub(source, "Pen.pen.$1", true)
	var head := RegEx.create_from_string("(?m)^extends .*$")
	var pen_line := 'const Pen := preload("res://engine/tools/draw_recorder.gd")'
	return _compile(path, head.sub(source, "$0\n" + pen_line), swaps)


## В Windows Git отдаёт файлы с CRLF, а замены написаны с переводом строки как в Linux.
static func _source(path: String) -> String:
	return FileAccess.get_file_as_string(path).replace("\r\n", "\n")


static func _compile(path: String, source: String, swaps: Dictionary) -> GDScript:
	for old: String in swaps:
		assert(source.contains(old), "В %s нет «%s»" % [path, old])
		source = source.replace(old, swaps[old])
	var typed := RegEx.create_from_string("\\b(canvas|ci): (?:CanvasItem|Node2D)")
	source = typed.sub(source, "$1", true)
	var script := GDScript.new()
	script.source_code = RegEx.create_from_string("(?m)^class_name .*$").sub(source, "")
	var error := script.reload()
	assert(error == OK, "Не собрался " + path)
	return script


func draw_rect(rect: Rect2, color: Color, filled := true, width := -1.0, antialiased := false) -> void:
	assert(filled and width < 0.0 and not antialiased, "Рамку запись ещё не умеет")
	_commands.put_u8(RECT)
	_rect(rect)
	_color(color)
	_count += 1


func draw_texture(texture: Texture2D, position: Vector2, modulate := Color.WHITE) -> void:
	var whole := Rect2(Vector2.ZERO, texture.get_size())
	draw_texture_rect_region(texture, Rect2(position, whole.size), whole, modulate)


func draw_texture_rect_region(texture: Texture2D, rect: Rect2, src_rect: Rect2, modulate := Color.WHITE) -> void:
	_commands.put_u8(PICTURE)
	_commands.put_u16(_number(texture))
	_rect(rect)
	_rect(src_rect)
	_color(modulate)
	_count += 1


## Рисунок в мировых координатах: у записи нет своего места в сцене.
func to_local(point: Vector2) -> Vector2:
	return point


func end_list() -> void:
	out.put_u16(_count)
	out.put_data(_commands.data_array)
	_commands.clear()
	_count = 0


## Сначала картинки, на которые ссылаются команды, потом всё, что записано в out.
func save(path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", path)
		return false
	file.store_16(_images.size())
	for image in _images:
		file.store_16(image.get_width())
		file.store_16(image.get_height())
		file.store_buffer(image.get_data())
	file.store_buffer(out.data_array)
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
	for value in [rect.position.x, rect.position.y, rect.size.x, rect.size.y]:
		_commands.put_float(value)


func _color(color: Color) -> void:
	for value in [color.r, color.g, color.b, color.a]:
		_commands.put_float(value)
