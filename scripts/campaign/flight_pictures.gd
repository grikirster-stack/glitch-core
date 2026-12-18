extends RefCounted
## Картинки станций, у которых раньше была заглушка — значок фонарика или сундука: таблички
## («read»), доска заказов, сани, погрузка и пробная тень. Каждая нарисована вокруг центра c
## под высоту FlightDesk.DIAGRAM_MIN и ширину до DIAGRAM_W (±130 px); окно масштабирует её
## само (FlightDesk.picture_grow). state — то, что меняет рисунок: {"brake", "found"}.

const INK := Color("#3a3640")
const WOOD := Color("#b18062")
const WOOD_DARK := Color("#7a5644")
const PAPER := Color("#efdab0")
const AMBER := Color("#ffd77e")
const AQUA := Color("#83ded9")
const STONE := Color("#8999a7")
const STONE_DARK := Color("#5f6b78")
const ROCK := Color("#4c5664")
const COAL := Color("#2b2730")
const GLASS := Color("#7fc7e8")
const SNOW := Color("#e5e8df")
const GRASS := Color("#6fae5a")
const SOIL := Color("#5a4a40")
const SHADE := Color("#1d1a24")
const EYE := Color("#ff6a5a")
const RIBBON := Color("#ff9a4d")
const ROOF := Color("#9e5a52")

## Таблички со своей картинкой (ключи станций вида «read»).
const READ := ["vine","manifest","timber","gate","tracks","west","east","crate","stove","stair","ridge"]


## Есть ли у станции своя картинка, а не значок-заглушка.
static func has(key: String, kind: String) -> bool:
	if kind == "read": return key in READ
	return kind in ["order","sled","load","trial"]


## Рисует картинку станции; false — своей картинки нет (окно покажет значок).
static func paint(cv: CanvasItem, key: String, kind: String, c: Vector2, age: float, state: Dictionary) -> bool:
	if not has(key,kind): return false
	match kind:
		"order": _order(cv,c)
		"sled": _sled(cv,c,bool(state.get("brake",true)),state.get("found",{}))
		"load": _load(cv,key,c)
		"trial": _trial(cv,c,age)
		_:
			match key:
				"vine": _vine(cv,c)
				"manifest": _manifest(cv,c)
				"timber": _timber(cv,c)
				"gate": _gate(cv,c)
				"tracks": _tracks(cv,c)
				"west": _west(cv,c,age)
				"east": _east(cv,c,age)
				"crate": _crate_ribbon(cv,c)
				"stove": _stove(cv,c)
				"stair": _climb(cv,c,false)
				"ridge": _climb(cv,c,true)
	return true


## Доска заказов на двух столбиках, на ней три листка — те же заказы, что на кнопках.
static func _order(cv: CanvasItem, c: Vector2) -> void:
	for x in [-92.0,84.0]:
		cv.draw_rect(Rect2(c+Vector2(x,0),Vector2(8,46)),WOOD_DARK)
	cv.draw_rect(Rect2(c+Vector2(-104,-46),Vector2(208,58)),WOOD)
	cv.draw_rect(Rect2(c+Vector2(-104,-46),Vector2(208,58)),INK,false,2)
	for i in 3:
		var p := c+Vector2((i-1)*66,-17)
		cv.draw_rect(Rect2(p+Vector2(-26,-23),Vector2(52,46)),PAPER)
		cv.draw_circle(p+Vector2(0,-19),3,Color("#d0574e"))
		if i == 0:
			cv.draw_rect(Rect2(p+Vector2(-20,-4),Vector2(18,11)),Color("#b5523b"))
			cv.draw_line(p+Vector2(-20,1),p+Vector2(-2,1),PAPER,1)
			cv.draw_line(p+Vector2(-11,-4),p+Vector2(-11,1),PAPER,1)
			cv.draw_rect(Rect2(p+Vector2(4,-9),Vector2(14,17)),GLASS)
			cv.draw_line(p+Vector2(7,-6),p+Vector2(11,-2),Color.WHITE,1)
		elif i == 1:
			for row in 2:
				cv.draw_rect(Rect2(p+Vector2(-21,-6+row*7),Vector2(19,6)),WOOD_DARK)
				cv.draw_circle(p+Vector2(-21,-3+row*7),3,WOOD)
			cv.draw_rect(Rect2(p+Vector2(4,-9),Vector2(15,17)),Color("#cfe3b0"))
			cv.draw_polyline(PackedVector2Array([p+Vector2(6,5),p+Vector2(10,0),p+Vector2(14,2),p+Vector2(17,-6)]),Color("#d0574e"),1)
		else:
			for lump in [Vector2(-14,3),Vector2(-7,-3),Vector2(-17,-5),Vector2(-6,5)]:
				cv.draw_circle(p+lump,4,COAL)
			cv.draw_circle(p+Vector2(11,0),8,GLASS)
			cv.draw_arc(p+Vector2(11,0),8,0,TAU,20,INK,1.5)
			cv.draw_arc(p+Vector2(11,0),5,PI*1.1,PI*1.5,6,Color.WHITE,1.5)


