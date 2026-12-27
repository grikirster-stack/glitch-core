extends "res://tools/video/physics_shorts_folk.gd"
## Актёры шортсов «Информатика с котиками Мурры» (tools/video/informatics_shorts_director.py): те же
## котики Тим и Кир с прямыми лапками, что в шортсах физики, и немного реквизита. Настоящее в кадре —
## постройки игры: заводной котик с пультом, копилка, лежанка; рыбка — та же, что у работников хозяйства
## в шортсах «Звёздного зёрнышка»; кувшинчик молока — значок предмета «Молоко» из самой игры; плитка —
## рисунок нажимной плитки игры (её нажимают только живые котики, а гости здесь нарисованные).

const _PAL: Dictionary = preload("res://scripts/autoload/db.gd").PAL
const PLATE_FRAME: Color = _PAL["frame"]      ## как у нажимной плитки игры (PressurePlate._draw)
const PLATE_BODY: Color = Color("#C8743A")
const PLATE_TOP: Color = Color("#E39A5E")
const PLATE_OFF: Color = _PAL["screen"]
const PLATE_ON: Color = _PAL["bio"]
const PURR: Color = Color("#FFD9E8")
## Горка рыбок: сколько рыбок в каждом ряду снизу вверх (всего 64 — двоичный миллион).
const PILE_ROWS: Array = [13, 12, 11, 9, 8, 6, 4, 1]
const PILE_DX: float = 6.2
const PILE_DY: float = 4.0
## Надписи табло и листингов рисуются в мировых пикселях, а камера увеличивает кадр в 7 раз: шрифт
## растрируется сразу с этим запасом, иначе буквы — пятна.
const TEXT_OVERSAMPLE: float = 7.0

var _milk: Texture2D = null
var _pile: Array = []                ## места рыбок горки: [x, y, поворот, взгляд] в порядке падения


func _ready() -> void:
	super()
	get_viewport().oversampling_override = TEXT_OVERSAMPLE


## Небо игры сверяет цвета раз в четверть секунды — когда сутки пролетают, это ступеньки. Здесь — каждый кадр.
func _process(delta: float) -> void:
	super(delta)
	if _sky() != null:
		_sky()._grad_t = 0.0


# ------------------------------------------------------------------ РЫБКИ

## Рыбка в точке p (середина), поворот spin°, взгляд face, крупность zoom; flap — хвост вбок.
func _fish_draw(cv: CanvasItem, p: Vector2, spin: float, face: int, zoom: float = 1.0, flap: float = 0.0) -> void:
	cv.draw_set_transform(p.round(), deg_to_rad(spin) * float(face), Vector2(float(face), 1.0) * zoom)
	_part(cv, [Rect2(-4.0, -2.0, 9.0, 5.0), Rect2(-2.0, -3.0, 5.0, 7.0), Rect2(5.0, -1.0, 1.0, 3.0),
			Rect2(-6.0, -1.0 + flap, 2.0, 3.0), Rect2(-8.0, -3.0 + flap, 2.0, 3.0), Rect2(-8.0, 1.0 + flap, 2.0, 3.0)], FISH[1])
	_fill(cv, [Rect2(-3.0, 1.0, 7.0, 2.0), Rect2(-1.0, 3.0, 3.0, 1.0)], FISH[0])
	_fill(cv, [Rect2(-1.0, -3.0, 3.0, 1.0), Rect2(-8.0, -3.0 + flap, 1.0, 2.0), Rect2(-8.0, 2.0 + flap, 1.0, 2.0)], FISH[2])
	_fill(cv, [Rect2(3.0, -1.0, 1.0, 1.0)], OUT)


## Места рыбок горки (считаются один раз): ряды снизу вверх, в ряду — вразнобой.
func _pile_spots() -> Array:
	if not _pile.is_empty():
		return _pile
	var n: int = 0
	for r in PILE_ROWS.size():
		var count: int = int(PILE_ROWS[r])
		var row: Array = []
		for j in count:
			var x: float = (float(j) - float(count - 1) * 0.5) * PILE_DX + (_rnd(n + j, 11.0) * 2.0 - 1.0) * 1.5
			var y: float = -3.0 - float(r) * PILE_DY + (_rnd(n + j, 12.0) * 2.0 - 1.0)
			var spin: float = (_rnd(n + j, 13.0) * 2.0 - 1.0) * 35.0
			var face: int = 1 if _rnd(n + j, 14.0) > 0.5 else -1
			row.append([_rnd(n + j, 15.0), x, y, spin, face])
		row.sort_custom(func(a, b) -> bool: return float(a[0]) < float(b[0]))
		for s in row:
			_pile.append([float(s[1]), float(s[2]), float(s[3]), int(s[4])])
		n += count
	return _pile


