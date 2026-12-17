class_name Murosaur
extends Node2D
## Скелет мурозавра (#1263, этап 2, docs/bones.md): древний кот-великан стоит в пещере под
## уступами Костяного края (Part.SKELETON), а над пещерой из земли торчат огромные рёбра —
## примета, где копать (Part.MARK). Только рисунок: не копается, не сохраняется и по сети не
## идёт — World ставит оба по сиду мира (_place_murosaur), клиент строит мир сам и ставит так же.
## Кто нашёл скелет, решает тот, кто считает мир (Game._tick_murosaur).
##
## Рисунок запекается один раз на все миры (PixelCanvas, 1 пиксель = 1 px мира): кости рисуются
## маской, потом раскрашиваются, как кость-предмет (DB._paint_bone): верхний и левый край светлее,
## нижний и правый в тени, вокруг тёмный контур; дальние лапы — темнее, глазница и нос — дыры.

enum Part { SKELETON, MARK }

## Рамки рисунка в px мира. Скелет — от морды до хвоста, лапы стоят на полу пещеры (y = 0),
## морда слева. Рёбра — от земли (y = 0) вверх, нижние концы уходят в землю (за тайлами).
const BOX: Rect2 = Rect2(-162.0, -128.0, 300.0, 130.0)
const MARK_BOX: Rect2 = Rect2(-80.0, -104.0, 160.0, 112.0)

const BONE: Color = Color("#EDE2C8")
const HI: Color = Color("#FAF4E4")
const SHADE: Color = Color("#C8B48E")
const FAR: Color = Color("#A8946E")
const FAR_SHADE: Color = Color("#8A7656")
const OUT: Color = Color("#4A3424")
const HOLE: Color = Color("#2A1C14")
const MASK: Color = Color.WHITE

var part: int = Part.SKELETON
## Запечённые рисунки: часть → {"tex": текстура, "at": левый верх}.
static var _baked: Dictionary = {}


static func create(at: Vector2, p: int) -> Murosaur:
	var m: Murosaur = Murosaur.new()
	m.part = p
	m.position = at
	return m


func _ready() -> void:
	add_to_group("murosaur")
	# За тайлами: рёбра-примета уходят в землю, скелет — фон пещеры, герой ходит перед ним.
	z_index = -1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	if not _baked.has(part):
		var img: Image = image_of(part)
		_baked[part] = {"tex": ImageTexture.create_from_image(img), "at": (MARK_BOX if part == Part.MARK else BOX).position}
	var b: Dictionary = _baked[part]
	draw_texture(b["tex"], b["at"])


## Рисунок части p (Image RGBA8 размером её рамки): кадр tools/bones_shot.gd и проверка сценария.
static func image_of(p: int) -> Image:
	var box: Rect2 = MARK_BOX if p == Part.MARK else BOX
	var near: PixelCanvas = PixelCanvas.baked(box)
	var far: PixelCanvas = PixelCanvas.baked(box)
	var holes: PixelCanvas = PixelCanvas.baked(box)
	if p == Part.MARK:
		_mark(near)
	else:
		_skeleton(near, far, holes)
	return _colorize(near.img, far.img, holes.img)


# ------------------------------------------------------------------ СКЕЛЕТ

## Хребет: чуть выгнут вверх посередине.
static func _spine_y(x: float) -> float:
	return -74.0 - 5.0 * sin(PI * (x + 78.0) / 150.0)


## Лапа: кость от плеча (бедра) до локтя (колена), сустав, кость до запястья, у задней — плюсна,
## внизу — ступня с тремя пальцами.
static func _leg(c: PixelCanvas, hip: Vector2, knee: Vector2, ankle: Vector2, paw_x: float, back: bool) -> void:
	c.draw_line(hip, knee, MASK, 6.0)
	c.draw_circle(knee, 4.0, MASK)
	c.draw_line(knee, ankle, MASK, 5.0)
	if back:
		c.draw_line(ankle, Vector2(ankle.x - 2.0, -6.0), MASK, 4.0)
	c.draw_rect(Rect2(paw_x, -6.0, 18.0, 3.0), MASK)
	for tx in [paw_x + 2.0, paw_x + 9.0, paw_x + 16.0]:
		c.draw_circle(Vector2(tx, -2.5), 3.0, MASK)