## Грузовые сани. Рычаг тормоза сзади: опущен — сани стоят, поднят — едут за котиком.
static func _sled(cv: CanvasItem, c: Vector2, brake: bool, found: Dictionary) -> void:
	cv.draw_line(c+Vector2(-124,34),c+Vector2(124,34),SNOW,3)
	_sled_at(cv,c+Vector2(0,6),1.0,brake)
	# Груз главы 3 едет на санях до ангара.
	if not found.has("unload"):
		if found.has("coal"): _crate(cv,c+Vector2(-26,-3))
		if found.has("lens"): _crate(cv,c+Vector2(18,-3))
	if not brake:
		for i in 3:
			cv.draw_line(c+Vector2(-122,-4+i*12),c+Vector2(-96,-4+i*12),Color(AQUA,0.6),2)


static func _sled_at(cv: CanvasItem, at: Vector2, s: float, brake: bool) -> void:
	cv.draw_line(at+Vector2(-70,22)*s,at+Vector2(64,22)*s,AQUA,4*s)
	cv.draw_line(at+Vector2(64,22)*s,at+Vector2(80,8)*s,AQUA,4*s)
	for x in [-52.0,-8.0,36.0]:
		cv.draw_line(at+Vector2(x,12)*s,at+Vector2(x,22)*s,INK,3*s)
	cv.draw_rect(Rect2(at+Vector2(-68,2)*s,Vector2(134,12)*s),WOOD)
	cv.draw_rect(Rect2(at+Vector2(-68,2)*s,Vector2(134,12)*s),INK,false,2)
	cv.draw_line(at+Vector2(66,6)*s,at+Vector2(92,-14)*s,WOOD_DARK,2*s)
	if brake: cv.draw_line(at+Vector2(-62,4)*s,at+Vector2(-80,28)*s,AMBER,4*s)
	else: cv.draw_line(at+Vector2(-62,4)*s,at+Vector2(-70,-18)*s,AMBER,4*s)


static func _crate(cv: CanvasItem, at: Vector2, band: Color = AMBER) -> void:
	cv.draw_rect(Rect2(at+Vector2(-14,-11),Vector2(28,22)),WOOD)
	cv.draw_rect(Rect2(at+Vector2(-3,-11),Vector2(6,22)),band)
	cv.draw_rect(Rect2(at+Vector2(-14,-11),Vector2(28,22)),INK,false,2)


## Пунктирная стрелка: что куда нести.
static func _arrow(cv: CanvasItem, a: Vector2, b: Vector2) -> void:
	var dir := (b-a).normalized()
	var length := a.distance_to(b)
	var t := 0.0
	while t < length-12.0:
		cv.draw_line(a+dir*t,a+dir*minf(t+7.0,length-12.0),AMBER,3)
		t += 12.0
	var side := Vector2(-dir.y,dir.x)
	cv.draw_colored_polygon(PackedVector2Array([b,b-dir*12.0+side*7.0,b-dir*12.0-side*7.0]),AMBER)


