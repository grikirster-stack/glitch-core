extends "res://tools/video/robotics_shorts_folk.gd"
## Актёры шортсов «„Капитал“ с котиками» (tools/video/capital_shorts_director.py): те же котики Тим и Кир с прямыми
## лапками, что в шортсах физики, информатики и робототехники, и реквизит ярмарки. Настоящее в кадре — значки
## предметов игры (яблоко, молоко, яйцо, хлеб, лежанка) и прилавок хозяйства: стойка из досок, столбики и навес
## в красную полоску, как у Stall._draw_stand, только под рост котиков. Остальное нарисовано тем же контуром и в
## тех же тонах, что реквизит прошлых шортсов: банка с воздухом, ценник, стол, кривая табуретка, бутерброд, лента
## фабрики в цветах заводного котика и пчела.

const ITEMS: Array = ["APPLE", "MILK", "EGG", "BREAD", "CAT_BED", "WHEAT"]
const STALL_WOOD: Array = [Color("#D8A66C"), Color("#B07A48"), Color("#7A5230")]    ## как у прилавка (Stall.C_WOOD*)
const STALL_CLOTH: Array = [Color("#F4EAD8"), Color("#E0483E")]                       ## навес: холст и полоски
const JAR_GLASS: Color = Color(0.80, 0.93, 1.0, 0.42)
const JAR_EDGE: Color = Color("#8FC0E0")
const JAR_LID: Array = [Color("#F6D06A"), Color("#D9A23E"), Color("#A8742A")]
const TAG_PAPER: Array = [Color("#FFF8E6"), Color("#E8D9B8")]
const TAG_CORD: Color = Color("#8A6A4A")
const TAG_INK: Color = Color("#D9483B")
const BREAD_T: Array = [Color("#FBE3B0"), Color("#E9B56A"), Color("#B97A3A")]
const DISH_T: Array = [Color("#FFFFFF"), Color("#DCE6EE"), Color("#9AAAB8")]
const BEE_T: Array = [Color("#FFD23F"), Color("#3A2A20"), Color(0.92, 0.97, 1.0, 0.75)]
const BONE: Color = Color("#F4F0E6")
const FLESH: Color = Color("#F2A0A8")
const TWINE: Color = Color("#C9A86A")
## Кривая табуретка: [где стоит (px от at), наклон °, где лежит, наклон °, доска (px от своей точки), тон WOOD].
## Три ножки разной длины, перекладина вкось, сиденье с наклоном — потому она и шатается.
const STOOL: Array = [
	[Vector2(-5.0, -9.0), 9.0, Vector2(-7.0, -1.0), 90.0, Rect2(-1.0, 0.0, 2.0, 9.0), 2],
	[Vector2(5.0, -9.0), -12.0, Vector2(9.0, -1.0), -86.0, Rect2(-1.0, 0.0, 2.0, 7.0), 2],
	[Vector2(0.0, -4.0), 14.0, Vector2(-2.0, -1.0), -4.0, Rect2(-5.0, 0.0, 10.0, 1.0), 1],
	[Vector2(0.0, -11.0), -5.0, Vector2(2.0, -3.0), 3.0, Rect2(-8.0, 0.0, 16.0, 3.0), 1],
	[Vector2(1.0, -9.0), 2.0, Vector2(4.0, -9.0), 22.0, Rect2(-1.0, 0.0, 2.0, 9.0), 2],
]

var _icons: Dictionary = {}


# ------------------------------------------------------------------ ПРЕДМЕТЫ ИГРЫ И ПРИЛАВОК

