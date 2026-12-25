extends "res://tools/video/star3_geo.gd"
## Кисти декораций «Звёздного зёрнышка 3» (docs/video_star_seed_3.md).
##
## Фигуры рисуются гладкими контурами, а пиксельными их делает малый кадр сцены (star3_play.gd:
## 640×360 точек, каждая — 3×3 точки ролика). Поэтому суставы, пряди и складки можно поворачивать и
## гнуть свободно: сетка пикселей у всего кадра одна.
##
## Pen собирает части одной фигуры и рисует их вместе: сначала общий тёмный контур, потом заливку —
## между плечом и рукавом не остаётся лишней черты. Brush помнит положение фигуры и свет на ней.

const GEO: GDScript = preload("res://tools/video/star3_geo.gd")


class Pen:
	var b: Brush
	var edge: Color = Color("#120C22")
	var width: float = 1.0
	var items: Array = []

	func _init(brush: Brush, edge_color: Color = Color("#120C22"), edge_width: float = 1.0) -> void:
		b = brush
		edge = edge_color
		width = edge_width

	func oval(p: Vector2, rx: float, ry: float, col: Color, rot: float = 0.0) -> Pen:
		items.append(["poly", GEO.ellipse(p, rx, ry, rot), col])
		return self

	func poly(pts: PackedVector2Array, col: Color) -> Pen:
		items.append(["poly", pts, col])
		return self

	## Сужающаяся палочка со скруглёнными концами: рука, палец, нога.
	func limb(p: Vector2, q: Vector2, rp: float, rq: float, col: Color) -> Pen:
		items.append(["tube", PackedVector2Array([p, q]), PackedFloat32Array([rp, rq]), col])
		return self

	## Лента по точкам, толщина плавно идёт от r0 к r1.
	func ribbon(pts: PackedVector2Array, r0: float, r1: float, col: Color) -> Pen:
		var radii: PackedFloat32Array = PackedFloat32Array()
		for k in pts.size():
			radii.append(lerpf(r0, r1, float(k) / maxf(1.0, float(pts.size() - 1))))
		items.append(["tube", pts, radii, col])
		return self

	func tube(pts: PackedVector2Array, radii: PackedFloat32Array, col: Color) -> Pen:
		items.append(["tube", pts, radii, col])
		return self

	func flush() -> void:
		if edge.a > 0.0 and width > 0.0:
			for it in items:
				if it[0] == "poly":
					GEO.fill(b, it[1], edge)
					GEO.stroke_closed(b, it[1], edge, width)
				else:
					GEO.paint_tube(b, it[1], it[2], edge, width)
		for it in items:
			if it[0] == "poly":
				GEO.fill(b, it[1], it[2])
			else:
				GEO.paint_tube(b, it[1], it[2], it[3], 0.0)
		items.clear()


## Холст с положением фигуры: место, размер и поворот складываются, как у вложенных узлов. Краски проходят
## через k() — свет площадки (tint) и дымка дали (fog) ложатся на фигуру целиком. То, что светится само
## (глаза, экран), рисуют при lamp = true.
class Brush:
	var c: CanvasItem
	var xf: Transform2D = Transform2D.IDENTITY
	var zoom: float = 1.0
	var scale: float = 1.0
	var even: bool = true
	var tint: Color = Color.WHITE
	var fog: Color = Color("#20164A")
	var haze: float = 0.0
	var alpha: float = 1.0
	var lamp: bool = false
	var _stack: Array = []

	func _init(canvas: CanvasItem, world_zoom: float = 1.0) -> void:
		c = canvas
		zoom = world_zoom

	func push(at: Vector2, size: Vector2 = Vector2.ONE, turn: float = 0.0) -> Brush:
		return put(Transform2D(turn, size, 0.0, at))

	func put(local: Transform2D) -> Brush:
		_stack.append(xf)
		xf = xf * local
		_measure()
		return self

	func pop() -> Brush:
		xf = _stack.pop_back()
		_measure()
		return self

	func _measure() -> void:
		scale = sqrt(absf(xf.determinant()))
		even = absf(xf.x.length() - xf.y.length()) < 0.02 * scale and absf(xf.x.dot(xf.y)) < 0.02 * scale * scale

	## Одна точка малого кадра в местных единицах: толщина контура не зависит от размера фигуры.
	func px() -> float:
		return 1.0 / maxf(0.0001, scale * zoom)

	func light(new_tint: Color, new_fog: Color = Color("#20164A"), new_haze: float = 0.0) -> Brush:
		tint = new_tint
		fog = new_fog
		haze = new_haze
		return self

	func k(col: Color) -> Color:
		if lamp:
			return Color(col, col.a * alpha)
		var lit: Color = Color(minf(1.0, col.r * tint.r), minf(1.0, col.g * tint.g), minf(1.0, col.b * tint.b),
				col.a * alpha)
		if haze > 0.0:
			lit = Color(lerpf(lit.r, fog.r, haze), lerpf(lit.g, fog.g, haze), lerpf(lit.b, fog.b, haze), lit.a)
		return lit

	func pen(edge: Color = Color("#120C22"), points: float = 1.0) -> Pen:
		return Pen.new(self, edge, points * px())