## Погрузка: груз у метки, рядом сани — стрелка «на сани». У ангара — наоборот, с саней в ангар.
static func _load(cv: CanvasItem, key: String, c: Vector2) -> void:
	cv.draw_line(c+Vector2(-124,34),c+Vector2(124,34),SOIL,3)
	if key == "unload":
		var hall := c+Vector2(62,0)
		cv.draw_rect(Rect2(hall+Vector2(-56,-28),Vector2(112,62)),Color("#4c5a6b"))
		cv.draw_colored_polygon(PackedVector2Array([hall+Vector2(-64,-26),hall+Vector2(0,-48),hall+Vector2(64,-26)]),ROOF)
		cv.draw_rect(Rect2(hall+Vector2(-30,-10),Vector2(60,44)),Color("#2b3340"))
		for x in [-10.0,10.0]:
			cv.draw_line(hall+Vector2(x,-10),hall+Vector2(x,34),Color("#3e4a5a"),2)
		_sled_at(cv,c+Vector2(-74,12),0.55,true)
		_crate(cv,c+Vector2(-90,3))
		_crate(cv,c+Vector2(-60,3))
		_arrow(cv,c+Vector2(-40,-18),c+Vector2(-6,-18))
		return
	var spot := c+Vector2(-74,0)
	_crate(cv,spot+Vector2(0,23))
	if key == "coal":
		for lump in [Vector2(-8,9),Vector2(0,7),Vector2(8,9),Vector2(-4,3),Vector2(5,3)]:
			cv.draw_circle(spot+lump,5,COAL)
	else:
		# Линза из сада Мятки: стекло над ящиком, вокруг цветы.
		cv.draw_circle(spot+Vector2(0,-8),15,GLASS)
		cv.draw_arc(spot+Vector2(0,-8),15,0,TAU,28,INK,2)
		cv.draw_arc(spot+Vector2(0,-8),10,PI*1.1,PI*1.55,8,Color.WHITE,2)
		for f in [Vector2(-36,26),Vector2(-28,30),Vector2(30,28)]:
			cv.draw_line(spot+f,spot+f+Vector2(0,8),GRASS,2)
			cv.draw_circle(spot+f,4,Color("#f08bb0"))
	_sled_at(cv,c+Vector2(66,12),0.6,true)
	_arrow(cv,c+Vector2(-40,-2),c+Vector2(18,-2))


## Тень с огоньками глаз; s — размер.
static func _shade(cv: CanvasItem, at: Vector2, s: float) -> void:
	cv.draw_circle(at+Vector2(0,-4)*s,18*s,SHADE)
	cv.draw_rect(Rect2(at+Vector2(-18,-4)*s,Vector2(36,16)*s),SHADE)
	for i in 3:
		cv.draw_circle(at+Vector2(-12+i*12,12)*s,6*s,SHADE)
	cv.draw_circle(at+Vector2(-6,-6)*s,3*s,EYE)
	cv.draw_circle(at+Vector2(6,-6)*s,3*s,EYE)


static func _paw(cv: CanvasItem, at: Vector2) -> void:
	var pad := Color("#f3c6b8")
	cv.draw_circle(at+Vector2(0,8),11,pad)
	for toe in [Vector2(-12,-6),Vector2(-4,-12),Vector2(5,-12),Vector2(13,-6)]:
		cv.draw_circle(at+toe,4.5,pad)


## Пробная тень: свет её гонит, удар лапой — тоже.
static func _trial(cv: CanvasItem, c: Vector2, age: float) -> void:
	cv.draw_line(c+Vector2(-124,36),c+Vector2(124,36),SOIL,3)
	cv.draw_colored_polygon(PackedVector2Array([c+Vector2(-90,-6),c+Vector2(-18,-34),c+Vector2(-18,28),c+Vector2(-90,8)]),Color(AMBER,0.25))
	cv.draw_rect(Rect2(c+Vector2(-112,8),Vector2(22,28)),STONE_DARK)
	cv.draw_rect(Rect2(c+Vector2(-108,-8),Vector2(16,18)),AMBER)
	_shade(cv,c+Vector2(12,6+sin(age*3.0)*3.0),1.0)
	_paw(cv,c+Vector2(86,6))