## Предмет игры — его значок (DB.item_texture): at — середина низа, item — номер в ITEMS, spin — поворот вокруг
## середины значка, °; zoom — крупность; sink — на сколько px значок опущен (у значков пустой край снизу).
func _paint_item(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var tex: Texture2D = _icon(int(roundf(a.v("item"))))
	if tex == null:
		return
	var zoom: float = a.v("zoom", 1.0)
	cv.draw_set_transform((a.at + Vector2(0.0, (a.v("sink") - 8.0) * zoom)).round(), deg_to_rad(a.v("spin")) * float(a.face),
			Vector2(float(a.face), 1.0) * zoom)
	cv.draw_texture(tex, Vector2(-8.0, -8.0))


func _icon(i: int) -> Texture2D:
	var key: String = String(ITEMS[clampi(i, 0, ITEMS.size() - 1)])
	if not _icons.has(key):
		var db: Node = get_node_or_null("/root/DB")
		if db == null:
			return null
		_icons[key] = db.call("item_texture", IDs.I.id_of(key))
	return _icons[key]


## Прилавок под рост котиков: стойка из досок, два столбика и навес в красную полоску с зубчиками. at — середина
## низа; w — ширина стойки, h — её высота, high — где низ навеса, px. Котик за прилавком добавляется раньше: стойка
## закрывает ему лапки.
func _paint_stall(cv: CanvasItem, a: Actor) -> void:
	var w: float = roundf(a.v("w", 36.0))
	var h: float = roundf(a.v("h", 13.0))
	var high: float = roundf(a.v("high", 40.0))
	_place(cv, a.at)
	var x0: float = -roundf(w * 0.5)
	_part(cv, [Rect2(x0 + 1.0, -high, 2.0, high - h), Rect2(x0 + w - 3.0, -high, 2.0, high - h)], STALL_WOOD[2])
	_part(cv, [Rect2(x0, -h, w, h)], STALL_WOOD[1])
	var x: float = x0 + 5.0
	while x < x0 + w - 2.0:
		_fill(cv, [Rect2(x, -h + 3.0, 1.0, h - 4.0)], STALL_WOOD[2])
		x += 6.0
	_part(cv, [Rect2(x0 - 1.0, -h - 1.0, w + 2.0, 3.0)], STALL_WOOD[0])
	_fill(cv, [Rect2(x0 - 1.0, -h + 1.0, w + 2.0, 1.0)], STALL_WOOD[2])
	# Навес: полоски по три пикселя, под красными — зубчики.
	var top: float = -high - 6.0
	var left: float = x0 - 3.0
	var n: int = int((w + 6.0) / 3.0)
	var cloth: Array = [Rect2(left, top, float(n) * 3.0, 6.0)]
	for i in range(0, n, 2):
		cloth.append(Rect2(left + float(i) * 3.0, top + 6.0, 3.0, 1.0))
	_part(cv, cloth, STALL_CLOTH[0])
	for i in n:
		var sx: float = left + float(i) * 3.0
		if i % 2 == 0:
			_fill(cv, [Rect2(sx, top, 3.0, 5.0), Rect2(sx, top + 6.0, 3.0, 1.0)], STALL_CLOTH[1])
			_fill(cv, [Rect2(sx, top + 5.0, 3.0, 1.0)], STALL_CLOTH[1].darkened(0.2))
		else:
			_fill(cv, [Rect2(sx, top + 5.0, 3.0, 1.0)], STALL_CLOTH[0].darkened(0.18))


# ------------------------------------------------------------------ БАНКА С ВОЗДУХОМ

## Стеклянная банка с золотистой крышкой, внутри кружится воздух: at — середина донышка; spin — наклон, °.
func _paint_jar(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0))
	_fill(cv, [Rect2(-5.0, -11.0, 1.0, 11.0), Rect2(4.0, -11.0, 1.0, 11.0), Rect2(-4.0, 0.0, 8.0, 1.0)], OUT)
	cv.draw_rect(Rect2(-4.0, -11.0, 8.0, 11.0), JAR_GLASS)
	_fill(cv, [Rect2(-4.0, -1.0, 8.0, 1.0)], JAR_EDGE)
	_fill(cv, [Rect2(-3.0, -9.0, 1.0, 6.0)], Color(1.0, 1.0, 1.0, 0.85))
	for i in 3:
		var t: float = a.age * 3.2 + float(i) * TAU / 3.0
		cv.draw_rect(Rect2(Vector2(cos(t) * 2.0, -6.0 + sin(t) * 2.5).round(), Vector2.ONE), Color(1.0, 1.0, 1.0, 0.9))
	_part(cv, [Rect2(-5.0, -14.0, 10.0, 3.0)], JAR_LID[1])
	_fill(cv, [Rect2(-5.0, -14.0, 10.0, 1.0)], JAR_LID[0])
	_fill(cv, [Rect2(-5.0, -12.0, 10.0, 1.0)], JAR_LID[2])


