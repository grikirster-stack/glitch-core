extends "res://tools/video/star_shorts_folk.gd"
## Актёры шортсов «Физика с котиками Мурры» (tools/video/physics_shorts_director.py): те же котики и
## приказы, что в шортсах «Звёздного зёрнышка», и реквизит опытов серии. Реквизит нарисован так же, как
## в выпусках (tools/video/film_fx.gd: катушка, лампочка, магнит — те же цвета и контур), чтобы шортс
## и выпуск выглядели одним миром. Настоящее в кадре — блоки игры (лава, камень, брёвна, «янтарь»,
## ёлка игры); ведро, вода, клубок, гирлянда, магниты, пила, катушка и приборы — рисунок.

const WOOD: Array = [Color("#C08A55"), Color("#A0703F"), Color("#7A5232")]        ## клёпки ведра, ручки
const HOOP: Color = Color("#6A7080")                                               ## обручи и дужка
const WATER_T: Array = [Color("#A8E6FF"), Color("#4AA6E0"), Color("#1F5FA6")]      ## вода: блик, тело, край
const YARN: Array = [Color("#FFC2CF"), Color("#FF9DB0"), Color("#E8607A"), Color("#B83A5A")]   ## клубок
const COPPER: Color = Color("#D9783C")       ## медь проводов и витков (film_fx)
const AMBER: Color = Color("#FFC48A")
const POLE_N: Color = Color("#F27464")       ## северный полюс — красный, как в выпусках
const POLE_S: Color = Color("#509EE0")       ## южный — синий
const CREAM_HI: Color = Color("#FFF4EA")
const STEEL: Color = Color("#C8CED8")
const STEEL_D: Color = Color("#7A8290")
const GLASS_T: Color = Color(0.314, 0.62, 0.878, 0.23)
const BULBS: Array = [Color("#F27464"), Color("#FFD75A"), Color("#7FE07A"), Color("#6CB8F0")]
const SOCKET: Color = Color("#3A3040")
const ZAP: Array = [Color("#FFFFFF"), Color("#8CEBFF"), Color("#4A7AE0")]
const STEAM: Array = [Color("#FFFFFF"), Color("#E4E8F0"), Color("#C4CAD8")]
const CELL_BOX: Color = Color("#3E4458")     ## батарейка гирлянды
const FIR_KIND: String = "fir_low"
## Шёрстка дыбом: [x, y, dx, dy, от чего] — от верха головы (0) или тела (1), в px рисунка котика.
const FLUFF: Array = [
	[-1.0, 0.0, 0.0, -1.0, 0], [-6.0, 2.0, -1.0, -1.0, 0], [-6.0, 6.0, -1.0, 0.0, 0], [-6.0, 9.0, -1.0, 1.0, 0],
	[6.0, 2.0, 1.0, -1.0, 0], [-4.0, 2.0, -1.0, 0.0, 1], [-4.0, 5.0, -1.0, 0.0, 1], [-4.0, 8.0, -1.0, 1.0, 1],
	[3.0, 6.0, 1.0, 0.0, 1], [3.0, 9.0, 1.0, 1.0, 1],
]


# ------------------------------------------------------------------ КОТИКИ

