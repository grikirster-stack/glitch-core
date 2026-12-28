extends "res://tools/video/informatics_shorts_folk.gd"
## Актёры шортсов «Робототехника с котиками» (tools/video/robotics_shorts_director.py): те же котики
## Тим и Кир с прямыми лапками, что в шортсах физики и информатики, и роботы. Роботы нарисованы в цветах
## заводного котика игры (ClockworkConsole.CAT: кремовая эмаль, голубовато-серая рама, тёмные глаза-экраны,
## розовый носик, жёлтый ключик): робот-котик на колёсах, пылесос-шайба, луноход на экране, кран-тележка.
## Настоящий заводной котик в кадре не нужен: роботы шортсов делают то, чего у него нет. Реквизит —
## рисунок в тех же цветах и с тем же контуром, что у шортсов физики: ящик, кружка, бадья, миска, кран.

const _RPAL: Dictionary = preload("res://scripts/autoload/db.gd").PAL
const R_FRAME: Color = _RPAL["frame"]
const R_METAL: Color = _RPAL["metal"]
const R_HI: Color = _RPAL["metal_hi"]
const R_SHADE: Color = _RPAL["metal_d"]
const R_SCREEN: Color = _RPAL["screen"]
const R_GLINT: Color = _RPAL["screen_hi"]
const R_KEY: Color = _RPAL["hazard"]
const R_BIO: Color = _RPAL["bio"]
const R_NOSE: Color = Color("#F2B8A0")          ## носик заводного котика (ClockworkConsole.C_NOSE)
const LAMP_REC: Color = Color("#FF5A4A")        ## запись — красная
const LAMP_PLAY: Color = Color("#6FE38A")       ## повтор и «вперёд» — зелёная
const LAMP_OFF: Color = Color("#5A3A40")
const CUP: Array = [Color("#FFFBF2"), Color("#E2D8C8")]
const CUP_STRIPE: Color = Color("#FF8FA8")
const SPONGE: Array = [Color("#FFF2A0"), Color("#F6D84A"), Color("#C8A032")]
const FOAM_EDGE: Color = Color("#A9C4DC")
const KIR_FUR: Color = Color("#3A3238")         ## окрас Кира — «Уголёк» (Avatar.CAT_COATS)
const KIR_CHIN: Color = Color("#F4EEE6")
const KIR_EYE: Color = Color("#F2D24A")
const CARDBOARD: Color = Color("#C8A06A")
const SPACE: Color = Color("#0B0810")
const MOON_SOIL: Array = [Color("#C8CEDA"), Color("#9AA0AE"), Color("#6A7080"), Color("#4E5464")]
const EARTH: Array = [Color("#4A90E8"), Color("#5CC870"), Color("#FFFFFF")]
const MILK_T: Array = [Color("#FFFFFF"), Color("#F4EFE4"), Color("#D6CCBA")]     ## молоко: блик, тело, край
const BOWL: Array = [Color("#9CD0F4"), Color("#6CB8F0"), Color("#3F80B8")]
const TIN: Array = [Color("#F2F5FA"), Color("#BCC4D0"), Color("#7A8290")]
const TIN_LABEL: Color = Color("#E8607A")
const COIL_BOX: Color = Color("#3E4458")
const WAVE: Color = Color("#B8FFF0")


# ------------------------------------------------------------------ РОБОТ-КОТИК