# ------------------------------------------------------------------ ЦЕННИК

## Ценник на верёвочке в рамке base: hook — где привязан, price — цена, cord — длина верёвочки, px; swing — поворот
## вокруг узелка, °. Бумажка в контуре, цифры красные (те же знаки, что у счётчиков игры).
func _tag_draw(cv: CanvasItem, base: Transform2D, hook: Vector2, price: int, cord: float, swing: float) -> void:
	var text: String = str(price)
	var w: float = PixelCanvas.glyphs_width(text) + 4.0
	cv.draw_set_transform_matrix(base * Transform2D(deg_to_rad(swing), hook.round()))
	var top: float = roundf(cord)
	if top >= 1.0:
		_fill(cv, [Rect2(0.0, 0.0, 1.0, top)], TAG_CORD)
	var x0: float = -floorf(w * 0.5)
	_part(cv, [Rect2(x0, top, w, 8.0)], TAG_PAPER[0])
	_fill(cv, [Rect2(x0, top + 7.0, w, 1.0)], TAG_PAPER[1])
	_fill(cv, [Rect2(0.0, top, 1.0, 1.0)], TAG_CORD)
	PixelCanvas.draw_glyphs(cv, Vector2(x0 + 2.0, top + 1.0), text, TAG_INK)


## Ценник сам по себе: at — узелок; price — цена; cord — длина верёвочки, px; spin — повёрнут вместе с хозяином, °;
## sway — качается (размах, °).
func _paint_tag(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var swing: float = a.v("spin") + sin(a.age * 5.0) * a.v("sway")
	_tag_draw(cv, Transform2D(), a.at, int(roundf(a.v("price", 10.0))), a.v("cord", 2.0), swing)


# ------------------------------------------------------------------ СТОЛ И ТАБУРЕТКА

## Стол: at — середина низа; spin — поворот вокруг середины, ° (180 — встал на голову); dance 0…1 — пляшет:
## подскакивает, качается, сучит ножками (beat — шагов в секунду); lift — поднят, px; price — ценник под
## столешницей (0 — без ценника). Ценник крутится вместе со столом.
func _paint_table(cv: CanvasItem, a: Actor) -> void:
	var dance: float = clampf(a.v("dance"), 0.0, 1.0)
	var beat: float = a.age * a.v("beat", 2.2) * TAU
	var bob: float = absf(sin(beat)) * 4.0 * dance
	var sway: float = sin(beat * 0.5) * 9.0 * dance
	var kick: float = roundf(sin(beat) * 2.0 * dance)
	var mid: Vector2 = a.at - Vector2(0.0, 6.0 + a.v("lift") + bob)
	var base: Transform2D = Transform2D(deg_to_rad(a.v("spin") + sway), mid.round())
	cv.draw_set_transform_matrix(base)
	_part(cv, [Rect2(-8.0 + kick, -3.0, 2.0, 9.0), Rect2(6.0 - kick, -3.0, 2.0, 9.0)], WOOD[2])
	_part(cv, [Rect2(-10.0, -6.0, 20.0, 3.0)], WOOD[1])
	_fill(cv, [Rect2(-10.0, -6.0, 20.0, 1.0)], WOOD[0])
	_fill(cv, [Rect2(-9.0, -4.0, 18.0, 1.0)], WOOD[2])
	var price: int = int(roundf(a.v("price")))
	if price > 0:
		_tag_draw(cv, base, Vector2(0.0, -3.0), price, 1.0, 0.0)


## Кривая табуретка Кира (STOOL): at — середина низа; wobble 0…1 — шатается; broken 0…1 — развалилась: доски
## разъезжаются и ложатся, одна ножка торчит из кучки; price — ценник (0 — без ценника): висит на сиденье, а у
## развалившейся — на торчащей ножке.
func _paint_stool(cv: CanvasItem, a: Actor) -> void:
	var broken: float = clampf(a.v("broken"), 0.0, 1.0)
	var k: float = broken * broken * (3.0 - 2.0 * broken)
	var rock: float = deg_to_rad(sin(a.age * 9.0) * 5.0 * a.v("wobble") * (1.0 - k))
	var root: Transform2D = Transform2D(rock, a.at.round())
	var hooks: Array = []
	for piece in STOOL:
		var spot: Vector2 = (piece[0] as Vector2).lerp(piece[2], k)
		var tilt: float = lerpf(float(piece[1]), float(piece[3]), k)
		var t: Transform2D = root * Transform2D(deg_to_rad(tilt), spot)
		cv.draw_set_transform_matrix(t)
		_part(cv, [piece[4]], WOOD[int(piece[5])])
		var r: Rect2 = piece[4]
		if r.size.x < r.size.y:
			_fill(cv, [Rect2(r.position.x, r.position.y, 1.0, r.size.y)], WOOD[0].darkened(0.1))
		else:
			_fill(cv, [Rect2(r.position.x, r.position.y, r.size.x, 1.0)], WOOD[0])
		hooks.append(t)
	# Бечёвка на короткой ножке и гвоздик в сиденье.
	cv.draw_set_transform_matrix(hooks[1])
	_fill(cv, [Rect2(-2.0, 2.0, 4.0, 1.0), Rect2(-2.0, 4.0, 4.0, 1.0)], TWINE)
	_fill(cv, [Rect2(-2.0, 3.0, 1.0, 1.0)], TWINE.darkened(0.3))
	cv.draw_set_transform_matrix(hooks[3])
	_fill(cv, [Rect2(4.0, 1.0, 1.0, 1.0), Rect2(-5.0, 1.0, 1.0, 1.0)], OUT)
	var price: int = int(roundf(a.v("price")))
	if price > 0:
		var seat: Vector2 = (hooks[3] as Transform2D) * Vector2(7.0, 3.0)
		var post: Vector2 = (hooks[4] as Transform2D) * Vector2(0.0, 0.0)
		var swing: float = sin(a.age * 6.0) * (6.0 * a.v("wobble") + 10.0 * k * maxf(0.0, 1.0 - a.v("rest")))
		_tag_draw(cv, Transform2D(), seat.lerp(post, k), price, 2.0, swing)


# ------------------------------------------------------------------ ЕДА

## Рыбка, которую едят: at — середина; bite 0 — целая, 1 — голова откушена (зубчики, розовое), 2 — остался
## скелетик с головой и хвостом. spin — поворот, °; zoom — крупность.
func _paint_meal(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var bite: int = int(roundf(a.v("bite")))
	if bite <= 0:
		_fish_draw(cv, a.at, a.v("spin"), a.face, a.v("zoom", 1.0))
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0))
	var tail: Array = [Rect2(-6.0, -1.0, 2.0, 3.0), Rect2(-8.0, -3.0, 2.0, 3.0), Rect2(-8.0, 1.0, 2.0, 3.0)]
	if bite == 1:
		_part(cv, [Rect2(-4.0, -2.0, 5.0, 5.0), Rect2(-2.0, -3.0, 3.0, 7.0), Rect2(1.0, -2.0, 1.0, 1.0),
				Rect2(1.0, 0.0, 1.0, 1.0), Rect2(1.0, 2.0, 1.0, 1.0)] + tail, FISH[1])
		_fill(cv, [Rect2(-3.0, 1.0, 3.0, 2.0), Rect2(-1.0, 3.0, 1.0, 1.0)], FISH[0])
		_fill(cv, [Rect2(-8.0, -3.0, 1.0, 2.0), Rect2(-8.0, 2.0, 1.0, 2.0)], FISH[2])
		_fill(cv, [Rect2(0.0, -2.0, 1.0, 5.0), Rect2(1.0, -2.0, 1.0, 1.0), Rect2(1.0, 0.0, 1.0, 1.0),
				Rect2(1.0, 2.0, 1.0, 1.0)], FLESH)
		return
	# Скелетик: голова, хребет, рёбрышки, хвостик.
	_part(cv, [Rect2(-6.0, 0.0, 8.0, 1.0), Rect2(-4.0, -2.0, 1.0, 5.0), Rect2(-2.0, -2.0, 1.0, 5.0),
			Rect2(0.0, -2.0, 1.0, 5.0)], BONE)
	_part(cv, tail, BONE)
	_part(cv, [Rect2(2.0, -2.0, 3.0, 5.0), Rect2(5.0, -1.0, 1.0, 3.0)], FISH[1])
	_fill(cv, [Rect2(3.0, -1.0, 1.0, 1.0)], OUT)


