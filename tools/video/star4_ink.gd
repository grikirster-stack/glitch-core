extends "res://tools/video/star_shorts_folk.gd"
## Краски и приёмы рисования четвёртой части «Звёздного зёрнышка» (docs/video_star_seed_4.md): объём,
## пятна, шланги. Котики в костюмах — star4_folk.gd, реквизит — star4_props.gd; места — из блоков игры.

const NIGHT_INK: Color = Color("#0C0A1E")                    ## контур и чернота проёмов
const LILAC: Array = [Color("#B8A2D6"), Color("#8C76B4"), Color("#5C4A84")]      ## камень башни с глазом
const SHADOW_BLUE: Color = Color("#5B8CF4")                  ## синие тени на веках
const GLITTER: Color = Color("#F4EEFF")
const CHROME: Array = [Color("#F2F5FF"), Color("#A3ABC8"), Color("#555B7E")]
const GLASS: Array = [Color("#EAF6FF"), Color("#A9C8E6"), Color("#6A86B0")]
const SILVER: Color = Color("#DDE4F4")
const GLOW_VIOLET: Color = Color("#B58CFF")
## Коралловый панцирь Морского кота и оранжевое кольцо Многоустого.
const CORAL: Array = [Color("#FFBE9E"), Color("#EC8A68"), Color("#B65A42")]
const CORAL_OUT: Color = Color("#3E1418")
const HOOP: Array = [Color("#FFB050"), Color("#EE7C1E"), Color("#B24A0E")]
const HOOP_DEEP: Color = Color("#7E2E08")
const HOOP_OUT: Color = Color("#43170A")


# ------------------------------------------------------------------ ФОРМЫ

