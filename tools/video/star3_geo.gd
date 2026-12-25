extends RefCounted
## Геометрия декораций «Звёздного зёрнышка 3»: контуры, кривые, полосы света и «шум» по числу.
## Кисти и холст (Pen, Brush), которые этим пользуются, — star3_ink.gd.
##
## b — это INK.Brush: у него место, поворот и размер фигуры (xf) и свет на ней (k). Точки переводятся в мир
## до рисования, поэтому мелкие детали — зрачок, край губы — не пропадают при разбивке на треугольники.


static func ellipse(p: Vector2, rx: float, ry: float, rot: float = 0.0, n: int = 26) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for k in n:
		var a: float = TAU * float(k) / float(n)
		pts.append(p + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return pts


static func area(pts: PackedVector2Array) -> float:
	var s: float = 0.0
	for k in pts.size():
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[(k + 1) % pts.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


static func fill(b, pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 3 or col.a <= 0.0:
		return
	var world: PackedVector2Array = b.xf * pts
	if absf(area(world)) < 0.12:
		return
	b.c.draw_colored_polygon(world, b.k(col))


static func dot(b, p: Vector2, r: float, col: Color) -> void:
	if r <= 0.0 or col.a <= 0.0:
		return
	if b.even:
		b.c.draw_circle(b.xf * p, r * b.scale, b.k(col))
	else:
		fill(b, ellipse(p, r, r, 0.0, 16), col)


static func bar(b, p: Vector2, q: Vector2, half: float, col: Color) -> void:
	b.c.draw_line(b.xf * p, b.xf * q, b.k(col), half * 2.0 * b.scale)


static func stroke_closed(b, pts: PackedVector2Array, col: Color, half: float) -> void:
	var world: PackedVector2Array = b.xf * pts
	var r: float = half * b.scale
	var lit: Color = b.k(col)
	var n: int = world.size()
	for k in n:
		var p: Vector2 = world[k]
		var q: Vector2 = world[(k + 1) % n]
		if p.distance_squared_to(q) > 0.0001:
			b.c.draw_line(p, q, lit, r * 2.0)
		if r > 0.6:
			b.c.draw_circle(p, r, lit)


## Лента со своей толщиной в каждой точке. Полупрозрачную краску кладём без нахлёста — одним контуром.
static func paint_tube(b, pts: PackedVector2Array, radii: PackedFloat32Array, col: Color, grow: float = 0.0) -> void:
	var world: PackedVector2Array = b.xf * pts
	var size: float = b.scale
	var n: int = world.size()
	var last: int = radii.size() - 1
	var lit: Color = b.k(col)
	if lit.a < 0.98:
		_soft_tube(b, world, radii, lit, grow, size)
		return
	for k in n:
		var r: float = (radii[mini(k, last)] + grow) * size
		if r > 0.0:
			b.c.draw_circle(world[k], r, lit)
	var cols: PackedColorArray = PackedColorArray([lit, lit, lit, lit])
	for k in n - 1:
		var p: Vector2 = world[k]
		var q: Vector2 = world[k + 1]
		var d: Vector2 = q - p
		if d.length_squared() < 0.0001:
			continue
		var nrm: Vector2 = d.normalized().orthogonal()
		var ra: float = maxf(0.0, (radii[mini(k, last)] + grow) * size)
		var rb: float = maxf(0.0, (radii[mini(k + 1, last)] + grow) * size)
		if ra + rb > 0.02:
			b.c.draw_primitive(PackedVector2Array([p + nrm * ra, q + nrm * rb, q - nrm * rb, p - nrm * ra]), cols,
					PackedVector2Array())


static func _soft_tube(b, world: PackedVector2Array, radii: PackedFloat32Array, lit: Color, grow: float,
		size: float) -> void:
	var n: int = world.size()
	var last: int = radii.size() - 1
	var one: PackedVector2Array = PackedVector2Array()
	var two: PackedVector2Array = PackedVector2Array()
	for k in n:
		var d: Vector2 = world[mini(k + 1, n - 1)] - world[maxi(k - 1, 0)]
		var nrm: Vector2 = d.normalized().orthogonal() if d.length_squared() > 0.000001 else Vector2.UP
		var r: float = maxf(0.05, (radii[mini(k, last)] + grow) * size)
		one.append(world[k] + nrm * r)
		two.append(world[k] - nrm * r)
	var cols: PackedColorArray = PackedColorArray([lit, lit, lit, lit])
	for k in n - 1:
		b.c.draw_primitive(PackedVector2Array([one[k], one[k + 1], two[k + 1], two[k]]), cols, PackedVector2Array())


## Гладкая кривая через точки (Кэтмулл — Ром): по steps отрезков между соседними.
static func spline(keys: Array, steps: int = 6, closed: bool = false) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	var n: int = keys.size()
	if n < 2:
		return PackedVector2Array(keys)
	var last: int = n if closed else n - 1
	for k in last:
		var p0: Vector2 = keys[(k - 1 + n) % n] if closed or k > 0 else keys[0] * 2.0 - keys[1]
		var p1: Vector2 = keys[k]
		var p2: Vector2 = keys[(k + 1) % n]
		var p3: Vector2 = keys[(k + 2) % n] if closed or k + 2 < n else keys[n - 1] * 2.0 - keys[n - 2]
		for s in steps:
			out.append(p1.cubic_interpolate(p2, p0, p3, float(s) / float(steps)))
	if not closed:
		out.append(keys[n - 1])
	return out


## Лента одной краской без контура: прядь, блик, складка.
static func strand(b, keys: Array, r0: float, r1: float, col: Color, steps: int = 5) -> void:
	var pts: PackedVector2Array = spline(keys, steps)
	var radii: PackedFloat32Array = PackedFloat32Array()
	for k in pts.size():
		radii.append(lerpf(r0, r1, float(k) / maxf(1.0, float(pts.size() - 1))))
	paint_tube(b, pts, radii, col)


static func oval(b, p: Vector2, rx: float, ry: float, col: Color, rot: float = 0.0, n: int = 22) -> void:
	if rx > 0.0 and ry > 0.0:
		fill(b, ellipse(p, rx, ry, rot, n), col)


## Мягкое пятно света: круги от прозрачного края к середине (для слоя с наложением света).
static func glow(b, p: Vector2, r: float, col: Color, steps: int = 7, flat: float = 1.0) -> void:
	for k in steps:
		var u: float = 1.0 - float(k) / float(steps)
		var one: Color = col
		one.a = col.a / float(steps) * (0.6 + 0.8 * (1.0 - u))
		oval(b, p, r * u, r * u * flat, one, 0.0, 28)


## Полоса с плавной сменой цвета сверху вниз.
static func shade(b, rect: Rect2, top: Color, bottom: Color) -> void:
	var p: Vector2 = rect.position
	var q: Vector2 = rect.end
	var up: Color = b.k(top)
	var down: Color = b.k(bottom)
	b.c.draw_polygon(b.xf * PackedVector2Array([p, Vector2(q.x, p.y), q, Vector2(p.x, q.y)]),
			PackedColorArray([up, up, down, down]))


## Многоугольник со своим цветом в каждой точке: луч, мягкая тень, стена с перспективой.
static func blend(b, pts: PackedVector2Array, cols: Array) -> void:
	var lit: PackedColorArray = PackedColorArray()
	for col in cols:
		lit.append(b.k(col))
	b.c.draw_polygon(b.xf * pts, lit)


## Контур по полуширинам: список [y, полуширина] сверху вниз → гладкая замкнутая фигура.
static func profile(rows: Array, steps: int = 4) -> PackedVector2Array:
	var keys: Array = []
	for r in rows:
		keys.append(Vector2(float(r[1]), float(r[0])))
	for k in range(rows.size() - 1, -1, -1):
		var p: Vector2 = Vector2(-float(rows[k][1]), float(rows[k][0]))
		if (keys[keys.size() - 1] as Vector2).distance_to(p) > 0.01 and (keys[0] as Vector2).distance_to(p) > 0.01:
			keys.append(p)
	return spline(keys, steps, true)


static func moved(pts: PackedVector2Array, by: Vector2, size: Vector2 = Vector2.ONE) -> PackedVector2Array:
	return Transform2D(0.0, size, 0.0, by) * pts


static func soft(x: float) -> float:
	var k: float = clampf(x, 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)


## Доля пути между моментами a и b, с плавным началом и концом.
static func ramp(t: float, a: float, b: float) -> float:
	return soft((t - a) / maxf(0.0001, b - a))


## Выскочить чуть дальше и вернуться: для появления и посадки.
static func back(x: float, k: float = 1.6) -> float:
	var u: float = clampf(x, 0.0, 1.0) - 1.0
	return 1.0 + (k + 1.0) * u * u * u + k * u * u


## Ровный «шум» от 0 до 1 по числу: у каждого камня, лица и звезды — свой, но всегда тот же.
static func hash1(n: float) -> float:
	return fposmod(sin(n * 127.1 + 311.7) * 43758.5453, 1.0)


## Плавный шум по времени (−1…1): покачивания, которые не повторяются по кругу.
static func wobble(t: float, seed_value: float) -> float:
	return (sin(t * 1.0 + seed_value * 6.3) + 0.6 * sin(t * 1.73 + seed_value * 11.1)
			+ 0.35 * sin(t * 2.71 + seed_value * 3.7)) / 1.95


## Значение по ключам [[t, v], …] с плавным ходом между ними; v — число, Vector2 или Color.
static func track(t: float, keys: Array) -> Variant:
	if t <= float(keys[0][0]):
		return keys[0][1]
	for k in range(1, keys.size()):
		if t < float(keys[k][0]):
			var u: float = ramp(t, float(keys[k - 1][0]), float(keys[k][0]))
			return lerp(keys[k - 1][1], keys[k][1], u)
	return keys[keys.size() - 1][1]