## Котик шортсов зёрнышка (look, sit, walk, mood, gape, wet…) и ещё: arms 6 — передняя лапка прямо
## тянется к точке (hx, hy), arms 7 — обе лапки: ближняя к (hx, hy), дальняя к (kx, ky). Точки — px от
## ступней: hx вперёд по взгляду, hy вверх с минусом. Лапка прямая, без локтя: так она не выгнется не в
## ту сторону. puff 0…1 — шёрстка дыбом (наэлектризовался): шерстинки торчат, хвост пушится.
func _paint_cat(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var look: int = int(a.v("look", LOOK_ZEL))
	var fur: Color = Avatar.cat_coat(look)["base"]
	var wet: float = a.v("wet")
	var style: Dictionary = {"shadow": false}
	if wet > 0.01:
		style["tint"] = Color("#3A6E9A")
		style["tint_k"] = 0.34 * wet
		fur = fur.lerp(style["tint"], 0.34 * wet)
	var sit: bool = a.v("sit") > 0.5
	var turn: Transform2D = Transform2D(deg_to_rad(a.v("tilt")) * float(a.face),
			Vector2(float(a.face) * a.v("wide", 1.0), a.v("tall", 1.0)) * a.v("zoom", 1.0), 0.0,
			(a.at - Vector2(0.0, a.v("hop"))).round())
	turn = turn.translated_local(Vector2(0.0, -8.0 if sit else -11.0)).rotated_local(deg_to_rad(a.v("spin")))
	cv.draw_set_transform_matrix(turn)
	var pose: int = Avatar.POSE_SIT if sit else Avatar.POSE_STAND
	var lay: Dictionary = Avatar.layout(look, 1, a.phase * TAU, a.age, a.v("walk"), a.v("air") > 0.5,
			a.v("work") > 0.5, pose)
	var arms: int = int(roundf(a.v("arms")))
	var by: float = (lay["torso"] as Rect2).position.y
	var puff: float = a.v("puff")
	var lift: float = 8.0 if sit else 11.0
	var paw: Vector2 = Vector2(a.v("hx", 9.0), a.v("hy", -12.0) + lift)
	var back: Vector2 = Vector2(a.v("kx", 7.0), a.v("ky", -12.0) + lift)
	if arms > 0 or puff > 0.01:
		lay = lay.duplicate()
	if arms > 0:
		# Свои лапки: нарисованные игрой прячем за тело.
		lay["arm"] = Rect2(0.0, by + 4.0, 1.0, 1.0)
		lay["glove"] = Rect2(0.0, by + 5.0, 1.0, 1.0)
		lay["arm_over"] = false
		if arms == 2 or arms == 4 or arms == 7:
			lay["arm_back"] = Rect2(-2.0, by + 3.0, 1.0, 1.0)
	if puff > 0.01:
		var grow: float = roundf(puff * 1.4)
		if grow > 0.0:
			var tail: Array = []
			for r in lay["tail"]:
				tail.append((r as Rect2).grow(grow))
			lay["tail"] = tail
		_fluff(cv, a, lay, fur, puff)
	if arms == 2:
		_limb(cv, [Rect2(-11.0, by + 1.0, 8.0, 3.0), Rect2(-12.0, by - 3.0, 3.0, 6.0)],
				Rect2(-12.0, by - 6.0, 3.0, 4.0), fur.darkened(0.12), true)
	elif arms == 7:
		_reach(cv, Vector2(1.0, by + 2.0), back, fur.darkened(0.15))
	Avatar.draw(cv, lay, look, style)
	_mood(cv, a, lay, fur)
	match arms:
		1, 2:
			_limb(cv, [Rect2(4.0, by + 1.0, 8.0, 3.0), Rect2(9.0, by - 3.0, 3.0, 6.0)],
					Rect2(9.0, by - 6.0, 3.0, 4.0), fur, true)
		3:
			var stroke: float = roundf(sin(a.age * a.v("beat", 11.0)) * a.v("swing", 2.0))
			_limb(cv, [Rect2(4.0, by + 1.0, 7.0, 3.0)], Rect2(11.0, by - 1.0 + stroke, 3.0, 5.0), fur, false)
		4:
			_limb(cv, [Rect2(4.0, by + 1.0, 4.0, 4.0)], Rect2(5.0, by - 4.0, 3.0, 5.0), fur, false)
			_limb(cv, [Rect2(-7.0, by + 1.0, 3.0, 4.0)], Rect2(-6.0, by - 4.0, 3.0, 5.0), fur, false)
		5:
			_limb(cv, [Rect2(4.0, by + 2.0, 5.0, 3.0)], Rect2(8.0, by + 4.0, 3.0, 4.0), fur, false)
		6, 7:
			_reach(cv, Vector2(4.0, by + 2.0), paw, fur)
	if puff > 0.3:
		_crackle(cv, a, lay, puff)
	if wet > 0.3:
		for i in 5:
			var k: float = fposmod(a.age * 1.4 + float(i) * 0.23, 1.0)
			_fill(cv, [Rect2(Vector2(-7.0 + float(i) * 3.4, -1.0 + k * k * 13.0).round(), Vector2(1.0, 2.0))], DROP[i % 2])


## Прямая лапка от плеча from к ладошке to (px рисунка котика): шерсть с контуром, подушечка у края.
func _reach(cv: CanvasItem, from: Vector2, to: Vector2, fur: Color) -> void:
	var rects: Array = []
	var steps: int = maxi(1, ceili(from.distance_to(to) / 1.5))
	for i in steps + 1:
		var p: Vector2 = from.lerp(to, float(i) / float(steps)).round()
		rects.append(Rect2(p - Vector2(1.0, 1.0), Vector2(3.0, 3.0)))
	var hand: Rect2 = Rect2(to.round() - Vector2(2.0, 2.0), Vector2(4.0, 4.0))
	rects.append(hand)
	_part(cv, rects, fur)
	var tip: float = hand.end.x - 1.0 if to.x >= from.x else hand.position.x
	_fill(cv, [Rect2(tip, hand.position.y + 1.0, 1.0, 2.0)], PAD)


## Шерстинки дыбом: торчат из головы и тела, дрожат, пока шёрстка трещит. Рисуются до тела.
func _fluff(cv: CanvasItem, a: Actor, lay: Dictionary, fur: Color, puff: float) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y
	var by: float = (lay["torso"] as Rect2).position.y
	var tick: int = int(a.age * 12.0)
	var rects: Array = []
	for i in FLUFF.size():
		var s: Array = FLUFF[i]
		var base: Vector2 = Vector2(float(s[0]), float(s[1]) + (hy if int(s[4]) == 0 else by))
		var way: Vector2 = Vector2(float(s[2]), float(s[3]))
		var flick: float = 1.0 if puff > 0.2 and _rnd(i + tick * 7, 9.0) > 0.6 else 0.0
		var n: int = int(roundf(puff * (2.0 + 1.5 * _rnd(i, 5.0)) + flick))
		for j in n + 1:
			var tip: bool = j == n
			rects.append(Rect2(base + way * float(j), Vector2.ONE if tip else Vector2(2.0, 2.0)))
	if not rects.is_empty():
		_part(cv, rects, fur)


## Треск шёрстки: искорки у кончиков шерстинок.
func _crackle(cv: CanvasItem, a: Actor, lay: Dictionary, puff: float) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y
	var by: float = (lay["torso"] as Rect2).position.y
	var tick: int = int(a.age * 14.0)
	for i in 2:
		if _rnd(tick * 3 + i, 4.0) > puff * 0.8:
			continue
		var s: Array = FLUFF[int(_rnd(tick * 5 + i, 6.0) * float(FLUFF.size())) % FLUFF.size()]
		var root: Vector2 = Vector2(float(s[0]), float(s[1]) + (hy if int(s[4]) == 0 else by))
		var p: Vector2 = root + Vector2(float(s[2]), float(s[3])) * (3.0 + 2.0 * puff)
		_fill(cv, [Rect2(p.round() + Vector2(-1.0, 0.0), Vector2(3.0, 1.0)), Rect2(p.round() + Vector2(0.0, -1.0), Vector2(1.0, 3.0))], SPECK)
		_fill(cv, [Rect2(p.round(), Vector2.ONE)], Color.WHITE)


# ------------------------------------------------------------------ РОССЫПИ

## К россыпям шортсов зёрнышка: what 11 — пар (клубы растут, поднимаются и тают), what 12 — дуновение
## (комочки воздуха летят вперёд по взгляду и тают: котик дует).
func _burst(cv: CanvasItem, a: Actor) -> void:
	match int(a.v("what")):
		11:
			_steam(cv, a)
		12:
			_blow(cv, a)
		_:
			super(cv, a)


func _steam(cv: CanvasItem, a: Actor) -> void:
	var life: float = a.v("life", 1.4)
	var wide: float = a.v("wide", 14.0)
	var high: float = a.v("high", 30.0)
	var size: float = a.v("size", 1.0)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in int(a.v("count", 12.0)):
		var late: float = _rnd(i, 4.0) * 0.35 * life
		var k: float = (a.age - late) / (life * 0.65)
		if k < 0.0 or k >= 1.0:
			continue
		var side: float = _rnd(i, 1.0) * 2.0 - 1.0
		var p: Vector2 = a.at + Vector2(side * wide * (0.3 + 0.7 * k) + sin(k * 5.0 + float(i)) * 2.0,
				-high * k * (0.5 + 0.5 * _rnd(i, 2.0)))
		var r: float = (2.0 + 5.0 * k) * size * (0.7 + 0.6 * _rnd(i, 5.0))
		_disc(cv, p.round(), roundf(r), roundf(r * 0.8), Color(STEAM[i % 3], 0.7 * (1.0 - k)))


## Дуновение: комочки вылетают из at один за другим, летят на wide px по взгляду, расходятся на ±high px.
func _blow(cv: CanvasItem, a: Actor) -> void:
	var life: float = a.v("life", 0.8)
	var wide: float = a.v("wide", 18.0)
	var high: float = a.v("high", 4.0)
	var size: float = a.v("size", 1.0)
	var n: int = int(a.v("count", 6.0))
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in n:
		var late: float = float(i) / float(n) * 0.5 * life
		var k: float = (a.age - late) / (life * 0.5)
		if k < 0.0 or k >= 1.0:
			continue
		var p: Vector2 = a.at + Vector2(float(a.face) * wide * k, (_rnd(i, 3.0) * 2.0 - 1.0) * high * k)
		var r: float = roundf((1.0 + 2.0 * k) * size)
		_disc(cv, p.round(), r, r, Color(STEAM[i % 2], 0.55 * (1.0 - k)))


# ------------------------------------------------------------------ ПОМОЩНИКИ РИСУНКА

## Те же приёмы, что у реквизита выпусков (film_fx.gd, ExperimentSprite), на пиксельном холсте.
static func _pc_box(pc: PixelCanvas, rect: Rect2, col: Color) -> void:
	pc.draw_rect(rect.grow(1.0), OUT)
	pc.draw_rect(rect, col)


static func _pc_stroke(pc: PixelCanvas, pts: PackedVector2Array, col: Color, width: float = 1.0) -> void:
	pc.draw_polyline(pts, OUT, width + 2.0)
	pc.draw_polyline(pts, col, width)


static func _pc_face(pc: PixelCanvas, pts: PackedVector2Array, col: Color) -> void:
	pc.draw_colored_polygon(pts, col)
	var edge: PackedVector2Array = pts.duplicate()
	edge.append(pts[0])
	pc.draw_polyline(edge, OUT)


static func _pc_ellipse(center: Vector2, radii: Vector2, tilt: float = 0.0, a: float = 0.0, b: float = TAU) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	var steps: int = maxi(4, ceili(absf(b - a) * maxf(radii.x, radii.y) / 1.5))
	for j in range(steps + 1):
		var p: Vector2 = Vector2.from_angle(lerpf(a, b, float(j) / float(steps))) * radii
		pts.append(center + p.rotated(tilt))
	return pts


## Точки дуги провода от a к b, провисающей на sag px.
static func _sag(from: Vector2, to: Vector2, sag: float, n: int = 10) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for i in n + 1:
		var s: float = float(i) / float(n)
		pts.append(from.lerp(to, s) + Vector2(0.0, 4.0 * sag * s * (1.0 - s)))
	return pts


# ------------------------------------------------------------------ ЛАВА: ВЕДРО И ВОДА

## Деревянное ведёрко с водой: at — где лапка держит дужку, tip — наклон, °; full — есть ли вода.
func _paint_bucket(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("tip")) * float(a.face), Vector2(float(a.face), 1.0))
	var pc: PixelCanvas = PixelCanvas.live(cv)
	_pc_stroke(pc, PackedVector2Array([Vector2(-5.0, 5.0), Vector2(-4.0, 1.0), Vector2(-1.0, 0.0), Vector2(1.0, 0.0),
			Vector2(4.0, 1.0), Vector2(5.0, 5.0)]), HOOP)
	_pc_face(pc, PackedVector2Array([Vector2(-6.0, 4.0), Vector2(6.0, 4.0), Vector2(5.0, 14.0), Vector2(-5.0, 14.0)]), WOOD[1])
	pc.draw_rect(Rect2(-5.0, 5.0, 2.0, 8.0), WOOD[0])
	pc.draw_rect(Rect2(-1.0, 5.0, 1.0, 9.0), WOOD[2])
	pc.draw_rect(Rect2(3.0, 5.0, 1.0, 8.0), WOOD[2])
	pc.draw_rect(Rect2(-6.0, 6.0, 12.0, 1.0), HOOP)
	pc.draw_rect(Rect2(-5.0, 11.0, 10.0, 1.0), HOOP)
	if a.v("full") > 0.5:
		pc.draw_rect(Rect2(-5.0, 4.0, 10.0, 1.0), WATER_T[1])
		pc.draw_rect(Rect2(-3.0, 4.0, 2.0, 1.0), WATER_T[0])
	else:
		pc.draw_rect(Rect2(-5.0, 4.0, 10.0, 1.0), WOOD[2])