## Рыбки сыплются сверху и ложатся горкой: at — середина основания горки (px мира); count — сколько
## рыбок (до 64), gap — через сколько секунд падает следующая, drop — с какой высоты (px), fall —
## сколько секунд летит одна; ready 1 — горка уже лежит. Рисуется поверх тех, кто добавлен раньше:
## котика под ней не видно.
func _paint_fishpile(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var spots: Array = _pile_spots()
	var count: int = mini(int(a.v("count", 64.0)), spots.size())
	var gap: float = a.v("gap", 0.03)
	var drop: float = a.v("drop", 150.0)
	var fall: float = a.v("fall", 0.45)
	var ready: bool = a.v("ready") > 0.5
	for i in count:
		var s: Array = spots[i]
		var goal: Vector2 = a.at + Vector2(float(s[0]), float(s[1]))
		var tau: float = fall if ready else a.age - float(i) * gap
		if tau <= 0.0:
			continue
		var k: float = minf(1.0, tau / fall)
		var p: Vector2 = goal + Vector2(0.0, -drop * (1.0 - k * k))
		var spin: float = float(s[2]) + (1.0 - k) * 300.0 * (1.0 if int(s[3]) > 0 else -1.0)
		_fish_draw(cv, p, spin, int(s[3]))


# ------------------------------------------------------------------ ПЛИТКА И МОЛОКО

## Нажимная плитка — рисунок плитки игры (PressurePlate._draw): at — середина клетки у пола (px мира),
## on 1 — на плитке стоят: она вдавлена, лампочка горит.
func _paint_plate(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var on: bool = a.v("on") > 0.5
	cv.draw_set_transform((a.at - Vector2(0.0, 8.0)).round(), 0.0, Vector2.ONE)
	var y: float = 6.5 if on else 5.0
	cv.draw_rect(Rect2(-8.0, 7.0, 16.0, 1.0), PLATE_FRAME)
	cv.draw_rect(Rect2(-7.0, y, 14.0, 8.0 - y), PLATE_BODY)
	cv.draw_rect(Rect2(-6.0, y, 12.0, 1.0), PLATE_TOP)
	cv.draw_rect(Rect2(-2.0, y - 3.0, 4.0, 4.0), PLATE_FRAME)
	cv.draw_rect(Rect2(-1.0, y - 2.0, 2.0, 2.0), PLATE_ON if on else PLATE_OFF)


## Кувшинчик молока — значок предмета «Молоко» из игры (DB.item_texture): at — середина донышка,
## spin — наклон, °, zoom — крупность.
func _paint_jug(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	if _milk == null:
		var db: Node = get_node_or_null("/root/DB")
		if db == null:
			return
		_milk = db.call("item_texture", IDs.I.MILK)
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0))
	cv.draw_texture(_milk, Vector2(-8.0, -16.0 + a.v("sink")))


# ------------------------------------------------------------------ РОССЫПИ

## К россыпям шортсов физики: what 13 — рыбки ныряют сверху в одну точку (прорезь копилки),
## what 14 — мурчание: дужки «)» расходятся в обе стороны и тают.
func _burst(cv: CanvasItem, a: Actor) -> void:
	match int(a.v("what")):
		13:
			_fish_dive(cv, a)
		14:
			_purr(cv, a)
		_:
			super(cv, a)


## Рыбки по одной слетаются в at: стартуют на high px выше и до ±wide px вбок, ныряют головой вниз.
func _fish_dive(cv: CanvasItem, a: Actor) -> void:
	var life: float = a.v("life", 1.2)
	var wide: float = a.v("wide", 30.0)
	var high: float = a.v("high", 70.0)
	var size: float = a.v("size", 0.8)
	var n: int = int(a.v("count", 20.0))
	for i in n:
		var late: float = float(i) / float(maxi(1, n)) * 0.65 * life
		var k: float = (a.age - late) / (life * 0.35)
		if k < 0.0 or k >= 1.0:
			continue
		var side: float = _rnd(i, 1.0) * 2.0 - 1.0
		var from: Vector2 = a.at + Vector2(side * wide, -high * (0.7 + 0.3 * _rnd(i, 2.0)))
		var p: Vector2 = from.lerp(a.at, k * k)
		_fish_draw(cv, p, 90.0 - side * 50.0 * (1.0 - k), 1 if side >= 0.0 else -1, size * (1.0 - 0.35 * k))


## Мурчание: count дужек одна за другой, каждая расходится на wide px и тает.
func _purr(cv: CanvasItem, a: Actor) -> void:
	var life: float = a.v("life", 1.2)
	var wide: float = a.v("wide", 9.0)
	var n: int = int(a.v("count", 3.0))
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in n:
		var k: float = (a.age - float(i) * life * 0.22) / (life * 0.55)
		if k < 0.0 or k >= 1.0:
			continue
		var r: float = 3.0 + wide * k
		var col: Color = Color(PURR, 0.9 * (1.0 - k))
		for side in [-1.0, 1.0]:
			for j in 7:
				var t: float = deg_to_rad(-45.0 + 15.0 * float(j))
				var p: Vector2 = a.at + Vector2(cos(t) * r * side, sin(t) * r * 0.9)
				cv.draw_rect(Rect2(p.round(), Vector2.ONE), col)
