extends "res://tools/video/star4_ink.gd"
## Реквизит четвёртой части «Звёздного зёрнышка» (docs/video_star_seed_4.md) — только то, чего нет в
## движке: кошачий глаз башни, рупор из стены, дыхание Морского кота, красные цветы-звёзды, пелена
## воспоминания и вспышка. Стены, полы, вода, башня и сад — из блоков игры, их здесь нет.

const EYE_BALL: Array = [Color("#4C6CEC"), Color("#1A34A0"), Color("#0C1A5C")]
const EYE_FIRE: Array = [Color("#FFB05A"), Color("#F23E1E"), Color("#8E1A14"), Color("#4A0C12")]
const LEAF: Array = [Color("#4E8A4A"), Color("#2C5A34"), Color("#173622")]


# ------------------------------------------------------------------ ГЛАЗ БАШНИ

## Кошачий глаз в круглом проёме, башня вокруг — из блоков: at — середина; big 1 — рисунок для наезда.
## gx, gy (−1…1) — куда глядит, lid 0…1 — веко.
func _paint_eye(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	if a.v("big") > 0.5:
		cv.draw_texture(_bake("eye_big", Rect2(-76, -66, 152, 134), _eye_big_art), Vector2(-76.0, -66.0))
		_live_eye(cv, a, Vector2.ZERO, 56.0, 50.0, Vector2(34.0, 20.0))
	else:
		cv.draw_texture(_bake("eye", Rect2(-28, -28, 56, 56), _eye_art), Vector2(-28.0, -28.0))
		_live_eye(cv, a, Vector2.ZERO, 20.0, 20.0, Vector2(12.0, 7.0))


func _glow_eye(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	if a.v("big") > 0.5:
		for k in 3:
			_disc(cv, Vector2(a.v("gx") * 23.0, a.v("gy") * 26.0), 24.0 + float(k) * 9.0, 14.0 + float(k) * 7.0,
					Color(Color("#FF4A22"), 0.10 + 0.02 * sin(a.age * 2.0)))
	else:
		_disc(cv, Vector2(a.v("gx") * 7.0, a.v("gy") * 8.0), 11.0, 7.0, Color(Color("#FF5A2A"), 0.26 + 0.04 * sin(a.age * 1.7)))


func _eye_art(s: Sketch) -> void:
	var c: PixelCanvas = _raw(s)
	c.draw_circle(Vector2.ZERO, 26.0, LILAC[2])
	c.draw_circle(Vector2.ZERO, 24.0, NIGHT_INK)
	_form(s, func(m: PixelCanvas) -> void: m.draw_circle(Vector2.ZERO, 20.0, Color.WHITE), EYE_BALL, NIGHT_INK, 6, 2)


func _eye_big_art(s: Sketch) -> void:
	var c: PixelCanvas = _raw(s)
	_egg(c, Vector2(0.0, 1.0), 74.0, 64.0, LILAC[2])
	_egg(c, Vector2(1.0, 3.0), 71.0, 61.0, Color("#A48EC8"))
	_egg(c, Vector2.ZERO, 66.0, 57.0, NIGHT_INK)
	_form(s, func(m: PixelCanvas) -> void: _egg(m, Vector2.ZERO, 57.0, 51.0, Color.WHITE), EYE_BALL, NIGHT_INK, 12, 3)
	_patch(s, _bend(_pts([-44, -22, -34, -36, -20, -44, -24, -38, -34, -28, -41, -14])), Color("#7C96FF"), EYE_BALL)


## Живой кошачий глаз на шаре: миндалина уходит за край проёма, когда он закатывается; зрачок — щёлкой.
func _live_eye(cv: CanvasItem, a: Actor, mid: Vector2, rx: float, ry: float, almond: Vector2) -> void:
	var gx: float = clampf(a.v("gx"), -1.0, 1.0)
	var gy: float = clampf(a.v("gy"), -1.0, 1.0)
	var hub: Vector2 = mid + Vector2(gx * rx * 0.42, gy * ry * 0.52)
	var squash: float = 1.0 - 0.45 * absf(gy)
	var lid: float = maxf(a.v("lid"), _blink(a) * 0.9)
	var half: Vector2 = Vector2(almond.x * (1.0 - 0.3 * absf(gx)), maxf(1.0, almond.y * squash * (1.0 - lid)))
	for y in range(int(hub.y - half.y) - 2, int(hub.y + half.y) + 3):
		var ball: float = (float(y) + 0.5 - mid.y) / ry
		if absf(ball) >= 1.0:
			continue
		var edge: float = rx * sqrt(1.0 - ball * ball) - 1.0
		for ring in 3:
			var grow: float = [2.0, 0.0, -half.x * 0.34][ring]
			var t: float = (float(y) + 0.5 - hub.y) / (half.y + minf(grow, 0.0) * half.y / half.x + maxf(grow, 0.0))
			if absf(t) >= 1.0:
				continue
			var wide: float = (half.x + grow) * sqrt(1.0 - absf(t))
			var left: float = roundf(maxf(hub.x - wide, mid.x - edge))
			var right: float = roundf(minf(hub.x + wide, mid.x + edge))
			if right > left:
				cv.draw_rect(Rect2(left, float(y), right - left, 1.0), [EYE_FIRE[2], EYE_FIRE[1], EYE_FIRE[0]][ring])
		var slit: float = roundf(half.x * 0.17 * (1.0 - absf((float(y) + 0.5 - hub.y) / half.y)) + 0.4)
		if slit > 0.0 and absf(float(y) + 0.5 - hub.y) < half.y - 0.5 and hub.x + slit < mid.x + edge and hub.x - slit > mid.x - edge:
			cv.draw_rect(Rect2(roundf(hub.x) - slit, float(y), slit * 2.0, 1.0), EYE_FIRE[3])
	# Блик на шаре: он выпуклый.
	_fill(cv, [Rect2((mid + Vector2(-rx * 0.55, -ry * 0.62)).round(), Vector2(maxf(2.0, roundf(rx * 0.16)), maxf(1.0, roundf(ry * 0.08))))], Color("#C8D8FF"))
	_fill(cv, [Rect2((mid + Vector2(-rx * 0.66, -ry * 0.46)).round(), Vector2(maxf(1.0, roundf(rx * 0.07)), maxf(1.0, roundf(ry * 0.12))))], Color("#8CA8FF"))


# ------------------------------------------------------------------ РУПОР

## Рупор в стене: at — середина. out 0…1 — выехал; turn — поворот белого раструба, ° ; wave — звук.
func _paint_horn(cv: CanvasItem, a: Actor) -> void:
	var out: float = clampf(a.v("out"), 0.0, 1.0)
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	# Пока он в стене, виден только контур плитки.
	if out <= 0.02:
		for line in [Rect2(-24.0, -24.0, 48.0, 2.0), Rect2(-24.0, 22.0, 48.0, 2.0), Rect2(-24.0, -24.0, 2.0, 48.0), Rect2(22.0, -24.0, 2.0, 48.0)]:
			cv.draw_rect(line, Color("#1C1E1C"))
		return
	var by: Vector2 = (Vector2(-12.0, 9.0) * out).round()
	cv.draw_rect(Rect2(-25.0, -25.0, 50.0, 50.0), Color("#141614"))
	cv.draw_colored_polygon(_pts([-20, 26, 26, 26, 30 + by.x * 0.2, 44 * out + 26 * (1.0 - out), -30 + by.x, 44 * out + 26 * (1.0 - out)]), Color(0.0, 0.0, 0.0, 0.35 * out))
	for k in int(absf(by.x)):
		var step: Vector2 = by * float(k) / absf(by.x)
		cv.draw_rect(Rect2((Vector2(-24.0, -24.0) + step).round(), Vector2(48.0, 48.0)), Color("#8E3E14") if k % 4 != 3 else Color("#6A2C0E"))
	cv.draw_texture(_bake("horn", Rect2(-26, -26, 52, 52), _horn_art), Vector2(-26.0, -26.0) + by)
	# Белый раструб: поворачивается, пока говорит.
	var way: Vector2 = Vector2.from_angle(deg_to_rad(a.v("turn"))) * Vector2(5.0, 3.0)
	for k in 5:
		var spot: Vector2 = (by + way * float(k) * 0.32).round()
		var r: float = 2.0 + float(k) * 0.8
		cv.draw_rect(Rect2(spot - Vector2(r, r - 1.0), Vector2(r * 2.0, r * 2.0 - 2.0)), Color("#B8B0B4") if k < 4 else Color("#FFFFFF"))
		cv.draw_rect(Rect2(spot - Vector2(r - 1.0, r), Vector2(r * 2.0 - 2.0, r * 2.0)), Color("#B8B0B4") if k < 4 else Color("#FFFFFF"))
	cv.draw_rect(Rect2((by + way * 1.5).round() - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color("#3A1A10"))


func _glow_horn(cv: CanvasItem, a: Actor) -> void:
	if a.v("wave") <= 0.01:
		return
	_place(cv, a.at + Vector2(-12.0, 9.0) * clampf(a.v("out"), 0.0, 1.0), a.face, a.v("zoom", 1.0))
	for k in 4:
		var life: float = fposmod(a.age * 0.9 + float(k) * 0.25, 1.0)
		_loop(cv, Vector2.ZERO, 26.0 + life * 56.0, 26.0 + life * 56.0, Color(Color("#FFE2B0"), a.v("wave") * 0.55 * (1.0 - life)), 0.0, TAU, 2.0)


func _horn_art(s: Sketch) -> void:
	var c: PixelCanvas = _raw(s)
	c.draw_rect(Rect2(-25, -25, 50, 50), Color("#33120A"))
	# Рамка: оранжевые и белые куски, как у спасательного круга.
	for y in range(-24, 24):
		for x in range(-24, 24):
			var side: int = maxi(absi(x * 2 + 1), absi(y * 2 + 1)) / 2
			if side < 15:
				continue
			var along: int = x if absi(y * 2 + 1) >= absi(x * 2 + 1) else y
			var white: bool = absi(along) > 6 and absi(along) < 15
			var ink: Color = Color("#F4EDE4") if white else Color("#F2742A")
			if side >= 23 or side == 15:
				ink = ink.darkened(0.28)
			elif x + y < -20:
				ink = ink.lightened(0.18)
			c._span(y, x, x, ink)
	# Раструб внутрь: четыре грани к чёрной дырке.
	for ring in 10:
		var r: float = 15.0 - float(ring)
		var fade: float = float(ring) * 0.055
		c.draw_rect(Rect2(-r, -r, r * 2.0, 1.0), Color("#8E3A12").darkened(fade))
		c.draw_rect(Rect2(-r, r - 1.0, r * 2.0, 1.0), Color("#FFA050").darkened(fade))
		c.draw_rect(Rect2(-r, -r, 1.0, r * 2.0), Color("#C8581C").darkened(fade))
		c.draw_rect(Rect2(r - 1.0, -r, 1.0, r * 2.0), Color("#E06A24").darkened(fade))
	c.draw_rect(Rect2(-5, -5, 10, 10), Color("#1A0A08"))


# ------------------------------------------------------------------ ЦВЕТЫ

## Красные цветы-звёзды: at — низ; kindof 0–2 — какой куст.
func _paint_bloom(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at + Vector2(roundf(sin(a.age * 1.1 + a.at.x * 0.2) * 0.8), 0.0), a.face, a.v("zoom", 1.0))
	var n: int = int(a.v("kindof"))
	cv.draw_texture(_bake("bloom_%d" % n, Rect2(-22, -44, 44, 46), _bloom_art.bind(n)), Vector2(-22.0, -44.0))


func _bloom_art(s: Sketch, n: int) -> void:
	var heads: Array = [[[-9, -20, 8], [7, -30, 9], [12, -13, 6]], [[-4, -32, 9], [9, -20, 8], [-13, -14, 6]], [[0, -26, 10], [-12, -18, 7], [13, -22, 7]]][n]
	for one in heads:
		_stroke_free(s, _bend(_pts([one[0] * 0.2, 0, one[0] * 0.5, one[1] * 0.4, one[0], one[1]]), false, 6), LEAF[1], 2.0)
	for i in 7:
		var x: float = (_rnd(i, 3.0 + float(n)) - 0.5) * 30.0
		_body(s, _bend(_pts([x * 0.3, 0, x * 0.7 - 3.0, -7 - _rnd(i, 5.0) * 8.0, x, -12 - _rnd(i, 5.0) * 10.0, x * 0.8 + 3.0, -6])), LEAF, NIGHT_INK, 1, 1)
	for one in heads:
		var mid: Vector2 = Vector2(one[0], one[1])
		var r: float = float(one[2])
		for k in 7:
			var way: Vector2 = Vector2.from_angle(TAU * float(k) / 7.0 + float(one[2]))
			_body(s, PackedVector2Array([mid + way.orthogonal() * r * 0.34, mid + way * r, mid - way.orthogonal() * r * 0.34]),
					[Color("#FF8A5A"), Color("#E83A24"), Color("#A01E1C")], Color("#3A0E14"), 1, 1)
		_form(s, func(c: PixelCanvas) -> void: c.draw_circle(mid, r * 0.42, Color.WHITE), [Color("#FF8A5A"), Color("#E83A24"), Color("#A01E1C")], NO_LINE, 1, 1)
		s.dab(Rect2(mid - Vector2(2, 2), Vector2(3, 3)), Color("#FFD060"))


## Линия по пустому месту: стебли и стволы рисуются раньше тела, _stroke их бы не увидел.
func _stroke_free(s: Sketch, pts: PackedVector2Array, col: Color, thick: float) -> void:
	_raw(s).draw_polyline(pts, col, thick)


# ------------------------------------------------------------------ ДЫХАНИЕ

## Лилово-розовое облачко: at — откуда выдыхают, aim — куда, °; long — как далеко, grow 0…1.
func _paint_breath(cv: CanvasItem, a: Actor) -> void:
	var grow: float = clampf(a.v("grow"), 0.0, 1.0)
	if grow <= 0.0:
		return
	var way: Vector2 = Vector2.from_angle(deg_to_rad(a.v("aim", 180.0)))
	var long: float = a.v("long", 80.0)
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	for i in 44:
		var t: float = float(i) / 43.0
		if t > grow:
			break
		var far: float = pow(t, 0.8) * long
		var off: float = (_rnd(i, 2.4) - 0.5) * far * 0.62 + sin(a.age * 2.2 + float(i)) * 1.5
		var p: Vector2 = (way * far + way.orthogonal() * off).round()
		var r: float = roundf(2.0 + far * 0.13 + _rnd(i, 7.1) * 3.0)
		var fade: float = a.v("lit", 1.0) * (0.72 - 0.35 * t)
		_disc(cv, p, r, r * 0.86, Color([Color("#C89AF0"), Color("#F0A8D8"), Color("#9A78E0"), Color("#F6D4F0")][i % 4], fade))
		_disc(cv, p + Vector2(-r * 0.3, -r * 0.3).round(), r * 0.45, r * 0.4, Color(Color("#FBEAFF"), fade * 0.7))


# ------------------------------------------------------------------ ПОВЕРХ КАДРА

## Звезда вспыхивает крестом и заливает кадр: at — где она, grow 0…1.
func _paint_flash(cv: CanvasItem, a: Actor) -> void:
	var grow: float = a.v("grow")
	if grow <= 0.0:
		return
	var f: Rect2 = _frame()
	var px: float = maxf(1.0, roundf(f.size.x / 320.0))
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE * px)
	var ray: float = roundf(6.0 + 190.0 * grow * grow)
	for k in 5:
		var w: float = roundf((5.0 - float(k)) * (0.6 + 2.6 * grow))
		var long: float = roundf(ray * (0.4 + 0.15 * float(k)))
		_fill(cv, [Rect2(-long, -w * 0.5, long * 2.0, w), Rect2(-w * 0.5, -long, w, long * 2.0)], Color(Color("#C8D4FF"), 0.25 + 0.15 * float(k)))
	_disc(cv, Vector2.ZERO, 4.0 + 40.0 * grow, 4.0 + 40.0 * grow, Color(Color("#C8D4FF"), 0.35))
	_disc(cv, Vector2.ZERO, 2.0 + 24.0 * grow, 2.0 + 24.0 * grow, Color.WHITE)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if grow > 0.55:
		cv.draw_rect(f.grow(8.0), Color(1.0, 1.0, 1.0, clampf((grow - 0.55) / 0.4, 0.0, 1.0)))


## Воспоминание: тёплая пелена, светлые края ступенями и пылинки света.
func _paint_veil(cv: CanvasItem, a: Actor) -> void:
	var f: Rect2 = _frame()
	var lit: float = a.v("lit", 1.0)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	cv.draw_rect(f.grow(8.0), Color(Color("#FFD9A0"), 0.16 * lit))
	var edge: float = minf(f.size.x, f.size.y) * 0.16
	for k in 6:
		var by: float = edge * float(k + 1) / 6.0
		var tint: Color = Color(Color("#FFF2DC"), 0.17 * lit)
		cv.draw_rect(Rect2(f.position, Vector2(f.size.x, by)), tint)
		cv.draw_rect(Rect2(f.position.x, f.end.y - by, f.size.x, by), tint)
		cv.draw_rect(Rect2(f.position, Vector2(by, f.size.y)), tint)
		cv.draw_rect(Rect2(f.end.x - by, f.position.y, by, f.size.y), tint)
	for i in 24:
		var life: float = fposmod(a.age * (0.06 + 0.05 * _rnd(i, 2.4)) + _rnd(i, 5.5), 1.0)
		var p: Vector2 = Vector2(f.position.x + f.size.x * _rnd(i, 8.2), lerpf(f.end.y, f.position.y, life)).round()
		cv.draw_rect(Rect2(p, Vector2(2.0, 2.0)), Color(Color("#FFF6E0"), 0.8 * lit * sin(life * PI)))
	if lit > 1.0:
		cv.draw_rect(f.grow(8.0), Color(Color("#FFF6E8"), clampf(lit - 1.0, 0.0, 1.0)))