## Ломтик хлеба сбоку: корочка сверху и снизу, мякиш с дырочками. at — середина низа; spin — наклон, °.
func _paint_slice(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0))
	_part(cv, [Rect2(-6.0, -4.0, 12.0, 4.0), Rect2(-5.0, -5.0, 10.0, 1.0)], BREAD_T[0])
	_fill(cv, [Rect2(-5.0, -5.0, 10.0, 1.0), Rect2(-6.0, -4.0, 1.0, 4.0), Rect2(5.0, -4.0, 1.0, 4.0)], BREAD_T[1])
	_fill(cv, [Rect2(-6.0, -1.0, 12.0, 1.0)], BREAD_T[2])
	_fill(cv, [Rect2(-3.0, -3.0, 1.0, 1.0), Rect2(0.0, -2.0, 1.0, 1.0), Rect2(3.0, -3.0, 1.0, 1.0)], BREAD_T[1])


## Тарелка: at — середина низа.
func _paint_dish(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at)
	_part(cv, [Rect2(-9.0, -2.0, 18.0, 1.0), Rect2(-6.0, -1.0, 12.0, 1.0)], DISH_T[1])
	_fill(cv, [Rect2(-9.0, -2.0, 18.0, 1.0)], DISH_T[0])
	_fill(cv, [Rect2(-6.0, -1.0, 12.0, 1.0)], DISH_T[2])