static func _skeleton(near: PixelCanvas, far: PixelCanvas, holes: PixelCanvas) -> void:
	# Дальние лапы — за телом, темнее.
	_leg(far, Vector2(-62.0, -58.0), Vector2(-68.0, -34.0), Vector2(-62.0, -7.0), -74.0, false)
	_leg(far, Vector2(76.0, -62.0), Vector2(62.0, -36.0), Vector2(82.0, -14.0), 72.0, true)
	# Хвост загибается вверх, позвонки к кончику мельче.
	var tail: PackedVector2Array = PackedVector2Array([Vector2(76.0, -74.0), Vector2(91.0, -77.0), Vector2(104.0, -83.0),
			Vector2(114.0, -92.0), Vector2(120.0, -103.0), Vector2(121.0, -113.0), Vector2(117.0, -120.0)])
	near.draw_polyline(tail, MASK, 4.0)
	for i in tail.size():
		near.draw_circle(tail[i], 5.0 - 0.4 * float(i), MASK)
	# Хребет: позвонки с остистыми отростками.
	var x: float = -78.0
	while x <= 72.0:
		var y: float = _spine_y(x)
		near.draw_rect(Rect2(x - 4.5, y - 4.0, 9.0, 8.0), MASK)
		near.draw_line(Vector2(x, y - 4.0), Vector2(x + 1.0, y - 7.0), MASK, 3.0)
		x += 10.0
	near.draw_line(Vector2(-78.0, _spine_y(-78.0)), Vector2(72.0, _spine_y(72.0)), MASK, 4.0)
	# Шея.
	for p in [Vector2(-106.0, -84.0), Vector2(-97.0, -81.0), Vector2(-88.0, -78.0)]:
		near.draw_circle(p, 5.0, MASK)
	# Лопатка и таз.
	near.draw_colored_polygon(PackedVector2Array([Vector2(-84.0, -76.0), Vector2(-66.0, -79.0), Vector2(-70.0, -54.0),
			Vector2(-79.0, -54.0)]), MASK)
	near.draw_colored_polygon(PackedVector2Array([Vector2(48.0, -80.0), Vector2(76.0, -77.0), Vector2(78.0, -60.0),
			Vector2(64.0, -54.0), Vector2(54.0, -61.0)]), MASK)
	# Рёбра: дугой вниз, к хвосту короче.
	for k in 6:
		var x0: float = -70.0 + 13.0 * float(k)
		var y0: float = _spine_y(x0) + 3.0
		var d: float = 42.0 - 4.0 * float(k)
		near.draw_polyline(PackedVector2Array([Vector2(x0, y0), Vector2(x0 + 6.0, y0 + d * 0.4),
				Vector2(x0 + 8.0, y0 + d * 0.75), Vector2(x0 + 5.0 + float(k), y0 + d)]), MASK, 3.0)
	# Ближние лапы.
	_leg(near, Vector2(-74.0, -58.0), Vector2(-80.0, -34.0), Vector2(-74.0, -7.0), -86.0, false)
	_leg(near, Vector2(64.0, -62.0), Vector2(50.0, -36.0), Vector2(70.0, -14.0), 60.0, true)
	# Череп: круглая черепная коробка, короткая морда, костяные гребни-ушки, пасть приоткрыта —
	# видны клыки.
	near.draw_circle(Vector2(-126.0, -92.0), 16.0, MASK)
	near.draw_colored_polygon(PackedVector2Array([Vector2(-138.0, -101.0), Vector2(-154.0, -95.0), Vector2(-157.0, -87.0),
			Vector2(-150.0, -82.0), Vector2(-130.0, -84.0)]), MASK)
	near.draw_colored_polygon(PackedVector2Array([Vector2(-137.0, -104.0), Vector2(-142.0, -121.0), Vector2(-127.0, -108.0)]), MASK)
	near.draw_colored_polygon(PackedVector2Array([Vector2(-121.0, -107.0), Vector2(-112.0, -121.0), Vector2(-110.0, -100.0)]), MASK)
	near.draw_colored_polygon(PackedVector2Array([Vector2(-152.0, -79.0), Vector2(-133.0, -72.0), Vector2(-118.0, -78.0),
			Vector2(-130.0, -80.0)]), MASK)
	near.draw_colored_polygon(PackedVector2Array([Vector2(-149.0, -83.0), Vector2(-147.0, -75.0), Vector2(-145.0, -83.0)]), MASK)
	near.draw_colored_polygon(PackedVector2Array([Vector2(-141.0, -84.0), Vector2(-139.0, -76.0), Vector2(-137.0, -84.0)]), MASK)
	holes.draw_circle(Vector2(-132.0, -95.0), 6.0, MASK)
	holes.draw_rect(Rect2(-154.0, -92.0, 3.0, 3.0), MASK)