## Струя воды по дуге от at к (x1, y1) высотой high px: видна от доли пути tail до head.
func _paint_water(cv: CanvasItem, a: Actor) -> void:
	var head: float = clampf(a.v("head", 1.0), 0.0, 1.0)
	var tail: float = clampf(a.v("tail"), 0.0, 1.0)
	if head <= tail + 0.01:
		return
	var goal: Vector2 = Vector2(a.v("x1"), a.v("y1"))
	var high: float = a.v("high", 24.0)
	var size: float = a.v("size", 3.0)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var blobs: Array = []
	var n: int = 16
	for i in n + 1:
		var k: float = float(i) / float(n)
		var s: float = lerpf(tail, head, k)
		var p: Vector2 = a.at.lerp(goal, s) + Vector2(0.0, -4.0 * high * s * (1.0 - s))
		blobs.append([p.round(), lerpf(1.5, size, k)])
	for b in blobs:
		_disc(cv, b[0], float(b[1]) + 1.0, float(b[1]) + 1.0, WATER_T[2])
	for b in blobs:
		_disc(cv, b[0], float(b[1]), float(b[1]), WATER_T[1])
	for b in blobs:
		if float(b[1]) >= 2.0:
			cv.draw_rect(Rect2((b[0] as Vector2) + Vector2(-1.0, -1.0), Vector2.ONE), WATER_T[0])
	var lead: Vector2 = blobs[blobs.size() - 1][0]
	for i in 4:
		var d: Vector2 = Vector2(_rnd(i, 3.0) * 8.0 - 4.0, _rnd(i, 7.0) * 6.0 - 5.0) * (0.6 + 0.4 * sin(a.age * 13.0 + float(i)))
		cv.draw_rect(Rect2((lead + d).round(), Vector2(1.0, 2.0)), WATER_T[0] if i % 2 == 0 else WATER_T[1])