## Почтовая сумка висит на крюке у лианы.
static func _vine(cv: CanvasItem, c: Vector2) -> void:
	cv.draw_line(c+Vector2(-46,-50),c+Vector2(-46,46),GRASS,4)
	for leaf in 4:
		cv.draw_circle(c+Vector2(-50+(leaf%2)*8,-34+leaf*22),5,GRASS)
	cv.draw_line(c+Vector2(-46,-40),c+Vector2(24,-40),WOOD_DARK,4)
	cv.draw_arc(c+Vector2(14,-32),6,-PI*0.5,PI*0.9,10,STONE,3)
	var bag := c+Vector2(14,8)
	cv.draw_line(c+Vector2(14,-26),bag+Vector2(-26,-16),WOOD_DARK,2)
	cv.draw_line(c+Vector2(14,-26),bag+Vector2(26,-16),WOOD_DARK,2)
	cv.draw_rect(Rect2(bag+Vector2(-28,-16),Vector2(56,40)),Color("#8a6a4a"))
	cv.draw_rect(Rect2(bag+Vector2(-12,6),Vector2(24,14)),PAPER)
	cv.draw_colored_polygon(PackedVector2Array([bag+Vector2(-28,-16),bag+Vector2(28,-16),bag+Vector2(0,4)]),Color("#6f5338"))
	cv.draw_rect(Rect2(bag+Vector2(-28,-16),Vector2(56,40)),INK,false,2)
	cv.draw_circle(bag+Vector2(0,1),3,AMBER)


## Листок заказа — уголь и линза — несут на склад.
static func _manifest(cv: CanvasItem, c: Vector2) -> void:
	var sheet := c+Vector2(-64,0)
	cv.draw_rect(Rect2(sheet+Vector2(-34,-44),Vector2(68,88)),PAPER)
	cv.draw_rect(Rect2(sheet+Vector2(-34,-44),Vector2(68,88)),INK,false,2)
	for lump in [Vector2(-20,-22),Vector2(-14,-27),Vector2(-24,-28)]:
		cv.draw_circle(sheet+lump,4,COAL)
	cv.draw_line(sheet+Vector2(-6,-24),sheet+Vector2(24,-24),INK,2)
	cv.draw_circle(sheet+Vector2(-19,4),7,GLASS)
	cv.draw_arc(sheet+Vector2(-19,4),7,0,TAU,16,INK,1.5)
	cv.draw_line(sheet+Vector2(-6,4),sheet+Vector2(24,4),INK,2)
	cv.draw_line(sheet+Vector2(-24,28),sheet+Vector2(24,28),Color("#9e8f7a"),2)
	var shed := c+Vector2(68,6)
	cv.draw_colored_polygon(PackedVector2Array([shed+Vector2(-46,-22),shed+Vector2(0,-48),shed+Vector2(46,-22)]),ROOF)
	cv.draw_rect(Rect2(shed+Vector2(-40,-22),Vector2(80,50)),WOOD)
	cv.draw_rect(Rect2(shed+Vector2(-16,-2),Vector2(32,30)),WOOD_DARK)
	for x in [-8.0,0.0,8.0]:
		cv.draw_line(shed+Vector2(x,-2),shed+Vector2(x,28),Color("#5e4234"),1)
	_arrow(cv,c+Vector2(-24,0),c+Vector2(18,0))


## Навес на двух столбах, под ним две балки для моста.
static func _timber(cv: CanvasItem, c: Vector2) -> void:
	cv.draw_line(c+Vector2(-124,38),c+Vector2(124,38),SOIL,3)
	cv.draw_line(c+Vector2(-84,38),c+Vector2(-84,-27),WOOD_DARK,5)
	cv.draw_line(c+Vector2(84,38),c+Vector2(84,-19),WOOD_DARK,5)
	cv.draw_colored_polygon(PackedVector2Array([c+Vector2(-104,-38),c+Vector2(104,-28),c+Vector2(104,-18),c+Vector2(-104,-28)]),Color("#6a4f3f"))
	for row in 2:
		var y := 30.0-row*11.0
		var r := Rect2(c+Vector2(-70+row*6,y-5),Vector2(140-row*12,10))
		cv.draw_rect(r,WOOD)
		cv.draw_rect(r,INK,false,1.5)
		cv.draw_circle(Vector2(r.position.x,c.y+y),4,Color("#d9a57f"))


