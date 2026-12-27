extends RefCounted
## Отделка домиков. Один и тот же рисунок в Godot и engine/src/interior/trim.rs.
## Точка оставляет фон, остальные знаки берут цвет из палитры или из красок
## самого дома. Заготовки с его красками нужны только на время запекания комнаты.
const SOURCE := "res://assets/rooms.txt"
static var _rows := {}
static var _base := {}
static var _views := {}
var _colors: Dictionary
var _tiles := {}


func _init(st: Dictionary) -> void:
	if _rows.is_empty():
		for block in FileAccess.get_file_as_string(SOURCE).replace("\r", "").split("\n\n", false):
			var lines := block.strip_edges().split("\n")
			_rows[lines[0].trim_prefix("[").trim_suffix("]")] = lines.slice(1)
		for entry: String in _rows["PALETTE"]:
			_base[entry[0]] = Color.html(entry.substr(1))
	var roof: Color = st["roof"]
	var door: Color = st["door"]
	var wall: Color = st["wall"]
	_colors = _base.merged({
		"X": roof, "Y": roof.darkened(0.24), "Z": roof.lightened(0.32),
		"D": door, "E": door.darkened(0.22), "F": door.lightened(0.28),
		"U": wall.darkened(0.25), "V": (st["line"] as Color).darkened(0.25), "W": wall.darkened(0.12),
	})


func _tile(key: String) -> Image:
	if not _tiles.has(key):
		var rows: PackedStringArray = _rows[key]
		var img := Image.create_empty(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
		img.fill(Color.TRANSPARENT)
		for y in rows.size():
			var row := rows[y]
			for x in row.length():
				if row[x] != ".":
					img.set_pixel(x, y, _colors[row[x]])
		_tiles[key] = img
	return _tiles[key]


func stamp(cv, key: String, x: int, y: int) -> void:
	var tile := _tile(key)
	cv.img.blit_rect_mask(tile, tile, Rect2i(Vector2i.ZERO, tile.get_size()), Vector2i(x, y) - cv.origin)


func crest(cv, name: String, x: int, y: int) -> void:
	var key := name.to_upper()
	stamp(cv, key if _rows.has(key) else "HOME", x, y)


func furnish(cv, key: String, base: Vector2i) -> void:
	stamp(cv, key, base.x, base.y - _tile(key).get_height())


## Полосы пейзажа от левого нижнего угла окна. Для каждой заданы
## положение, размер, дневная и ночная краска. Читаем один раз на край.
static func view(biome: String) -> Array:
	if not _views.has(biome):
		var strips := []
		for row: String in _rows.get("VIEW_" + biome, _rows["VIEW_meadow"]):
			var part := row.split(" ")
			var box := Rect2(int(part[0]), int(part[1]), int(part[2]), int(part[3]))
			strips.append([box, Color.html(part[4]), Color.html(part[5])])
		_views[biome] = strips
	return _views[biome]