# ------------------------------------------------------------------ МАЯТНИК: КЛУБОК

## Клубок на нитке: at — где нитка привязана к перекладине; len — длина нитки, px; ang — отклонение
## от отвеса, ° (плюс — вправо); r — радиус клубка; spin — поворот ниток на клубке, °.
func _paint_yarn(cv: CanvasItem, a: Actor) -> void:
	var ang: float = deg_to_rad(a.v("ang"))
	var r: float = a.v("r", 5.0)
	var top: Vector2 = a.at.round()
	var mid: Vector2 = (a.at + Vector2(sin(ang), cos(ang)) * a.v("len", 40.0)).round()
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	pc.draw_line(top, mid, YARN[3])
	pc.draw_rect(Rect2(top + Vector2(-1.0, -1.0), Vector2(3.0, 2.0)), YARN[3])
	var s: float = deg_to_rad(a.v("spin"))
	var along: Vector2 = Vector2(cos(s), sin(s))
	var ri: int = ceili(r)
	for y in range(-ri - 1, ri + 1):
		for x in range(-ri - 1, ri + 1):
			var q: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5)
			var d: float = q.length()
			if d > r + 1.0:
				continue
			var c: Color = OUT
			if d <= r:
				var band: int = posmod(floori((q.dot(along) + r) / 2.0), 2)
				c = YARN[1] if band == 0 else YARN[2]
				if q.x + q.y < -r * 0.85:
					c = YARN[0]
				elif q.x + q.y > r * 0.95:
					c = YARN[3]
			cv.draw_rect(Rect2(mid.x + float(x), mid.y + float(y), 1.0, 1.0), c)
	# Хвостик нитки.
	var end: Vector2 = mid + Vector2(along.y, -along.x) * r
	pc.draw_line(end, end + Vector2(2.0, 2.0), YARN[3])