## Ворота в каменной стене подняты, вода ушла: за ними сухая нижняя дорога.
static func _gate(cv: CanvasItem, c: Vector2) -> void:
	var wall := Rect2(c+Vector2(-112,-44),Vector2(224,82))
	cv.draw_rect(wall,STONE_DARK)
	for row in range(1,4):
		cv.draw_line(wall.position+Vector2(0,row*20),wall.position+Vector2(wall.size.x,row*20),ROCK,1)
	for row in 4:
		var x := 16.0 if row % 2 else 32.0
		while x < wall.size.x:
			cv.draw_line(wall.position+Vector2(x,row*20),wall.position+Vector2(x,minf(row*20+20,wall.size.y)),ROCK,1)
			x += 32.0
	cv.draw_rect(Rect2(c+Vector2(-36,-24),Vector2(72,62)),Color("#1f2733"))
	for i in 5:
		cv.draw_line(c+Vector2(-30+i*15,-24),c+Vector2(-30+i*15,-8),AMBER,3)
	cv.draw_line(c+Vector2(-36,-8),c+Vector2(36,-8),AMBER,3)
	cv.draw_line(c+Vector2(-36,37),c+Vector2(36,37),Color("#8a7a62"),4)
	cv.draw_line(c+Vector2(-112,40),c+Vector2(-60,40),Color(AQUA,0.7),2)
	cv.draw_line(c+Vector2(60,40),c+Vector2(112,40),Color(AQUA,0.7),2)


## Пустая полка, а по мокрой земле от неё уходит след колёс.
static func _tracks(cv: CanvasItem, c: Vector2) -> void:
	cv.draw_rect(Rect2(c+Vector2(-124,20),Vector2(248,24)),Color("#6b5a4e"))
	cv.draw_rect(Rect2(c+Vector2(-104,-28),Vector2(76,7)),WOOD)
	for x in [-98.0,-40.0]:
		cv.draw_line(c+Vector2(x,-21),c+Vector2(x+8,-10),WOOD_DARK,3)
	cv.draw_arc(c+Vector2(-66,-38),9,0,TAU,16,Color(GLASS,0.5),2)
	for i in 9:
		var x := -70.0+i*22.0
		var y := 34.0-i*1.2
		cv.draw_line(c+Vector2(x,y-6),c+Vector2(x+12,y-6),Color("#3a2e2a"),3)
		cv.draw_line(c+Vector2(x+4,y+2),c+Vector2(x+16,y+2),Color("#3a2e2a"),3)


## Узкий проход понизу: под скалой ползёт тень. Её остановит стена.
static func _west(cv: CanvasItem, c: Vector2, age: float) -> void:
	cv.draw_colored_polygon(PackedVector2Array([c+Vector2(-124,-46),c+Vector2(124,-46),c+Vector2(124,-4),c+Vector2(-124,4)]),ROCK)
	cv.draw_rect(Rect2(c+Vector2(-124,34),Vector2(248,12)),SOIL)
	_shade(cv,c+Vector2(-50+sin(age*2.0)*6.0,22),0.6)
	cv.draw_rect(Rect2(c+Vector2(38,2),Vector2(24,32)),STONE)
	for y in [10.0,18.0,26.0]:
		cv.draw_line(c+Vector2(38,y),c+Vector2(62,y),STONE_DARK,1)
	cv.draw_rect(Rect2(c+Vector2(38,2),Vector2(24,32)),INK,false,2)


## Уступ над площадкой: прожектор светит, и тень улетает от света.
static func _east(cv: CanvasItem, c: Vector2, age: float) -> void:
	cv.draw_line(c+Vector2(-124,40),c+Vector2(60,40),SOIL,3)
	cv.draw_colored_polygon(PackedVector2Array([c+Vector2(40,-6),c+Vector2(124,-6),c+Vector2(124,46),c+Vector2(60,46)]),ROCK)
	cv.draw_colored_polygon(PackedVector2Array([c+Vector2(66,-24),c+Vector2(-60,-46),c+Vector2(-60,6),c+Vector2(66,-10)]),Color(AMBER,0.22))
	cv.draw_rect(Rect2(c+Vector2(72,-28),Vector2(20,22)),STONE_DARK)
	cv.draw_rect(Rect2(c+Vector2(66,-24),Vector2(8,14)),AMBER)
	var flyer := c+Vector2(-84,-16+sin(age*3.0)*4.0)
	for side in [-1.0,1.0]:
		cv.draw_colored_polygon(PackedVector2Array([flyer+Vector2(side*8,-4),flyer+Vector2(side*26,-14),flyer+Vector2(side*16,4)]),SHADE)
	_shade(cv,flyer,0.55)