## [x, y, x, y…] → точки.
static func _pts(flat: Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for k in range(0, flat.size() - 1, 2):
		out.append(Vector2(float(flat[k]), float(flat[k + 1])))
	return out


## Симметричный контур: дана правая половина сверху вниз, левая — отражение.
static func _twin(half: Array) -> PackedVector2Array:
	var out: PackedVector2Array = _pts(half)
	for i in range(out.size() - 1, -1, -1):
		if absf(out[i].x) > 0.01:
			out.append(Vector2(-out[i].x, out[i].y))
	return out


## Плавная кривая через точки (Катмулл — Ром); closed — замкнутая.
static func _bend(pts: PackedVector2Array, closed: bool = true, steps: int = 7) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	var n: int = pts.size()
	for i in (n if closed else n - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % n]
		var before: Vector2 = pts[(i - 1 + n) % n] if closed or i > 0 else a
		var after: Vector2 = pts[(i + 2) % n] if closed or i + 2 < n else b
		for k in steps:
			out.append(a.cubic_interpolate(b, before, after, float(k) / float(steps)))
	if not closed:
		out.append(pts[n - 1])
	return out


## Часть с объёмом: тень снизу-справа шириной shade, свет сверху-слева шириной light, контур.
func _form(s: Sketch, draw: Callable, tones: Array, out: Color, shade: int = 4, light: int = 2) -> void:
	var canvas: PixelCanvas = PixelCanvas.baked(s.box)
	draw.call(canvas)
	var m: Image = canvas.img
	var used: Rect2i = m.get_used_rect().grow(1).intersection(Rect2i(Vector2i.ZERO, s.img.get_size()))
	for y in range(used.position.y, used.end.y):
		for x in range(used.position.x, used.end.x):
			if Sketch._on(m, x, y):
				var c: Color = tones[1]
				if not _in(m, x + shade, y + shade):
					c = tones[2]
				elif not _in(m, x - light, y - light):
					c = tones[0]
				s.img.set_pixel(x, y, c)
			elif out.a > 0.0 and (Sketch._on(m, x - 1, y) or Sketch._on(m, x + 1, y) or Sketch._on(m, x, y - 1)
					or Sketch._on(m, x, y + 1)):
				s.img.set_pixel(x, y, out)


## Как Sketch._on, но за краем холста фигура продолжается: вещь уходит за кадр без тени.
static func _in(m: Image, x: int, y: int) -> bool:
	return Sketch._on(m, clampi(x, 0, m.get_width() - 1), clampi(y, 0, m.get_height() - 1))


func _body(s: Sketch, pts: PackedVector2Array, tones: Array, out: Color, shade: int = 4, light: int = 2) -> void:
	_form(s, func(c: PixelCanvas) -> void: c.draw_colored_polygon(pts, Color.WHITE), tones, out, shade, light)


## Пятно поверх нарисованного: только там, где уже что-то есть, а с over — только на этих цветах.
func _stain(s: Sketch, draw: Callable, col: Color, over: Array = []) -> void:
	var canvas: PixelCanvas = PixelCanvas.baked(s.box)
	draw.call(canvas)
	var used: Rect2i = canvas.img.get_used_rect()
	var allowed: Array = over.map(func(c: Color) -> int: return c.to_rgba32())
	for y in range(used.position.y, used.end.y):
		for x in range(used.position.x, used.end.x):
			if canvas.img.get_pixel(x, y).a <= 0.0:
				continue
			var was: Color = s.img.get_pixel(x, y)
			if was.a <= 0.0 or (not allowed.is_empty() and not allowed.has(was.to_rgba32())):
				continue
			s.img.set_pixel(x, y, col if col.a >= 0.999 else was.blend(col))


func _patch(s: Sketch, pts: PackedVector2Array, col: Color, over: Array = []) -> void:
	_stain(s, func(c: PixelCanvas) -> void: c.draw_colored_polygon(pts, Color.WHITE), col, over)


func _stroke(s: Sketch, pts: PackedVector2Array, col: Color, thick: float = 1.0, over: Array = []) -> void:
	_stain(s, func(c: PixelCanvas) -> void: c.draw_polyline(pts, Color.WHITE, thick), col, over)


## Гибкий шланг вдоль кривой: радиус r, рёбра через каждые rib пикселей.
func _tube(s: Sketch, pts: PackedVector2Array, r: float, tones: Array, out: Color, rib: float = 0.0) -> void:
	var path: PackedVector2Array = _bend(pts, false, 12)
	_form(s, func(c: PixelCanvas) -> void:
		for p in path:
			c.draw_circle(p, r, Color.WHITE), tones, out, 2, 1)
	if rib <= 0.0:
		return
	var gone: float = 0.0
	for i in range(1, path.size()):
		gone += path[i].distance_to(path[i - 1])
		if gone < rib:
			continue
		gone = 0.0
		var side: Vector2 = (path[i] - path[i - 1]).normalized().orthogonal() * (r - 0.6)
		_stroke(s, PackedVector2Array([path[i] - side, path[i] + side]), tones[2], 1.0, [tones[0], tones[1]])


## Запечённый рисунок по ключу: make получает Sketch в рамке box.
func _bake(key: String, box: Rect2, make: Callable) -> ImageTexture:
	if not _arts.has(key):
		var s: Sketch = Sketch.new(box)
		make.call(s)
		_arts[key] = ImageTexture.create_from_image(s.img)
	return _arts[key]


## Глаза горят ровным светом: круглый ореол ступенями и белая миндалина.
func _beam(cv: CanvasItem, mid: Vector2, half: Vector2, lit: float, halo: Color) -> void:
	if lit <= 0.01:
		return
	for i in 5:
		var grow: float = float(5 - i) * maxf(1.0, half.x * 0.5)
		_disc(cv, mid, half.x + grow, half.y + grow * 0.8, Color(halo, 0.15 * lit))
	cv.draw_rect(Rect2(mid - half, half * 2.0), Color(1.0, 1.0, 1.0, lit))


## Моргание: раз в несколько секунд, у каждого в своё время.
func _blink(a: Actor) -> float:
	var beat: float = fmod(a.age + float(a.name.length()) * 0.83, 3.7)
	return 1.0 if beat < 0.13 else 0.0


## Насколько открыт рот: число open, губы по голосу (mouth) или просто talk.
func _open(a: Actor) -> float:
	return a.v("open") if a.now.has("open") else (a.v("mouth") if a.now.has("mouth") else (1.0 if a.says() else 0.0))


# ------------------------------------------------------------------ ПО ПИКСЕЛЯМ

## Холст прямо поверх рисунка: ровная заливка без объёма и контура.
static func _raw(s: Sketch) -> PixelCanvas:
	var c: PixelCanvas = PixelCanvas.baked(s.box)
	c.img = s.img
	return c


## Залитый эллипс: на живом слое — построчно, в рисунке — рядами пикселей.
static func _egg(c: PixelCanvas, mid: Vector2, rx: float, ry: float, col: Color) -> void:
	for y in range(floori(mid.y - ry), ceili(mid.y + ry)):
		var t: float = (float(y) + 0.5 - mid.y) / ry
		if absf(t) < 1.0:
			var half: float = rx * sqrt(1.0 - t * t)
			c._span(y, ceili(mid.x - half - 0.5), floori(mid.x + half - 0.5), col)


## Дуга эллипса точками thick×thick: круги на воде, ободки.
static func _loop(cv: CanvasItem, mid: Vector2, rx: float, ry: float, col: Color, from: float = 0.0, to: float = TAU,
		thick: float = 1.0) -> void:
	var n: int = maxi(8, int((rx + ry) * absf(to - from) / 2.2))
	var last: Vector2 = Vector2.INF
	for k in n + 1:
		var p: Vector2 = (mid + Vector2.from_angle(lerpf(from, to, float(k) / float(n))) * Vector2(rx, ry)).floor()
		if p != last:
			cv.draw_rect(Rect2(p, Vector2(thick, thick)), col)
		last = p


## Весь кадр в px мира: для пелены, вспышки и рамки воспоминания.
func _frame() -> Rect2:
	return get_viewport().get_canvas_transform().affine_inverse() * get_viewport_rect()