# ------------------------------------------------------------------ РЁБРА-ПРИМЕТА

## Четыре ребра торчат из земли и клонятся друг к другу — грудная клетка великана, засыпанная по
## пояс. Нижние концы — ниже y = 0: их закрывает земля.
static func _mark(near: PixelCanvas) -> void:
	for rib in [[-60.0, 76.0, 1.0], [-32.0, 94.0, 1.0], [32.0, 94.0, -1.0], [60.0, 76.0, -1.0]]:
		var bx: float = float(rib[0])
		var h: float = float(rib[1])
		var s: float = float(rib[2])
		var pts: PackedVector2Array = PackedVector2Array([Vector2(bx, 6.0), Vector2(bx + s * 3.0, -h * 0.35),
				Vector2(bx + s * 10.0, -h * 0.68), Vector2(bx + s * 22.0, -h)])
		near.draw_polyline(pts, MASK, 7.0)
		near.draw_circle(pts[pts.size() - 1], 4.5, MASK)


# ------------------------------------------------------------------ РАСКРАСКА

## Маски (белое — кость) → картинка: ближние кости со светом и тенью, дальние темнее, дыры
## тёмные, вокруг всего — контур.
static func _colorize(near: Image, far: Image, holes: Image) -> Image:
	var w: int = near.get_width()
	var h: int = near.get_height()
	var n: PackedByteArray = _alpha(near)
	var f: PackedByteArray = _alpha(far)
	var o: PackedByteArray = _alpha(holes)
	var out: PackedByteArray = PackedByteArray()
	out.resize(w * h * 4)
	for y in h:
		for x in w:
			var i: int = y * w + x
			var c: Color = Color(0, 0, 0, 0)
			if n[i] != 0:
				if o[i] != 0:
					c = HOLE
				elif not _on(n, w, h, x, y + 1) or not _on(n, w, h, x + 1, y):
					c = SHADE
				elif not _on(n, w, h, x, y - 1) or not _on(n, w, h, x - 1, y):
					c = HI
				else:
					c = BONE
			elif f[i] != 0:
				c = FAR if _on(f, w, h, x, y + 1) else FAR_SHADE
			elif _on(n, w, h, x - 1, y) or _on(n, w, h, x + 1, y) or _on(n, w, h, x, y - 1) or _on(n, w, h, x, y + 1) \
					or _on(f, w, h, x - 1, y) or _on(f, w, h, x + 1, y) or _on(f, w, h, x, y - 1) or _on(f, w, h, x, y + 1):
				c = OUT
			if c.a > 0.0:
				out[i * 4] = c.r8
				out[i * 4 + 1] = c.g8
				out[i * 4 + 2] = c.b8
				out[i * 4 + 3] = c.a8
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)


## Маска картинки: 1 — пиксель закрашен.
static func _alpha(img: Image) -> PackedByteArray:
	var data: PackedByteArray = img.get_data()
	var out: PackedByteArray = PackedByteArray()
	out.resize(img.get_width() * img.get_height())
	for i in out.size():
		out[i] = 1 if data[i * 4 + 3] > 0 else 0
	return out


static func _on(m: PackedByteArray, w: int, h: int, x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < w and y < h and m[y * w + x] != 0