# ------------------------------------------------------------------ ЛЕНТА ФАБРИКИ

## Лента фабрики в цветах заводного котика: at — земля под левым концом; w — длина, px; roll — сколько лента
## проехала, px (полоски бегут вправо, валики крутятся); run 1 — мотор слева работает: лампочка горит, он дрожит.
## Верх ленты — на 14 px над землёй: там едут рыбки.
func _paint_belt(cv: CanvasItem, a: Actor) -> void:
	var w: float = roundf(a.v("w", 80.0))
	var roll: float = a.v("roll")
	var run: bool = a.v("run") > 0.5
	var shake: float = 1.0 if run and fmod(a.age, 0.12) < 0.06 else 0.0
	_place(cv, a.at)
	var top: float = -14.0
	for x in [6.0, roundf(w * 0.5), w - 6.0]:
		_part(cv, [Rect2(x - 1.0, top + 6.0, 2.0, -top - 6.0), Rect2(x - 3.0, -1.0, 6.0, 1.0)], R_FRAME)
	_part(cv, [Rect2(0.0, top, w, 6.0)], R_METAL)
	_fill(cv, [Rect2(0.0, top + 2.0, w, 1.0)], R_HI)
	_fill(cv, [Rect2(0.0, top + 5.0, w, 1.0)], R_SHADE)
	var b: float = 8.0
	while b < w - 4.0:
		_fill(cv, [Rect2(b, top + 3.0, 1.0, 1.0)], R_SHADE)
		b += 12.0
	_fill(cv, [Rect2(0.0, top, w, 2.0)], R_SCREEN)
	var s: float = fposmod(roll, 6.0) - 6.0
	while s < w:
		var sx: float = floorf(s)
		if sx >= 0.0:
			_fill(cv, [Rect2(sx, top, minf(2.0, w - sx), 1.0)], R_SHADE)
		s += 6.0
	for c in [Vector2(1.0, top + 3.0), Vector2(w - 2.0, top + 3.0)]:
		_disc(cv, c, 3.0, 3.0, OUT)
		_disc(cv, c, 2.0, 2.0, R_METAL)
		var t: float = roll / 3.0
		_fill(cv, [Rect2((c + Vector2(cos(t), sin(t)) * 1.5).round(), Vector2.ONE)], R_SHADE)
	var m: Vector2 = Vector2(-11.0, top - 3.0 - shake)
	_part(cv, [Rect2(m.x + 3.0, m.y + 9.0, 2.0, -top - 6.0 + shake), Rect2(m.x + 1.0, -1.0, 6.0, 1.0)], R_FRAME)
	_part(cv, [Rect2(m.x, m.y, 8.0, 9.0)], R_METAL)
	_fill(cv, [Rect2(m.x, m.y, 8.0, 1.0)], R_HI)
	_fill(cv, [Rect2(m.x + 1.0, m.y + 3.0, 6.0, 1.0), Rect2(m.x + 1.0, m.y + 5.0, 6.0, 1.0)], R_SHADE)
	_part(cv, [Rect2(m.x + 3.0, m.y - 2.0, 2.0, 1.0)], LAMP_PLAY if run else LAMP_OFF)