## Звёздочки над головой после удара: at — середина, count — сколько, rx, ry — круг, spin — оборотов в с.
func _paint_dizzy(cv: CanvasItem, a: Actor) -> void:
	var n: int = int(a.v("count", 3.0))
	if a.v("seen", 1.0) < 0.05:
		return
	for i in n:
		var t: float = a.age * TAU * a.v("spin", 0.9) + TAU * float(i) / float(n)
		var p: Vector2 = a.at + Vector2(cos(t) * a.v("rx", 9.0), sin(t) * a.v("ry", 3.0))
		_sign(cv, "star", p, Color("#FFE45C"), OUT, 1.0)


# ------------------------------------------------------------------ ЯНТАРЬ: ИСКРА

## Искра с лапки на носик: зигзаг от at к (x1, y1), каждые 1/30 с новый. on — видна ли.
func _glow_zap(cv: CanvasItem, a: Actor) -> void:
	if a.v("on") < 0.5:
		return
	var goal: Vector2 = Vector2(a.v("x1"), a.v("y1"))
	var jitter: int = int(a.age * 30.0)
	var pts: PackedVector2Array = PackedVector2Array([a.at.round()])
	var side: Vector2 = (goal - a.at).orthogonal().normalized()
	var n: int = 4
	for i in range(1, n):
		var k: float = float(i) / float(n)
		pts.append((a.at.lerp(goal, k) + side * (_rnd(jitter * 5 + i, 2.0) * 5.0 - 2.5)).round())
	pts.append(goal.round())
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	pc.draw_circle(a.at, 3.5, Color(ZAP[1], 0.5))
	pc.draw_circle(goal, 3.5, Color(ZAP[1], 0.5))
	pc.draw_polyline(pts, Color(ZAP[2], 0.8), 3.0)
	pc.draw_polyline(pts, ZAP[1], 2.0)
	pc.draw_polyline(pts, ZAP[0], 1.0)


# ------------------------------------------------------------------ ЁЛКА С ГИРЛЯНДОЙ

## Ёлка игры (PixelFlora, ель Ёлочного леса) и на ней гирлянда: лампочки одна за другой на одном
## проводе от батарейки и обратно. at — земля под стволом; lit 0…1 — горит ли; gone — какой лампочки
## нет (−1 — все на месте; номер — с нижнего яруса слева направо).
func _paint_fir(cv: CanvasItem, a: Actor) -> void:
	var tree: Dictionary = PixelFlora.tree(FIR_KIND)
	_place(cv, a.at)
	cv.draw_texture(tree["body"], tree["at"])
	cv.draw_texture(tree["crown"], tree["at"])
	var g: Dictionary = _garland()
	var pc: PixelCanvas = PixelCanvas.live(cv)
	for path in g["wires"]:
		pc.draw_polyline(path, OUT, 2.0)
	for path in g["wires"]:
		pc.draw_polyline(path, Color("#4E8A3A"), 1.0)
	var gone: int = int(a.v("gone", -1.0))
	var bulbs: Array = g["bulbs"]
	for i in bulbs.size():
		var h: Vector2 = bulbs[i][0]
		_part(cv, [Rect2(h.x - 1.0, h.y, 2.0, 2.0)], SOCKET)
		if i != gone:
			var c: Color = BULBS[int(bulbs[i][1])]
			_part(cv, [Rect2(h.x - 1.0, h.y + 2.0, 3.0, 4.0)], c.darkened(0.45))
			_fill(cv, [Rect2(h.x - 1.0, h.y + 2.0, 1.0, 1.0)], c.darkened(0.15))
	# Батарейка: плюс сверху, минус сбоку.
	_place(cv, a.at)
	_pc_box(pc, Rect2(36.0, -10.0, 9.0, 10.0), CELL_BOX)
	pc.draw_rect(Rect2(36.0, -10.0, 9.0, 2.0), COPPER)
	pc.draw_rect(Rect2(38.0, -12.0, 2.0, 2.0), POLE_N)
	pc.draw_rect(Rect2(40.0, -6.0, 3.0, 1.0), CREAM_HI)
	pc.draw_rect(Rect2(41.0, -7.0, 1.0, 3.0), CREAM_HI)
	_sign(cv, "star", a.at + Vector2(0.0, -94.0), GOLD.darkened(0.25), OUT, 1.0)


