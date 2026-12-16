class_name PixelCanvas
extends RefCounted
## Пиксельный холст: те же draw_*, что у CanvasItem (rect, circle, line, polyline,
## multiline, colored_polygon, arc), но всё ложится на сетку пикселей мира — 1
## пиксель картинки = 1 px мира, как у тайлов 16×16. Получаются ровные пиксельные
## «лесенки», а не сглаженные векторные линии (отзыв ребёнка: «домики и деревья
## выглядят векторными, а вокруг пиксель-арт»).
##
## Два режима:
##   * baked(rect) — рисует в Image; texture() — запечь один раз и потом рисовать
##     текстурой (домики, кроны деревьев);
##   * live(canvas) — построчными прямоугольниками прямо в CanvasItem во время его
##     _draw (мелочь, что меняется каждый кадр: плоды, огоньки).
## Кто рисует, просто зовёт cv.draw_rect(...) — холсту всё равно, какой режим.

var img: Image = null
var target: CanvasItem = null
## Фактура заливки (материал из тайлов мира, см. material()); null — сплошной цвет.
## Только для запекания: «живой» холст рисует сплошным цветом.
var pattern: Image = null
var _pw: int = 16
var _ph: int = 16
## Локальная точка, которой соответствует пиксель (0, 0) картинки.
var origin: Vector2i = Vector2i.ZERO
var size: Vector2i = Vector2i.ZERO


## Есть ли чем рисовать текстуры: в headless (тесты, сервер) — нет, пропускаем.
static func can_draw() -> bool:
	return DisplayServer.get_name() != "headless"


# ------------------------------------------------------------------ ЦИФРЫ
## Пиксельные цифры 3×5 для подписей в мире (счёт над покупателем, «+2», «×1,5»): шрифт
## интерфейса в мире выходит мелким и размытым, а эти ложатся на сетку пикселей. Строка —
## три бита, старший — левый пиксель. Дробь — запятой или точкой, как на языке игрока
## (Tr.decimal): по-английски «×1.5».
const GLYPHS: Dictionary = {
	"0": [7, 5, 5, 5, 7], "1": [2, 6, 2, 2, 7], "2": [7, 1, 7, 4, 7], "3": [7, 1, 7, 1, 7], "4": [5, 5, 7, 1, 1],
	"5": [7, 4, 7, 1, 7], "6": [7, 4, 7, 5, 7], "7": [7, 1, 2, 2, 2], "8": [7, 5, 7, 5, 7], "9": [7, 5, 7, 1, 7],
	"+": [0, 2, 7, 2, 0], "×": [0, 5, 2, 5, 0], ",": [0, 0, 0, 2, 4], ".": [0, 0, 0, 0, 2], "-": [0, 0, 7, 0, 0],
	"/": [1, 1, 2, 4, 4], "!": [2, 2, 2, 0, 2],
}
const GLYPH_H: float = 5.0


## Ширина строки пиксельных цифр в масштабе k (знак — 3 px и 1 px промежуток).
static func glyphs_width(text: String, k: float = 1.0) -> float:
	return maxf(0.0, float(text.length()) * 4.0 - 1.0) * k


## Строка пиксельных цифр: at — левый верх, k — размер пикселя шрифта в px мира.
static func draw_glyphs(canvas: CanvasItem, at: Vector2, text: String, col: Color, k: float = 1.0) -> void:
	var x: float = at.x
	for ch in text:
		var rows = GLYPHS.get(ch)
		if rows != null:
			for y in 5:
				var bits: int = int(rows[y])
				for bx in 3:
					if bits & (4 >> bx) != 0:
						canvas.draw_rect(Rect2(x + float(bx) * k, at.y + float(y) * k, k, k), col)
		x += 4.0 * k


static func baked(rect: Rect2) -> PixelCanvas:
	var pc: PixelCanvas = PixelCanvas.new()
	pc.origin = Vector2i(floori(rect.position.x), floori(rect.position.y))
	pc.size = Vector2i(maxi(1, ceili(rect.end.x) - pc.origin.x), maxi(1, ceili(rect.end.y) - pc.origin.y))
	pc.img = Image.create_empty(pc.size.x, pc.size.y, false, Image.FORMAT_RGBA8)
	return pc


static func live(canvas: CanvasItem) -> PixelCanvas:
	var pc: PixelCanvas = PixelCanvas.new()
	pc.target = canvas
	return pc


func texture() -> ImageTexture:
	return ImageTexture.create_from_image(img)


## Заливать дальше фактурой p (null — сплошным цветом).
func use_pattern(p: Image) -> void:
	pattern = p
	if p != null:
		_pw = p.get_width()
		_ph = p.get_height()