## Ящик с оранжевой лентой на снегу, рядом — следы маленьких лап.
static func _crate_ribbon(cv: CanvasItem, c: Vector2) -> void:
	cv.draw_rect(Rect2(c+Vector2(-124,30),Vector2(248,16)),SNOW)
	var box := c+Vector2(-40,2)
	cv.draw_rect(Rect2(box+Vector2(-36,-28),Vector2(72,56)),WOOD)
	cv.draw_rect(Rect2(box+Vector2(-5,-28),Vector2(10,56)),RIBBON)
	cv.draw_rect(Rect2(box+Vector2(-36,-4),Vector2(72,8)),RIBBON)
	cv.draw_rect(Rect2(box+Vector2(-36,-28),Vector2(72,56)),INK,false,2)
	cv.draw_circle(box+Vector2(-7,-31),6,RIBBON)
	cv.draw_circle(box+Vector2(7,-31),6,RIBBON)
	for i in 4:
		var p := c+Vector2(20+i*26,38-(i%2)*6)
		cv.draw_circle(p,3,Color("#9aa3b0"))
		for t in 3:
			cv.draw_circle(p+Vector2(-3+t*3,-4),1.5,Color("#9aa3b0"))


## Холодная печка на почте Снега: в топке пусто, рядом уголь из Мурграда.
static func _stove(cv: CanvasItem, c: Vector2) -> void:
	cv.draw_line(c+Vector2(-124,34),c+Vector2(124,34),SOIL,3)
	var s := c+Vector2(-20,4)
	cv.draw_rect(Rect2(s+Vector2(10,-50),Vector2(12,28)),Color("#6f5a54"))
	cv.draw_rect(Rect2(s+Vector2(-30,-24),Vector2(60,54)),Color("#8a6a5c"))
	cv.draw_rect(Rect2(s+Vector2(-18,0),Vector2(36,22)),Color("#241f25"))
	cv.draw_rect(Rect2(s+Vector2(-30,-24),Vector2(60,54)),INK,false,2)
	for flake in 4:
		cv.draw_circle(s+Vector2(-48+flake*5,-40+flake*8),2.5,Color("#bfe6ff"))
	for lump in [Vector2(56,27),Vector2(68,27),Vector2(62,19),Vector2(80,28),Vector2(74,20)]:
		cv.draw_circle(c+lump,6,COAL)
	_arrow(cv,c+Vector2(46,8),c+Vector2(14,8))


## Ступеньки (или уступы скалы) вверх, наверху — маяк.
static func _climb(cv: CanvasItem, c: Vector2, rocky: bool) -> void:
	cv.draw_line(c+Vector2(-124,40),c+Vector2(124,40),SOIL,3)
	for i in 5:
		var top := 28.0-i*14.0
		var r := Rect2(c+Vector2(-112+i*30,top),Vector2(30,40.0-top))
		if rocky:
			cv.draw_colored_polygon(PackedVector2Array([r.position+Vector2(0,4),r.position+Vector2(12,0),r.position+Vector2(30,3),r.end,Vector2(r.position.x,r.end.y)]),ROCK if i % 2 else STONE_DARK)
		else:
			cv.draw_rect(r,WOOD)
			cv.draw_rect(r,INK,false,1.5)
	var tower := c+Vector2(84,0)
	cv.draw_colored_polygon(PackedVector2Array([tower+Vector2(-14,40),tower+Vector2(14,40),tower+Vector2(9,-14),tower+Vector2(-9,-14)]),Color("#c9c2b8"))
	for band in 2:
		cv.draw_rect(Rect2(tower+Vector2(-12+band*2,4+band*16),Vector2(24-band*4,5)),Color("#d0574e"))
	cv.draw_rect(Rect2(tower+Vector2(-11,-32),Vector2(22,18)),Color("#50677a"))
	cv.draw_circle(tower+Vector2(0,-23),5,AMBER)
	cv.draw_colored_polygon(PackedVector2Array([tower+Vector2(-15,-32),tower+Vector2(0,-44),tower+Vector2(15,-32)]),ROOF)