## Робот-котик на колёсах, смотрит по face; at — земля между колёсами. Числа: eyes — глаза-экраны
## (0 — открыты, 1 — прищур «ну-ну», 2 — дужки радости, 3 — крестики, 4 — погасли), gx — куда смотрят
## (±1 px); lamp — лампочка на усике (0 — не горит, 1 — запись: мигает красным, 2 — повтор: зелёная);
## run 1 — ключик крутится, корпус подрагивает; roll — пройдено колёсами, px; arms 6 — рука к (hx, hy),
## 7 — ещё и задняя к (kx, ky), grip 1 — схват сжат; mask 1 — на лице картонная маска Кира;
## tilt — наклон, °; hop — подскок, px; wet 0…1 — мокрый; mouth — говорит динамик (волны).
func _paint_robot(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var run: bool = a.v("run") > 0.5
	var bob: float = 1.0 if run and fmod(a.age, 0.25) < 0.125 else 0.0
	var base: Transform2D = Transform2D(deg_to_rad(a.v("tilt")) * float(a.face),
			Vector2(float(a.face) * a.v("wide", 1.0), 1.0) * a.v("zoom", 1.0), 0.0,
			(a.at - Vector2(0.0, a.v("hop"))).round())
	cv.draw_set_transform_matrix(base)
	var arms: int = int(roundf(a.v("arms")))
	var grip: float = a.v("grip")
	if arms == 7:
		_robo_arm(cv, Vector2(-1.0, -11.0 - bob), Vector2(a.v("kx", 6.0), a.v("ky", -10.0)), grip)
	var roll: float = a.v("roll")
	for wx in [-4.0, 4.0]:
		_robo_wheel(cv, Vector2(wx, -4.0), roll)
	cv.draw_set_transform_matrix(base.translated_local(Vector2(0.0, -bob)))
	# Ключик сзади: пока робот заведён, поворачивается.
	_part(cv, [Rect2(-9.0, -11.0, 2.0, 1.0)], R_FRAME)
	if run and fmod(a.age, 0.4) < 0.2:
		_part(cv, [Rect2(-11.0, -14.0, 1.0, 8.0)], R_KEY)
	else:
		_part(cv, [Rect2(-12.0, -14.0, 3.0, 3.0), Rect2(-12.0, -9.0, 3.0, 3.0), Rect2(-11.0, -11.0, 1.0, 2.0)], R_KEY)
		_fill(cv, [Rect2(-11.0, -13.0, 1.0, 1.0), Rect2(-11.0, -8.0, 1.0, 1.0)], R_KEY.darkened(0.3))
	# Корпус.
	_part(cv, [Rect2(-7.0, -14.0, 15.0, 8.0)], R_METAL)
	_fill(cv, [Rect2(-6.0, -14.0, 13.0, 1.0)], R_HI)
	_fill(cv, [Rect2(7.0, -13.0, 1.0, 7.0), Rect2(-6.0, -7.0, 13.0, 1.0)], R_SHADE)
	_fill(cv, [Rect2(-5.0, -12.0, 1.0, 1.0), Rect2(-5.0, -9.0, 1.0, 1.0)], R_SHADE)
	_fill(cv, [Rect2(4.0, -12.0, 3.0, 1.0), Rect2(4.0, -10.0, 3.0, 1.0)], R_FRAME)      # динамик
	# Голова с ушками и усиком.
	_part(cv, [Rect2(1.0, -30.0, 1.0, 4.0)], R_FRAME)
	_part(cv, [Rect2(0.0, -32.0, 3.0, 2.0)], _lamp_color(a))
	_part(cv, [Rect2(-5.0, -28.0, 3.0, 2.0), Rect2(-4.0, -29.0, 1.0, 1.0),
			Rect2(4.0, -28.0, 3.0, 2.0), Rect2(5.0, -29.0, 1.0, 1.0)], R_METAL)
	_part(cv, [Rect2(-5.0, -26.0, 13.0, 12.0), Rect2(-6.0, -25.0, 15.0, 10.0)], R_METAL)
	_fill(cv, [Rect2(-4.0, -28.0, 1.0, 2.0), Rect2(5.0, -28.0, 1.0, 2.0)], R_SHADE)
	_fill(cv, [Rect2(-4.0, -26.0, 11.0, 1.0), Rect2(-5.0, -25.0, 1.0, 1.0)], R_HI)
	_fill(cv, [Rect2(8.0, -24.0, 1.0, 9.0), Rect2(-4.0, -15.0, 12.0, 1.0)], R_SHADE)
	if a.v("mask") > 0.5:
		_kir_mask(cv, Vector2(2.0, -21.0), a.v("wet"))
	else:
		_robo_eyes(cv, a)
		_fill(cv, [Rect2(3.0, -18.0, 2.0, 1.0)], R_NOSE)
	# Рука: прямая, без локтя; в покое прижата к корпусу.
	if arms == 6 or arms == 7:
		_robo_arm(cv, Vector2(3.0, -11.0), Vector2(a.v("hx", 10.0), a.v("hy", -10.0)) + Vector2(0.0, bob), grip)
	else:
		_part(cv, [Rect2(1.0, -12.0, 2.0, 4.0)], R_FRAME)
		_part(cv, [Rect2(1.0, -8.0, 3.0, 2.0)], R_SHADE)
	if a.v("wet") > 0.3:
		for i in 5:
			var k: float = fposmod(a.age * 1.4 + float(i) * 0.23, 1.0)
			_fill(cv, [Rect2(Vector2(-6.0 + float(i) * 3.4, -20.0 + k * k * 18.0).round(), Vector2(1.0, 2.0))], DROP[i % 2])
	if a.says():
		_robo_waves(cv, Vector2(9.0, -11.0), a.age)


## Цвет лампочки на усике: запись мигает красным, повтор горит зелёным.
func _lamp_color(a: Actor) -> Color:
	match int(roundf(a.v("lamp"))):
		1:
			return LAMP_REC if fmod(a.age, 0.5) < 0.3 else LAMP_OFF
		2:
			return LAMP_PLAY
		3:
			return LAMP_REC
	return LAMP_OFF


func _glow_robot(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var lamp: int = int(roundf(a.v("lamp")))
	if lamp == 0 or (lamp == 1 and fmod(a.age, 0.5) >= 0.3):
		return
	var bob: float = 1.0 if a.v("run") > 0.5 and fmod(a.age, 0.25) < 0.125 else 0.0
	cv.draw_set_transform_matrix(Transform2D(deg_to_rad(a.v("tilt")) * float(a.face),
			Vector2(float(a.face) * a.v("wide", 1.0), 1.0) * a.v("zoom", 1.0), 0.0,
			(a.at - Vector2(0.0, a.v("hop") + bob)).round()))
	var c: Color = _lamp_color(a)
	cv.draw_rect(Rect2(-2.0, -34.0, 7.0, 6.0), Color(c, 0.25))
	cv.draw_rect(Rect2(0.0, -32.0, 3.0, 2.0), c.lightened(0.3))


## Глаза-экраны робота: прямоугольники цвета экрана с бликом; прищур, радость, крестики, погасли.
func _robo_eyes(cv: CanvasItem, a: Actor) -> void:
	var g: float = clampf(roundf(a.v("gx")), -1.0, 1.0)
	var blink: bool = fmod(a.age + 0.4, 3.1) < 0.1
	match int(roundf(a.v("eyes"))):
		1:
			_fill(cv, [Rect2(0.0 + g, -20.0, 3.0, 1.0), Rect2(5.0 + g, -20.0, 3.0, 1.0)], R_SCREEN)
			_fill(cv, [Rect2(0.0 + g, -22.0, 3.0, 1.0), Rect2(5.0 + g, -22.0, 3.0, 1.0)], R_SHADE)
		2:
			_fill(cv, [Rect2(0.0, -20.0, 1.0, 1.0), Rect2(1.0, -21.0, 1.0, 1.0), Rect2(2.0, -20.0, 1.0, 1.0),
					Rect2(5.0, -20.0, 1.0, 1.0), Rect2(6.0, -21.0, 1.0, 1.0), Rect2(7.0, -20.0, 1.0, 1.0)], R_SCREEN)
		3:
			for x0 in [0.0, 5.0]:
				_fill(cv, [Rect2(x0, -22.0, 1.0, 1.0), Rect2(x0 + 2.0, -22.0, 1.0, 1.0), Rect2(x0 + 1.0, -21.0, 1.0, 1.0),
						Rect2(x0, -20.0, 1.0, 1.0), Rect2(x0 + 2.0, -20.0, 1.0, 1.0)], R_SCREEN)
		4:
			_fill(cv, [Rect2(0.0, -20.0, 2.0, 1.0), Rect2(5.0, -20.0, 2.0, 1.0)], R_SHADE)
		_:
			if blink:
				_fill(cv, [Rect2(0.0 + g, -20.0, 2.0, 1.0), Rect2(5.0 + g, -20.0, 2.0, 1.0)], R_SCREEN)
			else:
				_fill(cv, [Rect2(0.0 + g, -22.0, 2.0, 3.0), Rect2(5.0 + g, -22.0, 2.0, 3.0)], R_SCREEN)
				_fill(cv, [Rect2(0.0 + g, -22.0, 1.0, 1.0), Rect2(5.0 + g, -22.0, 1.0, 1.0)], R_GLINT)


## Колесо робота: тёмный обод, ступица и спица — спица крутится, когда робот едет (roll — пройдено, px).
func _robo_wheel(cv: CanvasItem, c: Vector2, roll: float) -> void:
	_part(cv, [Rect2(c.x - 3.0, c.y - 2.0, 7.0, 5.0), Rect2(c.x - 2.0, c.y - 3.0, 5.0, 7.0)], R_SCREEN)
	var t: float = roll / 3.0
	var p: Vector2 = (c + Vector2(cos(t), sin(t)) * 2.0).round()
	_fill(cv, [Rect2(p, Vector2.ONE)], R_SHADE)
	_fill(cv, [Rect2(c, Vector2.ONE)], R_FRAME)


## Прямая рука робота от плеча from к схвату to (px рисунка): рама в два пикселя с контуром, на конце —
## схват из двух пальцев, раскрыт по ходу руки (grip 1 — сжат).
func _robo_arm(cv: CanvasItem, from: Vector2, to: Vector2, grip: float) -> void:
	var rects: Array = []
	var steps: int = maxi(1, ceili(from.distance_to(to)))
	for i in steps + 1:
		var p: Vector2 = from.lerp(to, float(i) / float(steps)).round()
		rects.append(Rect2(p - Vector2(1.0, 1.0), Vector2(2.0, 2.0)))
	_part(cv, rects, R_FRAME)
	var h: Vector2 = to.round()
	var d: Vector2 = to - from
	var o: float = 0.0 if grip > 0.5 else 1.0
	var claw: Array = []
	if absf(d.x) >= absf(d.y):
		var s: float = 1.0 if d.x >= 0.0 else -1.0
		claw = [Rect2(h.x - 1.0, h.y - 2.0, 2.0, 4.0),
				Rect2(h.x + (1.0 if s > 0.0 else -3.0), h.y - 2.0 - o, 2.0, 1.0),
				Rect2(h.x + (1.0 if s > 0.0 else -3.0), h.y + 1.0 + o, 2.0, 1.0)]
	else:
		var s: float = 1.0 if d.y >= 0.0 else -1.0
		claw = [Rect2(h.x - 2.0, h.y - 1.0, 4.0, 2.0),
				Rect2(h.x - 2.0 - o, h.y + (1.0 if s > 0.0 else -3.0), 1.0, 2.0),
				Rect2(h.x + 1.0 + o, h.y + (1.0 if s > 0.0 else -3.0), 1.0, 2.0)]
	_part(cv, claw, R_SHADE)


## Волны из динамика: три дужки расходятся вперёд и тают.
func _robo_waves(cv: CanvasItem, at: Vector2, age: float) -> void:
	for i in 3:
		var k: float = fposmod(age * 2.2 - float(i) * 0.33, 1.0)
		var r: float = 2.0 + 7.0 * k
		for j in 5:
			var t: float = deg_to_rad(-40.0 + 20.0 * float(j))
			_fill(cv, [Rect2((at + Vector2(cos(t) * r, sin(t) * r)).round(), Vector2.ONE)], Color(WAVE, 1.0 - k))


## Картонная маска с мордочкой Кира (чёрная, с белой грудкой и жёлтыми глазами) — нарисована на картоне:
## снизу справа виден край картона. c — середина; wet — размокла.
func _kir_mask(cv: CanvasItem, c: Vector2, wet: float) -> void:
	var fur: Color = KIR_FUR.lerp(Color("#3A6E9A"), 0.25 * wet)
	var face: Array = [Rect2(-6.0, -4.0, 13.0, 9.0), Rect2(-5.0, -5.0, 11.0, 11.0),
			Rect2(-6.0, -7.0, 3.0, 3.0), Rect2(-6.0, -8.0, 2.0, 1.0), Rect2(-6.0, -9.0, 1.0, 1.0),
			Rect2(4.0, -7.0, 3.0, 3.0), Rect2(5.0, -8.0, 2.0, 1.0), Rect2(6.0, -9.0, 1.0, 1.0)]
	var moved: Array = []
	var edge: Array = []
	for r in face:
		moved.append(Rect2((r as Rect2).position + c, (r as Rect2).size))
		edge.append(Rect2((r as Rect2).position + c + Vector2(1.0, 1.0), (r as Rect2).size))
	_part(cv, edge, CARDBOARD)
	_part(cv, moved, fur)
	_fill(cv, [Rect2(c + Vector2(-3.0, 1.0), Vector2(7.0, 4.0)), Rect2(c + Vector2(-2.0, 0.0), Vector2(5.0, 1.0))], KIR_CHIN)
	_fill(cv, [Rect2(c + Vector2(-4.0, -3.0), Vector2(3.0, 3.0)), Rect2(c + Vector2(2.0, -3.0), Vector2(3.0, 3.0))], KIR_EYE)
	_fill(cv, [Rect2(c + Vector2(-3.0, -3.0), Vector2(1.0, 3.0)), Rect2(c + Vector2(3.0, -3.0), Vector2(1.0, 3.0))], OUT)
	_fill(cv, [Rect2(c + Vector2(-1.0, 1.0), Vector2(3.0, 1.0))], PAD)
	_fill(cv, [Rect2(c + Vector2(-1.0, 3.0), Vector2(1.0, 1.0)), Rect2(c + Vector2(1.0, 3.0), Vector2(1.0, 1.0)),
			Rect2(c + Vector2(0.0, 2.0), Vector2(1.0, 1.0))], OUT)
	_fill(cv, [Rect2(c + Vector2(-5.0, -7.0), Vector2(1.0, 2.0)), Rect2(c + Vector2(5.0, -7.0), Vector2(1.0, 2.0))], PAD_D)


## Маска сама по себе (слетела с робота): at — середина, spin — поворот, °; wet — размокла.
func _paint_mask(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")), Vector2(float(a.face), 1.0))
	_kir_mask(cv, Vector2.ZERO, a.v("wet"))


# ------------------------------------------------------------------ ПУЛЬТ

## Пульт в лапке: at — середина; go 1 — горит зелёная кнопка («вперёд», «повтор»), stop 1 — красная
## («стоп», «запись»). Кнопки чуть утоплены, пока горят.
func _paint_remote(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	_part(cv, [Rect2(-5.0, -8.0, 1.0, 5.0)], R_FRAME)
	_part(cv, [Rect2(-4.0, -3.0, 9.0, 6.0)], R_FRAME)
	_fill(cv, [Rect2(-4.0, -3.0, 9.0, 1.0)], R_FRAME.lightened(0.3))
	_fill(cv, [Rect2(-5.0, -9.0, 1.0, 1.0)], R_KEY)
	var go: bool = a.v("go") > 0.5
	var stop: bool = a.v("stop") > 0.5
	_fill(cv, [Rect2(-3.0, -1.0 + (1.0 if go else 0.0), 3.0, 2.0)], LAMP_PLAY if go else LAMP_PLAY.darkened(0.5))
	_fill(cv, [Rect2(1.0, -1.0 + (1.0 if stop else 0.0), 3.0, 2.0)], LAMP_REC if stop else LAMP_REC.darkened(0.5))


func _glow_remote(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	if a.v("go") > 0.5:
		cv.draw_rect(Rect2(-5.0, -2.0, 7.0, 5.0), Color(LAMP_PLAY, 0.3))
	if a.v("stop") > 0.5:
		cv.draw_rect(Rect2(-1.0, -2.0, 7.0, 5.0), Color(LAMP_REC, 0.3))


# ------------------------------------------------------------------ ЯЩИК И КРУЖКА

## Деревянный ящик-столик: at — середина низа; w, h — ширина и высота, px.
func _paint_crate(cv: CanvasItem, a: Actor) -> void:
	var w: float = a.v("w", 14.0)
	var h: float = a.v("h", 14.0)
	_place(cv, a.at)
	var x0: float = -roundf(w * 0.5)
	_part(cv, [Rect2(x0, -h, w, h)], WOOD[1])
	_fill(cv, [Rect2(x0, -h, w, 1.0)], WOOD[0])
	var y: float = -h + 5.0
	while y < -1.0:
		_fill(cv, [Rect2(x0 + 1.0, y, w - 2.0, 1.0)], WOOD[2])
		y += 5.0
	_fill(cv, [Rect2(x0, -h + 1.0, 2.0, h - 1.0), Rect2(x0 + w - 2.0, -h + 1.0, 2.0, h - 1.0)], WOOD[2])
	_fill(cv, [Rect2(x0, -h + 1.0, 1.0, h - 1.0)], WOOD[0].darkened(0.1))


## Кружка с молоком: at — середина донышка; spin — поворот вокруг середины, ° (падает — кувыркается).
func _paint_cup(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform((a.at + Vector2(0.0, -3.0)).round(), deg_to_rad(a.v("spin")), Vector2(float(a.face), 1.0))
	_part(cv, [Rect2(3.0, -2.0, 3.0, 1.0), Rect2(5.0, -2.0, 1.0, 4.0), Rect2(3.0, 1.0, 3.0, 1.0)], CUP[1])
	_part(cv, [Rect2(-3.0, -3.0, 6.0, 6.0)], CUP[0])
	_fill(cv, [Rect2(2.0, -2.0, 1.0, 5.0), Rect2(-3.0, 2.0, 6.0, 1.0)], CUP[1])
	_fill(cv, [Rect2(-3.0, -1.0, 6.0, 1.0)], CUP_STRIPE)
	_fill(cv, [Rect2(-2.0, -3.0, 4.0, 1.0)], MILK_T[1])


## Осколки кружки: разлетаются из at по дугам и остаются лежать на земле (на высоте at).
func _paint_shards(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var n: int = int(a.v("count", 7.0))
	var wide: float = a.v("wide", 14.0)
	var high: float = a.v("high", 8.0)
	var fly: float = a.v("fly", 0.4)
	for i in n:
		var side: float = _rnd(i, 21.0) * 2.0 - 1.0
		var k: float = clampf(a.age / (fly * (0.7 + 0.6 * _rnd(i, 22.0))), 0.0, 1.0)
		var p: Vector2 = a.at + Vector2(side * wide * (0.4 + 0.6 * _rnd(i, 24.0)) * k,
				-4.0 * high * (0.4 + 0.6 * _rnd(i, 23.0)) * k * (1.0 - k))
		var size: Vector2 = [Vector2(2.0, 1.0), Vector2(1.0, 2.0), Vector2(2.0, 2.0)][i % 3]
		_part(cv, [Rect2(p.round() - Vector2(0.0, size.y), size)], CUP[0] if i % 3 != 1 else CUP_STRIPE)


# ------------------------------------------------------------------ ПЫЛЕСОС

## Робот-пылесос — шайба в цветах заводного котика, с ушками: at — середина низа; bump 0…1 — бампер
## вдавлен (стукнулся); run 1 — щётка крутится и лампочка горит; wide — сжатие по ширине (разворот).
func _paint_vacuum(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform_matrix(Transform2D(0.0, Vector2(float(a.face) * a.v("wide", 1.0), 1.0), 0.0, a.at.round()))
	var push: float = roundf(clampf(a.v("bump"), 0.0, 1.0) * 2.0)
	var run: bool = a.v("run") > 0.5
	_part(cv, [Rect2(4.0, -10.0, 2.0, 2.0), Rect2(4.0, -11.0, 1.0, 1.0), Rect2(8.0, -10.0, 2.0, 2.0), Rect2(9.0, -11.0, 1.0, 1.0)], R_METAL)
	_part(cv, [Rect2(-11.0, -8.0, 21.0, 1.0), Rect2(-12.0, -7.0, 23.0, 6.0)], R_METAL)
	_fill(cv, [Rect2(-10.0, -8.0, 19.0, 1.0)], R_HI)
	_fill(cv, [Rect2(-12.0, -2.0, 23.0, 1.0)], R_SHADE)
	_fill(cv, [Rect2(-11.0, -5.0, 19.0, 1.0)], R_FRAME)
	_fill(cv, [Rect2(5.0, -10.0, 1.0, 1.0), Rect2(9.0, -10.0, 1.0, 1.0)], R_SHADE)
	_fill(cv, [Rect2(6.0, -7.0, 1.0, 2.0), Rect2(8.0, -7.0, 1.0, 2.0)], R_SCREEN)
	_fill(cv, [Rect2(-10.0, -7.0, 2.0, 1.0)], R_BIO if run else R_SHADE)
	_part(cv, [Rect2(11.0 - push, -7.0, 2.0, 6.0)], R_FRAME.lightened(0.35) if push > 0.0 else R_FRAME)
	_part(cv, [Rect2(-8.0, -1.0, 4.0, 1.0), Rect2(3.0, -1.0, 4.0, 1.0)], R_SCREEN)
	# Щётка спереди внизу.
	if run and int(a.age * 20.0) % 2 == 0:
		_fill(cv, [Rect2(8.0, -1.0, 3.0, 1.0), Rect2(9.0, -2.0, 1.0, 3.0)], R_KEY)
	else:
		_fill(cv, [Rect2(8.0, -2.0, 1.0, 1.0), Rect2(10.0, -2.0, 1.0, 1.0), Rect2(9.0, -1.0, 1.0, 1.0),
				Rect2(8.0, 0.0, 1.0, 1.0), Rect2(10.0, 0.0, 1.0, 1.0)], R_KEY)


# ------------------------------------------------------------------ БАДЬЯ, ГУБКА, ПЕНА

## Деревянная бадья с пеной: at — середина низа; w — ширина по верху, h — высота, px; foam 0…1 — пена.
func _paint_tub(cv: CanvasItem, a: Actor) -> void:
	var w: float = a.v("w", 34.0)
	var h: float = a.v("h", 10.0)
	_place(cv, a.at)
	var half: float = roundf(w * 0.5)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	_pc_face(pc, PackedVector2Array([Vector2(-half, -h), Vector2(half, -h), Vector2(half - 3.0, -1.0), Vector2(-half + 3.0, -1.0)]), WOOD[1])
	var x: float = -half + 4.0
	while x < half - 3.0:
		pc.draw_rect(Rect2(x, -h + 1.0, 1.0, h - 2.0), WOOD[2])
		x += 6.0
	pc.draw_rect(Rect2(-half + 1.0, -h + 1.0, w - 2.0, 1.0), WOOD[0])
	pc.draw_rect(Rect2(-half + 1.0, -h + 3.0, w - 2.0, 1.0), HOOP)
	pc.draw_rect(Rect2(-half + 3.0, -4.0, w - 6.0, 1.0), HOOP)
	var foam: float = clampf(a.v("foam"), 0.0, 1.0)
	if foam < 0.05:
		return
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	var n: int = int(roundf(w / 4.0))
	var blobs: Array = []
	for i in n:
		var s: float = (float(i) + 0.5) / float(n)
		var bx: float = lerpf(-half + 2.0, half - 2.0, s)
		var by: float = -h - 1.0 - roundf(_rnd(i, 31.0) * 2.0 + sin(a.age * 3.0 + float(i)) * 0.6)
		var r: float = roundf((2.0 + 2.0 * _rnd(i, 32.0)) * foam)
		blobs.append([Vector2(bx, by).round(), r])
	for b in blobs:
		_disc(cv, b[0], float(b[1]) + 1.0, float(b[1]) + 1.0, FOAM_EDGE)
	for b in blobs:
		_disc(cv, b[0], float(b[1]), float(b[1]), Color.WHITE)
	for b in blobs:
		if float(b[1]) >= 2.0:
			cv.draw_rect(Rect2((b[0] as Vector2) + Vector2(-1.0, -float(b[1]) + 1.0), Vector2.ONE), Color("#E4F4FF"))


## Губка в лапке: at — середина; мыльная, пока foam 1.
func _paint_sponge(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at, a.face)
	_part(cv, [Rect2(-3.0, -2.0, 7.0, 4.0)], SPONGE[1])
	_fill(cv, [Rect2(-3.0, -2.0, 7.0, 1.0)], SPONGE[0])
	_fill(cv, [Rect2(-2.0, 0.0, 1.0, 1.0), Rect2(1.0, -1.0, 1.0, 1.0), Rect2(2.0, 1.0, 1.0, 1.0)], SPONGE[2])
	if a.v("foam") > 0.5:
		_disc(cv, Vector2(-1.0, -3.0), 2.0, 2.0, FOAM_EDGE)
		_disc(cv, Vector2(-1.0, -3.0), 1.0, 1.0, Color.WHITE)
		_disc(cv, Vector2(3.0, -3.0), 1.0, 1.0, Color.WHITE)


# ------------------------------------------------------------------ ЛУНОХОД

## Экран лунохода на стойке: at — земля под серединой. На экране — Луна: чёрное небо, звёзды, Земля,
## серый грунт и кратер; на грунте луноход — маленький робот-котик. rx — где луноход (px от левого края
## экрана), roll — пройдено (колёса), fall 0…1 — валится в кратер (1 — лежит колёсами вверх). Над экраном —
## дорога сигнала: Земля слева, Луна справа, пунктир между ними (сами сигналы — актёры pulse).
func _paint_moonscreen(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	# Стойка.
	_part(cv, [Rect2(-14.0, -22.0, 3.0, 22.0), Rect2(11.0, -22.0, 3.0, 22.0)], R_FRAME)
	_part(cv, [Rect2(-18.0, -2.0, 11.0, 2.0), Rect2(7.0, -2.0, 11.0, 2.0)], R_FRAME)
	# Рамка и экран.
	_part(cv, [Rect2(-32.0, -66.0, 64.0, 44.0)], R_FRAME)
	_fill(cv, [Rect2(-32.0, -66.0, 64.0, 1.0)], R_FRAME.lightened(0.3))
	_fill(cv, [Rect2(-30.0, -64.0, 60.0, 40.0)], SPACE)
	for i in 18:
		var sx: float = -29.0 + floorf(_rnd(i, 41.0) * 58.0)
		var sy: float = -63.0 + floorf(_rnd(i, 42.0) * 22.0)
		var tw: float = 0.55 + 0.45 * sin(a.age * 2.0 + float(i) * 1.3)
		cv.draw_rect(Rect2(sx, sy, 1.0, 1.0), Color(1.0, 1.0, 1.0, tw))
	# Земля в чёрном небе.
	_disc(cv, Vector2(-20.0, -55.0), 5.0, 5.0, EARTH[0])
	_fill(cv, [Rect2(-23.0, -58.0, 3.0, 2.0), Rect2(-19.0, -54.0, 4.0, 2.0), Rect2(-22.0, -52.0, 2.0, 1.0)], EARTH[1])
	_fill(cv, [Rect2(-21.0, -59.0, 3.0, 1.0)], EARTH[2])
	# Грунт и кратер.
	var ground: float = -36.0
	_fill(cv, [Rect2(-30.0, ground, 60.0, 12.0)], MOON_SOIL[1])
	_fill(cv, [Rect2(-30.0, ground, 60.0, 1.0)], MOON_SOIL[0])
	for i in 10:
		var gx: float = -29.0 + floorf(_rnd(i, 43.0) * 56.0)
		var gy: float = ground + 2.0 + floorf(_rnd(i, 44.0) * 9.0)
		cv.draw_rect(Rect2(gx, gy, 2.0, 1.0), MOON_SOIL[2])
	var crater: Vector2 = Vector2(15.0, ground + 2.0)
	_disc(cv, crater, 8.0, 3.0, MOON_SOIL[3])
	_fill(cv, [Rect2(crater.x - 8.0, ground - 1.0, 3.0, 1.0), Rect2(crater.x + 5.0, ground - 1.0, 3.0, 1.0)], MOON_SOIL[0])
	# Луноход.
	var fall: float = clampf(a.v("fall"), 0.0, 1.0)
	var feet: Vector2 = Vector2(-30.0 + a.v("rx", 10.0), ground)
	if fall > 0.0:
		feet = feet.lerp(crater + Vector2(0.0, -3.0), fall)
	cv.draw_set_transform((a.at + feet).round(), deg_to_rad(180.0 * fall), Vector2.ONE)
	_rover(cv, a.v("roll"), fall)
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	# Полоски экрана.
	for y in range(-64, -24, 2):
		cv.draw_rect(Rect2(-30.0, float(y), 60.0, 1.0), Color(1.0, 1.0, 1.0, 0.04))
	# Дорога сигнала над экраном: Земля — пунктир — Луна.
	var road: float = -80.0
	for x in range(-30, 31, 3):
		cv.draw_rect(Rect2(float(x), road, 1.0, 1.0), Color("#8A8FA0"))
	_disc(cv, Vector2(-38.0, road), 5.0, 5.0, OUT)
	_disc(cv, Vector2(-38.0, road), 4.0, 4.0, EARTH[0])
	_fill(cv, [Rect2(-40.0, road - 3.0, 2.0, 2.0), Rect2(-37.0, road, 3.0, 2.0)], EARTH[1])
	_disc(cv, Vector2(38.0, road), 4.0, 4.0, OUT)
	_disc(cv, Vector2(38.0, road), 3.0, 3.0, MOON_SOIL[0])
	_fill(cv, [Rect2(37.0, road - 2.0, 2.0, 1.0), Rect2(38.0, road + 1.0, 1.0, 1.0)], MOON_SOIL[2])
	pc.draw_rect(Rect2(-1.0, -24.0, 2.0, 2.0), R_SHADE)


## Луноход: маленький робот-котик на четырёх колёсах (px от середины низа, смотрит вправо).
func _rover(cv: CanvasItem, roll: float, fall: float) -> void:
	var spin: int = int(roll / 2.0) % 2
	_part(cv, [Rect2(-5.0, -3.0, 3.0, 3.0), Rect2(3.0, -3.0, 3.0, 3.0)], R_SCREEN)
	_fill(cv, [Rect2(-4.0 + float(spin), -2.0, 1.0, 1.0), Rect2(4.0 + float(spin), -2.0, 1.0, 1.0)], R_SHADE)
	_part(cv, [Rect2(-6.0, -6.0, 12.0, 3.0)], R_METAL)
	_fill(cv, [Rect2(-6.0, -4.0, 12.0, 1.0)], R_SHADE)
	_part(cv, [Rect2(0.0, -11.0, 7.0, 5.0)], R_METAL)
	_part(cv, [Rect2(0.0, -12.0, 1.0, 1.0), Rect2(5.0, -12.0, 1.0, 1.0)], R_METAL)
	_fill(cv, [Rect2(3.0, -9.0, 1.0, 1.0), Rect2(5.0, -9.0, 1.0, 1.0)], R_SCREEN)
	_part(cv, [Rect2(-4.0, -9.0, 1.0, 3.0)], R_FRAME)
	_fill(cv, [Rect2(-4.0, -10.0, 1.0, 1.0)], LAMP_PLAY if fall < 0.5 else LAMP_REC)


## Сигнал на дороге «Земля — Луна»: светящаяся точка с хвостиком; c 0 — «вперёд» (зелёная), 1 — «стоп»
## (красная), 2 — картинка с Луны (голубая). Хвостик — против хода (face).
func _glow_pulse(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var c: Color = [LAMP_PLAY, LAMP_REC, R_BIO][int(a.v("c")) % 3]
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	for i in 4:
		cv.draw_rect(Rect2(-float(a.face) * float(i + 1) * 2.0 - 1.0, -1.0, 2.0, 2.0), Color(c, 0.55 - 0.12 * float(i)))
	cv.draw_rect(Rect2(-3.0, -3.0, 6.0, 6.0), Color(c, 0.3))
	cv.draw_rect(Rect2(-2.0, -2.0, 4.0, 4.0), c)
	cv.draw_rect(Rect2(-1.0, -1.0, 2.0, 2.0), Color.WHITE)


# ------------------------------------------------------------------ МОЛОКО И ДАТЧИК

## Миска: at — середина низа; fill 0…1 — молоко (1 — до краёв), spill — бежит через край.
func _paint_bowl(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var fill: float = clampf(a.v("fill"), 0.0, 1.0)
	if fill > 0.95:
		_part(cv, [Rect2(-8.0, -7.0, 16.0, 2.0), Rect2(-6.0, -8.0, 12.0, 1.0)], MILK_T[1], MILK_T[2])
		_fill(cv, [Rect2(-5.0, -8.0, 4.0, 1.0)], MILK_T[0])
	_part(cv, [Rect2(-9.0, -5.0, 18.0, 2.0), Rect2(-8.0, -3.0, 16.0, 2.0), Rect2(-6.0, -1.0, 12.0, 1.0)], BOWL[1])
	_fill(cv, [Rect2(-9.0, -5.0, 18.0, 1.0)], BOWL[0])
	_fill(cv, [Rect2(-6.0, -1.0, 12.0, 1.0), Rect2(6.0, -3.0, 2.0, 2.0)], BOWL[2])
	_fill(cv, [Rect2(-4.0, -3.0, 2.0, 1.0), Rect2(1.0, -3.0, 2.0, 1.0)], Color.WHITE)
	if fill > 0.05 and fill <= 0.95:
		_fill(cv, [Rect2(-8.0, -5.0, 16.0, 1.0)], MILK_T[1])
	if a.v("spill") > 0.5:
		for i in 4:
			var k: float = fposmod(a.age * 1.6 + float(i) * 0.25, 1.0)
			var sx: float = [-9.0, -7.0, 7.0, 9.0][i]
			_fill(cv, [Rect2(sx, -5.0, 1.0, 1.0 + roundf(k * 4.0))], MILK_T[1])


## Датчик «миска полная?»: стойка, коробочка с лампочкой и щуп, опущенный в миску (щуп — назад от
## стойки). at — низ стойки; full 1 — лампочка зелёная, иначе мигает красная; spin — наклон, ° (в лапке).
func _paint_sensor(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0))
	_part(cv, [Rect2(0.0, -18.0, 2.0, 18.0)], R_FRAME)
	_part(cv, [Rect2(-8.0, -18.0, 9.0, 2.0)], R_FRAME)
	_part(cv, [Rect2(-8.0, -16.0, 1.0, 10.0)], STEEL)
	_part(cv, [Rect2(-1.0, -24.0, 5.0, 6.0)], R_METAL)
	_fill(cv, [Rect2(-1.0, -24.0, 5.0, 1.0)], R_HI)
	_fill(cv, [Rect2(0.0, -22.0, 3.0, 2.0)], _sensor_lamp(a))


func _sensor_lamp(a: Actor) -> Color:
	if a.v("full") > 0.5:
		return LAMP_PLAY
	return LAMP_REC if fmod(a.age, 0.6) < 0.4 else LAMP_OFF


func _glow_sensor(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var c: Color = _sensor_lamp(a)
	if c == LAMP_OFF:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0))
	cv.draw_rect(Rect2(-2.0, -24.0, 7.0, 6.0), Color(c, 0.3))
	cv.draw_rect(Rect2(0.0, -22.0, 3.0, 2.0), c.lightened(0.3))


## Струя молока по дуге от at к (x1, y1) высотой high px: как вода шортсов физики, только молоко.
func _paint_milk(cv: CanvasItem, a: Actor) -> void:
	var head: float = clampf(a.v("head", 1.0), 0.0, 1.0)
	var tail: float = clampf(a.v("tail"), 0.0, 1.0)
	if head <= tail + 0.01:
		return
	var goal: Vector2 = Vector2(a.v("x1"), a.v("y1"))
	var high: float = a.v("high", 6.0)
	var size: float = a.v("size", 1.5)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var blobs: Array = []
	var n: int = 14
	for i in n + 1:
		var k: float = float(i) / float(n)
		var s: float = lerpf(tail, head, k)
		var p: Vector2 = a.at.lerp(goal, s) + Vector2(0.0, -4.0 * high * s * (1.0 - s))
		blobs.append([p.round(), lerpf(1.0, size, k)])
	for b in blobs:
		_disc(cv, b[0], float(b[1]) + 1.0, float(b[1]) + 1.0, MILK_T[2])
	for b in blobs:
		_disc(cv, b[0], float(b[1]), float(b[1]), MILK_T[1])
	for b in blobs:
		cv.draw_rect(Rect2((b[0] as Vector2) + Vector2(-1.0, -1.0), Vector2.ONE), MILK_T[0])


## Молоко разлилось по лугу: от x0 до x1 (px мира), уровень level px над землёй (y как у at); по краям
## лужа сходит на нет, по глади бегут волны.
func _paint_flood(cv: CanvasItem, a: Actor) -> void:
	var level: float = a.v("level")
	if level < 0.5:
		return
	var x0: float = a.v("x0")
	var x1: float = a.v("x1")
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var ground: float = roundf(a.at.y)
	for xi in range(int(x0), int(x1)):
		var x: float = float(xi)
		var edge: float = clampf(minf(x - x0, x1 - x) / 10.0, 0.0, 1.0)
		var h: float = roundf(level * edge * edge * (3.0 - 2.0 * edge) + sin(x * 0.4 + a.age * 5.0) * 0.7 * edge)
		if h < 1.0:
			continue
		cv.draw_rect(Rect2(x, ground - h, 1.0, h + 3.0), MILK_T[1])
		cv.draw_rect(Rect2(x, ground - h, 1.0, 1.0), MILK_T[0] if xi % 5 != 0 else MILK_T[2])
	for i in 6:
		var sx: float = lerpf(x0 + 12.0, x1 - 12.0, _rnd(i, 51.0))
		var k: float = fposmod(a.age * 0.7 + _rnd(i, 52.0), 1.0)
		cv.draw_rect(Rect2(roundf(sx + k * 6.0), ground - roundf(level) + 2.0, 3.0, 1.0), Color(MILK_T[2], 0.7 * (1.0 - k)))


# ------------------------------------------------------------------ КРАН С МАГНИТОМ

## Кран-балка: at — земля под левой стойкой; span — пролёт, px; high — высота низа балки, px. По балке едет
## тележка — голова робота-котика на колёсиках; tx — где она (px от левой стойки); drop — длина цепи, px;
## on 1 — электромагнит включён: лампочка горит, под магнитом дрожит поле.
func _paint_crane(cv: CanvasItem, a: Actor) -> void:
	var span: float = a.v("span", 200.0)
	var high: float = a.v("high", 64.0)
	var tx: float = roundf(a.v("tx", 40.0))
	var drop: float = roundf(a.v("drop", 20.0))
	var on: bool = a.v("on") > 0.5
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var top: float = -high - 7.0
	# Стойки и балка — решётка рамы.
	for px in [0.0, span]:
		_part(cv, [Rect2(px - 3.0, top, 2.0, high + 7.0), Rect2(px + 2.0, top, 2.0, high + 7.0)], R_FRAME)
		var y: float = top + 4.0
		while y < -2.0:
			pc.draw_line(Vector2(px - 1.0, y), Vector2(px + 2.0, y + 3.0), R_SHADE)
			y += 6.0
	_part(cv, [Rect2(-4.0, top, span + 8.0, 2.0), Rect2(-4.0, -high - 2.0, span + 8.0, 2.0)], R_FRAME)
	var x: float = 0.0
	while x < span:
		pc.draw_line(Vector2(x, top + 2.0), Vector2(x + 4.0, -high - 3.0), R_SHADE)
		pc.draw_line(Vector2(x + 4.0, -high - 3.0), Vector2(x + 8.0, top + 2.0), R_SHADE)
		x += 8.0
	_fill(cv, [Rect2(-4.0, top, span + 8.0, 1.0)], R_FRAME.lightened(0.3))
	# Тележка: колёсики на балке, под ними голова робота-котика.
	var head: float = -high + 1.0
	_part(cv, [Rect2(tx - 6.0, -high - 1.0, 3.0, 3.0), Rect2(tx + 3.0, -high - 1.0, 3.0, 3.0)], R_SCREEN)
	_part(cv, [Rect2(tx - 7.0, head + 1.0, 3.0, 2.0), Rect2(tx + 4.0, head + 1.0, 3.0, 2.0)], R_METAL)
	_part(cv, [Rect2(tx - 7.0, head + 3.0, 14.0, 10.0), Rect2(tx - 6.0, head + 2.0, 12.0, 12.0)], R_METAL)
	_fill(cv, [Rect2(tx - 5.0, head + 2.0, 10.0, 1.0)], R_HI)
	_fill(cv, [Rect2(tx + 6.0, head + 4.0, 1.0, 8.0), Rect2(tx - 5.0, head + 13.0, 10.0, 1.0)], R_SHADE)
	var g: Vector2 = Vector2(clampf(roundf(a.v("gx")), -1.0, 1.0), clampf(roundf(a.v("gy")), 0.0, 1.0))
	_fill(cv, [Rect2(tx - 4.0 + g.x, head + 6.0 + g.y, 2.0, 3.0), Rect2(tx + 2.0 + g.x, head + 6.0 + g.y, 2.0, 3.0)], R_SCREEN)
	_fill(cv, [Rect2(tx - 4.0 + g.x, head + 6.0 + g.y, 1.0, 1.0), Rect2(tx + 2.0 + g.x, head + 6.0 + g.y, 1.0, 1.0)], R_GLINT)
	_fill(cv, [Rect2(tx - 1.0, head + 10.0, 2.0, 1.0)], R_NOSE)
	_part(cv, [Rect2(tx + 6.0, head + 3.0, 2.0, 2.0)], LAMP_PLAY if on else LAMP_OFF)
	# Цепь и магнит.
	var link: float = head + 15.0
	var y2: float = link
	var k: int = 0
	while y2 < link + drop:
		if k % 2 == 0:
			_part(cv, [Rect2(tx - 1.0, y2, 2.0, 2.0)], STEEL)
		else:
			_part(cv, [Rect2(tx, y2, 1.0, 2.0)], STEEL_D)
		y2 += 2.0
		k += 1
	var m: float = link + drop
	_part(cv, [Rect2(tx - 2.0, m, 4.0, 2.0)], R_FRAME)
	_part(cv, [Rect2(tx - 8.0, m + 2.0, 16.0, 5.0)], COIL_BOX)
	_fill(cv, [Rect2(tx - 7.0, m + 3.0, 14.0, 2.0)], COPPER)
	_fill(cv, [Rect2(tx - 7.0, m + 3.0, 14.0, 1.0)], COPPER.lightened(0.3))
	_fill(cv, [Rect2(tx - 8.0, m + 6.0, 16.0, 1.0)], STEEL)


func _glow_crane(cv: CanvasItem, a: Actor) -> void:
	if a.v("on") < 0.5:
		return
	var high: float = a.v("high", 64.0)
	var tx: float = roundf(a.v("tx", 40.0))
	var m: float = -high + 16.0 + roundf(a.v("drop", 20.0))
	_place(cv, a.at)
	cv.draw_rect(Rect2(tx + 5.0, -high + 3.0, 4.0, 4.0), Color(LAMP_PLAY, 0.35))
	var tick: int = int(a.age * 15.0)
	for i in 3:
		var r: float = 4.0 + float(i) * 3.0 + float((tick + i) % 2)
		var alpha: float = 0.55 - 0.15 * float(i)
		for j in 9:
			var t: float = deg_to_rad(20.0 + 17.5 * float(j))
			var p: Vector2 = Vector2(tx + cos(t) * (r + 6.0), m + 7.0 + sin(t) * r * 0.6)
			cv.draw_rect(Rect2(p.round(), Vector2.ONE), Color(ZAP[1], alpha))


## Консервная банка: at — середина донышка; spin — поворот вокруг середины, °.
func _paint_tin(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform((a.at + Vector2(0.0, -3.0)).round(), deg_to_rad(a.v("spin")), Vector2(float(a.face), 1.0))
	_part(cv, [Rect2(-2.0, -3.0, 5.0, 6.0)], TIN[1])
	_fill(cv, [Rect2(-2.0, -3.0, 5.0, 1.0)], TIN[0])
	_fill(cv, [Rect2(-2.0, 2.0, 5.0, 1.0), Rect2(2.0, -2.0, 1.0, 4.0)], TIN[2])
	_fill(cv, [Rect2(-2.0, -1.0, 5.0, 2.0)], TIN_LABEL)
	_fill(cv, [Rect2(-1.0, -1.0, 2.0, 1.0)], FISH[0])


# ------------------------------------------------------------------ РОССЫПИ

## К россыпям шортсов информатики: what 15 — мыльные пузыри (поднимаются, качаются и лопаются),
## what 16 — звон: колечки расходятся от удара по железу.
func _burst(cv: CanvasItem, a: Actor) -> void:
	match int(a.v("what")):
		15:
			_soap(cv, a)
		16:
			_ring(cv, a)
		_:
			super(cv, a)


func _soap(cv: CanvasItem, a: Actor) -> void:
	var life: float = a.v("life", 1.4)
	var wide: float = a.v("wide", 12.0)
	var high: float = a.v("high", 26.0)
	var size: float = a.v("size", 1.0)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in int(a.v("count", 8.0)):
		var late: float = _rnd(i, 61.0) * 0.4 * life
		var k: float = (a.age - late) / (life * 0.6)
		if k < 0.0 or k >= 1.0:
			continue
		var side: float = _rnd(i, 62.0) * 2.0 - 1.0
		var p: Vector2 = a.at + Vector2(side * wide * (0.3 + 0.7 * k) + sin(k * 6.0 + float(i)) * 2.0,
				-high * k * (0.5 + 0.5 * _rnd(i, 63.0)))
		var r: float = roundf((1.0 + float(i % 3)) * size)
		if k > 0.9:
			_fill(cv, [Rect2(p.round() + Vector2(-r - 1.0, 0.0), Vector2.ONE), Rect2(p.round() + Vector2(r + 1.0, 0.0), Vector2.ONE),
					Rect2(p.round() + Vector2(0.0, -r - 1.0), Vector2.ONE)], Color.WHITE)
			continue
		_disc(cv, p.round(), r + 1.0, r + 1.0, Color(FOAM_EDGE, 0.9))
		_disc(cv, p.round(), r, r, Color(1.0, 1.0, 1.0, 0.75))
		cv.draw_rect(Rect2(p.round() + Vector2(-r * 0.5, -r * 0.5).round(), Vector2.ONE), Color.WHITE)


func _ring(cv: CanvasItem, a: Actor) -> void:
	var life: float = a.v("life", 0.5)
	var size: float = a.v("size", 1.0)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in int(a.v("count", 2.0)):
		var k: float = (a.age - float(i) * life * 0.3) / (life * 0.7)
		if k < 0.0 or k >= 1.0:
			continue
		var r: float = (3.0 + 9.0 * k) * size
		for j in 12:
			var t: float = TAU * float(j) / 12.0
			cv.draw_rect(Rect2((a.at + Vector2(cos(t) * r, sin(t) * r * 0.8)).round(), Vector2.ONE), Color(SPECK, 1.0 - k))