# ------------------------------------------------------------------ МАТЕРИАЛЫ
## Материалы — фактуры тайлов мира (DB.variant_image), перекрашенные в нужный цвет с
## сохранением светотени: домики и деревья из той же «войлочной» пастели, что и мир
## (отзыв: «домики и деревья выбиваются из общего стиля»).
##   brick — кирпич песчаника, plank — доски (бревно), shingle — доски поперёк (крыша),
##   panel — металл, felt — войлок глины, leaf — шапка-крона, stalk — ствол-ножка;
##   logs — сруб из брёвен (рисуется сам, _logs).
const MATERIAL_TILES: Dictionary = {
	"brick": IDs.T.SANDSTONE, "plank": IDs.T.LOG, "shingle": IDs.T.LOG, "panel": IDs.T.STEEL,
	"felt": IDs.T.DIRT, "leaf": IDs.T.LEAVES, "stalk": IDs.T.TREE, "stone": IDs.T.STONE,
}
static var _materials: Dictionary = {}


static func material(kind: String, tint: Color) -> Image:
	var key: String = "%s_%s" % [kind, tint.to_html(false)]
	if _materials.has(key):
		return _materials[key]
	if kind == "logs":
		_materials[key] = _logs(tint)
		return _materials[key]
	var db: Node = Engine.get_main_loop().root.get_node_or_null("DB") if Engine.get_main_loop() is SceneTree else null
	var src: Image = null
	if db != null and db.has_method("variant_image"):
		src = db.variant_image(int(MATERIAL_TILES.get(kind, IDs.T.DIRT)), 0, 1, 0)
	if src == null:
		src = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		src.fill(Color(0.8, 0.8, 0.8))
	if kind == "shingle":
		src.rotate_90(CLOCKWISE)
	var out: Image = Image.create_empty(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	# Средняя яркость фактуры → цвет tint; светлее и темнее — светотень вокруг него.
	var mean: float = 0.0
	var n: int = 0
	for y in src.get_height():
		for x in src.get_width():
			var c: Color = src.get_pixel(x, y)
			if c.a > 0.5:
				mean += c.get_luminance()
				n += 1
	mean = maxf(0.05, mean / float(maxi(1, n)))
	for y in src.get_height():
		for x in src.get_width():
			var c2: Color = src.get_pixel(x, y)
			if c2.a <= 0.5:
				out.set_pixel(x, y, tint)
				continue
			var k: float = clampf(c2.get_luminance() / mean, 0.55, 1.5)
			var col: Color = tint.lightened((k - 1.0) * 0.9) if k > 1.0 else tint.darkened((1.0 - k) * 0.9)
			col.a = 1.0
			out.set_pixel(x, y, col)
	_materials[key] = out
	return out


## Сруб (домики по рисунку детей): брёвна лежат рядами по 8 px — светлый верх бревна,
## тело с волокнами и сучками, тень снизу и тёмный паз между брёвнами. Ряды совпадают с
## сеткой y кратно 8, так что торцы брёвен у углов (VillageHouse._log_ends) встают в лад.
static func _logs(tint: Color) -> Image:
	var w: int = 48
	var out: Image = Image.create_empty(w, 8, false, Image.FORMAT_RGBA8)
	var rows: Array = [tint.lightened(0.22), tint.lightened(0.08), tint, tint, tint.darkened(0.04),
			tint.darkened(0.1), tint.darkened(0.24), tint.darkened(0.46)]
	for y in 8:
		for x in w:
			out.set_pixel(x, y, rows[y])
	# Волокна — короткие тёмные штрихи; сучок — тёмная точка со светлым ободком.
	for x in w:
		if (x * 5 + 3) % 11 < 3:
			out.set_pixel(x, 3, tint.darkened(0.12))
		if (x * 7 + 1) % 13 < 2:
			out.set_pixel(x, 4, tint.darkened(0.16))
	for kx in [9, 31]:
		out.set_pixel(kx, 3, tint.darkened(0.32))
		out.set_pixel(kx + 1, 3, tint.darkened(0.2))
		out.set_pixel(kx, 2, tint.lightened(0.1))
	return out


## Обводка в духе тайлов мира: на тон темнее самой заливки, не чёрная.
static func edge(c: Color) -> Color:
	return c.darkened(0.42)


## Куда рисовать запечённую текстуру (локальные координаты левого верха).
func top_left() -> Vector2:
	return Vector2(origin)


## Ряд пикселей y от x0 до x1 включительно (локальные целые координаты).
func _span(y: int, x0: int, x1: int, c: Color) -> void:
	if x1 < x0 or c.a <= 0.0:
		return
	if target != null:
		target.draw_rect(Rect2(float(x0), float(y), float(x1 - x0 + 1), 1.0), c)
		return
	var iy: int = y - origin.y
	if iy < 0 or iy >= size.y:
		return
	var ix0: int = maxi(0, x0 - origin.x)
	var ix1: int = mini(size.x - 1, x1 - origin.x)
	if ix1 < ix0:
		return
	if pattern != null:
		var py: int = posmod(y, _ph)
		for ix in range(ix0, ix1 + 1):
			var pc: Color = pattern.get_pixel(posmod(ix + origin.x, _pw), py)
			pc.a = c.a
			if c.a >= 0.999:
				img.set_pixel(ix, iy, pc)
			else:
				img.set_pixel(ix, iy, img.get_pixel(ix, iy).blend(pc))
		return
	if c.a >= 0.999:
		img.fill_rect(Rect2i(ix0, iy, ix1 - ix0 + 1, 1), c)
		return
	for ix in range(ix0, ix1 + 1):
		img.set_pixel(ix, iy, img.get_pixel(ix, iy).blend(c))


func _block(x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
	if x1 < x0 or y1 < y0:
		return
	if target != null:
		target.draw_rect(Rect2(float(x0), float(y0), float(x1 - x0 + 1), float(y1 - y0 + 1)), c)
		return
	for y in range(y0, y1 + 1):
		_span(y, x0, x1, c)


func draw_rect(rect: Rect2, c: Color, filled: bool = true, width: float = -1.0) -> void:
	var r: Rect2 = rect.abs()
	var x0: int = roundi(r.position.x)
	var y0: int = roundi(r.position.y)
	var x1: int = maxi(x0, roundi(r.end.x) - 1)
	var y1: int = maxi(y0, roundi(r.end.y) - 1)
	if filled:
		_block(x0, y0, x1, y1, c)
		return
	var w: int = maxi(1, roundi(width))
	_block(x0, y0, x1, y0 + w - 1, c)
	_block(x0, y1 - w + 1, x1, y1, c)
	_block(x0, y0 + w, x0 + w - 1, y1 - w, c)
	_block(x1 - w + 1, y0 + w, x1, y1 - w, c)


## Заливка многоугольника: пиксель закрашен, если его центр внутри.
func draw_colored_polygon(pts: PackedVector2Array, c: Color, _uvs: PackedVector2Array = PackedVector2Array(),
		_tex: Texture2D = null) -> void:
	var n: int = pts.size()
	if n < 3:
		return
	var lo: float = INF
	var hi: float = -INF
	for p in pts:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	for y in range(floori(lo), ceili(hi)):
		var sy: float = float(y) + 0.5
		var xs: Array[float] = []
		for i in n:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[(i + 1) % n]
			if (a.y <= sy and b.y > sy) or (b.y <= sy and a.y > sy):
				xs.append(a.x + (sy - a.y) / (b.y - a.y) * (b.x - a.x))
		xs.sort()
		var k: int = 0
		while k + 1 < xs.size():
			_span(y, ceili(xs[k] - 0.5), floori(xs[k + 1] - 0.5), c)
			k += 2


## Линия толщиной width пикселей (Брезенхем, квадратная «кисть» по центру линии).
func draw_line(a: Vector2, b: Vector2, c: Color, width: float = -1.0, _aa: bool = false) -> void:
	var s: int = maxi(1, roundi(width))
	var off: int = s / 2
	var x0: int = floori(a.x)
	var y0: int = floori(a.y)
	var x1: int = floori(b.x)
	var y1: int = floori(b.y)
	if y0 == y1:
		_block(mini(x0, x1) - off, y0 - off, maxi(x0, x1) - off + s - 1, y0 - off + s - 1, c)
		return
	if x0 == x1:
		_block(x0 - off, mini(y0, y1) - off, x0 - off + s - 1, maxi(y0, y1) - off + s - 1, c)
		return
	var dx: int = absi(x1 - x0)
	var dy: int = -absi(y1 - y0)
	var sx: int = 1 if x0 < x1 else -1
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx + dy
	var guard: int = 0
	while guard < 4096:
		guard += 1
		_block(x0 - off, y0 - off, x0 - off + s - 1, y0 - off + s - 1, c)
		if x0 == x1 and y0 == y1:
			break
		var e2: int = 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy


func draw_polyline(pts: PackedVector2Array, c: Color, width: float = -1.0, _aa: bool = false) -> void:
	for i in pts.size() - 1:
		draw_line(pts[i], pts[i + 1], c, width)


## Круг: пиксель закрашен, если его центр внутри радиуса.
func draw_circle(center: Vector2, r: float, c: Color, filled: bool = true, width: float = -1.0,
		_aa: bool = false) -> void:
	if not filled:
		draw_arc(center, r, 0.0, TAU, maxi(12, int(r * 2.0)), c, width)
		return
	for y in range(floori(center.y - r), ceili(center.y + r)):
		var dy: float = float(y) + 0.5 - center.y
		var h2: float = r * r - dy * dy
		if h2 < 0.0:
			continue
		var hw: float = sqrt(h2)
		_span(y, ceili(center.x - hw - 0.5), floori(center.x + hw - 0.5), c)


func draw_arc(center: Vector2, r: float, a0: float, a1: float, n: int, c: Color, width: float = -1.0,
		_aa: bool = false) -> void:
	var prev: Vector2 = center + Vector2(cos(a0), sin(a0)) * r
	for i in range(1, maxi(2, n) + 1):
		var a: float = lerpf(a0, a1, float(i) / float(maxi(2, n)))
		var p: Vector2 = center + Vector2(cos(a), sin(a)) * r
		draw_line(prev, p, c, width)
		prev = p