func _glow_belt(cv: CanvasItem, a: Actor) -> void:
	if a.v("run") < 0.5:
		return
	var shake: float = 1.0 if fmod(a.age, 0.12) < 0.06 else 0.0
	_place(cv, a.at)
	cv.draw_rect(Rect2(-10.0, -21.0 - shake, 6.0, 5.0), Color(LAMP_PLAY, 0.3))
	cv.draw_rect(Rect2(-8.0, -19.0 - shake, 2.0, 1.0), LAMP_PLAY.lightened(0.3))


# ------------------------------------------------------------------ ПЧЕЛА

## Пчела: at — середина, face — куда летит; крылышки машут, zoom — крупность.
func _paint_bee(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	_part(cv, [Rect2(-3.0, -2.0, 6.0, 4.0)], BEE_T[0])
	_fill(cv, [Rect2(-1.0, -2.0, 1.0, 4.0), Rect2(1.0, -2.0, 1.0, 4.0)], BEE_T[1])
	_part(cv, [Rect2(3.0, -1.0, 2.0, 2.0)], BEE_T[1])
	_fill(cv, [Rect2(-4.0, 0.0, 1.0, 1.0)], BEE_T[1])
	_fill(cv, [Rect2(4.0, -1.0, 1.0, 1.0)], Color.WHITE)
	if fmod(a.age, 0.08) < 0.04:
		cv.draw_rect(Rect2(-2.0, -6.0, 2.0, 4.0), BEE_T[2])
		cv.draw_rect(Rect2(0.0, -5.0, 2.0, 3.0), BEE_T[2])
	else:
		cv.draw_rect(Rect2(-4.0, -4.0, 4.0, 2.0), BEE_T[2])
		cv.draw_rect(Rect2(0.0, -3.0, 3.0, 1.0), BEE_T[2])


# ------------------------------------------------------------------ РОССЫПИ

## К россыпям шортсов робототехники: what 17 — вдох: комочки воздуха слетаются спереди к at (носику) и тают.
func _burst(cv: CanvasItem, a: Actor) -> void:
	match int(a.v("what")):
		17:
			_inhale(cv, a)
		_:
			super(cv, a)


func _inhale(cv: CanvasItem, a: Actor) -> void:
	var life: float = a.v("life", 0.9)
	var wide: float = a.v("wide", 16.0)
	var n: int = int(a.v("count", 8.0))
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in n:
		var late: float = float(i) / float(maxi(1, n)) * 0.5 * life
		var k: float = (a.age - late) / (life * 0.5)
		if k < 0.0 or k >= 1.0:
			continue
		var ang: float = deg_to_rad(-55.0 + 110.0 * _rnd(i, 71.0))
		var from: Vector2 = a.at + Vector2(cos(ang) * float(a.face), sin(ang)) * wide * (0.7 + 0.3 * _rnd(i, 72.0))
		var p: Vector2 = from.lerp(a.at, k * k)
		var r: float = roundf(1.0 + 2.0 * (1.0 - k))
		_disc(cv, p.round(), r, r, Color(STEAM[i % 2], 0.65 * (1.0 - 0.6 * k)))