func _glow_fir(cv: CanvasItem, a: Actor) -> void:
	var lit: float = clampf(a.v("lit"), 0.0, 1.0)
	if lit < 0.02:
		return
	var g: Dictionary = _garland()
	var gone: int = int(a.v("gone", -1.0))
	var bulbs: Array = g["bulbs"]
	_place(cv, a.at)
	for i in bulbs.size():
		if i == gone:
			continue
		var h: Vector2 = bulbs[i][0]
		var c: Color = BULBS[int(bulbs[i][1])]
		var pulse: float = 0.85 + 0.15 * sin(a.age * 3.0 + float(i) * 1.7)
		var glass: Rect2 = Rect2(h.x - 1.0, h.y + 2.0, 3.0, 4.0)
		cv.draw_rect(glass.grow(3.0), Color(c, 0.16 * lit * pulse))
		cv.draw_rect(glass.grow(1.0), Color(c, 0.45 * lit * pulse))
		cv.draw_rect(glass, Color(c.lightened(0.25), lit))
		cv.draw_rect(Rect2(h.x - 1.0, h.y + 2.0, 1.0, 1.0), Color(1.0, 1.0, 1.0, lit))
	var star: Vector2 = Vector2(0.0, -94.0)
	cv.draw_rect(Rect2(star - Vector2(7.0, 6.0), Vector2(15.0, 12.0)), Color(GOLD, 0.18 * lit))
	_sign(cv, "star", a.at + star, Color("#FFE45C"), OUT, 1.0)


## Провод гирлянды и крючки лампочек (px от земли под стволом): три яруса ёлки зигзагом снизу вверх,
## обратный провод — по левому краю и по земле к батарейке.
func _garland() -> Dictionary:
	if _arts.has("garland"):
		return _arts["garland"]
	var tiers: Array = PixelFlora.fir_tiers(FIR_KIND)
	var counts: Array = [6, 5, 4]
	var swags: Array = []
	var bulbs: Array = []
	for k in 3:
		var bottom: float = float(tiers[k][0]) + 1.0
		var hw: float = float(tiers[k][1])
		var y: float = bottom - 7.0
		var half: float = roundf(hw * (1.0 - 7.0 / 23.0) - 2.0)
		swags.append([Vector2(-half, y), Vector2(half, y)])
		for j in int(counts[k]):
			var s: float = (float(j) + 0.5) / float(counts[k])
			bulbs.append([Vector2(lerpf(-half, half, s), y + 16.0 * s * (1.0 - s)).round(), bulbs.size() % 4])
	var wires: Array = []
	var plus: Vector2 = Vector2(39.0, -12.0)
	var a0: Vector2 = swags[0][0]
	var b0: Vector2 = swags[0][1]
	var a1: Vector2 = swags[1][0]
	var b1: Vector2 = swags[1][1]
	var a2: Vector2 = swags[2][0]
	var b2: Vector2 = swags[2][1]
	wires.append(_sag(plus, b0, 2.0, 6))
	wires.append(_sag(b0, a0, 4.0, 14))
	wires.append(_sag(a0, a1, 1.0, 6))
	wires.append(_sag(a1, b1, 4.0, 12))
	wires.append(_sag(b1, b2, 1.0, 6))
	wires.append(_sag(b2, a2, 4.0, 10))
	var down: float = -float(tiers[0][1]) - 4.0
	wires.append(PackedVector2Array([a2, Vector2(down, a2.y + 10.0), Vector2(down, -2.0), Vector2(36.0, -2.0)]))
	var g: Dictionary = {"wires": wires, "bulbs": bulbs}
	_arts["garland"] = g
	return g


## Одна лампочка гирлянды в лапке: at — верх цоколя, tilt — наклон, °; c — цвет; lit — горит.
func _paint_bulb(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("tilt")), Vector2.ONE)
	var c: Color = BULBS[int(a.v("c")) % BULBS.size()]
	_part(cv, [Rect2(-1.0, 0.0, 2.0, 2.0)], SOCKET)
	_part(cv, [Rect2(-1.0, 2.0, 3.0, 4.0)], c.darkened(0.45))
	_fill(cv, [Rect2(-1.0, 2.0, 1.0, 1.0)], c.darkened(0.15))


# ------------------------------------------------------------------ МАГНИТ И ПИЛА

