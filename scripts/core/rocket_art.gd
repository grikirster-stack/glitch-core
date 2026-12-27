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


static func _paint(img: Image, rows: PackedStringArray, at: Vector2i, colors: Dictionary) -> void:
	for y in rows.size():
		var row := rows[y]
		for x in row.length():
			var mark := row[x]
			if mark != ".":
				img.set_pixel(at.x + x, at.y + y, colors[mark])


static func _bake() -> void:
	var layers := {}
	for block in FileAccess.get_file_as_string(SOURCE).replace("\r", "").split("\n\n", false):
		var rows := block.strip_edges().split("\n")
		layers[rows[0]] = rows.slice(1)
	var colors := {}
	for key: String in layers["[PALETTE]"]:
		colors[key[0]] = Color.html(key.substr(1))
	var head: PackedStringArray = layers["[HULL]"]
	var img := Image.create_empty(WIDTH, HEIGHT, false, Image.FORMAT_RGBA8)
	for part in ["[LANDED]", "[AIRBORNE]", "[CARGO]"]:
		img.fill(Color(0, 0, 0, 0))
		_paint(img, head, Vector2i.ZERO, colors)
		_paint(img, layers[part], Vector2i(0, head.size()), colors)
		if part == "[AIRBORNE]":
			_paint(img, layers["[PILOT]"], Vector2i(15, 19), colors)
		_hulls.append(ImageTexture.create_from_image(img))
	var flame: PackedStringArray = layers["[FLAME]"]
	var fire := Image.create_empty(flame[0].length(), flame.size(), false, Image.FORMAT_RGBA8)
	fire.fill(Color(0, 0, 0, 0))
	_paint(fire, flame, Vector2i.ZERO, colors)
	_fire = ImageTexture.create_from_image(fire)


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
