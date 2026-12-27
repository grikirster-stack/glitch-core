extends RefCounted
## Один котолёт во дворе, в ангаре, в полёте и на поляне у рощи.
## Цвета и строки рисунка общие с engine/src/rocket.rs. В палитре первый
## символ задаёт пиксель, следующие шесть — RGB. Точка пропускает фон.
const SOURCE := "res://assets/rocket.txt"
const WIDTH := 42
const HEIGHT := 58
const NOZZLE_Y := 54
const PAD_SCALE := 2.0
enum { LANDED, AIRBORNE, CARGO }
static var _hulls: Array[ImageTexture] = []
static var _fire: ImageTexture
static var _cabin: ImageTexture
static var _layers := {}
static var _colors := {}


static func _paint(img: Image, rows: PackedStringArray, at: Vector2i) -> void:
	for y in rows.size():
		var row := rows[y]
		for x in row.length():
			var mark := row[x]
			if mark != ".":
				img.set_pixel(at.x + x, at.y + y, _colors[mark])


static func _load_art() -> void:
	if not _layers.is_empty():
		return
	for block in FileAccess.get_file_as_string(SOURCE).replace("\r", "").split("\n\n", false):
		var rows := block.strip_edges().split("\n")
		_layers[rows[0]] = rows.slice(1)
	for key: String in _layers["[PALETTE]"]:
		_colors[key[0]] = Color.html(key.substr(1))


static func _texture(section: String) -> ImageTexture:
	var rows: PackedStringArray = _layers[section]
	var img := Image.create_empty(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	_paint(img, rows, Vector2i.ZERO)
	return ImageTexture.create_from_image(img)


static func cabin() -> ImageTexture:
	if _cabin == null:
		_load_art()
		_cabin = _texture("[CABIN]")
	return _cabin


static func _bake() -> void:
	_load_art()
	var head: PackedStringArray = _layers["[HULL]"]
	var img := Image.create_empty(WIDTH, HEIGHT, false, Image.FORMAT_RGBA8)
	for part in ["[LANDED]", "[AIRBORNE]", "[CARGO]"]:
		img.fill(Color(0, 0, 0, 0))
		_paint(img, head, Vector2i.ZERO)
		_paint(img, _layers[part], Vector2i(0, head.size()))
		if part == "[AIRBORNE]":
			_paint(img, _layers["[PILOT]"], Vector2i(15, 19))
		_hulls.append(ImageTexture.create_from_image(img))
	_fire = _texture("[FLAME]")


## Низ опор в feet. Высота сборки отсчитывается от корабля, чтобы при
## взлёте нос с флажком не остался за линией обрезки на площадке.
## ci — и холст игры, и запись рисунка для сравнения с ядром.
static func draw(ci, feet: Vector2, zoom: float, state: int, build: float = 1.0,
		flame_height: float = 0.0, alpha: float = 1.0) -> void:
	var rows := floori(HEIGHT * clampf(build, 0.0, 1.0))
	if rows == 0:
		return
	if _hulls.is_empty():
		_bake()
	var tint := Color(1.0, 1.0, 1.0, alpha)
	if flame_height > 0.0:
		var width := _fire.get_width() * zoom
		var at := feet - Vector2(width * 0.5, (HEIGHT - NOZZLE_Y) * zoom)
		ci.draw_texture_rect(_fire, Rect2(at, Vector2(width, flame_height)), false, tint)
	var size := Vector2(WIDTH, rows) * zoom
	var dest := Rect2(feet - Vector2(size.x * 0.5, size.y), size)
	ci.draw_texture_rect_region(_hulls[state], dest, Rect2(0, HEIGHT - rows, WIDTH, rows), tint)


static func fly(ci, feet: Vector2, zoom: float, t: float, alpha: float = 1.0) -> void:
	var length := 20.0
	if not GlitchFx.calm:
		length += roundf(2.0 * sin(t * 15.0) + sin(t * 23.0))
	draw(ci, feet, zoom, AIRBORNE, 1.0, length * zoom, alpha)