## Полосовой магнит на столе (как в выпуске M01B): at — низ середины; len, tall — размер, px;
## pieces — на сколько кусков распилен (1, 2, 4), was — сколько было до распила; gap — щель между
## кусками, px; fresh 0…1 — новые полюса растекаются от распила; cut 0…1 — глубина пропила (пока кусок
## один); flash — вспышка на распиле.
func _paint_magnet(cv: CanvasItem, a: Actor) -> void:
	var size: float = a.v("len", 32.0)
	var tall: float = a.v("tall", 6.0)
	var n: int = maxi(1, int(a.v("pieces", 1.0)))
	var was: int = maxi(1, int(a.v("was", float(n))))
	var gap: float = a.v("gap")
	var fresh: float = clampf(a.v("fresh", 1.0), 0.0, 1.0)
	var w: float = size / float(n)
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var lefts: Array = []
	for i in n:
		var x0: float = roundf(-size * 0.5 + float(i) * w + (float(i) - float(n - 1) * 0.5) * gap)
		lefts.append(x0)
		pc.draw_rect(Rect2(x0 - 1.0, -tall - 1.0, w + 2.0, tall + 2.0), OUT)
	for i in n:
		var x0: float = lefts[i]
		for col in int(w):
			var u: float = float(i) * w + float(col) + 0.5
			var c: Color = _pole(u, size, n)
			if was != n:
				var near: float = INF
				for j in range(1, n):
					var cut: float = float(j) * size / float(n)
					var old: bool = fmod(cut, size / float(was)) < 0.01 or fmod(cut, size / float(was)) > size / float(was) - 0.01
					if not old:
						near = minf(near, absf(u - cut))
				if near > fresh * w * 0.5:
					c = _pole(u, size, was)
			pc.draw_rect(Rect2(x0 + float(col), -tall, 1.0, tall), c)
		pc.draw_rect(Rect2(x0 + 1.0, -tall + 1.0, w - 2.0, 1.0), Color(CREAM_HI, 0.75))
	var cut_k: float = a.v("cut")
	if n == 1 and cut_k > 0.01:
		pc.draw_rect(Rect2(-1.0, -tall, 1.0, roundf(tall * cut_k)), OUT)
	var flash: float = a.v("flash")
	if flash > 0.02:
		cv.draw_rect(Rect2(-4.0, -tall - 4.0, 8.0, tall + 6.0), Color(1.0, 1.0, 1.0, 0.5 * flash))


## Цвет полюса в точке u бруска длины size, распиленного на n кусков: левая половина куска — красная.
static func _pole(u: float, size: float, n: int) -> Color:
	var w: float = size / float(n)
	return POLE_N if fmod(u, w) < w * 0.5 else POLE_S


## Ножовка: at — рукоятка (там лапка), tilt — наклон, °; полотно вперёд по взгляду.
func _paint_saw(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("tilt")) * float(a.face), Vector2(float(a.face), 1.0))
	var pc: PixelCanvas = PixelCanvas.live(cv)
	_pc_stroke(pc, PackedVector2Array([Vector2(3.0, -2.0), Vector2(5.0, -8.0), Vector2(25.0, -8.0), Vector2(25.0, -1.0)]), STEEL_D)
	_pc_box(pc, Rect2(3.0, -1.0, 23.0, 2.0), STEEL)
	for x in range(5, 25, 2):
		pc.draw_rect(Rect2(float(x), 1.0, 1.0, 1.0), STEEL_D)
	pc.draw_rect(Rect2(4.0, -1.0, 21.0, 1.0), CREAM_HI)
	_pc_box(pc, Rect2(-3.0, -3.0, 6.0, 5.0), WOOD[1])
	pc.draw_rect(Rect2(-3.0, -3.0, 6.0, 1.0), WOOD[0])


# ------------------------------------------------------------------ КАТУШКА, ЛАМПОЧКА, ПРИБОР

## Катушка с магнитом внутри (как в выпуске M10, film_fx.gd: _coil): at — середина; turns — витков;
## magnet — где магнит (−1…1 и дальше: 17 px на единицу). Дальние полувитки — за магнитом, ближние — перед ним.
func _paint_coil(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var turns: int = int(a.v("turns", 5.0))
	var edge: float = 2.0 * float(turns)
	_pc_stroke(pc, PackedVector2Array([Vector2(-edge, 8.5), Vector2(-edge - 5.0, 11.0), Vector2(-edge - 9.0, 11.0)]), COPPER)
	_pc_stroke(pc, PackedVector2Array([Vector2(edge, 8.5), Vector2(edge + 4.0, 11.0), Vector2(edge + 8.0, 11.0)]), AMBER)
	for layer in 2:
		if layer == 1 and a.v("bare") < 0.5:
			var x: float = roundf(17.0 * a.v("magnet", 1.0))
			_pc_box(pc, Rect2(x - 9.0, -3.0, 18.0, 6.0), POLE_N)
			pc.draw_rect(Rect2(x, -3.0, 9.0, 6.0), POLE_S)
			pc.draw_line(Vector2(x - 8.0, -2.0), Vector2(x + 7.0, -2.0), CREAM_HI)
		for i in turns:
			var cx: float = -edge + 4.0 * float(i)
			var pts: PackedVector2Array = _pc_ellipse(Vector2(cx, 0.0), Vector2(3.0, 8.5), 0.0,
					PI * (float(layer) + 0.5), PI * (float(layer) + 1.5))
			for j in pts.size():
				pts[j] = pts[j] + Vector2(2.0 * (float(layer) + float(j) / float(pts.size() - 1)), 0.0)
			_pc_stroke(pc, pts, AMBER if layer == 1 else COPPER, 2.0)


## Лампочка на цоколе (как в выпуске M10, film_fx.gd: _filament): at — низ цоколя; heat 0…1 — накал.
func _paint_lamp(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at + Vector2(0.0, -16.0))
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var heat: float = clampf(a.v("heat"), 0.0, 1.0)
	_pc_face(pc, _bulb_shape(), GLASS_T)
	pc.draw_polyline(PackedVector2Array([Vector2(-8.0, -6.0), Vector2(-8.0, -9.0), Vector2(-5.0, -12.0)]), CREAM_HI)
	pc.draw_line(Vector2(-3.0, 9.0), Vector2(-5.0, -4.0), STEEL)
	pc.draw_line(Vector2(3.0, 9.0), Vector2(5.0, -4.0), STEEL)
	_pc_stroke(pc, _filament_shape(), OUT.lerp(COPPER.lerp(CREAM_HI, heat * heat), heat))
	_pc_box(pc, Rect2(-5.0, 8.0, 10.0, 6.0), STEEL_D)
	for y in [9.0, 12.0]:
		pc.draw_line(Vector2(-5.0, y + 1.0), Vector2(4.0, y - 1.0), STEEL)
	_pc_box(pc, Rect2(-2.0, 15.0, 4.0, 1.0), COPPER)


## Свет лампочки: сияние вокруг нити, яркая нить; rays — лучи вокруг (дискотека).
func _glow_lamp(cv: CanvasItem, a: Actor) -> void:
	var heat: float = clampf(a.v("heat"), 0.0, 1.0)
	if heat < 0.02:
		return
	_place(cv, a.at + Vector2(0.0, -16.0))
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var mid: Vector2 = Vector2(0.0, -5.0)
	pc.draw_circle(mid, 5.0 + 10.0 * heat, Color(AMBER, 0.16 * heat))
	pc.draw_circle(mid, 3.0 + 6.0 * heat, Color(AMBER, 0.34 * heat))
	pc.draw_polyline(_filament_shape(), Color(COPPER.lerp(CREAM_HI, heat), heat), 1.0)
	var rays: float = clampf(a.v("rays"), 0.0, 1.0)
	if rays > 0.01:
		for i in 8:
			var turn: float = TAU * float(i) / 8.0 + a.age * 0.9
			var far: float = 15.0 + 5.0 * rays * (0.6 + 0.4 * sin(a.age * 11.0 + float(i) * 1.3))
			var way: Vector2 = Vector2.from_angle(turn)
			pc.draw_line(mid + way * 14.0, mid + way * far, Color(AMBER.lerp(CREAM_HI, 0.5), 0.85 * rays * heat))


static func _bulb_shape() -> PackedVector2Array:
	return PackedVector2Array([Vector2(-5.0, 8.0), Vector2(-6.0, 4.0), Vector2(-10.0, -2.0), Vector2(-10.0, -9.0),
			Vector2(-7.0, -13.0), Vector2(-3.0, -15.0), Vector2(3.0, -15.0), Vector2(7.0, -13.0), Vector2(10.0, -9.0),
			Vector2(10.0, -2.0), Vector2(6.0, 4.0), Vector2(5.0, 8.0)])


static func _filament_shape() -> PackedVector2Array:
	var wire: PackedVector2Array = PackedVector2Array()
	for i in 7:
		wire.append(Vector2(-5.0 + 10.0 * float(i) / 6.0, -4.0 - float(i % 2) * 3.0))
	return wire


## Стрелочный прибор: at — низ середины; needle −1…1 — стрелка (0 — посередине).
func _paint_dial(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	_pc_box(pc, Rect2(-8.0, -2.0, 3.0, 2.0), STEEL_D)
	_pc_box(pc, Rect2(5.0, -2.0, 3.0, 2.0), STEEL_D)
	_pc_box(pc, Rect2(-9.0, -15.0, 18.0, 13.0), STEEL_D)
	pc.draw_rect(Rect2(-8.0, -14.0, 16.0, 9.0), CREAM_HI)
	var pivot: Vector2 = Vector2(0.0, -6.0)
	for i in 5:
		var p: Vector2 = pivot + Vector2.from_angle(deg_to_rad(-90.0 + (float(i) - 2.0) * 25.0)) * 6.5
		pc.draw_rect(Rect2(p.floor(), Vector2.ONE), OUT)
	var tip: Vector2 = pivot + Vector2.from_angle(deg_to_rad(-90.0 + 50.0 * clampf(a.v("needle"), -1.0, 1.0))) * 7.0
	pc.draw_line(pivot, tip, POLE_N)
	pc.draw_rect(Rect2(-1.0, -7.0, 2.0, 2.0), OUT)
	pc.draw_rect(Rect2(-7.0, -4.0, 2.0, 2.0), COPPER)
	pc.draw_rect(Rect2(5.0, -4.0, 2.0, 2.0), COPPER)


## Провод от at к (x1, y1), провисает на sag px.
func _paint_wire(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var pts: PackedVector2Array = _sag(a.at, Vector2(a.v("x1"), a.v("y1")), a.v("sag", 2.0), 12)
	pc.draw_polyline(pts, OUT, 3.0)
	pc.draw_polyline(pts, COPPER, 1.0)
